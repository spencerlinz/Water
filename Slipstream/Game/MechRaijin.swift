import Foundation
import simd

// RAIJIN (`Mech.Kind.raijin`): a samurai mech between SYLVARA's size and the first mech's, quick on its feet, with a
// lightning katana held in both hands and an open ring through its chest.
//
// - Fire: the katana's combo, a move a press, each chained onto the one before while it is still cutting. Three moves
//   to start (the COMBO line's Mk I), four at Mk II, five at Mk III, each bouncing it about: down low, up off the ground,
//   a slide to its right a mech's length, another, and last a leap into the air onto the nearest enemy, homing on them
//   as it comes down, the katana slashing down where it lands.
// - Sprint and Crouch: a slide. Jump: a jump (mechs don't jump; this one does).
// - The sights key: a 180° spin that stabs whoever is behind it. Struck, they're stuck on the blade for 3 s while it
//   drains 33% of all their health (three ticks of 11%), healing RAIJIN by as much: a SEEKER's or a GABRIEL's worth
//   heals it whole. GABRIEL's shield turns the stab aside.
// - Its core, the ring in its chest, charges with the damage it does to other mechs (kills count for nothing, people on
//   foot for nothing). Charged, the grenade key fires it: a beam out of its chest for 8 s (Mk I of the CORE line), 10 s
//   (Mk II), 12 s (Mk III), that does 400 every tenth of a second (4,000 a second) to all it passes through, bucking and shoving RAIJIN back, and tears through buildings.
//
// Its four lines: CORE (the beam's time), ARMOR (8,000 to start; it looks more and more samurai), COMBO (its length) and
// BLADE (the katana's damage). All four come with it at Mk I; II and III are bought.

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

    /// The length of a mech, as the user's "slide right (like a mech length)".
    static let raijinSlide: Float = 13
    /// Down, up, a slide right, another, and the leap.
    static let raijinMoves = [
        RaijinMove(time: 0.42, strike: 0.2, chain: 0.24, reach: 17, arc: 0.75, power: 1, low: 0.38),
        RaijinMove(time: 0.5, strike: 0.2, chain: 0.26, reach: 17, arc: 0.7, power: 1.1, hop: 9),
        RaijinMove(time: 0.48, strike: 0.24, chain: 0.3, reach: 18, arc: 1.2, power: 1.2, slide: raijinSlide, low: 0.18),
        RaijinMove(time: 0.48, strike: 0.24, chain: 0.3, reach: 18, arc: 1.2, power: 1.3, slide: raijinSlide, low: 0.18),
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
    var raijinMove: RaijinMove { Mech.raijinMoves[Swift.min(Swift.max(raijin.step, 0), Mech.raijinMoves.count - 1)] }

    // MARK: moving

    /// Its slide, as someone on foot slides (`Move`), at its size (about three times theirs): Crouch with speed starts
    /// one, pushed to `raijinSlideBoost` once every `raijinSlideCool`; it runs on while Crouch is held, slowing as theirs
    /// does (a slope's pull along it too), steered a little, and ends below `raijinSlideEnd`. A jump out of it keeps its
    /// speed.
    static let raijinSlideMin: Float = 18
    static let raijinSlideBoost: Float = 31
    static let raijinSlideCool: Float = 2
    static let raijinSlideEnd: Float = 9
    static let raijinSlideMax: Float = 54
    static let raijinSlideDrag: Float = 4.6
    static let raijinSlideFriction: Float = 0.8
    static let raijinSlideSteer = (accel: Float(19), cap: Float(3.2))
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

    // MARK: the stab

    /// The spin and stab: its time, when it strikes behind, its reach behind and how wide; the wait after it; how long they
    /// are stuck and drained, in how many ticks, each this much of all their health; what it does as it goes in.
    static let stabTime: Float = 0.55
    static let stabStrike: Float = 0.34
    static let stabReach: Float = 16
    static let stabArc: Float = 0.75
    static let stabRest: Float = 9
    static let drainTime: Float = 3
    static let drainTicks = 3
    static let drainShare: Float = 0.11
    static let stabVsMech: Float = 400
    static let stabVsSoldier: Float = 30
    static let stabName = "RAIJIN stab"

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
    /// The beam's kick: it shoves RAIJIN back (m/s, against where it fires) and shakes its pilot's view, and the beam
    /// wanders round where it is aimed by up to about `beamSway` (radians).
    static let beamPush: Float = 5
    static let beamSway: Float = 0.045
    static let beamVsStructure = (damage: Float(9000), reach: Float(7))
    static let beamHoles = 8
    static let beamName = "RAIJIN core"
    static let swordName = "RAIJIN katana"
    /// How long the beam lasts at each of the CORE line's marks.
    var beamTime: Float { [8, 8, 10, 12, 14][Swift.min(Swift.max(mark(.cannon), 0), 4)] }

    /// The way the beam goes, and where it starts: out of the ring in its chest toward where its pilot aims.
    func corePoint(_ p: Pose) -> float3 { p.torso.transformPoint(Mech.raijinCore * Mech.size) }

    /// How low it is into a move or a slide (of the parts' size), for its hips (`bipedPose`).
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
        low = Swift.max(low, 0.45 * ease(st.slideK))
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
    /// The stab: drawn back by the hip, then thrust straight out (behind it, the body turned round).
    static let stabHolds = (cock: Hold(az: 0.35, el: -0.35, dist: 0.55, tipAz: 0.05, tipEl: -0.05),
                            thrust: Hold(az: 0.05, el: -0.2, dist: 1.85, tipAz: 0, tipEl: -0.12))
    /// On guard: the katana held up across it in both hands, its hilt out to the right and its point to the left.
    static let guardHold = Hold(az: 0.3, el: -0.35, dist: 1.25, tipAz: -1.25, tipEl: 0.3)
    /// Firing the core: the katana held out low to the right, out of the beam's way.
    static let beamHold = Hold(az: 1.05, el: -0.5, dist: 1.05, tipAz: 0.9, tipEl: -0.8)

    /// How far round it has spun for the stab (0 facing where it aims, 1 turned right round), and the stab's own hold.
    var stabSpin: Float {
        let st = raijin
        func ease(_ x: Float) -> Float { let c = saturate(x); return c * c * (3 - 2 * c) }
        if st.stabT > 0 { return ease(st.stabT / Mech.stabStrike) }
        if st.pinT > 0 { return 1 - ease((st.pinT - Mech.drainTime + 0.35) / 0.35) }
        return 0
    }

    /// The katana's hold now, and how much the left hand is on it.
    var raijinHold: (hold: Hold, twoHands: Float) {
        let st = raijin
        func ease(_ x: Float) -> Float { let c = saturate(x); return c * c * (3 - 2 * c) }
        if st.stabT > 0 || st.pinT > 0 {
            let t = st.stabT > 0 ? st.stabT : Mech.stabTime
            let cock = ease(t / 0.18), thrust = ease((t - Mech.stabStrike + 0.08) / 0.1)
            let out = st.pinT > 0 ? 1 - ease((st.pinT - Mech.drainTime + 0.3) / 0.3) : (st.stabT > 0 ? 1 : 0)
            let h = Hold.mix(Hold.mix(Mech.restHold, Mech.stabHolds.cock, cock), Mech.stabHolds.thrust, thrust)
            return (Hold.mix(Mech.restHold, h, out), 1)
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
        return (Hold.mix(Mech.restHold, Mech.guardHold, ease(st.guardK)), 1)
    }

    /// Its upper body as posed: the torso turned into each cut (round behind it for the stab), the katana in both hands
    /// where its hold puts it, reached by their elbows; the skirts hanging clear of its legs.
    func raijinUpperBody(_ p: inout Pose, lean: Float, bend: Float, settle: Float, twist walkTwist: Float, upright: Float) {
        let sp = spec, k = Mech.size
        let (hold, two) = raijinHold
        let st = raijin
        // Into a cut it turns with the blade; for the stab it turns right round.
        let swing = st.moveT > 0 ? 0.35 * hold.tipAz * Swift.min(1, two) : 0
        let turn = swing + .pi * stabSpin
        let bow: Float = st.moveT > 0 && st.step == 4 ? -0.25 * sin(.pi * saturate(st.moveT / raijinMove.time)) : 0
        let slideLean: Float = -0.18 * st.slideK
        p.torso = p.pelvis * float4x4(translation: float3(0, sp.waist, 0)) * float4x4(rotationZ: -upright)
            * float4x4(rotationY: yaw - legYaw + walkTwist + turn)
            * float4x4(rotationX: -lean - bend + bow + slideLean - 0.08 * Swift.max(two, 0) * cos(hold.tipEl))
        let up = float3(0, 1, 0)
        let torsoRight = normalize(p.torso.transformDir(float3(1, 0, 0)))
        let torsoBack = normalize(p.torso.transformDir(float3(0, 0, 1)))
        let shoulderR = p.torso.transformPoint(sp.shoulder), shoulderL = p.torso.transformPoint(sp.shoulder * float3(-1, 1, 1))
        let middle = p.torso.transformPoint(float3(0, sp.shoulder.y - 0.2 * k, -0.15 * k))
        let upper = Mech.raijinUpperArm * k, fore = Mech.raijinForearm * k

        // Aim the blade a little with the pilot's pitch, as it cuts and as it rests.
        let tilt = simd_clamp(pitch, -0.6, 0.5) * 0.5
        let grip = middle + normalize(p.torso.transformDir(Mech.way(hold.az, hold.el + tilt))) * (hold.dist * k)
        let tipDir = normalize(p.torso.transformDir(Mech.way(hold.tipAz, hold.tipEl + tilt)))
        let handR = grip + tipDir * (-Mech.katanaRightHand * k)
        // The handle runs through the fist square to the forearm, and the wrist bends toward the little finger (up to
        // `katanaWrist`) to point the blade further down along the arm than square would: a blade held low, without the
        // arm twisted round to keep it square. Found in a few passes: the arm for the handle, the bend for that arm.
        let pole = normalize(torsoBack * 0.6 + torsoRight * 0.7 - up * 0.3)
        var square = tipDir, wrist: Float = 0
        var (armR, foreR) = Mech.clericSquareArm(shoulder: shoulderR, hand: handR, handle: -square, upper: upper, fore: fore, pole: pole)
        for _ in 0..<3 {
            let along = normalize(foreR.transformDir(float3(0, -1, 0)))
            wrist = simd_clamp(asin(simd_clamp(dot(tipDir, along), -1, 1)), 0, Mech.katanaWrist)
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
        // The left hand on the handle below the right (when both hold it), else by its side.
        let held = p.spear.transformPoint(float3(0, 0, Mech.katanaLeftHand * k))
        let side = p.torso.transformPoint(float3(-1.0, -0.55, -0.12) * k)
        let handL = side + (held - side) * saturate(two)
        let handleL = normalize(-tipDir * saturate(two) + (-torsoBack * 0.9 - torsoRight * 0.3) * (1 - saturate(two)))
        let (armL, foreL) = Mech.clericSquareArm(shoulder: shoulderL, hand: handL, handle: handleL, upper: upper, fore: fore,
                                                 pole: normalize(torsoBack * 0.6 - torsoRight * 0.7 - up * 0.3))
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

/// A RAIJIN's own state (`MechRaijin.swift`): its combo, slide, stab and drain, and its core.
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
    /// The slide: seconds into it (0 for none), which way it set out, and until it next gets its push; how low it is
    /// for it (0–1, eased, for its pose); whether Crouch was held, and Jump; whether it was in the air last step.
    var slideT: Float = 0
    var slideDir = float2(0, -1)
    var slideCool: Float = 0
    var slideK: Float = 0
    var crouchHeld = false
    var jumpHeld = false
    var aloft = false
    /// On guard: how far the katana is up across it (0–1).
    var guardK: Float = 0
    /// The stab: seconds into it, and until the next. Stuck on it: who (a soldier's id, or a mech's id + 1000; -1 none),
    /// seconds since, and the ticks of the drain done.
    var stabT: Float = 0
    var stabCool: Float = 0
    /// The blade's light: it's cold steel until it strikes something, then burns for a moment (seconds left).
    var flash: Float = 0
    var pinned = -1
    var pinT: Float = 0
    var drained = 0
    /// The core: how full (0–1); firing, seconds into it (0 for not), and since its last tick.
    var charge: Float = 0
    var laserT: Float = 0
    var tickT: Float = 0
}

extension Game {
    // MARK: its pilot's input (host)

    /// Its katana, its stab and its core, for whoever pilots it. On the host.
    func raijinWeapons(_ s: Soldier, _ m: Mech, cmd: UserCmd, pose p: Mech.Pose, ready: Bool, dt: Float) {
        let press = cmd.fire && !m.raijin.fireHeld
        m.raijin.fireHeld = cmd.fire
        let st = m.raijin
        let busy = st.stabT > 0 || st.pinT > 0 || st.laserT > 0
        if press && ready && !busy {
            if st.moveT <= 0 {
                if st.comboCool <= 0 { startMove(s, m, 0) }
            } else if st.step + 1 < m.comboLength {
                m.raijin.queued = true
            }
        }
        // On guard while the sights key is held, out of every move.
        let guarding = cmd.katanaGuard && ready && !busy && st.moveT <= 0 && st.slideT <= 0
        m.raijin.guardK = guarding ? Swift.min(1, st.guardK + dt / Mech.raijinGuardTime) : Swift.max(0, st.guardK - dt / Mech.raijinGuardTime)
        // The spin stab: the melee key (the sights key is its guard).
        if cmd.melee && ready && !busy && st.moveT <= 0 && st.stabCool <= 0 {
            m.raijin.stabT = dt
            m.raijin.slideT = 0
            onSound?(.mechSwing(m.pos + float3(0, m.spec.hipHeight, 0), own: s === player))
        }
        if cmd.grenade && ready && st.charge >= 1 && st.laserT <= 0 && st.pinT <= 0 && st.stabT <= 0 { fireCore(s, m) }
        raijinMoves(s, m, dt: dt)
    }

    /// A move of the combo begins: a sound, and the leap sets out for whoever is nearest.
    func startMove(_ s: Soldier?, _ m: Mech, _ step: Int) {
        m.raijin.step = step
        m.raijin.moveT = 1e-4
        m.raijin.queued = false
        m.raijin.landed = false
        m.raijin.slideT = 0
        let mv = m.raijinMove
        if mv.hop > 0 {
            m.pos.y += 0.1
            m.vel.y = mv.hop
        }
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

    /// Its moves played on, each striking when it comes to it; the stab and its drain; the core's beam. On the host.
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
        m.raijin.stabCool = Swift.max(0, m.raijin.stabCool - dt)
        m.raijin.slideCool = Swift.max(0, m.raijin.slideCool - dt)
        m.raijin.flash = Swift.max(0, m.raijin.flash - dt)
        if m.raijin.stabT > 0 {
            let before = m.raijin.stabT
            m.raijin.stabT += dt
            if before < Mech.stabStrike && m.raijin.stabT >= Mech.stabStrike, let by { stab(by, m) }
            if m.raijin.stabT >= Mech.stabTime {
                m.raijin.stabT = 0
                if m.raijin.pinned < 0 { m.raijin.stabCool = Mech.stabRest }
            }
        }
        if m.raijin.pinT > 0 { drain(by, m, dt: dt) }
        if m.raijin.laserT > 0 { beam(by, m, dt: dt) }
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
            if raijinCleave(s, m, from: at, reach: Mech.leapBlast + m.spec.radius, arc: .pi) { m.raijin.flash = Mech.bladeFlash }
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
        if raijinCleave(s, m, from: m.pos, reach: mv.reach, arc: mv.arc) { m.raijin.flash = Mech.bladeFlash }
    }

    /// A cut through buildings: every part of one in the blade's sweep (`arc` either side of where it faces, out to
    /// `reach`, from its feet to over its head) is broken, and whatever stood on them comes down after. Whether it met
    /// any. On the host.
    @discardableResult
    func raijinCleave(_ s: Soldier, _ m: Mech, from o: float3, reach: Float, arc: Float) -> Bool {
        guard role != .client, !buildingsStand, let city = map.city?.structure else { return false }
        let ground = mechGround(o), top = m.spec.height
        let box = AABB(min: float3(o.x - reach, ground, o.z - reach), max: float3(o.x + reach, ground + top, o.z + reach))
        guard !city.buildings(near: box).isEmpty else { return false }
        // Where the blade meets a wall, fanned across its swing and up its height.
        let fans = Swift.max(3, Int((arc * reach / 2.5).rounded(.up)))
        var met: [Int32: float3] = [:]
        for i in 0...fans {
            let a = m.yaw + arc * (Float(i) / Float(fans) * 2 - 1)
            let dir = float3(-sin(a), 0, -cos(a))
            let base = float3(o.x, ground, o.z)
            for h in stride(from: Float(1.5), through: top, by: 2.5) {
                let a0 = base + float3(0, h, 0) + dir * 2, a1 = base + float3(0, h, 0) + dir * reach
                guard let cut = structureAlong(a0, a1, within: 0.8) else { continue }
                for b in city.buildings(near: AABB(min: cut - 1.2, max: cut + 1.2)) where met[b] == nil { met[b] = cut }
            }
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

    // MARK: the stab

    /// The stab lands behind it: the nearest enemy there is stuck on the blade (not through GABRIEL's shield: it glances
    /// off that). On the host.
    func stab(_ s: Soldier, _ m: Mech) {
        let behind = float2(sin(m.yaw), cos(m.yaw))
        func there(_ q: float3, wide: Float) -> Float? {
            let d = float2(q.x - m.pos.x, q.z - m.pos.z), l = length(d)
            guard l < Mech.stabReach + wide, abs(q.y - m.pos.y) < m.spec.height else { return nil }
            if l < m.spec.radius + wide + 1 { return l }
            let off = acos(simd_clamp(dot(d / l, behind), -1, 1))
            return off < Mech.stabArc + asin(Swift.min(wide / l, 1)) ? l : nil
        }
        var best = Float.greatestFiniteMagnitude, on = -1
        for v in soldiers where v.alive && v.mechID == nil && !v.kit.aboard && isEnemy(v, s) {
            if let d = there(v.pos, wide: 0.8), d < best { best = d; on = v.id }
        }
        for o in mechs where o !== m && o.landed && !o.wrecked && o.squad != m.squad {
            if let d = there(o.pos, wide: o.spec.radius), d - o.spec.radius < best { best = d - o.spec.radius; on = o.id + 1000 }
        }
        let tip = m.katana(pose(of: m)).tip
        guard on >= 0 else {
            onSound?(.mechSwing(tip, own: s === player))
            return
        }
        if on >= 1000, let o = mech(on - 1000) {
            // GABRIEL's shield turns it aside.
            let from = m.pos + float3(0, m.spec.hipHeight, 0)
            if o.isCleric && o.shieldPasses(pose(of: o), at: o.pos + float3(0, o.spec.hipHeight, 0), from: from) < 1 {
                meleeSparks(at: tip, dir: normalize(from - tip), size: 1.4)
                onSound?(.mechStrike(tip, punch: false, own: s === player))
                return
            }
            damageMech(o, Mech.stabVsMech * m.power(.sword), by: s, at: o.pos + float3(0, o.spec.hipHeight, 0), from: from, parry: true)
        } else if let v = soldier(on) {
            var dmg = Mech.stabVsSoldier
            hurtByMech(v, &dmg, by: s, weapon: Mech.stabName, headshot: false)
            guard v.alive else { return }
            v.pinnedBy = m.id
        }
        m.raijin.pinned = on
        m.raijin.pinT = 1e-4
        m.raijin.drained = 0
        meleeSparks(at: tip, dir: float3(0, 1, 0), size: 1.2)
        onSound?(.mechStrike(tip, punch: true, own: s === player))
    }

    /// Stuck on its blade: a tick of the drain each second, what comes off them going into RAIJIN's armour; let go when
    /// it's done, or they're gone. On the host.
    func drain(_ s: Soldier?, _ m: Mech, dt: Float) {
        let before = m.raijin.pinT
        m.raijin.pinT += dt
        let on = m.raijin.pinned
        let victimMech = on >= 1000 ? mech(on - 1000) : nil
        let victim = on >= 0 && on < 1000 ? soldier(on) : nil
        let gone = victimMech.map { $0.wrecked || $0.health <= 0 } ?? !(victim?.alive ?? false)
        // Held where the blade has them: the one stuck doesn't go anywhere.
        if let v = victim, !gone {
            v.vel = .zero
            v.pinnedBy = m.id
        }
        if let o = victimMech, !gone { o.vel.x = 0; o.vel.z = 0 }
        let every = Mech.drainTime / Float(Mech.drainTicks)
        if !gone, let s, Int(m.raijin.pinT / every) > Int(before / every), m.raijin.drained < Mech.drainTicks {
            m.raijin.drained += 1
            let tip = m.katana(pose(of: m)).tip
            var took: Float = 0
            if let o = victimMech {
                let amount = o.maxHealth * Mech.drainShare
                let had = o.health
                damageMech(o, amount, by: s, at: tip, from: nil, field: true)
                took = had - Swift.max(o.health, 0)
            } else if let v = victim {
                var dmg = 100 * Mech.drainShare
                let had = v.health
                hurtByMech(v, &dmg, by: s, weapon: Mech.stabName, headshot: false, field: true)
                took = Swift.max(0, had - Swift.max(v.health, 0))
            }
            m.health = Swift.min(m.maxHealth, m.health + took)
            effects.addLight(tip, color: float3(2, 16, 8), radius: 20, life: 0.4)
            onNetEvent?(.impact(pos: tip, normal: float3(0, 1, 0), metal: true, size: 250))
        }
        if gone || m.raijin.pinT >= Mech.drainTime {
            if let v = victim, v.pinnedBy == m.id { v.pinnedBy = nil }
            m.raijin.pinT = 0
            m.raijin.pinned = -1
            m.raijin.stabCool = Mech.stabRest
        }
    }

    /// Someone on foot stuck on a RAIJIN's blade: rooted where they are until it lets go.
    func raijinPin(_ s: Soldier, _ cmd: inout UserCmd) {
        guard let id = s.pinnedBy else { return }
        guard let m = mech(id), m.isRaijin, m.raijin.pinT > 0, m.raijin.pinned == s.id, s.alive, s.mechID == nil else {
            if role != .client { s.pinnedBy = nil }
            return
        }
        cmd.forward = 0
        cmd.strafe = 0
        cmd.jump = false
        cmd.sprint = false
        cmd.crouch = false
        s.vel.x = 0
        s.vel.z = 0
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
        m.raijin.slideT = 0
        let c = m.corePoint(pose(of: m))
        effects.addLight(c, color: float3(6, 14, 30), radius: 60, life: 0.8)
        onSound?(.explosion(c))
    }

    /// Where the beam goes: from the ring toward where its pilot aims, out to its reach.
    func beamLine(_ m: Mech) -> (from: float3, to: float3) {
        let c = m.corePoint(pose(of: m))
        let aim = role == .client ? c + m.aimDir * 100 : mechAim(m)
        var d = Game.unit(aim - c, or: m.aimDir)
        // It bucks as it fires: wandering round the aim, on the beam's own clock (the same on every Mac).
        let t = m.raijin.laserT
        let side = Game.unit(cross(d, float3(0, 1, 0)), or: float3(1, 0, 0)), lift = cross(side, d)
        let sway = Mech.beamSway * saturate(t / 0.3)
        d = normalize(d + side * sway * (0.65 * sin(t * 7.3) + 0.35 * sin(t * 17.9 + 1.3))
                        + lift * sway * (0.6 * sin(t * 5.1 + 0.7) + 0.4 * sin(t * 13.3 + 2.1)))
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

    /// How its moves, its slide, its jump and the beam move it: the speed it's after (in place of a walk's), and how hard
    /// it gets there. Nil when it walks as any mech does.
    func raijinMotion(_ s: Soldier, _ m: Mech, cmd: UserCmd, wish: float2, running: Bool, ready: Bool, dt: Float) -> (target: float2, accel: Float)? {
        let sp = m.spec
        let st = m.raijin
        let onGround = m.pos.y <= mechGround(m.pos) + 0.08
        let right = float2(cos(m.yaw), -sin(m.yaw)), fwd = float2(-sin(m.yaw), -cos(m.yaw))
        var horizontal = float2(m.vel.x, m.vel.z)
        let speed = length(horizontal)
        let busy = st.moveT > 0 || st.pinT > 0 || st.stabT > 0 || st.laserT > 0
        // Jump, on the ground (out of a slide too, keeping its speed), out of a move.
        if cmd.jump && !st.jumpHeld && ready && onGround && !busy {
            m.pos.y += 0.1
            m.vel.y = Mech.raijinJump
            m.raijin.slideT = 0
            if !replayingPrediction { onSound?(.mechDash(m.pos + float3(0, Mech.size * 2, 0), own: s === player)) }
        }
        m.raijin.jumpHeld = cmd.jump
        // Crouch with speed (pressed, or held as it lands): a slide, as on foot.
        let landing = st.aloft && onGround
        if (cmd.crouch && !st.crouchHeld || landing && cmd.crouch) && ready && onGround && !busy && st.slideT <= 0
            && speed >= (landing ? Mech.raijinSlideMin * 0.8 : Mech.raijinSlideMin) {
            m.raijin.slideT = 1e-4
            m.raijin.slideDir = horizontal / speed
            if st.slideCool <= 0 {
                horizontal *= Swift.max(speed, Mech.raijinSlideBoost) / speed
                m.raijin.slideCool = Mech.raijinSlideCool
            }
            if !replayingPrediction { onSound?(.mechDash(m.pos + float3(0, Mech.size, 0), own: s === player)) }
        }
        m.raijin.crouchHeld = cmd.crouch
        m.raijin.aloft = !onGround
        m.raijin.slideCool = Swift.max(0, m.raijin.slideCool - dt)
        m.raijin.slideK += ((m.raijin.slideT > 0 ? 1 : 0) - m.raijin.slideK) * Swift.min(1, dt * 9)
        if st.pinT > 0 || (st.stabT > 0 && st.pinned >= 0) { return (.zero, 300) }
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
            if mv.slide > 0 {
                let t = st.moveT / mv.time
                let going = t > 0.15 && t < 0.6
                return (going ? right * (mv.slide / (0.45 * mv.time)) : .zero, 260)
            }
            return (wish * sp.walkSpeed * 0.3, sp.accel)
        }
        // The slide: on while Crouch is held and it has speed, slowing as a slide on foot does.
        if m.raijin.slideT > 0 {
            if !cmd.crouch || !onGround || length(horizontal) < Mech.raijinSlideEnd {
                m.raijin.slideT = 0
            } else {
                m.raijin.slideT += dt
                var pull = float2.zero
                if let terrain = world.terrain, m.pos.y < terrain.height(m.pos.x, m.pos.z) + 0.1 {
                    let n = terrain.normal(m.pos.x, m.pos.z)
                    pull = float2(n.x, n.z) * n.y * Body.gravity
                }
                let v = length(horizontal), downhill = v > 1e-3 ? dot(pull, horizontal / v) : 0
                let k = Mech.raijinSlideFriction * (1 - 0.75 * saturate(downhill / 2.5))
                horizontal += pull * dt
                let v2 = length(horizontal)
                if v2 > 1e-3 { horizontal *= Swift.max(v2 - (Mech.raijinSlideDrag + k * v2) * dt, 0) / v2 }
                horizontal = Game.raijinAccelerate(horizontal, wish, cap: Mech.raijinSlideSteer.cap, accel: Mech.raijinSlideSteer.accel * dt)
                if length(horizontal) > Mech.raijinSlideMax { horizontal = normalize(horizontal) * Mech.raijinSlideMax }
                return (horizontal, 1e5)
            }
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

    /// Its own step, piloted or not (host): its moves play on, its stab's wait counts down, its beam fires out.
    func raijinIdle(_ m: Mech, _ dt: Float) {
        guard m.pilot == nil else { return }
        if m.raijin.moveT > 0 || m.raijin.stabT > 0 || m.raijin.pinT > 0 || m.raijin.laserT > 0 { raijinMoves(nil, m, dt: dt) }
        m.raijin.comboCool = Swift.max(0, m.raijin.comboCool - dt)
        m.raijin.stabCool = Swift.max(0, m.raijin.stabCool - dt)
        if m.raijin.moveT <= 0 { m.raijin.flash = Swift.max(0, m.raijin.flash - dt) }
        m.raijin.slideT = 0
        m.raijin.slideK = Swift.max(0, m.raijin.slideK - dt * 9)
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
        n.moveT = t(s.moveT); n.slideT = t(s.slideT); n.stabT = t(s.stabT)
        n.pinT = UInt16(clamping: Int((s.pinT * 100).rounded(.up)))
        n.laserT = UInt16(clamping: Int((s.laserT * 100).rounded(.up)))
        n.charge = UInt8(clamping: Int((s.charge * 255).rounded()))
        n.stabCool = UInt8(clamping: Int((s.stabCool * 10).rounded(.up)))
        n.flash = t(s.flash)
        n.guardK = UInt8(clamping: Int((s.guardK * 255).rounded()))
        n.pinned = Int16(clamping: s.pinned)
        n.leapTo = s.leapTo
        n.slideDir = s.slideDir
        return n
    }

    /// On a client: a RAIJIN as the host has it, its moves eased onto the host's where they've drifted; who's stuck on its
    /// blade held here too.
    func takeRaijinNet(_ m: Mech, _ n: RaijinNet) {
        var s = m.raijin
        func take(_ v: inout Float, _ host: UInt8) {
            let h = Float(host) / 100
            if host == 0 || v == 0 || abs(v - h) > 0.12 { v = h }
        }
        if Int(n.step) != s.step { s.moveT = 0 }
        s.step = Int(n.step)
        take(&s.moveT, n.moveT); take(&s.slideT, n.slideT); take(&s.stabT, n.stabT)
        let pin = Float(n.pinT) / 100
        if n.pinT == 0 || s.pinT == 0 || abs(s.pinT - pin) > 0.12 { s.pinT = pin }
        let laser = Float(n.laserT) / 100
        if n.laserT == 0 || s.laserT == 0 || abs(s.laserT - laser) > 0.2 { s.laserT = laser }
        s.charge = Float(n.charge) / 255
        s.stabCool = Float(n.stabCool) / 10
        s.guardK = Float(n.guardK) / 255
        // A strike the host saw lights the blade here too.
        if n.flash > 0 && Float(n.flash) / 100 > s.flash + 0.1 { s.flash = Float(n.flash) / 100 }
        s.leapTo = n.leapTo
        s.slideDir = n.slideDir
        let pinned = Int(n.pinned)
        for v in soldiers {
            if pinned == v.id && s.pinT > 0 { v.pinnedBy = m.id } else if v.pinnedBy == m.id { v.pinnedBy = nil }
        }
        s.pinned = pinned
        m.raijin = s
    }

    /// On a client, each frame: a RAIJIN's moves play on until the host's word.
    func raijinClientStep(_ m: Mech, dt: Float) {
        func run(_ v: inout Float, _ end: Float) { if v > 0 { v = v + dt < end ? v + dt : 0 } }
        run(&m.raijin.moveT, m.raijinMove.time)
        if m.raijin.slideT > 0 { m.raijin.slideT += dt }
        if m.raijin.laserT > 0, let pilot = m.pilot, pilot == player?.id { shake = Swift.max(shake, 0.22) }
        m.raijin.slideK += ((m.raijin.slideT > 0 ? 1 : 0) - m.raijin.slideK) * Swift.min(1, dt * 9)
        run(&m.raijin.stabT, Mech.stabTime)
        run(&m.raijin.pinT, Mech.drainTime)
        run(&m.raijin.laserT, m.beamTime)
        m.raijin.stabCool = Swift.max(0, m.raijin.stabCool - dt)
        m.raijin.flash = Swift.max(0, m.raijin.flash - dt)
    }
}

/// A RAIJIN's own over the network (`MechNet.raijin`): its combo's move and how far into it, its slide, its stab, how
/// long its blade has held someone (hundredths of a second), the beam's time (hundredths), its core's charge (255ths),
/// the stab's wait (tenths), its blade's light after a strike (hundredths), how far its guard is up (255ths), who's stuck on it, where its leap comes down and which way it slides.
struct RaijinNet: Equatable {
    var step: UInt8 = 0
    var moveT: UInt8 = 0
    var slideT: UInt8 = 0
    var stabT: UInt8 = 0
    var pinT: UInt16 = 0
    var laserT: UInt16 = 0
    var charge: UInt8 = 0
    var stabCool: UInt8 = 0
    var flash: UInt8 = 0
    var guardK: UInt8 = 0
    var pinned: Int16 = -1
    var leapTo = float3.zero
    var slideDir = float2(0, -1)

    func encode(_ w: inout ByteWriter) {
        w.u8(step); w.u8(moveT); w.u8(slideT); w.u8(stabT)
        w.u16(pinT); w.u16(laserT)
        w.u8(charge); w.u8(stabCool); w.u8(flash); w.u8(guardK)
        w.u16(UInt16(bitPattern: pinned))
        w.vec(leapTo)
        w.f32(slideDir.x); w.f32(slideDir.y)
    }

    init() {}

    init(_ r: inout ByteReader) {
        step = r.u8(); moveT = r.u8(); slideT = r.u8(); stabT = r.u8()
        pinT = r.u16(); laserT = r.u16()
        charge = r.u8(); stabCool = r.u8(); flash = r.u8(); guardK = r.u8()
        pinned = Int16(bitPattern: r.u16())
        leapTo = r.vec()
        slideDir = float2(r.f32(), r.f32())
    }
}

extension Mech.Spec {
    /// RAIJIN: between SYLVARA's height and the first mech's, quick, bought whole with its katana and its core.
    static let raijin = Mech.Spec(
        kind: .raijin, name: Mech.raijinName, price: Mech.raijinPrice, maxHealth: 8000, baseHealth: 8000,
        radius: 1.0 * Mech.size, height: 4.4 * Mech.size, walkSpeed: 14, runSpeed: 23, dashSpeed: 0, dashTime: 0, dashCharges: 0,
        dashRecharge: 1, accel: 34, reach: 1.0 * Mech.size + 3, embarkTime: 0.9,
        hipHeight: 2.3 * Mech.size, hipHalf: 0.42 * Mech.size, thigh: 1.05 * Mech.size, shin: 1.08 * Mech.size, ankle: 0.22 * Mech.size,
        waist: 0.3 * Mech.size, shoulder: float3(0.86, 1.2, 0) * Mech.size, cockpit: float3(0, 1.55, -0.3) * Mech.size,
        thighR: 0.26 * Mech.size, shinR: 0.22 * Mech.size, footR: 0.26 * Mech.size,
        strideBase: 0.42, strideGain: 0.034, bob: 0.1, lean: 0.07, liftBase: 0.22, liftGain: 0.017, footOut: 0.03,
        sway: 0.05, roll: 0.04, twist: 0.06, toeOut: 0.03, toeDip: 0, stompRadius: 1.9,
        viewUp: 1.75 * Mech.size, viewSide: 1.15 * Mech.size, viewBack: 7.6 * Mech.size, parts: "raijin_parts.json", shop: [])
}
