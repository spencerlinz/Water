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
    /// The buildings' outsides, dressed (`Facades.swift`): window units, trim, glass and weathering. Decoration only.
    var facades: FacadeSet?
    /// Model names for `CityProp.model`, and for each tree kind.
    var propModels: [String] = []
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

    var waterLevel: Float = 4
    /// Pools above the river: rectangle in x/z and their surface.
    var pools: [(x0: Float, x1: Float, z0: Float, z1: Float, level: Float)] = []
    var waterColor = float3(0.08, 0.16, 0.13)
    /// The water as drawn and swum in, where the map has made one (`Water.swift`).
    var water: WaterField?

    private(set) var chunks: [CityChunk] = []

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

    /// Whether a box is registered as collision.
    static func collides(_ b: CityBox) -> Bool { b.flags & CityBox.solid != 0 }

    /// Why a box may be walked through, if it may.
    static func walkThrough(_ b: CityBox) -> WalkThrough? { b.walk }

    /// Registers all collision with a world: every solid box, and a trunk for each tree, and its leaves for sight.
    func addCollision(to world: World) {
        for b in boxes where CityModel.collides(b) {
            world.addSolid(b.aabb, metal: b.mat.isMetal)
        }
        for t in trees {
            world.foliage.addTree(TreeSpecies(rawValue: t.kind) ?? .liveOak, at: t.position, scale: t.scale)
            guard let trunk = (TreeSpecies(rawValue: t.kind) ?? .liveOak).trunk else { continue }
            let r = trunk.radius * t.scale, h = trunk.height * t.scale
            world.addSolid(AABB(min: t.position - float3(r, 0.3, r), max: t.position + float3(r, h, r)))
        }
    }
}

extension Terrain {
    /// A terrain from heights already worked out.
    convenience init(minX: Float, minZ: Float, cell: Float, nx: Int, nz: Int, heights: [Float]) {
        self.init(precomputed: (minX, minZ, cell, nx, nz, heights))
    }
}
