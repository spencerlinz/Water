import Foundation
import simd

// The city's doors: a pair of leaves in every doorway cut in an outer wall and in the walls inside, with their frames,
// lamps, signs and numbers. Which door goes where and what it looks like is worked out here from the buildings as built
// (`FacadePlanner` notes each street doorway as it dresses it), the same on every Mac; `DoorStream` draws them.
//
// A doorway's frame of reference: x to the right seen from outside (`FacadeFace.right`), y up from the floor, z out of the
// wall's outer face (an inner doorway's: out of the middle of its wall). Leaf A hangs on the left post and leaf B on the
// right one, each on the middle of its edge, so they swing both ways: an angle of 0 is shut, above 0 swung in, below 0 out.

/// The doors there are models of (`Tools/build_door_models.py`), in the order of `Assets/models/doors/doors.json`.
enum DoorStyle: UInt8, CaseIterable {
    case shopTimber = 0, barTimber, lobbyGlass, houseFront, houseCraftsman, apartment, steelService, yard, innerPanel, innerVeneer, innerSwing

    var inner: Bool { self == .innerPanel || self == .innerVeneer || self == .innerSwing }
}

/// A doorway in an outer wall, as `FacadePlanner` dressed it.
struct DoorSite {
    enum Dressing: UInt8 { case storefront, classic, steel, yard, plain }
    let record: Int
    let face: FacadeFace
    /// On the outer face, in the middle of the opening, at the ground floor's height.
    let origin: float3
    let dressing: Dressing
    /// What the windows' frames are painted (`FacadePaint`).
    let paint: UInt8
}

/// How one door stands, for the renderer and for rays (`GameDoors.swift`).
struct DoorPose: Equatable {
    /// Its leaves' angles, A's and B's.
    var angles = SIMD2<Float>(0, 0)
    /// Which leaves are off their hinges (1 A, 2 B), and which of those are smashed, nothing of them left (4 and 8).
    var gone: UInt8 = 0
    /// How far each of those off its hinges has come over: 0 upright, 1 flat on the floor.
    var fall = SIMD2<Float>(0, 0)
}

struct CityDoor {
    var origin: float3
    var face: FacadeFace
    var style: DoorStyle
    /// The wall's part over the opening: down with it goes the door. 0: none.
    var part: UInt32 = 0
    /// Colours as sRGB bytes: the leaves', and the frame's.
    var leaf: SIMD3<UInt8>
    var trim: SIMD3<UInt8>
    /// The timber is painted, not stained.
    var painted = false
    /// What the furniture is made of (`DoorStream`'s shader): 0 brass, 1 steel, 2 bronze, 3 black iron.
    var metal: UInt8 = 0
    /// 0 new ... 15 kicked half to death.
    var wear: UInt8 = 6
    /// What is on its five places for a sign (31: nothing).
    var signs: (UInt8, UInt8, UInt8, UInt8, UInt8) = (31, 31, 31, 31, 31)
    var number: UInt16 = 0
    /// Whether its lamps are lit at night.
    var lit = true
    var seed: Float = 0
    /// How far its leaves swing, opened (less than 0, and it goes the other way unless pushed).
    var angles = SIMD2<Float>(0, 0)

    var right: float3 { face.right }
    var out: float3 { face.out }
    /// The middle of the opening.
    var middle: float3 { origin + float3(0, 1.1, 0) - out * (style.inner ? 0 : 0.15) }
}

/// A style's leaves, as they stop a ray: the same numbers as the models are made from (`Tools/build_door_models.py` writes
/// them to doors.json; `--door-test` holds the two against each other).
struct DoorLeaves {
    /// How far out and how deep the posts are; a leaf's foot, head and thickness; how wide leaf A and leaf B are.
    let hx: Float, hz: Float, y0: Float, y1: Float, thick: Float, a: Float, b: Float
    /// Where each is glazed: from its post, x0, x1, y0, y1.
    let holesA: [SIMD4<Float>], holesB: [SIMD4<Float>]

    init(_ hx: Float, _ hz: Float, _ y0: Float, _ y1: Float, _ thick: Float, _ a: Float, _ b: Float, _ holesA: [SIMD4<Float>], _ holesB: [SIMD4<Float>]) {
        (self.hx, self.hz, self.y0, self.y1, self.thick, self.a, self.b, self.holesA, self.holesB) = (hx, hz, y0, y1, thick, a, b, holesA, holesB)
    }

    static let all: [DoorLeaves] = [
        DoorLeaves(0.705, -0.205, 0.07, 2.08, 0.046, 0.703, 0.703, [SIMD4(0.105, 0.598, 0.9, 1.965)], [SIMD4(0.105, 0.598, 0.9, 1.965)]),
        DoorLeaves(0.705, -0.205, 0.07, 2.08, 0.05, 0.703, 0.703, [SIMD4(0.2096, 0.4934, 1.3781, 1.6619)], [SIMD4(0.2096, 0.4934, 1.3781, 1.6619)]),
        DoorLeaves(0.735, -0.15, 0.02, 2.09, 0.044, 0.733, 0.733, [SIMD4(0.058, 0.675, 0.27, 2.01)], [SIMD4(0.058, 0.675, 0.27, 2.01)]),
        DoorLeaves(0.735, -0.15, 0.03, 2.09, 0.046, 0.9021, 0.5639, [SIMD4(0.115, 0.4035, 1.69, 1.965), SIMD4(0.4985, 0.7871, 1.69, 1.965)], []),
        DoorLeaves(0.735, -0.15, 0.03, 2.09, 0.046, 0.9021, 0.5639, [SIMD4(0.115, 0.7871, 1.56, 1.96)], [SIMD4(0.115, 0.4489, 1.56, 1.96)]),
        DoorLeaves(0.735, -0.15, 0.02, 2.085, 0.05, 0.733, 0.733, [SIMD4(0.1, 0.633, 0.92, 1.965)], [SIMD4(0.1, 0.633, 0.92, 1.965)]),
        DoorLeaves(0.735, -0.15, 0.02, 2.09, 0.046, 0.733, 0.733, [SIMD4(0.433, 0.583, 1.28, 1.88)], []),
        DoorLeaves(0.7, -0.275, 0.08, 2.4, 0.05, 0.698, 0.698, [], []),
        DoorLeaves(0.7, 0, 0.012, 2.135, 0.04, 0.81, 0.586, [], []),
        DoorLeaves(0.7, 0, 0.012, 2.135, 0.044, 0.81, 0.586, [SIMD4(0.54, 0.67, 1.06, 1.95)], []),
        DoorLeaves(0.7, 0, 0.03, 2.1, 0.04, 0.698, 0.698, [SIMD4(0.2286, 0.4694, 1.4296, 1.6704)], [SIMD4(0.2286, 0.4694, 1.4296, 1.6704)]),
    ]
}

extension DoorStyle {
    var leaves: DoorLeaves { DoorLeaves.all[Int(rawValue)] }
    /// Steel or aluminium: no rifle's round goes on through it.
    var metal: Bool { self == .steelService || self == .yard || self == .lobbyGlass }
}

final class DoorField {
    let doors: [CityDoor]
    /// The doors of each chunk (`CityModel.chunkIndex`).
    let ranges: [Range<Int>]
    /// The doors by where they are, in squares of eight metres: all those that reach into a square, a square after another.
    private var cells: [Int32] = []
    private var starts: [Int32] = [0, 0]
    private var homes: [Int32] = []
    private var low = float3.zero, high = float3.zero
    private var across = 1, deep = 1
    private static let cell: Float = 8
    /// How those that aren't simply shut stand now (`Game.updateDoors`): the game's to say, and read by the renderer and by
    /// rays from any thread.
    private var standing: [Int32: DoorPose] = [:]
    private let lock = NSLock()

    init(_ list: [CityDoor], city: CityModel) {
        let n = city.chunksPerSide * city.chunksPerSide
        var by = [[CityDoor]](repeating: [], count: n)
        for d in list { by[city.chunkIndex(d.origin.x, d.origin.z)].append(d) }
        var all: [CityDoor] = []
        all.reserveCapacity(list.count)
        var r: [Range<Int>] = []
        r.reserveCapacity(n)
        for l in by {
            r.append(all.count..<(all.count + l.count))
            all += l
        }
        doors = all
        ranges = r
        index()
    }

    private func index() {
        guard let first = doors.first else { return }
        (low, high) = (first.origin, first.origin)
        for d in doors {
            low = simd_min(low, d.origin)
            high = simd_max(high, d.origin)
        }
        low -= float3(1, 0.1, 1)
        high += float3(1, 2.6, 1)
        across = Int((high.x - low.x) / DoorField.cell) + 1
        deep = Int((high.z - low.z) / DoorField.cell) + 1
        var by = [[Int32]](repeating: [], count: across * deep)
        homes.reserveCapacity(doors.count)
        for (k, d) in doors.enumerated() {
            // (A leaf swung wide comes 0.95 m from the middle, one on the floor two and a half: that one stops nothing.)
            let a = square(d.origin.x - 0.95, d.origin.z - 0.95), b = square(d.origin.x + 0.95, d.origin.z + 0.95), h = square(d.origin.x, d.origin.z)
            homes.append(Int32(h.1 * across + h.0))
            for z in a.1...b.1 { for x in a.0...b.0 { by[z * across + x].append(Int32(k)) } }
        }
        starts = [0]
        for l in by {
            cells += l
            starts.append(Int32(cells.count))
        }
    }

    private func square(_ x: Float, _ z: Float) -> (Int, Int) {
        let i = Int((x - low.x) / DoorField.cell), j = Int((z - low.z) / DoorField.cell)
        return (Swift.max(0, Swift.min(across - 1, i)), Swift.max(0, Swift.min(deep - 1, j)))
    }

    // MARK: as they stand

    /// How door `k` stands now; nil: shut.
    func show(_ k: Int32, _ pose: DoorPose?) {
        lock.lock()
        standing[k] = pose
        lock.unlock()
    }

    func showAllShut() {
        lock.lock()
        standing.removeAll()
        lock.unlock()
    }

    var poses: [Int32: DoorPose] {
        lock.lock()
        defer { lock.unlock() }
        return standing
    }

    /// Whether the wall a door hangs in has come down.
    func down(_ d: CityDoor, _ world: World) -> Bool { d.part != 0 && world.damage.current.down.contains(d.part) }

    /// Every door whose middle is within `reach` of `p`, across and up.
    func near(_ p: float3, reach: Float, _ body: (Int32) -> Void) {
        guard !doors.isEmpty, p.x > low.x - reach, p.x < high.x + reach, p.z > low.z - reach, p.z < high.z + reach else { return }
        let a = square(p.x - reach, p.z - reach), b = square(p.x + reach, p.z + reach)
        for z in a.1...b.1 {
            for x in a.0...b.0 {
                let c = z * across + x
                for i in starts[c]..<starts[c + 1] {
                    let k = cells[Int(i)]
                    guard homes[Int(k)] == Int32(c) else { continue }
                    let o = doors[Int(k)].origin
                    if abs(o.y + 1.1 - p.y) < reach + 1.3 && simd_length_squared(float2(o.x - p.x, o.z - p.z)) < reach * reach { body(k) }
                }
            }
        }
    }

    /// What of a door a ray meets first: how far along, which way it faces, which door, and which leaf (0 A, 1 B, -1 its
    /// frame). The panes let everything by, as the city's windows do.
    struct Strike {
        var t: Float
        var normal: float3
        var door: Int32
        var leaf: Int
    }

    func cast(origin o: float3, dir d: float3, maxT: Float, world: World) -> Strike? {
        guard !doors.isEmpty else { return nil }
        // The stretch of it among the doors.
        var t0: Float = 0, t1 = maxT
        for a in 0..<3 {
            if abs(d[a]) < 1e-7 {
                if o[a] < low[a] || o[a] > high[a] { return nil }
                continue
            }
            let u = (low[a] - o[a]) / d[a], v = (high[a] - o[a]) / d[a]
            t0 = Swift.max(t0, Swift.min(u, v))
            t1 = Swift.min(t1, Swift.max(u, v))
        }
        guard t0 <= t1 else { return nil }
        let size = DoorField.cell
        let s = o + d * t0
        var (cx, cz) = square(s.x, s.z)
        let sx = d.x > 0 ? 1 : -1, sz = d.z > 0 ? 1 : -1
        let stepX = abs(d.x) < 1e-7 ? Float.infinity : size / abs(d.x), stepZ = abs(d.z) < 1e-7 ? Float.infinity : size / abs(d.z)
        var nextX = stepX.isInfinite ? Float.infinity : (low.x + Float(cx + (sx > 0 ? 1 : 0)) * size - o.x) / d.x
        var nextZ = stepZ.isInfinite ? Float.infinity : (low.z + Float(cz + (sz > 0 ? 1 : 0)) * size - o.z) / d.z
        var best: Strike?
        var poses: [Int32: DoorPose]?
        while true {
            let c = cz * across + cx
            for i in starts[c]..<starts[c + 1] {
                let k = cells[Int(i)]
                let door = doors[Int(k)]
                let q = o - door.origin
                // Whether it comes by the doorway at all.
                let flat = Swift.max(d.x * d.x + d.z * d.z, 1e-6), back: Float = -(q.x * d.x + q.z * d.z) / flat
                let along = Swift.max(0, Swift.min(maxT, back))
                let nx = q.x + d.x * along, nz = q.z + d.z * along
                if nx * nx + nz * nz > 1.44 { continue }
                if poses == nil { poses = self.poses }
                let pose = poses![k] ?? DoorPose()
                guard let h = DoorField.meet(door, pose, q, d, best?.t ?? maxT), !down(door, world) else { continue }
                best = Strike(t: h.t, normal: h.normal, door: k, leaf: h.leaf)
            }
            let out = Swift.min(nextX, nextZ)
            if out > t1 || (best?.t ?? .infinity) <= out { break }
            if nextX < nextZ {
                cx += sx
                nextX += stepX
                if cx < 0 || cx >= across { break }
            } else {
                cz += sz
                nextZ += stepZ
                if cz < 0 || cz >= deep { break }
            }
        }
        return best
    }

    /// Where a ray from `q` (from the door's origin) meets one door standing so, nearer than `maxT`.
    private static func meet(_ door: CityDoor, _ pose: DoorPose, _ q: float3, _ d: float3, _ maxT: Float) -> (t: Float, normal: float3, leaf: Int)? {
        let l = door.style.leaves, right = door.right, out = door.out
        let o = float3(simd_dot(q, right), q.y, simd_dot(q, out)), v = float3(simd_dot(d, right), d.y, simd_dot(d, out))
        var best = maxT
        var found: (n: float2, leaf: Int)?
        for i in 0..<2 where pose.gone & (1 << UInt8(i)) == 0 {
            let side: Float = i == 0 ? 1 : -1, a = pose.angles[i]
            let c = cos(a), s = sin(a)
            // Along the leaf from its post, and square to it.
            let e = float2(side * c, -s), n = float2(side * s, c)
            let into = v.x * n.x + v.z * n.y
            guard abs(into) > 1e-6 else { continue }
            let from = float2(o.x + side * l.hx, o.z - l.hz)
            // Its near face, not its middle.
            let off = simd_dot(from, n)
            var t = (-off + (into < 0 ? 1 : -1) * l.thick * 0.5) / into
            if t < 0 && abs(off) < l.thick * 0.5 { t = 0 }
            guard t >= 0 && t < best else { continue }
            let u = simd_dot(from + float2(v.x, v.z) * t, e), y = o.y + v.y * t
            guard u > -0.01 && u < (i == 0 ? l.a : l.b) && y > l.y0 && y < l.y1 else { continue }
            if (i == 0 ? l.holesA : l.holesB).contains(where: { u > $0.x && u < $0.y && y > $0.z && y < $0.w }) { continue }
            best = t
            found = (into < 0 ? n : -n, i)
        }
        // The frame round them: the posts, and what is over their heads.
        if abs(v.z) > 1e-6 {
            let t = (l.hz - o.z) / v.z
            if t >= 0 && t < best {
                let x = abs(o.x + v.x * t), y = o.y + v.y * t
                if x < 0.8 && y > 0 && y < 2.2 && (x > l.hx + 0.005 || y > l.y1 + 0.01) {
                    best = t
                    found = (float2(0, v.z < 0 ? 1 : -1), -1)
                }
            }
        }
        guard let f = found else { return nil }
        return (best, right * f.n.x + out * f.n.y, f.leaf)
    }

    // MARK: which door goes where

    /// After the facades are planned and the city's parts are known.
    static func plan(_ b: CityBuilder) {
        let city = b.city
        guard let set = city.facades, !set.doorways.isEmpty else { return }
        let t0 = Date()
        var out: [CityDoor] = []
        for site in set.doorways where site.record < b.records.count {
            out.append(outer(site, b.records[site.record], city))
        }
        for r in b.records { inner(r, city, &out) }
        city.doors = DoorField(out, city: city)
        if ProcessInfo.processInfo.environment["SLIPSTREAM_DOOR_DEBUG"] != nil {
            for d in out { print(String(format: "door %@ %.2f %.2f %.2f out %.0f %.0f part %d lit %d", "\(d.style)", d.origin.x, d.origin.y, d.origin.z, d.out.x, d.out.z, d.part, d.lit ? 1 : 0)) }
        }
        var count = [Int](repeating: 0, count: DoorStyle.allCases.count)
        for d in out { count[Int(d.style.rawValue)] += 1 }
        print(String(format: "doors: %d in %.2f s (%@)", out.count, Date().timeIntervalSince(t0),
                     DoorStyle.allCases.map { "\($0) \(count[Int($0.rawValue)])" }.joined(separator: ", ")))
    }

    private static func dice(_ p: float3, _ salt: UInt64) -> SplitMix {
        // By where it is, to the decimetre: nothing else of the map's is drawn on.
        let x = UInt64(bitPattern: Int64((p.x * 10).rounded())), y = UInt64(bitPattern: Int64((p.y * 10).rounded())), z = UInt64(bitPattern: Int64((p.z * 10).rounded()))
        return SplitMix((x &* 0x9E37_79B9_7F4A_7C15) ^ (z &* 0xC2B2_AE3D_27D4_EB4F) ^ (y &* 0x1656_67B1_9E37_79F9) ^ salt)
    }

    /// The part of the building a point of its wall is in.
    private static func part(_ city: CityModel, _ p: float3) -> UInt32 {
        guard let st = city.structure, let b = st.building(at: p, margin: 0.5) else { return 0 }
        for id in st.buildings[Int(b)].parts where st.info(id).kind.isWall {
            let r = st.bounds(id)
            if p.x > r.min.x - 0.02 && p.x < r.max.x + 0.02 && p.y > r.min.y - 0.02 && p.y < r.max.y + 0.02 && p.z > r.min.z - 0.02 && p.z < r.max.z + 0.02 { return id }
        }
        return 0
    }

    private typealias RGB = SIMD3<UInt8>
    // Front doors: colours people do paint them, faded a little by the sun.
    private static let fronts: [RGB] = [RGB(122, 32, 28), RGB(34, 52, 84), RGB(38, 74, 56), RGB(30, 96, 104), RGB(204, 150, 44), RGB(28, 28, 30), RGB(176, 82, 36),
                                        RGB(96, 130, 124), RGB(88, 58, 90), RGB(208, 200, 180), RGB(70, 92, 58), RGB(158, 66, 62)]
    private static let stains: [RGB] = [RGB(124, 74, 38), RGB(96, 52, 28), RGB(142, 92, 50), RGB(72, 40, 24), RGB(112, 58, 34)]
    private static let whites: [RGB] = [RGB(226, 224, 214), RGB(218, 208, 186), RGB(236, 235, 230)]
    private static let steels: [RGB] = [RGB(84, 94, 98), RGB(58, 74, 66), RGB(120, 114, 100), RGB(52, 62, 82), RGB(118, 44, 36), RGB(150, 148, 140), RGB(42, 44, 46)]

    private static func outer(_ s: DoorSite, _ r: BuildingRecord, _ city: CityModel) -> CityDoor {
        var g = dice(s.origin, 0xD00_0001)
        let section = r.section >= 0 ? r.section : DecorSections.index(s.origin.x, s.origin.z)
        // Its first door is the building's front; any more are round the side.
        let front = r.doors.first.map { length($0 - s.origin) < 0.5 } ?? true
        let night = DecorSections.custom == nil && (section == 1 || section == 6 || section == 10)
        var d = CityDoor(origin: s.origin, face: s.face, style: .steelService, leaf: steels[g.int(steels.count)], trim: RGB(60, 62, 64))
        d.seed = g.float()
        d.number = UInt16(100 + g.int(28) * 100 + g.int(50) * 2 + (s.face == .north || s.face == .west ? 1 : 0))
        d.wear = UInt8(3 + g.int(8))
        let frame = FacadePaint.colors[Int(s.paint) % FacadePaint.colors.count]
        func srgb(_ c: float3) -> RGB {
            func f(_ v: Float) -> UInt8 { UInt8(Swift.max(0, Swift.min(255, pow(Swift.max(v, 0), 1 / 2.2) * 255))) }
            return RGB(f(c.x), f(c.y), f(c.z))
        }
        func pick(_ l: [UInt8], _ chance: Float) -> UInt8 { g.chance(chance) ? l[g.int(l.count)] : 31 }
        switch s.dressing {
        case .storefront where front || g.chance(0.4):
            let bar = g.chance(night ? 0.45 : 0.15)
            d.style = bar ? .barTimber : .shopTimber
            d.painted = g.chance(bar ? 0.35 : 0.6)
            d.leaf = d.painted ? fronts[g.int(fronts.count)] : stains[g.int(stains.count)]
            d.trim = g.chance(0.7) ? d.leaf : (d.painted ? whites[g.int(whites.count)] : stains[3])
            if bar && d.painted { d.trim = d.leaf }
            d.metal = [0, 0, 0, 1, 3][g.int(5)]
            if bar {
                d.signs = (31, 31, pick([16, 17, 18, 12], 0.9), pick([13, 19, 14, 13], 0.8), UInt8(24 + g.int(3)))
            } else {
                d.signs = (pick([0, 0, 1, 2, 3], 0.92), UInt8(20 + g.int(4)), pick([16, 17, 2, 14, 18, 12], 0.75), 31, 31)
            }
        case .classic:
            d.style = .apartment
            d.painted = true
            d.leaf = g.chance(0.75) ? fronts[g.int(fronts.count)] : srgb(frame)
            d.trim = srgb(frame)
            d.metal = [0, 0, 2, 3][g.int(4)]
            d.signs = (31, 31, pick([15, 11], 0.5), 31, 27)
        case .steel where r.purpose == .office && front:
            lobby(&d, &g)
        case .yard:
            d.style = .yard
            d.trim = [RGB(70, 74, 76), RGB(188, 146, 38), RGB(96, 60, 44)][g.int(3)]
            d.wear = UInt8(7 + g.int(9))
            d.signs = (pick([10], 0.8), pick([8, 7, 11], 0.6), pick([16, 17, 18, 12], 0.35), 31, 31)
        case .plain where r.purpose == .house:
            let timber = r.spec.wallMat == .wood || r.spec.wallMat == .ashlar || r.spec.wallMat == .sandstone
            d.style = g.chance(timber ? 0.55 : 0.25) ? .houseCraftsman : .houseFront
            if d.style == .houseCraftsman {
                d.painted = g.chance(0.3)
                d.leaf = d.painted ? fronts[g.int(fronts.count)] : stains[g.int(stains.count)]
                d.trim = d.painted || g.chance(0.5) ? whites[g.int(whites.count)] : d.leaf
                // Its frame and its leaves are one material: stained unless both are painted.
                if !d.painted { d.trim = d.leaf }
                d.metal = 3
            } else {
                d.painted = true
                d.leaf = fronts[g.int(fronts.count)]
                d.trim = whites[g.int(whites.count)]
                d.metal = [0, 0, 1, 2][g.int(4)]
            }
            d.wear = UInt8(2 + g.int(7))
        case .plain where r.purpose == .apartment || r.purpose == .office:
            lobby(&d, &g)
        default:
            // Service doors: round the side of a shop, a warehouse, a hut.
            d.style = .steelService
            d.metal = 1
            d.trim = g.chance(0.5) ? d.leaf : RGB(64, 66, 68)
            d.wear = UInt8(5 + g.int(9))
            d.signs = (pick([7, 6, 8], 0.7), pick([9, 11, 7], 0.7), pick([16, 17, 18, 12], 0.4), 31, 31)
        }
        d.lit = g.chance(0.88)
        // One leaf swung right back, the other nearly: no two doorways quite the same.
        d.angles = SIMD2(1.48 + g.float() * 0.36, 1.48 + g.float() * 0.36)
        d.part = part(city, s.origin - s.face.out * 0.15 + float3(0, 2.75, 0))
        return d
    }

    private static func lobby(_ d: inout CityDoor, _ g: inout SplitMix) {
        d.style = .lobbyGlass
        d.metal = 1
        d.leaf = [RGB(168, 170, 172), RGB(74, 58, 46), RGB(44, 45, 48), RGB(160, 140, 104)][g.int(4)]
        d.trim = d.leaf
        d.wear = UInt8(1 + g.int(5))
        d.signs = (31, 31, g.chance(0.4) ? [15, 11, 9][g.int(3)] : 31, 31, 27)
    }

    private static func inner(_ r: BuildingRecord, _ city: CityModel, _ out: inout [CityDoor]) {
        for f in r.floors {
            guard let div = f.divider else { continue }
            for a in div.doorways {
                let p = r.world(a, div.b, f.y)
                var g = dice(p, 0xD00_0002)
                // (Which way it faces, by the dice.)
                let flip = g.chance(0.5)
                let face: FacadeFace = r.alongX ? (flip ? .north : .south) : (flip ? .west : .east)
                var d = CityDoor(origin: p, face: face, style: .innerPanel, leaf: whites[g.int(whites.count)], trim: whites[g.int(whites.count)], painted: true)
                d.seed = g.float()
                d.wear = UInt8(2 + g.int(8))
                d.lit = false
                switch r.purpose {
                case .house, .apartment:
                    if g.chance(0.35) { d.leaf = fronts[g.int(fronts.count)] }
                    d.metal = [0, 0, 1, 2][g.int(4)]
                case .office, .civic:
                    d.style = .innerVeneer
                    d.painted = false
                    d.leaf = [RGB(178, 130, 80), RGB(150, 98, 56), RGB(196, 158, 110), RGB(104, 64, 40)][g.int(4)]
                    d.trim = [RGB(92, 96, 98), RGB(52, 54, 58), RGB(176, 174, 166)][g.int(3)]
                    d.metal = 1
                    d.signs = (g.chance(0.45) ? [6, 7, 9][g.int(3)] : 31, 31, 31, 31, 31)
                case .shop where f.index > 0:
                    d.metal = 0
                case .shop, .warehouse:
                    d.style = .innerSwing
                    d.leaf = steels[g.int(steels.count)]
                    d.trim = RGB(88, 90, 92)
                    d.metal = 1
                    d.wear = UInt8(5 + g.int(9))
                    d.signs = (g.chance(0.8) ? 6 : 31, 31, 31, 31, 31)
                }
                let side: Float = g.chance(0.5) ? 1 : -1
                d.angles = SIMD2(1.45 + g.float() * 0.36, 1.45 + g.float() * 0.36) * side
                d.part = part(city, p + float3(0, 2.3, 0))
                out.append(d)
            }
        }
    }
}
