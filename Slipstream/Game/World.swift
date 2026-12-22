import Foundation
import simd

enum Mat: Int, CaseIterable {
    case ground, pavers, plaster, white, sandstone, concrete, floor, iron, metal, roof, wood, brick
    case cobble, ashlar, flagstone, dressed, shade, lawn, limewash, linen
    case sootbrick, steel, wagon, cinder
    /// The floor of a wood: fallen leaves and needles.
    case forest
    /// The stones of a dry stream bed.
    case gravel
    /// Bare trodden earth: a forest track, a yard.
    case dirt

    var file: String {
        switch self {
        case .sootbrick: return "map_sootbrick"
        case .forest: return "forest"
        case .gravel: return "gravel"
        case .dirt: return "dirt"
        case .steel: return "steel"
        case .wagon: return "wagon"
        case .cinder: return "cinder"
        case .cobble: return "cobble"
        case .ashlar: return "ashlar"
        case .flagstone: return "flagstone"
        case .dressed: return "dressed"
        case .shade: return "shade"
        case .limewash: return "map_limewash"
        case .linen: return "linen"
        case .lawn: return "lawn"
        case .ground: return "ground"
        case .pavers: return "pavers"
        case .plaster: return "map_plaster"
        case .white: return "map_limewash"
        case .sandstone: return "map_sandstone"
        case .concrete: return "map_concrete"
        case .floor: return "floor"
        case .iron: return "iron"
        case .metal: return "metal"
        case .roof: return "roof"
        case .wood: return "wood"
        case .brick: return "map_brick"
        }
    }

    /// Metres covered by one repeat of the texture.
    var uvScale: Float {
        switch self {
        case .sootbrick, .brick: return 2.4384
        case .forest: return 3.2
        case .gravel: return 3
        case .dirt: return 3.6
        case .steel: return 2.4
        case .wagon: return 2.2
        case .cinder: return 3
        case .cobble: return 2.4
        case .ashlar: return 2.4
        case .flagstone: return 3.5
        case .dressed: return 3
        case .shade: return 2
        case .limewash, .white: return 3.2
        case .linen: return 1
        case .lawn: return 5
        case .ground: return 4
        case .pavers: return 3
        case .plaster, .concrete: return 4.8
        case .sandstone: return 4
        case .floor: return 3
        case .iron: return 2.5
        case .metal: return 2
        case .roof: return 3
        case .wood: return 2.5
        }
    }

    var isMetal: Bool { self == .iron || self == .metal || self == .steel || self == .wagon }
}

/// Why something drawn may be walked through. What is drawn collides, unless it is one of these: a case forgotten
/// becomes something to bump into, never a hole. `--leak-report` lists what is walked through for each reason.
enum WalkThrough: UInt8 {
    /// Leaves, grass, reeds: seen, not bumped into.
    case foliage = 1
    /// Paint, posters, signs and rugs: a skin on what is under it.
    case decal
    /// The surface of water: swum through.
    case water
    /// What hangs in an open doorway or across a gap made to be walked through (a bead curtain, a door standing open).
    case doorway
    /// Low small clutter that would only snag a stride: leaves on the ground, a bottle.
    case clutter
    /// The glass of a window that can be climbed through.
    case window
    /// A zipline's cable or a wire strung overhead: ridden or passed under, never bumped into.
    case cable

    var reason: String {
        switch self {
        case .foliage: return "foliage"
        case .decal: return "decal"
        case .water: return "water"
        case .doorway: return "doorway"
        case .clutter: return "clutter"
        case .window: return "window"
        case .cable: return "cable"
        }
    }
}

struct MapBox {
    var box: AABB
    var mat: Mat
    var solid: Bool
    var skipBottom = true
    /// How high the ground it was built on is: its underside is not drawn if it rests there. Zero on a flat map,
    /// the pad's height for something built on a hill.
    var floor: Float = 0
    var walk: WalkThrough?
}

struct PropPlacement {
    var name: String
    var position: float3
    var yaw: Float
    var scale: Float
    /// Why it may be walked through, when it may: otherwise it collides as its shape.
    var walk: WalkThrough?
    var solid: Bool { walk == nil }
}

struct StencilPlacement {
    var text: String
    var center: float3
    var normal: float3
    var up: float3
    var height: Float
    var color: float4
}

struct Lamp {
    var position: float3
    var color: float3
    var radius: Float
}

struct RayHit {
    var t: Float
    var position: float3
    var normal: float3
    var isMetal: Bool
    /// One of Mech Royale's hex walls (`World.fence`).
    var fence = false
    /// One of the city's doors (`DoorField`), and which leaf of it (-1 its frame).
    var door: Int32 = -1
    var leaf = -1
}

/// A solid that isn't an axis-aligned box: an outline seen from above, convex, standing straight up from `y0` to `y1`.
/// A prop is a stack of these fitted to its model (`PropCollider`): a barrel is round, a turned crate turned, and the
/// sloping sides of a road barrier step in from layer to layer.
struct Prism {
    /// Corners of the outline in x and z, counter-clockwise (positive area as `x0 * z1 - x1 * z0` summed).
    let points: [float2]
    /// The outward normal of each edge, edge `i` running from `points[i]` to the next.
    let normals: [float2]
    let y0: Float, y1: Float
    let bounds: AABB

    init(points outline: [float2], y0: Float, y1: Float) {
        var area: Float = 0
        for i in outline.indices {
            let p = outline[i], q = outline[(i + 1) % outline.count]
            area += p.x * q.y - q.x * p.y
        }
        let p = area < 0 ? Array(outline.reversed()) : outline
        points = p
        normals = p.indices.map { i in
            let d = p[(i + 1) % p.count] - p[i]
            return normalize(float2(d.y, -d.x))
        }
        self.y0 = y0
        self.y1 = y1
        let lo = p.reduce(float2(repeating: .greatestFiniteMagnitude)) { simd_min($0, $1) }
        let hi = p.reduce(float2(repeating: -.greatestFiniteMagnitude)) { simd_max($0, $1) }
        bounds = AABB(min: float3(lo.x, y0, lo.y), max: float3(hi.x, y1, hi.y))
    }

    /// Where a ray first meets it, within `maxT`, and the face it meets. Starting inside counts as meeting it at once.
    func raycast(origin o: float3, dir d: float3, maxT: Float) -> (t: Float, normal: float3)? {
        var enter: Float = 0, exit = maxT
        var normal = float3(0, 1, 0)
        if abs(d.y) < 1e-8 {
            if o.y < y0 || o.y > y1 { return nil }
        } else {
            var a = (y0 - o.y) / d.y, b = (y1 - o.y) / d.y
            var n = float3(0, -1, 0)
            if a > b {
                swap(&a, &b)
                n = float3(0, 1, 0)
            }
            if a > enter {
                enter = a
                normal = n
            }
            exit = Swift.min(exit, b)
        }
        for i in points.indices {
            let n = normals[i]
            let toward = n.x * d.x + n.y * d.z
            let room = n.x * (points[i].x - o.x) + n.y * (points[i].y - o.z)
            if abs(toward) < 1e-9 {
                if room < 0 { return nil }
                continue
            }
            let t = room / toward
            if toward < 0 {
                if t > enter {
                    enter = t
                    normal = float3(n.x, 0, n.y)
                }
            } else {
                exit = Swift.min(exit, t)
            }
            if enter > exit { return nil }
        }
        return (enter, normal)
    }

    /// Whether a rectangle in x and z overlaps the outline, touching not counting.
    func footprintOverlaps(x0: Float, x1: Float, z0: Float, z1: Float) -> Bool {
        guard bounds.max.x > x0 && bounds.min.x < x1 && bounds.max.z > z0 && bounds.min.z < z1 else { return false }
        for i in points.indices {
            let n = normals[i]
            // The rectangle's corner furthest in against this edge: if even that is outside, they're apart.
            let cx = n.x > 0 ? x0 : x1, cz = n.y > 0 ? z0 : z1
            if n.x * (cx - points[i].x) + n.y * (cz - points[i].y) >= 0 { return false }
        }
        return true
    }

    func overlaps(_ b: AABB) -> Bool {
        b.max.y > y0 && b.min.y < y1 && footprintOverlaps(x0: b.min.x, x1: b.max.x, z0: b.min.z, z1: b.max.z)
    }

    /// Where it starts and ends along x (`axis` 0) or z (2) within the band from `lo` to `hi` on the other horizontal
    /// axis, or nil when it's outside the band.
    func extent(along axis: Int, from lo: Float, to hi: Float) -> (Float, Float)? {
        func u(_ p: float2) -> Float { axis == 0 ? p.x : p.y }
        func v(_ p: float2) -> Float { axis == 0 ? p.y : p.x }
        var mn = Float.greatestFiniteMagnitude, mx = -Float.greatestFiniteMagnitude
        for i in points.indices {
            let p = points[i], q = points[(i + 1) % points.count]
            let vp = v(p), vq = v(q)
            if vp > lo && vp < hi {
                mn = Swift.min(mn, u(p))
                mx = Swift.max(mx, u(p))
            }
            for edge in [lo, hi] where (vp - edge) * (vq - edge) < 0 {
                let at = u(p) + (u(q) - u(p)) * (edge - vp) / (vq - vp)
                mn = Swift.min(mn, at)
                mx = Swift.max(mx, at)
            }
        }
        return mn <= mx ? (mn, mx) : nil
    }
}

/// Static collision + spatial queries: axis-aligned boxes for the buildings, prisms fitted to the props, and on a
/// map that has it, ground that rises and falls (`Terrain`).
final class World {
    private(set) var solids: [AABB] = []
    private(set) var solidMetal: [Bool] = []
    /// What each solid is part of (`SolidTag`): a hole blown in a wall cuts only the wall's own.
    private(set) var solidTags: [UInt8] = []
    private(set) var prisms: [Prism] = []
    private(set) var prismMetal: [Bool] = []
    /// Each prop's prisms lie together in `prisms`, and this is the box round them all: a ray or a soldier that misses
    /// it misses the whole prop.
    private(set) var props: [(box: AABB, range: Range<Int>)] = []
    /// Soldiers leaving this have fallen out of the map (checked by the automated tests).
    var bounds = AABB(min: float3(-200, -2, -200), max: float3(200, 40, 200))
    /// The top of the tallest building, once it has been asked for (`SkyDrop.swift`).
    var skyline: Float?
    /// The edge of a map that isn't a battle royale: soldiers can't cross it, though bullets and sight do. It stands
    /// all the way up, so climbing a roof or an outer wall never takes anyone off the map, and it is no wall to kick
    /// off, climb or pull up over (`Movement`). Only x and z count.
    var keepIn: AABB?
    /// Walls that are no part of the city: Mech Royale's between its hexes (`HexRoyale.swift`). Where a ray first meets
    /// one, if it does within `maxT`, and the face it meets. They stop shots, sight and blasts like any wall; soldiers
    /// and mechs are kept in by `Game.hexKeep`.
    var fence: ((float3, float3, Float) -> (t: Float, normal: float3)?)?

    /// A fence wall nearer than `maxT` along a ray, as a hit.
    @inline(__always) private func fenceHit(_ origin: float3, _ dir: float3, _ maxT: Float) -> RayHit? {
        guard let f = fence, let h = f(origin, dir, maxT) else { return nil }
        return RayHit(t: h.t, position: origin + dir * h.t, normal: h.normal, isMetal: false, fence: true)
    }

    /// Whether a soldier's box at a spot lies within the map's edge.
    func withinEdge(_ box: AABB) -> Bool {
        guard let k = keepIn else { return true }
        return box.min.x >= k.min.x - 0.01 && box.max.x <= k.max.x + 0.01 && box.min.z >= k.min.z - 0.01 && box.max.z <= k.max.z + 0.01
    }

    /// Hills, on a map that has them. Without it the ground is level at zero.
    var terrain: Terrain?
    /// Movement features the big map places: cables to ride and pads that launch soldiers into the sky.
    var ziplines: [Zipline] = []
    /// Whether a zipline is still up: not one from a roof that has come down (`Zipline.part`).
    @inline(__always) func ziplineUp(_ z: Zipline) -> Bool { z.part == 0 || !damage.current.down.has(box: z.part) }
    var jumpTowers: [JumpTower] = []
    /// The leaves of the trees: seen through by nobody, though bullets pass (`Foliage`).
    var foliage = Foliage()
    /// Smoke grenades' clouds, which nobody sees through (`Smoke.swift`, `canSee`).
    var smoke = SmokeField()
    /// Lakes and rivers: deep water is swum, not walked.
    var water: [WaterBody] = []
    func waterLevel(_ x: Float, _ z: Float) -> Float? {
        guard let w = water.first(where: { $0.contains(x, z) }) else { return nil }
        return w.surface?(x, z) ?? w.level
    }

    /// Which solids are near where: the map cut into squares, each with the solids whose footprint touches it. A ray
    /// or a soldier looks only at the squares it passes through, so a forest of tree trunks costs no more than a yard.
    private struct Grid {
        static let size: Float = 8
        var minX: Float = 0, minZ: Float = 0
        var nx = 0, nz = 0
        var cells: [[Int32]] = []

        @inline(__always) func column(_ x: Float) -> Int { Swift.min(Swift.max(Int(((x - minX) / Grid.size).rounded(.down)), 0), nx - 1) }
        @inline(__always) func row(_ z: Float) -> Int { Swift.min(Swift.max(Int(((z - minZ) / Grid.size).rounded(.down)), 0), nz - 1) }
    }
    private var grid = Grid()
    private var gridStale = true
    private let gridLock = NSLock()

    /// Things placed on the map for a match that bullets must meet as well as people (the buy stations): each a box
    /// round it and the prisms it is made of, which are also its collision (`addProp`). The shot scene, built from the
    /// map alone, doesn't have them.
    private(set) var shotProps: [(box: AABB, prisms: [Prism])] = []
    /// The buy stations, once placed on this map: they go in the same places every match, and are only added once.
    var buyStations: [BuyStation]?

    /// A thing placed on the map that people and bullets meet: its collision, and its shape for shots. Returns where they
    /// are kept (in `props` and `shotProps`), for `replaceShotProp`.
    @discardableResult
    func addShotProp(_ pieces: [Prism], metal: Bool = true) -> (group: Int, shot: Int) {
        guard let first = pieces.first else { return (-1, -1) }
        let group = props.count
        addProp(pieces, metal: metal)
        let box = pieces.dropFirst().reduce(first.bounds) { AABB(min: simd_min($0.min, $1.bounds.min), max: simd_max($0.max, $1.bounds.max)) }
        shotProps.append((box, pieces))
        return (group, shotProps.count - 1)
    }

    /// A thing placed for the match that is walked into and moves (a barrel knocked about): its collision alone (bullets
    /// meet it as a `ShotMesh`). Returns where it is kept in `props`, for `moveProp`.
    func addMovingProp(_ pieces: [Prism], metal: Bool = true) -> Int {
        let group = props.count
        addProp(pieces, metal: metal)
        return group
    }

    /// Moves a thing placed for the match: the same number of pieces, somewhere else.
    func moveProp(_ g: Int, to pieces: [Prism]) {
        guard g >= 0, g < props.count, let first = pieces.first, pieces.count == props[g].range.count else { return }
        for (k, i) in props[g].range.enumerated() { prisms[i] = pieces[k] }
        props[g].box = pieces.dropFirst().reduce(first.bounds) { AABB(min: simd_min($0.min, $1.bounds.min), max: simd_max($0.max, $1.bounds.max)) }
    }

    /// Things placed for the match that bullets meet as their own triangles, wherever they are moved (the barrels:
    /// `Barrels.swift`). The shot scene, built from the map alone, has them taken out (`CityDamage.gone`).
    private(set) var shotMeshes: [ShotMesh] = []

    func addShotMesh(_ mesh: ShotMesh) -> Int {
        shotMeshes.append(mesh)
        return shotMeshes.count - 1
    }

    /// One of them moved, given new triangles (dented), or taken away (`on` false: a barrel gone up).
    func updateShotMesh(_ i: Int, _ change: (inout ShotMesh) -> Void) {
        guard shotMeshes.indices.contains(i) else { return }
        change(&shotMeshes[i])
    }

    /// Where a ray first meets one of them.
    func castShotMeshes(origin: float3, dir: float3, maxT: Float) -> RayHit? {
        var hit: RayHit?
        let inv = float3(1 / (abs(dir.x) < 1e-7 ? 1e-7 : dir.x), 1 / (abs(dir.y) < 1e-7 ? 1e-7 : dir.y), 1 / (abs(dir.z) < 1e-7 ? 1e-7 : dir.z))
        for m in shotMeshes where m.on && m.box.raycast(origin: origin, invDir: inv, maxT: hit?.t ?? maxT) != nil {
            if let h = m.cast(origin: origin, dir: dir, maxT: hit?.t ?? maxT) {
                hit = RayHit(t: h.t, position: origin + dir * h.t, normal: h.normal, isMetal: m.metal)
            }
        }
        return hit
    }

    /// Moves a thing placed for the match (a shoved barrel): the same number of pieces, somewhere else.
    func replaceShotProp(_ shot: Int, group g: Int, with pieces: [Prism]) {
        guard g >= 0, g < props.count, shot >= 0, shot < shotProps.count, let first = pieces.first, pieces.count == props[g].range.count else { return }
        for (k, i) in props[g].range.enumerated() { prisms[i] = pieces[k] }
        let box = pieces.dropFirst().reduce(first.bounds) { AABB(min: simd_min($0.min, $1.bounds.min), max: simd_max($0.max, $1.bounds.max)) }
        props[g].box = box
        shotProps[shot] = (box, pieces)
    }

    /// What a solid is part of, settled once the city's structure is known (`CityModel.addCollision`).
    func retag(_ i: Int, _ tag: UInt8) { solidTags[i] = tag }

    func addSolid(_ b: AABB, metal: Bool = false, tag: UInt8 = SolidTag.other) {
        solids.append(b)
        solidMetal.append(metal)
        solidTags.append(tag)
        gridStale = true
    }

    /// A prop's collision: the prisms fitted to its model (`PropCollider`).
    func addProp(_ pieces: [Prism], metal: Bool = false) {
        guard let first = pieces.first else { return }
        let start = prisms.count
        var box = first.bounds
        for p in pieces {
            prisms.append(p)
            prismMetal.append(metal)
            box = AABB(min: simd_min(box.min, p.bounds.min), max: simd_max(box.max, p.bounds.max))
        }
        props.append((box, start..<prisms.count))
    }

    /// Props taken away (a red barrel blown up), as they were, by their place in `props`.
    private var removedProps: [Int: (box: AABB, prisms: [Prism])] = [:]

    /// Takes away the collision of every prop that sits inside `box` (give or take a little), but those in `except`: its
    /// prisms buried far under the map, where nothing meets them. `restoreProps` puts them back, unless `remember` is off
    /// (gone for good: a shoved barrel's own collision moves with it instead).
    func removeProps(inside box: AABB, remember: Bool = true, except: Set<Int> = []) {
        let lo = box.min - 0.2, hi = box.max + 0.2
        for g in props.indices where removedProps[g] == nil && !except.contains(g) {
            let b = props[g].box
            guard b.min.x >= lo.x, b.min.y >= lo.y, b.min.z >= lo.z, b.max.x <= hi.x, b.max.y <= hi.y, b.max.z <= hi.z else { continue }
            if remember { removedProps[g] = (b, props[g].range.map { prisms[$0] }) }
            for i in props[g].range { prisms[i] = Prism(points: prisms[i].points, y0: -1e5, y1: -1e5 + 0.01) }
            props[g].box = World.buried(b)
        }
    }

    /// Every prop `removeProps` took away, back as it was built.
    func restoreProps() {
        for (g, old) in removedProps {
            for (k, i) in props[g].range.enumerated() { prisms[i] = old.prisms[k] }
            props[g].box = old.box
        }
        removedProps.removeAll()
    }

    /// The prisms of each prop whose box passes `test`.
    @inline(__always) func eachPrism(where test: (AABB) -> Bool, _ body: (Int) -> Void) {
        for g in props where test(g.box) {
            for i in g.range { body(i) }
        }
    }

    /// Takes away every solid added after the first `count`: for tests that build something and clear it after.
    func removeSolids(keepingFirst count: Int) {
        solids.removeSubrange(count...)
        solidMetal.removeSubrange(count...)
        solidTags.removeSubrange(count...)
        gridStale = true
    }

    // MARK: damage

    /// What has been destroyed (holes in walls, wrecked cars): what bullets and the renderer look at as well as this.
    let damage = CityDamage()
    /// The city's doors: nothing but rays meets them (`GameDoors.swift`).
    var doors: DoorField?
    /// The glass in a city's windows, solid to bodies while it is whole (`Glass.swift`).
    var glass: GlassField?
    /// Each solid damage has changed, as it was, and how many there were before any was added.
    private var carvedFrom: [Int: AABB] = [:]
    private var carveBase: Int?
    /// The grid squares each solid added by damage went in, to take it out again.
    private var carvedCells: [Int: [Int]] = [:]
    /// For each solid added by splitting another (`carveSolid`), the solid as built it came from; and each solid as
    /// built, the pieces it was split into.
    private var rootOf: [Int: Int] = [:]
    private var piecesOf: [Int: [Int]] = [:]

    /// Somewhere nothing is: a solid taken away entirely becomes this, far under the map, in the same squares.
    private static func buried(_ b: AABB) -> AABB {
        let c = b.center
        return AABB(min: float3(c.x, -1e5, c.z), max: float3(c.x, -1e5, c.z))
    }

    /// Replaces solid `i` with `pieces`, each inside it (none at all takes it away): the first in its place, the rest
    /// added. Remembered, so `undoDamage` puts the world back as it was built.
    func carveSolid(_ i: Int, into pieces: [AABB]) {
        if carveBase == nil { carveBase = solids.count }
        if i < carveBase!, carvedFrom[i] == nil { carvedFrom[i] = solids[i] }
        let old = solids[i]
        // Each piece is inside the old box, so the squares it was filed in still cover the first; the rest go in too.
        solids[i] = pieces.first ?? World.buried(old)
        guard pieces.count > 1 else { return }
        let metal = solidMetal[i], tag = solidTags[i]
        let root = i < carveBase! ? i : (rootOf[i] ?? i)
        gridLock.lock()
        defer { gridLock.unlock() }
        for p in pieces.dropFirst() {
            let k = solids.count
            solids.append(p)
            solidMetal.append(metal)
            solidTags.append(tag)
            rootOf[k] = root
            piecesOf[root, default: []].append(k)
            guard !gridStale, grid.nx > 0 else { continue }
            var filed: [Int] = []
            for z in grid.row(p.min.z)...grid.row(p.max.z) {
                for x in grid.column(p.min.x)...grid.column(p.max.x) {
                    grid.cells[z * grid.nx + x].append(Int32(k))
                    filed.append(z * grid.nx + x)
                }
            }
            carvedCells[k] = filed
        }
    }

    /// Changes solid `i` to a box inside it (a car flattened into a wreck), remembered as `carveSolid` is.
    func shrinkSolid(_ i: Int, to b: AABB) { carveSolid(i, into: [b]) }

    /// Adds solids made by damage (a heap of rubble), filed in the grid as they come rather than building it again,
    /// and taken away again by `undoDamage`. Returns their places.
    @discardableResult
    func addDamageSolids(_ boxes: [AABB], metal: Bool = false, tag: UInt8) -> [Int] {
        guard !boxes.isEmpty else { return [] }
        if carveBase == nil { carveBase = solids.count }
        gridLock.lock()
        defer { gridLock.unlock() }
        var out: [Int] = []
        for p in boxes {
            let k = solids.count
            solids.append(p)
            solidMetal.append(metal)
            solidTags.append(tag)
            out.append(k)
            guard !gridStale, grid.nx > 0 else { continue }
            var filed: [Int] = []
            for z in grid.row(p.min.z)...grid.row(p.max.z) {
                for x in grid.column(p.min.x)...grid.column(p.max.x) {
                    grid.cells[z * grid.nx + x].append(Int32(k))
                    filed.append(z * grid.nx + x)
                }
            }
            carvedCells[k] = filed
        }
        return out
    }

    /// Takes away every solid of the given kinds that lies inside `box` (give or take `slack`), as `carveSolid` does,
    /// and returns how many. What a part of a building that has come down leaves behind: nothing.
    @discardableResult
    func removeSolids(inside box: AABB, tags: Set<UInt8>, slack: Float = 0.015, where keep: ((AABB) -> Bool)? = nil) -> Int {
        var found: [Int] = []
        var seen = Set<Int>()
        eachSolidIndex(x0: box.min.x, x1: box.max.x, z0: box.min.z, z1: box.max.z) { i in
            guard seen.insert(i).inserted, tags.contains(solidTags[i]) else { return }
            let s = solids[i]
            guard s.min.y > -1e4, s.min.x >= box.min.x - slack, s.min.y >= box.min.y - slack, s.min.z >= box.min.z - slack,
                  s.max.x <= box.max.x + slack, s.max.y <= box.max.y + slack, s.max.z <= box.max.z + slack else { return }
            if let keep, keep(s) { return }
            found.append(i)
        }
        for i in found.sorted() { carveSolid(i, into: []) }
        return found.count
    }

    /// Takes away solid `i` as built, and every piece damage has split it into (`carveSolid`): what a part of a
    /// building that came down leaves behind. Returns how many were still there.
    @discardableResult
    func removeSolidAndPieces(_ i: Int) -> Int {
        guard i >= 0, i < solids.count else { return 0 }
        var n = 0
        for k in [i] + (piecesOf[i] ?? []) where k < solids.count && solids[k].min.y > -1e4 {
            carveSolid(k, into: [])
            n += 1
        }
        return n
    }

    /// Puts every solid damage changed back as it was built, and takes away what it added.
    func undoDamage() {
        guard let base = carveBase else { return }
        for (i, b) in carvedFrom where i < base { solids[i] = b }
        gridLock.lock()
        // Every added solid filed by hand (none went in a grid built since): take each out of its squares. Otherwise
        // the grid is built again when next used.
        if !gridStale && grid.nx > 0 && carvedCells.count == solids.count - base {
            for (k, filed) in carvedCells {
                for c in filed { grid.cells[c].removeAll { Int($0) == k } }
            }
        } else {
            gridStale = true
        }
        gridLock.unlock()
        if solids.count > base {
            solids.removeSubrange(base...)
            solidMetal.removeSubrange(base...)
            solidTags.removeSubrange(base...)
        }
        carvedFrom = [:]
        carvedCells = [:]
        rootOf = [:]
        piecesOf = [:]
        carveBase = nil
    }

    /// How many solids damage has changed or added (for tests and reports).
    var damagedSolids: (changed: Int, added: Int) { (carvedFrom.count, carveBase.map { solids.count - $0 } ?? 0) }

    /// The grid as it stands, rebuilt first if solids have come or gone. Safe from several threads at once.
    private func currentGrid() -> Grid {
        gridLock.lock()
        defer { gridLock.unlock() }
        if gridStale {
            grid = buildGrid()
            gridStale = false
        }
        return grid
    }

    private func buildGrid() -> Grid {
        var g = Grid()
        guard !solids.isEmpty else { return g }
        var lo = float2(repeating: .greatestFiniteMagnitude), hi = float2(repeating: -.greatestFiniteMagnitude)
        for s in solids {
            lo = simd_min(lo, float2(s.min.x, s.min.z))
            hi = simd_max(hi, float2(s.max.x, s.max.z))
        }
        // A ground slab reaching far past the map shouldn't make the grid as big: what's outside goes in the edge squares.
        lo = simd_max(lo, float2(bounds.min.x, bounds.min.z))
        hi = simd_min(hi, float2(bounds.max.x, bounds.max.z))
        g.minX = lo.x
        g.minZ = lo.y
        g.nx = Swift.max(1, Int(((hi.x - lo.x) / Grid.size).rounded(.up)))
        g.nz = Swift.max(1, Int(((hi.y - lo.y) / Grid.size).rounded(.up)))
        g.cells = Array(repeating: [], count: g.nx * g.nz)
        for (i, s) in solids.enumerated() {
            for z in g.row(s.min.z)...g.row(s.max.z) {
                for x in g.column(s.min.x)...g.column(s.max.x) { g.cells[z * g.nx + x].append(Int32(i)) }
            }
        }
        return g
    }

    /// Every solid that might touch a rectangle of the map, windows' whole glass with them. One lying across several squares may come up more than once.
    @inline(__always) func eachSolid(x0: Float, x1: Float, z0: Float, z1: Float, _ body: (AABB) -> Void) {
        let g = currentGrid()
        guard g.nx > 0 else { return }
        for z in g.row(z0)...g.row(z1) {
            for x in g.column(x0)...g.column(x1) {
                for i in g.cells[z * g.nx + x] { body(solids[Int(i)]) }
            }
        }
        glass?.eachWhole(x0: x0, x1: x1, z0: z0, z1: z1, body)
    }

    /// The index of every solid that might touch a rectangle of the map (into `solids`); one lying across several
    /// squares may come up more than once.
    @inline(__always) func eachSolidIndex(x0: Float, x1: Float, z0: Float, z1: Float, _ body: (Int) -> Void) {
        let g = currentGrid()
        guard g.nx > 0 else { return }
        for z in g.row(z0)...g.row(z1) {
            for x in g.column(x0)...g.column(x1) {
                for i in g.cells[z * g.nx + x] { body(Int(i)) }
            }
        }
    }

    /// Goes through the squares a ray crosses, nearest first, handing over each one's solids and how far along the
    /// ray it leaves that square. `visit` returns true to stop.
    @inline(__always) private func walk(_ g: Grid, origin o: float3, dir d: float3, maxT: Float, _ visit: ([Int32], Float) -> Bool) {
        guard g.nx > 0 else { return }
        let size = Grid.size
        let maxX = g.minX + Float(g.nx) * size, maxZ = g.minZ + Float(g.nz) * size
        var t0: Float = 0, t1 = maxT
        if abs(d.x) < 1e-9 {
            if o.x < g.minX || o.x > maxX { return }
        } else {
            let a = (g.minX - o.x) / d.x, b = (maxX - o.x) / d.x
            t0 = Swift.max(t0, Swift.min(a, b))
            t1 = Swift.min(t1, Swift.max(a, b))
        }
        if abs(d.z) < 1e-9 {
            if o.z < g.minZ || o.z > maxZ { return }
        } else {
            let a = (g.minZ - o.z) / d.z, b = (maxZ - o.z) / d.z
            t0 = Swift.max(t0, Swift.min(a, b))
            t1 = Swift.min(t1, Swift.max(a, b))
        }
        guard t0 <= t1 else { return }
        var ix = g.column(o.x + d.x * t0), iz = g.row(o.z + d.z * t0)
        let stepX = d.x > 0 ? 1 : -1, stepZ = d.z > 0 ? 1 : -1
        let far = Float.greatestFiniteMagnitude
        var nextX = abs(d.x) < 1e-9 ? far : (g.minX + Float(d.x > 0 ? ix + 1 : ix) * size - o.x) / d.x
        var nextZ = abs(d.z) < 1e-9 ? far : (g.minZ + Float(d.z > 0 ? iz + 1 : iz) * size - o.z) / d.z
        let everyX = abs(d.x) < 1e-9 ? far : size / abs(d.x), everyZ = abs(d.z) < 1e-9 ? far : size / abs(d.z)
        while true {
            let leave = Swift.min(nextX, nextZ)
            if visit(g.cells[iz * g.nx + ix], leave) || leave > t1 { return }
            if nextX < nextZ {
                ix += stepX
                nextX += everyX
                if ix < 0 || ix >= g.nx { return }
            } else {
                iz += stepZ
                nextZ += everyZ
                if iz < 0 || iz >= g.nz { return }
            }
        }
    }

    func raycast(origin: float3, dir: float3, maxT: Float) -> RayHit? {
        if fence != nil, let wall = fenceHit(origin, dir, maxT) {
            return raycastCity(origin: origin, dir: dir, maxT: wall.t) ?? wall
        }
        return raycastCity(origin: origin, dir: dir, maxT: maxT)
    }

    private func raycastCity(origin: float3, dir: float3, maxT: Float) -> RayHit? {
        var best = maxT
        var bestI = -1
        // The ground first: whatever else is hit has to be nearer than that.
        let ground = terrain?.raycast(origin: origin, dir: dir, maxT: maxT)
        if let g = ground { best = g.t }
        let inv = float3(1 / (abs(dir.x) < 1e-7 ? 1e-7 : dir.x),
                         1 / (abs(dir.y) < 1e-7 ? 1e-7 : dir.y),
                         1 / (abs(dir.z) < 1e-7 ? 1e-7 : dir.z))
        walk(currentGrid(), origin: origin, dir: dir, maxT: best) { cell, leave in
            for i in cell {
                if let t = solids[Int(i)].raycast(origin: origin, invDir: inv, maxT: best), t < best {
                    best = t
                    bestI = Int(i)
                }
            }
            // Hit before the ray leaves this square: nothing in a later square can be nearer.
            return best <= leave
        }
        var prismHit: (t: Float, normal: float3, metal: Bool)?
        eachPrism(where: { $0.raycast(origin: origin, invDir: inv, maxT: best) != nil }) { i in
            if let h = prisms[i].raycast(origin: origin, dir: dir, maxT: best), h.t < best {
                best = h.t
                prismHit = (h.t, h.normal, prismMetal[i])
            }
        }
        if let h = prismHit {
            return RayHit(t: h.t, position: origin + dir * h.t, normal: h.normal, isMetal: h.metal)
        }
        guard bestI >= 0 else {
            return ground.map { RayHit(t: $0.t, position: origin + dir * $0.t, normal: $0.normal, isMetal: false) }
        }
        let p = origin + dir * best
        let b = solids[bestI]
        // Which face is the hit point on?
        let d0 = abs(p - b.min), d1 = abs(p - b.max)
        var normal = float3(0, 1, 0)
        var m: Float = .greatestFiniteMagnitude
        for axis in 0..<3 {
            if d0[axis] < m { m = d0[axis]; normal = .zero; normal[axis] = -1 }
            if d1[axis] < m { m = d1[axis]; normal = .zero; normal[axis] = 1 }
        }
        return RayHit(t: best, position: p, normal: normal, isMetal: solidMetal[bestI])
    }

    /// What bullets meet once it is built: the world as drawn (`ShotScene`). Until then they meet the collision.
    var shots: ShotScene? {
        get {
            shotLock.lock()
            defer { shotLock.unlock() }
            return shotScene
        }
        set {
            shotLock.lock()
            shotScene = newValue
            shotLock.unlock()
        }
    }
    private var shotScene: ShotScene?
    private let shotLock = NSLock()

    /// Where a bullet fired along a ray first strikes the world: what is drawn there, or the ground. With `damage`, the
    /// buildings as they were then (a shot the shooter fired at a wall still standing on their screen: `GameCollapse`).
    func shotCast(origin: float3, dir: float3, maxT: Float, damage past: CityDamage.State? = nil) -> RayHit? {
        if fence != nil, let wall = fenceHit(origin, dir, maxT) {
            return shotCastDoors(origin: origin, dir: dir, maxT: wall.t, past: past) ?? wall
        }
        return shotCastDoors(origin: origin, dir: dir, maxT: maxT, past: past)
    }

    private func shotCastDoors(origin: float3, dir: float3, maxT: Float, past: CityDamage.State?) -> RayHit? {
        let hit = shotCastCity(origin: origin, dir: dir, maxT: maxT, past: past)
        guard let f = doors, let s = f.cast(origin: origin, dir: dir, maxT: hit?.t ?? maxT, world: self) else { return hit }
        return RayHit(t: s.t, position: origin + dir * s.t, normal: s.normal, isMetal: f.doors[Int(s.door)].style.metal, door: s.door, leaf: s.leaf)
    }

    private func shotCastCity(origin: float3, dir: float3, maxT: Float, past: CityDamage.State? = nil) -> RayHit? {
        guard let scene = shots else { return raycastCity(origin: origin, dir: dir, maxT: maxT) }
        let ground = terrain?.raycast(origin: origin, dir: dir, maxT: maxT)
        var hit: RayHit?
        // What is drawn, less what has been blown out of it.
        if let h = scene.cast(origin: origin, dir: dir, maxT: ground?.t ?? maxT, damage: past ?? damage.current) {
            hit = RayHit(t: h.t, position: origin + dir * h.t, normal: h.normal, isMetal: h.metal)
        } else if let g = ground {
            hit = RayHit(t: g.t, position: origin + dir * g.t, normal: g.normal, isMetal: false)
        }
        // What has been placed for the match, nearer than that.
        if !shotProps.isEmpty {
            let inv = float3(1 / (abs(dir.x) < 1e-7 ? 1e-7 : dir.x), 1 / (abs(dir.y) < 1e-7 ? 1e-7 : dir.y), 1 / (abs(dir.z) < 1e-7 ? 1e-7 : dir.z))
            for prop in shotProps where prop.box.raycast(origin: origin, invDir: inv, maxT: hit?.t ?? maxT) != nil {
                for p in prop.prisms {
                    if let h = p.raycast(origin: origin, dir: dir, maxT: hit?.t ?? maxT), h.t < (hit?.t ?? maxT) {
                        hit = RayHit(t: h.t, position: origin + dir * h.t, normal: h.normal, isMetal: true)
                    }
                }
            }
        }
        // The barrels, as drawn, dented and wherever they have got to.
        if !shotMeshes.isEmpty, let h = castShotMeshes(origin: origin, dir: dir, maxT: hit?.t ?? maxT) { hit = h }
        return hit
    }

    /// The prop a lamp is lit inside (its lantern), if any: its light ignores that prop's collision, and nothing else.
    func fixture(of l: Lamp) -> Int? {
        let q = l.position
        for (k, g) in props.enumerated() where q.x >= g.box.min.x && q.x <= g.box.max.x && q.y >= g.box.min.y && q.y <= g.box.max.y
            && q.z >= g.box.min.z && q.z <= g.box.max.z {
            if g.range.contains(where: { prisms[$0].y0 <= q.y && prisms[$0].y1 >= q.y && PropCollider.distance(float2(q.x, q.z), to: prisms[$0].points) == 0 }) {
                return k
            }
        }
        return nil
    }

    /// Whether a lamp's light reaches a point: nothing in the way but the lamp's own fixture (`fixture(of:)`).
    func lampReaches(_ p: float3, _ l: Lamp, fixture: Int?) -> Bool {
        collisionClear(p, l.position, skipping: fixture)
    }

    /// Nothing between two points, as the player sees it: nothing drawn, nothing a bullet fired from one at the other
    /// would strike (`shotCast`). Bots see by this, and blasts and flashes reach by it. The collision stands proud of
    /// the picture in places (a tree's trunk as the outline round it over a body's height, a prop wrapped in prisms) and
    /// leaves out trim close enough to a wall, so it was seen and shot through where nothing was drawn, and hid
    /// what was in plain sight. Until a big map's drawn scene is built, and with `skipping` (one prop's collision left
    /// out, a `props` index), the collision (`collisionClear`).
    func lineOfSight(_ a: float3, _ b: float3, skipping: Int? = nil) -> Bool {
        if skipping == nil && shots != nil {
            let d = b - a
            let l = length(d)
            if l < 1e-4 { return true }
            return shotCast(origin: a, dir: d / l, maxT: l) == nil
        }
        return collisionClear(a, b, skipping: skipping)
    }

    /// Nothing solid between two points, as the collision has it. `skipping` leaves out one prop's collision.
    func collisionClear(_ a: float3, _ b: float3, skipping: Int? = nil) -> Bool {
        let d = b - a
        let l = length(d)
        if l < 1e-4 { return true }
        let dir = d / l
        if let t = terrain, t.raycast(origin: a, dir: dir, maxT: l) != nil { return false }
        if fence != nil, fenceHit(a, dir, l) != nil { return false }
        let inv = float3(1 / (abs(dir.x) < 1e-7 ? 1e-7 : dir.x),
                         1 / (abs(dir.y) < 1e-7 ? 1e-7 : dir.y),
                         1 / (abs(dir.z) < 1e-7 ? 1e-7 : dir.z))
        var blocked = false
        walk(currentGrid(), origin: a, dir: dir, maxT: l) { cell, _ in
            for i in cell where solids[Int(i)].raycast(origin: a, invDir: inv, maxT: l) != nil {
                blocked = true
                return true
            }
            return false
        }
        if blocked { return false }
        for (k, g) in props.enumerated() where k != skipping && g.box.raycast(origin: a, invDir: inv, maxT: l) != nil {
            for i in g.range where prisms[i].raycast(origin: a, dir: dir, maxT: l) != nil { return false }
        }
        return true
    }

    func overlaps(_ box: AABB) -> Bool {
        if let t = terrain, t.overlaps(box) { return true }
        var hit = false
        eachSolid(x0: box.min.x, x1: box.max.x, z0: box.min.z, z1: box.max.z) { s in
            if !hit && s.overlaps(box) { hit = true }
        }
        if hit { return true }
        eachPrism(where: { !hit && $0.overlaps(box) }) { i in
            if !hit && prisms[i].overlaps(box) { hit = true }
        }
        return hit
    }

    /// Highest walkable surface under `p`, searching down from p.y.
    func groundHeight(at p: float3, radius: Float = 0.0) -> Float {
        var y: Float = terrain?.height(p.x, p.z) ?? 0
        eachSolid(x0: p.x - radius, x1: p.x + radius, z0: p.z - radius, z1: p.z + radius) { s in
            if p.x + radius > s.min.x && p.x - radius < s.max.x && p.z + radius > s.min.z && p.z - radius < s.max.z && s.max.y <= p.y + 0.01 {
                y = Swift.max(y, s.max.y)
            }
        }
        let reach = AABB(min: float3(p.x - radius, -.greatestFiniteMagnitude, p.z - radius), max: float3(p.x + radius, p.y + 0.01, p.z + radius))
        eachPrism(where: { $0.min.x <= reach.max.x && $0.max.x >= reach.min.x && $0.min.z <= reach.max.z && $0.max.z >= reach.min.z && $0.min.y <= reach.max.y }) { i in
            let s = prisms[i]
            if s.y1 <= p.y + 0.01 && s.y1 > y && s.footprintOverlaps(x0: p.x - radius, x1: p.x + radius, z0: p.z - radius, z1: p.z + radius) { y = s.y1 }
        }
        return y
    }

    /// Fraction of the sky reachable from a point, used to light props and soldiers.
    func skyVisibility(at p: float3, samples: [float3]) -> Float {
        var open: Float = 0
        for d in samples {
            if raycast(origin: p, dir: d, maxT: 40) == nil { open += 1 }
        }
        return open / Float(samples.count)
    }
}

/// What a solid is part of, so damage knows what it may take away (`World.solidTags`).
enum SolidTag {
    static let other: UInt8 = 0
    /// One of a city's boxes: walls, floors, trim.
    static let box: UInt8 = 1
    /// What the facades dress a city's walls with.
    static let facade: UInt8 = 2
    /// A city's prop, which is never part of a wall.
    static let prop: UInt8 = 3
    static let tree: UInt8 = 4
    static let beam: UInt8 = 5
    /// What a building that came down left: its heap of rubble (`CollapseHeap`).
    static let rubble: UInt8 = 6
    /// One of a city's boxes in a piece out in the open (a crate, a container, a boxcar: `StructurePieces.swift`). A mech
    /// neither stands on one nor is stopped by it: it smashes it (`smashPieces`), on the host, and on every Mac walks on
    /// as if it were already gone, so a joiner's mech is where the host's is before the news of it comes.
    static let piece: UInt8 = 7
}

/// Fibonacci-spiral directions over the upper hemisphere, cosine weighted.
func hemisphereSamples(_ count: Int) -> [float3] {
    (0..<count).map { i in
        let t = (Float(i) + 0.5) / Float(count)
        let y = sqrt(1 - t)
        let r = sqrt(t)
        let a = Float(i) * 2.399963
        return normalize(float3(r * cos(a), y, r * sin(a)))
    }
}

// MARK: solid unless walk-through

/// The collision near a piece of the map, gathered once to test many points against: boxes, prop prisms and hills.
struct Coverage {
    let boxes: [AABB]
    let prisms: [Prism]
    let terrain: Terrain?

    /// Everything within `margin` of `around` across, at any height, or only within `margin` of its heights when
    /// `level` (enough to say what covers it, not what it stands on).
    init(_ world: World, around b: AABB, margin: Float, level: Bool = false) {
        var boxes: [AABB] = []
        let y0 = level ? b.min.y - margin : -Float.greatestFiniteMagnitude, y1 = level ? b.max.y + margin : Float.greatestFiniteMagnitude
        world.eachSolidIndex(x0: b.min.x - margin, x1: b.max.x + margin, z0: b.min.z - margin, z1: b.max.z + margin) {
            let s = world.solids[$0]
            if s.max.y >= y0 && s.min.y <= y1 { boxes.append(s) }
        }
        var near: [Prism] = []
        let wide = AABB(min: b.min - float3(margin, 1000, margin), max: b.max + float3(margin, 1000, margin))
        world.eachPrism(where: { $0.overlaps(wide) }) { near.append(world.prisms[$0]) }
        self.boxes = boxes
        prisms = near
        terrain = world.terrain
    }

    /// The ground under a point: the highest top at or below `y`.
    func ground(_ x: Float, _ z: Float, below y: Float) -> Float {
        var g = terrain?.height(x, z) ?? 0
        for s in boxes where x > s.min.x && x < s.max.x && z > s.min.z && z < s.max.z && s.max.y <= y && s.max.y > g { g = s.max.y }
        for p in prisms where p.y1 <= y && p.y1 > g && PropCollider.distance(float2(x, z), to: p.points) == 0 { g = p.y1 }
        return g
    }

    /// Whether collision comes within `d` of a point (that far across, and that far up or down), or it is underground.
    func covered(_ q: float3, _ d: Float) -> Bool {
        if let t = terrain, q.y < t.height(q.x, q.z) { return true }
        for s in boxes {
            let dx = Swift.max(s.min.x - q.x, q.x - s.max.x, 0), dz = Swift.max(s.min.z - q.z, q.z - s.max.z, 0)
            let dy = Swift.max(s.min.y - q.y, q.y - s.max.y, 0)
            if dy <= d && dx * dx + dz * dz <= d * d { return true }
        }
        for p in prisms where q.y >= p.y0 - d && q.y <= p.y1 + d {
            if PropCollider.distance(float2(q.x, q.z), to: p.points) <= d { return true }
        }
        return false
    }
}

extension World {
    /// How far something drawn may stand proud of collision: a body sinks that far into it at most. `--leak-report`
    /// measures leaks against the same.
    static let skin: Float = 0.15
    /// How closely a drawn shape is looked over to say whether it is covered, and how near collision each point looked at
    /// must be: no point between them is then further than `skin`.
    static let lookStep: Float = 0.1
    static let lookReach: Float = skin - lookStep * 0.87

    /// What becomes of something drawn that nobody marked solid or walk-through (`World.settle`).
    enum Settled {
        /// Paint on a surface: a box no thicker than a few centimetres lying flat against something solid or the ground.
        case decal
        /// Nowhere further than `World.skin` from collision already there: adding it would change nothing.
        case covered
        /// Collides: as itself, or for a shape other than a box, as the boxes that fill it (`raster`).
        case solid([AABB])
    }

    /// Settles something drawn that nobody said was solid or walk-through. It is solid: a case forgotten becomes something
    /// to bump into, never a hole. But paint flat on a surface is a decal, and trim within reach of collision already
    /// there needn't be added. Read-only, so it can run on many threads at once once the grid is built.
    func settle(_ b: AABB, shape: CityShape = .box) -> Settled {
        let size = b.max - b.min
        let thin: Float = 0.05, flush: Float = 0.03
        let near = Coverage(self, around: b, margin: World.skin + 0.05, level: true)
        // Flat against a surface, across its thin side.
        for axis in 0..<3 where size[axis] <= thin {
            let u = (axis + 1) % 3, v = (axis + 2) % 3
            for s in near.boxes {
                guard Swift.min(s.max[u], b.max[u]) - Swift.max(s.min[u], b.min[u]) > 0,
                      Swift.min(s.max[v], b.max[v]) - Swift.max(s.min[v], b.min[v]) > 0 else { continue }
                if abs(s.max[axis] - b.min[axis]) <= flush || abs(s.min[axis] - b.max[axis]) <= flush { return .decal }
            }
            if axis == 1 {
                let c = b.center
                let ground = terrain?.height(c.x, c.z) ?? 0
                if abs(ground - b.min.y) <= flush + 0.02 { return .decal }
            }
        }
        // Covered: every point of it is within reach of collision.
        if World.covered(b, near, inside: { World.inside(b, shape, $0) }) { return .covered }
        return .solid(shape == .box ? [b] : World.raster(b) { World.inside(b, shape, $0) })
    }

    /// Whether a point is inside the shape a box is drawn as (`CityShape`).
    static func inside(_ b: AABB, _ shape: CityShape, _ p: float3) -> Bool {
        let s = simd_max(b.max - b.min, float3(repeating: 1e-6))
        let u = simd_clamp((p - b.min) / s, float3(repeating: 0), float3(repeating: 1))
        let x = u.x * 2 - 1, z = u.z * 2 - 1
        switch shape {
        case .box: return true
        case .cylinder: return x * x + z * z <= 1.0001
        case .dome: return x * x + u.y * u.y + z * z <= 1.0001
        case .cone: return (x * x + z * z).squareRoot() <= 1.0001 - u.y
        case .pyramid: return Swift.max(abs(x), abs(z)) <= 1.0001 - u.y
        case .gableX: return u.y <= 1.0001 - abs(z)
        case .gableZ: return u.y <= 1.0001 - abs(x)
        case .wedgePX: return u.y <= 0.1201 + 0.88 * u.x
        case .wedgeNX: return u.y <= 0.1201 + 0.88 * (1 - u.x)
        case .wedgePZ: return u.y <= 0.1201 + 0.88 * u.z
        case .wedgeNZ: return u.y <= 0.1201 + 0.88 * (1 - u.z)
        }
    }

}

extension World {
    /// Settles a drawn shape given by what is inside it (`inside`, within `bounds`) the way `settle` does a box: covered,
    /// or the boxes that fill it (`raster`).
    func settle(bounds b: AABB, inside: (float3) -> Bool) -> Settled {
        World.covered(b, Coverage(self, around: b, margin: World.skin + 0.05, level: true), inside: inside) ? .covered : .solid(World.raster(b, inside: inside))
    }

    /// Settles a drawn shape given as points on it and the boxes it collides as: covered when every point is within
    /// reach of collision already there.
    func settle(points: [float3], boxes: [AABB]) -> Settled {
        guard var b = boxes.first else { return .covered }
        // Nothing to look at: it collides.
        if points.isEmpty { return .solid(boxes) }
        for x in boxes { b = AABB(min: simd_min(b.min, x.min), max: simd_max(b.max, x.max)) }
        let near = Coverage(self, around: b, margin: World.skin + 0.05, level: true)
        return points.allSatisfy { near.covered($0, World.lookReach) } ? .covered : .solid(boxes)
    }

    /// Upright prisms as boxes: each cut into rows a little over a decimetre deep along z, each row as wide as the
    /// prism is anywhere in it (so a thin slat turned on the slant still collides; it overshoots by a few centimetres at
    /// most), rows alike joined.
    static func boxes(of prisms: [Prism]) -> [AABB] {
        var out: [AABB] = []
        for p in prisms {
            let b = p.bounds
            let n = Swift.max(1, Int(((b.max.z - b.min.z) / 0.12).rounded(.up)))
            let dz = (b.max.z - b.min.z) / Float(n)
            var run: AABB?
            for k in 0..<n {
                let z0 = b.min.z + Float(k) * dz, z1 = z0 + dz
                guard let (x0, x1) = p.extent(along: 0, from: z0 - 1e-4, to: z1 + 1e-4) else {
                    if let r = run { out.append(r) }
                    run = nil
                    continue
                }
                if var r = run, abs(r.min.x - x0) < 0.03, abs(r.max.x - x1) < 0.03 {
                    r.min.x = Swift.min(r.min.x, x0)
                    r.max.x = Swift.max(r.max.x, x1)
                    r.max.z = z1
                    run = r
                } else {
                    if let r = run { out.append(r) }
                    run = AABB(min: float3(x0, p.y0, z0), max: float3(x1, p.y1, z1))
                }
            }
            if let r = run { out.append(r) }
        }
        return out
    }

    /// Points on upright prisms, one to the decimetre: across each prism's outline and up it, its corners and middle
    /// included, so no part of it however thin is left out.
    static func points(on prisms: [Prism]) -> [float3] {
        var out: [float3] = []
        for p in prisms {
            let b = p.bounds
            let ys = stride(from: p.y0, through: p.y1, by: Swift.max(World.lookStep, (p.y1 - p.y0) / 40)).map { $0 } + [p.y1]
            var flat = p.points
            let c = p.points.reduce(float2.zero, +) / Float(Swift.max(p.points.count, 1))
            flat.append(c)
            let nx = Swift.max(1, Int(((b.max.x - b.min.x) / World.lookStep).rounded(.up))), nz = Swift.max(1, Int(((b.max.z - b.min.z) / World.lookStep).rounded(.up)))
            if nx * nz < 4000 {
                for i in 0...nx {
                    for k in 0...nz {
                        let q = float2(b.min.x + (b.max.x - b.min.x) * Float(i) / Float(nx), b.min.z + (b.max.z - b.min.z) * Float(k) / Float(nz))
                        if PropCollider.distance(q, to: p.points) == 0 { flat.append(q) }
                    }
                }
            }
            for y in ys { out += flat.map { float3($0.x, y, $0.y) } }
        }
        return out
    }

    /// Whether every point of a shape is within reach of collision: looked at every `skin` across, its edges and its
    /// middle included (a shape so small no point of the grid falls in it is looked at in the middle). Something too
    /// big to look over that closely isn't covered.
    static func covered(_ b: AABB, _ near: Coverage, inside: (float3) -> Bool) -> Bool {
        // Wholly within reach of one box (trim on a wall, a fitting on a cabinet): covered without looking further.
        let r = World.lookReach
        if near.boxes.contains(where: { s in
            b.min.x >= s.min.x - r && b.max.x <= s.max.x + r && b.min.y >= s.min.y - r && b.max.y <= s.max.y + r
                && b.min.z >= s.min.z - r && b.max.z <= s.max.z + r
        }) { return true }
        let step = World.lookStep
        func across(_ lo: Float, _ hi: Float) -> [Float] {
            let n = Swift.max(1, Int(((hi - lo) / step).rounded(.up)))
            return (0...n).map { lo + (hi - lo) * Float($0) / Float(n) } + [(lo + hi) * 0.5]
        }
        let xs = across(b.min.x, b.max.x), zs = across(b.min.z, b.max.z), ys = across(b.min.y, b.max.y)
        guard xs.count * zs.count * ys.count < 120_000 else { return false }
        var any = false
        for x in xs {
            for z in zs {
                for y in ys {
                    let q = float3(x, y, z)
                    guard inside(q) else { continue }
                    any = true
                    if !near.covered(q, World.lookReach) { return false }
                }
            }
        }
        return any || near.covered(b.center, World.lookReach)
    }

    /// Boxes filling a shape: cells a little over a decimetre across and 15 cm deep whose middles are inside it, joined
    /// along x into runs, then runs alike in neighbouring rows and layers into one box, each then reaching out half a
    /// cell across so that the shape's outside is inside them.
    static func raster(_ b: AABB, inside: (float3) -> Bool) -> [AABB] {
        // Fine enough to stay within a few centimetres of most things; coarser for a dome forty metres across.
        let cell = Swift.max(0.12, Swift.max(b.max.x - b.min.x, b.max.z - b.min.z) / 100), layer = Swift.max(0.15, (b.max.y - b.min.y) / 80)
        let nx = Swift.max(1, Int(((b.max.x - b.min.x) / cell).rounded(.up))), nz = Swift.max(1, Int(((b.max.z - b.min.z) / cell).rounded(.up)))
        let ny = Swift.max(1, Int(((b.max.y - b.min.y) / layer).rounded(.up)))
        guard nx * nz * ny <= 400_000 else { return [b] }
        let dx = (b.max.x - b.min.x) / Float(nx), dz = (b.max.z - b.min.z) / Float(nz), dy = (b.max.y - b.min.y) / Float(ny)
        var out: [AABB] = []
        var previous: [SIMD2<Int32>: AABB] = [:]
        for j in 0..<ny {
            var thisLayer: [SIMD2<Int32>: AABB] = [:]
            var rows: [[SIMD2<Int32>]] = []
            for k in 0..<nz {
                var runs: [SIMD2<Int32>] = []
                var start = -1
                for i in 0...nx {
                    let solid = i < nx && inside(float3(b.min.x + (Float(i) + 0.5) * dx, b.min.y + (Float(j) + 0.5) * dy, b.min.z + (Float(k) + 0.5) * dz))
                    if solid && start < 0 { start = i }
                    if !solid && start >= 0 {
                        runs.append(SIMD2(Int32(start), Int32(i)))
                        start = -1
                    }
                }
                rows.append(runs)
            }
            // Rows alike join along z.
            var growing: [SIMD2<Int32>: (z0: Int, z1: Int)] = [:]
            func close(_ r: SIMD2<Int32>, _ span: (z0: Int, z1: Int)) {
                let box = AABB(min: float3(b.min.x + Float(r.x) * dx, b.min.y + Float(j) * dy, b.min.z + Float(span.z0) * dz),
                               max: float3(b.min.x + Float(r.y) * dx, b.min.y + Float(j + 1) * dy, b.min.z + Float(span.z1) * dz))
                thisLayer[SIMD2(Int32(span.z0) * 65536 + Int32(span.z1), r.x * 65536 + r.y)] = box
            }
            for k in 0..<nz {
                let runs = Set(rows[k])
                for (r, span) in growing where !runs.contains(r) {
                    close(r, span)
                    growing[r] = nil
                }
                for r in runs { if growing[r] == nil { growing[r] = (k, k + 1) } else { growing[r]!.z1 = k + 1 } }
            }
            for (r, span) in growing { close(r, span) }
            // Boxes alike join upward.
            for (key, box) in thisLayer {
                if let below = previous[key] {
                    thisLayer[key] = AABB(min: below.min, max: box.max)
                }
            }
            for (key, box) in previous where thisLayer[key] == nil { out.append(box) }
            previous = thisLayer
        }
        out += previous.values
        // Too thin for any cell's middle to fall in it: the whole of it. Otherwise each box reaches out half a cell
        // across, so that it is the shape's outside that collides, never a little inside it.
        guard !out.isEmpty else { return [b] }
        return out.map { r in
            AABB(min: float3(Swift.max(b.min.x, r.min.x - dx * 0.5), r.min.y, Swift.max(b.min.z, r.min.z - dz * 0.5)),
                 max: float3(Swift.min(b.max.x, r.max.x + dx * 0.5), r.max.y, Swift.min(b.max.z, r.max.z + dz * 0.5)))
        }
    }
}
