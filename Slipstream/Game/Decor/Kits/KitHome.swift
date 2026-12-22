import Foundation
import simd

/// Kit: home. Living rooms and bedrooms: sofas, armchairs, coffee tables, TV stands, beds, wardrobes, dressers, bookshelves, rugs, lamps.
/// Catalog page: `Docs/decor/kit-home.md`.
///
/// Every piece is `static func <piece>(_ p: Placer, ...) -> Bool`: back of the piece at v = 0, facing +v, centred on u = 0.
/// It reserves its footprint (plus `gap` of walking room, 0.45 m by default) and builds only if that fits.
/// The room furnishers (`furnishLivingRoom`, `furnishBedroom`...) lay out whole rooms of any size and shape.
/// Set by the furnishers' `lean` option: fewer small boxes (no books on shelves, no handles) for budgets.
fileprivate var homeLean = false

enum KitHome: DecorKit {
    static let name = "home"

    // MARK: - Looks

    /// Furniture finishes. Oak is light, walnut dark, painted white, ebony nearly black.
    enum Wood: CaseIterable {
        case oak, walnut, painted, ebony
        var mat: CityMat {
            switch self {
            case .oak, .painted: return .linen
            case .walnut, .ebony: return .wood
            }
        }
        var tint: UInt8 {
            switch self {
            case .oak: return 13
            case .walnut: return 6
            case .painted: return 0
            case .ebony: return 11
            }
        }
        /// Drawer and door fronts, a shade off the carcass so the joints read.
        var front: UInt8 {
            switch self {
            case .oak: return 12
            case .walnut: return 7
            case .painted: return 7
            case .ebony: return 6
            }
        }
    }

    /// Upholstery and bedding tints (they multiply the cream linen).
    static let cream: UInt8 = 0, sand: UInt8 = 12, grey: UInt8 = 6, charcoal: UInt8 = 55, navy: UInt8 = 48
    static let sage: UInt8 = 41, forest: UInt8 = 49, rust: UInt8 = 10, leather: UInt8 = 50, blush: UInt8 = 36
    static let mustard: UInt8 = 33, plum: UInt8 = 43, denim: UInt8 = 39, teal: UInt8 = 53

    static let upholstery: [UInt8] = [navy, grey, charcoal, sage, leather, sand, rust, blush, forest, denim]
    static let accents: [UInt8] = [rust, mustard, blush, forest, plum, navy, teal]
    static let woods: [Wood] = [.oak, .walnut, .painted, .oak, .walnut, .ebony]
    private static let bookTints: [UInt8] = [5, 10, 48, 49, 9, 13, 36, 39, 43, 55, 33, 41]
    private static let shadeTint: UInt8 = 3
    private static let screen: UInt8 = 52
    private static let mirrorTint: UInt8 = 25

    private static func hash(_ a: Int, _ b: Int) -> Int {
        var h = UInt32(truncatingIfNeeded: a &* 73_856_093 ^ b &* 19_349_663)
        h = (h ^ (h >> 13)) &* 1_274_126_177
        return Int(h ^ (h >> 16))
    }

    // MARK: - Small building blocks (no reservation)

    private static func legs4(_ p: Placer, _ u0: Float, _ u1: Float, _ v0: Float, _ v1: Float, _ h: Float, _ t: Float, _ mat: CityMat, _ tint: UInt8) {
        p.box(u0, u0 + t, v0, v0 + t, 0, h, mat, tint: tint)
        p.box(u1 - t, u1, v0, v0 + t, 0, h, mat, tint: tint)
        p.box(u0, u0 + t, v1 - t, v1, 0, h, mat, tint: tint)
        p.box(u1 - t, u1, v1 - t, v1, 0, h, mat, tint: tint)
    }

    /// A grid of drawer or door fronts on the face at v = vf (they stand 1.8 cm proud), with handles.
    private static func fronts(_ p: Placer, _ u0: Float, _ u1: Float, _ vf: Float, _ y0: Float, _ y1: Float, rows: Int, cols: Int, _ wood: Wood,
                               vertical: Bool = false) {
        let g: Float = 0.012
        let cw = (u1 - u0) / Float(cols), rh = (y1 - y0) / Float(rows)
        for r in 0..<rows {
            for c in 0..<cols {
                let a = u0 + Float(c) * cw + g, b = u0 + Float(c + 1) * cw - g
                let ya = y0 + Float(r) * rh + g, yb = y0 + Float(r + 1) * rh - g
                p.box(a, b, vf, vf + 0.018, ya, yb, wood.mat, tint: wood.front)
                if homeLean { continue }
                if vertical {
                    // Door pulls by the seam (or the middle of a single door).
                    let hx = cols == 1 ? (a + b) * 0.5 : (c % 2 == 0 ? b - 0.04 : a + 0.04)
                    p.box(hx - 0.01, hx + 0.01, vf + 0.018, vf + 0.034, (ya + yb) * 0.5 - 0.09, (ya + yb) * 0.5 + 0.09, .steel, tint: 7)
                } else {
                    let cx = (a + b) * 0.5
                    p.box(cx - 0.06, cx + 0.06, vf + 0.018, vf + 0.034, yb - 0.05, yb - 0.035, .steel, tint: 7)
                }
            }
        }
    }

    /// The scanned arm lamp on a surface at `y` (not solid), or the box lamp when it isn't there.
    private static func deskLamp(_ p: Placer, _ u: Float, _ v: Float, _ y: Float) {
        if !p.model("desk_lamp_arm_01", u - 0.1, u + 0.1, v - 0.2, v + 0.2, y: y, height: 0.5, grow: 1, minScale: 0.4, centred: true, solid: false) {
            lampB(p, u, v, y)
        }
    }

    private static func tvB(_ p: Placer, _ u: Float, _ v: Float, _ y: Float, _ w: Float) {
        let h = w * 0.56
        p.box(u - 0.17, u + 0.17, v, v + 0.2, y, y + 0.05, .metal, tint: 11)
        p.box(u - w / 2, u + w / 2, v, v + 0.05, y + 0.05, y + 0.05 + h, .metal, tint: 11)
        p.box(u - w / 2 + 0.02, u + w / 2 - 0.02, v + 0.05, v + 0.056, y + 0.07, y + 0.03 + h, .linen, tint: screen)
    }

    private static func lampB(_ p: Placer, _ u: Float, _ v: Float, _ y: Float) {
        p.box(u - 0.07, u + 0.07, v - 0.07, v + 0.07, y, y + 0.04, .metal, tint: 7, solid: false, shape: .cylinder)
        p.box(u - 0.015, u + 0.015, v - 0.015, v + 0.015, y + 0.04, y + 0.24, .metal, tint: 7, solid: false)
        p.box(u - 0.13, u + 0.13, v - 0.13, v + 0.13, y + 0.2, y + 0.44, .linen, tint: shadeTint, solid: false, shape: .cylinder)
    }

    // MARK: - Seating

    static func sofaWidth(seats: Int) -> Float { Float(Swift.max(2, Swift.min(4, seats))) * 0.68 + 0.36 }

    private static func sofaB(_ p: Placer, seats n: Int, seatW: Float, dep: Float, backH: Float, arm: Float, armH: Float, tint: UInt8, accent: UInt8?, wing: Bool = false) {
        let w = Float(n) * seatW + 2 * arm, h = w / 2
        // The scanned sofas and armchairs: the classic wing chair for a wing chair, either for an armchair.
        let real: [(String, Int)] = n == 1
            ? (wing ? [("ArmChair_01", 0)] : [("modern_arm_chair_01", 0), ("ArmChair_01", 0)])
            : (n >= 3 ? [("sofa_03", 0)] : [("sofa_02", 0)])
        if p.fitModel(real, -h, h, 0, dep, grow: 1.12, seed: p.modelSeed) != nil { return }
        if n >= 2, p.fitModel([("sofa_02", 0), ("sofa_03", 0)], -h, h, 0, dep, grow: 1.12) != nil { return }
        legs4(p, -h + 0.04, h - 0.04, 0.04, dep - 0.04, 0.1, 0.06, .wood, 11)
        p.box(-h, h, 0, dep, 0.1, 0.3, .linen, tint: tint)
        p.box(-h + arm, h - arm, 0, 0.22, 0.3, backH, .linen, tint: tint)
        if wing {
            for s: Float in [-1, 1] {
                let u0 = s < 0 ? -h : h - arm, u1 = s < 0 ? -h + arm : h
                p.box(u0, u1, 0, dep * 0.55, 0.3, backH - 0.08, .linen, tint: tint)
                p.box(u0, u1, dep * 0.55, dep, 0.3, armH, .linen, tint: tint)
            }
        } else {
            p.box(-h, -h + arm, 0, dep, 0.3, armH, .linen, tint: tint)
            p.box(h - arm, h, 0, dep, 0.3, armH, .linen, tint: tint)
        }
        for i in 0..<n {
            let u0 = -h + arm + Float(i) * seatW
            p.box(u0 + 0.008, u0 + seatW - 0.008, 0.23, dep - 0.01, 0.3, 0.46, .linen, tint: tint)
            p.box(u0 + 0.02, u0 + seatW - 0.02, 0.23, 0.4, 0.46, backH - 0.06, .linen, tint: tint)
        }
        if let a = accent {
            let x = h - arm - 0.06
            p.box(x - 0.38, x, 0.4, 0.52, 0.48, 0.82, .linen, tint: a)
        }
    }

    /// A sofa with 2 to 4 seats: 1.72 m, 2.40 m or 3.08 m wide, 0.95 deep, back 0.86 high.
    @discardableResult
    static func sofa(_ p: Placer, seats: Int = 3, tint: UInt8 = navy, accent: UInt8 = rust, gap: Float = 0.45) -> Bool {
        let n = Swift.max(2, Swift.min(4, seats))
        let w = sofaWidth(seats: n)
        guard p.reserve(-w / 2, w / 2, 0, 0.95, gap: gap) else { return false }
        sofaB(p, seats: n, seatW: 0.68, dep: 0.95, backH: 0.86, arm: 0.18, armH: 0.64, tint: tint, accent: accent)
        return true
    }

    private static func sectionalB(_ p: Placer, chaiseRight: Bool, tint: UInt8, accent: UInt8) {
        let s: Float = chaiseRight ? 1 : -1
        func bx(_ u0: Float, _ u1: Float, _ v0: Float, _ v1: Float, _ y0: Float, _ y1: Float) {
            p.box(Swift.min(s * u0, s * u1), Swift.max(s * u0, s * u1), v0, v1, y0, y1, .linen, tint: tint)
        }
        func leg(_ u: Float, _ v: Float) { p.box(Swift.min(s * u, s * u + 0.06), Swift.max(s * u, s * u + 0.06), v, v + 0.06, 0, 0.1, .wood, tint: 11) }
        leg(-1.5, 0.04); leg(1.44, 0.04); leg(-1.5, 0.85); leg(1.44, 1.7); leg(0.55, 1.7)
        bx(-1.55, 1.55, 0, 0.95, 0.1, 0.3)
        bx(0.6, 1.55, 0.95, 1.8, 0.1, 0.3)
        bx(-1.37, 1.37, 0, 0.22, 0.3, 0.86)
        bx(-1.55, -1.37, 0, 0.95, 0.3, 0.64)
        bx(1.37, 1.55, 0, 1.8, 0.3, 0.64)
        for i in 0..<3 {
            let u0 = -1.37 + Float(i) * 0.66
            bx(u0 + 0.008, u0 + 0.652, 0.23, 0.94, 0.3, 0.46)
            bx(u0 + 0.02, u0 + 0.64, 0.23, 0.4, 0.46, 0.8)
        }
        bx(0.608, 1.37, 0.23, 1.79, 0.3, 0.46)
        bx(0.62, 1.36, 0.23, 0.4, 0.46, 0.8)
        p.box(Swift.min(s * -1.35, s * -0.95), Swift.max(s * -1.35, s * -0.95), 0.4, 0.52, 0.48, 0.82, .linen, tint: accent)
    }

    /// An L-shaped sectional with a chaise: 3.1 m wide, 1.8 deep (the chaise at the right for `chaiseRight`).
    @discardableResult
    static func sectional(_ p: Placer, chaiseRight: Bool = true, tint: UInt8 = grey, accent: UInt8 = mustard, gap: Float = 0.45) -> Bool {
        guard p.reserve(-1.55, 1.55, 0, 1.8, gap: gap) else { return false }
        sectionalB(p, chaiseRight: chaiseRight, tint: tint, accent: accent)
        return true
    }

    /// An armchair 0.96 wide and 0.9 deep; `wing` gives it a tall back with side wings (1.1 m).
    @discardableResult
    static func armchair(_ p: Placer, tint: UInt8 = leather, wing: Bool = false, gap: Float = 0.45) -> Bool {
        guard p.reserve(-0.48, 0.48, 0, 0.9, gap: gap) else { return false }
        armchairB(p, tint, wing)
        return true
    }

    private static func armchairB(_ p: Placer, _ tint: UInt8, _ wing: Bool) {
        sofaB(p, seats: 1, seatW: 0.6, dep: 0.9, backH: wing ? 1.12 : 0.88, arm: 0.18, armH: 0.62, tint: tint, accent: nil, wing: wing)
    }

    /// A low upholstered footstool, `w` x `d` (0.42 m high).
    @discardableResult
    static func ottoman(_ p: Placer, width w: Float = 0.7, depth d: Float = 0.5, tint: UInt8 = rust, gap: Float = 0.45) -> Bool {
        guard p.reserve(-w / 2, w / 2, 0, d, gap: gap) else { return false }
        if p.fitModel([("Ottoman_01", 0), ("Ottoman_01", 1)], -w / 2, w / 2, 0, d, centred: true) != nil { return true }
        p.box(-w / 2 + 0.04, w / 2 - 0.04, 0.04, d - 0.04, 0, 0.06, .wood, tint: 11)
        p.box(-w / 2, w / 2, 0, d, 0.06, 0.36, .linen, tint: tint)
        p.box(-w / 2 + 0.03, w / 2 - 0.03, 0.03, d - 0.03, 0.36, 0.43, .linen, tint: tint)
        return true
    }

    /// A bean bag, 0.9 m across, 0.6 high.
    @discardableResult
    static func beanBag(_ p: Placer, tint: UInt8 = teal, gap: Float = 0.45) -> Bool {
        guard p.reserve(-0.45, 0.45, 0, 0.9, gap: gap) else { return false }
        p.box(-0.45, 0.45, 0, 0.9, 0, 0.62, .linen, tint: tint, shape: .dome)
        return true
    }

    // MARK: - Tables

    /// A coffee table (0.45 m high), wooden or with a glass top on a black frame, with magazines and a bowl.
    @discardableResult
    static func coffeeTable(_ p: Placer, width w: Float = 1.1, depth d: Float = 0.6, wood: Wood = .oak, glass: Bool = false, gap: Float = 0.45) -> Bool {
        guard p.reserve(-w / 2, w / 2, 0, d, gap: gap) else { return false }
        coffeeTableB(p, w, d, wood, glass)
        return true
    }

    private static func coffeeTableB(_ p: Placer, _ w: Float, _ d: Float, _ wood: Wood, _ glass: Bool) {
        let hw = w / 2
        let real: [(String, Int)] = glass ? [("modern_coffee_table_01", 1)] : [("CoffeeTable_01", 0), ("modern_coffee_table_01", 1)]
        if p.fitModel(real, -hw, hw, 0, d, grow: 1.25, minScale: 0.7, centred: true) != nil { return }
        if glass {
            legs4(p, -hw + 0.03, hw - 0.03, 0.03, d - 0.03, 0.4, 0.04, .steel, 11)
            p.box(-hw, hw, 0, d, 0.38, 0.4, .steel, tint: 11)
            p.box(-hw + 0.02, hw - 0.02, 0.02, d - 0.02, 0.4, 0.44, .linen, tint: teal)
            p.box(-hw + 0.06, hw - 0.06, 0.06, d - 0.06, 0.12, 0.14, .steel, tint: 11)
        } else {
            legs4(p, -hw + 0.03, hw - 0.03, 0.03, d - 0.03, 0.4, 0.05, wood.mat, wood.tint)
            p.box(-hw + 0.06, hw - 0.06, 0.06, d - 0.06, 0.12, 0.15, wood.mat, tint: wood.front)
            p.box(-hw, hw, 0, d, 0.4, 0.45, wood.mat, tint: wood.tint)
        }
        p.box(-hw * 0.55, -hw * 0.1, d * 0.2, d * 0.62, 0.45, 0.48, .linen, tint: denim, solid: false)
        p.box(hw * 0.2, hw * 0.5, d * 0.3, d * 0.7, 0.45, 0.52, .plaster, tint: 10, solid: false, shape: .cylinder)
    }

    private static func sideTableB(_ p: Placer, _ wood: Wood, lamp: Bool) {
        if let top = p.fitModel([("side_table_01", 0)], 0, 0.5, 0, 0.5, grow: 1.1, minScale: 0.75, centred: true) {
            if lamp { deskLamp(p, 0.25, 0.3, top) }
            return
        }
        legs4(p, 0.02, 0.48, 0.02, 0.48, 0.5, 0.045, wood.mat, wood.tint)
        p.box(0.04, 0.46, 0.04, 0.46, 0.3, 0.33, wood.mat, tint: wood.front)
        p.box(-0.0, 0.5, 0, 0.5, 0.5, 0.55, wood.mat, tint: wood.tint)
        if lamp { lampB(p, 0.25, 0.25, 0.55) }
    }

    /// A little round-ish end table, 0.5 x 0.5, 0.55 high, with a table lamp when `lamp` (the footprint is u -0.25...0.25).
    @discardableResult
    static func sideTable(_ p: Placer, wood: Wood = .oak, lamp: Bool = true, gap: Float = 0.45) -> Bool {
        guard p.reserve(-0.25, 0.25, 0, 0.5, gap: gap) else { return false }
        sideTableB(p.moved(-0.25, 0), wood, lamp: lamp)
        return true
    }

    private static func nightstandB(_ p: Placer, _ wood: Wood, lamp: Bool) {
        if let top = p.fitModel([("ClassicNightstand_01", 0)], -0.235, 0.235, 0, 0.44, grow: 1.1, minScale: 0.7) {
            if lamp { deskLamp(p, 0.04, 0.16, top) }
            return
        }
        p.box(-0.21, 0.21, 0.02, 0.38, 0, 0.07, wood.mat, tint: wood.tint)
        p.box(-0.22, 0.22, 0, 0.4, 0.07, 0.52, wood.mat, tint: wood.tint)
        p.box(-0.235, 0.235, 0, 0.42, 0.52, 0.55, wood.mat, tint: wood.tint)
        fronts(p, -0.2, 0.2, 0.4, 0.1, 0.5, rows: 2, cols: 1, wood)
        if lamp { lampB(p, 0, 0.2, 0.55) }
    }

    /// A bedside cabinet, 0.47 x 0.42, 0.55 high, two drawers, with a lamp when `lamp`.
    @discardableResult
    static func nightstand(_ p: Placer, wood: Wood = .oak, lamp: Bool = true, gap: Float = 0.45) -> Bool {
        guard p.reserve(-0.235, 0.235, 0, 0.44, gap: gap) else { return false }
        nightstandB(p, wood, lamp: lamp)
        return true
    }

    private static func consoleB(_ p: Placer, _ w: Float, _ wood: Wood, mirror: Bool) {
        let hw = w / 2
        legs4(p, -hw + 0.02, hw - 0.02, 0.02, 0.28, 0.78, 0.045, wood.mat, wood.tint)
        p.box(-hw, hw, 0, 0.3, 0.78, 0.82, wood.mat, tint: wood.tint)
        p.box(-hw + 0.05, hw - 0.05, 0.05, 0.27, 0.2, 0.23, wood.mat, tint: wood.front)
        p.box(-0.06, 0.06, 0.1, 0.2, 0.82, 1.0, .plaster, tint: 10, solid: false, shape: .cylinder)
        p.box(hw * 0.4, hw * 0.4 + 0.3, 0.06, 0.24, 0.82, 0.86, .linen, tint: sage, solid: false)
        if mirror { wallArtB(p, w * 0.7, 0.9, 1.15, .mirror, 0) }
    }

    /// A hall table 0.3 deep and 0.82 high with a vase; `mirror` hangs a mirror over it (1.15...2.05 m, thin, not solid).
    @discardableResult
    static func consoleTable(_ p: Placer, width w: Float = 1.1, wood: Wood = .walnut, mirror: Bool = true, gap: Float = 0.45) -> Bool {
        guard p.reserve(-w / 2, w / 2, 0, 0.3, gap: gap) else { return false }
        consoleB(p, w, wood, mirror: mirror)
        return true
    }

    // MARK: - Media

    private static func tvStandB(_ p: Placer, _ w: Float, _ wood: Wood, tv: Bool) {
        let hw = w / 2
        if let top = p.fitModel([("modern_wooden_cabinet", 0)], -hw, hw, 0, 0.46, squash: true) {
            if tv { tvB(p, 0, 0.12, top, Swift.min(1.2, w - 0.2)) }
            return
        }
        legs4(p, -hw + 0.03, hw - 0.03, 0.03, 0.42, 0.12, 0.05, wood.mat, wood.tint)
        p.box(-hw, hw, 0, 0.45, 0.12, 0.5, wood.mat, tint: wood.tint)
        p.box(-hw - 0.01, hw + 0.01, 0, 0.46, 0.5, 0.53, wood.mat, tint: wood.tint)
        let third = w / 3
        fronts(p, -hw + 0.03, -hw + third - 0.01, 0.45, 0.15, 0.48, rows: 1, cols: 1, wood)
        fronts(p, hw - third + 0.01, hw - 0.03, 0.45, 0.15, 0.48, rows: 1, cols: 1, wood)
        p.box(-third / 2, third / 2, 0.44, 0.452, 0.16, 0.47, .metal, tint: 11)
        if tv { tvB(p, 0, 0.12, 0.53, Swift.min(1.2, w - 0.2)) }
    }

    /// A low media cabinet 0.45 deep and 0.53 high; with `tv` a flat screen on top (1.1 m high overall).
    @discardableResult
    static func tvStand(_ p: Placer, width w: Float = 1.5, wood: Wood = .walnut, tv: Bool = true, gap: Float = 0.45) -> Bool {
        guard p.reserve(-w / 2, w / 2, 0, 0.46, gap: gap) else { return false }
        tvStandB(p, w, wood, tv: tv)
        return true
    }

    private static func entertainmentB(_ p: Placer, _ w: Float, _ wood: Wood) {
        let hw = w / 2, t: Float = 0.03, d: Float = 0.45
        // Two towers and the media bay between them.
        p.box(-hw, hw, 0, d, 0, 0.08, wood.mat, tint: wood.tint)
        p.box(-hw, -hw + t, 0, d, 0.08, 2.0, wood.mat, tint: wood.tint)
        p.box(hw - t, hw, 0, d, 0.08, 2.0, wood.mat, tint: wood.tint)
        p.box(-hw, hw, 0, d, 1.97, 2.0, wood.mat, tint: wood.tint)
        p.box(-hw + t, hw - t, 0, 0.02, 0.08, 1.97, wood.mat, tint: wood.tint)
        let tower: Float = Swift.min(0.75, w * 0.3)
        // Lower cabinets in the towers, shelves with objects above.
        fronts(p, -hw + t, -hw + tower, d, 0.1, 0.95, rows: 1, cols: 1, wood, vertical: true)
        fronts(p, hw - tower, hw - t, d, 0.1, 0.95, rows: 1, cols: 1, wood, vertical: true)
        for y: Float in [0.95, 1.35, 1.7] {
            p.box(-hw + t, -hw + tower, 0, d - 0.03, y, y + 0.025, wood.mat, tint: wood.tint)
            p.box(hw - tower, hw - t, 0, d - 0.03, y, y + 0.025, wood.mat, tint: wood.tint)
        }
        for k in 0..<2 {
            let su = k == 0 ? -hw + t + 0.06 : hw - tower + 0.06
            for (j, y) in [Float(0.975), 1.375, 1.725].enumerated() {
                let hh = 0.14 + 0.1 * Float(hash(k * 3 + j, 5) % 3)
                p.b.goods[p.box(su, su + 0.4, 0.06, 0.3, y, Swift.min(y + hh, y + 0.3), .linen, tint: bookTints[(hash(k + j, 2)) % bookTints.count], solid: false)] = 2
            }
        }
        // The media bay: a low shelf, the TV, a high shelf.
        p.box(-hw + tower, hw - tower, 0, d - 0.04, 0.5, 0.53, wood.mat, tint: wood.tint)
        p.box(-hw + tower + 0.05, hw - tower - 0.05, 0.02, 0.4, 0.1, 0.5, .metal, tint: 11)
        p.box(-hw + tower, hw - tower, 0, d - 0.03, 1.72, 1.75, wood.mat, tint: wood.tint)
        let bay = w - 2 * tower
        tvB(p, 0, 0.1, 0.53, Swift.min(bay - 0.1, 1.15))
    }

    /// A wall unit 0.45 deep and 2.0 m tall: towers of cabinets and shelves either side of a TV bay. Wide: 2.2 to 3.2 m.
    @discardableResult
    static func entertainmentCenter(_ p: Placer, width w: Float = 2.6, wood: Wood = .walnut, gap: Float = 0.45) -> Bool {
        let ww = Swift.max(2.2, Swift.min(3.2, w))
        guard p.reserve(-ww / 2, ww / 2, 0, 0.47, gap: gap) else { return false }
        entertainmentB(p, ww, wood)
        return true
    }

    // MARK: - Storage

    private static func bookshelfB(_ p: Placer, _ w: Float, _ h: Float, _ wood: Wood, books: Bool, seed: Int) {
        let hw = w / 2, d: Float = 0.32, t: Float = 0.03
        if h > 1.5, p.fitModel([("wooden_bookshelf_worn", 0)], -hw, hw, 0, 0.34, height: h + 0.1, squash: true) != nil { return }
        p.box(-hw, -hw + t, 0, d, 0, h, wood.mat, tint: wood.tint)
        p.box(hw - t, hw, 0, d, 0, h, wood.mat, tint: wood.tint)
        p.box(-hw + t, hw - t, 0, 0.02, 0, h, wood.mat, tint: wood.front)
        p.box(-hw - 0.01, hw + 0.01, 0, d + 0.01, h - 0.03, h, wood.mat, tint: wood.tint)
        let n = Swift.max(2, Int((h - 0.1) / 0.36))
        let pitch = (h - 0.11) / Float(n)
        for k in 0..<n {
            let y = 0.08 + pitch * Float(k)
            p.box(-hw + t, hw - t, 0.02, d - 0.01, y, y + 0.025, wood.mat, tint: wood.tint)
            guard books && !homeLean else { continue }
            let avail = pitch - 0.05
            var x = -hw + t + 0.02
            var i = 0
            while x < hw - t - 0.12 {
                let r = hash(seed &+ k * 17, i)
                let cw = 0.15 + 0.02 * Float(r % 9)
                let bh = Swift.min(avail - 0.02, 0.18 + 0.02 * Float((r >> 4) % 7))
                let x1 = Swift.min(x + cw, hw - t - 0.02)
                if (r >> 8) % 7 != 0 {
                    p.b.goods[p.box(x, x1, 0.04, 0.26, y + 0.025, y + 0.025 + bh, .linen, tint: bookTints[(r >> 12) % bookTints.count], solid: false)] = 2
                }
                x = x1 + 0.01 + (((r >> 16) % 4 == 0) ? 0.12 : 0)
                i += 1
            }
        }
    }

    /// A bookcase 0.34 deep with shelves of books: `width` 0.6...1.5, `height` 0.9 (low) to 2.1 (a wall of books).
    @discardableResult
    static func bookshelf(_ p: Placer, width w: Float = 0.9, height h: Float = 1.9, wood: Wood = .oak, books: Bool = true, gap: Float = 0.45) -> Bool {
        guard p.reserve(-w / 2 - 0.01, w / 2 + 0.01, 0, 0.34, gap: gap) else { return false }
        bookshelfB(p, w, h, wood, books: books, seed: Int(p.origin.x * 3 + p.origin.z * 7))
        return true
    }

    private static func wardrobeB(_ p: Placer, _ w: Float, _ wood: Wood, mirror: Bool) {
        let hw = w / 2
        p.box(-hw + 0.04, hw - 0.04, 0.03, 0.55, 0, 0.08, wood.mat, tint: wood.tint)
        p.box(-hw, hw, 0, 0.58, 0.08, 1.98, wood.mat, tint: wood.tint)
        p.box(-hw - 0.015, hw + 0.015, 0, 0.62, 1.98, 2.04, wood.mat, tint: wood.tint)
        let cols = w > 1.45 ? 3 : 2
        fronts(p, -hw + 0.02, hw - 0.02, 0.58, 0.1, 1.96, rows: 1, cols: cols, wood, vertical: true)
        if mirror {
            let mw = (w - 0.04) / Float(cols)
            p.box(hw - 0.02 - mw + 0.06, hw - 0.08, 0.598, 0.606, 0.25, 1.8, .linen, tint: mirrorTint)
        }
    }

    /// A wardrobe 0.6 deep and 2.0 m high (2.04 with the cornice): 2 or 3 doors; `mirror` puts a mirror on the last door.
    @discardableResult
    static func wardrobe(_ p: Placer, width w: Float = 1.2, wood: Wood = .oak, mirror: Bool = false, gap: Float = 0.45) -> Bool {
        guard p.reserve(-w / 2 - 0.015, w / 2 + 0.015, 0, 0.62, gap: gap) else { return false }
        wardrobeB(p, w, wood, mirror: mirror)
        return true
    }

    private static func dresserB(_ p: Placer, _ w: Float, _ wood: Wood, mirror: Bool) {
        let hw = w / 2
        legs4(p, -hw + 0.03, hw - 0.03, 0.03, 0.45, 0.1, 0.055, wood.mat, wood.tint)
        p.box(-hw, hw, 0, 0.48, 0.1, 0.82, wood.mat, tint: wood.tint)
        p.box(-hw - 0.012, hw + 0.012, 0, 0.5, 0.82, 0.86, wood.mat, tint: wood.tint)
        fronts(p, -hw + 0.02, hw - 0.02, 0.48, 0.12, 0.8, rows: 3, cols: w > 1.0 ? 2 : 1, wood)
        if mirror { wallArtB(p, w * 0.62, 0.95, 1.0, .mirror, 0) }
        else {
            p.box(-hw * 0.7, -hw * 0.3, 0.1, 0.3, 0.86, 1.08, .plaster, tint: 10, solid: false, shape: .cylinder)
            lampB(p, hw * 0.6, 0.2, 0.86)
        }
    }

    /// A chest of drawers 0.5 deep and 0.86 high, three rows of drawers; `mirror` hangs a mirror over it (to 1.95 m, thin, not solid).
    @discardableResult
    static func dresser(_ p: Placer, width w: Float = 1.3, wood: Wood = .oak, mirror: Bool = true, gap: Float = 0.45) -> Bool {
        guard p.reserve(-w / 2 - 0.012, w / 2 + 0.012, 0, 0.5, gap: gap) else { return false }
        dresserB(p, w, wood, mirror: mirror)
        return true
    }

    private static func tallboyB(_ p: Placer, _ wood: Wood) {
        if p.fitModel([("drawer_cabinet", 0)], -0.412, 0.412, 0, 0.46, height: 1.5, minScale: 0.7) != nil { return }
        legs4(p, -0.36, 0.36, 0.03, 0.38, 0.08, 0.05, wood.mat, wood.tint)
        p.box(-0.4, 0.4, 0, 0.44, 0.08, 1.22, wood.mat, tint: wood.tint)
        p.box(-0.412, 0.412, 0, 0.46, 1.22, 1.26, wood.mat, tint: wood.tint)
        fronts(p, -0.38, 0.38, 0.44, 0.1, 1.2, rows: 5, cols: 1, wood)
    }

    /// A tall narrow chest of drawers: 0.82 x 0.46, 1.26 m high (chest-high cover), five drawers.
    @discardableResult
    static func tallboy(_ p: Placer, wood: Wood = .walnut, gap: Float = 0.45) -> Bool {
        guard p.reserve(-0.412, 0.412, 0, 0.46, gap: gap) else { return false }
        tallboyB(p, wood)
        return true
    }

    private static func vanityB(_ p: Placer, _ wood: Wood, _ tint: UInt8) {
        legs4(p, -0.43, 0.43, 0.02, 0.43, 0.72, 0.05, wood.mat, wood.tint)
        p.box(-0.45, 0.45, 0, 0.46, 0.72, 0.76, wood.mat, tint: wood.tint)
        p.box(-0.4, 0.4, 0.02, 0.42, 0.62, 0.72, wood.mat, tint: wood.front)
        fronts(p, -0.3, 0.3, 0.42, 0.62, 0.72, rows: 1, cols: 1, wood)
        wallArtB(p, 0.7, 0.85, 0.95, .mirror, 0)
        p.box(-0.3, -0.12, 0.1, 0.22, 0.76, 0.84, .plaster, tint: 10, solid: false, shape: .cylinder)
        // The stool pulled out.
        legs4(p, -0.2, 0.2, 0.6, 1.0, 0.4, 0.04, wood.mat, wood.tint)
        p.box(-0.22, 0.22, 0.58, 1.02, 0.4, 0.47, .linen, tint: tint, shape: .cylinder)
    }

    /// A dressing table with a wall mirror and a stool: 0.9 wide, 1.05 deep, table 0.76 high, stool 0.47.
    @discardableResult
    static func vanity(_ p: Placer, wood: Wood = .painted, tint: UInt8 = blush, gap: Float = 0.45) -> Bool {
        guard p.reserve(-0.45, 0.45, 0, 1.05, gap: gap) else { return false }
        vanityB(p, wood, tint)
        return true
    }

    private static func hallTreeB(_ p: Placer, _ wood: Wood, _ tint: UInt8) {
        legs4(p, -0.4, 0.4, 0.02, 0.33, 0.18, 0.05, wood.mat, wood.tint)
        p.box(-0.4, 0.4, 0, 0.35, 0.18, 0.2, wood.mat, tint: wood.tint)
        p.box(-0.36, 0.36, 0.03, 0.31, 0.2, 0.42, wood.mat, tint: wood.front)
        p.box(-0.4, 0.4, 0, 0.36, 0.42, 0.48, .linen, tint: tint)
        p.box(-0.4, 0.4, 0, 0.04, 0.48, 1.85, wood.mat, tint: wood.tint)
        p.box(-0.42, 0.42, 0, 0.1, 1.85, 1.9, wood.mat, tint: wood.tint)
        p.box(-0.38, 0.38, 0.04, 0.12, 1.55, 1.6, .steel, tint: 7)
        // Coats and a bag on the hooks.
        p.box(-0.32, -0.12, 0.05, 0.16, 0.85, 1.55, .linen, tint: forest)
        p.box(0.02, 0.2, 0.05, 0.15, 0.95, 1.55, .linen, tint: rust)
        p.box(0.26, 0.38, 0.05, 0.2, 1.05, 1.5, .linen, tint: leather)
    }

    /// An entry bench with a coat rack: 0.84 wide, 0.36 deep, 1.9 high, coats hung on it.
    @discardableResult
    static func hallTree(_ p: Placer, wood: Wood = .walnut, tint: UInt8 = charcoal, gap: Float = 0.45) -> Bool {
        guard p.reserve(-0.42, 0.42, 0, 0.38, gap: gap) else { return false }
        hallTreeB(p, wood, tint)
        return true
    }

    // MARK: - Beds

    enum BedSize: CaseIterable {
        case single, double, queen, king
        var width: Float { [0.95, 1.4, 1.6, 1.9][BedSize.allCases.firstIndex(of: self)!] }
        var length: Float { [2.0, 2.0, 2.1, 2.15][BedSize.allCases.firstIndex(of: self)!] }
    }

    /// Footprint of a bed: width across (u) and depth (v), head at v = 0.
    static func bedFootprint(_ size: BedSize) -> (w: Float, d: Float) { (size.width + 0.16, size.length + 0.14) }

    private static func bedB(_ p: Placer, _ size: BedSize, _ blanket: UInt8, _ wood: Wood) {
        let (w, D) = bedFootprint(size)
        let hw = w / 2
        // A single: the scanned day bed, its long side along the room.
        if size == .single, p.fitModel([("vintage_day_bed", 1)], -hw, hw, 0, D, grow: 1.08, centred: true) != nil { return }
        legs4(p, -hw, hw, 0, D, 0.12, 0.07, wood.mat, wood.tint)
        p.box(-hw, hw, 0.07, D - 0.05, 0.12, 0.28, wood.mat, tint: wood.tint)
        p.box(-hw + 0.07, hw - 0.07, 0.08, D - 0.06, 0.28, 0.52, .linen, tint: 0)
        p.box(-hw + 0.05, hw - 0.05, 0.62, D - 0.045, 0.5, 0.57, .linen, tint: blanket)
        p.box(-hw + 0.05, hw - 0.05, 0.62, 0.78, 0.57, 0.585, .linen, tint: 0)
        let pw: Float = size == .single ? 0.55 : 0.62
        if size == .single {
            p.box(-pw / 2, pw / 2, 0.12, 0.5, 0.52, 0.65, .linen, tint: 7)
        } else {
            let gapU: Float = 0.05
            p.box(-pw - gapU / 2, -gapU / 2, 0.12, 0.5, 0.52, 0.65, .linen, tint: 7)
            p.box(gapU / 2, pw + gapU / 2, 0.12, 0.5, 0.52, 0.65, .linen, tint: 7)
        }
        // Headboard: wood frame with an upholstered panel; footboard.
        p.box(-hw, hw, 0, 0.07, 0.12, 1.0, wood.mat, tint: wood.tint)
        p.box(-hw + 0.08, hw - 0.08, 0.07, 0.11, 0.55, 0.94, .linen, tint: blanket)
        p.box(-hw, hw, D - 0.05, D, 0.12, 0.46, wood.mat, tint: wood.tint)
    }

    /// A bed with headboard, mattress, pillows and a blanket. Head at v = 0; width 1.11 / 1.56 / 1.76 / 2.06 m, depth 2.14 to 2.29;
    /// mattress 0.52, headboard 1.0 m.
    @discardableResult
    static func bed(_ p: Placer, size: BedSize = .queen, blanket: UInt8 = navy, wood: Wood = .oak, gap: Float = 0.45) -> Bool {
        let (w, d) = bedFootprint(size)
        guard p.reserve(-w / 2, w / 2, 0, d, gap: gap) else { return false }
        bedB(p, size, blanket, wood)
        return true
    }

    private static func bunkB(_ p: Placer, _ blanket: UInt8, _ wood: Wood) {
        let hw: Float = 0.52, D: Float = 2.1
        for (u, v) in [(-hw, Float(0)), (hw - 0.07, 0), (-hw, D - 0.07), (hw - 0.07, D - 0.07)] {
            p.box(u, u + 0.07, v, v + 0.07, 0, 1.78, wood.mat, tint: wood.tint)
        }
        for (y, rail) in [(Float(0.28), false), (1.1, true)] {
            p.box(-hw, hw, 0.07, D - 0.07, y, y + 0.06, wood.mat, tint: wood.tint)
            p.box(-hw + 0.06, hw - 0.06, 0.1, D - 0.1, y + 0.06, y + 0.2, .linen, tint: 0)
            p.box(-hw + 0.05, hw - 0.05, 0.7, D - 0.1, y + 0.2, y + 0.24, .linen, tint: blanket)
            p.box(-0.26, 0.26, 0.12, 0.5, y + 0.2, y + 0.3, .linen, tint: 7)
            if rail {
                p.box(-hw, -hw + 0.03, 0.07, D - 0.07, y + 0.26, y + 0.6, wood.mat, tint: wood.front)
                p.box(hw - 0.03, hw, 0.07, 0.9, y + 0.26, y + 0.6, wood.mat, tint: wood.front)
                p.box(hw - 0.03, hw, 1.4, D - 0.07, y + 0.26, y + 0.6, wood.mat, tint: wood.front)
            }
        }
        p.box(-hw, hw, 0, 0.05, 0.28, 1.5, wood.mat, tint: wood.front)
        // Ladder at the foot, on the open end.
        p.box(0.12, 0.17, D, D + 0.04, 0.0, 1.45, wood.mat, tint: wood.tint)
        p.box(0.4, 0.45, D, D + 0.04, 0.0, 1.45, wood.mat, tint: wood.tint)
        for y: Float in [0.3, 0.6, 0.9, 1.2] { p.box(0.17, 0.4, D, D + 0.04, y, y + 0.04, wood.mat, tint: wood.tint) }
    }

    /// A bunk bed 1.04 wide, 2.14 deep (head at v = 0), 1.78 m high with rails and a ladder; sleeps two. Tall, see-through cover.
    @discardableResult
    static func bunkBed(_ p: Placer, blanket: UInt8 = forest, wood: Wood = .walnut, gap: Float = 0.45) -> Bool {
        guard p.reserve(-0.52, 0.52, 0, 2.15, gap: gap) else { return false }
        bunkB(p, blanket, wood)
        return true
    }

    private static func cribB(_ p: Placer, _ wood: Wood, _ tint: UInt8) {
        let hw: Float = 0.36, D: Float = 1.3
        for (u, v) in [(-hw, Float(0)), (hw - 0.05, 0), (-hw, D - 0.05), (hw - 0.05, D - 0.05)] {
            p.box(u, u + 0.05, v, v + 0.05, 0, 1.0, wood.mat, tint: wood.tint)
        }
        p.box(-hw + 0.04, hw - 0.04, 0.05, D - 0.05, 0.3, 0.34, wood.mat, tint: wood.tint)
        p.box(-hw + 0.05, hw - 0.05, 0.06, D - 0.06, 0.34, 0.42, .linen, tint: 0)
        p.box(-hw + 0.05, hw - 0.05, 0.5, D - 0.06, 0.42, 0.46, .linen, tint: tint)
        for side in 0..<2 {
            let u = side == 0 ? -hw + 0.01 : hw - 0.04
            p.box(u, u + 0.03, 0.05, D - 0.05, 0.88, 0.93, wood.mat, tint: wood.tint)
            p.box(u, u + 0.03, 0.05, D - 0.05, 0.36, 0.4, wood.mat, tint: wood.tint)
            var v: Float = 0.12
            while v < D - 0.1 { p.box(u, u + 0.03, v, v + 0.025, 0.4, 0.88, wood.mat, tint: wood.front); v += 0.1 }
        }
        p.box(-hw, hw, 0, 0.05, 0.3, 1.05, wood.mat, tint: wood.tint)
        p.box(-hw, hw, D - 0.05, D, 0.3, 0.8, wood.mat, tint: wood.tint)
    }

    /// A baby's crib 0.72 x 1.3, 1.0 m high, slatted sides, head board at the back.
    @discardableResult
    static func crib(_ p: Placer, wood: Wood = .painted, blanket: UInt8 = mustard, gap: Float = 0.45) -> Bool {
        guard p.reserve(-0.36, 0.36, 0, 1.3, gap: gap) else { return false }
        cribB(p, wood, blanket)
        return true
    }

    // MARK: - Rugs, lamps, plants, art

    enum RugStyle { case plain, border, stripes, round }

    /// Whether a flat thing fits: inside the room and clear of stairs, doors and loot, but allowed to lie under furniture.
    private static func looseFits(_ p: Placer, _ u0: Float, _ u1: Float, _ v0: Float, _ v1: Float) -> Bool {
        guard let ra = p.area as? RoomArea else { return p.fits(u0, u1, v0, v1) }
        let r = p.rect(u0, u1, v0, v1)
        guard r.x0 >= ra.bounds.x0 - 0.001, r.x1 <= ra.bounds.x1 + 0.001, r.z0 >= ra.bounds.z0 - 0.001, r.z1 <= ra.bounds.z1 + 0.001 else { return false }
        return !ra.keep.contains { $0.overlaps(r) }
    }

    private static func rugB(_ p: Placer, _ w: Float, _ d: Float, _ style: RugStyle, _ tint: UInt8, _ accent: UInt8) {
        let f: UInt8 = CityBox.detail | CityBox.interior
        let hw = w / 2
        func b(_ u0: Float, _ u1: Float, _ v0: Float, _ v1: Float, _ y0: Float, _ y1: Float, _ t: UInt8, _ shape: CityShape = .box) {
            p.box(u0, u1, v0, v1, y0, y1, .linen, tint: t, solid: false, flags: f | (p.interior ? 0 : CityBox.small), shape: shape)
        }
        switch style {
        case .plain:
            b(-hw, hw, 0, d, 0.003, 0.016, tint)
        case .border:
            b(-hw, hw, 0, d, 0.003, 0.016, tint)
            b(-hw + 0.14, hw - 0.14, 0.14, d - 0.14, 0.016, 0.022, accent)
            b(-hw + 0.3, hw - 0.3, 0.3, d - 0.3, 0.022, 0.027, tint)
        case .stripes:
            b(-hw, hw, 0, d, 0.003, 0.016, tint)
            let n = Swift.max(3, Int(w / 0.3) | 1)
            let sw = w / Float(n)
            var i = 1
            while i < n { b(-hw + Float(i) * sw, -hw + Float(i + 1) * sw, 0, d, 0.016, 0.022, accent); i += 2 }
        case .round:
            let r = Swift.min(w, d)
            b(-r / 2, r / 2, (d - r) / 2, (d + r) / 2, 0.003, 0.016, tint, .cylinder)
            b(-r / 2 + 0.15, r / 2 - 0.15, (d - r) / 2 + 0.15, (d + r) / 2 - 0.15, 0.016, 0.022, accent, .cylinder)
        }
    }

    /// A flat rug (1.4 cm thick, not solid), `width` across and `depth` forward. Needs no gap: it may lie under furniture placed
    /// before or after it, but is refused over stairs, doors and loot and outside the room. Returns false if it doesn't fit.
    @discardableResult
    static func rug(_ p: Placer, width w: Float = 2.4, depth d: Float = 1.7, style: RugStyle = .border, tint: UInt8 = blush, accent: UInt8 = navy) -> Bool {
        guard looseFits(p, -w / 2, w / 2, 0, d) else { return false }
        rugB(p, w, d, style, tint, accent)
        return true
    }

    private static func floorLampB(_ p: Placer, arc: Bool, _ tint: UInt8) {
        if arc {
            p.box(-0.18, 0.18, 0.04, 0.4, 0, 0.06, .dressed, tint: 7)
            p.box(-0.015, 0.015, 0.2, 0.23, 0.06, 1.9, .steel, tint: 7)
            p.beam(float3(0, 1.9, 0.215), float3(0, 2.0, 0.55), radius: 0.02, .steel, tint: 7)
            p.beam(float3(0, 2.0, 0.55), float3(0, 1.85, 0.9), radius: 0.02, .steel, tint: 7)
            p.box(-0.2, 0.2, 0.7, 1.1, 1.55, 1.85, .linen, tint: tint, solid: false, shape: .cylinder)
        } else {
            p.box(-0.17, 0.17, 0.03, 0.37, 0, 0.04, .metal, tint: 7, shape: .cylinder)
            p.box(-0.015, 0.015, 0.185, 0.215, 0.04, 1.5, .steel, tint: 7)
            p.box(-0.22, 0.22, 0, 0.42, 1.42, 1.75, .linen, tint: tint, solid: false, shape: .cylinder)
        }
    }

    /// A floor lamp with a warm shade (1.75 m). `arc` is the curved kind that reaches 1.1 m out over a seat (v up to 1.1).
    @discardableResult
    static func floorLamp(_ p: Placer, arc: Bool = false, shade: UInt8 = 3, gap: Float = 0.3) -> Bool {
        let d: Float = arc ? 1.1 : 0.42
        guard p.reserve(arc ? -0.2 : -0.22, arc ? 0.2 : 0.22, 0, d, gap: gap) else { return false }
        floorLampB(p, arc: arc, shade)
        return true
    }

    /// A table lamp (0.44 m) for the top of a surface at `y`. Reserves nothing: put it on something you have placed.
    static func tableLamp(_ p: Placer, y: Float = 0.55) { lampB(p, 0, 0, y) }

    private static func plantB(_ p: Placer, _ s: Float, _ pot: UInt8) {
        // Centred on u = 0, v = 0.
        p.box(-0.15 * s, 0.15 * s, -0.15 * s, 0.15 * s, 0, 0.32 * s, .plaster, tint: pot, shape: .cylinder)
        p.box(-0.18 * s, 0.18 * s, -0.18 * s, 0.18 * s, 0.32 * s, 0.36 * s, .plaster, tint: pot, shape: .cylinder)
        let top: Float = s > 1.1 ? 0.9 * s : 0.36 * s
        if s > 1.1 { p.box(-0.025 * s, 0.025 * s, -0.025 * s, 0.025 * s, 0.36 * s, top, .wood, tint: 7, solid: false) }
        p.box(-0.25 * s, 0.25 * s, -0.25 * s, 0.25 * s, top, top + 0.4 * s, .lawn, tint: 14, solid: false, shape: .dome)
        p.box(-0.18 * s, 0.18 * s, -0.18 * s, 0.18 * s, top + 0.28 * s, top + 0.6 * s, .lawn, tint: 2, solid: false, shape: .dome)
    }

    /// A potted plant: `size` 0.6 (desk) to 1.8 (floor palm); the pot is 0.3 across. The footprint is about 0.5 x 0.5 (times size).
    @discardableResult
    static func pottedPlant(_ p: Placer, size: Float = 1.0, pot: UInt8 = 10, gap: Float = 0.3) -> Bool {
        let s = Swift.max(0.6, Swift.min(1.8, size))
        let r = 0.25 * s + 0.02
        guard p.reserve(-r, r, 0, 2 * r, gap: gap) else { return false }
        plantB(p.moved(0, r), s, pot)
        return true
    }

    enum ArtStyle: CaseIterable { case landscape, abstract, poster, mirror }

    private static func wallArtB(_ p: Placer, _ w: Float, _ h: Float, _ y: Float, _ style: ArtStyle, _ seed: Int) {
        let hw = w / 2
        let frame: UInt8 = style == .mirror ? 6 : 11
        let m: CityMat = style == .mirror ? .metal : .wood
        p.box(-hw, hw, 0, 0.035, y, y + h, m, tint: frame, solid: false)
        let u0 = -hw + 0.04, u1 = hw - 0.04, y0 = y + 0.04, y1 = y + h - 0.04
        switch style {
        case .mirror:
            p.box(u0, u1, 0.035, 0.04, y0, y1, .linen, tint: mirrorTint, solid: false)
        case .landscape:
            p.box(u0, u1, 0.035, 0.04, y0, y1, .linen, tint: teal, solid: false)
            p.box(u0, u1, 0.04, 0.045, y0, y0 + (y1 - y0) * 0.4, .lawn, tint: 14, solid: false)
            p.box(u1 - 0.22 * (u1 - u0), u1 - 0.1 * (u1 - u0), 0.04, 0.045, y1 - 0.3 * (y1 - y0), y1 - 0.12 * (y1 - y0), .linen, tint: 33, solid: false, shape: .cylinder)
        case .abstract:
            let t1 = accents[seed % accents.count], t2 = accents[(seed / 7 + 3) % accents.count]
            p.box(u0, u1, 0.035, 0.04, y0, y1, .linen, tint: 0, solid: false)
            p.box(u0 + 0.05, u0 + (u1 - u0) * 0.55, 0.04, 0.045, y0 + 0.05, y1 - 0.05, .linen, tint: t1, solid: false)
            p.box(u0 + (u1 - u0) * 0.5, u1 - 0.06, 0.04, 0.045, y0 + 0.08, y0 + (y1 - y0) * 0.55, .linen, tint: t2, solid: false)
        case .poster:
            p.box(u0, u1, 0.035, 0.04, y0, y1, .linen, tint: accents[seed % accents.count], solid: false)
            p.box(u0 + 0.06, u1 - 0.06, 0.04, 0.045, y0 + (y1 - y0) * 0.35, y1 - 0.06, .linen, tint: 0, solid: false, shape: .dome)
        }
    }

    /// Framed art or a mirror flat on a wall: `width` x `height`, its bottom at `y` (default 1.3 m). Not solid and 4 cm deep.
    /// It checks the wall strip is free (no door, stairs or other furniture there) but reserves nothing.
    /// Check windows yourself if the wall has them.
    @discardableResult
    static func wallArt(_ p: Placer, width w: Float = 0.9, height h: Float = 0.7, y: Float = 1.3, style: ArtStyle = .landscape, seed: Int = 0) -> Bool {
        guard p.fits(-w / 2, w / 2, 0, 0.1) else { return false }
        wallArtB(p, w, h, y, style, seed)
        return true
    }

    // MARK: - Big characters

    private static func fireplaceB(_ p: Placer, _ w: Float, _ h: Float, _ brick: Bool) {
        let hw = w / 2, mat: CityMat = brick ? .brick : .dressed, tint: UInt8 = brick ? 7 : 0
        let open: Float = 0.5
        // Surround: two piers, the header, the dark firebox and the breast above.
        p.box(-hw, -open, 0, 0.36, 0.08, 1.0, mat, tint: tint)
        p.box(open, hw, 0, 0.36, 0.08, 1.0, mat, tint: tint)
        p.box(-hw, hw, 0, 0.36, 1.0, 1.1, mat, tint: tint)
        p.box(-open, open, 0, 0.04, 0.08, 1.0, .cinder, tint: 11)
        p.box(-open, open, 0.0, 0.3, 0.08, 0.14, .cinder, tint: 11)
        p.box(-0.3, 0.3, 0.04, 0.2, 0.14, 0.3, .iron, tint: 10, solid: false)
        p.box(-hw, hw, 0, 0.3, 1.1 + 0.07, h, mat, tint: tint)
        p.box(-hw - 0.1, hw + 0.1, 0, 0.5, 1.1, 1.17, .wood, tint: 7)
        // Hearth slab in front.
        p.box(-hw - 0.15, hw + 0.15, 0.36, 0.82, 0, 0.08, .dressed, tint: 7)
        p.box(-hw, hw, 0, 0.36, 0, 0.08, .dressed, tint: 7)
    }

    /// A fireplace with a brick chimney breast to `height`, mantel and hearth: 2.1 wide, 0.82 deep. Chest-high solid cover.
    @discardableResult
    static func fireplace(_ p: Placer, width w: Float = 1.8, height h: Float = 2.4, brick: Bool = true, gap: Float = 0.45) -> Bool {
        guard p.reserve(-w / 2 - 0.15, w / 2 + 0.15, 0, 0.82, gap: gap) else { return false }
        fireplaceB(p, w, Swift.max(1.6, h), brick)
        return true
    }

    private static func pianoB(_ p: Placer, _ wood: Wood) {
        let hw: Float = 0.75
        legs4(p, -hw + 0.02, hw - 0.02, 0.05, 0.6, 0.1, 0.07, wood.mat, wood.tint)
        p.box(-hw, hw, 0, 0.62, 0.1, 1.2, wood.mat, tint: wood.tint)
        p.box(-hw - 0.02, hw + 0.02, 0, 0.64, 1.2, 1.26, wood.mat, tint: wood.tint)
        // Keyboard shelf, keys, music desk.
        p.box(-hw + 0.04, hw - 0.04, 0.62, 0.76, 0.68, 0.74, wood.mat, tint: wood.tint)
        p.box(-hw + 0.08, hw - 0.08, 0.64, 0.75, 0.74, 0.77, .linen, tint: 7)
        var u = -hw + 0.12
        for k in 0..<10 {
            if k % 7 != 2 && k % 7 != 6 { p.box(u + 0.04, u + 0.07, 0.69, 0.75, 0.77, 0.795, .wood, tint: 11, solid: false) }
            u += 0.1
        }
        p.box(-hw + 0.1, hw - 0.1, 0.5, 0.52, 0.9, 1.05, .wood, tint: wood.front)
        p.box(-0.35, 0.35, 0.55, 0.64, 0.9, 0.9 + 0.02, .linen, tint: 0, solid: false)
        // Bench pulled out.
        legs4(p, -0.4, 0.4, 0.95, 1.3, 0.44, 0.05, wood.mat, wood.tint)
        p.box(-0.42, 0.42, 0.93, 1.32, 0.44, 0.5, .linen, tint: rust)
    }

    /// An upright piano with its bench pulled out: 1.54 wide, 1.34 deep, 1.26 m high (chest-high cover, solid).
    @discardableResult
    static func piano(_ p: Placer, wood: Wood = .ebony, gap: Float = 0.45) -> Bool {
        guard p.reserve(-0.77, 0.77, 0, 1.34, gap: gap) else { return false }
        pianoB(p, wood)
        return true
    }

    private static func aquariumB(_ p: Placer, _ wood: Wood) {
        let hw: Float = 0.6
        legs4(p, -hw, hw, 0, 0.42, 0.06, 0.06, wood.mat, wood.tint)
        p.box(-hw, hw, 0, 0.42, 0.06, 0.72, wood.mat, tint: wood.tint)
        fronts(p, -hw + 0.03, hw - 0.03, 0.42, 0.1, 0.7, rows: 1, cols: 2, wood, vertical: true)
        p.box(-hw - 0.01, hw + 0.01, 0, 0.43, 0.72, 0.76, wood.mat, tint: wood.tint)
        p.box(-hw + 0.02, hw - 0.02, 0.02, 0.4, 0.76, 1.26, .linen, tint: teal)
        p.box(-hw + 0.02, hw - 0.02, 0.02, 0.4, 0.76, 0.84, .dressed, tint: 12, solid: false)
        p.box(-0.3, -0.18, 0.1, 0.22, 0.84, 1.1, .lawn, tint: 14, solid: false)
        p.box(0.1, 0.3, 0.12, 0.26, 0.84, 0.95, .rock, tint: 6, solid: false)
        p.box(-hw, hw, 0, 0.42, 1.26, 1.3, .metal, tint: 11)
    }

    /// A fish tank on a cabinet: 1.2 wide, 0.43 deep, 1.3 m high, lit water and plants. Chest-high cover.
    @discardableResult
    static func aquarium(_ p: Placer, wood: Wood = .ebony, gap: Float = 0.45) -> Bool {
        guard p.reserve(-0.61, 0.61, 0, 0.43, gap: gap) else { return false }
        aquariumB(p, wood)
        return true
    }

    private static func screenB(_ p: Placer, panels n: Int, _ wood: Wood, _ tint: UInt8) {
        let pw: Float = 0.55
        let total = Float(n) * pw
        for i in 0..<n {
            let u0 = -total / 2 + Float(i) * pw
            let v: Float = i % 2 == 0 ? 0.0 : 0.16
            p.box(u0 + 0.01, u0 + pw - 0.01, v, v + 0.04, 0.05, 1.7, wood.mat, tint: wood.tint)
            p.box(u0 + 0.05, u0 + pw - 0.05, v + 0.04, v + 0.046, 0.16, 1.6, .linen, tint: tint)
            p.box(u0 + 0.05, u0 + pw - 0.05, v - 0.006, v, 0.16, 1.6, .linen, tint: tint)
            p.box(u0 + 0.02, u0 + 0.06, v, v + 0.04, 0, 0.05, wood.mat, tint: wood.tint)
            p.box(u0 + pw - 0.06, u0 + pw - 0.02, v, v + 0.04, 0, 0.05, wood.mat, tint: wood.tint)
            if i < n - 1 {
                p.box(u0 + pw - 0.03, u0 + pw + 0.03, 0.0, 0.2, 0.9, 0.94, wood.mat, tint: wood.tint)
            }
        }
    }

    /// A folding screen of 3 or 4 panels, each 0.55 wide, 1.7 m high, zig-zagging 0.2 m deep. Tall cover that blocks sight lines.
    @discardableResult
    static func roomDivider(_ p: Placer, panels: Int = 3, wood: Wood = .walnut, tint: UInt8 = sage, gap: Float = 0.45) -> Bool {
        let n = Swift.max(2, Swift.min(5, panels))
        let w = Float(n) * 0.55
        guard p.reserve(-w / 2, w / 2, -0.01, 0.22, gap: gap) else { return false }
        screenB(p, panels: n, wood, tint)
        return true
    }
}

// MARK: - Showcase

extension KitHome {
    static func showcase(_ g: DecorGallery) {
        showcasePieces(g)
        showcaseRooms(g)
    }

    private static func showcaseRooms(_ g: DecorGallery) {
        let ctx = g.context
        let sets: [(String, (DecorRoom, DecorContext, Bool) -> Void, (Float, Float), (Float, Float))] = [
            ("living room", furnishLivingRoom, (9, 7), (16, 11)),
            ("bedroom", furnishBedroom, (8, 6.5), (15, 10)),
            ("studio flat", furnishStudioFlat, (9, 7), (16, 11)),
            ("dormitory", furnishDormitory, (10, 8), (18, 14)),
            ("lounge", furnishLounge, (10, 8), (22, 15)),
            ("den", furnishDen, (9, 7), (16, 11)),
            ("entry hall", furnishEntry, (9, 2.4), (14, 2.8)),
            ("auto", furnishHome, (9, 7), (17, 11)),
        ]
        for (name, fn, small, large) in sets {
            fn(g.room("\(name) small", width: small.0, depth: small.1), ctx, false)
            fn(g.room("\(name) large", width: large.0, depth: large.1), ctx, false)
        }
    }

    private static func showcasePieces(_ g: DecorGallery) {
        func slot(_ name: String, _ w: Float, _ d: Float) -> Placer { g.slot(name, width: w, depth: d, indoor: true) }
        let tiny: Float = 0.02

        var p = slot("sofa 2 and 3 seats", 5.0, 1.8)
        sofa(p.moved(-1.3, 0), seats: 2, tint: navy, gap: tiny)
        sofa(p.moved(1.3, 0), seats: 3, tint: grey, accent: mustard, gap: tiny)

        p = slot("sofa 4 seats", 3.6, 1.8)
        sofa(p, seats: 4, tint: leather, accent: forest, gap: tiny)

        p = slot("sectional", 7.0, 2.2)
        sectional(p.moved(-1.7, 0), chaiseRight: true, tint: sage, gap: tiny)
        sectional(p.moved(1.7, 0), chaiseRight: false, tint: charcoal, accent: rust, gap: tiny)

        p = slot("armchairs", 4.0, 1.6)
        armchair(p.moved(-1.0, 0), tint: rust, gap: tiny)
        armchair(p.moved(1.0, 0), tint: navy, wing: true, gap: tiny)

        p = slot("ottomans and bean bags", 5.4, 1.6)
        ottoman(p.moved(-2.0, 0), tint: blush, gap: tiny)
        ottoman(p.moved(-0.8, 0), width: 0.5, depth: 0.5, tint: teal, gap: tiny)
        beanBag(p.moved(0.5, 0), tint: mustard, gap: tiny)
        beanBag(p.moved(1.8, 0), tint: forest, gap: tiny)

        p = slot("coffee tables", 4.0, 1.4)
        coffeeTable(p.moved(-1.0, 0), wood: .oak, gap: tiny)
        coffeeTable(p.moved(1.0, 0), wood: .ebony, glass: true, gap: tiny)

        p = slot("side tables and nightstands", 5.2, 1.4)
        sideTable(p.moved(-1.9, 0), wood: .walnut, gap: tiny)
        sideTable(p.moved(-1.0, 0), wood: .painted, lamp: false, gap: tiny)
        nightstand(p.moved(0.1, 0), wood: .oak, gap: tiny)
        nightstand(p.moved(1.0, 0), wood: .painted, lamp: false, gap: tiny)
        consoleTable(p.moved(2.0, 0), width: 0.9, gap: tiny)

        p = slot("tv stands", 5.2, 1.6)
        tvStand(p.moved(-1.5, 0), width: 1.5, wood: .walnut, gap: tiny)
        tvStand(p.moved(0.5, 0), width: 1.2, wood: .painted, tv: false, gap: tiny)

        p = slot("entertainment center", 3.8, 1.6)
        entertainmentCenter(p, width: 2.6, wood: .oak, gap: tiny)

        p = slot("bookshelves", 6.4, 1.6)
        bookshelf(p.moved(-2.6, 0), width: 0.9, height: 1.9, wood: .oak, gap: tiny)
        bookshelf(p.moved(-1.4, 0), width: 1.2, height: 2.1, wood: .walnut, gap: tiny)
        bookshelf(p.moved(-0.1, 0), width: 0.9, height: 1.2, wood: .painted, gap: tiny)
        bookshelf(p.moved(1.3, 0), width: 1.5, height: 0.9, wood: .ebony, gap: tiny)
        bookshelf(p.moved(2.5, 0), width: 0.6, height: 1.9, wood: .painted, gap: tiny)

        p = slot("wardrobes", 5.0, 1.6)
        wardrobe(p.moved(-1.4, 0), width: 1.2, wood: .oak, gap: tiny)
        wardrobe(p.moved(0.9, 0), width: 1.6, wood: .painted, mirror: true, gap: tiny)

        p = slot("dressers and tallboy", 6.4, 1.6)
        dresser(p.moved(-2.0, 0), width: 1.3, wood: .walnut, gap: tiny)
        dresser(p.moved(-0.4, 0), width: 1.0, wood: .painted, mirror: false, gap: tiny)
        dresser(p.moved(0.9, 0), width: 1.1, wood: .oak, mirror: false, gap: tiny)
        tallboy(p.moved(2.3, 0), wood: .oak, gap: tiny)

        p = slot("beds single and double", 5.6, 2.6)
        bed(p.moved(-1.5, 0), size: .single, blanket: teal, wood: .painted, gap: tiny)
        bed(p.moved(0.6, 0), size: .double, blanket: rust, wood: .oak, gap: tiny)

        p = slot("beds queen and king", 5.6, 2.6)
        bed(p.moved(-1.4, 0), size: .queen, blanket: navy, wood: .walnut, gap: tiny)
        bed(p.moved(1.2, 0), size: .king, blanket: sage, wood: .ebony, gap: tiny)

        p = slot("bunk bed and crib", 4.6, 2.6)
        bunkBed(p.moved(-1.2, 0), gap: tiny)
        crib(p.moved(1.0, 0), gap: tiny)

        p = slot("rugs", 8.6, 3.0)
        rug(p.moved(-3.4, 0.2, y: 0.02), width: 2.2, depth: 1.7, style: .border, tint: blush, accent: navy)
        rug(p.moved(-1.0, 0.2, y: 0.02), width: 2.0, depth: 1.4, style: .stripes, tint: cream, accent: rust)
        rug(p.moved(1.4, 0.2, y: 0.02), width: 2.0, depth: 2.0, style: .round, tint: sage, accent: mustard)
        rug(p.moved(3.4, 0.2, y: 0.02), width: 1.4, depth: 2.4, style: .plain, tint: plum)

        p = slot("floor lamps", 3.6, 1.6)
        floorLamp(p.moved(-0.9, 0), gap: tiny)
        floorLamp(p.moved(0.6, 0), arc: true, gap: tiny)

        p = slot("potted plants", 5.0, 1.6)
        pottedPlant(p.moved(-1.8, 0), size: 0.7, gap: tiny)
        pottedPlant(p.moved(-0.8, 0), size: 1.0, pot: 10, gap: tiny)
        pottedPlant(p.moved(0.4, 0), size: 1.6, gap: tiny)
        pottedPlant(p.moved(1.8, 0), size: 1.9, pot: 4, gap: tiny)

        p = slot("fireplace", 3.6, 1.6)
        fireplace(p, width: 1.8, gap: tiny)

        p = slot("piano", 3.2, 2.0)
        piano(p, gap: tiny)

        p = slot("vanity and hall tree", 4.4, 1.8)
        vanity(p.moved(-1.0, 0), gap: tiny)
        hallTree(p.moved(1.2, 0), gap: tiny)

        p = slot("aquarium and screen", 5.0, 1.6)
        aquarium(p.moved(-1.3, 0), gap: tiny)
        roomDivider(p.moved(1.4, 0.2), panels: 3, gap: tiny)

        p = slot("wall art", 5.0, 1.2)
        wallArt(p.moved(-1.9, 0), width: 0.9, height: 0.7, style: .landscape)
        wallArt(p.moved(-0.7, 0), width: 0.6, height: 0.8, style: .abstract, seed: 2)
        wallArt(p.moved(0.4, 0), width: 0.6, height: 0.8, style: .poster, seed: 4)
        wallArt(p.moved(1.6, 0), width: 0.7, height: 1.1, style: .mirror)
    }
}

// MARK: - Layout engine (private)

/// A wall of a zone, in the room's local frame: a0/a1 the short ends, b0/b1 the long sides.
private enum W: Int, CaseIterable {
    case a0, a1, b0, b1
    /// Whether the wall runs along a.
    var alongA: Bool { self == .b0 || self == .b1 }
    /// Direction into the room, local (a, b).
    var dir: (Float, Float) {
        switch self {
        case .a0: return (1, 0)
        case .a1: return (-1, 0)
        case .b0: return (0, 1)
        case .b1: return (0, -1)
        }
    }
    var opposite: W {
        switch self {
        case .a0: return .a1
        case .a1: return .a0
        case .b0: return .b1
        case .b1: return .b0
        }
    }
}

/// One thing in a run of furniture along a wall: its footprint, whether it is taller than a window sill (then `low` stands in
/// where a window is), and how to build it with its back at v = 0, centred on u = 0.
private struct HItem {
    var w: Float
    var d: Float
    var tall: Bool = false
    var build: (Placer) -> Void
    var low: ((Placer) -> Void)? = nil
}

private struct Style {
    var wood: KitHome.Wood
    var fab: UInt8
    var acc: UInt8
    var bed: UInt8
    var rug: UInt8
    var rugAcc: UInt8

    init(_ ctx: DecorContext) {
        wood = KitHome.woods[ctx.rng.int(KitHome.woods.count)]
        fab = KitHome.upholstery[ctx.rng.int(KitHome.upholstery.count)]
        var a = KitHome.accents[ctx.rng.int(KitHome.accents.count)]
        if a == fab { a = KitHome.accents[(ctx.rng.int(KitHome.accents.count - 1) + 1) % KitHome.accents.count] }
        acc = a
        bed = KitHome.accents[ctx.rng.int(KitHome.accents.count)]
        let rugs: [UInt8] = [KitHome.blush, KitHome.cream, KitHome.sand, KitHome.sage, KitHome.plum, KitHome.denim]
        rug = rugs[ctx.rng.int(rugs.count)]
        rugAcc = KitHome.accents[ctx.rng.int(KitHome.accents.count)]
    }
}

/// A rectangular zone of a room (the whole room, or a cell of a large one) with the walls that are real walls.
private final class Lay {
    let room: DecorRoom
    let ctx: DecorContext
    let z: DRect
    let real: [Bool]
    let windows: [WRect]
    let rect: DRect
    let alongX: Bool
    var covered: Float = 0

    init(room: DecorRoom, ctx: DecorContext, z: DRect, real: [Bool], windows: [WRect]) {
        self.room = room
        self.ctx = ctx
        self.z = z
        self.real = real
        self.windows = windows
        rect = room.rect
        alongX = room.record.alongX
    }

    var area: Float { z.width * z.depth }
    var width: Float { z.width }
    var depth: Float { z.depth }
    func length(_ w: W) -> Float { w.alongA ? z.width : z.depth }
    func across(_ w: W) -> Float { w.alongA ? z.depth : z.width }
    func isReal(_ w: W) -> Bool { real[w.rawValue] }
    func hasCapacity(_ frac: Float = 0.36) -> Bool { covered < (homeLean ? frac * 0.6 : frac) * area }

    func at(_ a: Float, _ b: Float, _ dir: (Float, Float)) -> Placer {
        let fa = (a - rect.a0) / rect.width, fb = (b - rect.b0) / rect.depth
        let wv = alongX ? float2(dir.0, dir.1) : float2(dir.1, dir.0)
        return ctx.placer(room, u: fa, v: fb, turn: Placer.turn(facing: wv))
    }

    func pt(_ w: W, _ s: Float) -> (Float, Float) {
        switch w {
        case .b0: return (z.a0 + s, z.b0)
        case .b1: return (z.a0 + s, z.b1)
        case .a0: return (z.a0, z.b0 + s)
        case .a1: return (z.a1, z.b0 + s)
        }
    }

    /// A placer against wall `w`, `s` metres along it, facing into the room.
    func wall(_ w: W, _ s: Float) -> Placer {
        let (a, b) = pt(w, s)
        return at(a, b, w.dir)
    }

    /// A placer `pd` metres in front of wall `w`, `s` along it, facing the wall.
    func facing(_ w: W, _ s: Float, _ pd: Float) -> Placer {
        let (a, b) = pt(w, s)
        let d = w.dir
        return at(a + d.0 * pd, b + d.1 * pd, (-d.0, -d.1))
    }

    func along(_ w: W, _ p: Placer) -> Float {
        let l = room.record.local(p.origin)
        return w.alongA ? l.x - z.a0 : l.y - z.b0
    }

    func local(_ r: WRect) -> DRect {
        let p0 = room.record.local(float3(r.x0, 0, r.z0)), p1 = room.record.local(float3(r.x1, 0, r.z1))
        return DRect(p0.x, p1.x, p0.y, p1.y)
    }

    func inZone(_ r: WRect, tol: Float = 0.02) -> Bool {
        let l = local(r)
        return l.a0 >= z.a0 - tol && l.a1 <= z.a1 + tol && l.b0 >= z.b0 - tol && l.b1 <= z.b1 + tol
    }

    func hitsWindow(_ r: WRect) -> Bool { windows.contains { $0.overlaps(r) } }

    func windowCount(_ w: W) -> Int {
        guard !windows.isEmpty else { return 0 }
        let strip: DRect
        switch w {
        case .b0: strip = DRect(z.a0, z.a1, z.b0, z.b0 + 0.9)
        case .b1: strip = DRect(z.a0, z.a1, z.b1 - 0.9, z.b1)
        case .a0: strip = DRect(z.a0, z.a0 + 0.9, z.b0, z.b1)
        case .a1: strip = DRect(z.a1 - 0.9, z.a1, z.b0, z.b1)
        }
        let wr = room.record.worldRect(strip)
        return windows.filter { $0.overlaps(wr) }.count
    }

    /// Metres of wall that have free floor beside them.
    func usable(_ w: W) -> Float {
        guard isReal(w) else { return 0 }
        let len = length(w)
        var free = 0
        var s: Float = 0.15
        while s < len {
            if wall(w, s).fits(-0.15, 0.15, 0, 0.5) { free += 1 }
            s += 0.3
        }
        return Float(free) * 0.3
    }

    /// Real walls with room for furniture, best first: long, free of doors, few windows.
    func ranked(minLen: Float) -> [W] {
        var scored: [(W, Float)] = []
        for w in W.allCases where isReal(w) {
            let u = usable(w)
            if u >= minLen { scored.append((w, u - 1.2 * Float(windowCount(w)) + ctx.rng.float() * 0.6)) }
        }
        return scored.sorted { $0.1 > $1.1 }.map { $0.0 }
    }

    /// Lays `items` side by side against wall `w`, the whole run reserved as one (little gap, so pieces touch). If it won't fit,
    /// takes pieces off the ends (never the `core` one) until it does. Tries the middle first (`t` of the way along, or at `fixed`
    /// metres) and then slides along. Returns the core piece's placer.
    @discardableResult
    func run(_ w: W, _ items: [HItem], core: Int = 0, prefer t: Float = 0.5, at fixed: Float? = nil, gap: Float = 0.15) -> Placer? {
        guard isReal(w), !items.isEmpty else { return nil }
        let len = length(w)
        var lo = 0, hi = items.count
        while true {
            var total: Float = 0, dmax: Float = 0
            for i in lo..<hi { total += items[i].w; dmax = Swift.max(dmax, items[i].d) }
            let s0 = total / 2 + 0.05, s1 = len - total / 2 - 0.05
            if s1 >= s0 && across(w) - dmax >= 0.75 {
                let pref = fixed ?? (s0 + (s1 - s0) * t)
                let steps = fixed != nil ? 3 : Int((s1 - s0) / 0.4) + 1
                for k in 0...steps {
                    for sign: Float in k == 0 ? [1] : [1, -1] {
                        let s = pref + sign * Float(k) * 0.4
                        if s < s0 - 0.001 || s > s1 + 0.001 { continue }
                        let p = wall(w, s)
                        if p.reserve(-total / 2, total / 2, 0, dmax, gap: gap) {
                            covered += total * dmax
                            var x = s - total / 2
                            var corePlacer = p
                            for i in lo..<hi {
                                let it = items[i]
                                let pi = wall(w, x + it.w / 2)
                                let r = pi.rect(-it.w / 2, it.w / 2, 0, it.d)
                                if it.tall && hitsWindow(r) { it.low?(pi) } else { it.build(pi) }
                                if i == core { corePlacer = pi }
                                x += it.w
                            }
                            return corePlacer
                        }
                    }
                }
            }
            let right = hi - 1 - core, left = core - lo
            if right >= left && right > 0 { hi -= 1 } else if left > 0 { lo += 1 } else { return nil }
        }
    }

    /// A free-standing group at placer `p`: needs `margin` of walking room all round (but none at the back with `back`: 0), inside this
    /// zone. Reserves it with a 0.7 m walking gap.
    func tryFree(_ p: Placer, _ u0: Float, _ u1: Float, _ v0: Float, _ v1: Float, margin m: Float = 0.6, back: Float? = nil, gap: Float = 0.7) -> Bool {
        let bm = back ?? m
        guard p.fits(u0 - m, u1 + m, v0 - bm, v1 + m) else { return false }
        guard inZone(p.rect(u0, u1, v0, v1)) else { return false }
        guard p.reserve(u0, u1, v0, v1, gap: gap) else { return false }
        covered += (u1 - u0) * (v1 - v0)
        return true
    }
}

extension KitHome {
    // MARK: Windows and zones

    /// The patches of floor in front of an outside wall's windows (a tall piece there would block a window).
    private static func windowZones(_ room: DecorRoom) -> [WRect] {
        let r = room.record
        guard r.id >= 0 else { return [] }
        let s = r.spec, style = s.facade.style
        guard style.ww > 0 else { return [] }
        let windowTop = Float(s.floors) * style.fh + 1.0
        guard style.floorHasWindows(room.floor.index, height: windowTop) else { return [] }
        let reach = CityBuilder.wall + 0.8
        var out: [WRect] = []
        let hwX = (s.x1 - s.x0) * 0.5, midX = (s.x0 + s.x1) * 0.5
        for c in style.windowCentres(halfWidth: hwX) {
            let x0 = midX + c - style.ww * 0.5 - 0.3, x1 = midX + c + style.ww * 0.5 + 0.3
            out.append(WRect(x0, x1, s.z0, s.z0 + reach))
            out.append(WRect(x0, x1, s.z1 - reach, s.z1))
        }
        let hwZ = (s.z1 - s.z0) * 0.5, midZ = (s.z0 + s.z1) * 0.5
        for c in style.windowCentres(halfWidth: hwZ) {
            let z0 = midZ + c - style.ww * 0.5 - 0.3, z1 = midZ + c + style.ww * 0.5 + 0.3
            out.append(WRect(s.x0, s.x0 + reach, z0, z1))
            out.append(WRect(s.x1 - reach, s.x1, z0, z1))
        }
        return out
    }

    /// The map keeps clear a patch in front of the middle of each door's wall, but a door shifted past the stairs can sit outside it:
    /// keep a lane in front of every real door of a ground floor room too, and a metre round each loot spot so it can be walked to.
    private static func keepDoorsClear(_ room: DecorRoom) {
        let area = room.area
        for p in room.floor.loot {
            let r = WRect(p.x - 1.1, p.x + 1.1, p.z - 1.1, p.z + 1.1)
            if !area.keep.contains(r) { area.keep.append(r) }
        }
        guard room.isGroundFloor else { return }
        let s = room.record.spec
        for d in room.record.doors {
            let r: WRect
            if abs(d.z - s.z0) < 0.05 { r = WRect(d.x - 1.4, d.x + 1.4, s.z0, s.z0 + 3.2) }
            else if abs(d.z - s.z1) < 0.05 { r = WRect(d.x - 1.4, d.x + 1.4, s.z1 - 3.2, s.z1) }
            else if abs(d.x - s.x0) < 0.05 { r = WRect(s.x0, s.x0 + 3.2, d.z - 1.4, d.z + 1.4) }
            else { r = WRect(s.x1 - 3.2, s.x1, d.z - 1.4, d.z + 1.4) }
            if !area.keep.contains(r) { area.keep.append(r) }
        }
    }

    /// Cuts a room into zones about `minCell`...`maxCell` metres each way. Walls on the room's edge are real; cuts are open.
    private static func zones(_ room: DecorRoom, _ ctx: DecorContext, minCell: Float, maxCell: Float, minSide: Float = 2.0) -> [Lay] {
        let r = room.rect
        guard r.width >= minSide, r.depth >= minSide else { return [] }
        let nA = Swift.max(1, Swift.min(Int(r.width / minCell), Int((r.width / maxCell).rounded(.up))))
        let nB = Swift.max(1, Swift.min(Int(r.depth / minCell), Int((r.depth / maxCell).rounded(.up))))
        keepDoorsClear(room)
        let windows = windowZones(room)
        var out: [Lay] = []
        for j in 0..<nB {
            for i in 0..<nA {
                let z = DRect(r.a0 + r.width * Float(i) / Float(nA), r.a0 + r.width * Float(i + 1) / Float(nA),
                              r.b0 + r.depth * Float(j) / Float(nB), r.b0 + r.depth * Float(j + 1) / Float(nB))
                out.append(Lay(room: room, ctx: ctx, z: z, real: [i == 0, i == nA - 1, j == 0, j == nB - 1], windows: windows))
            }
        }
        return out
    }

    // MARK: Items

    private static func shelfItem(_ w: Float, _ h: Float, _ st: Style, _ seed: Int) -> HItem {
        let wood = st.wood
        return HItem(w: w + 0.02, d: 0.34, tall: h > 1.05, build: { bookshelfB($0, w, h, wood, books: true, seed: seed) },
                     low: { bookshelfB($0, w, 0.95, wood, books: true, seed: seed) })
    }
    private static func tvItem(_ w: Float, _ st: Style) -> HItem {
        let wood = st.wood
        return HItem(w: w + 0.02, d: 0.46, build: { tvStandB($0, w, wood, tv: true) })
    }
    private static func entItem(_ w: Float, _ st: Style) -> HItem {
        let wood = st.wood
        return HItem(w: w, d: 0.47, tall: true, build: { entertainmentB($0, w, wood) }, low: { tvStandB($0, w - 0.4, wood, tv: true) })
    }
    private static func fireItem(_ w: Float, _ h: Float, _ brick: Bool) -> HItem {
        HItem(w: w + 0.3, d: 0.82, tall: true, build: { fireplaceB($0, w, h, brick) })
    }
    private static func wardrobeItem(_ w: Float, _ st: Style, mirror: Bool) -> HItem {
        let wood = st.wood
        return HItem(w: w + 0.03, d: 0.62, tall: true, build: { wardrobeB($0, w, wood, mirror: mirror) }, low: { dresserB($0, w, wood, mirror: false) })
    }
    private static func dresserItem(_ w: Float, _ st: Style, mirror: Bool) -> HItem {
        let wood = st.wood
        return HItem(w: w + 0.024, d: 0.5, tall: mirror, build: { dresserB($0, w, wood, mirror: mirror) }, low: { dresserB($0, w, wood, mirror: false) })
    }
    private static func tallboyItem(_ st: Style) -> HItem {
        let wood = st.wood
        return HItem(w: 0.83, d: 0.46, tall: true, build: { tallboyB($0, wood) }, low: { dresserB($0, 0.8, wood, mirror: false) })
    }
    private static func nightItem(_ st: Style) -> HItem {
        let wood = st.wood
        return HItem(w: 0.48, d: 0.44, build: { nightstandB($0, wood, lamp: true) })
    }
    private static func bedItem(_ size: BedSize, _ st: Style) -> HItem {
        let (w, d) = bedFootprint(size)
        let wood = st.wood, blanket = st.bed
        return HItem(w: w, d: d, build: { bedB($0, size, blanket, wood) })
    }
    private static func armchairItem(_ st: Style, wing: Bool) -> HItem {
        let fab = st.fab
        return HItem(w: 0.96, d: 0.9, tall: wing, build: { armchairB($0, fab, wing) }, low: { armchairB($0, fab, false) })
    }
    private static func sideItem(_ st: Style) -> HItem {
        let wood = st.wood
        return HItem(w: 0.5, d: 0.5, build: { sideTableB($0.moved(-0.25, 0), wood, lamp: true) })
    }
    private static func lampItem(_ arc: Bool) -> HItem {
        HItem(w: 0.44, d: 0.42, build: { floorLampB($0, arc: false, shadeTint) })
    }
    private static func plantItem(_ size: Float, _ pot: UInt8) -> HItem {
        let r = 0.25 * size + 0.02
        return HItem(w: 2 * r, d: 2 * r, build: { plantB($0.moved(0, r), size, pot) })
    }
    private static func consoleItem(_ w: Float, _ st: Style) -> HItem {
        let wood = st.wood
        return HItem(w: w, d: 0.3, tall: true, build: { consoleB($0, w, wood, mirror: true) }, low: { consoleB($0, w, wood, mirror: false) })
    }

    // MARK: Pieces that go on or near others

    private static func rugUnder(_ p: Placer, _ sizes: [(w: Float, d: Float)], v: Float, _ st: Style, style: RugStyle? = nil) {
        for s in sizes {
            let q = p.moved(0, v)
            if looseFits(q, -s.w / 2, s.w / 2, 0, s.d) {
                let kinds: [RugStyle] = [.border, .border, .stripes, .plain]
                rugB(q, s.w, s.d, style ?? kinds[Int(abs(p.origin.x * 7 + p.origin.z * 3)) % 4], st.rug, st.rugAcc)
                return
            }
        }
    }

    /// Hangs art on free wall of the zone: where nothing stands within 0.2 m of the strip and no window is.
    private static func hangArt(_ L: Lay, maxCount: Int) {
        if homeLean { return }
        var count = 0
        for w in W.allCases where L.isReal(w) {
            let len = L.length(w)
            var s: Float = 0.7
            while s < len - 0.7 && count < maxCount {
                let aw = 0.6 + 0.5 * L.ctx.rng.float()
                let p = L.wall(w, s)
                let r = p.rect(-aw / 2 - 0.1, aw / 2 + 0.1, 0, 0.3)
                if p.fits(-aw / 2 - 0.2, aw / 2 + 0.2, 0, 0.3) && !L.hitsWindow(r) {
                    let styles: [ArtStyle] = [.landscape, .abstract, .poster]
                    let seed = L.ctx.rng.int(1000)
                    wallArtB(p, aw, 0.5 + 0.35 * L.ctx.rng.float(), 1.3 + 0.2 * L.ctx.rng.float(), styles[L.ctx.rng.int(3)], seed)
                    count += 1
                    s += 2.8
                } else {
                    s += 0.6
                }
            }
        }
    }

    // MARK: Fillers

    private enum Filler { case shelves, nook, plant, piano, aquarium, console, hallTree, vanity, wardrobes, island, bigPlant }

    private static func tryFiller(_ k: Filler, _ L: Lay, _ w: W, _ st: Style) -> Bool {
        let seed = L.ctx.rng.int(10_000)
        switch k {
        case .shelves:
            let n = 1 + L.ctx.rng.int(3)
            var items: [HItem] = []
            for i in 0..<n { items.append(shelfItem(i == 1 ? 1.2 : 0.9, L.ctx.rng.chance(0.2) ? 1.2 : 1.95, st, seed + i)) }
            return L.run(w, items, core: n / 2, prefer: L.ctx.rng.float()) != nil
        case .nook:
            let items: [HItem] = L.ctx.rng.chance(0.5) ? [lampItem(false), armchairItem(st, wing: L.ctx.rng.chance(0.4)), sideItem(st)]
                                                  : [armchairItem(st, wing: false), sideItem(st), lampItem(false)]
            return L.run(w, items, core: L.ctx.rng.chance(0.5) ? 0 : 1, prefer: L.ctx.rng.float()) != nil
        case .plant:
            return L.run(w, [plantItem(0.8 + 0.7 * L.ctx.rng.float(), L.ctx.rng.chance(0.5) ? 10 : 7)], prefer: L.ctx.rng.chance(0.5) ? 0 : 1) != nil
        case .bigPlant:
            return L.run(w, [plantItem(1.5 + 0.3 * L.ctx.rng.float(), 10)], prefer: L.ctx.rng.chance(0.5) ? 0 : 1) != nil
        case .piano:
            guard L.area >= 20 else { return false }
            let wood = st.wood == .oak || st.wood == .painted ? Wood.ebony : st.wood
            return L.run(w, [HItem(w: 1.6, d: 1.34, tall: true, build: { pianoB($0, wood) })], prefer: L.ctx.rng.float()) != nil
        case .aquarium:
            let wood = st.wood
            return L.run(w, [HItem(w: 1.22, d: 0.43, tall: true, build: { aquariumB($0, wood) })], prefer: L.ctx.rng.float()) != nil
        case .console:
            let cw: Float = 0.9 + 0.5 * L.ctx.rng.float()
            let items: [HItem] = [plantItem(0.8, 10), consoleItem(cw, st), lampItem(false)]
            return L.run(w, items, core: 1, prefer: L.ctx.rng.float()) != nil
        case .hallTree:
            let wood = st.wood, t = st.fab
            return L.run(w, [HItem(w: 0.84, d: 0.38, tall: true, build: { hallTreeB($0, wood, t) })], prefer: L.ctx.rng.chance(0.5) ? 0.1 : 0.9) != nil
        case .vanity:
            let wood = st.wood == .oak ? Wood.painted : st.wood, t = st.acc
            return L.run(w, [HItem(w: 0.9, d: 1.05, tall: true, build: { vanityB($0, wood, t) })], prefer: L.ctx.rng.float()) != nil
        case .wardrobes:
            var items: [HItem] = []
            let order = L.ctx.rng.int(3)
            if order == 0 { items = [wardrobeItem(1.2, st, mirror: false), dresserItem(1.3, st, mirror: true)] }
            else if order == 1 { items = [dresserItem(1.1, st, mirror: false), wardrobeItem(1.6, st, mirror: true), tallboyItem(st)] }
            else { items = [tallboyItem(st), wardrobeItem(1.2, st, mirror: false)] }
            return L.run(w, items, core: 0, prefer: L.ctx.rng.float()) != nil
        case .island:
            // Two bookcases back to back (or a folding screen): tall cover in the middle of a big space.
            guard L.area >= 28, L.width >= 5, L.depth >= 5 else { return false }
            let ca = (L.z.a0 + L.z.a1) / 2 + (L.ctx.rng.float() - 0.5) * L.width * 0.3, cb = (L.z.b0 + L.z.b1) / 2 + (L.ctx.rng.float() - 0.5) * L.depth * 0.3
            let dir: (Float, Float) = L.width >= L.depth ? (0, 1) : (1, 0)
            let g = L.at(ca, cb, dir)
            guard L.tryFree(g, -1.2, 1.2, -0.36, 0.36, margin: 0.8, gap: 0.8) else { return false }
            let wood = st.wood
            bookshelfB(g, 1.2, 1.95, wood, books: true, seed: seed)
            bookshelfB(g.turned(2), 1.2, 1.95, wood, books: true, seed: seed + 1)
            return true
        }
    }

    /// Tries each filler on the zone's walls (best wall first) until it sticks; each filler places at most once.
    private static func fill(_ L: Lay, _ kinds: [Filler], _ st: Style) {
        for k in kinds {
            guard L.hasCapacity() else { return }
            if k == .island { _ = tryFiller(k, L, .b0, st); continue }
            for w in L.ranked(minLen: 0.9) where L.across(w) >= 1.9 {
                if tryFiller(k, L, w, st) { break }
            }
        }
    }

    // MARK: Seating

    private struct SeatRecipe { var seats: Int; var chairs: Int; var side: Bool; var table: Bool; var opposite: Int }

    private static let seatRecipes: [SeatRecipe] = [
        SeatRecipe(seats: 3, chairs: 2, side: true, table: true, opposite: 0),
        SeatRecipe(seats: 3, chairs: 2, side: false, table: true, opposite: 0),
        SeatRecipe(seats: 3, chairs: 1, side: true, table: true, opposite: 0),
        SeatRecipe(seats: 3, chairs: 0, side: true, table: true, opposite: 0),
        SeatRecipe(seats: 2, chairs: 1, side: false, table: true, opposite: 0),
        SeatRecipe(seats: 2, chairs: 0, side: false, table: true, opposite: 0),
        SeatRecipe(seats: 2, chairs: 0, side: false, table: false, opposite: 0),
    ]

    private static func tableWidth(_ r: SeatRecipe) -> Float { r.seats >= 3 ? 1.2 : 1.0 }

    /// u0, u1, v0, v1 of a seating group in its own frame: the sofa's back at v = 0, the sofa facing +v.
    private static func seatExtents(_ r: SeatRecipe, console: Bool) -> (u0: Float, u1: Float, v0: Float, v1: Float) {
        let sw = sofaWidth(seats: r.seats)
        let chairHalf = tableWidth(r) / 2 + 0.2 + 0.9
        var u0 = -sw / 2, u1 = sw / 2
        if r.side { u0 -= 0.55 }
        if r.table && r.chairs >= 1 { u1 = Swift.max(u1, chairHalf) }
        if r.table && r.chairs >= 2 { u0 = Swift.min(u0, -chairHalf) }
        var v1: Float = r.table ? (r.chairs > 0 ? 2.15 : 1.95) : 0.95
        if r.opposite > 0 { v1 = 3.25; u0 = Swift.min(u0, -1.15); u1 = Swift.max(u1, 1.15) }
        return (u0, u1, console ? -0.4 : 0, v1)
    }

    private static func buildSeating(_ g: Placer, _ r: SeatRecipe, _ st: Style, console: Bool, ctx: DecorContext) {
        let sw = sofaWidth(seats: r.seats)
        sofaB(g, seats: r.seats, seatW: 0.68, dep: 0.95, backH: 0.86, arm: 0.18, armH: 0.64, tint: st.fab, accent: st.acc)
        if console { consoleB(g.moved(0, -0.05).turned(2), Swift.min(sw, 1.8), st.wood, mirror: false) }
        if r.side { sideTableB(g.moved(-(sw / 2 + 0.03 + 0.5), 0), st.wood, lamp: true) }
        if r.table {
            let tw = tableWidth(r)
            coffeeTableB(g.moved(0, 1.35), tw, 0.6, st.wood, ctx.rng.chance(0.3))
            let cu = tw / 2 + 0.65
            if r.chairs >= 1 { armchairB(g.moved(cu + 0.45, 1.65).turned(1), st.acc, false) }
            if r.chairs >= 2 { armchairB(g.moved(-cu - 0.45, 1.65).turned(3), st.acc, false) }
        }
        if r.opposite == 1 {
            armchairB(g.moved(-0.55, 3.25).turned(2), st.fab, true)
            armchairB(g.moved(0.55, 3.25).turned(2), st.fab, true)
        } else if r.opposite == 2 {
            sofaB(g.moved(0, 3.25).turned(2), seats: 2, seatW: 0.68, dep: 0.95, backH: 0.86, arm: 0.18, armH: 0.64, tint: st.fab, accent: st.acc)
        }
        // A rug under the lot.
        if r.table {
            let rw: Float = r.chairs > 0 ? 3.0 : Swift.max(2.0, sw - 0.2)
            let rd: Float = r.opposite > 0 ? 3.0 : (r.chairs > 0 ? 2.0 : 1.8)
            rugUnder(g, [(rw, rd), (rw - 0.6, rd - 0.3), (1.6, 1.3)], v: 0.55, st)
        }
    }

    /// Seats a group: facing a focal wall (`f`) with its back to the far wall or floating with a console behind it, or, with no focal
    /// wall, a conversation group in the middle of the zone.
    private static func placeSeating(_ L: Lay, _ st: Style, focal f: (w: W, fd: Float, s: Float)?) -> Placer? {
        let ctx = L.ctx
        if let f = f {
            let dF = L.across(f.w)
            for r in seatRecipes {
                let e = seatExtents(r, console: false)
                let eF = seatExtents(r, console: r.seats >= 3 && r.table)
                let clear = dF - f.fd - e.v1
                let shifts: [Float] = [0, 0.7, -0.7, 1.4, -1.4]
                if L.isReal(f.w.opposite) && clear >= 0.8 && clear <= 4.3 {
                    for ds in shifts {
                        let g = L.facing(f.w, f.s + ds, dF)
                        if L.tryFree(g, e.u0, e.u1, 0, e.v1, back: 0) {
                            buildSeating(g, r, st, console: false, ctx: ctx)
                            // Art above the sofa, on the wall behind it.
                            let aw = Swift.min(1.6, sofaWidth(seats: r.seats) - 0.4)
                            if !L.hitsWindow(g.rect(-aw / 2, aw / 2, 0, 0.3)) { wallArtB(g, aw, 0.7, 1.3, .landscape, ctx.rng.int(1000)) }
                            return g
                        }
                    }
                }
                let pd = f.fd + 0.9 + eF.v1
                if pd - eF.v0 + 0.7 <= dF {
                    for ds in shifts {
                        let g = L.facing(f.w, f.s + ds, pd)
                        if L.tryFree(g, eF.u0, eF.u1, eF.v0, eF.v1) {
                            buildSeating(g, r, st, console: r.seats >= 3 && r.table, ctx: ctx)
                            return g
                        }
                    }
                }
            }
            return nil
        }
        // A conversation group in the middle.
        let ca = (L.z.a0 + L.z.a1) / 2, cb = (L.z.b0 + L.z.b1) / 2
        let dirs: [(Float, Float)] = L.z.width >= L.z.depth ? [(0, 1), (0, -1), (1, 0), (-1, 0)] : [(1, 0), (-1, 0), (0, 1), (0, -1)]
        var order = Array(0..<4)
        if ctx.rng.chance(0.5) { order = [1, 0, 3, 2] }
        let lounge = [SeatRecipe(seats: 3, chairs: 2, side: false, table: true, opposite: 1), SeatRecipe(seats: 2, chairs: 0, side: false, table: true, opposite: 2)]
        for r in lounge + seatRecipes {
            let e = seatExtents(r, console: false)
            for oi in order {
                let d = dirs[oi]
                for (da, db) in [(Float(0), Float(0)), (0.9, 0), (-0.9, 0), (0, 0.9), (0, -0.9)] {
                    let g = L.at(ca + da - d.0 * e.v1 / 2, cb + db - d.1 * e.v1 / 2, d)
                    if L.tryFree(g, e.u0, e.u1, 0, e.v1) {
                        buildSeating(g, r, st, console: false, ctx: ctx)
                        return g
                    }
                }
            }
        }
        return nil
    }

    /// A living-room zone: a TV or fireplace wall, a seating group facing it, bookshelves, a reading nook, plants and art.
    private static func seatingZone(_ L: Lay, _ st: Style) {
        let ctx = L.ctx
        guard L.area >= 7 else { return }
        var focal: (w: W, fd: Float, s: Float)?
        for w in L.ranked(minLen: 1.8) {
            let len = L.length(w), dF = L.across(w)
            guard dF >= 2.8 else { continue }
            var items: [HItem]
            var core = 1
            var fd: Float = 0.5
            let roll = ctx.rng.int(4)
            if roll == 0 && len >= 4.0 && dF >= 3.6 && L.windowCount(w) == 0 {
                items = [shelfItem(0.9, 1.95, st, 3), fireItem(1.8, Swift.min(2.4, L.room.height - 0.4), true), shelfItem(0.9, 1.95, st, 5)]
                fd = 0.82
            } else if len >= 3.8 {
                items = [shelfItem(0.9, 1.95, st, 7), entItem(2.6, st), shelfItem(0.9, 1.95, st, 9)]
                fd = 0.47
            } else {
                items = [plantItem(1.0, 10), tvItem(1.5, st)]
                core = 1
                fd = 0.46
            }
            if let cp = L.run(w, items, core: core) {
                focal = (w, fd, L.along(w, cp))
                break
            }
        }
        if let g = placeSeating(L, st, focal: focal) { _ = g }
        // A big zone gets a second conversation group.
        if L.area >= 55 { _ = placeSeating(L, st, focal: nil) }
        var kinds: [Filler] = [.shelves, .nook, .plant, .plant]
        if L.area >= 30 { kinds += [.shelves, .island, .bigPlant, .aquarium] }
        if L.area >= 45 { kinds += [.piano, .shelves, .island, .nook] }
        fill(L, kinds, st)
        hangArt(L, maxCount: Int(L.area / 9) + 1)
    }

    // MARK: Sleeping

    private static func sleepZone(_ L: Lay, _ st: Style, size: BedSize? = nil, crib: Bool = false) {
        let ctx = L.ctx
        guard L.area >= 7.5 else { return }
        let m = Swift.min(L.width, L.depth)
        let bs: BedSize = size ?? (m < 3.3 ? .single : m < 3.9 ? .double : m < 5.2 ? .queen : .king)
        var bedP: Placer?
        var bedSize = bs
        for sz in [bs, .double, .single] {
            let (bw, bd) = bedFootprint(sz)
            for w in L.ranked(minLen: 1.5) where L.across(w) >= bd + 0.75 && L.length(w) >= bw + 0.1 {
                let items: [HItem] = [nightItem(st), bedItem(sz, st), nightItem(st)]
                if let p = L.run(w, items, core: 1) {
                    bedP = p
                    bedSize = sz
                    break
                }
            }
            if bedP != nil { break }
        }
        if let p = bedP {
            let (bw, bd) = bedFootprint(bedSize)
            rugUnder(p, [(bw + 1.3, bd - 0.2), (bw + 0.7, bd - 0.5), (bw, 1.4)], v: 0.8, st, style: .border)
            if !L.hitsWindow(p.rect(-0.5, 0.5, 0, 0.2)) { wallArtB(p, 0.9, 0.6, 1.35, [.landscape, .abstract, .poster][ctx.rng.int(3)], ctx.rng.int(1000)) }
        }
        var kinds: [Filler] = [.wardrobes, .nook, .plant]
        if L.area >= 14 { kinds += [.vanity, .shelves, .plant] }
        fill(L, kinds, st)
        // A second bed or a crib in a big room.
        if L.area >= 20 && L.hasCapacity(0.3) {
            let (bw, bd) = bedFootprint(.single)
            for w in L.ranked(minLen: 1.5) where L.across(w) >= bd + 0.75 {
                var items: [HItem] = [nightItem(st), bedItem(.single, st)]
                let cribWood: Wood = st.wood == .oak ? .painted : st.wood, cribTint = st.acc
                if crib { items = [HItem(w: 0.74, d: 1.3, build: { p in cribB(p, cribWood, cribTint) }), nightItem(st)] }
                if L.run(w, items, core: crib ? 0 : 1) != nil { _ = bw; break }
            }
        }
        hangArt(L, maxCount: Int(L.area / 10) + 1)
    }

    /// A barracks or dorm: rows of bunk beds with their heads to the wall in bays with gaps between to cross, a locker row, and
    /// for very large rooms back-to-back rows down the middle.
    private static func dormZone(_ L: Lay, _ st: Style) {
        guard L.area >= 10 else { return }
        let wood = st.wood == .painted ? Wood.walnut : st.wood
        let blanket = st.bed
        let bunk = HItem(w: 1.12, d: 2.15, tall: true, build: { bunkB($0, blanket, wood) }, low: { bedB($0, .single, blanket, wood) })
        let locker = HItem(w: 0.83, d: 0.46, tall: true, build: { tallboyB($0, wood) }, low: { dresserB($0, 0.8, wood, mirror: false) })
        // Wall rows: heads to the long walls, bays of three bunks with a locker between each pair.
        let bay: [HItem] = [bunk, locker, bunk, locker, bunk]
        let bayLen = bay.reduce(0) { $0 + $1.w }
        for w in L.ranked(minLen: 2.5) where L.across(w) >= 2.15 + 0.9 + 0.75 {
            let len = L.length(w)
            var s: Float = 0.3 + bayLen / 2
            var placed = 0
            while s + bayLen / 2 <= len - 0.2 && placed < 8 {
                if L.run(w, bay, core: 2, at: s, gap: 0.1) != nil { placed += 1 }
                s += bayLen + 1.5
            }
            if placed == 0 {
                // A short wall: whatever of a bay fits.
                _ = L.run(w, bay, core: 2, prefer: 0.5, gap: 0.1)
            }
        }
        // Back-to-back double rows down the middle of a deep hall.
        if L.depth >= 10 || L.width >= 10 {
            let ca = (L.z.a0 + L.z.a1) / 2, cb = (L.z.b0 + L.z.b1) / 2
            let alongA = L.width >= L.depth
            let span = alongA ? L.width : L.depth
            var s = -span / 2 + 3
            while s < span / 2 - 3 {
                let g = alongA ? L.at(ca + s, cb, (0, 1)) : L.at(ca, cb + s, (1, 0))
                if L.tryFree(g, -1.1, 1.1, -2.2, 2.2, margin: 0.8, gap: 0.8) {
                    bunkB(g, blanket, wood)
                    bunkB(g.turned(2), blanket, wood)
                }
                s += 4.5
            }
        }
        fill(L, [.wardrobes, .plant], st)
    }

    // MARK: Reading and entry

    /// A den or library zone: walls of books, a fireplace, armchairs round a table and a lamp, a piano in a big one.
    private static func readingZone(_ L: Lay, _ st: Style) {
        let ctx = L.ctx
        guard L.area >= 7 else { return }
        var kinds: [Filler] = [.shelves, .shelves, .nook]
        if L.area >= 14 { kinds += [.shelves, .piano, .nook] }
        if L.area >= 28 { kinds += [.island, .shelves, .island, .bigPlant] }
        fill(L, kinds, st)
        // Fireplace on a clear wall.
        if ctx.rng.chance(0.5) {
            for w in L.ranked(minLen: 2.4) where L.across(w) >= 3.4 && L.windowCount(w) == 0 {
                if L.run(w, [fireItem(1.8, Swift.min(2.4, L.room.height - 0.4), false)]) != nil { break }
            }
        }
        // Two chairs round a table in the middle.
        if L.area >= 16 {
            let ca = (L.z.a0 + L.z.a1) / 2, cb = (L.z.b0 + L.z.b1) / 2
            let dir: (Float, Float) = L.width >= L.depth ? (0, 1) : (1, 0)
            let g = L.at(ca - dir.0 * 1.4, cb - dir.1 * 1.4, dir)
            if L.tryFree(g, -1.0, 1.0, 0, 2.8) {
                armchairB(g.moved(-0.0, 0), st.fab, true)
                armchairB(g.moved(0, 2.8).turned(2), st.acc, true)
                coffeeTableB(g.moved(0, 1.1), 1.0, 0.6, st.wood, false)
                rugUnder(g, [(2.4, 2.9), (1.8, 2.2)], v: 0, st)
            }
        }
        fill(L, [.plant], st)
        hangArt(L, maxCount: Int(L.area / 10) + 1)
    }

    /// A hall or entry: console tables with mirrors, a coat rack, plants and art along the walls of a narrow room.
    private static func entryZone(_ L: Lay, _ st: Style) {
        guard L.area >= 3 else { return }
        for k in [Filler.hallTree, .console, .plant, .console, .plant] {
            guard L.hasCapacity(0.3) else { break }
            for w in L.ranked(minLen: 0.9) where L.across(w) >= 1.7 {
                if tryFiller(k, L, w, st) { break }
            }
        }
        hangArt(L, maxCount: Int(L.length(.b0) / 3) + 1)
    }
}

// MARK: - Room furnishers

extension KitHome {
    /// A living room (or any sitting room) of any size: a TV or fireplace wall with a sofa group facing it, rug, coffee table,
    /// armchairs, side tables with lamps, bookshelves, a reading nook, plants and art. Rooms longer than about 7.5 m are cut into
    /// cells, each with its own group (every third a library corner).
    static func furnishLivingRoom(_ room: DecorRoom, _ ctx: DecorContext, lean: Bool = false) {
        room.record.use(room, .home)
        homeLean = lean
        defer { homeLean = false }
        let zs = zones(room, ctx, minCell: 3.0, maxCell: 10.0)
        for (i, L) in zs.enumerated() {
            let st = Style(ctx)
            if zs.count > 2 && i % 3 == 2 { readingZone(L, st) } else { seatingZone(L, st) }
        }
    }

    /// A bedroom: the bed head against the best wall with a nightstand and lamp each side, a rug, art over the headboard,
    /// wardrobe and dresser run, a vanity or reading chair in bigger rooms; a long room gets a second bed or crib and a sitting area.
    static func furnishBedroom(_ room: DecorRoom, _ ctx: DecorContext, lean: Bool = false) {
        room.record.use(room, .home)
        homeLean = lean
        defer { homeLean = false }
        let zs = zones(room, ctx, minCell: 3.2, maxCell: 8.0)
        let st = Style(ctx)
        for (i, L) in zs.enumerated() {
            if i == 0 { sleepZone(L, st) }
            else if i % 2 == 1 && L.area >= 12 { seatingZone(L, st) }
            else { sleepZone(L, st, size: .single, crib: i % 3 == 2) }
        }
    }

    /// An open-plan flat: sleeping and sitting areas alternating along the room (bed with wardrobes, then a sofa group facing the
    /// TV wall, and so on), screens and shelves in between.
    static func furnishStudioFlat(_ room: DecorRoom, _ ctx: DecorContext, lean: Bool = false) {
        room.record.use(room, .home)
        homeLean = lean
        defer { homeLean = false }
        let zs = zones(room, ctx, minCell: 3.5, maxCell: 7.5)
        let st = Style(ctx)
        for (i, L) in zs.enumerated() {
            if i % 2 == 0 { sleepZone(L, st) } else { seatingZone(L, st) }
        }
    }

    /// A dormitory, hostel or barracks: bays of bunk beds with their heads to the walls and lockers between them, gaps every three
    /// bunks to cross, and in a big hall back-to-back double rows down the middle. Tall see-through cover everywhere.
    static func furnishDormitory(_ room: DecorRoom, _ ctx: DecorContext, lean: Bool = false) {
        room.record.use(room, .home)
        homeLean = lean
        defer { homeLean = false }
        let zs = zones(room, ctx, minCell: 3.0, maxCell: 1000)
        for L in zs { dormZone(L, Style(ctx)) }
    }

    /// A big common room (a clubhouse, hotel lounge, student lounge, 8 m and up): conversation groups of sofas and armchairs on
    /// rugs spread over the floor, walls of books, plants, bookcase islands and screens as tall cover, a piano in a corner.
    static func furnishLounge(_ room: DecorRoom, _ ctx: DecorContext, lean: Bool = false) {
        room.record.use(room, .home)
        homeLean = lean
        defer { homeLean = false }
        let zs = zones(room, ctx, minCell: 5.0, maxCell: 9.0)
        for L in zs { seatingZone(L, Style(ctx)) }
    }

    /// A den or library: shelves on the walls, a reading nook with armchair, lamp and side table, a fireplace, two chairs round a
    /// low table on a rug, a piano in a big one.
    static func furnishDen(_ room: DecorRoom, _ ctx: DecorContext, lean: Bool = false) {
        room.record.use(room, .home)
        homeLean = lean
        defer { homeLean = false }
        let zs = zones(room, ctx, minCell: 4.0, maxCell: 10.0)
        for L in zs { readingZone(L, Style(ctx)) }
    }

    /// A hall, landing or entry (as narrow as 1.8 m): console tables with mirrors and lamps, a coat rack and plants against the
    /// long walls, art above, an open lane down the middle.
    static func furnishEntry(_ room: DecorRoom, _ ctx: DecorContext, lean: Bool = false) {
        room.record.use(room, .home)
        homeLean = lean
        defer { homeLean = false }
        let zs = zones(room, ctx, minCell: 2.0, maxCell: 1000, minSide: 1.7)
        for L in zs { entryZone(L, Style(ctx)) }
    }

    /// Picks a furnisher by the room's size and shape (and the dice): narrow rooms get `furnishEntry`, big halls `furnishLounge`,
    /// small rooms a bedroom or living room, middling ones a living room, bedroom, studio or den.
    static func furnishHome(_ room: DecorRoom, _ ctx: DecorContext, lean: Bool = false) {
        room.record.use(room, .home)
        homeLean = lean
        defer { homeLean = false }
        let w = room.rect.width, d = room.rect.depth
        let m = Swift.min(w, d), big = Swift.max(w, d)
        if m < 1.7 { return }
        if m < 2.6 { furnishEntry(room, ctx, lean: lean); return }
        if big >= 14 && m >= 8 { furnishLounge(room, ctx, lean: lean); return }
        let roll = ctx.rng.int(10)
        if big / m >= 3.2 { if roll < 5 { furnishLivingRoom(room, ctx, lean: lean) } else { furnishStudioFlat(room, ctx, lean: lean) }; return }
        if m * big < 16 { if roll < 5 { furnishBedroom(room, ctx, lean: lean) } else { furnishLivingRoom(room, ctx, lean: lean) }; return }
        switch roll {
        case 0..<4: furnishLivingRoom(room, ctx, lean: lean)
        case 4..<7: furnishBedroom(room, ctx, lean: lean)
        case 7..<9: furnishStudioFlat(room, ctx, lean: lean)
        default: furnishDen(room, ctx, lean: lean)
        }
    }
}
