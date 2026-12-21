import Foundation
import simd

/// Climbing into GABRIEL, the cleric (`Docs/COCKPIT-ENTRY.md`, under GABRIEL; `Tools/build_mech_cleric.py`: `visor`,
/// `cab`, `hand_part`). Its cab is its helm, and its face is the visor: hinged along its chin, it swings out and down like
/// a drawbridge on two rams. Its right hand, which holds the spear, does the lifting:
///  - it kneels, turns to its pilot and plants its spear upright in the ground at its right, butt first, and lets go;
///  - it bows deep, and its open hand comes down round the pilot's waist and closes;
///  - it straightens as it lifts them up and across to its face, the visor coming down open in front of its chin;
///  - it holds them just past the visor's end, at its height, and lets go; they step onto it, duck and climb in;
///  - its hand goes back to the spear, takes it and lifts it as it stands; the visor swings up shut and latches.
/// All of it is `embarkT` (0 to 1 over its `spec.embarkTime`), so every machine sees the same moment of it. If its spear
/// is out (thrown or stuck), there is nothing to plant: its hand comes from its side and goes back to it.
///
/// The numbers of its parts are the built ones (`cleric_parts.json`: the torso's `hinge` and `ramR`/`ramL`, the visor's
/// `lugR`/`lugL`, the right forearm's `knuckle`, `tipJoint` and `thumb`), in the parts' units (times `Mech.size`).
extension Mech {
    /// GABRIEL's visor's hinge, along X under its chin, in the torso's frame; how far it opens (out and down, so that
    /// on a kneeling hull it lies about level).
    static let gabrielHinge = float3(0, 2.074, -0.428)
    static let gabrielVisorOpen: Float = 82 * .pi / 180
    /// The pilot's eyes in its seat (`SEAT_EYE`): at the window's middle, close behind the glass, so the window's frame
    /// is out past the edges of the view looking ahead (`--seat-views`).
    static let gabrielSeat = float3(0, 2.245, -0.39)
    /// The right fist's joints, in the forearm's frame: the wrist it bends at (to keep its grip upright round a pilot or
    /// a planted haft however steeply its forearm comes down), its fingers' knuckles, their middle joints, the thumb's
    /// root; how far each turns open; how far the wrist bends at most.
    static let gabrielWrist = float3(0, -1.08, 0)
    static let gabrielWristMost: Float = 1.3
    static let gabrielKnuckle = float3(0.12, -1.22, 0)
    static let gabrielTipJoint = float3(0.15, -1.4, 0)
    static let gabrielThumb = float3(-0.12, -1.2, -0.16)
    static let gabrielOpen: (fingers: Float, tips: Float, thumb: Float) = (1.2, 1.0, 0.9)
    /// Closed on a pilot, its fingers a little tighter than on the haft (a waist is narrower).
    static let gabrielSqueeze: Float = -0.18
    /// Letting them go, its fingers open only this far (wide, they'd swing up across the pilot's face).
    static let gabrielLetOut: Float = 0.45
    /// Where a held pilot's feet are set down in the torso's frame: level with the visor lying open, just past its end.
    static let gabrielSetDown = float3(0, 2.08, -0.8)
    /// Where on them it holds them, up from their feet (metres): round their hips, the fist (a metre deep) below their
    /// eyes.
    static let gabrielWaist: Float = 0.85
    /// On the visor lying open, where they step to, from its hinge along it (parts' units); and as they duck in, their
    /// eyes this far over its sill.
    static let gabrielOnVisor: Float = 0.2
    static let gabrielDuck: Float = 0.17
    /// The spear planted: out to its right from where the hand rests, and down till its butt is this far in the ground.
    static let gabrielPlantOut: Float = 1.0
    static let gabrielPlantSink: Float = 0.12
    /// Where it picks the pilot up from: ahead of its right shoulder as it bows, and in toward its middle by this much.
    static let gabrielPickAhead: Float = 0.8
    static let gabrielPickIn: Float = 0.2

    /// Bowing over to reach the ground: hull, hips, and down by this much of its legs.
    static let gabrielBowHull: Float = 0.62
    static let gabrielBowHips: Float = 0.28
    static let gabrielBowDrop: Float = 0.2

    // The moments of it, as fractions of `embarkT`.
    static let gabrielPlant: (Float, Float) = (0.02, 0.13)
    static let gabrielLetGo: (Float, Float) = (0.12, 0.17)
    static let gabrielBow: (Float, Float) = (0.1, 0.28)
    static let gabrielReach: (Float, Float) = (0.16, 0.3)
    static let gabrielWalk: (Float, Float) = (0.03, 0.29)
    static let gabrielGrip: (Float, Float) = (0.3, 0.35)
    static let gabrielLift: (Float, Float) = (0.36, 0.6)
    static let gabrielStraighten: (Float, Float) = (0.36, 0.56)
    static let gabrielVisorOpening: (Float, Float) = (0.34, 0.54)
    static let gabrielRelease: (Float, Float) = (0.6, 0.64)
    static let gabrielStepIn: (Float, Float) = (0.63, 0.79)
    static let gabrielBack: (Float, Float) = (0.65, 0.79)
    static let gabrielRetake: (Float, Float) = (0.79, 0.84)
    static let gabrielCarry: (Float, Float) = (0.84, 0.97)
    static let gabrielVisorClosing: (Float, Float) = (0.8, 0.93)
    static let gabrielTurn: Float = 0.8
    static let gabrielRise: Float = 0.84
    /// A hijacker, already up on it, is put straight in as it takes its spear back up (`Commandeer.swift`).
    static let gabrielHijack: Float = 0.92

    /// When, through climbing in, its hull starts to come round to where its pilot looks; when it stands up; from when its
    /// pilot is inside (its glass not drawn for them); where a hijacker starts. Each mech that climbs in by hand.
    var boardTurnAt: Float { isCleric ? Mech.gabrielTurn : Mech.boardTurn }
    var boardRiseAt: Float { isCleric ? Mech.gabrielRise : Mech.boardRise }
    var boardInsideAt: Float { isCleric ? Mech.gabrielStepIn.0 + 0.06 : Mech.boardStepIn.0 + 0.04 }
    var boardHijackAt: Float { isCleric ? Mech.gabrielHijack : 0.9 }
}

private func gEase(_ t: Float) -> Float { let c = saturate(t); return c * c * (3 - 2 * c) }
private func gPhase(_ u: Float, _ p: (Float, Float)) -> Float { saturate((u - p.0) / (p.1 - p.0)) }

extension Game {
    /// GABRIEL's visor's angle open: swinging down while its pilot comes up, shut again once they're in.
    static func gabrielVisorAngle(_ m: Mech) -> Float {
        guard boarding(m) else { return 0 }
        let u = m.embarkT
        return Mech.gabrielVisorOpen * gEase(gPhase(u, Mech.gabrielVisorOpening)) * (1 - gEase(gPhase(u, Mech.gabrielVisorClosing)))
    }

    /// The visor at its hinge, `angle` open (out and down about its chin).
    static func gabrielVisorFrame(_ p: Mech.Pose, angle: Float) -> float4x4 {
        p.torso * float4x4(translation: Mech.gabrielHinge * Mech.size) * float4x4(rotationX: -angle)
    }

    /// GABRIEL's helm as its pilot sees it from the seat, kept square round their eye. Its window is a slit and their eye
    /// is close behind it, so the helm moving against the eye moves its frame across the view a long way: with the shield
    /// up the torso turns into its guard and leans behind it (`clericUpperBody`, `guardTurn`, `guardLean`) while the
    /// view stays on the aim, and the brace drops the hips, which the eye follows a little of (`mechFeel`), so the
    /// visor's sill rose over the view and jumped with every step. For them the helm is turned back by the guard about
    /// the seat's eye, and moved with the eye (`eye`, where the view is from) as it rides the steps: steady round them,
    /// the world moving past. (From outside nobody sees the helm's inside, and it is drawn as posed.)
    static func gabrielSeatTorso(_ p: Mech.Pose, _ m: Mech, eye: float3?) -> float4x4 {
        var t = p.torso
        let seat = t.transformPoint(m.spec.cockpit)
        let g = m.guardEase
        if g > 0 {
            let unturn = simd_quatf(angle: Mech.guardTurn * g, axis: float3(0, 1, 0))
            let right = normalize(unturn.act(t.transformDir(float3(1, 0, 0))))
            let back = float4x4(simd_quatf(angle: Mech.guardLean * g, axis: right) * unturn)
            t = float4x4(translation: seat) * back * float4x4(translation: -seat) * t
        }
        if let eye, length(eye - seat) < Mech.size * 0.5 { t = float4x4(translation: eye - seat) * t }
        return t
    }

    /// The right fist's palm at the wrist, bent by `wrist`, from its forearm.
    static func gabrielPalm(_ fore: float4x4, wrist: Float) -> float4x4 {
        fore * float4x4(translation: Mech.gabrielWrist * Mech.size) * float4x4(rotationX: wrist)
    }

    /// The right fist's palm, then its fingers, their tips and its thumb at their joints, `open` (0 shut round the haft,
    /// 1 wide; less than 0 tighter), from its forearm and how far its wrist is bent.
    static func gabrielFingers(_ fore: float4x4, wrist: Float, open: Float) -> [float4x4] {
        let k = Mech.size, o = Mech.gabrielOpen
        let tight = Swift.min(open, 0)
        let palm = gabrielPalm(fore, wrist: wrist)
        let base = palm * float4x4(translation: (Mech.gabrielKnuckle - Mech.gabrielWrist) * k) * float4x4(rotationZ: o.fingers * open)
        let tipTurn = o.tips * Swift.max(open, 0) + tight
        let tips = base * float4x4(translation: (Mech.gabrielTipJoint - Mech.gabrielKnuckle) * k) * float4x4(rotationZ: tipTurn)
        let thumb = palm * float4x4(translation: (Mech.gabrielThumb - Mech.gabrielWrist) * k) * float4x4(rotationZ: -o.thumb * open)
        return [palm, base, tips, thumb]
    }

    /// Bowed over by `t` (0 to 1) from how it kneels: further down, hips and hull tipped forward, its legs to its feet (its
    /// spear, shield, cape and tabard with them: `movedPose`).
    static func gabrielBowed(_ p: Mech.Pose, _ m: Mech, _ t: Float, ground: (float3) -> Float) -> Mech.Pose {
        guard t > 1e-4 else { return p }
        let up = float3(0, 1, 0), fwd = gabrielFlatForward(p)
        let axis = normalize(cross(up, fwd))
        var out = movedPose(p, m, shift: -up * (Mech.gabrielBowDrop * m.spec.hipHeight * t),
                            hips: simd_quatf(angle: Mech.gabrielBowHips * t, axis: axis),
                            hull: simd_quatf(angle: Mech.gabrielBowHull * t, axis: axis), droop: (0, 0))
        clericShieldDown(&out, m, from: p, ground: ground)
        return out
    }

    /// The flat way its hull faces.
    static func gabrielFlatForward(_ p: Mech.Pose) -> float3 {
        var f = p.torso.transformDir(float3(0, 0, -1))
        f.y = 0
        return length(f) > 1e-4 ? normalize(f) : float3(0, 0, -1)
    }

    /// Its right arm put to hold something at `grip` (in the world) along `handle` (the fist's own z: up a planted haft, up
    /// a pilot's body), the elbow out to its right and back: the upper arm's frame, the forearm's, and how far the wrist
    /// bends so that the fist's z is along `handle` however the forearm comes down to it. (Without the wrist, a fist
    /// round something upright needs its forearm level, and GABRIEL's elbow can't come within five metres of the ground.)
    static func gabrielArm(_ p: Mech.Pose, _ m: Mech, grip g: float3, handle: float3) -> (upper: float4x4, fore: float4x4, wrist: Float) {
        let k = Mech.size
        let t = normalize(handle)
        let right = normalize(p.torso.transformDir(float3(1, 0, 0))), back = normalize(p.torso.transformDir(float3(0, 0, 1)))
        // (The elbow out to its right and a little forward: a pilot held in front of its face has the forearm come in
        // from their side, not between them and the visor.)
        let pole = normalize(right * 0.85 - back * 0.35 + float3(0, 0.3, 0))
        let s = p.torso.transformPoint(m.spec.shoulder)
        let a = Mech.clericUpperArm * k
        let wristAt = Mech.gabrielWrist * k
        let palmLength = (Mech.clericForearm + Mech.gabrielWrist.y) * k
        var w: Float = 0
        var elbow = s
        var fore = float4x4.identity
        for _ in 0..<4 {
            // Where the grip is in the forearm's frame with the wrist bent by w (on its plane, square to its x).
            let gl = wristAt + float3(0, -palmLength * cos(w), -palmLength * sin(w))
            let lower = length(gl)
            // The elbow: from the shoulder and the grip, out toward the pole.
            let d = g - s
            let dl = simd_clamp(length(d), abs(a - lower) + 1e-3, a + lower - 1e-3)
            let dn = normalize(d)
            let cosA = simd_clamp((a * a + dl * dl - lower * lower) / (2 * a * dl), -1, 1)
            var side = pole - dn * dot(pole, dn)
            side = length(side) > 1e-4 ? normalize(side) : right
            elbow = s + dn * (a * cosA) + side * (a * (1 - cosA * cosA).squareRoot())
            let toGrip = normalize(g - elbow)
            // The forearm's x square to it and to the handle; its -y the way to the grip turned back by the bend.
            var x = cross(t, toGrip)
            x = length(x) > 1e-3 ? normalize(x) : right
            let beta = atan2(-gl.z, -gl.y)
            let e1 = -toGrip, e2 = cross(x, e1)
            let y = e1 * cos(beta) - e2 * sin(beta)
            let z = cross(x, y)
            fore = float4x4(columns: (float4(x, 0), float4(y, 0), float4(z, 0), float4(elbow, 1)))
            w = simd_clamp(atan2(-dot(t, y), dot(t, z)), -Mech.gabrielWristMost, Mech.gabrielWristMost)
        }
        let upper = Mech.bone(from: s, to: elbow, right: cross(normalize(s - elbow), pole) * -1)
        return (upper, fore, w)
    }

    /// The fist's frame where it grips (the spear's frame, when it holds it), from its forearm and its wrist's bend.
    static func gabrielFist(_ fore: float4x4, wrist: Float = 0) -> float4x4 {
        gabrielPalm(fore, wrist: wrist) * float4x4(translation: float3(0, -(Mech.clericForearm + Mech.gabrielWrist.y) * Mech.size, 0))
    }

    /// Its pose and everything of its boarding at the moment it is at, from its pose as it kneels (`p0`). `from`: where
    /// the pilot's eyes were as they began (nil: they start where its hand comes down).
    func gabrielBoardingState(_ m: Mech, _ p0: Mech.Pose, from: float3?) -> (pose: Mech.Pose, boarding: MechBoarding) {
        var b = MechBoarding()
        let u = m.embarkT
        let k = Mech.size
        let up = float3(0, 1, 0)
        let down = -up
        b.canopy = Game.gabrielVisorAngle(m)
        let holding = m.spear.phase == .hand
        let mechFloor: (float3) -> Float = { [unowned self] q in self.mechGround(float3(q.x, m.pos.y, q.z)) }
        let bow = gEase(gPhase(u, Mech.gabrielBow)) * (1 - gEase(gPhase(u, Mech.gabrielStraighten)))
        var p = Game.gabrielBowed(p0, m, bow, ground: mechFloor)
        let fwd = Game.gabrielFlatForward(p0)
        let right = cross(fwd, up)
        func ground(_ q: float3) -> Float { world.groundHeight(at: float3(q.x, q.y + 4, q.z), radius: 0.3) }

        // Where its hand rests (as it kneels, holding its spear), and the spear planted: out to its right from there,
        // upright, its butt in the ground. Found on the kneeling pose, so it stands in one place however it bows.
        let rest = Game.gabrielFist(p0.fore[0])
        var plantAt = rest.translation + right * (Mech.gabrielPlantOut * k)
        plantAt.y = ground(plantAt) + (Mech.spearButt - Mech.gabrielPlantSink) * k
        let plantArm = Game.gabrielArm(p0, m, grip: plantAt, handle: down)
        let planted = Game.gabrielFist(plantArm.fore, wrist: plantArm.wrist)
        // Where its hand comes down round the pilot: ahead of its right shoulder as it is bowed, at their waist, the forearm
        // coming down to them steeply and the wrist bent.
        let full = Game.gabrielBowed(p0, m, 1, ground: mechFloor)
        let shoulder = full.torso.transformPoint(m.spec.shoulder)
        var spot = float3(shoulder.x, 0, shoulder.z) + fwd * (Mech.gabrielPickAhead * k) - right * (Mech.gabrielPickIn * k)
        spot.y = ground(spot)
        let pickup = spot + up * Mech.gabrielWaist
        // Where it holds them to step in: their feet just past the visor's end, at its height.
        let setDown = p.torso.transformPoint(Mech.gabrielSetDown * k) + up * Mech.gabrielWaist
        let home = holding ? planted.translation : rest.translation

        // The hand: from its side down to plant the spear; to the pilot, over in an arc; up with them to the visor; back
        // to the spear (in an arc again), and up with it to its side.
        func arc(_ a: float3, _ c: float3, _ t: Float, lift: Float) -> float3 {
            let along: float3 = a + (c - a) * t
            let h: Float = lift * sin(t * .pi)
            return along + up * h
        }
        var grip: float3?
        var hold: Float = 0 // How far the arm is on what's worked out here, from its pose's own (at its side).
        if u < Mech.gabrielPlant.1 {
            let t = gEase(gPhase(u, Mech.gabrielPlant))
            grip = holding ? rest.translation + (plantAt - rest.translation) * t : rest.translation
            hold = holding ? t : 0
        } else if u < Mech.gabrielReach.0 {
            grip = home
            hold = 1
        } else if u < Mech.gabrielLift.0 {
            grip = arc(home, pickup, gEase(gPhase(u, Mech.gabrielReach)), lift: 2.5)
            hold = holding ? 1 : gEase(gPhase(u, Mech.gabrielReach) * 2)
        } else if u < Mech.gabrielBack.0 {
            // Up first, then across to the visor as it nears it.
            let lift = gEase(gPhase(u, Mech.gabrielLift))
            let flat: Float = lift * lift
            let d: float3 = setDown - pickup
            grip = pickup + float3(d.x * flat, d.y * lift, d.z * flat)
            hold = 1
        } else if u < Mech.gabrielCarry.0 {
            // (Pulled back out from in front of the visor first, then over to the spear.)
            let t = gEase(gPhase(u, Mech.gabrielBack))
            let out: Float = 0.4 * k * sin(Swift.min(t * 2, 1) * .pi / 2)
            grip = arc(setDown + fwd * out, home, t, lift: 1.5)
            hold = 1
        } else {
            let t = gEase(gPhase(u, Mech.gabrielCarry))
            grip = home
            hold = 1 - t
        }
        var wrist: Float = 0
        if let g = grip, hold > 1e-4 {
            let arm = Game.gabrielArm(p, m, grip: g, handle: down)
            p.armR = Game.blendFrames(p.armR, arm.upper, hold)
            p.fore[0] = Game.blendFrames(p.fore[0], arm.fore, hold)
            wrist = arm.wrist * hold
        }
        let fist = Game.gabrielFist(p.fore[0], wrist: wrist)
        // The spear: in the hand, until it lets go of it planted; and from when it takes it again.
        if holding {
            p.spear = u >= Mech.gabrielLetGo.0 && u < Mech.gabrielRetake.1 ? planted : fist
        }
        // Its fingers: shut round the haft; open to let go of it; shut round the pilot's waist; open to let them go; shut
        // round the haft again (or, with no spear, shut at its side).
        var open: Float = 0
        if u < Mech.gabrielGrip.1 {
            let opening = holding ? gEase(gPhase(u, Mech.gabrielLetGo)) : gEase(gPhase(u, Mech.gabrielReach))
            open = opening * (1 - gEase(gPhase(u, Mech.gabrielGrip))) + Mech.gabrielSqueeze * gEase(gPhase(u, Mech.gabrielGrip))
        } else if u < Mech.gabrielRelease.0 {
            open = Mech.gabrielSqueeze
        } else {
            let release = gEase(gPhase(u, Mech.gabrielRelease))
            open = Mech.gabrielSqueeze + (Mech.gabrielLetOut - Mech.gabrielSqueeze) * release
            open *= 1 - gEase(gPhase(u, holding ? Mech.gabrielRetake : Mech.gabrielCarry))
        }
        b.fingers = Game.gabrielFingers(p.fore[0], wrist: wrist, open: open)
        b.hand = fist
        b.pulley = nil

        // The pilot: walking to where its hand comes down, held in it, set before the visor, onto it, ducking in and
        // down into the seat. Facing the hull while it has them.
        let standEye = Body.standEye
        b.bodyYaw = atan2(fwd.x, fwd.z)
        if u < Mech.gabrielGrip.0 {
            let start = from ?? (spot + up * standEye)
            let t = gEase(gPhase(u, Mech.gabrielWalk))
            let end: float3 = spot + up * standEye
            var eye: float3 = start + (end - start) * t
            eye.y += 0.04 * sin(t * .pi * 6)
            b.eye = eye
            b.feet = eye - up * standEye
        } else if u < Mech.gabrielStepIn.0 {
            let feet = fist.translation - up * Mech.gabrielWaist
            b.feet = feet
            b.eye = feet + up * standEye
        } else if u < Mech.gabrielStepIn.1 {
            let t = gPhase(u, Mech.gabrielStepIn)
            // From where the hand let them go, a stride onto the visor lying open, then down and in over its sill (low:
            // the opening is under a metre high), and into the seat.
            let letGo = setDown - up * Mech.gabrielWaist + up * standEye
            let visor = Game.gabrielVisorFrame(p, angle: b.canopy)
            let onIt = visor.transformPoint(float3(0, Mech.gabrielOnVisor, 0.02) * k) + up * standEye
            let sill = p.torso.transformPoint((Mech.gabrielHinge + float3(0, Mech.gabrielDuck, 0.04)) * k)
            let seat = p.torso.transformPoint(m.spec.cockpit)
            if t < 0.35 {
                let s = gEase(t / 0.35)
                b.eye = letGo + (onIt - letGo) * s + up * (0.15 * sin(s * .pi))
                b.feet = b.eye.map { $0 - up * standEye }
            } else if t < 0.7 {
                b.eye = onIt + (sill - onIt) * gEase((t - 0.35) / 0.35)
            } else {
                b.eye = sill + (seat - sill) * gEase((t - 0.7) / 0.3)
            }
        }
        return (p, b)
    }
}

extension Presenter {
    /// GABRIEL's cab and boarding gear (`MechBoardingCleric.swift`): the visor on its chin hinge and its window (not drawn
    /// for the one looking out through it), the two rams that swing it, and its right fist's fingers and thumb, shut or
    /// open.
    func addGabrielCab(_ look: MechLook, _ m: Mech, _ p: Mech.Pose, eye: float3, _ put: (Model, float4x4) -> Void) {
        guard let visorPart = look.parts["visor"] else { return }
        let k = Mech.size
        let boarding = Game.boarding(m) ? game.boardingState(m, game.pose(of: m, boarding: false)).boarding : nil
        // Seen from the seat, steady round the pilot's eye whatever the shield and the steps do (`gabrielSeatTorso`).
        var helm = p
        if glassHidden == m.id { helm.torso = Game.gabrielSeatTorso(p, m, eye: boarding == nil ? eye : nil) }
        let visor = Game.gabrielVisorFrame(helm, angle: Game.gabrielVisorAngle(m))
        addPiece(look, m, "visor", visor, put)
        // The saddle, the grips and the instruments (`Tools/build_mech_cleric.py`, `cockpit`), fixed in the helm.
        addPiece(look, m, "cockpit", helm.torso, put)
        if glassHidden != m.id { addPiece(look, m, "visor_glass", visor, put) }
        if let base = look.parts["torso"]?.points, let body = look.parts["ram_body"], let rod = look.parts["ram_rod"] {
            let lugs = visorPart.points
            let up = helm.torso.transformDir(float3(0, 1, 0))
            for key in ["R", "L"] {
                guard let b0 = base["ram" + key], let lug = lugs["lug" + key] else { continue }
                let a = helm.torso.transformPoint(b0 * k), b = visor.transformPoint(lug * k)
                put(body.model, body.matrix(Game.pointing(from: a, to: b, up: up)))
                put(rod.model, rod.matrix(Game.pointing(from: b, to: a, up: up)))
            }
        }
        let fingers = boarding?.fingers ?? Game.gabrielFingers(p.fore[0], wrist: 0, open: 0)
        for (name, frame) in zip(["hand_r", "fingers_r", "fingertips_r", "thumb_r"], fingers) { addPiece(look, m, name, frame, put) }
    }
}

extension Game {
    /// GABRIEL's shield as it kneels (or bows, or falls): stood on its point on the ground at its left, where it stood
    /// beside it (`from`'s shield's point), and tipped out about that point as far as its arm needs to keep hold of the
    /// handle from its lowered shoulder; the left arm put to it. (Carried down with the hull, the shield, taller than the
    /// kneel is deep, would go into the ground.)
    static func clericShieldDown(_ p: inout Mech.Pose, _ m: Mech, from: Mech.Pose, ground: (float3) -> Float) {
        guard m.isCleric, m.bubbleOut <= 0, m.guardEase <= 0 else { return }
        let k = Mech.size
        let a = Mech.clericUpperArm * k, f = Mech.clericForearm * k
        let shoulder = p.torso.transformPoint(float3(-m.spec.shoulder.x, m.spec.shoulder.y, m.spec.shoulder.z))
        let pointLocal = float3(0, -Mech.shieldHandle, -0.51) * k
        let point0 = from.shield.transformPoint(pointLocal)
        var at = point0
        at.y = ground(point0) + Mech.shieldClear * k
        let stood = float4x4(translation: at - point0) * from.shield
        var out = p.torso.transformDir(float3(0, 0, 1))
        out.y = 0
        out = length(out) > 1e-4 ? normalize(out) : float3(0, 0, 1)
        func tipped(_ phi: Float) -> (shield: float4x4, elbow: float3) {
            let s = float4x4(translation: at) * float4x4(simd_quatf(angle: phi, axis: out)) * float4x4(translation: -at) * stood
            return (s, s.translation - normalize(s.transformDir(float3(1, 0, 0))) * f)
        }
        // How far to tip it: where the elbow is an upper arm's length from the shoulder, or as near as it comes.
        var best: (miss: Float, phi: Float) = (.infinity, 0)
        for i in 0...28 {
            let phi = Float(i) * 0.05
            let miss = abs(length(tipped(phi).elbow - shoulder) - a)
            if miss < best.miss { best = (miss, phi) }
        }
        var lo = Swift.max(0, best.phi - 0.05), hi = Swift.min(1.4, best.phi + 0.05)
        for _ in 0..<8 {
            let l = lo + (hi - lo) / 3, h = hi - (hi - lo) / 3
            if abs(length(tipped(l).elbow - shoulder) - a) < abs(length(tipped(h).elbow - shoulder) - a) { hi = h } else { lo = l }
        }
        var (shield, elbow) = tipped((lo + hi) / 2)
        // Where the arm can't quite meet it, the shield comes to the hand (lifted off its point, never into the ground).
        let reached = shoulder + normalize(elbow - shoulder) * a
        shield = float4x4(translation: reached - elbow) * shield
        let low = shield.transformPoint(pointLocal)
        let under = ground(low) + Mech.shieldClear * k - low.y
        if under > 0 { shield = float4x4(translation: float3(0, under, 0)) * shield }
        elbow = shield.translation - normalize(shield.transformDir(float3(1, 0, 0))) * f
        p.shield = shield
        p.fore[1] = Mech.shieldForearm(shield, fore: f)
        p.armL = Mech.bone(from: shoulder, to: elbow, right: p.armL.transformDir(float3(1, 0, 0)))
    }
}
