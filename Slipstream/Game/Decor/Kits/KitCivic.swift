import Foundation
import simd

/// Kit: civic. Public buildings (Capitol, campus, schools): lecture hall seating, library stacks, reception and security desks, lockers, benches, display cases, columns, flags.
/// Catalog page: `Docs/decor/kit-civic.md`.
///
/// Conventions: every piece is `static func piece(_ p: Placer, ...) -> Bool`. It reserves its own footprint (local u across,
/// v forward, back of the piece at v = 0, centred on u = 0) and builds only if it fits. Pieces made of many parts build
/// their parts with area-less placers (`sub`) so they reserve once. Thin details are `solid: false`; glass cases get a
/// hidden solid volume so they stop bullets but can be seen through.
enum KitCivic: DecorKit {
    static let name = "civic"

    /// Flags the flag pieces know.
    enum Flag { case usa, texas, orange, navy }

    // MARK: palette

    private static let walnut: UInt8 = 0       // with .wagon: dark mahogany
    private static let oak = CityTint.sand      // with .sandstone: light oak
    private static let cherry = CityTint.wall(3)
    private static let cream = CityTint.wall(0)
    private static let stone = CityTint.limestone
    private static let granite = CityTint.granite
    private static let gunmetal: UInt8 = 55
    private static let black: UInt8 = 11
    private static let steelPaint = CityTint.wall(6)
    private static let navyCloth: UInt8 = 52
    private static let blueCloth = CityTint.siding(7)
    private static let flagBlue: UInt8 = 48
    private static let greenCloth: UInt8 = 49
    private static let bronze: UInt8 = 50
    private static let silver = CityTint.wall(6)
    private static let tealCloth: UInt8 = 53
    private static let slateCloth: UInt8 = 54
    private static let gold = CityTint.sand
    private static let bookTints: [UInt8] = [10, 48, 49, 20, 19, 50, 53, 34, 27, 36, 11, 33]

    // MARK: helpers

    /// A placer at an offset that reserves nothing, for the parts of a piece that has already taken its footprint.
    private static func sub(_ p: Placer, _ u: Float = 0, _ v: Float = 0, y: Float = 0) -> Placer {
        var q = p.moved(u, v, y: y)
        q.area = nil
        return q
    }

    /// Takes a footprint if it is free, keeping `sides`, `back` and `front` clear around it for walking.
    private static func take(_ p: Placer, _ u0: Float, _ u1: Float, _ v0: Float, _ v1: Float,
                             sides: Float = 0.45, back: Float? = nil, front: Float? = nil) -> Bool {
        guard p.fits(u0, u1, v0, v1) else { return false }
        p.area?.claim(p.rect(u0 - sides, u1 + sides, v0 - (back ?? sides), v1 + (front ?? sides)), y: p.origin.y)
        return true
    }

    /// How deep to sink outdoor footings so a piece on a slope doesn't float.
    private static func sink(_ p: Placer) -> Float { p.interior ? 0 : 0.3 }

    /// Collision only: a box nobody sees but everybody bumps into (glass, open shelving).
    private static let ghost: UInt8 = CityBox.solid | CityBox.hidden

    private static func hash(_ a: Int, _ b: Int = 0) -> Int {
        var h = UInt32(truncatingIfNeeded: a &* 374761393 &+ b &* 668265263)
        h = (h ^ (h >> 13)) &* 1274126177
        return Int((h ^ (h >> 16)) & 0x7fffffff)
    }

    private static func bookTint(_ i: Int) -> UInt8 { bookTints[hash(i, 7) % bookTints.count] }

    // MARK: lecture hall and classroom

    /// One row of tiered lecture seating with a fixed writing desk, facing +v. `rise` lifts the row on a riser (the riser
    /// runs on over the walking gap in front, so stacked rows form steps).
    /// Footprint: width = seats * 0.55 + 0.12, v 0...1.2. Height: seat backs 1.05 m.
    @discardableResult
    static func lectureRow(_ p: Placer, seats: Int = 6, rise: Float = 0, gap: Float = 0.3, upholstery: UInt8 = CityTint.siding(7)) -> Bool {
        let n = max(1, min(seats, 16))
        let w = Float(n) * 0.55 + 0.12, d: Float = 1.2
        guard take(p, -w / 2, w / 2, 0, d, sides: gap) else { return false }
        let u0 = -w / 2, u1 = w / 2, y = rise
        if rise > 0.01 { p.box(u0, u1, 0, d + gap, 0, rise, .floor, tint: walnut) }
        p.box(u0 + 0.06, u1 - 0.06, 0.02, 0.1, y, y + 0.42, .metal, tint: gunmetal)
        for i in 0..<n {
            let uc = u0 + 0.06 + (Float(i) + 0.5) * 0.55
            p.box(uc - 0.25, uc + 0.25, 0, 0.09, y + 0.45, y + 1.05, .linen, tint: upholstery)
            p.box(uc - 0.25, uc + 0.25, 0.09, 0.52, y + 0.40, y + 0.47, .linen, tint: upholstery)
        }
        if n > 1 {
            for i in 1..<n {
                let ub = u0 + 0.06 + Float(i) * 0.55
                p.box(ub - 0.025, ub + 0.025, 0.05, 0.5, y + 0.44, y + 0.64, .metal, tint: gunmetal, solid: false)
            }
        }
        p.box(u0, u0 + 0.06, 0, d, y, y + 0.95, .wagon, tint: walnut)
        p.box(u1 - 0.06, u1, 0, d, y, y + 0.95, .wagon, tint: walnut)
        p.box(u0 + 0.06, u1 - 0.06, 0.74, d, y + 0.74, y + 0.78, .sandstone, tint: oak)
        p.box(u0 + 0.06, u1 - 0.06, d - 0.06, d - 0.02, y + 0.38, y + 0.74, .wagon, tint: walnut)
        return true
    }

    private static func buildDais(_ p: Placer, _ w: Float, _ d: Float, _ h: Float) {
        p.box(-w / 2, w / 2, 0, d, 0, h, .wagon, tint: walnut)
        p.box(-w / 2 + 0.02, w / 2 - 0.02, 0, d - 0.02, h, h + 0.015, .floor, tint: oak)
        p.box(-w / 2 + 0.25, w / 2 - 0.25, d, d + 0.4, 0, h * 0.5, .wagon, tint: walnut)
    }

    /// A low stage with a front step, facing +v. `height` is clamped to 0.1...0.45 so people can step up.
    /// Footprint: width x (depth + 0.4 step).
    @discardableResult
    static func dais(_ p: Placer, width: Float = 4, depth: Float = 1.8, height: Float = 0.3) -> Bool {
        let w = max(width, 1.5), d = max(depth, 1.0), h = min(max(height, 0.1), 0.45)
        guard p.reserve(-w / 2, w / 2, 0, d + 0.4) else { return false }
        buildDais(p, w, d, h)
        return true
    }

    /// Lectern body at v 0...0.5 of the placer given (the speaker stands behind it, at v < 0).
    private static func buildLectern(_ p: Placer) {
        p.box(-0.3, 0.3, 0, 0.5, 0, 1.0, .wagon, tint: walnut)
        p.box(-0.34, 0.34, -0.04, 0.54, 1.0, 1.1, .wagon, tint: walnut, shape: .wedgePZ)
        p.box(-0.12, 0.12, 0.5, 0.52, 0.4, 0.8, .white, tint: gold, solid: false)
        p.beam(float3(0, 1.1, 0.15), float3(0, 1.36, 0.3), radius: 0.008, .metal, tint: gunmetal)
    }

    /// A speaker's lectern, facing the audience at +v, with the standing room behind it in the footprint.
    /// Footprint: u -0.45...0.45, v 0...1.5; body at v 1.0...1.5. Height 1.1 m.
    @discardableResult
    static func lectern(_ p: Placer) -> Bool {
        guard p.reserve(-0.45, 0.45, 0, 1.5) else { return false }
        buildLectern(sub(p, 0, 1.0))
        return true
    }

    /// A dais with a lectern on it and a projector screen on the wall behind, facing +v (the audience).
    /// Footprint: width x (depth + 0.4). Use it against the front wall of a lecture hall.
    @discardableResult
    static func lectureStage(_ p: Placer, width: Float = 5, depth: Float = 2.0, height: Float = 0.3, screen: Bool = true) -> Bool {
        let w = max(width, 2.0), d = max(depth, 1.4), h = min(max(height, 0.1), 0.45)
        guard p.reserve(-w / 2, w / 2, 0, d + 0.4) else { return false }
        buildDais(p, w, d, h)
        buildLectern(sub(p, -w * 0.18, d * 0.55, y: h))
        if screen && w >= 3 { buildScreen(sub(p, 0, 0), min(w - 1.0, 4.2)) }
        return true
    }

    private static func buildScreen(_ p: Placer, _ w: Float) {
        let h = min(w * 0.56, 2.0), top: Float = 2.55
        p.box(-w / 2 - 0.05, w / 2 + 0.05, 0, 0.14, top, top + 0.12, .metal, tint: gunmetal, solid: false)
        p.box(-w / 2, w / 2, 0.03, 0.06, top - h, top, .white, solid: false)
        p.box(-w / 2, w / 2, 0.02, 0.07, top - h - 0.04, top - h, .metal, tint: gunmetal, solid: false)
    }

    /// A pull-down projector screen flat on the wall, facing +v. Not solid.
    /// Footprint: width x 0.14. Top at 2.67 m.
    @discardableResult
    static func projectorScreen(_ p: Placer, width: Float = 3.2) -> Bool {
        let w = max(width, 1.5)
        guard p.fits(-w / 2, w / 2, 0, 0.14) else { return false }
        buildScreen(p, w)
        return true
    }

    /// A green chalkboard in a wood frame with a chalk tray, flat on the wall, facing +v. Not solid. Y 0.92...2.12 m.
    @discardableResult
    static func chalkboard(_ p: Placer, width: Float = 3.6) -> Bool {
        let w = max(width, 1.2)
        guard p.fits(-w / 2, w / 2, 0, 0.14) else { return false }
        p.box(-w / 2, w / 2, 0.01, 0.045, 0.98, 2.1, .plaster, tint: greenCloth, solid: false)
        p.box(-w / 2 - 0.06, w / 2 + 0.06, 0.0, 0.06, 2.1, 2.16, .sandstone, tint: oak, solid: false)
        p.box(-w / 2 - 0.06, -w / 2, 0.0, 0.06, 0.92, 2.1, .sandstone, tint: oak, solid: false)
        p.box(w / 2, w / 2 + 0.06, 0.0, 0.06, 0.92, 2.1, .sandstone, tint: oak, solid: false)
        p.box(-w / 2 - 0.06, w / 2 + 0.06, 0.0, 0.14, 0.92, 0.98, .sandstone, tint: oak, solid: false)
        for i in 0..<3 {
            let uc = -w * 0.3 + Float(i) * w * 0.25
            p.box(uc, uc + 0.1, 0.04, 0.07, 0.98, 0.99, .white, solid: false)
        }
        return true
    }

    /// A student's chair and desk (tablet-arm style), facing +v: chair at the back, desktop in front. `pair` makes two
    /// side by side. Footprint: 0.7 (1.4 for a pair) x 1.1, height 0.76 m.
    @discardableResult
    static func classroomDesk(_ p: Placer, pair: Bool = false, seat: UInt8 = CityTint.burntOrange, gap: Float = 0.2) -> Bool {
        let n: Float = pair ? 2 : 1
        let w = 0.7 * n
        guard take(p, -w / 2, w / 2, 0, 1.1, sides: gap) else { return false }
        for i in 0..<Int(n) {
            let uc = -w / 2 + 0.35 + Float(i) * 0.7
            p.box(uc - 0.22, uc + 0.22, 0.1, 0.5, 0.43, 0.47, .linen, tint: seat)
            p.box(uc - 0.22, uc + 0.22, 0.06, 0.1, 0.47, 0.88, .linen, tint: seat)
            p.box(uc - 0.22, uc - 0.18, 0.1, 0.5, 0, 0.43, .metal, tint: gunmetal)
            p.box(uc + 0.18, uc + 0.22, 0.1, 0.5, 0, 0.43, .metal, tint: gunmetal)
            p.box(uc - 0.33, uc + 0.33, 0.58, 1.1, 0.72, 0.76, .sandstone, tint: oak)
            p.box(uc - 0.31, uc - 0.27, 0.62, 1.06, 0, 0.72, .metal, tint: gunmetal)
            p.box(uc + 0.27, uc + 0.31, 0.62, 1.06, 0, 0.72, .metal, tint: gunmetal)
        }
        return true
    }

    /// A teacher's desk with drawer pedestals, a monitor and a rolling chair, facing +v (the class).
    /// Footprint: u -0.85...0.85, v 0...1.4, height 0.76 m (chair 1.0).
    @discardableResult
    static func teacherDesk(_ p: Placer) -> Bool {
        guard p.reserve(-0.85, 0.85, 0, 1.4) else { return false }
        p.box(-0.25, 0.25, 0.1, 0.55, 0.45, 0.5, .linen, tint: slateCloth)
        p.box(-0.25, 0.25, 0.06, 0.12, 0.5, 1.0, .linen, tint: slateCloth)
        p.box(-0.04, 0.04, 0.26, 0.34, 0, 0.45, .metal, tint: gunmetal)
        p.box(-0.8, 0.8, 0.6, 1.32, 0.72, 0.76, .wagon, tint: walnut)
        p.box(-0.8, -0.4, 0.6, 1.3, 0, 0.72, .wagon, tint: walnut)
        p.box(0.4, 0.8, 0.6, 1.3, 0, 0.72, .wagon, tint: walnut)
        p.box(-0.4, 0.4, 1.22, 1.28, 0.1, 0.72, .brick, tint: cherry)
        p.box(0.3, 0.6, 0.7, 0.74, 0.76, 1.0, .metal, tint: black, solid: false)
        p.box(0.4, 0.5, 0.65, 0.7, 0.76, 0.8, .metal, tint: gunmetal, solid: false)
        p.box(-0.6, -0.2, 0.8, 1.15, 0.76, 0.8, .white, solid: false)
        return true
    }

    // MARK: library

    /// Shelving shared by the stacks and the low shelves. `sides` 2 is a double-faced stack; the books are bands of
    /// colour, and the whole thing collides as one hidden box.
    private static func buildShelving(_ p: Placer, bays: Int, height H: Float, depth D: Float, sides: Int, seed: Int) {
        let L = Float(bays) * 0.9 + 0.1
        let u0 = -L / 2, u1 = L / 2
        let levels = max(2, Int((H - 0.15) / 0.38))
        let pitch = (H - 0.2) / Float(levels)
        p.box(u0, u1, 0, D, 0, H, .wagon, tint: walnut, flags: ghost)
        p.box(u0, u0 + 0.05, 0, D, 0, H, .wagon, tint: walnut, solid: false)
        p.box(u1 - 0.05, u1, 0, D, 0, H, .wagon, tint: walnut, solid: false)
        if bays > 1 {
            for i in 1..<bays {
                let ub = u0 + 0.05 + Float(i) * 0.9
                p.box(ub - 0.015, ub + 0.015, 0, D, 0.1, H - 0.05, .sandstone, tint: oak, solid: false)
            }
        }
        if sides == 2 { p.box(u0 + 0.05, u1 - 0.05, D * 0.5 - 0.015, D * 0.5 + 0.015, 0.1, H - 0.05, .wagon, tint: walnut, solid: false) }
        p.box(u0, u1, 0, D, H - 0.05, H, .sandstone, tint: oak, solid: false)
        let faceDepth = sides == 2 ? D * 0.5 - 0.03 : D - 0.04
        for k in 0...levels {
            let ys = 0.12 + Float(k) * pitch
            p.box(u0 + 0.05, u1 - 0.05, 0, D, ys - 0.025, ys, .sandstone, tint: oak, solid: false)
            if k == levels { continue }
            let bandTop = ys + pitch - 0.07
            for side in 0..<sides {
                let v0: Float = side == 0 ? 0.02 : D * 0.5 + 0.015
                let v1 = v0 + faceDepth - 0.0
                let cut = u0 + 0.05 + (L - 0.1) * (0.45 + 0.1 * Float(hash(seed + k, side) % 4))
                let tA = bookTint(seed + k * 5 + side * 3), tB = bookTint(seed + k * 7 + side * 11 + 1)
                p.b.goods[p.box(u0 + 0.06, cut, v0, v1, ys, bandTop - 0.04 * Float(hash(seed, k) % 3), .linen, tint: tA, solid: false)] = 2
                p.b.goods[p.box(cut, u1 - 0.06, v0, v1, ys, bandTop - 0.08 * Float(hash(seed, k + 9) % 2), .linen, tint: tB, solid: false)] = 2
            }
        }
    }

    /// A free-standing double-faced library stack (walnut frame, bands of books on both sides), 0.9 m per bay.
    /// Footprint: width = bays * 0.9 + 0.1, v 0...0.6. Height 2.1 m by default (tall cover; keep it off windows) or give a
    /// lower `height` (1.2 for a chest-high reference stack).
    @discardableResult
    static func libraryStack(_ p: Placer, bays: Int = 3, height: Float = 2.1, seed: Int = 0) -> Bool {
        let b = max(1, min(bays, 8))
        let L = Float(b) * 0.9 + 0.1
        guard p.reserve(-L / 2, L / 2, 0, 0.6) else { return false }
        buildShelving(p, bays: b, height: max(height, 0.9), depth: 0.6, sides: 2, seed: seed)
        return true
    }

    /// Single-faced low shelving (1.1 m by default) for walls, windows and counters; chest-high cover along a wall.
    /// Footprint: width = bays * 0.9 + 0.1, v 0...0.38.
    @discardableResult
    static func libraryLowShelf(_ p: Placer, bays: Int = 3, height: Float = 1.1, seed: Int = 0) -> Bool {
        let b = max(1, min(bays, 8))
        let L = Float(b) * 0.9 + 0.1
        guard p.reserve(-L / 2, L / 2, 0, 0.38) else { return false }
        buildShelving(p, bays: b, height: min(max(height, 0.7), 1.5), depth: 0.38, sides: 1, seed: seed)
        return true
    }

    /// A long reading table with chairs on both sides and two green banker's lamps, facing +v (the table runs along u).
    /// Footprint: width = ceil(seats / 2) * 0.85 + 0.4, v 0...1.95; table top 0.78 m.
    @discardableResult
    static func readingTable(_ p: Placer, seats: Int = 4) -> Bool {
        let per = max(1, (min(seats, 12) + 1) / 2)
        let L = Float(per) * 0.85 + 0.4
        guard p.reserve(-L / 2, L / 2, 0, 1.95) else { return false }
        p.box(-L / 2, L / 2, 0.52, 1.43, 0.74, 0.78, .sandstone, tint: oak)
        p.box(-L / 2 + 0.12, -L / 2 + 0.2, 0.6, 1.35, 0, 0.74, .wagon, tint: walnut)
        p.box(L / 2 - 0.2, L / 2 - 0.12, 0.6, 1.35, 0, 0.74, .wagon, tint: walnut)
        for i in 0..<per {
            let uc = -L / 2 + 0.2 + 0.425 + Float(i) * 0.85
            // Back-side chair faces +v; the front-side chair faces -v.
            p.box(uc - 0.22, uc + 0.22, 0.12, 0.52, 0.44, 0.48, .brick, tint: cherry)
            p.box(uc - 0.22, uc + 0.22, 0.08, 0.12, 0.48, 0.92, .brick, tint: cherry)
            p.box(uc - 0.17, uc + 0.17, 0.2, 0.44, 0, 0.44, .wagon, tint: walnut)
            p.box(uc - 0.22, uc + 0.22, 1.43, 1.83, 0.44, 0.48, .brick, tint: cherry)
            p.box(uc - 0.22, uc + 0.22, 1.83, 1.87, 0.48, 0.92, .brick, tint: cherry)
            p.box(uc - 0.17, uc + 0.17, 1.51, 1.75, 0, 0.44, .wagon, tint: walnut)
        }
        for s in [-1, 1] {
            let ul = Float(s) * L * 0.25
            p.box(ul - 0.05, ul + 0.05, 0.92, 1.02, 0.78, 0.9, .white, tint: gold, solid: false)
            p.box(ul - 0.14, ul + 0.14, 0.88, 1.06, 0.9, 1.0, .plaster, tint: greenCloth, solid: false)
        }
        return true
    }

    /// A row of private study carrels, each with a desk, a 1.15 m privacy panel either side and a chair, facing +v
    /// (the student sits at +v looking at the back panel). Footprint: desks * 0.9 wide, v 0...1.15.
    @discardableResult
    static func studyCarrel(_ p: Placer, desks: Int = 3) -> Bool {
        let n = max(1, min(desks, 6))
        let L = Float(n) * 0.9
        guard p.reserve(-L / 2, L / 2, 0, 1.15) else { return false }
        p.box(-L / 2, L / 2, 0, 0.04, 0, 1.15, .plaster, tint: tealCloth)
        for i in 0...n {
            let ud = -L / 2 + Float(i) * 0.9
            p.box(ud - 0.02, ud + 0.02, 0, 0.7, 0, 1.15, .plaster, tint: tealCloth)
        }
        for i in 0..<n {
            let uc = -L / 2 + 0.45 + Float(i) * 0.9
            p.box(uc - 0.4, uc + 0.4, 0.04, 0.66, 0.74, 0.78, .sandstone, tint: oak)
            p.box(uc - 0.2, uc + 0.2, 0.62, 1.06, 0.44, 0.48, .linen, tint: slateCloth)
            p.box(uc - 0.2, uc + 0.2, 1.06, 1.1, 0.48, 0.9, .linen, tint: slateCloth)
            p.box(uc - 0.04, uc + 0.04, 0.8, 0.88, 0, 0.44, .metal, tint: gunmetal)
            p.box(uc + 0.12, uc + 0.34, 0.1, 0.22, 0.78, 0.92, .plaster, tint: greenCloth, solid: false)
        }
        return true
    }

    /// A rolling book trolley, loaded, facing +v. Footprint: 0.9 x 0.45, height 0.95 m.
    @discardableResult
    static func bookCart(_ p: Placer, seed: Int = 0) -> Bool {
        guard p.reserve(-0.45, 0.45, 0, 0.45, gap: 0.3) else { return false }
        p.box(-0.45, -0.42, 0.02, 0.43, 0.1, 0.95, .metal, tint: gunmetal)
        p.box(0.42, 0.45, 0.02, 0.43, 0.1, 0.95, .metal, tint: gunmetal)
        for k in 0..<3 {
            let y = 0.16 + Float(k) * 0.32
            p.box(-0.42, 0.42, 0.02, 0.43, y, y + 0.03, .sandstone, tint: oak)
            let cut = -0.42 + 0.84 * (0.5 + 0.1 * Float(hash(seed, k) % 4))
            p.b.goods[p.box(-0.4, cut, 0.06, 0.4, y + 0.03, y + 0.27, .linen, tint: bookTint(seed + k), solid: false)] = 2
            p.b.goods[p.box(cut, 0.4, 0.06, 0.4, y + 0.03, y + 0.22, .linen, tint: bookTint(seed + k + 5), solid: false)] = 2
        }
        p.box(-0.4, 0.4, 0.04, 0.1, 0.02, 0.1, .metal, tint: gunmetal, solid: false)
        p.box(-0.4, 0.4, 0.35, 0.41, 0.02, 0.1, .metal, tint: gunmetal, solid: false)
        return true
    }

    // MARK: desks and security

    /// Shared by the reception and circulation desks: credenza at the wall, staff aisle, then the visitors' counter.
    /// The counter stops short of the right end (u > w/2 - 0.9) so staff can walk in.
    private static func buildDesk(_ p: Placer, _ w: Float, top: UInt8, body: UInt8, bodyMat: CityMat, library: Bool) {
        let u0 = -w / 2, u1 = w / 2
        p.box(u0, u1, 0, 0.45, 0, 0.75, .wagon, tint: walnut)
        p.box(u0 - 0.02, u1 + 0.02, 0, 0.5, 0.75, 0.79, .white, tint: top)
        let cEnd = u1 - 0.9
        p.box(u0, cEnd, 1.3, 1.8, 0, 1.0, bodyMat, tint: body)
        p.box(u0 - 0.03, cEnd + 0.02, 1.25, 1.86, 1.0, 1.06, .white, tint: top)
        // Panelled front.
        var u = u0 + 0.35
        while u < cEnd - 0.35 {
            p.box(u - 0.2, u + 0.2, 1.8, 1.83, 0.15, 0.9, .wagon, tint: walnut, solid: false)
            u += 0.62
        }
        p.box(u0, cEnd, 1.8, 1.84, 0, 0.1, .white, tint: gold, solid: false)
        // Monitors on the credenza, two rolling chairs in the aisle.
        for s in [-1, 1] {
            let uc = Float(s) * min(w * 0.22, 0.9) - 0.1
            p.box(uc - 0.25, uc + 0.25, 0.14, 0.18, 0.96, 1.3, .metal, tint: black, solid: false)
            p.box(uc - 0.04, uc + 0.04, 0.1, 0.2, 0.79, 0.96, .metal, tint: gunmetal, solid: false)
            p.box(uc - 0.24, uc + 0.24, 0.62, 1.04, 0.45, 0.5, .linen, tint: slateCloth)
            p.box(uc - 0.24, uc + 0.24, 0.58, 0.62, 0.5, 1.0, .linen, tint: slateCloth)
        }
        if library {
            p.box(cEnd - 0.7, cEnd - 0.1, 1.82, 2.1, 0, 1.15, .metal, tint: CityTint.burntOrange)
            p.box(cEnd - 0.55, cEnd - 0.25, 2.1, 2.12, 0.85, 0.95, .metal, tint: gunmetal, solid: false)
            p.box(u0 + 0.3, u0 + 0.7, 1.4, 1.65, 1.06, 1.16, .metal, tint: gunmetal, solid: false)
        } else {
            p.box(u0 + 0.35, u0 + 0.75, 1.5, 1.6, 1.06, 1.1, .white, tint: gold, solid: false)
        }
    }

    /// A staffed reception desk with a granite top and a gap at the right end for staff, facing +v (visitors).
    /// Footprint: width x 1.9 (credenza at the wall, staff aisle, counter), counter height 1.06 m. Chest-high cover.
    @discardableResult
    static func receptionDesk(_ p: Placer, width: Float = 3.4, top: UInt8 = CityTint.granite, body: UInt8 = 0) -> Bool {
        let w = max(width, 2.4)
        guard p.reserve(-w / 2, w / 2, 0, 1.9) else { return false }
        buildDesk(p, w, top: top, body: body, bodyMat: .wagon, library: false)
        return true
    }

    /// A library circulation desk: oak and teal, with a book return bin and a scanner, staff gap at the right end,
    /// facing +v. Footprint: width x 2.15, counter height 1.06 m.
    @discardableResult
    static func circulationDesk(_ p: Placer, width: Float = 3.4) -> Bool {
        let w = max(width, 2.6)
        guard p.reserve(-w / 2, w / 2, 0, 2.15) else { return false }
        buildDesk(p, w, top: CityTint.lightConcrete, body: tealCloth, bodyMat: .plaster, library: true)
        return true
    }

    /// A guard's desk with a bank of three monitors and a chair, facing +v. Footprint: width x 1.3, counter 1.1 m.
    @discardableResult
    static func securityDesk(_ p: Placer, width: Float = 2.2) -> Bool {
        let w = max(width, 1.6)
        guard p.reserve(-w / 2, w / 2, 0, 1.3) else { return false }
        p.box(-0.25, 0.25, 0.1, 0.5, 0.45, 0.5, .linen, tint: gunmetal)
        p.box(-0.25, 0.25, 0.06, 0.1, 0.5, 1.05, .linen, tint: gunmetal)
        p.box(-w / 2, w / 2, 0.6, 1.2, 0, 1.08, .metal, tint: navyCloth)
        p.box(-w / 2 - 0.03, w / 2 + 0.03, 0.55, 1.25, 1.08, 1.12, .white, tint: CityTint.darkConcrete)
        p.box(-w / 2 + 0.1, w / 2 - 0.1, 1.2, 1.23, 0.15, 0.9, .metal, tint: gunmetal, solid: false)
        for i in -1...1 {
            let uc = Float(i) * 0.5
            p.box(uc - 0.22, uc + 0.22, 0.7, 0.75, 1.12, 1.45, .metal, tint: black, solid: false)
            p.box(uc - 0.18, uc + 0.18, 0.745, 0.76, 1.17, 1.4, .plaster, tint: tealCloth, solid: false)
        }
        return true
    }

    private static func buildDetector(_ p: Placer) {
        p.box(-0.63, -0.45, 0.05, 0.45, 0, 2.1, .white, tint: steelPaint)
        p.box(0.45, 0.63, 0.05, 0.45, 0, 2.1, .white, tint: steelPaint)
        p.box(-0.63, 0.63, 0.05, 0.45, 2.1, 2.3, .white, tint: steelPaint)
        p.box(-0.1, 0.1, 0.45, 0.47, 2.15, 2.25, .plaster, tint: greenCloth, solid: false)
        p.box(-0.06, -0.02, 0.45, 0.47, 1.3, 1.9, .white, tint: silver, solid: false)
        p.box(0.02, 0.06, 0.45, 0.47, 1.3, 1.9, .white, tint: silver, solid: false)
    }

    /// A walk-through metal detector arch, passage 0.9 m wide, walk through along v. Footprint: 1.26 x 0.5, height 2.3 m.
    @discardableResult
    static func metalDetector(_ p: Placer) -> Bool {
        guard p.reserve(-0.65, 0.65, 0, 0.5) else { return false }
        buildDetector(p)
        return true
    }

    private static func buildXray(_ p: Placer) {
        p.box(-0.4, 0.4, 0, 2.1, 0, 0.6, .white, tint: steelPaint)
        p.box(-0.45, 0.45, 0.55, 1.55, 0.6, 1.25, .white, tint: silver)
        p.box(-0.3, 0.3, 0.55, 0.6, 0.65, 1.0, .linen, tint: 11, solid: false)
        p.box(-0.3, 0.3, 1.5, 1.55, 0.65, 1.0, .linen, tint: 11, solid: false)
        p.box(-0.32, 0.32, 0, 0.55, 0.6, 0.64, .metal, tint: 11, solid: false)
        p.box(-0.32, 0.32, 1.55, 2.1, 0.6, 0.64, .metal, tint: 11, solid: false)
        p.box(0.1, 0.4, 0.8, 1.2, 1.25, 1.3, .white, tint: steelPaint, solid: false)
        p.box(0.2, 0.3, 0.9, 1.0, 1.3, 1.5, .white, tint: steelPaint, solid: false)
        p.box(0.1, 0.4, 0.88, 0.92, 1.4, 1.7, .metal, tint: black, solid: false)
    }

    /// A baggage x-ray scanner with belts either side of the tunnel, travelling along v. Footprint: 0.9 x 2.1, height
    /// 1.3 m (monitor 1.7). Chest-high cover.
    @discardableResult
    static func xrayConveyor(_ p: Placer) -> Bool {
        guard p.reserve(-0.5, 0.5, 0, 2.1) else { return false }
        buildXray(p)
        return true
    }

    /// One security screening lane: a metal detector to walk through (left) beside an x-ray belt (right), travelling
    /// along v. Footprint: u -0.65...1.0, v 0...2.1. Stack several side by side for a checkpoint (each 1.65 wide).
    @discardableResult
    static func screeningLane(_ p: Placer) -> Bool {
        guard p.reserve(-0.65, 1.0, 0, 2.1) else { return false }
        buildDetector(sub(p, 0, 0.9))
        buildXray(sub(p, 0.5, 0))
        return true
    }

    // MARK: lockers and benches

    /// A bank of school lockers (0.3 m a locker), doors facing +v, `tiers` 1 (full height 1.9 m) or 2 (half height),
    /// `both` puts doors on both faces for a free-standing island. Doors in `tint`, body gunmetal.
    /// Footprint: units * 0.305 wide, v 0...0.42 (0.84 with `both`). Tall cover; keep it off windows.
    @discardableResult
    static func lockerBank(_ p: Placer, units: Int = 6, tiers: Int = 1, both: Bool = false, tint: UInt8 = CityTint.siding(7)) -> Bool {
        let n = max(1, min(units, 16))
        let L = Float(n) * 0.305
        let D: Float = 0.42, total: Float = both ? D * 2 : D
        guard take(p, -L / 2, L / 2, 0, total, sides: 0.05, back: both ? 0.45 : 0.0, front: 0.5) else { return false }
        let u0 = -L / 2
        p.box(u0, u0 + L, 0.0, total, 0, 0.1, .metal, tint: 11)
        p.box(u0, u0 + L, 0.02, total - 0.02, 0.1, 1.9, .white, tint: steelPaint)
        p.box(u0 - 0.01, u0 + L + 0.01, 0.0, total, 1.9, 1.93, .metal, tint: gunmetal, solid: false)
        let tn = tiers >= 2 ? 2 : 1
        for face in 0..<(both ? 2 : 1) {
            // Face 0 looks toward +v; face 1 toward -v and its doors sit at v = 0.
            let vf: Float = face == 0 ? total : 0
            let s: Float = face == 0 ? 1 : -1
            let va = min(vf, vf + s * 0.025), vb = max(vf, vf + s * 0.025)
            let wa = min(vf, vf + s * 0.04), wb = max(vf, vf + s * 0.04)
            for i in 0..<n {
                let uc = u0 + (Float(i) + 0.5) * 0.305
                for t in 0..<tn {
                    let y0: Float = 0.12 + (tn == 2 ? Float(t) * 0.89 : 0)
                    let y1: Float = tn == 2 ? y0 + 0.86 : 1.88
                    p.box(uc - 0.145, uc + 0.145, va, vb, y0, y1, .plaster, tint: tint, solid: false)
                    let top = y1 - 0.12
                    p.box(uc - 0.1, uc + 0.1, wa, wb, top - 0.1, top, .metal, tint: gunmetal, solid: false)
                    p.box(uc - 0.1, uc + 0.1, wa, wb, y0 + 0.1, y0 + 0.18, .metal, tint: gunmetal, solid: false)
                    let mid = (y0 + y1) * 0.5
                    p.box(uc + 0.07, uc + 0.11, wa, wb, mid - 0.05, mid + 0.08, .white, tint: silver, solid: false)
                }
            }
        }
        return true
    }

    /// A waiting-room bench with a back and arms, facing +v. Footprint: length x 0.55, seat 0.45 m, back 0.9 m.
    @discardableResult
    static func waitingBench(_ p: Placer, length: Float = 1.8, seat: UInt8 = 53) -> Bool {
        let L = max(length, 0.9)
        guard p.reserve(-L / 2, L / 2, 0, 0.55, gap: 0.35) else { return false }
        p.box(-L / 2, L / 2, 0.1, 0.55, 0.43, 0.47, .linen, tint: seat)
        p.box(-L / 2, L / 2, 0.05, 0.1, 0.47, 0.9, .linen, tint: seat)
        p.box(-L / 2, -L / 2 + 0.05, 0.05, 0.55, 0, 0.62, .metal, tint: gunmetal)
        p.box(L / 2 - 0.05, L / 2, 0.05, 0.55, 0, 0.62, .metal, tint: gunmetal)
        if L > 2.4 { p.box(-0.025, 0.025, 0.1, 0.5, 0, 0.43, .metal, tint: gunmetal) }
        p.box(-L / 2, L / 2, 0.02, 0.05, 0.1, 0.43, .metal, tint: gunmetal, solid: false)
        return true
    }

    /// A backless hallway/locker-room bench with a shoe shelf, facing +v. Footprint: length x 0.4, seat 0.45 m.
    @discardableResult
    static func hallBench(_ p: Placer, length: Float = 1.8) -> Bool {
        let L = max(length, 0.9)
        guard p.reserve(-L / 2, L / 2, 0, 0.4, gap: 0.35) else { return false }
        p.box(-L / 2, L / 2, 0, 0.4, 0.43, 0.47, .sandstone, tint: oak)
        p.box(-L / 2 + 0.05, -L / 2 + 0.1, 0.03, 0.37, 0, 0.43, .metal, tint: gunmetal)
        p.box(L / 2 - 0.1, L / 2 - 0.05, 0.03, 0.37, 0, 0.43, .metal, tint: gunmetal)
        p.box(-L / 2 + 0.1, L / 2 - 0.1, 0.05, 0.35, 0.14, 0.17, .metal, tint: gunmetal, solid: false)
        return true
    }

    /// A granite bench, indoors or out (a slab seat on two blocks, optional low back), facing +v.
    /// Footprint: length x 0.55 (0.45 without a back), seat 0.45 m, back 0.85 m.
    @discardableResult
    static func stoneBench(_ p: Placer, length: Float = 1.8, back: Bool = true, tint: UInt8 = CityTint.granite) -> Bool {
        let L = max(length, 1.0), s = sink(p)
        guard p.reserve(-L / 2, L / 2, 0, back ? 0.55 : 0.45, gap: 0.35) else { return false }
        p.box(-L / 2 + 0.1, -L / 2 + 0.4, 0.05, 0.5, -s, 0.4, .dressed, tint: tint)
        p.box(L / 2 - 0.4, L / 2 - 0.1, 0.05, 0.5, -s, 0.4, .dressed, tint: tint)
        p.box(-L / 2, L / 2, 0.02, 0.53, 0.4, 0.47, .dressed, tint: CityTint.limestone)
        if back { p.box(-L / 2 + 0.1, L / 2 - 0.1, 0, 0.1, 0.47, 0.85, .dressed, tint: tint) }
        return true
    }

    // MARK: display and statuary

    /// A museum display case with a drawn frame and a see-through hidden-solid glass volume, artefacts inside.
    /// `tall` is a 1.95 m cabinet (wall cases), otherwise a 1.05 m table case you can see over. Footprint: width x depth.
    @discardableResult
    static func displayCase(_ p: Placer, width: Float = 1.4, depth: Float = 0.8, tall: Bool = false, seed: Int = 0) -> Bool {
        let w = max(width, 0.8), d = max(depth, 0.5)
        guard p.reserve(-w / 2, w / 2, 0, d, gap: 0.4) else { return false }
        let baseH: Float = tall ? 0.45 : 0.75, topH: Float = tall ? 1.95 : 1.05
        p.box(-w / 2, w / 2, 0, d, 0, baseH, .wagon, tint: walnut)
        p.box(-w / 2 - 0.02, w / 2 + 0.02, -0.02, d + 0.02, baseH, baseH + 0.04, .metal, tint: gunmetal)
        p.box(-w / 2, w / 2, 0.02, d - 0.02, baseH + 0.04, topH, .white, flags: ghost)
        let u0 = -w / 2 + 0.01, u1 = w / 2 - 0.05
        let v0: Float = 0.01, v1 = d - 0.05
        for (uu, vv) in [(u0, v0), (u1, v0), (u0, v1), (u1, v1)] {
            p.box(uu, uu + 0.04, vv, vv + 0.04, baseH + 0.04, topH, .white, tint: gold, solid: false)
        }
        p.box(-w / 2 - 0.01, w / 2 + 0.01, -0.01, 0.03, topH, topH + 0.04, .white, tint: gold, solid: false)
        p.box(-w / 2 - 0.01, w / 2 + 0.01, d - 0.03, d + 0.01, topH, topH + 0.04, .white, tint: gold, solid: false)
        p.box(-w / 2 - 0.01, -w / 2 + 0.03, 0.03, d - 0.03, topH, topH + 0.04, .white, tint: gold, solid: false)
        p.box(w / 2 - 0.03, w / 2 + 0.01, 0.03, d - 0.03, topH, topH + 0.04, .white, tint: gold, solid: false)
        let shelves: [Float] = tall ? [baseH + 0.04, 0.9, 1.35] : [baseH + 0.04]
        for (k, ys) in shelves.enumerated() {
            if k > 0 { p.box(-w / 2 + 0.04, w / 2 - 0.04, 0.04, d - 0.04, ys, ys + 0.02, .white, tint: CityTint.limestone, solid: false) }
            let count = max(1, Int(w / 0.45))
            for i in 0..<count {
                let uc = -w / 2 + (Float(i) + 0.5) * (w / Float(count))
                let kind = hash(seed + i, k) % 3
                let top = ys + (k > 0 ? 0.02 : 0)
                if kind == 0 {
                    p.box(uc - 0.07, uc + 0.07, d * 0.5 - 0.07, d * 0.5 + 0.07, top, top + 0.22, .white, tint: gold, solid: false, shape: .cylinder)
                } else if kind == 1 {
                    p.box(uc - 0.14, uc + 0.14, d * 0.5 - 0.1, d * 0.5 + 0.1, top, top + 0.05, .brick, tint: cherry, solid: false)
                    p.box(uc - 0.12, uc + 0.12, d * 0.5 - 0.08, d * 0.5 + 0.08, top + 0.05, top + 0.09, .linen, tint: CityTint.wall(1), solid: false)
                } else {
                    p.box(uc - 0.08, uc + 0.08, d * 0.5 - 0.08, d * 0.5 + 0.08, top, top + 0.12, .dressed, tint: stone, solid: false)
                    p.box(uc - 0.1, uc + 0.1, d * 0.5 - 0.1, d * 0.5 + 0.1, top + 0.12, top + 0.24, .sandstone, tint: bronze, solid: false, shape: .dome)
                }
            }
        }
        return true
    }

    /// A tall school trophy cabinet, wall mounted: walnut frame, glass front you can see through, shelves of gold cups,
    /// facing +v. Footprint: width x 0.45, height 2.0 m (tall cover; keep it off windows).
    @discardableResult
    static func trophyCase(_ p: Placer, width: Float = 2.0, seed: Int = 0) -> Bool {
        let w = max(width, 1.0)
        guard p.reserve(-w / 2, w / 2, 0, 0.45, gap: 0.4) else { return false }
        p.box(-w / 2, w / 2, 0, 0.45, 0, 0.5, .wagon, tint: walnut)
        p.box(-w / 2, w / 2, 0.02, 0.43, 0.5, 1.95, .white, flags: ghost)
        p.box(-w / 2, w / 2, 0, 0.03, 0.5, 1.95, .plaster, tint: tealCloth, solid: false)
        p.box(-w / 2, -w / 2 + 0.04, 0, 0.45, 0.5, 1.95, .wagon, tint: walnut, solid: false)
        p.box(w / 2 - 0.04, w / 2, 0, 0.45, 0.5, 1.95, .wagon, tint: walnut, solid: false)
        p.box(-w / 2, w / 2, 0, 0.45, 1.95, 2.0, .wagon, tint: walnut, solid: false)
        let count = max(2, Int(w / 0.5))
        for k in 0..<3 {
            let ys = 0.5 + Float(k) * 0.48
            p.box(-w / 2 + 0.04, w / 2 - 0.04, 0.04, 0.42, ys, ys + 0.025, .white, tint: silver, solid: false)
            for i in 0..<count {
                let uc = -w / 2 + (Float(i) + 0.5) * (w / Float(count))
                let tall = Float(hash(seed + i, k) % 3) * 0.05
                p.box(uc - 0.07, uc + 0.07, 0.13, 0.27, ys + 0.025, ys + 0.08, .wagon, tint: walnut, solid: false)
                p.box(uc - 0.06, uc + 0.06, 0.14, 0.26, ys + 0.08, ys + 0.3 + tall, .white, tint: gold, solid: false, shape: .cylinder)
            }
        }
        return true
    }

    /// A marble bust on a stone pedestal, indoors or out. Footprint: 0.6 x 0.6 (back at v 0), height 1.7 m.
    @discardableResult
    static func bust(_ p: Placer, tint: UInt8 = CityTint.limestone) -> Bool {
        let s = sink(p)
        guard p.reserve(-0.3, 0.3, 0, 0.6, gap: 0.4) else { return false }
        p.box(-0.3, 0.3, 0, 0.6, -s, 0.15, .dressed, tint: tint)
        p.box(-0.22, 0.22, 0.08, 0.52, 0.15, 1.05, .dressed, tint: tint)
        p.box(-0.27, 0.27, 0.03, 0.57, 1.05, 1.12, .dressed, tint: tint)
        p.box(-0.21, 0.21, 0.19, 0.41, 1.12, 1.36, .white, solid: false, shape: .dome)
        p.box(-0.06, 0.06, 0.24, 0.36, 1.34, 1.46, .white, solid: false)
        p.box(-0.1, 0.1, 0.2, 0.4, 1.44, 1.68, .white, solid: false, shape: .dome)
        return true
    }

    /// A monument: three-step stone plinth with a bronze plaque, topped with the gothic statue model.
    /// Footprint: u -1.8...1.8, v 0...3.6 (centre at v 1.8), height 2.0 m plinth + 1.7 m statue. Indoors or out
    /// (plan on a lobby 6 m or more wide; the statue is a prop).
    @discardableResult
    static func monument(_ p: Placer, tint: UInt8 = CityTint.limestone, statue: Bool = true) -> Bool {
        let s = sink(p)
        guard p.reserve(-1.8, 1.8, 0, 3.6) else { return false }
        p.box(-1.8, 1.8, 0, 3.6, -s, 0.18, .dressed, tint: tint)
        p.box(-1.45, 1.45, 0.35, 3.25, 0.18, 0.36, .dressed, tint: tint)
        p.box(-0.8, 0.8, 1.0, 2.6, 0.36, 1.9, .dressed, tint: CityTint.granite)
        p.box(-0.88, 0.88, 0.92, 2.68, 1.9, 2.0, .dressed, tint: tint)
        p.box(-0.45, 0.45, 0.97, 1.0, 0.9, 1.4, .white, tint: gold, solid: false)
        if statue { p.prop("gothic_statue", 0, 1.8, y: 2.0, yaw: .pi, scale: 0.9, solid: nil) }
        return true
    }

    // MARK: columns and flags

    private static func buildColumn(_ p: Placer, _ H: Float, round: Bool, tint: UInt8, sunk: Float) {
        p.box(-0.45, 0.45, 0, 0.9, -sunk, 0.28, .dressed, tint: tint)
        p.box(-0.38, 0.38, 0.07, 0.83, 0.28, 0.4, .dressed, tint: tint)
        p.box(-0.33, 0.33, 0.12, 0.78, 0.4, H - 0.4, .dressed, tint: tint, shape: round ? .cylinder : .box)
        p.box(-0.38, 0.38, 0.07, 0.83, H - 0.4, H - 0.28, .dressed, tint: tint)
        p.box(-0.45, 0.45, 0, 0.9, H - 0.28, H, .dressed, tint: tint)
    }

    /// A stone column on a base, indoors or out. `height` is floor to the top of the capital (2.4 m or more); a round
    /// shaft (cylinder) or a square pilaster. Footprint: 0.9 x 0.9 (back at v 0). Tall cover, 0.66 m wide.
    @discardableResult
    static func column(_ p: Placer, height: Float = 3.4, round: Bool = true, tint: UInt8 = CityTint.limestone) -> Bool {
        let H = max(height, 2.0)
        guard p.reserve(-0.45, 0.45, 0, 0.9, gap: 0.4) else { return false }
        buildColumn(p, H, round: round, tint: tint, sunk: sink(p))
        return true
    }

    /// A row of columns along u with a stone entablature on top and a low platform in front. Columns are centred on
    /// v = 0.45; `height` is to the capital tops, the entablature adds 0.7 m (set `entablature` false indoors under low
    /// ceilings). Footprint: ((count - 1) * spacing + 1.0) wide, v 0...1.5, columns `spacing` apart (keep 2.2 or more).
    @discardableResult
    static func colonnade(_ p: Placer, count: Int = 5, spacing: Float = 3.2, height: Float = 4.5, entablature: Bool = true,
                          round: Bool = true, tint: UInt8 = CityTint.limestone) -> Bool {
        let n = max(2, min(count, 14)), sp = max(spacing, 2.2), H = max(height, 2.4)
        let half = Float(n - 1) * sp * 0.5 + 0.5
        guard p.reserve(-half, half, 0, 1.5, gap: 0.4) else { return false }
        let s = sink(p)
        p.box(-half, half, 0, 1.5, -s, 0.14, .dressed, tint: CityTint.lightConcrete)
        for i in 0..<n {
            let uc = -Float(n - 1) * sp * 0.5 + Float(i) * sp
            buildColumn(sub(p, uc, 0, y: 0.14), H - 0.14, round: round, tint: tint, sunk: 0.14)
        }
        if entablature {
            p.box(-half, half, 0.05, 0.85, H, H + 0.45, .dressed, tint: tint)
            p.box(-half - 0.1, half + 0.1, -0.05, 0.95, H + 0.45, H + 0.7, .dressed, tint: CityTint.limestone)
        }
        return true
    }

    private static func drawFlag(_ p: Placer, _ f: Flag, hoist h: Float, dir s: Float, length L: Float, top: Float, height H: Float, v: Float) {
        let t: Float = 0.015, pr: Float = 0.012
        func u(_ a: Float) -> Float { h + s * L * a }
        func band(_ a0: Float, _ a1: Float, _ b0: Float, _ b1: Float, _ mat: CityMat, _ tint: UInt8, _ prud: Float) {
            p.box(u(a0), u(a1), v - t - prud, v + t + prud, top - H * b1, top - H * b0, mat, tint: tint, solid: false)
        }
        switch f {
        case .usa:
            band(0, 1, 0, 1, .linen, 0, 0)
            for k in [0, 2, 4, 6] { band(0, 1, Float(k) / 7, Float(k + 1) / 7, .brick, 0, pr) }
            band(0, 0.42, 0, 4.0 / 7, .linen, flagBlue, pr * 1.6)
            band(0.17, 0.25, 0.2, 0.34, .linen, 0, pr * 2.4)
        case .texas:
            band(0, 1, 0, 0.5, .linen, 0, 0)
            band(0, 1, 0.5, 1, .brick, 0, pr)
            band(0, 0.34, 0, 1, .linen, flagBlue, pr * 1.6)
            band(0.1, 0.24, 0.38, 0.62, .linen, 0, pr * 2.4)
        case .orange:
            band(0, 1, 0, 1, .linen, CityTint.burntOrange, 0)
            band(0.28, 0.72, 0.35, 0.65, .linen, 0, pr)
        case .navy:
            band(0, 1, 0, 1, .linen, flagBlue, 0)
            band(0, 1, 0.42, 0.58, .linen, 0, pr)
        }
    }

    /// An indoor flag on a weighted stand (gold finial, flag flying to the right, or to the left with `side` -1), facing
    /// +v. Footprint: u -0.3...1.25 (-1.25...0.3 for side -1), v 0...0.5; the flag is not solid. Height 2.6 m.
    @discardableResult
    static func flagStand(_ p: Placer, flag: Flag = .usa, side: Int = 1) -> Bool {
        let sg: Float = side < 0 ? -1 : 1
        let u0: Float = sg > 0 ? -0.3 : -1.25, u1: Float = sg > 0 ? 1.25 : 0.3
        guard p.reserve(u0, u1, 0, 0.5, gap: 0.3) else { return false }
        p.box(-0.22, 0.22, 0.03, 0.47, 0, 0.1, .metal, tint: gunmetal, shape: .cylinder)
        p.box(-0.025, 0.025, 0.225, 0.275, 0.1, 2.55, .white, tint: gold, shape: .cylinder)
        p.box(-0.05, 0.05, 0.2, 0.3, 2.55, 2.65, .white, tint: gold, solid: false, shape: .dome)
        drawFlag(p, flag, hoist: 0.03 * sg, dir: sg, length: 1.15, top: 2.4, height: 0.78, v: 0.25)
        return true
    }

    /// A tall outdoor flagpole on a granite base, flying one to three flags (the first on top). Footprint: u -0.5...2.8,
    /// v 0...1.0 (flags fly toward +u; facing decides which way); the pole is a 14 cm box that collides. `height` 5 to 16 m.
    @discardableResult
    static func flagpole(_ p: Placer, height: Float = 9, flags: [Flag] = [.usa, .texas]) -> Bool {
        let H = min(max(height, 5), 16)
        guard p.reserve(-0.5, 2.8, 0, 1.0, gap: 0.4) else { return false }
        let s = sink(p)
        p.box(-0.45, 0.45, 0.05, 0.95, -s, 0.4, .dressed, tint: CityTint.granite)
        p.box(-0.3, 0.3, 0.2, 0.8, 0.4, 0.5, .dressed, tint: CityTint.limestone)
        p.box(-0.07, 0.07, 0.43, 0.57, 0.5, H, .white, tint: silver, shape: .cylinder)
        p.box(-0.12, 0.12, 0.38, 0.62, H, H + 0.24, .white, tint: gold, solid: false, shape: .dome)
        var top = H - 0.3
        for f in flags.prefix(3) {
            drawFlag(p, f, hoist: 0.05, dir: 1, length: 2.2, top: top, height: 1.45, v: 0.5)
            top -= 1.6
        }
        return true
    }

    /// A hanging cloth banner on a wall, facing +v, in `tint` with a pale stripe and a gold device. Not solid.
    /// Footprint: width x 0.1 against the wall; `top` is the rod's height (default 3.1 m), `length` how far it hangs.
    @discardableResult
    static func wallBanner(_ p: Placer, width: Float = 0.9, top: Float = 3.1, length: Float = 2.2, tint: UInt8 = CityTint.burntOrange) -> Bool {
        let w = max(width, 0.4), l = max(length, 0.8)
        guard p.fits(-w / 2, w / 2, 0, 0.1) else { return false }
        p.box(-w / 2 - 0.06, w / 2 + 0.06, 0.02, 0.08, top, top + 0.05, .white, tint: gold, solid: false)
        p.box(-w / 2, w / 2, 0.03, 0.06, top - l, top, .linen, tint: tint, solid: false)
        p.box(-w / 2 + 0.05, w / 2 - 0.05, 0.05, 0.075, top - l, top - l + 0.07, .linen, tint: 0, solid: false)
        p.box(-w * 0.18, w * 0.18, 0.05, 0.075, top - l * 0.55, top - l * 0.3, .white, tint: gold, solid: false, shape: .dome)
        p.box(-w / 2 + 0.05, w / 2 - 0.05, 0.05, 0.07, top - 0.3, top - 0.24, .linen, tint: 0, solid: false)
        return true
    }

    // MARK: boards, fixtures, floor and rails

    /// A cork notice board with a walnut frame and pinned papers, flat on the wall, facing +v. Not solid.
    /// Footprint: width x 0.1; y 1.0...1.9 m.
    @discardableResult
    static func noticeBoard(_ p: Placer, width: Float = 1.6, seed: Int = 0) -> Bool {
        let w = max(width, 0.6)
        guard p.fits(-w / 2, w / 2, 0, 0.1) else { return false }
        p.box(-w / 2, w / 2, 0.0, 0.03, 1.0, 1.9, .sandstone, tint: CityTint.wall(2), solid: false)
        p.box(-w / 2 - 0.04, w / 2 + 0.04, 0.0, 0.05, 1.9, 1.94, .wagon, tint: walnut, solid: false)
        p.box(-w / 2 - 0.04, w / 2 + 0.04, 0.0, 0.05, 0.96, 1.0, .wagon, tint: walnut, solid: false)
        p.box(-w / 2 - 0.04, -w / 2, 0.0, 0.05, 1.0, 1.9, .wagon, tint: walnut, solid: false)
        p.box(w / 2, w / 2 + 0.04, 0.0, 0.05, 1.0, 1.9, .wagon, tint: walnut, solid: false)
        let papers: [UInt8] = [0, 12, 48, 0, 10, 36]
        let n = max(3, Int(w / 0.3))
        for i in 0..<n {
            let uc = -w / 2 + (Float(i) + 0.5) * (w / Float(n)) + Float(hash(seed, i) % 5 - 2) * 0.02
            let yc = 1.25 + Float(hash(seed + 3, i) % 5) * 0.09
            p.box(uc - 0.1, uc + 0.1, 0.03, 0.04, yc - 0.14, yc + 0.14, .white, tint: papers[hash(seed, i + 1) % papers.count], solid: false)
        }
        return true
    }

    /// A stainless drinking fountain (floor standing, with a backsplash), facing +v. Footprint: 0.5 x 0.4, height 1.1 m.
    @discardableResult
    static func drinkingFountain(_ p: Placer) -> Bool {
        guard p.reserve(-0.25, 0.25, 0, 0.4, gap: 0.4) else { return false }
        p.box(-0.25, 0.25, 0, 0.4, 0, 0.9, .steel, tint: 0)
        p.box(-0.27, 0.27, 0, 0.42, 0.9, 0.95, .steel, tint: CityTint.lightConcrete)
        p.box(-0.15, 0.15, 0.08, 0.32, 0.945, 0.96, .metal, tint: gunmetal, solid: false)
        p.box(-0.27, 0.27, 0, 0.05, 0.95, 1.2, .steel, tint: CityTint.lightConcrete, solid: false)
        p.box(-0.02, 0.02, 0.28, 0.33, 0.95, 1.04, .white, tint: silver, solid: false)
        p.box(-0.1, 0.1, 0.42, 0.44, 0.35, 0.7, .metal, tint: tealCloth, solid: false)
        return true
    }

    /// A floor medallion (state seal): dark granite ring, brass ring, limestone field and a compass cross, flat on the
    /// floor and walkable. Footprint: 2 x radius square (v 0...2R, centre at v = R); radius 0.8 to 3 m. Not solid.
    @discardableResult
    static func sealMedallion(_ p: Placer, radius: Float = 1.6) -> Bool {
        let R = min(max(radius, 0.8), 3.0)
        guard take(p, -R, R, 0, 2 * R, sides: 0) else { return false }
        func disc(_ r: Float, _ y0: Float, _ y1: Float, _ mat: CityMat, _ tint: UInt8) {
            p.box(-r, r, R - r, R + r, y0, y1, mat, tint: tint, solid: false, shape: .cylinder)
        }
        disc(R, 0.01, 0.014, .dressed, CityTint.darkConcrete)
        disc(R * 0.92, 0.014, 0.018, .metal, gold)
        disc(R * 0.84, 0.018, 0.022, .dressed, CityTint.limestone)
        disc(R * 0.56, 0.022, 0.026, .dressed, CityTint.granite)
        disc(R * 0.5, 0.026, 0.03, .dressed, CityTint.limestone)
        p.box(-R * 0.8, R * 0.8, R - 0.05, R + 0.05, 0.03, 0.034, .white, tint: gold, solid: false)
        p.box(-0.05, 0.05, R * 0.2, R * 1.8, 0.03, 0.034, .white, tint: gold, solid: false)
        disc(R * 0.14, 0.034, 0.038, .metal, gold)
        return true
    }

    /// A stone balustrade with turned balusters and a capped rail: chest-high, collides as one solid, indoors or out
    /// (stair landings, galleries, terraces). Footprint: length x 0.35, height 1.0 m (0.8 to 1.2).
    @discardableResult
    static func balustrade(_ p: Placer, length: Float = 3, height: Float = 1.0, tint: UInt8 = CityTint.limestone) -> Bool {
        let L = max(length, 0.8), H = min(max(height, 0.8), 1.2), s = sink(p)
        guard p.reserve(-L / 2, L / 2, 0, 0.35, gap: 0.4) else { return false }
        p.box(-L / 2, L / 2, 0, 0.35, 0, H, .dressed, tint: tint, flags: ghost)
        p.box(-L / 2, L / 2, 0.02, 0.33, -s, 0.22, .dressed, tint: tint, solid: false)
        let n = max(2, Int((L - 0.5) / 0.26))
        for i in 0..<n {
            let uc = -L / 2 + 0.25 + (Float(i) + 0.5) * ((L - 0.5) / Float(n))
            p.box(uc - 0.045, uc + 0.045, 0.13, 0.22, 0.22, H - 0.12, .dressed, tint: tint, solid: false, shape: .cylinder)
        }
        p.box(-L / 2 - 0.02, L / 2 + 0.02, -0.01, 0.36, H - 0.12, H, .dressed, tint: tint, solid: false)
        p.box(-L / 2, -L / 2 + 0.22, 0.06, 0.29, -s, H + 0.06, .dressed, tint: tint, solid: false)
        p.box(L / 2 - 0.22, L / 2, 0.06, 0.29, -s, H + 0.06, .dressed, tint: tint, solid: false)
        return true
    }

    /// Brass posts joined by red velvet rope (crowd control for queues and exhibits), facing +v. Not solid.
    /// Footprint: length x 0.4 (posts every 2.5 m or less). Height 0.95 m.
    @discardableResult
    static func stanchions(_ p: Placer, length: Float = 3) -> Bool {
        let L = max(length, 1.0)
        guard take(p, -L / 2 - 0.17, L / 2 + 0.17, 0, 0.4, sides: 0.15) else { return false }
        let posts = Int((L / 2.5).rounded(.up)) + 1
        var xs: [Float] = []
        for i in 0..<posts { xs.append(-L / 2 + L * Float(i) / Float(posts - 1)) }
        for x in xs {
            p.box(x - 0.17, x + 0.17, 0.03, 0.37, 0, 0.03, .white, tint: gold, solid: false, shape: .cylinder)
            p.box(x - 0.025, x + 0.025, 0.175, 0.225, 0.03, 0.92, .white, tint: gold, solid: false, shape: .cylinder)
            p.box(x - 0.05, x + 0.05, 0.15, 0.25, 0.92, 1.0, .white, tint: gold, solid: false, shape: .dome)
        }
        for i in 0..<(posts - 1) {
            p.beam(float3(xs[i], 0.84, 0.2), float3(xs[i + 1], 0.8, 0.2), radius: 0.025, .brick, tint: 0)
        }
        return true
    }

    // MARK: Capitol and gallery

    /// A church-style bench for galleries, chapels and courtrooms: tall panelled back (1.05 m), plank seat, end panels,
    /// facing +v. Footprint: length x 0.66. Chest-high cover; rows 1.0 m apart work.
    @discardableResult
    static func pew(_ p: Placer, length: Float = 2.4, gap: Float = 0.3) -> Bool {
        let L = max(length, 1.0)
        guard take(p, -L / 2, L / 2, 0, 0.66, sides: gap, back: gap, front: gap) else { return false }
        p.box(-L / 2, L / 2, 0.14, 0.66, 0.42, 0.46, .sandstone, tint: oak)
        p.box(-L / 2, L / 2, 0.06, 0.14, 0.46, 1.0, .wagon, tint: walnut)
        p.box(-L / 2, L / 2, 0.03, 0.17, 1.0, 1.06, .wagon, tint: walnut)
        p.box(-L / 2, L / 2 , 0.14, 0.62, 0.1, 0.42, .wagon, tint: walnut, solid: false)
        p.box(-L / 2, -L / 2 + 0.06, 0.03, 0.66, 0, 1.08, .wagon, tint: walnut)
        p.box(L / 2 - 0.06, L / 2, 0.03, 0.66, 0, 1.08, .wagon, tint: walnut)
        return true
    }

    /// A legislator's desk and chair per seat (walnut, green leather inlay, pigeonhole back), facing +v. `gap` is kept
    /// clear in front and behind; neighbours along u butt up. Footprint: seats * 0.95 wide, v 0...1.1, desk top 0.78 m.
    @discardableResult
    static func chamberDesk(_ p: Placer, seats: Int = 2, gap: Float = 0.3) -> Bool {
        let n = max(1, min(seats, 4))
        let w = Float(n) * 0.95
        guard take(p, -w / 2, w / 2, 0, 1.1, sides: 0.02, back: gap, front: gap) else { return false }
        let u0 = -w / 2, u1 = w / 2
        for i in 0..<n {
            let uc = u0 + 0.475 + Float(i) * 0.95
            p.box(uc - 0.25, uc + 0.25, 0.08, 0.5, 0.42, 0.48, .linen, tint: greenCloth)
            p.box(uc - 0.25, uc + 0.25, 0.03, 0.08, 0.48, 1.05, .linen, tint: greenCloth)
            p.box(uc - 0.18, uc + 0.18, 0.15, 0.4, 0, 0.42, .wagon, tint: walnut)
        }
        p.box(u0, u1, 0.55, 1.1, 0.74, 0.78, .wagon, tint: walnut)
        p.box(u0 + 0.05, u1 - 0.05, 0.6, 0.98, 0.78, 0.785, .linen, tint: greenCloth, solid: false)
        p.box(u0, u1, 0.98, 1.1, 0.78, 1.0, .wagon, tint: walnut)
        p.box(u0, u0 + 0.05, 0.57, 1.08, 0, 0.74, .wagon, tint: walnut)
        p.box(u1 - 0.05, u1, 0.57, 1.08, 0, 0.74, .wagon, tint: walnut)
        p.box(u0 + 0.05, u1 - 0.05, 1.04, 1.08, 0.3, 0.74, .brick, tint: cherry)
        return true
    }

    /// The presiding officer's rostrum: a walnut platform with a step, a tall granite-topped desk, a high-backed chair
    /// and a gold seal on the wall, facing +v (the chamber). Footprint: u -1.7...1.7, v 0...2.8; desk top 1.56 m.
    @discardableResult
    static func rostrum(_ p: Placer) -> Bool {
        guard p.reserve(-1.7, 1.7, 0, 2.8) else { return false }
        p.box(-1.7, 1.7, 0, 2.4, 0, 0.4, .wagon, tint: walnut)
        p.box(-1.68, 1.68, 0, 2.38, 0.4, 0.415, .floor, tint: walnut)
        p.box(-1.2, 1.2, 2.4, 2.8, 0, 0.2, .wagon, tint: walnut)
        p.box(-0.9, 0.9, 1.3, 1.9, 0.4, 1.5, .wagon, tint: walnut)
        p.box(-0.96, 0.96, 1.25, 1.95, 1.5, 1.56, .dressed, tint: CityTint.granite)
        p.box(-0.7, 0.7, 1.9, 1.93, 0.6, 1.4, .brick, tint: cherry, solid: false)
        p.box(0.5, 0.66, 1.55, 1.7, 1.56, 1.6, .brick, tint: cherry, solid: false)
        p.beam(float3(-0.3, 1.56, 1.5), float3(-0.3, 1.8, 1.62), radius: 0.01, .metal, tint: gunmetal)
        p.box(-0.35, 0.35, 0.5, 1.05, 0.8, 0.9, .linen, tint: greenCloth)
        p.box(-0.35, 0.35, 0.42, 0.5, 0.9, 1.75, .linen, tint: greenCloth)
        p.box(-0.25, 0.25, 0.65, 0.9, 0.4, 0.8, .wagon, tint: walnut)
        p.box(-0.65, 0.65, 0.03, 0.07, 1.95, 3.15, .white, tint: gold, solid: false, shape: .cylinder)
        p.box(-0.5, 0.5, 0.07, 0.1, 2.1, 3.0, .dressed, tint: CityTint.darkConcrete, solid: false, shape: .cylinder)
        p.box(-0.2, 0.2, 0.1, 0.13, 2.4, 2.7, .white, tint: gold, solid: false)
        p.box(-0.06, 0.06, 0.1, 0.13, 2.25, 2.85, .white, tint: gold, solid: false)
        return true
    }

    /// A black granite memorial wall with a limestone cap and rows of engraved names, indoors or out.
    /// Footprint: length x 0.5, height 1.2 m (1.0 to 1.5): chest-high cover.
    @discardableResult
    static func memorialWall(_ p: Placer, length: Float = 4, height: Float = 1.2) -> Bool {
        let L = max(length, 1.5), H = min(max(height, 1.0), 1.5), s = sink(p)
        guard p.reserve(-L / 2, L / 2, 0, 0.5, gap: 0.4) else { return false }
        p.box(-L / 2, L / 2, 0.05, 0.45, -s, H, .dressed, tint: CityTint.darkConcrete)
        p.box(-L / 2 - 0.03, L / 2 + 0.03, 0, 0.5, H, H + 0.08, .dressed, tint: CityTint.limestone)
        p.box(-L / 2 - 0.03, L / 2 + 0.03, 0.02, 0.48, -s, 0.12, .dressed, tint: CityTint.limestone)
        for k in 0..<4 {
            let y = 0.3 + Float(k) * (H - 0.45) / 4
            let frac = 0.55 + 0.1 * Float(hash(k, Int(L * 10)) % 4)
            p.box(-L * frac / 2, L * frac / 2, 0.45, 0.46, y, y + 0.05, .white, tint: silver, solid: false)
        }
        p.box(-0.35, 0.35, 0.45, 0.47, H - 0.18, H - 0.1, .white, tint: gold, solid: false)
        return true
    }

    // MARK: room layout helpers

    private static func opposite(_ w: DecorRoom.Wall) -> DecorRoom.Wall {
        switch w {
        case .a0: return .a1
        case .a1: return .a0
        case .b0: return .b1
        case .b1: return .b0
        }
    }

    /// True when the wall is an outer wall of the building (it may have windows), false for the dividing wall's side.
    /// Gallery rooms have no windows.
    private static func tallWallOK(_ room: DecorRoom, _ w: DecorRoom.Wall) -> Bool {
        if room.record.id == -1 { return true }
        let r = room.rect, i = room.record.inner
        switch w {
        case .a0: return abs(r.a0 - i.a0) > 0.2
        case .a1: return abs(r.a1 - i.a1) > 0.2
        case .b0: return abs(r.b0 - i.b0) > 0.2
        case .b1: return abs(r.b1 - i.b1) > 0.2
        }
    }

    /// The wall of the room the nearest door is in, if there is one on this floor.
    private static func entranceWall(_ room: DecorRoom) -> DecorRoom.Wall? {
        let r = room.rect
        var best: (d: Float, w: DecorRoom.Wall)?
        for d in room.record.doors where abs(d.y - room.y) < 1.5 {
            let l = room.record.local(d)
            let da = max(r.a0 - l.x, 0, l.x - r.a1), db = max(r.b0 - l.y, 0, l.y - r.b1)
            let dist = (da * da + db * db).squareRoot()
            guard dist < 1.5 else { continue }
            let cands: [(Float, DecorRoom.Wall)] = [(abs(l.x - r.a0), .a0), (abs(l.x - r.a1), .a1), (abs(l.y - r.b0), .b0), (abs(l.y - r.b1), .b1)]
            guard let m = cands.min(by: { $0.0 < $1.0 }) else { continue }
            if best == nil || dist < best!.d { best = (dist, m.1) }
        }
        return best?.w
    }

    /// A frame for fields of furniture: l runs from the front wall away from it, s across, both in metres. Placers made
    /// here have the back of the piece at (l, s) and face toward the front wall, away from it, or along s.
    private struct Lay {
        enum Face { case front, rear, sPlus, sMinus }
        let room: DecorRoom
        let ctx: DecorContext
        let front: DecorRoom.Wall

        var aFront: Bool { front == .a0 || front == .a1 }
        var length: Float { aFront ? room.width : room.depth }
        var span: Float { aFront ? room.depth : room.width }
        var rear: DecorRoom.Wall { KitCivic.opposite(front) }
        var sides: [DecorRoom.Wall] { aFront ? [.b0, .b1] : [.a0, .a1] }

        func ab(_ l: Float, _ s: Float) -> (Float, Float) {
            switch front {
            case .a0: return (l, s)
            case .a1: return (room.width - l, s)
            case .b0: return (s, l)
            case .b1: return (s, room.depth - l)
            }
        }

        func dir(_ f: Face) -> float2 {
            let toFront: float2
            switch front {
            case .a0: toFront = float2(-1, 0)
            case .a1: toFront = float2(1, 0)
            case .b0: toFront = float2(0, -1)
            case .b1: toFront = float2(0, 1)
            }
            let sPlus = aFront ? float2(0, 1) : float2(1, 0)
            switch f {
            case .front: return toFront
            case .rear: return -toFront
            case .sPlus: return sPlus
            case .sMinus: return -sPlus
            }
        }

        func placer(l: Float, s: Float, _ f: Face) -> Placer {
            let (a, b) = ab(l, s)
            let d = dir(f)
            let turn = Placer.turn(facing: room.record.alongX ? d : float2(d.y, d.x))
            return ctx.placer(room, u: a / room.width, v: b / room.depth, turn: turn)
        }

        /// +1 when a piece placed here has its +u pointing toward +s, else -1.
        func uSign(l: Float, s: Float, _ f: Face) -> Float {
            let p1 = placer(l: l, s: s, f), p2 = placer(l: l, s: s + 1, f)
            let d = float2(p2.origin.x - p1.origin.x, p2.origin.z - p1.origin.z)
            return simd_dot(d, p1.right) >= 0 ? 1 : -1
        }

        /// Along-wall metres of an l range, on one of the side walls.
        func wallRange(_ l0: Float, _ l1: Float) -> (Float, Float) {
            let len = length
            return (front == .a1 || front == .b1) ? (len - l1, len - l0) : (l0, l1)
        }
    }

    /// Keeps every door of the building that opens into this room clear (a 4.4 m square centred on it), whatever the
    /// area itself keeps, so no furnisher can wall a doorway in.
    private static func guardDoors(_ room: DecorRoom) {
        let r = room.rect
        for d in room.record.doors where abs(d.y - room.y) < 1.5 {
            let l = room.record.local(d)
            let da = max(r.a0 - l.x, 0, l.x - r.a1), db = max(r.b0 - l.y, 0, l.y - r.b1)
            guard da < 1.2 && db < 1.2 else { continue }
            room.area.claim(room.record.worldRect(DRect(l.x - 2.2, l.x + 2.2, l.y - 2.2, l.y + 2.2)), y: room.y)
        }
    }

    /// The layout whose front wall is opposite the entrance, or on a short wall when there is none.
    private static func layout(_ room: DecorRoom, _ ctx: DecorContext, bias: Float = 6) -> Lay {
        guardDoors(room)
        let ent = entranceWall(room)
        var best: (Float, DecorRoom.Wall) = (-1e9, .a0)
        for w in DecorRoom.Wall.allCases {
            let l: Float = (w == .a0 || w == .a1) ? room.width : room.depth
            var sc = l
            if let e = ent {
                if w == e { sc -= 100 } else if w == opposite(e) { sc += bias }
            }
            sc += ctx.rng.range(0, 0.01)
            if sc > best.0 { best = (sc, w) }
        }
        return Lay(room: room, ctx: ctx, front: best.1)
    }

    private struct Item {
        var width: Float
        var after: Float = 0.2
        var build: (Placer) -> Bool
    }

    /// Walks along a wall placing pieces end to end: `pick` is told how much wall is left and returns the next piece
    /// (or nil to stop). A piece that doesn't fit (a door, the stairs, loot) is skipped and the walk moves on.
    private static func fillWall(_ room: DecorRoom, _ ctx: DecorContext, _ wall: DecorRoom.Wall, from: Float = 0.1, to: Float? = nil,
                                 pick: (Float) -> Item?) {
        let len = room.wallLength(wall)
        let end = min(to ?? len, len) - 0.1
        var c = from, n = 0
        while c < end - 0.4 && n < 60 {
            n += 1
            guard let item = pick(end - c), item.width <= end - c + 0.001 else { break }
            let t = (c + item.width * 0.5) / len
            if item.build(ctx.placer(room, wall: wall, at: t)) { c += item.width + item.after } else { c += 0.3 }
        }
    }

    private static func pickTint(_ ctx: DecorContext, _ tints: [UInt8]) -> UInt8 { tints[ctx.rng.int(tints.count)] }

    private static func bannerTop(_ room: DecorRoom) -> Float { min(3.1, room.height - 0.4) }

    // MARK: room furnishers

    /// A tiered lecture hall: stage with lectern and screen at the front wall, rows of seats on risers with side
    /// aisles (and a centre aisle from 10 m wide), flags and banners on the front wall. The front wall is the one
    /// opposite the entrance (or a short end). Needs about 4 x 4 m; the full effect from 10 x 8 m.
    static func furnishLectureHall(_ room: DecorRoom, _ ctx: DecorContext) {
        room.record.use(room, .civic)
        let lay = layout(room, ctx)
        let L = lay.length, S = lay.span
        guard L >= 3, S >= 3 else { return }
        let seat = pickTint(ctx, [CityTint.siding(7), 53, 10, CityTint.siding(3), 54])
        var stageD: Float = 0
        if L >= 6 && S >= 5 {
            stageD = L >= 12 ? 2.2 : 1.8
            let sw = min(max(S - 2.4, 2.4), 7.0)
            var placed = false
            for f in [Float(0.5), 0.3, 0.7] where !placed {
                placed = lectureStage(lay.placer(l: 0, s: S * f, .rear), width: sw, depth: stageD)
            }
            if !placed { stageD = 0 }
        } else {
            chalkboard(ctx.placer(room, wall: lay.front, at: 0.5), width: min(S - 0.8, 3.4))
            lectern(lay.placer(l: 0.1, s: S * 0.5, .rear))
        }
        if S >= 9 {
            for (t, fl) in [(Float(0.08), Flag.usa), (0.92, Flag.texas)] {
                let x = S * t
                let toward: Float = x < S / 2 ? 1 : -1
                let sg = lay.uSign(l: 0.3, s: x, .rear)
                flagStand(lay.placer(l: 0.3, s: x, .rear), flag: fl, side: sg * toward > 0 ? 1 : -1)
            }
        }
        // Rows of seats, nearest the stage first.
        let first = (stageD > 0 ? stageD + 0.4 : 1.8) + 1.0
        let m: Float = S >= 6 ? 1.0 : 0.5
        var blocks: [(Float, Float)] = [(m, S - m)]
        if S >= 10 { let a = S / 2 - 0.6; blocks = [(m, a), (S - a, S - m)] }
        var lb = first + 1.2, i = 0
        while lb <= L - 0.9 + 0.01 && i < 16 {
            let rise = min(Float(i), 3) * 0.14
            for (s0, s1) in blocks {
                let seats = min(10, Int((s1 - s0 - 0.12) / 0.55))
                if seats >= 2 { lectureRow(lay.placer(l: lb, s: (s0 + s1) * 0.5, .front), seats: seats, rise: rise, gap: 0.3, upholstery: seat) }
            }
            lb += 1.5
            i += 1
        }
        if S >= 8 {
            for t in [Float(0.2), 0.8] {
                wallBanner(ctx.placer(room, wall: lay.front, at: t), top: bannerTop(room), length: min(2.2, room.height - 1.3))
            }
        }
    }

    /// A school classroom: chalkboard and teacher's desk at the front, lockers and low shelves on the sides, pairs of
    /// student desks in rows with aisles (singles in narrow rooms), a notice board and a flag. 4 x 4 m and up.
    static func furnishClassroom(_ room: DecorRoom, _ ctx: DecorContext) {
        room.record.use(room, .office)
        let lay = layout(room, ctx)
        let L = lay.length, S = lay.span
        guard L >= 3, S >= 3 else { return }
        let seat = pickTint(ctx, [CityTint.burntOrange, CityTint.siding(7), CityTint.siding(3), 53])
        chalkboard(ctx.placer(room, wall: lay.front, at: 0.5), width: min(S - 1.2, 4.8))
        if S >= 8 { projectorScreen(ctx.placer(room, wall: lay.front, at: 0.18), width: 2.0) }
        for sx in [S - 1.5, 1.5, S * 0.5] where S >= 3.4 {
            if teacherDesk(lay.placer(l: 0.05, s: sx, .rear)) { break }
        }
        // Lockers and shelves first, desks fill what is left.
        if L >= 7 && tallWallOK(room, lay.rear) {
            let tint = pickTint(ctx, [CityTint.siding(7), 10, CityTint.siding(3), 54])
            fillWall(room, ctx, lay.rear, from: 0.3, to: min(room.wallLength(lay.rear), 6.5)) { _ in
                Item(width: 1.53, after: 0.05) { lockerBank($0, units: 5, tint: tint) }
            }
        }
        if S >= 6 && L >= 6 {
            let (w0, w1) = lay.wallRange(L * 0.45, L - 0.4)
            for w in lay.sides {
                fillWall(room, ctx, w, from: w0, to: w1) { _ in Item(width: 2.8, after: 0.6) { libraryLowShelf($0, bays: 3, height: 1.0, seed: ctx.rng.int(99)) } }
            }
        }
        if let w = lay.sides.last, S >= 5 {
            let (a, b) = lay.wallRange(L * 0.3, L * 0.3 + 1.8)
            _ = b
            noticeBoard(ctx.placer(room, wall: w, at: (a + 0.9) / room.wallLength(w)), width: 1.6, seed: ctx.rng.int(50))
        }
        if S >= 7 {
            let toward: Float = 1
            let sg = lay.uSign(l: 0.3, s: 0.6, .rear)
            flagStand(lay.placer(l: 0.3, s: 0.6, .rear), flag: .texas, side: sg * toward > 0 ? 1 : -1)
        }
        // Student desks.
        let pair = S >= 5
        let dw: Float = pair ? 1.4 : 0.7, aisle: Float = 0.95
        let edge: Float = 1.1
        let n = Int((S - 2 * edge + aisle) / (dw + aisle))
        guard n >= 1 else { return }
        let total = Float(n) * dw + Float(n - 1) * aisle
        let s0 = (S - total) * 0.5 + dw * 0.5
        var lb: Float = (L < 6 ? 2.0 : 2.9) + 1.1
        while lb <= L - 0.9 + 0.01 {
            for k in 0..<n where !ctx.rng.chance(0.1) {
                classroomDesk(lay.placer(l: lb, s: s0 + Float(k) * (dw + aisle), .front), pair: pair, seat: seat)
            }
            lb += 1.9
        }
    }

    /// A public library: circulation desk at the front wall, a row of reading tables, ranks of tall stacks (with a cross
    /// aisle when long) and chest-high reference shelves, low shelves along the walls, study carrels, a book cart.
    /// Works from about 5 x 5 m (a few stacks and a table); at 14 x 10 and up it is a proper library.
    static func furnishLibrary(_ room: DecorRoom, _ ctx: DecorContext) {
        room.record.use(room, .civic)
        let lay = layout(room, ctx)
        let L = lay.length, S = lay.span
        guard L >= 3, S >= 3 else { return }
        let sideM0: Float = tallWallOK(room, lay.sides[0]) ? 0.6 : 1.4
        let sideM1: Float = tallWallOK(room, lay.sides[1]) ? 0.6 : 1.4
        let rearM: Float = tallWallOK(room, lay.rear) ? 0.6 : 1.3
        var zStart: Float = 0.8
        if S >= 4.6 && L >= 6 {
            let w = min(3.6, S - 1.6)
            for f in [Float(0.5), 0.3, 0.7] {
                if circulationDesk(lay.placer(l: 0, s: S * f, .rear), width: w) { zStart = 2.15 + 0.9; break }
            }
        }
        // Reference shelves and carrels along the walls.
        let (w0, w1) = lay.wallRange(zStart - 0.4, L - 0.4)
        if S >= 6 && w1 - w0 > 2 {
            for w in lay.sides {
                fillWall(room, ctx, w, from: w0, to: w1) { _ in Item(width: 2.8, after: 0.5 + ctx.rng.range(0, 0.8)) { libraryLowShelf($0, bays: 3, height: 1.05, seed: ctx.rng.int(99)) } }
            }
        }
        if S >= 6 && tallWallOK(room, lay.rear) {
            fillWall(room, ctx, lay.rear, from: 0.4) { rem in
                if ctx.rng.chance(0.6) { return Item(width: 2.7, after: 0.8) { studyCarrel($0, desks: 3) } }
                return Item(width: 0.9, after: 0.4) { _ in true }
            }
        }
        // Reading tables.
        if S >= 7 && L >= 10 {
            let cnt = max(1, min(3, Int((S - 2.6 + 0.9) / 3.0)))
            let total = Float(cnt) * 2.1 + Float(cnt - 1) * 0.9
            for k in 0..<cnt {
                readingTable(lay.placer(l: zStart, s: (S - total) * 0.5 + 1.05 + Float(k) * 3.0, .rear), seats: 4)
            }
            zStart += 1.95 + 0.9
        }
        // Stacks run along l, side by side across s.
        let zEnd = L - rearM
        let avail = zEnd - zStart
        let sFirst = max(sideM0, S >= 6 ? 1.6 : 0.8)
        let sLast = S - max(sideM1, S >= 6 ? 1.6 : 0.8)
        if avail >= 2.2 && sLast - sFirst >= 0.6 {
            let rows = Int((sLast - sFirst - 0.6) / 2.0) + 1
            let used = Float(rows - 1) * 2.0 + 0.6
            let sStart = sFirst + (sLast - sFirst - used) * 0.5
            for k in 0..<rows {
                let s = sStart + Float(k) * 2.0
                let height: Float = ctx.rng.chance(0.25) ? 1.3 : 2.1
                if avail > 8.5 {
                    let seg = Int(((avail - 1.5) * 0.5 - 0.1) / 0.9)
                    let len = Float(seg) * 0.9 + 0.1
                    libraryStack(lay.placer(l: zStart + len * 0.5, s: s, .sPlus), bays: seg, height: height, seed: k * 13)
                    libraryStack(lay.placer(l: zEnd - len * 0.5, s: s, .sPlus), bays: seg, height: height, seed: k * 13 + 5)
                } else {
                    let bays = min(6, Int((avail - 0.1) / 0.9))
                    if bays >= 1 {
                        let len = Float(bays) * 0.9 + 0.1
                        libraryStack(lay.placer(l: zStart + len * 0.5, s: s, .sPlus), bays: bays, height: height, seed: k * 13)
                    }
                }
            }
        }
        bookCart(lay.placer(l: zStart - 0.1, s: S * 0.8, .rear), seed: ctx.rng.int(30))
        if S >= 8 {
            noticeBoard(ctx.placer(room, wall: lay.front, at: 0.12), width: 1.4, seed: 4)
            wallBanner(ctx.placer(room, wall: lay.front, at: 0.88), top: bannerTop(room), length: min(2.0, room.height - 1.3), tint: 53)
        }
    }

    /// A grand lobby or rotunda: reception desk at the front wall flanked by flags, a floor seal (or a monument when it is
    /// big), rings of columns, two security lanes near the entrance, benches, display cases and busts along the walls,
    /// banners. Anything from 4 x 4 m (desk, bench, flag) to 25 x 20 m.
    static func furnishLobby(_ room: DecorRoom, _ ctx: DecorContext) {
        room.record.use(room, .civic)
        let lay = layout(room, ctx)
        let L = lay.length, S = lay.span
        guard L >= 3, S >= 3 else { return }
        // Desk at the front wall, flags flanking it.
        var deskS: Float?
        let dw = min(3.8, S - 2.0)
        if S >= 4.6 {
            for f in [Float(0.5), 0.3, 0.7] where deskS == nil {
                if receptionDesk(lay.placer(l: 0, s: S * f, .rear), width: dw) { deskS = S * f }
            }
        }
        if let ds = deskS, S >= 7.5 {
            for dir in [Float(-1), 1] {
                let x = ds + dir * (dw / 2 + 0.7)
                let sg = lay.uSign(l: 0.2, s: x, .rear)
                flagStand(lay.placer(l: 0.2, s: x, .rear), flag: dir < 0 ? .usa : .texas, side: sg * dir > 0 ? 1 : -1)
            }
        }
        // Centrepiece.
        if min(L, S) >= 6 {
            if min(L, S) >= 11 && ctx.rng.chance(0.5) {
                monument(lay.placer(l: L * 0.5 + 1.8, s: S * 0.5, .front))
            } else {
                let r = min(max(min(L, S) * 0.17, 1.0), 2.6)
                sealMedallion(lay.placer(l: L * 0.5 - r, s: S * 0.5, .rear), radius: r)
            }
        }
        // Security near the entrance.
        if L >= 13 && S >= 9 {
            let lbScr = L - 4.2
            let lanes = S >= 12 ? 2 : 1
            for k in 0..<lanes {
                let x = S * 0.5 + (Float(k) - Float(lanes - 1) * 0.5) * 2.9
                screeningLane(lay.placer(l: lbScr, s: x, .front))
            }
            securityDesk(lay.placer(l: lbScr - 1.6, s: S * 0.5 + (lanes == 2 ? 4.3 : 3.0), .rear))
        }
        // Columns.
        if L >= 10 && S >= 9 {
            let h = max(room.height - 0.02, 2.6)
            for sx in [Float(2.4), S - 2.4] {
                var l: Float = 3.8
                while l <= L - 3.8 {
                    column(lay.placer(l: l - 0.45, s: sx, .rear), height: h, round: true)
                    l += 4.4
                }
            }
        }
        // Along the walls.
        for w in lay.sides + [lay.rear] {
            let tall = tallWallOK(room, w)
            fillWall(room, ctx, w, from: 0.2) { _ in
                let r = ctx.rng.float()
                if r < 0.30 { return Item(width: 1.8, after: 0.8 + ctx.rng.range(0, 1.5)) { waitingBench($0, length: 1.8) } }
                if r < 0.50 && tall { return Item(width: 1.8, after: 1.0 + ctx.rng.range(0, 1.2)) { displayCase($0, width: 1.8, depth: 0.6, tall: true, seed: ctx.rng.int(40)) } }
                if r < 0.70 { return Item(width: 0.6, after: 1.2 + ctx.rng.range(0, 2.0)) { bust($0) } }
                if r < 0.85 { return Item(width: 1.6, after: 1.0 + ctx.rng.range(0, 1.2)) { displayCase($0, width: 1.6, depth: 0.7, seed: ctx.rng.int(40)) } }
                return Item(width: 2.0, after: 1.5 + ctx.rng.range(0, 1.5)) { stoneBench($0, length: 2.0) }
            }
        }
        for t in [Float(0.2), 0.5, 0.8] where ctx.rng.chance(0.7) {
            for w in lay.sides + [lay.rear] where S >= 6 {
                wallBanner(ctx.placer(room, wall: w, at: t), top: bannerTop(room), length: min(2.4, room.height - 1.3))
            }
        }
    }

    /// A school or campus hallway for narrow, long rooms (1.9 m and wider): lockers (full and half height) and trophy
    /// cases on the inner wall, notice boards, drinking fountains and benches on the outer wall, which is kept low
    /// for the windows. Rooms wider than 6.5 m also get an island of back-to-back lockers down the middle.
    static func furnishHallway(_ room: DecorRoom, _ ctx: DecorContext) {
        room.record.use(room, .hall)
        guardDoors(room)
        let alongA = room.width >= room.depth
        let long: [DecorRoom.Wall] = alongA ? [.b0, .b1] : [.a0, .a1]
        let short = min(room.width, room.depth), len = max(room.width, room.depth)
        guard short >= 1.9, len >= 3 else { return }
        let tint = pickTint(ctx, [CityTint.siding(7), 10, CityTint.siding(3), 54, 53])
        let tint2 = pickTint(ctx, [10, CityTint.siding(7), CityTint.siding(3)])
        let ordered = long.sorted { tallWallOK(room, $0) && !tallWallOK(room, $1) }
        for (idx, w) in ordered.enumerated() {
            if short < 3.4 && idx == 1 && tallWallOK(room, ordered[0]) { break }
            let tall = tallWallOK(room, w)
            if tall {
                fillWall(room, ctx, w, from: 0.2) { _ in
                    let r = ctx.rng.float()
                    if r < 0.65 {
                        let u = 4 + ctx.rng.int(5)
                        return Item(width: Float(u) * 0.305, after: 0.05) { lockerBank($0, units: u, tiers: ctx.rng.chance(0.3) ? 2 : 1, tint: ctx.rng.chance(0.3) ? tint2 : tint) }
                    }
                    if r < 0.82 { return Item(width: 2.0, after: 0.3) { trophyCase($0, width: 2.0, seed: ctx.rng.int(30)) } }
                    return Item(width: 1.5, after: 0) { _ in true }
                }
            } else {
                fillWall(room, ctx, w, from: 0.3) { _ in
                    let r = ctx.rng.float()
                    if r < 0.5 { return Item(width: 1.8, after: 1.0 + ctx.rng.range(0, 2.5)) { hallBench($0, length: 1.8) } }
                    if r < 0.65 { return Item(width: 0.5, after: 3.0 + ctx.rng.range(0, 3)) { drinkingFountain($0) } }
                    return Item(width: 1.6, after: 2.0 + ctx.rng.range(0, 2.5)) { noticeBoard($0, width: 1.6, seed: ctx.rng.int(60)) }
                }
            }
        }
        // Notice boards where the inner wall has gaps.
        if let w = ordered.first, tallWallOK(room, w) {
            let l = room.wallLength(w)
            var c: Float = 1.0
            while c < l - 1.0 {
                noticeBoard(ctx.placer(room, wall: w, at: c / l), width: 1.4, seed: Int(c * 7))
                c += 3.3
            }
        }
        // A locker island down the middle of a wide hall.
        if short >= 6.5 {
            let lay = Lay(room: room, ctx: ctx, front: alongA ? .a0 : .b0)
            var l: Float = 2.5
            while l + 2.4 < lay.length - 2.0 {
                lockerBank(lay.placer(l: l + 1.2, s: lay.span * 0.5, .sPlus), units: 8, both: true, tint: tint)
                l += 2.44 + 1.8
            }
        }
    }

    /// A museum or exhibit hall: wall cases (tall on inner walls, low under windows), banners, a grid of table cases,
    /// busts and benches through the middle with lanes between, and a monument with rope stanchions when the room
    /// is 12 x 9 m or more. From about 5 x 5 m.
    static func furnishMuseum(_ room: DecorRoom, _ ctx: DecorContext) {
        room.record.use(room, .civic)
        let lay = layout(room, ctx)
        let L = lay.length, S = lay.span
        guard L >= 3, S >= 3 else { return }
        // Centrepiece first.
        var centre: (Float, Float)?
        if L >= 12 && S >= 9 {
            if monument(lay.placer(l: L * 0.5 + 1.8, s: S * 0.5, .front)) { centre = (L * 0.5, S * 0.5) }
        }
        for w in DecorRoom.Wall.allCases {
            let tall = tallWallOK(room, w)
            fillWall(room, ctx, w, from: 0.2) { _ in
                let r = ctx.rng.float()
                if tall && r < 0.5 { return Item(width: 2.0, after: 0.8 + ctx.rng.range(0, 1.5)) { displayCase($0, width: 2.0, depth: 0.6, tall: true, seed: ctx.rng.int(40)) } }
                if r < 0.35 { return Item(width: 1.8, after: 1.2 + ctx.rng.range(0, 1.5)) { displayCase($0, width: 1.8, depth: 0.7, seed: ctx.rng.int(40)) } }
                if r < 0.55 { return Item(width: 0.6, after: 1.4 + ctx.rng.range(0, 2)) { bust($0) } }
                if r < 0.7 { return Item(width: 1.8, after: 1.5 + ctx.rng.range(0, 2)) { stoneBench($0, length: 1.8) } }
                return Item(width: 1.0, after: 0.5) { _ in true }
            }
        }
        // The grid in the middle.
        var l: Float = 3.2
        var i = 0
        while l <= L - 3.0 {
            var s: Float = 2.8
            var j = 0
            while s <= S - 2.6 {
                if let c = centre, abs(c.0 - l) < 3.5 && abs(c.1 - s) < 3.5 { s += 3.4; j += 1; continue }
                let r = ctx.rng.float()
                let face: Lay.Face = (i + j) % 2 == 0 ? .rear : .front
                let off: Float = face == .rear ? -0.5 : 0.5
                if r < 0.5 {
                    displayCase(lay.placer(l: l + off, s: s, face), width: 1.8, depth: 1.0, seed: ctx.rng.int(40))
                } else if r < 0.72 {
                    bust(lay.placer(l: l + (face == .rear ? -0.3 : 0.3), s: s, face))
                } else if r < 0.88 {
                    stoneBench(lay.placer(l: l + (face == .rear ? -0.2 : 0.2), s: s, face), length: 2.0, back: false)
                }
                s += 3.4
                j += 1
            }
            l += 3.4
            i += 1
        }
        if centre != nil {
            stanchions(lay.placer(l: L * 0.5 - 3.4, s: S * 0.5, .rear), length: 3.6)
        }
        for t in [Float(0.15), 0.5, 0.85] {
            let w = lay.sides[ctx.rng.int(2)]
            if S >= 6 { wallBanner(ctx.placer(room, wall: w, at: t), top: bannerTop(room), length: min(2.4, room.height - 1.3), tint: pickTint(ctx, [10, 53, CityTint.siding(7)])) }
        }
    }

    /// A legislative chamber: the rostrum and flags at the front wall, rows of members' desks facing it with aisles,
    /// and (from 16 m deep) a public gallery of pews behind a balustrade with a gap in the middle. Rooms from 6 x 5 m
    /// get at least a lectern and a few desks.
    static func furnishChamber(_ room: DecorRoom, _ ctx: DecorContext) {
        room.record.use(room, .civic)
        let lay = layout(room, ctx)
        let L = lay.length, S = lay.span
        guard L >= 3, S >= 3 else { return }
        var stageD: Float = 1.6
        if S >= 6.5 && L >= 7 {
            var ok = false
            for f in [Float(0.5), 0.35, 0.65] where !ok { ok = rostrum(lay.placer(l: 0, s: S * f, .rear)) }
            stageD = ok ? 2.8 : 0
        } else {
            stageD = lectern(lay.placer(l: 0.1, s: S * 0.5, .rear)) ? 1.6 : 0
        }
        if S >= 8 {
            for (t, fl) in [(Float(0.08), Flag.usa), (0.92, Flag.texas)] {
                let x = S * t
                let toward: Float = x < S / 2 ? 1 : -1
                let sg = lay.uSign(l: 0.3, s: x, .rear)
                flagStand(lay.placer(l: 0.3, s: x, .rear), flag: fl, side: sg * toward > 0 ? 1 : -1)
            }
            for t in [Float(0.22), 0.78] {
                wallBanner(ctx.placer(room, wall: lay.front, at: t), top: bannerTop(room), length: min(2.2, room.height - 1.3), tint: navyCloth)
            }
        }
        let hasGallery = L >= 16 && S >= 7
        let galleryStart = L - 4.2
        // Desks.
        let m: Float = S >= 6 ? 1.0 : 0.5
        var blocks: [(Float, Float)] = [(m, S - m)]
        if S >= 11 { let a = S / 2 - 0.7; blocks = [(m, a), (S - a, S - m)] }
        var lb = stageD + 0.6 + 1.1
        var row = 0
        while lb <= (hasGallery ? galleryStart - 0.8 : L - 0.9) && row < 12 {
            for (s0, s1) in blocks {
                var cursor = s0
                var inRun = 0
                while cursor + 1.9 <= s1 + 0.01 {
                    chamberDesk(lay.placer(l: lb, s: cursor + 0.95, .front), seats: 2, gap: 0.3)
                    cursor += 1.9
                    inRun += 1
                    if inRun == 3 { cursor += 1.0; inRun = 0 }
                }
            }
            lb += 1.9
            row += 1
        }
        if hasGallery {
            // Balustrade across the room with a gap, then two rows of pews.
            let gapW: Float = 1.6
            let seg = (S - 2 * 0.8 - gapW) * 0.5
            if seg >= 1.5 {
                balustrade(lay.placer(l: galleryStart, s: 0.8 + seg * 0.5, .rear), length: seg)
                balustrade(lay.placer(l: galleryStart, s: S - 0.8 - seg * 0.5, .rear), length: seg)
            }
            for k in 0..<2 {
                let lbp = L - 0.05 - Float(k) * 1.0
                for (s0, s1) in [(Float(0.8), S * 0.5 - 0.8), (S * 0.5 + 0.8, S - 0.8)] {
                    let n = max(1, Int((s1 - s0) / 2.4))
                    let w = (s1 - s0) / Float(n)
                    for q in 0..<n where w >= 1.2 {
                        pew(lay.placer(l: lbp, s: s0 + w * (Float(q) + 0.5), .front), length: w - 0.15, gap: 0.2)
                    }
                }
            }
        }
    }

    /// A public waiting room (courthouse, DMV, clinic): a counter at the front wall, rows of bench seating facing it with
    /// side aisles and a centre aisle, drinking fountain, notice boards and flags. From 5 x 5 m.
    static func furnishWaitingRoom(_ room: DecorRoom, _ ctx: DecorContext) {
        room.record.use(room, .lobby)
        let lay = layout(room, ctx)
        let L = lay.length, S = lay.span
        guard L >= 3, S >= 3 else { return }
        let seat = pickTint(ctx, [53, CityTint.siding(7), 10, CityTint.siding(3)])
        var counterD: Float = 0.6
        if S >= 4.6 {
            let w = min(4.4, S - 2.0)
            for f in [Float(0.5), 0.3, 0.7] {
                if receptionDesk(lay.placer(l: 0, s: S * f, .rear), width: w) { counterD = 1.9; break }
            }
        }
        noticeBoard(ctx.placer(room, wall: lay.sides[0], at: 0.35), width: 1.6, seed: 2)
        noticeBoard(ctx.placer(room, wall: lay.sides[1], at: 0.6), width: 1.6, seed: 5)
        if S >= 7 { wallBanner(ctx.placer(room, wall: lay.front, at: 0.1), top: bannerTop(room), length: 2.0, tint: navyCloth) }
        // A fountain and a flag at the back.
        if L >= 7 { drinkingFountain(lay.placer(l: L - 0.05, s: S - 0.5, .front)) }
        if S >= 7 {
            let sg = lay.uSign(l: 0.3, s: 0.6, .rear)
            flagStand(lay.placer(l: 0.3, s: 0.6, .rear), flag: .usa, side: sg > 0 ? 1 : -1)
        }
        // Benches facing the counter.
        let m: Float = S >= 6 ? 1.0 : 0.6
        var blocks: [(Float, Float)] = [(m, S - m)]
        if S >= 9 { let a = S / 2 - 0.6; blocks = [(m, a), (S - a, S - m)] }
        var lb = counterD + 1.6 + 0.55
        while lb <= L - 0.9 + 0.01 {
            for (s0, s1) in blocks {
                let n = max(1, Int((s1 - s0 + 0.2) / 1.8))
                let w = min(1.6, (s1 - s0) / Float(n) - 0.2)
                if w < 1.0 { continue }
                for q in 0..<n {
                    let sc = (s0 + s1) * 0.5 + (Float(q) - Float(n - 1) * 0.5) * (w + 0.2)
                    waitingBench(lay.placer(l: lb, s: sc, .front), length: w, seat: seat)
                }
            }
            lb += 1.9
        }
    }

    // MARK: outdoor arrangements

    /// A placer at base-local (u, v) turned `rot` quarter turns more than the base.
    private typealias At = (Float, Float, Int) -> Placer

    /// Quarter turns (relative to the base placer) that face base-local direction (du, dv).
    private static func rotToward(_ base: Placer, _ du: Float, _ dv: Float) -> Int {
        let d = base.right * du + base.forward * dv
        return ((Placer.turn(facing: d) - base.facing) % 4 + 4) % 4
    }

    private static func outdoorAt(_ ctx: DecorContext, _ base: Placer) -> At {
        return { u, v, rot in
            let w = base.world(u, v)
            return ctx.outdoors(w.x, w.z, turn: base.facing + rot)
        }
    }

    private static func buildPlaza(_ base: Placer, _ at: At) {
        // Monument in the middle, three flagpoles behind it, benches round it, a memorial wall at the back.
        monument(at(0, -1.8, 0))
        let poles: [(Float, Float, [Flag])] = [(-5.7, 9, [.usa, .texas]), (-1.9, 8, [.texas]), (1.9, 8, [.orange])]
        for (u, h, f) in poles { flagpole(at(u, -6.0, 0), height: h, flags: f) }
        memorialWall(at(0, -9.2, 0), length: 7)
        let toRight = rotToward(base, 1, 0), toLeft = rotToward(base, -1, 0), toBack = rotToward(base, 0, -1)
        stoneBench(at(-4.4, -1.2, toRight), length: 1.8)
        stoneBench(at(4.4, -1.2, toLeft), length: 1.8)
        stoneBench(at(-2.6, 3.4, toBack), length: 1.8)
        stoneBench(at(2.6, 3.4, toBack), length: 1.8)
        bust(at(-6.2, 1.0, 0))
        bust(at(6.2, 1.0, 0))
    }

    /// A civic plaza about 15 x 14 m: a monument on its steps, three flagpoles flying the US, Texas and burnt-orange flags
    /// behind it, granite benches round it, a black granite memorial wall at the back and two busts. `turn` faces the
    /// open front (the way visitors arrive). Cover: the monument, the wall and the benches.
    static func arrangeFlagPlaza(_ ctx: DecorContext, x: Float, z: Float, turn: Int) {
        let base = ctx.outdoors(x, z, turn: turn)
        buildPlaza(base, outdoorAt(ctx, base))
    }

    private static func buildPortico(_ base: Placer, _ at: At, count: Int, height: Float) {
        let n = max(3, min(count, 12)), sp: Float = 3.4
        colonnade(at(0, 0, 0), count: n, spacing: sp, height: height, entablature: true)
        let half = Float(n - 1) * sp * 0.5 + 0.5
        let toRight = rotToward(base, 1, 0), toLeft = rotToward(base, -1, 0)
        _ = (toRight, toLeft)
        flagpole(at(-half - 2.4, 3.2, 0), height: 9, flags: [.usa, .texas])
        flagpole(at(half - 0.4, 3.2, 0), height: 9, flags: [.orange])
        var u = -Float(n - 1) * sp * 0.5 + sp * 0.5
        while u < Float(n - 1) * sp * 0.5 {
            stoneBench(at(u, 1.9, 0), length: 1.8, back: true)
            u += sp * 2
        }
        bust(at(-half + 1.2, 3.0, 0))
        bust(at(half - 1.2, 3.0, 0))
    }

    /// A columned portico (a Capitol or hall front): a row of tall round columns on a low platform under a stone
    /// entablature, granite benches between them, two flagpoles and two busts in front. `columns` 3 to 12 at 3.4 m, `height`
    /// to the capital tops (6 to 9 m). Footprint (columns - 1) * 3.4 + 7 wide, 6 deep. `turn` faces the open front.
    static func arrangePortico(_ ctx: DecorContext, x: Float, z: Float, turn: Int, columns: Int = 6, height: Float = 7) {
        let base = ctx.outdoors(x, z, turn: turn)
        buildPortico(base, outdoorAt(ctx, base), count: columns, height: height)
    }

    private static func buildMemorial(_ base: Placer, _ at: At) {
        memorialWall(at(0, 0, 0), length: 7, height: 1.3)
        balustrade(at(-5.6, 0, 0), length: 2.4)
        balustrade(at(5.6, 0, 0), length: 2.4)
        let toBack = rotToward(base, 0, -1)
        stoneBench(at(-1.9, 3.4, toBack), length: 1.8)
        stoneBench(at(1.9, 3.4, toBack), length: 1.8)
        bust(at(-4.3, 1.1, 0))
        bust(at(4.3, 1.1, 0))
        flagpole(at(-1.0, -2.2, 0), height: 7, flags: [.usa])
    }

    /// A small memorial about 13 x 7 m: a long black granite wall with a balustrade at each end, two granite benches facing
    /// it, two busts and a flagpole behind. `turn` faces the open front, where the benches are.
    static func arrangeMemorial(_ ctx: DecorContext, x: Float, z: Float, turn: Int) {
        let base = ctx.outdoors(x, z, turn: turn)
        buildMemorial(base, outdoorAt(ctx, base))
    }

    // MARK: showcase

    static func showcase(_ g: DecorGallery) {
        func slot(_ n: String, _ w: Float, _ d: Float, indoor: Bool = true, _ f: (Placer) -> Void) { f(g.slot(n, width: w, depth: d, indoor: indoor)) }

        slot("lecture-rows", 5.5, 3.4) { p in
            lectureRow(p.moved(0, 0), seats: 6, rise: 0.14)
            lectureRow(p.moved(0, 1.5), seats: 6)
        }
        slot("lecture-stage", 7, 4.2) { p in lectureStage(p.moved(0, 0), width: 5, depth: 2.2) }
        slot("lectern-dais", 6.5, 3.2) { p in
            dais(p.moved(-1.6, 0), width: 3, depth: 1.6)
            lectern(p.moved(1.9, 0))
        }
        slot("projector-screen", 4.5, 1.6) { p in projectorScreen(p, width: 3.2) }
        slot("chalkboard", 5, 1.6) { p in chalkboard(p, width: 3.6) }
        slot("classroom-desk", 4.5, 2.4) { p in
            classroomDesk(p.moved(-1.5, 0))
            classroomDesk(p.moved(0.9, 0), pair: true)
        }
        slot("teacher-desk", 3.5, 2.6) { p in teacherDesk(p) }
        slot("library-stack", 5, 2.2) { p in libraryStack(p, bays: 4, seed: 1) }
        slot("library-low-shelves", 6.5, 2.2) { p in
            libraryStack(p.moved(-1.8, 0), bays: 2, height: 1.3, seed: 6)
            libraryLowShelf(p.moved(1.8, 0), bays: 3, seed: 4)
        }
        slot("reading-table", 4, 3.2) { p in readingTable(p, seats: 4) }
        slot("study-carrel", 4.2, 2.4) { p in studyCarrel(p, desks: 3) }
        slot("book-cart", 2.6, 1.8) { p in bookCart(p) }
        slot("reception-desk", 5, 3) { p in receptionDesk(p) }
        slot("circulation-desk", 5, 3.2) { p in circulationDesk(p) }
        slot("security-desk", 3.6, 2.6) { p in securityDesk(p) }
        slot("detector-xray", 4.6, 3.2) { p in
            metalDetector(p.moved(-1.5, 0))
            xrayConveyor(p.moved(1.2, 0))
        }
        slot("screening-lane", 3.4, 3.2) { p in screeningLane(p) }
        slot("lockers", 6.5, 2.2) { p in
            lockerBank(p.moved(-1.8, 0), units: 6)
            lockerBank(p.moved(1.4, 0), units: 6, tiers: 2, tint: CityTint.burntOrange)
        }
        slot("locker-island", 3.4, 2.4) { p in lockerBank(p.moved(0, 0.3), units: 6, both: true, tint: 49) }
        slot("waiting-bench", 3.4, 1.8) { p in waitingBench(p) }
        slot("hall-and-stone-bench", 6, 1.8) { p in
            hallBench(p.moved(-1.6, 0))
            stoneBench(p.moved(1.6, 0))
        }
        slot("display-case", 5, 2.4) { p in
            displayCase(p.moved(-1.3, 0), width: 1.6, seed: 2)
            displayCase(p.moved(1.2, 0), width: 1.4, depth: 0.6, tall: true, seed: 5)
        }
        slot("trophy-case", 3.6, 2) { p in trophyCase(p, width: 2.2) }
        slot("bust", 2.4, 2) { p in bust(p) }
        slot("monument", 5, 4.6) { p in monument(p) }
        slot("columns", 6, 2.4) { p in
            column(p.moved(-1.5, 0), height: 3.2)
            column(p.moved(1.5, 0), height: 3.2, round: false)
        }
        slot("colonnade", 7, 2.4) { p in colonnade(p, count: 3, spacing: 3.0, height: 3.0) }
        slot("flag-stands", 8, 2) { p in
            flagStand(p.moved(-3.1, 0), flag: .usa)
            flagStand(p.moved(-0.9, 0), flag: .texas)
            flagStand(p.moved(1.3, 0), flag: .orange)
            flagStand(p.moved(3.5, 0), flag: .navy)
        }
        slot("banners-notice", 7, 1.8) { p in
            wallBanner(p.moved(-2.6, 0))
            wallBanner(p.moved(-1.2, 0), width: 0.7, tint: 53)
            noticeBoard(p.moved(1.0, 0))
            wallBanner(p.moved(2.8, 0), width: 1.0, tint: navyCloth)
        }
        slot("drinking-fountain", 2.4, 1.6) { p in drinkingFountain(p) }
        slot("seal-medallion", 6, 5.2) { p in sealMedallion(p.moved(0, 0.4), radius: 2.2) }
        slot("balustrade", 4.6, 1.6) { p in balustrade(p, length: 3.2) }
        slot("stanchions", 4.6, 1.6) { p in stanchions(p, length: 3) }
        slot("pew", 3.4, 2) { p in pew(p) }
        slot("chamber-desks", 7.5, 2.4) { p in
            chamberDesk(p.moved(-2.4, 0), seats: 1)
            chamberDesk(p.moved(0.1, 0), seats: 2)
            chamberDesk(p.moved(2.9, 0), seats: 3)
        }
        slot("rostrum", 5, 4) { p in rostrum(p) }
        slot("memorial-wall", 6, 1.8) { p in memorialWall(p, length: 5) }
        slot("flagpole", 8, 3, indoor: false) { p in flagpole(p.moved(-1.2, 0.4), height: 7, flags: [.usa, .texas]) }
        slot("plaza", 20, 17, indoor: false) { p in buildPlaza(p, { u, v, r in p.moved(u, v + 11.5).turned(r) }) }
        slot("portico", 26, 11, indoor: false) { p in buildPortico(p, { u, v, r in p.moved(u, v + 1).turned(r) }, count: 6, height: 6) }
        slot("memorial", 16, 8, indoor: false) { p in buildMemorial(p, { u, v, r in p.moved(u, v + 1).turned(r) }) }

        let ctx = g.context
        let rooms: [(String, Float, Float, Float, Float, (DecorRoom, DecorContext) -> Void)] = [
            ("lecture-hall", 6, 5, 16, 12, furnishLectureHall),
            ("classroom", 7, 6, 12, 9, furnishClassroom),
            ("library", 8, 6, 22, 14, furnishLibrary),
            ("lobby", 7, 6, 20, 14, furnishLobby),
            ("hallway", 12, 3, 30, 4.5, furnishHallway),
            ("museum", 8, 6, 18, 12, furnishMuseum),
            ("chamber", 8, 7, 20, 18, furnishChamber),
            ("waiting-room", 6, 5, 14, 10, furnishWaitingRoom),
        ]
        let tall: [(String, Float, Float, (DecorRoom, DecorContext) -> Void)] = [
            ("lecture-hall tall", 9, 15, furnishLectureHall),
            ("library tall", 9, 15, furnishLibrary),
            ("lobby tall", 9, 14, furnishLobby),
            ("hallway tall", 3, 17, furnishHallway),
        ]
        for (n, w, d, f) in tall { f(g.room(n, width: w, depth: d), ctx) }
        for (n, sw, sd, lw, ld, f) in rooms {
            f(g.room("\(n) small", width: sw, depth: sd), ctx)
            f(g.room("\(n) large", width: lw, depth: ld), ctx)
        }
    }
}
