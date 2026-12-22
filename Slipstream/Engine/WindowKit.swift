import Foundation
import Metal
import MetalKit
import simd

/// The city's window units and shop fronts as `Tools/build_window_models.py` makes them (`Assets/models/window_kit`):
/// joinery seen from the street and from the room, each made for one opening of `FacadeStyle.styles`, in groups the
/// city asks for or not (`WindowOption`). `FacadeMesher` puts them in the facades' meshes; `Shaders/Gfx/Windows.msl`
/// draws them. They are looks only: walked, seen and shot through, frames, glass and all, as every window is.
final class WindowKit {
    struct Vertex {
        var p: float3
        var n: float3
        var uv: float2
        var ao: Float
        /// The material, with 1 << 8 for thin bars and 2 << 8 for what is in the room.
        var info: UInt32
    }
    struct Group {
        var id: Int
        var vertices: [Vertex]
        var indices: [UInt32]
        var bounds: AABB
    }
    struct Pane {
        var group: Int
        var leaf: UInt32
        var p: [float3]
        /// Where in the opening each corner is, metres (as shut, for one that is let open).
        var at: [float2]
        var n: float3
    }
    struct Unit {
        var size: float2
        var lods: [[Group]]
        var glass: [Pane]
    }

    let units: [Unit]
    static let shared: WindowKit? = WindowKit()
    static var folder: URL { AssetPath.root.appendingPathComponent("models/window_kit") }

    private init?() {
        guard let data = try? Data(contentsOf: WindowKit.folder.appendingPathComponent("window_kit.json")),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let bin = try? Data(contentsOf: WindowKit.folder.appendingPathComponent("window_kit.bin")),
              let list = json["units"] as? [[String: Any]] else {
            print("window kit missing: run Tools/build_window_models.py")
            return nil
        }
        func f(_ a: Any?) -> [Float] { (a as? [NSNumber])?.map(\.floatValue) ?? [] }
        var byName: [String: Unit] = [:]
        bin.withUnsafeBytes { raw in
            for u in list {
                guard let name = u["name"] as? String, let w = u["w"] as? NSNumber, let h = u["h"] as? NSNumber else { continue }
                // (Placed by the middle of the opening's foot, as every window piece is.)
                let mid = float3(w.floatValue * 0.5, 0, 0)
                let lods = (u["lods"] as? [[[String: Any]]] ?? []).map { groups in
                    groups.map { g -> Group in
                        let v = g["v"] as! Int, n = g["n"] as! Int, i = g["i"] as! Int, m = g["m"] as! Int
                        var lo = float3(repeating: .greatestFiniteMagnitude), hi = -lo
                        let vs = (0..<n).map { k -> Vertex in
                            func at(_ c: Int) -> Float { raw.loadUnaligned(fromByteOffset: v + k * 40 + c * 4, as: Float.self) }
                            let p = float3(at(0), at(1), at(2)) - mid
                            lo = simd_min(lo, p)
                            hi = simd_max(hi, p)
                            return Vertex(p: p, n: float3(at(3), at(4), at(5)), uv: float2(at(6), at(7)), ao: at(8),
                                          info: raw.loadUnaligned(fromByteOffset: v + k * 40 + 36, as: UInt32.self))
                        }
                        let idx = (0..<m).map { raw.loadUnaligned(fromByteOffset: i + $0 * 4, as: UInt32.self) }
                        return Group(id: g["g"] as! Int, vertices: vs, indices: idx, bounds: AABB(min: lo, max: hi))
                    }
                }
                let glass = (u["glass"] as? [[String: Any]] ?? []).map { g -> Pane in
                    let p = f(g["p"]), t = f(g["uv"]), n = f(g["n"])
                    return Pane(group: g["g"] as! Int, leaf: UInt32(g["leaf"] as! Int), p: (0..<4).map { float3(p[$0 * 3], p[$0 * 3 + 1], p[$0 * 3 + 2]) - mid },
                                at: (0..<4).map { float2(t[$0 * 2], t[$0 * 2 + 1]) }, n: float3(n[0], n[1], n[2]))
                }
                byName[name] = Unit(size: float2(w.floatValue, h.floatValue), lods: lods, glass: glass)
            }
        }
        // In the order of the modules, which is the order of the shader's table (`Shaders/Gfx/WindowTable.msl`).
        var units: [Unit] = []
        for (k, m) in FacadeModule.windowUnits.enumerated() {
            guard let u = byName[m.node], k < list.count, list[k]["name"] as? String == m.node else {
                print("window kit: no unit \(m.node), or not in its place")
                return nil
            }
            units.append(u)
        }
        self.units = units
    }

    static func unit(_ m: FacadeModule) -> Unit? {
        guard let k = m.windowUnit else { return nil }
        return shared?.units[k]
    }

    @inline(__always) static func has(_ options: UInt16, _ group: Int) -> Bool { group == 0 || options & (1 << UInt16(group)) != 0 }

    /// Where a window's dice are thrown (what hangs in it, whether it is lit): where they were when a glassy building's
    /// panes were placed inside their frames.
    static func dicePoint(_ p: FacadePiece) -> float3 {
        switch p.module {
        case .ribbon, .curtain, .condo: return p.origin + float3(0, 0.05, 0)
        case .shopTimber, .shopTimber3, .shopSlim: return p.origin + float3(0, 0.07, 0)
        default: return p.origin
        }
    }

    /// Round what is drawn of a unit, in its own frame.
    static func bounds(_ p: FacadePiece) -> AABB? {
        guard let u = unit(p.module) else { return nil }
        var out: AABB?
        for g in u.lods[0] where has(p.options, g.id) {
            out = out.map { AABB(min: simd_min($0.min, g.bounds.min), max: simd_max($0.max, g.bounds.max)) } ?? g.bounds
        }
        return out
    }

    /// The signs' lettering (`Tools/build_window_signs.py`).
    static func signs(_ device: MTLDevice, _ queue: MTLCommandQueue) -> MTLTexture? {
        let opts: [MTKTextureLoader.Option: Any] = [
            .SRGB: false, .generateMipmaps: true, .allocateMipmaps: true, .origin: MTKTextureLoader.Origin.topLeft,
            .textureUsage: MTLTextureUsage.shaderRead.rawValue, .textureStorageMode: MTLStorageMode.private.rawValue,
        ]
        if let t = try? MTKTextureLoader(device: device).newTexture(URL: folder.appendingPathComponent("signs.png"), options: opts) { return t }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
        let t = device.makeTexture(descriptor: d)
        t?.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: [UInt8](repeating: 0, count: 4), bytesPerRow: 4)
        return t
    }

    // MARK: meshes

    /// Marks a vertex as a window unit's (`Shaders/Gfx/Windows.msl`), and its thin bars and what is in the room.
    private static let mark: UInt32 = 1 << 17
    private static let signMaterial: UInt32 = 12

    static func emit(_ p: FacadePiece, lod: Int, seed: UInt32, broken: Bool = false, into d: inout FacadeMesher.Data) {
        guard let u = unit(p.module) else { return }
        let right = p.face.right, out = p.face.out
        for g in u.lods[lod] where has(p.options, g.id) {
            let base = UInt32(d.vertices.count)
            for v in g.vertices {
                let w = p.world(v.p)
                let n = right * v.n.x + float3(0, v.n.y, 0) + out * v.n.z
                let mat = v.info & 0xFF
                let info = mat | UInt32(p.paint) << 8 | mark | (v.info >> 8 & 3) << 18 | (mat == signMaterial ? UInt32(p.sign) : seed & 0xFF) << 24
                d.vertices.append(FacadeVertex(px: w.x, py: w.y, pz: w.z, nrm: FacadeMesher.pack(n, ao: v.ao), u: v.uv.x, v: v.uv.y, info: info))
            }
            if broken {
                for t in stride(from: 0, to: g.indices.count - 2, by: 3) {
                    let i = g.indices[t], j = g.indices[t + 1], k = g.indices[t + 2]
                    if goesWithGlass((g.vertices[Int(i)].p + g.vertices[Int(j)].p + g.vertices[Int(k)].p) / 3, p, u.size) { continue }
                    d.indices.append(contentsOf: [i + base, j + base, k + base])
                }
                continue
            }
            d.indices.append(contentsOf: g.indices.map { $0 + base })
        }
    }

    /// Whether what is round a point of a unit goes when its glass does: the bars and sashes across the opening, so that
    /// nothing is drawn in the way of whoever climbs through. A shop front's middle post and the rail over it stay, as they
    /// are still in the way (`FacadePlanner.storefront`).
    private static func goesWithGlass(_ q: float3, _ p: FacadePiece, _ size: float2) -> Bool {
        guard q.z < 0.03, abs(q.x) < size.x * 0.5 - 0.1, q.y > 0.1, q.y < size.y - 0.1 else { return false }
        switch p.module {
        case .shopTimber, .shopTimber3, .shopSlim:
            if abs(q.y - (size.y - 0.62)) < 0.07 || (size.x > 2.2 && abs(q.x) < 0.07) { return false }
        default: break
        }
        return true
    }

    /// What is left of a broken window's glass: teeth of it round the frame.
    static func emitShards(_ p: FacadePiece, seed: UInt32, into d: inout FacadeMesher.Data) {
        guard let k = p.module.windowUnit, let u = shared?.units[k], let g = u.glass.first(where: { has(p.options, $0.group) }) else { return }
        let right = p.face.right, out = p.face.out
        var lo = float2(repeating: .greatestFiniteMagnitude), hi = -lo
        // (The whole opening's, a sash pushed up or not.)
        for q in u.glass { for a in q.at { lo = simd_min(lo, a); hi = simd_max(hi, a) } }
        lo += 0.035
        hi -= 0.035
        let z = (g.p[0].z + g.p[2].z) * 0.5
        let tail = UInt32(p.glass & 7) << 8 | UInt32(p.paint & 15) << 11 | UInt32(p.look) << 16 | (seed & 0xFF) << 24
        let nrm = FacadeMesher.pack(out, ao: 0) | (g.leaf | UInt32(p.storey) << 3) << 24
        var r = SplitMix(UInt64(seed) &* 0x9E37_79B9 &+ UInt64(bitPattern: Int64(p.origin.x * 64 + p.origin.y * 4096 + p.origin.z * 7)))
        func put(_ a: float2) {
            let w = p.origin + right * ((a.x - u.size.x * 0.5) * p.scale.x) + float3(0, a.y * p.scale.y, 0) + out * (z * p.scale.z)
            d.vertices.append(FacadeVertex(px: w.x, py: w.y, pz: w.z, nrm: nrm, u: a.x / u.size.x, v: a.y / u.size.y, info: 0xC0 | UInt32(k) | tail))
        }
        // Along each side of the frame, from corner to corner, the way in from it.
        let corners = [lo, float2(hi.x, lo.y), hi, float2(lo.x, hi.y)]
        for s in 0..<4 {
            let a = corners[s], e = corners[(s + 1) % 4] - a, l = length(e)
            guard l > 0.1 else { continue }
            let along = e / l, inward = float2(-along.y, along.x)
            var at: Float = 0
            while at < l - 0.02 {
                let w = Swift.min(r.range(0.05, 0.22), l - at)
                if r.chance(0.72) {
                    // (Longest in the corners, where the frame holds it on two sides.)
                    let corner = Swift.max(0, 1 - Swift.min(at, l - at) / 0.25)
                    let h = r.range(0.025, 0.09) + corner * r.range(0, 0.1) + (r.chance(0.1) ? 0.07 : 0)
                    let base = UInt32(d.vertices.count)
                    put(a + along * at)
                    put(a + along * (at + w))
                    put(a + along * (at + w * r.range(0.1, 0.9)) + inward * h)
                    d.indices.append(contentsOf: [base, base + 1, base + 2])
                }
                at += w
            }
        }
    }

    /// How far in what hangs behind the glass is.
    private static let clothDepth: Float = 0.205

    /// The glass, and what hangs behind it: drawn first for an eye outside and again last for one in the room (each leaves
    /// itself out for the other), as the pass has no depth of its own to sort them by.
    static func emitGlass(_ p: FacadePiece, seed: UInt32, into d: inout FacadeMesher.Data) {
        guard let k = p.module.windowUnit, let u = shared?.units[k] else { return }
        let right = p.face.right, out = p.face.out
        let tail = UInt32(p.glass & 7) << 8 | UInt32(p.paint & 15) << 11 | UInt32(p.look) << 16 | (seed & 0xFF) << 24
        func quad(_ corners: [float3], _ at: [float2], _ n: float3, _ low: UInt32, _ info: UInt32) {
            let base = UInt32(d.vertices.count)
            let nw = right * n.x + float3(0, n.y, 0) + out * n.z
            for c in 0..<4 {
                let w = p.world(corners[c])
                d.vertices.append(FacadeVertex(px: w.x, py: w.y, pz: w.z, nrm: FacadeMesher.pack(nw, ao: 0) | low << 24, u: at[c].x / u.size.x, v: at[c].y / u.size.y, info: info))
            }
            d.indices.append(contentsOf: [base, base + 1, base + 2, base, base + 2, base + 3])
        }
        func cloth(_ side: UInt32) {
            guard p.look & (FacadeGlassLook.blinds | FacadeGlassLook.curtains | FacadeGlassLook.nets) != 0 else { return }
            let m: Float = 0.03
            let c = [float2(m, m), float2(u.size.x - m, m), float2(u.size.x - m, u.size.y - m), float2(m, u.size.y - m)]
            quad(c.map { float3($0.x - u.size.x * 0.5, $0.y, -clothDepth) }, c, float3(0, 0, 1), 0, side | UInt32(k) | tail)
        }
        cloth(0x40)
        for g in u.glass where has(p.options, g.group) { quad(g.p, g.at, g.n, g.leaf | UInt32(k >= Int(FacadeModule.shopTimber.windowUnit!) ? p.sign : p.storey) << 3, 0x80 | UInt32(k) | tail) }
        cloth(0x60)
    }
}
