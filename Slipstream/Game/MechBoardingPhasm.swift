import Foundation
import simd

/// Climbing into PHASM (`Docs/COCKPIT-ENTRY.md`, under PHASM; `Tools/build_mech_phasm.py`, its cab). Its pilot kneels
/// inside its thorax, behind a glass brow; the thorax's front is a hatch hinged along its bottom edge, which two rams
/// push open forward and down like an airstair. It kneels and bows over, its gun held down out to the side; its upper
/// right arm reaches down, the claw opens, and the pilot, walked up and turned to face where it faces, is taken round
/// the chest. The hatch drops open as it straightens and lifts them up before the opening; it backs them down into the
/// cab, lets go and folds its arm away; the hatch comes up and latches, and it stands. All of it is `embarkT` (0 to 1
/// over its `embarkTime`), so every machine sees the same moment of it, as the first mech's (`MechBoarding.swift`).
/// Climbing out is the same played backward (`embarkT` back down, `Mech.leaving`): the claw takes them out of the cab
/// and sets them down in front of it, and they walk on out, their back to it and away from under its gun, as it lets go
/// and straightens; its gun comes up only once they are clear.
///
/// Its parts' numbers are the drawn parts' (`HINGE`, `HATCH_OPEN`, `CAB_EYE`, `RAM_BASE`, `HORN`, `TALONS`), in the
/// parts' units (times `Mech.size` in the world).
extension Mech {
    /// The hatch's hinge in the torso's frame, and how far it opens.
    static let phasmHatchHinge = float3(0, 0.42, -0.122)
    static let phasmHatchOpen: Float = 96 * .pi / 180
    /// Where its pilot's eyes are, kneeling in the cab, in the torso's frame (its `spec.cockpit`, in the world's units).
    static let phasmCabEye = float3(0, 0.665, -0.05)
    /// The middle of the claw's grip in its forearm's frame, and where each of its three talons turns (the two in front,
    /// then the thumb behind).
    static let phasmClawGrip = float3(0, -0.78, -0.03)
    static let phasmTalonRoots = [float3(0.022, -0.69, -0.012), float3(-0.022, -0.69, -0.012), float3(0, -0.68, 0.022)]
    /// The talons turned closed round a pilot's chest, and open wide to take them.
    static let phasmTalonGrip: Float = 0.38
    static let phasmTalonWide: Float = -0.32
    /// Where a held pilot's chest is set before the opening, over the open hatch (torso's frame), and where it is once
    /// they kneel inside.
    static let phasmHeldChest = float3(0, 0.9, -0.34)
    static let phasmCabChest = float3(0, 0.57, -0.02)
    /// Climbing out, set down where they were taken, they walk this far on out (metres) as it lets go: ahead, and over
    /// to its left, from under its gun (held out on its right); and the gun stays down until they are clear.
    static let phasmStepOff: Float = 2.2
    static let phasmStepOffLeft: Float = 0.8
    static let phasmLeaveGunUp: (Float, Float) = (0.0, 0.05)

    // Bowing over to reach the ground: the hull further over, the hips a little, and down by this much of its legs.
    static let phasmBowHull: Float = 0.42
    static let phasmBowHips: Float = 0.1
    static let phasmBowDrop: Float = 0.1

    // The moments of it, as fractions of `embarkT` (it stands from `boardRise`, and turns to the aim from `boardTurn`, as
    // the first mech does).
    static let phasmBoardBow: (Float, Float) = (0.0, 0.2)
    static let phasmBoardStraighten: (Float, Float) = (0.3, 0.5)
    static let phasmBoardReach: (Float, Float) = (0.02, 0.19)
    static let phasmBoardWalk: (Float, Float) = (0.03, 0.17)
    static let phasmBoardFace: (Float, Float) = (0.15, 0.22)
    static let phasmBoardGrip: (Float, Float) = (0.2, 0.27)
    static let phasmBoardLift: (Float, Float) = (0.28, 0.52)
    static let phasmBoardIn: (Float, Float) = (0.52, 0.64)
    static let phasmBoardRelease: (Float, Float) = (0.6, 0.64)
    static let phasmBoardArmBack: (Float, Float) = (0.64, 0.82)
    static let phasmHatchOpening: (Float, Float) = (0.22, 0.42)
    static let phasmHatchClosing: (Float, Float) = (0.7, 0.86)
    /// The gun held down out of the way, from and back.
    static let phasmBoardGunDown: (Float, Float) = (0.0, 0.12)
    static let phasmBoardGunUp: (Float, Float) = (0.8, 0.96)

    /// From when its pilot looks out through the glass, not at it (`Presenter.glassHidden`): once they are in the cab.
    var boardInside: Float { isPhasm ? Mech.phasmBoardIn.0 + 0.06 : Mech.boardStepIn.0 + 0.04 }

    /// Where its pilot's view is from: the cockpit; PHASM's, low on its limbs with its chest to the ground, its head's
    /// eyes (the cab shows what they see).
    func pilotEye(_ p: Pose) -> float3 {
        let seat = cockpit(p)
        guard isPhasm, let ph = p.phasm else { return seat }
        let l = phasm.low, k = l * l * (3 - 2 * l)
        return k < 1e-4 ? seat : seat + (ph.head.transformPoint(Mech.phasmEye) - seat) * k
    }
}

extension Game {
    private static func easeP(_ t: Float) -> Float { let c = saturate(t); return c * c * (3 - 2 * c) }
    private static func phaseP(_ u: Float, _ p: (Float, Float)) -> Float { saturate((u - p.0) / (p.1 - p.0)) }

    /// PHASM's hatch's angle: open while its pilot comes up and in, shut again once they kneel; shut with nobody coming.
    static func phasmHatchAngle(_ m: Mech) -> Float {
        guard boarding(m) else { return 0 }
        let u = m.embarkT
        return Mech.phasmHatchOpen * easeP(phaseP(u, Mech.phasmHatchOpening)) * (1 - easeP(phaseP(u, Mech.phasmHatchClosing)))
    }

    /// The hatch at its hinge, open `angle` (forward and down).
    static func phasmHatchFrame(_ p: Mech.Pose, angle: Float) -> float4x4 {
        p.torso * float4x4(translation: Mech.phasmHatchHinge * Mech.size) * float4x4(rotationX: -angle)
    }

    /// The claw's three talons at their roots on the upper right forearm, `close` turned in (0 as drawn on its forearm,
    /// more round a chest, less open wide): the two in front curl back, the thumb forward.
    static func phasmTalons(_ fore: float4x4, close: Float) -> [float4x4] {
        let k = Mech.size
        return Mech.phasmTalonRoots.enumerated().map { i, r in
            fore * float4x4(translation: r * k) * float4x4(rotationX: i < 2 ? -close : close)
        }
    }

    private static func flatAhead(_ p: Mech.Pose) -> float3 {
        var f = p.torso.transformDir(float3(0, 0, -1))
        f.y = 0
        return length(f) > 1e-4 ? normalize(f) : float3(0, 0, -1)
    }

    /// Bowed over by `t` from how it kneels.
    private static func phasmBowed(_ p: Mech.Pose, _ m: Mech, _ t: Float) -> Mech.Pose {
        guard t > 1e-4 else { return p }
        let up = float3(0, 1, 0), fwd = flatAhead(p)
        let axis = normalize(cross(up, fwd))
        return movedPose(p, m, shift: -up * (Mech.phasmBowDrop * m.spec.hipHeight * t),
                         hips: simd_quatf(angle: Mech.phasmBowHips * t, axis: axis), hull: simd_quatf(angle: Mech.phasmBowHull * t, axis: axis),
                         droop: (0, 0))
    }

    /// Arm `i` posed to put its wrist at `w`, the elbow toward `pole`.
    private static func phasmSetArm(_ ph: inout PhasmPose, _ p: Mech.Pose, _ i: Int, wrist w: float3, pole: float3) {
        let s = p.torso.transformPoint(Mech.phasmShoulders[i] * Mech.size)
        let r = Mech.phasmArm(shoulder: s, wrist: w, pole: pole, right: normalize(p.torso.transformDir(float3(1, 0, 0))))
        ph.shoulder[i] = s
        ph.elbow[i] = r.elbow
        ph.wrist[i] = r.wrist
        ph.upper[i] = r.upper
        ph.fore[i] = r.fore
        ph.pole[i] = pole
    }

    /// The upper right arm reaching to put its claw's grip on `chest`, the elbow toward `pole` (a few passes: the grip is
    /// past the wrist, along the forearm as it falls).
    private static func phasmClaw(_ ph: inout PhasmPose, _ p: Mech.Pose, to chest: float3, pole: float3) {
        let k = Mech.size
        var w = chest - normalize(chest - p.torso.transformPoint(Mech.phasmShoulders[1] * k)) * (0.16 * k)
        for _ in 0..<4 {
            phasmSetArm(&ph, p, 1, wrist: w, pole: pole)
            w += chest - ph.fore[1].transformPoint(Mech.phasmClawGrip * k)
        }
        phasmSetArm(&ph, p, 1, wrist: w, pole: pole)
    }

    /// PHASM's pose and everything of its boarding at the moment it is at, from its pose as it kneels (`p0`). `from`:
    /// where the pilot's eyes were as they began (nil, not known here: they start where the claw comes down).
    func phasmBoardingState(_ m: Mech, _ p0: Mech.Pose, from: float3? = nil) -> (pose: Mech.Pose, boarding: MechBoarding) {
        var b = MechBoarding()
        guard Game.boarding(m), p0.phasm != nil else { return (p0, b) }
        let u = m.embarkT
        let k = Mech.size
        let up = float3(0, 1, 0)
        let ease = Game.easeP, phase = Game.phaseP
        b.canopy = Game.phasmHatchAngle(m)
        let bow = ease(phase(u, Mech.phasmBoardBow)) * (1 - ease(phase(u, Mech.phasmBoardStraighten)))
        var p = Game.phasmBowed(p0, m, bow)
        guard var ph = p.phasm else { return (p, b) }
        let right = normalize(p.torso.transformDir(float3(1, 0, 0)))
        let fwd = Game.flatAhead(p)
        let side = normalize(cross(fwd, up))
        func groundY(_ at: float3) -> Float { world.groundHeight(at: float3(at.x, at.y + 4, at.z), radius: 0.3) }

        // The gun held down out to its right, muzzle low and back, and the other lower hand hanging: out of the way of
        // the claw and the pilot in front of it.
        // (Climbing out, the gun stays down until its pilot has walked clear: they stop under it.)
        let down = ease(phase(u, m.leaving ? Mech.phasmLeaveGunUp : Mech.phasmBoardGunDown)) * (1 - ease(phase(u, Mech.phasmBoardGunUp)))
        if down > 1e-4 {
            let sR = p.torso.transformPoint(Mech.phasmShoulders[3] * k), sL = p.torso.transformPoint(Mech.phasmShoulders[2] * k)
            let lowWrist = sR + (side * 0.3 - up * 0.5 + fwd * 0.05) * k
            let w = ph.wrist[3] + (lowWrist - ph.wrist[3]) * down
            Game.phasmSetArm(&ph, p, 3, wrist: w, pole: normalize(side * 0.6 - up * 0.2 - fwd * 0.8))
            let held = normalize(-up * 0.6 + side * 0.6 - fwd * 0.5)
            let aim = normalize(ph.gun.transformDir(float3(0, 0, -1)))
            let d = normalize(aim + (held - aim) * down)
            ph.gun = m.phasmGun(wrist: ph.wrist[3], aim: d, up: up, flip: 0)
            let hang = sL + (-side * 0.2 - up * 0.85 + fwd * 0.2) * k
            Game.phasmSetArm(&ph, p, 2, wrist: ph.wrist[2] + (hang - ph.wrist[2]) * down, pole: normalize(-side * 0.5 - up * 0.3 - fwd * 0.6))
        }

        // Where the pilot stands to be taken: in front of its right shoulder as it is bowed over, as far out as the claw
        // reaches down to their chest comfortably.
        let full = Game.phasmBowed(p0, m, 1)
        let sFull = full.torso.transformPoint(Mech.phasmShoulders[1] * k)
        let reach = (Mech.phasmUpperArm + Mech.phasmForearm) * 0.86
        let past: Float = 0.16 * k
        var spot = float3(sFull.x, 0, sFull.z) + fwd * 1.6
        for _ in 0..<3 {
            spot.y = groundY(spot)
            let v = Swift.max(sFull.y - (spot.y + Mech.chestHeight + past * 0.6), 0)
            let h = (Swift.max(reach * reach - v * v, 0)).squareRoot()
            spot = float3(sFull.x, spot.y, sFull.z) + fwd * Swift.max(h - past * 0.7, m.spec.radius * 0.9)
        }
        spot.y = groundY(spot)
        let standEye = Body.standEye
        let chestToEye = standEye - Mech.chestHeight
        let lowChest = spot + up * Mech.chestHeight
        let heldChest = p.torso.transformPoint(Mech.phasmHeldChest * k)
        let cabChest = p.torso.transformPoint(Mech.phasmCabChest * k)
        let cabEye = p.torso.transformPoint(Mech.phasmCabEye * k)

        // The pilot's chest: on the ground; lifted, up and then across to before the opening; backed down into the cab.
        let lift = ease(phase(u, Mech.phasmBoardLift))
        var chest = lowChest + (heldChest - lowChest) * float3(0, lift, 0)
        let across = lift * lift
        chest.x += (heldChest.x - lowChest.x) * across
        chest.z += (heldChest.z - lowChest.z) * across
        let inT = ease(phase(u, Mech.phasmBoardIn))
        // (Down a little first, so their head clears the top of the opening, then back.)
        let ducked = heldChest - up * (0.12 * k)
        if inT > 0 {
            let a = ease(saturate(inT / 0.4)), c = ease(saturate((inT - 0.25) / 0.75))
            chest = heldChest + (ducked - heldChest) * a
            chest += (cabChest - ducked) * c
        }

        // The claw: down to them, round their chest, up and in with them; letting go, and folding back. Elbow out and
        // up over them reaching down, out in front of it putting them in.
        let reachW = ease(phase(u, Mech.phasmBoardReach)) * (1 - ease(phase(u, Mech.phasmBoardArmBack)))
        if reachW > 1e-4 {
            let held = u < Mech.phasmBoardRelease.0 ? chest : p.torso.transformPoint(Mech.phasmCabChest * k)
            // Before it has them: reaching over their chest from above.
            let target = u < Mech.phasmBoardGrip.0 ? lowChest + up * (0.35 * (1 - ease(phase(u, (0.12, 0.2))))) : held
            let poleLow = normalize(right * 0.8 + up * 0.7 + fwd * 0.1), poleIn = normalize(right * 0.5 + up * 0.6 - p.torso.transformDir(float3(0, 0, 1)) * 0.9)
            let pole = normalize(poleLow + (poleIn - poleLow) * ease(phase(u, (Mech.phasmBoardLift.0 + 0.1, Mech.phasmBoardIn.0))))
            var reached = ph
            Game.phasmClaw(&reached, p, to: target, pole: pole)
            ph.upper[1] = Game.blendFrames(ph.upper[1], reached.upper[1], reachW)
            ph.fore[1] = Game.blendFrames(ph.fore[1], reached.fore[1], reachW)
            ph.elbow[1] = simd_mix(ph.elbow[1], reached.elbow[1], float3(repeating: reachW))
            ph.wrist[1] = simd_mix(ph.wrist[1], reached.wrist[1], float3(repeating: reachW))
            // (The forearm's frame from its elbow: put it there, as the upper arm now ends.)
            ph.fore[1].columns.3 = float4(ph.upper[1].transformPoint(float3(0, -Mech.phasmUpperArm, 0)), 1)
            ph.pole[1] = pole
        }
        let wide = ease(phase(u, (0.08, 0.18))) * (1 - ease(phase(u, Mech.phasmBoardGrip)))
            + ease(phase(u, Mech.phasmBoardRelease)) * (1 - ease(phase(u, (0.66, 0.76))))
        let grip = ease(phase(u, Mech.phasmBoardGrip)) * (1 - ease(phase(u, Mech.phasmBoardRelease)))
        b.fingers = Game.phasmTalons(ph.fore[1], close: Mech.phasmTalonWide * wide + Mech.phasmTalonGrip * grip)
        p.phasm = ph
        p.armL = ph.upper[2]
        p.armR = ph.upper[3]

        // The pilot: walking up facing it, turning their back to it, held, set down inside. Their eyes over their chest.
        // Climbing out, they keep their back to it, set down, and walk on out the way they face.
        let toward = atan2(fwd.x, fwd.z), away = atan2(-fwd.x, -fwd.z)
        let outward = normalize(fwd - side * Mech.phasmStepOffLeft)
        b.bodyYaw = m.leaving ? atan2(-outward.x, -outward.z) : toward + wrapAngle(away - toward) * ease(phase(u, Mech.phasmBoardFace))
        if u < Mech.phasmBoardGrip.0 {
            var start = from ?? (spot + up * standEye)
            if m.leaving {
                // (Not into a wall or off a ledge: then they stay where it set them down.)
                var off = spot + outward * Mech.phasmStepOff
                off.y = groundY(off)
                let blocked = world.overlaps(AABB(min: float3(off.x - 0.3, off.y + 0.1, off.z - 0.3), max: float3(off.x + 0.3, off.y + 1.75, off.z + 0.3)))
                start = (abs(off.y - spot.y) > 0.6 || blocked ? spot : off) + up * standEye
            }
            let t = ease(phase(u, Mech.phasmBoardWalk))
            var eye = start + (spot + up * standEye - start) * t
            eye.y += 0.04 * sin(t * .pi * 6)
            b.eye = eye
            b.feet = eye - up * standEye
        } else if u < Mech.phasmBoardIn.1 {
            var eye = chest + up * chestToEye
            // Into the cab, their eyes come to where they kneel.
            let settle = ease(saturate((inT - 0.5) / 0.5))
            eye += (cabEye - eye) * settle
            b.eye = eye
            // Not drawn once they are down in it (a body standing would come through its floor).
            if inT < 0.7 { b.feet = eye - up * standEye }
        }
        return (p, b)
    }
}

extension Presenter {
    /// PHASM's cab (`MechBoardingPhasm.swift`): the hatch on its hinge and its glass (not drawn for the one looking out
    /// through it), and the two rams that swing it.
    func addPhasmCab(_ look: MechLook, _ m: Mech, _ p: Mech.Pose, _ put: (Model, float4x4) -> Void) {
        guard look.parts["hatch"] != nil else { return }
        let k = Mech.size
        let hatch = Game.phasmHatchFrame(p, angle: Game.phasmHatchAngle(m))
        addPiece(look, m, "hatch", hatch, put)
        // The inside: the consoles, grips, saddle and overhead stay put; the desk under the sill rides on the hatch.
        addPiece(look, m, "cab", p.torso, put)
        addPiece(look, m, "hatch_dash", hatch, put)
        if glassHidden != m.id { addPiece(look, m, "hatch_glass", hatch, put) }
        if let horns = look.parts["hatch"]?.points, let at = look.parts["torso"]?.points, let body = look.parts["hatch_ram_body"],
           let rod = look.parts["hatch_ram_rod"] {
            let up = p.torso.transformDir(float3(0, 1, 0))
            for (base, horn) in [(at["ramR"], horns["hornR"]), (at["ramL"], horns["hornL"])] {
                guard let base, let horn else { continue }
                let a = p.torso.transformPoint(base * k), b = hatch.transformPoint(horn * k)
                put(body.model, body.matrix(Game.pointing(from: a, to: b, up: up)))
                put(rod.model, rod.matrix(Game.pointing(from: b, to: a, up: up)))
            }
        }
    }

    /// The upper right forearm with its claw, its talons turned as its boarding has them (as drawn on the forearm, else).
    /// Whether it was drawn so (the parts made).
    func addPhasmClaw(_ look: MechLook, _ m: Mech, _ fore: float4x4, _ put: (Model, float4x4) -> Void) -> Bool {
        guard let bare = look.parts["forearm_bare"], look.parts["talon_thumb"] != nil else { return false }
        // (What its upgrades hang on a forearm, then the forearm without its talons.)
        addPiece(look, m, "forearm~bare", fore, side: 1, put)
        put(bare.model, bare.matrix(fore))
        let talons = Game.boarding(m) ? game.boardingState(m, game.pose(of: m, boarding: false)).boarding.fingers : Game.phasmTalons(fore, close: 0)
        for (frame, name) in zip(talons, ["talon", "talon_left", "talon_thumb"]) {
            if let part = look.parts[name] { put(part.model, part.matrix(frame)) }
        }
        return true
    }
}
