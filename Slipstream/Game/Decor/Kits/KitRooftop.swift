import Foundation
import simd

/// Kit: rooftop. Roofs and outsides of buildings: AC units, water tanks, antennas, rooftop bars and gardens, skylights, solar panels, fire escapes, balconies, awnings, billboards.
/// Catalog page: `Docs/decor/kit-rooftop.md`.
///
/// Two families of pieces:
/// - Roof pieces stand on a flat roof (or on the ground, for the mechanical ones): back at v = 0, facing +v, centred on
///   u = 0, y = 0 on the roof. They reserve their footprint with a 0.72 m walking gap, so two of them are never closer
///   than a person can squeeze through.
/// - Wall pieces (awning, balcony, fire escape, mural, split unit, blade sign) hang on the OUTSIDE of a wall: the wall
///   face is at v = 0, the piece sticks out toward +v (so the placer faces away from the building), centred on u = 0.
///   For the ones that sit at a floor above the ground (balcony, fire escape, split unit, blade sign), y = 0 is that
///   storey's floor level: put the placer there with `p.moved(0, 0, y: record.base + Float(k) * record.fh - p.origin.y)`.
///   `KitRooftop.dressFacade` does all that for a whole building.
enum KitRooftop: DecorKit {
    static let name = "rooftop"

    // MARK: - flags, tints, helpers

    /// Solid and drawn close and at middle distance (the default outdoors).
    private static let near: UInt8 = CityBox.solid | CityBox.small
    /// Solid and also drawn from far away (tanks, billboards, big machinery: big silhouettes on the skyline).
    private static let far: UInt8 = CityBox.solid
    /// Collision only.
    private static let hid: UInt8 = CityBox.solid | CityBox.hidden
    /// Walking gap kept round every solid roof piece.
    private static let gapW: Float = 0.72

    private static let dark = CityTint.darkConcrete
    private static let light = CityTint.lightConcrete
    private static let tar = CityTint.tar
    private static let orange = CityTint.burntOrange
    private static let glass: UInt8 = 48

    /// Awning, umbrella and cushion fabrics: red, blue, green, cream, orange, yellow, teal.
    private static func fabric(_ i: Int) -> (CityMat, UInt8) {
        switch ((i % 7) + 7) % 7 {
        case 0: return (.wagon, 5)
        case 1: return (.limewash, 48)
        case 2: return (.limewash, 49)
        case 3: return (.linen, 0)
        case 4: return (.limewash, orange)
        case 5: return (.limewash, CityTint.siding(1))
        default: return (.limewash, 53)
        }
    }

    /// Takes the ground under a wall piece. Nothing is checked in the first metre from the wall (the building's own
    /// footprint cells reach out to it), only from 1.05 m on, so awnings and fire escapes can be asked for right at a wall.
    private static func wallReserve(_ p: Placer, _ u0: Float, _ u1: Float, _ depth: Float, gap: Float = 0.3) -> Bool {
        let from: Float = 1.05
        if depth > from + 0.05, !p.fits(u0, u1, from, depth) { return false }
        p.area?.claim(p.rect(u0, u1, 0, depth).inset(-gap), y: p.origin.y)
        return true
    }

    /// For wall pieces that hang above head height (balcony, awning without posts, split unit): nothing is taken, so
    /// street furniture can stand under them, but the ground in front must not be a road, building, water, a tree or
    /// another section's ground. Like `wallReserve`, the first metre from the wall is not looked at.
    private static func wallFree(_ p: Placer, _ u0: Float, _ u1: Float, _ depth: Float) -> Bool {
        let from: Float = 1.05
        guard depth > from + 0.05 else { return true }
        let r = p.rect(u0, u1, from, depth)
        if let sp = p.area as? DecorSpace {
            let nx = max(1, Int(((r.x1 - r.x0) / 0.5).rounded(.up))), nz = max(1, Int(((r.z1 - r.z0) / 0.5).rounded(.up)))
            for i in 0..<nx {
                for j in 0..<nz {
                    let x = r.x0 + (Float(i) + 0.5) * (r.x1 - r.x0) / Float(nx), z = r.z0 + (Float(j) + 0.5) * (r.z1 - r.z0) / Float(nz)
                    let c = sp.at(x, z)
                    if c == 2 || c == 3 || (c == 1 && !sp.allowRoad) { return false }
                    if sp.current >= 0 && sp.sectionAt(x, z) != sp.current { return false }
                }
            }
            return true
        }
        if let ra = p.area as? RoomArea {
            return r.x0 >= ra.bounds.x0 - 0.001 && r.x1 <= ra.bounds.x1 + 0.001 && r.z0 >= ra.bounds.z0 - 0.001 && r.z1 <= ra.bounds.z1 + 0.001
        }
        return p.fits(u0, u1, from, depth)
    }

    /// A railing along a straight line in u/v (axis-aligned): top and middle rails and balusters as beams, and a hidden
    /// collision box so it stops people and bullets.
    private static func railing(_ p: Placer, _ u0: Float, _ v0: Float, _ u1: Float, _ v1: Float, y: Float, h: Float = 1.05,
                                spacing: Float = 0.7, mat: CityMat = .steel, tint: UInt8 = tar, collide: Bool = true) {
        let len = max(abs(u1 - u0), abs(v1 - v0))
        p.beam(float3(u0, y + h, v0), float3(u1, y + h, v1), radius: 0.03, mat, tint: tint)
        p.beam(float3(u0, y + h * 0.5, v0), float3(u1, y + h * 0.5, v1), radius: 0.02, mat, tint: tint)
        let n = max(1, Int((len / spacing).rounded()))
        for k in 0...n {
            let t = Float(k) / Float(n)
            let u = u0 + (u1 - u0) * t, v = v0 + (v1 - v0) * t
            p.beam(float3(u, y, v), float3(u, y + h, v), radius: k == 0 || k == n ? 0.03 : 0.015, mat, tint: tint)
        }
        if collide {
            p.box(min(u0, u1) - 0.03, max(u0, u1) + 0.03, min(v0, v1) - 0.03, max(v0, v1) + 0.03, y, y + h, .steel, tint: tint, flags: hid)
        }
    }

    // MARK: - mechanical roof pieces

    enum ACSize { case small, medium, large }

    private static func acBody(_ p: Placer, _ u0: Float, _ u1: Float, _ v0: Float, _ v1: Float, _ h: Float, _ tint: UInt8) {
        p.box(u0 + 0.08, u1 - 0.08, v0 + 0.08, v1 - 0.08, 0, 0.14, .concrete, tint: dark)
        p.box(u0, u1, v0, v1, 0.14, h, .limewash, tint: tint)
        let n = max(1, Int(((u1 - u0) / 1.2).rounded()))
        let r = min((u1 - u0) / Float(n), v1 - v0) * 0.36
        let cv = (v0 + v1) * 0.5
        for i in 0..<n {
            let cu = u0 + (u1 - u0) * (Float(i) + 0.5) / Float(n)
            p.box(cu - r, cu + r, cv - r, cv + r, h, h + 0.06, .steel, tint: tar, shape: .cylinder)
            p.box(cu - r * 0.25, cu + r * 0.25, cv - r * 0.25, cv + r * 0.25, h + 0.06, h + 0.1, .limewash, tint: 0, solid: false, shape: .cylinder)
        }
        for y in [h * 0.35, h * 0.6] {
            p.box(u0 + 0.1, u1 - 0.1, v1, v1 + 0.025, y, y + 0.12, .steel, tint: tar, solid: false)
        }
    }

    /// A rooftop air-conditioning condenser: plinth, louvred box, fan on top. Small 1.0 x 0.8 x 0.85 m, medium
    /// 1.6 x 1.1 x 1.1, large 2.4 x 1.4 x 1.35 (two fans).
    @discardableResult
    static func acUnit(_ p: Placer, size: ACSize = .medium, tint: UInt8 = 0) -> Bool {
        let (w, d, h): (Float, Float, Float)
        switch size {
        case .small: (w, d, h) = (1.0, 0.8, 0.85)
        case .medium: (w, d, h) = (1.6, 1.1, 1.1)
        case .large: (w, d, h) = (2.4, 1.4, 1.35)
        }
        guard p.reserve(-w / 2, w / 2, 0, d, gap: gapW) else { return false }
        // The big packaged unit for a large one, the condenser for the rest.
        if size == .large, p.fitModel([("roof_hvac_a", 0)], -w / 2, w / 2, 0, d, height: h + 0.4, minScale: 0.65, centred: true) != nil { return true }
        if p.model("hvac_unit", -w / 2, w / 2, 0, d, height: h, grow: 1.5, minScale: 0.6, centred: true) { return true }
        acBody(p, -w / 2, w / 2, 0, d, h, tint)
        return true
    }

    /// A row of condensers on one plinth with a refrigerant pipe along the back. 2 to 8 units of 1.3 m.
    @discardableResult
    static func acBank(_ p: Placer, count: Int = 3, tint: UInt8 = 0) -> Bool {
        let n = max(2, min(count, 8))
        let uw: Float = 1.3, gap: Float = 0.12, d: Float = 1.0
        let total = Float(n) * uw + Float(n - 1) * gap
        guard p.reserve(-total / 2, total / 2, 0, d, gap: gapW) else { return false }
        for i in 0..<n {
            let u0 = -total / 2 + Float(i) * (uw + gap)
            acBody(p, u0, u0 + uw, 0, d, 1.05, tint)
        }
        p.beam(float3(-total / 2 + 0.1, 0.55, -0.05), float3(total / 2 - 0.1, 0.55, -0.05), radius: 0.04, .limewash, tint: 0)
        return true
    }

    /// A cooling tower: basin, louvred body, round fan stack on top. 2.6 x 2.6, 2.85 m tall. Tall cover.
    @discardableResult
    static func coolingTower(_ p: Placer) -> Bool {
        let s: Float = 2.6, h: Float = 2.3
        guard p.reserve(-s / 2, s / 2, 0, s, gap: gapW) else { return false }
        if p.fitModel([("roof_cooling_tower", 0), ("roof_cooling_tower", 1)], -s / 2, s / 2, 0, s, height: h + 0.8, grow: 1.1, minScale: 0.7,
                      centred: true) != nil { return true }
        p.box(-s / 2, s / 2, 0, s, 0, 0.5, .concrete, tint: dark, flags: far)
        p.box(-s / 2 + 0.1, s / 2 - 0.1, 0.1, s - 0.1, 0.5, h, .limewash, tint: 0, flags: far)
        var y: Float = 0.8
        while y < h - 0.25 {
            p.box(-s / 2 + 0.05, s / 2 - 0.05, s - 0.1, s - 0.08, y, y + 0.08, .steel, tint: tar, solid: false)
            p.box(-s / 2 + 0.05, s / 2 - 0.05, 0.08, 0.1, y, y + 0.08, .steel, tint: tar, solid: false)
            p.box(-s / 2 + 0.08, -s / 2 + 0.1, 0.2, s - 0.2, y, y + 0.08, .steel, tint: tar, solid: false)
            p.box(s / 2 - 0.1, s / 2 - 0.08, 0.2, s - 0.2, y, y + 0.08, .steel, tint: tar, solid: false)
            y += 0.24
        }
        let c = s * 0.5
        p.box(-0.95, 0.95, c - 0.95, c + 0.95, h, h + 0.5, .limewash, tint: 0, flags: far, shape: .cylinder)
        p.box(-0.8, 0.8, c - 0.8, c + 0.8, h + 0.5, h + 0.55, .steel, tint: tar, solid: false, shape: .cylinder)
        p.box(-0.25, 0.25, c - 0.25, c + 0.25, h + 0.55, h + 0.6, .limewash, tint: 0, solid: false, shape: .cylinder)
        // Inlet pipe up the back.
        p.box(-0.9, -0.7, 0.0, 0.2, 0.5, h, .steel, tint: dark, solid: false)
        return true
    }

    /// A wooden water tank on a steel trestle, with a conical roof and a ladder: the New York skyline classic.
    /// 3.2 x 3.2 m, `legs` + 3.9 m tall (6.4 m at the default). Walk under it (legs 2.5 m clear), its legs are thin cover.
    @discardableResult
    static func waterTank(_ p: Placer, legs: Float = 2.5) -> Bool {
        let s: Float = 3.2
        guard p.reserve(-s / 2, s / 2, 0, s, gap: gapW) else { return false }
        let c = s / 2
        for (lu, lv) in [(-1.05, c - 1.05), (1.05, c - 1.05), (-1.05, c + 1.05), (1.05, c + 1.05)] as [(Float, Float)] {
            p.box(lu - 0.09, lu + 0.09, lv - 0.09, lv + 0.09, 0, legs, .iron, tint: dark, flags: far)
        }
        // X braces on the four sides.
        for (a, b) in [(float3(-1.05, 0.2, c - 1.05), float3(1.05, legs - 0.3, c - 1.05)), (float3(1.05, 0.2, c - 1.05), float3(-1.05, legs - 0.3, c - 1.05)),
                       (float3(-1.05, 0.2, c + 1.05), float3(1.05, legs - 0.3, c + 1.05)), (float3(1.05, 0.2, c + 1.05), float3(-1.05, legs - 0.3, c + 1.05)),
                       (float3(-1.05, 0.2, c - 1.05), float3(-1.05, legs - 0.3, c + 1.05)), (float3(1.05, 0.2, c - 1.05), float3(1.05, legs - 0.3, c + 1.05))] {
            p.beam(a, b, radius: 0.03, .iron, tint: dark)
        }
        p.box(-1.45, 1.45, c - 1.45, c + 1.45, legs - 0.1, legs + 0.05, .floor, tint: CityTint.sand, flags: far)
        let top = legs + 0.05 + 2.9
        p.box(-1.3, 1.3, c - 1.3, c + 1.3, legs + 0.05, top, .wood, flags: far, shape: .cylinder)
        for k in 0..<4 {
            let y = legs + 0.4 + Float(k) * 0.8
            p.box(-1.36, 1.36, c - 1.36, c + 1.36, y, y + 0.07, .iron, tint: dark, solid: false, flags: far, shape: .cylinder)
        }
        p.box(-1.5, 1.5, c - 1.5, c + 1.5, top, top + 1.1, .roof, tint: CityTint.cedar, flags: far, shape: .cone)
        p.box(-0.05, 0.05, c - 0.05, c + 0.05, top + 1.1, top + 1.35, .iron, tint: dark, solid: false)
        // Ladder up the front, between the front legs.
        let lv = c + 1.1 + 0.18
        p.beam(float3(-0.3, 0.1, lv), float3(-0.3, top - 0.2, lv), radius: 0.025, .iron, tint: dark)
        p.beam(float3(0.3, 0.1, lv), float3(0.3, top - 0.2, lv), radius: 0.025, .iron, tint: dark)
        var y: Float = 0.4
        while y < top - 0.3 {
            p.beam(float3(-0.3, y, lv), float3(0.3, y, lv), radius: 0.015, .iron, tint: dark)
            y += 0.55
        }
        return true
    }

    /// A lattice radio mast on a concrete plinth: four legs with diagonal braces, sector antennas near the top and a
    /// whip above. `height` 5 to 14 m. Footprint 1.2 x 1.2; a hidden 0.3 m column gives it a thin solid core.
    @discardableResult
    static func antennaMast(_ p: Placer, height: Float = 9) -> Bool {
        let h = max(5, min(height, 14))
        guard p.reserve(-0.6, 0.6, 0, 1.2, gap: gapW) else { return false }
        p.box(-0.5, 0.5, 0.1, 1.1, 0, 0.35, .concrete, tint: dark)
        p.box(-0.15, 0.15, 0.45, 0.75, 0.35, h, .steel, tint: tar, flags: hid)
        let l: Float = 0.22, c: Float = 0.6
        let corners: [(Float, Float)] = [(-l, c - l), (l, c - l), (l, c + l), (-l, c + l)]
        for (u, v) in corners { p.beam(float3(u, 0.35, v), float3(u, h, v), radius: 0.035, .steel, tint: tar) }
        var y: Float = 0.35
        var flip = false
        while y + 1.4 <= h {
            for k in 0..<4 {
                let a = corners[k], b = corners[(k + 1) % 4]
                let lo = float3(flip ? b.0 : a.0, y, flip ? b.1 : a.1), hi = float3(flip ? a.0 : b.0, y + 1.4, flip ? a.1 : b.1)
                p.beam(lo, hi, radius: 0.015, .steel, tint: tar)
            }
            flip.toggle()
            y += 1.4
        }
        // Sector antennas and a whip.
        for (u, v) in corners.prefix(3) {
            p.box(u - 0.1, u + 0.1, v - 0.04, v + 0.04, h - 1.6, h - 0.4, .limewash, solid: false)
        }
        p.beam(float3(0, h, c), float3(0, h + 2, c), radius: 0.012, .steel, tint: tar)
        p.box(-0.4, 0.4, c - 0.4, c + 0.4, h, h + 0.05, .steel, tint: tar, solid: false)
        return true
    }

    /// A satellite dish on a pedestal: a round plate built from bars, a rim, and a feed horn on two arms, facing +v.
    /// `size` 0.9 to 2 m across: 2.3 m tall at 1.2. Slim: only the pedestal is solid.
    @discardableResult
    static func satelliteDish(_ p: Placer, size: Float = 1.2) -> Bool {
        let d = max(0.9, min(size, 2.0)), r = d * 0.5
        guard p.reserve(-max(r, 0.45), max(r, 0.45), 0, 1.1, gap: gapW) else { return false }
        let cy: Float = 1.0 + r + 0.15
        p.box(-0.2, 0.2, 0.25, 0.65, 0, 0.12, .concrete, tint: dark)
        p.box(-0.05, 0.05, 0.4, 0.5, 0.12, cy, .limewash, tint: 0)
        // The dish: bars of a circle's width, one proud rim on the front.
        let n = 7
        for k in 0..<n {
            let t0 = Float(k) / Float(n) * 2 - 1, t1 = Float(k + 1) / Float(n) * 2 - 1
            let tm = (t0 + t1) * 0.5
            let hw = r * (1 - tm * tm).squareRoot()
            p.box(-hw, hw, 0.5, 0.58, cy + t0 * r, cy + t1 * r, .limewash, tint: 0, solid: false)
            p.box(-hw * 0.8, hw * 0.8, 0.58, 0.64, cy + t0 * r * 0.8, cy + t1 * r * 0.8, .limewash, tint: dark, solid: false)
        }
        p.beam(float3(-r * 0.7, cy - r * 0.7, 0.55), float3(0, cy, 1.0), radius: 0.012, .steel, tint: tar)
        p.beam(float3(r * 0.7, cy - r * 0.7, 0.55), float3(0, cy, 1.0), radius: 0.012, .steel, tint: tar)
        p.box(-0.05, 0.05, 0.95, 1.08, cy - 0.05, cy + 0.05, .steel, tint: tar, solid: false)
        return true
    }

    /// A tilted solar array facing +v (turn 0 faces south, the way real arrays face): `rows` rows of `cols` modules,
    /// each row a wedge 1.1 m high at the back sloping to the front, rows 1.1 m apart. Module 1.05 x 1.7 m.
    /// Chest-high cover behind each row; the slope side is open to fire.
    @discardableResult
    static func solarArray(_ p: Placer, cols: Int = 4, rows: Int = 1) -> Bool {
        let nc = max(1, min(cols, 10)), nr = max(1, min(rows, 4))
        let mw: Float = 1.05, md: Float = 1.7, aisle: Float = 1.1
        let w = Float(nc) * mw
        let depth = Float(nr) * md + Float(nr - 1) * aisle
        guard p.reserve(-w / 2, w / 2, 0, depth, gap: gapW) else { return false }
        for r in 0..<nr {
            let v0 = Float(r) * (md + aisle)
            p.box(-w / 2 + 0.1, w / 2 - 0.1, v0 + 0.25, v0 + md - 0.25, 0, 0.2, .limewash, tint: 0)
            p.box(-w / 2, w / 2, v0, v0 + md, 0.2, 1.1, .limewash, tint: 52, shape: .wedgeNZ)
            // Module frames show as pale uprights on the high back face.
            for k in stride(from: 0, through: nc, by: 2) {
                let u = -w / 2 + Float(k) * mw
                p.box(u - 0.02, u + 0.02, v0 - 0.02, v0, 0.22, 1.1, .limewash, tint: 0, solid: false)
            }
        }
        return true
    }

    /// A roof skylight: a concrete curb with a glass gable. 2.0 x 1.6 m (or any size), 0.9 m tall. Waist-high cover.
    @discardableResult
    static func skylight(_ p: Placer, width: Float = 2.0, depth: Float = 1.6) -> Bool {
        let w = max(1, min(width, 5)), d = max(1, min(depth, 4))
        guard p.reserve(-w / 2, w / 2, 0, d, gap: gapW) else { return false }
        p.box(-w / 2, w / 2, 0, d, 0, 0.4, .concrete, tint: light)
        p.box(-w / 2 + 0.07, w / 2 - 0.07, 0.07, d - 0.07, 0.4, 0.95, .limewash, tint: glass, shape: .gableX)
        p.box(-w / 2 + 0.05, w / 2 - 0.05, 0.05, 0.1, 0.4, 0.5, .limewash, tint: 0, solid: false)
        return true
    }

    /// A rooftop utility shed (stair or lift penthouse look-alike) with a steel door, vents and a conduit. 2.6 x 2.2 m,
    /// 2.75 m tall: breaks lines of sight, and can be mantled onto.
    @discardableResult
    static func utilityShed(_ p: Placer, width: Float = 2.6, depth: Float = 2.2) -> Bool {
        let w = max(1.8, min(width, 5)), d = max(1.6, min(depth, 4)), h: Float = 2.6
        guard p.reserve(-w / 2, w / 2, 0, d, gap: gapW) else { return false }
        p.box(-w / 2, w / 2, 0, d, 0, h, .concrete, tint: light, flags: far)
        p.box(-w / 2 - 0.05, w / 2 + 0.05, -0.05, d + 0.1, h, h + 0.12, .concrete, tint: dark, flags: far)
        p.box(-0.5, 0.5, d, d + 0.04, 0, 2.05, .limewash, tint: CityTint.siding(9), solid: false)
        p.box(-0.55, 0.55, d, d + 0.02, 2.05, 2.12, .steel, tint: tar, solid: false)
        p.box(-0.55, -0.5, d, d + 0.02, 0, 2.05, .steel, tint: tar, solid: false)
        p.box(0.5, 0.55, d, d + 0.02, 0, 2.05, .steel, tint: tar, solid: false)
        // Louvred vent beside the door, a light above it, a conduit down the side.
        if w > 2.2 {
            for k in 0..<4 {
                let y = 1.2 + Float(k) * 0.16
                p.box(w / 2 - 0.85, w / 2 - 0.25, d, d + 0.03, y, y + 0.06, .steel, tint: tar, solid: false)
            }
        }
        p.box(-0.12, 0.12, d, d + 0.14, 2.25, 2.4, .limewash, tint: 0, solid: false)
        p.beam(float3(-w / 2 + 0.3, 0.0, d + 0.05), float3(-w / 2 + 0.3, h, d + 0.05), radius: 0.03, .steel, tint: dark)
        return true
    }

    /// A round exhaust stack with a capped mushroom top. 0.8 x 0.8 m footprint, 2.0 m tall (`height` 1.2 to 3).
    @discardableResult
    static func ventStack(_ p: Placer, height: Float = 1.8) -> Bool {
        let h = max(1.2, min(height, 3))
        guard p.reserve(-0.45, 0.45, 0, 0.9, gap: gapW) else { return false }
        p.box(-0.35, 0.35, 0.1, 0.8, 0, 0.25, .concrete, tint: light)
        p.box(-0.22, 0.22, 0.23, 0.67, 0.25, h, .limewash, tint: 0, shape: .cylinder)
        p.box(-0.3, 0.3, 0.15, 0.75, 0.25, 0.4, .steel, tint: dark, solid: false, shape: .cylinder)
        for (u, v) in [(-0.14, 0.34), (0.14, 0.34), (-0.14, 0.56), (0.14, 0.56)] as [(Float, Float)] {
            p.beam(float3(u, h - 0.1, v), float3(u, h + 0.12, v), radius: 0.015, .steel, tint: tar)
        }
        p.box(-0.42, 0.42, 0.04, 0.86, h + 0.12, h + 0.3, .steel, tint: dark, solid: false, shape: .dome)
        return true
    }

    /// A brick chimney with a concrete cap and two clay flue pots. 1.0 x 1.0 m, 2.95 m tall.
    @discardableResult
    static func chimney(_ p: Placer) -> Bool {
        guard p.reserve(-0.6, 0.6, 0, 1.2, gap: gapW) else { return false }
        p.box(-0.55, 0.55, 0.05, 1.15, 0, 0.2, .concrete, tint: dark)
        p.box(-0.45, 0.45, 0.15, 1.05, 0.2, 2.5, .brick, flags: far)
        p.box(-0.55, 0.55, 0.05, 1.15, 2.5, 2.62, .concrete, tint: light)
        p.box(-0.28, -0.04, 0.3, 0.54, 2.62, 2.95, .brick, tint: orange, shape: .cylinder)
        p.box(0.04, 0.28, 0.66, 0.9, 2.62, 2.9, .brick, tint: orange, shape: .cylinder)
        return true
    }

    /// A rectangular ventilation duct on stands, optionally with a vertical riser at the far end. 0.9 m wide, `length`
    /// long (2 to 8 m), 1.15 m tall (riser 2.2 m). Chest-high cover you can vault.
    @discardableResult
    static func ductRun(_ p: Placer, length: Float = 4, riser: Bool = false) -> Bool {
        let l = max(2, min(length, 8))
        guard p.reserve(-0.45, 0.45, 0, l, gap: gapW) else { return false }
        for v in stride(from: Float(0.3), through: l - 0.3, by: max(1.2, (l - 0.6) / 3)) {
            p.box(-0.35, 0.35, v - 0.1, v + 0.1, 0, 0.2, .concrete, tint: dark)
        }
        if PropCatalog.has("duct_rect_straight") {
            // Scanned galvanised duct on its sleepers, in 1.8 m lengths; it collides as the box duct did.
            let n = Swift.max(1, Int((l / 1.8).rounded()))
            let sl = l / Float(n)
            for i in 0..<n {
                let a = Float(i) * sl
                p.model("duct_rect_straight", -0.4, 0.4, a, a + sl, y: 0.2, height: 0.95, stretch: true, solid: false)
            }
            p.box(-0.4, 0.4, 0, l, 0.2, 1.15, .limewash, flags: CityBox.solid | CityBox.hidden)
        } else {
            p.box(-0.4, 0.4, 0, l, 0.2, 1.15, .limewash, tint: 0)
        }
        var v: Float = 0.8
        while v < l - 0.2 {
            p.box(-0.43, 0.43, v, v + 0.1, 0.18, 1.18, .steel, tint: tar, solid: false)
            v += 1.2
        }
        if riser {
            p.box(-0.4, 0.4, l - 0.8, l, 1.15, 2.2, .limewash, tint: 0)
            p.box(-0.46, 0.46, l - 0.86, l + 0.06, 2.2, 2.28, .steel, tint: tar, solid: false)
        }
        return true
    }

    /// A diesel generator in an orange steel housing with an exhaust stack. 1.8 x 0.9 m, 1.1 m tall (stack 2.0 m).
    @discardableResult
    static func generator(_ p: Placer) -> Bool {
        guard p.reserve(-0.95, 0.95, 0, 1.0, gap: gapW) else { return false }
        p.box(-0.9, 0.9, 0.05, 0.95, 0, 0.12, .steel, tint: tar)
        p.box(-0.85, 0.85, 0.1, 0.9, 0.12, 1.1, .limewash, tint: orange)
        for k in 0..<5 {
            let u = -0.6 + Float(k) * 0.22
            p.box(u, u + 0.12, 0.9, 0.93, 0.5, 0.95, .steel, tint: tar, solid: false)
        }
        p.box(0.25, 0.75, 0.9, 0.93, 0.15, 0.4, .limewash, tint: 0, solid: false)
        p.box(-0.8, 0.8, 0.12, 0.88, 1.1, 1.14, .steel, tint: tar, solid: false)
        p.beam(float3(-0.6, 1.1, 0.2), float3(-0.6, 2.0, 0.2), radius: 0.06, .steel, tint: tar)
        p.box(-0.7, -0.5, 0.1, 0.3, 2.0, 2.06, .steel, tint: tar, solid: false)
        return true
    }

    /// A grey electrical cabinet with double doors and a conduit up to a pipe run. 1.1 x 0.5 m, 1.9 m tall.
    @discardableResult
    static func electricalCabinet(_ p: Placer, width: Float = 1.1) -> Bool {
        let w = max(0.8, min(width, 2.2))
        guard p.reserve(-w / 2 - 0.05, w / 2 + 0.05, 0, 0.7, gap: gapW) else { return false }
        p.box(-w / 2 - 0.05, w / 2 + 0.05, 0, 0.65, 0, 0.1, .concrete, tint: dark)
        p.box(-w / 2, w / 2, 0.05, 0.55, 0.1, 1.9, .limewash, tint: CityTint.siding(5))
        p.box(-0.01, 0.01, 0.55, 0.57, 0.15, 1.85, .steel, tint: tar, solid: false)
        p.box(-w / 2 + 0.06, w / 2 - 0.06, 0.55, 0.56, 1.5, 1.8, .steel, tint: tar, solid: false)
        p.box(-0.1, -0.06, 0.55, 0.6, 0.9, 1.1, .steel, tint: tar, solid: false)
        p.beam(float3(w / 2 - 0.1, 1.9, 0.2), float3(w / 2 - 0.1, 2.3, 0.2), radius: 0.035, .limewash, tint: 0)
        return true
    }

    /// A helipad: a low concrete slab with a yellow ring, an H and red corner lights. `size` 6 to 12 m square, 0.15 m
    /// high (a step). Open ground, no cover; the ring and H are paint (not solid).
    @discardableResult
    static func helipad(_ p: Placer, size: Float = 9) -> Bool {
        let s = max(6, min(size, 12))
        guard p.reserve(-s / 2, s / 2, 0, s, gap: 0.3) else { return false }
        let c = s / 2
        p.box(-s / 2, s / 2, 0, s, 0, 0.15, .concrete, tint: dark, flags: far)
        let yellow = (CityMat.limewash, CityTint.siding(1))
        p.box(-s * 0.42, s * 0.42, c - s * 0.42, c + s * 0.42, 0.15, 0.165, yellow.0, tint: yellow.1, solid: false, shape: .cylinder)
        p.box(-s * 0.37, s * 0.37, c - s * 0.37, c + s * 0.37, 0.165, 0.18, .concrete, tint: dark, solid: false, shape: .cylinder)
        let bar = s * 0.05, hh = s * 0.17
        p.box(-hh - bar, -hh + bar, c - hh * 1.25, c + hh * 1.25, 0.18, 0.195, .limewash, solid: false)
        p.box(hh - bar, hh + bar, c - hh * 1.25, c + hh * 1.25, 0.18, 0.195, .limewash, solid: false)
        p.box(-hh, hh, c - bar, c + bar, 0.18, 0.195, .limewash, solid: false)
        for (u, v) in [(-s / 2 + 0.2, 0.2), (s / 2 - 0.2, 0.2), (-s / 2 + 0.2, s - 0.2), (s / 2 - 0.2, s - 0.2)] as [(Float, Float)] {
            p.box(u - 0.08, u + 0.08, v - 0.08, v + 0.08, 0.15, 0.25, .limewash, tint: orange, solid: false)
        }
        return true
    }

    // MARK: - rooftop bars, lounges and gardens

    /// A bar stool: round seat on a post. 0.5 x 0.5 m, 0.7 m high.
    @discardableResult
    static func barStool(_ p: Placer, tint: UInt8 = 0) -> Bool {
        guard p.reserve(-0.25, 0.25, 0, 0.5, gap: 0.3) else { return false }
        stool(p, 0, 0.25, tint)
        return true
    }

    private static func stool(_ p: Placer, _ u: Float, _ v: Float, _ tint: UInt8) {
        if p.fitModel([("metal_stool_01", 0), ("bar_chair_round_01", 0)], u - 0.22, u + 0.22, v - 0.22, v + 0.22, height: 0.8, minScale: 0.7,
                      centred: true, seed: p.modelSeed) != nil { return }
        p.box(u - 0.15, u + 0.15, v - 0.15, v + 0.15, 0, 0.04, .steel, tint: tar, shape: .cylinder)
        p.box(u - 0.04, u + 0.04, v - 0.04, v + 0.04, 0.04, 0.62, .limewash, tint: 0)
        p.box(u - 0.2, u + 0.2, v - 0.2, v + 0.2, 0.62, 0.7, .floor, tint: tint, shape: .cylinder)
    }

    /// A rooftop bar: a back bar with bottle shelves, a chest-high counter with a pale top and brick front, a foot rail,
    /// bar stools and a flat shade roof on two posts. `length` 3 to 7 m, 3.1 m deep, counter 1.12 m, shade 2.8 m.
    /// Back against v = 0 (usually the parapet side), customers on the +v side. Strong cover behind the counter.
    @discardableResult
    static func rooftopBar(_ p: Placer, length: Float = 4.5, shade: Bool = true) -> Bool {
        let l = max(3, min(length, 7))
        guard p.reserve(-l / 2, l / 2, 0, 3.1, gap: gapW) else { return false }
        // Back bar.
        p.box(-l / 2, l / 2, 0, 0.55, 0, 1.0, .floor, tint: CityTint.sand)
        p.box(-l / 2 - 0.03, l / 2 + 0.03, 0, 0.6, 1.0, 1.06, .dressed, tint: light)
        p.box(-l / 2, l / 2, 0, 0.08, 1.06, 2.15, .floor, tint: CityTint.sand)
        for (k, y) in ([1.45, 1.85] as [Float]).enumerated() {
            p.box(-l / 2 + 0.1, l / 2 - 0.1, 0.08, 0.38, y, y + 0.05, .floor, tint: light, solid: false)
            // Bottles: short runs of colour along the shelf.
            var u = -l / 2 + 0.25
            var i = k
            while u < l / 2 - 0.4 {
                let c: UInt8 = [49, 50, 10, 48, 51][i % 5]
                p.box(u, u + 0.34, 0.16, 0.3, y + 0.05, y + 0.3, .limewash, tint: c, solid: false)
                u += 0.42
                i += 1
            }
        }
        // Counter, top and front.
        p.box(-l / 2, l / 2, 1.55, 2.25, 0, 1.08, .floor, tint: CityTint.sand)
        p.box(-l / 2 - 0.05, l / 2 + 0.05, 1.5, 2.4, 1.08, 1.14, .dressed, tint: light)
        p.box(-l / 2, l / 2, 2.25, 2.3, 0.1, 1.0, .brick, solid: false)
        p.beam(float3(-l / 2 + 0.05, 0.22, 2.5), float3(l / 2 - 0.05, 0.22, 2.5), radius: 0.025, .limewash, tint: 0)
        // Stools.
        let ns = max(2, Int((l - 0.6) / 0.95))
        for k in 0..<ns {
            let u = -Float(ns - 1) * 0.5 * 0.95 + Float(k) * 0.95
            stool(p, u, 2.78, k % 2 == 0 ? 0 : CityTint.siding(4))
        }
        // Shade roof on two posts, with a coloured fringe.
        if shade {
            for s: Float in [-1, 1] { p.box(s * (l / 2 - 0.12) - 0.06, s * (l / 2 - 0.12) + 0.06, 1.0, 1.12, 0, 2.8, .floor, tint: CityTint.sand) }
            p.box(-l / 2 - 0.2, l / 2 + 0.2, 0, 2.6, 2.8, 2.9, .steel, tint: dark, solid: false)
            let f = fabric(1)
            p.box(-l / 2 - 0.2, l / 2 + 0.2, 2.6, 2.7, 2.62, 2.9, f.0, tint: f.1, solid: false)
        }
        return true
    }

    private static func chair(_ p: Placer, _ u: Float, _ v: Float, back dirU: Float, _ dirV: Float, _ tint: UInt8) {
        p.box(u - 0.2, u - 0.16, v - 0.2, v + 0.2, 0, 0.42, .steel, tint: dark)
        p.box(u + 0.16, u + 0.2, v - 0.2, v + 0.2, 0, 0.42, .steel, tint: dark)
        p.box(u - 0.22, u + 0.22, v - 0.22, v + 0.22, 0.42, 0.47, .floor, tint: tint)
        if dirV != 0 {
            p.box(u - 0.22, u + 0.22, v + dirV * 0.2 - 0.025, v + dirV * 0.2 + 0.025, 0.47, 0.92, .floor, tint: tint)
        } else {
            p.box(u + dirU * 0.2 - 0.025, u + dirU * 0.2 + 0.025, v - 0.22, v + 0.22, 0.47, 0.92, .floor, tint: tint)
        }
    }

    /// A round table with 2 to 4 chairs and, optionally, a parasol on the table's post. Footprint 2.6 x 2.6 m
    /// (the parasol is 2.2 m wide, overhead, not solid). Table 0.75 m: low cover only.
    @discardableResult
    static func patioSet(_ p: Placer, chairs: Int = 4, umbrella: Bool = true, color: Int = 3) -> Bool {
        guard p.reserve(-1.3, 1.3, 0, 2.6, gap: gapW) else { return false }
        let c: Float = 1.3
        p.box(-0.22, 0.22, c - 0.22, c + 0.22, 0, 0.04, .steel, tint: tar, shape: .cylinder)
        p.box(-0.05, 0.05, c - 0.05, c + 0.05, 0.04, 0.72, .steel, tint: dark)
        p.box(-0.45, 0.45, c - 0.45, c + 0.45, 0.72, 0.78, .floor, tint: CityTint.siding(6), shape: .cylinder)
        let n = max(2, min(chairs, 4))
        let slots: [(Float, Float, Float, Float)] = [(0, c - 0.85, 0, -1), (0, c + 0.85, 0, 1), (-0.85, c, -1, 0), (0.85, c, 1, 0)]
        for k in 0..<n {
            let s = slots[k]
            chair(p, s.0, s.1, back: s.2, s.3, 0)
        }
        if umbrella {
            let f = fabric(color)
            p.box(-0.025, 0.025, c - 0.025, c + 0.025, 0.78, 2.45, .limewash, tint: 0, solid: false)
            p.box(-1.1, 1.1, c - 1.1, c + 1.1, 2.15, 2.65, f.0, tint: f.1, solid: false, shape: .pyramid)
        }
        return true
    }

    /// An outdoor sofa with cushions and a throw pillow. `seats` 2 to 4 (0.8 m each) plus arms: 2.2 x 0.95 m at 3 seats,
    /// back 0.85 m. Back against v = 0. Low cover.
    @discardableResult
    static func loungeSofa(_ p: Placer, seats: Int = 3, color: Int = 3) -> Bool {
        let n = max(2, min(seats, 4))
        let w = Float(n) * 0.8 + 0.4
        guard p.reserve(-w / 2, w / 2, 0, 0.95, gap: 0.5) else { return false }
        let f = fabric(color)
        p.box(-w / 2 + 0.05, w / 2 - 0.05, 0.05, 0.9, 0, 0.12, .steel, tint: tar)
        p.box(-w / 2, w / 2, 0, 0.95, 0.12, 0.4, .floor, tint: CityTint.sand)
        p.box(-w / 2 + 0.2, w / 2 - 0.2, 0.25, 0.93, 0.4, 0.55, f.0, tint: f.1)
        p.box(-w / 2 + 0.2, w / 2 - 0.2, 0.0, 0.25, 0.4, 0.85, f.0, tint: f.1)
        p.box(-w / 2, -w / 2 + 0.2, 0, 0.95, 0.4, 0.62, .floor, tint: CityTint.sand)
        p.box(w / 2 - 0.2, w / 2, 0, 0.95, 0.4, 0.62, .floor, tint: CityTint.sand)
        let g = fabric(color + 3)
        p.box(w / 2 - 0.65, w / 2 - 0.25, 0.25, 0.4, 0.55, 0.9, g.0, tint: g.1, solid: false)
        return true
    }

    /// A sun lounger: a frame with a padded, raised head end. 0.7 x 1.9 m, 0.65 m at the head. Low.
    @discardableResult
    static func sunLounger(_ p: Placer, color: Int = 1) -> Bool {
        guard p.reserve(-0.4, 0.4, 0, 1.9, gap: 0.4) else { return false }
        p.dressed(Dressing("dr_lounger", paint: p.pick(DressPaint.cushions))) {
            let f = fabric(color)
            for (u, v) in [(-0.3, 0.1), (0.3, 0.1), (-0.3, 1.8), (0.3, 1.8)] as [(Float, Float)] {
                p.box(u - 0.03, u + 0.03, v - 0.03, v + 0.03, 0, 0.28, .limewash, tint: 0)
            }
            p.box(-0.35, 0.35, 0.65, 1.9, 0.28, 0.34, f.0, tint: f.1)
            p.box(-0.35, 0.35, 0.0, 0.65, 0.28, 0.34, .floor, tint: CityTint.sand)
            p.box(-0.35, 0.35, 0.0, 0.25, 0.34, 0.66, f.0, tint: f.1)
            p.box(-0.35, 0.35, 0.25, 0.5, 0.34, 0.5, f.0, tint: f.1)
            p.box(-0.35, 0.35, 0.5, 0.65, 0.34, 0.38, f.0, tint: f.1)
        }
        return true
    }

    /// A fire pit: a round stone ring with embers and low flames, on a paver pad, with benches on three sides.
    /// 4.0 x 3.6 m (pit centre 1.4 m out), pit 0.5 m high, benches 0.45 m. Low cover.
    @discardableResult
    static func firePit(_ p: Placer) -> Bool {
        guard p.reserve(-2.0, 2.0, 0, 3.6, gap: gapW) else { return false }
        let c: Float = 1.7
        p.box(-1.9, 1.9, 0, 3.6, 0, 0.04, .pavers, tint: light, solid: false)
        p.box(-0.7, 0.7, c - 0.7, c + 0.7, 0.04, 0.5, .ashlar, tint: dark, shape: .cylinder)
        p.box(-0.5, 0.5, c - 0.5, c + 0.5, 0.5, 0.54, .concrete, tint: tar, solid: false, shape: .cylinder)
        p.box(-0.35, 0.35, c - 0.35, c + 0.35, 0.54, 0.62, .limewash, tint: orange, solid: false, shape: .cylinder)
        p.box(-0.22, 0.22, c - 0.22, c + 0.22, 0.62, 1.05, .limewash, tint: CityTint.siding(1), solid: false, shape: .cone)
        // Benches: back, left, right.
        p.box(-1.0, 1.0, c + 1.15, c + 1.55, 0.0, 0.45, .floor, tint: CityTint.sand)
        p.box(-1.55, -1.15, c - 0.85, c + 0.85, 0.0, 0.45, .floor, tint: CityTint.sand)
        p.box(1.15, 1.55, c - 0.85, c + 0.85, 0.0, 0.45, .floor, tint: CityTint.sand)
        return true
    }

    /// A raised planter with shrubs; `hedge: true` adds a clipped hedge on top for 1.5 m of leafy cover. `length`
    /// 1.2 to 6 m, 0.7 m deep, 0.65 m tall (hedge 1.5 m).
    @discardableResult
    static func planterBox(_ p: Placer, length: Float = 2.4, hedge: Bool = false) -> Bool {
        let l = max(1.2, min(length, 6))
        guard p.reserve(-l / 2, l / 2, 0, 0.7, gap: hedge ? gapW : 0.5) else { return false }
        if PropCatalog.has("planter_box_02") {
            // Scanned timber planters end to end; one hidden block collides as the box trough did.
            let n = Swift.max(1, Int((l / 1.25).rounded()))
            let pl = l / Float(n)
            for k in 0..<n {
                let a = -l / 2 + Float(k) * pl
                p.model(k % 2 == 0 ? "planter_box_02" : "planter_box_01", a + 0.01, a + pl - 0.01, 0, 0.7, height: 0.68, stretch: true, solid: false)
            }
            p.box(-l / 2, l / 2, 0, 0.7, 0, 0.66, .floor, flags: CityBox.solid | CityBox.hidden)
        } else {
            p.box(-l / 2, l / 2, 0, 0.7, 0, 0.6, .floor, tint: CityTint.sand)
            p.box(-l / 2 - 0.03, l / 2 + 0.03, -0.03, 0.73, 0.6, 0.66, .floor, tint: CityTint.siding(0))
        }
        if hedge {
            p.box(-l / 2 + 0.05, l / 2 - 0.05, 0.1, 0.6, 0.66, 1.5, .lawn, tint: CityTint.oak)
            let n = max(1, Int(l / 0.9))
            for k in 0..<n {
                let u = -l / 2 + l * (Float(k) + 0.5) / Float(n)
                p.box(u - 0.4, u + 0.4, 0.0, 0.7, 1.4, 1.75, .lawn, tint: CityTint.oak, solid: false, shape: .dome)
            }
        } else {
            p.box(-l / 2 + 0.05, l / 2 - 0.05, 0.05, 0.65, 0.66, 0.69, .dirt, solid: false)
            let n = max(2, Int(l / 0.6))
            for k in 0..<n {
                let u = -l / 2 + l * (Float(k) + 0.5) / Float(n)
                let big = k % 3 == 1
                p.box(u - 0.3, u + 0.3, 0.05, 0.65, 0.66, big ? 1.3 : 1.05, .forest, tint: big ? CityTint.oak : CityTint.lawn, solid: false, shape: .dome)
            }
        }
        return true
    }

    /// A potted tree: terracotta pot, trunk and a round crown. 1.2 x 1.2 m, 2.4 m tall; the crown is overhead and not solid.
    @discardableResult
    static func potTree(_ p: Placer) -> Bool {
        guard p.reserve(-0.6, 0.6, 0, 1.2, gap: 0.5) else { return false }
        p.box(-0.42, 0.42, 0.18, 1.02, 0, 0.6, .brick, tint: orange, shape: .cylinder)
        p.box(-0.46, 0.46, 0.14, 1.06, 0.55, 0.64, .brick, tint: orange, shape: .cylinder)
        let first = p.b.city.boxes.count
        p.box(-0.06, 0.06, 0.54, 0.66, 0.64, 1.7, .floor, tint: CityTint.sand)
        p.box(-0.7, 0.7, -0.1, 1.3, 1.45, 2.4, .lawn, tint: CityTint.oak, solid: false, shape: .dome)
        p.box(-0.45, 0.45, 0.15, 1.05, 2.1, 2.55, .lawn, tint: CityTint.lawn, solid: false, shape: .dome)
        p.tree(CityBox.potTree, since: first)
        return true
    }

    /// A raised vegetable bed with three rows of crops and tomato stakes. 2.4 x 1.2 m (or any), 0.5 m tall, crops to 0.9 m.
    @discardableResult
    static func raisedBed(_ p: Placer, width: Float = 2.4, depth: Float = 1.2) -> Bool {
        let w = max(1.2, min(width, 5)), d = max(0.8, min(depth, 2))
        guard p.reserve(-w / 2, w / 2, 0, d, gap: 0.5) else { return false }
        p.dressed(Dressing("dr_bed", scale: float3(w / 2.4, 1.2, d))) {
            p.box(-w / 2, w / 2, 0, d, 0, 0.45, .floor, tint: CityTint.siding(6))
            p.box(-w / 2 + 0.06, w / 2 - 0.06, 0.06, d - 0.06, 0.45, 0.5, .dirt, solid: false)
        }
        let rows = max(2, Int(d / 0.4))
        for r in 0..<rows {
            let v = 0.06 + (d - 0.12) * (Float(r) + 0.5) / Float(rows)
            let crop = r % 2 == 0
            p.box(-w / 2 + 0.2, w / 2 - 0.2, v - 0.1, v + 0.1, 0.5, crop ? 0.72 : 0.62, .lawn, tint: crop ? CityTint.lawn : CityTint.oak, solid: false)
        }
        for u in [-w / 2 + 0.4, w / 2 - 0.4] {
            p.beam(float3(u, 0.5, d * 0.5), float3(u, 1.2, d * 0.5), radius: 0.015, .floor, tint: CityTint.sand)
        }
        return true
    }

    /// A timber pergola: four posts, two long beams, cross rafters and a hanging vine. `width` 3 to 7, `depth` 2.5 to
    /// 5 m, 2.75 m tall. Only the posts are solid, the roof is overhead.
    @discardableResult
    static func pergola(_ p: Placer, width: Float = 4, depth: Float = 3) -> Bool {
        let w = max(3, min(width, 7)), d = max(2.5, min(depth, 5))
        guard p.reserve(-w / 2, w / 2, 0, d, gap: gapW) else { return false }
        for (u, v) in [(-w / 2 + 0.12, 0.12), (w / 2 - 0.12, 0.12), (-w / 2 + 0.12, d - 0.12), (w / 2 - 0.12, d - 0.12)] as [(Float, Float)] {
            p.box(u - 0.1, u + 0.1, v - 0.1, v + 0.1, 0, 2.6, .floor, tint: CityTint.siding(9))
        }
        p.box(-w / 2, w / 2, 0.02, 0.26, 2.6, 2.78, .floor, tint: CityTint.siding(9), solid: false)
        p.box(-w / 2, w / 2, d - 0.26, d - 0.02, 2.6, 2.78, .floor, tint: CityTint.siding(9), solid: false)
        let n = max(4, Int(w / 0.5))
        for k in 0...n {
            let u = -w / 2 + 0.1 + (w - 0.2) * Float(k) / Float(n)
            p.box(u - 0.04, u + 0.04, -0.15, d + 0.15, 2.78, 2.88, .floor, tint: CityTint.sand, solid: false)
        }
        // A vine along the back beam.
        var u = -w / 2 + 0.6
        while u < w / 2 - 0.4 {
            p.box(u - 0.35, u + 0.35, 0.0, 0.3, 2.35, 2.72, .lawn, tint: CityTint.oak, solid: false, shape: .dome)
            u += 1.2
        }
        return true
    }

    /// A cabana: four posts, a striped pyramid canopy, a back curtain and a daybed with cushions. 3.2 x 3.2 m, 3.2 m
    /// tall. The daybed is 0.6 m: low cover; the canopy and curtain are not solid.
    @discardableResult
    static func cabana(_ p: Placer, color: Int = 4) -> Bool {
        guard p.reserve(-1.6, 1.6, 0, 3.2, gap: gapW) else { return false }
        let f = fabric(color)
        for (u, v) in [(-1.45, 0.15), (1.45, 0.15), (-1.45, 3.05), (1.45, 3.05)] as [(Float, Float)] {
            p.box(u - 0.07, u + 0.07, v - 0.07, v + 0.07, 0, 2.5, .floor, tint: CityTint.sand)
        }
        p.box(-1.7, 1.7, -0.1, 3.3, 2.5, 3.3, f.0, tint: f.1, solid: false, shape: .pyramid)
        p.box(-1.5, 1.5, 0.05, 0.1, 0.2, 2.45, .linen, solid: false)
        p.box(-1.2, 1.2, 0.5, 2.3, 0, 0.42, .floor, tint: CityTint.sand)
        p.box(-1.15, 1.15, 0.55, 2.25, 0.42, 0.6, .linen)
        p.box(-1.0, -0.2, 0.55, 0.85, 0.6, 0.85, f.0, tint: f.1, solid: false)
        p.box(0.2, 1.0, 0.55, 0.85, 0.6, 0.85, f.0, tint: f.1, solid: false)
        return true
    }

    /// A small glass greenhouse with a door in the front wall, a glass gable roof and plant benches inside.
    /// 3.6 x 2.8 m, 2.0 m walls, 2.7 m ridge. The walls are solid (bullets stop at glass here), roof not solid.
    @discardableResult
    static func greenhouse(_ p: Placer) -> Bool {
        guard p.reserve(-1.8, 1.8, 0, 2.8, gap: gapW) else { return false }
        let wall: (Float, Float, Float, Float) -> Void = { u0, u1, v0, v1 in
            p.box(u0, u1, v0, v1, 0, 0.5, .concrete, tint: light)
            p.box(u0, u1, v0, v1, 0.5, 2.0, .limewash, tint: 51)
        }
        wall(-1.8, 1.8, 0, 0.07)
        wall(-1.8, -1.73, 0.07, 2.73)
        wall(1.73, 1.8, 0.07, 2.73)
        wall(-1.8, -0.45, 2.73, 2.8)
        wall(0.45, 1.8, 2.73, 2.8)
        p.box(-0.5, 0.5, 2.7, 2.83, 2.0, 2.08, .limewash, tint: 0, solid: false)
        p.box(-1.85, 1.85, -0.05, 2.85, 2.0, 2.7, .limewash, tint: 51, solid: false, shape: .gableX)
        for (u, v) in [(-1.8, 0), (1.8, 0), (-1.8, 2.8), (1.8, 2.8)] as [(Float, Float)] {
            p.box(u - 0.05, u + 0.05, v - 0.05, v + 0.05, 0, 2.05, .limewash, tint: 0, solid: false)
        }
        p.box(-1.55, -0.7, 0.3, 2.3, 0, 0.8, .floor, tint: CityTint.siding(6))
        p.box(0.7, 1.55, 0.3, 2.3, 0, 0.8, .floor, tint: CityTint.siding(6))
        p.box(-1.5, -0.75, 0.35, 2.25, 0.8, 1.15, .lawn, tint: CityTint.lawn, solid: false, shape: .dome)
        p.box(0.75, 1.5, 0.35, 2.25, 0.8, 1.15, .lawn, tint: CityTint.oak, solid: false, shape: .dome)
        return true
    }

    /// A line of festoon lights: a post at each end and a drooping wire with bulbs. `length` 3 to 12 m, 2.8 m posts.
    /// Only the posts are solid; the wire is overhead.
    @discardableResult
    static func stringLights(_ p: Placer, length: Float = 5) -> Bool {
        let l = max(3, min(length, 12))
        guard p.reserve(-l / 2, l / 2, 0, 0.4, gap: 0.4) else { return false }
        for s: Float in [-1, 1] {
            p.box(s * (l / 2 - 0.1) - 0.2, s * (l / 2 - 0.1) + 0.2, 0.1, 0.3, 0, 0.12, .concrete, tint: dark)
            p.box(s * (l / 2 - 0.1) - 0.04, s * (l / 2 - 0.1) + 0.04, 0.16, 0.24, 0.12, 2.8, .steel, tint: tar)
        }
        let segs = max(4, Int(l / 0.9))
        var prev = float3(-(l / 2 - 0.1), 2.8, 0.2)
        for k in 1...segs {
            let t = Float(k) / Float(segs)
            let u = -(l / 2 - 0.1) + (l - 0.2) * t
            let y: Float = 2.8 - 0.55 * 4 * t * (1 - t)
            let cur = float3(u, y, 0.2)
            p.beam(prev, cur, radius: 0.01, .steel, tint: tar)
            if k < segs { p.box(u - 0.06, u + 0.06, 0.14, 0.26, y - 0.14, y, .limewash, tint: CityTint.siding(1), solid: false) }
            prev = cur
        }
        return true
    }

    /// A hot tub: a round wooden tub with a pale rim, teal water and an entry step. 2.8 x 2.8 m, 0.9 m tall. Waist-high cover.
    @discardableResult
    static func hotTub(_ p: Placer) -> Bool {
        guard p.reserve(-1.2, 1.2, 0, 2.9, gap: gapW) else { return false }
        let c: Float = 1.2
        p.box(-1.1, 1.1, c - 1.1, c + 1.1, 0, 0.85, .floor, tint: CityTint.sand, shape: .cylinder)
        p.box(-1.15, 1.15, c - 1.15, c + 1.15, 0.85, 0.9, .dressed, tint: light, shape: .cylinder)
        p.box(-0.95, 0.95, c - 0.95, c + 0.95, 0.9, 0.915, .limewash, tint: 53, solid: false, shape: .cylinder)
        p.box(-0.4, 0.4, 2.3, 2.8, 0, 0.42, .floor, tint: CityTint.sand)
        return true
    }

    /// A flagpole on a concrete base with a Texas-style flag (blue bar, white over red). `height` 4 to 10 m. Footprint 0.8 x 0.8.
    @discardableResult
    static func flagPole(_ p: Placer, height: Float = 7, texas: Bool = true) -> Bool {
        let h = max(4, min(height, 10))
        guard p.reserve(-0.4, 0.4, 0, 0.8, gap: 0.5) else { return false }
        p.box(-0.3, 0.3, 0.1, 0.7, 0, 0.3, .concrete, tint: light)
        p.box(-0.04, 0.04, 0.36, 0.44, 0.3, h, .limewash, tint: 0)
        p.box(-0.07, 0.07, 0.33, 0.47, h, h + 0.14, .limewash, tint: orange, solid: false, shape: .dome)
        let top = h - 0.15, fh: Float = 0.95, fw: Float = 1.5
        if texas {
            p.box(0.04, 0.04 + fw * 0.33, 0.39, 0.42, top - fh, top, .limewash, tint: 48, solid: false)
            p.box(0.04 + fw * 0.33, 0.04 + fw, 0.39, 0.42, top - fh * 0.5, top, .limewash, solid: false)
            p.box(0.04 + fw * 0.33, 0.04 + fw, 0.39, 0.42, top - fh, top - fh * 0.5, .brick, solid: false)
        } else {
            let f = fabric(0)
            p.box(0.04, 0.04 + fw, 0.39, 0.42, top - fh, top, f.0, tint: f.1, solid: false)
        }
        return true
    }

    // MARK: - billboard

    /// A billboard on two legs with a front catwalk and three lamps: face toward +v. `width` 4 to 10 m, `height` 2 to 5 m
    /// of board, standing on legs `legs` high (2.4 m: you can walk under it; 5 m and up for a pole billboard on the
    /// ground). `style` 0 sunset, 1 sky, 2 green, 3 night picks the paint. Footprint width + 0.2 by 1.25 m.
    @discardableResult
    static func billboard(_ p: Placer, width: Float = 6, height: Float = 3, legs: Float = 2.4, style: Int = 0) -> Bool {
        let w = max(4, min(width, 10)), h = max(2, min(height, 5)), lg = max(1.5, min(legs, 12))
        guard p.reserve(-w / 2 - 0.1, w / 2 + 0.1, 0, 1.25, gap: gapW) else { return false }
        for s: Float in [-1, 1] {
            let u = s * w * 0.28
            p.box(u - 0.17, u + 0.17, 0.12, 0.42, 0, lg, .steel, tint: dark, flags: far)
        }
        p.beam(float3(-w * 0.28, 0.3, 0.27), float3(w * 0.28, lg - 0.2, 0.27), radius: 0.04, .steel, tint: tar)
        p.beam(float3(w * 0.28, 0.3, 0.27), float3(-w * 0.28, lg - 0.2, 0.27), radius: 0.04, .steel, tint: tar)
        // Board body and its painted face.
        p.box(-w / 2, w / 2, 0.42, 0.62, lg, lg + h, .steel, tint: dark, flags: far)
        let pal: [(UInt8, UInt8, UInt8)] = [(orange, CityTint.siding(1), 52), (48, 7, 10), (49, CityTint.siding(1), 52), (52, 10, 48)]
        let c = pal[((style % 4) + 4) % 4]
        func face(_ f0: Float, _ f1: Float, _ g0: Float, _ g1: Float, _ tint: UInt8, _ mat: CityMat = .limewash, lift: Float = 0) {
            p.box(-w / 2 + w * f0, -w / 2 + w * f1, 0.62 + lift, 0.64 + lift, lg + h * g0, lg + h * g1, mat, tint: tint, solid: false)
        }
        face(0.0, 1.0, 0.0, 1.0, c.0)
        face(0.0, 1.0, 0.0, 0.28, c.2, lift: 0.005)
        face(0.06, 0.52, 0.62, 0.8, c.1, lift: 0.005)
        face(0.06, 0.40, 0.42, 0.52, c.1, lift: 0.005)
        face(0.06, 0.30, 0.3, 0.37, c.1, lift: 0.005)
        face(0.62, 0.94, 0.38, 0.88, c.1, lift: 0.005)
        face(0.66, 0.9, 0.44, 0.82, c.0, lift: 0.01)
        face(0.72, 0.84, 0.52, 0.74, c.2, lift: 0.015)
        // Frame, catwalk, lamps.
        let b: Float = 0.14
        p.box(-w / 2 - b, w / 2 + b, 0.4, 0.7, lg - b, lg, .limewash, tint: 0, solid: false)
        p.box(-w / 2 - b, w / 2 + b, 0.4, 0.7, lg + h, lg + h + b, .limewash, tint: 0, solid: false)
        p.box(-w / 2 - b, -w / 2, 0.4, 0.7, lg, lg + h, .limewash, tint: 0, solid: false)
        p.box(w / 2, w / 2 + b, 0.4, 0.7, lg, lg + h, .limewash, tint: 0, solid: false)
        p.box(-w / 2, w / 2, 0.7, 1.2, lg - 0.12, lg - 0.06, .steel, tint: tar, solid: false)
        p.beam(float3(-w / 2, lg + 0.9, 0.7), float3(w / 2, lg + 0.9, 0.7), radius: 0.02, .steel, tint: tar)
        for s: Float in [-1, 0, 1] {
            let u = s * w * 0.3
            p.beam(float3(u, lg + h + b, 0.55), float3(u, lg + h + 0.35, 1.1), radius: 0.025, .steel, tint: tar)
            p.box(u - 0.14, u + 0.14, 1.0, 1.22, lg + h + 0.25, lg + h + 0.38, .limewash, tint: 0, solid: false)
        }
        return true
    }

    // MARK: - wall pieces

    /// A shop awning: a flat canvas slab in two-colour stripes with a hanging valance, over a door or a window.
    /// Wall face at v = 0, sticks out `depth` m (1 to 3), `width` 1.5 to 7 m, underside `height` m above the placer's
    /// ground (>= 2.4). With `posts` (and depth > 1.8) two front posts hold it up. Solid (people can mantle onto it).
    @discardableResult
    static func awning(_ p: Placer, width: Float = 3.2, depth: Float = 1.6, height: Float = 2.6, color: Int = 0, posts: Bool = false) -> Bool {
        let w = max(1.5, min(width, 7)), d = max(1, min(depth, 3)), y = max(2.4, height)
        guard (posts && d > 1.8) ? wallReserve(p, -w / 2, w / 2, d, gap: 0.3) : wallFree(p, -w / 2, w / 2, d) else { return false }
        let f = fabric(color), g = fabric(3)
        let n = max(2, Int((w / 0.5).rounded()))
        for k in 0..<n {
            let u0 = -w / 2 + w * Float(k) / Float(n), u1 = -w / 2 + w * Float(k + 1) / Float(n)
            let c = k % 2 == 0 ? f : g
            p.box(u0, u1, 0, d, y, y + 0.1, c.0, tint: c.1)
            p.box(u0, u1, d - 0.02, d, y - 0.3, y, c.0, tint: c.1, solid: false)
        }
        p.box(-w / 2, w / 2, 0, 0.1, y - 0.08, y, .steel, tint: tar, solid: false)
        if posts && d > 1.8 {
            for s: Float in [-1, 1] { p.box(s * (w / 2 - 0.1) - 0.04, s * (w / 2 - 0.1) + 0.04, d - 0.1, d - 0.02, 0, y - 0.3, .limewash, tint: 0) }
        }
        return true
    }

    /// A balcony: a concrete slab at floor level with a railing on three sides (hidden collision at 1.05 m), optionally
    /// furnished. Wall face at v = 0, y = 0 is the storey's floor. `width` 1.5 to 5, `depth` 1 to 2 m. `furnish` 0 bare,
    /// 1 potted plants, 2 bistro table and chair. A ledge to climb onto from the street, cover from the front.
    @discardableResult
    static func balcony(_ p: Placer, width: Float = 2.4, depth: Float = 1.4, furnish: Int = 0) -> Bool {
        let w = max(1.5, min(width, 5)), d = max(1, min(depth, 2))
        guard wallFree(p, -w / 2, w / 2, d) else { return false }
        p.box(-w / 2, w / 2, 0, d, -0.18, 0, .concrete, tint: light)
        p.box(-w / 2, w / 2, d - 0.04, d, -0.05, 0, .steel, tint: dark, solid: false)
        railing(p, -w / 2 + 0.03, d - 0.03, w / 2 - 0.03, d - 0.03, y: 0)
        railing(p, -w / 2 + 0.03, 0.02, -w / 2 + 0.03, d - 0.03, y: 0)
        railing(p, w / 2 - 0.03, 0.02, w / 2 - 0.03, d - 0.03, y: 0)
        switch furnish {
        case 1:
            for s: Float in [-1, 1] {
                let u = s * (w / 2 - 0.35)
                p.box(u - 0.2, u + 0.2, 0.15, 0.55, 0, 0.4, .brick, tint: orange, shape: .cylinder)
                p.box(u - 0.3, u + 0.3, 0.05, 0.65, 0.3, 0.9, .lawn, tint: CityTint.oak, solid: false, shape: .dome)
            }
        case 2:
            p.box(-0.02, 0.02, 0.5, 0.54, 0, 0.7, .steel, tint: dark, solid: false)
            p.box(-0.3, 0.3, 0.25, 0.85, 0.7, 0.74, .limewash, tint: CityTint.siding(6), shape: .cylinder)
            chair(p, -0.6, 0.5, back: -1, 0, CityTint.siding(1))
        default: break
        }
        return true
    }

    /// An iron fire escape: a platform at every floor from the first up, stair flights zig-zagging between them (the
    /// lowest one down to the ground). Wall face at v = 0, 2.8 m wide, 1.8 m out, `floors` platforms (1 to 8). The
    /// platform of floor k is at `firstRise` + (k - 1) * `floorHeight` above the placer's ground (firstRise defaults
    /// to floorHeight). Stairs are open treads with 0.4 m rises (walkable), platforms are decks at window level.
    @discardableResult
    static func fireEscape(_ p: Placer, floors: Int = 3, floorHeight: Float = 3.2, firstRise: Float? = nil) -> Bool {
        let n = max(1, min(floors, 8))
        let fh = max(2.6, floorHeight)
        let first = max(1.5, firstRise ?? fh)
        guard wallReserve(p, -1.4, 1.4, 1.8, gap: 0.3) else { return false }
        func level(_ k: Int) -> Float { k <= 0 ? 0 : first + Float(k - 1) * fh }
        let run: Float = 2.24
        for k in 1...n {
            let y = level(k)
            p.box(-1.4, 1.4, 0, 1.0, y - 0.08, y, .steel, tint: tar)
            // Brackets to the wall below the deck, and the rails.
            for u: Float in [-1.3, 1.3] {
                p.beam(float3(u, y - 0.08, 1.0), float3(u, y - 0.9, 0.0), radius: 0.025, .steel, tint: tar)
            }
            let arrivesRight = (k - 1) % 2 == 0
            let r0: Float = arrivesRight ? -1.4 : -0.5, r1: Float = arrivesRight ? 0.5 : 1.4
            railing(p, r0, 0.98, r1, 0.98, y: y, spacing: 0.8, collide: false)
            railing(p, -1.38, 0.02, -1.38, 0.98, y: y, spacing: 0.8, collide: false)
            railing(p, 1.38, 0.02, 1.38, 0.98, y: y, spacing: 0.8, collide: false)
        }
        for k in 0..<n {
            let y0 = level(k), y1 = level(k + 1)
            let m = max(3, Int(((y1 - y0) / 0.4).rounded(.up)))
            let rise = (y1 - y0) / Float(m)
            let step = run / Float(m)
            let rightward = k % 2 == 0
            let uStart: Float = rightward ? -1.4 : 1.4
            let dir: Float = rightward ? 1 : -1
            for j in 1...m {
                let ua = uStart + dir * step * Float(j - 1), ub = uStart + dir * step * Float(j)
                p.box(min(ua, ub), max(ua, ub), 1.05, 1.75, y0 + rise * Float(j) - 0.06, y0 + rise * Float(j), .steel, tint: tar)
            }
            // Stringers and the outer handrail follow the flight.
            let top = uStart + dir * run
            p.beam(float3(uStart, y0, 1.05), float3(top, y1 - 0.06, 1.05), radius: 0.025, .steel, tint: tar)
            p.beam(float3(uStart, y0, 1.75), float3(top, y1 - 0.06, 1.75), radius: 0.025, .steel, tint: tar)
            p.beam(float3(uStart, y0 + 0.95, 1.77), float3(top, y1 + 0.89, 1.77), radius: 0.03, .steel, tint: tar)
            p.beam(float3(uStart, y0, 1.77), float3(uStart, y0 + 0.95, 1.77), radius: 0.025, .steel, tint: tar)
            p.beam(float3(top, y1, 1.77), float3(top, y1 + 0.9, 1.77), radius: 0.025, .steel, tint: tar)
        }
        return true
    }

    /// A mural: painted flat on a wall, in blocks of colour. Wall face at v = 0, `width` x `height` m from y = 0 up.
    /// `style` 0 skyline at dusk, 1 waves, 2 colour blocks. Not solid, reserves nothing. Needs a blank wall; it
    /// covers any windows behind it, so use it on warehouses and plain walls.
    @discardableResult
    static func mural(_ p: Placer, width: Float = 6, height: Float = 3, style: Int = 0) -> Bool {
        let w = max(2, min(width, 14)), h = max(1.5, min(height, 6))
        func r(_ f0: Float, _ f1: Float, _ g0: Float, _ g1: Float, _ mat: CityMat, _ tint: UInt8, _ lift: Float) {
            p.box(-w / 2 + w * f0, -w / 2 + w * f1, 0.012 + lift, 0.03 + lift, h * g0, h * g1, mat, tint: tint, solid: false)
        }
        var seed = UInt32(truncatingIfNeeded: abs(style) &* 2654435761) &+ 12345
        func rnd() -> Float {
            seed = seed &* 1664525 &+ 1013904223
            return Float(seed >> 8) / Float(1 << 24)
        }
        switch ((style % 3) + 3) % 3 {
        case 0:
            r(0, 1, 0, 1, .limewash, 48, 0)
            r(0, 1, 0.45, 0.75, .limewash, CityTint.siding(10), 0.003)
            r(0, 1, 0.3, 0.45, .limewash, orange, 0.003)
            // Sun: stacked bars.
            for k in 0..<5 {
                let half = 0.12 - Float(k) * 0.02
                r(0.7 - half, 0.7 + half, 0.55 + Float(k) * 0.06, 0.55 + Float(k) * 0.06 + 0.045, .limewash, CityTint.siding(1), 0.006)
            }
            var f: Float = 0
            while f < 0.98 {
                let bw = 0.05 + rnd() * 0.06
                let bh = 0.1 + rnd() * 0.45
                r(f, min(1, f + bw), 0, bh, .limewash, 52, 0.009)
                f += bw + 0.005
            }
        case 1:
            r(0, 1, 0, 1, .limewash, 53, 0)
            for k in 0..<5 {
                let g0 = Float(k) * 0.2
                let t: UInt8 = [48, 7, CityTint.siding(1), orange, 49][k]
                r(0.0 + rnd() * 0.1, 1.0 - rnd() * 0.1, g0 + 0.02, g0 + 0.11, .limewash, t, 0.003 + Float(k) * 0.001)
            }
        default:
            r(0, 1, 0, 1, .limewash, CityTint.wall(0), 0)
            let cols = 5, rows = 3
            for i in 0..<cols {
                for j in 0..<rows where rnd() > 0.2 {
                    let t: UInt8 = [orange, 48, 49, CityTint.siding(1), 52, CityTint.siding(4)][Int(rnd() * 6) % 6]
                    r(Float(i) / Float(cols) + 0.01, Float(i + 1) / Float(cols) - 0.01, Float(j) / Float(rows) + 0.02, Float(j + 1) / Float(rows) - 0.02, .limewash, t, 0.003)
                }
            }
        }
        return true
    }

    /// A wall-mounted split air-conditioner (the game's own `exterior_aircon_unit` model) on a bracket with a drip
    /// tray. 0.9 x 0.5 m, sits at y = 0 on a bracket; y = 0 is its bottom edge. Not solid beyond the model.
    @discardableResult
    static func splitUnit(_ p: Placer) -> Bool {
        p.box(-0.35, 0.35, 0.0, 0.5, 0, 0.04, .steel, tint: dark, solid: false)
        p.beam(float3(-0.3, 0, 0.45), float3(-0.3, -0.25, 0.0), radius: 0.015, .steel, tint: tar)
        p.beam(float3(0.3, 0, 0.45), float3(0.3, -0.25, 0.0), radius: 0.015, .steel, tint: tar)
        p.prop("exterior_aircon_unit", 0, 0.25, y: 0.04, yaw: .pi, scale: 1.0)
        return true
    }

    /// A projecting blade sign: an iron bracket and a vertical panel perpendicular to the wall, with a pale logo block
    /// on both faces. Wall face at v = 0; y = 0 is the panel's bottom edge. 0.9 m out, 0.9 m wide of panel, `height`
    /// 0.5 to 1.5 m. Not solid.
    @discardableResult
    static func bladeSign(_ p: Placer, height: Float = 0.9, color: Int = 1) -> Bool {
        let h = max(0.5, min(height, 1.5))
        let f = fabric(color)
        p.beam(float3(0, h + 0.1, 0.0), float3(0, h + 0.1, 0.95), radius: 0.025, .steel, tint: tar)
        p.beam(float3(0, h + 0.1, 0.8), float3(0, h + 0.5, 0.0), radius: 0.015, .steel, tint: tar)
        p.box(-0.04, 0.04, 0.1, 0.95, 0, h, f.0, tint: f.1, solid: false)
        p.box(-0.055, -0.04, 0.2, 0.85, h * 0.2, h * 0.8, .limewash, solid: false)
        p.box(0.04, 0.055, 0.2, 0.85, h * 0.2, h * 0.8, .limewash, solid: false)
        return true
    }

    // MARK: - arrangements

    /// Where pieces go: a world spot (x, z) and a facing in quarter turns.
    private typealias At = (Float, Float, Int) -> Placer

    /// The flat roof as a scatter region, in world coordinates.
    private static func roofAt(_ roof: DecorRoof, _ ctx: DecorContext) -> At {
        let rec = roof.record
        let r = rec.inner.inset(0.7)
        return { x, z, t in
            let l = rec.local(float3(x, 0, z))
            return ctx.placer(roof, u: (l.x - r.a0) / max(r.width, 0.01), v: (l.y - r.b0) / max(r.depth, 0.01), turn: t)
        }
    }

    private static func pick(_ ctx: DecorContext, _ w: [Int]) -> Int {
        var t = ctx.rng.int(max(1, w.reduce(0, +)))
        for (i, x) in w.enumerated() {
            if t < x { return i }
            t -= x
        }
        return 0
    }

    private static func shuffled<T>(_ a: [T], _ ctx: DecorContext) -> [T] {
        var a = a
        if a.count > 1 { for i in stride(from: a.count - 1, to: 0, by: -1) { a.swapAt(i, ctx.rng.int(i + 1)) } }
        return a
    }

    /// A point on an edge of `b`, `t` (0...1) along it, with the quarter turn that faces into the region.
    private static func edge(_ b: WRect, _ s: Side, _ t: Float) -> (x: Float, z: Float, turn: Int) {
        switch s {
        case .north: return (b.x0 + (b.x1 - b.x0) * t, b.z0, 0)
        case .south: return (b.x0 + (b.x1 - b.x0) * t, b.z1, 2)
        case .west: return (b.x0, b.z0 + (b.z1 - b.z0) * t, 3)
        case .east: return (b.x1, b.z0 + (b.z1 - b.z0) * t, 1)
        }
    }

    private static func edgeLength(_ b: WRect, _ s: Side) -> Float { s == .north || s == .south ? b.x1 - b.x0 : b.z1 - b.z0 }
    private static func edgeDepth(_ b: WRect, _ s: Side) -> Float { s == .north || s == .south ? b.z1 - b.z0 : b.x1 - b.x0 }

    private static func forward(_ turn: Int) -> (Float, Float) { [(0, 1), (-1, 0), (0, -1), (1, 0)][((turn % 4) + 4) % 4] }

    private enum Kind: Int, CaseIterable {
        case acUnit, acBank, duct, vent, solar, skylight, generator, cabinet, tank, cooling, shed, mast, dish, chimney
    }

    private static let roofWeights: [Kind: Int] = [
        .acUnit: 24, .acBank: 9, .duct: 8, .vent: 8, .solar: 6, .skylight: 7, .generator: 4, .cabinet: 5, .tank: 4, .cooling: 3,
        .shed: 4, .mast: 4, .dish: 4, .chimney: 3,
    ]
    private static let groundWeights: [Kind: Int] = [.acUnit: 5, .acBank: 5, .generator: 4, .cabinet: 5, .vent: 2, .duct: 2, .dish: 1]

    private static func place(_ kind: Kind, _ p: Placer, _ ctx: DecorContext, w: Float, d: Float) -> Bool {
        let area = w * d
        switch kind {
        case .acUnit: return acUnit(p, size: [.small, .medium, .medium, .large][ctx.rng.int(4)])
        case .acBank: return acBank(p, count: 2 + ctx.rng.int(3))
        case .duct: return ductRun(p, length: 3 + Float(ctx.rng.int(4)), riser: ctx.rng.chance(0.35))
        case .vent: return ventStack(p, height: ctx.rng.range(1.3, 2.4))
        case .solar: return area >= 80 && solarArray(p.turned(-p.facing), cols: 3 + ctx.rng.int(3), rows: 1 + ctx.rng.int(2))
        case .skylight: return skylight(p, width: ctx.rng.chance(0.5) ? 2.0 : 3.0, depth: 1.6)
        case .generator: return generator(p)
        case .cabinet: return electricalCabinet(p, width: ctx.rng.chance(0.5) ? 1.1 : 1.6)
        case .tank: return min(w, d) >= 8 && waterTank(p)
        case .cooling: return area >= 120 && coolingTower(p)
        case .shed: return area >= 60 && utilityShed(p)
        case .mast: return antennaMast(p, height: ctx.rng.range(6, 12))
        case .dish: return satelliteDish(p, size: ctx.rng.range(0.9, 1.6))
        case .chimney: return chimney(p)
        }
    }

    /// Scatters mechanical pieces over a region: it walks 4.4 m cells in random order, and for about 55% of them (at most 36 pieces) tries
    /// up to four random spots (and kinds) inside the cell until one fits. Big pieces have limits (one tank, one cooling
    /// tower, one shed, two masts). The lanes and the 0.72 m reserve gap keep it walkable.
    private static func scatter(_ ctx: DecorContext, bounds: WRect, at: At, weights: [Kind: Int], amount: Float, cell: Float = 4.4,
                               avoid: [float2] = []) {
        let w = bounds.x1 - bounds.x0, d = bounds.z1 - bounds.z0
        guard w >= 2, d >= 2 else { return }
        let nx = max(1, Int(w / cell)), nz = max(1, Int(d / cell))
        let cw = w / Float(nx), cd = d / Float(nz)
        var cells: [(Int, Int)] = []
        for i in 0..<nx { for j in 0..<nz { cells.append((i, j)) } }
        cells = shuffled(cells, ctx)
        let count = min(cells.count, Int(36 * max(amount, 0.2)), max(1, Int((Float(cells.count) * 0.6 * amount).rounded())))
        let kinds = Kind.allCases
        let ws = kinds.map { weights[$0] ?? 0 }
        var used: [Kind: Int] = [:]
        let limits: [Kind: Int] = [.tank: 1, .cooling: 1, .shed: 1, .mast: 2, .dish: 2, .generator: 2, .chimney: 2]
        for (i, j) in cells.prefix(count) {
            for _ in 0..<4 {
                let k = kinds[pick(ctx, ws)]
                if let lim = limits[k], used[k, default: 0] >= lim { continue }
                let x = bounds.x0 + (Float(i) + ctx.rng.float()) * cw
                let z = bounds.z0 + (Float(j) + ctx.rng.float()) * cd
                if avoid.contains(where: { abs($0.x - x) < 5 && abs($0.y - z) < 5 }) { continue }
                if place(k, at(x, z, ctx.rng.int(4)), ctx, w: w, d: d) {
                    used[k, default: 0] += 1
                    break
                }
            }
        }
    }

    /// Keeps two crossing lanes (1.6 m wide) free of pieces so a roof can always be crossed.
    private static func claimLanes(_ bounds: WRect, _ area: RoomArea, y: Float, _ ctx: DecorContext) {
        let w = bounds.x1 - bounds.x0, d = bounds.z1 - bounds.z0
        guard w > 5, d > 5 else { return }
        let lx = bounds.x0 + w * ctx.rng.range(0.3, 0.7), lz = bounds.z0 + d * ctx.rng.range(0.3, 0.7)
        area.claim(WRect(bounds.x0, bounds.x1, lz - 0.8, lz + 0.8), y: y)
        if w > 9 && d > 9 { area.claim(WRect(lx - 0.8, lx + 0.8, bounds.z0, bounds.z1), y: y) }
    }

    /// Mechanical cover for a flat roof: air conditioners and banks, ducts, vents, skylights, cabinets, generators,
    /// and on bigger roofs a water tank, cooling tower, shed, antenna masts and dishes. Two lanes across the roof are
    /// kept free; everything else keeps 0.72 m of walking gap; the stairs hatch and loot stay clear (the roof's area
    /// refuses them). `amount` 0...1.5 scales how full the roof is. Typical result: chest-high boxes to crouch behind,
    /// a few tall ones, about 4 to 8 pieces per 100 m2 and 10 to 25 boxes per piece.
    static func roofCover(_ roof: DecorRoof, _ ctx: DecorContext, amount: Float = 1) {
        claimLanes(roof.area.bounds, roof.area, y: roof.y, ctx)
        scatter(ctx, bounds: roof.area.bounds, at: roofAt(roof, ctx), weights: roofWeights, amount: amount)
    }

    /// Mechanical clutter on the ground beside a building or in a yard: AC banks, generators, cabinets, vents, ducts.
    /// `center` and `radius` in world x/z; places only on the section's free ground (roads, buildings, trees, loot and
    /// other pieces are refused), so it works anywhere. About 1 piece per 17 m2 at `amount` 1.
    static func serviceCluster(_ ctx: DecorContext, at center: float2, radius: Float, amount: Float = 1) {
        let r = max(3, radius)
        let b = WRect(center.x - r, center.x + r, center.y - r, center.y + r)
        // Never in front of a door: the areas do not keep door fronts clear outdoors.
        var doors: [float2] = []
        for rec in ctx.buildings where rec.footprint.overlaps(b, margin: 6) { for d in rec.doors { doors.append(float2(d.x, d.z)) } }
        scatter(ctx, bounds: b, at: { x, z, t in ctx.outdoors(x, z, turn: t) }, weights: groundWeights, amount: amount, cell: 4.5, avoid: doors)
    }

    // MARK: lounge and garden

    private static func loungeImpl(_ ctx: DecorContext, bounds b: WRect, at: At) -> Bool {
        let w = b.x1 - b.x0, d = b.z1 - b.z0
        guard min(w, d) >= 5, max(w, d) >= 7 else { return false }
        var barP: Placer?
        var barSide: Side?
        var barLen: Float = 4.5
        outer: for s in shuffled(Side.allCases, ctx) {
            let len = edgeLength(b, s)
            guard edgeDepth(b, s) >= 7, len >= 5 else { continue }
            barLen = min(4.8, len * 0.7)
            for t: Float in [0.5, 0.3, 0.7, 0.18, 0.82] {
                let e = edge(b, s, t)
                let p = at(e.x, e.z, e.turn)
                if rooftopBar(p, length: barLen) {
                    barP = p
                    barSide = s
                    break outer
                }
            }
        }
        var placed = false
        if let bp = barP {
            placed = true
            for sg: Float in [-1, 1] { planterBox(bp.moved(sg * (barLen / 2 + 1.85), 0), length: 1.8, hedge: false) }
            for row in 0..<2 {
                for c: Float in [-3.0, 0, 3.0] where ctx.rng.chance(0.78) {
                    patioSet(bp.moved(c, 3.9 + Float(row) * 3.1), chairs: 2 + ctx.rng.int(3), umbrella: ctx.rng.chance(0.7), color: ctx.rng.int(7))
                }
            }
        }
        // More corners: a cabana, a fire pit, a sofa with loungers, a hot tub, string lights.
        for s in shuffled(Side.allCases, ctx) where s != barSide && ctx.rng.chance(0.8) {
            let t = ctx.rng.range(0.25, 0.75)
            let e = edge(b, s, t)
            let p = at(e.x, e.z, e.turn)
            switch ctx.rng.int(5) {
            case 0: placed = cabana(p, color: ctx.rng.int(7)) || placed
            case 1: placed = firePit(p) || placed
            case 2:
                if loungeSofa(p, seats: 3, color: ctx.rng.int(7)) {
                    placed = true
                    sunLounger(p.moved(-2.0, 2.0), color: ctx.rng.int(7))
                    sunLounger(p.moved(2.0, 2.0), color: ctx.rng.int(7))
                }
            case 3: placed = hotTub(p) || placed
            default: placed = stringLights(p.moved(0, 0.5), length: min(8, edgeLength(b, s) * 0.6)) || placed
            }
        }
        return placed
    }

    /// A rooftop bar and lounge: a bar against one parapet with stools and a shade roof, planters either side, patio
    /// sets with parasols in front, and on the other sides cabanas, fire pits, sofas with sun loungers, a hot tub or
    /// festoon lights. Needs about 7 x 7 m of free roof; places what fits. Returns whether anything was built.
    @discardableResult
    static func roofLounge(_ roof: DecorRoof, _ ctx: DecorContext) -> Bool {
        loungeImpl(ctx, bounds: roof.area.bounds, at: roofAt(roof, ctx))
    }

    private static func gardenImpl(_ ctx: DecorContext, bounds b: WRect, at: At) -> Bool {
        let w = b.x1 - b.x0, d = b.z1 - b.z0
        guard min(w, d) >= 4, max(w, d) >= 6 else { return false }
        var placed = false
        let sides = shuffled(Side.allCases, ctx)
        // A greenhouse on a big roof, a pergola on another side.
        if min(w, d) >= 8 {
            for s in sides {
                var ok = false
                for t: Float in [0.5, 0.3, 0.7] {
                    let e = edge(b, s, t)
                    if greenhouse(at(e.x, e.z, e.turn)) { ok = true; break }
                }
                if ok { placed = true; break }
            }
        }
        for s in sides.reversed() {
            var ok = false
            for t: Float in [0.5, 0.3, 0.7] {
                let e = edge(b, s, t)
                if pergola(at(e.x, e.z, e.turn), width: min(4.5, edgeLength(b, s) * 0.5), depth: 3) { ok = true; break }
            }
            if ok { placed = true; break }
        }
        // Planters and hedges along the edges.
        for s in sides {
            let len = edgeLength(b, s)
            let n = max(1, Int(len / 3.0))
            for k in 0..<n where ctx.rng.chance(0.55) {
                let e = edge(b, s, (Float(k) + 0.5) / Float(n))
                let p = at(e.x, e.z, e.turn)
                placed = planterBox(p, length: min(2.6, len / Float(n) - 0.8), hedge: ctx.rng.chance(0.4)) || placed
            }
        }
        // Raised beds in rows through the middle, and potted trees.
        let nb = max(2, min(8, Int(w * d / 40)))
        for _ in 0..<nb * 2 {
            let x = b.x0 + w * ctx.rng.range(0.15, 0.85), z = b.z0 + d * ctx.rng.range(0.15, 0.85)
            if raisedBed(at(x, z, ctx.rng.int(2) * 2), width: 2.4, depth: 1.2) { placed = true }
        }
        for _ in 0..<4 {
            let x = b.x0 + w * ctx.rng.range(0.1, 0.9), z = b.z0 + d * ctx.rng.range(0.1, 0.9)
            if potTree(at(x, z, ctx.rng.int(4))) { placed = true }
        }
        return placed
    }

    /// A roof garden: a glass greenhouse, a pergola, planters and clipped hedges along the parapet, raised vegetable
    /// beds and potted trees. Needs about 6 x 4 m of free roof. Hedges and beds are chest-high or waist-high cover.
    @discardableResult
    static func roofGarden(_ roof: DecorRoof, _ ctx: DecorContext) -> Bool {
        gardenImpl(ctx, bounds: roof.area.bounds, at: roofAt(roof, ctx))
    }

    /// Rows of solar arrays facing south (+z) across the roof: 4-module rows 5.2 m apart along x and 2.9 m along z,
    /// skipping spots the area refuses; at most 14 arrays. Returns how many it built.
    @discardableResult
    static func roofSolarField(_ roof: DecorRoof, _ ctx: DecorContext) -> Int {
        let b = roof.area.bounds
        let at = roofAt(roof, ctx)
        var n = 0
        var z = b.z0 + ctx.rng.range(0, 0.6)
        while z + 1.7 <= b.z1 {
            var x = b.x0 + 2.2
            while x + 2.2 <= b.x1 {
                if n < 14, ctx.rng.chance(0.88), solarArray(at(x, z, 0), cols: 4, rows: 1) { n += 1 }
                x += 5.2
            }
            z += 2.9
        }
        return n
    }

    /// One or two billboards at the roof edges, facing out (at the street). Needs an edge of 8 m or more. Returns the
    /// count built.
    @discardableResult
    static func roofBillboards(_ roof: DecorRoof, _ ctx: DecorContext, max count: Int = 1) -> Int {
        let b = roof.area.bounds
        let at = roofAt(roof, ctx)
        var n = 0
        for s in shuffled(Side.allCases, ctx) where n < count {
            let len = edgeLength(b, s)
            guard len >= 8 else { continue }
            let width = min(8, len - 2)
            for t: Float in [0.5, 0.3, 0.7] {
                let e = edge(b, s, t)
                let f = forward(e.turn)
                // Back inside the roof by the depth of the piece, facing out: the board's face points off the roof.
                if billboard(at(e.x + f.0 * 1.3, e.z + f.1 * 1.3, e.turn + 2), width: width, height: ctx.rng.range(2.4, 3.4), legs: 2.4, style: ctx.rng.int(4)) {
                    n += 1
                    break
                }
            }
        }
        return n
    }

    /// A helipad in the middle of a big roof (12 m or more each way). Returns whether it was built.
    @discardableResult
    static func roofHelipad(_ roof: DecorRoof, _ ctx: DecorContext) -> Bool {
        let b = roof.area.bounds
        guard b.x1 - b.x0 >= 12, b.z1 - b.z0 >= 12 else { return false }
        let s: Float = min(9, min(b.x1 - b.x0, b.z1 - b.z0) - 3)
        let c = b.center
        let at = roofAt(roof, ctx)
        for off: Float in [0, 3, -3] {
            if helipad(at(c.x + off, c.y - s / 2, 0), size: s) { return true }
        }
        return false
    }

    enum RoofFlavor { case auto, mechanical, lounge, garden, solar, billboard, helipad }

    /// One call to dress a roof: picks a main feature by the building's purpose (`.auto`) or takes the one you name,
    /// adds a billboard or flagpole where it suits, then fills the rest with `roofCover` (two lanes kept free).
    /// Offices get a helipad, masts and plant; shops and bars a lounge or billboard; apartments gardens, solar and
    /// lounges; warehouses solar fields; civic buildings flagpoles and light plant.
    static func dressRoof(_ roof: DecorRoof, _ ctx: DecorContext, flavor: RoofFlavor = .auto, amount: Float = 1) {
        var f = flavor
        let rec = roof.record
        let at = roofAt(roof, ctx)
        let b = roof.area.bounds
        let big = (b.x1 - b.x0) * (b.z1 - b.z0)
        if f == .auto {
            switch rec.purpose {
            case .office:
                if big > 200, rec.spec.floors >= 4, ctx.rng.chance(0.3) { f = .helipad } else if ctx.rng.chance(0.25) { f = .lounge } else if ctx.rng.chance(0.2) { f = .billboard } else { f = .mechanical }
            case .shop: f = ctx.rng.chance(0.5) ? .lounge : (ctx.rng.chance(0.5) ? .billboard : .mechanical)
            case .apartment: f = [RoofFlavor.garden, .solar, .lounge, .mechanical][ctx.rng.int(4)]
            case .house: f = ctx.rng.chance(0.5) ? .garden : .solar
            case .warehouse: f = ctx.rng.chance(0.6) ? .solar : (ctx.rng.chance(0.5) ? .billboard : .mechanical)
            case .civic: f = .mechanical
            }
        }
        switch f {
        case .lounge: roofLounge(roof, ctx)
        case .garden: roofGarden(roof, ctx)
        case .solar: roofSolarField(roof, ctx)
        case .billboard: roofBillboards(roof, ctx, max: big > 400 ? 2 : 1)
        case .helipad: roofHelipad(roof, ctx)
        case .mechanical, .auto: break
        }
        if rec.purpose == .civic || (rec.purpose == .office && ctx.rng.chance(0.3)) {
            for _ in 0..<3 {
                let s = Side.allCases[ctx.rng.int(4)]
                let e = edge(b, s, ctx.rng.range(0.15, 0.85))
                if flagPole(at(e.x, e.z, e.turn), height: ctx.rng.range(5, 8)) { break }
            }
        }
        roofCover(roof, ctx, amount: f == .mechanical || f == .auto ? amount : amount * 0.6)
    }

    // MARK: facades

    private static func facadeImpl(_ rec: BuildingRecord, _ ctx: DecorContext, amount: Float, at: At) {
        let s = rec.spec
        let style = s.facade.style
        let n = s.floors
        let fh = rec.fh
        let purpose = rec.purpose

        func point(_ side: Side, _ c: Float) -> (x: Float, z: Float, turn: Int) {
            switch side {
            case .north: return (c, s.z0, 2)
            case .south: return (c, s.z1, 0)
            case .west: return (s.x0, c, 1)
            case .east: return (s.x1, c, 3)
            }
        }
        func length(_ side: Side) -> Float { side == .north || side == .south ? s.x1 - s.x0 : s.z1 - s.z0 }
        func middle(_ side: Side) -> Float { side == .north || side == .south ? (s.x0 + s.x1) / 2 : (s.z0 + s.z1) / 2 }
        func levelY(_ p: Placer, _ k: Int) -> Float { rec.base + Float(k) * fh - p.origin.y }

        var taken: [Side: [ClosedRange<Float>]] = [:]
        func isFree(_ side: Side, _ c: Float, _ half: Float) -> Bool {
            !(taken[side] ?? []).contains { $0.lowerBound < c + half && $0.upperBound > c - half }
        }
        func take(_ side: Side, _ c: Float, _ half: Float) { taken[side, default: []].append((c - half)...(c + half)) }

        // Doors, in (side, along-wall coordinate).
        var doors: [(Side, Float)] = []
        for d in rec.doors {
            if abs(d.z - s.z0) < 0.35 { doors.append((.north, d.x)) } else if abs(d.z - s.z1) < 0.35 { doors.append((.south, d.x)) } else if abs(d.x - s.x0) < 0.35 { doors.append((.west, d.z)) } else if abs(d.x - s.x1) < 0.35 { doors.append((.east, d.z)) }
        }
        func nearDoor(_ side: Side, _ c: Float, _ clear: Float) -> Bool { doors.contains { $0.0 == side && abs($0.1 - c) < clear } }

        // 1. Canopy over each door; a blade sign beside shop doors.
        for (side, c) in doors {
            let canopyChance: Float = purpose == .shop ? 0.95 : (purpose == .office ? 0.5 : (purpose == .apartment ? 0.55 : 0.2))
            guard ctx.rng.chance(canopyChance * min(1, amount + 0.2)) else { continue }
            let e = point(side, c)
            let p = at(e.x, e.z, e.turn)
            let shop = purpose == .shop
            let h = max(2.5, rec.base - p.origin.y + 2.6)
            if awning(p, width: shop ? 3.4 : 2.4, depth: shop ? 1.7 : 1.3, height: h, color: ctx.rng.int(7), posts: false) { take(side, c, shop ? 1.7 : 1.2) }
            if shop {
                for off: Float in ctx.rng.chance(0.5) ? [2.9, -2.9] : [-2.9, 2.9] {
                    let c2 = c + off
                    if abs(c2 - middle(side)) < length(side) / 2 - 1, isFree(side, c2, 0.5) {
                        let q = point(side, c2)
                        if bladeSign(at(q.x, q.z, q.turn).moved(0, 0, y: levelY(p, 0) + 2.4), height: 0.9, color: ctx.rng.int(7)) { take(side, c2, 0.5) }
                        break
                    }
                }
            }
        }

        // 2. A fire escape up a wall without a door (apartments always, offices and shops sometimes).
        if n >= 3 && n <= 7 {
            let chance: Float = purpose == .apartment ? 0.7 : (purpose == .office || purpose == .shop ? 0.15 : 0)
            if ctx.rng.chance(chance * min(1, amount)) {
                let sides = shuffled(Side.allCases, ctx).filter { sd in length(sd) >= 6 && !doors.contains(where: { d in d.0 == sd }) }
                if let side = sides.max(by: { length($0) < length($1) }) {
                    let c = middle(side) + ctx.rng.range(-0.25, 0.25) * length(side)
                    let e = point(side, c)
                    let p = at(e.x, e.z, e.turn)
                    if fireEscape(p, floors: min(n - 1, 5), floorHeight: fh, firstRise: rec.base + fh - p.origin.y) { take(side, c, 1.9) }
                }
            }
        }

        // 3. Balconies on apartments and condos, and now and then on houses.
        let wantsBalconies = s.facade == .apartment || s.facade == .condo || (s.facade == .house && n >= 2 && ctx.rng.chance(0.4))
        if wantsBalconies && n >= 2 && style.sp > 0 {
            var budget = Int((5 * amount).rounded())
            for side in shuffled(Side.allCases, ctx) where budget > 0 {
                let len = length(side)
                guard len >= 6 else { continue }
                let centres = style.windowCentres(halfWidth: len / 2)
                guard !centres.isEmpty else { continue }
                var cols = centres
                if style.sp < 3.0 { cols = cols.enumerated().filter { ($0.offset + (ctx.rng.chance(0.5) ? 0 : 1)) % 2 == 0 }.map { $0.element } }
                for off in cols where budget > 0 && ctx.rng.chance(0.55) {
                    let c = middle(side) + off
                    let bw = min(2.4, max(1.6, style.sp * (style.sp < 3 ? 2 : 1) - 1.0))
                    guard isFree(side, c, bw / 2 + 0.1) else { continue }
                    var any = false
                    let e = point(side, c)
                    let base = at(e.x, e.z, e.turn)
                    for k in 1..<n where ctx.rng.chance(0.65) {
                        let p = base.moved(0, 0, y: levelY(base, k))
                        if balcony(p, width: bw, depth: 1.3, furnish: ctx.rng.int(3)) { any = true; budget -= 1 }
                        if budget <= 0 { break }
                    }
                    if any { take(side, c, bw / 2 + 0.1) }
                }
            }
        }

        // 4. A mural on a plain ground-floor wall of a warehouse or blank building.
        if s.facade == .warehouse || s.facade == .none, ctx.rng.chance(0.8 * min(1, amount)) {
            for side in shuffled(Side.allCases, ctx) {
                let len = length(side)
                guard len >= 9 else { continue }
                let c = middle(side) + ctx.rng.range(-0.2, 0.2) * len
                guard !nearDoor(side, c, 5), isFree(side, c, 3) else { continue }
                let e = point(side, c)
                let p = at(e.x, e.z, e.turn)
                // Only where there is open ground in front (so it is seen).
                guard p.fits(-3, 3, 1.05, 1.6) else { continue }
                if mural(p.moved(0, 0, y: rec.base - p.origin.y), width: 6, height: min(3.2, fh * 0.6), style: ctx.rng.int(3)) {
                    take(side, c, 3)
                    break
                }
            }
        }

        // 5. Split air-conditioners between windows on apartment and office walls.
        if (purpose == .apartment || purpose == .office) && style.sp - style.ww >= 0.9 && n >= 2 {
            var units = Int((4 * amount).rounded())
            for side in shuffled(Side.allCases, ctx) where units > 0 {
                let len = length(side)
                guard len >= 6 else { continue }
                let centres = style.windowCentres(halfWidth: len / 2)
                guard centres.count >= 2 else { continue }
                for i in 0..<(centres.count - 1) where units > 0 && ctx.rng.chance(0.3) {
                    let c = middle(side) + (centres[i] + centres[i + 1]) / 2
                    guard isFree(side, c, 0.6) else { continue }
                    let e = point(side, c)
                    let base = at(e.x, e.z, e.turn)
                    let k = 1 + ctx.rng.int(max(1, n - 1))
                    if k < n, splitUnit(base.moved(0, 0, y: levelY(base, k) + 1.0)) { units -= 1; take(side, c, 0.6) }
                }
            }
        }
    }

    /// Dresses the outsides of a building: an awning over each door (striped on shops) with a blade sign beside it, a
    /// fire escape up a blank wall of tall apartments, balconies lined up with the windows of apartments and condos,
    /// a mural on warehouse walls and split air-conditioners between windows. Everything is placed on the section's own
    /// free ground in front of the walls (`ctx.outdoors`), so pieces that do not fit are skipped. `amount` 0...1.5.
    /// Typical cost: 100 to 400 boxes and beams per building.
    static func dressFacade(_ record: BuildingRecord, _ ctx: DecorContext, amount: Float = 1) {
        facadeImpl(record, ctx, amount: amount, at: { x, z, t in ctx.outdoors(x, z, turn: t) })
    }

    // MARK: - showcase

    private static var countsOn = ProcessInfo.processInfo.environment["SLIPSTREAM_KIT_COUNTS"] != nil

    /// With SLIPSTREAM_KIT_COUNTS set: builds each piece once on a scratch slot and prints how many boxes, beams and props it took.
    private static func tally(_ g: DecorGallery) {
        let p = g.slot("tally", width: 60, depth: 100)
        var pieces: [(String, (Placer) -> Void)] = []
        pieces.append(("acUnit small", { acUnit($0, size: .small) }))
        pieces.append(("acUnit medium", { acUnit($0, size: .medium) }))
        pieces.append(("acUnit large", { acUnit($0, size: .large) }))
        pieces.append(("acBank 3", { acBank($0, count: 3) }))
        pieces.append(("acBank 6", { acBank($0, count: 6) }))
        pieces.append(("coolingTower", { coolingTower($0) }))
        pieces.append(("waterTank", { waterTank($0) }))
        pieces.append(("antennaMast 9", { antennaMast($0, height: 9) }))
        pieces.append(("satelliteDish", { satelliteDish($0) }))
        pieces.append(("solarArray 4x1", { solarArray($0, cols: 4, rows: 1) }))
        pieces.append(("solarArray 4x2", { solarArray($0, cols: 4, rows: 2) }))
        pieces.append(("skylight", { skylight($0) }))
        pieces.append(("utilityShed", { utilityShed($0) }))
        pieces.append(("ventStack", { ventStack($0) }))
        pieces.append(("chimney", { chimney($0) }))
        pieces.append(("ductRun 4", { ductRun($0, length: 4) }))
        pieces.append(("ductRun 4 riser", { ductRun($0, length: 4, riser: true) }))
        pieces.append(("generator", { generator($0) }))
        pieces.append(("electricalCabinet", { electricalCabinet($0) }))
        pieces.append(("helipad", { helipad($0) }))
        pieces.append(("barStool", { barStool($0) }))
        pieces.append(("rooftopBar 4.5", { rooftopBar($0) }))
        pieces.append(("patioSet 4 chairs", { patioSet($0) }))
        pieces.append(("loungeSofa 3", { loungeSofa($0) }))
        pieces.append(("sunLounger", { sunLounger($0) }))
        pieces.append(("firePit", { firePit($0) }))
        pieces.append(("planterBox 2.4", { planterBox($0) }))
        pieces.append(("planterBox hedge 3", { planterBox($0, length: 3, hedge: true) }))
        pieces.append(("potTree", { potTree($0) }))
        pieces.append(("raisedBed", { raisedBed($0) }))
        pieces.append(("pergola", { pergola($0) }))
        pieces.append(("cabana", { cabana($0) }))
        pieces.append(("greenhouse", { greenhouse($0) }))
        pieces.append(("stringLights 5", { stringLights($0) }))
        pieces.append(("hotTub", { hotTub($0) }))
        pieces.append(("flagPole", { flagPole($0) }))
        pieces.append(("billboard", { billboard($0) }))
        pieces.append(("awning", { awning($0) }))
        pieces.append(("awning posts", { awning($0, depth: 2.2, posts: true) }))
        pieces.append(("balcony bare", { balcony($0) }))
        pieces.append(("balcony plants", { balcony($0, furnish: 1) }))
        pieces.append(("fireEscape 3", { fireEscape($0, floors: 3) }))
        pieces.append(("fireEscape 5", { fireEscape($0, floors: 5) }))
        pieces.append(("mural", { mural($0) }))
        pieces.append(("splitUnit", { splitUnit($0) }))
        pieces.append(("bladeSign", { bladeSign($0) }))
        for (i, (name, f)) in pieces.enumerated() {
            let b0 = g.b.city.boxes.count, be0 = g.b.city.beams.count, pr0 = g.b.city.props.count
            f(p.moved(Float(i % 5) * 11 - 22, Float(i / 5) * 10 + 1))
            print("rooftop piece \(name): \(g.b.city.boxes.count - b0) boxes, \(g.b.city.beams.count - be0) beams, \(g.b.city.props.count - pr0) props")
        }
    }

    private static func show(_ g: DecorGallery, _ name: String, _ w: Float, _ d: Float, _ f: (Placer) -> Void) {
        let b0 = g.b.city.boxes.count, be0 = g.b.city.beams.count, pr0 = g.b.city.props.count
        let p = g.slot(name, width: w, depth: d)
        f(p)
        if countsOn {
            print("rooftop count \(name): \(g.b.city.boxes.count - b0) boxes, \(g.b.city.beams.count - be0) beams, \(g.b.city.props.count - pr0) props")
        }
    }

    /// A slot with a plaster wall along its back edge (the wall face at v = 0) with window marks, for wall pieces.
    /// A top view of what was built since `from`, in ASCII: '#' solid, '+' not solid, '.' empty, half-metre cells.
    private static func dump(_ g: DecorGallery, _ name: String, _ r: WRect, from: Int, y: Float) {
        let n = 2
        let cw = Int((r.x1 - r.x0) * Float(n)), ch = Int((r.z1 - r.z0) * Float(n))
        guard cw > 0, ch > 0, cw < 200 else { return }
        var grid = [[Character]](repeating: [Character](repeating: ".", count: cw), count: ch)
        for bx in g.b.city.boxes[from...] where bx.max.y > y + 0.05 && bx.min.y < y + 3.5 {
            let solid = bx.flags & CityBox.solid != 0
            let i0 = max(0, Int((bx.min.x - r.x0) * Float(n))), i1 = min(cw - 1, Int((bx.max.x - r.x0) * Float(n) - 0.01))
            let j0 = max(0, Int((bx.min.z - r.z0) * Float(n))), j1 = min(ch - 1, Int((bx.max.z - r.z0) * Float(n) - 0.01))
            guard i0 <= i1, j0 <= j1 else { continue }
            for j in j0...j1 { for i in i0...i1 where solid || grid[j][i] == "." { grid[j][i] = solid ? "#" : "+" } }
        }
        print("rooftop top view \(name) (x right, z down, 0.5 m cells):")
        for row in grid { print(String(row)) }
    }

    private static func showWall(_ g: DecorGallery, _ name: String, _ w: Float, _ d: Float, floors: Int = 4, _ f: (Placer, Float) -> Void) {
        let p = g.slot(name, width: w, depth: d)
        let s = DecorGallery.slots[DecorGallery.slots.count - 1]
        let x0 = s.center.x - w / 2, z0 = s.center.z - d / 2, y = DecorGallery.y
        let fh: Float = 3.2
        wallBackdrop(g, x0 - 2, x0 + w + 2, z0, y, floors: floors, fh: fh)
        let c0 = g.b.city.boxes.count, ce0 = g.b.city.beams.count, cp0 = g.b.city.props.count
        f(p, fh)
        if countsOn {
            print("rooftop count \(name): \(g.b.city.boxes.count - c0) boxes, \(g.b.city.beams.count - ce0) beams, \(g.b.city.props.count - cp0) props")
        }
    }

    private static func wallBackdrop(_ g: DecorGallery, _ x0: Float, _ x1: Float, _ z: Float, _ y: Float, floors: Int, fh: Float,
                                     facade: Facade = .apartment, doorAt: Float? = nil) {
        let b = g.b
        let top = Float(floors) * fh
        b.box(x0, x1, z - 0.5, z, y, y + top, .concrete, tint: CityTint.wall(1), flags: CityBox.solid)
        let st = facade.style
        let mid = (x0 + x1) / 2
        for k in 0..<floors {
            for c in st.windowCentres(halfWidth: (x1 - x0) / 2) {
                let wy = y + Float(k) * fh
                if k == 0, let d = doorAt, abs(mid + c - d) < 1.6 { continue }
                b.box(mid + c - st.ww / 2, mid + c + st.ww / 2, z, z + 0.03, wy + st.sill, min(wy + st.head, wy + fh - 0.3), .limewash, tint: 52, flags: CityBox.small)
            }
        }
        if let d = doorAt {
            b.box(d - 0.8, d + 0.8, z, z + 0.03, y, y + 2.5, .steel, tint: CityTint.tar, flags: CityBox.small)
        }
    }

    private static func showRoof(_ g: DecorGallery, _ name: String, _ w: Float, _ d: Float, floors: Int = 4, facade: Facade = .apartment,
                                 _ f: (DecorRoof, DecorContext) -> Void) {
        let b0 = g.b.city.boxes.count, be0 = g.b.city.beams.count, pr0 = g.b.city.props.count
        _ = g.slot(name, width: w, depth: d)
        let s = DecorGallery.slots[DecorGallery.slots.count - 1]
        let x0 = s.center.x - w / 2, z0 = s.center.z - d / 2, y = DecorGallery.y
        let fl = CityBox.solid | CityBox.small
        g.b.box(x0, x0 + w, z0, z0 + d, y, y + 0.02, .cinder, tint: tar, flags: CityBox.small)
        g.b.box(x0 - 0.3, x0 + w + 0.3, z0 - 0.3, z0, y, y + 1.0, .concrete, tint: light, flags: fl)
        g.b.box(x0 - 0.3, x0, z0, z0 + d, y, y + 1.0, .concrete, tint: light, flags: fl)
        g.b.box(x0 + w, x0 + w + 0.3, z0, z0 + d, y, y + 1.0, .concrete, tint: light, flags: fl)
        var spec = BuildingSpec(x0: x0 - 0.3, x1: x0 + w + 0.3, z0: z0 - 0.3, z1: z0 + d + 0.3)
        spec.floors = floors
        spec.facade = facade
        let alongX = w >= d
        let inner = alongX ? DRect(x0, x0 + w, z0, z0 + d) : DRect(z0, z0 + d, x0, x0 + w)
        // The stairs hatch in a corner, kept clear like a real one.
        let hatch = alongX ? DRect(x0 + 0.2, x0 + 2.0, z0 + 0.2, z0 + 2.6) : DRect(z0 + 0.2, z0 + 2.6, x0 + 0.2, x0 + 2.0)
        let rec = BuildingRecord(id: -1, spec: spec, base: y, fh: 3.2, alongX: alongX, inner: inner, roofY: y + 0.02,
                                 roofKeepClear: [DRect(hatch.a0 - 0.6, hatch.a1 + 0.6, hatch.b0 - 0.8, hatch.b1 + 0.8)], stairZone: hatch,
                                 doors: [])
        let hw = rec.worldRect(hatch)
        g.b.box(hw.x0, hw.x1, hw.z0, hw.z1, y, y + 2.5, .cinder, tint: light, flags: fl)
        g.b.box(hw.x0 - 0.05, hw.x1 + 0.05, hw.z0 - 0.05, hw.z1 + 0.05, y + 2.5, y + 2.6, .concrete, tint: dark, flags: fl)
        guard let roof = DecorRoof(record: rec) else { return }
        let boxStart = g.b.city.boxes.count
        f(roof, g.context)
        if countsOn {
            dump(g, name, WRect(x0, x0 + w, z0, z0 + d), from: boxStart, y: y)
            print("rooftop count \(name): \(g.b.city.boxes.count - b0) boxes, \(g.b.city.beams.count - be0) beams, \(g.b.city.props.count - pr0) props")
        }
    }

    static func showcase(_ g: DecorGallery) {
        if countsOn { tally(g) }
        // Mechanical.
        show(g, "ac_unit_small_medium_large", 9, 3) { p in
            acUnit(p.moved(-3.2, 0), size: .small)
            acUnit(p.moved(0, 0), size: .medium)
            acUnit(p.moved(3.2, 0), size: .large)
        }
        show(g, "ac_bank", 8, 3) { acBank($0, count: 4) }
        show(g, "cooling_tower", 5, 4) { coolingTower($0) }
        show(g, "water_tank", 6, 5) { waterTank($0) }
        show(g, "antenna_mast", 5, 3) { antennaMast($0, height: 9) }
        show(g, "satellite_dish", 4, 3) { satelliteDish($0) }
        show(g, "solar_array", 8, 8) { solarArray($0, cols: 5, rows: 2) }
        show(g, "skylight", 6, 3) { p in
            skylight(p.moved(-1.6, 0))
            skylight(p.moved(1.8, 0), width: 3, depth: 1.6)
        }
        show(g, "utility_shed", 5, 4) { utilityShed($0) }
        show(g, "vent_stack_chimney", 6, 3) { p in
            ventStack(p.moved(-1.8, 0))
            chimney(p.moved(1.5, 0))
        }
        show(g, "duct_run", 4, 7) { p in
            ductRun(p.moved(-1.0, 0), length: 4, riser: false)
            ductRun(p.moved(1.2, 0), length: 4, riser: true)
        }
        show(g, "generator_cabinet", 7, 3) { p in
            generator(p.moved(-1.8, 0))
            electricalCabinet(p.moved(1.8, 0))
        }
        show(g, "helipad", 12, 11) { helipad($0, size: 10) }
        // Bars, lounges, gardens.
        show(g, "rooftop_bar", 8, 5) { rooftopBar($0) }
        show(g, "patio_set", 7, 4) { p in
            patioSet(p.moved(-2.2, 0), chairs: 4, umbrella: true, color: 0)
            patioSet(p.moved(2.2, 0), chairs: 2, umbrella: false)
        }
        show(g, "lounge_sofa_sun_lounger", 8, 4) { p in
            loungeSofa(p.moved(-2, 0), seats: 3, color: 1)
            sunLounger(p.moved(1.2, 0), color: 4)
            sunLounger(p.moved(2.4, 0), color: 5)
        }
        show(g, "fire_pit", 6, 5) { firePit($0) }
        show(g, "planter_hedge", 8, 3) { p in
            planterBox(p.moved(-2.2, 0), length: 2.4)
            planterBox(p.moved(1.6, 0), length: 3.0, hedge: true)
        }
        show(g, "pot_tree_raised_bed", 7, 3) { p in
            potTree(p.moved(-2, 0))
            raisedBed(p.moved(1.5, 0))
        }
        show(g, "pergola", 6, 5) { pergola($0) }
        show(g, "cabana", 5, 5) { cabana($0) }
        show(g, "greenhouse", 6, 5) { greenhouse($0) }
        show(g, "string_lights", 8, 3) { stringLights($0, length: 7) }
        show(g, "hot_tub", 4, 4) { hotTub($0) }
        show(g, "flag_pole", 4, 3) { flagPole($0) }
        show(g, "billboard", 9, 5) { p in
            billboard(p, width: 7, height: 3, style: 0)
        }
        show(g, "billboard_styles", 22, 5) { p in
            billboard(p.moved(-9, 0), width: 5, height: 2.6, style: 1)
            billboard(p.moved(-1, 0), width: 5, height: 2.6, style: 2)
            billboard(p.moved(7, 0), width: 5, height: 2.6, style: 3)
        }
        // Wall pieces on a backdrop wall.
        showWall(g, "awning_balcony", 14, 6, floors: 3) { p, fh in
            awning(p.moved(-4.5, 0), width: 3.4, depth: 1.7, color: 0)
            awning(p.moved(-0.5, 0), width: 2.4, depth: 1.3, color: 1)
            awning(p.moved(3.0, 0), width: 3.4, depth: 2.2, color: 4, posts: true)
            balcony(p.moved(-4.5, 0, y: fh), width: 2.4, furnish: 1)
            balcony(p.moved(-0.5, 0, y: fh * 2), width: 2.4, furnish: 2)
            balcony(p.moved(4.5, 0, y: fh), width: 2.4, furnish: 0)
        }
        showWall(g, "balcony_close", 6, 4, floors: 2) { p, fh in
            balcony(p.moved(-1.4, 0, y: fh), width: 2.4, furnish: 1)
            balcony(p.moved(1.4, 0, y: fh), width: 2.4, furnish: 2)
        }
        showWall(g, "awning_close", 7, 5, floors: 1) { p, fh in
            awning(p.moved(0, 0), width: 3.4, depth: 2.2, color: 1, posts: true)
        }
        showWall(g, "fire_escape", 10, 6, floors: 4) { p, fh in
            fireEscape(p, floors: 3, floorHeight: fh)
        }
        showWall(g, "split_blade_close", 5, 3, floors: 2) { p, fh in
            splitUnit(p.moved(-1.0, 0, y: 1.2))
            bladeSign(p.moved(1.2, 0, y: 1.4), height: 0.9, color: 3)
        }
        showWall(g, "mural_split_blade", 20, 5, floors: 2) { p, fh in
            mural(p.moved(-6.5, 0), width: 6, height: 3, style: 0)
            mural(p.moved(0, 0), width: 6, height: 3, style: 1)
            mural(p.moved(6.5, 0), width: 6, height: 3, style: 2)
            splitUnit(p.moved(-3.2, 0, y: 4.2))
            bladeSign(p.moved(3.2, 0, y: 3.0), height: 0.9, color: 3)
        }
        // Arrangements.
        showRoof(g, "roof_cover", 22, 16) { roof, ctx in roofCover(roof, ctx) }
        showRoof(g, "roof_cover_small", 11, 9) { roof, ctx in roofCover(roof, ctx) }
        showRoof(g, "roof_lounge", 20, 16) { roof, ctx in roofLounge(roof, ctx) }
        showRoof(g, "roof_garden", 20, 16) { roof, ctx in roofGarden(roof, ctx) }
        showRoof(g, "roof_solar_field", 24, 12) { roof, ctx in roofSolarField(roof, ctx) }
        showRoof(g, "roof_billboards_helipad", 24, 20) { roof, ctx in
            roofBillboards(roof, ctx, max: 2)
            roofHelipad(roof, ctx)
            roofCover(roof, ctx, amount: 0.5)
        }
        showRoof(g, "dress_roof_apartment", 24, 18) { roof, ctx in dressRoof(roof, ctx) }
        showRoof(g, "dress_roof_office", 26, 20, floors: 8, facade: .office) { roof, ctx in dressRoof(roof, ctx) }
        showRoof(g, "dress_roof_shop", 20, 14, floors: 2, facade: .shop) { roof, ctx in dressRoof(roof, ctx) }
        showRoof(g, "dress_roof_warehouse", 30, 20, floors: 1, facade: .warehouse) { roof, ctx in dressRoof(roof, ctx) }
        showRoof(g, "dress_roof_small", 8, 7, floors: 2, facade: .house) { roof, ctx in dressRoof(roof, ctx) }
        showRoof(g, "dress_roof_skinny", 30, 5, floors: 3, facade: .shop) { roof, ctx in dressRoof(roof, ctx) }
        showRoof(g, "dress_roof_civic", 22, 16, floors: 3, facade: .stone) { roof, ctx in dressRoof(roof, ctx) }
        facadeScene(g, "dress_facade_shop", 22, 7, facade: .shop, floors: 2, doorInFront: true)
        facadeScene(g, "dress_facade_apartment", 22, 8, facade: .apartment, floors: 5, doorInFront: false, amount: 1.2)
        facadeScene(g, "dress_facade_warehouse", 24, 7, facade: .warehouse, floors: 1, doorInFront: false)
        showGround(g, "service_cluster", 20, 14)
    }

    /// `dressFacade` on a fake building behind the slot's back edge (its front wall is the slot's back edge), with the
    /// door on the front wall (`doorInFront`) or round the back.
    private static func facadeScene(_ g: DecorGallery, _ name: String, _ w: Float, _ d: Float, facade: Facade, floors: Int, doorInFront: Bool,
                                    amount: Float = 1) {
        let b0 = g.b.city.boxes.count, be0 = g.b.city.beams.count, pr0 = g.b.city.props.count
        _ = g.slot(name, width: w, depth: d)
        let s = DecorGallery.slots[DecorGallery.slots.count - 1]
        let x0 = s.center.x - w / 2, z0 = s.center.z - d / 2, y = DecorGallery.y
        var spec = BuildingSpec(x0: x0, x1: x0 + w, z0: z0 - 10, z1: z0)
        spec.floors = floors
        spec.facade = facade
        let fh = facade.style.fh
        let doorX = x0 + w * 0.3
        let door = doorInFront ? float3(doorX, y, z0) : float3(doorX, y, z0 - 10)
        let rec = BuildingRecord(id: -1, spec: spec, base: y, fh: fh, alongX: true, inner: DRect(x0 + 0.3, x0 + w - 0.3, z0 - 9.7, z0 - 0.3),
                                 roofY: y + Float(floors) * fh, roofKeepClear: [], stairZone: nil, doors: [door])
        wallBackdrop(g, x0, x0 + w, z0, y, floors: floors, fh: fh, facade: facade, doorAt: doorInFront ? doorX : nil)
        let ctx = g.context
        let area = RoomArea(bounds: WRect(x0, x0 + w, z0, z0 + d), keep: [])
        facadeImpl(rec, ctx, amount: amount, at: { x, z, t in Placer(g.b, origin: float3(x, y, z), facing: t, area: area, interior: false, ctx: ctx) })
        if countsOn {
            print("rooftop count \(name): \(g.b.city.boxes.count - b0) boxes, \(g.b.city.beams.count - be0) beams, \(g.b.city.props.count - pr0) props")
        }
    }

    /// `serviceCluster` on a bare patch of the gallery's ground.
    private static func showGround(_ g: DecorGallery, _ name: String, _ w: Float, _ d: Float) {
        let b0 = g.b.city.boxes.count, be0 = g.b.city.beams.count, pr0 = g.b.city.props.count
        _ = g.slot(name, width: w, depth: d)
        let s = DecorGallery.slots[DecorGallery.slots.count - 1]
        let y = DecorGallery.y
        let bounds = WRect(s.center.x - w / 2, s.center.x + w / 2, s.center.z - d / 2, s.center.z + d / 2)
        let ctx = g.context
        let area = RoomArea(bounds: bounds, keep: [])
        scatter(ctx, bounds: bounds, at: { x, z, t in Placer(g.b, origin: float3(x, y, z), facing: t, area: area, interior: false, ctx: ctx) },
                weights: groundWeights, amount: 1, cell: 4.5)
        if countsOn {
            print("rooftop count \(name): \(g.b.city.boxes.count - b0) boxes, \(g.b.city.beams.count - be0) beams, \(g.b.city.props.count - pr0) props")
        }
    }
}
