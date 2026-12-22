import Foundation
import simd

// The anti-mech suit's katana (`Tools/build_katana.py`): a 70 cm curved blade with a thin laser lit along its edge. The
// knife's key (the swap key, Q, tapped twice) in the suit puts the guns away and draws it, two-handed; that or a gun's
// key again, it goes back and the gun comes out. The
// grapple moves to the melee key (V) in the suit, which has no knife.
//
// The trigger cuts, a press a cut, and the cuts run on into combos:
// - On the ground, three: a cut straight down, a sweep from high on the right across to high on the left, and a spin
//   with the blade out that cuts all the way round. A press within `comboWindow` of a cut ending carries on; any later
//   and it starts again at the first. A press during a cut is kept for when it ends.
// - In the air, two: a sweep across, then a cleave down that drives them down with it. Then no more until they land.
//
// What it does:
// - To people, a cut takes 75 in a team match and 110 in a battle royale (the spin's turn 60 and 90), through armour
//   and shields as the knife's does; someone knocked down is finished by one.
// - To a mech, a cut takes 900, the spin 700, against the standard mech's 6000 to 12000: a suit that gets in close and
//   stays there takes one apart, and up close is where a mech's cannon can't follow it.
// - Reach is 2.9 m from the eye, over each cut's own arc; the spin all the way round. Walls stop it.
// - The ground's first two cuts close on someone in front (within 4.5 m, in a 20 degree cone) with a short dash.
//
// The host decides what each cut hits; `NetEvent.katana` tells everyone else a cut has started, to show it, and the
// soldier's state carries whether it is out (`SoldierState.moveKatana`).

enum Katana {
    static let name = "KATANA"
    static let model = "katana"
    /// Drawing it, or putting it away.
    static let drawTime: Float = 0.3
    static let reach: Float = 2.9
    static let damage: Float = 75
    static let royaleDamage: Float = 110
    static let spinDamage: Float = 60
    static let royaleSpinDamage: Float = 90
    static let vsMech: Float = 900
    static let spinVsMech: Float = 700
    static let armorPen: Float = 0.85
    static let killReward = 1500
    /// After a cut ends, how long the next press has to carry the combo on.
    /// On guard, the share of the bullets that would hit them that glance off the blade instead, from wherever they come.
    static let deflectShare: Float = 0.7
    /// The air's first cut throws them forward, this fast along the ground (and a little up).
    static let airLaunch: Float = 11
    static let airLaunchLift: Float = 3
    static let comboWindow: Float = 0.55
    /// The dash into a ground cut: toward someone this close in front, this fast, for this long.
    static let lungeRange: Float = 4.5
    static let lungeCos: Float = cos(20 * Float.pi / 180)
    static let lungeSpeed: Float = 11
    static let lungeTime: Float = 0.12
    /// The air cleave drives them down at least this fast.
    static let cleaveDrop: Float = 14

    /// The cuts. The ground combo runs down, diagonal, spin; the air one sweep, cleave.
    enum Strike: UInt8, CaseIterable {
        case down = 0, diagonal = 1, spin = 2, airSweep = 3, airCleave = 4

        /// How long it takes, and when in it (as a share of that) it cuts.
        var duration: Float {
            switch self {
            case .down: return 0.42
            case .diagonal: return 0.4
            case .spin: return 0.58
            case .airSweep: return 0.36
            case .airCleave: return 0.44
            }
        }
        var cuts: [Float] {
            switch self {
            case .spin: return [0.3, 0.5, 0.7]
            case .airCleave: return [0.5]
            default: return [0.45]
            }
        }
        /// The rays a cut sweeps, as turns off the view (yaw right, pitch up), at the moment it cuts.
        var fan: [(yaw: Float, pitch: Float)] {
            var out: [(yaw: Float, pitch: Float)] = []
            switch self {
            case .down, .airCleave:
                // Straight down through the middle: a tall, narrow fan.
                for y: Float in [-0.18, 0, 0.18] {
                    for p: Float in [0.55, 0.3, 0.05, -0.2, -0.45, -0.7] { out.append((y, p)) }
                }
            case .diagonal:
                // From high on the right across to high on the left, falling a little in the middle.
                for k in 0...10 {
                    let y = -0.8 + Float(k) * 0.16
                    let sag: Float = 0.25 * (1 - abs(y))
                    out.append((y, 0.35 - sag))
                    out.append((y, 0.05 - sag))
                }
            case .airSweep:
                for k in 0...10 {
                    let y = -0.8 + Float(k) * 0.16
                    for p: Float in [0.2, -0.1, -0.4] { out.append((y, p)) }
                }
            case .spin:
                // All the way round, at the chest and lower.
                for k in 0..<20 {
                    let y = Float(k) * .pi / 10
                    out.append((y, 0.05))
                    out.append((y, -0.3))
                }
            }
            return out
        }
        var airborne: Bool { self == .airSweep || self == .airCleave }
    }
}

/// What is heard of it: drawn (or put away), and a cut through the air.
enum KatanaSound: UInt8 {
    /// A bullet off the blade on guard: a sharp ring of steel.
    case draw, swing, deflect
}

/// The katana on a soldier: out or not (and coming or going), the cut under way and how far into it, where the combo
/// has got to, and a press kept for when the cut ends.
struct KatanaState: Equatable {
    var drawn = false
    /// Over 0 while it comes out (or goes away).
    var drawT: Float = 0
    var strike: Katana.Strike?
    var t: Float = 0
    /// The ground combo's next cut (0, 1, 2), and how long is left to carry it on.
    var comboStep = 0
    var comboT: Float = 0
    /// Cuts made since they left the ground.
    var airStrikes = 0
    /// How many of the cut's own cuts (`Strike.cuts`) have been made.
    var cutsMade = 0
    var queued = false
    /// The dash into a cut.
    var lungeT: Float = 0
    var lungeDir = float3.zero
    /// Who this cut has struck already (soldiers' and mechs' ids): each once a cut, however many times its blade
    /// passes (the spin's three).
    var struck: Set<Int> = []
    var struckMechs: Set<Int> = []
    /// On guard (right click held, the katana out and no cut under way): bullets glance off it (`katanaGlance`).
    var guarding = false
    /// Coming down from the air's cleave: where they land, the ground cracks (`katanaLanding`).
    var cleaving = false

    /// How far round the spin has turned them, for the body drawn (0 to 2 pi), or 0.
    var spinTurn: Float {
        guard strike == .spin else { return 0 }
        return 2 * .pi * smoothstep(0.12, 0.88, t / Katana.Strike.spin.duration)
    }
}

extension Game {
    /// In the suit, every command, before its guns (`suitHands`): `cmd.katana` draws or puts away the katana; with it out, the trigger cuts.
    /// Returns whether the katana is in their hands (then the guns don't fire).
    func katanaLogic(_ s: Soldier, cmd: UserCmd, dt: Float) -> Bool {
        var k = s.katana
        defer { s.katana = k }
        if s.katanaFooting { k.airStrikes = 0 }
        // Down from a cleave: the ground cracks where they land.
        if k.cleaving && s.onGround {
            k.cleaving = false
            katanaLanding(s)
        }
        k.drawT = Swift.max(0, k.drawT - dt)
        k.comboT = Swift.max(0, k.comboT - dt)
        if cmd.katana && k.strike == nil {
            k.drawn.toggle()
            k.drawT = Katana.drawTime
            k.queued = false
            k.comboStep = 0
            onSound?(.katana(.draw, s.pos, own: s === player))
        }
        // A cut a click: the trigger going down, as a semi-automatic gun's (a held trigger doesn't run the combo on by
        // itself). The trigger is the katana's to keep track of while it is out or being put away; the guns', after.
        let pressed = cmd.fire && !s.triggerHeld
        // On guard while right click is held, the katana out and still; a cut drops the guard till it ends.
        defer { k.guarding = k.drawn && k.drawT <= 0 && k.strike == nil && cmd.katanaGuard }
        guard k.drawn else {
            k.cleaving = false
            if k.drawT > 0 { s.triggerHeld = cmd.fire }
            return k.drawT > 0
        }
        s.triggerHeld = cmd.fire

        // The dash into a ground cut.
        if k.lungeT > 0 {
            k.lungeT -= dt
            let along = Swift.max(0, Katana.lungeSpeed - dot(float3(s.vel.x, 0, s.vel.z), k.lungeDir))
            s.vel += k.lungeDir * Swift.min(along, Katana.lungeSpeed * dt * 12)
        }

        // A click while it is still coming out, or during a cut, is kept: it cuts as the draw or the cut ends.
        if pressed {
            if k.strike == nil && k.drawT <= 0 {
                startCut(s, &k)
            } else {
                k.queued = true
            }
        }
        if k.strike == nil && k.queued && k.drawT <= 0 {
            k.queued = false
            startCut(s, &k)
        }
        if let strike = k.strike {
            k.t += dt
            let u = k.t / strike.duration
            while k.cutsMade < strike.cuts.count && u >= strike.cuts[k.cutsMade] {
                if role != .client { cut(s, strike, &k) }
                k.cutsMade += 1
            }
            if u >= 1 {
                k.strike = nil
                k.comboT = Katana.comboWindow
                if k.queued && k.drawT <= 0 {
                    k.queued = false
                    startCut(s, &k)
                }
            }
        }
        return true
    }

    /// The next cut: on the ground the combo's next (or its first again, if the last ended a while ago); in the air,
    /// the sweep then the cleave, and then nothing until they land.
    private func startCut(_ s: Soldier, _ k: inout KatanaState) {
        let strike: Katana.Strike
        if s.katanaFooting {
            if k.comboT <= 0 { k.comboStep = 0 }
            strike = [Katana.Strike.down, .diagonal, .spin][k.comboStep % 3]
            k.comboStep = (k.comboStep + 1) % 3
        } else {
            guard k.airStrikes < 2 else { return }
            strike = k.airStrikes == 0 ? .airSweep : .airCleave
            k.airStrikes += 1
        }
        k.strike = strike
        k.t = 0
        k.cutsMade = 0
        k.struck = []
        k.struckMechs = []
        k.cleaving = strike == .airCleave
        if strike == .airCleave { s.vel.y = Swift.min(s.vel.y, -Katana.cleaveDrop) }
        // The air's first cut throws them forward with it, at least this fast, and a little up.
        if strike == .airSweep {
            let fwd = float3(-sin(s.yaw), 0, -cos(s.yaw))
            let along = Swift.max(Katana.airLaunch, dot(float3(s.vel.x, 0, s.vel.z), fwd))
            s.vel = float3(fwd.x * along, Swift.max(s.vel.y, Katana.airLaunchLift), fwd.z * along)
        }
        // On a mech's hull, each cut keeps them up there a while longer (`grappleSlice` lets go once a ride has gone on
        // `Suit.mechRideTime`): they can cut as long as they keep cutting.
        if s.motion.hookRide > 0 { s.motion.hookRide = Swift.min(s.motion.hookRide, 0.05) }
        if s.onGround && (strike == .down || strike == .diagonal), let dir = katanaLunge(s) {
            k.lungeDir = dir
            k.lungeT = Katana.lungeTime
        }
        onSound?(.katana(.swing, s.pos, own: s === player))
        onNetEvent?(.katana(soldier: UInt8(clamping: s.id), strike: strike.rawValue))
    }

    /// On a client: someone else's cut, to show.
    func showKatanaCut(_ s: Soldier, strike code: UInt8) {
        guard let strike = Katana.Strike(rawValue: code) else { return }
        s.katana.drawn = true
        s.katana.drawT = 0
        s.katana.strike = strike
        s.katana.cleaving = strike == .airCleave
        s.katana.t = 0
        s.katana.cutsMade = strike.cuts.count
        onSound?(.katana(.swing, s.pos, own: false))
    }

    /// Someone else's cut, run on to its end where it is only shown (a client's view of the others).
    func stepOthersKatana(dt: Float) {
        for s in soldiers where s !== player && s.katana.strike != nil {
            s.katana.t += dt
            if let strike = s.katana.strike, s.katana.t >= strike.duration { s.katana.strike = nil }
        }
        // Theirs down from a cleave: the crack where they land, as their host has them land.
        for s in soldiers where s !== player && s.katana.cleaving && s.onGround {
            s.katana.cleaving = false
            katanaLanding(s)
        }
    }

    /// Someone in front, close, on the ground with them: the way to dash.
    private func katanaLunge(_ s: Soldier) -> float3? {
        let fwd = float3(-sin(s.yaw), 0, -cos(s.yaw))
        var best: (Float, float3)?
        for t in soldiers where t.alive && t !== s && isEnemy(t, s) && t.mechID == nil && !t.kit.aboard {
            var to = t.pos - s.pos
            to.y = 0
            let d = length(to)
            guard d > 1.2, d < Katana.lungeRange, dot(to / d, fwd) > Katana.lungeCos, abs(t.pos.y - s.pos.y) < 1.2 else { continue }
            if best.map({ d < $0.0 }) ?? true { best = (d, to / d) }
        }
        return best?.1
    }

    /// One cut, on the host: its rays from the eye, each stopped by what it meets first; everyone and every mech it
    /// reaches takes it once.
    private func cut(_ s: Soldier, _ strike: Katana.Strike, _ k: inout KatanaState) {
        let eye = s.eye
        var hitSoldiers = k.struck, hitMechs = k.struckMechs
        let before = (hitSoldiers.count, hitMechs.count)
        var struckWall: (float3, float3)?
        for f in strike.fan {
            let yaw = strike == .spin ? s.yaw + f.yaw : s.yaw - f.yaw
            let dir = viewForward(yaw: yaw, pitch: (strike == .spin ? 0 : s.pitch * 0.5) + f.pitch)
            var best = world.shotCast(origin: eye, dir: dir, maxT: Katana.reach)?.t ?? Katana.reach
            let wallT = best
            glassStruck(from: eye, dir: dir, len: wallT)
            var who: Soldier?
            var mech: Mech?
            for t in soldiers where t.alive && t !== s && isEnemy(t, s) && !t.kit.aboard && t.mechID == nil {
                if let (d, _) = hitTest(t, origin: eye, dir: dir, maxT: best, pad: 0.08) {
                    best = d
                    who = t
                }
            }
            for m in mechs where m.landed && m.squad != s.squad && m.id != s.mechID {
                if let d = mechHit(m, origin: eye, dir: dir, maxT: best) {
                    best = d
                    mech = m
                    who = nil
                }
            }
            let at = eye + dir * best
            if let t = who, !hitSoldiers.contains(t.id) {
                hitSoldiers.insert(t.id)
                katanaDamage(t, from: s, at: at, spin: strike == .spin)
            } else if let m = mech, !hitMechs.contains(m.id) {
                hitMechs.insert(m.id)
                damageMech(m, strike == .spin ? Katana.spinVsMech : Katana.vsMech, by: s, at: at, from: s.pos, zoned: true, parry: true)
                knifeEffect(at: at, dir: -dir, kind: .metal)
            } else if who == nil, mech == nil, wallT < Katana.reach, struckWall == nil {
                struckWall = (at, -dir)
            }
        }
        if (hitSoldiers.count, hitMechs.count) == before, let (at, back) = struckWall { knifeEffect(at: at, dir: back, kind: .wall) }
        k.struck = hitSoldiers
        k.struckMechs = hitMechs
    }

    /// A cut landing on someone: as the knife's, by the katana's numbers.
    private func katanaDamage(_ v: Soldier, from s: Soldier, at p: float3, spin: Bool) {
        let toward = normalize(p - s.eye)
        var dmg = spin ? (mode == .royale ? Katana.royaleSpinDamage : Katana.spinDamage) : (mode == .royale ? Katana.royaleDamage : Katana.damage)
        knifeEffect(at: p, dir: -toward, kind: .flesh)
        v.lastHitFrom = s.pos
        v.hurtFlash = 1
        onNetEvent?(.hurt(victim: UInt8(v.id), from: s.pos))
        onNetEvent?(.hitConfirm(shooter: UInt8(s.id), headshot: false))
        v.brain?.notifyHit(by: s)
        if s === player {
            hitMarker = 0.22
            hitMarkerHead = false
            onSound?(.hitConfirm(headshot: false))
        }
        if mode == .royale && v.kit.downed {
            hurtDowned(v, Swift.max(dmg, v.kit.bleed + 1), by: s, weapon: Katana.name, headshot: false, reward: Katana.killReward)
            return
        }
        var soaked: Float = 0
        do {
            let before = dmg
            dmg = suitAbsorb(v, dmg)
            soaked = before - dmg
        }
        if mode == .royale {
            let before = dmg
            dmg = royaleAbsorb(v, dmg)
            soaked += before - dmg
        } else if v.armor > 0 {
            let reduced = dmg * Katana.armorPen
            v.armor = Swift.max(0, v.armor - (dmg - reduced) * 0.5)
            dmg = reduced
        }
        if isEnemy(v, s) { s.credit(damage: soaked + Swift.min(dmg, Swift.max(v.health, 0))) }
        v.health -= dmg
        if v.health <= 0 { fall(v, by: s, weapon: Katana.name, headshot: false, reward: Katana.killReward) }
    }
}

extension Game {
    /// A bullet (a gun's, a mech cannon's) that would hit someone on guard with the katana: most of
    /// them (`Katana.deflectShare`) glance off the blade instead, wherever they come from. Gives back where it struck
    /// the blade, sparks flying and the steel ringing there, or nil when it gets through. Only the host decides.
    func katanaGlance(_ v: Soldier, hit: float3, dir: float3) -> float3? {
        guard v.alive, v.kit.suit, v.katana.guarding, role != .client else { return nil }
        guard randf(0, 1) < Katana.deflectShare else { return nil }
        // The blade is up across the front of them, turned to meet the shot: a little short of where it would have hit.
        let at = hit - dir * 0.32
        effects.addDeflect(at: at, normal: -dir)
        onSound?(.katana(.deflect, at, own: v === player))
        // To everyone else as an impact of no size: a spark off the blade, no hole.
        onNetEvent?(.impact(pos: at, normal: -dir, metal: true, size: 0))
        return at
    }
}

extension Soldier {
    /// Where the katana's ground combo is theirs: on their feet, or on a mech's hull held there by the hook (the air's
    /// two cuts, and no more till they land, are for a jump).
    var katanaFooting: Bool { onGround || motion.hookRide > 0 }
}

extension Game {
    /// Down from the air's cleave: a small crack in the ground where they land, and a little dust thrown up round it.
    /// Seen, not sent: every Mac makes its own as it has them land.
    func katanaLanding(_ s: Soldier) {
        guard !replayingPrediction else { return }
        let at = s.pos + viewForward(yaw: s.yaw, pitch: 0) * 0.55
        guard let g = world.raycast(origin: at + float3(0, 0.6, 0), dir: float3(0, -1, 0), maxT: 1.6) else { return }
        effects.addCrack(at: g.position, normal: g.normal)
        if let me = player, me.alive { shake = Swift.max(shake, saturate(1 - length(me.pos - g.position) / 14) * 0.35) }
    }
}
