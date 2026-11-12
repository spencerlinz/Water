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
        let game = Game(map: map)
        print(String(format: "map %@ ready in %.2f s", mapID.rawValue, CACurrentMediaTime() - t0))
        game.playerAutopilot = true
        let squads = arg("--squads").flatMap(Int.init) ?? 10
        let size = arg("--size").flatMap(Int.init) ?? 3
        let pace = arg("--pace").flatMap(Float.init) ?? 1
        let seed = arg("--seed").flatMap(UInt64.init) ?? 1
        game.setupRoyale(player: CharacterRoster.fallback, squads: squads, size: size, seed: seed, pace: pace)
        guard let r = game.royale else {
            print("no royale")
            return false
        }
        let dt: Float = 1 / 60
        var steps = 0
        var worst = 0.0, total = 0.0
        var nextReport: Float = 0
        var landed = 0
        while r.phase != .ended && r.time < 2400 {
            let a = CACurrentMediaTime()
            game.update(dt: dt, playerCmd: nil)
            let b = CACurrentMediaTime() - a
            total += b
            worst = Swift.max(worst, b)
            steps += 1
            let nowLanded = game.soldiers.filter { !$0.kit.aboard && $0.onGround }.count
            if landed < game.soldiers.count && nowLanded == game.soldiers.count {
                print(String(format: "%5.0fs  everyone has landed", r.time))
            }
            landed = nowLanded
            if r.time >= nextReport {
                nextReport += 30
                let alive = game.soldiers.filter(\.alive)
                let armed = alive.filter { $0.primary != nil }.count
                let plated = alive.filter { $0.kit.plate > 0 }.count
                let outside = alive.filter { r.outside($0.pos) && !$0.kit.aboard }.count
                let taken = r.loot.filter(\.taken).count
                print(String(format: "%5.0fs  ring %d%@ r=%4.0f  squads %2d  alive %2d  armed %2d  plated %2d  outside %d  loot taken %d  kills %d",
                             r.time, r.stage + 1, r.shrinking ? "v" : " ", r.radius, r.squadsLeft, alive.count, armed, plated, outside, taken, game.statsKills))
            }
        }
        for line in r.log { print("  " + line) }
        let kills = game.soldiers.sorted { $0.kills > $1.kills }.prefix(5).map { "\($0.name) (squad \($0.squad + 1)) \($0.kills)" }
        print("top killers: " + kills.joined(separator: ", "))
        let ringDeaths = game.soldiers.filter { $0.kit.ringDamageTaken > 0 && !$0.alive }.count
        print(String(format: "match: %.0f s, winner squad %@, %d kills, %d with ring damage among the dead, stuck events %d",
                     r.time, r.winnerSquad.map { String($0 + 1) } ?? "none", game.statsKills, ringDeaths, game.statsStuckEvents))
        print(String(format: "simulation: %.3f ms per step on average, worst %.2f ms, %d soldiers", total / Double(steps) * 1000, worst * 1000, game.soldiers.count))
        return r.winnerSquad != nil
    }
}
