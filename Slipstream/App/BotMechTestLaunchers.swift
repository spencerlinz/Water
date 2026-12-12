import Foundation
import simd

/// `--bot-mech-test`, the launchers (`BotLaunchers.swift`): on Big Austin, which has mechs, a bot on foot with a rifle
/// picks up a rocket launcher lying near it and the rockets beside it, and puts it away for its rifle. An enemy mech in
/// sight, it takes the launcher out, locks on and hurts the mech; out of rockets, back to the rifle. With a grenade
/// launcher it lobs frags onto a mech, and fighting someone on foot it puts the launcher away for its rifle.
extension BotMechTest {
    static func launcherBots(game: Game, map: GameMap, me: Soldier, fighters: [Soldier], station: BuyStation, parking: float3,
                             check: (String, Bool, String) -> Void) {
        let dt: Float = 1 / 60
        guard let r = game.royale else { return }
        func ground(_ p: float3) -> float3 { float3(p.x, map.world.groundHeight(at: p + float3(0, 2, 0), radius: 0.2), p.z) }
        func put(_ s: Soldier, _ p: float3) {
            s.pos = ground(p)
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
        /// Open, dry ground `d` from `c` near its level, from where someone standing sees `sees` (and, for a mech put
        /// there, it can be locked onto: its middle in sight too).
        func spot(around c: float3, distance d: Float, sees: (float3) -> [(float3, float3)]) -> float3? {
            for k in 0..<48 {
                let ang = Float(k) / 48 * 2 * .pi
                let q = ground(c + float3(cos(ang), 0, sin(ang)) * d)
                guard abs(q.y - c.y) < 2.5, map.world.waterLevel(q.x, q.z) == nil else { continue }
                if sees(q).allSatisfy({ map.world.lineOfSight($0.0, $0.1) }) { return q }
            }
            return nil
        }
        let front = float3(sin(station.yaw), 0, cos(station.yaw))
        let rocket = AmmoType.rocket.rawValue

        // A bot with a rifle, a top plate and everything else it could want, so a launcher is what is worth the walk;
        // its squad out of the way, and nobody else about.
        guard let gunner = fighters.first(where: { $0.squad != me.squad }),
              let rival = fighters.first(where: { $0.squad != me.squad && $0.squad != gunner.squad }) else {
            check("two bots of other squads for the launchers", false, "")
            return
        }
        for (k, s) in fighters.enumerated() where s.squad == gunner.squad && s !== gunner { put(s, parking + float3(Float(k), 0, -60)) }
        for (k, s) in fighters.enumerated() where s !== gunner && s !== rival && s.alive && length(s.pos - station.pos) < 250 {
            put(s, parking + float3(Float(k), 0, 60))
        }
        gunner.mechID = nil
        rival.mechID = nil
        put(gunner, station.pos + front * 30)
        gunner.kit = RoyaleKit()
        gunner.launcher = nil
        gunner.mods = [GunMods(), GunMods(), GunMods()]
        gunner.equip(.rifle, mag: WeaponDef.rifle.magazine, reserve: 0)
        let light = AmmoType.of(.rifle)
        gunner.kit.bag.add(light.item, light.item.perSpace * 2)
        gunner.kit.plate = 3
        gunner.kit.shield = gunner.kit.maxShield
        for c in Consumable.allCases { gunner.kit.bag.add(c.item, c.item.perSpace) }
        gunner.grenades = 3
        gunner.money = 0
        gunner.drawT = 0
        let brain = BotBrain(soldier: gunner)
        gunner.brain = brain

        // A rocket launcher lying a few metres off, and two rockets beside it.
        let side = normalize(cross(front, float3(0, 1, 0)))
        let at = ground(gunner.pos + side * 6 + front * 2)
        r.addLoot(LootItem(type: .gun, gun: .rocketLauncher, pos: at))
        r.addLoot(LootItem(type: .rockets, count: 2, pos: ground(at + float3(0.5, 0, 0.3))))
        let tPick = step(25) { gunner.launcher == .rocketLauncher && gunner.kit.ammo[rocket] >= 2 }
        check("on a map with mechs, a bot with a rifle picks up a rocket launcher lying near, and the rockets beside it",
              gunner.launcher == .rocketLauncher && gunner.kit.ammo[rocket] >= 2,
              String(format: "%.1f s; launcher %@, loaded %d, %d rockets carried, mode %@", tPick, gunner.launcher.map { WeaponDef.def($0).name } ?? "none",
                     gunner.mag[2], gunner.kit.ammo[rocket], brain.royaleMind.mode))
        let tAway = step(6) { gunner.slot == 0 && gunner.drawT <= 0 }
        check("with no mech to fight, it puts the launcher away for its rifle", gunner.slot == 0 && gunner.launcher == .rocketLauncher,
              String(format: "%.1f s, slot %d", tAway, gunner.slot))

        // An enemy mech standing in the street in sight: the rocket launcher comes out, locks on and hurts it.
        let seat = Mech.Kind.standard.spec.hipHeight + Mech.Kind.standard.spec.waist
        let eyeUp = Body.standEye
        func mechSeen(from p: float3) -> (float3) -> [(float3, float3)] {
            { q in [(p + float3(0, eyeUp, 0), q + float3(0, seat + 0.6 * Mech.size, 0)), (p + float3(0, eyeUp, 0), q + float3(0, seat, 0))] }
        }
        guard let mechAt = [70, 60, 80, 50, 90].lazy.compactMap({ spot(around: gunner.pos, distance: Float($0), sees: mechSeen(from: gunner.pos)) }).first else {
            check("open ground in sight of the bot to put an enemy mech on", false, "")
            return
        }
        let theirs = Mech(id: 93, owner: rival.id, squad: rival.squad, at: mechAt, yaw: 0)
        theirs.dropT = 0
        theirs.pos.y = game.mechGround(mechAt + float3(0, 3, 0))
        theirs.features.insert(.armor)
        theirs.health = theirs.maxHealth
        game.mechs.append(theirs)
        rival.brain = nil
        put(rival, mechAt)
        game.boardMech(rival, theirs)
        let hull = theirs.health
        let toMech = theirs.pos - gunner.pos
        gunner.yaw = atan2(-toMech.x, -toMech.z)
        brain.reset()
        let rocketsBefore = gunner.mag[2] + gunner.kit.ammo[rocket]
        var tookOut: Float?, locked = false, fired = 0
        var t: Float = 0
        var wasFlying = false
        // `BOT_LAUNCHER_TRACE=1`: the bot's weapon, sights and lock, twice a second.
        let trace = ProcessInfo.processInfo.environment["BOT_LAUNCHER_TRACE"] != nil
        var traceT: Float = 0
        _ = step(30) {
            t += dt
            if tookOut == nil && gunner.slot == 2 { tookOut = t }
            let flying = game.projectiles.contains { $0.kind == .rocket && $0.shooter == gunner.id }
            if flying && !wasFlying { fired += 1 }
            wasFlying = flying
            if game.projectiles.contains(where: { $0.kind == .rocket && $0.shooter == gunner.id && $0.target != nil }) { locked = true }
            traceT += dt
            if trace && traceT >= 0.5 {
                traceT = 0
                print(String(format: "  t %.1f slot %d draw %.2f scoped %d ads %.2f lock %.2f on %d mag %d carried %d reload %.2f target %d los %d mode %@ %.0f m, hull %.0f",
                             t, gunner.slot, gunner.drawT, gunner.scoped ? 1 : 0, gunner.adsT, gunner.lockT, gunner.lockMech ?? -1, gunner.mag[2], gunner.kit.ammo[rocket],
                             gunner.reloadT, brain.target?.id ?? -1, brain.hasLOS ? 1 : 0, brain.royaleMind.mode, length(theirs.pos - gunner.pos), theirs.health))
            }
            return gunner.mag[2] + gunner.kit.ammo[rocket] == 0 && !flying
        }
        check("an enemy mech in sight, it takes the rocket launcher out, locks on and hurts the mech",
              tookOut != nil && locked && theirs.health < hull - 1500,
              String(format: "out after %.1f s, %d rockets fired (%d carried), locked %@, hull %.0f to %.0f, %.0f m off",
                     tookOut ?? -1, fired, rocketsBefore, "\(locked)", hull, theirs.health, length(theirs.pos - gunner.pos)))
        let tBack = step(6) { gunner.slot == 0 && gunner.drawT <= 0 }
        check("out of rockets, it goes back to its rifle", gunner.slot == 0 && gunner.mag[2] + gunner.kit.ammo[rocket] == 0,
              String(format: "%.1f s, slot %d", tBack, gunner.slot))

        // An underbarrel launcher on its AK and six frags, closer in: it lobs them onto the mech.
        gunner.remove(slot: 2)
        var underbarrel = GunMods()
        underbarrel.underbarrel = 1
        gunner.equip(.rifle, mag: 30, reserve: 90, mods: underbarrel)
        gunner.grenades = 6
        gunner.slot = 0
        gunner.drawT = 0
        if let lobFrom = [42, 50, 35, 58].lazy.compactMap({ d in spot(around: theirs.pos, distance: Float(d), sees: { q in mechSeen(from: q)(theirs.pos) }) }).first {
            put(gunner, lobFrom)
            let to = theirs.pos - gunner.pos
            gunner.yaw = atan2(-to.x, -to.z)
            brain.reset()
            let before = theirs.health
            var lobbed: Float?
            _ = step(15) {
                if lobbed == nil && gunner.grenades < 6 { lobbed = 0 }
                return theirs.health < before - 1350 || gunner.grenades == 0
            }
            _ = step(3)
            check("with an underbarrel launcher, it lobs frags onto an enemy mech and hurts it",
                  lobbed != nil && gunner.grenades < 6 && theirs.health < before - 400,
                  String(format: "%d frags fired, hull %.0f to %.0f, %.0f m off", 6 - gunner.grenades, before, theirs.health, length(theirs.pos - gunner.pos)))
        } else {
            check("open ground in sight of the mech for the underbarrel launcher", false, "")
        }

        // The mech gone, and its pilot on foot in front of the bot: the launcher goes away for the rifle.
        game.leaveMech(rival, theirs, ejected: false)
        game.mechs.removeAll { $0 === theirs }
        gunner.grenades = 4
        gunner.slot = 2
        gunner.drawT = 0
        gunner.mag[0] = WeaponDef.rifle.magazine
        let ahead = viewForward(yaw: gunner.yaw, pitch: 0)
        do {
            let foot = spot(around: gunner.pos, distance: 30, sees: { q in [(gunner.eye, q + float3(0, 1.3, 0))] }) ?? ground(gunner.pos + ahead * 30)
            put(rival, foot)
            let to = foot - gunner.pos
            gunner.yaw = atan2(-to.x, -to.z)
            brain.reset()
            var shot = false
            let tGun = step(8) {
                if gunner.slot == 0 && gunner.drawT <= 0 && gunner.triggerHeld { shot = true }
                return shot
            }
            check("fighting someone on foot, it puts the launcher away and shoots with its rifle", gunner.slot == 0 && shot,
                  String(format: "%.1f s, slot %d, rival health %.0f", tGun, gunner.slot, rival.health))
        }
        gunner.brain = nil
        gunner.alive = false
        rival.alive = false
    }
}
