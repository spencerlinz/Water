import Foundation
import Metal
import simd

/// The sky (Shaders/Gfx/Sky.msl, SkyBake.msl, Haze.msl). How each looks is in `Assets/skies.json`, by the name of the
/// `MapEnvironment.skyFile` it stands for; the sun is wherever the environment has it.
///
/// When a match's light is set, the GPU works out the air's colour from how sunlight scatters in it, marches rays through
/// the clouds, and makes from both the dome that lights and is mirrored in everything (`dome`). The clouds are kept as a
/// picture of the whole sky, which each frame moves by the wind and by how far the eye has gone. A picture moved too far
/// goes wrong, so the next one is made meanwhile, a small tile a frame, and faded over to: they drift and change all match
/// at next to no cost. Only looks: nothing here reaches the simulation.
final class SkyDome {
    /// The numbers of one sky, from the file.
    private struct Look {
        var v: [String: [Float]]
        func f4(_ k: String, _ d: float4) -> float4 {
            guard let a = v[k], !a.isEmpty else { return d }
            return float4(a[0], a.count > 1 ? a[1] : d.y, a.count > 2 ? a[2] : d.z, a.count > 3 ? a[3] : d.w)
        }
        func f(_ k: String, _ d: Float) -> Float { v[k]?.first ?? d }
        func rgb(_ k: String) -> float3? { v[k].flatMap { $0.count >= 3 ? float3($0[0], $0[1], $0[2]) : nil } }
    }

    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let kMany, kProbe, kAir, kNoise, kCloud: MTLComputePipelineState
    private let pDome: MTLRenderPipelineState
    /// The light shafts' three passes (Shaders/Gfx/SunShafts.msl), and the two quarter-size pictures they work in.
    private let pShafts: [MTLRenderPipelineState]
    private var shaftPictures: [MTLTexture] = []
    private let probe: MTLBuffer
    private let looks: [String: Look]
    private var noise: MTLTexture?
    private var air: MTLTexture?
    /// The sky's light and reflections, for texture 3 of every material's shader.
    private(set) var dome: MTLTexture?
    /// Counts the skies made, each in the same picture.
    private(set) var made = 0

    /// A picture of the clouds: when by the clouds' clock and from where it was made.
    private struct Picture {
        var texture: MTLTexture
        var time: Float = 0
        var origin = float2.zero
    }
    private var pictures: [Picture] = []
    private var shown = 0
    /// How far the next picture is made, in tiles, or -1 while it is faded to.
    private var tilesDone = 0
    private var fade: Float = 0
    private var clock: Float = 0
    private var lastTime: Float?
    private var cloudSize = 0

    private var look = Look(v: [:])
    private var environment = MapEnvironment()
    private var name = ""
    private var stale = true
    private var bake = SkyBakeParams()
    private var hazeAway = float3.zero, hazeSun = float3.zero, disc = float4.zero

    /// Seconds a picture is shown before the next is faded to, and how long that takes.
    private static let hold: Float = 45, fadeTime: Float = 12
    private static let tile = 64

    init?(device: MTLDevice, queue: MTLCommandQueue, library: MTLLibrary) {
        self.device = device
        self.queue = queue
        func kernel(_ n: String) -> MTLComputePipelineState? {
            guard let f = library.makeFunction(name: n) else { return nil }
            do { return try device.makeComputePipelineState(function: f) } catch { print("sky: \(n): \(error)"); return nil }
        }
        guard let a = kernel("sky_many_kernel"), let b = kernel("sky_probe_kernel"), let c = kernel("sky_air_kernel"),
              let d = kernel("sky_noise_kernel"), let e = kernel("sky_cloud_kernel"),
              let p = device.makeBuffer(length: 24 * 16, options: .storageModeShared) else { return nil }
        (kMany, kProbe, kAir, kNoise, kCloud, probe) = (a, b, c, d, e, p)
        let r = MTLRenderPipelineDescriptor()
        r.vertexFunction = library.makeFunction(name: "fullscreen_vs")
        r.fragmentFunction = library.makeFunction(name: "sky_dome_fs")
        r.colorAttachments[0].pixelFormat = .rgb9e5Float
        do { pDome = try device.makeRenderPipelineState(descriptor: r) } catch { print("sky: dome: \(error)"); return nil }
        pShafts = [("shaft_mask_fs", MTLPixelFormat.r16Float), ("shaft_blur_fs", .r16Float), ("shaft_add_fs", .rgba16Float)].compactMap { name, format in
            let r = MTLRenderPipelineDescriptor()
            r.vertexFunction = library.makeFunction(name: "fullscreen_vs")
            r.fragmentFunction = library.makeFunction(name: name)
            let a = r.colorAttachments[0]!
            a.pixelFormat = format
            if format == .rgba16Float {
                a.isBlendingEnabled = true
                a.sourceRGBBlendFactor = .one
                a.destinationRGBBlendFactor = .one
                a.sourceAlphaBlendFactor = .zero
                a.destinationAlphaBlendFactor = .one
            }
            return try? device.makeRenderPipelineState(descriptor: r)
        }
        var looks: [String: Look] = [:]
        if let data = try? Data(contentsOf: AssetPath.root.appendingPathComponent("skies.json")),
           let all = (try? JSONSerialization.jsonObject(with: data)) as? [String: [String: Any]] {
            for (k, fields) in all {
                var v: [String: [Float]] = [:]
                for (n, x) in fields {
                    if let list = x as? [NSNumber] { v[n] = list.map(\.floatValue) } else if let one = x as? NSNumber { v[n] = [one.floatValue] }
                }
                looks[k] = Look(v: v)
            }
        } else {
            print("sky: Assets/skies.json is missing or not readable")
        }
        self.looks = looks
    }

    // MARK: setting it

    /// The light a match is played in. The sky itself is made at the next frame, from where the eye is then.
    func set(_ e: MapEnvironment) {
        environment = e
        name = (e.skyFile as NSString).deletingPathExtension
        look = looks[name] ?? looks["sky"] ?? Look(v: [:])
        stale = true
        lastTime = nil
    }

    private func texture(_ format: MTLPixelFormat, _ w: Int, _ h: Int, mips: Bool = false, usage: MTLTextureUsage) -> MTLTexture? {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: w, height: h, mipmapped: mips)
        d.usage = usage
        d.storageMode = .private
        return device.makeTexture(descriptor: d)
    }

    private func compute(_ cb: MTLCommandBuffer, _ k: MTLComputePipelineState, _ size: MTLSize, _ textures: [MTLTexture?]) {
        guard let enc = cb.makeComputeCommandEncoder() else { return }
        enc.label = "sky"
        enc.setComputePipelineState(k)
        enc.setBytes(&bake, length: MemoryLayout<SkyBakeParams>.stride, index: 0)
        enc.setBuffer(probe, offset: 0, index: 1)
        for (i, t) in textures.enumerated() { enc.setTexture(t, index: i) }
        let w = k.threadExecutionWidth
        let group = size.depth > 1 ? MTLSize(width: 4, height: 4, depth: 4)
            : (size.height > 1 ? MTLSize(width: w, height: Swift.max(1, k.maxTotalThreadsPerThreadgroup / w), depth: 1) : MTLSize(width: Swift.min(w, size.width), height: 1, depth: 1))
        enc.dispatchThreads(size, threadsPerThreadgroup: group)
        enc.endEncoding()
    }

    /// The haze's glow toward the sun, as `hazeLobe` in Haze.msl has it.
    private static func lobe(_ c: Float, _ g: Float) -> Float {
        let broad = simd_clamp(c * 0.5 + 0.5, 0, 1)
        let x = (1 - g) * (1 - g) / (1 + g * g - 2 * g * c)
        return 0.4 * broad * broad * broad + 0.6 * x * x.squareRoot()
    }

    /// Makes the whole sky at once, waiting for the little of it the CPU has to know (the haze's colours).
    private func make(from eye: float3) {
        let sun = normalize(environment.sunDirection)
        bake = SkyBakeParams()
        bake.sunDir = float4(sun, look.f("ground", 0.2))
        bake.sunLight = look.f4("sun", float4(5, 5, 5, 0))
        bake.air = look.f4("air", float4(1, 1, 0.78, 1))
        bake.airGlow = look.f4("airGlow", .zero)
        bake.cityGlow = look.f4("cityGlow", float4(0, 0, 0, 6))
        bake.layer = look.f4("layer", float4(1200, 2600, 0.02, 1))
        bake.cover = look.f4("cover", float4(0.55, 0.16, 3600, 1))
        bake.shape = look.f4("shape", float4(2600, 520, 0.35, 0.4))
        bake.overhead = look.rgb("overhead").map { float4($0, 0.85) } ?? .zero
        bake.far = float4(look.f("cloudAir", 0.00003), look.f("curl", 0.5), look.f("clear", 0.6), look.f("ripple", 0))

        if noise == nil {
            let d = MTLTextureDescriptor()
            d.textureType = .type3D
            d.pixelFormat = .rg8Unorm
            (d.width, d.height, d.depth) = (128, 128, 128)
            d.mipmapLevelCount = 6
            d.usage = [.shaderRead, .shaderWrite]
            d.storageMode = .private
            noise = device.makeTexture(descriptor: d)
            air = texture(.rgba16Float, 512, 512, usage: [.shaderRead, .shaderWrite])
            dome = texture(.rgb9e5Float, 4096, 2048, mips: true, usage: [.shaderRead, .renderTarget])
            if let cb = queue.makeCommandBuffer(), let n = noise {
                compute(cb, kNoise, MTLSize(width: 128, height: 128, depth: 128), [n])
                if let b = cb.makeBlitCommandEncoder() {
                    b.generateMipmaps(for: n)
                    b.endEncoding()
                }
                cb.commit()
            }
        }
        if let cb = queue.makeCommandBuffer() {
            compute(cb, kMany, MTLSize(width: 1, height: 1, depth: 1), [])
            compute(cb, kProbe, MTLSize(width: 20, height: 1, depth: 1), [])
            cb.commit()
            cb.waitUntilCompleted()
        }
        let p = probe.contents().bindMemory(to: float4.self, capacity: 24)
        func at(_ i: Int) -> float3 { float3(p[i].x, p[i].y, p[i].z) }

        // The haze is the sky at the horizon: what it is away from the sun, and what more toward it.
        let g = look.f("hazeTight", 0.7)
        let gain = look.rgb("hazeGain") ?? .one
        let away = (at(10) + at(12) + at(14)) / 3
        let under = dot(sun, normalize(float3(sun.x, 0.022 * length(float2(sun.x, sun.z)), sun.z)))
        hazeAway = look.rgb("hazeAway") ?? away * gain
        hazeSun = look.rgb("hazeSun") ?? simd_max(at(0) - away, .zero) * gain / Swift.max(SkyDome.lobe(under, g), 0.05)
        bake.hazeAway = float4(hazeAway, look.f("blue", 1))
        bake.hazeSun = float4(hazeSun, g)

        // The clouds are lit by the sky over them and the ground under them.
        let skyMean = (at(16) + at(17) * 2 + at(4) + at(10)) / 5
        let sunDown = at(19)
        let below = (sunDown * sun.y + skyMean * .pi) * bake.sunDir.w / .pi
        let cs = look.f4("cloudSky", float4(0.7, 0.7, 0.7, 0.004)), cg = look.f4("cloudGround", float4(0.6, 0.6, 0.6, 0.55))
        bake.cloudSky = float4(look.rgb("cloudSkyIs") ?? skyMean * float3(cs.x, cs.y, cs.z), cs.w)
        bake.cloudGround = float4(look.rgb("cloudGroundIs") ?? below * float3(cg.x, cg.y, cg.z), cg.w)

        let top = Swift.max(sunDown.x, sunDown.y, sunDown.z, 1e-4)
        disc = float4(look.rgb("discColor") ?? sunDown / top, look.f("moon", 0))

        clock = 0
        shown = 0
        tilesDone = 0
        fade = 0
        guard let cb = queue.makeCommandBuffer(), pictures.count == 2 else { return }
        compute(cb, kAir, MTLSize(width: 512, height: 512, depth: 1), [air])
        begin(0, eye: eye, time: 0)
        bake.tile = SIMD4(0, 0, UInt32(cloudSize), UInt32(cloudSteps))
        compute(cb, kCloud, MTLSize(width: cloudSize, height: cloudSize, depth: 1), [pictures[0].texture, noise, air])
        let rp = MTLRenderPassDescriptor()
        rp.colorAttachments[0].texture = dome
        rp.colorAttachments[0].loadAction = .dontCare
        rp.colorAttachments[0].storeAction = .store
        if let enc = cb.makeRenderCommandEncoder(descriptor: rp) {
            enc.setRenderPipelineState(pDome)
            enc.setFragmentBytes(&bake, length: MemoryLayout<SkyBakeParams>.stride, index: 0)
            enc.setFragmentTexture(air, index: 0)
            enc.setFragmentTexture(pictures[0].texture, index: 1)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            enc.endEncoding()
        }
        if let b = cb.makeBlitCommandEncoder(), let d = dome {
            b.generateMipmaps(for: d)
            b.endEncoding()
        }
        cb.commit()
        made += 1
        if ProcessInfo.processInfo.environment["WATER_SKY_REPORT"] != nil { report(cb) }
    }

    private var cloudSteps: Int { cloudSize >= 2048 ? 96 : 64 }
    private var wind: float2 { let w = look.f4("wind", float4(7, 3, 0, 0)); return float2(w.x, w.y) }

    /// Sets the picture `i` to be made as the sky will be at `time` over `eye`.
    private func begin(_ i: Int, eye: float3, time: Float) {
        pictures[i].time = time
        pictures[i].origin = float2(eye.x, eye.z)
        let o = pictures[i].origin - wind * time
        bake.origin = float4(o.x, time * look.f("change", 1.2), o.y, look.f("lift", 0))
    }

    // MARK: every frame

    /// Before the frame's passes: makes the sky if its light has changed, and otherwise a tile of the next clouds.
    func prepare(_ cb: MTLCommandBuffer, eye: float3, time: Float, step quality: Int) {
        let size = quality >= 3 ? 2048 : 1024
        if size != cloudSize {
            cloudSize = size
            pictures = (0..<2).compactMap { _ in texture(.rgba16Float, size, size, usage: [.shaderRead, .shaderWrite]).map { Picture(texture: $0) } }
            stale = true
        }
        if stale {
            stale = false
            make(from: eye)
        }
        let dt = simd_clamp(time - (lastTime ?? time), 0, 0.1)
        lastTime = time
        clock += dt
        guard pictures.count == 2 else { return }
        let next = 1 - shown
        let across = (cloudSize + SkyDome.tile - 1) / SkyDome.tile, tiles = across * across
        let since = clock - pictures[shown].time
        if tilesDone < tiles {
            // Spread over the time the one shown has left.
            if tilesDone == 0 { begin(next, eye: eye, time: pictures[shown].time + SkyDome.hold + SkyDome.fadeTime) }
            let due = Swift.min(tiles, Int(since / (SkyDome.hold * 0.9) * Float(tiles)))
            var n = 0
            while tilesDone < due, n < 2 {
                // Scattered over the picture rather than along rows, whose costs are alike.
                let k = tilesDone
                bake.tile = SIMD4(UInt32(k % across * SkyDome.tile), UInt32(k / across * SkyDome.tile), UInt32(cloudSize), UInt32(cloudSteps))
                compute(cb, kCloud, MTLSize(width: SkyDome.tile, height: SkyDome.tile, depth: 1), [pictures[next].texture, noise, air])
                tilesDone += 1
                n += 1
            }
        } else if since > SkyDome.hold {
            fade += dt / SkyDome.fadeTime
            if fade >= 1 {
                fade = 0
                shown = next
                tilesDone = 0
            }
        }
    }

    /// The haze, the sun as it stands in the sky and the clouds' shadows, for every material's shader.
    func fill(_ u: inout FrameUniforms, flash: Float) {
        let lift = 1 + flash * 1.6
        let sun = normalize(environment.sunDirection)
        u.skySun = float4(sun, look.f("disc", 36))
        u.skyDisc = disc
        u.hazeAway = float4(hazeAway * lift, look.f("blue", 1))
        u.hazeSun = float4(hazeSun * lift, look.f("hazeTight", 0.7))
        let w = wind * clock
        u.cloudWind = float4(w.x, bake.layer.x, w.y, look.f("shade", 0))
        u.cloudCover = bake.cover
        u.heightFog.w = look.f("thin", 0.4)
    }

    /// What the sky's own pass reads (`sky_fs`). `far`: the far land's height and its hills', the map's middle and how far
    /// from it the land drawn ends; nil on a map with none.
    func bind(_ enc: MTLRenderCommandEncoder, eye: float3, far: (ground: Float, hills: Float, middle: float2, reach: Float)?) {
        guard pictures.count == 2 else { return }
        var s = SkyDrawUniforms()
        func shift(_ p: Picture) -> float4 {
            let d = float2(eye.x, eye.z) - p.origin - wind * (clock - p.time)
            return float4(d.x, bake.layer.x + (bake.layer.y - bake.layer.x) * 0.25, d.y, 0)
        }
        s.shiftA = shift(pictures[shown])
        s.shiftB = shift(pictures[1 - shown])
        let k = fade * fade * (3 - 2 * fade)
        s.look = float4(k, look.f("stars", 0), far?.ground ?? 0, far == nil ? 0 : 1)
        s.hills = float4(far?.hills ?? 0, far?.middle.x ?? 0, far?.middle.y ?? 0, far?.reach ?? 0)
        s.glow = float4(look.rgb("farGlow") ?? .zero, look.f("skyHaze", 0.03))
        enc.setFragmentBytes(&s, length: MemoryLayout<SkyDrawUniforms>.stride, index: 6)
        enc.setFragmentTexture(air, index: 10)
        enc.setFragmentTexture(pictures[shown].texture, index: 11)
        enc.setFragmentTexture(pictures[1 - shown].texture, index: 12)
    }

    /// Light shafts round the sun, laid over the scene before the picture is finished. Only with the sun in or near the
    /// picture, at the top two steps.
    func shafts(_ cb: MTLCommandBuffer, over scene: MTLTexture, depth: MTLTexture, eye: float3, viewProj: float4x4, step quality: Int) {
        let strength = look.f("shafts", 0)
        guard strength > 0, quality >= 3, pShafts.count == 3 else { return }
        let p = viewProj * float4(eye + normalize(environment.sunDirection) * 1000, 1)
        guard p.w > 0 else { return }
        let at = float2(p.x, p.y) / p.w
        let fade = 1 - smoothstep(1, 1.6, Swift.max(abs(at.x), abs(at.y)))
        guard fade > 0.01 else { return }
        let w = Swift.max(scene.width / 4, 1), h = Swift.max(scene.height / 4, 1)
        if shaftPictures.first?.width != w || shaftPictures.first?.height != h {
            shaftPictures = (0..<2).compactMap { _ in texture(.r16Float, w, h, usage: [.shaderRead, .renderTarget]) }
        }
        guard shaftPictures.count == 2 else { return }
        // sun: where it is on the picture, its shape, how strong; then the light's colour.
        let color = hazeSun / Swift.max(hazeSun.x, hazeSun.y, hazeSun.z, 1e-3)
        var u = [float4(at.x * 0.5 + 0.5, 0.5 - at.y * 0.5, Float(w) / Float(h), strength * fade), float4(color, 0)]
        func pass(_ k: Int, _ target: MTLTexture, _ source: MTLTexture, load: MTLLoadAction = .dontCare, reach: Float = 0) {
            let rp = MTLRenderPassDescriptor()
            rp.colorAttachments[0].texture = target
            rp.colorAttachments[0].loadAction = load
            rp.colorAttachments[0].storeAction = .store
            guard let e = cb.makeRenderCommandEncoder(descriptor: rp) else { return }
            e.label = "light shafts"
            e.setRenderPipelineState(pShafts[k])
            e.setFragmentBytes(&u, length: MemoryLayout<float4>.stride * 2, index: 0)
            var r = reach
            e.setFragmentBytes(&r, length: 4, index: 1)
            e.setFragmentTexture(source, index: 0)
            e.setFragmentTexture(depth, index: 1)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            e.endEncoding()
        }
        pass(0, shaftPictures[0], scene)
        pass(1, shaftPictures[1], shaftPictures[0], reach: 0.75)
        pass(1, shaftPictures[0], shaftPictures[1], reach: 0.09)
        pass(2, scene, shaftPictures[0], load: .load)
    }

    // MARK: checking it

    /// `WATER_SKY_REPORT=1`: how long the sky took, and how bright its upper half came out beside what it should be.
    private func report(_ cb: MTLCommandBuffer) {
        cb.waitUntilCompleted()
        let level = 9
        guard let d = dome, let rb = device.makeBuffer(length: 8 * 4 * 16, options: .storageModeShared),
              let c2 = queue.makeCommandBuffer(), let b = c2.makeBlitCommandEncoder() else { return }
        b.copy(from: d, sourceSlice: 0, sourceLevel: level, sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: 8, height: 4, depth: 1),
               to: rb, destinationOffset: 0, destinationBytesPerRow: 8 * 4, destinationBytesPerImage: 8 * 4 * 4)
        b.endEncoding()
        c2.commit()
        c2.waitUntilCompleted()
        let px = rb.contents().bindMemory(to: UInt32.self, capacity: 32)
        func rgb(_ v: UInt32) -> float3 {
            let e = exp2(Float(v >> 27) - 24)
            return float3(Float(v & 511), Float((v >> 9) & 511), Float((v >> 18) & 511)) * e
        }
        var rows = [float3](repeating: .zero, count: 4)
        for y in 0..<4 { for x in 0..<8 { rows[y] += rgb(px[y * 8 + x]) / 8 } }
        let up = (rows[0] + rows[1]) / 2
        func s(_ v: float3) -> String { String(format: "%.3f %.3f %.3f", v.x, v.y, v.z) }
        let p = probe.contents().bindMemory(to: float4.self, capacity: 24)
        print("sky \(name): made in \(String(format: "%.1f", (cb.gpuEndTime - cb.gpuStartTime) * 1000)) ms; upper half \(s(up)) (top \(s(rows[0])), low \(s(rows[1])))")
        print("   haze away \(s(hazeAway)) toward +\(s(hazeSun)); overhead \(s(float3(p[16].x, p[16].y, p[16].z))) sun at ground \(s(float3(p[19].x, p[19].y, p[19].z))) at cloud \(s(float3(p[18].x, p[18].y, p[18].z)))")
        print("   cloud sky \(s(float3(bake.cloudSky.x, bake.cloudSky.y, bake.cloudSky.z))) ground \(s(float3(bake.cloudGround.x, bake.cloudGround.y, bake.cloudGround.z)))")
    }
}
