import Foundation
import simd

extension Presenter {
    /// RAIJIN (`MechRaijin.swift`): its parts as posed and what its armour's marks put on it, its blue eyes; the katana's
    /// lightning, brighter as it cuts; the ring in its chest lit as it charges, and the beam out of it.
    func addRaijin(_ f: RenderFrame, _ m: Mech, _ p: Mech.Pose, put: (Model, float4x4) -> Void, right: float3, up: float3) {
        let k = Mech.size
        if let look = raijinLook {
            addPiece(look, m, "pelvis", p.pelvis, put)
            addPiece(look, m, "torso", p.torso, put)
            for i in 0..<2 {
                addPiece(look, m, "thigh", p.thigh[i], side: i, put)
                addPiece(look, m, "shin", p.shin[i], side: i, put)
                addPiece(look, m, "foot", p.foot[i], side: i, put)
            }
            addPiece(look, m, "upper_arm_r", p.armR, put)
            addPiece(look, m, "upper_arm_l", p.armL, side: 1, put)
            addPiece(look, m, "forearm_r", p.fore[0], put)
            addPiece(look, m, "forearm_l", p.fore[1], side: 1, put)
            addPiece(look, m, "katana", p.spear, put)
            addPiece(look, m, "tabard", p.tabard, put)
            addPiece(look, m, "cape", p.cape, put)
        } else {
            // The parts not made yet: blocks the size of them.
            func block(_ frame: float4x4, _ centre: float3, _ size: float3) {
                put(unitCube, frame * float4x4(translation: centre * k) * float4x4(scale: size * k) * float4x4(translation: float3(0, 0, -0.5)))
            }
            block(p.pelvis, float3(0, 0.1, 0.25), float3(1.0, 0.45, 0.5))
            block(p.torso, float3(0, 0.75, 0.35), float3(1.3, 1.3, 0.7))
            block(p.torso, float3(0, 1.6, 0.15), float3(0.5, 0.5, 0.5))
            for i in 0..<2 {
                block(p.thigh[i], float3(0, -0.52, 0.2), float3(0.4, 1.05, 0.4))
                block(p.shin[i], float3(0, -0.54, 0.18), float3(0.34, 1.08, 0.36))
                block(p.foot[i], float3(0, -0.12, -0.25), float3(0.4, 0.22, 0.8))
                block(i == 0 ? p.armR : p.armL, float3(0, -0.46, 0.15), float3(0.32, 0.92, 0.32))
                block(p.fore[i], float3(0, -0.42, 0.14), float3(0.28, 0.85, 0.28))
            }
            block(p.spear, float3(0, 0, -1.25 + 0.3), float3(0.05, 0.12, 2.5))
            block(p.tabard, float3(0, -0.5, 0.03), float3(1.0, 1.0, 0.06))
            block(p.cape, float3(0, -0.47, 0.03), float3(1.0, 0.95, 0.06))
        }
        guard !m.wrecked else { return }
        let st = m.raijin
        let glow = 0.85 + 0.15 * sin(f.time * 2.7 + Float(m.id))
        // Its eyes: a faint, steady blue in the slits, not a glare.
        for side: Float in [-1, 1] {
            let eye = p.torso.transformPoint(float3(0.11 * side, 1.58, -0.36) * k)
            addFlash(to: &f.particles, at: eye, size: 0.18, right: right, up: up, color: float4(0.08, 0.3, 0.9, 0) * glow)
        }
        // The ring: dim, filling with light as it charges, throbbing when it's full.
        let core = m.corePoint(p)
        let full = st.charge >= 1 && st.laserT <= 0
        let throb: Float = full ? 0.75 + 0.25 * sin(f.time * 9) : 1
        let lit = (0.15 + 0.85 * st.charge) * throb
        addFlash(to: &f.particles, at: core, size: (0.5 + 0.5 * st.charge) * k, right: right, up: up, color: float4(1, 4, 12, 0) * lit)
        f.lights.append(DynamicLight(position: core + p.torso.transformDir(float3(0, 0, -1)) * 2, radius: 6 + 14 * st.charge,
                                     color: float3(1.5, 4, 12) * lit))
        // The katana: cold steel, until it strikes something; then lightning bursts along it and dies away (and runs
        // along it the while it heals).
        let (grip, tip) = m.katana(p)
        let blade = tip - grip, bladeLen = length(blade)
        let healing = st.healT > 0
        let burn = healing ? 1 : saturate(st.flash / Mech.bladeFlash)
        if burn > 0 {
            let color = healing ? float4(0.5, 3, 2, 0) : float4(1.2, 4, 12, 0) * (1.6 * burn * burn)
            let beat = floor(f.time * 24)
            func jag(_ j: Int) -> float3 {
                let a = sin(beat * 12.9 + Float(j) * 78.2 + Float(m.id)) * 43758.5, b = sin(beat * 39.3 + Float(j) * 11.1) * 24634.6
                let c = sin(beat * 7.7 + Float(j) * 3.3) * 1934.1
                return float3(a - floor(a) - 0.5, b - floor(b) - 0.5, c - floor(c) - 0.5) * 1.4
            }
            // Two arcs crackling round the blade, meeting at the tip.
            let start = Mech.katanaTsuba * k / bladeLen
            for strand in 0..<2 {
                var from = grip + blade * start
                for j in 1...6 {
                    let at = start + (1 - start) * Float(j) / 6
                    let to = grip + blade * at + (j < 6 ? jag(j + strand * 7) : .zero)
                    addBeamQuad(f, from: from, to: to, width: 0.12 * Swift.max(burn, 0.4), color: color)
                    from = to
                }
            }
            if !healing { addFlash(to: &f.particles, at: tip, size: 0.35 * k * burn, right: right, up: up, color: color) }
            f.lights.append(DynamicLight(position: grip + blade * 0.6, radius: 16 * burn, color: float3(color.x, color.y, color.z) * 0.6))
        }
        // Healing: light running down the upheld blade into it, and its ring blazing.
        if healing {
            let flow = f.time * 3 - floor(f.time * 3)
            for j in 0..<3 {
                let t = 1 - (flow + Float(j) / 3).truncatingRemainder(dividingBy: 1)
                addFlash(to: &f.particles, at: grip + blade * t, size: 0.22 * k, right: right, up: up, color: float4(0.6, 4, 2.5, 0))
            }
            let swell = sin(.pi * saturate(st.healT / Mech.raijinHealTime))
            addFlash(to: &f.particles, at: core, size: (0.3 + 0.3 * swell) * k, right: right, up: up, color: float4(0.6, 3.5, 2.8, 0) * (0.5 + swell))
            f.lights.append(DynamicLight(position: core, radius: 8 + 10 * swell, color: float3(0.8, 4, 3) * (0.4 + 0.6 * swell)))
        }
        // The beam.
        if st.laserT > 0 {
            let (a, b) = game.beamLine(m)
            let flicker = 0.85 + 0.15 * sin(f.time * 40 + Float(m.id))
            let rise = saturate(st.laserT / 0.25) * (1 - saturate((st.laserT - m.beamTime + 0.4) / 0.4))
            addBeamQuad(f, from: a, to: b, width: Mech.beamWidth * 1.4 * rise, color: float4(0.6, 2.2, 8, 0) * flicker)
            addBeamQuad(f, from: a, to: b, width: Mech.beamWidth * 0.6 * rise, color: float4(1.2, 3.6, 9, 0) * flicker)
            addBeamQuad(f, from: a, to: b, width: Mech.beamWidth * 0.2 * rise, color: float4(4, 6, 10, 0))
            addFlash(to: &f.particles, at: a, size: 0.55 * k * rise, right: right, up: up, color: float4(1.5, 4, 9, 0) * flicker)
            let d = normalize(b - a)
            for j in 0..<6 {
                let at = a + d * (12 + Float(j) * 45 + (f.time * 260).truncatingRemainder(dividingBy: 45))
                f.lights.append(DynamicLight(position: at, radius: 22, color: float3(2, 6, 16) * rise))
            }
        }
    }
}
