import Foundation
import simd

// Barrels on the team maps (Austin's are scenery).
//
// The red ones (`Barrel_01`, the explosive one): three bullets set one off, or a blast close by: a frag, a rocket,
// another barrel going up. It goes off like a big grenade, credited to whoever set it off, and is gone for the rest of
// the match, every round of it: from what is drawn (`GameMap.barrelItems`), what bullets meet (its `ShotMesh`) and what
// is walked into (`World.removeProps`). A new match brings them back.
//
// The others (`barrel_03`, the wine barrels) never go off. A bullet shoves one along the ground the way it was going,
// turning it a little, and a blast close by throws it away from it, until it slides to a stop against the ground or
// whatever it meets. Hit high, it rocks, and hit hard enough (a big round, two quick ones, a blast beside it) it tips
// past its balance and falls on its side, pivoting on the edge of its base; on its side a shot across it rolls it and
// one along it slides it. Its collision is a thing placed for the match that moves with it (`World.addMovingProp`).
//
// Every barrel dents where a bullet strikes it: the surface pushed in round the hole, deeper and wider for a heavier,
// faster round (`WeaponDef.round`). Bullets meet a barrel as it is drawn, dented, tipped and wherever it has got to (a
// `ShotMesh` each, in place of the map's own shape), and a bullet's hole stays on it.
//
// How hard a shot shoves or tips one goes by its round's momentum, against the AK's: the M4's light 5.56 about half
// as hard, the FAL's 7.62 and the Desert Eagle's .50 half as hard again.
//
// The host decides: `NetEvent.barrelBlown`, `.barrelPushed` and `.barrelDented` tell everyone else, who slide, tip and
// dent the barrel the same way.

/// One barrel: its place in the map's props, which kind, where it stood when the match began and how far it has slid,
/// turned and tipped since, how it is moving, its dents, the bullets a red one has taken, and whether it has gone up.
struct MapBarrel {
    let prop: Int
    let explosive: Bool
    let home: AABB
    var offset = float3.zero
    /// Turned about its own length: on its base, about the upright; on its side, as it rolls.
    var turn: Float = 0
    var vel = float2.zero
    var spin: Float = 0
    /// Tipped over this far (0 on its base, pi/2 on its side) toward `tipDir`, and how fast.
    var tilt: Float = 0
    var tiltVel: Float = 0
    var tipDir = float2(0, 1)
    var hits = 0
    var blown = false
    var dents: [BarrelDent] = []
    /// Counts every change to `dents`, for what is drawn to follow.
    var dentSerial = 0
    /// The box round it where it is now.
    var box: AABB

    init(prop: Int, explosive: Bool, home: AABB) {
        self.prop = prop
        self.explosive = explosive
        self.home = home
        box = home
    }

    var center: float3 { box.center }
    var lying: Bool { tilt >= Game.barrelLying - 1e-4 }
    var moving: Bool { length_squared(vel) > 1e-4 || abs(spin) > 1e-3 || abs(tiltVel) > 1e-3 || (tilt > 1e-4 && !lying) }
}

/// A red barrel set alight by a blast beside it, which goes up itself in a moment.
struct PendingBarrelBlast {
    var barrel: Int
    var t: Float
    var by: Int
}

/// A barrel model's shape, read once: its box, its collision standing (prisms), how wide it is at its base and at
/// its widest and how tall, points round it at a few heights (its collision tipped), and its triangles cut fine
/// (what bullets meet, and what dents).
struct BarrelModel {
    let box: AABB
    let prisms: [Prism]
    let baseRadius: Float
    let widest: Float
    let height: Float
    let rings: [float3]
    let fine: [BarrelShape.Tri]
    /// How many pieces its collision always has, standing or tipped (`World.moveProp` keeps the count).
    var pieces: Int { Swift.max(prisms.count, 4) }
}

extension Game {
    static let barrelModel = "Barrel_01"
    /// The barrels that are shoved about and never go off.
    static let pushableBarrels: Set<String> = ["barrel_03", "wine_barrel_01"]
    /// Whether a model is one of the barrels: the red one, or one that is shoved about.
    static func isBarrel(_ name: String) -> Bool { name == barrelModel || pushableBarrels.contains(name) }
    /// Bullets it takes to set a red one off.
    static let barrelHits = 3
    /// A big grenade: half as far again as a frag, and a third harder.
    static let barrelBlastRadius: Float = Game.blastRadius * 1.5
    static let barrelBlastDamage: Float = Game.blastDamage * 1.35
    /// How close a blast must come to a red barrel to set it off, and how close another must stand to catch.
    static let barrelBlastReach: Float = 1.8
    static let barrelChainReach: Float = 3.5
    static let barrelWeapon = "BARREL"
    /// A shot barrel, for an AK round (others by their momentum): the speed a bullet gives it along the ground, the
    /// most it can have, how quickly it slows (m/s each second) on its base or sliding along its length, and rolling
    /// across it; and how far a blast throws one.
    static let barrelShove: Float = 1.6
    static let barrelTopSpeed: Float = 5
    static let barrelFriction: Float = 4.5
    static let barrelRollFriction: Float = 0.9
    static let barrelBlastShove: Float = 4
    /// How fast (radians a second) an AK round at the very top sets one tipping, and a blast at its foot. It falls once
    /// past its balance, about 2.1 for a steel drum: one heavy round high on it (the FAL's, the marksman rifle's, the
    /// Desert Eagle's), two quick AK rounds, or a blast close by.
    static let barrelTipKick: Float = 2
    static let barrelBlastTip: Float = 5
    /// On its side.
    static let barrelLying = Float.pi / 2
    /// A dent from an AK round: how deep (m) and how wide round; heavier rounds by the square root of their energy. The
    /// deepest any one place goes, and how many dents a barrel keeps.
    static let barrelDentDepth: Float = 0.018
    static let barrelDentRadius: Float = 0.05
    static let barrelDentMost: Float = 0.06
    static let barrelMostDents = 40

    /// A barrel model's shape, read once each.
    private static var models: [String: BarrelModel] = [:]
    static func barrelShape(_ name: String) -> BarrelModel? {
        if let s = models[name] { return s }
        let tris = ShapeReader.model(name)
        guard !tris.isEmpty else { return nil }
        var lo = float3(repeating: .greatestFiniteMagnitude), hi = -lo
        for t in tris {
            for p in [t.0, t.1, t.2] {
                lo = simd_min(lo, p)
                hi = simd_max(hi, p)
            }
        }
        let rings = BarrelShape.rings(tris)
        let around = rings.isEmpty ? 1 : rings.count / 6
        let base = rings.prefix(around).map { length(float2($0.x, $0.z)) }.max() ?? (hi.x - lo.x) * 0.5
        let widest = rings.map { length(float2($0.x, $0.z)) }.max() ?? (hi.x - lo.x) * 0.5
        let fine = BarrelShape.refine(tris, position: { $0 }, mid: { ($0 + $1) * 0.5 }, maxEdge: BarrelShape.meshEdge)
        let s = BarrelModel(box: AABB(min: lo, max: hi), prisms: PropCollider.fit(key: name, triangles: tris), baseRadius: base, widest: widest,
                            height: hi.y - lo.y, rings: rings, fine: fine)
        models[name] = s
        return s
    }

    /// Where barrel `b`'s model is in the world now: where it has slid, turned about its length, and tipped over on the
    /// edge of its base toward `tipDir`.
    func barrelPlacement(_ b: MapBarrel) -> float4x4 {
        let p = map.props[b.prop]
        let base = float4x4(translation: p.position + b.offset) * float4x4(rotationY: p.yaw + b.turn) * float4x4(scale: float3(repeating: p.scale))
        guard b.tilt > 1e-5, let s = Game.barrelShape(p.name) else { return base }
        let d = float3(b.tipDir.x, 0, b.tipDir.y)
        let pivot = p.position + b.offset + d * (s.baseRadius * p.scale)
        let axis = normalize(cross(float3(0, 1, 0), d))
        return float4x4(translation: pivot) * float4x4(simd_quatf(angle: b.tilt, axis: axis)) * float4x4(translation: -pivot) * base
    }

    /// The box round it where it is now (round its shape, so turning it on its base doesn't grow it).
    func barrelBox(_ b: MapBarrel) -> AABB {
        guard let s = Game.barrelShape(map.props[b.prop].name), !s.rings.isEmpty else { return AABB(min: b.home.min + b.offset, max: b.home.max + b.offset) }
        let m = barrelPlacement(b)
        var lo = float3(repeating: .greatestFiniteMagnitude), hi = -lo
        for q in s.rings {
            let w = m.transformPoint(q)
            lo = simd_min(lo, w)
            hi = simd_max(hi, w)
        }
        return AABB(min: lo, max: hi)
    }

    /// Its collision where it is now: standing, its own prisms; tipped, slabs of its shape; always the same count.
    private func barrelPieces(_ b: MapBarrel) -> [Prism] {
        guard let s = Game.barrelShape(map.props[b.prop].name) else { return [] }
        let m = barrelPlacement(b)
        var out: [Prism]
        if b.tilt < 1e-4 {
            out = s.prisms.map { pr in
                Prism(points: pr.points.map { let w = m.transformPoint(float3($0.x, 0, $0.y)); return float2(w.x, w.z) },
                      y0: m.transformPoint(float3(0, pr.y0, 0)).y, y1: m.transformPoint(float3(0, pr.y1, 0)).y)
            }
        } else {
            out = BarrelShape.slabs(s.rings.map { m.transformPoint($0) }, count: 4)
        }
        let c = m.transformPoint(.zero)
        while out.count < s.pieces { out.append(Game.buried(Prism(points: [float2(c.x, c.z), float2(c.x + 0.01, c.z), float2(c.x, c.z + 0.01)], y0: 0, y1: 0.01))) }
        return Array(out.prefix(s.pieces))
    }

    /// A piece far under the map, where nothing meets it.
    private static func buried(_ p: Prism) -> Prism { Prism(points: p.points, y0: -1e5, y1: -1e5 + 0.01) }

    /// The map's barrels, all where they stood and whole. On every Mac, as the map is loaded. On a city map too, where
    /// they were kept out of the city's own props as it was built (`CityBuilder.prop`), for every mode.
    func findBarrels() {
        barrels.removeAll()
        pendingBarrelBlasts.removeAll()
        for (i, p) in map.props.enumerated() where p.walk == nil && Game.isBarrel(p.name) {
            guard let s = Game.barrelShape(p.name) else { continue }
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
        settleBarrels()
        // A bullet's mark on a barrel stays on it: carried as it slides, gone when it goes up.
        effects.removeDecals(onBarrel: nil)
        effects.decalBarrel = barrels.isEmpty ? nil : { [unowned self] p in self.barrelMarked(at: p) }
        findSurfaces()
    }

    /// The barrel a bullet's mark at `p` is on: on its side or top as it stands now, not the ground at its foot.
    private func barrelMarked(at p: float3) -> Int? {
        barrels.indices.first { i in
            let b = barrels[i].box
            let foot = barrels[i].lying ? b.min.y - 0.03 : b.min.y + 0.02
            return !barrels[i].blown && p.x > b.min.x - 0.03 && p.x < b.max.x + 0.03 && p.y > foot && p.y < b.max.y + 0.03
                && p.z > b.min.z - 0.03 && p.z < b.max.z + 0.03
        }
    }

    /// Every barrel's shape for bullets is its own (`ShotMesh`), in place of the map's (taken out of what is shot for
    /// good); the ones that are knocked about take their collision from a thing placed for the match, which moves with
    /// them, in place of the map's own; all of them whole and where they stood. Run as each match begins too, in case
    /// the map's collision was added after the map was loaded.
    private func settleBarrels() {
        let mine = Set(map.movableBarrels.values.map(\.group))
        var gone = Set<Int32>()
        for i in barrels.indices {
            let b = barrels[i]
            gone.insert(Int32(b.prop))
            barrels[i].box = barrelBox(b)
            if let s = Game.barrelShape(map.props[b.prop].name) {
                let m = barrelPlacement(b)
                if let k = map.barrelShotMeshes[b.prop] {
                    world.updateShotMesh(k) {
                        if $0.tris.count != s.fine.count || !b.dents.isEmpty { $0.set(s.fine) }
                        $0.place(m)
                        $0.on = true
                    }
                } else {
                    map.barrelShotMeshes[b.prop] = world.addShotMesh(ShotMesh(s.fine, at: m))
                }
            }
            // A red one on a team map collides as the map's other props do, until it goes up; on a city map, where it
            // is no prop of the city's, it has collision of its own like any other barrel (it never moves).
            guard !b.explosive || map.city != nil else { continue }
            world.removeProps(inside: b.home, remember: false, except: mine)
            let pieces = barrelPieces(b)
            if let slot = map.movableBarrels[b.prop] {
                world.moveProp(slot.group, to: pieces)
            } else if !pieces.isEmpty {
                map.movableBarrels[b.prop] = (world.addMovingProp(pieces, metal: true), -1)
            }
        }
        // (A city's shot scene has its own props, numbered apart, and its barrels were never among them.)
        let missing = gone.subtracting(world.damage.current.gone)
        if map.city == nil && !missing.isEmpty { world.damage.change { $0.gone.formUnion(missing) } }
    }

    /// A new match: every barrel back where it stood, whole.
    func resetBarrels() {
        // (The dents go with the old state: the meshes are set back whole as they are settled.)
        for i in barrels.indices where !barrels[i].dents.isEmpty {
            if let k = map.barrelShotMeshes[barrels[i].prop], let s = Game.barrelShape(map.props[barrels[i].prop].name) {
                world.updateShotMesh(k) { $0.set(s.fine) }
            }
        }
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

    /// On the host: a bullet from `weapon` going `dir` at `speed` struck the world at `p`, on a face turned to
    /// `normal`. A barrel there is dented; a red one takes a hit, and the third sets it off; any other is shoved
    /// along, and hit high, rocked or tipped over, by how heavy and fast the round is.
    func shootBarrel(at p: float3, dir: float3, normal: float3? = nil, weapon: WeaponKind = .rifle, speed: Float? = nil, by s: Soldier) {
        guard role != .client, let i = barrel(at: p) else { return }
        let w = WeaponDef.def(weapon)
        let v = speed ?? w.muzzleVelocity
        dentBarrel(i, at: p, dir: dir, normal: normal, energy: w.roundEnergy(at: v))
        if barrels[i].explosive {
            barrels[i].hits += 1
            if barrels[i].hits >= Game.barrelHits { blowBarrel(i, by: s) }
            return
        }
        let push = w.roundPush(at: v)
        let flat = float2(dir.x, dir.z)
        let along = length(flat) > 1e-3 ? normalize(flat) : float2.zero
        let b = barrels[i]
        if b.lying {
            shoveBarrel(i, by: along * Game.barrelShove * push, spin: 0, tip: 0, toward: along)
        } else {
            // High on it, it rocks more and slides less.
            let lever = saturate(((p.y - b.box.min.y) / Swift.max(b.box.max.y - b.box.min.y, 0.1) - 0.3) / 0.7)
            shoveBarrel(i, by: along * Game.barrelShove * push * (1 - 0.5 * lever), spin: randf(-2.5, 2.5) * push,
                        tip: Game.barrelTipKick * push * lever, toward: along)
        }
    }

    /// On the host: barrel `i` dented where a bullet struck it at `p`, and everyone told.
    private func dentBarrel(_ i: Int, at p: float3, dir: float3, normal: float3?, energy: Float) {
        let b = barrels[i]
        let m = barrelPlacement(b), inv = m.inverse
        let scale = map.props[b.prop].scale
        // Into the barrel, leaning the way the bullet went.
        var push = dir
        if let n = normal, length_squared(n) > 0.25 { push = normalize(-normalize(n) * 0.7 + dir * 0.3) }
        let k = sqrt(Swift.max(energy, 0.05))
        let dent = BarrelDent(at: inv.transformPoint(p), dir: normalize(inv.transformDir(push)),
                              radius: (Game.barrelDentRadius + 0.02 * k) / scale, depth: Game.barrelDentDepth * k / scale)
        addDent(i, dent)
        onNetEvent?(.barrelDented(prop: UInt16(clamping: b.prop), at: dent.at, dir: dent.dir, radius: dent.radius, depth: dent.depth))
    }

    /// On every Mac: a dent in barrel `i`, in its own space. One where it has been dented already deepens that one. The
    /// holes in it go in with the surface, and bullets meet it dented.
    func addDent(_ i: Int, _ d: BarrelDent) {
        var b = barrels[i]
        let scale = map.props[b.prop].scale
        var applied = d
        if let k = b.dents.firstIndex(where: { length($0.at - d.at) < $0.radius * 0.45 }) {
            let deeper = Swift.min(b.dents[k].depth + d.depth * 0.6, Game.barrelDentMost / scale)
            applied = BarrelDent(at: b.dents[k].at, dir: b.dents[k].dir, radius: b.dents[k].radius, depth: deeper - b.dents[k].depth)
            b.dents[k].depth = deeper
        } else if b.dents.count < Game.barrelMostDents {
            b.dents.append(d)
        } else {
            return
        }
        b.dentSerial += 1
        barrels[i] = b
        let m = barrelPlacement(b), inv = m.inverse
        effects.moveDecals(onBarrel: i) { m.transformPoint(BarrelShape.dented(inv.transformPoint($0), [applied])) }
        if let k = map.barrelShotMeshes[b.prop], let s = Game.barrelShape(map.props[b.prop].name) {
            let dents = b.dents
            world.updateShotMesh(k) { $0.set(s.fine.map { (BarrelShape.dented($0.0, dents), BarrelShape.dented($0.1, dents), BarrelShape.dented($0.2, dents)) }) }
        }
    }

    /// On a client: the host's dent.
    func applyBarrelDent(prop: Int, _ d: BarrelDent) {
        guard let i = barrels.firstIndex(where: { $0.prop == prop }), !barrels[i].blown else { return }
        addDent(i, d)
    }

    /// On the host: barrel `i` given a push along the ground, a turn, and (on its base) a push over toward `toward`,
    /// and everyone told.
    private func shoveBarrel(_ i: Int, by push: float2, spin: Float, tip: Float, toward: float2) {
        var b = barrels[i]
        b.vel += push
        let speed = length(b.vel)
        if speed > Game.barrelTopSpeed { b.vel *= Game.barrelTopSpeed / speed }
        b.spin += b.lying ? 0 : spin
        if tip > 0, !b.lying, length(toward) > 0.5 {
            // Standing still, it goes over the way it was pushed; rocking already, a push its way or against it.
            if b.tilt < 1e-4 && abs(b.tiltVel) < 1e-4 { b.tipDir = toward }
            b.tiltVel += tip * simd_clamp(dot(toward, b.tipDir), -1, 1)
        }
        barrels[i] = b
        onNetEvent?(.barrelPushed(prop: UInt16(clamping: b.prop), offset: b.offset, vel: b.vel, turn: b.turn, spin: b.spin,
                                  tilt: b.tilt, tiltVel: b.tiltVel, tipDir: b.tipDir))
    }

    /// On a client: a barrel as the host has it, moving on from there.
    func applyBarrelPush(prop: Int, offset: float3, vel: float2, turn: Float, spin: Float, tilt: Float = 0, tiltVel: Float = 0, tipDir: float2 = float2(0, 1)) {
        guard let i = barrels.firstIndex(where: { $0.prop == prop }), !barrels[i].explosive else { return }
        let was = barrelPlacement(barrels[i])
        defer { effects.carryDecals(onBarrel: i, by: barrelPlacement(barrels[i]) * was.inverse) }
        barrels[i].offset = offset
        barrels[i].vel = vel
        barrels[i].turn = turn
        barrels[i].spin = spin
        barrels[i].tilt = tilt
        barrels[i].tiltVel = tiltVel
        barrels[i].tipDir = length(tipDir) > 0.5 ? normalize(tipDir) : float2(0, 1)
        barrels[i].box = barrelBox(barrels[i])
        placeBarrel(i)
    }

    /// On the host: a blast at `p` (a frag, a rocket) sets off any red barrel it comes close to, a moment later, and
    /// throws the others away from it, over if they stand.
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
                let k = 1 - gap / Game.blastRadius
                shoveBarrel(i, by: dir * Game.barrelBlastShove * k, spin: randf(-4, 4), tip: Game.barrelBlastTip * k, toward: dir)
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

    /// A shoved barrel one step on. Tipping: gravity rocks it back onto its base short of its balance and pulls it
    /// over past it, onto its side, unless something is in the way. Then along the ground a direction at a time (what
    /// it meets stops it that way, with a little bounce), down onto whatever is under it, and slowing: on its base
    /// turning as it slides, on its side rolling across and sliding along its length.
    private func slideBarrel(_ i: Int, dt: Float) {
        guard let slot = map.movableBarrels[barrels[i].prop], let s = Game.barrelShape(map.props[barrels[i].prop].name) else {
            barrels[i].vel = .zero
            barrels[i].spin = 0
            barrels[i].tiltVel = 0
            return
        }
        var b = barrels[i]
        let was = barrelPlacement(b)
        defer { effects.carryDecals(onBarrel: i, by: barrelPlacement(barrels[i]) * was.inverse) }
        // Its own collision out of the way while it looks where it can go.
        world.moveProp(slot.group, to: barrelPieces(b).map(Game.buried))
        func blocked(_ f: AABB) -> Bool {
            world.overlaps(AABB(min: float3(f.min.x + 0.02, f.min.y + 0.12, f.min.z + 0.02), max: float3(f.max.x - 0.02, f.max.y - 0.02, f.max.z - 0.02)))
        }
        let scale = map.props[b.prop].scale

        if !b.lying && (b.tilt > 1e-4 || abs(b.tiltVel) > 1e-4) {
            // Over the edge of its base: a body on a pivot, its middle `reach` from it, balanced at `critical`.
            let r = s.baseRadius * scale, half = s.height * scale * 0.5
            let critical = atan2(r, half), reach = sqrt(r * r + half * half)
            var v = b.tiltVel + 3 * 9.81 / (4 * reach) * sin(b.tilt - critical) * dt
            // (Rocking back onto its base, it loses some each time.)
            if b.tilt < critical && v < 0 { v *= exp(-1.5 * dt) }
            var t = b.tilt + v * dt
            var landed = false
            if t <= 0 {
                t = 0
                v = v < -0.4 ? -v * 0.25 : 0
            }
            if t >= Game.barrelLying {
                t = Game.barrelLying
                v = 0
                landed = true
            }
            var trial = b
            trial.tilt = t
            let box = barrelBox(trial)
            if t > b.tilt && blocked(box) {
                // Against something: it leans on it.
                v = 0
                landed = false
            } else {
                b.tilt = t
                b.box = box
            }
            b.tiltVel = v
            if landed {
                b.spin = 0
                onSound?(.impact(b.center, metal: true))
            }
        }

        let step = b.vel * dt
        for axis in 0..<2 where abs(step[axis]) > 1e-6 {
            var o = b.offset
            if axis == 0 { o.x += step.x } else { o.z += step.y }
            let d = o - b.offset
            let f = AABB(min: b.box.min + d, max: b.box.max + d)
            if blocked(f) {
                if axis == 0 { b.vel.x *= -0.25 } else { b.vel.y *= -0.25 }
            } else {
                b.offset = o
                b.box = f
            }
        }
        // Onto what is under it: it drops off a ledge, and never climbs more than a lip.
        let c = b.center
        let floor = world.groundHeight(at: float3(c.x, b.box.min.y + 0.3, c.z), radius: 0.1)
        if floor < b.box.min.y + 0.3 {
            let dy = floor - b.box.min.y
            b.offset.y += dy
            b.box = AABB(min: b.box.min + float3(0, dy, 0), max: b.box.max + float3(0, dy, 0))
        }
        func slow(_ v: float2, by friction: Float) -> float2 {
            let speed = length(v)
            let slower = Swift.max(0, speed - friction * dt)
            return speed > 1e-5 ? v * (slower / speed) : .zero
        }
        if b.lying {
            // Across its length it rolls, turning about it as far as it goes over its radius; along it, it slides.
            let axis = b.tipDir
            let along = dot(b.vel, axis)
            let across = b.vel - axis * along
            let roll = float3(across.x, 0, across.y)
            b.turn += dot(cross(float3(0, 1, 0), roll), float3(axis.x, 0, axis.y)) / Swift.max(s.widest * scale, 0.05) * dt
            b.vel = slow(axis * along, by: Game.barrelFriction) + slow(across, by: Game.barrelRollFriction)
            b.spin = 0
        } else {
            b.turn += b.spin * dt
            b.vel = slow(b.vel, by: Game.barrelFriction)
            b.spin *= exp(-3 * dt)
            if abs(b.spin) < 0.02 { b.spin = 0 }
        }
        if length(b.vel) < 0.05 { b.vel = .zero }
        barrels[i] = b
        placeBarrel(i)
    }

    /// Barrel `i`'s collision and shape for bullets where it is now.
    private func placeBarrel(_ i: Int) {
        let b = barrels[i]
        if let slot = map.movableBarrels[b.prop] { world.moveProp(slot.group, to: barrelPieces(b)) }
        if let k = map.barrelShotMeshes[b.prop] {
            let m = barrelPlacement(b)
            world.updateShotMesh(k) { $0.place(m) }
        }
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
            var damage = bubbleTakes(Game.barrelBlastDamage * pow(1 - d / Game.barrelBlastRadius, 1.3), squad: v.squad, at: v.chest, from: owner, or: at)
            if damage <= 0 { continue }
            if mode == .royale && v.kit.downed {
                hurtDowned(v, damage, by: owner, weapon: Game.barrelWeapon, headshot: false, reward: WeaponDef.frag.killReward)
                continue
            }
            if v.armor > 0 && mode != .royale {
                let reduced = damage * Game.blastArmorPen
                v.armor = Swift.max(0, v.armor - (damage - reduced) * 0.5)
                damage = reduced
            }
            // The suit's armour, or out of it a royale's plate (`shieldAbsorb`).
            let unshielded = damage
            damage = shieldAbsorb(v, damage)
            let soaked = unshielded - damage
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
        if let k = map.barrelShotMeshes[prop] { world.updateShotMesh(k) { $0.on = false } }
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
