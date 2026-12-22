import Foundation
import simd

// The shapes things break into, made once in code: lumps with flat broken faces, pieces of slab and wall with a ragged
// outline, boards snapped off at the ends, bent sheets of metal. Each fits a box from -1 to 1 and is drawn stretched to
// the piece's own size, so a dozen of each, turned and stretched, never look like the same thing twice. What a thing
// breaks into is the thing's: its material where a face was its own, and what is inside it where it broke
// (`Game.brokenInside`, `Shaders/Gfx/Debris.msl`).

struct BrokenShape {
    enum Kind: UInt8 { case box, lump, plate, board, sheet, prop }

    /// `side`: the face of the box it came from that this was part of (0 to 5: -x, +x, -y, +y, -z, +z), or 6: broken.
    struct Tri {
        var a: UInt8, b: UInt8, c: UInt8
        var side: UInt8
    }
    var points: [float3]
    var tris: [Tri]
    /// The ways it can lie: outward normals of its faces, the biggest first, and each one's share of the biggest.
    var rests: [(n: float3, share: Float)] = []

    static let variants = 12
    static let lumps = (0..<variants).map { lump(UInt64($0)) }
    /// Thin along y. `plates`: five and six sided; `plainPlates`: four sided, for the lower graphics steps.
    static let plates = (0..<variants).map { plate(UInt64($0), sides: 5 + $0 % 2) }
    static let plainPlates = (0..<variants).map { plate(UInt64($0) + 40, sides: 4) }
    /// Long along x, thin along y.
    static let boards = (0..<variants).map { board(UInt64($0)) }
    static let sheets = (0..<variants).map { sheet(UInt64($0)) }
    static let box = finish(BrokenShape(points: corners, tris: cube([0, 1, 2, 3, 4, 5])))

    private static let corners: [float3] = (0..<8).map { float3($0 & 1 == 0 ? -1 : 1, $0 & 2 == 0 ? -1 : 1, $0 & 4 == 0 ? -1 : 1) }

    /// The twelve triangles of eight corners (`k & 1` x, `& 2` y, `& 4` z), each face's side as given.
    private static func cube(_ sides: [UInt8]) -> [Tri] {
        let quads: [(UInt8, UInt8, UInt8, UInt8)] = [(0, 4, 6, 2), (1, 3, 7, 5), (0, 1, 5, 4), (2, 6, 7, 3), (0, 2, 3, 1), (4, 5, 7, 6)]
        return quads.enumerated().flatMap { f, q in [Tri(a: q.0, b: q.1, c: q.2, side: sides[f]), Tri(a: q.0, b: q.2, c: q.3, side: sides[f])] }
    }

    private static func rng(_ v: UInt64, _ salt: UInt64) -> SplitMix {
        var r = SplitMix(v &* 0x9E37_79B9_7F4A_7C15 &+ salt)
        _ = r.next()
        return r
    }

    /// Eight points anywhere but near one another, and the hull of them: twelve broken faces, no two alike.
    private static func lump(_ v: UInt64) -> BrokenShape {
        var r = rng(v, 0xB0C4)
        var pts: [float3] = []
        while pts.count < 8 {
            let z = r.range(-1, 1), a = r.range(0, 2 * .pi), k = (1 - z * z).squareRoot()
            // (Out to the box rather than a ball: broken stone is blocky.)
            var p = float3(k * cos(a), z, k * sin(a))
            p /= Swift.max(abs(p.x), abs(p.y), abs(p.z))
            p *= r.range(0.78, 1)
            if pts.allSatisfy({ length($0 - p) > 0.72 }) { pts.append(p) }
        }
        return finish(BrokenShape(points: pts, tris: hull(pts)))
    }

    /// The faces of the hull of a few points (no four in a plane).
    private static func hull(_ p: [float3]) -> [Tri] {
        var out: [Tri] = []
        for i in 0..<p.count {
            for j in (i + 1)..<p.count {
                for k in (j + 1)..<p.count {
                    let n = cross(p[j] - p[i], p[k] - p[i])
                    var over = false, under = false
                    for m in 0..<p.count where m != i && m != j && m != k {
                        if dot(n, p[m] - p[i]) > 0 { over = true } else { under = true }
                    }
                    if over != under {
                        out.append(over ? Tri(a: UInt8(i), b: UInt8(k), c: UInt8(j), side: 6) : Tri(a: UInt8(i), b: UInt8(j), c: UInt8(k), side: 6))
                    }
                }
            }
        }
        return out
    }

    /// A piece of slab: its two faces the slab's own, its outline ragged and its edges broken through on the slant.
    private static func plate(_ v: UInt64, sides n: Int) -> BrokenShape {
        var r = rng(v, 0x51AB)
        var pts: [float3] = []
        let turn = r.range(0, 2 * .pi)
        var ring: [float2] = []
        for i in 0..<n {
            let a = turn + (Float(i) + r.range(-0.3, 0.3)) / Float(n) * 2 * .pi
            let d = float2(cos(a), sin(a))
            ring.append(d / Swift.max(abs(d.x), abs(d.y)) * r.range(0.7, 1))
        }
        for y in [Float(-1), 1] {
            for q in ring { pts.append(float3(q.x * r.range(0.86, 1), y, q.y * r.range(0.86, 1))) }
        }
        var tris: [Tri] = []
        for i in 1..<(n - 1) {
            tris.append(Tri(a: 0, b: UInt8(i), c: UInt8(i + 1), side: 2))
            tris.append(Tri(a: UInt8(n), b: UInt8(n + i + 1), c: UInt8(n + i), side: 3))
        }
        for i in 0..<n {
            let j = (i + 1) % n
            tris.append(Tri(a: UInt8(i), b: UInt8(n + i), c: UInt8(n + j), side: 6))
            tris.append(Tri(a: UInt8(i), b: UInt8(n + j), c: UInt8(j), side: 6))
        }
        return finish(BrokenShape(points: pts, tris: tris))
    }

    /// A board snapped off: its ends torn away at a slant, to a point some of them.
    private static func board(_ v: UInt64) -> BrokenShape {
        var r = rng(v, 0xB0A2)
        let sharp = r.chance(0.5)
        let pts = corners.map { c -> float3 in
            float3(c.x * (sharp ? r.range(0.45, 1) : r.range(0.8, 1)), c.y * r.range(0.8, 1), c.z * (sharp ? r.range(0.55, 1) : r.range(0.85, 1)))
        }
        return finish(BrokenShape(points: pts, tris: cube([6, 6, 2, 3, 4, 5])))
    }

    /// A sheet of metal buckled across the middle, its corners pulled about.
    private static func sheet(_ v: UInt64) -> BrokenShape {
        var r = rng(v, 0x5EE7)
        var pts: [float3] = []
        let bow = r.range(0.35, 0.9) * (r.chance(0.5) ? 1 : -1), twist = r.range(-0.5, 0.5)
        for layer in [Float(-0.06), 0.06] {
            var s = rng(v, 0x77)
            for k in 0..<3 {
                for i in 0..<3 {
                    let x = Float(i) - 1, z = Float(k) - 1
                    let y = bow * (0.5 - abs(x)) + twist * x * z + s.range(-0.2, 0.2)
                    pts.append(float3(x * s.range(0.75, 1), simd_clamp(y, -0.9, 0.9) + layer, z * s.range(0.75, 1)))
                }
            }
        }
        var tris: [Tri] = []
        for k in 0..<2 {
            for i in 0..<2 {
                let a = UInt8(k * 3 + i), b = a + 1, c = a + 4, d = a + 3
                tris += [Tri(a: a, b: b, c: c, side: 2), Tri(a: a, b: c, c: d, side: 2),
                         Tri(a: a + 9, b: c + 9, c: b + 9, side: 3), Tri(a: a + 9, b: d + 9, c: c + 9, side: 3)]
            }
        }
        var out = finish(BrokenShape(points: pts, tris: tris))
        out.rests = [(float3(0, 1, 0), 1), (float3(0, -1, 0), 1)]
        return out
    }

    /// Its faces turned out, and the ways it lies.
    private static func finish(_ s: BrokenShape) -> BrokenShape {
        var s = s
        let mid = s.points.reduce(float3.zero, +) / Float(s.points.count)
        var faces: [(n: float3, area: Float)] = []
        for i in s.tris.indices {
            let t = s.tris[i]
            let a = s.points[Int(t.a)], b = s.points[Int(t.b)], c = s.points[Int(t.c)]
            var n = cross(b - a, c - a)
            if s.points.count != 18 && dot(n, (a + b + c) / 3 - mid) < 0 {
                s.tris[i] = Tri(a: t.a, b: t.c, c: t.b, side: t.side)
                n = -n
            }
            let l = length(n)
            guard l > 1e-5 else { continue }
            if let k = faces.firstIndex(where: { dot($0.n, n / l) > 0.985 }) { faces[k].area += l } else { faces.append((n / l, l)) }
        }
        faces.sort { $0.area > $1.area }
        s.rests = faces.map { ($0.n, $0.area / faces[0].area) }
        return s
    }

    static func shape(_ k: Kind, _ v: UInt8, rich: Bool = true) -> BrokenShape {
        let i = Int(v) % variants
        switch k {
        case .box, .prop: return box
        case .lump: return lumps[i]
        case .plate: return rich ? plates[i] : plainPlates[i]
        case .board: return boards[i]
        case .sheet: return sheets[i]
        }
    }
}

// MARK: into a mesh that stays (the heap, what lies under a hole)

extension BrokenShape {
    /// Adds a shape to `mesh`, `half` its size and `m` where: `face` on what was the thing's own, `core` where it broke.
    static func add(_ kind: Kind, _ variant: Int, to mesh: inout HoleMesh, _ m: float4x4, _ half: float3, face: UInt32, core: UInt32, ao: Float = 0.72, rich: Bool = true) {
        let s = shape(kind, UInt8(variant % variants), rich: rich)
        let offset = float2(Float(variant % 17) * 0.37, Float(variant % 11) * 0.53)
        for t in s.tris {
            let l = (s.points[Int(t.a)] * half, s.points[Int(t.b)] * half, s.points[Int(t.c)] * half)
            var ln = cross(l.1 - l.0, l.2 - l.0)
            guard length_squared(ln) > 1e-14 else { continue }
            ln = normalize(ln)
            let w = m * float4(ln, 0)
            let n = normalize(float3(w.x, w.y, w.z))
            let broken = t.side == 6
            let info = broken ? core : face
            func v(_ q: float3) -> CityVertex {
                let p = m.transformPoint(q)
                let uv = lay(q, ln) + offset
                return CityVertex(px: p.x, py: p.y, pz: p.z, nx: n.x, ny: n.y, nz: n.z, u: uv.x, v: uv.y, ao: ao, info: info,
                                  fw: broken ? WallMarks.broken : WallMarks.building(info) ? WallMarks.loose : 0, fh: 0)
            }
            mesh.add(v(l.0), v(l.1), v(l.2))
        }
    }

    /// Where on a piece's surface a point is, metres, in the piece's own frame: along it and up (or across) it.
    @inline(__always) static func lay(_ q: float3, _ n: float3) -> float2 {
        let a = abs(n)
        return a.y >= a.x && a.y >= a.z ? float2(q.x, q.z) : a.x >= a.z ? float2(q.z, q.y) : float2(q.x, q.y)
    }

    /// A length of reinforcing bar, bent once, from `a` out along `d`.
    static func bar(to mesh: inout HoleMesh, from a: float3, along d: float3, length l: Float, bend: float3, radius r: Float = 0.011) {
        let info = UInt32(CityMat.iron.rawValue)
        let mid = a + d * (l * 0.55)
        let end = mid + normalize(d + bend) * (l * 0.45)
        for (p, q) in [(a, mid), (mid, end)] {
            let t = normalize(q - p)
            let u = normalize(abs(t.y) < 0.9 ? cross(t, float3(0, 1, 0)) : cross(t, float3(1, 0, 0))), w = cross(t, u)
            let ring = (0..<3).map { k -> float3 in let g = Float(k) / 3 * 2 * .pi; return (u * cos(g) + w * sin(g)) }
            for k in 0..<3 {
                let n0 = ring[k], n1 = ring[(k + 1) % 3]
                func v(_ c: float3, _ n: float3, _ along: Float) -> CityVertex {
                    let x = c + n * r
                    return CityVertex(px: x.x, py: x.y, pz: x.z, nx: n.x, ny: n.y, nz: n.z, u: Float(k) * 0.02, v: along, ao: 0.8, info: info, fw: WallMarks.broken, fh: 0)
                }
                let v0 = v(p, n0, 0), v1 = v(p, n1, 0), v2 = v(q, n1, l), v3 = v(q, n0, l)
                mesh.add(v0, v1, v2)
                mesh.add(v0, v2, v3)
            }
        }
    }
}

// MARK: a thing's own box, broken

/// A box broken unevenly: the bits of it, each with which of the box's six faces it has a part of. Big ones break again as
/// often as they come up, so there are a few big pieces, more middling ones and plenty of small.
enum BrokenBox {
    struct Bit {
        var lo: float3, hi: float3
        var outer: UInt8
    }

    static func split(_ lo: float3, _ hi: float3, into count: Int, rng: inout SplitMix) -> [Bit] {
        var bits = [Bit(lo: lo, hi: hi, outer: 63)]
        while bits.count < count {
            var best = 0, most: Float = -1
            for i in bits.indices {
                let s = bits[i].hi - bits[i].lo
                let v = Swift.max(s.x, s.y, s.z) * rng.range(0.35, 1)
                if v > most { most = v; best = i }
            }
            let b = bits[best], s = b.hi - b.lo
            let axis = s.x >= s.y && s.x >= s.z ? 0 : s.y >= s.z ? 1 : 2
            guard s[axis] > 0.08 else { break }
            let at = b.lo[axis] + s[axis] * rng.range(0.27, 0.73)
            var p = b, q = b
            p.hi[axis] = at
            q.lo[axis] = at
            p.outer &= ~UInt8(1 << (axis * 2 + 1))
            q.outer &= ~UInt8(1 << (axis * 2))
            bits[best] = p
            bits.append(q)
        }
        return bits
    }
}

// MARK: a model, broken

/// A prop's model broken into pieces of itself: each triangle goes with the nearest of a few points in it, picked from its
/// name alone, so the game (which knows only its shape) and the renderer (`PropField`) cut it the same way.
enum PropFracture {
    struct Part {
        /// Its middle and half its size in the model's own frame.
        var mid: float3
        var half: float3
    }

    static func seeds(_ name: String, _ b: AABB, _ count: Int) -> [float3] {
        var h: UInt64 = 0xCBF2_9CE4_8422_2325
        for u in name.utf8 { h = (h ^ UInt64(u)) &* 0x100_0000_01B3 }
        var r = SplitMix(h &+ UInt64(count))
        return (0..<Swift.max(1, count)).map { _ in b.min + (b.max - b.min) * float3(r.float(), r.float(), r.float()) }
    }

    @inline(__always) static func nearest(_ p: float3, _ seeds: [float3]) -> Int {
        var best = 0, d = Float.greatestFiniteMagnitude
        for i in seeds.indices {
            let e = length_squared(p - seeds[i])
            if e < d { d = e; best = i }
        }
        return best
    }

    private static var kept: [String: [Part]] = [:]
    private static let lock = NSLock()

    /// The parts of `name` in `count` (some may be empty: half zero).
    static func parts(_ name: String, _ count: Int) -> [Part] {
        let key = "\(name)#\(count)"
        lock.lock()
        let had = kept[key]
        lock.unlock()
        if let had { return had }
        let tris = ShapeReader.model(name)
        guard !tris.isEmpty else { return [] }
        var b = AABB(min: float3(repeating: .greatestFiniteMagnitude), max: float3(repeating: -.greatestFiniteMagnitude))
        for t in tris {
            b.min = simd_min(b.min, simd_min(t.0, simd_min(t.1, t.2)))
            b.max = simd_max(b.max, simd_max(t.0, simd_max(t.1, t.2)))
        }
        let at = seeds(name, b, count)
        var lo = [float3](repeating: float3(repeating: .greatestFiniteMagnitude), count: at.count), hi = lo.map { -$0 }
        for t in tris {
            let k = nearest((t.0 + t.1 + t.2) / 3, at)
            lo[k] = simd_min(lo[k], simd_min(t.0, simd_min(t.1, t.2)))
            hi[k] = simd_max(hi[k], simd_max(t.0, simd_max(t.1, t.2)))
        }
        let out = at.indices.map { lo[$0].x <= hi[$0].x ? Part(mid: (lo[$0] + hi[$0]) * 0.5, half: (hi[$0] - lo[$0]) * 0.5) : Part(mid: .zero, half: .zero) }
        lock.lock()
        kept[key] = out
        lock.unlock()
        return out
    }

    /// Works out how a prop breaks before it has to.
    static func warm(_ name: String) {
        guard let m = StructureRecorder.propPieceMat(name), !CarIndex.isCar(name), CityModel.scanned[name] == nil, let whole = parts(name, 1).first else { return }
        _ = parts(name, manner(name, m, size: length(whole.half) * 2).pieces)
    }

    /// How a kind of prop goes: into how many pieces, and how far it is squashed (a bin, a bag, a cone stay one thing,
    /// crushed; a pot, a table, a crate go to pieces).
    static func manner(_ name: String, _ m: CityMat, size: Float) -> (pieces: Int, squash: Float) {
        let n = name.lowercased()
        if n.contains("tyre") || n.contains("tire") || n.contains("cone") { return (1, 1) }
        switch PieceSound(m) {
        case .wood:
            if m == .linen || n.contains("cardboard") { return (1, 0.4) }
            return (size > 1.4 ? 12 : 8, 1)
        case .metal: return size > 1.3 ? (4, 0.7) : (1, 0.5)
        case .stone, .glass: return (size > 1.2 ? 12 : 9, 1)
        }
    }
}

/// A piece of a prop lying loose, for the renderer: part `part` of `parts` of prop `prop`'s model, and where it is.
struct LooseProp {
    var prop: Int32
    var part: UInt8
    var parts: UInt8
    var matrix: float4x4
}
