import Foundation
import simd

// The shape of a barrel that can be dented and knocked over (`Barrels.swift`), the same on every Mac and in what is
// drawn (`PresenterBarrels.swift`) as in what bullets meet (`World.shotMeshes`).
//
// A barrel model's triangles are cut finer, every edge to under `BarrelShape.meshEdge`, so a dent has points to push
// in. The cut is made edge by edge from the edge alone (its length, its midpoint), so the two triangles either side of
// an edge cut it the same way and nothing opens up between them, and the drawn mesh and the one bullets meet come out
// the same. A dent pushes the surface in round where a bullet struck, deepest in the middle and nothing at its edge,
// the way the bullet went and into the barrel; what is drawn has its light bent to match.

/// A dent in a barrel, in the barrel model's own space: where it is, which way it was pushed, how wide and how deep.
struct BarrelDent: Equatable {
    var at: float3
    var dir: float3
    var radius: Float
    var depth: Float
}

enum BarrelShape {
    typealias Tri = (float3, float3, float3)

    /// The longest edge a barrel's mesh is left with, in the model's own units.
    static let meshEdge: Float = 0.035

    /// Cuts triangles until no edge is longer than `maxEdge`. `position` reads a corner's place; `mid` makes the point
    /// halfway along an edge, whatever else a corner carries (its normal, its texture place, its baked light).
    static func refine<V>(_ input: [(V, V, V)], position: (V) -> float3, mid: (V, V) -> V, maxEdge: Float) -> [(V, V, V)] {
        var tris = input
        let limit = maxEdge * maxEdge
        for _ in 0..<10 {
            var out: [(V, V, V)] = []
            out.reserveCapacity(tris.count * 2)
            var cut = false
            for t in tris {
                let pa = position(t.0), pb = position(t.1), pc = position(t.2)
                let ab = length_squared(pb - pa) > limit, bc = length_squared(pc - pb) > limit, ca = length_squared(pa - pc) > limit
                // Turned so the edges to cut come first: one (a-b), two (a-b and b-c), or all three.
                func one(_ a: V, _ b: V, _ c: V) {
                    let m = mid(a, b)
                    out.append((a, m, c))
                    out.append((m, b, c))
                }
                func two(_ a: V, _ b: V, _ c: V) {
                    let mab = mid(a, b), mbc = mid(b, c)
                    out.append((mab, b, mbc))
                    out.append((a, mab, mbc))
                    out.append((a, mbc, c))
                }
                switch (ab, bc, ca) {
                case (false, false, false):
                    out.append(t)
                    continue
                case (true, false, false): one(t.0, t.1, t.2)
                case (false, true, false): one(t.1, t.2, t.0)
                case (false, false, true): one(t.2, t.0, t.1)
                case (true, true, false): two(t.0, t.1, t.2)
                case (false, true, true): two(t.1, t.2, t.0)
                case (true, false, true): two(t.2, t.0, t.1)
                case (true, true, true):
                    let mab = mid(t.0, t.1), mbc = mid(t.1, t.2), mca = mid(t.2, t.0)
                    out.append((t.0, mab, mca))
                    out.append((mab, t.1, mbc))
                    out.append((mca, mbc, t.2))
                    out.append((mab, mbc, mca))
                }
                cut = true
            }
            tris = out
            if !cut { break }
        }
        return tris
    }

    /// A point of the surface, pushed in by the dents round it.
    static func dented(_ p: float3, _ dents: [BarrelDent]) -> float3 {
        var q = p
        for d in dents {
            let r2 = length_squared(p - d.at) / (d.radius * d.radius)
            guard r2 < 1 else { continue }
            let f = (1 - r2) * (1 - r2)
            q += d.dir * (d.depth * f)
        }
        return q
    }

    /// The surface's normal there, bent down into the dents round it (on the side facing the shot).
    static func dentedNormal(_ p: float3, _ n: float3, _ dents: [BarrelDent]) -> float3 {
        var m = n
        for d in dents {
            let v = p - d.at
            let r = length(v) / d.radius
            guard r < 1, r > 1e-4, dot(n, d.dir) < -0.15 else { continue }
            var e = v - d.dir * dot(v, d.dir)
            let le = length(e)
            guard le > 1e-6 else { continue }
            e /= le
            m -= e * (4 * d.depth * r * (1 - r * r) / d.radius)
        }
        let l = length(m)
        return l > 1e-6 ? m / l : n
    }

    /// Points round the barrel at a few heights, as wide as it is there: what its collision is made from when it is
    /// tipped (its convex shape, cut into slabs: `slabs`).
    static func rings(_ tris: [Tri], count: Int = 6, around: Int = 12) -> [float3] {
        var points: [float3] = []
        points.reserveCapacity(tris.count * 3)
        for t in tris { points += [t.0, t.1, t.2] }
        guard let top = points.map(\.y).max(), top > 0 else { return [] }
        let widest = points.map { length(float2($0.x, $0.z)) }.max() ?? 0
        var out: [float3] = []
        for k in 0..<count {
            let y = top * Float(k) / Float(count - 1)
            let band = top / Float(count - 1) * 0.6
            let r = points.filter { abs($0.y - y) < band }.map { length(float2($0.x, $0.z)) }.max() ?? widest
            for a in 0..<around {
                let ang = Float(a) / Float(around) * 2 * .pi
                out.append(float3(cos(ang) * r, y, sin(ang) * r))
            }
        }
        return out
    }

    /// The convex shape round `points` (in the world), cut into `count` level slabs, each a prism: what is walked
    /// into of a barrel lying over or tipping.
    static func slabs(_ points: [float3], count: Int) -> [Prism] {
        guard let lo = points.map(\.y).min(), let hi = points.map(\.y).max(), hi > lo + 1e-3 else { return [] }
        var out: [Prism] = []
        for s in 0..<count {
            let y0 = lo + (hi - lo) * Float(s) / Float(count), y1 = lo + (hi - lo) * Float(s + 1) / Float(count)
            var foot: [float2] = points.filter { $0.y >= y0 && $0.y <= y1 }.map { float2($0.x, $0.z) }
            for plane in [y0, y1] {
                for i in points.indices {
                    let a = points[i]
                    for j in (i + 1)..<points.count {
                        let b = points[j]
                        guard (a.y - plane) * (b.y - plane) < 0 else { continue }
                        let t = (plane - a.y) / (b.y - a.y)
                        foot.append(float2(a.x + (b.x - a.x) * t, a.z + (b.z - a.z) * t))
                    }
                }
            }
            let hull = convexHull(foot)
            if hull.count >= 3 { out.append(Prism(points: hull, y0: y0, y1: y1)) }
        }
        return out
    }

    /// The smallest convex outline round some points, counter-clockwise.
    static func convexHull(_ input: [float2]) -> [float2] {
        let p = input.sorted { $0.x != $1.x ? $0.x < $1.x : $0.y < $1.y }
        guard p.count >= 3 else { return p }
        func cross(_ o: float2, _ a: float2, _ b: float2) -> Float { (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x) }
        var lower: [float2] = [], upper: [float2] = []
        for q in p {
            while lower.count >= 2 && cross(lower[lower.count - 2], lower[lower.count - 1], q) <= 1e-9 { lower.removeLast() }
            lower.append(q)
        }
        for q in p.reversed() {
            while upper.count >= 2 && cross(upper[upper.count - 2], upper[upper.count - 1], q) <= 1e-9 { upper.removeLast() }
            upper.append(q)
        }
        return Array(lower.dropLast() + upper.dropLast())
    }
}

/// Something placed for the match that bullets meet as its triangles, wherever it has been moved (a barrel that can
/// be knocked about and dented): the triangles in its own space, and where it is.
struct ShotMesh {
    private(set) var tris: [BarrelShape.Tri] = []
    /// The triangles in groups by where they are, each with a box round it, so a ray looks only at those it passes.
    private var groups: [(box: AABB, range: Range<Int>)] = []
    private(set) var localBox = AABB(min: .zero, max: .zero)
    private(set) var toWorld = float4x4.identity
    private var toLocal = float4x4.identity
    private(set) var box = AABB(min: .zero, max: .zero)
    var on = true
    var metal = true

    init(_ tris: [BarrelShape.Tri], at m: float4x4) {
        set(tris)
        place(m)
    }

    /// New triangles, in its own space (dented).
    mutating func set(_ input: [BarrelShape.Tri]) {
        guard !input.isEmpty else { tris = []; groups = []; return }
        var lo = float3(repeating: .greatestFiniteMagnitude), hi = -lo
        for t in input {
            lo = simd_min(lo, simd_min(t.0, simd_min(t.1, t.2)))
            hi = simd_max(hi, simd_max(t.0, simd_max(t.1, t.2)))
        }
        localBox = AABB(min: lo, max: hi)
        let n = 4
        let size = simd_max(hi - lo, float3(repeating: 1e-4))
        func cell(_ t: BarrelShape.Tri) -> Int {
            let c = (t.0 + t.1 + t.2) / 3
            let q = simd_clamp((c - lo) / size * Float(n), float3(repeating: 0), float3(repeating: Float(n) - 0.001))
            return Int(q.x) + Int(q.y) * n + Int(q.z) * n * n
        }
        let sorted = input.map { (cell($0), $0) }.sorted { $0.0 < $1.0 }
        tris = sorted.map(\.1)
        groups = []
        var start = 0
        while start < sorted.count {
            var end = start
            var glo = float3(repeating: .greatestFiniteMagnitude), ghi = -glo
            while end < sorted.count && sorted[end].0 == sorted[start].0 {
                let t = sorted[end].1
                glo = simd_min(glo, simd_min(t.0, simd_min(t.1, t.2)))
                ghi = simd_max(ghi, simd_max(t.0, simd_max(t.1, t.2)))
                end += 1
            }
            groups.append((AABB(min: glo - 1e-4, max: ghi + 1e-4), start..<end))
            start = end
        }
        place(toWorld)
    }

    /// Moved: `m` takes its own space to the world.
    mutating func place(_ m: float4x4) {
        toWorld = m
        toLocal = m.inverse
        var lo = float3(repeating: .greatestFiniteMagnitude), hi = -lo
        for k in 0..<8 {
            let c = float3(k & 1 == 0 ? localBox.min.x : localBox.max.x, k & 2 == 0 ? localBox.min.y : localBox.max.y,
                           k & 4 == 0 ? localBox.min.z : localBox.max.z)
            let w = m.transformPoint(c)
            lo = simd_min(lo, w)
            hi = simd_max(hi, w)
        }
        box = AABB(min: lo, max: hi)
    }

    /// Where a ray first meets it, and the normal there facing back along the ray.
    func cast(origin: float3, dir: float3, maxT: Float) -> (t: Float, normal: float3)? {
        guard on, !tris.isEmpty else { return nil }
        let o = toLocal.transformPoint(origin), d = toLocal.transformDir(dir)
        let inv = float3(1 / (abs(d.x) < 1e-9 ? 1e-9 : d.x), 1 / (abs(d.y) < 1e-9 ? 1e-9 : d.y), 1 / (abs(d.z) < 1e-9 ? 1e-9 : d.z))
        var best = maxT
        var normal = float3.zero
        for g in groups where g.box.raycast(origin: o, invDir: inv, maxT: best) != nil {
            for k in g.range {
                let t = tris[k]
                let e1 = t.1 - t.0, e2 = t.2 - t.0
                let pv = simd_cross(d, e2)
                let det = simd_dot(e1, pv)
                guard abs(det) > 1e-12 else { continue }
                let inverse = 1 / det
                let tv = o - t.0
                let u = simd_dot(tv, pv) * inverse
                guard u >= 0, u <= 1 else { continue }
                let qv = simd_cross(tv, e1)
                let v = simd_dot(d, qv) * inverse
                guard v >= 0, u + v <= 1 else { continue }
                let hit = simd_dot(e2, qv) * inverse
                guard hit > 1e-5, hit < best else { continue }
                best = hit
                normal = simd_cross(e1, e2)
            }
        }
        guard best < maxT else { return nil }
        var n = toWorld.transformDir(normal)
        let l = length(n)
        n = l > 1e-9 ? n / l : -dir
        if dot(n, dir) > 0 { n = -n }
        return (best, n)
    }
}
