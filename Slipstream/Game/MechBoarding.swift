import Foundation
import simd

/// Climbing into the first mech (`Docs/COCKPIT-ENTRY.md`, `Tools/build_mech.py`): it kneels low and bows right over;
/// the hand that folds under its gun arm's collar swings down and out, opens, and closes round the pilot's chest; it
/// straightens as it lifts them up and across to its cab, the visor swinging up on its two rams; it holds them before
/// the opening and lets go; they step over the sill into the seat; the arm swings back, the hand folds away, the visor
/// comes down and locks, and it stands. All of it is `embarkT` (0 to 1 over `Mech.embarkTime`), so every machine sees
/// the same moment of it.
///
/// Its parts' numbers are the drawn parts' (`Tools/build_mech.py`: `HINGE`, `GRAB`, `HAND_CHEST`, the fingers' hinges,
/// the sill), in the parts' units (times `Mech.size` in the world).
extension Mech {
    /// Whether it climbs in by a hand, a claw or its own way (each mech's `MechBoarding<Name>.swift`), rather than the
    /// quick climb.
    var boardsByHand: Bool { Mech.boardsByHandKinds.contains(kind) }
    static let boardsByHandKinds: Set<Kind> = [.standard, .anvil, .sylvara, .cleric, .phasm, .seeker, .raijin]

    // Each mech's moments (combined here, one switch each, on `claude/first-person-all`).
    /// From this it stands up, and its hull comes round to where its pilot looks (`MechStates.kneelOn`, `mechTakeAim`).
    var boardRiseAt: Float {
        switch kind {
        case .sylvara: return 0.8
        case .raijin: return Mech.raijinRise
        case .cleric: return Mech.gabrielRise
        default: return Mech.boardRise
        }
    }
    var boardTurnAt: Float {
        switch kind {
        case .sylvara: return 0.8
        case .raijin: return Mech.raijinRise
        case .cleric: return Mech.gabrielTurn
        default: return Mech.boardTurn
        }
    }
    /// From this its pilot looks out through its glass, not at it (`Presenter.glassHidden`).
    var boardInsideAt: Float {
        switch kind {
        case .sylvara: return Mech.sylvaraDuckIn.0
        case .phasm: return Mech.phasmBoardIn.0 + 0.06
        case .raijin: return Mech.raijinSit.1 - 0.02
        case .cleric: return Mech.gabrielStepIn.0 + 0.06
        default: return Mech.boardStepIn.0 + 0.04
        }
    }

    // The parts (parts' units): the visor's hinge in the torso's frame; the hand's pin in the gun arm's; where a held
    // pilot's chest is, and its fingers' hinges, in the hand's.
    static let canopyHinge = float3(0, 1.875, -0.535)
    static let canopyOpen: Float = 80 * .pi / 180
    static let grabPin = float3(0.42, -0.85, -0.92)
    static let handChest = float3(0, -0.27, 0)
    static let fingerHinges = [float3(0.13, -0.2, 0.08), float3(0.13, -0.38, 0.08)]
    static let thumbHinge = float3(-0.13, -0.29, 0.08)
    /// The fingers turned open from closed (round a chest).
    static let fingerOpen: Float = 1.15
    /// Where the pilot is held before the opening, their feet just over the sill's front, at its right end (the right
    /// arm reaches no further across or up).
    static let heldAtSill = float3(0.66, 1.31, -0.97)
    /// The hoist's cable under the collar that the hand hangs from: how far it pays out (parts' units), and the arm's
    /// angle below level it would rather reach down at, the cable making up the rest.
    static let hoistMax: Float = 1.0
    static let reachDown: Float = 1.0
    /// The sill's front edge, at the top of the strip along it the visor closes on.
    static let sillFront = float3(0, 1.297, -0.86)
    /// From a standing pilot's feet up to their chest.
    static let chestHeight: Float = 1.3

    // Bowing over to reach the ground: the hull further over, the hips a little, and down by this much of its legs.
    static let bowHull: Float = 0.32
    static let bowHips: Float = 0.1
    static let bowDrop: Float = 0.08

    // The moments of it, as fractions of `embarkT`.
    static let boardBow: (Float, Float) = (0.0, 0.2)
    static let boardReach: (Float, Float) = (0.02, 0.19)
    static let boardWalk: (Float, Float) = (0.03, 0.2)
    static let boardGrip: (Float, Float) = (0.2, 0.27)
    static let boardLift: (Float, Float) = (0.28, 0.56)
    static let boardStraighten: (Float, Float) = (0.28, 0.5)
    static let boardRelease: (Float, Float) = (0.56, 0.61)
    static let boardStepIn: (Float, Float) = (0.6, 0.74)
    static let boardArmBack: (Float, Float) = (0.64, 0.84)
    static let canopyOpening: (Float, Float) = (0.3, 0.5)
    static let canopyClosing: (Float, Float) = (0.76, 0.92)
    /// Until this, its hull stays turned to where it reached; then it comes round to where its pilot looks.
    static let boardTurn: Float = 0.74
    /// From this it stands up.
    static let boardRise: Float = 0.72
}

/// Where everything of a mech's boarding is at one moment, its pose given.
struct MechBoarding {
    /// The visor's angle open, about its hinge.
    var canopy: Float = 0
    /// The hand: where it is (at its pin), and its fingers' and thumb's frames at their hinges; the hoist's pulley it
    /// hangs from, under the collar.
    var hand: float4x4?
    var pulley: float3?
    var fingers: [float4x4] = []
    /// The pilot's feet and eyes while they are outside or on their way in (nil once they sit), and the way their body
    /// faces.
    var feet: float3?
    var eye: float3?
    var bodyYaw: Float = 0
    /// How far they crouch (THE SEEKER's low door: `MechBoardingSeeker.swift`).
    var crouch: Float = 0
}

extension Game {
    private static func ease(_ t: Float) -> Float { let c = saturate(t); return c * c * (3 - 2 * c) }
    private static func phase(_ u: Float, _ p: (Float, Float)) -> Float { saturate((u - p.0) / (p.1 - p.0)) }

    /// Use, in the seat: climbing out begins, the way in played backward (`embarkT` back down to 0), and they are out where
    /// it puts them down (`finishLeaving`).
    func startLeaving(_ s: Soldier, _ m: Mech) {
        m.leaving = true
        m.embarkT = Swift.min(m.embarkT, 1)
        m.firing = false
        s.scoped = false
        if s === player { onSound?(.mechLeave(m.kind)) }
    }

    /// The way out has played through: they stand where it set them down.
    func finishLeaving(_ s: Soldier, _ m: Mech) {
        leaveMech(s, m, ejected: false, at: leavingFeet(m))
    }

    /// Where a mech's way out leaves its pilot standing (nil: beside it, wherever there is room). Each way in says.
    func leavingFeet(_ m: Mech) -> float3? {
        // Lifted in by hand (the first mech, SYLVARA: `sylvaraBoardingState`): where the way out sets them down, at its end.
        if m.boardsByHand { return boardingState(m, pose(of: m, boarding: false)).boarding.feet }
        return nil
    }

    /// Whether a mech is being climbed into by hand now.
    static func boarding(_ m: Mech) -> Bool { m.boardsByHand && m.pilot != nil && m.embarkT < 1 }

    /// The visor's angle: opening while the pilot comes up, shut again once they sit; shut with nobody coming.
    static func canopyAngle(_ m: Mech) -> Float {
        guard boarding(m) else { return 0 }
        if m.isPhasm { return phasmHatchAngle(m) }
        if m.isCleric { return gabrielVisorAngle(m) }
        let u = m.embarkT
        return Mech.canopyOpen * ease(phase(u, Mech.canopyOpening)) * (1 - ease(phase(u, Mech.canopyClosing)))
    }

    /// The flat way its hull faces (its torso's forward on the ground).
    private static func flatForward(_ p: Mech.Pose) -> float3 {
        var f = p.torso.transformDir(float3(0, 0, -1))
        f.y = 0
        return length(f) > 1e-4 ? normalize(f) : float3(0, 0, -1)
    }

    /// Bowed over by `t` (0 to 1) from how it kneels: further down, hips and hull tipped forward, legs to the feet.
    private static func bowed(_ p: Mech.Pose, _ m: Mech, _ t: Float) -> Mech.Pose {
        guard t > 1e-4 else { return p }
        let up = float3(0, 1, 0), fwd = flatForward(p)
        let axis = normalize(cross(up, fwd))
        return movedPose(p, m, shift: -up * (Mech.bowDrop * m.spec.hipHeight * t),
                         hips: simd_quatf(angle: Mech.bowHips * t, axis: axis), hull: simd_quatf(angle: Mech.bowHull * t, axis: axis),
                         droop: (0, 0))
    }

    /// The gun arm turned at its shoulder to put the hand's pin at `target` (in the world), or as near as it reaches:
    /// its turn and lift, the way the arm is always posed (`Mech.pose`), pointing as nearly at it as it can.
    private static func armReaching(_ p: Mech.Pose, _ m: Mech, to target: float3) -> float4x4 {
        let k = Mech.size
        let shoulder = m.spec.shoulder
        let h = Mech.grabPin * k
        let L = length(h)
        let local = p.torso.inverse.transformPoint(target) - shoulder
        let dir = length(local) > 1e-4 ? normalize(local) : float3(0, -1, 0)
        let t = dir * L
        let R = (h.y * h.y + h.z * h.z).squareRoot(), phi = atan2(h.z, h.y)
        let c = acos(simd_clamp(t.y / R, -1, 1))
        var best: (score: Float, frame: float4x4)?
        for b in [c - phi, -c - phi] {
            let w = h.y * sin(b) + h.z * cos(b)
            let a = atan2(t.x, t.z) - atan2(h.x, w)
            let arm = float4x4(rotationY: a) * float4x4(rotationX: b)
            let score = dot(arm.transformDir(float3(0, 0, -1)), dir)
            if best == nil || score > best!.score { best = (score, p.torso * float4x4(translation: shoulder) * arm) }
        }
        return best!.frame
    }

    /// Its pose and everything of its boarding at the moment it is at, from its pose as it kneels (`basePose`).
    /// `from`: where the pilot's eyes were as they began (nil, not known here: they start where the hand comes down).
    func boardingState(_ m: Mech, _ p0: Mech.Pose, from: float3? = nil) -> (pose: Mech.Pose, boarding: MechBoarding) {
        if m.isPhasm { return phasmBoardingState(m, p0, from: from) }
        var b = MechBoarding()
        guard Game.boarding(m) else { return (p0, b) }
        if m.kind == .sylvara { let s = sylvaraBoardingState(m, p0, from: from); return (s.pose, s.boarding) }
        if m.kind == .raijin { return raijinBoardingState(m, p0, from: from) }
        if m.isCleric { return gabrielBoardingState(m, p0, from: from) }
        if m.isSeeker { return seekerBoardingState(m, p0, from: from) }
        if m.isAnvil { return anvilBoardingState(m, p0, from: from) }
        let u = m.embarkT
        let k = Mech.size
        let up = float3(0, 1, 0)
        b.canopy = Game.canopyAngle(m)
        let bow = Game.ease(Game.phase(u, Mech.boardBow)) * (1 - Game.ease(Game.phase(u, Mech.boardStraighten)))
        var p = Game.bowed(p0, m, bow)
        // Where the hand comes down: in front of its right shoulder as it is bowed, the arm reaching down at about
        // `reachDown` below level and the hoist paying out the rest, as far as it can.
        let full = Game.bowed(p0, m, 1)
        let fwd = Game.flatForward(full)
        let shoulder = full.torso.transformPoint(m.spec.shoulder)
        let reach = length(Mech.grabPin * k) * 0.98
        let handOverFeet = Mech.chestHeight - Mech.handChest.y * k
        func groundY(_ at: float3) -> Float { world.groundHeight(at: float3(at.x, at.y + 4, at.z), radius: 0.3) }
        var spot = float3(shoulder.x, 0, shoulder.z) + fwd * (reach * cos(Mech.reachDown))
        var lowCable: Float = 0
        var lowPin = spot
        for _ in 0..<2 {
            spot.y = groundY(spot)
            let handY = spot.y + handOverFeet
            let pinY = simd_clamp(shoulder.y - reach * sin(Mech.reachDown), handY, handY + Mech.hoistMax * k)
            let dv = shoulder.y - pinY
            spot = float3(shoulder.x, spot.y, shoulder.z) + fwd * (Swift.max(reach * reach - dv * dv, 0)).squareRoot()
            lowCable = pinY - handY
            lowPin = float3(spot.x, pinY, spot.z)
        }
        spot.y = groundY(spot)
        let heldFeet = p.torso.transformPoint(Mech.heldAtSill * k)
        let highPin = heldFeet + up * handOverFeet
        // The pin's way: up from the ground, and across to the cab as it nears it; the cable reeled in on the way up.
        let lift = Game.ease(Game.phase(u, Mech.boardLift))
        var pin = lowPin + (highPin - lowPin) * float3(0, lift, 0)
        let across = lift * lift
        pin.x += (highPin.x - lowPin.x) * across
        pin.z += (highPin.z - lowPin.z) * across
        let paidOut = Game.ease(Game.phase(u, (0.09, 0.19))) * (1 - Game.ease(Game.phase(u, (Mech.boardLift.0, Mech.boardLift.0 + 0.16))))
        let cable = lowCable * paidOut
        // The arm: out to put the pulley over where the hand is wanted, and back to how it is held.
        let w = Game.ease(Game.phase(u, Mech.boardReach)) * (1 - Game.ease(Game.phase(u, Mech.boardArmBack)))
        if w > 1e-4 { p.armR = Game.blendFrames(p.armR, Game.armReaching(p, m, to: pin), w) }
        // The hand: folded up under the collar, out and hanging upright on its cable with its palm away from the hull,
        // and folded again; its fingers closed, open as it comes down, round the pilot's chest, open to let go, closed
        // to fold.
        let at = p.armR.transformPoint(Mech.grabPin * k)
        let palm = fwd
        let upright = float4x4(columns: (float4(cross(up, palm), 0), float4(up, 0), float4(palm, 0), float4(at - up * cable, 1)))
        let folded = Game.foldedHand(p)
        let out = Game.ease(saturate(Game.phase(u, Mech.boardReach) * 1.4)) * (1 - Game.ease(saturate(Game.phase(u, Mech.boardArmBack) * 1.6)))
        let hand = Game.blendFrames(folded, upright, out)
        let open = Game.ease(Game.phase(u, (0.06, 0.16))) * (1 - Game.ease(Game.phase(u, Mech.boardGrip)))
            + Game.ease(Game.phase(u, Mech.boardRelease)) * (1 - Game.ease(Game.phase(u, (0.66, 0.74))))
        b.hand = hand
        b.pulley = at
        b.fingers = Game.fingers(hand, open: open)
        // The pilot: walking to where the hand comes down, held in it, set before the opening, over the sill and down
        // into the seat. Facing the hull while it has them.
        let standEye = Body.standEye
        b.bodyYaw = atan2(fwd.x, fwd.z)
        let chest = hand.transformPoint(Mech.handChest * k)
        if u < Mech.boardGrip.0 {
            let start = from ?? (spot + up * standEye)
            let t = Game.ease(Game.phase(u, Mech.boardWalk))
            var eye = start + (spot + up * standEye - start) * t
            eye.y += 0.04 * sin(t * .pi * 6)
            b.eye = eye
            b.feet = eye - up * standEye
        } else if u < Mech.boardStepIn.0 {
            let feet = chest - up * Mech.chestHeight
            b.feet = feet
            b.eye = feet + up * standEye
        } else if u < Mech.boardStepIn.1 {
            // A stride onto the sill, then down into the seat.
            let t = Game.phase(u, Mech.boardStepIn)
            // From where its hand let them go (as near the sill as the arm reaches).
            let letGo = Game.armReaching(p, m, to: highPin).transformPoint(Mech.grabPin * k) - up * handOverFeet
            let heldEye = letGo + up * standEye
            let onSill = p.torso.transformPoint((Mech.sillFront + float3(0.25, 0, 0.14)) * k) + up * standEye
            let seat = p.torso.transformPoint(m.spec.cockpit)
            if t < 0.5 {
                let s = Game.ease(t / 0.5)
                b.eye = heldEye + (onSill - heldEye) * s + up * (0.15 * sin(s * .pi))
            } else {
                b.eye = onSill + (seat - onSill) * Game.ease((t - 0.5) / 0.5)
            }
            if t < 0.8 { b.feet = b.eye.map { $0 - up * standEye } }
        }
        return (p, b)
    }

    /// The hand folded away under the gun's collar, palm down, lying forward along the barrels.
    static func foldedHand(_ p: Mech.Pose) -> float4x4 {
        p.armR * float4x4(translation: Mech.grabPin * Mech.size) * float4x4(rotationX: .pi / 2)
    }

    /// Its two fingers and thumb at their hinges on the hand, `open` (0 closed round a chest, 1 wide).
    static func fingers(_ hand: float4x4, open: Float) -> [float4x4] {
        let k = Mech.size
        return Mech.fingerHinges.map { hand * float4x4(translation: $0 * k) * float4x4(rotationY: -Mech.fingerOpen * open) }
            + [hand * float4x4(translation: Mech.thumbHinge * k) * float4x4(rotationZ: .pi) * float4x4(rotationY: -Mech.fingerOpen * open)]
    }

    /// The visor at its hinge, open `angle`.
    static func canopyFrame(_ p: Mech.Pose, angle: Float) -> float4x4 {
        p.torso * float4x4(translation: Mech.canopyHinge * Mech.size) * float4x4(rotationX: angle)
    }

    /// A frame at `from` whose -Z points at `to` (a ram's sleeve or rod), its up as near the hull's as it can be.
    static func pointing(from: float3, to: float3, up: float3) -> float4x4 {
        let back = normalize(from - to)
        var x = cross(up, back)
        x = length(x) > 1e-4 ? normalize(x) : float3(1, 0, 0)
        return float4x4(columns: (float4(x, 0), float4(cross(back, x), 0), float4(back, 0), float4(from, 1)))
    }

    /// Two frames' turn and place mixed.
    static func blendFrames(_ a: float4x4, _ b: float4x4, _ t: Float) -> float4x4 {
        if t <= 0 { return a }
        if t >= 1 { return b }
        var m = float4x4(simd_slerp(simd_quatf(a), simd_quatf(b), t))
        m.columns.3 = float4(simd_mix(a.translation, b.translation, float3(repeating: t)), 1)
        return m
    }
}

extension Presenter {
    /// The first mech's cab and boarding gear (`MechBoarding.swift`): the visor on its hinge and its glass (not drawn for
    /// the one looking out through it), the two rams that swing it, and the hand under the gun arm, folded or reaching.
    func addCab(_ look: MechLook, _ m: Mech, _ p: Mech.Pose, _ put: (Model, float4x4) -> Void) {
        guard look.parts["canopy"] != nil else { return }
        let k = Mech.size
        let boarding = Game.boarding(m) ? game.boardingState(m, game.pose(of: m, boarding: false)).boarding : nil
        let canopy = Game.canopyFrame(p, angle: Game.canopyAngle(m))
        addPiece(look, m, "canopy", canopy, put)
        // The inside: what stays put, and the instrument desk, which rides up and out on the visor.
        addPiece(look, m, "cockpit", p.torso, put)
        addPiece(look, m, "dash", canopy, put)
        addPiece(look, m, "canopy_glass", canopy, put)   // (looked out through: `dressMech` takes it out again)
        if let lugs = look.parts["canopy"]?.points, let body = look.parts["ram_body"], let rod = look.parts["ram_rod"] {
            let up = p.torso.transformDir(float3(0, 1, 0))
            for (base, lug) in [(float3(0.69, 1.28, -0.3), lugs["lugR"]), (float3(-0.69, 1.28, -0.3), lugs["lugL"])] {
                guard let lug else { continue }
                let a = p.torso.transformPoint(base * k), b = canopy.transformPoint(lug * k)
                put(body.model, body.matrix(Game.pointing(from: a, to: b, up: up)))
                put(rod.model, rod.matrix(Game.pointing(from: b, to: a, up: up)))
            }
        }
        if let finger = look.parts["finger"] {
            let hand = boarding?.hand ?? Game.foldedHand(p)
            addPiece(look, m, "hand", hand, put)
            // The hoist's cable, the ram rod's steel drawn thin and as long as it is paid out.
            if let top = boarding?.pulley, let rod = look.parts["ram_rod"], length(top - hand.translation) > 0.05 {
                let len = length(top - hand.translation)
                let along = Game.pointing(from: top, to: hand.translation, up: float3(1, 0, 0))
                put(rod.model, rod.matrix(along * float4x4(scale: float3(0.35, 0.35, len / (0.44 * k)))))
            }
            for fr in boarding?.fingers ?? Game.fingers(hand, open: 0) { put(finger.model, finger.matrix(fr)) }
        }
    }
}

extension Game {
    /// `--try-cockpit` (launched by hand, offline): an empty first mech kneeling in front of the player as they first
    /// stand on the ground, to try climbing in (`MechBoarding.swift`) without buying one.
    static let tryCockpitAsked = ProcessInfo.processInfo.arguments.contains("--try-cockpit")

    func tryCockpit() {
        guard Game.tryCockpitAsked, !triedCockpit, role != .client, let p = player, p.alive, !p.kit.aboard, p.mechID == nil,
              p.onGround || p.pos.y <= world.groundHeight(at: p.pos + float3(0, 1, 0), radius: 0.3) + 0.3 else { return }
        triedCockpit = true
        let ahead = float3(-sin(p.yaw), 0, -cos(p.yaw))
        var at = p.pos + ahead * 16
        at.y = mechGround(at + float3(0, 30, 0))
        let m = Mech(id: (mechs.map(\.id).max() ?? 0) + 500, owner: p.id, squad: p.squad, at: at, yaw: p.yaw + .pi)
        m.dropT = 0
        m.health = m.maxHealth
        m.states.kneel = 1
        mechs.append(m)
        print("try-cockpit: an empty MECH kneeling at \(m.pos), 16 m in front of the player at \(p.pos)")
    }
}
