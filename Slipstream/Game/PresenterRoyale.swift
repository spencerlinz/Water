import Foundation
import Metal
import simd

/// What a royale match adds to the picture: loot on the ground, the ring's wall, and the dropship.
extension Presenter {
    /// Zip line cables and jump tower pads, on any map that has them.
    func addCourseFeatures(_ f: RenderFrame) {
        let eye = f.eye
        for z in game.world.ziplines {
            // Skip cables whose nearest point is far off.
            let ab = z.b - z.a
            let t = simd_clamp(dot(eye - z.a, ab) / Swift.max(length_squared(ab), 1e-4), 0, 1)
            guard length(z.a + ab * t - eye) < 700 else { continue }
            let len = length(ab)
            let fwd = ab / len
            let side = normalize(cross(fwd, abs(fwd.y) > 0.95 ? float3(1, 0, 0) : float3(0, 1, 0)))
            let up = cross(side, fwd)
            let thick: Float = 0.035
            let basis = float4x4(columns: (float4(side * thick, 0), float4(up * thick, 0), float4(fwd * len, 0), float4(z.a, 1)))
            f.items.append(DrawItem(model: unitCube, matrix: basis, baked: float4(0, 0, 0, 0.9), tint: float4(0.15, 0.15, 0.17, 1), castsShadow: false))
            // A post at each end.
            for p in [z.a, z.b] {
                let post = float4x4(translation: p - float3(0, 3, 0)) * float4x4(scale: float3(0.25, 3.2, 0.25)) * float4x4(translation: float3(0, 0.5, 0))
                f.items.append(DrawItem(model: unitCube, matrix: post, baked: float4(0, 0, 0, 0.9), tint: float4(0.95, 0.75, 0.2, 1)))
            }
        }
        for tower in game.world.jumpTowers where length(tower.base - eye) < 500 {
            // A ring of light on the pad, and a beam above it so it can be found from a distance.
            let n = 24
            let c = float3(0.3, 0.9, 1.0) * 0.6
            for k in 0..<n {
                let a0 = Float(k) / Float(n) * 2 * .pi, a1 = Float(k + 1) / Float(n) * 2 * .pi
                let r0 = JumpTower.padRadius, r1 = JumpTower.padRadius - 0.25
                func v(_ a: Float, _ r: Float) -> ParticleVertex {
                    let p = tower.base + float3(cos(a) * r, 0.05, sin(a) * r)
                    return ParticleVertex(px: p.x, py: p.y, pz: p.z, u: 0.5, v: 0.5, mode: 3, r: c.x, g: c.y, b: c.z, a: 0)
                }
                f.particles.append(contentsOf: [v(a0, r0), v(a1, r0), v(a1, r1), v(a0, r0), v(a1, r1), v(a0, r1)])
            }
            let right = float3(cos(f.yaw), 0, -sin(f.yaw)) * 0.6
            let lo = tower.base, hi = tower.base + float3(0, 40, 0)
            func b(_ p: float3, _ a: Float) -> ParticleVertex {
                ParticleVertex(px: p.x, py: p.y, pz: p.z, u: 0.5, v: 0.5, mode: 3, r: c.x * a * 0.4, g: c.y * a * 0.4, b: c.z * a * 0.4, a: 0)
            }
            f.particles.append(contentsOf: [b(lo - right, 1), b(lo + right, 1), b(hi + right, 0), b(lo - right, 1), b(hi + right, 0), b(hi - right, 0)])
        }
    }

    func addRoyale(_ f: RenderFrame) {
        addCourseFeatures(f)
        guard let r = game.royale else { return }
        let eye = f.eye
        let right = float3(cos(f.yaw), 0, -sin(f.yaw))

        // Loot: the thing itself within 45 m, and light that makes it read from further: a glow round it, a pool of
        // light on the ground under it, and for the things worth a detour (guns, plates, big heals) a soft column of
        // light standing up from it, seen from 90 m. Guns glow in the colour of the rounds they take.
        let up = float3(0, 1, 0)
        let pulse = 0.92 + 0.08 * sin(game.time * 3)
        r.eachLoot(near: eye, within: 90) { i in
            let item = r.loot[i]
            let d = length(item.pos - eye)
            if d < 45 {
                let light = float4(0.06, 0.06, 0.06, 0.85)
                let spin = Float(i % 16) * 0.4
                if item.type == .gun {
                    let def = WeaponDef.def(item.gun)
                    let m = float4x4(translation: item.pos + float3(0, 0.06, 0)) * float4x4(rotationY: spin) * float4x4(rotationX: .pi / 2) * float4x4(scale: float3(repeating: 1.12)) * def.align
                    f.items.append(DrawItem(model: weaponModels[item.gun.rawValue], matrix: m, baked: light, castsShadow: false))
                } else {
                    let plate = item.type == .plate1 || item.type == .plate2 || item.type == .plate3
                    let sc: Float = plate ? 0.62 : 0.4
                    let m = float4x4(translation: item.pos + float3(0, 0.03, 0)) * float4x4(rotationY: spin) * float4x4(scale: float3(sc, plate ? 0.28 : sc, sc)) * lootBoxAlign
                    f.items.append(DrawItem(model: lootBox, matrix: m, baked: light, tint: item.type.color, castsShadow: false))
                }
            }
            let c = item.type == .gun ? AmmoType.of(item.gun).loot.color : item.type.color
            func quad(_ center: float3, _ ax: float3, _ ay: float3, mode: Float, _ k: Float, u0: Float = 0, u1: Float = 1) {
                func v(_ p: float3, _ u: Float, _ vv: Float) -> ParticleVertex {
                    ParticleVertex(px: p.x, py: p.y, pz: p.z, u: u, v: vv, mode: mode, r: c.x * k, g: c.y * k, b: c.z * k, a: 0)
                }
                let a = v(center - ax + ay, u0, 0), b = v(center + ax + ay, u0, 1), cc = v(center + ax - ay, u1, 1), dd = v(center - ax - ay, u1, 0)
                f.particles.append(contentsOf: [a, b, cc, a, cc, dd])
            }
            // Glow round it, a little larger as it gets further so it stays a few pixels across.
            let g = (0.45 + 0.2 * saturate(d / 40)) * pulse
            if d < 60 { quad(item.pos + float3(0, 0.22, 0), right * g * 0.5, up * g * 0.5, mode: 0, 0.9 * saturate(1 - d / 60)) }
            // A pool of light on the ground.
            if d < 35 { quad(item.pos + float3(0, 0.03, 0), float3(0.55, 0, 0), float3(0, 0, 0.55), mode: 0, 0.45 * saturate(1 - d / 35)) }
            // The column, for what's worth a detour: soft across, fading out toward the top. It's for finding things from
            // a distance, so it dims as you come up to the item itself.
            let worth = item.type == .gun || item.type == .plate2 || item.type == .plate3 || item.type == .medpack || item.type == .battery
            if worth {
                let hgt: Float = 2.0
                let w = right * (0.1 + 0.003 * d)
                let mid = item.pos + up * (hgt * 0.5)
                // Mode 1: soft across its width (v), fading in from the top end (u = 0 there).
                quad(mid, w, up * (hgt * 0.5), mode: 1, 0.55 * (0.35 + 0.65 * saturate(d / 25)) * saturate((90 - d) / 30) * pulse, u0: 0, u1: 1)
            }
        }

        // The ring's wall, where it passes near: a glowing curtain from below the ground to high in the sky.
        let c = r.center, rad = r.radius
        let toEye = float2(eye.x, eye.z) - c
        let distToWall = abs(length(toEye) - rad)
        if distToWall < 600 && rad > 1 {
            let facing = atan2(toEye.y, toEye.x)
            let span = Swift.min(Float.pi, 900 / rad)
            // An energy field rather than a flat sheet: brightest along the ground and fading out high up, with slow bands
            // of light rising through it and drifting along, and a bright seam where it meets the ground.
            let n = 96
            let col = float3(0.25, 0.55, 1.0) * 0.22
            let t = game.time
            let rows: [Float] = [-20, 0, 1.2, 6, 18, 45, 110, 260, 600]
            let fade: [Float] = [1.0, 1.0, 1.0, 0.8, 0.55, 0.36, 0.2, 0.08, 0]
            func shimmer(_ arc: Float, _ y: Float) -> Float {
                0.72 + 0.18 * sin(arc * 0.11 + t * 0.9) + 0.14 * sin(y * 0.09 - t * 1.6 + arc * 0.02)
            }
            for k in 0..<n {
                let a0 = facing - span + 2 * span * Float(k) / Float(n)
                let a1 = facing - span + 2 * span * Float(k + 1) / Float(n)
                let p0 = c + float2(cos(a0), sin(a0)) * rad, p1 = c + float2(cos(a1), sin(a1)) * rad
                let g0 = game.world.terrain?.height(p0.x, p0.y) ?? 0, g1 = game.world.terrain?.height(p1.x, p1.y) ?? 0
                func v(_ p: float2, _ y: Float, _ k: Float) -> ParticleVertex {
                    ParticleVertex(px: p.x, py: y, pz: p.y, u: 0.5, v: 0.5, mode: 3, r: col.x * k, g: col.y * k, b: col.z * k, a: 0)
                }
                for row in 0..<(rows.count - 1) {
                    let y0 = rows[row], y1 = rows[row + 1]
                    let k00 = fade[row] * shimmer(a0 * rad, y0), k10 = fade[row] * shimmer(a1 * rad, y0)
                    let k01 = fade[row + 1] * shimmer(a0 * rad, y1), k11 = fade[row + 1] * shimmer(a1 * rad, y1)
                    // The seam: the first metre above the ground glows twice as bright.
                    let seam: Float = row == 1 ? 2.2 : 1
                    let a = v(p0, g0 + y0, k00 * seam), b = v(p1, g1 + y0, k10 * seam), cc = v(p1, g1 + y1, k11 * seam), dd = v(p0, g0 + y1, k01 * seam)
                    f.particles.append(contentsOf: [a, b, cc, a, cc, dd])
                }
            }
        }

        // The ship, while it is still over the map: the airframe, its four propellers turning, and its lights.
        let ship = r.shipT < 1 ? dropshipTransform(r) : nil
        if let ship {
            f.items.append(DrawItem(model: dropshipModel, matrix: ship * float4x4(translation: -dropshipModel.bounds.center), vertexLight: true))
            let spin = r.time * Presenter.propTurnsPerSecond * 2 * .pi
            let hubToProp = float4x4(rotationX: -.pi / 2)
            let centred = float4x4(translation: -dropshipProp.bounds.center)
            for (k, hub) in Presenter.dropshipHubs.enumerated() {
                let m = ship * float4x4(translation: hub) * hubToProp * float4x4(rotationY: spin + Float(k) * 0.37) * centred
                f.items.append(DrawItem(model: dropshipProp, matrix: m, vertexLight: true))
            }
            // A dim red lamp in the hold, over the lowered ramp.
            f.lights.append(DynamicLight(position: ship.transformPoint(float3(0, 0.8, 6.5)), radius: 9, color: float3(2.4, 0.35, 0.25)))
        }

        // Aboard: the camera rides behind and above the ship, looking where the player looks.
        if let p = game.player, p.kit.aboard {
            let fwd = viewForward(yaw: p.yaw, pitch: p.pitch)
            f.eye = r.shipPos - fwd * Presenter.chaseDistance + float3(0, Presenter.chaseHeight, 0)
            f.yaw = p.yaw
            f.pitch = p.pitch
            f.vmItems.removeAll()
            f.vmSkins.removeAll()
            f.vmParticles.removeAll()
        }
        if let ship { addDropshipLights(f, ship: ship, time: r.time) }
    }

    /// Where the dropship's propeller hubs are on the airframe (fuselage axis at the origin, nose toward -Z), as
    /// Tools/blender/build_dropship.py prints them.
    static let dropshipHubs: [float3] = [
        float3(-11.600, 2.802, -6.828), float3(-6.200, 2.708, -7.071), float3(6.200, 2.708, -7.071), float3(11.600, 2.802, -6.828),
    ]
    /// Fast enough to read as spinning without the six blades strobing backwards at 60 or 120 frames a second.
    static let propTurnsPerSecond: Float = 3.6
    /// The chase camera aboard: how far behind the ship it sits, along the player's view, and how far above.
    static let chaseDistance: Float = 44
    static let chaseHeight: Float = 8

    /// The ship's place and heading, with a slow, slight sway so it doesn't sit in the sky like a picture.
    func dropshipTransform(_ r: RoyaleState) -> float4x4 {
        let dir = r.shipDir
        let t = r.time
        let roll = sin(t * 0.83) * 0.012 + sin(t * 0.31) * 0.008
        let pitch = sin(t * 0.57 + 1.3) * 0.006
        return float4x4(translation: r.shipPos + float3(0, sin(t * 0.45) * 0.6, 0)) * float4x4(rotationY: atan2(-dir.x, -dir.z))
            * float4x4(rotationX: pitch) * float4x4(rotationZ: roll)
    }

    /// Navigation lights: red to port, green to starboard and white on the tail, a red beacon flashing top and bottom,
    /// and white strobes on the wingtips. Glows that face the camera.
    private func addDropshipLights(_ f: RenderFrame, ship: float4x4, time t: Float) {
        let right = float3(cos(f.yaw), 0, -sin(f.yaw))
        let up = cross(right, viewForward(yaw: f.yaw, pitch: f.pitch))
        func glow(_ local: float3, _ c: float3, _ size: Float) {
            let p = ship.transformPoint(local)
            let w = right * size, h = up * size
            func v(_ q: float3, _ a: Float, _ b: Float) -> ParticleVertex {
                ParticleVertex(px: q.x, py: q.y, pz: q.z, u: a, v: b, mode: 0, r: c.x, g: c.y, b: c.z, a: 0)
            }
            let a = v(p - w + h, 0, 0), b = v(p + w + h, 1, 0), cc = v(p + w - h, 1, 1), d = v(p - w - h, 0, 1)
            f.particles.append(contentsOf: [a, b, cc, a, cc, d])
        }
        glow(float3(-20.05, 3.65, -3.2), float3(1.0, 0.08, 0.05), 0.7)
        glow(float3(20.05, 3.65, -3.2), float3(0.1, 1.0, 0.25), 0.7)
        glow(float3(0, 2.08, 17.15), float3(0.9, 0.9, 0.85), 0.55)
        if t.truncatingRemainder(dividingBy: 1.3) < 0.14 {
            glow(float3(0, 3.25, 0.6), float3(1.4, 0.1, 0.05), 0.9)
            glow(float3(0, -2.7, -2.0), float3(1.4, 0.1, 0.05), 0.9)
        }
        let strobe = t.truncatingRemainder(dividingBy: 1.6)
        if strobe < 0.05 || (strobe > 0.16 && strobe < 0.21) {
            glow(float3(-20.0, 3.68, -2.6), float3(2.2, 2.2, 2.4), 1.3)
            glow(float3(20.0, 3.68, -2.6), float3(2.2, 2.2, 2.4), 1.3)
        }
    }

    /// The ammo box model, centred on its base and about a metre across, for loot that has no model of its own.
    var lootBoxAlign: float4x4 {
        let b = lootBox.bounds
        let s = 1 / Swift.max(b.size.x, Swift.max(b.size.y, b.size.z))
        return float4x4(scale: float3(repeating: s)) * float4x4(translation: float3(-b.center.x, -b.min.y, -b.center.z))
    }
}

/// A plain model built from boxes, with one material: the unit cube.
enum BoxModel {
    static func make(_ device: MTLDevice, material: Material, name: String, boxes: [AABB]) -> Model {
        var verts: [Vertex] = []
        var idx: [UInt32] = []
        var lo = float3(repeating: .greatestFiniteMagnitude), hi = -lo
        for b in boxes {
            lo = simd_min(lo, b.min)
            hi = simd_max(hi, b.max)
            let faces: [(float3, float3, float3)] = [
                (float3(1, 0, 0), float3(0, 0, -1), float3(0, 1, 0)), (float3(-1, 0, 0), float3(0, 0, 1), float3(0, 1, 0)),
                (float3(0, 1, 0), float3(1, 0, 0), float3(0, 0, -1)), (float3(0, -1, 0), float3(1, 0, 0), float3(0, 0, 1)),
                (float3(0, 0, 1), float3(1, 0, 0), float3(0, 1, 0)), (float3(0, 0, -1), float3(-1, 0, 0), float3(0, 1, 0)),
            ]
            let c = b.center, e = b.size * 0.5
            for (n, u, v) in faces {
                let base = UInt32(verts.count)
                let center = c + n * e
                let du = u * abs(dot(u, e)), dv = v * abs(dot(v, e))
                for (su, sv) in [(Float(-1), Float(-1)), (1, -1), (1, 1), (-1, 1)] {
                    let p = center + du * su + dv * sv
                    let ao: Float = n.y < 0 ? 0.35 : 0.85
                    verts.append(Vertex(px: p.x, py: p.y, pz: p.z, nx: n.x, ny: n.y, nz: n.z, u: (su + 1) * 0.5 * abs(dot(u, b.size)) / 3,
                                        v: (sv + 1) * 0.5 * abs(dot(v, b.size)) / 3, lr: 0, lg: 0, lb: 0, ao: ao))
                }
                idx.append(contentsOf: [base, base + 1, base + 2, base, base + 2, base + 3])
            }
        }
        let vb = device.makeBuffer(bytes: verts, length: verts.count * MemoryLayout<Vertex>.stride, options: .storageModeShared)!
        let ib = device.makeBuffer(bytes: idx, length: idx.count * 4, options: .storageModeShared)!
        return Model(name: name, vertexBuffer: vb, indexBuffer: ib, submeshes: [Submesh(indexStart: 0, indexCount: idx.count, material: material)],
                     bounds: AABB(min: lo, max: hi))
    }
}
