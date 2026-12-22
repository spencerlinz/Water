import Foundation
import Metal
import simd

/// The rain as `WeatherFX` hands it to the renderer: how hard, how the wind carries it, what light its drops catch, and
/// what is over the ground round the eye, so that it stops at roofs and splashes where it lands.
struct RainField {
    /// How hard it rains, 0 to 1.
    var amount: Float
    /// The rain's own clock.
    var clock: Float
    /// What the wind adds to a drop's fall, m/s across.
    var wind: float3
    /// The light in a drop, with lightning in it.
    var light: float3
    /// The highest thing over each square round the eye (a roof, the ground, the water): `cells` a side, `cell` metres
    /// each, square (i, j) of the world at [(j & (cells - 1)) * cells + (i & (cells - 1))]. Not known yet: -1e9.
    var roofs: [Float]
    static let cells = 64
    static let cell: Float = 0.5
    /// The square the eye is in.
    var eyeCell: SIMD2<Int32>

    /// How many of the squares round the eye the rain falls through at a height.
    func openCells(above y: Float) -> Int { roofs.reduce(0) { $0 + ($1 > -1e8 && $1 < y ? 1 : 0) } }
}

/// What the weather's water draws on the GPU: rain falling (`Shaders/Gfx/RainFall.msl`), and what wet streets mirror of
/// what is on screen (`Shaders/Gfx/WetGround.msl`), on the graphics slider's two best steps.
final class RainPass {
    private let pDrop, pSheet, pSplash, pWet: MTLRenderPipelineState

    init?(device: MTLDevice, library: MTLLibrary) {
        func make(_ vs: String, _ fs: String, depth: Bool, blend: Bool) -> MTLRenderPipelineState? {
            guard let v = library.makeFunction(name: vs), let f = library.makeFunction(name: fs) else { return nil }
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = v
            d.fragmentFunction = f
            let a = d.colorAttachments[0]!
            a.pixelFormat = .rgba16Float
            if blend {
                a.isBlendingEnabled = true
                a.sourceRGBBlendFactor = .one
                a.sourceAlphaBlendFactor = .one
                a.destinationRGBBlendFactor = .oneMinusSourceAlpha
                a.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            if depth { d.depthAttachmentPixelFormat = .depth32Float }
            do { return try device.makeRenderPipelineState(descriptor: d) } catch {
                print("Pipeline \(vs)/\(fs) failed: \(error)")
                return nil
            }
        }
        guard let drop = make("rain_drop_vs", "rain_drop_fs", depth: true, blend: true),
              let sheet = make("rain_sheet_vs", "rain_sheet_fs", depth: true, blend: true),
              let splash = make("rain_splash_vs", "rain_splash_fs", depth: true, blend: true),
              let wet = make("fullscreen_vs", "wet_fs", depth: false, blend: false) else { return nil }
        pDrop = drop
        pSheet = sheet
        pSplash = splash
        pWet = wet
    }

    /// Whether wet ground gets the scene mirrored in it: on the two best steps, wherever it is wet (the last puddles of a
    /// grey day only on the best).
    static func mirrors(wet: Float, step: Int) -> Bool { step >= 4 ? wet > 0.02 : step == 3 && wet > 0.3 }

    /// Lays the scene's reflections over its wet ground: `copy` is the picture so far, `depth` its depth, `target` where
    /// the picture is (and stays). A pass of its own; the caller has ended the one before.
    /// (`copy` is the first of `mips`' sizes: the reflections' blur reads the smaller ones.)
    func encodeWetGround(_ cb: MTLCommandBuffer, target: MTLTexture, copy: MTLTexture, mips: MTLTexture, depth: MTLTexture, sky: MTLTexture, uniforms: inout FrameUniforms) {
        if let blit = cb.makeBlitCommandEncoder() {
            blit.copy(from: target, to: copy)
            blit.generateMipmaps(for: mips)
            blit.endEncoding()
        }
        let rp = MTLRenderPassDescriptor()
        rp.colorAttachments[0].texture = target
        rp.colorAttachments[0].loadAction = .load
        rp.colorAttachments[0].storeAction = .store
        guard let enc = cb.makeRenderCommandEncoder(descriptor: rp) else { return }
        enc.label = "wet ground"
        enc.setRenderPipelineState(pWet)
        enc.setFragmentBytes(&uniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)
        enc.setFragmentTexture(sky, index: 3)
        enc.setFragmentTexture(mips, index: 5)
        enc.setFragmentTexture(depth, index: 6)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
    }

    /// The falling rain, over the scene (depth tested, not written). The frame's uniforms are already bound at 1.
    func encodeRain(_ enc: MTLRenderCommandEncoder, _ field: RainField, eye: float3, right: float3, up: float3, fovY: Float, height: Int,
                    step: Int, upload: ([Float]) -> (MTLBuffer, Int)) {
        guard field.amount > 0 else { return }
        let (rb, ro) = upload(field.roofs)
        enc.setVertexBuffer(rb, offset: ro, index: 2)
        let pixel = 2 * tan(fovY * 0.5) / Float(Swift.max(height, 1))
        var u = [float4](repeating: .zero, count: 8)
        u[0] = float4(eye, field.clock)
        u[1] = float4(field.wind, field.amount)
        u[2] = float4(RainField.cell, Float(RainField.cells), Float(field.eyeCell.x), Float(field.eyeCell.y))
        u[3] = float4(field.light, 0)
        u[4] = float4(right, pixel)
        u[5] = float4(up, 0)
        func draw(_ p: MTLRenderPipelineState, _ count: Int, band: float4, look: float4) {
            guard count > 0 else { return }
            u[6] = band
            u[7] = look
            enc.setRenderPipelineState(p)
            enc.setVertexBytes(&u, length: u.count * MemoryLayout<float4>.stride, index: 0)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count)
        }
        // How much of it each step of the slider draws.
        let share: Float = [0.3, 0.4, 0.55, 0.8, 1][Swift.min(Swift.max(step, 0), 4)] * field.amount
        func n(_ full: Float) -> Int { Int(full * share) }
        if step >= 3 { draw(pSheet, n(34), band: float4(85, 0, 0, 0), look: float4(0, 0.085, 0, 0)) }
        draw(pDrop, n(13000), band: float4(34, 20, 12, 0.055), look: float4(0.007, 0.20, 3, 0))
        draw(pDrop, n(5200), band: float4(13, 9, 6, 0.045), look: float4(0.0045, 0.27, 2, 0))
        draw(pDrop, n(900), band: float4(4.5, 4, 3, 0.035), look: float4(0.0024, 0.34, 1, 0))
        draw(pSplash, n(1500), band: float4(13, 0, 0, 0), look: float4(0, 0.5, 0, 0))
    }
}
