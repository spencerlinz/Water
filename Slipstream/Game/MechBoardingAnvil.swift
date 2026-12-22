import Foundation
import simd

/// Climbing into the ANVIL (`Docs/COCKPIT-ENTRY.md`, "ANVIL"; `Tools/build_mech_anvil.py`: `canopy`, `grab`). Its fists
/// hold plasma cannons, so a small grab hand rides folded flat on the right fist's lower outer face. To take its pilot
/// it kneels and bows; the right arm reaches down in front of its right shoulder (its shoulder's ball turning in, and
/// its elbow), the grab swings down off the fist on its link and hangs plumb, opens, and closes round the pilot's chest
/// from behind; it straightens as it lifts them up and across to the front of its dome, whose canopy swings up and
/// back over the top on the rotary actuators in its hinge; it holds them over the sill and lets go; they step in and
/// sit; the grab folds back onto the fist, the canopy comes down and latches, and it stands. The moments are the first
/// mech's (`Mech.boardBow`… in `MechBoarding.swift`), over the same `embarkT`, so every machine sees the same moment.
///
/// Its parts' numbers are the drawn parts' (`HINGE`, `GRAB_PIN`, `LINK`, `HAND_CHEST`, the fingers' hinges), in the parts'
/// units (times `Mech.size` in the world).
extension Mech {
    /// The canopy's hinge in the hull's frame, and how far it opens.
    static let anvilHinge = float3(0, 1.885, -0.04)
    static let anvilCanopyOpen: Float = 150 * .pi / 180
    /// The grab's swivel pin on the right fist (the fist's frame), and the fist's lower outer face it folds onto: its
    /// outward normal.
    static let anvilGrabPin = float3(0.369, -0.1437, -1.05)
    static let anvilGrabFace = float3(0.8660254, -0.5, 0)
    /// The link from the swivel down to the hand's wrist pin.
    static let anvilLink: Float = 0.15
    /// In the hand's frame (the wrist pin at the origin, the palm hanging down, its pad to -Z): a held pilot's chest, and
    /// its fingers' and thumb's hinges.
    static let anvilHandChest = float3(0, -0.125, -0.055)
    static let anvilFingerHinges = [float3(0.095, -0.085, -0.006), float3(0.095, -0.165, -0.006)]
    static let anvilThumbHinge = float3(-0.095, -0.125, -0.006)
    static let anvilFingerOpen: Float = 1.2
    /// Where the pilot's feet are held, over the front of the sill ring, right of the middle; where they step to inside.
    static let anvilHeld = float3(0.2, 1.15, -0.84)
    static let anvilStepIn = float3(0.1, 1.11, -0.58)
    // Bowing over to reach the ground: the hull further over, the hips a little, and down by this much of its legs.
    static let anvilBowHull: Float = 0.38
    static let anvilBowHips: Float = 0.1
    static let anvilBowDrop: Float = 0.12
    /// The canopy's swing up (with the lift) and down (as they sit).
    static let anvilCanopyOpening: (Float, Float) = (0.24, 0.5)
    static let anvilCanopyClosing: (Float, Float) = (0.76, 0.93)
    /// Once it lets go: the arm backing its fist up and away from the cab, then home.
    static let anvilBackOff: (Float, Float) = (0.61, 0.7)
    static let anvilArmHome: (Float, Float) = (0.7, 0.88)
}

extension Game {
    private static func smooth(_ t: Float) -> Float { let c = saturate(t); return c * c * (3 - 2 * c) }
    private static func span(_ u: Float, _ p: (Float, Float)) -> Float { saturate((u - p.0) / (p.1 - p.0)) }

    /// The ANVIL's canopy's angle open: up as the pilot is lifted, down once they sit; shut with nobody coming.
    static func anvilCanopyAngle(_ m: Mech) -> Float {
        guard boarding(m) else { return 0 }
        let u = m.embarkT
        return Mech.anvilCanopyOpen * smooth(span(u, Mech.anvilCanopyOpening)) * (1 - smooth(span(u, Mech.anvilCanopyClosing)))
    }

    /// The canopy at its hinge, open `angle` (up and back over the top).
    static func anvilCanopyFrame(_ p: Mech.Pose, angle: Float) -> float4x4 {
        p.torso * float4x4(translation: Mech.anvilHinge * Mech.size) * float4x4(rotationX: angle)
    }

    /// The grab folded flat on the right fist's lower outer face (`fist`: the fist's frame as drawn): its link back
    /// along the face from the swivel, the hand beyond it, its back to the face and its fingers closed, curling out.
    static func anvilStowedGrab(_ fist: float4x4) -> (link: float3, hand: float4x4) {
        let k = Mech.size
        let back = fist.transformDir(float3(0, 0, 1))
        let pin = fist.transformPoint(Mech.anvilGrabPin * k)
        let z = -fist.transformDir(Mech.anvilGrabFace)
        let y = -back
        let hand = float4x4(columns: (float4(cross(y, z), 0), float4(y, 0), float4(z, 0), float4(pin + back * (Mech.anvilLink * k), 1)))
        return (back, hand)
    }

    /// The grab's two fingers and thumb at their hinges on its hand, `open` (0 closed round a chest, 1 wide).
    static func anvilFingers(_ hand: float4x4, open: Float) -> [float4x4] {
        let k = Mech.size, turn = float4x4(rotationY: -Mech.anvilFingerOpen * open)
        return Mech.anvilFingerHinges.map { hand * float4x4(translation: $0 * k) * turn }
            + [hand * float4x4(translation: Mech.anvilThumbHinge * k) * float4x4(rotationZ: .pi) * turn]
    }

    /// The right arm turned at its shoulder's ball and bent at its elbow to put the grab's swivel pin at `target` (in the
    /// world), or as near as it reaches: the upper arm (as `Pose.armR`) and the fist (`Pose.fore[0]`), not turned out.
    /// Then the whole arm swung round the line from its shoulder to the pin (which leaves the pin where it is) to turn
    /// the fist's face the grab folds onto as near as it goes to `facing`: so the fist rides over the one it holds.
    static func anvilArmReaching(_ p: Mech.Pose, _ m: Mech, to target: float3, facing: float3? = nil) -> (arm: float4x4, fore: float4x4) {
        let k = Mech.size
        let a = length(Mech.anvilElbow)
        let pin = Mech.anvilGrabPin * k
        let reach = a + length(pin)
        let local = p.torso.inverse.transformPoint(target) - m.spec.shoulder
        let d = simd_clamp(length(local), abs(a - length(pin)) + 0.05 * k, reach * 0.995)
        // The elbow: bent as far as puts the pin `d` from the shoulder.
        let rho = (pin.y * pin.y + pin.z * pin.z).squareRoot(), phi = atan2(pin.z, pin.y)
        let yE = (dot(pin, pin) + a * a - d * d) / (2 * a)
        let elbow = -acos(simd_clamp(yE / rho, -1, 1)) - phi
        let h = float3(pin.x, -a + pin.y * cos(elbow) - pin.z * sin(elbow), pin.y * sin(elbow) + pin.z * cos(elbow))
        // The shoulder: turned and lifted to point it there.
        let dir = length(local) > 1e-4 ? normalize(local) : float3(0, -1, 0)
        let t = dir * length(h)
        let r = (h.y * h.y + h.z * h.z).squareRoot(), psi = atan2(h.z, h.y)
        let c = acos(simd_clamp(t.y / r, -1, 1))
        var best: (score: Float, turn: float4x4)?
        for b in [c - psi, -c - psi] {
            let w = h.y * sin(b) + h.z * cos(b)
            let turn = float4x4(rotationY: atan2(t.x, t.z) - atan2(h.x, w)) * float4x4(rotationX: b)
            // As near as it gets, and the elbow below the shoulder rather than over it.
            let score = -length(turn.transformPoint(h) - t) - 0.05 * turn.transformDir(float3(0, -1, 0)).y
            if best == nil || score > best!.score { best = (score, turn) }
        }
        let arm = p.torso * float4x4(translation: m.spec.shoulder) * best!.turn
        let fore = arm * float4x4(translation: Mech.anvilElbow) * float4x4(rotationX: elbow)
        guard let want = facing else { return (arm, fore) }
        let s = arm.translation, axis = normalize(fore.transformPoint(pin) - s)
        let n = fore.transformDir(Mech.anvilGrabFace)
        let a0 = n - axis * dot(n, axis), b0 = want - axis * dot(want, axis)
        guard length(a0) > 1e-3, length(b0) > 1e-3 else { return (arm, fore) }
        let swing = atan2(dot(axis, cross(a0, b0)), dot(a0, b0))
        let about = float4x4(translation: s) * float4x4(simd_quatf(angle: swing, axis: axis)) * float4x4(translation: -s)
        return (about * arm, about * fore)
    }

    /// Its pose and everything of its boarding at the moment it is at, from its pose as it kneels (`p0`).
    func anvilBoardingState(_ m: Mech, _ p0: Mech.Pose, from: float3?) -> (pose: Mech.Pose, boarding: MechBoarding) {
        var b = MechBoarding()
        let u = m.embarkT
        let k = Mech.size
        let up = float3(0, 1, 0)
        b.canopy = Game.anvilCanopyAngle(m)
        func bowed(_ t: Float) -> Mech.Pose {
            guard t > 1e-4 else { return p0 }
            var f = p0.torso.transformDir(float3(0, 0, -1))
            f.y = 0
            let axis = normalize(cross(up, length(f) > 1e-4 ? normalize(f) : float3(0, 0, -1)))
            return Game.movedPose(p0, m, shift: -up * (Mech.anvilBowDrop * m.spec.hipHeight * t),
                                  hips: simd_quatf(angle: Mech.anvilBowHips * t, axis: axis), hull: simd_quatf(angle: Mech.anvilBowHull * t, axis: axis),
                                  droop: (0, 0))
        }
        func flat(_ p: Mech.Pose) -> float3 {
            var f = p.torso.transformDir(float3(0, 0, -1))
            f.y = 0
            return length(f) > 1e-4 ? normalize(f) : float3(0, 0, -1)
        }
        let bow = Game.smooth(Game.span(u, Mech.boardBow)) * (1 - Game.smooth(Game.span(u, Mech.boardStraighten)))
        var p = bowed(bow)
        // Where the grab comes down: straight ahead of its right shoulder as it is bowed, as far out as the arm reaches
        // with its swivel over a standing pilot's back.
        let full = bowed(1)
        let fwd = flat(full)
        let shoulder = full.torso.transformPoint(m.spec.shoulder)
        let reach = (length(Mech.anvilElbow) + length(Mech.anvilGrabPin * k)) * 0.94
        // From the feet up to the swivel's pin, the hand hanging plumb below it; and from the chest to the pin, forward.
        let chestToPin = -Mech.anvilHandChest.y * k + Mech.anvilLink * k
        let pinOverFeet = Mech.chestHeight + chestToPin
        func groundY(_ at: float3) -> Float { world.groundHeight(at: float3(at.x, at.y + 4, at.z), radius: 0.3) }
        var spot = float3(shoulder.x, 0, shoulder.z) + fwd * (0.6 * reach)
        for _ in 0..<3 {
            spot.y = groundY(spot)
            let dv = shoulder.y - (spot.y + pinOverFeet)
            let out = Swift.max((Swift.max(reach * reach - dv * dv, 0)).squareRoot(), 0.9 * k)
            spot = float3(shoulder.x, spot.y, shoulder.z) + fwd * out - fwd * (-Mech.anvilHandChest.z * k)
        }
        spot.y = groundY(spot)
        let pinAt: (float3) -> float3 = { feet in feet + up * pinOverFeet + fwd * (-Mech.anvilHandChest.z * k) }
        let lowPin = pinAt(spot)
        let highPin = pinAt(p.torso.transformPoint(Mech.anvilHeld * k))
        // The pin's way: up from the ground, and across to the cab as it nears it.
        let lift = Game.smooth(Game.span(u, Mech.boardLift))
        // Coming down onto them from above, not swung up through them from where the arm hangs.
        var target = lowPin + (highPin - lowPin) * float3(0, lift, 0) + up * (1.5 * (1 - Game.smooth(Game.span(u, (0.12, 0.2)))))
        let across = lift * lift
        target.x += (highPin.x - lowPin.x) * across
        target.z += (highPin.z - lowPin.z) * across
        // Backing off once it has let go: up and out, clear of them as they step in.
        target += (up * 2.0 + fwd * 2.2) * Game.smooth(Game.span(u, Mech.anvilBackOff))
        // Its fist over the one it holds: the face the grab hangs from turned down, and a little in toward the hull, so
        // the fist's block is above them and out past them, and they step back into the cab away from it.
        let facing = normalize(-up - 0.4 * fwd)
        // The arm: out to put the swivel where it's wanted, and back to how it is held. The fist about the elbow is
        // mixed in the upper arm's frame, so the two stay jointed.
        let w = Game.smooth(Game.span(u, Mech.boardReach)) * (1 - Game.smooth(Game.span(u, Mech.anvilArmHome)))
        if w > 1e-4 {
            let ik = Game.anvilArmReaching(p, m, to: target, facing: facing)
            let arm = Game.blendFrames(p.armR, ik.arm, w)
            let elbow = Game.blendFrames(p.armR.rigidInverse * p.fore[0], ik.arm.rigidInverse * ik.fore, w)
            p.armR = arm
            p.fore[0] = arm * elbow
        }
        // The grab: folded on the fist, swung down to hang plumb from its swivel with its palm away from the hull,
        // and folded again; its fingers open as it comes down, closed round the pilot's chest, open to let go, closed
        // to fold.
        let pin = p.fore[0].transformPoint(Mech.anvilGrabPin * k)
        let stowed = Game.anvilStowedGrab(p.fore[0])
        let hanging = float4x4(columns: (float4(cross(up, fwd), 0), float4(up, 0), float4(fwd, 0), float4(pin - up * (Mech.anvilLink * k), 1)))
        let out = Game.smooth(saturate(Game.span(u, Mech.boardReach) * 1.4)) * (1 - Game.smooth(Game.span(u, (Mech.anvilBackOff.1, Mech.anvilArmHome.0 + 0.08))))
        let q = simd_slerp(simd_quatf(stowed.hand), simd_quatf(hanging), out)
        let linkDir = simd_slerp(simd_quatf(from: float3(0, 0, 1), to: stowed.link), simd_quatf(from: float3(0, 0, 1), to: -up), out).act(float3(0, 0, 1))
        var hand = float4x4(q)
        hand.columns.3 = float4(pin + normalize(linkDir) * (Mech.anvilLink * k), 1)
        let open = Game.smooth(Game.span(u, (0.06, 0.16))) * (1 - Game.smooth(Game.span(u, Mech.boardGrip)))
            + Game.smooth(Game.span(u, Mech.boardRelease)) * (1 - Game.smooth(Game.span(u, (0.66, 0.74))))
        b.hand = hand
        b.pulley = pin
        b.fingers = Game.anvilFingers(hand, open: open)
        // The pilot: walking to where the grab comes down, held in it, set over the sill, in and down into the seat.
        // Facing the hull while it has them.
        let standEye = Body.standEye
        b.bodyYaw = atan2(fwd.x, fwd.z)
        let chest = hand.transformPoint(Mech.anvilHandChest * k)
        if u < Mech.boardGrip.0 {
            let start = from ?? (spot + up * standEye)
            let t = Game.smooth(Game.span(u, Mech.boardWalk))
            var eye = start + (spot + up * standEye - start) * t
            eye.y += 0.04 * sin(t * .pi * 6)
            b.eye = eye
            b.feet = eye - up * standEye
        } else if u < Mech.boardStepIn.0 {
            let feet = chest - up * Mech.chestHeight
            b.feet = feet
            b.eye = feet + up * standEye
        } else if u < Mech.boardStepIn.1 {
            // Off the sill and in, ducking under the fist as they step down into the cab, then down into the seat; from
            // where the grab let them go (as near as the arm reached).
            let t = Game.span(u, Mech.boardStepIn)
            let reached = Game.anvilArmReaching(p, m, to: highPin, facing: facing).fore.transformPoint(Mech.anvilGrabPin * k)
            let letGo = reached - up * pinOverFeet - fwd * (-Mech.anvilHandChest.z * k) + up * standEye
            let inside = p.torso.transformPoint(Mech.anvilStepIn * k) + up * standEye
            let seat = p.torso.transformPoint(m.spec.cockpit)
            if t < 0.5 {
                let s = Game.smooth(t / 0.5)
                b.eye = letGo + (inside - letGo) * s - up * (0.25 * sin(s * .pi))
            } else {
                b.eye = inside + (seat - inside) * Game.smooth((t - 0.5) / 0.5)
            }
            if t < 0.8 { b.feet = b.eye.map { $0 - up * standEye } }
        }
        return (p, b)
    }
}

extension Presenter {
    /// The ANVIL's cab and boarding gear (`MechBoardingAnvil.swift`): the canopy on its hinge, with the armour its marks
    /// hang on it, and its glass (not drawn for the one looking out through it); the grab on the right fist, folded or
    /// reaching, with its link and fingers.
    func addAnvilCab(_ look: MechLook, _ m: Mech, _ p: Mech.Pose, _ put: (Model, float4x4) -> Void) {
        guard look.parts["canopy"] != nil else { return }
        let k = Mech.size
        let boarding = Game.boarding(m) ? game.boardingState(m, game.pose(of: m, boarding: false)).boarding : nil
        let canopy = Game.anvilCanopyFrame(p, angle: Game.anvilCanopyAngle(m))
        addPiece(look, m, "canopy", canopy, put)
        // The inside: what stays put, and the instrument desk, which hangs from the canopy and swings up with it.
        addPiece(look, m, "cockpit", p.torso, put)
        addPiece(look, m, "dash", canopy, put)
        // (Looked out through, `dressMech` takes it out again.)
        if let glass = look.parts["canopy_glass"] { put(glass.model, glass.matrix(canopy)) }
        guard let mount = look.parts["grab_mount"], let link = look.parts["grab_link"], let palm = look.parts["grab"],
              let finger = look.parts["grab_finger"] else { return }
        // On the right fist as drawn (kicked back as it fires).
        let fist = p.fore[0] * float4x4(translation: float3(0, 0, 0.14 * m.fistKick[0] * m.fistKick[0] * k))
        put(mount.model, mount.matrix(fist))
        let pin = fist.transformPoint(Mech.anvilGrabPin * k)
        let hand = boarding?.hand ?? Game.anvilStowedGrab(fist).hand
        // The link from the swivel's pin to the wrist's, its pin across the way the hand's is.
        let down = normalize(hand.translation - pin)
        let across = normalize(hand.transformDir(float3(1, 0, 0)) - down * dot(hand.transformDir(float3(1, 0, 0)), down))
        let linkFrame = float4x4(columns: (float4(across, 0), float4(-down, 0), float4(cross(across, -down), 0), float4(pin, 1)))
        put(link.model, link.matrix(linkFrame))
        put(palm.model, palm.matrix(hand))
        for fr in boarding?.fingers ?? Game.anvilFingers(hand, open: 0) { put(finger.model, finger.matrix(fr)) }
    }
}
