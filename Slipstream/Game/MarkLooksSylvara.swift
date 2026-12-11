import simd

/// The Sylvara mech's upgrades as drawn (`MechMarkLooks.swift`), past the parts that hang on its own: its second pair of
/// wings (Mk III) and its third (on the tide), opening as it flies and beating after the first; their jets; the rifle's
/// coils coming alight one by one as it charges; and on the tide, water running out along its wings.
extension Presenter {
    /// Where its second and third wings turn, on the torso (the right's; the left's its mirror), as
    /// `Tools/build_mech_sylvara_marks.py` made them.
    private static let wing2Root = float3(0.2, 0.5, 0.26) * Mech.size
    private static let wing3Root = float3(0.13, 0.2, 0.2) * Mech.size
    /// Where its charging coils are down the barrel, from the right shoulder, and how far out: caged (Mk II), then rings
    /// round it (Mk III, Mk IV).
    private static let coilsAt: [[(z: Float, r: Float)]] = [[(-1.88, 0.075), (-2.14, 0.075), (-2.4, 0.075)], [(-1.98, 0.25), (-2.36, 0.215)],
                                                            [(-1.92, 0.29), (-2.26, 0.255), (-2.58, 0.22)]]

    func addMarksSylvara(_ f: RenderFrame, _ m: Mech, _ p: Mech.Pose, _ look: MechLook, put: (Model, float4x4) -> Void, right: float3, up: float3) {
        let k = Mech.size
        let boost = m.mark(.boost), gun = m.mark(.cannon)
        let wet = boost >= Mech.tideMark
        let flying = m.aloft || m.speed > m.spec.runSpeed + 2
        let power: Float = m.thrust ? 1 : 0.55

        // The wings it has unfolded: swept back and drooped on the ground, spread as it flies, each pair's beat coming
        // a little after the one above it.
        let spread = saturate(m.wings)
        let fold = 1 - spread
        for i in 0..<2 {
            let s: Float = i == 0 ? 1 : -1
            let n = i == 0 ? "r" : "l"
            let mirror = float3(s, 1, 1)
            func hinge(_ root: float3, sweep: Float, droop: Float, beat: Float) -> float4x4 {
                p.torso * float4x4(translation: root * mirror) * float4x4(rotationY: -s * sweep * fold)
                    * float4x4(rotationZ: -s * (droop * fold + Mech.landWings * m.landingDip - beat * spread))
            }
            if let w = look.extra("wing2_\(n)_\(Swift.min(boost, 4))", m) {
                let frame = hinge(Presenter.wing2Root, sweep: 0.22, droop: 0.14, beat: sin(m.flap - 0.7) * 0.1 + 0.08)
                put(w.model, w.matrix(frame))
                if flying, let jet = w.points["jet"] {
                    flame(f, frame.transformPoint(jet * k), normalize(frame.transformDir(float3(s * 0.12, -0.72, 0.68))), 0.15, power, wet, right, up)
                }
            }
            if let w = look.extra("wing3_\(n)", m) {
                put(w.model, w.matrix(hinge(Presenter.wing3Root, sweep: 0.15, droop: 0.12, beat: sin(m.flap - 1.4) * 0.12)))
            }
            guard boost >= 2 else { continue }
            let pinion = look.extra("pinions_\(n)_\(Swift.min(boost, 4))", m)
            guard let end = pinion?.points["tip"] else { continue }
            let tip = p.wing[i].transformPoint(end * k), hub = p.wing[i].transformPoint(float3(s * 0.3, 0.1, 0.06) * k)
            // Vapour off the wingtips at speed.
            let v = length(m.vel)
            if m.aloft, v > 6 {
                let back = m.vel / -v, long = Swift.min(v * 0.16, 4)
                let color = (wet ? float4(0.05, 0.5, 0.9, 0) : float4(0.35, 0.5, 0.7, 0)) * saturate((v - 6) / 8)
                addBeamQuad(f, from: tip, to: tip + back * long * 0.5, width: 0.1, color: color)
                addBeamQuad(f, from: tip + back * long * 0.5, to: tip + back * long, width: 0.16, color: color * 0.4)
            }
            // The tide: water running out along the wing.
            if wet {
                for j in 0..<2 {
                    let t = fmod(f.time * 0.45 + Float(j) * 0.5 + Float(i) * 0.23, 1)
                    addFlash(to: &f.particles, at: hub + (tip - hub) * t, size: 0.22 + 0.2 * t, right: right, up: up,
                             color: float4(0.03, 0.35, 0.7, 0) * sin(t * .pi))
                }
            }
        }

        // The coils, coming alight down the barrel as the rifle charges, the muzzle's last.
        if gun >= 2, m.chargeT > 0 {
            let rings = Presenter.coilsAt[Swift.min(gun, 4) - 2]
            let t = saturate(m.chargeT / m.chargeTime) * Float(rings.count)
            let color = (gun >= Mech.tideMark ? float4(0.15, 1.9, 3.4, 0) : float4(0.7, 1.9, 5, 0))
            for (j, c) in rings.enumerated() {
                let on = saturate(t - Float(j))
                guard on > 0 else { continue }
                let flicker = 0.8 + 0.2 * sin(f.time * 61 + Float(j) * 2)
                for q in 0..<6 {
                    let a = Float(q) / 6 * 2 * .pi + f.time * 5
                    addFlash(to: &f.particles, at: p.armR.transformPoint(float3(-0.2 + cos(a) * c.r, -0.1 + sin(a) * c.r, c.z) * k),
                             size: (0.1 + 0.12 * on) * k * 0.5, right: right, up: up, color: color * on * flicker)
                }
            }
            f.lights.append(DynamicLight(position: p.armR.transformPoint(float3(-0.2, 0.2, -2.1) * k), radius: 9,
                                         color: float3(0.8, 2.4, 6) * saturate(t / Float(rings.count))))
        }
    }

    /// A jet's flame: a hot mouth, and a tongue of blue (aqua on the tide) drawn out behind it.
    func flame(_ f: RenderFrame, _ at: float3, _ dir: float3, _ size: Float, _ power: Float, _ wet: Bool, _ right: float3, _ up: float3) {
        let k = Mech.size
        let flicker = 0.85 + 0.15 * sin(f.time * 53 + at.x * 3)
        let color = wet ? float4(0.05, 0.7, 1.4, 0) : float4(0.25, 0.7, 2, 0)
        addFlash(to: &f.particles, at: at, size: size * k * power * flicker * 0.8, right: right, up: up, color: color * 1.4)
        let long = size * (4 + 4 * power) * k * flicker
        addBeamQuad(f, from: at, to: at + dir * long * 0.5, width: size * 0.4 * k, color: color)
        addBeamQuad(f, from: at + dir * long * 0.4, to: at + dir * long, width: size * 0.22 * k, color: color * 0.35)
    }
}
