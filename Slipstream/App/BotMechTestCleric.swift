import Foundation
import simd

/// `--bot-mech-test`, GABRIEL, the cleric (`MechCleric.swift`, `BotMechCleric.swift`): a bot that would rather have one
/// saves up for it, buys it at a station and climbs in; facing an enemy mech it raises its shield toward it, throws its
/// spear through it and calls it back through it again; and with $15,000 more it buys the bubble and puts it up when an
/// enemy comes into it.
extension BotMechTest {
    static func clericBots(game: Game, map: GameMap, me: Soldier, fighters: [Soldier], station: BuyStation, parking: float3,
                           check: (String, Bool, String) -> Void) {
        let dt: Float = 1 / 60
        let k = Mech.size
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
        guard let bot = fighters.first(where: { b in b.squad != me.squad && b.id % 6 == 5 && !armed(b.squad) }) else {
            check("a bot that would rather have GABRIEL", false, "")
            return
        }
        for (i, s) in fighters.enumerated() where s.squad == bot.squad && s !== bot { s.brain = nil; put(s, parking + float3(Float(i), 0, -40)) }
        let brain = BotBrain(soldier: bot)
        bot.brain = brain
        put(bot, station.pos + front * 30)
        bot.money = Mech.Spec.cleric.price + 600
        let tBuy = step(60) { game.ownMech(bot) != nil }
        let bought = game.ownMech(bot)
        print("WHY", bot.pos, brain.target?.id as Any, brain.target?.pos as Any, brain.hasLOS, bot.mechID as Any, brain.royaleMind.mode)
        check("a bot that would rather have GABRIEL saves for it, walks to a station and buys one", bought?.isCleric == true && bot.money == 600
              && brain.mechChoice == .cleric, String(format: "%.0f s, soldier %d, $%d left", tBuy, bot.id, bot.money))
        let tBoard = step(40) { bot.mechID != nil }
        guard let m = game.mech(piloting: bot), m.isCleric else {
            check("the bot climbs into its GABRIEL once it lands", false, String(format: "after %.0f s", tBoard))
            return
        }
        check("the bot climbs into its GABRIEL once it lands", true, String(format: "%.0f s", tBoard))
        _ = step(m.spec.embarkTime + 0.2)

        // An enemy mech standing 90 m off where the bot can see it, on ground about as high: it raises its shield toward
        // it, throws its spear through it and calls it back through it again.
        guard let rival = fighters.first(where: { $0.squad != bot.squad && $0.squad != me.squad && $0.mechID == nil && !$0.kit.suit && game.ownMech($0) == nil }) else {
            check("someone to stand an enemy mech for", false, "")
            return
        }
        var spot: float3?
        for i in 0..<36 {
            let a = Float(i) / 36 * 2 * .pi
            let q = m.pos + float3(cos(a), 0, sin(a)) * 90
            let g = game.mechGround(q + float3(0, 3, 0))
            guard abs(g - m.pos.y) < 3 else { continue }
            let chest = float3(q.x, g + Mech.hipHeight + 2 * k, q.z)
            if map.world.lineOfSight(bot.eye, chest) && map.world.lineOfSight(m.pos + float3(0, m.spec.hipHeight + 2 * k, 0), chest) {
                spot = float3(q.x, g, q.z)
                break
            }
        }
        guard let at = spot else {
            check("open ground 90 m from the bot's GABRIEL to stand an enemy mech on", false, "")
            bot.brain = nil
            return
        }
        rival.brain = nil
        let theirs = Mech(id: 95, owner: rival.id, squad: rival.squad, at: at, yaw: 0)
        theirs.dropT = 0
        theirs.pos.y = game.mechGround(theirs.pos + float3(0, 3, 0))
        game.mechs.append(theirs)
        put(rival, theirs.pos)
        game.boardMech(rival, theirs)
        theirs.embarkT = 1
        theirs.health = 12000
        // It is shot at by them: that's who it fights.
        game.damageMech(m, 300, by: rival, at: m.pos + float3(0, m.spec.hipHeight, 0), from: theirs.pos + float3(0, theirs.spec.hipHeight, 0))
        brain.notifyHit(by: rival)
        var thrown = 0, recalls = 0, shielded = 0
        var lastPhase = m.spear.phase
        let tFight = step(30) {
            if m.spear.phase != lastPhase {
                if m.spear.phase == .out { thrown += 1 }
                if m.spear.phase == .back { recalls += 1 }
                lastPhase = m.spear.phase
            }
            if m.guardUp { shielded += 1 }
            theirs.vel = .zero
            return 12000 - theirs.health >= 2 * Mech.spearVsMech - 1 && m.spear.phase == .hand
        }
        check("piloting GABRIEL, a bot raises its shield toward an enemy mech, throws its spear through it and calls it back through it again",
              thrown >= 1 && recalls >= 1 && 12000 - theirs.health >= 2 * Mech.spearVsMech - 1 && shielded > 0,
              String(format: "%.1f s, %d throws, %d recalls, %.0f off it, shield up %.1f s", tFight, thrown, recalls, 12000 - theirs.health,
                     Float(shielded) * dt))
        game.leaveMech(rival, theirs, ejected: false)
        game.mechs.removeAll { $0 === theirs }
        rival.alive = false
        brain.target = nil

        // The bubble: with the money, back to a station for it; then up when an enemy comes into it.
        bot.money = Mech.bubblePrice + 600
        let tBubble = step(90) { m.features.contains(.bubble) }
        check("with $15,000 more, the bot goes back to a station and buys its bubble", m.features.contains(.bubble) && bot.money == 600,
              String(format: "%.0f s, $%d left", tBubble, bot.money))
        let intruder = fighters.first { $0.squad != bot.squad && $0.squad != me.squad && $0 !== rival && $0.mechID == nil }!
        intruder.brain = nil
        put(intruder, m.pos + viewForward(yaw: m.yaw, pitch: 0) * 12)
        intruder.kit = RoyaleKit()
        let tUp = step(5) { m.bubbleT > 0 }
        check("and puts it up when an enemy comes into it", m.bubbleT > 0, String(format: "%.1f s", tUp))
        _ = step(2.2)
        check("which takes them down", !intruder.alive || intruder.kit.downed, String(format: "health %.0f", intruder.health))
        intruder.alive = false

        bot.brain = nil
        game.leaveMech(bot, m, ejected: false)
        game.mechs.removeAll { $0 === m }
        put(bot, parking + float3(0, 0, -60))
    }
}
