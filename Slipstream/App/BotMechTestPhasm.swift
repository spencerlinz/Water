import Foundation
import simd

/// `--bot-mech-test`, PHASM (`MechPhasm.swift`, `BotPhasm.swift`): a bot that would rather have one saves up for it,
/// buys it and climbs in. Hearing a fight beyond a tall building, it goes up the building's wall and waits there, still,
/// until it cloaks. Someone coming into sight it opens on with the pistol, and out of rounds it blinks away.
extension BotMechTest {
    static func phasmBots(game: Game, map: GameMap, me: Soldier, fighters: [Soldier], station: BuyStation, parking: float3,
                          check: (String, Bool, String) -> Void) {
        let dt: Float = 1 / 60
        let world = map.world
        func put(_ s: Soldier, _ p: float3) {
            s.pos = float3(p.x, world.groundHeight(at: p + float3(0, 2, 0), radius: 0.2), p.z)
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
        guard let bot = fighters.first(where: { b in b.squad != me.squad && b.id % 12 == 9 && !armed(b.squad) }) else {
            check("a bot that would rather have PHASM", false, "")
            return
        }
        for (k, s) in fighters.enumerated() where s.squad == bot.squad && s !== bot { s.brain = nil; put(s, parking + float3(Float(k), 0, -40)) }
        let brain = BotBrain(soldier: bot)
        bot.brain = brain
        put(bot, station.pos + front * 30)
        bot.money = Mech.Spec.phasm.price + 600
        let tBuy = step(60) { game.ownMech(bot) != nil }
        let bought = game.ownMech(bot)
        check("a bot that would rather have PHASM saves for it, walks to a station and buys one", bought?.isPhasm == true && bot.money == 600
              && brain.mechChoice == .phasm, String(format: "%.0f s, soldier %d, $%d left", tBuy, bot.id, bot.money))
        let tBoard = step(40) { bot.mechID != nil }
        guard let m = game.mech(piloting: bot), m.isPhasm else {
            check("the bot climbs into its PHASM once it lands", false, String(format: "after %.0f s", tBoard))
            return
        }
        check("the bot climbs into its PHASM once it lands", true, String(format: "%.0f s", tBoard))
        _ = step(m.spec.embarkTime + 0.2)
        // Its cloak and cluster grenades, as a bot with the money buys them (`mechShopping`).
        m.features.formUnion([.cloak, .cluster])

        // A tall building with open ground in front of it; the bot 22 m out from its wall, and a fight heard beyond it.
        // Tall enough for it to wait on the wall itself, watching the street (`phasmAmbush` stops climbing 22 m up): on
        // a lower one it goes over the top onto the roof, where the edge hides the street from it.
        let site = PhasmTest.wallSite(game, near: [station.pos] + (game.royale?.stations.map(\.pos) ?? []), out: 22, clear: 40, tall: 30...60)
            ?? PhasmTest.wallSite(game, near: [station.pos] + (game.royale?.stations.map(\.pos) ?? []), out: 22, clear: 40, tall: 25...40)
            ?? PhasmTest.wallSite(game, near: [station.pos] + (game.royale?.stations.map(\.pos) ?? []), out: 22, clear: 40, tall: 16...40)
        guard let s = site else {
            check("a tall building with open ground in front of it, for the bot's PHASM to climb", false, "")
            return
        }
        // (The ring round where it is now, held wide open: outside it, it would rightly hurry in and not wait on a wall.)
        let ring = game.royale.map { ($0.radius, $0.center, $0.shrinking, $0.nextRadius, $0.nextCenter) }
        defer { if let r = ring { (game.royale!.radius, game.royale!.center, game.royale!.shrinking, game.royale!.nextRadius, game.royale!.nextCenter) = r } }
        game.royale?.radius = 1e5
        game.royale?.center = float2(s.stand.x, s.stand.z)
        game.royale?.shrinking = false
        game.royale?.nextRadius = 1e5
        game.royale?.nextCenter = float2(s.stand.x, s.stand.z)
        m.pos = s.stand
        m.vel = .zero
        m.yaw = atan2(s.n.x, s.n.z)
        m.legYaw = m.yaw
        brain.aimYaw = m.yaw
        brain.target = nil
        brain.lastSeenPos = nil
        // Put down here, its bot starts afresh: not still waiting on whatever it went up by the station.
        brain.mechMind.phasm = PhasmMind()
        let beyond = s.wall - s.n * 40
        var highest: Float = 0, clung = false
        // What it hears from the first frame: not whatever it heard before it was put here.
        brain.heardPos = beyond
        brain.heardAge = 0
        let tUp = step(30) {
            brain.heardPos = beyond
            brain.heardAge = 0
            highest = Swift.max(highest, m.pos.y - s.stand.y)
            if m.clinging { clung = true }
            return highest > 12 && (brain.mechMind.phasm.mode == .wait)
        }
        check("hearing a fight beyond a building, a bot in PHASM goes up its wall and waits there",
              clung && highest > 12 && brain.mechMind.phasm.mode == .wait,
              String(format: "%.0f s, %.0f m up, mode %@", tUp, highest, "\(brain.mechMind.phasm.mode)")
                + (clung && highest > 12 ? "" : String(format: "; in it %d, climbing in %.2f, leaving %d, low %.1f, moved %.1f m, %.1f m/s, facing %.2f rad off square to the wall",
                    bot.mechID == m.id ? 1 : 0, m.embarkT, m.leaving ? 1 : 0, m.phasm.low, length(m.pos - s.stand), m.speed, abs(wrapAngle(brain.aimYaw - atan2(s.n.x, s.n.z))))
                    + String(format: "; making for %.1f m off on a wall %.2f rad from this one's", length(brain.mechMind.phasm.wallAt - m.pos),
                             acos(simd_clamp(dot(brain.mechMind.phasm.wallNormal, s.n), -1, 1)))))
        let tCloak = step(8) { m.cloaked }
        check("and keeps still there until it cloaks", m.cloaked && m.phasm.attached, String(format: "%.1f s", tCloak))

        // Someone comes out on the open ground below: it opens on them with the pistol, and out of rounds blinks away.
        guard let foe = fighters.first(where: { $0.squad != bot.squad && $0.squad != me.squad && $0.mechID == nil && !$0.kit.suit && game.ownMech($0) == nil }) else {
            check("someone to come into its sight", false, "")
            return
        }
        foe.brain = nil
        // (Where it can see them from where it waits: no ledge or tree between. Out from the wall it is on, from under
        // where it is, not where it was put: it may have gone along the wall, or up another, before it settled. Failing
        // that, anywhere round it on open ground it sees.)
        var out = m.clinging ? float3(m.phasm.normal.x, 0, m.phasm.normal.z) : s.n
        out = length(out) > 0.3 ? normalize(out) : s.n
        let along = float3(-out.z, 0, out.x)
        // (The ground as the street's, not an awning or ledge under it: as `PhasmTest.wallSite` finds it.)
        func groundAt(_ q: float3) -> Float { game.mechGround(float3(q.x, (world.terrain?.height(q.x, q.z) ?? 0) + 2, q.z)) }
        let foot = float3(m.pos.x, 0, m.pos.z) + out * 3
        let under = float3(foot.x, groundAt(foot), foot.z)
        let ahead = [Float(32), 28, 36, 24, 42, 20, 50, 60, 70].flatMap { d in
            [Float(0), 6, -6, 12, -12, 20, -20, 30, -30, 40, -40].map { under + out * d + along * $0 } }
        let about = [Float(30), 22, 40, 50, 60].flatMap { d in (0..<24).map { i -> float3 in
            let a = Float(i) / 24 * 2 * .pi
            return under + float3(cos(a), 0, sin(a)) * d
        } }
        func clearAt(_ q: float3) -> Bool {
            let g = groundAt(q)
            let chest = float3(q.x, g + 1.2, q.z)
            return abs(g - under.y) < 3 && map.world.waterLevel(q.x, q.z) == nil
                && map.world.lineOfSight(m.pos + out * 2.5, chest) && map.world.lineOfSight(bot.eye, chest)
                && map.world.foliage.cover(bot.eye, chest) < 0.05
        }
        guard let spot = ahead.first(where: clearAt) ?? about.first(where: clearAt) else {
            check("someone to come into its sight: open ground it sees", false,
                  String(format: "none 20 to 70 m from it; it is %.0f m up, %.0f m from where it was put, its eye %.1f m out from it", m.pos.y - under.y,
                         length(float2(m.pos.x - s.stand.x, m.pos.z - s.stand.z)), dot(bot.eye - m.pos, out)))
            return
        }
        put(foe, spot)
        foe.kit = RoyaleKit()
        foe.health = 100
        // Kept standing, to see it through: its pistol kills with a shot.
        foe.god = true
        let rounds = m.phasm.ammo
        var shot = false, blinked = false
        var fromFoe: Float = length(m.pos - foe.pos)
        var diary: [String] = []
        var frame = 0
        var lastAmmo = m.phasm.ammo, farShotgun = 0
        let tFight = step(14) {
            if frame % 60 == 0 {
                diary.append(String(format: "%@ los %d clear %d tgt %d at %.0fm %@ cloak %.1f", "\(brain.mechMind.phasm.mode)", brain.hasLOS ? 1 : 0,
                                    map.world.lineOfSight(m.pos + out * 2.5, foe.pos + float3(0, 1.2, 0)) ? 1 : 0, brain.target?.id ?? -1, length(m.pos - foe.pos),
                                    m.phasm.pistol ? "pistol" : "shotgun", m.phasm.cloak))
            }
            frame += 1
            if m.phasm.ammo < lastAmmo {
                // Each shot: the shotgun only in its reach.
                if !m.phasm.pistol && length(m.pos - foe.pos) > BotBrain.phasmShotgunReach + 3 { farShotgun += 1 }
            }
            lastAmmo = m.phasm.ammo
            if m.phasm.ammo < rounds { shot = true }
            if m.phasm.blinkT > 0 {
                blinked = true
                fromFoe = length(m.phasm.blinkTo - foe.pos) - length(m.phasm.blinkFrom - foe.pos)
            }
            return shot && blinked
        }
        check("someone coming into sight it opens on with the pistol, and out of rounds it blinks away from them",
              shot && blinked && fromFoe > 3, String(format: "%.1f s, shot %@, blinked %@, %.0f m further from them", tFight, "\(shot)", "\(blinked)", fromFoe) + (shot && blinked ? "" : String(format: "; out from the wall %.1f m, %.1f m up, what is in the way %.1f m off; each second: ", dot(m.pos - s.wall, s.n), m.pos.y - s.stand.y,
                                                                                                        map.world.raycast(origin: m.pos + float3(0, 2, 0), dir: normalize(foe.pos - m.pos), maxT: 90)?.t ?? -1) + diary.joined(separator: " | ")))
        check("it never fires the shotgun at someone out of its reach", farShotgun == 0, "\(farShotgun) shots too far")
        // Wherever someone stands, one of its loads fires at them: it changes to the pistol inside the shotgun's reach.
        check("it changes to the pistol before the shotgun is out of reach, and back with room between",
              BotBrain.phasmToShotgun < BotBrain.phasmToPistol && BotBrain.phasmToPistol < BotBrain.phasmShotgunReach,
              String(format: "to the shotgun inside %.0f m, the pistol past %.0f m, the shotgun's reach %.0f m", BotBrain.phasmToShotgun, BotBrain.phasmToPistol, BotBrain.phasmShotgunReach))
        // Someone a long way off, in sight: the pistol, not the shotgun (which would do nothing there).
        let farSpots = [Float(150), 120, 180, 100, 220, 80].flatMap { d in (0..<24).map { i -> float3 in
            let a = Float(i) / 24 * 2 * .pi
            return float3(m.pos.x + cos(a) * d, m.pos.y, m.pos.z + sin(a) * d)
        } }
        var seenSpots = 0, clearSpots = 0
        func chestAt(_ q: float3) -> float3 { float3(q.x, map.world.groundHeight(at: float3(q.x, 400, q.z), radius: 0.2) + 1.2, q.z) }
        if let far = farSpots.first(where: { q in
            let chest = chestAt(q)
            guard map.world.lineOfSight(bot.eye, chest) else { return false }
            seenSpots += 1
            guard map.world.foliage.cover(bot.eye, chest) < 0.05 else { return false }
            clearSpots += 1
            return true
        }).map(chestAt) {
            let far = far - float3(0, 1.2, 0)
            put(foe, far)
            foe.alive = true
            foe.health = 100
            (m.phasm.ammo, m.phasm.reloadT, m.phasm.blinkCool) = (m.pistolRounds, 0, 0)
            brain.royaleMind.hurt = 0
            var pistolShots = 0, shotgunShots = 0
            lastAmmo = m.phasm.ammo
            let tFar = step(10) {
                if m.phasm.ammo < lastAmmo { if m.phasm.pistol { pistolShots += 1 } else { shotgunShots += 1 } }
                lastAmmo = m.phasm.ammo
                return pistolShots >= 2
            }
            check("someone \(Int(length(foe.pos - m.pos))) m off it changes to the pistol and shoots; never the shotgun",
                  pistolShots >= 2 && shotgunShots == 0, String(format: "%.1f s, %d pistol, %d shotgun shots", tFar, pistolShots, shotgunShots))
        } else {
            check("someone a long way off in its sight, to shoot with the pistol", false,
                  "no clear spot 80 to 220 m out: \(seenSpots) of \(farSpots.count) in its line of sight, \(clearSpots) of those clear of leaves; it is \(Int(m.pos.y - s.stand.y)) m up, at \(Int(m.pos.x)), \(Int(m.pos.z))")
        }
        foe.god = false
        foe.alive = false

        bot.brain = nil
        game.leaveMech(bot, m, ejected: false)
        game.mechs.removeAll { $0 === m }
        put(bot, parking + float3(0, 0, -60))
    }
}
