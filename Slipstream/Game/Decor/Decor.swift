import Foundation
import simd

// The decorating pass: everything that makes Austin's rooms, buildings and outdoors interesting to fight through.
//
// Buildings are built first (`CityBuilder.building`) with their walls, floors, stairs and loot, but not furnished:
// each is recorded as a `BuildingRecord`. Then each of the map's sections (`DecorSections`) gets its buildings and its
// ground to decorate, using the kits in `Decor/Kits/` (furniture, street furniture, cover...). Whatever a section
// leaves alone gets the plain furniture it always had.
//
// Everything is placed through a `Placer`: a spot and a facing, with local coordinates u (to the right), v (forward,
// the way the piece faces) and y (up from the floor). Boxes stay axis-aligned, so facings are quarter turns. Before
// building a piece, ask `fits` (or `reserve`): it refuses anything that would block a door, the stairs, a doorway, loot,
// a road, another piece, or another section's ground.

/// A rectangle: in a building's local frame (a along its long side, b across) or in the world (x, z).
struct DRect: Equatable {
    var a0: Float, a1: Float, b0: Float, b1: Float
    init(_ a0: Float, _ a1: Float, _ b0: Float, _ b1: Float) {
        self.a0 = Swift.min(a0, a1); self.a1 = Swift.max(a0, a1); self.b0 = Swift.min(b0, b1); self.b1 = Swift.max(b0, b1)
    }
    var width: Float { a1 - a0 }
    var depth: Float { b1 - b0 }
    var center: float2 { float2((a0 + a1) * 0.5, (b0 + b1) * 0.5) }
    func overlaps(_ o: DRect, margin: Float = 0) -> Bool { a0 < o.a1 + margin && a1 > o.a0 - margin && b0 < o.b1 + margin && b1 > o.b0 - margin }
    func contains(_ a: Float, _ b: Float) -> Bool { a >= a0 && a <= a1 && b >= b0 && b <= b1 }
    func inset(_ d: Float) -> DRect { DRect(a0 + d, a1 - d, b0 + d, b1 - d) }
}

/// A rectangle in the world, x and z.
struct WRect: Equatable {
    var x0: Float, x1: Float, z0: Float, z1: Float
    init(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float) {
        self.x0 = Swift.min(x0, x1); self.x1 = Swift.max(x0, x1); self.z0 = Swift.min(z0, z1); self.z1 = Swift.max(z0, z1)
    }
    func overlaps(_ o: WRect, margin: Float = 0) -> Bool { x0 < o.x1 + margin && x1 > o.x0 - margin && z0 < o.z1 + margin && z1 > o.z0 - margin }
    func contains(_ x: Float, _ z: Float) -> Bool { x >= x0 && x <= x1 && z >= z0 && z <= z1 }
    func inset(_ d: Float) -> WRect { WRect(x0 + d, x1 - d, z0 + d, z1 - d) }
    var center: float2 { float2((x0 + x1) * 0.5, (z0 + z1) * 0.5) }
}

/// What a building is for, from its facade (or its tag when the map gave one).
enum BuildingPurpose: String, CaseIterable {
    case shop, office, apartment, house, warehouse, civic

    init(facade: Facade) {
        switch facade {
        case .shop: self = .shop
        case .office, .curtain, .ribbon: self = .office
        case .apartment, .condo: self = .apartment
        case .house: self = .house
        case .warehouse: self = .warehouse
        case .stone, .none: self = .civic
        }
    }
}

/// The wall down the middle of a floor, with its two doorways (along the building, at `doorways`).
struct DecorDivider {
    var b: Float
    var start: Float, end: Float
    var doorways: [Float]
}

/// The plain furniture a floor had before decorating: a block of wood or metal.
struct DecorLegacy {
    var rect: DRect
    var height: Float
    var metal: Bool
}

struct DecorFloor {
    let index: Int
    /// The floor's surface, and the underside of what's above it.
    let y: Float
    let ceiling: Float
    /// Local rectangles nothing may be put in: the stairs, inside the doors, the dividing wall and its doorways.
    var keepClear: [DRect] = []
    var divider: DecorDivider?
    var legacy: [DecorLegacy] = []
    /// Loot spots on this floor (world positions). Kept clear by `RoomArea`.
    var loot: [float3] = []

    init(index: Int, y: Float, ceiling: Float) {
        self.index = index
        self.y = y
        self.ceiling = ceiling
    }
}

/// A building with insides, as built, waiting to be furnished.
final class BuildingRecord {
    let id: Int
    let spec: BuildingSpec
    /// Ground floor height, and floor to floor.
    let base: Float
    let fh: Float
    /// The local frame: a runs along x when true (along z otherwise), b across.
    let alongX: Bool
    /// The floor area inside the outer walls, local.
    let inner: DRect
    var floors: [DecorFloor] = []
    let roofY: Float
    var roofKeepClear: [DRect]
    var roofLoot: [float3] = []
    var roofObstacles: [WRect] = []
    let stairZone: DRect?
    /// The doors, on the outside face of the wall, at ground-floor height.
    let doors: [float3]
    let purpose: BuildingPurpose
    var section = -1
    /// Set when a section has furnished it; the rest get their old plain furniture.
    var furnished = false
    /// What each floor was furnished as, where a kit did it (`Interiors.swift`): only for how it is lit and finished.
    var uses: [Int: RoomKind] = [:]
    func use(_ room: DecorRoom, _ k: RoomKind) { uses[room.floor.index] = k }

    init(id: Int, spec: BuildingSpec, base: Float, fh: Float, alongX: Bool, inner: DRect, roofY: Float, roofKeepClear: [DRect],
         stairZone: DRect?, doors: [float3]) {
        self.id = id
        self.spec = spec
        self.base = base
        self.fh = fh
        self.alongX = alongX
        self.inner = inner
        self.roofY = roofY
        self.roofKeepClear = roofKeepClear
        self.stairZone = stairZone
        self.doors = doors
        purpose = BuildingPurpose(facade: spec.facade)
    }

    var footprint: WRect { WRect(spec.x0, spec.x1, spec.z0, spec.z1) }
    var center: float2 { footprint.center }
    var hasFlatRoofAccess: Bool { spec.roof == .flat && spec.roofAccess }

    /// Local (a, b) to world (x, z).
    func world(_ a: Float, _ b: Float, _ y: Float) -> float3 { alongX ? float3(a, y, b) : float3(b, y, a) }
    func worldRect(_ r: DRect) -> WRect { alongX ? WRect(r.a0, r.a1, r.b0, r.b1) : WRect(r.b0, r.b1, r.a0, r.a1) }
    func local(_ p: float3) -> float2 { alongX ? float2(p.x, p.z) : float2(p.z, p.x) }

    /// The rooms of a floor: the halves either side of its dividing wall, or the whole floor (local rectangles).
    func rooms(_ f: DecorFloor) -> [DRect] {
        guard let d = f.divider else { return [inner] }
        return [DRect(inner.a0, inner.a1, inner.b0, d.b - 0.08), DRect(inner.a0, inner.a1, d.b + 0.08, inner.b1)]
    }

    /// A room ready to furnish: its area knows what to keep clear.
    func room(floor f: Int, part: Int) -> DecorRoom? {
        guard f < floors.count else { return nil }
        let rs = rooms(floors[f])
        guard part < rs.count else { return nil }
        return DecorRoom(record: self, floor: floors[f], rect: rs[part])
    }

    /// Every room in the building, floor by floor.
    var allRooms: [DecorRoom] {
        floors.flatMap { f in rooms(f).map { DecorRoom(record: self, floor: f, rect: $0) } }
    }
}

// MARK: areas: what may be built where

/// Somewhere pieces go, which says whether a footprint is free and remembers what has been taken.
protocol DecorArea: AnyObject {
    func isClear(_ r: WRect, y: Float) -> Bool
    func claim(_ r: WRect, y: Float)
}

/// The floor of one room (or a roof). Keeps clear of the stairs, the doors, the dividing wall's doorways and loot, and
/// keeps a walkway: pieces stay `RoomArea.gap` apart unless they ask otherwise.
final class RoomArea: DecorArea {
    let bounds: WRect
    var keep: [WRect]
    var taken: [WRect] = []

    init(bounds: WRect, keep: [WRect]) {
        self.bounds = bounds
        self.keep = keep
    }

    func isClear(_ r: WRect, y: Float) -> Bool {
        guard r.x0 >= bounds.x0 - 0.001, r.x1 <= bounds.x1 + 0.001, r.z0 >= bounds.z0 - 0.001, r.z1 <= bounds.z1 + 0.001 else { return false }
        return !keep.contains { $0.overlaps(r) } && !taken.contains { $0.overlaps(r) }
    }

    func claim(_ r: WRect, y: Float) { taken.append(r) }
}

/// One room of a building, to furnish.
struct DecorRoom {
    let record: BuildingRecord
    let floor: DecorFloor
    /// Local rectangle of the room's floor, inside its walls.
    let rect: DRect
    let area: RoomArea

    init(record: BuildingRecord, floor: DecorFloor, rect: DRect) {
        self.record = record
        self.floor = floor
        self.rect = rect
        var keep = floor.keepClear.map { record.worldRect($0) }
        for p in floor.loot { keep.append(WRect(p.x - 0.55, p.x + 0.55, p.z - 0.55, p.z + 0.55)) }
        area = RoomArea(bounds: record.worldRect(rect), keep: keep)
    }

    var y: Float { floor.y }
    var height: Float { floor.ceiling - floor.y }
    /// World rectangle of the floor.
    var bounds: WRect { area.bounds }
    var width: Float { rect.width }
    var depth: Float { rect.depth }
    var isGroundFloor: Bool { floor.index == 0 }

    /// Which wall of the room, in its local frame: a0/a1 the short ends, b0/b1 the long sides.
    enum Wall: CaseIterable { case a0, a1, b0, b1 }

    /// Length of a wall, and a placer standing against it at `t` (0...1 along it), facing into the room.
    func wallLength(_ w: Wall) -> Float { w == .a0 || w == .a1 ? rect.depth : rect.width }

    func placer(_ b: CityBuilder, wall w: Wall, at t: Float, ctx: DecorContext? = nil) -> Placer {
        let r = rect
        // Local (a, b) of the spot on the wall, and the direction into the room.
        let (a, bb, inA, inB): (Float, Float, Float, Float)
        switch w {
        case .a0: (a, bb, inA, inB) = (r.a0, r.b0 + r.depth * t, 1, 0)
        case .a1: (a, bb, inA, inB) = (r.a1, r.b0 + r.depth * t, -1, 0)
        case .b0: (a, bb, inA, inB) = (r.a0 + r.width * t, r.b0, 0, 1)
        case .b1: (a, bb, inA, inB) = (r.a0 + r.width * t, r.b1, 0, -1)
        }
        let origin = record.world(a, bb, y)
        let inward = record.alongX ? float2(inA, inB) : float2(inB, inA)
        return Placer(b, origin: origin, facing: Placer.turn(facing: inward), area: area, interior: true, ctx: ctx)
    }

    /// A placer at a point of the room (local fractions 0...1 across a and b), facing `turn`.
    func placer(_ b: CityBuilder, u fa: Float, v fb: Float, turn: Int = 0, ctx: DecorContext? = nil) -> Placer {
        let origin = record.world(rect.a0 + rect.width * fa, rect.b0 + rect.depth * fb, y)
        return Placer(b, origin: origin, facing: turn, area: area, interior: true, ctx: ctx)
    }
}

/// A flat roof, to put things on.
struct DecorRoof {
    let record: BuildingRecord
    let area: RoomArea
    var y: Float { record.roofY }

    init?(record: BuildingRecord) {
        guard record.spec.roof == .flat else { return nil }
        self.record = record
        var keep = record.roofKeepClear.map { record.worldRect($0) } + record.roofObstacles
        for p in record.roofLoot { keep.append(WRect(p.x - 0.55, p.x + 0.55, p.z - 0.55, p.z + 0.55)) }
        // A metre in from the parapet, so nothing pokes through it.
        area = RoomArea(bounds: record.worldRect(record.inner.inset(0.7)), keep: keep)
    }

    func placer(_ b: CityBuilder, u fa: Float, v fb: Float, turn: Int = 0, ctx: DecorContext? = nil) -> Placer {
        let r = record.inner.inset(0.7)
        return Placer(b, origin: record.world(r.a0 + r.width * fa, r.b0 + r.depth * fb, y), facing: turn, area: area, interior: false, ctx: ctx)
    }
}

// MARK: placing

/// A spot and a facing to build a piece at. Local u is to the piece's right, v the way it faces, y up from `origin.y`.
struct Placer {
    let b: CityBuilder
    /// World position of the piece's local origin, at floor or ground height.
    var origin: float3
    /// Quarter turns: 0 faces +z (south), 1 faces -x (west), 2 faces -z (north), 3 faces +x (east).
    var facing: Int
    var area: DecorArea?
    /// Indoors: the default flags make boxes interior detail (dimmer sky light, drawn only close up).
    var interior: Bool
    var ctx: DecorContext?

    init(_ b: CityBuilder, origin: float3, facing: Int, area: DecorArea? = nil, interior: Bool = false, ctx: DecorContext? = nil) {
        self.b = b
        self.origin = origin
        self.facing = ((facing % 4) + 4) % 4
        self.area = area
        self.interior = interior
        self.ctx = ctx
    }

    /// The quarter turn whose forward is nearest a direction in x/z.
    static func turn(facing d: float2) -> Int {
        if abs(d.x) > abs(d.y) { return d.x > 0 ? 3 : 1 }
        return d.y >= 0 ? 0 : 2
    }

    /// Forward and right in the world.
    var forward: float2 { [float2(0, 1), float2(-1, 0), float2(0, -1), float2(1, 0)][facing] }
    var right: float2 { [float2(1, 0), float2(0, 1), float2(-1, 0), float2(0, -1)][facing] }

    /// A local point in the world.
    func world(_ u: Float, _ v: Float, _ y: Float = 0) -> float3 {
        let h = float2(origin.x, origin.z) + right * u + forward * v
        return float3(h.x, origin.y + y, h.y)
    }

    /// The world rectangle under a local one.
    func rect(_ u0: Float, _ u1: Float, _ v0: Float, _ v1: Float) -> WRect {
        let a = world(u0, v0), c = world(u1, v1)
        return WRect(a.x, c.x, a.z, c.z)
    }

    /// The same facing, moved: `u` to the right and `v` forward.
    func moved(_ u: Float, _ v: Float, y: Float = 0) -> Placer {
        var p = self
        p.origin = world(u, v, y)
        return p
    }

    /// Turned by quarter turns (1 is a quarter turn to the left).
    func turned(_ quarters: Int) -> Placer {
        var p = self
        p.facing = ((facing + quarters) % 4 + 4) % 4
        return p
    }

    /// Whether a local footprint is free here, `margin` all round.
    func fits(_ u0: Float, _ u1: Float, _ v0: Float, _ v1: Float, margin: Float = 0) -> Bool {
        guard let a = area else { return true }
        return a.isClear(rect(u0, u1, v0, v1).inset(-margin), y: origin.y)
    }

    /// `fits`, then takes the footprint (with `gap` kept free around it for walking) so nothing else goes there.
    @discardableResult
    func reserve(_ u0: Float, _ u1: Float, _ v0: Float, _ v1: Float, gap: Float = 0.45) -> Bool {
        guard fits(u0, u1, v0, v1) else { return false }
        area?.claim(rect(u0, u1, v0, v1).inset(-gap), y: origin.y)
        return true
    }

    var defaultFlags: UInt8 {
        interior ? CityBox.solid | CityBox.detail | CityBox.interior : CityBox.solid | CityBox.small
    }

    /// A box, in local coordinates. `solid: false` leaves it out of what is in the way while the city is laid out; it
    /// collides all the same once the city is built unless it is paint on a surface or within reach of collision
    /// (`World.settle`). Leaves, drawn in lawn or forest and built not solid, are foliage: walked through. Otherwise
    /// only `walk` makes it something to walk through.
    @discardableResult
    func box(_ u0: Float, _ u1: Float, _ v0: Float, _ v1: Float, _ y0: Float, _ y1: Float, _ mat: CityMat, tint: UInt8 = 0,
             solid: Bool = true, flags: UInt8? = nil, shape: CityShape = .box, walk: WalkThrough? = nil) -> Int {
        let r = rect(u0, u1, v0, v1)
        var f = flags ?? defaultFlags
        if !solid { f &= ~CityBox.solid }
        let leaves = !solid && (mat == .lawn || mat == .forest)
        ctx?.boxesAdded += 1
        return b.box(r.x0, r.x1, r.z0, r.z1, origin.y + y0, origin.y + y1, mat, tint: tint, flags: f, shape: turnedShape(shape),
                     walk: walk ?? (leaves ? .foliage : nil))
    }

    /// Marks the boxes made since there were `count` as one tree, its trunk first: drawn as a real one (`CityBox.tree`).
    func tree(_ kind: UInt8, since count: Int) {
        for i in count..<b.city.boxes.count { b.city.boxes[i].tree = i == count ? kind : CityBox.treeCrown }
    }

    /// Shapes with a direction turn with the piece. In local terms `.wedgePZ` is high at the front (+v) and slopes down
    /// toward the back, `.wedgeNZ` the reverse, `.wedgePX` high on the right (+u); `.gableX` has its ridge along u.
    /// Note: any shape collides as its whole box, so a solid wedge is a block to bump into, not a ramp.
    func turnedShape(_ s: CityShape) -> CityShape {
        switch s {
        case .gableX, .gableZ:
            let alongU = s == .gableX
            let uIsX = facing % 2 == 0
            return alongU == uIsX ? .gableX : .gableZ
        case .wedgePX, .wedgeNX, .wedgePZ, .wedgeNZ:
            // The high side, in local axes, then in the world. The shapes are named for their high side.
            let local: float2
            switch s {
            case .wedgePX: local = float2(1, 0)
            case .wedgeNX: local = float2(-1, 0)
            case .wedgePZ: local = float2(0, 1)
            default: local = float2(0, -1)
            }
            let w = right * local.x + forward * local.y
            if abs(w.x) > 0.5 { return w.x > 0 ? .wedgePX : .wedgeNX }
            return w.y > 0 ? .wedgePZ : .wedgeNZ
        default:
            return s
        }
    }

    /// A rod between two local points.
    func beam(_ a: float3, _ c: float3, radius: Float, _ mat: CityMat, tint: UInt8 = 0, walk: WalkThrough? = nil) {
        ctx?.boxesAdded += 1
        b.beam(world(a.x, a.z, a.y), world(c.x, c.z, c.y), radius: radius, mat, tint: tint, walk: walk)
    }

    /// One of the game's models (`Assets/models/<name>`), at a local spot, turned `yaw` more than the placer.
    /// `solid` is its collision box size (x, y, z) in the model's own frame, or nil for none.
    /// It collides as its shape once the city is built, unless `walk` says otherwise.
    func prop(_ name: String, _ u: Float, _ v: Float, y: Float = 0, yaw: Float = 0, scale: Float = 1, solid: float3? = nil, walk: WalkThrough? = nil) {
        let p = world(u, v, y)
        ctx?.propsAdded += 1
        b.prop(name, p.x, p.z, y: p.y, yaw: Float(facing) * .pi / 2 + yaw, scale: scale, solidSize: solid, walk: walk)
    }

    /// A loot spot (outdoors, in moderation: each section's budget is in `DecorContext`).
    func loot(_ u: Float, _ v: Float, y: Float = 0, tier: Int) {
        guard let c = ctx, c.lootAdded < c.lootBudget else { return }
        c.lootAdded += 1
        b.addLoot(world(u, v, y + 0.02), tier: tier)
    }

    /// A loot spot inside something that is there to hold one (a container standing open), whatever the budget.
    func lootInside(_ u: Float, _ v: Float, y: Float = 0, tier: Int) {
        ctx?.lootAdded += 1
        b.addLoot(world(u, v, y + 0.02), tier: tier)
    }
}

// MARK: outdoors

/// The city's open ground, a square metre at a time: what's free to build on outdoors, and whose section it is.
final class DecorSpace: DecorArea {
    let b: CityBuilder
    let half: Float
    let size: Int
    /// 0 free, 1 road, 2 building or something solid, 3 water, 4 taken by decoration.
    var cell: [UInt8]
    var section: [UInt8]
    /// The section allowed to build, while one is decorating.
    var current = -1
    /// Roads are refused unless this is set (a section placing a road barrier or a bus stop island on purpose).
    var allowRoad = false

    init(_ b: CityBuilder) {
        self.b = b
        half = b.city.half
        size = b.occSize
        cell = [UInt8](repeating: 0, count: size * size)
        section = [UInt8](repeating: 0, count: size * size)
        // Sections on an 8 m grid, looked up per square metre.
        let coarse = size / 8
        var sec8 = [UInt8](repeating: 0, count: coarse * coarse)
        for j in 0..<coarse {
            for i in 0..<coarse {
                sec8[j * coarse + i] = UInt8(DecorSections.index(Float(i * 8 + 4) - half, Float(j * 8 + 4) - half))
            }
        }
        let water = b.city.waterLevel
        let pools = b.city.pools
        for j in 0..<size {
            for i in 0..<size {
                let k = j * size + i
                switch b.occ[k] {
                case 1: cell[k] = 1
                case 2: cell[k] = 2
                default: break
                }
                section[k] = sec8[Swift.min(j / 8, coarse - 1) * coarse + Swift.min(i / 8, coarse - 1)]
                if i % 2 == 0 && j % 2 == 0 {
                    let x = Float(i) - half + 1, z = Float(j) - half + 1
                    let h = b.terrain.height(x, z)
                    var wet = h < water + 0.2
                    if !wet { wet = pools.contains { x >= $0.x0 && x <= $0.x1 && z >= $0.z0 && z <= $0.z1 && h < $0.level } }
                    if wet {
                        cell[k] = 3
                        if i + 1 < size { cell[k + 1] = 3 }
                        if j + 1 < size { cell[k + size] = 3; if i + 1 < size { cell[k + size + 1] = 3 } }
                    }
                }
            }
        }
        // Anything solid standing on the ground: walls, steps, fences, the props' collision boxes.
        for bx in b.city.boxes where bx.flags & CityBox.solid != 0 {
            let x0 = bx.min.x, x1 = bx.max.x, z0 = bx.min.z, z1 = bx.max.z
            guard x1 - x0 < 400, z1 - z0 < 400 else { continue }
            let gy = b.terrain.height((x0 + x1) * 0.5, (z0 + z1) * 0.5)
            guard bx.min.y < gy + 3, bx.max.y > gy + 0.25 else { continue }
            mark(WRect(x0, x1, z0, z1), 2)
        }
        for t in b.city.trees {
            // (All of a wide trunk's foot: cars and camps stood half inside the cypresses.)
            let r = Swift.max(0.8, (TreeSpecies(rawValue: t.kind) ?? .liveOak).room * t.scale)
            mark(WRect(t.position.x - r, t.position.x + r, t.position.z - r, t.position.z + r), 2)
        }
        for l in b.loot {
            mark(WRect(l.position.x - 0.7, l.position.x + 0.7, l.position.z - 0.7, l.position.z + 0.7), 2)
        }
        // On Austin Compact (and a map with its own sections), nothing outdoors past the edge of the playable square:
        // that's open hills.
        let plan = AustinPlan.current
        if plan.kind == .compact || DecorSections.custom != nil {
            let P = DecorSections.custom?.playable ?? plan.playable
            for j in 0..<size {
                let z = Float(j) - half + 0.5
                for i in 0..<size {
                    let x = Float(i) - half + 0.5
                    if x < P.min.x + 2 || x > P.max.x - 2 || z < P.min.z + 2 || z > P.max.z - 2 { cell[j * size + i] = 2 }
                }
            }
        }
    }

    @inline(__always) private func range(_ r: WRect) -> (Int, Int, Int, Int)? {
        let i0 = Swift.max(0, Int((r.x0 + half).rounded(.down))), i1 = Swift.min(size - 1, Int((r.x1 + half).rounded(.up)) - 1)
        let j0 = Swift.max(0, Int((r.z0 + half).rounded(.down))), j1 = Swift.min(size - 1, Int((r.z1 + half).rounded(.up)) - 1)
        guard i0 <= i1, j0 <= j1 else { return nil }
        return (i0, i1, j0, j1)
    }

    func mark(_ r: WRect, _ v: UInt8) {
        guard let (i0, i1, j0, j1) = range(r) else { return }
        for j in j0...j1 { for i in i0...i1 { cell[j * size + i] = Swift.max(cell[j * size + i], v) } }
    }

    /// What a square metre is: 0 free, 1 road, 2 built, 3 water, 4 decorated.
    func at(_ x: Float, _ z: Float) -> UInt8 {
        let i = Int((x + half).rounded(.down)), j = Int((z + half).rounded(.down))
        guard i >= 0, j >= 0, i < size, j < size else { return 2 }
        return cell[j * size + i]
    }

    func sectionAt(_ x: Float, _ z: Float) -> Int {
        let i = Int((x + half).rounded(.down)), j = Int((z + half).rounded(.down))
        guard i >= 0, j >= 0, i < size, j < size else { return -1 }
        return Int(section[j * size + i])
    }

    func isClear(_ r: WRect, y: Float) -> Bool {
        guard let (i0, i1, j0, j1) = range(r) else { return false }
        for j in j0...j1 {
            for i in i0...i1 {
                let k = j * size + i
                let c = cell[k]
                if c == 1 && allowRoad { } else if c != 0 { return false }
                if current >= 0 && Int(section[k]) != current { return false }
            }
        }
        // Not on a slope a piece would float off or sink into.
        let (lo, hi) = b.groundRange(r.x0, r.x1, r.z0, r.z1)
        return hi - lo < 0.9
    }

    func claim(_ r: WRect, y: Float) { mark(r, 4) }

    /// A placer on the ground at (x, z), facing `turn`, on this space.
    func placer(_ x: Float, _ z: Float, turn: Int, ctx: DecorContext? = nil) -> Placer {
        Placer(b, origin: float3(x, b.terrain.height(x, z), z), facing: turn, area: self, interior: false, ctx: ctx)
    }

    /// The kind of ground at a point (road, sidewalk, grass, plaza...).
    func cover(_ x: Float, _ z: Float) -> GroundType { b.city.groundType(x, z) }
}

// MARK: the pass

/// What a section gets to decorate with: its buildings, its ground, and counts against its budget.
final class DecorContext {
    let b: CityBuilder
    let space: DecorSpace
    let section: Int
    let buildings: [BuildingRecord]
    var rng: SplitMix
    var boxesAdded = 0
    var propsAdded = 0
    var lootAdded = 0
    /// Soft limits a section should stay under; `--decor-check` reports against them.
    static let boxBudget = 110_000
    /// Props are instanced models with levels of detail, drawn only within their range (`PropField`): a sofa costs a
    /// few hundred triangles past 40 m and nothing past 60 m indoors. The scanned furniture made most rooms' pieces
    /// props, so a furnished section now has three to six thousand.
    static let propBudget = 8_000
    let lootBudget = 120
    /// Spots worth a picture: `--section-shots` looks at these (set with `showcase`).
    var showcases: [(eye: float3, target: float3, label: String)] = []

    init(b: CityBuilder, space: DecorSpace, section: Int, buildings: [BuildingRecord]) {
        self.b = b
        self.space = space
        self.section = section
        self.buildings = buildings
        rng = SplitMix(0xDEC0_0000 &+ UInt64(section) &* 7919)
    }

    /// The section's own ground, with what's free on it.
    var bounds: WRect { DecorSections.bounds[section] }
    /// How far this section's place was moved from where Austin has it (zero on Austin): add it to Austin's coordinates.
    var shift: float2 { DecorSections.shift(section) }
    func inSection(_ x: Float, _ z: Float) -> Bool { space.sectionAt(x, z) == section }
    func ground(_ x: Float, _ z: Float) -> Float { b.terrain.height(x, z) }

    /// An outdoor placer on this section's ground.
    func outdoors(_ x: Float, _ z: Float, turn: Int) -> Placer { space.placer(x, z, turn: turn, ctx: self) }

    /// A placer for a room of a building, against a wall or at a point. Use these rather than making Placers.
    func placer(_ room: DecorRoom, wall: DecorRoom.Wall, at t: Float) -> Placer { room.placer(b, wall: wall, at: t, ctx: self) }
    func placer(_ room: DecorRoom, u: Float, v: Float, turn: Int = 0) -> Placer { room.placer(b, u: u, v: v, turn: turn, ctx: self) }
    func placer(_ roof: DecorRoof, u: Float, v: Float, turn: Int = 0) -> Placer { roof.placer(b, u: u, v: v, turn: turn, ctx: self) }

    /// Note somewhere worth looking at in `--section-shots`.
    func showcase(_ eye: float3, looking target: float3, _ label: String) {
        if showcases.count < 24 { showcases.append((eye, target, label)) }
    }

    /// The plain furniture a building had, for one that isn't decorated another way.
    func plainFurniture(_ r: BuildingRecord) {
        DecorPass.plain(r, b)
        r.furnished = true
    }
}

enum DecorPass {
    /// Set by the tools: decorate without these sections (`--decor-check` compares with and without).
    static var skipAll = ProcessInfo.processInfo.environment["SLIPSTREAM_NODECOR"] != nil
    /// What each section did, for the tools.
    static var report: [DecorContext] = []
    /// Every building, for the tools.
    static var records: [BuildingRecord] = []
    /// The city's boxes the sections and the art pass added (for tools that ask what's decoration).
    static var decorBoxes: Range<Int> = 0..<0

    /// Furnishes and decorates the whole city. Runs after every building is up, before the forests fill what's left.
    static func run(_ b: CityBuilder) {
        let t0 = Date()
        report = []
        records = b.records
        for r in b.records { r.section = DecorSections.index(r.center.x, r.center.y) }
        let firstDecorBox = b.city.boxes.count
        if !skipAll {
            let space = DecorSpace(b)
            for (i, section) in DecorSections.all.enumerated() {
                space.current = i
                space.allowRoad = false
                let ctx = DecorContext(b: b, space: space, section: i, buildings: b.records.filter { $0.section == i })
                section.decorate(ctx)
                report.append(ctx)
            }
            space.current = -1
            if ProcessInfo.processInfo.environment["SLIPSTREAM_FURNISH_ALL"] != nil { furnishEverything(b, space) }
            DecorArt.run(b, space: space, firstDecorBox: firstDecorBox)
        }
        decorBoxes = firstDecorBox..<b.city.boxes.count
        var plain = 0
        for r in b.records where !r.furnished {
            DecorPass.plain(r, b)
            plain += 1
        }
        b.city.interiors = Interiors(records: b.records, goods: b.goods, city: b.city)
        print(String(format: "decor: %d buildings, %d left plain, %d boxes and %d props added by sections, in %.2f s",
                     b.records.count, plain, report.reduce(0) { $0 + $1.boxesAdded }, report.reduce(0) { $0 + $1.propsAdded },
                     Date().timeIntervalSince(t0)))
    }

    /// A stress test (`SLIPSTREAM_FURNISH_ALL=1`): every room of every building not yet furnished gets its kit's
    /// furniture, every open roof and every house's yard are dressed. For measuring what a fully dressed city costs.
    static func furnishEverything(_ b: CityBuilder, _ space: DecorSpace) {
        let before = b.city.boxes.count
        for i in DecorSections.all.indices {
            space.current = i
            let ctx = DecorContext(b: b, space: space, section: i, buildings: b.records.filter { $0.section == i && !$0.furnished })
            for r in ctx.buildings {
                for room in r.allRooms {
                    switch r.purpose {
                    case .house, .apartment: KitHome.furnishHome(room, ctx)
                    case .office: KitOffice.furnishOpenOffice(room, ctx)
                    case .shop: _ = KitShop.furnishGeneralStore(room, ctx)
                    case .warehouse: KitIndustrial.furnishWarehouse(room, ctx)
                    case .civic: KitCivic.furnishLobby(room, ctx)
                    }
                }
                if r.hasFlatRoofAccess, let roof = DecorRoof(record: r) { KitRooftop.dressRoof(roof, ctx) }
                if r.purpose == .house { _ = KitYard.dressHouseYard(ctx, house: r) }
                r.furnished = true
            }
        }
        space.current = -1
        print("decor: furnish-all stress test added \(b.city.boxes.count - before) boxes")
    }

    /// The furniture every building had before decorating: plain blocks to hide behind.
    static func plain(_ r: BuildingRecord, _ b: CityBuilder) {
        let flags = CityBox.solid | CityBox.detail | CityBox.interior
        for f in r.floors {
            for l in f.legacy {
                let w = r.worldRect(l.rect)
                b.box(w.x0, w.x1, w.z0, w.z1, f.y, f.y + l.height, l.metal ? .metal : .wood, tint: l.metal ? CityTint.lightConcrete : 0, flags: flags)
            }
        }
    }
}
