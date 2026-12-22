import Foundation
import simd

// Buildings coming down (`Structure.swift` says what holds up each part of one; `CollapseHeap.swift` makes the rubble).
//
// The host decides. Rockets, grenades, the ANVIL's plasma, a car going up beside a wall, a mech's punch or sword, and
// SYLVARA's shot burning through all hurt the parts of buildings they reach (`hurtStructure`), and .50 rounds wear
// them down. A part that has taken more than it can stand breaks and comes down at once. Whatever it held up, with
// nothing else left holding it, groans for a moment (grit and dust sifting from it, a crack and a creak) and then
// follows. A floor coming down lands on the one under it, which gives way too a moment later if the weight and the
// drop are too much for it, and carries it all on down. Whoever is under what comes down is crushed, and whoever
// stood on it rides it down.
//
// Each stage goes to the others as which parts of the building are down and which are about to go
// (`NetEvent.buildingDown`), and someone joining later is sent what is down (`LootSyncPacket`). Every Mac makes the
// same change from that: the parts gone from the collision, from what bullets meet and from what is drawn, and the same
// heap of rubble where they fell. What is only seen and heard (pieces falling, dust, the crash) is each Mac's own.

/// A stage of a building coming down, as the host has it lined up: parts that groan and then come down, or floors
/// crushed by what fell on them, a moment later.
struct CollapseStage {
    var building: Int32
    var parts: [UInt32]
    var t: Float
    /// Who brought it down (a soldier's id), or -1.
    var by: Int
    /// The weight each part carries down with it (what fell on a floor), cubic metres of what it was made of.
    var carried: [UInt32: Float] = [:]
    /// Groaning first because nothing holds it up any more; otherwise crushed.
    var groan: Bool
}

/// Parts about to go, as seen and heard on every Mac: grit and dust sifting from them. Bots get out from under.
struct CollapseGroan {
    var building: Int32
    var parts: [UInt32]
    /// Round them, and what they would come down on.
    var zone: AABB
    var t: Float
    var emit: Float = 0
    var seed: UInt64
}

/// A piece of a part that came down, falling till it lands: only seen (what it leaves is the heap).
struct DebrisChunk {
    var pos: float3
    var half: float3
    var vel: float3
    var rot: simd_quatf
    var spin: float3
    /// Where its middle was as built: what its faces' texture follows.
    var origin: float3
    /// Its material on the faces that were the part's own (`outer`, a bit each for -x, +x, -y, +y, -z, +z), and what
    /// shows where it broke.
    var info: UInt32
    var core: UInt32
    var outer: UInt8
    /// The ground under it, and where that was looked for.
    var floor: Float
    var sampledAt: float2
    var age: Float = 0
    var rest: Float = 0
    var scale: Float = 1
    /// The middle of the building it came from, across: what it is thrown out from where it lands.
    var hub = float2.zero
    /// Whether it has landed hard and broken up already (it does once).
    var broke = false
    /// How long it lies once it has landed before it fades: a building's a moment (its heap is what stays), a piece's
    /// out in the open longer (it leaves none, `GamePieces.swift`).
    var linger: Float = 2.6
    /// A slab of a pitched roof (`roofSlabs`): thin (its own y), and big. Where it comes down on something it doesn't
    /// tumble or fly apart: it tips over flat onto it, pivoting on its low edge, cracks in two if it lands hard, and
    /// sinks into the heap at the end rather than shrinking.
    var slab = false
    /// How fast a slab is tipping over flat, once it lies on something; and how far over what is under it it lies (one
    /// side of a roof comes down on the other).
    var tip: Float = 0
    var lift: Float = 0
    /// What it turns about as it falls, from its middle in its own frame (zero: its middle). A slab of roof turns about
    /// its eaves' edge, its ridge edge going down, as a roof does when its walls go from under it.
    var pivot = float3.zero
    /// What shape it is (`BrokenShapes.swift`): the box it was cut from until it breaks, then one of the broken ones.
    var shape = BrokenShape.Kind.box
    var variant: UInt8 = 0
    /// Crumbs: not drawn at the lower graphics steps.
    var fine = false
    /// How the ground slopes under it, rising along x and z.
    var slope = float2.zero
    /// A piece of a prop's own model (`PropFracture`): which prop, which part of how many, the part's middle in the model
    /// and the model's stretch.
    var prop: Int32 = -1
    var part: UInt8 = 0
    var parts: UInt8 = 1
    var propMid = float3.zero
    var propScale = float3(1, 1, 1)

    /// From its prop's model's frame into the world.
    var propMatrix: float4x4 {
        float4x4(translation: pos) * float4x4(rot) * float4x4(scale: propScale * scale) * float4x4(translation: -propMid)
    }

    /// How far its lowest point is over the ground under it (less than nothing: in it), as it is turned now.
    func clearance() -> Float {
        let h = half * scale
        let ax = rot.act(float3(h.x, 0, 0)), ay = rot.act(float3(0, h.y, 0)), az = rot.act(float3(0, 0, h.z))
        let over = pos.y - floor - slope.x * (pos.x - sampledAt.x) - slope.y * (pos.z - sampledAt.y)
        // (Its box first: well clear of the ground, that is all there is to ask.)
        let rx = ax.y - slope.x * ax.x - slope.y * ax.z, ry = ay.y - slope.x * ay.x - slope.y * ay.z, rz = az.y - slope.x * az.x - slope.y * az.z
        let least = over - abs(rx) - abs(ry) - abs(rz)
        if least > 0 || shape == .box || shape == .prop { return least }
        var low = Float.greatestFiniteMagnitude
        for p in BrokenShape.shape(shape, variant).points { low = Swift.min(low, p.x * rx + p.y * ry + p.z * rz) }
        return over + low
    }

    /// How low a slab's lowest corner comes: while it is still steep, a little into what it lands on (its eaves into the
    /// top of the wall, so it doesn't jump up as it starts to fall), and flat on it, or on the other side's, once over.
    var slabRest: Float {
        var n = rot.act(float3(0, 1, 0))
        if n.y < 0 { n = -n }
        let lean = acos(Swift.min(1, n.y))
        return floor + lift * simd_clamp(1 - lean / 0.4, 0, 1) - 0.22 * simd_clamp(lean / 0.35, 0, 1)
    }
}

/// What the game keeps of buildings coming down (`Game.collapse`).
struct CollapseState {
    /// How much each part has taken (host), by id.
    var hurt: [UInt32: Float] = [:]
    /// What is lined up to come down (host), and every part in it.
    var stages: [CollapseStage] = []
    var doomed = PartBits()
    /// What is groaning now (every Mac), and every part that has.
    var groans: [CollapseGroan] = []
    var groaned = PartBits()
    /// Buildings whose rubble lands in a moment, once the pieces falling have.
    var pendingHeaps: [Int32: Float] = [:]
    /// The world's solids each building's heap is.
    var heapSolids: [Int32: [Int]] = [:]
    /// Who last brought down part of each building (host): the rubble burying anyone is theirs.
    var breakers: [Int32: Int] = [:]
    var debris: [DebrisChunk] = []
    /// Pieces of it lying about that a SEEKER can pick up (`MechSeeker.swift`).
    var lumps: [SeekerLump] = []
    /// The landmarks' shapes taken away with the part they were up on (`CityStructure.riderShapes`), as they were.
    var shapesGone: [(group: Int, prisms: [Prism])] = []
    /// Goes up with each stage: each its own look.
    var count: UInt64 = 0
}

/// A stage of a building coming down, as the host sends it (`NetEvent.buildingDown`, tag 42): every part of it that
/// is down so far and every one about to go, a bit each by its place in the building (`CityStructure.local`). The
/// whole of it each time, so one lost or late changes nothing.
struct BuildingDown: Equatable {
    var building: UInt16
    var down: [UInt8]
    var doomed: [UInt8]

    /// Room for 4096 parts: far more than any building has.
    static let maxBytes = 512

    init(building: UInt16, down: [UInt8], doomed: [UInt8]) {
        self.building = building
        self.down = down
        self.doomed = doomed
    }

    static func bits(_ locals: [UInt16]) -> [UInt8] {
        guard let top = locals.max() else { return [] }
        var out = [UInt8](repeating: 0, count: Int(top) / 8 + 1)
        for l in locals { out[Int(l) / 8] |= UInt8(1) << UInt8(l % 8) }
        return out.count <= maxBytes ? out : Array(out.prefix(maxBytes))
    }

    static func locals(_ bits: [UInt8]) -> [UInt16] {
        var out: [UInt16] = []
        for (i, b) in bits.enumerated() where b != 0 {
            for k in 0..<8 where b & (UInt8(1) << UInt8(k)) != 0 { out.append(UInt16(i * 8 + k)) }
        }
        return out
    }

    func encode(_ w: inout ByteWriter) {
        w.u16(building)
        w.u16(UInt16(down.count))
        for b in down { w.u8(b) }
        w.u16(UInt16(doomed.count))
        for b in doomed { w.u8(b) }
    }

    init(_ r: inout ByteReader) {
        building = r.u16()
        let n = Int(r.u16())
        down = (0..<n).map { _ in r.u8() }
        let m = Int(r.u16())
        doomed = (0..<m).map { _ in r.u8() }
        if down.count > BuildingDown.maxBytes { down = Array(down.prefix(BuildingDown.maxBytes)) }
        if doomed.count > BuildingDown.maxBytes { doomed = Array(doomed.prefix(BuildingDown.maxBytes)) }
    }
}

extension Game {
    // MARK: what it takes

    /// What a part can take before it breaks, by what it is, times how strong what it is made of is (`strength`).
    static func partHealth(_ k: PartKind) -> Float {
        switch k {
        case .foundation: return .infinity
        case .pier: return 300
        case .spandrel: return 220
        case .slab: return 420
        case .stair: return 260
        case .divider: return 140
        case .roof: return 260
        case .roofUnit: return 120
        case .block: return 640
        // An overpass is built to carry a highway: a column takes ten rockets or so, a span of its deck twenty-five.
        case .column: return 2400
        case .deck: return 5200
        // (Out in the open: by how much of it there is, `pieceHealth`.)
        case .piece: return 200
        }
    }

    /// What a part can take: its kind's (`partHealth`) times its material's strength. A tower's sections are framed in
    /// steel and concrete whatever their skin: no weaker than brick.
    static func partHealth(_ k: PartKind, _ m: CityMat) -> Float {
        partHealth(k) * (k == .block ? Swift.max(1, strength(m)) : strength(m))
    }

    /// How strong a material is, against brick's 1: timber and render give way soonest, stone and poured concrete last.
    static func strength(_ m: CityMat) -> Float {
        switch m {
        case .wood, .linen, .white, .roof: return 0.55
        case .plaster, .limewash: return 0.75
        case .brick, .sootbrick, .cinder: return 1.0
        case .concrete, .floor, .pavers, .sidewalk: return 1.25
        case .ashlar, .dressed, .sandstone, .flagstone, .rock: return 1.35
        case .steel, .metal, .iron, .wagon: return 1.1
        default: return 1.0
        }
    }

    /// What a blast does to the buildings it reaches, by what made it (`Projectile.Kind`, `WallHole.frag` or
    /// `.laser`): most at its middle, a third of that at `reach`. Two of the launcher's rockets bring down a stretch of
    /// brick wall; a frag only scars it.
    static func structureBlast(_ kind: UInt8) -> (damage: Float, reach: Float)? {
        switch kind & 0x7F {
        case Projectile.Kind.mechRocket.rawValue: return (320, 3.6)
        case Projectile.Kind.rocket.rawValue, Projectile.Kind.localRocket.rawValue: return (260, 3.0)
        case Projectile.Kind.grenade.rawValue: return (150, 2.4)
        case Projectile.Kind.plasma.rawValue: return (200, 2.0)
        case WallHole.frag: return (90, 2.2)
        case WallHole.laser: return (110, 0.9)
        case WallHole.spear: return (240, 1.8)
        case Projectile.Kind.boulder.rawValue, Projectile.Kind.boulderBrick.rawValue: return Mech.rockVsStructure
        default: return nil
        }
    }

    /// A car going up beside a building, a mech's punch and its sword, and each round of a .50 (they wear a wall down).
    static let carVsStructure: (damage: Float, reach: Float) = (160, 5)
    static let punchVsStructure: (damage: Float, reach: Float) = (180, 1.8)
    static let swordVsStructure: (damage: Float, reach: Float) = (140, 1.6)
    static let fiftyVsStructure: Float = 14
    /// How long a part with nothing holding it up groans before it goes, and how long after a floor is landed on
    /// before it gives way under the weight.
    static let groanTime: Float = 0.7
    static let crushDelay: ClosedRange<Float> = 0.35...0.45
    /// A building coming down on someone, or on a mech (under it, in the way of a wall going over, buried where its
    /// rubble lands): this much damage (a soldier's shield takes it first); and then none again for `collapseGrace` s.
    static let collapseHit: Float = 80
    static let collapseGrace: Float = 5
    /// Riding a floor down: this much for each storey it falls, up to `collapseHit`.
    static let rideDamage: Float = 20
    /// The most pieces falling at once, everywhere.
    static let maxDebris = 1500

    // MARK: blows (host)

    /// On the host: a blast of `kind` going off at `p` hurts the buildings it reaches (`structureBlast`).
    func blastStructure(at p: float3, kind: UInt8, by owner: Soldier?) {
        guard let (damage, reach) = Game.structureBlast(kind) else { return }
        hurtStructure(at: p, damage: damage, reach: reach, by: owner)
    }

    /// On the host: a blow at `p` hurts every part of a building within `reach` of it, most the nearest, and brings
    /// down what it breaks.
    func hurtStructure(at p: float3, damage: Float, reach: Float, by owner: Soldier?) {
        blastDoors(at: p, damage: damage, reach: reach)
        if damage > 0 { blastGlass(at: p, reach: reach) }
        guard role != .client, !buildingsStand, damage > 0, reach > 0, let s = map.city?.structure else { return }
        let state = world.damage.current
        for b in s.buildings(near: AABB(min: p - reach, max: p + reach)) {
            let bd = s.buildings[Int(b)]
            var hits: [(UInt32, Float)] = []
            for id in bd.parts where id != bd.foundation && !state.down.contains(id) && !collapse.doomed.contains(id) {
                let r = s.bounds(id)
                guard r.min.x <= r.max.x else { continue }
                let d = length(simd_clamp(p, r.min, r.max) - p)
                guard d <= reach else { continue }
                hits.append((id, damage * (1 - 0.65 * d / reach)))
            }
            if !hits.isEmpty { hurtParts(s, b, hits, by: owner) }
        }
    }

    /// The first point along a blow from `a` to `b` that comes within `within` of a part of a building still standing
    /// (not its foundation): where a blade meets a wall, a window between its piers or not.
    func structureAlong(_ a: float3, _ b: float3, within: Float) -> float3? {
        guard let s = map.city?.structure else { return nil }
        let d = b - a, l = simd_length(d)
        guard l > 0.01 else { return nil }
        let near = s.buildings(near: AABB(min: simd_min(a, b) - within, max: simd_max(a, b) + within))
        guard !near.isEmpty else { return nil }
        let down = world.damage.current.down
        let n = Swift.max(1, Int((l / 0.4).rounded(.up)))
        for k in 0...n {
            let p = a + d * (Float(k) / Float(n))
            for bi in near {
                let bd = s.buildings[Int(bi)]
                guard Game.near(bd.bounds, p, within) else { continue }
                for id in bd.parts where id != bd.foundation && !down.contains(id) {
                    let r = s.bounds(id)
                    if r.min.x <= r.max.x && Game.near(r, p, within) { return p }
                }
            }
        }
        return nil
    }

    /// On the host: one round's worth at `p`, to the part it struck.
    func strikeStructure(at p: float3, damage: Float, by owner: Soldier?) {
        hurtStructure(at: p, damage: damage, reach: 0.3, by: owner)
    }

    private func hurtParts(_ s: CityStructure, _ b: Int32, _ hits: [(UInt32, Float)], by owner: Soldier?) {
        var broken: [UInt32] = []
        for (id, d) in hits {
            let total = (collapse.hurt[id] ?? 0) + d
            collapse.hurt[id] = total
            if total >= Game.health(of: id, in: s) { broken.append(id) }
        }
        guard !broken.isEmpty else { return }
        bringDown(b, broken, by: owner?.id ?? -1, carried: [:])
    }

    // MARK: coming down (host)

    /// On the host, each step of a live match: what was lined up to come down comes down when its time comes.
    func updateCollapse(dt: Float) {
        guard role != .client, !collapse.stages.isEmpty else { return }
        for i in collapse.stages.indices { collapse.stages[i].t -= dt }
        let due = collapse.stages.filter { $0.t <= 0 }
        guard !due.isEmpty else { return }
        collapse.stages.removeAll { $0.t <= 0 }
        for st in due { bringDown(st.building, st.parts, by: st.by, carried: st.carried) }
    }

    /// On the host: parts `ids` of building `b` come down now. Whoever is under them or on them is caught; the floor
    /// they land on may give way a moment later; whatever they held up groans, and follows. The others are told.
    /// (`--collapse-test` breaks parts with it directly.)
    func bringDown(_ b: Int32, _ ids: [UInt32], by: Int, carried: [UInt32: Float] = [:]) {
        guard let s = map.city?.structure else { return }
        let before = world.damage.current.down
        let fresh = ids.filter { !before.contains($0) }
        guard !fresh.isEmpty else { return }
        if by >= 0 { collapse.breakers[b] = by }
        // (Something out in the open breaking hurts nobody: whoever is on it drops.)
        if !s.buildings[Int(b)].piece { crush(s, b, fresh, by: by) }
        let landed = applyBuildingDown(b, parts: fresh, animate: true)
        for id in fresh { collapse.doomed.remove(id) }
        guard !landed.isEmpty else { return }
        // (What came down is what lies there: its pieces and its heap, which a SEEKER digs what it throws out of,
        // `rubbleInReach`. Boulders used to be left here too, big as cars, of brick or concrete by where they stood:
        // a bench or a bin that a mech walked over turned into one.)
        let down = world.damage.current.down
        collapse.count &+= 1
        var rng = SplitMix(UInt64(UInt32(bitPattern: b)) &* 0x9E37_79B9_7F4A_7C15 &+ collapse.count)
        // What they land on.
        let crushed = pancake(s, b, landed, carried: carried, down: down)
        if !crushed.isEmpty {
            let parts = crushed.keys.sorted()
            for id in parts { collapse.doomed.insert(id) }
            collapse.stages.append(CollapseStage(building: b, parts: parts, t: rng.range(Game.crushDelay.lowerBound, Game.crushDelay.upperBound),
                                                 by: by, carried: crushed, groan: false))
            presentGroan(b, parts)
        }
        // What nothing holds up now.
        let loose = s.graph(b).unsupported(down: { down.contains($0) }).filter { !collapse.doomed.contains($0) }
        if !loose.isEmpty {
            for id in loose { collapse.doomed.insert(id) }
            collapse.stages.append(CollapseStage(building: b, parts: loose, t: Game.groanTime, by: by, groan: true))
            presentGroan(b, loose)
        }
        sendBuildingDown(b)
    }

    /// What the parts that just came down land on: each floor still standing under them takes their weight (and
    /// what they carry), the more the further they fell. The floors that can't bear it, with the weight that came
    /// down on each, cubic metres.
    private func pancake(_ s: CityStructure, _ b: Int32, _ fresh: [UInt32], carried: [UInt32: Float], down: PartBits) -> [UInt32: Float] {
        let bd = s.buildings[Int(b)]
        var floors: [UInt32] = []
        for id in bd.parts where (s.info(id).kind == .slab || s.info(id).kind == .deck) && !down.contains(id) && !collapse.doomed.contains(id) {
            let r = s.bounds(id)
            if r.min.x <= r.max.x { floors.append(id) }
        }
        guard !floors.isEmpty else { return [:] }
        var load: [UInt32: Float] = [:], mass: [UInt32: Float] = [:]
        for id in fresh {
            let p = s.info(id), r = s.bounds(id)
            guard r.min.x <= r.max.x, p.kind != .foundation else { continue }
            // An outside wall mostly goes over, out of the building.
            var m = s.volume(id) + (carried[id] ?? 0)
            if p.kind.isWall && p.side < 4 { m *= 0.3 }
            var top = -Float.greatestFiniteMagnitude
            var under: [(id: UInt32, area: Float)] = []
            for f in floors {
                let q = s.bounds(f)
                guard q.max.y <= r.min.y + 0.1 else { continue }
                let ox = Swift.min(q.max.x, r.max.x) - Swift.max(q.min.x, r.min.x), oz = Swift.min(q.max.z, r.max.z) - Swift.max(q.min.z, r.min.z)
                guard ox > 0.05, oz > 0.05 else { continue }
                if q.max.y > top + 0.2 {
                    top = q.max.y
                    under = [(f, ox * oz)]
                } else if q.max.y >= top - 0.2 {
                    under.append((f, ox * oz))
                }
            }
            let area = under.reduce(Float(0)) { $0 + $1.area }
            guard area > 0 else { continue }
            let impact = 1 + Swift.min(2, Swift.max(0, r.min.y - top) / bd.fh)
            for u in under {
                let share = u.area / area
                load[u.id, default: 0] += m * impact * share
                mass[u.id, default: 0] += m * share
            }
        }
        var out: [UInt32: Float] = [:]
        // (A span of deck is made to carry traffic, not another span landing on it.)
        for (f, l) in load where l > s.volume(f) * (s.info(f).kind == .deck ? 1.0 : 2.4) * Game.strength(s.material(f)) { out[f] = mass[f] ?? 0 }
        return out
    }

    /// On the host: whoever is under parts coming down, or in the way of a wall going over, is crushed; whoever is
    /// standing on them rides them down. Credited to whoever brought them down, if that is someone on another side.
    private func crush(_ s: CityStructure, _ b: Int32, _ ids: [UInt32], by: Int) {
        let bd = s.buildings[Int(b)]
        let breaker = soldier(by)
        var worst: [Int: (dmg: Float, at: float3)] = [:]
        var mechHits: [Int: (dmg: Float, at: float3)] = [:]
        for id in ids {
            let p = s.info(id), r = s.bounds(id)
            guard r.min.x <= r.max.x else { continue }
            let vol = s.volume(id)
            let mid = (r.min + r.max) * 0.5
            // (A bridge's span goes all the way down: the deck under it gives way too.)
            let landing = bd.bridge ? (map.city?.heightAt(mid.x, mid.z) ?? 0) : world.groundHeight(at: float3(mid.x, r.min.y - 0.02, mid.z), radius: 0.3)
            // Standing on it: on its top, or on a span's road between its parapets.
            let surface = p.kind == .deck ? r.min.y + 1.2 : r.max.y - 0.25
            var zone = r
            zone.min.x -= 0.3; zone.max.x += 0.3; zone.min.z -= 0.3; zone.max.z += 0.3
            if p.kind.isWall {
                // It goes over: out of the building for an outside wall, either way for an inside one.
                let reach = Swift.min(4, 0.45 * (r.max.y - r.min.y) + 0.3 * Swift.max(0, r.min.y - bd.base))
                if p.side < 4, let face = FacadeFace(rawValue: p.side) {
                    let o = face.out
                    if o.x > 0.5 { zone.max.x += reach } else if o.x < -0.5 { zone.min.x -= reach } else if o.z > 0.5 { zone.max.z += reach } else { zone.min.z -= reach }
                } else if r.max.x - r.min.x < r.max.z - r.min.z {
                    zone.min.x -= reach * 0.6
                    zone.max.x += reach * 0.6
                } else {
                    zone.min.z -= reach * 0.6
                    zone.max.z += reach * 0.6
                }
            }
            for v in soldiers where v.alive && v.mechID == nil && !v.kit.aboard {
                let q = v.pos
                guard q.x >= zone.min.x, q.x <= zone.max.x, q.z >= zone.min.z, q.z <= zone.max.z else { continue }
                var dmg: Float = 0
                let onTop = q.x >= r.min.x && q.x <= r.max.x && q.z >= r.min.z && q.z <= r.max.z && q.y >= surface && q.y <= r.max.y + 0.8
                if p.kind.isWall {
                    if q.y < r.max.y - 0.3 && q.y > landing - 0.6 { dmg = Game.collapseHit }
                } else if onTop {
                    dmg = Swift.min(Game.collapseHit, Game.rideDamage * Swift.max(0, r.max.y - landing) / bd.fh)
                } else if q.y < r.min.y - 0.2 && q.y > landing - 0.6 {
                    dmg = Game.collapseHit
                }
                if dmg > (worst[v.id]?.dmg ?? 0) { worst[v.id] = (dmg, mid) }
            }
            for m in mechs where m.landed {
                let rr = m.spec.radius
                guard m.pos.x > r.min.x - rr, m.pos.x < r.max.x + rr, m.pos.z > r.min.z - rr, m.pos.z < r.max.z + rr else { continue }
                if r.min.y > m.pos.y + 0.5, r.min.y < m.pos.y + 9 {
                    if vol > 0.2 { mechHits[m.id] = (Game.collapseHit, mid) }
                } else if !p.kind.isWall, m.pos.x >= r.min.x, m.pos.x <= r.max.x, m.pos.z >= r.min.z, m.pos.z <= r.max.z,
                          m.pos.y >= surface, m.pos.y <= r.max.y + 1.2 {
                    // Standing on it: it rides it down, as a soldier does.
                    let dmg = Swift.min(Game.collapseHit, Game.rideDamage * Swift.max(0, r.max.y - landing) / bd.fh)
                    if dmg > (mechHits[m.id]?.dmg ?? 0) { mechHits[m.id] = (dmg, mid) }
                }
            }
        }
        for (id, w) in worst.sorted(by: { $0.key < $1.key }) where w.dmg > 0 {
            guard let v = soldier(id), v.alive else { continue }
            hitByCollapse(v, w.dmg, from: w.at, by: breaker)
        }
        for (id, h) in mechHits.sorted(by: { $0.key < $1.key }) {
            guard let m = mechs.first(where: { $0.id == id }) else { continue }
            hitByCollapse(m, h.dmg, from: h.at, by: breaker)
        }
    }

    /// On the host: a building comes down on mech `m`: `dmg` to it, unless one did in the last `collapseGrace` seconds.
    func hitByCollapse(_ m: Mech, _ dmg: Float, from p: float3, by breaker: Soldier?) {
        guard role != .client, dmg > 0, m.health > 0, abs(time - m.collapseHitAt) >= Game.collapseGrace else { return }
        m.collapseHitAt = time
        let enemy = breaker.map { $0.squad != m.squad } ?? false
        damageMech(m, dmg, by: enemy ? breaker : nil, at: p)
    }

    /// On the host: a building comes down on `v`: `dmg` to them (their shield first), unless one did in the last
    /// `collapseGrace` seconds. Credited to whoever brought it down, if that is someone on another side.
    func hitByCollapse(_ v: Soldier, _ dmg: Float, from p: float3, by breaker: Soldier?) {
        guard role != .client, dmg > 0, v.alive, abs(time - v.collapseHitAt) >= Game.collapseGrace else { return }
        v.collapseHitAt = time
        v.lastHitFrom = p
        v.hurtFlash = 1
        onNetEvent?(.hurt(victim: UInt8(clamping: v.id), from: p))
        let enemy = breaker.flatMap { $0 !== v && isEnemy(v, $0) ? $0 : nil }
        if let o = enemy {
            onNetEvent?(.hitConfirm(shooter: UInt8(clamping: o.id), headshot: false))
            if o === player {
                hitMarker = 0.22
                hitMarkerHead = false
                onSound?(.hitConfirm(headshot: false))
            }
        }
        if v.kit.downed {
            hurtDowned(v, dmg, by: enemy, weapon: "Collapse", headshot: false)
            return
        }
        let left = shieldAbsorb(v, dmg)
        enemy?.credit(damage: dmg - left + Swift.min(left, Swift.max(v.health, 0)))
        v.health -= left
        if let o = enemy { v.brain?.notifyHit(by: o) }
        if v.health <= 0 { fall(v, by: enemy, weapon: "Collapse", headshot: false) }
    }

    /// Tells the others what of building `b` is down, and what is about to go.
    private func sendBuildingDown(_ b: Int32) {
        guard let s = map.city?.structure, b >= 0, b <= Int32(UInt16.max) else { return }
        let st = world.damage.current.down
        var down: [UInt16] = [], doomed: [UInt16] = []
        for id in s.buildings[Int(b)].parts {
            if st.contains(id) { down.append(s.local(id)) } else if collapse.doomed.contains(id) { doomed.append(s.local(id)) }
        }
        onNetEvent?(.buildingDown(BuildingDown(building: UInt16(b), down: BuildingDown.bits(down), doomed: BuildingDown.bits(doomed))))
    }

    // MARK: on every Mac

    /// On a client: a stage of a building coming down, as the host had it.
    func applyBuildingDownEvent(_ e: BuildingDown) {
        guard let s = map.city?.structure else { return }
        let b = Int32(e.building)
        guard Int(b) < s.buildings.count else { return }
        applyBuildingDown(b, parts: BuildingDown.locals(e.down).compactMap { s.id(building: b, local: $0) }, animate: true)
        let down = world.damage.current.down
        let doomed = BuildingDown.locals(e.doomed).compactMap { s.id(building: b, local: $0) }.filter { !collapse.groaned.contains($0) && !down.contains($0) }
        if !doomed.isEmpty { presentGroan(b, doomed) }
    }

    /// On every Mac: parts `ids` of building `b` are down: gone from the collision (and what rides on them with them),
    /// from what bullets meet and from what is drawn. The heap they make is made as soon as the pieces land, with
    /// `animate` (they are seen falling, and the dust and the crash), or now. Returns those that weren't down already.
    @discardableResult
    func applyBuildingDown(_ b: Int32, parts ids: [UInt32], animate: Bool) -> [UInt32] {
        guard let city = map.city, let s = city.structure, b >= 0, Int(b) < s.buildings.count else { return [] }
        let bd = s.buildings[Int(b)]
        let before = world.damage.current
        var fresh: [UInt32] = []
        var seen = PartBits()
        for id in ids where bd.parts.contains(id) && id != bd.foundation && !before.down.contains(id) && seen.insert(id) { fresh.append(id) }
        guard !fresh.isEmpty else { return [] }
        fresh.sort()
        var props: [Int32] = []
        for id in fresh {
            for i in city.partSolids[id] ?? [] { world.removeSolidAndPieces(Int(i)) }
            // (A car parked in front of a wall stays where it is when the wall comes down; one up on a floor of a car
            // park goes with the floor.)
            for p in s.riderProps[id] ?? [] where !before.gone.contains(p) && Int(p) < city.props.count
                && (!CarIndex.isCar(city.propModels[Int(city.props[Int(p)].model)]) || !s.info(id).kind.isWall) {
                props.append(p)
                for i in city.propSolids[p] ?? 0..<0 { world.removeSolidAndPieces(Int(i)) }
            }
            for g in s.riderShapes[id] ?? [] where g < world.props.count && world.props[g].box.min.y > -1e4 {
                let was = world.props[g].range.map { world.prisms[$0] }
                collapse.shapesGone.append((g, was))
                world.moveProp(g, to: was.map { Prism(points: $0.points, y0: -1e5, y1: -1e5 + 0.01) })
            }
        }
        let gone = fresh.map { s.bounds($0) }.filter { $0.min.x <= $0.max.x }
        var reach = Game.fallenBounds(bd)
        for g in gone {
            reach.min = simd_min(reach.min, g.min)
            reach.max = simd_max(reach.max, g.max)
        }
        world.damage.change { st in
            for id in fresh { st.down.insert(id) }
            st.gone.formUnion(props)
            var f = st.fallen[b] ?? CityDamage.FallenBuilding()
            if f.parts.isEmpty { f.bounds = reach }
            f.parts += fresh
            f.revision += 1
            st.fallen[b] = f
            // The broken edges of holes in walls that are gone, and the rubble on floors that are.
            for k in st.shapes.indices where k < st.meshes.count && !st.meshes[k].vertices.isEmpty {
                let sb = st.shapes[k].bounds
                guard gone.contains(where: { $0.overlaps(AABB(min: sb.min - float3(0.1, 1.5, 0.1), max: sb.max + float3(0.1, 1.5, 0.1))) }) else { continue }
                st.meshes[k] = Game.trim(st.meshes[k], gone)
            }
        }
        // Bullet marks and scorch on what is gone go with it.
        effects.removeDecals { p in gone.contains { Game.near($0, p, 0.12) } }
        // A street light goes over whole, and lies there (`GameStreetLights.swift`).
        if let k = s.lights.light(ofBuilding: b) {
            lightDown(k, animate: animate)
            return fresh
        }
        settleLights(reach, animate: animate)
        if animate {
            let fall = presentCollapse(s, b, fresh)
            collapse.pendingHeaps[b] = Swift.max(collapse.pendingHeaps[b] ?? 0, fall)
        } else {
            rebuildHeap(b, dust: false)
        }
        return fresh
    }

    /// Round all a building's rubble could reach.
    static func fallenBounds(_ bd: StructureBuilding) -> AABB {
        let m = CollapseHeap.margin(bd)
        return AABB(min: float3(bd.x0 - m, bd.base - 2, bd.z0 - m), max: float3(bd.x1 + m, Swift.max(bd.bounds.max.y, bd.base) + 0.5, bd.z1 + m))
    }

    @inline(__always) static func near(_ r: AABB, _ p: float3, _ e: Float) -> Bool {
        p.x >= r.min.x - e && p.x <= r.max.x + e && p.y >= r.min.y - e && p.y <= r.max.y + e && p.z >= r.min.z - e && p.z <= r.max.z + e
    }

    /// A hole's broken edge and rubble, less what lay in parts now down: the edge of a stretch of wall that is gone,
    /// and lumps on a floor that is.
    static func trim(_ m: HoleMesh, _ gone: [AABB]) -> HoleMesh {
        guard !gone.isEmpty else { return m }
        var out = HoleMesh()
        var i = 0
        while i + 2 < m.vertices.count {
            let a = m.vertices[i], b = m.vertices[i + 1], c = m.vertices[i + 2]
            let mid = float3(a.px + b.px + c.px, a.py + b.py + c.py, a.pz + b.pz + c.pz) / 3
            let lost = gone.contains { r in
                mid.x >= r.min.x - 0.05 && mid.x <= r.max.x + 0.05 && mid.z >= r.min.z - 0.05 && mid.z <= r.max.z + 0.05
                    && mid.y >= r.min.y - 0.05 && mid.y <= r.max.y + 0.6
            }
            if !lost { out.add(a, b, c) }
            i += 3
        }
        return out
    }

    /// Round each part that is down near `r`: what a hole's edge and rubble leave out.
    func downParts(near r: AABB) -> [AABB] {
        guard let s = map.city?.structure else { return [] }
        let st = world.damage.current
        guard !st.down.isEmpty else { return [] }
        let grown = AABB(min: r.min - 1.5, max: r.max + 1.5)
        var out: [AABB] = []
        for b in s.buildings(near: grown) {
            for id in st.fallen[b]?.parts ?? [] where s.bounds(id).overlaps(grown) { out.append(s.bounds(id)) }
        }
        return out
    }

    /// On every Mac: building `b`'s heap made again from what is down: its collision, its surface for bullets, and how
    /// it looks. Whoever it lands on is lifted onto it, and loot left where a floor was falls onto it. With `dust`, the
    /// dust it throws up.
    func rebuildHeap(_ b: Int32, dust: Bool) {
        collapse.pendingHeaps[b] = nil
        guard let city = map.city, let s = city.structure, b >= 0, Int(b) < s.buildings.count else { return }
        let heap = CollapseHeap.make(s, building: b, down: world.damage.current.down, city: city)
        for k in collapse.heapSolids[b] ?? [] where k < world.solids.count { world.carveSolid(k, into: []) }
        collapse.heapSolids[b] = world.addDamageSolids(heap.boxes, tag: SolidTag.rubble)
        let bd = s.buildings[Int(b)]
        world.damage.change { st in
            var f = st.fallen[b] ?? CityDamage.FallenBuilding()
            f.heap = heap.mesh
            f.field = heap.field
            var r = f.parts.isEmpty ? Game.fallenBounds(bd) : f.bounds
            if !heap.field.isEmpty {
                r.min = simd_min(r.min, heap.field.bounds.min)
                r.max = simd_max(r.max, heap.field.bounds.max)
            }
            f.bounds = r
            f.revision += 1
            st.fallen[b] = f
        }
        liftOutOfRubble(heap.field, by: collapse.breakers[b].flatMap { soldier($0) })
        if bd.bridge { bridgeCars(b, heap.field) }
        dropLoot(bd, heap.field)
        settleLumps(in: Game.fallenBounds(bd))
        if dust { presentLanding(b, heap.field) }
        rubbleChanged?(Game.fallenBounds(bd))
    }

    /// The top of the rubble at `p` on the floor it lies on (the highest one at or under `y`), or nil.
    static func rubbleTop(_ f: HeapField, at p: float3, below y: Float) -> Float? {
        guard !f.isEmpty, let c = f.index(p.x, p.z) else { return nil }
        var best: Float?
        for l in f.layers where !l.floor[c].isNaN && l.floor[c] <= y && l.top[c] > l.floor[c] + 0.02 {
            if best == nil || l.top[c] > best! { best = l.top[c] }
        }
        return best
    }

    /// Whoever the rubble came down on stands on top of it; on the host, buried under it, they are hit by it
    /// (`hitByCollapse`).
    private func liftOutOfRubble(_ f: HeapField, by breaker: Soldier?) {
        guard !f.isEmpty else { return }
        for v in soldiers where v.alive && v.mechID == nil && !v.kit.aboard {
            let p = v.pos
            guard Game.near(f.bounds, p, 0.5) else { continue }
            var top: Float?
            for d in [float2(0, 0), float2(0.3, 0), float2(-0.3, 0), float2(0, 0.3), float2(0, -0.3)] {
                if let t = Game.rubbleTop(f, at: p + float3(d.x, 0, d.y), below: p.y + 0.3), t > p.y + 0.02 { top = Swift.max(top ?? t, t) }
            }
            guard let t = top else { continue }
            let buried = t - p.y
            v.pos.y = t + 0.02
            v.vel.y = Swift.max(v.vel.y, 0)
            if buried > 0.4 { hitByCollapse(v, Game.collapseHit, from: p + float3(0, buried, 0), by: breaker) }
        }
        // A mech it lands round stands on it too, hit by it.
        for m in mechs where m.landed && m.health > 0 && Game.near(f.bounds, m.pos, 1) {
            guard let t = Game.rubbleTop(f, at: m.pos, below: m.pos.y + 0.5), t > m.pos.y + 0.02 else { continue }
            let buried = t - m.pos.y
            m.pos.y = t + 0.02
            m.vel.y = Swift.max(m.vel.y, 0)
            if buried > 0.4 { hitByCollapse(m, Game.collapseHit, from: m.pos, by: breaker) }
        }
    }

    /// Cars and a bridge's rubble: on every Mac, those parked on a span that came down lie crushed on its rubble, as it
    /// lies; on the host, those it came down on are crushed and go up (`blowCar`), credited to whoever brought it down.
    private func bridgeCars(_ b: Int32, _ f: HeapField) {
        guard let city = map.city, let s = city.structure, !f.isEmpty else { return }
        let st = world.damage.current
        var dropped: [(Int32, CityDamage.Wreck)] = []
        for id in st.fallen[b]?.parts ?? [] {
            for q in s.riderProps[id] ?? [] where Int(q) < city.props.count && st.wrecks[q] == nil {
                let prop = city.props[Int(q)]
                let name = city.propModels[Int(prop.model)]
                guard CarIndex.isCar(name) || name == "covered_car" else { continue }
                let at = prop.position
                let top = Game.rubbleTop(f, at: at, below: at.y - 1) ?? city.heightAt(at.x, at.z)
                var rng = SplitMix(UInt64(UInt32(bitPattern: q)) &* 0x9FB2_1C65_1E98_DF25 &+ 0x2F)
                let model = float4x4(translation: float3(at.x, top + 0.05, at.z)) * float4x4(rotationY: prop.yaw + rng.range(-0.5, 0.5))
                    * float4x4(rotationX: rng.range(-0.18, 0.18)) * float4x4(rotationZ: rng.range(-0.22, 0.22))
                    * float4x4(scale: float3(1, Game.wreckFlatten, 1)) * float4x4(scale: prop.stretch * prop.scale)
                dropped.append((q, CityDamage.Wreck(model: model, inverse: model.inverse, center: float3(at.x, top + 0.6, at.z))))
            }
        }
        if !dropped.isEmpty {
            world.damage.change { st in
                for (q, w) in dropped {
                    st.gone.remove(q)
                    st.wrecks[q] = w
                }
            }
        }
        guard role != .client else { return }
        var crushed: [Int32] = []
        let mid = (f.bounds.min + f.bounds.max) * 0.5
        city.cars.near(mid, radius: length(f.bounds.max - f.bounds.min) * 0.5) { c in
            let p = (c.bounds.min + c.bounds.max) * 0.5
            guard st.wrecks[c.prop] == nil, !st.gone.contains(c.prop),
                  let top = Game.rubbleTop(f, at: p, below: c.bounds.max.y + 30), top > c.bounds.min.y + 0.6 else { return }
            crushed.append(c.prop)
        }
        let by = collapse.breakers[b].flatMap { soldier($0) }
        for q in crushed.sorted() { blowCar(q, by: by) }
    }

    /// Loot lying where a floor that is down was falls onto what is under it, or onto the rubble; loot the rubble came
    /// down on is left on top of it. The same on every Mac (each works it out from where it lay).
    private func dropLoot(_ bd: StructureBuilding, _ f: HeapField) {
        guard let r = royale, !r.loot.isEmpty else { return }
        let area = Game.fallenBounds(bd)
        var found: [Int] = []
        r.eachLoot(near: (area.min + area.max) * 0.5, within: length(area.max - area.min) * 0.5) { found.append($0) }
        for i in found.sorted() {
            let p = r.loot[i].pos
            guard Game.near(area, p, 0) else { continue }
            let feet = p.y - 0.05
            var y = world.groundHeight(at: float3(p.x, feet + 0.3, p.z), radius: 0.05)
            if let t = Game.rubbleTop(f, at: p, below: feet + 0.3), t > y { y = t }
            if feet - y > 0.12 || y - feet > 0.02 { r.loot[i].pos.y = y + 0.05 }
        }
    }

    /// A new match: every building whole.
    func resetCollapse() {
        resetStreetLights()
        resetDoors()
        collapse = CollapseState()
        world.damage.change { st in
            st.down = PartBits()
            st.fallen.removeAll()
        }
    }

    /// What has come down so far, for someone joining part way (`LootSyncPacket`): each building with a part down.
    var collapseRecords: [BuildingDown] {
        guard let s = map.city?.structure else { return [] }
        let st = world.damage.current
        return st.fallen.keys.sorted().compactMap { b -> BuildingDown? in
            guard b >= 0, b <= Int32(UInt16.max), let f = st.fallen[b], !f.parts.isEmpty else { return nil }
            return BuildingDown(building: UInt16(b), down: BuildingDown.bits(f.parts.map { s.local($0) }), doomed: [])
        }
    }

    /// On a client that joined part way: what had come down before it came, as it lies now.
    func applyCollapseRecords(_ list: [BuildingDown]) {
        guard let s = map.city?.structure else { return }
        for e in list where Int(e.building) < s.buildings.count {
            let b = Int32(e.building)
            applyBuildingDown(b, parts: BuildingDown.locals(e.down).compactMap { s.id(building: b, local: $0) }, animate: false)
        }
    }

    // MARK: seen and heard

    /// Each step on every Mac: the pieces in the air, dust sifting from what groans, and heaps landing.
    func updateCollapseEffects(dt: Float) {
        updateStreetLights(dt: dt)
        updateDoors(dt: dt)
        updateGlass()
        if !collapse.pendingHeaps.isEmpty {
            var due: [Int32] = []
            for (b, t) in collapse.pendingHeaps {
                if t - dt <= 0 { due.append(b) } else { collapse.pendingHeaps[b] = t - dt }
            }
            for b in due.sorted() { rebuildHeap(b, dust: true) }
        }
        if !collapse.groans.isEmpty { updateGroans(dt: dt) }
        if !collapse.debris.isEmpty { updateDebris(dt: dt) }
    }

    /// Parts about to go: a crack and a creak, and grit and dust sifting from under them.
    func presentGroan(_ b: Int32, _ ids: [UInt32]) {
        guard let s = map.city?.structure, !ids.isEmpty else { return }
        var zone = AABB(min: float3(repeating: .greatestFiniteMagnitude), max: float3(repeating: -.greatestFiniteMagnitude))
        for id in ids {
            collapse.groaned.insert(id)
            let r = s.bounds(id)
            guard r.min.x <= r.max.x else { continue }
            zone.min = simd_min(zone.min, r.min)
            zone.max = simd_max(zone.max, r.max)
        }
        guard zone.min.x <= zone.max.x else { return }
        // What they would come down on, below them.
        zone.min.y = Swift.min(zone.min.y, s.buildings[Int(b)].base - 0.5)
        let seed = UInt64(ids[0]) &* 0xD1B5_4A32_D192_ED03 &+ UInt64(ids.count)
        collapse.groans.append(CollapseGroan(building: b, parts: ids, zone: zone, t: Game.groanTime, seed: seed))
        let c = float3((zone.min.x + zone.max.x) * 0.5, s.bounds(ids[0]).min.y, (zone.min.z + zone.max.z) * 0.5)
        onSound?(.buildingGroan(c))
        if let me = player, me.alive { shake = Swift.max(shake, 0.18 * saturate(1 - length(me.pos - c) / 30)) }
    }

    private func updateGroans(dt: Float) {
        guard let s = map.city?.structure else {
            collapse.groans.removeAll()
            return
        }
        let down = world.damage.current.down
        var i = 0
        while i < collapse.groans.count {
            var g = collapse.groans[i]
            g.t -= dt
            g.emit -= dt
            if g.emit <= 0 {
                g.emit += 0.06
                var rng = SplitMix(g.seed &+ UInt64(bitPattern: Int64((g.t * 1000).rounded())))
                // From the underside of a part still standing: a trickle of grit, and a little dust.
                let standing = g.parts.filter { !down.contains($0) }
                if !standing.isEmpty {
                    let id = standing[rng.int(standing.count)]
                    let r = s.bounds(id)
                    let at = float3(rng.range(r.min.x, r.max.x), r.min.y - 0.02, rng.range(r.min.z, r.max.z))
                    let floor = world.groundHeight(at: at, radius: 0)
                    let grit = float3(0.2, 0.19, 0.17) * rng.range(0.6, 1.1)
                    for _ in 0..<3 {
                        let life = rng.range(0.8, 1.4)
                        effects.add(Effects.Particle(pos: at + float3(rng.range(-0.2, 0.2), 0, rng.range(-0.2, 0.2)),
                                                     vel: float3(rng.range(-0.2, 0.2), rng.range(-0.5, 0), rng.range(-0.2, 0.2)),
                                                     life: life, maxLife: life * 0.4, size: rng.range(0.02, 0.05), growth: 0,
                                                     color: float4(grit.x, grit.y, grit.z, 1), gravity: 9.8, drag: 0.5, floor: floor, solid: true))
                    }
                    let a = rng.range(0.08, 0.16)
                    let d = float3(0.17, 0.155, 0.135) * a
                    effects.add(Effects.Particle(pos: at, vel: float3(rng.range(-0.3, 0.3), rng.range(-0.6, -0.1), rng.range(-0.3, 0.3)),
                                                 life: rng.range(1.5, 2.5), maxLife: 2.5, size: rng.range(0.3, 0.6), growth: 0.6,
                                                 color: float4(d.x, d.y, d.z, a), gravity: 0.3, drag: 1.5, floor: floor))
                }
            }
            if g.t <= 0 {
                collapse.groans.remove(at: i)
                continue
            }
            collapse.groans[i] = g
            i += 1
        }
    }

    /// The parts of building `b` that just came down breaking up and falling, dust bursting from them and the crash.
    /// Returns how long until they land.
    @discardableResult
    private func presentCollapse(_ s: CityStructure, _ b: Int32, _ fresh: [UInt32]) -> Float {
        guard let city = map.city else { return 0 }
        if s.buildings[Int(b)].piece { return presentPieceBreak(s, b, fresh) }
        let boxesOf = s.boxes(of: b, in: city)
        let bd = s.buildings[Int(b)]
        var rng = SplitMix(UInt64(fresh[0]) &* 0x2545_F491_4F6C_DD1D &+ UInt64(fresh.count) &* 0x9E37_79B9)
        var longest: Float = 0.35
        var volume: Float = 0
        var center = float3.zero, weight: Float = 0
        // A tower's sections are big, and a bridge's spans: more pieces between them, and more pieces in all.
        let tower = bd.tower || bd.bridge
        let perPart = Swift.max(3, Swift.min(36, (tower ? 1300 : 800) / fresh.count))
        let hub = float2((bd.x0 + bd.x1) * 0.5, (bd.z0 + bd.z1) * 0.5)
        for id in fresh {
            let p = s.info(id), r = s.bounds(id)
            guard r.min.x <= r.max.x else { continue }
            let vol = s.volume(id)
            volume += vol
            center += (r.min + r.max) * 0.5 * (vol + 0.1)
            weight += vol + 0.1
            let mid = (r.min + r.max) * 0.5
            let floor = world.groundHeight(at: float3(mid.x, r.min.y + 0.01, mid.z), radius: 0.3)
            longest = Swift.max(longest, (2 * Swift.max(0, r.min.y - floor) / 9.8).squareRoot() + 0.2)
            let out: float3? = p.side < 4 ? FacadeFace(rawValue: p.side)?.out : nil
            let flat = p.kind == .slab || p.kind == .roof || p.kind == .stair || p.kind == .roofUnit || p.kind == .deck
            let piece: Float = flat ? 1.5 : 1.1
            var made = 0
            for i in boxesOf[id] ?? [] where city.boxes[Int(i)].part == id {
                let box = city.boxes[Int(i)]
                guard made < perPart else { break }
                let size = box.max - box.min
                guard size.x > 0.02, size.y > 0.02, size.z > 0.02 else { continue }
                // A pitched roof keeps its shape: its slopes break into a few big slabs, not a block of pieces filling
                // the box round it (whose corners stood up over the slopes, higher than the roof had been).
                if box.shape == .gableX || box.shape == .gableZ {
                    let slabs = roofSlabs(box, hub: hub, rng: &rng)
                    collapse.debris += slabs
                    made += slabs.count
                    // (It folds in and tips flat as it comes down: that takes it a little longer to settle.)
                    longest = Swift.max(longest, (2 * Swift.max(0, r.min.y - floor) / 9.8).squareRoot() + 0.9)
                    continue
                }
                var n = SIMD3<Int>(Swift.max(1, Int((size.x / piece).rounded(.up))), Swift.max(1, Int((size.y / piece).rounded(.up))),
                                   Swift.max(1, Int((size.z / piece).rounded(.up))))
                while n.x * n.y * n.z > perPart - made && (n.x > 1 || n.y > 1 || n.z > 1) {
                    if n.x >= n.y && n.x >= n.z { n.x -= 1 } else if n.y >= n.z { n.y -= 1 } else { n.z -= 1 }
                }
                let info = UInt32(box.mat.rawValue) | UInt32(box.tint) << 8
                let core = Game.brokenInside(box.mat, box.tint)
                do {
                    do {
                        // (Unevenly, `BrokenBox`: a wall doesn't come apart in rows.)
                        for bit in BrokenBox.split(box.min, box.max, into: n.x * n.y * n.z, rng: &rng) {
                            let c = (bit.lo + bit.hi) * 0.5
                            // Whole as it stood: the cracks between the pieces only just show until it lands.
                            let half = (bit.hi - bit.lo) * 0.5 * rng.range(0.98, 0.997)
                            let outer = bit.outer
                            // How it goes: all of it at once, falling together as it stood, as a building does
                            // with what held it gone; an outside wall leaning out as it drops, the more the higher;
                            // a floor straight down, barely tipping. It breaks up where it lands (`updateDebris`).
                            var vel: float3, spin: float3
                            let high = Swift.max(0, c.y - bd.base)
                            if flat {
                                vel = float3(rng.range(-0.06, 0.06), rng.range(-0.15, 0), rng.range(-0.06, 0.06))
                                spin = float3(rng.range(-0.1, 0.1), rng.range(-0.04, 0.04), rng.range(-0.1, 0.1))
                            } else {
                                var dir: float3
                                if let o = out {
                                    dir = rng.chance(0.85) ? o : -o
                                } else {
                                    let thin: float3 = size.x < size.z ? float3(1, 0, 0) : float3(0, 0, 1)
                                    dir = rng.chance(0.5) ? thin : -thin
                                }
                                let lean = rng.range(0.15, 0.55) * (1 + 0.06 * Swift.min(high, 20))
                                vel = dir * lean + float3(rng.range(-0.06, 0.06), rng.range(-0.15, 0), rng.range(-0.06, 0.06))
                                let over = cross(float3(0, 1, 0), dir)
                                spin = -over * rng.range(0.08, 0.4) + float3(rng.range(-0.05, 0.05), rng.range(-0.05, 0.05), rng.range(-0.05, 0.05))
                            }
                            let ground = world.groundHeight(at: c, radius: 0.2)
                            collapse.debris.append(DebrisChunk(pos: c, half: half, vel: vel, rot: simd_quatf(angle: 0, axis: float3(0, 1, 0)), spin: spin,
                                                               origin: c, info: info, core: core, outer: outer, floor: ground,
                                                               sampledAt: float2(c.x, c.z), hub: hub))
                            made += 1
                        }
                    }
                }
            }
            // Dust bursting from it as it gives way: from the foot of what broke near the ground, a little from the
            // underside of the rest (the most of it is where it lands).
            let dust = Game.dustColor(s.material(id))
            let low = r.min.y - floor < 1.5
            let puffs = low ? Swift.min(10, 2 + Int(vol * 1.2)) : (rng.chance(0.35) ? 1 : 0)
            let big: Float = tower ? 3 : 1
            for _ in 0..<puffs {
                let at = float3(rng.range(r.min.x, r.max.x), low ? rng.range(r.min.y, Swift.min(r.max.y, r.min.y + 2)) : r.min.y, rng.range(r.min.z, r.max.z))
                let a = low ? rng.range(0.14, 0.3) : rng.range(0.06, 0.12)
                let life = rng.range(2.5, 4.5) * (tower ? 1.8 : 1)
                effects.add(Effects.Particle(pos: at, vel: float3(rng.range(-1.2, 1.2), rng.range(-1.5, 0.6), rng.range(-1.2, 1.2)) * big,
                                             life: life, maxLife: 4.5 * (tower ? 1.8 : 1), size: rng.range(0.7, 1.4) * big, growth: 1.4,
                                             color: float4(dust.x * a, dust.y * a, dust.z * a, a), gravity: 0.25, drag: 1.4,
                                             floor: world.groundHeight(at: at, radius: 0) + 0.1))
            }
        }
        if collapse.debris.count > Game.maxDebris {
            // The oldest give way to the newest: those lying still first.
            collapse.debris.sort { ($0.rest > 0 ? 1 : 0, $0.age) > ($1.rest > 0 ? 1 : 0, $1.age) }
            collapse.debris.removeFirst(collapse.debris.count - Game.maxDebris)
        }
        guard weight > 0 else { return longest }
        let c = center / weight
        let size = saturate(volume / 30)
        onSound?(.buildingCollapse(c, size: size))
        // Felt further off the more comes down: a tower going shakes the ground a long way round.
        let felt = Swift.min(400, 50 + volume * 0.05)
        if let me = player, me.alive { shake = Swift.max(shake, (0.25 + 0.55 * size) * saturate(1 - length(me.pos - c) / felt)) }
        return longest
    }

    /// The dust a heap throws up as it lands: rolling out over the ground round it and rising, thick enough to hide
    /// what is behind it a while.
    private func presentLanding(_ b: Int32, _ f: HeapField) {
        guard !f.isEmpty, let s = map.city?.structure else { return }
        let bd = s.buildings[Int(b)]
        let dust = Game.dustColor(bd.wallMat)
        var rng = SplitMix(UInt64(UInt32(bitPattern: b)) &* 0x94D0_49BB_1331_11EB &+ UInt64(f.layers.count) &+ UInt64(f.nx * f.nz))
        var cells: [(p: float3, h: Float)] = []
        for l in f.layers {
            for c in 0..<(f.nx * f.nz) where !l.floor[c].isNaN && l.top[c] > l.floor[c] + 0.15 {
                cells.append((float3(f.x0 + (Float(c % f.nx) + 0.5) * HeapField.cell, l.top[c], f.z0 + (Float(c / f.nx) + 0.5) * HeapField.cell), l.top[c] - l.floor[c]))
            }
        }
        guard !cells.isEmpty else { return }
        // (Out from the middle of the heap of a bridge, which is long.)
        let mid = bd.bridge ? float3((f.bounds.min.x + f.bounds.max.x) * 0.5, 0, (f.bounds.min.z + f.bounds.max.z) * 0.5)
            : float3((bd.x0 + bd.x1) * 0.5, 0, (bd.z0 + bd.z1) * 0.5)
        // A tower's is a cloud rolling out down the streets and rising over the roofs round it.
        let big: Float = 1 + 2.5 * saturate(Float(cells.count - 4000) / 30000)
        let count = Swift.min(bd.tower || bd.bridge ? 420 : 220, 40 + cells.count / 6)
        for _ in 0..<count {
            let cell = cells[rng.int(cells.count)]
            var away = float3(cell.p.x - mid.x, 0, cell.p.z - mid.z)
            away = length(away) > 0.1 ? normalize(away) : float3(1, 0, 0)
            let a = rng.range(0.16, 0.34)
            let life = rng.range(3, 6) * (1 + (big - 1) * 0.6)
            effects.add(Effects.Particle(pos: cell.p + float3(rng.range(-0.25, 0.25), rng.range(0.1, 0.6), rng.range(-0.25, 0.25)),
                                         vel: away * rng.range(1.5, 6) * big + float3(rng.range(-1, 1), rng.range(0.4, 2.2) * big, rng.range(-1, 1)),
                                         life: life, maxLife: 6 * (1 + (big - 1) * 0.6), size: rng.range(0.9, 1.9) * big, growth: 1.5,
                                         color: float4(dust.x * a, dust.y * a, dust.z * a, a), gravity: -0.08, drag: 1.6,
                                         floor: cell.p.y - cell.h + 0.1))
        }
        // Grit kicked up off the top.
        for _ in 0..<Swift.min(60, 10 + cells.count / 20) {
            let cell = cells[rng.int(cells.count)]
            let life = rng.range(0.8, 1.6)
            let shade = rng.range(0.6, 1.0)
            effects.add(Effects.Particle(pos: cell.p + float3(0, 0.1, 0), vel: float3(rng.range(-2, 2), rng.range(1, 4), rng.range(-2, 2)),
                                         life: life, maxLife: life * 0.4, size: rng.range(0.03, 0.08), growth: 0,
                                         color: float4(dust.x * 1.6 * shade, dust.y * 1.6 * shade, dust.z * 1.6 * shade, 1), gravity: 9.8, drag: 0.5,
                                         floor: cell.p.y - 0.1, solid: true))
        }
    }

    /// What is inside a thing where it breaks: brick, stone and wood their own, of its own colour; metal bare metal; render,
    /// plaster, siding and the rest the concrete and block that was under them.
    static func brokenInside(_ m: CityMat, _ tint: UInt8) -> UInt32 {
        switch m {
        case .brick, .sootbrick, .ashlar, .dressed, .sandstone, .flagstone, .cinder: return UInt32(m.rawValue) | UInt32(tint) << 8
        case .wood: return UInt32(CityMat.wood.rawValue)
        case .linen, .roof: return UInt32(m.rawValue) | UInt32(tint) << 8
        case .steel, .metal, .wagon, .iron, .white: return UInt32(CityMat.steel.rawValue)
        case .concrete: return UInt32(m.rawValue) | UInt32(tint == CityTint.darkConcrete ? tint : 0) << 8
        default: return UInt32(CityMat.concrete.rawValue) | UInt32(CityTint.lightConcrete) << 8
        }
    }

    /// What the rubble of a building shows where it broke, and lies as (the pieces falling, `CollapseHeap`): brick and
    /// stone their own; render, plaster, siding and the rest the concrete and block that was under them, a light broken
    /// grey.
    static func rubbleCore(_ m: CityMat) -> UInt32 {
        switch m {
        case .brick, .sootbrick, .ashlar, .dressed, .sandstone, .flagstone: return UInt32(m.rawValue) | UInt32(CityTint.lightConcrete) << 8
        default: return UInt32(CityMat.concrete.rawValue) | UInt32(CityTint.lightConcrete) << 8
        }
    }

    /// The colour of the dust a material makes: thin and dark, as dust in sunlight has to be not to read as light.
    static func dustColor(_ m: CityMat) -> float3 {
        switch m {
        case .brick, .sootbrick: return float3(0.26, 0.18, 0.14)
        case .sandstone, .ashlar, .dressed, .limewash, .white: return float3(0.27, 0.25, 0.21)
        default: return float3(0.22, 0.21, 0.19)
        }
    }

    private func updateDebris(dt: Float) {
        var born: [DebrisChunk] = []
        defer {
            if !born.isEmpty { collapse.debris += born.prefix(Swift.max(0, Game.maxDebris + 300 - collapse.debris.count)) }
        }
        var i = 0
        while i < collapse.debris.count {
            var c = collapse.debris[i]
            c.age += dt
            if c.rest > 0 {
                c.rest += dt
                // Lying a while, then gone into the heap and the dust: it sinks into the ground, its size all the while.
                if c.rest > c.linger {
                    c.pos.y -= dt * (c.slab ? 0.35 : Swift.max(c.half.x, c.half.y, c.half.z) * c.scale * 1.5 + 0.03)
                }
                if c.scale <= 0 || c.age > c.linger + 6.4 || c.rest > c.linger + 1.6 {
                    collapse.debris.swapAt(i, collapse.debris.count - 1)
                    collapse.debris.removeLast()
                    continue
                }
            } else {
                c.vel.y -= 9.8 * dt
                c.pos += c.vel * dt
                let w = length(c.spin)
                if w > 1e-4 {
                    let at = c.pos + c.rot.act(c.pivot)
                    c.rot = simd_normalize(simd_quatf(angle: w * dt, axis: c.spin / w) * c.rot)
                    c.pos = at - c.rot.act(c.pivot)
                }
                if length(float2(c.pos.x, c.pos.z) - c.sampledAt) > (c.slab ? 0.6 : 0.3) {
                    c.floor = world.groundHeight(at: c.pos, radius: c.slab ? 0.2 : 0.05)
                    c.sampledAt = float2(c.pos.x, c.pos.z)
                    c.slope = .zero
                }
                if c.slab {
                    let ax = c.rot.act(float3(1, 0, 0)), ay = c.rot.act(float3(0, 1, 0)), az = c.rot.act(float3(0, 0, 1))
                    let low = (abs(ax.y) * c.half.x + abs(ay.y) * c.half.y + abs(az.y) * c.half.z) * c.scale
                    // (What it lies on may go from under it: a floor giving way under the roof that came down on it. Once
                    // down, it doesn't climb onto the heap landing round it.)
                    if Int(c.age * 4) != Int((c.age - dt) * 4) {
                        let g = world.groundHeight(at: c.pos, radius: 0.2)
                        c.floor = c.tip > 0 ? Swift.min(c.floor, g) : g
                    }
                    if c.tip > 0 && c.pos.y - low > c.slabRest + 0.05 { c.tip = 0 }
                    if c.tip > 0 || c.pos.y - low < c.slabRest {
                        tipOver(&c, dt: dt, into: &born)
                    }
                } else {
                    land(&c, dt: dt, into: &born)
                }
                if c.age > 7 { c.rest = Swift.max(c.rest, c.linger) }
            }
            collapse.debris[i] = c
            i += 1
        }
    }

    /// A piece coming down on the ground: broken up if it comes down hard, bouncing a little if not too hard, then going
    /// over onto the flattest of its faces that is under it and lying there, on the slope of the ground.
    private func land(_ c: inout DebrisChunk, dt: Float, into born: inout [DebrisChunk]) {
        var gap = c.clearance()
        guard gap < 0 || c.tip > 0 else { return }
        if c.tip == 0 {
            if !c.broke && c.vel.y < -3.5 {
                c.pos.y -= gap
                c.broke = true
                crush(&c, into: &born)
                c.pos.y -= Swift.min(0, c.clearance())
                return
            }
            if c.vel.y < -1.6 {
                c.pos.y -= gap
                // (The big ones hardly bounce; sheet metal does.)
                let size = Swift.max(c.half.x, c.half.y, c.half.z) * c.scale
                c.vel.y *= -(c.shape == .sheet ? 0.3 : 0.24 / (1 + size))
                c.vel.x *= 0.55
                c.vel.z *= 0.55
                c.spin = c.spin * 0.5 + float3(c.vel.z, 0, -c.vel.x) * (0.5 / Swift.max(size, 0.1))
                let w = length(c.spin)
                if w > 9 { c.spin *= 9 / w }
                return
            }
            // Down to stay: whole pieces come apart now if they never fell far enough to.
            if c.shape == .box { breakUp(&c) }
            c.tip = 0.7
            c.spin = .zero
            let e: Float = 0.3
            func at(_ x: Float, _ z: Float) -> Float { world.groundHeight(at: float3(c.pos.x + x, c.pos.y, c.pos.z + z), radius: 0) }
            let s = float2(at(e, 0) - at(-e, 0), at(0, e) - at(0, -e)) / (2 * e)
            c.floor = at(0, 0)
            c.sampledAt = float2(c.pos.x, c.pos.z)
            // (A step is not a slope.)
            c.slope = length(s) < 0.9 ? s : .zero
        }
        c.vel = float3(c.vel.x, 0, c.vel.z) * exp(-7 * dt)
        c.tip = Swift.min(6, c.tip + 14 * dt)
        let down = -normalize(float3(-c.slope.x, 1, -c.slope.y))
        var best = float3(0, -1, 0), most = -Float.greatestFiniteMagnitude
        let rests = BrokenShape.shape(c.shape, c.variant).rests
        let widest = rests.reduce(1e-6) { Swift.max($0, $1.share * length($1.n / c.half)) }
        for r in rests {
            let q = r.n / c.half, l = length(q)
            let n = c.rot.act(q / l)
            // (By how big the face is as it is stretched, and how near under it is: a slab doesn't stand on its edge.)
            let k = dot(n, down) + 0.9 * r.share * l / widest
            if k > most { most = k; best = n }
        }
        let away = acos(simd_clamp(dot(best, down), -1, 1))
        if away > 0.012 {
            var axis = cross(best, down)
            axis = length(axis) > 1e-4 ? normalize(axis) : c.rot.act(float3(1, 0, 0))
            c.rot = simd_normalize(simd_quatf(angle: Swift.min(away, c.tip * dt), axis: axis) * c.rot)
        }
        gap = c.clearance()
        c.pos.y -= gap
        if away <= 0.012 {
            // Bedded in a little.
            c.pos.y -= Swift.min(0.012, Swift.min(c.half.x, c.half.y, c.half.z) * c.scale * 0.25)
            c.vel = .zero
            c.rest = 0.001
        }
    }

    /// The slabs a section of pitched roof (`box`, `.gableX` or `.gableZ`) breaks into: each slope in one or two along
    /// the ridge (and in two down the slope on a big roof), lying just where the slope was, tiles up. As they drop they
    /// fold in, turning about their eaves so the ridge goes down first, the eaves spreading out a little over the walls
    /// going from under them, as a roof does when its walls give way; where they come down they tip over flat
    /// (`tipOver`). So they stay on the slope or under it all the way.
    private func roofSlabs(_ box: CityBox, hub: float2, rng: inout SplitMix) -> [DebrisChunk] {
        let alongX = box.shape == .gableX
        let mid = (box.min + box.max) * 0.5
        let a = (alongX ? box.max.z - box.min.z : box.max.x - box.min.x) * 0.5
        let h = box.max.y - box.min.y
        let length = alongX ? box.max.x - box.min.x : box.max.z - box.min.z
        guard a > 0.2, h > 0.05, length > 0.2 else { return [] }
        let slope = (a * a + h * h).squareRoot()
        let pitch = atan2(h, a)
        let thick: Float = 0.22
        let tiles = UInt32(box.mat.rawValue) | UInt32(box.tint) << 8
        // Under the tiles, and where it broke: the timbers.
        let timber = UInt32(CityMat.wood.rawValue)
        let along = Swift.max(1, Int((length / 2.8).rounded()))
        let down = slope > 5.5 ? 2 : 1
        let ridgeDir: float3 = alongX ? float3(1, 0, 0) : float3(0, 0, 1)
        let start = alongX ? box.min.x : box.min.z
        // One side comes down on top of the other.
        let over: Float = rng.chance(0.5) ? 1 : -1
        var out: [DebrisChunk] = []
        for side in [Float(-1), 1] {
            // Turned about the ridge: tiles up, its own z (x, for a ridge along z) down the slope and out on the +z (+x)
            // side, up it toward the ridge on the other.
            let turn = alongX ? simd_quatf(angle: side * pitch, axis: float3(1, 0, 0)) : simd_quatf(angle: -side * pitch, axis: float3(0, 0, 1))
            let normal = turn.act(float3(0, 1, 0))
            let downSlope = turn.act(alongX ? float3(0, 0, 1) : float3(1, 0, 0)) * side
            let outward: float3 = alongX ? float3(0, 0, side) : float3(side, 0, 0)
            // Folding in: turning back toward flat, the ridge edge going down first.
            let fold: float3 = alongX ? float3(-side, 0, 0) : float3(0, 0, side)
            for i in 0..<along {
                let a0 = start + length * Float(i) / Float(along), a1 = start + length * Float(i + 1) / Float(along)
                for j in 0..<down {
                    let u0 = slope * Float(j) / Float(down), u1 = slope * Float(j + 1) / Float(down)
                    let ridge = float3(alongX ? (a0 + a1) * 0.5 : mid.x, box.max.y, alongX ? mid.z : (a0 + a1) * 0.5)
                    let c = ridge + downSlope * ((u0 + u1) * 0.5) - normal * (thick * 0.5)
                    let hAlong = (a1 - a0) * 0.5 * rng.range(0.975, 0.995), hDown = (u1 - u0) * 0.5 * rng.range(0.975, 0.995)
                    let half = alongX ? float3(hAlong, thick * 0.5, hDown) : float3(hDown, thick * 0.5, hAlong)
                    // Tiles on top, and on the eaves' edge and the gable ends; timber under it and where it broke.
                    var outer: UInt8 = 8
                    if j == down - 1 { outer |= side > 0 ? (alongX ? 32 : 2) : (alongX ? 16 : 1) }
                    if i == 0 { outer |= alongX ? 1 : 16 }
                    if i == along - 1 { outer |= alongX ? 2 : 32 }
                    let floor = world.groundHeight(at: c, radius: 0.2)
                    // Folded about flat by the time it is down, some a little past it, sagging into a V.
                    let fall = (2 * Swift.max(0.3, c.y - floor) / 9.8).squareRoot()
                    let w = pitch / fall * rng.range(0.8, 1.25)
                    let vel = outward * rng.range(0.15, 0.45) + ridgeDir * rng.range(-0.05, 0.05) + float3(0, rng.range(-0.25, 0), 0)
                    let spin = fold * w + float3(rng.range(-0.03, 0.03), rng.range(-0.02, 0.02), rng.range(-0.03, 0.03))
                    var chunk = DebrisChunk(pos: c, half: half, vel: vel, rot: turn, spin: spin, origin: c, info: tiles, core: timber, outer: outer,
                                            floor: floor, sampledAt: float2(c.x, c.z), hub: hub)
                    chunk.slab = true
                    chunk.pivot = alongX ? float3(0, -half.y, side * half.z) : float3(side * half.x, -half.y, 0)
                    chunk.linger = 3.2
                    chunk.lift = (side == over ? thick : 0) + rng.range(0, 0.03)
                    out.append(chunk)
                }
            }
        }
        return out
    }

    /// A slab of roof (`roofSlabs`) on what it came down on: it cracks in two if it came down hard, then tips over flat
    /// onto it, faster and faster, about its low edge, and lies there.
    private func tipOver(_ c: inout DebrisChunk, dt: Float, into born: inout [DebrisChunk]) {
        let hit = -c.vel.y
        if !c.broke && hit > 3.5 {
            c.broke = true
            crack(&c, hit: hit, into: &born)
        }
        let keep = exp(-5 * dt)
        c.vel = float3(c.vel.x * keep, 0, c.vel.z * keep)
        c.tip = Swift.min(3, Swift.max(c.tip, length(c.spin), 0.4) + 7 * dt)
        c.spin = .zero
        var n = c.rot.act(float3(0, 1, 0))
        if n.y < 0 { n = -n }
        let lean = acos(Swift.min(1, n.y))
        if lean > 0.02 {
            // About its lowest corner: that edge stays where it came down (on the wall top, the floor), the rest going
            // over onto it, into the house.
            var low = c.pos
            for k in 0..<8 {
                let h = c.half * c.scale
                let p = c.pos + c.rot.act(float3(k & 1 == 0 ? -h.x : h.x, k & 2 == 0 ? -h.y : h.y, k & 4 == 0 ? -h.z : h.z))
                if p.y < low.y || k == 0 { low = p }
            }
            let q = simd_quatf(angle: Swift.min(lean, c.tip * dt), axis: normalize(cross(n, float3(0, 1, 0))))
            c.rot = simd_normalize(q * c.rot)
            c.pos = low + q.act(c.pos - low)
        }
        // Down on what it lies on as it now lies.
        let ax = c.rot.act(float3(1, 0, 0)), ay = c.rot.act(float3(0, 1, 0)), az = c.rot.act(float3(0, 0, 1))
        let now = (abs(ax.y) * c.half.x + abs(ay.y) * c.half.y + abs(az.y) * c.half.z) * c.scale
        c.pos.y = c.slabRest + now
        if lean <= 0.02 && length(float2(c.vel.x, c.vel.z)) < 0.15 {
            c.vel = .zero
            c.tip = 0
            c.rest = 0.001
        }
    }

    /// A slab of roof landing hard breaks in two across its length, the halves a little apart and askew, and dust
    /// bursts out from under it.
    private func crack(_ c: inout DebrisChunk, hit: Float, into born: inout [DebrisChunk]) {
        var rng = SplitMix(UInt64(c.origin.x.bitPattern) &* 0x9E37_79B9_7F4A_7C15 ^ UInt64(c.origin.z.bitPattern) << 21
                           ^ UInt64(c.origin.y.bitPattern) &* 0xBF58_476D_1CE4_E5B9)
        let k = c.half.x >= c.half.z ? 0 : 2
        guard c.half[k] > 0.7 else { return }
        let axis: float3 = k == 0 ? float3(1, 0, 0) : float3(0, 0, 1)
        let across: float3 = k == 0 ? float3(0, 0, 1) : float3(1, 0, 0)
        let full = c.half[k]
        let ha = full * rng.range(0.4, 0.6), hb = full - ha
        let worldAxis = c.rot.act(axis)
        c.pivot = .zero
        var b = c
        c.half[k] = ha * 0.985
        c.pos -= worldAxis * (full - ha)
        c.origin -= axis * (full - ha)
        c.outer &= ~UInt8(k == 0 ? 2 : 32)
        b.half[k] = hb * 0.985
        b.pos += worldAxis * (full - hb)
        b.origin += axis * (full - hb)
        b.outer &= ~UInt8(k == 0 ? 1 : 16)
        // Apart a little, along the ground, and each askew.
        let flat = float3(worldAxis.x, 0, worldAxis.z)
        let apart = length(flat) > 0.1 ? normalize(flat) : float3(1, 0, 0)
        c.vel += -apart * rng.range(0.2, 0.5)
        b.vel += apart * rng.range(0.2, 0.5)
        c.rot = simd_normalize(simd_quatf(angle: rng.range(-0.12, 0.12), axis: c.rot.act(across)) * c.rot)
        b.rot = simd_normalize(simd_quatf(angle: rng.range(-0.12, 0.12), axis: b.rot.act(across)) * b.rot)
        born.append(b)
        // Dust out from under it, along the ground.
        let dust = Game.dustColor(CityMat(rawValue: UInt8(c.core & 0xFF)) ?? .concrete)
        for _ in 0..<(2 + rng.int(2)) {
            let a = rng.range(0.18, 0.32)
            let life = rng.range(3, 6)
            let dir = float2(cos(rng.range(0, 2 * .pi)), sin(rng.range(0, 2 * .pi)))
            let out = rng.range(1.5, 2 + hit * 0.4)
            effects.add(Effects.Particle(pos: float3(c.pos.x + dir.x * 1.2, c.floor + rng.range(0.2, 0.8), c.pos.z + dir.y * 1.2),
                                         vel: float3(dir.x * out, rng.range(0.3, 1.4), dir.y * out),
                                         life: life, maxLife: 6, size: rng.range(1.2, 2.4), growth: 1.8,
                                         color: float4(dust.x * a, dust.y * a, dust.z * a, a), gravity: -0.06, drag: 1.3, floor: c.floor + 0.1))
        }
    }

    /// A piece landing hard, crushed under what comes down after it: thrown out from under the building, tumbling, a
    /// lump broken off it and flung further, and dust bursting out along the ground from there. Each Mac its own.
    private func crush(_ c: inout DebrisChunk, into born: inout [DebrisChunk]) {
        let hit = -c.vel.y
        var rng = SplitMix(UInt64(c.origin.x.bitPattern) &* 0x9E37_79B9_7F4A_7C15 ^ UInt64(c.origin.z.bitPattern) << 21
                           ^ UInt64(c.origin.y.bitPattern) &* 0xBF58_476D_1CE4_E5B9)
        var away = float2(c.pos.x, c.pos.z) - c.hub
        away = length(away) > 0.3 ? normalize(away) : float2(cos(rng.range(0, 2 * .pi)), sin(rng.range(0, 2 * .pi)))
        let turn = rng.range(-0.6, 0.6)
        let dir = float2(away.x * cos(turn) - away.y * sin(turn), away.x * sin(turn) + away.y * cos(turn))
        let speed = Swift.min(6, hit * rng.range(0.1, 0.3))
        c.vel = float3(dir.x * speed, hit * rng.range(0.06, 0.16), dir.y * speed)
        c.spin = float3(rng.range(-3, 3), rng.range(-1.5, 1.5), rng.range(-3, 3))
        c.scale *= rng.range(0.72, 0.9)
        breakUp(&c)
        if c.half.x * c.half.y * c.half.z * c.scale * c.scale * c.scale > 0.004 {
            var bit = c
            bit.half = c.half * (0.14 + 0.4 * rng.float() * rng.float())
            if bit.shape == .plate { bit.half.y = Swift.min(c.half.y, Swift.max(bit.half.x, bit.half.z) * 0.8) }
            bit.variant = UInt8(rng.int(BrokenShape.variants))
            bit.outer = rng.chance(0.4) ? c.outer : 0
            bit.vel = float3(dir.x * speed * rng.range(1.2, 1.8), hit * rng.range(0.12, 0.26), dir.y * speed * rng.range(1.2, 1.8))
                + float3(rng.range(-0.8, 0.8), 0, rng.range(-0.8, 0.8))
            bit.spin = float3(rng.range(-6, 6), rng.range(-3, 3), rng.range(-6, 6))
            bit.pos.y += 0.1
            born.append(bit)
        }
        // The dust: rolling out low along the ground, rising as it slows.
        if rng.chance(0.6) {
            let dust = Game.dustColor(CityMat(rawValue: UInt8(c.info & 0xFF)) ?? .concrete)
            let a = rng.range(0.2, 0.36)
            let life = rng.range(3.5, 7)
            let out = rng.range(2, 7)
            effects.add(Effects.Particle(pos: float3(c.pos.x, c.floor + rng.range(0.3, 1.2), c.pos.z),
                                         vel: float3(dir.x * out, rng.range(0.3, 1.8), dir.y * out) + float3(rng.range(-1, 1), 0, rng.range(-1, 1)),
                                         life: life, maxLife: 7, size: rng.range(1.2, 2.6), growth: 1.9,
                                         color: float4(dust.x * a, dust.y * a, dust.z * a, a), gravity: -0.06, drag: 1.2, floor: c.floor + 0.1))
        }
        // And grit.
        let grit = Game.dustColor(CityMat(rawValue: UInt8(c.info & 0xFF)) ?? .concrete) * 1.6
        for _ in 0..<(rng.chance(0.5) ? 2 : 1) {
            let life = rng.range(0.7, 1.4)
            effects.add(Effects.Particle(pos: c.pos, vel: float3(dir.x * speed * 1.5 + rng.range(-1.5, 1.5), rng.range(1, 4), dir.y * speed * 1.5 + rng.range(-1.5, 1.5)),
                                         life: life, maxLife: life * 0.4, size: rng.range(0.03, 0.09), growth: 0,
                                         color: float4(grit.x, grit.y, grit.z, 1), gravity: 9.8, drag: 0.5, floor: c.floor, solid: true))
        }
    }

    /// The pieces falling and lying, as the city is drawn (`RenderFrame.debris`): each its shape turned as it tumbles, its
    /// own material where it was the thing's face and what is inside it where it broke. `rich`: the crumbs too, and
    /// plates with more sides.
    func collapseDebrisVertices(rich: Bool = true) -> [CityVertex] {
        guard !collapse.debris.isEmpty else { return [] }
        let most = collapse.debris.reduce(0) { $0 + BrokenShape.shape($1.shape, $1.variant, rich: rich).tris.count * 3 }
        return [CityVertex](unsafeUninitializedCapacity: most) { out, n in
            n = 0
            var at = [float3](repeating: .zero, count: 18)
            for c in collapse.debris where c.shape != .prop && (rich || !c.fine) {
                let shape = BrokenShape.shape(c.shape, c.variant, rich: rich)
                let h = c.half * c.scale
                let r = float3x3(c.rot)
                for i in shape.points.indices { at[i] = shape.points[i] * h }
                let lay = c.origin
                let own = WallMarks.building(c.info) ? WallMarks.loose : 0
                // (Cloth and roofing are the same all through: drawn as their faces are.)
                let through = c.core & 0xFF == UInt32(CityMat.linen.rawValue) || c.core & 0xFF == UInt32(CityMat.roof.rawValue)
                for t in shape.tris {
                    let a = at[Int(t.a)], b = at[Int(t.b)], d = at[Int(t.c)]
                    let cr = cross(b - a, d - a)
                    let l2 = length_squared(cr)
                    guard l2 > 1e-14 else { continue }
                    let ln = cr / l2.squareRoot()
                    var face = t.side < 6 && c.outer & UInt8(1 << t.side) != 0
                    if t.side == 6 && c.shape == .lump && c.outer != 0 {
                        // A face of a lump that lies nearly as the thing's own face did is a bit of that.
                        let q = abs(ln), k = q.x > 0.93 ? 0 : q.y > 0.93 ? 1 : q.z > 0.93 ? 2 : -1
                        if k >= 0 { face = c.outer & UInt8(1 << (k * 2 + (ln[k] > 0 ? 1 : 0))) != 0 }
                    }
                    let n3 = r * ln
                    let info = face ? c.info : c.core
                    let mark = face || through ? own : WallMarks.broken
                    for l in [a, b, d] {
                        let p = c.pos + r * l
                        let uv = BrokenShape.lay(lay + l, ln)
                        (out.baseAddress! + n).initialize(to: CityVertex(px: p.x, py: p.y, pz: p.z, nx: n3.x, ny: n3.y, nz: n3.z, u: uv.x, v: uv.y,
                                                                         ao: 0.8, info: info, fw: mark, fh: 0))
                        n += 1
                    }
                }
            }
        }
    }

    /// The pieces of props among them (`PropField.loose`).
    func looseProps() -> [LooseProp] {
        var out: [LooseProp] = []
        for c in collapse.debris where c.prop >= 0 {
            out.append(LooseProp(prop: c.prop, part: c.part, parts: c.parts, matrix: c.propMatrix))
        }
        return out
    }
}
