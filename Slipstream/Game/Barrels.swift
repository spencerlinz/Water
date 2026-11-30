import Foundation
import simd

// Barrels on the team maps (Austin's are scenery).
//
// The red ones (`Barrel_01`, the explosive one): three bullets set one off, or a blast close by: a frag, a rocket,
// another barrel going up. It goes off like a big grenade, credited to whoever set it off, and is gone for the rest of
// the match, every round of it: from what is drawn (`GameMap.barrelItems`), what bullets meet (`CityDamage.gone`, by its
// index in `GameMap.props`) and what is walked into (`World.removeProps`). A new match brings them back.
//
// The others (`barrel_03`, the wine barrels) never go off: a bullet shoves one along the ground the way it was going,
// turning it a little, and a blast close by throws it away from it, until it slides to a stop against the ground or
// whatever it meets. Their collision and their shape for bullets are a thing placed for the match (`World.addShotProp`)
// that moves with them; a new match puts them back where they stood.
//
// The host decides: `NetEvent.barrelBlown` and `.barrelPushed` tell everyone else, who slide the barrel the same way.

/// One barrel: its place in the map's props, which kind, where it stood when the match began and how far it has slid
/// and turned since, how it is moving, the bullets a red one has taken, and whether it has gone up.
struct MapBarrel {
    let prop: Int
    let explosive: Bool
    let home: AABB
    var offset = float3.zero
    var turn: Float = 0
    var vel = float2.zero
    var spin: Float = 0
    var hits = 0
    var blown = false
    var box: AABB { AABB(min: home.min + offset, max: home.max + offset) }
    var center: float3 { box.center }
    var moving: Bool { length_squared(vel) > 1e-4 || abs(spin) > 1e-3 }
}

/// A red barrel set alight by a blast beside it, which goes up itself in a moment.
struct PendingBarrelBlast {
    var barrel: Int
    var t: Float
    var by: Int
}

extension Game {
    static let barrelModel = "Barrel_01"
    /// The barrels that are shoved about and never go off.
    static let pushableBarrels: Set<String> = ["barrel_03", "wine_barrel_01"]
    /// Bullets it takes to set a red one off.
    static let barrelHits = 3
    /// A big grenade: half as far again as a frag, and a third harder.
    static let barrelBlastRadius: Float = Game.blastRadius * 1.5
    static let barrelBlastDamage: Float = Game.blastDamage * 1.35
    /// How close a blast must come to a red barrel to set it off, and how close another must stand to catch.
    static let barrelBlastReach: Float = 1.8
    static let barrelChainReach: Float = 3.5
    static let barrelWeapon = "BARREL"
    /// A shot barrel: the speed a bullet gives it along the ground, the most it can have, how quickly it slows (m/s each
    /// second), and how far a blast throws one.
    static let barrelShove: Float = 1.6
    static let barrelTopSpeed: Float = 5
    static let barrelFriction: Float = 4.5
    static let barrelBlastShove: Float = 4

    /// A barrel model's own box and collision prisms, read once each.
    private static var shapes: [String: (box: AABB, prisms: [Prism])] = [:]
    private static func shape(_ name: String) -> (box: AABB, prisms: [Prism])? {
        if let s = shapes[name] { return s }
        let tris = ShapeReader.model(name)
        guard !tris.isEmpty else { return nil }
        var lo = float3(repeating: .greatestFiniteMagnitude), hi = -lo
        for t in tris {
            for p in [t.0, t.1, t.2] {
                lo = simd_min(lo, p)
                hi = simd_max(hi, p)
            }
        }
        let s = (AABB(min: lo, max: hi), PropCollider.fit(key: name, triangles: tris))
        shapes[name] = s
        return s
    }

    /// Where barrel `b`'s model is in the world now.
    func barrelPlacement(_ b: MapBarrel) -> float4x4 {
        let p = map.props[b.prop]
        return float4x4(translation: p.position + b.offset) * float4x4(rotationY: p.yaw + b.turn) * float4x4(scale: float3(repeating: p.scale))
    }

    /// Its collision prisms where it is now.
    private func barrelPieces(_ b: MapBarrel) -> [Prism] {
        guard let s = Game.shape(map.props[b.prop].name) else { return [] }
        let m = barrelPlacement(b)
        return s.prisms.map { pr in
            Prism(points: pr.points.map { let w = m.transformPoint(float3($0.x, 0, $0.y)); return float2(w.x, w.z) },
                  y0: m.transformPoint(float3(0, pr.y0, 0)).y, y1: m.transformPoint(float3(0, pr.y1, 0)).y)
        }
    }

    /// The map's barrels, all where they stood and whole. On every Mac, as the map is loaded.
    func findBarrels() {
        barrels.removeAll()
        pendingBarrelBlasts.removeAll()
        guard map.city == nil else { return }
        for (i, p) in map.props.enumerated() where p.walk == nil && (p.name == Game.barrelModel || Game.pushableBarrels.contains(p.name)) {
            guard let s = Game.shape(p.name) else { continue }
            let m = float4x4(translation: p.position) * float4x4(rotationY: p.yaw) * float4x4(scale: float3(repeating: p.scale))
            var lo = float3(repeating: .greatestFiniteMagnitude), hi = -lo
            for k in 0..<8 {
                let c = float3(k & 1 == 0 ? s.box.min.x : s.box.max.x, k & 2 == 0 ? s.box.min.y : s.box.max.y, k & 4 == 0 ? s.box.min.z : s.box.max.z)
                let w = m.transformPoint(c)
                lo = simd_min(lo, w)
                hi = simd_max(hi, w)
            }
            barrels.append(MapBarrel(prop: i, explosive: p.name == Game.barrelModel, home: AABB(min: lo, max: hi)))
        }
        settlePushables()
        // A bullet's mark on a barrel stays on it: carried as it slides, gone when it goes up.
        effects.removeDecals(onBarrel: nil)
        effects.decalBarrel = barrels.isEmpty ? nil : { [unowned self] p in self.barrelMarked(at: p) }
    }

    /// The barrel a bullet's mark at `p` is on: on its side or top as it stands now, not the ground at its foot.
    private func barrelMarked(at p: float3) -> Int? {
        barrels.indices.first { i in
            let b = barrels[i].box
            return !barrels[i].blown && p.x > b.min.x - 0.03 && p.x < b.max.x + 0.03 && p.y > b.min.y + 0.02 && p.y < b.max.y + 0.03
                && p.z > b.min.z - 0.03 && p.z < b.max.z + 0.03
        }
    }

    /// The barrels that slide take their collision from a thing placed for the match, which moves with them, in place of
    /// the map's own (taken away for good, from what is walked into and what is shot), and are put back where they
    /// stood. Run as each match begins too, in case the map's collision was added after the map was loaded.
    private func settlePushables() {
        let mine = Set(map.movableBarrels.values.map(\.group))
        var gone = Set<Int32>()
        for b in barrels where !b.explosive {
            world.removeProps(inside: b.home, remember: false, except: mine)
            gone.insert(Int32(b.prop))
            let pieces = barrelPieces(MapBarrel(prop: b.prop, explosive: false, home: b.home))
            if let slot = map.movableBarrels[b.prop] {
                world.replaceShotProp(slot.shot, group: slot.group, with: pieces)
            } else if !pieces.isEmpty {
                map.movableBarrels[b.prop] = world.addShotProp(pieces, metal: true)
            }
        }
        let missing = gone.subtracting(world.damage.current.gone)
        if !missing.isEmpty { world.damage.change { $0.gone.formUnion(missing) } }
    }

    /// A new match: every barrel back where it stood, whole.
    func resetBarrels() {
        let props = Set(barrels.filter(\.blown).map { Int32($0.prop) })
        if !props.isEmpty { world.damage.change { $0.gone.subtract(props) } }
        world.restoreProps()
        findBarrels()
    }

    /// The barrel a point is on, if any: a bullet's mark.
    private func barrel(at p: float3) -> Int? {
        barrels.indices.first { i in
            let b = barrels[i].box
            return !barrels[i].blown && p.x > b.min.x - 0.06 && p.x < b.max.x + 0.06 && p.y > b.min.y - 0.06 && p.y < b.max.y + 0.06
                && p.z > b.min.z - 0.06 && p.z < b.max.z + 0.06
        }
    }

    /// On the host: a bullet going `dir` struck the world at `p`. A red barrel there takes a hit, and the third sets it
    /// off; any other is shoved along.
    func shootBarrel(at p: float3, dir: float3, by s: Soldier) {
        guard role != .client, let i = barrel(at: p) else { return }
        if barrels[i].explosive {
            barrels[i].hits += 1
            if barrels[i].hits >= Game.barrelHits { blowBarrel(i, by: s) }
            return
        }
        let flat = float2(dir.x, dir.z)
        shoveBarrel(i, by: length(flat) > 1e-3 ? normalize(flat) * Game.barrelShove : .zero, spin: randf(-2.5, 2.5))
    }

    /// On the host: barrel `i` given a push along the ground and a turn, and everyone told.
    private func shoveBarrel(_ i: Int, by push: float2, spin: Float) {
        var b = barrels[i]
        b.vel += push
        let speed = length(b.vel)
        if speed > Game.barrelTopSpeed { b.vel *= Game.barrelTopSpeed / speed }
        b.spin += spin
        barrels[i] = b
        onNetEvent?(.barrelPushed(prop: UInt16(clamping: b.prop), offset: b.offset, vel: b.vel, turn: b.turn, spin: b.spin))
    }

    /// On a client: a barrel as the host has it, sliding on from there.
    func applyBarrelPush(prop: Int, offset: float3, vel: float2, turn: Float, spin: Float) {
        guard let i = barrels.firstIndex(where: { $0.prop == prop }), !barrels[i].explosive else { return }
        let was = barrelPlacement(barrels[i])
        defer { effects.carryDecals(onBarrel: i, by: barrelPlacement(barrels[i]) * was.inverse) }
        barrels[i].offset = offset
        barrels[i].vel = vel
        barrels[i].turn = turn
        barrels[i].spin = spin
        placeBarrel(i)
    }

    /// On the host: a blast at `p` (a frag, a rocket) sets off any red barrel it comes close to, a moment later, and
    /// throws the others away from it.
    func blastBarrels(at p: float3, by owner: Soldier?) {
        guard role != .client else { return }
        for i in barrels.indices where !barrels[i].blown {
            let b = barrels[i].box
            let gap = length(simd_max(simd_max(b.min - p, p - b.max), .zero))
            if barrels[i].explosive {
                if gap < Game.barrelBlastReach && !pendingBarrelBlasts.contains(where: { $0.barrel == i }) {
                    pendingBarrelBlasts.append(PendingBarrelBlast(barrel: i, t: randf(0.12, 0.3), by: owner?.id ?? -1))
                }
            } else if gap < Game.blastRadius {
                let away = float2(b.center.x - p.x, b.center.z - p.z)
                let dir = length(away) > 0.05 ? normalize(away) : float2(1, 0)
                shoveBarrel(i, by: dir * Game.barrelBlastShove * (1 - gap / Game.blastRadius), spin: randf(-4, 4))
            }
        }
    }

    /// Each step, on every Mac: red barrels set alight a moment ago go up (on the host), and shoved ones slide on.
    func updateBarrels(dt: Float) {
        if role != .client && !pendingBarrelBlasts.isEmpty {
            for i in pendingBarrelBlasts.indices { pendingBarrelBlasts[i].t -= dt }
            let due = pendingBarrelBlasts.filter { $0.t <= 0 }
            pendingBarrelBlasts.removeAll { $0.t <= 0 }
            for b in due { blowBarrel(b.barrel, by: b.by >= 0 ? soldier(b.by) : nil) }
        }
        for i in barrels.indices where barrels[i].moving { slideBarrel(i, dt: dt) }
    }

    /// A shoved barrel one step on: along the ground a direction at a time (what it meets stops it that way, with a
    /// little bounce), down onto whatever is under it, turning, and slowing.
    private func slideBarrel(_ i: Int, dt: Float) {
        guard let slot = map.movableBarrels[barrels[i].prop] else {
            barrels[i].vel = .zero
            barrels[i].spin = 0
            return
        }
        var b = barrels[i]
        let was = barrelPlacement(b)
        defer { effects.carryDecals(onBarrel: i, by: barrelPlacement(barrels[i]) * was.inverse) }
        // Its own collision out of the way while it looks where it can go.
        world.replaceShotProp(slot.shot, group: slot.group, with: barrelPieces(b).map { Prism(points: $0.points, y0: -1e5, y1: -1e5 + 0.01) })
        let step = b.vel * dt
        for axis in 0..<2 where abs(step[axis]) > 1e-6 {
            var o = b.offset
            if axis == 0 { o.x += step.x } else { o.z += step.y }
            var moved = b
            moved.offset = o
            let f = moved.box
            let test = AABB(min: float3(f.min.x + 0.02, f.min.y + 0.12, f.min.z + 0.02), max: float3(f.max.x - 0.02, f.max.y - 0.02, f.max.z - 0.02))
            if world.overlaps(test) {
                if axis == 0 { b.vel.x *= -0.25 } else { b.vel.y *= -0.25 }
            } else {
                b.offset = o
            }
        }
        // Onto what is under it: it drops off a ledge, and never climbs more than a lip.
        let c = b.center
        let floor = world.groundHeight(at: float3(c.x, b.box.min.y + 0.3, c.z), radius: 0.1)
        if floor < b.box.min.y + 0.3 { b.offset.y += floor - b.box.min.y }
        b.turn += b.spin * dt
        let speed = length(b.vel)
        let slower = Swift.max(0, speed - Game.barrelFriction * dt)
        b.vel = speed > 1e-5 ? b.vel * (slower / speed) : .zero
        if slower < 0.05 { b.vel = .zero }
        b.spin *= exp(-3 * dt)
        if abs(b.spin) < 0.02 { b.spin = 0 }
        barrels[i] = b
        placeBarrel(i)
    }

    /// Barrel `i`'s collision and shape for bullets where it is now.
    private func placeBarrel(_ i: Int) {
        guard let slot = map.movableBarrels[barrels[i].prop] else { return }
        world.replaceShotProp(slot.shot, group: slot.group, with: barrelPieces(barrels[i]))
    }

    /// On the host: red barrel `i` goes up. Like a big grenade, from whoever set it off (and with nobody to credit, it
    /// hurts whoever is near); the next one along catches, and the others close by are thrown.
    func blowBarrel(_ i: Int, by owner: Soldier?) {
        guard role != .client, barrels.indices.contains(i), barrels[i].explosive, !barrels[i].blown else { return }
        let c = barrels[i].center
        removeBarrel(prop: barrels[i].prop)
        presentBarrelBlast(at: c)
        onNetEvent?(.barrelBlown(prop: UInt16(clamping: barrels[i].prop), pos: c))
        let at = c + float3(0, 0.1, 0)
        if let owner {
            noiseEvents.append((at, owner.team, 0))
            blastMechs(at: at, by: owner, radius: Game.barrelBlastRadius * 1.2, damage: Mech.fragVsMech * 1.35)
        }
        for v in soldiers where v.alive && v.mechID == nil && !v.kit.aboard && (owner == nil || v === owner || isEnemy(v, owner!)) {
            let exposed = [v.chest, v.headCenter, v.pos + float3(0, 0.3, 0)].filter { world.lineOfSight(at, $0) }
            guard let d = exposed.map({ length($0 - at) }).min(), d < Game.barrelBlastRadius else { continue }
            var damage = Game.barrelBlastDamage * pow(1 - d / Game.barrelBlastRadius, 1.3)
            if mode == .royale && v.kit.downed {
                hurtDowned(v, damage, by: owner, weapon: Game.barrelWeapon, headshot: false, reward: WeaponDef.frag.killReward)
                continue
            }
            if v.armor > 0 && mode != .royale {
                let reduced = damage * Game.blastArmorPen
                v.armor = Swift.max(0, v.armor - (damage - reduced) * 0.5)
                damage = reduced
            }
            var soaked: Float = 0
            if mode == .royale {
                let before = damage
                damage = royaleAbsorb(v, damage)
                soaked = before - damage
            }
            if let o = owner, v !== o, isEnemy(v, o) { o.credit(damage: soaked + Swift.min(damage, Swift.max(v.health, 0))) }
            v.health -= damage
            v.lastHitFrom = at
            v.hurtFlash = 1
            onNetEvent?(.hurt(victim: UInt8(v.id), from: at))
            if let o = owner, v !== o {
                onNetEvent?(.hitConfirm(shooter: UInt8(o.id), headshot: false))
                v.brain?.notifyHit(by: o)
                if o === player {
                    hitMarker = 0.22
                    hitMarkerHead = false
                    onSound?(.hitConfirm(headshot: false))
                }
            }
            if v.health <= 0 { fall(v, by: owner, weapon: Game.barrelWeapon, headshot: false, reward: WeaponDef.frag.killReward) }
        }
        // The next red one along catches, a moment later; the others are thrown.
        for j in barrels.indices where j != i && barrels[j].explosive && !barrels[j].blown && !pendingBarrelBlasts.contains(where: { $0.barrel == j }) {
            if length(barrels[j].center - c) < Game.barrelChainReach {
                pendingBarrelBlasts.append(PendingBarrelBlast(barrel: j, t: randf(0.25, 0.6), by: owner?.id ?? -1))
            }
        }
        blastBarrels(at: c, by: owner)
    }

    /// On every Mac: the red barrel at `prop` is gone, from what is drawn, shot and walked into. Returns whether it was
    /// there.
    @discardableResult
    func removeBarrel(prop: Int) -> Bool {
        guard let i = barrels.firstIndex(where: { $0.prop == prop }), barrels[i].explosive, !barrels[i].blown else { return false }
        barrels[i].blown = true
        pendingBarrelBlasts.removeAll { $0.barrel == i }
        effects.removeDecals(onBarrel: i)
        world.damage.change { $0.gone.insert(Int32(prop)) }
        world.removeProps(inside: barrels[i].home)
        return true
    }

    /// Everything you see and hear of a red barrel going up, on the host and on clients alike: a grenade's blast and more.
    func presentBarrelBlast(at c: float3) {
        onSound?(.explosion(c))
        effects.addExplosion(at: c)
        effects.addFire(at: c - float3(0, 0.3, 0), size: 0.6, life: 9)
        if let g = world.raycast(origin: c + float3(0, 0.3, 0), dir: float3(0, -1, 0), maxT: 2) {
            effects.addScorch(at: g.position, normal: g.normal)
        }
        if let me = player, me.alive { shake = Swift.max(shake, saturate(1 - length(me.pos - c) / 22)) }
    }
}
