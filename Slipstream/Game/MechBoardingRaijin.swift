import Foundation
import simd

/// Climbing into RAIJIN (`Docs/COCKPIT-ENTRY.md`, RAIJIN; `Tools/build_mech_raijin.py`, the cab): its cab is its
/// helmet. It kneels and bows deep, as a samurai bows, its katana held out to its right in its right hand alone; its
/// left hand lets go of the hilt, reaches down to the pilot open, and closes round their chest, turning on its wrist to
/// hold them upright round the waist; it straightens, lifting them up before its face, as the helmet opens like a clamshell: the bowl
/// (the kabuto, `lid`) tips up and back on its hinge at the nape, pushed by two rams inside it, and the face (`face`,
/// the skull and its cheek guards) drops forward on its hinge under the chin, turned by the rotary actuators in it; the
/// hand carries them in over the desk under the bowl's brim and lowers them onto the seat; it lets go, they sit; the
/// hand goes back to the hilt, the face comes up, the bowl down onto it and latches, and it stands. All of it is
/// `embarkT` (0 to 1 over its `embarkTime`), so every machine sees the same moment of it.
///
/// Its numbers are the drawn parts' (`Tools/build_mech_raijin.py`: `LID_HINGE`, `FACE_HINGE`, the rams' bases and lugs,
/// the left hand's knuckles), in the parts' units (times `Mech.size`).
extension Mech {
    // The cab, in the torso's frame: the bowl's hinge at the nape (opening up and back) and the face's under the chin
    // (opening forward and down); the bowl's rams, from their bases on the cab's floor to their lugs inside the bowl's
    // rim (in its frame at its hinge).
    static let raijinLidHinge = float3(0, 1.66, 0.25)
    static let raijinLidOpen: Float = 50 * .pi / 180
    static let raijinFaceHinge = float3(0, 1.29, -0.36)
    static let raijinFaceOpen: Float = 105 * .pi / 180
    static let raijinRamBase = float3(0.14, 1.25, 0.06)
    static let raijinRamLug = float3(0.2, -0.088, -0.35)
    /// Where RAIJIN's eyes are, in its face's slits (torso's frame, shut): what glows there.
    static let raijinEyes = float3(0.11, 1.58, -0.36)

    // The left hand, in its frame at its wrist (the fist's middle): its four fingers' knuckles (each turns about Z,
    // opening by `raijinFingerOpen`) and its thumb's root (it lifts about X, by `raijinThumbOpen`).
    static let raijinFingerRoots: [float3] = [-0.084, -0.028, 0.028, 0.084].map { float3(-0.0277, 0.0835, $0) }
    static let raijinThumbRoot = float3(0.06, 0.08, -0.1)
    static let raijinFingerOpen: Float = 1.3
    static let raijinThumbOpen: Float = 0.9

    /// Where the hand holds its pilot: round their waist, this far up from their feet (metres), so their eyes are well
    /// over its fist and its fingers.
    static let raijinGripHeight: Float = 1.0
    /// Where the hand holds them as it carries them in (torso's frame): up before the face, in over the desk under the
    /// bowl's brim (their feet over the desk, their head under the brim), down over the seat, and where it lets them go,
    /// their feet a little over its cushion.
    static let raijinCarry: [float3] = [float3(0, 1.86, -0.5), float3(0, 1.82, -0.3), float3(0, 1.74, -0.18), float3(0, 1.7, -0.15)]
    /// The way the left elbow goes while it carries them (torso's frame): out to the left, forward and up, so the
    /// forearm comes in level over the cheek and the brim.
    static let raijinCarryElbow = float3(-0.7, 0.35, -0.6)

    // Bowing over to reach the ground: down by this much of its legs past kneeling, its hips and hull over.
    static let raijinBowDrop: Float = 0.2
    static let raijinBowHips: Float = 0.28
    static let raijinBowHull: Float = 0.62
    /// Where the hand comes down: out from its left shoulder this far (of its reach) at most, a little to its left.
    static let raijinReachOut: Float = 0.9
    static let raijinReachLeft: Float = 0.35

    /// The katana while it boards: in its right hand alone, held out low to its right, its point up and out.
    static let raijinBoardHold = Hold(az: 1.2, el: -0.6, dist: 1.0, tipAz: 1.45, tipEl: 0.45)

    // The moments of it, as fractions of `embarkT`.
    static let raijinBow: (Float, Float) = (0.0, 0.18)
    static let raijinStraighten: (Float, Float) = (0.27, 0.5)
    static let raijinSwordAside: (Float, Float) = (0.0, 0.12)
    static let raijinReach: (Float, Float) = (0.04, 0.19)
    static let raijinWalk: (Float, Float) = (0.03, 0.2)
    /// Climbing out, once the hand has set them down: they turn from it (`raijinTurnAway`), then walk this far clear
    /// of it (metres), out the way its hand reached (`raijinWalkAway`).
    static let raijinTurnAway: (Float, Float) = (0.14, 0.2)
    static let raijinWalkAway: (Float, Float) = (0.02, 0.15)
    static let raijinWalkOut: Float = 2.2
    static let raijinHandOpens: (Float, Float) = (0.08, 0.17)
    static let raijinGrip: (Float, Float) = (0.2, 0.26)
    static let raijinLift: (Float, Float) = (0.27, 0.55)
    static let raijinTurn: (Float, Float) = (0.3, 0.55)
    static let raijinLidOpening: (Float, Float) = (0.3, 0.42)
    static let raijinFaceOpening: (Float, Float) = (0.36, 0.5)
    static let raijinCarryIn: (Float, Float) = (0.55, 0.66)
    static let raijinLetGo: (Float, Float) = (0.66, 0.7)
    static let raijinSit: (Float, Float) = (0.69, 0.77)
    static let raijinArmBack: (Float, Float) = (0.71, 0.86)
    static let raijinHandShuts: (Float, Float) = (0.8, 0.86)
    static let raijinSwordBack: (Float, Float) = (0.76, 0.9)
    static let raijinFaceClosing: (Float, Float) = (0.77, 0.86)
    static let raijinLidClosing: (Float, Float) = (0.85, 0.95)
    /// From this it stands up, and its hull comes round to where its pilot looks.
    static let raijinRise: Float = 0.84

    /// From this it stands up, and its hull comes round to where its pilot looks (`MechStates.kneelOn`,
    /// `mechTakeAim`): the first mech's moments, or RAIJIN's, its pilot seated later.
    var boardRiseAt: Float { kind == .raijin ? Mech.raijinRise : Mech.boardRise }
    var boardTurnAt: Float { kind == .raijin ? Mech.raijinRise : Mech.boardTurn }
    /// From this its pilot looks out through its glass (RAIJIN: its face and bowl, on the displays inside), not at it.
    var boardInsideAt: Float { kind == .raijin ? Mech.raijinSit.1 - 0.02 : Mech.boardStepIn.0 + 0.04 }

    /// How far RAIJIN's katana is held aside, in its right hand alone, while it lifts its pilot in (0 to 1).
    var raijinSwordAside: Float {
        guard kind == .raijin, pilot != nil, embarkT < 1 else { return 0 }
        func ease(_ t: Float) -> Float { let c = saturate(t); return c * c * (3 - 2 * c) }
        func phase(_ p: (Float, Float)) -> Float { saturate((embarkT - p.0) / (p.1 - p.0)) }
        return ease(phase(Mech.raijinSwordAside)) * (1 - ease(phase(Mech.raijinSwordBack)))
    }
}

extension Game {
    private static func rEase(_ t: Float) -> Float { let c = saturate(t); return c * c * (3 - 2 * c) }
    private static func rPhase(_ u: Float, _ p: (Float, Float)) -> Float { saturate((u - p.0) / (p.1 - p.0)) }

    /// The bowl's angle open and the face's, by the moment: the bowl lifts off the face's latch pins first and the
    /// face drops after it; shutting, the face comes up first and the bowl down onto it.
    static func raijinLeaves(_ m: Mech) -> (lid: Float, face: Float) {
        guard m.kind == .raijin, m.pilot != nil, m.embarkT < 1 else { return (0, 0) }
        let u = m.embarkT
        let lid = rEase(rPhase(u, Mech.raijinLidOpening)) * (1 - rEase(rPhase(u, Mech.raijinLidClosing)))
        let face = rEase(rPhase(u, Mech.raijinFaceOpening)) * (1 - rEase(rPhase(u, Mech.raijinFaceClosing)))
        return (Mech.raijinLidOpen * lid, Mech.raijinFaceOpen * face)
    }

    static func raijinLidFrame(_ p: Mech.Pose, angle: Float) -> float4x4 {
        p.torso * float4x4(translation: Mech.raijinLidHinge * Mech.size) * float4x4(rotationX: angle)
    }

    static func raijinFaceFrame(_ p: Mech.Pose, angle: Float) -> float4x4 {
        p.torso * float4x4(translation: Mech.raijinFaceHinge * Mech.size) * float4x4(rotationX: -angle)
    }

    /// The left hand at its wrist, turned `wrist` about X from square to the forearm.
    static func raijinHand(_ fore: float4x4, wrist: Float) -> float4x4 {
        fore * float4x4(translation: float3(0, -Mech.raijinForearm * Mech.size, 0)) * float4x4(rotationX: wrist)
    }

    /// Its four fingers and its thumb at their knuckles on the hand, `open` (0 closed round a hilt or a chest, 1 wide).
    static func raijinFingers(_ hand: float4x4, open: Float) -> [float4x4] {
        let k = Mech.size
        return Mech.raijinFingerRoots.map { hand * float4x4(translation: $0 * k) * float4x4(rotationZ: -Mech.raijinFingerOpen * open) }
            + [hand * float4x4(translation: Mech.raijinThumbRoot * k) * float4x4(rotationX: Mech.raijinThumbOpen * open)]
    }

    /// The left arm reaching its fist to `chest`, the elbow toward `pole`, the wrist turned so the hand holds what it
    /// has upright (its Z up): the upper arm, the forearm, and the wrist's turn.
    static func raijinArm(shoulder s: float3, chest c: float3, pole: float3) -> (upper: float4x4, fore: float4x4, wrist: Float) {
        let k = Mech.size
        let a = Mech.raijinUpperArm * k, b = Mech.raijinForearm * k
        let up = float3(0, 1, 0)
        var d = c - s
        var L = length(d)
        if L > (a + b) * 0.999 { d *= (a + b) * 0.999 / L; L = (a + b) * 0.999 }
        let hand = s + d
        let n = d / Swift.max(L, 1e-4)
        let along = (a * a - b * b + L * L) / (2 * Swift.max(L, 1e-4))
        let h = (Swift.max(a * a - along * along, 0)).squareRoot()
        var side = pole - n * dot(pole, n)
        side = length(side) > 1e-4 ? normalize(side) : normalize(cross(n, float3(1, 0, 0)))
        let elbow = s + n * along + side * h
        let upper = Mech.bone(from: s, to: elbow, right: -cross(normalize(s - elbow), side))
        let f = normalize(elbow - hand)
        var t = up - f * dot(up, f)
        t = length(t) > 1e-4 ? normalize(t) : normalize(cross(f, float3(1, 0, 0)))
        let fore = Mech.bone(from: elbow, to: hand, right: cross(f, t))
        return (upper, fore, atan2(-dot(up, f), dot(up, t)))
    }

    private static func raijinFlatForward(_ p: Mech.Pose) -> float3 {
        var f = p.torso.transformDir(float3(0, 0, -1))
        f.y = 0
        return length(f) > 1e-4 ? normalize(f) : float3(0, 0, -1)
    }

    /// Bowed over by `t` (0 to 1) from how it kneels: further down, hips and hull tipped forward, legs to the feet.
    private static func raijinBowed(_ p: Mech.Pose, _ m: Mech, _ t: Float) -> Mech.Pose {
        guard t > 1e-4 else { return p }
        let up = float3(0, 1, 0), fwd = raijinFlatForward(p)
        let axis = normalize(cross(up, fwd))
        return movedPose(p, m, shift: -up * (Mech.raijinBowDrop * m.spec.hipHeight * t),
                         hips: simd_quatf(angle: Mech.raijinBowHips * t, axis: axis), hull: simd_quatf(angle: Mech.raijinBowHull * t, axis: axis),
                         droop: (0, 0))
    }

    /// Where RAIJIN's hand comes down for its pilot (on the ground, where they stand), from its pose as it kneels.
    func raijinPickup(_ m: Mech, _ p0: Mech.Pose) -> float3 {
        let k = Mech.size, up = float3(0, 1, 0)
        let full = Game.raijinBowed(p0, m, 1)
        let fwd = Game.raijinFlatForward(full), left = -cross(fwd, up)
        let shoulder = full.torso.transformPoint(m.spec.shoulder * float3(-1, 1, 1))
        let reach = (Mech.raijinUpperArm + Mech.raijinForearm) * k * Mech.raijinReachOut
        let way = normalize(fwd + left * Mech.raijinReachLeft)
        func groundY(_ at: float3) -> Float { world.groundHeight(at: float3(at.x, at.y + 4, at.z), radius: 0.3) }
        var spot = float3(shoulder.x, 0, shoulder.z) + way * (reach * 0.6)
        for _ in 0..<2 {
            spot.y = groundY(spot)
            let dv = shoulder.y - (spot.y + Mech.raijinGripHeight)
            let out = (Swift.max(reach * reach - dv * dv, 0)).squareRoot()
            spot = float3(shoulder.x, spot.y, shoulder.z) + way * Swift.max(out, 1.1 * k)
        }
        spot.y = groundY(spot)
        return spot
    }

    /// Its pose and everything of its boarding at the moment it is at, from its pose as it kneels (`basePose`).
    func raijinBoardingState(_ m: Mech, _ p0: Mech.Pose, from: float3?) -> (pose: Mech.Pose, boarding: MechBoarding) {
        var b = MechBoarding()
        let u = m.embarkT, k = Mech.size, up = float3(0, 1, 0)
        let E = Game.rEase, P = Game.rPhase
        let bow = E(P(u, Mech.raijinBow)) * (1 - E(P(u, Mech.raijinStraighten)))
        var p = Game.raijinBowed(p0, m, bow)
        let fwd = Game.raijinFlatForward(Game.raijinBowed(p0, m, 1))
        let spot = raijinPickup(m, p0)
        let low = spot + up * Mech.raijinGripHeight
        // The chest's way: up from where it is picked up to before the face (the hull straightening the while), then
        // in through the points of `raijinCarry`, in the torso's frame.
        let carry = Mech.raijinCarry.map { p.torso.transformPoint($0 * k) }
        var chest = low
        let lift = P(u, Mech.raijinLift)
        if lift > 0 {
            let rise = E(Swift.min(lift * 1.4, 1)), across = E(lift) * E(lift)
            chest = low + (carry[0] - low) * float3(across, rise, across)
        }
        let carryIn = E(P(u, Mech.raijinCarryIn))
        if carryIn > 0 {
            let s = carryIn * Float(carry.count - 1)
            let i = Swift.min(Int(s), carry.count - 2)
            chest = carry[i] + (carry[i + 1] - carry[i]) * (s - Float(i))
        }
        // The left arm: from the hilt down to the pilot (the elbow up and out over them), holding them, in, and back.
        let reach = E(P(u, Mech.raijinReach)) * (1 - E(P(u, Mech.raijinArmBack)))
        let shoulder = p.torso.transformPoint(m.spec.shoulder * float3(-1, 1, 1))
        let restHand = p.fore[1].transformPoint(float3(0, -Mech.raijinForearm * k, 0))
        let target = restHand + (chest - restHand) * reach
        let left = -cross(fwd, up)
        let carryPole = p.torso.transformDir(Mech.raijinCarryElbow)
        let pole = normalize(left * 0.8 + up * 0.6 + (carryPole - (left * 0.8 + up * 0.6)) * E(P(u, (Mech.raijinLift.0, Mech.raijinLift.1 - 0.1))))
        var wrist: Float = 0
        if reach > 1e-4 {
            let arm = Game.raijinArm(shoulder: shoulder, chest: target, pole: pole)
            p.armL = Game.blendFrames(p.armL, arm.upper, reach)
            var fore = Game.blendFrames(p.fore[1], arm.fore, reach)
            fore.columns.3 = float4(p.armL.transformPoint(float3(0, -Mech.raijinUpperArm * k, 0)), 1)
            p.fore[1] = fore
            wrist = arm.wrist * reach
        }
        let hand = Game.raijinHand(p.fore[1], wrist: wrist)
        let open = E(P(u, Mech.raijinHandOpens)) * (1 - E(P(u, Mech.raijinGrip)))
            + E(P(u, Mech.raijinLetGo)) * (1 - E(P(u, Mech.raijinHandShuts)))
        b.hand = hand
        b.fingers = Game.raijinFingers(hand, open: open)
        b.canopy = Game.raijinLeaves(m).lid
        // The pilot: walking to where the hand comes down, held in it upright and turned to face the way it faces,
        // let go over the seat and sitting down into it.
        let standEye = Body.standEye
        let hullYaw = atan2(fwd.x, fwd.z)
        b.bodyYaw = hullYaw + .pi * E(P(u, Mech.raijinTurn))
        let held = hand.translation - up * Mech.raijinGripHeight
        if u < Mech.raijinGrip.0 {
            var start = from ?? (spot + up * standEye)
            var walk = Mech.raijinWalk
            if from == nil && m.leaving {
                // Climbing out (the way in backward): set down, they turn their back on it and walk clear of its hand,
                // out the way it reached; `leavingFeet` stands them where this ends.
                var out = spot + normalize(fwd + left * Mech.raijinReachLeft) * Mech.raijinWalkOut
                out.y = world.groundHeight(at: out + up * 4, radius: 0.3)
                start = out + up * standEye
                walk = Mech.raijinWalkAway
                b.bodyYaw = hullYaw + .pi * (1 - E(P(u, Mech.raijinTurnAway)))
            }
            let t = E(P(u, walk))
            var eye = start + (spot + up * standEye - start) * t
            eye.y += 0.04 * sin(t * .pi * 6)
            b.eye = eye
            b.feet = eye - up * standEye
        } else if u < Mech.raijinSit.0 {
            b.feet = held
            b.eye = held + up * standEye
        } else if u < Mech.raijinSit.1 {
            let letGo = carry[carry.count - 1] - up * Mech.raijinGripHeight + up * standEye
            let seat = p.torso.transformPoint(m.spec.cockpit)
            let t = E(P(u, Mech.raijinSit))
            b.eye = letGo + (seat - letGo) * t
            if t < 0.8 { b.feet = b.eye.map { $0 - up * standEye } }
        }
        return (p, b)
    }
}

extension Presenter {
    /// RAIJIN's cab and its left hand (`MechBoardingRaijin.swift`): the cab inside its helmet, the bowl's lining, the
    /// bowl and the face on their hinges (neither drawn for the one looking out through them, nor what hangs on them),
    /// the bowl's two rams, and the left hand on its wrist with its fingers and thumb, round the hilt or reaching.
    func addRaijinCab(_ look: MechLook, _ m: Mech, _ p: Mech.Pose, _ put: (Model, float4x4) -> Void) {
        let k = Mech.size
        let boarding = Game.boarding(m) ? game.boardingState(m, game.pose(of: m, boarding: false)).boarding : nil
        if look.parts["hand_l"] != nil {
            let hand = boarding?.hand ?? Game.raijinHand(p.fore[1], wrist: 0)
            addPiece(look, m, "hand_l", hand, side: 1, put)
            if let finger = look.parts["finger_l"], let thumb = look.parts["thumb_l"] {
                let frames = boarding?.fingers ?? Game.raijinFingers(hand, open: 0)
                for (i, fr) in frames.enumerated() {
                    let part = i < 4 ? finger : thumb
                    put(part.model, part.matrix(fr))
                }
            }
        }
        guard look.parts["cockpit"] != nil else { return }
        let leaves = Game.raijinLeaves(m)
        let lid = Game.raijinLidFrame(p, angle: leaves.lid), face = Game.raijinFaceFrame(p, angle: leaves.face)
        addPiece(look, m, "cockpit", p.torso, put)
        addPiece(look, m, "lid_in", lid, put)
        if glassHidden != m.id {
            addPiece(look, m, "lid", lid, put)
            addPiece(look, m, "face", face, put)
        }
        if let body = look.parts["lid_ram_body"], let rod = look.parts["lid_ram_rod"] {
            let up = p.torso.transformDir(float3(0, 1, 0))
            for s: Float in [1, -1] {
                let flip = float3(s, 1, 1)
                let a = p.torso.transformPoint(Mech.raijinRamBase * flip * k), b = lid.transformPoint(Mech.raijinRamLug * flip * k)
                put(body.model, body.matrix(Game.pointing(from: a, to: b, up: up)))
                put(rod.model, rod.matrix(Game.pointing(from: b, to: a, up: up)))
            }
        }
    }

    /// Where RAIJIN's eyes glow, in its face's slits wherever the face is (none for the one looking out of it).
    func raijinEyes(_ m: Mech, _ p: Mech.Pose) -> [float3] {
        guard glassHidden != m.id else { return [] }
        let face = Game.raijinFaceFrame(p, angle: Game.raijinLeaves(m).face)
        return [-1, 1].map { (s: Float) in face.transformPoint((Mech.raijinEyes * float3(s, 1, 1) - Mech.raijinFaceHinge) * Mech.size) }
    }
}
