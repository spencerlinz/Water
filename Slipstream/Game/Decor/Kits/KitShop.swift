import Foundation
import simd

/// Kit: shop. Shops: shelving aisles, checkout counters, clothes racks, display cases and tables, coolers, shop windows' displays, signs.
/// Catalog page: `Docs/decor/kit-shop.md`.
///
/// Conventions: every piece is `static func piece(_ p: Placer, ...) -> Bool`, back at v = 0 facing +v, centred on u = 0,
/// and reserves its own footprint first (`gap` is the walking gap it claims round itself, 0.45 m by default; wall runs
/// pass 0 so units can sit end to end). Chest-high things get a hidden solid box ("block") for collision, so the drawn
/// parts can be thin and see-through where a real one is (glass cases, coolers) while still stopping bullets.
/// Flat things on a wall and signs hung from a ceiling are not solid and take no floor space: they check nothing.
enum KitShop: DecorKit {
    static let name = "shop"

    // MARK: palette and helpers

    /// Brand colours for signs, header bands and counters: panel material and tint, and the tint of the lettering.
    /// 0 navy, 1 red, 2 orange, 3 forest, 4 charcoal and yellow, 5 teal.
    private static let brands: [(mat: CityMat, tint: UInt8, ink: UInt8)] = [
        (.linen, 48, 7), (.brick, 0, 7), (.linen, 10, 7), (.linen, 8, 7), (.linen, 33, 11), (.linen, 53, 7),
    ]
    static let brandCount = 6
    private static func brand(_ i: Int) -> (mat: CityMat, tint: UInt8, ink: UInt8) { brands[((i % brands.count) + brands.count) % brands.count] }

    private static let goodsPalette: [(CityMat, UInt8)] = [
        (.linen, 33), (.linen, 5), (.linen, 48), (.linen, 8), (.linen, 10), (.linen, 43), (.wood, 12), (.linen, 36),
        (.linen, 7), (.linen, 34), (.linen, 53), (.linen, 42),
    ]
    private static let producePalette: [(CityMat, UInt8)] = [
        (.linen, 5), (.linen, 10), (.linen, 33), (.linen, 14), (.linen, 43), (.linen, 5), (.linen, 8), (.linen, 10),
    ]
    private static let bottlePalette: [(CityMat, UInt8)] = [
        (.linen, 5), (.linen, 8), (.linen, 10), (.linen, 48), (.linen, 33), (.linen, 7), (.linen, 53), (.linen, 43),
    ]
    private static let clothTints: [UInt8] = [34, 35, 36, 39, 42, 19, 24, 33, 6, 11, 43, 10, 16, 48, 49, 53]

    private static func mix(_ a: Int, _ b: Int) -> Int {
        var x = UInt64(truncatingIfNeeded: a) &* 0x9E37_79B9_7F4A_7C15 &+ UInt64(truncatingIfNeeded: b) &* 0xBF58_476D_1CE4_E5B9
        x = (x ^ (x >> 30)) &* 0xBF58_476D_1CE4_E5B9
        x = (x ^ (x >> 27)) &* 0x94D0_49BB_1331_11EB
        return Int((x ^ (x >> 31)) & 0x3FFF_FFFF)
    }
    /// A repeatable number for a spot, so goods differ from piece to piece without touching the section's rng.
    private static func seed(_ p: Placer) -> Int { mix(Int((p.origin.x * 8).rounded()), Int((p.origin.z * 8).rounded())) }

    /// Collision only: a hidden solid box.
    private static func block(_ p: Placer, _ u0: Float, _ u1: Float, _ v0: Float, _ v1: Float, _ y0: Float, _ y1: Float) {
        p.box(u0, u1, v0, v1, y0, y1, .steel, flags: CityBox.solid | CityBox.hidden)
    }

    /// A row of goods standing on a shelf: boxes about `seg` wide, in shop colours, a little different in height.
    private static func stock(_ p: Placer, _ u0: Float, _ u1: Float, _ v0: Float, _ v1: Float, y: Float, h: Float, seed sd: Int,
                              seg: Float = 1.1, palette: [(CityMat, UInt8)]? = nil, solid: Bool = false) {
        let pal = palette ?? goodsPalette
        let n = max(1, Int(((u1 - u0) / seg).rounded()))
        let w = (u1 - u0) / Float(n)
        for i in 0..<n {
            let r = mix(sd, i)
            let g = pal[r % pal.count]
            let hh = h * (0.72 + 0.28 * Float((r >> 8) % 4) / 3)
            p.b.goods[p.box(u0 + Float(i) * w + 0.01, u0 + Float(i + 1) * w - 0.01, v0, v1, y, y + hh, g.0, tint: g.1, solid: solid)] = 1
        }
    }

    /// Lettering on a sign: a row of little blocks that read as words from a few metres.
    private static func lettering(_ p: Placer, _ u0: Float, _ u1: Float, y: Float, h: Float, v0: Float, v1: Float, tint: UInt8, seed sd: Int) {
        var u = u0
        var i = 0
        while u < u1 - 0.06 {
            let r = mix(sd, i + 100)
            let w = 0.07 + Float(r % 4) * 0.045
            if u + w > u1 { break }
            if r % 7 != 0 { p.box(u, u + w, v0, v1, y, y + h, .linen, tint: tint, solid: false) }
            u += w + 0.04
            i += 1
        }
    }

    // MARK: shelving

    /// Shelving against a wall: back panel, uprights every 1.2 m, boards and goods, a brand header on top.
    @discardableResult
    static func wallShelving(_ p: Placer, length: Float = 2.4, height: Float = 2.0, brand bi: Int = 0, gap: Float = 0.45) -> Bool {
        let L = max(0.6, length), hw = L / 2, H = max(0.8, height), D: Float = 0.45
        guard p.reserve(-hw, hw, 0, D, gap: gap) else { return false }
        let br = brand(bi), sd = seed(p)
        p.box(-hw, hw, 0, 0.03, 0, H - 0.04, .linen, tint: 7, solid: false)
        p.box(-hw, hw, 0.03, D, 0, 0.12, .linen, tint: 6, solid: false)
        let mods = max(1, Int((L / 1.2).rounded()))
        for i in 0...mods {
            let c = -hw + L * Float(i) / Float(mods)
            let lo = i == 0 ? -hw : (i == mods ? hw - 0.05 : c - 0.025)
            p.box(lo, lo + 0.05, 0.03, D, 0.12, H - 0.04, .linen, tint: 7, solid: false)
        }
        let tiers = max(2, Int((H - 0.12) / 0.43))
        let g = (H - 0.16) / Float(tiers)
        for k in 0..<tiers {
            let yb = 0.12 + Float(k) * g
            if k > 0 { p.box(-hw + 0.05, hw - 0.05, 0.03, D, yb - 0.015, yb + 0.015, .linen, tint: 6, solid: false) }
            stock(p, -hw + 0.06, hw - 0.06, 0.07, D - 0.04, y: yb + (k > 0 ? 0.015 : 0), h: g * 0.78, seed: mix(sd, k))
        }
        p.box(-hw, hw, 0, D, H - 0.04, H, br.mat, tint: br.tint, solid: false)
        block(p, -hw, hw, 0, D, 0, H)
        return true
    }

    /// A free-standing double-sided aisle shelf, 0.9 m deep with a pegboard spine, brand end panels and header.
    /// Footprint: length x 0.9. Low (1.3 m) is chest-high cover; tall (1.7 m) breaks lines of sight.
    @discardableResult
    static func gondola(_ p: Placer, length: Float = 2.4, height: Float = 1.3, brand bi: Int = 0, gap: Float = 0.45) -> Bool {
        let L = max(0.6, length), hw = L / 2, H = max(0.9, height), D: Float = 0.9, mid = D / 2
        guard p.reserve(-hw, hw, 0, D, gap: gap) else { return false }
        let br = brand(bi), sd = seed(p)
        p.box(-hw + 0.04, hw - 0.04, 0.02, D - 0.02, 0, 0.12, .linen, tint: 6, solid: false)
        p.box(-hw + 0.04, hw - 0.04, mid - 0.025, mid + 0.025, 0.12, H - 0.1, .linen, tint: 7, solid: false)
        p.box(-hw, -hw + 0.04, 0, D, 0, H - 0.1, br.mat, tint: br.tint, solid: false)
        p.box(hw - 0.04, hw, 0, D, 0, H - 0.1, br.mat, tint: br.tint, solid: false)
        p.box(-hw, hw, 0.04, D - 0.04, H - 0.1, H, br.mat, tint: br.tint, solid: false)
        let tiers = max(2, Int((H - 0.22) / 0.34))
        let g = (H - 0.22) / Float(tiers)
        for side in 0..<2 {
            let va = side == 0 ? mid + 0.025 : 0.02, vb = side == 0 ? D - 0.02 : mid - 0.025
            for k in 0..<tiers {
                let yb = 0.12 + Float(k) * g
                if k > 0 { p.box(-hw + 0.04, hw - 0.04, va, vb, yb - 0.015, yb + 0.015, .linen, tint: 6, solid: false) }
                stock(p, -hw + 0.09, hw - 0.09, va + 0.03, vb - 0.03, y: yb + (k > 0 ? 0.015 : 0), h: g * 0.78, seed: mix(sd, k * 2 + side))
            }
        }
        block(p, -hw, hw, 0, D, 0, H)
        return true
    }

    /// Open drinks wall: glass-door cooler 0.8 m deep with lit header, bottles on four shelves.
    @discardableResult
    static func drinkCooler(_ p: Placer, length: Float = 2.4, height: Float = 2.1, brand bi: Int = 0, gap: Float = 0.45) -> Bool {
        let L = max(0.9, length), hw = L / 2, H = max(1.6, height), D: Float = 0.8
        guard p.reserve(-hw, hw, 0, D, gap: gap) else { return false }
        let br = brand(bi), sd = seed(p)
        let top = H - 0.3
        p.box(-hw, hw, 0, 0.05, 0.15, top, .linen, tint: 7, solid: false)
        p.box(-hw, -hw + 0.05, 0.05, D, 0.15, top, .linen, tint: 7, solid: false)
        p.box(hw - 0.05, hw, 0.05, D, 0.15, top, .linen, tint: 7, solid: false)
        p.box(-hw, hw, 0.02, D, 0, 0.15, .iron, tint: 11, solid: false)
        p.box(-hw, hw, 0, D + 0.02, top, H, br.mat, tint: br.tint, solid: false)
        lettering(p, -hw + 0.15, hw - 0.15, y: top + 0.08, h: 0.14, v0: D + 0.02, v1: D + 0.04, tint: br.ink, seed: sd)
        // door frames: top and bottom rails and a mullion between doors
        p.box(-hw + 0.05, hw - 0.05, D - 0.06, D, 0.15, 0.2, .iron, tint: 11, solid: false)
        p.box(-hw + 0.05, hw - 0.05, D - 0.06, D, top - 0.05, top, .iron, tint: 11, solid: false)
        let doors = max(1, Int((L / 0.75).rounded()))
        for i in 0...doors {
            let c = -hw + 0.05 + (L - 0.1) * Float(i) / Float(doors)
            let lo = i == 0 ? -hw + 0.05 : (i == doors ? hw - 0.09 : c - 0.02)
            p.box(lo, lo + 0.04, D - 0.06, D, 0.2, top - 0.05, .iron, tint: 11, solid: false)
            if i < doors {
                let hx = -hw + 0.05 + (L - 0.1) * (Float(i) + 0.88) / Float(doors)
                p.box(hx, hx + 0.025, D, D + 0.03, 0.85, 1.35, .linen, tint: 7, solid: false)
            }
        }
        let tiers = max(2, Int((top - 0.2) / 0.43))
        let g = (top - 0.2) / Float(tiers)
        for k in 0..<tiers {
            let yb = 0.2 + Float(k) * g
            if k > 0 { p.box(-hw + 0.05, hw - 0.05, 0.05, D - 0.06, yb - 0.01, yb + 0.01, .linen, tint: 7, solid: false) }
            stock(p, -hw + 0.1, hw - 0.1, 0.1, D - 0.16, y: yb + (k > 0 ? 0.01 : 0), h: g * 0.78, seed: mix(sd, k), seg: 0.8, palette: bottlePalette)
        }
        block(p, -hw, hw, 0, D, 0, H)
        return true
    }

    /// Island chest freezer: white shell, steel rim, frozen goods in the open top. 0.9 m high.
    @discardableResult
    static func chestFreezer(_ p: Placer, length: Float = 1.8, brand bi: Int = 0, gap: Float = 0.45) -> Bool {
        let L = max(0.9, length), hw = L / 2, D: Float = 0.9
        guard p.reserve(-hw, hw, 0, D, gap: gap) else { return false }
        let br = brand(bi), sd = seed(p)
        p.box(-hw, hw, 0, D, 0, 0.8, .linen, tint: 7)
        p.box(-hw - 0.01, hw + 0.01, 0.0, D + 0.01, 0, 0.1, .iron, tint: 11, solid: false)
        p.box(-hw, hw, D, D + 0.02, 0.3, 0.55, br.mat, tint: br.tint, solid: false)
        p.box(-hw, hw, 0, 0.06, 0.8, 0.9, .linen, tint: 7, solid: false)
        p.box(-hw, hw, D - 0.06, D, 0.8, 0.9, .linen, tint: 7, solid: false)
        p.box(-hw, -hw + 0.06, 0.06, D - 0.06, 0.8, 0.9, .linen, tint: 7, solid: false)
        p.box(hw - 0.06, hw, 0.06, D - 0.06, 0.8, 0.9, .linen, tint: 7, solid: false)
        stock(p, -hw + 0.08, hw - 0.08, 0.1, D - 0.1, y: 0.78, h: 0.1, seed: sd, seg: 0.4)
        return true
    }

    /// Tiered riser against a wall for shoes, boxes or books: three steps, goods on each, a brand board behind.
    @discardableResult
    static func tieredDisplay(_ p: Placer, width: Float = 1.6, brand bi: Int = 0, gap: Float = 0.45) -> Bool {
        let W = max(0.8, width), hw = W / 2, D: Float = 0.9
        guard p.reserve(-hw, hw, 0, D, gap: gap) else { return false }
        let br = brand(bi), sd = seed(p)
        p.box(-hw, hw, 0, 0.04, 0.9, 1.9, br.mat, tint: br.tint, solid: false)
        lettering(p, -hw + 0.2, hw - 0.2, y: 1.55, h: 0.14, v0: 0.04, v1: 0.06, tint: br.ink, seed: sd)
        for t in 0..<3 {
            let v0 = Float(t) * 0.3, h = 0.9 - Float(t) * 0.3
            p.box(-hw, hw, v0, v0 + 0.3, 0, h, .linen, tint: 7)
            stock(p, -hw + 0.06, hw - 0.06, v0 + 0.05, v0 + 0.26, y: h, h: 0.14, seed: mix(sd, t), seg: 0.45)
        }
        return true
    }

    // MARK: counters

    /// Checkout counter: cabinet and worktop 0.92 m high, conveyor belt, register with screen at the u+ end and a lit
    /// lane sign. Customers stand on the +v side; the cashier at v < 0 (`staffSpace` reserves that room, built empty).
    @discardableResult
    static func checkoutCounter(_ p: Placer, length: Float = 2.0, staffSpace: Float = 0, brand bi: Int = 0, tint: UInt8 = CityTint.wall(6), gap: Float = 0.45) -> Bool {
        let L = max(1.4, length), hw = L / 2, D: Float = 0.95
        guard p.reserve(-hw, hw, -staffSpace, D + 0.03, gap: gap) else { return false }
        let br = brand(bi), sd = seed(p)
        p.box(-hw, hw, 0, D, 0, 0.88, .linen, tint: tint)
        p.box(-hw - 0.02, hw + 0.02, -0.03, D + 0.03, 0.88, 0.92, .dressed, tint: 7)
        p.box(-hw, hw, D, D + 0.02, 0.12, 0.45, br.mat, tint: br.tint, solid: false)
        let beltEnd = hw - 0.95
        p.box(-hw + 0.1, beltEnd, 0.45, 0.86, 0.92, 0.945, .iron, tint: 11, solid: false)
        p.box(-hw + 0.1, beltEnd, 0.41, 0.45, 0.92, 0.97, .linen, tint: 6, solid: false)
        p.box(-hw + 0.1, beltEnd, 0.86, 0.9, 0.92, 0.97, .linen, tint: 6, solid: false)
        // register, screen and card reader
        p.box(hw - 0.65, hw - 0.15, 0.1, 0.4, 0.92, 1.02, .iron, tint: 11, solid: false)
        p.box(hw - 0.42, hw - 0.38, 0.22, 0.26, 1.02, 1.18, .iron, tint: 11, solid: false)
        p.box(hw - 0.62, hw - 0.18, 0.2, 0.25, 1.18, 1.4, .iron, tint: 11, solid: false)
        p.box(hw - 0.9, hw - 0.75, 0.55, 0.7, 0.92, 0.99, .linen, tint: 6, solid: false)
        // lane light on a pole at the far end
        p.box(-hw + 0.02, -hw + 0.06, 0.05, 0.09, 0.92, 2.15, .linen, tint: 7, solid: false)
        p.box(-hw - 0.12, -hw + 0.2, 0.03, 0.11, 1.95, 2.3, br.mat, tint: br.tint, solid: false)
        lettering(p, -hw - 0.08, -hw + 0.16, y: 2.05, h: 0.14, v0: 0.11, v1: 0.13, tint: br.ink, seed: sd)
        return true
    }

    /// Service counter (deli, bakery, pharmacy, kiosk): 1.0 m cabinet with a glass case along the front, goods inside.
    @discardableResult
    static func serviceCounter(_ p: Placer, length: Float = 3.0, brand bi: Int = 0, tint: UInt8 = CityTint.wall(6), gap: Float = 0.45) -> Bool {
        let L = max(1.8, length), hw = L / 2, D: Float = 0.85
        guard p.reserve(-hw, hw, 0, D + 0.03, gap: gap) else { return false }
        let br = brand(bi), sd = seed(p)
        let cv0: Float = 0.38, cv1: Float = 0.82
        p.box(-hw, hw, 0, D, 0, 1.0, .linen, tint: tint)
        p.box(-hw - 0.02, hw + 0.02, -0.02, D + 0.03, 1.0, 1.04, .dressed, tint: 7)
        p.box(-hw, hw, D, D + 0.02, 0.35, 0.65, br.mat, tint: br.tint, solid: false)
        let mods = max(1, Int((L / 1.2).rounded()))
        for i in 0...mods {
            let c = -hw + L * Float(i) / Float(mods)
            let lo = i == 0 ? -hw + 0.01 : (i == mods ? hw - 0.05 : c - 0.02)
            p.box(lo, lo + 0.04, cv1 - 0.04, cv1, 1.04, 1.46, .linen, tint: 6, solid: false)
            p.box(lo, lo + 0.04, cv0, cv0 + 0.04, 1.04, 1.46, .linen, tint: 6, solid: false)
        }
        stock(p, -hw + 0.07, hw - 0.07, cv0 + 0.08, cv1 - 0.07, y: 1.04, h: 0.2, seed: sd, seg: 0.8)
        p.box(-hw + 0.04, hw - 0.04, cv0 + 0.04, cv1 - 0.04, 1.27, 1.29, .linen, tint: 51, solid: false)
        stock(p, -hw + 0.07, hw - 0.07, cv0 + 0.1, cv1 - 0.09, y: 1.29, h: 0.14, seed: mix(sd, 9), seg: 0.8)
        p.box(-hw, hw, cv0 - 0.02, cv1 + 0.02, 1.46, 1.49, .linen, tint: 51, solid: false)
        block(p, -hw, hw, cv0, cv1, 1.04, 1.49)
        return true
    }

    /// Glass-topped counter case (jewellery, phones, sweets): 1.0 m, base cabinet, glass above with goods on two levels.
    @discardableResult
    static func displayCase(_ p: Placer, length: Float = 1.4, brand bi: Int = 0, tint: UInt8 = CityTint.wall(6), gap: Float = 0.45) -> Bool {
        let L = max(0.8, length), hw = L / 2, D: Float = 0.6
        guard p.reserve(-hw, hw, 0, D, gap: gap) else { return false }
        let br = brand(bi), sd = seed(p)
        p.box(-hw, hw, 0, D, 0, 0.55, .linen, tint: tint)
        p.box(-hw, hw, D, D + 0.02, 0.15, 0.4, br.mat, tint: br.tint, solid: false)
        let mods = max(1, Int((L / 0.9).rounded()))
        for i in 0...mods {
            let c = -hw + L * Float(i) / Float(mods)
            let lo = i == 0 ? -hw : (i == mods ? hw - 0.04 : c - 0.02)
            p.box(lo, lo + 0.04, 0, 0.04, 0.55, 0.98, .linen, tint: 6, solid: false)
            p.box(lo, lo + 0.04, D - 0.04, D, 0.55, 0.98, .linen, tint: 6, solid: false)
        }
        stock(p, -hw + 0.06, hw - 0.06, 0.1, D - 0.1, y: 0.55, h: 0.12, seed: sd, seg: 0.5)
        p.box(-hw + 0.04, hw - 0.04, 0.06, D - 0.06, 0.74, 0.755, .linen, tint: 51, solid: false)
        stock(p, -hw + 0.08, hw - 0.08, 0.12, D - 0.12, y: 0.755, h: 0.1, seed: mix(sd, 5), seg: 0.5)
        p.box(-hw, hw, 0, D, 0.98, 1.01, .linen, tint: 51, solid: false)
        block(p, -hw, hw, 0, D, 0.55, 1.01)
        return true
    }

    /// Tall glass cabinet against a wall (collectibles, spirits, electronics): wood base, black frame, three glass shelves.
    /// Wider than 0.9 m it becomes a run of cabinets divided by mullions.
    @discardableResult
    static func tallVitrine(_ p: Placer, width: Float = 0.9, height: Float = 1.95, brand bi: Int = 0, gap: Float = 0.45) -> Bool {
        let W = max(0.6, width), hw = W / 2, H = max(1.5, height), D: Float = 0.45
        guard p.reserve(-hw, hw, 0, D, gap: gap) else { return false }
        let br = brand(bi), sd = seed(p)
        p.box(-hw, hw, 0, D, 0, 0.5, .wood)
        p.box(-hw, hw, 0, 0.03, 0.5, H - 0.08, .linen, tint: 51, solid: false)
        let mods = max(1, Int((W / 0.9).rounded()))
        for i in 0...mods {
            let c = -hw + W * Float(i) / Float(mods)
            let lo = i == 0 ? -hw : (i == mods ? hw - 0.04 : c - 0.02)
            p.box(lo, lo + 0.04, 0.03, D, 0.5, H - 0.08, .iron, tint: 11, solid: false)
        }
        p.box(-hw, hw, 0, D, H - 0.08, H, br.mat, tint: br.tint, solid: false)
        let tiers = 3
        let g = (H - 0.58) / Float(tiers)
        for k in 0..<tiers {
            let yb = 0.5 + Float(k) * g
            if k > 0 { p.box(-hw + 0.04, hw - 0.04, 0.05, D - 0.03, yb - 0.01, yb + 0.01, .linen, tint: 51, solid: false) }
            stock(p, -hw + 0.07, hw - 0.07, 0.08, D - 0.1, y: yb + (k > 0 ? 0.01 : 0), h: g * 0.6, seed: mix(sd, k), seg: 0.45)
        }
        block(p, -hw, hw, 0, D, 0, H)
        return true
    }

    // MARK: clothes

    /// Straight clothes rack: two posts on feet, a rail at 1.5 m, a row of garments in assorted colours. The clothes
    /// block movement and bullets between 0.45 and 1.5 m (the feet and posts are free).
    @discardableResult
    static func clothesRack(_ p: Placer, width: Float = 1.2, gap: Float = 0.45) -> Bool {
        let W = max(0.8, width), hw = W / 2, D: Float = 0.6
        guard p.reserve(-hw, hw, 0, D, gap: gap) else { return false }
        let sd = seed(p)
        for s: Float in [-1, 1] {
            let c = s * (hw - 0.05)
            p.box(c - 0.03, c + 0.03, 0.05, D - 0.05, 0, 0.04, .linen, tint: 6, solid: false)
            p.box(c - 0.02, c + 0.02, D / 2 - 0.02, D / 2 + 0.02, 0.04, 1.55, .linen, tint: 7)
        }
        p.beam(float3(-hw + 0.05, 1.5, D / 2), float3(hw - 0.05, 1.5, D / 2), radius: 0.012, .linen, tint: 7)
        let n = max(3, Int((W - 0.2) / 0.27))
        let gw = (W - 0.24) / Float(n)
        for i in 0..<n {
            let r = mix(sd, i)
            let bottom = 0.5 + Float((r >> 6) % 4) * 0.1
            p.box(-hw + 0.12 + Float(i) * gw + 0.01, -hw + 0.12 + Float(i + 1) * gw - 0.01, D / 2 - 0.2, D / 2 + 0.2, bottom, 1.46, .linen,
                  tint: clothTints[(r >> 10) % clothTints.count], solid: false)
        }
        block(p, -hw + 0.1, hw - 0.1, D / 2 - 0.2, D / 2 + 0.2, 0.45, 1.5)
        return true
    }

    /// Round rack: pole on a disc, a drum of garments in two colours, a price card on top. Footprint 1.0 x 1.0; the
    /// garments block between 0.55 and 1.45 m.
    @discardableResult
    static func roundRack(_ p: Placer, gap: Float = 0.45) -> Bool {
        guard p.reserve(-0.5, 0.5, 0, 1.0, gap: gap) else { return false }
        let sd = seed(p)
        p.box(-0.3, 0.3, 0.2, 0.8, 0, 0.04, .linen, tint: 6, shape: .cylinder)
        p.box(-0.02, 0.02, 0.48, 0.52, 0.04, 1.55, .linen, tint: 7)
        p.box(-0.46, 0.46, 0.04, 0.96, 0.62, 1.0, .linen, tint: clothTints[sd % clothTints.count], solid: false, shape: .cylinder)
        p.box(-0.46, 0.46, 0.04, 0.96, 1.0, 1.42, .linen, tint: clothTints[(sd >> 5) % clothTints.count], solid: false, shape: .cylinder)
        p.box(-0.5, 0.5, 0.0, 1.0, 1.42, 1.45, .linen, tint: 7, solid: false, shape: .cylinder)
        p.box(-0.15, 0.15, 0.47, 0.53, 1.55, 1.7, .linen, tint: 10, solid: false)
        block(p, -0.42, 0.42, 0.08, 0.92, 0.55, 1.45)
        return true
    }

    /// Clothes hung on the wall: back board, two rails of garments, a shelf of folded stacks above. Soft: nothing solid.
    /// Fine in front of windows.
    @discardableResult
    static func garmentWall(_ p: Placer, length: Float = 2.4, brand bi: Int = 0, gap: Float = 0.45) -> Bool {
        let L = max(0.9, length), hw = L / 2, D: Float = 0.6
        guard p.reserve(-hw, hw, 0, D, gap: gap) else { return false }
        let br = brand(bi), sd = seed(p)
        p.box(-hw, hw, 0, 0.03, 0.25, 2.25, .linen, tint: 7, solid: false)
        p.beam(float3(-hw, 1.75, 0.3), float3(hw, 1.75, 0.3), radius: 0.012, .linen, tint: 7)
        p.beam(float3(-hw, 0.95, 0.3), float3(hw, 0.95, 0.3), radius: 0.012, .linen, tint: 7)
        for row in 0..<2 {
            let top: Float = row == 0 ? 1.7 : 0.9
            let n = max(2, Int(L / 0.32))
            let w = (L - 0.1) / Float(n)
            for i in 0..<n {
                let r = mix(sd, row * 50 + i)
                let len: Float = row == 0 ? 0.55 + Float(r % 4) * 0.08 : 0.4 + Float(r % 3) * 0.1
                p.box(-hw + 0.05 + Float(i) * w, -hw + 0.05 + Float(i + 1) * w - 0.015, 0.13, 0.47, top - len, top, .linen,
                      tint: clothTints[(r >> 7) % clothTints.count], solid: false)
            }
        }
        p.box(-hw, hw, 0.03, 0.4, 1.96, 2.0, .linen, tint: 7, solid: false)
        stock(p, -hw + 0.05, hw - 0.05, 0.06, 0.36, y: 2.0, h: 0.2, seed: mix(sd, 77), seg: 0.45, palette: clothTints.map { (CityMat.linen, $0) })
        p.box(-hw, hw, 0, 0.04, 2.25, 2.3, br.mat, tint: br.tint, solid: false)
        return true
    }

    /// Fitting rooms: a row of booths 1.1 m wide with a header band, partitions to 2.1 m, a curtain across half the
    /// opening, a mirror and a stool inside. Walk in through the curtain gap. Footprint: count x 1.1 wide, 1.2 deep.
    @discardableResult
    static func fittingRooms(_ p: Placer, count: Int = 3, brand bi: Int = 0, gap: Float = 0.45) -> Bool {
        let n = max(1, min(count, 8)), bw: Float = 1.1, W = Float(n) * bw, hw = W / 2, D: Float = 1.2, H: Float = 2.1
        guard p.reserve(-hw, hw, 0, D, gap: gap) else { return false }
        let br = brand(bi), sd = seed(p)
        p.box(-hw, hw, 0, 0.05, 0, H, .linen, tint: 7)
        for i in 0...n {
            let c = -hw + Float(i) * bw
            let lo = i == 0 ? -hw : (i == n ? hw - 0.05 : c - 0.025)
            p.box(lo, lo + 0.05, 0.05, D - 0.08, 0, H, .linen, tint: 7)
        }
        p.box(-hw, hw, D - 0.08, D, H - 0.3, H, br.mat, tint: br.tint)
        lettering(p, -hw + 0.2, hw - 0.2, y: H - 0.22, h: 0.12, v0: D, v1: D + 0.015, tint: br.ink, seed: sd)
        for i in 0..<n {
            let cx = -hw + (Float(i) + 0.5) * bw
            p.box(cx - 0.5, cx + 0.0, D - 0.06, D - 0.03, 0.15, H - 0.3, .linen, tint: clothTints[mix(sd, i) % clothTints.count], solid: false)
            p.box(cx - 0.3, cx + 0.3, 0.05, 0.065, 0.45, 1.85, .linen, tint: 51, solid: false)
            p.box(cx + 0.12, cx + 0.45, 0.12, 0.45, 0, 0.45, .wood, solid: false)
        }
        return true
    }

    /// A shop mannequin on a round base, 1.78 m tall, in a shirt and trousers. Footprint 0.5 x 0.5. Solid blocks bullets.
    @discardableResult
    static func mannequin(_ p: Placer, outfit: UInt8 = 0, solid: Bool = true, gap: Float = 0.45) -> Bool {
        guard p.reserve(-0.25, 0.25, 0, 0.5, gap: gap) else { return false }
        mannequinBody(p, outfit: outfit == 0 ? clothTints[seed(p) % clothTints.count] : outfit, solid: solid)
        return true
    }

    private static func mannequinBody(_ p: Placer, outfit: UInt8, solid: Bool) {
        let trousers = clothTints[(Int(outfit) * 7 + 3) % clothTints.count]
        let c: Float = 0.25
        p.box(-0.22, 0.22, c - 0.22, c + 0.22, 0, 0.025, .metal, tint: 11, solid: false, shape: .cylinder)
        p.box(-0.11, -0.03, c - 0.05, c + 0.05, 0.025, 0.88, .linen, tint: trousers, solid: false)
        p.box(0.03, 0.11, c - 0.05, c + 0.05, 0.025, 0.88, .linen, tint: trousers, solid: false)
        p.box(-0.17, 0.17, c - 0.08, c + 0.08, 0.85, 1.0, .linen, tint: trousers, solid: false)
        p.box(-0.19, 0.19, c - 0.085, c + 0.085, 1.0, 1.4, .linen, tint: outfit, solid: false)
        p.box(-0.235, 0.235, c - 0.07, c + 0.07, 1.36, 1.46, .linen, tint: outfit, solid: false)
        for s: Float in [-1, 1] {
            p.box(s * 0.215 - 0.03, s * 0.215 + 0.03, c - 0.04, c + 0.04, 1.1, 1.4, .linen, tint: outfit, solid: false)
            p.box(s * 0.225 - 0.025, s * 0.225 + 0.025, c - 0.035, c + 0.035, 0.86, 1.1, .linen, tint: 7, solid: false)
        }
        p.box(-0.03, 0.03, c - 0.03, c + 0.03, 1.46, 1.55, .linen, tint: 7, solid: false)
        p.box(-0.085, 0.085, c - 0.1, c + 0.1, 1.55, 1.78, .linen, tint: 7, solid: false, shape: .cylinder)
        if solid { block(p, -0.25, 0.25, c - 0.1, c + 0.1, 0, 1.78) }
    }

    // MARK: tables and bins

    /// Display table with folded clothes (or boxes, books) in stacks, and a shelf underneath. Top at 0.85 m.
    @discardableResult
    static func displayTable(_ p: Placer, width: Float = 1.6, depth: Float = 0.9, brand bi: Int = 0, gap: Float = 0.45) -> Bool {
        let W = max(0.8, width), hw = W / 2, D = max(0.6, depth)
        guard p.reserve(-hw, hw, 0, D, gap: gap) else { return false }
        let sd = seed(p)
        for sx: Float in [-1, 1] {
            for v: Float in [0.05, D - 0.11] {
                p.box(sx * (hw - 0.08) - 0.03, sx * (hw - 0.08) + 0.03, v, v + 0.06, 0, 0.8, .wood, tint: 12, solid: false)
            }
        }
        p.box(-hw + 0.06, hw - 0.06, 0.04, D - 0.04, 0.18, 0.2, .wood, tint: 12, solid: false)
        stock(p, -hw + 0.12, hw - 0.12, 0.1, D - 0.1, y: 0.2, h: 0.28, seed: mix(sd, 3), seg: 0.8)
        p.box(-hw, hw, 0, D, 0.8, 0.85, .wood, tint: 12)
        let cols = max(2, Int(W / 0.5)), rows = D > 0.75 ? 2 : 1
        let cw = (W - 0.2) / Float(cols), rd = (D - 0.16) / Float(rows)
        for r in 0..<rows {
            for c in 0..<cols {
                let q = mix(sd, r * 10 + c)
                let h = 0.08 + Float(q % 4) * 0.06
                p.box(-hw + 0.1 + Float(c) * cw + 0.03, -hw + 0.1 + Float(c + 1) * cw - 0.03, 0.08 + Float(r) * rd + 0.03, 0.08 + Float(r + 1) * rd - 0.03,
                      0.85, 0.85 + h, .linen, tint: clothTints[(q >> 6) % clothTints.count], solid: false)
            }
        }
        return true
    }

    /// Bargain bin: a wooden trough 0.75 m high heaped with items, on a base, with a SALE card on a stick.
    @discardableResult
    static func saleBin(_ p: Placer, width: Float = 1.4, brand bi: Int = 1, gap: Float = 0.45) -> Bool {
        let W = max(0.8, width), hw = W / 2, D: Float = 0.7
        guard p.reserve(-hw, hw, 0, D, gap: gap) else { return false }
        let br = brand(bi), sd = seed(p)
        p.box(-hw + 0.05, hw - 0.05, 0.05, D - 0.05, 0, 0.12, .wood, tint: 6, solid: false)
        p.box(-hw, hw, 0, 0.04, 0.12, 0.72, .wood, tint: 12, solid: false)
        p.box(-hw, hw, D - 0.04, D, 0.12, 0.72, .wood, tint: 12, solid: false)
        p.box(-hw, -hw + 0.04, 0.04, D - 0.04, 0.12, 0.72, .wood, tint: 12, solid: false)
        p.box(hw - 0.04, hw, 0.04, D - 0.04, 0.12, 0.72, .wood, tint: 12, solid: false)
        p.box(-hw + 0.04, hw - 0.04, 0.04, D - 0.04, 0.12, 0.66, .linen, tint: 7, solid: false)
        let n = max(2, Int(W / 0.35))
        let w = (W - 0.1) / Float(n)
        for i in 0..<n {
            let r = mix(sd, i)
            p.box(-hw + 0.05 + Float(i) * w + 0.02, -hw + 0.05 + Float(i + 1) * w - 0.02, 0.1 + Float((r >> 4) % 3) * 0.04, D - 0.1 - Float((r >> 8) % 3) * 0.04,
                  0.66, 0.78 + Float(r % 3) * 0.04, .linen, tint: clothTints[(r >> 12) % clothTints.count], solid: false)
        }
        p.box(-hw, hw, 0, D, 0.72, 0.75, .wood, tint: 12, solid: false)
        block(p, -hw, hw, 0, D, 0, 0.8)
        // SALE card on a stick at the back
        p.box(-0.01, 0.01, 0.34, 0.36, 0.75, 1.15, .linen, tint: 7, solid: false)
        p.box(-0.22, 0.22, 0.32, 0.38, 1.05, 1.35, br.mat, tint: br.tint, solid: false)
        lettering(p, -0.18, 0.18, y: 1.15, h: 0.1, v0: 0.38, v1: 0.395, tint: br.ink, seed: sd)
        return true
    }

    /// Fruit and vegetable stand: stepped wooden crates of produce in red, orange, yellow and green, with a price board.
    @discardableResult
    static func produceStand(_ p: Placer, length: Float = 1.8, brand bi: Int = 3, gap: Float = 0.45) -> Bool {
        let L = max(0.9, length), hw = L / 2, D: Float = 0.9
        guard p.reserve(-hw, hw, 0, D, gap: gap) else { return false }
        let br = brand(bi), sd = seed(p)
        for t in 0..<3 {
            let v0 = Float(t) * 0.3, h = 0.72 - Float(t) * 0.18
            p.box(-hw, hw, v0, v0 + 0.3, 0, h, .wood, tint: t == 1 ? 3 : 12, solid: false)
            stock(p, -hw + 0.05, hw - 0.05, v0 + 0.04, v0 + 0.27, y: h - 0.01, h: 0.15, seed: mix(sd, t), seg: 0.45, palette: producePalette)
        }
        block(p, -hw, hw, 0, D, 0, 0.8)
        p.box(-hw + 0.04, -hw + 0.08, 0.04, 0.08, 0.7, 1.35, .wood, tint: 12, solid: false)
        p.box(hw - 0.08, hw - 0.04, 0.04, 0.08, 0.7, 1.35, .wood, tint: 12, solid: false)
        p.box(-hw + 0.04, hw - 0.04, 0.02, 0.1, 1.2, 1.45, br.mat, tint: br.tint, solid: false)
        lettering(p, -hw + 0.12, hw - 0.12, y: 1.28, h: 0.1, v0: 0.1, v1: 0.115, tint: br.ink, seed: sd)
        return true
    }

    /// Pallet of cartons built up in three layers, with a brand board on top: a wholesale-store promo and chest-high cover.
    @discardableResult
    static func palletDisplay(_ p: Placer, layers: Int = 3, brand bi: Int = 2, gap: Float = 0.45) -> Bool {
        let n = max(1, min(layers, 5)), hw: Float = 0.6, D: Float = 1.0
        guard p.reserve(-hw, hw, 0, D, gap: gap) else { return false }
        let br = brand(bi), sd = seed(p)
        p.box(-hw, hw, 0, D, 0.09, 0.14, .wood, tint: 12)
        for u: Float in [-hw, -0.05, hw - 0.1] { p.box(u, u + 0.1, 0, D, 0, 0.09, .wood, tint: 12, solid: false) }
        var y: Float = 0.14
        for l in 0..<n {
            let r = mix(sd, l)
            let split = -0.1 + Float(r % 5) * 0.05
            let top = l == n - 1
            let m: CityMat = top ? br.mat : .wood
            let t: UInt8 = top ? br.tint : 12
            let h: Float = 0.3 + Float((r >> 4) % 3) * 0.03
            p.box(-hw + 0.02, split - 0.01, 0.02, D - 0.02, y, y + h, m, tint: t)
            p.box(split + 0.01, hw - 0.02, 0.02, D - 0.02, y, y + h, top ? m : .wood, tint: top ? t : (r % 2 == 0 ? 12 : 3))
            y += h
        }
        p.box(-0.01, 0.01, D - 0.03, D - 0.01, y, y + 0.25, .linen, tint: 7, solid: false)
        p.box(-0.25, 0.25, D - 0.04, D, y + 0.2, y + 0.42, br.mat, tint: br.tint, solid: false)
        lettering(p, -0.2, 0.2, y: y + 0.26, h: 0.1, v0: D, v1: D + 0.015, tint: br.ink, seed: sd)
        return true
    }

    /// Spinner rack for cards, sunglasses or snacks: round base, pole and four drums in different colours. 0.7 x 0.7.
    @discardableResult
    static func spinnerRack(_ p: Placer, brand bi: Int = 2, gap: Float = 0.45) -> Bool {
        guard p.reserve(-0.35, 0.35, 0, 0.7, gap: gap) else { return false }
        let br = brand(bi), sd = seed(p)
        p.box(-0.3, 0.3, 0.05, 0.65, 0, 0.06, .linen, tint: 6, shape: .cylinder)
        p.box(-0.04, 0.04, 0.31, 0.39, 0.06, 1.7, .linen, tint: 7)
        for k in 0..<4 {
            let g = goodsPalette[mix(sd, k) % goodsPalette.count]
            p.box(-0.27, 0.27, 0.08, 0.62, 0.35 + Float(k) * 0.33, 0.35 + Float(k) * 0.33 + 0.27, g.0, tint: g.1, solid: false, shape: .cylinder)
        }
        p.box(-0.18, 0.18, 0.17, 0.53, 1.7, 1.76, br.mat, tint: br.tint, solid: false, shape: .cylinder)
        return true
    }

    /// Vending machine, 1.85 m: coloured body, window with five rows of products, keypad, dispenser slot.
    @discardableResult
    static func vendingMachine(_ p: Placer, brand bi: Int = 1, gap: Float = 0.45) -> Bool {
        let hw: Float = 0.45, D: Float = 0.8
        guard p.reserve(-hw, hw, 0, D, gap: gap) else { return false }
        let br = brand(bi), sd = seed(p)
        p.box(-hw, hw, 0, 0.75, 0, 1.85, br.mat, tint: br.tint)
        p.box(-hw, hw, 0.75, D, 0, 0.5, br.mat, tint: br.tint, solid: false)
        p.box(-hw, hw, 0.75, D, 1.65, 1.85, .linen, tint: 7, solid: false)
        lettering(p, -hw + 0.1, hw - 0.1, y: 1.72, h: 0.1, v0: D, v1: D + 0.015, tint: br.tint, seed: sd)
        p.box(-hw, -0.4, 0.75, D, 0.5, 1.65, br.mat, tint: br.tint, solid: false)
        p.box(0.18, hw, 0.75, D, 0.5, 1.65, .iron, tint: 11, solid: false)
        p.box(-0.4, 0.18, 0.75, 0.77, 0.5, 1.65, .iron, tint: 52, solid: false)
        for k in 0..<5 {
            stock(p, -0.38, 0.16, 0.77, 0.79, y: 0.62 + Float(k) * 0.2, h: 0.15, seed: mix(sd, k), seg: 0.18, palette: bottlePalette)
        }
        p.box(0.24, 0.39, D, D + 0.015, 1.15, 1.3, .linen, tint: 7, solid: false)
        p.box(0.24, 0.39, D, D + 0.015, 0.9, 1.0, .linen, tint: 6, solid: false)
        p.box(-0.3, 0.1, D, D + 0.01, 0.12, 0.3, .iron, tint: 11, solid: false)
        return true
    }

    // MARK: carts and baskets

    /// Shopping cart: wire basket on a base, handle at the back (v = 0), four small wheels. 0.64 x 1.0 m.
    @discardableResult
    static func shoppingCart(_ p: Placer, loaded: Bool = false, gap: Float = 0.45) -> Bool {
        guard p.reserve(-0.32, 0.32, 0, 1.0, gap: gap) else { return false }
        cartBody(p, loaded: loaded)
        block(p, -0.3, 0.3, 0.02, 0.98, 0.08, 0.9)
        return true
    }

    private static func cartBody(_ p: Placer, loaded: Bool) {
        let sd = seed(p)
        p.box(-0.28, 0.28, 0.14, 0.96, 0.4, 0.42, .linen, tint: 7, solid: false)
        p.box(-0.25, 0.25, 0.22, 0.86, 0.15, 0.17, .linen, tint: 6, solid: false)
        for sx: Float in [-1, 1] {
            for v: Float in [0.14, 0.93] { p.box(sx * 0.28 - 0.015, sx * 0.28 + 0.015, v, v + 0.03, 0.42, 0.86, .linen, tint: 7, solid: false) }
            p.box(sx * 0.28 - 0.015, sx * 0.28 + 0.015, 0.14, 0.96, 0.84, 0.87, .linen, tint: 7, solid: false)
            p.box(sx * 0.28 - 0.015, sx * 0.28 + 0.015, 0.14, 0.96, 0.62, 0.64, .linen, tint: 7, solid: false)
            p.box(sx * 0.28 - 0.015, sx * 0.28 + 0.015, 0.2, 0.24, 0.1, 0.4, .linen, tint: 7, solid: false)
            p.box(sx * 0.28 - 0.015, sx * 0.28 + 0.015, 0.82, 0.86, 0.1, 0.4, .linen, tint: 7, solid: false)
            p.box(sx * 0.27 - 0.04, sx * 0.27 + 0.04, 0.17, 0.27, 0, 0.1, .iron, tint: 11, solid: false)
            p.box(sx * 0.27 - 0.04, sx * 0.27 + 0.04, 0.79, 0.89, 0, 0.1, .iron, tint: 11, solid: false)
            p.box(sx * 0.3 - 0.015, sx * 0.3 + 0.015, 0.0, 0.05, 0.8, 0.98, .linen, tint: 7, solid: false)
        }
        p.box(-0.3, 0.3, 0.0, 0.05, 0.96, 0.99, .iron, tint: 11, solid: false)
        p.box(-0.28, 0.28, 0.14, 0.03, 0.8, 0.86, .linen, tint: 7, solid: false)
        if loaded { stock(p, -0.24, 0.24, 0.3, 0.8, y: 0.42, h: 0.4, seed: sd, seg: 0.24) }
    }

    /// Nested shopping carts in a row, `count` of them end to end along v: 0.64 wide, 1.0 + 0.22 per extra cart long.
    @discardableResult
    static func cartRow(_ p: Placer, count: Int = 5, gap: Float = 0.45) -> Bool {
        let n = max(2, min(count, 10)), L = 1.0 + 0.22 * Float(n - 1)
        guard p.reserve(-0.32, 0.32, 0, L, gap: gap) else { return false }
        p.box(-0.28, 0.28, 0.14, L - 0.04, 0.4, 0.42, .linen, tint: 7, solid: false)
        p.box(-0.25, 0.25, 0.22, L - 0.14, 0.15, 0.17, .linen, tint: 6, solid: false)
        for sx: Float in [-1, 1] {
            p.box(sx * 0.28 - 0.015, sx * 0.28 + 0.015, 0.14, L - 0.04, 0.84, 0.87, .linen, tint: 7, solid: false)
            p.box(sx * 0.28 - 0.015, sx * 0.28 + 0.015, 0.14, L - 0.04, 0.62, 0.64, .linen, tint: 7, solid: false)
            p.box(sx * 0.28 - 0.015, sx * 0.28 + 0.015, 0.14, 0.17, 0.42, 0.86, .linen, tint: 7, solid: false)
            p.box(sx * 0.28 - 0.015, sx * 0.28 + 0.015, L - 0.07, L - 0.04, 0.42, 0.86, .linen, tint: 7, solid: false)
            p.box(sx * 0.27 - 0.04, sx * 0.27 + 0.04, 0.17, 0.27, 0, 0.1, .iron, tint: 11, solid: false)
            p.box(sx * 0.27 - 0.04, sx * 0.27 + 0.04, L - 0.27, L - 0.17, 0, 0.1, .iron, tint: 11, solid: false)
            p.box(sx * 0.27 - 0.015, sx * 0.27 + 0.015, 0.2, 0.24, 0.1, 0.4, .linen, tint: 7, solid: false)
            p.box(sx * 0.27 - 0.015, sx * 0.27 + 0.015, L - 0.24, L - 0.2, 0.1, 0.4, .linen, tint: 7, solid: false)
        }
        for i in 0..<n {
            let v = 0.22 * Float(i)
            p.box(-0.3, 0.3, v, v + 0.04, 0.96 + 0.015 * Float(i), 0.99 + 0.015 * Float(i), .iron, tint: 11, solid: false)
            p.box(-0.28, -0.25, v, v + 0.04, 0.87, 0.96 + 0.015 * Float(i), .linen, tint: 7, solid: false)
            p.box(0.25, 0.28, v, v + 0.04, 0.87, 0.96 + 0.015 * Float(i), .linen, tint: 7, solid: false)
        }
        block(p, -0.3, 0.3, 0.02, L, 0.08, 0.9)
        return true
    }

    /// Stack of hand baskets on a stand by the door: base, pole, red and orange baskets nested. 0.5 x 0.4, 1.1 m.
    @discardableResult
    static func basketStand(_ p: Placer, gap: Float = 0.45) -> Bool {
        guard p.reserve(-0.25, 0.25, 0, 0.4, gap: gap) else { return false }
        p.box(-0.25, 0.25, 0.0, 0.4, 0, 0.04, .linen, tint: 6, solid: false)
        p.box(-0.02, 0.02, 0.04, 0.08, 0.04, 1.1, .linen, tint: 7)
        for k in 0..<5 {
            let y = 0.1 + Float(k) * 0.12
            p.box(-0.22 + Float(k) * 0.005, 0.22 - Float(k) * 0.005, 0.06, 0.38, y, y + 0.11, .linen, tint: k % 2 == 0 ? 5 : 10, solid: false)
        }
        block(p, -0.22, 0.22, 0.04, 0.38, 0, 0.7)
        return true
    }

    /// Standing mirror in a wooden frame on two feet, 1.8 m: for clothes and shoe shops. 0.7 x 0.35.
    @discardableResult
    static func standingMirror(_ p: Placer, gap: Float = 0.45) -> Bool {
        guard p.reserve(-0.35, 0.35, 0, 0.35, gap: gap) else { return false }
        for s: Float in [-1, 1] {
            p.box(s * 0.3 - 0.03, s * 0.3 + 0.03, 0.0, 0.35, 0, 0.04, .wood, solid: false)
            p.box(s * 0.28 - 0.03, s * 0.28 + 0.03, 0.15, 0.2, 0.04, 1.8, .wood)
        }
        p.box(-0.28, 0.28, 0.15, 0.2, 1.74, 1.8, .wood, solid: false)
        p.box(-0.28, 0.28, 0.15, 0.2, 0.04, 0.12, .wood, solid: false)
        p.box(-0.25, 0.25, 0.165, 0.185, 0.12, 1.74, .linen, tint: 51)
        return true
    }

    // MARK: window dressing

    /// Shop window display: a low wooden stage with carpet, mannequins and shopping bags, optional backdrop. Its front
    /// (+v) is what the street sees, so stand 1 m inside the glass facing the glass (`wallPlacer.moved(0, 1).turned(2)`).
    /// Nothing above 1 m is solid, so people can still shoot out. The mannequins are for looking at.
    @discardableResult
    static func windowDisplay(_ p: Placer, width: Float = 2.4, mannequins: Int = 2, backdrop: Bool = false, brand bi: Int = 0, gap: Float = 0.45) -> Bool {
        let W = max(1.2, width), hw = W / 2, D: Float = 1.0
        guard p.reserve(-hw, hw, 0, D, gap: gap) else { return false }
        let br = brand(bi), sd = seed(p)
        p.box(-hw, hw, 0, D, 0, 0.22, .wood, tint: 12)
        p.box(-hw + 0.04, hw - 0.04, 0.04, D - 0.04, 0.22, 0.235, .linen, tint: br.mat == .brick ? 0 : br.tint, solid: false)
        let n = max(0, min(mannequins, 5))
        for i in 0..<n {
            let u = -hw + W * (Float(i) + 0.5) / Float(n)
            let o = clothTints[mix(sd, i) % clothTints.count]
            mannequinBody(p.moved(u, D / 2 - 0.25, y: 0.235), outfit: o, solid: false)
        }
        for s: Float in [-1, 1] {
            let r = mix(sd, 40 + (s > 0 ? 1 : 0))
            let u = s * (hw - 0.22)
            p.box(u - 0.1, u + 0.1, 0.2, 0.34, 0.235, 0.5, br.mat, tint: br.tint, solid: false)
            p.box(u - 0.07, u + 0.07, 0.4, 0.5, 0.235, 0.4, .linen, tint: clothTints[r % clothTints.count], solid: false)
        }
        if backdrop {
            p.box(-hw, hw, 0, 0.05, 0.235, 1.8, br.mat, tint: br.tint, solid: false)
            lettering(p, -hw + 0.3, hw - 0.3, y: 1.4, h: 0.16, v0: 0.05, v1: 0.07, tint: br.ink, seed: sd)
        }
        return true
    }

    // MARK: signs (flat on a wall or hung up: not solid, and they take no floor space, so they check nothing)

    /// Sign flat on a wall: dark frame, brand panel, lettering. Placer stands against the wall; `y` is the bottom edge.
    /// Outdoors, stand on the facade. Style 1 adds a light stripe along the bottom.
    @discardableResult
    static func wallSign(_ p: Placer, width: Float = 2.4, height: Float = 0.6, y: Float = 2.3, brand bi: Int = 0, style: Int = 0) -> Bool {
        let hw = max(0.4, width) / 2, h = max(0.25, height), sd = seed(p)
        let br = brand(bi)
        p.box(-hw - 0.03, hw + 0.03, 0, 0.05, y - 0.03, y + h + 0.03, .iron, tint: 11, solid: false)
        p.box(-hw, hw, 0.05, 0.08, y, y + h, br.mat, tint: br.tint, solid: false)
        if style == 1 { p.box(-hw, hw, 0.08, 0.09, y, y + h * 0.18, .linen, tint: br.ink, solid: false) }
        lettering(p, -hw + 0.12, hw - 0.12, y: y + h * (style == 1 ? 0.35 : 0.25), h: h * 0.5, v0: 0.08, v1: 0.1, tint: br.ink, seed: sd)
        return true
    }

    /// Sign hung from the ceiling on two cables over an aisle: double sided. `y` is its bottom edge, `ceiling` where the
    /// cables end (use `room.height`). Place it over the middle of a run of shelves.
    @discardableResult
    static func hangingSign(_ p: Placer, width: Float = 1.2, height: Float = 0.45, y: Float = 2.1, ceiling: Float = 2.9, brand bi: Int = 0) -> Bool {
        let hw = max(0.5, width) / 2, h = max(0.25, height), sd = seed(p)
        let br = brand(bi)
        let top = y + h
        p.box(-hw, hw, 0, 0.06, y, top, br.mat, tint: br.tint, solid: false)
        lettering(p, -hw + 0.1, hw - 0.1, y: y + h * 0.25, h: h * 0.5, v0: 0.06, v1: 0.08, tint: br.ink, seed: sd)
        lettering(p, -hw + 0.1, hw - 0.1, y: y + h * 0.25, h: h * 0.5, v0: -0.02, v1: 0, tint: br.ink, seed: mix(sd, 3))
        if ceiling > top + 0.05 {
            for s: Float in [-1, 1] { p.beam(float3(s * hw * 0.75, top, 0.03), float3(s * hw * 0.75, ceiling, 0.03), radius: 0.008, .linen, tint: 6) }
        }
        return true
    }

    /// Projecting blade sign on a bracket, sticking out 0.9 m from a facade (placer on the facade facing out): a
    /// panel hung under an iron arm, lettered both sides. `y` is the panel's bottom edge.
    @discardableResult
    static func bladeSign(_ p: Placer, y: Float = 2.6, brand bi: Int = 0) -> Bool {
        let br = brand(bi), sd = seed(p)
        p.box(-0.02, 0.02, 0, 0.95, y + 0.5, y + 0.55, .iron, tint: 11, solid: false)
        p.box(-0.02, 0.02, 0.02, 0.06, y + 0.2, y + 0.55, .iron, tint: 11, solid: false)
        p.box(-0.03, 0.03, 0.12, 0.88, y, y + 0.5, br.mat, tint: br.tint, solid: false)
        for s: Float in [-1, 1] {
            let c = s * 0.03
            var v: Float = 0.2
            var i = 0
            while v < 0.8 {
                let r = mix(sd, i + (s > 0 ? 0 : 50))
                let w = 0.06 + Float(r % 3) * 0.04
                if v + w > 0.82 { break }
                if r % 6 != 0 { p.box(min(c, c + s * 0.015), max(c, c + s * 0.015), v, v + w, y + 0.18, y + 0.32, .linen, tint: br.ink, solid: false) }
                v += w + 0.04
                i += 1
            }
        }
        return true
    }

    /// Sandwich board (A-frame) for the pavement, 0.6 x 0.5 x 0.95 m, a dark board with chalk lettering.
    @discardableResult
    static func aFrameSign(_ p: Placer, gap: Float = 0.45) -> Bool {
        guard p.reserve(-0.3, 0.3, 0, 0.5, gap: gap) else { return false }
        if p.model("standing_chalkboard_01", -0.3, 0.3, 0, 0.5, height: 0.95, minScale: 0.6, centred: true) { return true }
        let sd = seed(p)
        p.box(-0.3, 0.3, 0, 0.5, 0, 0.95, .wood, tint: 0, shape: .gableX)
        for k in 0..<3 {
            let y = 0.25 + Float(k) * 0.22
            let vf = 0.5 - 0.25 * (y / 0.95)
            lettering(p, -0.2, 0.2, y: y, h: 0.07, v0: vf - 0.02, v1: vf + 0.012, tint: 7, seed: mix(sd, k))
        }
        return true
    }

    /// Roadside pylon sign for a shop or shopping strip: concrete base, steel post, a big brand cabinet at 2.6 to 4 m
    /// and a smaller price board below it. Outdoors. Footprint 1.6 x 0.5.
    @discardableResult
    static func signTotem(_ p: Placer, height: Float = 4.0, brand bi: Int = 0, gap: Float = 0.45) -> Bool {
        let H = max(3.2, height), sd = seed(p)
        guard p.reserve(-0.8, 0.8, 0, 0.5, gap: gap) else { return false }
        let br = brand(bi)
        p.box(-0.45, 0.45, 0.1, 0.4, 0, 0.35, .concrete, tint: 7)
        p.box(-0.1, 0.1, 0.15, 0.35, 0.35, H - 0.4, .steel, tint: 7)
        p.box(-0.75, 0.75, 0.1, 0.4, H - 1.4, H, .iron, tint: 11, solid: false)
        p.box(-0.7, 0.7, 0.08, 0.42, H - 1.35, H - 0.05, br.mat, tint: br.tint, solid: false)
        for (v0, v1) in [(Float(0.42), Float(0.44)), (Float(0.06), Float(0.08))] {
            lettering(p, -0.55, 0.55, y: H - 0.95, h: 0.4, v0: v0, v1: v1, tint: br.ink, seed: sd)
        }
        p.box(-0.55, 0.55, 0.12, 0.38, H - 2.1, H - 1.55, .iron, tint: 11, solid: false)
        for (v0, v1) in [(Float(0.38), Float(0.4)), (Float(0.1), Float(0.12))] {
            lettering(p, -0.45, 0.45, y: H - 1.95, h: 0.1, v0: v0, v1: v1, tint: 33, seed: mix(sd, 4))
            lettering(p, -0.45, 0.45, y: H - 1.78, h: 0.1, v0: v0, v1: v1, tint: 7, seed: mix(sd, 5))
        }
        return true
    }

    /// Pegboard wall of tools, hooks and hanging packs (hardware, toy and craft shops): flat, not solid, y 0.9 to 2.1.
    @discardableResult
    static func pegboard(_ p: Placer, length: Float = 2.4, brand bi: Int = 4) -> Bool {
        let L = max(0.8, length), hw = L / 2, sd = seed(p)
        let br = brand(bi)
        p.box(-hw, hw, 0, 0.03, 0.9, 2.1, .wood, tint: 12, solid: false)
        p.box(-hw, hw, 0, 0.05, 2.1, 2.2, br.mat, tint: br.tint, solid: false)
        for row in 0..<3 {
            stock(p, -hw + 0.06, hw - 0.06, 0.03, 0.09, y: 1.0 + Float(row) * 0.36, h: 0.28, seed: mix(sd, row), seg: 0.5)
        }
        return true
    }

    // MARK: room furnishing

    /// Where a spot is in a room, in metres from its a0/b0 corner, and which way the piece should face.
    fileprivate struct Lay {
        let room: DecorRoom
        let ctx: DecorContext
        var W: Float { room.width }
        var D: Float { room.depth }
        enum Dir { case posA, negA, posB, negB }

        func turn(_ d: Dir) -> Int {
            if room.record.alongX {
                switch d { case .posB: return 0; case .negB: return 2; case .posA: return 3; case .negA: return 1 }
            }
            switch d { case .posB: return 3; case .negB: return 1; case .posA: return 0; case .negA: return 2 }
        }

        func at(_ a: Float, _ b: Float, _ d: Dir) -> Placer {
            ctx.placer(room, u: min(max(a / W, 0), 1), v: min(max(b / D, 0), 1), turn: turn(d))
        }

        func wall(_ w: DecorRoom.Wall, _ s: Float) -> Placer {
            ctx.placer(room, wall: w, at: min(max(s / room.wallLength(w), 0), 1))
        }

        /// The ground-floor doors in or beside this room, in the room's own metres.
        var doors: [(a: Float, b: Float)] {
            guard room.floor.index == 0 else { return [] }
            var out: [(a: Float, b: Float)] = []
            for d in room.record.doors {
                let l = room.record.local(d)
                let a = l.x - room.rect.a0, b = l.y - room.rect.b0
                if a >= -0.8, a <= W + 0.8, b >= -0.8, b <= D + 0.8 { out.append((a, b)) }
            }
            return out
        }

        var door: (a: Float, b: Float)? { doors.first }

        /// Doors needn't be in the middle of their wall, where the room's own keep-clear area is: claim a 3 m wide, 3 m
        /// deep zone inside each real door so nothing is put in the way of coming in.
        func protectDoors() {
            for d in doors {
                let r = room.rect
                let dist: [(Float, Int)] = [(d.a, 0), (W - d.a, 1), (d.b, 2), (D - d.b, 3)]
                let nearest = dist.min { $0.0 < $1.0 }!.1
                let zone: DRect
                switch nearest {
                case 0: zone = DRect(r.a0, r.a0 + 3.0, r.b0 + d.b - 1.5, r.b0 + d.b + 1.5)
                case 1: zone = DRect(r.a1 - 3.0, r.a1, r.b0 + d.b - 1.5, r.b0 + d.b + 1.5)
                case 2: zone = DRect(r.a0 + d.a - 1.5, r.a0 + d.a + 1.5, r.b0, r.b0 + 3.0)
                default: zone = DRect(r.a0 + d.a - 1.5, r.a0 + d.a + 1.5, r.b1 - 3.0, r.b1)
                }
                room.area.claim(room.record.worldRect(zone), y: room.y)
            }
        }
    }

    fileprivate typealias Wall = DecorRoom.Wall

    /// Walls on the outside of a real building, where there may be windows: only low things go there.
    /// (Rooms of the gallery have no windows.)
    static func exteriorWalls(_ room: DecorRoom) -> [DecorRoom.Wall] {
        guard room.record.id >= 0 else { return [] }
        let r = room.rect, i = room.record.inner
        var out: [DecorRoom.Wall] = []
        if abs(r.a0 - i.a0) < 0.2 { out.append(.a0) }
        if abs(r.a1 - i.a1) < 0.2 { out.append(.a1) }
        if abs(r.b0 - i.b0) < 0.2 { out.append(.b0) }
        if abs(r.b1 - i.b1) < 0.2 { out.append(.b1) }
        return out
    }

    /// Fills a stretch of wall with units end to end: tries the longest piece first, shorter if it doesn't fit, and
    /// keeps a 0.5 m strip in front of each free so the aisle stays a walkway. Returns how many it built.
    @discardableResult
    fileprivate static func runWall(_ lay: Lay, _ w: Wall, from s0: Float = 0, to s1: Float? = nil, minLen: Float, maxLen: Float, depth: Float,
                                    clear: Float = 0.95, step: Float = 0.6, spacing: Float = 0, maxCount: Int = 99, _ make: (Placer, Float) -> Bool) -> Int {
        let end = min(s1 ?? lay.room.wallLength(w), lay.room.wallLength(w))
        var s = s0
        var n = 0
        while end - s >= minLen - 0.001 && n < maxCount {
            var L = min(maxLen, end - s)
            L = max(minLen, (L / step).rounded(.down) * step)
            var placed = false
            while L >= minLen - 0.001 && s + L <= end + 0.001 {
                let p = lay.wall(w, s + L / 2)
                if p.fits(-L / 2, L / 2, depth, depth + clear), make(p, L) {
                    p.reserve(-L / 2, L / 2, depth, depth + 0.5, gap: 0)
                    s += L + spacing
                    n += 1
                    placed = true
                    break
                }
                L -= step
            }
            if !placed { s += 0.4 }
        }
        return n
    }

    /// The long axis and the short one of a room as (s, t): placers there face +t (toward the room's far side).
    fileprivate struct Axes {
        let lay: Lay
        var swap: Bool { lay.D > lay.W }
        var S: Float { swap ? lay.D : lay.W }
        var T: Float { swap ? lay.W : lay.D }
        func at(_ s: Float, _ t: Float, flip: Bool = false) -> Placer {
            if swap { return lay.at(t, s, flip ? .negA : .posA) }
            return lay.at(s, t, flip ? .negB : .posB)
        }
    }

    /// A checkout counter in front of a shelf of cigarettes and bags, a few metres from the door: the "till bay". Every
    /// spot along every wall is tried, best first (about 4 m from the door, tall walls before low ones); with no door
    /// the middle of the first long wall is preferred. Falls back to a counter without the shelf in small rooms.
    /// Returns the number of counters built.
    fileprivate static func tillBay(_ lay: Lay, low: Set<Wall>, brand bi: Int, counters: Int, longWalls: [Wall]) -> Int {
        let room = lay.room
        let door = lay.door
        func point(_ w: Wall, _ s: Float) -> (Float, Float) {
            switch w { case .a0: return (0, s); case .a1: return (lay.W, s); case .b0: return (s, 0); case .b1: return (s, lay.D) }
        }
        let anchor: (Float, Float) = door.map { ($0.a, $0.b) } ?? point(longWalls[0], room.wallLength(longWalls[0]) / 2)
        let target: Float = door == nil ? 0 : 4.2
        var cands: [(Wall, Float, Float)] = []
        for w in [Wall.a0, .a1, .b0, .b1] {
            let len = room.wallLength(w)
            var s: Float = 1.3
            while s <= len - 1.3 {
                let (a, b) = point(w, s)
                let dist = ((a - anchor.0) * (a - anchor.0) + (b - anchor.1) * (b - anchor.1)).squareRoot()
                cands.append((w, s, abs(dist - target) + (low.contains(w) ? 0.8 : 0)))
                s += 0.5
            }
        }
        cands.sort { $0.2 < $1.2 }
        var made = 0
        for (w, s, _) in cands where made < counters {
            let bay = lay.wall(w, s)
            let shelfH: Float = low.contains(w) ? 0.95 : 2.0
            if bay.fits(-1.25, 1.25, 0, 3.3) {
                guard wallShelving(bay, length: 2.4, height: shelfH, brand: bi, gap: 0) else { continue }
                bay.reserve(-1.2, 1.2, 0.45, 1.45, gap: 0)
                if checkoutCounter(bay.moved(0, 1.45), length: 2.0, brand: bi, gap: 0.5) {
                    made += 1
                    if !low.contains(w), room.height >= 2.8 { wallSign(bay, width: 2.0, height: 0.45, y: min(2.3, room.height - 0.65), brand: bi) }
                }
            } else if bay.fits(-1.1, 1.1, 0, 2.4) {
                // a small room: the counter nearly against the wall, one person's width behind it
                if checkoutCounter(bay.moved(0, 0.9), length: 2.0, brand: bi, gap: 0.5) { made += 1 }
            }
        }
        return made
    }

    /// Parallel rows of gondolas down the long axis of a room, with cross aisles every 4.8 m and a 1.5 m aisle between
    /// rows. Rows alternate low (chest-high) and tall by chance; a hanging sign over some. Returns gondolas built.
    fileprivate static func gondolaRows(_ lay: Lay, brand bi: Int, sFrom: Float = 1.6, sTo: Float? = nil, tallChance: Float = 0.3, lowH: Float = 1.3,
                                        hangSigns: Bool = true) -> Int {
        let ax = Axes(lay: lay)
        let ctx = lay.ctx
        let aisle: Float = 1.5, m: Float = 1.5, D: Float = 0.9
        let sEnd = (sTo ?? ax.S) - 1.6
        let nRows = max(0, Int((ax.T - 2 * m + aisle) / (D + aisle)))
        guard nRows > 0, sEnd - sFrom >= 1.2 else { return 0 }
        let used = Float(nRows) * D + Float(nRows - 1) * aisle
        let t0 = (ax.T - used) / 2
        var made = 0
        let hang = lay.room.height >= 2.7 && hangSigns
        for r in 0..<nRows {
            let t = t0 + Float(r) * (D + aisle)
            // runs of up to 4.8 m with 1.4 m cross aisles between; slides along when something is in the way
            var s = sFrom
            var si = 0
            while sEnd - s >= 1.2 - 0.001 {
                let tall = ctx.rng.chance(tallChance)
                let h: Float = tall ? 1.7 : lowH
                var L = min(4.8, ((sEnd - s) / 0.6 + 0.001).rounded(.down) * 0.6)
                var placed = false
                while L >= 1.2 - 0.001 {
                    let p = ax.at(s + L / 2, t)
                    if p.fits(-L / 2, L / 2, 0, D, margin: 0.5), gondola(p, length: L, height: h, brand: bi, gap: 0.5) {
                        made += 1
                        if hang, ctx.rng.chance(0.5) {
                            hangingSign(p.moved(0, D / 2 - 0.03), width: 1.2, y: max(2.05, lay.room.height - 0.8), ceiling: lay.room.height,
                                        brand: (bi + si + r) % brands.count)
                        }
                        s += L + 1.4
                        si += 1
                        placed = true
                        break
                    }
                    L -= 0.6
                }
                if !placed { s += 0.6 }
            }
        }
        return made
    }

    /// A thing for scattering: its footprint (w across, d forward) and a way to build it.
    fileprivate struct Item {
        var w: Float
        var d: Float
        var build: (Placer) -> Bool
    }

    /// Drops items on a loose grid inside part of the room, keeping 0.5 m from everything already there plus the
    /// piece's own 0.5 m gap: 1 m walkways everywhere. `chance` is the share of grid cells that get something.
    fileprivate static func scatter(_ lay: Lay, items: [Item], sRange: (Float, Float)? = nil, pitch: (Float, Float) = (2.9, 2.7), chance: Float = 0.75) -> Int {
        guard !items.isEmpty else { return 0 }
        let ax = Axes(lay: lay), ctx = lay.ctx
        let (s0, s1) = sRange ?? (1.2, ax.S - 1.2)
        let nS = max(1, Int(((s1 - s0) / pitch.0).rounded(.down)) + 1), nT = max(1, Int(((ax.T - 2.4) / pitch.1).rounded(.down)) + 1)
        var made = 0
        for j in 0..<nT {
            for i in 0..<nS {
                guard ctx.rng.chance(chance) else { continue }
                let usedS = Float(nS - 1) * pitch.0, usedT = Float(nT - 1) * pitch.1
                let baseS = nS == 1 ? (s0 + s1) / 2 : s0 + ((s1 - s0) - usedS) / 2 + Float(i) * pitch.0
                let baseT = nT == 1 ? ax.T / 2 : 1.2 + ((ax.T - 2.4) - usedT) / 2 + Float(j) * pitch.1
                // up to three tries: a different piece and a nudge each time
                for attempt in 0..<3 {
                    let it = items[ctx.rng.int(items.count)]
                    let nudge: Float = attempt == 0 ? 0.3 : 0.8
                    let s = baseS + ctx.rng.range(-nudge, nudge), t = baseT + ctx.rng.range(-nudge, nudge)
                    let flip = ctx.rng.chance(0.5)
                    let p = ax.at(s, t, flip: flip).moved(0, -it.d / 2)
                    if p.fits(-it.w / 2, it.w / 2, 0, it.d, margin: 0.5), it.build(p) { made += 1; break }
                }
            }
        }
        return made
    }

    private static func longFirst(_ lay: Lay) -> [Wall] { lay.W >= lay.D ? [.b0, .b1, .a0, .a1] : [.a0, .a1, .b0, .b1] }

    /// Fills the walls of a shop with shelving, skipping the door and anything already there. Low walls get 0.95 m units.
    fileprivate static func shelveWalls(_ lay: Lay, walls: [Wall], low: Set<Wall>, brand bi: Int) -> Int {
        var n = 0
        for (i, w) in walls.enumerated() {
            let isLow = low.contains(w)
            let len = lay.room.wallLength(w)
            let short = i >= 2
            n += runWall(lay, w, from: short ? 0.9 : 0, to: short ? len - 0.9 : len, minLen: 1.2, maxLen: 3.6, depth: 0.45) { p, L in
                wallShelving(p, length: L, height: isLow ? 0.95 : 2.0, brand: bi, gap: 0)
            }
        }
        return n
    }

    /// Convenience store, grocery or corner shop: drinks coolers on one wall, shelving on the rest (only knee-to-chest
    /// high along outside walls), a checkout by the door with a shelf behind it, a vending machine, parallel aisles of
    /// gondolas down the middle, and a few displays and baskets at the ends. Any room from about 3 x 3 m. Lanes 1.4 m
    /// and wider; gondola rows alternate chest-high and tall; nothing tall in front of windows.
    /// `lowWalls`: walls to keep low (nil: the outside walls of a real building).
    @discardableResult
    static func furnishGeneralStore(_ room: DecorRoom, _ ctx: DecorContext, lowWalls: [DecorRoom.Wall]? = nil) -> Int {
        room.record.use(room, .shop)
        let lay = Lay(room: room, ctx: ctx)
        lay.protectDoors()
        let low = Set(lowWalls ?? exteriorWalls(room))
        let bi = ctx.rng.int(brands.count)
        let longW = longFirst(lay)
        var made = 0
        let big = lay.W * lay.D > 150
        made += tillBay(lay, low: low, brand: bi, counters: big ? 2 : 1, longWalls: longW)
        // coolers on a tall-enough long wall
        let coolerWalls = longW.prefix(2).filter { !low.contains($0) }
        var coolerWall: Wall?
        if min(lay.W, lay.D) >= 3.5, !coolerWalls.isEmpty { coolerWall = coolerWalls[ctx.rng.int(coolerWalls.count)] }
        if let w = coolerWall {
            made += runWall(lay, w, minLen: 1.2, maxLen: 7.2, depth: 0.8) { p, L in drinkCooler(p, length: L, brand: bi, gap: 0) }
        }
        // a vending machine on a tall wall
        if lay.W * lay.D >= 25 {
            for w in longW where !low.contains(w) && vendingTry(lay, w, bi) { made += 1; break }
        }
        made += shelveWalls(lay, walls: longW, low: low, brand: bi)
        made += gondolaRows(lay, brand: bi)
        // the odd display
        let items: [Item] = [
            Item(w: 1.2, d: 1.0) { palletDisplay($0, layers: 3, brand: (bi + 2) % 6, gap: 0.5) },
            Item(w: 0.7, d: 0.7) { spinnerRack($0, brand: (bi + 1) % 6, gap: 0.5) },
            Item(w: 1.8, d: 0.9) { chestFreezer($0, brand: bi, gap: 0.5) },
            Item(w: 1.8, d: 0.9) { produceStand($0, brand: 3, gap: 0.5) },
            Item(w: 0.5, d: 0.4) { basketStand($0, gap: 0.5) },
        ]
        if lay.W * lay.D >= 30 { made += scatter(lay, items: items, chance: 0.45) }
        // carts and baskets by the door
        if let d = lay.door, lay.W * lay.D >= 30 {
            let side: Wall = d.b < 1.5 ? .b0 : (d.b > lay.D - 1.5 ? .b1 : (d.a < 1.5 ? .a0 : .a1))
            let s = side == .a0 || side == .a1 ? d.b : d.a
            let len = room.wallLength(side)
            for off: Float in [-3.4, 3.4, -4.4, 4.4] where s + off > 0.8 && s + off < len - 0.8 {
                if cartRow(lay.wall(side, s + off), count: 4, gap: 0.5) { made += 1; break }
            }
        }
        return made
    }

    private static func vendingTry(_ lay: Lay, _ w: Wall, _ bi: Int) -> Bool {
        let len = lay.room.wallLength(w)
        for s in [Float(1.0), len - 1.0, len * 0.5] where s > 0.5 && s < len - 0.5 {
            let p = lay.wall(w, s)
            if p.fits(-0.45, 0.45, 0, 1.7), vendingMachine(p, brand: (bi + 1) % 6, gap: 0) {
                p.reserve(-0.45, 0.45, 0.8, 1.2, gap: 0)
                return true
            }
        }
        return false
    }

    /// Clothes shop: rails of hanging garments and a window stage along the outside walls (window displays only along
    /// low walls), fitting rooms on a tall wall, a till by the door, and a middle of clothes racks, round racks, display
    /// tables, sale bins, mannequins and tiered displays on a loose grid. Soft goods are non-solid: cover comes from
    /// tables, mannequins, fitting-room walls and the till. Any room from about 3 x 3 m.
    @discardableResult
    static func furnishBoutique(_ room: DecorRoom, _ ctx: DecorContext, lowWalls: [DecorRoom.Wall]? = nil) -> Int {
        room.record.use(room, .shop)
        let lay = Lay(room: room, ctx: ctx)
        lay.protectDoors()
        let low = Set(lowWalls ?? exteriorWalls(room))
        let bi = ctx.rng.int(brands.count)
        let longW = longFirst(lay)
        var made = 0
        made += tillBay(lay, low: low, brand: bi, counters: lay.W * lay.D > 200 ? 2 : 1, longWalls: longW)
        // fitting rooms on a tall wall, as far from the door as a free run allows
        if min(lay.W, lay.D) >= 3.5 {
            let tall = longW.filter { !low.contains($0) }
            let far = tall.sorted { farther(lay, $0, $1) }
            for w in far.prefix(1) {
                made += runWall(lay, w, minLen: 2.2, maxLen: 4.4, depth: 1.2, clear: 1.0, step: 1.1, maxCount: 1) { p, L in
                    fittingRooms(p, count: Int((L / 1.1).rounded()), brand: bi, gap: 0)
                } > 0 ? 1 : 0
            }
        }
        // windows: stages along outside walls, rails along the rest
        for (i, w) in longW.enumerated() {
            let len = room.wallLength(w)
            let isLow = low.contains(w)
            let short = i >= 2
            let range: (Float, Float) = short ? (0.9, len - 0.9) : (0, len)
            if isLow {
                made += runWall(lay, w, from: range.0, to: range.1, minLen: 1.8, maxLen: 3.0, depth: 1.0, clear: 0.95, step: 0.6, spacing: 0.9) { p, L in
                    windowDisplay(p.moved(0, 1.0).turned(2), width: L, mannequins: max(1, Int(L / 1.2)), brand: bi, gap: 0)
                }
            } else {
                made += runWall(lay, w, from: range.0, to: range.1, minLen: 1.2, maxLen: 3.6, depth: 0.6) { p, L in
                    ctx.rng.chance(0.7) ? garmentWall(p, length: L, brand: bi, gap: 0) : wallShelving(p, length: L, height: 2.0, brand: bi, gap: 0)
                }
            }
        }
        // the floor
        let items: [Item] = [
            Item(w: 1.2, d: 0.6) { clothesRack($0, width: 1.2, gap: 0.5) },
            Item(w: 1.2, d: 0.6) { clothesRack($0, width: 1.2, gap: 0.5) },
            Item(w: 1.0, d: 1.0) { roundRack($0, gap: 0.5) },
            Item(w: 1.6, d: 0.9) { displayTable($0, gap: 0.5) },
            Item(w: 1.4, d: 0.7) { saleBin($0, brand: bi == 1 ? 2 : 1, gap: 0.5) },
            Item(w: 0.5, d: 0.5) { mannequin($0, gap: 0.5) },
            Item(w: 1.6, d: 0.9) { tieredDisplay($0, brand: bi, gap: 0.5) },
            Item(w: 0.7, d: 0.35) { standingMirror($0, gap: 0.5) },
        ]
        made += scatter(lay, items: items, pitch: (2.4, 2.2), chance: 0.85)
        return made
    }

    /// Orders two walls so the one further from the room's door comes first (true if `a` is farther).
    private static func farther(_ lay: Lay, _ a: Wall, _ b: Wall) -> Bool {
        guard let d = lay.door else { return a.hashValue < b.hashValue }
        func dist(_ w: Wall) -> Float {
            switch w { case .a0: return d.a; case .a1: return lay.W - d.a; case .b0: return d.b; case .b1: return lay.D - d.b }
        }
        return dist(a) > dist(b)
    }

    /// Gift, jewellery, electronics or book shop: tall glass cabinets and shelving on the inner walls, low cases and
    /// pegboards along outside walls, a till by the door, and in the middle a ring of glass-topped counter cases, display
    /// tables, spinner racks, tiered displays and mirrors; a service counter in bigger rooms. Any room from about 3 x 3 m.
    @discardableResult
    static func furnishGiftShop(_ room: DecorRoom, _ ctx: DecorContext, lowWalls: [DecorRoom.Wall]? = nil) -> Int {
        room.record.use(room, .shop)
        let lay = Lay(room: room, ctx: ctx)
        lay.protectDoors()
        let low = Set(lowWalls ?? exteriorWalls(room))
        let bi = ctx.rng.int(brands.count)
        let longW = longFirst(lay)
        var made = 0
        made += tillBay(lay, low: low, brand: bi, counters: lay.W * lay.D > 160 ? 2 : 1, longWalls: longW)
        for (i, w) in longW.enumerated() {
            let len = room.wallLength(w)
            let short = i >= 2
            let range: (Float, Float) = short ? (0.9, len - 0.9) : (0, len)
            if low.contains(w) {
                made += runWall(lay, w, from: range.0, to: range.1, minLen: 1.2, maxLen: 2.4, depth: 0.6, spacing: 0.3) { p, L in
                    displayCase(p, length: L, brand: bi, gap: 0)
                }
                made += runWall(lay, w, from: range.0, to: range.1, minLen: 1.2, maxLen: 3.0, depth: 0.45) { p, L in
                    wallShelving(p, length: L, height: 0.95, brand: bi, gap: 0)
                }
            } else {
                made += runWall(lay, w, from: range.0, to: range.1, minLen: 0.9, maxLen: 3.6, depth: 0.45) { p, L in
                    ctx.rng.chance(0.6) ? tallVitrine(p, width: L, brand: bi, gap: 0) : wallShelving(p, length: L, height: 2.0, brand: bi, gap: 0)
                }
            }
        }
        if lay.W * lay.D >= 60 {
            let ax = Axes(lay: lay)
            let p = ax.at(ax.S / 2, ax.T / 2 - 0.4)
            if p.fits(-1.8, 1.8, 0, 0.9, margin: 0.9), serviceCounter(p, length: 3.0, brand: bi, gap: 0.5) { made += 1 }
        }
        let items: [Item] = [
            Item(w: 1.4, d: 0.6) { displayCase($0, length: 1.4, brand: bi, gap: 0.5) },
            Item(w: 1.8, d: 0.6) { displayCase($0, length: 1.8, brand: bi, gap: 0.5) },
            Item(w: 1.6, d: 0.9) { displayTable($0, gap: 0.5) },
            Item(w: 0.7, d: 0.7) { spinnerRack($0, brand: (bi + 2) % 6, gap: 0.5) },
            Item(w: 1.6, d: 0.9) { tieredDisplay($0, brand: bi, gap: 0.5) },
            Item(w: 0.7, d: 0.35) { standingMirror($0, gap: 0.5) },
            Item(w: 0.9, d: 0.45) { tallVitrine($0, width: 0.9, height: 1.5, brand: bi, gap: 0.5) },
        ]
        made += scatter(lay, items: items, pitch: (2.4, 2.2), chance: 0.85)
        return made
    }

    /// Big grocery or wholesale market (best from 10 x 8 m): produce stands, pallets, chest freezers and baskets near one
    /// end; chest-high gondola aisles with cross aisles beyond; coolers and a deli counter on tall walls; two or three
    /// checkouts by the door with carts. Plenty of cover at hip and chest height and long lanes between.
    @discardableResult
    static func furnishMarket(_ room: DecorRoom, _ ctx: DecorContext, lowWalls: [DecorRoom.Wall]? = nil) -> Int {
        room.record.use(room, .shop)
        let lay = Lay(room: room, ctx: ctx)
        lay.protectDoors()
        let low = Set(lowWalls ?? exteriorWalls(room))
        let bi = ctx.rng.int(brands.count)
        let longW = longFirst(lay)
        let ax = Axes(lay: lay)
        var made = 0
        made += tillBay(lay, low: low, brand: bi, counters: lay.W * lay.D > 300 ? 3 : 2, longWalls: longW)
        // coolers on both long tall walls, a deli counter on the first short one that is tall
        for w in longW.prefix(2) where !low.contains(w) && min(lay.W, lay.D) >= 5 {
            made += runWall(lay, w, minLen: 1.2, maxLen: 7.2, depth: 0.8) { p, L in drinkCooler(p, length: L, brand: bi, gap: 0) }
        }
        for w in longW.suffix(2) where !low.contains(w) && lay.W * lay.D >= 60 {
            let len = room.wallLength(w)
            if runWall(lay, w, from: len * 0.15, to: len * 0.85, minLen: 2.4, maxLen: 4.8, depth: 0.9, step: 0.6, { p, L in
                serviceCounter(p, length: L, brand: (bi + 1) % 6, gap: 0)
            }) > 0 { made += 1; break }
        }
        made += shelveWalls(lay, walls: longW, low: low, brand: bi)
        // produce zone at one end of the long axis, aisles in the rest
        let zone = min(max(ax.S * 0.3, 0), 8)
        let produceAtStart = ctx.rng.chance(0.5)
        let produceItems: [Item] = [
            Item(w: 1.8, d: 0.9) { produceStand($0, brand: 3, gap: 0.5) },
            Item(w: 1.8, d: 0.9) { produceStand($0, length: 1.2, brand: 3, gap: 0.5) },
            Item(w: 1.2, d: 1.0) { palletDisplay($0, layers: 3, brand: (bi + 2) % 6, gap: 0.5) },
            Item(w: 1.8, d: 0.9) { chestFreezer($0, brand: bi, gap: 0.5) },
            Item(w: 0.5, d: 0.4) { basketStand($0, gap: 0.5) },
            Item(w: 1.4, d: 0.7) { saleBin($0, brand: 2, gap: 0.5) },
        ]
        if produceAtStart {
            made += scatter(lay, items: produceItems, sRange: (1.2, max(zone, 2.4)), pitch: (2.7, 2.5), chance: 0.85)
            made += gondolaRows(lay, brand: bi, sFrom: max(zone, 2.4) + 1.0, tallChance: 0.2, lowH: 1.25)
        } else {
            made += scatter(lay, items: produceItems, sRange: (ax.S - max(zone, 2.4), ax.S - 1.2), pitch: (2.7, 2.5), chance: 0.85)
            made += gondolaRows(lay, brand: bi, sTo: ax.S - max(zone, 2.4) + 0.6, tallChance: 0.2, lowH: 1.25)
        }
        // carts
        if let d = lay.door {
            let side: Wall = d.b < 1.5 ? .b0 : (d.b > lay.D - 1.5 ? .b1 : (d.a < 1.5 ? .a0 : .a1))
            let s = side == .a0 || side == .a1 ? d.b : d.a
            let len = room.wallLength(side)
            var placed = 0
            for off: Float in [-3.4, 3.4, -4.6, 4.6, -5.8, 5.8] where placed < 2 && s + off > 0.8 && s + off < len - 0.8 {
                if cartRow(lay.wall(side, s + off), count: 5, gap: 0.5) { made += 1; placed += 1 }
            }
        }
        return made
    }

    /// The pavement in front of a shop: stand on the ground against the shop's facade, facing out. Lays out a blade
    /// sign and a wall sign on the facade and goods on the ground along `width`: style 0 greengrocer (produce stands,
    /// baskets), 1 clothier (racks, a sale bin), 2 general store (vending machine, carts, spinner rack). Everything
    /// outside is `reserve`d, so it simply leaves out what the pavement can't hold. Returns pieces built.
    @discardableResult
    static func arrangeStorefront(_ p: Placer, width: Float = 6, style: Int = 0, brand bi: Int = 0) -> Int {
        let hw = max(2, width) / 2
        var made = 0
        if wallSign(p, width: min(width - 0.5, 4.5), height: 0.7, y: 3.0, brand: bi) { made += 1 }
        if bladeSign(p.moved(hw - 0.4, 0), y: 2.6, brand: (bi + 1) % 6) { made += 1 }
        let st = ((style % 3) + 3) % 3
        func tryPieces(_ list: [(Float, Float, (Placer) -> Bool)]) {
            for (u, v, f) in list where f(p.moved(u, v)) { made += 1 }
        }
        switch st {
        case 0:
            tryPieces([
                (-hw + 1.0, 0.2, { produceStand($0, length: 1.8, brand: bi, gap: 0.5) }),
                (hw - 1.2, 0.2, { produceStand($0, length: 1.8, brand: bi, gap: 0.5) }),
                (0, 1.6, { aFrameSign($0, gap: 0.5) }),
                (-0.6, 0.2, { basketStand($0, gap: 0.5) }),
            ])
        case 1:
            tryPieces([
                (-hw + 0.8, 0.2, { clothesRack($0, width: 1.2, gap: 0.5) }),
                (-hw + 2.4, 0.2, { clothesRack($0, width: 1.2, gap: 0.5) }),
                (hw - 1.0, 0.2, { saleBin($0, width: 1.4, brand: 1, gap: 0.5) }),
                (0.4, 1.6, { aFrameSign($0, gap: 0.5) }),
            ])
        default:
            tryPieces([
                (-hw + 0.8, 0.1, { vendingMachine($0, brand: bi, gap: 0.5) }),
                (-hw + 2.2, 0.1, { spinnerRack($0, brand: bi, gap: 0.5) }),
                (hw - 0.8, 0.1, { cartRow($0, count: 4, gap: 0.5) }),
                (0, 1.6, { aFrameSign($0, gap: 0.5) }),
            ])
        }
        return made
    }

    // MARK: showcase

    static func showcase(_ g: DecorGallery) {
        func slot(_ name: String, _ w: Float, _ d: Float, indoor: Bool = true, _ f: (Placer) -> Void) {
            f(g.slot(name, width: w, depth: d, indoor: indoor))
        }
        slot("wallShelving", 3.2, 1.4) { p in wallShelving(p) }
        slot("wallShelving low", 2.0, 1.4) { p in wallShelving(p, length: 1.2, height: 0.95, brand: 1) }
        slot("gondola", 3.2, 1.9) { p in gondola(p, length: 2.4) }
        slot("gondola tall", 2.6, 1.9) { p in gondola(p, length: 1.8, height: 1.7, brand: 1) }
        slot("drinkCooler", 3.4, 1.8) { p in drinkCooler(p) }
        slot("chestFreezer", 2.8, 1.8) { p in chestFreezer(p) }
        slot("tieredDisplay", 2.4, 1.8) { p in tieredDisplay(p, brand: 5) }
        slot("checkoutCounter", 3.0, 2.2) { p in checkoutCounter(p.moved(0, 0.6), length: 2.2, staffSpace: 0.6) }
        slot("serviceCounter", 4.4, 1.8) { p in serviceCounter(p, length: 3.6, brand: 2) }
        slot("displayCase", 2.4, 1.6) { p in displayCase(p, length: 1.4) }
        slot("displayCase long", 3.0, 1.6) { p in displayCase(p, length: 2.0, brand: 4) }
        slot("tallVitrine", 1.8, 1.4) { p in tallVitrine(p, width: 0.9) }
        slot("tallVitrine run", 3.8, 1.4) { p in tallVitrine(p, width: 2.7, brand: 3) }
        slot("clothesRack", 2.2, 1.6) { p in clothesRack(p) }
        slot("roundRack", 2.0, 2.0) { p in roundRack(p) }
        slot("garmentWall", 3.4, 1.6) { p in garmentWall(p) }
        slot("fittingRooms", 5.2, 2.2) { p in fittingRooms(p, count: 4) }
        slot("mannequin", 1.4, 1.4) { p in mannequin(p, outfit: 34) }
        slot("displayTable", 2.6, 1.8) { p in displayTable(p) }
        slot("saleBin", 2.4, 1.6) { p in saleBin(p) }
        slot("produceStand", 2.8, 1.8) { p in produceStand(p) }
        slot("palletDisplay", 2.0, 1.8) { p in palletDisplay(p) }
        slot("spinnerRack", 1.6, 1.6) { p in spinnerRack(p) }
        slot("vendingMachine", 1.8, 1.6) { p in vendingMachine(p) }
        slot("shoppingCart", 1.6, 2.0) { p in shoppingCart(p, loaded: true) }
        slot("cartRow", 1.6, 2.6) { p in cartRow(p) }
        slot("basketStand", 1.4, 1.4) { p in basketStand(p) }
        slot("standingMirror", 1.6, 1.4) { p in standingMirror(p) }
        slot("windowDisplay", 3.6, 2.0) { p in windowDisplay(p, width: 3.0, mannequins: 2) }
        slot("windowDisplay backdrop", 3.0, 2.0) { p in windowDisplay(p, width: 2.0, mannequins: 1, backdrop: true, brand: 1) }
        slot("pegboard", 3.4, 1.4) { p in pegboard(p) }
        slot("wallSign", 3.4, 1.4) { p in wallSign(p, width: 2.4, y: 1.4, brand: 0) }
        slot("wallSign stripe", 3.4, 1.4) { p in wallSign(p, width: 2.4, height: 0.7, y: 1.4, brand: 1, style: 1) }
        slot("hangingSign", 2.4, 1.6) { p in hangingSign(p.moved(0, 0.5), y: 2.0, ceiling: 3.2) }
        slot("bladeSign", 3.2, 2.6, indoor: false) { p in
            let q = p.moved(1.0, 1.2).turned(1)
            q.box(-1.2, 1.2, -0.4, 0, 0, 3.6, .plaster, tint: CityTint.wall(1), solid: false)
            bladeSign(q, y: 2.4)
        }
        slot("aFrameSign", 1.6, 1.4, indoor: false) { p in aFrameSign(p) }
        slot("signTotem", 4.0, 3.0, indoor: false) { p in signTotem(p) }
        slot("storefront greengrocer", 9, 4, indoor: false) { p in
            p.box(-4.5, 4.5, -0.4, 0, 0, 3.8, .brick, solid: false)
            arrangeStorefront(p, width: 8, style: 0, brand: 3)
        }
        slot("storefront clothier", 9, 4, indoor: false) { p in
            p.box(-4.5, 4.5, -0.4, 0, 0, 3.8, .plaster, tint: CityTint.wall(3), solid: false)
            arrangeStorefront(p, width: 8, style: 1, brand: 1)
        }
        slot("storefront general", 9, 4, indoor: false) { p in
            p.box(-4.5, 4.5, -0.4, 0, 0, 3.8, .plaster, tint: CityTint.wall(6), solid: false)
            arrangeStorefront(p, width: 8, style: 2, brand: 0)
        }
        // whole rooms, small to large. The two open sides of a gallery room are kept low so the camera can see in.
        let open: [DecorRoom.Wall] = [.a1, .b1]
        func show(_ name: String, _ w: Float, _ d: Float, clear: Bool = true, _ f: (DecorRoom, DecorContext) -> Void) {
            var room = g.room(name, width: w, depth: d)
            if !clear {
                var fl = room.floor
                fl.keepClear = []
                room = DecorRoom(record: room.record, floor: fl, rect: room.rect)
            }
            f(room, g.context)
        }
        show("generalStore tiny", 3.4, 3.4, clear: false) { _ = furnishGeneralStore($0, $1, lowWalls: open) }
        show("generalStore small", 6.5, 5.5) { _ = furnishGeneralStore($0, $1, lowWalls: open) }
        show("generalStore medium", 11, 8.5) { _ = furnishGeneralStore($0, $1, lowWalls: open) }
        show("generalStore large", 18, 12) { _ = furnishGeneralStore($0, $1, lowWalls: open) }
        show("boutique tiny", 4, 3.6, clear: false) { _ = furnishBoutique($0, $1, lowWalls: open) }
        show("boutique small", 7, 6) { _ = furnishBoutique($0, $1, lowWalls: open) }
        show("boutique large", 16, 12) { _ = furnishBoutique($0, $1, lowWalls: open) }
        show("giftShop tiny", 4, 3.6, clear: false) { _ = furnishGiftShop($0, $1, lowWalls: open) }
        show("giftShop small", 7, 6) { _ = furnishGiftShop($0, $1, lowWalls: open) }
        show("giftShop large", 15, 11) { _ = furnishGiftShop($0, $1, lowWalls: open) }
        show("market small", 8, 6.5) { _ = furnishMarket($0, $1, lowWalls: open) }
        show("market medium", 14, 9.5) { _ = furnishMarket($0, $1, lowWalls: open) }
        show("market large", 30, 18) { _ = furnishMarket($0, $1, lowWalls: open) }
        show("generalStore narrow", 5.5, 14) { _ = furnishGeneralStore($0, $1, lowWalls: open) }
        show("boutique narrow", 6, 13) { _ = furnishBoutique($0, $1, lowWalls: open) }
        show("giftShop narrow", 6, 12) { _ = furnishGiftShop($0, $1, lowWalls: open) }
        show("market huge", 40, 25) { _ = furnishMarket($0, $1, lowWalls: open) }
    }
}
