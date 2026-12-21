import Foundation
import simd

// The anti-mech suit: bought at a buy station for $15,000 on a battle royale map that has mechs. Putting it on, the
// main gun goes down at the wearer's feet.
//
// It runs on a battery. Sprinting, jumping (the thrusters' second jump the most) and both guns use it; the katana
// doesn't, though a jump with it out still does. Flat, the suit is dead weight: half the speed anyone has, no sprint, no
// jump, no guns, no grapple, until a station charges it full again for $10,000. The drop key steps out of it, and it
// stays standing there with whatever it had; anyone not in one may climb into a suit left standing (Use), theirs or
// anyone's, and has what it had. One whose wearer falls stays standing where they fell.
//
// In it they move at half as fast again on their feet, jump three times as high, have a second jump in the air from the
// thrusters on their back, and a grapple on the swap key (`SuitMovement.swift`). Nobody aims down sights in it: the
// view is over the right shoulder, and both guns are always out, converging on what the middle of the view meets. The
// left hand has an uzi on the trigger, for people; the right a pistol-shaped rocket launcher on the sights key, four
// small rockets and a quick reload, that drift onto a mech near the crosshair.

enum Suit {
    static let price = 15000

    // On their feet
    /// Ground speeds (jog, sprint, crouch) and the slide are this many times anyone's.
    static let speedScale: Float = 1.5
    /// And the feet push harder, so the doubled speed comes as quickly.
    static let accelScale: Float = 2.4
    /// A jump three times as high: the speed off the ground goes up by √3.
    static let jumpHeight: Float = 3 * Body.jumpHeight
    static let jumpSpeed: Float = (2 * Body.gravity * jumpHeight).squareRoot()
    /// The thrusters' second jump in the air: about 2.4 m more from wherever it starts, turned the way the stick
    /// points (most of the speed, and at least `airJumpPush`).
    static let airJumps = 1
    static let airJumpSpeed: Float = 9
    static let airJumpSteer: Float = 0.75
    static let airJumpPush: Float = 9
    static let slideBoostSpeed: Float = 17
    static let slideMaxSpeed: Float = 27
    /// The fastest across the ground outside a skydive: what a grapple threw them at, carried on.
    static let maxHorizontal: Float = 34
    static let swimScale: Float = 1.5

    // The grapple
    static let grappleRange: Float = 45
    /// The hook flies out this fast: the whole range in 0.3 s.
    static let hookSpeed: Float = 150
    /// Holding on, it hauls them toward the hook this hard, until they come at `grappleSpeed` along the rope.
    static let grapplePull: Float = 72
    static let grappleSpeed: Float = 28
    /// Nothing about it takes them past this.
    static let grappleTopSpeed: Float = 33
    /// Of the speed across the rope, the share lost each second: they swing, and come in.
    static let grappleSwingLoss: Float = 1.2
    /// Steering on the rope: up to this much speed the way the stick points, gained this fast.
    static let grappleSteerSpeed: Float = 6
    static let grappleSteer: Float = 22
    /// Hooked from the ground: up off it at least this fast.
    static let grappleHop: Float = 4.5
    /// Close enough to the point to let go, and the lift over the top when it was above them.
    static let grappleArrive: Float = 2.2
    static let grapplePop: Float = 6.5
    /// It lets go after this long, stretched past this length, or turned away from past this angle off the view.
    static let grappleMaxTime: Float = 3
    static let grappleBreakLength: Float = 58
    static let grappleBreakCos: Float = cos(105 * Float.pi / 180)
    /// Pulled into a wall below a ledge in this reach: up and over it.
    static let grappleLedgeReach: Float = 2.2
    static let grappleCooldown: Float = 4
    /// Missed, or reeled back in before it bit.
    static let grappleMissCooldown: Float = 1.2
    /// On a mech: reeled right up to the hull and held there this close to where it bit, for this long at most.
    static let mechRideReach: Float = 2.6
    static let mechRideTime: Float = 3
    /// Where the rope is tied on them, above the feet (the right forearm, about).
    static let ropeHeight: Float = 1.2

    // The view: through its wearer's own eyes (`Presenter.suitCamera`); what it aims from.
    static let pivotHeight: Float = Body.standEye
    static let pivotCrouch: Float = Body.crouchEye
    static let pivotSide: Float = 0
    /// From the drawn head's joint to its eyes: ahead, and up.
    static let eyesAhead: Float = 0.11
    static let eyesUp: Float = 0.08
    /// Watching someone in the suit over their shoulder: how far behind, and how far up and out to the right of their eyes.
    static let cameraBack: Float = 3.0
    static let watchLift: Float = 0.25
    static let watchSide: Float = 0.8

    // The uzi, in the left hand: the SMG's royale damage at a faster rate, its own 32 rounds.
    static let uzi = WeaponDef(
        kind: .smg, name: "UZI", model: "uzi",
        damage: 22, headMultiplier: 3, rangeFalloff: 0.1,
        interval: 0.055, automatic: true, magazine: 32, reserve: 0,
        reloadTime: 1.6, drawTime: 0, price: 0,
        spreadBase: 0.0085, spreadMove: 0.008, heatPerShot: 0.0009, heatMax: 0.009, kick: 0,
        moveScale: 1, killReward: 600, armorPen: 0.45,
        modelScale: 1, modelRotation: .identity, gripOffset: .zero,
        muzzle: float3(0.2, 0.05, 0), support: .zero, viewOffset: .zero, viewYaw: 0)
    /// Added to the uzi's scatter in the air.
    static let uziAirSpread: Float = 0.004

    // The rocket pistol, in the right hand.
    static let rocketShots = 4
    static let rocketInterval: Float = 0.4
    static let rocketReload: Float = 2.2
    /// Its own armour, four bars of 25: it takes a blow before their health does (`suitAbsorb`), in place of the
    /// shield plate (set aside while the suit is on), and comes back by itself once they have gone `shieldDelay`
    /// without being hurt, a bar a second, on the battery: four bars from empty take `shieldBatteryCost` of it. Flat,
    /// it doesn't come back. Health is for health packs, as ever.
    static let shieldMax: Float = 100
    static let shieldBars = 4
    static let shieldDelay: Float = 10
    static let shieldRefill: Float = 25
    static let shieldBatteryCost: Float = 0.012
    static let rocketSpeed: Float = 70
    /// How fast a rocket turns onto the mech it drifts toward, in radians a second: gently (a launcher's lock turns at
    /// 2.4), and how far off the crosshair a mech may be to be the one.
    static let rocketTurn: Float = 1.2
    static let rocketCone: Float = 0.14
    static let rocketRange: Float = 350
    /// What one does going off: to a mech, and a small blast to people round it.
    /// (Half what it once was, as every rocket's against a mech is.)
    static let rocketVsMech: Float = 350
    static let rocketBlast: Float = 3.2
    static let rocketVsSoldier: Float = 40
    static let rocketName = "ROCKET PISTOL"

    // The battery, 1 full: what each thing takes of it. A full one sprints for fifteen minutes, or makes four
    // hundred jumps, or fires about sixty-six hundred rounds, or five hundred rockets.
    static let sprintDrain: Float = 1 / 900
    static let jumpDrain: Float = 0.0025
    static let airJumpDrain: Float = 0.004
    static let uziDrain: Float = 0.00015
    static let rocketDrain: Float = 0.002
    /// Flat: their speed on their feet, of anyone's.
    static let flatSpeed: Float = 0.5
    /// A full charge at a station, from flat: less as it is less run down (`suitChargePrice`).
    static let chargePrice = 10000
    /// How close to a suit standing empty one must be to climb in.
    static let enterReach: Float = 2.2
}

/// A suit standing empty: stepped out of, or left where its wearer fell. Whoever climbs in has what it had: its battery,
/// its shield and its guns as they were.
struct EmptySuit: Equatable {
    var id: Int
    var pos: float3
    var yaw: Float
    var guns: SuitGuns
}

/// The suit's two guns, as they are now. Counted by the host; a client is told.
struct SuitGuns: Equatable {
    var uziMag = Suit.uzi.magazine
    var uziReload: Float = 0
    var uziCool: Float = 0
    var rockets = Suit.rocketShots
    var rocketReload: Float = 0
    var rocketCool: Float = 0
    /// The suit's shield (`Suit.shieldMax` full), and how long till it starts to come back.
    var shield = Suit.shieldMax
    var shieldWait: Float = 0
    /// Its battery, 1 full.
    var battery: Float = 1
}

extension Game {
    // MARK: the shield

    /// What a soldier's shield takes of a blow before their health does: in the suit, the suit's own armour; out of
    /// it, in a royale, the shield their plate holds. Gives back what is left for their health.
    func shieldAbsorb(_ v: Soldier, _ dmg: Float) -> Float {
        if v.kit.suit { return suitAbsorb(v, dmg) }
        return mode == .royale ? royaleAbsorb(v, dmg) : dmg
    }

    /// The anti-mech suit's shield takes what it can of a blow, and any blow puts off its coming back.
    func suitAbsorb(_ v: Soldier, _ dmg: Float) -> Float {
        guard v.kit.suit, dmg > 0 else { return dmg }
        v.suitGuns.shieldWait = Suit.shieldDelay
        let soaked = Swift.min(v.suitGuns.shield, dmg)
        v.suitGuns.shield -= soaked
        return dmg - soaked
    }

    /// Every tick in the suit, on the host: the armour comes back once they have gone long enough unhurt, while the
    /// battery lasts, and runs it down as it does.
    func suitShieldTick(_ s: Soldier, dt: Float) {
        guard role != .client else { return }
        if s.suitGuns.shieldWait > 0 {
            s.suitGuns.shieldWait = Swift.max(0, s.suitGuns.shieldWait - dt)
        } else if s.suitGuns.shield < Suit.shieldMax && s.suitGuns.battery > 0 {
            let filled = Swift.min(Suit.shieldMax, s.suitGuns.shield + Suit.shieldRefill * dt)
            s.suitGuns.battery = Swift.max(0, s.suitGuns.battery - (filled - s.suitGuns.shield) / Suit.shieldMax * Suit.shieldBatteryCost)
            s.suitGuns.shield = filled
        }
    }

    // MARK: buying

    /// Whether a soldier may put the suit on now: on a map with mechs, not wearing one, not in a mech.
    func canBuySuit(_ s: Soldier) -> Bool {
        royaleRules.mechs && !s.kit.suit && s.mechID == nil
    }

    // MARK: the battery

    /// Whether the suit they're in has charge left. (Out of one, nothing to run down.)
    func suitPowered(_ s: Soldier) -> Bool { !s.kit.suit || s.suitGuns.battery > 0 }

    /// Runs the battery down by so much. The host counts it; a client is told.
    func drainSuit(_ s: Soldier, _ amount: Float) {
        guard role != .client, s.kit.suit else { return }
        s.suitGuns.battery = Swift.max(0, s.suitGuns.battery - amount)
    }

    /// Whether a station may charge their suit now: wearing one that isn't full.
    func canChargeSuit(_ s: Soldier) -> Bool { s.kit.suit && s.suitGuns.battery < 0.995 }

    /// What charging their suit full costs: the full price for as much of the battery as is gone, to the $50 above.
    func suitChargePrice(_ s: Soldier) -> Int {
        Game.priceForShare(Suit.chargePrice, of: 1 - s.suitGuns.battery)
    }

    /// So much of a full price, to the $50 above (at least $50 for anything at all).
    static func priceForShare(_ full: Int, of share: Float) -> Int {
        let raw = Float(full) * simd_clamp(share, 0, 1)
        // (Less a cent: a tenth used is $1,000, not $1,050 because a tenth isn't quite a tenth in floating point.)
        return raw <= 0.5 ? 0 : Swift.max(50, Int(((raw - 0.01) / 50).rounded(.up)) * 50)
    }

    // MARK: stepping out, and climbing in

    /// The drop key in the suit: out they step, on their feet, and it stays standing where they were, with what it had.
    /// They have their sidearm and knife, as before they put it on. On the host.
    func leaveSuit(_ s: Soldier) {
        guard role != .client, s.kit.suit, s.alive, !s.kit.downed, s.onGround, s.motion.hook == .none, s.mechID == nil else { return }
        standSuitEmpty(s)
        s.slot = 1
        s.drawT = 0
        if s === player { onSound?(.pickup) }
    }

    /// Takes the suit off them and leaves it standing where they are, facing where they faced.
    func standSuitEmpty(_ s: Soldier) {
        guard s.kit.suit else { return }
        nextSuitID += 1
        var guns = s.suitGuns
        guns.shieldWait = 0
        emptySuits.append(EmptySuit(id: nextSuitID, pos: s.pos, yaw: s.yaw, guns: guns))
        s.kit.suit = false
        s.katana = KatanaState()
        s.motion.hook = .none
        s.motion.airJumps = 0
        s.heat = 0
    }

    /// The suit standing empty nearest them, in reach, that they could climb into.
    func suitToEnter(_ s: Soldier) -> EmptySuit? {
        guard royaleRules.mechs, s.alive, !s.kit.downed, !s.kit.suit, s.mechID == nil, !s.kit.aboard else { return nil }
        return emptySuits.filter { length($0.pos - s.pos) < Suit.enterReach }.min { length($0.pos - s.pos) < length($1.pos - s.pos) }
    }

    /// In they climb: as putting one on (the main gun down at their feet), with what that suit had. On the host.
    func enterSuit(_ s: Soldier, _ suit: EmptySuit) {
        guard role != .client, emptySuits.contains(where: { $0.id == suit.id }) else { return }
        emptySuits.removeAll { $0.id == suit.id }
        wearSuit(s, guns: suit.guns)
        s.yaw = suit.yaw
        if s === player { onSound?(.pickup) }
    }

    /// Puts it on: the main gun and any launcher go down at their feet, and the suit's guns are as given (a new one's,
    /// full). On the host.
    func wearSuit(_ s: Soldier, guns: SuitGuns = SuitGuns()) {
        if let old = s.primary {
            if let r = royale { r.addLoot(LootItem(type: .gun, gun: old, count: s.gunLootCount(slot: 0), pos: s.pos + float3(0.4, 0.05, 0))) }
            s.remove(slot: 0)
        }
        if let old = s.launcher {
            if let r = royale { r.addLoot(LootItem(type: .gun, gun: old, pos: s.pos + float3(-0.4, 0.05, 0))) }
            s.remove(slot: 2)
        }
        s.kit.suit = true
        s.suitGuns = guns
        s.katana = KatanaState()
        s.scoped = false
        s.adsT = 0
        s.reloadT = 0
        s.drawT = 0
        s.grenadeInHand = 0
        s.throwT = 0
        s.lockMech = nil
        s.lockT = 0
        s.heat = 0
        s.recoil = .zero
        s.motion.hook = .none
        s.motion.grappleCool = 0
        s.motion.airJumps = 0
    }

    // MARK: aiming

    /// Where the suit's view turns about, over the right shoulder: kept out of a wall they stand against.
    func suitPivot(_ s: Soldier, at base: float3? = nil) -> float3 {
        let p = base ?? s.pos
        let right = float3(cos(s.yaw), 0, -sin(s.yaw))
        let head = p + float3(0, lerp(Body.standEye, Body.crouchEye, s.crouch), 0)
        let want = p + float3(0, lerp(Suit.pivotHeight, Suit.pivotCrouch, s.crouch), 0) + right * Suit.pivotSide
        let off = want - head
        let len = length(off)
        if len > 1e-3, let h = world.raycast(origin: head, dir: off / len, maxT: len + 0.25) {
            return head + off / len * Swift.max(h.t - 0.25, 0)
        }
        return want
    }

    /// What the middle of the suit's view meets: where its guns converge and its hook goes, like `mechAim`. `solid`
    /// goes by what can be stood on rather than what is drawn, and `soldiers` counts people in the way.
    func suitAim(_ s: Soldier, range: Float = 400, soldiers withSoldiers: Bool = true, solid: Bool = false) -> float3 {
        let o = suitPivot(s)
        let fwd = viewForward(yaw: s.yaw, pitch: s.pitch)
        let wall = solid ? world.raycast(origin: o, dir: fwd, maxT: range) : world.shotCast(origin: o, dir: fwd, maxT: range)
        var best = wall?.t ?? range
        if withSoldiers {
            for t in soldiers where t !== s && t.alive && t.mechID == nil && !t.kit.aboard && isEnemy(t, s) {
                if let (d, _) = hitTest(t, origin: o, dir: fwd, maxT: best) { best = d }
            }
        }
        for m in mechs where m.landed && m.id != s.mechID {
            if let d = mechHit(m, origin: o, dir: fwd, maxT: best) { best = d }
        }
        return o + fwd * best
    }

    /// Where a suit gun's muzzle is, about, for what it fires: the uzi out in the left hand, the rocket pistol in the
    /// right. (Drawn, the hands go where the pose puts them; this is the same everywhere.)
    func suitMuzzle(_ s: Soldier, right: Bool) -> float3 {
        let fwd = viewForward(yaw: s.yaw, pitch: s.pitch)
        let side = float3(cos(s.yaw), 0, -sin(s.yaw)) * (right ? 1 : -1)
        return s.pos + float3(0, lerp(1.4, 0.98, s.crouch), 0) + fwd * 0.72 + side * 0.22
    }

    /// The uzi's scatter: tight standing, wider on the move and in the air, and opening up through a long burst.
    func suitSpread(_ s: Soldier) -> Float {
        let speed = length(float2(s.vel.x, s.vel.z))
        var spread = Suit.uzi.spreadBase + Suit.uzi.spreadMove * saturate((speed - 1.5) / 10)
        if !s.onGround { spread += Suit.uziAirSpread }
        return spread + s.heat
    }

    /// The enemy mech a rocket pistol's rocket would drift onto: the one nearest the middle of the view, within a
    /// small cone of it (or its own breadth), in range and in sight. No sights, no lock: it only bends toward it.
    func suitRocketTarget(_ s: Soldier) -> Int? {
        let o = suitPivot(s)
        let fwd = viewForward(yaw: s.yaw, pitch: s.pitch)
        var best: (id: Int, off: Float)?
        for m in mechs where m.landed && !m.wrecked && m.squad != s.squad && !m.cloaked {
            let centre = m.shownPos + float3(0, m.spec.hipHeight + m.spec.waist, 0)
            let to = centre - o
            let d = length(to)
            guard d > 3, d < Suit.rocketRange else { continue }
            let off = acos(simd_clamp(dot(to / d, fwd), -1, 1))
            guard off < Swift.max(Suit.rocketCone, atan(m.spec.radius * 1.3 / d)), best.map({ off < $0.off }) ?? true else { continue }
            guard world.lineOfSight(o, centre) || world.lineOfSight(o, m.shownPos + float3(0, m.spec.hipHeight * 0.6, 0)) else { continue }
            best = (m.id, off)
        }
        return best?.id
    }

    // MARK: the guns

    /// Both guns, every command, in place of the gun in hand: the uzi on the trigger, the rocket pistol on the sights
    /// key, Reload topping both up. No sights come up, nothing else is taken in hand.
    func suitWeapons(_ s: Soldier, cmd: UserCmd, dt: Float) {
        var g = s.suitGuns
        s.scoped = false
        s.adsT = 0
        s.drawT = 0
        s.reloadT = 0
        s.grenadeInHand = 0
        s.recoil = .zero
        if !cmd.fire { s.heat = Swift.max(0, s.heat - dt * 0.09) }

        // Reloading: each empties into one by itself; Reload tops up whichever isn't full.
        if g.uziReload > 0 {
            g.uziReload -= dt
            if g.uziReload <= 0 {
                g.uziReload = 0
                g.uziMag = Suit.uzi.magazine
            }
        }
        if g.rocketReload > 0 {
            g.rocketReload -= dt
            if g.rocketReload <= 0 {
                g.rocketReload = 0
                g.rockets = Suit.rocketShots
            }
        }
        if cmd.reload {
            if g.uziMag < Suit.uzi.magazine && g.uziReload <= 0 { startSuitReload(s, &g) }
            if g.rockets < Suit.rocketShots && g.rocketReload <= 0 { g.rocketReload = Suit.rocketReload }
        }

        // Flat, neither gun fires.
        let powered = g.battery > 0
        // The uzi: as fast as its rate allows at any frame rate, the time between shots carried over.
        g.uziCool -= dt
        if cmd.fire && g.uziReload <= 0 && powered {
            var shots = 0
            while g.uziCool <= 0 && shots < 3 {
                if g.uziMag <= 0 {
                    if role != .client { startSuitReload(s, &g) }
                    break
                }
                fireUzi(s, &g)
                g.uziCool += Suit.uzi.interval
                shots += 1
            }
        }
        if !cmd.fire || g.uziReload > 0 { g.uziCool = Swift.max(g.uziCool, 0) }

        // The rocket pistol: a rocket a press.
        g.rocketCool = Swift.max(0, g.rocketCool - dt)
        if cmd.scopeToggle && g.rocketReload <= 0 && g.rocketCool <= 0 && powered {
            if g.rockets > 0 {
                fireSuitRocket(s, &g)
            } else if role != .client {
                g.rocketReload = Suit.rocketReload
            }
        }
        s.triggerHeld = cmd.fire
        s.suitGuns = g
    }

    private func startSuitReload(_ s: Soldier, _ g: inout SuitGuns) {
        g.uziReload = Suit.uzi.reloadTime * (s.veteran ? Career.veteranReload : 1)
        onSound?(.reload(own: s === player))
        onNetEvent?(.reload(soldier: UInt8(clamping: s.id)))
    }

    private func fireUzi(_ s: Soldier, _ g: inout SuitGuns) {
        let w = Suit.uzi
        statsShots += 1
        // A client only feels it: the host counts the rounds (and the battery) and decides what it hit.
        if role != .client {
            g.uziMag -= 1
            g.battery = Swift.max(0, g.battery - Suit.uziDrain)
        }
        s.heat = Swift.min(s.heat + w.heatPerShot, w.heatMax)
        s.anim.fireKick = 1
        s.anim.muzzleFlash = 0.05
        onSound?(.shot(.smg, s.pos, own: s === player))
        noiseEvents.append((s.pos, s.team, 0))
        if role == .client { return }
        let muzzle = suitMuzzle(s, right: false)
        let aim = suitAim(s)
        var dir = length(aim - muzzle) > 1.5 ? normalize(aim - muzzle) : viewForward(yaw: s.yaw, pitch: s.pitch)
        let spread = suitSpread(s)
        let ang = randf(0, 2 * .pi), rad = spread * randf(0, 1).squareRoot()
        let side = normalize(cross(dir, abs(dir.y) > 0.98 ? float3(1, 0, 0) : float3(0, 1, 0)))
        let up = cross(side, dir)
        dir = normalize(dir + side * (cos(ang) * rad) + up * (sin(ang) * rad))
        traceSuitShot(s, w, from: muzzle, dir: dir)
    }

    /// A round from the uzi: the first thing in its way takes it, as any bullet.
    private func traceSuitShot(_ s: Soldier, _ w: WeaponDef, from o: float3, dir: float3) {
        let maxRange: Float = 300
        let wall = world.shotCast(origin: o, dir: dir, maxT: maxRange)
        var best = wall?.t ?? maxRange
        var victim: Soldier?
        var zone = 0
        for t in soldiers where t !== s && t.alive && isEnemy(t, s) && !t.kit.aboard && t.mechID == nil {
            if let (d, z) = hitTest(t, origin: o, dir: dir, maxT: best) {
                best = d
                victim = t
                zone = z
            }
        }
        var struck: Mech?
        for m in mechs where m.landed && m.squad != s.squad {
            if let d = mechHit(m, origin: o, dir: dir, maxT: best) {
                best = d
                struck = m
                victim = nil
            }
        }
        // Another suit's katana on guard may turn it aside (`katanaGlance`).
        if let v = victim, let glance = katanaGlance(v, hit: o + dir * best, dir: dir) {
            effects.addTracer(from: o, to: glance)
            onNetEvent?(.shot(soldier: UInt8(clamping: s.id), weapon: UInt8(WeaponKind.smg.rawValue), muzzle: o, end: glance))
            return
        }
        let end = o + dir * best
        statsShotDist += best
        if victim != nil { statsHits += 1 }
        effects.addTracer(from: o, to: end)
        onNetEvent?(.shot(soldier: UInt8(clamping: s.id), weapon: UInt8(WeaponKind.smg.rawValue), muzzle: o, end: end))
        if let m = struck {
            damageMech(m, w.royale.damage * Mech.smallArms, by: s, at: end, from: end - dir * 2, zoned: true, parry: true)
            onSound?(.impact(end, metal: true))
        } else if let v = victim {
            applyDamage(v, from: s, weapon: w, zone: zone, distance: best, dir: dir)
            effects.addHitSmoke(at: end, dir: -dir, headshot: zone == 0)
            onSound?(.hit(end))
            onNetEvent?(.hitSmoke(pos: end, dir: -dir, headshot: zone == 0))
        } else if let h = wall {
            effects.addImpact(at: h.position, normal: h.normal, metal: h.isMetal)
            onSound?(.impact(h.position, metal: h.isMetal))
            onNetEvent?(.impact(pos: h.position, normal: h.normal, metal: h.isMetal))
        }
    }

    private func fireSuitRocket(_ s: Soldier, _ g: inout SuitGuns) {
        g.rocketCool = Suit.rocketInterval
        s.anim.rocketFlash = 0.08
        s.anim.rocketKick = 1
        onSound?(.shot(.heavyPistol, s.pos, own: s === player))
        noiseEvents.append((s.pos, s.team, 0))
        // A client only feels it: the host fires it and says where it goes.
        if role == .client { return }
        g.rockets -= 1
        g.battery = Swift.max(0, g.battery - Suit.rocketDrain)
        if g.rockets <= 0 { g.rocketReload = Suit.rocketReload * (s.veteran ? Career.veteranReload : 1) }
        let muzzle = suitMuzzle(s, right: true)
        let aim = suitAim(s)
        let dir = length(aim - muzzle) > 2 ? normalize(aim - muzzle) : viewForward(yaw: s.yaw, pitch: s.pitch)
        let target = suitRocketTarget(s)
        let kind = Projectile.Kind.suitRocket
        let r = Projectile(kind: kind, pos: muzzle, vel: dir * Suit.rocketSpeed, shooter: s.id, mech: -1, life: kind.life, target: target)
        projectiles.append(r)
        onNetEvent?(.rocket(kind: kind.rawValue, pos: muzzle, vel: r.vel, target: target.map { UInt8(truncatingIfNeeded: $0) } ?? 255))
        onNetEvent?(.suitShot(soldier: UInt8(clamping: s.id), rocket: true))
    }
}
