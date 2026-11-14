import Foundation
import simd

/// Section 14: Greenbelt. The Barton Creek greenbelt and the wild far south.
/// Decorated with the kits in `Decor/Kits/` (catalog: `Docs/decor/`). See `Docs/decor/SECTIONS.md` for the rules.
///
/// What is here: Barton Hills (ranch houses on cedar slopes, all furnished), the east rim of the Barton Creek canyon with
/// a trailhead, an overlook and the Cedar Break trail running south-west into the wild: camps, ruins, deer stands and
/// boulder fields. East of Lamar the Bouldin lawns hold a park; south of Ben White there is a ranch, a food-truck lot and
/// a subdivision going up. Ben White, MoPac and Lamar have pile-ups and a police blockade to fight round.
struct S14Greenbelt: DecorSectionPlan {
    let name = "Greenbelt"

    /// A place people fight over: houses near it get fuller interiors.
    struct Hot {
        var p: float2
        var r: Float
    }

    private let memo = S14Memo()

    func decorate(_ ctx: DecorContext) {
        memo.camp = nil; memo.ruins = nil; memo.park = nil; memo.blockade = nil; memo.stand = nil; memo.ranch = nil; memo.site = nil
        var hot: [Hot] = []

        // The Cedar Break trail runs from the MoPac rim south-west into the cedar.
        let trail: [float2] = AustinPlan.current.kind == .compact ? S14Greenbelt.compactTrail : [float2(-1135, 1215), float2(-1215, 1285), float2(-1300, 1385), float2(-1385, 1485), float2(-1455, 1565),
                               float2(-1540, 1655), float2(-1625, 1745), float2(-1700, 1830), float2(-1760, 1905)]
        paintTrail(ctx, trail)

        trailhead(ctx, trail, &hot)
        wild(ctx, trail, &hot)
        boulderFields(ctx, trail)
        parks(ctx, &hot)
        south(ctx, &hot)
        highways(ctx)
        houses(ctx, hot)
        fill(ctx)
        showcases(ctx, hot)
    }

    /// On Austin Compact the canyon runs west from MoPac: the trail follows its south rim.
    static let compactTrail: [float2] = [float2(-785, 708), float2(-815, 705), float2(-845, 700), float2(-875, 695), float2(-905, 690),
                                         float2(-935, 684), float2(-960, 679), float2(-980, 675), float2(-995, 672)]

    // MARK: helpers

    /// A free, flat rectangle `w` by `d` somewhere in `rc`, or nil.
    private func flatSpot(_ ctx: DecorContext, in rc: WRect, w: Float, d: Float, tries: Int = 300) -> WRect? {
        guard rc.x1 - rc.x0 > w, rc.z1 - rc.z0 > d else { return nil }
        for _ in 0..<tries {
            let x = ctx.rng.range(rc.x0 + w / 2, rc.x1 - w / 2), z = ctx.rng.range(rc.z0 + d / 2, rc.z1 - d / 2)
            let r = WRect(x - w / 2, x + w / 2, z - d / 2, z + d / 2)
            if ctx.space.isClear(r, y: 0) { return r }
        }
        return nil
    }

    /// A rectangle `w` by `d` in `rc` where at least `frac` of the 4 m squares are free and flat: for arrangements that skip
    /// the pieces that do not fit.
    private func roomySpot(_ ctx: DecorContext, in rc: WRect, w: Float, d: Float, frac: Float, tries: Int = 400) -> WRect? {
        guard rc.x1 - rc.x0 > w, rc.z1 - rc.z0 > d else { return nil }
        for _ in 0..<tries {
            let x = ctx.rng.range(rc.x0 + w / 2, rc.x1 - w / 2), z = ctx.rng.range(rc.z0 + d / 2, rc.z1 - d / 2)
            let r = WRect(x - w / 2, x + w / 2, z - d / 2, z + d / 2)
            var ok = 0, n = 0
            var zz = r.z0
            while zz < r.z1 {
                var xx = r.x0
                while xx < r.x1 {
                    n += 1
                    if ctx.space.isClear(WRect(xx, xx + 4, zz, zz + 4), y: 0) { ok += 1 }
                    xx += 4
                }
                zz += 4
            }
            if Float(ok) / Float(n) >= frac { return r }
        }
        return nil
    }

    /// Tries `f` at random points within `radius` of `c` until it builds something; the point where it did.
    @discardableResult
    private func near(_ ctx: DecorContext, _ c: float2, _ radius: Float, tries: Int = 40, _ f: (float2) -> Bool) -> float2? {
        for _ in 0..<tries {
            let a = ctx.rng.range(0, 2 * .pi), d = ctx.rng.range(0, radius)
            let p = c + float2(cos(a), sin(a)) * d
            if f(p) { return p }
        }
        return nil
    }

    private func lootAt(_ ctx: DecorContext, _ c: float2, radius: Float, tier: Int) {
        near(ctx, c, radius, tries: 30) { p in
            let q = ctx.outdoors(p.x, p.y, turn: 0)
            guard q.reserve(-0.6, 0.6, -0.6, 0.6, gap: 0.3) else { return false }
            q.loot(0, 0, tier: tier)
            return true
        }
    }

    private func keepOpen(_ ctx: DecorContext, _ c: float2, _ r: Float) {
        ctx.b.take(c.x - r, c.x + r, c.y - r, c.y + r, 3)
    }

    private func paintTrail(_ ctx: DecorContext, _ path: [float2]) {
        for i in 0..<(path.count - 1) {
            let a = path[i], b = path[i + 1]
            let n = Int(length(b - a) / 6) + 1
            for k in 0..<n {
                let p0 = a + (b - a) * (Float(k) / Float(n)), p1 = a + (b - a) * (Float(k + 1) / Float(n))
                let m = (p0 + p1) * 0.5
                guard ctx.inSection(m.x, m.y), ctx.space.at(m.x, m.y) == 0 else { continue }
                ctx.b.city.paintLine([p0, p1], width: 2.4, .dirt, unless: { $0 == .asphalt || $0 == .sidewalk })
            }
        }
    }

    // MARK: trailhead, rim, deer stands

    private func trailhead(_ ctx: DecorContext, _ trail: [float2], _ hot: inout [Hot]) {
        // A small lot, a map kiosk, a rest stop and the way in, on the east rim by MoPac.
        let compact = AustinPlan.current.kind == .compact
        let zone = compact ? WRect(-780, -700, 690, 790) : WRect(-1290, -1100, 1200, 1360)
        var lotAt = compact ? float2(-740, 735) : float2(-1180, 1280)
        if let lot = flatSpot(ctx, in: zone, w: 18, d: 9) ?? roomySpot(ctx, in: zone, w: 18, d: 10, frac: 0.7) {
            lotAt = lot.center
            KitVehicles.parkingLot(ctx, area: lot, fleet: .everyday, fill: 0.55)
            keepOpen(ctx, lotAt, 14)
        }
        near(ctx, lotAt + float2(0, 9), 12) { p in KitPark.trailMapKiosk(ctx.outdoors(p.x, p.y, turn: 0)) }
        near(ctx, lotAt + float2(10, -2), 14) { p in KitPark.picnicGrove(ctx, at: p, radius: 7.5) > 0 }
        near(ctx, trail[0], 6) { p in KitPark.parkEntrance(ctx.outdoors(p.x, p.y, turn: 1), width: 3) }
        lootAt(ctx, lotAt, radius: 14, tier: 1)
        lootAt(ctx, lotAt, radius: 18, tier: 0)
        lootAt(ctx, lotAt, radius: 20, tier: 0)
        hot.append(Hot(p: lotAt, r: 110))

        KitPark.trailDress(ctx, path: trail, spacing: 52)

        // The overlook: a gazebo, a deer stand to look down the canyon from, rocks to take cover behind.
        let overlook = trail[1] + float2(6, 4)
        let gaz = near(ctx, overlook, 16) { p in KitPark.gazebo(ctx.outdoors(p.x, p.y, turn: 1), size: 4.2) }
        if let g = gaz { lootAt(ctx, g, radius: 8, tier: 1); hot.append(Hot(p: g, r: 90)) }
        let ds1 = near(ctx, overlook + float2(-10, -4), 70, tries: 160) { p in deerStand(ctx.outdoors(p.x, p.y, turn: 1), ctx: ctx) }
        if let d = ds1 { memo.stand = d }
        KitWaterfront.wildGround(ctx, at: overlook + float2(18, 10), radius: 14, density: 1)
    }

    // MARK: the wild: camps, ruins, deer stands, wild ground

    private func wild(_ ctx: DecorContext, _ trail: [float2], _ hot: inout [Hot]) {
        // Camps beside the trail, one every so often.
        for k in [2, 3, 5, 7] {
            let c = trail[k] + float2(ctx.rng.range(-26, 26), ctx.rng.range(-18, 22))
            if let spot = flatSpot(ctx, in: WRect(c.x - 22, c.x + 22, c.y - 22, c.y + 22), w: 15, d: 13) {
                let m = spot.center
                ctx.b.city.paintDisc(m.x, m.y, radius: 7, .dirt, unless: { $0 == .asphalt })
                KitWaterfront.campsite(ctx, at: m, radius: 6.5)
                KitWaterfront.wildGround(ctx, at: m, radius: 14, density: 1)
                lootAt(ctx, m, radius: 9, tier: 1)
                lootAt(ctx, m, radius: 10, tier: 1)
                lootAt(ctx, m, radius: 11, tier: 0)
                keepOpen(ctx, m, 12)
                hot.append(Hot(p: m, r: 100))
                if campAt == nil { campAt = m }
            }
        }
        // The ruins of an old limestone ranch house and a kiln, deep in the cedar, on the flattest ground near the trail.
        var ruinsBuilt = 0
        for k in [4, 6, 3, 7, 5, 8] where ruinsBuilt < 2 {
            let sz = ruinsBuilt == 0 ? float2(20, 16) : float2(16, 13)
            let c = trail[k]
            guard let spot = roomySpot(ctx, in: WRect(c.x - 130, c.x + 130, c.y - 130, c.y + 130), w: sz.x + 3, d: sz.y + 3, frac: 0.85, tries: 600) else { continue }
            let m = spot.center
            if let first = ruinsAt, length(first - m) < 140 { continue }
            let built = KitWaterfront.ruins(ctx, at: m, size: sz)
            guard built > 0 else { continue }
            ruinsBuilt += 1
            lootAt(ctx, m, radius: 6, tier: 2)
            lootAt(ctx, m, radius: 8, tier: 1)
            lootAt(ctx, m, radius: 9, tier: 1)
            lootAt(ctx, m, radius: 10, tier: 1)
            lootAt(ctx, m, radius: 11, tier: 0)
            keepOpen(ctx, m, 15)
            hot.append(Hot(p: m, r: 100))
            if ruinsAt == nil { ruinsAt = m }
        }
        // A deer stand out on the far point, and cover in the cedar between.
        let ds2 = near(ctx, trail[7] + float2(20, -30), 30) { p in deerStand(ctx.outdoors(p.x, p.y, turn: 2), ctx: ctx) }
        if let d = ds2 { hot.append(Hot(p: d, r: 80)) }
        let wide = AustinPlan.current.kind == .compact ? WRect(-1000, -700, 690, 800) : WRect(-1960, -1330, 1560, 2030)
        for _ in 0..<16 {
            let c = float2(ctx.rng.range(wide.x0, wide.x1), ctx.rng.range(wide.z0, wide.z1))
            guard ctx.inSection(c.x, c.y) else { continue }
            KitWaterfront.wildGround(ctx, at: c, radius: 15, density: 1.1)
        }
        // A few brush fires' worth of old junk at the far end of the trail: a squatters' camp.
        near(ctx, trail[8], 30) { p in
            let n = KitCover.cluster(ctx, at: p, radius: 9, density: 0.8, style: .junk)
            return n > 0
        }
    }

    private func boulderFields(_ ctx: DecorContext, _ trail: [float2]) {
        // Boulders as props: one prop each and a hidden collision block, so the greenbelt gets plenty of chest-high cover.
        for i in 0..<(trail.count - 1) {
            let a = trail[i], b = trail[i + 1]
            let n = Int(length(b - a) / 9)
            for k in 0..<n {
                let base = a + (b - a) * (Float(k) / Float(n))
                let side = ctx.rng.chance(0.5) ? Float(1) : -1
                let off = float2(-(b - a).y, (b - a).x) / length(b - a) * side * ctx.rng.range(5, 22)
                let p = base + off
                guard ctx.inSection(p.x, p.y) else { continue }
                rock(ctx, p, big: ctx.rng.chance(0.25))
            }
        }
        // Brush and fallen cedar along the trail: concealment and crouch cover.
        for i in 0..<(trail.count - 1) {
            let a = trail[i], b = trail[i + 1]
            let dir = (b - a) / length(b - a)
            let nrm = float2(-dir.y, dir.x)
            var t: Float = 0
            let len = length(b - a)
            while t < len {
                t += ctx.rng.range(9, 18)
                let p = a + dir * t + nrm * (ctx.rng.chance(0.5) ? 1 : -1) * ctx.rng.range(3.5, 13)
                guard ctx.inSection(p.x, p.y) else { continue }
                if ctx.rng.chance(0.22) {
                    KitWaterfront.fallenLog(ctx.outdoors(p.x, p.y, turn: ctx.rng.int(4)), length: ctx.rng.range(4, 6.5), radius: ctx.rng.range(0.32, 0.45), seed: ctx.rng.next())
                } else {
                    KitWaterfront.brush(ctx.outdoors(p.x, p.y, turn: ctx.rng.int(4)), kind: ctx.rng.int(2), size: ctx.rng.range(1.8, 3.0))
                }
            }
        }
        // Rocky knolls where the rim falls away.
        for _ in 0..<5 {
            let c = float2(ctx.rng.range(-1290, -1130), ctx.rng.range(1215, 1340))
            guard ctx.inSection(c.x, c.y) else { continue }
            for _ in 0..<9 { rock(ctx, c + float2(ctx.rng.range(-9, 9), ctx.rng.range(-9, 9)), big: ctx.rng.chance(0.35)) }
        }
    }

    private func rock(_ ctx: DecorContext, _ p: float2, big: Bool) {
        let s = big ? ctx.rng.range(1.0, 1.4) : ctx.rng.range(0.55, 0.9)
        let half = 1.5 * s + 0.3
        let q = ctx.outdoors(p.x, p.y, turn: 0)
        guard q.reserve(-half, half, -half, half, gap: 0.9) else { return }
        let model = ["fr_rock_a", "fr_rock_b", "fr_rock_c"][ctx.rng.int(3)]
        q.prop(model, 0, 0, y: -0.25, yaw: ctx.rng.range(0, 6.28), scale: s * (model == "fr_rock_c" ? 1.5 : model == "fr_rock_b" ? 0.7 : 1.0),
               solid: float3(3.0, 1.2, 3.0))
    }

    private var campAt: float2? {
        get { memo.camp }
        nonmutating set { memo.camp = newValue }
    }
    private var ruinsAt: float2? {
        get { memo.ruins }
        nonmutating set { memo.ruins = newValue }
    }

    /// A hunting blind on stilts with a stair up the side: a perch over the trail.
    @discardableResult
    private func deerStand(_ p: Placer, ctx: DecorContext) -> Bool {
        guard p.reserve(-1.7, 2.7, -0.5, 4.0, gap: 0.6) else { return false }
        let wood = CityMat.wood, tint = CityTint.mud
        for (u, v) in [(-1.15, 0.0), (0.95, 0.0), (-1.15, 2.15), (0.95, 2.15)] as [(Float, Float)] {
            p.box(u, u + 0.2, v, v + 0.2, 0, 4.5, wood, tint: tint)
        }
        p.box(-1.25, 1.25, -0.05, 2.45, 2.6, 2.8, wood, tint: tint)
        // Rails (the stair side keeps a gap where the top step lands).
        p.box(-1.25, 1.25, -0.05, 0.03, 2.8, 3.7, wood, tint: tint)
        p.box(-1.25, -1.17, 0, 2.45, 2.8, 3.7, wood, tint: tint)
        p.box(-1.25, 1.25, 2.37, 2.45, 2.8, 3.7, wood, tint: tint)
        p.box(1.17, 1.25, 1.5, 2.45, 2.8, 3.7, wood, tint: tint)
        p.box(-1.5, 1.5, -0.3, 2.75, 4.5, 4.65, .metal, tint: 6)
        for k in 1...6 {
            let v0 = 0.55 + Float(6 - k) * 0.55
            p.box(1.25, 2.25, v0, v0 + 0.55, 0, 0.4 * Float(k), wood, tint: tint)
        }
        p.loot(0, 1.2, y: 2.8, tier: 2)
        return true
    }

    // MARK: parks

    private func parks(_ ctx: DecorContext, _ hot: inout [Hot]) {
        // Bouldin Creek: a ball field, courts, a playground and picnic groves on the big lawns east of Lamar.
        park(ctx, WRect(-560, -200, 1240, 1880), &hot, big: true)
        // Barton Hills: a smaller one between the school lots and Lamar.
        park(ctx, WRect(-1100, -630, 1200, 1880), &hot, big: false)
    }

    private func park(_ ctx: DecorContext, _ rect: WRect, _ hot: inout [Hot], big: Bool) {
        let turn = ctx.rng.int(4)
        var centre: float2?
        if let b = KitPark.findSpot(ctx, in: rect, u: -11...11, v: -2...20, turn: turn) {
            KitPark.ballfield(ctx, at: b, turn: turn)
            centre = b + float2(0, 9)
        }
        guard let c = centre ?? KitPark.findSpot(ctx, in: rect, u: -7...7, v: 0...12) else { return }
        let sub = WRect(c.x - 75, c.x + 75, c.y - 75, c.y + 75)
        var made = 0
        if let s = KitPark.findSpot(ctx, in: sub, u: -7...7, v: -0.8...20.8, turn: 1) { made += KitPark.courtYard(ctx, at: s, turn: 1) }
        if big, let s = KitPark.findSpot(ctx, in: sub, u: -7...7, v: -0.8...20.8, turn: 3) { made += KitPark.courtYard(ctx, at: s, turn: 3) }
        near(ctx, c, 70) { p in KitPark.playground(ctx, at: p, radius: 9) > 0 }
        near(ctx, c, 70) { p in KitPark.picnicGrove(ctx, at: p, radius: big ? 11 : 8) > 0 }
        if big { near(ctx, c, 75) { p in KitPark.picnicGrove(ctx, at: p, radius: 8) > 0 } }
        if let s = KitPark.findSpot(ctx, in: sub, u: -4.5...4.5, v: 0...12, turn: ctx.rng.int(4)) {
            KitPark.barbecueArea(ctx, at: s, turn: 0)
            lootAt(ctx, s + float2(0, 4), radius: 8, tier: 1)
        }
        if big {
            if let s = KitPark.findSpot(ctx, in: sub, u: -8.5...8.5, v: 0...9.5, turn: 0) {
                KitPark.foodTruckPatio(ctx, at: s, turn: 0, tables: 4, bay: true, truck: { KitVehicles.foodTruck($0) })
                lootAt(ctx, s + float2(0, 5), radius: 9, tier: 1)
            }
            if let s = KitPark.findSpot(ctx, in: sub, u: -6...6, v: 0...20, turn: 0) { KitPark.concertLawn(ctx, at: s, width: 9, turn: 0) }
        }
        lootAt(ctx, c, radius: 25, tier: 0)
        lootAt(ctx, c, radius: 30, tier: 0)
        lootAt(ctx, c, radius: 35, tier: 1)
        lootAt(ctx, c, radius: 40, tier: 0)
        keepOpen(ctx, c, big ? 65 : 45)
        hot.append(Hot(p: c, r: big ? 140 : 110))
        if parkAt == nil { parkAt = c }
        _ = made
    }

    private var parkAt: float2? {
        get { memo.park }
        nonmutating set { memo.park = newValue }
    }

    // MARK: south of Ben White: ranch, food trucks, a subdivision going up

    private func south(_ ctx: DecorContext, _ hot: inout [Hot]) {
        let zone = WRect(-1100, -140, 1932, 2036)
        // The ranch: a hay barn, a corral, a water tank and a silo.
        if let r = flatSpot(ctx, in: zone, w: 36, d: 26, tries: 500) {
            ranch(ctx, r)
            keepOpen(ctx, r.center, 22)
            hot.append(Hot(p: r.center, r: 130))
            ranchAt = r.center
        }
        // A subdivision being built, behind its hoarding.
        if let r = roomySpot(ctx, in: zone, w: 44, d: 32, frac: 0.6) ?? roomySpot(ctx, in: zone, w: 32, d: 24, frac: 0.6) {
            let cs = KitCover.constructionSite(ctx, rect: r, fenced: true)
            lootAt(ctx, r.center, radius: 14, tier: 1)
            lootAt(ctx, r.center, radius: 16, tier: 1)
            lootAt(ctx, r.center, radius: 16, tier: 0)
            lootAt(ctx, r.center, radius: 18, tier: 1)
            keepOpen(ctx, r.center, 28)
            hot.append(Hot(p: r.center, r: 120))
            siteAt = r.center
        }
        // Hill Country food trucks on the Ben White shoulder.
        for _ in 0..<2 {
            if let s = KitPark.findSpot(ctx, in: zone, u: -8.5...8.5, v: 0...9.5, turn: 2) {
                KitPark.foodTruckPatio(ctx, at: s, turn: 2, tables: 5, bay: true, truck: { KitVehicles.foodTruck($0) })
                lootAt(ctx, s, radius: 8, tier: 1)
                hot.append(Hot(p: s, r: 90))
            }
        }
        // A deer stand over the cedar.
        near(ctx, float2(-1000, 1990), 100) { p in deerStand(ctx.outdoors(p.x, p.y, turn: 0), ctx: ctx) }
    }

    private var ranchAt: float2? {
        get { memo.ranch }
        nonmutating set { memo.ranch = newValue }
    }
    private var siteAt: float2? {
        get { memo.site }
        nonmutating set { memo.site = newValue }
    }

    private func ranch(_ ctx: DecorContext, _ r: WRect) {
        let c = r.center
        // The barn: back wall to the north, open front to the south (toward Ben White).
        let barn = ctx.outdoors(c.x, r.z0 + 2, turn: 0)
        let red = CityTint.plain
        if barn.reserve(-7.6, 7.6, -0.6, 9.6, gap: 1.0) {
            barn.box(-7, 7, 0, 9, -0.6, 0.12, .concrete, tint: CityTint.lightConcrete, solid: true)
            barn.box(-7, 7, 0, 0.3, 0, 4.0, .wagon, tint: red)                            // back
            barn.box(-7, -6.7, 0.3, 8.7, 0, 4.0, .wagon, tint: red)                       // west end
            barn.box(6.7, 7, 0.3, 4.0, 0, 4.0, .wagon, tint: red)                         // east end with a doorway
            barn.box(6.7, 7, 5.8, 8.7, 0, 4.0, .wagon, tint: red)
            barn.box(6.7, 7, 4.0, 5.8, 2.4, 4.0, .wagon, tint: red)
            barn.box(-7, -2.4, 8.7, 9, 0, 4.0, .wagon, tint: red)                         // front, 4.8 m open in the middle
            barn.box(2.4, 7, 8.7, 9, 0, 4.0, .wagon, tint: red)
            barn.box(-2.4, 2.4, 8.7, 9, 2.8, 4.0, .wagon, tint: red)
            barn.box(-7.5, 7.5, -0.5, 9.5, 4.0, 6.6, .metal, tint: 6, shape: .gableX)
            // hay
            for (u, v) in [(-6.0, 1.2), (-4.9, 1.2), (-6.0, 2.3), (-5.5, 1.2), (4.2, 1.2), (5.3, 1.2), (4.7, 1.2)] as [(Float, Float)] {
                barn.box(u, u + 1.0, v, v + 0.9, 0, 0.9, .dirt, tint: CityTint.sand)
            }
            barn.box(-6, -4.5, 1.2, 2.1, 0.9, 1.8, .dirt, tint: CityTint.sand)
            barn.box(-1.5, 0.6, 5.2, 6.3, 0, 1.1, .dirt, tint: CityTint.sand)
            barn.loot(-5, 4, tier: 1)
            barn.loot(4.5, 3, tier: 1)
            barn.loot(0, 2.2, tier: 2)
        }
        // A silo beside the barn.
        let silo = ctx.outdoors(c.x + 12.5, r.z0 + 4, turn: 0)
        if silo.reserve(-2, 2, -2, 2, gap: 0.8) {
            silo.box(-1.8, 1.8, -1.8, 1.8, 0, 9.5, .steel, tint: CityTint.lightConcrete, shape: .cylinder)
            silo.box(-1.9, 1.9, -1.9, 1.9, 9.5, 10.2, .metal, tint: 6, shape: .dome)
        }
        // The corral in front: a splitrail pen, a trough, bales, a pickup.
        let pen = WRect(c.x - 11, c.x + 5, r.z0 + 13, r.z1 - 1)
        KitPark.fenceEnclosure(ctx, pen, style: .splitRail, gates: 2)
        let trough = ctx.outdoors(c.x - 3, pen.z1 - 3, turn: 0)
        if trough.reserve(-1.3, 1.3, -0.4, 0.4) { trough.box(-1.2, 1.2, -0.35, 0.35, 0, 0.7, .metal, tint: 6) }
        for k in 0..<4 {
            let b = ctx.outdoors(pen.x0 + 3 + Float(k) * 3.2, pen.z0 + 3, turn: 0)
            if b.reserve(-0.6, 0.6, -0.5, 0.5, gap: 0.6) { b.box(-0.55, 0.55, -0.45, 0.45, 0, 0.95, .dirt, tint: CityTint.sand) }
        }
        near(ctx, float2(c.x + 12, r.z1 - 6), 5, tries: 15) { p in KitVehicles.pickup(ctx.outdoors(p.x, p.y, turn: 1), color: 4, load: true) }
        near(ctx, float2(c.x + 12, r.z0 + 12), 6, tries: 15) { p in KitRooftop.waterTank(ctx.outdoors(p.x, p.y, turn: 0)) }
        lootAt(ctx, float2(c.x - 3, pen.z0 + 6), radius: 6, tier: 1)
        lootAt(ctx, float2(c.x + 8, r.z1 - 4), radius: 6, tier: 0)
    }

    // MARK: Ben White, MoPac and Lamar

    private func highways(_ ctx: DecorContext) {
        ctx.space.allowRoad = true
        defer { ctx.space.allowRoad = false }
        var counts: [Int] = []
        // Ben White at a standstill: pile-ups every so often with lanes left between the cars.
        for x: Float in [-1230, -1040, -880, -690, -520, -360, -230] {
            counts.append(KitVehicles.carCluster(ctx, at: float2(x + ctx.rng.range(-20, 20), 1900 + ctx.rng.range(-3, 3)), radius: 14, count: 14))
        }
        // MoPac and Lamar.
        for z: Float in [1330, 1480, 1640, 1790] {
            counts.append(KitVehicles.carCluster(ctx, at: float2(-1150 + ctx.rng.range(-3, 3), z + ctx.rng.range(-30, 30)), radius: 13, count: 12))
        }
        for z: Float in [1380, 1700] {
            counts.append(KitVehicles.carCluster(ctx, at: float2(-600 + ctx.rng.range(-2, 2), z + ctx.rng.range(-30, 30)), radius: 11, count: 9))
        }
        // A police blockade across MoPac, a roadblock on Lamar and sandbags on Ben White, each where the road is flattest.
        let zm = flattestAcross(ctx, x0: -1168, x1: -1132, zs: Array(stride(from: Float(1260), through: 1840, by: 6)))
        counts.append(KitVehicles.policeBlockade(ctx, from: float2(-1168, zm), to: float2(-1132, zm)))
        let zl = flattestAcross(ctx, x0: -614, x1: -586, zs: Array(stride(from: Float(1260), through: 1840, by: 6)))
        counts.append(KitCover.barricadeLine(ctx, from: float2(-614, zl), to: float2(-586, zl), kind: .jerseyTall, runLength: 8, gapWidth: 3, onRoad: true))
        counts.append(KitCover.barricadeLine(ctx, from: float2(-1252, 1884), to: float2(-1252, 1916), kind: .sandbag, runLength: 8, gapWidth: 2.4, onRoad: true))
        blockadeAt = float2(-1150, zm)
    }

    /// The z where the strip x0...x1 is flattest.
    private func flattestAcross(_ ctx: DecorContext, x0: Float, x1: Float, zs: [Float]) -> Float {
        var best = zs[0], bestV = Float.greatestFiniteMagnitude
        for z in zs {
            let (lo, hi) = ctx.b.groundRange(x0, x1, z - 3, z + 3)
            let v = hi - lo + abs(z - 1560) * 0.0005
            if v < bestV { bestV = v; best = z }
        }
        return best
    }

    private var blockadeAt: float2? {
        get { memo.blockade }
        nonmutating set { memo.blockade = newValue }
    }

    // MARK: houses

    private func houses(_ ctx: DecorContext, _ hot: [Hot]) {
        for r in ctx.buildings {
            let c = r.center
            var tier = 0
            if hot.contains(where: { length($0.p - c) < $0.r }) || abs(c.x + 1150) < 55 || abs(c.x + 600) < 45 { tier = 1 }
            let mansion = r.spec.floors == 2 && r.inner.width * r.inner.depth > 230
            if r.spec.floors == 2 && r.spec.roof == .flat { tier = 2 } else if mansion { tier = Swift.max(tier, 1) } else if tier == 1 && ctx.rng.chance(0.12) { tier = 2 } else if tier == 0 && ctx.rng.chance(0.06) { tier = 1 }
            furnishHouse(r, tier: tier, ctx)
            if let roof = DecorRoof(record: r), r.hasFlatRoofAccess { KitRooftop.dressRoof(roof, ctx) }
            switch tier {
            case 2: _ = KitYard.dressHouseYard(ctx, house: r, density: 0.5)
            case 1: if ctx.rng.chance(0.5) { _ = KitYard.dressHouseYard(ctx, house: r, density: 0.3) } else { _ = KitYard.frontYard(ctx, house: r, density: 0.5) }
            default: _ = KitYard.frontYard(ctx, house: r, density: 0.5)
            }
        }
    }

    /// Blocks off part of a room so only the rest gets furnished: a plain house is half bare.
    private func half(_ room: DecorRoom, _ ctx: DecorContext) {
        let r = room.rect
        let cut = r.a0 + r.width * ctx.rng.range(0.5, 0.65)
        let strip = ctx.rng.chance(0.5) ? DRect(r.a0, cut, r.b0, r.b1) : DRect(cut, r.a1, r.b0, r.b1)
        room.area.claim(room.record.worldRect(strip), y: room.y)
    }

    private func furnishHouse(_ r: BuildingRecord, tier: Int, _ ctx: DecorContext) {
        for f in r.floors.indices {
            let parts = r.rooms(r.floors[f]).count
            for part in 0..<parts {
                guard let room = r.room(floor: f, part: part) else { continue }
                if f == 0 {
                    switch tier {
                    case 2:
                        if part == 0 { KitHome.furnishLivingRoom(room, ctx, lean: true) }
                        else if ctx.rng.chance(0.3) { half(room, ctx); KitKitchen.furnishKitchen(room, ctx) }
                        else { half(room, ctx); KitHome.furnishBedroom(room, ctx, lean: true) }
                    case 1:
                        if part == 0 { KitHome.furnishHome(room, ctx, lean: true) }
                        else if ctx.rng.chance(0.3) { half(room, ctx); KitHome.furnishBedroom(room, ctx, lean: true) }
                        else { KitHome.furnishEntry(room, ctx, lean: true) }
                    default:
                        half(room, ctx)
                        KitHome.furnishHome(room, ctx, lean: true)
                    }
                } else {
                    switch tier {
                    case 2: if part == 1 { half(room, ctx) }; KitHome.furnishBedroom(room, ctx, lean: true)
                    case 1: if part == 0 { half(room, ctx); KitHome.furnishBedroom(room, ctx, lean: true) }
                    default: if part == 0 && ctx.rng.chance(0.5) { half(room, ctx); KitHome.furnishBedroom(room, ctx, lean: true) }
                    }
                }
            }
        }
        r.furnished = true
    }

    // MARK: cover in the open ground between the houses

    private func fill(_ ctx: DecorContext) {
        // Fight pockets on empty lots in Barton Hills and Bouldin Creek, and junk heaps in the cedar.
        let areas: [(WRect, Int, KitCover.ClusterStyle)] = [
            (WRect(-1120, -630, 1215, 1880), 12, .mixed), (WRect(-570, -200, 1215, 1880), 9, .urban), (WRect(-1950, -1160, 1500, 2030), 6, .junk),
        ]
        for (rc, n, style) in areas {
            var built = 0, tries = 0
            while built < n && tries < n * 6 {
                tries += 1
                let c = float2(ctx.rng.range(rc.x0, rc.x1), ctx.rng.range(rc.z0, rc.z1))
                guard ctx.inSection(c.x, c.y) else { continue }
                let r = ctx.rng.range(7, 10)
                if KitCover.cluster(ctx, at: c, radius: r, density: 0.9, style: style) > 0 { built += 1 }
            }
        }
        // The wild far south: scrub and rock heaps past Ben White.
        for _ in 0..<10 {
            let c = float2(ctx.rng.range(-1100, -140), ctx.rng.range(1935, 2035))
            if ctx.inSection(c.x, c.y) { KitWaterfront.wildGround(ctx, at: c, radius: 13, density: 0.9) }
        }
        // Cars at the kerb on a few streets: Barton Hills rows, Bouldin rows, the hill roads of the west.
        ctx.space.allowRoad = true
        for z: Float in [1240, 1432, 1624, 1816] {
            let x0 = ctx.rng.range(-1100, -900)
            KitVehicles.curbParking(ctx, from: float2(x0, z + (ctx.rng.chance(0.5) ? 3.3 : -3.3)), to: float2(x0 + 180, z), density: 0.3)
        }
        for z: Float in [1306, 1498, 1690, 1882] {
            let x0 = ctx.rng.range(-570, -420)
            KitVehicles.curbParking(ctx, from: float2(x0, z + (ctx.rng.chance(0.5) ? 3.3 : -3.3)), to: float2(x0 + 200, z), density: 0.3)
        }
        ctx.space.allowRoad = false
        // Poles along Lamar and Oltorf.
        KitStreet.utilityLine(ctx, from: float2(-583, 1215), to: float2(-583, 1885), spacing: 38)
        KitStreet.utilityLine(ctx, from: float2(-560, 1310), to: float2(-130, 1310), spacing: 40)
        // Sidewalk furniture on the avenues that have sidewalks.
        KitStreet.dressSidewalk(ctx, from: float2(-616, 1200), to: float2(-616, 1880), density: 0.45)
        KitStreet.dressSidewalk(ctx, from: float2(-584, 1200), to: float2(-584, 1880), density: 0.45)
    }

    // MARK: pictures

    private func showcases(_ ctx: DecorContext, _ hot: [Hot]) {
        func eye(_ x: Float, _ z: Float, _ h: Float) -> float3 { float3(x, ctx.ground(x, z) + h, z) }
        func look(_ c: float2, from d: float2, h: Float, dist: Float = 26, _ label: String, lookAt: Float = 1.0) {
            let e = c + d * dist
            ctx.showcase(eye(e.x, e.y, h), looking: eye(c.x, c.y, lookAt), label)
        }
        if let c = hot.first?.p {
            look(c, from: float2(0.4, 0.9), h: 14, dist: 36, "trailhead", lookAt: 0)
        }
        if let c = memo.stand { look(c, from: float2(0.3, 0.9), h: 7, dist: 18, "deer_stand", lookAt: 2.5) }
        if let c = campAt { look(c, from: float2(0.5, 0.8), h: 9, dist: 22, "camp", lookAt: 0) }
        if let c = ruinsAt { look(c, from: float2(0.3, 0.9), h: 13, dist: 24, "ruins", lookAt: 0) }
        if let c = parkAt { look(c, from: float2(0.1, -0.95), h: 22, dist: 55, "park", lookAt: 0) }
        if let c = ranchAt { look(c, from: float2(0.25, 0.95), h: 7, dist: 34, "ranch", lookAt: 1.5) }
        if let c = siteAt { look(c, from: float2(0.3, 0.9), h: 13, dist: 34, "site", lookAt: 0) }
        look(float2(-880, 1900), from: float2(-1, 0), h: 1.8, dist: 40, "ben_white_jam")
        if let c = blockadeAt { look(c, from: float2(0.05, -1), h: 2.2, dist: 28, "mopac_blockade", lookAt: 1.2) }
        // A mansion roof and a ground floor with a full interior.
        if let r = ctx.buildings.first(where: { $0.hasFlatRoofAccess }) {
            let c = r.center
            ctx.showcase(float3(c.x + 14, r.roofY + 8, c.y + 14), looking: float3(c.x, r.roofY, c.y), "mansion_roof")
        }
        var shown = 0
        for r in ctx.buildings where shown < 2 && r.furnished && r.spec.floors == 2 {
            guard let room = r.room(floor: 0, part: 0) else { continue }
            let rr = room.rect
            ctx.showcase(r.world(rr.a0 + 0.8, rr.b0 + 0.8, room.y + 1.65), looking: r.world(rr.a1 - 1, rr.b1 - 1, room.y + 0.9), "house_inside")
            shown += 1
        }
    }
}

/// Where a few of the features ended up, for the pictures.
final class S14Memo {
    var camp: float2?
    var ruins: float2?
    var park: float2?
    var ranch: float2?
    var site: float2?
    var blockade: float2?
    var stand: float2?
}
