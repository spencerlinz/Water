import Foundation
import simd

/// The .50's bolt and rounds in first person (`FiftyCal.swift`). The off hand does all of it, the firing hand staying on
/// the grip: the bolt handle and the loading port are on the receiver's left, its side toward the eye. The hand takes the
/// bolt's knob, turns the bolt up and draws it back, goes down for each round and presses it in through the port, then
/// runs the bolt home and turns it down, and goes back under the handguard. Between shots it works the bolt the same way,
/// without the rounds. Weapon space throughout (x forward, y up, z right; the firing grip at 0).
enum FiftyReload {
    /// The gun held to load it: moved (right, up, back: a little left, and forward, so the hand at the bolt drawn back
    /// isn't in the eye) and turned (muzzle up, rolled with its left side up toward the eye, muzzle round to the left so
    /// that side faces it), as `MagazineReload.pose`.
    static let pose: [Float] = [-0.03, -0.01, -0.06, 0.06, 0.32, 0.42]
    /// How much of that pose the gun takes working the bolt between shots.
    static let cyclePose: Float = 0.8
    /// A point on the bore: the bolt turns about it.
    static let bore = float3(0, 0.0782, 0)
    /// How far the bolt turns up to come unlocked (radians: the handle, on the left, comes up), and how far back it is
    /// drawn (m).
    static let lift: Float = 1.0
    static let travel: Float = 0.13
    /// The middle of the bolt handle's knob with the bolt home (`Tools/build_fifty.py`).
    static let knob = float3(0.1313, 0.0722, -0.0620)
    /// The middle of the loading port's opening, on the receiver's left face.
    static let port = float3(0.1733, 0.0882, -0.026)
    /// The round in hand: held just off the port, ready to go in; and where it goes, down into the box under the action.
    static let ready = float3(0.17, 0.094, -0.075)
    static let home = float3(0.175, 0.084, -0.008)
    /// Where the hand goes for each, out of sight below and to the left.
    static let pouch = float3(-0.05, -0.42, -0.22)
    /// The off hand's fingers and the way along its knuckles toward the index, closing on the knob or a round: the palm
    /// onto the gun's left side, the fingers up and over.
    static let fingers = float3(0.15, 0.98, 0.1)
    static let thumb = float3(-0.99, 0.15, 0.0)
    /// The round's model, a file of its own (`Tools/build_fifty.py`).
    static let roundModel = "fifty_round"

    /// One moment of it: how far the bolt is turned up and drawn back (0 to 1 each), where the round in hand is (nil
    /// with none in sight), where the off hand is closed and how far it has gone there from the handguard, and how much
    /// of the loading pose the gun is in.
    struct State {
        var lift: Float = 0
        var back: Float = 0
        var round: float3?
        var hand: Float = 0
        var handAt = float3.zero
        var pose: Float = 0
    }

    /// The bolt's move from home: turned about the bore, then drawn back.
    static func bolt(lift l: Float, back b: Float) -> float4x4 {
        float4x4(translation: float3(-travel * b, 0, 0)) * float4x4(translation: bore) * float4x4(rotationX: lift * l) * float4x4(translation: -bore)
    }
    static func bolt(_ s: State) -> float4x4 { bolt(lift: s.lift, back: s.back) }

    /// Where the knob is with the bolt as it is.
    static func knobAt(lift l: Float, back b: Float) -> float3 { bolt(lift: l, back: b).transformPoint(knob) }

    /// The moment a soldier with the .50 in hand is at: loading (from the time left on the reload), working the bolt
    /// after a shot, or nil with the gun just held.
    static func at(_ s: Soldier, _ w: WeaponDef) -> State? {
        guard w.kind == .fifty else { return nil }
        let t = FiftyCal.timing(s)
        let r = s.reloadT
        let atPort = port + float3(0, 0.004, -0.04)
        if r > 0 {
            let left = Float(FiftyCal.toLoad(s))
            if r <= t.close {
                // The bolt run home and turned down, the hand off the knob and back.
                let u = 1 - r / t.close
                let back = 1 - smoothstep(0.18, 0.55, u), l = 1 - smoothstep(0.55, 0.76, u)
                let at = simd_mix(atPort, knobAt(lift: l, back: back), float3(repeating: smoothstep(0, 0.18, u)))
                return State(lift: l, back: back, round: nil, hand: 1 - smoothstep(0.8, 1, u), handAt: at, pose: 1 - smoothstep(0.6, 1, u))
            }
            if r <= t.close + left * t.round {
                // A round: the hand down for it, up with it to the port, and pressed in.
                let k = ((r - t.close) / t.round).rounded(.up)
                let u = (t.close + k * t.round - r) / t.round
                let down = smoothstep(0, 0.3, u), up = smoothstep(0.34, 0.64, u), push = smoothstep(0.66, 0.9, u)
                var at = simd_mix(atPort, pouch, float3(repeating: down))
                at = simd_mix(at, ready, float3(repeating: up))
                at = simd_mix(at, home, float3(repeating: push))
                return State(lift: 1, back: 1, round: u > 0.3 && u < 0.93 ? at : nil, hand: 1, handAt: at, pose: 1)
            }
            // The hand to the knob, the bolt turned up and drawn back, the hand over to the port.
            let u = saturate(1 - (r - t.close - left * t.round) / t.open)
            let l = smoothstep(0.3, 0.52, u), back = smoothstep(0.52, 0.84, u)
            let at = simd_mix(knobAt(lift: l, back: back), atPort, float3(repeating: smoothstep(0.86, 1, u)))
            return State(lift: l, back: back, round: nil, hand: smoothstep(0, 0.3, u), handAt: at, pose: smoothstep(0, 0.4, u))
        }
        // Working the bolt after a shot (not after the last, with nothing left to chamber): settle, open, close, let go.
        guard s.cooldown > 0, s.mag[s.slot] > 0 else { return nil }
        let c = 1 - s.cooldown / w.interval
        let l = smoothstep(0.24, 0.36, c) * (1 - smoothstep(0.64, 0.74, c))
        let back = smoothstep(0.36, 0.5, c) * (1 - smoothstep(0.52, 0.64, c))
        let hand = smoothstep(0.08, 0.24, c) * (1 - smoothstep(0.76, 0.92, c))
        return State(lift: l, back: back, round: nil, hand: hand, handAt: knobAt(lift: l, back: back),
                     pose: cyclePose * smoothstep(0.05, 0.25, c) * (1 - smoothstep(0.75, 0.95, c)))
    }

    /// The off hand closed on the knob or the round, for `Presenter.holdWeapon`.
    static func hold(_ s: State) -> (hold: WeaponDef.Hold, weight: Float)? {
        guard s.hand > 0 else { return nil }
        return (WeaponDef.Hold(center: s.handAt, fingers: fingers, thumb: thumb, shape: .onThickGrip), s.hand)
    }
}

extension Presenter {
    /// The .50 cut for its bolt: the rest of it, and the bolt, which is a material of its own in the model (its last).
    func fiftyParts(_ model: Model) -> (body: Model, bolt: Model)? {
        let key = ObjectIdentifier(model)
        if let cached = magazineSplits[key] { return cached.map { ($0.body, $0.magazine) } }
        guard model.submeshes.count >= 2 else { return nil }
        let body = Array(model.submeshes.dropLast()), bolt = [model.submeshes.last!]
        let made = (body: Model(name: model.name + "@body", vertexBuffer: model.vertexBuffer, indexBuffer: model.indexBuffer, submeshes: body, bounds: model.bounds),
                    magazine: Model(name: model.name + "@bolt", vertexBuffer: model.vertexBuffer, indexBuffer: model.indexBuffer, submeshes: bolt, bounds: model.bounds))
        magazineSplits[key] = made
        return (made.body, made.magazine)
    }
}
