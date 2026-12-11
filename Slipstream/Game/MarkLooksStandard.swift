import simd

/// The first mech's upgrades as drawn (`MechMarkLooks.swift`), past the parts that hang on its own: the blade that slides
/// out of its sword as it swings, its thrusters' fire, the tide's shimmer.
extension Presenter {
    func addMarksStandard(_ f: RenderFrame, _ m: Mech, _ p: Mech.Pose, _ look: MechLook, put: (Model, float4x4) -> Void, right: float3, up: float3) {
        // The sword's inner blade: shut in the outer one while it is folded, run out to the mark's reach as it swings.
        let sword = m.mark(.sword)
        if sword >= 2, let tip = look.extra("sword_tip_\(sword)", m) {
            let out = saturate((m.bladeOut - 0.35) / 0.65)
            let slide = (tip.points["slide"] ?? .zero) * (Mech.size * out * out * (3 - 2 * out))
            put(tip.model, tip.matrix(m.blade(p).hinge * float4x4(translation: slide)))
        }
        // On the tide, the light in its seams swells and sinks like water under it.
        if m.tide {
            let swell = 0.85 + 0.15 * sin(f.time * 2.1 + Float(m.id)) + 0.06 * sin(f.time * 5.3)
            for i in Swift.max(0, f.items.count - 30)..<f.items.count where f.items[i].model.emissiveMark4 { f.items[i].glow = swell }
        }
    }

    /// Its thrusters dashing: a flame out of each nozzle its marks gave it. False if it has none to say where.
    func addJetsStandard(_ f: RenderFrame, _ m: Mech, _ p: Mech.Pose, right: float3, up: float3) -> Bool {
        let mark = m.mark(.boost)
        guard mark > 0, let boost = mechLook?.extra("boost_\(mark)", m) else { return false }
        let k = Mech.size
        let hot = mark >= 4 ? float4(0.6, 3.6, 9, 0) : float4(3, 5, 9, 0)
        for (name, at) in boost.points where name.hasPrefix("nozzle") {
            // (As `NDIR` and `UPDIR` in `Tools/build_mech_standard_marks.py`.)
            let low = name == "nozzle0" || name == "nozzle1"
            let dir = normalize(p.torso.transformDir(float3(0, low ? -0.55 : -0.42, 1)))
            let mouth = p.torso.transformPoint(at * k)
            let flicker = 0.85 + 0.15 * sin(f.time * 53 + at.x * 9 + at.y * 5)
            for j in 0..<3 {
                let t = Float(j)
                addFlash(to: &f.particles, at: mouth + dir * (0.05 + 0.3 * t) * k * flicker, size: (0.34 - 0.08 * t) * k, right: right, up: up,
                         color: hot * (flicker * (1 - 0.28 * t)))
            }
        }
        f.lights.append(DynamicLight(position: p.torso.transformPoint(float3(0, 0.9, 2.1) * k), radius: 14, color: float3(1.5, 4, 9)))
        return true
    }

    /// The sword's streak as it cuts: its edge's colour, by its mark, and on Mk III the arc jumping along it.
    func addSwordStreak(_ f: RenderFrame, _ m: Mech, hinge: float4x4, right: float3, up: float3) {
        let mark = m.mark(.sword)
        let length = Mech.swordLength + m.bladeReach
        let color = mark >= 4 ? float4(0.5, 4, 10, 0) : mark == 3 ? float4(5, 3, 10, 0) : mark == 2 ? float4(11, 6.5, 2.2, 0) : float4(9, 6, 3, 0)
        addFlash(to: &f.particles, at: hinge.transformPoint(float3(0, 0, -length)), size: 0.55 * Mech.size, right: right, up: up, color: color)
        addFlash(to: &f.particles, at: hinge.transformPoint(float3(0, 0, -length * 0.6)), size: 0.35 * Mech.size, right: right, up: up, color: color * 0.67)
        guard mark >= 3 else { return }
        // A jagged line of light from the root to the tip, struck anew thirty times a second.
        let beat = floor(f.time * 30)
        func jag(_ j: Int) -> float3 {
            let a = sin(beat * 12.9 + Float(j) * 78.2) * 43758.5, b = sin(beat * 39.3 + Float(j) * 11.1) * 24634.6
            return float3(a - floor(a) - 0.5, b - floor(b) - 0.5, 0) * 1.6
        }
        var from = hinge.transformPoint(float3(0, -0.9, -2))
        for j in 1...7 {
            let to = hinge.transformPoint(float3(0, -0.9 + 0.8 * Float(j) / 7, -2 - (length - 2) * Float(j) / 7) + (j < 7 ? jag(j) : .zero))
            addBeamQuad(f, from: from, to: to, width: 0.16, color: color)
            from = to
        }
        f.lights.append(DynamicLight(position: hinge.transformPoint(float3(0, 0, -length * 0.7)), radius: 14, color: float3(color.x, color.y, color.z) * 0.7))
    }

    /// The cannon's flash: bigger and whiter with its marks, out where their barrels end.
    func addCannonFlashStandard(_ f: RenderFrame, _ m: Mech, _ p: Mech.Pose, right: float3, up: float3) {
        let mark = m.mark(.cannon)
        let k = Mech.size
        let tip = p.armR.transformPoint(Mech.gunMuzzle - float3(0, 0, [0, 0, 0.08, 0.15, 0.18][Swift.min(mark, 4)] * k))
        let size: Float = [0.45, 0.45, 0.55, 0.65, 0.75][Swift.min(mark, 4)] * k
        let color = mark >= 4 ? float4(2.4, 6, 11, 0) : mark == 3 ? float4(9, 8, 4.6, 0) : mark == 2 ? float4(8, 5.6, 2.6, 0) : float4(7, 4.4, 1.8, 0)
        addFlash(to: &f.particles, at: tip, size: size, right: right, up: up, color: color)
        if mark >= 2 {
            let ahead = normalize(p.armR.transformDir(float3(0, 0, -1)))
            addFlash(to: &f.particles, at: tip + ahead * 0.3 * k, size: size * 0.55, right: right, up: up, color: color)
        }
        f.lights.append(DynamicLight(position: tip, radius: 20, color: mark >= 4 ? float3(4, 8, 13) : float3(9, 6, 3)))
    }
}

private extension Model {
    /// One of the first mech's tide parts.
    var emissiveMark4: Bool { name.hasPrefix("mech_mk_") && name.hasSuffix("_4") }
}
