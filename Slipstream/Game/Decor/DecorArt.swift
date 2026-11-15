import Foundation
import simd

/// Puts the wall art (`KitArt`, `CityArt`) round the city after the sections have decorated it: murals on the blank
/// lower walls of warehouses, gig posters between shop windows where the bars and music are, picture signs hung over
/// shop doors, and billboards on roofs that look over a road. Pictures are paint and paper, not solid (billboards are).
enum DecorArt {
    /// A few of each kind, for `--art-shots` to look at.
    static var spots: [(eye: float3, target: float3, label: String)] = []
    static func note(_ kind: String, _ p: Placer, distance: Float, height: Float, aim: Float) {
        guard spots.filter({ $0.label.hasPrefix(kind) }).count < 4 else { return }
        let side: Float = spots.count % 2 == 0 ? 0.35 : -0.35
        spots.append((p.world(distance * side, distance, height), p.world(0, 0, aim), "\(kind)\(spots.count + 1)"))
    }

    /// Where people go out: posters there, signs more often.
    static let liveSections: Set<Int> = [1, 6, 10, 3, 0]   // Sixth Street, East Side, South Congress, Campus, Downtown
    static let billboardSections: Set<Int> = [0, 1, 5, 6, 10, 11]

    static func run(_ b: CityBuilder, space: DecorSpace, firstDecorBox: Int) {
        guard !CityArt.all.isEmpty else { return }
        spots = []
        let murals = CityArt.pictures("mural"), posters = CityArt.pictures("poster")
        let billboards = CityArt.pictures("billboard"), signs = CityArt.pictures("sign")
        var rng = SplitMix(0xA27_0001)
        let before = b.city.boxes.count
        // What the sections built, by 4 m square, so a sign doesn't go through an awning someone already hung.
        var grid: [SIMD2<Int32>: [Int32]] = [:]
        for i in firstDecorBox..<b.city.boxes.count {
            let bx = b.city.boxes[i]
            guard bx.max.x - bx.min.x < 40, bx.max.z - bx.min.z < 40 else { continue }
            for z in Int32((bx.min.z / 4).rounded(.down))...Int32((bx.max.z / 4).rounded(.down)) {
                for x in Int32((bx.min.x / 4).rounded(.down))...Int32((bx.max.x / 4).rounded(.down)) { grid[SIMD2(x, z), default: []].append(Int32(i)) }
            }
        }
        func clear(_ lo: float3, _ hi: float3) -> Bool {
            for z in Int32((lo.z / 4).rounded(.down))...Int32((hi.z / 4).rounded(.down)) {
                for x in Int32((lo.x / 4).rounded(.down))...Int32((hi.x / 4).rounded(.down)) {
                    for i in grid[SIMD2(x, z)] ?? [] {
                        let bx = b.city.boxes[Int(i)]
                        if bx.min.x < hi.x && bx.max.x > lo.x && bx.min.y < hi.y && bx.max.y > lo.y && bx.min.z < hi.z && bx.max.z > lo.z { return false }
                    }
                }
            }
            return true
        }
        var counts = [0, 0, 0, 0]
        for r in b.records where r.spec.floors >= 1 {
            let s = r.spec
            let style = s.facade.style
            // The four outside walls: where they run, which way they face, and a placer at their middle facing out.
            let walls: [(side: Side, lo: Float, hi: Float, out: float2, at: float2)] = [
                (.north, s.x0, s.x1, float2(0, -1), float2((s.x0 + s.x1) * 0.5, s.z0)),
                (.south, s.x0, s.x1, float2(0, 1), float2((s.x0 + s.x1) * 0.5, s.z1)),
                (.west, s.z0, s.z1, float2(-1, 0), float2(s.x0, (s.z0 + s.z1) * 0.5)),
                (.east, s.z0, s.z1, float2(1, 0), float2(s.x1, (s.z0 + s.z1) * 0.5)),
            ]
            func doorsOn(_ side: Side) -> [Float] {
                r.doors.compactMap { d in
                    switch side {
                    case .north: return abs(d.z - s.z0) < 0.5 ? d.x : nil
                    case .south: return abs(d.z - s.z1) < 0.5 ? d.x : nil
                    case .west: return abs(d.x - s.x0) < 0.5 ? d.z : nil
                    case .east: return abs(d.x - s.x1) < 0.5 ? d.z : nil
                    }
                }
            }
            func placer(_ w: (side: Side, lo: Float, hi: Float, out: float2, at: float2), along: Float) -> Placer {
                // `along` is a world coordinate on the wall's line (x for north/south walls, z for west/east).
                let horizontal = w.side == .north || w.side == .south
                let p = horizontal ? float2(along, w.at.y) : float2(w.at.x, along)
                return Placer(b, origin: float3(p.x + w.out.x * 0.01, r.base, p.y + w.out.y * 0.01), facing: Placer.turn(facing: w.out))
            }
            // Murals: a warehouse's walls are blank below its high windows.
            if r.purpose == .warehouse || s.facade == .warehouse, rng.chance(0.55), !murals.isEmpty {
                let blank = Swift.min(style.sill > 0 ? style.sill - 0.3 : 4, 4.2)
                if blank >= 2.4 {
                    let w = walls.sorted { ($0.hi - $0.lo) > ($1.hi - $1.lo) }[rng.chance(0.5) ? 0 : 1]
                    let layer = murals[rng.int(murals.count)]
                    let h = blank - 0.2
                    let width = h * KitArt.aspect(layer)
                    let doors = doorsOn(w.side)
                    // The middle of the wall, or the middle of the longer part beside a door.
                    var centre = (w.lo + w.hi) * 0.5
                    if let d = doors.first, abs(d - centre) < width * 0.5 + 1.2 {
                        centre = (d - w.lo) > (w.hi - d) ? (w.lo + d - 1.2) * 0.5 : (d + 1.2 + w.hi) * 0.5
                    }
                    if centre - width * 0.5 > w.lo + 0.4, centre + width * 0.5 < w.hi - 0.4,
                       doors.allSatisfy({ abs($0 - centre) > width * 0.5 + 1.0 }) {
                        let p = placer(w, along: centre)
                        let a = p.world(-width * 0.5, 0, 0.15), c = p.world(width * 0.5, 0.05, 0.15 + h)
                        if clear(simd_min(a, c), simd_max(a, c)) {
                            KitArt.mural(p, layer, height: h, y0: 0.15)
                            counts[0] += 1
                            note("mural", p, distance: 9, height: 1.7, aim: 1.6)
                        }
                    }
                }
            }
            guard r.purpose == .shop else { continue }
            let live = (DecorSections.custom?.liveSections ?? liveSections).contains(r.section)
            for w in walls {
                let doors = doorsOn(w.side)
                guard !doors.isEmpty else { continue }
                // A picture sign over each door, more often where people go out.
                for d in doors where !signs.isEmpty && rng.chance(live ? 0.8 : 0.45) {
                    let p = placer(w, along: d + (rng.chance(0.5) ? 1.15 : -1.15))
                    let lo = p.world(-0.2, 0, 2.6), hi = p.world(0.2, 1.3, 3.7)
                    if clear(simd_min(lo, hi), simd_max(lo, hi)) {
                        KitArt.bladeSign(p, signs[rng.int(signs.count)], size: 0.85, y0: 2.75)
                        counts[3] += 1
                        note("sign", p.turned(1), distance: 5, height: 1.7, aim: 3.0)
                    }
                }
                // Gig posters between the ground-floor windows.
                guard live, !posters.isEmpty, style.ww > 0 else { continue }
                let mid = (w.lo + w.hi) * 0.5
                let centres = style.windowCentres(halfWidth: (w.hi - w.lo) * 0.5).map { mid + $0 }
                for (a, c) in zip(centres, centres.dropFirst()) where rng.chance(0.6) {
                    let g = (a + c) * 0.5
                    let room = (c - a) - style.ww
                    guard room >= 1.0, doors.allSatisfy({ abs($0 - g) > 1.4 }) else { continue }
                    let p = placer(w, along: g)
                    let layers = room >= 1.9 ? [posters[rng.int(posters.count)], posters[rng.int(posters.count)]] : [posters[rng.int(posters.count)]]
                    let lo = p.world(-room * 0.45, 0, 1.2), hi = p.world(room * 0.45, 0.1, 2.3)
                    if clear(simd_min(lo, hi), simd_max(lo, hi)) {
                        KitArt.posterRow(p, layers, height: 0.85, y0: 1.3)
                        counts[1] += layers.count
                        note("poster", p, distance: 3.5, height: 1.65, aim: 1.7)
                    }
                }
            }
        }
        // Billboards on roofs that look out over a road.
        var placed = 0
        var order = Array(b.records.indices)
        for i in order.indices.reversed() { order.swapAt(i, rng.int(i + 1)) }
        for r in order.map({ b.records[$0] }) where placed < 60 && (DecorSections.custom?.billboardSections ?? billboardSections).contains(r.section) && r.spec.roof == .flat && r.spec.floors >= 2 {
            guard rng.chance(0.25), !billboards.isEmpty, let roof = DecorRoof(record: r) else { continue }
            let c = r.center
            // The side with a road nearest.
            var best: (float2, Float)?
            for d in [float2(0, 1), float2(0, -1), float2(1, 0), float2(-1, 0)] {
                let half = abs(d.x) > 0 ? (r.spec.x1 - r.spec.x0) * 0.5 : (r.spec.z1 - r.spec.z0) * 0.5
                for k in stride(from: half + 2, to: half + 30, by: 2) {
                    let q = c + d * k
                    if space.at(q.x, q.y) == 1 { if best == nil || k - half < best!.1 { best = (d, k - half) }; break }
                }
            }
            guard let (dir, _) = best else { continue }
            let layer = billboards[rng.int(billboards.count)]
            let span = Swift.min(abs(dir.x) > 0 ? r.spec.z1 - r.spec.z0 : r.spec.x1 - r.spec.x0, 12) - 2.5
            guard span >= 6 else { continue }
            // At the roof's edge on that side, facing the road.
            let inner = r.worldRect(r.inner.inset(0.7))
            let edge: float2
            switch Placer.turn(facing: dir) {
            case 0: edge = float2(c.x, inner.z1 - 0.9)
            case 2: edge = float2(c.x, inner.z0 + 0.9)
            case 3: edge = float2(inner.x1 - 0.9, c.y)
            default: edge = float2(inner.x0 + 0.9, c.y)
            }
            let p = Placer(b, origin: float3(edge.x, roof.y, edge.y), facing: Placer.turn(facing: dir), area: roof.area, interior: false)
            if KitArt.billboard(p, layer, width: span, lift: 2.2) {
                counts[2] += 1
                placed += 1
                var q = p
                q.origin.y = b.terrain.height(p.origin.x, p.origin.z)
                note("billboard", q, distance: 40, height: 1.7, aim: roof.y - q.origin.y + 6)
            }
        }
        print("decor art: \(counts[0]) murals, \(counts[1]) posters, \(counts[2]) billboards, \(counts[3]) signs; \(b.city.boxes.count - before) boxes")
    }
}
