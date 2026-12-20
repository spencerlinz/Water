import Foundation
import simd

/// Climbing into SYLVARA (`Docs/COCKPIT-ENTRY.md`, SYLVARA; `Tools/build_mech_sylvara.py`, the cab): it sinks low and
/// bows right over, swings its rifle out to the right, muzzle down, and lays its free left hand flat on the ground in
/// front of the pilot, fingers open; they step onto the palm and its three fingers rise behind them as a rail; it
/// straightens, lifting them up to its chest, as the beak of its chest opens: the glass leaf (the canopy) swings up on
/// its hinge at the throat and the lower leaf (the deck) drops forward flat to make a step; the palm stops level with
/// the deck's edge; they step across onto the deck and duck in under the canopy into the seat, riding forward as on a
/// motorcycle; the hand goes back to the rifle, the deck comes up, the canopy down onto it and both latch, and it
/// stands. All of it is `embarkT` (0 to 1 over its `embarkTime`), so every machine sees the same moment of it.
/// Climbing out is the same played backward (`embarkT` back down to 0, `Game.startLeaving`): out of the seat onto the
/// deck, across onto the palm and down to the ground; then off the palm's side (not back over its fingertips, which
/// would leave them out of its reach), where `Game.leavingFeet` leaves them, to climb straight back in if they like.
///
/// Its numbers are the drawn parts' (`Tools/build_mech_sylvara.py`: `CANOPY_HINGE`, `DECK_HINGE`, the rams, the left
/// arm's elbow and wrist, the palm's `stand`, the fingers' hinges), in the parts' units (times `Mech.size`).
extension Mech {
    // The cab, in the torso's frame: the canopy's hinge at the throat, opening up and forward; the deck's at the foot
    // of the opening, opening down and forward until it lies flat; each leaf's two rams, from their bases on the hull
    // to their lugs on the leaf (in the leaf's frame at its hinge).
    static let sylvaraCanopyHinge = float3(0, 0.908, -0.118)
    static let sylvaraCanopyOpen: Float = 100 * .pi / 180
    static let sylvaraDeckHinge = float3(0, 0.372, -0.234)
    static let sylvaraDeckOpen: Float = 90 * .pi / 180
    static let sylvaraCanopyRam = float3(0.1, 0.8, 0.105)
    static let sylvaraDeckRam = float3(0.18, 0.6, -0.12)
    /// The deck's tread, in its frame at its hinge (flat and up once it is open), and how far its edge reaches out.
    static let sylvaraTread = float3(0, 0.118, 0.102)
    /// The head: where SYLVARA is weak (`hitZone`), where it always was, with its pilot below it in the chest.
    static let sylvaraWeakSpot = float3(0, 1.06, -0.1) * size

    // The left arm, in three: its upper arm from the shoulder (`armL`), its forearm from the elbow, its hand from the
    // wrist, as they are when it steadies the rifle; the palm's top where a pilot stands; the fingers' hinges.
    static let sylvaraElbow = float3(0.0147, -0.3844, -0.5455)
    static let sylvaraWrist = float3(0.53, -0.25, -1.03)
    static let sylvaraStand = float3(0.16, 0.025, 0)
    static let sylvaraFingers = [float3(0.3, 0.005, 0.08), float3(0.3, 0.005, 0), float3(0.3, 0.005, -0.08)]
    /// The fingers turned up from flat: closed round the rifle's receiver, and up as a rail behind a pilot.
    static let sylvaraGrip: Float = 1.6
    static let sylvaraRail: Float = 1.2

    // Bowing over to lay its hand on the ground: down by this much of its legs past kneeling, its hips and hull over.
    static let sylvaraBowDrop: Float = 0.14
    static let sylvaraBowHips: Float = 0.3
    static let sylvaraBowHull: Float = 0.62
    /// Where the palm comes down: out from its left shoulder (along the ground) this far, this much to its left.
    static let sylvaraReachOut: Float = 0.62
    static let sylvaraReachLeft: Float = 0.45
    /// Climbing out: how far from where they stand on the palm they step off its side (`Game.leavingFeet`).
    static let sylvaraStepOff: Float = 0.3
    /// The rifle held aside while it has a pilot in hand: out to its right, and down below level.
    static let sylvaraRifleOut: Float = 0.5
    static let sylvaraRifleDown: Float = 0.75

    // The moments of it, as fractions of `embarkT`.
    static let sylvaraBow: (Float, Float) = (0.0, 0.18)
    static let sylvaraStraighten: (Float, Float) = (0.32, 0.55)
    static let sylvaraRifle: (Float, Float) = (0.0, 0.14)
    static let sylvaraRifleBack: (Float, Float) = (0.72, 0.86)
    static let sylvaraReach: (Float, Float) = (0.03, 0.18)
    static let sylvaraWalk: (Float, Float) = (0.03, 0.2)
    static let sylvaraStepOn: (Float, Float) = (0.2, 0.27)
    static let sylvaraRailUp: (Float, Float) = (0.26, 0.31)
    static let sylvaraLift: (Float, Float) = (0.31, 0.58)
    static let sylvaraCanopyOpening: (Float, Float) = (0.34, 0.5)
    static let sylvaraDeckOpening: (Float, Float) = (0.44, 0.57)
    static let sylvaraStepAcross: (Float, Float) = (0.6, 0.67)
    static let sylvaraDuckIn: (Float, Float) = (0.67, 0.78)
    static let sylvaraArmBack: (Float, Float) = (0.68, 0.86)
    static let sylvaraDeckClosing: (Float, Float) = (0.79, 0.88)
    static let sylvaraCanopyClosing: (Float, Float) = (0.84, 0.94)

    /// From this it stands up, and its hull comes round to where its pilot looks (`MechStates.kneelOn`,
    /// `mechTakeAim`): the first mech's moments, or SYLVARA's, its pilot seated later.
    var boardRiseAt: Float { kind == .sylvara ? 0.8 : Mech.boardRise }
    var boardTurnAt: Float { kind == .sylvara ? 0.8 : Mech.boardTurn }
    /// From this its pilot looks out through its glass, not at it.
    var boardInsideAt: Float { kind == .sylvara ? Mech.sylvaraDuckIn.0 : Mech.boardStepIn.0 + 0.04 }

    /// Where SYLVARA is weak, or another mech: its cockpit, or the first mech's visor.
    func weakSpot(_ p: Pose) -> float3 {
        switch kind {
        case .standard: return p.torso.transformPoint(Mech.visorWeakSpot)
        case .sylvara: return p.torso.transformPoint(Mech.sylvaraWeakSpot)
        default: return cockpit(p)
        }
    }
}

/// SYLVARA's left arm, as posed: its forearm at the elbow, its hand at the wrist, its three fingers at their hinges.
struct SylvaraArm {
    var fore: float4x4
    var hand: float4x4
    var fingers: [float4x4]
}

extension Game {
    private static func ease(_ t: Float) -> Float { let c = saturate(t); return c * c * (3 - 2 * c) }
    private static func phase(_ u: Float, _ p: (Float, Float)) -> Float { saturate((u - p.0) / (p.1 - p.0)) }
    private static func flat(_ v: float3) -> float3 {
        let f = float3(v.x, 0, v.z)
        return length(f) > 1e-4 ? normalize(f) : float3(0, 0, -1)
    }

    /// Its two leaves' angles open: the canopy up and the deck down; shut with nobody coming.
    static func sylvaraLeaves(_ m: Mech) -> (canopy: Float, deck: Float) {
        guard boarding(m) else { return (0, 0) }
        let u = m.embarkT
        return (Mech.sylvaraCanopyOpen * ease(phase(u, Mech.sylvaraCanopyOpening)) * (1 - ease(phase(u, Mech.sylvaraCanopyClosing))),
                Mech.sylvaraDeckOpen * ease(phase(u, Mech.sylvaraDeckOpening)) * (1 - ease(phase(u, Mech.sylvaraDeckClosing))))
    }

    static func sylvaraCanopyFrame(_ p: Mech.Pose, angle: Float) -> float4x4 {
        p.torso * float4x4(translation: Mech.sylvaraCanopyHinge * Mech.size) * float4x4(rotationX: angle)
    }

    static func sylvaraDeckFrame(_ p: Mech.Pose, angle: Float) -> float4x4 {
        p.torso * float4x4(translation: Mech.sylvaraDeckHinge * Mech.size) * float4x4(rotationX: -angle)
    }

    /// The left arm as it steadies the rifle: all of it rigid with the upper arm, its fingers closed round the receiver.
    static func sylvaraArm(_ armL: float4x4, grip: Float = Mech.sylvaraGrip) -> SylvaraArm {
        let k = Mech.size
        let hand = armL * float4x4(translation: Mech.sylvaraWrist * k)
        return SylvaraArm(fore: armL * float4x4(translation: Mech.sylvaraElbow * k), hand: hand, fingers: sylvaraFingers(hand, grip))
    }

    static func sylvaraFingers(_ hand: float4x4, _ curl: Float) -> [float4x4] {
        Mech.sylvaraFingers.map { hand * float4x4(translation: $0 * Mech.size) * float4x4(rotationZ: curl) }
    }

    /// A turn as columns: `a` along the first, the second as near `b` as it can be.
    private static func basis(_ a: float3, _ b: float3) -> simd_float3x3 {
        let x = normalize(a)
        let z = normalize(cross(x, b))
        return simd_float3x3(columns: (x, cross(z, x), z))
    }

    /// The left arm with its wrist put at `wrist` (in the world), or as near as it reaches from its shoulder (at
    /// `armL`'s place), its elbow out toward `pole`: the upper arm's frame, the forearm's, and where the wrist got to.
    static func sylvaraArmReaching(_ armL: float4x4, to wrist: float3, pole: float3) -> (upper: float4x4, fore: float4x4, wrist: float3) {
        let k = Mech.size
        let a = length(Mech.sylvaraElbow) * k, b = length(Mech.sylvaraWrist - Mech.sylvaraElbow) * k
        let s = armL.translation
        var dir = wrist - s
        let d = simd_clamp(length(dir), abs(a - b) + 0.05 * k, (a + b) * 0.999)
        dir = length(dir) > 1e-4 ? normalize(dir) : float3(0, -1, 0)
        var side = pole - dir * dot(pole, dir)
        side = length(side) > 1e-4 ? normalize(side) : normalize(cross(dir, float3(0, 0, 1)))
        let x = (a * a - b * b + d * d) / (2 * d)
        let elbow = s + dir * x + side * (Swift.max(a * a - x * x, 0)).squareRoot()
        let reached = s + dir * d
        // Each bone turned from how it lies steadying the rifle, the bend kept in one plane.
        let e0 = Mech.sylvaraElbow, f0 = Mech.sylvaraWrist - Mech.sylvaraElbow
        let bend0 = cross(f0, e0), bend = cross(dir, side)
        let upperTurn = basis(elbow - s, bend) * basis(e0, bend0).transpose
        let foreTurn = basis(reached - elbow, bend) * basis(f0, bend0).transpose
        func frame(_ r: simd_float3x3, _ at: float3) -> float4x4 {
            float4x4(columns: (float4(r.columns.0, 0), float4(r.columns.1, 0), float4(r.columns.2, 0), float4(at, 1)))
        }
        return (frame(upperTurn, s), frame(foreTurn, elbow), reached)
    }

    /// Bowed over by `t` (0 to 1) from how it kneels: further down, hips and hull tipped forward, legs to the feet.
    private static func sylvaraBowed(_ p: Mech.Pose, _ m: Mech, _ t: Float) -> Mech.Pose {
        guard t > 1e-4 else { return p }
        let up = float3(0, 1, 0), fwd = flat(p.torso.transformDir(float3(0, 0, -1)))
        let axis = normalize(cross(up, fwd))
        return movedPose(p, m, shift: -up * (Mech.sylvaraBowDrop * m.spec.hipHeight * t),
                         hips: simd_quatf(angle: Mech.sylvaraBowHips * t, axis: axis),
                         hull: simd_quatf(angle: Mech.sylvaraBowHull * t, axis: axis), droop: (0, 0))
    }

    /// The rifle held aside: out to the right and down, its muzzle kept off the ground.
    private func sylvaraRifleAside(_ p: Mech.Pose, _ m: Mech) -> float4x4 {
        let fwd = Game.flat(p.torso.transformDir(float3(0, 0, -1)))
        let yaw = atan2(-fwd.x, -fwd.z) - Mech.sylvaraRifleOut
        let shoulder = p.armR.translation
        var down = Mech.sylvaraRifleDown
        var frame = float4x4.identity
        for _ in 0..<8 {
            frame = float4x4(translation: shoulder) * float4x4(rotationY: yaw) * float4x4(rotationX: -down)
            let muzzle = frame.transformPoint(Mech.sylvaraMuzzle)
            let ground = world.groundHeight(at: muzzle + float3(0, 4, 0), radius: 0.3)
            if muzzle.y > ground + 0.4 { break }
            down -= 0.1
        }
        return frame
    }

    /// Its pose, its left arm and everything of its boarding at the moment it is at, from its pose as it kneels.
    func sylvaraBoardingState(_ m: Mech, _ p0: Mech.Pose, from: float3?) -> (pose: Mech.Pose, boarding: MechBoarding, arm: SylvaraArm) {
        var b = MechBoarding()
        let u = m.embarkT
        let k = Mech.size
        let up = float3(0, 1, 0)
        let leaves = Game.sylvaraLeaves(m)
        b.canopy = leaves.canopy
        let bow = Game.ease(Game.phase(u, Mech.sylvaraBow)) * (1 - Game.ease(Game.phase(u, Mech.sylvaraStraighten)))
        var p = Game.sylvaraBowed(p0, m, bow)
        let fwd = Game.flat(p0.torso.transformDir(float3(0, 0, -1)))
        let left = normalize(cross(up, fwd))
        // The rifle out of the way.
        let aside = Game.ease(Game.phase(u, Mech.sylvaraRifle)) * (1 - Game.ease(Game.phase(u, Mech.sylvaraRifleBack)))
        if aside > 1e-4 { p.armR = Game.blendFrames(p.armR, sylvaraRifleAside(p, m), aside) }

        // Where the palm comes down: out in front of its left shoulder as it is bowed right over, on the ground; the
        // hand lying on along the way the arm reaches.
        let full = Game.sylvaraBowed(p0, m, 1)
        let shoulder = full.armL.translation
        var spot = float3(shoulder.x, 0, shoulder.z) + normalize(fwd * Mech.sylvaraReachOut + left * Mech.sylvaraReachLeft)
            * (Mech.sylvaraReachOut * k)
        spot.y = world.groundHeight(at: spot + float3(0, 4, 0), radius: 0.3)
        let low = spot + up * (0.03 * k)
        let out = Game.flat(low - shoulder)
        let lowHand = float4x4(columns: (float4(out, 0), float4(up, 0), float4(cross(out, up), 0), float4(low, 1)))
        // Where it brings it up to: level with the deck's tread, its open side against the deck's edge, across the chest.
        let tread = Game.sylvaraDeckFrame(p0, angle: Mech.sylvaraDeckOpen).transformPoint(Mech.sylvaraTread * k)
        let highWrist = p0.torso.transformPoint(float3(-0.16, 0, -0.585) * k)
        let highAt = float3(highWrist.x, tread.y - Mech.sylvaraStand.y * k, highWrist.z)
        let highHand = float4x4(columns: (p0.torso.columns.0, p0.torso.columns.1, p0.torso.columns.2, float4(highAt, 1)))
        // The hand's way: from the rifle down to the ground, up to the deck, back to the rifle.
        let rest = Game.sylvaraArm(p.armL)
        let reach = Game.ease(Game.phase(u, Mech.sylvaraReach))
        let lift = Game.ease(Game.phase(u, Mech.sylvaraLift))
        let back = Game.ease(Game.phase(u, Mech.sylvaraArmBack))
        var hand = Game.blendFrames(rest.hand, lowHand, reach)
        if lift > 0 {
            // Up first, then across: clear of its knee.
            var h = Game.blendFrames(lowHand, highHand, lift)
            let rise = Swift.min(1, lift * 1.6)
            h.columns.3.y = low.y + (highAt.y - low.y) * Game.ease(rise)
            hand = h
        }
        if back > 0 { hand = Game.blendFrames(hand, rest.hand, back) }
        // The arm to the hand: its elbow out to the side it is on steadying the rifle, hanging down as it reaches.
        let w = reach * (1 - back)
        let s0 = p.armL.translation, along = normalize(rest.hand.translation - s0)
        let restSide = normalize((rest.fore.translation - s0) - along * dot(rest.fore.translation - s0, along))
        let pole = normalize(restSide * (1 - w) + p.torso.transformDir(normalize(float3(-0.45, -1, 0.25))) * w)
        let solved = Game.sylvaraArmReaching(p.armL, to: hand.translation, pole: pole)
        var arm = rest
        p.armL = solved.upper
        arm.fore = solved.fore
        hand.columns.3 = float4(solved.wrist, 1)
        arm.hand = hand
        // Its fingers: closed round the rifle; flat open on the ground; up as a rail behind someone on the palm; closed
        // round the rifle again.
        let open = Game.ease(Game.phase(u, (0.06, 0.16)))
        let railed = Game.ease(Game.phase(u, Mech.sylvaraRailUp))
        let closed = Game.ease(Game.phase(u, (0.76, 0.86)))
        let curl = Mech.sylvaraGrip * (1 - open) + (Mech.sylvaraRail * railed * (1 - closed) + Mech.sylvaraGrip * closed) * open
        arm.fingers = Game.sylvaraFingers(hand, curl)
        b.hand = hand
        b.fingers = arm.fingers

        // The pilot: walking up to the fingertips, onto the palm, carried up, across onto the deck and in.
        b.bodyYaw = atan2(fwd.x, fwd.z)
        let standEye = Body.standEye
        let onPalm = hand.transformPoint(Mech.sylvaraStand * k)
        let lowStand = lowHand.transformPoint(Mech.sylvaraStand * k)
        let before = lowHand.transformPoint((Mech.sylvaraStand + float3(0.48, 0, 0)) * k)
        // Climbing out, they step off the palm's side, the one away from its knee, not back over its fingertips: that
        // would leave them beyond its reach (`spec.reach`), and Use would no longer climb straight back in.
        var off = before
        if m.leaving {
            let across = Game.flat(float3(lowHand.columns.2.x, 0, lowHand.columns.2.z))
            off = lowStand + (dot(across, fwd) >= 0 ? across : -across) * (Mech.sylvaraStepOff * k)
        }
        let seat = p.torso.transformPoint(m.spec.cockpit)
        if u < Mech.sylvaraStepOn.0 {
            var stand = off
            stand.y = world.groundHeight(at: stand + float3(0, 4, 0), radius: 0.3)
            let start = from ?? (stand + up * standEye)
            let t = Game.ease(Game.phase(u, Mech.sylvaraWalk))
            var eye = start + (stand + up * standEye - start) * t
            eye.y += 0.04 * sin(t * .pi * 6)
            b.eye = eye
            b.feet = eye - up * standEye
        } else if u < Mech.sylvaraStepOn.1 {
            // A stride over the open fingers and up onto the palm (or, going out, off its side).
            var from = off
            from.y = world.groundHeight(at: from + float3(0, 4, 0), radius: 0.3)
            let t = Game.ease(Game.phase(u, Mech.sylvaraStepOn))
            let feet = from + (lowStand - from) * t + up * (0.12 * k * sin(t * .pi))
            b.feet = feet
            b.eye = feet + up * standEye
        } else if u < Mech.sylvaraStepAcross.0 {
            b.feet = onPalm
            b.eye = onPalm + up * standEye
        } else if u < Mech.sylvaraDuckIn.0 {
            let t = Game.ease(Game.phase(u, Mech.sylvaraStepAcross))
            let onDeck = Game.sylvaraDeckFrame(p, angle: leaves.deck).transformPoint(Mech.sylvaraTread * k)
            let feet = onPalm + (onDeck - onPalm) * t + up * (0.05 * k * sin(t * .pi))
            b.feet = feet
            // Stooping under the canopy as they come.
            b.eye = feet + up * (standEye - 0.5 * t)
        } else if u < Mech.sylvaraDuckIn.1 {
            let t = Game.phase(u, Mech.sylvaraDuckIn)
            let onDeck = Game.sylvaraDeckFrame(p, angle: leaves.deck).transformPoint(Mech.sylvaraTread * k)
            let stooped = onDeck + up * (standEye - 0.5)
            b.eye = stooped + (seat - stooped) * Game.ease(t)
            if t < 0.35 { b.feet = onDeck + (seat - up * 0.9 - onDeck) * Game.ease(t / 0.35) * 0.3 }
        }
        return (p, b, arm)
    }
}

extension Presenter {
    /// SYLVARA's left forearm, hand and fingers, its cab's two leaves on their hinges (the canopy's glass not drawn for
    /// the one looking out through it) and the four rams that drive them (`MechBoardingSylvara.swift`).
    func addSylvaraCab(_ look: MechLook, _ m: Mech, _ p: Mech.Pose, _ put: (Model, float4x4) -> Void) {
        let k = Mech.size
        let arm = Game.boarding(m) ? game.sylvaraBoardingState(m, game.pose(of: m, boarding: false), from: nil).arm : Game.sylvaraArm(p.armL)
        addPiece(look, m, "fore_left", arm.fore, side: 1, put)
        addPiece(look, m, "hand_left", arm.hand, side: 1, put)
        if let finger = look.parts["finger_left"] { for f in arm.fingers { put(finger.model, finger.matrix(f)) } }
        guard look.parts["canopy"] != nil else { return }
        let leaves = Game.sylvaraLeaves(m)
        let canopy = Game.sylvaraCanopyFrame(p, angle: leaves.canopy)
        let deck = Game.sylvaraDeckFrame(p, angle: leaves.deck)
        addPiece(look, m, "canopy", canopy, put)
        // The inside: the grips and consoles' switches, which stay put, and the binnacle and pillar displays, which ride
        // up and out on the canopy.
        addPiece(look, m, "cockpit", p.torso, put)
        addPiece(look, m, "dash", canopy, put)
        if glassHidden != m.id { addPiece(look, m, "canopy_glass", canopy, put) }
        addPiece(look, m, "deck", deck, put)
        let up = p.torso.transformDir(float3(0, 1, 0))
        for (leaf, base, lugs, bodyName, rodName) in [(canopy, Mech.sylvaraCanopyRam, look.parts["canopy"]?.points, "ram_body", "ram_rod"),
                                                      (deck, Mech.sylvaraDeckRam, look.parts["deck"]?.points, "ram_body_s", "ram_rod_s")] {
            guard let lugs, let body = look.parts[bodyName], let rod = look.parts[rodName] else { continue }
            for (s, lug) in [(Float(1), lugs["lugR"]), (-1, lugs["lugL"])] {
                guard let lug else { continue }
                let a = p.torso.transformPoint(base * float3(s, 1, 1) * k), b = leaf.transformPoint(lug * k)
                put(body.model, body.matrix(Game.pointing(from: a, to: b, up: up)))
                put(rod.model, rod.matrix(Game.pointing(from: b, to: a, up: up)))
            }
        }
    }
}
