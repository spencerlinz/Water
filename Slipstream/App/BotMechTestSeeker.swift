import Foundation
import simd

/// `--bot-mech-test`, THE SEEKER (`MechSeeker.swift`, `BotMechSeeker.swift`): a bot that would rather have one saves up
/// for it, buys it at a station and climbs in; facing an enemy mech with debris lying in reach it picks a piece up and
/// throws it at them; and with $12,000 more it buys the grasp and puts its vines out when enemies come near.
extension BotMechTest {
    static func seekerBots(game: Game, map: GameMap, me: Soldier, fighters: [Soldier], station: BuyStation, parking: float3,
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
        guard let bot = fighters.first(where: { b in b.squad != me.squad && b.id % 12 == 0 && !armed(b.squad) }) else {
            check("a bot that would rather have THE SEEKER", false, "")
            return
        }
        for (i, s) in fighters.enumerated() where s.squad == bot.squad && s !== bot { s.brain = nil; put(s, parking + float3(Float(i), 0, -40)) }
        let brain = BotBrain(soldier: bot)
        bot.brain = brain
        put(bot, station.pos + front * 30)
        bot.money = Mech.Spec.seeker.price + 600
        let tBuy = step(60) { game.ownMech(bot) != nil }
        let bought = game.ownMech(bot)
        check("a bot that would rather have THE SEEKER saves for it, walks to a station and buys one", bought?.isSeeker == true && bot.money == 600
              && brain.mechChoice == .seeker, String(format: "%.0f s, soldier %d, $%d left", tBuy, bot.id, bot.money))
        let tBoard = step(40) { bot.mechID != nil }
        guard let m = game.mech(piloting: bot), m.isSeeker else {
            check("the bot climbs into its THE SEEKER once it lands", false, String(format: "after %.0f s", tBoard))
            return
        }
        check("the bot climbs into its THE SEEKER once it lands", true, String(format: "%.0f s", tBoard))
        _ = step(m.spec.embarkTime + 0.2)

        guard let rival = fighters.first(where: { $0.squad != bot.squad && $0.squad != me.squad && $0.mechID == nil && !$0.kit.suit && game.ownMech($0) == nil }) else {
            check("someone to stand an enemy mech for", false, "")
            return
        }
        var spot: float3?
        for i in 0..<36 {
            let a = Float(i) / 36 * 2 * .pi
            let q = m.pos + float3(cos(a), 0, sin(a)) * 70
            let g = game.mechGround(q + float3(0, 3, 0))
            guard abs(g - m.pos.y) < 3 else { continue }
            let chest = float3(q.x, g + Mech.hipHeight + 2 * k, q.z)
            if map.world.lineOfSight(bot.eye, chest) && map.world.lineOfSight(m.pos + float3(0, m.spec.hipHeight + 2 * k, 0), chest) {
                spot = float3(q.x, g, q.z)
                break
            }
        }
        guard let at = spot else {
            check("open ground 70 m from the bot's SEEKER to stand an enemy mech on", false, "")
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
        // Debris lying round it, as a fight leaves it.
        for i in 0..<4 {
            let a = Float(i) / 4 * 2 * .pi
            game.dropLump(at: m.pos + float3(cos(a), 0, sin(a)) * 9, brick: i % 2 == 0)
        }
        game.damageMech(m, 300, by: rival, at: m.pos + float3(0, m.spec.hipHeight, 0), from: theirs.pos + float3(0, theirs.spec.hipHeight, 0))
        brain.notifyHit(by: rival)
        var picked = 0, thrown = 0
        var held = false
        let tFight = step(30) {
            if m.seeker.rock != 0 && !held { picked += 1 }
            if m.seeker.rock == 0 && held && m.seeker.throwT > 0 { thrown += 1 }
            held = m.seeker.rock != 0
            theirs.vel = .zero
            return 12000 - theirs.health >= Mech.rockBlast.mech * 0.5
        }
        check("piloting THE SEEKER, a bot picks up debris in reach and throws it at an enemy mech",
              picked >= 1 && 12000 - theirs.health >= Mech.rockBlast.mech * 0.5,
              String(format: "%.1f s, %d picked up, %d thrown, %.0f off it", tFight, picked, thrown, 12000 - theirs.health))
        game.leaveMech(rival, theirs, ejected: false)
        game.mechs.removeAll { $0 === theirs }
        rival.alive = false
        brain.target = nil

        // The grasp: with the money, back to a station for it; then out when enemies come near.
        bot.money = Mech.seekerGraspPrice + 600
        let tGrasp = step(90) { m.has(.grasp) }
        check("with $12,000 more, the bot goes back to a station and buys its grasp", m.has(.grasp) && bot.money == 600,
              String(format: "%.0f s, $%d left", tGrasp, bot.money))
        let intruders = fighters.filter { $0.squad != bot.squad && $0.squad != me.squad && $0 !== rival && $0.mechID == nil }.prefix(2)
        for (i, s) in intruders.enumerated() {
            s.brain = nil
            put(s, m.pos + viewForward(yaw: m.yaw, pitch: 0) * (12 + Float(i) * 5))
            s.kit = RoyaleKit()
        }
        let tUp = step(5) { m.seeker.graspT > 0 }
        check("and puts its vines out when enemies come near, holding them", m.seeker.graspT > 0 && intruders.allSatisfy { $0.vinedBy == m.id },
              String(format: "%.1f s, holding %d", tUp, m.seeker.held.count))
        for s in intruders { s.alive = false }

        bot.brain = nil
        game.leaveMech(bot, m, ejected: false)
        game.mechs.removeAll { $0 === m }
        put(bot, parking + float3(0, 0, -60))
        // What its fists broke, mended for the bots after it (PHASM climbs the walls by the station).
        let broke = game.world.damage.current.holes.count + game.world.damage.current.down.count
        if broke > 0 {
            print("(the SEEKER's bot broke \(broke) holes and parts by the station: mended)")
            game.resetDestruction()
        }
    }
}
