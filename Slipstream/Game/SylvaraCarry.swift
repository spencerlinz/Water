import simd

/// SYLVARA's rifle, carried. Held up on its aim, its scope sits beside its head and its barrel runs out right of the
/// pilot's crosshair, so from the seat in its chest it would fill the right of the view (a rifle held along the line of
/// sight always runs into the middle of it). Instead, with a pilot aboard and nothing to shoot, it carries the rifle
/// low, muzzle down at the ground ahead, below what its pilot sees. Both arms go down together, turned at the shoulders
/// about the one line through both, so the left hand stays on the rifle's fore-end. It brings the rifle up to its
/// shoulder to shoot: through a charge (and the MK-Ultra Shot's), for a moment
/// after the shot, and at once when its pilot looks through the scope (whose eyepiece is on the rifle,
/// `Mech.sylvaraScopeEye`). Every shot still flies from the muzzle to where its pilot aims (`sylvaraTrace`), so where
/// the rifle is carried changes nothing it hits. `MechState.rifleUp` is kept on every Mac from what each already knows
/// (the charge, the reload, the scope), so all see it the same.
extension Mech {
    /// Carried low: both arms turned this far down from level at the shoulders (about 52 degrees).
    static let sylvaraCarryDown: Float = 0.9
    /// Seconds to bring it up to the shoulder, and to let it down again.
    static let sylvaraRaiseTime: Float = 0.2
    static let sylvaraLowerTime: Float = 0.6
    /// How long it stays up after a shot (of `sniperReload`), the recoil seen through.
    static let sylvaraHoldAfterShot: Float = 0.5

    /// The arms between up on its aim (as `pose` put them) and carried low, by `states.rifleUp`.
    func sylvaraCarry(_ p: inout Pose, twist: Float) {
        let up = states.rifleUp
        guard up < 1 else { return }
        let e = up * up * (3 - 2 * up)
        for (side, x) in [(0, Float(1)), (1, -1)] {
            let low = p.torso * float4x4(translation: spec.shoulder * float3(x, 1, 1)) * float4x4(rotationY: -twist)
                * float4x4(rotationX: nod - Mech.sylvaraCarryDown)
            if side == 0 { p.armR = Game.blendFrames(low, p.armR, e) } else { p.armL = Game.blendFrames(low, p.armL, e) }
        }
    }
}

extension Game {
    /// Whether SYLVARA has its rifle up now, and easing it there: on every Mac, each step (`mechStates`).
    func sylvaraCarryOn(_ m: Mech, dt: Float) {
        let scoped = m.pilot.flatMap(soldier)?.scoped == true
        // Empty, or being climbed into or out of, it holds the rifle as it always has (the way in moves it itself).
        let wanted = m.pilot == nil || m.embarkT < 1 || m.leaving || scoped || m.chargeT > 0 || m.ultraT > 0
            || m.rocketCool > Mech.sniperReload - Mech.sylvaraHoldAfterShot
        if scoped {
            m.states.rifleUp = 1
        } else if wanted {
            m.states.rifleUp = Swift.min(1, m.states.rifleUp + dt / Mech.sylvaraRaiseTime)
        } else {
            m.states.rifleUp = Swift.max(0, m.states.rifleUp - dt / Mech.sylvaraLowerTime)
        }
    }
}
