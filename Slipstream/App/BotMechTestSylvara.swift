import Foundation
import simd

/// `--bot-mech-test`, SYLVARA (`MechSylvara.swift`): a bot that would rather have one saves up for it, buys it at a
/// station and climbs in, and from well back puts its rifle's laser on someone and holds it there through the charge
/// until they're down.
extension BotMechTest {
    static func sylvaraBots(game: Game, map: GameMap, me: Soldier, fighters: [Soldier], station: BuyStation, parking: float3,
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
        func armed(_ squad: Int) -> Bool { fighters.contains { o in o.squad == squad && (o.mechID != nil || game.ownMech(o) != nil || o.kit.suit) } }
        guard let bot = fighters.first(where: { b in b.squad != me.squad && b.id % 6 == 2 && !armed(b.squad) }) else {
            check("a bot that would rather have SYLVARA", false, "")
            return
        }
        for (k, s) in fighters.enumerated() where s.squad == bot.squad && s !== bot { s.brain = nil; put(s, parking + float3(Float(k), 0, -40)) }
        let brain = BotBrain(soldier: bot)
        bot.brain = brain
        put(bot, station.pos + front * 30)
        bot.money = Mech.Spec.sylvara.price + 600
        let tBuy = step(60) { game.ownMech(bot) != nil }
        let bought = game.ownMech(bot)
        check("a bot that would rather have SYLVARA saves for it, walks to a station and buys one", bought?.isSylvara == true && bot.money == 600
              && brain.mechChoice == .sylvara, String(format: "%.0f s, soldier %d, $%d left", tBuy, bot.id, bot.money))
        let tBoard = step(40) { bot.mechID != nil }
        guard let m = game.mech(piloting: bot), m.isSylvara else {
            check("the bot climbs into its SYLVARA once it lands", false, String(format: "after %.0f s", tBoard))
            return
        }
        check("the bot climbs into its SYLVARA once it lands", true, String(format: "%.0f s", tBoard))
        _ = step(m.spec.embarkTime + 0.2)

        // Someone standing in the open, 90 m off: it charges, holds the laser on them, and brings them down.
        func open(from p: float3, distance d: Float) -> float3? {
            let ahead: Float = atan2(-cos(m.yaw), -sin(m.yaw))
            for k in 0..<32 {
                let side: Float = k % 2 == 0 ? 1 : -1
                let ang: Float = ahead + Float((k + 1) / 2) * side * (2 * Float.pi / 32)
                let q = p + float3(cos(ang), 0, sin(ang)) * d
                let g = map.world.groundHeight(at: q + float3(0, 3, 0), radius: 0.3)
                guard abs(g - p.y) < 3 else { continue }
                let pivot = Mech.viewPivot(of: m, yaw: atan2(-(q.x - p.x), -(q.z - p.z)))
                if map.world.lineOfSight(pivot, float3(q.x, g + 0.3, q.z)) && map.world.lineOfSight(pivot, float3(q.x, g + 1.3, q.z)) {
                    return float3(q.x, g, q.z)
                }
            }
            return nil
        }
        guard let foe = fighters.first(where: { $0.squad != bot.squad && $0.squad != me.squad && $0.mechID == nil && !$0.kit.suit && game.ownMech($0) == nil }),
              let spot = open(from: m.pos, distance: 90) else {
            check("open ground in front of SYLVARA to put someone on", false, "")
            return
        }
        foe.brain = nil
        put(foe, spot)
        foe.kit = RoyaleKit()
        var charges = 0, lasered = 0
        var wasCharging = false
        let tDown = step(25) {
            if m.chargeT > 0 && !wasCharging { charges += 1 }
            wasCharging = m.chargeT > 0
            if let e = m.laserEnd, length(e - foe.pos) < Mech.sniperBlast { lasered += 1 }
            return !foe.alive || foe.kit.downed
        }
        check("piloting SYLVARA, a bot holds its laser on someone through the charge and brings them down from 90 m",
              (!foe.alive || foe.kit.downed) && charges > 0 && lasered > Int(1.5 / dt),
              String(format: "%.1f s, %d charges, the laser on them %.1f s, health %.0f", tDown, charges, Float(lasered) * dt, foe.health))
        foe.alive = false

        bot.brain = nil
        game.leaveMech(bot, m, ejected: false)
        game.mechs.removeAll { $0 === m }
        put(bot, parking + float3(0, 0, -60))
    }
}
