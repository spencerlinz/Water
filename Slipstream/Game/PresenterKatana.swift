import Foundation
import Metal
import simd

// The katana as drawn (`Katana.swift`): two-handed, the right hand by the guard and the left by the cap, both closed
// round the handle with the blade out of the thumb side and the edge on the fingers' side. Where the hands are and
// which way the blade points is keyed for each cut, in body space from between the shoulders (forward, up, right), and
// eased between keys; each hand is then put on its grip and the arm solved to it. The spin turns the whole body round
// (`KatanaState.spinTurn`, in `rootMatrix`). While a cut is under way the lit edge leaves a faint blue sweep behind it.

/// A moment of a cut: how far into it (0 to 1), where the middle of the hands is from between the shoulders, which way
/// the blade points, and which way its edge faces (made square to the blade).
struct KatanaKey {
    var u: Float
    var hands: float3
    var blade: float3
    var edge: float3
}

/// The katana's model and the measures of it the hands need (`Tools/build_katana.py`, `Assets/models/katana.json`).
struct KatanaKit {
    let model: Model
    let gripFront: float3
    let gripBack: float3
    let edgeStart: float3
    let edgeEnd: float3
    let rightFist: [(joint: Int, q: simd_quatf)]
    let leftFist: [(joint: Int, q: simd_quatf)]

    static func points() -> [String: float3] {
        let file = AssetPath.root.appendingPathComponent("models/\(Katana.model).json")
        guard let data = try? Data(contentsOf: file), let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        var out: [String: float3] = [:]
        for (k, v) in json {
            if let a = v as? [NSNumber], a.count == 3 { out[k] = float3(a[0].floatValue, a[1].floatValue, a[2].floatValue) }
        }
        return out
    }
}

enum KatanaPose {
    /// On guard: the hands low in front, the blade up and forward, the edge down.
    static let ready = KatanaKey(u: 0, hands: float3(0.36, -0.42, 0.05), blade: float3(1, 0.6, -0.04), edge: float3(0.4, -1, 0))
    /// Away at the left hip (drawn from there, put back there).
    static let sheathed = KatanaKey(u: 0, hands: float3(0.08, -0.62, -0.16), blade: float3(1, -0.15, 0.25), edge: float3(0, -1, 0))

    /// Each cut, as keys through it.
    static func keys(_ strike: Katana.Strike) -> [KatanaKey] {
        switch strike {
        case .down:
            // Up over the head, the blade back, then straight down through the middle and on low.
            return [ready,
                    KatanaKey(u: 0.28, hands: float3(0.14, 0.24, 0.02), blade: float3(-0.45, 1, 0), edge: float3(1, 0.3, 0)),
                    KatanaKey(u: 0.46, hands: float3(0.46, -0.38, 0.0), blade: float3(1, -0.45, 0), edge: float3(0.3, -1, 0)),
                    KatanaKey(u: 0.62, hands: float3(0.4, -0.6, -0.04), blade: float3(1, -1, -0.1), edge: float3(-0.6, -0.8, 0)),
                    KatanaKey(u: 1, hands: ready.hands, blade: ready.blade, edge: ready.edge)]
        case .diagonal:
            // Wound up high on the right, the blade up and back, then across to high on the left, the edge leading.
            return [ready,
                    KatanaKey(u: 0.26, hands: float3(0.16, 0.12, 0.34), blade: float3(-0.25, 0.8, 0.55), edge: float3(0.6, 0.1, -0.8)),
                    KatanaKey(u: 0.46, hands: float3(0.46, -0.08, -0.06), blade: float3(0.7, 0.15, -0.7), edge: float3(0.2, -0.2, -1)),
                    KatanaKey(u: 0.64, hands: float3(0.3, 0.02, -0.36), blade: float3(0.05, 0.35, -1), edge: float3(-0.6, -0.1, -0.4)),
                    KatanaKey(u: 1, hands: ready.hands, blade: ready.blade, edge: ready.edge)]
        case .spin:
            // Out flat to the right, edge forward, held there while the body turns round under it.
            let out = KatanaKey(u: 0.14, hands: float3(0.24, -0.3, 0.3), blade: float3(0.2, 0.02, 1), edge: float3(1, -0.1, -0.2))
            var held = out
            held.u = 0.86
            return [ready, out, held, KatanaKey(u: 1, hands: ready.hands, blade: ready.blade, edge: ready.edge)]
        case .airSweep:
            // From the left, flat across the front, to the right.
            return [ready,
                    KatanaKey(u: 0.24, hands: float3(0.26, -0.12, -0.32), blade: float3(0.2, 0.1, -1), edge: float3(1, 0, 0.2)),
                    KatanaKey(u: 0.48, hands: float3(0.42, -0.16, 0.1), blade: float3(1, 0.05, 0.1), edge: float3(0.1, -0.1, 1)),
                    KatanaKey(u: 0.66, hands: float3(0.26, -0.14, 0.34), blade: float3(0.2, 0.05, 1), edge: float3(-1, 0, 0.2)),
                    KatanaKey(u: 1, hands: ready.hands, blade: ready.blade, edge: ready.edge)]
        case .airCleave:
            // Up high, then hard down in front: the dive's own swing.
            return [ready,
                    KatanaKey(u: 0.3, hands: float3(0.1, 0.26, 0.0), blade: float3(-0.5, 1, 0), edge: float3(1, 0.4, 0)),
                    KatanaKey(u: 0.5, hands: float3(0.5, -0.45, 0.0), blade: float3(1, -0.7, 0), edge: float3(0.6, -1, 0)),
                    KatanaKey(u: 0.7, hands: float3(0.44, -0.62, 0.0), blade: float3(0.9, -1, 0), edge: float3(-0.3, -1, 0)),
                    KatanaKey(u: 1, hands: ready.hands, blade: ready.blade, edge: ready.edge)]
        }
    }

    /// On guard: up in front of the chest, the blade across them with its point high on the left and its edge out,
    /// never quite still, turning a little all the time as it meets what comes. `time` runs on.
    static func guarding(_ time: Float) -> KatanaKey {
        let weave = sin(time * 7.3) * 0.12 + sin(time * 12.1) * 0.06
        return KatanaKey(u: 0, hands: float3(0.4, -0.16 + 0.025 * sin(time * 9.0), 0.14 + 0.03 * weave),
                         blade: float3(0.25, 0.85, -0.5 + weave), edge: float3(1, -0.1, 0.3))
    }

    /// Between two keys, eased.
    static func mix(_ a: KatanaKey, _ b: KatanaKey, _ t: Float) -> KatanaKey {
        let k = smoothstep(0, 1, t)
        return KatanaKey(u: 0, hands: simd_mix(a.hands, b.hands, float3(repeating: k)),
                         blade: normalize(simd_mix(normalize(a.blade), normalize(b.blade), float3(repeating: k))),
                         edge: simd_mix(normalize(a.edge), normalize(b.edge), float3(repeating: k)))
    }

    /// Where the katana is for someone: drawing or putting it away, on guard, or in a cut.
    static func now(_ k: KatanaState) -> KatanaKey {
        if k.drawT > 0 {
            let t = 1 - k.drawT / Katana.drawTime
            return k.drawn ? mix(sheathed, ready, t) : mix(ready, sheathed, t)
        }
        guard let strike = k.strike else { return ready }
        let keys = keys(strike)
        let u = simd_clamp(k.t / strike.duration, 0, 1)
        var i = 0
        while i + 1 < keys.count - 1 && keys[i + 1].u <= u { i += 1 }
        let a = keys[i], b = keys[i + 1]
        return mix(a, b, b.u > a.u ? (u - a.u) / (b.u - a.u) : 1)
    }
}

extension Presenter {
    func makeKatanaKit() -> KatanaKit {
        let p = KatanaKit.points()
        return KatanaKit(model: renderer.models.model(Katana.model),
                         gripFront: p["gripFront"] ?? float3(-0.257, 0.039, 0), gripBack: p["gripBack"] ?? float3(-0.407, 0.044, 0),
                         edgeStart: p["edgeStart"] ?? float3(-0.18, 0.0, 0), edgeEnd: p["edgeEnd"] ?? float3(0.45, 0.06, 0),
                         rightFist: closedHand("Right", shape: KnifeSlash.hold.shape), leftFist: closedHand("Left", shape: KnifeSlash.hold.shape))
    }

    /// Both hands on the katana where it is now, the arms solved to them. Gives back the katana's frame: its model space
    /// to the body's own.
    /// `guardW`: how far into its guard it is (`SoldierAnim.katanaGuard`), passed in because `g` is the soldier's own
    /// pose, held for writing all through this.
    func holdKatana(_ s: Soldier, guardW: Float, pose: inout Pose, globals g: inout [float4x4]) -> float4x4 {
        let a = rig
        let kit = katanaKit
        // On guard, the guard over whatever else it is doing, as far as it has come up into it.
        let key = guardW > 0.001 ? KatanaPose.mix(KatanaPose.now(s.katana), KatanaPose.guarding(game.time + Float(s.id) * 0.7), guardW)
                                 : KatanaPose.now(s.katana)
        let blade = normalize(key.blade)
        var edge = key.edge - blade * dot(key.edge, blade)
        edge = length(edge) > 1e-4 ? normalize(edge) : normalize(cross(blade, float3(0, 0, 1)))
        let spine = -edge
        let side = cross(blade, spine)
        let shoulders = (g[a.lArm].translation + g[a.rArm].translation) * 0.5
        let middle = shoulders + key.hands
        let grips = (kit.gripFront + kit.gripBack) * 0.5
        let basis = float4x4(columns: (float4(blade, 0), float4(spine, 0), float4(side, 0), float4(0, 0, 0, 1)))
        let frame = float4x4(translation: middle) * basis * float4x4(translation: -grips)

        // Each hand: knuckles toward the blade, leaning with the grip's slant; the fingers round toward the edge.
        let hold = KnifeSlash.hold
        let c = cos(hold.slant * 0.6), sn = sin(hold.slant * 0.6)
        let knuckles = normalize(blade * c - edge * sn)
        let fingers = normalize(blade * sn + edge * c)
        for left in [false, true] {
            let (upper, lower, hand, mid, index, pinky) = left ? (a.lArm, a.lFore, a.lHand, a.lMiddle, a.lIndex, a.lPinky)
                                                               : (a.rArm, a.rFore, a.rHand, a.rMiddle, a.rIndex, a.rPinky)
            let grip = frame.transformPoint(left ? kit.gripBack : kit.gripFront)
            // The left palm faces right round the handle, the right palm left.
            let palm = normalize(cross(fingers, knuckles)) * (left ? 1 : -1)
            let wrist = grip - fingers * hold.reach - palm * hold.depth
            let pole = float3(-0.2, -1, left ? -0.7 : 0.7)
            a.solveTwoBone(upper: upper, lower: lower, end: hand, target: wrist, pole: pole, pose: &pose, globals: &g)
            a.orientHand(hand: hand, middle: mid, index: index, pinky: pinky, fingers: fingers, thumbSide: knuckles, pose: &pose, globals: &g)
            for f in (left ? kit.leftFist : kit.rightFist) { pose.q[f.joint] = f.q }
            a.globals(from: pose, into: &g)
        }
        return frame
    }

    /// The katana in their hands, and, through a cut, the faint blue sweep its lit edge leaves.
    func addKatana(_ f: RenderFrame, _ s: Soldier, root: float4x4, baked: float4, isViewer: Bool) {
        guard let frame = s.anim.katana else { return }
        let kit = katanaKit
        let m = root * frame
        f.items.append(DrawItem(model: kit.model, matrix: m, baked: baked, visibleInScene: true))
        let a = m.transformPoint(kit.edgeStart), b = m.transformPoint(kit.edgeEnd)
        defer { s.anim.katanaEdge = (a, b) }
        // Only while it sweeps through the air: a still blade shows only its own lit edge.
        guard s.katana.strike != nil, let (pa, pb) = s.anim.katanaEdge, length(pb - b) > 0.02 else { return }
        let right = float3(view: f.yaw, axis: 0, pitch: f.pitch), up = float3(view: f.yaw, axis: 1, pitch: f.pitch)
        // From where the edge was a frame ago to where it is, a band of soft blue: brighter toward the point.
        let across = Swift.max(3, Int(length(pb - b) / 0.04))
        for i in 0...24 {
            let t = Float(i) / 24
            for j in 0...across {
                let w = Float(j) / Float(across)
                let p = simd_mix(simd_mix(pa, a, float3(repeating: w)), simd_mix(pb, b, float3(repeating: w)), float3(repeating: t))
                let k = (0.35 + 0.65 * t) * (0.4 + 0.6 * w)
                addFlash(to: &f.particles, at: p, size: 0.035 + 0.02 * t, right: right, up: up, color: float4(0.25, 0.75, 1.2, 0) * k * 0.2)
            }
        }
    }
}
