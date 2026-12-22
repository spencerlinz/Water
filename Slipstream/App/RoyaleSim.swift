import Foundation
import QuartzCore
import simd

/// `--royale-sim [--map <id>] [--squads N] [--size N] [--pace x] [--seed n]`: a whole battle royale between bots, with
/// no window and nothing drawn. Prints how the match went and how long the simulation takes per step.
enum RoyaleSim {
    static func arg(_ name: String) -> String? {
        guard let i = CommandLine.arguments.firstIndex(of: name), i + 1 < CommandLine.arguments.count else { return nil }
        return CommandLine.arguments[i + 1]
    }

    /// The battle royale map a tool should use: `--map austin-compact`, or Austin.
    static var royaleMap: MapID { arg("--map").flatMap(MapID.init(rawValue:)).flatMap { $0.isRoyale ? $0 : nil } ?? .austin }

    /// A stand-in layout for a map that has none (the small maps), so the rules can be tried anywhere.
    static func makeTestLayout(_ map: GameMap) -> RoyaleLayout {
        var L = RoyaleLayout()
        let a = map.playArea
        L.playable = a
        L.dropHeight = 140
        var rng = SeededRandom(seed: 7)
        for _ in 0..<500 {
            let x = rng.range(a.min.x + 4, a.max.x - 4), z = rng.range(a.min.z + 4, a.max.z - 4)
            let p = float3(x, map.world.groundHeight(at: float3(x, 60, z)), z)
            L.loot.append(LootSpot(position: p, tier: rng.int(3)))
        }
        for i in 0..<5 {
            let x = rng.range(a.min.x + 20, a.max.x - 20), z = rng.range(a.min.z + 20, a.max.z - 20)
            L.pois.append(PointOfInterest(name: "Spot \(i + 1)", center: float3(x, 0, z), radius: 25, tier: rng.int(3)))
        }
        return L
    }

    static func run() -> Bool {
        let mapID = arg("--map").flatMap(MapID.init(rawValue:)) ?? .timberfall
        let t0 = CACurrentMediaTime()
        let map = GameMap(id: mapID)
        if map.royale == nil { map.royale = makeTestLayout(map) }
        // The world as drawn is built in the background (`prepareShots`), and bots see by it once it is there. In a
        // match the flight in covers it; here the match runs many times faster than that, so it would arrive at a
        // different moment of the match each run, depending on how busy the machine is. Waited for, a run repeats.
        while map.city != nil && map.world.shots == nil { usleep(20_000) }
        let game = Game(map: map)
        print(String(format: "map %@ ready in %.2f s", mapID.rawValue, CACurrentMediaTime() - t0))
        game.playerAutopilot = true
        let squads = arg("--squads").flatMap(Int.init) ?? 10
        let size = arg("--size").flatMap(Int.init) ?? 3
        let pace = arg("--pace").flatMap(Float.init) ?? 1
        let seed = arg("--seed").flatMap(UInt64.init) ?? 1
        // The bots' own dice too, so a run can be repeated exactly.
        simRandom.state = seed &* 7919
        game.setupRoyale(player: CharacterRoster.fallback, squads: squads, size: size, players: arg("--players").flatMap(Int.init), seed: seed, pace: pace)
        guard let r = game.royale else {
            print("no royale")
            return false
        }
        if let nav = r.nav {
            let open = r.loot.filter { nav.passable($0.pos) }.count
            let low = r.loot.filter { abs($0.pos.y - (map.world.terrain?.height($0.pos.x, $0.pos.z) ?? 0)) < 1.6 }.count
            print("loot: \(r.loot.count), on open squares \(open), near the ground \(low)")
        }
        // The first ring, as it stands when everyone boards: where the bots are meant to land.
        let firstRing = (center: r.nextCenter, radius: r.nextRadius)
        var firstGround: [Int: float3] = [:]
        // Where each bot was sent, to compare with where it came down.
        let planned: [Int: float3] = Dictionary(uniqueKeysWithValues: game.soldiers.compactMap { s in s.kit.dropTarget.map { (s.id, $0) } })
        let dt: Float = 1 / 60
        var steps = 0
        var worst = 0.0, total = 0.0
        var worstAt: Float = 0
        var slowSteps = 0
        var nextReport: Float = 0
        var richest: (money: Int, at: Float) = (0, 0)
        var mechsAtOnce = 0
        var landed = 0
        while r.phase != .ended && r.time < 2400 {
            let a = CACurrentMediaTime()
            game.update(dt: dt, playerCmd: nil)
            let b = CACurrentMediaTime() - a
            total += b
            if b > worst { worstAt = r.time }
            worst = Swift.max(worst, b)
            if b > 0.004 { slowSteps += 1 }
            steps += 1
            for s in game.soldiers where firstGround[s.id] == nil && !s.kit.aboard && s.onGround { firstGround[s.id] = s.pos }
            if steps % 60 == 0 {
                for s in game.soldiers where !s.npc && s.money > richest.money { richest = (s.money, r.time) }
                mechsAtOnce = Swift.max(mechsAtOnce, game.mechs.count)
            }
            let nowLanded = game.soldiers.filter { !$0.kit.aboard && $0.onGround }.count
            if landed < nowLanded && nowLanded == game.soldiers.filter(\.alive).count && r.phase == .live && landed != -1 {
                landed = -1
                print(String(format: "%5.0fs  everyone has landed", r.time))
                // Where each squad came down (the middle of its members' landings), and how spread out that is.
                var squadAt: [float3] = []
                for sq in 0..<r.squadCount {
                    let mine = game.soldiers.filter { $0.squad == sq }.compactMap { firstGround[$0.id] }
                    guard !mine.isEmpty else { continue }
                    squadAt.append(mine.reduce(.zero, +) / Float(mine.count))
                }
                let inside = squadAt.filter { length(float2($0.x, $0.z) - firstRing.center) < firstRing.radius }.count
                let gaps = squadAt.indices.map { i in squadAt.indices.filter { $0 != i }.map { length(squadAt[$0] - squadAt[i]) }.min() ?? 0 }.sorted()
                let median = gaps.isEmpty ? 0 : gaps[gaps.count / 2]
                let misses = planned.compactMap { id, p in firstGround[id].map { length(float2($0.x - p.x, $0.z - p.z)) } }.sorted()
                let plannedSquads = (0..<r.squadCount).compactMap { sq in game.soldiers.first { $0.squad == sq }.flatMap { planned[$0.id] } }
                let plannedGaps = plannedSquads.indices.map { i in plannedSquads.indices.filter { $0 != i }.map { length(plannedSquads[$0] - plannedSquads[i]) }.min() ?? 0 }.sorted()
                if !misses.isEmpty && !plannedGaps.isEmpty {
                    print(String(format: "       planned: nearest other squad median %.0f m; landed from its target: median %.0f m, 90%% within %.0f m",
                                 plannedGaps[plannedGaps.count / 2], misses[misses.count / 2], misses[misses.count * 9 / 10]))
                }
                print(String(format: "       landings: %d of %d squads inside the first ring (r %.0f m); nearest other squad: closest %.0f m, median %.0f m",
                             inside, squadAt.count, firstRing.radius, gaps.first ?? 0, median))
                continue
            }
            if false {
                print(String(format: "%5.0fs  everyone has landed", r.time))
            }
            if landed != -1 { landed = nowLanded }
            if r.time >= nextReport {
                nextReport += 30
                let alive = game.soldiers.filter(\.alive)
                let downed = alive.filter { $0.kit.downed }.count
                let armed = alive.filter { $0.primary != nil }.count
                let plated = alive.filter { $0.kit.plate > 0 }.count
                let outside = alive.filter { r.outside($0.pos) && !$0.kit.aboard }.count
                let taken = r.loot.filter(\.taken).count
                print(String(format: "%5.0fs  ring %d%@ r=%4.0f  squads %2d  alive %2d  armed %2d  plated %2d  outside %d  loot taken %d  kills %d  down %d",
                             r.time, r.stage + 1, r.shrinking ? "v" : " ", r.radius, r.squadsLeft, alive.count, armed, plated, outside, taken, game.statsKills, downed))
            }
        }
        for line in r.log { print("  " + line) }
        func near(_ p: float3) -> String {
            r.layout.pois.min { length($0.center - p) < length($1.center - p) }.map { String(format: "%@ (%.0f m)", $0.name, length($0.center - p)) } ?? "?"
        }
        let byCause = Dictionary(grouping: r.deaths, by: \.cause).mapValues(\.count)
        print("deaths by cause: \(byCause)")
        for d in r.deaths where d.cause == "ring" { print(String(format: "  ring death %.0fs at (%.0f, %.0f, %.0f) near %@", d.time, d.at.x, d.at.y, d.at.z, near(d.at))) }
        let stuck = game.statsStuckPlaces.sorted { $0.value > $1.value }.prefix(12)
        for (k, n) in stuck { print("  stuck x\(n) at (\(k.x), \(k.y)) near \(near(float3(Float(k.x), 0, Float(k.y))))") }
        let kills = game.soldiers.sorted { $0.kills > $1.kills }.prefix(5).map { "\($0.name) (squad \($0.squad + 1)) \($0.kills)" }
        print("top killers: " + kills.joined(separator: ", "))
        print(String(format: "money: richest $%d at %.0f s; bought %@; most mechs standing at once %d", richest.money, richest.at,
                     r.statsBought.isEmpty ? "nothing" : r.statsBought.sorted { $0.value > $1.value }.map { "\($0.key) x\($0.value)" }.joined(separator: ", "), mechsAtOnce))
        let ringDeaths = game.soldiers.filter { $0.kit.ringDamageTaken > 0 && !$0.alive }.count
        print(String(format: "match: %.0f s, winner squad %@, %d kills, %d with ring damage among the dead, stuck events %d",
                     r.time, r.winnerSquad.map { String($0 + 1) } ?? "none", game.statsKills, ringDeaths, game.statsStuckEvents))
        // How long after landing each bot got a long gun and a plate (the dead count for as long as they lived).
        func spread(_ v: [Float]) -> String {
            guard !v.isEmpty else { return "-" }
            let s = v.sorted()
            return String(format: "median %.0f s, 75%% %.0f s", s[s.count / 2], s[s.count * 3 / 4])
        }
        let minds = game.soldiers.compactMap { $0.brain?.royaleMind }.filter { $0.landedAt != nil }
        let gunT = minds.compactMap { m in m.armedAt.map { $0 - m.landedAt! } }
        let plateT = minds.compactMap { m in m.platedAt.map { $0 - m.landedAt! } }
        let armed60 = minds.filter { m in m.armedAt.map { $0 - m.landedAt! <= 60 } ?? false }.count
        let plated180 = minds.filter { m in m.platedAt.map { $0 - m.landedAt! <= 180 } ?? false }.count
        // Of those still alive a minute after landing (three minutes, for plates).
        func diedAt(_ s: Soldier) -> Float { r.deaths.first { $0.id == s.id }?.time ?? .greatestFiniteMagnitude }
        let lived60 = game.soldiers.filter { s in s.brain?.royaleMind.landedAt.map { diedAt(s) > $0 + 60 } ?? false }
        let lived180 = game.soldiers.filter { s in s.brain?.royaleMind.landedAt.map { diedAt(s) > $0 + 180 } ?? false }
        let gun60 = lived60.filter { s in let m = s.brain!.royaleMind; return m.armedAt.map { $0 - m.landedAt! <= 60 } ?? false }.count
        let plate180 = lived180.filter { s in let m = s.brain!.royaleMind; return m.platedAt.map { $0 - m.landedAt! <= 180 } ?? false }.count
        if BotBrain.debugLoot {
            for s in game.soldiers {
                guard let m = s.brain?.royaleMind, let l = m.landedAt else { continue }
                let died = diedAt(s)
                print(String(format: "bot %d squad %d landed %.0f gun %@ plate %@ died %@ dropGun %d", s.id, s.squad, l,
                             m.armedAt.map { String(format: "+%.0f", $0 - l) } ?? "-", m.platedAt.map { String(format: "+%.0f", $0 - l) } ?? "-",
                             died < 1e9 ? String(format: "+%.0f", died - l) : "-", m.dropGun ?? -2))
            }
        }
        print("of those alive then: long gun within 60 s \(gun60)/\(lived60.count), plate within 180 s \(plate180)/\(lived180.count)")
        print("after landing: long gun \(gunT.count)/\(minds.count) (\(armed60) within 60 s; \(spread(gunT))), plate \(plateT.count)/\(minds.count) (\(plated180) within 180 s; \(spread(plateT)))")
        print("bot loot trips \(r.statsLootTrips), given up \(r.statsLootGiveUps)")
        print("knocked down \(r.statsKnocks), revived \(r.statsRevives), bled out \(r.statsBledOut)")
        print(String(format: "shots %d, hits %d (%.1f%%), mean shot distance %.0f, mean distance to target %.0f", game.statsShots, game.statsHits,
                     Float(game.statsHits) * 100 / Float(Swift.max(game.statsShots, 1)), game.statsShots > 0 ? game.statsShotDist / Float(game.statsShots) : 0,
                     game.statsTargetDist / Float(Swift.max(game.statsTargetShots, 1))))
        if BotBrain.debugLoot {
            print("bot time: " + BotBrain.modeTime.sorted { $0.key < $1.key }.map { String(format: "%@ %.0f", $0.key, $0.value) }.joined(separator: ", "))
            print("loot checks \(BotBrain.lootChecks)")
            for (k, v) in game.statsShotTable.sorted(by: { $0.key < $1.key }) where v.x >= 20 {
                print(String(format: "  shots %@: %d, hit %.0f%%", k, v.x, Float(v.y) * 100 / Float(v.x)))
            }
        }
        if let mn = r.mechNav {
            print(String(format: "mech map searches %d (%.2f ms each, worst %.2f), squares expanded %d", mn.searches,
                         mn.searchTotal / Double(Swift.max(mn.searches, 1)) * 1000, mn.searchWorst * 1000, mn.expanded))
        }
        print(String(format: "fine map builds %d (%.2f ms each, worst %.2f), searches %d; city grid searches %d (%.2f ms each, worst %.2f), squares expanded %d",
                     r.local.builds, r.local.buildTotal * 1000 / Double(Swift.max(r.local.builds, 1)), r.local.buildWorst * 1000, r.local.searches,
                     r.nav?.searches ?? 0, (r.nav?.searchTotal ?? 0) * 1000 / Double(Swift.max(r.nav?.searches ?? 0, 1)), (r.nav?.searchWorst ?? 0) * 1000, r.nav?.expanded ?? 0))
        print(String(format: "simulation: %.3f ms per step on average, worst %.2f ms, %d soldiers", total / Double(steps) * 1000, worst * 1000, game.soldiers.count))
        print(String(format: "worst step at %.1f s; %d steps over 4 ms", worstAt, slowSteps))
        return r.winnerSquad != nil
    }
}

/// `--nav-probe <x> <z>`: the royale navigation grid around a point, as text, with the solids there.
enum NavProbe {
    static func run() {
        guard let i = CommandLine.arguments.firstIndex(of: "--nav-probe"), i + 2 < CommandLine.arguments.count,
              let x = Float(CommandLine.arguments[i + 1]), let z = Float(CommandLine.arguments[i + 2]) else { return }
        let map = GameMap(id: RoyaleSim.royaleMap)
        guard let L = map.royale else { return }
        if CommandLine.arguments.count > i + 3, let y = Float(CommandLine.arguments[i + 3]) {
            // With a height too: the fine map round a bot standing there.
            let local = LocalNav()
            var centre = float2(x, z)
            var to: float3?
            if CommandLine.arguments.count > i + 5, let tx = Float(CommandLine.arguments[i + 4]), let tz = Float(CommandLine.arguments[i + 5]) {
                to = float3(tx, y, tz)
                if CommandLine.arguments.count > i + 6, let ty = Float(CommandLine.arguments[i + 6]) { to!.y = ty }
                centre = (centre + float2(tx, tz)) * 0.5
            }
            local.build(world: map.world, centre: centre, low: Swift.min(y, to?.y ?? y) - 2, high: Swift.max(y, to?.y ?? y) + 2, from: y)
            print(local.describe(around: float3(x, y, z), radius: Int(ProcessInfo.processInfo.environment["PROBE_R"] ?? "16") ?? 16))
            if let t = to, let p = local.findPath(from: float3(x, y, z), to: t, anyLevel: CommandLine.arguments.count <= i + 6) {
                print("path reached \(p.reached): " + p.steps.map { String(format: "(%.2f %.2f %.2f%@)", $0.pos.x, $0.pos.y, $0.pos.z, $0.climb ? "^" : "") }.joined(separator: " "))
            }
            map.world.eachSolid(x0: x - 1, x1: x + 1, z0: z - 1, z1: z + 1) { s in
                if s.max.y > y - 4 && s.min.y < y + 3 { print("solid \(s.min) \(s.max)") }
            }
            return
        }
        let nav = RoyaleNav(world: map.world, area: L.playable)
        let (ci, cj) = nav.index(float3(x, 0, z))
        print("terrain \(map.world.terrain?.height(x, z) ?? 0), water \(String(describing: map.world.waterLevel(x, z)))")
        for j in (cj - 20)...(cj + 20) {
            var line = ""
            for i in (ci - 30)...(ci + 30) {
                let p = nav.center(i, j)
                let c = nav.passable(p) ? (map.world.waterLevel(p.x, p.z) != nil ? "~" : ".") : "#"
                line += (i == ci && j == cj) ? "@" : c
            }
            print(line)
        }
        var n = 0
        map.world.eachSolid(x0: x - 3, x1: x + 3, z0: z - 3, z1: z + 3) { s in
            if n < 12 { print("solid \(s.min) \(s.max)") }
            n += 1
        }
    }
}
