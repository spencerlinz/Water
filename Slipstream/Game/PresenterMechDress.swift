import Foundation
import simd

/// What the shader works a mech's surface over with (`Shaders/Gfx/Mech.msl`): which livery each drawn part wears, how muddy
/// it gets and where it is sooted. Told from the part's own model by name, once each.
extension Presenter {
    /// `DrawUniforms.mech.x`.
    enum MechCoat: Float {
        case standard = 1, anvil, sylvara, gabriel, phasm, seeker, raijin
        /// Inside a cab, whoever's.
        case inside = 8
        /// Capes and tabards.
        case cloth = 9
        /// Panes, from outside.
        case glass = 10
        /// Blades: bare, honed steel.
        case blade = 11
        /// Rails, rungs, cans and cable: no plates to them.
        case kit = 12
    }

    /// Which of the shader's `MECH_SCREENS` (`Shaders/Gfx/MechScreens.msl`) are in which part: the first, and how many.
    static let mechScreens: [String: (Int, Int)] = [
        "mech_cockpit": (0, 3), "mech_dash": (3, 19), "anvil_cockpit": (22, 2), "anvil_dash": (24, 15), "sylvara_cockpit": (39, 2),
        "sylvara_dash": (41, 22), "cleric_cockpit": (63, 23), "phasm_hatch_dash": (86, 13), "phasm_cab": (99, 4), "raijin_lid_in": (103, 1),
        "raijin_cockpit": (104, 24), "seeker_hatch_dash": (128, 23), "seeker_cab": (151, 1)]

    struct MechDress {
        var coat: Float
        var mud: Float
        var soot: float4
        /// About how far its skin is from its upright middle, sixteenths of a metre: how far round to cut its plates.
        var round: Float = 0
    }

    /// Everything `addMech` has just drawn, from `first` on.
    func dressMech(_ f: RenderFrame, _ m: Mech, from first: Int) {
        guard first < f.items.count else { return }
        let s = sin(Float(m.id) * 12.9898 + 4.1) * 43758.5453
        let seed = s - floor(s)
        let readings = mechReadings(m)
        let hurt = m.wrecked ? 1 : saturate(1 - m.health / Swift.max(m.maxHealth, 1))
        for i in first..<f.items.count {
            guard let d = mechDress(f.items[i].model, m.kind) else { continue }
            f.items[i].mech = float4(d.coat, d.round + seed * 0.98, d.coat == MechCoat.inside.rawValue ? 0 : hurt, d.mud)
            f.items[i].mechSoot = d.soot
            if d.coat == MechCoat.inside.rawValue {
                // Its displays show how it is (`Shaders/Gfx/MechCab.msl`): only what its pilot's own HUD tells them.
                f.items[i].mech.z = m.pitch
                f.items[i].mechSoot = readings
            }
        }
        // The pane its pilot looks out through is drawn last, for what is on it: never in the way (`cab_glass_fs`).
        guard glassHidden == m.id else { return }
        guard let at = f.items[first...].firstIndex(where: { $0.mech.x == MechCoat.glass.rawValue }) else { return }
        var pane = f.items.remove(at: at)
        // Which displays are mirrored in it, how far their part is from its own, and how big it is.
        let desks = f.items[first...].filter { $0.mech.x == MechCoat.inside.rawValue && $0.mech.w > 0 }
        if let desk = desks.max(by: { $0.mech.w.truncatingRemainder(dividingBy: 1) < $1.mech.w.truncatingRemainder(dividingBy: 1) }) {
            let off = (desk.matrix.inverse * pane.matrix).columns.3
            pane.tint = float4(off.x, off.y, off.z, 1)
            pane.mech.w = desk.mech.w
        }
        let size = pane.model.bounds.size
        pane.baked = float4(size.x * 0.5, size.y, size.z, 0)
        f.cabGlass.append(pane)
    }

    /// Low on armour (when its cab's alarm sounds, `MechSounds`): now and then one of its joints shorts out in a spray of
    /// sparks, and a thin smoke comes off its back. Told from the clock and its number alone, never from the game's own dice.
    /// Nothing for whoever is in its seat, nor of one that is hidden.
    func addMechHurt(_ f: RenderFrame, _ m: Mech, _ p: Mech.Pose, right: float3, up: float3) {
        let left = m.health / Swift.max(m.maxHealth, 1)
        guard left < 0.35, m.health > 0, !m.wrecked, m.landed, glassHidden != m.id, !m.inVoid, !(m.isPhasm && m.phasm.cloak > 0),
              length(m.shownPos - f.eye) < 220 else { return }
        func dice(_ a: Int, _ b: Int) -> Float { let s = sin(Float(a % 4096) * 12.9898 + Float(b) * 78.233 + Float(m.id % 97) * 3.7) * 43758.5453; return s - floor(s) }
        let bad = 1 - left / 0.35                      // 0 to 1
        let joints = [p.armR, p.armL, p.thigh[0], p.thigh[1], p.shin[0], p.shin[1]].map { $0.transformPoint(.zero) }
        // Two at it by turns, each with a burst every second or so, the more often the worse it is.
        for k in 0..<2 {
            let every: Float = 1.5 - 0.7 * bad
            let t = f.time / every + Float(k) * 0.43 + Float(m.id % 7) * 0.31
            let n = Int(t), age = (t - floor(t)) * every
            guard age < 0.6, dice(n, k) < 0.55 + 0.4 * bad else { continue }
            let at = joints[Int(dice(n, k + 3) * 5.999)]
            if age < 0.09 {
                addFlash(to: &f.particles, at: at, size: 0.35 + 0.5 * dice(n, k + 5), right: right, up: up, color: float4(3.2, 4.2, 6, 0))
                if length(at - f.eye) < 60 { f.lights.append(DynamicLight(position: at, radius: 9, color: float3(2.4, 3.2, 5))) }
            }
            for i in 0..<9 {
                let life = 0.22 + 0.36 * dice(n * 31 + i, k + 7)
                guard age < life else { continue }
                let a = dice(n * 17 + i, k + 11) * 6.2832, out = 2.5 + 4 * dice(n * 13 + i, k + 13)
                let v = float3(cos(a) * out, 1 + 4.5 * dice(n * 7 + i, k + 17), sin(a) * out)
                let here = at + v * age + float3(0, -4.9 * age * age, 0)
                let way = v + float3(0, -9.8 * age, 0)
                let along = way * 0.028, side = normalize(cross(way, here - f.eye)) * 0.018
                let hot = 1 - age / life, c = float3(9, 4.2, 1.2) * hot
                func q(_ x: float3, _ s: Float, _ t: Float) -> ParticleVertex {
                    ParticleVertex(px: x.x, py: x.y, pz: x.z, u: s, v: t, mode: 0, r: c.x, g: c.y, b: c.z, a: 0)
                }
                let e0 = q(here - along + side, 0, 0), e1 = q(here + along + side, 1, 0), e2 = q(here + along - side, 1, 1), e3 = q(here - along - side, 0, 1)
                f.particles.append(contentsOf: [e0, e1, e2, e0, e2, e3])
            }
        }
        // The smoke: a dozen puffs one above another, thinning as they rise and lean with the wind.
        let from = p.torso.transformPoint(float3(0, 0.9, 0.55) * Mech.size)
        for i in 0..<12 {
            let t = (f.time * 0.42 + Float(i) / 12 + Float(m.id % 5) * 0.2), age = t - floor(t)
            let n = Int(t) * 12 + i
            let drift = float3(age * (1.2 + 0.8 * dice(n, 21)), age * 7.5, age * (0.6 - 0.9 * dice(n, 23)))
            let a = 0.30 * (0.45 + 0.55 * bad) * smoothstep(0, 0.12, age) * (1 - age) * (1 - age), g: Float = 0.022 + 0.03 * age
            addFlash(to: &f.particles, at: from + drift, size: 0.5 + 2.1 * age, right: right, up: up, color: float4(g * a, g * a, g * a, a))
        }
    }

    /// Its armour (0 to 1), the way it faces, its speed over the ground (metres a second) and how ready its four systems
    /// are, as its slots on the HUD have them (`HUDRoyale.drawMech`), six bits each.
    private func mechReadings(_ m: Mech) -> float4 {
        let r: [Float]
        switch m.kind {
        case .standard: r = [m.dashes / Swift.max(m.dashCharges, 1), m.overheated ? m.heat : 1 - m.heat, 1 - m.rocketCool / m.rocketLoadTime,
                             m.swingT > 0 ? 0 : 1 - m.swingCool / Mech.swingCooldown]
        case .anvil: r = [m.dashes / Swift.max(m.dashCharges, 1), m.venting > 0 ? 1 - m.venting / Mech.ventTime : 1 - m.heat,
                          1 - m.rocketCool / m.rocketLoadTime, m.swingT > 0 ? 0 : 1 - m.swingCool / Mech.smashRest]
        case .sylvara: r = [m.fuel, m.chargeT > 0 ? m.chargeT / m.chargeTime : 1 - m.rocketCool / Mech.sniperReload,
                            m.ultraT > 0 ? m.ultraT / Mech.ultraCharge : 1 - m.ultraCool / Swift.max(m.ultraRest, 1), 1]
        case .phasm:
            let st = m.phasm
            r = [1 - st.blinkCool / m.blinkRest, Float(st.ammo) / Float(m.pistolRounds), st.clusters >= m.clusterCarry ? 1 : st.clusterT / m.clusterEvery,
                 st.cloak > 0 ? st.cloak : st.cloakWait > 0 ? 0 : saturate(st.stillT / m.cloakStill)]
        case .raijin:
            let st = m.raijin
            r = [st.moveT > 0 ? 1 : 1 - st.comboCool / Mech.comboRest, st.charge, m.raijinLaser ? st.charge : 0, 1 - st.voidCool / Mech.raijinVoidCool]
        case .seeker:
            let st = m.seeker
            r = [st.tearT > 0 ? st.tearT / Mech.tearTime : st.rock != 0 ? 1 : 0, st.punchT > 0 || st.swingT > 0 ? 0 : 1 - st.punchCool / Mech.punchRest,
                 st.shoveT > 0 ? 0 : 1 - st.shoveCool / Mech.shoveCooldown, st.graspT > 0 ? st.graspT / m.graspLasts : 1 - st.graspCool / m.graspRest]
        case .cleric:
            r = [m.spear.phase == .hand ? 1 - m.spearCool / m.spearRest : 0, 1 - m.jabCool / Mech.jabRest, m.guardEase,
                 m.bubbleT > 0 ? m.bubbleHP / m.bubbleHold : 1 - m.bubbleCool / m.bubbleRest]
        }
        var packed: Float = 0
        for (i, v) in r.enumerated() { packed += Float(Int((v.isFinite ? saturate(v) : 0) * 63 + 0.5) << (6 * i)) }
        let over = float3(m.vel.x, 0, m.vel.z)
        return float4(saturate(m.health / Swift.max(m.maxHealth, 1)), m.yaw, length(over), packed)
    }

    private func mechDress(_ model: Model, _ kind: Mech.Kind) -> MechDress? {
        let key = ObjectIdentifier(model)
        if let d = MechDressCache.shared.kept[key] { return d.coat > 0 ? d : nil }
        var d = MechDress(coat: 0, mud: 0, soot: .zero)
        let name = model.name
        func has(_ words: String...) -> Bool { words.contains { name.contains($0) } }
        let own: [Mech.Kind: (String, MechCoat)] = [.standard: ("mech_", .standard), .anvil: ("anvil_", .anvil), .sylvara: ("sylvara_", .sylvara),
                                                    .cleric: ("cleric_", .gabriel), .phasm: ("phasm_", .phasm), .seeker: ("seeker_", .seeker), .raijin: ("raijin_", .raijin)]
        if let (prefix, coat) = own[kind], name.hasPrefix(prefix), !has("seeker_rock", "_trail", "_tendril", "seeker_coil", "_bomblet", "_cluster") {
            d.coat = coat.rawValue
            if has("_glass") {
                d.coat = MechCoat.glass.rawValue
                // About where the eye behind it is.
                d.soot = float4(model.bounds.center.x, model.bounds.center.y, model.bounds.max.z + 0.25, 0)
            } else if has("_cockpit", "_dash", "_cab", "_lid_in") { d.coat = MechCoat.inside.rawValue
            } else if has("_cape", "_tabard") { d.coat = MechCoat.cloth.rawValue
            } else if has("_kit") { d.coat = MechCoat.kit.rawValue
            } else if has("_sword", "_katana") { d.coat = MechCoat.blade.rawValue }
            // Its feet and shins wade through it; the rest is splashed.
            if d.coat == MechCoat.kit.rawValue { d.mud = has("_foot", "_shin") ? 0.4 : 0
            } else if has("_foot", "_boot") { d.mud = 1 } else if has("_shin") { d.mud = 0.66 } else if has("_claw", "_cape", "_tabard") { d.mud = 0.45
            } else if has("_thigh") { d.mud = 0.2 }
            // Soot: round a muzzle at its front end, or a nozzle at its back.
            let b = model.bounds, c = b.center
            d.round = Swift.min(((b.size.x + b.size.z) * 0.25 * Mech.size * 16).rounded(.down), 255)
            if d.coat == MechCoat.kit.rawValue {
            } else if has("_barrels", "_pistol", "_arm_rifle") { d.soot = float4(c.x, name.hasSuffix("rifle") ? b.max.y * 0.7 : c.y, b.min.z, 1.7)
            } else if has("_arm_gun", "_arm_rockets", "_pod", "_fist") { d.soot = float4(c.x, c.y, b.min.z, 1.3)
            } else if has("_boost", "_jets") { d.soot = float4(c.x, c.y, b.max.z, 1.8)
            } else if has("mech_torso", "anvil_hull", "sylvara_torso") { d.soot = float4(c.x, c.y * 0.9, b.max.z, 2.0) }
        }
        if d.coat == MechCoat.inside.rawValue, let (from, count) = Presenter.mechScreens[name] { d.mud = Float(from) + Float(count) / 64 }
        MechDressCache.shared.kept[key] = d
        return d.coat > 0 ? d : nil
    }
}

/// How each part's model is dressed, kept by model.
final class MechDressCache {
    static let shared = MechDressCache()
    var kept: [ObjectIdentifier: Presenter.MechDress] = [:]
}
