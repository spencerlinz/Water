import Foundation
import simd

// RAIJIN (`Mech.Kind.raijin`): a samurai mech between SYLVARA's size and the first mech's, quick on its feet, with a
// lightning katana held in both hands and an open ring through its chest.
//
// - Fire: the katana's combo, a move a press, each chained onto the one before while it is still cutting. Three moves
//   to start (the COMBO line's Mk I), four at Mk II, five at Mk III: down low; up off the ground, snapped up, held a
//   moment and slammed down hard, the ground shaking where it lands; a cut across to the right, one back across to the
//   left (where it stands); and last a leap into the air onto the nearest enemy, homing on them as it comes down, the
//   katana slashing down where it lands. A building falls to it only where the blade itself meets it.
// - Crouch: into the void, as Wraith goes. A moment to tear it open (it can still be hit), then 4 s in another world:
//   35% quicker than its run, out of everyone's sight and reach, and they out of its (it sees no one, and can't strike).
//   Crouch again brings it out early. 18 s before it can go again. Jump: a jump (mechs don't jump; this one does).
// - The sights key held: on guard, the katana across it, half of a bullet, a blade or a blow, a plasma bolt or SYLVARA's
//   shot turned (not a rocket's or a grenade's blast, the ANVIL's smash or a beam).
// - Its core, the ring in its chest, charges with the damage it does to other mechs (kills count for nothing, people on
//   foot for nothing). Charged, its pilot chooses what it's spent on: the melee key heals RAIJIN whole; from the CORE
//   line's first upgrade (Mk II) the grenade key fires it instead, a beam out of its chest for 8 s (Mk II), 10 s
//   (Mk III), 12 s (on the tide), that does 400 every tenth of a second (4,000 a second) to all it passes through,
//   bucking and shoving RAIJIN back, and tears through buildings. Before that the grenade key heals it too.
//
// Its four lines, each come with it at Mk I: CORE (the beam from Mk II, and its time), ARMOR (8,000 to start; it looks more and more samurai), COMBO (its
// length) and BLADE (the katana's damage).

extension Mech {
    var isRaijin: Bool { kind == .raijin }

    /// What a RAIJIN comes as, before anything is bought.
    static let raijinPrice = 18000
    static let raijinName = "RAIJIN"

    // The katana (the parts' size, from its grip between the hands, `Tools/build_mech_raijin.py`).
    static let katanaTip: Float = 2.5
    static let katanaTsuba: Float = 0.32
    /// The right hand on it, just under the guard, and the left below it toward the pommel.
    static let katanaRightHand: Float = -0.15
    static let katanaLeftHand: Float = 0.3
    /// How far the wrist bends toward the little finger, to hold the blade lower than square to the forearm (radians).
    /// How long the blade burns after it strikes something (seconds).
    static let bladeFlash: Float = 0.6
    static let katanaWrist: Float = 0.8
    // Its arms (the parts' size).
    static let raijinUpperArm: Float = 0.92
    static let raijinForearm: Float = 0.85
    /// The front skirt's hinge on the pelvis, and the back's; how long each hangs.
    static let raijinSkirtFront = float3(0, 0.22, -0.28)
    static let raijinSkirtBack = float3(0, 0.22, 0.3)
    static let raijinSkirtFrontLength: Float = 1.0
    static let raijinSkirtBackLength: Float = 0.95
    /// The ring in its chest the beam comes out of (from the waist, the parts' size).
    static let raijinCore = float3(0, 0.78, -0.05)

    // MARK: the combo

    /// One move of the combo: how long it takes, when the blade lands, from when the next may follow it, its reach and how
    /// wide, how hard against the first; how far it moves it to its right (m) and over what part of the move; how high it
    /// throws it (m/s up as it starts); how low it crouches into it (of the parts' size).
    struct RaijinMove {
        var time: Float, strike: Float, chain: Float
        var reach: Float, arc: Float, power: Float
        var slide: Float = 0
        var hop: Float = 0
        var low: Float = 0
    }

    /// The second move's jump, snapped as in an anime: up `hopHeight` in `hopRise`, held there `hopHang`, then slammed
    /// down at `hopSlam`, a smash where it lands.
    static let hopHeight: Float = 6.5
    static let hopRise: Float = 0.14
    static let hopHang: Float = 0.12
    static let hopSlam: Float = 80
    /// Down, up, a cut right, one back left, and the leap.
    static let raijinMoves = [
        RaijinMove(time: 0.42, strike: 0.2, chain: 0.24, reach: 17, arc: 0.75, power: 1, low: 0.38),
        RaijinMove(time: 0.5, strike: 0.2, chain: 0.26, reach: 17, arc: 0.7, power: 1.1, hop: 9),
        RaijinMove(time: 0.48, strike: 0.24, chain: 0.3, reach: 18, arc: 1.2, power: 1.2, low: 0.18),
        RaijinMove(time: 0.48, strike: 0.24, chain: 0.3, reach: 18, arc: 1.2, power: 1.3, low: 0.18),
        RaijinMove(time: 1.35, strike: 1.08, chain: 1.35, reach: 0, arc: 0, power: 2.6, low: 0.42),
    ]
    /// What a move does at power 1: to a mech, and to someone on foot.
    static let raijinVsMech: Float = 700
    static let raijinVsSoldier: Float = 140
    /// The leap: how long it is in the air, how far it looks for someone to come down on (anyone nearer is the one), how far
    /// it goes when there's no one, and how wide the blow where it lands.
    static let leapAir: Float = 0.9
    static let leapStart: Float = 0.12
    /// How high the leap goes, at the top of its arc.
    static let leapHeight: Float = 8
    static let leapSeek: Float = 48
    static let leapBlind: Float = 22
    static let leapBlast: Float = 9
    /// The rest after the last move of a combo, before Fire starts another.
    static let comboRest: Float = 0.35

    /// How many moves its COMBO line lets it make, and the move it is on.
    var comboLength: Int { Swift.min(Swift.max(2 + mark(.rockets), 3), Mech.raijinMoves.count) }
    /// In the void, past its opening: not to be seen, struck or targeted (`inRift`), nor to see or strike anyone.
    var inVoid: Bool { isRaijin && raijin.voidT >= Mech.raijinVoidOpen }
    var raijinMove: RaijinMove { Mech.raijinMoves[Swift.min(Swift.max(raijin.step, 0), Mech.raijinMoves.count - 1)] }

    // MARK: moving

    /// Into the void (Crouch), as Wraith goes: `raijinVoidOpen` to tear it open (when it can still be hit), then
    /// `raijinVoidTime` in another world at `raijinVoidSpeed` times its run, out of everyone's sight and reach and they
    /// out of its; Crouch again brings it out early (once it has been in `raijinVoidMin`). Then `raijinVoidCool` before
    /// it can go again.
    static let raijinVoidOpen: Float = 0.25
    static let raijinVoidTime: Float = 4
    static let raijinVoidMin: Float = 0.5
    static let raijinVoidCool: Float = 18
    static let raijinVoidSpeed: Float = 1.35
    /// How long the tears it goes in and comes out by stay open, for all to see.
    static let raijinTearTime: Float = 0.9
    /// In the air (`Move.airAccel`, `Move.airWishCap` at its size): its speed kept, the stick only turning it.
    static let raijinAir = (accel: Float(45), cap: Float(3.8))
    static let raijinJump: Float = 16
    /// On guard (the sights key held), as the anti-mech suit is with its katana: the blade held across it takes half of
    /// what a bullet, a blade or a blow, a plasma bolt or SYLVARA's shot does to it (`damageMech`'s `parry`), from
    /// wherever it comes; not a rocket's or a grenade's blast, the ANVIL's smash or a beam. Up and down in `raijinGuardTime`,
    /// and only a walk behind it.
    static let guardBlock: Float = 0.5
    static let raijinGuardTime: Float = 0.15
    static let guardWalk: Float = 0.6
    /// How high up a building its cut goes through: its whole ground storey, so what stands on it comes down.
    static let raijinCutHeight: Float = 4.5

    // MARK: the core

    /// The damage to mechs that charges the core full.
    static let coreCharge: Float = 10000
    /// The beam: what it does each tick, how often, how far it reaches, and how near its line a body is struck; how it
    /// slows it as it fires; what it does to a building it passes through, and how many it tears through each tick.
    static let beamDamage: Float = 400
    static let beamTick: Float = 0.1
    static let beamRange: Float = 320
    static let beamWidth: Float = 2.2
    static let beamSlow: Float = 0.35
    /// The beam's kick: it shoves RAIJIN back (m/s, against where it fires) and shakes its pilot's view. The beam goes
    /// where its pilot looks, and its recoil throws that look about, as a gun's does down its sights, for the pilot's
    /// hand to hold on: a jolt up as it fires (`beamStartKick`, radians); a steady climb (`beamClimb`, radians a
    /// second); a sway side to side of about `beamSway`; and a hard jerk left or right (and a little up) every
    /// `beamJerkEvery` seconds, up to `beamJerk`.
    static let beamPush: Float = 5
    static let beamStartKick: Float = 0.05
    static let beamClimb: Float = 0.03
    static let beamSway: Float = 0.05
    static let beamJerkEvery: Float = 0.6
    static let beamJerk: Float = 0.04
    static let beamVsStructure = (damage: Float(9000), reach: Float(7))
    static let beamHoles = 8
    static let beamName = "RAIJIN core"
    static let swordName = "RAIJIN katana"
    /// How long the beam lasts at each of the CORE line's marks.
    var beamTime: Float { [8, 8, 8, 10, 12][Swift.min(Swift.max(mark(.cannon), 0), 4)] }
    /// Whether its core can fire the beam: from the CORE line's first upgrade (Mk II; it comes at Mk I). Before that, its
    /// charge only heals it.
    var raijinLaser: Bool { mark(.cannon) >= 2 }
    /// Spending the charge on itself: how long it takes (it stands, the katana held up before it, the ring blazing),
    /// all of its armour back at the end of it.
    static let raijinHealTime: Float = 1.2

    /// The way the beam goes, and where it starts: out of the ring in its chest toward where its pilot aims.
    func corePoint(_ p: Pose) -> float3 { p.torso.transformPoint(Mech.raijinCore * Mech.size) }

    /// How low it is into a move (of the parts' size), for its hips (`bipedPose`).
    var raijinLow: Float {
        let st = raijin
        func ease(_ x: Float) -> Float { let c = saturate(x); return c * c * (3 - 2 * c) }
        var low: Float = 0
        if st.moveT > 0 {
            let t = st.moveT / raijinMove.time
            low = raijinMove.low * ease(t / 0.25) * (1 - ease((t - 0.7) / 0.3))
            // Come down out of the leap: down hard onto its knees, and up.
            if st.step == 4 {
                let land = (st.moveT - Mech.leapStart - Mech.leapAir) / (raijinMove.time - Mech.leapStart - Mech.leapAir)
                low = land > 0 ? raijinMove.low * (1 - ease(land)) : 0.15 * ease(st.moveT / Mech.leapStart)
            }
        }
        if st.laserT > 0 { low = Swift.max(low, 0.12) }
        return low
    }

    // MARK: its pose

    /// A way in the torso's frame from angles: `az` round to its right from straight ahead, `el` up.
    private static func way(_ az: Float, _ el: Float) -> float3 { float3(sin(az) * cos(el), sin(el), -cos(az) * cos(el)) }

    /// The katana held as: where its grip is (`az`, `el` and how far from the middle of its shoulders, the parts' size),
    /// and the way its tip points (`tipAz`, `tipEl`), all in the torso's frame.
    struct Hold {
        var az: Float, el: Float, dist: Float, tipAz: Float, tipEl: Float
        static func mix(_ a: Hold, _ b: Hold, _ t: Float) -> Hold {
            Hold(az: a.az + (b.az - a.az) * t, el: a.el + (b.el - a.el) * t, dist: a.dist + (b.dist - a.dist) * t,
                 tipAz: a.tipAz + (b.tipAz - a.tipAz) * t, tipEl: a.tipEl + (b.tipEl - a.tipEl) * t)
        }
    }
    /// On guard, as the anti-mech suit holds its katana (`KatanaPose.ready`): both hands low in front, the blade out of
    /// the thumbs' side, forward and up, its edge down.
    static let restHold = Hold(az: 0.135, el: -0.857, dist: 1.59, tipAz: -0.04, tipEl: 0.54)
    /// Each move's: cocked, and cut through.
    static let moveHolds: [(cock: Hold, cut: Hold)] = [
        (Hold(az: 0.85, el: 0.55, dist: 1.0, tipAz: 0.55, tipEl: 1.25), Hold(az: -0.55, el: -0.6, dist: 1.5, tipAz: -0.85, tipEl: -0.55)),
        (Hold(az: -0.6, el: -0.7, dist: 1.1, tipAz: -0.8, tipEl: -0.6), Hold(az: 0.55, el: 0.85, dist: 1.3, tipAz: 0.35, tipEl: 1.3)),
        (Hold(az: -0.95, el: -0.05, dist: 1.2, tipAz: -1.65, tipEl: -0.05), Hold(az: 0.95, el: -0.05, dist: 1.3, tipAz: 1.7, tipEl: -0.1)),
        (Hold(az: 0.95, el: 0, dist: 1.2, tipAz: 1.7, tipEl: 0.05), Hold(az: -0.95, el: -0.1, dist: 1.3, tipAz: -1.7, tipEl: -0.15)),
        (Hold(az: 0, el: 1.15, dist: 0.9, tipAz: 0, tipEl: 2.45), Hold(az: 0, el: -0.55, dist: 1.7, tipAz: 0, tipEl: -0.7)),
    ]
    /// Healing: the katana held upright before its chest in both hands.
    static let healHold = Hold(az: 0, el: -0.3, dist: 0.85, tipAz: 0, tipEl: 1.4)
    /// On guard: the katana held up across it in both hands, its hilt out to the right and its point to the left.
    static let guardHold = Hold(az: 0.3, el: -0.35, dist: 1.25, tipAz: -1.25, tipEl: 0.3)
    /// Firing the core: the katana held out low to the right, out of the beam's way.
    static let beamHold = Hold(az: 1.05, el: -0.5, dist: 1.05, tipAz: 0.9, tipEl: -0.8)

    /// Running hard, its right arm and the katana are one straight line from the shoulder, out from its side this far
    /// from straight down (seen from behind), trailing back as far as the line's length needs for the point to drag.
    static let sprintOut: Float = 30 * .pi / 180
    /// Running hard, the fist slides down the handle to its pommel end (along it from the grip, the parts' size), for
    /// the reach to drag its point at that angle: held under the guard, arm and blade are short of the ground.
    static let sprintGrip: Float = 0.42
    /// Running hard: the katana in its right hand alone, low at its side, the blade pointed down and out behind, its
    /// point dragging along the ground; the left hand off it, swinging with the stride.
    static let sprintHold = Hold(az: 0.9, el: -1.4, dist: 1.75, tipAz: 1.9, tipEl: -0.72)
    /// How far into its one-handed run it is: by how much quicker than a walk it's going, on its feet with nothing
    /// else in hand (0–1).
    var raijinSprint: Float {
        let st = raijin
        guard st.moveT <= 0, st.healT <= 0, st.laserT <= 0 else { return 0 }
        let c = saturate((speed - spec.walkSpeed - 2) / Swift.max(spec.runSpeed - spec.walkSpeed - 4, 1))
        return c * c * (3 - 2 * c) * (1 - saturate(st.guardK * 3))
    }

    /// The katana's hold now, and how much the left hand is on it.
    var raijinHold: (hold: Hold, twoHands: Float) {
        let st = raijin
        func ease(_ x: Float) -> Float { let c = saturate(x); return c * c * (3 - 2 * c) }
        if st.healT > 0 {
            let up = ease(st.healT / 0.25) * (1 - ease((st.healT - Mech.raijinHealTime + 0.25) / 0.25))
            return (Hold.mix(Mech.restHold, Mech.healHold, up), 1)
        }
        if st.moveT > 0 {
            let mv = raijinMove
            let t = st.moveT / mv.time
            let holds = Mech.moveHolds[Swift.min(st.step, Mech.moveHolds.count - 1)]
            // Cocked as it starts, cut through as the blade lands, back to rest at the end (unless the next follows).
            let strike = mv.strike / mv.time
            let cock = ease(t / Swift.max(strike * 0.55, 0.05))
            let cut = st.step == 4 ? pow(saturate((t - strike + 0.08) / 0.1), 2) : ease((t - strike + 0.1) / 0.18)
            let home = 1 - ease((t - 0.78) / 0.22)
            let h = Hold.mix(holds.cock, holds.cut, cut)
            return (Hold.mix(Mech.restHold, h, cock * home), 1)
        }
        // Two hands on the handle throughout, as the suit has it.
        if st.laserT > 0 { return (Mech.beamHold, 1) }
        let held = Hold.mix(Mech.restHold, Mech.guardHold, ease(st.guardK))
        let run = raijinSprint
        return run > 0 ? (Hold.mix(held, Mech.sprintHold, run), 1 - run) : (held, 1)
    }

    /// Its upper body as posed: the torso turned into each cut, the katana in both hands
    /// where its hold puts it, reached by their elbows; the skirts hanging clear of its legs.
    func raijinUpperBody(_ p: inout Pose, lean: Float, bend: Float, settle: Float, twist walkTwist: Float, upright: Float) {
        let sp = spec, k = Mech.size
        let (hold, two) = raijinHold
        let st = raijin
        // Into a cut it turns with the blade.
        let turn = st.moveT > 0 ? 0.35 * hold.tipAz * Swift.min(1, two) : 0
        // The leap's slash bows it; running hard, it leans into the run.
        let bow: Float = (st.moveT > 0 && st.step == 4 ? -0.25 * sin(.pi * saturate(st.moveT / raijinMove.time)) : 0) - 0.14 * raijinSprint
        p.torso = p.pelvis * float4x4(translation: float3(0, sp.waist, 0)) * float4x4(rotationZ: -upright)
            * float4x4(rotationY: yaw - legYaw + walkTwist + turn)
            * float4x4(rotationX: -lean - bend + bow - 0.08 * Swift.max(two, 0) * cos(hold.tipEl))
        let up = float3(0, 1, 0)
        let torsoRight = normalize(p.torso.transformDir(float3(1, 0, 0)))
        let torsoBack = normalize(p.torso.transformDir(float3(0, 0, 1)))
        let shoulderR = p.torso.transformPoint(sp.shoulder), shoulderL = p.torso.transformPoint(sp.shoulder * float3(-1, 1, 1))
        let middle = p.torso.transformPoint(float3(0, sp.shoulder.y - 0.2 * k, -0.15 * k))
        let upper = Mech.raijinUpperArm * k, fore = Mech.raijinForearm * k

        // Aim the blade a little with the pilot's pitch, as it cuts and as it rests.
        let tilt = simd_clamp(pitch, -0.6, 0.5) * 0.5
        // Running one-handed, the arms swing with the stride: the sword hand back as the right leg comes forward.
        let torsoFwd = -torsoBack
        let pump = raijinSprint * sin(stride)
        let grip = middle + normalize(p.torso.transformDir(Mech.way(hold.az, hold.el + tilt))) * (hold.dist * k)
        var tipDir = normalize(p.torso.transformDir(Mech.way(hold.tipAz, hold.tipEl + tilt)))
        var handR = grip + tipDir * (-Mech.katanaRightHand * k)
        // Running hard: arm and blade one straight line out from the shoulder (`sprintOut`), the point on the ground.
        let run = raijinSprint
        var line = float3(0, -1, 0)
        if run > 0.01 {
            let right = normalize(float3(torsoRight.x, 0, torsoRight.z)), back = normalize(float3(torsoBack.x, 0, torsoBack.z))
            let reach = (upper + fore) * 0.995
            let length = reach + (Mech.katanaTip + Mech.sprintGrip) * k
            let drop = shoulderR.y - (pos.y - 0.1)
            let out = Swift.min(drop / (length * cos(Mech.sprintOut)), 1)
            line = normalize((right * sin(Mech.sprintOut) - up * cos(Mech.sprintOut)) * out + back * (1 - out * out).squareRoot())
            handR = handR + (shoulderR + line * reach - handR) * run
            tipDir = normalize(tipDir + (line - tipDir) * run)
        }
        // The handle runs through the fist square to the forearm, and the wrist bends toward the little finger (up to
        // `katanaWrist`) to point the blade further down along the arm than square would: a blade held low, without the
        // arm twisted round to keep it square. Found in a few passes: the arm for the handle, the bend for that arm.
        let pole = normalize(torsoBack * 0.6 + torsoRight * 0.7 - up * 0.3)
        // Running hard, the arm is straight and the mech's wrist turns the blade right round into its line (as no hand of
        // flesh could): the handle's start square to that line, toward its front, and the bend let go as far as it.
        var square = tipDir, wrist: Float = 0
        let wristMost = Mech.katanaWrist + (.pi / 2 - Mech.katanaWrist) * run
        if run > 0.01 {
            let front = torsoFwd - line * dot(torsoFwd, line)
            square = normalize(tipDir + (normalize(front) - tipDir) * run)
        }
        var (armR, foreR) = Mech.clericSquareArm(shoulder: shoulderR, hand: handR, handle: -square, upper: upper, fore: fore, pole: pole)
        for _ in 0..<3 {
            let along = normalize(foreR.transformDir(float3(0, -1, 0)))
            wrist = simd_clamp(asin(simd_clamp(dot(tipDir, along), -1, 1)), 0, wristMost)
            let flat = tipDir - along * dot(tipDir, along)
            guard length(flat) > 1e-3 else { break }
            square = normalize(flat)
            (armR, foreR) = Mech.clericSquareArm(shoulder: shoulderR, hand: handR, handle: -square, upper: upper, fore: fore, pole: pole)
        }
        p.armR = armR
        p.fore[0] = foreR
        // The katana in the right fist, its grip a little up the handle from the fist, tipped by the wrist.
        p.spear = foreR * float4x4(translation: float3(0, -fore, 0)) * float4x4(rotationX: -wrist)
            * float4x4(translation: float3(0, 0, -Mech.katanaRightHand * k))
        // Running hard, the wrist lays the blade on along the arm's line, so its point drags along the ground.
        if run > 0.01 {
            let fist = foreR.transformPoint(float3(0, -fore, 0))
            let was = normalize(p.spear.transformDir(float3(0, 0, -1)))
            let way = normalize(was + (line - was) * run)
            let along = Mech.katanaRightHand + (Mech.sprintGrip - Mech.katanaRightHand) * run
            p.spear = Mech.frame(at: fist + way * (along * k), back: -way, up: p.spear.transformDir(float3(0, 1, 0)))
        }
        // The left hand on the handle below the right (when both hold it), else by its side.
        let held = p.spear.transformPoint(float3(0, 0, Mech.katanaLeftHand * k))
        // By its side; running, pumping: forward and up as the right leg goes back, back as it comes forward.
        let side = p.torso.transformPoint(float3(-1.0, -0.55, -0.12) * k) + torsoFwd * (0.55 * k * pump) + up * (0.3 * k * abs(pump))
        var handL = side + (held - side) * saturate(two)
        var handleL = normalize(-tipDir * saturate(two) + (-torsoBack * 0.9 - torsoRight * 0.3 + up * 0.5 * raijinSprint) * (1 - saturate(two)))
        var poleL = normalize(torsoBack * 0.6 - torsoRight * 0.7 - up * 0.3)
        // Running hard, the left arm runs as an arm does: its elbow held square, swinging from the shoulder forward as
        // the left leg goes back and back as it comes forward.
        if run > 0.01 {
            let leg = Mech.footPath(footStride - Mech.footfallPhase, duty: spec.duty(speed)).ahead
            let a = -0.8 * leg + 0.1
            let down = -normalize(p.torso.transformDir(up))
            let arm = normalize(down * cos(a) + torsoFwd * sin(a) - torsoRight * 0.12)
            let elbow = shoulderL + arm * upper
            let forearm = normalize(torsoFwd * cos(a) - down * sin(a) + torsoRight * 0.18)
            let fist = elbow + forearm * fore
            handL = handL + (fist - handL) * run
            handleL = normalize(handleL + (torsoRight - handleL) * run)
            poleL = normalize(poleL + (normalize(elbow - (shoulderL + fist) * 0.5) - poleL) * run)
        }
        let (armL, foreL) = Mech.clericSquareArm(shoulder: shoulderL, hand: handL, handle: handleL, upper: upper, fore: fore,
                                                 pole: poleL)
        p.armL = armL
        p.fore[1] = foreL

        // The skirts: the front from its hips, swung forward clear of the thigh ahead; the back out behind its legs.
        let legFwd = float3(-sin(legYaw), 0, -cos(legYaw))
        let front = p.pelvis.transformPoint(Mech.raijinSkirtFront * k)
        var lift: Float = 0.05
        for i in 0..<2 {
            for q in [p.knee[i], (p.hip[i] + p.knee[i]) * 0.5] {
                let d = q - front
                lift = Swift.max(lift, atan2(dot(d, legFwd) + 0.32 * k, Swift.max(-d.y, 0.4 * k)))
            }
        }
        p.tabard = Mech.frame(at: front, back: -legFwd, up: up) * float4x4(rotationX: Swift.min(lift, 1.25))
        let back = p.pelvis.transformPoint(Mech.raijinSkirtBack * k)
        var blow: Float = 0.06 + 0.25 * saturate(speed / sp.runSpeed)
        for i in 0..<2 {
            for q in [p.knee[i], (p.hip[i] + p.knee[i]) * 0.5] {
                let d = q - back
                blow = Swift.max(blow, atan2(dot(d, -legFwd) + 0.3 * k, Swift.max(-d.y, 0.4 * k)))
            }
        }
        p.cape = Mech.frame(at: back, back: -legFwd, up: up) * float4x4(rotationX: -Swift.min(blow, 1.1))
    }

    /// The katana as posed: its grip, and its tip.
    func katana(_ p: Pose) -> (grip: float3, tip: float3) {
        (p.spear.transformPoint(.zero), p.spear.transformPoint(float3(0, 0, -Mech.katanaTip * Mech.size)))
    }

    /// Its shape for bullets: its chest (round the ring), its hips, its arms and legs.
    func raijinShapes(_ p: Pose) -> [(a: float3, b: float3, r: Float)] {
        let k = Mech.size
        var out: [(float3, float3, Float)] = [
            (p.torso.transformPoint(float3(0, 0.35, 0) * k), p.torso.transformPoint(float3(0, 1.3, 0) * k), 0.62 * k),
            (p.torso.transformPoint(float3(0, 1.45, -0.1) * k), p.torso.transformPoint(float3(0, 1.75, -0.1) * k), 0.32 * k),
            (p.pelvis.transformPoint(float3(-0.35, 0.1, 0) * k), p.pelvis.transformPoint(float3(0.35, 0.1, 0) * k), 0.4 * k),
        ]
        for i in 0..<2 {
            let arm = i == 0 ? p.armR : p.armL
            out.append((arm.transformPoint(.zero), arm.transformPoint(float3(0, -Mech.raijinUpperArm, 0) * k), 0.28 * k))
            out.append((p.fore[i].transformPoint(.zero), p.fore[i].transformPoint(float3(0, -Mech.raijinForearm, 0) * k), 0.22 * k))
            out.append((p.hip[i], p.knee[i], 0.28 * k))
            out.append((p.knee[i], p.ankle[i], 0.24 * k))
            let heel = p.ankle[i] + float3(0, -0.1, 0) * k
            out.append((heel, heel + float3(-sin(legYaw), 0, -cos(legYaw)) * 0.4 * k, 0.17 * k))
        }
        return out
    }
}

extension Mech.Features {
    /// RAIJIN's combo: the rocket pod's bit, which no RAIJIN has.
    static let combo = rockets
}

/// A RAIJIN's own state (`MechRaijin.swift`): its combo, the void and its guard, and its core.
struct RaijinState: Equatable {
    /// The combo: the move it is on (0 the first), seconds into it (0 for none); whether Fire was pressed for the next
    /// while it cut; the rest after a combo; whether Fire was held last step.
    var step = 0
    var moveT: Float = 0
    var queued = false
    var comboCool: Float = 0
    var fireHeld = false
    /// The leap: where it left from and where it's coming down (on whoever it's homing on: `leapOn`, a soldier's id, or a
    /// mech's id + 1000).
    var leapFrom = float3.zero
    var leapTo = float3.zero
    var leapOn = -1
    /// Whether the move under way has struck anyone: the next follows only if it did.
    var landed = false
    /// The void: seconds since it began to tear it open (0 for not in it), and until it can go again; where it went in
    /// and came out, and when (`Game.time`), for the tears; whether Crouch was held, and Jump.
    var voidT: Float = 0
    var voidCool: Float = 0
    var tearIn = float3.zero
    var tearOut = float3.zero
    var tearInAt: Float = -100
    var tearOutAt: Float = -100
    var crouchHeld = false
    var jumpHeld = false
    /// On guard: how far the katana is up across it (0–1).
    var guardK: Float = 0
    /// The blade's light: it's cold steel until it strikes something, then burns for a moment (seconds left).
    var flash: Float = 0
    /// The core: how full (0–1); firing, seconds into it (0 for not), and since its last tick; healing it, seconds into
    /// that (0 for not).
    var charge: Float = 0
    var laserT: Float = 0
    var tickT: Float = 0
    /// Its beam's sounds: whether its start has been heard, and when its hum last began (`Game.time`).
    var beamHeard = false
    /// Its recoil (`raijinBeamKick`): how far along the beam's clock it has been had, and the jolts still to come in.
    var kickAt: Float = 0
    var kickDue = float2.zero
    /// Whether the jump's slam has come down (`raijinSlam`), this move.
    var slammed = false
    var humAt: Float = -100
    var healT: Float = 0
}

extension Game {
    // MARK: its pilot's input (host)

    /// Its katana, its guard and its core, for whoever pilots it. On the host.
    func raijinWeapons(_ s: Soldier, _ m: Mech, cmd: UserCmd, pose p: Mech.Pose, ready: Bool, dt: Float) {
        let press = cmd.fire && !m.raijin.fireHeld
        m.raijin.fireHeld = cmd.fire
        let st = m.raijin
        // In the void (and tearing it open) it can do nothing to anyone.
        let busy = st.laserT > 0 || st.healT > 0 || st.voidT > 0
        if press && ready && !busy {
            if st.moveT <= 0 {
                if st.comboCool <= 0 { startMove(s, m, 0) }
            } else if st.step + 1 < m.comboLength {
                m.raijin.queued = true
            }
        }
        // On guard while the sights key is held, out of every move.
        let guarding = cmd.katanaGuard && ready && !busy && st.moveT <= 0
        m.raijin.guardK = guarding ? Swift.min(1, st.guardK + dt / Mech.raijinGuardTime) : Swift.max(0, st.guardK - dt / Mech.raijinGuardTime)
        // The charge, spent as its pilot chooses: the melee key heals it; the grenade key fires the beam once it has one
        // (CORE Mk II), and heals it until then.
        if ready && !busy && st.charge >= 1 {
            if cmd.grenade && m.raijinLaser { fireCore(s, m) } else if cmd.melee || cmd.grenade { healCore(s, m) }
        }
        raijinMoves(s, m, dt: dt)
    }

    /// A move of the combo begins: a sound, and the leap sets out for whoever is nearest.
    func startMove(_ s: Soldier?, _ m: Mech, _ step: Int) {
        m.raijin.step = step
        m.raijin.moveT = 1e-4
        m.raijin.queued = false
        m.raijin.landed = false
        let mv = m.raijinMove
        m.raijin.slammed = false
        if mv.hop > 0 { m.pos.y += 0.1 }
        if step == 4 { aimLeap(m, first: true) }
        onSound?(.mechSwing(m.pos + float3(0, m.spec.hipHeight, 0), own: s != nil && s === player))
    }

    /// Where the leap comes down: on the nearest enemy within its reach (homing on them as they move, until it's most of
    /// the way down), else a way on ahead. On the host.
    func aimLeap(_ m: Mech, first: Bool) {
        let by = m.pilot.flatMap(soldier) ?? soldier(m.owner)
        if first {
            m.raijin.leapFrom = m.pos
            var best = Mech.leapSeek, on = -1, at = m.pos + float3(-sin(m.yaw), 0, -cos(m.yaw)) * Mech.leapBlind
            for v in soldiers where v.alive && v.mechID == nil && !v.kit.aboard && (by.map { isEnemy(v, $0) } ?? true) {
                let d = length(v.pos - m.pos)
                if d < best { best = d; on = v.id; at = v.pos }
            }
            for o in mechs where o !== m && o.landed && !o.wrecked && o.squad != m.squad {
                let d = length(o.pos - m.pos) - o.spec.radius
                if d < best { best = d; on = o.id + 1000; at = o.pos }
            }
            m.raijin.leapOn = on
            m.raijin.leapTo = at
        } else if m.raijin.leapOn >= 1000, let o = mech(m.raijin.leapOn - 1000), !o.wrecked {
            m.raijin.leapTo = o.pos
        } else if m.raijin.leapOn >= 0, let v = soldier(m.raijin.leapOn), v.alive {
            m.raijin.leapTo = v.pos
        }
        // Not onto them: beside them, its reach away.
        var to = m.raijin.leapTo
        if m.raijin.leapOn >= 0 {
            let off = float3(m.raijin.leapFrom.x - to.x, 0, m.raijin.leapFrom.z - to.z)
            let gap = (m.raijin.leapOn >= 1000 ? (mech(m.raijin.leapOn - 1000)?.spec.radius ?? 4) : 0) + m.spec.radius + 2
            if length(off) > 0.1 { to += normalize(off) * Swift.min(gap, length(off)) }
            m.raijin.leapTo = to
        }
    }

    /// Its moves played on, each striking when it comes to it; the core's beam, or its healing. On the host.
    func raijinMoves(_ s: Soldier?, _ m: Mech, dt: Float) {
        let by = s ?? m.pilot.flatMap(soldier) ?? soldier(m.owner)
        if m.raijin.moveT > 0 {
            let mv = m.raijinMove
            let before = m.raijin.moveT
            m.raijin.moveT += dt
            if m.raijin.step == 4, m.raijin.moveT < Mech.leapStart + Mech.leapAir * 0.7 { aimLeap(m, first: false) }
            if before < mv.strike && m.raijin.moveT >= mv.strike, let by { raijinStrike(by, m) }
            // Pressed for the next while it cut: on to it once this one may be followed, if it struck someone. A cut
            // that meets no one is only ever the first.
            if m.raijin.queued && m.raijin.landed && m.raijin.moveT >= mv.chain && m.raijin.step + 1 < m.comboLength {
                startMove(by, m, m.raijin.step + 1)
            } else if m.raijin.moveT >= mv.time {
                m.raijin.moveT = 0
                m.raijin.queued = false
                m.raijin.comboCool = Mech.comboRest
            }
        }
        m.raijin.comboCool = Swift.max(0, m.raijin.comboCool - dt)
        m.raijin.flash = Swift.max(0, m.raijin.flash - dt)
        if m.raijin.laserT > 0 { beam(by, m, dt: dt) }
        raijinBeamKick(m, dt: dt)
        raijinBeamSounds(m)
        raijinSlam(m)
        if m.raijin.healT > 0 { healing(m, dt: dt) }
    }

    /// A move's blade lands: everyone and every mech in front within its reach struck, harder at its BLADE mark; a
    /// building it cuts into hurt. The leap's comes down all round where it lands. On the host.
    func raijinStrike(_ s: Soldier, _ m: Mech) {
        let mv = m.raijinMove
        let power = mv.power * m.power(.sword)
        let p = pose(of: m)
        let blade = m.katana(p)
        if m.raijin.step == 4 {
            let at = float3(m.pos.x, mechGround(m.pos), m.pos.z) + float3(-sin(m.yaw), 0, -cos(m.yaw)) * (m.spec.radius + 3)
            for v in soldiers where v.alive && v.mechID == nil && !v.kit.aboard && isEnemy(v, s) && length(v.pos - at) < Mech.leapBlast + 2 {
                var dmg = Mech.raijinVsSoldier * power
                m.raijin.flash = Mech.bladeFlash
                m.raijin.landed = true
                hurtByMech(v, &dmg, by: s, weapon: Mech.swordName, headshot: false)
                meleeSparks(at: v.chest, dir: normalize(v.chest - at + float3(0, 1, 0)), size: 0.6)
            }
            for o in mechs where o !== m && o.landed && !o.wrecked && o.squad != m.squad
                && length(float2(o.pos.x - at.x, o.pos.z - at.z)) < Mech.leapBlast + o.spec.radius {
                damageMech(o, Mech.raijinVsMech * power, by: s, at: o.pos + float3(0, o.spec.hipHeight, 0), from: blade.tip)
                m.raijin.flash = Mech.bladeFlash
                m.raijin.landed = true
            }
            effects.addGrenadeBlast(at: at + float3(0, 0.5, 0))
            effects.addLight(at + float3(0, 3, 0), color: float3(4, 9, 22), radius: 40, life: 0.5)
            onSound?(.mechStrike(at, punch: true, own: s === player))
            onNetEvent?(.grenadeBlast(id: UInt16.max, pos: at, kind: .frag))
            blastCars(at: at, reach: Mech.leapBlast, by: s)
            if raijinCleave(s, m, arc: .pi) { m.raijin.flash = Mech.bladeFlash }
            if let me = player, me.alive { shake = Swift.max(shake, saturate(1 - length(me.pos - at) / 60)) }
            return
        }
        if meleeStrike(s, m, reach: mv.reach, arc: mv.arc, soldierDamage: Mech.raijinVsSoldier * power, mechDamage: Mech.raijinVsMech * power,
                       weapon: Mech.swordName) {
            m.raijin.flash = Mech.bladeFlash
            m.raijin.landed = true
        }
        var tip = blade.tip
        tip.y = Swift.max(tip.y, mechGround(tip) + 1)
        effects.addLight(tip, color: float3(4, 9, 22), radius: 18, life: 0.25)
        onSound?(.mechStrike(tip, punch: false, own: s === player))
        blastCars(at: tip, reach: 5, by: s)
        if raijinCleave(s, m, arc: mv.arc) { m.raijin.flash = Mech.bladeFlash }
    }

    /// A cut through buildings, only where the blade itself meets one: the blade as it is when it strikes, and the
    /// sweep it made getting there (`arc` either side of where it faces, out as far as its point is from RAIJIN, between
    /// the heights of its grip and its point). Each building it meets is cut through at the foot, and whatever stood on
    /// it comes down after. Whether it met any. On the host.
    @discardableResult
    func raijinCleave(_ s: Soldier, _ m: Mech, arc: Float) -> Bool {
        guard role != .client, !buildingsStand, let city = map.city?.structure else { return false }
        let o = m.pos
        let blade = m.katana(pose(of: m))
        let ground = mechGround(o)
        let reach = length(float2(blade.tip.x - o.x, blade.tip.z - o.z)) + 0.5
        let low = Swift.max(Swift.min(blade.grip.y, blade.tip.y) - ground, 0.5), high = Swift.max(blade.grip.y, blade.tip.y) - ground
        let top = high
        let box = AABB(min: float3(o.x - reach, ground, o.z - reach), max: float3(o.x + reach, ground + top, o.z + reach))
        guard !city.buildings(near: box).isEmpty else { return false }
        // Where the blade meets a wall, fanned across its swing and up its height.
        let fans = Swift.max(3, Int((arc * reach / 2.5).rounded(.up)))
        var met: [Int32: float3] = [:]
        for i in 0...fans {
            let a = m.yaw + arc * (Float(i) / Float(fans) * 2 - 1)
            let dir = float3(-sin(a), 0, -cos(a))
            let base = float3(o.x, ground, o.z)
            for h in stride(from: low, through: Swift.max(top, low), by: 1.5) {
                let a0 = base + float3(0, h, 0) + dir * 2, a1 = base + float3(0, h, 0) + dir * reach
                guard let cut = structureAlong(a0, a1, within: 0.8) else { continue }
                for b in city.buildings(near: AABB(min: cut - 1.2, max: cut + 1.2)) where met[b] == nil { met[b] = cut }
            }
        }
        // And the blade itself, as it is.
        if let cut = structureAlong(blade.grip, blade.tip, within: 0.5) {
            for b in city.buildings(near: AABB(min: cut - 1.2, max: cut + 1.2)) where met[b] == nil { met[b] = cut }
        }
        guard !met.isEmpty else { return false }
        // Each building it meets is cut through at the foot: every part of its ground storey goes, and what stood on
        // them follows as a building does (`bringDown`), a storey at a time.
        let down = world.damage.current.down
        for (b, at) in met {
            let bd = city.buildings[Int(b)]
            // (Its lowest storey still standing: the ground's, or the one over what's already been knocked out.)
            let standing = bd.parts.filter { id in
                guard id != bd.foundation, !down.contains(id), !collapse.doomed.contains(id) else { return false }
                let r = city.bounds(id)
                return r.min.x <= r.max.x
            }
            let parts: [UInt32]
            if bd.bridge {
                // An overpass isn't a building: only the columns the blade reaches are cut, and the deck on them
                // comes down as it does (not every column along the road).
                parts = standing.filter { id in
                    guard city.info(id).kind == .column else { return false }
                    let r = city.bounds(id)
                    let q = simd_clamp(o, r.min, r.max)
                    return length(float2(q.x - o.x, q.z - o.z)) <= reach + 1
                }
            } else {
                guard let low = standing.map({ city.bounds($0).min.y }).min() else { continue }
                let foot = low + Mech.raijinCutHeight
                parts = standing.filter { city.bounds($0).min.y < foot }
            }
            if !parts.isEmpty { bringDown(b, parts, by: s.id) }
            meleeSparks(at: at, dir: normalize(float3(o.x, at.y, o.z) - at), size: 1.4)
            effects.addLight(at, color: float3(6, 12, 26), radius: 18, life: 0.25)
        }
        return true
    }

    // MARK: the core

    /// Damage done to another mech charges a RAIJIN's core (not with its own beam: that's what charged it). On the host.
    func chargeCore(by s: Soldier?, _ amount: Float, on target: Mech) {
        guard let s, let m = s.mechID.flatMap(mech), m.isRaijin, m !== target, m.squad != target.squad, m.raijin.laserT <= 0, amount > 0 else { return }
        m.raijin.charge = Swift.min(1, m.raijin.charge + amount / Mech.coreCharge)
    }

    /// Charged, it fires. On the host.
    func fireCore(_ s: Soldier, _ m: Mech) {
        m.raijin.laserT = 1e-4
        m.raijin.tickT = Mech.beamTick
        m.raijin.moveT = 0
        let c = m.corePoint(pose(of: m))
        effects.addLight(c, color: float3(6, 14, 30), radius: 60, life: 0.8)
    }

    /// The charge spent on itself: it stands, the katana held up before it, and its armour comes back whole. On the host.
    func healCore(_ s: Soldier, _ m: Mech) {
        m.raijin.healT = 1e-4
        m.raijin.charge = 0
        m.raijin.moveT = 0
        let c = m.corePoint(pose(of: m))
        effects.addLight(c, color: float3(1.5, 7, 6), radius: 22, life: Mech.raijinHealTime)
        onSound?(.sniperCharge(c, own: s === player))
    }

    /// Healing: its armour filling back up over the time it takes, whole at the end. On the host.
    func healing(_ m: Mech, dt: Float) {
        let before = m.raijin.healT
        m.raijin.healT += dt
        // What's missing, made up evenly over the time it takes.
        let f0 = saturate(before / Mech.raijinHealTime), f1 = saturate(m.raijin.healT / Mech.raijinHealTime)
        if f1 > f0 && f0 < 1 { m.health = Swift.min(m.maxHealth, m.health + (m.maxHealth - m.health) * (f1 - f0) / (1 - f0)) }
        if m.raijin.healT >= Mech.raijinHealTime {
            m.health = m.maxHealth
            m.raijin.healT = 0
        }
    }

    /// Where the beam goes: from the ring toward where its pilot aims, out to its reach.
    func beamLine(_ m: Mech) -> (from: float3, to: float3) {
        let c = m.corePoint(pose(of: m))
        let aim = role == .client ? c + m.aimDir * 100 : mechAim(m)
        // (Its recoil is in its pilot's view, which the aim follows: `raijinBeamKick`.)
        let d = Game.unit(aim - c, or: m.aimDir)
        return (c, c + d * Mech.beamRange)
    }

    /// The beam fires on: each tick, everything it passes through struck, and the buildings in its way torn through;
    /// spent when its time is up. On the host.
    func beam(_ s: Soldier?, _ m: Mech, dt: Float) {
        m.raijin.laserT += dt
        m.raijin.tickT += dt
        m.raijin.charge = Swift.max(0, 1 - m.raijin.laserT / m.beamTime)
        while m.raijin.tickT >= Mech.beamTick, let s {
            m.raijin.tickT -= Mech.beamTick
            beamTick(s, m)
        }
        if let pilot = m.pilot, pilot == player?.id { shake = Swift.max(shake, 0.22) }
        if m.raijin.laserT >= m.beamTime {
            m.raijin.laserT = 0
            m.raijin.charge = 0
        }
    }

    /// One tick of the beam. On the host.
    func beamTick(_ s: Soldier, _ m: Mech) {
        let (a, b) = beamLine(m)
        let ab = b - a, len2 = Swift.max(dot(ab, ab), 1e-4)
        func near(_ q: float3) -> Float {
            let t = saturate(dot(q - a, ab) / len2)
            return length(q - (a + ab * t))
        }
        for v in soldiers where v.alive && v.mechID == nil && !v.kit.aboard && isEnemy(v, s) && near(v.chest) < Mech.beamWidth + 0.6 {
            var dmg = Mech.beamDamage
            hurtByMech(v, &dmg, by: s, weapon: Mech.beamName, headshot: false)
        }
        for o in mechs where o !== m && o.landed && !o.wrecked && o.squad != m.squad {
            let hit = o.shapes(pose(of: o)).contains { c in
                Game.segmentGap(a, b, c.a, c.b).dist < c.r + Mech.beamWidth
            }
            if hit {
                let at = o.pos + float3(0, o.spec.hipHeight, 0)
                damageMech(o, Mech.beamDamage, by: s, at: at, from: a)
            }
        }
        // Through every building in its way, as far as it reaches: every half second (each tick would be five times the
        // holes, the rubble and the news of them for nothing).
        guard Int((m.raijin.laserT / Mech.beamTick).rounded()) % 5 == 1 else {
            blastCars(at: b, reach: 4, by: s)
            return
        }
        var from = a
        for _ in 0..<Mech.beamHoles {
            guard let at = structureAlong(from, b, within: 1.2) else { break }
            let d = normalize(b - a)
            let hit = world.shotCast(origin: at - d * 2, dir: d, maxT: 6)
            blastWall(at: hit?.position ?? at, hit: hit, kind: WallHole.fist)
            hurtStructure(at: at, damage: Mech.beamVsStructure.damage, reach: Mech.beamVsStructure.reach, by: s)
            effects.addLight(at, color: float3(4, 10, 26), radius: 16, life: 0.3)
            onNetEvent?(.grenadeBlast(id: UInt16.max, pos: at, kind: .frag))
            from = at + d * (Mech.beamVsStructure.reach * 1.2)
            if dot(b - from, d) <= 0 { break }
        }
        blastCars(at: b, reach: 4, by: s)
    }

    // MARK: moving (host and the pilot's own Mac)

    /// How its moves, the void, its jump and the beam move it: the speed it's after (in place of a walk's), and how hard
    /// it gets there. Nil when it walks as any mech does.
    func raijinMotion(_ s: Soldier, _ m: Mech, cmd: UserCmd, wish: float2, running: Bool, ready: Bool, dt: Float) -> (target: float2, accel: Float)? {
        let sp = m.spec
        let st = m.raijin
        let onGround = m.pos.y <= mechGround(m.pos) + 0.08
        let fwd = float2(-sin(m.yaw), -cos(m.yaw))
        var horizontal = float2(m.vel.x, m.vel.z)
        let speed = length(horizontal)
        let busy = st.moveT > 0 || st.healT > 0 || st.laserT > 0
        // Jump, on the ground (in the void too), out of a move.
        if cmd.jump && !st.jumpHeld && ready && onGround && !busy {
            m.pos.y += 0.1
            m.vel.y = Mech.raijinJump
                if !replayingPrediction { onSound?(.mechDash(m.pos + float3(0, Mech.size * 2, 0), own: s === player)) }
        }
        m.raijin.jumpHeld = cmd.jump
        // Crouch: into the void, when it may; in it, out again early.
        let press = cmd.crouch && !st.crouchHeld
        m.raijin.crouchHeld = cmd.crouch
        let before = st.voidT
        if press && ready && st.voidT <= 0 && st.voidCool <= 0 && !busy {
            m.raijin.voidT = 1e-4
            m.raijin.guardK = 0
        } else if st.voidT > 0 {
            m.raijin.voidT += dt
            if press && st.voidT >= Mech.raijinVoidOpen + Mech.raijinVoidMin || m.raijin.voidT >= Mech.raijinVoidOpen + Mech.raijinVoidTime || !ready {
                endVoid(m)
            }
        } else {
            m.raijin.voidCool = Swift.max(0, st.voidCool - dt)
        }
        voidEdges(m, before: before, own: s === player)
        // Healing, it stands.
        if st.healT > 0 { return (.zero, 300) }
        if st.moveT > 0 {
            let mv = m.raijinMove
            if m.raijin.step == 4 {
                // The leap: up as it sets out, over to where it comes down in the air time, and down.
                let t = st.moveT
                if t < Mech.leapStart { return (.zero, 200) }
                // Up in an arc to `leapHeight` and down again on the leap's own clock, not gravity's: high, and quick.
                let arc = (t - Mech.leapStart) / Mech.leapAir
                if arc < 1 && (!onGround || arc < 0.5) {
                    if onGround { m.pos.y += 0.1 }
                    m.vel.y = 4 * Mech.leapHeight * (1 - 2 * arc) / Mech.leapAir + Body.gravity * dt
                }
                let left = Swift.max(Mech.leapStart + Mech.leapAir - t, 0.05)
                let to = float2(st.leapTo.x - m.pos.x, st.leapTo.z - m.pos.z)
                if t > Mech.leapStart + Mech.leapAir || onGround && t > Mech.leapStart + 0.2 { return (.zero, 300) }
                var v = to / left
                if length(v) > 60 { v = normalize(v) * 60 }
                return (v, 400)
            }
            // The jump: snapped up, held, slammed down (`raijinSlam` where it lands).
            if mv.hop > 0 {
                let t = st.moveT
                if t < Mech.hopRise {
                    if onGround { m.pos.y += 0.1 }
                    m.vel.y = 2 * Mech.hopHeight / Mech.hopRise * (1 - t / Mech.hopRise) + Body.gravity * dt
                } else if t < Mech.hopRise + Mech.hopHang {
                    m.vel.y = Body.gravity * dt
                } else if !onGround {
                    m.vel.y = -Mech.hopSlam
                }
                return (wish * sp.walkSpeed * 0.3, sp.accel)
            }
            return (wish * sp.walkSpeed * 0.3, sp.accel)
        }
        // In the void: quicker than it runs, on the ground; tearing it open, slowed.
        if m.raijin.voidT > 0 && (onGround || m.vel.y == 0) {
            let open = m.raijin.voidT < Mech.raijinVoidOpen
            return (wish * sp.runSpeed * (open ? 0.5 : Mech.raijinVoidSpeed), sp.accel * 1.6)
        }
        // In the air: what speed it has kept, the stick turning it a little.
        if !onGround && m.vel.y != 0 {
            return (Game.raijinAccelerate(horizontal, wish, cap: Mech.raijinAir.cap, accel: Mech.raijinAir.accel * dt), 1e5)
        }
        // Firing the beam: a slow walk, shoved back against it.
        if st.laserT > 0 {
            let flat = float2(m.aimDir.x, m.aimDir.z)
            let back = -(length(flat) > 0.01 ? normalize(flat) : fwd) * Mech.beamPush * saturate(st.laserT / 0.2)
            return (wish * sp.walkSpeed * Mech.beamSlow + back, sp.accel)
        }
        if st.guardK > 0 { return (wish * sp.walkSpeed * (1 - (1 - Mech.guardWalk) * st.guardK), sp.accel) }
        return nil
    }

    /// The beam's recoil, thrown into its pilot's view (on the pilot's own Mac, or the host's for a bot), as a gun's
    /// kick is down its sights: from when it last kicked (`kickAt`) to now on the beam's clock, so it is had once however
    /// often it's asked. A player holds it with the mouse; a bot pulls most of it back as it does a gun's.
    func raijinBeamKick(_ m: Mech, dt: Float) {
        guard !replayingPrediction else { return }
        let t1 = m.raijin.laserT
        guard t1 > 0, let pilot = m.pilot.flatMap(soldier), pilot === player || pilot.brain != nil else {
            m.raijin.kickAt = 0
            m.raijin.kickDue = .zero
            return
        }
        let t0 = t1 >= m.raijin.kickAt ? m.raijin.kickAt : 0
        m.raijin.kickAt = t1
        guard t1 > t0 else { return }
        // The sway, side to side and a little up and down, as a place on its clock; had as the change since.
        func sway(_ t: Float) -> float2 {
            let k = Mech.beamSway * saturate(t / 0.4)
            return float2(k * (0.65 * sin(t * 1.9) + 0.35 * sin(t * 4.7 + 1.3)), 0.35 * k * sin(t * 2.6 + 0.7))
        }
        var d = sway(t1) - sway(t0)
        d.y += Mech.beamClimb * (t1 - t0)
        // The jolt as it fires, and the jerks: eased in over a few hundredths of a second, as a gun's kick is.
        if t0 <= 0 { m.raijin.kickDue.y += Mech.beamStartKick }
        let n0 = Int(t0 / Mech.beamJerkEvery), n1 = Int(t1 / Mech.beamJerkEvery)
        if n1 > n0 {
            let h = sin(Float(n1) * 12.9898 + Float(m.id) * 78.233) * 43758.5453
            let side = (h - h.rounded(.down)) * 2 - 1
            m.raijin.kickDue += float2(Mech.beamJerk * (side < 0 ? Swift.min(side, -0.45) : Swift.max(side, 0.45)), Mech.beamJerk * 0.3)
        }
        let ease = m.raijin.kickDue * (1 - exp(-(t1 - t0) / Game.kickTime))
        m.raijin.kickDue -= ease
        d += ease
        if let b = pilot.brain {
            let held = simd_clamp(0.55 + 0.25 * b.aim.recoilControl, 0, 0.95)
            b.aimPitch = Swift.min(0.75, b.aimPitch + d.y * (1 - held))
            b.aimYaw = wrapAngle(b.aimYaw - d.x * (1 - held))
        } else {
            pilot.pitch = simd_clamp(pilot.pitch + d.y, -0.95, 0.75)
            pilot.yaw = wrapAngle(pilot.yaw - d.x)
        }
    }

    /// The jump's slam landing, wherever it's seen: once, as it comes down out of its hang onto the ground, a smash of
    /// dust and stones thrown out round it, a flash, a crash and the ground shaking.
    func raijinSlam(_ m: Mech) {
        guard !replayingPrediction, m.raijin.moveT > Mech.hopRise + Mech.hopHang, m.raijin.step == 1, !m.raijin.slammed else { return }
        let g = mechGround(m.pos)
        guard m.pos.y <= g + 0.4 else { return }
        m.raijin.slammed = true
        let at = float3(m.pos.x, g, m.pos.z)
        effects.addSmash(at: at, radius: 11) { [unowned self] q in self.mechGround(float3(q.x, at.y + 2, q.z)) }
        effects.addLight(at + float3(0, 2, 0), color: float3(6, 12, 26), radius: 26, life: 0.35)
        let own = pilotedByPlayer(m)
        onSound?(.mechLand(at, kind: m.kind, strength: 1, own: own))
        onSound?(.mechStrike(at, punch: true, own: own))
        if let me = player, me.alive { shake = Swift.max(shake, saturate(0.9 - length(me.pos - at) / 60)) }
    }

    /// The beam heard, wherever it's seen firing: thunder as it starts, and its hum kept up every 1.8 s while it lasts.
    func raijinBeamSounds(_ m: Mech) {
        guard !replayingPrediction else { return }
        guard m.raijin.laserT > 0 else { m.raijin.beamHeard = false; return }
        let own = pilotedByPlayer(m)
        let at = m.shownPos + float3(0, m.spec.height * 0.6, 0)
        if !m.raijin.beamHeard {
            m.raijin.beamHeard = true
            m.raijin.humAt = time
            onSound?(.raijinBeam(at, start: true, own: own))
            onSound?(.raijinBeam(at, start: false, own: own))
        } else if time - m.raijin.humAt >= 1.8 {
            m.raijin.humAt = time
            onSound?(.raijinBeam(at, start: false, own: own))
        }
    }

    /// Out of the void, and the wait begins before it can go again.
    func endVoid(_ m: Mech) {
        m.raijin.voidT = 0
        m.raijin.voidCool = Mech.raijinVoidCool
    }

    /// Into the void or out of it (`before`, its time in it before this step): the tear where it went in or came out, a
    /// sound. Everywhere it's seen to happen, not again as a step is played over.
    func voidEdges(_ m: Mech, before: Float, own: Bool) {
        guard !replayingPrediction else { return }
        let now = m.raijin.voidT
        let at = m.pos + float3(0, m.spec.height * 0.45, 0)
        if before <= 0 && now > 0 {
            m.raijin.tearIn = m.pos
            m.raijin.tearInAt = time
            onSound?(.raijinVoid(at, into: true, own: own))
        } else if before > 0 && now <= 0 {
            m.raijin.tearOut = m.pos
            m.raijin.tearOutAt = time
            onSound?(.raijinVoid(at, into: false, own: own))
        }
    }

    /// Quake's accelerate, flat: speed added along `wish` (the stick), only up to `cap` along it, at most `accel` now.
    static func raijinAccelerate(_ v: float2, _ wish: float2, cap: Float, accel: Float) -> float2 {
        let l = length(wish)
        guard l > 0.05 else { return v }
        let dir = wish / l
        let add = cap * Swift.min(l, 1) - dot(v, dir)
        return add > 0 ? v + dir * Swift.min(add, accel) : v
    }

    /// What reaches a RAIJIN on guard: half of a blow its blade can turn (`parry`), with a ring of steel and sparks off
    /// the blade. On the host, from `damageMech`.
    func raijinParry(_ m: Mech, _ amount: Float, parry: Bool) -> Float {
        guard m.isRaijin, parry, m.raijin.guardK >= 0.99 else { return amount }
        let tip = m.katana(pose(of: m))
        let mid = (tip.grip + tip.tip) * 0.5
        meleeSparks(at: mid, dir: float3(0, 1, 0), size: 0.8)
        onSound?(.katana(.deflect, mid, own: m.pilot == player?.id))
        return amount * Mech.guardBlock
    }

    /// Its own step, piloted or not (host): its moves play on, its beam fires out, its healing finishes.
    func raijinIdle(_ m: Mech, _ dt: Float) {
        guard m.pilot == nil else { return }
        if m.raijin.moveT > 0 || m.raijin.healT > 0 || m.raijin.laserT > 0 { raijinMoves(nil, m, dt: dt) }
        m.raijin.comboCool = Swift.max(0, m.raijin.comboCool - dt)
        if m.raijin.moveT <= 0 { m.raijin.flash = Swift.max(0, m.raijin.flash - dt) }
        // Left, it comes out of the void.
        if m.raijin.voidT > 0 {
            let before = m.raijin.voidT
            endVoid(m)
            voidEdges(m, before: before, own: false)
        }
        m.raijin.voidCool = Swift.max(0, m.raijin.voidCool - dt)
        m.raijin.guardK = Swift.max(0, m.raijin.guardK - dt / Mech.raijinGuardTime)
    }
}

extension Game {
    // MARK: online

    /// What the others are told of a RAIJIN. On the host.
    func raijinNet(_ m: Mech) -> RaijinNet {
        var n = RaijinNet()
        let s = m.raijin
        func t(_ x: Float) -> UInt8 { UInt8(clamping: Int((x * 100).rounded(.up))) }
        n.step = UInt8(clamping: s.step)
        n.moveT = t(s.moveT); n.healT = t(s.healT)
        n.voidT = UInt16(clamping: Int((s.voidT * 100).rounded(.up)))
        n.voidCool = UInt8(clamping: Int((s.voidCool * 10).rounded(.up)))
        n.laserT = UInt16(clamping: Int((s.laserT * 100).rounded(.up)))
        n.charge = UInt8(clamping: Int((s.charge * 255).rounded()))
        n.flash = t(s.flash)
        n.guardK = UInt8(clamping: Int((s.guardK * 255).rounded()))
        n.leapTo = s.leapTo
        return n
    }

    /// On a client: a RAIJIN as the host has it, its moves eased onto the host's where they've drifted.
    func takeRaijinNet(_ m: Mech, _ n: RaijinNet) {
        var s = m.raijin
        func take(_ v: inout Float, _ host: UInt8) {
            let h = Float(host) / 100
            if host == 0 || v == 0 || abs(v - h) > 0.12 { v = h }
        }
        if Int(n.step) != s.step { s.moveT = 0 }
        s.step = Int(n.step)
        take(&s.moveT, n.moveT); take(&s.healT, n.healT)
        let before = s.voidT
        let void = Float(n.voidT) / 100
        if n.voidT == 0 || s.voidT == 0 || abs(s.voidT - void) > 0.2 { s.voidT = void }
        let cool = Float(n.voidCool) / 10
        if abs(s.voidCool - cool) > 0.3 { s.voidCool = cool }
        let laser = Float(n.laserT) / 100
        if n.laserT == 0 || s.laserT == 0 || abs(s.laserT - laser) > 0.2 { s.laserT = laser }
        s.charge = Float(n.charge) / 255
        s.guardK = Float(n.guardK) / 255
        // A strike the host saw lights the blade here too.
        if n.flash > 0 && Float(n.flash) / 100 > s.flash + 0.1 { s.flash = Float(n.flash) / 100 }
        s.leapTo = n.leapTo
        m.raijin = s
        voidEdges(m, before: before, own: m.pilot != nil && m.pilot == player?.id)
    }

    /// On a client, each frame: a RAIJIN's moves play on until the host's word.
    func raijinClientStep(_ m: Mech, own: Bool, dt: Float) {
        func run(_ v: inout Float, _ end: Float) { if v > 0 { v = v + dt < end ? v + dt : 0 } }
        run(&m.raijin.moveT, m.raijinMove.time)
        // Its own pilot's Mac plays its void out as it moves it (`raijinMotion`); everyone else's, here.
        if !own {
            let before = m.raijin.voidT
            run(&m.raijin.voidT, Mech.raijinVoidOpen + Mech.raijinVoidTime)
            if before > 0 && m.raijin.voidT <= 0 { m.raijin.voidCool = Mech.raijinVoidCool }
            if m.raijin.voidT <= 0 { m.raijin.voidCool = Swift.max(0, m.raijin.voidCool - dt) }
            voidEdges(m, before: before, own: false)
        }
        if m.raijin.laserT > 0, let pilot = m.pilot, pilot == player?.id { shake = Swift.max(shake, 0.22) }
        run(&m.raijin.healT, Mech.raijinHealTime)
        run(&m.raijin.laserT, m.beamTime)
        if own { raijinBeamKick(m, dt: dt) }
        raijinBeamSounds(m)
        raijinSlam(m)
        m.raijin.flash = Swift.max(0, m.raijin.flash - dt)
    }
}

/// A RAIJIN's own over the network (`MechNet.raijin`): its combo's move and how far into it, its healing (hundredths of
/// a second), the beam's time and the void's (hundredths), until it can go into the void again (tenths), its core's
/// charge (255ths), its blade's light after a strike (hundredths), how far its guard is up (255ths), where its leap
/// comes down.
struct RaijinNet: Equatable {
    var step: UInt8 = 0
    var moveT: UInt8 = 0
    var healT: UInt8 = 0
    var laserT: UInt16 = 0
    var voidT: UInt16 = 0
    var voidCool: UInt8 = 0
    var charge: UInt8 = 0
    var flash: UInt8 = 0
    var guardK: UInt8 = 0
    var leapTo = float3.zero

    func encode(_ w: inout ByteWriter) {
        w.u8(step); w.u8(moveT); w.u8(healT)
        w.u16(laserT); w.u16(voidT); w.u8(voidCool)
        w.u8(charge); w.u8(flash); w.u8(guardK)
        w.vec(leapTo)
    }

    init() {}

    init(_ r: inout ByteReader) {
        step = r.u8(); moveT = r.u8(); healT = r.u8()
        laserT = r.u16(); voidT = r.u16(); voidCool = r.u8()
        charge = r.u8(); flash = r.u8(); guardK = r.u8()
        leapTo = r.vec()
    }
}

extension Mech.Spec {
    /// RAIJIN: between SYLVARA's height and the first mech's, quick, bought whole with its katana and its core.
    static let raijin = Mech.Spec(
        kind: .raijin, name: Mech.raijinName, price: Mech.raijinPrice, maxHealth: 8000, baseHealth: 8000,
        radius: 1.0 * Mech.size, height: 4.4 * Mech.size, walkSpeed: 14, runSpeed: 25.5, dashSpeed: 0, dashTime: 0, dashCharges: 0,
        dashRecharge: 1, accel: 34, reach: 1.0 * Mech.size + 3, embarkTime: 0.9,
        hipHeight: 2.3 * Mech.size, hipHalf: 0.42 * Mech.size, thigh: 1.05 * Mech.size, shin: 1.08 * Mech.size, ankle: 0.22 * Mech.size,
        waist: 0.3 * Mech.size, shoulder: float3(0.86, 1.2, 0) * Mech.size, cockpit: float3(0, 1.55, -0.3) * Mech.size,
        thighR: 0.26 * Mech.size, shinR: 0.22 * Mech.size, footR: 0.26 * Mech.size,
        strideBase: 0.42, strideGain: 0.034, bob: 0.1, lean: 0.07, liftBase: 0.22, liftGain: 0.017, footOut: 0.03,
        sway: 0.05, roll: 0.04, twist: 0.06, toeOut: 0.03, toeDip: 0, stompRadius: 1.9,
        viewUp: 1.75 * Mech.size, viewSide: 1.15 * Mech.size, viewBack: 7.6 * Mech.size, parts: "raijin_parts.json", shop: [])
}
