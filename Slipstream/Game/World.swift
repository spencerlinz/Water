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
        case .sootbrick: return "sootbrick"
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
        case .limewash: return "limewash"
        case .linen: return "linen"
        case .lawn: return "lawn"
        case .ground: return "ground"
        case .pavers: return "pavers"
        case .plaster: return "plaster"
        case .white: return "white"
        case .sandstone: return "sandstone"
        case .concrete: return "concrete"
        case .floor: return "floor"
        case .iron: return "iron"
        case .metal: return "metal"
        case .roof: return "roof"
        case .wood: return "wood"
        case .brick: return "brick"
        }
    }

    /// Metres covered by one repeat of the texture.
    var uvScale: Float {
        switch self {
        case .sootbrick: return 2.2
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
        case .limewash: return 2.4
        case .linen: return 1
        case .lawn: return 5
        case .ground: return 4
        case .pavers: return 3
        case .plaster, .white: return 3
        case .sandstone: return 4
        case .concrete: return 4
        case .floor: return 3
        case .iron: return 2.5
        case .metal: return 2
        case .roof: return 3
        case .wood: return 2.5
        case .brick: return 2.5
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

    var reason: String {
        switch self {
        case .foliage: return "foliage"
        case .decal: return "decal"
        case .water: return "water"
        case .doorway: return "doorway"
        case .clutter: return "clutter"
        case .window: return "window"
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
    var solid: Bool
    var walk: WalkThrough?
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
    private(set) var prisms: [Prism] = []
    private(set) var prismMetal: [Bool] = []
    /// Each prop's prisms lie together in `prisms`, and this is the box round them all: a ray or a soldier that misses
    /// it misses the whole prop.
    private(set) var props: [(box: AABB, range: Range<Int>)] = []
    /// Soldiers leaving this have fallen out of the map (checked by the automated tests).
    var bounds = AABB(min: float3(-200, -2, -200), max: float3(200, 40, 200))
    /// The edge of a map that isn't a battle royale: soldiers can't cross it, though bullets and sight do. It stands
    /// all the way up, so climbing a roof or an outer wall never takes anyone off the map, and it is no wall to kick
    /// off, climb or pull up over (`Movement`). Only x and z count.
    var keepIn: AABB?

    /// Whether a soldier's box at a spot lies within the map's edge.
    func withinEdge(_ box: AABB) -> Bool {
        guard let k = keepIn else { return true }
        return box.min.x >= k.min.x - 0.01 && box.max.x <= k.max.x + 0.01 && box.min.z >= k.min.z - 0.01 && box.max.z <= k.max.z + 0.01
    }

    /// Hills, on a map that has them. Without it the ground is level at zero.
    var terrain: Terrain?
    /// Movement features the big map places: cables to ride and pads that launch soldiers into the sky.
    var ziplines: [Zipline] = []
    var jumpTowers: [JumpTower] = []
    /// The leaves of the trees: seen through by nobody, though bullets pass (`Foliage`).
    var foliage = Foliage()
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

    func addSolid(_ b: AABB, metal: Bool = false) {
        solids.append(b)
        solidMetal.append(metal)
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
        gridStale = true
    }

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

    /// Every solid that might touch a rectangle of the map. One lying across several squares may come up more than once.
    @inline(__always) func eachSolid(x0: Float, x1: Float, z0: Float, z1: Float, _ body: (AABB) -> Void) {
        let g = currentGrid()
        guard g.nx > 0 else { return }
        for z in g.row(z0)...g.row(z1) {
            for x in g.column(x0)...g.column(x1) {
                for i in g.cells[z * g.nx + x] { body(solids[Int(i)]) }
            }
        }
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

    func lineOfSight(_ a: float3, _ b: float3) -> Bool {
        let d = b - a
        let l = length(d)
        if l < 1e-4 { return true }
        let dir = d / l
        if let t = terrain, t.raycast(origin: a, dir: dir, maxT: l) != nil { return false }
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
        eachPrism(where: { !blocked && $0.raycast(origin: a, invDir: inv, maxT: l) != nil }) { i in
            if !blocked && prisms[i].raycast(origin: a, dir: dir, maxT: l) != nil { blocked = true }
        }
        return !blocked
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
