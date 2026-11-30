import Foundation
import simd

// How the knife looks (`Knife.swift` for what it does): in the off hand, in first person and on everyone else.
//
// A slash is a path for the off hand's wrist through "aim space" (from the eye: x right, y up, z back, so -z is where the
// view looks), with how far the forearm is rolled at each key. The elbow hangs down and out to the left, the shoulder
// stays where it is (in first person too, so the upper arm never swings up in front of the eye), and the hand is always
// turned straight on its forearm, the knife closed in the fist, so the wrist never kinks. A straight wrist leaves only
// the forearm's roll to choose: the blade comes out of the thumb side of the fist, square across the forearm but for the
// slant a grip has across the palm, its edge on the fingers' side. Rolled 0 the thumb is up and the blade stands up out
// of the fist; positive rolls turn the palm down (pronation), negative turn it up. The forehand goes across from the left
// with the palm turning up, so the blade trails up and to the left of the fist; the backhand comes back with it turning
// down, the blade trailing to the right. The chest turns into each cut, leans in and dips at the knees as the blade comes
// through, the head turned back to keep looking where the aim is, and the gun dips down out of the way in the right hand.

/// One moment of a slash, as the arm, the body and the gun show it.
struct SlashFrame {
    /// How far the off hand has gone from the gun into the knife's hold, 0 to 1.
    var weight: Float = 0
    /// The knife is in the hand to be drawn.
    var knifeShown = false
    /// The wrist, in aim space, and the forearm's roll (radians, positive turning the palm down).
    var wrist = float3.zero
    var roll: Float = 0
    /// The chest turned into the cut (radians about the vertical, positive turning left), the lean in and the dip at the
    /// knees as the blade comes through.
    var twist: Float = 0
    var lean: Float = 0
    var dip: Float = 0
    /// How far the gun is down out of the way, 0 to 1.
    var gunDip: Float = 0
}

/// A key of a slash: where it has got to through the sweep (0 the wind-up, 1 the follow-through), the wrist in aim space,
/// the forearm's roll in degrees, and the chest's turn in radians.
struct SlashKey {
    var u: Float
    var wrist: float3
    var roll: Float
    var twist: Float
}

/// How the off hand holds the knife: the fist's shape, where the middle of the grip is from the wrist (along the hand and
/// out of the palm), and how far the blade leans from the knuckle line toward the fingers' way (the grip's slant across
/// the palm).
struct KnifeHold {
    var shape: WeaponDef.HandShape
    var reach: Float
    var depth: Float
    var slant: Float
}

enum KnifeSlash {
    // Seen from outside, in aim space from the eye: the forehand from up by the left of the face across the chest to the
    // right hip, the backhand back across and up; the knife comes from and goes back to the left hip.
    static var forehand: [SlashKey] = [
        SlashKey(u: 0, wrist: float3(-0.30, -0.08, -0.26), roll: -30, twist: 0.25),
        SlashKey(u: 0.45, wrist: float3(-0.04, -0.20, -0.42), roll: -42, twist: -0.1),
        SlashKey(u: 1, wrist: float3(0.20, -0.32, -0.30), roll: -58, twist: -0.3),
    ]
    static var backhand: [SlashKey] = [
        SlashKey(u: 0, wrist: float3(0.20, -0.32, -0.30), roll: -5, twist: -0.3),
        SlashKey(u: 0.45, wrist: float3(-0.04, -0.16, -0.44), roll: 18, twist: -0.05),
        SlashKey(u: 1, wrist: float3(-0.30, -0.06, -0.26), roll: 35, twist: 0.25),
    ]
    static var stow = SlashKey(u: 0, wrist: float3(-0.22, -0.62, -0.10), roll: -20, twist: 0)

    // In first person, in view space: the hand comes in from the left, the forearm up from an elbow below the picture,
    // and sweeps across the lower middle past the crosshair; the stow point is out of sight.
    static var viewForehand: [SlashKey] = [
        SlashKey(u: 0, wrist: float3(-0.24, -0.09, -0.40), roll: -30, twist: 0),
        SlashKey(u: 0.45, wrist: float3(0.0, -0.12, -0.48), roll: -42, twist: 0),
        SlashKey(u: 1, wrist: float3(0.20, -0.18, -0.44), roll: -58, twist: 0),
    ]
    static var viewBackhand: [SlashKey] = [
        SlashKey(u: 0, wrist: float3(0.20, -0.18, -0.44), roll: -5, twist: 0),
        SlashKey(u: 0.45, wrist: float3(-0.02, -0.10, -0.50), roll: 18, twist: 0),
        SlashKey(u: 1, wrist: float3(-0.24, -0.04, -0.42), roll: 35, twist: 0),
    ]
    static var viewStow = SlashKey(u: 0, wrist: float3(-0.14, -0.50, -0.26), roll: -20, twist: 0)

    // With nothing but the knife it is held ready, and a fresh slash starts from there and comes back to it rather than
    // from and to the hip: out in front of the left shoulder at chest height, the blade standing up out of the fist and
    // leaning a little in; in first person, low and left of the middle of the view. The other hand is up on guard, a
    // fist by the right of the chin and close in (the forehand's follow-through passes under and in front of it; in
    // first person it is down out of sight), and the chest is turned a little, the knife's side forward.
    static var ready = SlashKey(u: 0, wrist: float3(-0.22, -0.42, -0.40), roll: 10, twist: 0)
    static var viewReady = SlashKey(u: 0, wrist: float3(-0.17, -0.22, -0.54), roll: 15, twist: 0)
    static var guardFist = float3(0.13, -0.24, -0.16)
    static var guardPole = float3(0.5, -1, 0.3)
    static var viewGuard = float3(0.26, -0.8, 0.05)
    static var knifeBlade: Float = -0.2
    /// The empty fist on guard: closed tight, the thumb across the first two fingers.
    static var guardShape = WeaponDef.HandShape(index: float3(80, 95, 55), fingers: float3(86, 100, 60),
                                                thumb: (float3(0.45, 0.1, 0.89), float3(0.35, -0.7, 0.62), float3(0.0, -0.98, 0.2)),
                                                reach: 0.092, depth: 0.022)
    /// Which way the elbow hangs, in aim space: down, out to the left and a little back.
    static var elbowPole = float3(-0.35, -1, 0.15)

    /// The fist round the grip: all four fingers closed round it, the thumb wrapped across the index and middle fingers.
    static var hold = KnifeHold(
        shape: WeaponDef.HandShape(index: float3(48, 62, 40), fingers: float3(54, 70, 44),
                                   thumb: (float3(0.45, 0.1, 0.89), float3(0.35, -0.7, 0.62), float3(0.0, -0.98, 0.2)),
                                   reach: 0.092, depth: 0.022),
        reach: 0.092, depth: 0.022, slant: 0.35)

    /// The gun, out of the way: in first person, its grip this much down, right and back (view space), and its muzzle
    /// this much down, rolled and turned; seen from outside, lowered (body space: forward, up, right) and tipped down.
    static var viewGunDip = float3(0.03, -0.07, 0.03)
    static var viewGunTurn = float3(-0.35, 0.45, 0.08)
    static var bodyGunDip = float3(-0.06, -0.18, 0.06)
    static var bodyGunTilt: Float = 0.6

    /// Where a slash has got to: as the body shows it, or (`view`) as the first-person arms do. `ready` is for someone
    /// with only the knife: it is in hand, held ready, between slashes too.
    static func frame(_ m: MeleeState, view: Bool = false, ready: Bool = false, draw: Float = 1) -> SlashFrame {
        var f = SlashFrame()
        let rest = view ? viewReady : self.ready
        guard m.active else {
            guard ready else { return f }
            // Drawn: up from the hip into the hand's ready hold, the blade turning up as it comes.
            let k = smoothstep(0, 1, draw)
            let key = draw < 1 ? mix(view ? viewStow : stow, rest, k) : rest
            f.weight = draw < 1 ? smoothstep(0, 0.35, draw) : 1
            f.knifeShown = draw > 0.25
            f.wrist = key.wrist
            f.roll = key.roll * .pi / 180
            f.twist = key.twist
            return f
        }
        let fore = view ? viewForehand : forehand, back = view ? viewBackhand : backhand
        let stow = ready ? rest : view ? viewStow : self.stow
        let keys = m.backhand ? back : fore
        let t = m.t
        var key: SlashKey
        if t < m.sweepStart {
            // Into the wind-up: fresh, up from the hip with the knife; chained, from where the slash before ended.
            let from = m.chained ? (m.backhand ? fore[fore.count - 1] : back[back.count - 1]) : stow
            let k = smoothstep(m.chained ? 0 : m.sweepStart * 0.35, m.sweepStart, t)
            key = mix(from, keys[0], k)
            f.weight = m.chained ? 1 : smoothstep(0, m.sweepStart * 0.45, t)
            f.knifeShown = m.chained || t > m.sweepStart * 0.4
        } else if t < m.chainTime {
            // The sweep, quickest through the middle, then the follow-through held a moment.
            let x = saturate((t - m.sweepStart) / Knife.sweepTime)
            key = sample(keys, x * x * (3 - 2 * x))
            f.weight = 1
            f.knifeShown = true
        } else {
            // Down to the hip and away, the hand going back to the gun.
            let k = saturate((t - m.chainTime) / Knife.stowTime)
            key = mix(keys[keys.count - 1], stow, smoothstep(0, 0.5, k))
            f.weight = 1 - smoothstep(0.45, 1, k)
            f.knifeShown = k < 0.5
        }
        f.wrist = key.wrist
        f.roll = key.roll * .pi / 180
        f.twist = key.twist * f.weight
        // The body puts its weight into it as the blade comes through.
        let bump = exp(-pow((t - m.strikeTime) / 0.07, 2))
        f.lean = 0.07 * bump
        f.dip = 0.035 * bump
        let down = m.chained ? 1 : smoothstep(0, 0.06, t)
        f.gunDip = down * (1 - smoothstep(m.chainTime + Knife.stowTime * 0.3, m.duration, t))
        if ready {
            // Never put away: there is no gun to go back to.
            f.weight = 1
            f.knifeShown = true
            f.twist = key.twist
            f.gunDip = 0
        }
        return f
    }

    private static func mix(_ a: SlashKey, _ b: SlashKey, _ k: Float) -> SlashKey {
        SlashKey(u: a.u, wrist: simd_mix(a.wrist, b.wrist, float3(repeating: k)), roll: lerp(a.roll, b.roll, k), twist: lerp(a.twist, b.twist, k))
    }

    /// The keys at `u`: the wrist along a smooth curve through them, the rest blended between the two either side.
    private static func sample(_ keys: [SlashKey], _ u: Float) -> SlashKey {
        guard keys.count > 1 else { return keys[0] }
        var i = 0
        while i < keys.count - 2 && u > keys[i + 1].u { i += 1 }
        let a = keys[i], b = keys[i + 1]
        let k = saturate((u - a.u) / Swift.max(b.u - a.u, 1e-4))
        var out = mix(a, b, k)
        // Catmull-Rom through the wrists.
        let p0 = i > 0 ? keys[i - 1].wrist : a.wrist * 2 - b.wrist
        let p3 = i + 2 < keys.count ? keys[i + 2].wrist : b.wrist * 2 - a.wrist
        let k2 = k * k, k3 = k2 * k
        let c0: Float = -0.5 * k3 + k2 - 0.5 * k
        let c1: Float = 1.5 * k3 - 2.5 * k2 + 1
        let c2: Float = -1.5 * k3 + 2 * k2 + 0.5 * k
        let c3: Float = 0.5 * k3 - 0.5 * k2
        out.wrist = p0 * c0 + a.wrist * c1 + b.wrist * c2 + p3 * c3
        return out
    }
}

/// What the presenter keeps for drawing the knife: its model, the middle of its grip in the model, the fist's finger
/// turns, and the joints of the off arm that a slash moves.
struct KnifeKit {
    let model: Model
    let grip: float3
    let fist: [(joint: Int, q: simd_quatf)]
    let arm: [Int]
    /// The other hand's fist, on guard while the knife is all there is.
    let guardFist: [(joint: Int, q: simd_quatf)]

    /// Where the grip is in the model, as `Tools/build_knife.py` measured it.
    static func gripPoint() -> float3 {
        let file = AssetPath.root.appendingPathComponent("models/\(Knife.model).json")
        guard let data = try? Data(contentsOf: file), let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let g = json["grip"] as? [NSNumber], g.count == 3 else { return float3(-0.0733, 0.036, 0) }
        return float3(g[0].floatValue, g[1].floatValue, g[2].floatValue)
    }
}

extension Presenter {
    /// Someone's knife, in the finish they put on it in the locker (kept where a grenade's would be).
    func knifeModel(_ s: Soldier) -> Model {
        let id = s.weaponSkins[WeaponSkin.knifeKind.rawValue]
        guard id != 0, let skin = WeaponSkin.skin(id) else { return knifeKit.model }
        return renderer.models.model(Knife.model, skin: skin.folder)
    }

    func makeKnifeKit() -> KnifeKit {
        let fist = closedHand("Left", shape: KnifeSlash.hold.shape)
        let arm = [rig.lArm, rig.lFore, rig.lHand] + fist.map(\.joint)
        return KnifeKit(model: renderer.models.model(Knife.model), grip: KnifeKit.gripPoint(), fist: fist, arm: arm,
                        guardFist: closedHand("Right", shape: KnifeSlash.guardShape))
    }

    /// With only the knife, the right hand: a fist at `wrist` (aim space, through `aim`), the forearm straight into it
    /// and the thumb up, the elbow toward `pole`.
    func guardArm(wrist: float3, pole: float3, aim: float4x4, pose: inout Pose, globals g: inout [float4x4]) {
        let a = rig
        a.solveTwoBone(upper: a.rArm, lower: a.rFore, end: a.rHand, target: aim.transformPoint(wrist), pole: aim.transformDir(pole),
                       pose: &pose, globals: &g)
        let along = normalize(g[a.rHand].translation - g[a.rFore].translation)
        let upAim = aim.transformDir(float3(0, 1, 0))
        var up = upAim - along * dot(upAim, along)
        if length_squared(up) < 1e-6 {
            let back = aim.transformDir(float3(0, 0, 1))
            up = back - along * dot(back, along)
        }
        let knuckles = normalize(up)
        let straight = a.straightForearm(hand: a.rHand, middle: a.rMiddle, index: a.rIndex, pinky: a.rPinky, fingers: along, thumbSide: knuckles)
        let fix = simd_quatf(from: straight, to: along)
        a.orientHand(hand: a.rHand, middle: a.rMiddle, index: a.rIndex, pinky: a.rPinky, fingers: fix.act(along), thumbSide: fix.act(knuckles),
                     pose: &pose, globals: &g)
        for finger in knifeKit.guardFist { pose.q[finger.joint] = finger.q }
        a.globals(from: pose, into: &g)
    }

    /// Takes the off arm from the gun into the knife's hold for a slash, as far as the frame's weight says. `aim` takes aim
    /// space to the rig's. Returns where the knife is in the rig's space, while it shows.
    func knifeArm(_ f: SlashFrame, aim: float4x4, firstPerson: Bool, pose: inout Pose, globals g: inout [float4x4]) -> float4x4? {
        guard f.weight > 0.001 else { return nil }
        let a = rig
        let kit = knifeKit
        let gunQ = kit.arm.map { pose.q[$0] }
        let gunShoulder = pose.t[a.lArm]
        let wrist = aim.transformPoint(f.wrist)
        a.solveTwoBone(upper: a.lArm, lower: a.lFore, end: a.lHand, target: wrist, pole: aim.transformDir(KnifeSlash.elbowPole),
                       pose: &pose, globals: &g)
        // The hand straight on the forearm, rolled about it: from thumb up (as near the view's up as the forearm allows).
        let along = normalize(g[a.lHand].translation - g[a.lFore].translation)
        let upAim = aim.transformDir(float3(0, 1, 0))
        var up = upAim - along * dot(upAim, along)
        if length_squared(up) < 1e-6 { up = aim.transformDir(float3(0, 0, -1)) - along * dot(aim.transformDir(float3(0, 0, -1)), along) }
        let knuckles = simd_quatf(angle: f.roll, axis: along).act(normalize(up))
        let straight = a.straightForearm(hand: a.lHand, middle: a.lMiddle, index: a.lIndex, pinky: a.lPinky, fingers: along, thumbSide: knuckles)
        let fix = simd_quatf(from: straight, to: along)
        a.orientHand(hand: a.lHand, middle: a.lMiddle, index: a.lIndex, pinky: a.lPinky, fingers: fix.act(along), thumbSide: fix.act(knuckles),
                     pose: &pose, globals: &g)
        for finger in kit.fist { pose.q[finger.joint] = finger.q }
        if f.weight < 0.999 {
            // On the way from the gun: the arm and fingers part way between its hold and the knife's.
            for (i, j) in kit.arm.enumerated() { pose.q[j] = simd_slerp(gunQ[i], pose.q[j], f.weight) }
            pose.t[a.lArm] = simd_mix(gunShoulder, pose.t[a.lArm], float3(repeating: f.weight))
        }
        a.globals(from: pose, into: &g)
        guard f.knifeShown else { return nil }
        return knifeInHand(g)
    }

    /// The knife in the off hand as the hand is now: the middle of the grip in the closed fist, the blade out of the thumb
    /// side leaning with the grip's slant, the edge on the fingers' side.
    func knifeInHand(_ g: [float4x4]) -> float4x4 {
        let a = rig
        let hold = KnifeSlash.hold
        let wrist = g[a.lHand].translation
        let fingers = normalize(g[a.lMiddle].translation - wrist)
        var knuckles = g[a.lIndex].translation - g[a.lPinky].translation
        knuckles = normalize(knuckles - fingers * dot(knuckles, fingers))
        // The left palm faces this way.
        let palm = normalize(cross(fingers, knuckles))
        let centre = wrist + fingers * hold.reach + palm * hold.depth
        let c = cos(hold.slant), s = sin(hold.slant)
        let blade = normalize(knuckles * c + fingers * s)
        let edge = normalize(fingers * c - knuckles * s)
        let spine = -edge
        let side = cross(blade, spine)
        let basis = float4x4(columns: (float4(blade, 0), float4(spine, 0), float4(side, 0), float4(0, 0, 0, 1)))
        return float4x4(translation: centre) * basis * float4x4(translation: -knifeKit.grip)
    }

    /// Aim space for a soldier seen from outside: from between their eyes as drawn, looking where they aim (a little less
    /// far up or down), in the rig's space.
    func knifeAim(_ s: Soldier) -> float4x4 {
        let g = s.anim.globals
        let eye = (g[rig.head] * rig.invBind[rig.head]).transformPoint(Presenter.rightEye - float3(0, 0, 0.032))
        let pitch = simd_clamp(s.pitch, -0.8, 0.55)
        return float4x4(translation: eye) * float4x4(rotationZ: pitch) * float4x4(rotationY: -.pi / 2)
    }

    /// The gun's grip offset and its tilt down, seen from outside, while the knife is out.
    /// (In first person the gun's dip is `viewGunDip` and `viewGunTurn`, applied where the view model is laid out.)
    func knifeGunDip(_ s: Soldier) -> (offset: float3, tilt: Float) {
        guard s.knifeOut else { return (.zero, 0) }
        let k = smoothstep(0, 1, KnifeSlash.frame(s.melee).gunDip)
        return (KnifeSlash.bodyGunDip * k, KnifeSlash.bodyGunTilt * k)
    }
}

extension HUD {
    static let knifeIconWidth: Float = 52

    /// The kill feed's knife, side on, 46 by 15: a clip-point blade with its fuller and bright edge, the tall guard, the
    /// grooved grip and the pommel.
    func drawKnifeIcon(_ ui: UIBatch, x: Float, y: Float, color: float4) {
        func p(_ u: Float, _ v: Float) -> float2 { float2(x + 3 + u, y + v) }
        let steel = color * float4(0.82, 0.82, 0.84, 1)
        let bright = float4(1, 1, 1, color.w)
        let dark = float4(0, 0, 0, 0.45 * color.w)
        // The blade: straight back to the clip, then the clip curving down to the point and the belly up to it.
        ui.quad(p(15, 4.4), p(32, 4.4), p(32, 10.6), p(15, 10.6), color: steel)
        let clip: [(Float, Float)] = [(32, 4.4), (36, 4.9), (40, 5.8), (44, 7.0)]
        let belly: [(Float, Float)] = [(32, 10.6), (36, 10.1), (40, 9.0), (44, 7.0)]
        for k in 0..<3 {
            ui.quad(p(clip[k].0, clip[k].1), p(clip[k + 1].0, clip[k + 1].1), p(belly[k + 1].0, belly[k + 1].1), p(belly[k].0, belly[k].1), color: steel)
        }
        // The sharpened edge along the bottom and round the belly, and the fuller along the flat.
        ui.quad(p(16, 9.5), p(32, 9.5), p(32, 10.6), p(16, 10.6), color: bright)
        for k in 0..<3 {
            let a = belly[k], b = belly[k + 1]
            ui.quad(p(a.0, a.1 - 1.1), p(b.0, b.1 - (k == 2 ? 0 : 1.1)), p(b.0, b.1), p(a.0, a.1), color: bright)
        }
        ui.quad(p(17, 6.1), p(31, 6.1), p(31, 6.9), p(17, 6.9), color: dark)
        // Guard, grip and its grooves, pommel.
        ui.rect(x + 3 + 12.5, y + 1.0, 2.2, 13.5, color)
        ui.quad(p(2.2, 5.0), p(12.5, 4.4), p(12.5, 10.4), p(2.2, 10.0), color: color * float4(0.78, 0.74, 0.7, 1))
        for k in 0..<4 {
            ui.rect(x + 3 + 4 + Float(k) * 2.2, y + 4.8, 0.7, 5.4, dark)
        }
        ui.rect(x + 3, y + 4.4, 2.2, 6.2, color)
    }
}
