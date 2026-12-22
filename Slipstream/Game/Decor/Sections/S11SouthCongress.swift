import Foundation
import simd

/// Section 11: South Congress. South Congress Avenue's shops, the street south of the river.
/// Decorated with the kits in `Decor/Kits/` (catalog: `Docs/decor/`). See `Docs/decor/SECTIONS.md` for the rules.
///
/// The map gives this section a 1.3 km strip: a 30 m avenue with a 4 m sidewalk and a 3 m grass strip either side, and
/// 81 shops (22 to 25 m wide, one or two floors, flat roofs you can climb) set back behind them, with 21 parking lots in
/// the gaps between. Round that, 562 houses on the neighbourhood grid. The plan:
/// - the north end by the bridge is the motel and the live-music stretch, the middle (round the POI) is boutiques, cafes,
///   food-truck lots and vintage, the south end is hardware, garages and used-car lots;
/// - every shop building is two units (front and back, or side by side), each furnished for what it sells;
/// - the avenue is dressed as a street: parked cars, bus stops, hedges down the middle, clusters of wrecks, cafe tables;
/// - the houses behind get lean, partly-filled rooms, richest nearest the avenue (the budget is spent where people land).
struct S11SouthCongress: DecorSectionPlan {
    let name = "South Congress"

    func decorate(_ ctx: DecorContext) {
        SouthCongressPlan(ctx).run()
    }
}

// MARK: - the plan

/// What a room is furnished as.
private enum Use {
    case boutique, vintage, gift, general, cafe, diner, bar, venue, taproom, market, garage, workshop
    case stock, kitchen, backroom, lounge, lobby, bedrooms, loft, office, hardware
}

private final class SouthCongressPlan {
    let ctx: DecorContext
    var rng: SplitMix { get { ctx.rng } set { ctx.rng = newValue } }

    /// Total boxes this plan allows itself (the hard budget is `DecorContext.boxBudget`).
    let cap = 106_000
    var spent: Int { ctx.boxesAdded }

    struct Shop {
        let rec: BuildingRecord
        let west: Bool
        var front: Use
        var back: Use
        var zc: Float { rec.center.y }
    }
    var shops: [Shop] = []
    var houses: [BuildingRecord] = []
    /// Parking lots (world rectangles) found in the strip.
    var lots: [WRect] = []

    init(_ ctx: DecorContext) { self.ctx = ctx }

    // MARK: run

    func run() {
        for r in ctx.buildings.sorted(by: { $0.id < $1.id }) {
            if r.purpose == .shop { shops.append(Shop(rec: r, west: r.center.x < 0, front: .general, back: .stock)) }
            else if r.purpose == .house { houses.append(r) }
            else { ctx.plainFurniture(r) }
        }
        shops.sort { ($0.west ? 0 : 1, $0.zc) < ($1.west ? 0 : 1, $1.zc) }
        findLots()
        assignUses()

        // The venue's queue, before the door aprons are kept clear.
        for s in shops where s.front == .venue { venueQueue(s) }
        for s in shops { KitRooftop.dressFacade(s.rec, ctx, amount: 0.9) }
        claimDoorAprons()

        for s in shops { furnishShop(s) }
        for s in shops { roof(s) }
        lotsAndStreet()
        for s in shops { storefront(s) }
        outdoorLoot()
        furnishHouses()
        showcases()
        ctx.space.allowRoad = false
    }

    // MARK: survey

    func findLots() {
        var seen = Set<Int>()
        func key(_ i: Int, _ j: Int) -> Int { (j + 3000) * 4000 + (i + 1000) }
        for j in 560..<1900 {
            for i in -90..<90 {
                let x = Float(i) + 0.5, z = Float(j) + 0.5
                guard ctx.space.cover(x, z) == .parking, ctx.space.at(x, z) == 0, !seen.contains(key(i, j)) else { continue }
                var stack = [(i, j)]
                var x0 = i, x1 = i, z0 = j, z1 = j
                seen.insert(key(i, j))
                while let (a, b) = stack.popLast() {
                    x0 = min(x0, a); x1 = max(x1, a); z0 = min(z0, b); z1 = max(z1, b)
                    for (da, db) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                        let na = a + da, nb = b + db
                        if na < -90 || na >= 90 || nb < 560 || nb >= 1900 { continue }
                        if ctx.space.cover(Float(na) + 0.5, Float(nb) + 0.5) == .parking, ctx.space.at(Float(na) + 0.5, Float(nb) + 0.5) == 0, !seen.contains(key(na, nb)) {
                            seen.insert(key(na, nb)); stack.append((na, nb))
                        }
                    }
                }
                if (x1 - x0) >= 8 && (z1 - z0) >= 8 { lots.append(WRect(Float(x0), Float(x1 + 1), Float(z0), Float(z1 + 1))) }
            }
        }
        lots.sort { $0.z0 < $1.z0 }
    }

    /// Zone pools: north end (motel, music), the middle, the south end.
    func assignUses() {
        for side in [true, false] {
            var prev: Use? = nil
            var prevZ: Use? = nil
            for i in shops.indices where shops[i].west == side {
                let z = shops[i].zc
                let pool: [Use]
                if z < 800 { pool = [.venue, .bar, .bar, .diner, .gift, .gift, .vintage, .cafe, .boutique, .boutique] }
                else if z < 1000 { pool = [.boutique, .boutique, .boutique, .gift, .gift, .cafe, .vintage, .vintage, .general, .diner, .taproom] }
                else if z < 1450 { pool = [.boutique, .boutique, .boutique, .vintage, .vintage, .vintage, .gift, .gift, .cafe, .cafe, .diner, .market, .bar, .bar, .taproom] }
                else if z < 1700 { pool = [.general, .general, .hardware, .hardware, .garage, .vintage, .diner, .bar, .market, .gift] }
                else { pool = [.hardware, .hardware, .garage, .garage, .garage, .general, .diner, .bar, .vintage] }
                var pick = pool[rng.int(pool.count)]
                var tries = 0
                while (pick == prev || pick == prevZ) && tries < 6 { pick = pool[rng.int(pool.count)]; tries += 1 }
                shops[i].front = pick
                prevZ = prev
                prev = pick
                shops[i].back = backUse(for: pick, z: z)
            }
        }
        // The motel: the two two-floor buildings nearest the river on the east side.
        let motel = shops.indices.filter { !shops[$0].west && shops[$0].rec.spec.floors >= 2 && shops[$0].zc < 700 }
        for i in motel { shops[i].front = .lobby; shops[i].back = .bedrooms }
        if let i = motel.last { shops[i].front = .bedrooms; shops[i].back = .lounge }
        // A proper music venue in the first single-floor shop at the north end.
        if let i = shops.indices.first(where: { shops[$0].west && shops[$0].rec.spec.floors == 1 && shops[$0].zc < 700 }) {
            shops[i].front = .venue; shops[i].back = .backroom
        }
    }

    func backUse(for u: Use, z: Float) -> Use {
        let r = rng.int(10)
        switch u {
        case .cafe, .diner: return r < 7 ? .kitchen : .stock
        case .bar, .taproom, .venue: return r < 6 ? .backroom : (r < 8 ? .stock : .lounge)
        case .garage: return .workshop
        case .hardware, .general, .market: return r < 8 ? .stock : .gift
        case .boutique, .vintage, .gift:
            return r < 4 ? .stock : (r < 7 ? .vintage : (r < 9 ? .gift : .cafe))
        default: return .stock
        }
    }

    // MARK: building interiors

    /// Keeps the part of a room nearest the avenue and claims the rest, so a furnisher only fills that much.
    func trim(_ room: DecorRoom, keep: Float) {
        guard keep < 0.99 else { return }
        let b = room.bounds
        let west = b.center.x < 0
        let w = b.x1 - b.x0
        let k = w * keep
        let r = west ? WRect(b.x0, b.x1 - k, b.z0, b.z1) : WRect(b.x0 + k, b.x1, b.z0, b.z1)
        room.area.claim(r, y: room.y)
    }

    func furnish(_ use: Use, _ room: DecorRoom, keep: Float = 1) {
        trim(room, keep: keep)
        switch use {
        case .boutique, .vintage: _ = KitShop.furnishBoutique(room, ctx)
        case .gift: _ = KitShop.furnishGiftShop(room, ctx)
        case .general, .hardware: _ = KitShop.furnishGeneralStore(room, ctx)
        case .market: _ = KitShop.furnishMarket(room, ctx)
        case .cafe, .diner: KitKitchen.furnishRestaurant(room, ctx)
        case .bar: KitNightlife.furnishBar(room, ctx)
        case .venue: KitNightlife.furnishMusicVenue(room, ctx)
        case .taproom: KitNightlife.furnishTaproom(room, ctx)
        case .lounge: KitNightlife.furnishLounge(room, ctx)
        case .garage:
            KitIndustrial.furnishGarage(room, ctx)
            KitVehicles.garage(room, ctx, fleet: .everyday, fill: 0.5)
        case .workshop: KitIndustrial.furnishWorkshop(room, ctx)
        case .stock: KitIndustrial.furnishStockroom(room, ctx)
        case .kitchen: KitKitchen.furnishRestaurantKitchen(room, ctx)
        case .backroom: KitNightlife.furnishBackroom(room, ctx)
        case .lobby: KitOffice.furnishReception(room, ctx)
        case .bedrooms: KitHome.furnishBedroom(room, ctx, lean: true)
        case .loft: KitHome.furnishStudioFlat(room, ctx, lean: true)
        case .office: KitOffice.furnishPrivateOffice(room, ctx)
        }
    }

    func furnishShop(_ s: Shop) {
        let rec = s.rec
        let hot = abs(s.zc - 1150) < 420
        // Which of the ground-floor rooms is the street one: both when the building runs along the avenue's cross axis.
        for fl in 0..<rec.floors.count {
            let parts = rec.rooms(rec.floors[fl]).count
            for part in 0..<parts {
                guard let room = rec.room(floor: fl, part: part) else { continue }
                let b = room.bounds
                // The room nearer the avenue is the front one (for the side-by-side layout both are).
                let nearAvenue = abs(b.center.x) < abs(rec.center.x) - 0.5
                let isBack = rec.alongX ? false : !nearAvenue
                if fl == 0 {
                    if isBack || (rec.alongX && part == 1) {
                        furnish(s.back, room, keep: hot ? 0.55 : 0.35)
                    } else {
                        furnish(s.front, room, keep: hot ? 0.85 : 0.6)
                    }
                } else {
                    switch s.front {
                    case .lobby, .bedrooms: furnish(.bedrooms, room, keep: 0.7)
                    default:
                        if part == 0 { furnish(rng.chance(0.5) ? .loft : .bedrooms, room, keep: hot ? 0.4 : 0.3) }
                        else if hot { furnish(.office, room, keep: 0.6) }
                    }
                }
            }
        }
        rec.furnished = true
    }

    // MARK: roofs

    func roof(_ s: Shop) {
        guard s.rec.hasFlatRoofAccess, let r = DecorRoof(record: s.rec) else { return }
        let hot = abs(s.zc - 1150) < 420
        var flavor: KitRooftop.RoofFlavor = .auto
        let k = rng.int(10)
        switch s.front {
        case .bar, .taproom, .venue, .cafe, .lobby: flavor = k < 6 ? .lounge : .billboard
        case .boutique, .vintage, .gift: flavor = k < 3 ? .lounge : (k < 6 ? .billboard : .mechanical)
        default: flavor = k < 3 ? .billboard : .mechanical
        }
        KitRooftop.dressRoof(r, ctx, flavor: flavor, amount: hot ? 0.6 : 0.35)
    }

    // MARK: doors and storefronts

    func claimDoorAprons() {
        for s in shops {
            let sp = s.rec.spec
            for d in s.rec.doors {
                let rect: WRect
                if abs(d.x - sp.x1) < 0.6 { rect = WRect(sp.x1 - 0.5, sp.x1 + 4, d.z - 1.8, d.z + 1.8) }
                else if abs(d.x - sp.x0) < 0.6 { rect = WRect(sp.x0 - 4, sp.x0 + 0.5, d.z - 1.8, d.z + 1.8) }
                else if abs(d.z - sp.z1) < 0.6 { rect = WRect(d.x - 1.8, d.x + 1.8, sp.z1 - 0.5, sp.z1 + 4) }
                else { rect = WRect(d.x - 1.8, d.x + 1.8, sp.z0 - 4, sp.z0 + 0.5) }
                ctx.space.mark(rect, 4)
            }
        }
    }

    func venueQueue(_ s: Shop) {
        let sp = s.rec.spec
        guard let d = s.rec.doors.first(where: { abs($0.x - (s.west ? sp.x1 : sp.x0)) < 0.6 }) else { return }
        _ = KitNightlife.furnishDoorQueue(ctx, x: s.west ? sp.x1 + 1 : sp.x0 - 1, z: d.z - 2.0, turn: s.west ? 3 : 1, length: 4)
    }

    func storefront(_ s: Shop) {
        let rec = s.rec, sp = rec.spec
        let out = s.west ? 3 : 1
        let wallX = s.west ? sp.x1 : sp.x0
        let goodsX = s.west ? sp.x1 + 1 : sp.x0 - 1
        guard let door = rec.doors.first(where: { abs($0.x - wallX) < 0.6 }) else { return }
        let doorZ = door.z
        // Frontage segments along the avenue wall: (z0, z1, use).
        var segs: [(Float, Float, Use)] = []
        if rec.alongX {
            let mid = (sp.z0 + sp.z1) / 2
            segs = [(sp.z0 + 0.5, mid - 0.3, s.front), (mid + 0.3, sp.z1 - 0.5, s.back == .stock || s.back == .kitchen || s.back == .workshop || s.back == .backroom ? s.front : s.back)]
        } else {
            segs = [(sp.z0 + 0.5, doorZ - 2.6, s.front), (doorZ + 2.6, sp.z1 - 0.5, s.front)]
        }
        // The blade sign by the door, the street's name for the shop.
        let bi = rng.int(6)
        let hotFront = abs(s.zc - 1150) < 480
        if hotFront { _ = KitShop.bladeSign(ctx.outdoors(wallX + (s.west ? 0.04 : -0.04), doorZ + (rng.chance(0.5) ? 2.2 : -2.2), turn: out), y: 2.5, brand: bi) }
        for (z0, z1, use) in segs where z1 - z0 > 3 {
            let zc = (z0 + z1) / 2
            _ = KitShop.wallSign(ctx.outdoors(wallX + (s.west ? 0.04 : -0.04), zc, turn: out), width: min(4.2, z1 - z0 - 0.6), height: 0.65, y: 2.75, brand: rng.int(6), style: rng.int(2))
            let len = z1 - z0
            guard hotFront else { continue }
            switch use {
            case .cafe, .diner, .bar, .taproom, .venue, .lounge:
                var z = z0 + 1.6
                var n = 0
                while z < z1 - 1.2 && n < 2 {
                    let p = ctx.outdoors(goodsX, z, turn: out)
                    _ = KitStreet.cafeTable(p, seats: rng.chance(0.6) ? 2 : 4, umbrella: true, tint: UInt8(40 + rng.int(8)))
                    z += 3.6
                    n += 1
                }
            case .boutique, .vintage:
                let p = ctx.outdoors(goodsX, z0 + len * 0.3, turn: out)
                _ = KitShop.clothesRack(p, width: 1.6)
                _ = KitShop.saleBin(ctx.outdoors(goodsX, z0 + len * 0.75, turn: out), width: 1.4, brand: 1)
                _ = KitShop.aFrameSign(ctx.outdoors(goodsX, z0 + len * 0.55, turn: out))
            case .gift:
                _ = KitShop.spinnerRack(ctx.outdoors(goodsX, z0 + len * 0.3, turn: out))
                _ = KitShop.displayTable(ctx.outdoors(goodsX, z0 + len * 0.7, turn: out), width: 1.6, depth: 0.9)
            case .general, .hardware, .market:
                _ = KitShop.produceStand(ctx.outdoors(goodsX, z0 + len * 0.3, turn: out), length: 1.8)
                _ = KitShop.vendingMachine(ctx.outdoors(goodsX, z0 + len * 0.8, turn: out))
            case .garage, .workshop:
                _ = KitCover.tireStack(ctx.outdoors(goodsX, z0 + len * 0.35, turn: out), count: 4)
                _ = KitCover.trafficCones(ctx.outdoors(goodsX, z0 + len * 0.7, turn: out), count: 3)
            default: break
            }
        }
    }

    // MARK: lots and the street

    func lotsAndStreet() {
        // Lots: each gets a character by where it is.
        for (i, lot) in lots.enumerated() {
            let west = lot.x1 < 0
            let theme = lotTheme(i, lot)
            lotScene(lot, theme: theme, west: west)
        }
        streetScene()
    }

    enum LotTheme { case motel, foodTrucks, parking, beerGarden, plaza, construction, junk, containers, usedCars, market }

    func lotTheme(_ i: Int, _ lot: WRect) -> LotTheme {
        let z = (lot.z0 + lot.z1) / 2
        if z < 700 { return .motel }
        if z < 1000 { return i % 2 == 0 ? .foodTrucks : .parking }
        if z < 1450 {
            let pool: [LotTheme] = [.foodTrucks, .foodTrucks, .beerGarden, .plaza, .foodTrucks, .market, .construction, .foodTrucks]
            return pool[i % pool.count]
        }
        if z < 1700 { return [.usedCars, .foodTrucks, .parking, .junk][i % 4] }
        return [.parking, .containers, .usedCars, .junk][i % 4]
    }

    func lotScene(_ lot: WRect, theme: LotTheme, west: Bool) {
        let r = lot.inset(0.5)
        switch theme {
        case .motel:
            motelCourt(lot)
        case .foodTrucks:
            // Trucks along the back of the lot serving toward the avenue, tables and umbrellas in front of them.
            let bx = west ? lot.x0 + 3.2 : lot.x1 - 3.2
            let from = west ? float2(bx, lot.z0 + 1) : float2(bx, lot.z1 - 1)
            let to = west ? float2(bx, lot.z1 - 1) : float2(bx, lot.z0 + 1)
            _ = KitVehicles.foodTruckRow(ctx, from: from, to: to, serviceSide: 1)
            var z = lot.z0 + 2.5
            let tx = west ? lot.x1 - 3.5 : lot.x0 + 3.5
            while z < lot.z1 - 2 {
                _ = KitStreet.cafeTable(ctx.outdoors(tx, z, turn: west ? 3 : 1), seats: 4, umbrella: true, tint: UInt8(36 + rng.int(12)))
                z += 3.6
            }
            if (lot.z1 - lot.z0) >= 15 {
                let cz = (lot.z0 + lot.z1) / 2
                let cx = (lot.x0 + lot.x1) / 2 + (west ? -1 : 1)
                _ = KitCover.shippingContainer(ctx.outdoors(cx - 3, cz, turn: 0), length: 6.06, colour: [.blue, .orange, .green, .white][rng.int(4)], open: false)
            }
            _ = KitStreet.hedgePlanter(ctx.outdoors((lot.x0 + lot.x1) / 2, lot.z0 + 1.5, turn: 0), length: 3)
            _ = KitStreet.hedgePlanter(ctx.outdoors((lot.x0 + lot.x1) / 2, lot.z1 - 1.5, turn: 2), length: 3)
        case .parking:
            _ = KitVehicles.parkingLot(ctx, area: r, fill: 0.55, maxVehicles: 14)
        case .usedCars:
            _ = KitVehicles.parkingLot(ctx, area: r, fill: 0.9, maxVehicles: 20)
            _ = KitShop.signTotem(ctx.outdoors(west ? lot.x1 - 1.5 : lot.x0 + 1.5, lot.z0 + 2, turn: west ? 3 : 1), height: 5, brand: rng.int(6))
        case .beerGarden:
            let c = (lot.z0 + lot.z1) / 2
            _ = KitNightlife.furnishBeerGarden(ctx, x: west ? lot.x0 + 1 : lot.x1 - 1, z: c - (lot.z1 - lot.z0) / 2 + 1.5, turn: 0,
                                                width: lot.x1 - lot.x0 - 2, depth: lot.z1 - lot.z0 - 3)
        case .plaza:
            _ = KitStreet.plaza(ctx, rect: r)
        case .construction:
            _ = KitCover.constructionSite(ctx, rect: r, fenced: true)
        case .junk:
            _ = KitCover.dressLot(ctx, rect: r, theme: .junkyard)
        case .containers:
            _ = KitCover.dressLot(ctx, rect: r, theme: .containers)
        case .market:
            _ = KitStreet.cluster(ctx, at: lot.center, radius: min(lot.x1 - lot.x0, lot.z1 - lot.z0) / 2 - 1, theme: 1)
        }
    }

    /// The motel's courtyard: a pool, loungers, a hot tub, patio sets and a sign out front.
    func motelCourt(_ lot: WRect) {
        let cx = (lot.x0 + lot.x1) / 2
        let pz = lot.z0 + 5.5
        _ = KitYard.pool(ctx.outdoors(cx, pz, turn: 0), width: 8, depth: 4.4)
        for k in 0..<5 {
            _ = KitYard.sunLounger(ctx.outdoors(cx - 3.6 + Float(k) * 1.8, pz + 5.2, turn: 0), towel: CityTint.siding(k % 4))
        }
        _ = KitYard.hotTub(ctx.outdoors(lot.x1 - 3.5, pz + 1.2, turn: 1))
        _ = KitYard.patioSet(ctx.outdoors(lot.x0 + 3, pz + 1.5, turn: 0))
        _ = KitYard.pergola(ctx.outdoors(cx + 4.5, lot.z1 - 4.8, turn: 2))
        _ = KitVehicles.parkingLot(ctx, area: WRect(lot.x0 + 0.5, lot.x1 - 0.5, lot.z1 - 7, lot.z1 - 0.5), fill: 0.6, maxVehicles: 4)
        // The sign on the strip out front, between the two buildings.
        _ = KitShop.signTotem(ctx.outdoors(21.0, 597.0, turn: 1), height: 7.5, brand: 1)
    }

    /// Loot lying about outdoors: lot middles, the car clusters in the road. (`lootBudget` is 120.)
    func outdoorLoot() {
        func spot(_ x: Float, _ z: Float, tier: Int) -> Bool {
            let p = ctx.outdoors(x, z, turn: 0)
            guard p.reserve(-0.6, 0.6, 0, 1.2) else { return false }
            p.loot(0, 0.6, tier: tier)
            return true
        }
        for (i, lot) in lots.enumerated() {
            let theme = lotTheme(i, lot)
            let tier = theme == .foodTrucks || theme == .motel || theme == .market ? 2 : 1
            let c = lot.center
            var placed = 0
            for (dx, dz): (Float, Float) in [(0, 0), (2, 1.5), (-2, -1.5), (3, -2), (-3, 2), (0, 3), (0, -3)] where placed < 2 {
                if spot(c.x + dx, c.y + dz, tier: tier) { placed += 1 }
            }
        }
        ctx.space.allowRoad = true
        for zc: Float in [735, 960, 1170, 1360, 1550, 1760] {
            for dx: Float in [0, 3, -3, 6, -6] { if spot(dx, zc + 3, tier: 1) { break } }
        }
        ctx.space.allowRoad = false
    }

    func streetScene() {
        let zN: Float = 575, zS: Float = 1880
        // Hedge planters down the middle of the avenue: chest-high cover with gaps to run through.
        ctx.space.allowRoad = true
        var z: Float = 590
        while z < zS - 10 {
            if abs(z - 1300) > 20 {
                // (On the avenue's middle line, where its lanes are painted to part.)
                _ = rng.int(5)
                _ = KitStreet.hedgePlanter(ctx.outdoors(0, z, turn: rng.chance(0.5) ? 0 : 2), length: rng.chance(0.5) ? 4 : 2.4)
                if rng.chance(0.3) { _ = KitStreet.streetLamp(ctx.outdoors(0, z + 8, turn: 0), double: true) }
            }
            z += (z > 880 && z < 1420) ? 14 + Float(rng.int(6)) : 24 + Float(rng.int(10))
        }
        // Wrecks and abandoned cars in the roadway: fighting spots.
        for zc: Float in [620, 735, 860, 960, 1060, 1170, 1250, 1360, 1460, 1550, 1650, 1760, 1840] {
            _ = KitVehicles.carCluster(ctx, at: float2(Float(rng.int(9)) - 4, zc), radius: 7, count: 5)
        }
        // Parked cars along both kerbs, round the cross street.
        for (from, to) in [(zN, Float(1285)), (Float(1315), zS)] {
            KitVehicles.curbParking(ctx, from: float2(-12.8, from), to: float2(-12.8, to), density: 0.5)
            KitVehicles.curbParking(ctx, from: float2(12.8, from), to: float2(12.8, to), density: 0.5, reverse: true)
        }
        ctx.space.allowRoad = false
        // Corners at the cross street.
        for (cx, cz, tx, tz) in [(-17.5, 1291.0, 1.0, 1.0), (17.5, 1291.0, -1.0, 1.0), (-17.5, 1309.0, 1.0, -1.0), (17.5, 1309.0, -1.0, -1.0)] {
            _ = KitStreet.streetCorner(ctx, at: float2(Float(cx), Float(cz)), toward: float2(Float(tx), Float(tz)))
        }
        // Bus stops, alternating sides.
        var side = true
        for bz: Float in [690, 905, 1105, 1230, 1500, 1745] {
            _ = KitStreet.busStop(ctx, at: float2(side ? -17.0 : 17.0, bz), toward: float2(side ? 1 : -1, 0))
            side.toggle()
        }
        // The sidewalks themselves, richer through the middle.
        let segs: [(Float, Float, Float)] = [(zN, 900, 0.8), (900, 1420, 1.3), (1420, zS, 0.7)]
        for (a, b, d) in segs {
            _ = KitStreet.dressSidewalk(ctx, from: float2(-18.3, a), to: float2(-18.3, b), density: d)
            _ = KitStreet.dressSidewalk(ctx, from: float2(18.3, a), to: float2(18.3, b), density: d)
        }
    }

    // MARK: houses

    func furnishHouses() {
        // Nearest the avenue first: that is where the budget goes.
        let sorted = houses.sorted { abs($0.center.x) < abs($1.center.x) }
        for h in sorted {
            let left = cap - spent
            if left < 40 { break }
            let d = abs(h.center.x)
            let keep: Float = d < 110 ? 0.6 : (d < 260 ? 0.4 : 0.25)
            let rooms = h.allRooms
            for room in rooms where room.floor.index == 0 {
                if spent > cap - 60 { break }
                trimHouse(room, keep: keep)
                KitHome.furnishHome(room, ctx, lean: true)
                if d >= 110 { break }
            }
            if d < 60, spent < cap - 3000 {
                for room in rooms where room.floor.index > 0 {
                    trimHouse(room, keep: 0.4)
                    KitHome.furnishHome(room, ctx, lean: true)
                    break
                }
            }
            h.furnished = true
        }
    }

    /// Fills only a fraction of a room: claims a slab from the far end.
    func trimHouse(_ room: DecorRoom, keep: Float) {
        let b = room.bounds
        // Keep the slab nearest the avenue.
        let west = b.center.x < 0
        let w = b.x1 - b.x0
        let r = west ? WRect(b.x0, b.x1 - w * keep, b.z0, b.z1) : WRect(b.x0 + w * keep, b.x1, b.z0, b.z1)
        room.area.claim(r, y: room.y)
    }

    // MARK: showcases

    func showcases() {
        func shot(_ rec: BuildingRecord, floor: Int, part: Int, _ label: String) {
            guard let room = rec.room(floor: floor, part: part) else { return }
            let b = room.bounds
            let alongZ = (b.z1 - b.z0) > (b.x1 - b.x0)
            let y = room.y + 1.6
            let c = b.center
            if alongZ {
                ctx.showcase(float3(c.x, y, b.z0 + 1.6), looking: float3(c.x, y - 0.4, b.z1 - 1), label)
            } else {
                let west = c.x < 0
                ctx.showcase(float3(west ? b.x0 + 1.6 : b.x1 - 1.6, y, c.y), looking: float3(west ? b.x1 - 1 : b.x0 + 1, y - 0.4, c.y), label)
            }
        }
        func pick(_ u: Use, near z: Float = 1150, back: Bool = false) -> Shop? {
            shops.filter { (back ? $0.back : $0.front) == u }.min { abs($0.zc - z) < abs($1.zc - z) }
        }
        func frontPart(_ s: Shop) -> Int {
            let rec = s.rec
            if rec.alongX { return 0 }
            for p in 0..<2 { if let r = rec.room(floor: 0, part: p), abs(r.bounds.center.x) < abs(rec.center.x) { return p } }
            return 0
        }
        if let s = shops.first(where: { $0.front == .venue }) { shot(s.rec, floor: 0, part: frontPart(s), "Live-music venue") }
        if let s = pick(.cafe) { shot(s.rec, floor: 0, part: frontPart(s), "Cafe") }
        if let s = pick(.boutique) { shot(s.rec, floor: 0, part: frontPart(s), "Boutique") }
        if let s = pick(.market) { shot(s.rec, floor: 0, part: frontPart(s), "Vintage market hall") }
        if let s = shops.first(where: { $0.front == .lobby }) { shot(s.rec, floor: 0, part: frontPart(s), "Motel lobby") }
        let g = { (x: Float, z: Float) in self.ctx.ground(x, z) }
        ctx.showcase(float3(-16.5, g(-16.5, 1010) + 1.7, 1010), looking: float3(-4, g(-4, 1100) + 1.2, 1100), "The avenue through the core")
        ctx.showcase(float3(8, g(8, 1480) + 1.7, 1480), looking: float3(-8, g(-8, 1380) + 1.2, 1380), "Parked cars and wrecks, looking north")
        ctx.showcase(float3(-6, g(-6, 970) + 46, 970), looking: float3(8, g(8, 1050) + 2, 1050), "The core from above")
        if lots.count > 4 {
            let lot = lots[4]
            let ex: Float = lot.x1 < 0 ? -9 : 9
            ctx.showcase(float3(ex, g(ex, lot.center.y - 6) + 3.2, lot.center.y - 6), looking: float3(lot.center.x, g(lot.center.x, lot.center.y) + 0.8, lot.center.y), "Food-truck lot")
        }
        if let lot = lots.first, lot.x0 > 0 {
            ctx.showcase(float3(lot.x0 - 6, g(lot.x0 - 6, lot.z1 + 6) + 7, lot.z1 + 6), looking: float3(lot.center.x, g(lot.center.x, lot.z0 + 6) + 0.5, lot.z0 + 6), "Motel courtyard")
        }
        if let s = shops.first(where: { $0.west && ($0.front == .boutique || $0.front == .cafe) && abs($0.zc - 1100) < 150 }) {
            let z = s.zc
            ctx.showcase(float3(-17.5, g(-17.5, z + 14) + 1.7, z + 14), looking: float3(-23, g(-23, z) + 1.6, z - 1), "Shopfront")
            if let r = DecorRoof(record: s.rec) {
                let b = r.area.bounds
                ctx.showcase(float3(b.x1 - 1, r.y + 1.7, b.z0 + 1), looking: float3(b.x0 + 2, r.y + 1, b.z1 - 1), "Rooftop")
            }
        }
    }
}
