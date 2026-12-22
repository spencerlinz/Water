import Foundation
import ImageIO
import Metal
import MetalKit
import QuartzCore
import simd

/// One vertex of a facade mesh (28 bytes; `Shaders/Facades.msl` reads the same layout).
/// `nrm`: the normal as three signed bytes and the sky visibility as an unsigned one.
/// `info` for frames and trim: material or kit layer | paint or tint << 8 | 1 << 16 for a kit layer.
/// `info` for glass and weathering: kind | glass colour << 8 | look << 16 | seed << 24; `u, v` are then the pane's own
/// 0...1 (the decal's metres across and 0...1 up).
struct FacadeVertex {
    var px: Float, py: Float, pz: Float
    var nrm: UInt32
    var u: Float, v: Float
    var info: UInt32
}

/// The facade kit as the meshes are built from it: every piece's triangles on the CPU, and its textures on the GPU.
final class FacadeKit {
    struct Part {
        var layer: Int
        var positions: [float3] = []
        var normals: [float3] = []
        var uvs: [float2] = []
        var indices: [UInt32] = []
    }
    struct Module {
        /// Near and far versions, each a part per texture layer.
        var lods: [[Part]] = [[], []]
        var glass: Part?
        /// The glass's extent in the piece's frame: x0, x1, y0, y1.
        var glassRect = SIMD4<Float>(0, 1, 0, 1)
    }
    private(set) var modules: [Module] = []
    let layers: [String]
    private(set) var albedo: MTLTexture?
    private(set) var normal: MTLTexture?
    private(set) var arm: MTLTexture?
    /// Each layer's mean brightness (for repainting).
    private(set) var meanLum: [Float] = []

    /// Without a `library` only the shapes are read, not the textures (for `--leak-report`).
    init?(device: MTLDevice, queue: MTLCommandQueue, library: MTLLibrary?) {
        let dir = AssetPath.root.appendingPathComponent("models/facade_kit")
        guard let data = try? Data(contentsOf: dir.appendingPathComponent("facade_kit.gltf")),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let bin = try? Data(contentsOf: dir.appendingPathComponent("facade_kit.bin")) else {
            print("facade kit missing: run Tools/build_facade_models.py")
            return nil
        }
        layers = ((json["extras"] as? [String: Any])?["layers"] as? [String]) ?? FacadeLayers.names
        let views = json["bufferViews"] as? [[String: Any]] ?? []
        let accessors = json["accessors"] as? [[String: Any]] ?? []
        let meshes = json["meshes"] as? [[String: Any]] ?? []
        let nodes = json["nodes"] as? [[String: Any]] ?? []
        func floats(_ i: Int, _ comps: Int) -> [Float] {
            let a = accessors[i], v = views[a["bufferView"] as! Int]
            let count = (a["count"] as! Int) * comps
            let off = (v["byteOffset"] as? Int ?? 0) + (a["byteOffset"] as? Int ?? 0)
            return bin.withUnsafeBytes { raw in (0..<count).map { raw.loadUnaligned(fromByteOffset: off + $0 * 4, as: Float.self) } }
        }
        func uints(_ i: Int) -> [UInt32] {
            let a = accessors[i], v = views[a["bufferView"] as! Int]
            let count = a["count"] as! Int
            let off = (v["byteOffset"] as? Int ?? 0) + (a["byteOffset"] as? Int ?? 0)
            return bin.withUnsafeBytes { raw in (0..<count).map { raw.loadUnaligned(fromByteOffset: off + $0 * 4, as: UInt32.self) } }
        }
        func parts(_ mesh: Int) -> (frame: [Part], glass: Part?) {
            var out: [Part] = []
            var glass: Part?
            for prim in meshes[mesh]["primitives"] as? [[String: Any]] ?? [] {
                let attrs = prim["attributes"] as? [String: Int] ?? [:]
                guard let pa = attrs["POSITION"], let na = attrs["NORMAL"], let ta = attrs["TEXCOORD_0"], let ia = prim["indices"] as? Int else { continue }
                let mat = prim["material"] as? Int ?? 0
                let p = floats(pa, 3), n = floats(na, 3), t = floats(ta, 2)
                var part = Part(layer: mat)
                for k in 0..<(p.count / 3) {
                    part.positions.append(float3(p[k * 3], p[k * 3 + 1], p[k * 3 + 2]))
                    part.normals.append(float3(n[k * 3], n[k * 3 + 1], n[k * 3 + 2]))
                    part.uvs.append(float2(t[k * 2], t[k * 2 + 1]))
                }
                part.indices = uints(ia)
                if mat >= layers.count { glass = part } else { out.append(part) }
            }
            return (out, glass)
        }
        var byName: [String: [String: Any]] = [:]
        for n in nodes { if let name = n["name"] as? String { byName[name] = n } }
        for m in FacadeModule.allCases {
            var mod = Module()
            if let n0 = byName[m.node], let mesh0 = n0["mesh"] as? Int {
                let (frame, glass) = parts(mesh0)
                mod.lods[0] = frame
                mod.glass = glass
                if let r = (n0["extras"] as? [String: Any])?["glassRect"] as? [NSNumber], r.count == 4 {
                    mod.glassRect = SIMD4(r[0].floatValue, r[1].floatValue, r[2].floatValue, r[3].floatValue)
                }
                if let n1 = byName[m.node + ".lod1"], let mesh1 = n1["mesh"] as? Int { mod.lods[1] = parts(mesh1).frame } else { mod.lods[1] = frame }
            } else if m.windowUnit == nil {
                print("facade kit: no piece \(m.node)")
            }
            modules.append(mod)
        }
        if let library { loadTextures(device: device, queue: queue, library: library, dir: dir.appendingPathComponent("textures")) }
    }

    subscript(_ m: FacadeModule) -> Module { modules[Int(m.rawValue)] }

    /// The layers' pictures in three arrays (colour, normal and AO/roughness/metal), as the city's are made.
    private func loadTextures(device: MTLDevice, queue: MTLCommandQueue, library: MTLLibrary, dir: URL) {
        let loader = MTKTextureLoader(device: device)
        var sources = [MTLTexture?](repeating: nil, count: layers.count * 3)
        var lums = [Float](repeating: 0.2, count: layers.count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: layers.count * 3) { i in
            let kind = i % 3
            let suffix = ["diff", "nor", "arm"][kind]
            let opts: [MTKTextureLoader.Option: Any] = [
                .SRGB: kind == 0, .generateMipmaps: true, .allocateMipmaps: true, .origin: MTKTextureLoader.Origin.topLeft,
                .textureUsage: MTLTextureUsage.shaderRead.rawValue, .textureStorageMode: MTLStorageMode.private.rawValue,
            ]
            let url = dir.appendingPathComponent("\(layers[i / 3])_\(suffix).jpg")
            let t = try? loader.newTexture(URL: url, options: opts)
            var lum: Float?
            if kind == 0, let src = CGImageSourceCreateWithURL(url as CFURL, nil), let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) {
                // The picture's mean brightness (linear), from an 8x8 copy.
                var px = [UInt8](repeating: 0, count: 8 * 8 * 4)
                if let ctx = CGContext(data: &px, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 32, space: CGColorSpaceCreateDeviceRGB(),
                                       bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                    ctx.interpolationQuality = .medium
                    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 8, height: 8))
                    var sum: Float = 0
                    for k in 0..<64 {
                        func lin(_ c: UInt8) -> Float { pow(Float(c) / 255, 2.2) }
                        sum += 0.3 * lin(px[k * 4]) + 0.6 * lin(px[k * 4 + 1]) + 0.1 * lin(px[k * 4 + 2])
                    }
                    lum = sum / 64
                }
            }
            lock.lock()
            sources[i] = t
            if let l = lum { lums[i / 3] = l }
            lock.unlock()
        }
        meanLum = lums
        func array(_ format: MTLPixelFormat, _ size: Int) -> MTLTexture {
            let d = MTLTextureDescriptor()
            d.textureType = .type2DArray
            d.pixelFormat = format
            d.width = size
            d.height = size
            d.arrayLength = layers.count
            d.mipmapLevelCount = Int(log2(Double(size))) + 1
            d.usage = [.shaderRead, .renderTarget]
            d.storageMode = .private
            return device.makeTexture(descriptor: d)!
        }
        // 768 for colour is as sharp as a window frame needs at arm's length; shine reads fine at 256. About 70 MB in all.
        let targets = [array(.rgba8Unorm_srgb, 768), array(.rgba8Unorm, 512), array(.rgba8Unorm, 256)]
        func pipeline(_ format: MTLPixelFormat) -> MTLRenderPipelineState? {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: "fullscreen_vs")
            d.fragmentFunction = library.makeFunction(name: "resample_fs")
            d.colorAttachments[0].pixelFormat = format
            return try? device.makeRenderPipelineState(descriptor: d)
        }
        guard let pSRGB = pipeline(.rgba8Unorm_srgb), let pLinear = pipeline(.rgba8Unorm), let cb = queue.makeCommandBuffer() else { return }
        for i in 0..<layers.count {
            for kind in 0..<3 {
                let rp = MTLRenderPassDescriptor()
                rp.colorAttachments[0].texture = targets[kind]
                rp.colorAttachments[0].slice = i
                rp.colorAttachments[0].loadAction = .clear
                rp.colorAttachments[0].clearColor = kind == 1 ? MTLClearColor(red: 0.5, green: 0.5, blue: 1, alpha: 1) : MTLClearColor(red: 1, green: 1, blue: 1, alpha: 1)
                rp.colorAttachments[0].storeAction = .store
                guard let enc = cb.makeRenderCommandEncoder(descriptor: rp) else { continue }
                if let src = sources[i * 3 + kind] {
                    enc.setRenderPipelineState(kind == 0 ? pSRGB : pLinear)
                    var lod = Float(Swift.max(0, log2(Double(src.width) / Double(targets[kind].width))))
                    enc.setFragmentBytes(&lod, length: 4, index: 0)
                    enc.setFragmentTexture(src, index: 0)
                    enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                }
                enc.endEncoding()
            }
        }
        if let blit = cb.makeBlitCommandEncoder() {
            for t in targets { blit.generateMipmaps(for: t) }
            blit.endEncoding()
        }
        cb.commit()
        cb.waitUntilCompleted()
        albedo = targets[0]
        normal = targets[1]
        arm = targets[2]
    }
}

/// Turns a chunk's facade dressing (`FacadeSet`) into meshes: the frames and trim near (the kit's detailed pieces), the
/// same far (their decimated versions, small pieces left out), and the glass and weathering, drawn see-through after
/// everything solid.
struct FacadeMesher {
    let kit: FacadeKit
    let set: FacadeSet
    let city: CityModel

    enum Kind: Int { case near = 0, far = 1, glass = 2 }

    struct Data {
        var vertices: [FacadeVertex] = []
        var indices: [UInt32] = []
    }

    @inline(__always) static func pack(_ n: float3, ao: Float) -> UInt32 {
        func s8(_ v: Float) -> UInt32 { UInt32(UInt8(bitPattern: Int8(Swift.max(-127, Swift.min(127, (v * 127).rounded()))))) }
        let a = UInt32(Swift.max(0, Swift.min(255, (ao * 255).rounded())))
        return s8(n.x) | s8(n.y) << 8 | s8(n.z) << 16 | a << 24
    }

    /// Near meshes are built a 32 m cell of a chunk at a time (4 x 4 to a chunk), so only what is really near is drawn
    /// in full detail.
    static let cells = 4

    static func cell(_ city: CityModel, _ chunk: Int, _ x: Float, _ z: Float) -> Int {
        let o = city.chunkOrigin(chunk)
        let size = CityModel.chunkSize / Float(cells)
        let cx = Swift.min(Swift.max(Int((x - o.x) / size), 0), cells - 1), cz = Swift.min(Swift.max(Int((z - o.y) / size), 0), cells - 1)
        return cz * cells + cx
    }

    /// `cell` picks one cell of the chunk for a near mesh.
    func build(chunk: Int, kind: Kind, cell: Int = -1) -> Data {
        var d = Data()
        // What is fixed to a part of a wall that has come down goes with it (`GameCollapse.swift`): the pieces and trim
        // by their part, the glass and weathering by where they are.
        let down = city.damage?.current.down ?? PartBits()
        switch kind {
        case .near, .far:
            let lod = kind == .near ? 0 : 1
            for i in set.pieceRanges[chunk] {
                let p = set.pieces[i]
                if lod == 1 && p.flags & FacadePiece.nearOnly != 0 { continue }
                if cell >= 0 && FacadeMesher.cell(city, chunk, p.origin.x, p.origin.z) != cell { continue }
                if down.has(box: p.part) { continue }
                if p.module.windowUnit != nil { WindowKit.emit(p, lod: lod, seed: seed(WindowKit.dicePoint(p)), broken: city.glass?.broken(piece: i) ?? false, into: &d) } else { emit(piece: p, lod: lod, into: &d) }
            }
            for b in set.boxes[set.boxRanges[chunk]] {
                if !b.drawn || (lod == 1 && b.nearOnly) { continue }
                if cell >= 0 && FacadeMesher.cell(city, chunk, (b.min.x + b.max.x) * 0.5, (b.min.z + b.max.z) * 0.5) != cell { continue }
                if down.has(box: b.part) { continue }
                emit(box: b, into: &d)
            }
        case .glass:
            let zones = down.isEmpty ? [] : downZones(chunk)
            func gone(_ p: float3) -> Bool { zones.contains { $0.contains(p) } }
            for i in set.pieceRanges[chunk] where !down.has(box: set.pieces[i].part) {
                let p = set.pieces[i]
                if p.module.windowUnit != nil, city.glass?.broken(piece: i) ?? false {
                    WindowKit.emitShards(p, seed: seed(WindowKit.dicePoint(p)), into: &d)
                } else if p.module.windowUnit != nil { WindowKit.emitGlass(p, seed: seed(WindowKit.dicePoint(p)), into: &d) } else { emitGlass(piece: p, into: &d) }
            }
            for p in set.panes[set.paneRanges[chunk]] where !gone(p.origin + float3(0, p.height * 0.5, 0)) { emit(pane: p, into: &d) }
            for decal in set.decals[set.decalRanges[chunk]] where !gone(decal.origin + decal.face.right * (decal.width * 0.5) + float3(0, decal.height * 0.5, 0)) {
                emit(decal: decal, into: &d)
            }
        }
        return d
    }

    /// Where the dressing of each part of an outside wall that is down near a chunk lay (`CityStructure.dressingZone`).
    private func downZones(_ chunk: Int) -> [AABB] {
        guard let s = city.structure, let st = city.damage?.current, !st.fallen.isEmpty else { return [] }
        let cb = set.bounds[chunk]
        guard cb.min.x <= cb.max.x else { return [] }
        var out: [AABB] = []
        for b in s.buildings(near: cb, margin: 2) {
            for id in st.fallen[b]?.parts ?? [] { if let z = s.dressingZone(id) { out.append(z) } }
        }
        return out
    }

    private func emit(piece p: FacadePiece, lod: Int, into d: inout Data) {
        let m = kit[p.module]
        let s = p.scale
        let flip = s.x * s.y * s.z < 0
        let right = p.face.right, out = p.face.out
        let shear = s.z / s.x
        let unit: Float = 3.0
        for part in m.lods[lod] {
            let layer = p.layer != 255 ? Int(p.layer) : part.layer
            let info = UInt32(layer) | UInt32(p.paint) << 8 | 1 << 16
            var local = part.positions
            if p.flags & (FacadePiece.mitreStart | FacadePiece.mitreEnd) != 0 {
                for k in local.indices {
                    if p.flags & FacadePiece.mitreStart != 0 && local[k].x < 0.012 { local[k].x -= local[k].z * shear }
                    if p.flags & FacadePiece.mitreEnd != 0 && local[k].x > unit - 0.012 { local[k].x += local[k].z * shear }
                }
            }
            let clip = p.clipTop
            let base = UInt32(d.vertices.count)
            for k in local.indices {
                let q = local[k]
                let w = p.world(q)
                let nl = part.normals[k]
                var n = right * (nl.x / s.x) + float3(0, nl.y / s.y, 0) + out * (nl.z / s.z)
                let len = length(n)
                n = len > 1e-6 ? n / len : out
                d.vertices.append(FacadeVertex(px: w.x, py: w.y, pz: w.z, nrm: FacadeMesher.pack(n, ao: 1), u: part.uvs[k].x, v: part.uvs[k].y, info: info))
            }
            if clip < .greatestFiniteMagnitude {
                // Keep what is below `clip` (local y): whole triangles below it, cut ones clipped.
                var t = 0
                while t + 2 < part.indices.count {
                    let ia = Int(part.indices[t]), ib = Int(part.indices[t + 1]), ic = Int(part.indices[t + 2])
                    t += 3
                    let ya = local[ia].y, yb = local[ib].y, yc = local[ic].y
                    if ya <= clip && yb <= clip && yc <= clip {
                        if flip { d.indices.append(contentsOf: [base + UInt32(ia), base + UInt32(ic), base + UInt32(ib)]) } else {
                            d.indices.append(contentsOf: [base + UInt32(ia), base + UInt32(ib), base + UInt32(ic)])
                        }
                        continue
                    }
                    if ya > clip && yb > clip && yc > clip { continue }
                    // Clip the triangle against the plane: new vertices where its edges cross.
                    let corners = [ia, ib, ic]
                    var poly: [UInt32] = []
                    for e in 0..<3 {
                        let i0 = corners[e], i1 = corners[(e + 1) % 3]
                        let y0 = local[i0].y, y1 = local[i1].y
                        if y0 <= clip { poly.append(base + UInt32(i0)) }
                        if (y0 <= clip) != (y1 <= clip) {
                            let f = (clip - y0) / (y1 - y0)
                            let v0 = d.vertices[Int(base) + i0], v1 = d.vertices[Int(base) + i1]
                            var v = v0
                            v.px = v0.px + (v1.px - v0.px) * f
                            v.py = v0.py + (v1.py - v0.py) * f
                            v.pz = v0.pz + (v1.pz - v0.pz) * f
                            v.u = v0.u + (v1.u - v0.u) * f
                            v.v = v0.v + (v1.v - v0.v) * f
                            d.vertices.append(v)
                            poly.append(UInt32(d.vertices.count - 1))
                        }
                    }
                    if poly.count >= 3 {
                        for k in 1..<(poly.count - 1) {
                            if flip { d.indices.append(contentsOf: [poly[0], poly[k + 1], poly[k]]) } else {
                                d.indices.append(contentsOf: [poly[0], poly[k], poly[k + 1]])
                            }
                        }
                    }
                }
            } else if flip {
                var t = 0
                while t + 2 < part.indices.count {
                    d.indices.append(contentsOf: [base + part.indices[t], base + part.indices[t + 2], base + part.indices[t + 1]])
                    t += 3
                }
            } else {
                d.indices.append(contentsOf: part.indices.map { $0 + base })
            }
        }
    }

    private func emit(box b: FacadeBox, into d: inout Data) {
        let info = UInt32(b.mat.rawValue) | UInt32(b.tint) << 8
        let mn = b.min, mx = b.max
        func quad(_ a: float3, _ bb: float3, _ c: float3, _ e: float3, _ n: float3, _ uv: [float2], ao: (Float, Float)) {
            let base = UInt32(d.vertices.count)
            for (k, p) in [a, bb, c, e].enumerated() {
                let aoV = k < 2 ? ao.0 : ao.1
                d.vertices.append(FacadeVertex(px: p.x, py: p.y, pz: p.z, nrm: FacadeMesher.pack(n, ao: aoV), u: uv[k].x, v: uv[k].y, info: info))
            }
            d.indices.append(contentsOf: [base, base + 1, base + 2, base, base + 2, base + 3])
        }
        let s = mx - mn
        // Side faces: u along the face, v up (the shader flips v on sides as the city does); metres from the box's corner.
        if b.back != .north {
            quad(float3(mx.x, mn.y, mn.z), float3(mn.x, mn.y, mn.z), float3(mn.x, mx.y, mn.z), float3(mx.x, mx.y, mn.z), float3(0, 0, -1),
                 [float2(0, mn.y), float2(s.x, mn.y), float2(s.x, mx.y), float2(0, mx.y)], ao: (0.8, 1))
        }
        if b.back != .south {
            quad(float3(mn.x, mn.y, mx.z), float3(mx.x, mn.y, mx.z), float3(mx.x, mx.y, mx.z), float3(mn.x, mx.y, mx.z), float3(0, 0, 1),
                 [float2(0, mn.y), float2(s.x, mn.y), float2(s.x, mx.y), float2(0, mx.y)], ao: (0.8, 1))
        }
        if b.back != .west {
            quad(float3(mn.x, mn.y, mn.z), float3(mn.x, mn.y, mx.z), float3(mn.x, mx.y, mx.z), float3(mn.x, mx.y, mn.z), float3(-1, 0, 0),
                 [float2(0, mn.y), float2(s.z, mn.y), float2(s.z, mx.y), float2(0, mx.y)], ao: (0.8, 1))
        }
        if b.back != .east {
            quad(float3(mx.x, mn.y, mx.z), float3(mx.x, mn.y, mn.z), float3(mx.x, mx.y, mn.z), float3(mx.x, mx.y, mx.z), float3(1, 0, 0),
                 [float2(0, mn.y), float2(s.z, mn.y), float2(s.z, mx.y), float2(0, mx.y)], ao: (0.8, 1))
        }
        quad(float3(mn.x, mx.y, mx.z), float3(mx.x, mx.y, mx.z), float3(mx.x, mx.y, mn.z), float3(mn.x, mx.y, mn.z), float3(0, 1, 0),
             [float2(0, s.z), float2(s.x, s.z), float2(s.x, 0), float2(0, 0)], ao: (1, 1))
        quad(float3(mn.x, mn.y, mn.z), float3(mx.x, mn.y, mn.z), float3(mx.x, mn.y, mx.z), float3(mn.x, mn.y, mx.z), float3(0, -1, 0),
             [float2(0, 0), float2(s.x, 0), float2(s.x, s.z), float2(0, s.z)], ao: (0.6, 0.6))
    }

    @inline(__always) private func glassInfo(kind: UInt32, glass: UInt8, look: UInt8, seed: UInt32) -> UInt32 {
        kind | UInt32(glass & 7) << 8 | UInt32(look) << 16 | (seed & 0xFF) << 24
    }

    private func seed(_ p: float3) -> UInt32 {
        var h = UInt32(bitPattern: Int32(p.x * 7.3)) &* 73856093 ^ UInt32(bitPattern: Int32(p.y * 5.1)) &* 19349663 ^ UInt32(bitPattern: Int32(p.z * 3.7)) &* 83492791
        h ^= h >> 13
        return h
    }

    private func emitGlass(piece p: FacadePiece, into d: inout Data) {
        let m = kit[p.module]
        guard let g = m.glass else { return }
        let r = m.glassRect
        let out = p.face.out
        let info = glassInfo(kind: 0, glass: p.glass, look: p.look, seed: seed(p.origin))
        let nrm = FacadeMesher.pack(out, ao: 1)
        let base = UInt32(d.vertices.count)
        for q in g.positions {
            let w = p.world(q)
            let u = (q.x - r.x) / Swift.max(r.y - r.x, 1e-3), v = (q.y - r.z) / Swift.max(r.w - r.z, 1e-3)
            d.vertices.append(FacadeVertex(px: w.x, py: w.y, pz: w.z, nrm: nrm, u: u, v: v, info: info))
        }
        if p.scale.x * p.scale.y * p.scale.z < 0 {
            var t = 0
            while t + 2 < g.indices.count {
                d.indices.append(contentsOf: [base + g.indices[t], base + g.indices[t + 2], base + g.indices[t + 1]])
                t += 3
            }
        } else {
            d.indices.append(contentsOf: g.indices.map { $0 + base })
        }
    }

    /// A rectangle on a wall: `origin` its bottom middle, pushed `out` from the face.
    private func rect(_ face: FacadeFace, _ origin: float3, x0: Float, x1: Float, height: Float, out: Float, info: UInt32, uv: (Float, Float, Float, Float),
                      into d: inout Data) {
        let r = face.right, o = face.out
        let base = UInt32(d.vertices.count)
        let nrm = FacadeMesher.pack(o, ao: 1)
        let pts = [origin + r * x0 + o * out, origin + r * x1 + o * out, origin + r * x1 + o * out + float3(0, height, 0), origin + r * x0 + o * out + float3(0, height, 0)]
        let uvs = [float2(uv.0, uv.2), float2(uv.1, uv.2), float2(uv.1, uv.3), float2(uv.0, uv.3)]
        for k in 0..<4 { d.vertices.append(FacadeVertex(px: pts[k].x, py: pts[k].y, pz: pts[k].z, nrm: nrm, u: uvs[k].x, v: uvs[k].y, info: info)) }
        d.indices.append(contentsOf: [base, base + 1, base + 2, base, base + 2, base + 3])
    }

    private func emit(pane p: FacadePane, into d: inout Data) {
        rect(p.face, p.origin, x0: -p.width * 0.5, x1: p.width * 0.5, height: p.height, out: -p.depth,
             info: glassInfo(kind: 0, glass: p.glass, look: p.look, seed: seed(p.origin)), uv: (0, 1, 0, 1), into: &d)
    }

    private func emit(decal e: FacadeDecal, into d: inout Data) {
        rect(e.face, e.origin, x0: 0, x1: e.width, height: e.height, out: 0.012,
             info: glassInfo(kind: UInt32(e.kind.rawValue), glass: 0, look: UInt8(Swift.min(255, e.height * 40)), seed: UInt32(e.seed)),
             uv: (0, e.width, 0, 1), into: &d)
    }
}

/// Draws the facade dressing of the chunks `WorldStream` draws in full: meshes built in the background a chunk at a
/// time, the detailed ones near the eye and the decimated ones further off, crossfading (dithered) between the two, and
/// the glass and weathering last, over everything solid.
final class FacadeStream {
    struct Mesh {
        let vb: MTLBuffer
        let ib: MTLBuffer
        let indexCount: Int
        let bytes: Int
    }

    /// Detailed pieces are drawn out to `nearFade.y`, crossfading with the decimated ones from `nearFade.x`.
    static let nearFade = float2(46, 62)
    static let budgetBytes = 256 << 20

    struct Stats {
        var meshes = 0
        var bytes = 0
        var drawCalls = 0
        var triangles = 0
        var pending = 0
    }
    private(set) var stats = Stats()

    let device: MTLDevice
    let city: CityModel
    let set: FacadeSet
    let kit: FacadeKit
    private let mesher: FacadeMesher
    private var pOpaque, pShadow, pGlass: MTLRenderPipelineState!
    /// The same where a hole has been blown in a wall (`CityDamage`): what is in it is left out.
    private var pOpaqueHoles, pShadowHoles, pGlassHoles: MTLRenderPipelineState?
    private var holeBuffer: MTLBuffer?
    private var holeBounds: [AABB] = []
    private var uniforms: MTLBuffer!
    private var signs: MTLTexture?

    /// Per chunk: [unused, far, glass]; near meshes are per cell, in `cellMeshes`.
    private var meshes: [[Mesh?]]
    private var built: [[Bool]]
    private var cellMeshes: [Mesh?]
    private var cellBuilt: [Bool]
    private var cellBounds: [AABB]
    private var lastUsed: [Int]
    private var residentBytes = 0
    private var frame = 0

    private let lock = NSLock()
    private var pending: [Int: Float] = [:]
    private var inFlight = Set<Int>()
    private var completed: [(Int, Mesh?, Int)] = []
    /// How many times each mesh's key has been made stale by a wall coming down (shared with the builders): one built
    /// before the last of those is drawn till it is built again.
    private var keyGen: [Int: Int] = [:]
    private var workers = 0
    private let queue = DispatchQueue(label: "facade-stream", qos: .userInitiated, attributes: .concurrent)

    private struct Draw {
        let mesh: Mesh
        let fade: SIMD4<Float>
        /// The holes it may have in it (`WorldStream.holeList`), or nil.
        var holes: [UInt32]? = nil
    }
    private var opaqueDraws: [Draw] = []
    private var glassDraws: [(mesh: Mesh, holes: [UInt32]?)] = []
    private var shadowDraws: [(mesh: Mesh, holes: [UInt32]?)] = []

    init?(device: MTLDevice, queue cq: MTLCommandQueue, library: MTLLibrary, city: CityModel) {
        guard let set = city.facades, !set.isEmpty else { return nil }
        guard let kit = FacadeKit(device: device, queue: cq, library: library) else { return nil }
        self.device = device
        self.city = city
        self.set = set
        self.kit = kit
        mesher = FacadeMesher(kit: kit, set: set, city: city)
        let n = city.chunksPerSide * city.chunksPerSide
        meshes = [[Mesh?]](repeating: [nil, nil, nil], count: n)
        built = [[Bool]](repeating: [false, false, false], count: n)
        lastUsed = [Int](repeating: 0, count: n)
        let cells = FacadeMesher.cells * FacadeMesher.cells
        cellMeshes = [Mesh?](repeating: nil, count: n * cells)
        cellBuilt = [Bool](repeating: false, count: n * cells)
        let empty = AABB(min: float3(repeating: .greatestFiniteMagnitude), max: float3(repeating: -.greatestFiniteMagnitude))
        var cb = [AABB](repeating: empty, count: n * cells)
        func grow(_ i: Int, _ lo: float3, _ hi: float3) {
            cb[i].min = simd_min(cb[i].min, lo)
            cb[i].max = simd_max(cb[i].max, hi)
        }
        for c in 0..<n where !set.isEmpty(chunk: c) {
            for p in set.pieces[set.pieceRanges[c]] {
                let reach = Swift.max(p.scale.x, 1) * 3.2 + 4.5
                grow(c * cells + FacadeMesher.cell(city, c, p.origin.x, p.origin.z), p.origin - float3(reach, 3, reach), p.origin + float3(reach, reach + 2, reach))
            }
            for b in set.boxes[set.boxRanges[c]] {
                grow(c * cells + FacadeMesher.cell(city, c, (b.min.x + b.max.x) * 0.5, (b.min.z + b.max.z) * 0.5), b.min, b.max)
            }
        }
        cellBounds = cb
        func make(_ vs: String, _ fs: String?, blend: Bool) -> MTLRenderPipelineState? {
            let d = MTLRenderPipelineDescriptor()
            guard let v = library.makeFunction(name: vs) else { return nil }
            d.vertexFunction = v
            if let fs {
                guard let f = library.makeFunction(name: fs) else { return nil }
                d.fragmentFunction = f
                d.colorAttachments[0].pixelFormat = .rgba16Float
                if blend {
                    let a = d.colorAttachments[0]!
                    a.isBlendingEnabled = true
                    a.sourceRGBBlendFactor = .one
                    a.sourceAlphaBlendFactor = .one
                    a.destinationRGBBlendFactor = .oneMinusSourceAlpha
                    a.destinationAlphaBlendFactor = .oneMinusSourceAlpha
                }
            }
            d.depthAttachmentPixelFormat = .depth32Float
            do { return try device.makeRenderPipelineState(descriptor: d) } catch {
                print("facade pipeline \(vs)/\(fs ?? "-") failed: \(error)")
                return nil
            }
        }
        guard let a = make("facade_vs", "facade_fs", blend: false), let b = make("facade_shadow_vs", nil, blend: false),
              let c = make("facade_vs", "facade_glass_fs", blend: true) else { return nil }
        pOpaque = a
        pShadow = b
        pGlass = c
        pOpaqueHoles = make("facade_vs", "facade_holes_fs", blend: false)
        pGlassHoles = make("facade_vs", "facade_glass_holes_fs", blend: true)
        if let v = library.makeFunction(name: "facade_shadow_holes_vs"), let f = library.makeFunction(name: "hole_shadow_fs") {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = v
            d.fragmentFunction = f
            d.depthAttachmentPixelFormat = .depth32Float
            pShadowHoles = try? device.makeRenderPipelineState(descriptor: d)
        }
        writeUniforms()
        signs = WindowKit.signs(device, cq)
    }

    /// The near cells being built again because a wall came down, which were built (and empty) before.
    private var stale = Set<Int>()

    /// Parts of buildings have come down in these boxes (`WorldStream.syncDamage`): the meshes of what is fixed to them
    /// are built again, the old ones drawn till then.
    func markStale(_ boxes: [AABB], glassOnly: Bool = false) {
        let cellsPer = FacadeMesher.cells * FacadeMesher.cells
        func hits(_ b: AABB) -> Bool { b.min.x <= b.max.x && boxes.contains { $0.min.x <= b.max.x && $0.max.x >= b.min.x && $0.min.z <= b.max.z && $0.max.z >= b.min.z } }
        lock.lock()
        for c in meshes.indices where !set.isEmpty(chunk: c) && hits(set.bounds[c]) {
            // (Far off, a broken window's bars are too fine to miss.)
            for kind in glassOnly ? [FacadeMesher.Kind.glass] : [.far, .glass] {
                keyGen[key(c, kind), default: 0] += 1
                built[c][kind.rawValue] = false
            }
            for i in (c * cellsPer)..<((c + 1) * cellsPer) where hits(cellBounds[i]) {
                keyGen[cellKey(i), default: 0] += 1
                if cellBuilt[i] { stale.insert(i) }
                cellBuilt[i] = false
            }
        }
        lock.unlock()
    }

    /// The holes blown in walls (`WorldStream.syncDamage`): their shapes for the shaders, and how far each reaches.
    func setHoles(buffer: MTLBuffer?, bounds: [AABB]) {
        holeBuffer = buffer
        holeBounds = bounds
    }

    private func holes(_ b: AABB, _ eye: float3) -> [UInt32]? {
        guard !holeBounds.isEmpty, holeBuffer != nil else { return nil }
        return WorldStream.holeList(holeBounds, overlapping: b, eye: eye)
    }

    private func writeUniforms() {
        // Paint colours (16) then each kit layer's mean brightness (16).
        var u = [SIMD4<Float>](repeating: SIMD4(1, 1, 1, 1), count: 32)
        for (i, c) in FacadePaint.colors.enumerated() where i < 16 { u[i] = SIMD4(c, 1) }
        for (i, l) in kit.meanLum.enumerated() where i < 16 { u[16 + i] = SIMD4(l, 0, 0, 0) }
        uniforms = device.makeBuffer(bytes: u, length: u.count * 16, options: .storageModeShared)
    }

    // MARK: building

    private func key(_ chunk: Int, _ kind: FacadeMesher.Kind) -> Int { chunk * 3 + kind.rawValue }
    private static let cellKeys = 1 << 30
    private func cellKey(_ index: Int) -> Int { FacadeStream.cellKeys + index }

    private func startWorkers() {
        lock.lock()
        let want = Swift.min(3, pending.count) - workers
        if want > 0 { workers += want }
        lock.unlock()
        for _ in 0..<Swift.max(0, want) { queue.async { [weak self] in self?.work() } }
    }

    private func work() {
        while true {
            lock.lock()
            guard let (k, _) = pending.min(by: { $0.value < $1.value }) else {
                workers -= 1
                lock.unlock()
                return
            }
            pending.removeValue(forKey: k)
            inFlight.insert(k)
            let gen = keyGen[k] ?? 0
            lock.unlock()
            let cells = FacadeMesher.cells * FacadeMesher.cells
            let data = k >= FacadeStream.cellKeys
                ? mesher.build(chunk: (k - FacadeStream.cellKeys) / cells, kind: .near, cell: (k - FacadeStream.cellKeys) % cells)
                : mesher.build(chunk: k / 3, kind: FacadeMesher.Kind(rawValue: k % 3)!)
            if FacadePlanner.debug && data.indices.count > 600_000 {
                print("facades: chunk \(k / 3) kind \(k % 3): \(data.indices.count / 3) triangles, \((data.vertices.count * 28 + data.indices.count * 4) >> 20) MB")
            }
            var mesh: Mesh?
            if !data.indices.isEmpty,
               let vb = device.makeBuffer(bytes: data.vertices, length: data.vertices.count * MemoryLayout<FacadeVertex>.stride, options: .storageModeShared),
               let ib = device.makeBuffer(bytes: data.indices, length: data.indices.count * 4, options: .storageModeShared) {
                mesh = Mesh(vb: vb, ib: ib, indexCount: data.indices.count, bytes: vb.length + ib.length)
            }
            lock.lock()
            inFlight.remove(k)
            completed.append((k, mesh, gen))
            lock.unlock()
        }
    }

    var isSettled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return pending.isEmpty && inFlight.isEmpty && completed.isEmpty
    }

    // MARK: per frame

    @inline(__always) private func distance(_ p: float3, _ b: AABB) -> Float {
        length(simd_max(simd_max(b.min - p, p - b.max), .zero))
    }

    private func visible(_ b: AABB, _ planes: [float4]) -> Bool {
        for p in planes {
            let v = float3(p.x >= 0 ? b.max.x : b.min.x, p.y >= 0 ? b.max.y : b.min.y, p.z >= 0 ? b.max.z : b.min.z)
            if p.x * v.x + p.y * v.y + p.z * v.z + p.w < 0 { return false }
        }
        return true
    }

    /// Works out this frame's draws: `full` are the chunks `WorldStream` is drawing in full detail.
    func prepare(eye: float3, viewProj m: float4x4, full: [Int], shadowReach: Float) {
        frame += 1
        // Windows broken, or mended for a new match.
        if let ks = city.glass?.takeChanged(), !ks.isEmpty { markStale(ks, glassOnly: true) }
        lock.lock()
        let done = completed
        completed.removeAll()
        let current = done.map { keyGen[$0.0] ?? 0 }
        lock.unlock()
        let cellsPer = FacadeMesher.cells * FacadeMesher.cells
        for (j, (k, mesh, gen)) in done.enumerated() {
            let fresh = gen == current[j]
            if k >= FacadeStream.cellKeys {
                let i = k - FacadeStream.cellKeys
                if let old = cellMeshes[i] { residentBytes -= old.bytes }
                cellMeshes[i] = mesh
                cellBuilt[i] = fresh
                if fresh { stale.remove(i) }
                lastUsed[i / cellsPer] = frame
                if let mesh { residentBytes += mesh.bytes }
                continue
            }
            let c = k / 3, kind = k % 3
            if let old = meshes[c][kind] { residentBytes -= old.bytes }
            meshes[c][kind] = mesh
            built[c][kind] = fresh
            lastUsed[c] = frame
            if let mesh { residentBytes += mesh.bytes }
        }
        let r0 = float4(m.columns.0.x, m.columns.1.x, m.columns.2.x, m.columns.3.x)
        let r1 = float4(m.columns.0.y, m.columns.1.y, m.columns.2.y, m.columns.3.y)
        let r2 = float4(m.columns.0.z, m.columns.1.z, m.columns.2.z, m.columns.3.z)
        let r3 = float4(m.columns.0.w, m.columns.1.w, m.columns.2.w, m.columns.3.w)
        let planes = [r3 + r0, r3 - r0, r3 + r1, r3 - r1, r3 - r2]

        opaqueDraws.removeAll(keepingCapacity: true)
        glassDraws.removeAll(keepingCapacity: true)
        shadowDraws.removeAll(keepingCapacity: true)
        var wants: [Int: Float] = [:]
        let nf = FacadeStream.nearFade
        for c in full where !set.isEmpty(chunk: c) {
            let b = set.bounds[c]
            let d = distance(eye, b)
            let far = length(simd_max(abs(b.min - eye), abs(b.max - eye)))
            let inView = visible(b, planes)
            if !built[c][2] { wants[key(c, .glass)] = d + 20 }
            // The far version is drawn wherever the near cells aren't (and until they're ready), so it's always wanted.
            if !built[c][1] { wants[key(c, .far)] = d + 10 }
            lastUsed[c] = frame
            // The cells near enough for the detailed pieces.
            var nearCells: [Draw] = []
            var nearReady = true
            if d < nf.y {
                for cell in 0..<cellsPer {
                    let i = c * cellsPer + cell
                    let cbox = cellBounds[i]
                    guard cbox.min.x <= cbox.max.x else { continue }
                    let dc = distance(eye, cbox)
                    guard dc < nf.y else { continue }
                    if !cellBuilt[i] {
                        wants[cellKey(i)] = dc
                        // One being built again (a wall came down) is drawn as it was till then.
                        guard cellMeshes[i] != nil || stale.contains(i) else {
                            nearReady = false
                            continue
                        }
                    }
                    guard let mesh = cellMeshes[i] else { continue }
                    let hs = holes(cbox, eye)
                    if dc < shadowReach { shadowDraws.append((mesh, hs)) }
                    if visible(cbox, planes) { nearCells.append(Draw(mesh: mesh, fade: SIMD4(nf.x, nf.y, 1, 0), holes: hs)) }
                }
            }
            guard inView else { continue }
            let chunkHoles = holes(b, eye)
            if nearReady && !nearCells.isEmpty {
                opaqueDraws += nearCells
                if far > nf.x, let mesh = meshes[c][1] { opaqueDraws.append(Draw(mesh: mesh, fade: SIMD4(nf.x, nf.y, 2, 0), holes: chunkHoles)) }
            } else if let mesh = meshes[c][1] {
                opaqueDraws.append(Draw(mesh: mesh, fade: SIMD4(0, 1, 0, 0), holes: chunkHoles))
            }
            if let mesh = meshes[c][2] { glassDraws.append((mesh, chunkHoles)) }
        }
        lock.lock()
        pending = wants.filter { !inFlight.contains($0.key) }
        stats.pending = pending.count + inFlight.count
        lock.unlock()
        startWorkers()
        evict()
        stats.bytes = residentBytes
        stats.meshes = meshes.reduce(0) { $0 + $1.reduce(0) { $0 + ($1 != nil ? 1 : 0) } } + cellMeshes.reduce(0) { $0 + ($1 != nil ? 1 : 0) }
    }

    private func evict() {
        guard residentBytes > FacadeStream.budgetBytes else { return }
        let cellsPer = FacadeMesher.cells * FacadeMesher.cells
        let order = meshes.indices.filter { lastUsed[$0] < frame }.sorted { lastUsed[$0] < lastUsed[$1] }
        for c in order {
            // The detailed cells first, then the glass, the far version last.
            for i in (c * cellsPer)..<((c + 1) * cellsPer) {
                if let m = cellMeshes[i] {
                    residentBytes -= m.bytes
                    cellMeshes[i] = nil
                    cellBuilt[i] = false
                }
            }
            if residentBytes < FacadeStream.budgetBytes * 9 / 10 { return }
            for kind in [2, 1] {
                if let m = meshes[c][kind] {
                    residentBytes -= m.bytes
                    meshes[c][kind] = nil
                    built[c][kind] = false
                }
                if residentBytes < FacadeStream.budgetBytes * 9 / 10 { return }
            }
        }
    }

    // MARK: encoding

    func encodeShadow(_ enc: MTLRenderCommandEncoder, cascade: Int, lightVP: float4x4) {
        guard cascade == 0, !shadowDraws.isEmpty else { return }
        var vp = lightVP
        enc.setRenderPipelineState(pShadow)
        enc.setVertexBytes(&vp, length: MemoryLayout<float4x4>.stride, index: 1)
        var holed = false
        for (m, hs) in shadowDraws {
            if let hs, let p = pShadowHoles, let hb = holeBuffer {
                enc.setRenderPipelineState(p)
                enc.setFragmentBuffer(hb, offset: 0, index: 12)
                hs.withUnsafeBytes { enc.setFragmentBytes($0.baseAddress!, length: $0.count, index: 13) }
                holed = true
            } else if holed {
                enc.setRenderPipelineState(pShadow)
                holed = false
            }
            enc.setVertexBuffer(m.vb, offset: 0, index: 0)
            enc.drawIndexedPrimitives(type: .triangle, indexCount: m.indexCount, indexType: .uint32, indexBuffer: m.ib, indexBufferOffset: 0)
            stats.drawCalls += 1
            stats.triangles += m.indexCount / 3
        }
    }

    /// The frames and trim. The city's material arrays (textures 0-2), its uniforms (fragment buffer 3), the frame's
    /// uniforms (buffer 1), sky (3) and shadows (4) are already bound by `WorldStream`.
    func encodeScene(_ enc: MTLRenderCommandEncoder) {
        stats.drawCalls = 0
        stats.triangles = 0
        guard !opaqueDraws.isEmpty else { return }
        enc.setRenderPipelineState(pOpaque)
        enc.setCullMode(.back)
        enc.setFragmentBuffer(uniforms, offset: 0, index: 6)
        enc.setFragmentTexture(kit.albedo, index: 8)
        enc.setFragmentTexture(kit.normal, index: 9)
        enc.setFragmentTexture(kit.arm, index: 10)
        enc.setFragmentTexture(signs, index: 11)
        var holed = false
        for d in opaqueDraws {
            if let hs = d.holes, let p = pOpaqueHoles, let hb = holeBuffer {
                enc.setRenderPipelineState(p)
                enc.setFragmentBuffer(hb, offset: 0, index: 12)
                hs.withUnsafeBytes { enc.setFragmentBytes($0.baseAddress!, length: $0.count, index: 13) }
                holed = true
            } else if holed {
                enc.setRenderPipelineState(pOpaque)
                holed = false
            }
            var fade = d.fade
            enc.setFragmentBytes(&fade, length: 16, index: 5)
            enc.setVertexBuffer(d.mesh.vb, offset: 0, index: 0)
            enc.drawIndexedPrimitives(type: .triangle, indexCount: d.mesh.indexCount, indexType: .uint32, indexBuffer: d.mesh.ib, indexBufferOffset: 0)
            stats.drawCalls += 1
            stats.triangles += d.mesh.indexCount / 3
        }
    }

    /// Glass and weathering, blended over what's drawn. Depth is tested, not written.
    func encodeGlass(_ enc: MTLRenderCommandEncoder, cityUniforms: MTLBuffer) {
        guard !glassDraws.isEmpty else { return }
        enc.setRenderPipelineState(pGlass)
        enc.setCullMode(.none)
        enc.setFragmentTexture(signs, index: 11)
        enc.setFragmentBuffer(cityUniforms, offset: 0, index: 3)
        enc.setFragmentBuffer(uniforms, offset: 0, index: 6)
        var holed = false
        for (m, hs) in glassDraws {
            if let hs, let p = pGlassHoles, let hb = holeBuffer {
                enc.setRenderPipelineState(p)
                enc.setFragmentBuffer(hb, offset: 0, index: 12)
                hs.withUnsafeBytes { enc.setFragmentBytes($0.baseAddress!, length: $0.count, index: 13) }
                holed = true
            } else if holed {
                enc.setRenderPipelineState(pGlass)
                holed = false
            }
            enc.setVertexBuffer(m.vb, offset: 0, index: 0)
            enc.drawIndexedPrimitives(type: .triangle, indexCount: m.indexCount, indexType: .uint32, indexBuffer: m.ib, indexBufferOffset: 0)
            stats.drawCalls += 1
            stats.triangles += m.indexCount / 3
        }
    }
}
