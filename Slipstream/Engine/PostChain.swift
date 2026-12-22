import Foundation
import Metal
import QuartzCore
import simd

/// The picture from the scene's light to the screen (`Shaders/Gfx/Post.msl`): how bright it is taken (an eye adapting,
/// within bounds), bloom, the film curve with the weather's grade, and its edges smoothed: over time at the graphics
/// slider's top two steps (each frame drawn a fraction of a pixel to one side and gathered into the ones before), and by
/// `fxaa_fs` below that, on the first frame of a new view and in a digital sight.
///
/// The renderer calls it in this order: `begin` (before anything is drawn: the shift for this frame), `encodeVelocity`
/// (after the scene), `encode` (the rest).
final class PostChain {
    private let device: MTLDevice
    private let pMeter, pAdapt: MTLComputePipelineState
    private let pBright, pDown, pUp, pComposite, pFXAA, pTAA, pSharpen: MTLRenderPipelineState
    private let pVelocity, pVelocitySkin, pVelocitySkinDQ, pGlint: MTLRenderPipelineState

    /// Drawn to a window, frame after frame: the eye takes its time to adapt. Otherwise (pictures drawn offscreen) every
    /// frame is taken as bright as an eye used to it would, so the same view always comes out the same.
    var live = false
    /// Whether the picture is gathered over time at all (`--no-taa` turns it off, to compare).
    /// Whether frames are gathered into the ones before (a test that compares two pictures may turn it off).
    var allowed = !CommandLine.arguments.contains("--no-taa")

    // How bright it is: what the meter counted, and the exposure (`adapt_kernel`).
    private let bins, eye: MTLBuffer
    private var lastClock: CFTimeInterval = 0

    // The pictures.
    private var size = (w: 0, h: 0), firstGlow = 0
    private var ldr: MTLTexture!
    private var bloom: [MTLTexture] = []
    private var history: [MTLTexture] = []
    private var velocity: MTLTexture?

    // The last frame, to find what was where.
    private var last: Seen?
    private var now: Seen!
    /// Frames gathered since the view was last cut.
    private var gathered = 0
    private var over = false
    private var tick = 0

    private struct Seen {
        var eye = float3.zero
        var forward = float3(0, 0, -1)
        var fov: Float = 1
        var time: Float = 0
        /// The view with the eye at the origin, then the projection, unshifted: the world's, and the gun in hand's.
        var world = float4x4.identity
        var gun = float4x4.identity
        var items: [DrawItem] = [], gunItems: [DrawItem] = []
        var skins: [SkinItem] = [], gunSkins: [SkinItem] = []
    }

    /// The matrices a mover is drawn into the velocity picture with (`VelocityUniforms` in Post.msl).
    private struct Velocity {
        var now: float4x4
        var before: float4x4
        var shift: float4
    }
    private struct Meter {
        var look: float4
        var now: float4
    }

    init?(device: MTLDevice, library: MTLLibrary) {
        self.device = device
        func render(_ vs: String, _ fs: String, _ format: MTLPixelFormat, _ set: (MTLRenderPipelineColorAttachmentDescriptor) -> Void = { _ in }) -> MTLRenderPipelineState? {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: vs)
            d.fragmentFunction = library.makeFunction(name: fs)
            d.colorAttachments[0].pixelFormat = format
            set(d.colorAttachments[0]!)
            do { return try device.makeRenderPipelineState(descriptor: d) } catch {
                print("Pipeline \(vs)/\(fs) failed: \(error)")
                return nil
            }
        }
        func compute(_ name: String) -> MTLComputePipelineState? {
            library.makeFunction(name: name).flatMap { try? device.makeComputePipelineState(function: $0) }
        }
        guard let m = compute("meter_kernel"), let a = compute("adapt_kernel"),
              let bright = render("fullscreen_vs", "bloom_bright_fs", .rg11b10Float),
              let down = render("fullscreen_vs", "bloom_down_fs", .rg11b10Float),
              // Each level is mixed into the next larger one, so no light is made on the way up.
              let up = render("fullscreen_vs", "bloom_up_fs", .rg11b10Float, {
                  $0.isBlendingEnabled = true
                  $0.sourceRGBBlendFactor = .blendAlpha
                  $0.destinationRGBBlendFactor = .oneMinusBlendAlpha
              }),
              let composite = render("fullscreen_vs", "composite_fs", .rgb10a2Unorm),
              let fxaa = render("fullscreen_vs", "fxaa_fs", .bgra8Unorm),
              let taa = render("fullscreen_vs", "taa_fs", .rgba16Float),
              let sharpen = render("fullscreen_vs", "sharpen_fs", .bgra8Unorm),
              let vel = render("velocity_vs", "velocity_fs", .rgba16Float),
              let velSkin = render("velocity_skin_vs", "velocity_fs", .rgba16Float),
              let velSkinDQ = render("velocity_skin_dq_vs", "velocity_fs", .rgba16Float),
              let glint = render("glint_vs", "glint_fs", .rgba16Float, {
                  $0.writeMask = .blue
                  $0.isBlendingEnabled = true
                  $0.rgbBlendOperation = .max
                  $0.sourceRGBBlendFactor = .one
                  $0.destinationRGBBlendFactor = .one
              }),
              let b = device.makeBuffer(length: 64 * 4, options: .storageModeShared),
              let e = device.makeBuffer(length: 16, options: .storageModeShared) else { return nil }
        (pMeter, pAdapt, pBright, pDown, pUp, pComposite, pFXAA, pTAA, pSharpen) = (m, a, bright, down, up, composite, fxaa, taa, sharpen)
        (pVelocity, pVelocitySkin, pVelocitySkinDQ, pGlint) = (vel, velSkin, velSkinDQ, glint)
        (bins, eye) = (b, e)
        memset(bins.contents(), 0, bins.length)
        memset(eye.contents(), 0, eye.length)
    }

    /// Another light or another map: nothing seen so far is any use, and the eye starts afresh.
    func cut() {
        gathered = 0
        last = nil
        settle = true
    }
    private var settle = true
    private var lastEye = float3.zero

    private func resize(_ w: Int, _ h: Int, step: Int) {
        // The glow's first and dearest level is left out at the lower steps.
        let first = step >= 3 ? 1 : 2
        guard size != (w, h) || first != firstGlow else { return }
        (size, firstGlow) = ((w, h), first)
        ldr = target(.rgb10a2Unorm, w, h)
        bloom = (first...6).map { target(.rg11b10Float, Swift.max(w >> $0, 2), Swift.max(h >> $0, 2)) }
        history = []
        velocity = nil
        gathered = 0
        last = nil
    }

    private func target(_ f: MTLPixelFormat, _ w: Int, _ h: Int) -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: w, height: h, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .private
        return device.makeTexture(descriptor: d)!
    }

    // MARK: before the scene

    /// Starts a frame of `width` by `height`: how far to shift the picture, as a matrix to put before the projection.
    func begin(_ f: RenderFrame, width: Int, height: Int, view: float4x4, proj: float4x4, gunProj: float4x4, forward: float3, step: Int) -> float4x4 {
        resize(width, height, step: step)
        over = step >= 3 && allowed
        shift = .zero
        guard over else {
            last = nil
            gathered = 0
            return .identity
        }
        if history.isEmpty {
            history = [target(.rgba16Float, width, height), target(.rgba16Float, width, height)]
            velocity = target(.rgba16Float, width, height)
        }
        var turn = view
        turn.columns.3 = float4(0, 0, 0, 1)
        now = Seen(eye: f.eye, forward: forward, fov: f.fovY, time: f.time, world: proj * turn, gun: gunProj * turn,
                   items: f.items, gunItems: f.vmItems, skins: f.skins, gunSkins: f.vmSkins)
        if let l = last {
            // A cut: somewhere else, turned round at once, or a scope snapped to the eye.
            let zoom = tan(l.fov * 0.5) / tan(now.fov * 0.5)
            if length(now.eye - l.eye) > 8 || dot(now.forward, l.forward) < 0.8 || zoom > 1.6 || zoom < 0.6 || abs(now.time - l.time) > 0.6 {
                last = nil
            }
        }
        if last == nil { gathered = 0 }
        // No shift on the first frame, which stands on its own, or in a digital sight, whose marks are laid on after.
        guard gathered > 0, f.sightOn <= 0.001 else { return .identity }
        tick = (tick + 1) % 8
        shift = float2(PostChain.halton(tick + 1, 2) - 0.5, PostChain.halton(tick + 1, 3) - 0.5)
        var m = float4x4.identity
        m.columns.3 = float4(shift.x * 2 / Float(width), -shift.y * 2 / Float(height), 0, 1)
        return m
    }
    /// How far this frame is shifted, in pixels, right and down.
    private var shift = float2.zero

    private static func halton(_ index: Int, _ base: Int) -> Float {
        var f: Float = 1, r: Float = 0, i = index
        while i > 0 {
            f /= Float(base)
            r += f * Float(i % base)
            i /= base
        }
        return r
    }

    // MARK: after the scene

    /// Draws what moves by itself into the velocity picture: people, mechs, whatever else has moved since the last frame,
    /// the gun in hand; and the particles, as places not to trust the past. (Everything else moves only as the camera does.)
    /// - Parameters:
    ///   - depth: the scene's.
    ///   - scene, gun: this frame's matrices for the world and the gun in hand, as they were drawn.
    ///   - palettes, gunPalettes: where each of `f.skins`' and `f.vmSkins`' joints are; `upload` puts another's there.
    ///   - glints: the particles drawn, each a buffer, an offset, a count and whether it is by the gun.
    ///   - seen: whether a ball is in view.
    func encodeVelocity(_ cb: MTLCommandBuffer, depth: MTLTexture, scene: float4x4, gun: float4x4,
                        palettes: [(MTLBuffer, Int)], gunPalettes: [(MTLBuffer, Int)], upload: (SkinItem) -> (MTLBuffer, Int),
                        glints: [(buffer: MTLBuffer, offset: Int, count: Int, gun: Bool)], seen: (float3, Float) -> Bool) {
        guard over, let velocity, gathered > 0, let last else { return }
        let rp = MTLRenderPassDescriptor()
        rp.colorAttachments[0].texture = velocity
        rp.colorAttachments[0].loadAction = .clear
        rp.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        rp.colorAttachments[0].storeAction = .store
        guard let e = cb.makeRenderCommandEncoder(descriptor: rp) else { return }
        e.label = "velocity"
        e.setCullMode(.none)
        e.setFragmentTexture(depth, index: 0)
        let offset = float4(shift.x * 2 / Float(size.w), -shift.y * 2 / Float(size.h), 1, 0)

        func relative(_ m: float4x4, _ eye: float3) -> float4x4 {
            var r = m
            r.columns.3 = float4(m.columns.3.x - eye.x, m.columns.3.y - eye.y, m.columns.3.z - eye.z, 1)
            return r
        }
        func matrices(_ m: float4x4, _ was: float4x4?, gun: Bool) -> Velocity {
            Velocity(now: (gun ? now.gun : now.world) * relative(m, now.eye),
                     before: was.map { (gun ? last.gun : last.world) * relative($0, last.eye) } ?? .identity,
                     shift: float4(offset.x, offset.y, was == nil ? 0 : 1, 0))
        }
        /// Which of the last frame's things of the same shape this one was: the one in its place in the list if that
        /// hasn't stirred, else the nearest.
        func match(_ at: float3, _ list: [Int]?, _ place: (Int) -> float3) -> Int? {
            var best: Int?, d: Float = 4
            for i in list ?? [] {
                let l = length(place(i) - at)
                if l < d { (best, d) = (i, l) }
            }
            return best
        }

        func draw(items: [DrawItem], before: [DrawItem], gun: Bool) {
            var byModel: [ObjectIdentifier: [Int]]?
            var begun = false
            for (k, item) in items.enumerated() where item.visibleInScene && item.cloak == 0 {
                if k < before.count, before[k].model === item.model, !gun, before[k].matrix == item.matrix { continue }
                if !gun {
                    let b = item.model.bounds
                    guard seen(item.matrix.transformPoint(b.center), length(b.size) * 0.5 * Swift.max(length(item.matrix.columns.0), 1)) else { continue }
                }
                if byModel == nil {
                    byModel = [:]
                    for (i, b) in before.enumerated() { byModel![ObjectIdentifier(b.model), default: []].append(i) }
                }
                let was = match(item.matrix.translation, byModel![ObjectIdentifier(item.model)]) { before[$0].matrix.translation }
                if let was, !gun, before[was].matrix == item.matrix { continue }
                if !begun { e.setRenderPipelineState(pVelocity) }
                begun = true
                var v = matrices(item.matrix, was.map { before[$0].matrix }, gun: gun)
                e.setVertexBytes(&v, length: MemoryLayout<Velocity>.stride, index: 1)
                e.setVertexBuffer(item.model.vertexBuffer, offset: 0, index: 0)
                for sub in item.model.submeshes {
                    e.drawIndexedPrimitives(type: .triangle, indexCount: sub.indexCount, indexType: .uint32,
                                            indexBuffer: item.model.indexBuffer, indexBufferOffset: sub.indexStart * 4)
                }
            }
        }
        func draw(skins: [SkinItem], before: [SkinItem], palettes: [(MTLBuffer, Int)], gun: Bool) {
            var byOutfit: [ObjectIdentifier: [Int]] = [:]
            for (i, b) in before.enumerated() { byOutfit[ObjectIdentifier(b.outfit), default: []].append(i) }
            for (k, s) in skins.enumerated() where s.visibleInScene {
                let place = s.matrix.translation
                if !gun {
                    // Off the picture, or a few pixels tall: the camera's movement is near enough.
                    let far = length(place - now.eye)
                    guard far * tan(now.fov * 0.5) < 260, seen(place + float3(0, 0.9, 0), 1.6) else { continue }
                }
                let was = match(place, byOutfit[ObjectIdentifier(s.outfit)]) { before[$0].matrix.translation }
                let old = was.map { before[$0] }
                if let old, !gun, old.matrix == s.matrix, old.palette == s.palette { continue }
                e.setRenderPipelineState(s.dualQuaternion ? pVelocitySkinDQ : pVelocitySkin)
                var v = matrices(s.matrix, old?.matrix, gun: gun)
                e.setVertexBytes(&v, length: MemoryLayout<Velocity>.stride, index: 1)
                e.setVertexBuffer(s.outfit.vertexBuffer, offset: 0, index: 0)
                e.setVertexBuffer(s.outfit.skinBuffer, offset: 0, index: 3)
                e.setVertexBuffer(palettes[k].0, offset: palettes[k].1, index: 4)
                let p = old.map { $0.palette.count == s.palette.count && $0.dualQuaternion == s.dualQuaternion ? upload($0) : palettes[k] } ?? palettes[k]
                e.setVertexBuffer(p.0, offset: p.1, index: 6)
                var chain = s.hairChain.count == Int(HAIR_SEGMENTS) * 3 ? s.hairChain : [float4](repeating: float4(0, 0, 0, 1), count: Int(HAIR_SEGMENTS) * 3)
                e.setVertexBytes(&chain, length: chain.count * MemoryLayout<float4>.stride, index: 5)
                for part in s.outfit.parts {
                    if s.suit && (part.alphaCut > 0 || s.suitHides.contains(part.name)) { continue }
                    if let z = s.zombie, z.hides(part) { continue }
                    var u = DrawUniforms()
                    u.hairChain = part.sways && !s.hairChain.isEmpty ? float4(1, 0, 0, 0) : .zero
                    e.setVertexBytes(&u, length: MemoryLayout<DrawUniforms>.stride, index: 2)
                    e.drawIndexedPrimitives(type: .triangle, indexCount: part.count, indexType: .uint32,
                                            indexBuffer: s.outfit.indexBuffer, indexBufferOffset: part.start * 4)
                }
            }
        }
        draw(items: now.items, before: last.items, gun: false)
        draw(skins: now.skins, before: last.skins, palettes: palettes, gun: false)
        draw(items: now.gunItems, before: last.gunItems, gun: true)
        draw(skins: now.gunSkins, before: last.gunSkins, palettes: gunPalettes, gun: true)

        if !glints.isEmpty {
            e.setRenderPipelineState(pGlint)
            e.setVertexBuffer(eye, offset: 0, index: 2)
            for g in glints {
                var m = g.gun ? gun : scene
                e.setVertexBytes(&m, length: MemoryLayout<float4x4>.stride, index: 1)
                e.setVertexBuffer(g.buffer, offset: g.offset, index: 0)
                e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: g.count)
            }
        }
        e.endEncoding()
    }

    /// The rest, from the scene's light (`scene`, its `depth`) to the finished picture in `out`. `post` comes filled in but
    /// for what is this chain's own.
    func encode(_ cb: MTLCommandBuffer, _ f: RenderFrame, environment: MapEnvironment, post uniforms: PostUniforms,
                scene: MTLTexture, depth: MTLTexture, ao: MTLTexture, smokeCover: MTLTexture, sightMask: MTLTexture, out: MTLTexture) {
        var post = uniforms
        // Which of `pictureLooks` (Post.msl) it is taken with: the weather's, or for a map's own light 0, or 8 for a night's.
        let look = environment.weather.map { Float($0.rawValue) } ?? (environment.skyFile.contains("night") ? 8 : 0)
        post.lens = float4(look, f.time.truncatingRemainder(dividingBy: 61), 0, 0)

        // How bright to take it.
        let clock = CACurrentMediaTime()
        let gone = Float(Swift.min(clock - lastClock, 0.25))
        if length(f.eye - lastEye) > 40 { settle = true }
        var meter = Meter(look: float4(look, 0, 0, 0), now: float4(f.exposure, live && !settle ? gone : -1, 160, 90))
        (lastClock, lastEye, settle) = (clock, f.eye, false)
        if let e = cb.makeComputeCommandEncoder() {
            e.label = "exposure"
            e.setComputePipelineState(pMeter)
            e.setBytes(&meter, length: MemoryLayout<Meter>.stride, index: 0)
            e.setBuffer(bins, offset: 0, index: 1)
            e.setBuffer(eye, offset: 0, index: 2)
            e.setTexture(scene, index: 0)
            e.setTexture(depth, index: 1)
            e.dispatchThreads(MTLSize(width: 160, height: 90, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 10, depth: 1))
            e.setComputePipelineState(pAdapt)
            e.dispatchThreads(MTLSize(width: 1, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 1, height: 1, depth: 1))
            e.endEncoding()
        }

        func pass(_ target: MTLTexture, _ pipeline: MTLRenderPipelineState, from: MTLTexture, load: MTLLoadAction = .dontCare, _ set: (MTLRenderCommandEncoder) -> Void = { _ in }) {
            let rp = MTLRenderPassDescriptor()
            rp.colorAttachments[0].texture = target
            rp.colorAttachments[0].loadAction = load
            rp.colorAttachments[0].storeAction = .store
            guard let e = cb.makeRenderCommandEncoder(descriptor: rp) else { return }
            e.setRenderPipelineState(pipeline)
            post.texel = float2(1 / Float(from.width), 1 / Float(from.height))
            e.setFragmentBytes(&post, length: MemoryLayout<PostUniforms>.stride, index: 0)
            e.setFragmentBuffer(eye, offset: 0, index: 1)
            e.setFragmentTexture(from, index: 0)
            set(e)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            e.endEncoding()
        }

        // Gathered into the frames before it.
        var picture = scene
        if over {
            if let last, gathered > 0 {
                var to = float4x4.identity
                to.columns.3 = float4(now.eye - last.eye, 1)
                post.reproject = last.world * to * now.world.inverse
            }
            post.jitter = float4(shift.x, shift.y, 1 / Float(gathered + 1), gathered > 0 ? 1 : 0)
            let (into, before) = (history[tock], history[1 - tock])
            pass(into, pTAA, from: scene) {
                $0.setFragmentTexture(before, index: 1)
                $0.setFragmentTexture(depth, index: 2)
                $0.setFragmentTexture(velocity, index: 3)
                $0.setFragmentTexture(ao, index: 4)
                $0.setFragmentTexture(smokeCover, index: 5)
            }
            tock = 1 - tock
            picture = into
            // It has the ambient occlusion in it now.
            post.aoStrength = 0
        }

        pass(bloom[0], pBright, from: picture)
        for i in 1..<bloom.count { pass(bloom[i], pDown, from: bloom[i - 1]) }
        for i in stride(from: bloom.count - 1, to: 0, by: -1) {
            pass(bloom[i - 1], pUp, from: bloom[i], load: .load) { $0.setBlendColor(red: 0, green: 0, blue: 0, alpha: 0.6) }
        }
        pass(ldr, pComposite, from: picture) {
            $0.setFragmentTexture(ao, index: 1)
            $0.setFragmentTexture(bloom[0], index: 2)
            $0.setFragmentTexture(sightMask, index: 3)
            $0.setFragmentTexture(depth, index: 4)
            $0.setFragmentTexture(smokeCover, index: 5)
        }
        // A view's first frames, and a digital sight's screen, have their edges smoothed as they stand.
        pass(out, over && gathered > 1 && f.sightOn <= 0.001 ? pSharpen : pFXAA, from: ldr)

        if over {
            last = now
            gathered += 1
        }
        if PostChain.report {
            cb.addCompletedHandler { [eye] _ in
                let s = eye.contents().assumingMemoryBound(to: Float.self)
                print(String(format: "exposure %.2f (the map's %.2f), read %.3f", s[0], f.exposure, s[2]))
            }
        }
    }
    private var tock = 0
    /// `POST_REPORT=1` in the environment: the exposure of every frame drawn, printed.
    private static let report = ProcessInfo.processInfo.environment["POST_REPORT"] != nil
}
