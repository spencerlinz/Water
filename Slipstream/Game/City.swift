import Foundation
import simd

// A city built from data rather than from a list of hand-placed boxes: the big battle royale map. Its geometry is
// drawn by `WorldStream`, a chunk at a time and at the level of detail the distance calls for; its collision is all
// registered with the map's `World` up front, since that is just data.

/// The materials the streamed world draws with, in the order of the texture arrays `WorldStream` builds.
enum CityMat: UInt8, CaseIterable {
    case concrete, asphalt, lawn, dirt, forest, rock, pavers, flagstone, ashlar, dressed, plaster, linen, wood, brick
    case sootbrick, roof, cinder, steel, metal, wagon, iron, sandstone, white, limewash, floor
    /// Austin's ground, scanned (CC0): lawn, sun-bleached grass, pale caliche, scored sidewalk and crack-sealed asphalt.
    case turf, drygrass, caliche, sidewalk, road

    /// The texture set it is drawn with.
    var file: String {
        switch self {
        case .concrete: return "concrete"
        case .asphalt: return "gravel"
        case .lawn: return "lawn"
        case .dirt: return "dirt"
        case .forest: return "forest"
        case .rock: return "floor"
        case .pavers: return "pavers"
        case .flagstone: return "flagstone"
        case .ashlar: return "ashlar"
        case .dressed: return "dressed"
        case .plaster: return "plaster"
        case .linen: return "linen"
        case .wood: return "wood"
        case .brick: return "brick"
        case .sootbrick: return "sootbrick"
        case .roof: return "roof"
        case .cinder: return "cinder"
        case .steel: return "steel"
        case .metal: return "metal"
        case .wagon: return "wagon"
        case .iron: return "iron"
        case .sandstone: return "sandstone"
        case .white: return "white"
        case .limewash: return "limewash"
        case .floor: return "floor"
        case .turf: return "turf"
        case .drygrass: return "drygrass"
        case .caliche: return "caliche"
        case .sidewalk: return "sidewalk"
        case .road: return "asphalt"
        }
    }

    /// Metres covered by one repeat of the texture.
    var uvScale: Float {
        switch self {
        case .asphalt: return 6
        case .lawn: return 5
        case .forest: return 4
        case .dirt: return 4
        case .rock: return 6
        case .linen: return 4
        case .plaster: return 4
        case .concrete: return 4
        case .roof: return 3
        case .cinder: return 4
        // The scans cover 2 m (grass), 1.8 m (sidewalk) and 30 m (asphalt) of the real thing: stretched a little, so
        // the sidewalk's slabs come out about a metre and a half, and the road's sealed cracks repeat less.
        case .turf: return 3
        case .drygrass: return 4
        case .caliche: return 4
        case .sidewalk: return 6
        case .road: return 14
        default: return 3
        }
    }

    var roughness: Float { self == .steel || self == .metal ? 0.9 : 1 }
    var specular: Float { self == .lawn || self == .forest || self == .dirt || self == .turf || self == .drygrass || self == .caliche ? 0.5 : 1 }
    var isMetal: Bool { self == .iron || self == .metal || self == .steel || self == .wagon }
}

/// Colours multiplied into a material. Index 0 is plain.
enum CityTint {
    static let palette: [float3] = {
        var p = [float3](repeating: float3(1, 1, 1), count: 64)
        p[1] = float3(0.40, 0.40, 0.41)          // asphalt
        p[2] = float3(0.80, 1.00, 0.62)          // watered lawn
        p[3] = float3(1.05, 0.98, 0.72)          // dry grass
        p[4] = float3(1.08, 1.02, 0.90)          // limestone
        p[5] = float3(1.12, 0.80, 0.72)          // sunset-red granite
        p[6] = float3(0.62, 0.62, 0.64)          // dark concrete
        p[7] = float3(1.15, 1.12, 1.05)          // light concrete
        p[8] = float3(0.55, 0.72, 0.38)          // live oak leaves
        p[9] = float3(0.42, 0.55, 0.36)          // cedar
        p[10] = float3(0.85, 0.55, 0.30)         // burnt orange
        p[11] = float3(0.30, 0.30, 0.32)         // tar roof
        p[12] = float3(1.0, 0.86, 0.62)          // sand
        p[13] = float3(0.75, 0.62, 0.48)         // river mud
        p[14] = float3(0.62, 0.95, 0.45)         // turf
        p[15] = float3(0.80, 0.70, 0.48)         // Texas dry grass, on the pale scanned withered grass
        // Walls: warm whites, beige, tan, terracotta, sage, greys
        let walls: [float3] = [
            float3(1.10, 1.06, 0.98), float3(1.05, 0.96, 0.82), float3(0.98, 0.86, 0.70), float3(1.10, 0.80, 0.62),
            float3(0.84, 0.92, 0.80), float3(0.86, 0.88, 0.92), float3(0.72, 0.74, 0.78), float3(1.12, 1.00, 0.76),
            float3(0.95, 0.78, 0.70), float3(0.80, 0.86, 0.96), float3(1.0, 0.92, 0.88), float3(0.66, 0.60, 0.56),
        ]
        for (i, w) in walls.enumerated() { p[16 + i] = w }
        // House siding: pastel and bold
        let siding: [float3] = [
            float3(1.12, 1.10, 1.02), float3(1.10, 1.02, 0.70), float3(0.78, 0.92, 1.08), float3(0.82, 0.98, 0.82),
            float3(1.05, 0.80, 0.78), float3(0.80, 0.80, 0.84), float3(1.10, 0.92, 0.70), float3(0.70, 0.80, 0.98),
            float3(0.95, 1.05, 0.95), float3(0.62, 0.70, 0.66), float3(1.08, 0.72, 0.56), float3(0.92, 0.84, 1.0),
        ]
        for (i, w) in siding.enumerated() { p[32 + i] = w }
        // Glass: blue, green, bronze, silver, dark, teal
        let glass: [float3] = [
            float3(0.32, 0.46, 0.60), float3(0.34, 0.52, 0.48), float3(0.52, 0.42, 0.30), float3(0.58, 0.62, 0.66),
            float3(0.20, 0.24, 0.28), float3(0.28, 0.50, 0.56), float3(0.44, 0.52, 0.66), float3(0.40, 0.40, 0.44),
        ]
        for (i, g) in glass.enumerated() { p[48 + i] = g }
        return p
    }()
    static let plain: UInt8 = 0, asphalt: UInt8 = 1, lawn: UInt8 = 2, dryGrass: UInt8 = 3, limestone: UInt8 = 4
    static let granite: UInt8 = 5, darkConcrete: UInt8 = 6, lightConcrete: UInt8 = 7, oak: UInt8 = 8, cedar: UInt8 = 9
    static let burntOrange: UInt8 = 10, tar: UInt8 = 11, sand: UInt8 = 12, mud: UInt8 = 13, turf: UInt8 = 14
    static func wall(_ i: Int) -> UInt8 { UInt8(16 + abs(i) % 12) }
    static func siding(_ i: Int) -> UInt8 { UInt8(32 + abs(i) % 12) }
}

/// The window pattern of a wall seen from outside, worked out from where on the wall a point is. The shader draws it on
/// the outside of buildings seen from further off; buildings that can be entered cut the same windows as real holes,
/// so the two agree when one gives way to the other.
struct FacadeStyle {
    /// Floor to floor height, window centre spacing, window width, sill and head heights above each floor.
    var fh: Float, sp: Float, ww: Float, sill: Float, head: Float
    /// 0: dark punched openings; 1: reflective glass.
    var kind: Float

    static let margin: Float = 0.7
    static let top: Float = 1.2

    static let styles: [FacadeStyle] = [
        FacadeStyle(fh: 3, sp: 3, ww: 0, sill: 0, head: 0, kind: 0),           // none
        FacadeStyle(fh: 3.8, sp: 1.5, ww: 1.42, sill: 0.8, head: 3.8, kind: 1),  // curtain wall
        FacadeStyle(fh: 3.6, sp: 3.0, ww: 1.8, sill: 0.9, head: 2.7, kind: 0),    // office
        FacadeStyle(fh: 3.6, sp: 1.6, ww: 1.5, sill: 1.0, head: 2.7, kind: 1),    // ribbon
        FacadeStyle(fh: 3.2, sp: 3.4, ww: 1.3, sill: 0.9, head: 2.4, kind: 0),    // apartment
        FacadeStyle(fh: 3.8, sp: 4.2, ww: 2.6, sill: 0.5, head: 3.0, kind: 0),    // shop
        FacadeStyle(fh: 6.0, sp: 6.0, ww: 2.4, sill: 3.4, head: 4.8, kind: 0),    // warehouse
        FacadeStyle(fh: 3.0, sp: 4.2, ww: 1.3, sill: 0.9, head: 2.3, kind: 0),    // house
        FacadeStyle(fh: 3.2, sp: 2.0, ww: 1.88, sill: 0.35, head: 3.2, kind: 1),  // glassy condo
        FacadeStyle(fh: 4.2, sp: 3.6, ww: 1.4, sill: 1.0, head: 3.2, kind: 0),    // stone institution
    ]

    /// The window centres along a wall `halfWidth` either side of its middle, measured from the middle.
    func windowCentres(halfWidth hw: Float) -> [Float] {
        guard ww > 0 else { return [] }
        var out: [Float] = []
        var k = 0
        while Float(k) * sp + ww * 0.5 <= hw - FacadeStyle.margin {
            out.append(Float(k) * sp)
            if k > 0 { out.append(-Float(k) * sp) }
            k += 1
        }
        return out.sorted()
    }

    /// Whether floor `f` of a wall `height` tall has windows.
    func floorHasWindows(_ f: Int, height: Float) -> Bool { Float(f) * fh + head <= height - FacadeStyle.top }
}

enum Facade: UInt8 {
    case none = 0, curtain, office, ribbon, apartment, shop, warehouse, house, condo, stone
    var style: FacadeStyle { FacadeStyle.styles[Int(rawValue)] }
}

/// How a box is drawn: as a box, or as another shape filling it.
enum CityShape: UInt8 {
    case box = 0
    /// A pitched roof: eaves along the long sides at the bottom, the ridge at the top.
    case gableX, gableZ
    /// A box whose top slopes down from its full height at one side to `wedgeLow` of it at the other.
    case wedgePX, wedgeNX, wedgePZ, wedgeNZ
    case pyramid, cylinder, dome, cone
}

struct CityBox {
    var min: float3
    var max: float3
    var mat: CityMat
    var tint: UInt8
    /// Facade style in the low four bits, glass colour in the high four.
    var facade: UInt8 = 0
    var flags: UInt8 = 0
    var shape: CityShape = .box
    /// For a facade: the height the window pattern is worked out against, if not the box's own (a house's walls
    /// stop under its roof, but its windows are placed as if they ran on to a parapet).
    var facadeTop: Float = 0
    /// Why it may be walked through, when it may (`WalkThrough`).
    var walk: WalkThrough?
    /// Not drawn as a box but as part of a real tree standing there (`Vegetation.collectPlanted`): its trunk (`streetTree`,
    /// `potTree`) or its crown (`treeCrown`). It collides as ever.
    var tree: UInt8 = 0
    /// The part of a building it is (`Structure.swift`, `PartID`), or 0.
    var part: UInt32 = 0
    /// The models drawn in its place close up (`CityModel.dress`, by group), or 0: it is drawn itself. It is still there
    /// for everything else.
    var dress: UInt32 = 0

    static let streetTree: UInt8 = 1, potTree: UInt8 = 2, treeCrown: UInt8 = 3
    static let solid: UInt8 = 1
    static let noBottom: UInt8 = 2
    /// Only drawn close up: insides, furniture, window frames.
    static let detail: UInt8 = 4
    /// Only drawn from further off: the outside of a building whose insides are drawn close up.
    static let shell: UInt8 = 8
    /// Drawn close and at middle distance, not far: things on roofs, railings.
    static let small: UInt8 = 16
    /// Indoors: little sky reaches it.
    static let interior: UInt8 = 32
    static let noTop: UInt8 = 64
    /// Collision only: never drawn (the steps under a pitched roof, which is drawn as a slope).
    static let hidden: UInt8 = 128

    var center: float3 { (min + max) * 0.5 }
    var aabb: AABB { AABB(min: min, max: max) }
}

/// A rod between two points: a zipline's cable, a brace.
struct CityBeam {
    var a: float3
    var b: float3
    var radius: Float
    var mat: CityMat
    var tint: UInt8
    /// Why it may be passed through, when it may: otherwise it collides (`CityModel.addCollision`).
    var walk: WalkThrough?
    /// The part of a building it goes with (a rail on a floor: `PartID.rider`), or 0.
    var part: UInt32 = 0
    /// As a box's.
    var dress: UInt32 = 0
}

/// A model drawn where boxes stand, in place of them, close up (`Placer.dressed`). Only looks: the boxes are what is
/// bumped into, shot and hashed, and what is drawn from further off (`WorldStream.fullRange`).
struct CityDress {
    /// In `CityModel.dressModels`.
    var model: UInt16
    /// The boxes it stands for: those whose `dress` is this.
    var group: UInt32
    var matrix: float4x4
    /// Its paint, linear RGB, for a model with paintable parts.
    var paint: float3?
    var burnt = false
    var interior = false
}

struct CityTree {
    var position: float3
    /// A `TreeSpecies`: 0 live oak, 1 Ashe juniper, 2 bald cypress, 3 crepe myrtle, 4 bush, 5 cedar elm, 6 pecan, 7 palm
    var kind: UInt8
    var scale: Float
    var yaw: Float
}

struct CityProp {
    var model: UInt16
    var position: float3
    var yaw: Float
    var scale: Float
    /// A further scale per axis of the model (x, y, z before turning): a fence panel stretched to its run.
    var stretch = float3(1, 1, 1)
    /// Paint (`CityProp.paints` index + 1) for a model with paintable parts, such as a car body; 0 for none.
    var paint: UInt8 = 0
    /// `CityProp.interior` for a prop indoors (less sky light reaches it, drawn only close).
    var flags: UInt8 = 0
    /// Why it may be walked through, when it may: otherwise it collides as its shape (`CityModel.addCollision`).
    var walk: WalkThrough?
    /// Its pitch and roll, for a car on a hill (`PropLean.swift`).
    var tilt = SIMD2<Float>(0, 0)

    static let interior: UInt8 = 1
    /// Car paints, linear RGB: white, silver, graphite, black, red, blue, green, tan, yellow, orange, maroon, sky blue,
    /// navy, pearl, taxi yellow, police black-and-white (the body is white; the model's own parts paint the rest).
    static let paints: [float3] = [
        float3(0.78, 0.78, 0.76), float3(0.50, 0.51, 0.52), float3(0.16, 0.17, 0.18), float3(0.035, 0.035, 0.04),
        float3(0.52, 0.04, 0.03), float3(0.05, 0.13, 0.38), float3(0.07, 0.20, 0.10), float3(0.48, 0.40, 0.28),
        float3(0.80, 0.62, 0.10), float3(0.75, 0.27, 0.05), float3(0.24, 0.03, 0.04), float3(0.30, 0.48, 0.66),
        float3(0.03, 0.05, 0.13), float3(0.70, 0.68, 0.62), float3(0.86, 0.60, 0.04), float3(0.85, 0.85, 0.85),
    ]
}

/// What lies in one square of the city: ranges of the city's sorted lists.
struct CityChunk {
    var boxes: Range<Int> = 0..<0
    var beams: Range<Int> = 0..<0
    var trees: Range<Int> = 0..<0
    var props: Range<Int> = 0..<0
    var bounds = AABB(min: float3(repeating: .greatestFiniteMagnitude), max: float3(repeating: -.greatestFiniteMagnitude))
    var isEmpty: Bool { boxes.isEmpty && beams.isEmpty && trees.isEmpty && props.isEmpty }
}

/// Kinds of ground, as painted on the cover map. Each is drawn with a material and a tint (`WorldStream`).
enum GroundType: UInt8 {
    case grass = 0, dryGrass, forest, dirt, asphalt, sidewalk, plaza, rock, gravel, sand, mud, runway, turf, parking, track, flagstone

    var material: CityMat {
        switch self {
        case .grass, .turf: return .turf
        case .dryGrass: return .drygrass
        case .forest: return .forest
        case .dirt, .track: return .caliche
        case .mud: return .dirt
        case .asphalt, .parking: return .road
        case .sidewalk: return .sidewalk
        case .runway: return .concrete
        case .plaza: return .pavers
        case .rock: return .rock
        case .gravel: return .asphalt
        case .sand: return .caliche
        case .flagstone: return .flagstone
        }
    }
    var tint: UInt8 {
        switch self {
        // The scanned ground textures carry their own colour: grass, dry grass and asphalt untinted.
        case .grass, .asphalt: return CityTint.plain
        case .dryGrass: return 15
        case .parking: return 6
        case .rock: return CityTint.limestone
        case .sand: return CityTint.sand
        case .mud: return CityTint.mud
        case .runway: return CityTint.lightConcrete
        case .turf: return CityTint.plain
        case .track: return CityTint.burntOrange
        case .gravel: return CityTint.lightConcrete
        default: return CityTint.plain
        }
    }
    /// Soil and plants: bare rock shows through where it is too steep.
    var natural: Bool { self == .grass || self == .dryGrass || self == .forest || self == .dirt || self == .gravel || self == .sand || self == .mud }
}

/// Deterministic random numbers.
struct SplitMix {
    var state: UInt64
    init(_ seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    mutating func float() -> Float { Float(next() >> 40) / Float(1 << 24) }
    mutating func range(_ a: Float, _ b: Float) -> Float { a + (b - a) * float() }
    mutating func int(_ n: Int) -> Int { Int(next() % UInt64(Swift.max(n, 1))) }
    mutating func chance(_ p: Float) -> Bool { float() < p }
}

/// Smooth noise for the hills.
enum Noise {
    @inline(__always) static func hash(_ x: Int32, _ y: Int32, _ seed: Int32) -> Float {
        var h = UInt32(bitPattern: x &* 374761393 &+ y &* 668265263 &+ seed &* 144665)
        h = (h ^ (h >> 13)) &* 1274126177
        h ^= h >> 16
        return Float(h & 0xFFFFFF) / Float(0xFFFFFF) * 2 - 1
    }

    @inline(__always) static func value(_ x: Float, _ z: Float, seed: Int32 = 0) -> Float {
        let fx = x.rounded(.down), fz = z.rounded(.down)
        let ix = Int32(fx), iz = Int32(fz)
        var tx = x - fx, tz = z - fz
        tx = tx * tx * (3 - 2 * tx)
        tz = tz * tz * (3 - 2 * tz)
        let a = hash(ix, iz, seed), b = hash(ix + 1, iz, seed), c = hash(ix, iz + 1, seed), d = hash(ix + 1, iz + 1, seed)
        return (a + (b - a) * tx) + ((c + (d - c) * tx) - (a + (b - a) * tx)) * tz
    }

    static func fbm(_ x: Float, _ z: Float, octaves: Int = 4, seed: Int32 = 0) -> Float {
        var sum: Float = 0, amp: Float = 0.5, f: Float = 1
        for o in 0..<octaves {
            sum += value(x * f, z * f, seed: seed &+ Int32(o) &* 31) * amp
            f *= 2.03
            amp *= 0.5
        }
        return sum
    }
}

/// The whole city: what is drawn, where, and what it stands on.
final class CityModel {
    static let chunkSize: Float = 128
    /// The city is generated over the square from -half to +half in x and z.
    let half: Float
    let chunksPerSide: Int

    var boxes: [CityBox] = []
    var beams: [CityBeam] = []
    var trees: [CityTree] = []
    var props: [CityProp] = []
    /// Its barrels, kept apart from `props` as it is built: the barrels' own to shoot, shove and blow up
    /// (`Barrels.swift`), given to the map's props when it is finished.
    var barrelProps: [PropPlacement] = []
    /// The buildings' outsides, dressed (`Facades.swift`): window units, trim, glass and weathering. Decoration only.
    var facades: FacadeSet?
    /// The doors in its doorways (`Doors.swift`).
    var doors: DoorField?
    /// Its windows' glass (`Glass.swift`).
    var glass: GlassField?
    /// The buildings' insides, as they are lit and finished (`Interiors.swift`). Decoration only.
    var interiors: Interiors?
    /// Model names for `CityProp.model`, and for each tree kind.
    var propModels: [String] = []
    /// Models drawn in place of boxes close up, and their names (`Decor/DecorDress.swift`). Only looks.
    var dress: [CityDress] = []
    var dressModels: [String] = []
    var dressGroups: UInt32 = 0
    static let treeModels = ["fr_oak_a", "fr_spruce_a", "cl_cypress_a", "cl_olive_a", "fr_bush_a"]

    // Ground: heights on a square grid (larger than the city, for scenery past its edge), and a cover map of what
    // the ground is (`GroundType`) and how much sky it sees, two bytes a metre.
    let heightOrigin: float2
    let heightCell: Float
    let heightSize: Int
    var heights: [Float]
    let coverOrigin: float2
    let coverCell: Float
    let coverSize: Int
    var cover: [UInt8]
    var shade: [UInt8]
    /// What was painted on `cover`, as asked for: the streets are drawn from it (`RoadPlan`).
    private(set) var strokes: [GroundStroke] = []
    /// Grass the streets are drawn over, run on to meet each other (x0, x1, z0, z1): nothing grows there.
    var roadGaps: [(Float, Float, Float, Float)] = []

    var waterLevel: Float = 4
    /// Pools above the river: rectangle in x/z and their surface.
    var pools: [(x0: Float, x1: Float, z0: Float, z1: Float, level: Float)] = []
    var waterColor = float3(0.08, 0.16, 0.13)
    /// The water as drawn and swum in, where the map has made one (`Water.swift`).
    var water: WaterField?

    private(set) var chunks: [CityChunk] = []

    /// The collision boxes each upright prop was given (`addCollision`), by its index in `props`: what a car's wreck
    /// flattens, and what goes with a lamp or a sign blown off a wall (`GameDestruction.swift`).
    private(set) var propSolids: [Int32: Range<Int32>] = [:]
    /// The world's solids (as built) of each part of a building and what rides on it, by part id
    /// (`Structure.swift`): what goes when it comes down.
    private(set) var partSolids: [UInt32: [Int32]] = [:]
    /// What has been destroyed: the world's (`World.damage`), which the renderer draws from.
    var damage: CityDamage?
    /// The cars that can be blown up, found when first wanted.
    private(set) lazy var cars = CarIndex(city: self)
    /// The buildings with insides, part by part (`Structure.swift`): made once the city is finished.
    var structure: CityStructure?

    init(half: Float, heightCell: Float, heightMargin: Float) {
        self.half = half
        chunksPerSide = Int((half * 2 / CityModel.chunkSize).rounded(.up))
        let extent = half + heightMargin
        heightOrigin = float2(-extent, -extent)
        self.heightCell = heightCell
        heightSize = Int((extent * 2 / heightCell).rounded()) + 1
        heights = [Float](repeating: 0, count: heightSize * heightSize)
        coverOrigin = float2(-half, -half)
        coverCell = 1
        coverSize = Int(half * 2)
        cover = [UInt8](repeating: GroundType.grass.rawValue, count: coverSize * coverSize)
        shade = [UInt8](repeating: 255, count: coverSize * coverSize)
    }

    /// Fills the heights from a function of x and z, in parallel.
    func fillHeights(_ f: (Float, Float) -> Float) {
        let n = heightSize
        heights.withUnsafeMutableBufferPointer { buf in
            let p = buf.baseAddress!
            DispatchQueue.concurrentPerform(iterations: n) { iz in
                let z = heightOrigin.y + Float(iz) * heightCell
                for ix in 0..<n {
                    p[iz * n + ix] = Swift.max(0, f(heightOrigin.x + Float(ix) * heightCell, z))
                }
            }
        }
    }

    /// The collision ground: the heights inside the city's square.
    func makeTerrain() -> Terrain {
        let skip = Int(((-half - heightOrigin.x) / heightCell).rounded())
        let n = Int((half * 2 / heightCell).rounded()) + 1
        var inner = [Float](repeating: 0, count: n * n)
        for iz in 0..<n {
            for ix in 0..<n { inner[iz * n + ix] = heights[(iz + skip) * heightSize + ix + skip] }
        }
        return Terrain(minX: -half, minZ: -half, cell: heightCell, nx: n, nz: n, heights: inner)
    }

    // MARK: cover map

    @inline(__always) func coverIndex(_ x: Float, _ z: Float) -> Int? {
        let ix = Int(((x - coverOrigin.x) / coverCell).rounded(.down)), iz = Int(((z - coverOrigin.y) / coverCell).rounded(.down))
        guard ix >= 0, iz >= 0, ix < coverSize, iz < coverSize else { return nil }
        return iz * coverSize + ix
    }

    func groundType(_ x: Float, _ z: Float) -> GroundType {
        guard let i = coverIndex(x, z) else { return .grass }
        return GroundType(rawValue: cover[i]) ?? .grass
    }

    /// Paints every cover cell whose centre is inside the rectangle.
    func paint(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float, _ type: GroundType, unless: ((GroundType) -> Bool)? = nil) {
        let i0 = Swift.max(0, Int((x0 - coverOrigin.x).rounded())), i1 = Swift.min(coverSize, Int((x1 - coverOrigin.x).rounded()))
        let j0 = Swift.max(0, Int((z0 - coverOrigin.y).rounded())), j1 = Swift.min(coverSize, Int((z1 - coverOrigin.y).rounded()))
        guard i0 < i1, j0 < j1 else { return }
        if type == .asphalt || type == .parking || type == .sidewalk {
            strokes.append(GroundStroke(points: [float2(x0, z0), float2(x1, z1)], width: 0, type: type, yielding: unless != nil))
        }
        for j in j0..<j1 {
            for i in i0..<i1 {
                let k = j * coverSize + i
                if let unless, unless(GroundType(rawValue: cover[k])!) { continue }
                cover[k] = type.rawValue
            }
        }
    }

    /// Paints a band `width` wide along a line through the points.
    func paintLine(_ pts: [float2], width: Float, _ type: GroundType, unless: ((GroundType) -> Bool)? = nil, skip: ((Float, Float) -> Bool)? = nil) {
        guard pts.count >= 2 else { return }
        if type == .asphalt || type == .sidewalk || type == .dirt || type == .plaza {
            strokes.append(GroundStroke(points: pts, width: width, type: type, yielding: unless != nil))
        }
        let r = width * 0.5
        for s in 0..<(pts.count - 1) {
            let a = pts[s], b = pts[s + 1]
            let lo = simd_min(a, b) - r, hi = simd_max(a, b) + r
            let i0 = Swift.max(0, Int(lo.x - coverOrigin.x)), i1 = Swift.min(coverSize - 1, Int(hi.x - coverOrigin.x) + 1)
            let j0 = Swift.max(0, Int(lo.y - coverOrigin.y)), j1 = Swift.min(coverSize - 1, Int(hi.y - coverOrigin.y) + 1)
            guard i0 <= i1, j0 <= j1 else { continue }
            let ab = b - a
            let len2 = Swift.max(dot(ab, ab), 1e-6)
            for j in j0...j1 {
                for i in i0...i1 {
                    let p = float2(coverOrigin.x + Float(i) + 0.5, coverOrigin.y + Float(j) + 0.5)
                    let t = simd_clamp(dot(p - a, ab) / len2, 0, 1)
                    if length(p - (a + ab * t)) > r { continue }
                    let k = j * coverSize + i
                    if let unless, unless(GroundType(rawValue: cover[k])!) { continue }
                    if let skip, skip(p.x, p.y) { continue }
                    cover[k] = type.rawValue
                }
            }
        }
    }

    func paintDisc(_ x: Float, _ z: Float, radius: Float, _ type: GroundType, unless: ((GroundType) -> Bool)? = nil) {
        let i0 = Swift.max(0, Int(x - radius - coverOrigin.x)), i1 = Swift.min(coverSize - 1, Int(x + radius - coverOrigin.x) + 1)
        let j0 = Swift.max(0, Int(z - radius - coverOrigin.y)), j1 = Swift.min(coverSize - 1, Int(z + radius - coverOrigin.y) + 1)
        guard i0 <= i1, j0 <= j1 else { return }
        for j in j0...j1 {
            for i in i0...i1 {
                let dx = coverOrigin.x + Float(i) + 0.5 - x, dz = coverOrigin.y + Float(j) + 0.5 - z
                if dx * dx + dz * dz > radius * radius { continue }
                let k = j * coverSize + i
                if let unless, unless(GroundType(rawValue: cover[k])!) { continue }
                cover[k] = type.rawValue
            }
        }
    }

    /// Darkens the sky-visibility channel inside a disc (under a tree) or rectangle (under a deck), keeping the darkest.
    func shadeDisc(_ x: Float, _ z: Float, radius: Float, to v: Float) {
        let i0 = Swift.max(0, Int(x - radius - coverOrigin.x)), i1 = Swift.min(coverSize - 1, Int(x + radius - coverOrigin.x) + 1)
        let j0 = Swift.max(0, Int(z - radius - coverOrigin.y)), j1 = Swift.min(coverSize - 1, Int(z + radius - coverOrigin.y) + 1)
        guard i0 <= i1, j0 <= j1 else { return }
        for j in j0...j1 {
            for i in i0...i1 {
                let dx = coverOrigin.x + Float(i) + 0.5 - x, dz = coverOrigin.y + Float(j) + 0.5 - z
                let d = (dx * dx + dz * dz).squareRoot() / radius
                if d > 1 { continue }
                let val = v + (1 - v) * d * d
                let k = j * coverSize + i
                shade[k] = Swift.min(shade[k], UInt8(Swift.max(0, Swift.min(255, val * 255))))
            }
        }
    }

    func shadeRect(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float, to v: Float, feather: Float = 2) {
        let i0 = Swift.max(0, Int(x0 - feather - coverOrigin.x)), i1 = Swift.min(coverSize - 1, Int(x1 + feather - coverOrigin.x) + 1)
        let j0 = Swift.max(0, Int(z0 - feather - coverOrigin.y)), j1 = Swift.min(coverSize - 1, Int(z1 + feather - coverOrigin.y) + 1)
        guard i0 <= i1, j0 <= j1 else { return }
        for j in j0...j1 {
            for i in i0...i1 {
                let px = coverOrigin.x + Float(i) + 0.5, pz = coverOrigin.y + Float(j) + 0.5
                let dx = Swift.max(x0 - px, px - x1, 0), dz = Swift.max(z0 - pz, pz - z1, 0)
                let d = (dx * dx + dz * dz).squareRoot() / feather
                if d > 1 { continue }
                let val = v + (1 - v) * d
                let k = j * coverSize + i
                shade[k] = Swift.min(shade[k], UInt8(Swift.max(0, Swift.min(255, val * 255))))
            }
        }
    }

    /// The cover map as the GPU takes it: ground type and sky visibility, two bytes a texel.
    func coverTexels() -> [UInt8] {
        var out = [UInt8](repeating: 0, count: cover.count * 2)
        for i in cover.indices {
            out[i * 2] = cover[i]
            out[i * 2 + 1] = shade[i]
        }
        return out
    }

    // MARK: chunks

    func chunkIndex(_ x: Float, _ z: Float) -> Int {
        let cx = Swift.min(Swift.max(Int(((x + half) / CityModel.chunkSize).rounded(.down)), 0), chunksPerSide - 1)
        let cz = Swift.min(Swift.max(Int(((z + half) / CityModel.chunkSize).rounded(.down)), 0), chunksPerSide - 1)
        return cz * chunksPerSide + cx
    }

    func chunkOrigin(_ i: Int) -> float2 {
        float2(-half + Float(i % chunksPerSide) * CityModel.chunkSize, -half + Float(i / chunksPerSide) * CityModel.chunkSize)
    }

    /// Sorts everything into chunks by where its middle is. Call once, when everything has been added.
    func finalize() {
        clearParkedCars()
        let n = chunksPerSide * chunksPerSide
        func sortInto<T>(_ list: inout [T], key: (T) -> Int) -> [Range<Int>] {
            var counts = [Int](repeating: 0, count: n + 1)
            let keys = list.map(key)
            for k in keys { counts[k + 1] += 1 }
            for i in 0..<n { counts[i + 1] += counts[i] }
            var at = counts
            var sorted = [T?](repeating: nil, count: list.count)
            for (i, k) in keys.enumerated() {
                sorted[at[k]] = list[i]
                at[k] += 1
            }
            list = sorted.map { $0! }
            return (0..<n).map { counts[$0]..<counts[$0 + 1] }
        }
        let boxRanges = sortInto(&boxes) { self.chunkIndex($0.center.x, $0.center.z) }
        let beamRanges = sortInto(&beams) { let c = ($0.a + $0.b) * 0.5; return self.chunkIndex(c.x, c.z) }
        let treeRanges = sortInto(&trees) { self.chunkIndex($0.position.x, $0.position.z) }
        let propRanges = sortInto(&props) { self.chunkIndex($0.position.x, $0.position.z) }
        chunks = (0..<n).map { i in
            var c = CityChunk(boxes: boxRanges[i], beams: beamRanges[i], trees: treeRanges[i], props: propRanges[i])
            func grow(_ lo: float3, _ hi: float3) {
                c.bounds.min = simd_min(c.bounds.min, lo)
                c.bounds.max = simd_max(c.bounds.max, hi)
            }
            for b in boxes[c.boxes] { grow(b.min, b.max) }
            for b in beams[c.beams] { grow(simd_min(b.a, b.b) - b.radius, simd_max(b.a, b.b) + b.radius) }
            for t in trees[c.trees] {
                let r = CityModel.treeRadius(t)
                grow(t.position - float3(r, 0, r), t.position + float3(r, CityModel.treeHeight(t), r))
            }
            for p in props[c.props] { grow(p.position - 3, p.position + 3) }
            return c
        }
    }

    /// Takes away a tree planted where a car was already parked: a yard's juniper growing up through a sedan's roof.
    /// Drawn, it went through the car; colliding as it is drawn (`TreeTrunks`), its trunk stood over the car's roof.
    private func clearParkedCars() {
        var cars: [SIMD2<Int32>: [Int]] = [:]
        func key(_ x: Float, _ z: Float) -> SIMD2<Int32> { SIMD2(Int32((x / 16).rounded(.down)), Int32((z / 16).rounded(.down))) }
        for (i, p) in props.enumerated() where p.walk == nil && propModels[Int(p.model)].hasPrefix("veh_") {
            cars[key(p.position.x, p.position.z), default: []].append(i)
        }
        guard !cars.isEmpty else { return }
        // The trees standing within a car's length of one.
        var near: [(tree: Int, car: Int)] = []
        for (ti, t) in trees.enumerated() where TreeSpecies(rawValue: t.kind)?.trunk != nil {
            let k = key(t.position.x, t.position.z)
            for dx in Int32(-1)...Int32(1) {
                for dz in Int32(-1)...Int32(1) {
                    for i in cars[k &+ SIMD2(dx, dz)] ?? [] {
                        let q = props[i].position
                        if length(float2(t.position.x - q.x, t.position.z - q.z)) < 4.5 { near.append((ti, i)) }
                    }
                }
            }
        }
        guard !near.isEmpty else { return }
        // Those cars' models fitted all at once (as `addCollision` fits every prop's), then each trunk looked at in its car.
        let names = Array(Set(near.map { propModels[Int(props[$0.car].model)] })).sorted()
        DispatchQueue.concurrentPerform(iterations: names.count) { k in _ = CityModel.localShape(names[k]) }
        var shapes: [Int: (bounds: AABB, inside: (float3) -> Bool)] = [:]
        var gone = Set<Int>()
        for (ti, i) in near where !gone.contains(ti) {
            let t = trees[ti]
            guard let trunk = TreeSpecies(rawValue: t.kind)?.trunk else { continue }
            let r = trunk.radius * t.scale
            if shapes[i] == nil { shapes[i] = drawnProp(i) }
            guard let car = shapes[i], t.position.x + r > car.bounds.min.x, t.position.x - r < car.bounds.max.x,
                  t.position.z + r > car.bounds.min.z, t.position.z - r < car.bounds.max.z else { continue }
            // Its trunk, round its middle, half way up the car.
            let y = (car.bounds.min.y + car.bounds.max.y) * 0.5
            for a in 0..<9 {
                let q = a == 8 ? float2.zero : float2(cos(Float(a) * .pi / 4), sin(Float(a) * .pi / 4)) * r
                if car.inside(float3(t.position.x + q.x, y, t.position.z + q.y)) {
                    gone.insert(ti)
                    break
                }
            }
        }
        guard !gone.isEmpty else { return }
        trees = trees.indices.filter { !gone.contains($0) }.map { trees[$0] }
        print("city: \(gone.count) trees planted in parked cars taken away")
    }

    static func treeHeight(_ t: CityTree) -> Float {
        (TreeSpecies(rawValue: t.kind) ?? .liveOak).size.height * t.scale
    }

    static func treeRadius(_ t: CityTree) -> Float {
        (TreeSpecies(rawValue: t.kind) ?? .liveOak).size.radius * t.scale
    }

    /// The transform a tree is drawn with.
    static func treeMatrix(_ t: CityTree) -> float4x4 {
        float4x4(translation: t.position) * float4x4(rotationY: t.yaw) * float4x4(scale: float3(repeating: t.scale))
    }

    /// Whether a box is collision from the start: marked solid, or collision only. What else is drawn close up is
    /// settled when the collision is registered (`addCollision`).
    static func collides(_ b: CityBox) -> Bool { b.flags & CityBox.solid != 0 }

    /// Drawn close up, so solid unless it may be walked through: not a building's outside as drawn from far off
    /// (`shell`; close up its walls and insides are drawn instead), nor collision only.
    static func drawnClose(_ b: CityBox) -> Bool { b.flags & (CityBox.hidden | CityBox.shell) == 0 }

    /// Why a box may be walked through, if it may.
    static func walkThrough(_ b: CityBox) -> WalkThrough? { b.walk }

    /// Registers all collision with a world: every solid box, each tree's trunk as it is drawn (`TreeTrunks`) and its
    /// leaves for sight; then everything else drawn close up, which is solid unless it is walk-through (`World.settle`):
    /// the builders' `solid` only says what counts as in the way while the city is laid out.
    func addCollision(to world: World) {
        partSolids.removeAll()
        func owned(_ part: UInt32, from start: Int) {
            guard part != 0, world.solids.count > start else { return }
            partSolids[PartID.id(part), default: []].append(contentsOf: (start..<world.solids.count).map { Int32($0) })
        }
        for b in boxes where CityModel.collides(b) {
            let start = world.solids.count
            world.addSolid(b.aabb, metal: b.mat.isMetal, tag: SolidTag.box)
            owned(b.part, from: start)
        }
        // The trunks, each model's fitted once, all at the same time.
        let tTrunks = Date()
        let models = Array(Set(trees.compactMap { TreeTrunks.model($0) })).sorted()
        DispatchQueue.concurrentPerform(iterations: models.count) { k in _ = TreeTrunks.shape(models[k]) }
        let tFitted = Date()
        let solidsBefore = world.solids.count
        for t in trees {
            world.foliage.addTree(TreeSpecies(rawValue: t.kind) ?? .liveOak, at: t.position, scale: t.scale)
            guard let trunk = (TreeSpecies(rawValue: t.kind) ?? .liveOak).trunk else { continue }
            if let fitted = TreeTrunks.boxes(t, ground: { self.heightAt($0, $1) }) {
                for b in fitted { world.addSolid(b, tag: SolidTag.tree) }
                continue
            }
            // A model whose trunk can't be found: a post as thick as the species' trunk.
            let r = trunk.radius * t.scale, h = trunk.height * t.scale
            world.addSolid(AABB(min: t.position - float3(r, 0.3, r), max: t.position + float3(r, h, r)), tag: SolidTag.tree)
        }
        print(String(format: "collision: %d tree models' trunks fitted in %.2f s; %d trees, %d boxes of trunk, in %.2f s", models.count,
                     tFitted.timeIntervalSince(tTrunks), trees.count, world.solids.count - solidsBefore, Date().timeIntervalSince(tTrunks)))
        let t0 = Date()
        let rest = boxes.indices.filter { !CityModel.collides(boxes[$0]) && CityModel.drawnClose(boxes[$0]) && boxes[$0].walk == nil }
        _ = world.overlaps(AABB(min: .zero, max: .zero))  // the grid, built before the threads share it
        var settled = [World.Settled](repeating: .covered, count: rest.count)
        let boxes = self.boxes
        settled.withUnsafeMutableBufferPointer { out in
            DispatchQueue.concurrentPerform(iterations: (rest.count + 511) / 512) { c in
                for k in (c * 512)..<Swift.min(rest.count, (c + 1) * 512) {
                    let b = boxes[rest[k]]
                    out[k] = world.settle(b.aabb, shape: b.shape)
                }
            }
        }
        var added = 0, decals = 0
        // Beams, a short length at a time; props as the shapes they are drawn; the facades' trim and fittings.
        var shapes: [(bounds: AABB, inside: (float3) -> Bool, metal: Bool, tag: UInt8, part: UInt32)] = []
        // Beams and the upright props: points on them and the boxes they collide as, which prop (or -1), and the part of
        // a building a beam goes with.
        var pieces: [(points: [float3], boxes: [AABB], metal: Bool, prop: Int32, part: UInt32)] = []
        for beam in beams where beam.walk == nil {
            let d = beam.b - beam.a
            let n = Swift.max(1, Int((length(d) / 0.25).rounded(.up)))
            let r = beam.radius
            // Round the rod as well as along it: across its thickness, as well as down the middle.
            let axis = normalize(d)
            let side = normalize(abs(axis.y) < 0.9 ? cross(axis, float3(0, 1, 0)) : cross(axis, float3(1, 0, 0)))
            let up = cross(axis, side)
            let round = (0..<8).map { k -> float3 in
                let a = Float(k) * .pi / 4
                return (side * cos(a) + up * sin(a)) * r
            }
            for k in 0..<n {
                let a = beam.a + d * (Float(k) / Float(n)), c = beam.a + d * (Float(k + 1) / Float(n))
                var pts: [float3] = []
                // A rod thicker than a few centimetres always collides: points round it can't say its middle is covered.
                guard r <= 0.06 else {
                    pieces.append(([], [AABB(min: simd_min(a, c) - r, max: simd_max(a, c) + r)], beam.mat.isMetal, -1, beam.part))
                    continue
                }
                let steps = Swift.max(1, Int((length(c - a) / World.lookStep).rounded(.up)))
                for s in 0...steps {
                    let q = a + (c - a) * (Float(s) / Float(steps))
                    pts.append(q)
                    pts += round.map { q + $0 }
                }
                pieces.append((pts, [AABB(min: simd_min(a, c) - r, max: simd_max(a, c) + r)], beam.mat.isMetal, -1, beam.part))
            }
        }
        let t1 = Date()
        // Each model's shape fitted once, all at the same time.
        let names = Array(Set(props.filter { $0.walk == nil }.map { propModels[Int($0.model)] }))
        DispatchQueue.concurrentPerform(iterations: names.count) { k in _ = CityModel.localShape(names[k]) }
        let fitted = Date().timeIntervalSince(t1)
        for i in props.indices where props[i].walk == nil {
            if let upright = uprightProp(i) {
                pieces.append((World.points(on: upright), World.boxes(of: upright), false, Int32(i), 0))
            } else if let d = drawnProp(i) {
                shapes.append((d.bounds, d.inside, false, SolidTag.prop, 0))
            }
        }
        if let set = facades {
            for piece in set.pieces {
                guard let d = FacadeShapes.collider(piece) else { continue }
                shapes.append((d.bounds, d.inside, true, SolidTag.facade, piece.part))
            }
            for fb in set.boxes {
                let box = AABB(min: fb.min, max: fb.max)
                shapes.append((box, { _ in true }, fb.mat.isMetal, SolidTag.facade, fb.part))
            }
        }
        var shaped = [World.Settled](repeating: .covered, count: shapes.count)
        shaped.withUnsafeMutableBufferPointer { out in
            DispatchQueue.concurrentPerform(iterations: (shapes.count + 255) / 256) { c in
                for k in (c * 256)..<Swift.min(shapes.count, (c + 1) * 256) { out[k] = world.settle(bounds: shapes[k].bounds, inside: shapes[k].inside) }
            }
        }
        var pieced = [World.Settled](repeating: .covered, count: pieces.count)
        pieced.withUnsafeMutableBufferPointer { out in
            DispatchQueue.concurrentPerform(iterations: (pieces.count + 255) / 256) { c in
                for k in (c * 256)..<Swift.min(pieces.count, (c + 1) * 256) { out[k] = world.settle(points: pieces[k].points, boxes: pieces[k].boxes) }
            }
        }
        var shapeBoxes = 0
        for (k, s) in pieced.enumerated() {
            if case .solid(let parts) = s {
                let prop = pieces[k].prop
                let start = Int32(world.solids.count)
                for p in parts { world.addSolid(p, metal: pieces[k].metal, tag: prop >= 0 ? SolidTag.prop : SolidTag.beam) }
                if prop >= 0 { propSolids[prop] = start..<Int32(world.solids.count) }
                owned(pieces[k].part, from: Int(start))
                shapeBoxes += parts.count
            }
        }
        for (k, s) in shaped.enumerated() {
            if case .solid(let parts) = s {
                let start = world.solids.count
                for p in parts { world.addSolid(p, metal: shapes[k].metal, tag: shapes[k].tag) }
                owned(shapes[k].part, from: start)
                shapeBoxes += parts.count
            }
        }
        print(String(format: "collision: %d beams, props and facade pieces, %d boxes of collision added (%d prop models fitted in %.2f s), in %.2f s",
                     shapes.count + pieces.count, shapeBoxes, names.count, fitted, Date().timeIntervalSince(t1)))
        for (k, i) in rest.enumerated() {
            switch settled[k] {
            case .decal:
                self.boxes[i].walk = .decal
                decals += 1
            case .covered: break
            case .solid(let parts):
                let start = world.solids.count
                for p in parts { world.addSolid(p, metal: boxes[i].mat.isMetal, tag: SolidTag.box) }
                owned(boxes[i].part, from: start)
                added += parts.count
            }
        }
        print(String(format: "collision: %d boxes drawn close up and not marked solid: %d decals, %d within reach of collision, %d boxes of collision added, in %.2f s",
                     rest.count, decals, rest.count - decals - settled.filter { if case .solid = $0 { return true } else { return false } }.count, added,
                     Date().timeIntervalSince(t0)))
        // The pieces out in the open, and the props on them or that are one, which a mech goes through
        // (`SolidTag.piece`).
        if let s = structure {
            for b in s.buildings where b.piece {
                for id in b.parts {
                    for i in partSolids[id] ?? [] { world.retag(Int(i), SolidTag.piece) }
                    for p in s.riderProps[id] ?? [] { for i in propSolids[p] ?? 0..<0 { world.retag(Int(i), SolidTag.piece) } }
                }
            }
        }
    }
}

extension CityModel {
    /// The city's props drawn by the vegetation as its limestone scans, in place of their own models.
    static let scanned: [String: String] = {
        guard let rocks = VegetationLoader.manifest("scans.json")?["rocks"] as? [String: [String: Any]] else { return [:] }
        var out: [String: String] = [:]
        for (name, r) in rocks { if let lod = r["lod1"] as? String ?? r["lod0"] as? String { out[name] = lod } }
        for (old, new) in ["fr_rock_a": "ls_rock_a", "fr_rock_b": "ls_rock_b", "fr_rock_c": "ls_rock_c"] where out[new] != nil { out[old] = out[new] }
        return out
    }()

    /// The shape of the model drawn for a prop, in its own frame: prisms fitted to it (`PropCollider`).
    static func localShape(_ name: String) -> [Prism] {
        if let scan = scanned[name] { return PropCollider.fit(key: "scan:" + scan, triangles: ShapeReader.scan(scan)) }
        return PropCollider.fit(key: "model:" + name, triangles: ShapeReader.model(name))
    }

    /// A prop that stands upright as drawn (not a leaning ledge): its prisms in the world.
    func uprightProp(_ i: Int) -> [Prism]? {
        let p = props[i]
        let name = propModels[Int(p.model)]
        if CityModel.scanned[name] != nil { return nil }
        if p.tilt != .zero { return leaningProp(p, CityModel.localShape(name)) }
        let m = float4x4(translation: p.position) * float4x4(rotationY: p.yaw) * float4x4(scale: p.stretch * p.scale)
        return CityModel.localShape(name).map { pr in
            Prism(points: pr.points.map { let w = m.transformPoint(float3($0.x, 0, $0.y)); return float2(w.x, w.z) },
                  y0: m.transformPoint(float3(0, pr.y0, 0)).y, y1: m.transformPoint(float3(0, pr.y1, 0)).y)
        }
    }

    /// A prop as it is drawn: prisms fitted to the model drawn for it (`PropCollider`, in the model's own frame), the
    /// transform it is drawn with (a limestone ledge leaned down its slope as `RockSeat` seats it), its bounds, and
    /// whether a point is inside it. Collision and `--leak-report` both go by this.
    func drawnProp(_ i: Int) -> (bounds: AABB, inside: (float3) -> Bool)? {
        let p = props[i]
        let name = propModels[Int(p.model)]
        let local = CityModel.localShape(name)
        let m: float4x4
        if CityModel.scanned[name] != nil {
            let pitch = RockSeat.tilt(name, p.position.x, p.position.z, yaw: p.yaw, scale: p.scale) { self.groundAt($0, $1) }
            m = float4x4(translation: p.position) * float4x4(rotationY: p.yaw) * float4x4(rotationX: pitch) * float4x4(scale: float3(repeating: p.scale))
        } else {
            m = float4x4(translation: p.position) * p.turn * float4x4(scale: p.stretch * p.scale)
        }
        guard !local.isEmpty else { return nil }
        var lo = float3(repeating: .greatestFiniteMagnitude), hi = -lo
        for pr in local {
            for c in pr.points {
                for y in [pr.y0, pr.y1] {
                    let w = m.transformPoint(float3(c.x, y, c.y))
                    lo = simd_min(lo, w)
                    hi = simd_max(hi, w)
                }
            }
        }
        let inv = m.inverse
        return (AABB(min: lo, max: hi), { q in
            let l = inv.transformPoint(q)
            return local.contains { $0.y0 <= l.y && $0.y1 >= l.y && PropCollider.distance(float2(l.x, l.z), to: $0.points) == 0 }
        })
    }
}

/// The facade kit's pieces as collision: the box each fills in its own frame, read from the kit's file (no device needed),
/// placed as the piece is. Windows and doors fill openings meant to be climbed and walked through, so they don't count.
enum FacadeShapes {
    static let bounds: [FacadeModule: AABB] = {
        let file = AssetPath.root.appendingPathComponent("models/facade_kit/facade_kit.gltf")
        guard let data = try? Data(contentsOf: file), let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        let accessors = json["accessors"] as? [[String: Any]] ?? []
        let meshes = json["meshes"] as? [[String: Any]] ?? []
        var byName: [String: Int] = [:]
        for n in json["nodes"] as? [[String: Any]] ?? [] { if let name = n["name"] as? String, let mesh = n["mesh"] as? Int { byName[name] = mesh } }
        var out: [FacadeModule: AABB] = [:]
        for m in FacadeModule.allCases {
            guard let mesh = byName[m.node] else { continue }
            var lo = float3(repeating: .greatestFiniteMagnitude), hi = -lo
            for prim in meshes[mesh]["primitives"] as? [[String: Any]] ?? [] {
                guard let a = (prim["attributes"] as? [String: Int])?["POSITION"], let mn = accessors[a]["min"] as? [NSNumber],
                      let mx = accessors[a]["max"] as? [NSNumber], mn.count == 3, mx.count == 3 else { continue }
                lo = simd_min(lo, float3(mn[0].floatValue, mn[1].floatValue, mn[2].floatValue))
                hi = simd_max(hi, float3(mx[0].floatValue, mx[1].floatValue, mx[2].floatValue))
            }
            if lo.x <= hi.x { out[m] = AABB(min: lo, max: hi) }
        }
        return out
    }()

    /// Fills an opening: walked or climbed through (`--leak-report` lists them as such).
    static func opening(_ m: FacadeModule) -> WalkThrough? {
        switch m {
        case .winSash, .winSashPair, .winPlain, .winPlainPair, .winSteel, .winSteelWide, .rsWindowCurtain: return .window
        case .doorClassic, .doorSteel, .rsDoorCurtain: return .doorway
        case _ where m.windowUnit != nil: return .window
        default: return nil
        }
    }

    /// Round a piece as it is placed, whatever it is (a window's frame as well).
    static func placed(_ piece: FacadePiece) -> AABB? {
        guard var b = bounds[piece.module] ?? WindowKit.bounds(piece) else { return nil }
        b.max.y = Swift.min(b.max.y, piece.clipTop)
        guard b.max.y > b.min.y else { return nil }
        var lo = float3(repeating: .greatestFiniteMagnitude), hi = -lo
        for k in 0..<8 {
            let w = piece.world(float3(k & 1 == 0 ? b.min.x : b.max.x, k & 2 == 0 ? b.min.y : b.max.y, k & 4 == 0 ? b.min.z : b.max.z))
            lo = simd_min(lo, w)
            hi = simd_max(hi, w)
        }
        return AABB(min: lo, max: hi)
    }

    /// A piece's collision: its box placed as it is, or for a fire escape's stair a slope of steps up the way it climbs.
    static func collider(_ piece: FacadePiece) -> (bounds: AABB, inside: (float3) -> Bool)? {
        guard opening(piece.module) == nil, var b = bounds[piece.module] else { return nil }
        b.max.y = Swift.min(b.max.y, piece.clipTop)
        guard b.max.y > b.min.y else { return nil }
        var lo = float3(repeating: .greatestFiniteMagnitude), hi = -lo
        for k in 0..<8 {
            let c = float3(k & 1 == 0 ? b.min.x : b.max.x, k & 2 == 0 ? b.min.y : b.max.y, k & 4 == 0 ? b.min.z : b.max.z)
            let w = piece.world(c)
            lo = simd_min(lo, w)
            hi = simd_max(hi, w)
        }
        let world = AABB(min: lo, max: hi)
        guard piece.module == .feStairs else { return (world, { _ in true }) }
        // The flight climbs along its own +x, from its foot at the low end to the deck above.
        let o = piece.origin, r = piece.face.right * piece.scale.x
        let x0 = b.min.x, x1 = b.max.x, y0 = b.min.y, y1 = b.max.y
        return (world, { q in
            let along = dot(q - o, r) / Swift.max(dot(r, r), 1e-6)
            let f = simd_clamp((along - x0) / Swift.max(x1 - x0, 1e-3), 0, 1)
            let height = (q.y - o.y) / Swift.max(piece.scale.y, 1e-3)
            return height <= y0 + (y1 - y0) * f + 0.15 && height >= y0 + (y1 - y0) * f - 0.6
        })
    }
}

extension Terrain {
    /// A terrain from heights already worked out.
    convenience init(minX: Float, minZ: Float, cell: Float, nx: Int, nz: Int, heights: [Float]) {
        self.init(precomputed: (minX, minZ, cell, nx, nz, heights))
    }
}
