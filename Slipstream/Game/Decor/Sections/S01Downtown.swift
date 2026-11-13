import Foundation
import simd

/// Section 1: Downtown. Downtown's towers and office blocks between the river and the Capitol.
/// Decorated with the kits in `Decor/Kits/` (catalog: `Docs/decor/`). See `Docs/decor/SECTIONS.md` for the rules.
struct S01Downtown: DecorSectionPlan {
    let name = "Downtown"

    func decorate(_ ctx: DecorContext) {
        let d = DowntownDecor(ctx)
        d.buildings()
        d.outdoors()
    }
}

/// What goes in a room.
private enum Fill: Hashable {
    case legacy
    // offices and lobbies
    case reception, civicLobby, openOffice, cubicle, meeting, breakroom
    // homes
    case home, lounge, studio, bedroom
    // food, drink and shops
    case bar, venue, club, pool, taproom, loungeBar, restaurant, kitchen, backroom, general, boutique, gift, market
    // civic
    case waiting, chamber, library, stockroom
    // parking
    case garage
}


private final class DowntownDecor {
    let ctx: DecorContext

    /// Interior kinds already given a showcase, and where to look at the beer gardens from.
    var shown = Set<Fill>()
    var gardenView: (Float, Float, Float)?

    init(_ ctx: DecorContext) { self.ctx = ctx }

    // MARK: helpers

    /// How close to the middle of the fighting a building is, 0...1.
    func heat(_ r: BuildingRecord) -> Float {
        let c = r.center
        return max(0, min(1, 1 - length(c - float2(-20, -90)) / 330))
    }

    func isBar(_ r: BuildingRecord) -> Bool { r.purpose == .shop && r.center.y < -150 && r.center.y > -300 && r.center.x > 0 }

    /// Which way is out from a building's door (quarter turn for a placer standing at the door facing the street).
    func outward(_ r: BuildingRecord, _ d: float3) -> Int {
        let f = r.footprint
        if abs(d.z - f.z1) < 0.6 { return 0 }
        if abs(d.z - f.z0) < 0.6 { return 2 }
        if abs(d.x - f.x1) < 0.6 { return 3 }
        return 1
    }

    func hasDoor(_ r: BuildingRecord, _ room: DecorRoom) -> Bool {
        let b = room.bounds.inset(-1.3)
        return r.doors.contains { b.contains($0.x, $0.z) }
    }

    /// The old plain blocks of one floor (one half of it when `part` is given), for rooms left bare.
    func legacy(_ r: BuildingRecord, floor fi: Int, part: Int?) {
        guard fi < r.floors.count else { return }
        let f = r.floors[fi]
        let flags = CityBox.solid | CityBox.detail | CityBox.interior
        for l in f.legacy {
            if let part = part, let d = f.divider {
                let side = l.rect.center.y < d.b ? 0 : 1
                if side != part { continue }
            }
            let w = r.worldRect(l.rect)
            ctx.b.box(w.x0, w.x1, w.z0, w.z1, f.y, f.y + l.height, l.metal ? .metal : .wood, tint: l.metal ? CityTint.lightConcrete : 0, flags: flags)
        }
    }

    func apply(_ fill: Fill, _ room: DecorRoom, _ r: BuildingRecord, floor fi: Int, part: Int) {
        build(fill, room, r, floor: fi, part: part)
        noteShow(fill, room, r, floor: fi)
    }

    /// Interiors worth a picture: the first good example of each kind.
    func noteShow(_ fill: Fill, _ room: DecorRoom, _ r: BuildingRecord, floor fi: Int) {
        let wanted: [Fill: String] = [.chamber: "council chamber", .library: "library", .market: "grocery", .reception: "office lobby", .civicLobby: "tower lobby", .cubicle: "cubicle floor", .openOffice: "open office",
                                      .club: "dance club", .bar: "Sixth Street bar", .venue: "music venue", .restaurant: "restaurant", .studio: "condo",
                                      .pool: "pool hall", .taproom: "taproom", .lounge: "residents lounge"]
        guard let label = wanted[fill], !shown.contains(fill), shown.count < 11 else { return }
        let hot = heat(r) > 0.3 || isBar(r) || Self.landmarks[r.id] != nil
        guard hot, fi <= 1 else { return }
        shown.insert(fill)
        let rr = room.rect
        let eye = r.world(rr.a0 + 1.2, rr.b0 + 1.2, room.y + 1.6)
        let target = r.world(rr.a1 - 2, rr.b1 - 1.5, room.y + 0.9)
        ctx.showcase(eye, looking: target, label)
    }

    func build(_ fill: Fill, _ room: DecorRoom, _ r: BuildingRecord, floor fi: Int, part: Int) {
        switch fill {
        case .legacy: legacy(r, floor: fi, part: r.floors[fi].divider == nil ? nil : part)
        case .reception: KitOffice.furnishReception(room, ctx)
        case .civicLobby: KitCivic.furnishLobby(room, ctx)
        case .openOffice: KitOffice.furnishOpenOffice(room, ctx)
        case .cubicle: KitOffice.furnishCubicleFarm(room, ctx)
        case .meeting: KitOffice.furnishMeetingRoom(room, ctx)
        case .breakroom: KitOffice.furnishBreakroom(room, ctx)
        case .home: KitHome.furnishHome(room, ctx, lean: true)
        case .lounge: KitHome.furnishLounge(room, ctx, lean: true)
        case .studio: KitHome.furnishStudioFlat(room, ctx, lean: true)
        case .bedroom: KitHome.furnishBedroom(room, ctx, lean: true)
        case .bar: KitNightlife.furnishBar(room, ctx)
        case .venue: KitNightlife.furnishMusicVenue(room, ctx)
        case .club: KitNightlife.furnishDanceClub(room, ctx)
        case .pool: KitNightlife.furnishPoolHall(room, ctx)
        case .taproom: KitNightlife.furnishTaproom(room, ctx)
        case .loungeBar: KitNightlife.furnishLounge(room, ctx)
        case .restaurant: KitKitchen.furnishRestaurant(room, ctx)
        case .kitchen: KitKitchen.furnishRestaurantKitchen(room, ctx)
        case .backroom: KitNightlife.furnishBackroom(room, ctx)
        case .general: _ = KitShop.furnishGeneralStore(room, ctx)
        case .boutique: _ = KitShop.furnishBoutique(room, ctx)
        case .gift: _ = KitShop.furnishGiftShop(room, ctx)
        case .market: _ = KitShop.furnishMarket(room, ctx)
        case .waiting: KitCivic.furnishWaitingRoom(room, ctx)
        case .chamber: KitCivic.furnishChamber(room, ctx)
        case .library: KitCivic.furnishLibrary(room, ctx)
        case .stockroom: KitIndustrial.furnishStockroom(room, ctx)
        case .garage: _ = KitVehicles.garage(room, ctx, fleet: .everyday, fill: 0.4)
        }
    }

    func pick<T>(_ a: [T]) -> T { a[ctx.rng.int(a.count)] }
    func chance(_ p: Float) -> Bool { ctx.rng.chance(p) }

    // MARK: buildings

    func buildings() {
        let list = ctx.buildings.sorted { $0.id < $1.id }
        var barIndex = 0
        for r in list {
            if let lm = Self.landmarks[r.id] { landmark(r, lm); r.furnished = true; continue }
            switch r.purpose {
            case .office, .apartment: tower(r)
            case .shop:
                if isBar(r) { bar(r, index: barIndex); barIndex += 1 } else { shop(r) }
            case .house: house(r)
            case .warehouse, .civic: tower(r)
            }
            r.furnished = true
        }
    }

    enum Landmark { case cityHall, library, wholeFoods, garage }
    static let landmarks: [Int: Landmark] = [141: .cityHall, 36: .library, 19: .wholeFoods, 144: .garage, 104: .garage]

    /// The few buildings with a character of their own: City Hall by Congress, the library, a flagship grocer on Lamar.
    func landmark(_ r: BuildingRecord, _ lm: Landmark) {
        for fi in r.floors.indices {
            let rooms = r.rooms(r.floors[fi])
            for part in rooms.indices {
                guard let room = r.room(floor: fi, part: part) else { continue }
                let door = hasDoor(r, room)
                var fill = Fill.legacy
                switch lm {
                case .cityHall:
                    if fi == 0 { fill = door ? .civicLobby : .waiting }
                    else if fi == 1 { fill = door ? .chamber : .openOffice }
                    else { fill = chance(0.6) ? pick([.meeting, .openOffice]) : .legacy }
                case .library:
                    if fi == 0 { fill = .library }
                    else if fi == 1 { fill = door ? .library : .lounge }
                    else { fill = chance(0.5) ? .meeting : .legacy }
                case .garage:
                    fill = .garage
                case .wholeFoods:
                    if fi == 0 { fill = door ? .market : .stockroom }
                    else if fi == 1 { fill = door ? .breakroom : .openOffice }
                    else { fill = chance(0.3) ? .cubicle : .legacy }
                }
                apply(fill, room, r, floor: fi, part: part)
            }
        }
        if lm != .garage { KitRooftop.dressFacade(r, ctx, amount: 0.8) }
        if lm == .wholeFoods, let d = r.doors.first {
            let turn = outward(r, d)
            _ = KitShop.arrangeStorefront(ctx.outdoors(d.x, d.z, turn: turn), width: 8, style: 0, brand: 2)
        }
        if lm == .garage {
            if r.hasFlatRoofAccess, let roof = DecorRoof(record: r) {
                _ = KitVehicles.roofParking(roof, ctx, fill: 0.5)
                KitRooftop.roofCover(roof, ctx, amount: 0.3)
            }
            return
        }
        roof(r, heat: lm == .cityHall ? 0.7 : 0.4)
    }

    /// Every floor of an office or apartment block: lobby on the ground, then more or less furnished floors by how close
    /// to the fighting the block stands.
    func tower(_ r: BuildingRecord) {
        let h = heat(r)
        let office = r.purpose == .office
        for fi in r.floors.indices {
            let rooms = r.rooms(r.floors[fi])
            for part in rooms.indices {
                guard let room = r.room(floor: fi, part: part) else { continue }
                var fill = Fill.legacy
                if fi == 0 {
                    if hasDoor(r, room) {
                        fill = chance(0.35 + 1.2 * h) ? ((r.spec.floors >= 5 && h > 0.35 && chance(0.4)) ? .civicLobby : .reception) : .legacy
                    } else {
                        let p = (0.04 + 1.0 * pow(h, 1.3)) * 0.85
                        if chance(p) {
                            fill = office ? pick([.cubicle, .openOffice, .meeting, .breakroom, .restaurant, .cubicle])
                                          : pick([.lounge, .home, .restaurant, .lounge])
                        }
                    }
                } else {
                    let floorFactor: Float = fi == 1 ? 0.8 : (fi == 2 ? 0.55 : 0.35)
                    let p = (0.9 * pow(h, 1.6)) * floorFactor * 0.85
                    if chance(p) {
                        fill = office ? pick([.openOffice, .cubicle, .meeting, .cubicle, .breakroom, .reception])
                                      : pick([.home, .studio, .bedroom, .home, .lounge])
                    }
                }
                apply(fill, room, r, floor: fi, part: part)
            }
        }
        facade(r, heat: h)
        roof(r, heat: h)
    }

    func facade(_ r: BuildingRecord, heat h: Float) {
        if h > 0.25 { KitRooftop.dressFacade(r, ctx, amount: 0.5 + 0.5 * h) }
    }

    func roof(_ r: BuildingRecord, heat h: Float, flavor: KitRooftop.RoofFlavor = .auto) {
        guard r.hasFlatRoofAccess, let roof = DecorRoof(record: r) else { return }
        KitRooftop.dressRoof(roof, ctx, flavor: flavor, amount: (0.5 + 0.7 * h) * 0.6)
    }

    /// A Sixth Street bar block: a bar or venue in front, the back of house behind, lounges and rooms upstairs.
    func bar(_ r: BuildingRecord, index: Int) {
        let front: [Fill] = [.bar, .venue, .club, .pool, .taproom, .loungeBar, .restaurant, .bar, .venue, .taproom, .pool, .club, .bar]
        let kind = front[index % front.count]
        for fi in r.floors.indices {
            let rooms = r.rooms(r.floors[fi])
            for part in rooms.indices {
                guard let room = r.room(floor: fi, part: part) else { continue }
                let door = hasDoor(r, room)
                var fill = Fill.legacy
                if fi == 0 {
                    fill = door ? kind : (kind == .restaurant ? .kitchen : .backroom)
                } else if fi == 1 {
                    fill = door ? pick([.loungeBar, .bar, .club, .venue]) : pick([.backroom, .loungeBar, .legacy])
                } else {
                    fill = chance(0.35) ? pick([.bedroom, .loungeBar]) : .legacy
                }
                apply(fill, room, r, floor: fi, part: part)
            }
        }
        roof(r, heat: 0.8, flavor: index % 3 == 2 ? .billboard : .lounge)
    }

    func shop(_ r: BuildingRecord) {
        let kinds: [Fill] = [.general, .boutique, .gift, .market]
        let k = kinds[(r.id) % kinds.count]
        for fi in r.floors.indices {
            let rooms = r.rooms(r.floors[fi])
            for part in rooms.indices {
                guard let room = r.room(floor: fi, part: part) else { continue }
                let fill: Fill = fi == 0 ? (hasDoor(r, room) ? k : .backroom) : (chance(0.5) ? .home : .legacy)
                apply(fill, room, r, floor: fi, part: part)
            }
        }
        if let d = r.doors.first {
            let turn = outward(r, d)
            _ = KitShop.arrangeStorefront(ctx.outdoors(d.x, d.z, turn: turn), width: 6, style: r.id % 3, brand: r.id % 6)
        }
        KitRooftop.dressFacade(r, ctx, amount: 0.7)
        roof(r, heat: 0.3)
    }

    func house(_ r: BuildingRecord) {
        for fi in r.floors.indices {
            let rooms = r.rooms(r.floors[fi])
            for part in rooms.indices {
                guard let room = r.room(floor: fi, part: part) else { continue }
                apply(.home, room, r, floor: fi, part: part)
            }
        }
        _ = KitYard.dressHouseYard(ctx, house: r, density: 0.5)
    }
}

// MARK: - outdoors

private extension DowntownDecor {
    static let gx = AustinGenerator.gridX
    static let gz = Array(AustinGenerator.gridZ.prefix(9))

    func faceHeat(_ p: float2) -> Float { max(0, 1 - length(p - float2(-20, -90)) / 430) }

    func withRoad(_ f: () -> Void) {
        let was = ctx.space.allowRoad
        ctx.space.allowRoad = true
        f()
        ctx.space.allowRoad = was
    }

    /// One piece on any free ground, roads included.
    @discardableResult
    func put(_ x: Float, _ z: Float, turn: Int, _ build: (Placer) -> Bool) -> Bool {
        var ok = false
        withRoad { ok = build(ctx.outdoors(x, z, turn: turn)) }
        return ok
    }

    /// The downtown grid's blocks (as the map built them) and the quarters of each.
    func gridBlocks() -> [WRect] {
        var out: [WRect] = []
        let xs = Self.gx + [(527.5, 25)]
        let zs = Array(AustinGenerator.gridZ.prefix(11))
        for i in 0..<(xs.count - 1) {
            for j in 0..<(zs.count - 1) {
                let x0 = xs[i].0 + xs[i].1 * 0.5 + 3, x1 = xs[i + 1].0 - xs[i + 1].1 * 0.5 - 3
                let z1 = zs[j].0 - zs[j].1 * 0.5 - 3, z0 = zs[j + 1].0 + zs[j + 1].1 * 0.5 + 3
                out.append(WRect(x0, x1, z0, z1))
            }
        }
        return out
    }

    /// Whether most of a rectangle is open ground (the map puts a loot spot and a few cars on its lots).
    func mostlyFree(_ r: WRect) -> Bool {
        var free = 0, n = 0
        var z = r.z0 + 2
        while z < r.z1 - 1 {
            var x = r.x0 + 2
            while x < r.x1 - 1 {
                n += 1
                if ctx.space.at(x, z) == 0 { free += 1 }
                x += 4
            }
            z += 4
        }
        return n > 0 && free * 10 >= n * 7
    }

    func quarters(_ blk: WRect) -> [WRect] {
        let mx = (blk.x0 + blk.x1) * 0.5, mz = (blk.z0 + blk.z1) * 0.5
        return [WRect(blk.x0, mx - 1.5, blk.z0, mz - 1.5), WRect(mx + 1.5, blk.x1, blk.z0, mz - 1.5),
                WRect(blk.x0, mx - 1.5, mz + 1.5, blk.z1), WRect(mx + 1.5, blk.x1, mz + 1.5, blk.z1)]
    }

    func outdoors() {
        republicSquare()
        lotsAndPlazas()
        sixthStreet()
        congress()
        corners()
        sidewalks()
        streetCars()
        alleys()
        loot()
        showcases()
    }

    // MARK: Republic Square

    func republicSquare() {
        let c = float2(-212, -2)
        KitPark.fountainGarden(ctx, at: c, radius: 10)
        KitPark.concertLawn(ctx, at: float2(-212, -30), width: 12, turn: 0)
        KitPark.foodTruckPatio(ctx, at: float2(-212, 27), turn: 2, tables: 5, bay: true, truck: { KitVehicles.foodTruck($0, color: 3, serviceSide: 1) })
        KitPark.picnicGrove(ctx, at: float2(-236, 14), radius: 6)
        KitPark.picnicGrove(ctx, at: float2(-188, 14), radius: 6)
        put(-238, -26, turn: 0) { KitStreet.moonlightTower($0) }
    }

    // MARK: lots, plazas, construction

    func lotsAndPlazas() {
        var lots: [(WRect, Float)] = []
        var plazas: [(WRect, Float)] = []
        var gardens: [(WRect, Int)] = []   // lots behind the bars, and which way the bars are
        for blk in gridBlocks() {
            let cx = (blk.x0 + blk.x1) * 0.5, cz = (blk.z0 + blk.z1) * 0.5
            let sixth = (abs(cz - (-172)) < 40 || abs(cz - (-258)) < 40) && cx > 0 && cx < 430
            if abs(cx - (-212)) < 40 && abs(cz - (-2)) < 40 { continue }
            if sixth {
                // Parking behind the bars.
                let facingNorth = blk.z1 < -215
                let rest = facingNorth ? WRect(blk.x0, blk.x1, blk.z0, blk.z1 - 27) : WRect(blk.x0, blk.x1, blk.z0 + 27, blk.z1)
                if ctx.inSection(rest.center.x, rest.center.y), rest.z1 - rest.z0 > 10, ctx.space.cover(rest.center.x, rest.center.y) == .parking {
                    gardens.append((rest, facingNorth ? 2 : 0))
                }
                continue
            }
            for q in quarters(blk) {
                let c = q.center
                guard ctx.inSection(c.x, c.y), mostlyFree(q) else { continue }
                switch ctx.space.cover(c.x, c.y) {
                case .parking: lots.append((q, faceHeat(c)))
                case .plaza: plazas.append((q, faceHeat(c)))
                default: break
                }
            }
        }
        lots.sort { $0.1 > $1.1 }
        plazas.sort { $0.1 > $1.1 }
        var siteDone = false
        for (i, (r, h)) in lots.enumerated() {
            let c = r.center
            let inner = r.inset(2)
            if !siteDone && h > 0.3 && (r.x1 - r.x0) > 24 && (r.z1 - r.z0) > 24 {
                siteDone = true
                KitCover.constructionSite(ctx, rect: inner, fenced: true)
                continue
            }
            switch i % 3 {
            case 0:
                KitVehicles.parkingLot(ctx, area: inner, fill: 0.35, maxVehicles: 14)
                if h > 0.15 { KitCover.cluster(ctx, at: c, radius: 6, density: 0.5, style: .urban) }
            case 1:
                KitCover.cluster(ctx, at: c, radius: min(11, (r.x1 - r.x0) / 2 - 3), density: 0.9, style: .urban)
                KitVehicles.carCluster(ctx, at: c, radius: 9, count: 3)
            default:
                KitVehicles.parkingLot(ctx, area: inner, fill: 0.25, maxVehicles: 10)
                KitStreet.cluster(ctx, at: c, radius: 8, theme: [0, 1, 4][i % 3])
            }
        }
        // Behind the bars: a beer garden against the back walls, a few cars and cover on the rest.
        for (r, turn) in gardens {
            if gardenView == nil { gardenView = (r.center.x, turn == 2 ? r.z0 + 3 : r.z1 - 3, turn == 2 ? r.z1 : r.z0) }
            let w = r.x1 - r.x0
            let backZ = turn == 2 ? r.z1 - 1.5 : r.z0 + 1.5
            KitNightlife.furnishBeerGarden(ctx, x: r.center.x, z: backZ, turn: turn, width: min(w - 8, 26), depth: 11)
            let far = turn == 2 ? WRect(r.x0 + 2, r.x1 - 2, r.z0 + 2, r.z1 - 14) : WRect(r.x0 + 2, r.x1 - 2, r.z0 + 14, r.z1 - 2)
            KitVehicles.parkingLot(ctx, area: far, fill: 0.4, maxVehicles: 8)
            KitCover.cluster(ctx, at: far.center, radius: 6, density: 0.5, style: .urban)
        }
        for (i, (r, _)) in plazas.enumerated() {
            if i == 0 { put(r.center.x, r.center.y, turn: 0) { KitStreet.moonlightTower($0) } }
            KitStreet.plaza(ctx, rect: r.inset(1))
            KitCover.cluster(ctx, at: r.center, radius: 8, density: 0.5, style: .urban)
        }
    }

    // MARK: Sixth Street

    func sixthStreet() {
        let bars = ctx.buildings.filter { isBar($0) }
        for r in bars {
            guard let d = r.doors.first else { continue }
            let turn = outward(r, d)
            KitNightlife.furnishDoorQueue(ctx, x: d.x, z: d.z, turn: turn, length: 5)
            KitRooftop.dressFacade(r, ctx, amount: 1)
        }
        // Terraces along both sides.
        KitStreet.cafeTerrace(ctx, from: float2(20, -225.5), to: float2(205, -225.5), rows: 1)
        KitStreet.cafeTerrace(ctx, from: float2(20, -204.5), to: float2(205, -204.5), rows: 1)
        // Closed to cars: food trucks and carts along the kerbs, a clear lane down the middle.
        withRoad {
            KitVehicles.foodTruckRow(ctx, from: float2(30, -221.2), to: float2(200, -221.2), serviceSide: -1)
            KitVehicles.foodTruckRow(ctx, from: float2(110, -208.8), to: float2(200, -208.8), serviceSide: 1)
        }
        var x: Float = 44
        while x < 200 {
            put(x, -215 + (Int(x) % 2 == 0 ? 3.2 : -3.2), turn: Int(x) % 2 == 0 ? 0 : 2) { KitStreet.foodCart($0) }
            put(x + 17, -215, turn: 0) { KitStreet.bikeShare($0, docks: 4) }
            x += 34
        }
    }

    // MARK: Congress Avenue

    func congress() {
        // Bus stops.
        for z: Float in [-120, 100, -330] { KitStreet.busStop(ctx, at: float2(17, z), toward: float2(-1, 0)) }
        for z: Float in [-20, -250] { KitStreet.busStop(ctx, at: float2(-17, z), toward: float2(1, 0)) }
        // A police line across the avenue toward the Capitol.
        withRoad { KitVehicles.policeBlockade(ctx, from: float2(-15, -372), to: float2(15, -372)) }
    }

    // MARK: corners

    func corners() {
        let gx = Self.gx, gz = Self.gz
        for sx in gx where sx.0 > -610 && sx.0 < 400 {
            for sz in gz where sz.0 < 200 && sz.0 > -400 {
                let a = sx.0, b = sz.0
                let hot = faceHeat(float2(a, b)) > 0.62 || a == 0 || b == -215
                guard hot else { continue }
                let ox = sx.1 / 2 + 1.6, oz = sz.1 / 2 + 1.6
                for (sxn, szn) in [(1, 1), (1, -1), (-1, 1), (-1, -1)] as [(Float, Float)] {
                    KitStreet.streetCorner(ctx, at: float2(a + sxn * ox, b + szn * oz), toward: float2(-sxn, -szn))
                }
            }
        }
    }

    // MARK: sidewalks

    func sidewalks() {
        let gx = Self.gx, gz = Self.gz
        let base: Float = 0.8
        func dress(_ a: float2, _ b: float2, boost: Float, density: Float? = nil) {
            let mid = (a + b) * 0.5
            guard ctx.inSection(mid.x, mid.y) else { return }
            if let d = density { KitStreet.dressSidewalk(ctx, from: a, to: b, density: d); return }
            let fh = faceHeat(mid)
            if fh < 0.06 { return }
            KitStreet.dressSidewalk(ctx, from: a, to: b, density: base * boost * (0.3 + 1.2 * fh))
        }
        // South Congress at the river's far bank.
        dress(float2(17, 485), float2(17, 565), boost: 1, density: 0.5)
        dress(float2(-17, 485), float2(-17, 565), boost: 1, density: 0.5)
        // North-south streets.
        for sx in gx where sx.0 > -610 && sx.0 < 400 {
            let a = sx.0, w = sx.1
            let sw: Float = a == 0 ? 4 : 3
            let off = w / 2 + sw / 2
            let boost: Float = a == 0 ? 1.6 : (a == -255 ? 1.2 : 1)
            for j in 0..<(gz.count - 1) {
                let zs = gz[j + 1].0 + gz[j + 1].1 / 2 + 4, ze = gz[j].0 - gz[j].1 / 2 - 4
                guard ze - zs > 8 else { continue }
                dress(float2(a + off, zs), float2(a + off, ze), boost: boost)
                dress(float2(a - off, zs), float2(a - off, ze), boost: boost)
            }
        }
        // East-west streets.
        for sz in gz where sz.0 < 200 && sz.0 > -400 {
            let b = sz.0, w = sz.1
            let off = w / 2 + 1.5
            let boost: Float = b == -215 ? 1.6 : 1
            for i in 0..<(gx.count - 1) where gx[i].0 > -610 && gx[i].0 < 400 {
                let xs = gx[i].0 + gx[i].1 / 2 + 4, xe = gx[i + 1].0 - gx[i + 1].1 / 2 - 4
                guard xe - xs > 8 else { continue }
                dress(float2(xs, b + off), float2(xe, b + off), boost: boost)
                dress(float2(xs, b - off), float2(xe, b - off), boost: boost)
            }
        }
    }

    // MARK: cars in the streets

    func streetCars() {
        let gx = Self.gx, gz = Self.gz
        let dens: Float = 0.4
        withRoad {
            // Kerb parking along the east-west streets near the middle.
            for sz in gz where sz.0 < 100 && sz.0 > -390 && sz.0 != -215 {
                let b = sz.0, w = sz.1
                for i in 0..<(gx.count - 1) where gx[i].0 > -610 && gx[i].0 < 400 {
                    let xs = gx[i].0 + gx[i].1 / 2 + 3, xe = gx[i + 1].0 - gx[i + 1].1 / 2 - 3
                    let mid = float2((xs + xe) / 2, b)
                    guard ctx.inSection(mid.x, mid.y) else { continue }
                    let fh = faceHeat(mid)
                    if fh < 0.3 { continue }
                    let side: Float = (i + Int(abs(b))) % 2 == 0 ? 1 : -1
                    KitVehicles.curbParking(ctx, from: float2(xs, b + side * (w / 2 - 1.4)), to: float2(xe, b + side * (w / 2 - 1.4)), density: dens * fh * 1.6)
                }
            }
            // Stalled traffic at the crossings nearest the middle.
            for sx in gx where sx.0 > -610 && sx.0 < 400 {
                for sz in gz where sz.0 < 130 && sz.0 > -400 {
                    let c = float2(sx.0, sz.0)
                    guard ctx.inSection(c.x, c.y) else { continue }
                    let fh = faceHeat(c)
                    let want = (fh * 1.25 - 0.18) + (sx.0 == 0 ? 0.25 : 0) + (sz.0 == -215 ? 0.1 : 0)
                    guard ctx.rng.chance(want) else { continue }
                    KitVehicles.carCluster(ctx, at: c, radius: sx.0 == 0 ? 8 : 6.5, count: 3 + ctx.rng.int(3))
                }
            }
        }
    }

    // MARK: alleys

    func alleys() {
        for blk in gridBlocks() {
            let c = float2((blk.x0 + blk.x1) / 2, (blk.z0 + blk.z1) / 2)
            guard ctx.inSection(c.x, c.y), faceHeat(c) > 0.3 else { continue }
            KitCover.dressAlley(ctx, from: float2(c.x, blk.z0 + 2), to: float2(c.x, blk.z1 - 2), width: 5, density: 0.25)
        }
    }

    // MARK: loot

    func loot() {
        var r = SplitMix(0x51_0A)
        var n = 0
        var tries = 0
        while n < ctx.lootBudget && tries < 4000 {
            tries += 1
            let x = r.range(-560, 330), z = r.range(-400, 190)
            guard ctx.inSection(x, z) else { continue }
            let fh = faceHeat(float2(x, z))
            if r.float() > fh * 1.3 { continue }
            let cell = ctx.space.at(x, z)
            let cover = ctx.space.cover(x, z)
            guard cell == 0 || (cell == 1 && cover == .sidewalk), cover == .plaza || cover == .parking || cover == .sidewalk || cover == .grass else { continue }
            // Keep clear of anything solid right there.
            guard ctx.space.at(x + 0.8, z) != 2, ctx.space.at(x - 0.8, z) != 2, ctx.space.at(x, z + 0.8) != 2, ctx.space.at(x, z - 0.8) != 2 else { continue }
            ctx.outdoors(x, z, turn: 0).loot(0, 0, tier: fh > 0.5 ? 2 : 1)
            n += 1
        }
    }
}

private extension DowntownDecor {
    func look(_ x0: Float, _ z0: Float, _ x1: Float, _ z1: Float, _ label: String, eyeHeight: Float = 1.7, targetHeight: Float = 1.2) {
        ctx.showcase(float3(x0, ctx.ground(x0, z0) + eyeHeight, z0), looking: float3(x1, ctx.ground(x1, z1) + targetHeight, z1), label)
    }

    func showcases() {
        look(-6, -170, 0, -300, "Congress Avenue north")
        look(-8, 100, 0, -10, "Congress Avenue south")
        look(30, -215, 170, -215, "Sixth Street east")
        look(-60, -215, 30, -215, "Sixth and Congress")
        look(-240, 24, -212, -2, "Republic Square")
        look(-130, -100, -60, -50, "downtown crossing")
        look(0, 495, 0, 560, "South Congress shops")
        look(-630, -35, -672, -71, "Clarksville bungalows")
        // Behind the bars, and an alley.
        if let g = gardenView { look(g.0, g.1, g.0, g.2, "beer garden", eyeHeight: 3.5, targetHeight: 0.5) }
        if let blk = gridBlocks().filter({ ctx.inSection($0.center.x, $0.center.y) }).max(by: { faceHeat($0.center) < faceHeat($1.center) }) {
            look(blk.center.x, blk.z0 + 5, blk.center.x, blk.z1 - 5, "alley behind the towers")
        }
        // A roof.
        if let r = ctx.buildings.filter({ $0.hasFlatRoofAccess }).min(by: { length($0.center - float2(-30, -60)) < length($1.center - float2(-30, -60)) }) {
            let c = r.center
            ctx.showcase(float3(c.x - 9, r.roofY + 1.7, c.y - 9), looking: float3(c.x + 4, r.roofY + 0.8, c.y + 4), "hot rooftop")
        }
    }
}
