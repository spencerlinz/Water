import Foundation
import simd

// What a building with insides is made of, and what holds each part of it up (`CityBuilder.building`). Every box a
// building puts up carries the part it belongs to (`CityBox.part`): the foundation, which never comes down; each stretch
// of outside wall between windows (a pier, the building's columns), and what is over and under each window (a spandrel);
// floor and roof slabs in bays a few metres long; each flight of stairs; the inside walls; the gable roof in sections;
// the units on a flat roof. The furniture and fittings the decorators put in later ride on the floor they stand on or
// the wall they hang from (`PartID.rider`), and go with it.
//
// Each part knows what it rests on (`SupportGraph`), worked out from where its boxes are, the same on every Mac: a wall
// on the wall under it, or bridged by the two beside it over a gap; a slab on the walls along both its long sides (or one
// of them and the wall down its middle), or bridged by the bays either side; a flight of stairs on the floor at its foot;
// a roof on the top walls along both eaves; a unit on the roof under it. What stands is what can be reached from the
// ground that way (`SupportGraph.standing`): a part with nothing left holding it up falls (`GameCollapse.swift`).

/// What a part of a building is.
enum PartKind: UInt8 {
    case foundation = 0, pier, spandrel, slab, stair, divider, roof, roofUnit

    var isWall: Bool { self == .pier || self == .spandrel || self == .divider }
    var name: String {
        switch self {
        case .foundation: return "foundation"
        case .pier: return "pier"
        case .spandrel: return "spandrel"
        case .slab: return "slab"
        case .stair: return "stair"
        case .divider: return "inside wall"
        case .roof: return "roof"
        case .roofUnit: return "roof unit"
        }
    }
}

/// One part of a building, as built.
struct PartInfo {
    /// Its building's place in `CityStructure.buildings`.
    var building: Int32
    var kind: PartKind
    /// The storey it is on (a slab: the one under it; a roof: the number of storeys).
    var storey: UInt8
    /// The outside wall it is in (`Side` order: north, south, west, east), 4 for an inside wall, 255 for none.
    var side: UInt8
}

/// A part's id in a city box: its place in `CityStructure.parts` plus one (0 for none), with `rider` set on what only
/// goes with it (furniture, fittings) and holds nothing up.
enum PartID {
    static let rider: UInt32 = 0x8000_0000
    @inline(__always) static func id(_ v: UInt32) -> UInt32 { v & 0x7FFF_FFFF }
    @inline(__always) static func isRider(_ v: UInt32) -> Bool { v & rider != 0 }
}

/// A building with insides, as built.
struct StructureBuilding {
    var x0: Float, x1: Float, z0: Float, z1: Float
    /// The ground floor's height, and floor to floor.
    var base: Float
    var fh: Float
    var storeys: Int
    /// Its long side runs along x.
    var alongX: Bool
    var wallMat: CityMat
    /// Its parts' ids, the foundation first.
    var parts: Range<UInt32>
    /// Round everything it is built of.
    var bounds = AABB(min: float3(repeating: .greatestFiniteMagnitude), max: float3(repeating: -.greatestFiniteMagnitude))

    var foundation: UInt32 { parts.lowerBound }
    var center: float3 { float3((x0 + x1) * 0.5, base, (z0 + z1) * 0.5) }
}

/// Kept by the builder while the city is put up: the parts as they come, and the part each new box goes in.
struct StructureRecorder {
    /// The longest a pier is (a longer stretch of wall between windows is two or more), the length of a slab's bays,
    /// and of a gable roof's sections.
    static let longestPier: Float = 3.2
    static let bay: Float = 4.5
    static let roofSection: Float = 5

    var parts: [PartInfo] = []
    var buildings: [StructureBuilding] = []
    /// What the next box goes in: a part's id, or 0.
    var current: UInt32 = 0

    mutating func add(_ p: PartInfo) -> UInt32 {
        parts.append(p)
        return UInt32(parts.count)
    }

    mutating func beginBuilding(x0: Float, x1: Float, z0: Float, z1: Float, base: Float, fh: Float, storeys: Int, alongX: Bool, wallMat: CityMat) -> Int32 {
        let next = UInt32(parts.count + 1)
        buildings.append(StructureBuilding(x0: x0, x1: x1, z0: z0, z1: z1, base: base, fh: fh, storeys: storeys, alongX: alongX, wallMat: wallMat,
                                           parts: next..<next))
        return Int32(buildings.count - 1)
    }

    mutating func endBuilding(roofTop: Float) {
        guard !buildings.isEmpty else { return }
        buildings[buildings.count - 1].parts = buildings[buildings.count - 1].parts.lowerBound..<UInt32(parts.count + 1)
        current = 0
    }
}

/// A set of part ids, a bit each.
struct PartBits: Equatable {
    private(set) var words: [UInt64] = []
    private(set) var count = 0

    var isEmpty: Bool { count == 0 }

    @inline(__always) func contains(_ id: UInt32) -> Bool {
        let i = Int(id >> 6)
        return i < words.count && words[i] & (1 << UInt64(id & 63)) != 0
    }

    /// Whether a box's part (rider or not) is in it.
    @inline(__always) func has(box part: UInt32) -> Bool { part != 0 && contains(PartID.id(part)) }

    @discardableResult
    mutating func insert(_ id: UInt32) -> Bool {
        let i = Int(id >> 6)
        if i >= words.count { words += [UInt64](repeating: 0, count: i + 1 - words.count) }
        let bit: UInt64 = 1 << UInt64(id & 63)
        guard words[i] & bit == 0 else { return false }
        words[i] |= bit
        count += 1
        return true
    }

    @discardableResult
    mutating func remove(_ id: UInt32) -> Bool {
        let i = Int(id >> 6)
        let bit: UInt64 = 1 << UInt64(id & 63)
        guard i < words.count, words[i] & bit != 0 else { return false }
        words[i] &= ~bit
        count -= 1
        return true
    }
}

/// The city's buildings part by part, with what each part's boxes take up, the furniture and fittings that ride on
/// each, and (worked out the first time a building is damaged) what holds each part up. The same on every Mac: it is
/// all from the city as built.
final class CityStructure {
    let parts: [PartInfo]
    private(set) var buildings: [StructureBuilding]
    /// Round each part's own boxes (not its riders'), by id - 1; and how much it is made of, cubic metres.
    private(set) var bounds: [AABB]
    /// How much each part weighs, as cubic metres of what it is made of (a roof: its sloping shell, not the space under it).
    private(set) var volume: [Float]
    /// What each part is mostly made of (its biggest box's), by id - 1.
    private(set) var material: [CityMat]
    /// The city's props that go with a part: furniture on a floor, a sign or a lamp on a wall.
    private(set) var riderProps: [UInt32: [Int32]] = [:]
    private let lock = NSLock()
    private var graphs: [Int32: SupportGraph] = [:]
    private var boxLists: [Int32: [UInt32: [Int32]]] = [:]
    /// Buildings by 16 m squares, to find the one round a point.
    private var grid: [SIMD2<Int32>: [Int32]] = [:]
    private static let gridCell: Float = 16

    var count: Int { parts.count }

    @inline(__always) func info(_ id: UInt32) -> PartInfo { parts[Int(id) - 1] }
    @inline(__always) func bounds(_ id: UInt32) -> AABB { bounds[Int(id) - 1] }
    @inline(__always) func building(of id: UInt32) -> Int32 { parts[Int(id) - 1].building }
    @inline(__always) func volume(_ id: UInt32) -> Float { volume[Int(id) - 1] }
    @inline(__always) func material(_ id: UInt32) -> CityMat { material[Int(id) - 1] }

    /// After `CityModel.finalize`: each part's bounds, and what rides on what. The decorators' boxes are marked as
    /// riders of the floor they stand on here.
    init(city: CityModel, recorder: StructureRecorder) {
        parts = recorder.parts
        buildings = recorder.buildings
        let empty = AABB(min: float3(repeating: .greatestFiniteMagnitude), max: float3(repeating: -.greatestFiniteMagnitude))
        var bounds = [AABB](repeating: empty, count: parts.count)
        var volume = [Float](repeating: 0, count: parts.count)
        var material = [CityMat](repeating: .concrete, count: parts.count)
        var biggest = [Float](repeating: 0, count: parts.count)
        for b in city.boxes where b.part != 0 && !PartID.isRider(b.part) {
            let k = Int(PartID.id(b.part)) - 1
            guard k < parts.count else { continue }
            bounds[k].min = simd_min(bounds[k].min, b.min)
            bounds[k].max = simd_max(bounds[k].max, b.max)
            let s = b.max - b.min
            var v = s.x * s.y * s.z
            if b.shape == .gableX || b.shape == .gableZ {
                // Two slopes of tiles and rafters a fifth of a metre thick, from the eaves up to the ridge.
                let across = b.shape == .gableX ? s.z : s.x, along = b.shape == .gableX ? s.x : s.z
                v = 2 * (across * 0.5 * across * 0.5 + s.y * s.y).squareRoot() * along * 0.2
            } else if b.shape != .box {
                v *= 0.5
            }
            volume[k] += v
            if v > biggest[k] {
                biggest[k] = v
                material[k] = b.mat
            }
        }
        for i in buildings.indices {
            var bb = empty
            for id in buildings[i].parts {
                let pb = bounds[Int(id) - 1]
                guard pb.min.x <= pb.max.x else { continue }
                bb.min = simd_min(bb.min, pb.min)
                bb.max = simd_max(bb.max, pb.max)
            }
            buildings[i].bounds = bb
        }
        self.bounds = bounds
        self.volume = volume
        self.material = material
        let cell = CityStructure.gridCell
        for (i, b) in buildings.enumerated() where b.bounds.min.x <= b.bounds.max.x {
            for z in Int32((b.z0 - 1) / cell - 1)...Int32((b.z1 + 1) / cell + 1) {
                for x in Int32((b.x0 - 1) / cell - 1)...Int32((b.x1 + 1) / cell + 1) { grid[SIMD2(x, z), default: []].append(Int32(i)) }
            }
        }
        assignRiders(city)
    }

    /// The building whose footprint (grown by `margin`) a point is in, between its foundation and the top of it.
    func building(at p: float3, margin: Float = 0) -> Int32? {
        let cell = CityStructure.gridCell
        for i in grid[SIMD2(Int32((p.x / cell).rounded(.down)), Int32((p.z / cell).rounded(.down)))] ?? [] {
            let b = buildings[Int(i)]
            if p.x >= b.x0 - margin && p.x <= b.x1 + margin && p.z >= b.z0 - margin && p.z <= b.z1 + margin
                && p.y >= b.base - 0.6 && p.y <= b.bounds.max.y + 0.5 { return i }
        }
        return nil
    }

    /// The buildings whose bounds come within `margin` of a box.
    func buildings(near r: AABB, margin: Float = 0) -> [Int32] {
        let cell = CityStructure.gridCell
        var out = Set<Int32>()
        for z in Int32(((r.min.z - margin) / cell).rounded(.down))...Int32(((r.max.z + margin) / cell).rounded(.down)) {
            for x in Int32(((r.min.x - margin) / cell).rounded(.down))...Int32(((r.max.x + margin) / cell).rounded(.down)) {
                for i in grid[SIMD2(x, z)] ?? [] {
                    let b = buildings[Int(i)].bounds
                    if b.min.x <= r.max.x + margin && b.max.x >= r.min.x - margin && b.min.y <= r.max.y + margin && b.max.y >= r.min.y - margin
                        && b.min.z <= r.max.z + margin && b.max.z >= r.min.z - margin { out.insert(i) }
                }
            }
        }
        return out.sorted()
    }

    /// The slab bay of storey `s` of building `b` under a point (across), or nil.
    private func bay(_ b: StructureBuilding, storey s: Int, at p: float3) -> UInt32? {
        for id in b.parts {
            let pi = parts[Int(id) - 1]
            guard pi.kind == .slab, Int(pi.storey) == s else { continue }
            let r = bounds[Int(id) - 1]
            if p.x >= r.min.x - 0.05 && p.x <= r.max.x + 0.05 && p.z >= r.min.z - 0.05 && p.z <= r.max.z + 0.05 { return id }
        }
        return nil
    }

    /// The bay of a building's top floor (its flat roof, or what is under a pitched one) nearest a point on its roof,
    /// out to the edge and over it: what something put up on the roof rides on (a zipline's mast, the top of its cable).
    func roofBay(at p: float3) -> UInt32? {
        // (Looked for under it: the top of a mast is well over the roof.)
        guard let bi = building(at: p - float3(0, 1, 0), margin: 1.0) ?? building(at: p - float3(0, 4, 0), margin: 1.0) else { return nil }
        let b = buildings[Int(bi)]
        let top = b.base + Float(b.storeys) * b.fh
        guard b.storeys >= 1, p.y > top - 4, p.y < top + 5 else { return nil }
        var best: (id: UInt32, d: Float)?
        for id in b.parts {
            let pi = parts[Int(id) - 1]
            guard pi.kind == .slab, Int(pi.storey) == b.storeys - 1 else { continue }
            let r = bounds[Int(id) - 1]
            let dx = Swift.max(r.min.x - p.x, 0, p.x - r.max.x), dz = Swift.max(r.min.z - p.z, 0, p.z - r.max.z)
            if best == nil || dx * dx + dz * dz < best!.d { best = (id, dx * dx + dz * dz) }
        }
        return best?.id
    }

    /// The decorators' boxes and the props inside a building ride on the floor they stand on (the ground floor's stay
    /// put); what is fixed to the outside of a wall rides on that part of the wall; what is put up on a roof, the roof.
    private func assignRiders(_ city: CityModel) {
        let t = CityBuilder.wall
        func storey(_ b: StructureBuilding, _ y: Float) -> Int { Swift.min(b.storeys, Swift.max(0, Int(((y - b.base + 0.12) / b.fh).rounded(.down)))) }
        // Put up on a roof, out to its edge and over it: reaching over it, and not up from the ground beside it; with
        // `standing`, its foot on the roof (not far over it).
        func onRoof(_ lo: float3, _ hi: float3, standing: Bool = true) -> UInt32? {
            guard let id = roofBay(at: float3((lo.x + hi.x) * 0.5, hi.y, (lo.z + hi.z) * 0.5)) else { return nil }
            let b = buildings[Int(parts[Int(id) - 1].building)]
            let top = b.base + Float(b.storeys) * b.fh
            return hi.y > top + 0.2 && lo.y > top - 4 && (!standing || lo.y < top + 3) && lo.y > b.base + 0.5 ? id : nil
        }
        var riders = 0
        for i in city.boxes.indices where city.boxes[i].part == 0 {
            let box = city.boxes[i]
            let c = box.center
            var on: UInt32?
            if let bi = building(at: float3(c.x, box.min.y, c.z)) {
                let b = buildings[Int(bi)]
                if c.x > b.x0 + t * 0.5, c.x < b.x1 - t * 0.5, c.z > b.z0 + t * 0.5, c.z < b.z1 - t * 0.5 {
                    let s = storey(b, box.min.y)
                    if s >= 1 { on = bay(b, storey: s - 1, at: c) }
                }
            }
            // (Something small: a mast, a unit, a tank; not the next building's cornice.)
            if on == nil, box.max.x - box.min.x < 5, box.max.z - box.min.z < 5 { on = onRoof(box.min, box.max) }
            guard let on else { continue }
            city.boxes[i].part = on | PartID.rider
            riders += 1
        }
        var props = 0
        for i in city.props.indices {
            let p = city.props[i]
            guard let bi = building(at: p.position, margin: 1.0) else { continue }
            let b = buildings[Int(bi)]
            let q = p.position
            if q.x > b.x0 + t * 0.5, q.x < b.x1 - t * 0.5, q.z > b.z0 + t * 0.5, q.z < b.z1 - t * 0.5 {
                let s = storey(b, q.y)
                guard s >= 1, let on = bay(b, storey: s - 1, at: q) else { continue }
                riderProps[on, default: []].append(Int32(i))
                props += 1
            } else if q.y > b.base + 0.4 {
                // On the outside of a wall: the part of the wall it is in front of.
                for id in b.parts where parts[Int(id) - 1].kind.isWall && parts[Int(id) - 1].side < 4 {
                    let r = bounds[Int(id) - 1]
                    let grown = CityStructure.zone(r, side: parts[Int(id) - 1].side, reach: 1.0)
                    if grown.contains(q) {
                        riderProps[id, default: []].append(Int32(i))
                        props += 1
                        break
                    }
                }
            }
        }
        var beams = 0
        for i in city.beams.indices where city.beams[i].part == 0 {
            let bm = city.beams[i]
            let low = bm.a.y <= bm.b.y ? bm.a : bm.b, high = bm.a.y <= bm.b.y ? bm.b : bm.a
            var on: UInt32?
            if let bi = building(at: low + float3(0, 0.05, 0)) {
                let b = buildings[Int(bi)]
                if low.x > b.x0 + t * 0.5, low.x < b.x1 - t * 0.5, low.z > b.z0 + t * 0.5, low.z < b.z1 - t * 0.5 {
                    let s = storey(b, low.y)
                    if s >= 1 { on = bay(b, storey: s - 1, at: low) }
                }
            }
            // On a roof, or a cable from a roof down to the ground: the roof it hangs from. (Not a lamp post beside it,
            // up from the ground.)
            if on == nil, let id = onRoof(high, high, standing: false) {
                let base = buildings[Int(parts[Int(id) - 1].building)].base
                if bm.walk == .cable || low.y > base + 0.5 { on = id }
            }
            guard let on else { continue }
            city.beams[i].part = on | PartID.rider
            beams += 1
        }
        print("structure: \(buildings.count) buildings, \(parts.count) parts; \(riders) boxes, \(beams) beams and \(props) props ride on them")
    }

    /// Each piece of the facades' dressing (a sill, a frame, a sign, trim) goes with the part of the outside wall it is
    /// fixed to: the one whose stretch of wall it is in front of. Once the facades are planned.
    func assignFacades(_ city: CityModel) {
        guard let set = city.facades else { return }
        func owner(_ p: float3) -> UInt32 {
            guard let bi = building(at: p, margin: 1.4) else { return 0 }
            let b = buildings[Int(bi)]
            var best: UInt32 = 0
            var bestD: Float = .greatestFiniteMagnitude
            for id in b.parts {
                let pi = parts[Int(id) - 1]
                guard pi.kind.isWall, pi.side < 4 else { continue }
                let r = bounds[Int(id) - 1]
                guard r.min.x <= r.max.x else { continue }
                let z = CityStructure.zone(AABB(min: r.min - float3(0, 0.05, 0), max: r.max + float3(0, 0.6, 0)), side: pi.side, reach: 1.3)
                guard z.contains(p) else { continue }
                let d = simd_length(p - simd_clamp(p, r.min, r.max))
                if d < bestD {
                    bestD = d
                    best = id
                }
            }
            return best
        }
        var pieces = 0, boxes = 0
        for i in set.pieces.indices {
            let id = owner(set.pieces[i].origin + float3(0, 0.05, 0))
            set.pieces[i].part = id
            if id != 0 { pieces += 1 }
        }
        for i in set.boxes.indices {
            let b = set.boxes[i]
            let id = owner((b.min + b.max) * 0.5)
            set.boxes[i].part = id
            if id != 0 { boxes += 1 }
        }
        print("structure: \(pieces) of \(set.pieces.count) facade pieces and \(boxes) of \(set.boxes.count) trim blocks go with a part of a wall")
    }

    /// A part's place in its building (what goes on the wire), and back.
    @inline(__always) func local(_ id: UInt32) -> UInt16 { UInt16(truncatingIfNeeded: id - buildings[Int(building(of: id))].parts.lowerBound) }
    @inline(__always) func id(building b: Int32, local: UInt16) -> UInt32? {
        guard b >= 0, Int(b) < buildings.count else { return nil }
        let id = buildings[Int(b)].parts.lowerBound + UInt32(local)
        return id < buildings[Int(b)].parts.upperBound ? id : nil
    }

    /// A wall part's bounds grown out across the wall both ways by `reach`: what is fixed to it (sills, frames, trim, a
    /// sign) lies in that.
    static func zone(_ r: AABB, side: UInt8, reach: Float) -> AABB {
        var z = r
        if side == 0 || side == 1 {
            z.min.z -= reach
            z.max.z += reach
        } else {
            z.min.x -= reach
            z.max.x += reach
        }
        return z
    }

    /// Where a wall part's dressing lies (`zone`), or nil for any other part.
    func dressingZone(_ id: UInt32) -> AABB? {
        let p = info(id)
        guard p.kind.isWall, p.side < 4 else { return nil }
        let r = bounds(id)
        guard r.min.x <= r.max.x else { return nil }
        return CityStructure.zone(r, side: p.side, reach: WallHole.reach + 0.1)
    }

    /// The city boxes of each part of building `b`, its riders' too, by part id.
    func boxes(of b: Int32, in city: CityModel) -> [UInt32: [Int32]] {
        lock.lock()
        if let l = boxLists[b] {
            lock.unlock()
            return l
        }
        lock.unlock()
        let bd = buildings[Int(b)]
        var out: [UInt32: [Int32]] = [:]
        let r = AABB(min: bd.bounds.min - 1, max: bd.bounds.max + 1)
        var seen = Set<Int>()
        var z = r.min.z
        while z <= r.max.z + CityModel.chunkSize {
            var x = r.min.x
            while x <= r.max.x + CityModel.chunkSize {
                let c = city.chunkIndex(Swift.min(x, r.max.x), Swift.min(z, r.max.z))
                if seen.insert(c).inserted {
                    for i in city.chunks[c].boxes {
                        let id = PartID.id(city.boxes[i].part)
                        if id >= bd.parts.lowerBound && id < bd.parts.upperBound { out[id, default: []].append(Int32(i)) }
                    }
                }
                x += CityModel.chunkSize
            }
            z += CityModel.chunkSize
        }
        lock.lock()
        boxLists[b] = out
        lock.unlock()
        return out
    }

    /// What holds up each part of building `b`, worked out once.
    func graph(_ b: Int32) -> SupportGraph {
        lock.lock()
        if let g = graphs[b] {
            lock.unlock()
            return g
        }
        lock.unlock()
        let g = SupportGraph(self, building: b)
        lock.lock()
        graphs[b] = g
        lock.unlock()
        return g
    }
}

/// What holds up each part of a building: for each, the ways it can be held up (any one will do), each a list of
/// places that must all have something standing (any one of the parts listed there will do). A part on the ground needs
/// nothing.
struct SupportGraph {
    let building: Int32
    let first: UInt32
    /// By the part's place in its building (id - `first`).
    let grounded: [Bool]
    let ways: [[[[Int32]]]]
    /// Whether the part has any boxes at all.
    let real: [Bool]
    /// Parts that nothing was found holding up even with the building whole (a corner the rules don't reach): they
    /// count as on the ground, so nothing comes down that was never hit. Kept to report.
    let orphans: [UInt32]

    var count: Int { grounded.count }

    init(_ s: CityStructure, building bi: Int32) {
        building = bi
        let b = s.buildings[Int(bi)]
        first = b.parts.lowerBound
        let n = Int(b.parts.upperBound - b.parts.lowerBound)
        let ids = Array(b.parts)
        let info = ids.map { s.info($0) }
        let box = ids.map { s.bounds($0) }
        let real = box.map { $0.min.x <= $0.max.x }
        self.real = real
        // Across the building (b) and along it (a).
        let aAx = b.alongX ? 0 : 2, bAx = b.alongX ? 2 : 0
        func axis(_ p: PartInfo) -> Int { p.side == 0 || p.side == 1 ? 0 : p.side == 2 || p.side == 3 ? 2 : aAx }
        func touching(_ p: AABB, _ q: AABB, _ e: Float) -> Bool {
            p.min.x <= q.max.x + e && q.min.x <= p.max.x + e && p.min.y <= q.max.y + e && q.min.y <= p.max.y + e
                && p.min.z <= q.max.z + e && q.min.z <= p.max.z + e
        }
        func overlapXZ(_ p: AABB, _ q: AABB, _ m: Float) -> Bool {
            Swift.min(p.max.x, q.max.x) - Swift.max(p.min.x, q.min.x) > m && Swift.min(p.max.z, q.max.z) - Swift.max(p.min.z, q.min.z) > m
        }
        func overlapY(_ p: AABB, _ q: AABB) -> Float { Swift.min(p.max.y, q.max.y) - Swift.max(p.min.y, q.min.y) }
        var grounded = [Bool](repeating: false, count: n)
        var ways = [[[[Int32]]]](repeating: [], count: n)
        let bMid = b.alongX ? (b.z0 + b.z1) * 0.5 : (b.x0 + b.x1) * 0.5
        for k in 0..<n where real[k] {
            let p = info[k], P = box[k]
            switch p.kind {
            case .foundation:
                grounded[k] = true
            case .pier, .spandrel, .divider:
                // What is over and under an opening (a spandrel) spans it from the piers either side: it stays up on both
                // of them, or on what is under it tied into one of them; on the ground floor, a sill standing on the
                // floor needs only one. A pier or an inside wall stands on the ground floor, or on what is under it; over
                // a gap, the two beside it bridge it (an arch), but not two gaps in a row.
                if p.storey == 0 && p.kind != .spandrel {
                    grounded[k] = true
                    continue
                }
                var below: [Int32] = [], low: [Int32] = [], high: [Int32] = []
                let ax = axis(p)
                for j in 0..<n where j != k && real[j] {
                    let q = info[j], Q = box[j]
                    if abs(Q.max.y - P.min.y) <= 0.06 && overlapXZ(P, Q, 0.02)
                        && (q.kind.isWall || q.kind == .slab || q.kind == .foundation) { below.append(Int32(j)) }
                    if q.kind.isWall && Int(q.storey) == Int(p.storey) && touching(P, Q, 0.02) && overlapY(P, Q) > 0.3 {
                        if Q.max[ax] <= P.min[ax] + 0.02 { low.append(Int32(j)) } else if Q.min[ax] >= P.max[ax] - 0.02 { high.append(Int32(j)) }
                    }
                }
                if p.kind == .spandrel {
                    let side = low + high
                    if !low.isEmpty && !high.isEmpty { ways[k].append([low, high]) }
                    if p.storey == 0 && P.min.y <= b.base + 0.1 {
                        if !side.isEmpty { ways[k].append([side]) }
                    } else if !below.isEmpty && !side.isEmpty {
                        ways[k].append([side, below])
                    }
                    continue
                }
                if !below.isEmpty { ways[k].append([below]) }
                if !low.isEmpty && !high.isEmpty { ways[k].append([low, high]) }
            case .slab:
                var b0: [Int32] = [], b1: [Int32] = [], a0: [Int32] = [], a1: [Int32] = [], mid: [Int32] = []
                for j in 0..<n where j != k && real[j] {
                    let q = info[j], Q = box[j]
                    if q.kind.isWall && Int(q.storey) == Int(p.storey) {
                        if abs(Q.max.y - P.min.y) <= 0.06 && overlapXZ(P, Q, 0.02) {
                            // Bearing from under it: the wall down its middle.
                            mid.append(Int32(j))
                        } else if touching(P, Q, 0.03) && Q.max.y >= P.max.y - 0.06 && Q.min.y < P.min.y {
                            if Q.max[bAx] <= P.min[bAx] + 0.03 { b0.append(Int32(j)) }
                            else if Q.min[bAx] >= P.max[bAx] - 0.03 { b1.append(Int32(j)) }
                            else if Q.max[aAx] <= P.min[aAx] + 0.03 { a0.append(Int32(j)) }
                            else if Q.min[aAx] >= P.max[aAx] - 0.03 { a1.append(Int32(j)) }
                        }
                    } else if q.kind == .slab && q.storey == p.storey && touching(P, Q, 0.02) {
                        if Q.max[aAx] <= P.min[aAx] + 0.02 { a0.append(Int32(j)) } else if Q.min[aAx] >= P.max[aAx] - 0.02 { a1.append(Int32(j)) }
                    }
                }
                if !b0.isEmpty && !b1.isEmpty { ways[k].append([b0, b1]) }
                if !b0.isEmpty && !mid.isEmpty { ways[k].append([b0, mid]) }
                if !mid.isEmpty && !b1.isEmpty { ways[k].append([mid, b1]) }
                if !a0.isEmpty && !a1.isEmpty { ways[k].append([a0, a1]) }
            case .stair:
                if p.storey == 0 {
                    grounded[k] = true
                    continue
                }
                var foot: [Int32] = []
                for j in 0..<n where j != k && real[j] {
                    let q = info[j], Q = box[j]
                    if q.kind == .slab && Int(q.storey) == Int(p.storey) - 1 && overlapXZ(P, Q, 0.05)
                        && Q.max.y >= P.min.y - 0.15 && Q.max.y <= P.min.y + 0.35 { foot.append(Int32(j)) }
                }
                if !foot.isEmpty { ways[k].append([foot]) }
            case .roof:
                var e0: [Int32] = [], e1: [Int32] = [], low: [Int32] = [], high: [Int32] = []
                for j in 0..<n where j != k && real[j] {
                    let q = info[j], Q = box[j]
                    if q.kind.isWall && q.side < 4 && abs(Q.max.y - P.min.y) <= 0.06 && overlapXZ(P, Q, 0.02) {
                        if (Q.min[bAx] + Q.max[bAx]) * 0.5 < bMid { e0.append(Int32(j)) } else { e1.append(Int32(j)) }
                    } else if q.kind == .roof && touching(P, Q, 0.02) {
                        if Q.max[aAx] <= P.min[aAx] + 0.02 { low.append(Int32(j)) } else if Q.min[aAx] >= P.max[aAx] - 0.02 { high.append(Int32(j)) }
                    }
                }
                if !e0.isEmpty && !e1.isEmpty { ways[k].append([e0, e1]) }
                if !low.isEmpty && !high.isEmpty { ways[k].append([low, high]) }
            case .roofUnit:
                var on: [Int32] = []
                for j in 0..<n where j != k && real[j] {
                    let q = info[j], Q = box[j]
                    if q.kind == .slab && abs(Q.max.y - P.min.y) <= 0.06 && overlapXZ(P, Q, 0.02) { on.append(Int32(j)) }
                }
                if !on.isEmpty { ways[k].append([on]) }
            }
        }
        // Whatever the rules find nothing under with the building whole stands as if on the ground.
        var orphans: [UInt32] = []
        let up = SupportGraph.fixpoint(grounded: grounded, ways: ways, isDown: real.map { !$0 })
        for k in 0..<n where real[k] && !up[k] {
            grounded[k] = true
            orphans.append(first + UInt32(k))
        }
        self.grounded = grounded
        self.ways = ways
        self.orphans = orphans
    }

    /// What can be reached from the ground: least fixpoint, so parts that only hold each other up fall together.
    private static func fixpoint(grounded: [Bool], ways: [[[[Int32]]]], isDown: [Bool]) -> [Bool] {
        let n = grounded.count
        var up = [Bool](repeating: false, count: n)
        var changed = true
        while changed {
            changed = false
            for k in 0..<n where !up[k] && !isDown[k] {
                if grounded[k] || ways[k].contains(where: { way in way.allSatisfy { place in place.contains { up[Int($0)] } } }) {
                    up[k] = true
                    changed = true
                }
            }
        }
        return up
    }

    /// What still stands, given what is down (by id): what the ground holds up, and whatever is held up by that,
    /// and so on. A part none of whose ways is met by standing parts has nothing left holding it up.
    func standing(down: (UInt32) -> Bool) -> [Bool] {
        let n = count
        var isDown = [Bool](repeating: false, count: n)
        for k in 0..<n { isDown[k] = !real[k] || down(first + UInt32(k)) }
        return SupportGraph.fixpoint(grounded: grounded, ways: ways, isDown: isDown)
    }

    /// The parts (by id) not down that nothing holds up any more.
    func unsupported(down: (UInt32) -> Bool) -> [UInt32] {
        let up = standing(down: down)
        return (0..<count).compactMap { k in real[k] && !up[k] && !down(first + UInt32(k)) ? first + UInt32(k) : nil }
    }
}
