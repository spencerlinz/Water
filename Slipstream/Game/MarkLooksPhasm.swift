import Foundation
import simd

/// The Phasm mech's upgrades as drawn (`MechMarkLooks.swift`), past the parts that hang on its own: its wings and its
/// shroud, hinged on its back (`Tools/build_mech_phasm_marks.py`); the rift's light off its wings as it runs, water off
/// them on the tide. All of it fades with the cloak, and none of it is drawn in a rift.
extension Presenter {
    /// Where its wings and its shroud hinge on its torso, at the parts' scale.
    static let phasmWingHinge = float3(0, 0.64, 0.17)
    static let phasmShroudHinge = float3(0, 0.40, 0.165)
    static let phasmWingNames = (1...Mech.tideMark).map { "wings_\($0)" }
    static let phasmShroudNames = (1...Mech.tideMark).map { "shroud_\($0)" }
    static let phasmWingTips = [["tip0L", "tip0R"], ["tip1L", "tip1R"], ["tip2L", "tip2R"]]

    func addMarksPhasm(_ f: RenderFrame, _ m: Mech, _ p: Mech.Pose, _ look: MechLook, put: (Model, float4x4) -> Void, right: float3, up: float3) {
        let k = Mech.size
        let st = m.phasm
        let boost = m.mark(.boost), cloak = m.mark(.cloak)
        let moving = saturate(m.speed / Swift.max(m.spec.runSpeed, 1))
        let low = st.low * st.low * (3 - 2 * st.low)
        let shown = saturate(1 - st.cloak)
        if cloak > 0, let part = look.extra(Self.phasmShroudNames[Swift.min(cloak, Mech.tideMark) - 1], m) {
            // Hanging, it stirs; running, it streams out behind; low, it lies along the back.
            let lift = (0.02 + 0.42 * moving) * (1 - low) + (0.03 + 0.05 * moving) * sin(f.time * (1.6 + 5 * moving))
            put(part.model, part.matrix(p.torso * float4x4(translation: Self.phasmShroudHinge * k) * float4x4(rotationX: -lift)))
        }
        guard boost > 0, let wings = look.extra(Self.phasmWingNames[Swift.min(boost, Mech.tideMark) - 1], m) else { return }
        // Up and spread when it can blink; they fold back while it can't, and as it runs, and lie back along it when low.
        let rest = saturate(st.blinkCool / 1.2)
        let fold = 0.35 * rest + 0.22 * moving
        let wing = p.torso * float4x4(translation: Self.phasmWingHinge * k)
            * float4x4(rotationX: fold * (1 - low) + 1.25 * low + 0.02 * sin(f.time * 1.9))
        put(wings.model, wings.matrix(wing))

        // The light in them: off the tips as it runs, violet, or the tide's water, which drips off it standing too.
        guard boost >= 2, shown > 0.02 else { return }
        let tide = boost >= Mech.tideMark
        let strength = shown * (tide ? 1 : saturate(moving * 1.6 - 0.4))
        guard strength > 0.02 else { return }
        let color = (tide ? float4(0.05, 0.75, 2.2, 0) : float4(1.1, 0.25, 2.6, 0)) * strength
        for (w, pair) in Self.phasmWingTips.enumerated() {
            for (s, name) in pair.enumerated() {
                guard let tip = wings.points[name] else { continue }
                let at = wing.transformPoint(tip * k)
                for j in 0..<(tide ? 3 : 2) {
                    var t = f.time * (tide ? 0.8 : 2.2) + Float(j) / Float(tide ? 3 : 2) + Float(w) * 0.37 + Float(s) * 0.23
                    t -= t.rounded(.down)
                    let q = tide ? at - m.vel * (t * 0.12) - float3(0, 1.9 * t * t, 0) : at - m.vel * (t * 0.22)
                    addFlash(to: &f.particles, at: q, size: (tide ? 0.10 : 0.16) * (1 - t) + 0.02, right: right, up: up, color: color * (1 - t))
                }
            }
        }
        if tide {
            f.lights.append(DynamicLight(position: wing.transformPoint(float3(0, 0.1, 0.35) * k), radius: 7, color: float3(0.04, 0.45, 0.9) * shown))
        }
    }
}
