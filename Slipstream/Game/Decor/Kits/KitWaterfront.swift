import Foundation
import simd

/// Kit: waterfront. The water's edge and wild ground: docks, boardwalks, kayak racks, a boathouse, lifeguard stand, rock piles, fallen logs, creek crossings, ruins.
/// Catalog page: `Docs/decor/kit-waterfront.md`.
///
/// Conventions: every piece reserves its own footprint and builds only if it fits. Back at v = 0, facing +v, centred on
/// u = 0 unless the catalog says otherwise. Pieces that reach over water (docks, bridges, stepping stones, the diving
/// board) reserve only their land stub (the first couple of metres, from v = 0): put v = 0 on the bank, facing the
/// water; the part over the water is not checked. All pieces here are outdoor (`solid | small`) except the boathouse,
/// which is a landmark and is drawn from far (`solid`).
enum KitWaterfront: DecorKit {
    static let name = "waterfront"

    /// Which long edges of a boardwalk get a railing (back is the v = 0 edge, front the far edge).
    enum Rail { case none, back, front, both }

    // MARK: palette

    static let wetWood: UInt8 = 0
    static let greyWood: UInt8 = CityTint.darkConcrete
    static let newWood: UInt8 = CityTint.lightConcrete
    /// Kayak and boat paint: orange, green, teal, yellow, blue, red.
    static let paints: [UInt8] = [CityTint.burntOrange, 49, 53, 33, 48, CityTint.granite]
    static let stoneTints: [UInt8] = [0, CityTint.darkConcrete, CityTint.lightConcrete, CityTint.mud]
    static let rockMat: CityMat = .rock

    /// Forward and right of a quarter turn, as `Placer` has them.
    static let fwd: [float2] = [float2(0, 1), float2(-1, 0), float2(0, -1), float2(1, 0)]
    static let rgt: [float2] = [float2(1, 0), float2(0, 1), float2(-1, 0), float2(0, -1)]

    static func rng(_ seed: UInt64) -> SplitMix {
        var r = SplitMix(seed &* 0x2545_F491_4F6C_DD1D &+ 0x57A7E5)
        _ = r.next()
        return r
    }

    /// How far below the deck the piles go: into the water at the shore (or the gallery's platform).
    static func waterDrop(_ p: Placer) -> Float {
        if p.origin.y > 100 { return -0.9 }
        return max(-4, min(-0.7, p.b.city.waterLevel - 1.2 - p.origin.y))
    }

    // MARK: shared bits

    /// A railing along a straight run (along u or along v): posts, a mid rail, and a solid top rail to lean on and hide
    /// behind (`h` above `y`).
    private static func railRun(_ p: Placer, _ u0: Float, _ v0: Float, _ u1: Float, _ v1: Float, y: Float, h: Float = 0.95, tint: UInt8) {
        let alongU = abs(u1 - u0) >= abs(v1 - v0)
        let len = alongU ? abs(u1 - u0) : abs(v1 - v0)
        let n = max(1, Int((len / 2.0).rounded(.up)))
        for i in 0...n {
            let t = Float(i) / Float(n)
            let u = u0 + (u1 - u0) * t, v = v0 + (v1 - v0) * t
            p.box(u - 0.05, u + 0.05, v - 0.05, v + 0.05, y, y + h, .wood, tint: tint, solid: false)
        }
        let lo = min(u0, u1), hi = max(u0, u1), vlo = min(v0, v1), vhi = max(v0, v1)
        let ex: Float = alongU ? 0.05 : 0.06, ez: Float = alongU ? 0.06 : 0.05
        p.box(lo - ex, hi + ex, vlo - ez, vhi + ez, y + h - 0.08, y + h, .wood, tint: tint)
        p.box(lo - ex * 0.4, hi + ex * 0.4, vlo - ez * 0.4, vhi + ez * 0.4, y + h * 0.45, y + h * 0.45 + 0.05, .wood, tint: tint, solid: false)
    }

    /// One kayak lying along u (or v) with its middle at (c.x, c.y), `y` up from the ground.
    private static func kayak(_ p: Placer, _ c: float2, y: Float, length: Float, alongU: Bool, tint: UInt8, solid: Bool = true) {
        func b(_ a0: Float, _ a1: Float, _ c0: Float, _ c1: Float, _ y0: Float, _ y1: Float, _ mat: CityMat, _ t: UInt8, _ shape: CityShape = .box) {
            if alongU {
                p.box(c.x + a0, c.x + a1, c.y + c0, c.y + c1, y + y0, y + y1, mat, tint: t, solid: solid, shape: shape)
            } else {
                p.box(c.x + c0, c.x + c1, c.y + a0, c.y + a1, y + y0, y + y1, mat, tint: t, solid: solid, shape: shape)
            }
        }
        let h = length * 0.5
        b(-h + 0.55, h - 0.55, -0.28, 0.28, 0, 0.2, .white, tint)
        b(h - 0.55, h, -0.17, 0.17, 0, 0.2, .white, tint, alongU ? .wedgeNX : .wedgeNZ)
        b(-h, -h + 0.55, -0.17, 0.17, 0, 0.2, .white, tint, alongU ? .wedgePX : .wedgePZ)
        b(-0.42, 0.42, -0.2, 0.2, 0.2, 0.28, .steel, CityTint.tar)
    }

    // MARK: docks and boardwalks

    /// A wooden dock reaching out from the bank: deck on piles. `v = 0` on land, running out over the water.
    /// Deck top 0.4 m above the bank. Reserves only the first `stub` metres unless `overWater` is false.
    @discardableResult
    static func dock(_ p: Placer, length: Float = 8, width: Float = 2.2, tHead: Bool = false, rails: Bool = false, lantern: Bool = true,
                     overWater: Bool = true, stub: Float = 2.0) -> Bool {
        let len = max(length, 3), w = max(width, 1.4), hw = w * 0.5
        let headW = tHead ? max(w * 2.2, 4.4) : w
        let headD: Float = tHead ? 2.0 : 0
        let fw = max(hw, headW * 0.5)
        if overWater {
            guard p.reserve(-hw, hw, 0, min(stub, len)) else { return false }
        } else {
            guard p.reserve(-fw, fw, 0, len) else { return false }
        }
        let top: Float = 0.4
        let drop = waterDrop(p)
        let mainEnd = len - headD
        // Deck boards in lengths, each a shade apart.
        var v: Float = 0
        var i = 0
        while v < mainEnd - 0.01 {
            let v1 = min(v + 2.2, mainEnd)
            p.box(-hw, hw, v, v1, top - 0.1, top, .wood, tint: i % 2 == 0 ? newWood : CityTint.lightConcrete)
            v = v1
            i += 1
        }
        if tHead { p.box(-headW * 0.5, headW * 0.5, mainEnd, len, top - 0.1, top, .wood, tint: CityTint.lightConcrete) }
        // Stringers under the deck, and piles down into the water.
        for s in [-1, 1] as [Float] {
            p.box(s * (hw - 0.3) - 0.07, s * (hw - 0.3) + 0.07, 0, mainEnd, top - 0.28, top - 0.1, .wood, tint: wetWood, solid: false)
        }
        var pv: Float = 0.5
        while pv < len - 0.25 {
            for s in [-1, 1] as [Float] {
                p.box(s * (hw - 0.12) - 0.1, s * (hw - 0.12) + 0.1, pv - 0.1, pv + 0.1, drop, top - 0.1, .wood, tint: wetWood, solid: false)
            }
            pv += 2.2
        }
        let tipU = headW * 0.5 - 0.14
        for s in [-1, 1] as [Float] {
            p.box(s * tipU - 0.1, s * tipU + 0.1, len - 0.3, len - 0.1, drop, top - 0.1, .wood, tint: wetWood, solid: false)
            // Tall corner posts at the tip, with a lantern on each.
            p.box(s * tipU - 0.07, s * tipU + 0.07, len - 0.27, len - 0.13, top, top + 0.95, .wood, tint: wetWood)
            if lantern { p.prop("wooden_lantern_01", s * tipU, len - 0.2, y: top + 1.0 + 0.16) }
        }
        if rails {
            railRun(p, -(hw - 0.06), 0.5, -(hw - 0.06), mainEnd, y: top, tint: wetWood)
            railRun(p, hw - 0.06, 0.5, hw - 0.06, mainEnd, y: top, tint: wetWood)
            if tHead { railRun(p, -headW * 0.5 + 0.2, len - 0.3, headW * 0.5 - 0.2, len - 0.3, y: top, tint: wetWood) }
        }
        return true
    }

    /// A raised plank walk along the shore or through a park. Centred on u = 0, runs along u, v = 0...`width`.
    /// Deck top 0.34 m (a step up from the ground).
    @discardableResult
    static func boardwalk(_ p: Placer, length: Float = 6, width: Float = 2.4, rail: Rail = .none, gap: Float = 0.45) -> Bool {
        let L = max(length, 1.5), W = max(width, 1.2), hl = L * 0.5
        guard p.reserve(-hl, hl, 0, W, gap: gap) else { return false }
        p.box(-hl + 0.05, hl - 0.05, 0.05, W - 0.05, 0, 0.26, .wood, tint: wetWood)
        var u = -hl
        var i = 0
        while u < hl - 0.01 {
            let u1 = min(u + 2.0, hl)
            p.box(u, u1, 0, W, 0.26, 0.34, .wood, tint: i % 2 == 0 ? newWood : CityTint.lightConcrete)
            u = u1
            i += 1
        }
        if rail == .back || rail == .both { railRun(p, -hl + 0.1, 0.1, hl - 0.1, 0.1, y: 0.34, tint: wetWood) }
        if rail == .front || rail == .both { railRun(p, -hl + 0.1, W - 0.1, hl - 0.1, W - 0.1, y: 0.34, tint: wetWood) }
        return true
    }

    /// A row of mooring posts joined by a sagging rope. Centred on u = 0, along u, v = 0...0.5.
    @discardableResult
    static func mooringPosts(_ p: Placer, count: Int = 3, spacing: Float = 2.2) -> Bool {
        let n = min(max(count, 2), 8)
        let half = Float(n - 1) * spacing * 0.5
        guard p.reserve(-half - 0.2, half + 0.2, 0, 0.5) else { return false }
        for k in 0..<n {
            let u = -half + Float(k) * spacing
            p.box(u - 0.16, u + 0.16, 0.1, 0.42, 0, 0.9, .wood, tint: wetWood, shape: .cylinder)
            p.box(u - 0.19, u + 0.19, 0.07, 0.45, 0.84, 0.92, .wood, tint: greyWood, solid: false, shape: .cylinder)
            if k > 0 {
                let a = u - spacing
                p.beam(float3(a, 0.7, 0.26), float3(a + spacing * 0.5, 0.52, 0.26), radius: 0.025, .linen, tint: CityTint.sand)
                p.beam(float3(a + spacing * 0.5, 0.52, 0.26), float3(u, 0.7, 0.26), radius: 0.025, .linen, tint: CityTint.sand)
            }
        }
        return true
    }

    /// A diving board on a concrete block with steps, at the water's edge. Block at v = 0.1...1.3, the board runs out
    /// to `length` over the water. Reserves the block and steps only. Top of the block 1.0 m.
    @discardableResult
    static func divingBoard(_ p: Placer, length: Float = 4.0, tint: UInt8 = CityTint.lightConcrete) -> Bool {
        let len = max(length, 2.5)
        guard p.reserve(-1.6, 0.6, 0, 1.5) else { return false }
        p.box(-0.55, 0.55, 0.1, 1.3, 0, 1.0, .concrete, tint: tint)
        for k in 0..<3 {
            let x0 = -0.55 - 0.4 * Float(k + 1)
            p.box(x0, x0 + 0.4, 0.3, 1.1, 0, 1.0 - 0.33 * Float(k + 1), .concrete, tint: tint)
        }
        p.box(-0.3, 0.3, 0.9, len, 1.0, 1.08, .metal, tint: CityTint.siding(2))
        p.box(-0.3, 0.3, 0.7, 1.0, 1.0, 1.04, .steel, tint: CityTint.tar, solid: false)
        return true
    }

    // MARK: boats

    /// A rack of kayaks, up to three tiers, lying along u. Centred on u = 0, v = 0...0.95; 3.1 m long. Height
    /// 0.3 + 0.55 m per tier. Solid, a tall but see-through-gappy block.
    @discardableResult
    static func kayakRack(_ p: Placer, tiers: Int = 3, seed: UInt64 = 1) -> Bool {
        let n = min(max(tiers, 1), 3)
        guard p.reserve(-1.7, 1.7, 0, 0.95) else { return false }
        var r = rng(seed)
        let H = 0.3 + Float(n) * 0.55
        for fu in [-0.95, 0.95] as [Float] {
            p.box(fu - 0.05, fu + 0.05, 0.03, 0.13, 0, H, .wood, tint: wetWood)
            p.box(fu - 0.05, fu + 0.05, 0.82, 0.92, 0, H, .wood, tint: wetWood)
            for t in 0..<n {
                let ya = 0.3 + Float(t) * 0.55
                p.box(fu - 0.05, fu + 0.05, 0.03, 0.92, ya, ya + 0.06, .wood, tint: wetWood)
            }
        }
        for t in 0..<n {
            let ya = 0.3 + Float(t) * 0.55 + 0.06
            kayak(p, float2(0, 0.475), y: ya, length: 3.1, alongU: true, tint: paints[r.int(paints.count)])
        }
        return true
    }

    /// Kayaks pulled up on the bank side by side, bows toward +v. Centred, u spread 0.75 m each, v = 0...3.4. 0.3 m high.
    @discardableResult
    static func kayaks(_ p: Placer, count: Int = 3, seed: UInt64 = 1) -> Bool {
        let n = min(max(count, 1), 6)
        let half = Float(n) * 0.375 + 0.1
        guard p.reserve(-half, half, 0, 3.4) else { return false }
        var r = rng(seed)
        for k in 0..<n {
            let u = (Float(k) - Float(n - 1) * 0.5) * 0.75
            kayak(p, float2(u, 1.7 + r.range(-0.2, 0.2)), y: 0, length: 3.0, alongU: false, tint: paints[r.int(paints.count)])
        }
        return true
    }

    /// A rowboat pulled up on the bank, stern at v = 0, bow toward +v (the water). 1.5 m wide, `length` long, 0.65 m high.
    @discardableResult
    static func rowboat(_ p: Placer, tint: UInt8 = CityTint.siding(2), length: Float = 3.6) -> Bool {
        let L = max(length, 2.6), hw: Float = 0.72
        guard p.reserve(-hw - 0.05, hw + 0.05, 0, L) else { return false }
        let bowAt = L - 1.1
        p.box(-hw + 0.1, hw - 0.1, 0.1, bowAt, 0, 0.14, .wood, tint: wetWood)
        p.box(-hw, hw, 0, 0.12, 0.03, 0.62, .white, tint: tint)
        for s in [-1, 1] as [Float] {
            let a = s * hw
            p.box(min(a, a - s * 0.1), max(a, a - s * 0.1), 0.1, bowAt, 0.03, 0.56, .white, tint: tint)
            p.box(min(a + s * 0.03, a - s * 0.13), max(a + s * 0.03, a - s * 0.13), 0.0, bowAt, 0.56, 0.62, .wood, tint: wetWood, solid: false)
        }
        p.box(-0.52, 0.52, bowAt, bowAt + 0.6, 0.03, 0.54, .white, tint: tint)
        p.box(-0.22, 0.22, bowAt + 0.6, L, 0.1, 0.46, .white, tint: tint, shape: .wedgeNZ)
        for tv in [0.8, 1.7] as [Float] {
            p.box(-hw + 0.1, hw - 0.1, tv, tv + 0.3, 0.34, 0.4, .wood, tint: newWood, solid: false)
        }
        p.beam(float3(-0.55, 0.43, 0.3), float3(0.2, 0.43, 2.7), radius: 0.025, .wood, tint: newWood)
        p.beam(float3(0.55, 0.43, 0.3), float3(-0.2, 0.43, 2.7), radius: 0.025, .wood, tint: newWood)
        return true
    }

    /// A boat upside down on the bank, bow toward +v. Good low-to-chest cover, 1.0 m high. 1.6 m wide, `length` long.
    @discardableResult
    static func overturnedBoat(_ p: Placer, tint: UInt8 = CityTint.siding(2), length: Float = 3.9) -> Bool {
        let L = max(length, 2.6)
        guard p.reserve(-0.85, 0.85, 0, L) else { return false }
        p.box(-0.78, 0.78, 0.15, L - 0.8, 0, 0.45, .white, tint: tint)
        p.box(-0.6, 0.6, 0.3, L - 0.95, 0.45, 0.8, .white, tint: tint)
        p.box(-0.14, 0.14, 0.45, L - 1.1, 0.8, 1.0, .wood, tint: wetWood)
        p.box(-0.5, 0.5, L - 0.8, L - 0.3, 0, 0.42, .white, tint: tint, shape: .wedgeNZ)
        p.box(-0.26, 0.26, L - 0.3, L, 0, 0.3, .white, tint: tint, shape: .wedgeNZ)
        p.box(-0.7, 0.7, 0, 0.15, 0, 0.4, .wood, tint: wetWood)
        // Two cross-timbers under it.
        p.box(-0.9, 0.9, 0.9, 1.1, 0, 0.18, .wood, tint: wetWood, solid: false)
        p.box(-0.9, 0.9, L - 1.5, L - 1.3, 0, 0.18, .wood, tint: wetWood, solid: false)
        return true
    }

    // MARK: buildings and towers

    /// A boathouse on the bank: gable roof, plank walls, a wide doorway at the front (+v, toward the water), a person
    /// door at the back and a window in each side, a floor, and kayak racks inside. `width` along u, `depth` along v.
    /// Walls 2.7 m, ridge 4.0 m. Footprint reserved is the roof's: u +-(width/2 + 0.4), v 0...depth + 0.6.
    @discardableResult
    static func boathouse(_ p: Placer, width: Float = 7, depth: Float = 5.5, tint: UInt8 = CityTint.lightConcrete, racks: Bool = true,
                          backDoor: Bool = true) -> Bool {
        let w = max(width, 5), d = max(depth, 4.2)
        let hw = w * 0.5, t: Float = 0.2, h: Float = 2.7
        guard p.reserve(-hw - 0.4, hw + 0.4, 0, d + 0.6) else { return false }
        let solidOnly = CityBox.solid
        func wall(_ u0: Float, _ u1: Float, _ v0: Float, _ v1: Float, _ y0: Float, _ y1: Float) {
            guard u1 - u0 > 0.01, v1 - v0 > 0.01, y1 - y0 > 0.01 else { return }
            p.box(u0, u1, v0, v1, y0, y1, .wood, tint: tint, flags: solidOnly)
        }
        p.box(-hw, hw, 0, d, 0, 0.12, .wood, tint: wetWood, flags: solidOnly)
        // Back wall, with a person door at one end.
        if backDoor {
            let d0 = hw - 1.9, d1 = hw - 0.8
            wall(-hw + t, d0, 0, t, 0.12, h)
            wall(d1, hw - t, 0, t, 0.12, h)
            wall(d0, d1, 0, t, 2.1, h)
        } else {
            wall(-hw + t, hw - t, 0, t, 0.12, h)
        }
        // Side walls, each with a window.
        let w0 = d * 0.5 - 0.6, w1 = d * 0.5 + 0.6
        for s in [-1, 1] as [Float] {
            let u0 = s < 0 ? -hw : hw - t, u1 = s < 0 ? -hw + t : hw
            wall(u0, u1, 0, w0, 0.12, h)
            wall(u0, u1, w1, d, 0.12, h)
            wall(u0, u1, w0, w1, 0.12, 1.0)
            wall(u0, u1, w0, w1, 2.0, h)
        }
        // Front: a wide doorway.
        let dw: Float = 1.6
        wall(-hw + t, -dw, d - t, d, 0.12, h)
        wall(dw, hw - t, d - t, d, 0.12, h)
        wall(-dw, dw, d - t, d, 2.3, h)
        p.box(-1.3, 1.3, d, d + 0.04, 2.38, 2.62, .wood, tint: CityTint.siding(1), solid: false, flags: CityBox.small)
        p.box(-hw - 0.35, hw + 0.35, 0, d + 0.6, h, h + 1.3, .roof, tint: CityTint.tar, flags: solidOnly, shape: .gableX)
        if racks {
            var q = p
            q.area = nil
            for s in [-1, 1] as [Float] {
                let side = q.moved(s * (hw - t), d * 0.5).turned(s < 0 ? -1 : 1)
                kayakRack(side, tiers: 2, seed: UInt64(truncatingIfNeeded: Int(s) + 7))
            }
            q.box(-1.2, 1.2, 0.3, 0.8, 0.12, 0.55, .wood, tint: newWood)
            q.box(-1.2, -0.8, 0.9, 1.0, 0.12, 0.2, .wood, tint: wetWood, solid: false)
            q.beam(float3(-1.5, 0.12, 0.32), float3(-1.2, 1.9, 0.22), radius: 0.03, .wood, tint: newWood)
            q.beam(float3(-1.7, 0.12, 0.32), float3(-1.5, 1.9, 0.22), radius: 0.03, .wood, tint: newWood)
        }
        return true
    }

    /// A lifeguard tower: raised chair 1.7 m up under a striped canopy, steps up the right (+u) side. Footprint
    /// u -1.3...2.3, v 0...1.9. A perch for a sniper, 3.3 m to the canopy; the platform is 2 m wide so two can stand.
    @discardableResult
    static func lifeguardStand(_ p: Placer, tint: UInt8 = CityTint.burntOrange) -> Bool {
        guard p.reserve(-1.3, 2.3, 0, 1.9) else { return false }
        let ph: Float = 1.7
        for lu in [-0.85, 0.85] as [Float] {
            for lv in [0.22, 1.58] as [Float] {
                p.box(lu - 0.07, lu + 0.07, lv - 0.07, lv + 0.07, 0, ph - 0.08, .white, tint: tint)
            }
        }
        for lv in [0.22, 1.58] as [Float] {
            p.beam(float3(-0.85, 0.25, lv), float3(0.85, ph - 0.2, lv), radius: 0.03, .white, tint: tint)
            p.beam(float3(0.85, 0.25, lv), float3(-0.85, ph - 0.2, lv), radius: 0.03, .white, tint: tint)
        }
        p.box(-1.0, 1.0, 0.1, 1.7, ph - 0.08, ph, .wood, tint: CityTint.lightConcrete)
        // Back panel, left panel and a low front rail; the right side is open for the steps.
        p.box(-1.0, 1.0, 0.1, 0.16, ph, 2.5, .white, tint: CityTint.siding(0))
        p.box(-1.0, -0.94, 0.16, 1.7, ph, 2.1, .white, tint: CityTint.siding(0))
        p.box(-1.0, 1.0, 1.64, 1.7, ph, ph + 0.6, .white, tint: CityTint.siding(0))
        // The chair: a pedestal, a seat and a back.
        p.box(-0.12, 0.12, 0.45, 0.7, ph, 2.05, .white, tint: tint)
        p.box(-0.3, 0.3, 0.3, 0.9, 2.05, 2.13, .wood, tint: CityTint.lightConcrete)
        p.box(-0.3, 0.3, 0.26, 0.32, 2.13, 2.7, .wood, tint: CityTint.lightConcrete)
        for lu in [-1.1, 1.1] as [Float] {
            for lv in [0.12, 1.68] as [Float] {
                p.box(lu - 0.04, lu + 0.04, lv - 0.04, lv + 0.04, ph, 3.25, .white, tint: tint, solid: false)
            }
        }
        for k in 0..<3 {
            let u0 = -1.2 + 0.8 * Float(k)
            p.box(u0, u0 + 0.8, 0.0, 1.9, 3.25, 3.33, .white, tint: k == 1 ? CityTint.lightConcrete : tint)
        }
        for k in 0..<3 {
            let x0 = 1.0 + 0.4 * Float(k)
            p.box(x0, x0 + 0.4, 0.55, 1.25, 0, 1.26 - 0.42 * Float(k), .white, tint: CityTint.lightConcrete)
        }
        return true
    }

    // MARK: rocks and wild ground

    /// A heap of rocks: rounded and jagged boulders stacked two or three deep. Footprint `size` square, v = 0...size,
    /// height about 0.6 x size in the middle. A pile of 2.6 m is crouch-height all round and chest high in the middle.
    @discardableResult
    static func rockPile(_ p: Placer, size: Float = 2.6, seed: UInt64 = 1) -> Bool {
        let s = min(max(size, 1.2), 6)
        guard p.reserve(-s * 0.5, s * 0.5, 0, s) else { return false }
        var r = rng(seed)
        func rock(_ cu: Float, _ cv: Float, _ w: Float, _ h: Float, _ y0: Float, _ shape: CityShape) {
            let tint = stoneTints[r.int(stoneTints.count)]
            let d = w * r.range(0.8, 1.1)
            let u0 = max(-s * 0.5, cu - w * 0.5), u1 = min(s * 0.5, cu + w * 0.5)
            let v0 = max(0, cv - d * 0.5), v1 = min(s, cv + d * 0.5)
            p.box(u0, u1, v0, v1, y0, y0 + h, rockMat, tint: tint, shape: shape)
        }
        var base: [(u: Float, v: Float, w: Float, h: Float)] = []
        let nb = 3 + Int(s / 2)
        for i in 0..<nb {
            let a = Float(i) * 2 * .pi / Float(nb) + r.range(-0.4, 0.4)
            let rad = i == 0 ? 0 : s * r.range(0.16, 0.26)
            let w = s * (i == 0 ? r.range(0.46, 0.56) : r.range(0.28, 0.4))
            let h = w * r.range(0.6, 0.9)
            let cu = cos(a) * rad, cv = s * 0.5 + sin(a) * rad
            base.append((cu, cv, w, h))
            rock(cu, cv, w, h, 0, r.chance(0.65) ? .dome : .pyramid)
        }
        for b in base.prefix(2) {
            rock(b.u + r.range(-0.1, 0.1) * s, b.v + r.range(-0.1, 0.1) * s, b.w * 0.6, b.h * 0.7, b.h * 0.55, r.chance(0.5) ? .dome : .pyramid)
        }
        if s >= 2.4, let b = base.first { rock(b.u, b.v, b.w * 0.4, b.h * 0.5, b.h * 1.0, .dome) }
        for _ in 0..<(2 + Int(s)) {
            let w = s * r.range(0.12, 0.2)
            rock(r.range(-s * 0.5 + w, s * 0.5 - w), r.range(w, s - w), w, w * 0.6, 0, .dome)
        }
        return true
    }

    /// One big boulder with a smaller rock leaning on it. Footprint `size` x `size`, height about 0.75 x size: tall cover.
    @discardableResult
    static func boulder(_ p: Placer, size: Float = 2.0, seed: UInt64 = 1) -> Bool {
        let s = min(max(size, 1.0), 4)
        guard p.reserve(-s * 0.5, s * 0.5, 0, s) else { return false }
        var r = rng(seed)
        let t0 = stoneTints[r.int(stoneTints.count)], t1 = stoneTints[r.int(stoneTints.count)]
        p.box(-s * 0.42, s * 0.34, s * 0.1, s * 0.86, 0, s * 0.74, rockMat, tint: t0, shape: .dome)
        p.box(s * 0.08, s * 0.5, s * 0.5, s * 0.98, 0, s * 0.42, rockMat, tint: t1, shape: .dome)
        p.box(-s * 0.5, -s * 0.25, s * 0.02, s * 0.3, 0, s * 0.22, rockMat, tint: t0, shape: .dome)
        return true
    }

    /// A felled tree trunk lying along u with a root ball at the -u end and broken branch stubs. Footprint
    /// u +-length/2, v = 0...max(2 x radius + 0.4, 1.7). Trunk top at 2 x radius (0.7 m by default).
    @discardableResult
    static func fallenLog(_ p: Placer, length: Float = 5, radius: Float = 0.34, seed: UInt64 = 1) -> Bool {
        let L = max(length, 2.6), r0 = min(max(radius, 0.15), 0.7)
        let depth = max(2 * r0 + 0.4, 1.7)
        guard p.reserve(-L * 0.5, L * 0.5, 0, depth) else { return false }
        var r = rng(seed)
        let vc = depth * 0.5
        let a = float3(-L * 0.5 + 1.0, r0, vc), b = float3(L * 0.5, r0, vc + r.range(-0.1, 0.1))
        p.beam(a, b, radius: r0, .wood, tint: wetWood)
        p.box(-L * 0.5 + 1.0, L * 0.5, vc - r0 * 0.85, vc + r0 * 0.85, 0, 2 * r0 * 0.9, .wood, flags: CityBox.solid | CityBox.hidden)
        // Root ball.
        p.box(-L * 0.5, -L * 0.5 + 1.3, vc - 0.7, vc + 0.7, 0, 1.0, .dirt, tint: wetWood, shape: .dome)
        for k in 0..<5 {
            let a = Float(k) * 0.9 - 1.8
            p.beam(float3(-L * 0.5 + 0.7, 0.55, vc + sin(a) * 0.3), float3(-L * 0.5 + 0.1 + cos(a) * 0.1, 0.9 + Float(k % 2) * 0.35, vc + sin(a) * 0.85), radius: 0.05, .wood, tint: wetWood)
        }
        for k in 0..<3 {
            let u = -L * 0.5 + 1.6 + (L - 2.2) * (Float(k) + r.float() * 0.6) / 3
            let s: Float = k % 2 == 0 ? 1 : -1
            p.beam(float3(u, r0 * 1.6, vc + s * r0 * 0.6), float3(u + r.range(-0.3, 0.3), r0 * 1.6 + 0.6, vc + s * (r0 + 0.5)), radius: 0.05, .wood, tint: wetWood)
        }
        return true
    }

    /// Cut logs stacked in a pyramid along u. Footprint u +-length/2, v = 0...(rows x 0.44 + 0.2); `rows` 2 or 3 gives
    /// 0.9 or 1.3 m cover.
    @discardableResult
    static func logPile(_ p: Placer, length: Float = 3, rows: Int = 3) -> Bool {
        let L = max(length, 1.5), n = min(max(rows, 2), 4)
        let rad: Float = 0.22
        let width = Float(n) * rad * 2 + 0.2
        guard p.reserve(-L * 0.5, L * 0.5, 0, width) else { return false }
        for row in 0..<n {
            let count = n - row
            let y = rad + Float(row) * rad * 1.75
            let v0 = width * 0.5 - Float(count - 1) * rad
            for k in 0..<count {
                let vv = v0 + Float(k) * rad * 2
                p.beam(float3(-L * 0.5, y, vv), float3(L * 0.5, y, vv), radius: rad, .wood, tint: row % 2 == 0 ? wetWood : CityTint.mud)
                p.box(-L * 0.5 - 0.01, -L * 0.5 + 0.02, vv - rad * 0.7, vv + rad * 0.7, y - rad * 0.7, y + rad * 0.7, .wood, tint: newWood, solid: false)
                p.box(L * 0.5 - 0.02, L * 0.5 + 0.01, vv - rad * 0.7, vv + rad * 0.7, y - rad * 0.7, y + rad * 0.7, .wood, tint: newWood, solid: false)
            }
            let inset = Float(row) * rad
            p.box(-L * 0.5, L * 0.5, rad * 0.35 + inset, width - rad * 0.35 - inset, 0, y + rad * 0.9, .wood, flags: CityBox.solid | CityBox.hidden)
        }
        return true
    }

    /// A few tree stumps (cylinders, 0.35 to 0.6 m high). Footprint u +-1.3, v = 0...1.8.
    @discardableResult
    static func stumps(_ p: Placer, count: Int = 3, seed: UInt64 = 1) -> Bool {
        guard p.reserve(-1.3, 1.3, 0, 1.8) else { return false }
        var r = rng(seed)
        let n = min(max(count, 1), 5)
        for k in 0..<n {
            let rad = r.range(0.22, 0.42), h = r.range(0.35, 0.6)
            let cu = -1.0 + 2.0 * (Float(k) + 0.5) / Float(n), cv = r.range(0.5, 1.3)
            p.box(cu - rad, cu + rad, cv - rad, cv + rad, 0, h, .wood, tint: wetWood, shape: .cylinder)
            p.box(cu - rad * 0.8, cu + rad * 0.8, cv - rad * 0.8, cv + rad * 0.8, h, h + 0.02, .wood, tint: newWood, solid: false, shape: .cylinder)
        }
        return true
    }

    /// A bank of reeds and cattails: thin upright stalks, not solid (they hide, they don't stop bullets). Footprint
    /// `width` x `depth`, stalks 1.0 to 1.9 m.
    @discardableResult
    static func reedBed(_ p: Placer, width: Float = 3, depth: Float = 2, seed: UInt64 = 1) -> Bool {
        let w = min(max(width, 1), 8), d = min(max(depth, 1), 6)
        guard p.reserve(-w * 0.5, w * 0.5, 0, d) else { return false }
        var r = rng(seed)
        let n = min(Int(w * d * 1.8) + 4, 24)
        let tints: [UInt8] = [CityTint.dryGrass, CityTint.cedar, CityTint.turf, CityTint.dryGrass]
        for _ in 0..<n {
            let u = r.range(-w * 0.5 + 0.1, w * 0.5 - 0.1), v = r.range(0.1, d - 0.1)
            let h = r.range(1.0, 1.9)
            p.box(u - 0.025, u + 0.025, v - 0.025, v + 0.025, 0, h, .lawn, tint: tints[r.int(tints.count)], solid: false, flags: CityBox.small | CityBox.noTop)
            if r.chance(0.35) {
                p.box(u - 0.035, u + 0.035, v - 0.035, v + 0.035, h - 0.25, h, .wood, tint: wetWood, solid: false)
            }
        }
        return true
    }

    /// Pale branches washed up on the bank. Not solid (shin high). Footprint u +-1.3, v = 0...1.4.
    @discardableResult
    static func driftwood(_ p: Placer, seed: UInt64 = 1) -> Bool {
        guard p.reserve(-1.3, 1.3, 0, 1.4) else { return false }
        var r = rng(seed)
        let vc = r.range(0.5, 0.9)
        p.beam(float3(-1.2, 0.12, vc - 0.1), float3(1.2, 0.16, vc + 0.15), radius: 0.11, .wood, tint: CityTint.lightConcrete)
        for _ in 0..<3 {
            let u = r.range(-0.8, 0.8), s: Float = r.chance(0.5) ? 1 : -1
            p.beam(float3(u, 0.14, vc), float3(u + r.range(-0.4, 0.4), 0.2, vc + s * r.range(0.4, 0.6)), radius: 0.05, .wood, tint: CityTint.lightConcrete)
        }
        p.beam(float3(r.range(-0.4, 0.4), 0.07, vc + 0.35), float3(r.range(-0.4, 0.4) + 0.5, 0.07, vc + 0.5), radius: 0.06, .wood, tint: CityTint.darkConcrete)
        return true
    }

    /// A clump of bush (a model, not solid): concealment. `size` is the footprint width; drawn within about 150 m.
    @discardableResult
    static func brush(_ p: Placer, kind: Int = 0, size: Float = 2.2) -> Bool {
        let s = min(max(size, 1), 4)
        guard p.reserve(-s * 0.5, s * 0.5, 0, s) else { return false }
        p.prop(kind % 2 == 0 ? "fr_bush_a" : "fr_bush_b", 0, s * 0.5, scale: s / (kind % 2 == 0 ? 1.5 : 1.08), walk: .foliage)
        return true
    }

    // MARK: creek crossings

    /// Stepping stones across a creek, along v, `length` long, starting on the bank. `top` is the stone tops relative
    /// to the bank (-0.1: just below). Reserves only the first 1.6 m.
    @discardableResult
    static func steppingStones(_ p: Placer, length: Float = 6, top: Float = -0.1, seed: UInt64 = 1) -> Bool {
        let len = max(length, 2.5)
        guard p.reserve(-1.0, 1.0, 0, min(1.6, len)) else { return false }
        var r = rng(seed)
        var v: Float = 0.7
        while v < len - 0.5 {
            let w = r.range(0.7, 0.95), u = r.range(-0.25, 0.25)
            p.box(u - w * 0.5, u + w * 0.5, v - w * 0.5, v + w * 0.5, top - 2.5, top + r.range(-0.03, 0.04), rockMat, tint: stoneTints[r.int(stoneTints.count)], shape: .cylinder)
            v += r.range(1.0, 1.2)
        }
        return true
    }

    /// A plank footbridge with railings on stone abutments. `v = 0` on the bank, runs `length` out. Deck 0.4 m above the
    /// bank, 1.8 m wide. Reserves only its first 1.5 m (the far end is not checked).
    @discardableResult
    static func footbridge(_ p: Placer, length: Float = 8, width: Float = 1.8, rails: Bool = true, overWater: Bool = true) -> Bool {
        let len = max(length, 3), w = max(width, 1.2), hw = w * 0.5
        if overWater {
            guard p.reserve(-hw - 0.3, hw + 0.3, 0, 1.5) else { return false }
        } else {
            guard p.reserve(-hw - 0.3, hw + 0.3, 0, len) else { return false }
        }
        let top: Float = 0.4
        var v: Float = 0
        var i = 0
        while v < len - 0.01 {
            let v1 = min(v + 2.0, len)
            p.box(-hw, hw, v, v1, top - 0.08, top, .wood, tint: i % 2 == 0 ? newWood : CityTint.lightConcrete)
            v = v1
            i += 1
        }
        for s in [-1, 1] as [Float] {
            p.box(s * (hw - 0.1) - 0.09, s * (hw - 0.1) + 0.09, 0, len, top - 0.4, top - 0.08, .wood, tint: wetWood, solid: false)
        }
        for e in [0.0, len - 0.6] as [Float] {
            p.box(-hw - 0.15, hw + 0.15, e, e + 0.6, -3.0, top - 0.08, .ashlar, tint: CityTint.limestone, solid: false)
        }
        var pv: Float = 3.5
        while pv < len - 3.0 {
            for s in [-1, 1] as [Float] {
                p.box(s * (hw - 0.1) - 0.1, s * (hw - 0.1) + 0.1, pv - 0.1, pv + 0.1, -3.0, top - 0.4, .wood, tint: wetWood, solid: false)
            }
            pv += 3.5
        }
        if rails {
            railRun(p, -(hw - 0.06), 0.3, -(hw - 0.06), len - 0.3, y: top, tint: wetWood)
            railRun(p, hw - 0.06, 0.3, hw - 0.06, len - 0.3, y: top, tint: wetWood)
        }
        return true
    }

    /// A felled tree across a creek with a hewn walking surface and a rope hand-line on one side. 1.1 m wide, top at
    /// 0.42 m above the bank. Reserves only its first 1.4 m.
    @discardableResult
    static func logBridge(_ p: Placer, length: Float = 7, seed: UInt64 = 1) -> Bool {
        let len = max(length, 3)
        guard p.reserve(-0.9, 0.9, 0, min(1.4, len)) else { return false }
        var r = rng(seed)
        for s in [-1, 1] as [Float] {
            p.beam(float3(s * 0.26, 0.12, 0.0), float3(s * 0.26 + r.range(-0.04, 0.04), 0.12, len), radius: 0.3, .wood, tint: wetWood)
        }
        p.box(-0.5, 0.5, 0.3, len - 0.3, 0.2, 0.42, .wood, tint: newWood)
        for e in [0.0, len - 0.8] as [Float] {
            p.box(-0.9, 0.9, e, e + 0.8, -2.0, 0.3, rockMat, tint: stoneTints[r.int(stoneTints.count)], solid: false)
        }
        for pv in [0.7, len - 0.7] as [Float] {
            p.box(0.66, 0.78, pv - 0.06, pv + 0.06, 0, 1.15, .wood, tint: wetWood, solid: false)
        }
        p.beam(float3(0.72, 1.1, 0.7), float3(0.72, 0.95, len * 0.5), radius: 0.02, .linen, tint: CityTint.sand)
        p.beam(float3(0.72, 0.95, len * 0.5), float3(0.72, 1.1, len - 0.7), radius: 0.02, .linen, tint: CityTint.sand)
        return true
    }

    // MARK: ruins

    /// A ragged wall span (along u when `alongU`, else along v) with blocks of uneven height, an optional gap with a
    /// `sill` height left in it, and rubble at the foot of the +across side.
    private static func raggedWall(_ p: Placer, _ a0: Float, _ a1: Float, _ c0: Float, _ c1: Float, alongU: Bool, height: Float,
                                   gap: (Float, Float)?, sill: Float, r: inout SplitMix, mat: CityMat = .ashlar) {
        func blk(_ x0: Float, _ x1: Float, _ y0: Float, _ y1: Float, _ tint: UInt8, solid: Bool = true) {
            guard x1 - x0 > 0.02, y1 - y0 > 0.02 else { return }
            if alongU {
                p.box(x0, x1, c0, c1, y0, y1, mat, tint: tint, solid: solid)
            } else {
                p.box(c0, c1, x0, x1, y0, y1, mat, tint: tint, solid: solid)
            }
        }
        let tints: [UInt8] = [0, CityTint.limestone, CityTint.lightConcrete, CityTint.limestone]
        func span(_ s0: Float, _ s1: Float, tallEnds: Bool) {
            var x = s0
            while x < s1 - 0.05 {
                var w = r.range(0.9, 1.7)
                if x + w > s1 - 0.6 { w = s1 - x }
                var h = height * r.range(0.4, 1.0)
                if tallEnds && (x <= s0 + 0.01 || x + w >= s1 - 0.01) { h = height * r.range(0.8, 1.0) }
                let tint = tints[r.int(tints.count)]
                blk(x, x + w, 0, h, tint)
                if r.chance(0.4) { blk(x + w * 0.1, x + w * 0.6, h, h + r.range(0.2, 0.4), tints[r.int(tints.count)]) }
                x += w
            }
        }
        if let (g0, g1) = gap, g1 - g0 > 0.5, g0 > a0 + 0.8, g1 < a1 - 0.8 {
            span(a0, g0, tallEnds: true)
            span(g1, a1, tallEnds: true)
            if sill > 0.05 { blk(g0, g1, 0, sill, tints[1]) }
        } else {
            span(a0, a1, tallEnds: true)
        }
    }

    /// A broken stone wall: blocks of uneven height, a doorway, and rubble at its foot. Centred on u = 0, v = 0...0.5
    /// for the wall and up to 1.4 with the rubble. Height up to `height` (blocks run 40 to 100 per cent).
    @discardableResult
    static func ruinWall(_ p: Placer, length: Float = 6, height: Float = 2.4, thickness: Float = 0.5, seed: UInt64 = 1, doorway: Bool = true) -> Bool {
        let L = max(length, 1.5), H = min(max(height, 0.8), 4), t = max(thickness, 0.3)
        guard p.reserve(-L * 0.5, L * 0.5, 0, t + 0.9) else { return false }
        var r = rng(seed)
        var gap: (Float, Float)?
        if doorway && L >= 4.5 {
            let c = r.range(-L * 0.5 + 1.8, L * 0.5 - 1.8)
            gap = (c - 0.7, c + 0.7)
        }
        raggedWall(p, -L * 0.5, L * 0.5, 0, t, alongU: true, height: H, gap: gap, sill: 0, r: &r)
        for _ in 0..<(2 + Int(L / 3)) {
            let w = r.range(0.25, 0.6), d = r.range(0.25, 0.5), h = r.range(0.15, 0.45)
            let u = r.range(-L * 0.5 + w, L * 0.5 - w), v = r.range(t + d * 0.5 + 0.05, t + 0.9 - d * 0.5)
            p.box(u - w * 0.5, u + w * 0.5, v - d * 0.5, v + d * 0.5, 0, h, .ashlar, tint: stoneTints[r.int(stoneTints.count)], solid: h > 0.35)
        }
        return true
    }

    /// Two walls meeting at a corner, one with a window gap: a ruined room corner. Back wall along u at v = 0, side wall
    /// along v at u = -size/2. Footprint size x size, height `height`.
    @discardableResult
    static func ruinCorner(_ p: Placer, size: Float = 4.5, height: Float = 2.8, seed: UInt64 = 1) -> Bool {
        let s = min(max(size, 3), 8), H = min(max(height, 1.2), 4)
        guard p.reserve(-s * 0.5, s * 0.5, 0, s) else { return false }
        var r = rng(seed)
        let t: Float = 0.5
        raggedWall(p, -s * 0.5, s * 0.5, 0, t, alongU: true, height: H, gap: nil, sill: 0, r: &r)
        raggedWall(p, t, s, -s * 0.5, -s * 0.5 + t, alongU: false, height: H, gap: (s * 0.5 - 0.7, s * 0.5 + 0.7), sill: 0.9, r: &r)
        for _ in 0..<4 {
            let w = r.range(0.3, 0.7), d = r.range(0.3, 0.6), h = r.range(0.15, 0.5)
            let u = r.range(-s * 0.5 + 1.2, s * 0.5 - 0.6), v = r.range(1.0, s - 0.6)
            p.box(u - w * 0.5, u + w * 0.5, v - d * 0.5, v + d * 0.5, 0, h, .ashlar, tint: stoneTints[r.int(stoneTints.count)], solid: h > 0.35)
        }
        return true
    }

    /// A free-standing stone archway, half collapsed, with the fallen block at its foot. Footprint u +-2.2, v = 0...2.6;
    /// the gap is 2.2 m wide, left pier 4.2 m, right pier 3.0 m.
    @discardableResult
    static func ruinArch(_ p: Placer, seed: UInt64 = 1) -> Bool {
        guard p.reserve(-2.2, 2.2, 0, 2.6) else { return false }
        var r = rng(seed)
        let g: Float = 1.1
        p.box(-g - 0.95, -g, 0.1, 0.95, 0, 4.2, .ashlar, tint: CityTint.limestone)
        p.box(g, g + 0.95, 0.1, 0.95, 0, 3.0, .ashlar, tint: 0)
        p.box(g + 0.1, g + 0.85, 0.2, 0.85, 3.0, 3.35, .ashlar, tint: CityTint.limestone)
        p.box(-g - 0.95, 0.15, 0.05, 1.0, 3.55, 4.2, .ashlar, tint: 0)
        p.box(-g - 0.8, -g + 0.1, 0.0, 1.05, 0.0, 0.3, .ashlar, tint: CityTint.darkConcrete, solid: false)
        p.box(g - 0.1, g + 1.05, 0.0, 1.05, 0, 0.3, .ashlar, tint: CityTint.darkConcrete, solid: false)
        p.box(0.2, 1.0, 1.3, 2.0, 0, 0.7, .ashlar, tint: CityTint.limestone)
        p.box(-1.6, -0.9, 1.7, 2.4, 0, 0.45, .ashlar, tint: 0)
        for _ in 0..<3 {
            let w = r.range(0.25, 0.5), d = r.range(0.25, 0.45), h = r.range(0.12, 0.3)
            let u = r.range(-1.8, 1.8), v = r.range(1.0, 2.4)
            p.box(u - w * 0.5, u + w * 0.5, v - d * 0.5, v + d * 0.5, 0, h, .ashlar, tint: stoneTints[r.int(stoneTints.count)], solid: false)
        }
        return true
    }

    /// A row of columns along u, some standing tall with capitals, some snapped off, with fallen drums in front.
    /// Spaced 2.6 m; footprint u +-(count x 1.3), v = 0...2.9. Standing columns reach 4.5 m.
    @discardableResult
    static func ruinColumns(_ p: Placer, count: Int = 4, seed: UInt64 = 1) -> Bool {
        let n = min(max(count, 2), 7)
        let half = Float(n) * 1.3
        guard p.reserve(-half, half, 0, 2.9) else { return false }
        var r = rng(seed)
        for k in 0..<n {
            let u = (Float(k) - Float(n - 1) * 0.5) * 2.6
            p.box(u - 0.6, u + 0.6, 0.05, 1.25, 0, 0.3, .dressed, tint: CityTint.limestone)
            let standing = k == 0 || k == n - 1 || r.chance(0.35)
            let h = standing ? r.range(3.6, 4.3) : r.range(0.9, 2.5)
            p.box(u - 0.4, u + 0.4, 0.25, 1.05, 0.3, 0.3 + h, .dressed, tint: 0, shape: .cylinder)
            if standing { p.box(u - 0.6, u + 0.6, 0.05, 1.25, 0.3 + h, 0.3 + h + 0.35, .dressed, tint: CityTint.limestone) }
            else { p.box(u - 0.4, u + 0.1, 0.3, 0.9, 0.3 + h, 0.3 + h + 0.3, .dressed, tint: CityTint.limestone, solid: false, shape: .wedgePX) }
        }
        let u = r.range(-half * 0.5, half * 0.5)
        p.box(u - 0.4, u + 0.4, 1.6, 2.8, 0, 0.8, .dressed, tint: 0)
        p.box(u + 0.9, u + 1.7, 1.9, 2.7, 0, 0.8, .dressed, tint: CityTint.limestone, shape: .cylinder)
        return true
    }

    /// A tumbled heap of cut stone and brick, up to ~0.9 m in the middle, with small pieces you can step over (not solid).
    @discardableResult
    static func rubblePile(_ p: Placer, width: Float = 3, depth: Float = 2.5, seed: UInt64 = 1) -> Bool {
        let w = min(max(width, 1.5), 7), d = min(max(depth, 1.5), 6)
        guard p.reserve(-w * 0.5, w * 0.5, 0, d) else { return false }
        var r = rng(seed)
        let mats: [CityMat] = [.ashlar, .sandstone, .brick, .concrete, .ashlar]
        let n = min(Int(w * d * 1.6) + 5, 26)
        for _ in 0..<n {
            let cu = r.range(-w * 0.5 + 0.2, w * 0.5 - 0.2), cv = r.range(0.2, d - 0.2)
            let dist = (abs(cu) / (w * 0.5) + abs(cv - d * 0.5) / (d * 0.5)) * 0.5
            let hmax = 0.9 * max(0.2, 1 - dist)
            let bw = r.range(0.25, 0.7), bd = r.range(0.25, 0.6), bh = hmax * r.range(0.35, 1.0)
            let u0 = max(-w * 0.5, cu - bw * 0.5), u1 = min(w * 0.5, cu + bw * 0.5)
            let v0 = max(0, cv - bd * 0.5), v1 = min(d, cv + bd * 0.5)
            p.box(u0, u1, v0, v1, 0, bh, mats[r.int(mats.count)], tint: stoneTints[r.int(stoneTints.count)], solid: bh > 0.4)
        }
        return true
    }

    // MARK: camp and shore details

    /// A fire pit with a ring of stones, charred logs, and three log seats around it. Fire at u = 0, v = 2.0; footprint
    /// u +-2.1, v = 0...4.0. The seats are 0.35 m high and not solid.
    @discardableResult
    static func campfire(_ p: Placer, seed: UInt64 = 1) -> Bool {
        guard p.reserve(-2.1, 2.1, 0, 4.0) else { return false }
        var r = rng(seed)
        let cv: Float = 2.0
        p.box(-0.7, 0.7, cv - 0.7, cv + 0.7, 0, 0.03, .dirt, tint: CityTint.tar, solid: false, shape: .cylinder)
        for k in 0..<9 {
            let a = Float(k) * 2 * .pi / 9
            let u = cos(a) * 0.68, v = cv + sin(a) * 0.68
            p.box(u - 0.17, u + 0.17, v - 0.15, v + 0.15, 0, r.range(0.18, 0.28), rockMat, tint: stoneTints[r.int(stoneTints.count)], solid: false, shape: .dome)
        }
        p.beam(float3(-0.4, 0.1, cv - 0.15), float3(0.4, 0.2, cv + 0.1), radius: 0.07, .wood, tint: CityTint.tar)
        p.beam(float3(-0.3, 0.1, cv + 0.25), float3(0.35, 0.18, cv - 0.25), radius: 0.07, .wood, tint: CityTint.tar)
        p.box(-0.2, 0.2, cv - 0.2, cv + 0.2, 0.15, 0.7, .white, tint: CityTint.burntOrange, solid: false, shape: .pyramid)
        p.box(-0.09, 0.09, cv - 0.09, cv + 0.09, 0.3, 0.8, .white, tint: CityTint.siding(1), solid: false, shape: .pyramid)
        // Seats.
        p.beam(float3(-1.8, 0.17, cv - 0.8), float3(-1.8, 0.17, cv + 0.8), radius: 0.17, .wood, tint: wetWood)
        p.beam(float3(1.8, 0.17, cv - 0.8), float3(1.8, 0.17, cv + 0.8), radius: 0.17, .wood, tint: wetWood)
        p.beam(float3(-0.8, 0.17, 3.6), float3(0.8, 0.17, 3.6), radius: 0.17, .wood, tint: wetWood)
        return true
    }

    /// A bait-and-tackle stand: three walls, a counter you can vault, a striped awning, a sign, crates and buckets.
    /// Footprint u +-1.8, v = 0...2.5; 2.2 m walls, awning at 2.0...2.7 m.
    @discardableResult
    static func baitStand(_ p: Placer, tint: UInt8 = CityTint.siding(2)) -> Bool {
        guard p.reserve(-1.8, 1.8, 0, 2.5) else { return false }
        p.box(-1.5, 1.5, 0, 2.0, 0, 0.1, .wood, tint: wetWood, solid: false)
        p.box(-1.5, 1.5, 0.05, 0.17, 0.1, 2.2, .white, tint: tint)
        p.box(-1.5, -1.38, 0.17, 1.9, 0.1, 2.2, .white, tint: tint)
        p.box(1.38, 1.5, 0.17, 1.9, 0.1, 2.2, .white, tint: tint)
        p.box(-1.5, 0.5, 1.8, 2.3, 0.1, 1.05, .white, tint: tint)
        p.box(-1.55, 0.55, 1.78, 2.35, 1.05, 1.1, .wood, tint: newWood)
        // Shelves on the back wall.
        p.box(-1.38, 1.38, 0.17, 0.5, 1.2, 1.25, .wood, tint: newWood, solid: false)
        p.box(-1.38, 1.38, 0.17, 0.5, 1.7, 1.75, .wood, tint: newWood, solid: false)
        // Awning: stripes sloping down toward the front.
        for k in 0..<6 {
            let u0 = -1.7 + 0.57 * Float(k)
            p.box(u0, u0 + 0.57, 0, 2.6, 2.0, 2.7, .white, tint: k % 2 == 0 ? CityTint.lightConcrete : CityTint.burntOrange, shape: .wedgeNZ)
        }
        for lu in [-1.5, 1.5] as [Float] { p.box(lu - 0.05, lu + 0.05, 2.35, 2.45, 0, 2.0, .wood, tint: wetWood, solid: false) }
        p.box(-1.0, 1.0, 2.5, 2.56, 1.55, 1.95, .wood, tint: CityTint.siding(1), solid: false)
        // Buckets on the counter and crates beside it.
        p.box(-1.2, -0.85, 1.95, 2.3, 1.1, 1.4, .metal, tint: CityTint.granite, solid: false, shape: .cylinder)
        p.box(-0.5, -0.15, 2.0, 2.3, 1.1, 1.35, .metal, tint: paints[1], solid: false, shape: .cylinder)
        p.prop("wooden_crate_02", 1.3, 2.1, scale: 0.8, solid: float3(0.7, 0.55, 0.7))
        return true
    }

    /// A post with a life ring and a sign. Footprint u +-0.5, v = 0...0.6; 1.7 m.
    @discardableResult
    static func lifeRingPost(_ p: Placer) -> Bool {
        guard p.reserve(-0.5, 0.5, 0, 0.6) else { return false }
        p.box(-0.08, 0.08, 0.12, 0.28, 0, 1.7, .wood, tint: wetWood)
        p.box(-0.45, 0.45, 0.28, 0.33, 0.75, 1.5, .wood, tint: CityTint.siding(0), solid: false)
        if p.model("lifebuoy", -0.36, 0.36, 0.33, 0.5, y: 0.77, height: 0.7, minScale: 0.6, solid: false) { return true }
        let o = CityTint.burntOrange
        p.box(-0.3, 0.3, 0.33, 0.4, 0.9, 1.0, .white, tint: o, solid: false)
        p.box(-0.3, 0.3, 0.33, 0.4, 1.25, 1.35, .white, tint: o, solid: false)
        p.box(-0.3, -0.2, 0.33, 0.4, 1.0, 1.25, .white, tint: o, solid: false)
        p.box(0.2, 0.3, 0.33, 0.4, 1.0, 1.25, .white, tint: o, solid: false)
        p.box(-0.1, 0.1, 0.34, 0.41, 1.25, 1.35, .white, tint: 0, solid: false)
        p.box(-0.1, 0.1, 0.34, 0.41, 0.9, 1.0, .white, tint: 0, solid: false)
        return true
    }

    /// A fish-cleaning table with a sink and a hose reel. Footprint u +-1.0, v = 0...0.9; counter at 0.9 m.
    @discardableResult
    static func cleaningTable(_ p: Placer) -> Bool {
        guard p.reserve(-1.0, 1.0, 0, 0.9) else { return false }
        for lu in [-0.9, 0.9] as [Float] {
            for lv in [0.1, 0.75] as [Float] {
                p.box(lu - 0.04, lu + 0.04, lv - 0.04, lv + 0.04, 0, 0.88, .metal, tint: CityTint.darkConcrete)
            }
        }
        p.box(-1.0, -0.2, 0.0, 0.85, 0.88, 0.93, .steel, tint: CityTint.lightConcrete)
        p.box(0.2, 1.0, 0.0, 0.85, 0.88, 0.93, .steel, tint: CityTint.lightConcrete)
        p.box(-0.2, 0.2, 0.0, 0.85, 0.7, 0.75, .steel, tint: CityTint.darkConcrete, solid: false)
        p.box(-1.0, 1.0, 0.0, 0.06, 0.93, 1.1, .steel, tint: CityTint.lightConcrete)
        p.box(-0.04, 0.04, 0.04, 0.12, 0.93, 1.5, .metal, tint: CityTint.lightConcrete, solid: false)
        p.beam(float3(0, 1.5, 0.08), float3(0, 1.45, 0.4), radius: 0.025, .metal, tint: CityTint.lightConcrete)
        p.box(0.55, 0.9, 0.06, 0.12, 1.0, 1.35, .wagon, tint: paints[1], solid: false, shape: .cylinder)
        return true
    }

    /// A rustic lamp post with an arm and a lantern. Footprint u +-0.3, v = 0...0.5; 2.6 m, lantern overhanging.
    @discardableResult
    static func lanternPost(_ p: Placer) -> Bool {
        guard p.reserve(-0.3, 0.3, 0, 0.5) else { return false }
        p.box(-0.25, 0.25, 0.0, 0.5, 0, 0.18, rockMat, tint: CityTint.darkConcrete)
        p.box(-0.08, 0.08, 0.17, 0.33, 0.18, 2.6, .wood, tint: wetWood)
        p.beam(float3(0, 2.45, 0.25), float3(0, 2.45, 0.7), radius: 0.035, .iron, tint: CityTint.tar)
        p.beam(float3(0, 2.0, 0.25), float3(0, 2.4, 0.5), radius: 0.025, .iron, tint: CityTint.tar)
        p.prop("wooden_lantern_01", 0, 0.7, y: 2.3 + 0.16)
        return true
    }

    // MARK: sites: where arrangements build

    /// Where an arrangement builds: a way to get a placer on the ground at (x, z) facing a quarter turn, which squares are
    /// water, and a random stream. `Site(ctx)` is the real map; the gallery makes its own. Use the `ctx` forms of the
    /// arrangements in sections.
    final class Site {
        let place: (Float, Float, Int) -> Placer
        let wet: (Float, Float) -> Bool
        var rng: SplitMix
        /// Where stepping stones put their tops, relative to the bank.
        var stoneTop: Float = -0.1

        init(place: @escaping (Float, Float, Int) -> Placer, wet: @escaping (Float, Float) -> Bool, seed: UInt64) {
            self.place = place
            self.wet = wet
            rng = SplitMix(seed)
        }

        convenience init(_ ctx: DecorContext) {
            self.init(place: { ctx.outdoors($0, $1, turn: $2) }, wet: { ctx.space.at($0, $1) == 3 }, seed: ctx.rng.next())
        }

        /// Metres to the first water square from (x, z) along quarter turn `t`, if within `maxD`.
        func ahead(_ x: Float, _ z: Float, _ t: Int, maxD: Float = 16) -> Float? {
            let d = KitWaterfront.fwd[t]
            var k: Float = 0
            while k <= maxD {
                if wet(x + d.x * k, z + d.y * k) { return k }
                k += 1
            }
            return nil
        }

        /// The nearest water in the four directions.
        func shore(_ x: Float, _ z: Float, maxD: Float = 16) -> (k: Float, turn: Int)? {
            var best: (k: Float, turn: Int)?
            for t in 0..<4 {
                if let k = ahead(x, z, t, maxD: maxD), best == nil || k < best!.k { best = (k, t) }
            }
            return best
        }

        /// A placer `a` metres forward and `l` to the right of a point, facing quarter turn `t`.
        func spot(_ pos: float2, _ t: Int, along a: Float, lateral l: Float = 0) -> Placer {
            let q = pos + KitWaterfront.fwd[t] * a + KitWaterfront.rgt[t] * l
            return place(q.x, q.y, t)
        }
    }

    // MARK: arrangements

    /// Dresses a stretch of shore: walk from `a` to `b`, and wherever water is within 16 m, put a dock (with life ring,
    /// mooring posts, lanterns, a bait stand or cleaning table at its foot), a kayak rack with kayaks, a rowboat or an
    /// overturned boat, a lifeguard stand, reeds and rocks, facing the water. Returns how many features were built.
    @discardableResult
    static func dressShore(_ ctx: DecorContext, from a: float2, to b: float2, density: Float = 1) -> Int {
        dressShore(Site(ctx), from: a, to: b, density: density)
    }

    @discardableResult
    static func dressShore(_ s: Site, from a: float2, to b: float2, density: Float = 1) -> Int {
        let total = simd_length(b - a)
        guard total > 2 else { return 0 }
        let dir = (b - a) / total
        let step = 5.5 / max(density, 0.25)
        var placed = 0
        var lastDock: Float = -100, lastGuard: Float = -100
        var d: Float = 2.0
        while d < total {
            let pos = a + dir * d
            if let sh = s.shore(pos.x, pos.y), sh.k >= 1.5 {
                let t = sh.turn, k = sh.k
                let roll = s.rng.float()
                var ok = false
                if roll < 0.30 && d - lastDock > 24 {
                    ok = shoreDock(s, pos, k, t)
                    if ok { lastDock = d }
                } else if roll < 0.48 {
                    ok = shoreRacks(s, pos, k, t)
                } else if roll < 0.60 {
                    ok = shoreBoat(s, pos, k, t)
                } else if roll < 0.66 && d - lastGuard > 55 {
                    ok = lifeguardStand(s.spot(pos, t, along: k - 5.0))
                    if ok { lastGuard = d }
                } else if roll < 0.80 {
                    ok = shoreReeds(s, pos, k, t)
                } else {
                    ok = shoreRocks(s, pos, k, t)
                }
                if ok { placed += 1 }
            }
            d += step * s.rng.range(0.75, 1.35)
        }
        return placed
    }

    private static func shoreDock(_ s: Site, _ pos: float2, _ k: Float, _ t: Int) -> Bool {
        let len = s.rng.range(6, 11)
        let w: Float = s.rng.chance(0.5) ? 2.0 : 2.4
        let tHead = s.rng.chance(0.4), rails = s.rng.chance(0.3)
        let base = k - 3.0
        guard dock(s.spot(pos, t, along: base), length: len, width: w, tHead: tHead, rails: rails) else { return false }
        lifeRingPost(s.spot(pos, t, along: base + 0.4, lateral: w * 0.5 + 1.0))
        mooringPosts(s.spot(pos, t, along: base + 0.2, lateral: -(w * 0.5 + 2.6)), count: 2 + s.rng.int(2))
        if s.rng.chance(0.5) { lanternPost(s.spot(pos, t, along: base - 0.6, lateral: -(w * 0.5 + 0.9))) }
        let extra = s.rng.float()
        if extra < 0.3 { baitStand(s.spot(pos, t, along: base - 0.5, lateral: w * 0.5 + 3.4)) }
        else if extra < 0.6 { cleaningTable(s.spot(pos, t, along: base + 0.2, lateral: w * 0.5 + 2.4)) }
        return true
    }

    private static func shoreRacks(_ s: Site, _ pos: float2, _ k: Float, _ t: Int) -> Bool {
        let base = k - 4.5
        var ok = kayakRack(s.spot(pos, t, along: base), tiers: 2 + s.rng.int(2), seed: s.rng.next())
        let side: Float = s.rng.chance(0.5) ? 3.0 : -3.0
        if kayaks(s.spot(pos, t, along: k - 5.0, lateral: side), count: 2 + s.rng.int(2), seed: s.rng.next()) { ok = true }
        return ok
    }

    private static func shoreBoat(_ s: Site, _ pos: float2, _ k: Float, _ t: Int) -> Bool {
        let paint = paints[s.rng.int(paints.count)]
        let row = s.rng.chance(0.55)
        for back in [4.8, 6.0] as [Float] {
            let q = s.spot(pos, t, along: k - back)
            if row ? rowboat(q, tint: paint) : overturnedBoat(q, tint: paint) { return true }
        }
        return false
    }

    private static func shoreReeds(_ s: Site, _ pos: float2, _ k: Float, _ t: Int) -> Bool {
        var ok = false
        for back in [3.4, 2.4] as [Float] {
            if reedBed(s.spot(pos, t, along: k - back), width: s.rng.range(3, 5), depth: 2, seed: s.rng.next()) { ok = true; break }
        }
        if s.rng.chance(0.5) {
            let side: Float = s.rng.chance(0.5) ? 3.8 : -3.8
            if rockPile(s.spot(pos, t, along: k - 4.0, lateral: side), size: s.rng.range(1.8, 3.0), seed: s.rng.next()) { ok = true }
        }
        return ok
    }

    private static func shoreRocks(_ s: Site, _ pos: float2, _ k: Float, _ t: Int) -> Bool {
        let q = s.spot(pos, t, along: k - 4.2)
        let roll = s.rng.float()
        if roll < 0.4 { return rockPile(q, size: s.rng.range(2.0, 3.6), seed: s.rng.next()) }
        if roll < 0.65 { return boulder(q, size: s.rng.range(1.5, 2.6), seed: s.rng.next()) }
        if roll < 0.85 { return driftwood(q, seed: s.rng.next()) }
        return brush(q, kind: s.rng.int(2), size: s.rng.range(1.8, 3.0))
    }

    /// Scatters wild ground inside a circle: rock piles, boulders, fallen logs, log piles, stumps, brush, rubble, with
    /// lanes kept open through the middle both ways. `density` 1 is about one feature per 5.2 m cell, a quarter of cells
    /// left empty. Returns how many were built.
    @discardableResult
    static func wildGround(_ ctx: DecorContext, at c: float2, radius: Float, density: Float = 1) -> Int {
        wildGround(Site(ctx), at: c, radius: radius, density: density)
    }

    @discardableResult
    static func wildGround(_ s: Site, at c: float2, radius: Float, density: Float = 1) -> Int {
        let cell = 5.2 / sqrt(max(density, 0.2))
        let n = Int((radius * 2 / cell).rounded(.up)) + 1
        var placed = 0
        for j in 0..<n {
            for i in 0..<n {
                let x = -radius + (Float(i) + 0.5) * cell + s.rng.range(-0.35, 0.35) * cell
                let z = -radius + (Float(j) + 0.5) * cell + s.rng.range(-0.35, 0.35) * cell
                let roll = s.rng.float()
                let t = s.rng.int(4)
                guard simd_length(float2(x, z)) <= radius, abs(x) > 1.4, abs(z) > 1.4 else { continue }
                let q = s.place(c.x + x, c.y + z, t)
                var ok = false
                if roll < 0.20 { ok = rockPile(q, size: s.rng.range(1.8, 3.6), seed: s.rng.next()) }
                else if roll < 0.30 { ok = boulder(q, size: s.rng.range(1.4, 2.6), seed: s.rng.next()) }
                else if roll < 0.42 { ok = fallenLog(q, length: s.rng.range(3.5, 6.5), radius: s.rng.range(0.25, 0.45), seed: s.rng.next()) }
                else if roll < 0.48 { ok = logPile(q, length: s.rng.range(2.4, 3.4), rows: 2 + s.rng.int(2)) }
                else if roll < 0.58 { ok = stumps(q, count: 2 + s.rng.int(3), seed: s.rng.next()) }
                else if roll < 0.70 { ok = brush(q, kind: s.rng.int(2), size: s.rng.range(1.8, 3.0)) }
                else if roll < 0.76 { ok = rubblePile(q, width: s.rng.range(2, 3.6), depth: s.rng.range(1.8, 3), seed: s.rng.next()) }
                else if roll < 0.82 {
                    if s.shore(c.x + x, c.y + z, maxD: 8) != nil { ok = reedBed(q, width: 3, depth: 2, seed: s.rng.next()) }
                    else { ok = driftwood(q, seed: s.rng.next()) }
                }
                if ok { placed += 1 }
            }
        }
        return placed
    }

    /// A ruined compound centred on `c`, about `size` metres: ragged walls round the edge with doorways and fallen
    /// stretches, ruined corners, a half-collapsed archway on one side, a row of broken columns, rubble heaps inside.
    /// Cover everywhere, lanes through the doorways and gaps. Returns how many pieces were built.
    @discardableResult
    static func ruins(_ ctx: DecorContext, at c: float2, size: float2 = float2(14, 12)) -> Int {
        ruins(Site(ctx), at: c, size: size)
    }

    @discardableResult
    static func ruins(_ s: Site, at c: float2, size: float2 = float2(14, 12)) -> Int {
        let hx = max(size.x, 6) * 0.5, hz = max(size.y, 6) * 0.5
        let corners = [float2(c.x - hx, c.y - hz), float2(c.x + hx, c.y - hz), float2(c.x + hx, c.y + hz), float2(c.x - hx, c.y + hz)]
        let cs = min(3.6, min(hx, hz) * 0.8)
        var placed = 0
        for f in 0..<4 where s.rng.chance(0.7) {
            let o = corners[f] + rgt[f] * (cs * 0.5)
            if ruinCorner(s.place(o.x, o.y, f), size: cs, height: s.rng.range(2.2, 3.4), seed: s.rng.next()) { placed += 1 }
        }
        let archSide = s.rng.int(4)
        for f in 0..<4 {
            let len: Float = f % 2 == 0 ? hx * 2 : hz * 2
            var ranges: [(Float, Float)] = []
            let lo = cs + 0.8, hi = len - cs - 0.8
            if f == archSide, len >= 9 {
                let o = corners[f] + rgt[f] * (len * 0.5)
                if ruinArch(s.place(o.x, o.y, f), seed: s.rng.next()) {
                    placed += 1
                    ranges = [(lo, len * 0.5 - 2.7), (len * 0.5 + 2.7, hi)]
                }
            }
            if ranges.isEmpty { ranges = [(lo, hi)] }
            for (r0, r1) in ranges where r1 - r0 >= 2.0 {
                if s.rng.chance(0.2) {
                    let o = corners[f] + rgt[f] * ((r0 + r1) * 0.5)
                    if rubblePile(s.place(o.x, o.y, f), width: min(r1 - r0, 4), depth: 2.4, seed: s.rng.next()) { placed += 1 }
                    continue
                }
                var t0 = r0
                while r1 - t0 >= 2.0 {
                    var run = min(s.rng.range(3.5, 6.5), r1 - t0)
                    if r1 - (t0 + run) < 2.0 { run = r1 - t0 }
                    let o = corners[f] + rgt[f] * (t0 + run * 0.5)
                    if ruinWall(s.place(o.x, o.y, f), length: run, height: s.rng.range(1.6, 3.0), seed: s.rng.next(), doorway: s.rng.chance(0.5)) { placed += 1 }
                    t0 += run + 2.4
                }
            }
        }
        // Inside: columns along one side of the middle, rubble heaps, a boulder or two.
        if hx * 2 >= 10 {
            let z = c.y + s.rng.range(-hz * 0.45, -hz * 0.15) - 1.4
            if ruinColumns(s.place(c.x, z, 0), count: min(4, Int(hx * 2 / 3.5)), seed: s.rng.next()) { placed += 1 }
        }
        let heaps = 2 + Int(hx * hz / 30)
        for _ in 0..<heaps {
            let x = c.x + s.rng.range(-hx + 1.5, hx - 1.5), z = c.y + s.rng.range(-hz + 1.5, hz - 1.5)
            let q = s.place(x, z, s.rng.int(4))
            if s.rng.chance(0.6) {
                if rubblePile(q, width: s.rng.range(2, 3.4), depth: s.rng.range(1.8, 2.8), seed: s.rng.next()) { placed += 1 }
            } else if boulder(q, size: s.rng.range(1.4, 2.2), seed: s.rng.next()) {
                placed += 1
            }
        }
        return placed
    }

    /// Finds the creek running between `at` (on the near bank) and the far bank in direction `toward` (any vector, taken
    /// to the nearest quarter turn) and bridges it: stepping stones when it is narrow, a log bridge up to 9 m, a plank
    /// footbridge up to 24 m, with rocks and reeds on both banks. Returns false when there is no water ahead.
    @discardableResult
    static func creekCrossing(_ ctx: DecorContext, at c: float2, toward: float2) -> Bool {
        creekCrossing(Site(ctx), at: c, toward: toward)
    }

    @discardableResult
    static func creekCrossing(_ s: Site, at c: float2, toward: float2) -> Bool {
        let t = Placer.turn(facing: toward)
        let d = fwd[t]
        var k: Float = 0
        var w0: Float?
        while k <= 30 {
            if s.wet(c.x + d.x * k, c.y + d.y * k) { w0 = k; break }
            k += 1
        }
        guard let near = w0 else { return false }
        var k2 = near
        while k2 <= near + 40 && s.wet(c.x + d.x * k2, c.y + d.y * k2) { k2 += 1 }
        let width = k2 - near
        guard width >= 1, width <= 24 else { return false }
        let base = near - 3.0
        let length = k2 + 1 - base
        let q = s.spot(c, t, along: base)
        var ok = false
        if width <= 5 {
            ok = s.rng.chance(0.6)
                ? steppingStones(q, length: length, top: s.stoneTop, seed: s.rng.next())
                : logBridge(q, length: length, seed: s.rng.next())
        } else if width <= 9 && s.rng.chance(0.4) {
            ok = logBridge(q, length: length, seed: s.rng.next())
        } else {
            ok = footbridge(q, length: length, width: 1.8, rails: true)
        }
        if !ok && width <= 9 { ok = logBridge(q, length: length, seed: s.rng.next()) }
        guard ok else { return false }
        // Both banks: rocks, reeds, a lantern at the near end.
        for side in [-1, 1] as [Float] {
            rockPile(s.spot(c, t, along: near - 3.2, lateral: side * 3.6), size: s.rng.range(1.8, 3.0), seed: s.rng.next())
            reedBed(s.spot(c, t, along: near - 2.6, lateral: side * 6.4), width: 3.5, depth: 2, seed: s.rng.next())
            let far = s.spot(c, (t + 2) % 4, along: -(k2 + 1.2), lateral: -side * 3.6)
            boulder(far, size: s.rng.range(1.4, 2.2), seed: s.rng.next())
        }
        lanternPost(s.spot(c, t, along: near - 3.4, lateral: 1.8))
        return true
    }

    /// A boathouse set back from the water, with a dock running out from its front door, kayak racks and boats on the
    /// bank either side, and a lifeguard stand along the shore. `toward` is the direction of the water. Returns false if
    /// the boathouse itself does not fit.
    @discardableResult
    static func boathouseLanding(_ ctx: DecorContext, at c: float2, toward: float2) -> Bool {
        boathouseLanding(Site(ctx), at: c, toward: toward)
    }

    @discardableResult
    static func boathouseLanding(_ s: Site, at c: float2, toward: float2) -> Bool {
        let t = Placer.turn(facing: toward)
        let w: Float = 7, depth: Float = 5.5
        var along: Float = 0
        let shoreK = s.ahead(c.x, c.y, t, maxD: 40)
        if let k = shoreK { along = k - 1 - 2.6 - depth - 0.6 }
        guard boathouse(s.spot(c, t, along: along), width: w, depth: depth, tint: s.rng.chance(0.5) ? CityTint.lightConcrete : CityTint.limestone) else { return false }
        let front = along + depth + 0.6 + 0.55
        if shoreK != nil {
            let stub = max(1.0, (shoreK ?? 0) - 1 - front)
            dock(s.spot(c, t, along: front), length: s.rng.range(8, 12), width: 2.4, tHead: s.rng.chance(0.6), rails: false, stub: min(stub, 2.0))
        }
        let near = (shoreK ?? (along + depth + 5)) - 1
        for side in [-1, 1] as [Float] {
            let l = side * (w * 0.5 + 3.4)
            kayakRack(s.spot(c, t, along: along + 0.4, lateral: l), tiers: 3, seed: s.rng.next())
            kayaks(s.spot(c, t, along: along + 2.0, lateral: side * (w * 0.5 + 6.2)), count: 3, seed: s.rng.next())
            let q = s.spot(c, t, along: near - 4.8, lateral: side * (w * 0.5 + 3.2))
            if side < 0 { rowboat(q, tint: paints[s.rng.int(paints.count)]) } else { overturnedBoat(q, tint: paints[s.rng.int(paints.count)]) }
        }
        lifeguardStand(s.spot(c, t, along: near - 6.0, lateral: -(w * 0.5 + 10)))
        lanternPost(s.spot(c, t, along: along + depth + 0.6, lateral: 2.4))
        lifeRingPost(s.spot(c, t, along: along + depth + 0.7, lateral: -2.2))
        return true
    }

    /// A camp: a fire pit with log seats in the middle, logs and stumps, boulders and brush round it. `radius` is how far
    /// the camp spreads (6 is a small camp). Returns how many pieces were built.
    @discardableResult
    static func campsite(_ ctx: DecorContext, at c: float2, radius: Float = 6) -> Int {
        campsite(Site(ctx), at: c, radius: radius)
    }

    @discardableResult
    static func campsite(_ s: Site, at c: float2, radius: Float = 6) -> Int {
        let t0 = s.rng.int(4)
        let fireAt = c - fwd[t0] * 2.0
        var placed = campfire(s.place(fireAt.x, fireAt.y, t0), seed: s.rng.next()) ? 1 : 0
        guard placed > 0 || radius > 3 else { return 0 }
        let r = max(radius, 4.5)
        for k in 0..<14 {
            let a = s.rng.range(0, 2 * .pi), dist = s.rng.range(r * 0.55, r * 1.15)
            let x = c.x + cos(a) * dist, z = c.y + sin(a) * dist
            let q = s.place(x, z, s.rng.int(4))
            var ok = false
            switch k % 5 {
            case 0: ok = logPile(q, length: s.rng.range(2.2, 3.2), rows: 2 + s.rng.int(2))
            case 1: ok = stumps(q, count: 3, seed: s.rng.next())
            case 2: ok = boulder(q, size: s.rng.range(1.4, 2.4), seed: s.rng.next())
            case 3: ok = brush(q, kind: s.rng.int(2), size: s.rng.range(1.8, 2.8))
            default: ok = fallenLog(q, length: s.rng.range(3.5, 5.5), radius: s.rng.range(0.25, 0.4), seed: s.rng.next())
            }
            if ok { placed += 1 }
        }
        return placed
    }

    /// A raised plank walk from `a` to `b` in at most two straight legs (along the longer axis first, then the other), in
    /// 6 m tiles, with a railing on whichever side the water is, and a lantern post every 12 m or so. Returns how many
    /// tiles and posts were built.
    @discardableResult
    static func boardwalkRun(_ ctx: DecorContext, from a: float2, to b: float2, width: Float = 2.4) -> Int {
        boardwalkRun(Site(ctx), from: a, to: b, width: width)
    }

    @discardableResult
    static func boardwalkRun(_ s: Site, from a: float2, to b: float2, width: Float = 2.4) -> Int {
        let w = max(width, 1.4)
        let dx = b.x - a.x, dz = b.y - a.y
        let xFirst = abs(dx) >= abs(dz)
        let corner = xFirst ? float2(b.x, a.y) : float2(a.x, b.y)
        let bends = abs(dx) > 1 && abs(dz) > 1
        var placed = 0
        let legEnd = bends ? corner + (xFirst ? float2(dx > 0 ? 1 : -1, 0) : float2(0, dz > 0 ? 1 : -1)) * (w * 0.5) : b
        placed += walkLeg(s, a, legEnd, w)
        if bends {
            let dir2 = xFirst ? float2(0, dz > 0 ? 1 : -1) : float2(dx > 0 ? 1 : -1, 0)
            placed += walkLeg(s, corner + dir2 * (w * 0.5 + 0.03), b, w)
        }
        return placed
    }

    private static func walkLeg(_ s: Site, _ a: float2, _ b: float2, _ w: Float) -> Int {
        let v = b - a
        let L = simd_length(v)
        guard L > 1.0 else { return 0 }
        let t = (Placer.turn(facing: v) + 1) % 4   // the turn whose right runs along the leg
        let dir = rgt[t]
        let n = max(1, Int((L / 6).rounded(.up)))
        let tl = L / Float(n)
        var placed = 0
        for i in 0..<n {
            let ctr = a + dir * ((Float(i) + 0.5) * tl)
            let origin = ctr - fwd[t] * (w * 0.5)
            var rail = Rail.none
            let front = s.ahead(ctr.x, ctr.y, t, maxD: 7) != nil
            let back = s.ahead(ctr.x, ctr.y, (t + 2) % 4, maxD: 7) != nil
            if front && back { rail = .both } else if front { rail = .front } else if back { rail = .back }
            if boardwalk(s.place(origin.x, origin.y, t), length: tl - 0.04, width: w, rail: rail, gap: 0) { placed += 1 }
            if i % 2 == 1 && n > 1 || (n == 1 && L > 8) {
                let side = ctr + fwd[t] * (w * 0.5 + 0.9)
                if lanternPost(s.place(side.x, side.y, (t + 2) % 4)) { placed += 1 }
            }
        }
        return placed
    }

    // MARK: showcase

    private static func pond(_ p: Placer, _ u0: Float, _ u1: Float, _ v0: Float, _ v1: Float) {
        p.box(u0, u1, v0, v1, 0, 0.03, .white, tint: 53, solid: false, flags: CityBox.small)
    }

    /// A slot with water decals on its floor, and a `Site` that builds on it and treats those rectangles as water.
    private static func gallerySite(_ g: DecorGallery, _ name: String, width: Float, depth: Float,
                                    water rects: [(Float, Float, Float, Float)], view: Float? = nil) -> (Site, Placer) {
        // `view`: for close inspection the slot is declared smaller (so the camera comes closer) over the same ground.
        var p = view == nil ? g.slot(name, width: width, depth: depth) : g.slot(name, width: view!, depth: view!)
        let ox = p.origin.x, oz = p.origin.z
        if view != nil { p.area = RoomArea(bounds: WRect(ox - width * 0.5, ox + width * 0.5, oz, oz + depth), keep: []) }
        for r in rects { pond(p, r.0, r.1, r.2, r.3) }
        let area = p.area as? RoomArea
        let wrects = rects.map { WRect(ox + $0.0, ox + $0.1, oz + $0.2, oz + $0.3) }
        area?.keep.append(contentsOf: wrects)
        let b = g.b
        let y = p.origin.y
        let site = Site(place: { x, z, t in Placer(b, origin: float3(x, y, z), facing: t, area: area, interior: false, ctx: nil) },
                        wet: { x, z in wrects.contains { $0.contains(x, z) } }, seed: 20_240_611)
        site.stoneTop = 0.12
        return (site, p)
    }

    static func showcase(_ g: DecorGallery) {
        let env = ProcessInfo.processInfo.environment
        let stats = env["SLIPSTREAM_KITSTATS"] != nil
        // WF_ONLY=<slot name> WF_SIZE=<metres>: a single slot with the camera closer, for inspecting one piece.
        let only = env["WF_ONLY"]
        let closeSize = Float(env["WF_SIZE"] ?? "") ?? 6
        func counted(_ name: String, _ body: () -> Void) {
            let b0 = g.b.city.boxes.count, m0 = g.b.city.beams.count, p0 = g.b.city.props.count
            body()
            if stats {
                print("waterfront \(name): \(g.b.city.boxes.count - b0) boxes, \(g.b.city.beams.count - m0) beams, \(g.b.city.props.count - p0) props")
            }
        }
        /// One piece's slot: its size, a painted pond if it reaches over water, and the piece.
        func piece(_ name: String, _ w: Float, _ d: Float, pond rect: (Float, Float, Float, Float)? = nil, _ build: (Placer) -> Void) {
            if let o = only, o != name { return }
            var p = only == nil ? g.slot(name, width: w, depth: d) : g.slot(name, width: closeSize, depth: closeSize)
            if only != nil {
                let b = WRect(p.origin.x - 25, p.origin.x + 25, p.origin.z, p.origin.z + 40)
                p.area = RoomArea(bounds: b, keep: [])
            }
            if let r = rect { pond(p, r.0, r.1, r.2, r.3) }
            counted(name) { build(p) }
        }
        piece("dock", 5, 12, pond: (-2.5, 2.5, 2.0, 12)) { dock($0, length: 8, width: 2.2, rails: true) }
        piece("dock_thead", 7, 12, pond: (-3.5, 3.5, 2.0, 12)) { dock($0, length: 9, width: 2.2, tHead: true) }
        piece("boardwalk", 8, 5) { boardwalk($0, length: 7, width: 2.4, rail: .front) }
        piece("mooringPosts", 7, 2) { mooringPosts($0, count: 3) }
        piece("divingBoard", 5, 6, pond: (-2.5, 2.5, 1.5, 6)) { divingBoard($0.moved(0.4, 0)) }
        piece("kayakRack", 4.5, 2.5) { kayakRack($0, tiers: 3, seed: 3) }
        piece("kayaks", 4, 4) { kayaks($0, count: 3, seed: 5) }
        piece("rowboat", 3.5, 4.5) { rowboat($0) }
        piece("overturnedBoat", 3.5, 4.6) { overturnedBoat($0, tint: paints[1]) }
        piece("boathouse", 9, 7.5) { boathouse($0) }
        piece("lifeguardStand", 4, 2.5) { lifeguardStand($0.moved(-0.4, 0)) }
        piece("rockPile", 11, 4.2) {
            rockPile($0.moved(-3.6, 0), size: 1.8, seed: 2)
            rockPile($0.moved(-0.2, 0), size: 2.6, seed: 4)
            rockPile($0.moved(3.4, 0), size: 3.6, seed: 9)
        }
        piece("boulder", 3.5, 3) { boulder($0, size: 2.2, seed: 3) }
        piece("fallenLog", 7, 2.5) { fallenLog($0, length: 6, radius: 0.38, seed: 2) }
        piece("logPile", 4, 2.5) { logPile($0, length: 3, rows: 3) }
        piece("stumps", 3.5, 2.2) { stumps($0, count: 3, seed: 4) }
        piece("reedBed", 4.5, 2.8) { reedBed($0, width: 4, depth: 2.4, seed: 4) }
        piece("driftwood", 3.5, 2) { driftwood($0, seed: 2) }
        piece("brush", 6, 3) {
            brush($0.moved(-1.5, 0), kind: 0, size: 2.4)
            brush($0.moved(1.5, 0), kind: 1, size: 2.2)
        }
        piece("steppingStones", 4, 9, pond: (-2, 2, 1.5, 8)) { steppingStones($0, length: 8, top: 0.12, seed: 3) }
        piece("footbridge", 5, 12, pond: (-2.5, 2.5, 1.5, 10.5)) { footbridge($0, length: 12) }
        piece("logBridge", 4, 9, pond: (-2, 2, 1.4, 8)) { logBridge($0, length: 9, seed: 2) }
        piece("ruinWall", 8, 3.2) { ruinWall($0, length: 7, height: 2.6, seed: 3) }
        piece("ruinCorner", 6, 6) { ruinCorner($0, size: 5, height: 3, seed: 3) }
        piece("ruinArch", 5, 3) { ruinArch($0, seed: 2) }
        piece("ruinColumns", 11, 3.2) { ruinColumns($0, count: 4, seed: 5) }
        piece("rubblePile", 4, 3) { rubblePile($0, width: 3.4, depth: 2.6, seed: 3) }
        piece("campfire", 4.5, 4.2) { campfire($0) }
        piece("baitStand", 4, 3) { baitStand($0) }
        piece("lifeRingPost", 2, 1.4) { lifeRingPost($0) }
        piece("cleaningTable", 3, 2) { cleaningTable($0) }
        piece("lanternPost", 2, 1.5) { lanternPost($0) }

        // Arrangements.
        func arrangement(_ name: String, _ w: Float, _ d: Float, water: [(Float, Float, Float, Float)],
                         _ build: (Site, Float, Float) -> Void) {
            if let o = only, o != name { return }
            let (s, q) = gallerySite(g, name, width: w, depth: d, water: water, view: only == nil ? nil : closeSize)
            counted(name) { build(s, q.origin.x, q.origin.z) }
            if env["WF_ASCII"] != nil, let area = q.area as? RoomArea {
                // A plan view: # claimed (a piece and its walking gap), ~ water, . free.
                var out = "plan of \(name):\n"
                var z = area.bounds.z0 + 0.5
                while z < area.bounds.z1 {
                    var line = ""
                    var x = area.bounds.x0 + 0.5
                    while x < area.bounds.x1 {
                        let cell = WRect(x - 0.25, x + 0.25, z - 0.25, z + 0.25)
                        line += s.wet(x, z) ? "~" : (area.taken.contains { $0.overlaps(cell) } ? "#" : ".")
                        x += 1
                    }
                    out += line + "\n"
                    z += 1
                }
                print(out)
            }
        }
        arrangement("dressShore", 44, 26, water: [(-22, 22, 15, 26)]) { s, x, z in
            dressShore(s, from: float2(x - 19, z + 9), to: float2(x + 19, z + 9))
        }
        arrangement("wildGround", 34, 34, water: []) { s, x, z in wildGround(s, at: float2(x, z + 17), radius: 15) }
        arrangement("ruins", 28, 26, water: []) { s, x, z in ruins(s, at: float2(x, z + 13), size: float2(18, 16)) }
        arrangement("creekCrossing", 36, 20, water: [(-17, -7, 7, 10), (-5, 5, 7, 14), (7, 17, 7, 18)]) { s, x, z in
            for cx in [-12, 0, 12] as [Float] { creekCrossing(s, at: float2(x + cx, z + 1.5), toward: float2(0, 1)) }
        }
        arrangement("boathouseLanding", 36, 30, water: [(-18, 18, 19, 30)]) { s, x, z in
            boathouseLanding(s, at: float2(x, z + 4), toward: float2(0, 1))
        }
        arrangement("campsite", 20, 20, water: []) { s, x, z in campsite(s, at: float2(x, z + 10), radius: 7) }
        arrangement("boardwalkRun", 36, 20, water: [(-18, 18, 15, 20)]) { s, x, z in
            boardwalkRun(s, from: float2(x - 14, z + 4), to: float2(x + 12, z + 11))
        }
    }
}
