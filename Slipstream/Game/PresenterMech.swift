import Foundation
import Metal
import simd

/// A mech's drawn parts (`Tools/build_mech.py`, `Tools/build_mech_anvil.py`), read with the file its kind names
/// (`Mech.Spec.parts`: `Assets/models/mech_parts.json`, `anvil_parts.json`), which says where each part's joint ended up
/// when the loader re-centred it, and where its other joints and muzzles are.
struct MechLook {
    struct Part {
        var model: Model
        /// The joint, in the part as loaded.
        var pivot: float3
        /// Named points (joints, muzzles) in the part's own frame, the joint at the origin.
        var points: [String: float3]

        /// Placed with its joint at `frame`.
        func matrix(_ frame: float4x4) -> float4x4 { frame * float4x4(scale: float3(repeating: Mech.size)) * float4x4(translation: -pivot) }
    }

    var parts: [String: Part]
    /// The sword (`Tools/build_suit_kit.py`, `Assets/models/mech_sword.json`): the blade, its hinge in the blade as
    /// loaded, where the hinge sits on the left arm (from its joint), and the bracket it turns in.
    struct Sword {
        var blade: Model
        var hinge: float3
        var mountOnArm: float3
        var bracket: Model?
        var bracketHinge: float3
    }
    var sword: Sword?
    /// What its upgrades' marks put on it, by the part they hang on, and what hangs on none (`MechMarkLooks.swift`).
    var hung: [String: [Fitting]] = [:]
    var loose: [String: Fitting] = [:]
    /// Rails, rungs, cable and stowage on its own parts, by part (`Tools/gfx/make_mech_kits.py`): only to be seen.
    var kits: [String: Part] = [:]

    /// The parts each kind can't be drawn without.
    static func needed(_ kind: Mech.Kind) -> [String] {
        switch kind {
        case .standard: return ["pelvis", "torso", "thigh", "shin", "foot", "arm_gun", "arm_rockets"]
        case .anvil: return ["pelvis", "hull", "thigh", "shin", "foot", "upper_arm", "fist", "pod"]
        case .sylvara: return ["pelvis", "torso", "thigh", "shin", "foot", "arm_rifle", "arm_left", "wing_r", "wing_l", "fore_left", "hand_left",
                               "finger_left", "canopy", "canopy_glass", "deck", "ram_body", "ram_rod", "ram_body_s", "ram_rod_s", "cockpit", "dash"]
        case .cleric:
            return ["pelvis", "torso", "thigh", "shin", "foot", "upper_arm_r", "upper_arm_l", "forearm_r", "forearm_l", "spear", "tabard",
                    "cape"] + (0..<Mech.shards).map { String(format: "shard%02d", $0) }
        case .phasm: return ["pelvis", "torso", "head", "thigh", "shin", "foot", "upper_arm", "forearm", "forearm_gun", "pistol"]
        case .seeker:
            return ["pelvis", "torso", "thigh", "shin", "foot", "upper_arm_r", "upper_arm_l", "forearm_r", "forearm_l", "claw",
                    "vines_front", "vines_back", "rock", "rock_b", "hatch", "hatch_glass", "hatch_dash", "cab", "latch_bolt", "ram_body", "ram_rod"]
        case .raijin:
            return ["pelvis", "torso", "thigh", "shin", "foot", "upper_arm_r", "upper_arm_l", "forearm_r", "forearm_l", "katana", "tabard", "cape"]
        }
    }

    /// A kind's parts file, as written: each part's model, pivot and points. Nil if it isn't there. (Read without the
    /// models, for checking the file against the game's numbers.)
    static func manifest(_ kind: Mech.Kind) -> [String: (model: String, pivot: float3, points: [String: float3])]? {
        let file = AssetPath.root.appendingPathComponent("models/\(kind.spec.parts)")
        guard let data = try? Data(contentsOf: file), let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = json["parts"] as? [String: [String: Any]] else { return nil }
        func vec(_ a: Any?) -> float3? {
            guard let n = a as? [NSNumber], n.count == 3 else { return nil }
            return float3(n[0].floatValue, n[1].floatValue, n[2].floatValue)
        }
        var out: [String: (model: String, pivot: float3, points: [String: float3])] = [:]
        for (name, p) in list {
            guard let modelName = p["model"] as? String, let pivot = vec(p["pivot"]) else { continue }
            var points: [String: float3] = [:]
            for (k, v) in p["points"] as? [String: Any] ?? [:] { if let q = vec(v) { points[k] = q } }
            out[name] = (modelName, pivot, points)
        }
        return out
    }

    static func load(_ models: ModelLibrary, kind: Mech.Kind = .standard) -> MechLook? {
        guard let list = manifest(kind) else { return nil }
        func vec(_ a: Any?) -> float3? {
            guard let n = a as? [NSNumber], n.count == 3 else { return nil }
            return float3(n[0].floatValue, n[1].floatValue, n[2].floatValue)
        }
        var parts: [String: Part] = [:]
        for (name, p) in list {
            guard FileManager.default.fileExists(atPath: AssetPath.root.appendingPathComponent("models/\(p.model)/\(p.model).gltf").path) else { continue }
            parts[name] = Part(model: models.model(p.model), pivot: p.pivot, points: p.points)
        }
        guard needed(kind).allSatisfy({ parts[$0] != nil }) else { return nil }
        // Other growths of a part (THE SEEKER's vines, seeded differently), the same joints and points: "thigh~1", "thigh~2"…
        if let data = try? Data(contentsOf: AssetPath.root.appendingPathComponent("models/\(kind.spec.parts)")),
           let list = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["parts"] as? [String: [String: Any]] {
            for (name, p) in list {
                guard let base = parts[name], let variants = p["variants"] as? [String] else { continue }
                for (i, v) in variants.enumerated()
                where FileManager.default.fileExists(atPath: AssetPath.root.appendingPathComponent("models/\(v)/\(v).gltf").path) {
                    parts["\(name)~\(i + 1)"] = Part(model: models.model(v), pivot: base.pivot, points: base.points)
                }
            }
        }
        var look = MechLook(parts: parts)
        (look.hung, look.loose) = fittings(models, kind)
        if let data = try? Data(contentsOf: AssetPath.root.appendingPathComponent("models/mech_kits.json")),
           let kits = try? JSONSerialization.jsonObject(with: data) as? [String: [String: Any]] {
            for (name, p) in list {
                guard let base = parts[name], let kit = kits[p.model], let model = kit["model"] as? String, let at = vec(kit["at"]) else { continue }
                look.kits[name] = Part(model: models.model(model), pivot: base.pivot - at, points: [:])
            }
        }
        // The sword is the first mech's alone.
        guard kind == .standard else { return look }
        let swordFile = AssetPath.root.appendingPathComponent("models/mech_sword.json")
        func exists(_ name: String) -> Bool { FileManager.default.fileExists(atPath: AssetPath.root.appendingPathComponent("models/\(name)/\(name).gltf").path) }
        if let data = try? Data(contentsOf: swordFile), let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let name = j["model"] as? String, exists(name), let hinge = vec(j["hinge"]), let mount = vec(j["mountOnArm"]) {
            let bracketName = j["mountModel"] as? String
            look.sword = Sword(blade: models.model(name), hinge: hinge, mountOnArm: mount,
                               bracket: bracketName.flatMap { exists($0) ? models.model($0) : nil }, bracketHinge: vec(j["mountHinge"]) ?? .zero)
        }
        return look
    }
}

extension Presenter {
    /// Every mech, posed as it walks, its cannon spinning, its rockets in the air, and fire under one falling from the sky.
    func addMechs(_ f: RenderFrame) {
        let eye = f.eye
        let right = float3(view: f.yaw, axis: 0, pitch: f.pitch), up = float3(view: f.yaw, axis: 1, pitch: f.pitch)
        for m in mechShow ?? game.mechs where length(m.shownPos - eye) < Mech.sniperRange {
            // A RAIJIN's tears into the void and out, for all to see; in the void, it is seen by no one but its own pilot,
            // and they see no other mech.
            if mechShow == nil {
                if m.isRaijin { addVoidTears(f, m, right: right, up: up) }
                if voidSeer != nil || m.inVoid, m !== voidSeer { continue }
            }
            // As posed, with the jolt of a hit and the kick of its guns (only to be seen).
            let p = mechShow != nil ? m.pose { [unowned self] q in self.game.world.groundHeight(at: float3(q.x, m.pos.y + 3, q.z)) } : game.drawnPose(of: m)
            let at = m.shownPos + float3(0, 3, 0)
            let vis = game.world.skyVisibility(at: at, samples: lightSamples)
            let baked = float4(0.05, 0.05, 0.05, vis * 0.9 + 0.08)
            addMech(f, m, p, baked: baked, right: right, up: up)
            if m.isRaijin { addKatanaDrag(f, m, p, right: right, up: up) }
            addMindGlow(f, m, right: right, up: up)
        }
        for r in game.projectiles where length(r.pos - eye) < 600 && voidSeer == nil {
            let dir = normalize(r.vel)
            if r.kind == .plasma {
                addPlasmaBolt(f, r, dir: dir, right: right, up: up)
                continue
            }
            let side = normalize(cross(dir, abs(dir.y) > 0.95 ? float3(1, 0, 0) : float3(0, 1, 0)))
            let upv = cross(side, dir)
            // A SEEKER's thrown debris: the chunk it picked up, tumbling end over end; no flame, no light.
            if r.kind.isBoulder {
                let flown = r.kind.life - r.life
                let spin = float4x4(simd_quatf(angle: flown * 7 + Float(r.shooter), axis: side)) * float4x4(rotationY: flown * 2.3 + Float(r.mech))
                if let part = seekerLook?.parts[r.kind == .boulderBrick ? "rock_b" : "rock"] {
                    f.items.append(DrawItem(model: part.model, matrix: part.matrix(float4x4(translation: r.pos) * spin), baked: float4(0.05, 0.05, 0.05, 0.9)))
                } else {
                    f.items.append(DrawItem(model: unitCube, matrix: float4x4(translation: r.pos) * spin * float4x4(scale: float3(1.2, 0.9, 1.1) * Mech.size)
                                            * float4x4(translation: float3(0, 0, -0.5)), baked: float4(0.05, 0.05, 0.05, 0.9)))
                }
                continue
            }
            // The round itself, nose first (`Tools/build_launchers.py`: nose along +X, on its axis this high).
            let grenade = r.kind == .grenade
            var model = renderer.models.model(grenade ? "launcher_grenade" : "rocket_projectile")
            var axisHeight: Float = grenade ? 0.0205 : 0.0679
            var scale: Float = r.kind == .mechRocket ? 1.6 : 1
            // The anti-mech suit's rocket pistol fires its own small rocket, or a smaller launcher rocket without it.
            if r.kind == .suitRocket {
                if let own = suitLook.rocket { (model, axisHeight, scale) = (own.model, own.axis, own.scale) } else { scale = 0.6 }
            }
            let basis = float4x4(columns: (float4(dir * scale, 0), float4(upv * scale, 0), float4(cross(dir, upv) * scale, 0), float4(r.pos, 1)))
            f.items.append(DrawItem(model: model, matrix: basis * float4x4(translation: float3(0, -axisHeight, 0)), baked: float4(0.1, 0.1, 0.1, 0.9), castsShadow: false))
            guard !grenade else { continue }
            if r.kind == .suitRocket {
                // A short, hot blue-white burn behind the small rocket.
                let tail = r.pos - dir * 0.15
                addFlash(to: &f.particles, at: tail, size: 0.2, right: right, up: up, color: float4(5, 7, 10, 0))
                addFlash(to: &f.particles, at: tail - dir * 0.25, size: 0.12, right: right, up: up, color: float4(2, 3.5, 6, 0))
                f.lights.append(DynamicLight(position: tail, radius: 5, color: float3(2.5, 4, 6)))
                continue
            }
            let tail = r.pos - dir * 0.4 * scale
            addFlash(to: &f.particles, at: tail, size: 0.35 * scale, right: right, up: up, color: float4(9, 5, 2, 0))
            f.lights.append(DynamicLight(position: tail, radius: 6, color: float3(6, 3.5, 1.5)))
        }
    }

    /// One mech as posed: its parts, and the flashes and lights of what it is doing. Also how the buy center pictures
    /// one (`mechShowcaseItems`).
    func addMech(_ f: RenderFrame, _ m: Mech, _ p: Mech.Pose, baked: float4, right: float3, up: float3) {
        if skipMech == m.id { return }
        let first = f.items.count
        defer {
            dressMech(f, m, from: first)
            addMechHurt(f, m, p, right: right, up: up)
        }
        // Bought and coming down out of the sky: its hidden bubble where struck, its rockets (`PresenterSkyDrop.swift`).
        if m.skyH > 0 && !m.landed { addSkyDrop(f, m, right: right, up: up) }
        // Hit: a moment's glint of hot metal.
        let tint = float4(1 + m.hurtFlash * 0.6, 1 + m.hurtFlash * 0.25, 1, 1)
        func put(_ model: Model, _ matrix: float4x4) {
            f.items.append(DrawItem(model: model, matrix: matrix, baked: baked, tint: tint))
        }
        if m.isAnvil {
            addAnvil(f, m, p, put: put, right: right, up: up)
            return
        }
        if m.isSylvara {
            addSylvara(f, m, p, put: put, right: right, up: up)
            return
        }
        if m.isPhasm {
            addPhasm(f, m, p, baked: baked, tint: tint, right: right, up: up)
            return
        }
        if m.isCleric {
            addCleric(f, m, p, put: put, right: right, up: up)
            return
        }
        if m.isSeeker {
            addSeeker(f, m, p, put: put, right: right, up: up)
            return
        }
        if m.isRaijin {
            addRaijin(f, m, p, put: put, right: right, up: up)
            return
        }
        if let look = mechLook, let gun = look.parts["arm_gun"] {
            addPiece(look, m, "pelvis", p.pelvis, put)
            addPiece(look, m, "torso", p.torso, put)
            for i in 0..<2 {
                addPiece(look, m, "thigh", p.thigh[i], side: i, put)
                addPiece(look, m, "shin", p.shin[i], side: i, put)
                addPiece(look, m, "foot", p.foot[i], side: i, put)
            }
            addPiece(look, m, "arm_gun", p.armR, put)
            addPiece(look, m, "arm_rockets", p.armL, put)
            addCab(look, m, p, put)
            if look.parts["barrels"] != nil, let mount = gun.points["barrels"] {
                addPiece(look, m, "barrels", p.armR * float4x4(translation: mount * Mech.size) * float4x4(rotationZ: m.barrels), put)
            }
            addMarksStandard(f, m, p, look, put: put, right: right, up: up)
        } else {
            // The parts not made yet: blocks the size of them.
            func block(_ frame: float4x4, _ centre: float3, _ size: float3) {
                let k = Mech.size
                put(unitCube, frame * float4x4(translation: centre * k) * float4x4(scale: size * k) * float4x4(translation: float3(0, 0, -0.5)))
            }
            block(p.pelvis, float3(0, 0, 0), float3(1.5, 0.6, 1.0))
            block(p.torso, float3(0, 1.0, 0), float3(2.4, 2.0, 1.8))
            for i in 0..<2 {
                block(p.thigh[i], float3(0, -0.625, 0), float3(0.6, 1.25, 0.7))
                block(p.shin[i], float3(0, -0.65, 0), float3(0.5, 1.3, 0.6))
                block(p.foot[i], float3(0, -0.13, -0.2), float3(0.8, 0.25, 1.3))
            }
            block(p.armR, float3(0, -0.35, -0.8), float3(0.55, 0.55, 2.2))
            block(p.armL, float3(0, -0.2, -0.5), float3(0.8, 0.8, 1.6))
        }
        // The sword, folded under the left forearm, or swung out through a stroke with a hot streak off its edge.
        if m.has(.sword) {
            // Folded back along the forearm (pi), it swings up through pointing straight up to straight out (0),
            // and on a little past it as the cut lands.
            let t = m.swingT / Mech.swingTime
            let mount = mechLook?.sword?.mountOnArm ?? Mech.swordHinge
            let hinge = m.blade(p).hinge
            let length = Mech.swordLength
            if let look = mechLook, let sword = look.sword {
                // (In place of it, or on it, what its marks put there: the hinge is their joint.)
                if !(look.hung["sword"]?.contains { $0.replaces && $0.on(m, side: 1) } ?? false) {
                    put(sword.blade, hinge * float4x4(scale: float3(repeating: Mech.size)) * float4x4(translation: -sword.hinge))
                }
                addPiece(look, m, "sword", hinge, side: 1, put)
                if let bracket = sword.bracket {
                    put(bracket, p.armL * float4x4(translation: mount * Mech.size) * float4x4(scale: float3(repeating: Mech.size)) * float4x4(translation: -sword.bracketHinge))
                }
            } else {
                f.items.append(DrawItem(model: unitCube, matrix: hinge * float4x4(scale: float3(0.08 * Mech.size, 0.34 * Mech.size, length)) * float4x4(translation: float3(0, -0.5, -0.5)),
                                        baked: baked, tint: float4(0.5, 0.52, 0.55, 1) * tint))
            }
            if t > 0.3 && t < 0.62 {
                addSwordStreak(f, m, hinge: hinge, right: right, up: up)
            }
        }
        // The cannon's flash while it fires, on and off fifteen times a second.
        if m.cannonFlash(time: game.time) {
            addCannonFlashStandard(f, m, p, right: right, up: up)
        }
        // Falling from the sky: burning underneath it.
        if !m.landed && !m.skyFalling {
            let under = m.shownPos + float3(0, -0.4, 0)
            addFlash(to: &f.particles, at: under, size: 2.2 * Mech.size, right: right, up: up, color: float4(9, 5, 2, 0))
            f.lights.append(DynamicLight(position: under, radius: 25, color: float3(12, 7, 3)))
        }
        // Dashing: its thrusters.
        if m.speed > Mech.runSpeed + 2, !addJetsStandard(f, m, p, right: right, up: up) {
            let back = p.torso.transformPoint(float3(0, 1.0, 1.0) * Mech.size)
            addFlash(to: &f.particles, at: back, size: 0.9 * Mech.size, right: right, up: up, color: float4(3, 5, 9, 0))
        }
    }

    /// A mech of this kind standing, with what it has been bought, by itself for a picture in the buy center: its parts
    /// fitted the way `showcaseFit` fits one model, turned a little toward the camera.
    func mechShowcaseItems(_ kind: Mech.Kind, turn: Float, loadout: Mech.Loadout? = nil, tide: Bool = false) -> [DrawItem] {
        let (_, fit, pose) = mechShowcaseScene(kind, turn: turn)
        return mechShowcaseParts(kind, loadout ?? .every(kind, at: 0), tide: tide, pose).map { item in
            var v = item
            v.matrix = fit * item.matrix
            return v
        }
    }

    /// Where a mech's showcase puts a point of it, posed as there (`Mech.Pose`, in the world as it stands at the origin
    /// facing -Z), in its picture: 0 to 1 across and down. For marking its parts in the buy center.
    func mechShowcasePoint(_ kind: Mech.Kind, turn: Float, _ point: (Mech.Pose) -> float3) -> float2 {
        let (_, fit, pose) = mechShowcaseScene(kind, turn: turn)
        let clip = Renderer.showcaseViewProj * fit * float4(point(pose), 1)
        let ndc = float2(clip.x, clip.y) / clip.w
        return float2(ndc.x * 0.5 + 0.5, 0.5 - ndc.y * 0.5)
    }

    /// The middle of one of the first mech's drawn parts as posed (by its name in its look: `arm_gun`, `arm_rockets`),
    /// on the frame it hangs from; nil without the look. For marking where an upgrade goes on it.
    func mechPartMiddle(_ name: String, on frame: float4x4) -> float3? {
        guard let part = mechLook?.parts[name] else { return nil }
        return part.matrix(frame).transformPoint(part.model.bounds.center)
    }

    /// A mech's parts with what it has been bought, as it stands for its picture.
    private func mechShowcaseParts(_ kind: Mech.Kind, _ loadout: Mech.Loadout, tide: Bool, _ pose: Mech.Pose?) -> [DrawItem] {
        let m = Mech(id: -1, owner: -1, squad: -1, at: .zero, yaw: 0, kind: kind)
        m.dropT = 0
        m.features = loadout.features
        m.marks = loadout.marks
        m.tide = tide
        let scratch = RenderFrame()
        addMech(scratch, m, pose ?? m.pose { _ in 0 }, baked: float4(0.04, 0.04, 0.04, 1), right: float3(1, 0, 0), up: float3(0, 1, 0))
        return scratch.items
    }

    /// A mech of this kind standing, its parts with all there is bought (the most room it takes: it is drawn the same
    /// size whatever it has), and how they are fitted into a showcase's picture (kept, by kind and turn: it is the same
    /// every time).
    private func mechShowcaseScene(_ kind: Mech.Kind, turn: Float) -> (items: [DrawItem], fit: float4x4, pose: Mech.Pose) {
        if let c = mechShowcaseCache[kind], c.turn == turn { return (c.items, c.fit, c.pose) }
        let m = Mech(id: -1, owner: -1, squad: -1, at: .zero, yaw: 0, kind: kind)
        m.dropT = 0
        let pose = m.pose { _ in 0 }
        let items = mechShowcaseParts(kind, .every(kind, at: Mech.topMark), tide: true, pose)
        let r = float4x4(rotationX: 0.12) * float4x4(rotationY: turn)
        var low = float3(repeating: .greatestFiniteMagnitude), high = -low
        for item in items {
            let b = item.model.bounds
            for x in [b.min.x, b.max.x] {
                for y in [b.min.y, b.max.y] {
                    for z in [b.min.z, b.max.z] {
                        let q = (r * item.matrix).transformPoint(float3(x, y, z))
                        low = simd_min(low, q)
                        high = simd_max(high, q)
                    }
                }
            }
        }
        guard !items.isEmpty else { return ([], .identity, pose) }
        let size = high - low
        let scale = Swift.min(0.9 / Swift.max(size.x, 0.001), 0.46 / Swift.max(size.y, 0.001))
        let fit = float4x4(scale: float3(repeating: scale)) * float4x4(translation: -(low + high) * 0.5) * r
        mechShowcaseCache[kind] = (turn, items, fit, pose)
        return (items, fit, pose)
    }

    /// The ANVIL (`MechAnvil.swift`): its parts as posed, each fist kicking back along its forearm as it fires; the
    /// cannons' flash and the glow of their heat; a hot streak off the fists as they smash the ground; fire under it as it falls, and
    /// its thrusters as it dashes.
    private func addAnvil(_ f: RenderFrame, _ m: Mech, _ p: Mech.Pose, put: (Model, float4x4) -> Void, right: float3, up: float3) {
        let k = Mech.size
        if let look = anvilLook {
            addPiece(look, m, "pelvis", p.pelvis, put)
            addPiece(look, m, "hull", p.torso, put)
            addAnvilCab(look, m, p, put)
            for i in 0..<2 {
                addPiece(look, m, "thigh", p.thigh[i], side: i, put)
                addPiece(look, m, "shin", p.shin[i], side: i, put)
                addPiece(look, m, "foot", p.foot[i], side: i, put)
                addPiece(look, m, "upper_arm", i == 0 ? p.armR : p.armL, side: i, put)
                let kick = m.fistKick[i] * m.fistKick[i]
                addPiece(look, m, "fist", p.fore[i] * float4x4(translation: float3(0, 0, 0.14 * kick * k)), side: i, put)
                addPiece(look, m, "pod", p.pod[i], side: i, put)
            }
            addMarksAnvil(f, m, p, look, put: put, right: right, up: up)
        } else {
            // The parts not made yet: blocks the size of them.
            func block(_ frame: float4x4, _ centre: float3, _ size: float3) {
                put(unitCube, frame * float4x4(translation: centre * k) * float4x4(scale: size * k) * float4x4(translation: float3(0, 0, -0.5)))
            }
            block(p.pelvis, float3(0, 0, 0), float3(1.6, 0.6, 1.0))
            block(p.torso, float3(0, 0.75, 0), float3(1.9, 1.5, 1.6))
            for i in 0..<2 {
                block(p.thigh[i], float3(0, -0.5, 0), float3(0.55, 1.0, 0.6))
                block(p.shin[i], float3(0, -0.47, 0), float3(0.5, 0.95, 0.55))
                block(p.foot[i], float3(0, -0.16, -0.2), float3(1.0, 0.32, 1.2))
                block(i == 0 ? p.armR : p.armL, float3(0, -0.42, 0), float3(0.45, 0.85, 0.45))
                block(p.fore[i], float3(0, 0, -0.65), float3(0.75, 0.75, 1.3))
                block(p.pod[i], float3(0, 0.1, 0), float3(0.8, 0.8, 0.95))
            }
        }
        for i in 0..<2 {
            let muzzle = m.fistMuzzle(p, i)
            // (Bigger with each mark of the cannons.)
            let big = 1 + 0.15 * Float(Swift.max(m.mark(.cannon) - 1, 0))
            // A shot: a hard blue-white flash at the fist, lighting what is round it.
            if m.fistKick[i] > 0.6 {
                let a = (m.fistKick[i] - 0.6) / 0.4
                addFlash(to: &f.particles, at: muzzle, size: 0.55 * k * a * big, right: right, up: up, color: float4(4, 7, 14, 0))
                addFlash(to: &f.particles, at: muzzle, size: 0.25 * k * a * big, right: right, up: up, color: float4(9, 10, 12, 0))
                f.lights.append(DynamicLight(position: muzzle, radius: 22, color: float3(4, 8, 18) * a))
            }
            // The heat: the emitters glow brighter as they heat, and flicker hot while venting.
            let glow = m.venting > 0 ? 0.6 + 0.3 * sin(f.time * 31 + Float(i) * 2) : m.heat
            if glow > 0.15 && m.has(.cannon) {
                addFlash(to: &f.particles, at: muzzle, size: 0.32 * k * glow, right: right, up: up, color: float4(0.7, 1.4, 4, 0) * glow)
            }
        }
        // The smash: its fists glow as they go up, and come down white hot.
        if m.swingT > 0 {
            let build = saturate(m.swingT / Mech.smashStrike), after = saturate((m.swingT - Mech.smashStrike) / 0.25)
            let heat = build * build * (1 - after)
            if heat > 0.05 {
                for i in 0..<2 {
                    let tip = m.fistMuzzle(p, i)
                    addFlash(to: &f.particles, at: tip, size: (0.3 + 0.45 * heat) * k, right: right, up: up, color: float4(8, 4.2, 1.4, 0) * heat)
                    f.lights.append(DynamicLight(position: tip, radius: 16, color: float3(14, 7, 2) * heat))
                }
            }
        }
        // Falling from the sky: burning underneath it.
        if !m.landed && !m.skyFalling {
            let under = m.shownPos + float3(0, -0.4, 0)
            addFlash(to: &f.particles, at: under, size: 2.2 * k, right: right, up: up, color: float4(9, 5, 2, 0))
            f.lights.append(DynamicLight(position: under, radius: 25, color: float3(12, 7, 3)))
        }
        // Dashing: its two thruster nozzles; or, with thrusters bought, every one they have (`MarkLooksAnvil.swift`).
        if m.speed > m.spec.runSpeed + 2, !anvilJets(f, m, p, right: right, up: up) {
            for s: Float in [-1, 1] {
                let nozzle = p.torso.transformPoint(float3(s * 0.36, 0.78, 1.2) * k)
                addFlash(to: &f.particles, at: nozzle, size: 0.7 * k, right: right, up: up, color: float4(3, 5, 9, 0))
            }
        }
    }

    /// SYLVARA (`MechSylvara.swift`): its parts as posed, wings and all; while its rifle charges, the laser from the
    /// emitter to where the shot will land, a glowing dot there and a ring the size of the blast round it, all pulsing
    /// faster as the charge runs out, and the rifle's glow building at the muzzle; its jets while it flies; fire under it
    /// as it falls from the sky.
    private func addSylvara(_ f: RenderFrame, _ m: Mech, _ p: Mech.Pose, put: (Model, float4x4) -> Void, right: float3, up: float3) {
        let k = Mech.size
        // Through its own scope, its pilot sees past it.
        let hidden = hiddenMech == m.id
        if hidden {
        } else if let look = sylvaraLook {
            addPiece(look, m, "pelvis", p.pelvis, put)
            addPiece(look, m, "torso", p.torso, put)
            for i in 0..<2 {
                addPiece(look, m, "thigh", p.thigh[i], side: i, put)
                addPiece(look, m, "shin", p.shin[i], side: i, put)
                addPiece(look, m, "foot", p.foot[i], side: i, put)
            }
            addPiece(look, m, "arm_rifle", p.armR, put)
            addPiece(look, m, "arm_left", p.armL, side: 1, put)
            addSylvaraCab(look, m, p, put)
            addPiece(look, m, "wing_r", p.wing[0], put)
            addPiece(look, m, "wing_l", p.wing[1], side: 1, put)
            addMarksSylvara(f, m, p, look, put: put, right: right, up: up)
        } else {
            // The parts not made yet: blocks the size of them.
            func block(_ frame: float4x4, _ centre: float3, _ size: float3) {
                put(unitCube, frame * float4x4(translation: centre * k) * float4x4(scale: size * k) * float4x4(translation: float3(0, 0, -0.5)))
            }
            block(p.pelvis, float3(0, 0, 0), float3(0.5, 0.35, 0.35))
            block(p.torso, float3(0, 0.6, 0), float3(0.7, 1.4, 0.5))
            for i in 0..<2 {
                block(p.thigh[i], float3(0, -0.42, 0), float3(0.36, 0.84, 0.4))
                block(p.shin[i], float3(0, -0.48, 0), float3(0.28, 0.96, 0.32))
                block(p.foot[i], float3(0, -0.15, -0.2), float3(0.24, 0.14, 0.6))
                block(p.wing[i], float3(Float(1 - 2 * i) * 0.6, 0.4, 0.4), float3(1.2, 0.8, 0.06))
            }
            block(p.armR, float3(-0.2, -0.1, -1.5), float3(0.17, 0.24, 2.5))
            block(p.armL, float3(0.35, -0.2, -0.45), float3(0.15, 0.15, 1.0))
        }
        // The charge: a laser for everyone to see, from the emitter to where the shot will land.
        if m.chargeT > 0, let end = m.laserEnd {
            let t = saturate(m.chargeT / m.chargeTime)
            // Pulsing four times a second at first, sixteen at the end, and brighter as it goes.
            let pulse = 0.6 + 0.4 * sin(f.time * (8 + 24 * t * t) * .pi)
            let from = p.armR.transformPoint(Mech.sylvaraLaser)
            let red = float4(9, 0.5, 0.35, 0) * (0.55 + 0.45 * t) * pulse
            addBeamQuad(f, from: from, to: end, width: 0.045 + 0.04 * t, color: red)
            addBeamQuad(f, from: from, to: end, width: 0.012, color: float4(9, 4, 3.5, 0) * pulse)
            addFlash(to: &f.particles, at: end, size: 0.35 + 0.35 * t, right: right, up: up, color: float4(10, 0.8, 0.5, 0) * pulse)
            f.lights.append(DynamicLight(position: end + float3(0, 0.5, 0), radius: 5, color: float3(6, 0.4, 0.3) * pulse))
            // The blast's reach, on whatever it lands on: a ring of red points, turning.
            let n = game.world.raycast(origin: end + float3(0, 0.6, 0), dir: float3(0, -1, 0), maxT: 1.4).map { _ in float3(0, 1, 0) }
                ?? normalize(from - end)
            let a = abs(n.y) > 0.9 ? float3(1, 0, 0) : normalize(cross(float3(0, 1, 0), n))
            let b = cross(n, a)
            for j in 0..<24 {
                let ang = Float(j) / 24 * 2 * .pi + f.time * 0.8
                let q = end + n * 0.08 + (a * cos(ang) + b * sin(ang)) * Mech.sniperBlast
                addFlash(to: &f.particles, at: q, size: 0.1 + 0.06 * t, right: right, up: up, color: float4(7, 0.5, 0.35, 0) * pulse)
            }
            // The rifle gathering itself: blue light growing at the muzzle (not in its own pilot's scope).
            let muzzle = m.gunMuzzle(p)
            if !hidden {
                addFlash(to: &f.particles, at: muzzle, size: (0.15 + 0.5 * t * t) * k, right: right, up: up, color: float4(1.2, 2.4, 6, 0) * (0.4 + 0.6 * t))
            }
        }
        // Its jets: the two on its back, one under each wing and one down each calf, burning blue while it flies, long
        // while it climbs.
        if m.aloft || m.speed > m.spec.runSpeed + 2 {
            let power: Float = m.thrust ? 1 : 0.55
            let flicker = 0.85 + 0.15 * sin(f.time * 47)
            let boost = m.mark(.boost)
            func jet(_ at: float3, _ dir: float3, _ size: Float) {
                addFlash(to: &f.particles, at: at, size: size * k * power * flicker, right: right, up: up, color: float4(2, 4.5, 10, 0))
                addFlash(to: &f.particles, at: at + dir * size * 2.2 * k * power, size: size * 0.7 * k * power, right: right, up: up,
                         color: float4(0.8, 1.8, 5, 0))
                // Stronger by its wings' mark: a longer tongue of flame.
                if boost >= 2 { flame(f, at, dir, size * (0.7 + 0.15 * Float(boost)), power, boost >= Mech.tideMark, right, up) }
            }
            let back = normalize(p.torso.transformDir(float3(0, -0.75, 0.66)))
            for i in 0..<2 {
                let s: Float = i == 0 ? 1 : -1
                jet(p.torso.transformPoint(Mech.sylvaraNozzle * float3(s, 1, 1)), back, 0.2)
                jet(p.wing[i].transformPoint(Mech.sylvaraWingJet * float3(s, 1, 1)),
                    normalize(p.wing[i].transformDir(float3(s * 0.15, -0.8, 0.58))), 0.17)
                jet(p.shin[i].transformPoint(Mech.sylvaraCalfJet), normalize(p.shin[i].transformDir(float3(0, -0.82, 0.57))), 0.15)
            }
            f.lights.append(DynamicLight(position: p.torso.transformPoint(float3(0, 0.3, 0.8) * k), radius: 16, color: float3(2, 4, 9) * power))
        }
        if !m.landed && !m.skyFalling {
            let under = m.shownPos + float3(0, -0.4, 0)
            addFlash(to: &f.particles, at: under, size: 2.2 * k, right: right, up: up, color: float4(9, 5, 2, 0))
            f.lights.append(DynamicLight(position: under, radius: 25, color: float3(12, 7, 3)))
        }
    }

    /// A ribbon of light from one point to another, turned to face the eye.
    func addBeamQuad(_ f: RenderFrame, from a: float3, to b: float3, width: Float, color: float4) {
        let d = b - a
        let len = length(d)
        guard len > 0.1 else { return }
        var side = cross(d / len, f.eye - (a + b) * 0.5)
        let l = length(side)
        guard l > 1e-3 else { return }
        side = side / l * width
        func v(_ x: float3, _ u: Float, _ w: Float) -> ParticleVertex {
            ParticleVertex(px: x.x, py: x.y, pz: x.z, u: u, v: w, mode: 1, r: color.x, g: color.y, b: color.z, a: color.w)
        }
        let va = v(a + side, 0, 0), vb = v(b + side, 1, 0), vc = v(b - side, 1, 1), vd = v(a - side, 0, 1)
        f.particles.append(contentsOf: [va, vb, vc, va, vc, vd])
    }

    /// A plasma bolt: a white-hot core in a blue sheath, a streak of fading light behind it, and the light it throws on
    /// everything it passes.
    private func addPlasmaBolt(_ f: RenderFrame, _ r: Projectile, dir: float3, right: float3, up: float3) {
        let flicker = 0.85 + 0.15 * sin(f.time * 90 + r.pos.x)
        addFlash(to: &f.particles, at: r.pos, size: 1.15, right: right, up: up, color: float4(0.35, 0.9, 3.2, 0) * flicker)
        addFlash(to: &f.particles, at: r.pos, size: 0.42, right: right, up: up, color: float4(3.2, 5.2, 9, 0))
        for k in 1...14 {
            let t = Float(k) / 14
            addFlash(to: &f.particles, at: r.pos - dir * (t * 4.5), size: 0.52 * (1 - t * 0.6), right: right, up: up,
                     color: float4(0.25, 0.7, 2.4, 0) * (1 - t) * flicker)
        }
        f.lights.append(DynamicLight(position: r.pos, radius: 16, color: float3(1.8, 4, 11)))
    }
}
