import Foundation
import Metal
import simd

/// `--charge-test`: in a match against the bots, the attackers go after the charge together. It is left on the ground by
/// the site they are not at, with the defenders kept out of it: the whole team sets off for it, one of them picks it up,
/// and it is planted there.
enum ChargeTest {
    static func run() -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { failures += 1 }
        }
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return false }
        let dt: Float = 1 / 60
        for id in [MapID.saltline, .foundry, .cloister] {
            let map = GameMap(id: id)
            _ = MapBuilder.buildGeometry(map: map, renderer: renderer)
            for from in 0...1 {
                let g = Game(map: map)
                g.settings.setBotCount(9, team: .attackers)
                g.settings.setBotCount(9, team: .defenders)
                g.setupTeams(player: CharacterRoster.fallback, name: "Tester")
                g.playerAutopilot = true
                g.startMatch()
                g.phase = .live
                g.attackSiteIndex = from
                let name = "\(id.rawValue), from \(from == 0 ? "A" : "B")"
                let team = g.soldiers.filter { $0.team == .attackers }
                let places = g.sitePlaces[from]
                for (i, s) in team.enumerated() {
                    s.pos = places[i % places.count]
                    s.hasBomb = false
                }
                // (Out of sight, or the attackers stop to shoot them.)
                for s in g.soldiers where s.team == .defenders { s.brain = nil; s.pos = float3(5000, 0, 5000) }
                let there = g.sitePlaces[1 - from][0]
                g.bombPos = float3(there.x, map.world.groundHeight(at: there + float3(0, 0.5, 0)), there.z)
                g.bombDropped = true
                g.bombDroppedAt = g.time
                func away(_ s: Soldier) -> Float { g.nav.findPath(from: s.pos, to: g.bombPos).map { p in
                    zip(p, p.dropFirst()).reduce(Float(0)) { $0 + length($1.0 - $1.1) } } ?? 999 }
                let start = team.map(away)
                for _ in 0..<(60 * 8) { g.update(dt: dt, playerCmd: nil) }
                let going = zip(team, start).filter { away($0) < $1 - 8 }.count
                check("\(name): the whole team goes for the charge", going >= team.count - 1, "\(going) of \(team.count) on their way after 8 s")
                check("\(name): the target is the site it lies in", g.attackSiteIndex == 1 - from)
                var t: Float = 8
                while !g.bombPlanted && t < 75 && g.phase == .live {
                    g.update(dt: dt, playerCmd: nil)
                    t += dt
                }
                // (Or the round won before that, every defender shot on the way.)
                let won = !g.soldiers.contains { $0.team == .defenders && $0.alive }
                check("\(name): and it is planted there", won || g.bombPlanted && g.bombSite == 1 - from, String(format: "after %.0f s", t))
                for _ in 0..<(60 * 8) where g.phase == .live { g.update(dt: dt, playerCmd: nil) }
                let near = team.filter { $0.alive && length($0.pos - g.bombPos) < 25 }.count, alive = team.filter { $0.alive }.count
                check("\(name): with the team round it", near * 3 >= alive * 2, "\(near) of \(alive) within 25 m")
            }
        }
        print(failures == 0 ? "charge test: all passed" : "charge test: \(failures) failed")
        return failures == 0
    }
}
