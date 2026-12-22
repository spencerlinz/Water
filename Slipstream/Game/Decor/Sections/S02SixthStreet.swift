import Foundation
import simd

/// Section 2: Sixth Street. Sixth Street's bars and music venues, Rainey's north end and the I-35 decks.
/// Decorated with the kits in `Decor/Kits/` (catalog: `Docs/decor/`). See `Docs/decor/SECTIONS.md` for the rules.
struct S02SixthStreet: DecorSectionPlan {
    let name = "Sixth Street"

    func decorate(_ ctx: DecorContext) {
        S02Plan(ctx).run()
    }
}

// MARK: - the plan

private enum Venue: Int {
    case live, club, pool, taproom, dive, lounge, restaurant, vintage, records
}

private final class S02Plan {
    let ctx: DecorContext

    // Sixth Street runs along z = -215; the three Rainey-ish anchors for how hot a spot is.
    let sixth = float2(300, -215)
    let i35 = float2(520, -380)
    let rainey = float2(400, 210)

    var shops: [BuildingRecord] = []
    var houses: [BuildingRecord] = []
    var offices: [BuildingRecord] = []
    var flats: [BuildingRecord] = []
    var warehouses: [BuildingRecord] = []

    init(_ ctx: DecorContext) { self.ctx = ctx }

    // MARK: bookkeeping

    func heat(_ r: BuildingRecord) -> Float {
        let c = r.center
        let a = 1 - length(c - sixth) / 300
        let b = 1 - length(c - i35) / 220
        let d = 1 - length(c - rainey) / 200
        return max(a, max(b, d))
    }

    /// The plain blocks a floor had, for floors left unfurnished.
    func plainFloor(_ r: BuildingRecord, _ i: Int) {
        guard i < r.floors.count else { return }
        let flags = CityBox.solid | CityBox.detail | CityBox.interior
        let f = r.floors[i]
        for l in f.legacy {
            let w = r.worldRect(l.rect)
            ctx.b.box(w.x0, w.x1, w.z0, w.z1, f.y, f.y + l.height, l.metal ? .metal : .wood, tint: l.metal ? CityTint.lightConcrete : 0, flags: flags)
        }
    }

    /// The rooms of a floor, the one nearest the street door first.
    func rooms(_ r: BuildingRecord, _ f: Int) -> [DecorRoom] {
        guard f < r.floors.count else { return [] }
        var out: [DecorRoom] = []
        for k in 0..<r.rooms(r.floors[f]).count {
            if let room = r.room(floor: f, part: k) { out.append(room) }
        }
        if let d = r.doors.first, out.count == 2 {
            let p = float2(d.x, d.z)
            if length(out[1].bounds.center - p) < length(out[0].bounds.center - p) { out.reverse() }
        }
        return out
    }

    /// Where a door is on its wall (the wall face) and which way it faces out.
    func doorSpots(_ r: BuildingRecord) -> [(p: float2, turn: Int)] {
        let s = r.spec
        return r.doors.map { d in
            let dz1 = abs(d.z - s.z1), dz0 = abs(d.z - s.z0), dx0 = abs(d.x - s.x0), dx1 = abs(d.x - s.x1)
            let m = min(min(dz1, dz0), min(dx0, dx1))
            if m == dz1 { return (float2(d.x, s.z1), 0) }
            if m == dz0 { return (float2(d.x, s.z0), 2) }
            if m == dx0 { return (float2(s.x0, d.z), 1) }
            return (float2(s.x1, d.z), 3)
        }
    }

    static func fwd(_ t: Int) -> float2 { [float2(0, 1), float2(-1, 0), float2(0, -1), float2(1, 0)][((t % 4) + 4) % 4] }
    static func rgt(_ t: Int) -> float2 { [float2(1, 0), float2(0, 1), float2(-1, 0), float2(0, -1)][((t % 4) + 4) % 4] }

    /// Keeps the ground in front of a door free of everything the outdoor arrangements build.
    func claimDoors(_ r: BuildingRecord, reach: Float = 3.4, half: Float = 2.4) {
        for (p, t) in doorSpots(r) {
            let a = p - S02Plan.rgt(t) * half
            let c = p + S02Plan.rgt(t) * half + S02Plan.fwd(t) * reach
            ctx.space.claim(WRect(a.x, c.x, a.y, c.y), y: 0)
        }
    }

    // MARK: run

    func run() {
        for r in ctx.buildings {
            switch r.purpose {
            case .shop: shops.append(r)
            case .house: houses.append(r)
            case .office, .civic: offices.append(r)
            case .apartment: flats.append(r)
            case .warehouse: warehouses.append(r)
            }
        }
        shops.sort { ($0.center.x, $0.center.y) < ($1.center.x, $1.center.y) }
        houses.sort { ($0.center.y, $0.center.x) < ($1.center.y, $1.center.x) }
        offices.sort { ($0.center.x, $0.center.y) < ($1.center.x, $1.center.y) }
        flats.sort { ($0.center.x, $0.center.y) < ($1.center.x, $1.center.y) }
        warehouses.sort { ($0.center.x, $0.center.y) < ($1.center.x, $1.center.y) }

        // Outdoors that must come before anything small: the decks, the corridor under them, the warehouse yards.
        decks()
        underDeck()
        warehouseYards()

        // Awnings, signs, queues and facades go on before the doors are claimed.
        for r in shops { awningAndQueue(r) }
        for r in ctx.buildings where (r.purpose == .office || r.purpose == .apartment) && tier(r) == 2 {
            KitRooftop.dressFacade(r, ctx, amount: 0.5)
        }
        for r in ctx.buildings { claimDoors(r) }

        sixthLots()
        sixthStreet()
        raineyStreet()
        raineyGardens()
        gridStreets()
        midGrid()
        openLots()

        // Interiors and roofs.
        for (i, r) in shops.enumerated() { shop(r, i) }
        for r in houses { raineyBar(r) }
        for (i, r) in offices.enumerated() { office(r, i) }
        for (i, r) in flats.enumerated() { flat(r, i) }
        for (i, r) in warehouses.enumerated() { warehouse(r, i) }

        showcases()
    }

    // MARK: Sixth Street shops

    static let program: [Venue] = [.live, .dive, .club, .pool, .lounge, .taproom, .restaurant, .dive, .live, .vintage, .club, .taproom, .lounge, .records, .pool, .dive, .live]

    func shop(_ r: BuildingRecord, _ i: Int) {
        let v = S02Plan.program[i % S02Plan.program.count]
        let nf = r.floors.count
        for f in 0..<nf {
            let rs = rooms(r, f)
            guard !rs.isEmpty else { continue }
            let front = rs[0]
            let back: DecorRoom? = rs.count > 1 ? rs[1] : nil
            if f == 0 {
                switch v {
                case .live:
                    KitNightlife.furnishMusicVenue(front, ctx)
                    if let b = back { KitNightlife.furnishBackroom(b, ctx) }
                case .club:
                    KitNightlife.furnishDanceClub(front, ctx)
                    if let b = back { KitNightlife.furnishLounge(b, ctx) }
                case .pool:
                    KitNightlife.furnishPoolHall(front, ctx)
                    if let b = back { KitNightlife.furnishBar(b, ctx) }
                case .taproom:
                    KitNightlife.furnishTaproom(front, ctx)
                    if let b = back { KitNightlife.furnishBackroom(b, ctx) }
                case .dive:
                    KitNightlife.furnishBar(front, ctx)
                    if let b = back { KitNightlife.furnishPoolHall(b, ctx) }
                case .lounge:
                    KitNightlife.furnishLounge(front, ctx)
                    if let b = back { KitNightlife.furnishBackroom(b, ctx) }
                case .restaurant:
                    KitKitchen.furnishRestaurant(front, ctx)
                    if let b = back { KitKitchen.furnishRestaurantKitchen(b, ctx) }
                case .vintage:
                    _ = KitShop.furnishBoutique(front, ctx)
                    if let b = back { _ = KitShop.furnishBoutique(b, ctx) }
                case .records:
                    _ = KitShop.furnishGiftShop(front, ctx)
                    if let b = back { _ = KitShop.furnishGiftShop(b, ctx) }
                }
            } else if f == 1 {
                switch (i + f) % 3 {
                case 0: KitNightlife.furnishLounge(front, ctx)
                case 1: KitNightlife.furnishBar(front, ctx)
                default: KitNightlife.furnishTaproom(front, ctx)
                }
                if let b = back { KitNightlife.furnishBackroom(b, ctx) }
            } else {
                KitHome.furnishStudioFlat(front, ctx, lean: true)
                if let b = back { KitHome.furnishBedroom(b, ctx, lean: true) }
            }
        }
        r.furnished = true
        if let roof = DecorRoof(record: r) {
            KitRooftop.dressRoof(roof, ctx, flavor: (v == .vintage || v == .records) ? .billboard : .lounge)
        }
    }

    // MARK: Rainey's bars

    func raineyBar(_ r: BuildingRecord) {
        let rs = rooms(r, 0)
        let k = Int(r.center.y) / 7 % 3
        if let front = rs.first {
            switch k {
            case 0: KitNightlife.furnishBar(front, ctx)
            case 1: KitNightlife.furnishTaproom(front, ctx)
            default: KitNightlife.furnishLounge(front, ctx)
            }
        }
        if rs.count > 1 { KitNightlife.furnishBackroom(rs[1], ctx) }
        r.furnished = true
    }

    /// The patios out back: beer gardens on the lawns behind the old bungalows.
    func raineyGardens() {
        // The west bungalows' lawn belongs to Downtown's ground; the east side is ours.
        KitNightlife.furnishBeerGarden(ctx, x: 452, z: 240, turn: 1, width: 22, depth: 11)
        lootNear(float2(446, 240), tier: 2)
    }

    // MARK: mid-rises

    /// The plain blocks of one room of a floor, for rooms left unfurnished.
    func plainRoom(_ r: BuildingRecord, _ f: Int, _ room: DecorRoom) {
        guard f < r.floors.count else { return }
        let flags = CityBox.solid | CityBox.detail | CityBox.interior
        let fl = r.floors[f]
        for l in fl.legacy {
            let c = l.rect.center
            guard room.rect.contains(c.x, c.y) else { continue }
            let w = r.worldRect(l.rect)
            ctx.b.box(w.x0, w.x1, w.z0, w.z1, fl.y, fl.y + l.height, l.metal ? .metal : .wood, tint: l.metal ? CityTint.lightConcrete : 0, flags: flags)
        }
    }

    func tier(_ r: BuildingRecord) -> Int {
        let h = heat(r)
        return h > 0.45 ? 2 : (h > 0.1 ? 1 : 0)
    }

    func office(_ r: BuildingRecord, _ i: Int) {
        let t = tier(r)
        let rs = rooms(r, 0)
        if !rs.isEmpty {
            if i % 7 == 3 && t > 0 {
                for rm in rs { KitVehicles.garage(rm, ctx) }
            } else {
                KitOffice.furnishReception(rs[0], ctx)
                if rs.count > 1 {
                    if t == 2 { (i % 2 == 0) ? KitOffice.furnishOpenOffice(rs[1], ctx) : KitOffice.furnishMeetingRoom(rs[1], ctx) }
                    else { plainRoom(r, 0, rs[1]) }
                }
            }
        }
        var plainFrom = 1
        if t == 2 && i % 4 == 0 && r.floors.count > 1 {
            let up = rooms(r, 1)
            if let f = up.first {
                KitOffice.furnishOpenOffice(f, ctx)
                if up.count > 1 { plainRoom(r, 1, up[1]) }
                plainFrom = 2
            }
        }
        if plainFrom < r.floors.count { for f in plainFrom..<r.floors.count { plainFloor(r, f) } }
        r.furnished = true
        roof(r, t)
    }

    func flat(_ r: BuildingRecord, _ i: Int) {
        let t = tier(r)
        let rs = rooms(r, 0)
        if !rs.isEmpty {
            if t == 2 && i % 3 == 0 {
                KitKitchen.furnishRestaurant(rs[0], ctx)
                if rs.count > 1 { KitKitchen.furnishRestaurantKitchen(rs[1], ctx) }
            } else if i % 3 == 1 {
                KitNightlife.furnishLounge(rs[0], ctx)
                if rs.count > 1 { if t == 2 { KitNightlife.furnishBackroom(rs[1], ctx) } else { plainRoom(r, 0, rs[1]) } }
            } else {
                KitOffice.furnishReception(rs[0], ctx)
                if rs.count > 1 { plainRoom(r, 0, rs[1]) }
            }
        }
        var plainFrom = 1
        if t == 2 && i % 4 == 1 && r.floors.count > 1 {
            let up = rooms(r, 1)
            if let f = up.first {
                KitHome.furnishHome(f, ctx, lean: true)
                if up.count > 1 { plainRoom(r, 1, up[1]) }
                plainFrom = 2
            }
        }
        if plainFrom < r.floors.count { for f in plainFrom..<r.floors.count { plainFloor(r, f) } }
        r.furnished = true
        roof(r, t)
    }

    func roof(_ r: BuildingRecord, _ t: Int) {
        guard let roof = DecorRoof(record: r) else { return }
        if r.hasFlatRoofAccess && t == 2 {
            KitRooftop.dressRoof(roof, ctx)
        } else {
            KitRooftop.roofCover(roof, ctx, amount: t == 1 ? 0.35 : 0.2)
        }
    }

    // MARK: east of the interstate: warehouses

    func warehouse(_ r: BuildingRecord, _ i: Int) {
        let rs = rooms(r, 0)
        let front = rs.first
        let back: DecorRoom? = rs.count > 1 ? rs[1] : nil
        let live = i % 2 == 0
        if live, let f = front {
            switch i % 6 {
            case 0, 3: KitIndustrial.furnishWarehouse(f, ctx)
            case 1: KitIndustrial.furnishWorkshop(f, ctx)
            case 2: KitIndustrial.furnishLoadingBay(f, ctx)
            case 4: KitIndustrial.furnishGarage(f, ctx)
            default: KitNightlife.furnishTaproom(f, ctx)
            }
        } else if let f = front {
            plainRoom(r, 0, f)
        }
        if let b = back {
            if i % 6 == 3 || i % 6 == 5 { KitNightlife.furnishBackroom(b, ctx) } else { plainRoom(r, 0, b) }
        }
        r.furnished = true
        if let roof = DecorRoof(record: r) {
            if i % 9 == 0 { KitRooftop.dressRoof(roof, ctx) } else if i % 2 == 0 { KitRooftop.roofCover(roof, ctx, amount: 0.3) }
        }
    }

    // MARK: outdoors: Sixth Street

    func awningAndQueue(_ r: BuildingRecord) {
        for (p, t) in doorSpots(r).prefix(1) {
            let g = KitStreet.sidewalkSpot(ctx, p.x, p.y, turn: t)
            KitRooftop.awning(g, width: 4.4, depth: 1.8, height: 2.7, color: Int(r.id) % 7)
            let gb = KitStreet.sidewalkSpot(ctx, p.x, p.y, turn: t).moved(-2.8, 0, y: 2.7)
            KitRooftop.bladeSign(gb, height: 0.9, color: Int(r.id) % 7)
            // A door podium and a rope line along the wall.
            let q = KitStreet.sidewalkSpot(ctx, p.x, p.y, turn: t)
            if KitNightlife.doorPodium(q.moved(2.9, 0.2).grounded()) {
                KitNightlife.velvetRope(q.moved(6.0, 0.9).grounded(), length: 3)
            }
        }
    }

    func sixthLots() {
        // The parking behind the bars: beer gardens, food trucks and cover.
        let blocks: [(Float, Float)] = [(182, 243), (267, 328), (352, 413)]
        for (k, (x0, x1)) in blocks.enumerated() {
            // north side: the lot is z -289 ... -254, the bars' backs face it at z = -253
            let nz0: Float = -289, nz1: Float = -254
            KitNightlife.furnishBeerGarden(ctx, x: (x0 + x1) * 0.5, z: nz1, turn: 2, width: 18, depth: 9)
            KitVehicles.foodTruckRow(ctx, from: float2(x0 + 4, nz0 + 4), to: float2(x1 - 4, nz0 + 4), serviceSide: 1)
            lootNear(float2((x0 + x1) * 0.5, -270), tier: 2)
            KitCover.cluster(ctx, at: float2((x0 + x1) * 0.5 + 8 * Float(k % 2 == 0 ? 1 : -1), (nz0 + nz1) * 0.5), radius: 7, style: .urban)
            // south side
            let sz0: Float = -176, sz1: Float = -141
            KitNightlife.furnishBeerGarden(ctx, x: (x0 + x1) * 0.5, z: sz0, turn: 0, width: 18, depth: 9)
            KitVehicles.foodTruckRow(ctx, from: float2(x0 + 4, sz1 - 4), to: float2(x1 - 4, sz1 - 4), serviceSide: -1)
            lootNear(float2((x0 + x1) * 0.5, -158), tier: 2)
            KitCover.cluster(ctx, at: float2((x0 + x1) * 0.5 - 8 * Float(k % 2 == 0 ? 1 : -1), (sz0 + sz1) * 0.5), radius: 7, style: .urban)
        }
    }

    func sixthStreet() {
        // Sidewalks, both sides.
        KitStreet.dressSidewalk(ctx, from: float2(182, -225.6), to: float2(414, -225.6), density: 1.5)
        KitStreet.dressSidewalk(ctx, from: float2(182, -204.4), to: float2(414, -204.4), density: 1.5)
        // Traffic left in the street: parked along the kerbs and jammed at the crossings.
        festival()
        ctx.space.allowRoad = true
        KitVehicles.curbParking(ctx, from: float2(182, -221.5), to: float2(414, -221.5), density: 0.35)
        KitVehicles.curbParking(ctx, from: float2(182, -208.5), to: float2(414, -208.5), density: 0.35, reverse: true)
        KitVehicles.carCluster(ctx, at: float2(255, -215), radius: 9)
        KitVehicles.carCluster(ctx, at: float2(425, -215), radius: 9)
        ctx.space.allowRoad = false
    }

    /// The street closed for a festival: a stage across Sixth at the middle crossing, barriers, speaker towers and trucks.
    func festival() {
        ctx.space.allowRoad = true
        defer { ctx.space.allowRoad = false }
        let sx: Float = 372
        // The stage faces west, down the street, with a lane left either side.
        let p = ctx.outdoors(sx, -215, turn: 1)
        KitNightlife.stage(p, width: 8, depth: 4, height: 0.9, steps: 0, trussY: 4.2, curtain: false, band: true)
        // Crowd barriers a way out, with gaps, and the PA at the front corners.
        for dz: Float in [-6, 6] {
            KitStreet.crowdBarrier(ctx.outdoors(sx - 16, -215 + dz, turn: 1), length: 2.3)
            KitStreet.crowdBarrier(ctx.outdoors(sx - 16, -215 + dz * 0.5, turn: 1), length: 2.3)
        }
        for dz: Float in [-7.5, 7.5] {
            KitNightlife.speakerStack(ctx.outdoors(sx - 4, -215 + dz, turn: 1), tiers: 2)
        }
        KitNightlife.mixingDesk(ctx.outdoors(sx - 14, -215, turn: 3))
        KitNightlife.merchTable(ctx.outdoors(sx - 10, -208.5, turn: 3))
        lootNear(float2(sx - 18, -215), tier: 3, tries: 10)
        KitVehicles.foodTruckRow(ctx, from: float2(sx - 44, -209), to: float2(sx - 24, -209), serviceSide: -1)
        KitVehicles.foodTruckRow(ctx, from: float2(sx + 12, -221), to: float2(sx + 40, -221), serviceSide: 1)
    }

    // MARK: Rainey

    func raineyStreet() {
        KitStreet.dressSidewalk(ctx, from: float2(406.5, 140), to: float2(406.5, 264), density: 0.7)
        KitStreet.dressSidewalk(ctx, from: float2(393.5, 140), to: float2(393.5, 264), density: 0.7)
        KitStreet.cluster(ctx, at: float2(400, 200), radius: 8, theme: 1)
        KitStreet.cluster(ctx, at: float2(400, 250), radius: 8, theme: 1)
    }

    // MARK: the other streets

    func gridStreets() {
        for xr in [Float(255), 340, 425] {
            let w: Float = xr == 255 ? 18 : 16
            for s: Float in [-1, 1] {
                KitStreet.dressSidewalk(ctx, from: float2(xr + s * (w / 2 + 1.5), -620), to: float2(xr + s * (w / 2 + 1.5), 200), density: 0.25)
            }
        }
        for zr in [Float(-300), -385, -470, -555] {
            for s: Float in [-1, 1] {
                KitStreet.dressSidewalk(ctx, from: float2(182, zr + s * 9.5), to: float2(520, zr + s * 9.5), density: 0.25)
            }
        }
    }

    // MARK: the grid between Sixth and the interstate

    /// Cars jammed and cover heaped at the crossings of the office district.
    func midGrid() {
        ctx.space.allowRoad = true
        var n = 0
        for xr in [Float(255), 340, 425] {
            for zr in [Float(-300), -385, -470, -555] {
                n += 1
                let c = float2(xr, zr)
                if n % 2 == 0 { KitCover.cluster(ctx, at: c, radius: 8, density: 0.8, style: .urban) }
                else { KitVehicles.carCluster(ctx, at: c, radius: 8, count: 4) }
                lootNear(c, tier: 2, tries: 6)
            }
        }
        ctx.space.allowRoad = false
    }

    /// The quarter-blocks nobody built on: urban fight pockets.
    func openLots() {
        let xs = AustinGenerator.gridX + [(527.5, 25)]
        let zs = Array(AustinGenerator.gridZ.prefix(11))
        var n = 0
        for i in 0..<(xs.count - 1) {
            let x0 = xs[i].0 + xs[i].1 * 0.5 + 3, x1 = xs[i + 1].0 - xs[i + 1].1 * 0.5 - 3
            guard x0 > 90, x1 < 520 else { continue }
            for j in 0..<(zs.count - 1) {
                let z1 = zs[j].0 - zs[j].1 * 0.5 - 3, z0 = zs[j + 1].0 + zs[j + 1].1 * 0.5 + 3
                let mx = (x0 + x1) * 0.5, mz = (z0 + z1) * 0.5
                for q in [WRect(x0, mx - 1.5, z0, mz - 1.5), WRect(mx + 1.5, x1, z0, mz - 1.5), WRect(x0, mx - 1.5, mz + 1.5, z1), WRect(mx + 1.5, x1, mz + 1.5, z1)] {
                    guard freeFraction(q.inset(1)) > 0.9 else { continue }
                    switch n % 3 {
                    case 0: KitCover.dressLot(ctx, rect: q.inset(1), theme: .urban)
                    case 1: KitCover.dressLot(ctx, rect: q.inset(1), theme: .construction)
                    default: KitCover.dressLot(ctx, rect: q.inset(1), theme: .junkyard)
                    }
                    lootNear(q.center, tier: 1, tries: 6)
                    n += 1
                }
            }
        }
    }

    // MARK: I-35

    func deckSite(y: Float, z0: Float, z1: Float) -> (KitVehicles.Site, RoomArea) {
        let b = WRect(542.4, 577.6, z0, z1)
        var keep: [WRect] = []
        for bx in ctx.b.city.boxes where bx.flags & CityBox.solid != 0 {
            guard bx.max.x > 539, bx.min.x < 581, bx.max.z > z0 - 2, bx.min.z < z1 + 2 else { continue }
            guard bx.min.y > y - 0.3, bx.min.y < y + 2.5, bx.max.y - bx.min.y > 0.2 else { continue }
            keep.append(WRect(bx.min.x - 0.1, bx.max.x + 0.1, bx.min.z - 0.1, bx.max.z + 0.1))
        }
        for l in ctx.b.loot where abs(l.position.y - y) < 1 && l.position.x > 540 && l.position.x < 580 {
            keep.append(WRect(l.position.x - 1.2, l.position.x + 1.2, l.position.z - 1.2, l.position.z + 1.2))
        }
        let area = RoomArea(bounds: b, keep: keep)
        let c = ctx
        let site = KitVehicles.Site(bounds: b, place: { x, z, t in
            Placer(c.b, origin: float3(x, y, z), facing: t, area: area, interior: false, ctx: c)
        })
        return (site, area)
    }

    func decks() {
        // How far the section reaches along the deck.
        var zEnd: Float = 95
        while zEnd > -900 && ctx.inSection(560, zEnd - 1) { zEnd -= 1 }
        // The deck ends: lower at 25, upper at 32.5, between z = zEnd and 95.
        for (y, tag) in [(Float(25), 0), (Float(32.5), 1)] {
            let (site, area) = deckSite(y: y, z0: max(zEnd, -940), z1: 98)
            var rng = SplitMix(ctx.rng.next())
            let zs = stride(from: Float(70), to: max(zEnd, -940) + 20, by: -36).map { $0 }
            func at(_ x: Float, _ z: Float, _ turn: Int) -> Placer {
                Placer(ctx.b, origin: float3(x, y, z), facing: turn, area: area, interior: false, ctx: ctx)
            }
            for (k, z) in zs.enumerated() {
                let a: Float = (k + tag) % 2 == 0 ? 551 : 569
                let o: Float = a == 551 ? 569 : 551
                switch (k + 2 * tag) % 4 {
                case 0:
                    KitVehicles.cluster(site, &rng, at: float2(a, z), radius: 8, count: 6)
                case 1:
                    KitVehicles.blockade(site, &rng, from: float2(a < 560 ? 543 : 561, z), to: float2(a < 560 ? 559 : 577, z))
                case 2:
                    for dx: Float in [-5, 3] { KitCover.carWreck(at(a + dx, z, rng.int(4)), colour: .rust, burnt: true, variant: rng.int(100)) }
                    KitVehicles.cluster(site, &rng, at: float2(a, z + 14), radius: 6, count: 3)
                default:
                    KitCover.jerseyBarrier(at(a - 4, z, 3), length: 6, tall: true)
                    KitCover.jerseyBarrier(at(a + 4, z + 6, 3), length: 6, tall: true)
                    KitVehicles.put(.bus, site, x: a, z: z + 20, turn: 0)
                }
                // And a piece of cover on the other carriageway.
                let zb = z - 21
                switch (k + tag) % 3 {
                case 0: KitCover.carWreck(at(o, zb, rng.int(4)), colour: .rust, burnt: true, variant: rng.int(100))
                case 1: KitVehicles.put(.boxTruck, site, x: o, z: zb, turn: rng.chance(0.5) ? 0 : 2)
                default: KitCover.barrierChicane(at(o, zb, 3), segments: 2, tall: true)
                }
                if k % 3 == 1 {
                    let q = at(a + rng.range(-5, 5), z + rng.range(-8, 8), 0)
                    if q.reserve(-0.6, 0.6, -0.6, 0.6, gap: 0.5) { q.loot(0, 0, tier: 2) }
                }
            }
        }
    }

    func underDeck() {
        ctx.space.allowRoad = true
        var zEnd: Float = 95
        while zEnd > -900 && ctx.inSection(560, zEnd - 1) { zEnd -= 1 }
        var z: Float = 60
        var k = 0
        while z > zEnd + 20 {
            let x: Float = [Float(528), 560, 592, 560][k % 4]
            switch k % 3 {
            case 0: KitCover.wreckField(ctx, at: float2(x, z), radius: 12)
            case 1: KitVehicles.carCluster(ctx, at: float2(x, z), radius: 11)
            default: KitCover.cluster(ctx, at: float2(x, z), radius: 11, style: .urban)
            }
            lootNear(float2(x, z), tier: 2, tries: 8)
            z -= 56
            k += 1
        }
        ctx.space.allowRoad = false
    }

    // MARK: the warehouse yards

    func freeFraction(_ r: WRect) -> Float {
        var free = 0, all = 0
        var x = r.x0 + 1
        while x < r.x1 {
            var z = r.z0 + 1
            while z < r.z1 {
                all += 1
                if ctx.space.at(x, z) == 0 && ctx.inSection(x, z) { free += 1 }
                z += 3
            }
            x += 3
        }
        return all == 0 ? 0 : Float(free) / Float(all)
    }

    func warehouseYards() {
        let streets: [Float] = [-805, -675, -545, -415, -285, -155, -25]
        var n = 0
        for (band, sz) in streets.enumerated() {
            for (t, x) in [Float(632), 700, 768, 836].enumerated() where t % 2 == band % 2 {
                let rect = WRect(x, x + 42, sz + 40, sz + 90)
                guard freeFraction(rect) > 0.75 else { continue }
                switch n % 7 {
                case 0: KitCover.containerYard(ctx, rect: rect)
                case 1: KitCover.dressLot(ctx, rect: rect, theme: .junkyard)
                case 2: KitVehicles.serviceYard(ctx, area: rect, fill: 0.5)
                case 3: KitCover.dressLot(ctx, rect: rect, theme: .urban)
                case 4: KitCover.constructionSite(ctx, rect: rect)
                case 5: KitVehicles.parkingLot(ctx, area: rect, fleet: .everyday, fill: 0.5, maxVehicles: 16)
                default: KitCover.containerYard(ctx, rect: rect)
                }
                lootNear(float2((rect.x0 + rect.x1) * 0.5, (rect.z0 + rect.z1) * 0.5), tier: 1, tries: 6)
                n += 1
            }
        }
    }

    /// A loot spot on free ground near a point.
    func lootNear(_ c: float2, tier: Int, tries: Int = 8) {
        for _ in 0..<tries {
            let x = c.x + ctx.rng.range(-8, 8), z = c.y + ctx.rng.range(-8, 8)
            let q = ctx.outdoors(x, z, turn: 0)
            if q.reserve(-0.6, 0.6, -0.6, 0.6, gap: 0.5) {
                q.loot(0, 0, tier: tier)
                return
            }
        }
    }

    // MARK: pictures

    /// A shot from just inside a shop's door, looking into its front room (or the room of a floor up).
    func roomShot(_ k: Int, floor f: Int, _ label: String) {
        guard k < shops.count else { return }
        let r = shops[k]
        guard let room = rooms(r, f).first else { return }
        let c = room.bounds.center
        let door = r.doors.first.map { float2($0.x, $0.z) } ?? c
        var d = c - door
        if length(d) < 0.1 { d = float2(0, 1) }
        d = normalize(d)
        let eye = float3(door.x + d.x * 2, room.y + 2.2, door.y + d.y * 2)
        ctx.showcase(eye, looking: float3(c.x + d.x * 7, room.y + 0.6, c.y + d.y * 7), label)
    }

    func showcases() {
        func g(_ x: Float, _ z: Float) -> Float { ctx.ground(x, z) }
        roomShot(0, floor: 0, "Live music venue on Sixth")
        roomShot(2, floor: 0, "Dance club")
        roomShot(3, floor: 0, "Pool hall")
        roomShot(6, floor: 0, "Restaurant")
        ctx.showcase(float3(190, g(190, -215) + 1.8, -215), looking: float3(330, g(330, -215) + 3, -215), "Sixth Street looking east")
        ctx.showcase(float3(342, g(342, -215) + 1.8, -215), looking: float3(372, g(372, -215) + 1.8, -215), "The festival stage")
        ctx.showcase(float3(200, g(200, -276) + 2.6, -276), looking: float3(219, g(219, -257) + 1.0, -257), "Beer garden behind the bars")
        ctx.showcase(float3(300, 48, -160), looking: float3(300, 20, -215), "Rooftop lounges along Sixth")
        ctx.showcase(float3(545, 25 + 1.8, 45), looking: float3(560, 26, 5), "I-35 lower deck")
        ctx.showcase(float3(528, g(528, 30) + 1.8, 30), looking: float3(560, g(560, -30) + 1.5, -30), "Under the interstate")
        ctx.showcase(float3(436, g(436, 262) + 6, 262), looking: float3(446, g(446, 240), 240), "Rainey Street beer garden")
        ctx.showcase(float3(436, 52, -320), looking: float3(425, 20, -385), "Office district crossings")
    }
}
