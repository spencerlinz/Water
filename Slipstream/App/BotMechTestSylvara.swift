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
        // Standing when they come out, not still walking off somewhere: from 90 m its laser comes down onto them so
        // shallow that its eye settling as it stops walks the end of it metres along the ground.
        bot.brain = nil
        _ = step(2) { length(float2(m.vel.x, m.vel.z)) < 0.05 }
        _ = step(0.5)
        bot.brain = brain

        // Someone standing in the open, 90 m off: it charges, holds the laser on them, and brings them down. In the open
        // from the bot's own eye up in the cockpit, from the middle of its view and from the rifle's muzzle, which is
        // lower and nearer the middle (the laser runs from there), with nobody else near the line who would stop the
        // laser first.
        func open(from p: float3, distance d: Float, for foe: Soldier) -> float3? {
            let ahead: Float = atan2(-cos(m.yaw), -sin(m.yaw))
            for k in 0..<32 {
                let side: Float = k % 2 == 0 ? 1 : -1
                let ang: Float = ahead + Float((k + 1) / 2) * side * (2 * Float.pi / 32)
                let q = p + float3(cos(ang), 0, sin(ang)) * d
                let g = map.world.groundHeight(at: q + float3(0, 3, 0), radius: 0.3)
                guard abs(g - p.y) < 3 else { continue }
                let yaw = atan2(-(q.x - p.x), -(q.z - p.z))
                let pivot = Mech.viewPivot(of: m, yaw: yaw)
                let was = (m.yaw, m.legYaw)
                (m.yaw, m.legYaw) = (yaw, yaw)
                let muzzle = m.gunMuzzle(game.pose(of: m))
                (m.yaw, m.legYaw) = was
                let feet = float3(q.x, g + 0.3, q.z), chest = float3(q.x, g + 1.3, q.z)
                let head = float3(q.x, g + 1.65, q.z)
                // Its eye moves about as it turns and steps, so: no leaves at all between them from anywhere near it.
                let eyes = [float3(0, 0, 0), float3(3, 0, 0), float3(-3, 0, 0), float3(0, 0, 3), float3(0, 0, -3), float3(0, -2, 0)].map { bot.eye + $0 }
                let clear = [pivot, muzzle].allSatisfy { map.world.lineOfSight($0, feet) && map.world.lineOfSight($0, chest) }
                    && eyes.allSatisfy { e in [chest, head].allSatisfy { map.world.lineOfSight(e, $0) && map.world.foliage.cover(e, $0) == 0 } }
                let alone = game.soldiers.allSatisfy { o in
                    guard o.alive && o !== foe && o !== bot else { return true }
                    let c = o.pos + float3(0, 1, 0)
                    let t = simd_clamp(dot(c - muzzle, feet - muzzle) / length_squared(feet - muzzle), 0, 1)
                    return length(muzzle + (feet - muzzle) * t - c) > 4
                }
                if clear && alone { return float3(q.x, g, q.z) }
            }
            return nil
        }
        guard let foe = fighters.first(where: { $0.squad != bot.squad && $0.squad != me.squad && $0.mechID == nil && !$0.kit.suit && game.ownMech($0) == nil }),
              let spot = open(from: m.pos, distance: 90, for: foe) else {
            check("open ground in front of SYLVARA to put someone on", false, "")
            return
        }
        foe.brain = nil
        put(foe, spot)
        foe.kit = RoyaleKit()
        // The laser on them: all told, and through the last charge, the one that brings them down.
        var charges = 0, lasered = 0, lastLasered = 0, charging = 0, blind = 0
        // Through the last charge: from when the laser first lands on them, how long, and how much of that it stays on.
        // It holds the aim it had as the charge began, settling to half as far off by the end, so how soon the laser is
        // on them is as lucky as that aim was; staying on once there is what holding it is.
        var lastFrames = 0, firstOn: Int?, held = 0, heldOn = 0
        var wasCharging = false
        let toward = normalize(float3(foe.pos.x - m.pos.x, 0, foe.pos.z - m.pos.z))
        let across = float3(-toward.z, 0, toward.x)
        // At the end of each charge: where the view's aim and the laser were, from their feet (beyond, to the side, up),
        // and whether the laser was on a wall.
        var lastAim = float3.zero, lastLaser = float3.zero, lastWall = false
        var shots: [String] = []
        var offs: [String] = []
        func local(_ o: float3) -> float3 { float3(dot(o, toward), dot(o, across), o.y) }
        let tDown = step(25) {
            if m.chargeT <= 0 && wasCharging {
                shots.append(String(format: "aim (%.1f %.1f %.1f) laser (%.1f %.1f %.1f)%@", lastAim.x, lastAim.y, lastAim.z,
                                    lastLaser.x, lastLaser.y, lastLaser.z, lastWall ? " on a wall" : ""))
            }
            if m.chargeT > 0 && !wasCharging {
                charges += 1
                lastLasered = 0
                lastFrames = 0
                firstOn = nil
                held = 0
                heldOn = 0
            }
            wasCharging = m.chargeT > 0
            if m.chargeT > 0 {
                if brain.hasLOS == false { blind += 1 }
                let tr = game.sylvaraTrace(m, game.pose(of: m))
                lastAim = local(game.mechAim(m) - foe.pos)
                lastLaser = local(tr.point - foe.pos)
                lastWall = tr.wall != nil
                charging += 1
            }
            // (On them: its blast there would take them in. Three quarters of a metre off is the luck of its aim as the charge
            // began, not letting go of them.)
            let on = m.laserEnd.map { length($0 - foe.pos) < Mech.sniperBlast + 0.75 } ?? false
            if m.chargeT > 0, !on, let e = m.laserEnd, offs.count < 12, lastLasered % 1 == 0, lastFrames % 8 == 0 {
                let o = local(e - foe.pos), a = local(game.mechAim(m) - foe.pos)
                offs.append(String(format: "%.1fs laser (%.1f %.1f %.1f) aim (%.1f %.1f %.1f)", m.chargeT, o.x, o.y, o.z, a.x, a.y, a.z))
            }
            if on { lasered += 1; lastLasered += 1 }
            if m.chargeT > 0 {
                lastFrames += 1
                if on && firstOn == nil { firstOn = lastFrames }
                if firstOn != nil {
                    held += 1
                    if on { heldOn += 1 }
                }
            }
            return !foe.alive || foe.kit.downed
        }
        if shots.count < charges {
            shots.append(String(format: "aim (%.1f %.1f %.1f) laser (%.1f %.1f %.1f)%@", lastAim.x, lastAim.y, lastAim.z,
                                lastLaser.x, lastLaser.y, lastLaser.z, lastWall ? " on a wall" : ""))
        }
        check("piloting SYLVARA, a bot holds its laser on someone through the charge and brings them down from 90 m",
              (!foe.alive || foe.kit.downed) && charges > 0 && held >= Int(0.2 / dt) && Float(heldOn) >= Float(held) * 0.9,
              String(format: "%.1f s, %d charges, the laser on them %.1f s of the last (on from %.1f s, held %.0f%% from there), %.1f s of %.1f in all (them out of its sight %.1f s); health %.0f; at each shot, from their feet (beyond, aside, up): %@",
                     tDown, charges, Float(lastLasered) * dt, Float((firstOn ?? 0)) * dt, held > 0 ? Float(heldOn) / Float(held) * 100 : 0,
                     Float(lasered) * dt, Float(charging) * dt, Float(blind) * dt, foe.health,
                     shots.joined(separator: ", ")) + (offs.isEmpty ? "" : "; off them: " + offs.joined(separator: " | ")))
        foe.alive = false

        bot.brain = nil
        game.leaveMech(bot, m, ejected: false)
        game.mechs.removeAll { $0 === m }
        put(bot, parking + float3(0, 0, -60))
    }
}
