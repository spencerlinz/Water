import Foundation
import simd

// Bots and the launchers (`Launchers.swift`), in a battle royale on a map with mechs. A bot on foot that has a long gun
// picks up a rocket or grenade launcher it comes across (a short way round, after plates and its first gun), rockets
// for the rocket launcher when it is low, and frags the more for a grenade launcher (`BotRoyale.lootValue`). With money
// to spare and an enemy mech near, it buys one at a station, or rockets for it (`launcherTrip`).
//
// Fighting someone in an enemy mech within reach, it takes the launcher in hand. The rocket launcher comes up to the eye
// and is held on the mech's hull until it locks, then fires, and the next rocket goes in; the grenade launcher is
// lobbed, led ahead of a mech on the move, as fast as it fires. Out of rounds, or fighting someone on foot, the main gun
// comes back out. In a quiet moment it loads an empty rocket launcher, if it has rockets and there are enemy mechs about.

extension BotBrain {
    /// How far off a bot fires each launcher at a mech: the rocket launcher as far as it sees a pilot (it locks on and
    /// homes); the grenade launcher where its lob still lands near where it was aimed.
    static let rocketReach: Float = 150
    static let grenadeReach: Float = 75
    /// Seconds it holds the sights on a mech it can't lock onto (part hidden), up close, before firing straight anyway.
    static let unlockedAfter: Float = 3

    /// Whether the launcher it carries has something to fire: a rocket in it or carried, or frags for the grenade
    /// launcher.
    var launcherLoaded: Bool {
        guard let k = me.launcher else { return false }
        return k == .rocketLauncher ? me.mag[2] > 0 || me.kit.ammo[AmmoType.rocket.rawValue] > 0 : me.grenades > 0
    }

    /// How far off it takes on someone in a mech with its launcher, if it has one with something to fire. Not while the
    /// ring is coming: that outranks the fight, and the gun runs quicker than a launcher up to the eye.
    var launcherReach: Float? {
        guard let k = me.launcher, !me.kit.suit, launcherLoaded, !royaleMind.ringUrgent else { return nil }
        return k == .rocketLauncher ? BotBrain.rocketReach : BotBrain.grenadeReach
    }

    /// The gun to go back to from the launcher: the main gun while it has rounds, else the sidearm, else the main gun.
    var gunToGoBackTo: Int {
        if me.primary != nil && me.mag[0] + me.reserve[0] > 0 { return 0 }
        return me.hasSidearm ? 1 : 0
    }

    /// The nearest this bot fires a launcher at a mech from, so as not to be caught in its own blast against the hull.
    static func launcherClosest(_ m: Mech) -> Float { m.spec.radius + 7 }

    /// Fighting `t`, who is in the enemy mech `m`: the launcher, if it has one with something to fire and the mech is in
    /// its reach (once in hand, it keeps it out and gets back into reach rather than swapping back and forth). Aims and
    /// fires it, and moves. False when the gun is the thing: then the caller fights as it would.
    func launcherFight(_ g: Game, _ t: Soldier, _ m: Mech, cmd: inout UserCmd, dt: Float, desiredMove: inout float2) -> Bool {
        guard g.mode == .royale, let kind = me.launcher, !me.kit.suit, launcherLoaded, !royaleMind.ringUrgent, m.landed, !m.wrecked, m.squad != me.squad else {
            launcherAim = 0
            return false
        }
        let off = float2(m.pos.x - me.pos.x, m.pos.z - me.pos.z)
        let flat = length(off)
        let reach = kind == .rocketLauncher ? BotBrain.rocketReach : BotBrain.grenadeReach
        let closest = BotBrain.launcherClosest(m)
        let holding = me.slot == 2 && !me.holdingKnife && me.grenadeInHand == 0
        guard holding || (flat > closest && flat < reach) else {
            launcherAim = 0
            return false
        }
        if !holding {
            cmd.selectSlot = 5
            launcherAim = 0
        }
        let skillAim = aim
        let right = float2(cos(aimYaw), -sin(aimYaw))
        let away = flat > 0.01 ? -off / flat : float2(1, 0)

        // Where to aim: the middle of the hull for a rocket (the lock does the rest); for a grenade, the pitch that lobs
        // it there, ahead of where the mech is going by as long as it flies.
        let hull = BotBrain.hullPoint(m, g)
        var wantYaw: Float
        var wantPitch: Float
        var inReach = true
        if kind == .rocketLauncher {
            let to = hull - me.eye
            wantYaw = atan2(-to.x, -to.z)
            wantPitch = asin(simd_clamp(to.y / Swift.max(length(to), 0.01), -1, 1))
        } else {
            var aimAt = hull - float3(0, 0.3 * Mech.size, 0)
            var lob: Float?
            for _ in 0..<2 {
                let to = aimAt - me.eye
                let x = length(float2(to.x, to.z))
                lob = BotBrain.lobPitch(x: x, y: to.y, speed: Launchers.grenadeSpeed)
                guard let p = lob else { break }
                let flight = x / Swift.max(Launchers.grenadeSpeed * cos(p), 1)
                aimAt = hull - float3(0, 0.3 * Mech.size, 0) + float3(m.vel.x, 0, m.vel.z) * flight * 0.85
            }
            let to = aimAt - me.eye
            wantYaw = atan2(-to.x, -to.z)
            if let p = lob {
                // The launcher sends it off a little above the line of the sights (`launcherLogic`).
                wantPitch = p - 0.04 * cos(p)
            } else {
                wantPitch = 0.7
                inReach = false
            }
        }
        // A little off, the less the better the bot; a rocket's lock forgives it, a lob far less.
        let err = aimErr * (kind == .rocketLauncher ? 0.4 : 0.25)
        wantYaw += err.x - me.recoil.x
        wantPitch += err.y - me.recoil.y * 0.3
        turn(toYaw: wantYaw, toPitch: wantPitch, dt: dt, rate: skillAim.turnRate)
        let yawDelta = abs(wrapAngle(wantYaw - aimYaw))
        let pitchDelta = abs(wantPitch - aimPitch)
        let onIt = yawDelta < Swift.max(0.02, 2.5 / Swift.max(flat, 1)) && pitchDelta < Swift.max(0.02, 2 / Swift.max(flat, 1))

        // Footwork: out of its own blast, into reach, otherwise a slow step side to side (no roll of the dice: the
        // same on every Mac and every run).
        let side: Float = sin(g.time * 0.7 + Float(me.id) * 1.3) > 0 ? 1 : -1
        if flat < closest {
            desiredMove = away
        } else if flat > reach || !inReach || !g.world.lineOfSight(me.eye, hull) {
            desiredMove = followPath(to: m.pos, game: g, dt: dt)
        } else {
            desiredMove = right * side * (movement >= 2 ? 0.45 : 0)
        }
        let ready = holding && me.drawT <= 0 && me.reloadT <= 0 && reaction <= 0 && flat > closest && flat < reach * 1.15 && inReach
        if kind == .rocketLauncher {
            // Sights up and held on it; fired once locked (or, up close with the lock not taking, after a while).
            if !me.scoped && holding && me.drawT <= 0 { cmd.scopeToggle = true }
            if me.mag[2] == 0 {
                if me.reloadT <= 0 && me.kit.ammo[AmmoType.rocket.rawValue] > 0 && holding && me.drawT <= 0 { cmd.reload = true }
                launcherAim = 0
            } else if ready && me.scoped && me.adsT >= 0.9 && onIt {
                launcherAim += dt
                let locked = me.lockT >= Launchers.lockTime && me.lockMech == m.id
                let straight = launcherAim > BotBrain.unlockedAfter && flat < 60 && me.lockMech == nil
                if (locked || straight) && me.cooldown <= 0 && !me.triggerHeld {
                    cmd.fire = true
                    launcherAim = 0
                }
            }
        } else {
            if me.scoped { cmd.scopeToggle = true }
            if ready && onIt && me.cooldown <= 0 && !me.triggerHeld && me.grenades > 0 { cmd.fire = true }
        }
        cmd.firePressed = cmd.fire
        return true
    }

    /// Not fighting: the launcher put away for the gun, unless it is a mech it lost sight of a moment ago; an empty
    /// rocket launcher taken out and loaded first, with rockets to load and enemy mechs about. With the ring coming, only
    /// put away. True when it has seen to what is in hand.
    func launcherQuiet(_ g: Game, cmd: inout UserCmd) -> Bool {
        // (Never in the middle of a heal: taking something else in hand would stop it.)
        guard g.mode == .royale, let kind = me.launcher, !me.kit.suit, me.grenadeInHand == 0, !me.holdingKnife, me.kit.using == nil else { return false }
        let urgent = g.royale != nil && royaleMind.ringUrgent
        let mechAbout = !urgent && (target.map { $0.alive && $0.mechID != nil && lastSeenAge < 3 } ?? false)
        if me.slot == 2 && mechAbout && launcherLoaded { return true }
        let enemyMechs = g.mechs.contains { $0.landed && !$0.wrecked && $0.squad != me.squad }
        let toLoad = !urgent && kind == .rocketLauncher && me.mag[2] == 0 && me.kit.ammo[AmmoType.rocket.rawValue] > 0 && enemyMechs && lastSeenAge > 4
        if toLoad {
            if me.slot != 2 { cmd.selectSlot = 5 } else if me.reloadT <= 0 && me.drawT <= 0 { cmd.reload = true }
            return true
        }
        if me.slot == 2 && (me.reloadT <= 0 || urgent) && me.has(slot: gunToGoBackTo) {
            cmd.selectSlot = gunToGoBackTo
            return true
        }
        return me.slot == 2 && me.reloadT > 0 && !urgent
    }

    /// Fighting `t` (in the mech `m`, or on foot) with an underbarrel launcher on the gun in hand and frags to fire:
    /// at a mech whenever it is in a lob's reach and not too close, at someone on foot past arm's length only now and
    /// then. The gun is lifted to the lob's pitch, led ahead of a mech on the move, and the launcher fired once it is
    /// there. True while it is doing that (the gun's own aim and fire wait).
    func underbarrelFight(_ g: Game, _ t: Soldier, _ m: Mech?, dt: Float, cmd: inout UserCmd) -> Bool {
        underbarrelWait -= dt
        let w = me.weapon
        guard !me.kit.suit, me.slot < 2, me.grenadeInHand == 0, !me.holdingKnife, me.mods[me.slot].hasLauncher(on: w), me.grenades > 0,
              me.drawT <= 0, me.reloadT <= 0, reaction <= 0, !(g.royale != nil && royaleMind.ringUrgent) else {
            underbarrelLob = 0
            return false
        }
        var aimAt = m.map { mm in BotBrain.hullPoint(mm, g) - float3(0, mm.isPhasm && (mm.phasm.low > 0.05 || mm.phasm.attached) ? 0 : 0.3 * Mech.size, 0) } ?? t.pos + float3(0, 0.3, 0)
        let base = aimAt
        let flat = length(float2(aimAt.x - me.pos.x, aimAt.z - me.pos.z))
        let closest: Float = m.map(BotBrain.launcherClosest) ?? 14
        guard flat > closest, flat < BotBrain.grenadeReach, g.world.lineOfSight(me.eye, aimAt + float3(0, 0.5, 0)) else {
            underbarrelLob = 0
            return false
        }
        if underbarrelLob == 0 {
            guard m != nil || underbarrelWait <= 0, me.underbarrelCool <= 0 else { return false }
        }
        var lob: Float?
        let vel = m?.vel ?? t.vel
        for _ in 0..<2 {
            let to = aimAt - me.eye
            let x = length(float2(to.x, to.z))
            lob = BotBrain.lobPitch(x: x, y: to.y, speed: Launchers.grenadeSpeed)
            guard let p = lob else { break }
            let flight = x / Swift.max(Launchers.grenadeSpeed * cos(p), 1)
            aimAt = base + float3(vel.x, 0, vel.z) * flight * 0.85
        }
        guard let p = lob else {
            underbarrelLob = 0
            return false
        }
        let to = aimAt - me.eye
        let wantYaw = atan2(-to.x, -to.z) + aimErr.x * 0.25
        // It leaves a little above the line of the sights (`fireUnderbarrel`).
        let wantPitch = p - 0.04 * cos(p) + aimErr.y * 0.25
        underbarrelLob += dt
        if me.scoped { cmd.scopeToggle = true }
        turn(toYaw: wantYaw, toPitch: wantPitch, dt: dt, rate: aim.turnRate)
        if abs(wrapAngle(wantYaw - aimYaw)) < 0.03 && abs(wantPitch - aimPitch) < 0.03 {
            cmd.attachment = true
            underbarrelLob = 0
            underbarrelWait = m != nil ? 0 : 7 + Float(me.id % 5)
        } else if underbarrelLob > 1.5 {
            underbarrelLob = 0
            underbarrelWait = 4
        }
        return true
    }

    /// The pitch that lobs something leaving at `speed` onto a point `x` off on the flat and `y` up (falling as a
    /// grenade does), on the flatter of the two arcs; nil if it can't get there.
    static func lobPitch(x: Float, y: Float, speed v: Float) -> Float? {
        let g = Body.gravity
        guard x > 0.5 else { return y >= 0 ? 1.2 : -1.2 }
        let v2 = v * v
        let disc = v2 * v2 - g * (g * x * x + 2 * y * v2)
        guard disc >= 0 else { return nil }
        return atan((v2 - disc.squareRoot()) / (g * x))
    }

    /// A trip to a station for a launcher or rockets for it: with an enemy mech near, a long gun, money to spare once
    /// `keep` is put by, and a station not far. Not in the suit, nor with a mech of its own.
    func launcherTrip(_ g: Game, keep: Int) -> (station: BuyStation, code: Int)? {
        guard g.royaleRules.mechs, !me.kit.suit, me.primary != nil, me.mechID == nil, g.ownMech(me) == nil, let r = g.royale else { return nil }
        guard g.mechs.contains(where: { $0.landed && !$0.wrecked && $0.squad != me.squad && length($0.pos - me.pos) < 300 }) else { return nil }
        let code: Int
        if me.launcher == nil && me.money >= WeaponDef.rocketLauncher.price + keep + 1500 {
            code = RoyaleShopItem.rocketLauncher.rawValue
        } else if me.launcher == .rocketLauncher && me.kit.ammo[AmmoType.rocket.rawValue] + me.mag[2] < 2 && me.money >= 500 + keep + 1000 {
            code = RoyaleShopItem.rockets.rawValue
        } else {
            return nil
        }
        let st = r.stations.filter { length(float2($0.pos.x - me.pos.x, $0.pos.z - me.pos.z)) < 300 && (!g.downpourMode || g.stationSide($0) == me.squad) }
            .min { length($0.pos - me.pos) < length($1.pos - me.pos) }
        return st.map { ($0, code) }
    }
}
