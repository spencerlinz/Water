import Foundation
import simd

// Destruction on the big map: holes blown through the walls of buildings by rockets and grenades, and cars crushed under
// a mech's feet or caught in a blast, which blow up and are left as burnt-out wrecks (`GameDestruction.swift` decides
// and shows them).
//
// Everything follows from a little data that the host decides and sends: a car's prop index, a hole's place, size and
// seed. From that each Mac works out the same thing everywhere it counts, so what is drawn is what bullets meet and what
// people bump into:
//  - the collision boxes a hole cuts are split into the boxes round it (`World.carveSolid`), and a wreck's are
//    flattened as its model is;
//  - bullets (`ShotScene.cast`) pass what is inside a hole, and meet its broken edge and rubble, and a wreck as drawn;
//  - the shaders leave out what is inside a hole (`inWallHole` in Shaders.msl), and the broken edge lines it.

/// A hole blown through a wall: what the host decides and sends (`NetEvent.wallHole`). Its shape follows from it
/// (`HoleShape`), the same on every Mac.
struct WallHole: Equatable {
    /// The middle of the hole, on the wall's outer face.
    var center: float3
    /// Which way is out of the wall (`FacadeFace`): north, south, west, east.
    var face: UInt8
    /// Its size: the outline's corners are within a few tenths of this from the middle.
    var radius: Float
    /// What makes its edge ragged, and where its rubble falls.
    var seed: UInt32
    /// How thick the wall is: the hole goes from its outer face in to this.
    var thickness: Float
    /// It is cut only between these heights: from the foot of the wall, up to the floor above an inside wall, or the sky
    /// (`WallHole.open`).
    var yMin: Float
    var yMax: Float
    /// What made it: a `Projectile.Kind`, or `WallHole.frag` for a thrown grenade (`weapon`), and `breach` if it goes
    /// through to the floor (then it is taller than it is wide, a way through for someone standing).
    var kind: UInt8
    /// The wall's material and tint, which its broken edge and rubble show.
    var mat: UInt8
    var tint: UInt8

    static let corners = Int(HOLE_CORNERS)
    /// How far out in front of a wall a hole cuts: what is fixed to the wall (sills, frames, trim) goes with it.
    static let reach: Float = 0.5
    /// A little past the wall's inner face, so its inside is cut too.
    static let slack: Float = 0.01
    /// `yMax` for a hole with nothing above it.
    static let open: Float = 1e7
    /// Apart from every `Projectile.Kind` (the suit's rocket is 3).
    static let frag: UInt8 = 9
    /// SYLVARA's shot burning through a wall on its way (`Game.sylvaraTrace`): a narrow hole.
    static let laser: UInt8 = 10
    /// The cleric's spear, going through (`MechCleric.swift`): twice the hole SYLVARA's shot burns.
    static let spear: UInt8 = 11
    /// THE SEEKER's fist landing (`MechSeeker.swift`), and its claw tearing a piece out of the wall: big, ragged holes.
    static let fist: UInt8 = 12
    static let tear: UInt8 = 13
    static let breach: UInt8 = 0x80
    /// How much taller than wide a breach is.
    static let breachTall: Float = 1.25

    var weapon: UInt8 { kind & 0x7F }
    var isBreach: Bool { kind & WallHole.breach != 0 }

    /// The size of hole each weapon makes, across: 0.9 m for SYLVARA's shot burning through, 1.5 m for a frag, up to
    /// 3.2 m for a mech's rocket (the launcher's and the mechs' rockets hit hardest).
    static func radius(of kind: UInt8) -> Float {
        switch kind & 0x7F {
        case Projectile.Kind.mechRocket.rawValue: return 1.6
        case Projectile.Kind.rocket.rawValue, Projectile.Kind.localRocket.rawValue: return 1.45
        case WallHole.laser: return 0.45
        case WallHole.spear: return 0.9
        case Projectile.Kind.grenade.rawValue: return 0.9
        case Projectile.Kind.plasma.rawValue: return Mech.plasmaHole
        case WallHole.fist: return 2.0
        case WallHole.tear: return 1.5
        case Projectile.Kind.boulder.rawValue, Projectile.Kind.boulderBrick.rawValue: return 2.2
        default: return 0.75
        }
    }

    var out: float3 { (FacadeFace(rawValue: face) ?? .north).out }

    static let wireSize = 36

    func encode(_ w: inout ByteWriter) {
        w.vec(center); w.u8(face); w.f32(radius); w.u32(seed); w.f32(thickness); w.f32(yMin); w.f32(yMax)
        w.u8(kind); w.u8(mat); w.u8(tint)
    }

    init(center: float3, face: UInt8, radius: Float, seed: UInt32, thickness: Float, yMin: Float, yMax: Float, kind: UInt8, mat: UInt8, tint: UInt8) {
        self.center = center
        self.face = face
        self.radius = radius
        self.seed = seed
        self.thickness = thickness
        self.yMin = yMin
        self.yMax = yMax
        self.kind = kind
        self.mat = mat
        self.tint = tint
    }

    init(_ r: inout ByteReader) {
        center = r.vec(); face = r.u8() & 3; radius = r.f32(); seed = r.u32(); thickness = r.f32(); yMin = r.f32(); yMax = r.f32()
        kind = r.u8(); mat = r.u8(); tint = r.u8()
    }

    /// Whether a hole's numbers are any use (a corrupt packet's are not).
    var isSane: Bool {
        radius.isFinite && radius > 0.2 && radius < 4 && thickness.isFinite && thickness > 0.01 && thickness < 1.5
            && center.x.isFinite && center.y.isFinite && center.z.isFinite && yMin.isFinite && yMax.isFinite && yMax > yMin
    }
}

/// A hole's shape, worked out from it: its outline, its ends and its bounds, and whether a point is in it. The shaders
/// use the same outline (`gpu`), the same way.
struct HoleShape {
    let hole: WallHole
    /// Out of the wall, and across it to the right as seen from outside.
    let n: float3
    let right: float3
    /// The outline: corners counter-clockwise from the right, x across and y up from the middle.
    let corners: [float2]
    let rMax: Float
    /// How much taller than wide (a breach): its corners are spread round it evenly before it is stretched.
    let tall: Float
    /// How far in front of and behind the wall's outer face it cuts.
    let sIn: Float
    let sOut: Float
    /// Everything it cuts lies in this.
    let bounds: AABB

    init(_ h: WallHole) {
        hole = h
        let face = FacadeFace(rawValue: h.face) ?? .north
        n = face.out
        right = face.right
        var rng = SplitMix(UInt64(h.seed) &* 0x2545F4914F6CDD1D &+ 0x51ED)
        // A ragged edge: bites and chips all round, a lobe or two, never far from round.
        let lobe = rng.range(0.03, 0.09), phase = rng.range(0, 2 * .pi), lobe2 = rng.range(0.0, 0.05), phase2 = rng.range(0, 2 * .pi)
        let step = 2 * Float.pi / Float(WallHole.corners)
        let tall: Float = h.isBreach ? WallHole.breachTall : 1
        self.tall = tall
        corners = (0..<WallHole.corners).map { k in
            let a = Float(k) * step
            let r = h.radius * (1 + rng.range(-0.15, 0.09) + lobe * sin(2 * a + phase) + lobe2 * sin(3 * a + phase2))
            return float2(cos(a), sin(a) * tall) * Swift.max(r, h.radius * 0.55)
        }
        rMax = corners.map { length($0) }.max() ?? h.radius
        sIn = -h.thickness - WallHole.slack
        sOut = WallHole.reach
        let lo = Swift.max(-rMax, h.yMin - h.center.y), hi = Swift.min(rMax, h.yMax - h.center.y)
        var bmin = float3(repeating: .greatestFiniteMagnitude), bmax = -bmin
        for u in [-rMax, rMax] {
            for v in [lo, hi] {
                for s in [sIn, sOut] {
                    let p = h.center + right * u + float3(0, v, 0) + n * s
                    bmin = simd_min(bmin, p)
                    bmax = simd_max(bmax, p)
                }
            }
        }
        bounds = AABB(min: bmin, max: bmax)
    }

    /// A point in the hole's own frame: across, up and out from its middle.
    @inline(__always) func local(_ p: float3) -> float3 {
        let d = p - hole.center
        return float3(dot(d, right), d.y, dot(d, n))
    }

    @inline(__always) func world(_ u: Float, _ v: Float, _ s: Float) -> float3 { hole.center + right * u + float3(0, v, 0) + n * s }

    /// Whether a point of the wall's plane (across, up) is inside the outline: in the slice of it between the two corners
    /// either side of it (found as if it were not stretched), on the inside of the edge joining them. The shaders do the
    /// same.
    @inline(__always) func inOutline(_ q: float2) -> Bool {
        let d2 = q.x * q.x + q.y * q.y
        if d2 > rMax * rMax { return false }
        var a = atan2(q.y / tall, q.x)
        if a < 0 { a += 2 * .pi }
        let k = Swift.min(Int(a * Float(WallHole.corners) / (2 * .pi)), WallHole.corners - 1)
        let p0 = corners[k], p1 = corners[(k + 1) % WallHole.corners]
        let e = p1 - p0, w = q - p0
        return e.x * w.y - e.y * w.x >= 0
    }

    /// Whether something drawn at `p` is in the hole, and so is gone. With `slab`, what faces out toward the wall from
    /// the inner half of it stays: the edge of a floor that meets the wall from inside is not the wall.
    @inline(__always) func cuts(_ p: float3, normal: float3? = nil, slab: Bool = false) -> Bool {
        guard p.x >= bounds.min.x - 1e-3, p.x <= bounds.max.x + 1e-3, p.y >= bounds.min.y - 1e-3, p.y <= bounds.max.y + 1e-3,
              p.z >= bounds.min.z - 1e-3, p.z <= bounds.max.z + 1e-3 else { return false }
        let l = local(p)
        guard l.z >= sIn, l.z <= sOut, p.y >= hole.yMin, p.y <= hole.yMax, inOutline(float2(l.x, l.y)) else { return false }
        if slab, let nn = normal, dot(nn, n) > 0.5, l.z < sIn * 0.5 { return false }
        return true
    }

    /// For the shaders.
    var gpu: WallHoleGPU {
        var g = WallHoleGPU()
        g.c = SIMD4(hole.center, rMax)
        g.n = SIMD4(n, sIn)
        g.lim = SIMD4(sOut, hole.yMin, hole.yMax, tall)
        var p = [SIMD4<Float>](repeating: .zero, count: 12)
        for j in 0..<12 { p[j] = SIMD4(corners[2 * j].x, corners[2 * j].y, corners[2 * j + 1].x, corners[2 * j + 1].y) }
        g.p = (p[0], p[1], p[2], p[3], p[4], p[5], p[6], p[7], p[8], p[9], p[10], p[11])
        return g
    }

    /// The inside of the outline across the wall at height `v` (from the middle): each run in it, left to right.
    func runs(at v: Float) -> [(Float, Float)] {
        var xs: [Float] = []
        for k in 0..<corners.count {
            let a = corners[k], b = corners[(k + 1) % corners.count]
            if (a.y - v) * (b.y - v) < 0 || (a.y == v && b.y != v) {
                let t = (v - a.y) / (b.y - a.y)
                xs.append(a.x + (b.x - a.x) * t)
            }
        }
        xs.sort()
        var out: [(Float, Float)] = []
        var i = 0
        while i + 1 < xs.count {
            if xs[i + 1] > xs[i] { out.append((xs[i], xs[i + 1])) }
            i += 2
        }
        return out
    }

    /// What it takes out of the collision: strips five centimetres high, each as wide as the hole is all the way up it
    /// (so nobody walks into a wall that is drawn), from the inner face out as far as it cuts.
    func collisionCuts() -> [AABB] {
        let vLo = Swift.max(-rMax, hole.yMin - hole.center.y), vHi = Swift.min(rMax, hole.yMax - hole.center.y)
        guard vHi > vLo else { return [] }
        let strip: Float = 0.05
        let n = Swift.max(1, Int(((vHi - vLo) / strip).rounded(.up)))
        let dv = (vHi - vLo) / Float(n)
        let step: Float = 0.02
        let samples = Int((2 * rMax / step).rounded(.up))
        var rows: [(v0: Float, v1: Float, a: Float, b: Float)] = []
        for k in 0..<n {
            let v0 = vLo + Float(k) * dv, v1 = v0 + dv
            let heights = [v0 + 0.002, (v0 + v1) * 0.5, v1 - 0.002]
            var best: (Float, Float)?
            var start: Float?
            for i in 0...samples {
                let u = -rMax + Float(i) * step
                let inside = i < samples && heights.allSatisfy { inOutline(float2(u, $0)) }
                if inside && start == nil { start = u }
                if !inside, let s = start {
                    let e = u - step
                    if e > s, best == nil || e - s > best!.1 - best!.0 { best = (s, e) }
                    start = nil
                }
            }
            guard let (a, b) = best else { continue }
            if let last = rows.last, abs(last.v1 - v0) < 1e-4, abs(last.a - a) < 0.025, abs(last.b - b) < 0.025 {
                rows[rows.count - 1] = (last.v0, v1, Swift.max(last.a, a), Swift.min(last.b, b))
            } else {
                rows.append((v0, v1, a, b))
            }
        }
        return rows.map { r in
            var lo = float3(repeating: .greatestFiniteMagnitude), hi = -lo
            for u in [r.a, r.b] {
                for v in [r.v0, r.v1] {
                    for s in [sIn - 0.005, sOut] {
                        let p = world(u, v, s)
                        lo = simd_min(lo, p)
                        hi = simd_max(hi, p)
                    }
                }
            }
            return AABB(min: lo, max: hi)
        }
    }
}

/// What lines a hole and lies under it: the wall's broken edge through its thickness, and rubble on the floor either
/// side. Drawn by `WorldStream` as part of the city, and met by bullets as drawn (`tris`).
struct HoleMesh {
    var vertices: [CityVertex] = []
    var tris: [ShotScene.Tri] = []
    var bounds = AABB(min: float3(repeating: .greatestFiniteMagnitude), max: float3(repeating: -.greatestFiniteMagnitude))

    mutating func add(_ a: CityVertex, _ b: CityVertex, _ c: CityVertex) {
        vertices += [a, b, c]
        let pa = float3(a.px, a.py, a.pz), pb = float3(b.px, b.py, b.pz), pc = float3(c.px, c.py, c.pz)
        let e1 = pb - pa, e2 = pc - pa
        guard length_squared(cross(e1, e2)) > 1e-12 else { return }
        tris.append(ShotScene.Tri(a: pa, e1: e1, e2: e2))
        bounds.min = simd_min(bounds.min, simd_min(pa, simd_min(pb, pc)))
        bounds.max = simd_max(bounds.max, simd_max(pa, simd_max(pb, pc)))
    }
}

/// What has been destroyed in a city: shared by the collision, bullets (`ShotScene`) and the renderer, each of which
/// takes the state as it is when it looks (`current`). Changed only by the game (`GameDestruction.swift`).
final class CityDamage {
    /// A car blown up: its model flattened onto the ground and burnt (`model`, from the model's frame into the world).
    struct Wreck {
        var model: float4x4
        var inverse: float4x4
        var center: float3
    }

    struct State {
        var holes: [WallHole] = []
        var shapes: [HoleShape] = []
        var meshes: [HoleMesh] = []
        /// By the car's index in `CityModel.props`.
        var wrecks: [Int32: Wreck] = [:]
        /// Props blown off the walls with the holes (a lamp, a sign, a shelf against it), or gone with the floor or wall
        /// they were on: gone from everywhere.
        var gone: Set<Int32> = []
        /// Parts of buildings brought down (`Structure.swift`), by id: gone from the drawing, the collision and what
        /// bullets meet, their riders with them.
        var down = PartBits()
        /// Each building with any part down, by its place in `CityStructure.buildings`.
        var fallen: [Int32: FallenBuilding] = [:]
        /// Goes up with every change, so the renderer knows to look again.
        var revision = 0

        var isEmpty: Bool { holes.isEmpty && wrecks.isEmpty && gone.isEmpty && down.isEmpty }

        /// Whether something drawn at `p` has been blown out of a wall (`HoleShape.cuts`).
        @inline(__always) func cuts(_ p: float3, normal: float3? = nil, slab: Bool = false) -> Bool {
            for s in shapes where s.cuts(p, normal: normal, slab: slab) { return true }
            return false
        }
    }

    /// What is down of one building: which parts, and the heap of rubble they made (`CollapseHeap`).
    struct FallenBuilding {
        /// Ids, in order.
        var parts: [UInt32] = []
        /// The heap as drawn, and its surface, which bullets meet.
        var heap = HoleMesh()
        var field = HeapField()
        /// Round the building and its heap: what is drawn differently now.
        var bounds = AABB(min: float3(repeating: .greatestFiniteMagnitude), max: float3(repeating: -.greatestFiniteMagnitude))
        /// Goes up with each change to this building.
        var revision = 0
    }

    /// The most holes a match keeps: past this, walls stop giving way.
    static let maxHoles = 400

    private let lock = NSLock()
    private var state = State()

    var current: State {
        lock.lock()
        defer { lock.unlock() }
        return state
    }

    var revision: Int {
        lock.lock()
        defer { lock.unlock() }
        return state.revision
    }

    func change(_ body: (inout State) -> Void) {
        lock.lock()
        body(&state)
        state.revision += 1
        lock.unlock()
    }
}

/// The city's cars that can be blown up, and where they are: the scanned vehicles (`veh_*`), each with the collision
/// boxes it was given (`CityModel.propSolids`).
final class CarIndex {
    struct Car {
        let prop: Int32
        /// Round what is drawn of it.
        let bounds: AABB
        let solids: Range<Int32>
    }

    let cars: [Car]
    private let cell: Float = 16
    private var cells: [SIMD2<Int32>: [Int32]] = [:]
    private var byProp: [Int32: Int32] = [:]

    init(city: CityModel) {
        var list: [Car] = []
        for i in city.props.indices where city.props[i].walk == nil {
            let name = city.propModels[Int(city.props[i].model)]
            guard CarIndex.isCar(name), let d = city.drawnProp(i) else { continue }
            list.append(Car(prop: Int32(i), bounds: d.bounds, solids: city.propSolids[Int32(i)] ?? 0..<0))
        }
        cars = list
        for (k, c) in list.enumerated() {
            byProp[c.prop] = Int32(k)
            let x0 = Int32((c.bounds.min.x / cell).rounded(.down)), x1 = Int32((c.bounds.max.x / cell).rounded(.down))
            let z0 = Int32((c.bounds.min.z / cell).rounded(.down)), z1 = Int32((c.bounds.max.z / cell).rounded(.down))
            for z in z0...z1 {
                for x in x0...x1 { cells[SIMD2(x, z), default: []].append(Int32(k)) }
            }
        }
    }

    /// Scanned cars, vans, trucks and buses: what blows up.
    static func isCar(_ model: String) -> Bool { model.hasPrefix("veh_") }

    func car(prop: Int32) -> Car? { byProp[prop].map { cars[Int($0)] } }

    /// Each car whose bounds come within `r` of `p` across (x and z), once.
    func near(_ p: float3, radius r: Float, _ body: (Car) -> Void) {
        let x0 = Int32(((p.x - r) / cell).rounded(.down)), x1 = Int32(((p.x + r) / cell).rounded(.down))
        let z0 = Int32(((p.z - r) / cell).rounded(.down)), z1 = Int32(((p.z + r) / cell).rounded(.down))
        var seen = Set<Int32>()
        for z in z0...z1 {
            for x in x0...x1 {
                for k in cells[SIMD2(x, z)] ?? [] where seen.insert(k).inserted {
                    let c = cars[Int(k)]
                    let dx = Swift.max(c.bounds.min.x - p.x, p.x - c.bounds.max.x, 0), dz = Swift.max(c.bounds.min.z - p.z, p.z - c.bounds.max.z, 0)
                    if dx * dx + dz * dz <= r * r { body(c) }
                }
            }
        }
    }
}

extension AABB {
    /// What is left of this box with `c` taken out of it: up to six boxes, none of them inside `c`. Itself alone if they
    /// don't overlap.
    func subtracting(_ c: AABB) -> [AABB] {
        guard overlaps(c) else { return [self] }
        var out: [AABB] = []
        var rest = self
        for axis in 0..<3 {
            if c.min[axis] > rest.min[axis] + 1e-4 {
                var piece = rest
                piece.max[axis] = c.min[axis]
                out.append(piece)
                rest.min[axis] = c.min[axis]
            }
            if c.max[axis] < rest.max[axis] - 1e-4 {
                var piece = rest
                piece.min[axis] = c.max[axis]
                out.append(piece)
                rest.max[axis] = c.max[axis]
            }
        }
        return out
    }
}
