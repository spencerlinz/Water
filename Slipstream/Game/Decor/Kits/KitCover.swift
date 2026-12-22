import Foundation
import simd

/// Kit: cover. Cover for fights: sandbag walls, jersey barriers, construction sites with scaffolding, dumpsters, shipping
/// containers, crate stacks, low walls, wrecks.
/// Catalog page: `Docs/decor/kit-cover.md`.
///
/// Conventions: every piece is `static func piece(_ p: Placer, ...options, gap: Float = 0.45) -> Bool`. It reserves its own
/// footprint (plus `gap` of walking room, raise it where lanes matter) and builds only if it fits. The back of a piece is
/// at v = 0 and it faces +v, centred on u = 0, unless the catalog says otherwise. Outdoors, boxes are sunk 0.45 m into the
/// ground so nothing floats on a slope.
enum KitCover: DecorKit {
    static let name = "cover"

    // MARK: palette

    /// Tints used by the kit (indices into `CityTint.palette`), handy for sections that want to match.
    enum Paint {
        static let limestone: UInt8 = 4, sand: UInt8 = 12, dryGrass: UInt8 = 3, olive: UInt8 = 9, grey: UInt8 = 6, light: UInt8 = 7
        static let orange: UInt8 = 42, tar: UInt8 = 11, yellow: UInt8 = 33, blue: UInt8 = 54, paleBlue: UInt8 = 34
        static let darkGlass: UInt8 = 52, mud: UInt8 = 13
    }

    /// Paint jobs for containers, dumpsters and the like.
    enum Colour: CaseIterable {
        case rust, blue, green, orange, grey, yellow, white

        var look: (mat: CityMat, tint: UInt8) {
            switch self {
            case .rust: return (.wagon, 0)
            case .blue: return (.white, Paint.blue)
            case .green: return (.white, Paint.olive)
            case .orange: return (.white, Paint.orange)
            case .grey: return (.white, Paint.grey)
            case .yellow: return (.white, Paint.yellow)
            case .white: return (.white, 0)
            }
        }

        /// Its paint, for a model of it.
        var paint: float3 {
            let index: [Colour: Int] = [.rust: 11, .blue: 6, .green: 7, .orange: 10, .grey: 2, .yellow: 9, .white: 1]
            return CityProp.paints[(index[self] ?? 1) - 1]
        }
    }

    /// How far below the ground outdoor boxes start.
    private static let sink: Float = 0.45
    /// Where a piece's lowest box starts: sunk into the ground outdoors, but on a floor, roof or deck from its surface
    /// (sunk there, it would show through the ceiling below).
    private static func base(_ p: Placer) -> Float {
        if p.interior { return 0 }
        if let a = p.area, !(a is DecorSpace) { return 0 }
        return -sink
    }

    // MARK: helpers

    /// A box standing on the floor or ground: indoors from y = 0, outdoors sunk into the ground (so it never floats on a slope).
    private static func gb(_ p: Placer, _ u0: Float, _ u1: Float, _ v0: Float, _ v1: Float, _ y1: Float, _ mat: CityMat, _ tint: UInt8 = 0,
                           solid: Bool = true, shape: CityShape = .box) {
        if p.interior {
            p.box(u0, u1, v0, v1, 0, y1, mat, tint: tint, solid: solid, shape: shape)
        } else {
            p.box(u0, u1, v0, v1, base(p), y1, mat, tint: tint, solid: solid, flags: p.defaultFlags | CityBox.noBottom, shape: shape)
        }
    }

    /// An invisible collision box (stands in for a stack of visual boxes).
    private static func core(_ p: Placer, _ u0: Float, _ u1: Float, _ v0: Float, _ v1: Float, _ y1: Float) {
        p.box(u0, u1, v0, v1, base(p), y1, .concrete, flags: CityBox.solid | CityBox.hidden)
    }

    private static func rng(_ variant: Int, _ salt: UInt64 = 0) -> SplitMix {
        SplitMix(UInt64(truncatingIfNeeded: variant) &* 0x9E37_79B9 &+ salt &* 7919 &+ 0xC0FE)
    }

    // MARK: sandbags

    /// A run of sandbag courses between a0 and a1 along u (or v), centred on c across, tapering to the top.
    private static func bagRun(_ p: Placer, _ a0: Float, _ a1: Float, c: Float, alongU: Bool, height: Float, variant: Int, thick: Float = 0.6) {
        let courses = max(2, Int((height / 0.18).rounded()))
        let ch = height / Float(courses)
        let pal: [[UInt8]] = [[Paint.sand, Paint.mud], [Paint.olive, Paint.sand], [Paint.grey, Paint.light]]
        let t = pal[abs(variant) % 3]
        let ch2 = thick * 0.42
        if alongU { core(p, a0, a1, c - ch2, c + ch2, height) } else { core(p, c - ch2, c + ch2, a0, a1, height) }
        for i in 0..<courses {
            let f = Float(i) / Float(courses - 1)
            let hh = thick * 0.5 * (1 - 0.30 * f)
            let y0 = i == 0 ? base(p) : Float(i) * ch
            let y1 = Float(i + 1) * ch
            var a = a0
            var seg: Float = i % 2 == 0 ? 1.1 : 0.55
            var k = i
            while a < a1 - 0.01 {
                var e = min(a1, a + seg)
                if a1 - e < 0.3 { e = a1 }
                // Close up two bags deep, one or two long.
                let long = e - a > 0.8, m = (a + e) / 2, half = p.moved(alongU ? m : c, alongU ? c : m, y: y1).look() < 0.5 ? 2 : 0
                let look = Dressing(long ? "dr_bags" : "dr_bags_half", alongU ? m : c, alongU ? c : m, y: Float(i) * ch, turn: (alongU ? 0 : 1) + half,
                                    scale: float3((e - a) / (long ? 1.1 : 0.55), ch / 0.18, hh / 0.3))
                p.dressed(look) {
                    if alongU { p.box(a, e, c - hh, c + hh, y0, y1, .linen, tint: t[k % 2], solid: false) }
                    else { p.box(c - hh, c + hh, a, e, y0, y1, .linen, tint: t[k % 2], solid: false) }
                }
                a = e
                seg = 1.1
                k += 1
            }
        }
    }

    /// A wall of stacked sandbags. Cover: low (0.5) to chest high (1.1) to tall (1.5).
    @discardableResult
    static func sandbagWall(_ p: Placer, length: Float = 3.0, height: Float = 1.1, variant: Int = 0, gap: Float = 0.45) -> Bool {
        let hw = max(length, 1.0) / 2
        guard p.reserve(-hw, hw, 0, 0.62, gap: gap) else { return false }
        bagRun(p, -hw, hw, c: 0.31, alongU: true, height: max(0.34, height), variant: variant)
        return true
    }

    /// A U-shaped sandbag nest open toward +v, with ammo boxes inside: room for two or three people.
    @discardableResult
    static func sandbagNest(_ p: Placer, width: Float = 3.4, depth: Float = 2.4, height: Float = 1.15, variant: Int = 0, gap: Float = 0.45) -> Bool {
        let w = max(width, 2.2), d = max(depth, 1.6), hw = w / 2
        guard p.reserve(-hw, hw, 0, d, gap: gap) else { return false }
        let h = max(0.5, height)
        bagRun(p, -hw, hw, c: 0.31, alongU: true, height: h, variant: variant)
        bagRun(p, 0.62, d, c: -hw + 0.31, alongU: false, height: h, variant: variant + 1)
        bagRun(p, 0.62, d, c: hw - 0.31, alongU: false, height: h, variant: variant + 2)
        p.prop("ammo_box", -0.4, 0.95, y: 0, yaw: 0.3)
        p.prop("ammo_box", 0.3, 0.9, y: 0, yaw: -0.2)
        return true
    }

    /// A few loose sandbags piled low: a knee-high step of cover, or the end of a wall.
    @discardableResult
    static func sandbagPile(_ p: Placer, variant: Int = 0, gap: Float = 0.45) -> Bool {
        guard p.reserve(-0.8, 0.8, 0, 0.9, gap: gap) else { return false }
        var r = rng(variant, 3)
        let t: [UInt8] = [Paint.sand, Paint.dryGrass]
        core(p, -0.7, 0.7, 0.1, 0.8, 0.5)
        for i in 0..<5 {
            let u = -0.55 + Float(i) * 0.28 + r.range(-0.04, 0.04)
            p.dressed(Dressing("dr_sandbag", u, 0.41, scale: float3(0.95, 1.08, 1.05), yaw: (p.look(Float(i)) - 0.5) * 0.25)) {
                p.box(u - 0.28, u + 0.28, 0.1 + r.range(0, 0.04), 0.7, base(p), 0.2, .linen, tint: t[i % 2], solid: false)
            }
        }
        for i in 0..<3 {
            let u = -0.4 + Float(i) * 0.4 + r.range(-0.05, 0.05)
            p.dressed(Dressing("dr_sandbag", u, 0.40, y: 0.2, turn: 1, scale: float3(1.3, 1, 0.98), yaw: (p.look(Float(i) + 7) - 0.5) * 0.2)) {
                p.box(u - 0.27, u + 0.27, 0.18, 0.62, 0.2, 0.38, .linen, tint: t[(i + 1) % 2], solid: false)
            }
        }
        p.dressed(Dressing("dr_sandbag", 0, 0.40, y: 0.375, turn: 1, scale: float3(1, 0.8, 1.05), yaw: 0.1)) {
            p.box(-0.3, 0.3, 0.25, 0.55, 0.38, 0.5, .linen, tint: t[0], solid: false)
        }
        return true
    }

    // MARK: concrete barriers

    private static func jerseyBody(_ p: Placer, _ a: Float, _ b: Float, v0: Float, tall: Bool, tint: UInt8) {
        if let size = PropCatalog.size("jersey_barrier") {
            // Scanned precast barriers, end to end along the run; one hidden block collides as the boxes did.
            let H: Float = tall ? 1.07 : 0.82
            let n = Swift.max(1, Int(((b - a) / (size.x * H / size.y)).rounded()))
            let pl = (b - a) / Float(n)
            for i in 0..<n {
                let u = a + Float(i) * pl
                p.model("jersey_barrier", u + 0.01, u + pl - 0.01, v0 + 0.02, v0 + 0.58, height: H, stretch: true, solid: false)
            }
            p.box(a, b, v0 + 0.03, v0 + 0.57, 0, H, .concrete, flags: CityBox.solid | CityBox.hidden)
            return
        }
        gb(p, a, b, v0, v0 + 0.6, 0.25, .concrete, tint)
        p.box(a, b, v0 + 0.11, v0 + 0.49, 0.25, 0.55, .concrete, tint: tint)
        if tall {
            p.box(a, b, v0 + 0.15, v0 + 0.45, 0.55, 0.85, .concrete, tint: tint)
            p.box(a, b, v0 + 0.19, v0 + 0.41, 0.85, 1.07, .concrete, tint: tint)
        } else {
            p.box(a, b, v0 + 0.19, v0 + 0.41, 0.55, 0.82, .concrete, tint: tint)
        }
    }

    /// A New Jersey concrete barrier, as long as you like (joined 3 m segments). 0.82 m low cover; `tall` is 1.07 m.
    @discardableResult
    static func jerseyBarrier(_ p: Placer, length: Float = 3.0, tall: Bool = false, tint: UInt8 = Paint.light, gap: Float = 0.45) -> Bool {
        let L = max(length, 1.0), hw = L / 2
        guard p.reserve(-hw, hw, 0, 0.6, gap: gap) else { return false }
        let segs = max(1, Int((L / 3.05).rounded(.up)))
        let sl = L / Float(segs)
        for i in 0..<segs {
            let a = -hw + Float(i) * sl + (i > 0 ? 0.012 : 0)
            let b = -hw + Float(i + 1) * sl - (i < segs - 1 ? 0.012 : 0)
            jerseyBody(p, a, b, v0: 0, tall: tall, tint: tint)
        }
        return true
    }

    /// Staggered jersey barriers in two rows with a gap a person walks through (but a car can't): a chicane.
    /// `segments` barriers of 3 m. Footprint is `segments * 4 - 1` wide and 2 deep.
    @discardableResult
    static func barrierChicane(_ p: Placer, segments: Int = 3, tall: Bool = false, gap: Float = 0.45) -> Bool {
        let n = max(2, min(segments, 6))
        let W = Float(n) * 3.0 + Float(n - 1) * 1.0, hw = W / 2
        guard p.reserve(-hw, hw, 0, 2.0, gap: gap) else { return false }
        for i in 0..<n {
            let a = -hw + Float(i) * 4.0
            jerseyBody(p, a, a + 3.0, v0: i % 2 == 0 ? 0 : 1.4, tall: tall, tint: i % 2 == 0 ? Paint.light : 0)
        }
        return true
    }

    /// Stacked, staggered concrete blocks (1.2 x 0.6 x 0.6 m), 1 to 4 courses: 0.6 to 2.4 m. Cover from low to tall.
    @discardableResult
    static func concreteBlocks(_ p: Placer, length: Float = 3.6, courses: Int = 2, variant: Int = 0, gap: Float = 0.45) -> Bool {
        let L = max(length, 1.2), hw = L / 2, n = max(1, min(courses, 4))
        guard p.reserve(-hw, hw, 0, 0.6, gap: gap) else { return false }
        var r = rng(variant, 5)
        let tints: [UInt8] = [Paint.light, 0, Paint.light]
        for c in 0..<n {
            var a = -hw
            var seg: Float = c % 2 == 0 ? 1.2 : 0.6
            while a < hw - 0.01 {
                var e = min(hw, a + seg)
                if hw - e < 0.3 { e = hw }
                let y0 = c == 0 ? base(p) : Float(c) * 0.6
                // A block missing from the top course of a long wall looks lived in.
                let skip = c == n - 1 && n > 1 && e - a > 1.1 && r.chance(0.18)
                if !skip {
                    p.dressed(Dressing("dr_block", (a + e) / 2, 0.3, y: Float(c) * 0.6, turn: p.look(a + Float(c)) < 0.5 ? 0 : 2, scale: float3((e - a) / 1.2, 1, 1))) {
                        p.box(a + 0.005, e - 0.005, 0, 0.6, y0, Float(c + 1) * 0.6, .concrete, tint: tints[r.int(3)])
                    }
                }
                a = e
                seg = 1.2
            }
        }
        return true
    }

    /// HESCO-style gabion cells (1.07 x 1.07 x 1.37 m, wire frame, sand fill): military walls. `double` stacks a second tier (2.7 m).
    @discardableResult
    static func hescoWall(_ p: Placer, cells: Int = 3, double: Bool = false, gap: Float = 0.45) -> Bool {
        let n = max(1, min(cells, 8)), cw: Float = 1.07, hw = Float(n) * cw / 2
        guard p.reserve(-hw, hw, 0, 1.07, gap: gap) else { return false }
        let tiers = double ? 2 : 1, ch: Float = 1.37
        for t in 0..<tiers {
            let y0 = t == 0 ? base(p) : Float(t) * ch, y1 = Float(t + 1) * ch
            for i in 0..<n {
                let a = -hw + Float(i) * cw
                if p.model("hesco", a + 0.01, a + cw - 0.01, 0.01, 1.06, y: Float(t) * ch, height: ch, stretch: true, solid: false) {
                    p.box(a + 0.03, a + cw - 0.03, 0.03, 1.04, y0, y1, .linen, flags: CityBox.solid | CityBox.hidden)
                } else {
                    p.box(a + 0.03, a + cw - 0.03, 0.03, 1.04, y0, y1, .linen, tint: Paint.dryGrass)
                }
            }
            // wire frame posts between and at the ends, front and back (the scanned cells have their own)
            for i in 0...n where !PropCatalog.has("hesco") {
                let a = -hw + Float(i) * cw
                for v in [Float(0), Float(1.03)] {
                    p.box(a - 0.02, a + 0.02, v, v + 0.04, Float(t) * ch, y1, .iron, solid: false)
                }
            }
            // top rim
            p.box(-hw, hw, 0, 0.04, y1 - 0.04, y1, .iron, solid: false)
            p.box(-hw, hw, 1.03, 1.07, y1 - 0.04, y1, .iron, solid: false)
        }
        // sand showing on top
        p.box(-hw + 0.05, hw - 0.05, 0.05, 1.02, Float(tiers) * ch, Float(tiers) * ch + 0.02, .dirt, tint: Paint.sand, solid: false)
        return true
    }

    /// A tall concrete blast wall (inverted T section) with a foot slab. Full cover. Segments are 1.2 m.
    @discardableResult
    static func blastWall(_ p: Placer, length: Float = 2.4, height: Float = 3.4, gap: Float = 0.45) -> Bool {
        let n = max(1, Int((max(length, 1.2) / 1.2).rounded())), hw = Float(n) * 1.2 / 2
        guard p.reserve(-hw, hw, 0, 1.5, gap: gap) else { return false }
        let h = min(max(height, 2.0), 4.2)
        for i in 0..<n {
            let a = -hw + Float(i) * 1.2 + 0.006, b = -hw + Float(i + 1) * 1.2 - 0.006
            p.dressed(Dressing("dr_twall", (a + b) / 2, 0, scale: float3(1, h / 3.4, 1))) {
                gb(p, a, b, 0, 1.5, 0.45, .concrete, Paint.light)
                p.box(a, b, 0.5, 1.0, 0.45, h, .concrete, tint: i % 2 == 0 ? Paint.light : 0)
            }
        }
        return true
    }

    // MARK: tank traps and road hardware

    /// A steel hedgehog: three crossed girders. A person can't pass through it but can see and shoot through. Footprint 1.4 x 1.4.
    @discardableResult
    static func czechHedgehog(_ p: Placer, gap: Float = 0.45) -> Bool {
        guard p.reserve(-0.7, 0.7, 0, 1.4, gap: gap) else { return false }
        let cy: Float = 0.68, c = float2(0, 0.7)
        let arms: [float3] = [float3(0.62, 0.0, 0.64), float3(-0.31, 0.54, 0.64), float3(-0.31, -0.54, 0.64)]
        for a in arms {
            p.beam(float3(c.x + a.x, cy + a.z, c.y + a.y), float3(c.x - a.x, cy - a.z, c.y - a.y), radius: 0.07, .iron)
        }
        p.box(-0.3, 0.3, 0.4, 1.0, base(p), 1.15, .iron, flags: CityBox.solid | CityBox.hidden)
        return true
    }

    /// A row of concrete pyramids ("dragon's teeth"), `count` across in one or two staggered rows. About 0.9 m: low cover.
    @discardableResult
    static func dragonsTeeth(_ p: Placer, count: Int = 4, rows: Int = 1, gap: Float = 0.45) -> Bool {
        let n = max(1, min(count, 8)), r = max(1, min(rows, 2)), s: Float = 1.2
        let hw = Float(n) * s / 2 + (r > 1 ? s / 4 : 0)
        guard p.reserve(-hw, hw, 0, Float(r) * s, gap: gap) else { return false }
        for row in 0..<r {
            for i in 0..<n {
                let u = -hw + Float(i) * s + (row == 1 ? s / 2 : 0)
                let v = Float(row) * s
                gb(p, u + 0.03, u + s - 0.03, v + 0.03, v + s - 0.03, 0.95, .concrete, (row + i) % 2 == 0 ? Paint.light : 0, shape: .pyramid)
            }
        }
        return true
    }

    /// A Type III road barricade: striped rails on two frames. `width` 1.2 to 3 m. Low cover that you can see through below the rails.
    @discardableResult
    static func roadBarricade(_ p: Placer, width: Float = 2.0, gap: Float = 0.45) -> Bool {
        let w = min(max(width, 1.2), 3.0), hw = w / 2
        guard p.reserve(-hw, hw, 0, 0.7, gap: gap) else { return false }
        for sx in [Float(-1), 1] {
            let u = sx * (hw - 0.1)
            gb(p, u - 0.05, u + 0.05, 0.05, 0.65, 0.1, .wood, Paint.sand, solid: false)
            gb(p, u - 0.04, u + 0.04, 0.3, 0.38, 1.2, .wood, Paint.sand, solid: false)
        }
        // three rails, striped white and orange in 25 cm runs
        for (i, y) in [Float(0.45), 0.75, 1.05].enumerated() {
            var a = -hw, k = i
            while a < hw - 0.001 {
                let e = min(hw, a + 0.3)
                p.box(a, e, 0.26, 0.31, y, y + 0.2, .white, tint: k % 2 == 0 ? Paint.orange : 0, solid: i == 0 || a == -hw)
                a = e
                k += 1
            }
        }
        core(p, -hw, hw, 0.26, 0.31, 1.25)
        return true
    }

    /// A water-filled plastic barrier, 1.8 x 0.5 x 0.8 m, orange with a white band. Low cover; chain several for a wall.
    @discardableResult
    static func waterBarrier(_ p: Placer, count: Int = 1, gap: Float = 0.45) -> Bool {
        let n = max(1, min(count, 6)), hw = Float(n) * 1.85 / 2
        guard p.reserve(-hw, hw, 0, 0.5, gap: gap) else { return false }
        for i in 0..<n {
            let a = -hw + Float(i) * 1.85
            p.dressed(Dressing("st_plastic_barrier", a + 0.9, 0.25, scale: float3(1.58, 0.96, 0.72))) {
                gb(p, a, a + 1.8, 0, 0.5, 0.35, .white, Paint.orange)
                p.box(a + 0.05, a + 1.75, 0.07, 0.43, 0.35, 0.78, .white, tint: Paint.orange)
                p.box(a + 0.05, a + 1.75, 0.065, 0.435, 0.5, 0.6, .white, tint: 0, solid: false)
                p.box(a + 0.7, a + 1.1, 0.12, 0.38, 0.78, 0.82, .white, tint: Paint.orange, solid: false)
            }
        }
        return true
    }

    /// Orange and white traffic drums in a row (0.9 m high), `count` of them 0.9 m apart. Not much cover, a lot of mood.
    @discardableResult
    static func trafficDrums(_ p: Placer, count: Int = 3, gap: Float = 0.45) -> Bool {
        let n = max(1, min(count, 8)), hw = Float(n) * 0.9 / 2
        guard p.reserve(-hw, hw, 0, 0.6, gap: gap) else { return false }
        for i in 0..<n {
            let u = -hw + 0.45 + Float(i) * 0.9
            p.dressed(Dressing("st_traffic_barrel", u, 0.31, scale: float3(0.94, 1.15, 0.94), yaw: p.look(Float(i)) * 6.28)) {
                gb(p, u - 0.27, u + 0.27, 0.05, 0.57, 0.9, .white, Paint.orange, shape: .cylinder)
                p.box(u - 0.285, u + 0.285, 0.035, 0.585, 0.58, 0.7, .white, tint: 0, solid: false, shape: .cylinder)
                p.box(u - 0.285, u + 0.285, 0.035, 0.585, 0.75, 0.84, .white, tint: 0, solid: false, shape: .cylinder)
                p.box(u - 0.15, u + 0.15, 0.17, 0.47, 0.9, 0.915, .metal, tint: Paint.tar, solid: false, shape: .cylinder)
            }
        }
        return true
    }

    /// Orange traffic cones, `count` in a loose row (0.7 m high). Decoration: they don't block bullets in any useful way.
    @discardableResult
    static func trafficCones(_ p: Placer, count: Int = 3, gap: Float = 0.3) -> Bool {
        let n = max(1, min(count, 8)), hw = Float(n) * 0.7 / 2
        guard p.reserve(-hw, hw, 0, 0.5, gap: gap) else { return false }
        for i in 0..<n {
            let u = -hw + 0.35 + Float(i) * 0.7
            if p.model("st_cone", u - 0.25, u + 0.25, 0, 0.5, height: 0.7, grow: 1.1, centred: true, solid: false) { continue }
            gb(p, u - 0.19, u + 0.19, 0.06, 0.44, 0.04, .white, Paint.tar, solid: false)
            p.box(u - 0.14, u + 0.14, 0.11, 0.39, 0.04, 0.7, .white, tint: Paint.orange, solid: false, shape: .cone)
            p.box(u - 0.09, u + 0.09, 0.16, 0.34, 0.3, 0.4, .white, tint: 0, solid: false, shape: .cylinder)
        }
        return true
    }

    // MARK: containers and dumpsters

    /// A container's width and height: a high cube's, 9 ft 6 in.
    private static let cW: Float = 2.44, cH: Float = 2.9

    /// One closed shipping container, long side facing +v, between u0 and u1 and standing on y0.
    private static func containerBody(_ p: Placer, _ u0: Float, _ u1: Float, y0: Float, colour: Colour) {
        let (m, t) = colour.look
        let ground = y0 == 0
        let lo = ground ? base(p) : y0
        // The scanned container, in this colour, doors at the +u end; it collides as one block.
        let paint: [Colour: UInt8] = [.rust: 11, .blue: 6, .green: 7, .orange: 10, .grey: 2, .yellow: 9, .white: 1]
        if p.model("shipping_container", u0, u1, 0, cW, y: y0, height: cH, stretch: true, solid: false, paint: paint[colour] ?? 0) {
            // (In its paint: what it breaks into shows it, `GamePieces.swift`.)
            p.box(u0, u1, 0, cW, lo, y0 + cH, m, tint: t, flags: CityBox.solid | CityBox.hidden)
            return
        }
        let frame: UInt8 = Paint.grey
        // body, and the frame around it (top rail, bottom rail, corner posts) which stands 3 cm proud
        p.box(u0, u1 - 0.0, 0.03, cW - 0.03, lo, y0 + cH - 0.1, m, tint: t, flags: p.defaultFlags | (ground ? CityBox.noBottom : 0))
        p.box(u0, u1, 0, cW, y0 + cH - 0.1, y0 + cH, .steel, tint: frame)
        p.box(u0, u1, 0, cW, lo, y0 + 0.14, .steel, tint: frame, solid: ground, flags: p.defaultFlags | (ground ? CityBox.noBottom : 0))
        for u in [u0, u1 - 0.14] {
            p.box(u, u + 0.14, 0, 0.14, y0 + 0.14, y0 + cH - 0.1, .steel, tint: frame, solid: false)
            p.box(u, u + 0.14, cW - 0.14, cW, y0 + 0.14, y0 + cH - 0.1, .steel, tint: frame, solid: false)
        }
        // corrugation ribs on both long faces
        var u = u0 + 0.5
        while u < u1 - 0.4 {
            p.box(u, u + 0.06, cW - 0.03, cW, y0 + 0.14, y0 + cH - 0.1, .metal, tint: frame, solid: false)
            p.box(u, u + 0.06, 0, 0.03, y0 + 0.14, y0 + cH - 0.1, .metal, tint: frame, solid: false)
            u += 0.85
        }
        // the doors at the +u end: a seam and four locking rods
        p.box(u1 - 0.002, u1 + 0.012, 1.19, 1.25, y0 + 0.14, y0 + cH - 0.1, .steel, tint: Paint.tar, solid: false)
        for v in [Float(0.5), 0.9, 1.54, 1.94] {
            p.beam(float3(u1 + 0.02, y0 + 0.22, v), float3(u1 + 0.02, y0 + cH - 0.2, v), radius: 0.016, .steel, tint: Paint.light)
        }
    }

    /// One standing open on the ground, long side facing +v, between u0 and u1: its doors at the +u end swung right back
    /// against its sides, its hold empty but for something worth having on the floor (a loot spot). Walls, roof and floor
    /// are its own (it is walked into and shot through the doors), with the corrugation, the frame and the locking bars.
    private static func containerHold(_ p: Placer, _ u0: Float, _ u1: Float, colour: Colour) {
        let (m, t) = colour.look
        let lo = base(p), nb = p.defaultFlags | CityBox.noBottom
        let frame: UInt8 = Paint.grey
        let wall: Float = 0.06, floorTop: Float = 0.16, roof0 = cH - 0.1
        p.dressed(Dressing("dr_container_open", (u0 + u1) / 2, scale: float3((u1 - u0) / 12.19, 1, 1), paint: colour.paint)) {
            // The floor (hardwood, as they are), the bottom rails, the walls and the end, the roof and the top rails.
            p.box(u0 + 0.14, u1 - 0.14, wall, cW - wall, lo, floorTop, .wood, tint: 0, flags: nb)
            p.box(u0, u1, 0, cW, lo, 0.14, .steel, tint: frame, flags: nb)
            for (a, c) in [(Float(0), wall), (cW - wall, cW)] {
                p.box(u0, u1, a, c, 0.14, roof0, m, tint: t)
            }
            p.box(u0, u0 + wall, wall, cW - wall, 0.14, roof0, m, tint: t)
            p.box(u0, u1, 0, cW, roof0, cH, m, tint: t)
            p.box(u0, u1, -0.01, 0.06, cH - 0.12, cH + 0.01, .steel, tint: frame, solid: false)
            p.box(u0, u1, cW - 0.06, cW + 0.01, cH - 0.12, cH + 0.01, .steel, tint: frame, solid: false)
            // Corner posts, and the door frame at the open end: posts, header and sill.
            for u in [u0, u1 - 0.14] {
                p.box(u, u + 0.14, 0, 0.14, 0.14, roof0, .steel, tint: frame, solid: false)
                p.box(u, u + 0.14, cW - 0.14, cW, 0.14, roof0, .steel, tint: frame, solid: false)
            }
            p.box(u1 - 0.14, u1, 0, cW, roof0 - 0.22, roof0, .steel, tint: frame, solid: false)
            // Corrugation ribs on both long faces and across the end.
            var u = u0 + 0.5
            while u < u1 - 0.4 {
                p.box(u, u + 0.06, cW, cW + 0.03, 0.14, roof0, .metal, tint: frame, solid: false)
                p.box(u, u + 0.06, -0.03, 0, 0.14, roof0, .metal, tint: frame, solid: false)
                u += 0.85
            }
            var v: Float = 0.4
            while v < cW - 0.3 {
                p.box(u0 - 0.03, u0, v, v + 0.06, 0.14, roof0, .metal, tint: frame, solid: false)
                v += 0.5
            }
            // The two door leaves, each swung right round on its hinges at the open end to lie back along a side, and the
            // two locking bars on each.
            let leaf = cW / 2 - 0.02
            for (a, c) in [(Float(-0.1), -0.025), (cW + 0.025, cW + 0.1)] {
                p.box(u1 - leaf, u1, a, c, 0.16, roof0 - 0.05, m, tint: t)
                let out = a < 0 ? a - 0.02 : c + 0.02
                for k in [Float(0.3), 0.8] {
                    p.beam(float3(u1 - k, 0.24, out), float3(u1 - k, roof0 - 0.12, out), radius: 0.016, .steel, tint: Paint.light)
                }
            }
        }
        // Something in it: most often good, now and then better.
        let w = p.world((u0 + u1) * 0.5, cW * 0.5, 0)
        let roll = Int(abs(w.x * 7.31 + w.z * 3.17).rounded(.down)) % 5
        p.lootInside((u0 + u1) * 0.5, cW * 0.5, y: floorTop, tier: roll == 0 ? 2 : 1)
    }

    /// A shipping container lying along u, long side facing +v, doors at the +u end. On the ground it is a 40 ft high
    /// cube (12.19 x 2.44 x 2.9 m) standing open, with loot in it (`containerHold`); up on a roof or a floor, or where
    /// it is something else (`open` false: a café's), closed, 6.06 or 12.19 long (`length` of 9 or more gives the long
    /// one). Tall cover; its roof (2.9 m) can be mantled onto.
    @discardableResult
    static func shippingContainer(_ p: Placer, length: Float = 6.06, colour: Colour = .rust, open: Bool = true, gap: Float = 0.45) -> Bool {
        let ground = open && base(p) < 0
        let hw: Float = (ground || length >= 9 ? 12.19 : 6.06) / 2
        guard !ground || p.level(-hw, hw, 0, cW), p.reserve(-hw, hw, ground ? -0.15 : 0, ground ? cW + 0.15 : cW, gap: gap) else { return false }
        if ground { containerHold(p, -hw, hw, colour: colour) } else { containerBody(p, -hw, hw, y0: 0, colour: colour) }
        return true
    }

    /// Two or three containers stacked, each shifted along u so the stack steps like stairs for climbers. Tall to very tall cover.
    @discardableResult
    static func containerStack(_ p: Placer, levels: Int = 2, length: Float = 6.06, colour: Colour = .rust, colour2: Colour = .blue, gap: Float = 0.45) -> Bool {
        // (On the ground the long ones, the one at the bottom standing open with loot in it.)
        let ground = base(p) < 0
        let n = max(2, min(levels, 3)), L: Float = ground || length >= 9 ? 12.19 : 6.06
        let shifts: [Float] = [0, 1.6, 0.4]
        let u0 = -L / 2 - 0.8, u1 = L / 2 + 0.8
        guard !ground || p.level(u0, u1, 0, cW), p.reserve(u0, u1, ground ? -0.15 : 0, ground ? cW + 0.15 : cW, gap: gap) else { return false }
        for i in 0..<n {
            let s = shifts[i]
            if i == 0 && ground {
                containerHold(p, u0 + s, u0 + s + L, colour: colour)
            } else {
                containerBody(p, u0 + s, u0 + s + L, y0: Float(i) * cH, colour: i % 2 == 0 ? colour : colour2)
            }
        }
        return true
    }

    /// A container standing end-on with its doors open toward +v: a walk-in pocket 2.3 m wide and `length` deep, with the
    /// two door leaves swung out as 1.2 m wings. Footprint 2.6 wide, length + 1.25 deep.
    @discardableResult
    static func containerOpen(_ p: Placer, length: Float = 6.06, colour: Colour = .rust, gap: Float = 0.45) -> Bool {
        let L: Float = base(p) < 0 || length >= 9 ? 12.19 : 6.06
        guard p.reserve(-1.3, 1.3, 0, L + 1.25, gap: gap) else { return false }
        let (m, t) = colour.look
        let lo = base(p), nb = p.defaultFlags | (p.interior ? 0 : CityBox.noBottom)
        p.box(-1.22, 1.22, 0, L, lo, 0.1, .wood, tint: 0, flags: nb)
        p.box(-1.22, -1.15, 0, L, lo, cH - 0.1, m, tint: t, flags: nb)
        p.box(1.15, 1.22, 0, L, lo, cH - 0.1, m, tint: t, flags: nb)
        p.box(-1.15, 1.15, 0, 0.07, 0.1, cH - 0.1, m, tint: t)
        p.box(-1.22, 1.22, 0, L, cH - 0.1, cH, .steel, tint: Paint.grey)
        // frame: front posts, header and sill, back posts
        for u in [Float(-1.22), 1.08] {
            p.box(u, u + 0.14, L - 0.14, L, 0.1, cH - 0.1, .steel, tint: Paint.grey)
            p.box(u, u + 0.14, 0, 0.14, 0.1, cH - 0.1, .steel, tint: Paint.grey, solid: false)
        }
        p.box(-1.22, 1.22, L - 0.14, L, cH - 0.35, cH - 0.1, .steel, tint: Paint.grey, solid: false)
        // door leaves swung open
        for s in [Float(-1), 1] {
            let u = s * 1.22
            let (a, b) = s < 0 ? (u - 0.07, u) : (u, u + 0.07)
            p.box(a, b, L, L + 1.17, 0.14, cH - 0.1, m, tint: t)
            p.box(a - 0.02, b + 0.02, L, L + 1.17, 0.14, 0.24, .steel, tint: Paint.grey, solid: false)
            p.box(a - 0.02, b + 0.02, L, L + 1.17, cH - 0.2, cH - 0.1, .steel, tint: Paint.grey, solid: false)
        }
        var v: Float = 0.6
        while v < L - 0.5 {
            for s in [Float(-1), 1] { p.box(s * 1.22 - (s < 0 ? 0.03 : 0), s * 1.22 + (s < 0 ? 0 : 0.03), v, v + 0.06, 0.14, cH - 0.1, .metal, tint: Paint.grey, solid: false) }
            v += 0.85
        }
        // Something in it, at the back.
        let w = p.world(0, L * 0.35, 0)
        let roll = Int(abs(w.x * 7.31 + w.z * 3.17).rounded(.down)) % 5
        p.lootInside(0, L * 0.35, y: 0.1, tier: roll == 0 ? 2 : 1)
        return true
    }

    /// A front-loading dumpster, 1.9 x 1.2 x 1.3 m, against a wall at v = 0. `open` raises the lid and shows the garbage.
    @discardableResult
    static func dumpster(_ p: Placer, colour: Colour = .green, open: Bool = false, gap: Float = 0.45) -> Bool {
        guard p.reserve(-1.0, 1.0, 0, 1.3, gap: gap) else { return false }
        // The scanned front-loader (its lid shut), or the boxes.
        if !open, p.fitModel([("dumpster_a", 0), ("dumpster_b", 0)], -1.0, 1.0, 0, 1.3, height: 1.35, grow: 1.1, minScale: 0.7,
                             centred: true) != nil { return true }
        let (m, t) = colour.look
        let y0: Float = 0.16
        core(p, -0.93, 0.93, 0.04, 1.2, y0)
        let top: Float = open ? 1.1 : 1.3
        p.box(-0.95, 0.95, 0.02, 0.78, y0, top, m, tint: t)
        p.box(-0.95, 0.95, 0.78, 1.2, y0, 1.05, m, tint: t)
        // side ribs, front ribs, fork pockets
        for u in [Float(-0.95), 0.92] {
            p.box(u, u + 0.03, 0.05, 1.17, 0.5, 0.58, .metal, tint: Paint.tar, solid: false)
            p.box(u, u + 0.03, 0.1, 0.2, y0, 1.0, .metal, tint: Paint.grey, solid: false)
        }
        for u in [Float(-0.6), 0, 0.6] { p.box(u - 0.04, u + 0.04, 1.2, 1.23, y0 + 0.08, 0.98, .metal, tint: Paint.grey, solid: false) }
        p.box(-0.97, -0.55, 1.0, 1.24, 0.5, 0.58, .metal, tint: Paint.tar, solid: false)
        p.box(0.55, 0.97, 1.0, 1.24, 0.5, 0.58, .metal, tint: Paint.tar, solid: false)
        for sx in [Float(-1), 1] {
            for v in [Float(0.14), 1.05] {
                let u = sx * 0.8
                p.box(u - 0.09, u + 0.09, v - 0.09, v + 0.09, -0.0, y0 + 0.02, .metal, tint: Paint.tar, solid: false, shape: .cylinder)
            }
        }
        if open {
            // rim, garbage, and the lids stood up at the back
            p.box(-0.95, 0.95, 0.02, 0.08, 1.1, 1.3, m, tint: t, solid: false)
            p.box(-0.95, -0.89, 0.02, 0.78, 1.1, 1.3, m, tint: t, solid: false)
            p.box(0.89, 0.95, 0.02, 0.78, 1.1, 1.3, m, tint: t, solid: false)
            p.box(-0.89, 0.89, 0.08, 0.78, 1.1, 1.22, .asphalt, tint: Paint.tar, solid: false)
            p.prop("trashbag", -0.35, 0.45, y: 1.1, yaw: 0.4)
            p.prop("trashbag", 0.3, 0.4, y: 1.1, yaw: 2.2, scale: 0.9)
            p.box(-0.95, -0.02, 0, 0.06, 1.3, 2.1, .metal, tint: Paint.tar)
            p.box(0.02, 0.95, 0, 0.06, 1.3, 2.1, .metal, tint: Paint.tar)
        } else {
            p.box(-0.97, -0.01, 0, 0.8, 1.3, 1.36, .metal, tint: Paint.tar, solid: false)
            p.box(0.01, 0.97, 0, 0.8, 1.3, 1.36, .metal, tint: Paint.tar, solid: false)
            p.box(-0.9, 0.9, 0.78, 1.1, 1.05, 1.1, .metal, tint: Paint.tar, solid: false)
        }
        return true
    }

    /// A roll-off construction skip, 3.6 x 1.8 x 1.2 m: an open steel box. `filled` heaps it with rubble and timber.
    @discardableResult
    static func skip(_ p: Placer, colour: Colour = .orange, filled: Bool = true, variant: Int = 0, gap: Float = 0.45) -> Bool {
        guard p.reserve(-1.85, 1.85, 0, 1.85, gap: gap) else { return false }
        let (m, t) = colour.look
        let lo: Float = base(p), nb = p.defaultFlags | (p.interior ? 0 : CityBox.noBottom)
        p.dressed(filled ? [Dressing("dr_skip", paint: colour.paint)] : []) {
            p.box(-1.8, 1.8, 0.0, 1.8, lo, 0.16, .steel, tint: Paint.grey, flags: nb)
            p.box(-1.8, 1.8, 0.0, 0.07, 0.16, 1.2, m, tint: t)
            p.box(-1.8, 1.8, 1.73, 1.8, 0.16, 1.2, m, tint: t)
            p.box(-1.8, -1.73, 0.07, 1.73, 0.16, 1.2, m, tint: t)
            p.box(1.73, 1.8, 0.07, 1.73, 0.16, 1.2, m, tint: t)
            // rim, ribs, skids
            p.box(-1.83, 1.83, -0.02, 0.1, 1.15, 1.22, .steel, tint: Paint.grey, solid: false)
            p.box(-1.83, 1.83, 1.7, 1.82, 1.15, 1.22, .steel, tint: Paint.grey, solid: false)
            var u: Float = -1.5
            while u < 1.6 {
                p.box(u, u + 0.08, 1.8, 1.83, 0.2, 1.15, .steel, tint: Paint.grey, solid: false)
                p.box(u, u + 0.08, -0.03, 0.0, 0.2, 1.15, .steel, tint: Paint.grey, solid: false)
                u += 0.6
            }
            if filled {
                var r = rng(variant, 9)
                p.box(-1.7, 1.7, 0.1, 1.7, 0.16, 0.9, .concrete, tint: 0, solid: false)
                for _ in 0..<7 {
                    let cu = r.range(-1.5, 1.5), cv = r.range(0.3, 1.5), w = r.range(0.4, 0.9), d = r.range(0.4, 0.8)
                    let tt: CityMat = r.chance(0.3) ? .brick : (r.chance(0.4) ? .wood : .concrete)
                    p.box(cu - w / 2, cu + w / 2, cv - d / 2, cv + d / 2, 0.9, 0.9 + r.range(0.15, 0.4), tt, tint: tt == .concrete ? [Paint.light, 0][r.int(2)] : 0, solid: false)
                }
                core(p, -1.7, 1.7, 0.1, 1.7, 1.2)
                p.beam(float3(-0.8, 1.0, 0.5), float3(0.9, 1.5, 1.2), radius: 0.03, .iron)
            }
        }
        return true
    }

    /// A heap of garbage bags against a wall, 2 x 1.2 m and up to 0.9 m high. Low cover with a smell.
    @discardableResult
    static func trashPile(_ p: Placer, variant: Int = 0, gap: Float = 0.45) -> Bool {
        guard p.reserve(-1.1, 1.1, 0, 1.3, gap: gap) else { return false }
        var r = rng(variant, 11)
        gb(p, -0.95, 0.95, 0.1, 1.15, 0.5, .asphalt, Paint.tar, shape: .pyramid)
        gb(p, -0.6, 0.6, 0.2, 0.95, 0.85, .asphalt, Paint.tar, shape: .pyramid)
        for _ in 0..<14 {
            let u = r.range(-0.85, 0.85), v = r.range(0.15, 1.1)
            let hgt: Float = max(0.0, 0.62 - abs(u) * 0.5 - abs(v - 0.62) * 0.45)
            p.prop("trashbag", u, v, y: hgt, yaw: r.range(0, 6.28), scale: r.range(0.9, 1.25))
        }
        p.prop("metal_trash_can", 1.0, 0.45, yaw: 0.5, solid: float3(0.6, 0.95, 0.56))
        return true
    }

    // MARK: crates and loads

    /// One freight crate: a pale body with four darker corner posts standing 1.5 cm proud.
    private static func crate(_ p: Placer, _ u0: Float, _ u1: Float, _ v0: Float, _ v1: Float, y0: Float, y1: Float, tint: UInt8, ground: Bool) {
        // Close up one of three sorts of crate, turned any way.
        let q = p.moved(u0, v0, y: y0), sort = q.look(3)
        let look = Dressing(sort < 0.5 ? "dr_crate_a" : sort < 0.8 ? "dr_crate_b" : "dr_crate_c", (u0 + u1) / 2, (v0 + v1) / 2, y: ground && !p.interior ? -0.02 : y0,
                            turn: Int(q.look(4) * 4), yaw: (q.look(5) - 0.5) * 0.05)
        p.dressed(look) {
            let lo = ground ? base(p) : y0
            p.box(u0 + 0.015, u1 - 0.015, v0 + 0.015, v1 - 0.015, lo, y1, .plaster, tint: tint, flags: p.defaultFlags | (ground && !p.interior ? CityBox.noBottom : 0))
            for (u, v) in [(u0, v0), (u1 - 0.09, v0), (u0, v1 - 0.09), (u1 - 0.09, v1 - 0.09)] {
                p.box(u, u + 0.09, v, v + 0.09, y0, y1, .wood, tint: 0, solid: false)
            }
            p.box(u0 + 0.01, u1 - 0.01, v1 - 0.03, v1, y0 + 0.4, y0 + 0.5, .wood, tint: 0, solid: false)
        }
    }

    /// A pyramid of 1 m wooden freight crates: `cols` across the bottom, one fewer each row up (at most `rows` high).
    /// 1 x 1 m crates, so 1 m to 3 m: chest high up to tall cover. Some upper crates are left out.
    @discardableResult
    static func crateStack(_ p: Placer, cols: Int = 3, rows: Int = 2, variant: Int = 0, gap: Float = 0.45) -> Bool {
        let n = max(1, min(cols, 5)), rr = max(1, min(rows, n)), hw = Float(n) / 2
        guard p.reserve(-hw, hw, 0, 1.0, gap: gap) else { return false }
        var r = rng(variant, 13)
        let tints: [UInt8] = [Paint.sand, Paint.dryGrass, Paint.sand, Paint.limestone]
        for row in 0..<rr {
            let count = n - row
            for i in 0..<count {
                if row > 0 && r.chance(0.15) && i > 0 && i < count - 1 { continue }
                let u0 = -hw + Float(i) + Float(row) * 0.5
                crate(p, u0, u0 + 1, 0, 1, y0: Float(row), y1: Float(row + 1), tint: tints[r.int(4)], ground: row == 0)
            }
        }
        return true
    }

    /// Stacked military crates (the game's own models) `cols` wide and `layers` high, bricked: about 1.3 m at 3 layers.
    @discardableResult
    static func ammoCrateStack(_ p: Placer, cols: Int = 2, layers: Int = 3, gap: Float = 0.45) -> Bool {
        let n = max(1, min(cols, 4)), l = max(1, min(layers, 5)), hw = (Float(n) * 1.24 + 0.31) / 2
        guard p.reserve(-hw, hw, 0, 0.75, gap: gap) else { return false }
        for k in 0..<l {
            for i in 0..<n {
                let u = -hw + 0.62 + Float(i) * 1.24 + (k % 2 == 0 ? 0 : 0.31)
                p.prop("wooden_military_crate", u, 0.375, y: Float(k) * 0.42 + 0.03, yaw: 0, solid: float3(1.24, 0.42, 0.73))
            }
        }
        return true
    }

    /// Hay bales stacked like bricks, 1.2 x 0.8 x 0.6 m each: `courses` high (2 courses is 1.2 m).
    @discardableResult
    static func hayBales(_ p: Placer, length: Float = 3.6, courses: Int = 2, gap: Float = 0.45) -> Bool {
        let hw = max(length, 1.2) / 2, n = max(1, min(courses, 4))
        guard p.reserve(-hw, hw, 0, 0.8, gap: gap) else { return false }
        for c in 0..<n {
            var a = -hw
            var seg: Float = c % 2 == 0 ? 1.2 : 0.6
            var k = c
            while a < hw - 0.01 {
                var e = min(hw, a + seg)
                if hw - e < 0.3 { e = hw }
                let y0 = c == 0 ? base(p) : Float(c) * 0.6
                p.dressed(Dressing("dr_bale", (a + e) / 2, 0.4, y: Float(c) * 0.6, turn: p.look(Float(k + c * 7)) < 0.5 ? 0 : 2,
                                   scale: float3((e - a) / 1.2, 1, 1))) {
                    p.box(a + 0.005, e - 0.005, 0, 0.8, y0, Float(c + 1) * 0.6, .linen, tint: k % 2 == 0 ? Paint.dryGrass : Paint.sand)
                    // twine on the face
                    var s = a + 0.35
                    while s < e - 0.2 {
                        p.box(s, s + 0.03, 0.795, 0.8 + 0.006, Float(c) * 0.6 + 0.02, Float(c + 1) * 0.6 - 0.02, .metal, tint: Paint.tar, solid: false)
                        s += 0.5
                    }
                }
                a = e
                seg = 1.2
                k += 1
            }
        }
        return true
    }

    /// An upright tower of barrels (the game's models) in rows, a pyramid: `cols` across at the bottom, `rows` high (0.9 m per row).
    @discardableResult
    static func drumBarricade(_ p: Placer, cols: Int = 3, rows: Int = 2, gap: Float = 0.45) -> Bool {
        let n = max(1, min(cols, 6)), rr = max(1, min(rows, n)), hw = Float(n) * 0.62 / 2
        guard p.reserve(-hw, hw, 0, 0.64, gap: gap) else { return false }
        for row in 0..<rr {
            for i in 0..<(n - row) {
                let u = -hw + 0.31 + Float(i) * 0.62 + Float(row) * 0.31
                let name = (i + row) % 2 == 0 ? "Barrel_01" : "barrel_03"
                p.prop(name, u, 0.32, y: Float(row) * 0.88 + 0.01, yaw: Float(i * 37 + row * 11), solid: name == "Barrel_01" ? float3(0.56, 0.88, 0.56) : float3(0.63, 0.88, 0.64))
            }
        }
        return true
    }

    /// Standing tyres stacked flat: `count` high (0.2 m each), 0.65 m across. One to five.
    @discardableResult
    static func tireStack(_ p: Placer, count: Int = 4, gap: Float = 0.45) -> Bool {
        guard p.reserve(-0.35, 0.35, 0, 0.7, gap: gap) else { return false }
        tires(p, 0, 0.35, count: count)
        return true
    }

    private static func tires(_ p: Placer, _ u: Float, _ v: Float, count: Int) {
        let n = max(1, min(count, 6))
        let look = (0..<n).map { i -> Dressing in
            let q = p.moved(u, v, y: Float(i) * 0.37)
            return Dressing("dr_tyre", u + (q.look(1) - 0.5) * 0.06, v + (q.look(2) - 0.5) * 0.06, y: Float(i) * 0.2, yaw: q.look(3) * 6)
        }
        p.dressed(look) {
            core(p, u - 0.3, u + 0.3, v - 0.3, v + 0.3, Float(n) * 0.2)
            for i in 0..<n {
                let y0 = i == 0 ? base(p) : Float(i) * 0.2
                p.box(u - 0.325, u + 0.325, v - 0.325, v + 0.325, y0, Float(i + 1) * 0.2, .asphalt, tint: Paint.tar, solid: false, shape: .cylinder)
            }
            p.box(u - 0.17, u + 0.17, v - 0.17, v + 0.17, Float(n) * 0.2, Float(n) * 0.2 + 0.012, .metal, tint: Paint.grey, solid: false, shape: .cylinder)
        }
    }

    /// A row of tyre stacks 0.7 m apart, `length` long, `height` tyres high: a wall of rubber (0.2 m per tyre).
    @discardableResult
    static func tireWall(_ p: Placer, length: Float = 3.5, height: Int = 4, gap: Float = 0.45) -> Bool {
        let n = max(2, Int((max(length, 1.4) / 0.7).rounded())), hw = Float(n) * 0.7 / 2
        guard p.reserve(-hw, hw, 0, 0.7, gap: gap) else { return false }
        for i in 0..<n { tires(p, -hw + 0.35 + Float(i) * 0.7, 0.35, count: max(2, height - (i % 2 == 0 ? 0 : 1))) }
        return true
    }

    // MARK: walls and rubble

    enum WallStyle { case brick, stucco, stone, block }

    private static func wallLook(_ s: WallStyle, _ tint: UInt8) -> (CityMat, UInt8) {
        switch s {
        case .brick: return (.brick, tint)
        case .stucco: return (.plaster, tint == 0 ? CityTint.wall(1) : tint)
        case .stone: return (.ashlar, tint)
        case .block: return (.cinder, tint)
        }
    }

    /// A freestanding low wall with a cap and pilasters, 0.4 m thick. `height` 0.5 to 1.4 m: knee wall to shoulder wall.
    @discardableResult
    static func lowWall(_ p: Placer, length: Float = 4.0, height: Float = 1.0, style: WallStyle = .brick, tint: UInt8 = 0, gap: Float = 0.45) -> Bool {
        let hw = max(length, 1.0) / 2, h = min(max(height, 0.5), 1.6)
        guard p.reserve(-hw, hw, 0, 0.4, gap: gap) else { return false }
        let (m, t) = wallLook(style, tint)
        gb(p, -hw, hw, 0.05, 0.35, h, m, t)
        p.box(-hw - 0.02, hw + 0.02, 0, 0.4, h, h + 0.07, .concrete, tint: Paint.light)
        // pilasters at the ends and about every 3 m
        let n = max(1, Int((hw * 2 / 3).rounded(.up)))
        for i in 0...n {
            let u = -hw + 0.2 + (hw * 2 - 0.4) * Float(i) / Float(n)
            gb(p, u - 0.2, u + 0.2, 0, 0.4, h + 0.1, m, t, solid: false)
            p.box(u - 0.24, u + 0.24, -0.02, 0.42, h + 0.1, h + 0.16, .concrete, tint: Paint.light, solid: false)
        }
        return true
    }

    /// A shot-up wall: stepped broken top, a heap of its own bricks in front. `length` 2.5 to 7, up to `height` m.
    @discardableResult
    static func brokenWall(_ p: Placer, length: Float = 4.0, height: Float = 1.8, style: WallStyle = .brick, variant: Int = 0, gap: Float = 0.45) -> Bool {
        let hw = max(length, 2.0) / 2, h = min(max(height, 1.0), 3.0)
        guard p.reserve(-hw, hw, 0, 1.0, gap: gap) else { return false }
        var r = rng(variant, 17)
        let (m, t) = wallLook(style, 0)
        var a = -hw
        var cur = h
        while a < hw - 0.01 {
            let w = min(hw - a, r.range(0.5, 1.2))
            let e = hw - (a + w) < 0.35 ? hw : a + w
            cur = max(0.5, min(h, cur + r.range(-0.7, 0.7) * h * 0.5))
            if a < -hw + 0.5 || e > hw - 0.5 { cur = max(cur, h * 0.7) }
            gb(p, a, e, 0.05, 0.4, cur, m, t)
            a = e
        }
        for _ in 0..<9 {
            let u = r.range(-hw, hw), v = r.range(0.42, 0.95), s = r.range(0.2, 0.5)
            let y = r.chance(0.3) ? Float(s * 0.5) : 0
            p.box(u - s / 2, u + s / 2, v - s / 2, v + s / 2, y, y + s * 0.6, m, tint: t, solid: false)
        }
        return true
    }

    /// A heap of broken concrete and brick with rebar sticking out, `size` across (1.6 to 4), up to about 1.3 m high. Low to chest cover.
    @discardableResult
    static func rubblePile(_ p: Placer, size: Float = 2.6, variant: Int = 0, gap: Float = 0.45) -> Bool {
        let s = min(max(size, 1.6), 4.0), d = s * 0.8, hw = s / 2
        guard p.reserve(-hw, hw, 0, d, gap: gap) else { return false }
        var r = rng(variant, 19)
        // the mound: a low pyramid that collides as its whole box, chunks piled over it
        let mound: Float = 0.45
        gb(p, -hw + 0.05, hw - 0.05, 0.05, d - 0.05, mound, .concrete, 0, shape: .pyramid)
        let cell: Float = 0.4
        let nu = Int((s / cell).rounded(.up)), nv = Int((d / cell).rounded(.up))
        var height = [Float](repeating: 0, count: nu * nv)
        func profile(_ u: Float, _ v: Float) -> Float {
            let f = max(abs(u) / (hw - 0.05), abs(v - d / 2) / (d / 2 - 0.05))
            return mound * max(0, 1 - f)
        }
        let chunks = Int(s * d * 4.5)
        for _ in 0..<chunks {
            let w = [Float(0.4), 0.8][r.int(2)] + r.range(-0.05, 0.05), dd = [Float(0.4), 0.8][r.int(2)] + r.range(-0.05, 0.05), hh = r.range(0.18, 0.4)
            let cu = (r.float() + r.float() - 1) * (hw - w / 2), cv = d / 2 + (r.float() + r.float() - 1) * (d / 2 - dd / 2)
            let u0 = cu - w / 2, u1 = cu + w / 2, v0 = max(0, cv - dd / 2), v1 = min(d, cv + dd / 2)
            var base: Float = 0
            let i0 = max(0, Int(((u0 + hw) / cell).rounded(.down))), i1 = min(nu - 1, Int(((u1 + hw) / cell).rounded(.down)))
            let j0 = max(0, Int((v0 / cell).rounded(.down))), j1 = min(nv - 1, Int((v1 / cell).rounded(.down)))
            for j in j0...j1 { for i in i0...i1 { base = max(base, height[j * nu + i]) } }
            let low = min(min(profile(u0, v0), profile(u1, v0)), min(profile(u0, v1), profile(u1, v1)))
            base = max(base, low - 0.04)
            if base > 1.0 { continue }
            let mat: CityMat = r.chance(0.3) ? .brick : .concrete
            let tn: UInt8 = mat == .brick ? 0 : [Paint.light, 0, 0, Paint.light][r.int(4)]
            p.box(u0, u1, v0, v1, base, base + hh, mat, tint: tn)
            for j in j0...j1 { for i in i0...i1 { height[j * nu + i] = base + hh } }
        }
        for _ in 0..<3 {
            let u = r.range(-hw * 0.6, hw * 0.6), v = r.range(d * 0.3, d * 0.7)
            p.beam(float3(u, 0.5, v), float3(u + r.range(-0.4, 0.4), 1.3 + r.range(0, 0.3), v + r.range(-0.3, 0.3)), radius: 0.012, .iron)
        }
        return true
    }

    // MARK: construction

    /// Tube-and-board scaffolding: `bays` of 2.5 m along u, `levels` working decks 2 m apart (the lowest deck is a 2 m
    /// platform people can mantle onto), 1.2 m deep, with rails, braces and a leaning ladder at the +u end. `sheeted`
    /// hangs plywood down the back. Footprint is 2.5 x bays + 1.2 wide (room for the ladder either end), 1.2 deep.
    @discardableResult
    static func scaffolding(_ p: Placer, bays: Int = 2, levels: Int = 2, sheeted: Bool = false, gap: Float = 0.45) -> Bool {
        let nb = max(1, min(bays, 6)), nl = max(1, min(levels, 3)), bw: Float = 2.5, D: Float = 1.2, lh: Float = 2.0
        let hw = Float(nb) * bw / 2
        guard p.reserve(-hw - 0.6, hw + 0.6, 0, D, gap: gap) else { return false }
        let top = Float(nl) * lh
        for i in 0...nb {
            let u = -hw + Float(i) * bw
            for v in [Float(0.03), D - 0.09] { gb(p, u - 0.035, u + 0.035, v, v + 0.06, top + 1.05, .steel, Paint.grey) }
        }
        for l in 1...nl {
            let y = Float(l) * lh
            for i in 0..<nb {
                let a = -hw + Float(i) * bw
                p.box(a + 0.03, a + bw - 0.03, 0.06, D - 0.06, y - 0.06, y, .wood, tint: i % 2 == 0 ? Paint.light : Paint.limestone)
                // diagonal brace on the front face
                p.beam(float3(a + 0.05, y - lh + 0.2, D - 0.04), float3(a + bw - 0.05, y - 0.15, D - 0.04), radius: 0.02, .steel, tint: Paint.light)
            }
            for v in [Float(0.06), D - 0.06] {
                p.beam(float3(-hw, y - 0.08, v), float3(hw, y - 0.08, v), radius: 0.028, .steel, tint: Paint.light)
                p.beam(float3(-hw, y + 0.5, v), float3(hw, y + 0.5, v), radius: 0.02, .steel, tint: Paint.light)
                p.beam(float3(-hw, y + 1.0, v), float3(hw, y + 1.0, v), radius: 0.02, .steel, tint: Paint.light)
            }
            for i in 0...nb {
                let u = -hw + Float(i) * bw
                p.beam(float3(u, y - 0.08, 0.06), float3(u, y - 0.08, D - 0.06), radius: 0.022, .steel, tint: Paint.light)
            }
            for u in [-hw, hw] {
                p.beam(float3(u, y + 0.5, 0.06), float3(u, y + 0.5, D - 0.06), radius: 0.02, .steel, tint: Paint.light)
                p.beam(float3(u, y + 1.0, 0.06), float3(u, y + 1.0, D - 0.06), radius: 0.02, .steel, tint: Paint.light)
            }
            p.box(-hw, hw, D - 0.05, D - 0.02, y, y + 0.15, .wood, tint: Paint.sand, solid: false)
            p.box(-hw, hw, 0.02, 0.05, y, y + 0.15, .wood, tint: Paint.sand, solid: false)
        }
        // a stack of boards and a bucket on the lowest deck
        p.box(-hw + 0.3, -hw + 1.3, 0.3, 0.8, 2.0, 2.18, .wood, tint: Paint.light, solid: false)
        if sheeted { p.box(-hw, hw, 0.0, 0.05, 0.0, top + 0.05, .wood, tint: Paint.sand) }
        // leaning ladder at the +u end
        for v in [D * 0.5 - 0.22, D * 0.5 + 0.22] {
            p.beam(float3(hw + 0.55, 0, v), float3(hw + 0.08, top + 0.9, v), radius: 0.025, .steel, tint: Paint.light)
        }
        var y: Float = 0.35
        while y < top + 0.6 {
            let f = y / (top + 0.9)
            let u = hw + 0.55 - 0.47 * f
            p.beam(float3(u, y, D * 0.5 - 0.22), float3(u, y, D * 0.5 + 0.22), radius: 0.015, .steel, tint: Paint.light)
            y += 0.4
        }
        return true
    }

    /// A plywood site hoarding: 2.4 m high panels with posts, painted bands and a top rail. `paint` tints the bands.
    /// Full cover that blocks sight; `length` is rounded to whole 2.4 m panels.
    @discardableResult
    static func hoarding(_ p: Placer, length: Float = 4.8, paint: UInt8 = Paint.orange, gap: Float = 0.45) -> Bool {
        let n = max(1, Int((max(length, 2.4) / 2.4).rounded())), hw = Float(n) * 2.4 / 2
        guard p.reserve(-hw, hw, 0, 0.5, gap: gap) else { return false }
        for i in 0..<n {
            let a = -hw + Float(i) * 2.4
            gb(p, a + 0.02, a + 2.38, 0.12, 0.17, 2.4, .plaster, i % 2 == 0 ? Paint.sand : Paint.dryGrass)
            // painted band and a sign
            p.box(a + 0.02, a + 2.38, 0.17, 0.175, 1.9, 2.3, .white, tint: paint, solid: false)
            p.box(a + 0.5, a + 1.9, 0.175, 0.18, 0.9, 1.5, .white, tint: i % 3 == 1 ? Paint.blue : 0, solid: false)
            p.box(a + 0.62, a + 1.78, 0.18, 0.185, 1.12, 1.18, .white, tint: Paint.tar, solid: false)
            p.box(a + 0.62, a + 1.3, 0.18, 0.185, 1.26, 1.32, .white, tint: Paint.tar, solid: false)
        }
        for i in 0...n {
            let u = -hw + Float(i) * 2.4
            gb(p, u - 0.06, u + 0.06, 0.0, 0.12, 2.5, .wood, 0, solid: false)
            p.beam(float3(u, 1.9, 0.06), float3(u, 0.0, 0.5), radius: 0.025, .wood, tint: 0)
        }
        p.box(-hw, hw, 0.0, 0.19, 2.4, 2.46, .wood, tint: 0, solid: false)
        return true
    }

    /// A portable toilet cabin, 1.2 x 1.2 x 2.35 m, door toward +v. Tall cover.
    @discardableResult
    static func portaToilet(_ p: Placer, colour: Colour = .blue, gap: Float = 0.45) -> Bool {
        guard p.reserve(-0.6, 0.6, 0, 1.2, gap: gap) else { return false }
        let (_, t) = colour.look
        let tt: UInt8 = colour == .blue ? Paint.paleBlue : t
        p.dressed(Dressing("dr_toilet", paint: colour == .blue ? float3(0.030, 0.150, 0.330) : colour.paint)) {
            gb(p, -0.6, 0.6, 0.0, 1.2, 0.12, .white, Paint.grey)
            p.box(-0.58, 0.58, 0.02, 1.18, 0.12, 2.3, .white, tint: tt)
            p.box(-0.64, 0.64, -0.04, 1.24, 2.3, 2.38, .white, tint: Paint.light)
            p.box(-0.45, 0.45, 1.2, 1.215, 0.2, 2.15, .white, tint: Paint.light, solid: false)
            p.box(-0.1, 0.1, 1.215, 1.23, 1.15, 1.25, .metal, tint: Paint.tar, solid: false)
            p.box(-0.3, 0.3, 1.215, 1.225, 1.95, 2.1, .white, tint: Paint.darkGlass, solid: false)
            p.box(0.3, 0.4, 1.215, 1.235, 1.0, 1.4, .white, tint: Paint.orange, solid: false)
        }
        return true
    }

    /// A site trailer: 6 x 2.4 x 2.7 m cabin on piers with a door, windows, steps and a roof unit. Door and steps toward
    /// +v. Footprint 6 x 3.3. Tall cover, and the steps give a way up to nothing: the roof is 2.7 m.
    @discardableResult
    static func siteOffice(_ p: Placer, gap: Float = 0.45) -> Bool {
        guard p.reserve(-3.0, 3.0, 0, 3.3, gap: gap) else { return false }
        gb(p, -2.9, 2.9, 0.1, 2.3, 0.45, .steel, Paint.grey)
        p.box(-3.0, 3.0, 0.0, 2.4, 0.45, 2.65, .white, tint: CityTint.wall(5))
        p.box(-3.06, 3.06, -0.06, 2.46, 2.65, 2.72, .metal, tint: Paint.grey)
        p.box(1.3, 2.2, 2.4, 2.43, 0.5, 2.45, .white, tint: Paint.blue, solid: false)
        p.box(1.8, 1.95, 2.43, 2.45, 1.2, 1.3, .metal, tint: Paint.light, solid: false)
        for (a, b) in [(Float(-2.6), Float(-1.2)), (-0.8, 0.6), (2.4, 2.8)] {
            p.box(a - 0.05, b + 0.05, 2.4, 2.425, 1.15, 2.1, .white, tint: Paint.light, solid: false)
            p.box(a, b, 2.425, 2.435, 1.2, 2.05, .white, tint: Paint.darkGlass, solid: false)
        }
        p.box(-2.2, -1.2, 0.5, 1.5, 2.72, 3.1, .white, tint: Paint.light)
        // steps
        gb(p, 1.2, 2.3, 2.4, 3.2, 0.22, .wood, Paint.dryGrass)
        gb(p, 1.2, 2.3, 2.4, 2.8, 0.45, .wood, Paint.dryGrass)
        p.beam(float3(1.2, 1.0, 3.15), float3(1.2, 1.0, 2.45), radius: 0.02, .steel, tint: Paint.light)
        p.beam(float3(2.3, 1.0, 3.15), float3(2.3, 1.0, 2.45), radius: 0.02, .steel, tint: Paint.light)
        for u in [Float(1.2), 2.3] { p.beam(float3(u, 0.2, 3.15), float3(u, 1.0, 3.15), radius: 0.02, .steel, tint: Paint.light) }
        return true
    }

    enum PileKind { case sand, gravel, soil }

    /// A heap of sand, gravel or soil, 2.8 x 2.6 m and 1.3 m high with a smaller heap against it: a lump to hide behind
    /// (it collides as its whole 1.3 m box, which is the point).
    @discardableResult
    static func materialPile(_ p: Placer, kind: PileKind = .sand, gap: Float = 0.45) -> Bool {
        guard p.reserve(-1.4, 1.4, 0, 2.6, gap: gap) else { return false }
        let m: CityMat, t: UInt8
        switch kind {
        case .sand: (m, t) = (.white, Paint.sand)
        case .gravel: (m, t) = (.rock, Paint.light)
        case .soil: (m, t) = (.dirt, Paint.mud)
        }
        let heap = kind == .sand ? "dr_heap_sand" : kind == .gravel ? "dr_heap_gravel" : "dr_heap_soil"
        p.dressed(Dressing(heap, 0, 1.3)) {
            gb(p, -1.3, 1.3, 0.1, 2.5, 1.3, m, t, shape: .pyramid)
            gb(p, 0.5, 1.4, 1.5, 2.4, 0.8, m, t, shape: .pyramid)
        }
        return true
    }

    /// Concrete pipe sections standing on end, `count` in a row (1.3 m across, 1 m tall). Chest-high round cover.
    @discardableResult
    static func culvertRings(_ p: Placer, count: Int = 2, gap: Float = 0.45) -> Bool {
        let n = max(1, min(count, 5)), hw = Float(n) * 1.4 / 2
        guard p.reserve(-hw, hw, 0, 1.4, gap: gap) else { return false }
        for i in 0..<n {
            let u = -hw + 0.7 + Float(i) * 1.4
            p.dressed(Dressing("dr_ring", u, 0.7, yaw: p.look(Float(i)) * 6.28)) {
                gb(p, u - 0.6, u + 0.6, 0.1, 1.3, 1.0, .concrete, Paint.light, shape: .cylinder)
                p.box(u - 0.67, u + 0.67, 0.03, 1.37, 0.88, 1.0, .concrete, tint: Paint.light, solid: false, shape: .cylinder)
                p.box(u - 0.45, u + 0.45, 0.25, 1.15, 1.0, 1.012, .asphalt, tint: Paint.tar, solid: false, shape: .cylinder)
            }
        }
        return true
    }

    /// A big wooden cable drum lying flat, 1.5 m across and 0.9 m high, wound with black cable. Low to chest cover.
    @discardableResult
    static func cableSpool(_ p: Placer, gap: Float = 0.45) -> Bool {
        guard p.reserve(-0.78, 0.78, 0, 1.56, gap: gap) else { return false }
        p.dressed(Dressing("dr_spool", 0, 0.78, yaw: p.look(2) * 6.28)) {
            gb(p, -0.75, 0.75, 0.03, 1.53, 0.07, .wood, Paint.sand, shape: .cylinder)
            p.box(-0.4, 0.4, 0.38, 1.18, 0.07, 0.8, .wood, tint: 0, solid: false, shape: .cylinder)
            p.box(-0.6, 0.6, 0.18, 1.38, 0.07, 0.8, .asphalt, tint: Paint.tar, solid: false, shape: .cylinder)
            p.box(-0.75, 0.75, 0.03, 1.53, 0.8, 0.87, .wood, tint: Paint.sand, solid: false, shape: .cylinder)
            core(p, -0.7, 0.7, 0.08, 1.48, 0.87)
        }
        return true
    }

    private static func pallet(_ p: Placer, _ u0: Float, _ u1: Float, _ v0: Float, _ v1: Float) {
        gb(p, u0, u1, v0, v1, 0.07, .wood, Paint.light)
        for u in [u0, (u0 + u1) / 2 - 0.05, u1 - 0.1] { p.box(u, u + 0.1, v0, v1, 0.07, 0.14, .wood, tint: Paint.limestone, solid: false) }
        p.box(u0, u1, v0, v1, 0.14, 0.16, .wood, tint: Paint.light, solid: false)
    }

    /// A strapped pallet of bricks, 1.2 x 1 x 1 m. Chest-high solid cover.
    @discardableResult
    static func brickPallet(_ p: Placer, gap: Float = 0.45) -> Bool {
        guard p.reserve(-0.6, 0.6, 0, 1.0, gap: gap) else { return false }
        pallet(p, -0.6, 0.6, 0.0, 1.0)
        p.box(-0.52, 0.52, 0.08, 0.92, 0.16, 1.0, .brick, tint: 0)
        for u in [Float(-0.3), 0.3] {
            p.box(u - 0.015, u + 0.015, 0.075, 0.925, 0.16, 1.006, .metal, tint: Paint.tar, solid: false)
        }
        return true
    }

    /// A stack of timber, 2.4 x 1 x 1.1 m on a pallet: pale boards in layers. Chest-high solid cover.
    @discardableResult
    static func lumberStack(_ p: Placer, gap: Float = 0.45) -> Bool {
        guard p.reserve(-1.2, 1.2, 0, 1.0, gap: gap) else { return false }
        pallet(p, -1.2, 1.2, 0.0, 1.0)
        p.dressed(Dressing("dr_lumber", 0, 0.5)) {
            for i in 0..<7 {
                let y = 0.16 + Float(i) * 0.14
                p.box(-1.15, 1.15, 0.05 + (i % 3 == 1 ? 0.03 : 0), 0.95 - (i % 3 == 2 ? 0.03 : 0), y, y + 0.14, .plaster, tint: i % 2 == 0 ? Paint.sand : Paint.dryGrass)
            }
            for u in [Float(-0.9), 0, 0.9] { p.box(u - 0.04, u + 0.04, 0.04, 0.96, 0.16, 1.14, .wood, tint: 0, solid: false) }
        }
        return true
    }

    /// A pallet of cement bags (the game's model), 1.2 x 0.9 x 1.1 m. Chest-high cover.
    @discardableResult
    static func cementBags(_ p: Placer, gap: Float = 0.45) -> Bool {
        guard p.reserve(-0.6, 0.6, 0, 0.9, gap: gap) else { return false }
        pallet(p, -0.6, 0.6, 0.0, 0.9)
        core(p, -0.5, 0.5, 0.1, 0.8, 1.1)
        for k in 0..<5 {
            for i in 0..<2 {
                p.prop("cement_bag", -0.25 + Float(i) * 0.5, 0.45, y: 0.16 + Float(k) * 0.19, yaw: (k % 2 == 0 ? 1.5708 : 0) + (i == 0 ? 0.06 : -0.05))
            }
        }
        return true
    }

    /// A mini excavator seen side-on: 4.4 long (the arm points +u) by 2.1 wide, 2.55 m to the cab roof. The cab and body
    /// are solid cover; the boom and stick are only for looks. Footprint 4.6 x 2.2.
    @discardableResult
    static func miniExcavator(_ p: Placer, gap: Float = 0.45) -> Bool {
        guard p.reserve(-2.3, 2.3, 0, 2.2, gap: gap) else { return false }
        let yel: UInt8 = Paint.yellow
        // Built with the arm along w and x to the right, then turned: u = w - 2.2, v = 1.1 - x.
        func B(_ x0: Float, _ x1: Float, _ w0: Float, _ w1: Float, _ y0: Float, _ y1: Float, _ mat: CityMat, _ tint: UInt8 = 0, solid: Bool = true, sunk: Bool = false) {
            p.box(w0 - 2.2, w1 - 2.2, 1.1 - x1, 1.1 - x0, sunk ? base(p) : y0, y1, mat, tint: tint, solid: solid,
                  flags: sunk && !p.interior ? p.defaultFlags | CityBox.noBottom : nil)
        }
        func M(_ x: Float, _ y: Float, _ w: Float) -> float3 { float3(w - 2.2, y, 1.1 - x) }
        for a in [Float(-1.0), 0.45] {
            B(a, a + 0.55, 0.2, 2.8, 0, 0.55, .asphalt, Paint.tar, sunk: true)
            B(a + 0.1, a + 0.45, 0.25, 2.75, 0.55, 0.62, .steel, Paint.grey, solid: false)
        }
        B(-0.55, 0.55, 0.4, 2.6, 0.3, 0.68, .steel, Paint.grey)
        B(-1.05, 1.05, 2.85, 3.0, 0.05, 0.62, .white, yel)
        B(-0.95, 0.95, 0.0, 2.0, 0.68, 1.5, .white, yel)
        B(-0.9, 0.9, 0.0, 0.55, 1.5, 1.62, .white, Paint.light, solid: false)
        // cab on the right (toward -v), glass all round
        B(0.05, 0.95, 1.05, 2.0, 1.5, 1.56, .white, yel)
        B(0.05, 0.95, 1.05, 2.0, 2.5, 2.58, .white, yel)
        for (x, w) in [(Float(0.05), Float(1.05)), (0.9, 1.05), (0.05, 1.95), (0.9, 1.95)] { B(x, x + 0.05, w, w + 0.05, 1.56, 2.5, .white, yel, solid: false) }
        B(0.1, 0.9, 1.97, 2.0, 1.62, 2.46, .white, Paint.darkGlass, solid: false)
        B(0.92, 0.95, 1.1, 1.95, 1.62, 2.46, .white, Paint.darkGlass, solid: false)
        B(0.05, 0.08, 1.1, 1.95, 1.62, 2.46, .white, Paint.darkGlass, solid: false)
        p.box(-1.15, -0.2, 0.15, 1.05, 1.5, 2.55, .concrete, flags: CityBox.solid | CityBox.hidden)
        // boom, stick, bucket and rams
        p.beam(M(-0.55, 1.1, 1.9), M(-0.55, 2.35, 3.3), radius: 0.11, .white, tint: yel)
        p.beam(M(-0.55, 2.35, 3.3), M(-0.55, 0.9, 4.1), radius: 0.08, .white, tint: yel)
        p.beam(M(-0.55, 1.3, 1.5), M(-0.55, 2.0, 2.9), radius: 0.035, .iron)
        p.beam(M(-0.55, 2.55, 2.9), M(-0.55, 1.5, 3.7), radius: 0.035, .iron)
        B(-0.9, -0.2, 3.85, 4.3, 0.35, 1.0, .steel, Paint.grey)
        return true
    }

    // MARK: wrecks

    private static func wreckLook(_ colour: Colour, burnt: Bool) -> (CityMat, UInt8) {
        burnt ? (.wagon, Paint.tar) : colour.look
    }

    /// A burnt-out car, side toward +v (nose at +u): no wheels on one side, hood and trunk standing open, no glass.
    /// 4.6 x 1.85 m, 1.45 m to the roof: chest-high cover you can see into. `burnt` false keeps the paint.
    @discardableResult
    static func carWreck(_ p: Placer, colour: Colour = .rust, burnt: Bool = true, variant: Int = 0, gap: Float = 0.45) -> Bool {
        guard p.reserve(-2.3, 2.3, 0, 1.85, gap: gap) else { return false }
        // Drawn as one of the city's cars, burnt out (the nose at +u), of the same size.
        let cars: [(String, float3)] = [("veh_sedan_a", float3(0.96, 1.12, 1.06)), ("veh_sedan_b", float3(0.94, 1.08, 1.04)),
                                        ("veh_suv_a", float3(0.92, 0.95, 1.12)), ("veh_hatchback_b", float3(1.02, 1.08, 1.12))]
        let car = cars[Int(p.look(1) * Float(cars.count)) % cars.count]
        p.dressed(Dressing(car.0, 0, 0.925, turn: 3, scale: car.1, yaw: (p.look(2) - 0.5) * 0.05, paint: p.pick(DressPaint.cars), burnt: burnt)) {
            let (m, t) = wreckLook(colour, burnt: burnt)
            core(p, -2.2, 2.2, 0.08, 1.77, 0.2)
            p.box(-2.2, 2.2, 0.06, 1.79, 0.2, 0.78, m, tint: t)
            // wheels left: front and back on the +v side, one on the -v side depending on the variant
            let wheels: [(Float, Float)] = [(1.4, 1.6), (-1.35, 1.6), (variant % 2 == 0 ? 1.4 : -1.35, 0.0)]
            for (u, v) in wheels {
                p.box(u - 0.33, u + 0.33, v, v + 0.25, 0, 0.66, .metal, tint: Paint.tar, solid: false)
            }
            // engine bay, hood standing up at the windscreen
            p.box(1.1, 2.0, 0.35, 1.5, 0.78, 1.0, .iron, tint: 0)
            p.box(0.92, 0.98, 0.06, 1.79, 0.78, 1.55, m, tint: t)
            // trunk lid up
            p.box(-2.2, -2.14, 0.06, 1.79, 0.78, 1.45, m, tint: t)
            // cabin: roof on pillars, seats, no glass
            p.box(-1.1, 0.95, 0.1, 1.75, 1.4, 1.46, m, tint: t)
            for (u, w) in [(Float(0.86), Float(0.09)), (-0.15, 0.08), (-1.1, 0.08)] {
                for v in [Float(0.1), 1.67] { p.box(u, u + w, v, v + 0.08, 0.78, 1.4, m, tint: t, solid: false) }
            }
            p.box(-0.85, -0.45, 0.3, 1.5, 0.78, 1.2, .asphalt, tint: Paint.tar, solid: false)
            p.box(0.05, 0.4, 0.3, 1.5, 0.78, 1.15, .asphalt, tint: Paint.tar, solid: false)
            core(p, -1.05, 0.9, 0.1, 1.75, 1.46)
            // bumpers
            p.box(2.12, 2.3, 0.15, 1.7, 0.22, 0.5, .steel, tint: Paint.grey, solid: false)
            p.box(-2.3, -2.12, 0.15, 1.7, 0.22, 0.5, .steel, tint: Paint.grey, solid: false)
        }
        return true
    }

    /// A car rolled onto its side, underside toward +v (axles, exhaust, wheels) and roof against v = 0. 4.6 long, 1.7 deep,
    /// 1.85 m high: a solid slab of tall cover.
    @discardableResult
    static func carFlipped(_ p: Placer, colour: Colour = .rust, burnt: Bool = false, gap: Float = 0.45) -> Bool {
        guard p.reserve(-2.3, 2.3, 0, 1.75, gap: gap) else { return false }
        p.dressed(Dressing("veh_sedan_c", 0, 1.7, y: 0.90, turn: 3, scale: float3(0.93, 1.02, 1.03), roll: -1.53, paint: p.pick(DressPaint.cars), burnt: burnt)) {
            let (m, t) = wreckLook(colour, burnt: burnt)
            gb(p, -2.2, 2.2, 0.04, 1.42, 1.8, m, t)
            // the up-turned side: window strip with pillars
            p.box(-1.05, 0.95, 0.14, 0.62, 1.8, 1.81, .white, tint: Paint.darkGlass, solid: false)
            for u in [Float(-1.05), -0.1, 0.87] { p.box(u, u + 0.08, 0.12, 0.64, 1.8, 1.815, m, tint: t, solid: false) }
            // underside: pan, wheels, axles, exhaust
            p.box(-2.15, 2.15, 1.42, 1.5, 0.12, 1.68, .steel, tint: Paint.grey, solid: false)
            for (u, y) in [(Float(1.4), Float(0.1)), (-1.35, 0.1), (1.4, 1.08), (-1.35, 1.08)] {
                p.box(u - 0.33, u + 0.33, 1.5, 1.74, y, y + 0.62, .metal, tint: Paint.tar, solid: false)
            }
            p.beam(float3(1.4, 0.4, 1.5), float3(1.4, 1.4, 1.5), radius: 0.04, .iron)
            p.beam(float3(-1.35, 0.4, 1.5), float3(-1.35, 1.4, 1.5), radius: 0.04, .iron)
            p.beam(float3(-2.0, 0.9, 1.55), float3(0.6, 0.9, 1.55), radius: 0.045, .iron)
        }
        return true
    }

    /// A burnt-out box truck, side toward +v, cab at +u: cargo box 4.3 m long and 2.6 m high on a chassis. 6.7 x 2.5 m.
    /// Tall cover, one big slab of it.
    @discardableResult
    static func truckWreck(_ p: Placer, colour: Colour = .white, burnt: Bool = true, gap: Float = 0.45) -> Bool {
        guard p.reserve(-3.4, 3.4, 0, 2.5, gap: gap) else { return false }
        let q = p.look(1) < 0.5
        p.dressed(Dressing(q ? "veh_truck_q" : "veh_truck_r", 0, 1.25, turn: 3, scale: q ? float3(0.94, 1.08, 0.885) : float3(1.04, 1.28, 0.97), burnt: true)) {
            let (m, t) = wreckLook(colour, burnt: burnt)
            core(p, -3.3, 3.3, 0.1, 2.4, 0.4)
            p.box(-3.3, 3.3, 0.15, 2.35, 0.3, 0.75, .steel, tint: Paint.tar)
            // cargo box with ribs and a half-open rear door
            p.box(-3.3, 1.0, 0.05, 2.45, 0.75, 3.1, m, tint: t)
            var u: Float = -2.9
            while u < 0.9 {
                p.box(u, u + 0.07, 2.45, 2.48, 0.8, 3.05, .metal, tint: Paint.tar, solid: false)
                u += 0.85
            }
            p.box(-3.33, -3.3, 0.35, 2.15, 0.85, 2.25, .metal, tint: Paint.tar, solid: false)
            // cab: crushed, no glass
            p.box(1.15, 3.3, 0.1, 2.4, 0.75, 1.5, m, tint: t)
            p.box(1.15, 2.4, 0.1, 2.4, 1.5, 2.15, m, tint: t)
            for (a, v) in [(Float(1.15), Float(0.1)), (2.3, 0.1), (1.15, 2.3), (2.3, 2.3)] {
                p.box(a, a + 0.1, v, v + 0.1, 1.5, 2.15, m, tint: t, solid: false)
            }
            p.box(1.3, 2.3, 0.2, 2.3, 1.5, 1.9, .asphalt, tint: Paint.tar, solid: false)
            p.box(3.25, 3.4, 0.25, 2.25, 0.3, 0.6, .steel, tint: Paint.grey, solid: false)
            for (cu, v) in [(Float(2.6), Float(2.3)), (-1.9, 2.3), (-0.8, 2.3)] {
                p.box(cu - 0.45, cu + 0.45, v, v + 0.2, 0, 0.9, .metal, tint: Paint.tar, solid: false)
            }
        }
        return true
    }

    // MARK: pieces by name

    /// Every piece in one list, so a section can say what it wants (`KitCover.place(.dumpster, ctx, x, z, turn: 0)`)
    /// and the arrangements can pick from tables. `size` is the footprint's half width and depth.
    enum Piece: CaseIterable {
        case sandbagWall, sandbagWallLow, sandbagNest, sandbagPile
        case jersey, jerseyTall, blocks, blocksTall, hesco, hescoDouble, blastWall, hedgehog, teeth
        case barricade, waterBarrier, drums, cones
        case container, containerLong, containerOpen, containerStack, dumpster, dumpsterOpen, skip, trash
        case crates, cratesBig, ammo, hay, drumStack, tires, tireWall
        case lowWall, lowWallTall, brokenWall, rubble
        case scaffold, scaffoldSheeted, hoarding, toilet, office, pile, culvert, spool, bricks, lumber, cement, excavator
        case carWreck, carFlipped, truckWreck

        /// Half width (u) and depth (v) of the default footprint.
        var size: (hw: Float, depth: Float) {
            switch self {
            case .sandbagWall: return (1.5, 0.62)
            case .sandbagWallLow: return (1.0, 0.62)
            case .sandbagNest: return (1.7, 2.4)
            case .sandbagPile: return (0.8, 0.9)
            case .jersey, .jerseyTall: return (1.5, 0.6)
            case .blocks: return (1.8, 0.6)
            case .blocksTall: return (1.2, 0.6)
            case .hesco: return (1.6, 1.07)
            case .hescoDouble: return (1.07, 1.07)
            case .blastWall: return (1.2, 1.5)
            case .hedgehog: return (0.7, 1.4)
            case .teeth: return (2.7, 2.4)
            case .barricade: return (1.0, 0.7)
            case .waterBarrier: return (2.78, 0.5)
            case .drums: return (1.35, 0.6)
            case .cones: return (1.05, 0.5)
            // (On the ground every container is a long one: `shippingContainer`.)
            case .container: return (6.1, 2.44)
            case .containerLong: return (6.1, 2.44)
            case .containerOpen: return (1.3, 13.44)
            case .containerStack: return (6.9, 2.44)
            case .dumpster, .dumpsterOpen: return (1.0, 1.3)
            case .skip: return (1.85, 1.85)
            case .trash: return (1.1, 1.3)
            case .crates: return (1.5, 1.0)
            case .cratesBig: return (2.0, 1.0)
            case .ammo: return (1.4, 0.75)
            case .hay: return (1.8, 0.8)
            case .drumStack: return (0.93, 0.64)
            case .tires: return (0.35, 0.7)
            case .tireWall: return (1.75, 0.7)
            case .lowWall, .lowWallTall: return (2.0, 0.4)
            case .brokenWall: return (2.25, 1.0)
            case .rubble: return (1.3, 2.08)
            case .scaffold, .scaffoldSheeted: return (3.1, 1.2)
            case .hoarding: return (2.4, 0.5)
            case .toilet: return (0.6, 1.2)
            case .office: return (3.0, 3.3)
            case .pile: return (1.4, 2.6)
            case .culvert: return (1.4, 1.4)
            case .spool: return (0.78, 1.56)
            case .bricks: return (0.6, 1.0)
            case .lumber: return (1.2, 1.0)
            case .cement: return (0.6, 0.9)
            case .excavator: return (2.3, 2.2)
            case .carWreck: return (2.3, 1.85)
            case .carFlipped: return (2.3, 1.75)
            case .truckWreck: return (3.4, 2.5)
            }
        }

        /// Roughly how high it stands (m): 0.7 or less is low cover, up to 1.4 chest high (crouch behind), 1.8 or more full cover.
        var height: Float {
            switch self {
            case .sandbagWallLow, .sandbagPile, .cones, .tires: return 0.6
            case .jersey, .waterBarrier, .drums, .teeth, .trash: return 0.9
            case .jerseyTall, .sandbagWall, .sandbagNest, .hesco, .barricade, .ammo, .hedgehog, .dumpster, .dumpsterOpen, .skip, .tireWall, .drumStack,
                 .lowWall, .rubble, .culvert, .spool, .bricks, .lumber, .cement, .pile, .blocks, .hay:
                return 1.2
            case .carWreck: return 1.45
            case .crates, .blocksTall, .lowWallTall, .brokenWall, .carFlipped, .cratesBig: return 1.9
            case .container, .containerLong, .containerOpen: return 2.9
            case .hoarding, .toilet, .office, .excavator, .hescoDouble: return 2.6
            case .blastWall, .truckWreck: return 3.2
            case .containerStack: return 5.8
            case .scaffold, .scaffoldSheeted: return 5.0
            }
        }
    }

    private static let containerColours: [Colour] = [.rust, .rust, .blue, .green, .orange, .grey]
    private static let dumpsterColours: [Colour] = [.green, .green, .blue, .rust, .grey]

    /// Builds a piece with its default options on a placer (back at v = 0, centred on u = 0). `variant` varies colour and
    /// details deterministically. Returns whether it fit.
    @discardableResult
    static func build(_ piece: Piece, _ p: Placer, variant: Int = 0, gap: Float = 0.45) -> Bool {
        let v = abs(variant)
        switch piece {
        case .sandbagWall: return sandbagWall(p, length: 3.0, height: 1.1, variant: v, gap: gap)
        case .sandbagWallLow: return sandbagWall(p, length: 2.0, height: 0.5, variant: v, gap: gap)
        case .sandbagNest: return sandbagNest(p, variant: v, gap: gap)
        case .sandbagPile: return sandbagPile(p, variant: v, gap: gap)
        case .jersey: return jerseyBarrier(p, length: 3.0, gap: gap)
        case .jerseyTall: return jerseyBarrier(p, length: 3.0, tall: true, gap: gap)
        case .blocks: return concreteBlocks(p, length: 3.6, courses: 2, variant: v, gap: gap)
        case .blocksTall: return concreteBlocks(p, length: 2.4, courses: 3, variant: v, gap: gap)
        case .hesco: return hescoWall(p, cells: 3, gap: gap)
        case .hescoDouble: return hescoWall(p, cells: 2, double: true, gap: gap)
        case .blastWall: return blastWall(p, length: 2.4, gap: gap)
        case .hedgehog: return czechHedgehog(p, gap: gap)
        case .teeth: return dragonsTeeth(p, count: 4, rows: 2, gap: gap)
        case .barricade: return roadBarricade(p, gap: gap)
        case .waterBarrier: return waterBarrier(p, count: 3, gap: gap)
        case .drums: return trafficDrums(p, count: 3, gap: gap)
        case .cones: return trafficCones(p, count: 3, gap: gap)
        case .container: return shippingContainer(p, length: 6.06, colour: containerColours[v % containerColours.count], gap: gap)
        case .containerLong: return shippingContainer(p, length: 12.19, colour: containerColours[v % containerColours.count], gap: gap)
        case .containerOpen: return containerOpen(p, colour: containerColours[v % containerColours.count], gap: gap)
        case .containerStack: return containerStack(p, levels: 2 + v % 2, colour: containerColours[v % containerColours.count], colour2: containerColours[(v / 3 + 2) % containerColours.count], gap: gap)
        case .dumpster: return dumpster(p, colour: dumpsterColours[v % dumpsterColours.count], gap: gap)
        case .dumpsterOpen: return dumpster(p, colour: dumpsterColours[v % dumpsterColours.count], open: true, gap: gap)
        case .skip: return skip(p, colour: [Colour.orange, .blue, .green, .yellow][v % 4], filled: v % 3 != 0, variant: v, gap: gap)
        case .trash: return trashPile(p, variant: v, gap: gap)
        case .crates: return crateStack(p, cols: 2 + v % 2, rows: 2, variant: v, gap: gap)
        case .cratesBig: return crateStack(p, cols: 4, rows: 3, variant: v, gap: gap)
        case .ammo: return ammoCrateStack(p, cols: 2, layers: 3, gap: gap)
        case .hay: return hayBales(p, length: 3.6, courses: 2, gap: gap)
        case .drumStack: return drumBarricade(p, cols: 3, rows: 2, gap: gap)
        case .tires: return tireStack(p, count: 3 + v % 3, gap: gap)
        case .tireWall: return tireWall(p, length: 3.5, height: 4, gap: gap)
        case .lowWall: return lowWall(p, length: 4.0, height: 1.0, style: [WallStyle.brick, .stucco, .block, .stone][v % 4], gap: gap)
        case .lowWallTall: return lowWall(p, length: 4.0, height: 1.3, style: [WallStyle.stucco, .brick, .block][v % 3], gap: gap)
        case .brokenWall: return brokenWall(p, length: 4.5, style: [WallStyle.brick, .block, .stucco][v % 3], variant: v, gap: gap)
        case .rubble: return rubblePile(p, size: 2.6, variant: v, gap: gap)
        case .scaffold: return scaffolding(p, bays: 2, levels: 2, gap: gap)
        case .scaffoldSheeted: return scaffolding(p, bays: 2, levels: 3, sheeted: true, gap: gap)
        case .hoarding: return hoarding(p, length: 4.8, gap: gap)
        case .toilet: return portaToilet(p, colour: [Colour.blue, .green, .white][v % 3], gap: gap)
        case .office: return siteOffice(p, gap: gap)
        case .pile: return materialPile(p, kind: [PileKind.sand, .gravel, .soil][v % 3], gap: gap)
        case .culvert: return culvertRings(p, count: 2, gap: gap)
        case .spool: return cableSpool(p, gap: gap)
        case .bricks: return brickPallet(p, gap: gap)
        case .lumber: return lumberStack(p, gap: gap)
        case .cement: return cementBags(p, gap: gap)
        case .excavator: return miniExcavator(p, gap: gap)
        case .carWreck: return carWreck(p, colour: [Colour.rust, .blue, .grey, .green][v % 4], burnt: v % 3 != 1, variant: v, gap: gap)
        case .carFlipped: return carFlipped(p, colour: [Colour.rust, .blue, .grey][v % 3], burnt: v % 2 == 0, gap: gap)
        case .truckWreck: return truckWreck(p, colour: [Colour.white, .blue, .rust][v % 3], burnt: v % 2 == 0, gap: gap)
        }
    }

    /// Places a piece centred on a world point outdoors, `turn` quarter turns (0 faces +z, 1 -x, 2 -z, 3 +x), on the
    /// section's ground. The piece's front (+v) faces the way `turn` says. Returns whether it fit.
    @discardableResult
    static func place(_ piece: Piece, _ ctx: DecorContext, _ x: Float, _ z: Float, turn: Int, variant: Int = 0, gap: Float = 0.45) -> Bool {
        let p = ctx.outdoors(x, z, turn: turn).moved(0, -piece.size.depth / 2)
        return build(piece, p, variant: variant, gap: gap)
    }

    // MARK: arrangement plumbing

    /// Where an arrangement puts things: the section's ground in the game, a slot of the gallery in the pictures.
    private final class Site {
        var rng: SplitMix
        let make: (Float, Float, Int) -> Placer
        let roads: (Bool) -> Bool

        init(rng: SplitMix, make: @escaping (Float, Float, Int) -> Placer, roads: @escaping (Bool) -> Bool) {
            self.rng = rng
            self.make = make
            self.roads = roads
        }

        convenience init(_ ctx: DecorContext) {
            self.init(rng: ctx.rng, make: { ctx.outdoors($0, $1, turn: $2) }, roads: { on in
                let was = ctx.space.allowRoad
                ctx.space.allowRoad = on
                return was
            })
        }

        /// A site on a gallery slot: the placer's area (the slot's rectangle) answers for what is free.
        convenience init(slot p: Placer, seed: UInt64) {
            let b = p.b, y = p.origin.y, area = p.area
            self.init(rng: SplitMix(seed), make: { x, z, turn in Placer(b, origin: float3(x, y, z), facing: turn, area: area, interior: false) }, roads: { _ in false })
        }

        func f(_ a: Float, _ b: Float) -> Float { rng.range(a, b) }
        func i(_ n: Int) -> Int { rng.int(n) }
        func chance(_ p: Float) -> Bool { rng.chance(p) }
        func pick(_ t: [(Piece, Int)]) -> Piece {
            var k = rng.int(t.reduce(0) { $0 + $1.1 })
            for (piece, w) in t {
                if k < w { return piece }
                k -= w
            }
            return t[0].0
        }

        /// A piece centred at a point, front toward `turn`.
        @discardableResult
        func put(_ piece: Piece, _ x: Float, _ z: Float, turn: Int, gap: Float = 0.45) -> Bool {
            KitCover.build(piece, make(x, z, turn).moved(0, -piece.size.depth / 2), variant: rng.int(1000), gap: gap)
        }
    }

    private static func run<T>(_ ctx: DecorContext, _ body: (Site) -> T) -> T {
        let s = Site(ctx)
        defer { ctx.rng = s.rng }
        return body(s)
    }

    private static func turn(_ d: float2) -> Int { Placer.turn(facing: d) }

    // MARK: arrangements: barricades

    enum BarrierKind { case jersey, jerseyTall, sandbag, blocks, hesco, lowWall, hay, tires, water, mixed }

    /// A line of barriers from `a` to `b` (world x, z): runs of up to `runLength` metres with `gapWidth` m openings
    /// between them so people can still cross (set `gapWidth` to 0 for a solid wall; pieces then only touch). Pieces are
    /// axis-aligned, so a diagonal line steps along its dominant axis. `onRoad` allows placing on roads (a roadblock).
    /// Returns how many runs were built.
    @discardableResult
    static func barricadeLine(_ ctx: DecorContext, from a: float2, to b: float2, kind: BarrierKind = .jersey, runLength: Float = 9, gapWidth: Float = 2.0, onRoad: Bool = false) -> Int {
        run(ctx) { barricades($0, a, b, kind, runLength, gapWidth, onRoad) }
    }

    private static func barricades(_ s: Site, _ a: float2, _ b: float2, _ kind: BarrierKind, _ runLength: Float, _ gapWidth: Float, _ onRoad: Bool) -> Int {
        let d = b - a, len = simd_length(d)
        guard len > 1.5 else { return 0 }
        let dir = d / len
        let alongX = abs(dir.x) >= abs(dir.y)
        let t = alongX ? 0 : 1
        let was = onRoad ? s.roads(true) : false
        defer { if onRoad { _ = s.roads(was) } }
        var placed = 0
        var pos: Float = 0
        let maxRun: Float = kind == .hesco ? 8.4 : 12
        let runL = max(2.0, min(runLength, maxRun))
        while pos < len - 1.2 {
            let L = min(runL, len - pos)
            if L >= 1.4 {
                let c = a + dir * (pos + L / 2)
                var k = kind
                if k == .mixed { k = [BarrierKind.jersey, .sandbag, .blocks, .hesco, .water][s.i(5)] }
                let depth: Float
                switch k {
                case .jersey, .jerseyTall, .blocks: depth = 0.6
                case .sandbag: depth = 0.62
                case .hesco: depth = 1.07
                case .lowWall: depth = 0.4
                case .hay: depth = 0.8
                case .tires: depth = 0.7
                default: depth = 0.5
                }
                let p = s.make(c.x, c.y, t).moved(0, -depth / 2)
                let g: Float = 0.25
                let ok: Bool
                switch k {
                case .jersey: ok = jerseyBarrier(p, length: L, gap: g)
                case .jerseyTall: ok = jerseyBarrier(p, length: L, tall: true, gap: g)
                case .sandbag: ok = sandbagWall(p, length: L, height: 1.1, variant: s.i(3), gap: g)
                case .blocks: ok = concreteBlocks(p, length: L, courses: 2, variant: s.i(100), gap: g)
                case .hesco: ok = hescoWall(p, cells: max(1, Int(L / 1.07)), gap: g)
                case .lowWall: ok = lowWall(p, length: L, height: 1.0, style: [WallStyle.brick, .stucco, .block][s.i(3)], gap: g)
                case .hay: ok = hayBales(p, length: L, courses: 2, gap: g)
                case .tires: ok = tireWall(p, length: L, height: 3, gap: g)
                default: ok = waterBarrier(p, count: max(1, Int(L / 1.85)), gap: g)
                }
                if ok { placed += 1 }
            }
            pos += L + gapWidth
        }
        return placed
    }

    /// A defensive position at a point: a sandbag nest facing `turn`, sandbag wings, ammo crates and drums behind it, a
    /// hedgehog or two in front. 8 x 8 m or so. Returns the number of pieces built (0 when the ground is not free).
    @discardableResult
    static func sandbagPosition(_ ctx: DecorContext, at c: float2, turn t: Int) -> Int {
        run(ctx) { position($0, c, t) }
    }

    private static func position(_ s: Site, _ c: float2, _ t: Int) -> Int {
        let base = s.make(c.x, c.y, t)
        // the nest first: no nest, no position
        guard sandbagNest(base.moved(0, -1.0), variant: s.i(3), gap: 0.5) else { return 0 }
        var n = 1
        let fw = base.forward, rt = base.right
        func at(_ u: Float, _ v: Float) -> Placer { s.make(c.x + rt.x * u + fw.x * v, c.y + rt.y * u + fw.y * v, t) }
        if sandbagWall(at(-3.4, -0.9), length: 2.0, height: 0.9, variant: s.i(3), gap: 0.4) { n += 1 }
        if sandbagWall(at(3.4, -0.9), length: 2.0, height: 0.9, variant: s.i(3), gap: 0.4) { n += 1 }
        if ammoCrateStack(at(-1.4, -3.0), cols: 2, layers: 3, gap: 0.4) { n += 1 }
        if drumBarricade(at(2.0, -2.7), cols: 2, rows: 2, gap: 0.4) { n += 1 }
        if czechHedgehog(at(-2.4, 3.2), gap: 0.4) { n += 1 }
        if czechHedgehog(at(2.4, 3.8), gap: 0.4) { n += 1 }
        if s.chance(0.6), sandbagPile(at(0, 4.5), variant: s.i(3), gap: 0.4) { n += 1 }
        return n
    }

    // MARK: arrangements: scatter

    private static let alleyTable: [(Piece, Int)] = [(.dumpster, 4), (.dumpsterOpen, 1), (.trash, 3), (.crates, 2), (.drumStack, 1), (.tires, 1), (.rubble, 1), (.cratesBig, 1)]

    /// Dresses an alley or a back lane from `a` to `b` (world x, z): dumpsters, garbage heaps, crates and drums pushed
    /// against both walls, nothing in the middle. `width` is the clear width between the walls (the arrangement finds the
    /// wall itself, within about 1.5 m of where you say), `density` 0.5...2. Needs at least 3.5 m between the walls to
    /// put anything on both sides. Returns the pieces built.
    @discardableResult
    static func dressAlley(_ ctx: DecorContext, from a: float2, to b: float2, width: Float = 5.0, density: Float = 1.0) -> Int {
        run(ctx) { alley($0, a, b, width, density) }
    }

    private static func alley(_ s: Site, _ a: float2, _ b: float2, _ width: Float, _ density: Float) -> Int {
        let d = b - a, len = simd_length(d)
        guard len > 3 else { return 0 }
        let dir = d / len, nrm = float2(-dir.y, dir.x)
        var placed = 0
        let half = max(width, 2.4) / 2
        for side: Float in [-1, 1] {
            // narrow lanes: heaps and crates only, and only on one side per stretch
            var pos = s.f(0.5, 2.5)
            while pos < len - 1.0 {
                let table: [(Piece, Int)] = width < 3.6 ? [(.trash, 3), (.crates, 2), (.tires, 1)] : alleyTable
                let piece = s.pick(table)
                let c = a + dir * pos
                let inward = nrm * -side
                let t = turn(inward)
                var done = false
                var lat = half + 0.6
                while lat > max(0.5, half - 1.9) && !done {
                    let w = c + nrm * (side * lat)
                    done = KitCover.build(piece, s.make(w.x, w.y, t), variant: s.i(1000), gap: 0.5)
                    lat -= 0.4
                }
                if done {
                    placed += 1
                    pos += piece.size.hw * 2 + s.f(1.0, 4.0) / max(0.4, density)
                } else {
                    pos += 1.2
                }
            }
        }
        return placed
    }

    enum ClusterStyle { case urban, military, construction, junk, mixed }

    private static func table(_ style: ClusterStyle) -> [Piece] {
        switch style {
        case .urban: return [.jersey, .crates, .dumpster, .lowWall, .lowWallTall, .waterBarrier, .container, .cratesBig, .trash, .jerseyTall]
        case .military: return [.sandbagWall, .sandbagNest, .hesco, .blocks, .ammo, .hedgehog, .tireWall, .jerseyTall, .sandbagWall, .blocksTall]
        case .construction: return [.pile, .culvert, .lumber, .bricks, .cement, .spool, .toilet, .skip, .jersey, .hoarding, .crates]
        case .junk: return [.carWreck, .carFlipped, .tireWall, .rubble, .drumStack, .trash, .dumpster, .brokenWall, .tires, .truckWreck]
        case .mixed: return table(.urban) + table(.military) + table(.construction) + table(.junk)
        }
    }

    /// A fight pocket: cover pieces on a ring around `c` (world x, z) facing outward, open ground in the middle and lanes
    /// between them. `radius` 5...20 m, `density` 0.5...2 scales how many (about 0.09 pieces per square metre of the disc at 1). Returns the pieces built.
    @discardableResult
    static func cluster(_ ctx: DecorContext, at c: float2, radius: Float, density: Float = 1.0, style: ClusterStyle = .mixed) -> Int {
        run(ctx) { ring($0, c, radius, density, style) }
    }

    private static func ring(_ s: Site, _ c: float2, _ radius: Float, _ density: Float, _ style: ClusterStyle) -> Int {
        let r = max(radius, 5)
        let n = max(3, Int((r * r * 0.09 * density).rounded()))
        let pool = table(style)
        let a0 = s.f(0, 2 * .pi)
        var placed = 0
        for i in 0..<n {
            let ang = a0 + (Float(i) + s.f(-0.25, 0.25)) / Float(n) * 2 * .pi
            let out = float2(cos(ang), sin(ang))
            let rr = r * s.f(0.5, 1.0)
            let piece = pool[s.i(pool.count)]
            for attempt in 0..<4 {
                let jit = float2(s.f(-1, 1), s.f(-1, 1)) * Float(attempt) * 0.9
                let pos = c + out * rr + jit
                if s.put(piece, pos.x, pos.y, turn: turn(out), gap: 0.9) {
                    placed += 1
                    break
                }
            }
        }
        return placed
    }

    /// Scatters pieces over a rectangle of ground: each wanted piece gets up to `tries` random spots. Used by the lots.
    private static func scatter(_ s: Site, _ r: WRect, _ wanted: [(Piece, Int)], tries: Int = 24, gap: Float = 1.0) -> Int {
        var placed = 0
        for (piece, count) in wanted {
            for _ in 0..<count {
                let m = max(piece.size.hw, piece.size.depth) * 0.5 + 0.3
                guard r.x1 - r.x0 > m * 2, r.z1 - r.z0 > m * 2 else { continue }
                for _ in 0..<tries {
                    let x = s.f(r.x0 + m, r.x1 - m), z = s.f(r.z0 + m, r.z1 - m)
                    if s.put(piece, x, z, turn: s.i(4), gap: gap) {
                        placed += 1
                        break
                    }
                }
            }
        }
        return placed
    }

    /// A building site on a rectangle of ground (world coordinates): a hoarding fence round most of the edge with gaps to
    /// get in, a site trailer, toilets, a skip, an excavator, scaffolding, piles of sand, pipes, pallets of bricks, timber
    /// and cement, jersey barriers. Scales with the area (works from about 14 x 14 m up). Returns the pieces built.
    @discardableResult
    static func constructionSite(_ ctx: DecorContext, rect: WRect, fenced: Bool = true) -> Int {
        run(ctx) { site($0, rect, fenced) }
    }

    private static func site(_ s: Site, _ rect: WRect, _ fenced: Bool) -> Int {
        let r = rect.inset(1.0)
        let w = r.x1 - r.x0, h = r.z1 - r.z0
        guard w > 10, h > 10 else { return scatter(s, rect, [(.pile, 1), (.crates, 1), (.jersey, 1)]) }
        var placed = 0
        if fenced {
            // hoarding along each edge, facing out, in runs of up to 14.4 m with 2.4 m ways in
            let edges: [(float2, float2, Int)] = [
                (float2(r.x0, r.z0), float2(r.x1, r.z0), 2), (float2(r.x0, r.z1), float2(r.x1, r.z1), 0),
                (float2(r.x0, r.z0), float2(r.x0, r.z1), 1), (float2(r.x1, r.z0), float2(r.x1, r.z1), 3),
            ]
            for (a, b, t) in edges {
                let d = b - a, len = simd_length(d), dir = d / len
                var pos: Float = s.f(0, 2)
                while pos < len - 2.4 {
                    let panels = min(6, max(1, Int((len - pos) / 2.4)))
                    let L = Float(panels) * 2.4
                    let c = a + dir * (pos + L / 2)
                    if hoarding(s.make(c.x, c.y, t), length: L, paint: s.chance(0.5) ? Paint.orange : Paint.blue, gap: 0.2) { placed += 1 }
                    pos += L + 2.6
                }
            }
        }
        let inner = r.inset(2.0)
        let k = max(0.6, min(4, w * h / 700))
        func n(_ base: Float) -> Int { max(1, Int((base * k).rounded())) }
        placed += scatter(s, inner, [(.office, 1), (.toilet, n(1)), (.skip, n(1)), (.excavator, 1), (.scaffold, n(1)), (.scaffoldSheeted, k > 1.6 ? 1 : 0),
                                     (.pile, n(1.5)), (.culvert, n(1)), (.spool, n(1)), (.bricks, n(1.5)), (.lumber, n(1.5)), (.cement, n(1)),
                                     (.crates, n(1)), (.jersey, n(1.5)), (.container, k > 1.2 ? 1 : 0), (.drumStack, n(1))], tries: 30, gap: 1.2)
        return placed
    }

    /// A shipping container yard on a rectangle of ground: rows of containers one or two or three high with lanes between,
    /// a few open ones to fight inside, a stack with a step-up. Needs about 16 x 12 m. Returns the pieces built.
    @discardableResult
    static func containerYard(_ ctx: DecorContext, rect: WRect) -> Int {
        run(ctx) { yard($0, rect) }
    }

    private static func yard(_ s: Site, _ rect: WRect) -> Int {
        let r = rect.inset(1.0)
        let w = r.x1 - r.x0, h = r.z1 - r.z0
        guard w > 9, h > 7 else { return 0 }
        var placed = 0
        let alongX = w >= h
        // rows run along the longer side, 2.44 m containers with 3.6 m lanes between rows
        let rowStep: Float = 6.2
        let rowCount = max(1, Int(((alongX ? h : w) - 1) / rowStep) + (((alongX ? h : w) - 1).truncatingRemainder(dividingBy: rowStep) > 2.7 ? 1 : 0))
        for row in 0..<rowCount {
            let off = 0.2 + Float(row) * rowStep
            var pos: Float = s.f(0, 1.5)
            let span = alongX ? w : h
            while pos < span - 3.5 {
                let piece = s.pick([(.container, 4), (.containerLong, 2), (.containerStack, 3), (.containerOpen, 1)])
                let (hw, dep) = (piece.size.hw, piece.size.depth)
                // lay it along the row: long side along the rows' direction
                let x: Float, z: Float
                let t: Int
                if piece == .containerOpen {
                    // end-on, opening along the row's lane side: it needs its depth across the row, so only fits in wide rows
                    t = alongX ? (s.chance(0.5) ? 0 : 2) : (s.chance(0.5) ? 1 : 3)
                } else {
                    t = alongX ? (s.chance(0.5) ? 0 : 2) : (s.chance(0.5) ? 1 : 3)
                }
                if alongX {
                    x = r.x0 + pos + hw
                    z = r.z0 + off + (piece == .containerOpen ? dep / 2 : 1.22)
                } else {
                    z = r.z0 + pos + hw
                    x = r.x0 + off + (piece == .containerOpen ? dep / 2 : 1.22)
                }
                if s.put(piece, x, z, turn: t, gap: 0.7) {
                    placed += 1
                    pos += (piece == .containerOpen ? 2.8 : hw * 2) + s.f(1.0, 2.4)
                } else {
                    pos += 2.0
                }
            }
        }
        // a few loose crates, drums and a lone barrier in the lanes' ends
        placed += scatter(s, r, [(.crates, 2), (.drumStack, 1), (.jerseyTall, 1), (.pile, 0)], tries: 16, gap: 1.0)
        return placed
    }

    /// A field of wrecks: burnt cars, a flipped one, a truck, tyres, rubble and garbage in a disc of `radius` (5...25) m
    /// around `c`. Reads as a scrapyard or the aftermath of a fight. Returns the pieces built.
    @discardableResult
    static func wreckField(_ ctx: DecorContext, at c: float2, radius: Float, count: Int = 0) -> Int {
        run(ctx) { wrecks($0, c, radius, count) }
    }

    private static func wrecks(_ s: Site, _ c: float2, _ radius: Float, _ count: Int) -> Int {
        let r = max(radius, 5)
        let n = count > 0 ? count : max(3, Int(r * r * 0.065))
        let table: [(Piece, Int)] = [(.carWreck, 5), (.carFlipped, 2), (.truckWreck, 1), (.tireWall, 2), (.tires, 2), (.rubble, 2), (.trash, 1), (.drumStack, 1), (.brokenWall, 1)]
        var placed = 0
        for _ in 0..<n {
            let piece = s.pick(table)
            for _ in 0..<6 {
                let a = s.f(0, 2 * .pi), d = r * sqrt(s.f(0.02, 1))
                if s.put(piece, c.x + cos(a) * d, c.y + sin(a) * d, turn: s.i(4), gap: 0.9) {
                    placed += 1
                    break
                }
            }
        }
        return placed
    }

    enum LotTheme { case construction, containers, junkyard, military, urban }

    /// Dresses a rectangle of open ground as one of the lot types: a construction site, a container yard, a junkyard of
    /// wrecks, a military position or an urban fight pocket. Returns the pieces built.
    @discardableResult
    static func dressLot(_ ctx: DecorContext, rect: WRect, theme: LotTheme) -> Int {
        switch theme {
        case .construction: return constructionSite(ctx, rect: rect)
        case .containers: return containerYard(ctx, rect: rect)
        case .junkyard:
            let c = rect.center
            return wreckField(ctx, at: c, radius: max(5, min(rect.x1 - rect.x0, rect.z1 - rect.z0) * 0.5))
        case .military: return cluster(ctx, at: rect.center, radius: max(5, min(rect.x1 - rect.x0, rect.z1 - rect.z0) * 0.45), style: .military)
        case .urban: return cluster(ctx, at: rect.center, radius: max(5, min(rect.x1 - rect.x0, rect.z1 - rect.z0) * 0.45), style: .urban)
        }
    }

    // MARK: arrangements: roofs and rooms

    private static let roofTable: [(Piece, Int)] = [(.lowWall, 4), (.crates, 3), (.sandbagWall, 3), (.jersey, 2), (.blocks, 2), (.hay, 1), (.waterBarrier, 1), (.cratesBig, 1), (.drumStack, 1)]

    /// Cover for a flat roof: low walls, crate stacks, sandbag and concrete barriers laid out on a loose grid about 7 m
    /// apart, each turned a random way, leaving lanes and never on the hatch, the stairs or loot (the roof's own keep-clear
    /// areas refuse those). `density` 0.5...2. A roof 14 m or more each way also gets a shipping container. Returns the pieces built.
    @discardableResult
    static func roofCover(_ roof: DecorRoof, _ ctx: DecorContext, density: Float = 1.0) -> Int {
        let inner = roof.record.inner.inset(0.7)
        let s = Site(ctx)
        defer { ctx.rng = s.rng }
        return roofGrid(s, width: inner.width, depth: inner.depth, density: density) { fa, fb, t in ctx.placer(roof, u: fa, v: fb, turn: t) }
    }

    private static func roofGrid(_ s: Site, width: Float, depth: Float, density: Float, at: (Float, Float, Int) -> Placer) -> Int {
        guard width > 4, depth > 4 else { return 0 }
        let spacing: Float = 7.0 / max(0.5, min(density, 2))
        let nu = max(1, Int((width / spacing).rounded())), nv = max(1, Int((depth / spacing).rounded()))
        var placed = 0
        if width >= 14, depth >= 14, s.chance(0.5) {
            let p = at(s.f(0.35, 0.65), s.f(0.35, 0.65), s.i(4)).moved(0, -1.2)
            if shippingContainer(p, colour: containerColours[s.i(containerColours.count)], gap: 1.0) { placed += 1 }
        }
        for j in 0..<nv {
            for i in 0..<nu {
                guard s.chance(0.8) else { continue }
                let fa = (Float(i) + 0.5 + s.f(-0.3, 0.3)) / Float(nu), fb = (Float(j) + 0.5 + s.f(-0.3, 0.3)) / Float(nv)
                let piece = s.pick(roofTable)
                for _ in 0..<3 {
                    let p = at(min(0.95, max(0.05, fa + s.f(-0.05, 0.05))), min(0.95, max(0.05, fb + s.f(-0.05, 0.05))), s.i(4)).moved(0, -piece.size.depth / 2)
                    if build(piece, p, variant: s.i(1000), gap: 1.0) {
                        placed += 1
                        break
                    }
                }
            }
        }
        return placed
    }

    private static let roomTable: [(Piece, Int)] = [(.crates, 4), (.ammo, 2), (.sandbagWall, 2), (.blocks, 2), (.drumStack, 1), (.lumber, 1), (.bricks, 1), (.cement, 1), (.lowWall, 2), (.hay, 1)]

    /// Barricades a room for a fight: crate stacks, sandbag walls, concrete blocks and the like on a loose grid in the
    /// middle of the room, a few low pieces (1 m at most, so nothing blocks a window) against the walls, 0.9 m of lanes round
    /// everything. Works in any room from about 5 x 5 m; `density` 0.5...2. Door, stairs, doorway and loot areas stay
    /// clear (the room's area refuses them). Returns the pieces built. The caller decides whether the room is also furnished.
    @discardableResult
    static func furnishRoom(_ room: DecorRoom, _ ctx: DecorContext, density: Float = 1.0) -> Int {
        let w = room.width, d = room.depth
        guard w >= 4.5, d >= 4.5 else { return 0 }
        let s = Site(ctx)
        defer { ctx.rng = s.rng }
        var placed = 0
        let count = max(1, Int((w * d / 30 * density).rounded()))
        // islands: away from the walls
        for _ in 0..<count {
            let piece = s.pick(roomTable)
            if piece.height > room.height - 0.8 { continue }
            let m = max(piece.size.hw, piece.size.depth) + 1.3
            guard w > m * 2, d > m * 2 else { continue }
            for _ in 0..<6 {
                let fa = s.f(m / w, 1 - m / w), fb = s.f(m / d, 1 - m / d)
                let p = ctx.placer(room, u: fa, v: fb, turn: s.i(4)).moved(0, -piece.size.depth / 2)
                if build(piece, p, variant: s.i(1000), gap: 0.95) {
                    placed += 1
                    break
                }
            }
        }
        // low cover against the walls
        let walls = DecorRoom.Wall.allCases
        for _ in 0..<max(1, Int(Float(count) * 0.8)) {
            let wall = walls[s.i(4)]
            let t = s.f(0.2, 0.8)
            let p = ctx.placer(room, wall: wall, at: t)
            let ok: Bool
            switch s.i(4) {
            case 0: ok = crateStack(p, cols: 2, rows: 1, variant: s.i(100), gap: 0.95)
            case 1: ok = sandbagWall(p, length: 2.4, height: 0.9, variant: s.i(3), gap: 0.95)
            case 2: ok = concreteBlocks(p, length: 2.4, courses: 1, variant: s.i(100), gap: 0.95)
            default: ok = lowWall(p, length: 2.4, height: 0.9, style: .stucco, gap: 0.95)
            }
            if ok { placed += 1 }
        }
        return placed
    }

    // MARK: showcase

    static func showcase(_ g: DecorGallery) {
        showcasePieces(g)
        showcaseArrangements(g)
    }

    private static func showcasePieces(_ g: DecorGallery) {
        func slot(_ name: String, _ w: Float, _ d: Float) -> Placer { g.slot(name, width: w, depth: d, indoor: false) }
        sandbagWall(slot("sandbagWall", 4, 1.4), length: 3.0, height: 1.1)
        sandbagWall(slot("sandbagWall low", 3, 1.4), length: 2.0, height: 0.5, variant: 1)
        sandbagNest(slot("sandbagNest", 4.4, 3.2))
        sandbagPile(slot("sandbagPile", 2.6, 1.6))
        jerseyBarrier(slot("jerseyBarrier", 4.6, 1.4), length: 3.66)
        jerseyBarrier(slot("jerseyBarrier tall", 4, 1.4), length: 3.0, tall: true)
        barrierChicane(slot("barrierChicane", 12, 3), segments: 3)
        concreteBlocks(slot("concreteBlocks", 4.6, 1.4), length: 3.6, courses: 2)
        concreteBlocks(slot("concreteBlocks tall", 3.4, 1.4), length: 2.4, courses: 3, variant: 2)
        hescoWall(slot("hescoWall", 4.4, 2), cells: 3)
        hescoWall(slot("hescoWall double", 3.2, 2), cells: 2, double: true)
        blastWall(slot("blastWall", 3.4, 2.4), length: 2.4)
        czechHedgehog(slot("czechHedgehog", 2.4, 2.4))
        dragonsTeeth(slot("dragonsTeeth", 6, 3.4), count: 4, rows: 2)
        roadBarricade(slot("roadBarricade", 3, 1.6))
        waterBarrier(slot("waterBarrier", 6.6, 1.6), count: 3)
        trafficDrums(slot("trafficDrums", 4, 1.6), count: 3)
        trafficCones(slot("trafficCones", 3.4, 1.4), count: 3)
        shippingContainer(slot("shippingContainer", 13.4, 3.6), colour: .rust)
        shippingContainer(slot("shippingContainer blue", 7.2, 3.4), colour: .blue, open: false)
        containerOpen(slot("containerOpen", 4, 14.6), colour: .green)
        containerStack(slot("containerStack", 15, 3.6), levels: 3)
        dumpster(slot("dumpster", 3, 2), colour: .green)
        dumpster(slot("dumpster open", 3, 2), colour: .blue, open: true)
        skip(slot("skip", 4.2, 2.6), colour: .orange)
        skip(slot("skip empty", 4.2, 2.6), colour: .blue, filled: false)
        trashPile(slot("trashPile", 3, 1.8))
        crateStack(slot("crateStack", 4, 1.6), cols: 3, rows: 2)
        crateStack(slot("crateStack big", 6, 1.6), cols: 5, rows: 3, variant: 3)
        ammoCrateStack(slot("ammoCrateStack", 3.6, 1.2))
        ammoCrateStack(slot("ammoCrateStack tall", 2, 1.2), cols: 1, layers: 4)
        hayBales(slot("hayBales", 4.6, 1.4))
        drumBarricade(slot("drumBarricade", 3.4, 1.4))
        tireStack(slot("tireStack", 2, 1.4), count: 4)
        tireWall(slot("tireWall", 4.4, 1.4), length: 3.5, height: 4)
        lowWall(slot("lowWall brick", 5, 1.2), length: 4, height: 1.0, style: .brick)
        lowWall(slot("lowWall stone", 5, 1.2), length: 4, height: 0.6, style: .stone)
        lowWall(slot("lowWall stucco", 5, 1.2), length: 4, height: 1.2, style: .stucco)
        lowWall(slot("lowWall block", 5, 1.2), length: 4, height: 1.0, style: .block)
        brokenWall(slot("brokenWall", 5.6, 1.4), length: 4.5)
        rubblePile(slot("rubblePile", 3.6, 3.2))
        scaffolding(slot("scaffolding", 8, 2.2), bays: 2, levels: 2)
        scaffolding(slot("scaffolding sheeted", 6, 2.2), bays: 1, levels: 3, sheeted: true)
        hoarding(slot("hoarding", 5.8, 1.4), length: 4.8)
        portaToilet(slot("portaToilet", 2.2, 2))
        siteOffice(slot("siteOffice", 7, 4.2))
        materialPile(slot("materialPile sand", 3.8, 3.4), kind: .sand)
        materialPile(slot("materialPile gravel", 3.8, 3.4), kind: .gravel)
        culvertRings(slot("culvertRings", 4, 2.2), count: 2)
        cableSpool(slot("cableSpool", 2.8, 2.4))
        brickPallet(slot("brickPallet", 2.6, 2))
        lumberStack(slot("lumberStack", 3.6, 2))
        cementBags(slot("cementBags", 2.6, 1.8))
        miniExcavator(slot("miniExcavator", 5.6, 3.2))
        carWreck(slot("carWreck", 5.6, 2.8))
        carWreck(slot("carWreck blue", 5.6, 2.8), colour: .blue, burnt: false, variant: 1)
        carFlipped(slot("carFlipped", 5.6, 2.8))
        truckWreck(slot("truckWreck", 8, 3.5))
    }

    // MARK: arrangement showcase


    private static func showcaseArrangements(_ g: DecorGallery) {
        func area(_ p: Placer) -> WRect { (p.area as? RoomArea)?.bounds ?? WRect(0, 0, 0, 0) }
        func slotSite(_ name: String, _ w: Float, _ d: Float, seed: UInt64) -> (Site, WRect, Placer) {
            let p = g.slot(name, width: w, depth: d, indoor: false)
            return (Site(slot: p, seed: seed), area(p), p)
        }
        do {
            for (i, (name, kind)) in [("barricadeLine jersey", BarrierKind.jersey), ("barricadeLine sandbag", .sandbag), ("barricadeLine mixed", .mixed)].enumerated() {
                let (s, r, _) = slotSite(name, 24, 4, seed: UInt64(10 + i))
                _ = barricades(s, float2(r.x0 + 1, r.center.y), float2(r.x1 - 1, r.center.y), kind, 9, 2.0, false)
            }
        }
        do {
            let (s, r, _) = slotSite("sandbagPosition", 14, 14, seed: 40)
            _ = position(s, float2(r.center.x, r.center.y - 1), 2)
        }
        do {
            let room = g.room("furnishRoom", width: 12, depth: 9)
            _ = furnishRoom(room, g.context, density: 1.0)
        }
        do {
            let (s, r, p) = slotSite("dressAlley", 10, 30, seed: 21)
            let b = p.b, y = p.origin.y
            for x in [r.x0, r.x1 - 1.5] { b.box(x, x + 1.5, r.z0, r.z1, y, y + 6, .brick, tint: 0, flags: CityBox.solid) }
            (p.area as? RoomArea)?.keep.append(WRect(r.x0, r.x0 + 1.5, r.z0, r.z1))
            (p.area as? RoomArea)?.keep.append(WRect(r.x1 - 1.5, r.x1, r.z0, r.z1))
            _ = alley(s, float2(r.center.x, r.z0 + 1), float2(r.center.x, r.z1 - 1), 7.0, 1.0)
        }
        do {
            let p = g.slot("roofCover", width: 24, depth: 18, indoor: false)
            let r = area(p)
            let s = Site(slot: p, seed: 80)
            let y = p.origin.y, b = p.b, a = p.area
            _ = roofGrid(s, width: r.x1 - r.x0, depth: r.z1 - r.z0, density: 1.0) { fa, fb, t in
                Placer(b, origin: float3(r.x0 + (r.x1 - r.x0) * fa, y, r.z0 + (r.z1 - r.z0) * fb), facing: t, area: a, interior: false)
            }
        }
        do {
            for (i, (name, style)) in [("cluster military", ClusterStyle.military), ("cluster urban", .urban), ("cluster construction", .construction)].enumerated() {
                let (s, r, _) = slotSite(name, 22, 22, seed: UInt64(30 + i))
                _ = ring(s, r.center, 9, 1.0, style)
            }
        }
        do {
            let (s, r, _) = slotSite("wreckField", 26, 20, seed: 70)
            _ = wrecks(s, r.center, 10, 0)
        }
        do {
            let (s, r, _) = slotSite("containerYard", 38, 26, seed: 60)
            _ = yard(s, r)
        }
        do {
            let (s, r, _) = slotSite("constructionSite", 44, 34, seed: 50)
            _ = site(s, r, true)
        }
    }
}
