import Foundation
import simd

/// The Phasm mech's upgrades as drawn (`MechMarkLooks.swift`), past the parts that hang on its own: its cloak's tattered
/// strips, hinged on its back (`Tools/build_mech_phasm_marks.py`), and on the tide the light of it and the water that
/// drips off its thorns. All of it fades with the cloak, and none of it is drawn in a rift.
extension Presenter {
    /// Where its shroud hinges on its torso, at the parts' scale.
    static let phasmShroudHinge = float3(0, 0.40, 0.165)
    static let phasmShroudNames = (1...Mech.tideMark).map { "shroud_\($0)" }
    /// Where water drips off it on the tide: off the thorns of its back and shoulders, on the torso.
    static let phasmDrips = [float3(0, 0.95, 0.55), float3(-0.2, 0.75, 0.6), float3(0.2, 0.75, 0.6), float3(-0.45, 0.98, 0.12), float3(0.45, 0.98, 0.12)]

    func addMarksPhasm(_ f: RenderFrame, _ m: Mech, _ p: Mech.Pose, _ look: MechLook, put: (Model, float4x4) -> Void, right: float3, up: float3) {
        let k = Mech.size
        let st = m.phasm
        let cloak = m.mark(.cloak)
        let moving = saturate(m.speed / Swift.max(m.spec.runSpeed, 1))
        let low = st.low * st.low * (3 - 2 * st.low)
        let shown = saturate(1 - st.cloak)
        if cloak > 0, let part = look.extra(Self.phasmShroudNames[Swift.min(cloak, Mech.tideMark) - 1], m) {
            // Hanging, it stirs; running, it streams out behind; low, it lies along the back.
            let lift = (0.02 + 0.42 * moving) * (1 - low) + (0.03 + 0.05 * moving) * sin(f.time * (1.6 + 5 * moving))
            put(part.model, part.matrix(p.torso * float4x4(translation: Self.phasmShroudHinge * k) * float4x4(rotationX: -lift)))
        }
        guard m.mark(.armor) >= Mech.tideMark, shown > 0.02 else { return }
        let color = float4(0.05, 0.75, 2.2, 0) * shown
        for (i, drip) in Self.phasmDrips.enumerated() {
            let at = p.torso.transformPoint(drip * k)
            for j in 0..<2 {
                var t = f.time * 0.8 + Float(j) * 0.5 + Float(i) * 0.37
                t -= t.rounded(.down)
                addFlash(to: &f.particles, at: at - m.vel * (t * 0.12) - float3(0, 2.4 * t * t, 0), size: 0.10 * (1 - t) + 0.02, right: right, up: up,
                         color: color * (1 - t))
            }
        }
        f.lights.append(DynamicLight(position: p.torso.transformPoint(float3(0, 0.7, 0.45) * k), radius: 7, color: float3(0.04, 0.45, 0.9) * shown))
    }
}
