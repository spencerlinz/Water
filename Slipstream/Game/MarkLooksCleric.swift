import Foundation
import simd

/// GABRIEL's upgrades as drawn (`MechMarkLooks.swift`, `Tools/build_mech_cleric_marks.py`), past the parts that hang on
/// its own: the plate wings on its back (its armour), which breathe, stream back as it goes and keep clear of the arm
/// that throws; the halo behind its head and the wheel turning in it (its bubble), dim till the bubble is ready and
/// bright while it is up; and its spear's burning heart.
extension Presenter {
    func addMarksCleric(_ f: RenderFrame, _ m: Mech, _ p: Mech.Pose, _ look: MechLook, put: (Model, float4x4) -> Void, right: float3, up: float3) {
        let k = Mech.size, t = f.time
        let armor = m.mark(.armor), bubble = m.mark(.bubble), cannon = m.mark(.cannon)
        func ease(_ x: Float) -> Float { let c = saturate(x); return c * c * (3 - 2 * c) }
        // On the tide, the light in it all rises and falls like water.
        let tide = 0.85 + 0.15 * sin(t * 1.7)

        // The wings: each turns about its hub behind its shoulder; its blade lies along the hub's own +x. The two are the
        // one model, the left turned round (it is the same in front as behind).
        if let wing = look.extra("wing_\(armor)", m) {
            let run = saturate(m.speed / m.spec.runSpeed)
            let flare = Swift.max(m.bubbleOut, 0.5 * ease(m.throwT > 0 ? (m.throwT - 0.5) * 6 : 0) * ease((Mech.throwTime - m.throwT) * 4))
            let breath = 0.035 * sin(t * 1.1 + Float(m.id)) + 0.025 * run * sin(t * 5)
            // The right one out of the way of the arm drawn back to throw, and the spear's butt as it jabs.
            let clear = m.throwT > 0 ? ease(m.throwT / 0.2) * ease((Mech.throwTime - m.throwT) / 0.3)
                : m.jabT > 0 ? ease(m.jabT / 0.08) * ease((Mech.jabTime - m.jabT) / 0.2) : 0
            for i in 0..<2 {
                let back = 0.52 + 0.35 * run - 0.45 * flare + (i == 0 ? 0.75 * clear : 0.1 * clear)
                let lift = breath - 0.24 + 0.5 * flare - 0.04 * run
                let hub = float3(i == 0 ? 0.52 : -0.52, 2.08, 0.98)
                let frame = p.torso * float4x4(translation: hub * k) * float4x4(rotationY: i == 0 ? -back : .pi + back) * float4x4(rotationZ: lift)
                put(wing.model, wing.matrix(frame))
                if armor == Mech.tideMark { f.items[f.items.count - 1].glow = tide }
            }
        }

        // The halo behind its head, turning slowly; from Mk III a wheel within it, swinging as it turns.
        if let halo = look.extra("halo_\(bubble)", m) {
            let out = m.bubbleOut
            let ready: Float = m.bubbleT > 0 || m.bubbleCool <= 0 ? 1 : 0.2 + 0.4 * (1 - saturate(m.bubbleCool / Swift.max(m.bubbleRest, 1)))
            var glow = ready * (bubble == Mech.tideMark ? tide : 0.92 + 0.08 * sin(t * 2.3))
            glow += 0.7 * out * (0.8 + 0.2 * sin(t * 6.28))
            let red: Float = (bubbleSide ?? game.player.squad) != m.squad ? out : 0
            let at = p.torso * float4x4(translation: float3(0, 3.0, 0.86) * k) * float4x4(rotationX: 0.12)
            func turn(_ part: MechLook.Part, _ r: float4x4) {
                put(part.model, part.matrix(at * r))
                f.items[f.items.count - 1].glow = glow
                f.items[f.items.count - 1].redGlow = red
            }
            turn(halo, float4x4(rotationZ: t * (0.18 + 0.5 * out)))
            if let wheel = look.extra("wheel_\(bubble)", m) {
                let sway = 0.3 * sin(t * 0.9)
                turn(wheel, float4x4(rotationY: sway) * float4x4(rotationX: 0.22 * cos(t * 0.7)) * float4x4(rotationZ: -t * (0.45 + 0.9 * out)))
            }
        }

        // The heart of the spear, from Mk III: a small fire in the split of its blade, wherever the spear is.
        if cannon >= 3 {
            let blade = m.spearFlying.map { (at: $0.at, tip: $0.tip) } ?? (at: p.spear.translation, tip: -normalize(p.spear.transformDir(float3(0, 0, 1))))
            let heart = blade.at + blade.tip * (3.55 * k)
            let beat = 0.8 + 0.2 * sin(t * 3.1) * sin(t * 1.3)
            let color = cannon == Mech.tideMark ? float4(0.1, 1.0, 1.9, 0) : float4(0.5, 1.2, 3.2, 0)
            addFlash(to: &f.particles, at: heart, size: cannon == Mech.tideMark ? 1.15 : 0.85, right: right, up: up, color: color * (0.45 * beat))
            f.lights.append(DynamicLight(position: heart, radius: 9, color: float3(color.x, color.y, color.z) * beat))
        }
    }

    /// What its bubble's mark adds to the dome over it (`addBubble`), in the dome's own lines: at Mk II lines winding
    /// up it both ways, at Mk III a crown standing on it, at Mk IV waves running round it.
    func addBubbleMarks(_ f: RenderFrame, mark: Int, centre c: float3, radius R: Float, line: float4) {
        guard mark >= 2 else { return }
        let t = f.time
        func at(_ around: Float, _ rise: Float, _ grow: Float = 1) -> float3 {
            c + float3(cos(around) * cos(rise), sin(rise), sin(around) * cos(rise)) * (R * grow)
        }
        // Winding up it, both ways.
        for way: Float in [-1, 1] {
            for j in 0..<4 {
                let a = Float(j) / 4 * 2 * .pi + way * t * 0.15
                var prev = at(a, 0)
                for s in 1...12 {
                    let x = Float(s) / 12
                    let q = at(a + way * x * 2.2, x * 1.22)
                    addBeamQuad(f, from: prev, to: q, width: 0.08, color: line * 0.7)
                    prev = q
                }
            }
        }
        guard mark >= 3 else { return }
        // The crown: points standing out of the dome's highest ring, every other one taller.
        let spin = t * 0.22
        let n = 12
        for j in 0..<n {
            let a = Float(j) / Float(n) * 2 * .pi + spin, half = Float.pi / Float(n)
            let tip = at(a + half, 1.22, j % 2 == 0 ? 1.22 : 1.13)
            addBeamQuad(f, from: at(a, 1.22), to: tip, width: 0.24, color: line * 1.6)
            addBeamQuad(f, from: tip, to: at(a + 2 * half, 1.22), width: 0.24, color: line * 1.6)
        }
        guard mark >= Mech.tideMark else { return }
        // The tide: waves running round it, one over the other, against each other.
        for (k, rise) in [Float(0.14), 0.47, 0.78].enumerated() {
            let way: Float = k % 2 == 0 ? 1 : -1
            let n = 72
            func wave(_ j: Int) -> float3 {
                let a = Float(j) / Float(n) * 2 * .pi
                return at(a, rise + 0.05 * sin(a * 6 + way * t * 2.2) + 0.025 * sin(a * 4 - way * t * 1.3))
            }
            for j in 0..<n { addBeamQuad(f, from: wave(j), to: wave(j + 1), width: 0.24, color: line * 1.5) }
        }
    }
}
