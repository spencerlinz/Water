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
    /// A section of a tower (`CityBuilder.tower`): a few storeys of it, ten metres or so across.
    case block
    /// A column of a bridge (an overpass's), from the ground to under its deck.
    case column
    /// A span of a bridge's deck, from one row of its columns to the next.
    case deck
    /// Something out in the open on its own: a stack of crates, a barrier, a container, a bench (`StructurePieces.swift`).
    case piece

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
        case .block: return "tower section"
        case .column: return "column"
        case .deck: return "deck span"
        case .piece: return "piece"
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
    /// The outside wall it is in (`Side` order: north, south, west, east), 4 for an inside wall; for a flight of stairs
    /// 5 if it climbs along the building (x or z, whichever the building is longer along) and 6 if back; for a span of
    /// a bridge's deck, bits: 1 if its near end along the bridge rests on the ground (an embankment, a retaining wall)
    /// rather than on columns, 2 its far end; 255 for none.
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
    /// A tower (`CityBuilder.tower`): no insides, sections of it (`PartKind.block`) a few storeys high each (`fh`, and
    /// `storeys` of them).
    var tower = false
    /// The top of its walls: its roof, under any parapet or crown.
    var roofTop: Float = 0
    /// A bridge (an overpass): its decks in spans (`PartKind.deck`) on rows of columns (`PartKind.column`), its
    /// foundation where it comes down to the ground. Nobody goes in it, so it is no building to be in (`building(at:)`);
    /// `base` is the lowest ground under it, and what of it comes down lands on the ground.
    var bridge = false
    /// Something out in the open (`StructurePieces.swift`): its foundation is the ground, and its one part all of it.
    /// Nobody is in it, so it is no building to be in either; it breaks where it stands, and leaves no heap.
    var piece = false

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
    /// The faces a tower's sections are cut from (`frames`), and which each section's is, by part id: its windows are
    /// drawn as if it were still the one box (`CityMesher`).
    var frames: [AABB] = []
    var partFrame: [UInt32: Int32] = [:]
    /// The street lights (`StreetLights.swift`), as they come; each a piece of its own once the city is built.
    var lights: [StreetLight] = []
    /// What the map puts up as a fixture, left whole: never a piece (`CityBuilder.fixture`).
    var keep: [AABB] = []
    /// The props that go with each piece, by its part's id; and those that are one by themselves, with their bounds and
    /// what they are made of (`addPieces`).
    var pieceRiders: [UInt32: [Int32]] = [:]
    var pieceProps: [UInt32: (bounds: AABB, mat: CityMat)] = [:]

    mutating func add(_ p: PartInfo) -> UInt32 {
        parts.append(p)
        return UInt32(parts.count)
    }

    mutating func beginBuilding(x0: Float, x1: Float, z0: Float, z1: Float, base: Float, fh: Float, storeys: Int, alongX: Bool, wallMat: CityMat,
                                tower: Bool = false, bridge: Bool = false, piece: Bool = false) -> Int32 {
        let next = UInt32(parts.count + 1)
        var b = StructureBuilding(x0: x0, x1: x1, z0: z0, z1: z1, base: base, fh: fh, storeys: storeys, alongX: alongX, wallMat: wallMat,
                                  parts: next..<next)
        b.tower = tower
        b.bridge = bridge
        b.piece = piece
        buildings.append(b)
        return Int32(buildings.count - 1)
    }

    mutating func endBuilding(roofTop: Float, storeys: Int? = nil) {
        guard !buildings.isEmpty else { return }
        buildings[buildings.count - 1].parts = buildings[buildings.count - 1].parts.lowerBound..<UInt32(parts.count + 1)
        buildings[buildings.count - 1].roofTop = roofTop
        if let n = storeys { buildings[buildings.count - 1].storeys = n }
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
    /// For `--float-test` (set before the map is made): how each thing up in or by a building came to go with what it
    /// goes with (`attachByContact`), by its kind (box, beam, facade piece, trim, prop) and place: 1 a facade's piece
    /// on its own wall, 2 stood on a part, 3 stood on what is on the ground, 4 hung on a part, 5 with what it stands on
    /// or hangs from, 6 failing that the part it touches or was given, 7 with what that goes with; and, over 8 bits,
    /// how many loose things it stood on.
    static var keepAttachReasons = false
    private(set) var attachReasons: [Int64: UInt16] = [:]
    /// The landmarks' shapes for collision (`World.props`: a dome up on a building) that go with a part, by the part.
    private(set) var riderShapes: [UInt32: [Int]] = [:]
    /// The face each section of a tower was cut from (`StructureRecorder.frames`).
    private let frames: [AABB]
    private let partFrame: [UInt32: Int32]
    /// The street lights (`StreetLights.swift`).
    let lights: StreetLightField
    /// How much of a tower section is what it is built of (floors, columns, its skin), not the space in it.
    static let blockSolidity: Float = 0.15
    /// How much of a bridge's deck is concrete: box girders under a slab, not solid through.
    static let deckSolidity: Float = 0.45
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
    init(city: CityModel, recorder built: StructureRecorder) {
        // What is out in the open, each a piece of its own.
        var recorder = built
        recorder.addPieces(city)
        parts = recorder.parts
        buildings = recorder.buildings
        frames = recorder.frames
        partFrame = recorder.partFrame
        lights = StreetLightField(recorder.lights, city: city)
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
            if parts[k].kind == .block { v *= CityStructure.blockSolidity }
            if parts[k].kind == .deck { v *= CityStructure.deckSolidity }
            volume[k] += v
            if v > biggest[k] {
                biggest[k] = v
                material[k] = b.mat
            }
        }
        // A prop that is a piece by itself: round it, and about half of that is what it is made of.
        for (id, q) in recorder.pieceProps {
            let k = Int(id) - 1
            bounds[k] = q.bounds
            let s = q.bounds.max - q.bounds.min
            volume[k] = s.x * s.y * s.z * 0.5
            material[k] = q.mat
        }
        // A piece is much of it air: a container's walls round its hold, a crate's boards, though its stand-in for
        // collision may be one block. What it weighs is what it is made of: no more than so much of what is round it.
        for k in parts.indices where parts[k].kind == .piece {
            let r = bounds[k]
            guard r.min.x <= r.max.x else { continue }
            let s = r.max - r.min
            volume[k] = Swift.min(volume[k], s.x * s.y * s.z * CityStructure.pieceSolidity(material[k]))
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
            // (A square either side of it: whatever is within sixteen metres of it finds it. Rounded down, west and
            // south of the middle of the map too.)
            for z in Int32(((b.z0 - 1) / cell).rounded(.down)) - 1...Int32(((b.z1 + 1) / cell).rounded(.down)) + 1 {
                for x in Int32(((b.x0 - 1) / cell).rounded(.down)) - 1...Int32(((b.x1 + 1) / cell).rounded(.down)) + 1 { grid[SIMD2(x, z), default: []].append(Int32(i)) }
            }
        }
        assignRiders(city)
        for (id, list) in recorder.pieceRiders { riderProps[id, default: []].append(contentsOf: list) }
    }

    /// How much of a piece out in the open is what it is made of, by what that is: a crate's boards and the gaps
    /// between, a container's or a wagon's steel round its hold, a barrier's concrete all the way through.
    static func pieceSolidity(_ m: CityMat) -> Float {
        switch m {
        case .steel, .metal, .iron, .wagon, .white: return 0.08
        case .wood, .linen, .roof: return 0.45
        case .concrete, .brick, .sootbrick, .cinder, .ashlar, .dressed, .sandstone, .flagstone, .rock, .pavers, .sidewalk: return 0.85
        default: return 0.5
        }
    }

    /// The face a tower's section was cut from: what its windows are drawn against.
    @inline(__always) func frame(of id: UInt32) -> AABB? {
        guard Int(id) <= parts.count, parts[Int(id) - 1].kind == .block, let f = partFrame[id] else { return nil }
        return frames[Int(f)]
    }

    /// The building whose footprint (grown by `margin`) a point is in, between its foundation and the top of it. (Not
    /// a bridge: nobody is in one.)
    func building(at p: float3, margin: Float = 0) -> Int32? {
        let cell = CityStructure.gridCell
        for i in grid[SIMD2(Int32((p.x / cell).rounded(.down)), Int32((p.z / cell).rounded(.down)))] ?? [] {
            let b = buildings[Int(i)]
            if !b.bridge && !b.piece && p.x >= b.x0 - margin && p.x <= b.x1 + margin && p.z >= b.z0 - margin && p.z <= b.z1 + margin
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
        if b.tower { return p.y > b.roofTop - 4 ? sectionUnder(b, p, reach: 2) : nil }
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

    /// The highest section of tower `b` whose top is at or under `p`, under it or within `reach` of it across: what
    /// something put up on the tower's roof rides on.
    func sectionUnder(_ b: StructureBuilding, _ p: float3, reach: Float) -> UInt32? {
        var best: (id: UInt32, top: Float, d: Float)?
        for id in b.parts where parts[Int(id) - 1].kind == .block {
            let r = bounds[Int(id) - 1]
            guard r.min.x <= r.max.x, r.max.y <= p.y + 0.3 else { continue }
            let dx = Swift.max(r.min.x - p.x, 0, p.x - r.max.x), dz = Swift.max(r.min.z - p.z, 0, p.z - r.max.z)
            guard dx <= reach, dz <= reach else { continue }
            let d = dx * dx + dz * dz
            if let o = best, r.max.y < o.top - 0.05 || (r.max.y <= o.top + 0.05 && d >= o.d) { continue }
            best = (id, r.max.y, d)
        }
        return best?.id
    }

    /// What is on a tower's roof (its parapet, a plant room, the crown's fins and masts) at `p`: the section under it.
    private func onTower(_ p: float3) -> UInt32? {
        guard let bi = building(at: p, margin: 1.0) else { return nil }
        let b = buildings[Int(bi)]
        guard b.tower, p.y >= b.roofTop - 0.5 else { return nil }
        return sectionUnder(b, p, reach: 1.0)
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
            var on: UInt32? = onTower(float3(c.x, box.min.y, c.z))
            if on == nil, let bi = building(at: float3(c.x, box.min.y, c.z)) {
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
            if let on = onTower(p.position) {
                riderProps[on, default: []].append(Int32(i))
                props += 1
                continue
            }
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
            var on: UInt32? = onTower(low + float3(0, 0.05, 0))
            if on == nil, let bi = building(at: low + float3(0, 0.05, 0)) {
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
        // Then all of it, whatever it was given, goes with what it touches.
        defer { attachByContact(city) }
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

    /// Whatever is up off the ground in, on or by a building goes by its weight: with the part it stands on, or with
    /// what that goes with (a lamp on a desk: the floor under the desk); what stands on nothing (fixed to a wall, hung
    /// from a ceiling) with the part it touches, or the one that what it hangs from touches (a gutter at the eaves, an
    /// awning, a billboard and its legs, a water tank up on its stilts, a fire escape's ladder, a lamp hung from a
    /// ceiling). What was given a part it doesn't stand on, or none, would otherwise be left in the air once the part
    /// that held it came down (`--float-test`). Once the facades are planned: boxes, beams, props and the facades'
    /// pieces and trim, the same on every Mac.
    private func attachByContact(_ city: CityModel) {
        let t0 = Date()
        let touch: Float = 0.1
        let set = city.facades
        struct Loose {
            var box: AABB
            var kind: UInt8
            var index: Int32
            var part: UInt32
            /// Goes with the part it was given, whatever it touches.
            var fixed = false
        }
        func up(_ b: AABB) -> Bool? { upByBuilding(b, city: city) }
        // (And whatever was given a part, up or not: a counter in the street in front of a wall holds up what is on it.
        // What is on the ground by a building, not given a part, holds up what stands on it: a bench's seat on its legs.)
        var found: [Loose] = []
        var onGround: [AABB] = []
        for (i, b) in city.boxes.enumerated() {
            if PartID.isRider(b.part) {
                found.append(Loose(box: b.aabb, kind: 0, index: Int32(i), part: PartID.id(b.part)))
            } else if b.part == 0, let u = up(b.aabb) {
                if u { found.append(Loose(box: b.aabb, kind: 0, index: Int32(i), part: 0)) } else { onGround.append(b.aabb) }
            }
        }
        // (Not a zipline's cable: what is round it, over a hundred metres from end to end, is no shape of it. It goes
        // with its zipline, `AustinMap`.)
        for (i, bm) in city.beams.enumerated() where bm.walk != .cable {
            let box = AABB(min: simd_min(bm.a, bm.b) - bm.radius, max: simd_max(bm.a, bm.b) + bm.radius)
            if bm.part != 0 {
                found.append(Loose(box: box, kind: 1, index: Int32(i), part: PartID.id(bm.part)))
            } else if let u = up(box) {
                if u { found.append(Loose(box: box, kind: 1, index: Int32(i), part: 0)) } else { onGround.append(box) }
            }
        }
        if let set {
            for (i, p) in set.pieces.enumerated() {
                guard let box = FacadeShapes.placed(p), let u = up(box) else { continue }
                // (A shop front comes down to the pavement and is let into its wall all the same: what hangs on it, a sign
                // or a menu board, goes with that wall.)
                let front = !u && p.part != 0 && p.module.windowUnit != nil
                if u || front { found.append(Loose(box: box, kind: 2, index: Int32(i), part: p.part, fixed: front)) }
            }
            for (i, b) in set.boxes.enumerated() {
                let box = AABB(min: b.min, max: b.max)
                if up(box) == true { found.append(Loose(box: box, kind: 3, index: Int32(i), part: b.part)) }
            }
        }
        // The props up off the ground, as drawn, with the part they were given by where they are (`assignRiders`).
        var propOwner: [Int32: UInt32] = [:]
        for (id, ps) in riderProps { for q in ps { propOwner[q] = id } }
        // (Each model's shape fitted once, all at the same time, as for collision.)
        let names = Array(Set(city.props.map { city.propModels[Int($0.model)] })).sorted()
        DispatchQueue.concurrentPerform(iterations: names.count) { k in _ = CityModel.localShape(names[k]) }
        for i in city.props.indices {
            var box: AABB?
            if let u = city.uprightProp(i), let f = u.first {
                box = u.dropFirst().reduce(f.bounds) { AABB(min: simd_min($0.min, $1.bounds.min), max: simd_max($0.max, $1.bounds.max)) }
            } else if let d = city.drawnProp(i) {
                box = d.bounds
            }
            guard let box else { continue }
            if let owner = propOwner[Int32(i)] {
                found.append(Loose(box: box, kind: 4, index: Int32(i), part: owner))
            } else if let u = up(box) {
                if u { found.append(Loose(box: box, kind: 4, index: Int32(i), part: 0)) } else { onGround.append(box) }
            }
        }
        let loose = found
        let tFound = Date()
        let cell: Float = 4
        @inline(__always) func key(_ x: Float, _ z: Float) -> SIMD2<Int32> { SIMD2(Int32((x / cell).rounded(.down)), Int32((z / cell).rounded(.down))) }
        func cells(_ b: AABB, _ body: (SIMD2<Int32>) -> Void) {
            let a = key(b.min.x - touch, b.min.z - touch), c = key(b.max.x + touch, b.max.z + touch)
            for z in a.y...c.y { for x in a.x...c.x { body(SIMD2(x, z)) } }
        }
        @inline(__always) func touching(_ a: AABB, _ b: AABB) -> Bool {
            a.min.x <= b.max.x + touch && b.min.x <= a.max.x + touch && a.min.y <= b.max.y + touch && b.min.y <= a.max.y + touch
                && a.min.z <= b.max.z + touch && b.min.z <= a.max.z + touch
        }
        // Standing on it: its foot on the top of the other (or sunk a little into it: a shrub in a planter), across
        // from it.
        @inline(__always) func rests(_ a: AABB, on b: AABB) -> Bool {
            abs(b.max.y - a.min.y) <= touch * 1.5 && a.min.x < b.max.x - 0.02 && b.min.x < a.max.x - 0.02 && a.min.z < b.max.z - 0.02 && b.min.z < a.max.z - 0.02
        }
        // The parts' own boxes, by four-metre squares (not the outside as seen from afar, which goes with the foundation
        // and takes in everything in the building).
        var ownGrid: [SIMD2<Int32>: [Int32]] = [:]
        for (i, b) in city.boxes.enumerated() where b.part != 0 && !PartID.isRider(b.part) && b.flags & CityBox.shell == 0 {
            cells(b.aabb) { ownGrid[$0, default: []].append(Int32(i)) }
        }
        let own = ownGrid
        // Of the parts each touches: the one it stands on (its own part first, then one under its middle, so a car
        // across the joint of two spans goes with the one it is mostly on; then the first by id), and the one it touches
        // otherwise (its own part first, then the first by id).
        var onPart = [UInt32](repeating: 0, count: loose.count)
        var byPart = [UInt32](repeating: 0, count: loose.count)
        let cityBoxes = city.boxes
        onPart.withUnsafeMutableBufferPointer { on in
            byPart.withUnsafeMutableBufferPointer { by in
                DispatchQueue.concurrentPerform(iterations: (loose.count + 1023) / 1024) { c in
                    for k in (c * 1024)..<Swift.min(loose.count, (c + 1) * 1024) {
                        let a = loose[k].box, mine = loose[k].part
                        let mid = (a.min + a.max) * 0.5
                        var bestOn: (Int, Int, UInt32)?, bestBy: (Int, UInt32)?
                        cells(a) { sq in
                            for j in own[sq] ?? [] {
                                let b = cityBoxes[Int(j)]
                                guard touching(a, b.aabb) else { continue }
                                let id = PartID.id(b.part)
                                let rank = (id == mine ? 0 : 1, id)
                                if rests(a, on: b.aabb) {
                                    let under = mid.x >= b.aabb.min.x && mid.x <= b.aabb.max.x && mid.z >= b.aabb.min.z && mid.z <= b.aabb.max.z
                                    let r = (rank.0, under ? 0 : 1, id)
                                    if bestOn == nil || r < bestOn! { bestOn = r }
                                } else if bestBy == nil || rank < bestBy! { bestBy = rank }
                            }
                        }
                        on[k] = bestOn?.2 ?? 0
                        by[k] = bestBy?.1 ?? 0
                    }
                }
            }
        }
        // Each goes with what holds it up. A piece of a facade, with the wall it is fixed to while it touches it; anything
        // else, with the part it stands on.
        var anchor = [UInt32](repeating: 0, count: loose.count)
        var why = [UInt16](repeating: 0, count: loose.count)
        for k in loose.indices {
            let l = loose[k]
            if l.fixed || (l.kind == 2 || l.kind == 3) && l.part != 0 && (onPart[k] == l.part || byPart[k] == l.part) {
                anchor[k] = l.part
                why[k] = 1
            } else if onPart[k] != 0 {
                anchor[k] = onPart[k]
                why[k] = 2
            }
        }
        let direct = anchor.reduce(0) { $0 + ($1 != 0 ? 1 : 0) }
        let tParts = Date()
        // The rest: what stands on other loose things goes with what they go with (a lamp on a desk: the floor the desk
        // is on); what stands on nothing (fixed to a wall, hung from a ceiling), with the part it touches, or failing that
        // what it hangs from; a step at a time out from those that are settled.
        var looseGrid: [SIMD2<Int32>: [Int32]] = [:]
        for (k, l) in loose.enumerated() { cells(l.box) { looseGrid[$0, default: []].append(Int32(k)) } }
        let byCell = looseGrid
        let waiting = loose.indices.filter { anchor[$0] == 0 }
        var groundGrid: [SIMD2<Int32>: [Int32]] = [:]
        for (j, g) in onGround.enumerated() { cells(g) { groundGrid[$0, default: []].append(Int32(j)) } }
        let groundCells = groundGrid, groundBoxes = onGround
        var under = [[Int32]](repeating: [], count: waiting.count)
        var near = [[Int32]](repeating: [], count: waiting.count)
        var standsOnGround = [Bool](repeating: false, count: waiting.count)
        under.withUnsafeMutableBufferPointer { un in
            near.withUnsafeMutableBufferPointer { ne in
                standsOnGround.withUnsafeMutableBufferPointer { sg in
                    DispatchQueue.concurrentPerform(iterations: (waiting.count + 1023) / 1024) { c in
                        for n in (c * 1024)..<Swift.min(waiting.count, (c + 1) * 1024) {
                            let k = waiting[n], a = loose[k].box
                            var hits = Set<Int32>()
                            var grounded = false
                            cells(a) { sq in
                                for j in byCell[sq] ?? [] where Int(j) != k && touching(a, loose[Int(j)].box) { hits.insert(j) }
                                if !grounded { grounded = (groundCells[sq] ?? []).contains { touching(a, groundBoxes[Int($0)]) && rests(a, on: groundBoxes[Int($0)]) } }
                            }
                            let sorted = hits.sorted()
                            ne[n] = sorted
                            un[n] = sorted.filter { rests(a, on: loose[Int($0)].box) }
                            sg[n] = grounded
                        }
                    }
                }
            }
        }
        let tLoose = Date()
        // Standing on what is on the ground: it stays (and so does what stands on it). Hung on a part: settled now.
        let ground = UInt32.max
        for (n, k) in waiting.enumerated() {
            why[k] = UInt16(Swift.min(under[n].count, 255)) << 8
            if standsOnGround[n] {
                anchor[k] = ground
                why[k] |= 3
            }
        }
        for (n, k) in waiting.enumerated() where anchor[k] == 0 && under[n].isEmpty && byPart[k] != 0 {
            anchor[k] = byPart[k]
            why[k] |= 4
        }
        var steps = 0
        func spread(_ code: UInt16) {
            while true {
                var given: [(Int, UInt32)] = []
                for (n, k) in waiting.enumerated() where anchor[k] == 0 {
                    let from = under[n].isEmpty ? near[n] : under[n]
                    if let j = from.first(where: { anchor[Int($0)] != 0 }) { given.append((k, anchor[Int(j)])) }
                }
                if given.isEmpty { break }
                for (k, a) in given {
                    anchor[k] = a
                    why[k] |= code
                }
                steps += 1
            }
        }
        spread(5)
        // Left: what goes with nothing that holds it. The part it touches, or the one it was given, from those that
        // stand on no loose thing up (and what stands on them, with them), then any others. (Not a piece out in the
        // open it only touches: it isn't fixed to that, `StructurePieces.swift`.)
        func fallback(_ k: Int) -> UInt32 {
            let p = byPart[k]
            return p != 0 && !buildings[Int(parts[Int(PartID.id(p)) - 1].building)].piece ? p : loose[k].part
        }
        for (n, k) in waiting.enumerated() where anchor[k] == 0 && under[n].isEmpty {
            anchor[k] = fallback(k)
            if anchor[k] != 0 { why[k] |= 6 }
        }
        spread(7)
        for k in waiting where anchor[k] == 0 {
            anchor[k] = fallback(k)
            if anchor[k] != 0 { why[k] |= 6 }
        }
        spread(7)
        var changed = 0
        var propMoved: [Int32: UInt32] = [:]
        var stays = 0
        for (k, l) in loose.enumerated() where anchor[k] != 0 && anchor[k] != l.part && !(anchor[k] == ground && l.part == 0) {
            changed += 1
            let a = anchor[k] == ground ? 0 : anchor[k]
            if a == 0 { stays += 1 }
            switch l.kind {
            case 0: city.boxes[Int(l.index)].part = a == 0 ? 0 : a | PartID.rider
            case 1: city.beams[Int(l.index)].part = a == 0 ? 0 : a | PartID.rider
            case 2: set?.pieces[Int(l.index)].part = a
            case 3: set?.boxes[Int(l.index)].part = a
            default: propMoved[l.index] = a
            }
        }
        if CityStructure.keepAttachReasons {
            for (k, l) in loose.enumerated() { attachReasons[Int64(l.kind) << 32 | Int64(l.index)] = why[k] }
        }
        if !propMoved.isEmpty {
            for (id, ps) in riderProps {
                let kept = ps.filter { propMoved[$0] == nil }
                riderProps[id] = kept.isEmpty ? nil : kept
            }
            for (q, a) in propMoved.sorted(by: { $0.key < $1.key }) where a != 0 { riderProps[a, default: []].append(q) }
        }
        let held = anchor.reduce(0) { $0 + ($1 != 0 ? 1 : 0) }
        print(String(format: "structure: of %d things up in or on buildings, %d touch a part and %d hang from what does (%d steps out); %d given another part (%d none: they stand on what is on the ground), in %.2f s (found %.2f, parts %.2f, loose %.2f)",
                     loose.count, direct, held - direct, steps, changed, stays, Date().timeIntervalSince(t0), tFound.timeIntervalSince(t0), tParts.timeIntervalSince(tFound), tLoose.timeIntervalSince(tParts)))
    }

    /// The buildings whose footprint, grown by `margin`, takes in `p` across, from just under their foundation to
    /// `above` metres over the top of them.
    func buildings(under p: float3, margin: Float, above: Float) -> [Int32] {
        let cell = CityStructure.gridCell
        var out: [Int32] = []
        for i in grid[SIMD2(Int32((p.x / cell).rounded(.down)), Int32((p.z / cell).rounded(.down)))] ?? [] {
            let b = buildings[Int(i)]
            if !b.piece && p.x >= b.x0 - margin && p.x <= b.x1 + margin && p.z >= b.z0 - margin && p.z <= b.z1 + margin
                && p.y >= b.base - 0.6 && p.y <= b.bounds.max.y + above { out.append(i) }
        }
        return out
    }

    /// By a building (within twelve metres of it across, as far as an awning or a walkway reaches out; from a little
    /// under its foundation, a street below it on a slope, to sixty metres over its top, the Capitol's dome being
    /// twenty-four over its roof), and if so whether up off the ground (or off the building's foundation, whichever is
    /// lower): what may go with a part of a building, and what is on the ground there (`attachByContact`). By a bridge:
    /// within three metres of it, and up off the ground there. Nil when by no building.
    func upByBuilding(_ b: AABB, city: CityModel) -> Bool? {
        let c = (b.min + b.max) * 0.5
        let cell = CityStructure.gridCell
        var low: Float?
        var byBridge = false
        for i in grid[SIMD2(Int32((c.x / cell).rounded(.down)), Int32((c.z / cell).rounded(.down)))] ?? [] {
            let bd = buildings[Int(i)]
            if bd.piece { continue }
            if bd.bridge {
                let r = bd.bounds
                if c.x >= r.min.x - 3, c.x <= r.max.x + 3, c.z >= r.min.z - 3, c.z <= r.max.z + 3, b.min.y >= bd.base - 8, b.min.y <= r.max.y + 10 {
                    byBridge = true
                }
                continue
            }
            guard c.x >= bd.x0 - 12, c.x <= bd.x1 + 12, c.z >= bd.z0 - 12, c.z <= bd.z1 + 12, b.min.y >= bd.base - 8, b.min.y <= bd.bounds.max.y + 60 else { continue }
            low = Swift.min(low ?? bd.base, bd.base)
        }
        guard low != nil || byBridge else { return nil }
        let ground = city.heightAt(c.x, c.z)
        return b.min.y > Swift.min(low ?? ground, ground) + 0.4
    }

    /// The part of the highest box of a building (or what it goes with) just under `p`, up to `depth` metres down and
    /// within `reach` across, not counting the outside as seen from afar: what something fixed there goes with (the top
    /// of a zipline).
    func partUnder(_ p: float3, depth: Float, reach: Float = 0.1, city: CityModel) -> UInt32? {
        var best: (y: Float, id: UInt32)?
        for b in buildings(under: p, margin: 2, above: 60) {
            for (id, list) in boxes(of: b, in: city) {
                for i in list {
                    let q = city.boxes[Int(i)]
                    guard q.flags & CityBox.shell == 0, q.max.y <= p.y + reach, q.max.y >= p.y - depth, q.min.x <= p.x + reach, q.max.x >= p.x - reach,
                          q.min.z <= p.z + reach, q.max.z >= p.z - reach else { continue }
                    if best == nil || q.max.y > best!.y || (q.max.y == best!.y && id < best!.id) { best = (q.max.y, id) }
                }
            }
        }
        return best?.id
    }

    /// Each of the map's landmarks' shapes for collision (`World.props`, from `start` on) up on a building goes with the
    /// part the box it is the shape of goes with (a cupola's dome): the city box it most overlaps. Once the city's
    /// collision is in.
    func attachShapes(_ world: World, from start: Int, city: CityModel) {
        guard start < world.props.count else { return }
        for g in start..<world.props.count {
            let r = world.props[g].box
            let c = (r.min + r.max) * 0.5
            let near = buildings(under: float3(c.x, r.min.y, c.z), margin: 2, above: 60)
            guard let low = near.map({ buildings[Int($0)].base }).min(), r.min.y > Swift.max(low, city.heightAt(c.x, c.z)) + 0.4 else { continue }
            var best: (v: Float, id: UInt32, i: Int32)?
            for b in near {
                for (id, list) in boxes(of: b, in: city) {
                    for i in list {
                        let q = city.boxes[Int(i)]
                        let lo = simd_max(q.min, r.min), hi = simd_min(q.max, r.max)
                        guard lo.x < hi.x, lo.y < hi.y, lo.z < hi.z else { continue }
                        let v = (hi.x - lo.x) * (hi.y - lo.y) * (hi.z - lo.z)
                        if best == nil || v > best!.v || (v == best!.v && i < best!.i) { best = (v, id, i) }
                    }
                }
            }
            if let b = best { riderShapes[b.id, default: []].append(g) }
        }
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
    /// A tower's sections: the level each is on, by the part's place (-1 for any other part). A level with too few
    /// of its sections left can't carry what is over it (`towerHold`).
    let levels: [Int]
    /// A tower stands on each level while at least this much of the level's sections do.
    static let towerHold: Float = 0.6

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
        levels = (0..<n).map { info[$0].kind == .block && real[$0] ? Int(info[$0].storey) : -1 }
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
                // (Standing on the ground floor: not over a doorway in an inside wall, which is held by the wall either
                // side of it.)
                if p.storey == 0 && p.kind != .spandrel && P.min.y <= b.base + 0.1 {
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
                // A flight of stairs on the floor under its first steps (the ground, for the first flight) and the floor
                // round its top steps: with either gone it doesn't stand up on its own.
                var foot: [Int32] = [], head: [Int32] = []
                let lo = P.min[aAx], hi = P.max[aAx]
                // Under or round the end it starts from, or the end it climbs to (either, not knowing which way it goes).
                func atStart(_ Q: AABB) -> Bool { p.side == 5 ? Q.min[aAx] < lo + 1 : p.side == 6 ? Q.max[aAx] > hi - 1 : true }
                func atTop(_ Q: AABB) -> Bool { p.side == 5 ? Q.max[aAx] > hi - 1 : p.side == 6 ? Q.min[aAx] < lo + 1 : true }
                for j in 0..<n where j != k && real[j] {
                    let q = info[j], Q = box[j]
                    guard q.kind == .slab else { continue }
                    if Int(q.storey) == Int(p.storey) - 1 && overlapXZ(P, Q, 0.05) && Q.max.y >= P.min.y - 0.15 && Q.max.y <= P.min.y + 0.35 && atStart(Q) {
                        foot.append(Int32(j))
                    }
                    // (The floor at the top has the stairwell cut out of it: round the flight, not over it.)
                    let ox = Swift.min(P.max.x, Q.max.x) - Swift.max(P.min.x, Q.min.x), oz = Swift.min(P.max.z, Q.max.z) - Swift.max(P.min.z, Q.min.z)
                    if q.storey == p.storey && abs(Q.max.y - P.max.y) <= 0.1 && ox > -0.05 && oz > -0.05 && Swift.max(ox, oz) > 0.05 && atTop(Q) {
                        head.append(Int32(j))
                    }
                }
                if p.storey == 0 {
                    if head.isEmpty { grounded[k] = true } else { ways[k].append([head]) }
                } else if !foot.isEmpty {
                    ways[k].append(head.isEmpty ? [foot] : [foot, head])
                }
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
            case .block:
                // A section of a tower stands on the ground or on what is under it; with that gone, the sections either
                // side of it carry it (across one way or the other), as a building's frame does over a gap.
                if P.min.y <= b.base + 0.1 {
                    grounded[k] = true
                    continue
                }
                var below: [Int32] = [], x0: [Int32] = [], x1: [Int32] = [], z0: [Int32] = [], z1: [Int32] = []
                for j in 0..<n where j != k && real[j] && info[j].kind == .block {
                    let Q = box[j]
                    if abs(Q.max.y - P.min.y) <= 0.06 && overlapXZ(P, Q, 0.02) {
                        below.append(Int32(j))
                    } else if info[j].storey == p.storey && overlapY(P, Q) > 0.3 {
                        let ox = Swift.min(P.max.x, Q.max.x) - Swift.max(P.min.x, Q.min.x), oz = Swift.min(P.max.z, Q.max.z) - Swift.max(P.min.z, Q.min.z)
                        if oz > 0.3 && abs(Q.max.x - P.min.x) <= 0.03 { x0.append(Int32(j)) }
                        else if oz > 0.3 && abs(Q.min.x - P.max.x) <= 0.03 { x1.append(Int32(j)) }
                        else if ox > 0.3 && abs(Q.max.z - P.min.z) <= 0.03 { z0.append(Int32(j)) }
                        else if ox > 0.3 && abs(Q.min.z - P.max.z) <= 0.03 { z1.append(Int32(j)) }
                    }
                }
                if !below.isEmpty { ways[k].append([below]) }
                if !x0.isEmpty && !x1.isEmpty { ways[k].append([x0, x1]) }
                if !z0.isEmpty && !z1.isEmpty { ways[k].append([z0, z1]) }
            case .column, .piece:
                // A bridge's column stands on the ground, and a piece out in the open.
                grounded[k] = true
            case .deck:
                // A span of a bridge's deck rests at each end on the columns there (either will do), or on the ground
                // where `side` says so (the foundation stands for it): with both columns at one end gone, it comes down.
                var near: [Int32] = [], far: [Int32] = []
                let mid = (P.min[aAx] + P.max[aAx]) * 0.5
                for j in 0..<n where j != k && real[j] && info[j].kind == .column {
                    let Q = box[j]
                    guard touching(P, Q, 0.06), abs(Q.max.y - P.min.y) <= 0.1 else { continue }
                    if (Q.min[aAx] + Q.max[aAx]) * 0.5 < mid { near.append(Int32(j)) } else { far.append(Int32(j)) }
                }
                let ground = Int32(b.foundation - first)
                if p.side != 255 && p.side & 1 != 0 { near.append(ground) }
                if p.side != 255 && p.side & 2 != 0 { far.append(ground) }
                if !near.isEmpty && !far.isEmpty { ways[k].append([near, far]) }
            }
        }
        // Whatever the rules find nothing under with the building whole is held up by the parts it touches, while any of
        // them stands (a roof on a wall the rules don't know); one that touches none, or that is held by nothing even
        // so, stands as if on the ground.
        var orphans: [UInt32] = []
        var up = SupportGraph.fixpoint(grounded: grounded, ways: ways, isDown: real.map { !$0 })
        let lost = (0..<n).filter { real[$0] && !up[$0] }
        if !lost.isEmpty {
            for k in lost {
                let by = (0..<n).filter { $0 != k && real[$0] && touching(box[k], box[$0], 0.06) }.map { Int32($0) }
                if !by.isEmpty { ways[k].append([by]) }
            }
            up = SupportGraph.fixpoint(grounded: grounded, ways: ways, isDown: real.map { !$0 })
        }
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
        var up = SupportGraph.fixpoint(grounded: grounded, ways: ways, isDown: isDown)
        // A tower's level with too few of its sections still standing gives way under all that is over it: that level
        // and everything above it come down.
        var total: [Int: Int] = [:], held: [Int: Int] = [:]
        for k in 0..<n where levels[k] >= 0 {
            total[levels[k], default: 0] += 1
            if up[k] { held[levels[k], default: 0] += 1 }
        }
        if let fails = total.keys.sorted().first(where: { Float(held[$0] ?? 0) < Float(total[$0]!) * SupportGraph.towerHold }) {
            for k in 0..<n where levels[k] >= fails { up[k] = false }
        }
        return up
    }

    /// The parts (by id) not down that nothing holds up any more.
    func unsupported(down: (UInt32) -> Bool) -> [UInt32] {
        let up = standing(down: down)
        return (0..<count).compactMap { k in real[k] && !up[k] && !down(first + UInt32(k)) ? first + UInt32(k) : nil }
    }
}
