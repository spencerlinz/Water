import Foundation
import simd

/// `--bot-mech-test`, the ANVIL (`MechAnvil.swift`): a bot that would rather have one saves up for it, buys it at a
/// station and climbs in, buys its features (the plasma cannons first), and leads someone running across its front with
/// its plasma bolts until they're down.
extension BotMechTest {
    static func anvilBots(game: Game, map: GameMap, me: Soldier, fighters: [Soldier], station: BuyStation, parking: float3,
                          check: (String, Bool, String) -> Void) {
        let dt: Float = 1 / 60
        func put(_ s: Soldier, _ p: float3) {
            s.pos = float3(p.x, map.world.groundHeight(at: p + float3(0, 2, 0), radius: 0.2), p.z)
            s.vel = .zero
            s.kit.aboard = false
            s.onGround = true
            s.motion = Motion()
            s.alive = true
            s.health = 100
            s.kit.downed = false
        }
        func step(_ seconds: Float, until done: () -> Bool = { false }) -> Float {
            var t: Float = 0
            while t < seconds {
                game.update(dt: dt, playerCmd: UserCmd(yaw: me.yaw, pitch: me.pitch))
                t += dt
                if done() { break }
            }
            return t
        }
        let front = float3(sin(station.yaw), 0, cos(station.yaw))
        // One of the bots that would rather have the ANVIL, its squad all standing so it keeps nothing back.
        func armed(_ squad: Int) -> Bool { fighters.contains { o in o.squad == squad && (o.mechID != nil || game.ownMech(o) != nil || o.kit.suit) } }
        guard let bot = fighters.first(where: { b in b.squad != me.squad && b.id % 3 == 1 && !armed(b.squad) }) else {
            check("a bot that would rather have the ANVIL", false, "")
            return
        }
        for (k, s) in fighters.enumerated() where s.squad == bot.squad && s !== bot { s.brain = nil; put(s, parking + float3(Float(k), 0, -40)) }
        let brain = BotBrain(soldier: bot)
        bot.brain = brain
        put(bot, station.pos + front * 30)
        bot.money = Mech.Spec.anvil.price + 600
        let tBuy = step(60) { game.ownMech(bot) != nil }
        let bought = game.ownMech(bot)
        check("a bot that would rather have the ANVIL saves for it, walks to a station and buys one", bought?.isAnvil == true && bot.money == 600 && brain.wantsAnvil,
              String(format: "%.0f s, soldier %d, $%d left", tBuy, bot.id, bot.money))
        let tBoard = step(40) { bot.mechID != nil }
        guard let m = game.mech(piloting: bot), m.isAnvil else {
            check("the bot climbs into its ANVIL once it lands", false, String(format: "after %.0f s", tBoard))
            return
        }
        check("the bot climbs into its ANVIL once it lands", true, String(format: "%.0f s", tBoard))

        // Features, as the money comes (the plasma cannons it came with).
        bot.money = 17000
        var first: Mech.Features?
        let tFeatures = step(90) {
            if first == nil && !m.features.isEmpty { first = m.features }
            return m.features == .all
        }
        check("piloting, it buys the ANVIL's features at a station as the money comes", m.features == .all && bot.money == 3500 && first != nil,
              String(format: "%.0f s, features %d, $%d left", tFeatures, m.features.rawValue, bot.money))

        // Someone running back and forth across its front, 50 m off: it leads them with its bolts and brings them down.
        func open(from p: float3, distance d: Float) -> float3? {
            let ahead: Float = atan2(-cos(m.yaw), -sin(m.yaw))
            for k in 0..<32 {
                let side: Float = k % 2 == 0 ? 1 : -1
                let ang: Float = ahead + Float((k + 1) / 2) * side * (2 * Float.pi / 32)
                let q = p + float3(cos(ang), 0, sin(ang)) * d
                let g = map.world.groundHeight(at: q + float3(0, 3, 0), radius: 0.3)
                guard abs(g - p.y) < 3 else { continue }
                // Room to run either way.
                let across = float3(-sin(ang), 0, cos(ang))
                let pivot = Mech.viewPivot(of: m, yaw: atan2(-(q.x - p.x), -(q.z - p.z)))
                let clear = [Float(-6), 6].allSatisfy { s in
                    let r = q + across * s
                    let gr = map.world.groundHeight(at: r + float3(0, 3, 0), radius: 0.3)
                    return abs(gr - g) < 1 && map.world.lineOfSight(pivot, float3(r.x, gr + 1.3, r.z))
                        && !map.world.overlaps(AABB(min: float3(r.x - 0.4, gr + 0.4, r.z - 0.4), max: float3(r.x + 0.4, gr + 1.7, r.z + 0.4)))
                }
                if clear && map.world.lineOfSight(pivot, float3(q.x, g + 1.3, q.z)) { return float3(q.x, g, q.z) }
            }
            return nil
        }
        guard let foe = fighters.first(where: { $0.squad != bot.squad && $0.squad != me.squad && $0.mechID == nil && !$0.kit.suit && game.ownMech($0) == nil }),
              let spot = open(from: m.pos, distance: 50) else {
            check("open ground in front of the ANVIL to put a runner on", false, "")
            return
        }
        foe.brain = nil
        put(foe, spot)
        foe.kit = RoyaleKit()
        // (Facing them: the open ground may be behind it, and it walks off the way it was going.)
        m.yaw = atan2(-(spot.x - m.pos.x), -(spot.z - m.pos.z))
        (bot.yaw, bot.pitch) = (m.yaw, 0)
        brain.aimYaw = m.yaw
        _ = step(0.1)
        if !map.world.canSee(bot.eye, foe.chest) {
            let to = foe.chest - bot.eye, d = length(to), hit = map.world.shotCast(origin: bot.eye, dir: to / d, maxT: d)
            print(String(format: "     it can't see them: eye (%.1f %.1f %.1f), them (%.1f %.1f %.1f) %.0f m off, sight stopped at %.1f m, facing (%.2f %.2f %.2f); mech at (%.1f %.1f %.1f), solid in the way %@", bot.eye.x, bot.eye.y, bot.eye.z,
                         foe.chest.x, foe.chest.y, foe.chest.z, d, hit?.t ?? -1, hit?.normal.x ?? 0, hit?.normal.y ?? 0, hit?.normal.z ?? 0, m.pos.x, m.pos.y, m.pos.z, map.world.lineOfSight(bot.eye, foe.chest) ? "no" : "yes"))
        }
        var dir: Float = 1, flip: Float = 0, fastest: Float = 0
        game.directedCommand = { s in
            guard s === foe else { return nil }
            let to = m.pos - s.pos
            var c = UserCmd(yaw: atan2(-to.x, -to.z), pitch: 0)
            c.strafe = dir
            return c
        }
        var bolts = 0
        let tDown = step(20) {
            flip += dt
            if flip > 1.4 {
                flip = 0
                dir = -dir
            }
            fastest = Swift.max(fastest, length(float2(foe.vel.x, foe.vel.z)))
            bolts += game.projectiles.filter { $0.kind == .plasma && $0.mech == m.id && $0.life > Mech.plasmaLife - dt * 0.5 }.count
            return !foe.alive || foe.kit.downed
        }
        game.directedCommand = nil
        check("piloting the ANVIL, a bot leads someone running across its front with plasma bolts and brings them down",
              (!foe.alive || foe.kit.downed) && bolts > 0 && fastest > 3,
              String(format: "%.1f s, %d bolts, they ran at %.1f m/s, health %.0f", tDown, bolts, fastest, foe.health))
        foe.alive = false

        // Out of it, and out of the way of what is tested after.
        bot.brain = nil
        game.leaveMech(bot, m, ejected: false)
        game.mechs.removeAll { $0 === m }
        put(bot, parking + float3(0, 0, -60))
    }
}
