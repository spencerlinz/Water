import Foundation
import simd

// The anti-mech suit: bought at a buy station for $15,000 on a battle royale map that has mechs. Everything they carried
// stays theirs: the main gun and the rocket launcher work in it as they do out of it, sights and all.
//
// What it changes is the sidearm's place and the knife's. With the sidearm in hand they have the pair
// (`Soldier.suitPair`): their own sidearm in the left hand on the trigger, and in the right the suit's pistol-shaped
// rocket launcher on the sights key, four small rockets and a quick reload, that drift onto a mech near the crosshair.
// Nobody aims down sights with the pair. The knife's key draws the katana (`Katana.swift`) instead.
//
// It runs on a battery. Sprinting, jumping (the thrusters' second jump the most) and the rocket pistol use it; their own
// guns and the katana don't. Flat, the suit is dead weight: half the speed anyone has, no sprint, no jump, no rocket
// pistol, no grapple, until a station charges it full again for $10,000. The drop key steps out of it, and it stays
// standing there with whatever it had; anyone not in one may climb into a suit left standing (Use), theirs or anyone's,
// and has what it had. One whose wearer falls stays standing where they fell.
//
// In it they move at half as fast again on their feet, jump three times as high, have a second jump in the air from the
// thrusters on their back, and a grapple on the melee key (`SuitMovement.swift`).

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

    // The pair: their own sidearm in the left hand, the rocket pistol in the right.
    /// The suit steadies the sidearm: its scatter from the hip, of what it is out of the suit.
    static let pairSpread: Float = 0.5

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
    // hundred jumps, or fires five hundred rockets.
    static let sprintDrain: Float = 1 / 900
    static let jumpDrain: Float = 0.0025
    static let airJumpDrain: Float = 0.004
    static let rocketDrain: Float = 0.002
    /// Flat: their speed on their feet, of anyone's.
    static let flatSpeed: Float = 0.5
    /// A full charge at a station, from flat: less as it is less run down (`suitChargePrice`).
    static let chargePrice = 10000
    /// How close to a suit standing empty one must be to climb in.
    static let enterReach: Float = 2.2
}

/// A suit standing empty: stepped out of, or left where its wearer fell. Whoever climbs in has what it had: its battery,
/// its shield and its rocket pistol as they were.
struct EmptySuit: Equatable {
    var id: Int
    var pos: float3
    var yaw: Float
    var guns: SuitGuns
}

/// The suit's rocket pistol, shield and battery, as they are now. Counted by the host; a client is told.
struct SuitGuns: Equatable {
    var rockets = Suit.rocketShots
    var rocketReload: Float = 0
    var rocketCool: Float = 0
    /// The suit's shield (`Suit.shieldMax` full), and how long till it starts to come back.
    var shield = Suit.shieldMax
    var shieldWait: Float = 0
    /// Its battery, 1 full.
    var battery: Float = 1
}

extension Soldier {
    /// The katana out, or coming or going: nothing else is in hand.
    var katanaOut: Bool { kit.suit && (katana.drawn || katana.drawT > 0) }
    /// In the suit with the sidearm in hand: the pair, the rocket pistol out beside it.
    var suitPair: Bool { kit.suit && slot == 1 && !katanaOut && grenadeInHand == 0 && throwT <= 0 }
    /// What the suit holds its own way, both arms of the drawn body out in front of its own eyes: the pair or the
    /// katana. Any other gun is held, and seen in first person, as it is out of the suit.
    var suitHeld: Bool { suitPair || katanaOut }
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
    /// They have their guns and knife, as before they put it on. On the host.
    func leaveSuit(_ s: Soldier) {
        guard role != .client, s.kit.suit, s.alive, !s.kit.downed, s.onGround, s.motion.hook == .none, s.mechID == nil else { return }
        standSuitEmpty(s)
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

    /// In they climb: as putting one on, with what that suit had. On the host.
    func enterSuit(_ s: Soldier, _ suit: EmptySuit) {
        guard role != .client, emptySuits.contains(where: { $0.id == suit.id }) else { return }
        emptySuits.removeAll { $0.id == suit.id }
        wearSuit(s, guns: suit.guns)
        s.yaw = suit.yaw
        if s === player { onSound?(.pickup) }
    }

    /// Puts it on: every gun of theirs stays theirs, and the pair comes to hand. `guns` is what the suit has (a new one,
    /// full). Someone with no sidearm gets the P9 that goes with it. On the host.
    func wearSuit(_ s: Soldier, guns: SuitGuns = SuitGuns()) {
        if !s.hasSidearm { s.give(.pistol, draw: false) }
        s.slot = 1
        s.holdingKnife = false
        s.holdingCharge = false
        s.throwAim = false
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

    /// Where a muzzle of the pair is, about, for what it fires: the sidearm out in the left hand, the rocket pistol in the
    /// right. (Drawn, the hands go where the pose puts them; this is the same everywhere.)
    func suitMuzzle(_ s: Soldier, right: Bool) -> float3 {
        let fwd = viewForward(yaw: s.yaw, pitch: s.pitch)
        let side = float3(cos(s.yaw), 0, -sin(s.yaw)) * (right ? 1 : -1)
        return s.pos + float3(0, lerp(1.4, 0.98, s.crouch), 0) + fwd * 0.72 + side * 0.22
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

    // MARK: what is in hand

    /// In the suit, every command, before what is in hand: the rocket pistol's reload runs whatever is in hand, the knife's
    /// key draws or puts away the katana, and so does picking a gun with it out. Gives back whether the katana has their
    /// hands: then no gun does anything.
    func suitHands(_ s: Soldier, cmd: inout UserCmd, dt: Float) -> Bool {
        s.holdingKnife = false
        s.suitGuns.rocketCool = Swift.max(0, s.suitGuns.rocketCool - dt)
        if s.suitGuns.rocketReload > 0 {
            s.suitGuns.rocketReload -= dt
            if s.suitGuns.rocketReload <= 0 {
                s.suitGuns.rocketReload = 0
                s.suitGuns.rockets = Suit.rocketShots
            }
        }
        // Reload tops up the pair together.
        if cmd.reload && s.suitPair && s.suitGuns.rockets < Suit.rocketShots && s.suitGuns.rocketReload <= 0 {
            s.suitGuns.rocketReload = Suit.rocketReload * (s.veteran ? Career.veteranReload : 1)
        }

        if cmd.selectSlot == 4 {
            cmd.katana = true
            cmd.selectSlot = nil
        } else if s.katana.drawn, s.katana.strike == nil, let pick = cmd.selectSlot {
            // Another weapon picked with the katana out: it goes away, and that comes up after it.
            cmd.katana = true
            cmd.selectSlot = nil
            let slot = pick == 5 ? 2 : pick
            if pick < 2 || pick == 5, s.has(slot: slot) { s.slot = slot }
        }
        // Not out of a throw under way.
        if s.throwT > 0 { cmd.katana = false }
        let wasOut = s.katana.drawn
        guard katanaLogic(s, cmd: cmd, dt: dt) else { return false }
        if !wasOut && s.katana.drawn {
            s.reloadT = 0
            s.grenadeInHand = 0
            s.throwAim = false
        } else if wasOut && !s.katana.drawn {
            s.drawT = s.weapon.drawTime
        }
        s.scoped = false
        s.adsT = 0
        s.recoil = .zero
        s.heat = Swift.max(0, s.heat - dt * 0.09)
        s.cooldown = Swift.max(0, s.cooldown - dt)
        return true
    }

    /// The pair's sights key: a rocket a press. There are no sights to bring up.
    func suitPairAim(_ s: Soldier, cmd: inout UserCmd) {
        guard s.suitPair else { return }
        s.scoped = false
        guard cmd.scopeToggle else { return }
        cmd.scopeToggle = false
        // Flat, it doesn't fire.
        guard s.suitGuns.rocketReload <= 0, s.suitGuns.rocketCool <= 0, s.suitGuns.battery > 0, s.drawT <= 0 else { return }
        if s.suitGuns.rockets > 0 {
            fireSuitRocket(s, &s.suitGuns)
        } else if role != .client {
            s.suitGuns.rocketReload = Suit.rocketReload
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
