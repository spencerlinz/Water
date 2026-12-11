import simd

/// The Anvil mech's upgrades as drawn (`MechMarkLooks.swift`), past the parts that hang on its own: the hammers its
/// punch drives, its jets, and the light of the tide.
extension Presenter {
    func addMarksAnvil(_ f: RenderFrame, _ m: Mech, _ p: Mech.Pose, _ look: MechLook, put: (Model, float4x4) -> Void, right: float3, up: float3) {
        let k = Mech.size
        let punch = m.mark(.sword), tide = m.mark(.armor) > Mech.topMark
        // The hammers under its fists, sliding on their rods out of the knuckle blocks: drawn back, then driven out, as
        // the fist that punches comes round.
        if punch > 0, let hammer = look.loose["hammer_\(Swift.min(punch, Mech.topMark + 1))"] {
            for i in 0..<2 where hammer.on(m, side: i) {
                var out: Float = 0
                if m.swingT > 0, m.punchSide == i, punch > 1 {
                    func ease(_ x: Float) -> Float { let c = saturate(x); return c * c * (3 - 2 * c) }
                    let t = m.swingT / Mech.swingTime
                    let keep = 1 - ease((t - 0.66) / 0.3)
                    out = (-0.06 * ease(t / 0.4) + (0.36 + 0.06 * Float(punch)) * ease((t - 0.42) / 0.1)) * keep
                }
                let kick = m.fistKick[i] * m.fistKick[i]
                let frame = p.fore[i] * float4x4(translation: float3(0, 0, 0.14 * kick - out) * k)
                put(hammer.part.model, hammer.part.matrix(frame))
                // From Mk III its face comes down hot (on the tide, blue).
                if out > 0.3, punch >= Mech.topMark, m.swingT < Mech.swingTime * 0.6 {
                    let face = frame.transformPoint(float3(0, -0.58, -1.7) * k)
                    let hot = punch > Mech.topMark ? float4(0.6, 4, 9, 0) : float4(9, 3.4, 0.7, 0)
                    addFlash(to: &f.particles, at: face, size: 0.28 * k, right: right, up: up, color: hot)
                    f.lights.append(DynamicLight(position: face, radius: 14, color: float3(hot.x, hot.y, hot.z)))
                }
            }
        }
        // On the tide, its light moves on what is round it as light through water does.
        if tide {
            let swell = 0.7 + 0.2 * sin(f.time * 1.7) + 0.1 * sin(f.time * 4.3 + 1)
            f.lights.append(DynamicLight(position: p.torso.transformPoint(float3(0, 0.3, -1.5) * k), radius: 11, color: float3(0.1, 1.1, 2.4) * swell))
        }
    }

    /// The thrusters it has bought, burning as it dashes, from each bell; false if it has none.
    func anvilJets(_ f: RenderFrame, _ m: Mech, _ p: Mech.Pose, right: float3, up: float3) -> Bool {
        let mark = m.mark(.boost)
        guard mark > 0, let jets = anvilLook?.extra("jets_\(mark)", m), !jets.points.isEmpty else { return false }
        let k = Mech.size
        let back = p.torso.transformDir(normalize(float3(0, -0.35, 1)))
        let tide = mark > Mech.topMark
        let core = tide ? float4(2, 6, 10, 0) : float4(8, 6, 4, 0)
        let tail = tide ? float4(0.2, 2, 5, 0) : float4(5, 1.9, 0.4, 0)
        for at in jets.points.values {
            let mouth = p.torso.transformPoint(at * k)
            let flick = 1 + 0.15 * sin(f.time * 47 + at.x * 9 + at.y * 5)
            addFlash(to: &f.particles, at: mouth + back * 0.08 * k, size: 0.2 * k * flick, right: right, up: up, color: core)
            // The flame, longer with each mark.
            let n = 2 + mark
            for j in 1...n {
                let d = Float(j) / Float(n)
                addFlash(to: &f.particles, at: mouth + back * (0.08 + 0.17 * Float(j)) * k * flick, size: (0.24 - 0.14 * d) * k, right: right, up: up,
                         color: tail * (1.2 - 0.8 * d))
            }
        }
        f.lights.append(DynamicLight(position: p.torso.transformPoint(float3(0, 0.6, 2) * k), radius: 14 + 3 * Float(mark), color: float3(tail.x, tail.y, tail.z) * 1.5))
        return true
    }
}
