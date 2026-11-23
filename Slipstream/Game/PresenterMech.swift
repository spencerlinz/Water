import Foundation
import Metal
import simd

/// The mech's drawn parts (`Tools/build_mech.py`), read with `Assets/models/mech_parts.json`, which says where each
/// part's joint ended up when the loader re-centred it, and where its other joints and muzzles are.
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

    static func load(_ models: ModelLibrary) -> MechLook? {
        let file = AssetPath.root.appendingPathComponent("models/mech_parts.json")
        guard let data = try? Data(contentsOf: file), let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = json["parts"] as? [String: [String: Any]] else { return nil }
        func vec(_ a: Any?) -> float3? {
            guard let n = a as? [NSNumber], n.count == 3 else { return nil }
            return float3(n[0].floatValue, n[1].floatValue, n[2].floatValue)
        }
        var parts: [String: Part] = [:]
        for (name, p) in list {
            guard let modelName = p["model"] as? String, let pivot = vec(p["pivot"]),
                  FileManager.default.fileExists(atPath: AssetPath.root.appendingPathComponent("models/\(modelName)/\(modelName).gltf").path) else { continue }
            var points: [String: float3] = [:]
            for (k, v) in p["points"] as? [String: Any] ?? [:] { if let q = vec(v) { points[k] = q } }
            parts[name] = Part(model: models.model(modelName), pivot: pivot, points: points)
        }
        let needed = ["pelvis", "torso", "thigh", "shin", "foot", "arm_gun", "arm_rockets"]
        return needed.allSatisfy { parts[$0] != nil } ? MechLook(parts: parts) : nil
    }
}

extension Presenter {
    /// Every mech, posed as it walks, its cannon spinning, its rockets in the air, and fire under one falling from the sky.
    func addMechs(_ f: RenderFrame) {
        let eye = f.eye
        let right = float3(view: f.yaw, axis: 0, pitch: f.pitch), up = float3(view: f.yaw, axis: 1, pitch: f.pitch)
        for m in game.mechs where length(m.shownPos - eye) < 900 {
            let p = game.pose(of: m)
            let at = m.shownPos + float3(0, 3, 0)
            let vis = game.world.skyVisibility(at: at, samples: lightSamples)
            let baked = float4(0.05, 0.05, 0.05, vis * 0.9 + 0.08)
            // Hit: a moment's glint of hot metal.
            let tint = float4(1 + m.hurtFlash * 0.6, 1 + m.hurtFlash * 0.25, 1, 1)
            func put(_ model: Model, _ matrix: float4x4) {
                f.items.append(DrawItem(model: model, matrix: matrix, baked: baked, tint: tint))
            }
            if let look = mechLook, let pelvis = look.parts["pelvis"], let torso = look.parts["torso"], let thigh = look.parts["thigh"],
               let shin = look.parts["shin"], let foot = look.parts["foot"], let gun = look.parts["arm_gun"], let pod = look.parts["arm_rockets"] {
                put(pelvis.model, pelvis.matrix(p.pelvis))
                put(torso.model, torso.matrix(p.torso))
                for i in 0..<2 {
                    put(thigh.model, thigh.matrix(p.thigh[i]))
                    put(shin.model, shin.matrix(p.shin[i]))
                    put(foot.model, foot.matrix(p.foot[i]))
                }
                put(gun.model, gun.matrix(p.armR))
                put(pod.model, pod.matrix(p.armL))
                if let barrels = look.parts["barrels"], let mount = gun.points["barrels"] {
                    put(barrels.model, barrels.matrix(p.armR * float4x4(translation: mount * Mech.size) * float4x4(rotationZ: m.barrels)))
                }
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
            // The cannon's flash while it fires, flickering with the barrels.
            if m.firing && m.spin >= 1 && !m.overheated && Int(m.barrels * 3) % 2 == 0 {
                let tip = m.gunMuzzle(p)
                addFlash(to: &f.particles, at: tip, size: 0.45 * Mech.size, right: right, up: up)
                f.lights.append(DynamicLight(position: tip, radius: 20, color: float3(9, 6, 3)))
            }
            // Falling from the sky: burning underneath it.
            if !m.landed {
                let under = m.shownPos + float3(0, -0.4, 0)
                addFlash(to: &f.particles, at: under, size: 2.2 * Mech.size, right: right, up: up, color: float4(9, 5, 2, 0))
                f.lights.append(DynamicLight(position: under, radius: 25, color: float3(12, 7, 3)))
            }
            // Dashing: its thrusters.
            if m.speed > Mech.runSpeed + 2 {
                let back = p.torso.transformPoint(float3(0, 1.0, 1.0) * Mech.size)
                addFlash(to: &f.particles, at: back, size: 0.9 * Mech.size, right: right, up: up, color: float4(3, 5, 9, 0))
            }
        }
        for r in game.projectiles where length(r.pos - eye) < 600 {
            let dir = normalize(r.vel)
            let side = normalize(cross(dir, abs(dir.y) > 0.95 ? float3(1, 0, 0) : float3(0, 1, 0)))
            let upv = cross(side, dir)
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
}
