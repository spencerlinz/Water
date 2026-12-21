import Foundation
import Metal
import simd

/// What a royale match adds to the picture: loot on the ground, the ring's wall, and the dropship.
extension Presenter {
    /// Zip line cables and jump tower pads, on any map that has them.
    func addCourseFeatures(_ f: RenderFrame) {
        let eye = f.eye
        for z in game.world.ziplines where game.world.ziplineUp(z) {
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

        // Loot: the thing itself within 45 m, with a faint sheen round it close up, in the colour of the rounds a gun
        // takes. No columns of light or glowing pools: the player has to look.
        let up = float3(0, 1, 0)
        r.eachLoot(near: eye, within: 45) { i in
            var item = r.loot[i]
            // What lies in a death box is in the crate, not round it: it's seen in the inventory (`InventoryScreen`).
            if item.box >= 0 { return }
            // Floating on water (`Game.lootRest`): it bobs, a little low in it.
            if let level = game.world.waterLevel(item.pos.x, item.pos.z), abs(level - item.pos.y) < 0.12 {
                item.pos.y = level - 0.03 + 0.035 * sin(game.time * 1.7 + Float(i % 64) * 1.3)
            }
            let d = length(item.pos - eye)
            if d < 45 {
                let light = float4(0.06, 0.06, 0.06, 0.85)
                let spin = Float(i % 16) * 0.4
                if item.type == .gun {
                    let def = WeaponDef.def(item.gun)
                    let lying = float4x4(translation: item.pos + float3(0, 0.06, 0)) * float4x4(rotationY: spin) * float4x4(rotationX: .pi / 2) * float4x4(scale: float3(repeating: 1.12))
                    f.items.append(DrawItem(model: fitted(weaponModels[item.gun.rawValue], def, item.mods), matrix: lying * def.align, baked: light, castsShadow: false))
                    // A scope (or any sight) the gunsmith put on it lies on it still.
                    if var optic = opticItem(def, item.mods, at: lying, baked: light) {
                        optic.castsShadow = false
                        f.items.append(optic)
                    }
                    for var a in attachmentItems(def, item.mods, at: lying, baked: light) {
                        a.castsShadow = false
                        f.items.append(a)
                    }
                } else if item.type == .tag {
                    // Two steel tags on their chain, flat on the ground, one a little over the other.
                    let base = float4x4(translation: item.pos + float3(0, 0.012, 0)) * float4x4(rotationY: spin)
                    for (k, off) in [float3(0, 0, 0), float3(0.018, 0.006, 0.012)].enumerated() {
                        let m = base * float4x4(translation: off) * float4x4(rotationY: Float(k) * 0.35) * float4x4(scale: float3(0.06, 0.004, 0.034))
                        f.items.append(DrawItem(model: unitCube, matrix: m, baked: float4(0.2, 0.2, 0.2, 0.9), tint: float4(0.78, 0.76, 0.7, 1), castsShadow: false))
                    }
                    let chain = base * float4x4(translation: float3(-0.07, 0.003, 0)) * float4x4(scale: float3(0.09, 0.003, 0.004))
                    f.items.append(DrawItem(model: unitCube, matrix: chain, baked: float4(0.2, 0.2, 0.2, 0.9), tint: float4(0.6, 0.58, 0.52, 1), castsShadow: false))
                } else if item.type == .box, let look = lootLooks[item.type.rawValue] {
                    // A death box: the crate as it is (a metre and a quarter long), turned by whose it is.
                    let m = float4x4(translation: item.pos) * float4x4(rotationY: Float(item.count % 8) * 0.7) * look.align
                    f.items.append(DrawItem(model: look.model, matrix: m, baked: light, castsShadow: d < 25))
                } else if let look = lootLooks[item.type.rawValue] {
                    // Its own thing, a little larger than life so it reads at a distance, casting a shadow close up. A smoke
                    // borrows the flashbang's shape, grey.
                    let m = float4x4(translation: item.pos) * float4x4(rotationY: spin) * float4x4(scale: float3(repeating: LootLook.scale)) * look.align
                    if item.type == .smoke {
                        f.items.append(DrawItem(model: look.model, matrix: m, baked: light, tint: float4(0.55, 0.58, 0.6, 1), castsShadow: d < 15))
                    } else {
                        f.items.append(DrawItem(model: look.model, matrix: m, baked: light, castsShadow: d < 15))
                    }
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
            // Only the faintest sheen round it, close up, steady: enough to catch the eye in a dark corner, not a beacon.
            // Now that each kind has a shape of its own, it is small and sits on the thing itself, not a haze above it.
            if d < 22 && item.type != .box { quad(item.pos + float3(0, 0.09, 0), right * 0.15, up * 0.15, mode: 0, 0.13 * saturate(1 - d / 22)) }
            // A death box: a soft gold glint on its lid, so it isn't taken for a crate that was always there.
            if item.type == .box && d < 45 { quad(item.pos + float3(0, 0.5, 0), right * 0.45, up * 0.3, mode: 0, 0.3 * saturate(1.2 - d / 45)) }
            // A fallen squadmate's dog tag: a glint, and a thin gold beam over it for their squad to find it by.
            if item.type == .tag, let me = game.player, let owner = game.soldier(item.count), owner.squad == me.squad, !owner.alive {
                let pulse = 0.75 + 0.25 * sin(game.time * 4)
                quad(item.pos + float3(0, 0.12, 0), right * 0.35, up * 0.35, mode: 0, 0.9 * pulse)
                quad(item.pos + float3(0, 2.2, 0), right * 0.05, up * 2.2, mode: 1, 0.5 * pulse, u0: 1, u1: 0)
            }
        }

        // Buy stations: the supply terminal on its skid, its screen and "$" box lit, the beacon on its mast turning; the
        // nearest one near enough lights the street round it too. Without the model, a dark box with a green screen.
        let station = renderer.models.model("buy_station")
        let haveStation = BuyStation.drawn
        let spin = Float(game.time) * 2 * .pi * 0.9
        let nearest = r.stations.min { length($0.pos - eye) < length($1.pos - eye) }
        for st in r.stations where length(st.pos - eye) < 350 {
            let base = st.frame
            let vis = game.world.skyVisibility(at: st.pos + float3(0, 1.5, 0), samples: lightSamples)
            let light = float4(0.05, 0.05, 0.05, vis * 0.9 + 0.08)
            if haveStation {
                f.items.append(DrawItem(model: station, matrix: base, baked: light))
                f.items.append(DrawItem(model: renderer.models.model("buy_station_beacon"),
                                        matrix: base * float4x4(translation: float3(-0.3, 3.112, -0.12)) * float4x4(rotationY: spin), baked: light, castsShadow: false))
            } else {
                f.items.append(DrawItem(model: unitCube, matrix: base * float4x4(scale: float3(1.0, 2.0, 0.8)), baked: light, tint: float4(0.16, 0.18, 0.2, 1)))
                f.items.append(DrawItem(model: unitCube, matrix: base * float4x4(translation: float3(0, 1.3, 0.4)) * float4x4(scale: float3(0.7, 0.5, 0.03)),
                                        baked: float4(0.9, 1.2, 0.9, 1), tint: float4(0.25, 0.9, 0.4, 1)))
            }
            if let n = nearest, n.pos == st.pos, length(st.pos - eye) < 70 {
                // Its screen on the street, and the beacon sweeping round, brightest as it faces this way.
                f.lights.append(DynamicLight(position: base.transformPoint(float3(-0.3, 1.632, 0.808)), radius: 3.5, color: float3(0.3, 0.95, 0.45)))
                let beacon = base.transformPoint(float3(-0.3, 3.212, -0.12))
                let toEye = normalize(float2(eye.x - beacon.x, eye.z - beacon.z) + float2(0.001, 0))
                let facing = float2(cos(st.yaw + spin), -sin(st.yaw + spin))
                let sweep = 0.35 + 0.65 * Swift.max(0, dot(facing, toEye))
                f.lights.append(DynamicLight(position: beacon, radius: 9, color: float3(0.5, 3.0, 0.9) * sweep))
            }
        }

        // Downpour's shielded stations, their domes (`DownpourStations.swift`).
        addStationShields(f, r, eye: eye)

        // The ring's wall, where it passes near: a glowing curtain from below the ground to high in the sky. In Mech
        // Royale, the ring of each hex near, and the walls between hexes (`addHexWalls`).
        if let hx = r.hexes {
            addHexWalls(f, hx, eye: eye)
            if hx.phase == .final {
                ringCurtain(f, hx.finalCircle.c, hx.finalCircle.r, eye: eye)
            } else {
                for h in hx.ringedHexes {
                    guard let c = hx.circle(h), length(float2(eye.x, eye.z) - hx.board.centers[h]) < hx.board.size * 1.6 else { continue }
                    ringCurtain(f, c.c, c.r, eye: eye)
                }
            }
        } else {
            ringCurtain(f, r.center, r.radius, eye: eye)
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
        if directedCamera == nil, let p = game.player, p.kit.aboard {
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

    /// A ring's wall where it passes near the eye: a glowing curtain from below the ground to high in the sky.
    func ringCurtain(_ f: RenderFrame, _ c: float2, _ rad: Float, eye: float3) {
        let toEye = float2(eye.x, eye.z) - c
        let distToWall = abs(length(toEye) - rad)
        if distToWall < 600 && rad > 1 {
            let facing = atan2(toEye.y, toEye.x)
            let span = Swift.min(Float.pi, 900 / rad)
            // An energy field rather than a flat sheet: brightest along the ground and fading out high up, with slow bands
            // of light rising through it and drifting along, and a bright seam where it meets the ground.
            let n = 96
            let col = float3(0.25, 0.55, 1.0) * 0.22 * ringGlow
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

}

/// What a kind of loot looks like on the ground: a model of its own, at its real size, set down on its base.
struct LootLook {
    let model: Model
    /// Centres it over the spot it lies on, its lowest point on the ground.
    let align: float4x4

    /// Drawn this much larger than life, so a can or a cell is still made out across a room.
    static let scale: Float = 1.3

    static func modelName(_ type: LootType) -> String? {
        switch type {
        case .gun: return nil
        case .lightAmmo: return "loot_ammo_light"
        case .heavyAmmo: return "loot_ammo_heavy"
        case .marksmanAmmo: return "loot_ammo_marksman"
        case .shells:
            let made = FileManager.default.fileExists(atPath: AssetPath.root.appendingPathComponent("models/loot_ammo_shells/loot_ammo_shells.gltf").path)
            return made ? "loot_ammo_shells" : "loot_ammo_light"
        case .plate1: return "loot_plate1"
        case .plate2: return "loot_plate2"
        case .plate3: return "loot_plate3"
        case .patch: return "loot_patch"
        case .medpack: return "loot_medpack"
        case .cell: return "loot_cell"
        case .battery: return "loot_battery"
        case .frag: return "frag_grenade"
        case .flash: return "flashbang"
        case .smoke: return "smoke_grenade"
        // A mobile station folded up: a metal case.
        case .station: return "metal_tool_chest"
        // A death box: a closed military crate, where the fallen's things lie (`Royale.dropKit`).
        case .box: return "wooden_military_crate"
        case .cash: return "loot_cash"
        case .tag: return nil
        case .rockets:
            let made = FileManager.default.fileExists(atPath: AssetPath.root.appendingPathComponent("models/rocket_projectile/rocket_projectile.gltf").path)
            return made ? "rocket_projectile" : "loot_ammo_heavy"
        }
    }

    static func all(_ models: ModelLibrary) -> [LootLook?] {
        LootType.allCases.map { type in
            modelName(type).map { name in
                let m = models.model(name)
                let b = m.bounds
                return LootLook(model: m, align: float4x4(translation: float3(-b.center.x, -b.min.y, -b.center.z)))
            }
        }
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
