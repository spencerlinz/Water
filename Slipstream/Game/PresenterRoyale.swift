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

        // Loot near enough to matter, each with a small glow in its colour so it reads from across a room.
        r.eachLoot(near: eye, within: 45) { i in
            let item = r.loot[i]
            let light = float4(0.06, 0.06, 0.06, 0.85)
            let lift = float3(0, 0.03, 0)
            let spin = Float(i % 16) * 0.4
            if item.type == .gun {
                let def = WeaponDef.def(item.gun)
                let m = float4x4(translation: item.pos + float3(0, 0.05, 0)) * float4x4(rotationY: spin) * float4x4(rotationX: .pi / 2) * def.align
                f.items.append(DrawItem(model: weaponModels[item.gun.rawValue], matrix: m, baked: light, castsShadow: false))
            } else {
                let plate = item.type == .plate1 || item.type == .plate2 || item.type == .plate3
                let s: Float = plate ? 0.55 : 0.32
                let m = float4x4(translation: item.pos + lift) * float4x4(rotationY: spin) * float4x4(scale: float3(s, plate ? 0.25 : s, s)) * lootBoxAlign
                f.items.append(DrawItem(model: lootBox, matrix: m, baked: light, tint: item.type.color, castsShadow: false))
            }
            let c = item.type.color
            let d = length(item.pos - eye)
            let glow = 0.5 * saturate(1 - d / 45)
            let up = float3(0, 1, 0)
            let base = item.pos + float3(0, 0.25, 0)
            let w = right * 0.22, h = up * 0.5
            func v(_ p: float3, _ a: Float, _ b: Float) -> ParticleVertex {
                ParticleVertex(px: p.x, py: p.y, pz: p.z, u: a, v: b, mode: 0, r: c.x * glow, g: c.y * glow, b: c.z * glow, a: 0)
            }
            let a = v(base - w + h, 0, 0), b = v(base + w + h, 1, 0), cc = v(base + w - h, 1, 1), dd = v(base - w - h, 0, 1)
            f.particles.append(contentsOf: [a, b, cc, a, cc, dd])
        }

        // The ring's wall, where it passes near: a glowing curtain from below the ground to high in the sky.
        let c = r.center, rad = r.radius
        let toEye = float2(eye.x, eye.z) - c
        let distToWall = abs(length(toEye) - rad)
        if distToWall < 600 && rad > 1 {
            let facing = atan2(toEye.y, toEye.x)
            let span = Swift.min(Float.pi, 900 / rad)
            let n = 48
            let col = float3(0.25, 0.55, 1.0) * 0.18
            for k in 0..<n {
                let a0 = facing - span + 2 * span * Float(k) / Float(n)
                let a1 = facing - span + 2 * span * Float(k + 1) / Float(n)
                let p0 = c + float2(cos(a0), sin(a0)) * rad, p1 = c + float2(cos(a1), sin(a1)) * rad
                let lo: Float = -20, hi: Float = 600
                func v(_ p: float2, _ y: Float) -> ParticleVertex {
                    ParticleVertex(px: p.x, py: y, pz: p.y, u: 0.5, v: 0.5, mode: 3, r: col.x, g: col.y, b: col.z, a: 0)
                }
                let a = v(p0, lo), b = v(p1, lo), cc = v(p1, hi), dd = v(p0, hi)
                f.particles.append(contentsOf: [a, b, cc, a, cc, dd])
            }
        }

        // The ship, while it is still over the map.
        if r.shipT < 1 {
            let dir = r.shipDir
            let m = float4x4(translation: r.shipPos) * float4x4(rotationY: atan2(-dir.x, -dir.z))
            f.items.append(DrawItem(model: dropshipModel, matrix: m, baked: float4(0, 0, 0, 1)))
            // Engine glow at the back.
            let back = r.shipPos - dir * 34 + float3(0, 2, 0)
            f.lights.append(DynamicLight(position: back, radius: 30, color: float3(6, 3, 1)))
        }

        // Aboard: the camera rides behind and above the ship, looking where the player looks.
        if let p = game.player, p.kit.aboard {
            let fwd = viewForward(yaw: p.yaw, pitch: p.pitch)
            f.eye = r.shipPos - fwd * 70 + float3(0, 14, 0)
            f.yaw = p.yaw
            f.pitch = p.pitch
            f.vmItems.removeAll()
            f.vmSkins.removeAll()
            f.vmParticles.removeAll()
        }
    }

    /// The ammo box model, centred on its base and about a metre across, for loot that has no model of its own.
    var lootBoxAlign: float4x4 {
        let b = lootBox.bounds
        let s = 1 / Swift.max(b.size.x, Swift.max(b.size.y, b.size.z))
        return float4x4(scale: float3(repeating: s)) * float4x4(translation: float3(-b.center.x, -b.min.y, -b.center.z))
    }
}

/// A plain model built from boxes, with one material: the dropship.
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

    /// An original heavy-lift ship: a long hull, swept wings, twin tail booms and four engine pods. Nose toward -Z.
    static func dropshipBoxes() -> [AABB] {
        func b(_ x0: Float, _ x1: Float, _ y0: Float, _ y1: Float, _ z0: Float, _ z1: Float) -> AABB {
            AABB(min: float3(x0, y0, z0), max: float3(x1, y1, z1))
        }
        return [
            b(-5, 5, -3, 4, -30, 30), b(-3.5, 3.5, -2, 3, -38, -30), b(-2, 2, -1, 2, -42, -38),   // hull and nose
            b(-26, 26, 0.5, 1.5, -6, 8), b(-34, -26, 0.8, 1.4, 0, 8), b(26, 34, 0.8, 1.4, 0, 8),   // wings
            b(-20, -14, -1.5, 2.5, -10, 10), b(14, 20, -1.5, 2.5, -10, 10),                         // engine pods
            b(-31, -27, -1, 2, -4, 9), b(27, 31, -1, 2, -4, 9),
            b(-9, -7, 0, 9, 24, 40), b(7, 9, 0, 9, 24, 40), b(-12, 12, 8, 9.5, 32, 40),            // tail booms and plane
            b(-4, 4, -4.5, -3, 0, 26),                                                              // open ramp bay
        ]
    }
}
