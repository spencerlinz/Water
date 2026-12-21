import Foundation
import Metal
import simd

/// The four ways a tree is drawn (`Shaders/Vegetation.msl`), for the big maps' `Vegetation` and the team maps' `Grove`.
struct TreePipelines {
    let mesh, meshShadow, impostor, impostorShadow: MTLRenderPipelineState

    init?(device: MTLDevice, library: MTLLibrary) {
        func make(_ vs: String, _ fs: String, color: Bool) -> MTLRenderPipelineState? {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: vs)
            d.fragmentFunction = library.makeFunction(name: fs)
            if color { d.colorAttachments[0].pixelFormat = .rgba16Float }
            d.depthAttachmentPixelFormat = .depth32Float
            return d.vertexFunction == nil ? nil : try? device.makeRenderPipelineState(descriptor: d)
        }
        guard let a = make("veg_vs", "veg_fs", color: true), let b = make("veg_shadow_vs", "veg_shadow_fs", color: false),
              let c = make("imp_vs", "imp_fs", color: true), let d = make("imp_shadow_vs", "imp_shadow_fs", color: false) else { return nil }
        (mesh, meshShadow, impostor, impostorShadow) = (a, b, c, d)
    }
}

/// Trees seen from far off: each tree model drawn at launch from 8 x 8 directions over the upper half of a sphere round it
/// (hemi-octahedral: the views spread evenly from level to straight down), its colour and coverage in one picture, its
/// normals and sky light in another half as fine.
struct TreeImpostors {
    static let frames = 8
    static let frameSize = 128

    let albedo: MTLTexture
    let normal: MTLTexture
    /// For each layer, the height of the middle of its views and their radius (`ImpLayer`).
    let layers: MTLBuffer

    init?(device: MTLDevice, queue: MTLCommandQueue, library: MTLLibrary, meshes: [VegMesh]) {
        let N = TreeImpostors.frames, F = TreeImpostors.frameSize, S = N * F
        guard !meshes.isEmpty else { return nil }
        func texture(_ size: Int, layers: Int) -> MTLTexture? {
            let d = MTLTextureDescriptor()
            d.textureType = .type2DArray
            d.pixelFormat = .rgba8Unorm
            d.width = size
            d.height = size
            d.arrayLength = layers
            // Down to 4 pixels a view: any smaller and neighbouring views run into each other.
            d.mipmapLevelCount = Int(log2(Double(size))) - 4
            d.usage = [.shaderRead, .renderTarget]
            d.storageMode = .private
            return device.makeTexture(descriptor: d)
        }
        let dd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: S, height: S, mipmapped: false)
        dd.usage = .renderTarget
        dd.storageMode = .private
        let pd = MTLRenderPipelineDescriptor()
        pd.vertexFunction = library.makeFunction(name: "veg_bake_vs")
        pd.fragmentFunction = library.makeFunction(name: "veg_bake_fs")
        pd.colorAttachments[0].pixelFormat = .rgba8Unorm
        pd.colorAttachments[1].pixelFormat = .rgba8Unorm
        pd.depthAttachmentPixelFormat = .depth32Float
        let ds = MTLDepthStencilDescriptor()
        ds.depthCompareFunction = .lessEqual
        ds.isDepthWriteEnabled = true
        guard let albedo = texture(S, layers: meshes.count), let normal = texture(S / 2, layers: meshes.count), let full = texture(S, layers: 1),
              let depth = device.makeTexture(descriptor: dd), let write = device.makeDepthStencilState(descriptor: ds),
              let bake = try? device.makeRenderPipelineState(descriptor: pd) else { return nil }
        var dims: [float4] = []
        for (layer, mesh) in meshes.enumerated() {
            guard let cb = queue.makeCommandBuffer() else { return nil }
            let mid = (mesh.boundsMin.y + mesh.boundsMax.y) * 0.5
            let R = mesh.viewRadius * 1.02
            dims.append(float4(mid, R, 0, 0))
            let rp = MTLRenderPassDescriptor()
            rp.colorAttachments[0].texture = albedo
            rp.colorAttachments[0].slice = layer
            rp.colorAttachments[1].texture = full
            for k in 0..<2 {
                rp.colorAttachments[k].loadAction = .clear
                rp.colorAttachments[k].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
                rp.colorAttachments[k].storeAction = .store
            }
            rp.depthAttachment.texture = depth
            rp.depthAttachment.loadAction = .clear
            rp.depthAttachment.clearDepth = 1
            rp.depthAttachment.storeAction = .dontCare
            guard let enc = cb.makeRenderCommandEncoder(descriptor: rp) else { return nil }
            enc.setRenderPipelineState(bake)
            enc.setDepthStencilState(write)
            enc.setCullMode(.none)
            enc.setVertexBuffer(mesh.vertexBuffer, offset: 0, index: 0)
            let C = float3(0, mid, 0)
            for j in 0..<N {
                for i in 0..<N {
                    let a = Float(i) / Float(N - 1) * 2 - 1, b = Float(j) / Float(N - 1) * 2 - 1
                    let px = (a + b) * 0.5, pz = (a - b) * 0.5
                    let D = normalize(float3(px, Swift.max(0, 1 - abs(px) - abs(pz)), pz))
                    let view = float4x4.lookAt(eye: C + D * R * 2, target: C, up: float3(0, 1, 0))
                    var vp = float4x4.ortho(left: -R, right: R, bottom: -R, top: R, near: 0.01, far: R * 4) * view
                    enc.setViewport(MTLViewport(originX: Double(i * F), originY: Double(j * F), width: Double(F), height: Double(F), znear: 0, zfar: 1))
                    enc.setScissorRect(MTLScissorRect(x: i * F, y: j * F, width: F, height: F))
                    enc.setVertexBytes(&vp, length: MemoryLayout<float4x4>.stride, index: 1)
                    for part in mesh.parts {
                        var m = part.material
                        enc.setFragmentBytes(&m, length: MemoryLayout<VegMaterialGPU>.stride, index: 2)
                        enc.setFragmentTexture(part.albedo, index: 0)
                        enc.drawIndexedPrimitives(type: .triangle, indexCount: part.count, indexType: .uint32, indexBuffer: mesh.indexBuffer,
                                                  indexBufferOffset: part.start * 4)
                    }
                }
            }
            enc.endEncoding()
            if let blit = cb.makeBlitCommandEncoder() {
                blit.generateMipmaps(for: full)
                for level in 0..<normal.mipmapLevelCount {
                    let s = (S / 2) >> level
                    blit.copy(from: full, sourceSlice: 0, sourceLevel: level + 1 < full.mipmapLevelCount ? level + 1 : level, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                              sourceSize: MTLSize(width: s, height: s, depth: 1), to: normal, destinationSlice: layer, destinationLevel: level,
                              destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
                }
                blit.endEncoding()
            }
            cb.commit()
        }
        guard let cb = queue.makeCommandBuffer(), let blit = cb.makeBlitCommandEncoder(),
              let lb = device.makeBuffer(bytes: dims, length: dims.count * MemoryLayout<float4>.stride, options: .storageModeShared) else { return nil }
        blit.generateMipmaps(for: albedo)
        blit.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
        (self.albedo, self.normal, layers) = (albedo, normal, lb)
    }
}

/// A team map's trees, drawn as the big maps' are: a full mesh close up, a lighter one further out, an impostor past that,
/// swaying in the wind and throwing shade with gaps in it. The map places them as props (`fr_*`, `cl_*`); the simple models of
/// those names are still what is bumped into and shot (`TreeTrunks`), and `MapBuilder` hands their places here instead of
/// drawing them.
final class Grove {
    struct Tree {
        var name: String
        var position: float3
        var yaw: Float
        var scale: Float
        /// How much sky it stands under, 0 to 1.
        var sky: Float
    }

    /// The props that are trees with a model here (`trees.json`, "props").
    /// None with SLIPSTREAM_VEG_OFF=grove: the simple models are drawn then, to compare with.
    static let names: Set<String> = Vegetation.off.contains("grove") ? [] : Set((VegetationLoader.manifest("trees.json")?["props"] as? [String: Any] ?? [:]).keys)

    private struct Stand {
        var instance: Vegetation.VegInstanceGPU
        var position: float3
        var height: Float
        var radius: Float
        var size: Float
        var model: Int
    }
    private let models: [(near: VegMesh, far: VegMesh)]
    private let stands: [Stand]
    private let pipelines: TreePipelines
    private let impostors: TreeImpostors
    private let impInstances: MTLBuffer
    private var ring: [MTLBuffer] = []
    private var offset = 0
    private var turn = 0
    private var frame = Vegetation.VegFrameGPU()
    private var scene: [Batch] = [], shadow: [[Batch]] = [[], []]
    private let blank: MTLTexture
    private struct Batch {
        let mesh: VegMesh
        let buffer: MTLBuffer
        let offset: Int
        let count: Int
    }

    init?(device: MTLDevice, queue: MTLCommandQueue, library: MTLLibrary, textures: TextureLibrary, trees: [Tree]) {
        guard !trees.isEmpty, let entries = VegetationLoader.manifest("trees.json")?["props"] as? [String: [String: Any]],
              let pipelines = TreePipelines(device: device, library: library) else { return nil }
        var index: [String: Int] = [:]
        var models: [(near: VegMesh, far: VegMesh)] = []
        for name in Set(trees.map(\.name)).sorted() {
            guard let e = entries[name], let l0 = e["lod0"] as? String, let l1 = e["lod1"] as? String,
                  let near = VegetationLoader.load(l0, device: device, textures: textures, windAmp: 0.28),
                  let far = VegetationLoader.load(l1, device: device, textures: textures, windAmp: 0.28) else { return nil }
            index[name] = models.count
            models.append((near, far))
        }
        guard let impostors = TreeImpostors(device: device, queue: queue, library: library, meshes: models.map(\.near)) else { return nil }
        var stands: [Stand] = [], imps: [Vegetation.ImpInstanceGPU] = []
        for t in trees {
            guard let m = index[t.name] else { continue }
            let mesh = models[m].near
            let c = cos(t.yaw) * t.scale, s = sin(t.yaw) * t.scale
            let size = simd_clamp(mesh.height * t.scale / 12, 0.75, 1.7)
            let phase = PlaceHash.unit(t.position.x, t.position.z, 3) * 6.28
            stands.append(Stand(instance: .init(r0: float4(c, 0, s, t.position.x), r1: float4(0, t.scale, 0, t.position.y),
                                                r2: float4(-s, 0, c, t.position.z), p: float4(0, 2, t.sky, phase)),
                                position: t.position, height: mesh.height * t.scale, radius: mesh.viewRadius * t.scale, size: size, model: m))
            imps.append(.init(posScale: float4(t.position, t.scale), info: float4(Float(m), t.yaw, t.sky, 1 / size)))
        }
        let bytes = Swift.max(1, stands.count) * 6 * (MemoryLayout<Vegetation.VegInstanceGPU>.stride) + 256 * 64
        for _ in 0..<3 { if let b = device.makeBuffer(length: bytes, options: .storageModeShared) { ring.append(b) } }
        guard ring.count == 3, let ib = device.makeBuffer(bytes: imps, length: imps.count * MemoryLayout<Vegetation.ImpInstanceGPU>.stride,
                                                          options: .storageModeShared) else { return nil }
        (self.models, self.stands, self.pipelines, self.impostors, impInstances) = (models, stands, pipelines, impostors, ib)
        blank = textures.white
        print("grove: \(stands.count) trees of \(models.count) kinds")
    }

    private func upload(_ list: [Vegetation.VegInstanceGPU]) -> (MTLBuffer, Int)? {
        let n = list.count * MemoryLayout<Vegetation.VegInstanceGPU>.stride, at = (offset + 255) & ~255
        let b = ring[turn % 3]
        guard n > 0, at + n <= b.length else { return nil }
        offset = at + n
        list.withUnsafeBytes { (b.contents() + at).copyMemory(from: $0.baseAddress!, byteCount: n) }
        return (b, at)
    }

    /// Which trees are drawn at which level from `eye`, and which throw shade into each cascade.
    func prepare(eye: float3, viewProj: float4x4, planes: [float4], detail: Float, fineShade: Bool, time: Float) {
        turn += 1
        offset = 0
        let detail = detail * Vegetation.detailTest
        let f = length(float3(viewProj.columns.0.y, viewProj.columns.1.y, viewProj.columns.2.y))
        let zoom = simd_clamp(1 / (f * tan(Float(74 * Float.pi / 180) * 0.5)), 0.15, 1)
        let farFrom = Vegetation.lod1From * detail, impFrom = Grove.impFrom * detail
        frame.eyeTime = float4(eye, time)
        frame.imp = float4(impFrom, impFrom + Vegetation.impBand, Float(TreeImpostors.frames), zoom)
        shadeFrom = Grove.shadeImpFrom * detail
        let lists = models.count * 2
        var seen = [[Vegetation.VegInstanceGPU]](repeating: [], count: lists), close = seen, wide = seen
        for s in stands {
            let away = length(s.position - eye)
            let d = away * zoom / s.size
            let f01 = smoothstep(farFrom, farFrom + Vegetation.lod1Band, d)
            let gone = smoothstep(impFrom, impFrom + Vegetation.impBand, d)
            var i = s.instance
            let middle = s.position + float3(0, s.height * 0.5, 0)
            if gone < 1, !planes.contains(where: { simd_dot(float3($0.x, $0.y, $0.z), middle) + $0.w < -s.radius * length(float3($0.x, $0.y, $0.z)) }) {
                if f01 < 1 {
                    (i.p.x, i.p.y) = (f01, 2)
                    seen[s.model * 2].append(i)
                }
                if f01 > 0 {
                    (i.p.x, i.p.y) = (gone, f01)
                    seen[s.model * 2 + 1].append(i)
                }
            }
            if away < 44 + s.radius {
                (i.p.x, i.p.y) = (0, 2)
                close[s.model * 2 + (fineShade && away < 20 + s.radius ? 0 : 1)].append(i)
            }
            let g = smoothstep(shadeFrom, shadeFrom + 10, d)
            if g < 1 {
                (i.p.x, i.p.y) = (g, 2)
                wide[s.model * 2 + 1].append(i)
            }
        }
        func batches(_ lists: [[Vegetation.VegInstanceGPU]]) -> [Batch] {
            lists.enumerated().compactMap { k, list in
                guard let (b, o) = upload(list) else { return nil }
                return Batch(mesh: k % 2 == 0 ? models[k / 2].near : models[k / 2].far, buffer: b, offset: o, count: list.count)
            }
        }
        scene = batches(seen)
        shadow = [batches(close), batches(wide)]
    }
    /// Trees stand close on these maps, and there are few far ones: impostors take over sooner than on the big map.
    static let impFrom: Float = 95, shadeImpFrom: Float = 45
    private var shadeFrom: Float = Grove.shadeImpFrom

    private func draw(_ enc: MTLRenderCommandEncoder, _ list: [Batch], shadow: Bool) {
        for b in list {
            enc.setVertexBuffer(b.mesh.vertexBuffer, offset: 0, index: 0)
            enc.setVertexBuffer(b.buffer, offset: b.offset, index: 4)
            for part in b.mesh.parts {
                var m = part.material
                enc.setVertexBytes(&m, length: MemoryLayout<VegMaterialGPU>.stride, index: 2)
                enc.setFragmentBytes(&m, length: MemoryLayout<VegMaterialGPU>.stride, index: 2)
                enc.setFragmentTexture(part.albedo, index: 0)
                if !shadow { enc.setFragmentTexture(part.normal, index: 1) }
                enc.setCullMode(part.isLeaf || shadow ? .none : .back)
                enc.drawIndexedPrimitives(type: .triangle, indexCount: part.count, indexType: .uint32, indexBuffer: b.mesh.indexBuffer,
                                          indexBufferOffset: part.start * 4, instanceCount: b.count)
            }
        }
    }

    /// No streamed ground here to stand trees on (`GroundLOD.enabled` 0).
    private func bindGround(_ enc: MTLRenderCommandEncoder) {
        var none = [Float](repeating: 0, count: 8)
        enc.setVertexBytes(&none, length: 32, index: 7)
        enc.setVertexTexture(blank, index: 10)
        enc.setVertexTexture(blank, index: 11)
    }

    private func drawImpostors(_ enc: MTLRenderCommandEncoder, _ vf: inout Vegetation.VegFrameGPU) {
        enc.setCullMode(.none)
        enc.setVertexBuffer(impInstances, offset: 0, index: 4)
        enc.setVertexBuffer(impostors.layers, offset: 0, index: 6)
        enc.setFragmentBytes(&vf, length: MemoryLayout<Vegetation.VegFrameGPU>.stride, index: 5)
        enc.setFragmentTexture(impostors.albedo, index: 0)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: stands.count)
    }

    func encodeShadow(_ enc: MTLRenderCommandEncoder, cascade: Int, lightVP: float4x4) {
        var vp = lightVP, vf = frame
        vf.lightDir = float4(-normalize(float3(lightVP.columns.0.z, lightVP.columns.1.z, lightVP.columns.2.z)), 1)
        (vf.imp.x, vf.imp.y) = (shadeFrom, shadeFrom + 10)
        enc.setRenderPipelineState(pipelines.meshShadow)
        enc.setVertexBytes(&vp, length: MemoryLayout<float4x4>.stride, index: 1)
        enc.setVertexBytes(&vf, length: MemoryLayout<Vegetation.VegFrameGPU>.stride, index: 5)
        bindGround(enc)
        draw(enc, shadow[Swift.min(cascade, 1)], shadow: true)
        if cascade > 0 {
            enc.setRenderPipelineState(pipelines.impostorShadow)
            drawImpostors(enc, &vf)
        }
        enc.setCullMode(.none)
    }

    /// Into the scene pass (frame uniforms at buffer 1, sky and shadow map bound).
    func encodeScene(_ enc: MTLRenderCommandEncoder) {
        var vf = frame
        enc.setVertexBytes(&vf, length: MemoryLayout<Vegetation.VegFrameGPU>.stride, index: 5)
        enc.setFragmentBytes(&vf, length: MemoryLayout<Vegetation.VegFrameGPU>.stride, index: 5)
        bindGround(enc)
        enc.setRenderPipelineState(pipelines.mesh)
        enc.setFragmentTexture(blank, index: 12)
        draw(enc, scene, shadow: false)
        enc.setRenderPipelineState(pipelines.impostor)
        enc.setFragmentTexture(impostors.normal, index: 1)
        drawImpostors(enc, &vf)
        enc.setCullMode(.back)
    }
}
