import Foundation
import Metal
import MetalKit

/// The natural ground's materials (`Shaders/Gfx/Ground.msl`): colour with height, and lean, roughness and sky light, a layer
/// each, and a picture of smooth noise. The rock and soil are made by `Tools/build_ground.py`; the last two layers are the
/// city's own grass textures, whose height is taken from how light they are.
final class GroundMaterials {
    let colour: MTLTexture
    let relief: MTLTexture
    let noise: MTLTexture
    static let size = 1024
    /// In the shader's order (`GL_CLIFF`...).
    static let layers = ["ground/cliff", "ground/pavement", "ground/gravel", "ground/scree", "ground/caliche", "ground/soil", "ground/litter", "turf", "drygrass"]
    /// The fragment texture slots they are bound at, clear of everything else's.
    static let slot = 20

    init?(device: MTLDevice, queue: MTLCommandQueue, library: MTLLibrary) {
        let dir = AssetPath.root.appendingPathComponent("textures")
        let names = GroundMaterials.layers
        let kinds = ["diff", "nor", "arm"]
        let loader = MTKTextureLoader(device: device)
        var sources = [MTLTexture?](repeating: nil, count: names.count * 3)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: names.count * 3) { i in
            let opts: [MTKTextureLoader.Option: Any] = [
                .SRGB: i % 3 == 0, .generateMipmaps: true, .allocateMipmaps: true, .origin: MTKTextureLoader.Origin.topLeft,
                .textureUsage: MTLTextureUsage.shaderRead.rawValue, .textureStorageMode: MTLStorageMode.private.rawValue,
            ]
            let t = try? loader.newTexture(URL: dir.appendingPathComponent("\(names[i / 3])_\(kinds[i % 3]).jpg"), options: opts)
            lock.lock()
            sources[i] = t
            lock.unlock()
        }
        guard let noise = try? loader.newTexture(URL: dir.appendingPathComponent("ground/noise.png"), options: [
            .SRGB: false, .generateMipmaps: true, .allocateMipmaps: true, .origin: MTKTextureLoader.Origin.topLeft,
        ]) else {
            print("ground materials: noise.png is missing")
            return nil
        }
        self.noise = noise
        func array(_ format: MTLPixelFormat) -> MTLTexture? {
            let d = MTLTextureDescriptor()
            d.textureType = .type2DArray
            d.pixelFormat = format
            d.width = GroundMaterials.size
            d.height = GroundMaterials.size
            d.arrayLength = names.count
            d.mipmapLevelCount = Int(log2(Double(GroundMaterials.size))) + 1
            d.usage = [.shaderRead, .renderTarget]
            d.storageMode = .private
            return device.makeTexture(descriptor: d)
        }
        func pipeline(_ fs: String, _ format: MTLPixelFormat) -> MTLRenderPipelineState? {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: "fullscreen_vs")
            d.fragmentFunction = library.makeFunction(name: fs)
            d.colorAttachments[0].pixelFormat = format
            return try? device.makeRenderPipelineState(descriptor: d)
        }
        guard let ca = array(.rgba8Unorm_srgb), let ra = array(.rgba8Unorm), let pa = pipeline("ground_pack_a_fs", .rgba8Unorm_srgb),
              let pb = pipeline("ground_pack_b_fs", .rgba8Unorm), let cb = queue.makeCommandBuffer() else { return nil }
        colour = ca
        relief = ra
        for i in names.indices {
            guard let diff = sources[i * 3], let nor = sources[i * 3 + 1], let arm = sources[i * 3 + 2] else {
                print("ground materials: \(names[i]) is missing")
                return nil
            }
            for pass in 0..<2 {
                let rp = MTLRenderPassDescriptor()
                rp.colorAttachments[0].texture = pass == 0 ? ca : ra
                rp.colorAttachments[0].slice = i
                rp.colorAttachments[0].loadAction = .dontCare
                rp.colorAttachments[0].storeAction = .store
                guard let enc = cb.makeRenderCommandEncoder(descriptor: rp) else { continue }
                enc.setRenderPipelineState(pass == 0 ? pa : pb)
                let w = Double((pass == 0 ? diff : nor).width)
                var how = SIMD2<Float>(names[i].hasPrefix("ground/") ? 0 : 1, Float(Swift.max(0, log2(w / Double(GroundMaterials.size)))))
                enc.setFragmentBytes(&how, length: MemoryLayout<SIMD2<Float>>.stride, index: 0)
                enc.setFragmentTexture(pass == 0 ? diff : nor, index: 0)
                enc.setFragmentTexture(pass == 0 ? nor : arm, index: 1)
                enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                enc.endEncoding()
            }
        }
        if let blit = cb.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: ca)
            blit.generateMipmaps(for: ra)
            blit.endEncoding()
        }
        cb.commit()
        cb.waitUntilCompleted()
    }

    /// Sets up to draw a small map's hills (`scene_ground_fs`) as `kind`; false when they can't be.
    func begin(_ enc: MTLRenderCommandEncoder, _ pipeline: MTLRenderPipelineState?, kind: UInt32) -> Bool {
        guard let pipeline else { return false }
        enc.setRenderPipelineState(pipeline)
        bind(enc)
        // `GroundKind`: the tints of the turf and the dry grass, and the kind.
        var what: (SIMD4<Float>, SIMD4<Float>, SIMD4<UInt32>) = (SIMD4(0.62, 0.70, 0.46, 1), SIMD4(0.86, 0.80, 0.62, 1), SIMD4(kind, 0, 0, 0))
        enc.setFragmentBytes(&what, length: MemoryLayout.size(ofValue: what), index: 3)
        return true
    }

    func bind(_ enc: MTLRenderCommandEncoder) {
        enc.setFragmentTexture(colour, index: GroundMaterials.slot)
        enc.setFragmentTexture(relief, index: GroundMaterials.slot + 1)
        enc.setFragmentTexture(noise, index: GroundMaterials.slot + 2)
    }
}
