import Foundation
import simd

// Cars that blow up and walls that give way, on the big map (`Destruction.swift` has the shapes). The host decides: a
// mech's foot coming down on a car, or a mech landing on one, or a rocket or grenade going off by one, blows it up; a
// rocket, a launcher's grenade or a thrown frag going off against a building's wall blows a hole in it. It tells the
// others (`NetEvent.carBlown`, `.wallHole`), and someone joining part way is sent what has been destroyed so far with
// the loot (`LootSyncPacket`). Every Mac then makes the same change: collision, what bullets meet, what is drawn.

/// A car set alight by one beside it going off, which goes up itself in a moment.
struct PendingCarBlast {
    var prop: Int32
    var t: Float
    var by: Int
}

extension Game {
    /// What a car does going off: to soldiers within the radius (most at the middle), and to mechs.
    static let carBlastRadius: Float = 7.5
    static let carBlastDamage: Float = 115
    static let carBlastVsMech: Float = 220
    /// What a mech takes from a car it stamps on.
    static let carStompVsMech: Float = 60
    /// A wreck is this much of the car's height.
    static let wreckFlatten: Float = 0.42

    /// How close to a car a blast must be to set it off.
    static func carReach(_ kind: UInt8) -> Float {
        switch kind {
        case Projectile.Kind.mechRocket.rawValue: return 2.2
        case Projectile.Kind.rocket.rawValue: return 2.0
        case Projectile.Kind.grenade.rawValue: return 1.6
        case Projectile.Kind.plasma.rawValue: return Mech.plasmaCarReach
        case Projectile.Kind.boulder.rawValue, Projectile.Kind.boulderBrick.rawValue: return 3.5
        default: return 1.3
        }
    }

    // MARK: each step

    /// On the host, each step of a live match: cars a mech's feet come down on, and cars set off by a neighbour.
    func updateDestruction(dt: Float) {
        guard role != .client, let city = map.city else { return }
        if !pendingCarBlasts.isEmpty {
            for i in pendingCarBlasts.indices { pendingCarBlasts[i].t -= dt }
            let due = pendingCarBlasts.filter { $0.t <= 0 }
            pendingCarBlasts.removeAll { $0.t <= 0 }
            for b in due { blowCar(b.prop, by: b.by >= 0 ? soldier(b.by) : nil) }
        }
        // What a mech walks into out in the open (`GamePieces.swift`).
        for m in mechs where m.landed { smashPieces(m) }
        guard !city.cars.cars.isEmpty else { return }
        for m in mechs where m.landed { crushCars(under: m) }
    }

    /// Cars under a mech's feet: a foot that comes down on one, or swings into it, crushes it.
    func crushCars(under m: Mech) {
        guard let cars = map.city?.cars else { return }
        var any = false
        cars.near(m.pos, radius: m.spec.radius * 2.5) { _ in any = true }
        guard any else { return }
        let p = pose(of: m)
        let fwd = float3(-sin(m.legYaw), 0, -cos(m.legYaw))
        let k = Mech.size
        var crushed: [Int32] = []
        for i in 0..<2 {
            // The foot, heel to toe, as wide as its toes spread (a little wider than its shape for bullets, `Mech.shapes`):
            // a car between a mech's feet as it walks is stamped on, not stepped over. The ANVIL's claws spread wider.
            let heel = p.ankle[i] + float3(0, -0.12, 0) * k
            let toe = heel + fwd * (m.isAnvil ? 0.4 : 0.5) * k
            let r: Float = (m.isAnvil ? 0.5 : 0.36) * k
            let sole = p.ankle[i].y - m.spec.ankle
            let lo = simd_min(heel, toe) - r, hi = simd_max(heel, toe) + r
            cars.near((heel + toe) * 0.5, radius: 0.6 * k) { c in
                guard c.bounds.min.x < hi.x, c.bounds.max.x > lo.x, c.bounds.min.z < hi.z, c.bounds.max.z > lo.z,
                      sole < c.bounds.max.y + 0.35, sole > c.bounds.min.y - 1.5 else { return }
                crushed.append(c.prop)
            }
        }
        let state = world.damage.current
        for prop in crushed where state.wrecks[prop] == nil {
            blowCar(prop, by: m.pilot.flatMap { soldier($0) } ?? soldier(m.owner), crushedBy: m)
        }
    }

    /// A mech come down from the sky: whatever car is under it goes. Returns whether any did.
    @discardableResult
    func crushCars(landing m: Mech) -> Bool {
        guard role != .client, let cars = map.city?.cars else { return false }
        var under: [Int32] = []
        cars.near(m.pos, radius: m.spec.radius * 0.95) { c in
            if c.bounds.min.y < m.pos.y + 1 && c.bounds.max.y > m.pos.y - 3 { under.append(c.prop) }
        }
        for prop in under { blowCar(prop, by: soldier(m.owner), crushedBy: m) }
        return !under.isEmpty
    }

    /// Cars a blast at `p` reaches: each goes up.
    func blastCars(at p: float3, reach: Float, by owner: Soldier?) {
        guard role != .client, let cars = map.city?.cars else { return }
        var hit: [Int32] = []
        cars.near(p, radius: reach) { c in
            let d = simd_max(simd_max(c.bounds.min - p, p - c.bounds.max), .zero)
            if length(d) <= reach { hit.append(c.prop) }
        }
        for prop in hit { blowCar(prop, by: owner) }
    }

    /// On the host: car `prop` blows up. It hurts those round it (who set it off and their enemies, as any blast) and,
    /// a little, mechs; it is left a burning wreck; a car parked hard by may go up too, a moment later.
    func blowCar(_ prop: Int32, by owner: Soldier?, crushedBy: Mech? = nil) {
        guard role != .client, let center = wreckCar(prop) else { return }
        presentCarBlast(at: center, stomped: crushedBy != nil)
        onNetEvent?(.carBlown(prop: UInt32(prop), pos: center))
        let at = center + float3(0, 0.9, 0)
        hurtStructure(at: at, damage: Game.carVsStructure.damage, reach: Game.carVsStructure.reach, by: owner)
        if let owner {
            noiseEvents.append((at, owner.team, 0))
            let weapon = crushedBy != nil ? "Mech stomp" : "Car blast"
            for v in soldiers where v.alive && v.mechID == nil && !v.kit.aboard && (v === owner || isEnemy(v, owner)) {
                let exposed = [v.chest, v.headCenter, v.pos + float3(0, 0.3, 0)].filter { world.lineOfSight(at, $0) }
                guard let d = exposed.map({ length($0 - at) }).min(), d < Game.carBlastRadius else { continue }
                var dmg = Game.carBlastDamage * pow(1 - d / Game.carBlastRadius, 1.2) * (v === owner ? 0.5 : 1)
                hurtByMech(v, &dmg, by: owner, weapon: weapon, headshot: false)
            }
        }
        // Mechs: the one that stamped on it barely feels it; another close by takes a knock.
        for m in mechs where m.landed {
            if m === crushedBy {
                damageMech(m, Game.carStompVsMech, by: nil, at: at)
                continue
            }
            let d = m.shapes(pose(of: m)).map { c -> Float in
                let ab = c.b - c.a
                let t = simd_clamp(dot(at - c.a, ab) / Swift.max(dot(ab, ab), 1e-4), 0, 1)
                return Swift.max(0, length(at - (c.a + ab * t)) - c.r)
            }.min() ?? .greatestFiniteMagnitude
            guard d < Game.carBlastRadius else { continue }
            let enemy = owner.map { $0.squad != m.squad } ?? false
            damageMech(m, Game.carBlastVsMech * (1 - 0.6 * d / Game.carBlastRadius), by: enemy ? owner : nil, at: at)
        }
        // The next car along, if it is parked close enough to catch.
        if let cars = map.city?.cars, let me = cars.car(prop: prop) {
            let state = world.damage.current
            cars.near(center, radius: 6) { c in
                guard c.prop != prop, state.wrecks[c.prop] == nil, !pendingCarBlasts.contains(where: { $0.prop == c.prop }) else { return }
                let gap = simd_max(simd_max(c.bounds.min - me.bounds.max, me.bounds.min - c.bounds.max), .zero)
                guard length(float2(gap.x, gap.z)) < 1.2, randf(0, 1) < 0.45 else { return }
                pendingCarBlasts.append(PendingCarBlast(prop: c.prop, t: randf(0.8, 1.8), by: owner?.id ?? -1))
            }
        }
    }

    /// On every Mac: car `prop` becomes its wreck, flattened onto the ground where it stood: drawn so, met so by bullets
    /// (`ShotScene`), and collided with so (its own collision boxes flattened the same). Returns its middle, or nil if it
    /// is no car or a wreck already.
    @discardableResult
    func wreckCar(_ prop: Int32) -> float3? {
        guard let city = map.city, prop >= 0, Int(prop) < city.props.count, let car = city.cars.car(prop: prop),
              world.damage.current.wrecks[prop] == nil, !world.damage.current.gone.contains(prop) else { return nil }
        let p = city.props[Int(prop)]
        let base = p.position.y
        let f = Game.wreckFlatten
        let model = float4x4(translation: p.position) * p.turn * float4x4(scale: p.stretch * p.scale)
        let flat = float4x4(translation: float3(0, base, 0)) * float4x4(scale: float3(1, f, 1)) * float4x4(translation: float3(0, -base, 0)) * model
        for i in car.solids where Int(i) < world.solids.count {
            let b = world.solids[Int(i)]
            world.shrinkSolid(Int(i), to: AABB(min: float3(b.min.x, base + (b.min.y - base) * f, b.min.z),
                                               max: float3(b.max.x, base + (b.max.y - base) * f, b.max.z)))
        }
        var c = car.bounds.center
        c.y = base + (c.y - base) * f
        world.damage.change { $0.wrecks[prop] = CityDamage.Wreck(model: flat, inverse: flat.inverse, center: c) }
        return c
    }

    /// Everything you see and hear of a car going up, on the host and on clients alike.
    func presentCarBlast(at c: float3, stomped: Bool) {
        if stomped { onSound?(.impact(c, metal: true)) }
        onSound?(.explosion(c))
        effects.addExplosion(at: c - float3(0, 0.2, 0))
        effects.addCarWreckage(at: c)
        throwPanels(from: c)
        effects.addFire(at: c + float3(0, 0.25, 0), size: 1, life: 26)
        if let g = world.raycast(origin: c + float3(0, 0.3, 0), dir: float3(0, -1, 0), maxT: 3) {
            effects.addScorch(at: g.position, normal: g.normal)
        }
        if let me = player, me.alive { shake = Swift.max(shake, saturate(1 - length(me.pos - c) / 28)) }
    }

    // MARK: walls

    /// On the host: a rocket or grenade (`kind`) going off at `p` against a building's wall blows a hole in it. `hit` is
    /// the surface it struck, if it struck one; otherwise the nearest wall within a step of it.
    @discardableResult
    func blastWall(at p: float3, hit: RayHit?, kind: UInt8) -> WallHole? {
        guard role != .client, map.city != nil, world.damage.current.holes.count < CityDamage.maxHoles else { return nil }
        var spots: [(at: float3, normal: float3)] = []
        if let h = hit { spots.append((h.position, h.normal)) }
        // Lying against a wall, or gone off beside one.
        let from = p + float3(0, 0.25, 0)
        var nearest: (t: Float, at: float3, normal: float3)?
        let state = world.damage.current
        for d in [float3(1, 0, 0), float3(-1, 0, 0), float3(0, 0, 1), float3(0, 0, -1)] {
            let h = world.shots?.cast(origin: from, dir: d, maxT: 0.9, damage: state, only: ShotScene.cut).map { RayHit(t: $0.t, position: from + d * $0.t, normal: $0.normal, isMetal: false) }
                ?? world.raycast(origin: from, dir: d, maxT: 0.9)
            if let h, h.t < (nearest?.t ?? .greatestFiniteMagnitude) { nearest = (h.t, h.position, h.normal) }
        }
        if let n = nearest { spots.append((n.at + float3(0, kind & 0x7F == WallHole.frag ? 0.35 : 0, 0), n.normal)) }
        for s in spots {
            guard let hole = planHole(at: s.at, normal: s.normal, kind: kind), applyHole(hole) else { continue }
            presentHole(hole)
            onNetEvent?(.wallHole(hole))
            return hole
        }
        return nil
    }

    /// One of the thin walls of a building with insides, drawn close up and solid: what can be holed. A tower is one
    /// solid block (no hole: there is nothing behind its face), and floors, roofs and the ground are not walls.
    static func isWallBox(_ b: CityBox) -> Bool {
        b.shape == .box && b.walk == nil && b.flags & CityBox.solid != 0 && b.flags & CityBox.detail != 0
            && b.flags & (CityBox.hidden | CityBox.shell) == 0 && b.max.y - b.min.y > 0.15
    }

    /// The boxes of the city near a box (by the chunks they are filed in), each once.
    private func cityBoxes(near r: AABB, margin: Float = 64) -> [Int] {
        guard let city = map.city else { return [] }
        var out: [Int] = []
        let x0 = r.min.x - margin, x1 = r.max.x + margin, z0 = r.min.z - margin, z1 = r.max.z + margin
        var seen = Set<Int>()
        var z = z0
        while z <= z1 + CityModel.chunkSize {
            var x = x0
            while x <= x1 + CityModel.chunkSize {
                let c = city.chunkIndex(Swift.min(x, x1), Swift.min(z, z1))
                if seen.insert(c).inserted {
                    for i in city.chunks[c].boxes where city.boxes[i].aabb.overlaps(r) { out.append(i) }
                }
                x += CityModel.chunkSize
            }
            z += CityModel.chunkSize
        }
        return out
    }

    /// Where the hole would go: the wall struck at `q` (facing `normal`), its stretch of wall, and a hole that fits on it
    /// (moved along or made smaller so it stays off the wall's ends; cut off at its foot, and under a floor or roof
    /// that sits on it). Nil when what was struck is no wall that can be holed.
    func planHole(at q: float3, normal: float3, kind: UInt8) -> WallHole? {
        guard let city = map.city else { return nil }
        // A wall that has come down has nothing left to hole.
        let down = world.damage.current.down
        let alongX = abs(normal.x) >= abs(normal.z)
        let struck: Float = alongX ? normal.x : normal.z
        guard abs(struck) >= 0.7, abs(normal.y) < 0.5 else { return nil }
        let ax = alongX ? 0 : 2, ux = alongX ? 2 : 0
        func thickness(_ b: AABB) -> Float { b.max[ax] - b.min[ax] }
        // The face of a box that looks along `sign` (+1 or -1 on the wall's axis).
        func face(_ b: AABB, _ sign: Float) -> Float { sign > 0 ? b.max[ax] : b.min[ax] }
        // The wall struck: its face at or a little behind the point (what is fixed in front of it: sills, frames).
        let ws: Float = struck > 0 ? 1 : -1
        var hit: (i: Int, s: Float)?
        for i in cityBoxes(near: AABB(min: q - 0.8, max: q + 0.8), margin: 48) {
            let b = city.boxes[i]
            guard Game.isWallBox(b), !down.has(box: b.part) else { continue }
            let box = b.aabb
            let t = thickness(box)
            guard t > 0.04, t <= 0.5 else { continue }
            let s = (face(box, ws) - q[ax]) * ws
            guard s >= -0.65, s <= 0.06 else { continue }
            guard q[ux] >= box.min[ux] - 0.03, q[ux] <= box.max[ux] + 0.03, q.y >= box.min.y - 0.03, q.y <= box.max.y + 0.03 else { continue }
            if hit == nil || abs(s) < abs(hit!.s) { hit = (i, s) }
        }
        guard let (wi, _) = hit else { return nil }
        let wall = city.boxes[wi]
        let depth = thickness(wall.aabb)
        let interior = wall.flags & CityBox.interior
        // Its stretch of wall: the pieces in the same plane joined to it (between and over and under windows, floor on
        // floor), in world coordinates along the wall (`ux`) and up.
        var candidates: [(u0: Float, u1: Float, y0: Float, y1: Float)] = []
        var start = -1
        for i in cityBoxes(near: AABB(min: q - float3(30, 40, 30), max: q + float3(30, 40, 30)), margin: 48) {
            let b = city.boxes[i]
            guard Game.isWallBox(b), !down.has(box: b.part), b.flags & CityBox.interior == interior else { continue }
            let box = b.aabb
            guard abs(box.min[ax] - wall.min[ax]) < 0.02, abs(thickness(box) - depth) < 0.03 else { continue }
            if i == wi { start = candidates.count }
            candidates.append((box.min[ux], box.max[ux], box.min.y, box.max.y))
        }
        guard start >= 0 else { return nil }
        var joined: Set<Int> = [start], queue = [start]
        while let k = queue.popLast() {
            let a = candidates[k]
            for (j, b) in candidates.enumerated() where !joined.contains(j) {
                if b.u0 <= a.u1 + 0.05 && b.u1 >= a.u0 - 0.05 && b.y0 <= a.y1 + 0.05 && b.y1 >= a.y0 - 0.05 {
                    joined.insert(j)
                    queue.append(j)
                }
            }
        }
        let X0 = joined.map { candidates[$0].u0 }.min()!, X1 = joined.map { candidates[$0].u1 }.max()!
        let Y0 = joined.map { candidates[$0].y0 }.min()!, Y1 = joined.map { candidates[$0].y1 }.max()!
        guard Y1 - Y0 > 0.9 else { return nil }
        // A building's outside wall is holed from its outside, whichever side it was struck from, so that what is fixed
        // to its outside (trim, sills, frames) goes with it. Its inside is the side its foundation runs under.
        var outSign = ws
        if interior == 0 {
            func underfoot(_ sign: Float) -> Bool {
                var p = q
                p[ax] = face(wall.aabb, sign) + sign * 0.8
                p.y = Y0 - 0.3
                return cityBoxes(near: AABB(min: p - 0.01, max: p + 0.01), margin: 64).contains { i in
                    let b = city.boxes[i]
                    return b.flags & CityBox.solid != 0 && b.flags & CityBox.shell == 0 && b.aabb.contains(p)
                }
            }
            if underfoot(ws) && !underfoot(-ws) { outSign = -ws }
        }
        let faceOut: FacadeFace = alongX ? (outSign > 0 ? .east : .west) : (outSign > 0 ? .south : .north)
        let plane = face(wall.aabb, outSign)
        // Something on top of the wall (a floor over an inside wall, a pitched roof): the hole stops under it.
        let probe = AABB(min: float3(q.x, Y1 + 0.02, q.z) - float3(3, 0, 3), max: float3(q.x, Y1 + 0.25, q.z) + float3(3, 0, 3))
        var capped = false
        for i in cityBoxes(near: probe, margin: 48) {
            let b = city.boxes[i]
            guard b.flags & CityBox.shell == 0 else { continue }
            let box = b.aabb
            // Over the wall's own footprint, across its thickness.
            let s0 = (face(box, outSign) - plane) * outSign, s1 = s0 - thickness(box)
            if s0 > -depth + 0.03 && s1 < -0.03 && box.min.y < Y1 + 0.25 && box.max.y > Y1 + 0.01
                && box.max[ux] > q[ux] - 3 && box.min[ux] < q[ux] + 3 { capped = true; break }
        }
        // The hole's own shape first (its ragged edge reaches a little past its radius), then where it fits: along the
        // wall clear of its ends, and between its foot and what is on top of it.
        let seed = UInt32.random(in: 1...UInt32.max, using: &simRandom)
        var radius = WallHole.radius(of: kind)
        var center = q
        center[ax] = plane
        let probeShape = HoleShape(WallHole(center: center, face: faceOut.rawValue, radius: radius, seed: seed, thickness: depth,
                                            yMin: Y0, yMax: Y1, kind: kind, mat: 0, tint: 0))
        let spread = probeShape.rMax / radius
        let margin: Float = 0.1
        if (X1 - X0) * 0.5 - margin < radius * spread { radius = ((X1 - X0) * 0.5 - margin) / spread }
        guard radius >= 0.45 else { return nil }
        let rMax = radius * spread
        center[ux] = simd_clamp(q[ux], X0 + rMax + margin, X1 - rMax - margin)
        center.y = Swift.max(center.y, Y0 + 0.3 * radius)
        center.y = Swift.min(center.y, capped ? Y1 - 0.3 * radius : Y1 - 0.2)
        // A hole that would leave a low sill of wall at the floor goes through to it instead: a breach, cut flat at the
        // floor and taller than it is wide, a way through for someone standing (a rocket's is), not a step to trip on.
        var holeKind = kind
        let lowest = probeShape.corners.map { $0.y * radius / probeShape.hole.radius }.min() ?? -radius
        if center.y + lowest - Y0 < 0.45 {
            holeKind |= WallHole.breach
            center.y = Swift.min(center.y, Y0 + 0.75 * radius * WallHole.breachTall)
            if capped { center.y = Swift.min(center.y, Y1 - 0.3 * radius) }
        }
        return WallHole(center: center, face: faceOut.rawValue, radius: radius, seed: seed, thickness: depth, yMin: Y0 + 0.005,
                        yMax: capped ? Y1 - 0.005 : WallHole.open, kind: holeKind, mat: wall.mat.rawValue, tint: wall.tint)
    }

    /// On every Mac: blows hole `h` in its wall: its collision cut away, and its edge and rubble made (and those of the
    /// holes it runs into made again). Returns false if it is already there (or can't be).
    @discardableResult
    func applyHole(_ h: WallHole) -> Bool {
        guard h.isSane, map.city != nil else { return false }
        let before = world.damage.current
        guard !before.holes.contains(h), before.holes.count < CityDamage.maxHoles else { return false }
        let shape = HoleShape(h)
        carveCollision(shape)
        // What was fixed to the wall there, or stood against it, goes with it.
        let blown = propsBlownOff(shape).filter { !before.gone.contains($0) }
        if let city = map.city {
            for prop in blown {
                for i in city.propSolids[prop] ?? 0..<0 where Int(i) < world.solids.count { world.carveSolid(Int(i), into: []) }
            }
        }
        world.damage.change {
            $0.holes.append(h)
            $0.shapes.append(shape)
            $0.meshes.append(HoleMesh())
            $0.gone.formUnion(blown)
        }
        let all = world.damage.current.shapes
        let reach = AABB(min: shape.bounds.min - 0.1, max: shape.bounds.max + 0.1)
        var made: [(Int, HoleMesh)] = []
        for (k, s) in all.enumerated() where k == all.count - 1 || s.bounds.overlaps(reach) {
            let others = all.enumerated().filter { $0.offset != k && $0.element.bounds.overlaps(AABB(min: s.bounds.min - 0.1, max: s.bounds.max + 0.1)) }.map(\.element)
            made.append((k, holeMesh(s, others: others)))
        }
        let downNear = downParts(near: reach)
        if !downNear.isEmpty { made = made.map { ($0.0, Game.trim($0.1, downNear)) } }
        world.damage.change { st in for (k, m) in made where k < st.meshes.count { st.meshes[k] = m } }
        // Bullet marks and scorch on what is gone go with it.
        effects.removeDecals { shape.cuts($0) }
        return true
    }

    /// The props a hole takes with it: small ones (a lamp, a sign, an air conditioner, a shelf) that stand in it, from a
    /// little behind the wall's inner face out as far as it cuts. Not cars, which a blast blows up instead.
    private func propsBlownOff(_ s: HoleShape) -> [Int32] {
        guard let city = map.city else { return [] }
        let r = AABB(min: s.bounds.min - 3, max: s.bounds.max + 3)
        var out: [Int32] = []
        var seen = Set<Int>()
        var z = r.min.z
        while z <= r.max.z + CityModel.chunkSize {
            var x = r.min.x
            while x <= r.max.x + CityModel.chunkSize {
                let c = city.chunkIndex(Swift.min(x, r.max.x), Swift.min(z, r.max.z))
                if seen.insert(c).inserted {
                    for i in city.chunks[c].props {
                        let p = city.props[i]
                        guard r.contains(p.position), !CarIndex.isCar(city.propModels[Int(p.model)]), let d = city.drawnProp(i) else { continue }
                        let size = d.bounds.max - d.bounds.min
                        guard Swift.max(size.x, size.y, size.z) < 2.5 else { continue }
                        let l = s.local(d.bounds.center)
                        let y = d.bounds.center.y
                        if l.z >= s.sIn - 0.3, l.z <= s.sOut, y >= s.hole.yMin - 0.2, y <= s.hole.yMax, s.inOutline(float2(l.x, l.y)) {
                            out.append(Int32(i))
                        }
                    }
                }
                x += CityModel.chunkSize
            }
            z += CityModel.chunkSize
        }
        return out
    }

    /// Takes the hole out of the collision: each box of the wall and what is fixed to it (not a floor, or the wall across
    /// its end, which reach further in) is split into the boxes round it (`HoleShape.collisionCuts`).
    private func carveCollision(_ s: HoleShape) {
        let cuts = s.collisionCuts()
        guard !cuts.isEmpty else { return }
        let r = s.bounds
        var seen = Set<Int>()
        var targets: [Int] = []
        world.eachSolidIndex(x0: r.min.x, x1: r.max.x, z0: r.min.z, z1: r.max.z) { i in
            if seen.insert(i).inserted { targets.append(i) }
        }
        let c = s.hole.center
        for i in targets.sorted() {
            let tag = world.solidTags[i]
            guard tag == SolidTag.box || tag == SolidTag.facade || tag == SolidTag.beam || tag == SolidTag.piece else { continue }
            let b = world.solids[i]
            guard b.overlaps(r) else { continue }
            // How far in it reaches, behind the wall's outer face.
            let inner: Float
            if s.n.x > 0.5 { inner = b.min.x - c.x } else if s.n.x < -0.5 { inner = c.x - b.max.x } else if s.n.z > 0.5 { inner = b.min.z - c.z } else { inner = c.z - b.max.z }
            guard inner >= s.sIn - 0.03 else { continue }
            var pieces = [b]
            for cut in cuts { pieces = pieces.flatMap { $0.subtracting(cut) } }
            if pieces.count == 1 && pieces[0].min == b.min && pieces[0].max == b.max { continue }
            world.carveSolid(i, into: pieces)
        }
    }

    /// The wall's pieces round a hole, in its own frame (across, up from its middle): where there is wall to break.
    func wallRects(_ s: HoleShape) -> [(u0: Float, u1: Float, v0: Float, v1: Float)] {
        guard let city = map.city else { return [] }
        let down = world.damage.current.down
        let h = s.hole
        let alongX = abs(s.n.x) > 0.5
        let ax = alongX ? 0 : 2
        let out: Float = alongX ? s.n.x : s.n.z
        let plane = h.center[ax]
        var rects: [(Float, Float, Float, Float)] = []
        for i in cityBoxes(near: AABB(min: s.bounds.min - 0.2, max: s.bounds.max + 0.2), margin: 48) {
            let b = city.boxes[i]
            guard Game.isWallBox(b), !down.has(box: b.part) else { continue }
            let box = b.aabb
            let face = out > 0 ? box.max[ax] : box.min[ax]
            guard abs(face - plane) < 0.02, abs((box.max[ax] - box.min[ax]) - h.thickness) < 0.03 else { continue }
            var lo = float2(repeating: .greatestFiniteMagnitude), hi = -lo
            for k in 0..<8 {
                let p = float3(k & 1 == 0 ? box.min.x : box.max.x, k & 2 == 0 ? box.min.y : box.max.y, k & 4 == 0 ? box.min.z : box.max.z)
                let l = s.local(p)
                lo = simd_min(lo, float2(l.x, l.y))
                hi = simd_max(hi, float2(l.x, l.y))
            }
            rects.append((lo.x, hi.x, lo.y, hi.y))
        }
        return rects
    }

    /// How far out in front of the wall's face what is fixed to it stands at a point of its plane (a sill, a frame, trim):
    /// where a hole's broken edge reaches out to. Zero where there is only the wall.
    private func frontDepth(_ s: HoleShape, _ q: float2) -> Float {
        guard let scene = world.shots else { return 0 }
        let start = s.world(q.x, q.y, WallHole.reach + 0.05)
        guard let hit = scene.cast(origin: start, dir: -s.n, maxT: WallHole.reach + 0.08, only: ShotScene.cut | ShotScene.facade),
              dot(hit.normal, s.n) > 0.3 else { return 0 }
        return simd_clamp(WallHole.reach + 0.05 - hit.t, 0, WallHole.reach)
    }

    /// What a broken wall shows inside: brick stays brick; plaster, render, siding and the rest show the grey block
    /// they were laid on.
    static func brokenCore(mat: UInt8, tint: UInt8) -> UInt32 {
        let m = CityMat(rawValue: mat) ?? .concrete
        switch m {
        case .brick, .sootbrick, .ashlar, .dressed, .sandstone, .flagstone: return UInt32(mat) | UInt32(tint) << 8
        default: return UInt32(CityMat.cinder.rawValue) | UInt32(CityTint.darkConcrete) << 8
        }
    }

    /// A hole's broken edge, through the wall and whatever is fixed to it, wherever there was wall (not across a window
    /// it runs into, nor inside another hole), and its rubble.
    func holeMesh(_ s: HoleShape, others: [HoleShape]) -> HoleMesh {
        var mesh = HoleMesh()
        let h = s.hole
        let info = Game.brokenCore(mat: h.mat, tint: h.tint)
        let rects = wallRects(s)
        func wall(_ q: float2) -> Bool { rects.contains { q.x >= $0.u0 - 0.004 && q.x <= $0.u1 + 0.004 && q.y >= $0.v0 - 0.004 && q.y <= $0.v1 + 0.004 } }
        let vLo = h.yMin - h.center.y, vHi = h.yMax - h.center.y
        var edges: [(a: float2, b: float2, inward: float2)] = []
        let cs = s.corners
        for k in 0..<cs.count {
            var a = cs[k], b = cs[(k + 1) % cs.count]
            // Cut to the heights it is cut between.
            if (a.y < vLo && b.y < vLo) || (a.y > vHi && b.y > vHi) { continue }
            func at(_ v: Float) -> float2 { a + (b - a) * ((v - a.y) / (b.y - a.y)) }
            if a.y < vLo { a = at(vLo) } else if b.y < vLo { b = at(vLo) }
            if a.y > vHi { a = at(vHi) } else if b.y > vHi { b = at(vHi) }
            let e = b - a
            guard length(e) > 1e-4 else { continue }
            edges.append((a, b, normalize(float2(-e.y, e.x))))
        }
        if vLo > -s.rMax { for (x0, x1) in s.runs(at: vLo + 1e-4) { edges.append((float2(x0, vLo), float2(x1, vLo), float2(0, 1))) } }
        if vHi < s.rMax { for (x0, x1) in s.runs(at: vHi - 1e-4) { edges.append((float2(x1, vHi), float2(x0, vHi), float2(0, -1))) } }
        let back = -h.thickness
        var along: Float = 0
        for e in edges {
            let len = length(e.b - e.a)
            let pieces = Swift.max(1, Int((len / 0.12).rounded(.up)))
            let nrm = s.right * e.inward.x + float3(0, e.inward.y, 0)
            for j in 0..<pieces {
                let a = e.a + (e.b - e.a) * (Float(j) / Float(pieces)), b = e.a + (e.b - e.a) * (Float(j + 1) / Float(pieces))
                let m = (a + b) * 0.5
                let into = m - e.inward * 0.015
                defer { along += length(b - a) }
                guard wall(into) else { continue }
                if others.contains(where: { $0.cuts(s.world(into.x, into.y, back * 0.5)) }) { continue }
                let front = frontDepth(s, into)
                let p0 = s.world(a.x, a.y, back), p1 = s.world(b.x, b.y, back), p2 = s.world(b.x, b.y, front), p3 = s.world(a.x, a.y, front)
                let l0 = along, l1 = along + length(b - a)
                // Darker in the break than on the face: it sees little sky.
                func v(_ p: float3, _ u: Float, _ w: Float) -> CityVertex {
                    CityVertex(px: p.x, py: p.y, pz: p.z, nx: nrm.x, ny: nrm.y, nz: nrm.z, u: u, v: w, ao: 0.45, info: info, fw: WallMarks.building(info) ? WallMarks.loose : 0, fh: 0)
                }
                let flat = abs(nrm.y) > 0.5
                let v0 = v(p0, flat ? p0.x + p0.z : l0, flat ? 0 : back), v1 = v(p1, flat ? p1.x + p1.z : l1, flat ? 0 : back)
                let v2 = v(p2, flat ? p2.x + p2.z : l1, flat ? front - back : front), v3 = v(p3, flat ? p3.x + p3.z : l0, flat ? front - back : front)
                mesh.add(v0, v1, v2)
                mesh.add(v0, v2, v3)
            }
        }
        rubble(&mesh, s, info: info)
        return mesh
    }

    /// Lumps of the wall, on the floor inside and the ground outside under the hole: most of it blown in. Bullets meet each as a rough box;
    /// what is seen is a broken shape of that size in its place.
    private func rubble(_ mesh: inout HoleMesh, _ s: HoleShape, info: UInt32) {
        let h = s.hole
        var rng = SplitMix(UInt64(h.seed) &+ 0xD1B5_4A32_D192_ED03)
        let core = CityMat(rawValue: h.mat).map { Game.brokenInside($0, h.tint) } ?? info
        var looks = SplitMix(UInt64(h.seed) &+ 0x51A9_0D3B)
        var solid = HoleMesh(), seen = HoleMesh()
        let small = h.weapon == WallHole.frag || h.weapon == WallHole.laser
        let count = small ? 8 : 13
        let bottom = Swift.max(h.yMin, h.center.y - s.rMax)
        for _ in 0..<count {
            let inside = rng.chance(0.65)
            let u = rng.range(-1, 1) * h.radius * 1.15
            let depth: Float = inside ? -h.thickness - rng.range(0.12, 1.4) : rng.range(0.12, 1.1)
            var p = s.world(u, 0, depth)
            p.y = bottom + 0.35
            let floor = world.groundHeight(at: p, radius: 0.02)
            guard p.y - floor < 40 else { continue }
            let k: Float = small ? 0.75 : 1
            let half = float3(rng.range(0.05, 0.16), rng.range(0.035, 0.1), rng.range(0.05, 0.14)) * k
            let m = float4x4(translation: float3(p.x, floor + half.y * 0.55, p.z)) * float4x4(rotationY: rng.range(0, 2 * .pi))
                * float4x4(rotationX: rng.range(-0.3, 0.3))
            BrokenShape.add(looks.chance(0.4) ? .plate : .lump, looks.int(BrokenShape.variants), to: &seen, m, half, face: UInt32(h.mat) | UInt32(h.tint) << 8, core: core,
                            ao: 0.7, rich: false)
            var corner: [float3] = []
            for c in 0..<8 {
                let sgn = float3(c & 1 == 0 ? -1 : 1, c & 2 == 0 ? -1 : 1, c & 4 == 0 ? -1 : 1)
                corner.append(m.transformPoint(sgn * half * float3(rng.range(0.7, 1.15), rng.range(0.7, 1.15), rng.range(0.7, 1.15))))
            }
            // The six faces, each as two triangles turned outward.
            let faces: [(Int, Int, Int, Int)] = [(0, 2, 3, 1), (4, 5, 7, 6), (0, 1, 5, 4), (2, 6, 7, 3), (0, 4, 6, 2), (1, 3, 7, 5)]
            let mid = corner.reduce(float3.zero, +) / 8
            for (a, b, c, d) in faces {
                var nrm = normalize(cross(corner[b] - corner[a], corner[c] - corner[a]))
                if dot(nrm, (corner[a] + corner[c]) * 0.5 - mid) < 0 { nrm = -nrm }
                func v(_ i: Int) -> CityVertex {
                    let q = corner[i]
                    return CityVertex(px: q.x, py: q.y, pz: q.z, nx: nrm.x, ny: nrm.y, nz: nrm.z, u: q.x + q.z, v: q.y, ao: 0.7, info: info, fw: WallMarks.building(info) ? WallMarks.loose : 0, fh: 0)
                }
                solid.add(v(a), v(b), v(c))
                solid.add(v(a), v(c), v(d))
            }
        }
        mesh.vertices += seen.vertices
        mesh.tris += solid.tris
        mesh.bounds.min = simd_min(mesh.bounds.min, solid.bounds.min)
        mesh.bounds.max = simd_max(mesh.bounds.max, solid.bounds.max)
    }

    /// Everything you see and hear of a wall giving way, on the host and on clients alike: dust out both sides, lumps of
    /// it flying in and falling.
    func presentHole(_ h: WallHole) {
        let s = HoleShape(h)
        let bottom = Swift.max(h.yMin, h.center.y - s.rMax)
        var pin = s.world(0, 0, -h.thickness - 0.6), pout = s.world(0, 0, 0.6)
        pin.y = bottom + 0.4
        pout.y = bottom + 0.4
        let tint = CityTint.palette[Int(h.tint) % CityTint.palette.count]
        let base: float3 = h.mat == CityMat.brick.rawValue || h.mat == CityMat.sootbrick.rawValue ? float3(0.36, 0.22, 0.16) : float3(0.46, 0.44, 0.4)
        effects.addBreach(center: h.center + s.n * (-h.thickness * 0.5), out: s.n, right: s.right, radius: h.radius, color: base * tint,
                          floorIn: world.groundHeight(at: pin, radius: 0.05), floorOut: world.groundHeight(at: pout, radius: 0.05),
                          big: h.weapon != WallHole.frag && h.weapon != WallHole.laser)
        onSound?(.impact(h.center, metal: false))
        if let me = player, me.alive { shake = Swift.max(shake, 0.4 * saturate(1 - length(me.pos - h.center) / 14)) }
    }

    // MARK: blasts

    /// On the host: what a rocket or grenade going off at `p` destroys: a hole in the wall it went off against (`wall`,
    /// the surface it struck, if any) and the cars it reaches. Before anyone is hurt, so the blast reaches through
    /// the hole it makes.
    func blastDestruction(at p: float3, wall: RayHit?, kind: UInt8, by owner: Soldier?) {
        // On the team maps, red barrels close by catch (`Barrels.swift`).
        if !barrels.isEmpty { blastBarrels(at: p, by: owner) }
        guard role != .client, map.city != nil else { return }
        blastWall(at: p, hit: wall, kind: kind)
        blastCars(at: p, reach: Game.carReach(kind), by: owner)
        // And the parts of buildings it reaches (`GameCollapse.swift`), which may bring them down.
        blastStructure(at: p, kind: kind, by: owner)
    }

    // MARK: in step with the host

    /// What has been destroyed so far, for someone joining part way (`LootSyncPacket`).
    var destructionRecords: (wrecks: [UInt32], holes: [WallHole]) {
        let s = world.damage.current
        return (s.wrecks.keys.sorted().map { UInt32($0) }, s.holes)
    }

    /// On a client that joined part way: what had been destroyed before it came.
    func applyDestruction(wrecks: [UInt32], holes: [WallHole]) {
        for w in wrecks where w < UInt32(Int32.max) { wreckCar(Int32(w)) }
        for h in holes { applyHole(h) }
    }

    /// A new match: every wall whole and every car back where it was parked.
    func resetDestruction() {
        // The cars found now, not at the first one blown up.
        if let c = map.city { _ = c.cars }
        pendingCarBlasts.removeAll()
        effects.clearFires()
        resetStreetLights()
        resetDoors()
        let s = world.damage.current
        let fallen = s.fallen.values.map { $0.bounds }
        for g in collapse.shapesGone.reversed() { world.moveProp(g.group, to: g.prisms) }
        collapse = CollapseState()
        guard !s.isEmpty || world.damagedSolids.changed > 0 || world.damagedSolids.added > 0 else { return }
        world.undoDamage()
        world.damage.change { st in
            st.holes.removeAll()
            st.shapes.removeAll()
            st.meshes.removeAll()
            st.wrecks.removeAll()
            st.gone.removeAll()
            st.down = PartBits()
            st.fallen.removeAll()
        }
        for r in fallen { rubbleChanged?(r) }
    }
}
