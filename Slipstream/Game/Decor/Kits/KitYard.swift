import Foundation
import simd

/// Kit: yard. Yards: fences and gates, sheds, porches, patio sets, grills, trampolines, swing sets, pools, garden beds, carports, mailboxes.
/// Catalog page: `Docs/decor/kit-yard.md`.
///
/// Everything here is outdoors (boxes are `solid | small`). Pieces face +v with their back at v = 0 and are centred on
/// u = 0; fences are `length` wide (u) and 0.11 m thick (v). Pieces whose names say "fence" reserve with no walking gap
/// so that runs of them can sit end to end; everything else keeps the usual 0.45 m gap round it.
///
/// Arrangements work on a `Site`: a way to get a placer at (x, z, turn). `ctx.outdoors` is the real one; the gallery
/// uses a slot's placer. The public arrangement functions all take a `DecorContext`.
enum KitYard: DecorKit {
    static let name = "yard"

    enum FenceStyle: Int, CaseIterable { case picket, privacy, vinyl, chainLink, ranch }
    enum Theme: Int, CaseIterable { case cookout, kids, garden, pool, relax, workshop }

    // MARK: shared bits

    /// Footings go this far under the ground so a slope never shows a gap.
    static let dig: Float = -0.25
    /// Pool water: white tinted light blue.
    static let aqua = CityTint.siding(2)
    static let paint: [UInt8] = [CityTint.siding(0), CityTint.siding(3), CityTint.siding(2), CityTint.siding(9), CityTint.siding(1), CityTint.siding(4)]

    private static func hash(_ p: Placer, _ k: Int = 0) -> Int {
        let a = Int(abs(p.origin.x) * 7.31 + abs(p.origin.z) * 3.17)
        return abs((a &* 2654435761 &+ k &* 40503) >> 3)
    }

    private static func cyl(_ p: Placer, _ cu: Float, _ cv: Float, _ r: Float, _ y0: Float, _ y1: Float, _ mat: CityMat, tint: UInt8 = 0, solid: Bool = true,
                            shape: CityShape = .cylinder) {
        p.box(cu - r, cu + r, cv - r, cv + r, y0, y1, mat, tint: tint, solid: solid, shape: shape)
    }

    /// A post, centred at (u, v).
    private static func post(_ p: Placer, _ u: Float, _ v: Float, w: Float, top: Float, _ mat: CityMat = .wood, tint: UInt8 = 0, solid: Bool = true) {
        p.box(u - w * 0.5, u + w * 0.5, v - w * 0.5, v + w * 0.5, dig, top, mat, tint: tint, solid: solid)
    }

    /// A railing run on one axis: top and bottom rails (solid) and balusters (for show).
    private static func railing(_ p: Placer, u0: Float, v0: Float, u1: Float, v1: Float, y: Float, height: Float = 0.92, mat: CityMat = .linen, tint: UInt8 = 0) {
        let alongU = abs(u1 - u0) >= abs(v1 - v0)
        let lo = alongU ? Swift.min(u0, u1) : Swift.min(v0, v1)
        let hi = alongU ? Swift.max(u0, u1) : Swift.max(v0, v1)
        guard hi - lo > 0.1 else { return }
        let c = alongU ? (v0 + v1) * 0.5 : (u0 + u1) * 0.5
        let t: Float = 0.03
        func part(_ a: Float, _ b: Float, _ y0: Float, _ y1: Float, _ w: Float, solid: Bool) {
            if alongU { p.box(a, b, c - w, c + w, y + y0, y + y1, mat, tint: tint, solid: solid) } else { p.box(c - w, c + w, a, b, y + y0, y + y1, mat, tint: tint, solid: solid) }
        }
        part(lo, hi, height - 0.05, height, t * 1.5, solid: true)
        part(lo, hi, 0.1, 0.16, t, solid: true)
        let n = Swift.max(1, Int((hi - lo) / 0.45))
        let step = (hi - lo) / Float(n)
        for i in 0..<n {
            let m = lo + (Float(i) + 0.5) * step
            part(m - 0.015, m + 0.015, 0.16, height - 0.05, 0.015, solid: false)
        }
    }

    // MARK: fences and gates

    /// A privacy fence panel: boards between two posts, a cap on top (`mat: .linen` for a white vinyl one). Tall cover that blocks sight.
    @discardableResult
    static func privacyFence(_ p: Placer, length: Float = 3, height: Float = 1.8, tint: UInt8 = CityTint.lightConcrete, mat: CityMat = .wood) -> Bool {
        let h = length * 0.5
        guard p.reserve(-h, h, 0, 0.11, gap: 0) else { return false }
        // (Panels of about three metres, each with its posts.)
        let panels = max(1, Int((length / 3).rounded())), each = length / Float(panels)
        let look = mat != .wood ? [] : (0..<panels).map {
            Dressing("dr_fence", -h + each * (Float($0) + 0.5), scale: float3(each / 3, height / 1.8, 1))
        }
        p.dressed(look) {
            p.box(-h + 0.01, h - 0.01, 0.025, 0.085, -0.15, height, mat, tint: tint)
            p.box(-h, -h + 0.12, 0, 0.11, dig, height + 0.12, mat, tint: tint)
            p.box(h - 0.12, h, 0, 0.11, dig, height + 0.12, mat, tint: tint)
            p.box(-h + 0.12, h - 0.12, -0.01, 0.12, height, height + 0.06, mat, tint: tint)
        }
        return true
    }

    /// A white picket fence panel: rails and posts block movement, the pickets are for show. Knee-high to hip-high.
    @discardableResult
    static func picketFence(_ p: Placer, length: Float = 3, tint: UInt8 = 0) -> Bool {
        let h = length * 0.5
        guard p.reserve(-h, h, 0, 0.11, gap: 0) else { return false }
        let panels = max(1, Int((length / 3).rounded())), each = length / Float(panels)
        let look = (0..<panels).map { Dressing("dr_picket", -h + each * (Float($0) + 0.5), scale: float3(each / 3, 1, 1)) }
        p.dressed(look) {
            p.box(-h, -h + 0.1, 0, 0.11, dig, 1.2, .linen, tint: tint)
            p.box(h - 0.1, h, 0, 0.11, dig, 1.2, .linen, tint: tint)
            p.box(-h + 0.1, h - 0.1, 0.02, 0.06, 0.8, 0.88, .linen, tint: tint)
            p.box(-h + 0.1, h - 0.1, 0.02, 0.06, 0.18, 0.26, .linen, tint: tint)
            let n = Swift.max(2, Int((length - 0.3) / 0.4))
            let step = (length - 0.4) / Float(n)
            for i in 0..<n {
                let m = -h + 0.2 + (Float(i) + 0.5) * step
                p.box(m - 0.09, m + 0.09, 0.06, 0.09, -0.05, 1.02, .linen, tint: tint, solid: false)
            }
        }
        return true
    }

    /// A chain-link fence panel: posts, thin rails that stop people, and mesh drawn as diagonals. 1.8 m, see-through.
    @discardableResult
    static func chainLinkFence(_ p: Placer, length: Float = 3, height: Float = 1.8) -> Bool {
        let h = length * 0.5
        guard p.reserve(-h, h, 0, 0.11, gap: 0) else { return false }
        if PropCatalog.has("chainlink_panel") && PropCatalog.has("chainlink_post") {
            // Scanned chain-link: posts and mesh panels between them, a panel per 2 m or so. It collides as the box
            // fence did (posts and rails; bullets pass the mesh).
            let panels = Swift.max(1, Int((length / 2.0).rounded()))
            let pw = (length - 0.16) / Float(panels)
            for i in 0...panels {
                let u = -h + 0.08 + Float(i) * pw
                p.model("chainlink_post", u - 0.075, u + 0.075, -0.02, 0.13, y: dig, height: height + 0.1 - dig, stretch: true, solid: false)
            }
            for i in 0..<panels {
                let a = -h + 0.08 + Float(i) * pw
                p.model("chainlink_panel", a + 0.06, a + pw - 0.06, 0.03, 0.08, height: height, stretch: true, solid: false)
            }
            let hide = CityBox.solid | CityBox.hidden
            p.box(-h, -h + 0.08, 0.015, 0.095, dig, height + 0.05, .steel, flags: hide)
            p.box(h - 0.08, h, 0.015, 0.095, dig, height + 0.05, .steel, flags: hide)
            p.box(-h + 0.08, h - 0.08, 0.035, 0.075, height - 0.06, height, .steel, flags: hide)
            for y: Float in [0.0, 0.6, 1.2] { p.box(-h + 0.08, h - 0.08, 0.045, 0.065, y, y + 0.03, .steel, flags: hide) }
            return true
        }
        p.box(-h, -h + 0.08, 0.015, 0.095, dig, height + 0.05, .steel)
        p.box(h - 0.08, h, 0.015, 0.095, dig, height + 0.05, .steel)
        p.box(-h + 0.08, h - 0.08, 0.035, 0.075, height - 0.06, height, .steel)
        for y: Float in [0.0, 0.6, 1.2] { p.box(-h + 0.08, h - 0.08, 0.045, 0.065, y, y + 0.03, .steel, tint: CityTint.lightConcrete) }
        let bays = Swift.max(1, Int(length / 2.5))
        let bw = (length - 0.16) / Float(bays)
        for i in 0..<bays {
            let a = -h + 0.08 + Float(i) * bw, b = a + bw
            p.beam(float3(a, 0.05, 0.055), float3(b, height - 0.08, 0.055), radius: 0.008, .steel, tint: CityTint.lightConcrete)
            p.beam(float3(a, height - 0.08, 0.055), float3(b, 0.05, 0.055), radius: 0.008, .steel, tint: CityTint.lightConcrete)
        }
        return true
    }

    /// A split-rail ranch fence panel: cedar posts and three rails. Waist high, nothing to hide behind.
    @discardableResult
    static func ranchFence(_ p: Placer, length: Float = 3) -> Bool {
        let h = length * 0.5
        guard p.reserve(-h, h, 0, 0.14, gap: 0) else { return false }
        p.box(-h, -h + 0.14, 0, 0.14, dig, 1.25, .wood, tint: CityTint.wall(10))
        p.box(h - 0.14, h, 0, 0.14, dig, 1.25, .wood, tint: CityTint.wall(10))
        for y: Float in [0.3, 0.68, 1.06] { p.box(-h + 0.14, h - 0.14, 0.03, 0.11, y, y + 0.09, .wood) }
        return true
    }

    /// A gate for a fence line, `width` wide in all (posts included). Open: the leaf swung back into the yard along +v, so
    /// people walk through; closed: shut across the gap (a wall). Footprint u +-width/2, v 0...0.11 (open: 0...width - 0.2).
    @discardableResult
    static func gate(_ p: Placer, width: Float = 1.4, style: FenceStyle = .picket, open: Bool = true) -> Bool {
        let h = width * 0.5
        let reach: Float = open ? width - 0.2 : 0.11
        guard p.reserve(-h, h, 0, reach, gap: 0) else { return false }
        let mat: CityMat, tint: UInt8, top: Float
        switch style {
        case .picket: (mat, tint, top) = (.linen, 0, 1.2)
        case .privacy: (mat, tint, top) = (.wood, CityTint.lightConcrete, 1.95)
        case .vinyl: (mat, tint, top) = (.linen, CityTint.lightConcrete, 1.95)
        case .chainLink: (mat, tint, top) = (.steel, 0, 1.9)
        case .ranch: (mat, tint, top) = (.wood, CityTint.wall(10), 1.35)
        }
        let pw: Float = style == .chainLink ? 0.08 : 0.12
        p.box(-h, -h + pw, 0.0, 0.11, dig, top + 0.1, mat, tint: tint)
        p.box(h - pw, h, 0.0, 0.11, dig, top + 0.1, mat, tint: tint)
        // The leaf: s along its length from the hinge post, t across its thickness, y up.
        let o = width - 2 * pw - 0.04
        let lh = top - 0.15
        let leafMat: CityMat = mat
        func leaf(_ s0: Float, _ s1: Float, _ y0: Float, _ y1: Float, _ t0: Float, _ t1: Float, solid: Bool = true, _ m: CityMat? = nil, _ tn: UInt8? = nil) {
            if open {
                p.box(-h + pw + 0.02 + t0, -h + pw + 0.02 + t1, 0.13 + s0, 0.13 + s1, y0, y1, m ?? leafMat, tint: tn ?? tint, solid: solid)
            } else {
                p.box(-h + pw + 0.02 + s0, -h + pw + 0.02 + s1, 0.03 + t0, 0.03 + t1, y0, y1, m ?? leafMat, tint: tn ?? tint, solid: solid)
            }
        }
        switch style {
        case .privacy, .vinyl:
            leaf(0, o, 0.1, lh, 0.0, 0.05)
        case .picket:
            leaf(0, o, 0.75, 0.83, 0.0, 0.04)
            leaf(0, o, 0.2, 0.28, 0.0, 0.04)
            let n = Swift.max(2, Int(o / 0.3))
            for i in 0..<n {
                let m = (Float(i) + 0.5) * o / Float(n)
                leaf(m - 0.07, m + 0.07, 0.1, 1.0, 0.04, 0.07, solid: false)
            }
        case .chainLink:
            leaf(0, o, 0.0, 0.04, 0.0, 0.04)
            leaf(0, o, lh - 0.04, lh, 0.0, 0.04)
            leaf(0, 0.04, 0.0, lh, 0.0, 0.04)
            leaf(o - 0.04, o, 0.0, lh, 0.0, 0.04)
            leaf(0, o, 0.6, 0.63, 0.0, 0.03)
            leaf(0, o, 1.2, 1.23, 0.0, 0.03)
        case .ranch:
            for y: Float in [0.3, 0.68, 1.06] { leaf(0, o, y, y + 0.09, 0.0, 0.07) }
        }
        return true
    }

    /// An estate gate: two brick pillars with stone caps and two iron leaves swung open. Pillars 2.2 m, good cover. Footprint
    /// u +-width/2, v 0...2.0.
    @discardableResult
    static func estateGate(_ p: Placer, width: Float = 4.6, tint: UInt8 = 0) -> Bool {
        let h = width * 0.5
        guard p.reserve(-h, h, 0, 2.0, gap: 0.2) else { return false }
        for s: Float in [-1, 1] {
            let c = s * (h - 0.28)
            p.box(c - 0.28, c + 0.28, 0, 0.56, dig, 2.2, .brick, tint: tint)
            p.box(c - 0.34, c + 0.34, -0.06, 0.62, 2.2, 2.3, .sandstone, tint: CityTint.limestone)
            p.box(c - 0.24, c + 0.24, 0.04, 0.52, 2.3, 2.62, .sandstone, tint: CityTint.limestone, shape: .pyramid)
            // The leaf, hinged at the pillar and swung inward: along v, 1.7 m.
            let lu = s * (h - 0.62)
            p.box(lu - 0.025, lu + 0.025, 0.3, 1.9, 0.18, 0.24, .iron, tint: CityTint.tar)
            p.box(lu - 0.025, lu + 0.025, 0.3, 1.9, 1.6, 1.66, .iron, tint: CityTint.tar)
            p.box(lu - 0.025, lu + 0.025, 0.3, 0.36, 0.18, 1.66, .iron, tint: CityTint.tar)
            p.box(lu - 0.025, lu + 0.025, 1.84, 1.9, 0.18, 1.66, .iron, tint: CityTint.tar)
            for k in 1..<8 {
                let v = 0.3 + 1.6 * Float(k) / 8
                p.beam(float3(lu, 0.24, v), float3(lu, 1.6, v), radius: 0.012, .iron, tint: CityTint.tar)
            }
        }
        return true
    }

    // MARK: house and lot fixtures

    /// A kerbside mailbox on a post (or, `brick`, on a brick pedestal) with its flag up. Footprint 0.5 x 0.6, 1.25 m.
    @discardableResult
    static func mailbox(_ p: Placer, brick: Bool = false, tint: UInt8 = CityTint.siding(2)) -> Bool {
        guard p.reserve(-0.25, 0.25, 0, 0.6, gap: 0.3) else { return false }
        p.dressed(Dressing(brick ? "dr_mailbox_brick" : "dr_mailbox_post", paint: p.pick(DressPaint.mailboxes))) {
            if brick {
                p.box(-0.22, 0.22, 0.05, 0.49, dig, 0.95, .brick)
                p.box(-0.28, 0.28, -0.01, 0.55, 0.95, 1.0, .sandstone, tint: CityTint.limestone)
            } else {
                p.box(-0.05, 0.05, 0.17, 0.27, dig, 1.0, .wood, tint: CityTint.wall(11))
                p.box(-0.04, 0.04, 0.0, 0.17, 0.92, 0.98, .wood, tint: CityTint.wall(11), solid: false)
            }
            let y: Float = 1.0
            p.box(-0.1, 0.1, 0.06, 0.5, y, y + 0.12, .metal, tint: tint)
            p.box(-0.1, 0.1, 0.06, 0.5, y + 0.12, y + 0.24, .metal, tint: tint, shape: .gableZ)
            p.box(-0.085, 0.085, 0.5, 0.52, y + 0.01, y + 0.22, .metal, tint: CityTint.tar, solid: false)
            p.box(0.1, 0.12, 0.12, 0.16, y + 0.04, y + 0.34, .linen, tint: CityTint.burntOrange, solid: false)
        }
        return true
    }

    /// A garden shed: sage-green siding, pitched roof, double door, a window, on a slab. 2.4 x 2.0, 2.75 m, a full block.
    @discardableResult
    static func shed(_ p: Placer, width: Float = 2.4, depth: Float = 2.0, tint: UInt8 = CityTint.lightConcrete, roofTint: UInt8 = CityTint.tar) -> Bool {
        let w = width * 0.5
        guard p.reserve(-w - 0.15, w + 0.15, 0, depth + 0.3) else { return false }
        p.dressed(Dressing("dr_shed", scale: float3(width / 2.4, 1, depth / 2), paint: p.pick(DressPaint.sheds))) {
            p.box(-w - 0.06, w + 0.06, 0, depth + 0.1, dig, 0.08, .concrete, tint: CityTint.lightConcrete)
            p.box(-w, w, 0, depth, 0.08, 2.1, .wood, tint: tint)
            p.box(-w - 0.12, w + 0.12, 0, depth + 0.22, 2.1, 2.75, .roof, tint: roofTint, shape: .gableX)
            // Double door in the front wall, white trim, a window in the right wall.
            let dw: Float = Swift.min(0.62, w - 0.25)
            p.box(-dw - 0.06, dw + 0.06, depth, depth + 0.02, 0.08, 2.0, .linen)
            p.box(-dw, -0.015, depth + 0.02, depth + 0.045, 0.1, 1.95, .wood, tint: CityTint.wall(11))
            p.box(0.015, dw, depth + 0.02, depth + 0.045, 0.1, 1.95, .wood, tint: CityTint.wall(11))
            p.box(0.07, 0.11, depth + 0.045, depth + 0.07, 0.95, 1.05, .metal, tint: CityTint.tar, solid: false)
            let wv = depth * 0.5
            p.box(w, w + 0.025, wv - 0.4, wv + 0.4, 1.2, 1.85, .linen)
            p.box(w + 0.025, w + 0.045, wv - 0.33, wv + 0.33, 1.27, 1.78, .linen, tint: 52, solid: false)
        }
        return true
    }

    /// A small metal storage shed with a sliding door. 1.8 x 1.2, 1.9 m.
    @discardableResult
    static func metalShed(_ p: Placer, width: Float = 1.8, depth: Float = 1.2, tint: UInt8 = CityTint.lightConcrete) -> Bool {
        let w = width * 0.5
        guard p.reserve(-w - 0.05, w + 0.05, 0, depth + 0.15) else { return false }
        p.dressed(Dressing("dr_metal_shed", scale: float3(width / 1.8, 1, depth / 1.2), paint: p.pick(DressPaint.cabinets))) {
            p.box(-w, w, 0, depth, dig, 1.6, .metal, tint: tint)
            p.box(-w - 0.04, w + 0.04, -0.02, depth + 0.1, 1.6, 1.95, .metal, tint: CityTint.darkConcrete, shape: .gableX)
            p.box(-w * 0.8, w * 0.1, depth, depth + 0.025, 0.05, 1.5, .metal, tint: CityTint.darkConcrete)
            p.box(w * 0.1, w * 0.8, depth, depth + 0.025, 0.05, 1.5, .metal, tint: CityTint.lightConcrete)
            p.box(w * 0.05, w * 0.12, depth + 0.025, depth + 0.045, 0.6, 1.0, .metal, tint: CityTint.tar, solid: false)
        }
        return true
    }

    /// A covered front or back porch against a wall (back at the wall, v = 0): raised wood deck 0.42 m, one step, white posts and
    /// railings, a sloping roof and a porch swing at the back. Jump on, shoot from, or crouch behind the rail. 4 x 2.2 (+0.35 step).
    @discardableResult
    static func porch(_ p: Placer, width: Float = 4.0, depth: Float = 2.2, tint: UInt8 = 0, swing: Bool = true) -> Bool {
        let h = width * 0.5
        guard p.reserve(-h - 0.1, h + 0.1, 0, depth + 0.4) else { return false }
        let fv = depth - 0.12
        p.box(-h, h, 0, depth, dig, 0.42, .wood, tint: tint)
        p.box(-0.7, 0.7, depth, depth + 0.32, dig, 0.21, .wood, tint: tint)
        for s: Float in [-1, 1] { p.box(s * (h - 0.12) - 0.07, s * (h - 0.12) + 0.07, fv - 0.07, fv + 0.07, 0.42, 2.55, .linen) }
        p.box(-h, h, fv - 0.1, fv + 0.1, 2.5, 2.62, .linen)
        p.box(-h - 0.1, h + 0.1, 0, depth + 0.3, 2.62, 3.05, .roof, tint: CityTint.tar, shape: .wedgeNZ)
        railing(p, u0: -h + 0.19, v0: fv, u1: -0.75, v1: fv, y: 0.42)
        railing(p, u0: 0.75, v0: fv, u1: h - 0.19, v1: fv, y: 0.42)
        railing(p, u0: -h + 0.06, v0: 0.05, u1: -h + 0.06, v1: fv - 0.07, y: 0.42)
        railing(p, u0: h - 0.06, v0: 0.05, u1: h - 0.06, v1: fv - 0.07, y: 0.42)
        if swing && width >= 3.4 {
            let c = -h + 1.35
            p.box(c - 0.55, c + 0.55, 0.12, 0.6, 0.86, 0.92, .wood, tint: CityTint.siding(9))
            p.box(c - 0.55, c + 0.55, 0.12, 0.2, 0.92, 1.3, .wood, tint: CityTint.siding(9))
            for s: Float in [-1, 1] {
                p.beam(float3(c + s * 0.5, 2.5, 0.16), float3(c + s * 0.5, 0.9, 0.16), radius: 0.008, .iron, tint: CityTint.tar)
                p.beam(float3(c + s * 0.5, 2.5, 0.56), float3(c + s * 0.5, 0.9, 0.56), radius: 0.008, .iron, tint: CityTint.tar)
            }
        }
        return true
    }

    /// A raised backyard deck: wood floor 0.45 m up, a step, railings on three sides and a built-in bench. 4.5 x 3.5.
    @discardableResult
    static func deck(_ p: Placer, width: Float = 4.5, depth: Float = 3.5, tint: UInt8 = CityTint.wall(2)) -> Bool {
        let h = width * 0.5
        guard p.reserve(-h, h, 0, depth + 0.4) else { return false }
        p.box(-h, h, 0, depth, dig, 0.45, .wood, tint: tint)
        p.box(-0.7, 0.7, depth, depth + 0.3, dig, 0.22, .wood, tint: tint)
        for (u, v) in [(-h + 0.06, 0.06), (h - 0.06, 0.06), (-h + 0.06, depth - 0.06), (h - 0.06, depth - 0.06), (-0.75, depth - 0.06), (0.75, depth - 0.06)] as [(Float, Float)] {
            p.box(u - 0.05, u + 0.05, v - 0.05, v + 0.05, 0.45, 1.45, .linen)
        }
        railing(p, u0: -h + 0.11, v0: depth - 0.06, u1: -0.8, v1: depth - 0.06, y: 0.45)
        railing(p, u0: 0.8, v0: depth - 0.06, u1: h - 0.11, v1: depth - 0.06, y: 0.45)
        railing(p, u0: -h + 0.06, v0: 0.11, u1: -h + 0.06, v1: depth - 0.11, y: 0.45)
        railing(p, u0: h - 0.06, v0: 0.11, u1: h - 0.06, v1: depth - 0.11, y: 0.45)
        // A bench along the back.
        p.box(-h + 0.2, -0.4, 0.05, 0.5, 0.45, 0.88, .wood, tint: CityTint.siding(9))
        p.box(-h + 0.2, -0.4, 0.05, 0.14, 0.88, 1.3, .wood, tint: CityTint.siding(9))
        return true
    }

    /// A pergola with a vine on two corners: four posts, beams and slats overhead at 2.5 m. Open below. 3.6 x 3.2.
    @discardableResult
    static func pergola(_ p: Placer, width: Float = 3.6, depth: Float = 3.2, tint: UInt8 = 0) -> Bool {
        guard p.reserve(-width * 0.5, width * 0.5, 0, depth + 0.15) else { return false }
        pergolaBody(p, width: width, depth: depth, tint: tint)
        return true
    }

    private static func pergolaBody(_ p: Placer, width: Float, depth: Float, tint: UInt8) {
        let h = width * 0.5
        for (u, v) in [(-h + 0.1, 0.1), (h - 0.1, 0.1), (-h + 0.1, depth - 0.1), (h - 0.1, depth - 0.1)] as [(Float, Float)] {
            p.box(u - 0.08, u + 0.08, v - 0.08, v + 0.08, dig, 2.5, .wood, tint: tint)
        }
        p.box(-h, h, 0, 0.16, 2.5, 2.7, .wood, tint: tint)
        p.box(-h, h, depth - 0.16, depth, 2.5, 2.7, .wood, tint: tint)
        let n = Swift.max(3, Int(width / 0.5))
        for i in 0..<n {
            let m = -h + 0.1 + (Float(i) + 0.5) * (width - 0.2) / Float(n)
            p.box(m - 0.04, m + 0.04, 0, depth + 0.15, 2.7, 2.78, .wood, tint: tint, solid: false)
        }
        // Vine hanging off the front corners.
        p.box(-h, -h + 0.7, depth - 0.5, depth, 2.0, 2.78, .lawn, tint: 8, solid: false, shape: .dome)
        p.box(h - 0.7, h, 0.0, 0.5, 2.1, 2.78, .lawn, tint: 8, solid: false, shape: .dome)
    }

    /// A patio dining set under a pergola: table, four chairs and the pergola over them. 4 x 3.6.
    @discardableResult
    static func pergolaPatio(_ p: Placer, tint: UInt8 = 0) -> Bool {
        guard p.reserve(-2.0, 2.0, 0, 3.75) else { return false }
        pergolaBody(p, width: 4.0, depth: 3.6, tint: tint)
        patioBody(p.moved(0, 0.1), canopy: nil, cushion: CityTint.siding(2))
        return true
    }

    // MARK: patio

    private static func chair(_ p: Placer, _ u: Float, _ v: Float, back: (Float, Float), cushion: UInt8) {
        p.box(u - 0.18, u + 0.18, v - 0.18, v + 0.18, 0.04, 0.4, .linen, tint: CityTint.wall(6))
        p.box(u - 0.23, u + 0.23, v - 0.23, v + 0.23, 0.4, 0.46, .linen, tint: cushion)
        if back.0 == 0 {
            let s = back.1
            p.box(u - 0.23, u + 0.23, Swift.min(v + s * 0.2, v + s * 0.26), Swift.max(v + s * 0.2, v + s * 0.26), 0.46, 0.92, .linen, tint: CityTint.wall(6))
        } else {
            let s = back.0
            p.box(Swift.min(u + s * 0.2, u + s * 0.26), Swift.max(u + s * 0.2, u + s * 0.26), v - 0.23, v + 0.23, 0.46, 0.92, .linen, tint: CityTint.wall(6))
        }
    }

    private static func patioBody(_ p: Placer, canopy: UInt8?, cushion: UInt8) {
        let cv: Float = 1.6
        cyl(p, 0, cv, 0.55, 0.7, 0.75, .linen)
        p.box(-0.06, 0.06, cv - 0.06, cv + 0.06, 0, 0.7, .metal, tint: CityTint.darkConcrete)
        p.box(-0.3, 0.3, cv - 0.3, cv + 0.3, 0, 0.04, .metal, tint: CityTint.darkConcrete, solid: false)
        chair(p, 0, cv - 0.85, back: (0, -1), cushion: cushion)
        chair(p, 0, cv + 0.85, back: (0, 1), cushion: cushion)
        chair(p, -0.85, cv, back: (-1, 0), cushion: cushion)
        chair(p, 0.85, cv, back: (1, 0), cushion: cushion)
        if let c = canopy {
            p.box(-0.025, 0.025, cv - 0.025, cv + 0.025, 0.75, 2.3, .metal, tint: CityTint.darkConcrete, solid: false)
            p.box(-1.3, 1.3, cv - 1.3, cv + 1.3, 2.1, 2.55, .linen, tint: c, solid: false, shape: .pyramid)
        }
    }

    /// A round patio table with four chairs and (optionally) a parasol. Footprint 3.2 x 3.2; table 0.75 m, parasol 2.5 m.
    @discardableResult
    static func patioSet(_ p: Placer, canopy: UInt8? = CityTint.burntOrange, cushion: UInt8 = CityTint.siding(2)) -> Bool {
        guard p.reserve(-1.6, 1.6, 0, 3.2) else { return false }
        patioBody(p, canopy: canopy, cushion: cushion)
        return true
    }

    private static func lounge(_ p: Placer, width: Float, cushion: UInt8) {
        let w = width * 0.5
        p.box(-w, w, 0, 0.9, 0.0, 0.4, .wood, tint: CityTint.wall(11))
        p.box(-w + 0.12, w - 0.12, 0.2, 0.88, 0.4, 0.5, .linen, tint: cushion)
        p.box(-w + 0.12, w - 0.12, 0.06, 0.3, 0.5, 0.85, .linen, tint: cushion)
        p.box(-w, -w + 0.12, 0, 0.9, 0.4, 0.68, .wood, tint: CityTint.wall(11))
        p.box(w - 0.12, w, 0, 0.9, 0.4, 0.68, .wood, tint: CityTint.wall(11))
    }

    /// An outdoor lounge: wicker sofa against the back, two armchairs and a glass coffee table on a rug. 4.4 x 3.1; seats 0.5 m, backs 0.85 m.
    @discardableResult
    static func loungeSet(_ p: Placer, cushion: UInt8 = CityTint.siding(3)) -> Bool {
        guard p.reserve(-2.2, 2.2, 0, 3.1) else { return false }
        p.box(-1.9, 1.9, 1.0, 3.0, -0.05, 0.03, .linen, tint: CityTint.wall(9), solid: false)
        lounge(p, width: 2.2, cushion: cushion)
        lounge(p.moved(-1.9, 1.7).turned(-1), width: 0.9, cushion: cushion)
        lounge(p.moved(1.9, 1.7).turned(1), width: 0.9, cushion: cushion)
        p.box(-0.55, 0.55, 1.65, 2.25, 0.0, 0.34, .metal, tint: CityTint.darkConcrete)
        p.box(-0.6, 0.6, 1.6, 2.3, 0.34, 0.38, .linen, tint: 52, solid: false)
        return true
    }

    /// A sun lounger: head end at the back (v = 0), reclined back and a towel. 0.9 x 2.0, 0.65 m; low cover.
    @discardableResult
    static func sunLounger(_ p: Placer, towel: UInt8 = CityTint.siding(2)) -> Bool {
        guard p.reserve(-0.45, 0.45, 0, 2.0, gap: 0.3) else { return false }
        p.dressed(Dressing("dr_lounger", paint: p.pick(DressPaint.cushions))) {
            p.box(-0.3, 0.3, 0.05, 0.15, 0, 0.2, .linen)
            p.box(-0.3, 0.3, 1.8, 1.9, 0, 0.2, .linen)
            p.box(-0.3, 0.3, 0.05, 1.9, 0.2, 0.28, .linen)
            p.box(-0.28, 0.28, 0.9, 1.9, 0.28, 0.33, .linen, tint: towel)
            p.box(-0.28, 0.28, 0.0, 0.9, 0.28, 0.68, .linen, tint: towel, shape: .wedgeNZ)
        }
        return true
    }

    // MARK: grills and smokers

    /// A gas grill on a steel cart with side shelves and a propane tank. 2.4 x 0.7, hood 1.2 m: cover for a crouch.
    @discardableResult
    static func grill(_ p: Placer) -> Bool {
        guard p.reserve(-1.2, 1.2, 0, 0.7, gap: 0.4) else { return false }
        if p.fitModel([("bbq_cart", 0), ("bbq_cart", 1)], -1.2, 1.2, 0, 0.7, grow: 1.1, minScale: 0.7, centred: true) != nil { return true }
        p.box(-0.5, 0.5, 0.05, 0.55, 0, 0.08, .metal, tint: CityTint.tar)
        p.box(-0.6, 0.6, 0.03, 0.57, 0.08, 0.78, .steel, tint: CityTint.darkConcrete)
        p.box(-0.3, 0.3, 0.57, 0.595, 0.4, 0.7, .metal, tint: CityTint.tar, solid: false)
        p.box(-0.62, 0.62, 0.0, 0.6, 0.78, 0.9, .steel, tint: CityTint.lightConcrete)
        p.box(-0.62, 0.62, 0.0, 0.58, 0.9, 1.2, .steel, tint: CityTint.lightConcrete, shape: .gableX)
        p.box(-0.5, 0.5, 0.6, 0.65, 1.04, 1.08, .metal, tint: CityTint.tar, solid: false)
        p.box(-1.15, -0.62, 0.05, 0.55, 0.82, 0.86, .wood)
        p.box(0.62, 1.15, 0.05, 0.55, 0.82, 0.86, .wood)
        cyl(p, -0.9, 0.3, 0.17, 0, 0.45, .linen, tint: CityTint.lightConcrete)
        return true
    }

    /// A round charcoal kettle grill on three legs with a side shelf. 1.5 x 0.8, lid 1.2 m.
    @discardableResult
    static func kettleGrill(_ p: Placer) -> Bool {
        guard p.reserve(-0.4, 1.1, 0, 0.7, gap: 0.4) else { return false }
        if p.model("bbq_kettle", -0.4, 0.4, 0, 0.7, height: 1.3, grow: 1.1, minScale: 0.7, centred: true) { return true }
        cyl(p, 0, 0.35, 0.3, 0.72, 0.96, .metal, tint: CityTint.tar)
        p.box(-0.3, 0.3, 0.05, 0.65, 0.96, 1.22, .metal, tint: CityTint.tar, shape: .dome)
        p.box(-0.04, 0.04, 0.31, 0.39, 1.22, 1.27, .metal, tint: CityTint.darkConcrete, solid: false)
        for (u, v) in [(-0.26, 0.12), (0.26, 0.12), (0.0, 0.62)] as [(Float, Float)] {
            p.beam(float3(u * 0.3, 0.74, 0.35 + (v - 0.35) * 0.3), float3(u, 0, v), radius: 0.02, .iron, tint: CityTint.tar)
        }
        p.box(0.4, 1.0, 0.1, 0.6, 0.7, 0.74, .wood, tint: CityTint.wall(11))
        p.box(0.9, 0.98, 0.5, 0.58, 0, 0.7, .metal, tint: CityTint.tar)
        return true
    }

    /// A Texas offset smoker: barrel, firebox, chimney and wheels. 2.4 x 0.9, chimney 2.2 m. Solid 1.3 m block with a woodpile.
    @discardableResult
    static func smoker(_ p: Placer) -> Bool {
        guard p.reserve(-1.1, 1.8, 0, 0.9, gap: 0.4) else { return false }
        p.beam(float3(-1.0, 0.95, 0.45), float3(0.4, 0.95, 0.45), radius: 0.36, .metal, tint: CityTint.tar)
        p.box(0.4, 1.12, 0.1, 0.8, 0.5, 1.12, .metal, tint: CityTint.darkConcrete)
        p.box(0.46, 0.5, 0.8, 0.83, 0.62, 1.0, .metal, tint: CityTint.tar, solid: false)
        p.beam(float3(-0.85, 1.2, 0.45), float3(-0.85, 2.2, 0.45), radius: 0.08, .metal, tint: CityTint.tar)
        p.box(-0.97, -0.73, 0.33, 0.57, 2.2, 2.26, .metal, tint: CityTint.tar, solid: false)
        p.box(-0.9, -0.8, 0.3, 0.6, 0, 0.6, .steel, tint: CityTint.darkConcrete, solid: false)
        p.box(0.2, 0.3, 0.3, 0.6, 0, 0.6, .steel, tint: CityTint.darkConcrete, solid: false)
        p.box(0.5, 0.6, 0.15, 0.25, 0, 0.5, .steel, tint: CityTint.darkConcrete, solid: false)
        p.box(1.0, 1.1, 0.15, 0.25, 0, 0.5, .steel, tint: CityTint.darkConcrete, solid: false)
        p.box(-1.05, 1.15, 0.05, 0.85, 0.1, 1.3, .concrete, flags: CityBox.solid | CityBox.hidden)
        // Wood for the fire, stacked beside it.
        p.box(1.25, 1.75, 0.1, 0.6, 0, 0.5, .wood, tint: CityTint.siding(10))
        return true
    }

    /// An outdoor kitchen island: stone-clad counter 0.95 m with a built-in grill and hood, a sink, a back splash and two stools.
    /// 3.1 x 1.5. Chest-high cover, 1.3 m at the hood.
    @discardableResult
    static func outdoorKitchen(_ p: Placer, width: Float = 3.0) -> Bool {
        let h = width * 0.5
        guard p.reserve(-h - 0.05, h + 0.05, 0, 1.5) else { return false }
        p.box(-h, h, 0, 0.7, dig, 0.88, .ashlar, tint: CityTint.limestone)
        p.box(-h - 0.04, h + 0.04, 0, 0.8, 0.88, 0.95, .dressed, tint: CityTint.darkConcrete)
        p.box(-h, h, 0, 0.1, 0.95, 1.25, .ashlar, tint: CityTint.limestone)
        p.box(-h + 0.25, -h + 1.15, 0.12, 0.62, 0.95, 1.05, .steel, tint: CityTint.lightConcrete)
        p.box(-h + 0.25, -h + 1.15, 0.12, 0.6, 1.05, 1.32, .steel, tint: CityTint.lightConcrete, shape: .gableX)
        p.box(0.2, 0.9, 0.22, 0.58, 0.94, 0.96, .metal, tint: 52, solid: false)
        p.beam(float3(0.55, 0.95, 0.14), float3(0.55, 1.3, 0.14), radius: 0.015, .steel, tint: CityTint.lightConcrete)
        p.beam(float3(0.55, 1.3, 0.14), float3(0.55, 1.3, 0.34), radius: 0.015, .steel, tint: CityTint.lightConcrete)
        for u in [-h + 0.15, 0.2] as [Float] {
            p.box(u, u + 0.9, 0.7, 0.72, 0.15, 0.8, .metal, tint: CityTint.tar, solid: false)
        }
        for s: Float in [-1, 1] {
            post(p, s * 0.6, 1.15, w: 0.07, top: 0.6, .metal, tint: CityTint.darkConcrete)
            cyl(p, s * 0.6, 1.15, 0.18, 0.6, 0.68, .linen, tint: CityTint.burntOrange)
        }
        return true
    }

    // MARK: play

    /// A backyard trampoline: black mat on a blue-padded frame, 0.86 m high, with an optional safety net on six poles. Solid
    /// (people jump on it), diameter x diameter.
    @discardableResult
    static func trampoline(_ p: Placer, diameter: Float = 3.0, net: Bool = true) -> Bool {
        let r = diameter * 0.5
        guard p.reserve(-r, r, 0, diameter) else { return false }
        p.box(-r, r, 0, diameter, 0, 0.86, .concrete, flags: CityBox.solid | CityBox.hidden)
        cyl(p, 0, r, r, 0.58, 0.8, .linen, tint: 48, solid: false)
        cyl(p, 0, r, r - 0.28, 0.8, 0.86, .linen, tint: CityTint.tar, solid: false)
        for k in 0..<6 {
            let a = Float(k) * .pi / 3 + 0.3
            let cu = cos(a) * (r - 0.15), cv = r + sin(a) * (r - 0.15)
            p.box(cu - 0.03, cu + 0.03, cv - 0.03, cv + 0.03, 0, 0.6, .metal, tint: CityTint.darkConcrete, solid: false)
        }
        if net {
            var tops: [float3] = []
            for k in 0..<6 {
                let a = Float(k) * .pi / 3 + 0.3
                let cu = cos(a) * (r - 0.1), cv = r + sin(a) * (r - 0.1)
                p.box(cu - 0.025, cu + 0.025, cv - 0.025, cv + 0.025, 0.8, 2.4, .metal, tint: CityTint.darkConcrete, solid: false)
                tops.append(float3(cu, 2.4, cv))
            }
            for k in 0..<6 {
                let a = tops[k], b = tops[(k + 1) % 6]
                p.beam(a, b, radius: 0.012, .metal, tint: CityTint.darkConcrete)
                p.beam(float3(a.x, 1.6, a.z), float3(b.x, 1.6, b.z), radius: 0.006, .linen, tint: CityTint.tar)
                p.beam(float3(a.x, 0.9, a.z), float3(b.x, 0.9, b.z), radius: 0.006, .linen, tint: CityTint.tar)
            }
        }
        return true
    }

    /// A metal swing set: A-frames either end, a top bar at 2.4 m and two seats on chains. 3.8 x 2.2. Little cover.
    @discardableResult
    static func swingSet(_ p: Placer, width: Float = 3.6, frame: UInt8 = CityTint.burntOrange) -> Bool {
        let w = width * 0.5
        guard p.reserve(-w - 0.1, w + 0.1, 0, 2.2) else { return false }
        if p.fitModel([("play_swings", 0), ("play_swings", 1)], -w - 0.1, w + 0.1, 0, 2.2, height: 2.5, grow: 1.25, minScale: 0.7,
                      centred: true, collideTop: 0.5) != nil { return true }
        p.box(-w, w, 1.0, 1.1, 2.3, 2.4, .metal, tint: frame)
        for s: Float in [-1, 1] {
            let u = s * (w - 0.05)
            p.beam(float3(u, 0, 0.05), float3(u, 2.35, 1.05), radius: 0.045, .metal, tint: frame)
            p.beam(float3(u, 0, 2.05), float3(u, 2.35, 1.05), radius: 0.045, .metal, tint: frame)
            p.box(u - 0.07, u + 0.07, -0.02, 0.12, dig, 0.25, .concrete, tint: CityTint.lightConcrete)
            p.box(u - 0.07, u + 0.07, 1.98, 2.12, dig, 0.25, .concrete, tint: CityTint.lightConcrete)
        }
        for u in [-w * 0.5, w * 0.5] as [Float] {
            p.box(u - 0.21, u + 0.21, 0.95, 1.15, 0.5, 0.56, .linen, tint: CityTint.tar)
            p.beam(float3(u - 0.19, 2.3, 1.05), float3(u - 0.19, 0.56, 1.05), radius: 0.008, .iron, tint: CityTint.tar)
            p.beam(float3(u + 0.19, 2.3, 1.05), float3(u + 0.19, 0.56, 1.05), radius: 0.008, .iron, tint: CityTint.tar)
        }
        return true
    }

    /// A kid's slide: platform tower with a roof, a ladder up one side and a plastic slide down the front. 1.6 x 2.7, 2.1 m.
    @discardableResult
    static func slide(_ p: Placer, tint: UInt8 = CityTint.siding(2)) -> Bool {
        guard p.reserve(-0.8, 0.8, 0, 2.7) else { return false }
        for (u, v) in [(-0.38, 0.1), (0.38, 0.1), (-0.38, 0.82), (0.38, 0.82)] as [(Float, Float)] {
            p.box(u - 0.04, u + 0.04, v - 0.04, v + 0.04, dig, 2.0, .wood, tint: CityTint.siding(10), solid: false)
        }
        p.box(-0.45, 0.45, 0.02, 0.9, 1.1, 1.18, .wood, tint: CityTint.siding(10))
        p.box(-0.5, 0.5, -0.03, 0.95, 2.0, 2.1, .linen, tint: CityTint.burntOrange, solid: false, shape: .pyramid)
        railing(p, u0: -0.4, v0: 0.1, u1: 0.4, v1: 0.1, y: 1.18, height: 0.7, mat: .wood, tint: CityTint.siding(10))
        railing(p, u0: -0.4, v0: 0.1, u1: -0.4, v1: 0.8, y: 1.18, height: 0.7, mat: .wood, tint: CityTint.siding(10))
        railing(p, u0: 0.4, v0: 0.1, u1: 0.4, v1: 0.8, y: 1.18, height: 0.7, mat: .wood, tint: CityTint.siding(10))
        p.box(-0.3, 0.3, 0.9, 2.6, 0.0, 1.14, .linen, tint: tint, shape: .wedgeNZ)
        for k in 0..<4 {
            let y = 0.25 + Float(k) * 0.27
            p.box(0.46, 0.7, 0.2, 0.28, y, y + 0.04, .wood, tint: CityTint.siding(10))
        }
        p.box(0.45, 0.49, 0.2, 0.28, 0, 1.15, .wood, tint: CityTint.siding(10), solid: false)
        return true
    }

    /// A basketball hoop on a pole with a weighted base. Backboard at 3.9 m, rim at 3.05 m, base 0.5 m. 2.0 x 1.4.
    @discardableResult
    static func basketballHoop(_ p: Placer, tint: UInt8 = CityTint.burntOrange) -> Bool {
        guard p.reserve(-1.0, 1.0, 0, 1.4) else { return false }
        p.dressed(Dressing("dr_hoop")) {
            p.box(-0.3, 0.3, 0, 0.6, dig, 0.5, .linen, tint: CityTint.tar)
            p.box(-0.06, 0.06, 0.2, 0.32, 0.5, 3.6, .metal, tint: CityTint.darkConcrete)
            p.beam(float3(0, 3.4, 0.26), float3(0, 3.35, 0.95), radius: 0.035, .metal, tint: CityTint.darkConcrete)
            p.box(-0.9, 0.9, 0.95, 1.0, 2.9, 3.95, .linen, tint: 52 - 4, solid: false)
            p.box(-0.3, 0.3, 0.93, 1.0, 3.05, 3.5, .linen, tint: tint, solid: false)
            let c = float2(0, 1.22)
            for k in 0..<8 {
                let a0 = Float(k) * .pi / 4, a1 = Float(k + 1) * .pi / 4
                p.beam(float3(c.x + cos(a0) * 0.23, 3.05, c.y + sin(a0) * 0.23), float3(c.x + cos(a1) * 0.23, 3.05, c.y + sin(a1) * 0.23), radius: 0.015, .metal, tint: tint)
            }
            for k in 0..<4 {
                let a = Float(k) * .pi / 2 + 0.4
                p.beam(float3(c.x + cos(a) * 0.23, 3.05, c.y + sin(a) * 0.23), float3(c.x + cos(a) * 0.12, 2.65, c.y + sin(a) * 0.12), radius: 0.008, .linen, tint: CityTint.lightConcrete)
            }
        }
        return true
    }

    /// A dog house with a pitched red roof and a dark doorway. 0.9 x 1.1, 0.95 m: low cover.
    @discardableResult
    static func dogHouse(_ p: Placer, tint: UInt8 = CityTint.siding(4)) -> Bool {
        guard p.reserve(-0.5, 0.5, 0, 1.2, gap: 0.3) else { return false }
        p.box(-0.42, 0.42, 0.0, 1.0, dig, 0.65, .wood, tint: tint)
        p.box(-0.5, 0.5, -0.05, 1.1, 0.65, 1.0, .roof, tint: CityTint.burntOrange, shape: .gableX)
        p.box(-0.17, 0.17, 1.0, 1.02, 0.0, 0.46, .linen, tint: CityTint.tar, solid: false)
        p.box(-0.22, 0.22, 1.0, 1.015, 0.0, 0.5, .linen, solid: false)
        return true
    }

    // MARK: garden

    /// A raised garden bed: wood frame 0.4 m, soil and plants. `variant` 0 vegetables with cages, 1 flowers, 2 shrubs. Default 2.4 x 1.0.
    @discardableResult
    static func gardenBed(_ p: Placer, length: Float = 2.4, depth: Float = 1.0, variant: Int = 0) -> Bool {
        let h = length * 0.5
        guard p.reserve(-h, h, 0, depth, gap: 0.35) else { return false }
        let wood = CityTint.wall(11)
        p.dressed(Dressing("dr_bed", scale: float3(length / 2.4, 1, depth))) {
            p.box(-h, h, 0, 0.07, dig, 0.4, .wood, tint: wood)
            p.box(-h, h, depth - 0.07, depth, dig, 0.4, .wood, tint: wood)
            p.box(-h, -h + 0.07, 0.07, depth - 0.07, dig, 0.4, .wood, tint: wood)
            p.box(h - 0.07, h, 0.07, depth - 0.07, dig, 0.4, .wood, tint: wood)
            p.box(-h + 0.07, h - 0.07, 0.07, depth - 0.07, 0.1, 0.34, .dirt, solid: false)
        }
        let cols = Swift.max(1, Int((length - 0.2) / 0.5))
        let rows = Swift.max(1, Int((depth - 0.2) / 0.45))
        let colours: [UInt8] = [CityTint.siding(4), CityTint.siding(1), CityTint.siding(11), CityTint.burntOrange, CityTint.siding(7)]
        for j in 0..<rows {
            for i in 0..<cols {
                let u = -h + 0.1 + (Float(i) + 0.5) * (length - 0.2) / Float(cols)
                let v = 0.1 + (Float(j) + 0.5) * (depth - 0.2) / Float(rows)
                let k = hash(p, i * 7 + j * 13)
                switch variant {
                case 1:
                    p.box(u - 0.14, u + 0.14, v - 0.14, v + 0.14, 0.34, 0.52, .lawn, tint: 8, solid: false)
                    p.box(u - 0.11, u + 0.11, v - 0.11, v + 0.11, 0.52, 0.64, .linen, tint: colours[k % colours.count], solid: false)
                case 2:
                    p.box(u - 0.2, u + 0.2, v - 0.2, v + 0.2, 0.34, 0.62 + Float(k % 3) * 0.1, .lawn, tint: CityTint.cedar, solid: false, shape: .dome)
                default:
                    if (i + j) % 2 == 0 {
                        p.beam(float3(u, 0.34, v), float3(u, 1.0, v), radius: 0.012, .iron, tint: CityTint.tar)
                        p.box(u - 0.15, u + 0.15, v - 0.15, v + 0.15, 0.4, 0.9, .lawn, tint: 8, solid: false, shape: .dome)
                        p.box(u - 0.04, u + 0.04, v + 0.1, v + 0.18, 0.55, 0.63, .linen, tint: CityTint.burntOrange, solid: false)
                    } else {
                        p.box(u - 0.17, u + 0.17, v - 0.17, v + 0.17, 0.34, 0.5, .lawn, tint: CityTint.lawn, solid: false)
                    }
                }
            }
        }
        return true
    }

    /// A stone birdbath: base, stem and shallow bowl. 0.6 x 0.6, 0.85 m.
    @discardableResult
    static func birdbath(_ p: Placer) -> Bool {
        guard p.reserve(-0.3, 0.3, 0, 0.6, gap: 0.3) else { return false }
        p.dressed(Dressing("dr_birdbath")) {
            cyl(p, 0, 0.3, 0.2, dig, 0.1, .sandstone, tint: CityTint.limestone)
            cyl(p, 0, 0.3, 0.08, 0.1, 0.62, .sandstone, tint: CityTint.limestone)
            cyl(p, 0, 0.3, 0.3, 0.62, 0.74, .sandstone, tint: CityTint.limestone)
            cyl(p, 0, 0.3, 0.24, 0.74, 0.76, .limewash, tint: aqua, solid: false)
        }
        return true
    }

    /// A pair of pink plastic flamingos on stakes. 0.6 x 0.3, 0.9 m. Pure decoration, not solid.
    @discardableResult
    static func flamingos(_ p: Placer, count: Int = 2) -> Bool {
        let n = Swift.max(1, Swift.min(3, count))
        guard p.reserve(-0.3 * Float(n), 0.3 * Float(n), 0, 0.4, gap: 0.2) else { return false }
        let pink = CityTint.siding(4)
        for i in 0..<n {
            let u = (Float(i) - Float(n - 1) * 0.5) * 0.5
            p.dressed(Dressing("dr_flamingo", u, 0.2, yaw: (p.moved(u, 0).look() - 0.5) * 2)) {
                let lean: Float = i % 2 == 0 ? 0.04 : -0.04
                p.box(u - 0.012, u + 0.012, 0.19, 0.21, 0, 0.55, .linen, tint: pink, solid: false)
                p.box(u - 0.07, u + 0.07, 0.1, 0.3, 0.5, 0.7, .linen, tint: pink, solid: false, shape: .dome)
                p.box(u + lean - 0.02, u + lean + 0.02, 0.2, 0.24, 0.7, 0.98, .linen, tint: pink, solid: false)
                p.box(u + lean - 0.03, u + lean + 0.03, 0.2, 0.34, 0.94, 1.0, .linen, tint: pink, solid: false)
            }
        }
        return true
    }

    /// A wheelbarrow, tray forward, handles at the back. 0.7 x 1.5, 0.55 m: knee-high.
    @discardableResult
    static func wheelbarrow(_ p: Placer, tint: UInt8 = CityTint.siding(3)) -> Bool {
        guard p.reserve(-0.4, 0.4, 0, 1.5, gap: 0.3) else { return false }
        p.dressed(Dressing("dr_wheelbarrow", paint: p.pick(DressPaint.barrows))) {
            p.box(-0.3, 0.3, 0.45, 1.25, 0.34, 0.58, .metal, tint: tint, shape: .wedgePZ)
            p.box(-0.3, 0.3, 0.45, 1.25, 0.3, 0.34, .metal, tint: CityTint.darkConcrete)
            p.box(-0.03, 0.03, 1.05, 1.35, 0, 0.36, .linen, tint: CityTint.tar, solid: false)
            p.box(-0.29, -0.23, 0.0, 0.5, 0.45, 0.5, .wood, solid: false)
            p.box(0.23, 0.29, 0.0, 0.5, 0.45, 0.5, .wood, solid: false)
            p.box(-0.27, -0.23, 0.5, 0.58, 0, 0.45, .metal, tint: CityTint.darkConcrete, solid: false)
            p.box(0.23, 0.27, 0.5, 0.58, 0, 0.45, .metal, tint: CityTint.darkConcrete, solid: false)
            p.box(-0.1, 0.1, 0.7, 1.0, 0.58, 0.72, .dirt, solid: false, shape: .dome)
        }
        return true
    }

    /// A clothesline between two T-posts with sheets and shirts hanging. 4 x 1.0, 1.9 m. Hanging cloth is not solid.
    @discardableResult
    static func clothesline(_ p: Placer, length: Float = 4) -> Bool {
        let h = length * 0.5
        guard p.reserve(-h, h, 0, 1.0, gap: 0.3) else { return false }
        for s: Float in [-1, 1] {
            let u = s * (h - 0.05)
            p.box(u - 0.04, u + 0.04, 0.46, 0.54, dig, 1.9, .metal, tint: CityTint.darkConcrete)
            p.box(u - 0.03, u + 0.03, 0.05, 0.95, 1.85, 1.9, .metal, tint: CityTint.darkConcrete, solid: false)
        }
        for v in [0.1, 0.5, 0.9] as [Float] { p.beam(float3(-h + 0.05, 1.87, v), float3(h - 0.05, 1.87, v), radius: 0.005, .linen, tint: CityTint.lightConcrete) }
        let cloth: [UInt8] = [CityTint.siding(0), CityTint.siding(2), CityTint.siding(4), CityTint.siding(1), CityTint.wall(9), CityTint.siding(3)]
        let n = Swift.max(2, Int(length / 0.8))
        for i in 0..<n {
            let u = -h + 0.4 + (Float(i) + 0.5) * (length - 0.8) / Float(n)
            let big = i % 3 == 0
            let v: Float = big ? 0.5 : (i % 2 == 0 ? 0.1 : 0.9)
            let w: Float = big ? 0.42 : 0.25, hh: Float = big ? 1.1 : 0.7
            p.box(u - w, u + w, v - 0.01, v + 0.01, 1.86 - hh, 1.86, .linen, tint: cloth[(i + hash(p)) % cloth.count], solid: false)
        }
        return true
    }

    /// A fire pit ringed with stone, a fire burning and four stump seats round it. 3.2 x 3.2, ring 0.4 m (cover for a crouch).
    @discardableResult
    static func firePit(_ p: Placer, fire: Bool = true) -> Bool {
        guard p.reserve(-1.6, 1.6, 0, 3.2) else { return false }
        let c: Float = 1.6
        for (u0, u1, v0, v1) in [(-0.65, 0.65, c - 0.65, c - 0.4), (-0.65, 0.65, c + 0.4, c + 0.65), (-0.65, -0.4, c - 0.4, c + 0.4), (0.4, 0.65, c - 0.4, c + 0.4)] as [(Float, Float, Float, Float)] {
            p.box(u0, u1, v0, v1, dig, 0.4, .rock, tint: CityTint.darkConcrete)
        }
        p.box(-0.4, 0.4, c - 0.4, c + 0.4, dig, 0.12, .rock, tint: CityTint.tar, solid: false)
        p.beam(float3(-0.35, 0.2, c - 0.1), float3(0.35, 0.22, c + 0.1), radius: 0.07, .wood, tint: CityTint.wall(11))
        p.beam(float3(-0.3, 0.22, c + 0.2), float3(0.3, 0.2, c - 0.2), radius: 0.07, .wood, tint: CityTint.wall(11))
        if fire { p.box(-0.3, 0.3, c - 0.3, c + 0.3, 0.2, 0.8, .linen, tint: CityTint.burntOrange, solid: false, shape: .cone) }
        for (u, v) in [(0.0, c - 1.2), (0.0, c + 1.2), (-1.2, c), (1.2, c)] as [(Float, Float)] {
            cyl(p, u, v, 0.22, 0, 0.42, .wood, tint: CityTint.siding(10))
        }
        return true
    }

    /// A firewood rack under a lean-to roof, stacked full. 2.0 x 0.7, 1.4 m: solid cover.
    @discardableResult
    static func firewoodRack(_ p: Placer, width: Float = 2.0) -> Bool {
        let h = width * 0.5
        guard p.reserve(-h, h, 0, 0.7, gap: 0.35) else { return false }
        p.dressed(Dressing("dr_firewood", scale: float3(width / 2, 1, 1))) {
            p.box(-h, -h + 0.08, 0, 0.5, dig, 1.3, .wood, tint: CityTint.wall(11))
            p.box(h - 0.08, h, 0, 0.5, dig, 1.3, .wood, tint: CityTint.wall(11))
            p.box(-h + 0.08, h - 0.08, 0.05, 0.5, 0.05, 1.2, .wood, tint: CityTint.siding(10))
            for y: Float in [0.38, 0.72, 1.02] { p.box(-h + 0.08, h - 0.08, 0.5, 0.52, y, y + 0.04, .wood, tint: CityTint.wall(11), solid: false) }
            p.box(-h - 0.1, h + 0.1, -0.05, 0.7, 1.3, 1.62, .roof, tint: CityTint.tar, shape: .wedgeNZ)
        }
        return true
    }

    /// Wheelie bins side by side, each 0.6 m wide and 1.06 m tall: green, blue, black. 0.68 m per bin x 0.8. Chest-high cover.
    @discardableResult
    static func binRow(_ p: Placer, count: Int = 3) -> Bool {
        let n = Swift.max(1, Swift.min(4, count))
        let w = Float(n) * 0.34
        guard p.reserve(-w, w, 0, 0.8, gap: 0.3) else { return false }
        let tints: [UInt8] = [CityTint.cedar, 48, CityTint.tar, CityTint.siding(8)]
        for i in 0..<n {
            let u = (Float(i) - Float(n - 1) * 0.5) * 0.68
            let t = tints[(i + hash(p) % 2) % tints.count]
            p.dressed(Dressing("dr_wheelie", u, paint: DressPaint.wheelies[(i + hash(p) % 2) % DressPaint.wheelies.count])) {
                p.box(u - 0.29, u + 0.29, 0.06, 0.72, 0.12, 1.0, .linen, tint: t)
                p.box(u - 0.31, u + 0.31, 0.03, 0.75, 1.0, 1.07, .linen, tint: t)
                p.box(u - 0.28, u + 0.28, 0.0, 0.12, 0, 0.18, .linen, tint: CityTint.tar, solid: false)
            }
        }
        return true
    }

    /// A fabric hammock on a steel stand. 3.4 x 0.9, 1.0 m at the stand. Not much cover.
    @discardableResult
    static func hammock(_ p: Placer, tint: UInt8 = CityTint.siding(2)) -> Bool {
        guard p.reserve(-1.7, 1.7, 0, 1.0, gap: 0.35) else { return false }
        for s: Float in [-1, 1] {
            p.beam(float3(s * 1.55, 0, 0.1), float3(s * 1.45, 0.95, 0.45), radius: 0.03, .metal, tint: CityTint.darkConcrete)
            p.beam(float3(s * 1.55, 0, 0.8), float3(s * 1.45, 0.95, 0.45), radius: 0.03, .metal, tint: CityTint.darkConcrete)
        }
        p.beam(float3(-1.45, 0.95, 0.45), float3(1.45, 0.95, 0.45), radius: 0.03, .metal, tint: CityTint.darkConcrete)
        p.box(-1.4, -0.9, 0.2, 0.7, 0.62, 0.7, .linen, tint: tint, solid: false, shape: .wedgePX)
        p.box(-0.9, 0.9, 0.2, 0.7, 0.5, 0.58, .linen, tint: tint, solid: false)
        p.box(0.9, 1.4, 0.2, 0.7, 0.62, 0.7, .linen, tint: tint, solid: false, shape: .wedgeNX)
        p.box(-1.55, -1.3, 0.38, 0.52, 0.1, 0.18, .linen, tint: CityTint.lightConcrete, solid: false)
        p.box(-1.7, -1.35, 0.15, 0.75, 0, 0.1, .metal, tint: CityTint.darkConcrete, solid: false)
        p.box(1.35, 1.7, 0.15, 0.75, 0, 0.1, .metal, tint: CityTint.darkConcrete, solid: false)
        return true
    }

    /// A carport against a house or wall: four posts, a sloping metal roof at 2.5 m, a concrete pad and a locker. 3.4 x 5.5 (width
    /// 5.6 for two cars). Open sides: a lane of shelter.
    @discardableResult
    static func carport(_ p: Placer, width: Float = 3.4, depth: Float = 5.5, locker: Bool = true) -> Bool {
        let h = width * 0.5
        guard p.reserve(-h - 0.2, h + 0.2, 0, depth + 0.35) else { return false }
        p.box(-h, h, 0, depth, dig, 0.03, .concrete, tint: CityTint.lightConcrete, solid: false)
        for (u, v) in [(-h + 0.09, 0.09), (h - 0.09, 0.09), (-h + 0.09, depth - 0.09), (h - 0.09, depth - 0.09)] as [(Float, Float)] {
            p.box(u - 0.07, u + 0.07, v - 0.07, v + 0.07, 0.03, 2.5, .steel, tint: CityTint.darkConcrete)
        }
        p.box(-h - 0.2, h + 0.2, -0.05, depth + 0.35, 2.5, 2.85, .metal, tint: CityTint.lightConcrete, shape: .wedgeNZ)
        if locker { p.box(h - 0.65, h - 0.1, 0.12, 0.62, 0.03, 1.9, .metal, tint: CityTint.wall(6)) }
        return true
    }

    // MARK: water

    /// An in-ground swimming pool: a paved deck round bright water, sunk a few centimetres, with a ladder and (if deep enough)
    /// a diving board. Nothing solid but the board and ladder: it can be walked through. 6 x 3.4 by default.
    @discardableResult
    static func pool(_ p: Placer, width: Float = 6, depth: Float = 3.4) -> Bool {
        let h = width * 0.5
        guard p.reserve(-h, h, 0, depth, gap: 0.3) else { return false }
        let m: Float = 0.8
        let deck = CityTint.lightConcrete
        p.box(-h, h, 0, m, dig, 0.1, .pavers, tint: deck, solid: false)
        p.box(-h, h, depth - m, depth, dig, 0.1, .pavers, tint: deck, solid: false)
        p.box(-h, -h + m, m, depth - m, dig, 0.1, .pavers, tint: deck, solid: false)
        p.box(h - m, h, m, depth - m, dig, 0.1, .pavers, tint: deck, solid: false)
        p.box(-h + m, h - m, m, depth - m, dig, 0.04, .limewash, tint: aqua, solid: false)
        p.box(-h + m - 0.04, h - m + 0.04, m - 0.04, m, 0.1, 0.12, .limewash, solid: false)
        p.box(-h + m - 0.04, h - m + 0.04, depth - m, depth - m + 0.04, 0.1, 0.12, .limewash, solid: false)
        let lu = h - m + 0.15
        for dv: Float in [-0.2, 0.2] {
            let v = depth * 0.5 + dv
            p.beam(float3(lu, 0.1, v), float3(lu, 0.95, v), radius: 0.02, .steel, tint: CityTint.lightConcrete)
            p.beam(float3(lu, 0.95, v), float3(lu - 0.35, 0.8, v), radius: 0.02, .steel, tint: CityTint.lightConcrete)
        }
        if depth >= 3.2 && width >= 5 {
            p.box(-0.3, 0.3, 0.12, 0.55, 0.1, 0.55, .linen, solid: true)
            p.box(-0.22, 0.22, 0.2, 1.9, 0.55, 0.6, .linen, tint: CityTint.siding(0))
        }
        return true
    }

    /// An above-ground round pool: a steel wall 1.2 m high filled with water, and a step ladder. A solid drum: tall cover you can
    /// mantle onto. Diameter 4.5 (plus 0.8 for the ladder).
    @discardableResult
    static func aboveGroundPool(_ p: Placer, diameter: Float = 4.5) -> Bool {
        let r = diameter * 0.5
        guard p.reserve(-r, r, 0, diameter + 0.8) else { return false }
        cyl(p, 0, r, r, dig, 1.2, .linen, tint: CityTint.wall(9))
        cyl(p, 0, r, r - 0.2, 1.2, 1.24, .limewash, tint: aqua, solid: false)
        p.box(-0.4, 0.4, diameter - 0.1, diameter + 0.7, 0.0, 1.2, .linen, tint: CityTint.lightConcrete, shape: .wedgeNZ)
        for s: Float in [-1, 1] { p.beam(float3(s * 0.38, 1.5, diameter - 0.1), float3(s * 0.38, 0.85, diameter + 0.6), radius: 0.02, .steel, tint: CityTint.lightConcrete) }
        return true
    }

    /// A hot tub: wood cabinet, white shell with bubbling blue water, a half cover and a step. 2.2 x 2.9, 0.95 m. Cover from the waist down.
    @discardableResult
    static func hotTub(_ p: Placer, round: Bool = false) -> Bool {
        guard p.reserve(-1.1, 1.1, 0, 2.9) else { return false }
        let shape: CityShape = round ? .cylinder : .box
        p.box(-1.05, 1.05, 0.05, 2.15, dig, 0.85, .wood, tint: CityTint.wall(11), shape: shape)
        p.box(-1.1, 1.1, 0.0, 2.2, 0.85, 0.95, .linen, tint: CityTint.lightConcrete, shape: shape)
        p.box(-0.9, 0.9, 0.2, 2.0, 0.95, 0.98, .limewash, tint: aqua, solid: false, shape: shape)
        p.box(-0.85, 0.85, 0.12, 1.1, 0.98, 1.12, .linen, tint: CityTint.tar, solid: false)
        p.box(-0.4, 0.4, 2.2, 2.8, dig, 0.45, .wood, tint: CityTint.wall(11))
        return true
    }
}

// MARK: - arrangements

extension KitYard {
    /// Where an arrangement builds: a way to get a placer at (x, z) facing a quarter turn, plus the doors to keep clear.
    /// `ctx.outdoors` is the real thing; the gallery uses the placer of a slot.
    /// Every door in the city on a coarse grid, so "is a door near here" is cheap.
    final class DoorIndex {
        private var cells: [Int: [float3]] = [:]
        private static var cache: (count: Int, index: DoorIndex)?

        init(_ doors: [float3]) {
            for d in doors { cells[DoorIndex.key(Int((d.x / 16).rounded(.down)), Int((d.z / 16).rounded(.down))), default: []].append(d) }
        }

        private static func key(_ i: Int, _ j: Int) -> Int { (i + 1000) * 4096 + (j + 1000) }

        func near(_ x: Float, _ z: Float, _ r: Float) -> Bool {
            let i0 = Int(((x - r) / 16).rounded(.down)), i1 = Int(((x + r) / 16).rounded(.down))
            let j0 = Int(((z - r) / 16).rounded(.down)), j1 = Int(((z + r) / 16).rounded(.down))
            for i in i0...i1 {
                for j in j0...j1 {
                    guard let a = cells[DoorIndex.key(i, j)] else { continue }
                    for d in a where abs(d.x - x) < r && abs(d.z - z) < r { return true }
                }
            }
            return false
        }

        /// The doors of every building in the city (the decorating pass records them all).
        static func all(fallback: [BuildingRecord]) -> DoorIndex {
            let recs = DecorPass.records.isEmpty ? fallback : DecorPass.records
            if let c = cache, c.count == recs.count { return c.index }
            let idx = DoorIndex(recs.flatMap { $0.doors })
            cache = (recs.count, idx)
            return idx
        }
    }

    final class Site {
        let ctx: DecorContext
        let spot: (Float, Float, Int) -> Placer
        let doors: DoorIndex
        /// 1 is the usual amount of decoration; lower thins it out (fewer boxes), higher fills more.
        var density: Float = 1
        /// True on the real map: the ground type is checked too (yards go on lawn, dirt and the like, not on pavement).
        let real: Bool
        static let yardGround: Set<GroundType> = [.grass, .dryGrass, .dirt, .turf, .gravel, .sand, .flagstone, .forest]

        init(ctx: DecorContext, spot: @escaping (Float, Float, Int) -> Placer, doors: DoorIndex, real: Bool = false) {
            self.ctx = ctx
            self.spot = spot
            self.doors = doors
            self.real = real
        }

        convenience init(_ ctx: DecorContext, density: Float = 1) {
            self.init(ctx: ctx, spot: { ctx.outdoors($0, $1, turn: $2) }, doors: DoorIndex.all(fallback: ctx.buildings), real: true)
            self.density = density
        }

        func onYard(_ x: Float, _ z: Float) -> Bool { !real || Site.yardGround.contains(ctx.space.cover(x, z)) }
        func nearDoor(_ x: Float, _ z: Float, _ r: Float) -> Bool { doors.near(x, z, r) }
        func chance(_ p: Float) -> Bool { ctx.rng.chance(p) }
        func int(_ n: Int) -> Int { ctx.rng.int(n) }
        func range(_ a: Float, _ b: Float) -> Float { ctx.rng.range(a, b) }
        func pick<T>(_ a: [T]) -> T { a[ctx.rng.int(a.count)] }
    }

    typealias Item = (w: Float, d: Float, near: Bool, build: (Placer) -> Bool)

    static let fwd: [float2] = [float2(0, 1), float2(-1, 0), float2(0, -1), float2(1, 0)]
    static let rgt: [float2] = [float2(1, 0), float2(0, 1), float2(-1, 0), float2(0, -1)]

    /// Builds a piece of footprint `w` x `d` (as its default reserve) with its middle at (cx, cz) facing `turn`, unless a door or bad ground is in the way.
    @discardableResult
    static func put(_ s: Site, _ cx: Float, _ cz: Float, turn: Int, w: Float, d: Float, door: Float = 2.6, _ build: (Placer) -> Bool) -> Bool {
        let t = ((turn % 4) + 4) % 4
        let f = fwd[t], r = rgt[t]
        if s.nearDoor(cx, cz, Swift.max(w, d) * 0.5 + door) { return false }
        if s.real {
            for (a, b) in [(0, 0), (1, 1), (1, -1), (-1, 1), (-1, -1)] as [(Float, Float)] {
                if !s.onYard(cx + r.x * a * w * 0.5 + f.x * b * d * 0.5, cz + r.y * a * w * 0.5 + f.y * b * d * 0.5) { return false }
            }
        }
        return build(s.spot(cx - f.x * d * 0.5, cz - f.y * d * 0.5, t))
    }

    // MARK: fence lines

    private static func fencePiece(_ q: Placer, _ style: FenceStyle, _ len: Float, tint: UInt8) -> Bool {
        switch style {
        case .picket: return picketFence(q, length: len)
        case .privacy: return privacyFence(q, length: len, tint: tint)
        case .vinyl: return privacyFence(q, length: len, tint: CityTint.lightConcrete, mat: .linen)
        case .chainLink: return chainLinkFence(q, length: len)
        case .ranch: return ranchFence(q, length: len)
        }
    }

    /// A fence along a line, in panels of up to 3 m on whole metres (so runs butt together), with `gates` open 2 m gates spread along it.
    /// The line is snapped to the dominant axis; `facing` is the quarter turn of the front face (default south for lines along x, west for lines along z).
    /// Skips panels that hit something, a door, or ground that isn't yard; returns the number of panels and gates built.
    @discardableResult
    static func fenceLine(_ s: Site, from: float2, to: float2, style: FenceStyle, gates: Int = 1, facing: Int? = nil) -> Int {
        let horizontal = abs(to.x - from.x) >= abs(to.y - from.y)
        let t = ((facing ?? (horizontal ? 0 : 1)) % 4 + 4) % 4
        let f = fwd[t]
        let a0 = Int((horizontal ? Swift.min(from.x, to.x) : Swift.min(from.y, to.y)).rounded())
        let a1 = Int((horizontal ? Swift.max(from.x, to.x) : Swift.max(from.y, to.y)).rounded())
        let c = (horizontal ? from.y : from.x).rounded(.down) + 0.5
        let total = a1 - a0
        guard total >= 1 else { return 0 }
        var gateStarts: [Int] = []
        if gates > 0 && total >= 5 {
            for k in 0..<gates {
                let centre = a0 + Int((Float(total) * (Float(k) + 0.5) / Float(gates)).rounded())
                let g = Swift.max(a0, Swift.min(a1 - 2, centre - 1 + (gates == 1 ? s.int(3) - 1 : 0)))
                if let last = gateStarts.last, g < last + 2 { continue }
                gateStarts.append(g)
            }
        }
        // Panels of up to 3 m, a 2 m gate at each gate start.
        var segs: [(start: Int, len: Int, gate: Bool)] = []
        var cur = a0
        func fill(_ to: Int) { while cur < to { let len = Swift.min(3, to - cur); segs.append((cur, len, false)); cur += len } }
        for g in gateStarts { fill(g); segs.append((g, 2, true)); cur = g + 2 }
        fill(a1)
        let tints: [UInt8] = [CityTint.lightConcrete, CityTint.wall(7), CityTint.siding(10), CityTint.wall(2)]
        let tint = s.pick(tints)
        var made = 0
        for seg in segs {
            let mid = Float(seg.start) + Float(seg.len) * 0.5
            let x = horizontal ? mid : c, z = horizontal ? c : mid
            if s.nearDoor(x, z, 1.6 + Float(seg.len) * 0.5) || !s.onYard(x, z) { continue }
            let q = s.spot(x - f.x * 0.055, z - f.y * 0.055, t)
            let ok = seg.gate ? gate(q, width: 2, style: style, open: true) : fencePiece(q, style, Float(seg.len), tint: tint)
            if ok { made += 1 }
        }
        return made
    }

    /// Fences round a rectangle (whole-metre cells), front faces outward, skipping the `open` sides, with a gate on each side listed in `gates`.
    @discardableResult
    static func fenceYard(_ s: Site, rect: WRect, style: FenceStyle, open: Set<Side> = [], gates: Set<Side> = [.south]) -> Int {
        let x0 = rect.x0.rounded(.down), x1 = rect.x1.rounded(.up), z0 = rect.z0.rounded(.down), z1 = rect.z1.rounded(.up)
        guard x1 - x0 >= 2, z1 - z0 >= 2 else { return 0 }
        var made = 0
        func g(_ side: Side) -> Int { gates.contains(side) ? 1 : 0 }
        if !open.contains(.north) { made += fenceLine(s, from: float2(x0, z0 + 0.5), to: float2(x1, z0 + 0.5), style: style, gates: g(.north), facing: 2) }
        if !open.contains(.south) { made += fenceLine(s, from: float2(x0, z1 - 0.5), to: float2(x1, z1 - 0.5), style: style, gates: g(.south), facing: 0) }
        let vz0 = open.contains(.north) ? z0 : z0 + 1, vz1 = open.contains(.south) ? z1 : z1 - 1
        if !open.contains(.west) { made += fenceLine(s, from: float2(x0 + 0.5, vz0), to: float2(x0 + 0.5, vz1), style: style, gates: g(.west), facing: 1) }
        if !open.contains(.east) { made += fenceLine(s, from: float2(x1 - 0.5, vz0), to: float2(x1 - 0.5, vz1), style: style, gates: g(.east), facing: 3) }
        return made
    }

    static func randomFence(_ s: Site) -> FenceStyle {
        let r = s.range(0, 1)
        return r < 0.3 ? .picket : r < 0.55 ? .privacy : r < 0.75 ? .vinyl : r < 0.87 ? .chainLink : .ranch
    }

    // MARK: themed scatter

    private static func screen(_ s: Site, _ out: inout [Item]) {
        let tint = s.pick([CityTint.lightConcrete, CityTint.wall(7), CityTint.siding(10)])
        out.append((3, 0.11, false, { privacyFence($0, length: 3, height: 1.8, tint: tint) }))
    }

    /// The pieces of a theme, biggest first; `near` ones go close to the first piece placed.
    static func items(_ theme: Theme, _ s: Site) -> [Item] {
        var out: [Item] = []
        func add(_ w: Float, _ d: Float, near: Bool = false, _ b: @escaping (Placer) -> Bool) { out.append((w, d, near, b)) }
        let umbrella = s.pick(paint + [CityTint.burntOrange])
        let shedTint = s.pick([CityTint.lightConcrete, CityTint.wall(7), CityTint.siding(10)])
        switch theme {
        case .cookout:
            if s.chance(0.5) { add(4, 3.6) { pergolaPatio($0) } } else { add(3.2, 3.2) { patioSet($0, canopy: umbrella) } }
            switch s.int(4) {
            case 0: add(3.1, 1.5, near: true) { outdoorKitchen($0) }
            case 1: add(3.6, 0.9, near: true) { smoker($0) }
            case 2: add(2.4, 0.7, near: true) { grill($0) }
            default: add(2.2, 0.7, near: true) { kettleGrill($0) }
            }
            if s.chance(0.6) { add(2.4, 0.7, near: true) { grill($0) } }
            add(2.7, 0.8) { binRow($0, count: 2) }
            screen(s, &out)
            if s.chance(0.5) { add(3.4, 1.0) { hammock($0) } }
        case .kids:
            add(3.0, 3.0) { trampoline($0) }
            add(3.8, 2.2) { swingSet($0) }
            add(1.6, 2.7, near: true) { slide($0) }
            add(2.0, 1.4) { basketballHoop($0) }
            add(1.0, 1.2) { dogHouse($0) }
            add(0.8, 1.5) { wheelbarrow($0) }
            screen(s, &out)
        case .garden:
            add(2.7, 2.3) { shed($0, tint: shedTint) }
            for i in 0..<3 { add(2.4, 1.0, near: true) { gardenBed($0, variant: i) } }
            add(2.0, 0.7) { firewoodRack($0) }
            add(4.0, 1.0) { clothesline($0) }
            add(0.8, 1.5) { wheelbarrow($0) }
            add(0.6, 0.6, near: true) { birdbath($0) }
            add(1.2, 0.4) { flamingos($0) }
            screen(s, &out)
        case .pool:
            if s.chance(0.7) { add(6, 3.4) { pool($0) } } else { add(4.5, 5.3) { aboveGroundPool($0) } }
            add(0.9, 2.0, near: true) { sunLounger($0, towel: umbrella) }
            add(0.9, 2.0, near: true) { sunLounger($0, towel: umbrella) }
            add(3.2, 3.2, near: true) { patioSet($0, canopy: umbrella) }
            add(2.2, 2.9) { hotTub($0, round: s.chance(0.5)) }
            add(2.4, 0.7) { grill($0) }
            screen(s, &out)
            add(2.4, 1.0, near: true) { gardenBed($0, variant: 1) }
        case .relax:
            add(4.4, 3.1) { loungeSet($0) }
            add(3.2, 3.2, near: true) { firePit($0) }
            add(3.4, 1.0) { hammock($0) }
            add(3.6, 3.2) { pergola($0) }
            add(2.2, 2.9) { hotTub($0) }
            add(0.6, 0.6, near: true) { birdbath($0) }
            add(1.2, 0.4) { flamingos($0) }
            screen(s, &out)
            add(2.4, 1.0, near: true) { gardenBed($0, variant: 2) }
        case .workshop:
            if s.chance(0.4) { add(3.4, 5.5) { carport($0) } }
            add(2.7, 2.3) { shed($0, tint: shedTint) }
            add(2.0, 1.4) { metalShed($0) }
            add(2.0, 0.7, near: true) { firewoodRack($0) }
            add(3.6, 0.9, near: true) { smoker($0) }
            add(2.7, 0.8) { binRow($0, count: 3) }
            add(0.8, 1.5) { wheelbarrow($0) }
            screen(s, &out)
        }
        return out
    }

    /// Tries to place each item inside `rect` (and inside the disc `radius` round its middle if `disc`), a few random spots each.
    @discardableResult
    static func scatter(_ s: Site, rect: WRect, items: [Item], disc: Float? = nil, tries: Int = 14) -> Int {
        var placed = 0
        var focus: float2?
        let mid = rect.center
        for it in items {
            for _ in 0..<tries {
                let turn = s.int(4)
                let (w, d) = turn % 2 == 0 ? (it.w, it.d) : (it.d, it.w)
                var x: Float, z: Float
                if it.near, let f = focus {
                    let a = s.range(0, 2 * .pi), dist = s.range(1.5, 5.5)
                    x = f.x + cos(a) * dist
                    z = f.y + sin(a) * dist
                } else {
                    guard rect.x1 - rect.x0 > w + 0.5, rect.z1 - rect.z0 > d + 0.5 else { break }
                    x = s.range(rect.x0 + w * 0.5 + 0.25, rect.x1 - w * 0.5 - 0.25)
                    z = s.range(rect.z0 + d * 0.5 + 0.25, rect.z1 - d * 0.5 - 0.25)
                }
                guard x - w * 0.5 >= rect.x0, x + w * 0.5 <= rect.x1, z - d * 0.5 >= rect.z0, z + d * 0.5 <= rect.z1 else { continue }
                if let r = disc, length(float2(x, z) - mid) > r { continue }
                if put(s, x, z, turn: turn, w: it.w, d: it.d, it.build) {
                    placed += 1
                    if focus == nil { focus = float2(x, z) }
                    break
                }
            }
        }
        return placed
    }

    @discardableResult
    static func backyard(_ s: Site, rect: WRect, theme: Theme? = nil) -> Int {
        let area = (rect.x1 - rect.x0) * (rect.z1 - rect.z0)
        guard area > 12 else { return 0 }
        let n = Swift.max(1, Swift.min(5, Int(area / 90 * s.density) + 1))
        var themes = Theme.allCases
        var chosen: [Theme] = []
        if let t = theme { chosen.append(t); themes.removeAll { $0 == t } }
        while chosen.count < n && !themes.isEmpty { chosen.append(themes.remove(at: s.int(themes.count))) }
        var placed = 0
        for t in chosen { placed += scatter(s, rect: rect, items: items(t, s)) }
        return placed
    }

    // MARK: houses

    /// The side of a building a door is on, as a unit direction out of it.
    private static func frontSide(_ r: BuildingRecord) -> (side: Side, out: float2) {
        let fp = r.footprint
        let door = r.doors.first ?? float3(r.center.x, 0, fp.z1)
        let d: [(Side, Float)] = [(.north, abs(door.z - fp.z0)), (.south, abs(door.z - fp.z1)), (.west, abs(door.x - fp.x0)), (.east, abs(door.x - fp.x1))]
        let side = d.min { $0.1 < $1.1 }!.0
        switch side {
        case .north: return (side, float2(0, -1))
        case .south: return (side, float2(0, 1))
        case .west: return (side, float2(-1, 0))
        case .east: return (side, float2(1, 0))
        }
    }

    /// The front of a house: garden beds either side of the walk, a mailbox out by the street, bins and a hoop at the corners, flamingos. Keeps 2.6 m round every door.
    @discardableResult
    static func frontYard(_ s: Site, house r: BuildingRecord) -> Int {
        let fp = r.footprint
        let (_, f) = frontSide(r)
        let a = float2(-f.y, f.x)
        let turn = Placer.turn(facing: f)
        let door = r.doors.first ?? float3(r.center.x, 0, fp.z1)
        let mid = r.center
        let ext = abs(f.x) > 0.5 ? (fp.x1 - fp.x0) * 0.5 : (fp.z1 - fp.z0) * 0.5
        let half = abs(f.x) > 0.5 ? (fp.z1 - fp.z0) * 0.5 : (fp.x1 - fp.x0) * 0.5
        let base = mid + f * ext
        let doorA = dot(float2(door.x, door.z) - mid, a)
        var placed = 0
        // Beds along the wall either side of the door.
        var variant = s.int(3)
        for sign: Float in [-1, 1] {
            for k in 0..<2 {
                let off = doorA + sign * (3.4 + Float(k) * 2.9)
                guard abs(off) < half - 1.4 else { continue }
                let c = base + a * off + f * 0.85
                if put(s, c.x, c.y, turn: turn, w: 2.4, d: 1.0, door: 1.8, { gardenBed($0, variant: variant % 3) }) { placed += 1; variant += 1 }
            }
        }
        // A mailbox out by the street: the furthest lawn it fits on, to one side of the walk.
        let side: Float = s.chance(0.5) ? 1 : -1
        for dist in [9.0, 8.0, 7.0, 6.0, 5.0, 4.0] as [Float] {
            let c = base + a * (doorA + side * 3.6) + f * dist
            if put(s, c.x, c.y, turn: turn, w: 0.5, d: 0.6, door: 3, { mailbox($0, brick: s.chance(0.3)) }) { placed += 1; break }
        }
        // Bins and a hoop at the corners.
        let c1 = base + a * (-side * (half + 1.4)) + f * 1.3
        if put(s, c1.x, c1.y, turn: turn, w: 2.0, d: 0.8, { binRow($0, count: 2 + s.int(2)) }) { placed += 1 }
        let c2 = base + a * (side * (half + 2.2)) + f * 2.4
        if s.chance(0.5 * s.density), put(s, c2.x, c2.y, turn: turn, w: 2.0, d: 1.4, { basketballHoop($0) }) { placed += 1 }
        let c3 = base + a * (doorA - side * 4.2) + f * 2.4
        if s.chance(0.6 * s.density), put(s, c3.x, c3.y, turn: turn, w: 1.2, d: 0.4, { flamingos($0) }) { placed += 1 }
        return placed
    }

    /// The ground behind a house, `depth` metres deep, a little wider than the house.
    static func backRect(_ r: BuildingRecord, depth: Float = 10) -> WRect {
        let fp = r.footprint
        let (_, f) = frontSide(r)
        let b = -f
        if b.y > 0.5 { return WRect(fp.x0 - 2, fp.x1 + 2, fp.z1 + 0.5, fp.z1 + 0.5 + depth) }
        if b.y < -0.5 { return WRect(fp.x0 - 2, fp.x1 + 2, fp.z0 - 0.5 - depth, fp.z0 - 0.5) }
        if b.x > 0.5 { return WRect(fp.x1 + 0.5, fp.x1 + 0.5 + depth, fp.z0 - 2, fp.z1 + 2) }
        return WRect(fp.x0 - 0.5 - depth, fp.x0 - 0.5, fp.z0 - 2, fp.z1 + 2)
    }

    /// A whole house yard: a fence round the back and sides (most of the time, with a gate), a porch, deck or pergola patio on the
    /// back wall, sometimes a carport on a side wall, a themed backyard, and the front yard. Doors stay clear; the front is open.
    @discardableResult
    static func dressHouseYard(_ s: Site, house r: BuildingRecord) -> Int {
        let fp = r.footprint
        let (frontSideValue, f) = frontSide(r)
        let b = -f
        let backTurn = Placer.turn(facing: b)
        var placed = 0
        var rect = backRect(r)
        // The back fence.
        if s.chance(0.6 * s.density) {
            let backSide: Side = b.y > 0.5 ? .south : b.y < -0.5 ? .north : b.x > 0.5 ? .east : .west
            var open: Set<Side> = [frontSideValue]
            if s.chance(0.3) { open.insert(backSide) }
            placed += fenceYard(s, rect: rect, style: randomFence(s), open: open, gates: [backSide])
            rect = rect.inset(1.2)
        } else {
            rect = rect.inset(0.8)
        }
        // Something against the back wall.
        let mid = r.center
        let ext = abs(b.x) > 0.5 ? (fp.x1 - fp.x0) * 0.5 : (fp.z1 - fp.z0) * 0.5
        let a = float2(-b.y, b.x)
        let wall = mid + b * ext
        switch (s.chance(s.density) ? s.int(4) : 3) {
        case 0:
            let c = wall + b * (0.2 + 1.3) + a * s.range(-1.5, 1.5)
            if put(s, c.x, c.y, turn: backTurn, w: 4.0, d: 2.6, { porch($0) }) { placed += 1 }
        case 1:
            let c = wall + b * (0.2 + 1.9) + a * s.range(-1.5, 1.5)
            if put(s, c.x, c.y, turn: backTurn, w: 4.5, d: 3.9, { deck($0) }) { placed += 1 }
        case 2:
            let c = wall + b * (0.2 + 1.8) + a * s.range(-1.5, 1.5)
            if put(s, c.x, c.y, turn: backTurn, w: 4.0, d: 3.6, { pergolaPatio($0) }) { placed += 1 }
        default: break
        }
        // A carport on a side wall, at the middle of it.
        if s.chance(0.35 * s.density) {
            let sideDir = s.chance(0.5) ? a : -a
            let sideExt = abs(sideDir.x) > 0.5 ? (fp.x1 - fp.x0) * 0.5 : (fp.z1 - fp.z0) * 0.5
            let c = mid + sideDir * (sideExt + 0.2 + 2.75) + b * s.range(-1, 1)
            if put(s, c.x, c.y, turn: Placer.turn(facing: sideDir), w: 3.4, d: 5.5, { carport($0) }) { placed += 1 }
        }
        placed += backyard(s, rect: rect)
        placed += frontYard(s, house: r)
        return placed
    }

    /// A vignette round a point: one theme's pieces within `radius`.
    @discardableResult
    static func cluster(_ s: Site, at c: float2, radius: Float, theme: Theme? = nil) -> Int {
        let t = theme ?? Theme.allCases[s.int(Theme.allCases.count)]
        let rect = WRect(c.x - radius, c.x + radius, c.y - radius, c.y + radius)
        return scatter(s, rect: rect, items: items(t, s), disc: radius)
    }

    /// Mailboxes (and bins) along a kerb from `from` to `to`, about every `spacing` metres, facing `facing` (the street side).
    @discardableResult
    static func curbside(_ s: Site, from: float2, to: float2, facing: Int? = nil, spacing: Float = 14) -> Int {
        let horizontal = abs(to.x - from.x) >= abs(to.y - from.y)
        let t = ((facing ?? (horizontal ? 0 : 1)) % 4 + 4) % 4
        let len = length(to - from)
        guard len > 1 else { return 0 }
        let dir = (to - from) / len
        var placed = 0
        var d = s.range(1.5, Swift.min(spacing, len))
        while d < len {
            let c = from + dir * d
            if put(s, c.x, c.y, turn: t, w: 0.5, d: 0.6, door: 2, { mailbox($0, brick: s.chance(0.25)) }) { placed += 1 }
            if s.chance(0.5) {
                let c2 = from + dir * (d + 2.2)
                if put(s, c2.x, c2.y, turn: t, w: 2.0, d: 0.8, door: 2, { binRow($0, count: 1 + s.int(3)) }) { placed += 1 }
            }
            d += spacing * s.range(0.7, 1.3)
        }
        return placed
    }

    /// An apartment-style pool court: chain-link fence with a gate, a pool in the middle, loungers down both long sides, parasol tables
    /// and a hot tub or flower beds at the ends. Copes with any rectangle from about 11 x 9 m up; smaller ones just get the fence and a few pieces.
    @discardableResult
    static func poolCourt(_ s: Site, rect: WRect) -> Int {
        var placed = fenceYard(s, rect: rect, style: .chainLink, gates: [.south, .north])
        let inner = rect.inset(1.2)
        let wide = inner.x1 - inner.x0 >= inner.z1 - inner.z0
        let longLen = wide ? inner.x1 - inner.x0 : inner.z1 - inner.z0
        let shortLen = wide ? inner.z1 - inner.z0 : inner.x1 - inner.x0
        let c = inner.center
        let ax = wide ? float2(1, 0) : float2(0, 1)
        let nx = float2(-ax.y, ax.x)
        let pw = Swift.min(longLen - 5.5, 9), pd = Swift.min(shortLen - 5.0, 4.6)
        var poolOK = false
        if pw >= 4.5 && pd >= 2.6 {
            // The pool piece is width along its u axis: u is x when not turned, z when turned once.
            poolOK = put(s, c.x, c.y, turn: wide ? 0 : 1, w: pw, d: pd, { pool($0, width: pw, depth: pd) })
            if poolOK { placed += 1 }
        }
        let off = poolOK ? pd * 0.5 + 0.6 + 1.2 : shortLen * 0.5 - 1.5
        // Loungers: heads to the outside, along both long sides.
        for side: Float in [-1, 1] {
            var t = -pw * 0.5 + 0.9
            while t < pw * 0.5 - 0.4 {
                if s.chance(0.85) {
                    let p = c + nx * (side * off) + ax * t
                    if put(s, p.x, p.y, turn: Placer.turn(facing: -nx * side), w: 0.9, d: 2.0, door: 1.5, { sunLounger($0, towel: s.pick(paint)) }) { placed += 1 }
                }
                t += 1.35
            }
        }
        // Parasol tables and extras at the ends.
        for end: Float in [-1, 1] {
            let p = c + ax * (end * (longLen * 0.5 - 2.4))
            if s.chance(0.8), put(s, p.x, p.y, turn: 0, w: 3.2, d: 3.2, { patioSet($0, canopy: s.pick(paint)) }) { placed += 1 }
        }
        let p2 = c + ax * (longLen * 0.5 - 1.2) + nx * (shortLen * 0.5 - 1.0)
        if s.chance(0.5), put(s, p2.x, p2.y, turn: Placer.turn(facing: -nx), w: 2.2, d: 2.9, { hotTub($0, round: true) }) { placed += 1 }
        placed += scatter(s, rect: inner, items: [(2.4, 1.0, false, { gardenBed($0, variant: 1) }), (2.4, 1.0, false, { gardenBed($0, variant: 2) }),
                                                   (3.0, 0.11, false, { privacyFence($0, length: 3) })], tries: 10)
        return placed
    }

    // MARK: public entry points

    /// A fence along a line (see `fenceLine`), through the context.
    @discardableResult
    static func fenceLine(_ ctx: DecorContext, from: float2, to: float2, style: FenceStyle = .picket, gates: Int = 1, facing: Int? = nil) -> Int {
        fenceLine(Site(ctx), from: from, to: to, style: style, gates: gates, facing: facing)
    }

    /// A fence round a lot (see `fenceYard`).
    @discardableResult
    static func fenceYard(_ ctx: DecorContext, rect: WRect, style: FenceStyle = .picket, open: Set<Side> = [], gates: Set<Side> = [.south]) -> Int {
        fenceYard(Site(ctx), rect: rect, style: style, open: open, gates: gates)
    }

    /// Fills a rectangle of open ground with themed backyard pieces (see `backyard`).
    @discardableResult
    static func backyard(_ ctx: DecorContext, rect: WRect, theme: Theme? = nil, density: Float = 1) -> Int { backyard(Site(ctx, density: density), rect: rect, theme: theme) }

    /// Front yard of a house (see `frontYard`).
    @discardableResult
    static func frontYard(_ ctx: DecorContext, house: BuildingRecord, density: Float = 1) -> Int { frontYard(Site(ctx, density: density), house: house) }

    /// The whole yard of a house (see `dressHouseYard`).
    @discardableResult
    static func dressHouseYard(_ ctx: DecorContext, house: BuildingRecord, density: Float = 1) -> Int { dressHouseYard(Site(ctx, density: density), house: house) }

    /// One themed vignette within `radius` of a point (see `cluster`).
    @discardableResult
    static func cluster(_ ctx: DecorContext, at: float2, radius: Float, theme: Theme? = nil) -> Int { cluster(Site(ctx), at: at, radius: radius, theme: theme) }

    /// Mailboxes and bins along a kerb (see `curbside`).
    @discardableResult
    static func curbside(_ ctx: DecorContext, from: float2, to: float2, facing: Int? = nil, spacing: Float = 14) -> Int {
        curbside(Site(ctx), from: from, to: to, facing: facing, spacing: spacing)
    }

    /// A fenced pool court with loungers and tables (see `poolCourt`).
    @discardableResult
    static func poolCourt(_ ctx: DecorContext, rect: WRect) -> Int { poolCourt(Site(ctx), rect: rect) }
}

// MARK: - gallery

extension KitYard {
    /// A stretch of house wall behind a piece that hangs off one (back at v = 0).
    private static func backdrop(_ p: Placer, _ width: Float, height: Float = 3.4) {
        p.box(-width * 0.5, width * 0.5, -0.4, 0, 0, height, .plaster, tint: CityTint.wall(1), solid: false)
    }

    /// A Site that builds in a gallery slot: x/z are world, the slot placer supplies the area and the ground height.
    private static func site(_ g: DecorGallery, _ p: Placer, doors: [float3] = []) -> Site {
        Site(ctx: g.context, spot: { x, z, t in
            var q = p
            q.origin = float3(x, p.origin.y, z)
            q.facing = t
            return q
        }, doors: DoorIndex(doors), real: false)
    }

    private static func slotRect(_ p: Placer, _ w: Float, _ d: Float) -> WRect {
        WRect(p.origin.x - w * 0.5, p.origin.x + w * 0.5, p.origin.z, p.origin.z + d)
    }

    /// `YARD_ONLY=pieces` shows just the pieces, `YARD_ONLY=arr` just the arrangements, `YARD_ONLY=<slot name>` just that arrangement (so its aerial
    /// picture, row1.png, is close), `YARD_ONLY=real` dresses real houses of the map and reports boxes and door clearance. `YARD_COUNT=1` prints box counts per slot.
    static func showcase(_ g: DecorGallery) {
        let only = ProcessInfo.processInfo.environment["YARD_ONLY"]
        if only == "real" {
            let ctx = g.context
            let houses = g.b.records.filter { $0.purpose == .house }
            let start = g.b.city.boxes.count
            var placed = 0
            var used = 0
            let t0 = Date()
            for r in houses.prefix(300) { placed += dressHouseYard(ctx, house: r); used += 1 }
            print("YARD real: \(houses.count) houses, \(used) dressed, \(placed) pieces, \(ctx.boxesAdded) boxes, \(ctx.propsAdded) props, \(Date().timeIntervalSince(t0)) s")
            let doors = g.b.records.flatMap { $0.doors }
            var bad = 0
            for bx in g.b.city.boxes[start...] where bx.flags & CityBox.solid != 0 && bx.flags & CityBox.hidden == 0 {
                for d in doors where bx.min.x < d.x + 1.5 && bx.max.x > d.x - 1.5 && bx.min.z < d.z + 1.5 && bx.max.z > d.z - 1.5 && bx.min.y < d.y + 2.2 { bad += 1; if bad < 6 { print("  near a door: \(bx.mat) \(bx.min) \(bx.max) door \(d)") } }
            }
            print("YARD real: \(bad) solid boxes within 1.5 m of a door")
            return
        }
        if only == nil || only == "pieces" { showcasePieces(g) }
        if only != "pieces" { showcaseArrangements(g, only: only == "arr" ? nil : only) }
    }

    private static func showcasePieces(_ g: DecorGallery) {
        var lastName = "", lastCount = 0, lastBeams = 0
        let counting = ProcessInfo.processInfo.environment["YARD_COUNT"] != nil
        func check() {
            guard !lastName.isEmpty else { return }
            let n = g.b.city.boxes.count - lastCount
            if n < 2 { print("YARD gallery: \(lastName) built nothing (slot too small?)") }
            if counting { print("YARD count \(lastName): \(n) boxes, \(g.b.city.beams.count - lastBeams) beams") }
        }
        func slot(_ name: String, _ w: Float, _ d: Float) -> Placer {
            check()
            lastName = name
            lastCount = g.b.city.boxes.count
            lastBeams = g.b.city.beams.count
            return g.slot(name, width: w, depth: d, indoor: false)
        }

        // Fences, in runs so the joints show.
        for (name, style) in [("privacy_fence", FenceStyle.privacy), ("vinyl_fence", .vinyl), ("picket_fence", .picket), ("chain_link_fence", .chainLink), ("ranch_fence", .ranch)] {
            let p = slot(name, 6.6, 1.4)
            for u: Float in [-1.5, 1.5] { _ = fencePiece(p.moved(u, 0.5), style, 3, tint: CityTint.lightConcrete) }
        }
        for (name, style, open) in [("gate_picket_open", FenceStyle.picket, true), ("gate_privacy_closed", .privacy, false), ("gate_chain_open", .chainLink, true), ("gate_ranch_closed", .ranch, false)] {
            let p = slot(name, 6.4, 2.4)
            _ = fencePiece(p.moved(-2, 0.3), style, 2, tint: CityTint.lightConcrete)
            gate(p.moved(0, 0.3), width: 2, style: style, open: open)
            _ = fencePiece(p.moved(2, 0.3), style, 2, tint: CityTint.lightConcrete)
        }
        do { let p = slot("estate_gate", 5.0, 2.4); estateGate(p.moved(0, 0.2)) }
        do { let p = slot("mailboxes", 3.4, 1.2); mailbox(p.moved(-0.9, 0.3)); mailbox(p.moved(0.9, 0.3), brick: true, tint: CityTint.burntOrange) }

        // Buildings.
        do { let p = slot("shed", 3.2, 2.9); shed(p.moved(0, 0.3)) }
        do { let p = slot("metal_shed", 2.4, 2.0); metalShed(p.moved(0, 0.3)) }
        do { let p = slot("porch", 5.6, 3.0); backdrop(p, 5.6); porch(p.moved(0, 0.2), width: 5.0) }
        do { let p = slot("deck", 5.0, 4.6); backdrop(p, 5.0); deck(p.moved(0, 0.2)) }
        do { let p = slot("pergola", 4.0, 3.6); pergola(p.moved(0, 0.2)) }
        do { let p = slot("pergola_patio", 4.4, 4.3); pergolaPatio(p.moved(0, 0.2)) }
        do { let p = slot("carport", 4.2, 6.3); backdrop(p, 4.2, height: 4.0); carport(p.moved(0, 0.2)) }

        // Patio, grills.
        do { let p = slot("patio_set", 3.6, 3.5); patioSet(p.moved(0, 0.2)) }
        do { let p = slot("lounge_set", 4.8, 3.4); backdrop(p, 4.8); loungeSet(p.moved(0, 0.2)) }
        do { let p = slot("sun_loungers", 3.2, 2.3); sunLounger(p.moved(-0.9, 0.2)); sunLounger(p.moved(0.9, 0.2), towel: CityTint.burntOrange) }
        do { let p = slot("grills", 6.0, 1.3); grill(p.moved(-1.75, 0.2)); kettleGrill(p.moved(1.5, 0.2)) }
        do { let p = slot("smoker", 3.4, 1.3); smoker(p.moved(-0.35, 0.2)) }
        do { let p = slot("outdoor_kitchen", 3.6, 1.9); backdrop(p, 3.6); outdoorKitchen(p.moved(0, 0.2)) }

        // Play.
        do { let p = slot("trampoline", 3.4, 3.4); trampoline(p.moved(0, 0.2)) }
        do { let p = slot("swing_set", 4.2, 2.6); swingSet(p.moved(0, 0.2)) }
        do { let p = slot("slide", 2.0, 3.0); slide(p.moved(0, 0.2)) }
        do { let p = slot("basketball_hoop", 2.4, 1.8); basketballHoop(p.moved(0, 0.2)) }
        do { let p = slot("dog_house", 1.6, 1.6); dogHouse(p.moved(0, 0.2)) }

        // Water.
        do { let p = slot("pool", 7.4, 4.5); pool(p.moved(0, 0.2), width: 7, depth: 4.2) }
        do { let p = slot("above_ground_pool", 4.9, 5.6); aboveGroundPool(p.moved(0, 0.2)) }
        do { let p = slot("hot_tubs", 6.2, 3.3); hotTub(p.moved(-1.8, 0.2)); hotTub(p.moved(1.8, 0.2), round: true) }

        // Garden.
        do { let p = slot("garden_beds", 6.0, 3.0)
            gardenBed(p.moved(-1.45, 0.2), variant: 0); gardenBed(p.moved(1.45, 0.2), variant: 1); gardenBed(p.moved(0, 1.8), variant: 2) }
        do { let p = slot("garden_bits", 6.4, 1.8); birdbath(p.moved(-2.5, 0.3)); flamingos(p.moved(-0.9, 0.5)); wheelbarrow(p.moved(1.0, 0.2)); binRow(p.moved(2.6, 0.3), count: 1) }
        do { let p = slot("clothesline", 4.4, 1.4); clothesline(p.moved(0, 0.2)) }
        do { let p = slot("fire_pit", 3.6, 3.5); firePit(p.moved(0, 0.2)) }
        do { let p = slot("firewood_rack", 2.4, 1.2); firewoodRack(p.moved(0, 0.2)) }
        do { let p = slot("bin_row", 2.6, 1.2); binRow(p.moved(0, 0.2)) }
        do { let p = slot("hammock", 3.8, 1.4); hammock(p.moved(0, 0.2)) }
        check()
    }

    private static func showcaseArrangements(_ g: DecorGallery, only: String?) {
        let counting = ProcessInfo.processInfo.environment["YARD_COUNT"] != nil
        var lastName = "", lastCount = 0, lastBeams = 0
        func check() {
            if counting && !lastName.isEmpty { print("YARD count \(lastName): \(g.b.city.boxes.count - lastCount) boxes, \(g.b.city.beams.count - lastBeams) beams") }
            lastName = ""
        }
        func slot(_ name: String, _ w: Float, _ d: Float) -> Placer? {
            if let o = only, o != name { return nil }
            check()
            lastName = name
            lastCount = g.b.city.boxes.count
            lastBeams = g.b.city.beams.count
            return g.slot(name, width: w, depth: d, indoor: false)
        }
        if let p = slot("fence_lines", 18, 16) {
            let s = site(g, p)
            let r = slotRect(p, 18, 16)
            for (i, style) in FenceStyle.allCases.enumerated() {
                let z = r.z0 + 1.5 + Float(i) * 3
                fenceLine(s, from: float2(r.x0 + 1, z), to: float2(r.x1 - 1, z), style: style, gates: 1, facing: 0)
            }
        }
        for t in Theme.allCases {
            guard let p = slot("backyard_\(t)", 18, 14) else { continue }
            let s = site(g, p)
            let r = slotRect(p, 18, 14)
            fenceYard(s, rect: r, style: .privacy, gates: [.south])
            backyard(s, rect: r.inset(1.5), theme: t)
        }
        for (name, doorSouth) in [("house_yard", true), ("house_yard_back", false)] {
            guard let p = slot(name, 26, 34) else { continue }
            // A mock house: a box with a door on one wall, on the usual record.
            let w: Float = 26, d: Float = 34
            let r = slotRect(p, w, d)
            let hx0 = r.x0 + 7, hx1 = r.x0 + 19, hz0 = r.z0 + 13, hz1 = r.z0 + 21
            var spec = BuildingSpec(x0: hx0, x1: hx1, z0: hz0, z1: hz1)
            spec.floors = 1
            spec.facade = .house
            spec.doors = [doorSouth ? .south : .north]
            let door = float3((hx0 + hx1) * 0.5, p.origin.y, doorSouth ? hz1 : hz0)
            let rec = BuildingRecord(id: -1, spec: spec, base: p.origin.y, fh: 3.0, alongX: true, inner: DRect(hx0, hx1, hz0, hz1), roofY: p.origin.y + 3,
                                     roofKeepClear: [], stairZone: nil, doors: [door])
            p.b.box(hx0, hx1, hz0, hz1, p.origin.y, p.origin.y + 3.2, .plaster, tint: CityTint.siding(1))
            p.b.box(hx0 - 0.3, hx1 + 0.3, hz0 - 0.3, hz1 + 0.3, p.origin.y + 3.2, p.origin.y + 4.8, .roof, tint: CityTint.tar, shape: .gableX)
            let dz = doorSouth ? hz1 : hz0 - 0.04
            p.b.box(door.x - 0.5, door.x + 0.5, dz, dz + 0.04, p.origin.y, p.origin.y + 2.1, .wood, tint: CityTint.wall(11))
            let s = site(g, p, doors: rec.doors)
            p.area?.claim(WRect(hx0 - 0.3, hx1 + 0.3, hz0 - 0.3, hz1 + 0.3), y: p.origin.y)
            dressHouseYard(s, house: rec)
        }
        if let p = slot("pool_court", 24, 18) {
            poolCourt(site(g, p), rect: slotRect(p, 24, 18))
        }
        if let p = slot("curbside", 40, 5) {
            let r = slotRect(p, 40, 5)
            curbside(site(g, p), from: float2(r.x0 + 1, r.z0 + 1.5), to: float2(r.x1 - 1, r.z0 + 1.5), facing: 0, spacing: 8)
        }
        for t in [Theme.kids, .cookout] {
            guard let p = slot("cluster_\(t)", 14, 14) else { continue }
            let r = slotRect(p, 14, 14)
            cluster(site(g, p), at: r.center, radius: 6.5, theme: t)
        }
        check()
    }
}
