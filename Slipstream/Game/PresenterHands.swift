import Foundation
import simd

/// Where a hand is on a gun and how every one of its joints is closed, worked out from the gun's own shape and the
/// hand's skin (`Tools/fit_hands.py`, kept in `Assets/human/holds.json`): the web high on the backstrap, the palm on
/// the grip, each finger closed until it lies on the metal.
struct FittedHold {
    /// The wrist in the gun's space, and the hand joint's whole turn there.
    var wrist: float3
    var turn: simd_quatf
    /// Each finger joint's turn from its parent's.
    var fingers: [(joint: Int, q: simd_quatf)]
    /// The first finger's off the trigger, straight along the frame (the firing hand's only).
    var index: [(joint: Int, q: simd_quatf)] = []
    /// The turn again as `HumanRig.orientHand` takes it: along the fingers, and toward the thumb's side.
    var along: float3, thumb: float3
}

/// Both hands on one gun.
struct FittedGrip {
    var right: FittedHold, left: FittedHold
    /// A handgun on its own in the left hand (the anti-mech suit's): the right hand's hold mirrored.
    var other: FittedHold?
}

extension FittedHold {
    /// The fingers with the first of them `trigger` of the way onto the trigger from lying along the frame.
    func fingers(trigger: Float) -> [(joint: Int, q: simd_quatf)] {
        guard trigger < 0.999, !index.isEmpty else { return fingers }
        return fingers.map { f in
            guard let off = index.first(where: { $0.joint == f.joint }) else { return f }
            return (f.joint, simd_slerp(off.q, f.q, saturate(trigger)))
        }
    }

    /// Moved along with a part of the gun (the R-12's forend).
    func shifted(_ by: float3) -> FittedHold {
        var h = self
        h.wrist += by
        return h
    }

    private struct File: Decodable {
        struct Hand: Decodable { var wrist: [Float]; var turn: [Float]; var fingers: [String: [Float]]; var index: [String: [Float]]? }
        struct Gun: Decodable { var right: Hand; var left: Hand; var other: Hand? }
        var guns: [String: Gun]
    }

    /// The fitted holds by gun (its `WeaponKind`'s name); none for a gun the file doesn't have.
    static func load(_ rig: HumanRig) -> [String: FittedGrip] {
        guard let data = try? Data(contentsOf: AssetPath.root.appendingPathComponent("human/holds.json")),
              let file = try? JSONDecoder().decode(File.self, from: data) else {
            print("holds.json missing or damaged: hands close as their shapes say (Tools/fit_hands.py)")
            return [:]
        }
        func hold(_ h: File.Hand, left: Bool) -> FittedHold? {
            guard h.wrist.count == 3, h.turn.count == 4 else { return nil }
            let (hand, middle, index, pinky) = left ? (rig.lHand, rig.lMiddle, rig.lIndex, rig.lPinky) : (rig.rHand, rig.rMiddle, rig.rIndex, rig.rPinky)
            let turn = simd_normalize(simd_quatf(ix: h.turn[0], iy: h.turn[1], iz: h.turn[2], r: h.turn[3]))
            // (In the skeleton's order, each joint after the one that carries it.)
            func turns(_ list: [String: [Float]]) -> [(joint: Int, q: simd_quatf)] {
                rig.names.enumerated().compactMap { j, name in
                    guard let q = list[name], q.count == 4 else { return nil }
                    return (j, simd_normalize(simd_quatf(ix: q[0], iy: q[1], iz: q[2], r: q[3])))
                }
            }
            let b = rig.bindGlobal, from = turn * simd_quatf(b[hand]).inverse
            let along = normalize(b[middle].translation - b[hand].translation)
            let line = b[index].translation - b[pinky].translation
            return FittedHold(wrist: float3(h.wrist[0], h.wrist[1], h.wrist[2]), turn: turn, fingers: turns(h.fingers), index: turns(h.index ?? [:]),
                              along: from.act(along), thumb: from.act(normalize(line - along * dot(line, along))))
        }
        return file.guns.compactMapValues { g in
            guard let r = hold(g.right, left: false), let l = hold(g.left, left: true) else { return nil }
            return FittedGrip(right: r, left: l, other: g.other.flatMap { hold($0, left: true) })
        }
    }
}

extension Presenter {
    /// Whether the first finger is on the trigger: aiming, firing or just after; otherwise it lies along the frame.
    func triggerWanted(_ s: Soldier) -> Bool {
        s.reloadT <= 0 && s.drawT <= 0 && (s.triggerHeld || s.scoped || s.adsT > 0.3 || s.anim.fireKick > 0.05 || s.anim.body.calm < 0.8)
    }
}

extension BodyKit {
    /// Which way an elbow goes so that the wrist stays as straight as the arm lets it: the forearm in line behind the
    /// hand, held back toward where the elbow hangs by itself (`pole`), and
    /// never across the chest (`out`: away from it on that side).
    func steadyPole(left: Bool, wrist: float3, hand: simd_quatf, pole: float3, ease: Float = 0.45, out: float3) -> float3 {
        let (up, low, end) = left ? (rig.lArm, rig.lFore, rig.lHand) : (rig.rArm, rig.rFore, rig.rHand)
        let shoulder = p[rig.parents[up]] + q[rig.parents[up]].act(offset[up])
        let straight = (hand * bind[end].inverse).act(normalize(rig.bindGlobal[end].translation - rig.bindGlobal[low].translation))
        let away = wrist - shoulder, d = away / Swift.max(length(away), 1e-4)
        let elbow = wrist - straight * foreArm - shoulder
        var want = elbow - d * dot(elbow, d)
        want += out * Swift.max(0, -0.05 - dot(want, out))
        let hang = pole - d * dot(pole, d)
        guard length_squared(hang) > 1e-6 else { return pole }
        return normalize(hang) * ease + want * (1 / Swift.max(length(want), 0.08))
    }
}
