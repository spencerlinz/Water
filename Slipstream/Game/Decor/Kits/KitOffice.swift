import Foundation
import simd

/// Kit: office. Offices: desks, chairs, cubicle partitions, filing cabinets, meeting tables, whiteboards, server racks, reception desks, water coolers, copiers.
/// Catalog page: `Docs/decor/kit-office.md`.
///
/// Conventions: every piece has its back at v = 0, faces +v and is centred on u = 0 unless its catalog entry says
/// otherwise. Pieces reserve their own footprint (plus the Placer's walking gap) and build only if it is free.
/// Furnishers (`furnish...`) fill a whole room. Everything here uses `ctx.rng`, never `Float.random`.
enum KitOffice: DecorKit {
    static let name = "office"

    // MARK: options

    /// Surfaces and bodies: desks and tables (wood, laminate) and cabinets (painted metal).
    enum Finish: CaseIterable {
        case oak, walnut, birch, white, graphite, steel, beige

        var mat: CityMat { self == .walnut ? .wood : .linen }

        var tint: UInt8 {
            switch self {
            case .oak: return CityTint.sand
            case .walnut: return CityTint.lightConcrete
            case .birch: return CityTint.wall(7)
            case .white: return CityTint.lightConcrete
            case .graphite: return CityTint.tar
            case .steel: return CityTint.wall(6)
            case .beige: return CityTint.limestone
            }
        }
    }

    /// Upholstery and partition cloth.
    enum Fabric: CaseIterable {
        case slate, blue, teal, green, orange, charcoal, red

        var tint: UInt8 {
            switch self {
            case .slate: return CityTint.wall(6)
            case .blue: return 48
            case .teal: return 53
            case .green: return 49
            case .orange: return CityTint.burntOrange
            case .charcoal: return 52
            case .red: return CityTint.granite
            }
        }
    }

    /// Which side of a desk has a drawer pedestal (the other side has a panel leg).
    enum Drawers { case none, left, right, both }

    /// task: swivel chair with arms; simple: no arms (cheaper, for rows); executive: tall back, arms.
    enum ChairStyle { case task, simple, executive }

    // MARK: palette

    private enum K {
        static let black = CityTint.tar
        static let dark = CityTint.darkConcrete
        static let light = CityTint.lightConcrete
        static let screens: [UInt8] = [53, 48, 55]
        static let leds: [UInt8] = [14, 10, 2]
        static let leaf = CityTint.oak
    }

    /// A little variety that is the same every run: from `ctx.rng` when there is one, else from where the piece stands.
    private static func vary(_ p: Placer) -> Float {
        if let c = p.ctx { return c.rng.float() }
        let s = sin(p.origin.x * 12.9898 + p.origin.z * 78.233) * 43758.547
        return s - s.rounded(.down)
    }

    // MARK: building blocks (no reserving: pieces call these after they have reserved)

    private static func buildChair(_ p: Placer, _ fabric: Fabric, _ style: ChairStyle) {
        let f = fabric.tint
        let top: Float = style == .executive ? 1.2 : 0.95
        // Five-star base (two bars), column, seat and back.
        p.bx(-0.26, 0.26, 0.28, 0.34, 0.04, 0.08, .linen, K.black, solid: false)
        p.bx(-0.03, 0.03, 0.28, 0.34, 0.08, 0.42, .linen, K.black)
        p.bx(-0.25, 0.25, 0.07, 0.55, 0.42, 0.50, .linen, f)
        p.bx(-0.24, 0.24, 0.0, 0.07, 0.46, top, .linen, f)
        if style != .simple {
            for s: Float in [-1, 1] {
                p.bx(s * 0.275 - 0.03, s * 0.275 + 0.03, 0.14, 0.42, 0.5, 0.68, .linen, K.black, solid: false)
            }
        }
    }

    private static func buildMonitor(_ p: Placer, u: Float, v: Float, y: Float = 0.75, w: Float = 0.56) {
        let h = w * 0.56
        let screen = K.screens[Int(abs(p.origin.x * 3 + p.origin.z * 7 + u * 5)) % K.screens.count]
        p.bx(u - 0.1, u + 0.1, v - 0.07, v + 0.07, y, y + 0.13, .linen, K.black, solid: false, shape: .pyramid)
        p.bx(u - w / 2, u + w / 2, v - 0.015, v + 0.015, y + 0.12, y + 0.12 + h, .linen, K.black, solid: false)
        p.bx(u - w / 2 + 0.012, u + w / 2 - 0.012, v + 0.015, v + 0.027, y + 0.132, y + 0.108 + h, .linen, screen, solid: false)
    }

    private static func buildKeyboard(_ p: Placer, u: Float, v: Float, y: Float = 0.75) {
        p.bx(u - 0.2, u + 0.2, v, v + 0.16, y, y + 0.02, .linen, K.light, solid: false)
    }

    private static func buildLamp(_ p: Placer, u: Float, v: Float, y: Float = 0.75) {
        p.bx(u - 0.07, u + 0.07, v - 0.07, v + 0.07, y, y + 0.02, .linen, K.black, solid: false)
        p.beam(float3(u, y + 0.02, v), float3(u, y + 0.42, v + 0.12), radius: 0.012, .linen, tint: K.black)
        p.bx(u - 0.07, u + 0.07, v + 0.08, v + 0.2, y + 0.4, y + 0.44, .linen, K.dark, solid: false)
    }

    /// A desk, user side at +v. The drawer pedestal (three drawers) stands on one side, a panel leg on the other.
    private static func buildDesk(_ p: Placer, w: Float, d: Float, drawers: Drawers, finish: Finish, fullPanel: Bool = false) {
        // The scanned steel desk (drawers on the user's side), fitted to the desk's top: 0.75 m high.
        if w >= 1.4, d >= 0.6, p.model("metal_office_desk", -w / 2, w / 2, 0, d, height: 0.75, stretch: true) { return }
        p.bx(-w / 2, w / 2, 0, d, 0.71, 0.75, finish.mat, finish.tint)
        for s: Float in [-1, 1] {
            let ped = (s < 0 && (drawers == .left || drawers == .both)) || (s > 0 && (drawers == .right || drawers == .both))
            if ped {
                let u1 = s * (w / 2 - 0.04), u0 = u1 - s * 0.42
                p.bx(Swift.min(u0, u1), Swift.max(u0, u1), 0.04, d - 0.04, 0, 0.71, .linen, K.dark)
                let uc = (u0 + u1) * 0.5
                for j in 0..<3 {
                    let y0 = 0.04 + Float(j) * 0.22
                    p.bx(uc - 0.19, uc + 0.19, d - 0.04, d - 0.028, y0, y0 + 0.2, finish.mat, finish.tint)
                }
            } else {
                let u1 = s * (w / 2 - 0.02), u0 = u1 - s * 0.04
                p.bx(Swift.min(u0, u1), Swift.max(u0, u1), 0.05, d - 0.05, 0, 0.71, .linen, K.dark)
            }
        }
        p.bx(-(w / 2 - 0.06), w / 2 - 0.06, 0.03, 0.05, fullPanel ? 0.08 : 0.3, 0.71, finish.mat, finish.tint)
    }

    /// A chair tucked into a desk edge from the user side: back at world v = `backV`, facing -v.
    private static func tuck(_ p: Placer, u: Float, backV: Float, _ fabric: Fabric, _ style: ChairStyle = .simple) {
        buildChair(p.moved(u, backV).turned(2), fabric, style)
    }

    private static func fabricFor(_ p: Placer) -> Fabric {
        let all = Fabric.allCases
        return all[Int(vary(p) * Float(all.count)) % all.count]
    }

    // MARK: seating

    /// Swivel office chair: back at v = 0, seat toward +v. Turn it (`p.turned(2)`) to face a desk.
    /// Footprint ±0.28 × 0...0.58, height 0.95 (executive 1.2).
    @discardableResult
    static func chair(_ p: Placer, fabric: Fabric = .charcoal, style: ChairStyle = .task) -> Bool {
        guard p.reserve(-0.28, 0.28, 0, 0.58) else { return false }
        buildChair(p, fabric, style)
        return true
    }

    /// Four-legged guest chair for lobbies and private offices. Footprint ±0.26 × 0...0.56, height 0.92.
    @discardableResult
    static func visitorChair(_ p: Placer, fabric: Fabric = .blue) -> Bool {
        guard p.reserve(-0.26, 0.26, 0, 0.56) else { return false }
        for (u, v) in [(-0.22, 0.02), (0.22, 0.02), (-0.22, 0.5), (0.22, 0.5)] as [(Float, Float)] {
            p.bx(u - 0.018, u + 0.018, v - 0.018, v + 0.018, 0, 0.45, .linen, K.black, solid: false)
        }
        p.bx(-0.25, 0.25, 0.06, 0.54, 0.45, 0.5, .linen, fabric.tint)
        p.bx(-0.24, 0.24, 0.0, 0.06, 0.5, 0.92, .linen, fabric.tint)
        return true
    }

    /// Row of linked waiting-room seats on a metal frame. Footprint ±(seats × 0.26) × 0...0.58, height 0.9.
    @discardableResult
    static func waitingBench(_ p: Placer, seats: Int = 3, fabric: Fabric = .teal) -> Bool {
        let n = Swift.max(1, seats), w: Float = 0.52, total = Float(n) * w
        guard p.reserve(-total / 2, total / 2, 0, 0.58) else { return false }
        for i in 0..<n {
            let u0 = -total / 2 + Float(i) * w + 0.01, u1 = u0 + w - 0.02
            p.bx(u0, u1, 0.08, 0.56, 0.43, 0.5, .linen, fabric.tint)
            p.bx(u0, u1, 0.0, 0.08, 0.5, 0.9, .linen, fabric.tint)
        }
        p.bx(-total / 2, total / 2, 0.2, 0.26, 0.3, 0.36, .linen, K.black, solid: false)
        for k in 0...n where k == 0 || k == n || k % 2 == 0 {
            let u = -total / 2 + Float(k) * w
            let c = Swift.min(Swift.max(u, -total / 2 + 0.03), total / 2 - 0.03)
            let end = k == 0 || k == n
            p.bx(c - 0.03, c + 0.03, 0.1, 0.5, 0, end ? 0.62 : 0.43, .linen, K.black, solid: end)
        }
        return true
    }

    // MARK: desks

    /// A plain desk with a drawer pedestal. Footprint ±width/2 × 0...depth, height 0.75.
    @discardableResult
    static func desk(_ p: Placer, width: Float = 1.6, depth: Float = 0.75, drawers: Drawers = .right, finish: Finish = .oak) -> Bool {
        guard p.reserve(-width / 2, width / 2, 0, depth) else { return false }
        buildDesk(p, w: width, d: depth, drawers: drawers, finish: finish)
        return true
    }

    /// Desk with monitor(s), keyboard, lamp and a task chair tucked in. Footprint ±width/2 × 0...1.35, desk 0.75.
    @discardableResult
    static func workstation(_ p: Placer, width: Float = 1.6, monitors: Int = 1, finish: Finish = .oak, fabric: Fabric = .blue) -> Bool {
        guard p.reserve(-width / 2, width / 2, 0, 1.35) else { return false }
        buildDesk(p, w: width, d: 0.75, drawers: .right, finish: finish)
        let freeC = (-width / 2 + (width / 2 - 0.46)) * 0.5
        if monitors >= 2 {
            buildMonitor(p, u: freeC - 0.3, v: 0.3)
            buildMonitor(p, u: freeC + 0.3, v: 0.3)
        } else {
            buildMonitor(p, u: freeC, v: 0.3)
        }
        buildKeyboard(p, u: freeC, v: 0.5)
        if vary(p) < 0.5 { buildLamp(p, u: -width / 2 + 0.15, v: 0.15) }
        tuck(p, u: freeC, backV: 1.22, fabric, .task)
        return true
    }

    /// A bank of desks side by side along a wall, chest-high privacy screens between them, a monitor and a chair each.
    /// Footprint ±(count × width / 2) × 0...1.3, desks 0.75, screens 1.1 (cover).
    @discardableResult
    static func deskRow(_ p: Placer, count: Int = 3, width: Float = 1.4, finish: Finish = .white, fabric: Fabric = .blue,
                        screenHeight: Float = 1.1, gap: Float = 0.45) -> Bool {
        let n = Swift.max(1, count), total = Float(n) * width
        guard p.reserve(-total / 2 - 0.02, total / 2 + 0.02, 0, 1.3, gap: gap) else { return false }
        p.bx(-total / 2, total / 2, 0, 0.7, 0.71, 0.75, finish.mat, finish.tint)
        p.bx(-total / 2 + 0.06, total / 2 - 0.06, 0.03, 0.05, 0.3, 0.71, finish.mat, finish.tint)
        for k in 0...n {
            let u = -total / 2 + Float(k) * width
            let c = Swift.min(Swift.max(u, -total / 2 + 0.02), total / 2 - 0.02)
            p.bx(c - 0.02, c + 0.02, 0.04, 0.66, 0, 0.71, .linen, K.dark)
            p.bx(c - 0.02, c + 0.02, 0, 0.7, 0.75, screenHeight, .linen, fabric.tint)
        }
        for i in 0..<n {
            let u = -total / 2 + (Float(i) + 0.5) * width
            buildMonitor(p, u: u, v: 0.3)
            buildKeyboard(p, u: u - 0.02, v: 0.46)
            tuck(p, u: u, backV: 1.18, fabric)
        }
        return true
    }

    /// Open-plan island: two benches of desks back to back with a low screen down the middle, a monitor and a chair per
    /// seat. Freestanding; v = 0 is the near chair backs. Footprint ±(seatsPerSide × width / 2) × 0...2.4,
    /// desks 0.75, central screen 1.2 (cover).
    @discardableResult
    static func deskPod(_ p: Placer, seatsPerSide: Int = 2, width: Float = 1.4, finish: Finish = .white, fabric: Fabric = .teal) -> Bool {
        let n = Swift.max(1, seatsPerSide), total = Float(n) * width
        guard p.reserve(-total / 2 - 0.02, total / 2 + 0.02, 0, 2.4) else { return false }
        // Near bench v 0.48...1.18, far bench 1.22...1.92 (users sit outside, facing the middle).
        p.bx(-total / 2, total / 2, 0.48, 1.18, 0.71, 0.75, finish.mat, finish.tint)
        p.bx(-total / 2, total / 2, 1.22, 1.92, 0.71, 0.75, finish.mat, finish.tint)
        p.bx(-total / 2, total / 2, 1.18, 1.22, 0.3, 1.2, .linen, fabric.tint)
        p.bx(-total / 2 - 0.01, total / 2 + 0.01, 1.165, 1.235, 1.2, 1.235, .linen, K.dark, solid: false)
        for k in 0...n {
            let u = -total / 2 + Float(k) * width
            let c = Swift.min(Swift.max(u, -total / 2 + 0.02), total / 2 - 0.02)
            p.bx(c - 0.02, c + 0.02, 0.52, 1.14, 0, 0.71, .linen, K.dark)
            p.bx(c - 0.02, c + 0.02, 1.26, 1.88, 0, 0.71, .linen, K.dark)
        }
        for i in 0..<n {
            let u = -total / 2 + (Float(i) + 0.5) * width
            // Near seat looks toward +v (its screen faces -v); far seat looks toward -v.
            let q = p.moved(u, 0.9).turned(2)
            buildMonitor(q, u: 0, v: 0)
            buildKeyboard(q, u: -0.02, v: 0.16)
            buildChair(p.moved(u, 0), fabric, .simple)
            buildMonitor(p, u: u, v: 1.55)
            buildKeyboard(p, u: u - 0.02, v: 1.73)
            buildChair(p.moved(u, 2.4).turned(2), fabric, .simple)
        }
        return true
    }

    /// Big desk with the executive's chair behind it against the wall and two guest chairs in front; the front is a solid
    /// modesty panel (cover). Footprint ±1.2 × 0...2.6 (width 2.0), desk 0.75, panel 0.7.
    @discardableResult
    static func executiveDesk(_ p: Placer, width: Float = 2.0, finish: Finish = .walnut, guests: Bool = true, fabric: Fabric = .charcoal) -> Bool {
        let half = Swift.max(width / 2, 1.1)
        let depth: Float = guests ? 2.6 : 1.8
        guard p.reserve(-half, half, 0, depth) else { return false }
        buildChair(p, fabric, .executive)
        // The desk faces the room: user side at -v, visitors' modesty panel at +v.
        let d = p.moved(0, 1.75).turned(2)
        buildDesk(d, w: width, d: 0.9, drawers: .both, finish: finish, fullPanel: true)
        buildMonitor(d, u: -0.3, v: 0.35)
        buildKeyboard(d, u: -0.3, v: 0.55)
        buildLamp(d, u: 0.7, v: 0.2)
        d.bx(0.3, 0.7, 0.45, 0.8, 0.75, 0.77, .linen, 0, solid: false)  // papers
        if guests {
            for u: Float in [-0.5, 0.5] { buildGuest(p.moved(u, 2.5).turned(2)) }
        }
        return true
    }

    private static func buildGuest(_ p: Placer) {
        for (u, v) in [(-0.22, 0.02), (0.22, 0.02), (-0.22, 0.5), (0.22, 0.5)] as [(Float, Float)] {
            p.bx(u - 0.018, u + 0.018, v - 0.018, v + 0.018, 0, 0.45, .linen, K.black, solid: false)
        }
        p.bx(-0.25, 0.25, 0.06, 0.54, 0.45, 0.5, .linen, Fabric.blue.tint)
        p.bx(-0.24, 0.24, 0.0, 0.06, 0.5, 0.92, .linen, Fabric.blue.tint)
    }

    // MARK: cubicles

    private static func buildCubicles(_ p: Placer, n: Int, w: Float, d: Float, h: Float, fabric: Fabric, finish: Finish) {
        let t: Float = 0.05
        let total = Float(n) * w
        p.bx(-total / 2 - t / 2, total / 2 + t / 2, 0, t, 0, h, .linen, fabric.tint)
        p.bx(-total / 2 - t / 2 - 0.012, total / 2 + t / 2 + 0.012, -0.012, t + 0.012, h, h + 0.035, .linen, K.dark, solid: false)
        for k in 0...n {
            let u = -total / 2 + Float(k) * w
            p.bx(u - t / 2, u + t / 2, t, d, 0, h, .linen, fabric.tint)
        }
        for i in 0..<n {
            let c0 = -total / 2 + Float(i) * w + t / 2, c1 = c0 + w - t
            let side: Float = i % 2 == 0 ? -1 : 1   // which wall the return desk is on
            let ret: Float = 0.6
            // Back desk and the return along one side.
            p.bx(c0, c1, t, t + 0.62, 0.71, 0.75, finish.mat, finish.tint)
            let ru0 = side < 0 ? c0 : c1 - ret, ru1 = side < 0 ? c0 + ret : c1
            p.bx(ru0, ru1, t + 0.62, 1.5, 0.71, 0.75, finish.mat, finish.tint)
            // Pedestal under the return's free end, a panel leg under the back desk's open end.
            p.bx(ru0 + 0.04, ru1 - 0.04, 1.0, 1.46, 0, 0.71, .linen, K.dark)
            let lu0 = side < 0 ? c1 - 0.04 : c0, lu1 = side < 0 ? c1 : c0 + 0.04
            p.bx(lu0, lu1, t + 0.03, t + 0.59, 0, 0.71, .linen, K.dark)
            let free = side < 0 ? (c0 + ret + c1) * 0.5 : (c0 + c1 - ret) * 0.5
            buildMonitor(p, u: free, v: t + 0.3)
            buildKeyboard(p, u: free, v: t + 0.44)
            buildChair(p.moved(free, 1.52).turned(2), fabric == .charcoal ? .slate : .charcoal, .simple)
        }
    }

    /// A row of cubicles opening toward +v: fabric partitions 1.45 m high between and behind them, an L desk, monitor and
    /// chair in each. Footprint ±(count × width / 2) × 0...depth, partitions 1.45 (chest to head: real cover).
    @discardableResult
    static func cubicleRow(_ p: Placer, count: Int = 3, width: Float = 2.0, depth: Float = 2.0, height: Float = 1.45,
                           fabric: Fabric = .slate, finish: Finish = .birch, gap: Float = 0.45) -> Bool {
        let n = Swift.max(1, count), total = Float(n) * width
        guard p.reserve(-total / 2 - 0.03, total / 2 + 0.03, 0, depth, gap: gap) else { return false }
        buildCubicles(p, n: n, w: width, d: depth, h: height, fabric: fabric, finish: finish)
        return true
    }

    /// Two cubicle rows back to back sharing a spine: row A opens toward -v (at v = 0), row B toward +v (at the far end).
    /// Freestanding island. Footprint ±(count × width / 2) × 0...(2 × depth + 0.06).
    @discardableResult
    static func cubiclePod(_ p: Placer, count: Int = 3, width: Float = 2.0, depth: Float = 2.0, height: Float = 1.45,
                           fabric: Fabric = .slate, finish: Finish = .birch) -> Bool {
        let n = Swift.max(1, count), total = Float(n) * width
        guard p.reserve(-total / 2 - 0.03, total / 2 + 0.03, 0, depth * 2 + 0.07) else { return false }
        buildCubicles(p.moved(0, depth).turned(2), n: n, w: width, d: depth, h: height, fabric: fabric, finish: finish)
        buildCubicles(p.moved(0, depth + 0.06), n: n, w: width, d: depth, h: height, fabric: fabric, finish: finish)
        return true
    }

    /// Freestanding screen on two foot bars: fabric panel, metal cap. Footprint ±length/2 × 0...0.45, height `height`.
    @discardableResult
    static func partition(_ p: Placer, length: Float = 1.6, height: Float = 1.5, fabric: Fabric = .slate, gap: Float = 0.45) -> Bool {
        guard p.reserve(-length / 2, length / 2, 0, 0.45, gap: gap) else { return false }
        p.bx(-length / 2, length / 2, 0.2, 0.26, 0.06, height, .linen, fabric.tint)
        p.bx(-length / 2 - 0.01, length / 2 + 0.01, 0.185, 0.275, height, height + 0.035, .linen, K.dark, solid: false)
        for s: Float in [-1, 1] {
            let u = s * (length / 2 - 0.12)
            p.bx(u - 0.03, u + 0.03, 0, 0.45, 0, 0.06, .linen, K.black, solid: false)
        }
        return true
    }

    // MARK: storage

    private static func buildCabinets(_ p: Placer, count: Int, drawers: Int, finish: Finish, w: Float = 0.46, d: Float = 0.62) {
        let h = Swift.min(0.12 + 0.3 * Float(drawers), 1.6), total = Float(count) * w
        p.bx(-total / 2, total / 2, 0, d, 0, h, .linen, K.dark)
        let dh = (h - 0.06) / Float(drawers)
        for i in 0..<count {
            let cx = -total / 2 + (Float(i) + 0.5) * w
            for j in 0..<drawers {
                let y0 = 0.03 + Float(j) * dh
                p.bx(cx - w / 2 + 0.012, cx + w / 2 - 0.012, d, d + 0.014, y0 + 0.008, y0 + dh - 0.008, finish.mat, finish.tint)
            }
        }
    }

    /// Vertical filing cabinet: 2 to 5 drawers. Footprint ±0.23 × 0...0.65, height 0.72 (2), 1.02 (3), 1.32 (4), 1.6 (5).
    @discardableResult
    static func filingCabinet(_ p: Placer, drawers: Int = 4, finish: Finish = .steel) -> Bool {
        guard p.reserve(-0.23, 0.23, 0, 0.65) else { return false }
        buildCabinets(p, count: 1, drawers: Swift.min(Swift.max(drawers, 2), 5), finish: finish)
        return true
    }

    /// A run of filing cabinets side by side (a records wall). Footprint ±(count × 0.23) × 0...0.65, same heights as
    /// `filingCabinet`; the 4-drawer height 1.32 is cover.
    @discardableResult
    static func filingRow(_ p: Placer, count: Int = 3, drawers: Int = 4, finish: Finish = .steel, gap: Float = 0.45) -> Bool {
        let n = Swift.max(1, count)
        guard p.reserve(-Float(n) * 0.23, Float(n) * 0.23, 0, 0.65, gap: gap) else { return false }
        buildCabinets(p, count: n, drawers: Swift.min(Swift.max(drawers, 2), 5), finish: finish)
        return true
    }

    /// Low cabinet with sliding doors and a slab top, for under a whiteboard or behind a desk.
    /// Footprint ±width/2 × 0...0.5, height 0.78.
    @discardableResult
    static func credenza(_ p: Placer, width: Float = 1.6, finish: Finish = .walnut) -> Bool {
        guard p.reserve(-width / 2, width / 2, 0, 0.5) else { return false }
        p.bx(-width / 2 + 0.03, width / 2 - 0.03, 0.02, 0.46, 0.06, 0.74, .linen, K.dark)
        let n = Swift.max(2, Int(width / 0.55))
        let dw = (width - 0.08) / Float(n)
        for i in 0..<n {
            let u0 = -width / 2 + 0.04 + Float(i) * dw
            p.bx(u0 + 0.01, u0 + dw - 0.01, 0.46, 0.474, 0.08, 0.72, finish.mat, finish.tint)
            let hx = i % 2 == 0 ? u0 + dw - 0.08 : u0 + 0.08
            p.bx(hx - 0.01, hx + 0.01, 0.474, 0.484, 0.35, 0.5, .linen, K.black, solid: false)
        }
        p.bx(-width / 2, width / 2, 0, 0.5, 0.74, 0.78, finish.mat, finish.tint)
        p.bx(-width / 2 + 0.03, width / 2 - 0.03, 0.02, 0.46, 0, 0.06, .linen, K.black, solid: false)
        return true
    }

    /// Tall two-door storage cabinet. Footprint ±width/2 × 0...0.48, height 1.9 (cover and a line-of-sight breaker).
    @discardableResult
    static func storageCabinet(_ p: Placer, width: Float = 0.9, height: Float = 1.9, finish: Finish = .steel) -> Bool {
        guard p.reserve(-width / 2, width / 2, 0, 0.48) else { return false }
        p.bx(-width / 2, width / 2, 0, 0.46, 0, height, .linen, K.dark)
        for s: Float in [-1, 1] {
            let u0 = s < 0 ? -width / 2 + 0.015 : 0.005, u1 = s < 0 ? -0.005 : width / 2 - 0.015
            p.bx(u0, u1, 0.46, 0.474, 0.03, height - 0.03, finish.mat, finish.tint)
            let hx = s * 0.05
            p.bx(hx - 0.012, hx + 0.012, 0.474, 0.488, height * 0.45, height * 0.45 + 0.22, .linen, K.black, solid: false)
        }
        return true
    }

    // MARK: meetings

    private static func buildTableChairs(_ p: Placer, length: Float, width: Float, m: Float, fabric: Fabric) {
        let n = Swift.max(1, Int((length - 0.3) / 0.72))
        let step = length / Float(n)
        for i in 0..<n {
            let u = -length / 2 + (Float(i) + 0.5) * step
            buildChair(p.moved(u, 0), fabric, .simple)
            buildChair(p.moved(u, m * 2 + width).turned(2), fabric, .simple)
        }
        buildChair(p.moved(length / 2 + 0.44, m + width / 2).turned(1), fabric, .simple)
        buildChair(p.moved(-length / 2 - 0.44, m + width / 2).turned(3), fabric, .simple)
    }

    /// Meeting table on trestle ends with a cable box, chairs along both sides and at the heads. Footprint
    /// ±(length/2 + 0.5) × 0...(width + 0.84) with chairs (±length/2 × 0...width without), top 0.75.
    @discardableResult
    static func meetingTable(_ p: Placer, length: Float = 3.0, width: Float = 1.2, chairs: Bool = true, finish: Finish = .oak,
                             fabric: Fabric = .blue) -> Bool {
        let m: Float = chairs ? 0.42 : 0, e: Float = chairs ? 0.52 : 0
        guard p.reserve(-length / 2 - e, length / 2 + e, 0, width + 2 * m) else { return false }
        p.bx(-length / 2, length / 2, m, m + width, 0.7, 0.75, finish.mat, finish.tint)
        for s: Float in [-1, 1] {
            let u = s * (length / 2 - 0.45)
            p.bx(u - 0.03, u + 0.03, m + 0.15, m + width - 0.15, 0.04, 0.7, .linen, K.black)
            p.bx(u - 0.25, u + 0.25, m + 0.08, m + width - 0.08, 0, 0.04, .linen, K.black, solid: false)
        }
        p.bx(-0.15, 0.15, m + width / 2 - 0.08, m + width / 2 + 0.08, 0.75, 0.78, .linen, K.black, solid: false)
        if length > 2.4 { p.bx(-0.04, 0.04, m + width / 2 + 0.2, m + width / 2 + 0.28, 0.75, 0.77, .linen, K.dark, solid: false) }
        if chairs { buildTableChairs(p, length: length, width: width, m: m, fabric: fabric) }
        return true
    }

    /// Round table (pedestal), 2 to 4 chairs. Footprint (diameter + 0.9) square with chairs, top 0.75.
    @discardableResult
    static func roundTable(_ p: Placer, diameter: Float = 1.1, chairs: Int = 4, finish: Finish = .white, fabric: Fabric = .orange) -> Bool {
        let m: Float = chairs > 0 ? 0.42 : 0, r = diameter / 2
        guard p.reserve(-r - m, r + m, 0, diameter + 2 * m) else { return false }
        let cv = m + r
        p.bx(-r, r, m, m + diameter, 0.7, 0.75, finish.mat, finish.tint, shape: .cylinder)
        p.bx(-0.07, 0.07, cv - 0.07, cv + 0.07, 0.04, 0.7, .linen, K.black)
        p.bx(-0.3, 0.3, cv - 0.3, cv + 0.3, 0, 0.04, .linen, K.black, solid: false, shape: .cylinder)
        let n = Swift.min(Swift.max(chairs, 0), 4)
        if n >= 1 { buildChair(p.moved(0, 0), fabric, .simple) }
        if n >= 2 { buildChair(p.moved(0, 2 * m + diameter).turned(2), fabric, .simple) }
        if n >= 3 { buildChair(p.moved(r + m, cv).turned(1), fabric, .simple) }
        if n >= 4 { buildChair(p.moved(-r - m, cv).turned(3), fabric, .simple) }
        return true
    }

    /// Whiteboard on a wall at 0.9...(0.9 + height), with a marker tray and some scribbles. Not solid. Keep it off windows
    /// (see `windowFree`). Footprint ±width/2 × 0...0.08.
    @discardableResult
    static func whiteboard(_ p: Placer, width: Float = 2.0, height: Float = 1.2, y: Float = 0.95) -> Bool {
        guard p.reserve(-width / 2, width / 2, 0, 0.08, gap: 0) else { return false }
        p.bx(-width / 2, width / 2, 0, 0.04, y, y + height, .linen, K.light, solid: false)
        p.bx(-width / 2 + 0.03, width / 2 - 0.03, 0.04, 0.05, y + 0.03, y + height - 0.03, .linen, K.light, solid: false)
        p.bx(-0.4, 0.4, 0.04, 0.09, y - 0.03, y, .linen, K.dark, solid: false)
        let top = y + height
        p.bx(-width / 2 + 0.2, -width / 2 + 0.2 + width * 0.35, 0.05, 0.06, top - 0.25, top - 0.235, .linen, 48, solid: false)
        p.bx(-width / 2 + 0.2, -width / 2 + 0.2 + width * 0.22, 0.05, 0.06, top - 0.42, top - 0.405, .linen, K.black, solid: false)
        p.bx(0.1, 0.1 + width * 0.3, 0.05, 0.06, top - 0.6, top - 0.585, .linen, CityTint.granite, solid: false)
        return true
    }

    /// Whiteboard on a stand with feet, for rooms whose walls are windows. Footprint ±0.65 × 0...0.45, height 1.9.
    /// Solid; the board is mid cover (0.8...1.85).
    @discardableResult
    static func whiteboardEasel(_ p: Placer, width: Float = 1.2) -> Bool {
        let h = width / 2 + 0.03
        guard p.reserve(-h, h, 0, 0.45) else { return false }
        for s: Float in [-1, 1] {
            let u = s * (width / 2 + 0.01)
            p.bx(u - 0.025, u + 0.025, 0.17, 0.27, 0.05, 1.9, .linen, K.light)
            p.bx(u - 0.03, u + 0.03, 0, 0.45, 0.02, 0.07, .linen, K.dark, solid: false)
        }
        p.bx(-width / 2, width / 2, 0.19, 0.25, 0.8, 1.85, .linen, K.light)
        p.bx(-width / 2 + 0.03, width / 2 - 0.03, 0.25, 0.26, 0.83, 1.82, .linen, 0, solid: false)
        p.bx(-0.3, 0.3, 0.25, 0.32, 0.77, 0.8, .linen, K.dark, solid: false)
        p.bx(-width / 2 + 0.12, -0.05, 0.26, 0.27, 1.5, 1.515, .linen, 48, solid: false)
        p.bx(0.0, width / 2 - 0.15, 0.26, 0.27, 1.25, 1.265, .linen, CityTint.granite, solid: false)
        return true
    }

    /// Cork notice board with pinned papers. Wall mounted, not solid. Footprint ±width/2 × 0...0.06.
    @discardableResult
    static func noticeBoard(_ p: Placer, width: Float = 1.2, height: Float = 0.9, y: Float = 1.15) -> Bool {
        guard p.reserve(-width / 2, width / 2, 0, 0.06, gap: 0) else { return false }
        p.bx(-width / 2, width / 2, 0, 0.03, y, y + height, .wood, CityTint.lightConcrete, solid: false)
        p.bx(-width / 2 + 0.03, width / 2 - 0.03, 0.03, 0.04, y + 0.03, y + height - 0.03, .linen, CityTint.sand, solid: false)
        let cols: [UInt8] = [0, 48, 10, 0, 49, 0, 12]
        for i in 0..<Swift.min(7, Swift.max(3, Int(width / 0.17))) {
            let fu = -width / 2 + 0.1 + Float(i) * ((width - 0.3) / 6)
            let fy = y + 0.1 + Float((i * 37) % 5) * (height - 0.35) / 5
            p.bx(fu, fu + 0.14, 0.04, 0.05, fy, fy + 0.2, .linen, cols[i % cols.count], solid: false)
        }
        return true
    }

    /// Pull-down projector screen with its roller case. Wall mounted, not solid. Footprint ±width/2 × 0...0.1.
    @discardableResult
    static func projectorScreen(_ p: Placer, width: Float = 2.4, height: Float = 1.5, y: Float = 0.95) -> Bool {
        guard p.reserve(-width / 2, width / 2, 0, 0.1, gap: 0) else { return false }
        p.bx(-width / 2 - 0.03, width / 2 + 0.03, 0, 0.1, y + height, y + height + 0.1, .linen, K.light, solid: false)
        p.bx(-width / 2, width / 2, 0.03, 0.045, y, y + height, .linen, K.light, solid: false)
        p.bx(-width / 2, width / 2, 0.03, 0.05, y - 0.04, y, .linen, K.dark, solid: false)
        return true
    }

    // MARK: equipment

    /// 42U server rack, 2.0 m tall: black cabinet with a front of lit chassis (`open`) or a closed mesh door.
    /// Footprint ±0.31 × 0...1.04, height 2.0 (full cover).
    @discardableResult
    static func serverRack(_ p: Placer) -> Bool {
        serverRackRow(p, count: 1)
    }

    /// A row of server racks side by side with a cable ladder over them. Footprint ±(count × 0.3 + 0.01) × 0...1.04,
    /// height 2.0; all racks face +v. Some racks have closed doors.
    @discardableResult
    static func serverRackRow(_ p: Placer, count: Int = 4, gap: Float = 0.45) -> Bool {
        let n = Swift.max(1, count), total = Float(n) * 0.6
        guard p.reserve(-total / 2 - 0.01, total / 2 + 0.01, 0, 1.04, gap: gap) else { return false }
        p.bx(-total / 2 - 0.01, total / 2 + 0.01, -0.0, 1.02, 0, 0.08, .linen, K.dark)
        p.bx(-total / 2, total / 2, 0, 1.0, 0.08, 2.0, .linen, K.black)
        p.bx(-total / 2, total / 2, 0.1, 0.9, 2.0, 2.06, .linen, K.dark, solid: false)
        for i in 0..<n {
            let cx = -total / 2 + (Float(i) + 0.5) * 0.6
            p.bx(cx - 0.3 + 0.005, cx - 0.3 + 0.015, 1.0, 1.012, 0.08, 2.0, .linen, K.dark, solid: false)
            let led = K.leds[(i + Int(vary(p) * 3)) % 3]
            if vary(p) < 0.3 {
                // Closed mesh door with a vent and two status lights.
                p.bx(cx - 0.265, cx + 0.265, 1.0, 1.02, 0.12, 1.96, .linen, K.dark, solid: false)
                p.bx(cx - 0.2, cx + 0.2, 1.02, 1.028, 0.5, 1.5, .linen, K.black, solid: false)
                p.bx(cx + 0.18, cx + 0.22, 1.02, 1.03, 1.8, 1.84, .linen, led, solid: false)
                p.bx(cx + 0.18, cx + 0.22, 1.02, 1.03, 1.72, 1.76, .linen, K.leds[(i + 1) % 3], solid: false)
            } else {
                for k in 0..<5 {
                    let y0 = 0.16 + Float(k) * 0.38
                    p.bx(cx - 0.26, cx + 0.26, 1.0, 1.016, y0, y0 + (k % 2 == 0 ? 0.3 : 0.16), .linen, K.dark, solid: false)
                    if k % 2 == 0 { p.bx(cx + 0.14, cx + 0.22, 1.016, 1.026, y0 + 0.1, y0 + 0.14, .linen, k == 2 ? K.leds[(k + i) % 3] : led, solid: false) }
                }
            }
        }
        return true
    }

    /// Floor-standing copier / printer with lid, control panel and paper trays. Footprint ±0.4 × 0...0.78, height 1.08.
    @discardableResult
    static func copier(_ p: Placer) -> Bool {
        guard p.reserve(-0.4, 0.4, 0, 0.78) else { return false }
        p.bx(-0.38, 0.38, 0, 0.72, 0.04, 0.82, .linen, K.light)
        p.bx(-0.36, 0.36, 0.02, 0.7, 0.82, 0.96, .linen, K.light)
        p.bx(-0.32, 0.32, 0.06, 0.66, 0.96, 0.975, .linen, K.dark, solid: false)
        p.bx(-0.36, 0.0, 0.46, 0.7, 0.96, 1.02, .linen, K.dark, solid: false)
        p.bx(0.02, 0.3, 0.5, 0.68, 0.975, 1.05, .linen, K.black, solid: false, shape: .wedgePZ)
        p.bx(0.06, 0.26, 0.58, 0.675, 1.02, 1.045, .linen, 53, solid: false)
        p.bx(-0.36, 0.36, 0.72, 0.735, 0.06, 0.2, .linen, K.dark, solid: false)
        p.bx(-0.36, 0.36, 0.72, 0.735, 0.22, 0.4, .linen, K.dark, solid: false)
        p.bx(-0.36, 0.36, 0.72, 0.735, 0.42, 0.78, .linen, K.black, solid: false)
        p.bx(-0.1, 0.1, 0.735, 0.745, 0.13, 0.15, .linen, K.light, solid: false)
        p.bx(-0.1, 0.1, 0.735, 0.745, 0.31, 0.33, .linen, K.light, solid: false)
        p.bx(-0.38, 0.38, 0, 0.72, 0, 0.04, .linen, K.black, solid: false)
        return true
    }

    /// Bottled water cooler: cabinet, tap recess and a blue 19 litre bottle. Footprint ±0.22 × 0...0.4, height 1.45.
    @discardableResult
    static func waterCooler(_ p: Placer) -> Bool {
        guard p.reserve(-0.22, 0.22, 0, 0.4) else { return false }
        p.bx(-0.17, 0.17, 0.03, 0.37, 0.04, 1.0, .linen, K.light)
        p.bx(-0.19, 0.19, 0.02, 0.39, 1.0, 1.04, .linen, K.light)
        p.bx(-0.14, 0.14, 0.06, 0.34, 1.04, 1.45, .linen, 48, shape: .cylinder)
        p.bx(-0.11, 0.11, 0.37, 0.385, 0.72, 0.9, .linen, K.black, solid: false)
        p.bx(-0.07, -0.03, 0.385, 0.42, 0.84, 0.88, .linen, 48, solid: false)
        p.bx(0.03, 0.07, 0.385, 0.42, 0.84, 0.88, .linen, CityTint.granite, solid: false)
        p.bx(-0.12, 0.12, 0.36, 0.42, 0.68, 0.7, .linen, K.dark, solid: false)
        p.bx(-0.17, 0.17, 0.03, 0.37, 0, 0.04, .linen, K.black, solid: false)
        return true
    }

    /// Break-room counter with coffee machine, microwave and mini fridge doors. Footprint ±0.8 × 0...0.7, height 0.94
    /// (machines 1.3). Cover: low.
    @discardableResult
    static func coffeeStation(_ p: Placer, finish: Finish = .walnut) -> Bool {
        guard p.reserve(-0.8, 0.8, 0, 0.7) else { return false }
        p.bx(-0.77, 0.77, 0.02, 0.62, 0.06, 0.9, .linen, K.dark)
        for i in 0..<3 {
            let u0 = -0.77 + Float(i) * 0.513
            p.bx(u0 + 0.012, u0 + 0.5, 0.62, 0.636, 0.1, 0.88, finish.mat, finish.tint)
            let hx = u0 + (i == 1 ? 0.07 : 0.44)
            p.bx(hx - 0.01, hx + 0.01, 0.636, 0.646, 0.55, 0.78, .linen, K.black, solid: false)
        }
        p.bx(-0.8, 0.8, 0, 0.66, 0.9, 0.94, .linen, K.light)
        p.bx(-0.77, 0.77, 0.04, 0.6, 0, 0.06, .linen, K.black, solid: false)
        // Machines.
        p.bx(-0.6, -0.3, 0.12, 0.42, 0.94, 1.32, .linen, K.black, solid: false)
        p.bx(-0.54, -0.36, 0.42, 0.45, 1.04, 1.2, .linen, K.dark, solid: false)
        p.bx(-0.5, -0.4, 0.28, 0.4, 0.94, 1.04, .linen, 53, solid: false)
        p.bx(0.1, 0.55, 0.14, 0.5, 0.94, 1.22, .linen, K.light, solid: false)
        p.bx(0.14, 0.37, 0.5, 0.515, 0.99, 1.17, .linen, K.black, solid: false)
        return true
    }

    /// Snack and drink vending machine, lit front and a dispenser flap. Footprint ±0.5 × 0...0.9, height 1.85 (full cover).
    @discardableResult
    static func vendingMachine(_ p: Placer, tint: UInt8 = CityTint.burntOrange) -> Bool {
        guard p.reserve(-0.5, 0.5, 0, 0.9) else { return false }
        p.bx(-0.45, 0.45, 0, 0.8, 0.04, 1.85, .linen, tint)
        p.bx(-0.45, 0.45, 0, 0.8, 0, 0.04, .linen, K.black, solid: false)
        p.bx(-0.4, 0.14, 0.8, 0.83, 0.42, 1.7, .linen, K.black, solid: false)
        let cols: [UInt8] = [10, 48, CityTint.granite, 49, 12, 53]
        for r in 0..<4 {
            let y = 0.55 + Float(r) * 0.29
            p.bx(-0.38, 0.12, 0.83, 0.845, y, y + 0.2, .linen, cols[(r * 2 + 1) % cols.count], solid: false)
            p.bx(-0.38, 0.12, 0.845, 0.85, y, y + 0.02, .linen, K.light, solid: false)
        }
        p.bx(-0.4, 0.1, 0.8, 0.83, 0.1, 0.36, .linen, K.black, solid: false)
        p.bx(0.2, 0.4, 0.8, 0.83, 0.7, 1.5, .linen, K.dark, solid: false)
        p.bx(0.24, 0.36, 0.83, 0.845, 1.2, 1.4, .linen, 53, solid: false)
        p.bx(0.25, 0.35, 0.83, 0.845, 0.8, 1.05, .linen, K.light, solid: false)
        p.bx(-0.4, 0.4, 0.8, 0.84, 1.72, 1.83, .linen, K.light, solid: false)
        return true
    }

    /// Three recycling bins in a row (blue, green, grey). Footprint ±0.5 × 0...0.42, height 0.8. Cover: low.
    @discardableResult
    static func recycleBins(_ p: Placer) -> Bool {
        guard p.reserve(-0.5, 0.5, 0, 0.42) else { return false }
        let cols: [UInt8] = [48, 49, 22]
        for i in 0..<3 {
            let c = cols[i]
            let u = -0.33 + Float(i) * 0.33
            p.bx(u - 0.14, u + 0.14, 0.04, 0.4, 0, 0.74, .linen, c)
            p.bx(u - 0.155, u + 0.155, 0.03, 0.41, 0.74, 0.8, .linen, K.dark)
            p.bx(u - 0.1, u + 0.1, 0.4, 0.41, 0.4, 0.55, .linen, K.light, solid: false)
        }
        return true
    }

    // MARK: reception

    /// Reception island: a logo wall behind, staff worktop with monitors and chairs, a chest-high counter with a stone top
    /// facing the visitors, and a 1 m opening at the right end for staff. Footprint ±(width/2 + 0.03) × 0...2.06,
    /// counter 1.12 (cover), wall 2.5. `backdrop: false` for a desk against a real wall.
    @discardableResult
    static func receptionDesk(_ p: Placer, width: Float = 3.4, backdrop: Bool = true, finish: Finish = .walnut, accent: UInt8 = CityTint.burntOrange) -> Bool {
        let w = Swift.max(width, 2.4), h = w / 2
        guard p.reserve(-h - 0.03, h + 0.03, 0, 2.06) else { return false }
        if backdrop {
            p.bx(-h, h, 0, 0.15, 0, 2.5, .linen, CityTint.wall(0))
            p.bx(-h + 0.4, h - 0.4, 0.15, 0.17, 1.35, 2.05, .linen, accent, solid: false)
            for i in 0..<3 {
                let u = -0.45 + Float(i) * 0.4
                p.bx(u, u + 0.24, 0.17, 0.185, 1.5 + Float(i % 2) * 0.1, 1.9, .linen, K.light, solid: false)
            }
        }
        let cu1 = h - 1.0
        // Counter body, slab top and the front panels.
        p.bx(-h, cu1, 1.3, 1.95, 0, 1.07, finish.mat, finish.tint)
        p.bx(-h - 0.03, cu1 + 0.03, 1.25, 2.04, 1.07, 1.12, .linen, K.light)
        p.bx(-h + 0.1, cu1 - 0.1, 1.95, 1.97, 0.12, 0.95, .linen, accent, solid: false)
        for i in 0..<3 {
            let u = -h + 0.1 + Float(i) * (cu1 + h - 0.24) * 0.5
            p.bx(u, u + 0.12, 1.95, 1.985, 0.1, 0.97, finish.mat, finish.tint, solid: false)
        }
        // Staff worktop behind the counter, two screens and two chairs.
        let wu0 = -h + 0.2, wu1 = cu1 - 0.15
        p.bx(wu0, wu1, 0.88, 1.3, 0.71, 0.75, finish.mat, finish.tint)
        p.bx(wu0 + 0.02, wu0 + 0.06, 0.9, 1.26, 0, 0.71, .linen, K.dark)
        p.bx(wu1 - 0.06, wu1 - 0.02, 0.9, 1.26, 0, 0.71, .linen, K.dark)
        for u in [wu0 + 0.7, wu1 - 0.7] {
            let q = p.moved(u, 1.15).turned(2)
            buildMonitor(q, u: 0, v: 0)
            buildKeyboard(q, u: 0, v: 0.1)
            buildChair(p.moved(u, 0.4), .teal, .task)
        }
        return true
    }

    // MARK: greenery and extras

    /// Potted office plant (ficus): pot, trunk and two layers of leaves; leaves are not solid. Footprint ±0.38 × 0...0.7,
    /// height `height` (1.3 to 2.2).
    @discardableResult
    static func plant(_ p: Placer, height: Float = 1.6) -> Bool {
        guard p.reserve(-0.38, 0.38, 0, 0.7) else { return false }
        let hh = Swift.min(Swift.max(height, 1.0), 2.4)
        p.bx(-0.2, 0.2, 0.15, 0.55, 0, 0.42, .linen, CityTint.burntOrange)
        p.bx(-0.22, 0.22, 0.13, 0.57, 0.42, 0.46, .linen, CityTint.burntOrange)
        p.beam(float3(0, 0.46, 0.35), float3(0, hh * 0.7, 0.35), radius: 0.03, .wood, tint: K.dark)
        p.bx(-0.36, 0.36, 0.0, 0.7, hh * 0.5, hh * 0.5 + 0.55, .linen, K.leaf, solid: false, shape: .dome)
        p.bx(-0.26, 0.26, 0.09, 0.61, hh * 0.5 + 0.35, hh, .linen, CityTint.cedar, solid: false, shape: .dome)
        return true
    }

    /// A planter box topped with a clipped hedge: a chest-high divider that is also cover. Footprint ±length/2 × 0...0.5,
    /// height 1.25.
    @discardableResult
    static func planterDivider(_ p: Placer, length: Float = 2.0, gap: Float = 0.45) -> Bool {
        guard p.reserve(-length / 2, length / 2, 0, 0.5, gap: gap) else { return false }
        p.bx(-length / 2, length / 2, 0, 0.5, 0, 0.45, .wood, CityTint.lightConcrete)
        p.bx(-length / 2 - 0.02, length / 2 + 0.02, -0.02, 0.52, 0.45, 0.5, .wood, CityTint.lightConcrete, solid: false)
        let n = Swift.max(1, Int((length / 0.9).rounded()))
        let step = length / Float(n)
        for i in 0..<n {
            let u0 = -length / 2 + Float(i) * step
            let top: Float = 1.15 + Float((i * 7) % 3) * 0.05
            p.bx(u0 + 0.02, u0 + step - 0.02, 0.04, 0.46, 0.5, top, .linen, i % 2 == 0 ? K.leaf : CityTint.cedar, shape: .dome)
        }
        return true
    }

    /// Phone / focus booth: an acoustic box 1.6 × 1.5 with a 0.9 m opening, a bench and a shelf inside. Walk in to hide.
    /// Footprint ±0.8 × 0...1.5, height 2.2 (full cover).
    @discardableResult
    static func focusBooth(_ p: Placer, fabric: Fabric = .teal) -> Bool {
        guard p.reserve(-0.8, 0.8, 0, 1.5) else { return false }
        p.bx(-0.8, 0.8, 0, 0.06, 0, 2.2, .linen, fabric.tint)
        for s: Float in [-1, 1] {
            p.bx(s * 0.77 - 0.03, s * 0.77 + 0.03, 0.06, 1.5, 0, 2.2, .linen, fabric.tint)
            let u = s * 0.62
            p.bx(u - 0.17, u + 0.17, 1.44, 1.5, 0, 2.2, .linen, fabric.tint)
            p.bx(s * 0.8 - 0.015, s * 0.8 + 0.015, 0, 1.5, 0, 2.2, .linen, K.light, solid: false)
        }
        p.bx(-0.8, 0.8, 0, 1.5, 2.2, 2.26, .linen, K.light)
        p.bx(-0.45, 0.45, 1.44, 1.5, 1.95, 2.2, .linen, fabric.tint)
        p.bx(-0.5, 0.5, 0.12, 0.5, 0.42, 0.5, .linen, Fabric.charcoal.tint)
        p.bx(-0.5, 0.5, 0.06, 0.12, 0.5, 0.85, .linen, Fabric.charcoal.tint)
        p.bx(-0.5, 0.5, 0.06, 0.1, 1.2, 1.24, .wood, 0, solid: false)
        p.bx(-0.75, 0.75, 0.06, 0.09, 2.15, 2.2, .linen, 53, solid: false)
        return true
    }

    /// Fluorescent light panel flush under the ceiling (not solid, bright). `height` is the room's ceiling height above the
    /// floor (`room.height`). Needs no floor space, so it only avoids stairs, doors and doorways. Footprint ±width/2 × 0...depth.
    @discardableResult
    static func ceilingLight(_ p: Placer, height: Float, width: Float = 1.2, depth: Float = 0.6) -> Bool {
        guard let a = p.area as? RoomArea else { return false }
        let r = p.rect(-width / 2, width / 2, 0, depth)
        guard r.x0 >= a.bounds.x0 - 0.001, r.x1 <= a.bounds.x1 + 0.001, r.z0 >= a.bounds.z0 - 0.001, r.z1 <= a.bounds.z1 + 0.001,
              !a.keep.contains(where: { $0.overlaps(r) }) else { return false }
        let f = CityBox.detail
        p.box(-width / 2, width / 2, 0, depth, height - 0.045, height - 0.02, .linen, tint: K.light, solid: false, flags: f)
        return true
    }

    // MARK: furnishers

    /// Open-plan floor: desk banks against the wall, rows of desk pods (bench seating with a low screen down the middle)
    /// across the middle, filing, copier, water cooler and plants along the other wall, and a meeting area at the end of
    /// big floors. Walkways of 1.2 m or more round every row. Falls back to a private office under about 5 × 3.6 m.
    static func furnishOpenOffice(_ room: DecorRoom, _ ctx: DecorContext) { room.record.use(room, .office); openPlan(room, ctx, cubicles: false) }

    /// Same floor plan with cubicle islands (fabric partitions 1.45 m high: lots of cover) in place of desk pods.
    static func furnishCubicleFarm(_ room: DecorRoom, _ ctx: DecorContext) { room.record.use(room, .office); openPlan(room, ctx, cubicles: true) }

    /// A boardroom or meeting room: a table with chairs sized to the room (a grid of tables in a hall), a whiteboard and
    /// screen on blank wall, a credenza and plants. Small rooms get a round table.
    static func furnishMeetingRoom(_ room: DecorRoom, _ ctx: DecorContext) { room.record.use(room, .office); meetingRoom(room, ctx) }

    /// Racks of servers in hot and cold aisles (rows of up to six racks, 1.2 m aisles), cabinets on the end walls. A small
    /// closet gets one row along its wall.
    static func furnishServerRoom(_ room: DecorRoom, _ ctx: DecorContext) { room.record.use(room, .office); serverRoom(room, ctx) }

    /// A lobby: the reception desk facing the door (a freestanding island with a logo wall in a deep room), waiting
    /// benches along the sides, plants beside the entrance, and chest-high planters to fight around in a big hall.
    static func furnishReception(_ room: DecorRoom, _ ctx: DecorContext) { room.record.use(room, .lobby); reception(room, ctx) }

    /// A break room: counter with coffee machine, vending machines, water cooler and bins along a wall, round tables with
    /// chairs in a grid in the rest. A small room gets a counter and one table.
    static func furnishBreakroom(_ room: DecorRoom, _ ctx: DecorContext) { room.record.use(room, .office); breakroom(room, ctx) }

    /// One person's office (3 × 3 m to about 7 × 6 m): executive desk or workstation with guest chairs, cabinets, a credenza,
    /// a plant, a small round meeting table in a roomy one. Bigger rooms get a second desk zone.
    static func furnishPrivateOffice(_ room: DecorRoom, _ ctx: DecorContext) { room.record.use(room, .office); privateOffice(room, ctx) }

    /// A records room: back-to-back banks of filing cabinets (cover) with 1.3 m aisles, a copier and cabinets on the walls.
    static func furnishFileRoom(_ room: DecorRoom, _ ctx: DecorContext) { room.record.use(room, .office); fileRoom(room, ctx) }

    // MARK: furnisher tools

    private struct WallItem {
        let width: Float
        let tall: Bool
        let build: (Placer) -> Bool
    }

    private static func pick<T>(_ a: [T], _ ctx: DecorContext) -> T { a[ctx.rng.int(a.count)] }

    /// Ceiling light panels on a grid, wherever nothing is above (stairs, doors, doorways).
    private static func lights(_ lay: Lay, spacing: Float = 4.2) {
        let nx = Swift.max(1, Int((lay.X / spacing).rounded())), ny = Swift.max(1, Int((lay.Y / spacing).rounded()))
        for i in 0..<nx {
            for j in 0..<ny {
                let x = (Float(i) + 0.5) * lay.X / Float(nx), y = (Float(j) + 0.5) * lay.Y / Float(ny)
                // Nudge it clear of anything that must stay open (a doorway, the stairs) if it lands there.
                for (dx, dy) in [(0, 0), (-0.9, 0), (0.9, 0), (0, -0.8), (0, 0.8), (-0.9, -0.8), (0.9, 0.8)] as [(Float, Float)] {
                    if ceilingLight(lay.placer(x + dx, y + dy - 0.3, .py), height: lay.room.height) { break }
                }
            }
        }
    }

    /// Hangs a flat wall piece on the first wall stretch without a window that takes it.
    @discardableResult
    private static func mount(_ lay: Lay, _ walls: [Lay.Wall], width: Float, prefer: Float? = nil, _ build: (Placer) -> Bool) -> Bool {
        for w in walls {
            let len = lay.length(w)
            guard len >= width + 0.6 else { continue }
            var cands: [Float] = []
            if let f = prefer { cands.append(Swift.min(Swift.max(len * f, width / 2 + 0.3), len - width / 2 - 0.3)) }
            var s = width / 2 + 0.3
            while s <= len - width / 2 - 0.3 { cands.append(s); s += 0.6 }
            for s in cands where lay.windowFree(w, s - width / 2, s + width / 2) {
                if build(lay.wall(w, s)) { return true }
            }
        }
        return false
    }

    /// Runs items along a wall from `from` to `to` (metres along it): the `first` ones once each, then `then` at random.
    /// Tall items stay off windows. Pieces that don't fit are skipped; gaps between them vary.
    @discardableResult
    private static func fillWall(_ lay: Lay, _ w: Lay.Wall, from: Float, to: Float, first: [WallItem], then: [WallItem],
                                 gap: ClosedRange<Float> = 0.5...1.6, limit: Int = 99) -> Int {
        let ctx = lay.ctx
        var queue = first
        var s = from, placedCount = 0, rounds = 0
        while s < to - 0.3 && rounds < 150 && placedCount < limit {
            rounds += 1
            var order: [(WallItem, Int?)] = queue.enumerated().map { ($0.element, $0.offset) }
            if !then.isEmpty {
                let st = ctx.rng.int(then.count)
                for k in 0..<then.count { order.append((then[(st + k) % then.count], nil)) }
            }
            var placed = false
            for (it, qi) in order {
                guard s + it.width <= to else { continue }
                if it.tall && !lay.windowFree(w, s, s + it.width) { continue }
                if it.build(lay.wall(w, s + it.width / 2)) {
                    s += it.width + ctx.rng.range(gap.lowerBound, gap.upperBound)
                    if let q = qi { queue.remove(at: q) }
                    placed = true
                    placedCount += 1
                    break
                }
            }
            if !placed { s += 0.6 }
        }
        return placedCount
    }

    private static func cornerPlants(_ lay: Lay, chance: Float = 0.7, height: Float = 1.6) {
        let ctx = lay.ctx
        let spots: [(Float, Float, Lay.Face)] = [(0.4, 0, .py), (lay.X - 0.4, 0, .py), (0.4, lay.Y, .ny), (lay.X - 0.4, lay.Y, .ny)]
        for (x, y, f) in spots where ctx.rng.chance(chance) {
            plant(lay.placer(x, y, f), height: height + ctx.rng.range(-0.2, 0.4))
        }
    }

    // MARK: open plan

    private static func storageItems(_ finish: Finish, _ ctx: DecorContext) -> (first: [WallItem], then: [WallItem]) {
        let steel = pick([Finish.steel, .beige, .graphite], ctx)
        let first = [
            WallItem(width: 0.8, tall: true) { copier($0) },
            WallItem(width: 0.44, tall: true) { waterCooler($0) },
            WallItem(width: 1.0, tall: false) { recycleBins($0) },
        ]
        let then = [
            WallItem(width: 0.92, tall: true) { filingRow($0, count: 2, drawers: 4, finish: steel) },
            WallItem(width: 1.38, tall: true) { filingRow($0, count: 3, drawers: 4, finish: steel) },
            WallItem(width: 1.6, tall: false) { credenza($0, width: 1.6, finish: Finish.walnut) },
            WallItem(width: 0.9, tall: true) { storageCabinet($0, finish: steel) },
            WallItem(width: 0.76, tall: false) { plant($0, height: 1.5) },
            WallItem(width: 1.38, tall: false) { filingRow($0, count: 3, drawers: 2, finish: steel) },
        ]
        return (first, then)
    }

    private static func openPlan(_ room: DecorRoom, _ ctx: DecorContext, cubicles: Bool) {
        let lay = Lay(room, ctx)
        let L = lay.X, S = lay.Y
        guard L >= 2, S >= 2 else { return }
        if L < 5.2 || S < 3.6 { privateOffice(room, ctx); return }
        let finish = pick([Finish.white, .birch, .oak], ctx)
        let fabric = pick(Fabric.allCases, ctx)
        let big = L >= 16 && S >= 8

        // Flat wall pieces first, so cabinets don't take their spot.
        if S >= 5 {
            mount(lay, [.east, .west, .north, .south], width: 2.0, prefer: 0.5) { whiteboard($0, width: 2.0) }
            if L >= 12 { mount(lay, [.north, .south, .west, .east], width: 1.2, prefer: 0.3) { noticeBoard($0) } }
        }

        // The meeting area at the east end of a big floor.
        var xEnd = L
        if big {
            xEnd = L - 7.6
            let tl: Float = 3.6, tw: Float = 1.3, depth = tw + 0.84
            let n = Swift.min(3, Swift.max(1, Int((S - 3.2 + 1.4) / (depth + 1.4))))
            let used = Float(n) * depth + Float(n - 1) * 1.4
            for k in 0..<n {
                let yb = (S - used) / 2 + Float(k) * (depth + 1.4)
                meetingTable(lay.placer(L - 3.9, yb, .py), length: tl, width: tw, finish: finish == .white ? .oak : finish, fabric: fabric)
            }
            if S >= 9 {
                for s in [L - 1.0, L - 2.8, L - 4.6] where lay.windowFree(.north, s - 0.8, s + 0.8) {
                    if focusBooth(lay.wall(.north, s), fabric: fabric) { break }
                }
            }
        }

        // South band: banks of desks with screens, facing the wall.
        let southBand: Float = cubicles ? 0 : 1.3
        if !cubicles && S >= 4.0 {
            let sh: Float = 1.0
            var x: Float = 0
            while x + 1.4 <= xEnd {
                var cnt = Swift.min(4, Int((xEnd - x) / 1.4))
                var done = false
                while cnt >= 1 && !done {
                    let len = Float(cnt) * 1.4 + 0.04
                    done = deskRow(lay.placer(x + len / 2, 0, .py), count: cnt, finish: finish, fabric: fabric, screenHeight: sh)
                    if !done { cnt -= 1 } else { x += len + 1.4 }
                }
                if !done { x += 1.4 }
            }
        }

        // North band: copier, cooler, filing, cabinets, plants.
        let northBand: Float = S >= 5.2 ? 0.65 : 0
        if northBand > 0 {
            let items = storageItems(finish, ctx)
            fillWall(lay, .north, from: 0, to: xEnd, first: items.first, then: items.then)
        }

        // The middle: pods, or cubicle islands, in rows with aisles between.
        let aisle: Float = 1.2
        let yLo: Float = southBand > 0 ? southBand + aisle : 1.3
        let yHi: Float = northBand > 0 ? S - northBand - aisle : S - 1.3
        let hp = yHi - yLo
        let pod: Bool = cubicles ? hp >= 4.1 : hp >= 2.4
        let podDepth: Float = cubicles ? (pod ? 4.07 : 2.03) : 2.4
        let cell: Float = cubicles ? 2.0 : 1.4
        if hp >= podDepth {
            let rowGap: Float = 1.3
            let rows = Swift.max(1, Int((hp + rowGap) / (podDepth + rowGap)))
            let used = Float(rows) * podDepth + Float(rows - 1) * rowGap
            let y0 = yLo + (hp - used) / 2
            let xa: Float = 1.3, xb = xEnd - 1.3
            for r in 0..<rows {
                let y = y0 + Float(r) * (podDepth + rowGap)
                var n = 3
                while n >= 1 {
                    let cw = Float(n) * cell + 0.1
                    let cols = Int((xb - xa + 1.4) / (cw + 1.4))
                    if cols >= 1 {
                        let usedW = Float(cols) * cw + Float(cols - 1) * 1.4
                        var x = xa + (xb - xa - usedW) / 2 + cw / 2
                        let rf = pick([Finish.white, .birch, .oak], ctx), rfab = pick(Fabric.allCases, ctx)
                        for _ in 0..<cols {
                            var k = n
                            while k >= 1 {
                                let p = lay.placer(x, y, .py)
                                let ok: Bool
                                if cubicles {
                                    ok = pod ? cubiclePod(p, count: k, fabric: rfab, finish: rf == .white ? .birch : rf) : cubicleRow(p, count: k, fabric: rfab, finish: rf == .white ? .birch : rf)
                                } else {
                                    ok = deskPod(p, seatsPerSide: k, width: 1.4, finish: rf, fabric: rfab)
                                }
                                if ok { break }
                                k -= 1
                            }
                            x += cw + 1.4
                        }
                        break
                    }
                    n -= 1
                }
            }
        } else if hp >= 1.4 {
            // No room for pods: a few planter dividers down the middle lane, to fight round.
            var x: Float = 3
            while x < xEnd - 2.5 {
                planterDivider(lay.placer(x, yLo + (hp - 0.5) / 2, .py), length: 2.0)
                x += 6
            }
        }
        cornerPlants(lay)
        lights(lay)
    }

    // MARK: private office

    private static func privateOffice(_ room: DecorRoom, _ ctx: DecorContext) {
        let lay = Lay(room, ctx)
        let L = lay.X, S = lay.Y
        guard L >= 2.2, S >= 2.2 else { return }
        lights(lay)
        let walls = Lay.Wall.allCases.sorted {
            let a = lay.windows[$0]?.count ?? 0, b = lay.windows[$1]?.count ?? 0
            return a != b ? a < b : lay.length($0) > lay.length($1)
        }
        var deskWall: Lay.Wall?
        var deskDepth: Float = 0
        let finish = pick([Finish.walnut, .oak, .birch], ctx)
        search: for w in walls {
            let len = lay.length(w), dep = lay.depth(w)
            for off: Float in [0, -1.2, 1.2, -2.4, 2.4] {
                let c = len / 2 + off
                guard c > 1.2, c < len - 1.2 else { continue }
                if len >= 2.8 && dep >= 4.4 && lay.windowFree(w, c - 1.2, c + 1.2),
                   executiveDesk(lay.wall(w, c), width: Swift.min(2.0, len - 1.4), finish: finish, guests: true) {
                    deskWall = w; deskDepth = 2.6; break search
                }
                if len >= 2.8 && dep >= 3.4 && lay.windowFree(w, c - 1.2, c + 1.2),
                   executiveDesk(lay.wall(w, c), width: Swift.min(2.0, len - 1.4), finish: finish, guests: false) {
                    deskWall = w; deskDepth = 1.8; break search
                }
                if dep >= 2.9 && workstation(lay.wall(w, c), width: Swift.min(1.6, len - 0.9), finish: finish == .walnut ? .oak : finish) {
                    deskWall = w; deskDepth = 1.35; break search
                }
            }
        }
        let steel = pick([Finish.steel, .beige, .graphite], ctx)
        let first = [
            WallItem(width: 0.9, tall: true) { storageCabinet($0, finish: steel) },
            WallItem(width: 0.5, tall: true) { filingCabinet($0, drawers: 4, finish: steel) },
        ]
        let then = [
            WallItem(width: 0.76, tall: false) { plant($0, height: 1.6) },
            WallItem(width: 1.6, tall: false) { credenza($0, width: 1.4, finish: finish) },
            WallItem(width: 0.5, tall: false) { filingCabinet($0, drawers: 2, finish: steel) },
        ]
        // Opposite the desk, if there is a metre of walkway left; along the sides in a roomy office.
        if let dw = deskWall {
            let opp: Lay.Wall
            switch dw {
            case .south: opp = .north
            case .north: opp = .south
            case .west: opp = .east
            case .east: opp = .west
            }
            if lay.depth(dw) >= deskDepth + 0.7 + 1.1 {
                fillWall(lay, opp, from: 0, to: lay.length(opp), first: first, then: then, limit: 4)
            }
            let sides: [Lay.Wall] = dw == .south || dw == .north ? [.west, .east] : [.south, .north]
            if lay.depth(dw) >= 4.4 && lay.length(dw) >= 5.2 {
                for sw in sides { fillWall(lay, sw, from: deskDepth + 0.5, to: lay.length(sw) - 0.6, first: [], then: then, limit: 2) }
            }
        }
        if L >= 6.4 && S >= 5.2 {
            roundTable(lay.placer(L / 2 + 0.5, S / 2 - 0.95, .py), diameter: 1.0, chairs: 3, finish: .white, fabric: .teal)
        } else if L >= 5.0 && S >= 4.4 {
            whiteboardEasel(lay.placer(L - 0.9, 0, .py))
        }
        cornerPlants(lay, chance: 0.5)
    }

    // MARK: meeting room

    private static func meetingRoom(_ room: DecorRoom, _ ctx: DecorContext) {
        let lay = Lay(room, ctx)
        let L = lay.X, S = lay.Y
        guard L >= 2.2, S >= 2.2 else { return }
        lights(lay)
        let finish = pick([Finish.walnut, .oak, .birch], ctx)
        let fabric = pick([Fabric.charcoal, .blue, .teal, .slate], ctx)
        // The wall the table's end points at gets the board and the screen.
        mount(lay, [.east, .west, .north, .south], width: 2.0, prefer: 0.5) { whiteboard($0, width: 2.0) }
        if L >= 7 { mount(lay, [.west, .east, .north, .south], width: 2.4, prefer: 0.5) { projectorScreen($0, width: 2.4, height: 1.4) } }
        let hall = L >= 12 && S >= 8.5
        if hall {
            let tl: Float = 3.6, tw: Float = 1.3, depthT = tw + 0.84, widthT = tl + 1.04
            let nx = Swift.max(1, Int((L - 3.2 + 1.4) / (widthT + 1.4))), ny = Swift.max(1, Int((S - 3.2 + 1.4) / (depthT + 1.4)))
            let usedX = Float(nx) * widthT + Float(nx - 1) * 1.4, usedY = Float(ny) * depthT + Float(ny - 1) * 1.4
            for i in 0..<nx {
                for j in 0..<ny {
                    let x = (L - usedX) / 2 + widthT / 2 + Float(i) * (widthT + 1.4)
                    let y = (S - usedY) / 2 + Float(j) * (depthT + 1.4)
                    meetingTable(lay.placer(x, y, .py), length: tl, width: tw, finish: finish, fabric: fabric)
                }
            }
        } else {
            let availL = L - 2 * 1.2 - 1.04, availW = S - 2 * 1.2 - 0.84
            var placed = false
            if availL >= 1.8 && availW >= 0.9 {
                // The biggest table that fits; the doorway's keep-clear zone may push it aside or shrink it.
                var tl = Swift.min(availL, 6.6)
                let tw = Swift.min(Swift.max(availW, 0.9), 1.6)
                while !placed && tl >= 1.8 {
                    let yb0 = (S - (tw + 0.84)) / 2
                    for dy: Float in [0, -0.4, -0.8, 0.4] where !placed {
                        for dx: Float in [0, -0.7, 0.7, -1.4, 1.4] where !placed {
                            guard yb0 + dy >= 0.68 || dy == 0, L / 2 - (tl / 2 + 0.52) - abs(dx) >= 0.68 else { continue }
                            placed = meetingTable(lay.placer(L / 2 + dx, Swift.max(yb0 + dy, 0), .py), length: tl, width: tw, finish: finish, fabric: fabric)
                        }
                    }
                    tl -= 0.8
                }
            }
            if !placed && L >= 3.0 && S >= 3.0 {
                let tiny = Swift.min(L, S) < 4.2
                let chairs = tiny ? 0 : (S >= 4.6 ? 3 : 2)
                let foot: Float = tiny ? 1.0 : 1.84
                for dy: Float in [0, -0.4, 0.4, -0.8] where !placed {
                    for dx: Float in [0, -0.6, 0.6, -1.0, 1.0] where !placed {
                        let y = (S - foot) / 2 + dy
                        guard y >= 0.68, S - y - foot >= 0.68 || dy == 0, (L - foot) / 2 - abs(dx) >= 0.68 else { continue }
                        placed = roundTable(lay.placer(L / 2 + dx, y, .py), diameter: 1.0, chairs: chairs, finish: .white, fabric: fabric)
                    }
                }
                if placed && tiny {
                    for dx: Float in [-0.6, 0.6] { visitorChair(lay.placer(L / 2 + dx, 0, .py), fabric: fabric) }
                }
            }
            if !placed { desk(lay.placer(L / 2, 0, .py), width: 1.2, drawers: .none, finish: finish) }
        }
        let low = [
            WallItem(width: 1.6, tall: false) { credenza($0, width: 1.6, finish: finish) },
            WallItem(width: 0.76, tall: false) { plant($0, height: 1.7) },
        ]
        if S >= 4.6 {
            let w: Lay.Wall = ctx.rng.chance(0.5) ? .north : .south
            fillWall(lay, w, from: 0.5, to: lay.length(w) - 0.5, first: [], then: low, limit: hall ? 5 : 2)
        }
        if !hall && L >= 5 && S >= 4.4 { whiteboardEasel(lay.placer(L - 0.9, S, .ny)) }
        cornerPlants(lay, chance: 0.5)
    }

    // MARK: server room

    private static func serverRoom(_ room: DecorRoom, _ ctx: DecorContext) {
        let lay = Lay(room, ctx)
        let L = lay.X, S = lay.Y
        guard L >= 2.2, S >= 2.2 else { return }
        lights(lay)
        let lane: Float = 1.25
        let endLane: Float = L >= 7 ? 1.6 : lane
        // Cabinets on the end walls (UPS, patch panels), out of the way of the rows.
        if L >= 7 {
            for w in [Lay.Wall.west, .east] {
                storageCabinet(lay.wall(w, S / 2), width: 1.1, finish: .graphite)
            }
        }
        // Rows: fronts face each other across a cold aisle, backs across a hot one.
        var rows: [(Float, Bool)] = []
        var y: Float = lane
        var faceUp = true
        while y + 1.04 <= S - lane + 0.001 {
            rows.append((y, faceUp))
            y += 1.04 + (faceUp ? 1.3 : 1.0)
            faceUp.toggle()
        }
        if rows.isEmpty {
            // A closet: one row against the wall without windows, aisle in front.
            let cands: [Lay.Wall] = [.north, .south, .east, .west].filter { lay.depth($0) >= 2.6 && lay.windowFree($0, 0, lay.length($0)) }
            for w in cands {
                var any = false
                var s: Float = 0.6
                let len = lay.length(w)
                while s + 0.6 <= len - 0.6 {
                    let n = Swift.min(6, Int((len - 0.6 - s) / 0.6))
                    if n < 1 { break }
                    let tot = Float(n) * 0.6 + 0.02
                    if serverRackRow(lay.wall(w, s + tot / 2), count: n) { any = true; s += tot + 1.2 } else { s += 0.6 }
                }
                if any { break }
            }
            return
        }
        let endY = rows.last.map { $0.0 + 1.04 } ?? lane
        let shift = ((S - 2 * lane) - (endY - lane)) / 2
        let xa = endLane, xb = L - endLane
        for (ry, up) in rows {
            let y0 = ry + shift
            var x = xa
            while x + 0.6 <= xb {
                var n = Swift.min(6, Int((xb - x) / 0.6))
                var done = false
                while n >= 1 && !done {
                    let tot = Float(n) * 0.6 + 0.02
                    let p = up ? lay.placer(x + tot / 2, y0, .py) : lay.placer(x + tot / 2, y0 + 1.04, .ny)
                    done = serverRackRow(p, count: n)
                    if done { x += tot + 1.2 } else { n -= 1 }
                }
                if !done { x += 0.6 }
            }
        }
    }

    // MARK: reception

    private static func reception(_ room: DecorRoom, _ ctx: DecorContext) {
        // Which wall has the door? Seen from the door, the room runs north (y) and across it (x).
        var entry: DecorRoom.Wall = .b0
        var door: float3?
        var best: Float = 2.0
        let r = room.bounds
        for d in room.record.doors where room.isGroundFloor {
            let dx = Swift.max(r.x0 - d.x, 0, d.x - r.x1), dz = Swift.max(r.z0 - d.z, 0, d.z - r.z1)
            let dist = (dx * dx + dz * dz).squareRoot()
            if dist < best { best = dist; door = d }
        }
        let probe = Lay(room, ctx)
        if let d = door {
            let (w, _) = probe.nearestWall(world: d)
            entry = Lay.roomWall(w, swap: probe.swap, flipX: false, flipY: false)
        }
        let lay = Lay(room, ctx, entry: entry)
        let X = lay.X, Y = lay.Y
        guard X >= 2.4, Y >= 2.4 else { return }
        lights(lay)
        var ex = X / 2
        if let d = door {
            let (w, s) = lay.nearestWall(world: d)
            if w == .south { ex = s }
        }
        let fabric = pick([Fabric.teal, .blue, .orange, .charcoal], ctx)
        let accent = pick([CityTint.burntOrange, 48, 49, 53], ctx)
        let finish = pick([Finish.walnut, .oak, .birch], ctx)

        // The desk: faces the door, across the room from it.
        var placed = false
        let dw = Swift.min(3.4, Swift.max(2.4, X - 2.6))
        if X >= 4.0 && Y >= 5.0 {
            let island = Y >= 11
            let yb = island ? Swift.min(Swift.max(Y * 0.55 + 1.0, 6.2), Y - 0.9) : Y
            for off: Float in [0, 3.6, -3.6, 5.6, -5.6, 1.8, -1.8] {
                let x = Swift.min(Swift.max(ex + off, dw / 2 + 0.6), X - dw / 2 - 0.6)
                if receptionDesk(lay.placer(x, yb, .ny), width: dw, backdrop: island, finish: finish, accent: accent) { placed = true; break }
            }
        }
        if !placed {
            // Too small for the island: a workstation against the far wall.
            for off: Float in [0, 2.0, -2.0] {
                let x = Swift.min(Swift.max(ex + off, 1.3), X - 1.3)
                if workstation(lay.placer(x, Y, .ny), width: 1.6, finish: finish, fabric: fabric) { break }
            }
        }
        // Waiting: benches along the side walls, plants and bins by the door, cover in the middle of a big hall.
        let bench = WallItem(width: 1.6, tall: false) { waitingBench($0, seats: 3, fabric: fabric) }
        let planter = WallItem(width: 0.76, tall: false) { plant($0, height: 1.7) }
        let bins = WallItem(width: 1.0, tall: false) { recycleBins($0) }
        for w in [Lay.Wall.west, .east] where Y >= 5 {
            fillWall(lay, w, from: 1.0, to: Y - 1.2, first: [], then: [bench, planter], gap: 1.2...3.0, limit: Swift.max(2, Int(Y / 5)))
        }
        if X >= 8 { fillWall(lay, .south, from: 0.4, to: X - 0.4, first: [], then: [planter, bins], gap: 3.0...6.0, limit: 4) }
        if X >= 10 && Y >= 8 {
            // Planter hedges and partitions, short and spaced out, in the open middle.
            var gx: Float = 3
            while gx < X - 2.5 {
                var gy: Float = 4.5
                while gy < Y - 5 {
                    if ctx.rng.chance(0.5) {
                        let px = gx + ctx.rng.range(-0.6, 0.6), py = gy + ctx.rng.range(-0.6, 0.6)
                        if ctx.rng.chance(0.6) { planterDivider(lay.placer(px, py, .py), length: 2.0) } else { partition(lay.placer(px, py, .py), length: 1.6, height: 1.3, fabric: fabric) }
                    }
                    gy += 5
                }
                gx += 5.5
            }
        }
        cornerPlants(lay, chance: 0.6, height: 1.8)
    }

    // MARK: break room

    private static func breakroom(_ room: DecorRoom, _ ctx: DecorContext) {
        let lay = Lay(room, ctx)
        let L = lay.X, S = lay.Y
        guard L >= 2.2, S >= 2.2 else { return }
        lights(lay)
        let finish = pick([Finish.walnut, .oak, .birch], ctx)
        let fabric = pick([Fabric.orange, .green, .teal, .blue, .red], ctx)
        if S >= 4 { mount(lay, [.west, .east, .south, .north], width: 1.2, prefer: 0.5) { noticeBoard($0) } }
        let vtints: [UInt8] = [CityTint.burntOrange, 48, CityTint.granite]
        var vi = ctx.rng.int(3)
        let counter = [
            WallItem(width: 1.6, tall: false) { coffeeStation($0, finish: finish) },
            WallItem(width: 1.0, tall: true) { v in defer { vi += 1 }; return vendingMachine(v, tint: vtints[vi % 3]) },
            WallItem(width: 0.44, tall: true) { waterCooler($0) },
            WallItem(width: 1.0, tall: false) { recycleBins($0) },
        ]
        var extra = counter
        if L >= 9 { extra.append(WallItem(width: 1.0, tall: true) { v in defer { vi += 1 }; return vendingMachine(v, tint: vtints[vi % 3]) }) }
        // The service wall: the long one without windows if there is one.
        let wallsByLen: [Lay.Wall] = [.north, .south].sorted { (lay.windows[$0]?.count ?? 0) < (lay.windows[$1]?.count ?? 0) }
        var serviceWall = wallsByLen[0]
        let filler = [WallItem(width: 0.76, tall: false) { plant($0, height: 1.5) }]
        let n0 = fillWall(lay, serviceWall, from: 0.3, to: L - 0.3, first: extra, then: filler, gap: 0.3...0.9, limit: 8)
        if n0 < 2 {
            // The first wall was mostly taken (a door's zone): use the other long wall.
            let other: Lay.Wall = serviceWall == .north ? .south : .north
            if fillWall(lay, other, from: 0.3, to: L - 0.3, first: extra, then: filler, gap: 0.3...0.9, limit: 8) > n0 { serviceWall = other }
        }
        // Tables.
        let td: Float = 1.1, foot = td + 0.84
        let bandD: Float = 0.95
        let yLo: Float = serviceWall == .south ? bandD + 1.2 : 1.2
        let yHi: Float = serviceWall == .north ? S - bandD - 1.2 : S - 1.2
        let ny = Int((yHi - yLo + 1.3) / (foot + 1.3)), nx = Int((L - 2.4 + 1.3) / (foot + 1.3))
        if ny >= 1 && nx >= 1 {
            let usedX = Float(nx) * foot + Float(nx - 1) * 1.3, usedY = Float(ny) * foot + Float(ny - 1) * 1.3
            for i in 0..<nx {
                for j in 0..<ny {
                    let x = (L - usedX) / 2 + foot / 2 + Float(i) * (foot + 1.3)
                    let y = yLo + (yHi - yLo - usedY) / 2 + Float(j) * (foot + 1.3)
                    roundTable(lay.placer(x, y, .py), diameter: td, chairs: 4, finish: .white, fabric: fabric)
                }
            }
        } else if yHi - yLo >= 1.7 && L >= 3.4 {
            roundTable(lay.placer(L / 2, yLo + (yHi - yLo - 1.7) / 2, .py), diameter: 0.9, chairs: 2, finish: .white, fabric: fabric)
        }
        cornerPlants(lay, chance: 0.4)
    }

    // MARK: file room

    private static func fileRoom(_ room: DecorRoom, _ ctx: DecorContext) {
        let lay = Lay(room, ctx)
        let L = lay.X, S = lay.Y
        guard L >= 2.2, S >= 2.2 else { return }
        lights(lay)
        let steel = pick([Finish.steel, .beige, .graphite], ctx)
        // Walls: copier, a desk for the clerk, cabinets.
        let first = [
            WallItem(width: 0.8, tall: true) { copier($0) },
            WallItem(width: 1.6, tall: false) { v in workstation(v, width: 1.6, finish: .white, fabric: .slate) },
        ]
        let then = [
            WallItem(width: 0.9, tall: true) { storageCabinet($0, finish: steel) },
            WallItem(width: 1.38, tall: true) { filingRow($0, count: 3, drawers: 4, finish: steel) },
        ]
        let hasRows = S >= 5.0 && L >= 4.5
        fillWall(lay, .south, from: 0.3, to: L - 0.3, first: hasRows ? first : [first[0]], then: then, gap: 0.5...1.4, limit: hasRows ? 5 : 3)
        if !hasRows {
            fillWall(lay, .north, from: 0.3, to: L - 0.3, first: [], then: then, gap: 0.4...1.2, limit: 3)
            return
        }
        // Back-to-back banks of cabinets: aisle, bank, aisle...
        let aisle: Float = 1.3
        let yLo: Float = 2.6
        let yHi = S - 1.3
        let pair: Float = 1.3
        let pairs = Int((yHi - yLo + aisle) / (pair + aisle))
        if pairs >= 1 {
            let used = Float(pairs) * pair + Float(pairs - 1) * aisle
            let y0 = yLo + (yHi - yLo - used) / 2
            let xa: Float = 1.4, xb = L - 1.4
            for r in 0..<pairs {
                let ya = y0 + Float(r) * (pair + aisle)
                var x = xa
                while x + 0.46 <= xb {
                    var n = Swift.min(8, Int((xb - x) / 0.46))
                    var done = false
                    while n >= 1 && !done {
                        let tot = Float(n) * 0.46
                        let a = filingRow(lay.placer(x + tot / 2, ya + 0.65, .ny), count: n, drawers: 4, finish: steel, gap: 0)
                        let b = filingRow(lay.placer(x + tot / 2, ya + 0.65, .py), count: n, drawers: 4, finish: steel, gap: 0)
                        done = a || b
                        if done { x += tot + 1.3 } else { n -= 1 }
                    }
                    if !done { x += 0.5 }
                }
            }
        }
        fillWall(lay, .north, from: 0.3, to: L - 0.3, first: [], then: then, gap: 0.6...2.0, limit: 4)
    }

    // MARK: windows

    /// The wall of `room` that is the dividing wall of its floor, if it has one.
    private static func dividerWall(_ room: DecorRoom) -> DecorRoom.Wall? {
        guard let d = room.floor.divider else { return nil }
        if abs(room.rect.b1 - (d.b - 0.08)) < 0.02 { return .b1 }
        if abs(room.rect.b0 - (d.b + 0.08)) < 0.02 { return .b0 }
        return nil
    }

    /// Window openings along a wall, as (from, to) metres from the room's corner along that wall.
    private static func windowSpans(_ room: DecorRoom, _ wall: DecorRoom.Wall) -> [(Float, Float)] {
        let rec = room.record
        guard rec.id >= 0, dividerWall(room) != wall else { return [] }
        let style = rec.spec.facade.style
        guard style.ww > 0, style.floorHasWindows(room.floor.index, height: Float(rec.spec.floors) * style.fh + 1.0) else { return [] }
        let r = room.rect, inner = rec.inner, t = CityBuilder.wall
        let mid: Float, hw: Float, origin: Float
        switch wall {
        case .b0, .b1:
            mid = (inner.a0 + inner.a1) * 0.5; hw = inner.width * 0.5 + t; origin = r.a0
        case .a0, .a1:
            mid = (inner.b0 + inner.b1) * 0.5; hw = inner.depth * 0.5 + t; origin = r.b0
        }
        return style.windowCentres(halfWidth: hw).map { (mid + $0 - style.ww * 0.5 - origin, mid + $0 + style.ww * 0.5 - origin) }
    }

    /// True when no window lies along `from...to` metres of `wall` (measured from the room's a0/b0 corner along the wall).
    /// Tall solid things (cabinets, racks, boards) should only stand there; low furniture can go anywhere.
    static func windowFree(_ room: DecorRoom, wall: DecorRoom.Wall, from: Float, to: Float, margin: Float = 0.15) -> Bool {
        !windowSpans(room, wall).contains { $0.0 < to + margin && $0.1 > from - margin }
    }

    // MARK: layout helper

    /// A room seen in its own frame: x along the chosen axis (the long one unless told otherwise), y across. Places pieces
    /// by (x, y) metres from the corner and the direction they face, through `ctx.placer(room, u:v:turn:)`.
    private struct Lay {
        enum Face { case px, nx, py, ny }
        enum Wall: CaseIterable { case south, north, west, east }

        let room: DecorRoom
        let ctx: DecorContext
        let swap: Bool, flipX: Bool, flipY: Bool
        let X: Float, Y: Float
        let windows: [Wall: [(Float, Float)]]

        init(_ room: DecorRoom, _ ctx: DecorContext, entry: DecorRoom.Wall? = nil) {
            self.room = room
            self.ctx = ctx
            var sw = room.rect.depth > room.rect.width, fy = false
            if let e = entry {
                switch e {
                case .b0: (sw, fy) = (false, false)
                case .b1: (sw, fy) = (false, true)
                case .a0: (sw, fy) = (true, false)
                case .a1: (sw, fy) = (true, true)
                }
            }
            swap = sw
            flipX = false
            flipY = fy
            X = swap ? room.rect.depth : room.rect.width
            Y = swap ? room.rect.width : room.rect.depth
            var w: [Wall: [(Float, Float)]] = [:]
            for lw in Wall.allCases {
                let rw = Lay.roomWall(lw, swap: swap, flipX: flipX, flipY: flipY)
                let along = lw == .south || lw == .north
                let len = along ? X : Y
                let flip = along ? flipX : flipY
                w[lw] = KitOffice.windowSpans(room, rw).map { flip ? (len - $0.1, len - $0.0) : ($0.0, $0.1) }
            }
            windows = w
            // Keep a walkway round everything that must stay reachable (doors, stairs, doorways, loot).
            for k in room.area.keep { room.area.claim(k.inset(-0.8), y: room.y) }
            // The real doors: the map's keep-clear zone sits at the wall's middle, but a door can be moved along the wall.
            if room.isGroundFloor && room.record.id >= 0 {
                let b = room.bounds
                for d in room.record.doors where d.x > b.x0 - 1.0 && d.x < b.x1 + 1.0 && d.z > b.z0 - 1.0 && d.z < b.z1 + 1.0 {
                    room.area.claim(WRect(d.x - 2.0, d.x + 2.0, d.z - 2.0, d.z + 2.0), y: room.y)
                }
            }
        }

        static func roomWall(_ w: Wall, swap: Bool, flipX: Bool, flipY: Bool) -> DecorRoom.Wall {
            var high = w == .north || w == .east
            let alongX = w == .west || w == .east   // wall at fixed x
            if alongX ? flipX : flipY { high.toggle() }
            if alongX { return swap ? (high ? .b1 : .b0) : (high ? .a1 : .a0) }
            return swap ? (high ? .a1 : .a0) : (high ? .b1 : .b0)
        }

        func placer(_ x: Float, _ y: Float, _ f: Face) -> Placer {
            let r = room.rect
            let x1 = flipX ? X - x : x, y1 = flipY ? Y - y : y
            let a = swap ? y1 : x1, b = swap ? x1 : y1
            var d: float2
            switch f {
            case .px: d = float2(1, 0)
            case .nx: d = float2(-1, 0)
            case .py: d = float2(0, 1)
            case .ny: d = float2(0, -1)
            }
            if flipX { d.x = -d.x }
            if flipY { d.y = -d.y }
            let l = swap ? float2(d.y, d.x) : d
            let w = room.record.alongX ? l : float2(l.y, l.x)
            return ctx.placer(room, u: Swift.min(Swift.max(a / r.width, 0), 1), v: Swift.min(Swift.max(b / r.depth, 0), 1), turn: Placer.turn(facing: w))
        }

        /// A placer on a wall at `s` metres along it, facing into the room.
        func wall(_ w: Wall, _ s: Float) -> Placer {
            switch w {
            case .south: return placer(s, 0, .py)
            case .north: return placer(s, Y, .ny)
            case .west: return placer(0, s, .px)
            case .east: return placer(X, s, .nx)
            }
        }

        func length(_ w: Wall) -> Float { w == .south || w == .north ? X : Y }
        func depth(_ w: Wall) -> Float { w == .south || w == .north ? Y : X }

        func windowFree(_ w: Wall, _ s0: Float, _ s1: Float, margin: Float = 0.15) -> Bool {
            !(windows[w] ?? []).contains { $0.0 < s1 + margin && $0.1 > s0 - margin }
        }

        /// Which wall a world point is nearest (a door), as a layout wall and the position along it.
        func nearestWall(world p: float3) -> (Wall, Float) {
            let r = room.rect, l = room.record.local(p)
            let a = l.x - r.a0, b = l.y - r.b0
            let x1 = swap ? b : a, y1 = swap ? a : b
            let x = flipX ? X - x1 : x1, y = flipY ? Y - y1 : y1
            let cands: [(Wall, Float, Float)] = [(.south, abs(y), x), (.north, abs(Y - y), x), (.west, abs(x), y), (.east, abs(X - x), y)]
            let best = cands.min { $0.1 < $1.1 }!
            return (best.0, best.2)
        }
    }
}

private extension Placer {
    @discardableResult
    func bx(_ u0: Float, _ u1: Float, _ v0: Float, _ v1: Float, _ y0: Float, _ y1: Float, _ mat: CityMat, _ tint: UInt8 = 0,
            solid: Bool = true, shape: CityShape = .box) -> Int {
        box(u0, u1, v0, v1, y0, y1, mat, tint: tint, solid: solid, shape: shape)
    }
}

extension KitOffice {
    static func showcase(_ g: DecorGallery) {
        let ctx = g.context
        // Debug: SLIPSTREAM_OFFICE_ONLY=<part of a slot name> shows just those slots (one row, one picture from above).
        if ProcessInfo.processInfo.environment["SLIPSTREAM_OFFICE_TEST"] != nil { selfTest(g) }
        let only = ProcessInfo.processInfo.environment["SLIPSTREAM_OFFICE_TEST"] != nil ? "\u{1}" : ProcessInfo.processInfo.environment["SLIPSTREAM_OFFICE_ONLY"]
        func wanted(_ name: String) -> Bool { only == nil || name.contains(only!) }
        func show(_ name: String, width: Float, depth: Float, _ build: (Placer) -> Void) {
            guard wanted(name) else { return }
            var p = g.slot(name, width: width, depth: depth, indoor: true)
            p.ctx = ctx
            let before = ctx.boxesAdded
            build(p)
            print("office/\(name): \(ctx.boxesAdded - before) boxes")
        }
        show("chairs", width: 4.0, depth: 1) { p in
            chair(p.moved(-1.6, 0), fabric: .blue, style: .task)
            chair(p.moved(-0.55, 0), fabric: .teal, style: .simple)
            chair(p.moved(0.5, 0), fabric: .charcoal, style: .executive)
            visitorChair(p.moved(1.55, 0), fabric: .orange)
        }
        show("waitingBench", width: 3.6, depth: 1) { p in waitingBench(p.moved(-1.0, 0), seats: 3); waitingBench(p.moved(0.9, 0), seats: 2, fabric: .orange) }
        show("desk", width: 5.6, depth: 1) { p in
            desk(p.moved(-1.9, 0), drawers: .right, finish: .oak)
            desk(p.moved(0.05, 0), width: 1.4, drawers: .none, finish: .white)
            desk(p.moved(2.0, 0), drawers: .both, finish: .walnut)
        }
        show("workstation", width: 4.4, depth: 1.5) { p in
            workstation(p.moved(-1.3, 0), finish: .oak)
            workstation(p.moved(0.9, 0), width: 1.8, monitors: 2, finish: .white, fabric: .teal)
        }
        show("deskRow", width: 6.2, depth: 1.5) { p in deskRow(p, count: 4) }
        show("deskPod", width: 6.0, depth: 2.6) { p in deskPod(p.moved(-1.55, 0), seatsPerSide: 2); deskPod(p.moved(1.4, 0), seatsPerSide: 1, fabric: .orange) }
        show("executiveDesk", width: 2.6, depth: 2.8) { p in executiveDesk(p) }
        show("cubicleRow", width: 6.4, depth: 2.2) { p in cubicleRow(p, count: 3) }
        show("cubiclePod", width: 6.4, depth: 4.2) { p in cubiclePod(p, count: 3, fabric: .blue) }
        show("partition", width: 3.8, depth: 1) { p in
            partition(p.moved(-1.0, 0), length: 1.6, height: 1.5, fabric: .slate)
            partition(p.moved(1.0, 0), length: 1.2, height: 1.2, fabric: .orange)
        }
        show("filing", width: 5.0, depth: 1) { p in
            filingCabinet(p.moved(-2.0, 0), drawers: 4)
            filingCabinet(p.moved(-1.0, 0), drawers: 2, finish: .beige)
            filingRow(p.moved(0.4, 0), count: 3, drawers: 3, finish: .graphite)
        }
        show("credenzaStorage", width: 3.8, depth: 1) { p in credenza(p.moved(-1.0, 0)); storageCabinet(p.moved(0.7, 0)) }
        show("meetingTable", width: 4.8, depth: 2.2) { p in meetingTable(p, length: 3.6, width: 1.3) }
        show("roundTables", width: 4.4, depth: 2) { p in roundTable(p.moved(-1.2, 0)); roundTable(p.moved(1.1, 0), diameter: 0.9, chairs: 2, finish: .walnut, fabric: .green) }
        show("whiteboards", width: 6.6, depth: 1.6) { p in
            whiteboard(p.moved(-2.2, 0), width: 2.0)
            noticeBoard(p.moved(0.0, 0))
            projectorScreen(p.moved(1.6, 0), width: 1.8, height: 1.1)
            whiteboardEasel(p.moved(0.8, 0.9))
        }
        show("serverRack", width: 4.6, depth: 1.6) { p in serverRack(p.moved(-1.5, 0)); serverRackRow(p.moved(0.2, 0), count: 3) }
        show("copier", width: 3.6, depth: 1.2) { p in copier(p.moved(-1.35, 0)); waterCooler(p.moved(-0.25, 0)); recycleBins(p.moved(0.95, 0)) }
        show("breakroom", width: 5.4, depth: 1.4) { p in coffeeStation(p.moved(-1.9, 0)); vendingMachine(p.moved(-0.1, 0)); vendingMachine(p.moved(1.4, 0), tint: 48) }
        show("receptionDesk", width: 3.8, depth: 2.4) { p in receptionDesk(p) }
        show("plants", width: 6.0, depth: 1) { p in plant(p.moved(-2.2, 0)); plant(p.moved(-0.95, 0), height: 2.1); planterDivider(p.moved(1.4, 0), length: 3) }
        show("focusBooth", width: 2.4, depth: 1.8) { p in focusBooth(p) }
        show("ceilingLight", width: 2, depth: 1) { p in ceilingLight(p, height: 2.4) }
        func room(_ name: String, _ w: Float, _ d: Float, _ furnish: (DecorRoom, DecorContext) -> Void) {
            guard wanted(name) else { return }
            let r = g.room(name, width: w, depth: d)
            // The gallery's door zone (5 × 6 m) would swallow a small room, so small ones get no door zone at all (the
            // self-test below covers real doors).
            if Swift.min(w, d) < 8 { r.area.keep = [] }
            let before = ctx.boxesAdded, props = ctx.propsAdded
            furnish(r, ctx)
            print("office/\(name): \(ctx.boxesAdded - before) boxes, \(ctx.propsAdded - props) props")
        }
        room("furnishOpenOffice-small", 9, 6, furnishOpenOffice)
        room("furnishOpenOffice-large", 28, 16, furnishOpenOffice)
        room("furnishOpenOffice-narrow", 6, 14, furnishOpenOffice)
        room("furnishCubicleFarm-small", 10, 7, furnishCubicleFarm)
        room("furnishCubicleFarm-large", 26, 15, furnishCubicleFarm)
        room("furnishMeetingRoom-small", 3.6, 3.2, furnishMeetingRoom)
        room("furnishMeetingRoom-mid", 7, 5, furnishMeetingRoom)
        room("furnishMeetingRoom-large", 15, 10, furnishMeetingRoom)
        room("furnishServerRoom-small", 4.2, 3.6, furnishServerRoom)
        room("furnishServerRoom-large", 14, 10, furnishServerRoom)
        room("furnishReception-small", 6, 5, furnishReception)
        room("furnishReception-large", 22, 14, furnishReception)
        room("furnishBreakroom-small", 4, 3.5, furnishBreakroom)
        room("furnishBreakroom-large", 12, 7.5, furnishBreakroom)
        room("furnishPrivateOffice-small", 3.2, 3, furnishPrivateOffice)
        room("furnishPrivateOffice-large", 7, 5.5, furnishPrivateOffice)
        room("furnishFileRoom-small", 5, 4, furnishFileRoom)
        room("furnishFileRoom-large", 13, 8.5, furnishFileRoom)
    }

    private static func ascii(_ r: BuildingRecord, _ boxes: [CityBox], mine: Int) {
        let res: Float = 0.4
        let inner = r.inner
        let na = Int(inner.width / res), nb = Int(inner.depth / res)
        let f = r.floors[0]
        var grid = [[Character]](repeating: [Character](repeating: ".", count: na), count: nb)
        for (bi, bx) in boxes.enumerated() where bx.flags & CityBox.solid != 0 && bx.max.y > f.y + 0.5 && bx.min.y < f.y + 1.7 {
            let lo = r.local(bx.min), hi = r.local(bx.max)
            let a0 = Swift.min(lo.x, hi.x), a1 = Swift.max(lo.x, hi.x), b0 = Swift.min(lo.y, hi.y), b1 = Swift.max(lo.y, hi.y)
            guard a1 > inner.a0, a0 < inner.a1, b1 > inner.b0, b0 < inner.b1, a1 - a0 < 80 else { continue }
            for j in 0..<nb { for i in 0..<na {
                let a = inner.a0 + (Float(i) + 0.5) * res, b = inner.b0 + (Float(j) + 0.5) * res
                if a >= a0 && a <= a1 && b >= b0 && b <= b1 { grid[j][i] = bi >= mine ? "@" : "#" }
            } }
        }
        for k in f.keepClear { for j in 0..<nb { for i in 0..<na {
            let a = inner.a0 + (Float(i) + 0.5) * res, b = inner.b0 + (Float(j) + 0.5) * res
            if k.contains(a, b) && grid[j][i] == "." { grid[j][i] = "k" }
        } } }
        for d in r.doors { let l = r.local(d); let i = Int((l.x - inner.a0) / res), j = Int((l.y - inner.b0) / res); if i >= 0, j >= 0, i < na, j < nb { grid[j][i] = "D" } }
        print("selftest ascii building \(r.id) inner \(inner.width) x \(inner.depth) divider \(String(describing: f.divider?.b)) doorways \(String(describing: f.divider?.doorways))")
        for row in grid { print(String(row)) }
    }

    /// Debug (SLIPSTREAM_OFFICE_TEST=1 with --decor-gallery office): furnishes a sample of the city's real buildings, one
    /// furnisher per building in turn, then runs the walkability check on each (doors, stairs, doorways and loot must stay reachable).
    static func selfTest(_ g: DecorGallery) {
        let kinds: [(String, (DecorRoom, DecorContext) -> Void)] = [
            ("openOffice", furnishOpenOffice), ("cubicleFarm", furnishCubicleFarm), ("meetingRoom", furnishMeetingRoom),
            ("serverRoom", furnishServerRoom), ("reception", furnishReception), ("breakroom", furnishBreakroom),
            ("privateOffice", furnishPrivateOffice), ("fileRoom", furnishFileRoom),
        ]
        var buildings = [Int](repeating: 0, count: kinds.count), rooms = buildings, bad = buildings, boxes = buildings
        var area = [Float](repeating: 0, count: kinds.count)
        let recs = g.b.records
        let step = Int(ProcessInfo.processInfo.environment["SLIPSTREAM_OFFICE_TEST"] ?? "") ?? Swift.max(1, recs.count / 600)
        var next = 0
        for (n, r) in recs.enumerated() where n % step == 0 {
            let k = next % kinds.count
            next += 1
            let before = g.context.boxesAdded
            let first = g.b.city.boxes.count
            let baseline = DecorTools.checkFloors(of: r, boxes: g.b.city.boxes).count
            for room in r.allRooms { kinds[k].1(room, g.context); rooms[k] += 1; area[k] += room.width * room.depth }
            boxes[k] += g.context.boxesAdded - before
            buildings[k] += 1
            let probs = DecorTools.checkFloors(of: r, boxes: g.b.city.boxes)
            if probs.count > baseline {
                bad[k] += 1
                if bad.reduce(0, +) <= 3 { ascii(r, g.b.city.boxes, mine: first) }
                print("selftest BLOCKED \(kinds[k].0) building \(r.id) \(probs.prefix(3).map { "\($0.what) floor \($0.floor)" }.joined(separator: ", "))")
            }
        }
        for (i, k) in kinds.enumerated() {
            print("selftest \(k.0): \(buildings[i]) buildings, \(rooms[i]) rooms, \(Int(area[i])) m2, \(boxes[i]) boxes (\(Int(Float(boxes[i]) / Swift.max(area[i], 1) * 100)) per 100 m2), \(bad[i]) with blocked targets")
        }
    }
}
