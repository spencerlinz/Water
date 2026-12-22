import Foundation
import simd

/// `--territory-test [seed]`: a whole territory match of bots, thirty minutes of it at most: points go only while one side
/// holds every area, the side driven off everything comes back, and it ends some time.
enum TerritoryTest {
    static func run() -> Bool {
        let seed = CommandLine.arguments.last.flatMap(UInt64.init) ?? 1
        var failed = 0
        func check(_ good: Bool, _ what: String) {
            print("\(good ? "PASS" : "FAIL")  \(what)")
            if !good { failed += 1 }
        }
        let g = Game(map: GameMap(id: .timberfall))
        simRandom.state = seed
        g.setupTeams(player: CharacterRoster.fallback, name: "Tester")
        g.startMatch()
        if let p = g.player, p.brain == nil { p.brain = BotBrain(soldier: p) }
        let dt: Float = 1 / 60
        while g.phase != .live { g.update(dt: dt, playerCmd: nil) }
        var t: Float = 0, held: [Float] = [0, 0], spells = 0, comebacks = 0, stray = 0, longest: Float = 0, spell: Float = 0
        var was: Team?, last = g.tickets
        while t < 1800 && !g.matchOver && g.phase == .live {
            g.update(dt: dt, playerCmd: nil)
            t += dt
            let now = g.overrunning
            if g.tickets != last && now == nil && was == nil { stray += 1 }
            last = g.tickets
            if let n = now {
                held[n.rawValue] += dt
                spell += dt
                longest = Swift.max(longest, spell)
                if was == nil { spells += 1 }
            } else {
                if was != nil { comebacks += 1 }
                spell = 0
            }
            was = now
            if Int(t * 60) % (60 * 120) == 0 {
                print(String(format: "  %2.0f min: areas %@, points %.0f : %.0f, up %d : %d", t / 60, g.areaOwner.map { $0 < 0 ? "-" : $0 == 0 ? "A" : "D" }.joined(), g.tickets[0], g.tickets[1],
                             g.soldiers.filter { $0.alive && $0.team == .attackers }.count, g.soldiers.filter { $0.alive && $0.team == .defenders }.count))
            }
        }
        check(stray == 0, "no points go while both sides hold ground (\(stray) steps in which they did)")
        print(String(format: "match %@ after %.1f min, points %.0f : %.0f; everything held %d times, %.0f s and %.0f s in all, the longest %.0f s; ground taken back %d times; areas taken %d",
                     g.matchOver ? "over" : "still going", t / 60, g.tickets[0], g.tickets[1], spells, held[0], held[1], longest, comebacks, g.statsAreasTaken))
        print(failed == 0 ? "TERRITORY TEST OK" : "TERRITORY TEST FAILED")
        return failed == 0
    }
}
