import Foundation
import simd

/// Section 5: Hyde Park. Hyde Park's bungalows and the north end of the map.
/// Decorated with the kits in `Decor/Kits/` (catalog: `Docs/decor/`). See `Docs/decor/SECTIONS.md` for the rules.
///
/// What is here: about 400 bungalows (Hyde Park proper, Rosedale to the west, Cherrywood across I-35), the north end of
/// the Drag (four shops) and two campus halls. The map has no corner shops, so a handful of bungalows round the
/// village crossing at Hyde Park's heart become a grocer, a cafe, a bar, a thrift shop and a bookshop. Houses are
/// furnished by a budget: the nearer the village, the fuller the rooms and yards.
struct S05HydePark: DecorSectionPlan {
    let name = "Hyde Park"

    func decorate(_ ctx: DecorContext) {
        HydeParkDecorator(ctx).run()
    }
}

private final class HydeParkDecorator {
    let ctx: DecorContext
    let village = AustinPlan.current.kind == .compact ? float2(-450, -1150) : float2(50, -1760)
    var shopHouses: [Int: ShopKind] = [:]

    enum ShopKind: Int { case grocery, cafe, bar, thrift, books, taproom }

    init(_ ctx: DecorContext) { self.ctx = ctx }

    // MARK: helpers

    func dist(_ r: BuildingRecord, _ p: float2) -> Float { simd.length(r.center - p) }

    /// Whether every metre cell of a rectangle is free ground in this section (any slope), or, with `flat`, clear and flat.
    func cellsFree(_ r: WRect, flat: Bool) -> Bool {
        if flat { return ctx.space.isClear(r, y: 0) }
        var x = r.x0 + 0.5
        while x < r.x1 {
            var z = r.z0 + 0.5
            while z < r.z1 {
                if ctx.space.at(x, z) != 0 || !ctx.inSection(x, z) { return false }
                z += 1.5
            }
            x += 1.5
        }
        return true
    }

    /// The nearest free rectangle `w` x `d` (world, x by z) round `c`, searching outwards in rings.
    func findFree(_ w: Float, _ d: Float, near c: float2, maxR: Float = 260, step: Float = 5, margin: Float = 1.5, flat: Bool = false) -> WRect? {
        var r: Float = 0
        while r <= maxR {
            let n = r < 1 ? 1 : Int(2 * Float.pi * r / step)
            for k in 0..<n {
                let a = Float(k) / Float(n) * 2 * Float.pi
                let x = c.x + cos(a) * r, z = c.y + sin(a) * r
                let rect = WRect(x - w / 2, x + w / 2, z - d / 2, z + d / 2)
                if cellsFree(rect.inset(-margin), flat: flat) { return rect }
            }
            r += step
        }
        return nil
    }

    /// A spot where an arrangement with the footprint u (across) by v (forward) fits, facing south (+z).
    func findAt(u: ClosedRange<Float>, v: ClosedRange<Float>, near c: float2, maxR: Float = 260) -> float2? {
        let w = u.upperBound - u.lowerBound, d = v.upperBound - v.lowerBound
        guard let r = findFree(w, d, near: c, maxR: maxR, margin: 1.5, flat: true) else { return nil }
        return float2((r.x0 + r.x1) / 2 - (u.lowerBound + u.upperBound) / 2, r.z0 - v.lowerBound)
    }

    func snap(_ v: float2) -> float2 { abs(v.x) > abs(v.y) ? float2(v.x > 0 ? 1 : -1, 0) : float2(0, v.y >= 0 ? 1 : -1) }

    /// Metres from a point to the next road cell going `dir` (nil when there is none within `maxD`).
    func roadDistance(from p: float2, dir: float2, maxD: Float = 40) -> Float {
        var t: Float = 1
        while t < maxD {
            if ctx.space.at(p.x + dir.x * t, p.y + dir.y * t) == 1 { return t }
            t += 1
        }
        return maxD
    }

    /// The street-facing door of a house and the way it faces.
    func frontDoor(_ r: BuildingRecord) -> (door: float3, out: float2) {
        var best: (float3, float2, Float)?
        for d in r.doors {
            let o = snap(float2(d.x, d.z) - r.center)
            let rd = roadDistance(from: float2(d.x, d.z), dir: o)
            if best == nil || rd < best!.2 { best = (d, o, rd) }
        }
        let b = best ?? (r.doors.first ?? float3(r.center.x, 0, r.center.y), float2(0, 1), 0)
        return (b.0, b.1)
    }

    /// Which half (0 or 1) of a divided floor the front door opens into.
    func frontPart(_ r: BuildingRecord) -> Int {
        let (d, _) = frontDoor(r)
        guard let div = r.floors.first?.divider else { return 0 }
        return r.local(d).y < div.b ? 0 : 1
    }

    /// A made-up room: a rectangle of a floor at one end of the house (`left`: the low end of a) and on the door's side
    /// (`front`) or the other.
    func corner(_ r: BuildingRecord, floor: Int, len: Float, depth: Float, left: Bool, front: Bool) -> DecorRoom? {
        guard floor < r.floors.count else { return nil }
        let i = r.inner
        let (d, _) = frontDoor(r)
        let frontLow = r.local(d).y < i.center.y
        let low = frontLow == front
        let ln = min(len, i.width), dp = min(depth, i.depth)
        let a0 = left ? i.a0 : i.a1 - ln
        let b0 = low ? i.b0 : i.b1 - dp
        return DecorRoom(record: r, floor: r.floors[floor], rect: DRect(a0, a0 + ln, b0, b0 + dp))
    }

    /// A loot spot on free ground at or near a point (tries a few offsets).
    func lootNear(_ x: Float, _ z: Float, tier: Int) {
        for (dx, dz) in [(0, 0), (2, 0), (-2, 0), (0, 2), (0, -2), (3, 3), (-3, -3), (3, -3), (-3, 3)] as [(Float, Float)] {
            let px = x + dx, pz = z + dz
            guard ctx.space.at(px, pz) == 0, ctx.inSection(px, pz) else { continue }
            ctx.outdoors(px, pz, turn: 0).loot(0, 0, tier: tier)
            ctx.space.mark(WRect(px - 0.8, px + 0.8, pz - 0.8, pz + 0.8), 4)
            return
        }
    }

    // MARK: run

    func run() {
        let houses = ctx.buildings.filter { $0.purpose == .house }
        shopsAtCrossing(houses)
        drag()
        campusHalls()
        hub()
        outskirts()
        residences(houses)
        streets()
    }

    // MARK: the village: bungalows turned into shops

    func shopsAtCrossing(_ houses: [BuildingRecord]) {
        let near = houses.filter { dist($0, village) < 90 && ($0.inner.width > 10.5) }.sorted { dist($0, village) < dist($1, village) }
        var chosen: [BuildingRecord] = []
        for h in near where chosen.count < 6 {
            if chosen.allSatisfy({ simd.length($0.center - h.center) > 22 }) { chosen.append(h) }
        }
        let kinds: [ShopKind] = [.grocery, .cafe, .bar, .thrift, .books, .taproom]
        for (i, h) in chosen.enumerated() {
            let kind = kinds[i % kinds.count]
            shopHouses[h.id] = kind
            furnishShop(h, kind)
            h.furnished = true
            storefront(h, kind, brand: i)
            if i < 3 {
                let (d, o) = frontDoor(h)
                let e = float3(d.x + o.x * 13 + (-o.y) * 5, 0, d.z + o.y * 13 + o.x * 5)
                ctx.showcase(float3(e.x, ctx.ground(e.x, e.z) + 1.8, e.z), looking: float3(d.x, ctx.ground(d.x, d.z) + 1.3, d.z), "village shop \(i + 1)")
            }
        }
        // The crossing itself: signals, hydrants, a bus stop, a news stand and a food truck patio.
        for (sx, sz) in [(1, 1), (-1, 1), (1, -1), (-1, -1)] as [(Float, Float)] {
            _ = KitStreet.streetCorner(ctx, at: float2(village.x + sx * 8, village.y + sz * 8), toward: float2(-sx, -sz))
        }
        _ = KitStreet.busStop(ctx, at: float2(village.x + 14, village.y - 7.5), toward: float2(0, 1))
        _ = KitStreet.cluster(ctx, at: float2(village.x - 16, village.y + 17), radius: 7, theme: 0)
        if let at = findAt(u: -8.5...8.5, v: 0...9.5, near: float2(village.x + 30, village.y + 22), maxR: 80) {
            _ = KitPark.foodTruckPatio(ctx, at: at, turn: 0, tables: 4, bay: true, truck: { KitVehicles.foodTruck($0) })
            lootNear(at.x + 5, at.y + 11, tier: 1)
        }
        if let lot = findFree(30, 14, near: float2(village.x - 30, village.y - 30), maxR: 100) {
            _ = KitVehicles.parkingLot(ctx, area: lot, fill: 0.55, maxVehicles: 14)
        }
    }

    func furnishShop(_ r: BuildingRecord, _ kind: ShopKind) {
        let fp = frontPart(r)
        for f in r.floors {
            let n = r.rooms(f).count
            for part in 0..<n {
                guard let room = r.room(floor: f.index, part: part) else { continue }
                if f.index == 0 {
                    if n == 1 || part == fp {
                        switch kind {
                        case .grocery: _ = KitShop.furnishGeneralStore(room, ctx)
                        case .cafe: KitKitchen.furnishRestaurant(room, ctx)
                        case .bar: KitNightlife.furnishBar(room, ctx)
                        case .thrift: _ = KitShop.furnishBoutique(room, ctx)
                        case .books: _ = KitShop.furnishGiftShop(room, ctx)
                        case .taproom: KitNightlife.furnishTaproom(room, ctx)
                        }
                    } else {
                        switch kind {
                        case .cafe: KitKitchen.furnishRestaurantKitchen(room, ctx)
                        case .bar, .taproom: KitNightlife.furnishBackroom(room, ctx)
                        default: KitIndustrial.furnishStockroom(room, ctx)
                        }
                    }
                } else if r.purpose == .shop {
                    // Student flats over the shops: one made-up room at the stairs end.
                    if part == 0, let c = corner(r, floor: f.index, len: 9, depth: 6.5, left: ctx.rng.chance(0.5), front: true) { KitHome.furnishStudioFlat(c, ctx, lean: true) }
                } else {
                    KitHome.furnishBedroom(room, ctx, lean: true)
                }
            }
        }
    }

    func storefront(_ r: BuildingRecord, _ kind: ShopKind, brand: Int) {
        let (d, o) = frontDoor(r)
        let turn = Placer.turn(facing: o)
        let x = d.x + o.x * 0.7, z = d.z + o.y * 0.7
        switch kind {
        case .grocery: _ = KitShop.arrangeStorefront(ctx.outdoors(x, z, turn: turn), width: 7, style: 0, brand: brand)
        case .thrift: _ = KitShop.arrangeStorefront(ctx.outdoors(x, z, turn: turn), width: 7, style: 1, brand: brand)
        case .books: _ = KitShop.arrangeStorefront(ctx.outdoors(x, z, turn: turn), width: 7, style: 2, brand: brand)
        case .cafe:
            _ = KitKitchen.arrangePatioDining(ctx, x: x + o.x * 1.2, z: z + o.y * 1.2, width: 8, depth: 4, turn: turn)
        case .bar, .taproom:
            _ = KitNightlife.furnishBeerGarden(ctx, x: x + o.x * 1.5, z: z + o.y * 1.5, turn: turn, width: 8, depth: 6)
        }
        let side = float2(-o.y, o.x)
        let p = KitStreet.sidewalkSpot(ctx, x + o.x * 3 + side.x * 4.5, z + o.y * 3 + side.y * 4.5, turn: turn)
        _ = KitStreet.bikeRack(p, loops: 3, bikes: 1)
    }

    // MARK: the Drag: four shops facing Guadalupe

    func drag() {
        let shops = ctx.buildings.filter { $0.purpose == .shop }.sorted { $0.center.y > $1.center.y }
        let kinds: [ShopKind] = [.books, .cafe, .thrift, .grocery]
        for (i, r) in shops.enumerated() {
            let kind = kinds[i % kinds.count]
            // These are big: two rooms a floor. The one by the door is the shop, the other its stockroom or kitchen.
            furnishShop(r, kind)
            // Upstairs: student flats, a little.
            r.furnished = true
            KitRooftop.dressFacade(r, ctx, amount: 1)
            if let roof = DecorRoof(record: r) {
                KitRooftop.dressRoof(roof, ctx, flavor: i % 2 == 0 ? .lounge : .billboard, amount: 0.8)
            }
        }
        // The street in front: a terrace for the cafe, the rest of the sidewalk dressed, a stop and a news stand.
        let z0 = shops.map { $0.footprint.z0 }.min() ?? -1480, z1 = shops.map { $0.footprint.z1 }.max() ?? -1386
        _ = KitStreet.dressSidewalk(ctx, from: float2(-266.2, z1), to: float2(-266.2, z0), density: 1.1)
        if shops.count > 1 {
            let c = shops[1]
            _ = KitStreet.cafeTerrace(ctx, from: float2(-267.5, c.footprint.z0 + 3), to: float2(-267.5, c.footprint.z1 - 3), rows: 1)
        }
        _ = KitStreet.busStop(ctx, at: float2(-266, (z0 + z1) / 2), toward: float2(1, 0))
        _ = KitCover.dressAlley(ctx, from: float2(-303, z0), to: float2(-303, z1), width: 5, density: 0.8)
        if let lot = findFree(26, 14, near: float2(-325, (z0 + z1) / 2), maxR: 60) {
            _ = KitVehicles.parkingLot(ctx, area: lot, fill: 0.6, maxVehicles: 10)
        }
        let zc = (z0 + z1) / 2
        ctx.showcase(float3(-243, ctx.ground(-243, zc + 8) + 2.2, zc + 8), looking: float3(-270, ctx.ground(-270, zc - 8) + 1.8, zc - 8), "the Drag")
        if let s = shops.first, let room = s.room(floor: 0, part: 0) {
            let rr = room.rect
            ctx.showcase(s.world(rr.a0 + 1, rr.b0 + 1, room.y + 1.65), looking: s.world(rr.a1 - 2, rr.b1 - 1, room.y + 0.9), "Drag shop inside")
        }
    }

    // MARK: campus halls

    func campusHalls() {
        let halls = ctx.buildings.filter { $0.purpose == .civic }
        for r in halls {
            let fp = frontPart(r)
            for f in r.floors where f.index < 3 {
                let n = r.rooms(f).count
                for part in 0..<n {
                    guard let room = r.room(floor: f.index, part: part) else { continue }
                    switch f.index {
                    case 0: if part == fp { KitCivic.furnishLobby(room, ctx) }
                    case 1: if part == fp { KitCivic.furnishClassroom(room, ctx) } else { KitCivic.furnishLectureHall(room, ctx) }
                    default: if part == fp { KitCivic.furnishLibrary(room, ctx) }
                    }
                }
            }
            r.furnished = true
            let (d, o) = frontDoor(r)
            _ = KitStreet.cluster(ctx, at: float2(d.x + o.x * 9, d.z + o.y * 9), radius: 6, theme: 2)
            if let roof = DecorRoof(record: r), r.hasFlatRoofAccess { KitRooftop.dressRoof(roof, ctx) }
        }
        if let r = halls.first, let room = r.room(floor: 0, part: 0) {
            let rr = room.rect
            ctx.showcase(r.world(rr.a0 + 1, rr.b0 + 1, room.y + 1.65), looking: r.world(rr.a1 - 2, rr.b1 - 1, room.y + 0.9), "campus hall inside")
        }
    }

    // MARK: the hub: Shipe Park and the fights round it

    /// The first size in the list that fits, nearest to `c`.
    func findFirst(_ sizes: [(Float, Float)], near c: float2, maxR: Float = 220) -> WRect? {
        for (w, d) in sizes { if let r = findFree(w, d, near: c, maxR: maxR, margin: 1) { return r } }
        return nil
    }

    func hub() {
        // Shipe Park: the open block middle next to the village.
        if let park = findFirst([(72, 28), (58, 24), (44, 22)], near: float2(village.x + 80, village.y + 45)) {
            _ = KitPark.dressPark(ctx, rect: park.inset(1), density: 1.1)
            let c = park.center
            ctx.showcase(float3(c.x - 34, ctx.ground(c.x - 34, c.y + 14) + 7, c.y + 14), looking: float3(c.x, ctx.ground(c.x, c.y), c.y), "Shipe Park")
            lootNear(c.x, c.y, tier: 1)
            lootNear(c.x + 8, c.y - 4, tier: 0)
        }
        if let c = findFirst([(24, 24), (20, 20)], near: float2(village.x - 90, village.y + 50)) { _ = KitPark.playground(ctx, at: c.center, radius: 9) }
        if let at = findAt(u: -7...7, v: -0.8...20.8, near: float2(village.x - 130, village.y - 50), maxR: 220) { _ = KitPark.courtYard(ctx, at: at); lootNear(at.x, at.y + 10, tier: 1) }
        if let at = findAt(u: -11...11, v: -2...20, near: float2(-190, -1800), maxR: 150) {
            _ = KitPark.ballfield(ctx, at: at)
            lootNear(at.x, at.y + 6, tier: 1)
        }
        if let at = findAt(u: -6...6, v: 0...20, near: float2(-80, -1700), maxR: 150) { _ = KitPark.concertLawn(ctx, at: at, width: 8) }
        if let c = findFirst([(26, 18), (20, 14)], near: float2(250, -1700), maxR: 150) {
            _ = KitYard.backyard(ctx, rect: c, theme: .garden, density: 1)
            lootNear(c.center.x, c.center.y, tier: 0)
        }
        // A house going up on a lot.
        if let c = findFirst([(26, 22), (22, 18)], near: float2(-150, -1700), maxR: 220) {
            _ = KitCover.constructionSite(ctx, rect: c)
            lootNear(c.center.x, c.center.y, tier: 1)
            ctx.showcase(float3(c.center.x, ctx.ground(c.center.x, c.z1 + 24) + 12, c.z1 + 24), looking: float3(c.center.x, ctx.ground(c.center.x, c.center.y), c.center.y), "building site")
        }
        // Fight pockets: cover to run between.
        let styles: [KitCover.ClusterStyle] = [.urban, .junk, .urban, .mixed, .urban, .junk]
        let pockets: [float2] = [float2(60, -1800), float2(-60, -1740), float2(110, -1860), float2(-160, -1860), float2(230, -1760), float2(-300, -1770),
                                 float2(320, -1700), float2(-20, -1900), float2(120, -1700), float2(-250, -1700), float2(400, -1800), float2(10, -1640),
                                 float2(-420, -1850), float2(-380, -1720), float2(470, -1900), float2(250, -1900), float2(-100, -1930), float2(-520, -1600),
                                 float2(-840, -1700), float2(-760, -1860), float2(-700, -1560), float2(-900, -1560), float2(740, -1700)]
        for (i, p) in pockets.enumerated() {
            if let c = findFirst([(22, 22), (16, 16)], near: p, maxR: 90) {
                _ = KitCover.cluster(ctx, at: c.center, radius: 8, density: 1.3, style: styles[i % styles.count])
                if i % 2 == 0 { lootNear(c.center.x + 3, c.center.y + 3, tier: 0) }
                if i == 0 { ctx.showcase(float3(c.x0 - 6, ctx.ground(c.x0 - 6, c.z1 + 8) + 4, c.z1 + 8), looking: float3(c.center.x, ctx.ground(c.center.x, c.center.y) + 0.5, c.center.y), "cover pocket") }
            }
        }
        for c in [float2(-30, -1690), float2(150, -1700)] {
            if let r = findFirst([(24, 22), (18, 16)], near: c, maxR: 120) { _ = KitPark.picnicGrove(ctx, at: r.center, radius: 9) }
        }
        // Neighbourhood vignettes in the block middles: cookouts, a kids' yard, a workshop, a lounge.
        let themes: [KitYard.Theme] = [.cookout, .kids, .relax, .workshop, .garden, .cookout, .pool, .kids]
        let vig: [float2] = [float2(0, -1700), float2(-110, -1800), float2(90, -1840), float2(-210, -1760), float2(190, -1860), float2(280, -1800), float2(-330, -1830),
                             float2(380, -1730), float2(-470, -1790), float2(-610, -1700), float2(-880, -1780), float2(-720, -1640), float2(690, -1850)]
        for (i, c) in vig.enumerated() {
            if let r = findFirst([(18, 18), (14, 14)], near: c, maxR: 80) { _ = KitYard.cluster(ctx, at: r.center, radius: 7, theme: themes[i % themes.count]) }
        }
        // A tangle of cars at the crossing of Speedway and the village street.
        ctx.space.allowRoad = true
        _ = KitVehicles.carCluster(ctx, at: float2(170, -1760), radius: 9, count: 4)
        ctx.space.allowRoad = false
    }

    // MARK: Rosedale, Cherrywood and the highway

    func outskirts() {
        for (c, kind) in [(float2(-880, -1740), 0), (float2(-760, -1860), 1), (float2(-960, -1560), 2), (float2(760, -1760), 3)] as [(float2, Int)] {
            switch kind {
            case 0: if let r = findFree(24, 24, near: c, maxR: 140) { _ = KitPark.playground(ctx, at: r.center, radius: 9) }
            case 1: if let at = findAt(u: -7...7, v: -0.8...20.8, near: c, maxR: 200) { _ = KitPark.courtYard(ctx, at: at) }
            case 2: if let r = findFree(26, 26, near: c, maxR: 140) { _ = KitPark.picnicGrove(ctx, at: r.center, radius: 10) }
            default: if let r = findFree(24, 24, near: c, maxR: 140) { _ = KitPark.playground(ctx, at: r.center, radius: 9) }
            }
        }
        for c in [float2(-840, -1640), float2(-700, -1780), float2(780, -1860)] {
            if let r = findFree(20, 20, near: c, maxR: 120) {
                _ = KitCover.cluster(ctx, at: r.center, radius: 8, density: 0.8, style: .urban)
                lootNear(r.center.x + 2, r.center.y + 2, tier: 0)
            }
        }
        // I-35 north of its decks: a jam and a blockade.
        ctx.space.allowRoad = true
        _ = KitVehicles.policeBlockade(ctx, from: float2(545, -1790), to: float2(575, -1790))
        _ = KitVehicles.carCluster(ctx, at: float2(560, -1700), radius: 10, count: 6)
        _ = KitCover.wreckField(ctx, at: float2(560, -1860), radius: 10)
        ctx.space.allowRoad = false
        ctx.showcase(float3(560, ctx.ground(560, -1752) + 2.2, -1752), looking: float3(560, ctx.ground(560, -1795) + 1.2, -1795), "I-35 blockade")
    }

    // MARK: houses

    func residences(_ all: [BuildingRecord]) {
        let rest = all.filter { shopHouses[$0.id] == nil }.sorted { dist($0, village) < dist($1, village) }
        let reserve = 6000
        for (i, r) in rest.enumerated() {
            let left = rest.count - i
            let per = (DecorContext.boxBudget - reserve - ctx.boxesAdded) / left
            let tier = per >= 250 ? 3 : per >= 165 ? 2 : per >= 100 ? 1 : 0
            furnishHouse(r, tier: tier)
            r.furnished = true
        }
        // Showcases: a bungalow close to the village, inside and out.
        if let r = rest.first(where: { $0.floors.count == 2 }) ?? rest.first, let room = r.room(floor: 0, part: 0) {
            let rr = room.rect
            ctx.showcase(r.world(rr.a0 + 0.8, rr.b0 + 0.8, room.y + 1.65), looking: r.world(rr.a1 - 1, rr.b1 - 1, room.y + 0.9), "bungalow inside")
            let (d, o) = frontDoor(r)
            ctx.showcase(float3(d.x + o.x * 14, ctx.ground(d.x + o.x * 14, d.z + o.y * 14) + 2.0, d.z + o.y * 14), looking: float3(r.center.x, ctx.ground(r.center.x, r.center.y) + 1.5, r.center.y), "bungalow front")
        }
    }

    func furnishHouse(_ r: BuildingRecord, tier: Int) {
        let rooms0 = r.rooms(r.floors[0]).count
        let fp = frontPart(r)
        // Ground floor.
        if let room = r.room(floor: 0, part: 0) {
            switch tier {
            case 3:
                if rooms0 == 2 {
                    for part in 0..<2 {
                        guard let rm = r.room(floor: 0, part: part) else { continue }
                        if part == fp { KitHome.furnishLivingRoom(rm, ctx, lean: true) }
                        else if r.floors.count > 1 || ctx.rng.chance(0.5) { KitKitchen.furnishKitchen(rm, ctx) } else { KitHome.furnishBedroom(rm, ctx, lean: true) }
                    }
                } else {
                    KitHome.furnishHome(room, ctx, lean: true)
                }
            case 2:
                if rooms0 == 2 {
                    for part in 0..<2 {
                        guard let rm = r.room(floor: 0, part: part) else { continue }
                        if part == fp { KitHome.furnishLivingRoom(rm, ctx, lean: true) } else { KitHome.furnishBedroom(rm, ctx, lean: true) }
                    }
                } else if ctx.rng.chance(0.55) {
                    KitHome.furnishHome(room, ctx, lean: true)
                } else if let c = corner(r, floor: 0, len: 7.5, depth: 5.2, left: ctx.rng.chance(0.5), front: true) {
                    KitHome.furnishLivingRoom(c, ctx, lean: true)
                }
            default:
                // A single room of the house, whichever end: cheap but lived in.
                let left = ctx.rng.chance(0.5)
                if tier == 1, let c = corner(r, floor: 0, len: 7.0, depth: 5.0, left: left, front: true) {
                    KitHome.furnishLivingRoom(c, ctx, lean: true)
                } else if let c = corner(r, floor: 0, len: 5.2, depth: 4.4, left: left, front: ctx.rng.chance(0.5)) {
                    KitHome.furnishBedroom(c, ctx, lean: true)
                }
            }
        }
        // Upstairs.
        if r.floors.count > 1 && tier >= 2 {
            for part in 0..<r.rooms(r.floors[1]).count {
                if tier == 3 || ctx.rng.chance(0.4) {
                    if r.rooms(r.floors[1]).count == 1, let c = corner(r, floor: 1, len: 8, depth: 5.5, left: ctx.rng.chance(0.5), front: ctx.rng.chance(0.5)) {
                        KitHome.furnishBedroom(c, ctx, lean: true)
                    } else if let rm = r.room(floor: 1, part: part) {
                        KitHome.furnishBedroom(rm, ctx, lean: true)
                    }
                }
            }
        }
        // The yard.
        let density: Float = tier == 3 ? 0.7 : tier == 2 ? 0.4 : tier == 1 ? 0.25 : 0.12
        _ = KitYard.dressHouseYard(ctx, house: r, density: density)
    }

    // MARK: streets

    func streets() {
        // The big roads' sidewalks.
        _ = KitStreet.dressSidewalk(ctx, from: float2(162, -1990), to: float2(162, -1570), density: 0.6)
        _ = KitStreet.dressSidewalk(ctx, from: float2(178, -1990), to: float2(178, -1570), density: 0.6)
        _ = KitStreet.dressSidewalk(ctx, from: float2(-590, -1990), to: float2(-590, -1520), density: 0.5)
        _ = KitStreet.dressSidewalk(ctx, from: float2(-540, -1941), to: float2(500, -1941), density: 0.35)
        // Wires down the village streets.
        _ = KitStreet.utilityLine(ctx, from: float2(-300, -1753), to: float2(480, -1753), spacing: 38)
        _ = KitStreet.utilityLine(ctx, from: float2(57, -1990), to: float2(57, -1540), spacing: 38)
        _ = KitStreet.utilityLine(ctx, from: float2(-320, -1657), to: float2(500, -1657), spacing: 44)
        // Parked cars along the village street.
        ctx.space.allowRoad = true
        _ = KitVehicles.curbParking(ctx, from: float2(-100, -1763.5), to: float2(40, -1763.5), density: 0.35)
        _ = KitVehicles.curbParking(ctx, from: float2(60, -1756.5), to: float2(160, -1756.5), density: 0.35)
        ctx.space.allowRoad = false
    }
}
