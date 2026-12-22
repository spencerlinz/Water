import Foundation
import simd

/// Climbing into THE SEEKER (`Docs/COCKPIT-ENTRY.md`, `Tools/build_mech_seeker.py`: `hatch`, `cab_fixed`). Its cab is the
/// robot lodged in its chest: the robot's face is a hatch hinged at the chin. It kneels and bows; its right arm reaches
/// down, its three talons splay open round the pilot and close under their arms; the bolts in the hatch's top rail
/// draw back and the face drops forward on its two rams like a jaw, level, its inside a step; the arm lifts the pilot up
/// and sets them crouching on that step; they duck in and drop into the seat; the arm swings back, the face comes up
/// and the bolts shoot home, and it stands. All of it `embarkT`, at the same moments as the first mech's
/// (`MechBoarding.swift`), so the shared parts (when it turns, when it rises, when the glass is hidden) line up.
///
/// Numbers are the parts' (times `Mech.size` in the world), in the torso's frame unless said.
extension Mech {
    /// The pilot's eyes in the seat (`SEAT_EYE`), just behind the window: its cockpit (`spec.cockpit`).
    static let seekerSeatEye = float3(0, 2.11, -0.62)
    /// The hatch's hinge pin (`HINGE_S`), along X at the front of the collar under the robot's head.
    static let seekerHinge = float3(0, 1.85, -0.645)
    /// How far it drops open: a little past level, so its step tips toward the cab.
    static let seekerHatchOpen: Float = 95 * .pi / 180
    /// Each ram's clevis on the head's inside wall (`RAM_BASE`; x mirrored for the left).
    static let seekerRamBase = float3(0.18, 2.0, -0.32)
    /// How far the latch bolts slide up out of the top rail into their keepers.
    static let seekerLatchThrow: Float = 0.04
    /// Where the talons take a pilot: their chest this far down the claw's axis past the wrist's ring, the talons turned
    /// to this (worked out from the talon's shape, as `claw_angles` does for a boulder: their tips just meet round a
    /// chest 0.09 across).
    static let seekerGripDepth: Float = 1.0
    static let seekerGripTurn: Float = 0.24
    /// Where the pilot's feet are set down: on the rubber tread inside the hatch's chin, in the hatch's own frame (from
    /// the hinge, as it is shut).
    static let seekerStep = float3(0, 0.1, 0.035)
    /// Its two red eyes, the goggles on the hatch (`eye_spot`), as it is shut; -1 the left, 1 the right.
    static func seekerEye(_ side: Float) -> float3 { float3(0.24 * side, 2.1, -0.6959) }
    /// The footwell's floor, down in the robot's chest under the seat.
    static let seekerWellFloor = float3(0, 1.53, -0.47)

    // Bowing over to reach the ground: the hull further over, the hips a little, and down by this much of its legs.
    static let seekerBowHull: Float = 0.3
    static let seekerBowHips: Float = 0.08
    static let seekerBowDrop: Float = 0.06

    // The hatch's own moments (the rest are the first mech's): the bolts drawn back, the face dropping open, coming up
    // again, the bolts home.
    static let seekerBoltsBack: (Float, Float) = (0.25, 0.29)
    static let seekerHatchOpening: (Float, Float) = (0.29, 0.48)
    static let seekerHatchClosing: (Float, Float) = (0.76, 0.9)
    static let seekerBoltsHome: (Float, Float) = (0.9, 0.94)
    /// Crouching as they come down onto the step (`boardRelease`), up out of it as they sit.
    static let seekerCrouch: (Float, Float) = (0.5, 0.6)
}

extension Game {
    private static func sEase(_ t: Float) -> Float { let c = saturate(t); return c * c * (3 - 2 * c) }
    private static func sPhase(_ u: Float, _ p: (Float, Float)) -> Float { saturate((u - p.0) / (p.1 - p.0)) }

    /// THE SEEKER's hatch, open (0 shut, `seekerHatchOpen` lying level), now.
    static func seekerHatchAngle(_ m: Mech) -> Float {
        guard boarding(m) else { return 0 }
        let u = m.embarkT
        return Mech.seekerHatchOpen * sEase(sPhase(u, Mech.seekerHatchOpening)) * (1 - sEase(sPhase(u, Mech.seekerHatchClosing)))
    }

    /// How far its latch bolts are out into their keepers (1 locked, 0 drawn back).
    static func seekerLatched(_ m: Mech) -> Float {
        guard boarding(m) else { return 1 }
        let u = m.embarkT
        return 1 - sEase(sPhase(u, Mech.seekerBoltsBack)) * (1 - sEase(sPhase(u, Mech.seekerBoltsHome)))
    }

    /// The hatch's frame at its hinge, open `angle` (its top going forward and down).
    static func seekerHatchFrame(_ p: Mech.Pose, angle: Float) -> float4x4 {
        p.torso * float4x4(translation: Mech.seekerHinge * Mech.size) * float4x4(rotationX: -angle)
    }

    /// Its three talons round the right wrist, turned `turn` (`Mech.seekerClawAngles`), on the forearm `fore`.
    static func seekerClaws(_ fore: float4x4, turn: Float) -> [float4x4] {
        let k = Mech.size
        return (0..<3).map { c in
            fore * float4x4(translation: float3(0, -Mech.seekerWrist * k, 0)) * float4x4(rotationY: Float(c) * 2 * .pi / 3)
                * float4x4(translation: float3(0, 0, Mech.seekerRing * k)) * float4x4(rotationX: turn)
        }
    }

    /// Bowed over by `t` (0 to 1) from how it kneels, and what hangs on its hull (its talons, a boulder, the vines down
    /// its front and back) carried with it.
    private static func seekerBowed(_ p: Mech.Pose, _ m: Mech, _ t: Float) -> Mech.Pose {
        guard t > 1e-4 else { return p }
        let up = float3(0, 1, 0)
        var f = p.torso.transformDir(float3(0, 0, -1))
        f.y = 0
        let fwd = length(f) > 1e-4 ? normalize(f) : float3(0, 0, -1)
        let axis = normalize(cross(up, fwd))
        return movedPose(p, m, shift: -up * (Mech.seekerBowDrop * m.spec.hipHeight * t),
                         hips: simd_quatf(angle: Mech.seekerBowHips * t, axis: axis),
                         hull: simd_quatf(angle: Mech.seekerBowHull * t, axis: axis), droop: (0, 0))
    }

    /// Its pose and everything of its boarding at the moment it is at, from its pose as it kneels (`p0`). `from`: where
    /// the pilot's eyes were as they began (nil: they start where its claw comes down).
    func seekerBoardingState(_ m: Mech, _ p0: Mech.Pose, from: float3?) -> (pose: Mech.Pose, boarding: MechBoarding) {
        var b = MechBoarding()
        let u = m.embarkT
        let k = Mech.size
        let up = float3(0, 1, 0)
        b.canopy = Game.seekerHatchAngle(m)
        let ease = Game.sEase
        func phase(_ p: (Float, Float)) -> Float { Game.sPhase(u, p) }
        let bow = ease(phase(Mech.boardBow)) * (1 - ease(phase(Mech.boardStraighten)))
        var p = Game.seekerBowed(p0, m, bow)
        let full = Game.seekerBowed(p0, m, 1)
        var ff = full.torso.transformDir(float3(0, 0, -1))
        ff.y = 0
        let fwd = length(ff) > 1e-4 ? normalize(ff) : float3(0, 0, -1)
        let upper = Mech.seekerUpperArm * k, reach = (Mech.seekerWrist + Mech.seekerGripDepth) * k
        func shoulder(_ q: Mech.Pose) -> float3 { q.torso.transformPoint(m.spec.shoulder) }
        func hold(_ fore: float4x4) -> float3 { fore.transformPoint(float3(0, -(Mech.seekerWrist + Mech.seekerGripDepth) * k, 0)) }
        func groundY(_ at: float3) -> Float { world.groundHeight(at: float3(at.x, at.y + 4, at.z), radius: 0.3) }
        // The crouch, and where the chest is over the feet: standing, then crouched on the step.
        let crouch = ease(phase(Mech.seekerCrouch)) * (1 - ease(phase((Mech.boardStepIn.0 + 0.06, Mech.boardStepIn.1))))
        let chestOverFeet = Mech.chestHeight - 0.45 * crouch

        // Where the claw comes down: in front of its right shoulder as it is bowed, as far out as the arm reaches with
        // the chest at its pilot's chest height.
        let sh = shoulder(full)
        let right = normalize(cross(fwd, up))
        var spot = float3(sh.x, 0, sh.z) + right * (0.25 * k)
        for _ in 0..<2 {
            spot.y = groundY(spot)
            let dv = sh.y - (spot.y + Mech.chestHeight)
            let out = (Swift.max((upper + reach) * (upper + reach) * 0.92 - dv * dv, 0)).squareRoot()
            spot = float3(sh.x, spot.y, sh.z) + right * (0.25 * k) + fwd * Swift.max(out, 0.8 * k)
        }
        spot.y = groundY(spot)
        let pickChest = spot + up * Mech.chestHeight
        // The step, on the hatch lying open, and the chest over it as the arm sets them down: a little above and out
        // first, then down onto it.
        let openHatch = Game.seekerHatchFrame(p, angle: Mech.seekerHatchOpen)
        let step = openHatch.transformPoint(Mech.seekerStep * k)
        let setChest = step + up * (Mech.chestHeight - 0.45)
        // The arm, at rest as posed, reaching down, lifting, setting down, back.
        let restChest = hold(p.fore[0])
        let reachT = ease(phase(Mech.boardReach))
        let lift = ease(phase(Mech.boardLift))
        let back = ease(phase(Mech.boardArmBack))
        var target = restChest + (pickChest - restChest) * reachT
        if u >= Mech.boardLift.0 {
            // Up from the ground first, then across to the cab as it nears it; a last drop onto the step.
            let over = setChest + up * (0.25 * k) + fwd * (0.15 * k)
            var t = pickChest + (over - pickChest) * float3(0, lift, 0)
            let across = lift * lift
            t.x += (over.x - pickChest.x) * across
            t.z += (over.z - pickChest.z) * across
            let down = ease(phase((Mech.boardLift.1 - 0.04, Mech.boardRelease.0 + 0.02)))
            target = t + (setChest - over) * down
        }
        if u >= Mech.boardArmBack.0 { target = setChest + (restChest - setChest) * back }
        let armOut = ease(saturate(phase(Mech.boardReach) * 1.6)) * (1 - ease(phase(Mech.boardArmBack)))
        if armOut > 1e-4 || reachT > 1e-4 {
            let torsoRight = normalize(p.torso.transformDir(float3(1, 0, 0)))
            let torsoBack = normalize(p.torso.transformDir(float3(0, 0, 1)))
            let pole = normalize(torsoBack * 0.8 + torsoRight * 0.6 - up * 0.2)
            let (arm, fore) = Mech.seekerArm(shoulder: shoulder(p), hand: target, upper: upper, fore: reach, pole: pole, right: torsoRight)
            p.armR = arm
            p.fore[0] = fore
            p.spear = fore * float4x4(translation: float3(0, -Mech.seekerHold * k, 0)) * float4x4(rotationY: 0.6) * float4x4(rotationX: 0.4)
        }
        // The talons: closed in the bud at rest, splayed open coming down, shut round the chest, open to let go, the bud
        // again going back.
        let a = Mech.seekerClawAngles
        let bud = m.clawTurn
        let opening = ease(phase((0.05, 0.15)))
        let gripping = ease(phase(Mech.boardGrip))
        let letting = ease(phase(Mech.boardRelease))
        let budding = ease(phase((Mech.boardArmBack.0 + 0.04, Mech.boardArmBack.1 - 0.04)))
        var turn = bud + (a.x - bud) * opening
        turn += (Mech.seekerGripTurn - turn) * gripping
        turn += (a.x - turn) * letting
        turn += (bud - turn) * budding
        p.claws = Game.seekerClaws(p.fore[0], turn: turn)

        // The pilot: walking to where the claw comes down, held in it, set crouching on the step, ducking in under the
        // brow and down into the seat. Facing the hull while it has them.
        let standEye = Body.standEye
        b.bodyYaw = atan2(fwd.x, fwd.z)
        b.crouch = crouch
        let eyeOverFeet = standEye + (Body.crouchEye - standEye) * crouch
        if u < Mech.boardGrip.0 {
            let start = from ?? (spot + up * standEye)
            let t = ease(phase(Mech.boardWalk))
            var eye = start + (spot + up * standEye - start) * t
            eye.y += 0.04 * sin(t * .pi * 6)
            b.eye = eye
            b.feet = eye - up * standEye
        } else if u < Mech.boardStepIn.0 {
            // Held by the chest (the talons have it), till they're down on the step.
            let feet = hold(p.fore[0]) - up * chestOverFeet
            b.feet = feet
            b.eye = feet + up * eyeOverFeet
        } else if u < Mech.boardStepIn.1 {
            // Ducking in from the step under the brow, then down into the seat, feet into the footwell.
            let t = Game.sPhase(u, Mech.boardStepIn)
            let onStep = step + up * Body.crouchEye
            let inside = p.torso.transformPoint(float3(0, 2.0, -0.62) * k)
            let seat = p.torso.transformPoint(m.spec.cockpit)
            if t < 0.5 {
                let s = ease(t / 0.5)
                b.eye = onStep + (inside - onStep) * s
            } else {
                b.eye = inside + (seat - inside) * ease((t - 0.5) / 0.5)
            }
            if t < 0.8 {
                let well = p.torso.transformPoint(Mech.seekerWellFloor * k)
                b.feet = step + (well - step) * ease(t / 0.8)
            }
        }
        return (p, b)
    }
}

extension Presenter {
    /// For looking at its cab's works close (`--seeker-cockpit-shots`): its eyes' glow left out.
    static var seekerEyesDark = false

    /// THE SEEKER's cab and the gear that works it: its face (the hatch) on its hinge with the instruments inside it,
    /// its window (not drawn for the one looking out through it), the controls that stay put, the two latch bolts in its
    /// top rail, and the two rams that swing it.
    func addSeekerCab(_ look: MechLook, _ m: Mech, _ p: Mech.Pose, _ put: (Model, float4x4) -> Void) -> float4x4? {
        guard look.parts["hatch"] != nil else { return nil }
        let k = Mech.size
        let hatch = Game.seekerHatchFrame(p, angle: Game.seekerHatchAngle(m))
        addPiece(look, m, "hatch", hatch, put)
        // Inside: the dash and the lamp panels on the hatch, going out with it; the consoles, stick, throttle and the
        // overhead panel, which stay put.
        addPiece(look, m, "hatch_dash", hatch, put)
        addPiece(look, m, "cab", p.torso, put)
        addPiece(look, m, "hatch_glass", hatch, put)   // (looked out through: `dressMech` takes it out again)
        if let pts = look.parts["hatch"]?.points {
            let latched = Game.seekerLatched(m)
            for name in ["boltR", "boltL"] {
                guard let at = pts[name] else { continue }
                addPiece(look, m, "latch_bolt", hatch * float4x4(translation: (at + float3(0, Mech.seekerLatchThrow * latched, 0)) * k), put)
            }
            if let body = look.parts["ram_body"], let rod = look.parts["ram_rod"] {
                let up = p.torso.transformDir(float3(0, 1, 0))
                for (base, lug) in [(Mech.seekerRamBase, pts["lugR"]), (Mech.seekerRamBase * float3(-1, 1, 1), pts["lugL"])] {
                    guard let lug else { continue }
                    let a = p.torso.transformPoint(base * k), b = hatch.transformPoint(lug * k)
                    put(body.model, body.matrix(Game.pointing(from: a, to: b, up: up)))
                    put(rod.model, rod.matrix(Game.pointing(from: b, to: a, up: up)))
                }
            }
        }
        return hatch
    }
}
