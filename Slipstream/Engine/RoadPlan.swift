import Foundation
import Metal
import MetalKit
import simd

/// What was painted on the ground, kept as it was asked for (`CityModel.paint`, `paintLine`) rather than as the metre
/// squares it filled: the streets, their pavements, car parks, drives and paths are drawn from these, with true edges.
struct GroundStroke {
    var points: [float2]        // a line's points, or a rectangle's two corners
    var width: Float            // 0 for a rectangle
    var type: GroundType
    /// A side street or a drive: painted only where nothing more important was.
    var yielding: Bool
}

/// The city's streets as the ground's shader draws them (`Shaders/Gfx/Roads.msl`): every street cut at its junctions
/// into links, each knowing its lanes, its pavements and what stops at its ends, and for every 8 m square of the map
/// the links that reach it. Looks only: made from the finished map, which it never changes. Nothing here moves the
/// ground: kerbs are drawn standing up by the shader.
///
/// A link (`Link`) runs from `a` along `dir`; `v` is across it, positive on the right of the way it runs. Traffic keeps
/// right.
final class RoadPlan {
    enum Kind: Int { case town = 0, side, freeway, rural, oneWay, lot, path, bank, pit }

    struct Link {
        var a: float2, dir: float2
        var length: Float, half: Float
        var walkL: Float = 0, walkR: Float = 0
        var ends = (End(), End())
        var ext: (Float, Float) = (0, 0)
        var phase: Float = 0
        var top: Float = -10000             // a deck's height; the ground's links have none
        var kerb = false
        var kind = Kind.town
        var offsets = SIMD4<Float>(repeating: 0)
        var styles: (Int, Int, Int, Int) = (0, 0, 0, 0)
        var centre = 0
        var seed: Float = 0
        var rank = 0
    }

    /// How a link ends: `type` 0 just runs on, 1 at lights (a crossing and a stop line), 2 at a stop line. `setback` is
    /// how far from the link's end the other street's kerb is. The turns there are from it: left 1, ahead 2, right 4.
    struct End {
        var type = 0
        var setback: Float = -1
        var turns = 0
        var zebra = false
        var crossing: Float = 0
    }

    // The lines of a carriageway (`Link.styles`), at `Link.offsets` either side of its middle.
    static let none = 0, dash = 1, solid = 2, bike = 3, parking = 4, edge = 5
    // Down its middle (`Link.centre`).
    static let doubleYellow = 1, dashedYellow = 2, median = 3, dashedWhite = 4, turnLane = 5

    private static let cell: Float = 8
    private(set) var links: [Link] = []
    let buffer: MTLBuffer?

    // MARK: making it

    private struct Street {
        var points: [float2]
        var width: Float
        var walk: Float
        var kind: Kind
        var rank: Int
        var walkSides: (Float, Float)?
    }

    private struct Piece {
        var a: float2, dir: float2, length: Float
        var street: Int
        var phase: Float
        var first: Bool, last: Bool
        var bendIn: Bool, bendOut: Bool
    }

    init(device: MTLDevice, city: CityModel) {
        let t0 = Date()
        let half = city.half
        var streets: [Street] = []
        var lots: [Link] = []
        let S = city.strokes

        // The streets: a carriageway, with the pavement (or the dirt shoulder) that was painted under it.
        func same(_ p: [float2], _ q: [float2]) -> Bool { p.count == q.count && zip(p, q).allSatisfy { $0 == $1 } }
        var under: [Int: [GroundStroke]] = [:]
        func key(_ s: GroundStroke) -> Int { var h = Hasher(); h.combine(s.points[0].x); h.combine(s.points[0].y); h.combine(s.points[s.points.count - 1].x); h.combine(s.points[s.points.count - 1].y); return h.finalize() }
        for s in S where s.width > 0 && (s.type == .sidewalk || s.type == .dirt) { under[key(s), default: []].append(s) }
        for s in S where s.width > 0 && s.type == .asphalt {
            var walk: Float = 0, shoulder = false
            for u in under[key(s)] ?? [] where same(u.points, s.points) && u.width > s.width {
                if u.type == .sidewalk { walk = (u.width - s.width) * 0.5 } else { shoulder = true }
            }
            let kind: Kind, rank: Int
            if walk > 0 { (kind, rank) = (.town, s.width >= 22 ? 4 : s.width > 10 ? 3 : 2) }
            else if s.yielding { (kind, rank) = (.side, 1) }
            else if !shoulder && s.width >= 30 { (kind, rank) = (.freeway, 5) }
            else { (kind, rank) = (.rural, 3) }
            streets.append(Street(points: s.points, width: s.width, walk: walk, kind: kind, rank: rank))
        }
        RoadPlan.interstate(S, &streets, &lots, city)

        // Side streets were laid to the edges of their district, some metres short of the avenue there: run on to it.
        var joins: [(street: Int, end: Int, from: float2, to: float2)] = []
        for i in streets.indices where streets[i].kind == .side {
            for end in 0..<2 {
                let n = streets[i].points.count
                let p = end == 0 ? streets[i].points[0] : streets[i].points[n - 1]
                let q = end == 0 ? streets[i].points[1] : streets[i].points[n - 2]
                let out = simd_normalize(p - q)
                var best: Float = 34
                for (j, o) in streets.enumerated() where j != i && o.rank > 1 {
                    for k in 0..<(o.points.count - 1) {
                        guard let (s, t, len) = RoadPlan.meet(p, out, o.points[k], o.points[k + 1]) else { continue }
                        if s > 0, s < best, s - o.width * 0.5 - o.walk < 17, t > -2, t < len + 2 { best = s }
                    }
                }
                guard best < 34 else { continue }
                // Not through a house or a pond.
                var clear = true
                var d: Float = 1
                while d < best {
                    let g = city.groundType(p.x + out.x * d, p.y + out.y * d)
                    if ![.grass, .dryGrass, .forest, .dirt, .sidewalk, .asphalt, .parking].contains(g) { clear = false }
                    d += 1
                }
                if clear { joins.append((i, end, p, p + out * best)) }
            }
        }
        // Drives and front paths, too, stop short of the street here and there.
        var small: [(a: float2, b: float2, half: Float, drive: Bool)] = []
        for s in S where s.width == 0 && (s.type == .parking || s.type == .sidewalk) {
            let a = s.points[0], b = s.points[1]
            let w = b.x - a.x, d = b.y - a.y, c = (a + b) * 0.5
            guard Swift.min(w, d) > 0.8, Swift.min(w, d) <= 4.2 else { continue }
            let g = city.groundType(c.x, c.y)
            guard g == .parking || g == .asphalt || g == .sidewalk else { continue }
            var p = w > d ? float2(a.x, c.y) : float2(c.x, a.y), q = w > d ? float2(b.x, c.y) : float2(c.x, b.y)
            let dir = simd_normalize(q - p)
            for t in stride(from: Float(0.5), through: 3.5, by: 0.5) {
                if city.groundType(p.x - dir.x * t, p.y - dir.y * t) == .asphalt { p -= dir * (t + 0.3); break }
                if city.groundType(q.x + dir.x * t, q.y + dir.y * t) == .asphalt { q += dir * (t + 0.3); break }
            }
            small.append((p, q, Swift.min(w, d) * 0.5, s.type == .parking))
        }
        // Unless something stands in the way.
        do {
            let n = Int(half * 2 / 16) + 1
            var near = [[Int32]](repeating: [], count: n * n)
            var blocked = [Bool](repeating: false, count: joins.count)
            func box(_ j: Int) -> (float2, float2) {
                let h = streets[joins[j].street].width * 0.5
                let a = joins[j].from, b = joins[j].to
                let side = abs(b.x - a.x) > abs(b.y - a.y) ? float2(0, h) : float2(h, 0)
                return (simd_min(a, b) - side, simd_max(a, b) + side)
            }
            for j in joins.indices {
                let (lo, hi) = box(j)
                for z in Swift.max(0, Int((lo.y + half) / 16))...Swift.max(0, Swift.min(n - 1, Int((hi.y + half) / 16))) {
                    for x in Swift.max(0, Int((lo.x + half) / 16))...Swift.max(0, Swift.min(n - 1, Int((hi.x + half) / 16))) { near[z * n + x].append(Int32(j)) }
                }
            }
            func check(_ x: Float, _ z: Float, _ r: Float) {
                let i = Int((x + half) / 16), k = Int((z + half) / 16)
                guard i >= 0, k >= 0, i < n, k < n else { return }
                for j in near[k * n + i] {
                    let (lo, hi) = box(Int(j))
                    // Off the avenue's own pavement: its lamps and signs may stand at the corner.
                    if x > lo.x + 1 - r, x < hi.x - 1 + r, z > lo.y + 1 - r, z < hi.y - 1 + r, city.groundType(x, z) != .sidewalk, city.groundType(x, z) != .asphalt {
                        blocked[Int(j)] = true
                    }
                }
            }
            for t in city.trees { check(t.position.x, t.position.z, 0) }
            for p in city.props { check(p.position.x, p.position.z, 0) }
            for b in city.boxes where b.flags & CityBox.solid != 0 {
                let c = b.center
                let i = Int((c.x + half) / 16), k = Int((c.z + half) / 16)
                guard i >= 0, k >= 0, i < n, k < n, !near[k * n + i].isEmpty else { continue }
                let g = city.heightAt(c.x, c.z)
                if b.min.y < g + 1, b.max.y > g + 0.2 { check(c.x, c.z, Swift.min(b.max.x - b.min.x, b.max.z - b.min.z) * 0.5) }
            }
            for (j, e) in joins.enumerated() where !blocked[j] {
                if e.end == 0 { streets[e.street].points[0] = e.to } else { streets[e.street].points[streets[e.street].points.count - 1] = e.to }
                let (lo, hi) = box(j)
                city.roadGaps.append((lo.x, hi.x, lo.y, hi.y))
            }
            for s in small {
                let lo = simd_min(s.a, s.b), hi = simd_max(s.a, s.b), h = s.half * 0.9
                let alongX = hi.x - lo.x > hi.y - lo.y
                city.roadGaps.append((lo.x - (alongX ? 0 : h), hi.x + (alongX ? 0 : h), lo.y - (alongX ? h : 0), hi.y + (alongX ? h : 0)))
            }
        }

        // Straight pieces.
        var pieces: [Piece] = []
        for (i, st) in streets.enumerated() {
            var run: Float = 0
            let n = st.points.count
            for k in 0..<(n - 1) {
                let a = st.points[k], b = st.points[k + 1]
                let len = simd_distance(a, b)
                if len < 0.5 { continue }
                pieces.append(Piece(a: a, dir: (b - a) / len, length: len, street: i, phase: run, first: k == 0, last: k == n - 2,
                                    bendIn: k > 0, bendOut: k < n - 2))
                run += len
            }
        }

        // The bridges' decks (found from what is drawn: a thin slab of asphalt on concrete), and where they run over.
        var decks: [Link] = []
        for b in city.boxes where b.mat == .asphalt && b.tint == CityTint.asphalt && b.flags & CityBox.noBottom != 0 && b.max.y - b.min.y < 0.05 {
            let w = b.max.x - b.min.x, d = b.max.z - b.min.z
            guard Swift.min(w, d) > 8 else { continue }
            let alongX = w > d && !(w > 30 && d < 64 && abs(w - 36) < 0.1)
            let h = (alongX ? d : w) * 0.5
            var l = Link(a: float2(alongX ? b.min.x : b.center.x, alongX ? b.center.z : b.max.z), dir: alongX ? float2(1, 0) : float2(0, -1),
                         length: alongX ? w : d, half: h)
            l.top = b.max.y
            let i35 = abs(h - 18) < 0.1
            // The street it carries, which says how it is marked.
            var on: Street?
            for p in pieces where abs(simd_dot(p.dir, l.dir)) > 0.99 {
                let q = float2(b.center.x, b.center.z) - p.a
                if abs(q.x * p.dir.y - q.y * p.dir.x) < 1.5 { on = streets[p.street]; break }
            }
            l.kind = i35 || (on?.kind == .freeway) ? .freeway : (on?.kind == .rural ? .rural : .town)
            l.rank = 4
            if l.kind == .town { l.walkL = 3; l.walkR = 3; l.kerb = true }
            l.phase = alongX ? b.min.x : -b.max.z
            l.ext = (4, 4)
            l.seed = 0.37
            RoadPlan.lanes(&l, width: on?.width ?? h * 2)
            decks.append(l)
        }

        // Where a street can be seen: its paint still there, and no bridge carrying it.
        func open(_ p: float2, _ dir: float2) -> Bool {
            guard abs(p.x) < half - 1, abs(p.y) < half - 1 else { return false }
            let t = city.groundType(p.x, p.y)
            guard t == .asphalt || t == .parking || t == .sidewalk || t == .grass || t == .dryGrass || t == .forest || t == .dirt else { return false }
            for d in decks where d.kind != .freeway || abs(d.half - 18) > 0.1 {
                guard abs(simd_dot(d.dir, dir)) > 0.99 else { continue }
                let q = p - d.a
                let s = simd_dot(q, d.dir), v = q.y * d.dir.x - q.x * d.dir.y
                if s > 1, s < d.length - 1, abs(v) < d.half, city.heightAt(p.x, p.y) < d.top - 1 { return false }
            }
            return true
        }
        // Painted there when the map was finished (the carriageway, and what was laid over by a later stroke).
        func painted(_ p: float2) -> Bool {
            let t = city.groundType(p.x, p.y)
            return t == .asphalt || t == .parking
        }

        // Junctions: where a street's lines stop for another.
        struct Node { var s: Float; var end: End }
        var out: [Link] = []
        for (i, p) in pieces.enumerated() {
            let st = streets[p.street]
            let h = st.width * 0.5
            let right = float2(-p.dir.y, p.dir.x)
            var nodes: [Node] = []
            for (j, q) in pieces.enumerated() where j != i && q.street != p.street {
                let o = streets[q.street]
                guard o.rank >= st.rank, st.rank > 1 || o.rank > 1 else { continue }
                if o.rank == st.rank && st.kind == .rural { continue }
                let cr = p.dir.x * q.dir.y - p.dir.y * q.dir.x
                guard abs(cr) > 0.3 else { continue }
                let w = q.a - p.a
                let s = (w.x * q.dir.y - w.y * q.dir.x) / cr
                let t = (w.x * p.dir.y - w.y * p.dir.x) / cr
                let hq = o.width * 0.5
                guard s > -hq - 2, s < p.length + hq + 2, t > -h - 2, t < q.length + h + 2 else { continue }
                let lights = o.rank >= 3 && st.rank >= 3 && (o.kind == .town || o.kind == .oneWay) && (st.kind == .town || st.kind == .oneWay)
                var e = End()
                e.type = lights ? 1 : 2
                e.setback = hq / abs(cr)
                e.crossing = lights ? Swift.max(2.6, Swift.min(o.walk > 0 ? o.walk : 3, 3.4)) : 0
                e.zebra = lights && (st.walk >= 3 || o.walk >= 3)
                // Which ways are open from here, for the turn arrows (for traffic running with the link).
                let qRight = simd_dot(q.dir, right) > 0
                let onRight = qRight ? q.length - t : t, onLeft = qRight ? t : q.length - t
                if onLeft > h + 8 || (qRight ? !q.first : !q.last) { e.turns |= 1 }
                if onRight > h + 8 || (qRight ? !q.last : !q.first) { e.turns |= 4 }
                nodes.append(Node(s: s, end: e))
            }
            nodes.sort { $0.s < $1.s }
            // Two streets meeting this one at the same place are one junction.
            var merged: [Node] = []
            for n in nodes {
                if let l = merged.last, abs(l.s - n.s) < 3 {
                    merged[merged.count - 1].end.setback = Swift.max(l.end.setback, n.end.setback)
                    merged[merged.count - 1].end.turns |= n.end.turns
                    if n.end.type == 1 { merged[merged.count - 1].end.type = 1 }
                    merged[merged.count - 1].end.crossing = Swift.max(l.end.crossing, n.end.crossing)
                    merged[merged.count - 1].end.zebra = l.end.zebra || n.end.zebra
                } else { merged.append(n) }
            }
            // The stretches of it that show, and each cut at the junctions.
            var stretches: [(Float, Float)] = []
            var from: Float?
            var gap: Float = 0
            let steps = Int(p.length)
            for k in 0...Swift.max(steps, 1) {
                let s = Swift.min(Float(k), p.length)
                let at = p.a + p.dir * s
                let ok = open(at, p.dir) && (painted(at) || st.kind != .town || s < 1 || s > p.length - 1)
                if ok { if from == nil { from = s }; gap = 0 } else {
                    gap += 1
                    if gap > 2, let f = from { if s - gap - f > 3 { stretches.append((f, s - gap)) }; from = nil }
                }
            }
            if let f = from { stretches.append((f, p.length)) }
            for (s0, s1) in stretches {
                var at = s0
                var began: Node?
                var stops: [Node?] = merged.filter { $0.s > s0 - $0.end.setback - 2 && $0.s < s1 + $0.end.setback + 2 }
                stops.append(nil)
                for n in stops {
                    let to = n.map { Swift.min(Swift.max($0.s, s0), s1) } ?? s1
                    defer { at = to; began = n }
                    let len = to - at
                    if len < 0.6 { continue }
                    var l = Link(a: p.a + p.dir * at, dir: p.dir, length: len, half: h)
                    l.kind = st.kind
                    l.rank = st.rank
                    l.kerb = st.kind == .town || st.kind == .side || st.kind == .oneWay
                    (l.walkL, l.walkR) = st.walkSides ?? (st.walk, st.walk)
                    l.phase = p.phase + at
                    l.seed = Float((p.street &* 37 &+ i) % 97) / 97
                    if let b = began {
                        l.ends.0 = b.end
                        l.ends.0.setback = b.s - at + b.end.setback
                        // Turning the other way round: its left is the link's right.
                        let t = b.end.turns
                        l.ends.0.turns = (t & 1) << 2 | (t & 4) >> 2 | (b.s > s0 + 8 || p.bendIn ? 2 : 0)
                        if at > s0 + 0.1 { l.ext.0 = 4 }
                    } else if at <= 0.1 && p.bendIn { l.ext.0 = Swift.min(2, h * 0.5) }
                    if let e = n {
                        l.ends.1 = e.end
                        l.ends.1.setback = to - e.s + e.end.setback
                        l.ends.1.turns |= e.s < s1 - 8 || p.bendOut ? 2 : 0
                        if to < s1 - 0.1 { l.ext.1 = 4 }
                    } else if to >= p.length - 0.1 && p.bendOut { l.ext.1 = Swift.min(2, h * 0.5) }
                    // What is left of a street past its last junction, inside the junction: nothing to draw.
                    if len < 0.6 + Swift.max(began?.end.setback ?? 0, n?.end.setback ?? 0) && (began == nil || n == nil) && stops.count > 1 && !p.bendIn && !p.bendOut { continue }
                    RoadPlan.lanes(&l, width: st.width)
                    if st.kind == .town && st.width == 18 && abs(l.a.y + 215) < 1 && l.a.x > 160 && l.a.x < 430 {
                        // Sixth: cars at the kerb stand well out in it, inside the bicycles' lane.
                        l.centre = RoadPlan.turnLane
                        l.offsets = SIMD4(5.3, 7.45, 0, 0)
                        l.styles = (RoadPlan.parking, RoadPlan.solid, 0, 0)
                    }
                    out.append(l)
                }
            }
        }

        // Under the bridges: the street's own paint down the bank, which nobody would have asphalted.
        for d in decks where abs(d.half - 18) > 0.1 {
            var l = d
            l.top = -10000
            l.kind = .bank
            l.rank = 0
            l.half = d.half + 6
            l.kerb = false
            (l.walkL, l.walkR, l.ext) = (0, 0, (0, 0))
            out.append(l)
        }
        out += lots
        RoadPlan.yards(S, city, &out)
        for s in small {
            var l = Link(a: s.a, dir: simd_normalize(s.b - s.a), length: simd_distance(s.a, s.b), half: s.half)
            l.kind = .path
            l.rank = -1
            l.styles.0 = s.drive ? 1 : 0
            l.seed = Noise.hash(Int32(s.a.x * 2), Int32(s.a.y * 2), 9) * 0.5 + 0.5
            out.append(l)
        }
        // Trails and dirt roads, and the paved walks across the squares.
        for s in S where s.width > 0 && (s.type == .dirt || s.type == .plaza) {
            if s.type == .dirt && under[key(s)] != nil && streets.contains(where: { same($0.points, s.points) }) { continue }
            for k in 0..<(s.points.count - 1) {
                let a = s.points[k], b = s.points[k + 1], len = simd_distance(a, b)
                if len < 0.5 { continue }
                let dir = (b - a) / len
                // As far as it is still there.
                var from: Float?, last: Float = 0
                func add(_ f: Float, _ t: Float) {
                    var l = Link(a: a + dir * f, dir: dir, length: t - f, half: s.width * 0.5)
                    l.kind = .path
                    l.rank = -1
                    l.styles.0 = s.type == .dirt ? 2 : 0
                    l.seed = 0.4
                    l.phase = f
                    let turn = s.type == .dirt ? s.width * 0.18 : 0
                    l.ext = (f <= 0.1 && k > 0 ? turn : 0, t >= len - 0.1 && k < s.points.count - 2 ? turn : 0)
                    out.append(l)
                }
                for i in 0...Int(len) {
                    let t = Float(i), p = a + dir * t
                    if city.groundType(p.x, p.y) == s.type { if from == nil { from = i == 0 ? 0 : t - 0.5 }; last = t } else if let f = from, t - last > 1.5 { add(f, last + 0.5); from = nil }
                }
                if let f = from { add(f, last > len - 1.5 ? len : last + 0.5) }
            }
        }
        // Tree pits in the pavements.
        for t in city.trees where city.groundType(t.position.x, t.position.z) == .sidewalk {
            let p = float2(t.position.x, t.position.z)
            guard let host = out.first(where: { l in
                guard l.kind == .town, l.walkL >= 2.5 else { return false }
                let q = p - l.a, s = simd_dot(q, l.dir), v = q.y * l.dir.x - q.x * l.dir.y
                return s > 0 && s < l.length && abs(v) > l.half + 0.9 && abs(v) < l.half + l.walkL
            }) else { continue }
            var l = Link(a: p, dir: host.dir, length: 0.8, half: 0.8)
            l.kind = .pit
            l.rank = -2
            l.seed = Noise.hash(Int32(p.x), Int32(p.y), 5) * 0.5 + 0.5
            out.append(l)
        }
        out.sort { $0.rank > $1.rank }
        links = out + decks

        // The squares of the map, and the links that reach each.
        let n = Int((half * 2 / RoadPlan.cell).rounded(.up))
        let grounds = out.count
        var ground = [[UInt32]](repeating: [], count: n * n), deck = [[UInt32]](repeating: [], count: n * n)
        for (i, l) in links.enumerated() {
            let reach: Float
            switch l.kind {
            case .pit: reach = 0.4
            case .path: reach = 1.6
            case .bank: reach = 0
            default: reach = l.half + Swift.max(l.walkL, l.walkR) + 5
            }
            let wide = l.kind == .path || l.kind == .bank ? l.half + reach : l.kind == .pit ? 1.2 : reach
            let along = l.kind == .pit ? Float(1.2) : 5 + Swift.max(l.ext.0, l.ext.1)
            let right = float2(-l.dir.y, l.dir.x)
            let e0 = l.a - l.dir * along, e1 = l.a + l.dir * (l.length + along)
            let c = [e0 - right * wide, e0 + right * wide, e1 - right * wide, e1 + right * wide]
            let lo = c.reduce(c[0]) { simd_min($0, $1) } + half, hi = c.reduce(c[0]) { simd_max($0, $1) } + half
            let i0 = Swift.max(0, Int(lo.x / RoadPlan.cell)), i1 = Swift.min(n - 1, Int(hi.x / RoadPlan.cell))
            let j0 = Swift.max(0, Int(lo.y / RoadPlan.cell)), j1 = Swift.min(n - 1, Int(hi.y / RoadPlan.cell))
            guard i0 <= i1, j0 <= j1 else { continue }
            let r = RoadPlan.cell * 0.7072
            for j in j0...j1 {
                for ii in i0...i1 {
                    let q = float2((Float(ii) + 0.5) * RoadPlan.cell - half, (Float(j) + 0.5) * RoadPlan.cell - half) - l.a
                    let s = simd_dot(q, l.dir), v = simd_dot(q, right)
                    if s < -along - r || s > l.length + along + r || abs(v) > wide + r { continue }
                    if i < grounds { ground[j * n + ii].append(UInt32(i)) } else { deck[j * n + ii].append(UInt32(i)) }
                }
            }
        }
        // Header (8 words), the ground's squares, the decks', the lists, the links (six float4 each).
        var words = [UInt32](repeating: 0, count: 8 + n * n * 2)
        var lists: [UInt32] = []
        let listAt = words.count
        for (k, grid) in [ground, deck].enumerated() {
            for (c, l) in grid.enumerated() where !l.isEmpty {
                let m = Swift.min(l.count, 15)
                words[8 + k * n * n + c] = UInt32(lists.count) << 4 | UInt32(m)
                lists += l.prefix(m)
            }
        }
        while (listAt + lists.count) % 4 != 0 { lists.append(0) }
        let linkAt = listAt + lists.count
        words[0] = (-half).bitPattern
        words[1] = (-half).bitPattern
        words[2] = (1 / RoadPlan.cell).bitPattern
        words[3] = UInt32(n)
        words[4] = 8
        words[5] = UInt32(listAt)
        words[6] = UInt32(linkAt)
        words[7] = links.isEmpty ? 0 : 1
        words += lists
        words.reserveCapacity(linkAt + links.count * 24)
        for l in links {
            func bits(_ e: End) -> Float {
                Float(e.type | e.turns << 2 | (e.zebra ? 1 : 0) << 5 | Int((e.crossing * 10).rounded()) << 6)
            }
            let st = l.styles.0 | l.styles.1 << 4 | l.styles.2 << 8 | l.styles.3 << 12 | l.centre << 16
            let f: [Float] = [
                l.a.x, l.a.y, l.dir.x, l.dir.y,
                l.length, l.half, l.walkL, l.walkR,
                l.ends.0.setback, l.ends.1.setback, l.ext.0, l.ext.1,
                l.phase, l.top, l.kerb ? 1 : 0, Float(l.kind.rawValue),
                l.offsets.x, l.offsets.y, l.offsets.z, l.offsets.w,
                Float(st), bits(l.ends.0), bits(l.ends.1), l.seed,
            ]
            words += f.map { $0.bitPattern }
        }
        buffer = device.makeBuffer(bytes: words, length: words.count * 4, options: .storageModeShared)
        print(String(format: "roads: %d links, %d decks, %d KB in %.2fs", links.count, decks.count, words.count / 256, Date().timeIntervalSince(t0)))
    }

    /// The streets' two textures as one array (slice 0 `road_wear`, 24 m of it; slice 1 `road_grain`, four tiles of 1.3 m).
    static func wearTexture(device: MTLDevice, queue: MTLCommandQueue) -> MTLTexture? {
        let loader = MTKTextureLoader(device: device), dir = AssetPath.root.appendingPathComponent("textures")
        func load(_ name: String) -> MTLTexture? {
            try? loader.newTexture(URL: dir.appendingPathComponent(name), options: [
                .SRGB: false, .origin: MTKTextureLoader.Origin.topLeft,
                .textureUsage: MTLTextureUsage.shaderRead.rawValue, .textureStorageMode: MTLStorageMode.private.rawValue,
            ])
        }
        let size = 2048
        let d = MTLTextureDescriptor()
        d.textureType = .type2DArray
        d.pixelFormat = .rgba8Unorm
        d.width = size
        d.height = size
        d.arrayLength = 2
        d.mipmapLevelCount = 12
        d.usage = [.shaderRead, .renderTarget]
        d.storageMode = .private
        guard let wear = load("road_wear.jpg"), let grain = load("road_grain.jpg"), wear.pixelFormat == .rgba8Unorm || wear.pixelFormat == .bgra8Unorm,
              let t = device.makeTexture(descriptor: { d.pixelFormat = wear.pixelFormat; return d }()),
              let cb = queue.makeCommandBuffer(), let blit = cb.makeBlitCommandEncoder() else {
            print("roads: no wear textures")
            return nil
        }
        blit.copy(from: wear, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0), sourceSize: MTLSize(width: size, height: size, depth: 1),
                  to: t, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
        for k in 0..<4 {
            blit.copy(from: grain, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                      sourceSize: MTLSize(width: size / 2, height: size / 2, depth: 1), to: t, destinationSlice: 1, destinationLevel: 0,
                      destinationOrigin: MTLOrigin(x: k % 2 * size / 2, y: k / 2 * size / 2, z: 0))
        }
        blit.generateMipmaps(for: t)
        blit.endEncoding()
        cb.commit()
        return t
    }

    /// Where a ray from `p` along `dir` crosses the line from `a` to `b`: how far along each, and the line's length.
    private static func meet(_ p: float2, _ dir: float2, _ a: float2, _ b: float2) -> (Float, Float, Float)? {
        let len = simd_distance(a, b)
        guard len > 0.5 else { return nil }
        let d = (b - a) / len
        let cr = dir.x * d.y - dir.y * d.x
        guard abs(cr) > 0.3 else { return nil }
        let w = a - p
        return ((w.x * d.y - w.y * d.x) / cr, (w.x * dir.y - w.y * dir.x) / cr, len)
    }

    /// How a carriageway `width` wide is marked: the lanes narrow for nothing, and what is left at the kerb is a bicycle
    /// lane, parking or a shoulder. (Widths as the maps lay them; parked cars stand 1.4 m from the kerb.)
    private static func lanes(_ l: inout Link, width: Float) {
        switch l.kind {
        case .town:
            l.centre = doubleYellow
            switch width {
            case 28...: l.offsets = SIMD4(3.45, 6.85, 10.2, 11.8); l.styles = (dash, dash, bike, parking)
            case 23..<28: l.offsets = SIMD4(3.4, 6.7, 9.9, 0); l.styles = (dash, dash, bike, 0)
            case 21..<23: l.offsets = SIMD4(3.4, 6.7, 8.5, 0); l.styles = (dash, bike, parking, 0)
            case 17..<21: l.offsets = SIMD4(3.4, 6.7, 0, 0); l.styles = (dash, parking, 0, 0)
            case 15..<17: l.offsets = SIMD4(3.6, 5.5, 0, 0); l.styles = (bike, parking, 0, 0)
            case 12..<15: l.offsets = SIMD4(4.5, 0, 0, 0); l.styles = (parking, 0, 0, 0)
            default: l.centre = dashedYellow
            }
        case .freeway:
            l.centre = median
            if width > 33 { l.offsets = SIMD4(4.6, 8.2, 11.8, 15.4); l.styles = (dash, dash, dash, edge) }
            else { l.offsets = SIMD4(4.6, 8.2, 11.8, 0); l.styles = (dash, dash, edge, 0) }
        case .rural:
            l.centre = doubleYellow
            if width > 13 { l.offsets = SIMD4(3.7, width * 0.5 - 0.7, 0, 0); l.styles = (dash, edge, 0, 0) }
            else { l.offsets = SIMD4(width * 0.5 - 0.45, 0, 0, 0); l.styles = (edge, 0, 0, 0) }
        case .oneWay:
            l.centre = dashedWhite
            l.offsets = SIMD4(4.1, 8.1, 0, 0)
            l.styles = (dash, edge, 0, 0)
        default: break
        }
        // A bridge is narrower than its street: lines that would run into its kerb are left off.
        func keep(_ o: Float, _ s: Int) -> Int { o > l.half - 0.35 ? 0 : s }
        if l.kind != .oneWay {
            l.styles = (keep(l.offsets.x, l.styles.0), keep(l.offsets.y, l.styles.1), keep(l.offsets.z, l.styles.2), keep(l.offsets.w, l.styles.3))
        }
    }

    /// I-35 through downtown, ninety metres of asphalt under its decks: a one-way frontage road down each side, the
    /// cross streets carried through where they go on beyond, car parks between under the decks, and the highway itself
    /// on its embankment to the north.
    private static func interstate(_ strokes: [GroundStroke], _ streets: inout [Street], _ lots: inout [Link], _ city: CityModel) {
        guard let r = strokes.first(where: { $0.width == 0 && $0.type == .asphalt && abs($0.points[1].x - $0.points[0].x - 90) < 0.5 }) else { return }
        let x0 = r.points[0].x, x1 = r.points[1].x, z0 = r.points[0].y, z1 = r.points[1].y
        let mid = (x0 + x1) * 0.5, west = x0 + 9, east = x1 - 9
        var through: [(z: Float, width: Float)] = []
        for i in streets.indices {
            guard streets[i].points.count == 2, streets[i].points[0].y == streets[i].points[1].y else { continue }
            var a = streets[i].points[0], b = streets[i].points[1]
            if a.x > b.x { swap(&a, &b) }
            let z = a.y
            guard z < z1, z > z0 else { continue }
            let hill = z < z0 + 460
            if abs(b.x - x0) < 1 {
                let partner = streets.contains { $0.points.count >= 2 && abs($0.points[0].x - x1) < 1 && abs($0.points[0].y - z) < 1 }
                b.x = partner && !hill ? x1 + 0.01 : west
                if partner && !hill { through.append((z, streets[i].width)) }
            } else if abs(a.x - x1) < 1 {
                if !streets.contains(where: { $0.points.count >= 2 && abs($0.points[1].x - x1) < 1 && abs($0.points[1].y - z) < 1 }) && !hill
                    && !strokes.contains(where: { $0.width > 0 && $0.points.count == 2 && abs($0.points[1].x - x0) < 1 && abs($0.points[1].y - z) < 1 }) { a.x = east }
            } else if a.x < x0, b.x > x1 {
                if hill {
                    // Into the embankment: it stops at the frontage road on either side.
                    var other = streets[i]
                    other.points = [float2(east, z), b]
                    streets.append(other)
                    b.x = west
                } else { through.append((z, streets[i].width)) }
            }
            streets[i].points = [a, b]
        }
        streets.append(Street(points: [float2(west, z0), float2(west, z1)], width: 18, walk: 2.5, kind: .oneWay, rank: 3, walkSides: (2.5, 0)))
        streets.append(Street(points: [float2(east, z1), float2(east, z0)], width: 18, walk: 2.5, kind: .oneWay, rank: 3, walkSides: (2.5, 0)))
        streets.append(Street(points: [float2(mid, z0 + 450), float2(mid, z0)], width: 40, walk: 0, kind: .freeway, rank: 5))
        // Between them, under the decks: parking, block by block.
        let lotsFrom = z0 + 470
        var cuts: [(Float, Float)] = [(lotsFrom, lotsFrom)]
        for t in through.sorted(by: { $0.z < $1.z }) where t.z > lotsFrom { cuts.append((t.z - t.width * 0.5 - 4, t.z + t.width * 0.5 + 4)) }
        cuts.append((z1 - 3, z1))
        for k in 0..<(cuts.count - 1) where cuts[k + 1].0 - cuts[k].1 > 20 {
            let a = cuts[k].1, b = cuts[k + 1].0
            var l = Link(a: float2(mid, a), dir: float2(0, 1), length: b - a, half: mid - x0 - 20.5)
            l.kind = .lot
            l.kerb = true
            l.rank = 0
            l.styles.0 = 1
            l.seed = 0.61
            RoadPlan.stalls(&l)
            lots.append(l)
        }
        // The embankment's sides.
        var bank = Link(a: float2(mid, z0), dir: float2(0, 1), length: 470, half: mid - x0 - 18)
        bank.kind = .bank
        bank.rank = 0
        lots.append(bank)
        _ = city
    }

    /// How a car park's rows lie: along its length, a row on each side and as many double rows between as there is room
    /// for. `offsets`: how far across each double row's middle is from the next, how many there are, the stalls' depth
    /// and width.
    private static func stalls(_ l: inout Link) {
        let deep = l.half * 2
        let rows = Swift.max(0, Int((deep - 10.4 - 5.6) / 16.4))
        let aisle = (deep - 10.4 * Float(rows + 1)) / Float(rows + 1)
        l.offsets = SIMD4(aisle + 10.4, Float(rows), 5.2, 2.75)
    }

    /// Car parks, drives and front paths, from the rectangles they were painted as.
    private static func yards(_ strokes: [GroundStroke], _ city: CityModel, _ out: inout [Link]) {
        let buildings = city.structure?.buildings ?? []
        var grid: [Int: [Int]] = [:]
        func k(_ x: Float, _ z: Float) -> Int { Int((x + 5000) / 64) * 1000 + Int((z + 5000) / 64) }
        for (i, b) in buildings.enumerated() { grid[k((b.x0 + b.x1) * 0.5, (b.z0 + b.z1) * 0.5), default: []].append(i) }
        for s in strokes where s.width == 0 && (s.type == .parking || s.type == .sidewalk) {
            let a = s.points[0], b = s.points[1]
            let w = b.x - a.x, d = b.y - a.y
            let c = (a + b) * 0.5
            guard Swift.min(w, d) > 0.8 else { continue }
            if s.type == .sidewalk || Swift.min(w, d) <= 4.2 { continue }
            let g = city.groundType(c.x, c.y)
            guard g == .parking || g == .asphalt || g == .sidewalk else { continue }
            let alongX = w > d
            var l = Link(a: alongX ? float2(a.x, c.y) : float2(c.x, a.y), dir: alongX ? float2(1, 0) : float2(0, 1),
                         length: Swift.max(w, d), half: Swift.min(w, d) * 0.5)
            l.seed = Noise.hash(Int32(c.x * 2), Int32(c.y * 2), 9) * 0.5 + 0.5
            l.kind = .lot
            l.rank = 0
            // A yard round a building has no stalls.
            var built: Float = 0
            for dx in -1...1 { for dz in -1...1 {
                for i in grid[k(c.x + Float(dx) * 64, c.y + Float(dz) * 64)] ?? [] {
                    let q = buildings[i]
                    built += Swift.max(0, Swift.min(q.x1, b.x) - Swift.max(q.x0, a.x)) * Swift.max(0, Swift.min(q.z1, b.y) - Swift.max(q.z0, a.y))
                }
            } }
            let yard = built > 0.25 * w * d
            l.styles.0 = !yard && l.half > 7 ? 1 : 0
            l.kerb = !yard
            RoadPlan.stalls(&l)
            out.append(l)
        }
    }
}
