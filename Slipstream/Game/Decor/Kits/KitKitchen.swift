import Foundation
import simd

/// Kit: kitchen. Kitchens and dining: counters, cabinets, fridges, stoves, islands, dining tables and chairs, restaurant kitchen lines.
/// Catalog page: `Docs/decor/kit-kitchen.md`.
///
/// Conventions: every piece stands with its back at v = 0 facing +v and is centred on u = 0 (the catalog says where a
/// piece differs). Pieces reserve their own footprint and return false when it doesn't fit. Home kitchen runs are 0.62 m
/// deep with a 0.91 m worktop; commercial steel is 0.75 to 0.9 m deep.
enum KitKitchen: DecorKit {
    static let name = "kitchen"

    // MARK: looks

    /// A cabinet finish: doors, the darker carcass seen in the gaps between them, and the worktop.
    struct Look {
        var door: CityMat, doorTint: UInt8
        var carcass: CityMat, carcassTint: UInt8
        var top: CityMat, topTint: UInt8
    }

    /// Cabinet finishes: 0 maple, 1 white, 2 sage, 3 pale blue, 4 charcoal, 5 walnut, 6 terracotta, 7 butter yellow.
    static let styleCount = 8

    static func look(_ style: Int) -> Look {
        switch ((style % styleCount) + styleCount) % styleCount {
        case 0: return Look(door: .linen, doorTint: CityTint.wall(2), carcass: .linen, carcassTint: 11, top: .limewash, topTint: 0)
        case 1: return Look(door: .linen, doorTint: 0, carcass: .linen, carcassTint: 6, top: .ashlar, topTint: 0)
        case 2: return Look(door: .linen, doorTint: CityTint.wall(4), carcass: .linen, carcassTint: 11, top: .limewash, topTint: 0)
        case 3: return Look(door: .linen, doorTint: CityTint.wall(9), carcass: .linen, carcassTint: 11, top: .floor, topTint: 0)
        case 4: return Look(door: .asphalt, doorTint: 6, carcass: .cinder, carcassTint: 0, top: .limewash, topTint: 6)
        case 5: return Look(door: .wood, doorTint: 7, carcass: .wood, carcassTint: 0, top: .dressed, topTint: 7)
        case 6: return Look(door: .linen, doorTint: CityTint.wall(3), carcass: .linen, carcassTint: 11, top: .ashlar, topTint: 0)
        default: return Look(door: .linen, doorTint: CityTint.siding(1), carcass: .linen, carcassTint: 11, top: .limewash, topTint: 0)
        }
    }

    /// A material with its tint, so the pieces read like a palette.
    struct Skin {
        var mat: CityMat
        var tint: UInt8
        init(_ mat: CityMat, _ tint: UInt8 = 0) { self.mat = mat; self.tint = tint }
    }

    static let steel = Skin(.concrete, 0)
    static let steelDark = Skin(.concrete, 6)
    static let blackMetal = Skin(.cinder, 0)
    static let enamel = Skin(.linen, 0)
    static let glass = Skin(.concrete, 51)
    static let plate = Skin(.linen, 0)

    /// Furniture woods: 0 oak, 1 walnut, 2 painted white, 3 sage, 4 pale blue, 5 cherry-red.
    static func wood(_ i: Int) -> Skin {
        switch ((i % 6) + 6) % 6 {
        case 0: return Skin(.floor, 7)
        case 1: return Skin(.wood, 7)
        case 2: return Skin(.linen, 0)
        case 3: return Skin(.linen, CityTint.wall(4))
        case 4: return Skin(.linen, CityTint.wall(9))
        default: return Skin(.wagon, 0)
        }
    }

    /// Upholstery: 0 diner red, 1 teal, 2 tan, 3 denim, 4 black, 5 mustard.
    static func cushion(_ i: Int) -> Skin {
        switch ((i % 6) + 6) % 6 {
        case 0: return Skin(.wagon, 0)
        case 1: return Skin(.linen, 53)
        case 2: return Skin(.linen, CityTint.wall(2))
        case 3: return Skin(.linen, CityTint.wall(9))
        case 4: return Skin(.cinder, 0)
        default: return Skin(.linen, CityTint.wall(7))
        }
    }

    // MARK: segments of a counter run

    /// One module of a counter run. Fixed widths are in metres; `.fill` takes whatever width is left.
    enum Seg: Equatable {
        case cab(Float)        // base cabinet with doors
        case drawers(Float)    // three drawers
        case fill              // cabinets that stretch to fill the run (split into doors at most 0.9 m wide)
        case sink              // 1.1 m double sink with a tap
        case dishwasher        // 0.6 m
        case range(hood: Bool) // 0.76 m cooker, with an extractor hood and chimney if asked
        case fridge            // 0.9 m tall fridge freezer
        case pantry            // 0.9 m tall larder cabinet
        case open(Float)       // clear floor under a bare worktop (a gap to walk through is not made: use a gap between runs)

        var width: Float {
            switch self {
            case .cab(let w), .drawers(let w), .open(let w): return w
            case .fill: return 0
            case .sink: return 1.1
            case .dishwasher: return 0.6
            case .range: return 0.76
            case .fridge, .pantry: return 0.9
            }
        }
        var isFill: Bool { if case .fill = self { return true }; return false }
        /// Worktop height things (cabinets under a counter) as opposed to tall units and cookers.
        var carriesUppers: Bool {
            switch self {
            case .cab, .drawers, .fill, .dishwasher, .sink: return true
            default: return false
            }
        }
    }

    // MARK: building blocks

    static let counterH: Float = 0.91
    static let counterD: Float = 0.62

    /// Takes a footprint for a piece. `side` is the walking gap kept either side (0 where pieces butt together),
    /// `front` the gap kept in front, `skipL`/`skipR` the stretch at each end that the front gap leaves out (a corner
    /// where another run joins).
    @discardableResult
    static func take(_ p: Placer, _ u0: Float, _ u1: Float, _ v0: Float, _ v1: Float, side: Float = 0.45, front: Float = 0.45,
                     skipL: Float = 0, skipR: Float = 0) -> Bool {
        guard p.fits(u0, u1, v0, v1) else { return false }
        guard let a = p.area else { return true }
        let y = p.origin.y
        a.claim(p.rect(u0 - side, u1 + side, v0, v1), y: y)
        if front > 0.01 {
            let l = u0 + skipL, r = u1 - skipR
            if r > l + 0.05 { a.claim(p.rect(l, r, v1, v1 + front), y: y) }
        }
        return true
    }

    /// A random stream seeded by where a piece stands, so details are the same every run and need no `ctx`.
    static func seed(_ p: Placer) -> SplitMix {
        let x = Int64((p.origin.x * 37).rounded()), z = Int64((p.origin.z * 53).rounded())
        return SplitMix(UInt64(bitPattern: x &* 7919 &+ z &* 104_729 &+ Int64(p.facing) &* 31 &+ 12345))
    }

    // MARK: cabinets and counters

    /// A cabinet module: carcass, toe kick, doors with handles. Local box between u0 and u1, depth `d`, height `h` under the top.
    private static func cabinet(_ p: Placer, _ u0: Float, _ u1: Float, d: Float = counterD, h: Float = 0.86, _ l: Look, doors n: Int? = nil) {
        let w = u1 - u0
        p.box(u0, u1, 0.03, d - 0.06, 0, 0.10, l.carcass, tint: l.carcassTint)
        p.box(u0, u1, 0, d, 0.10, h, l.carcass, tint: l.carcassTint)
        let count = n ?? (w > 0.66 ? 2 : 1)
        let dw = w / Float(count)
        for i in 0..<count {
            let a = u0 + dw * Float(i) + 0.006, b = u0 + dw * Float(i + 1) - 0.006
            p.box(a, b, d, d + 0.02, 0.12, h - 0.01, l.door, tint: l.doorTint, solid: false)
            // The handle on the edge nearest the middle of the run for pairs, on the free side for a single door.
            let hx = count == 1 ? b - 0.05 : (i == 0 ? b - 0.04 : a + 0.04)
            p.box(hx - 0.012, hx + 0.012, d + 0.02, d + 0.05, h - 0.30, h - 0.12, steel.mat, tint: steel.tint, solid: false)
        }
    }

    private static func drawerBank(_ p: Placer, _ u0: Float, _ u1: Float, _ l: Look) {
        let d = counterD
        p.box(u0, u1, 0.03, d - 0.06, 0, 0.10, l.carcass, tint: l.carcassTint)
        p.box(u0, u1, 0, d, 0.10, 0.86, l.carcass, tint: l.carcassTint)
        let ys: [(Float, Float)] = [(0.12, 0.38), (0.395, 0.62), (0.635, 0.85)]
        let cx = (u0 + u1) * 0.5
        for (a, b) in ys {
            p.box(u0 + 0.006, u1 - 0.006, d, d + 0.02, a, b, l.door, tint: l.doorTint, solid: false)
            let hy = (a + b) * 0.5 + 0.05
            p.box(cx - 0.11, cx + 0.11, d + 0.02, d + 0.045, hy - 0.012, hy + 0.012, steel.mat, tint: steel.tint, solid: false)
        }
    }

    private static func sinkModule(_ p: Placer, _ u0: Float, _ u1: Float, _ l: Look) {
        let d = counterD
        // Under the basin: low carcass, doors, then the worktop in four strips round the bowl.
        p.box(u0, u1, 0.03, d - 0.06, 0, 0.10, l.carcass, tint: l.carcassTint)
        p.box(u0, u1, 0, d, 0.10, 0.70, l.carcass, tint: l.carcassTint)
        let mid = (u0 + u1) * 0.5
        for (a, b) in [(u0, mid), (mid, u1)] {
            p.box(a + 0.006, b - 0.006, d, d + 0.02, 0.12, 0.86, l.door, tint: l.doorTint, solid: false)
        }
        p.box(mid - 0.05, mid - 0.026, d + 0.02, d + 0.05, 0.56, 0.74, steel.mat, tint: steel.tint, solid: false)
        p.box(mid + 0.026, mid + 0.05, d + 0.02, d + 0.05, 0.56, 0.74, steel.mat, tint: steel.tint, solid: false)
        let m: Float = 0.09, vb: Float = 0.16, vf: Float = 0.52
        let top = l.top, tt = l.topTint
        p.box(u0 - 0.005, u1 + 0.005, 0, vb, 0.70, counterH, top, tint: tt)
        p.box(u0 - 0.005, u1 + 0.005, vf, d + 0.025, 0.70, counterH, top, tint: tt)
        p.box(u0 - 0.005, u0 + m, vb, vf, 0.70, counterH, top, tint: tt)
        p.box(u1 - m, u1 + 0.005, vb, vf, 0.70, counterH, top, tint: tt)
        // Basin floor and the divider between the two bowls.
        p.box(u0 + m, u1 - m, vb, vf, 0.70, 0.715, steelDark.mat, tint: steelDark.tint, solid: false)
        p.box(mid - 0.015, mid + 0.015, vb, vf, 0.70, counterH - 0.03, steel.mat, tint: steel.tint, solid: false)
        // Tap: a post at the back and a spout reaching over the bowl.
        let tx = mid
        p.beam(float3(tx, counterH, 0.075), float3(tx, 1.20, 0.075), radius: 0.016, steel.mat, tint: steel.tint)
        p.beam(float3(tx, 1.20, 0.075), float3(tx, 1.14, 0.30), radius: 0.014, steel.mat, tint: steel.tint)
        p.box(tx - 0.05, tx + 0.05, 0.04, 0.09, counterH, 1.0, steel.mat, tint: steel.tint, solid: false)
    }

    private static func dishwasherModule(_ p: Placer, _ u0: Float, _ u1: Float, _ l: Look) {
        let d = counterD
        p.box(u0, u1, 0, d, 0, 0.86, steel.mat, tint: steelDark.tint)
        p.box(u0 + 0.006, u1 - 0.006, d, d + 0.02, 0.03, 0.85, steel.mat, tint: steel.tint, solid: false)
        p.box(u0 + 0.05, u1 - 0.05, d + 0.02, d + 0.04, 0.76, 0.79, steelDark.mat, tint: steelDark.tint, solid: false)
        p.box(u0 + 0.05, u1 - 0.05, d + 0.02, d + 0.03, 0.80, 0.84, blackMetal.mat, tint: blackMetal.tint, solid: false)
    }

    /// The cooker: enamel body, black glass oven window, hob and a back panel with knobs.
    private static func rangeModule(_ p: Placer, _ u0: Float, _ u1: Float, hood: Bool, ceiling: Float, _ l: Look) {
        let d: Float = 0.66
        let c = (u0 + u1) * 0.5, w = u1 - u0
        // The scanned cooker, centred, with the worktop's carcass and top run in beside it.
        let real: Float = 0.5 * Swift.min(1.12, d / 0.65)
        if w >= real, p.model("electric_stove", c - real * 0.5, c + real * 0.5, 0, d, height: counterH + 0.02, grow: 1.12, centred: true) {
            for (a, b) in [(u0, c - real * 0.5), (c + real * 0.5, u1)] where b - a > 0.01 {
                p.box(a, b, 0, d - 0.04, 0, counterH - 0.04, l.carcass, tint: l.carcassTint)
                p.box(a, b, 0, d, counterH - 0.04, counterH, l.top, tint: l.topTint)
            }
            if hood {
                p.box(u0 - 0.04, u1 + 0.04, 0, 0.52, 1.60, 1.76, steel.mat, tint: steelDark.tint, shape: .box)
                p.box(c - 0.16, c + 0.16, 0, 0.30, 1.76, Swift.max(ceiling, 2.0), steel.mat, tint: steel.tint)
                p.box(u0 + 0.04, u1 - 0.04, 0.06, 0.48, 1.585, 1.60, blackMetal.mat, tint: blackMetal.tint, solid: false)
            }
            return
        }
        p.box(u0, u1, 0, d, 0, 0.88, steelDark.mat, tint: steelDark.tint)
        p.box(u0 + 0.01, u1 - 0.01, d, d + 0.02, 0.07, 0.87, steel.mat, tint: steel.tint, solid: false)
        p.box(u0 + 0.07, u1 - 0.07, d + 0.02, d + 0.032, 0.14, 0.66, blackMetal.mat, tint: blackMetal.tint, solid: false)
        p.beam(float3(u0 + 0.06, 0.78, d + 0.07), float3(u1 - 0.06, 0.78, d + 0.07), radius: 0.013, steel.mat, tint: steel.tint)
        p.box(u0 + 0.06, u0 + 0.075, d + 0.02, d + 0.07, 0.76, 0.80, steel.mat, tint: steel.tint, solid: false)
        p.box(u1 - 0.075, u1 - 0.06, d + 0.02, d + 0.07, 0.76, 0.80, steel.mat, tint: steel.tint, solid: false)
        // Hob with four burners.
        p.box(u0, u1, 0, d, 0.88, counterH, steel.mat, tint: steel.tint)
        let bx: Float = w * 0.25
        for (du, v) in [(-bx, 0.19), (bx, 0.19), (-bx, 0.47), (bx, 0.47)] as [(Float, Float)] {
            p.box(c + du - 0.095, c + du + 0.095, v - 0.095, v + 0.095, counterH, counterH + 0.02, blackMetal.mat, tint: blackMetal.tint, solid: false, shape: .cylinder)
        }
        // Back panel with knobs.
        p.box(u0, u1, 0, 0.09, counterH, 1.12, steel.mat, tint: steel.tint)
        for k in 0..<4 {
            let kx = c + (Float(k) - 1.5) * 0.14
            p.box(kx - 0.02, kx + 0.02, 0.09, 0.125, 1.0, 1.04, blackMetal.mat, tint: blackMetal.tint, solid: false)
        }
        if hood {
            p.box(u0 - 0.04, u1 + 0.04, 0, 0.52, 1.60, 1.76, steel.mat, tint: steelDark.tint, shape: .box)
            p.box(c - 0.16, c + 0.16, 0, 0.30, 1.76, Swift.max(ceiling, 2.0), steel.mat, tint: steel.tint)
            p.box(u0 + 0.04, u1 - 0.04, 0.06, 0.48, 1.585, 1.60, blackMetal.mat, tint: blackMetal.tint, solid: false)
        }
    }

    private static func fridgeModule(_ p: Placer, _ u0: Float, _ u1: Float, color: Int) {
        let d: Float = 0.72
        let door: Skin, body: Skin, handle: Skin
        switch ((color % 3) + 3) % 3 {
        case 0: (door, body, handle) = (steel, steelDark, steelDark)
        case 1: (door, body, handle) = (enamel, Skin(.linen, 6), steel)
        default: (door, body, handle) = (Skin(.cinder, 0), Skin(.cinder, 0), steel)
        }
        let c = (u0 + u1) * 0.5
        p.box(u0, u1, 0, d, 0.03, 1.82, body.mat, tint: body.tint)
        p.box(u0 + 0.03, u1 - 0.03, 0.03, d - 0.05, 0, 0.03, blackMetal.mat, tint: blackMetal.tint, solid: false)
        // Two upper doors and a freezer drawer.
        p.box(u0 + 0.008, c - 0.006, d, d + 0.03, 0.56, 1.81, door.mat, tint: door.tint, solid: false)
        p.box(c + 0.006, u1 - 0.008, d, d + 0.03, 0.56, 1.81, door.mat, tint: door.tint, solid: false)
        p.box(u0 + 0.008, u1 - 0.008, d, d + 0.03, 0.05, 0.545, door.mat, tint: door.tint, solid: false)
        p.box(c - 0.065, c - 0.04, d + 0.03, d + 0.075, 0.95, 1.55, handle.mat, tint: handle.tint, solid: false)
        p.box(c + 0.04, c + 0.065, d + 0.03, d + 0.075, 0.95, 1.55, handle.mat, tint: handle.tint, solid: false)
        p.box(c - 0.22, c + 0.22, d + 0.03, d + 0.07, 0.46, 0.49, handle.mat, tint: handle.tint, solid: false)
    }

    private static func pantryModule(_ p: Placer, _ u0: Float, _ u1: Float, _ l: Look) {
        let d: Float = 0.60, c = (u0 + u1) * 0.5
        p.box(u0, u1, 0.03, d - 0.06, 0, 0.10, l.carcass, tint: l.carcassTint)
        p.box(u0, u1, 0, d, 0.10, 2.10, l.carcass, tint: l.carcassTint)
        for (y0, y1) in [(0.12 as Float, 1.04 as Float), (1.06, 2.08)] {
            p.box(u0 + 0.006, c - 0.004, d, d + 0.02, y0, y1, l.door, tint: l.doorTint, solid: false)
            p.box(c + 0.004, u1 - 0.006, d, d + 0.02, y0, y1, l.door, tint: l.doorTint, solid: false)
            let hy = y0 + (y1 - y0) * (y0 < 1 ? 0.62 : 0.30)
            p.box(c - 0.05, c - 0.026, d + 0.02, d + 0.05, hy - 0.12, hy + 0.12, steel.mat, tint: steel.tint, solid: false)
            p.box(c + 0.026, c + 0.05, d + 0.02, d + 0.05, hy - 0.12, hy + 0.12, steel.mat, tint: steel.tint, solid: false)
        }
    }

    /// Small things on a worktop between u0 and u1: a bread bin, kettle, cutting board, toaster, bowl, microwave.
    private static func worktopClutter(_ p: Placer, _ u0: Float, _ u1: Float, from rngIn: SplitMix, count: Int) {
        var r = rngIn
        var u = u0 + 0.15
        let y = counterH
        for _ in 0..<count {
            guard u + 0.45 < u1 else { break }
            switch r.int(6) {
            case 0: // microwave
                if !p.model("vintage_microwave", u, u + 0.50, 0.08, 0.46, y: y, height: 0.3, minScale: 0.3, solid: false) {
                    p.box(u, u + 0.50, 0.08, 0.46, y, y + 0.28, steelDark.mat, tint: steelDark.tint, solid: false)
                    p.box(u + 0.04, u + 0.34, 0.46, 0.475, y + 0.04, y + 0.24, blackMetal.mat, tint: blackMetal.tint, solid: false)
                }
                u += 0.62
            case 1: // kettle and toaster
                p.box(u, u + 0.17, 0.12, 0.29, y, y + 0.22, steel.mat, tint: steel.tint, solid: false, shape: .cylinder)
                p.box(u + 0.25, u + 0.52, 0.12, 0.30, y, y + 0.19, enamel.mat, tint: enamel.tint, solid: false)
                u += 0.62
            case 2: // cutting board and knife block
                p.box(u, u + 0.40, 0.12, 0.40, y, y + 0.02, Skin(.floor, 0).mat, tint: 0, solid: false)
                p.box(u + 0.46, u + 0.58, 0.10, 0.22, y, y + 0.24, Skin(.wood, 7).mat, tint: 7, solid: false)
                u += 0.72
            case 3: // fruit bowl
                p.box(u, u + 0.32, 0.12, 0.44, y, y + 0.10, Skin(.wagon, 0).mat, tint: 0, solid: false, shape: .cylinder)
                p.box(u + 0.04, u + 0.28, 0.16, 0.40, y + 0.10, y + 0.15, Skin(.lawn, 2).mat, tint: 2, solid: false, shape: .dome)
                u += 0.46
            case 4: // coffee machine
                p.box(u, u + 0.26, 0.06, 0.38, y, y + 0.36, blackMetal.mat, tint: blackMetal.tint, solid: false)
                p.box(u + 0.04, u + 0.22, 0.30, 0.40, y + 0.02, y + 0.10, steel.mat, tint: steel.tint, solid: false)
                u += 0.42
            default: // bread bin and jars
                p.box(u, u + 0.40, 0.08, 0.34, y, y + 0.20, enamel.mat, tint: enamel.tint, solid: false)
                p.box(u + 0.46, u + 0.58, 0.10, 0.22, y, y + 0.22, glass.mat, tint: glass.tint, solid: false, shape: .cylinder)
                u += 0.72
            }
        }
    }

    /// A run of base cabinets, appliances and worktop along a wall, built from `segs` left to right. The run is
    /// `length` metres wide: fixed segments take their widths and `.fill` segments share the rest. Back against v = 0.
    /// `upper` adds wall cabinets over the cabinet stretches, `ceiling` is the chimney height for a hood, `clutter` puts
    /// small things on the worktop. `joinL`/`joinR` say another run meets this one at that end (a corner or a row).
    @discardableResult
    static func counterRun(_ p: Placer, length: Float, segs: [Seg], style: Int = 0, upper: Bool = false, ceiling: Float = 2.6,
                           clutter: Bool = true, fridgeColor: Int = 0, joinL: Bool = false, joinR: Bool = false) -> Bool {
        let fixed = segs.reduce(0) { $0 + $1.width }
        let fills = segs.filter { $0.isFill }.count
        guard length >= fixed + Float(fills) * 0.3 - 0.001 else { return false }
        let total = fills > 0 ? length : fixed
        guard take(p, -total * 0.5, total * 0.5, 0, 0.75, side: (joinL || joinR) ? 0.0 : 0.45, front: 0.45,
                   skipL: joinL ? counterD : 0, skipR: joinR ? counterD : 0) else { return false }
        drawRun(p, length: total, segs: segs, style: style, upper: upper, ceiling: ceiling, clutter: clutter, fridgeColor: fridgeColor)
        return true
    }

    /// The boxes of a counter run, without reserving anything (for pieces that have taken their own footprint).
    static func drawRun(_ p: Placer, length: Float, segs: [Seg], style: Int, upper: Bool, ceiling: Float, clutter: Bool, fridgeColor: Int) {
        let fixed = segs.reduce(0) { $0 + $1.width }
        let fills = segs.filter { $0.isFill }.count
        let flex = fills > 0 ? (length - fixed) / Float(fills) : 0
        let u0 = -length * 0.5
        let l = look(style)
        var rng = seed(p)
        var u = u0
        var topStart: Float? = nil
        var uppersFrom: Float? = nil
        func closeTop(_ end: Float) {
            if let s = topStart, end > s + 0.01 {
                p.box(s - 0.005, end + 0.005, 0, counterD + 0.025, 0.86, counterH, l.top, tint: l.topTint)
                if clutter && end - s > 0.9 { worktopClutter(p, s, end, from: rng, count: Int((end - s) / 0.8)); _ = rng.next() }
            }
            topStart = nil
        }
        func closeUppers(_ end: Float) {
            if upper, let s = uppersFrom, end > s + 0.3 { wallCabinetBlock(p, s, end, l) }
            uppersFrom = nil
        }
        for seg in segs {
            let w = seg.isFill ? flex : seg.width
            let a = u, b = u + w
            switch seg {
            case .cab, .fill:
                if topStart == nil { topStart = a }
                let n = Swift.max(1, Int((w / 0.9).rounded(.up)))
                let mw = w / Float(n)
                for k in 0..<n { cabinet(p, a + mw * Float(k), a + mw * Float(k + 1), l) }
            case .drawers:
                if topStart == nil { topStart = a }
                drawerBank(p, a, b, l)
            case .open:
                if topStart == nil { topStart = a }
                p.box(a, b, 0.03, counterD - 0.05, 0.10, 0.86, l.carcass, tint: l.carcassTint, solid: false)
            case .dishwasher:
                if topStart == nil { topStart = a }
                dishwasherModule(p, a, b, l)
            case .sink:
                closeTop(a)
                sinkModule(p, a, b, l)
            case .range(let hood):
                closeTop(a)
                rangeModule(p, a, b, hood: hood, ceiling: ceiling, l)
            case .fridge:
                closeTop(a)
                fridgeModule(p, a, b, color: fridgeColor)
            case .pantry:
                closeTop(a)
                pantryModule(p, a, b, l)
            }
            if seg.carriesUppers { if uppersFrom == nil { uppersFrom = a } } else { closeUppers(a) }
            u = b
        }
        closeTop(u)
        closeUppers(u)
    }

    /// Wall cabinets across a stretch of run (local u between u0 and u1), doors in modules of about 0.6 m.
    private static func wallCabinetBlock(_ p: Placer, _ u0: Float, _ u1: Float, _ l: Look) {
        let d: Float = 0.33, y0: Float = 1.45, y1: Float = 2.15
        p.box(u0, u1, 0, d, y0, y1, l.carcass, tint: l.carcassTint)
        let n = Swift.max(1, Int(((u1 - u0) / 0.62).rounded()))
        let mw = (u1 - u0) / Float(n)
        for k in 0..<n {
            let a = u0 + mw * Float(k) + 0.006, b = u0 + mw * Float(k + 1) - 0.006
            p.box(a, b, d, d + 0.02, y0 + 0.015, y1 - 0.015, l.door, tint: l.doorTint, solid: false)
            let hx = k % 2 == 0 ? b - 0.05 : a + 0.05
            p.box(hx - 0.012, hx + 0.012, d + 0.02, d + 0.05, y0 + 0.04, y0 + 0.20, steel.mat, tint: steel.tint, solid: false)
        }
    }

    /// Wall cabinets on their own (over a blank stretch of wall, a desk or a table: not over a counter run, which
    /// brings its own with `upper: true`). 1.45 to 2.15 m, 0.33 m deep, a run of `length` m.
    @discardableResult
    static func wallCabinets(_ p: Placer, length: Float = 1.8, style: Int = 0) -> Bool {
        let u0 = -length * 0.5
        guard take(p, u0, u0 + length, 0, 0.36, side: 0.1, front: 0.1) else { return false }
        wallCabinetBlock(p, u0, u0 + length, look(style))
        return true
    }

    /// One base cabinet with doors (`drawers` for a drawer bank) and a worktop, `width` m wide.
    @discardableResult
    static func baseCabinet(_ p: Placer, width: Float = 0.6, style: Int = 0, drawers: Bool = false, flush: Bool = false) -> Bool {
        let u0 = -width * 0.5
        guard take(p, u0, u0 + width, 0, 0.66, side: flush ? 0 : 0.45) else { return false }
        let l = look(style)
        if drawers { drawerBank(p, u0, u0 + width, l) } else { cabinet(p, u0, u0 + width, l) }
        p.box(u0 - 0.005, u0 + width + 0.005, 0, counterD + 0.025, 0.86, counterH, l.top, tint: l.topTint)
        return true
    }

    /// A single worktop segment with sink, 1.1 m wide.
    @discardableResult
    static func sinkUnit(_ p: Placer, style: Int = 0, upper: Bool = false) -> Bool {
        counterRun(p, length: 1.1, segs: [.sink], style: style, upper: upper, clutter: false)
    }

    /// A cooker with hob, oven and (by default) an extractor hood, 0.76 m wide.
    @discardableResult
    static func rangeStove(_ p: Placer, hood: Bool = true, ceiling: Float = 2.6, style: Int = 0) -> Bool {
        counterRun(p, length: 0.76, segs: [.range(hood: hood)], style: style, ceiling: ceiling, clutter: false)
    }

    /// A fridge freezer, 0.9 m wide, 1.82 m tall. `color` 0 stainless, 1 white, 2 black.
    @discardableResult
    static func fridge(_ p: Placer, color: Int = 0) -> Bool {
        counterRun(p, length: 0.9, segs: [.fridge], clutter: false, fridgeColor: color)
    }

    /// A tall larder cabinet, 0.9 m wide, 2.1 m tall.
    @discardableResult
    static func pantry(_ p: Placer, style: Int = 0) -> Bool {
        counterRun(p, length: 0.9, segs: [.pantry], style: style, clutter: false)
    }

    /// An integrated dishwasher under a worktop, 0.6 m wide.
    @discardableResult
    static func dishwasher(_ p: Placer, style: Int = 0) -> Bool {
        counterRun(p, length: 0.6, segs: [.dishwasher], style: style, clutter: false)
    }

    // MARK: showcase

    /// Gallery slot; with SLIPSTREAM_KZOOM set (while developing) the slot is shrunk so the camera comes in close.
    static func slot(_ g: DecorGallery, _ name: String, _ w: Float, _ d: Float, indoor: Bool = true) -> Placer {
        if ProcessInfo.processInfo.environment["SLIPSTREAM_KZOOM"] != nil {
            var p = g.slot(name, width: 1, depth: 1, indoor: false)
            p.area = nil
            p.interior = false
            return p
        }
        return g.slot(name, width: w, depth: d, indoor: indoor)
    }
}

fileprivate extension Placer {
    /// A box with a `KitKitchen.Skin`.
    @discardableResult
    func bx(_ u0: Float, _ u1: Float, _ v0: Float, _ v1: Float, _ y0: Float, _ y1: Float, _ k: KitKitchen.Skin, solid: Bool = true,
            shape: CityShape = .box) -> Int {
        box(u0, u1, v0, v1, y0, y1, k.mat, tint: k.tint, solid: solid, shape: shape)
    }

    /// A rod between local points given as (u, y, v).
    func rod(_ a: float3, _ c: float3, _ r: Float, _ k: KitKitchen.Skin) { beam(a, c, radius: r, k.mat, tint: k.tint) }
}

// MARK: - seating and tables

extension KitKitchen {
    /// A round-seated stool, `height` m to the seat (0.65 counter stool, 0.75 bar stool). Centred on u = 0, seat centre at v = 0.2.
    @discardableResult
    static func barStool(_ p: Placer, height h: Float = 0.75, cushion c: Int = 4, frame: Skin = steelDark) -> Bool {
        guard p.reserve(-0.2, 0.2, 0, 0.4) else { return false }
        stoolBuild(p, h, cushion(c), frame)
        return true
    }

    fileprivate static func stoolBuild(_ p: Placer, _ h: Float, _ seat: Skin, _ frame: Skin) {
        if p.fitModel([("bar_chair_round_01", 0), ("metal_stool_01", 0)], -0.2, 0.2, 0, 0.4, height: h + 0.14, grow: 1.1, minScale: 0.7,
                      centred: true, seed: p.modelSeed) != nil { return }
        p.bx(-0.18, 0.18, 0.02, 0.38, h - 0.06, h, seat, shape: .cylinder)
        p.bx(-0.15, 0.15, 0.05, 0.35, h - 0.075, h - 0.06, frame, solid: false)
        let c: Float = 0.2
        for (sx, sz) in [(-1, -1), (1, -1), (-1, 1), (1, 1)] as [(Float, Float)] {
            p.rod(float3(sx * 0.11, h - 0.075, c + sz * 0.11), float3(sx * 0.16, 0, c + sz * 0.16), 0.013, frame)
        }
        let ry: Float = h * 0.4
        for (a, b) in [((-1, -1), (1, -1)), ((1, -1), (1, 1)), ((1, 1), (-1, 1)), ((-1, 1), (-1, -1))] as [((Float, Float), (Float, Float))] {
            p.rod(float3(a.0 * 0.14, ry, c + a.1 * 0.14), float3(b.0 * 0.14, ry, c + b.1 * 0.14), 0.011, frame)
        }
    }

    /// A dining chair, back at v = 0, seat 0.46 m high, facing +v. `cushion` -1 for a bare wooden seat.
    @discardableResult
    static func diningChair(_ p: Placer, wood w: Int = 0, cushion c: Int = -1) -> Bool {
        guard p.reserve(-0.23, 0.23, 0, 0.48) else { return false }
        chairBuild(p, wood(w), c >= 0 ? cushion(c) : nil)
        return true
    }

    /// Only the seat collides (it blocks the footprint as the chair does); legs and back are for the eye.
    fileprivate static func chairBuild(_ p: Placer, _ frame: Skin, _ pad: Skin?) {
        if p.fitModel([("dining_chair_02", 0)], -0.23, 0.23, 0, 0.48, grow: 1.0, squash: true, collideTop: 0.5) != nil { return }
        p.bx(-0.21, 0.21, 0.03, 0.46, 0.42, 0.46, frame)
        if let pad = pad { p.bx(-0.19, 0.19, 0.06, 0.43, 0.46, 0.50, pad, solid: false) }
        for sx: Float in [-1, 1] {
            p.bx(sx * 0.19 - 0.02, sx * 0.19 + 0.02, 0.38, 0.42, 0, 0.42, frame, solid: false)
            p.bx(sx * 0.19 - 0.02, sx * 0.19 + 0.02, 0.02, 0.06, 0, 0.92, frame, solid: false)
        }
        p.bx(-0.19, 0.19, 0.02, 0.05, 0.56, 0.90, frame, solid: false)
    }

    /// A plain rectangular table, `length` (u) by `width` (v), top at 0.75 m, with a runner and a vase.
    @discardableResult
    static func diningTable(_ p: Placer, length: Float = 1.6, width: Float = 0.9, wood w: Int = 0, centerpiece: Bool = true) -> Bool {
        guard p.reserve(-length * 0.5, length * 0.5, 0, width) else { return false }
        tableBuild(p, length, width, 0, wood(w), centerpiece)
        return true
    }

    fileprivate static func tableBuild(_ p: Placer, _ l: Float, _ w: Float, _ v0: Float, _ k: Skin, _ centerpiece: Bool) {
        // The scanned table under its cloth, fitted to the length and width (it is longer than most).
        if l >= 1.3, w >= 0.8, p.model("dining_table", -l * 0.5, l * 0.5, v0, v0 + w, height: 0.82, stretch: true, collideTop: 0.75) { return }
        p.bx(-l * 0.5, l * 0.5, v0, v0 + w, 0.69, 0.75, k)
        for (sx, sv) in [(-1, 0), (1, 0), (-1, 1), (1, 1)] as [(Float, Float)] {
            let u = sx * (l * 0.5 - 0.09), v = v0 + 0.09 + sv * (w - 0.18)
            p.bx(u - 0.035, u + 0.035, v - 0.035, v + 0.035, 0, 0.69, k, solid: false)
        }
        if centerpiece {
            let c = v0 + w * 0.5
            p.bx(-l * 0.5 + 0.2, l * 0.5 - 0.2, c - 0.08, c + 0.08, 0.75, 0.755, Skin(.linen, CityTint.wall(3)), solid: false)
            p.bx(-0.05, 0.05, c - 0.05, c + 0.05, 0.755, 0.95, glass, solid: false, shape: .cylinder)
            p.bx(-0.09, 0.09, c - 0.09, c + 0.09, 0.95, 1.07, Skin(.lawn, 2), solid: false, shape: .dome)
        }
    }

    /// A round pedestal table, `diameter` m across (a cylinder to the eye, a box to bullets). Footprint is the square it fits in.
    @discardableResult
    static func roundTable(_ p: Placer, diameter d: Float = 1.2, wood w: Int = 0) -> Bool {
        let r = d * 0.5
        guard p.reserve(-r, r, 0, d) else { return false }
        let k = wood(w)
        p.bx(-r, r, 0, d, 0.69, 0.75, k, shape: .cylinder)
        p.bx(-0.07, 0.07, r - 0.07, r + 0.07, 0.04, 0.69, k, solid: false)
        p.bx(-0.25, 0.25, r - 0.25, r + 0.25, 0, 0.04, k, solid: false, shape: .cylinder)
        p.bx(-0.05, 0.05, r - 0.05, r + 0.05, 0.75, 0.93, glass, solid: false, shape: .cylinder)
        return true
    }

    /// A table with chairs: `seats` 2 (a bistro pair, metal), 4 (a square café table with a chair each side). Back chairs
    /// start at v = 0. 2 seats: 0.7 x 1.5 m; 4 seats: 1.6 x 1.6 m.
    @discardableResult
    static func bistroSet(_ p: Placer, seats: Int = 2, wood w: Int = 2, cushion c: Int = -1) -> Bool {
        let four = seats >= 4
        let hu: Float = four ? 0.8 : 0.36, dep: Float = four ? 1.6 : 1.5
        guard p.reserve(-hu, hu, 0, dep) else { return false }
        // Two seats: the scanned folding bistro set (table and two chairs).
        if !four, p.model("outdoor_table_chair_set_01", -hu, hu, 0, dep, grow: 1.05, centred: true, collideTop: 0.74) { return true }
        let frame = Skin(.cinder, 0)
        let top = wood(w)
        let r: Float = four ? 0.36 : 0.32
        let cy = dep * 0.5
        p.bx(-r, r, cy - r, cy + r, 0.70, 0.74, top, shape: .cylinder)
        p.bx(-0.035, 0.035, cy - 0.035, cy + 0.035, 0.04, 0.70, frame, solid: false)
        p.bx(-0.22, 0.22, cy - 0.22, cy + 0.22, 0, 0.04, frame, solid: false, shape: .cylinder)
        let pad: Skin? = c >= 0 ? cushion(c) : nil
        chairBuild(p, frame, pad)
        chairBuild(p.moved(0, dep).turned(2), frame, pad)
        if four {
            chairBuild(p.moved(0.78, cy).turned(1), frame, pad)
            chairBuild(p.moved(-0.78, cy).turned(3), frame, pad)
        }
        return true
    }

    /// A dining table with its chairs, seats 4 (2 a side), 6 (2 a side and a head at each end), 8 (3 a side and ends) or
    /// 10. Back chairs at v = 0; table 0.9 m wide; footprint 1.7 m deep, 2.0 to 3.6 m wide.
    @discardableResult
    static func diningSet(_ p: Placer, seats: Int = 4, wood w: Int = 0, chairWood cw: Int = 0, cushion c: Int = -1, settings: Bool = true) -> Bool {
        let ends = seats >= 6
        let side = ends ? (seats - 2) / 2 : seats / 2
        let len = Float(side) * 0.8 + 0.1 + (ends ? 0.2 : 0)
        let hu = len * 0.5 + (ends ? 0.5 : 0.1)
        guard p.reserve(-hu, hu, 0, 1.7) else { return false }
        let tk = wood(w), ck = wood(cw)
        let pad: Skin? = c >= 0 ? cushion(c) : nil
        tableBuild(p, len, 0.9, 0.40, tk, true)
        let step = (len - (ends ? 0.2 : 0)) / Float(side)
        let start = -(len - (ends ? 0.2 : 0)) * 0.5 + step * 0.5
        for i in 0..<side {
            let u = start + Float(i) * step
            chairBuild(p.moved(u, 0), ck, pad)
            chairBuild(p.moved(u, 1.7).turned(2), ck, pad)
            if settings {
                p.bx(u - 0.11, u + 0.11, 0.54, 0.76, 0.75, 0.762, plate, solid: false, shape: .cylinder)
                p.bx(u - 0.11, u + 0.11, 0.94, 1.16, 0.75, 0.762, plate, solid: false, shape: .cylinder)
            }
        }
        if ends {
            chairBuild(p.moved(len * 0.5 + 0.40, 0.85).turned(1), ck, pad)
            chairBuild(p.moved(-len * 0.5 - 0.40, 0.85).turned(3), ck, pad)
        }
        return true
    }

    /// A table on its side as cover: a 1.0 m high slab with the legs pointing back (-v side of the slab, still inside the
    /// footprint). Solid slab, so it stops bullets. Footprint `length` x 0.85 m.
    @discardableResult
    static func overturnedTable(_ p: Placer, length: Float = 1.8, wood w: Int = 0) -> Bool {
        guard p.reserve(-length * 0.5, length * 0.5, 0, 0.85) else { return false }
        let k = wood(w)
        p.bx(-length * 0.5, length * 0.5, 0.78, 0.84, 0, 1.0, k)
        for sx: Float in [-1, 1] {
            let u = sx * (length * 0.5 - 0.12)
            p.rod(float3(u, 0.10, 0.78), float3(u, 0.12, 0.08), 0.035, k)
            p.rod(float3(u, 0.90, 0.78), float3(u, 0.92, 0.08), 0.035, k)
        }
        return true
    }

    /// A school / works canteen table: a 0.74 m top with a bench along each long side on trestle ends. `length` 1.8 to 4.8,
    /// footprint `length` x 1.5 m. Benches are 0.46 m high seats you can crouch behind.
    @discardableResult
    static func cafeteriaTable(_ p: Placer, length: Float = 2.4, wood w: Int = 4) -> Bool {
        let h = length * 0.5
        guard p.reserve(-h, h, 0, 1.5) else { return false }
        let k = wood(w)
        p.bx(-h, h, 0.38, 1.12, 0.71, 0.75, k)
        p.bx(-h + 0.05, h - 0.05, 0.02, 0.32, 0.42, 0.46, k)
        p.bx(-h + 0.05, h - 0.05, 1.18, 1.48, 0.42, 0.46, k)
        for sx: Float in [-1, 1] {
            let u = sx * (h - 0.35)
            p.bx(u - 0.025, u + 0.025, 0.04, 1.46, 0, 0.42, steelDark, solid: false)
            p.bx(u - 0.025, u + 0.025, 0.40, 1.10, 0.42, 0.71, steelDark, solid: false)
        }
        return true
    }

    // MARK: booths and counters

    /// A diner booth: two high-backed benches facing each other across a table, open at v = `length`. Backs (u = ±1.0) are
    /// 1.0 m high and solid: long chest-high cover. Footprint 2.0 x `length` (1.2 to 2.0). Booths butt together in a row
    /// with `flush`.
    @discardableResult
    static func booth(_ p: Placer, length: Float = 1.5, cushion c: Int = 0, wood w: Int = 0, flush: Bool = false) -> Bool {
        guard take(p, -1.0, 1.0, 0, length, side: flush ? 0 : 0.45) else { return false }
        let pad = cushion(c), base = Skin(.wood, 7), k = wood(w)
        for s: Float in [-1, 1] {
            let o = s > 0 ? 1.0 : -1.0 as Float
            p.bx(min(o * 0.88, o * 1.0), max(o * 0.88, o * 1.0), 0, length, 0, 1.0, base)
            p.bx(min(o * 0.84, o * 0.88), max(o * 0.84, o * 0.88), 0.04, length - 0.04, 0.47, 0.93, pad, solid: false)
            p.bx(min(o * 0.46, o * 0.88), max(o * 0.46, o * 0.88), 0, length, 0, 0.42, base)
            p.bx(min(o * 0.46, o * 0.84), max(o * 0.46, o * 0.84), 0.02, length - 0.02, 0.42, 0.47, pad, solid: false)
        }
        p.bx(-0.43, 0.43, 0.12, length - 0.12, 0.71, 0.75, k)
        p.bx(-0.05, 0.05, length * 0.5 - 0.05, length * 0.5 + 0.05, 0.05, 0.71, steelDark, solid: false)
        p.bx(-0.2, 0.2, length * 0.5 - 0.2, length * 0.5 + 0.2, 0, 0.05, steelDark, solid: false)
        p.bx(-0.04, 0.04, length * 0.5 - 0.04, length * 0.5 + 0.04, 0.75, 0.87, steel, solid: false, shape: .cylinder)
        return true
    }

    /// A diner: coffee counter along the wall behind, a 0.9 m server lane, the stool counter with a footrail and a row
    /// of stools, open at the right-hand end so staff (and people) can get behind it. Footprint `length` x 2.95 m.
    @discardableResult
    static func dinerCounter(_ p: Placer, length: Float = 3.6, cushion c: Int = 0, style: Int = 1) -> Bool {
        let L = max(length, 2.6), h = L * 0.5
        guard take(p, -h, h, 0, 2.95) else { return false }
        // The back counter, with a pie case, coffee machines and a menu board above.
        drawRun(p, length: L, segs: [.drawers(0.6), .fill, .sink, .fill], style: style, upper: false, ceiling: 2.6, clutter: true, fridgeColor: 0)
        p.bx(-L * 0.4, L * 0.4, 0, 0.03, 1.55, 2.35, blackMetal, solid: false)
        for i in 0..<4 {
            let y = 1.75 + Float(i) * 0.14
            p.bx(-L * 0.34, L * 0.34 - Float(i % 2) * 0.6, 0.03, 0.04, y, y + 0.03, plate, solid: false)
        }
        // The stool counter, leaving the right-hand end open.
        let c0 = -h, c1 = h - 1.0
        let cm = Skin(.linen, 0)
        p.bx(c0, c1, 1.55, 2.12, 0, 1.0, cm)
        p.bx(c0 - 0.02, c1 + 0.02, 1.52, 2.25, 1.0, 1.05, look(style).top == .limewash ? Skin(.limewash, 0) : Skin(look(style).top, look(style).topTint))
        p.bx(c0, c1, 2.12, 2.14, 0.38, 0.52, cushion(c), solid: false)
        p.rod(float3(c0 + 0.05, 0.16, 2.2), float3(c1 - 0.05, 0.16, 2.2), 0.022, steel)
        p.bx(c0 + 0.04, c0 + 0.08, 2.08, 2.2, 0, 0.16, steel, solid: false)
        p.bx(c1 - 0.08, c1 - 0.04, 2.08, 2.2, 0, 0.16, steel, solid: false)
        let n = max(2, Int((c1 - c0 - 0.2) / 0.62))
        for i in 0..<n {
            let u = c0 + 0.1 + (c1 - c0 - 0.2) * (Float(i) + 0.5) / Float(n)
            stoolBuild(p.moved(u, 2.5), 0.74, cushion(c), steel)
        }
        return true
    }

    // MARK: islands and furniture

    /// A kitchen island: cabinets (doors on the -v side, at the back), a worktop, and a raised breakfast bar on the +v
    /// side with stools. The bar and its ends are solid up to 1.07 m: chest-high cover. Footprint (length + 0.1) x about
    /// 1.0 m, 1.5 m with stools.
    @discardableResult
    static func island(_ p: Placer, length: Float = 2.0, style: Int = 0, stools: Bool = true, bar: Bool = true) -> Bool {
        let L = max(length, 1.0), h = L * 0.5 + 0.03
        guard take(p, -h, h, 0, stools ? 1.5 : 1.02) else { return false }
        let l = look(style)
        // Cabinets with their doors toward -v: build them in a placer turned to face the other way.
        let q = p.turned(2).moved(0, -0.58)
        var u = -L * 0.5
        let n = max(1, Int((L / 0.7).rounded()))
        let mw = L / Float(n)
        for _ in 0..<n {
            cabinet(q, -(u + mw), -u, d: 0.58, h: 0.86, l)
            u += mw
        }
        let ex = L * 0.5
        p.box(-ex - 0.02, ex + 0.02, -0.03, 0.58, 0.86, counterH, l.top, tint: l.topTint)
        if bar {
            p.box(-ex - 0.02, ex + 0.02, 0.56, 0.62, 0.91, 1.02, l.carcass, tint: l.carcassTint)
            p.box(-ex - 0.02, ex + 0.02, 0.56, 1.02, 1.02, 1.07, l.top, tint: l.topTint)
            for s: Float in [-1, 1] {
                let a = s * (ex - 0.025)
                p.box(min(a - 0.03, a + 0.03), max(a - 0.03, a + 0.03), 0.58, 0.98, 0, 1.02, l.door, tint: l.doorTint)
            }
        } else {
            p.box(-ex - 0.02, ex + 0.02, 0.58, 0.98, 0.86, counterH, l.top, tint: l.topTint)
            for s: Float in [-1, 1] {
                let a = s * (ex - 0.025)
                p.box(min(a - 0.03, a + 0.03), max(a - 0.03, a + 0.03), 0.58, 0.98, 0, 0.86, l.door, tint: l.doorTint)
            }
        }
        if stools {
            let m = max(1, Int((L - 0.1) / 0.6))
            for i in 0..<m {
                let su = -L * 0.5 + L * (Float(i) + 0.5) / Float(m)
                stoolBuild(p.moved(su, 0.88), bar ? 0.75 : 0.65, cushion(4), steelDark)
            }
        }
        return true
    }

    /// A dining-room sideboard (buffet), 0.85 m high with a lamp and a vase on it. `width` 1.2 to 2.0, 0.45 m deep.
    @discardableResult
    static func sideboard(_ p: Placer, width: Float = 1.5, wood w: Int = 1) -> Bool {
        let hw = width * 0.5
        guard take(p, -hw, hw, 0, 0.48, side: 0.3) else { return false }
        let k = wood(w)
        p.bx(-hw, hw, 0.02, 0.40, 0, 0.09, blackMetal, solid: false)
        p.bx(-hw, hw, 0, 0.45, 0.09, 0.80, k)
        let n = max(2, Int((width / 0.5).rounded()))
        let mw = width / Float(n)
        for i in 0..<n {
            let a = -hw + mw * Float(i), b = a + mw
            p.bx(a + 0.01, b - 0.01, 0.45, 0.465, 0.12, 0.78, Skin(k.mat, k.tint == 0 ? 0 : 0), solid: false)
            p.bx(a + mw * 0.5 - 0.1, a + mw * 0.5 + 0.1, 0.465, 0.49, 0.62, 0.65, steel, solid: false)
        }
        p.bx(-hw - 0.02, hw + 0.02, 0, 0.47, 0.80, 0.84, k)
        let lampU = -hw + 0.25
        p.bx(lampU - 0.07, lampU + 0.07, 0.15, 0.29, 0.84, 0.92, glass, solid: false, shape: .cylinder)
        p.bx(lampU - 0.13, lampU + 0.13, 0.09, 0.35, 0.92, 1.18, Skin(.linen, 0), solid: false, shape: .cylinder)
        p.bx(hw - 0.3, hw - 0.18, 0.18, 0.30, 0.84, 1.06, Skin(.linen, 53), solid: false, shape: .cylinder)
        return true
    }

    /// A china cabinet: a wooden base with doors and a glazed top, 1.95 m tall, 0.42 m deep, `width` 0.9 to 1.3. A tall
    /// piece that breaks lines of sight; keep it off window walls.
    @discardableResult
    static func chinaCabinet(_ p: Placer, width: Float = 1.1, wood w: Int = 1) -> Bool {
        let hw = width * 0.5
        guard take(p, -hw, hw, 0, 0.45, side: 0.3) else { return false }
        let k = wood(w)
        p.bx(-hw, hw, 0, 0.42, 0, 0.90, k)
        p.bx(-hw + 0.03, -0.005, 0.42, 0.435, 0.08, 0.86, k, solid: false)
        p.bx(0.005, hw - 0.03, 0.42, 0.435, 0.08, 0.86, k, solid: false)
        p.bx(-0.05, -0.03, 0.435, 0.46, 0.4, 0.6, steel, solid: false)
        p.bx(0.03, 0.05, 0.435, 0.46, 0.4, 0.6, steel, solid: false)
        p.bx(-hw, hw, 0, 0.04, 0.90, 1.95, k)
        for s: Float in [-1, 1] { p.bx(s > 0 ? hw - 0.04 : -hw, s > 0 ? hw : -hw + 0.04, 0, 0.42, 0.90, 1.95, k) }
        p.bx(-hw, hw, 0, 0.45, 1.92, 1.97, k)
        p.bx(-hw + 0.04, hw - 0.04, 0.04, 0.42, 0.90, 0.94, k)
        p.bx(-hw + 0.05, hw - 0.05, 0.40, 0.41, 0.96, 1.90, glass, solid: false)
        for y in [1.28 as Float, 1.58, 1.86] {
            p.bx(-hw + 0.04, hw - 0.04, 0.05, 0.38, y - 0.015, y, k, solid: false)
        }
        for (i, y) in [1.28 as Float, 1.58].enumerated() {
            for j in 0..<3 {
                let u = -hw + 0.14 + Float(j) * (width - 0.28) / 2
                p.bx(u - 0.09, u + 0.09, 0.12, 0.30, y, y + 0.16 + Float(i) * 0.02, plate, solid: false, shape: .cylinder)
            }
        }
        return true
    }
}

// MARK: - restaurant kitchens

extension KitKitchen {
    /// One appliance on a restaurant cook line.
    enum LineUnit: Equatable {
        case range      // 0.9 m, four burners and ovens below
        case griddle    // 0.9 m flat top
        case fryer      // 0.45 m, two baskets
        case grill      // 0.9 m charbroiler
        case prep       // 0.6 m refrigerated prep counter
        case gap        // 0.3 m of bare steel worktop

        var width: Float {
            switch self {
            case .range, .griddle, .grill: return 0.9
            case .fryer: return 0.45
            case .prep: return 0.6
            case .gap: return 0.3
            }
        }
    }

    private static let cardboard = Skin(.linen, CityTint.wall(2))

    /// A stainless prep table 0.75 m deep, top at 0.91 m. Open legs with an under-shelf, or `closed` (cabinet base with
    /// doors: cover). `shelf` adds a wall shelf at 1.4 m on posts. `length` 1.0 to 3.0.
    @discardableResult
    static func prepTable(_ p: Placer, length: Float = 1.8, closed: Bool = false, shelf: Bool = false, items: Bool = true) -> Bool {
        let h = length * 0.5
        guard take(p, -h, h, 0, 0.78, side: 0.35) else { return false }
        var r = seed(p)
        p.bx(-h, h, 0, 0.75, 0.86, 0.91, steel)
        p.bx(-h, h, 0, 0.03, 0.91, 0.99, steel, solid: false)
        if closed {
            p.bx(-h + 0.03, h - 0.03, 0.02, 0.72, 0.08, 0.86, steelDark)
            p.bx(-h + 0.03, h - 0.03, 0.03, 0.72, 0, 0.08, blackMetal, solid: false)
            let n = max(1, Int((length / 0.7).rounded()))
            let w = (length - 0.06) / Float(n)
            for i in 0..<n {
                let a = -h + 0.03 + w * Float(i)
                p.bx(a + 0.01, a + w - 0.01, 0.72, 0.735, 0.12, 0.82, steel, solid: false)
                p.bx(a + w * 0.5 - 0.1, a + w * 0.5 + 0.1, 0.735, 0.76, 0.72, 0.745, steelDark, solid: false)
            }
        } else {
            for sx: Float in [-1, 1] { for sv: Float in [0, 1] {
                let u = sx * (h - 0.06), v = 0.06 + sv * 0.63
                p.bx(u - 0.025, u + 0.025, v - 0.025, v + 0.025, 0, 0.86, steel, solid: false)
            } }
            p.bx(-h + 0.04, h - 0.04, 0.04, 0.71, 0.22, 0.25, steel, solid: false)
            if items {
                var u = -h + 0.15
                while u + 0.5 < h - 0.1 {
                    p.bx(u, u + 0.42, 0.12, 0.58, 0.25, 0.25 + 0.14 + r.range(0, 0.1), cardboard, solid: false)
                    u += 0.55
                }
            }
        }
        if shelf {
            for sx: Float in [-1, 1] { let u = sx * (h - 0.03); p.bx(u - 0.02, u + 0.02, 0, 0.04, 0.91, 1.46, steel, solid: false) }
            p.bx(-h, h, 0, 0.30, 1.40, 1.44, steel)
            if items {
                var u = -h + 0.12
                while u + 0.3 < h - 0.1 {
                    let hgt = 0.12 + r.range(0, 0.14)
                    p.bx(u, u + 0.22, 0.06, 0.26, 1.44, 1.44 + hgt, r.chance(0.5) ? plate : steel, solid: false, shape: .cylinder)
                    u += 0.32
                }
            }
        }
        if items {
            let a = -h + 0.2
            p.bx(a, a + 0.5, 0.12, 0.44, 0.91, 0.93, Skin(.floor, 7), solid: false)
            if length > 1.5 {
                p.bx(h - 0.55, h - 0.15, 0.12, 0.5, 0.91, 1.0, steelDark, solid: false)
                p.bx(h - 0.5, h - 0.2, 0.17, 0.45, 1.0, 1.04, Skin(.lawn, 2), solid: false)
            }
        }
        return true
    }

    /// A restaurant cook line: appliances in a row (steel, 0.8 m deep, 0.91 m top, a riser at the back), a heat shelf at
    /// 1.4 m and, with `hood`, a canopy hood from 1.95 m to the ceiling. Footprint `sum of unit widths` x 0.95 m (hood
    /// overhangs to 1.15 m). A line is a long run of waist-high cover with a tall steel riser at the back.
    @discardableResult
    static func cookLine(_ p: Placer, units: [LineUnit] = [.fryer, .range, .griddle, .gap, .grill, .prep], hood: Bool = true, ceiling: Float = 3.0) -> Bool {
        let total = units.reduce(0) { $0 + $1.width }
        let h = total * 0.5
        guard take(p, -h, h, 0, 0.95, side: 0.3, front: 0.6) else { return false }
        var u = -h
        for unit in units {
            let a = u, b = u + unit.width, c = (a + b) * 0.5
            u = b
            if unit == .gap {
                p.bx(a, b, 0, 0.8, 0.86, 0.91, steel)
                p.bx(a, b, 0.02, 0.78, 0.08, 0.86, steelDark)
                continue
            }
            p.bx(a, b, 0.03, 0.74, 0, 0.08, blackMetal, solid: false)
            p.bx(a, b, 0, 0.80, 0.08, 0.88, steelDark)
            p.bx(a, b, 0, 0.80, 0.88, 0.91, steel)
            p.bx(a, b, 0, 0.07, 0.91, 1.16, steel)
            // Doors and knobs on the front.
            if unit != .fryer {
                p.bx(a + 0.04, c - 0.01, 0.80, 0.815, 0.16, 0.74, steel, solid: false)
                p.bx(c + 0.01, b - 0.04, 0.80, 0.815, 0.16, 0.74, steel, solid: false)
            } else {
                p.bx(a + 0.04, b - 0.04, 0.80, 0.815, 0.16, 0.74, steel, solid: false)
            }
            for k in 0..<(unit == .fryer ? 2 : 4) {
                let kx = a + (b - a) * (Float(k) + 0.5) / Float(unit == .fryer ? 2 : 4)
                p.bx(kx - 0.025, kx + 0.025, 0.80, 0.84, 0.80, 0.85, blackMetal, solid: false, shape: .cylinder)
            }
            switch unit {
            case .range:
                for (du, v) in [(-0.22, 0.2), (0.22, 0.2), (-0.22, 0.56), (0.22, 0.56)] as [(Float, Float)] {
                    p.bx(c + du - 0.12, c + du + 0.12, v - 0.12, v + 0.12, 0.91, 0.935, blackMetal, solid: false)
                    p.bx(c + du - 0.06, c + du + 0.06, v - 0.06, v + 0.06, 0.935, 0.95, steelDark, solid: false, shape: .cylinder)
                }
            case .griddle:
                p.bx(a + 0.03, b - 0.03, 0.1, 0.78, 0.91, 0.925, blackMetal, solid: false)
                p.bx(a + 0.03, b - 0.03, 0.1, 0.13, 0.925, 0.96, steel, solid: false)
            case .fryer:
                for s: Float in [-1, 1] {
                    p.bx(c + s * 0.105 - 0.08, c + s * 0.105 + 0.08, 0.14, 0.62, 0.91, 0.94, blackMetal, solid: false)
                    p.rod(float3(c + s * 0.105, 0.94, 0.62), float3(c + s * 0.105, 0.97, 0.9), 0.012, steelDark)
                }
            case .grill:
                p.bx(a + 0.04, b - 0.04, 0.1, 0.76, 0.91, 0.94, blackMetal, solid: false)
                for k in 0..<8 {
                    let gu = a + 0.1 + Float(k) * (b - a - 0.2) / 7
                    p.bx(gu - 0.012, gu + 0.012, 0.1, 0.76, 0.94, 0.96, Skin(.wagon, 0), solid: false)
                }
            case .prep:
                p.bx(a + 0.04, b - 0.04, 0.12, 0.7, 0.91, 0.99, steel, solid: false)
                for k in 0..<3 {
                    let gu = a + 0.08 + Float(k) * 0.145
                    p.bx(gu, gu + 0.12, 0.2, 0.62, 0.99, 1.03, k == 1 ? Skin(.lawn, 2) : Skin(.wagon, 0), solid: false)
                }
            case .gap:
                break
            }
        }
        // Heat shelf and its posts.
        p.bx(-h, h, 0, 0.30, 1.38, 1.42, steel)
        for sx: Float in [-1, 1] { let x = sx * (h - 0.03); p.bx(x - 0.02, x + 0.02, 0, 0.04, 1.16, 1.42, steel, solid: false) }
        if hood {
            p.bx(-h - 0.1, h + 0.1, 0, 1.15, 1.95, 2.45, steel, shape: .wedgeNZ)
            p.bx(-h - 0.1, h + 0.1, 1.15, 1.17, 1.95, 2.05, steelDark, solid: false)
            let cx = min(max(0, -h + 0.5), h)
            _ = cx
            p.bx(-0.35, 0.35, 0, 0.55, 2.45, max(ceiling, 2.6), steel)
        }
        return true
    }

    /// An expo pass: a steel counter with a heat shelf and orange heat lamps over it, between a kitchen and a dining
    /// room. 0.7 m deep, top at 0.91 m, shelf at 1.7 m, `length` 1.6 to 3.6.
    @discardableResult
    static func expoPass(_ p: Placer, length: Float = 2.4) -> Bool {
        let h = length * 0.5
        guard take(p, -h, h, 0, 0.75, side: 0.4, front: 0.5) else { return false }
        p.bx(-h, h, 0.03, 0.62, 0, 0.08, blackMetal, solid: false)
        p.bx(-h, h, 0, 0.68, 0.08, 0.88, steelDark)
        p.bx(-h, h, 0, 0.75, 0.88, 0.91, steel)
        p.bx(-h + 0.03, h - 0.03, 0.68, 0.69, 0.14, 0.82, steel, solid: false)
        for sx: Float in [-1, 1] { let x = sx * (h - 0.04); p.bx(x - 0.025, x + 0.025, 0.32, 0.37, 0.91, 1.74, steel, solid: false) }
        p.bx(-h, h, 0.12, 0.60, 1.70, 1.74, steel)
        let n = max(2, Int(length / 0.6))
        for i in 0..<n {
            let u = -h + length * (Float(i) + 0.5) / Float(n)
            p.bx(u - 0.22, u + 0.22, 0.25, 0.45, 1.58, 1.70, Skin(.linen, 10), solid: false)
            p.bx(u - 0.2, u + 0.2, 0.27, 0.43, 1.575, 1.58, Skin(.wagon, 0), solid: false)
        }
        p.rod(float3(-h + 0.1, 1.4, 0.55), float3(h - 0.1, 1.4, 0.55), 0.015, steel)
        return true
    }

    /// A walk-in cooler: an insulated box `width` x `depth` x `height` with a door and a compressor on top. Solid and tall
    /// (a building-block of cover, and a line-of-sight blocker); not for window walls.
    @discardableResult
    static func walkInCooler(_ p: Placer, width: Float = 2.4, depth: Float = 1.9, height: Float = 2.35) -> Bool {
        let h = width * 0.5
        guard take(p, -h, h, 0, depth + 0.1) else { return false }
        let body = Skin(.linen, 6)
        p.bx(-h, h, 0.04, depth - 0.04, 0, 0.05, blackMetal, solid: false)
        p.bx(-h, h, 0, depth, 0.05, height, body)
        // Panel seams on the front and the sides.
        var u = -h + 0.6
        while u < h - 0.2 {
            p.bx(u - 0.006, u + 0.006, depth, depth + 0.008, 0.05, height, steelDark, solid: false)
            u += 0.6
        }
        var v: Float = 0.6
        while v < depth - 0.2 {
            p.bx(-h - 0.008, -h, v - 0.006, v + 0.006, 0.05, height, steelDark, solid: false)
            p.bx(h, h + 0.008, v - 0.006, v + 0.006, 0.05, height, steelDark, solid: false)
            v += 0.6
        }
        // The door, with its frame, handle and a small window.
        let d0 = h - 1.25, d1 = h - 0.35
        p.bx(d0 - 0.04, d1 + 0.04, depth, depth + 0.03, 0.05, 2.12, steelDark, solid: false)
        p.bx(d0, d1, depth + 0.03, depth + 0.06, 0.09, 2.08, steel, solid: false)
        p.bx(d1 - 0.12, d1 - 0.08, depth + 0.06, depth + 0.12, 0.9, 1.3, steelDark, solid: false)
        p.bx(d0 + 0.3, d1 - 0.3, depth + 0.06, depth + 0.075, 1.4, 1.7, blackMetal, solid: false)
        // Compressor on top.
        p.bx(-h + 0.3, -h + 1.1, 0.3, 0.85, height, height + 0.32, steelDark)
        p.bx(-h + 0.35, -h + 1.05, 0.85, 0.87, height + 0.04, height + 0.28, blackMetal, solid: false)
        return true
    }

    /// A dish pit: a dirty table with a plate rack, a three-bowl sink with a spray tap, a hood-type dishwasher with a
    /// clean table and an overhead shelf. 3.6 m wide, 0.8 m deep; the dishwasher is 1.65 m tall.
    @discardableResult
    static func dishStation(_ p: Placer) -> Bool {
        guard take(p, -1.8, 1.8, 0, 0.85, side: 0.3, front: 0.6) else { return false }
        func table(_ a: Float, _ b: Float) {
            p.bx(a, b, 0, 0.76, 0.86, 0.91, steel)
            p.bx(a, b, 0, 0.03, 0.91, 1.0, steel, solid: false)
            for sx in [a + 0.05, b - 0.05] { for v: Float in [0.05, 0.71] { p.bx(sx - 0.025, sx + 0.025, v - 0.025, v + 0.025, 0, 0.86, steel, solid: false) } }
            p.bx(a + 0.04, b - 0.04, 0.04, 0.72, 0.2, 0.23, steel, solid: false)
        }
        table(-1.8, -0.8)
        // The sink: three bowls.
        p.bx(-0.8, 0.5, 0, 0.78, 0.08, 0.86, steelDark)
        p.bx(-0.8, 0.5, 0, 0.78, 0.86, 0.91, steel)
        for i in 0..<3 {
            let a = -0.74 + Float(i) * 0.4
            p.bx(a, a + 0.34, 0.14, 0.64, 0.91, 0.92, blackMetal, solid: false)
        }
        p.bx(-0.8, 0.5, 0, 0.04, 0.91, 1.25, steel, solid: false)
        p.rod(float3(-0.45, 0.91, 0.06), float3(-0.45, 1.5, 0.06), 0.017, steel)
        p.rod(float3(-0.45, 1.5, 0.06), float3(-0.45, 1.38, 0.4), 0.014, steel)
        p.rod(float3(-0.05, 0.91, 0.06), float3(-0.05, 1.5, 0.06), 0.017, steel)
        p.rod(float3(-0.05, 1.5, 0.06), float3(-0.05, 1.38, 0.4), 0.014, steel)
        // The dishwasher and the clean table.
        p.bx(0.5, 1.45, 0, 0.78, 0.08, 0.91, steelDark)
        p.bx(0.5, 1.45, 0.02, 0.76, 0, 0.08, blackMetal, solid: false)
        p.bx(0.56, 1.39, 0, 0.74, 0.91, 1.65, steel)
        p.bx(0.62, 1.33, 0.74, 0.755, 0.98, 1.5, blackMetal, solid: false)
        p.bx(0.6, 1.35, 0.755, 0.80, 1.52, 1.58, steelDark, solid: false)
        table(1.45, 2.45 - 0.65)
        // Plate racks and stacks.
        for (i, u) in [-1.5 as Float, -1.1, 1.65].enumerated() {
            p.bx(u - 0.12, u + 0.12, 0.2, 0.44, 0.91, 0.91 + 0.1 + Float(i) * 0.06, plate, solid: false, shape: .cylinder)
        }
        p.bx(-1.8, -0.8, 0.0, 0.3, 1.5, 1.54, steel)
        for sx in [-1.78, -0.82] as [Float] { p.bx(sx - 0.02, sx + 0.02, 0, 0.04, 0.91, 1.5, steel, solid: false) }
        return true
    }

    /// Wire storage shelving, 5 tiers up to 1.8 m, `width` x 0.5 m. Stocked with boxes and tubs: partial cover and a
    /// line-of-sight breaker. `width` 0.9 to 1.8.
    @discardableResult
    static func wireShelving(_ p: Placer, width: Float = 1.2, depth: Float = 0.5, stocked: Bool = true) -> Bool {
        let h = width * 0.5
        guard take(p, -h, h, 0, depth, side: 0.3) else { return false }
        // Scanned steel shelving, a unit per metre or so.
        let units = Swift.max(1, Int((width / 1.05).rounded()))
        let uw = width / Float(units)
        if PropCatalog.has("steel_frame_shelves_01") && uw > 0.9 {
            for i in 0..<units {
                let a = -h + uw * Float(i)
                p.fitModel([("steel_frame_shelves_01", 0)], a + 0.01, a + uw - 0.01, 0, depth, height: 1.9, minScale: 0.75, squash: true)
            }
            return true
        }
        var r = seed(p)
        let ys: [Float] = [0.18, 0.62, 1.06, 1.5, 1.82]
        for sx: Float in [-1, 1] { for sv: Float in [0, 1] {
            let u = sx * (h - 0.02), v = 0.02 + sv * (depth - 0.04)
            p.bx(u - 0.018, u + 0.018, v - 0.018, v + 0.018, 0, 1.84, steel, solid: false)
        } }
        for y in ys { p.bx(-h, h, 0, depth, y - 0.02, y, steel) }
        if stocked {
            for y in ys.dropLast() {
                var u = -h + 0.06
                while u + 0.25 < h - 0.05 {
                    let w = 0.22 + r.range(0, 0.18)
                    let hh = 0.18 + r.range(0, 0.22)
                    let e = min(u + w, h - 0.04)
                    switch r.int(3) {
                    case 0: p.bx(u, e, 0.04, depth - 0.04, y, y + hh, cardboard)
                    case 1: p.bx(u, e, 0.05, depth - 0.05, y, y + hh * 0.8, Skin(.concrete, 6), shape: .cylinder)
                    default: p.bx(u, e, 0.04, depth - 0.04, y, y + hh * 0.7, plate)
                    }
                    u = e + 0.04
                }
            }
        }
        return true
    }

    /// A hanging pot rack with pans and ladles over a worktop or island: 1.0 to 1.8 m, bar at 2.05 m, pans to 1.8 m.
    /// Non-solid, nothing to bump into. With `reserve: false` it just hangs there (put it over an island you reserved:
    /// `p.moved(0, 0.3)`), otherwise it reserves its own floor footprint.
    @discardableResult
    static func potRack(_ p: Placer, length: Float = 1.2, ceiling: Float = 2.7, reserve: Bool = true) -> Bool {
        let h = length * 0.5
        if reserve { guard take(p, -h, h, 0, 0.5, side: 0.1, front: 0.1) else { return false } }
        let top = max(ceiling, 2.3)
        p.rod(float3(-h, 2.1, 0.2), float3(h, 2.1, 0.2), 0.016, steelDark)
        for sx: Float in [-1, 1] { p.rod(float3(sx * (h - 0.05), 2.1, 0.2), float3(sx * (h - 0.05), top, 0.2), 0.007, steelDark) }
        let n = max(2, Int(length / 0.25))
        for i in 0..<n {
            let u = -h + length * (Float(i) + 0.5) / Float(n)
            p.rod(float3(u, 2.1, 0.2), float3(u, 1.98, 0.2), 0.005, steelDark)
            let big = i % 2 == 0
            let r: Float = big ? 0.12 : 0.09
            p.bx(u - r, u + r, 0.2 - r, 0.2 + r, 1.84, 1.84 + (big ? 0.1 : 0.12), i % 3 == 0 ? Skin(.wagon, 0) : blackMetal, solid: false, shape: .cylinder)
            p.rod(float3(u, 1.98, 0.2), float3(u, 1.94, 0.2), 0.012, steelDark)
        }
        return true
    }

    /// A rolling kitchen cart, 0.6 x 0.45 m, top at 0.85 m, with a shelf below and a handle.
    @discardableResult
    static func kitchenCart(_ p: Placer, wood w: Int = 2) -> Bool {
        guard p.reserve(-0.32, 0.32, 0, 0.48) else { return false }
        let k = wood(w)
        p.bx(-0.3, 0.3, 0.02, 0.46, 0.80, 0.85, k)
        p.bx(-0.28, 0.28, 0.04, 0.44, 0.28, 0.31, k, solid: false)
        for sx: Float in [-1, 1] { for sv: Float in [0, 1] {
            let u = sx * 0.27, v = 0.06 + sv * 0.36
            p.bx(u - 0.018, u + 0.018, v - 0.018, v + 0.018, 0.05, 0.80, steel, solid: false)
            p.bx(u - 0.025, u + 0.025, v - 0.025, v + 0.025, 0, 0.05, blackMetal, solid: false, shape: .cylinder)
        } }
        p.rod(float3(-0.27, 0.85, 0.03), float3(-0.27, 1.0, 0.03), 0.012, steel)
        p.rod(float3(0.27, 0.85, 0.03), float3(0.27, 1.0, 0.03), 0.012, steel)
        p.rod(float3(-0.27, 1.0, 0.03), float3(0.27, 1.0, 0.03), 0.012, steel)
        p.bx(-0.2, 0.0, 0.1, 0.34, 0.85, 0.93, plate, solid: false, shape: .cylinder)
        p.bx(0.06, 0.24, 0.1, 0.3, 0.85, 0.9, Skin(.wagon, 0), solid: false, shape: .cylinder)
        return true
    }

    /// A canteen serving line: a steel counter with heated wells, a sneeze guard and a tray rail on the customer side.
    /// `length` 2.4 to 6.0; 0.9 m deep plus the 0.2 m tray rail; top at 0.91 m. Staff work behind it (at the -v side the
    /// counter is against the wall: leave it to a section to put the kitchen there).
    @discardableResult
    static func buffetLine(_ p: Placer, length: Float = 3.6, style: Int = 1) -> Bool {
        let h = length * 0.5
        guard take(p, -h, h, 0, 1.15, side: 0.3, front: 0.7) else { return false }
        let l = look(style)
        p.bx(-h, h, 0.03, 0.78, 0, 0.08, blackMetal, solid: false)
        p.bx(-h, h, 0, 0.85, 0.08, 0.86, steelDark)
        p.bx(-h + 0.02, h - 0.02, 0.85, 0.865, 0.12, 0.82, Skin(l.door, l.doorTint), solid: false)
        p.bx(-h, h, 0, 0.9, 0.86, 0.91, steel)
        p.bx(-h, h, 0.9, 1.0, 0.82, 0.86, steel, solid: false)
        p.bx(-h + 0.02, h - 0.02, 1.0, 1.1, 0.82, 0.84, steel, solid: false)
        p.rod(float3(-h + 0.05, 0.84, 1.1), float3(h - 0.05, 0.84, 1.1), 0.018, steelDark)
        let n = max(2, Int((length - 0.2) / 0.62))
        let food: [UInt8] = [CityTint.siding(1), CityTint.wall(3), 8, CityTint.wall(2), 2, CityTint.wall(8)]
        for i in 0..<n {
            let u = -h + 0.1 + (length - 0.2) * (Float(i) + 0.5) / Float(n)
            let w = (length - 0.2) / Float(n) * 0.5 - 0.03
            p.bx(u - w, u + w, 0.14, 0.76, 0.91, 0.94, blackMetal, solid: false)
            p.bx(u - w + 0.03, u + w - 0.03, 0.18, 0.72, 0.94, 0.98, Skin(.linen, food[i % food.count]), solid: false)
        }
        // Sneeze guard: glass on posts, a rail and a heat lamp.
        let posts = max(2, Int(length / 1.2) + 1)
        for i in 0..<posts {
            let u = -h + 0.06 + (length - 0.12) * Float(i) / Float(posts - 1)
            p.bx(u - 0.02, u + 0.02, 0.76, 0.80, 0.91, 1.42, steel, solid: false)
        }
        p.bx(-h + 0.04, h - 0.04, 0.78, 0.795, 1.14, 1.40, glass, solid: false)
        p.bx(-h, h, 0.55, 0.82, 1.40, 1.44, steel, solid: false)
        return true
    }

    /// A commercial bin: the game's metal trash can, 0.6 x 0.6 m, solid.
    @discardableResult
    static func kitchenBin(_ p: Placer) -> Bool {
        guard take(p, -0.32, 0.32, 0, 0.6, side: 0.3, front: 0.4) else { return false }
        p.prop("metal_trash_can", 0, 0.3, y: 0.06, scale: 0.85, solid: float3(0.6, 0.9, 0.56))
        return true
    }
}

// MARK: - room furnishers

/// A room seen as a plan: `a` along the room's long axis and `b` across, in metres from its a0/b0 corner, so the
/// furnishers don't care which way the building runs.
fileprivate struct Plan {
    let room: DecorRoom
    let ctx: DecorContext

    enum Face { case plusA, minusA, plusB, minusB }

    var W: Float { room.width }
    var D: Float { room.depth }
    func length(_ w: DecorRoom.Wall) -> Float { room.wallLength(w) }
    /// How far it is from this wall to the opposite one.
    func across(_ w: DecorRoom.Wall) -> Float { (w == .b0 || w == .b1) ? D : W }
    func opposite(_ w: DecorRoom.Wall) -> DecorRoom.Wall {
        switch w { case .a0: return .a1; case .a1: return .a0; case .b0: return .b1; case .b1: return .b0 }
    }

    /// A placer against wall `w`, `s` metres along it from its start, facing into the room.
    func wall(_ w: DecorRoom.Wall, _ s: Float) -> Placer {
        ctx.placer(room, wall: w, at: min(max(s / max(length(w), 0.01), 0), 1))
    }

    /// A placer at (a, b) of the plan, facing along the given axis.
    func at(_ a: Float, _ b: Float, _ face: Face) -> Placer {
        let base = ctx.placer(room, wall: .b0, at: min(max(a / max(W, 0.01), 0), 1)).moved(0, b)
        let aDir: float2 = room.record.alongX ? float2(1, 0) : float2(0, 1)
        let want: float2
        switch face {
        case .plusB: want = base.forward
        case .minusB: want = -base.forward
        case .plusA: want = aDir
        case .minusA: want = -aDir
        }
        for k in 0..<4 where simd_dot(base.turned(k).forward, want) > 0.9 { return base.turned(k) }
        return base
    }

    /// Where windows cut the wall, as ranges of `s` (metres along it from its start), with a little margin.
    func windows(_ w: DecorRoom.Wall) -> [ClosedRange<Float>] {
        let rec = room.record
        guard rec.id >= 0 else { return [] }
        let style = rec.spec.facade.style
        guard style.ww > 0, style.floorHasWindows(room.floor.index, height: Float(rec.spec.floors) * style.fh + 1.0) else { return [] }
        let r = room.rect, inn = rec.inner, s = rec.spec
        let ext: Bool, lo: Float, mid: Float, hw: Float
        switch w {
        case .b0, .b1:
            ext = abs(w == .b0 ? r.b0 - inn.b0 : r.b1 - inn.b1) < 0.35
            lo = r.a0
            mid = rec.alongX ? (s.x0 + s.x1) * 0.5 : (s.z0 + s.z1) * 0.5
            hw = rec.alongX ? (s.x1 - s.x0) * 0.5 : (s.z1 - s.z0) * 0.5
        case .a0, .a1:
            ext = abs(w == .a0 ? r.a0 - inn.a0 : r.a1 - inn.a1) < 0.35
            lo = r.b0
            mid = rec.alongX ? (s.z0 + s.z1) * 0.5 : (s.x0 + s.x1) * 0.5
            hw = rec.alongX ? (s.z1 - s.z0) * 0.5 : (s.x1 - s.x0) * 0.5
        }
        guard ext else { return [] }
        return style.windowCentres(halfWidth: hw).map { c in (mid + c - style.ww * 0.5 - 0.15 - lo)...(mid + c + style.ww * 0.5 + 0.15 - lo) }
    }

    func windowed(_ w: DecorRoom.Wall, _ s0: Float, _ s1: Float) -> Bool {
        windows(w).contains { $0.lowerBound < s1 && $0.upperBound > s0 }
    }

    /// Walls, best first for a kitchen-like use: bare walls before windowed ones, longer before shorter, a little luck.
    func ranked() -> [DecorRoom.Wall] {
        DecorRoom.Wall.allCases.map { w -> (Float, DecorRoom.Wall) in
            (length(w) + ctx.rng.range(0, 0.6) - (windows(w).isEmpty ? 0 : 50), w)
        }.sorted { $0.0 > $1.0 }.map { $0.1 }
    }

    /// Walks along a wall trying to build something `minLen`...`maxLen` long, longest first; `build` gets the placer
    /// (centred on the stretch), its length and whether windows are in the way, and says whether it built. Returns what
    /// was built as ranges of `s`.
    @discardableResult
    func scan(_ w: DecorRoom.Wall, from: Float = 0, to: Float? = nil, minLen: Float, maxLen: Float, step: Float = 0.3,
              _ build: (Placer, Float, Bool) -> Bool) -> [(Float, Float)] {
        let end = min(to ?? length(w), length(w))
        var out: [(Float, Float)] = []
        var s = from
        while s + minLen <= end + 0.001 {
            var len = min(maxLen, end - s)
            var done = false
            while len >= minLen - 0.001 {
                if build(wall(w, s + len * 0.5), len, windowed(w, s, s + len)) {
                    out.append((s, s + len))
                    s += len
                    done = true
                    break
                }
                len -= step
            }
            if !done { s += step }
        }
        return out
    }

    /// Whether the footprint is free and everything already taken or kept clear is at least `margin` away (the room's own
    /// walls don't count: a piece may stand against them).
    static func clear(_ p: Placer, _ u0: Float, _ u1: Float, _ v0: Float, _ v1: Float, margin: Float) -> Bool {
        guard p.fits(u0, u1, v0, v1) else { return false }
        guard let a = p.area as? RoomArea else { return true }
        let r = p.rect(u0, u1, v0, v1).inset(-margin)
        return !a.keep.contains { $0.overlaps(r) } && !a.taken.contains { $0.overlaps(r) }
    }

    /// A free-standing piece at (a, b) whose footprint (u ±hu, v 0...depth) clears everything by `margin` as well.
    func free(_ a: Float, _ b: Float, _ face: Face = .plusB, hu: Float, depth: Float, margin: Float = 0.6, _ build: (Placer) -> Bool) -> Bool {
        let p = at(a, b, face)
        guard Plan.clear(p, -hu, hu, 0, depth, margin: margin) else { return false }
        return build(p)
    }

    static let nudges: [(Float, Float)] = [(0, 0), (0, 0.35), (0, -0.35), (0.4, 0), (-0.4, 0), (0, 0.7), (0, -0.7), (0.8, 0), (-0.8, 0),
                                           (0.4, 0.4), (-0.4, 0.4), (0.4, -0.4), (-0.4, -0.4), (0, 1.05), (0, -1.05), (0, 1.4), (0, -1.4)]

    /// Fills a region (plan metres) with a grid of identical-size pieces, `gap` apart, skipping cells that don't fit or
    /// that `skipChance` drops. Returns how many were built; `build` gets the placer (back centre) and the cell number.
    @discardableResult
    func scatter(a0: Float, a1: Float, b0: Float, b1: Float, hu: Float, depth: Float, gap: Float = 1.1, margin: Float = 0.6,
                 skipChance: Float = 0, maxCount: Int = 1000, _ build: (Placer, Int) -> Bool) -> Int {
        let pu = 2 * hu + gap, pv = depth + gap
        let nA = Int(((a1 - a0) + gap) / pu), nB = Int(((b1 - b0) + gap) / pv)
        guard nA > 0, nB > 0 else { return 0 }
        let sa = a0 + ((a1 - a0) - (Float(nA) * pu - gap)) * 0.5 + hu
        let sb = b0 + ((b1 - b0) - (Float(nB) * pv - gap)) * 0.5
        var n = 0, cell = 0
        // Middle rows first, so a room that can't take them all keeps its centre dressed.
        let rows = (0..<nB).sorted { abs(Float($0) - Float(nB - 1) * 0.5) < abs(Float($1) - Float(nB - 1) * 0.5) }
        for j in rows {
            for i in 0..<nA {
                cell += 1
                if n >= maxCount { return n }
                if skipChance > 0 && ctx.rng.chance(skipChance) { continue }
                // The cell as laid out, or nudged a little where something (a counter run, a door) is in the way.
                for (da, db) in Plan.nudges {
                    let p = at(sa + Float(i) * pu + da, sb + Float(j) * pv + db, .plusB)
                    guard Plan.clear(p, -hu, hu, 0, depth, margin: margin) else { continue }
                    if build(p, cell) { n += 1; break }
                }
            }
        }
        return n
    }
}

extension KitKitchen {
    enum RunKind { case full, secondary, kitchenette }

    /// The segments for a run `len` m long: the richest list that fits, mirrored half the time. Without `tall` the
    /// fridge and larder become base cabinets; without `hood` the cooker has no extractor.
    fileprivate static func runSegs(_ len: Float, _ kind: RunKind, tall: Bool, hood: Bool, _ ctx: DecorContext) -> [Seg] {
        var cands: [[Seg]]
        switch kind {
        case .full:
            cands = [[.fill], [.sink, .fill], [.fridge, .sink, .fill], [.fridge, .fill, .sink, .fill],
                     [.fridge, .fill, .range(hood: true), .fill, .sink],
                     [.fridge, .fill, .range(hood: true), .drawers(0.6), .fill, .sink, .dishwasher],
                     [.pantry, .fridge, .fill, .range(hood: true), .drawers(0.6), .fill, .sink, .dishwasher, .fill]]
        case .secondary:
            cands = [[.fill], [.fill, .drawers(0.6), .fill], [.fill, .sink, .fill], [.pantry, .fill, .drawers(0.6), .fill],
                     [.fill, .drawers(0.6), .fill, .sink, .dishwasher, .fill]]
        case .kitchenette:
            cands = [[.fill], [.sink, .fill], [.fridge, .sink, .fill], [.fridge, .fill, .sink, .fill], [.fridge, .fill, .sink, .dishwasher, .fill]]
        }
        func minLen(_ c: [Seg]) -> Float { c.reduce(0) { $0 + $1.width } + 0.45 * Float(c.filter { $0.isFill }.count) }
        var pick = cands[0]
        for c in cands where minLen(c) <= len { pick = c }
        pick = pick.map { seg in
            switch seg {
            case .fridge, .pantry: return tall ? seg : .cab(0.9)
            case .range: return .range(hood: hood)
            default: return seg
            }
        }
        if ctx.rng.chance(0.5) { pick.reverse() }
        return pick
    }

    /// The units for a cook line `len` m long.
    fileprivate static func lineUnits(_ len: Float, _ ctx: DecorContext) -> [LineUnit] {
        let pool: [LineUnit] = [.range, .fryer, .griddle, .gap, .grill, .prep, .range, .fryer, .prep]
        var out: [LineUnit] = [], w: Float = 0
        for u in pool where w + u.width <= len + 0.001 { out.append(u); w += u.width }
        if out.isEmpty { out = [.prep] }
        return out
    }

    private static func ceilingOf(_ room: DecorRoom) -> Float { min(max(room.height - 0.05, 2.4), 3.4) }

    // MARK: kitchens

    /// A home kitchen in any room from about 2 x 2 m up to 40 x 25 m: a full run (fridge, cooker with hood, sink,
    /// dishwasher, wall cabinets) on the best wall, a breakfast island with stools and a pot rack when the room is 3.6 m
    /// or more across, a second run opposite, extra runs on the other walls of big rooms, and a dining table with chairs
    /// in whatever floor is left. Tall things and wall cabinets stay off windowed walls; walkways stay at 1 m or more.
    static func furnishKitchen(_ room: DecorRoom, _ ctx: DecorContext) {
        room.record.use(room, .home)
        let f = Plan(room: room, ctx: ctx)
        guard f.W >= 1.9, f.D >= 1.9 else { return }
        let style = ctx.rng.int(styleCount), color = ctx.rng.int(3)
        let ceiling = ceilingOf(room)
        let walls = f.ranked()
        let main = walls[0]
        var fridgePlaced = false
        func run(_ p: Placer, _ len: Float, _ win: Bool, _ kind: RunKind) -> Bool {
            let segs = runSegs(len, kind, tall: !win, hood: !win, ctx)
            guard counterRun(p, length: len, segs: segs, style: style, upper: !win, ceiling: ceiling, fridgeColor: color) else { return false }
            if segs.contains(.fridge) { fridgePlaced = true }
            return true
        }
        let spans = f.scan(main, minLen: 1.2, maxLen: 5.8) { p, len, win in run(p, len, win, .full) }
        let across = f.across(main)
        var opposite = false
        if let best = spans.max(by: { $0.1 - $0.0 < $1.1 - $1.0 }) {
            if across >= 3.6 {
                let L = min(2.4, best.1 - best.0 - 0.4)
                if L >= 1.2 {
                    let mid = (best.0 + best.1) * 0.5
                    let p = f.wall(main, mid).moved(0, 1.8)
                    let stools = across >= 4.3
                    var len = L
                    while len >= 1.2 {
                        if island(p, length: len, style: style, stools: stools) {
                            if len >= 1.6 && ctx.rng.chance(0.5) { potRack(p.moved(0, 0.3), length: len - 0.4, ceiling: ceiling, reserve: false) }
                            break
                        }
                        len -= 0.3
                    }
                }
            }
        }
        if (across >= 2.5 && across < 3.6) || across >= 4.9 {
            let w = f.opposite(main)
            f.scan(w, minLen: 1.2, maxLen: 4.4) { p, len, win in run(p, len, win, .secondary) }
            opposite = true
        }
        if !fridgePlaced {
            for w in walls where !fridgePlaced {
                f.scan(w, minLen: 0.9, maxLen: 0.9) { p, _, win in !fridgePlaced && !win && fridge(p, color: color) && { fridgePlaced = true; return true }() }
            }
        }
        // Big rooms: more counters on the other walls.
        for w in walls where w != main && !(opposite && w == f.opposite(main)) && f.across(w) >= 5.5 && f.length(w) >= 3.0 && ctx.rng.chance(0.6) {
            f.scan(w, minLen: 1.5, maxLen: 3.6) { p, len, win in run(p, len, win, .secondary) }
        }
        // A table with chairs where there is room.
        if f.W * f.D >= 16 {
            let seats = (f.W >= 7 && f.D >= 6) ? [4, 6][ctx.rng.int(2)] : 4
            let hu: Float = seats >= 6 ? 1.45 : 0.95
            let wd = ctx.rng.int(5), cw = ctx.rng.int(3)
            f.scatter(a0: 0.3, a1: f.W - 0.3, b0: 0.3, b1: f.D - 0.3, hu: hu, depth: 1.7, margin: 0.7, skipChance: 0.1,
                      maxCount: max(1, Int(f.W * f.D / 40))) { p, _ in diningSet(p, seats: seats, wood: wd, chairWood: cw) }
        }
        // A bin by the main run.
        if let first = spans.first { kitchenBin(f.wall(main, first.1 + 0.4)) }
    }

    /// A break-room or office kitchenette: one counter run (sink, fridge, microwave, cabinets) on the best wall, a bin,
    /// and tables with chairs filling the room by size (about one set per 12 m2). Big rooms get a second run and a cart.
    static func furnishKitchenette(_ room: DecorRoom, _ ctx: DecorContext) {
        let f = Plan(room: room, ctx: ctx)
        guard f.W >= 1.9, f.D >= 1.9 else { return }
        let style = ctx.rng.chance(0.6) ? 1 : ctx.rng.int(styleCount), color = ctx.rng.int(3)
        let ceiling = ceilingOf(room)
        let walls = f.ranked()
        var fridgePlaced = false
        func run(_ p: Placer, _ len: Float, _ win: Bool, _ kind: RunKind) -> Bool {
            let segs = runSegs(len, kind, tall: !win, hood: false, ctx)
            guard counterRun(p, length: len, segs: segs, style: style, upper: !win, ceiling: ceiling, fridgeColor: color) else { return false }
            if segs.contains(.fridge) { fridgePlaced = true }
            return true
        }
        let main = walls[0]
        let spans = f.scan(main, minLen: 1.2, maxLen: min(4.0, f.length(main) - 0.6)) { p, len, win in run(p, len, win, .kitchenette) }
        if !fridgePlaced {
            for w in walls where !fridgePlaced {
                f.scan(w, minLen: 0.9, maxLen: 0.9) { p, _, win in !fridgePlaced && !win && fridge(p, color: color) && { fridgePlaced = true; return true }() }
            }
        }
        if f.W * f.D >= 36, f.across(main) >= 5 {
            f.scan(f.opposite(main), minLen: 1.2, maxLen: 3.6) { p, len, win in run(p, len, win, .secondary) }
        }
        if let first = spans.first { kitchenBin(f.wall(main, first.1 + 0.4)) }
        let area = f.W * f.D
        let count = max(1, Int(area / 12))
        let seats = 4
        let w = ctx.rng.int(5)
        var n = f.scatter(a0: 0.3, a1: f.W - 0.3, b0: 0.3, b1: f.D - 0.3, hu: 0.95, depth: 1.7, margin: 0.6, skipChance: 0.15, maxCount: count) { p, _ in
            diningSet(p, seats: seats, wood: w, chairWood: w, settings: false)
        }
        if n == 0 {
            n = f.scatter(a0: 0.3, a1: f.W - 0.3, b0: 0.3, b1: f.D - 0.3, hu: 0.8, depth: 1.6, margin: 0.55, maxCount: 1) { p, _ in
                bistroSet(p, seats: 4, wood: 2)
            }
        }
        if n == 0 {
            f.scatter(a0: 0.3, a1: f.W - 0.3, b0: 0.3, b1: f.D - 0.3, hu: 0.36, depth: 1.5, margin: 0.5, maxCount: 1) { p, _ in bistroSet(p, seats: 2) }
        }
        if area >= 36 {
            f.scatter(a0: 0.3, a1: f.W - 0.3, b0: 0.3, b1: f.D - 0.3, hu: 0.32, depth: 0.5, margin: 0.5, skipChance: 0.5, maxCount: 2) { p, _ in kitchenCart(p) }
        }
    }

    // MARK: dining rooms

    /// A dining room, home or banquet: tables with their chairs on a grid with 1.1 m aisles (4 seats up to 5 m wide,
    /// 6 to 10 seats in big halls), a sideboard and china cabinets on the long walls of rooms 4 m or more across, and in
    /// halls of six or more tables an overturned table or two as cover. Tiny rooms get a bistro pair or a round table.
    static func furnishDiningRoom(_ room: DecorRoom, _ ctx: DecorContext) {
        room.record.use(room, .home)
        let f = Plan(room: room, ctx: ctx)
        guard f.W >= 2.0, f.D >= 2.0 else { return }
        let wd = ctx.rng.int(5), cw = ctx.rng.chance(0.6) ? wd : ctx.rng.int(5)
        let cushionIndex = ctx.rng.chance(0.5) ? ctx.rng.int(6) : -1
        let walls = f.ranked()
        let big = min(f.W, f.D) >= 4.0
        if big {
            for w in walls.prefix(2) where f.length(w) >= 3.0 && ctx.rng.chance(0.75) {
                let L = f.length(w)
                var placed = false
                f.scan(w, from: max(0, L * 0.5 - 1.8), to: min(L, L * 0.5 + 1.8), minLen: 1.2, maxLen: 1.8) { p, len, _ in
                    guard !placed, sideboard(p, width: len, wood: wd == 0 ? 1 : wd) else { return false }
                    placed = true
                    return true
                }
                var cabs = 0
                f.scan(w, minLen: 0.9, maxLen: 1.2) { p, len, win in
                    guard cabs < 2, !win, ctx.rng.chance(0.3), chinaCabinet(p, width: len, wood: wd == 0 ? 1 : wd) else { return false }
                    cabs += 1
                    return true
                }
            }
        }
        let area = f.W * f.D
        let choices: [Int] = (f.W >= 9 || f.D >= 9) ? [6, 8, 10] : (min(f.W, f.D) >= 5.2 ? [4, 6, 8] : [4, 6])
        var seats = choices[ctx.rng.int(choices.count)]
        if f.W < 4.2 && f.D < 4.2 { seats = 4 }
        func hu(_ s: Int) -> Float {
            let ends = s >= 6
            let side = ends ? (s - 2) / 2 : s / 2
            return (Float(side) * 0.8 + 0.1 + (ends ? 0.2 : 0)) * 0.5 + (ends ? 0.5 : 0.1)
        }
        var cellCount = 0
        var tables = f.scatter(a0: 0.3, a1: f.W - 0.3, b0: 0.3, b1: f.D - 0.3, hu: hu(seats), depth: 1.7, margin: 0.6, skipChance: area > 60 ? 0.1 : 0) { p, cell in
            cellCount += 1
            if area >= 60 && cellCount % 5 == 4, overturnedTable(p.moved(0, 0.4), wood: wd) { return true }
            return diningSet(p, seats: seats, wood: wd, chairWood: cw, cushion: cushionIndex)
        }
        // Smaller fallbacks for tight rooms.
        if tables == 0 {
            tables = f.scatter(a0: 0.3, a1: f.W - 0.3, b0: 0.3, b1: f.D - 0.3, hu: 0.8, depth: 1.6, margin: 0.5, maxCount: 1) { p, _ in bistroSet(p, seats: 4, wood: wd) }
        }
        if tables == 0 {
            f.scatter(a0: 0.3, a1: f.W - 0.3, b0: 0.3, b1: f.D - 0.3, hu: 0.36, depth: 1.5, margin: 0.45, maxCount: 1) { p, _ in bistroSet(p, seats: 2, wood: wd) }
        }
    }

    // MARK: restaurants

    /// A restaurant dining room or diner: runs of high-backed booths along the long walls (groups of four with gaps to
    /// walk through, 1.0 m backs for cover), a diner counter with stools on a short wall of rooms 9 x 5 m or larger, and
    /// tables (bistro fours or dining fours) on a grid in the middle. Booths and tables stay off windows only in height
    /// (booth backs are 1.0 m, under any sill).
    static func furnishRestaurant(_ room: DecorRoom, _ ctx: DecorContext) {
        room.record.use(room, .bar)
        let f = Plan(room: room, ctx: ctx)
        guard f.W >= 2.4, f.D >= 2.4 else { return }
        let cushionIndex = [0, 0, 1, 5, 3][ctx.rng.int(5)]
        let wd = ctx.rng.int(5)
        let blen = min(max(f.D * 0.22, 1.2), 1.8)
        let longWalls: [DecorRoom.Wall] = ctx.rng.chance(0.5) ? [.b0, .b1] : [.b1, .b0]
        let bothSides = f.D >= 2 * blen + 4.4
        if f.D >= blen + 3.0 {
            for (i, w) in longWalls.enumerated() where i == 0 || bothSides {
                var s: Float = 0.3
                let L = f.length(w)
                while s + 2.0 <= L {
                    f.scan(w, from: s, to: min(L, s + 8.0), minLen: 2.0, maxLen: 2.0) { p, _, _ in booth(p, length: blen, cushion: cushionIndex, wood: wd, flush: true) }
                    s += 9.4
                }
            }
        }
        if f.W >= 9, f.D >= 5, ctx.rng.chance(0.6) {
            var done = false
            for w in (ctx.rng.chance(0.5) ? [DecorRoom.Wall.a0, .a1] : [.a1, .a0]) where !done {
                f.scan(w, minLen: 2.6, maxLen: min(4.4, f.length(w) - 0.4)) { p, len, _ in
                    guard !done, dinerCounter(p, length: len, cushion: cushionIndex, style: ctx.rng.int(styleCount)) else { return false }
                    done = true
                    return true
                }
            }
        }
        let bistro = ctx.rng.chance(0.5)
        let hu: Float = bistro ? 0.8 : 0.95
        let dep: Float = bistro ? 1.6 : 1.7
        var n = f.scatter(a0: 0.3, a1: f.W - 0.3, b0: 0.3, b1: f.D - 0.3, hu: hu, depth: dep, gap: 1.2, margin: 0.65, skipChance: 0.08) { p, _ in
            bistro ? bistroSet(p, seats: 4, wood: wd == 0 ? 1 : wd, cushion: cushionIndex) : diningSet(p, seats: 4, wood: wd, chairWood: wd, cushion: cushionIndex)
        }
        if n == 0 {
            n = f.scatter(a0: 0.3, a1: f.W - 0.3, b0: 0.3, b1: f.D - 0.3, hu: 0.36, depth: 1.5, margin: 0.5, maxCount: 2) { p, _ in bistroSet(p, seats: 2) }
        }
        _ = n
    }

    /// A restaurant kitchen: a cook line with hood on the best bare wall, stainless prep tables (with shelves, some
    /// closed) along the opposite wall and an island of two in the middle of wide rooms, a walk-in cooler in a corner, a
    /// dish pit, wire shelving, bins, and in rooms 10 x 8 m or more an expo pass. Wide aisles (1.0 m or more) between
    /// everything; only the cooler, shelving and hood go above 1.5 m, and none of them on windowed walls.
    static func furnishRestaurantKitchen(_ room: DecorRoom, _ ctx: DecorContext) {
        room.record.use(room, .kitchen)
        let f = Plan(room: room, ctx: ctx)
        guard f.W >= 2.4, f.D >= 2.4 else { return }
        let ceiling = ceilingOf(room)
        let walls = f.ranked()
        let main = walls[0]
        let spans = f.scan(main, minLen: 1.8, maxLen: min(5.4, f.length(main) - 0.4)) { p, len, win in
            cookLine(p, units: lineUnits(len, ctx), hood: !win, ceiling: ceiling)
        }
        let across = f.across(main)
        let opp = f.opposite(main)
        // Prep tables along the opposite wall when there is a proper aisle.
        if across >= 3.4 {
            var i = 0
            f.scan(opp, minLen: 1.2, maxLen: 2.4, step: 0.4) { p, len, win in
                i += 1
                return prepTable(p, length: len, closed: i % 3 == 0, shelf: !win && i % 2 == 1)
            }
        }
        // A pair of tables in the middle of wide rooms, facing the line.
        if across >= 6.4, let best = spans.max(by: { $0.1 - $0.0 < $1.1 - $1.0 }) {
            let mid = (best.0 + best.1) * 0.5
            let base = f.wall(main, mid)
            let q = base.moved(0, 3.1).turned(2)
            let len = min(2.4, best.1 - best.0 - 0.6)
            if len >= 1.2 { prepTable(q, length: len, closed: false, shelf: false) }
        }
        // Walk-in cooler: a corner of a bare wall.
        var cooled = false
        for w in walls where !cooled && f.length(w) >= 4.0 {
            f.scan(w, minLen: 2.4, maxLen: 2.4, step: 0.6) { p, _, win in
                guard !cooled, !win, walkInCooler(p, height: min(2.35, ceiling - 0.4)) else { return false }
                cooled = true
                return true
            }
        }
        var dished = false
        for w in walls where !dished && f.length(w) >= 4.0 {
            f.scan(w, minLen: 3.6, maxLen: 3.6, step: 0.6) { p, _, win in
                guard !dished, !win, dishStation(p) else { return false }
                dished = true
                return true
            }
        }
        var racks = 0
        for w in walls where racks < 3 {
            f.scan(w, minLen: 0.9, maxLen: 1.5) { p, len, win in
                guard racks < 3, !win, ctx.rng.chance(0.5), wireShelving(p, width: len) else { return false }
                racks += 1
                return true
            }
        }
        var bins = 0
        for w in walls where bins < 2 {
            f.scan(w, minLen: 0.7, maxLen: 0.7) { p, _, _ in
                guard bins < 2, ctx.rng.chance(0.3), kitchenBin(p) else { return false }
                bins += 1
                return true
            }
        }
        if f.W >= 10, f.D >= 8 {
            f.scatter(a0: 0.5, a1: f.W - 0.5, b0: 0.5, b1: f.D - 0.5, hu: 1.2, depth: 0.75, gap: 2.0, margin: 0.9, maxCount: 2) { p, _ in expoPass(p, length: 2.4) }
        }
    }

    /// A canteen or school cafeteria: a serving line (wells, sneeze guard, tray rail) against a wall, rows of canteen tables
    /// with benches (2.4 m, or 3.6 m in wide rooms) on a grid with 1.2 m aisles, bins and a cart by the line, and the
    /// odd tipped table in big rooms for cover.
    static func furnishCafeteria(_ room: DecorRoom, _ ctx: DecorContext) {
        room.record.use(room, .lobby)
        let f = Plan(room: room, ctx: ctx)
        guard f.W >= 3.0, f.D >= 3.0 else { return }
        let walls = f.ranked()
        var line: (DecorRoom.Wall, Float, Float)? = nil
        for w in walls where line == nil && f.length(w) >= 3.0 && f.across(w) >= 4.5 {
            let r = f.scan(w, minLen: 2.4, maxLen: min(6.0, f.length(w) - 0.4), step: 0.3) { p, len, _ in
                guard line == nil, buffetLine(p, length: len, style: ctx.rng.int(styleCount)) else { return false }
                return true
            }
            if let s = r.first { line = (w, s.0, s.1) }
        }
        if let (w, s0, s1) = line {
            kitchenBin(f.wall(w, s1 + 0.5))
            kitchenCart(f.wall(w, max(0.5, s0 - 0.7)))
        }
        let long = f.W >= 9 || f.D >= 9
        let len: Float = long ? 3.6 : 2.4
        let col = ctx.rng.chance(0.5) ? 4 : 3
        let area = f.W * f.D
        var cells = 0
        let n = f.scatter(a0: 0.3, a1: f.W - 0.3, b0: 0.3, b1: f.D - 0.3, hu: len * 0.5, depth: 1.5, gap: 1.2, margin: 0.65, skipChance: 0.05) { p, _ in
            cells += 1
            if area >= 70 && cells % 6 == 5, overturnedTable(p.moved(0, 0.3), wood: col) { return true }
            return cafeteriaTable(p, length: len, wood: col)
        }
        if n == 0 {
            f.scatter(a0: 0.3, a1: f.W - 0.3, b0: 0.3, b1: f.D - 0.3, hu: 0.9, depth: 1.5, gap: 1.0, margin: 0.55, maxCount: 2) { p, _ in cafeteriaTable(p, length: 1.8, wood: col) }
        }
    }

    // MARK: outdoor dining

    /// A patio or pavement café on open ground (`ctx.outdoors`): bistro sets (fours and pairs) on a grid that starts at
    /// (x, z), runs `width` to the piece's right and `depth` forward as the `turn` faces (0 south, 1 west, 2 north, 3 east),
    /// the sets facing their own back-to-front along `turn`. The ground refuses roads, buildings and anything solid, so
    /// whatever doesn't fit is skipped. Returns the number of sets built.
    @discardableResult
    static func arrangePatioDining(_ ctx: DecorContext, x: Float, z: Float, width: Float, depth: Float, turn: Int = 0) -> Int {
        let base = ctx.outdoors(x, z, turn: turn)
        let pitchU: Float = 3.4, pitchV: Float = 3.4
        let nu = max(1, Int(width / pitchU)), nv = max(1, Int(depth / pitchV))
        var count = 0
        for j in 0..<nv {
            for i in 0..<nu {
                let u = (Float(i) + 0.5) * width / Float(nu) - width * 0.5
                let w = base.world(u, Float(j) * pitchV)
                let p = ctx.outdoors(w.x, w.z, turn: turn)
                let four = ctx.rng.chance(0.6)
                if bistroSet(p, seats: four ? 4 : 2, wood: ctx.rng.chance(0.5) ? 2 : 3) { count += 1 }
            }
        }
        return count
    }

    /// A sidewalk café strip: `count` bistro pairs side by side along the piece's u axis from (x, z), `turn` as for
    /// `arrangePatioDining`. Each is 0.7 x 1.5 m; they stand 1.3 m apart. Returns how many fitted.
    @discardableResult
    static func arrangeCafeRow(_ ctx: DecorContext, x: Float, z: Float, count: Int, turn: Int = 0) -> Int {
        let base = ctx.outdoors(x, z, turn: turn)
        var built = 0
        for i in 0..<count {
            let w = base.world(Float(i) * 2.0, 0)
            if bistroSet(ctx.outdoors(w.x, w.z, turn: turn), seats: 2, wood: ctx.rng.chance(0.5) ? 2 : 3) { built += 1 }
        }
        return built
    }
}

extension KitKitchen {
    /// One slot per piece (variants share a slot when they fit); with SLIPSTREAM_KDEBUG set, prints what each cost in boxes.
    private static func show(_ g: DecorGallery, _ name: String, _ w: Float, _ d: Float, indoor: Bool = true, _ build: (Placer) -> Void) {
        let p = slot(g, name, w, d, indoor: indoor)
        let b0 = g.b.city.boxes.count, r0 = g.b.city.beams.count, p0 = g.b.city.props.count
        build(p)
        if ProcessInfo.processInfo.environment["SLIPSTREAM_KDEBUG"] != nil {
            print("BOXES \(name): \(g.b.city.boxes.count - b0) boxes, \(g.b.city.beams.count - r0) beams, \(g.b.city.props.count - p0) props")
        }
    }

    static func showcase(_ g: DecorGallery) {
        // Kitchen units and runs.
        show(g, "counterRun_oak", 5.0, 1.6) { p in
            counterRun(p, length: 4.8, segs: [.fridge, .fill, .range(hood: true), .drawers(0.6), .fill, .sink, .dishwasher], style: 0, upper: true)
        }
        show(g, "counterRun_sage_pantry", 5.2, 1.6) { p in
            counterRun(p, length: 4.9, segs: [.pantry, .fridge, .fill, .range(hood: false), .fill, .sink], style: 2, upper: true, fridgeColor: 1)
        }
        show(g, "counterRun_charcoal", 4.2, 1.6) { p in
            counterRun(p, length: 3.9, segs: [.fridge, .drawers(0.6), .range(hood: true), .fill, .sink], style: 4, upper: true, fridgeColor: 2)
        }
        show(g, "baseCabinet", 2.2, 1.0) { p in
            baseCabinet(p.moved(-0.8, 0), width: 0.6, style: 1, flush: true)
            baseCabinet(p.moved(-0.2, 0), width: 0.6, style: 1, drawers: true, flush: true)
            baseCabinet(p.moved(0.6, 0), width: 0.9, style: 1, flush: true)
        }
        show(g, "wallCabinets", 2.4, 0.9) { p in wallCabinets(p, length: 2.0, style: 3) }
        show(g, "sinkUnit", 1.8, 1.0) { p in sinkUnit(p, style: 6) }
        show(g, "rangeStove", 1.6, 1.0) { p in rangeStove(p, hood: true, ceiling: 2.8, style: 1) }
        show(g, "dishwasher", 1.2, 1.0) { p in dishwasher(p, style: 1) }
        show(g, "fridge", 4.4, 1.2) { p in
            fridge(p.moved(-1.4, 0), color: 0); fridge(p, color: 1); fridge(p.moved(1.4, 0), color: 2)
        }
        show(g, "pantry", 1.8, 1.0) { p in pantry(p, style: 7) }
        show(g, "island", 3.2, 1.8) { p in island(p, length: 2.4, style: 1); potRack(p.moved(0, 0.3), length: 1.8, ceiling: 2.8, reserve: false) }
        show(g, "island_counter", 2.6, 1.8) { p in island(p, length: 1.6, style: 5, stools: true, bar: false) }
        // Seating and tables.
        show(g, "barStool", 1.8, 0.7) { p in barStool(p.moved(-0.5, 0), height: 0.65, cushion: 0); barStool(p.moved(0.5, 0), height: 0.75, cushion: 4) }
        show(g, "diningChair", 3.0, 0.8) { p in
            diningChair(p.moved(-1.0, 0), wood: 0); diningChair(p, wood: 1, cushion: 2); diningChair(p.moved(1.0, 0), wood: 2, cushion: 3)
        }
        show(g, "diningTable", 2.2, 1.2) { p in diningTable(p, length: 1.6, width: 0.9, wood: 1) }
        show(g, "roundTable", 1.8, 1.5) { p in roundTable(p, diameter: 1.2, wood: 2) }
        show(g, "bistroSet", 3.6, 1.8) { p in bistroSet(p.moved(-1.1, 0), seats: 2, wood: 2); bistroSet(p.moved(0.9, 0), seats: 4, wood: 3, cushion: 1) }
        show(g, "diningSet_4", 2.2, 1.9) { p in diningSet(p, seats: 4, wood: 0) }
        show(g, "diningSet_6", 3.2, 1.9) { p in diningSet(p, seats: 6, wood: 1, chairWood: 0, cushion: 2) }
        show(g, "diningSet_8", 4.4, 1.9) { p in diningSet(p, seats: 8, wood: 1, chairWood: 1, cushion: 0) }
        show(g, "diningSet_10", 5.2, 1.9) { p in diningSet(p, seats: 10, wood: 2, chairWood: 2, cushion: 3) }
        show(g, "overturnedTable", 2.4, 1.2) { p in overturnedTable(p, length: 1.8, wood: 1) }
        show(g, "cafeteriaTable", 3.0, 1.8) { p in cafeteriaTable(p, length: 2.4, wood: 4) }
        show(g, "cafeteriaTable_long", 5.0, 1.8) { p in cafeteriaTable(p, length: 4.2, wood: 3) }
        show(g, "sideboard", 2.2, 0.9) { p in sideboard(p, width: 1.6, wood: 1) }
        show(g, "chinaCabinet", 1.6, 0.8) { p in chinaCabinet(p, width: 1.1, wood: 1) }
        show(g, "booth", 5.2, 1.8) { p in
            booth(p.moved(-2.0, 0), length: 1.5, cushion: 0, flush: true); booth(p, length: 1.5, cushion: 0, flush: true)
            booth(p.moved(2.0, 0), length: 1.5, cushion: 1, flush: true)
        }
        show(g, "dinerCounter", 4.4, 3.1) { p in dinerCounter(p, length: 4.0, cushion: 0, style: 1) }
        // Restaurant kitchen.
        show(g, "prepTable", 5.0, 1.0) { p in
            prepTable(p.moved(-1.3, 0), length: 1.8, shelf: true); prepTable(p.moved(1.3, 0), length: 1.6, closed: true)
        }
        show(g, "cookLine", 4.8, 1.6) { p in cookLine(p, units: [.fryer, .range, .griddle, .gap, .grill, .prep], hood: true, ceiling: 3.0) }
        show(g, "expoPass", 3.0, 1.0) { p in expoPass(p, length: 2.4) }
        show(g, "walkInCooler", 2.8, 2.3) { p in walkInCooler(p, width: 2.4, depth: 1.9, height: 2.35) }
        show(g, "dishStation", 4.0, 1.1) { p in dishStation(p) }
        show(g, "wireShelving", 3.6, 0.8) { p in wireShelving(p.moved(-1.0, 0), width: 1.2); wireShelving(p.moved(0.9, 0), width: 0.9) }
        show(g, "potRack", 1.8, 0.8) { p in potRack(p, length: 1.2, ceiling: 2.8) }
        show(g, "kitchenCart", 1.2, 0.8) { p in kitchenCart(p, wood: 2) }
        show(g, "buffetLine", 4.2, 1.5) { p in buffetLine(p, length: 3.6, style: 1) }
        show(g, "kitchenBin", 1.0, 0.8) { p in kitchenBin(p) }
        // Outdoors: the same chairs and tables on a patio.
        show(g, "patioBistro", 3.6, 1.8, indoor: false) { p in bistroSet(p.moved(-1.1, 0), seats: 2, wood: 3); bistroSet(p.moved(0.9, 0), seats: 4, wood: 2) }

        // Room furnishers, each in a small and a large room. (A gallery room has a doorway at the middle of its front edge,
        // with the same keep-clear zone as a real door: 5 m wide and 3 m deep inside.)
        let ctx = g.context
        let fns: [(String, (DecorRoom, DecorContext) -> Void, (Float, Float), (Float, Float))] = [
            ("furnishKitchen", furnishKitchen, (6.5, 5.5), (14, 9)),
            ("furnishKitchenette", furnishKitchenette, (5.5, 5.0), (9, 6)),
            ("furnishDiningRoom", furnishDiningRoom, (6.0, 5.5), (14, 9)),
            ("furnishRestaurant", furnishRestaurant, (8.0, 6.5), (18, 11)),
            ("furnishRestaurantKitchen", furnishRestaurantKitchen, (6.5, 5.0), (14, 9)),
            ("furnishCafeteria", furnishCafeteria, (7.0, 6.0), (16, 10)),
        ]
        for (name, fn, small, large) in fns {
            for (tag, size) in [("small", small), ("large", large)] {
                let room = g.room("\(name)_\(tag)", width: size.0, depth: size.1)
                let n0 = ctx.b.city.boxes.count, c0 = ctx.boxesAdded
                fn(room, ctx)
                debugPlan(room, ctx, "\(name)_\(tag)", from: n0, boxes: ctx.boxesAdded - c0)
            }
        }
        if ProcessInfo.processInfo.environment["SLIPSTREAM_KDEBUG"] == "2" { debugRooms(g, ctx, fns.map { ($0.0, $0.1) }) }
    }

    /// Developer aid (SLIPSTREAM_KDEBUG=2): every furnisher in awkward rooms from 3 x 3 to 30 x 22 m, with no door zone.
    private static func debugRooms(_ g: DecorGallery, _ ctx: DecorContext, _ fns: [(String, (DecorRoom, DecorContext) -> Void)]) {
        for (w, d) in [(3.0, 3.0), (2.4, 4.5), (3.2, 7.0), (5.0, 5.0), (4.5, 12.0), (30.0, 22.0)] as [(Float, Float)] {
            for (name, fn) in fns {
                let base = g.room("dbg_\(name)_\(w)x\(d)", width: w, depth: d)
                var fl = base.floor
                fl.keepClear = []
                let room = DecorRoom(record: base.record, floor: fl, rect: base.rect)
                let n0 = ctx.b.city.boxes.count, c0 = ctx.boxesAdded
                fn(room, ctx)
                debugPlan(room, ctx, "dbg_\(name)_\(w)x\(d)", from: n0, boxes: ctx.boxesAdded - c0)
            }
        }
    }
}

extension KitKitchen {
    /// Developer aid: SLIPSTREAM_KDEBUG=1 prints an ASCII plan of each gallery room and checks the floor can be walked.
    static func debugPlan(_ room: DecorRoom, _ ctx: DecorContext, _ name: String, from: Int, boxes: Int) {
        guard ProcessInfo.processInfo.environment["SLIPSTREAM_KDEBUG"] != nil else { return }
        let r = room.bounds
        let cs: Float = 0.1
        let nx = Int(((r.x1 - r.x0) / cs).rounded()), nz = Int(((r.z1 - r.z0) / cs).rounded())
        var h = [Float](repeating: 0, count: nx * nz)
        var nb = 0
        for bx in ctx.b.city.boxes[from...] where bx.flags & CityBox.solid != 0 {
            nb += 1
            let y0 = bx.min.y - room.y, y1 = bx.max.y - room.y
            guard y1 > 0.1, y0 < 1.8 else { continue }
            let i0 = max(0, Int(((bx.min.x - r.x0) / cs).rounded(.down))), i1 = min(nx - 1, Int(((bx.max.x - r.x0) / cs).rounded(.up)) - 1)
            let j0 = max(0, Int(((bx.min.z - r.z0) / cs).rounded(.down))), j1 = min(nz - 1, Int(((bx.max.z - r.z0) / cs).rounded(.up)) - 1)
            guard i0 <= i1, j0 <= j1 else { continue }
            for j in j0...j1 { for i in i0...i1 { h[j * nx + i] = max(h[j * nx + i], y1) } }
        }
        // Walkable: nothing solid within 0.3 m (a person is 0.6 wide), reached from the door at the middle of the front edge.
        var blocked = [Bool](repeating: false, count: nx * nz)
        for j in 0..<nz { for i in 0..<nx where h[j * nx + i] > 0.1 {
            for dj in -3...3 { for di in -3...3 {
                let a = i + di, b = j + dj
                if a >= 0, a < nx, b >= 0, b < nz { blocked[b * nx + a] = true }
            } }
        } }
        var label = [Int](repeating: -1, count: nx * nz)
        var sizes: [Int] = []
        for start in 0..<nx * nz where !blocked[start] && label[start] < 0 {
            let id = sizes.count
            var queue = [start]; label[start] = id
            var head = 0
            while head < queue.count {
                let k = queue[head]; head += 1
                let i = k % nx, j = k / nx
                for (di, dj) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                    let a = i + di, b = j + dj
                    if a >= 0, a < nx, b >= 0, b < nz, !blocked[b * nx + a], label[b * nx + a] < 0 { label[b * nx + a] = id; queue.append(b * nx + a) }
                }
            }
            sizes.append(queue.count)
        }
        let main = sizes.max() ?? 0
        let others = sizes.filter { $0 != main && $0 >= 25 }.sorted(by: >)
        let free = sizes.reduce(0, +)
        print("PLAN \(name): \(String(format: "%.1f x %.1f", r.x1 - r.x0, r.z1 - r.z0)) m, \(boxes) boxes, \(nb) solid, walkable cells \(free), main region \(main), cut-off regions \(others)")
        guard let want = ProcessInfo.processInfo.environment["SLIPSTREAM_KNAME"], name.contains(want) else { return }
        var seen = [Bool](repeating: false, count: nx * nz)
        for k in 0..<nx * nz where label[k] >= 0 && sizes[label[k]] == main { seen[k] = true }
        let step = 4
        for j in stride(from: 0, to: nz, by: step) {
            var line = ""
            for i in stride(from: 0, to: nx, by: step) {
                var m: Float = 0
                var reach = false
                for dj in 0..<step { for di in 0..<step where j + dj < nz && i + di < nx {
                    m = max(m, h[(j + dj) * nx + i + di]); if seen[(j + dj) * nx + i + di] { reach = true }
                } }
                line += m > 1.5 ? "#" : (m > 0.95 ? "+" : (m > 0.1 ? "-" : (reach ? " " : "x")))
            }
            print("  |" + line + "|")
        }
    }
}
