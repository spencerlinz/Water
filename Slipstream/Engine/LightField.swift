import Metal
import simd

/// The light that doesn't come straight from the sun, and what is laid over the finished scene for it: the sky's light by
/// direction (from the sky's own picture), sunlight thrown back by the ground and walls (a volume of points round the
/// eye, kept in the world), ambient occlusion and the sun's contact shadows. The shaders: Shaders/Gfx/Light*.msl.
final class LightField {
    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private var pHarmonics, pCapture, pGather: MTLComputePipelineState?
    private var pAO, pBlur, pApply: MTLRenderPipelineState?

    // The sky.
    private weak var skySeen: MTLTexture?
    /// Which of the skies made in that picture (`SkyDome.made`) it holds now, and which was read.
    var skyMade = 0
    private var skyRead = -1
    private var harmonics = [float4](repeating: .zero, count: 9)
    private var skyPacked = [float4](repeating: .zero, count: 7)
    /// How bright the sky's light is on flat ground.
    private var skyUp: Float = 0

    // The volume.
    private static let cells = SIMD3<Int32>(80, 32, 80)
    private static let cell: Float = 3
    private static let captureSize = 320
    private static let captureTexel: Float = 0.75
    /// How much of the sun open ground gives back, where nothing says what it is made of.
    private static let groundAlbedo = float3(0.42, 0.38, 0.32)
    private var way, tint, open, place, facing, colour: MTLTexture?
    /// What stands round the eye, from straight above: solid things in one slice, trees in the other. Taken again when
    /// the eye has moved on, and every so often for what has been blown up.
    private(set) var overhead: MTLTexture?
    private var overheadMatrix = float4x4.identity
    private var overheadAt = float3(repeating: .infinity), overheadAge = 0
    private static let overheadReach: Float = 150
    private var frameIndex = 0
    private var captured: BounceUniforms?
    private var fresh = true
    private var bounceOn = false
    private var boxMiddle = float3.zero, boxLast = float3.zero

    // The occlusion and contact shadows, at half size.
    private var raw, smooth: MTLTexture?

    init(device: MTLDevice, queue: MTLCommandQueue, library: MTLLibrary) {
        self.device = device
        self.queue = queue
        func compute(_ n: String) -> MTLComputePipelineState? {
            guard let f = library.makeFunction(name: n) else { print("light: no \(n)"); return nil }
            do { return try device.makeComputePipelineState(function: f) } catch { print("light: \(n): \(error)"); return nil }
        }
        func render(_ n: String) -> MTLRenderPipelineState? {
            guard let f = library.makeFunction(name: n) else { print("light: no \(n)"); return nil }
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: "fullscreen_vs")
            d.fragmentFunction = f
            d.colorAttachments[0].pixelFormat = .rgba16Float
            do { return try device.makeRenderPipelineState(descriptor: d) } catch { print("light: \(n): \(error)"); return nil }
        }
        pHarmonics = compute("sky_harmonics_kernel")
        pCapture = compute("bounce_capture_kernel")
        pGather = compute("bounce_gather_kernel")
        pAO = render("light_ao_fs")
        pBlur = render("light_blur_fs")
        pApply = render("light_apply_fs")
    }

    /// SLIPSTREAM_LIGHT_DEBUG=1 shows how much of the sky reaches each surface, 2 the sunlight off its surroundings, 3 both.
    private static let debug = Float(ProcessInfo.processInfo.environment["SLIPSTREAM_LIGHT_DEBUG"] ?? "") ?? 0

    /// The day's light against its sky: the pictures of the sky are finished photographs, and a sunlit street under one
    /// is brighter than the maps' own numbers make it.
    static func sun(_ color: float3) -> float3 {
        color * (1 + 0.35 * simd_clamp(dot(color, float3(0.3, 0.6, 0.1)) - 0.5, 0, 1))
    }

    // MARK: the sky

    /// Works out the sky's harmonics when it is a new one (once a map or a weather: it waits for the answer).
    private func look(at sky: MTLTexture) {
        if sky === skySeen, skyMade == skyRead { return }
        skySeen = sky
        skyRead = skyMade
        fresh = true
        var size = SIMD2<UInt32>(64, 32)
        guard let p = pHarmonics, let out = device.makeBuffer(length: 9 * 16, options: .storageModeShared),
              let cb = queue.makeCommandBuffer(), let ce = cb.makeComputeCommandEncoder() else { return }
        ce.setComputePipelineState(p)
        ce.setTexture(sky, index: 0)
        ce.setBuffer(out, offset: 0, index: 0)
        ce.setBytes(&size, length: MemoryLayout<SIMD2<UInt32>>.stride, index: 1)
        ce.dispatchThreads(MTLSize(width: 1, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 1, height: 1, depth: 1))
        ce.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
        let v = out.contents().bindMemory(to: float4.self, capacity: 9)
        harmonics = (0..<9).map { v[$0] }
        // A camera set for daylight still sees shade a little blue, but these pictures' blue is far stronger than that.
        for k in 0..<9 {
            let l = dot(float3(harmonics[k].x, harmonics[k].y, harmonics[k].z), float3(0.3, 0.6, 0.1))
            harmonics[k] = harmonics[k] * 0.55 + float4(l, l, l, 0) * 0.45
        }
        // What the ground gives back of it, from below.
        let up = LightField.pack(harmonics)
        func eval(_ q: [float4], _ n: float3) -> float3 {
            var c = float3.zero
            for k in 0..<3 {
                c[k] = dot(q[k], float4(n, 1)) + dot(q[3 + k], float4(n.x * n.y, n.y * n.z, n.z * n.z, n.z * n.x))
            }
            return simd_max(c + float3(q[6].x, q[6].y, q[6].z) * (n.x * n.x - n.y * n.y), .zero)
        }
        let g = eval(up, float3(0, 1, 0)) * LightField.groundAlbedo
        var all = harmonics
        all[0] += float4(g, 0) * (2 * .pi * 0.282095)
        all[1] -= float4(g, 0) * (.pi * 0.488603)
        skyPacked = LightField.pack(all)
        skyUp = dot(eval(up, float3(0, 1, 0)), float3(0.3, 0.6, 0.1))
        if CommandLine.arguments.contains("--light-report") {
            print("sky light: up \(eval(skyPacked, float3(0, 1, 0))), side \(eval(skyPacked, float3(1, 0, 0))) \(eval(skyPacked, float3(-1, 0, 0))) \(eval(skyPacked, float3(0, 0, 1))) \(eval(skyPacked, float3(0, 0, -1))), down \(eval(skyPacked, float3(0, -1, 0)))")
        }
    }

    /// Nine harmonics of light coming in, as the seven vectors `skyLight` adds up into light going out over pi.
    private static func pack(_ sh: [float4]) -> [float4] {
        let a: Float = 0.282095, b: Float = 0.488603 * 2 / 3, w: Float = 0.25 * 0.9
        var q = [float4](repeating: .zero, count: 7)
        for k in 0..<3 {
            q[k] = float4(sh[3][k] * b, sh[1][k] * b, sh[2][k] * b, sh[0][k] * a - sh[6][k] * 0.315392 * w)
            q[3 + k] = float4(sh[4][k] * 1.092548 * w, sh[5][k] * 1.092548 * w, sh[6][k] * 0.315392 * 3 * w, sh[7][k] * 1.092548 * w)
        }
        q[6] = sh[8] * (0.546274 * w)
        return q
    }

    /// The light's part of a frame's uniforms (sun direction and colour already set). `sunlitGround`: how much of what is
    /// round about is taken to be in the sun where it isn't known (0 for something shown on nothing).
    func fill(_ u: inout FrameUniforms, sky: MTLTexture, size: float2, sunlitGround: Float = 0.45) {
        look(at: sky)
        // What a whole sky gives is less than these pictures' brightest part makes it look, and a camera out in it is set
        // for it: any day's sky is raised, most under a bright sun (see `sun`), so shade keeps its colours. Night's isn't.
        let day = simd_clamp((dot(u.sunColor, float3(0.3, 0.6, 0.1)) - 0.3) / 1.5, 0, 1)
        let gain = 1.25 + 0.6 * simd_clamp((skyUp - 0.02) / 0.08, 0, 1) + 0.25 * day
        withUnsafeMutableBytes(of: &u.skySH) { $0.copyBytes(from: skyPacked.map { $0 * gain }.withUnsafeBytes { Array($0) }) }
        let up = Swift.max(u.sunDir.y, 0)
        u.groundSun = float4(LightField.groundAlbedo * u.sunColor * (up / .pi), sunlitGround)
        u.lightInfo = float4(size.x, size.y, LightField.debug, 0)
        u.bounceBox = .zero
    }

    // MARK: what stands round about, from above

    /// The matrix to draw it with this frame, or nil if the last one still does.
    func overheadPass(eye: float3) -> float4x4? {
        if overhead == nil {
            let d = MTLTextureDescriptor()
            d.textureType = .type2DArray
            d.pixelFormat = .depth32Float
            d.width = 512
            d.height = 512
            d.arrayLength = 2
            d.usage = [.renderTarget, .shaderRead]
            d.storageMode = .private
            overhead = device.makeTexture(descriptor: d)
        }
        overheadAge += 1
        guard fresh || overheadAge > 90 || length(float2(eye.x - overheadAt.x, eye.z - overheadAt.z)) > 10 else { return nil }
        overheadAge = 0
        overheadAt = eye
        let r = LightField.overheadReach
        let step = 2 * r / 512
        let x = (eye.x / step).rounded() * step, z = (eye.z / step).rounded() * step
        // Looking straight down, north up the picture.
        let view = float4x4.lookAt(eye: float3(x, 700, z), target: float3(x, 0, z), up: float3(0, 0, -1))
        overheadMatrix = float4x4.ortho(left: -r, right: r, bottom: -r, top: r, near: 0, far: 1000) * view
        return overheadMatrix
    }

    // MARK: sunlight off what is round about

    /// Brings the volume up to date from the wide shadow cascade, and tells the frame's uniforms of it. `shadowKept`: that
    /// is the last frame's still, and so is the picture of what the sun lands on.
    func encodeBounce(_ cb: MTLCommandBuffer, uniforms u: inout FrameUniforms, shadow: MTLTexture, eye: float3, world: WorldStream?, flash: Bool, shadowKept: Bool = false) {
        guard let capture = pCapture, let gather = pGather else { return }
        let n = LightField.cells, cell = LightField.cell
        if way == nil {
            func volume() -> MTLTexture? {
                let d = MTLTextureDescriptor()
                d.textureType = .type3D
                d.pixelFormat = .rgba16Float
                d.width = Int(n.x)
                d.height = Int(n.y)
                d.depth = Int(n.z)
                d.usage = [.shaderRead, .shaderWrite]
                d.storageMode = .private
                return device.makeTexture(descriptor: d)
            }
            func flat(_ f: MTLPixelFormat) -> MTLTexture? {
                let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: LightField.captureSize, height: LightField.captureSize, mipmapped: false)
                d.usage = [.shaderRead, .shaderWrite]
                d.storageMode = .private
                return device.makeTexture(descriptor: d)
            }
            way = volume()
            tint = volume()
            open = volume()
            place = flat(.rgba32Float)
            facing = flat(.rgba8Snorm)
            colour = flat(.rgba8Unorm)
            fresh = true
        }
        guard let way, let tint, let open, let place, let facing, let colour, let overhead else { return }
        // (Lightning swings the light round for a moment: the volume waits for the sun to come back.)
        if !flash {
            let c = simd_int3(Int32((eye.x / cell).rounded(.down)), Int32((eye.y / cell).rounded(.down)), Int32((eye.z / cell).rounded(.down)))
            let low = c &- n / 2
            boxMiddle = float3(Float(c.x), Float(c.y), Float(c.z)) * cell
            var b = BounceUniforms()
            b.wide = u.shadow.1
            b.overhead = overheadMatrix
            let s = u.sunDir
            let side = normalize(cross(abs(s.y) > 0.95 ? float3(1, 0, 0) : float3(0, 1, 0), s)), up = cross(s, side)
            // The small picture moves by whole texels.
            let step = LightField.captureTexel
            let sx = (dot(eye, side) / step).rounded() * step, sy = (dot(eye, up) / step).rounded() * step
            b.centre = float4(side * sx + up * sy + s * dot(eye, s), cell)
            b.side = float4(side, step)
            let wideTexel = 2 / (length(float3(b.wide.columns.0.x, b.wide.columns.1.x, b.wide.columns.2.x)) * Float(shadow.width))
            b.up = float4(up, Swift.max(wideTexel * 2, 0.2))
            b.sunDir = float4(s, 0)
            b.cell = simd_int4(low.x, low.y, low.z, 0)
            let ground = world?.lightGround
            b.city = float4(ground == nil ? 0 : 1, 0, 0, 0)
            let jump = fresh || distance(boxMiddle, boxLast) > cell * 6
            let keep = shadowKept && !jump ? captured : nil
            if let k = keep {
                b.wide = k.wide
                b.centre = k.centre
                b.side = k.side
                b.up = k.up
                b.sunDir = k.sunDir
            }
            captured = b
            guard let ce = cb.makeComputeCommandEncoder() else { return }
            ce.label = "bounce"
            ce.setBytes(&b, length: MemoryLayout<BounceUniforms>.stride, index: 0)
            ce.setComputePipelineState(capture)
            ce.setTexture(shadow, index: 0)
            ce.setTexture(place, index: 1)
            ce.setTexture(facing, index: 2)
            ce.setTexture(colour, index: 3)
            if let g = ground {
                ce.setBuffer(g.uniforms, offset: 0, index: 1)
                ce.setTexture(g.cover, index: 4)
                ce.setTexture(g.heights, index: 5)
                ce.setTexture(g.albedo, index: 6)
            } else {
                var none = CityUniforms()
                ce.setBytes(&none, length: Swift.min(MemoryLayout<CityUniforms>.stride, 4096), index: 1)
            }
            if keep == nil {
                ce.dispatchThreads(MTLSize(width: LightField.captureSize, height: LightField.captureSize, depth: 1), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
            }
            ce.setComputePipelineState(gather)
            ce.setTexture(way, index: 4)
            ce.setTexture(tint, index: 5)
            ce.setTexture(open, index: 6)
            ce.setTexture(overhead, index: 7)
            ce.setTexture(ground?.heights, index: 8)
            func gatherSlices(_ k: Int, keep: Float, turn: Int) {
                b.cell.w = Int32(k)
                b.city.z = keep
                b.sunDir.w = (Float(turn % 1024) * 0.6180340).truncatingRemainder(dividingBy: 1)
                ce.setBytes(&b, length: MemoryLayout<BounceUniforms>.stride, index: 0)
                ce.dispatchThreads(MTLSize(width: Int(n.x), height: Int(n.y), depth: Int(n.z) / 8), threadsPerThreadgroup: MTLSize(width: 8, height: 4, depth: 1))
            }
            if jump {
                // Somewhere else altogether (or another sun): all of it at once, several times over to smooth it.
                for round in 0..<6 {
                    for k in 0..<8 { gatherSlices(k, keep: Float(round) / Float(round + 1), turn: round) }
                }
                fresh = false
            } else {
                gatherSlices(frameIndex % 8, keep: 0.9, turn: frameIndex / 8)
            }
            boxLast = boxMiddle
            frameIndex += 1
            ce.endEncoding()
        }
        u.bounceBox = float4(boxMiddle, 1)
        u.bounceSize = float4(float3(Float(n.x), Float(n.y), Float(n.z)) * cell * 0.5, cell)
        u.bounceWay = unsafeBitCast(way.gpuResourceID, to: UInt64.self)
        u.bounceTint = unsafeBitCast(tint.gpuResourceID, to: UInt64.self)
        u.skyOpen = unsafeBitCast(open.gpuResourceID, to: UInt64.self)
        bounceOn = true
    }

    /// The volume is read through the frame's uniforms, not bound: every pass that shades has to say it uses it.
    func use(_ enc: MTLRenderCommandEncoder) {
        guard bounceOn, let way, let tint, let open else { return }
        enc.useResource(open, usage: .read, stages: .fragment)
        enc.useResource(way, usage: .read, stages: .fragment)
        enc.useResource(tint, usage: .read, stages: .fragment)
    }

    // MARK: over the finished scene

    /// Occlusion and contact shadows from the scene's depth, laid over the scene. False if it could not (the old way then).
    func encodeOcclusion(_ cb: MTLCommandBuffer, scene: MTLTexture, depth: MTLTexture, smoke: MTLTexture, post: PostUniforms,
                         view: float4x4, near: Float, sunDir: float3, sunColor: float3, strength: Float, step: Int, frame: FrameUniforms) -> Bool {
        guard let pAO, let pBlur, let pApply, strength > 0 else { return false }
        let w = Swift.max(scene.width / 2, 1), h = Swift.max(scene.height / 2, 1)
        if raw?.width != w || raw?.height != h {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: w, height: h, mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]
            d.storageMode = .private
            raw = device.makeTexture(descriptor: d)
            smooth = device.makeTexture(descriptor: d)
        }
        guard let raw, let smooth else { return false }
        var post = post
        post.texel = float2(1 / Float(depth.width), 1 / Float(depth.height))
        var u = LightPassUniforms(), frame = frame
        u.lens = float4(near, post.proj.columns.0.x, post.proj.columns.1.y, 0)
        u.size = float4(Float(depth.width), Float(depth.height), 1 / Float(depth.width), 1 / Float(depth.height))
        let s = view * float4(sunDir, 0)
        let bright = dot(sunColor, float3(0.3, 0.6, 0.1))
        // Only where the sun casts a shadow worth the name, and not at the middle step.
        u.sun = float4(s.x, s.y, s.z, step >= 3 ? simd_clamp((bright - 0.1) * 1.4, 0, 0.9) : 0)
        u.look = step >= 4 ? float4(2, 5, 1.7, strength) : step == 3 ? float4(2, 4, 1.7, strength) : float4(1, 4, 1.4, strength)
        func pass(_ target: MTLTexture, _ p: MTLRenderPipelineState, _ load: MTLLoadAction, _ textures: [MTLTexture]) {
            let rp = MTLRenderPassDescriptor()
            rp.colorAttachments[0].texture = target
            rp.colorAttachments[0].loadAction = load
            rp.colorAttachments[0].storeAction = .store
            guard let e = cb.makeRenderCommandEncoder(descriptor: rp) else { return }
            e.label = "light"
            e.setRenderPipelineState(p)
            e.setFragmentBytes(&post, length: MemoryLayout<PostUniforms>.stride, index: 0)
            e.setFragmentBytes(&u, length: MemoryLayout<LightPassUniforms>.stride, index: 1)
            if p === pApply { e.setFragmentBytes(&frame, length: MemoryLayout<FrameUniforms>.stride, index: 2) }
            for (i, t) in textures.enumerated() { e.setFragmentTexture(t, index: i) }
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            e.endEncoding()
        }
        pass(raw, pAO, .dontCare, [depth])
        pass(smooth, pBlur, .dontCare, [raw])
        pass(scene, pApply, .load, [smooth, depth, smoke])
        return true
    }
}
