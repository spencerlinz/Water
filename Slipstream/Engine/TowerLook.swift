import Foundation
import Metal
import simd

/// How downtown's towers are faced: each has a facade system of its own (`towerDesigns` in `Shaders/Gfx/Towers.msl`:
/// a unitised curtain wall, deep fins, precast ribbons, stone piers, flats with balconies...), picked by the kind of
/// windows the map gave it and by where it stands. Looks only: nothing of it is in the map's own data (`CityBox`), so a
/// map stays exactly as it was (`--map-hash`), and it is worked out the same on every machine.
///
/// The faces of a tower's sections are drawn by their own pipeline (`tower_fs`). `CityMesher` marks them by what it adds to
/// a vertex's `fw` and `fh` (half the face's width and its height, metres): `fh` + 512 x (1 + the tower's seed), `fw` +
/// 512 x (8 x its design + the flags below).
struct TowerLook {
    var design: Int
    /// 0...255: what varies from one tower of a design to the next.
    var seed: Int
    /// What its piers, bands and parapet are made of: the pattern of a material, in one of `stones`.
    var mat: CityMat
    var tint: UInt8

    /// The face stands on the ground (a lobby at its foot); ends at a roof (plant behind louvres at its top); is a crown (a
    /// slope or a point of glass with nothing but light behind it).
    static let base = 1, cap = 2, crown = 4
    /// Not a face but a piece of it: plain (a parapet, a fin, a canopy), or all louvres (a plant room).
    static let plain = 5, louvres = 6
    static let mark: Float = 512

    /// The colours of its stone, precast and brick, by `tint` (`towerStones` in Towers.msl).
    enum Stone: UInt8 { case white, grey, limestone, granite, rose, brick, brownBrick, buffBrick, charcoal, silver, sand, terracotta }
    static let stones: [float3] = [
        float3(0.54, 0.52, 0.475), float3(0.39, 0.385, 0.365), float3(0.47, 0.42, 0.35), float3(0.23, 0.23, 0.235), float3(0.33, 0.24, 0.205), float3(0.215, 0.115, 0.085),
        float3(0.12, 0.08, 0.065), float3(0.38, 0.30, 0.21), float3(0.065, 0.067, 0.072), float3(0.50, 0.51, 0.52), float3(0.43, 0.385, 0.32), float3(0.30, 0.185, 0.13),
    ]

    func coded(halfWidth hw: Float, height h: Float, flags: Int) -> (fw: Float, fh: Float) {
        (hw + TowerLook.mark * Float(design * 8 + flags), h + TowerLook.mark * Float(1 + seed))
    }

    static func hash(_ x: Float, _ z: Float) -> UInt64 {
        var s = SplitMix(UInt64(bitPattern: Int64(x.rounded())) &* 0x9E37_79B9 ^ UInt64(bitPattern: Int64(z.rounded())) &* 0xC2B2_AE35)
        _ = s.next()
        return s.next()
    }

    /// The skyline's own towers, by the corner they were built from (`AustinMap.downtown`): design, material and tint.
    private static let landmarks: [SIMD2<Int32>: (Int, CityMat, Stone)] = [
        SIMD2(-228, 68): (4, .concrete, .white),       // the stacked tower: white slab edges, clear glass
        SIMD2(110, 70): (1, .concrete, .silver),       // the slender tallest: aluminium fins
        SIMD2(30, -104): (0, .concrete, .silver),      // the pointed crown: silver-blue
        SIMD2(-150, 150): (6, .concrete, .grey),       // the sail: a sheer teal mirror
        SIMD2(-312, -20): (8, .concrete, .white),      // the slanted flats: balconies
        SIMD2(196, -30): (3, .dressed, .limestone),    // the stepped one: limestone piers
        SIMD2(-60, 68): (1, .concrete, .silver),       // the spire: fins over blue glass
        SIMD2(110, 145): (5, .concrete, .charcoal),    // on the water: dark bronze
        SIMD2(30, 140): (7, .concrete, .white),        // on the water: a white frame
        SIMD2(-60, -100): (3, .dressed, .rose),        // rose granite piers, stepped
        SIMD2(195, 60): (9, .concrete, .silver),       // sunshades
        SIMD2(-140, 60): (4, .concrete, .grey),        // grey slab edges
        SIMD2(355, 132): (8, .concrete, .sand),
        SIMD2(415, 132): (7, .concrete, .charcoal),
    ]

    static func of(_ b: StructureBuilding, facade: UInt8) -> TowerLook {
        let h = hash(b.x0, b.z0)
        let seed = Int((h >> 8) & 255)
        if let l = landmarks[SIMD2(Int32(b.x0.rounded()), Int32(b.z0.rounded()))] {
            return TowerLook(design: l.0, seed: seed, mat: l.1, tint: l.2.rawValue)
        }
        let pick = Int((h >> 20) & 0xFFFF), shade = Int((h >> 40) & 0xFFFF)
        let designs: [Int]
        switch Facade(rawValue: facade & 15) ?? .none {
        case .curtain: designs = [0, 5, 6, 9, 1]
        case .ribbon: designs = [2, 9, 3, 2]
        case .condo: designs = [4, 8, 7]
        case .apartment: designs = [10, 8, 10]
        default: designs = [11, 3, 2, 10]
        }
        let d = designs[pick % designs.count]
        let panels: [(CityMat, Stone)]
        switch d {
        case 2: panels = [(.concrete, .white), (.dressed, .limestone), (.concrete, .grey), (.dressed, .granite)]
        case 3: panels = [(.dressed, .limestone), (.dressed, .granite), (.dressed, .white), (.dressed, .rose)]
        case 4, 7, 8: panels = [(.concrete, .white), (.concrete, .grey), (.concrete, .sand), (.concrete, .charcoal)]
        case 10: panels = [(.brick, .brick), (.sootbrick, .brownBrick), (.brick, .buffBrick), (.brick, .terracotta)]
        case 11: panels = [(.concrete, .white), (.dressed, .sand), (.concrete, .grey), (.dressed, .limestone)]
        default: panels = [(.concrete, .silver), (.concrete, .grey), (.concrete, .charcoal)]
        }
        let p = panels[shade % panels.count]
        return TowerLook(design: d, seed: seed, mat: p.0, tint: p.1.rawValue)
    }

    /// What a design looks like in another tower's glass: the colour of what isn't glass, and how much of it is.
    private static let seen: [(float3, Float)] = [
        (float3(0.35, 0.40, 0.46), 0.90), (float3(0.52, 0.54, 0.56), 0.70), (float3(0.55, 0.52, 0.47), 0.58), (float3(0.52, 0.47, 0.40), 0.50),
        (float3(0.58, 0.58, 0.56), 0.72), (float3(0.09, 0.08, 0.075), 0.70), (float3(0.20, 0.34, 0.35), 0.96), (float3(0.60, 0.59, 0.57), 0.52),
        (float3(0.55, 0.55, 0.53), 0.55), (float3(0.46, 0.50, 0.50), 0.85), (float3(0.32, 0.20, 0.15), 0.24), (float3(0.52, 0.49, 0.44), 0.30),
    ]
    /// A block of a tower (its body, a step of its crown) as it is seen in another's glass: the sections it is cut into,
    /// and its rows for the shader: its corners (with its floors' height and how much of it is glass) and its colour.
    struct Block {
        var parts: [UInt32]
        var rows: [float4]
    }
    static let maxReflected = 64

    /// The city's blocks, the tallest first, at most `maxReflected`; and a row to go before them: the ground's height
    /// round them, and their highest top.
    static func blocks(_ city: CityModel, looks: [Int32: TowerLook]) -> (head: float4, blocks: [Block]) {
        guard let s = city.structure, !looks.isEmpty else { return (.zero, []) }
        var out: [(size: Float, block: Block)] = []
        var ground: Float = 0, top: Float = 0
        for (bi, look) in looks.sorted(by: { $0.key < $1.key }) {
            let b = s.buildings[Int(bi)]
            var faces: [(box: AABB, parts: [UInt32])] = []
            for id in b.parts {
                guard let f = s.frame(of: id) else { continue }
                if let k = faces.firstIndex(where: { $0.box.min == f.min && $0.box.max == f.max }) { faces[k].parts.append(id) } else { faces.append((f, [id])) }
            }
            ground += b.base
            let (colour, glass) = seen[look.design]
            for (f, parts) in faces {
                let size = f.max - f.min
                guard size.y > 6, size.x > 4, size.z > 4 else { continue }
                top = Swift.max(top, f.max.y)
                let c = [2, 3, 4, 7, 8, 10, 11].contains(look.design) ? stones[Int(look.tint)] : colour
                out.append((size.y * Swift.max(size.x, size.z),
                            Block(parts: parts, rows: [float4(f.min, 3.4 + Float(look.seed % 7) * 0.1), float4(f.max, glass), float4(c, Float(look.seed))])))
            }
        }
        out.sort { $0.size != $1.size ? $0.size > $1.size : $0.block.rows[0].x < $1.block.rows[0].x }
        return (float4(0, ground / Float(looks.count), top, 0), out.prefix(maxReflected).map { $0.block })
    }

    /// What `tower_fs` is given of them (buffer 15): how many, then each still mostly standing.
    static func reflected(_ head: float4, _ blocks: [Block], down: PartBits?) -> [float4] {
        let up = down.map { d in d.isEmpty ? blocks : blocks.filter { b in b.parts.filter { d.contains($0) }.count * 2 <= b.parts.count } } ?? blocks
        return [float4(Float(up.count), head.y, head.z, 0)] + up.flatMap { $0.rows }
    }

    /// Every tower's look, by its building's place in the city's structure: picked by the windows the map gave it.
    static func all(_ city: CityModel) -> [Int32: TowerLook] {
        guard let s = city.structure, s.buildings.contains(where: { $0.tower }) else { return [:] }
        var out: [Int32: TowerLook] = [:]
        for box in city.boxes where box.facade & 15 != 0 && box.part != 0 && !PartID.isRider(box.part) {
            let id = PartID.id(box.part)
            guard s.frame(of: id) != nil else { continue }
            let bi = s.building(of: id)
            if out[bi] == nil { out[bi] = of(s.buildings[Int(bi)], facade: box.facade) }
        }
        return out
    }
}
