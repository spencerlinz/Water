import Foundation
import simd

/// `--edge-test [--map <id>]`: where the game's idea of the edge of a building or a tree and the picture part ways, on a
/// big map (Austin unless asked). Windowless; exits non-zero when a check fails.
///
/// - Walls: soldiers sprint along the faces of the city's buildings pressing into them, and every dead stop is counted
///   and named by what stopped it, how far it stands out from the face and how high it is.
/// - Corners: soldiers run past a building's corner clipping it by a few centimetres up to 30 cm. A body that only
///   clips a corner should glance off it, not stop dead.
/// - Trunks: soldiers run straight at trees and just past them, and where they stop is set against the bark as drawn
///   (`TreeTrunks`): how much air is left in front of it, or how far into it they got.
/// - Shots and sight: rays at and just beside the trunks, and grazing building corners: what bullets strike
///   (`World.shotCast`), what bots see by and grenades bounce off (the collision, `World.raycast`), against what is drawn.
enum EdgeTest {
    // MARK: what is measured

    /// A dead stop on a run: where, against what.
    struct Stop {
        var at: float3
        /// Facing along the run and out of the face, for pictures.
        var along: float3
        var out: float3
        var what: String
        /// How far what stopped them stands out from the face they were sliding along.
        var proud: Float
        /// How far above the feet its top is.
        var top: Float
        /// The box itself.
        var box: AABB
        /// Which way the run was headed (its yaw), to run it again.
        var yaw: Float = 0
    }

    struct Walls {
        var runs = 0
        var metres: Float = 0
        var seconds: Float = 0
        /// Stopped by something that stands out from the face no more than `ledge`: a sill, a pipe, a seam.
        var snags: [Stop] = []
        /// Stopped by something bigger in the way: a bench, a car, a stair.
        var obstacles: [Stop] = []
        var stuck = 0
        var wentIn = 0
        /// Seconds spent below half the speed the run had where nothing was in the way.
        var slowSeconds: Float = 0
    }

    struct Corners {
        /// By how far the corner is clipped: runs and how many got past.
        var runs: [Float: Int] = [:]
        var passed: [Float: Int] = [:]
        var stops: [Stop] = []
        var lostSpeed: [Float: Float] = [:]
    }

    /// One run at or past a tree.
    struct TrunkRun {
        var tree: Int
        var at: float3
        /// Air between the body and the drawn bark when it stopped (negative: how far into the bark).
        var gap: Float
    }

    struct Trunks {
        var trees = 0
        var head: [TrunkRun] = []
        /// Runs past a trunk whose path clears the bark by 4 cm: stopped anyway (by air).
        var clearRuns = 0
        var clearStopped: [TrunkRun] = []
        /// Runs that clip the bark by 4 cm: got past (glancing off), or stopped.
        var clipRuns = 0
        var clipPassed = 0
        var bySpecies: [String: (runs: Int, gapSum: Float, air: Int, into: Int)] = [:]
    }

    struct Rays {
        var rays = 0
        var agree = 0
        /// What bullets strike stops short of what is drawn (or where nothing is), or goes on through it.
        var shotAir = 0
        var shotThrough = 0
        /// The same for the collision, which is what bots see by and grenades bounce off.
        var sightAir = 0
        var sightThrough = 0
        /// Hits where both meet something within 10 cm but the faces met turn more than 35 degrees apart: a grenade
        /// bounces off the wrong way.
        var bounceWrong = 0
        var bounceBoth = 0
        var examples: [(from: float3, to: float3, what: String)] = []
        /// Bullets through drawn bark: where, which tree.
        var throughAt: [(from: float3, dir: float3, drawn: Float, tree: Int)] = []
    }

    static let ledge: Float = 0.35
    static let clips: [Float] = [0.05, 0.10, 0.15, 0.20, 0.30]

    // MARK: running it

    static func run() -> Bool {
        let id = RoyaleSim.arg("--map").flatMap(MapID.init(rawValue:)) ?? .austin
        let t0 = Date()
        let map = GameMap(id: id)
        guard map.city != nil else {
            print("\(id.title) has no city: the edge test is for the big maps")
            return false
        }
        waitForShots(map)
        let game = Game(map: map)
        quiet(game)
        print(String(format: "%@ loaded in %.1f s: %d solids", id.title, Date().timeIntervalSince(t0), map.world.solids.count))
        if let city = map.city {
            let trunked = city.trees.filter { TreeSpecies(rawValue: $0.kind)?.trunk != nil }
            let posts = trunked.filter { TreeTrunks.boxes($0) == nil }.count
            print("trees whose drawn trunk wasn't found, left on the species' post: \(posts) of \(trunked.count)")
        }

        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String) {
            print("\(ok ? "PASS" : "FAIL")  \(name)  \(detail)")
            if !ok { failures += 1 }
        }
        func f(_ v: Float, _ d: Int = 2) -> String { String(format: "%.\(d)f", v) }
        func pct(_ a: Int, _ b: Int) -> String { String(format: "%.1f%%", 100 * Double(a) / Double(Swift.max(b, 1))) }

        let t1 = Date()
        let w = walls(game, faces: 1400)
        print(String(format: "\n== Walls: %d runs pressing along building faces, %.0f m in %.0f s (sim), tested in %.1f s ==", w.runs, w.metres, w.seconds,
                     Date().timeIntervalSince(t1)))
        let per100 = 100 / Swift.max(w.metres, 1)
        print("  dead stops on a ledge, sill, pipe or seam (standing out \(f(ledge)) m or less): \(w.snags.count), \(f(Float(w.snags.count) * per100)) per 100 m")
        print("  dead stops on something bigger in the way: \(w.obstacles.count), \(f(Float(w.obstacles.count) * per100)) per 100 m")
        print("  runs that never got to the end: \(w.stuck); into a doorway or opening: \(w.wentIn)")
        print("  seconds below half speed: \(f(w.slowSeconds, 1)) (\(f(w.slowSeconds / Swift.max(w.seconds, 1) * 100, 1))% of the time)")
        describe(w.snags, title: "what the snags were")

        let t2 = Date()
        let c = corners(game, buildings: 500)
        print(String(format: "\n== Corners: running past a building's corner, clipping it (tested in %.1f s) ==", Date().timeIntervalSince(t2)))
        for clip in clips {
            let n = c.runs[clip] ?? 0, p = c.passed[clip] ?? 0
            print("  clipped by \(f(clip)) m: \(p) of \(n) got past (\(pct(p, n))), speed kept going round \(f((c.lostSpeed[clip] ?? 0) / Float(Swift.max(p, 1)) * 100, 0))%")
        }
        describe(c.stops, title: "what stopped them")

        let t3 = Date()
        let tr = trunks(game, perSpecies: 120)
        print(String(format: "\n== Trunks: %d trees, set against the bark as drawn (tested in %.1f s) ==", tr.trees, Date().timeIntervalSince(t3)))
        let gaps = tr.head.map(\.gap).sorted()
        let air = tr.head.filter { $0.gap > 0.08 }.count, into = tr.head.filter { $0.gap < -0.05 }.count
        if !gaps.isEmpty {
            print("  running straight at a trunk, \(gaps.count) runs: air left in front of the bark p50 \(f(gaps[gaps.count / 2])) m, p90 \(f(gaps[gaps.count * 9 / 10])) m, most \(f(gaps.last!)) m")
            print("  stopped with more than 8 cm of air: \(air) (\(pct(air, gaps.count))); into the bark more than 5 cm: \(into) (\(pct(into, gaps.count)))")
        }
        for (k, v) in tr.bySpecies.sorted(by: { $0.key < $1.key }) {
            print("    \(k): \(v.runs) runs, mean air \(f(v.gapSum / Float(Swift.max(v.runs, 1)))) m, stopped by air \(pct(v.air, v.runs)), into the bark \(pct(v.into, v.runs))")
        }
        print("  running past a trunk 4 cm clear of the bark: \(tr.clearStopped.count) of \(tr.clearRuns) stopped by air (\(pct(tr.clearStopped.count, tr.clearRuns)))")
        print("  running past a trunk clipping the bark by 4 cm: \(tr.clipPassed) of \(tr.clipRuns) glanced off and got past (\(pct(tr.clipPassed, tr.clipRuns)))")

        let t4 = Date()
        let trays = trunkRays(map, perSpecies: 120)
        print(String(format: "\n== Shots and sight at trunks: %d rays at and beside the bark (tested in %.1f s) ==", trays.rays, Date().timeIntervalSince(t4)))
        print("  the shot scene (bullets and rockets; now grenades, bots' sight and blasts too): stopped by air \(trays.shotAir) (\(pct(trays.shotAir, trays.rays))), through drawn bark \(trays.shotThrough) (\(pct(trays.shotThrough, trays.rays)))")
        print("  the collision (bodies; before, grenades, bots' sight and blasts as well): stopped by air \(trays.sightAir) (\(pct(trays.sightAir, trays.rays))), through drawn bark \(trays.sightThrough) (\(pct(trays.sightThrough, trays.rays)))")
        print("  off the collision, a grenade would bounce off the wrong face: \(trays.bounceWrong) of \(trays.bounceBoth) hits (\(pct(trays.bounceWrong, trays.bounceBoth)))")
        for e in trays.throughAt.prefix(6) {
            let shot = map.world.shotCast(origin: e.from, dir: e.dir, maxT: e.drawn + 3)
            let at = e.from + e.dir * e.drawn
            let model = map.city.flatMap { TreeTrunks.model($0.trees[e.tree]) } ?? "?"
            print(String(format: "    a bullet through the bark at (%.2f, %.2f, %.2f), %.2f m along: it meets something at %.2f m (tree %d, ", at.x, at.y, at.z,
                         e.drawn, shot?.t ?? -1, e.tree) + model + ")")
        }

        let t5 = Date()
        let crays = cornerRays(map, buildings: 400)
        print(String(format: "\n== Shots and sight grazing building corners: %d rays (tested in %.1f s) ==", crays.rays, Date().timeIntervalSince(t5)))
        print("  the collision against what is drawn (which bullets strike): stopped by air \(crays.sightAir) (\(pct(crays.sightAir, crays.rays))), through something drawn \(crays.sightThrough) (\(pct(crays.sightThrough, crays.rays)))")
        print("  off the collision, a grenade would bounce off the wrong face: \(crays.bounceWrong) of \(crays.bounceBoth) hits (\(pct(crays.bounceWrong, crays.bounceBoth)))")
        if let scene = map.world.shots {
            let t6 = Date()
            let r = ShotReport.compare(map, scene, count: 20000, build: 0)
            let kinds = Dictionary(grouping: r.walls, by: \.what).map { ($0.key, $0.value.count) }.sorted { $0.1 > $1.1 }
            print(String(format: "  all over the map, %d rays from where people stand, the collision against what is drawn: stopped by air %.2f%%, through something drawn %.2f%% (tested in %.1f s)",
                         r.rays, 100 * Double(r.walls.count) / Double(Swift.max(r.rays, 1)), 100 * Double(r.through.count) / Double(Swift.max(r.rays, 1)),
                         Date().timeIntervalSince(t6)))
            print("    blocked by: " + kinds.prefix(6).map { "\($0.0) \($0.1)" }.joined(separator: ", "))
            print(String(format: "    a ray costs %.1f us on the collision, %.1f us on what is drawn", r.collisionMicros, r.drawnMicros))
        }

        // Parked cars with collision just over their roofs that isn't theirs (`--feature-test` counts them).
        let cars = carsUnder(map)
        if !cars.isEmpty {
            print("\n== Parked cars with collision 20 to 30 cm over their roof: \(cars.count) ==")
            let names = ["box", "city box", "facade trim", "city prop", "tree", "beam"]
            for c in cars.prefix(6) {
                let what = c.tags.map { Int($0) < names.count ? names[Int($0)] : "solid" }.joined(separator: ", ")
                var line = String(format: "  at (%.1f, %.1f, %.1f): ", c.at.x, c.at.y, c.at.z) + what
                // The trees by it: which, how far, and how far their trunks reach.
                for t in map.city?.trees ?? [] where length(float2(t.position.x - c.at.x, t.position.z - c.at.z)) < 4 {
                    var reach: Float = 0
                    for o in TreeTrunks.footprint(t, ground: { map.city!.heightAt($0, $1) }) { for q in o.outline { reach = Swift.max(reach, length(q - float2(t.position.x, t.position.z))) } }
                    let model = ((TreeTrunks.model(t) ?? "?") as NSString).lastPathComponent
                    line += String(format: "; %@ %.1f m off, its trunk reaching %.2f m", model, length(float2(t.position.x - c.at.x, t.position.z - c.at.z)), reach)
                }
                print(line)
            }
        }

        print("\n== Checks ==")
        let snagRate = Float(w.snags.count) * per100
        check("sliding along walls: dead stops on ledges, sills, pipes and seams", snagRate < 0.5, "\(f(snagRate)) per 100 m")
        check("runs along walls get to the end", w.stuck * 50 <= w.runs, "\(w.stuck) of \(w.runs) stuck")
        let small = clips.filter { $0 <= 0.15 }
        let smallRuns = small.reduce(0) { $0 + (c.runs[$1] ?? 0) }, smallPassed = small.reduce(0) { $0 + (c.passed[$1] ?? 0) }
        check("clipping a corner by 15 cm or less glances off it", smallPassed * 100 >= smallRuns * 95, "\(smallPassed) of \(smallRuns)")
        let p90 = gaps.isEmpty ? 0 : gaps[gaps.count * 9 / 10]
        check("trunks: no more than a few centimetres of air in front of the bark", p90 <= 0.08, "p90 \(f(p90)) m")
        check("trunks: nobody runs into the bark", into * 100 <= Swift.max(gaps.count, 1), "\(into) of \(gaps.count) more than 5 cm in")
        check("trunks: running past clear of the bark isn't stopped by air", tr.clearStopped.count * 50 <= Swift.max(tr.clearRuns, 1), "\(tr.clearStopped.count) of \(tr.clearRuns)")
        check("bullets meet the bark as drawn", (trays.shotAir + trays.shotThrough) * 100 <= Swift.max(trays.rays, 1), "\(trays.shotAir + trays.shotThrough) of \(trays.rays) rays disagree")
        print(failures == 0 ? "\nAll edge checks passed." : "\n\(failures) edge check(s) failed.")
        return failures == 0
    }

    /// The parked cars `LeakReport.walledCars` finds collision over (20 to 30 cm above the roof, nothing of the car
    /// drawn near it): where, and what that collision is part of (`SolidTag`).
    static func carsUnder(_ map: GameMap) -> [(at: float3, tags: [UInt8])] {
        guard let city = map.city else { return [] }
        let world = map.world
        let low = ["veh_sedan", "veh_hatchback", "veh_taxi", "veh_police", "veh_sports"]
        var out: [(at: float3, tags: [UInt8])] = []
        for i in city.props.indices {
            let name = city.propModels[Int(city.props[i].model)]
            guard low.contains(where: { name.hasPrefix($0) }), let d = city.drawnProp(i) else { continue }
            var columns = 0, blocked = 0
            var tags = Set<UInt8>()
            var x = d.bounds.min.x + 0.1
            while x < d.bounds.max.x {
                var z = d.bounds.min.z + 0.1
                while z < d.bounds.max.z {
                    var y = d.bounds.max.y + 0.05
                    while y > d.bounds.min.y && !d.inside(float3(x, y, z)) { y -= 0.04 }
                    if y > d.bounds.min.y + 0.3 {
                        columns += 1
                        let probe = AABB(min: float3(x - 0.02, y + 0.2, z - 0.02), max: float3(x + 0.02, y + 0.3, z + 0.02))
                        if world.overlaps(probe) && !d.inside(float3(x, y + 0.25, z)) {
                            blocked += 1
                            world.eachSolidIndex(x0: probe.min.x, x1: probe.max.x, z0: probe.min.z, z1: probe.max.z) { k in
                                if world.solids[k].overlaps(probe) { tags.insert(world.solidTags[k]) }
                            }
                        }
                    }
                    z += 0.2
                }
                x += 0.2
            }
            if columns > 0 && blocked * 10 > columns { out.append((city.props[i].position, tags.sorted())) }
        }
        return out
    }

    /// The shot scene of a big map is built in the background: wait for it.
    static func waitForShots(_ map: GameMap) {
        var waited: Double = 0
        while map.world.shots == nil && waited < 180 {
            Thread.sleep(forTimeInterval: 0.05)
            waited += 0.05
        }
    }

    /// Everyone but the player out of the way and still.
    static func quiet(_ game: Game) {
        for s in game.soldiers where !s.isPlayer {
            s.brain = nil
            s.alive = false
            s.pos = float3(0, -500, 0)
        }
    }

    static func describe(_ stops: [Stop], title: String) {
        guard !stops.isEmpty else { return }
        let kinds = Dictionary(grouping: stops, by: \.what).map { ($0.key, $0.value.count) }.sorted { $0.1 > $1.1 }
        print("  \(title): " + kinds.prefix(8).map { "\($0.0) \($0.1)" }.joined(separator: ", "))
        var proud: [String] = []
        let bands: [(Float, Float)] = [(-1, 0.02), (0.02, 0.08), (0.08, 0.15), (0.15, 0.35), (0.35, 100)]
        for (lo, hi) in bands {
            let n = stops.filter { $0.proud > lo && $0.proud <= hi }.count
            let label: String = hi > 50 ? String(format: "over %.2f m", lo) : String(format: "to %.2f m", hi)
            proud.append(label + " \(n)")
        }
        print("    standing out from the face: " + proud.joined(separator: ", "))
        let low = stops.filter { $0.top <= Move.stepHeight + 0.15 }.count
        print("    low enough to step onto or nearly (top within \(String(format: "%.2f", Move.stepHeight + 0.15)) m of the feet): \(low)")
    }

    // MARK: walls

    /// A building's face: where it is (its outside, as the collision has it), which way it runs, and how long it is.
    struct Face {
        var building: Int
        /// The corner it starts from at ground level, the way along it and the way out of it.
        var start: float3
        var along: float3
        var out: float3
        var length: Float
        /// How far out the face stands, along `out` (as the collision has it, the furthest out at body height).
        var face: Float
        var ground: Float
    }

    /// Every outside face of the buildings, every `every`th building, sorted so the same faces come up every time.
    static func faces(_ world: World, limit: Int) -> [Face] {
        let records = DecorPass.records.sorted { $0.id < $1.id }
        guard !records.isEmpty else { return [] }
        let every = Swift.max(1, records.count * 4 / Swift.max(limit, 1))
        var out: [Face] = []
        for (k, r) in records.enumerated() where k % every == 0 {
            let s = r.spec
            let sides: [(float3, float3, float3, Float)] = [
                (float3(s.x0, 0, s.z0), float3(1, 0, 0), float3(0, 0, -1), s.x1 - s.x0),
                (float3(s.x0, 0, s.z1), float3(1, 0, 0), float3(0, 0, 1), s.x1 - s.x0),
                (float3(s.x0, 0, s.z0), float3(0, 0, 1), float3(-1, 0, 0), s.z1 - s.z0),
                (float3(s.x1, 0, s.z0), float3(0, 0, 1), float3(1, 0, 0), s.z1 - s.z0),
            ]
            for (start, along, outward, length) in sides where length > 3 {
                guard let f = face(world, r, start: start, along: along, out: outward, length: length) else { continue }
                out.append(f)
            }
        }
        return out
    }

    /// Where a building's side is, as the collision has it: rays in at body height from outside, a metre in from each
    /// end and in the middle; the furthest out of what they meet. Nil if any finds nothing within three metres of where
    /// the building says its side is (an arcade, an open front).
    static func face(_ world: World, _ r: BuildingRecord, start: float3, along: float3, out: float3, length: Float) -> Face? {
        let base = r.base
        var best = -Float.greatestFiniteMagnitude
        let at = dot(start, out)
        for a in [Float(1), length * 0.5, length - 1] {
            for h in [Float(0.6), 1.4] {
                let p = start + along * a + out * 3 + float3(0, base + h, 0)
                guard let hit = world.raycast(origin: p, dir: -out, maxT: 6) else { return nil }
                let f = dot(hit.position, out)
                guard abs(f - at) < 3 else { return nil }
                best = Swift.max(best, f)
            }
        }
        let mid = start + along * (length * 0.5) + out * (best - at + 0.9)
        let ground = world.groundHeight(at: float3(mid.x, base + 1.2, mid.z), radius: 0.3)
        guard abs(ground - base) < 1.5 else { return nil }
        return Face(building: r.id, start: start, along: along, out: out, length: length, face: best, ground: ground)
    }

    /// What is in the way of a body ahead of it (`along`): the nearest box it would meet, how far it stands out from the
    /// face, and how high its top is above the feet.
    static func blocker(_ world: World, _ s: Soldier, along: float3, out: float3, face: Float) -> (what: String, proud: Float, top: Float, box: AABB)? {
        let b = s.box
        let reach: Float = 0.08
        // Ahead of the body, and in its way: not what it is only touching beside it (the wall it slides along) or
        // standing on.
        let side = float3(abs(out.x), 0, abs(out.z)) * 0.003
        var probe = b
        probe.min = probe.min + simd_min(along * reach, .zero) + side + float3(0, 0.03, 0)
        probe.max = probe.max + simd_max(along * reach, .zero) - side
        let front = along.x + along.z > 0 ? dot(b.max, along) : -dot(b.min, along)
        var best: (Float, Int)?
        world.eachSolidIndex(x0: probe.min.x, x1: probe.max.x, z0: probe.min.z, z1: probe.max.z) { i in
            let o = world.solids[i]
            guard o.overlaps(probe) else { return }
            // How far ahead of the body's leading face it starts.
            let start = along.x + along.z > 0 ? dot(o.min, along) : -dot(o.max, along)
            let ahead = start - front
            guard ahead > -0.02 else { return }
            if best == nil || ahead < best!.0 { best = (ahead, i) }
        }
        guard let found = best else { return nil }
        let i = found.1
        let o = world.solids[i]
        let outer = out.x + out.z > 0 ? dot(o.max, out) : dot(o.min, out)
        let names = ["box", "city box", "facade trim", "city prop", "tree", "beam"]
        let tag = Int(world.solidTags[i])
        let size = o.max - o.min
        let name: String = tag < names.count ? names[tag] : "solid"
        let what = name + String(format: " %.2fx%.2fx%.2f", size.x, size.y, size.z)
        return (what, outer - face, o.max.y - s.pos.y, o)
    }

    static func walls(_ game: Game, faces limit: Int) -> Walls {
        let world = game.world
        let rig = MoveTest.Rig(game: game, dt: 1 / 60)
        var result = Walls()
        let list = faces(world, limit: limit)
        for f in list {
            for angle in [Float(10), 35] {
                let a = angle * .pi / 180
                let dir = f.along * cos(a) - f.out * sin(a)
                let yaw = atan2(-dir.x, -dir.z)
                let from: Float = 0.8, to = f.length - 0.8
                guard to - from > 1.5 else { continue }
                let at0 = dot(f.start, f.out)
                var p = f.start + f.along * from + f.out * (f.face - at0 + 0.9)
                p.y = f.ground
                rig.place(p + float3(0, 0.3, 0), yaw: yaw)
                guard abs(rig.s.pos.y - f.ground) < 0.6, !world.overlaps(rig.s.box) else { continue }
                result.runs += 1
                var speeds: [Float] = []
                var stopped = false
                var slowFor: Float = 0
                var lastAlong = dot(rig.s.pos, f.along)
                var ended = false
                var time: Float = 0
                var pending: [Stop] = []
                let limitTime = (to - from) / 3 + 3
                rig.run(limitTime, until: {
                    let along = dot(rig.s.pos, f.along)
                    let speed = (along - lastAlong) * 60
                    lastAlong = along
                    time += 1 / 60
                    speeds.append(speed)
                    let out = dot(rig.s.pos, f.out) - f.face
                    if out < 0.05 {
                        result.wentIn += 1
                        ended = true
                        return true
                    }
                    if along - dot(f.start, f.along) >= to { return true }
                    // A dead stop: once up to speed, the body barely moving along the face for a fifth of a second (a
                    // moment's slowing as it glances round something is not one).
                    slowFor = speed < 0.8 ? slowFor + 1 / 60 : 0
                    if time > 0.6 && slowFor >= 0.2 && !stopped {
                        stopped = true
                        if let b = blocker(world, rig.s, along: f.along, out: f.out, face: f.face) {
                            pending.append(Stop(at: rig.s.pos, along: f.along, out: f.out, what: b.what, proud: b.proud, top: b.top, box: b.box, yaw: yaw))
                        } else {
                            // Nothing solid ahead: a bank too steep to walk up, or a stop the probe can't name.
                            let p = rig.s.pos
                            let bank = world.terrain.map { !$0.walkable(from: p, to: p + f.along * 0.2) } ?? false
                            pending.append(Stop(at: p, along: f.along, out: f.out, what: bank ? "the ground, too steep" : "nothing found", proud: bank ? 1 : 0,
                                                top: 0, box: rig.s.box, yaw: yaw))
                        }
                    } else if speed > 2.5 {
                        stopped = false
                    }
                    return false
                }) { _ in MoveTest.command(yaw: yaw, forward: 1, sprint: true) }
                let got = dot(rig.s.pos - f.start, f.along) - from
                result.metres += Swift.max(got, 0)
                result.seconds += time
                if !ended && dot(rig.s.pos - f.start, f.along) < to - 0.3 {
                    result.stuck += 1
                    let what = pending.last.map { String(format: "%@, %.2f m out, top %.2f m", $0.what, $0.proud, $0.top - $0.at.y) } ?? "no stop"
                    print(String(format: "  stuck at (%.1f, %.1f, %.1f): ", rig.s.pos.x, rig.s.pos.y, rig.s.pos.z) + what)
                }
                let sorted = speeds.sorted()
                let free = sorted.isEmpty ? 0 : sorted[sorted.count * 9 / 10]
                if free > 1 { result.slowSeconds += Float(speeds.dropFirst(36).filter { $0 < free * 0.5 }.count) / 60 }
                for st in pending {
                    if st.proud <= ledge { result.snags.append(st) } else { result.obstacles.append(st) }
                }
            }
        }
        return result
    }

    // MARK: corners

    static func corners(_ game: Game, buildings limit: Int) -> Corners {
        let world = game.world
        let rig = MoveTest.Rig(game: game, dt: 1 / 60)
        var result = Corners()
        let list = faces(world, limit: limit)
        for f in list {
            // Coming up to the face's first corner from beyond it, along the face, and running on along it.
            let at0 = dot(f.start, f.out)
            let yaw = atan2(-f.along.x, -f.along.z)
            for clip in clips {
                var p = f.start - f.along * 3.2 + f.out * (f.face - at0 + Body.halfWidth - clip)
                p.y = f.ground
                rig.place(p + float3(0, 0.3, 0), yaw: yaw)
                guard abs(rig.s.pos.y - f.ground) < 0.6, !world.overlaps(rig.s.box) else { continue }
                // Nothing else in the way up to the corner: a free run there first.
                var reached = false
                rig.run(1.2, until: {
                    reached = dot(rig.s.pos - f.start, f.along) > -1.0
                    return reached
                }) { _ in MoveTest.command(yaw: yaw, forward: 1, sprint: true) }
                guard reached else { continue }
                let before = rig.speed
                result.runs[clip, default: 0] += 1
                var slowest = before
                var passed = false
                var stop: Stop?
                rig.run(1.5, until: {
                    slowest = Swift.min(slowest, rig.speed)
                    if dot(rig.s.pos - f.start, f.along) > 1.2 {
                        passed = true
                        return true
                    }
                    if rig.speed < 0.5 && stop == nil {
                        if let b = blocker(world, rig.s, along: f.along, out: f.out, face: f.face) {
                            stop = Stop(at: rig.s.pos, along: f.along, out: f.out, what: b.what, proud: b.proud, top: b.top, box: b.box, yaw: yaw)
                        }
                    }
                    return false
                }) { _ in MoveTest.command(yaw: yaw, forward: 1, sprint: true) }
                if passed {
                    result.passed[clip, default: 0] += 1
                    result.lostSpeed[clip, default: 0] += before > 1 ? slowest / before : 1
                } else if let s = stop {
                    result.stops.append(s)
                }
            }
        }
        return result
    }

    // MARK: trunks

    /// The trees to try: up to `perSpecies` of each kind with a trunk, spread over the map, the same every time.
    static func sampleTrees(_ city: CityModel, perSpecies: Int) -> [Int] {
        var bySpecies: [UInt8: [Int]] = [:]
        for (i, t) in city.trees.enumerated() where TreeSpecies(rawValue: t.kind)?.trunk != nil {
            bySpecies[t.kind, default: []].append(i)
        }
        var out: [Int] = []
        for kind in bySpecies.keys.sorted() {
            let list = bySpecies[kind]!
            let every = Swift.max(1, list.count / Swift.max(perSpecies, 1))
            for (k, i) in list.enumerated() where k % every == 0 && k / every < perSpecies { out.append(i) }
        }
        return out
    }

    /// Every tree's neighbours within `range`, by where they stand: for telling which tree something belongs to.
    final class Neighbours {
        let city: CityModel
        let range: Float
        var cells: [SIMD2<Int32>: [Int]] = [:]

        init(_ city: CityModel, range: Float = 8) {
            self.city = city
            self.range = range
            for (i, t) in city.trees.enumerated() { cells[key(t.position.x, t.position.z), default: []].append(i) }
        }

        func key(_ x: Float, _ z: Float) -> SIMD2<Int32> { SIMD2(Int32((x / range).rounded(.down)), Int32((z / range).rounded(.down))) }

        /// The trees standing within `range` of tree `i`, but not it.
        func near(_ i: Int) -> [float2] {
            let p = city.trees[i].position
            let k = key(p.x, p.z)
            var out: [float2] = []
            for dx in Int32(-1)...Int32(1) {
                for dz in Int32(-1)...Int32(1) {
                    for j in cells[k &+ SIMD2(dx, dz)] ?? [] where j != i {
                        let q = city.trees[j].position
                        if length(float2(q.x - p.x, q.z - p.z)) <= range { out.append(float2(q.x, q.z)) }
                    }
                }
            }
            return out
        }
    }

    /// Whether a point is this tree's rather than a neighbour's: nearer its middle than any other's.
    static func ours(_ q: float2, _ c: float2, _ others: [float2]) -> Bool {
        let d = length(q - c)
        return !others.contains { length(q - $0) < d }
    }

    /// What stopped a body (its box) at a tree: true when it is up against this tree's trunk, false when against
    /// another's or something else, nil when against nothing.
    static func stoppedBy(_ world: World, _ body: AABB, _ c: float2, _ others: [float2]) -> Bool? {
        let probe = AABB(min: body.min + float3(-0.04, 0.05, -0.04), max: body.max + float3(0.04, 0, 0.04))
        var any = false, mine = false
        world.eachSolidIndex(x0: probe.min.x, x1: probe.max.x, z0: probe.min.z, z1: probe.max.z) { i in
            let o = world.solids[i]
            guard o.overlaps(probe) else { return }
            any = true
            if world.solidTags[i] == SolidTag.tree && ours(float2(o.center.x, o.center.z), c, others) { mine = true }
        }
        return any ? mine : nil
    }

    /// How far apart a body's footprint (centred on `p`) and a convex outline are: the most they are apart along any of
    /// their sides' directions. Negative when they overlap: by how much, along the shallowest way out.
    static func separation(_ p: float3, _ half: Float, _ outline: [float2]) -> Float {
        var axes: [float2] = [float2(1, 0), float2(0, 1)]
        for i in outline.indices {
            let e = outline[(i + 1) % outline.count] - outline[i]
            let l = length(e)
            if l > 1e-5 { axes.append(float2(-e.y, e.x) / l) }
        }
        let corners = [float2(p.x - half, p.z - half), float2(p.x + half, p.z - half), float2(p.x + half, p.z + half), float2(p.x - half, p.z + half)]
        var best = -Float.greatestFiniteMagnitude
        for n in axes {
            var a0 = Float.greatestFiniteMagnitude, a1 = -Float.greatestFiniteMagnitude
            for q in outline {
                a0 = Swift.min(a0, dot(q, n))
                a1 = Swift.max(a1, dot(q, n))
            }
            var b0 = Float.greatestFiniteMagnitude, b1 = -Float.greatestFiniteMagnitude
            for q in corners {
                b0 = Swift.min(b0, dot(q, n))
                b1 = Swift.max(b1, dot(q, n))
            }
            best = Swift.max(best, Swift.max(a0 - b1, b0 - a1))
        }
        return best
    }

    static func nearestBark(_ p: float3, _ outlines: [[float2]]) -> Float {
        var best = Float.greatestFiniteMagnitude
        for o in outlines { best = Swift.min(best, separation(p, Body.halfWidth, o)) }
        return best
    }

    static func trunks(_ game: Game, perSpecies: Int) -> Trunks {
        let world = game.world
        guard let city = game.map.city else { return Trunks() }
        let rig = MoveTest.Rig(game: game, dt: 1 / 60)
        var result = Trunks()
        let neighbours = Neighbours(city)
        for ti in sampleTrees(city, perSpecies: perSpecies) {
            let t = city.trees[ti]
            let outlines = TreeTrunks.footprint(t, ground: { city.heightAt($0, $1) }).map(\.outline)
            guard !outlines.isEmpty, let kind = TreeSpecies(rawValue: t.kind) else { continue }
            let others = neighbours.near(ti)
            let c = float2(t.position.x, t.position.z)
            var reach: Float = 0
            for o in outlines { for q in o { reach = Swift.max(reach, length(q - c)) } }
            result.trees += 1
            for k in 0..<16 {
                let a = Float(k) * .pi / 8 + 0.13
                let d = float3(cos(a), 0, sin(a))
                let side = float3(-d.z, 0, d.x)
                let yaw = atan2(-d.x, -d.z)
                // Straight at it.
                let start = t.position - d * (reach + 2.2)
                rig.place(start + float3(0, 0.6, 0), yaw: yaw)
                if abs(rig.s.pos.y - t.position.y) < 0.5 && !world.overlaps(rig.s.box) {
                    rig.run(1.4) { _ in MoveTest.command(yaw: yaw, forward: 1, sprint: true) }
                    // Stopped by this trunk: not by a neighbour's, a rock or a bank on the way.
                    if stoppedBy(world, rig.s.box, c, others) == true {
                        let gap = nearestBark(rig.s.pos, outlines)
                        result.head.append(TrunkRun(tree: ti, at: rig.s.pos, gap: gap))
                        var e = result.bySpecies[kind.name] ?? (0, 0, 0, 0)
                        e.runs += 1
                        e.gapSum += gap
                        if gap > 0.08 { e.air += 1 }
                        if gap < -0.05 { e.into += 1 }
                        result.bySpecies[kind.name] = e
                    }
                }
                // Past it, 4 cm clear of the bark, and clipping it by 4 cm.
                var widest: Float = 0
                for o in outlines { for q in o { widest = Swift.max(widest, dot(q - c, float2(side.x, side.z))) } }
                for (offset, clear) in [(widest + Body.halfWidth + 0.04, true), (widest + Body.halfWidth - 0.04, false)] {
                    let from = t.position - d * (reach + 2.2) + side * offset
                    rig.place(from + float3(0, 0.6, 0), yaw: yaw)
                    guard abs(rig.s.pos.y - t.position.y) < 0.5, !world.overlaps(rig.s.box) else { continue }
                    // Nothing else in the way: the same run with the tree's own collision out of the reckoning is
                    // not possible here, so a run that stops away from this trunk doesn't count.
                    var got = false
                    rig.run(2.2, until: {
                        got = dot(rig.s.pos - t.position, d) > reach + 0.8
                        return got
                    }) { _ in MoveTest.command(yaw: yaw, forward: 1, sprint: true) }
                    if !got && stoppedBy(world, rig.s.box, c, others) != true { continue }
                    if clear {
                        result.clearRuns += 1
                        if !got { result.clearStopped.append(TrunkRun(tree: ti, at: rig.s.pos, gap: nearestBark(rig.s.pos, outlines))) }
                    } else {
                        result.clipRuns += 1
                        if got { result.clipPassed += 1 }
                    }
                }
            }
        }
        return result
    }

    // MARK: rays

    /// Ray and triangle, both faces (Möller and Trumbore).
    static func hit(_ o: float3, _ d: float3, _ a: float3, _ b: float3, _ c: float3) -> Float? {
        let e1 = b - a, e2 = c - a
        let p = cross(d, e2)
        let det = dot(e1, p)
        if abs(det) < 1e-10 { return nil }
        let inv = 1 / det
        let s = o - a
        let u = dot(s, p) * inv
        if u < 0 || u > 1 { return nil }
        let q = cross(s, e1)
        let v = dot(d, q) * inv
        if v < 0 || u + v > 1 { return nil }
        let t = dot(e2, q) * inv
        return t > 0 ? t : nil
    }

    /// Rays at and beside sampled trunks: what is drawn (the tree's wood, `TreeTrunks.mesh`) against what bullets
    /// strike and against the collision.
    static func trunkRays(_ map: GameMap, perSpecies: Int) -> Rays {
        let world = map.world
        guard let city = map.city else { return Rays() }
        var result = Rays()
        let neighbours = Neighbours(city)
        for ti in sampleTrees(city, perSpecies: perSpecies) {
            let t = city.trees[ti]
            guard let mesh = TreeTrunks.mesh(t) else { continue }
            let others = neighbours.near(ti)
            let outlines = TreeTrunks.footprint(t, ground: { city.heightAt($0, $1) }).map(\.outline)
            let c = float2(t.position.x, t.position.z)
            var reach: Float = 0.3
            for o in outlines { for q in o { reach = Swift.max(reach, length(q - c)) } }
            let m = CityModel.treeMatrix(t)
            for h in [Float(0.5), 1.1, 1.6] {
                let y = t.position.y + h
                // The wood this high, in the world.
                var tris: [ShapeReader.Tri] = []
                for tr in mesh.triangles {
                    let a = m.transformPoint(tr.0), b = m.transformPoint(tr.1), cc = m.transformPoint(tr.2)
                    if Swift.min(a.y, b.y, cc.y) <= y && Swift.max(a.y, b.y, cc.y) >= y { tris.append((a, b, cc)) }
                }
                for k in 0..<8 {
                    let ang = Float(k) * .pi / 4 + 0.21
                    let d = float3(cos(ang), 0, sin(ang)), side = float3(-d.z, 0, d.x)
                    var lateral = -(reach + 0.25)
                    while lateral <= reach + 0.25 {
                        defer { lateral += 0.04 }
                        let o = float3(t.position.x, y, t.position.z) - d * (reach + 3) + side * lateral
                        let maxT = 2 * reach + 6
                        var drawn: Float?
                        var drawnN = float3.zero
                        for tr in tris {
                            if let tt = hit(o, d, tr.0, tr.1, tr.2), tt < (drawn ?? maxT) {
                                drawn = tt
                                drawnN = normalize(cross(tr.1 - tr.0, tr.2 - tr.0))
                            }
                        }
                        if dot(drawnN, d) > 0 { drawnN = -drawnN }
                        let shot = world.shotCast(origin: o, dir: d, maxT: maxT)
                        let sight = world.raycast(origin: o, dir: d, maxT: maxT)
                        // Only what happens at this tree's trunk: within its reach, nearer it than any other tree, and
                        // not the ground. Anything else nearer (a wall, a neighbour, a limb spread far out, a bank)
                        // leaves the ray out.
                        func zone(_ p: float3) -> Bool {
                            let q = float2(p.x, p.z)
                            return length(q - c) <= reach + 0.5 && ours(q, c, others)
                        }
                        func atTree(_ r: RayHit?) -> Float? {
                            guard let r, zone(r.position), r.normal.y < 0.7 else { return nil }
                            return r.t
                        }
                        if let td = drawn, !zone(o + d * td) {
                            if td < (shot?.t ?? maxT) + 0.1 { continue }
                            drawn = nil
                        }
                        if let s = shot, atTree(shot) == nil, s.t < (drawn ?? maxT) - 0.1 { continue }
                        if let s = sight, atTree(sight) == nil, s.t < (drawn ?? maxT) - 0.1 { continue }
                        result.rays += 1
                        let ts = atTree(shot), tc = atTree(sight)
                        var ok = true
                        if let td = drawn {
                            var through = false
                            if let s = ts { if s < td - 0.08 { result.shotAir += 1; ok = false } else if s > td + 0.08 { through = true } }
                            else { through = true }
                            if through {
                                result.shotThrough += 1
                                ok = false
                                if result.throughAt.count < 12 { result.throughAt.append((o, d, td, ti)) }
                            }
                            if let s = tc { if s < td - 0.08 { result.sightAir += 1; ok = false } else if s > td + 0.08 { result.sightThrough += 1; ok = false } }
                            else { result.sightThrough += 1; ok = false }
                            if let s = tc, let n = sight?.normal, abs(s - td) <= 0.1 {
                                result.bounceBoth += 1
                                if dot(n, drawnN) < cos(35 * Float.pi / 180) { result.bounceWrong += 1 }
                            }
                        } else {
                            if ts != nil { result.shotAir += 1; ok = false }
                            if tc != nil { result.sightAir += 1; ok = false }
                        }
                        if ok { result.agree += 1 }
                    }
                }
            }
        }
        return result
    }

    /// Rays grazing the corners of buildings, along their faces, at the heights of a body: the collision (what bots see
    /// by and grenades bounce off) against what bullets strike, which is what is drawn.
    static func cornerRays(_ map: GameMap, buildings limit: Int) -> Rays {
        let world = map.world
        var result = Rays()
        guard world.shots != nil else { return result }
        for f in faces(world, limit: limit) {
            let at0 = dot(f.start, f.out)
            for h in [Float(0.5), 1.1, 1.6] {
                var lateral: Float = -0.4
                while lateral <= 0.4 {
                    defer { lateral += 0.03 }
                    let o = f.start - f.along * 6 + f.out * (f.face - at0 + lateral) + float3(0, f.ground + h, 0)
                    let maxT: Float = 9
                    let drawn = world.shotCast(origin: o, dir: f.along, maxT: maxT)
                    let sight = world.raycast(origin: o, dir: f.along, maxT: maxT)
                    result.rays += 1
                    let td = drawn?.t ?? maxT, tc = sight?.t ?? maxT
                    if abs(td - tc) <= 0.1 {
                        result.agree += 1
                        if let a = drawn, let b = sight {
                            result.bounceBoth += 1
                            if dot(a.normal, b.normal) < cos(35 * Float.pi / 180) { result.bounceWrong += 1 }
                        }
                    } else if tc < td {
                        result.sightAir += 1
                        if result.examples.count < 400 { result.examples.append((o, o + f.along * tc, "air")) }
                    } else {
                        result.sightThrough += 1
                        if result.examples.count < 400 { result.examples.append((o, o + f.along * td, "through")) }
                    }
                }
            }
        }
        return result
    }
}
