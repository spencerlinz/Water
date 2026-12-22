import Foundation
import simd

/// How far East Austin moved from where Austin has it (zero on Austin): added to every Austin coordinate here.
private var es: float2 { DecorSections.shift(6) }

/// Section 7: East Side. East Austin: warehouses, small shops, homes, the railway.
/// Decorated with the kits in `Decor/Kits/` (catalog: `Docs/decor/`). See `Docs/decor/SECTIONS.md` for the rules.
///
/// The plan, west to east:
/// - The warehouse district (x 840...1045): 38 big sheds. A few become the East Side's taprooms, a music venue, a market
///   hall, an art space, garages and workshops; the rest are stocked warehouses and loading bays. Behind them, the big
///   yards between the rows are container yards, junk lots, parking and food-truck courts. Roofs are fought over.
/// - The railway (x 1050) and its siding (x 1059) with the standing freight train: crossings, signals, a container yard
///   and cover along the corridor.
/// - The East 7th Street strip and the Pleasant Valley / East 12th / Cesar Chavez frontages: houses turned taquerias,
///   corner stores, bars, barbershops; cafe patios, food trucks, bus stops, murals, utility poles.
/// - Bungalow streets: lean interiors, yards in the middle of the section, driveways, mailboxes, sheds, pocket lots.
struct S07EastSide: DecorSectionPlan {
    let name = "East Side"

    func decorate(_ ctx: DecorContext) {
        let plan = EastSidePlan(ctx)
        plan.run()
    }
}

// MARK: - the plan

private final class EastSidePlan {
    let ctx: DecorContext
    var poi: float2 { float2(1250 + es.x, -350 + es.y) }

    init(_ ctx: DecorContext) { self.ctx = ctx }

    // MARK: helpers

    func dist(_ r: BuildingRecord) -> Float { length(r.center - poi) }

    /// Rooms of the ground floor, the one nearest a door first.
    func groundRooms(_ r: BuildingRecord) -> [DecorRoom] {
        let rooms = (0..<2).compactMap { r.room(floor: 0, part: $0) }
        return rooms.sorted { a, b in nearestDoor(r, a) < nearestDoor(r, b) }
    }

    func nearestDoor(_ r: BuildingRecord, _ room: DecorRoom) -> Float {
        let c = room.bounds.center
        return r.doors.map { length(float2($0.x, $0.z) - c) }.min() ?? 0
    }


    /// A picture from a corner of a room, looking at the far corner.
    func showInside(_ r: BuildingRecord, floor: Int, part: Int = 0, both: Bool = true, _ label: String) {
        guard let room = r.room(floor: floor, part: part) else { return }
        let rr = room.rect
        let eye = r.world(rr.a0 + 0.7, rr.b0 + 0.7, room.y + 1.6)
        let target = r.world(rr.a1 - 1, rr.b1 - 1, room.y + 0.6)
        ctx.showcase(eye, looking: target, label)
        if both {
            ctx.showcase(r.world(rr.a1 - 0.7, rr.b1 - 0.7, room.y + 1.6), looking: r.world(rr.a0 + 1, rr.b0 + 1, room.y + 0.6), label + " back")
        }
    }

    // MARK: run

    func run() {
        warehouses()
        let converted = shopHouses()
        for r in ctx.buildings where r.purpose == .house && !converted.contains(r.id) { house(r) }
        warehouseYards()
        railway()
        hubs()
        streets()
        residential(converted)
        doorClutter()
        silos()
        loot()
        showcases()
    }

    func warehouses() {
        for r in ctx.buildings where r.purpose == .warehouse { warehouse(r) }
    }

    func rect(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float) -> WRect { WRect(x0, x1, z0, z1) }
    /// A rectangle given in Austin's coordinates, moved with the section.
    func arect(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float) -> WRect { WRect(x0 + es.x, x1 + es.x, z0 + es.y, z1 + es.y) }

    /// A loot spot on free ground (checked), outdoors.
    func lootAt(_ x: Float, _ z: Float, tier: Int) {
        guard ctx.lootAdded < ctx.lootBudget, ctx.space.isClear(WRect(x - 0.9, x + 0.9, z - 0.9, z + 0.9), y: 0) else { return }
        let p = ctx.outdoors(x, z, turn: 0)
        p.loot(0, 0, tier: tier)
        p.area?.claim(p.rect(-0.9, 0.9, -0.9, 0.9), y: p.origin.y)
    }

    func showcases() {
        func look(_ ex: Float, _ ey: Float, _ ez: Float, _ tx: Float, _ tz: Float, _ label: String) {
            ctx.showcase(float3(ex, ctx.ground(ex, ez) + ey, ez), looking: float3(tx, ctx.ground(tx, tz), tz), label)
        }
        if let (r, _) = shops.first(where: { $0.kind == .taqueria }) {
            let (turn, door) = frontTurn(r)
            let f = [float2(0, 1), float2(-1, 0), float2(0, -1), float2(1, 0)][turn]
            let e = door + f * 13
            look(e.x, 1.7, e.y, door.x, door.y, "taqueria on East 7th")
            showInside(r, floor: 0, part: 0, both: false, "taqueria inside")
        }
        if let (r, _) = shops.first(where: { $0.kind == .bar }) { showInside(r, floor: 0, part: 0, both: false, "corner bar") }
        for (id, label) in [(1600, "taproom"), (1612, "music venue"), (1585, "loading dock")] {
            if let r = ctx.buildings.first(where: { $0.id == id }) { showInside(r, floor: 0, part: 0, both: false, label) }
        }
        look(972 + es.x, 38, -330 + es.y, 972 + es.x, -380 + es.y, "beer garden")
        if let t = ctx.buildings.first(where: { $0.id == 1600 }) {
            let c = t.center
            ctx.showcase(float3(c.x - 9, t.roofY + 5, c.y - 14), looking: float3(c.x + 3, t.roofY, c.y), "taproom roof")
        }
        look(1020 + es.x, 4, -600 + es.y, 1030 + es.x, -560 + es.y, "container corridor")
        look(1000 + es.x, 42, -700 + es.y, 1030 + es.x, -745 + es.y, "grain silos")
        if let c = courts.first {
            ctx.showcase(float3(c.rect.center.x - 14, ctx.ground(c.rect.center.x, c.rect.center.y) + 5, c.rect.z1 + 16), looking: float3(c.rect.center.x, ctx.ground(c.rect.center.x, c.rect.center.y) + 1, c.rect.center.y), "food truck court")
        }
        look(1250 + es.x, 110, -150 + es.y, 1250 + es.x, -350 + es.y, "East 7th from the air")
    }

    // MARK: the warehouse yards

    /// The big open yards between the warehouse rows, one strip at a time, x 850...1004.
    func warehouseYards() {
        // Y0: building site and a junk lot, north end.
        _ = KitCover.constructionSite(ctx, rect: arect(860, 912, -896, -846))
        _ = KitCover.wreckField(ctx, at: float2(950 + es.x, -870 + es.y), radius: 16)
        _ = KitCover.cluster(ctx, at: float2(985 + es.x, -866 + es.y), radius: 11, density: 0.8, style: .junk)
        // Y1: containers, then a service yard of vans and trucks.
        _ = KitCover.containerYard(ctx, rect: arect(884, 944, -760, -720))
        _ = KitVehicles.serviceYard(ctx, area: arect(958, 1004, -764, -714), fill: 0.5)
        // Y2: staging yard by East 12th.
        _ = KitVehicles.serviceYard(ctx, area: arect(860, 940, -626, -580), fill: 0.45)
        _ = KitCover.cluster(ctx, at: float2(975 + es.x, -604 + es.y), radius: 12, density: 0.9, style: .construction)
        // Y3: the rail-served container yard.
        _ = KitCover.containerYard(ctx, rect: arect(946, 1004, -502, -462))
        _ = KitCover.cluster(ctx, at: float2(885 + es.x, -482 + es.y), radius: 14, density: 1.0, style: .urban)
        // Y4: the taproom's beer garden, food trucks and a lot.
        _ = KitNightlife.furnishBeerGarden(ctx, x: 972 + es.x, z: -378 + es.y, turn: 0, width: 22, depth: 20)
        _ = KitVehicles.foodTruckRow(ctx, from: float2(868 + es.x, -352 + es.y), to: float2(935 + es.x, -352 + es.y), serviceSide: -1)
        _ = KitVehicles.parkingLot(ctx, area: arect(858, 940, -372, -330), fill: 0.45)
        // Y5: the second taproom and the venue's forecourt.
        _ = KitNightlife.furnishBeerGarden(ctx, x: 973 + es.x, z: -248 + es.y, turn: 0, width: 20, depth: 16)
        _ = KitVehicles.parkingLot(ctx, area: arect(858, 944, -244, -196), fill: 0.5)
        // Y6: the market's lot and stalls.
        _ = KitVehicles.parkingLot(ctx, area: arect(858, 940, -122, -68), fill: 0.55)
        _ = KitStreet.cluster(ctx, at: float2(975 + es.x, -92 + es.y), radius: 14, theme: 1)
        // Y7: the arts yard.
        _ = KitStreet.plaza(ctx, rect: arect(870, 995, 18, 72))
    }

    // MARK: the railway

    func railway() {
        // Poles along the west side of the line.
        _ = KitStreet.utilityLine(ctx, from: float2(1038 + es.x, -880 + es.y), to: float2(1038 + es.x, 180 + es.y), spacing: 42)
        // Container yards in the corridor west of the tracks, with the crossings kept clear.
        for (z0, z1) in [(-600.0, -540.0), (-250.0, -190.0)] {
            _ = KitCover.containerYard(ctx, rect: arect(1016, 1044, Float(z0), Float(z1)))
        }
        for z in [Float(-820), -740, -440, -380, -110, -60, 40, 120] {
            _ = KitCover.cluster(ctx, at: float2(1030 + es.x, z + es.y), radius: 9, density: 0.8, style: .junk)
        }
        for z in [Float(-300), -640, 210] { crossing(z) }
    }

    /// A level crossing on the main line at road z: signals either side of the road and a crossbuck.
    func crossing(_ z: Float) {
        for sgn: Float in [-1, 1] {
            let zz = z + sgn * 12.5
            let p = ctx.outdoors(1041.5 + es.x, zz + es.y, turn: sgn > 0 ? 2 : 0)
            guard p.fits(-0.6, 0.6, -0.4, 0.4) else { continue }
            p.reserve(-0.6, 0.6, -0.4, 0.4)
            // The mast, two flashing lamps, the crossbuck and a counterweighted gate arm.
            p.box(-0.07, 0.07, -0.07, 0.07, 0, 3.4, .steel, tint: CityTint.lightConcrete)
            for u: Float in [-0.35, 0.35] {
                p.box(u - 0.12, u + 0.12, 0.07, 0.16, 2.7, 2.95, .steel, tint: CityTint.tar, solid: false)
                p.box(u - 0.08, u + 0.08, 0.16, 0.2, 2.74, 2.91, .linen, tint: CityTint.burntOrange, solid: false)
            }
            p.beam(float3(-0.55, 3.1, 0.1), float3(0.55, 3.8, 0.1), radius: 0.04, .steel, tint: CityTint.lightConcrete)
            p.beam(float3(-0.55, 3.8, 0.1), float3(0.55, 3.1, 0.1), radius: 0.04, .steel, tint: CityTint.lightConcrete)
            p.beam(float3(0, 1.1, 0.1), float3(0, 1.1, 5.5), radius: 0.05, .linen, tint: CityTint.lightConcrete)
            p.box(-0.3, 0.3, -0.2, 0.15, 0.6, 1.2, .steel, tint: CityTint.tar)
        }
    }

    // MARK: streets

    // MARK: shops in houses

    enum Shop: CaseIterable { case taqueria, tienda, bar, vintage, records, cafe, autoShop }

    /// The corners and strips of the East Side where houses have turned into businesses: (centre, radius, how many).
    let hubSpots: [(c: float2, r: Float, n: Int)] = [
        (float2(1250 + es.x, -340 + es.y), 190, 9),   // East 7th, the heart of the POI
        (float2(1500 + es.x, -330 + es.y), 150, 6),   // Pleasant Valley and East 7th
        (float2(1500 + es.x, -650 + es.y), 120, 4),   // Pleasant Valley and East 12th
        (float2(1190 + es.x, -640 + es.y), 120, 3),   // East 12th
        (float2(1500 + es.x, 205 + es.y), 130, 4),    // Pleasant Valley and Cesar Chavez
        (float2(1250 + es.x, 205 + es.y), 120, 3),    // Cesar Chavez
    ]
    var shops: [(r: BuildingRecord, kind: Shop)] = []
    var courts: [(rect: WRect, label: String)] = []
    var parks: [WRect] = []
    var sites: [WRect] = []

    func frontTurn(_ r: BuildingRecord) -> (turn: Int, door: float2) {
        let d = r.doors.first ?? float3(r.center.x, 0, r.center.y)
        let door = float2(d.x, d.z)
        return (Placer.turn(facing: door - r.center), door)
    }

    func shopHouses() -> Set<Int> {
        var taken = Set<Int>()
        let houses = ctx.buildings.filter { $0.purpose == .house }
        var order: [Shop] = []
        let mix: [Shop] = [.taqueria, .tienda, .taqueria, .bar, .vintage, .cafe, .taqueria, .records, .autoShop, .tienda, .bar, .cafe]
        var mi = 0
        for hub in hubSpots {
            let cand = houses.filter { length($0.center - hub.c) < hub.r && !taken.contains($0.id) }.sorted { length($0.center - hub.c) < length($1.center - hub.c) }
            var got = 0
            var chosen: [BuildingRecord] = []
            for h in cand where got < hub.n {
                if chosen.contains(where: { length($0.center - h.center) < 34 }) { continue }
                if shops.contains(where: { length($0.r.center - h.center) < 34 }) { continue }
                chosen.append(h); got += 1
            }
            for h in chosen {
                taken.insert(h.id)
                let k = mix[mi % mix.count]; mi += 1
                order.append(k)
                shops.append((h, k))
            }
        }
        for (r, k) in shops { furnishShop(r, k) }
        return taken
    }

    func furnishShop(_ r: BuildingRecord, _ kind: Shop) {
        let rooms = groundRooms(r)
        for (i, room) in rooms.enumerated() {
            let front = i == 0
            switch kind {
            case .taqueria, .cafe:
                if front { KitKitchen.furnishRestaurant(room, ctx) } else { KitKitchen.furnishRestaurantKitchen(room, ctx) }
            case .tienda:
                if front { _ = KitShop.furnishGeneralStore(room, ctx) } else { KitIndustrial.furnishStockroom(room, ctx) }
            case .bar:
                if front { KitNightlife.furnishBar(room, ctx) } else { KitNightlife.furnishBackroom(room, ctx) }
            case .vintage:
                if front { _ = KitShop.furnishBoutique(room, ctx) } else { KitIndustrial.furnishStockroom(room, ctx) }
            case .records:
                if front { _ = KitShop.furnishGiftShop(room, ctx) } else { KitIndustrial.furnishStockroom(room, ctx) }
            case .autoShop:
                if front { KitIndustrial.furnishGarage(room, ctx) } else { KitIndustrial.furnishWorkshop(room, ctx) }
            }
        }
        // Flats upstairs.
        for f in r.floors.indices where f > 0 {
            for part in 0..<r.rooms(r.floors[f]).count {
                if let room = r.room(floor: f, part: part) { lightUpper(room, r) }
            }
        }
        r.furnished = true
    }

    /// The street side of every shop: a sign board, a striped awning, goods on the lawn beside the path, patio tables.
    func shopFronts() {
        let awnings: [UInt8] = [CityTint.burntOrange, CityTint.wall(3), CityTint.wall(7), CityTint.wall(1), CityTint.siding(5)]
        for (r, kind) in shops {
            let (turn, door) = frontTurn(r)
            let wall = ctx.outdoors(door.x, door.y, turn: turn)
            let brand = ctx.rng.int(6)
            // Sign board over the door and a blade sign at the corner.
            KitShop.wallSign(wall, width: 3.4, height: 0.6, y: 2.45, brand: brand, style: 1)
            KitShop.bladeSign(wall.moved(2.6, 0), y: 2.1, brand: brand)
            // A striped awning over the door, above head height.
            let tint = awnings[ctx.rng.int(awnings.count)]
            let stripe = awnings[ctx.rng.int(awnings.count)]
            for i in 0..<6 {
                let u0 = -1.5 + Float(i) * 0.5
                let c = i % 2 == 0 ? tint : stripe
                wall.box(u0, u0 + 0.5, 0.0, 0.55, 2.55, 2.75, .linen, tint: c, solid: false)
                wall.box(u0, u0 + 0.5, 0.55, 1.1, 2.4, 2.58, .linen, tint: c, solid: false)
                wall.box(u0, u0 + 0.5, 1.1, 1.6, 2.28, 2.42, .linen, tint: c, solid: false)
            }
            switch kind {
            case .taqueria, .cafe, .bar:
                let c = wall.world(-4.8, 0.8)
                _ = KitKitchen.arrangePatioDining(ctx, x: c.x, z: c.z, width: 6.0, depth: 5.0, turn: turn)
            case .tienda, .vintage, .records:
                let q = wall.moved(4.6, 0.4).grounded()
                _ = KitShop.arrangeStorefront(q, width: 5, style: kind == .tienda ? 0 : (kind == .vintage ? 1 : 2), brand: brand)
            case .autoShop:
                let c = wall.world(4.5, 1.0)
                _ = KitVehicles.driveway(ctx, at: float2(c.x, c.z), turn: turn, cars: 1)
            }
        }
    }

    // MARK: hubs

    func findLot(_ w: Float, _ d: Float, near c: float2, radius: Float, step: Float = 4) -> WRect? {
        var best: (Float, WRect)?
        var ox = -radius
        while ox <= radius {
            var oz = -radius
            while oz <= radius {
                let dist = length(float2(ox, oz))
                if dist <= radius, best == nil || dist < best!.0 {
                    let r = WRect(c.x + ox - w / 2, c.x + ox + w / 2, c.y + oz - d / 2, c.y + oz + d / 2)
                    if ctx.space.isClear(r, y: 0) { best = (dist, r) }
                }
                oz += step
            }
            ox += step
        }
        return best?.1
    }

    func hubs() {
        shopFronts()
        // Food-truck courts: trucks along one edge of an open lot, tables and carts in front.
        for (c, label) in [(float2(1250 + es.x, -345 + es.y), "court 7th"), (float2(1520 + es.x, -335 + es.y), "court PV"), (float2(1500 + es.x, 190 + es.y), "court CC")] {
            if let lot = findLot(46, 24, near: c, radius: 120) {
                courts.append((lot, label))
                _ = KitVehicles.foodTruckRow(ctx, from: float2(lot.x0 + 4, lot.z0 + 3), to: float2(lot.x1 - 4, lot.z0 + 3), serviceSide: 1)
                _ = KitStreet.cluster(ctx, at: float2(lot.center.x, lot.z0 + 14), radius: 9, theme: 1)
                lootAt(lot.center.x, lot.z0 + 12, tier: 0)
            }
        }
        // A pocket park, a community garden and a building site (the neighbourhood is changing) near the heart.
        if let lot = findLot(46, 32, near: float2(1330 + es.x, -430 + es.y), radius: 170, step: 3) { _ = KitPark.dressPark(ctx, rect: lot, density: 0.7); parks.append(lot) }
        if let lot = findLot(30, 22, near: float2(1180 + es.x, -210 + es.y), radius: 90) { _ = KitYard.backyard(ctx, rect: lot, theme: .garden, density: 1.0) }
        if let lot = findLot(38, 30, near: float2(1380 + es.x, -190 + es.y), radius: 120) { _ = KitCover.constructionSite(ctx, rect: lot); sites.append(lot) }
        // Intersections with a bus stop and corners.
        for c in [float2(1190 + es.x, -300 + es.y), float2(1450 + es.x, -300 + es.y), float2(1500 + es.x, -300 + es.y), float2(1500 + es.x, -640 + es.y), float2(1500 + es.x, 210 + es.y)] {
            for (dx, dz) in [(1, 1), (-1, 1), (1, -1), (-1, -1)] where ctx.rng.chance(0.6) {
                _ = KitStreet.streetCorner(ctx, at: c + float2(Float(dx) * 12, Float(dz) * 12), toward: float2(Float(-dx), Float(-dz)))
            }
            _ = KitStreet.busStop(ctx, at: c + float2(0, 14), toward: float2(0, -1))
        }
    }

    // MARK: streets

    func streets() {
        // East 7th, East 12th, Pleasant Valley and Cesar Chavez: both pavements.
        for z: Float in [-309, -291] { KitStreet.dressSidewalk(ctx, from: float2(1066 + es.x, z + es.y), to: float2(2040 + es.x, z + es.y), density: 0.22) }
        for z: Float in [-648, -632] { KitStreet.dressSidewalk(ctx, from: float2(1066 + es.x, z + es.y), to: float2(2040 + es.x, z + es.y), density: 0.15) }
        for x: Float in [1490, 1510] { KitStreet.dressSidewalk(ctx, from: float2(x + es.x, -880 + es.y), to: float2(x + es.x, 190 + es.y), density: 0.2) }
        for z: Float in [196.5, 223.5] { KitStreet.dressSidewalk(ctx, from: float2(1066 + es.x, z + es.y), to: float2(2040 + es.x, z + es.y), density: 0.25) }
        // Utility poles down the main residential streets.
        for sz: Float in [-376, -184, 8] { _ = KitStreet.utilityLine(ctx, from: float2(1066 + es.x, sz + 7 + es.y), to: float2(2040 + es.x, sz + 7 + es.y), spacing: 52) }
    }

    // MARK: houses and blocks

    func residential(_ converted: Set<Int>) {
        for r in ctx.buildings where r.purpose == .house && !converted.contains(r.id) {
            let d = dist(r)
            if d < 320 { KitYard.frontYard(ctx, house: r, density: 0.7) }
        }
        blockFeatures()
    }

    /// One fight pocket or neighbourhood amenity in the open middle of many of the blocks between the bungalow rows.
    func blockFeatures() {
        let streetsZ: [Float] = (0..<13).map { -952 + es.y + 96 * Float($0) }
        let segments: [(Float, Float)] = [(1070, 1185), (1195, 1445), (1505, 1705), (1715, 1965), (1975, 2040)].map { ($0.0 + es.x, $0.1 + es.x) }
        for k in 0..<(streetsZ.count - 1) {
            let zc = (streetsZ[k] + streetsZ[k + 1]) * 0.5
            if abs(zc - es.y + 300) < 45 || abs(zc - es.y + 640) < 40 { continue }   // the main roads cut these blocks
            for (x0, x1) in segments {
                let nx = x1 - x0 > 200 ? 2 : 1
                for i in 0..<nx {
                    let cx = x0 + (x1 - x0) * (Float(i) + 0.5) / Float(nx)
                    let d = length(float2(cx, zc) - poi)
                    let chance = max(0.4, min(0.95, 1.3 - d / 700))
                    guard ctx.rng.chance(chance) else { continue }
                    let at = float2(cx + ctx.rng.range(-20, 20), zc + ctx.rng.range(-6, 6))
                    let kind = ctx.rng.int(8)
                    switch kind {
                    case 0, 1: _ = KitCover.cluster(ctx, at: at, radius: 10, density: 0.9, style: .urban)
                    case 2: _ = KitCover.cluster(ctx, at: at, radius: 9, density: 0.8, style: .mixed)
                    case 3: _ = KitYard.cluster(ctx, at: at, radius: 9, theme: .cookout)
                    case 4: _ = KitYard.cluster(ctx, at: at, radius: 9, theme: .garden)
                    case 5: _ = KitStreet.cluster(ctx, at: at, radius: 9, theme: 2)
                    case 6:
                        if let spot = KitPark.findSpot(ctx, in: rect(at.x - 18, at.x + 18, at.y - 16, at.y + 16), u: -6...6, v: -10...10, turn: 0) {
                            _ = KitPark.courtYard(ctx, at: spot, width: 12, depth: 20, turn: 0)
                        } else { _ = KitCover.cluster(ctx, at: at, radius: 9, density: 0.8, style: .urban) }
                    default: _ = KitVehicles.carCluster(ctx, at: at, radius: 9)
                    }
                }
            }
        }
    }


    // MARK: details: clutter at the doors, silos, loot

    /// Crates, barrels and rubbish beside the doors of the warehouses; bins and pots at the houses near the heart.
    func doorClutter() {
        var rng = ctx.rng
        for r in ctx.buildings {
            let isWarehouse = r.purpose == .warehouse
            if !isWarehouse && (dist(r) > 420 || r.doors.isEmpty || !rng.chance(0.55)) { continue }
            for d in r.doors {
                let door = float2(d.x, d.z)
                let out = Placer.turn(facing: door - r.center)
                let base = ctx.outdoors(door.x, door.y, turn: out)
                for _ in 0..<(isWarehouse ? 3 : 2) {
                    let u = rng.chance(0.5) ? rng.range(2.4, 6.5) : -rng.range(2.4, 6.5)
                    let v = rng.range(0.7, 2.2)
                    let spot = base.moved(u, v).grounded()
                    if isWarehouse {
                        switch rng.int(5) {
                        case 0: if spot.reserve(-0.4, 0.4, -0.4, 0.4, gap: 0.3) { spot.prop("Barrel_01", 0, 0, solid: float3(0.56, 0.88, 0.56)) }
                        case 1: if spot.reserve(-0.5, 0.5, -0.4, 0.4, gap: 0.3) { spot.prop("wooden_crate_02", 0, 0, scale: 0.8, solid: float3(0.7, 0.55, 0.7)) }
                        case 2: if spot.reserve(-0.4, 0.4, -0.4, 0.4, gap: 0.3) { spot.prop("trashbag", 0, 0, yaw: rng.range(0, 6)) }
                        case 3: if spot.reserve(-0.4, 0.4, -0.4, 0.4, gap: 0.3) { spot.prop("old_tyre", 0, 0, yaw: rng.range(0, 6)) }
                        default: if spot.reserve(-0.5, 0.5, -0.5, 0.5, gap: 0.3) { spot.prop("cardboard_box_01", 0, 0, yaw: rng.range(0, 6)) }
                        }
                    } else {
                        switch rng.int(3) {
                        case 0: if spot.reserve(-0.35, 0.35, -0.35, 0.35, gap: 0.3) { spot.prop("metal_trash_can", 0, 0, solid: float3(0.6, 0.95, 0.56)) }
                        case 1: if spot.reserve(-0.4, 0.4, -0.4, 0.4, gap: 0.3) { spot.prop("planter_pot_clay", 0, 0) }
                        default: if spot.reserve(-0.4, 0.4, -0.4, 0.4, gap: 0.3) { spot.prop("trashbag", 0, 0, yaw: rng.range(0, 6)) }
                        }
                    }
                }
            }
        }
        ctx.rng = rng
    }

    /// A grain elevator beside the tracks: a row of silos and a headhouse, the East Austin skyline's landmark.
    func silos() {
        guard let lot = findLot(34, 18, near: float2(1030 + es.x, -745 + es.y), radius: 70, step: 3) else { return }
        let p = ctx.outdoors(lot.center.x, lot.center.y, turn: 0)
        p.reserve(-17, 17, -9, 9, gap: 0.5)
        let paints: [UInt8] = [CityTint.lightConcrete, CityTint.lightConcrete, CityTint.wall(4)]
        for i in 0..<4 {
            let u = -12.0 + Float(i) * 7.6
            p.box(Float(u) - 3.2, Float(u) + 3.2, -3.2, 3.2, 0, 17, .concrete, tint: paints[i % 3], flags: CityBox.solid, shape: .cylinder)
            p.box(Float(u) - 3.0, Float(u) + 3.0, -3.0, 3.0, 17, 17.8, .concrete, tint: CityTint.darkConcrete, flags: CityBox.solid, shape: .cone)
            p.box(Float(u) - 3.25, Float(u) + 3.25, -3.25, 3.25, 5.4, 5.6, .steel, tint: CityTint.tar, flags: CityBox.solid, shape: .cylinder)
        }
        // The headhouse and a loading bay, with a step to climb.
        p.box(-17, -8, 5.4, 8.4, 0, 5.2, .brick, tint: CityTint.wall(2), flags: CityBox.solid)
        p.box(-17.2, -7.8, 5.2, 8.6, 5.2, 5.5, .metal, tint: CityTint.tar, flags: CityBox.solid)
        p.box(-3.0, 3.0, 4.0, 6.0, 0, 0.5, .concrete, tint: CityTint.lightConcrete)
    }

    /// Loot on the open ground round the set pieces: yards, corridor, courts, gardens.
    func loot() {
        var rng = ctx.rng
        func scatter(_ c: float2, _ radius: Float, _ n: Int, tier: Int) {
            var got = 0
            for _ in 0..<(n * 12) where got < n {
                let a = rng.range(0, 2 * .pi), rr = rng.range(2, radius)
                let q = c + float2(cos(a), sin(a)) * rr
                let before = ctx.lootAdded
                lootAt(q.x, q.y, tier: tier)
                if ctx.lootAdded > before { got += 1 }
            }
        }
        // Yards (tier 1 where the train is), the corridor, the courts and the shop fronts.
        scatter(float2(915 + es.x, -740 + es.y), 40, 3, tier: 1)
        scatter(float2(975 + es.x, -482 + es.y), 40, 4, tier: 1)
        scatter(float2(1030 + es.x, -570 + es.y), 30, 3, tier: 1)
        scatter(float2(1030 + es.x, -220 + es.y), 30, 3, tier: 1)
        scatter(float2(1030 + es.x, -400 + es.y), 30, 3, tier: 1)
        scatter(float2(905 + es.x, -870 + es.y), 30, 3, tier: 1)
        scatter(float2(910 + es.x, -100 + es.y), 50, 3, tier: 0)
        scatter(float2(910 + es.x, -220 + es.y), 50, 3, tier: 0)
        scatter(float2(905 + es.x, -350 + es.y), 50, 3, tier: 0)
        scatter(float2(930 + es.x, 45 + es.y), 50, 3, tier: 0)
        for c in courts { scatter(c.rect.center, 18, 3, tier: 0) }
        for (r, _) in shops { scatter(r.center, 20, 1, tier: 0) }
        ctx.rng = rng
    }

    // MARK: houses

    /// The patches of floor in front of an outside wall's windows (a tall piece there would block a window).
    func windowZones(_ room: DecorRoom) -> [WRect] {
        let r = room.record
        let s = r.spec, style = s.facade.style
        guard style.ww > 0 else { return [] }
        let windowTop = Float(s.floors) * style.fh + 1.0
        guard style.floorHasWindows(room.floor.index, height: windowTop) else { return [] }
        let reach = CityBuilder.wall + 0.8
        var out: [WRect] = []
        let hwX = (s.x1 - s.x0) * 0.5, midX = (s.x0 + s.x1) * 0.5
        for c in style.windowCentres(halfWidth: hwX) {
            let x0 = midX + c - style.ww * 0.5 - 0.3, x1 = midX + c + style.ww * 0.5 + 0.3
            out.append(WRect(x0, x1, s.z0, s.z0 + reach))
            out.append(WRect(x0, x1, s.z1 - reach, s.z1))
        }
        let hwZ = (s.z1 - s.z0) * 0.5, midZ = (s.z0 + s.z1) * 0.5
        for c in style.windowCentres(halfWidth: hwZ) {
            let z0 = midZ + c - style.ww * 0.5 - 0.3, z1 = midZ + c + style.ww * 0.5 + 0.3
            out.append(WRect(s.x0, s.x0 + reach, z0, z1))
            out.append(WRect(s.x1 - reach, s.x1, z0, z1))
        }
        return out
    }

    /// Whether a footprint of a tall piece would stand in front of a window.
    func atWindow(_ p: Placer, _ zones: [WRect], _ u0: Float, _ u1: Float, _ v0: Float, _ v1: Float) -> Bool {
        let r = p.rect(u0, u1, v0, v1)
        return zones.contains { $0.overlaps(r) }
    }

    static let walls: [DecorRoom.Wall] = [.b0, .b1, .a0, .a1]

    /// Tries `build` at a few spots along each of the walls (in the order given) until one fits.
    @discardableResult
    func onWalls(_ room: DecorRoom, _ walls: [DecorRoom.Wall], ts: [Float] = [0.5, 0.3, 0.7, 0.2, 0.8, 0.12, 0.88], _ build: (Placer) -> Bool) -> Bool {
        for w in walls {
            for t in ts where build(ctx.placer(room, wall: w, at: t)) { return true }
        }
        return false
    }

    func shuffled<T>(_ a: [T]) -> [T] {
        var a = a
        for i in stride(from: a.count - 1, to: 0, by: -1) { a.swapAt(i, ctx.rng.int(i + 1)) }
        return a
    }

    /// A telly on a wall with a sofa and coffee table facing it, in a footprint `reach` m deep.
    func livingGroup(_ p: Placer, floating: Bool, seats: Int = 3) -> Bool {
        let wide: Float = 1.9
        let reach: Float = floating ? 3.9 : 3.6
        guard p.fits(-wide, wide, 0, reach) else { return false }
        KitHome.tvStand(p, width: 1.4, gap: 0)
        KitHome.coffeeTable(p.moved(0, 1.55), width: 1.0, depth: 0.55, gap: 0)
        KitHome.sofa(p.moved(0, 3.35).turned(2), seats: seats, gap: 0)
        p.area?.claim(p.rect(-wide, wide, 0, reach), y: p.origin.y)
        return true
    }

    func lightGround(_ room: DecorRoom, _ r: BuildingRecord) {
        let zones = windowZones(room)
        let W = room.width, D = room.depth
        let long = shuffled(Self.walls)
        if D >= 6.4 {
            // One open room: telly group floating off a long wall, a kitchen run on a short wall, a few extras.
            onWalls(room, long) { livingGroup($0, floating: true) }
            let kwalls = shuffled(Self.walls)
            if dist(r) < 380 || ctx.rng.chance(0.12) {
                onWalls(room, kwalls, ts: [0.5, 0.3, 0.7, 0.2, 0.8]) { p in
                    let fridge: KitKitchen.Seg = atWindow(p, zones, -1.95, -1.05, 0, 0.8) ? .cab(0.9) : .fridge
                    return KitKitchen.counterRun(p, length: 4.0, segs: [fridge, .cab(0.6), .sink, .range(hood: false), .cab(0.6)], clutter: false)
                }
            }
            if dist(r) < 450 { onWalls(room, long.reversed(), ts: [0.2, 0.8, 0.5]) { KitHome.bookshelf($0, width: 0.9, height: 1.1, gap: 0.3) } }
            onWalls(room, Self.walls, ts: [0.1, 0.9, 0.5]) { KitHome.pottedPlant($0, size: 1.0) }
        } else if W >= 8 {
            // A long narrow room: sofa and telly facing each other across it, the kitchen at one end.
            onWalls(room, shuffled([.b0, .b1]), ts: [0.35, 0.65, 0.2, 0.8]) { p in
                guard p.fits(-1.9, 1.9, 0, D - 0.1) else { return false }
                KitHome.tvStand(p, width: 1.4, gap: 0)
                KitHome.coffeeTable(p.moved(0, D * 0.5 - 0.3), width: 1.0, depth: 0.55, gap: 0)
                KitHome.sofa(p.moved(0, D - 0.15).turned(2), gap: 0)
                p.area?.claim(p.rect(-1.9, 1.9, 0, D - 0.1), y: p.origin.y)
                return true
            }
            if dist(r) < 380 || ctx.rng.chance(0.12) {
                onWalls(room, [.a0, .a1], ts: [0.5]) { p in
                    let fridge: KitKitchen.Seg = atWindow(p, zones, -1.5, -0.6, 0, 0.8) ? .cab(0.9) : .fridge
                    return KitKitchen.counterRun(p, length: min(D - 0.8, 3.4), segs: [fridge, .sink, .range(hood: false), .cab(0.6)], clutter: false)
                }
            }
            onWalls(room, long, ts: [0.8, 0.15]) { KitHome.pottedPlant($0) }
        } else {
            onWalls(room, long) { livingGroup($0, floating: false, seats: 2) }
        }
    }

    func lightUpper(_ room: DecorRoom, _ r: BuildingRecord) {
        let zones = windowZones(room)
        let walls = shuffled(Self.walls)
        let size: KitHome.BedSize = room.width * room.depth > 70 ? .queen : .double
        // The bed head to a wall, a nightstand beside it.
        var done = false
        for w in walls where !done {
            let p = ctx.placer(room, wall: w, at: 0.5)
            if KitHome.bed(p, size: size, gap: 0) {
                KitHome.nightstand(p.moved(size == .queen ? 1.15 : 0.95, 0), gap: 0.35)
                done = true
            }
        }
        onWalls(room, walls, ts: [0.2, 0.8, 0.5]) { p in
            if atWindow(p, zones, -0.7, 0.7, 0, 0.7) { return false }
            return KitHome.wardrobe(p, width: 1.2)
        }
        if dist(r) < 450 { onWalls(room, walls, ts: [0.5, 0.2, 0.8]) { KitHome.dresser($0, width: 1.2, mirror: false) } }
    }

    func house(_ r: BuildingRecord) {
        for f in r.floors.indices {
            let parts = r.rooms(r.floors[f]).count
            for part in 0..<parts {
                guard let room = r.room(floor: f, part: part) else { continue }
                if f == 0 {
                    if parts == 2 && part == 1 { lightKitchenStrip(room, r) } else { lightGround(room, r) }
                } else {
                    lightUpper(room, r)
                }
            }
        }
        r.furnished = true
    }

    func lightKitchenStrip(_ room: DecorRoom, _ r: BuildingRecord) {
        let zones = windowZones(room)
        onWalls(room, shuffled([.b0, .b1]), ts: [0.5, 0.3, 0.7]) { p in
            let fridge: KitKitchen.Seg = atWindow(p, zones, -2.0, -1.1, 0, 0.8) ? .cab(0.9) : .fridge
            return KitKitchen.counterRun(p, length: min(room.width - 1.5, 4.0), segs: [fridge, .cab(0.6), .sink, .range(hood: false), .cab(0.6)], clutter: false)
        }
        onWalls(room, [.b0, .b1], ts: [0.8, 0.2]) { KitKitchen.diningSet($0, seats: 4) }
    }

    // MARK: warehouses

    enum Role { case stock, loading, workshop, garage, taproom, venue, market, gallery, foodHall }

    func role(_ r: BuildingRecord) -> Role {
        switch r.id {
        case 1600, 1606: return .taproom
        case 1612: return .venue
        case 1626: return .market
        case 1633, 1625: return .gallery
        case 1599: return .foodHall
        case 1565, 1578, 1631, 1644: return .garage
        case 1558, 1598, 1611, 1566, 1591, 1618: return .workshop
        case 1572, 1579, 1585, 1592, 1604, 1605, 1619, 1624, 1559: return .loading
        default: return .stock
        }
    }

    /// A cheap stocked room: a few pallet racks on the long walls, loads and a forklift in the middle, lanes kept open.
    func leanWarehouse(_ room: DecorRoom) {
        for w in shuffled([DecorRoom.Wall.b0, .b1]) {
            for t in [0.2, 0.5, 0.8] as [Float] { _ = KitIndustrial.palletRack(ctx.placer(room, wall: w, at: t), bays: 2, levels: 2) }
        }
        var rng = ctx.rng
        for t in [0.18, 0.4, 0.62, 0.84] as [Float] {
            let p = ctx.placer(room, u: t, v: 0.5, turn: rng.int(4))
            if rng.chance(0.55) { _ = KitIndustrial.palletLoad(p, kind: rng.chance(0.3) ? .drums : .cartons) } else { _ = KitIndustrial.palletStack(p, count: 4 + rng.int(5)) }
        }
        ctx.rng = rng
        _ = KitIndustrial.forklift(ctx.placer(room, u: 0.5, v: 0.3, turn: 1))
    }

    func warehouse(_ r: BuildingRecord) {
        let role = role(r)
        let rooms = groundRooms(r)
        for (i, room) in rooms.enumerated() {
            let front = i == 0
            switch role {
            case .stock:
                if front { KitIndustrial.furnishWarehouse(room, ctx) } else { leanWarehouse(room) }
            case .loading:
                if front { KitIndustrial.furnishLoadingBay(room, ctx) } else { leanWarehouse(room) }
            case .workshop:
                if front { KitIndustrial.furnishWorkshop(room, ctx) } else { leanWarehouse(room) }
            case .garage:
                if front { KitIndustrial.furnishGarage(room, ctx) } else { leanWarehouse(room) }
            case .taproom:
                if front { KitNightlife.furnishTaproom(room, ctx) } else { KitNightlife.furnishBackroom(room, ctx) }
            case .venue:
                if front { KitNightlife.furnishMusicVenue(room, ctx) } else { KitNightlife.furnishBackroom(room, ctx) }
            case .market:
                if front { _ = KitShop.furnishMarket(room, ctx) } else { KitIndustrial.furnishStockroom(room, ctx) }
            case .gallery:
                if front { KitCivic.furnishMuseum(room, ctx) } else { KitIndustrial.furnishWorkshop(room, ctx) }
            case .foodHall:
                if front { KitKitchen.furnishRestaurant(room, ctx) } else { KitKitchen.furnishRestaurantKitchen(room, ctx) }
            }
        }
        if let roof = DecorRoof(record: r) {
            switch role {
            case .taproom: KitRooftop.dressRoof(roof, ctx, flavor: .lounge)
            case .market: KitRooftop.dressRoof(roof, ctx, flavor: .solar, amount: 0.6)
            case .gallery: KitRooftop.dressRoof(roof, ctx, flavor: .garden)
            default: KitRooftop.dressRoof(roof, ctx, amount: 0.6)
            }
        }
        r.furnished = true
    }
}
