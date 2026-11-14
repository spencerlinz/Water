import Foundation
import QuartzCore
import simd

/// Tools for decorating Austin, none of which opens a window:
///
/// - `--decor-gallery <kit|all> <dir>`: lays a kit's pieces out on a platform off the map and photographs them.
/// - `--section-shots <section> <dir>`: pictures of a section: from the air, in its streets, inside its buildings.
/// - `--decor-check [section] [--bots seconds]`: can people still get round every decorated floor (from the doors to
///   the stairs, the doorways and the loot), how much each section added against its budget, and optionally a
///   bot match on the decorated map with where bots got stuck, by section.
enum DecorTools {
    static func arg(_ name: String, after: Int = 1) -> String? {
        guard let i = CommandLine.arguments.firstIndex(of: name), i + after < CommandLine.arguments.count else { return nil }
        return CommandLine.arguments[i + after]
    }

    // MARK: pictures

    static func render(_ renderer: Renderer, eye: float3, target: float3, to path: String) {
        let frame = RenderFrame()
        frame.time = 3
        let (yaw, pitch) = FrameBench.look(from: eye, at: target)
        frame.eye = eye
        frame.yaw = yaw
        frame.pitch = pitch
        FrameBench.settle(renderer, frame, width: 1280, height: 720)
        renderer.ui.begin(size: float2(1280, 720))
        if let cb = renderer.render(frame: frame, width: 1280, height: 720) {
            cb.commit()
            cb.waitUntilCompleted()
            renderer.savePNG(to: path)
        }
    }

    static func gallery() {
        guard let kit = arg("--decor-gallery"), let dir = arg("--decor-gallery", after: 2) else {
            print("usage: --decor-gallery <kit|all> <dir>; kits: \(DecorKits.all.map { $0.name }.joined(separator: ", "))")
            return
        }
        DecorGallery.wanted = kit
        guard let (renderer, _) = FrameBench.setUp() else { return }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let slots = DecorGallery.slots
        guard !slots.isEmpty else {
            print("no slots: the kit's showcase put nothing in the gallery")
            return
        }
        // The whole lot from above and in front, a row of slots at a time, then each slot close up.
        var rows: [Float: [DecorGallery.Slot]] = [:]
        for s in slots { rows[s.center.z - s.depth * 0.5, default: []].append(s) }
        for (n, key) in rows.keys.sorted().enumerated() {
            let row = rows[key]!
            let x0 = row.map { $0.center.x - $0.width * 0.5 }.min()!, x1 = row.map { $0.center.x + $0.width * 0.5 }.max()!
            let mid = float3((x0 + x1) * 0.5, DecorGallery.y, row.map(\.center.z).max()!)
            let span = x1 - x0
            render(renderer, eye: mid + float3(0, span * 0.35 + 4, span * 0.55 + 8), target: mid + float3(0, 0.5, -2), to: "\(dir)/row\(n + 1).png")
            print("row\(n + 1).png: \(row.map(\.name).joined(separator: ", "))")
        }
        for (i, s) in slots.enumerated() {
            let size = Swift.max(s.width, s.depth)
            // Pieces from in front and a little above; rooms and big arrangements from high up, looking down into them.
            let eye = size > 5
                ? float3(s.center.x + size * 0.15, DecorGallery.y + 2 + size * 0.75, s.center.z + s.depth * 0.5 + size * 0.45)
                : float3(s.center.x + size * 0.25, DecorGallery.y + 1.6 + size * 0.18, s.center.z + s.depth * 0.5 + size * 0.7 + 2.2)
            let file = String(format: "%02d_%@.png", i + 1, s.name.replacingOccurrences(of: " ", with: "_").replacingOccurrences(of: "/", with: "-"))
            render(renderer, eye: eye, target: s.center + float3(0, size > 5 ? 0 : 0.7, size > 5 ? -s.depth * 0.1 : 0), to: "\(dir)/\(file)")
            print("\(file): \(s.kit) / \(s.name)")
        }
    }

    /// `--art-shots <dir>`: a few of each kind of wall art where the art pass put it.
    static func artShots() {
        guard let dir = arg("--art-shots") else { return }
        guard let (renderer, _) = FrameBench.setUp() else { return }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        for s in DecorArt.spots {
            render(renderer, eye: s.eye, target: s.target, to: "\(dir)/\(s.label).png")
            print("\(s.label).png: eye (\(Int(s.eye.x)), \(Int(s.eye.y)), \(Int(s.eye.z)))")
        }
    }

    static func sectionShots() {
        guard let name = arg("--section-shots"), let dir = arg("--section-shots", after: 2), let si = DecorSections.find(name) else {
            print("usage: --section-shots <1-14 or name> <dir>; sections: \(DecorSections.all.enumerated().map { "\($0.offset + 1) \($0.element.name)" }.joined(separator: ", "))")
            return
        }
        guard let (renderer, map) = FrameBench.setUp() else { return }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let ground = { (x: Float, z: Float) -> Float in map.world.groundHeight(at: float3(x, 600, z)) }
        let bounds = DecorSections.bounds[si]
        var views: [(String, float3, float3)] = []
        // From the air, from two sides.
        let c = bounds.center
        let span = Swift.max(bounds.x1 - bounds.x0, bounds.z1 - bounds.z0)
        let cy = ground(c.x, c.y)
        views.append(("aerial_south", float3(c.x, cy + span * 0.35, c.y + span * 0.6), float3(c.x, cy, c.y)))
        views.append(("aerial_east", float3(c.x + span * 0.6, cy + span * 0.3, c.y), float3(c.x, cy, c.y)))
        // What the section asked to have looked at.
        let ctx = DecorPass.report.indices.contains(si) ? DecorPass.report[si] : nil
        for (i, s) in (ctx?.showcases ?? []).enumerated() {
            views.append((String(format: "show%02d_%@", i + 1, s.label.replacingOccurrences(of: " ", with: "_")), s.eye, s.target))
        }
        // Inside some of its furnished buildings: a big room on the ground floor and one upstairs.
        let furnished = DecorPass.records.filter { $0.section == si && $0.furnished }
        var picked = 0
        for r in furnished.sorted(by: { $0.inner.width * $0.inner.depth > $1.inner.width * $1.inner.depth }) where picked < 4 {
            guard let f = r.floors.indices.randomElement(), let room = r.room(floor: f, part: 0) else { continue }
            let rr = room.rect
            let eye = r.world(rr.a0 + 0.8, rr.b0 + 0.8, room.y + 1.65)
            let target = r.world(rr.a1 - 1, rr.b1 - 1, room.y + 0.9)
            views.append(("inside_\(r.purpose.rawValue)_\(r.id)_floor\(f)", eye, target))
            picked += 1
        }
        if furnished.isEmpty { print("no furnished buildings in this section yet") }
        // Down at street level, somewhere in the section, looking along it.
        var rng = SplitMix(UInt64(si + 1) * 977)
        var street = 0
        for _ in 0..<400 where street < 3 {
            let x = rng.range(bounds.x0, bounds.x1), z = rng.range(bounds.z0, bounds.z1)
            guard DecorSections.index(x, z) == si, let city = map.city, city.groundType(x, z) == .sidewalk || city.groundType(x, z) == .plaza else { continue }
            let a = rng.range(0, 2 * .pi)
            let eye = float3(x, ground(x, z) + 1.7, z)
            views.append(("street\(street + 1)", eye, eye + float3(cos(a) * 20, -1.2, sin(a) * 20)))
            street += 1
        }
        for (name, eye, target) in views {
            render(renderer, eye: eye, target: target, to: "\(dir)/\(name).png")
            print("\(name).png: eye (\(Int(eye.x)), \(Int(eye.y)), \(Int(eye.z))), \(renderer.worldStream?.stats.drawCalls ?? 0) draws")
        }
    }

    // MARK: checks

    /// Whether a person (0.3 m round) can walk from the way into a floor to everything that matters on it.
    struct FloorProblem {
        var building: Int
        var floor: Int
        var what: String
        var at: float3
    }

    static func checkFloors(of r: BuildingRecord, boxes: [CityBox]) -> [FloorProblem] {
        var out: [FloorProblem] = []
        let res: Float = 0.25
        let inner = r.inner
        let na = Int((inner.width / res).rounded(.up)), nb = Int((inner.depth / res).rounded(.up))
        guard na > 2, nb > 2 else { return [] }
        for f in r.floors {
            var blocked = [Bool](repeating: false, count: na * nb)
            for bx in boxes where bx.flags & CityBox.solid != 0 && bx.max.y > f.y + 0.5 && bx.min.y < f.y + 1.7 {
                // The box in the building's frame, grown by the body's radius.
                let lo = r.local(bx.min), hi = r.local(bx.max)
                let a0 = Swift.min(lo.x, hi.x) - 0.28, a1 = Swift.max(lo.x, hi.x) + 0.28
                let b0 = Swift.min(lo.y, hi.y) - 0.28, b1 = Swift.max(lo.y, hi.y) + 0.28
                let i0 = Swift.max(0, Int(((a0 - inner.a0) / res).rounded(.up))), i1 = Swift.min(na - 1, Int(((a1 - inner.a0) / res).rounded(.down)))
                let j0 = Swift.max(0, Int(((b0 - inner.b0) / res).rounded(.up))), j1 = Swift.min(nb - 1, Int(((b1 - inner.b0) / res).rounded(.down)))
                guard i0 <= i1, j0 <= j1 else { continue }
                for j in j0...j1 { for i in i0...i1 { blocked[j * na + i] = true } }
            }
            // The stairs are a way through, whatever their steps look like on this grid.
            if let s = r.stairZone {
                for j in 0..<nb {
                    for i in 0..<na {
                        let a = inner.a0 + (Float(i) + 0.5) * res, b = inner.b0 + (Float(j) + 0.5) * res
                        if s.contains(a, b) { blocked[j * na + i] = false }
                    }
                }
            }
            func cellOf(_ a: Float, _ b: Float) -> Int? {
                let i = Int((a - inner.a0) / res), j = Int((b - inner.b0) / res)
                guard i >= 0, j >= 0, i < na, j < nb else { return nil }
                return j * na + i
            }
            var targets: [(String, Float, Float)] = []
            if f.index == 0 {
                for d in r.doors {
                    let l = r.local(d)
                    // A metre inside the wall, toward the middle.
                    let m = inner.center
                    var a = l.x, b = l.y
                    if abs(a - inner.a0) < 0.6 || abs(a - inner.a1) < 0.6 || a < inner.a0 || a > inner.a1 { a += (m.x - a) > 0 ? 1.0 : -1.0; a = simd_clamp(a, inner.a0 + 0.6, inner.a1 - 0.6) }
                    if abs(b - inner.b0) < 0.6 || abs(b - inner.b1) < 0.6 || b < inner.b0 || b > inner.b1 { b += (m.y - b) > 0 ? 1.0 : -1.0; b = simd_clamp(b, inner.b0 + 0.6, inner.b1 - 0.6) }
                    targets.append(("door", a, b))
                }
            }
            if let s = r.stairZone { targets.append(("stairs", s.center.x, s.center.y)) }
            if let d = f.divider {
                for a in d.doorways {
                    targets.append(("doorway", a, d.b - 0.9))
                    targets.append(("doorway", a, d.b + 0.9))
                }
            }
            for p in f.loot {
                let l = r.local(p)
                targets.append(("loot", l.x, l.y))
            }
            guard let first = targets.first, let start = cellOf(first.1, first.2) else { continue }
            var seen = [Bool](repeating: false, count: na * nb)
            var queue = [start]
            seen[start] = true
            var head = 0
            while head < queue.count {
                let k = queue[head]
                head += 1
                let i = k % na, j = k / na
                for (di, dj) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                    let ni = i + di, nj = j + dj
                    guard ni >= 0, nj >= 0, ni < na, nj < nb else { continue }
                    let nk = nj * na + ni
                    if !seen[nk] && !blocked[nk] {
                        seen[nk] = true
                        queue.append(nk)
                    }
                }
            }
            for t in targets {
                guard let k = cellOf(t.1, t.2) else { continue }
                // Near enough: any free cell within half a metre of it was reached.
                var ok = false
                let i = k % na, j = k / na
                for dj in -2...2 {
                    for di in -2...2 {
                        let ni = i + di, nj = j + dj
                        if ni >= 0, nj >= 0, ni < na, nj < nb, seen[nj * na + ni] { ok = true }
                    }
                }
                if !ok { out.append(FloorProblem(building: r.id, floor: f.index, what: t.0, at: r.world(t.1, t.2, f.y))) }
            }
        }
        return out
    }

    static func check() {
        let only = CommandLine.arguments.count > 2 && !CommandLine.arguments[2].hasPrefix("--") ? DecorSections.find(CommandLine.arguments[2]) : nil
        let t0 = CACurrentMediaTime()
        let map = GameMap(id: RoyaleSim.royaleMap)
        print(String(format: "map built in %.1f s", CACurrentMediaTime() - t0))
        guard let city = map.city else { return }
        // Boxes by 16 m square, to find each building's quickly.
        var grid: [SIMD2<Int32>: [Int32]] = [:]
        for (i, bx) in city.boxes.enumerated() where bx.flags & CityBox.solid != 0 {
            guard bx.max.x - bx.min.x < 80, bx.max.z - bx.min.z < 80 else { continue }
            let a = SIMD2<Int32>(Int32((bx.min.x / 16).rounded(.down)), Int32((bx.min.z / 16).rounded(.down)))
            let c = SIMD2<Int32>(Int32((bx.max.x / 16).rounded(.down)), Int32((bx.max.z / 16).rounded(.down)))
            for z in a.y...c.y { for x in a.x...c.x { grid[SIMD2(x, z), default: []].append(Int32(i)) } }
        }
        var problemsBySection = [[FloorProblem]](repeating: [], count: DecorSections.all.count)
        var floorsChecked = [Int](repeating: 0, count: DecorSections.all.count)
        for r in DecorPass.records where only == nil || r.section == only {
            let fp = r.footprint
            var ids = Set<Int32>()
            let a = SIMD2<Int32>(Int32((fp.x0 / 16).rounded(.down)), Int32((fp.z0 / 16).rounded(.down)))
            let c = SIMD2<Int32>(Int32((fp.x1 / 16).rounded(.down)), Int32((fp.z1 / 16).rounded(.down)))
            for z in a.y...c.y { for x in a.x...c.x { grid[SIMD2(x, z)]?.forEach { ids.insert($0) } } }
            let boxes = ids.map { city.boxes[Int($0)] }.filter { WRect($0.min.x, $0.max.x, $0.min.z, $0.max.z).overlaps(fp) }
            problemsBySection[r.section] += checkFloors(of: r, boxes: boxes)
            floorsChecked[r.section] += r.floors.count
        }
        print("section              buildings furnished  boxes(budget)   props(budget)  loot  floors  blocked")
        for (i, s) in DecorSections.all.enumerated() where only == nil || only == i {
            let rs = DecorPass.records.filter { $0.section == i }
            let ctx = DecorPass.report.indices.contains(i) ? DecorPass.report[i] : nil
            print(String(format: "%2d %@ %6d %8d %8d (%5d) %6d (%4d) %5d %7d %7d", i + 1, s.name.padding(toLength: 18, withPad: " ", startingAt: 0) as NSString, rs.count, rs.filter(\.furnished).count,
                         ctx?.boxesAdded ?? 0, DecorContext.boxBudget, ctx?.propsAdded ?? 0, DecorContext.propBudget, ctx?.lootAdded ?? 0,
                         floorsChecked[i], problemsBySection[i].count))
            for p in problemsBySection[i].prefix(12) {
                print(String(format: "     building %d floor %d: %@ can't be reached, at (%.1f, %.1f, %.1f)", p.building, p.floor, p.what, p.at.x, p.at.y, p.at.z))
            }
            let over = (ctx?.boxesAdded ?? 0) > DecorContext.boxBudget || (ctx?.propsAdded ?? 0) > DecorContext.propBudget
            if over { print("     OVER BUDGET") }
        }
        // Without any decorating, the same floors have problems of their own (the map's, not the decorators'):
        // compare against SLIPSTREAM_NODECOR=1.
        if let seconds = arg("--bots").flatMap(Float.init) {
            botMatch(map: map, seconds: seconds, only: only)
        }
    }

    /// A bot match on the decorated map: where they got stuck, by section.
    static func botMatch(map: GameMap, seconds: Float, only: Int?) {
        // One match is chaotic (a box moved changes every fight after it), so several seeds are summed.
        let seeds = arg("--seeds").flatMap(Int.init) ?? 1
        var bySection = [Int](repeating: 0, count: DecorSections.all.count)
        var totals: [SIMD2<Int32>: Int] = [:]
        var trips = 0, gaveUp = 0, alive = 0, time: Float = 0
        for seed in 0..<seeds {
            let game = Game(map: map)
            game.playerAutopilot = true
            simRandom.state = 12345 &+ UInt64(seed) &* 7919
            game.setupRoyale(player: CharacterRoster.fallback, squads: 12, size: 3, seed: UInt64(5 + seed))
            guard let r = game.royale else { return }
            while r.phase != .ended && r.time < seconds { game.update(dt: 1 / 60, playerCmd: nil) }
            for (k, n) in game.statsStuckPlaces { totals[k, default: 0] += n }
            trips += r.statsLootTrips; gaveUp += r.statsLootGiveUps
            alive += game.soldiers.filter(\.alive).count; time += r.time
        }
        var places = [[(SIMD2<Int32>, Int)]](repeating: [], count: DecorSections.all.count)
        for (k, n) in totals {
            let s = DecorSections.index(Float(k.x), Float(k.y))
            bySection[s] += n
            places[s].append((k, n))
        }
        print(String(format: "bots: %d match(es), %.0f s, %d alive, %d loot trips, %d given up, stuck events by section:", seeds, time, alive, trips, gaveUp))
        let near = CommandLine.arguments.contains("--near")
        for (i, s) in DecorSections.all.enumerated() where (only == nil || only == i) && bySection[i] > 0 {
            let top = places[i].sorted { $0.1 > $1.1 }.prefix(5)
            let worst = top.map { "(\($0.0.x), \($0.0.y)) x\($0.1)" }.joined(separator: ", ")
            print(String(format: "  %2d %@ %4d   %@", i + 1, s.name.padding(toLength: 18, withPad: " ", startingAt: 0) as NSString, bySection[i], worst))
            guard near, let city = map.city else { continue }
            // What decoration stands within 1.5 m of each worst spot.
            for (k, _) in top {
                let x = Float(k.x), z = Float(k.y)
                var found: [String] = []
                for j in DecorPass.decorBoxes {
                    let bx = city.boxes[j]
                    guard bx.flags & CityBox.solid != 0, bx.min.x < x + 1.5, bx.max.x > x - 1.5, bx.min.z < z + 1.5, bx.max.z > z - 1.5 else { continue }
                    found.append(String(format: "%@ %.1fx%.1fx%.1f y%.1f", "\(bx.mat)", bx.max.x - bx.min.x, bx.max.y - bx.min.y, bx.max.z - bx.min.z, bx.min.y))
                }
                print("       (\(k.x), \(k.y)): " + (found.isEmpty ? "no decoration" : found.prefix(4).joined(separator: "; ") + (found.count > 4 ? " +\(found.count - 4)" : "")))
            }
        }
    }
}
