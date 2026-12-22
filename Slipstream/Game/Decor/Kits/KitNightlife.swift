import Foundation
import simd

/// Kit: nightlife. Bars and venues (Sixth Street, Rainey): bar counters with back bars, stools, booths, high tables, a stage with speakers and lights, a DJ booth, pool tables, kegs.
/// Catalog page: `Docs/decor/kit-nightlife.md`.
enum KitNightlife: DecorKit {
    static let name = "nightlife"

    // MARK: finishes and colours

    /// Woods and paints for counters, booth frames, tables.
    enum Finish: CaseIterable {
        case walnut, mahogany, oak, black

        var body: (CityMat, UInt8) {
            switch self {
            case .walnut: return (.wood, CityTint.wall(2))
            case .mahogany: return (.iron, 0)
            case .oak: return (.wood, 0)
            case .black: return (.metal, CityTint.tar)
            }
        }
        var panel: (CityMat, UInt8) {
            switch self {
            case .walnut: return (.wood, CityTint.wall(11))
            case .mahogany: return (.iron, CityTint.darkConcrete)
            case .oak: return (.wood, CityTint.wall(2))
            case .black: return (.wood, CityTint.tar)
            }
        }
        var top: (CityMat, UInt8) {
            switch self {
            case .walnut: return (.wood, CityTint.darkConcrete)
            case .mahogany: return (.wood, CityTint.darkConcrete)
            case .oak: return (.wood, CityTint.wall(11))
            case .black: return (.wood, CityTint.darkConcrete)
            }
        }
    }

    /// Cloth and leatherette for booths, banquettes, stools and poufs.
    enum Upholstery: CaseIterable {
        case red, black, green, blue, tan

        var look: (CityMat, UInt8) {
            switch self {
            case .red: return (.wagon, 0)
            case .black: return (.linen, CityTint.tar)
            case .green: return (.linen, 49)
            case .blue: return (.linen, 48)
            case .tan: return (.linen, CityTint.wall(2))
            }
        }
    }

    /// Bright (unshaded) colours for neon, LED panels, lit glass.
    static let neonPink = CityTint.siding(4), neonYellow = CityTint.siding(1), neonBlue = CityTint.siding(7), neonOrange = CityTint.siding(10)
    static let neonViolet = CityTint.siding(11), neonMint = CityTint.siding(3), neonCyan = CityTint.siding(2)
    static func glass(_ i: Int) -> UInt8 { UInt8(48 + abs(i) % 8) }
    static let black = CityTint.tar, charcoal = CityTint.darkConcrete, chrome = CityTint.lightConcrete

    /// Bottle colours for back bars: amber, green glass, bronze, silver, orange, blue, rose.
    static let bottleTints: [UInt8] = [CityTint.siding(6), 49, 50, 51, CityTint.siding(10), CityTint.siding(7), CityTint.wall(8), CityTint.siding(1)]

    /// A small deterministic generator for a piece, so the same spot always gets the same bottles.
    static func rng(_ p: Placer, _ salt: UInt64 = 0) -> SplitMix {
        let x = Int64(p.origin.x * 37), z = Int64(p.origin.z * 37)
        return SplitMix(UInt64(bitPattern: (x &* 73856093) ^ (z &* 19349663)) &+ salt &* 0x9E37)
    }
}

fileprivate extension Placer {
    /// A vertical cylinder centred at local (cu, cv), `d` across.
    @discardableResult
    func cyl(_ cu: Float, _ cv: Float, _ d: Float, _ y0: Float, _ y1: Float, _ mat: CityMat, tint: UInt8 = 0, solid: Bool = true) -> Int {
        box(cu - d / 2, cu + d / 2, cv - d / 2, cv + d / 2, y0, y1, mat, tint: tint, solid: solid, shape: .cylinder)
    }

    /// An unshaded box (neon, LED, lit glass, bottles on a lit shelf): full sky light even indoors, so it glows against dim rooms.
    @discardableResult
    func lit(_ u0: Float, _ u1: Float, _ v0: Float, _ v1: Float, _ y0: Float, _ y1: Float, tint: UInt8, solid: Bool = false) -> Int {
        let f: UInt8 = (interior ? CityBox.detail : CityBox.small) | (solid ? CityBox.solid : 0)
        return box(u0, u1, v0, v1, y0, y1, .linen, tint: tint, solid: solid, flags: f)
    }

    /// A box in a finish (mat, tint).
    @discardableResult
    func fin(_ u0: Float, _ u1: Float, _ v0: Float, _ v1: Float, _ y0: Float, _ y1: Float, _ f: (CityMat, UInt8), solid: Bool = true) -> Int {
        box(u0, u1, v0, v1, y0, y1, f.0, tint: f.1, solid: solid)
    }

    /// A rod that is a neon tube or a rope: unshaded.
    func tube(_ a: float3, _ c: float3, radius: Float, tint: UInt8) {
        beam(a, c, radius: radius, .linen, tint: tint)
    }
}

// MARK: - bars

extension KitNightlife {
    /// A bar counter: service side at v = 0, customer side facing +v. Top at 1.10 m (chest-high cover), foot rail.
    @discardableResult
    static func barCounter(_ p: Placer, length: Float = 3.0, finish: Finish = .walnut, taps: Bool = false) -> Bool {
        let h = max(length, 1.2) / 2
        guard p.reserve(-h, h, 0, 0.78) else { return false }
        counter(p, -h, h, finish, taps: taps)
        return true
    }

    /// The counter between u = a and b: v 0 (service) to 0.72 (top overhang), rail at 0.70.
    fileprivate static func counter(_ p: Placer, _ a: Float, _ b: Float, _ f: Finish, taps: Bool) {
        let L = b - a
        p.box(a, b, 0.04, 0.58, 0, 0.10, .metal, tint: black)
        p.fin(a, b, 0.04, 0.60, 0.10, 1.04, f.body)
        let n = max(1, Int((L / 0.9).rounded()))
        let w = L / Float(n)
        for i in 0..<n {
            let u0 = a + Float(i) * w + 0.07
            p.fin(u0, u0 + w - 0.14, 0.60, 0.635, 0.20, 0.96, f.panel, solid: false)
        }
        p.fin(a, b, 0, 0.72, 1.04, 1.10, f.top)
        p.beam(float3(a + 0.1, 0.20, 0.69), float3(b - 0.1, 0.20, 0.69), radius: 0.025, .metal, tint: chrome)
        p.box(a + 0.1, a + 0.14, 0.62, 0.69, 0.14, 0.22, .metal, tint: chrome, solid: false)
        p.box(b - 0.14, b - 0.1, 0.62, 0.69, 0.14, 0.22, .metal, tint: chrome, solid: false)
        if taps {
            let m = (a + b) / 2
            p.box(m - 0.22, m + 0.22, 0.26, 0.34, 1.10, 1.34, .metal, tint: chrome, solid: false)
            p.box(m - 0.26, m + 0.26, 0.36, 0.50, 1.10, 1.12, .metal, tint: chrome, solid: false)
            let hs: [UInt8] = [neonOrange, neonYellow, black, neonBlue]
            for (i, t) in hs.enumerated() {
                let u = m - 0.15 + Float(i) * 0.10
                p.lit(u - 0.015, u + 0.015, 0.275, 0.305, 1.34, 1.48, tint: t)
            }
        }
    }

    /// A back bar against the wall (v = 0): cabinet with doors at 0.95 m, a mirror, three shelves of bottles to 2.4 m.
    @discardableResult
    static func backBar(_ p: Placer, length: Float = 3.0, finish: Finish = .walnut) -> Bool {
        let h = max(length, 1.2) / 2
        guard p.reserve(-h, h, 0, 0.58) else { return false }
        backBarBody(p, -h, h, finish)
        return true
    }

    fileprivate static func backBarBody(_ p: Placer, _ a: Float, _ b: Float, _ f: Finish) {
        let L = b - a
        p.box(a, b, 0.03, 0.52, 0, 0.10, .metal, tint: black)
        p.fin(a, b, 0, 0.55, 0.10, 0.90, f.body)
        let n = max(1, Int((L / 0.62).rounded()))
        let w = L / Float(n)
        for i in 0..<n {
            let u0 = a + Float(i) * w + 0.05
            p.fin(u0, u0 + w - 0.10, 0.55, 0.575, 0.16, 0.84, f.panel, solid: false)
        }
        p.fin(a, b, 0, 0.58, 0.90, 0.95, f.top)
        // Uprights and crown frame the mirror.
        p.fin(a, a + 0.08, 0, 0.34, 0.95, 2.40, f.panel)
        p.fin(b - 0.08, b, 0, 0.34, 0.95, 2.40, f.panel)
        p.fin(a, b, 0, 0.36, 2.28, 2.40, f.panel)
        p.box(a + 0.08, b - 0.08, 0, 0.03, 0.95, 2.28, .steel, tint: glass(3), flags: p.interior ? CityBox.solid | CityBox.detail : CityBox.solid | CityBox.small)
        var r = rng(p, 1)
        for y in [Float(1.30), 1.65, 2.00] {
            p.fin(a + 0.08, b - 0.08, 0.03, 0.30, y, y + 0.03, f.top, solid: false)
            var u = a + 0.14
            while u < b - 0.20 {
                let w = min(r.range(0.18, 0.45), b - 0.14 - u)
                let hgt = r.range(0.22, 0.32)
                p.lit(u, u + w, 0.08, 0.20, y + 0.03, y + 0.03 + hgt, tint: bottleTints[r.int(bottleTints.count)])
                u += w + r.range(0.03, 0.08)
            }
        }
    }

    /// A whole bar against a wall: back bar at v = 0, the bartender's walkway, the counter, and (optionally) stools along
    /// its customer side. `opening` is where the bartender gets in: 1 a 0.9 m gap at the right end, -1 at the left, 0 none.
    /// Footprint v 0 to 2.3 (2.85 with stools).
    @discardableResult
    static func bar(_ p: Placer, length: Float = 4.0, finish: Finish = .walnut, stools: Bool = true, opening: Int = 1, taps: Bool = true,
                    upholstery: Upholstery = .red) -> Bool {
        let h = max(length, 2.4) / 2
        guard p.reserve(-h, h, 0, stools ? 2.85 : 2.30) else { return false }
        backBarBody(p, -h, h, finish)
        let a = opening < 0 ? -h + 0.9 : -h, b = opening > 0 ? h - 0.9 : h
        counter(p.moved(0, 1.55), a, b, finish, taps: taps)
        if stools {
            var u = a + 0.35
            while u <= b - 0.3 {
                stool(p.moved(u, 2.82).turned(2), back: false, upholstery)
                u += 0.65
            }
        }
        return true
    }

    /// A freestanding island bar: a 1.1 m deep counter block with stools on both long sides and a glass rack overhead.
    /// Centred on u = 0, v 0 to 2.75.
    @discardableResult
    static func barIsland(_ p: Placer, length: Float = 3.6, finish: Finish = .walnut, upholstery: Upholstery = .black) -> Bool {
        let h = max(length, 2.4) / 2
        guard p.reserve(-h, h, 0, 2.75) else { return false }
        // Stools on the back side (facing +v), the island, then stools on the front side.
        var u = -h + 0.35
        while u <= h - 0.3 {
            stool(p.moved(u, 0.0), back: false, upholstery)
            stool(p.moved(u, 2.75).turned(2), back: false, upholstery)
            u += 0.65
        }
        p.box(-h, h, 0.60, 2.15, 0, 0.10, .metal, tint: black)
        p.fin(-h, h, 0.62, 2.13, 0.10, 1.04, finish.body)
        p.fin(-h, h, 0.55, 2.20, 1.04, 1.10, finish.top)
        let n = max(1, Int((2 * h / 0.9).rounded()))
        let w = 2 * h / Float(n)
        for i in 0..<n {
            let u0 = -h + Float(i) * w + 0.07
            p.fin(u0, u0 + w - 0.14, 0.60, 0.62, 0.20, 0.96, finish.panel, solid: false)
            p.fin(u0, u0 + w - 0.14, 2.13, 2.15, 0.20, 0.96, finish.panel, solid: false)
        }
        // Glass rack: two posts and a rail with glasses.
        p.fin(-h + 0.1, -h + 0.18, 1.32, 1.40, 1.10, 2.20, finish.panel)
        p.fin(h - 0.18, h - 0.1, 1.32, 1.40, 1.10, 2.20, finish.panel)
        p.fin(-h + 0.1, h - 0.1, 1.30, 1.42, 2.10, 2.20, finish.panel)
        var r = rng(p, 2)
        var g = -h + 0.3
        while g < h - 0.4 {
            p.lit(g, g + 0.10, 1.32, 1.40, 1.88, 2.10, tint: glass(3))
            g += r.range(0.25, 0.4)
        }
        return true
    }

    /// One bar stool, 0.34 m seat at 0.76 m. Footprint u ±0.22, v 0 to 0.44.
    @discardableResult
    static func barStool(_ p: Placer, back: Bool = false, upholstery: Upholstery = .red) -> Bool {
        guard p.reserve(-0.22, 0.22, 0, 0.44) else { return false }
        stool(p, back: back, upholstery)
        return true
    }

    /// A row of `count` stools, `spacing` apart, centred on u = 0. Footprint v 0 to 0.44.
    @discardableResult
    static func barStools(_ p: Placer, count: Int = 4, spacing: Float = 0.65, back: Bool = false, upholstery: Upholstery = .red) -> Bool {
        let n = max(count, 1)
        let h = Float(n) * spacing / 2
        guard p.reserve(-h, h, 0, 0.44) else { return false }
        for i in 0..<n { stool(p.moved(-h + (Float(i) + 0.5) * spacing, 0), back: back, upholstery) }
        return true
    }

    /// A stool at the placer: seat centre at v = 0.22 (the backrest, if any, behind it at v 0.04).
    fileprivate static func stool(_ p: Placer, back: Bool, _ up: Upholstery) {
        // The scanned bar chair (it has a low back) or the steel stool.
        let real: [(String, Int)] = back ? [("bar_chair_round_01", 0)] : [("bar_chair_round_01", 0), ("metal_stool_01", 0)]
        if p.fitModel(real, -0.22, 0.22, 0, 0.44, height: back ? 1.1 : 0.9, minScale: 0.7, centred: true, seed: p.modelSeed) != nil { return }
        p.cyl(0, 0.22, 0.34, 0, 0.04, .metal, tint: chrome)
        p.cyl(0, 0.22, 0.07, 0.04, 0.66, .metal, tint: chrome)
        p.cyl(0, 0.22, 0.30, 0.24, 0.27, .metal, tint: chrome, solid: false)
        p.cyl(0, 0.22, 0.36, 0.66, 0.78, up.look.0, tint: up.look.1)
        if back { p.box(-0.16, 0.16, 0.03, 0.08, 0.80, 1.08, up.look.0, tint: up.look.1) }
    }
}

// MARK: - seating and tables

extension KitNightlife {
    /// A booth against a wall (open at +v): a high-backed bench each side of a table, closed at the wall end.
    /// Footprint u ±1.04, v 0 to 0.12 + 0.85 x bays. Side backs 1.25 m: good cover.
    @discardableResult
    static func booth(_ p: Placer, bays: Int = 2, finish: Finish = .walnut, upholstery: Upholstery = .red) -> Bool {
        let n = min(max(bays, 1), 3)
        let len = 0.12 + 0.85 * Float(n)
        guard p.reserve(-1.04, 1.04, 0, len) else { return false }
        let up = upholstery.look
        for s in [Float(-1), 1] {
            let o = s * 0.97
            p.fin(o - 0.06, o + 0.06, 0, len, 0, 1.25, finish.body)                  // frame / back
            p.fin(o - 0.075, o + 0.075, 0, len, 1.25, 1.29, finish.top)
            let i0 = s * 0.40, i1 = s * 0.91
            p.fin(min(i0, i1), max(i0, i1), 0.12, len, 0, 0.30, finish.panel)           // seat base
            for k in 0..<n {
                let v0 = 0.12 + Float(k) * 0.85 + 0.015
                p.box(min(i0, i1), max(i0, i1), v0, v0 + 0.82, 0.30, 0.46, up.0, tint: up.1)
                let b0 = s * 0.91, b1 = s * 0.85
                p.box(min(b0, b1), max(b0, b1), v0, v0 + 0.82, 0.50, 1.02, up.0, tint: up.1)
            }
        }
        p.fin(-1.04, 1.04, 0, 0.12, 0, 1.25, finish.body)                                 // wall end
        p.fin(-1.04, 1.04, 0, 0.12, 1.25, 1.29, finish.top)
        p.fin(-0.38, 0.38, 0.22, len - 0.10, 0.69, 0.73, finish.top)                      // table
        for k in 0..<n {
            let c = 0.12 + (Float(k) + 0.5) * 0.85 - 0.04
            p.box(-0.05, 0.05, c - 0.05, c + 0.05, 0.04, 0.69, .metal, tint: chrome)
            p.box(-0.22, 0.22, c - 0.10, c + 0.10, 0, 0.04, .metal, tint: chrome)
        }
        return true
    }

    /// A long upholstered bench against a wall with a back at 0.95 m. Footprint u ±length/2, v 0 to 0.56.
    @discardableResult
    static func banquette(_ p: Placer, length: Float = 2.4, finish: Finish = .walnut, upholstery: Upholstery = .red) -> Bool {
        let h = max(length, 1.0) / 2
        guard p.reserve(-h, h, 0, 0.56) else { return false }
        let up = upholstery.look
        p.fin(-h, h, 0, 0.10, 0, 1.05, finish.body)
        p.fin(-h, h, 0.10, 0.55, 0, 0.30, finish.panel)
        let n = max(1, Int((2 * h / 0.8).rounded()))
        let w = 2 * h / Float(n)
        for i in 0..<n {
            let u0 = -h + Float(i) * w + 0.015
            p.box(u0, u0 + w - 0.03, 0.10, 0.56, 0.30, 0.46, up.0, tint: up.1)
            p.box(u0, u0 + w - 0.03, 0.10, 0.18, 0.50, 0.98, up.0, tint: up.1)
        }
        return true
    }

    /// A low round cocktail table (0.6 m top at 0.6 m) with 2 or 3 poufs. Footprint u ±0.85, v 0 to 1.0 (1.45 with 3 poufs).
    @discardableResult
    static func cocktailTable(_ p: Placer, poufs: Int = 2, upholstery: Upholstery = .red, finish: Finish = .black) -> Bool {
        let three = poufs >= 3
        guard p.reserve(-0.85, 0.85, 0, three ? 1.45 : 1.0) else { return false }
        let up = upholstery.look
        p.cyl(0, 0.5, 0.40, 0, 0.04, .metal, tint: chrome)
        p.cyl(0, 0.5, 0.06, 0.04, 0.58, .metal, tint: chrome)
        p.cyl(0, 0.5, 0.62, 0.58, 0.62, finish.top.0, tint: finish.top.1)
        for s in [Float(-1), 1] { p.cyl(s * 0.56, 0.5, 0.42, 0, 0.42, up.0, tint: up.1) }
        if three { p.cyl(0, 1.06, 0.42, 0, 0.42, up.0, tint: up.1) }
        return true
    }

    /// A tall round table (0.7 m top at 1.05 m, chest-high cover) with 0 to 4 stools around it.
    /// Footprint u ±0.85, v 0 to 1.1 (1.65 with 3 or more stools).
    @discardableResult
    static func highTable(_ p: Placer, stools: Int = 2, finish: Finish = .black, upholstery: Upholstery = .red) -> Bool {
        let big = stools > 2
        let c: Float = big ? 0.82 : 0.55
        guard p.reserve(-0.85, 0.85, 0, big ? 1.65 : 1.10) else { return false }
        p.cyl(0, c, 0.46, 0, 0.04, .metal, tint: chrome)
        p.cyl(0, c, 0.08, 0.04, 1.02, .metal, tint: chrome)
        p.cyl(0, c, 0.72, 1.02, 1.07, finish.top.0, tint: finish.top.1)
        let spots: [(Float, Float, Bool)] = [(-0.65, c, false), (0.65, c, false), (0, c - 0.65, false), (0, c + 0.65, true)]
        for (i, s) in spots.enumerated() where i < stools {
            let q = p.moved(s.0, s.1 - 0.22)
            stool(s.2 ? q.turned(2) : q, back: false, upholstery)
        }
        return true
    }

    /// A wine-barrel standing table: 0.66 m barrel with iron hoops and a 0.8 m top at 1.05 m. Solid cover. Footprint ±0.42 × 0 to 0.84.
    @discardableResult
    static func barrelTable(_ p: Placer, finish: Finish = .oak) -> Bool {
        guard p.reserve(-0.42, 0.42, 0, 0.84) else { return false }
        p.dressed([Dressing("wine_barrel_01", 0, 0.42, scale: float3(0.9, 1.145, 0.9)), Dressing("dr_table_top", 0, 0.42, y: 1.0)]) {
            p.cyl(0, 0.42, 0.62, 0, 1.0, finish.body.0, tint: finish.body.1)
            p.cyl(0, 0.42, 0.67, 0.18, 0.23, .metal, tint: black, solid: false)
            p.cyl(0, 0.42, 0.67, 0.72, 0.77, .metal, tint: black, solid: false)
            p.cyl(0, 0.42, 0.80, 1.0, 1.05, finish.top.0, tint: finish.top.1)
        }
        return true
    }

    /// A communal beer-hall table (0.75 m wide at 0.74 m) with a bench each side. Footprint u ±length/2, v 0 to 1.75.
    @discardableResult
    static func longTable(_ p: Placer, length: Float = 2.4, benches: Bool = true, finish: Finish = .oak) -> Bool {
        let h = max(length, 1.2) / 2
        guard p.reserve(-h, h, 0, 1.75) else { return false }
        p.fin(-h, h, 0.50, 1.25, 0.70, 0.745, finish.top)
        for s in [Float(-1), 1] {
            let o = s * (h - 0.35)
            p.fin(o - 0.04, o + 0.04, 0.58, 1.17, 0, 0.70, finish.panel)
        }
        p.box(-h + 0.35, h - 0.35, 0.82, 0.92, 0.20, 0.26, .metal, tint: black, solid: false)
        if benches {
            for (v0, v1) in [(Float(0.04), Float(0.36)), (1.39, 1.71)] {
                p.fin(-h + 0.05, h - 0.05, v0, v1, 0.42, 0.465, finish.top)
                for s in [Float(-1), 1] {
                    let o = s * (h - 0.3)
                    p.fin(o - 0.03, o + 0.03, v0 + 0.03, v1 - 0.03, 0, 0.42, finish.panel)
                }
            }
        }
        return true
    }
}


// MARK: - stage and band

extension KitNightlife {
    /// A raised stage, back to the wall (v = 0), facing +v: deck at `height` (0.8 m), a step up at one front corner, a curtain
    /// along the back wall and a lighting truss across the front with par cans. With `band` it also carries a drum kit,
    /// two guitar amps, mic stands and monitor wedges (gear can't be placed on a stage with the pieces below, because the
    /// stage has taken its footprint).
    /// `steps`: 1 a step at the right end (outside the deck), -1 at the left, 0 none. `trussY`: height of the lights above the
    /// floor (nil for none; keep it under the ceiling). Footprint u ±(width/2 + 0.95 if a step), v 0 to depth.
    @discardableResult
    static func stage(_ p: Placer, width: Float = 6.0, depth: Float = 3.5, height: Float = 0.8, steps: Int = 1, trussY: Float? = 2.7,
                      curtain: Bool = true, band: Bool = false) -> Bool {
        let w = max(width, 2.4), d = max(depth, 1.8), hh = w / 2, ht = min(max(height, 0.3), 0.92)
        let sw: Float = steps == 0 ? 0 : 0.95
        let u0 = steps < 0 ? -hh - sw : -hh, u1 = steps > 0 ? hh + sw : hh
        guard p.reserve(u0, u1, 0, d) else { return false }
        p.box(-hh, hh, 0, d, 0, ht - 0.05, .metal, tint: black)
        p.box(-hh, hh, 0, d, ht - 0.05, ht, .wood, tint: charcoal)
        p.lit(-hh + 0.2, hh - 0.2, d, d + 0.02, 0.12, 0.17, tint: neonPink)
        if steps != 0 {
            let s = Float(steps > 0 ? 1 : -1)
            let a = s * hh, b = s * (hh + sw)
            p.box(min(a, b), max(a, b), d - 1.3, d - 0.2, 0, ht / 2, .metal, tint: black)
            p.box(min(a, b), max(a, b), d - 1.3, d - 0.2, ht / 2 - 0.04, ht / 2, .wood, tint: charcoal)
        }
        let top = trussY ?? (ht + 2.4)
        if curtain {
            let ch = max(1.2, min(2.3, top - ht - 0.05))
            let n = max(2, Int((w / 1.0).rounded()))
            let cw = (w - 0.2) / Float(n)
            for i in 0..<n {
                let a = -hh + 0.1 + Float(i) * cw
                p.box(a, a + cw, 0.02, 0.14, ht, ht + ch, .wagon, tint: i % 2 == 0 ? 0 : charcoal, solid: false)
            }
        }
        if let ty = trussY {
            let tv = d - 0.35
            p.beam(float3(-hh + 0.1, ty, tv), float3(hh - 0.1, ty, tv), radius: 0.05, .metal, tint: chrome)
            p.beam(float3(-hh + 0.1, ty - 0.25, tv), float3(hh - 0.1, ty - 0.25, tv), radius: 0.03, .metal, tint: chrome)
            for s in [Float(-1), 1] {
                p.box(s * (hh - 0.15) - 0.05, s * (hh - 0.15) + 0.05, tv - 0.05, tv + 0.05, ht, ty + 0.05, .metal, tint: chrome)
            }
            let n = max(2, Int(w / 1.1))
            let cols = [neonPink, neonBlue, neonYellow, neonViolet, neonOrange, neonCyan]
            for i in 0..<n {
                let u = -hh + 0.5 + (w - 1.0) * (Float(i) + 0.5) / Float(n)
                p.cyl(u, tv, 0.2, ty - 0.55, ty - 0.27, .metal, tint: black, solid: false)
                p.lit(u - 0.07, u + 0.07, tv - 0.07, tv + 0.07, ty - 0.575, ty - 0.55, tint: cols[i % cols.count])
            }
        }
        if band {
            let g = p.moved(0, 0, y: ht)
            drumBody(g.moved(0, 0.35))
            if w >= 4.5 {
                ampBody(g.moved(-hh + 0.85, 0.15))
                ampBody(g.moved(hh - 0.85, 0.15))
            }
            if w >= 5.5 {
                speakerBody(g.moved(-hh + 0.95, d - 0.65), tiers: 2)
                speakerBody(g.moved(hh - 0.95, d - 0.65), tiers: 2)
            }
            let spots: [Float] = w >= 5 ? [-1.4, 0, 1.4] : [0]
            for u in spots { micBody(g.moved(u, d - 1.0)) }
            for u in spots where u != 0 { monitorBody(g.moved(u + (u < 0 ? 0.4 : -0.4), d - 0.4).turned(2)) }
            if w < 5 { monitorBody(g.moved(0.9, d - 0.4).turned(2)) }
        }
        return true
    }

    /// A PA speaker stack, black, faces +v: a 0.8 m wide subwoofer with 0 to 2 full-range cabinets on top (0.75 / 1.42 / 1.9 m
    /// tall: tall stacks are solid cover). Footprint u ±0.4, v 0 to 0.65.
    @discardableResult
    static func speakerStack(_ p: Placer, tiers: Int = 2) -> Bool {
        guard p.reserve(-0.4, 0.4, 0, 0.65) else { return false }
        speakerBody(p, tiers: tiers)
        return true
    }

    fileprivate static func speakerBody(_ p: Placer, tiers: Int) {
        let n = min(max(tiers, 1), 3)
        p.box(-0.4, 0.4, 0, 0.65, 0, 0.75, .metal, tint: black)
        p.box(-0.34, 0.34, 0.65, 0.662, 0.06, 0.69, .metal, tint: charcoal, solid: false)
        p.cyl(0, 0.65, 0.46, 0.14, 0.60, .steel, tint: black, solid: false)
        if n >= 2 {
            p.box(-0.28, 0.28, 0.08, 0.55, 0.75, 1.42, .metal, tint: black)
            p.box(-0.23, 0.23, 0.55, 0.562, 0.82, 1.36, .metal, tint: charcoal, solid: false)
            p.lit(-0.03, 0.03, 0.562, 0.57, 1.28, 1.31, tint: chrome)
        }
        if n >= 3 {
            p.box(-0.24, 0.24, 0.12, 0.50, 1.42, 1.90, .metal, tint: black)
            p.box(-0.19, 0.19, 0.50, 0.512, 1.47, 1.85, .metal, tint: charcoal, solid: false)
        }
    }

    /// A stage monitor wedge, low at the front and tall at the back (faces +v). Footprint u ±0.32, v 0 to 0.45, 0.38 m.
    @discardableResult
    static func monitorWedge(_ p: Placer) -> Bool {
        guard p.reserve(-0.32, 0.32, 0, 0.45, gap: 0.2) else { return false }
        monitorBody(p)
        return true
    }

    fileprivate static func monitorBody(_ p: Placer) {
        p.box(-0.32, 0.32, 0, 0.45, 0, 0.38, .metal, tint: black, solid: false, shape: .wedgeNZ)
        p.box(-0.26, 0.26, 0.44, 0.452, 0.04, 0.12, .metal, tint: charcoal, solid: false)
    }

    /// A guitar amp: a 4x12 cabinet with gold grille cloth and a head on top, faces +v. Footprint u ±0.4, v 0 to 0.4, 1.05 m.
    @discardableResult
    static func ampStack(_ p: Placer) -> Bool {
        guard p.reserve(-0.4, 0.4, 0, 0.4) else { return false }
        ampBody(p)
        return true
    }

    fileprivate static func ampBody(_ p: Placer) {
        p.box(-0.38, 0.38, 0, 0.36, 0, 0.78, .metal, tint: black)
        p.box(-0.33, 0.33, 0.36, 0.372, 0.06, 0.72, .linen, tint: CityTint.wall(2), solid: false)
        p.box(-0.35, 0.35, 0.03, 0.31, 0.78, 1.04, .metal, tint: black)
        p.box(-0.30, 0.30, 0.31, 0.322, 0.90, 0.98, .metal, tint: chrome, solid: false)
        p.lit(-0.20, -0.16, 0.322, 0.332, 0.93, 0.95, tint: neonOrange)
    }

    /// A drum kit on a rug, the drummer behind (at the back), facing +v: kick drum, two rack toms, snare, floor tom, hi-hat,
    /// two cymbals. Its core collides, the cymbals and stands do not. Footprint u ±1.1, v 0 to 1.5, 1.6 m to the crash.
    @discardableResult
    static func drumKit(_ p: Placer) -> Bool {
        guard p.reserve(-1.1, 1.1, 0, 1.5) else { return false }
        drumBody(p)
        return true
    }

    fileprivate static func drumBody(_ p: Placer) {
        p.box(-1.05, 1.05, 0, 1.45, 0, 0.02, .linen, tint: charcoal, solid: false)
        // Kick drum on its side (a stepped octagon), front head toward the audience.
        p.box(-0.28, 0.28, 0.74, 1.14, 0.13, 0.47, .wagon, tint: 0, solid: false)
        p.box(-0.20, 0.20, 0.74, 1.14, 0.03, 0.57, .wagon, tint: 0, solid: false)
        p.box(-0.25, 0.25, 1.14, 1.155, 0.15, 0.45, .linen, tint: chrome, solid: false)
        p.box(-0.18, 0.18, 1.14, 1.155, 0.05, 0.55, .linen, tint: chrome, solid: false)
        p.box(-0.5, 0.5, 0.45, 1.20, 0, 0.58, .metal, tint: black, flags: CityBox.solid | CityBox.hidden)
        // Toms and snare, shells in red and heads in white.
        p.cyl(-0.19, 0.97, 0.30, 0.60, 0.80, .wagon, tint: 0, solid: false)
        p.cyl(0.19, 0.97, 0.30, 0.60, 0.80, .wagon, tint: 0, solid: false)
        p.cyl(-0.19, 0.97, 0.28, 0.80, 0.815, .linen, tint: chrome, solid: false)
        p.cyl(0.19, 0.97, 0.28, 0.80, 0.815, .linen, tint: chrome, solid: false)
        p.cyl(-0.30, 0.62, 0.36, 0.56, 0.72, .wagon, tint: 0, solid: false)
        p.cyl(-0.30, 0.62, 0.34, 0.72, 0.735, .linen, tint: chrome, solid: false)
        p.cyl(0.68, 0.70, 0.46, 0.16, 0.64, .wagon, tint: 0, solid: false)
        p.cyl(0.68, 0.70, 0.44, 0.64, 0.655, .linen, tint: chrome, solid: false)
        // Hardware: throne, hi-hat, crash and ride on thin stands.
        p.cyl(0, 0.22, 0.34, 0.46, 0.53, .linen, tint: CityTint.tar, solid: false)
        p.beam(float3(0, 0.02, 0.22), float3(0, 0.46, 0.22), radius: 0.02, .metal, tint: chrome)
        p.beam(float3(-0.80, 0.02, 0.66), float3(-0.80, 0.95, 0.66), radius: 0.012, .metal, tint: chrome)
        p.cyl(-0.80, 0.66, 0.36, 0.95, 0.965, .steel, tint: CityTint.sand, solid: false)
        p.beam(float3(-0.62, 0.02, 1.15), float3(-0.62, 1.55, 1.15), radius: 0.012, .metal, tint: chrome)
        p.cyl(-0.62, 1.15, 0.42, 1.55, 1.565, .steel, tint: CityTint.sand, solid: false)
        p.beam(float3(0.92, 0.02, 1.0), float3(0.92, 1.30, 1.0), radius: 0.012, .metal, tint: chrome)
        p.cyl(0.92, 1.0, 0.50, 1.30, 1.315, .steel, tint: CityTint.sand, solid: false)
    }

    /// A microphone on a stand (non-solid): 1.65 m. Footprint u ±0.2, v 0 to 0.4.
    @discardableResult
    static func micStand(_ p: Placer) -> Bool {
        guard p.reserve(-0.2, 0.2, 0, 0.4, gap: 0.15) else { return false }
        micBody(p)
        return true
    }

    fileprivate static func micBody(_ p: Placer) {
        p.cyl(0, 0.1, 0.26, 0, 0.02, .metal, tint: chrome, solid: false)
        p.beam(float3(0, 0.02, 0.1), float3(0, 1.45, 0.1), radius: 0.013, .metal, tint: chrome)
        p.beam(float3(0, 1.45, 0.1), float3(0, 1.58, 0.28), radius: 0.011, .metal, tint: chrome)
        p.box(-0.025, 0.025, 0.28, 0.36, 1.52, 1.62, .metal, tint: black, solid: false)
    }

    /// A front-of-house mixing desk on a road case: faders and a laptop, the engineer behind it facing +v (the stage is
    /// at -v). Footprint u ±0.85, v 0 to 0.9, 0.92 m (low cover).
    @discardableResult
    static func mixingDesk(_ p: Placer) -> Bool {
        guard p.reserve(-0.85, 0.85, 0, 0.9) else { return false }
        p.box(-0.78, 0.78, 0.08, 0.82, 0, 0.45, .metal, tint: black)
        p.box(-0.8, 0.8, 0.06, 0.84, 0.45, 0.49, .wood, tint: charcoal)
        p.box(-0.5, 0.5, 0.2, 0.7, 0.49, 0.64, .metal, tint: charcoal)
        let cols = [neonBlue, neonYellow, neonPink, neonMint, neonCyan, neonOrange]
        for (i, t) in cols.enumerated() {
            let u = -0.4 + Float(i) * 0.16
            p.lit(u - 0.03, u + 0.03, 0.32, 0.62, 0.64, 0.655, tint: t)
        }
        p.box(0.52, 0.76, 0.3, 0.62, 0.49, 0.50, .metal, tint: black, solid: false)
        p.box(0.54, 0.74, 0.60, 0.62, 0.50, 0.70, .metal, tint: black, solid: false)
        p.lit(0.56, 0.72, 0.598, 0.60, 0.52, 0.68, tint: neonCyan)
        return true
    }

    /// A DJ booth on a 0.25 m riser, facing +v: a lit-front console (1.1 m, chest-high cover) with two decks, a mixer and a
    /// laptop; the DJ stands behind it. Footprint u ±(width/2 + 0.2), v 0 to 1.65.
    @discardableResult
    static func djBooth(_ p: Placer, width: Float = 2.6, tintA a: UInt8 = neonPink, tintB b: UInt8 = neonBlue) -> Bool {
        let w = max(width, 1.8), h = w / 2
        guard p.reserve(-h - 0.2, h + 0.2, 0, 1.65) else { return false }
        p.box(-h - 0.2, h + 0.2, 0, 1.65, 0, 0.25, .wood, tint: charcoal)
        p.box(-h, h, 0.75, 1.35, 0.25, 1.10, .metal, tint: black)
        let n = max(3, Int((w / 0.45).rounded()))
        let sw = (w - 0.2) / Float(n)
        for i in 0..<n {
            let u0 = -h + 0.1 + Float(i) * sw
            p.lit(u0 + 0.03, u0 + sw - 0.03, 1.35, 1.37, 0.38, 1.0, tint: i % 2 == 0 ? a : b)
        }
        p.box(-h - 0.03, h + 0.03, 0.72, 1.40, 1.10, 1.14, .wood, tint: black)
        for s in [Float(-1), 1] {
            let c = s * min(0.62, h - 0.45)
            p.box(c - 0.20, c + 0.20, 0.82, 1.28, 1.14, 1.19, .metal, tint: charcoal)
            p.cyl(c, 1.04, 0.32, 1.19, 1.205, .metal, tint: chrome, solid: false)
            p.cyl(c, 1.04, 0.10, 1.205, 1.21, .metal, tint: black, solid: false)
        }
        p.box(-0.17, 0.17, 0.84, 1.26, 1.14, 1.22, .metal, tint: black)
        p.lit(-0.13, 0.13, 1.0, 1.22, 1.22, 1.225, tint: neonYellow)
        let lu = h - 0.25
        if lu > 0.95 {
            p.box(lu - 0.17, lu + 0.17, 0.85, 1.12, 1.14, 1.16, .metal, tint: charcoal, solid: false)
            p.box(lu - 0.16, lu + 0.16, 0.85, 0.87, 1.16, 1.34, .metal, tint: black, solid: false)
        }
        return true
    }
}

// MARK: - games and machines

extension KitNightlife {
    enum Felt {
        case green, blue, red
        var look: (CityMat, UInt8) {
            switch self {
            case .green: return (.linen, CityTint.turf)
            case .blue: return (.linen, 48)
            case .red: return (.wagon, 0)
            }
        }
    }

    /// A pool table, long side along u, with a hanging lamp over it. Rails 0.86 m: waist-high cover, see-through below 0.5 m.
    /// `lampY` is the lamp's underside (nil for no lamp), `ceiling` where its rods end. Footprint u ±1.4, v 0 to 1.5.
    @discardableResult
    static func poolTable(_ p: Placer, felt: Felt = .green, lampY: Float? = 1.95, ceiling: Float = 3.0, finish: Finish = .walnut) -> Bool {
        guard p.reserve(-1.4, 1.4, 0, 1.5) else { return false }
        // The scanned table, its lamp hanging over it (the box lamp only where the room has no ceiling for it).
        if (lampY == nil || ceiling >= 2.4), p.model("pool_table", -1.4, 1.4, 0, 1.5, turn: 1, grow: 1.1, centred: true, collideTop: 0.87) {
            return true
        }
        let f = finish.body, pn = finish.panel
        for sx in [Float(-1), 1] {
            for (v0, v1) in [(Float(0.04), Float(0.22)), (1.28, 1.46)] {
                p.fin(sx * 1.32 - 0.09, sx * 1.32 + 0.09, v0, v1, 0, 0.55, pn)
            }
        }
        p.fin(-1.36, 1.36, 0.05, 1.45, 0.50, 0.80, f)
        p.box(-1.26, 1.26, 0.14, 1.36, 0.76, 0.82, felt.look.0, tint: felt.look.1, solid: false)
        p.fin(-1.4, -1.26, 0, 1.5, 0.80, 0.87, pn)
        p.fin(1.26, 1.4, 0, 1.5, 0.80, 0.87, pn)
        p.fin(-1.26, 1.26, 0, 0.14, 0.80, 0.87, pn)
        p.fin(-1.26, 1.26, 1.36, 1.5, 0.80, 0.87, pn)
        for (u, v) in [(Float(-1.33), Float(0.07)), (1.33, 0.07), (-1.33, 1.43), (1.33, 1.43), (0, 0.06), (0, 1.44)] {
            p.box(u - 0.07, u + 0.07, v - 0.07, v + 0.07, 0.87, 0.875, .metal, tint: black, solid: false)
        }
        p.box(-0.62, -0.56, 0.72, 0.78, 0.82, 0.88, .linen, tint: chrome, solid: false)
        for (i, c) in [neonYellow, neonPink, neonBlue].enumerated() {
            let u = 0.55 + Float(i % 2) * 0.07, v = 0.68 + Float(i) * 0.07
            p.box(u, u + 0.06, v, v + 0.06, 0.82, 0.88, .linen, tint: c, solid: false)
        }
        if let ly = lampY {
            p.lit(-0.9, 0.9, 0.45, 1.05, ly + 0.04, ly + 0.2, tint: glass(1))
            p.lit(-0.86, 0.86, 0.49, 1.01, ly - 0.01, ly + 0.04, tint: neonYellow)
            for s in [Float(-1), 1] { p.beam(float3(s * 0.7, ly + 0.2, 0.75), float3(s * 0.7, max(ceiling, ly + 0.3), 0.75), radius: 0.012, .steel, tint: black) }
        }
        return true
    }

    /// A wall rack of cues (non-solid): wall at v = 0, 1.0 m wide, between 0.9 and 1.9 m. No floor footprint; always builds.
    @discardableResult
    static func cueRack(_ p: Placer) -> Bool {
        p.box(-0.35, 0.35, 0.0, 0.05, 1.0, 1.9, .wood, tint: charcoal, solid: false)
        for i in 0..<5 {
            let u = -0.24 + Float(i) * 0.12
            p.beam(float3(u, 1.0, 0.075), float3(u, 1.85, 0.075), radius: 0.013, .wood, tint: i % 2 == 0 ? 0 : CityTint.wall(11))
        }
        p.box(-0.35, 0.35, 0.05, 0.10, 1.12, 1.18, .wood, tint: charcoal, solid: false)
        p.box(-0.35, 0.35, 0.05, 0.10, 1.62, 1.68, .wood, tint: charcoal, solid: false)
        return true
    }

    /// A dartboard in a cabinet on the wall (centre at 1.73 m), with the throwing line drawn on the floor 2.37 m out.
    /// Builds nothing solid; the board needs no floor footprint but nothing may stand against the wall in front of it.
    @discardableResult
    static func dartboard(_ p: Placer, oche: Bool = true) -> Bool {
        guard p.fits(-0.35, 0.35, 0, 0.2) else { return false }
        p.box(-0.32, 0.32, 0, 0.05, 1.38, 2.08, .wood, tint: CityTint.darkConcrete, solid: false)
        // Round board as stepped octagons: black, cream, red, green bull.
        func disc(_ r: Float, _ v0: Float, _ v1: Float, _ tint: UInt8, mat: CityMat = .linen) {
            let c = r * 0.42
            p.box(-r, r, v0, v1, 1.73 - c, 1.73 + c, mat, tint: tint, solid: false)
            p.box(-c, c, v0, v1, 1.73 - r, 1.73 + r, mat, tint: tint, solid: false)
        }
        disc(0.23, 0.05, 0.062, black, mat: .metal)
        disc(0.19, 0.062, 0.068, neonYellow)
        disc(0.10, 0.068, 0.074, CityTint.burntOrange)
        disc(0.035, 0.074, 0.08, neonMint)
        if oche { p.box(-0.35, 0.35, 2.37, 2.41, 0, 0.012, .linen, tint: chrome, solid: false) }
        return true
    }

    /// A jukebox, 0.85 m wide and 1.5 m tall, with a domed top and a glowing front, faces +v. Solid cover.
    /// Footprint u ±0.45, v 0 to 0.6.
    @discardableResult
    static func jukebox(_ p: Placer, tint t: UInt8 = neonOrange) -> Bool {
        guard p.reserve(-0.45, 0.45, 0, 0.6) else { return false }
        p.box(-0.42, 0.42, 0, 0.55, 0, 1.12, .wagon, tint: 0)
        p.box(-0.42, 0.42, 0.04, 0.56, 1.12, 1.55, .wagon, tint: CityTint.granite, shape: .dome)
        p.box(-0.46, -0.38, 0.0, 0.56, 0.05, 1.15, .metal, tint: chrome)
        p.box(0.38, 0.46, 0.0, 0.56, 0.05, 1.15, .metal, tint: chrome)
        p.lit(-0.32, 0.32, 0.55, 0.57, 0.78, 1.30, tint: t)
        p.lit(-0.30, 0.30, 0.55, 0.57, 0.28, 0.40, tint: neonYellow)
        p.box(-0.34, 0.34, 0.55, 0.565, 0.40, 0.78, .metal, tint: charcoal, solid: false)
        p.box(-0.20, 0.20, 0.55, 0.58, 0.12, 0.26, .metal, tint: chrome, solid: false)
        return true
    }

    /// A stand-up arcade cabinet (0.7 m wide, 1.85 m tall) with a bright marquee and screen, faces +v. Footprint u ±0.38, v 0 to 0.8.
    @discardableResult
    static func arcadeCabinet(_ p: Placer, tint t: UInt8 = neonCyan) -> Bool {
        guard p.reserve(-0.38, 0.38, 0, 0.8) else { return false }
        p.box(-0.35, 0.35, 0, 0.70, 0, 1.0, .metal, tint: black)
        p.box(-0.35, 0.35, 0, 0.55, 1.0, 1.82, .metal, tint: black)
        p.box(-0.33, 0.33, 0.50, 0.80, 1.0, 1.08, .metal, tint: charcoal)
        p.lit(-0.28, 0.28, 0.552, 0.562, 1.12, 1.62, tint: t)
        p.lit(-0.32, 0.32, 0.50, 0.62, 1.70, 1.82, tint: neonPink)
        for (i, c) in [neonYellow, neonPink, neonBlue].enumerated() {
            let u = -0.15 + Float(i) * 0.15
            p.lit(u - 0.03, u + 0.03, 0.62, 0.68, 1.08, 1.12, tint: c)
        }
        p.lit(-0.356, -0.35, 0.05, 0.65, 0.1, 0.9, tint: neonPink)
        p.lit(0.35, 0.356, 0.05, 0.65, 0.1, 0.9, tint: neonPink)
        return true
    }

    /// A pinball machine, playfield glass sloping toward the player at +v, tall lit backbox at the back. Footprint u ±0.38, v 0 to 1.4, 0.95 m (backbox 1.9 m).
    @discardableResult
    static func pinball(_ p: Placer, tint t: UInt8 = neonViolet) -> Bool {
        guard p.reserve(-0.38, 0.38, 0, 1.4) else { return false }
        p.box(-0.30, 0.30, 0.18, 1.36, 0, 0.78, .metal, tint: black)
        p.box(-0.32, 0.32, 0.18, 1.38, 0.78, 0.96, .metal, tint: charcoal, shape: .wedgeNZ)
        p.lit(-0.24, 0.24, 0.5, 1.2, 0.80, 0.82, tint: t)
        p.box(-0.32, 0.32, 0.0, 0.22, 0.78, 1.92, .metal, tint: black)
        p.lit(-0.27, 0.27, 0.22, 0.235, 1.12, 1.84, tint: neonPink)
        p.lit(-0.20, 0.20, 0.235, 0.245, 1.36, 1.60, tint: neonYellow)
        p.box(-0.37, -0.31, 0.5, 1.2, 0.0, 0.7, .metal, tint: chrome, solid: false)
        p.box(0.31, 0.37, 0.5, 1.2, 0.0, 0.7, .metal, tint: chrome, solid: false)
        return true
    }

    /// A shuffleboard table, 4.2 m long, 0.55 m wide, 0.8 m tall: a bar-game classic, waist-high long cover.
    /// Footprint u ±2.15, v 0 to 0.65.
    @discardableResult
    static func shuffleboard(_ p: Placer, finish: Finish = .oak) -> Bool {
        guard p.reserve(-2.15, 2.15, 0, 0.65) else { return false }
        for u in [Float(-1.95), -0.0, 1.95] {
            p.fin(u - 0.08, u + 0.08, 0.05, 0.60, 0, 0.74, finish.panel)
        }
        p.fin(-2.1, 2.1, 0.03, 0.62, 0.70, 0.76, finish.body)
        p.box(-2.0, 2.0, 0.12, 0.53, 0.76, 0.785, .wood, tint: CityTint.sand)
        p.box(-2.1, 2.1, 0.03, 0.10, 0.76, 0.80, .wood, tint: CityTint.darkConcrete)
        p.box(-2.1, 2.1, 0.55, 0.62, 0.76, 0.80, .wood, tint: CityTint.darkConcrete)
        p.box(-2.1, -2.0, 0.03, 0.62, 0.76, 0.80, .wood, tint: CityTint.darkConcrete)
        p.box(2.0, 2.1, 0.03, 0.62, 0.76, 0.80, .wood, tint: CityTint.darkConcrete)
        for u in [Float(-1.55), 1.55] { p.lit(u - 0.02, u + 0.02, 0.13, 0.52, 0.785, 0.79, tint: neonYellow) }
        for (u, c) in [(Float(-1.0), neonPink), (1.2, neonBlue)] { p.cyl(u, 0.33, 0.07, 0.785, 0.80, .metal, tint: c == neonPink ? CityTint.burntOrange : charcoal, solid: false) }
        return true
    }

    /// A foosball table, 1.4 m long, 0.9 m tall, with eight rods and handles. Footprint u ±0.75, v 0 to 0.85.
    @discardableResult
    static func foosball(_ p: Placer) -> Bool {
        guard p.reserve(-0.75, 0.75, 0, 0.85) else { return false }
        for (u, v) in [(Float(-0.62), Float(0.08)), (0.62, 0.08), (-0.62, 0.75), (0.62, 0.75)] {
            p.box(u - 0.05, u + 0.05, v - 0.05, v + 0.05, 0, 0.62, .metal, tint: black)
        }
        p.box(-0.70, 0.70, 0.02, 0.83, 0.58, 0.88, .wood, tint: CityTint.darkConcrete)
        p.box(-0.62, 0.62, 0.10, 0.75, 0.86, 0.885, .linen, tint: CityTint.turf, solid: false)
        for i in 0..<8 {
            let u = -0.52 + Float(i) * 0.148
            let c: UInt8 = i % 2 == 0 ? neonOrange : neonBlue
            p.beam(float3(u, 0.97, -0.04), float3(u, 0.97, 0.89), radius: 0.011, .metal, tint: chrome)
            p.lit(u - 0.025, u + 0.025, -0.07, -0.02, 0.94, 1.0, tint: c)
            p.box(u - 0.03, u + 0.03, 0.22, 0.27, 0.88, 0.96, .linen, tint: c, solid: false)
        }
        return true
    }
}

// MARK: - signs, queue and door

extension KitNightlife {
    enum NeonKind { case cocktail, beer, note, open, arrow }

    /// A neon sign flat on the wall (wall at v = 0): a dark backing board with unshaded tubes. Non-solid, no floor footprint,
    /// always builds. `y` is the bottom edge above the floor, `size` the board's width and height (a square).
    @discardableResult
    static func neonSign(_ p: Placer, kind: NeonKind = .cocktail, tint t: UInt8 = neonPink, y: Float = 1.9, size: Float = 1.0) -> Bool {
        let s = max(size, 0.4), h = s / 2
        p.box(-h, h, 0, 0.03, y, y + s, .metal, tint: black, solid: false)
        let r = max(0.012, s * 0.02)
        func line(_ x0: Float, _ y0: Float, _ x1: Float, _ y1: Float, _ tt: UInt8 = t) {
            p.tube(float3(x0 * s, y + y0 * s, 0.045), float3(x1 * s, y + y1 * s, 0.045), radius: r, tint: tt)
        }
        func dot(_ x: Float, _ yy: Float, _ d: Float, _ tt: UInt8 = t) {
            p.lit(x * s - d * s / 2, x * s + d * s / 2, 0.03, 0.05, y + yy * s - d * s / 2, y + yy * s + d * s / 2, tint: tt)
        }
        switch kind {
        case .cocktail:
            line(-0.32, 0.88, 0.32, 0.88); line(-0.32, 0.88, 0, 0.48); line(0.32, 0.88, 0, 0.48)
            line(0, 0.48, 0, 0.14); line(-0.2, 0.14, 0.2, 0.14)
            dot(0.1, 0.78, 0.07, neonMint)
        case .beer:
            line(-0.2, 0.12, 0.2, 0.12); line(-0.2, 0.12, -0.2, 0.68); line(0.2, 0.12, 0.2, 0.68); line(-0.2, 0.68, 0.2, 0.68)
            line(0.2, 0.55, 0.36, 0.55); line(0.36, 0.55, 0.36, 0.25); line(0.36, 0.25, 0.2, 0.25)
            dot(-0.12, 0.76, 0.13, neonYellow); dot(0.02, 0.8, 0.15, neonYellow); dot(0.14, 0.75, 0.12, neonYellow)
        case .note:
            dot(-0.2, 0.2, 0.2); dot(0.22, 0.12, 0.2)
            line(-0.12, 0.22, -0.12, 0.78); line(0.30, 0.14, 0.30, 0.70); line(-0.12, 0.78, 0.30, 0.70)
        case .open:
            line(-0.46, 0.3, 0.46, 0.3); line(-0.46, 0.7, 0.46, 0.7); line(-0.46, 0.3, -0.46, 0.7); line(0.46, 0.3, 0.46, 0.7)
            for i in 0..<4 {
                let x = -0.31 + Float(i) * 0.21
                p.lit(x * s - 0.07 * s, x * s + 0.07 * s, 0.03, 0.05, y + 0.38 * s, y + 0.62 * s, tint: i % 2 == 0 ? t : neonYellow)
            }
        case .arrow:
            line(-0.4, 0.5, 0.2, 0.5); line(0.4, 0.5, 0.1, 0.78); line(0.4, 0.5, 0.1, 0.22); line(0.1, 0.78, 0.1, 0.22)
        }
        return true
    }

    /// A collage of gig posters (non-solid): wall at v = 0, `width` x `height` metres starting at `y`. No footprint; always builds.
    @discardableResult
    static func posterWall(_ p: Placer, width: Float = 2.4, height: Float = 1.6, y: Float = 0.9) -> Bool {
        var r = rng(p, 3)
        let w = max(width, 0.8), cols = max(2, Int(w / 0.55))
        let cw = w / Float(cols)
        let tints = [neonYellow, neonPink, neonBlue, neonViolet, neonOrange, neonMint, CityTint.wall(0), CityTint.wall(3)]
        for i in 0..<cols {
            let pw = cw * r.range(0.72, 0.9), ph = min(height, r.range(0.55, 0.9) * (height / 1.0 > 1 ? 1.0 : height))
            let u = -w / 2 + Float(i) * cw + (cw - pw) / 2
            let v0 = y + r.range(0, max(0.01, height - ph))
            p.lit(u, u + pw, 0.012, 0.02, v0, v0 + ph, tint: tints[r.int(tints.count)])
            p.box(u + pw * 0.12, u + pw * 0.88, 0.02, 0.024, v0 + ph * 0.55, v0 + ph * 0.7, .metal, tint: black, solid: false)
            p.box(u + pw * 0.12, u + pw * 0.6, 0.02, 0.024, v0 + ph * 0.2, v0 + ph * 0.28, .metal, tint: charcoal, solid: false)
        }
        return true
    }

    /// A queue line of chrome posts and velvet rope along u (ropes sag between the posts and do not collide), posts 0.95 m.
    /// Footprint u ±(length/2 + 0.15), v 0 to 0.3.
    @discardableResult
    static func velvetRope(_ p: Placer, length: Float = 3.0) -> Bool {
        let L = max(length, 1.0), h = L / 2
        guard p.reserve(-h - 0.15, h + 0.15, 0, 0.3) else { return false }
        let n = Int((L / 1.5).rounded(.up)) + 1
        var xs: [Float] = []
        for i in 0..<n {
            let u = -h + L * Float(i) / Float(n - 1)
            xs.append(u)
            p.cyl(u, 0.15, 0.30, 0, 0.03, .metal, tint: chrome, solid: false)
            p.box(u - 0.025, u + 0.025, 0.125, 0.175, 0.03, 0.96, .metal, tint: chrome)
            p.box(u - 0.04, u + 0.04, 0.11, 0.19, 0.96, 1.04, .steel, tint: CityTint.sand, solid: false)
        }
        for i in 0..<(n - 1) {
            let a = xs[i], b = xs[i + 1], m = (a + b) / 2
            p.beam(float3(a, 0.92, 0.15), float3(m, 0.80, 0.15), radius: 0.02, .wagon, tint: 0)
            p.beam(float3(m, 0.80, 0.15), float3(b, 0.92, 0.15), radius: 0.02, .wagon, tint: 0)
        }
        return true
    }

    /// A door station: a lectern podium (1.1 m) with a lit tablet, a stool, and a lit board behind. Faces +v (the line forms
    /// at +v). Footprint u ±0.95, v 0 to 0.7.
    @discardableResult
    static func doorPodium(_ p: Placer, tint t: UInt8 = neonPink) -> Bool {
        guard p.reserve(-0.95, 0.95, 0, 0.7) else { return false }
        p.box(-0.3, 0.3, 0.12, 0.55, 0, 1.05, .wood, tint: CityTint.tar)
        p.box(-0.34, 0.34, 0.08, 0.60, 1.05, 1.10, .wood, tint: CityTint.darkConcrete)
        p.box(-0.18, 0.18, 0.20, 0.40, 1.10, 1.20, .metal, tint: black, solid: false)
        p.lit(-0.16, 0.16, 0.40, 0.404, 1.12, 1.19, tint: neonCyan)
        p.cyl(0.65, 0.4, 0.34, 0, 0.04, .metal, tint: chrome)
        p.cyl(0.65, 0.4, 0.06, 0.04, 0.70, .metal, tint: chrome)
        p.cyl(0.65, 0.4, 0.34, 0.70, 0.78, .linen, tint: CityTint.tar)
        p.box(-0.5, 0.5, 0, 0.04, 1.15, 2.05, .metal, tint: black, solid: false)
        p.lit(-0.38, 0.38, 0.04, 0.05, 1.7, 1.86, tint: t)
        p.lit(-0.38, 0.1, 0.04, 0.05, 1.45, 1.55, tint: neonYellow)
        p.lit(-0.38, -0.1, 0.04, 0.05, 1.25, 1.33, tint: neonYellow)
        return true
    }

    /// A merch table with a skirt, shirt stacks, a record crate and a lit banner behind. Faces +v. Footprint u ±1.0, v 0 to 0.95, table 0.78 m.
    @discardableResult
    static func merchTable(_ p: Placer) -> Bool {
        guard p.reserve(-1.0, 1.0, 0, 0.95) else { return false }
        p.box(-0.9, 0.9, 0.2, 0.8, 0.74, 0.78, .wood, tint: charcoal)
        p.box(-0.88, 0.88, 0.76, 0.80, 0.0, 0.74, .linen, tint: CityTint.tar)
        for s in [Float(-1), 1] { p.box(s * 0.84 - 0.03, s * 0.84 + 0.03, 0.22, 0.74, 0, 0.74, .metal, tint: black) }
        let ts = [neonPink, neonBlue, neonYellow, neonMint]
        for (i, t) in ts.enumerated() {
            let u = -0.75 + Float(i) * 0.36
            p.box(u, u + 0.30, 0.3, 0.6, 0.78, 0.88, .linen, tint: t, solid: false)
        }
        p.box(0.50, 0.88, 0.32, 0.68, 0.78, 0.90, .wood, tint: CityTint.wall(2), solid: false)
        p.box(-0.6, 0.6, 0.0, 0.04, 0.8, 2.0, .linen, tint: CityTint.tar, solid: false)
        p.lit(-0.5, 0.5, 0.04, 0.045, 1.6, 1.85, tint: neonOrange)
        p.lit(-0.5, 0.1, 0.04, 0.045, 1.2, 1.4, tint: neonViolet)
        return true
    }
}

// MARK: - kegs, crates, lights

extension KitNightlife {
    fileprivate static func kegBody(_ p: Placer, _ cu: Float, _ cv: Float, _ y0: Float, band: UInt8) {
        p.cyl(cu, cv, 0.40, y0 + 0.03, y0 + 0.56, .limewash, tint: chrome)
        p.cyl(cu, cv, 0.43, y0, y0 + 0.05, .steel, tint: charcoal, solid: false)
        p.cyl(cu, cv, 0.43, y0 + 0.51, y0 + 0.58, .steel, tint: band, solid: false)
        p.box(cu - 0.035, cu + 0.035, cv - 0.035, cv + 0.035, y0 + 0.58, y0 + 0.64, .metal, tint: black, solid: false)
    }

    /// One steel keg, 0.43 m across and 0.64 m tall (with the coupler): chest-high-ish cover when 2 or more stand together.
    /// Footprint u ±0.25, v 0 to 0.5.
    @discardableResult
    static func keg(_ p: Placer, band: UInt8 = neonOrange) -> Bool {
        guard p.reserve(-0.25, 0.25, 0, 0.5, gap: 0.3) else { return false }
        kegBody(p, 0, 0.25, 0, band: band)
        return true
    }

    /// A keg rack against a wall: a steel frame with `tiers` shelves of `cols` kegs (0.62 m per tier), 1.3 m with two tiers.
    /// Footprint u ±(cols x 0.23 + 0.05), v 0 to 0.55.
    @discardableResult
    static func kegRack(_ p: Placer, cols: Int = 3, tiers: Int = 2) -> Bool {
        let c = min(max(cols, 1), 6), t = min(max(tiers, 1), 3)
        let h = Float(c) * 0.23 + 0.05
        guard p.reserve(-h, h, 0, 0.55) else { return false }
        let top = Float(t) * 0.62
        for s in [Float(-1), 1] {
            for v in [Float(0.03), 0.52] { p.box(s * h - 0.025, s * h + 0.025, v - 0.025, v + 0.025, 0, top + 0.05, .steel, tint: charcoal) }
        }
        var r = rng(p, 4)
        let bands = [neonOrange, neonBlue, neonYellow, neonMint, neonPink]
        for k in 0..<t {
            let y = Float(k) * 0.62
            p.box(-h, h, 0.0, 0.55, y, y + 0.03, .steel, tint: charcoal)
            for i in 0..<c { kegBody(p, -h + 0.05 + (Float(i) + 0.5) * 0.46, 0.28, y + 0.03, band: bands[r.int(bands.count)]) }
        }
        return true
    }

    /// A stack of beer crates, 2 wide and 2 high, with bottle tops showing. Footprint u ±0.45, v 0 to 0.35, 0.6 m.
    @discardableResult
    static func bottleCrates(_ p: Placer) -> Bool {
        guard p.reserve(-0.45, 0.45, 0, 0.35, gap: 0.3) else { return false }
        var r = rng(p, 5)
        for (i, u) in [Float(-0.44), 0.0].enumerated() {
            for k in 0..<2 {
                let y = Float(k) * 0.28
                p.box(u + 0.01, u + 0.43, 0.01, 0.34, y, y + 0.26, .linen, tint: i == k ? neonYellow : CityTint.siding(6))
                if k == 1 { p.lit(u + 0.04, u + 0.40, 0.04, 0.31, y + 0.26, y + 0.32, tint: bottleTints[r.int(bottleTints.count)]) }
            }
        }
        return true
    }

    /// A mirror ball (0.45 m) hung at height `y`, on a rod up to `ceiling`. Non-solid, no footprint; always builds.
    @discardableResult
    static func discoBall(_ p: Placer, y: Float = 2.5, ceiling: Float = 3.0, size: Float = 0.45) -> Bool {
        let d = size
        let layers: [(Float, Float)] = [(0.45, -0.34), (0.82, -0.22), (1.0, -0.06), (0.82, 0.10), (0.45, 0.22)]
        for (k, l) in layers.enumerated() {
            let y0 = y + l.1 * d, y1 = y0 + 0.16 * d
            p.cyl(0, 0, d * l.0, y0, y1, .steel, tint: k % 2 == 0 ? chrome : glass(3), solid: false)
        }
        p.beam(float3(0, y + 0.38 * d, 0), float3(0, max(ceiling, y + 0.5), 0), radius: 0.01, .steel, tint: black)
        return true
    }

    /// A lighting tower: weighted base, pole and a crossbar with four coloured lights. `height` to the crossbar (2.4 m).
    /// Footprint u ±0.5, v 0 to 0.5.
    @discardableResult
    static func lightTower(_ p: Placer, height: Float = 2.4) -> Bool {
        guard p.reserve(-0.5, 0.5, 0, 0.5, gap: 0.3) else { return false }
        let h = max(height, 1.6)
        p.cyl(0, 0.25, 0.5, 0, 0.05, .steel, tint: charcoal)
        p.box(-0.03, 0.03, 0.22, 0.28, 0.05, h, .steel, tint: charcoal)
        p.box(-0.5, 0.5, 0.22, 0.28, h - 0.06, h, .steel, tint: charcoal, solid: false)
        let cols = [neonPink, neonBlue, neonYellow, neonViolet]
        for (i, c) in cols.enumerated() {
            let u = -0.38 + Float(i) * 0.253
            p.cyl(u, 0.25, 0.17, h - 0.36, h - 0.06, .metal, tint: black, solid: false)
            p.lit(u - 0.06, u + 0.06, 0.19, 0.31, h - 0.39, h - 0.36, tint: c)
        }
        return true
    }

    /// A dance floor of lit checker tiles flush with the floor (non-solid, walked over). Footprint u ±width/2, v 0 to depth;
    /// it takes no walking gap, so tables can stand right at its edge.
    @discardableResult
    static func danceFloor(_ p: Placer, width: Float = 4.0, depth: Float = 4.0, tintA a: UInt8 = neonPink, tintB b: UInt8 = neonBlue) -> Bool {
        let w = max(width, 1.6), d = max(depth, 1.6), h = w / 2
        guard p.reserve(-h, h, 0, d, gap: 0) else { return false }
        let n = min(max(Int((w / 0.9).rounded()), 2), 8), m = min(max(Int((d / 0.9).rounded()), 2), 8)
        let tw = w / Float(n), td = d / Float(m)
        for i in 0..<n {
            for j in 0..<m {
                let u0 = -h + Float(i) * tw, v0 = Float(j) * td
                p.lit(u0 + 0.01, u0 + tw - 0.01, v0 + 0.01, v0 + td - 0.01, 0, 0.03, tint: (i + j) % 2 == 0 ? a : b)
            }
        }
        return true
    }

    /// A string of bulbs across a gap, sagging 0.3 m: two poles (2.7 m) and a wire with warm lit bulbs. With `posts` false
    /// there are no poles (it hangs from walls already there) and nothing is reserved. Footprint u ±(length/2 + 0.1), v 0 to 0.2.
    @discardableResult
    static func stringLights(_ p: Placer, length: Float = 6.0, y: Float = 2.7, posts: Bool = true) -> Bool {
        let L = max(length, 2), h = L / 2
        if posts {
            guard p.fits(-h - 0.1, -h + 0.1, 0, 0.2), p.fits(h - 0.1, h + 0.1, 0, 0.2) else { return false }
            p.reserve(-h - 0.1, -h + 0.1, 0, 0.2, gap: 0.2)
            p.reserve(h - 0.1, h + 0.1, 0, 0.2, gap: 0.2)
            for s in [Float(-1), 1] { p.box(s * h - 0.04, s * h + 0.04, 0.06, 0.14, 0, y + 0.1, .metal, tint: black) }
        }
        let n = max(4, Int(L / 0.7))
        var prev = float3(-h, y, 0.1)
        for i in 1...n {
            let t = Float(i) / Float(n)
            let q = float3(-h + L * t, y - 0.3 * (1 - (2 * t - 1) * (2 * t - 1)), 0.1)
            p.beam(prev, q, radius: 0.008, .metal, tint: black)
            p.lit(q.x - 0.04, q.x + 0.04, 0.06, 0.14, q.y - 0.12, q.y - 0.04, tint: i % 3 == 0 ? neonOrange : neonYellow)
            prev = q
        }
        return true
    }

    /// A row of pendant lamps along u over a bar or a table, hung at `y` (underside) on cords up to `ceiling`. Non-solid, no
    /// footprint; always builds. `count` lamps `spacing` apart, centred on u = 0, at v = 0.
    @discardableResult
    static func pendantLamps(_ p: Placer, count: Int = 3, spacing: Float = 1.2, y: Float = 2.05, ceiling: Float = 3.0, tint t: UInt8 = neonYellow) -> Bool {
        let n = max(count, 1)
        for i in 0..<n {
            let u = (Float(i) - Float(n - 1) / 2) * spacing
            p.cyl(u, 0, 0.30, y, y + 0.18, .metal, tint: black, solid: false)
            p.lit(u - 0.07, u + 0.07, -0.07, 0.07, y - 0.03, y, tint: t)
            p.beam(float3(u, y + 0.18, 0), float3(u, max(ceiling, y + 0.3), 0), radius: 0.008, .metal, tint: black)
        }
        return true
    }
}


extension KitNightlife {
    /// A drink rail along a wall for rooms too small for a bar: a 0.38 m ledge at 1.07 m on brackets, a foot rail, and stools
    /// (0 to 6) facing the wall. Wall at v = 0; stools face -v. Footprint u ±length/2, v 0 to 0.95.
    @discardableResult
    static func drinkRail(_ p: Placer, length: Float = 2.4, stools: Int = 3, finish: Finish = .walnut, upholstery: Upholstery = .red) -> Bool {
        let h = max(length, 1.2) / 2
        guard p.reserve(-h, h, 0, 0.95) else { return false }
        p.fin(-h, h, 0, 0.05, 0.15, 1.6, finish.panel, solid: false)
        p.fin(-h, h, 0.0, 0.38, 1.04, 1.09, finish.top)
        let n = max(2, Int(2 * h / 1.0))
        for i in 0..<n {
            let u = -h + 0.12 + (2 * h - 0.24) * Float(i) / Float(n - 1)
            p.fin(u - 0.025, u + 0.025, 0.05, 0.30, 0.88, 1.04, finish.panel, solid: false)
        }
        p.beam(float3(-h + 0.1, 0.2, 0.52), float3(h - 0.1, 0.2, 0.52), radius: 0.025, .steel, tint: chrome)
        let k = min(max(stools, 0), 6)
        let sp = min(0.7, (2 * h - 0.3) / Float(max(k, 1)))
        for i in 0..<k {
            let u = (Float(i) - Float(k - 1) / 2) * sp
            stool(p.moved(u, 0.94).turned(2), back: false, upholstery)
        }
        return true
    }
}

// MARK: - room furnishers

/// A room seen from one wall: u along the wall (-W/2 to W/2 from its middle), v from the wall into the room (0 to D).
/// Indoors the wall is a long wall (or a short one), so W is the wall's length and D the room's depth from it.
fileprivate struct Frame {
    enum Side { case back, front, left, right }

    let ctx: DecorContext
    let base: Placer
    let W: Float
    let D: Float
    let ceil: Float
    let outdoor: Bool

    init(_ room: DecorRoom, _ ctx: DecorContext, wall w: DecorRoom.Wall) {
        self.ctx = ctx
        base = ctx.placer(room, wall: w, at: 0.5)
        W = room.wallLength(w)
        D = (w == .a0 || w == .a1) ? room.width : room.depth
        ceil = room.height - 0.05
        outdoor = false
    }

    /// Outdoors: the middle of the back edge of a W x D patch of ground, facing `turn`. Each piece stands on the ground
    /// under it (through `ctx.outdoors`).
    init(ctx: DecorContext, x: Float, z: Float, turn: Int, width: Float, depth: Float) {
        self.ctx = ctx
        base = ctx.outdoors(x, z, turn: turn)
        W = width
        D = depth
        ceil = 3.0
        outdoor = true
    }

    /// A flat patch placed from a placer already standing at the middle of its back edge (the gallery).
    init(ctx: DecorContext, base: Placer, width: Float, depth: Float) {
        self.ctx = ctx
        self.base = base
        W = width
        D = depth
        ceil = 3.0
        outdoor = false
    }

    /// Back wall a long wall of the room (whichever of the two `flip` picks).
    static func long(_ room: DecorRoom, _ ctx: DecorContext, flip: Bool) -> Frame {
        Frame(room, ctx, wall: room.width >= room.depth ? (flip ? .b1 : .b0) : (flip ? .a1 : .a0))
    }

    /// Back wall a short wall of the room.
    static func short(_ room: DecorRoom, _ ctx: DecorContext, flip: Bool) -> Frame {
        Frame(room, ctx, wall: room.width >= room.depth ? (flip ? .a1 : .a0) : (flip ? .b1 : .b0))
    }

    /// A placer at (u, v) turned `turn` quarters from facing into the room.
    func at(_ u: Float, _ v: Float, _ turn: Int = 0) -> Placer {
        if outdoor {
            let w = base.world(u, v)
            return ctx.outdoors(w.x, w.z, turn: base.facing + turn)
        }
        return base.moved(u, v).turned(turn)
    }

    func length(_ s: Side) -> Float { s == .back || s == .front ? W : D }

    /// A placer against a wall at `t` metres from its middle, facing into the room.
    func wall(_ s: Side, _ t: Float) -> Placer {
        switch s {
        case .back: return at(t, 0)
        case .front: return at(t, D, 2)
        case .left: return at(-W / 2, D / 2 + t, 3)
        case .right: return at(W / 2, D / 2 + t, 1)
        }
    }

    /// Placer against a wall at `v` metres from the back wall (for the side walls).
    func side(_ s: Side, v: Float) -> Placer { wall(s, v - D / 2) }
}

/// Places pieces one after another along a wall between s0 and s1, `pitch` wide each; a spot that is blocked slides on.
@discardableResult
fileprivate func run(_ f: Frame, _ side: Frame.Side, from s0: Float, to s1: Float, pitch: Float, limit: Int = 99, _ build: (Placer, Int) -> Bool) -> Int {
    var s = s0 + pitch / 2, n = 0
    while s <= s1 - pitch / 2 + 0.001 && n < limit {
        if build(f.wall(side, s), n) { n += 1; s += pitch + 0.1 } else { s += 0.25 }
    }
    return n
}

/// The first of some spots along a wall where `build` works.
@discardableResult
fileprivate func first(_ f: Frame, _ side: Frame.Side, _ spots: [Float], _ build: (Placer) -> Bool) -> Bool {
    for s in spots where build(f.wall(side, s)) { return true }
    return false
}

/// The first of some (u, v, turn) spots inside the room where `build` works.
@discardableResult
fileprivate func firstAt(_ f: Frame, _ spots: [(Float, Float, Int)], _ build: (Placer) -> Bool) -> Bool {
    for s in spots where build(f.at(s.0, s.1, s.2)) { return true }
    return false
}

extension KitNightlife {
    fileprivate static func pick<T>(_ ctx: DecorContext, _ a: [T]) -> T { a[ctx.rng.int(a.count)] }
    fileprivate static let signTints = [neonPink, neonYellow, neonBlue, neonOrange, neonMint, neonViolet]
    fileprivate static let signKinds: [NeonKind] = [.cocktail, .beer, .note, .open, .arrow]

    /// Neon and posters on the free stretches of the side walls.
    fileprivate static func dress(_ f: Frame, sides: [Frame.Side], neon: Int, posters: Int) {
        let ctx = f.ctx
        var n = neon, k = posters
        for s in sides {
            let len = f.length(s)
            guard len >= 3 else { continue }
            if n > 0 {
                let t = (ctx.rng.float() - 0.5) * len * 0.5
                neonSign(f.wall(s, t), kind: pick(ctx, signKinds), tint: pick(ctx, signTints), y: 1.55, size: 0.9)
                n -= 1
            }
            if k > 0 && len >= 4 {
                let t = (ctx.rng.float() - 0.5) * len * 0.5
                posterWall(f.wall(s, t), width: min(2.4, len * 0.4), height: 1.4, y: 1.0)
                k -= 1
            }
        }
    }

    // MARK: bar

    /// A bar or pub that fills any room from about 3 x 3 m: a back bar and counter with stools on one long wall (or a drink
    /// rail where it is too shallow), booths or banquettes on the other, pool table, high and barrel tables in the middle
    /// when there is room, a jukebox, dartboard, pinball and a keg rack at the ends, neon and posters, pendant lamps.
    /// The counter, booth backs and tables are cover; a lane at least 1 m wide is kept down the middle.
    static func furnishBar(_ room: DecorRoom, _ ctx: DecorContext) {
        room.record.use(room, .bar)
        let f = Frame.long(room, ctx, flip: ctx.rng.chance(0.5))
        let W = f.W, D = f.D
        let fin = pick(ctx, [Finish.walnut, .mahogany, .oak]), up = pick(ctx, [Upholstery.red, .black, .green, .blue])
        // The bar.
        var barDepth: Float = 0
        if D >= 4.6 && W >= 4.2 {
            let len = min(max(W * 0.55, 2.8), 6.0)
            let stools = D >= 5.2
            let opening = ctx.rng.chance(0.5) ? 1 : -1
            for s in [Float(0), -0.2 * W, 0.2 * W, -0.3 * W, 0.3 * W] {
                if bar(f.wall(.back, s), length: len, finish: fin, stools: stools, opening: opening, taps: true, upholstery: up) {
                    barDepth = stools ? 2.85 : 2.3
                    if f.ceil >= 2.6 { pendantLamps(f.at(s + (opening > 0 ? -0.45 : 0.45), 1.85), count: max(1, Int((len - 0.9) / 1.3)), y: min(2.05, f.ceil - 0.8), ceiling: f.ceil) }
                    break
                }
            }
        }
        if barDepth == 0 {
            let len = min(max(W * 0.5, 2.0), 4.0)
            for s in [Float(0), -0.25 * W, 0.25 * W] where drinkRail(f.wall(.back, s), length: len, stools: Int(len / 0.7), finish: fin, upholstery: up) {
                barDepth = 0.95
                break
            }
        }
        // Seating on the opposite wall.
        var seatDepth: Float = 0
        let free = D - barDepth
        if free >= 3.6 && W >= 4 {
            let bays = free >= 4.8 ? 2 : 1
            let n = run(f, .front, from: -W / 2 + 0.25, to: W / 2 - 0.25, pitch: 2.1, limit: 5) { p, _ in booth(p, bays: bays, finish: fin, upholstery: up) }
            if n > 0 { seatDepth = 0.12 + 0.85 * Float(bays) }
        }
        if seatDepth == 0 && free >= 2.2 {
            let n = run(f, .front, from: -W / 2 + 0.25, to: W / 2 - 0.25, pitch: 2.4, limit: 4) { p, _ in
                banquette(p, length: 2.4, finish: fin, upholstery: up)
            }
            if n > 0 { seatDepth = 0.56 }
        }
        // The middle: a pool table when it is deep and wide enough, then tables.
        let mid = D - barDepth - seatDepth
        let v0 = barDepth + (mid - 1.1) / 2
        if mid >= 4.2 && W >= 9 {
            let pv = barDepth + (mid - 1.5) / 2
            firstAt(f, [(-0.2 * W, pv, 0), (0.2 * W, pv, 0), (0, pv, 0), (-0.3 * W, pv, 0), (0.3 * W, pv, 0)]) {
                poolTable($0, felt: pick(ctx, [Felt.green, .green, .blue]), ceiling: f.ceil)
            }
        }
        if mid >= 3.2 {
            let n = Int((W - 2.0) / 2.6)
            let rowsV: [Float] = mid >= 7.0 ? [v0 - 1.6, v0 + 1.6] : [v0]
            for (r, rv) in rowsV.enumerated() {
                for i in 0..<max(n, 0) {
                    let p = f.at(-W / 2 + 1.0 + Float(i) * 2.6, rv)
                    if (i + r) % 3 == 2 { barrelTable(p, finish: .oak) } else { highTable(p, stools: 2, upholstery: up) }
                }
            }
        } else if mid >= 2.0 && W >= 5 {
            // Barrel tables to lean on, along the wall.
            run(f, .front, from: -W / 2 + 0.5, to: W / 2 - 0.5, pitch: 1.4, limit: 3) { p, _ in barrelTable(p, finish: .oak) }
        }
        // The ends of the room: jukebox, darts, pinball, kegs.
        if W >= 6 {
            first(f, .left, [-0.25 * D, 0.25 * D, 0, -0.35 * D, 0.35 * D]) { jukebox($0) }
            first(f, .right, [0.25 * D, -0.25 * D, 0, 0.35 * D]) { dartboard($0) }
            if W >= 8 && D >= 5 { first(f, .right, [-0.25 * D, 0.3 * D, -0.35 * D]) { pinball($0) } }
            if W >= 9 { first(f, .left, [0.3 * D, -0.3 * D]) { kegRack($0, cols: 2, tiers: 2) } }
        } else if W >= 4 {
            first(f, .left, [0, -0.25 * D, 0.25 * D]) { jukebox($0) }
        }
        dress(f, sides: [.left, .right, .front, .back], neon: 2, posters: 1)
    }

    // MARK: music venue

    /// A live-music room: a stage with a band's gear, truss lights, a back curtain and speakers at one end (a short wall when
    /// the room is long, a long wall otherwise), a mixing desk in the crowd, a bar at the far end or the side, high tables and
    /// barrel tables to the sides, a merch table. The middle stays open for the crowd. Rooms under about 5 x 5 m get a bar instead.
    static func furnishMusicVenue(_ room: DecorRoom, _ ctx: DecorContext) {
        room.record.use(room, .bar)
        let longRoom = max(room.width, room.depth) >= 1.7 * min(room.width, room.depth)
        let flip = ctx.rng.chance(0.5)
        // Stage on one wall, or the opposite one if a door is in the way.
        var found: (Frame, Float, Float, Int)?
        for attempt in 0..<2 where found == nil {
            let f = longRoom ? Frame.short(room, ctx, flip: flip != (attempt == 1)) : Frame.long(room, ctx, flip: flip != (attempt == 1))
            guard f.W >= 5, f.D >= 5.5 else { break }
            let sw = min(max(f.W * 0.6, 3.2), 8.0), sd = min(max(f.D * 0.3, 2.4), 4.2)
            let trussY = f.ceil >= 3.0 ? Float(2.7) : f.ceil - 0.2
            let st = ctx.rng.chance(0.5) ? 1 : -1
            for w in [sw, sw - 1.2, sw - 2.4, 3.0] where w >= 3.0 && found == nil {
                for s in [Float(0), -0.12 * f.W, 0.12 * f.W, -0.25 * f.W, 0.25 * f.W, -0.35 * f.W, 0.35 * f.W] where found == nil {
                    for steps in [st, -st, 0] where found == nil {
                        if stage(f.wall(.back, s), width: w, depth: sd, height: 0.8, steps: steps, trussY: trussY, curtain: true, band: true) { found = (f, sd, st > 0 ? Float(1) : -1, steps) }
                    }
                }
            }
        }
        guard let (f, sd, _, st) = found else { furnishBar(room, ctx); return }
        let SW = f.W, SD = f.D
        let aud = SD - sd
        // Mixing desk in the crowd, facing the stage.
        if aud >= 5 { firstAt(f, [(0, sd + aud * 0.6, 2), (0.2 * SW, sd + aud * 0.6, 2), (-0.2 * SW, sd + aud * 0.6, 2)]) { mixingDesk($0) } }
        // The bar: far wall when the room is deep, else a side wall, else a drink rail.
        let len = min(max(SW * 0.5, 2.8), 6.0)
        var barDone = false
        if aud >= 8 {
            barDone = first(f, .front, [0, -0.2 * SW, 0.2 * SW, -0.3 * SW, 0.3 * SW]) { bar($0, length: len, finish: .black, stools: true, opening: st == 0 ? 1 : st, taps: true, upholstery: .black) }
        }
        if !barDone && SW >= 10 && aud >= len + 2.5 {
            let v = sd + 1.6 + len / 2
            let sideSide: Frame.Side = ctx.rng.chance(0.5) ? .left : .right
            barDone = bar(f.side(sideSide, v: v), length: len, finish: .black, stools: true, opening: 1, taps: true, upholstery: .black)
        }
        if !barDone {
            for sd2 in [Frame.Side.front, .left, .right] where !barDone {
                barDone = first(f, sd2, [0, -0.2 * f.length(sd2), 0.2 * f.length(sd2)]) { drinkRail($0, length: min(3.5, f.length(sd2) * 0.4), stools: 4, finish: .black, upholstery: .black) }
            }
        }
        // Tables along the sides of the crowd area.
        let tv0 = sd + 1.5
        for sideSide in [Frame.Side.left, .right] where SW >= 8 {
            run(f, sideSide, from: tv0 - SD / 2, to: SD / 2 - 1.2, pitch: 1.9, limit: 4) { p, i in
                i % 2 == 0 ? barrelTable(p, finish: .black) : highTable(p, stools: 2, finish: .black, upholstery: .black)
            }
        }
        // Merch, posters, neon, a mirror ball over the crowd.
        if aud >= 6 { first(f, .front, [0.3 * SW, -0.3 * SW, 0, 0.4 * SW, -0.4 * SW]) { merchTable($0) } }
        // Big rooms: scattered barrel tables across the crowd area for cover, with lanes between.
        if aud >= 9 && SW >= 12 {
            var v = sd + 3.5
            var row = 0
            while v + 1.0 <= SD - 4.0 {
                var u = -SW / 2 + 4.0 + (row % 2 == 0 ? 0 : 2.4)
                while u <= SW / 2 - 4.0 {
                    barrelTable(f.at(u, v), finish: .black)
                    u += 4.8
                }
                v += 4.2
                row += 1
            }
        }
        if SW >= 7 { first(f, .left, [0.3 * SD, -0.3 * SD, 0]) { lightTower($0, height: min(2.4, f.ceil - 0.3)) } }
        if f.ceil >= 2.7 && aud >= 5 { discoBall(f.at(0, sd + aud * 0.45), y: f.ceil - 0.6, ceiling: f.ceil, size: 0.4) }
        dress(f, sides: [.left, .right, .front], neon: 2, posters: 2)
    }

    // MARK: dance club

    /// A dance club: a DJ booth with speaker towers and light towers at one end, a lit checker dance floor in front of it, a
    /// mirror ball, a bar (far wall, side wall or drink rail), banquettes with cocktail tables or booths along the sides, a
    /// velvet-rope stretch, neon. Works from about 6 x 5 m; smaller rooms get a lounge.
    static func furnishDanceClub(_ room: DecorRoom, _ ctx: DecorContext) {
        room.record.use(room, .bar)
        let longRoom = max(room.width, room.depth) >= 1.6 * min(room.width, room.depth)
        let flip = ctx.rng.chance(0.5)
        let a = pick(ctx, [neonPink, neonViolet, neonOrange]), b = pick(ctx, [neonBlue, neonMint, neonCyan])
        var found: (Frame, Float, Float)?
        for attempt in 0..<2 where found == nil {
            let f = longRoom ? Frame.short(room, ctx, flip: flip != (attempt == 1)) : Frame.long(room, ctx, flip: flip != (attempt == 1))
            guard f.W >= 6, f.D >= 5.5 else { break }
            let dw = min(max(f.W * 0.35, 2.6), 4.0)
            for s in [Float(0), -0.1 * f.W, 0.1 * f.W, -0.25 * f.W, 0.25 * f.W, -0.35 * f.W, 0.35 * f.W] where found == nil {
                if djBooth(f.wall(.back, s), width: dw, tintA: a, tintB: b) { found = (f, dw, s) }
            }
        }
        guard let (f, dw, djS) = found else { furnishLounge(room, ctx); return }
        let SW = f.W, SD = f.D
        let djDepth: Float = 1.65
        // Speaker towers and light towers either side of the booth.
        for k in [Float(-1), 1] {
            let off = k * (dw / 2 + 1.5) + djS
            speakerStack(f.wall(.back, off), tiers: 3)
            lightTower(f.at(off + k * 1.0, 1.0), height: min(2.4, f.ceil - 0.3))
        }
        // The floor: as deep as the door keep-clear and the rest allow (tries shorter and narrower).
        let barRoom: Float = SD >= 11 ? 3.6 : 0
        let wide = SW >= 11
        let fd0 = min(SD - djDepth - 0.7 - barRoom - 0.5, 7.0)
        let fw0 = min(SW - 2 * (wide ? 2.6 : 1.2), 8.0)
        var floorEnd = djDepth
        var fd = fd0
        search: while fd >= 2.4 {
            var fw = fw0
            while fw >= 2.4 {
                if danceFloor(f.at(djS, djDepth + 0.6), width: fw, depth: fd, tintA: a, tintB: b) {
                    floorEnd = djDepth + 0.6 + fd
                    if f.ceil >= 2.7 { discoBall(f.at(djS, djDepth + 0.6 + fd / 2), y: f.ceil - 0.6, ceiling: f.ceil, size: 0.5) }
                    break search
                }
                fw -= 1.0
            }
            fd -= 0.6
        }
        // The bar.
        var barDone = false
        if SD >= 11 {
            barDone = first(f, .front, [0, -0.2 * SW, 0.2 * SW]) { bar($0, length: min(SW * 0.5, 6), finish: .black, stools: true, opening: 1, taps: true, upholstery: .black) }
        }
        if !barDone && SW >= 12 && SD - floorEnd >= 3 {
            barDone = bar(f.side(.right, v: min(SD - 3, floorEnd + 2.4)), length: min(SD * 0.4, 5.0), finish: .black, stools: true, opening: 1, taps: true, upholstery: .black)
        }
        if !barDone { first(f, .front, [0, -0.25 * SW, 0.25 * SW]) { drinkRail($0, length: min(SW * 0.4, 4.0), stools: 5, finish: .black, upholstery: .black) } }
        // Lounge along the sides.
        let up = pick(ctx, [Upholstery.black, .red, .blue])
        for side in [Frame.Side.left, .right] {
            let from = (djDepth + 1.0) - SD / 2, to = SD / 2 - 0.6
            run(f, side, from: from, to: to, pitch: 2.4, limit: 4) { p, _ in
                guard banquette(p, length: 2.2, finish: .black, upholstery: up) else { return false }
                if wide { cocktailTable(p.moved(0, 1.05), poufs: 2, upholstery: up) }
                return true
            }
        }
        if SW >= 8 { first(f, .front, [-0.4 * SW, 0.4 * SW, 0]) { velvetRope($0, length: 2.4) } }
        dress(f, sides: [.left, .right, .front], neon: 3, posters: 1)
    }

    // MARK: pool hall

    /// A pool hall and game room: rows of pool tables with their lamps (cue room kept round each), shuffleboard and
    /// foosball, a dartboard, pinball and arcade cabinets along one wall, a drink rail or bar at one end, banquettes and
    /// jukebox. Pool tables are waist-high cover; the lanes between rows are kept at 1.2 m or more.
    static func furnishPoolHall(_ room: DecorRoom, _ ctx: DecorContext) {
        room.record.use(room, .bar)
        let f = Frame.long(room, ctx, flip: ctx.rng.chance(0.5))
        let W = f.W, D = f.D
        let fin = pick(ctx, [Finish.walnut, .oak, .black]), up = pick(ctx, [Upholstery.red, .green, .black])
        // Machines along the back wall.
        var backDepth: Float = 0
        if D >= 5 && W >= 5 {
            let n = run(f, .back, from: -W / 2 + 0.3, to: W / 2 - 0.3, pitch: 0.95, limit: 6) { p, i in
                let r = ctx.rng.int(3)
                return r == 0 ? arcadeCabinet(p, tint: pick(ctx, [neonCyan, neonPink, neonYellow])) : (r == 1 ? pinball(p, tint: pick(ctx, signTints)) : arcadeCabinet(p, tint: neonMint))
            }
            if n > 0 { backDepth = 1.4 }
        }
        // Pool tables in rows between: 3.8 m across, 3.1 m deep each (1.2 m of cue room round the tables).
        var placed = 0
        if D >= 4.2 && W >= 4.4 {
            let cols = max(1, Int((W - 1.0) / 3.8))
            var v = backDepth + 1.2
            while v + 1.5 + 1.2 <= D {
                for c in 0..<cols {
                    let u = (Float(c) - Float(cols - 1) / 2) * 3.8
                    if poolTable(f.at(u, v), felt: pick(ctx, [Felt.green, .green, .blue, .red]), ceiling: f.ceil, finish: fin) { placed += 1 }
                }
                v += 3.1
            }
        }
        // The front wall: a bar or rail in the middle, shuffleboard, foosball, banquettes.
        let free = D - backDepth
        var frontDone = false
        if D >= 8 && W >= 8 { frontDone = first(f, .front, [0, -0.25 * W, 0.25 * W]) { bar($0, length: min(W * 0.4, 5), finish: fin, stools: true, opening: 1, taps: true, upholstery: up) } }
        if !frontDone && W >= 7 { frontDone = first(f, .front, [0.3 * W, -0.3 * W, 0]) { shuffleboard($0, finish: .oak) } }
        if free >= 4 { run(f, .front, from: -W / 2 + 0.3, to: W / 2 - 0.3, pitch: 1.6, limit: 3) { p, _ in foosball(p) } }
        run(f, .front, from: -W / 2 + 0.3, to: W / 2 - 0.3, pitch: 2.4, limit: 3) { p, _ in banquette(p, length: 2.4, finish: fin, upholstery: up) }
        if placed == 0 { first(f, .right, [0, -0.25 * D, 0.25 * D]) { drinkRail($0, length: min(D * 0.5, 3.0), stools: 3, finish: fin, upholstery: up) } }
        // The ends.
        first(f, .left, [0, 0.25 * D, -0.25 * D, 0.35 * D]) { dartboard($0) }
        first(f, .right, [0.25 * D, -0.25 * D, 0, 0.35 * D]) { jukebox($0) }
        first(f, .left, [-0.3 * D, 0.3 * D]) { cueRack($0) }
        dress(f, sides: [.left, .right, .front], neon: 2, posters: 1)
    }

    // MARK: taproom

    /// A taproom or beer hall: a tap bar with a keg rack on one wall, rows of communal long tables with benches, barrel
    /// tables along the walls, pendant lamps over the bar, strings of bulbs across, neon beer signs. Cover is the bar, the
    /// kegs and the barrel tables; table rows keep 1.2 m lanes. Works from about 4 x 4 m.
    static func furnishTaproom(_ room: DecorRoom, _ ctx: DecorContext) {
        room.record.use(room, .bar)
        let f = Frame.long(room, ctx, flip: ctx.rng.chance(0.5))
        let W = f.W, D = f.D
        var barDepth: Float = 0
        if D >= 4.4 && W >= 4.4 {
            let len = min(max(W * 0.5, 2.8), 6.0)
            for s in [Float(0), -0.2 * W, 0.2 * W, -0.3 * W, 0.3 * W] where bar(f.wall(.back, s), length: len, finish: .oak, stools: D >= 5.4, opening: s > 0 ? -1 : 1, taps: true, upholstery: .tan) {
                barDepth = D >= 5.4 ? 2.85 : 2.3
                if f.ceil >= 2.6 { pendantLamps(f.at(s + (s > 0 ? 0.45 : -0.45), 1.85), count: max(1, Int((len - 0.9) / 1.3)), y: min(2.05, f.ceil - 0.8), ceiling: f.ceil) }
                // Kegs beside the bar on the same wall.
                for k in [Float(-1), 1] { kegRack(f.wall(.back, s + k * (len / 2 + 0.9)), cols: 2, tiers: 2) }
                break
            }
        }
        if barDepth == 0 { first(f, .back, [0, -0.25 * W, 0.25 * W]) { kegRack($0, cols: min(3, max(1, Int(W / 2))), tiers: 2) } ; barDepth = 0.6 }
        // Long tables in rows.
        let usable = D - barDepth
        if usable >= 3.4 {
            let rows = Int((usable - 0.3) / 2.9)
            let len = W >= 9 ? Float(3.0) : 2.4
            let cols = max(1, Int((W - 1.0) / (len + 1.0)))
            for r in 0..<max(rows, 1) {
                let v = barDepth + 0.9 + Float(r) * 2.9
                guard v + 1.75 + 0.6 <= D else { continue }
                for c in 0..<cols { longTable(f.at((Float(c) - Float(cols - 1) / 2) * (len + 1.0), v), length: len, finish: .oak) }
            }
        } else if usable >= 1.4 {
            run(f, .front, from: -W / 2 + 0.3, to: W / 2 - 0.3, pitch: 1.4, limit: 5) { p, _ in barrelTable(p, finish: .oak) }
        }
        run(f, .left, from: -D / 2 + 0.6, to: D / 2 - 0.6, pitch: 1.2, limit: 3) { p, _ in barrelTable(p, finish: .oak) }
        run(f, .right, from: -D / 2 + 0.6, to: D / 2 - 0.6, pitch: 1.2, limit: 3) { p, _ in barrelTable(p, finish: .oak) }
        if f.ceil >= 2.7 && W >= 6 && D >= 5 {
            stringLights(f.at(0, D * 0.55), length: W - 0.8, y: f.ceil - 0.25, posts: false)
        }
        dress(f, sides: [.left, .right, .front], neon: 2, posters: 1)
    }

    // MARK: lounge

    /// A cocktail lounge: a small bar or island bar, banquettes along the walls with cocktail tables and poufs in front,
    /// high tables, a few booths, pendants, string-light glow and neon. Works from about 3 x 3 m.
    static func furnishLounge(_ room: DecorRoom, _ ctx: DecorContext) {
        room.record.use(room, .bar)
        let f = Frame.long(room, ctx, flip: ctx.rng.chance(0.5))
        let W = f.W, D = f.D
        let up = pick(ctx, [Upholstery.green, .blue, .red, .black]), fin = pick(ctx, [Finish.black, .mahogany, .walnut])
        var used: Float = 0
        if D >= 8 && W >= 9 {
            // An island bar in the middle, banquettes round the edge.
            if firstAt(f, [(0, D * 0.42, 0), (-0.2 * W, D * 0.42, 0), (0.2 * W, D * 0.42, 0)], { barIsland($0, length: min(W * 0.35, 5), finish: fin, upholstery: up) }) { used = 0 }
        } else if D >= 4.6 && W >= 4.2 {
            let len = min(max(W * 0.5, 2.8), 5.0)
            for s in [Float(0), -0.2 * W, 0.2 * W] where bar(f.wall(.back, s), length: len, finish: fin, stools: D >= 5.2, opening: 1, taps: false, upholstery: up) {
                used = D >= 5.2 ? 2.85 : 2.3
                if f.ceil >= 2.6 { pendantLamps(f.at(s - 0.45, 1.85), count: max(1, Int((len - 0.9) / 1.3)), y: min(2.05, f.ceil - 0.8), ceiling: f.ceil, tint: neonPink) }
                break
            }
        } else {
            first(f, .back, [0, -0.25 * W, 0.25 * W]) { drinkRail($0, length: min(W * 0.6, 3.0), stools: 3, finish: fin, upholstery: up) }
            used = 0.95
        }
        // Banquettes with tables in front of them along the front wall and the sides.
        let free = D - used
        if free >= 2.4 {
            run(f, .front, from: -W / 2 + 0.3, to: W / 2 - 0.3, pitch: 2.6, limit: 4) { p, _ in
                guard banquette(p, length: 2.4, finish: fin, upholstery: up) else { return false }
                if free >= 3.4 { cocktailTable(p.moved(0, 1.05), poufs: 2, upholstery: up, finish: .black) }
                return true
            }
        }
        if W >= 6 && D >= 4 {
            run(f, .left, from: used - D / 2 + 0.3, to: D / 2 - 0.5, pitch: 2.4, limit: 3) { p, _ in
                guard banquette(p, length: 2.2, finish: fin, upholstery: up) else { return false }
                if W >= 9 { cocktailTable(p.moved(0, 1.05), poufs: 2, upholstery: up, finish: .black) }
                return true
            }
            run(f, .right, from: used - D / 2 + 0.3, to: D / 2 - 0.5, pitch: 2.4, limit: 3) { p, i in
                i % 2 == 0 ? booth(p, bays: 1, finish: fin, upholstery: up) : highTable(p, stools: 2, finish: .black, upholstery: up)
            }
        }
        // Middle: a few high tables.
        let mid = free - (free >= 2.4 ? 1.0 : 0)
        if mid >= 3.2 && W >= 6 {
            for i in 0..<max(0, Int((W - 3.0) / 3.0)) {
                highTable(f.at(-W / 2 + 2.0 + Float(i) * 3.0, used + (mid - 1.1) / 2), stools: 2, finish: .black, upholstery: up)
            }
        }
        if W >= 5 { first(f, .left, [0.3 * D, -0.3 * D]) { jukebox($0, tint: neonPink) } }
        dress(f, sides: [.left, .right, .front], neon: 2, posters: 0)
    }

    // MARK: back room

    /// A storeroom or green room, any size from 2.5 x 2.5 m: keg racks and loose kegs, crate stacks, a merch table or a
    /// banquette with a cocktail table, amp cases and speaker stacks along the walls. Everything hugs the walls; the middle
    /// stays clear for walking. Racks, kegs and speaker stacks are cover.
    static func furnishBackroom(_ room: DecorRoom, _ ctx: DecorContext) {
        room.record.use(room, .warehouse)
        let f = Frame.long(room, ctx, flip: ctx.rng.chance(0.5))
        let W = f.W, D = f.D
        let green = ctx.rng.chance(0.4)
        // Back wall: kegs (or amps in a green room).
        if green {
            run(f, .back, from: -W / 2 + 0.2, to: W / 2 - 0.2, pitch: 1.0, limit: 3) { p, i in i == 1 ? speakerStack(p, tiers: 2) : ampStack(p) }
        } else {
            run(f, .back, from: -W / 2 + 0.2, to: W / 2 - 0.2, pitch: 1.6, limit: 4) { p, _ in kegRack(p, cols: W >= 6 ? 3 : 2, tiers: 2) }
        }
        // Side walls: crates and loose kegs, or a banquette and table.
        for side in [Frame.Side.left, .right] {
            if green && side == .left && D >= 3.4 {
                first(f, side, [0, -0.2 * D, 0.2 * D]) { banquette($0, length: min(2.2, D - 1.0), upholstery: .black) }
            } else {
                run(f, side, from: -D / 2 + 0.2, to: D / 2 - 0.2, pitch: 0.95, limit: 3) { p, i in
                    i == 1 ? keg(p, band: pick(ctx, [neonOrange, neonBlue, neonYellow])) : bottleCrates(p)
                }
            }
        }
        // Front wall: more of the same, a merch table in a bigger room.
        if W >= 5 && D >= 4.5 { first(f, .front, [0, -0.25 * W, 0.25 * W]) { merchTable($0) } }
        run(f, .front, from: -W / 2 + 0.2, to: W / 2 - 0.2, pitch: 1.0, limit: 4) { p, i in
            i % 2 == 0 ? bottleCrates(p) : keg(p, band: neonMint)
        }
        if W >= 6 && D >= 5 && green { first(f, .back, [0.3 * W, -0.3 * W]) { micStand($0) } }
    }
}

// MARK: - outdoor arrangements

extension KitNightlife {
    /// A beer garden or patio bar on open ground. (x, z) is the middle of the patio's back edge, `turn` the way it faces
    /// (the patio runs `depth` metres that way); `width` runs across. Barrel and high tables, a few long tables, kegs, string
    /// lights between poles, a drink rail along the back and a neon sign. Returns how many pieces were placed.
    @discardableResult
    static func furnishBeerGarden(_ ctx: DecorContext, x: Float, z: Float, turn: Int, width: Float, depth: Float) -> Int {
        beerGarden(Frame(ctx: ctx, x: x, z: z, turn: turn, width: width, depth: depth))
    }

    @discardableResult
    fileprivate static func beerGarden(_ f: Frame) -> Int {
        let width = f.W, depth = f.D
        var n = 0
        func count(_ ok: Bool) { if ok { n += 1 } }
        let W = width, D = depth
        count(first(f, .back, [0, -0.25 * W, 0.25 * W]) { drinkRail($0, length: min(W * 0.4, 3.5), stools: 4, finish: .oak, upholstery: .tan) })
        if D >= 4 {
            let rows = max(1, Int((D - 1.2) / 2.8))
            for r in 0..<rows {
                let v = 1.4 + Float(r) * 2.8
                let cols = max(1, Int((W - 0.8) / 2.8))
                for c in 0..<cols {
                    let u = (Float(c) - Float(cols - 1) / 2) * 2.8
                    if (r + c) % 3 == 0 { count(longTable(f.at(u, v), length: 2.2, finish: .oak)) }
                    else if (r + c) % 3 == 1 { count(highTable(f.at(u, v), stools: 2, finish: .oak, upholstery: .tan)) }
                    else { count(barrelTable(f.at(u, v + 0.3), finish: .oak)) }
                }
            }
        }
        run(f, .front, from: -W / 2 + 0.5, to: W / 2 - 0.5, pitch: 1.3, limit: 3) { p, i in
            let ok = i == 1 ? kegRack(p, cols: 2, tiers: 1) : keg(p, band: neonOrange)
            if ok { n += 1 }
            return ok
        }
        if W >= 5 { count(stringLights(f.at(0, D * 0.5), length: W - 0.6, y: 2.7, posts: true)) }
        return n
    }

    /// A queue and door for a venue, on the pavement: a door podium with lit board, a velvet-rope line running out from it, and a
    /// neon sign above on the wall behind. (x, z) is the spot against the wall, `turn` the way it faces (out onto the pavement).
    /// Returns how many pieces were placed.
    @discardableResult
    static func furnishDoorQueue(_ ctx: DecorContext, x: Float, z: Float, turn: Int, length: Float = 5.0) -> Int {
        doorQueue(Frame(ctx: ctx, x: x, z: z, turn: turn, width: length, depth: 3), length: length)
    }

    @discardableResult
    fileprivate static func doorQueue(_ f: Frame, length: Float) -> Int {
        var n = 0
        if doorPodium(f.at(-length / 2 - 0.8, 0)) { n += 1 }
        if velvetRope(f.at(0, 1.4), length: length) { n += 1 }
        return n
    }
}

// MARK: - showcase

extension KitNightlife {
    static func showcase(_ g: DecorGallery) {
        func s(_ n: String, _ w: Float, _ d: Float) -> Placer { g.slot(n, width: w, depth: d, indoor: true) }
        bar(s("bar", 5, 3.2), length: 4.0)
        barIsland(s("barIsland", 4.2, 3.2))
        barCounter(s("barCounter", 3.6, 1.4), taps: true)
        backBar(s("backBar", 3.6, 1.0))
        drinkRail(s("drinkRail", 3.2, 1.2), length: 2.8, stools: 4)
        barStool(s("barStool", 1.0, 0.8), back: true)
        barStools(s("barStools", 3.2, 1.0), count: 4, back: true)
        booth(s("booth", 2.6, 2.2))
        banquette(s("banquette", 3, 1.2))
        cocktailTable(s("cocktailTable", 2.2, 1.6), poufs: 3)
        highTable(s("highTable", 2.2, 2.0), stools: 4)
        barrelTable(s("barrelTable", 1.8, 1.2))
        longTable(s("longTable", 3.2, 2.2))
        stage(s("stage", 8, 4.2), band: true)
        speakerStack(s("speakerStack", 1.4, 1.0), tiers: 3)
        monitorWedge(s("monitorWedge", 1.2, 0.8))
        ampStack(s("ampStack", 1.2, 0.8))
        drumKit(s("drumKit", 2.4, 1.8))
        micStand(s("micStand", 1, 0.8))
        mixingDesk(s("mixingDesk", 2, 1.2))
        djBooth(s("djBooth", 3.4, 2.0))
        poolTable(s("poolTable", 3.4, 2.0))
        cueRack(s("cueRack", 1.4, 0.8))
        dartboard(s("dartboard", 1.6, 2.6))
        jukebox(s("jukebox", 1.4, 1.0))
        arcadeCabinet(s("arcadeCabinet", 1.2, 1.2))
        pinball(s("pinball", 1.2, 1.8))
        shuffleboard(s("shuffleboard", 4.8, 1.2))
        foosball(s("foosball", 1.8, 1.2))
        let kinds: [NeonKind] = [.cocktail, .beer, .note, .open, .arrow]
        let ns = s("neonSign", 7, 1.0)
        for (i, k) in kinds.enumerated() { neonSign(ns.moved(-3 + Float(i) * 1.5, 0), kind: k, tint: signTints[i], y: 1.2, size: 1.2) }
        posterWall(s("posterWall", 3, 1.0), width: 2.6)
        velvetRope(s("velvetRope", 3.8, 1.0))
        doorPodium(s("doorPodium", 2.2, 1.2))
        merchTable(s("merchTable", 2.4, 1.4))
        keg(s("keg", 1, 0.8))
        kegRack(s("kegRack", 2.6, 1.0))
        bottleCrates(s("bottleCrates", 1.4, 0.8))
        let ds = s("discoBall+lightTower", 4, 2.0)
        discoBall(ds.moved(-1.2, 1), y: 2.4)
        lightTower(ds.moved(1.2, 0.4))
        danceFloor(s("danceFloor", 4, 4))
        stringLights(s("stringLights", 7, 1.0), length: 6)
        pendantLamps(s("pendantLamps", 4, 1.2), count: 3)

        let ctx = g.context
        let sizes: [(String, Float, Float)] = [("small", 9, 7), ("large", 18, 12)]
        for (label, w, d) in sizes {
            let big = label == "large"
            let r1 = g.room("furnishBar \(label)", width: w, depth: d); furnishBar(r1, ctx)
            let r2 = g.room("furnishMusicVenue \(label)", width: w + (big ? 6 : 1), depth: d + 1); furnishMusicVenue(r2, ctx)
            let r3 = g.room("furnishDanceClub \(label)", width: w + 2, depth: d + 2); furnishDanceClub(r3, ctx)
            let r4 = g.room("furnishPoolHall \(label)", width: w, depth: d); furnishPoolHall(r4, ctx)
            let r5 = g.room("furnishTaproom \(label)", width: w, depth: d); furnishTaproom(r5, ctx)
            let r6 = g.room("furnishLounge \(label)", width: w, depth: d); furnishLounge(r6, ctx)
        }
        let r7 = g.room("furnishBackroom small", width: 6, depth: 4.5); furnishBackroom(r7, ctx)
        let r8 = g.room("furnishBackroom large", width: 10, depth: 7); furnishBackroom(r8, ctx)
        // The outdoor arrangements stand on the platform through a flat frame (the real ones follow the ground).
        beerGarden(Frame(ctx: ctx, base: g.slot("furnishBeerGarden", width: 14, depth: 9, indoor: false), width: 14, depth: 9))
        doorQueue(Frame(ctx: ctx, base: g.slot("furnishDoorQueue", width: 9, depth: 4, indoor: false), width: 5, depth: 3), length: 5)
    }
}
