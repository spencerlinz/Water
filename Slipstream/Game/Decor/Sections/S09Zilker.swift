import Foundation
import simd

/// How far Zilker moved from where Austin has it (zero on Austin): added to every Austin coordinate here.
private var zs: float2 { DecorSections.shift(8) }

/// Section 9: Zilker. Zilker Park's lawn, Barton Springs pool and the creek.
/// Decorated with the kits in `Decor/Kits/` (catalog: `Docs/decor/`). See `Docs/decor/SECTIONS.md` for the rules.
///
/// What is here: the great lawn (x -1130...-640, z 480...990) with Barton Creek cut through it as a dry ravine, Barton
/// Springs pool and its bathhouse at the south-west corner, and around the park ~185 houses (the neighbourhood east of
/// Lamar, Barton Hills to the south, Clarksville to the north, and six hillside mansions to the west).
///
/// The plan: the middle of the lawn is a festival (two stages, two rows of food trucks facing each other over a market,
/// the Zilker holiday tree, cover clusters), the pool is a deck with lifeguard towers, loungers and diving boards and a
/// bathhouse with a lounge on its roof, the rest of the lawn is sports fields, playgrounds and picnic groves, the creek is
/// a boulder-strewn trench with trails and footbridges, and the houses get furnished rooms and yards.
struct S09Zilker: DecorSectionPlan {
    let name = "Zilker"

    func decorate(_ ctx: DecorContext) {
        bathhouse(ctx)
        springsPool(ctx)
        festival(ctx)
        let open = lawn(ctx)
        meadow(ctx, open: open)
        creek(ctx)
        parkEdges(ctx)
        neighbourhoods(ctx)
        streets(ctx)
        // Aerial pictures of the lawn
        ctx.showcase(float3(-861 + zs.x, 45, 505 + zs.y), looking: float3(-861 + zs.x, 10, 575 + zs.y), "Aerial: the main stage and the fenced festival")
        ctx.showcase(float3(-1005 + zs.x, 45, 700 + zs.y), looking: float3(-1010 + zs.x, 10, 645 + zs.y), "Aerial: the west stage and the food trucks")
        ctx.showcase(float3(-960 + zs.x, 70, 740 + zs.y), looking: float3(-950 + zs.x, 10, 830 + zs.y), "Aerial: Barton Springs pool")
        ctx.showcase(float3(-1120 + zs.x, 110, 470 + zs.y), looking: float3(-1070 + zs.x, 10, 700 + zs.y), "Aerial: west lawn")
        ctx.showcase(float3(-640 + zs.x, 110, 760 + zs.y), looking: float3(-800 + zs.x, 10, 900 + zs.y), "Aerial: south meadow")
        ctx.showcase(float3(-640 + zs.x, 110, 480 + zs.y), looking: float3(-720 + zs.x, 10, 640 + zs.y), "Aerial: east bank of the creek")
    }

    // MARK: helpers

    private func eye(_ ctx: DecorContext, _ x: Float, _ z: Float, _ h: Float = 1.7) -> float3 { float3(x, ctx.ground(x, z) + h, z) }
    private func look(_ ctx: DecorContext, _ x: Float, _ z: Float, _ h: Float = 1.5) -> float3 { float3(x, ctx.ground(x, z) + h, z) }

    /// Looks for room for a big arrangement in `rect` and builds it through `build`; false when nothing fits.
    @discardableResult
    private func site(_ ctx: DecorContext, _ rect: WRect, u: ClosedRange<Float>, v: ClosedRange<Float>, turn: Int = 0, tries: Int = 150,
                      _ label: String = "", _ build: (float2) -> Int) -> float2? {
        _ = label
        guard let at = KitPark.findSpot(ctx, in: rect, u: u, v: v, turn: turn, tries: tries) else { return nil }
        let n = build(at)
        return n > 0 ? at : nil
    }

    private func lootAt(_ ctx: DecorContext, _ x: Float, _ z: Float, tier: Int) {
        ctx.outdoors(x, z, turn: 0).loot(0, 0, tier: tier)
    }

    /// Loot on free ground near (x, z): a few tries at nearby spots.
    private func lootNear(_ ctx: DecorContext, _ x: Float, _ z: Float, tier: Int) {
        for k in 0..<8 {
            let a = Float(k) * 0.9
            let r: Float = k == 0 ? 0 : 1.5 + Float(k) * 0.4
            let px = x + cos(a) * r, pz = z + sin(a) * r
            let q = ctx.outdoors(px, pz, turn: 0)
            if q.reserve(-0.5, 0.5, -0.5, 0.5, gap: 0.2) {
                q.loot(0, 0, tier: tier)
                break
            }
        }
    }

    // MARK: the bathhouse

    private func bathhouse(_ ctx: DecorContext) {
        guard let r = ctx.buildings.first(where: { abs($0.center.x - zs.x + 965) < 40 && abs($0.center.y - zs.y - 845) < 25 }) else { return }
        let rooms = r.allRooms
        for (i, room) in rooms.enumerated() {
            if i == 0 { KitCivic.furnishHallway(room, ctx) } else { KitKitchen.furnishCafeteria(room, ctx) }
        }
        r.furnished = true
        if let roof = DecorRoof(record: r) { KitRooftop.dressRoof(roof, ctx, flavor: .lounge) }
        ctx.showcase(float3(-1000 + zs.x, ctx.ground(-1000 + zs.x, 793 + zs.y) + 2.0, 793 + zs.y), looking: float3(-950 + zs.x, ctx.ground(-950 + zs.x, 845 + zs.y) + 2.5, 845 + zs.y), "Barton Springs pool and the bathhouse")
        if let room = rooms.first {
            let c = r.world(room.rect.a0 + room.rect.width * 0.25, room.rect.b0 + room.rect.depth * 0.5, room.y + 1.6)
            let t = r.world(room.rect.a0 + room.rect.width * 0.75, room.rect.b0 + room.rect.depth * 0.5, room.y + 1.3)
            ctx.showcase(c, looking: t, "Bathhouse changing rooms")
        }
        if rooms.count > 1 {
            let room = rooms[1]
            let c = r.world(room.rect.a0 + room.rect.width * 0.2, room.rect.b0 + room.rect.depth * 0.5, room.y + 1.6)
            let t = r.world(room.rect.a0 + room.rect.width * 0.8, room.rect.b0 + room.rect.depth * 0.5, room.y + 1.2)
            ctx.showcase(c, looking: t, "Bathhouse snack bar")
        }
    }

    // MARK: Barton Springs pool

    private func springsPool(_ ctx: DecorContext) {
        let pool = AustinLand.pool
        let mx = (pool.x0 + pool.x1) * 0.5
        // Diving boards over the deep west end and off the north deck.
        KitWaterfront.divingBoard(ctx.outdoors(pool.x0 - 3, 812 + zs.y, turn: 3), length: 5)
        KitWaterfront.divingBoard(ctx.outdoors(pool.x0 - 3, 822 + zs.y, turn: 3), length: 5)
        KitWaterfront.divingBoard(ctx.outdoors(mx - 30, pool.z0 - 3, turn: 0), length: 6)
        // Lifeguard towers: north deck, south deck, and the two ends.
        for x: Float in [-985 + zs.x, -930 + zs.x, -895 + zs.x] { KitWaterfront.lifeguardStand(ctx.outdoors(x, pool.z0 - 3, turn: 0)) }
        for x: Float in [-1003 + zs.x, -905 + zs.x] { KitWaterfront.lifeguardStand(ctx.outdoors(x, pool.z1 + 3, turn: 2)) }
        // Hedges, bins and a snack kiosk give the north deck some cover.
        var x: Float = pool.x0 + 6
        var n = 0
        while x < pool.x1 - 4 {
            let q = ctx.outdoors(x, pool.z0 - 12, turn: 0)
            if n % 3 == 0 { KitStreet.hedgePlanter(q, length: 3) } else if n % 3 == 1 { KitPark.litterBins(q) } else { KitPark.umbrellaTable(q) }
            x += 9.5
            n += 1
        }
        KitStreet.kiosk(ctx.outdoors(-880 + zs.x, pool.z0 - 14, turn: 0))
        KitPark.foodCart(ctx.outdoors(-1000 + zs.x, pool.z0 - 14, turn: 0))
        KitPark.vendorTent(ctx.outdoors(-955 + zs.x, pool.z0 - 14, turn: 0), size: 3.4)
        // Sun loungers in rows on both decks.
        x = pool.x0 + 3
        while x < pool.x1 - 2 {
            for (z, t) in [(pool.z0 - 5, 0), (pool.z0 - 8.5, 0)] as [(Float, Int)] {
                if ctx.rng.chance(0.55) { KitYard.sunLounger(ctx.outdoors(x, z, turn: t), towel: CityTint.siding(ctx.rng.int(6))) }
            }
            if x < pool.x0 + 12 || x > pool.x0 + 75 {
                if ctx.rng.chance(0.5) { KitYard.sunLounger(ctx.outdoors(x, pool.z1 + 5.5, turn: 2), towel: CityTint.siding(ctx.rng.int(6))) }
            }
            x += 2.4
        }
        // East end of the pool, where the creek leaves: parasol tables, picnic tables, a drinking fountain.
        for (px, pz) in [(-862 + zs.x, 806 + zs.y), (-862 + zs.x, 822 + zs.y), (-851 + zs.x, 814 + zs.y), (-868 + zs.x, 836 + zs.y), (-846 + zs.x, 828 + zs.y)] as [(Float, Float)] {
            KitPark.umbrellaTable(ctx.outdoors(px, pz, turn: 2))
        }
        KitPark.drinkingFountain(ctx.outdoors(-1013 + zs.x, 832 + zs.y, turn: 0))
        KitPark.drinkingFountain(ctx.outdoors(-868 + zs.x, 796 + zs.y, turn: 0))
        for lx: Float in stride(from: -1000 + zs.x, through: -880 + zs.x, by: 24) {
            KitStreet.lampPost(ctx.outdoors(lx, pool.z0 - 1.5, turn: 0), height: 3.8, branches: 3)
            KitStreet.lampPost(ctx.outdoors(lx + 12, pool.z1 + 1.5, turn: 2), height: 3.8, branches: 1)
        }
        KitStreet.bikeRack(ctx.outdoors(-950 + zs.x, 862 + zs.y, turn: 0), loops: 5, bikes: 2)
        // Entrance: stone gate at the south of the pool grounds.
        KitPark.parkEntrance(ctx.outdoors(-965 + zs.x, 866 + zs.y, turn: 2), width: 5)
        // Parking south of the bathhouse.
        KitVehicles.parkingLot(ctx, area: WRect(-1060 + zs.x, -958 + zs.x, 868 + zs.y, 912 + zs.y), fill: 0.55, maxVehicles: 26)
        // Picnic hillside above the pool.
        KitPark.picnicGrove(ctx, at: float2(-950 + zs.x, 765 + zs.y), radius: 11)
        KitPark.playground(ctx, at: float2(-1045 + zs.x, 765 + zs.y), radius: 9)
        KitPark.picnicGrove(ctx, at: float2(-1030 + zs.x, 862 + zs.y), radius: 7)
        for (lx, lz) in [(-1005 + zs.x, 797 + zs.y), (-975 + zs.x, 797 + zs.y), (-940 + zs.x, 797 + zs.y), (-905 + zs.x, 797 + zs.y), (-880 + zs.x, 834 + zs.y), (-1000 + zs.x, 834 + zs.y), (-872 + zs.x, 802 + zs.y)] as [(Float, Float)] {
            lootNear(ctx, lx, lz, tier: 2)
        }
        ctx.showcase(eye(ctx, -1018 + zs.x, 790 + zs.y, 2.2), looking: float3(-940 + zs.x, ctx.ground(-940 + zs.x, 815 + zs.y) + 1.5, 815 + zs.y), "Barton Springs pool deck from the west")
        ctx.showcase(eye(ctx, -900 + zs.x, 788 + zs.y, 2.0), looking: float3(-990 + zs.x, ctx.ground(-990 + zs.x, 818 + zs.y) + 1.5, 818 + zs.y), "Barton Springs, loungers and lifeguards")
    }

    // MARK: the festival

    private func festival(_ ctx: DecorContext) {
        // The festival ground is fenced (chain-link, four wide gates): a big arena with chokepoints.
        KitPark.fenceEnclosure(ctx, WRect(-1024 + zs.x, -788 + zs.x, 545 + zs.y, 712 + zs.y), style: .chainLink, height: 1.5, gates: 4, gateWidth: 7)
        // Crowd barriers in front of the main stage, with gaps.
        let stageZ: Float = 548 + zs.y
        var bx: Float = -912 + zs.x
        while bx < -872 + zs.x {
            if ctx.rng.chance(0.8) { KitStreet.crowdBarrier(ctx.outdoors(bx, stageZ + 8.4, turn: 0), length: 2.3) }
            bx += 4.6
        }
        // Main stage and its lawn; a second stage on the west side.
        _ = site(ctx, WRect(-940 + zs.x, -850 + zs.x, 565 + zs.y, 580 + zs.y), u: -6...6, v: 0...24, turn: 0, "main stage") { KitPark.concertLawn(ctx, at: $0, width: 14, turn: 0) }
        _ = site(ctx, WRect(-1000 + zs.x, -990 + zs.x, 630 + zs.y, 680 + zs.y), u: -6...6, v: 0...24, turn: 3, "west stage") { KitPark.concertLawn(ctx, at: $0, width: 10, turn: 3) }
        // The food truck rows face each other across the market.
        KitVehicles.foodTruckRow(ctx, from: float2(-985 + zs.x, 690 + zs.y), to: float2(-815 + zs.x, 690 + zs.y), serviceSide: 1)
        KitVehicles.foodTruckRow(ctx, from: float2(-815 + zs.x, 636 + zs.y), to: float2(-985 + zs.x, 636 + zs.y), serviceSide: 1)
        // Between them: two rows of vendor tents back to back across a lane, parasol tables, a moonlight tower.
        KitStreet.moonlightTower(ctx.outdoors(-900 + zs.x, 662 + zs.y, turn: 0))
        let canopies: [UInt8] = [KitPark.whitePaint, KitPark.toyYellow, KitPark.toyBlue, KitPark.toyGreen]
        var tx: Float = -975 + zs.x
        while tx < -825 + zs.x {
            KitPark.vendorTent(ctx.outdoors(tx, 650 + zs.y, turn: 0), size: 3.2, canopy: canopies[ctx.rng.int(4)])
            KitPark.vendorTent(ctx.outdoors(tx + 4.5, 673 + zs.y, turn: 2), size: 3.2, canopy: canopies[ctx.rng.int(4)])
            tx += 9.5
        }
        for i in 0..<40 {
            let px = ctx.rng.range(-975 + zs.x, -825 + zs.x), pz = ctx.rng.range(648 + zs.y, 678 + zs.y)
            let t = ctx.rng.int(4)
            switch i % 4 {
            case 0: KitPark.vendorTent(ctx.outdoors(px, pz, turn: t), size: 3, canopy: [KitPark.whitePaint, KitPark.toyYellow, KitPark.toyBlue][ctx.rng.int(3)])
            case 1: KitPark.umbrellaTable(ctx.outdoors(px, pz, turn: t), umbrella: [KitPark.toyOrange, KitPark.toyBlue, KitPark.toyYellow][ctx.rng.int(3)])
            case 2: KitPark.litterBins(ctx.outdoors(px, pz, turn: t))
            default: KitStreet.hedgePlanter(ctx.outdoors(px, pz, turn: t), length: 2.4)
            }
        }
        // Porta-potties in two banks, merch containers' worth of cover scattered over the crowd ground.
        for (px, pz, t) in [(-1000 + zs.x, 700 + zs.y, 3), (-995 + zs.x, 712 + zs.y, 3), (-1000 + zs.x, 724 + zs.y, 3), (-830 + zs.x, 705 + zs.y, 1), (-830 + zs.x, 717 + zs.y, 1), (-836 + zs.x, 729 + zs.y, 1), (-960 + zs.x, 598 + zs.y, 0), (-950 + zs.x, 598 + zs.y, 0)] as [(Float, Float, Int)] {
            KitCover.place(.toilet, ctx, px, pz, turn: t, variant: ctx.rng.int(1000))
        }
        for (cx, cz) in [(-965 + zs.x, 585 + zs.y), (-825 + zs.x, 592 + zs.y), (-1000 + zs.x, 745 + zs.y), (-850 + zs.x, 745 + zs.y), (-780 + zs.x, 650 + zs.y), (-935 + zs.x, 720 + zs.y), (-800 + zs.x, 700 + zs.y)] as [(Float, Float)] {
            KitCover.cluster(ctx, at: float2(cx, cz), radius: 9, density: 0.7, style: .urban)
        }
        // Lights: the holiday tree stands over the south edge of the festival ground.
        holidayTree(ctx, x: -880 + zs.x, z: 735 + zs.y)
        // The third stage ground: a long picnic lawn east of the market.
        KitPark.picnicGrove(ctx, at: float2(-800 + zs.x, 580 + zs.y), radius: 8)
        for (lx, lz) in [(-980 + zs.x, 632 + zs.y), (-900 + zs.x, 632 + zs.y), (-830 + zs.x, 632 + zs.y), (-980 + zs.x, 694 + zs.y), (-900 + zs.x, 694 + zs.y), (-830 + zs.x, 694 + zs.y), (-880 + zs.x, 560 + zs.y), (-905 + zs.x, 535 + zs.y), (-1000 + zs.x, 640 + zs.y), (-1000 + zs.x, 690 + zs.y), (-880 + zs.x, 700 + zs.y), (-920 + zs.x, 668 + zs.y)] as [(Float, Float)] {
            lootNear(ctx, lx, lz, tier: 2)
        }
        ctx.showcase(eye(ctx, -895 + zs.x, 600 + zs.y, 1.9), looking: float3(-895 + zs.x, ctx.ground(-895 + zs.x, 548 + zs.y) + 3, 548 + zs.y), "Festival lawn and the main stage")
        ctx.showcase(eye(ctx, -990 + zs.x, 664 + zs.y, 1.8), looking: float3(-880 + zs.x, ctx.ground(-880 + zs.x, 664 + zs.y) + 1.5, 664 + zs.y), "Food truck market between the rows")
        ctx.showcase(eye(ctx, -880 + zs.x, 700 + zs.y, 2.0), looking: float3(-880 + zs.x, ctx.ground(-880 + zs.x, 735 + zs.y) + 12, 735 + zs.y), "Zilker holiday tree")
    }

    /// A tall mast with strands of lights running down to a ring on the ground: the Zilker holiday tree.
    private func holidayTree(_ ctx: DecorContext, x: Float, z: Float) {
        let p = ctx.outdoors(x, z, turn: 0)
        guard p.reserve(-3, 3, -3, 3) else { return }
        let top: Float = 26
        p.box(-2.0, 2.0, -2.0, 2.0, -0.4, 0.7, .ashlar, tint: CityTint.limestone)
        p.box(-0.35, 0.35, -0.35, 0.35, 0.7, top, .steel, tint: 6)
        p.box(-1.0, 1.0, -1.0, 1.0, top, top + 0.8, .white, tint: CityTint.sand, solid: false)
        let strands = 16
        let radius: Float = 15
        for k in 0..<strands {
            let a = Float(k) / Float(strands) * 2 * .pi
            let tint: UInt8 = k % 2 == 0 ? CityTint.sand : CityTint.burntOrange
            p.beam(float3(0, top, 0), float3(cos(a) * radius, 0.4, sin(a) * radius), radius: 0.05, .white, tint: tint)
        }
        for (h, f) in [(5, 0.8), (10, 0.58), (16, 0.35)] as [(Float, Float)] {
            for k in 0..<strands {
                let a0 = Float(k) / Float(strands) * 2 * .pi, a1 = Float(k + 1) / Float(strands) * 2 * .pi
                let rr = radius * f
                p.beam(float3(cos(a0) * rr, h, sin(a0) * rr), float3(cos(a1) * rr, h, sin(a1) * rr), radius: 0.04, .white, tint: CityTint.sand)
            }
        }
    }

    // MARK: the great lawn

    private func lawn(_ ctx: DecorContext) -> [WRect] {
        var open: [WRect] = []
        // Sports on the north-west and south-west lawn.
        // Ball fields: the outfield is kept clear of meadow scenes.
        if let at = site(ctx, WRect(-1110 + zs.x, -1030 + zs.x, 500 + zs.y, 535 + zs.y), u: -11...11, v: -2...20, turn: 0, "ballfield NW", { KitPark.ballfield(ctx, at: $0, turn: 0) }) {
            open.append(WRect(at.x - 32, at.x + 32, at.y - 8, at.y + 45))
            ctx.showcase(eye(ctx, at.x, at.y + 26, 1.8), looking: look(ctx, at.x, at.y, 2.0), "Ball field, outfield looking at the backstop")
        }
        if let at = site(ctx, WRect(-840 + zs.x, -700 + zs.x, 860 + zs.y, 930 + zs.y), u: -11...11, v: -2...20, turn: 0, "ballfield S", { KitPark.ballfield(ctx, at: $0, turn: 0) }) {
            open.append(WRect(at.x - 32, at.x + 32, at.y - 8, at.y + 45))
        }
        if let at = site(ctx, WRect(-1110 + zs.x, -1040 + zs.x, 670 + zs.y, 740 + zs.y), u: -7...7, v: -0.8...20.8, turn: 0, "court A", { KitPark.courtYard(ctx, at: $0, turn: 0) }) {
            ctx.showcase(eye(ctx, at.x + 4, at.y + 29, 1.8), looking: look(ctx, at.x, at.y + 10, 1.2), "Basketball court and its bleachers")
        }
        site(ctx, WRect(-1110 + zs.x, -1040 + zs.x, 600 + zs.y, 650 + zs.y), u: -7...7, v: -0.8...20.8, turn: 0, "court B") { KitPark.courtYard(ctx, at: $0, turn: 0) }
        // A soccer pitch: two goals facing each other, benches and bleachers on the touchline.
        KitPark.soccerGoal(ctx.outdoors(-1075 + zs.x, 775 + zs.y, turn: 2), width: 6)
        KitPark.soccerGoal(ctx.outdoors(-1075 + zs.x, 835 + zs.y, turn: 0), width: 6)
        KitPark.bleachers(ctx.outdoors(-1055 + zs.x, 805 + zs.y, turn: 1), rows: 4, width: 8)
        KitPark.volleyballNet(ctx.outdoors(-1095 + zs.x, 810 + zs.y, turn: 0), width: 7)
        KitPark.volleyballNet(ctx.outdoors(-1095 + zs.x, 830 + zs.y, turn: 0), width: 7)
        // Barbecue and group picnic areas around the edges.
        site(ctx, WRect(-1100 + zs.x, -1050 + zs.x, 540 + zs.y, 595 + zs.y), u: -4.5...4.5, v: 0...12, turn: 3, "bbq W") { KitPark.barbecueArea(ctx, at: $0, turn: 3) }
        site(ctx, WRect(-780 + zs.x, -640 + zs.x, 500 + zs.y, 560 + zs.y), u: -4.5...4.5, v: 0...12, turn: 1, "bbq NE") { KitPark.barbecueArea(ctx, at: $0, turn: 1) }
        site(ctx, WRect(-780 + zs.x, -640 + zs.x, 820 + zs.y, 900 + zs.y), u: -4.5...4.5, v: 0...12, turn: 1, "bbq SE") { KitPark.barbecueArea(ctx, at: $0, turn: 1) }
        // The hillside theatre east of the creek.
        site(ctx, WRect(-700 + zs.x, -650 + zs.x, 600 + zs.y, 650 + zs.y), u: -6...6, v: 0...20, turn: 1, "hillside theatre") { KitPark.concertLawn(ctx, at: $0, width: 8, turn: 1) }
        site(ctx, WRect(-720 + zs.x, -650 + zs.x, 690 + zs.y, 780 + zs.y), u: -8.5...8.5, v: 0...9.5, turn: 1, "truck patio") { KitPark.foodTruckPatio(ctx, at: $0, turn: 1, tables: 4, bay: true, truck: { KitVehicles.foodTruck($0, color: 3 + ctx.rng.int(8)) }) }
        // Playgrounds, fountain gardens and groves between.
        KitPark.playground(ctx, at: float2(-690 + zs.x, 540 + zs.y), radius: 9)
        KitPark.playground(ctx, at: float2(-800 + zs.x, 920 + zs.y), radius: 9)
        KitPark.fountainGarden(ctx, at: float2(-1060 + zs.x, 880 + zs.y), radius: 9)
        KitPark.fountainGarden(ctx, at: float2(-700 + zs.x, 960 + zs.y), radius: 8)
        let groves: [(Float, Float, Float)] = [(-1100, 920, 10), (-1050, 960, 9), (-960, 960, 9), (-1090, 880, 7), (-690, 620, 8), (-675, 700, 8), (-690, 780, 8),
                                               (-780, 800, 7), (-1000, 520, 8), (-1070, 650, 8), (-1075, 720, 9), (-760, 940, 8), (-840, 970, 9)]
        for (gx, gz, gr) in groves { KitPark.picnicGrove(ctx, at: float2(gx + zs.x, gz + zs.y), radius: gr) }
        // Open-ground cover for the quiet stretches of lawn: low walls, planters, hay and jersey runs.
        for (cx, cz) in [(-1090 + zs.x, 580 + zs.y), (-1090 + zs.x, 770 + zs.y), (-1000 + zs.x, 800 + zs.y), (-940 + zs.x, 880 + zs.y), (-1040 + zs.x, 940 + zs.y), (-860 + zs.x, 580 + zs.y), (-790 + zs.x, 760 + zs.y), (-720 + zs.x, 920 + zs.y), (-1000 + zs.x, 760 + zs.y)] as [(Float, Float)] {
            KitCover.cluster(ctx, at: float2(cx, cz), radius: 8, density: 0.6, style: .urban)
        }
        // A dog park behind a chain-link fence.
        let dog = WRect(-1022 + zs.x, -986 + zs.x, 926 + zs.y, 952 + zs.y)
        if KitPark.fenceEnclosure(ctx, dog, style: .chainLink, height: 1.4, gates: 2) > 0 {
            KitPark.picnicTable(ctx.outdoors(-1010 + zs.x, 931 + zs.y, turn: 0))
            KitPark.drinkingFountain(ctx.outdoors(-996 + zs.x, 946 + zs.y, turn: 2))
        }
        for (lx, lz) in [(-1070 + zs.x, 570 + zs.y), (-1075 + zs.x, 700 + zs.y), (-1060 + zs.x, 790 + zs.y), (-1010 + zs.x, 905 + zs.y), (-760 + zs.x, 540 + zs.y), (-690 + zs.x, 620 + zs.y), (-680 + zs.x, 760 + zs.y), (-780 + zs.x, 905 + zs.y), (-720 + zs.x, 940 + zs.y), (-960 + zs.x, 962 + zs.y), (-1090 + zs.x, 910 + zs.y), (-1040 + zs.x, 970 + zs.y), (-810 + zs.x, 585 + zs.y)] as [(Float, Float)] {
            lootNear(ctx, lx, lz, tier: 1)
        }
        return open
    }

    // MARK: the meadow: a loose grid of little scenes across the whole lawn

    private func pick(_ ctx: DecorContext, _ w: [Float]) -> Int {
        var r = ctx.rng.range(0, w.reduce(0, +))
        for (i, x) in w.enumerated() { if r < x { return i }; r -= x }
        return w.count - 1
    }

    private func meadow(_ ctx: DecorContext, open: [WRect]) {
        let all = WRect(-1126 + zs.x, -622 + zs.x, 486 + zs.y, 986 + zs.y)
        let skip = [WRect(-1040 + zs.x, -840 + zs.x, 772 + zs.y, 866 + zs.y)] + open
        let core = WRect(-1030 + zs.x, -785 + zs.x, 540 + zs.y, 705 + zs.y)
        let cell: Float = 23
        var z = all.z0 + cell * 0.5
        while z < all.z1 {
            var x = all.x0 + cell * 0.5
            while x < all.x1 {
                let c = float2(x + ctx.rng.range(-0.3, 0.3) * cell, z + ctx.rng.range(-0.3, 0.3) * cell)
                x += cell
                guard ctx.inSection(c.x, c.y), ctx.space.at(c.x, c.y) == 0 else { continue }
                if AustinLand.distance(c, AustinLand.creek).d < 34 { continue }
                if skip.contains(where: { $0.contains(c.x, c.y) }) { continue }
                let inCore = core.contains(c.x, c.y)
                if inCore {
                    switch pick(ctx, [3, 2, 1.2]) {
                    case 0: KitCover.cluster(ctx, at: c, radius: 8, density: 1.0, style: .urban)
                    case 1: KitStreet.cluster(ctx, at: c, radius: 7, theme: 1)
                    default: KitCover.cluster(ctx, at: c, radius: 7, density: 0.9, style: .mixed)
                    }
                    continue
                }
                switch pick(ctx, [3, 2.5, 1, 0.8, 1, 1.5, 1, 1, 0.5, 1]) {
                case 0: KitPark.picnicGrove(ctx, at: c, radius: 7 + ctx.rng.range(0, 3))
                case 1: KitCover.cluster(ctx, at: c, radius: 7, density: 0.9, style: .urban)
                case 2: KitStreet.cluster(ctx, at: c, radius: 6, theme: 2)
                case 3: KitStreet.cluster(ctx, at: c, radius: 6, theme: 1)
                case 4: KitPark.playground(ctx, at: c, radius: 7, fenced: false)
                case 5: KitYard.cluster(ctx, at: c, radius: 6)
                case 6: KitWaterfront.wildGround(ctx, at: c, radius: 9, density: 0.6)
                case 7: KitPark.pavilion(ctx.outdoors(c.x, c.y, turn: ctx.rng.int(4)), width: 7, depth: 5)
                case 8: KitPark.fountainGarden(ctx, at: c, radius: 6)
                default: KitCover.cluster(ctx, at: c, radius: 6, density: 0.8, style: .mixed)
                }
                if ctx.rng.chance(0.3) { lootNear(ctx, c.x, c.y, tier: 1) }
            }
            z += cell
        }
    }

    // MARK: Barton Creek

    /// Bridges a ravine: from the start point, walks in `turn`'s direction to the edge of the ravine and the far side.
    private func footbridge(_ ctx: DecorContext, from s: float2, turn: Int, shot: Bool = false) -> Bool {
        let dir = [float2(0, 1), float2(-1, 0), float2(0, -1), float2(1, 0)][turn]
        let base = ctx.ground(s.x, s.y)
        var k0 = -1, k1 = -1
        for k in 0..<140 {
            let q = s + dir * Float(k)
            let h = ctx.ground(q.x, q.y)
            if k0 < 0 { if h < base - 1.0 { k0 = k } } else if h > base - 0.7 { k1 = k; break }
        }
        guard k0 > 3, k1 > k0 else { return false }
        // Start a little back from the rim; try further back if something is in the way.
        for extra in [0, 3, 6, 10, 14] as [Float] {
            let startK = Float(k0) - 3 - extra
            let at = s + dir * startK
            let len = Float(k1 + 3) - startK
            if KitWaterfront.footbridge(ctx.outdoors(at.x, at.y, turn: turn), length: len, width: 2.2, rails: true, overWater: true) {
                if shot {
                    let e = at - dir * 6
                    ctx.showcase(float3(e.x, ctx.ground(e.x, e.y) + 2.2, e.y), looking: float3(at.x + dir.x * 20, ctx.ground(at.x, at.y) + 0.8, at.y + dir.y * 20), "Barton Creek footbridge over the ravine")
                }
                return true
            }
        }
        return false
    }

    private func creek(_ ctx: DecorContext) {
        // Walk the creek's centre line from the lawn's north edge to the south-west.
        let line = AustinLand.creek
        var pts: [float2] = []
        var acc: Float = 0
        var next: Float = 0
        for i in 0..<(line.count - 1) {
            let a = line[i], b = line[i + 1]
            let len = length(b - a)
            while next - acc < len {
                let t = (next - acc) / len
                let p = a + (b - a) * t
                if p.y > 485 + zs.y && p.y < 990 + zs.y { pts.append(p) }
                next += 34
            }
            acc += len
        }
        for p in pts {
            KitWaterfront.wildGround(ctx, at: p, radius: 15, density: 1.2)
        }
        // Trails along both rims, with signs and rest stops.
        var west: [float2] = [], east: [float2] = []
        for i in 0..<(pts.count - 1) {
            let d = normalize(pts[i + 1] - pts[i])
            let n = float2(-d.y, d.x)
            west.append(pts[i] + n * 30)
            east.append(pts[i] - n * 30)
        }
        KitPark.trailDress(ctx, path: west, spacing: 55)
        KitPark.trailDress(ctx, path: east, spacing: 60)
        // Footbridges: chokepoints and sniper perches over the ravine.
        _ = footbridge(ctx, from: float2(-800 + zs.x, 545 + zs.y), turn: 3, shot: true)
        _ = footbridge(ctx, from: float2(-830 + zs.x, 690 + zs.y), turn: 3)
        _ = footbridge(ctx, from: float2(-840 + zs.x, 760 + zs.y), turn: 3)
        _ = footbridge(ctx, from: float2(-915 + zs.x, 835 + zs.y), turn: 0)
        _ = footbridge(ctx, from: float2(-960 + zs.x, 890 + zs.y), turn: 0)
        if let p = pts.dropFirst(5).first {
            ctx.showcase(eye(ctx, p.x - 22, p.y, 1.8), looking: float3(p.x, ctx.ground(p.x, p.y) + 1, p.y), "Barton Creek ravine")
        }
        if let p = pts.dropFirst(11).first {
            ctx.showcase(eye(ctx, p.x, p.y - 26, 1.8), looking: float3(p.x, ctx.ground(p.x, p.y) + 1, p.y), "Barton Creek bed, boulders")
        }
    }

    // MARK: the edges: Barton Springs Road, Lamar

    private func parkEdges(_ ctx: DecorContext) {
        KitStreet.dressSidewalk(ctx, from: float2(-1110 + zs.x, 476 + zs.y), to: float2(-640 + zs.x, 476 + zs.y), density: 0.6)
        KitStreet.dressSidewalk(ctx, from: float2(-585 + zs.x, 480 + zs.y), to: float2(-585 + zs.x, 1130 + zs.y), density: 0.5)
        KitStreet.dressSidewalk(ctx, from: float2(-615 + zs.x, 480 + zs.y), to: float2(-615 + zs.x, 1000 + zs.y), density: 0.6)
        for (x, z, tx) in [(-586.5 + zs.x, 560 + zs.y, -1), (-586.5 + zs.x, 800 + zs.y, -1), (-613.5 + zs.x, 640 + zs.y, 1), (-613.5 + zs.x, 900 + zs.y, 1)] as [(Float, Float, Float)] {
            KitStreet.busStop(ctx, at: float2(x, z), toward: float2(tx, 0))
        }
        KitStreet.treeLine(ctx, from: float2(-1110 + zs.x, 481 + zs.y), to: float2(-640 + zs.x, 481 + zs.y), spacing: 15)
        KitStreet.treeLine(ctx, from: float2(-619 + zs.x, 486 + zs.y), to: float2(-619 + zs.x, 990 + zs.y), spacing: 16)
        // Park entrances off Lamar and Barton Springs Road.
        KitPark.parkEntrance(ctx.outdoors(-905 + zs.x, 481 + zs.y, turn: 0), width: 5)
        KitPark.parkEntrance(ctx.outdoors(-620 + zs.x, 650 + zs.y, turn: 1), width: 5)
        KitPark.parkEntrance(ctx.outdoors(-620 + zs.x, 860 + zs.y, turn: 1), width: 5)
        KitPark.parkEntrance(ctx.outdoors(-1050 + zs.x, 482 + zs.y, turn: 0), width: 5)
        KitVehicles.parkingLot(ctx, area: WRect(-700 + zs.x, -626 + zs.x, 482 + zs.y, 520 + zs.y), fill: 0.6, maxVehicles: 24)
    }

    // MARK: houses

    private func furnishHouse(_ ctx: DecorContext, _ r: BuildingRecord, lean: Bool, rich: Bool, far: Bool = false) {
        let nf = r.floors.count
        func run(_ name: String, _ f: () -> Void) { f() }
        for fi in 0..<nf {
            let parts = r.rooms(r.floors[fi]).count
            for k in 0..<parts {
                guard let room = r.room(floor: fi, part: k) else { continue }
                let l = lean ? "L" : "F"
                if rich {
                    if fi == 0 {
                        switch k { case 0: run("lounge", { KitHome.furnishLounge(room, ctx, lean: lean) }); case 1: run("kitchen", { KitKitchen.furnishKitchen(room, ctx) }); default: run("den", { KitHome.furnishDen(room, ctx, lean: lean) }) }
                    } else {
                        if k % 2 == 0 { run("bedroom", { KitHome.furnishBedroom(room, ctx, lean: lean) }) } else { run("den", { KitHome.furnishDen(room, ctx, lean: lean) }) }
                    }
                    continue
                }
                if far {
                    // Houses far from the action: a light living room or bedroom per floor, the second room now and then.
                    if fi == 0 {
                        if parts == 1 || k == 0 {
                            if ctx.rng.chance(0.35) { run("livingL", { KitHome.furnishLivingRoom(room, ctx, lean: true) }) } else { run("lightLiving", { lightLiving(ctx, room) }) }
                        } else if ctx.rng.chance(0.3) { run("kitchenette", { KitKitchen.furnishKitchenette(room, ctx) }) }
                        else if ctx.rng.chance(0.6) { run("lightBed", { lightBedroom(ctx, room) }) }
                    } else if k == 0 || ctx.rng.chance(0.4) {
                        if ctx.rng.chance(0.3) { run("bedroomL", { KitHome.furnishBedroom(room, ctx, lean: true) }) } else { run("lightBed", { lightBedroom(ctx, room) }) }
                    }
                    continue
                }
                if fi == 0 {
                    if parts == 1 { run("home" + l, { KitHome.furnishHome(room, ctx, lean: lean) }) }
                    else if k == 0 { run("living" + l, { KitHome.furnishLivingRoom(room, ctx, lean: lean) }) }
                    else if nf > 1 || ctx.rng.chance(0.5) { run("kitchen", { KitKitchen.furnishKitchen(room, ctx) }) }
                    else { run("bedroom" + l, { KitHome.furnishBedroom(room, ctx, lean: lean) }) }
                } else {
                    if k == 0 || ctx.rng.chance(0.6) { run("bedroom" + l, { KitHome.furnishBedroom(room, ctx, lean: lean) }) } else { run("den" + l, { KitHome.furnishDen(room, ctx, lean: lean) }) }
                }
            }
        }
        r.furnished = true
    }

    /// A sofa facing a TV with a coffee table and an armchair: about 55 boxes.
    private func lightLiving(_ ctx: DecorContext, _ room: DecorRoom) {
        let sofaWall: DecorRoom.Wall = ctx.rng.chance(0.5) ? .b0 : .b1
        let tvWall: DecorRoom.Wall = sofaWall == .b0 ? .b1 : .b0
        for t in [0.5, 0.3, 0.7, 0.2, 0.8] as [Float] where KitHome.sofa(ctx.placer(room, wall: sofaWall, at: t), seats: 3) { break }
        for t in [0.5, 0.35, 0.65, 0.25, 0.75] as [Float] where KitHome.tvStand(ctx.placer(room, wall: tvWall, at: t), width: 1.4) { break }
        KitHome.rug(ctx.placer(room, u: 0.5, v: 0.5).moved(0, -0.85), width: 2.6, depth: 1.7, style: .border)
        KitHome.coffeeTable(ctx.placer(room, u: 0.5, v: 0.5).moved(0, -0.3))
        for t in [0.1, 0.9, 0.2, 0.8] as [Float] where KitHome.bookshelf(ctx.placer(room, wall: tvWall, at: t), width: 0.9, height: 1.2) { break }
        for t in [0.06, 0.94] as [Float] where KitHome.pottedPlant(ctx.placer(room, wall: sofaWall, at: t), size: 1.2) { break }
        for t in [0.5, 0.3, 0.7] as [Float] where KitHome.armchair(ctx.placer(room, wall: .a0, at: t)) { break }
        for t in [0.5, 0.3, 0.7] as [Float] where KitHome.sideTable(ctx.placer(room, wall: .a1, at: t)) { break }
    }

    /// A bed with two nightstands and a wardrobe: about 45 boxes.
    private func lightBedroom(_ ctx: DecorContext, _ room: DecorRoom) {
        let bedWall: DecorRoom.Wall = ctx.rng.chance(0.5) ? .b0 : .b1
        let other: DecorRoom.Wall = bedWall == .b0 ? .b1 : .b0
        for t in [0.5, 0.35, 0.65, 0.25, 0.75] as [Float] {
            let p = ctx.placer(room, wall: bedWall, at: t)
            if KitHome.bed(p, size: .double) {
                KitHome.nightstand(p.moved(-1.0, 0), gap: 0.05)
                KitHome.nightstand(p.moved(1.0, 0), gap: 0.05)
                break
            }
        }
        for t in [0.5, 0.3, 0.7] as [Float] where KitHome.wardrobe(ctx.placer(room, wall: other, at: t), width: 1.4) { break }
        KitHome.dresser(ctx.placer(room, wall: .a1, at: 0.5), width: 1.1, mirror: false)
        KitHome.rug(ctx.placer(room, u: 0.5, v: 0.5).moved(0, -1.0), width: 2.4, depth: 2.0, style: .stripes)
        KitHome.floorLamp(ctx.placer(room, wall: .a0, at: 0.2))
    }

    private func neighbourhoods(_ ctx: DecorContext) {
        let centre = float2(-880 + zs.x, 700 + zs.y)
        var shownHouse = false
        var shownMansion = false
        for r in ctx.buildings where !r.furnished {
            let d = length(r.center - centre)
            let mansion = r.footprint.center.x < -1200 + zs.x
            if mansion {
                furnishHouse(ctx, r, lean: false, rich: true)
                if let roof = DecorRoof(record: r), r.hasFlatRoofAccess { KitRooftop.dressRoof(roof, ctx, flavor: ctx.rng.chance(0.5) ? .lounge : .garden) }
                KitYard.dressHouseYard(ctx, house: r, density: 0.8)
                if !shownMansion, let room = r.room(floor: 0, part: 0) {
                    shownMansion = true
                    let c = r.world(room.rect.a0 + room.rect.width * 0.15, room.rect.b0 + room.rect.depth * 0.5, room.y + 1.6)
                    let t = r.world(room.rect.a0 + room.rect.width * 0.85, room.rect.b0 + room.rect.depth * 0.5, room.y + 1.2)
                    ctx.showcase(c, looking: t, "Hillside mansion lounge")
                }
                continue
            }
            let near = d < 380
            furnishHouse(ctx, r, lean: true, rich: false, far: !near)
            KitYard.dressHouseYard(ctx, house: r, density: near ? 0.4 : 0.15)
            if !shownHouse && near, let room = r.room(floor: 0, part: 0) {
                shownHouse = true
                let c = r.world(room.rect.a0 + room.rect.width * 0.15, room.rect.b0 + room.rect.depth * 0.5, room.y + 1.6)
                let t = r.world(room.rect.a0 + room.rect.width * 0.85, room.rect.b0 + room.rect.depth * 0.5, room.y + 1.2)
                ctx.showcase(c, looking: t, "Zilker bungalow living room")
            }
        }
    }

    // MARK: streets

    private func streets(_ ctx: DecorContext) {
        ctx.space.allowRoad = true
        // East neighbourhood: streets every 96 m from z 538, between Lamar and the section's edge.
        for k in 0..<7 {
            let sz = 538 + zs.y + Float(k) * 96
            KitVehicles.curbParking(ctx, from: float2(-575 + zs.x, sz - 3.4), to: float2(-240 + zs.x, sz - 3.4), density: 0.22)
            KitVehicles.curbParking(ctx, from: float2(-575 + zs.x, sz + 3.4), to: float2(-240 + zs.x, sz + 3.4), density: 0.22, reverse: true)
        }
        // Barton Hills (south) and Clarksville (north) streets.
        KitVehicles.curbParking(ctx, from: float2(-1110 + zs.x, 1140.6 + zs.y), to: float2(-640 + zs.x, 1140.6 + zs.y), density: 0.18)
        KitVehicles.curbParking(ctx, from: float2(-1110 + zs.x, 10.4 + zs.y), to: float2(-640 + zs.x, 10.4 + zs.y), density: 0.15)
        KitVehicles.curbParking(ctx, from: float2(-1110 + zs.x, 104 - 3.4 + zs.y), to: float2(-640 + zs.x, 104 - 3.4 + zs.y), density: 0.15)
        ctx.space.allowRoad = false
        for k in 0..<7 {
            let sz = 538 + zs.y + Float(k) * 96
            KitStreet.utilityLine(ctx, from: float2(-575 + zs.x, sz - 7.5), to: float2(-240 + zs.x, sz - 7.5), spacing: 40)
        }
        KitStreet.utilityLine(ctx, from: float2(-1110 + zs.x, 1136 + zs.y), to: float2(-640 + zs.x, 1136 + zs.y), spacing: 45)
        // Cover clusters where the park meets the neighbourhood.
        for (cx, cz) in [(-560 + zs.x, 600 + zs.y), (-560 + zs.x, 760 + zs.y), (-560 + zs.x, 880 + zs.y), (-420 + zs.x, 690 + zs.y), (-400 + zs.x, 850 + zs.y), (-440 + zs.x, 980 + zs.y)] as [(Float, Float)] {
            KitStreet.cluster(ctx, at: float2(cx, cz), radius: 8)
        }
        ctx.showcase(eye(ctx, -560 + zs.x, 538 + zs.y, 1.7), looking: float3(-420 + zs.x, ctx.ground(-420 + zs.x, 538 + zs.y) + 1.5, 538 + zs.y), "Zilker neighbourhood street")
    }
}
