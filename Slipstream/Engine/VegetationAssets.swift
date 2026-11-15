import Foundation
import Metal
import simd

/// One vertex of a vegetation mesh, as `Shaders/Vegetation.msl` reads it (`VegVertex`, 48 bytes).
struct VegVertex {
    var px, py, pz: Float
    var nx, ny, nz: Float
    var u, v: Float
    var ao: Float
    var sway, flutter, phase: Float
}

/// A material of a vegetation mesh, as the shaders take it (`VegMaterial`).
struct VegMaterialGPU {
    var kind: Float          // 0 bark, 1 leaf card, 2 solid
    var translucency: Float
    var alphaCut: Float
    var windAmp: Float
    var twoSided: Float
    var normalStrength: Float
    /// 1 / metres per repeat of a tiling texture laid on by position (triplanar), or 0 for none: rocks.
    var tileScale: Float = 0
    var pad1: Float = 0
}

/// A tree, shrub or rock at one level of detail: one vertex and index buffer, a draw per material.
final class VegMesh {
    struct Part {
        let start: Int
        let count: Int
        var material: VegMaterialGPU
        let albedo: MTLTexture
        let normal: MTLTexture
        /// The tiling texture laid on by position, if the material has one.
        var tile: MTLTexture? = nil
        var isLeaf: Bool { material.kind == 1 }
    }
    let vertexBuffer: MTLBuffer
    let indexBuffer: MTLBuffer
    var parts: [Part]
    let boundsMin: float3
    let boundsMax: float3
    /// The radius of the sphere round (0, middle height, 0) that holds every vertex: what an impostor's views frame.
    let viewRadius: Float
    let triangles: Int

    init(vertexBuffer: MTLBuffer, indexBuffer: MTLBuffer, parts: [Part], boundsMin: float3, boundsMax: float3, viewRadius: Float, triangles: Int) {
        self.vertexBuffer = vertexBuffer
        self.indexBuffer = indexBuffer
        self.parts = parts
        self.boundsMin = boundsMin
        self.boundsMax = boundsMax
        self.viewRadius = viewRadius
        self.triangles = triangles
    }

    var height: Float { boundsMax.y }
}

/// Reads the vegetation glTFs the tools write (`Tools/veglib.py`): positions, normals, UVs, and the `_AO` and
/// `_WIND` attributes; materials with what kind they are in their extras.
enum VegetationLoader {
    static var root: URL { AssetPath.root.appendingPathComponent("vegetation") }

    static func manifest(_ name: String) -> [String: Any]? {
        guard let d = try? Data(contentsOf: root.appendingPathComponent(name)) else { return nil }
        return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
    }

    static func load(_ relative: String, device: MTLDevice, textures: TextureLibrary, windAmp: Float) -> VegMesh? {
        let file = root.appendingPathComponent(relative)
        let dir = file.deletingLastPathComponent()
        guard let data = try? Data(contentsOf: file),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let buffers = json["buffers"] as? [[String: Any]], let uri = buffers.first?["uri"] as? String,
              let blob = try? Data(contentsOf: dir.appendingPathComponent(uri)) else {
            print("vegetation: missing \(relative)")
            return nil
        }
        let views = json["bufferViews"] as? [[String: Any]] ?? []
        let accessors = json["accessors"] as? [[String: Any]] ?? []
        let mats = json["materials"] as? [[String: Any]] ?? []
        let texs = json["textures"] as? [[String: Any]] ?? []
        let images = json["images"] as? [[String: Any]] ?? []
        guard let prims = ((json["meshes"] as? [[String: Any]])?.first)?["primitives"] as? [[String: Any]] else { return nil }

        func floats(_ i: Int, _ n: Int) -> [Float] {
            let a = accessors[i], v = views[a["bufferView"] as! Int]
            let count = a["count"] as! Int
            let off = (v["byteOffset"] as? Int ?? 0) + (a["byteOffset"] as? Int ?? 0)
            var out = [Float](repeating: 0, count: count * n)
            blob.withUnsafeBytes { raw in
                for k in 0..<(count * n) { out[k] = raw.loadUnaligned(fromByteOffset: off + k * 4, as: Float.self) }
            }
            return out
        }
        func indices(_ i: Int) -> [UInt32] {
            let a = accessors[i], v = views[a["bufferView"] as! Int]
            let count = a["count"] as! Int
            let off = (v["byteOffset"] as? Int ?? 0) + (a["byteOffset"] as? Int ?? 0)
            var out = [UInt32](repeating: 0, count: count)
            blob.withUnsafeBytes { raw in
                for k in 0..<count { out[k] = raw.loadUnaligned(fromByteOffset: off + k * 4, as: UInt32.self) }
            }
            return out
        }
        func image(_ texIndex: Int?) -> URL? {
            guard let t = texIndex, t < texs.count, let s = texs[t]["source"] as? Int, s < images.count, let u = images[s]["uri"] as? String else { return nil }
            return dir.appendingPathComponent(u).standardizedFileURL
        }

        var verts: [VegVertex] = []
        var idx: [UInt32] = []
        var parts: [VegMesh.Part] = []
        for p in prims {
            guard let attrs = p["attributes"] as? [String: Int], let pa = attrs["POSITION"], let ia = p["indices"] as? Int else { continue }
            let P = floats(pa, 3)
            let N = attrs["NORMAL"].map { floats($0, 3) } ?? [Float](repeating: 0, count: P.count)
            let T = attrs["TEXCOORD_0"].map { floats($0, 2) } ?? [Float](repeating: 0, count: P.count / 3 * 2)
            let A = attrs["_AO"].map { floats($0, 1) } ?? [Float](repeating: 1, count: P.count / 3)
            let W = attrs["_WIND"].map { floats($0, 3) } ?? [Float](repeating: 0, count: P.count)
            let base = UInt32(verts.count)
            for k in 0..<(P.count / 3) {
                verts.append(VegVertex(px: P[k * 3], py: P[k * 3 + 1], pz: P[k * 3 + 2], nx: N[k * 3], ny: N[k * 3 + 1], nz: N[k * 3 + 2],
                                       u: T[k * 2], v: T[k * 2 + 1], ao: A[k], sway: W[k * 3], flutter: W[k * 3 + 1], phase: W[k * 3 + 2]))
            }
            let start = idx.count
            idx.append(contentsOf: indices(ia).map { $0 + base })
            let m = (p["material"] as? Int).map { mats[$0] } ?? [:]
            let extras = m["extras"] as? [String: Any] ?? [:]
            let kindName = extras["kind"] as? String ?? "bark"
            let kind: Float = kindName == "leaf" ? 1 : kindName == "solid" ? 2 : 0
            let pbr = m["pbrMetallicRoughness"] as? [String: Any] ?? [:]
            let colorURL = image((pbr["baseColorTexture"] as? [String: Any])?["index"] as? Int)
            let normalURL = image((m["normalTexture"] as? [String: Any])?["index"] as? Int)
            let albedo = colorURL.map { textures.load($0, srgb: true) } ?? textures.white
            let normal = normalURL.map { textures.load($0, srgb: false) } ?? textures.flatNormal
            let material = VegMaterialGPU(kind: kind, translucency: (extras["translucency"] as? NSNumber)?.floatValue ?? 0.5,
                                          alphaCut: (extras["alphaCutoff"] as? NSNumber)?.floatValue ?? 0.45,
                                          windAmp: kind == 2 ? 0 : windAmp,
                                          twoSided: (extras["twoSided"] as? Bool ?? false) || kind == 1 ? 1 : 0,
                                          normalStrength: normalURL == nil ? 0 : 1)
            var part = VegMesh.Part(start: start, count: idx.count - start, material: material, albedo: albedo, normal: normal)
            if let t = extras["triplanar"] as? String {
                part.tile = textures.load(dir.appendingPathComponent(t).standardizedFileURL, srgb: true)
                part.material.tileScale = 1 / Swift.max(0.1, (extras["tileMetres"] as? NSNumber)?.floatValue ?? 2)
            }
            parts.append(part)
        }
        guard !verts.isEmpty else { return nil }
        var lo = float3(repeating: .greatestFiniteMagnitude), hi = -lo
        for v in verts {
            lo = simd_min(lo, float3(v.px, v.py, v.pz))
            hi = simd_max(hi, float3(v.px, v.py, v.pz))
        }
        let mid = (lo.y + hi.y) * 0.5
        var r2: Float = 0
        for v in verts { r2 = Swift.max(r2, length_squared(float3(v.px, v.py - mid, v.pz))) }
        // Bark first: it fills the depth buffer, and the leaf cards behind it are skipped.
        parts.sort { !$0.isLeaf && $1.isLeaf }
        guard let vb = device.makeBuffer(bytes: verts, length: verts.count * MemoryLayout<VegVertex>.stride, options: .storageModeShared),
              let ib = device.makeBuffer(bytes: idx, length: idx.count * 4, options: .storageModeShared) else { return nil }
        vb.label = relative
        return VegMesh(vertexBuffer: vb, indexBuffer: ib, parts: parts, boundsMin: lo, boundsMax: hi, viewRadius: r2.squareRoot(), triangles: idx.count / 3)
    }
}
