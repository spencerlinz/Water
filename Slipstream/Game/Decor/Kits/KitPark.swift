import Foundation
import simd

/// Kit: park. Parks: picnic tables, pavilions, playgrounds, barbecue pits, trail signs, fences, bleachers, food trucks' patios, water fountains, stages.
/// Catalog page: `Docs/decor/kit-park.md`.
///
/// Every piece is `static func <piece>(_ p: Placer, ...) -> Bool`: it reserves its footprint and builds only if it fits.
/// Back of a piece at v = 0, facing +v, centred on u = 0. All pieces are outdoor (solid | small). Arrangements take a
/// `DecorContext` and a spot in world x/z and place only through `ctx.outdoors`.
enum KitPark: DecorKit {
    static let name = "park"

    // MARK: palette

    /// Brown stain for park wood, redwood, weathered grey, white paint.
    static let stain: UInt8 = CityTint.wall(7)
    static let redwood: UInt8 = CityTint.burntOrange
    static let weathered: UInt8 = CityTint.wall(11)
    static let whitePaint: UInt8 = CityTint.siding(0)
    /// Playground plastic and paint.
    static let toyBlue: UInt8 = CityTint.siding(2)
    static let toyGreen: UInt8 = 14
    static let toyOrange: UInt8 = CityTint.wall(3)
    static let toyYellow: UInt8 = CityTint.siding(1)
    private static let black: UInt8 = CityTint.tar
    private static let steelGrey: UInt8 = CityTint.darkConcrete
    private static let pale: UInt8 = CityTint.lightConcrete

    /// Fence families for `parkFence` and `fenceRun`.
    enum Fence {
        /// Ranch split rail, 0.85 m, two rails: the cheapest line to mark a lawn edge.
        case splitRail
        /// White picket, 0.95 m: playgrounds, gardens.
        case picket
        /// Chain link, 2.0 m (more with `height`): courts, ball fields, dog runs.
        case chainLink
        /// Wrought-iron park railing on stone piers, 1.3 m.
        case iron
        /// Solid board fence, 1.8 m: outfield walls, back lots, screens.
        case board

        var segment: Float {
            switch self {
            case .chainLink, .board: return 5
            default: return 4
            }
        }
    }

    // MARK: small helpers

    /// A wheel from three overlapping boxes (an octagon). The disc is in the u-y plane when the axle runs along v.
    private static func wheel(_ p: Placer, u: Float, v: Float, y: Float, r: Float, thick: Float, axisV: Bool, tint: UInt8 = black) {
        for (k, (hu, hy)) in [(r, r * 0.62), (r * 0.62, r), (r * 0.86, r * 0.86)].enumerated() {
            let t = (thick + Float(k) * 0.006) * 0.5
            if axisV { p.box(u - hu, u + hu, v - t, v + t, y - hy, y + hy, .white, tint: tint, solid: false) }
            else { p.box(u - t, u + t, v - hu, v + hu, y - hy, y + hy, .white, tint: tint, solid: false) }
        }
    }

    @inline(__always)
    private static func post(_ p: Placer, _ u: Float, _ v: Float, _ w: Float, _ y0: Float, _ y1: Float, _ mat: CityMat, _ tint: UInt8 = 0,
                             solid: Bool = true) {
        p.box(u - w * 0.5, u + w * 0.5, v - w * 0.5, v + w * 0.5, y0, y1, mat, tint: tint, solid: solid)
    }

    // MARK: picnic table

    /// A picnic table with two attached benches, its length along u. Footprint u ±length/2, v 0...1.9; 0.77 m top.
    @discardableResult
    static func picnicTable(_ p: Placer, length: Float = 1.8, tint: UInt8 = stain) -> Bool {
        let l = Swift.max(length, 1.2)
        guard p.reserve(-l * 0.5, l * 0.5, 0, 1.9) else { return false }
        rawPicnicTable(p, length: l, tint: tint)
        return true
    }

    /// Painted white boards are drawn with the white material, everything else with wood.
    private static func timber(_ tint: UInt8) -> CityMat { tint == whitePaint ? .white : .wood }

    private static func rawPicnicTable(_ p: Placer, length l: Float, tint: UInt8) {
        let hl = l * 0.5, wd = timber(tint)
        // The scanned timber picnic table (long along its z), fitted to the length and the benches' depth.
        if tint != whitePaint, p.model("wooden_picnic_table", -hl, hl, 0, 1.9, turn: 1, height: 0.77, stretch: true, collideTop: 0.77) { return }
        p.box(-hl, hl, 0.55, 1.35, 0.70, 0.77, wd, tint: tint)
        p.box(-hl, hl, 0.0, 0.28, 0.39, 0.45, wd, tint: tint)
        p.box(-hl, hl, 1.62, 1.90, 0.39, 0.45, wd, tint: tint)
        for s: Float in [-1, 1] {
            let u = s * (hl - 0.28)
            p.beam(float3(u, 0, 0.14), float3(u, 0.70, 0.95), radius: 0.04, wd, tint: tint)
            p.beam(float3(u, 0, 1.76), float3(u, 0.70, 0.95), radius: 0.04, wd, tint: tint)
            p.box(u - 0.04, u + 0.04, 0.14, 1.76, 0.33, 0.39, wd, tint: tint, solid: false)
        }
    }

    // MARK: pavilion

    /// A park pavilion: tall posts, a gabled roof (ridge along u), a stone half wall along the back with a gap in the
    /// middle and picnic tables underneath. `width` and `depth` are the roof's overall size.
    /// Footprint u ±width/2, v 0...depth; roof at 2.9 m; wall 1.05 m (chest-high cover).
    @discardableResult
    static func pavilion(_ p: Placer, width: Float = 6.5, depth: Float = 4.5, tint: UInt8 = stain, roof: UInt8 = redwood, tables: Bool = true) -> Bool {
        let w = Swift.max(width, 4.5), d = Swift.max(depth, 3.6), hw = w * 0.5
        guard p.reserve(-hw, hw, 0, d) else { return false }
        let pu = hw - 0.5, v0: Float = 0.5, v1 = d - 0.5
        // Concrete pad and posts
        p.box(-pu - 0.3, pu + 0.3, v0 - 0.3, v1 + 0.3, -0.3, 0.06, .concrete, tint: pale, solid: false)
        var xs: [Float] = [-pu, pu]
        let mids = Int((w - 1) / 4.5)
        if mids > 1 { for i in 1..<mids { xs.append(-pu + 2 * pu * Float(i) / Float(mids)) } }
        for u in xs {
            post(p, u, v0, 0.24, -0.4, 2.9, .wood, tint)
            post(p, u, v1, 0.24, -0.4, 2.9, .wood, tint)
            p.box(u - 0.07, u + 0.07, v0, v1, 2.72, 2.9, .wood, tint: tint, solid: false)
        }
        p.box(-pu - 0.12, pu + 0.12, v0 - 0.1, v0 + 0.1, 2.62, 2.9, .wood, tint: tint, solid: false)
        p.box(-pu - 0.12, pu + 0.12, v1 - 0.1, v1 + 0.1, 2.62, 2.9, .wood, tint: tint, solid: false)
        // Roof: ridge along u
        let rise = Swift.min(1.15, d * 0.24)
        p.box(-hw, hw, 0, d, 2.9, 2.9 + rise, .roof, tint: roof, shape: .gableX)
        // Half wall at the back with a gap
        let wall = CityTint.limestone
        if w >= 5.5 {
            p.box(-pu + 0.12, -0.7, v0 - 0.15, v0 + 0.15, -0.3, 1.05, .ashlar, tint: wall)
            p.box(0.7, pu - 0.12, v0 - 0.15, v0 + 0.15, -0.3, 1.05, .ashlar, tint: wall)
        } else {
            p.box(-pu + 0.12, pu - 0.12, v0 - 0.15, v0 + 0.15, -0.3, 1.05, .ashlar, tint: wall)
        }
        if tables {
            let len: Float = 2.2
            let cols = Swift.max(1, Int((w - 1.2) / (len + 0.5)))
            let rows = d >= 6.9 ? 2 : 1
            for r in 0..<rows {
                let v = 1.0 + Float(r) * 2.6
                for c in 0..<cols {
                    let u = (Float(c) - Float(cols - 1) * 0.5) * (len + 0.5)
                    rawPicnicTable(p.moved(u, v), length: len, tint: tint)
                }
            }
        }
        return true
    }

    // MARK: gazebo

    /// A white gazebo on a low step: four posts, balustrade (0.9 m) on the back and sides, open front, pyramid roof.
    /// Footprint u ±size/2, v 0...size (roof included); floor 0.2 m.
    @discardableResult
    static func gazebo(_ p: Placer, size: Float = 4.0, tint: UInt8 = whitePaint, roof: UInt8 = toyGreen) -> Bool {
        let s = Swift.max(size, 3), hs = s * 0.5
        guard p.reserve(-hs, hs, 0, s) else { return false }
        let a = hs - 0.45, v0: Float = 0.45, v1 = s - 0.45
        p.box(-a - 0.2, a + 0.2, v0 - 0.2, v1 + 0.2, -0.4, 0.2, .dressed, tint: CityTint.limestone)
        p.box(-0.7, 0.7, v1 + 0.2, v1 + 0.45, -0.4, 0.1, .dressed, tint: CityTint.limestone)
        for u: Float in [-a, a] { for v in [v0, v1] { post(p, u, v, 0.16, 0.2, 2.55, .white, tint) } }
        // Balustrade: back and both sides, rails solid and pickets for show.
        func rails(_ u0: Float, _ u1: Float, _ v: Float, alongU: Bool) {
            if alongU {
                p.box(u0, u1, v - 0.05, v + 0.05, 0.84, 0.94, .white, tint: tint)
                p.box(u0, u1, v - 0.04, v + 0.04, 0.28, 0.36, .white, tint: tint)
                let n = Int((u1 - u0) / 0.4)
                for i in 0..<n { let u = u0 + (Float(i) + 0.5) * (u1 - u0) / Float(n); post(p, u, v, 0.05, 0.36, 0.84, .white, tint, solid: false) }
            } else {
                p.box(v - 0.05, v + 0.05, u0, u1, 0.84, 0.94, .white, tint: tint)
                p.box(v - 0.04, v + 0.04, u0, u1, 0.28, 0.36, .white, tint: tint)
                let n = Int((u1 - u0) / 0.4)
                for i in 0..<n { let t = u0 + (Float(i) + 0.5) * (u1 - u0) / Float(n); post(p, v, t, 0.05, 0.36, 0.84, .white, tint, solid: false) }
            }
        }
        rails(-a + 0.08, a - 0.08, v0, alongU: true)
        rails(v0 + 0.08, v1 - 0.08, -a, alongU: false)
        rails(v0 + 0.08, v1 - 0.08, a, alongU: false)
        // Front: two short returns leaving a 1.4 m opening.
        rails(-a + 0.08, -0.7, v1, alongU: true)
        rails(0.7, a - 0.08, v1, alongU: true)
        // Eaves ring and roof
        p.box(-a - 0.1, a + 0.1, v0 - 0.1, v0 + 0.1, 2.4, 2.58, .white, tint: tint, solid: false)
        p.box(-a - 0.1, a + 0.1, v1 - 0.1, v1 + 0.1, 2.4, 2.58, .white, tint: tint, solid: false)
        p.box(-hs, hs, 0, s, 2.55, 3.85, .roof, tint: roof, shape: .pyramid)
        post(p, 0, s * 0.5, 0.14, 3.8, 4.3, .white, steelGrey, solid: false)
        return true
    }

    // MARK: playground

    /// A fort tower: four posts, a deck at 1.2 m with guard panels (to 1.9 m) on the back, left and right sides and a
    /// pitched roof. `u`, `v` is the tower's back-left corner. Used by `slide` and `playStructure`.
    private static func playTower(_ p: Placer, u: Float, v: Float, w: Float = 1.3, d: Float = 1.3, tint: UInt8, panel: UInt8,
                                  openLeft: Bool = false, openRight: Bool = false, roofTint: UInt8) {
        let u1 = u + w, v1 = v + d
        for pu in [u + 0.06, u1 - 0.06] { for pv in [v + 0.06, v1 - 0.06] { post(p, pu, pv, 0.12, 0, 2.3, .white, tint) } }
        p.box(u, u1, v, v1, 1.12, 1.24, .wood, tint: stain)
        // guard panels
        p.box(u + 0.02, u1 - 0.02, v + 0.0, v + 0.05, 1.24, 1.95, .wood, tint: panel)
        if !openLeft { p.box(u, u + 0.05, v + 0.05, v1 - 0.02, 1.24, 1.95, .wood, tint: panel) }
        if !openRight { p.box(u1 - 0.05, u1, v + 0.05, v1 - 0.02, 1.24, 1.95, .wood, tint: panel) }
        // front rail
        p.box(u + 0.02, u1 - 0.02, v1 - 0.05, v1, 1.24, 1.30, .white, tint: tint, solid: false)
        p.box(u - 0.1, u1 + 0.1, v - 0.1, v1 + 0.1, 2.3, 2.3 + 0.5, .roof, tint: roofTint, shape: .gableX)
    }

    /// A free-standing playground slide with a fort tower, a ladder and a wedge slide on the right.
    /// Footprint u ±0.95, v 0...3.6; deck 1.2 m, panels 1.95 m. Cover: tower back (low, partial).
    @discardableResult
    static func slide(_ p: Placer, tint: UInt8 = toyBlue, roof: UInt8 = toyOrange) -> Bool {
        guard p.reserve(-0.95, 0.95, 0, 3.6) else { return false }
        playTower(p, u: -0.65, v: 0, w: 1.3, d: 1.3, tint: tint, panel: toyYellow, openLeft: true, openRight: true, roofTint: roof)
        // ladder at the front left
        for u: Float in [-0.6, -0.1] { p.beam(float3(u, 0, 1.95), float3(u, 1.2, 1.3), radius: 0.03, .white, tint: tint) }
        for i in 0..<4 {
            let t = (Float(i) + 0.6) / 4.4
            p.box(-0.6, -0.1, 1.95 - 0.65 * t - 0.03, 1.95 - 0.65 * t + 0.03, 1.2 * t - 0.03, 1.2 * t + 0.03, .white, tint: steelGrey, solid: false)
        }
        // slide
        p.box(0.1, 0.6, 1.3, 3.5, 0, 1.2, .white, tint: pale, solid: false, shape: .wedgeNZ)
        for u: Float in [0.1, 0.6 - 0.04] { p.box(u, u + 0.04, 1.3, 3.5, 0, 1.3, .white, tint: tint, solid: false, shape: .wedgeNZ) }
        return true
    }

    /// A big play structure: two fort towers joined by a bridge, a climbing wall, a slide and a ladder.
    /// Footprint u ±2.2, v 0...3.9; decks 1.2 m. Cover: tower panels and bridge walls (the whole structure is a fort).
    @discardableResult
    static func playStructure(_ p: Placer, tint: UInt8 = toyGreen, panel: UInt8 = toyYellow, roof: UInt8 = toyOrange) -> Bool {
        guard p.reserve(-2.2, 2.2, 0, 3.9) else { return false }
        playTower(p, u: -2.1, v: 0.1, tint: tint, panel: panel, openRight: true, roofTint: roof)
        playTower(p, u: 0.8, v: 0.1, tint: tint, panel: panel, openLeft: true, roofTint: CityTint.siding(2))
        // bridge deck and low walls
        p.box(-0.8, 0.8, 0.4, 1.0, 1.12, 1.2, .wood, tint: stain)
        p.box(-0.8, 0.8, 0.38, 0.44, 1.2, 1.85, .wood, tint: panel)
        p.box(-0.8, 0.8, 0.96, 1.02, 1.2, 1.55, .wood, tint: panel, solid: false)
        // climbing wall on the front of the right tower
        p.box(0.8, 2.1, 1.4, 1.5, 0.0, 1.24, .wood, tint: toyBlue)
        let holds: [(Float, Float, UInt8)] = [(0.95, 0.2, 10), (1.3, 0.45, 49), (1.7, 0.3, 48), (1.1, 0.8, 49), (1.55, 0.95, 10), (1.9, 0.7, CityTint.siding(1))]
        for h in holds { p.box(h.0 - 0.07, h.0 + 0.07, 1.5, 1.57, h.1 - 0.06, h.1 + 0.06, .white, tint: h.2, solid: false) }
        // ladder and slide off the left tower
        for u: Float in [-1.9, -1.5] { p.beam(float3(u, 0, 2.15), float3(u, 1.2, 1.4), radius: 0.03, .white, tint: tint) }
        for i in 0..<5 {
            let t = (Float(i) + 0.6) / 5.4
            p.box(-1.9, -1.5, 2.15 - 0.75 * t - 0.03, 2.15 - 0.75 * t + 0.03, 1.2 * t - 0.03, 1.2 * t + 0.03, .white, tint: steelGrey, solid: false)
        }
        p.box(-1.2, -0.7, 1.4, 3.8, 0, 1.2, .white, tint: pale, solid: false, shape: .wedgeNZ)
        for u: Float in [-1.2, -0.74] { p.box(u, u + 0.04, 1.4, 3.8, 0, 1.3, .white, tint: tint, solid: false, shape: .wedgeNZ) }
        // fireman's pole
        p.beam(float3(1.95, 0, 0.9), float3(1.95, 1.2, 0.9), radius: 0.025, .white, tint: pale)
        return true
    }

    /// A swing set with `swings` seats (1...6) on a metal A-frame. Footprint u ±(swings × 0.375 + 0.45), v 0...2.6;
    /// beam at 2.4 m. No cover (nothing solid): it is a landmark.
    @discardableResult
    static func swingSet(_ p: Placer, swings: Int = 3, tint: UInt8 = toyBlue) -> Bool {
        let n = Swift.max(1, Swift.min(swings, 6))
        let hw = Float(n) * 0.375 + 0.45
        guard p.reserve(-hw, hw, 0, 2.6) else { return false }
        // The scanned A-frame swing (two seats), whichever way round fits the space.
        if p.fitModel([("play_swings", 0), ("play_swings", 1)], -hw, hw, 0, 2.6, height: 2.6, grow: 1.25, minScale: 0.7, centred: true,
                      collideTop: 0.5) != nil { return true }
        let vc: Float = 1.3, top: Float = 2.4
        p.box(-hw, hw, vc - 0.06, vc + 0.06, top - 0.12, top, .white, tint: tint, solid: false)
        for s: Float in [-1, 1] {
            let u = s * (hw - 0.1)
            p.beam(float3(u, top - 0.06, vc), float3(u, 0, 0.15), radius: 0.05, .white, tint: tint)
            p.beam(float3(u, top - 0.06, vc), float3(u, 0, 2.45), radius: 0.05, .white, tint: tint)
            post(p, u, vc, 0.14, top - 0.12, top, .white, tint, solid: false)
            post(p, u, 0.15, 0.2, 0, 0.06, .white, steelGrey, solid: false)
            post(p, u, 2.45, 0.2, 0, 0.06, .white, steelGrey, solid: false)
        }
        for i in 0..<n {
            let u = (Float(i) - Float(n - 1) * 0.5) * 0.75
            let lean: Float = i % 2 == 0 ? 0.0 : 0.35
            for c: Float in [-0.17, 0.17] {
                p.beam(float3(u + c, top - 0.1, vc), float3(u + c, 0.5, vc + lean), radius: 0.012, .white, tint: steelGrey)
            }
            p.box(u - 0.22, u + 0.22, vc + lean - 0.09, vc + lean + 0.09, 0.44, 0.5, .linen, tint: black, solid: false)
        }
        return true
    }

    /// A seesaw: tilted plank on a short post. Footprint u ±1.4, v 0...0.8; fulcrum 0.45 m solid, plank not solid.
    @discardableResult
    static func seesaw(_ p: Placer, tint: UInt8 = toyOrange) -> Bool {
        guard p.reserve(-1.4, 1.4, 0, 0.8) else { return false }
        if p.fitModel([("play_seesaw", 1), ("play_seesaw", 0)], -1.4, 1.4, 0, 0.8, grow: 1.4, minScale: 0.7, centred: true,
                      collideTop: 0.5) != nil { return true }
        p.box(-0.12, 0.12, 0.2, 0.6, 0, 0.5, .white, tint: steelGrey)
        p.beam(float3(-1.25, 0.28, 0.4), float3(1.25, 0.92, 0.4), radius: 0.09, .wood, tint: tint)
        for (u, y) in [(-1.12 as Float, 0.28 as Float), (1.12, 0.88)] {
            p.box(u - 0.16, u + 0.16, 0.25, 0.55, y - 0.04, y + 0.04, .wood, tint: toyBlue, solid: false)
            p.beam(float3(u, y, 0.4), float3(u, y + 0.3, 0.4), radius: 0.015, .white, tint: steelGrey)
            p.beam(float3(u - 0.1, y + 0.3, 0.4), float3(u + 0.1, y + 0.3, 0.4), radius: 0.015, .white, tint: steelGrey)
        }
        return true
    }

    /// A sandbox with a wooden frame (not solid, you step in), a toy bucket and shovel. Footprint u ±width/2, v 0...depth.
    @discardableResult
    static func sandbox(_ p: Placer, width: Float = 2.6, depth: Float = 2.6, tint: UInt8 = stain) -> Bool {
        let w = Swift.max(width, 1.6), d = Swift.max(depth, 1.6), hw = w * 0.5
        guard p.reserve(-hw, hw, 0, d) else { return false }
        p.box(-hw + 0.1, hw - 0.1, 0.1, d - 0.1, -0.1, 0.16, .dirt, tint: CityTint.sand, solid: false)
        p.box(-hw, hw, 0, 0.12, 0, 0.3, .wood, tint: tint, solid: false)
        p.box(-hw, hw, d - 0.12, d, 0, 0.3, .wood, tint: tint, solid: false)
        p.box(-hw, -hw + 0.12, 0.12, d - 0.12, 0, 0.3, .wood, tint: tint, solid: false)
        p.box(hw - 0.12, hw, 0.12, d - 0.12, 0, 0.3, .wood, tint: tint, solid: false)
        p.box(0.2, 0.42, d * 0.5, d * 0.5 + 0.22, 0.14, 0.34, .white, tint: toyOrange, solid: false)
        p.beam(float3(-0.4, 0.17, d * 0.5 - 0.3), float3(-0.15, 0.25, d * 0.5 - 0.05), radius: 0.02, .white, tint: toyBlue)
        return true
    }

    /// A merry-go-round: a low round deck (0.43 m, solid, you step onto it) with a hub and four handrails.
    /// Footprint u ±1.2, v 0...2.4 (centre at v 1.2).
    @discardableResult
    static func merryGoRound(_ p: Placer, tint: UInt8 = toyBlue, accent: UInt8 = toyOrange) -> Bool {
        guard p.reserve(-1.2, 1.2, 0, 2.4) else { return false }
        p.box(-1.1, 1.1, 0.1, 2.3, 0.0, 0.4, .white, tint: tint, shape: .cylinder)
        p.box(-0.72, 0.72, 0.48, 1.92, 0.4, 0.43, .white, tint: accent, solid: false, shape: .cylinder)
        p.box(-0.1, 0.1, 1.1, 1.3, 0.43, 1.05, .white, tint: pale, solid: false, shape: .cylinder)
        let c: Float = 1.2
        for (du, dv) in [(0.9 as Float, 0 as Float), (-0.9, 0), (0, 0.9), (0, -0.9)] {
            p.beam(float3(0, 1.0, c), float3(du, 0.85, c + dv), radius: 0.022, .white, tint: pale)
            p.beam(float3(du, 0.85, c + dv), float3(du, 0.42, c + dv), radius: 0.022, .white, tint: pale)
        }
        return true
    }

    // MARK: barbecue

    /// A communal brick barbecue pit: brick firebox (0.78 m) with a charcoal bed, an iron grate, a brick windbreak
    /// (1.6 m) with a chimney (2.4 m), a firewood stack and a prep shelf. Footprint u ±1.3, v 0...1.1.
    /// Cover: the windbreak and the brick block, both solid.
    @discardableResult
    static func barbecuePit(_ p: Placer) -> Bool {
        guard p.reserve(-1.3, 1.3, 0, 1.1) else { return false }
        p.box(-0.8, 0.8, 0.3, 1.05, -0.2, 0.78, .brick)
        p.box(-0.68, 0.68, 0.42, 0.93, 0.78, 0.81, .cinder, tint: black, solid: false)
        for u: Float in [-0.8, 0.65] { p.box(u, u + 0.15, 0.3, 1.05, 0.78, 0.95, .brick) }
        for v: Float in [0.48, 0.62, 0.76, 0.9] { p.beam(float3(-0.72, 0.95, v), float3(0.72, 0.95, v), radius: 0.012, .white, tint: steelGrey) }
        p.box(-0.8, 0.8, 0, 0.3, -0.2, 1.6, .brick)
        p.box(-0.3, 0.3, 0.02, 0.28, 1.6, 2.4, .brick)
        p.box(-0.38, 0.38, -0.02, 0.32, 2.4, 2.5, .dressed, tint: steelGrey, solid: false)
        p.box(0.88, 1.28, 0.3, 0.85, 0, 0.5, .wood, tint: stain)
        p.box(0.9, 1.26, 0.32, 0.83, 0.5, 0.58, .wood, tint: weathered, solid: false)
        p.box(-1.28, -0.9, 0.3, 0.85, 0.76, 0.82, .wood, tint: stain)
        p.beam(float3(-1.25, 0, 0.35), float3(-1.25, 0.76, 0.35), radius: 0.03, .white, tint: steelGrey)
        p.beam(float3(-1.25, 0, 0.8), float3(-1.25, 0.76, 0.8), radius: 0.03, .white, tint: steelGrey)
        p.beam(float3(-0.93, 0, 0.35), float3(-0.93, 0.76, 0.35), radius: 0.03, .white, tint: steelGrey)
        p.beam(float3(-0.93, 0, 0.8), float3(-0.93, 0.76, 0.8), radius: 0.03, .white, tint: steelGrey)
        return true
    }

    /// A Texas offset smoker on wheels: black barrel tank, firebox, tall stack, bands and a firewood pile.
    /// Footprint u ±2.0, v 0...1.3. Cover: the tank (1.45 m), solid.
    @discardableResult
    static func smoker(_ p: Placer) -> Bool {
        guard p.reserve(-2.0, 2.0, 0, 1.3) else { return false }
        p.box(-0.7, 1.5, 0.2, 0.95, 0.7, 1.45, .white, tint: black)
        for u: Float in [-0.45, 0.4, 1.25] { p.box(u, u + 0.08, 0.18, 0.97, 0.68, 1.47, .white, tint: steelGrey, solid: false) }
        p.box(-1.7, -0.7, 0.25, 0.9, 0.5, 1.2, .white, tint: black)
        p.box(-1.65, -0.75, 0.3, 0.85, 1.2, 1.26, .white, tint: steelGrey, solid: false)
        p.box(1.28, 1.52, 0.46, 0.7, 1.45, 2.6, .white, tint: black, shape: .cylinder)
        p.box(1.22, 1.58, 0.4, 0.76, 2.6, 2.68, .white, tint: steelGrey, solid: false, shape: .cylinder)
        p.box(-1.45, -1.2, 0.43, 0.68, 1.2, 1.9, .white, tint: black, solid: false, shape: .cylinder)
        for u: Float in [-0.5, 1.2] {
            wheel(p, u: u, v: 0.16, y: 0.28, r: 0.28, thick: 0.1, axisV: true)
            wheel(p, u: u, v: 0.99, y: 0.28, r: 0.28, thick: 0.1, axisV: true)
            p.beam(float3(u, 0.28, 0.1), float3(u, 0.28, 1.05), radius: 0.025, .white, tint: steelGrey)
        }
        p.beam(float3(1.5, 0.45, 0.58), float3(2.0, 0.35, 0.58), radius: 0.03, .white, tint: steelGrey)
        p.box(-1.8, -1.0, 0.95, 1.25, 0, 0.5, .wood, tint: stain)
        p.box(-0.5, 1.2, 0.95, 1.25, 0.7, 0.76, .wood, tint: stain, solid: false)
        return true
    }

    // MARK: trail

    /// A trail signpost: a wood post with `arrows` (1...3) directional boards pointing alternately right and left.
    /// Footprint u ±0.7, v 0...0.3; 1.9 m. Only the post is solid.
    @discardableResult
    static func trailSign(_ p: Placer, arrows: Int = 2, tint: UInt8 = stain, board: UInt8 = toyGreen) -> Bool {
        guard p.reserve(-0.7, 0.7, 0, 0.3, gap: 0.3) else { return false }
        post(p, 0, 0.15, 0.13, -0.2, 1.95, .wood, tint)
        post(p, 0, 0.15, 0.17, 1.95, 2.0, .wood, tint, solid: false)
        let n = Swift.max(1, Swift.min(arrows, 3))
        let cols: [UInt8] = [board, toyBlue, toyOrange]
        for i in 0..<n {
            let y = 1.62 - Float(i) * 0.3
            let right = i % 2 == 0
            let c = cols[i]
            if right {
                p.box(-0.45, 0.42, 0.18, 0.23, y, y + 0.22, .wood, tint: c, solid: false)
                p.box(0.42, 0.62, 0.18, 0.23, y, y + 0.22, .wood, tint: c, solid: false, shape: .wedgeNX)
                p.box(-0.38, 0.4, 0.23, 0.235, y + 0.07, y + 0.15, .white, tint: pale, solid: false)
            } else {
                p.box(-0.42, 0.45, 0.18, 0.23, y, y + 0.22, .wood, tint: c, solid: false)
                p.box(-0.62, -0.42, 0.18, 0.23, y, y + 0.22, .wood, tint: c, solid: false, shape: .wedgePX)
                p.box(-0.4, 0.38, 0.23, 0.235, y + 0.07, y + 0.15, .white, tint: pale, solid: false)
            }
        }
        return true
    }

    /// A trail marker post: 0.9 m stained post with a coloured cap and a reflective band. Footprint u ±0.2, v 0...0.2.
    @discardableResult
    static func trailMarker(_ p: Placer, band: UInt8 = toyOrange) -> Bool {
        guard p.reserve(-0.2, 0.2, 0, 0.2, gap: 0.3) else { return false }
        post(p, 0, 0.1, 0.11, -0.2, 0.95, .wood, stain)
        post(p, 0, 0.1, 0.12, 0.7, 0.84, .white, band, solid: false)
        post(p, 0, 0.1, 0.12, 0.95, 0.99, .wood, band, solid: false)
        return true
    }

    /// A trailhead map kiosk: two posts, a gabled roof, a map board and a brochure box.
    /// Footprint u ±1.1, v 0...0.7; roof 2.3 m; board 1.0...2.0 m (solid, head-high cover).
    @discardableResult
    static func trailMapKiosk(_ p: Placer, tint: UInt8 = stain) -> Bool {
        guard p.reserve(-1.1, 1.1, 0, 0.7) else { return false }
        for u: Float in [-0.9, 0.9] { post(p, u, 0.2, 0.14, -0.3, 2.3, .wood, tint) }
        p.box(-0.82, 0.82, 0.14, 0.24, 0.95, 2.0, .wood, tint: tint)
        p.box(-0.72, 0.72, 0.24, 0.255, 1.05, 1.9, .white, tint: pale, solid: false)
        p.box(-0.62, -0.1, 0.255, 0.265, 1.55, 1.8, .lawn, tint: CityTint.lawn, solid: false)
        p.box(0.0, 0.62, 0.255, 0.265, 1.12, 1.35, .lawn, tint: CityTint.dryGrass, solid: false)
        p.box(-0.7, 0.7, 0.255, 0.265, 1.4, 1.46, .white, tint: 52, solid: false)
        p.box(-1.1, 1.1, -0.1, 0.7, 2.3, 2.7, .roof, tint: weathered, shape: .gableX)
        p.box(0.5, 0.82, 0.24, 0.4, 0.72, 0.92, .white, tint: toyGreen, solid: false)
        return true
    }

    // MARK: fences

    /// A run of park fence along u, `length` metres (any length; posts every 2 to 3 m). Styles in `Fence`.
    /// Footprint u ±length/2, v 0...0.18 (0.3 for `.iron`). Pass `gap: 0` to run fences end to end.
    /// For long lines use `fenceRun`: its pieces share the placer's 1 m ground cells properly.
    @discardableResult
    static func parkFence(_ p: Placer, length: Float, style: Fence = .splitRail, tint: UInt8? = nil, height: Float? = nil, gap: Float = 0.1) -> Bool {
        let l = Swift.max(length, 0.6), t = fenceThickness(style)
        guard p.reserve(-l * 0.5, l * 0.5, 0, t, gap: gap) else { return false }
        rawFence(p, length: l, style: style, tint: tint, height: height, capStart: true, capEnd: true)
        return true
    }

    private static func fenceThickness(_ s: Fence) -> Float { s == .iron ? 0.3 : 0.18 }

    private static func rawFence(_ p: Placer, length l: Float, style: Fence, tint: UInt8?, height: Float?, capStart: Bool, capEnd: Bool) {
        let hl = l * 0.5
        let pw: Float, spacing: Float, base: UInt8, h: Float
        switch style {
        case .splitRail: (pw, spacing, base, h) = (0.14, 2.0, stain, 0.85)
        case .picket: (pw, spacing, base, h) = (0.10, 2.0, whitePaint, 0.95)
        case .chainLink: (pw, spacing, base, h) = (0.10, 3.0, steelGrey, 2.0)
        case .iron: (pw, spacing, base, h) = (0.30, 3.0, CityTint.limestone, 1.3)
        case .board: (pw, spacing, base, h) = (0.12, 2.2, stain, 1.8)
        }
        let t = tint ?? base
        let top = height ?? h
        let vc = fenceThickness(style) * 0.5
        let spans = Swift.max(1, Int((l / spacing).rounded(.up)))
        for i in 0...spans {
            if (i == 0 && !capStart) || (i == spans && !capEnd) { continue }
            let u = -hl + pw * 0.5 + (l - pw) * Float(i) / Float(spans)
            switch style {
            case .splitRail: post(p, u, vc, pw, -0.4, top + 0.12, .wood, t)
            case .picket: post(p, u, vc, pw, -0.4, top + 0.1, .white, t)
            case .chainLink:
                post(p, u, vc, pw, -0.4, top + 0.12, .white, t)
            case .iron:
                post(p, u, vc, pw, -0.4, top + 0.15, .ashlar, t)
                post(p, u, vc, pw + 0.1, top + 0.15, top + 0.22, .dressed, t, solid: false)
            case .board: post(p, u, vc, pw, -0.4, top + 0.1, .wood, t)
            }
        }
        switch style {
        case .splitRail:
            p.box(-hl, hl, vc - 0.04, vc + 0.04, 0.28, 0.38, .wood, tint: t)
            p.box(-hl, hl, vc - 0.04, vc + 0.04, 0.62, 0.72, .wood, tint: t)
        case .picket:
            p.box(-hl, hl, 0, 0.04, 0.16, 0.24, .white, tint: t)
            p.box(-hl, hl, 0, 0.04, 0.62, 0.70, .white, tint: t)
            let n = Swift.max(1, Int(l / 0.3))
            for i in 0..<n {
                let u = -hl + (Float(i) + 0.5) * l / Float(n)
                p.box(u - 0.06, u + 0.06, 0.04, 0.07, 0, top, .white, tint: t, solid: false)
            }
        case .chainLink:
            // The mesh: a see-through grid of wires, with an invisible panel for collision.
            p.box(-hl, hl, vc - 0.015, vc + 0.015, 0.05, top, .white, tint: pale, flags: CityBox.solid | CityBox.hidden)
            let nu = Swift.max(2, Int(l / 0.45)), nv = Swift.max(2, Int(top / 0.45))
            for i in 1..<nu {
                let u = -hl + l * Float(i) / Float(nu)
                p.box(u - 0.01, u + 0.01, vc - 0.01, vc + 0.01, 0.05, top, .steel, tint: steelGrey, solid: false)
            }
            for j in 1..<nv {
                let y = top * Float(j) / Float(nv)
                p.box(-hl, hl, vc - 0.01, vc + 0.01, y - 0.01, y + 0.01, .steel, tint: steelGrey, solid: false)
            }
            p.box(-hl, hl, vc - 0.04, vc + 0.04, top - 0.04, top + 0.04, .white, tint: t, solid: false)
            p.box(-hl, hl, vc - 0.03, vc + 0.03, 0.0, 0.06, .white, tint: t, solid: false)
        case .iron:
            p.box(-hl, hl, vc - 0.03, vc + 0.03, top - 0.12, top - 0.04, .white, tint: black)
            p.box(-hl, hl, vc - 0.03, vc + 0.03, 0.2, 0.28, .white, tint: black)
            let n = Swift.max(1, Int(l / 0.17))
            for i in 0..<n {
                let u = -hl + (Float(i) + 0.5) * l / Float(n)
                p.box(u - 0.015, u + 0.015, vc - 0.015, vc + 0.015, 0.28, top, .white, tint: black, solid: false)
            }
        case .board:
            p.box(-hl, hl, 0, 0.06, 0.1, top, .wood, tint: t)
            p.box(-hl, hl, 0, 0.1, top, top + 0.06, .wood, tint: t, solid: false)
        }
    }

    /// Stone gate piers with a wooden sign beam over the way in, and low stone wing walls either side (0.9 m cover).
    /// `width` is the clear opening (default 4 m). Footprint u ±(width/2 + 2.2), v 0...0.8; sign beam at 3.0 to 3.5 m.
    @discardableResult
    static func parkEntrance(_ p: Placer, width: Float = 4.0, tint: UInt8 = CityTint.limestone, sign: UInt8 = stain) -> Bool {
        let w = Swift.max(width, 2.5), hw = w * 0.5
        let ext = hw + 2.2
        guard p.reserve(-ext, ext, 0, 0.8) else { return false }
        for s: Float in [-1, 1] {
            let u = s * (hw + 0.35)
            p.box(u - 0.35, u + 0.35, 0.05, 0.75, -0.4, 2.7, .ashlar, tint: tint)
            p.box(u - 0.45, u + 0.45, -0.05, 0.85, 2.7, 2.85, .dressed, tint: tint, solid: false)
            p.box(u - 0.25, u + 0.25, 0.15, 0.65, 2.85, 3.2, .dressed, tint: tint, solid: false, shape: .pyramid)
            let a = hw + 0.7, b = ext
            let u0 = s > 0 ? a : -b, u1 = s > 0 ? b : -a
            p.box(u0, u1, 0.2, 0.6, -0.4, 0.9, .ashlar, tint: tint)
            p.box(u0, u1, 0.15, 0.65, 0.9, 0.98, .dressed, tint: tint, solid: false)
        }
        let e = hw + 0.5
        p.box(-e, e, 0.25, 0.55, 3.0, 3.5, .wood, tint: sign, solid: false)
        p.box(-e + 0.3, e - 0.3, 0.55, 0.57, 3.08, 3.42, .white, tint: pale, solid: false)
        p.box(-e + 0.5, e - 0.5, 0.57, 0.585, 3.2, 3.3, .white, tint: toyGreen, solid: false)
        return true
    }

    // MARK: sports stands

    /// Aluminium bleachers, `rows` (2...8) tiers rising 0.4 m each toward the back (v = 0), `width` metres wide.
    /// Footprint u ±width/2, v 0...rows × 0.8; height rows × 0.4. The tiers are solid blocks: the back rows are cover.
    @discardableResult
    static func bleachers(_ p: Placer, rows: Int = 4, width: Float = 6, tint: UInt8 = pale) -> Bool {
        let n = Swift.max(2, Swift.min(rows, 8)), w = Swift.max(width, 2), hw = w * 0.5
        guard p.reserve(-hw, hw, 0, Float(n) * 0.8) else { return false }
        for j in 0..<n {
            let h = Float(n - j) * 0.4
            let v0 = Float(j) * 0.8
            p.box(-hw, hw, v0, v0 + 0.8, -0.8, h - 0.05, .white, tint: steelGrey)
            p.box(-hw - 0.03, hw + 0.03, v0 + 0.02, v0 + 0.8, h - 0.05, h, .white, tint: tint)
        }
        // End boards
        let top = Float(n) * 0.4
        let posts = Swift.max(2, Int((w / 2.5).rounded(.up)) + 1)
        for i in 0..<posts {
            let u = -hw + 0.05 + (w - 0.1) * Float(i) / Float(posts - 1)
            p.beam(float3(u, top, 0.06), float3(u, top + 0.95, 0.06), radius: 0.025, .white, tint: pale)
        }
        p.beam(float3(-hw + 0.05, top + 0.95, 0.06), float3(hw - 0.05, top + 0.95, 0.06), radius: 0.025, .white, tint: pale)
        p.beam(float3(-hw + 0.05, top + 0.5, 0.06), float3(hw - 0.05, top + 0.5, 0.06), radius: 0.018, .white, tint: pale)
        return true
    }

    /// A ball-field dugout: block walls (1.5 m) at the back and both sides, flat metal roof (2.2 m), bench, open front
    /// with a rail. Footprint u ±width/2, v 0...2.2. Cover: strong (three walls and a roof).
    @discardableResult
    static func dugout(_ p: Placer, width: Float = 4.5, tint: UInt8 = pale, roof: UInt8 = toyBlue) -> Bool {
        let w = Swift.max(width, 3), hw = w * 0.5
        guard p.reserve(-hw, hw, 0, 2.2) else { return false }
        p.box(-hw, hw, 0, 0.22, -0.4, 1.5, .concrete, tint: tint)
        for s: Float in [-1, 1] {
            let u0 = s > 0 ? hw - 0.22 : -hw
            p.box(u0, u0 + 0.22, 0.22, 2.0, -0.4, 1.5, .concrete, tint: tint)
            post(p, s * (hw - 0.11), 2.0, 0.14, 0, 2.2, .white, steelGrey)
        }
        p.box(-hw - 0.2, hw + 0.2, -0.1, 2.2, 2.2, 2.34, .roof, tint: roof)
        p.box(-hw + 0.3, hw - 0.3, 0.3, 0.7, 0.4, 0.46, .wood, tint: stain)
        for u: Float in [-hw + 0.5, hw - 0.5] { p.box(u - 0.05, u + 0.05, 0.35, 0.65, 0, 0.4, .white, tint: steelGrey, solid: false) }
        p.box(-hw + 0.22, hw - 0.22, 0.24, 0.3, 0.6, 1.4, .concrete, tint: roof, solid: false)
        p.beam(float3(-hw + 0.3, 1.05, 2.0), float3(hw - 0.3, 1.05, 2.0), radius: 0.03, .white, tint: steelGrey)
        p.box(-hw + 0.5, hw - 0.5, 0.0, 0.3, 1.5, 1.6, .concrete, tint: roof, solid: false)
        return true
    }

    // MARK: food truck patio

    /// A round patio table with four chairs and a striped umbrella. Footprint u ±1.25, v 0...2.2; table 0.75 m,
    /// canopy 2.1 m. Chairs and table are solid and low.
    @discardableResult
    static func umbrellaTable(_ p: Placer, umbrella: UInt8 = toyOrange, tint: UInt8 = whitePaint, chairs: Int = 4) -> Bool {
        guard p.reserve(-1.25, 1.25, 0, 2.2) else { return false }
        let c: Float = 1.1
        p.box(-0.46, 0.46, c - 0.46, c + 0.46, 0.7, 0.75, .white, tint: tint, shape: .cylinder)
        p.box(-0.05, 0.05, c - 0.05, c + 0.05, 0, 0.7, .white, tint: steelGrey, solid: false)
        p.box(-0.25, 0.25, c - 0.25, c + 0.25, 0, 0.04, .white, tint: steelGrey, solid: false, shape: .cylinder)
        let dirs: [(Float, Float)] = [(0, -1), (0, 1), (-1, 0), (1, 0)]
        for i in 0..<Swift.max(0, Swift.min(chairs, 4)) {
            let (du, dv) = dirs[i]
            let cu = du * 0.85, cv = c + dv * 0.85
            p.box(cu - 0.18, cu + 0.18, cv - 0.18, cv + 0.18, 0, 0.42, .white, tint: steelGrey)
            p.box(cu - 0.22, cu + 0.22, cv - 0.22, cv + 0.22, 0.42, 0.47, .white, tint: tint)
            if du != 0 { p.box(cu + du * 0.18, cu + du * 0.22, cv - 0.22, cv + 0.22, 0.47, 0.9, .white, tint: tint) }
            else { p.box(cu - 0.22, cu + 0.22, cv + dv * 0.18, cv + dv * 0.22, 0.47, 0.9, .white, tint: tint) }
        }
        p.beam(float3(0, 0.75, c), float3(0, 2.3, c), radius: 0.025, .white, tint: pale)
        p.box(-1.2, 1.2, c - 1.2, c + 1.2, 2.1, 2.65, .linen, tint: umbrella, solid: false, shape: .pyramid)
        p.box(-1.2, 1.2, c - 1.2, c + 1.2, 2.0, 2.1, .linen, tint: whitePaint, solid: false)
        return true
    }

    /// A food cart (hot dog or taco): steel cabinet (1.0 m, solid cover), two wheels, a griddle stack, a menu panel and
    /// a big umbrella (2.0 m). Footprint u ±1.2, v 0...1.5.
    @discardableResult
    static func foodCart(_ p: Placer, body: UInt8 = toyOrange, umbrella: UInt8 = toyYellow) -> Bool {
        guard p.reserve(-1.2, 1.2, 0, 1.5) else { return false }
        p.dressed(Dressing("dr_food_cart", paint: p.pick(DressPaint.carts))) {
            p.box(-0.75, 0.75, 0.2, 0.95, 0.3, 0.95, .white, tint: body)
            p.box(-0.8, 0.8, 0.15, 1.0, 0.95, 1.0, .white, tint: pale)
            p.box(-0.7, 0.7, 0.2, 0.95, 0.12, 0.3, .white, tint: black, solid: false)
            for s: Float in [-1, 1] { wheel(p, u: s * 0.8, v: 0.55, y: 0.3, r: 0.3, thick: 0.1, axisV: false) }
            p.beam(float3(-0.4, 0.3, 0.95), float3(-0.4, 0.12, 1.45), radius: 0.025, .white, tint: steelGrey)
            p.box(-0.5, 0.5, 0.955, 0.975, 0.45, 0.88, .white, tint: pale, solid: false)
            p.box(-0.35, 0.35, 0.975, 0.985, 0.62, 0.74, .white, tint: toyOrange, solid: false)
            p.box(0.4, 0.62, 0.3, 0.5, 1.0, 1.55, .white, tint: black, shape: .cylinder)
            p.box(-0.55, -0.3, 0.45, 0.62, 1.0, 1.12, .white, tint: CityTint.siding(4), solid: false)
            p.box(-0.3, -0.12, 0.45, 0.62, 1.0, 1.1, .white, tint: toyYellow, solid: false)
            p.beam(float3(0, 1.0, 0.55), float3(0, 2.1, 0.55), radius: 0.025, .white, tint: pale)
            p.box(-1.15, 1.15, -0.6, 1.5, 2.0, 2.55, .linen, tint: umbrella, solid: false, shape: .pyramid)
        }
        return true
    }

    /// A standing menu board on two posts: slate board (1.0 to 1.9 m) with chalk lines. Footprint u ±0.9, v 0...0.4.
    @discardableResult
    static func menuBoard(_ p: Placer, header: UInt8 = toyOrange) -> Bool {
        guard p.reserve(-0.9, 0.9, 0, 0.4, gap: 0.3) else { return false }
        for u: Float in [-0.65, 0.65] { post(p, u, 0.14, 0.09, 0, 2.0, .wood, stain) }
        p.box(-0.8, 0.8, 0.08, 0.2, 1.0, 1.9, .white, tint: black)
        p.box(-0.8, 0.8, 0.08, 0.2, 1.75, 1.9, .wood, tint: header, solid: false)
        let w: [Float] = [1.1, 0.8, 1.2, 0.7]
        for i in 0..<4 { p.box(-0.6, -0.6 + w[i], 0.2, 0.208, 1.55 - Float(i) * 0.14, 1.59 - Float(i) * 0.14, .white, tint: pale, solid: false) }
        return true
    }

    /// A vendor tent (market stall): pop-up canopy (2.4 m), table with crates of produce and a front valance.
    /// Footprint u ±size/2, v 0...size (default 3 m). Cover: the table (0.85 m).
    @discardableResult
    static func vendorTent(_ p: Placer, size: Float = 3.0, canopy: UInt8 = whitePaint, trim: UInt8 = toyOrange) -> Bool {
        let s = Swift.max(size, 2.4), hs = s * 0.5
        guard p.reserve(-hs, hs, 0, s) else { return false }
        for u: Float in [-hs + 0.1, hs - 0.1] { for v in [0.1, s - 0.1] { post(p, u, v, 0.06, 0, 2.4, .white, steelGrey) } }
        p.box(-hs, hs, 0, s, 2.4, 3.0, .linen, tint: canopy, solid: false, shape: .pyramid)
        p.box(-hs, hs, s - 0.03, s, 2.15, 2.4, .linen, tint: trim, solid: false)
        p.box(-hs, hs, 0, 0.03, 0.4, 2.4, .linen, tint: canopy, solid: false)
        p.box(-hs + 0.5, hs - 0.5, 0.5, 1.15, 0, 0.82, .wood, tint: stain)
        p.box(-hs + 0.45, hs - 0.45, 0.45, 1.2, 0.82, 0.86, .linen, tint: trim, solid: false)
        let cols: [UInt8] = [toyGreen, toyOrange, toyYellow, CityTint.siding(4)]
        let n = Swift.max(2, Int((s - 1) / 0.6))
        for i in 0..<n {
            let u = (Float(i) - Float(n - 1) * 0.5) * 0.55
            p.box(u - 0.22, u + 0.22, 0.6, 1.05, 0.86, 1.0, .wood, tint: cols[i % cols.count], solid: false)
        }
        return true
    }

    // MARK: water

    /// A drinking fountain: concrete pedestal (0.85 m), steel basin and a dog bowl. Footprint u ±0.7, v 0...0.7.
    @discardableResult
    static func drinkingFountain(_ p: Placer, tint: UInt8 = pale) -> Bool {
        guard p.reserve(-0.7, 0.7, 0, 0.7, gap: 0.3) else { return false }
        p.box(-0.18, 0.18, 0.12, 0.42, 0, 0.86, .concrete, tint: tint)
        p.box(-0.3, 0.3, 0.05, 0.5, 0.86, 0.95, .white, tint: pale)
        p.box(-0.22, 0.22, 0.12, 0.44, 0.93, 0.96, .white, tint: toyBlue, solid: false)
        p.box(-0.08, 0.08, 0.05, 0.14, 0.95, 1.12, .white, tint: pale, solid: false)
        p.beam(float3(0, 1.1, 0.12), float3(0, 1.1, 0.3), radius: 0.015, .white, tint: pale)
        p.box(0.32, 0.62, 0.18, 0.48, 0.12, 0.2, .white, tint: pale, solid: false)
        p.box(0.4, 0.54, 0.26, 0.4, 0.0, 0.12, .concrete, tint: tint, solid: false)
        return true
    }

    /// A tiered plaza fountain: a round stone basin (0.6 m, solid), water, a column with two bowls and a jet.
    /// Footprint u ±radius, v 0...2 × radius (radius 1.5...4, default 2.5); top 3 m.
    @discardableResult
    static func fountain(_ p: Placer, radius: Float = 2.5, tint: UInt8 = CityTint.limestone) -> Bool {
        let r = Swift.max(1.5, Swift.min(radius, 4))
        guard p.reserve(-r, r, 0, 2 * r) else { return false }
        let c = r
        p.box(-r, r, 0, 2 * r, -0.9, 0.6, .dressed, tint: tint, shape: .cylinder)
        p.box(-r + 0.35, r - 0.35, 0.35, 2 * r - 0.35, 0.55, 0.62, .white, tint: 53, solid: false, shape: .cylinder)
        p.box(-0.32, 0.32, c - 0.32, c + 0.32, 0.6, 1.5, .dressed, tint: tint, shape: .cylinder)
        let b1 = Swift.min(1.1, r * 0.45)
        p.box(-b1, b1, c - b1, c + b1, 1.4, 1.55, .dressed, tint: tint, solid: false, shape: .cylinder)
        p.box(-b1 + 0.1, b1 - 0.1, c - b1 + 0.1, c + b1 - 0.1, 1.53, 1.58, .white, tint: 53, solid: false, shape: .cylinder)
        p.box(-0.14, 0.14, c - 0.14, c + 0.14, 1.55, 2.3, .dressed, tint: tint, solid: false, shape: .cylinder)
        p.box(-0.5, 0.5, c - 0.5, c + 0.5, 2.2, 2.33, .dressed, tint: tint, solid: false, shape: .cylinder)
        p.box(-0.12, 0.12, c - 0.12, c + 0.12, 2.33, 3.0, .white, tint: pale, solid: false, shape: .cone)
        return true
    }

    // MARK: stage

    /// A small bandshell stage: a 0.9 m deck with steps at the right front, a 4.2 m back wall with stepped wings and a
    /// metal canopy, speaker stacks and monitors, a lighting bar. `width` 6...14, `depth` 4.5...8 (includes the steps).
    /// Footprint u ±width/2, v 0...depth. Cover: the deck's front (0.9 m) and the wall/wings.
    @discardableResult
    static func smallStage(_ p: Placer, width: Float = 8, depth: Float = 6, wall: UInt8 = CityTint.wall(0), canopy: UInt8 = redwood) -> Bool {
        let w = Swift.max(6, Swift.min(width, 14)), d = Swift.max(4.5, Swift.min(depth, 8)), hw = w * 0.5
        guard p.reserve(-hw, hw, 0, d) else { return false }
        let pd = d - 1.0   // platform depth; steps take the last metre
        p.box(-hw, hw, 0, pd, -0.9, 0.84, .concrete, tint: steelGrey)
        p.box(-hw, hw, 0, pd, 0.84, 0.9, .floor, tint: stain)
        for i in 0..<3 {
            let v0 = d - Float(i + 1) / 3
            p.box(hw - 1.7, hw - 0.1, v0, d, -0.9, 0.3 * Float(3 - i), .concrete, tint: pale)
        }
        // Shell: back wall, stepped wings, canopy
        p.box(-hw, hw, 0, 0.3, 0.9, 4.2, .plaster, tint: wall)
        let wing: [(Float, Float, Float)] = [(0.3, 1.0, 4.0), (1.0, 1.8, 3.4), (1.8, 2.6, 2.8)]
        for (v0, v1, h) in wing {
            p.box(-hw, -hw + 0.3, v0, v1, 0.9, h, .plaster, tint: wall)
            p.box(hw - 0.3, hw, v0, v1, 0.9, h, .plaster, tint: wall)
        }
        let cv = Swift.min(pd, 3.2)
        p.box(-hw - 0.1, hw + 0.1, 0, cv, 4.2, 4.45, .roof, tint: canopy)
        p.box(-hw + 1.2, hw - 1.2, 0.3, 0.33, 2.2, 3.4, .plaster, tint: canopy, solid: false)
        p.box(-hw + 1.4, hw - 1.4, 0.33, 0.35, 2.7, 2.9, .white, tint: pale, solid: false)
        // Speakers and monitors
        for s: Float in [-1, 1] {
            let u = s * (hw - 1.3)
            p.box(u - 0.4, u + 0.4, pd - 1.0, pd - 0.35, 0.9, 2.1, .white, tint: black)
            p.box(u - 0.3, u + 0.3, pd - 0.35, pd - 0.3, 1.0, 1.9, .white, tint: steelGrey, solid: false)
        }
        for u: Float in [-1.5, 1.5] { p.box(u - 0.3, u + 0.3, pd - 0.8, pd - 0.3, 0.9, 1.15, .white, tint: black, solid: false, shape: .wedgeNZ) }
        // Lighting bar under the canopy front
        p.box(-hw + 0.4, hw - 0.4, cv - 0.15, cv - 0.05, 3.8, 3.95, .white, tint: steelGrey, solid: false)
        let lights = Swift.max(3, Int(w / 1.6))
        for i in 0..<lights {
            let u = -hw + 0.8 + (w - 1.6) * Float(i) / Float(lights - 1)
            p.box(u - 0.12, u + 0.12, cv - 0.22, cv + 0.02, 3.55, 3.8, .white, tint: i % 2 == 0 ? toyOrange : toyBlue, solid: false)
        }
        return true
    }

    // MARK: courts and games

    /// A basketball hoop on a padded pole: pole at the back, an arm out to a backboard, rim at 3.05 m and a net.
    /// Footprint u ±0.95, v 0...2.0. Only the pole is solid.
    @discardableResult
    static func basketballHoop(_ p: Placer, board: UInt8 = pale) -> Bool {
        guard p.reserve(-0.95, 0.95, 0, 2.0, gap: 0.3) else { return false }
        post(p, 0, 0.12, 0.2, -0.4, 3.4, .white, black)
        post(p, 0, 0.12, 0.28, 0.4, 1.6, .linen, toyOrange, solid: false)
        p.box(-0.05, 0.05, 0.2, 1.3, 3.25, 3.35, .white, tint: black, solid: false)
        p.box(-0.9, 0.9, 1.3, 1.36, 2.9, 3.95, .white, tint: board, solid: false)
        p.box(-0.3, 0.3, 1.36, 1.37, 3.05, 3.5, .white, tint: toyOrange, solid: false)
        p.box(-0.24, 0.24, 1.5, 1.98, 3.03, 3.07, .white, tint: toyOrange, solid: false, shape: .cylinder)
        p.box(-0.17, 0.17, 1.57, 1.91, 2.72, 3.03, .linen, tint: pale, solid: false, shape: .cylinder)
        return true
    }

    /// A soccer goal facing +v: posts and crossbar (2.1 m), sloped side bars, back bar and net lines.
    /// Footprint u ±(width/2 + 0.15), v 0...1.7. The two front posts are solid.
    @discardableResult
    static func soccerGoal(_ p: Placer, width: Float = 5) -> Bool {
        let w = Swift.max(3, Swift.min(width, 7.4)), hw = w * 0.5
        guard p.reserve(-hw - 0.15, hw + 0.15, 0, 1.7, gap: 0.3) else { return false }
        let fv: Float = 1.6, bv: Float = 0.12
        for s: Float in [-1, 1] {
            post(p, s * hw, fv, 0.12, 0, 2.1, .white, pale)
            p.beam(float3(s * hw, 2.07, fv), float3(s * hw, 1.1, bv), radius: 0.035, .white, tint: pale)
            p.beam(float3(s * hw, 1.1, bv), float3(s * hw, 0, bv), radius: 0.035, .white, tint: pale)
        }
        p.box(-hw - 0.06, hw + 0.06, fv - 0.06, fv + 0.06, 2.02, 2.14, .white, tint: pale, solid: false)
        p.beam(float3(-hw, 1.1, bv), float3(hw, 1.1, bv), radius: 0.035, .white, tint: pale)
        let n = Swift.max(3, Int(w / 0.7))
        for i in 0...n {
            let u = -hw + w * Float(i) / Float(n)
            p.beam(float3(u, 1.1, bv), float3(u, 0.0, bv), radius: 0.008, .linen, tint: pale)
            p.beam(float3(u, 2.07, fv), float3(u, 1.1, bv), radius: 0.008, .linen, tint: pale)
        }
        for y: Float in [0.35, 0.7] { p.beam(float3(-hw, y, bv), float3(hw, y, bv), radius: 0.008, .linen, tint: pale) }
        return true
    }

    /// A volleyball net on two posts: top tape at 2.4 m, bottom tape and net lines. `width` default 6 m.
    /// Footprint u ±(width/2 + 0.2), v 0...0.4. Posts solid, net not.
    @discardableResult
    static func volleyballNet(_ p: Placer, width: Float = 6) -> Bool {
        let w = Swift.max(3, width), hw = w * 0.5
        guard p.reserve(-hw - 0.2, hw + 0.2, 0, 0.4, gap: 0.3) else { return false }
        for s: Float in [-1, 1] { post(p, s * (hw + 0.05), 0.2, 0.12, -0.3, 2.6, .white, steelGrey) }
        p.box(-hw, hw, 0.18, 0.22, 2.36, 2.44, .linen, tint: pale, solid: false)
        p.box(-hw, hw, 0.19, 0.21, 1.4, 1.46, .linen, tint: pale, solid: false)
        let n = Swift.max(6, Int(w / 0.45))
        for i in 0...n {
            let u = -hw + w * Float(i) / Float(n)
            p.box(u - 0.01, u + 0.01, 0.195, 0.205, 1.46, 2.36, .white, tint: steelGrey, solid: false)
        }
        for y: Float in [1.7, 1.95, 2.2] { p.box(-hw, hw, 0.195, 0.205, y - 0.01, y + 0.01, .white, tint: steelGrey, solid: false) }
        return true
    }

    /// A concrete ping-pong table with a steel net. Footprint u ±1.45, v 0...1.7; top 0.82 m (solid, low cover).
    @discardableResult
    static func pingPongTable(_ p: Placer, tint: UInt8 = pale) -> Bool {
        guard p.reserve(-1.45, 1.45, 0, 1.7) else { return false }
        p.box(-1.35, 1.35, 0.1, 1.6, 0.7, 0.82, .concrete, tint: tint)
        for s: Float in [-1, 1] { p.box(s * 1.0 - 0.1, s * 1.0 + 0.1, 0.2, 1.5, 0, 0.7, .concrete, tint: steelGrey) }
        p.box(-0.02, 0.02, 0.1, 1.6, 0.82, 0.98, .white, tint: pale, solid: false)
        p.box(-0.04, 0.04, 0.1, 1.6, 0.96, 0.99, .white, tint: steelGrey, solid: false)
        return true
    }

    /// A concrete chess table with a tiled board and two stools. Footprint u ±0.7, v 0...2.3; table 0.78 m.
    @discardableResult
    static func chessTable(_ p: Placer, tint: UInt8 = pale) -> Bool {
        guard p.reserve(-0.7, 0.7, 0, 2.3) else { return false }
        let c: Float = 1.15
        p.box(-0.5, 0.5, c - 0.5, c + 0.5, 0.7, 0.78, .concrete, tint: tint)
        p.box(-0.18, 0.18, c - 0.18, c + 0.18, 0, 0.7, .concrete, tint: steelGrey)
        for i in 0..<2 { for j in 0..<2 {
            let dark = (i + j) % 2 == 0
            p.box(-0.36 + Float(i) * 0.36, -0.36 + Float(i + 1) * 0.36, c - 0.36 + Float(j) * 0.36, c - 0.36 + Float(j + 1) * 0.36,
                  0.78, 0.785, .white, tint: dark ? black : pale, solid: false)
        } }
        for dv: Float in [-0.9, 0.9] { p.box(-0.22, 0.22, c + dv - 0.22, c + dv + 0.22, 0, 0.46, .concrete, tint: steelGrey, shape: .cylinder) }
        return true
    }

    /// A litter and recycling station: a stained wooden enclosure (1.1 m) with a roof, a trash bin and a recycling bin.
    /// Footprint u ±0.85, v 0...0.8. Cover: chest-high, solid.
    @discardableResult
    static func litterBins(_ p: Placer, tint: UInt8 = stain) -> Bool {
        guard p.reserve(-0.85, 0.85, 0, 0.8, gap: 0.3) else { return false }
        p.dressed(Dressing("dr_park_bins")) {
            p.box(-0.8, 0.8, 0, 0.07, 0, 1.1, .wood, tint: tint)
            for s: Float in [-1, 1] { p.box(s * 0.8 - 0.04, s * 0.8 + 0.04, 0.07, 0.75, 0, 1.1, .wood, tint: tint) }
            p.box(-0.88, 0.88, -0.04, 0.8, 1.1, 1.18, .wood, tint: tint)
            p.box(-0.7, -0.05, 0.14, 0.7, 0, 0.9, .white, tint: toyBlue)
            p.box(0.05, 0.7, 0.14, 0.7, 0, 0.9, .white, tint: black)
            p.box(-0.64, -0.11, 0.7, 0.74, 0.5, 0.7, .white, tint: pale, solid: false)
            p.box(0.11, 0.64, 0.7, 0.74, 0.5, 0.7, .white, tint: toyYellow, solid: false)
        }
        return true
    }

    // MARK: - arrangements

    /// Where an arrangement builds: the real map (`ctx.outdoors`) or a gallery slot. Hidden from other files.
    fileprivate struct Site {
        let ctx: DecorContext
        let make: (Float, Float, Int) -> Placer

        init(_ ctx: DecorContext) {
            self.ctx = ctx
            make = { x, z, t in ctx.outdoors(x, z, turn: t) }
        }

        init(slot base: Placer, ctx: DecorContext) {
            self.ctx = ctx
            make = { x, z, t in Placer(base.b, origin: float3(x, base.origin.y, z), facing: t, area: base.area, interior: false, ctx: ctx) }
        }

        func chance(_ p: Float) -> Bool { ctx.rng.chance(p) }
        func range(_ a: Float, _ b: Float) -> Float { ctx.rng.range(a, b) }
        func int(_ n: Int) -> Int { ctx.rng.int(n) }
    }

    fileprivate enum Face { case inward, outward, random, fixed(Int) }

    /// Tries `build` at random spots of an annulus until `count` pieces are made (or the tries run out).
    @discardableResult
    fileprivate static func scatter(_ s: Site, _ c: float2, inner: Float = 0, outer: Float, count: Int, tries: Int = 0, face: Face = .inward,
                                    depth: Float = 0, _ build: (Placer) -> Bool) -> Int {
        var made = 0
        let n = tries > 0 ? tries : count * 10
        var i = 0
        while made < count && i < n {
            i += 1
            let a = s.range(0, 2 * .pi)
            let r = s.range(inner * inner, Swift.max(outer * outer, inner * inner + 0.01)).squareRoot()
            let x = c.x + cos(a) * r, z = c.y + sin(a) * r
            let t: Int
            switch face {
            case .inward: t = Placer.turn(facing: float2(c.x - x, c.y - z))
            case .outward: t = Placer.turn(facing: float2(x - c.x, z - c.y))
            case .random: t = s.int(4)
            case .fixed(let k): t = k
            }
            let p = depth != 0 ? centred(s, float2(x, z), turn: t, depth: depth) : s.make(x, z, t)
            if build(p) { made += 1 }
        }
        return made
    }

    fileprivate struct Item {
        var depth: Float = 0
        var face: Face = .inward
        var build: (Placer) -> Bool
    }

    /// Spaces `items` evenly round a circle (random start angle), each tried a few times at slightly different radii.
    /// Items face the middle (or as set) and are centred on the circle by their `depth`.
    @discardableResult
    fileprivate static func ringItems(_ s: Site, _ c: float2, radius: Float, items: [Item]) -> Int {
        guard !items.isEmpty else { return 0 }
        let phase = s.range(0, 2 * .pi)
        var made = 0
        for (i, it) in items.enumerated() {
            let a = phase + Float(i) * 2 * .pi / Float(items.count) + s.range(-0.1, 0.1)
            for attempt in 0..<4 {
                let r = radius + (attempt == 0 ? 0 : s.range(-1, 1) * Float(attempt) * 0.9)
                let x = c.x + cos(a) * r, z = c.y + sin(a) * r
                let t: Int
                switch it.face {
                case .inward: t = Placer.turn(facing: float2(c.x - x, c.y - z))
                case .outward: t = Placer.turn(facing: float2(x - c.x, z - c.y))
                case .random: t = s.int(4)
                case .fixed(let k): t = k
                }
                let p = it.depth != 0 ? centred(s, float2(x, z), turn: t, depth: it.depth) : s.make(x, z, t)
                if it.build(p) { made += 1; break }
            }
        }
        return made
    }

    /// The back point of a piece `depth` deep that faces `turn` and is centred on `c`.
    private static func backPoint(_ s: Site, _ c: float2, turn: Int, depth: Float) -> float2 {
        let w = s.make(c.x, c.y, turn).world(0, -depth * 0.5)
        return float2(w.x, w.z)
    }

    /// A placer for a piece `depth` deep centred on `c` (at the ground height there).
    private static func centred(_ s: Site, _ c: float2, turn: Int, depth: Float) -> Placer {
        let b = backPoint(s, c, turn: turn, depth: depth)
        return s.make(b.x, b.y, turn)
    }

    /// A placer at local (u, v) of `p0`, at the ground height there, turned `turn` more than `p0`.
    private static func spot(_ s: Site, _ p0: Placer, _ u: Float, _ v: Float, turn: Int = 0) -> Placer {
        let w = p0.world(u, v)
        return s.make(w.x, w.z, p0.facing + turn)
    }

    private static func xz(_ p: Placer, _ u: Float, _ v: Float) -> float2 {
        let w = p.world(u, v)
        return float2(w.x, w.z)
    }

    // MARK: finding a spot

    /// Looks for a free, flat-enough spot for an arrangement that needs open ground: tries up to `tries` random places
    /// in `rect` and returns the point to pass as `at:` (the back middle of the arrangement, facing `turn`) where the
    /// local footprint `u` x `v` (metres, as in the catalog) is free for everything placed through `ctx.outdoors`
    /// (roads, buildings, trees, water, other sections, slopes over 0.9 m and earlier decoration all refuse it), or nil.
    /// Nothing is reserved: build the arrangement straight away. Footprints to ask for:
    /// `courtYard` u -7...7, v -0.8...20.8; `ballfield` u -11...11, v -2...20; `concertLawn` u -6...6, v 0...20;
    /// `barbecueArea` u -4.5...4.5, v 0...12; `foodTruckPatio` u -8.5...8.5, v 0...9.5; `smallStage` etc. as their rows.
    static func findSpot(_ ctx: DecorContext, in rect: WRect, u: ClosedRange<Float>, v: ClosedRange<Float>, turn: Int = 0, tries: Int = 150) -> float2? {
        let site = Site(ctx)
        // Centre of the footprint relative to the back point, in the world.
        let probe = ctx.outdoors(0, 0, turn: turn)
        let off = probe.right * ((u.lowerBound + u.upperBound) * 0.5) + probe.forward * ((v.lowerBound + v.upperBound) * 0.5)
        for _ in 0..<Swift.max(1, tries) {
            let x = ctx.rng.range(rect.x0, rect.x1), z = ctx.rng.range(rect.z0, rect.z1)
            let at = float2(x, z) - off
            let p = site.make(at.x, at.y, turn)
            if p.fits(u.lowerBound, u.upperBound, v.lowerBound, v.upperBound) { return at }
        }
        return nil
    }

    // MARK: fence runs

    private struct FenceChunk {
        var p: Placer
        var length: Float
        var capStart: Bool
        var style: Fence
        var tint: UInt8?
        var height: Float?
    }

    /// The chunks of a fence along a line that fit now (nothing is claimed until `commit`, so neighbouring chunks, or the
    /// corners of an enclosure, may share ground cells).
    private static func planFence(_ s: Site, from a0: float2, to b0: float2, style: Fence, tint: UInt8? = nil, height: Float? = nil,
                                  gates: [Float] = [], gateWidth: Float = 3.2) -> [FenceChunk] {
        var a = a0, b = b0
        let d0 = b - a
        let alongX = abs(d0.x) >= abs(d0.y)
        // Run in the positive direction of its axis, so local u grows with t.
        if (alongX && b.x < a.x) || (!alongX && b.y < a.y) { swap(&a, &b) }
        let gatesMapped: [Float] = (alongX ? b0.x < a0.x : b0.y < a0.y) ? gates.map { simd_length(b - a) - $0 } : gates
        let d = b - a
        let len = simd_length(d)
        guard len > 0.6 else { return [] }
        let dir = d / len
        let diag = Swift.min(abs(d.x), abs(d.y)) > 0.1 * Swift.max(abs(d.x), abs(d.y))
        let seg: Float = diag ? 2.0 : style.segment
        let gw = gateWidth * 0.5
        // Solid intervals between gates
        var cuts: [(Float, Float)] = []
        var t: Float = 0
        for g in gatesMapped.sorted() {
            if g - gw > t { cuts.append((t, g - gw)) }
            t = Swift.max(t, g + gw)
        }
        if len > t { cuts.append((t, len)) }
        var out: [FenceChunk] = []
        for (c0, c1) in cuts {
            let l = c1 - c0
            guard l > 0.5 else { continue }
            let n = Swift.max(1, Int((l / seg).rounded(.up)))
            let cl = l / Float(n)
            for k in 0..<n {
                let mid = a + dir * (c0 + cl * (Float(k) + 0.5))
                let p = s.make(mid.x, mid.y, alongX ? 0 : 1)
                let th = fenceThickness(style)
                // The chunk is centred on the line: back of the piece half a thickness behind it.
                let q = p.moved(0, -th * 0.5)
                if q.fits(-cl * 0.5, cl * 0.5, 0, th) {
                    out.append(FenceChunk(p: q, length: cl, capStart: k == 0, style: style, tint: tint, height: height))
                }
            }
        }
        return out
    }

    @discardableResult
    private static func commitFence(_ chunks: [FenceChunk]) -> Int {
        for c in chunks {
            rawFence(c.p, length: c.length, style: c.style, tint: c.tint, height: c.height, capStart: c.capStart, capEnd: true)
            let th = fenceThickness(c.style)
            c.p.area?.claim(c.p.rect(-c.length * 0.5, c.length * 0.5, 0, th), y: c.p.origin.y)
        }
        return chunks.count
    }

    private static func fenceRun(_ s: Site, from: float2, to: float2, style: Fence, height: Float? = nil, gates: [Float] = [], gateWidth: Float = 3.2) -> Int {
        commitFence(planFence(s, from: from, to: to, style: style, height: height, gates: gates, gateWidth: gateWidth))
    }

    /// A fence line from `from` to `to` (world x/z) in `style`. Any length and direction: axis-aligned runs are straight,
    /// others step along the line in 2 m pieces. `gates` are distances along the line where a `gateWidth` gap is left.
    /// Segments that don't fit (road, tree, building, another section) are skipped. Returns the number built.
    @discardableResult
    static func fenceRun(_ ctx: DecorContext, from: float2, to: float2, style: Fence = .splitRail, height: Float? = nil, gates: [Float] = [],
                         gateWidth: Float = 3.2) -> Int {
        fenceRun(Site(ctx), from: from, to: to, style: style, height: height, gates: gates, gateWidth: gateWidth)
    }

    private static func fenceEnclosure(_ s: Site, _ r: WRect, style: Fence, height: Float? = nil, gates: Int = 2, gateWidth: Float = 3.2) -> Int {
        // Edges: 0 south (z0), 1 north (z1), 2 west (x0), 3 east (x1). Gates on opposite edges first.
        var gated = Set<Int>()
        if gates >= 4 { gated = [0, 1, 2, 3] }
        else if gates > 0 {
            let pair = s.chance(0.5) ? [0, 1] : [2, 3]
            gated.insert(pair[0])
            if gates >= 2 { gated.insert(pair[1]) }
        }
        let w = r.x1 - r.x0, h = r.z1 - r.z0
        func gate(_ edge: Int, _ len: Float) -> [Float] { gated.contains(edge) ? [len * s.range(0.3, 0.7)] : [] }
        var chunks: [FenceChunk] = []
        chunks += planFence(s, from: float2(r.x0, r.z0), to: float2(r.x1, r.z0), style: style, height: height, gates: gate(0, w), gateWidth: gateWidth)
        chunks += planFence(s, from: float2(r.x0, r.z1), to: float2(r.x1, r.z1), style: style, height: height, gates: gate(1, w), gateWidth: gateWidth)
        chunks += planFence(s, from: float2(r.x0, r.z0), to: float2(r.x0, r.z1), style: style, height: height, gates: gate(2, h), gateWidth: gateWidth)
        chunks += planFence(s, from: float2(r.x1, r.z0), to: float2(r.x1, r.z1), style: style, height: height, gates: gate(3, h), gateWidth: gateWidth)
        return commitFence(chunks)
    }

    /// Fences a whole rectangle (a playground, a court, a dog run, a park): four runs of `style` with `gates` gaps
    /// (0, 2 on opposite sides, or 4 on every side), at random places along their edges. Returns the pieces built.
    @discardableResult
    static func fenceEnclosure(_ ctx: DecorContext, _ rect: WRect, style: Fence = .splitRail, height: Float? = nil, gates: Int = 2, gateWidth: Float = 3.2) -> Int {
        fenceEnclosure(Site(ctx), rect, style: style, height: height, gates: gates, gateWidth: gateWidth)
    }

    // MARK: picnic grove

    private static func picnicGrove(_ s: Site, _ c: float2, radius: Float, tables: Int? = nil) -> Int {
        let r = Swift.max(radius, 5)
        var n = 0
        let pav = r >= 9 && s.chance(0.7)
        if pav, pavilion(centred(s, c, turn: s.int(4), depth: 5), width: 7, depth: 5) { n += 1 }
        let want = tables ?? Swift.max(2, Int(Float.pi * r * r / 50))
        // Tables on a ring round the middle (and an inner ring when there are many).
        let outerR = pav ? Swift.max(r * 0.7, 7.2) : r * 0.7
        let outerN = Swift.min(want, Swift.max(2, Int(2 * Float.pi * outerR / 4.4)))
        let tab = { (p: Placer) -> Bool in picnicTable(p, length: s.chance(0.3) ? 2.4 : 1.8) }
        n += ringItems(s, c, radius: outerR, items: Array(repeating: Item(depth: 1.9, build: tab), count: outerN))
        if want > outerN, !pav {
            let innerR = Swift.max(outerR * 0.45, 3.2)
            n += ringItems(s, c, radius: innerR, items: Array(repeating: Item(depth: 1.9, build: tab), count: Swift.min(want - outerN, Swift.max(2, Int(2 * Float.pi * innerR / 4.4)))))
        }
        var extras: [Item] = [Item(build: { litterBins($0) })]
        if r >= 7 { extras.append(Item(build: { barbecuePit($0) })) }
        if r >= 8 { extras.append(Item(build: { litterBins($0) })) }
        if r >= 9 { extras.append(Item(build: { drinkingFountain($0) })) }
        n += ringItems(s, c, radius: r * 0.98, items: extras)
        return n
    }

    /// A cluster of picnic tables facing a common middle, with a barbecue pit, litter bins, a drinking fountain and (for
    /// radius 9 or more) a pavilion in the middle. `radius` 5...16; `tables` overrides the count. Returns the pieces built.
    @discardableResult
    static func picnicGrove(_ ctx: DecorContext, at c: float2, radius: Float, tables: Int? = nil) -> Int {
        picnicGrove(Site(ctx), c, radius: radius, tables: tables)
    }

    // MARK: playground

    private static func playground(_ s: Site, _ c: float2, radius: Float, fenced: Bool) -> Int {
        let r = Swift.max(radius, 7)
        var n = 0
        if playStructure(centred(s, c, turn: s.int(4), depth: 3.9), tint: s.chance(0.5) ? toyGreen : toyBlue, roof: s.chance(0.5) ? toyOrange : redwood) { n += 1 }
        let inner = Swift.max(r * 0.6, 5.8)
        let items: [Item] = [
            Item(depth: 3.6, build: { slide($0, tint: s.chance(0.5) ? toyBlue : toyOrange, roof: toyGreen) }),
            Item(depth: 2.6, build: { swingSet($0, swings: 2 + s.int(3)) }),
            Item(depth: 0.8, build: { seesaw($0) }),
            Item(depth: 2.4, build: { merryGoRound($0) }),
            Item(depth: 2.6, build: { sandbox($0) }),
        ]
        n += ringItems(s, c, radius: inner, items: items)
        n += ringItems(s, c, radius: Swift.max(r * 0.92 - 0.6, inner + 3), items: [
            Item(depth: 1.9, build: { picnicTable($0, tint: whitePaint) }), Item(build: { litterBins($0) }),
            Item(depth: 1.9, build: { picnicTable($0, tint: whitePaint) }),
        ])
        if fenced {
            let q = r + 0.6
            n += fenceEnclosure(s, WRect(c.x - q, c.x + q, c.y - q, c.y + q), style: .picket, gates: 2)
        }
        return n
    }

    /// A fenced playground round a centre: a play structure, a slide, swings, a seesaw, a merry-go-round, a sandbox,
    /// picnic tables for the parents and a bin, inside a white picket fence with two 3.2 m gates. `radius` 7...14.
    /// The fence line is `radius + 0.6` out in a square. Returns the pieces built (fence chunks included).
    @discardableResult
    static func playground(_ ctx: DecorContext, at c: float2, radius: Float, fenced: Bool = true) -> Int {
        playground(Site(ctx), c, radius: radius, fenced: fenced)
    }

    // MARK: barbecue area

    private static func barbecueArea(_ s: Site, _ at: float2, turn: Int) -> Int {
        let p0 = s.make(at.x, at.y, turn)
        var n = 0
        if pavilion(p0, width: 8, depth: 5.5) { n += 1 }
        // Pits and smoker in a row in front, windbreaks toward the pavilion
        if barbecuePit(spot(s, p0, -5.2, 7.2)) { n += 1 }
        if smoker(spot(s, p0, 0, 7.4)) { n += 1 }
        if barbecuePit(spot(s, p0, 5.2, 7.2)) { n += 1 }
        if litterBins(spot(s, p0, -8.3, 3.0, turn: 3)) { n += 1 }
        if litterBins(spot(s, p0, 8.3, 3.0, turn: 1)) { n += 1 }
        if picnicTable(spot(s, p0, -7.8, 9.8), length: 2.4) { n += 1 }
        if picnicTable(spot(s, p0, 0, 10.2), length: 2.4) { n += 1 }
        if picnicTable(spot(s, p0, 7.8, 9.8), length: 2.4) { n += 1 }
        if drinkingFountain(spot(s, p0, -4.4, 5.8)) { n += 1 }
        return n
    }

    /// A barbecue area facing `turn` from `at` (the back of the pavilion): an 8 m pavilion with tables, two brick pits
    /// and a smoker in a row 7 m out, picnic tables beyond, litter bins at the sides. Occupies roughly 20 x 13 m
    /// (u ±10, v 0...12). Returns the pieces built.
    @discardableResult
    static func barbecueArea(_ ctx: DecorContext, at: float2, turn: Int = 0) -> Int {
        barbecueArea(Site(ctx), at, turn: turn)
    }

    // MARK: food truck patio

    private static func foodTruckPatio(_ s: Site, _ at: float2, turn: Int, tables: Int, bay: Bool, truck: ((Placer) -> Bool)?) -> Int {
        let p0 = s.make(at.x, at.y, turn)
        if bay {
            if let build = truck {
                // The truck's back at the left end of the bay, driving along +u, centred across the bay.
                guard build(spot(s, p0, -3.3, 1.4, turn: 3)) else { return 0 }
            } else {
                guard p0.reserve(-3.4, 3.4, 0, 2.8) else { return 0 }
            }
        }
        var n = bay ? 1 : 0
        if menuBoard(spot(s, p0, 2.6, 3.5)) { n += 1 }
        let cols: [Float] = [-3.4, 0, 3.4]
        let umbrellas: [UInt8] = [toyOrange, toyBlue, toyYellow, toyGreen]
        var placed = 0
        outer: for row in 0..<2 {
            for col in 0..<3 {
                if placed >= tables { break outer }
                if s.chance(0.1) { continue }
                let v = 3.9 + Float(row) * 3.2
                if umbrellaTable(spot(s, p0, cols[col], v), umbrella: umbrellas[s.int(4)]) { placed += 1 }
            }
        }
        n += placed
        if picnicTable(spot(s, p0, -7.2, 4.0), length: 1.8) { n += 1 }
        if picnicTable(spot(s, p0, 7.2, 4.0), length: 1.8) { n += 1 }
        if litterBins(spot(s, p0, -5.5, 0.4)) { n += 1 }
        return n
    }

    /// A food-truck patio facing `turn` from `at` (the back middle of the truck bay): a bay (u ±3.4, v 0...2.8) for a
    /// truck, a menu board, up to `tables` umbrella tables in two rows in front (v 3.0...9.5), picnic tables at the
    /// sides and a litter bin. Footprint about u ±8.5, v 0...9.5.
    /// The truck is the vehicles kit's: pass `truck` and it is called first with a placer at the bay (back of the
    /// truck at u = -3.3, v = 1.4 of the patio, facing +u along the bay) and must return whether it was built; if it
    /// fails nothing is built. Without `truck` the bay is just reserved and left empty (`bay: false` leaves no bay at
    /// all). Returns the pieces built (0 if the bay did not fit).
    @discardableResult
    static func foodTruckPatio(_ ctx: DecorContext, at: float2, turn: Int = 0, tables: Int = 5, bay: Bool = true, truck: ((Placer) -> Bool)? = nil) -> Int {
        foodTruckPatio(Site(ctx), at, turn: turn, tables: tables, bay: bay, truck: truck)
    }

    // MARK: courts

    private static func courtYard(_ s: Site, _ at: float2, width: Float, depth: Float, turn: Int) -> Int {
        let hw = Swift.max(width, 8) * 0.5, d = Swift.max(depth, 14)
        let p0 = s.make(at.x, at.y, turn)
        guard p0.fits(-hw - 0.8, hw + 0.8, -0.8, d + 0.8) else { return 0 }
        var n = 0
        // Surface and lines (flush with the ground at the middle of the court, not solid)
        let m = spot(s, p0, 0, d * 0.5), off = d * 0.5
        m.box(-hw, hw, -off, off, -1.0, 0.05, .concrete, tint: toyGreen, solid: false)
        let line: (Float, Float, Float, Float) -> Void = { u0, u1, v0, v1 in
            m.box(u0, u1, v0 - off, v1 - off, 0.05, 0.056, .white, tint: pale, solid: false)
        }
        let i: Float = 0.5
        line(-hw + i, hw - i, i, i + 0.08)
        line(-hw + i, hw - i, d - i - 0.08, d - i)
        line(-hw + i, -hw + i + 0.08, i, d - i)
        line(hw - i - 0.08, hw - i, i, d - i)
        line(-hw + i, hw - i, d * 0.5 - 0.04, d * 0.5 + 0.04)
        for end in 0..<2 {
            let base: Float = end == 0 ? i : d - i
            let ft = base + (end == 0 ? 5.0 : -5.0)
            line(-2.4, -2.32, Swift.min(base, ft), Swift.max(base, ft))
            line(2.32, 2.4, Swift.min(base, ft), Swift.max(base, ft))
            line(-2.4, 2.4, ft - 0.04, ft + 0.04)
        }
        n += 1
        if basketballHoop(spot(s, p0, 0, 0.6)) { n += 1 }
        if basketballHoop(spot(s, p0, 0, d - 0.6, turn: 2)) { n += 1 }
        let rect = p0.rect(-hw - 0.6, hw + 0.6, -0.6, d + 0.6)
        n += fenceEnclosure(s, rect, style: .chainLink, height: 2.8, gates: 2)
        p0.area?.claim(p0.rect(-hw - 0.6, hw + 0.6, -0.6, d + 0.6), y: p0.origin.y)
        if bleachers(spot(s, p0, hw + 4.6, d * 0.5 - 3, turn: 1), rows: 3, width: 6) { n += 1 }
        if litterBins(spot(s, p0, -hw - 1.6, d * 0.3, turn: 3)) { n += 1 }
        return n
    }

    /// A fenced basketball court: green surface with white lines, a hoop at each end, a 2.8 m chain-link fence with two
    /// 3.2 m gates, bleachers on one side and a bin. Faces `turn`: the court runs u ±width/2, v 0...depth from `at`
    /// (default 12 x 20; the fence adds 0.6 m and the bleachers about 5 m on the right). Returns 0 if it does not fit.
    @discardableResult
    static func courtYard(_ ctx: DecorContext, at: float2, width: Float = 12, depth: Float = 20, turn: Int = 0) -> Int {
        courtYard(Site(ctx), at, width: width, depth: depth, turn: turn)
    }

    private static func ballfield(_ s: Site, _ at: float2, turn: Int) -> Int {
        let p0 = s.make(at.x, at.y, turn)
        guard p0.fits(-11, 11, -2, 20) else { return 0 }
        var n = 0
        // Infield dirt, mound and bases (visual)
        let m = spot(s, p0, 0, 9)
        m.box(-10, 10, -10, 10, -1.0, 0.03, .dirt, tint: CityTint.sand, solid: false, shape: .cylinder)
        m.box(-1.4, 1.4, -1.4, 1.4, 0, 0.2, .dirt, tint: CityTint.sand, solid: false, shape: .cylinder)
        for (u, v) in [(0 as Float, -9 as Float), (9, 0), (0, 9), (-9, 0)] {
            m.box(u - 0.25, u + 0.25, v - 0.25, v + 0.25, 0.03, 0.09, .white, tint: pale, solid: false)
        }
        n += 1
        // Backstop: a 4 m chain-link arc of three runs
        n += fenceRun(s, from: xz(p0, -5, -1.5), to: xz(p0, 5, -1.5), style: .chainLink, height: 4.2)
        n += fenceRun(s, from: xz(p0, -5, -1.5), to: xz(p0, -5, 4), style: .chainLink, height: 3.2)
        n += fenceRun(s, from: xz(p0, 5, -1.5), to: xz(p0, 5, 4), style: .chainLink, height: 3.2)
        if dugout(spot(s, p0, -11.5, 3.0, turn: 3), roof: toyBlue) { n += 1 }
        if dugout(spot(s, p0, 11.5, 3.0, turn: 1), roof: toyOrange) { n += 1 }
        if bleachers(spot(s, p0, -7.5, -6.2), rows: 3, width: 7) { n += 1 }
        if bleachers(spot(s, p0, 7.5, -6.2), rows: 3, width: 7) { n += 1 }
        // Outfield wall: an arc of board fence
        var prev: float2? = nil
        for k in 0...10 {
            let a = (-55 + Float(k) * 11) * .pi / 180
            let q = xz(p0, 27 * sin(a), 9 + 27 * cos(a))
            if let pr = prev { n += fenceRun(s, from: pr, to: q, style: .board, height: 1.9) }
            prev = q
        }
        p0.area?.claim(p0.rect(-11, 11, -2, 20), y: p0.origin.y)
        return n
    }

    /// A ball field with home plate at `at` facing `turn` (the outfield is forward): dirt infield with bases and mound,
    /// a 4.2 m chain-link backstop with wings, two dugouts on the baselines, bleachers behind the backstop and a
    /// 1.9 m board outfield wall on a 27 m arc. Needs about 56 x 38 m of open ground (the infield, 22 x 22 m, must be
    /// free; wall segments that do not fit are skipped). Returns the pieces built, 0 if the infield is blocked.
    @discardableResult
    static func ballfield(_ ctx: DecorContext, at: float2, turn: Int = 0) -> Int {
        ballfield(Site(ctx), at, turn: turn)
    }

    // MARK: trails

    private static func trailDress(_ s: Site, path: [float2], spacing: Float) -> Int {
        guard path.count >= 2 else { return 0 }
        var lens: [Float] = []
        var total: Float = 0
        for i in 1..<path.count { let l = simd_length(path[i] - path[i - 1]); lens.append(l); total += l }
        guard total > 4 else { return 0 }
        func sample(_ d: Float) -> (float2, float2) {
            var rest = d
            for i in 0..<lens.count {
                if rest <= lens[i] || i == lens.count - 1 {
                    let dir = lens[i] > 0 ? (path[i + 1] - path[i]) / lens[i] : float2(1, 0)
                    return (path[i] + dir * Swift.min(rest, lens[i]), dir)
                }
                rest -= lens[i]
            }
            return (path[0], float2(1, 0))
        }
        var n = 0
        var d: Float = 0.5
        var i = 0
        while d <= total {
            let (pos, dir) = sample(d)
            let perp = float2(-dir.y, dir.x)
            let side0: Float = s.chance(0.5) ? 1 : -1
            for side in [side0, -side0] {
                func at(_ off: Float, along: Float = 0) -> Placer {
                    let q = pos + perp * side * off + dir * along
                    return s.make(q.x, q.y, Placer.turn(facing: -perp * side))
                }
                var ok = false
                switch i % 5 {
                case 0 where d < 1: ok = trailMapKiosk(at(2.8))
                case 1, 3: ok = trailSign(at(2.2), arrows: 1 + s.int(3))
                case 2: ok = trailMarker(at(1.8))
                default:
                    // A rest stop: table, bin and fountain
                    let a = picnicTable(at(3.8), length: 1.8)
                    let b = drinkingFountain(at(2.2, along: 3))
                    let c = litterBins(at(2.4, along: -3))
                    ok = a || b || c
                    n += (a ? 1 : 0) + (b ? 1 : 0) + (c ? 1 : 0) - (ok ? 1 : 0)
                }
                if ok { n += 1; break }
            }
            i += 1
            d += spacing * s.range(0.7, 1.3)
        }
        return n
    }

    /// Dresses a trail: a map kiosk at the start, then a signpost, marker, signpost, ... every `spacing` metres (default
    /// 45, with 30% jitter) on alternating sides 2 m off the line, and a rest stop (table, bin, drinking fountain)
    /// every fifth. `path` is a polyline in world x/z (at least two points). Returns the pieces built.
    @discardableResult
    static func trailDress(_ ctx: DecorContext, path: [float2], spacing: Float = 45) -> Int {
        trailDress(Site(ctx), path: path, spacing: spacing)
    }

    /// `trailDress` along one straight line.
    @discardableResult
    static func trailDress(_ ctx: DecorContext, from: float2, to: float2, spacing: Float = 45) -> Int {
        trailDress(Site(ctx), path: [from, to], spacing: spacing)
    }

    // MARK: concert lawn

    private static func concertLawn(_ s: Site, _ at: float2, width: Float, turn: Int) -> Int {
        let w = Swift.max(8, Swift.min(width, 14)), hw = w * 0.5
        let p0 = s.make(at.x, at.y, turn)
        guard smallStage(p0, width: w, depth: 6.5) else { return 0 }
        var n = 1
        let front: Float = 6.5
        // Keep the crowd lane open in front of the stage: nothing solid in u ±hw for 12 m.
        p0.area?.claim(p0.rect(-hw, hw, front, front + 12), y: p0.origin.y)
        if foodCart(spot(s, p0, -hw - 3.5, front + 1.5), body: toyOrange) { n += 1 }
        if foodCart(spot(s, p0, hw + 3.5, front + 1.5), body: toyBlue, umbrella: toyGreen) { n += 1 }
        if vendorTent(spot(s, p0, 0, front + 18, turn: 2), size: 2.6, canopy: whitePaint, trim: toyBlue) { n += 1 }
        if bleachers(spot(s, p0, -hw - 5.5, front + 17, turn: 2), rows: 3, width: 6) { n += 1 }
        if bleachers(spot(s, p0, hw + 5.5, front + 17, turn: 2), rows: 3, width: 6) { n += 1 }
        if bleachers(spot(s, p0, 0, front + 24, turn: 2), rows: 3, width: 8) { n += 1 }
        let left = xz(p0, -hw - 6, front + 9), right = xz(p0, hw + 6, front + 9)
        n += scatter(s, left, outer: 4.5, count: 2, face: .fixed(p0.facing), depth: 1.9) { picnicTable($0) }
        n += scatter(s, right, outer: 4.5, count: 2, face: .fixed(p0.facing), depth: 1.9) { picnicTable($0) }
        if litterBins(spot(s, p0, -hw - 2.5, front + 4, turn: 3)) { n += 1 }
        if litterBins(spot(s, p0, hw + 2.5, front + 4, turn: 1)) { n += 1 }
        return n
    }

    /// An outdoor concert lawn: a small stage at `at` facing `turn`, a crowd lane kept open 12 m deep in front of it,
    /// food carts at the stage front corners, bleachers and picnic tables round the edges and a sound tent at the back.
    /// Occupies about 30 m (u ±width/2 + 11, v 0...32). Returns the pieces built, 0 if the stage does not fit.
    @discardableResult
    static func concertLawn(_ ctx: DecorContext, at: float2, width: Float = 10, turn: Int = 0) -> Int {
        concertLawn(Site(ctx), at, width: width, turn: turn)
    }

    // MARK: fountain garden

    private static func fountainGarden(_ s: Site, _ c: float2, radius: Float) -> Int {
        let r = Swift.max(radius, 6)
        var n = 0
        let fr = Swift.min(3.2, r * 0.4)
        if fountain(centred(s, c, turn: 0, depth: 2 * fr), radius: fr) { n += 1 }
        var items: [Item] = [
            Item(depth: 2.5, build: { chessTable($0) }), Item(depth: 1.9, build: { picnicTable($0, tint: whitePaint) }),
            Item(depth: 2.5, build: { chessTable($0) }), Item(build: { drinkingFountain($0) }),
            Item(depth: 1.9, build: { picnicTable($0, tint: whitePaint) }), Item(build: { litterBins($0) }),
        ]
        if r >= 9 { items.insert(Item(depth: 4.2, build: { gazebo($0, size: 4.2) }), at: 2) }
        n += ringItems(s, c, radius: Swift.max(fr + 3.8, r * 0.72), items: items)
        return n
    }

    /// A little fountain plaza: a plaza fountain in the middle, chess tables, picnic tables, maybe a gazebo, a drinking
    /// fountain and bins round it. `radius` 6...14. Returns the pieces built.
    @discardableResult
    static func fountainGarden(_ ctx: DecorContext, at c: float2, radius: Float) -> Int {
        fountainGarden(Site(ctx), c, radius: radius)
    }

    // MARK: whole park

    private static func dressPark(_ s: Site, _ rect: WRect, density: Float, fence: Fence?) -> Int {
        let w = rect.x1 - rect.x0, h = rect.z1 - rect.z0
        guard w >= 12, h >= 12 else { return 0 }
        var n = 0
        if let f = fence { n += fenceEnclosure(s, rect.inset(0.6), style: f, gates: 4) }
        else {
            // Park entrances in the middle of some edges, facing in.
            let m = rect.center
            let edges: [(float2, Int)] = [(float2(m.x, rect.z0 + 1.2), 0), (float2(m.x, rect.z1 - 1.2), 2), (float2(rect.x0 + 1.2, m.y), 3), (float2(rect.x1 - 1.2, m.y), 1)]
            var done = 0
            for (pos, turn) in edges where done < 2 {
                let jitter = s.range(-0.2, 0.2) * (turn % 2 == 0 ? w : h)
                let q = turn % 2 == 0 ? float2(pos.x + jitter, pos.y) : float2(pos.x, pos.y + jitter)
                if parkEntrance(s.make(q.x, q.y, turn), width: 4) { n += 1; done += 1 }
            }
        }
        let target = Swift.max(1, Int((w * h / 900 * density).rounded()))
        let cols = Swift.max(1, Int((Float(target) * w / h).squareRoot().rounded()))
        let rows = Swift.max(1, Int((Float(target) / Float(cols)).rounded(.up)))
        let cw = w / Float(cols), ch = h / Float(rows)
        var cells: [Int] = Array(0..<(cols * rows))
        for i in stride(from: cells.count - 1, to: 0, by: -1) { cells.swapAt(i, s.int(i + 1)) }
        var used = [Int](repeating: 0, count: 9)
        for k in cells {
            let c = float2(rect.x0 + (Float(k % cols) + 0.5) * cw + s.range(-0.08, 0.08) * cw, rect.z0 + (Float(k / cols) + 0.5) * ch + s.range(-0.08, 0.08) * ch)
            let lo = Swift.min(cw, ch), hi = Swift.max(cw, ch)
            let r = Swift.max(5, Swift.min(lo * 0.44, 14))
            // Kinds: 0 grove, 1 playground, 2 fountain garden, 3 barbecue, 4 court, 5 food truck, 6 ball field, 7 concert lawn
            var weights: [Float] = [3, 0, 0, 0, 0, 0, 0, 0]
            if lo >= 12 { weights[1] = 2; weights[2] = 1.5; weights[5] = 1.5 }
            if lo >= 17 && hi >= 22 { weights[3] = 1.5 }
            if lo >= 17 && hi >= 25 { weights[4] = 1.5 }
            if lo >= 36 && used[6] == 0 { weights[6] = 6 }
            if lo >= 30 && used[7] == 0 { weights[7] = 4 }
            for i in 0..<8 { weights[i] /= Float(1 + 2 * used[i]) }
            var pick = s.range(0, weights.reduce(0, +))
            var kind = 0
            for i in 0..<8 { if pick < weights[i] { kind = i; break }; pick -= weights[i] }
            let turn = s.int(4)
            var made = 0
            switch kind {
            case 1: made = playground(s, c, radius: Swift.min(r, 10), fenced: true)
            case 2: made = fountainGarden(s, c, radius: Swift.min(r, 11))
            case 3: made = barbecueArea(s, backPoint(s, c, turn: turn, depth: 12), turn: turn)
            case 4: made = courtYard(s, backPoint(s, c, turn: turn, depth: 20), width: 12, depth: 20, turn: turn)
            case 5: made = foodTruckPatio(s, backPoint(s, c, turn: turn, depth: 9), turn: turn, tables: 5, bay: true, truck: nil)
            case 6: made = ballfield(s, backPoint(s, c, turn: turn, depth: 26), turn: turn)
            case 7: made = concertLawn(s, backPoint(s, c, turn: turn, depth: 30), width: 10, turn: turn)
            default: made = picnicGrove(s, c, radius: r)
            }
            if made > 0 { used[kind] += 1; n += made }
            else if kind != 0 { n += picnicGrove(s, c, radius: r) }
        }
        return n
    }

    /// Dresses a park lawn inside `rect` (at least 12 x 12 m): an `Fence` enclosure with four gates when `fence` is
    /// given, else park entrances on two edges, then about one cluster per 900 m² (× `density`) picked by room: picnic
    /// groves, fenced playgrounds, fountain gardens, barbecue areas, food-truck patios, basketball courts and, in big
    /// cells, one ball field and one concert lawn. Plenty of open grass is left between clusters. Returns the pieces built.
    @discardableResult
    static func dressPark(_ ctx: DecorContext, rect: WRect, density: Float = 1, fence: Fence? = nil) -> Int {
        dressPark(Site(ctx), rect, density: density, fence: fence)
    }

    // MARK: - gallery

    static func showcase(_ g: DecorGallery) {
        let ctx = g.context
        func piece(_ name: String, _ w: Float, _ d: Float, _ build: (Placer) -> Bool) {
            var p = g.slot(name, width: w, depth: d)
            p.ctx = ctx
            let before = ctx.boxesAdded
            let ok = build(p)
            print("park: \(name) \(ok ? "" : "DID NOT FIT ")boxes \(ctx.boxesAdded - before)")
        }
        piece("picnic_table", 6.4, 2.3) { p in picnicTable(p.moved(-1.5, 0.2)) && picnicTable(p.moved(1.8, 0.2), length: 2.4, tint: whitePaint) }
        piece("pavilion", 7.2, 4.8) { p in pavilion(p.moved(0, 0.15)) }
        piece("pavilion_big", 11.4, 8.4) { p in pavilion(p.moved(0, 0.2), width: 11, depth: 8, tint: weathered, roof: toyBlue) }
        piece("gazebo", 4.6, 4.4) { p in gazebo(p.moved(0, 0.2)) }
        piece("slide", 2.2, 3.9) { p in slide(p.moved(0, 0.15)) }
        piece("play_structure", 4.8, 4.3) { p in playStructure(p.moved(0, 0.2)) }
        piece("swing_set", 4.4, 2.9) { p in swingSet(p.moved(0, 0.15)) }
        piece("seesaw", 3.2, 1.2) { p in seesaw(p.moved(0, 0.2)) }
        piece("sandbox", 3.0, 3.0) { p in sandbox(p.moved(0, 0.2)) }
        piece("merry_go_round", 2.8, 2.8) { p in merryGoRound(p.moved(0, 0.2)) }
        piece("barbecue_pit", 3.0, 1.5) { p in barbecuePit(p.moved(0, 0.2)) }
        piece("smoker", 4.4, 1.7) { p in smoker(p.moved(0, 0.2)) }
        piece("trail_signs", 6.0, 1.0) { p in trailSign(p.moved(-2.2, 0.3)) && trailMarker(p.moved(0, 0.3)) && trailSign(p.moved(2.2, 0.3), arrows: 3) }
        piece("trail_kiosk", 2.6, 1.1) { p in trailMapKiosk(p.moved(0, 0.2)) }
        piece("fences", 20, 3.5) { p in
            var ok = parkFence(p.moved(-7.5, 0.3), length: 4, style: .splitRail)
            ok = parkFence(p.moved(-2.5, 0.3), length: 4, style: .picket) && ok
            ok = parkFence(p.moved(2.5, 0.3), length: 4, style: .chainLink) && ok
            ok = parkFence(p.moved(7.5, 0.3), length: 4, style: .iron) && ok
            ok = parkFence(p.moved(-5, 2.5), length: 5, style: .board) && ok
            return ok
        }
        piece("park_entrance", 9, 1.2) { p in parkEntrance(p.moved(0, 0.2)) }
        piece("bleachers", 8.4, 4.4) { p in bleachers(p.moved(0, 0.2), rows: 5, width: 8) }
        piece("dugout", 5.0, 2.6) { p in dugout(p.moved(0, 0.2)) }
        piece("umbrella_table", 2.8, 2.4) { p in umbrellaTable(p.moved(0, 0.1)) }
        piece("food_cart", 2.8, 1.8) { p in foodCart(p.moved(0, 0.1)) }
        piece("menu_board", 2.2, 0.8) { p in menuBoard(p.moved(0, 0.2)) }
        piece("vendor_tent", 3.4, 3.2) { p in vendorTent(p.moved(0, 0.1)) }
        piece("drinking_fountain", 1.8, 1.0) { p in drinkingFountain(p.moved(0, 0.15)) }
        piece("fountain", 5.4, 5.4) { p in fountain(p.moved(0, 0.2)) }
        piece("small_stage", 8.4, 6.4) { p in smallStage(p.moved(0, 0.2)) }
        piece("basketball_hoop", 2.2, 2.2) { p in basketballHoop(p.moved(0, 0.15)) }
        piece("soccer_goal", 5.6, 2.0) { p in soccerGoal(p.moved(0, 0.15)) }
        piece("volleyball_net", 7.0, 0.8) { p in volleyballNet(p.moved(0, 0.2)) }
        piece("ping_pong_table", 3.2, 1.9) { p in pingPongTable(p.moved(0, 0.1)) }
        piece("chess_table", 1.8, 2.5) { p in chessTable(p.moved(0, 0.1)) }
        piece("litter_bins", 2.0, 1.0) { p in litterBins(p.moved(0, 0.1)) }

        // Arrangements, each on a slot big enough for it.
        func arrangement(_ name: String, _ w: Float, _ d: Float, _ build: (Site, float2, Placer) -> Int) {
            var p = g.slot(name, width: w, depth: d)
            p.ctx = ctx
            let site = Site(slot: p, ctx: ctx)
            let before = ctx.boxesAdded
            let c = float2(p.origin.x, p.origin.z + d * 0.5)
            let made = build(site, c, p)
            print("park: \(name) pieces \(made) boxes \(ctx.boxesAdded - before)")
        }
        arrangement("picnic_grove", 30, 30) { s, c, _ in picnicGrove(s, c, radius: 12) }
        arrangement("picnic_grove_small", 18, 18) { s, c, _ in picnicGrove(s, c, radius: 6.5) }
        arrangement("playground", 30, 30) { s, c, _ in playground(s, c, radius: 12, fenced: true) }
        arrangement("barbecue_area", 26, 18) { s, c, p in barbecueArea(s, float2(p.origin.x, p.origin.z + 1.5), turn: 0) }
        arrangement("food_truck_patio", 22, 14) { s, c, p in foodTruckPatio(s, float2(p.origin.x, p.origin.z + 1), turn: 0, tables: 5, bay: true, truck: nil) }
        arrangement("court_yard", 24, 30) { s, c, p in courtYard(s, float2(p.origin.x - 2, p.origin.z + 4), width: 12, depth: 20, turn: 0) }
        arrangement("ballfield", 62, 44) { s, c, p in ballfield(s, float2(p.origin.x, p.origin.z + 8), turn: 0) }
        arrangement("concert_lawn", 38, 38) { s, c, p in concertLawn(s, float2(p.origin.x, p.origin.z + 1), width: 10, turn: 0) }
        arrangement("fountain_garden", 26, 26) { s, c, _ in fountainGarden(s, c, radius: 11) }
        arrangement("trail_dress", 70, 12) { s, c, p in
            trailDress(s, path: [float2(p.origin.x - 32, p.origin.z + 6), float2(p.origin.x + 10, p.origin.z + 6), float2(p.origin.x + 32, p.origin.z + 8)], spacing: 14)
        }
        arrangement("fence_run", 40, 20) { s, c, p in
            fenceRun(s, from: float2(p.origin.x - 18, p.origin.z + 3), to: float2(p.origin.x + 18, p.origin.z + 3), style: .splitRail, gates: [18]) +
            fenceRun(s, from: float2(p.origin.x - 18, p.origin.z + 8), to: float2(p.origin.x + 12, p.origin.z + 16), style: .iron) +
            fenceEnclosure(s, WRect(c.x + 8, c.x + 18, c.y - 8, c.y + 8), style: .picket, gates: 2)
        }
        arrangement("dress_park", 60, 60) { s, c, p in
            dressPark(s, WRect(p.origin.x - 28, p.origin.x + 28, p.origin.z + 2, p.origin.z + 58), density: 1, fence: nil)
        }
    }
}
