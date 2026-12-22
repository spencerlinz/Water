import Foundation
import Metal
import MetalKit
import simd

/// Locates runtime assets inside the app bundle.
enum AssetPath {
    static var root: URL {
        // A checkout without the assets (a decorating worktree) points at another's.
        if let dir = ProcessInfo.processInfo.environment["SLIPSTREAM_ASSETS"], !dir.isEmpty { return URL(fileURLWithPath: dir) }
        return Bundle.main.resourceURL!.appendingPathComponent("Assets")
    }
}

final class Material {
    var albedo: MTLTexture
    var normal: MTLTexture
    var arm: MTLTexture
    var metallic: Float = 1
    var roughness: Float = 1
    var normalStrength: Float = 1
    /// How strongly a non-metal reflects: cloth scatters most of what a smooth surface would mirror.
    var specular: Float = 1
    /// 1 for skin, which light shines a little way into.
    var subsurface: Float = 0
    /// Light of its own (glTF's emissive texture, times its strength): a visor slit, light lines. Nil for none.
    var emissive: MTLTexture?
    var emissiveStrength: Float = 0
    /// What it is made of, if it belongs to a person (`PeopleMaterial`): skin, cloth, a gun's metal. 0 for all else.
    var people: Float = 0
    /// The files the colour and the shine came from, for a model that has them: a skin stands its own in for these.
    var albedoFile: URL?
    var armFile: URL?
    init(albedo: MTLTexture, normal: MTLTexture, arm: MTLTexture) {
        self.albedo = albedo
        self.normal = normal
        self.arm = arm
    }
}

struct Submesh {
    var indexStart: Int
    var indexCount: Int
    var material: Material
}

final class Model {
    let vertexBuffer: MTLBuffer
    let indexBuffer: MTLBuffer
    let submeshes: [Submesh]
    let bounds: AABB
    let name: String
    init(name: String, vertexBuffer: MTLBuffer, indexBuffer: MTLBuffer, submeshes: [Submesh], bounds: AABB) {
        self.name = name
        self.vertexBuffer = vertexBuffer
        self.indexBuffer = indexBuffer
        self.submeshes = submeshes
        self.bounds = bounds
    }
}

final class TextureLibrary {
    let device: MTLDevice
    let loader: MTKTextureLoader
    let white: MTLTexture
    let flatNormal: MTLTexture
    let defaultARM: MTLTexture
    private var cache: [String: MTLTexture] = [:]
    private let lock = NSLock()

    init(device: MTLDevice) {
        self.device = device
        loader = MTKTextureLoader(device: device)
        white = TextureLibrary.solid(device, [255, 255, 255, 255], "white")
        flatNormal = TextureLibrary.solid(device, [128, 128, 255, 255], "flatNormal")
        defaultARM = TextureLibrary.solid(device, [255, 255, 255, 255], "defaultARM")
    }

    static func solid(_ device: MTLDevice, _ rgba: [UInt8], _ label: String) -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
        d.usage = .shaderRead
        let t = device.makeTexture(descriptor: d)!
        t.label = label
        t.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: rgba, bytesPerRow: 4)
        return t
    }

    /// Shapes only: every picture is the plain stand-in and nothing is read from disk (for checks that need a model's
    /// triangles and nothing else, such as `--leak-report`).
    var geometryOnly = false

    func load(_ url: URL, srgb: Bool) -> MTLTexture {
        if geometryOnly { return srgb ? white : flatNormal }
        let key = url.path + (srgb ? "#s" : "#l")
        lock.lock()
        if let t = cache[key] { lock.unlock(); return t }
        lock.unlock()
        // Block-compressed KTX (the props' pictures) carries its own mips and colour space, stored top row first.
        let ktx = url.pathExtension == "ktx"
        let opts: [MTKTextureLoader.Option: Any] = ktx ? [
            .textureUsage: MTLTextureUsage.shaderRead.rawValue,
            .textureStorageMode: MTLStorageMode.private.rawValue,
        ] : [
            .SRGB: srgb,
            .generateMipmaps: true,
            .allocateMipmaps: true,
            .origin: MTKTextureLoader.Origin.topLeft,
            .textureUsage: MTLTextureUsage.shaderRead.rawValue,
            .textureStorageMode: MTLStorageMode.private.rawValue,
        ]
        let tex: MTLTexture
        do {
            tex = try loader.newTexture(URL: url, options: opts)
        } catch {
            print("texture load failed: \(url.lastPathComponent): \(error)")
            tex = srgb ? white : flatNormal
        }
        lock.lock()
        cache[key] = tex
        lock.unlock()
        return tex
    }
}

/// Minimal glTF 2.0 loader: flattens the node hierarchy into a single vertex/index buffer per
/// model, grouped by material. Model data is re-based so the XZ centre sits at the origin and the
/// lowest point at y = 0, which makes placing props in the map straightforward.
enum GLTFLoader {
    /// Poly Haven weapon scans lay out spare parts and alternate variants beside the main mesh.
    static let excluded: [String: [String]] = [
        "service_pistol": ["_b", "magazine", "bullet"],
        "bolt_action_rifle_7_62": ["bolt_b", "bullet"],
    ]

    /// `part`: instead of the model, the one node of it named so (one `excluded` from the model, laid out beside it for
    /// show), where it belongs in the model: its own offset dropped, and moved as the model is to stand centred.
    /// `without`: the model less the node named so (the marksman rifle's scope), still moved as the whole model is.
    static func load(name: String, device: MTLDevice, textures: TextureLibrary, part: String? = nil, without: String? = nil) -> Model? {
        let dir = AssetPath.root.appendingPathComponent("models/\(name)")
        let file = dir.appendingPathComponent("\(name).gltf")
        guard let data = try? Data(contentsOf: file),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            print("gltf missing: \(name)")
            return nil
        }
        let buffersJson = json["buffers"] as? [[String: Any]] ?? []
        var buffers: [Data] = []
        for b in buffersJson {
            let uri = b["uri"] as? String ?? ""
            if uri.hasPrefix("data:"), let comma = uri.firstIndex(of: ",") {
                buffers.append(Data(base64Encoded: String(uri[uri.index(after: comma)...])) ?? Data())
            } else {
                buffers.append((try? Data(contentsOf: dir.appendingPathComponent(uri.removingPercentEncoding ?? uri))) ?? Data())
            }
        }
        let views = json["bufferViews"] as? [[String: Any]] ?? []
        let accessors = json["accessors"] as? [[String: Any]] ?? []
        let meshes = json["meshes"] as? [[String: Any]] ?? []
        let nodes = json["nodes"] as? [[String: Any]] ?? []
        let materialsJson = json["materials"] as? [[String: Any]] ?? []
        let texturesJson = json["textures"] as? [[String: Any]] ?? []
        let imagesJson = json["images"] as? [[String: Any]] ?? []

        func imageURL(_ texIndex: Int) -> URL? {
            guard texIndex < texturesJson.count, let src = texturesJson[texIndex]["source"] as? Int, src < imagesJson.count,
                  let uri = imagesJson[src]["uri"] as? String else { return nil }
            return dir.appendingPathComponent(uri.removingPercentEncoding ?? uri)
        }

        var materials: [Material] = []
        for m in materialsJson {
            let pbr = m["pbrMetallicRoughness"] as? [String: Any] ?? [:]
            var albedo = textures.white
            var normal = textures.flatNormal
            var arm = textures.defaultARM
            var albedoFile: URL?, armFile: URL?
            if let t = (pbr["baseColorTexture"] as? [String: Any])?["index"] as? Int, let u = imageURL(t) {
                albedo = textures.load(u, srgb: true)
                albedoFile = u
            }
            if let t = (m["normalTexture"] as? [String: Any])?["index"] as? Int, let u = imageURL(t) {
                normal = textures.load(u, srgb: false)
            }
            if let t = (pbr["metallicRoughnessTexture"] as? [String: Any])?["index"] as? Int, let u = imageURL(t) {
                arm = textures.load(u, srgb: false)
                armFile = u
            }
            let mat = Material(albedo: albedo, normal: normal, arm: arm)
            mat.people = PeopleMaterial.model(name)
            mat.albedoFile = albedoFile
            mat.armFile = armFile
            mat.metallic = (pbr["metallicFactor"] as? NSNumber)?.floatValue ?? 1
            mat.roughness = (pbr["roughnessFactor"] as? NSNumber)?.floatValue ?? 1
            if normal === textures.flatNormal { mat.normalStrength = 0 }
            if let t = (m["emissiveTexture"] as? [String: Any])?["index"] as? Int, let u = imageURL(t) {
                let factor = (m["emissiveFactor"] as? [NSNumber])?.map(\.floatValue).max() ?? 1
                let strength = (((m["extensions"] as? [String: Any])?["KHR_materials_emissive_strength"] as? [String: Any])?["emissiveStrength"] as? NSNumber)?.floatValue ?? 1
                mat.emissive = textures.load(u, srgb: true)
                mat.emissiveStrength = factor * strength
            }
            materials.append(mat)
        }
        if materials.isEmpty {
            materials.append(Material(albedo: textures.white, normal: textures.flatNormal, arm: textures.defaultARM))
        }

        func readFloats(_ accessorIndex: Int, components: Int) -> [Float] {
            let acc = accessors[accessorIndex]
            let view = views[acc["bufferView"] as! Int]
            let count = acc["count"] as! Int
            let bytes = buffers[view["buffer"] as? Int ?? 0]
            let offset = (view["byteOffset"] as? Int ?? 0) + (acc["byteOffset"] as? Int ?? 0)
            let stride = (view["byteStride"] as? Int) ?? components * 4
            var out = [Float](repeating: 0, count: count * components)
            bytes.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
                for i in 0..<count {
                    for c in 0..<components {
                        out[i * components + c] = raw.loadUnaligned(fromByteOffset: offset + i * stride + c * 4, as: Float.self)
                    }
                }
            }
            return out
        }

        func readIndices(_ accessorIndex: Int) -> [UInt32] {
            let acc = accessors[accessorIndex]
            let view = views[acc["bufferView"] as! Int]
            let count = acc["count"] as! Int
            let bytes = buffers[view["buffer"] as? Int ?? 0]
            let offset = (view["byteOffset"] as? Int ?? 0) + (acc["byteOffset"] as? Int ?? 0)
            let type = acc["componentType"] as! Int
            var out = [UInt32](repeating: 0, count: count)
            bytes.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
                for i in 0..<count {
                    switch type {
                    case 5125: out[i] = raw.loadUnaligned(fromByteOffset: offset + i * 4, as: UInt32.self)
                    case 5123: out[i] = UInt32(raw.loadUnaligned(fromByteOffset: offset + i * 2, as: UInt16.self))
                    default: out[i] = UInt32(raw.loadUnaligned(fromByteOffset: offset + i, as: UInt8.self))
                    }
                }
            }
            return out
        }

        var perMaterial: [Int: (verts: [Vertex], indices: [UInt32])] = [:]
        var partMaterial: [Int: (verts: [Vertex], indices: [UInt32])] = [:]
        var droppedMaterial: [Int: (verts: [Vertex], indices: [UInt32])] = [:]

        func nodeMatrix(_ n: [String: Any]) -> float4x4 {
            if let m = n["matrix"] as? [NSNumber], m.count == 16 {
                let f = m.map { $0.floatValue }
                return float4x4(columns: (float4(f[0], f[1], f[2], f[3]), float4(f[4], f[5], f[6], f[7]),
                                          float4(f[8], f[9], f[10], f[11]), float4(f[12], f[13], f[14], f[15])))
            }
            var out = float4x4.identity
            if let t = n["translation"] as? [NSNumber], t.count == 3 {
                out = out * float4x4(translation: float3(t[0].floatValue, t[1].floatValue, t[2].floatValue))
            }
            if let r = n["rotation"] as? [NSNumber], r.count == 4 {
                out = out * float4x4(simd_quatf(ix: r[0].floatValue, iy: r[1].floatValue, iz: r[2].floatValue, r: r[3].floatValue))
            }
            if let s = n["scale"] as? [NSNumber], s.count == 3 {
                out = out * float4x4(scale: float3(s[0].floatValue, s[1].floatValue, s[2].floatValue))
            }
            return out
        }

        func gather(_ mi: Int, _ world: float4x4) {
            do {
                let normalMat = world
                for prim in meshes[mi]["primitives"] as? [[String: Any]] ?? [] {
                    let attrs = prim["attributes"] as? [String: Int] ?? [:]
                    guard let posA = attrs["POSITION"] else { continue }
                    let pos = readFloats(posA, components: 3)
                    let nor = attrs["NORMAL"].map { readFloats($0, components: 3) }
                    let uv = attrs["TEXCOORD_0"].map { readFloats($0, components: 2) }
                    // Sky visibility baked into each vertex by the model's own build script, if it has any.
                    let skyVis = attrs["_AO"].map { readFloats($0, components: 1) }
                    let count = pos.count / 3
                    let mat = prim["material"] as? Int ?? 0
                    var bucket = perMaterial[mat] ?? ([], [])
                    let base = UInt32(bucket.verts.count)
                    bucket.verts.reserveCapacity(bucket.verts.count + count)
                    for i in 0..<count {
                        let p = world.transformPoint(float3(pos[i * 3], pos[i * 3 + 1], pos[i * 3 + 2]))
                        var nn = float3(0, 1, 0)
                        if let nor = nor {
                            nn = normalize(normalMat.transformDir(float3(nor[i * 3], nor[i * 3 + 1], nor[i * 3 + 2])))
                        }
                        let u = uv?[i * 2] ?? 0
                        let v = uv?[i * 2 + 1] ?? 0
                        bucket.verts.append(Vertex(px: p.x, py: p.y, pz: p.z, nx: nn.x, ny: nn.y, nz: nn.z, u: u, v: v, lr: 0, lg: 0, lb: 0, ao: skyVis?[i] ?? 1))
                    }
                    if let ia = prim["indices"] as? Int {
                        bucket.indices.append(contentsOf: readIndices(ia).map { $0 + base })
                    } else {
                        bucket.indices.append(contentsOf: (0..<UInt32(count)).map { $0 + base })
                    }
                    perMaterial[mat] = bucket
                }
            }
        }

        func visit(_ index: Int, _ parent: float4x4) {
            let n = nodes[index]
            if let part, let nodeName = n["name"] as? String, nodeName.hasSuffix(part) {
                // The part asked for: gathered apart, where it belongs (its own offset was only for show).
                let kept = perMaterial
                perMaterial = partMaterial
                if let mi = n["mesh"] as? Int { gather(mi, parent) }
                partMaterial = perMaterial
                perMaterial = kept
                return
            }
            if let nodeName = n["name"] as? String, let skip = excluded[name], skip.contains(where: { nodeName.contains($0) }) {
                return
            }
            if let without, let nodeName = n["name"] as? String, nodeName.hasSuffix(without) {
                // Left out of the model, but where it was still counts for where the model stands.
                let kept = perMaterial
                perMaterial = droppedMaterial
                if let mi = n["mesh"] as? Int { gather(mi, parent * nodeMatrix(n)) }
                droppedMaterial = perMaterial
                perMaterial = kept
                return
            }
            let world = parent * nodeMatrix(n)
            if let mi = n["mesh"] as? Int { gather(mi, world) }
            for c in n["children"] as? [Int] ?? [] { visit(c, world) }
        }

        let scenes = json["scenes"] as? [[String: Any]] ?? []
        let sceneIndex = json["scene"] as? Int ?? 0
        let roots = (scenes.isEmpty ? nil : scenes[sceneIndex]["nodes"] as? [Int]) ?? Array(0..<nodes.count)
        for r in roots { visit(r, .identity) }

        var allVerts: [Vertex] = []
        var allIndices: [UInt32] = []
        var subs: [Submesh] = []
        for key in perMaterial.keys.sorted() {
            let b = perMaterial[key]!
            let base = UInt32(allVerts.count)
            subs.append(Submesh(indexStart: allIndices.count, indexCount: b.indices.count,
                                material: materials[Swift.min(key, materials.count - 1)]))
            allVerts.append(contentsOf: b.verts)
            allIndices.append(contentsOf: b.indices.map { $0 + base })
        }
        guard !allVerts.isEmpty else { return nil }
        var mn = float3(repeating: .greatestFiniteMagnitude), mx = -mn
        for v in allVerts {
            let p = float3(v.px, v.py, v.pz)
            mn = simd_min(mn, p)
            mx = simd_max(mx, p)
        }
        for b in droppedMaterial.values {
            for v in b.verts {
                mn = simd_min(mn, float3(v.px, v.py, v.pz))
                mx = simd_max(mx, float3(v.px, v.py, v.pz))
            }
        }
        let shift = float3(-(mn.x + mx.x) * 0.5, -mn.y, -(mn.z + mx.z) * 0.5)
        if part != nil {
            // The part instead, moved as the model is.
            allVerts = []
            allIndices = []
            subs = []
            for key in partMaterial.keys.sorted() {
                let b = partMaterial[key]!
                let base = UInt32(allVerts.count)
                subs.append(Submesh(indexStart: allIndices.count, indexCount: b.indices.count,
                                    material: materials[Swift.min(key, materials.count - 1)]))
                allVerts.append(contentsOf: b.verts)
                allIndices.append(contentsOf: b.indices.map { $0 + base })
            }
            guard !allVerts.isEmpty else { return nil }
            mn = float3(repeating: .greatestFiniteMagnitude)
            mx = -mn
            for v in allVerts {
                mn = simd_min(mn, float3(v.px, v.py, v.pz))
                mx = simd_max(mx, float3(v.px, v.py, v.pz))
            }
        }
        for i in allVerts.indices {
            allVerts[i].px += shift.x
            allVerts[i].py += shift.y
            allVerts[i].pz += shift.z
        }
        let vb = device.makeBuffer(bytes: allVerts, length: allVerts.count * MemoryLayout<Vertex>.stride, options: .storageModeShared)!
        let ib = device.makeBuffer(bytes: allIndices, length: allIndices.count * 4, options: .storageModeShared)!
        vb.label = name
        return Model(name: name, vertexBuffer: vb, indexBuffer: ib, submeshes: subs,
                     bounds: AABB(min: mn + shift, max: mx + shift))
    }
}

/// Loads each named model at most once.
final class ModelLibrary {
    let device: MTLDevice
    let textures: TextureLibrary
    private var cache: [String: Model] = [:]

    init(device: MTLDevice, textures: TextureLibrary) {
        self.device = device
        self.textures = textures
    }

    func model(_ name: String) -> Model {
        if let m = cache[name] { return m }
        guard let m = GLTFLoader.load(name: name, device: device, textures: textures) else {
            fatalError("Required model missing: \(name). Run Tools/fetch_assets.py")
        }
        cache[name] = m
        return m
    }

    /// One part of a model, laid out apart in its file for show (a pistol's magazine), where it belongs in the model
    /// (`GLTFLoader.load`'s `part`). Nil if there is no such part.
    func part(_ name: String, _ node: String) -> Model? {
        let key = name + "#" + node
        if let m = cache[key] { return m }
        guard !missingParts.contains(key) else { return nil }
        guard let m = GLTFLoader.load(name: name, device: device, textures: textures, part: node) else {
            missingParts.insert(key)
            return nil
        }
        cache[key] = m
        return m
    }
    private var missingParts: Set<String> = []

    /// The same model in another finish: the same shape, drawn with the pictures in `models/<name>/skins/<skin>`
    /// wherever that folder has one of the same name as the model's own. Without any, it is the model as it comes.
    func model(_ name: String, skin: String) -> Model {
        let key = name + "@" + skin
        if let m = cache[key] { return m }
        let made = reskin(model(name), name: name, skin: skin, key: key)
        cache[key] = made
        return made
    }

    /// The model with one of its nodes left out (the marksman rifle's own scope, for the digital one), standing just where
    /// the whole model does, in a finish as `model(_:skin:)` gives it.
    func model(_ name: String, skin: String?, without node: String) -> Model {
        let key = name + "-" + node + (skin.map { "@" + $0 } ?? "")
        if let m = cache[key] { return m }
        guard let base = GLTFLoader.load(name: name, device: device, textures: textures, without: node) else { return model(name) }
        let made = skin.map { reskin(base, name: name, skin: $0, key: key) } ?? base
        cache[key] = made
        return made
    }

    /// `base`, drawn with the pictures in `models/<name>/skins/<skin>` in place of its own wherever there is one.
    private func reskin(_ base: Model, name: String, skin: String, key: String) -> Model {
        let folder = AssetPath.root.appendingPathComponent("models/\(name)/skins/\(skin)")
        func standIn(for file: URL?) -> URL? {
            guard let file else { return nil }
            let other = folder.appendingPathComponent(file.lastPathComponent)
            return FileManager.default.fileExists(atPath: other.path) ? other : nil
        }
        var changed = false
        var remade: [ObjectIdentifier: Material] = [:]
        let submeshes = base.submeshes.map { sub -> Submesh in
            let was = sub.material
            if let done = remade[ObjectIdentifier(was)] { return Submesh(indexStart: sub.indexStart, indexCount: sub.indexCount, material: done) }
            let now = Material(albedo: was.albedo, normal: was.normal, arm: was.arm)
            now.metallic = was.metallic
            now.roughness = was.roughness
            now.normalStrength = was.normalStrength
            now.specular = was.specular
            now.subsurface = was.subsurface
            now.people = was.people
            if let colour = standIn(for: was.albedoFile) {
                now.albedo = textures.load(colour, srgb: true)
                changed = true
            }
            if let shine = standIn(for: was.armFile) {
                now.arm = textures.load(shine, srgb: false)
                changed = true
            }
            remade[ObjectIdentifier(was)] = now
            return Submesh(indexStart: sub.indexStart, indexCount: sub.indexCount, material: now)
        }
        return changed ? Model(name: key, vertexBuffer: base.vertexBuffer, indexBuffer: base.indexBuffer, submeshes: submeshes, bounds: base.bounds) : base
    }
}

/// Models' triangles read on the CPU alone, for collision: no device, no textures. The game's own models (`models/<name>`)
/// come flattened and re-based exactly as `GLTFLoader.load` does it; the vegetation's scans (`vegetation/...`) as
/// `VegMesh.load` reads them, the first mesh as it stands.
enum ShapeReader {
    typealias Tri = (float3, float3, float3)

    private static func parse(_ file: URL) -> (json: [String: Any], buffers: [Data])? {
        guard let data = try? Data(contentsOf: file), let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let dir = file.deletingLastPathComponent()
        let buffers = (json["buffers"] as? [[String: Any]] ?? []).map { b -> Data in
            guard let uri = b["uri"] as? String else { return Data() }
            if uri.hasPrefix("data:"), let comma = uri.firstIndex(of: ",") { return Data(base64Encoded: String(uri[uri.index(after: comma)...])) ?? Data() }
            return (try? Data(contentsOf: dir.appendingPathComponent(uri.removingPercentEncoding ?? uri))) ?? Data()
        }
        return (json, buffers)
    }

    private static func reader(_ json: [String: Any], _ buffers: [Data]) -> (floats: (Int) -> [float3], indices: (Int) -> [UInt32]) {
        let views = json["bufferViews"] as? [[String: Any]] ?? []
        let accessors = json["accessors"] as? [[String: Any]] ?? []
        func floats(_ i: Int) -> [float3] {
            let acc = accessors[i], view = views[acc["bufferView"] as! Int]
            let count = acc["count"] as! Int
            let bytes = buffers[view["buffer"] as? Int ?? 0]
            let offset = (view["byteOffset"] as? Int ?? 0) + (acc["byteOffset"] as? Int ?? 0)
            let stride = (view["byteStride"] as? Int) ?? 12
            guard count > 0, offset + (count - 1) * stride + 12 <= bytes.count else { return [] }
            return bytes.withUnsafeBytes { raw in
                (0..<count).map { k in
                    float3(raw.loadUnaligned(fromByteOffset: offset + k * stride, as: Float.self),
                           raw.loadUnaligned(fromByteOffset: offset + k * stride + 4, as: Float.self),
                           raw.loadUnaligned(fromByteOffset: offset + k * stride + 8, as: Float.self))
                }
            }
        }
        func indices(_ i: Int) -> [UInt32] {
            let acc = accessors[i], view = views[acc["bufferView"] as! Int]
            let count = acc["count"] as! Int
            let bytes = buffers[view["buffer"] as? Int ?? 0]
            let offset = (view["byteOffset"] as? Int ?? 0) + (acc["byteOffset"] as? Int ?? 0)
            let type = acc["componentType"] as? Int ?? 5125
            let size = type == 5125 ? 4 : type == 5123 ? 2 : 1
            guard offset + count * size <= bytes.count else { return [] }
            return bytes.withUnsafeBytes { raw in
                (0..<count).map { k in
                    switch type {
                    case 5125: return raw.loadUnaligned(fromByteOffset: offset + k * 4, as: UInt32.self)
                    case 5123: return UInt32(raw.loadUnaligned(fromByteOffset: offset + k * 2, as: UInt16.self))
                    default: return UInt32(raw.loadUnaligned(fromByteOffset: offset + k, as: UInt8.self))
                    }
                }
            }
        }
        return (floats, indices)
    }

    /// Read each time: the shapes fitted to them are what is kept (`PropCollider.fit`).
    private static func cached(_ key: String, _ make: () -> [Tri]) -> [Tri] { make() }

    /// One of the game's models, as `GLTFLoader.load` places it: its XZ middle at the origin, its lowest point at y = 0.
    static func model(_ name: String) -> [Tri] {
        cached("model:" + name) {
            guard let (json, buffers) = parse(AssetPath.root.appendingPathComponent("models/\(name)/\(name).gltf")) else { return [] }
            let read = reader(json, buffers)
            let meshes = json["meshes"] as? [[String: Any]] ?? []
            let nodes = json["nodes"] as? [[String: Any]] ?? []
            var points: [float3] = []
            var tris: [(Int, Int, Int)] = []
            func matrix(_ n: [String: Any]) -> float4x4 {
                if let m = n["matrix"] as? [NSNumber], m.count == 16 {
                    let f = m.map { $0.floatValue }
                    return float4x4(columns: (float4(f[0], f[1], f[2], f[3]), float4(f[4], f[5], f[6], f[7]),
                                              float4(f[8], f[9], f[10], f[11]), float4(f[12], f[13], f[14], f[15])))
                }
                var out = float4x4.identity
                if let t = n["translation"] as? [NSNumber], t.count == 3 { out = out * float4x4(translation: float3(t[0].floatValue, t[1].floatValue, t[2].floatValue)) }
                if let r = n["rotation"] as? [NSNumber], r.count == 4 {
                    out = out * float4x4(simd_quatf(ix: r[0].floatValue, iy: r[1].floatValue, iz: r[2].floatValue, r: r[3].floatValue))
                }
                if let s = n["scale"] as? [NSNumber], s.count == 3 { out = out * float4x4(scale: float3(s[0].floatValue, s[1].floatValue, s[2].floatValue)) }
                return out
            }
            func visit(_ i: Int, _ parent: float4x4) {
                let n = nodes[i]
                if let nodeName = n["name"] as? String, let skip = GLTFLoader.excluded[name], skip.contains(where: { nodeName.contains($0) }) { return }
                let world = parent * matrix(n)
                if let mi = n["mesh"] as? Int {
                    for prim in meshes[mi]["primitives"] as? [[String: Any]] ?? [] {
                        guard let pa = (prim["attributes"] as? [String: Int])?["POSITION"] else { continue }
                        let base = points.count
                        points += read.floats(pa).map { world.transformPoint($0) }
                        let n = UInt32(points.count - base)
                        let idx = (prim["indices"] as? Int).map(read.indices) ?? (0..<n).map { $0 }
                        for k in stride(from: 0, to: idx.count - 2, by: 3) where idx[k] < n && idx[k + 1] < n && idx[k + 2] < n {
                            tris.append((base + Int(idx[k]), base + Int(idx[k + 1]), base + Int(idx[k + 2])))
                        }
                    }
                }
                for c in n["children"] as? [Int] ?? [] { visit(c, world) }
            }
            let scenes = json["scenes"] as? [[String: Any]] ?? []
            let roots = (scenes.isEmpty ? nil : scenes[json["scene"] as? Int ?? 0]["nodes"] as? [Int]) ?? Array(0..<nodes.count)
            for r in roots { visit(r, .identity) }
            guard !points.isEmpty else { return [] }
            var mn = float3(repeating: .greatestFiniteMagnitude), mx = -mn
            for p in points { mn = simd_min(mn, p); mx = simd_max(mx, p) }
            let shift = float3(-(mn.x + mx.x) * 0.5, -mn.y, -(mn.z + mx.z) * 0.5)
            return tris.map { (points[$0.0] + shift, points[$0.1] + shift, points[$0.2] + shift) }
        }
    }

    /// A vegetation scan (`vegetation/<relative>`), the first mesh as it stands.
    static func scan(_ relative: String) -> [Tri] {
        cached("scan:" + relative) {
            guard let (json, buffers) = parse(AssetPath.root.appendingPathComponent("vegetation").appendingPathComponent(relative)),
                  let prims = ((json["meshes"] as? [[String: Any]])?.first)?["primitives"] as? [[String: Any]] else { return [] }
            let read = reader(json, buffers)
            var out: [Tri] = []
            for prim in prims {
                guard let pa = (prim["attributes"] as? [String: Int])?["POSITION"], let ia = prim["indices"] as? Int else { continue }
                let p = read.floats(pa), idx = read.indices(ia)
                for k in stride(from: 0, to: idx.count - 2, by: 3) where Int(idx[k]) < p.count && Int(idx[k + 1]) < p.count && Int(idx[k + 2]) < p.count {
                    out.append((p[Int(idx[k])], p[Int(idx[k + 1])], p[Int(idx[k + 2])]))
                }
            }
            return out
        }
    }
}
