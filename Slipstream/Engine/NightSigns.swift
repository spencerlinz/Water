import Foundation
import Metal
import simd

/// The neon of the city's night streets: hanging signs on the fronts of Sixth Street's bars, names in tubes along the roofs
/// of South Congress, a few elsewhere. Every name is made up (`Tools/make_neon_signs.py`). They are only drawn: nothing
/// collides with them, and each hangs over anybody's head. One goes with the piece of wall it hangs on.
struct NightSigns {
    /// A vertex as `neon_vs` reads it.
    struct Vertex {
        var px: Float, py: Float, pz: Float
        var nx: Float, ny: Float, nz: Float
        var u: Float, v: Float
        /// The light it goes by, and what it is << 24: 0 tubes on a board, 1 the board and its irons, 2 tubes in the open.
        var info: UInt32
    }

    struct Sign {
        var at: float3
        var out: float3
        var picture: Int
        var part: UInt32
        var vertices: Range<Int>
        var chance: Float
    }

    var vertices: [Vertex] = []
    var signs: [Sign] = []

    /// Each picture's light: what its tubes come to together (as the tool prints them).
    static let colors: [float3] = [
        float3(0.39, 0.72, 1.00), float3(1.00, 0.36, 0.10), float3(0.89, 0.23, 1.00), float3(1.00, 0.20, 0.10), float3(0.62, 1.00, 0.31), float3(0.13, 0.51, 1.00),
        float3(1.00, 0.26, 0.48), float3(0.46, 1.00, 0.61), float3(1.00, 0.51, 0.15), float3(1.00, 0.85, 0.26), float3(0.12, 0.64, 1.00), float3(1.00, 0.30, 0.13),
        float3(1.00, 0.29, 0.48), float3(1.00, 0.43, 0.27), float3(0.27, 0.62, 1.00), float3(0.63, 1.00, 0.31), float3(1.00, 0.25, 0.77), float3(1.00, 0.55, 0.37),
        float3(0.63, 1.00, 0.80), float3(1.00, 0.28, 0.12), float3(0.42, 1.00, 0.40), float3(0.46, 0.27, 1.00),
    ]
    static let longs = 12, talls = 10

    /// Where a picture is on the sheet: its corner and size, 0 to 1.
    static func place(_ k: Int) -> (float2, float2) {
        k < longs ? (float2(Float(k % 2) * 1024, Float(k / 2) * 192) / 2048, float2(1024, 192) / 2048)
            : (float2(Float(k - longs) * 204, 1152) / 2048, float2(204, 896) / 2048)
    }

    /// The signs of a city, from its buildings as built.
    static func find(_ c: CityModel, records: [BuildingRecord], chance: (float3, UInt64) -> Float) -> NightSigns {
        var out = NightSigns()
        let shops = records.filter { $0.spec.facade == .shop && $0.spec.roof == .flat && !$0.doors.isEmpty }
        guard !shops.isEmpty else { return out }
        let sixth = DecorSections.find("Sixth Street") ?? -1, congress = DecorSections.find("South Congress") ?? -1

        // The walls they could hang on, and what is on those already.
        let walls = NightWalls(c, near: shops.map(\.spec))
        func square(_ x: Float, _ z: Float) -> SIMD2<Int32> { NightWalls.square(x, z) }
        var trims: [SIMD2<Int32>: [FacadePiece]] = [:]
        for p in c.facades?.pieces ?? [] {
            switch p.module {
            case .pipe, .pipeBend, .pipeShoe, .pipeClamp, .gutter, .gutterEnd, .crown, .cornice, .plinth, .coping: continue
            default: break
            }
            let s = square(p.origin.x, p.origin.z)
            if walls.wanted.contains(s) { trims[s, default: []].append(p) }
        }
        let lamps = (c.structure?.lights.all ?? []).filter { $0.kind == .lamp }.map { float2($0.foot.x, $0.foot.z) }
        var lastTall = -1, lastLong = -1
        for r in shops {
            let s = r.spec, door = r.doors[0]
            // Its front: the side a street lamp stands nearest to (it may have doors and windows at the back too).
            let cx = (s.x0 + s.x1) * 0.5, cz = (s.z0 + s.z1) * 0.5
            let sides: [(float3, float2)] = [(float3(0, 0, -1), float2(cx, s.z0 - 5)), (float3(0, 0, 1), float2(cx, s.z1 + 5)),
                                             (float3(-1, 0, 0), float2(s.x0 - 5, cz)), (float3(1, 0, 0), float2(s.x1 + 5, cz))]
            var front = float3.zero, nearest: Float = 45
            for l in lamps where abs(l.x - cx) < 60 && abs(l.y - cz) < 60 {
                for (way, at) in sides where length(l - at) < nearest { (front, nearest) = (way, length(l - at)) }
            }
            if front == .zero { continue }
            let right = float3(front.z, 0, -front.x)
            let mid = float3((s.x0 + s.x1) * 0.5, 0, (s.z0 + s.z1) * 0.5)
            let half = front.x != 0 ? (s.z1 - s.z0) * 0.5 : (s.x1 - s.x0) * 0.5, deep = front.x != 0 ? (s.x1 - s.x0) * 0.5 : (s.z1 - s.z0) * 0.5
            let face = mid + front * deep
            let top = r.base + Float(s.floors) * r.fh + 1
            let c0 = chance(door, 71), c1 = chance(door, 72), c2 = chance(door, 73)
            let tallShare: Float = r.section == sixth ? 0.85 : r.section == congress ? 0.6 : 0.22
            let longShare: Float = r.section == sixth ? 0.3 : r.section == congress ? 0.7 : 0.16

            if s.floors >= 2 && c0 < tallShare {
                let h = Swift.min(3.6, top - 1.5 - (r.base + r.fh + 0.35)), w = h * 204 / 896
                let y = r.base + r.fh + 0.35
                // As near an end of the front as leaves the windows and the fire escape clear.
                var near: [FacadePiece] = []
                let a = square(face.x - half, face.z - half), b = square(face.x + half, face.z + half)
                for z in (a.y - 1)...(b.y + 1) { for x in (a.x - 1)...(b.x + 1) { near += (trims[SIMD2(x, z)] ?? []).filter { $0.face.out == front } } }
                func free(_ u: Float) -> Bool {
                    !near.contains { p in
                        let d = p.origin - face
                        guard abs(simd_dot(d, front)) < 2.5, p.origin.y < y + h + 0.2 else { return false }
                        let tall = p.module.opening.y * p.scale.y
                        guard p.origin.y + Swift.max(tall, 1) > y else { return false }
                        return abs(simd_dot(d, right) - u) < p.module.opening.x * p.scale.x * 0.5 + 0.28
                    }
                }
                let end: Float = c1 < 0.5 ? -1 : 1
                var u: Float?
                for k in 0..<8 where u == nil {
                    let t = half - 0.45 - Float(k / 2) * 0.35
                    let at = (k % 2 == 0 ? end : -end) * t
                    if t > 0, free(at) { u = at }
                }
                if let u, h > 2, let part = walls.part(at: face + right * u - front * 0.12 + float3(0, y + h * 0.4, 0)) {
                    var k = longs + Int(c2 * Float(talls) * 0.999)
                    if k == lastTall { k = longs + (k - longs + 3) % talls }
                    lastTall = k
                    out.hang(k, at: face + right * u + float3(0, y, 0), front: front, right: right, w: w, h: h, part: part, chance: chance(door, 74))
                }
            }
            if s.floors <= 2 && c2 < longShare && half > 3.4 {
                let w = Swift.min(6.4, half * 2 - 1.2), h = w * 192 / 1024
                if let part = walls.part(at: face - front * 0.12 + float3(0, top - 0.4, 0)) {
                    var k = Int(chance(door, 75) * Float(longs) * 0.999)
                    if k == lastLong { k = (k + 5) % longs }
                    lastLong = k
                    out.stand(k, at: face - front * 0.12 + float3(0, top, 0), front: front, right: right, w: w, h: h, part: part, chance: chance(door, 76))
                }
            }
        }
        return out
    }

    private mutating func quad(_ a: float3, _ b: float3, _ c: float3, _ d: float3, _ n: float3, uv: (float2, float2) = (.zero, .zero), _ kind: UInt32) {
        // a, b, c, d: bottom left, bottom right, top right, top left.
        let t: [float2] = [float2(uv.0.x, uv.0.y + uv.1.y), uv.0 + uv.1, float2(uv.0.x + uv.1.x, uv.0.y), uv.0]
        for (p, q) in [(a, t[0]), (b, t[1]), (c, t[2]), (a, t[0]), (c, t[2]), (d, t[3])] {
            vertices.append(Vertex(px: p.x, py: p.y, pz: p.z, nx: n.x, ny: n.y, nz: n.z, u: q.x, v: q.y, info: UInt32(signs.count) | kind << 24))
        }
    }

    /// A box between `lo` and `hi` in a frame: x along `ax`, y up, z along `az`.
    private mutating func block(_ o: float3, _ ax: float3, _ az: float3, _ lo: float3, _ hi: float3) {
        func p(_ x: Float, _ y: Float, _ z: Float) -> float3 { o + ax * x + float3(0, y, 0) + az * z }
        quad(p(lo.x, lo.y, hi.z), p(hi.x, lo.y, hi.z), p(hi.x, hi.y, hi.z), p(lo.x, hi.y, hi.z), az, 1)
        quad(p(hi.x, lo.y, lo.z), p(lo.x, lo.y, lo.z), p(lo.x, hi.y, lo.z), p(hi.x, hi.y, lo.z), -az, 1)
        quad(p(hi.x, lo.y, hi.z), p(hi.x, lo.y, lo.z), p(hi.x, hi.y, lo.z), p(hi.x, hi.y, hi.z), ax, 1)
        quad(p(lo.x, lo.y, lo.z), p(lo.x, lo.y, hi.z), p(lo.x, hi.y, hi.z), p(lo.x, hi.y, lo.z), -ax, 1)
        quad(p(lo.x, hi.y, hi.z), p(hi.x, hi.y, hi.z), p(hi.x, hi.y, lo.z), p(lo.x, hi.y, lo.z), float3(0, 1, 0), 1)
        quad(p(lo.x, lo.y, lo.z), p(hi.x, lo.y, lo.z), p(hi.x, lo.y, hi.z), p(lo.x, lo.y, hi.z), float3(0, -1, 0), 1)
    }

    /// A sign hanging out over the pavement, read from up and down the street.
    private mutating func hang(_ k: Int, at o: float3, front: float3, right: float3, w: Float, h: Float, part: UInt32, chance: Float) {
        let first = vertices.count, gap: Float = 0.22, thick: Float = 0.09
        block(o, right, front, float3(-thick, 0, gap), float3(thick, h, gap + w))
        for y in [h * 0.14, h * 0.86] { block(o, right, front, float3(-0.025, y - 0.03, -0.02), float3(0.025, y + 0.03, gap)) }
        let place = NightSigns.place(k), up = float3(0, h, 0)
        for s: Float in [-1, 1] {
            // Seen from `right * s`: its left is toward the wall or away from it.
            let n = right * s, side = o + n * (thick + 0.035)
            let inner = side + front * gap, outer = side + front * (gap + w)
            let l = s > 0 ? outer : inner, r = s > 0 ? inner : outer
            quad(l, r, r + up, l + up, n, uv: place, 0)
        }
        signs.append(Sign(at: o + front * (gap + w * 0.5) + float3(0, h * 0.5, 0), out: front, picture: k, part: part, vertices: first..<vertices.count, chance: chance))
    }

    /// A name standing in tubes on the edge of a roof, on irons.
    private mutating func stand(_ k: Int, at o: float3, front: float3, right: float3, w: Float, h: Float, part: UInt32, chance: Float) {
        let first = vertices.count, foot: Float = 0.28
        let posts = Swift.max(2, Int((w / 1.7).rounded(.up)))
        for i in 0...posts {
            let u = (Float(i) / Float(posts) - 0.5) * (w - 0.1)
            block(o, right, front, float3(u - 0.022, -0.05, -0.045), float3(u + 0.022, foot + h, 0))
        }
        for y in [foot + h * 0.2, foot + h * 0.8] { block(o, right, front, float3(-w * 0.5, y - 0.018, -0.04), float3(w * 0.5, y + 0.018, -0.005)) }
        let place = NightSigns.place(k), a = o + front * 0.05 - right * (w * 0.5) + float3(0, foot, 0), b = a + right * w, up = float3(0, h, 0)
        // (`right` is to the right as one faces out of the wall: the other way round for one reading it from the street.)
        quad(b, a, a + up, b + up, front, uv: place, 2)
        signs.append(Sign(at: o + float3(0, foot + h * 0.5, 0) + front * 0.3, out: front, picture: k, part: part, vertices: first..<vertices.count, chance: chance))
    }
}

/// Which part of a building is at a point of its walls: what a light or a sign fixed there goes with.
struct NightWalls {
    static let size: Float = 16
    static func square(_ x: Float, _ z: Float) -> SIMD2<Int32> { SIMD2(Int32((x / size).rounded(.down)), Int32((z / size).rounded(.down))) }

    let city: CityModel
    private(set) var wanted = Set<SIMD2<Int32>>()
    private var walls: [SIMD2<Int32>: [Int]] = [:]

    init(_ c: CityModel, near specs: [BuildingSpec]) {
        city = c
        for s in specs {
            let a = NightWalls.square(s.x0 - 1, s.z0 - 1), b = NightWalls.square(s.x1 + 1, s.z1 + 1)
            for z in a.y...b.y { for x in a.x...b.x { wanted.insert(SIMD2(x, z)) } }
        }
        for (i, b) in c.boxes.enumerated() where b.part != 0 && b.shape == .box && b.flags & (CityBox.interior | CityBox.small) == 0 {
            let lo = NightWalls.square(b.min.x, b.min.z), hi = NightWalls.square(b.max.x, b.max.z)
            guard hi.x - lo.x < 8, hi.y - lo.y < 8 else { continue }
            for z in lo.y...hi.y { for x in lo.x...hi.x where wanted.contains(SIMD2(x, z)) { walls[SIMD2(x, z), default: []].append(i) } }
        }
    }

    func part(at p: float3) -> UInt32? {
        for i in walls[NightWalls.square(p.x, p.z)] ?? [] {
            let b = city.boxes[i]
            if p.x > b.min.x && p.x < b.max.x && p.y > b.min.y && p.y < b.max.y && p.z > b.min.z && p.z < b.max.z { return PartID.id(b.part) }
        }
        return nil
    }
}
