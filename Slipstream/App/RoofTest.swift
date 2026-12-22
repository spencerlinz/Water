import Foundation
import simd

/// `--roof-test`: a squad put down on roofs of every height, unarmed, with the person leading them down in the street, and
/// then up there with them. Bots must find their own way off a roof and arm themselves; armed, with their leader up on
/// it, they must stay, and keep moving about rather than stand.
enum RoofTest {
    static func run() {
        let map = GameMap(id: .austin)
        while map.city != nil && map.world.shots == nil { usleep(20_000) }
        guard let city = map.city?.structure else { print("FAIL  no buildings"); return }
        var failed = 0
        func check(_ good: Bool, _ what: String) {
            print("\(good ? "PASS" : "FAIL")  \(what)")
            if !good { failed += 1 }
        }
        // Flat roofs about these heights, with room to stand in the middle.
        var roofs: [float3] = []
        for want: Float in [8, 16, 28, 45, 80, 130] {
            var best: float3?
            var off = Float.greatestFiniteMagnitude
            for b in city.buildings where !b.bridge && !b.piece {
                let x = (b.x0 + b.x1) * 0.5, z = (b.z0 + b.z1) * 0.5
                guard b.x1 - b.x0 > 12, b.z1 - b.z0 > 12, abs(b.bounds.max.y - b.base - want) < want * 0.35 + 3 else { continue }
                let y = map.world.groundHeight(at: float3(x, b.bounds.max.y + 5, z), radius: 0.3)
                let d = abs(y - b.base - want)
                if d < off, y - b.base > want * 0.6 { off = d; best = float3(x, y, z) }
            }
            if let p = best { roofs.append(p) } else { print("no roof about \(want) m up") }
        }
        // (`--roof-test 3`: that one alone.)
        let only = CommandLine.arguments.last.flatMap(Int.init)
        for (n, roof) in roofs.enumerated() where only == nil || only == n {
            let up = roof.y - (map.world.terrain?.height(roof.x, roof.z) ?? 0)
            for leadUp in [false, true] {
                let game = Game(map: map)
                simRandom.state = UInt64(40 + n)
                game.setupRoyale(player: CharacterRoster.fallback, players: 30, seed: 5)
                guard let r = game.royale, let me = game.player else { return }
                for s in game.soldiers where s.kit.aboard { game.leaveShip(s, r) }
                r.phase = .live
                me.brain = nil
                let mates = game.soldiers.filter { $0.squad == me.squad && $0 !== me }
                for s in game.soldiers where s.squad != me.squad { s.brain = nil; s.pos = float3(5000, 0, 5000) }
                for s in game.soldiers where s.npc { s.alive = false }
                // (The ring is held wide open: it would send them off the roof whatever they thought.)
                func hold() { r.radius = 1e5; r.center = float2(roof.x, roof.z); r.shrinking = false }
                hold()
                for (i, s) in mates.enumerated() {
                    s.pos = roof + float3(Float(i) * 2 - 1, 0.1, 1)
                    s.vel = .zero
                    s.onGround = true
                    if leadUp { s.give(.rifle) }
                }
                let g = map.world.groundHeight(at: float3(roof.x + 70, 300, roof.z), radius: 0.3)
                me.pos = leadUp ? roof + float3(0, 0.1, -1) : float3(roof.x + 70, g + 0.1, roof.z)
                me.vel = .zero
                var walked = mates.map { _ in Float(0) }, last = mates.map(\.pos), down = mates.map { _ in Float(-1) }, armed = down
                let seconds: Float = leadUp ? 30 : 90
                var t: Float = 0, told = mates.map { _ in Float(1) }
                while t < seconds {
                    hold()
                    game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: 0, pitch: 0))
                    t += 1 / 60
                    for (i, s) in mates.enumerated() {
                        let step = length(float2(s.pos.x - last[i].x, s.pos.z - last[i].z))
                        if step < 1 { walked[i] += step }
                        last[i] = s.pos
                        if down[i] < 0, s.onGround, s.pos.y < roof.y - Swift.min(up * 0.7, 25) { down[i] = t }
                        // Where, when and why it goes down off the roof, and where it stands every so often if it can't.
                        let below = roof.y - s.pos.y
                        if below > told[i] || !leadUp && Int(t * 60) % 900 == 0 && below < up - 3 {
                            if below > told[i] { told[i] = below * 2 + 2 }
                            let m = s.brain?.royaleMind
                            let goal = m?.lootTarget.map { r.loot[$0].pos } ?? .zero
                            print(String(format: "   %d m, lead %@, mate %d t=%.1f: %.1f below, %.1f %.1f off, %@, loot %.1f below %.1f off, ground %d, vel %.1f %.1f %.1f", Int(up), leadUp ? "up" : "down", i, t, below,
                                         s.pos.x - roof.x, s.pos.z - roof.z, m?.mode ?? "-", roof.y - goal.y, length(float2(goal.x - s.pos.x, goal.z - s.pos.z)), s.onGround ? 1 : 0, s.vel.x, s.vel.y, s.vel.z))
                        }
                        if armed[i] < 0, s.primary != nil || s.hasSidearm && s.sidearm != .pistol { armed[i] = t }
                    }
                    if !leadUp && !down.contains(where: { $0 < 0 }) && !armed.contains(where: { $0 < 0 }) { break }
                }
                let modes = mates.map { s in
                    let m = s.brain?.royaleMind
                    return String(format: "%@ at %.0f m, %.0f m off, way %d/%d of %d", m?.mode ?? "-", s.pos.y - (roof.y - up),
                                  length(float2(s.pos.x - roof.x, s.pos.z - roof.z)), m?.localIndex ?? 0, m?.local.count ?? 0, m?.path.count ?? 0)
                }
                if leadUp {
                    check(!mates.isEmpty && mates.allSatisfy { $0.pos.y > roof.y - 9 && $0.pos.y > roof.y - up + 6 } && walked.allSatisfy { $0 > 6 },
                          String(format: "%.0f m up with their leader, armed: stay up there and move about (walked %@ m; %@)", up,
                                 walked.map { String(format: "%.0f", $0) }.joined(separator: ", "), modes.joined(separator: ", ")))
                } else {
                    check(!mates.isEmpty && !down.contains { $0 < 0 } && !armed.contains { $0 < 0 },
                          String(format: "%.0f m up, unarmed, their leader in the street: down after %@ s, armed after %@ s (%@)", up,
                                 down.map { String(format: "%.0f", $0) }.joined(separator: ", "),
                                 armed.map { String(format: "%.0f", $0) }.joined(separator: ", "), modes.joined(separator: ", ")))
                }
            }
        }
        print(failed == 0 ? "ROOF TEST OK" : "ROOF TEST FAILED (\(failed))")
    }
}
