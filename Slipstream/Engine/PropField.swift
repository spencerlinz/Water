import Foundation
import Metal
import QuartzCore
import simd

/// The city's model props (`CityModel.props`): furniture, street furniture, cover, vehicles... drawn instanced, each at
/// one of up to three levels of detail by distance and size, faded out at the end of its range and cross-faded between
/// levels with an ordered dither, so nothing pops. Props near the eye cast shadows into the close cascade.
///
/// Models built by `Tools/blender/build_props.py` carry their levels as meshes 0, 1 and 2 of one glTF; any other model
/// is drawn as it is, at one level. `WorldStream` owns one and calls it from `prepare` and its encoders.
final class PropField {
    /// One model and its levels.
    final class Kind {
        let name: String
        var lods: [Model]
        /// Whether each level's submeshes take the paint, and their alpha cut.
        var paint: [[Bool]]
        var alphaCut: [[Float]]
        /// Radius of the model's bounding sphere (at scale 1) and its centre's height.
        var radius: Float
        var centerY: Float
        /// Distances (at scale 1) where level 0 gives way to 1, and 1 to 2.
        var switches: [Float]
        init(name: String, lods: [Model], paint: [[Bool]], alphaCut: [[Float]]) {
            self.name = name
            self.lods = lods
            self.paint = paint
            self.alphaCut = alphaCut
            let b = lods[0].bounds
            radius = Swift.max(0.05, length(b.size) * 0.5)
            centerY = b.center.y
            switches = [radius * 9 + 4, radius * 30 + 10]
        }
    }

    struct Instance {
        var r0: float4, r1: float4, r2: float4
        var extra: float4
    }

    struct Draw {
        var metallic: Float, roughness: Float, normalStrength: Float, alphaCut: Float
        var specular: Float, paint: Float, pad0: Float = 0, pad1: Float = 0
    }

    struct Stats {
        var instances = 0
        var shadowInstances = 0
        var drawCalls = 0
        var triangles = 0
        var ms: Double = 0
    }
    private(set) var stats = Stats()

    let device: MTLDevice
    let city: CityModel
    private(set) var kinds: [Kind] = []
    private var pScene, pFade: MTLRenderPipelineState!
    private var pShadow, pShadowCut: MTLRenderPipelineState!

    // A grid of cells over the city with the props in each, for culling whole cells at a time.
    private static let cellSize: Float = 32
    private let cellsPerSide: Int
    private var cellStart: [Int32] = []
    private var order: [Int32] = []
    private var cellBounds: [AABB] = []
    private var cellReach: [Float] = []
    /// Per prop: its draw range, centre, kind, sky light and paint, worked out once.
    private struct Placed {
        var matrix: (float4, float4, float4)
        var center: float3
        var reach: Float
        var scale: Float
        var kind: Int32
        var skyVis: Float
        var paintBits: Float
        var interior: Bool
        /// Standing on the ground outdoors: moved onto the ground as it is drawn far off (`GroundLOD.swift`).
        var onGround: Bool
        /// A car blown up: drawn burnt out (`CityDamage.Wreck` gives its flattened transform).
        var burnt = false
        /// Blown off a wall with a hole: not drawn.
        var gone = false
    }
    private var placed: [Placed] = []
    /// The props now drawn as wrecks, as they were before.
    private var wrecked: [Int32: Placed] = [:]

    // Per frame: instances per kind and level, solid and fading, scene and shadow.
    private var solid: [[[Instance]]] = []
    private var fading: [[[Instance]]] = []
    private var shadow: [[[Instance]]] = []
    private var middle: [[[Instance]]] = []
    private struct Batch {
        let kind: Int
        let lod: Int
        let buffer: MTLBuffer
        let offset: Int
        let count: Int
        let fade: Bool
    }
    private var sceneBatches: [Batch] = []
    private var shadowBatches: [Batch] = []
    /// Those that throw a shadow into the middle cascade: anything of a size, out to where it ends.
    private var middleBatches: [Batch] = []
    static let middleReach: Float = 115
    private var ring: [MTLBuffer] = []
    private var ringOffset = 0
    private var frame = 0
    private let ringSize = 6 << 20

    /// Models drawn by another renderer in place of their props (set before the props are indexed).
    static var drawnElsewhere: Set<String> = []

    /// The longest any prop is drawn, and how far out props cast shadows (outdoors, indoors).
    static let maxReach: Float = 320
    static let shadowReach: Float = 45
    static let shadowReachIndoors: Float = 16

    init?(device: MTLDevice, library: MTLLibrary, textures: TextureLibrary, models: ModelLibrary, city: CityModel) {
        self.device = device
        self.city = city
        cellsPerSide = Int((city.half * 2 / PropField.cellSize).rounded(.up))
        guard buildPipelines(library) else { return nil }
        let t0 = Date()
        kinds = city.propModels.map { PropField.loadKind($0, device: device, textures: textures, models: models) }
        for _ in 0..<3 { ring.append(device.makeBuffer(length: ringSize, options: .storageModeShared)!) }
        index()
        solid = kinds.map { k in k.lods.map { _ in [] } }
        fading = solid
        shadow = solid
        middle = solid
        let tris = kinds.reduce(0) { $0 + $1.lods.reduce(0) { $0 + $1.submeshes.reduce(0) { $0 + $1.indexCount / 3 } } }
        print(String(format: "props: %d placed, %d models (%d triangles in all levels), loaded in %.2f s",
                     city.props.count, kinds.count, tris, Date().timeIntervalSince(t0)))
    }

    private func buildPipelines(_ lib: MTLLibrary) -> Bool {
        func make(_ vs: String, _ fs: String?, color: Bool) -> MTLRenderPipelineState? {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = lib.makeFunction(name: vs)
            if let fs { d.fragmentFunction = lib.makeFunction(name: fs) }
            if color { d.colorAttachments[0].pixelFormat = .rgba16Float }
            d.depthAttachmentPixelFormat = .depth32Float
            do { return try device.makeRenderPipelineState(descriptor: d) } catch {
                print("prop pipeline \(vs)/\(fs ?? "-") failed: \(error)")
                return nil
            }
        }
        pScene = make("prop_vs", "prop_fs", color: true)
        pFade = make("prop_vs", "prop_fade_fs", color: true)
        pShadow = make("prop_shadow_vs", nil, color: false)
        pShadowCut = make("prop_shadow_vs", "prop_shadow_cut_fs", color: false)
        return pScene != nil && pFade != nil && pShadow != nil && pShadowCut != nil
    }

    // MARK: loading

    /// A model's levels: the meshes of a prop built by `build_props.py`, or the model as it is.
    static func loadKind(_ name: String, device: MTLDevice, textures: TextureLibrary, models: ModelLibrary) -> Kind {
        let file = AssetPath.root.appendingPathComponent("models/\(name)/\(name).gltf")
        if let lods = PropGLTF.load(file, name: name, device: device, textures: textures), !lods.isEmpty {
            return Kind(name: name, lods: lods.map { $0.model }, paint: lods.map { $0.paint }, alphaCut: lods.map { $0.alphaCut })
        }
        let m = models.model(name)
        return Kind(name: name, lods: [m], paint: [m.submeshes.map { _ in false }], alphaCut: [m.submeshes.map { _ in 0 }])
    }

    /// Sorts the props into cells and works out each one's transform and range.
    private func index() {
        let n = cellsPerSide * cellsPerSide
        let half = city.half
        var cellOf = [Int32](repeating: 0, count: city.props.count)
        var counts = [Int32](repeating: 0, count: n + 1)
        placed.reserveCapacity(city.props.count)
        for (i, p) in city.props.enumerated() {
            let k = kinds[Int(p.model)]
            // Drawn by someone else (the vegetation draws the limestone): kept out of every cell.
            let elsewhere = PropField.drawnElsewhere.contains(k.name)
            let stretch = p.stretch
            let s3 = stretch * p.scale
            let m = float4x4(translation: p.position) * float4x4(rotationY: p.yaw) * float4x4(scale: s3)
            let smax = Swift.max(s3.x, Swift.max(s3.y, s3.z))
            let interior = p.flags & CityProp.interior != 0
            let r = k.radius * smax
            let reach = interior ? simd_clamp(r * 60, 16, 90) : simd_clamp(r * 120, 60, PropField.maxReach)
            var bits: UInt32 = 0
            if p.paint > 0 {
                let c = CityProp.paints[(Int(p.paint) - 1) % CityProp.paints.count]
                let srgb = simd_clamp(simd_float3(pow(c.x, 1 / 2.2), pow(c.y, 1 / 2.2), pow(c.z, 1 / 2.2)), .zero, .one) * 255
                bits = UInt32(srgb.x) | UInt32(srgb.y) << 8 | UInt32(srgb.z) << 16 | 255 << 24
            }
            let center = m.transformPoint(float3(0, k.centerY, 0))
            placed.append(Placed(matrix: (float4(m.columns.0.x, m.columns.1.x, m.columns.2.x, m.columns.3.x),
                                          float4(m.columns.0.y, m.columns.1.y, m.columns.2.y, m.columns.3.y),
                                          float4(m.columns.0.z, m.columns.1.z, m.columns.2.z, m.columns.3.z)),
                                 center: center, reach: reach, scale: smax, kind: Int32(p.model),
                                 skyVis: interior ? 0.38 : 0.85, paintBits: Float(bitPattern: bits), interior: interior,
                                 onGround: !interior && abs(p.position.y - city.groundAt(p.position.x, p.position.z)) < 0.8))
            let cx = Swift.min(cellsPerSide - 1, Swift.max(0, Int((p.position.x + half) / PropField.cellSize)))
            let cz = Swift.min(cellsPerSide - 1, Swift.max(0, Int((p.position.z + half) / PropField.cellSize)))
            cellOf[i] = elsewhere ? -1 : Int32(cz * cellsPerSide + cx)
            if !elsewhere { counts[Int(cellOf[i]) + 1] += 1 }
        }
        for c in 0..<n { counts[c + 1] += counts[c] }
        cellStart = counts
        var fill = counts
        order = [Int32](repeating: 0, count: Int(counts[n]))
        for i in 0..<city.props.count where cellOf[i] >= 0 {
            let c = Int(cellOf[i])
            order[Int(fill[c])] = Int32(i)
            fill[c] += 1
        }
        cellBounds = [AABB](repeating: AABB(min: float3(repeating: .greatestFiniteMagnitude), max: float3(repeating: -.greatestFiniteMagnitude)), count: n)
        cellReach = [Float](repeating: 0, count: n)
        for c in 0..<n {
            for j in Int(cellStart[c])..<Int(cellStart[c + 1]) {
                let p = placed[Int(order[j])]
                let r = kinds[Int(p.kind)].radius * p.scale
                cellBounds[c].min = simd_min(cellBounds[c].min, p.center - r)
                cellBounds[c].max = simd_max(cellBounds[c].max, p.center + r)
                cellReach[c] = Swift.max(cellReach[c], p.reach)
            }
        }
    }

    // MARK: per frame

    private func alloc(_ bytes: Int) -> (MTLBuffer, Int)? {
        let aligned = (ringOffset + 255) & ~255
        guard aligned + bytes <= ringSize else { return nil }
        ringOffset = aligned + bytes
        return (ring[frame % ring.count], aligned)
    }

    private func upload(_ a: [Instance]) -> (MTLBuffer, Int)? {
        let n = a.count * MemoryLayout<Instance>.stride
        guard n > 0, let (b, o) = alloc(n) else { return nil }
        a.withUnsafeBytes { (b.contents() + o).copyMemory(from: $0.baseAddress!, byteCount: n) }
        return (b, o)
    }

    /// Picks what to draw from `eye`: the visible props within their ranges at their levels, and the casters near it.
    func prepare(eye: float3, viewProj: float4x4) {
        let t0 = CACurrentMediaTime()
        frame += 1
        ringOffset = 0
        for k in kinds.indices {
            for l in solid[k].indices {
                solid[k][l].removeAll(keepingCapacity: true)
                fading[k][l].removeAll(keepingCapacity: true)
                shadow[k][l].removeAll(keepingCapacity: true)
                middle[k][l].removeAll(keepingCapacity: true)
            }
        }
        let planes = PropField.planes(viewProj)
        func visible(_ c: float3, _ r: Float) -> Bool {
            for p in planes where p.x * c.x + p.y * c.y + p.z * c.z + p.w < -r { return false }
            return true
        }
        func visible(_ b: AABB) -> Bool {
            for p in planes {
                let v = float3(p.x >= 0 ? b.max.x : b.min.x, p.y >= 0 ? b.max.y : b.min.y, p.z >= 0 ? b.max.z : b.min.z)
                if p.x * v.x + p.y * v.y + p.z * v.z + p.w < 0 { return false }
            }
            return true
        }
        let half = city.half
        let reach = PropField.maxReach
        let c0x = Swift.max(0, Int((eye.x - reach + half) / PropField.cellSize)), c1x = Swift.min(cellsPerSide - 1, Int((eye.x + reach + half) / PropField.cellSize))
        let c0z = Swift.max(0, Int((eye.z - reach + half) / PropField.cellSize)), c1z = Swift.min(cellsPerSide - 1, Int((eye.z + reach + half) / PropField.cellSize))
        var count = 0, shadows = 0
        if c0x <= c1x && c0z <= c1z {
            for cz in c0z...c1z {
                for cx in c0x...c1x {
                    let c = cz * cellsPerSide + cx
                    let s = Int(cellStart[c]), e = Int(cellStart[c + 1])
                    if s == e { continue }
                    let b = cellBounds[c]
                    let dc = length(simd_max(simd_max(b.min - eye, eye - b.max), .zero))
                    if dc > cellReach[c] { continue }
                    let inView = visible(b)
                    if !inView && dc > PropField.middleReach { continue }
                    for j in s..<e {
                        let p = placed[Int(order[j])]
                        if p.gone { continue }
                        let d = simd_distance(p.center, eye)
                        if d > p.reach { continue }
                        let kind = kinds[Int(p.kind)]
                        let r = kind.radius * p.scale
                        let shadowNear = d < (p.interior ? PropField.shadowReachIndoors : PropField.shadowReach)
                        let seen = inView && visible(p.center, r)
                        let shadowMiddle = !p.interior && d > 24 && d < PropField.middleReach && r > 0.5
                        if !seen && !shadowNear && !shadowMiddle { continue }
                        // Level, and how far into a cross-fade band.
                        let lodCount = kind.lods.count
                        var lod = 0, blend: Float = 0
                        let sw = kind.switches
                        let dd = d / Swift.max(p.scale, 0.05)
                        for (i, at) in sw.enumerated() where i < lodCount - 1 {
                            let band = at * 0.12
                            if dd >= at + band * 0.5 { lod = i + 1 } else if dd > at - band * 0.5 {
                                lod = i
                                blend = (dd - (at - band * 0.5)) / band
                                break
                            } else { break }
                        }
                        // Fading out at the end of the range.
                        let out0 = p.reach * 0.85
                        let keep: Float = d > out0 ? Swift.max(0.02, 1 - (d - out0) / (p.reach - out0)) : 1
                        func inst(_ fade: Float) -> Instance {
                            Instance(r0: p.matrix.0, r1: p.matrix.1, r2: p.matrix.2, extra: float4(fade, p.skyVis, p.paintBits, (p.onGround ? 1 : 0) + (p.burnt ? 2 : 0)))
                        }
                        let k = Int(p.kind)
                        if seen {
                            if blend > 0 && lod + 1 < lodCount {
                                fading[k][lod].append(inst((1 - blend) * keep))
                                fading[k][lod + 1].append(inst(-blend * keep))
                                count += 2
                            } else if keep < 1 {
                                fading[k][lod].append(inst(keep))
                                count += 1
                            } else {
                                solid[k][lod].append(inst(1))
                                count += 1
                            }
                        }
                        if shadowNear {
                            let sl = Swift.min(lodCount - 1, d > 12 ? Swift.max(lod, 1) : lod)
                            shadow[k][sl].append(inst(1))
                            shadows += 1
                        }
                        if shadowMiddle { middle[k][Swift.min(lodCount - 1, Swift.max(lod, 1))].append(inst(1)) }
                    }
                }
            }
        }
        sceneBatches.removeAll(keepingCapacity: true)
        shadowBatches.removeAll(keepingCapacity: true)
        middleBatches.removeAll(keepingCapacity: true)
        for k in kinds.indices {
            for l in solid[k].indices {
                if let (b, o) = upload(solid[k][l]) { sceneBatches.append(Batch(kind: k, lod: l, buffer: b, offset: o, count: solid[k][l].count, fade: false)) }
                if let (b, o) = upload(fading[k][l]) { sceneBatches.append(Batch(kind: k, lod: l, buffer: b, offset: o, count: fading[k][l].count, fade: true)) }
                if let (b, o) = upload(middle[k][l]) { middleBatches.append(Batch(kind: k, lod: l, buffer: b, offset: o, count: middle[k][l].count, fade: false)) }
                if let (b, o) = upload(shadow[k][l]) { shadowBatches.append(Batch(kind: k, lod: l, buffer: b, offset: o, count: shadow[k][l].count, fade: false)) }
            }
        }
        stats.instances = count
        stats.shadowInstances = shadows
        stats.ms = (CACurrentMediaTime() - t0) * 1000
    }

    /// Props blown off walls (`CityDamage.gone`), not drawn until a new match.
    private var hidden = Set<Int32>()

    /// Cars blown up (`CityDamage.wrecks`) are drawn as their wrecks, flattened and burnt, and props blown off walls
    /// not at all; any no longer in the lists (a new match) as they were.
    func applyDamage(wrecks: [Int32: CityDamage.Wreck], gone: Set<Int32>) {
        for i in hidden where !gone.contains(i) && Int(i) < placed.count { placed[Int(i)].gone = false }
        for i in gone where Int(i) >= 0 && Int(i) < placed.count { placed[Int(i)].gone = true }
        hidden = gone
        for (i, was) in wrecked where wrecks[i] == nil {
            placed[Int(i)] = was
            wrecked[i] = nil
        }
        for (i, w) in wrecks where wrecked[i] == nil && Int(i) >= 0 && Int(i) < placed.count {
            wrecked[i] = placed[Int(i)]
            var p = placed[Int(i)]
            let m = w.model
            p.matrix = (float4(m.columns.0.x, m.columns.1.x, m.columns.2.x, m.columns.3.x),
                        float4(m.columns.0.y, m.columns.1.y, m.columns.2.y, m.columns.3.y),
                        float4(m.columns.0.z, m.columns.1.z, m.columns.2.z, m.columns.3.z))
            p.center = w.center
            p.burnt = true
            placed[Int(i)] = p
        }
    }

    private static func planes(_ m: float4x4) -> [float4] {
        let r0 = float4(m.columns.0.x, m.columns.1.x, m.columns.2.x, m.columns.3.x)
        let r1 = float4(m.columns.0.y, m.columns.1.y, m.columns.2.y, m.columns.3.y)
        let r2 = float4(m.columns.0.z, m.columns.1.z, m.columns.2.z, m.columns.3.z)
        let r3 = float4(m.columns.0.w, m.columns.1.w, m.columns.2.w, m.columns.3.w)
        // Reversed-Z, infinitely far: left, right, bottom, top and near; normalised for sphere tests.
        return [r3 + r0, r3 - r0, r3 + r1, r3 - r1, r3 - r2].map { p in p / Swift.max(length(float3(p.x, p.y, p.z)), 1e-6) }
    }

    // MARK: encoding

    private func draw(for sub: Submesh, paint: Bool, cut: Float) -> Draw {
        Draw(metallic: sub.material.metallic, roughness: sub.material.roughness, normalStrength: sub.material.normalStrength,
             alphaCut: cut, specular: sub.material.specular, paint: paint ? 1 : 0)
    }

    /// Into the close shadow cascade (the light's matrix is bound at buffer 1).
    func encodeShadow(_ enc: MTLRenderCommandEncoder, middle: Bool = false) {
        if !middle {
            stats.drawCalls = 0
            stats.triangles = 0
        }
        for batch in middle ? middleBatches : shadowBatches {
            let kind = kinds[batch.kind]
            let model = kind.lods[batch.lod]
            enc.setVertexBuffer(model.vertexBuffer, offset: 0, index: 0)
            enc.setVertexBuffer(batch.buffer, offset: batch.offset, index: 4)
            for (si, sub) in model.submeshes.enumerated() {
                let cut = kind.alphaCut[batch.lod][si]
                if cut > 0 {
                    enc.setRenderPipelineState(pShadowCut)
                    var u = draw(for: sub, paint: false, cut: cut)
                    enc.setFragmentBytes(&u, length: MemoryLayout<Draw>.stride, index: 2)
                    enc.setFragmentTexture(sub.material.albedo, index: 0)
                } else {
                    enc.setRenderPipelineState(pShadow)
                }
                enc.drawIndexedPrimitives(type: .triangle, indexCount: sub.indexCount, indexType: .uint32, indexBuffer: model.indexBuffer,
                                          indexBufferOffset: sub.indexStart * 4, instanceCount: batch.count)
                stats.drawCalls += 1
                stats.triangles += sub.indexCount / 3 * batch.count
            }
        }
    }

    /// Into the scene (frame uniforms at buffer 1, the sky at texture 3 and the shadow map at texture 4 are bound).
    func encodeScene(_ enc: MTLRenderCommandEncoder) {
        enc.setCullMode(.none)
        var current: MTLRenderPipelineState?
        for batch in sceneBatches {
            let kind = kinds[batch.kind]
            let model = kind.lods[batch.lod]
            enc.setVertexBuffer(model.vertexBuffer, offset: 0, index: 0)
            enc.setVertexBuffer(batch.buffer, offset: batch.offset, index: 4)
            for (si, sub) in model.submeshes.enumerated() {
                let cut = kind.alphaCut[batch.lod][si]
                let p: MTLRenderPipelineState = batch.fade || cut > 0 ? pFade : pScene
                if p !== current {
                    enc.setRenderPipelineState(p)
                    current = p
                }
                var u = draw(for: sub, paint: kind.paint[batch.lod][si], cut: cut)
                enc.setFragmentBytes(&u, length: MemoryLayout<Draw>.stride, index: 2)
                enc.setFragmentTexture(sub.material.albedo, index: 0)
                enc.setFragmentTexture(sub.material.normal, index: 1)
                enc.setFragmentTexture(sub.material.arm, index: 2)
                enc.drawIndexedPrimitives(type: .triangle, indexCount: sub.indexCount, indexType: .uint32, indexBuffer: model.indexBuffer,
                                          indexBufferOffset: sub.indexStart * 4, instanceCount: batch.count)
                stats.drawCalls += 1
                stats.triangles += sub.indexCount / 3 * batch.count
            }
        }
        enc.setCullMode(.back)
    }
}

/// Reads the props `build_props.py` writes: one glTF whose meshes are the levels of detail, one material per primitive,
/// pictures shared by every level. Returns nil for any other glTF (the caller falls back to the general loader).
enum PropGLTF {
    struct Level {
        let model: Model
        let paint: [Bool]
        let alphaCut: [Float]
    }

    static func load(_ file: URL, name: String, device: MTLDevice, textures: TextureLibrary) -> [Level]? {
        guard let data = try? Data(contentsOf: file),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let asset = json["asset"] as? [String: Any], (asset["generator"] as? String)?.hasPrefix("Slipstream build_props") == true,
              let meshes = json["meshes"] as? [[String: Any]], let buffersJson = json["buffers"] as? [[String: Any]],
              let uri = buffersJson.first?["uri"] as? String,
              let bin = try? Data(contentsOf: file.deletingLastPathComponent().appendingPathComponent(uri)) else { return nil }
        let dir = file.deletingLastPathComponent()
        let views = json["bufferViews"] as? [[String: Any]] ?? []
        let accessors = json["accessors"] as? [[String: Any]] ?? []
        let materialsJson = json["materials"] as? [[String: Any]] ?? []
        let texturesJson = json["textures"] as? [[String: Any]] ?? []
        let imagesJson = json["images"] as? [[String: Any]] ?? []

        func imageURL(_ t: Int?) -> URL? {
            guard let t, t < texturesJson.count, let s = texturesJson[t]["source"] as? Int, s < imagesJson.count,
                  let u = imagesJson[s]["uri"] as? String else { return nil }
            // Pictures are shared between props (`../prop_textures/`): one path for each, so each loads once.
            return dir.appendingPathComponent(u).standardizedFileURL
        }
        var materials: [(Material, Bool, Float)] = []
        for m in materialsJson {
            let pbr = m["pbrMetallicRoughness"] as? [String: Any] ?? [:]
            let a = imageURL((pbr["baseColorTexture"] as? [String: Any])?["index"] as? Int)
            let n = imageURL((m["normalTexture"] as? [String: Any])?["index"] as? Int)
            let r = imageURL((pbr["metallicRoughnessTexture"] as? [String: Any])?["index"] as? Int)
            let mat = Material(albedo: a.map { textures.load($0, srgb: true) } ?? textures.white,
                               normal: n.map { textures.load($0, srgb: false) } ?? textures.flatNormal,
                               arm: r.map { textures.load($0, srgb: false) } ?? textures.defaultARM)
            mat.metallic = 1
            mat.roughness = 1
            mat.normalStrength = n == nil ? 0 : 1
            mat.albedoFile = a
            mat.armFile = r
            let paint = a?.lastPathComponent.contains("_paint") ?? false
            let cut: Float = (m["alphaMode"] as? String) == "MASK" ? Float((m["alphaCutoff"] as? NSNumber)?.floatValue ?? 0.5) : 0
            materials.append((mat, paint, cut))
        }
        guard !materials.isEmpty else { return nil }

        func floats(_ i: Int, _ comps: Int) -> [Float] {
            let acc = accessors[i], view = views[acc["bufferView"] as! Int]
            let count = acc["count"] as! Int
            let off = (view["byteOffset"] as? Int ?? 0) + (acc["byteOffset"] as? Int ?? 0)
            var out = [Float](repeating: 0, count: count * comps)
            _ = out.withUnsafeMutableBytes { bin.copyBytes(to: $0, from: off..<(off + count * comps * 4)) }
            return out
        }
        func indices(_ i: Int) -> [UInt32] {
            let acc = accessors[i], view = views[acc["bufferView"] as! Int]
            let count = acc["count"] as! Int
            let off = (view["byteOffset"] as? Int ?? 0) + (acc["byteOffset"] as? Int ?? 0)
            var out = [UInt32](repeating: 0, count: count)
            _ = out.withUnsafeMutableBytes { bin.copyBytes(to: $0, from: off..<(off + count * 4)) }
            return out
        }

        var levels: [Level] = []
        for (li, mesh) in meshes.enumerated() {
            var verts: [Vertex] = []
            var idx: [UInt32] = []
            var subs: [Submesh] = []
            var paint: [Bool] = []
            var cuts: [Float] = []
            for prim in mesh["primitives"] as? [[String: Any]] ?? [] {
                guard let attrs = prim["attributes"] as? [String: Int], let pa = attrs["POSITION"], let ia = prim["indices"] as? Int else { continue }
                let p = floats(pa, 3)
                let n = attrs["NORMAL"].map { floats($0, 3) } ?? [Float](repeating: 0, count: p.count)
                let t = attrs["TEXCOORD_0"].map { floats($0, 2) } ?? [Float](repeating: 0, count: p.count / 3 * 2)
                let base = UInt32(verts.count)
                for i in 0..<(p.count / 3) {
                    verts.append(Vertex(px: p[i * 3], py: p[i * 3 + 1], pz: p[i * 3 + 2], nx: n[i * 3], ny: n[i * 3 + 1], nz: n[i * 3 + 2],
                                        u: t[i * 2], v: t[i * 2 + 1], lr: 0, lg: 0, lb: 0, ao: 1))
                }
                let start = idx.count
                idx.append(contentsOf: indices(ia).map { $0 + base })
                let mi = Swift.min(prim["material"] as? Int ?? 0, materials.count - 1)
                subs.append(Submesh(indexStart: start, indexCount: idx.count - start, material: materials[mi].0))
                paint.append(materials[mi].1)
                cuts.append(materials[mi].2)
            }
            guard !verts.isEmpty, !idx.isEmpty else { continue }
            var mn = float3(repeating: .greatestFiniteMagnitude), mx = -mn
            for v in verts {
                mn = simd_min(mn, float3(v.px, v.py, v.pz))
                mx = simd_max(mx, float3(v.px, v.py, v.pz))
            }
            let vb = device.makeBuffer(bytes: verts, length: verts.count * MemoryLayout<Vertex>.stride, options: .storageModeShared)!
            let ib = device.makeBuffer(bytes: idx, length: idx.count * 4, options: .storageModeShared)!
            vb.label = "\(name) lod\(li)"
            levels.append(Level(model: Model(name: name, vertexBuffer: vb, indexBuffer: ib, submeshes: subs, bounds: AABB(min: mn, max: mx)),
                                paint: paint, alphaCut: cuts))
        }
        return levels
    }
}
