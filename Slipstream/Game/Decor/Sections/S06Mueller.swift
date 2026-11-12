import Foundation
import simd

/// Section 6: Mueller. Mueller's old airfield: hangars, the runway, new apartments.
/// Decorated with the kits in `Decor/Kits/` (catalog: `Docs/decor/`). See `Docs/decor/SECTIONS.md` for the rules.
///
/// The plan, by where people land and fight:
/// - The airfield (hot drop): the great hangar with several light planes and workshop gear, the apron with parked
///   planes, tugs and fuel trucks, the control tower, cover clusters and wrecks down the runway, container yards and a
///   building site at either end, a bus line by the tower, the lake park south of the apron.
/// - The new apartments round the airfield: clubhouse lounges and shops on the ground floors, flats above, roof gardens
///   and plant to fight over, cars in the back lots.
/// - The houses: full lean rooms near the airfield, a few well-chosen pieces further out, yards dressed lightly.
/// - The warehouses by MLK: a workshop, a loading bay and racking, with forklifts and cover in their yards.
struct S06Mueller: DecorSectionPlan {
    let name = "Mueller"

    static let hub = float2(1360, -1350)
    /// What `decorate` may spend before it stops adding the optional extras (the hard limit is 100 000).
    static let softCap = 95_000

    func decorate(_ ctx: DecorContext) {
        let hangar = ctx.buildings.first { $0.purpose == .warehouse && $0.spec.x1 - $0.spec.x0 > 60 }
        let tower = ctx.buildings.first { $0.purpose == .office }
        let apartments = ctx.buildings.filter { $0.purpose == .apartment }
        let houses = ctx.buildings.filter { $0.purpose == .house }
        let sheds = ctx.buildings.filter { $0.purpose == .warehouse && $0 !== hangar }

        // 1. The airfield's open ground first, while there is room to find.
        airfieldGround(ctx, hangar: hangar, tower: tower)

        // 2. The big buildings.
        if let h = hangar { step("hangar") { furnishHangar(h, ctx) } }
        if let t = tower { step("tower") { furnishTower(t, ctx) } }
        for s in sheds { step("sheds") { furnishShed(s, ctx) } }

        // 3. Apartments: interiors, roofs, back lots.
        let aptOrder = apartments.sorted { length($0.center - S06Mueller.hub) < length($1.center - S06Mueller.hub) }
        for (i, r) in aptOrder.enumerated() { furnishApartment(r, ctx, rank: i) }

        // 4. Houses, nearest the airfield first.
        let order = houses.sorted { length($0.center - S06Mueller.hub) < length($1.center - S06Mueller.hub) }
        for (i, r) in order.enumerated() { furnishHouse(r, ctx, rank: i, of: order.count) }

        // 5. Streets, then yards with whatever budget is left.
        streets(ctx)
        for (i, r) in aptOrder.enumerated() where i < 22 { apartmentOutside(r, ctx) }
        for (i, r) in order.enumerated() {
            guard ctx.boxesAdded < S06Mueller.softCap else { break }
            let tier = i < 110 ? 0.3 : i < 300 ? 0.12 : 0.04
            step("yards") { KitYard.dressHouseYard(ctx, house: r, density: Float(tier)) }
        }
        showcases(ctx, hangar: hangar, tower: tower, apartments: apartments, houses: order)
    }
}

/// A named block of the plan (the label says what it is; nothing else).
private func step(_ label: String, _ body: () -> Void) { body() }

// MARK: helpers

private func pick<T>(_ a: [T], _ ctx: DecorContext) -> T { a[ctx.rng.int(a.count)] }

private func roomsOf(_ r: BuildingRecord, floor f: Int) -> [DecorRoom] {
    guard f < r.floors.count else { return [] }
    return (0..<r.rooms(r.floors[f]).count).compactMap { r.room(floor: f, part: $0) }
}

private func ground(_ ctx: DecorContext, _ x: Float, _ z: Float) -> Float { ctx.ground(x, z) }

/// Which side of a building the street is on: -1 for the low-z side, +1 for the high-z side.
private func frontSign(_ r: BuildingRecord, _ ctx: DecorContext) -> Float {
    let c = r.center, f = r.footprint
    func scan(_ z0: Float, _ dir: Float) -> Float {
        var d: Float = 1
        while d < 22 {
            if ctx.space.cover(c.x, z0 + dir * d) == .asphalt { return d }
            d += 1
        }
        return 99
    }
    return scan(f.z0, -1) <= scan(f.z1, 1) ? -1 : 1
}

// MARK: the airfield

private func airfieldGround(_ ctx: DecorContext, hangar: BuildingRecord?, tower: BuildingRecord?) {
    // Parked light planes on the apron beside the hangar, each with a ground power unit.
    step("af planes") {
        let apronPlanes: [(Float, Float)] = [(1272, -1362), (1298, -1366), (1384, -1362), (1408, -1366), (1268, -1262), (1452, -1362)]
        for (i, (x, z)) in apronPlanes.enumerated() {
            let turn = [0, 2, 0, 2, 3, 1][i]
            let p = ctx.outdoors(x, z, turn: turn)
            if KitIndustrial.lightPlane(p, stripe: i % 2 == 0 ? .red : .navy) {
                _ = KitIndustrial.groundPowerUnit(ctx.outdoors(x + 7.5, z + 3, turn: 1))
            }
        }
    }
    // A tie-down row west of the hangar and planes left on the runway edge as cover.
    step("af tie-down") {
        for i in 0..<5 {
            let x = 1068 + Float(i) * 15
            if KitIndustrial.lightPlane(ctx.outdoors(x, -1345, turn: 2), stripe: i % 2 == 0 ? .navy : .red) {
                _ = KitIndustrial.groundPowerUnit(ctx.outdoors(x + 6.5, -1347, turn: 1))
            }
        }
        for (x, z, t) in [(1135, -1386, 0), (1600, -1388, 2), (1700, -1384, 1), (990, -1392, 3)] as [(Float, Float, Int)] {
            _ = KitIndustrial.lightPlane(ctx.outdoors(x, z, turn: t), stripe: .red)
        }
    }
    // Tugs, fuel trucks and vans east of the tower, and a bus line to the terminal.
    step("af service yard") { KitVehicles.serviceYard(ctx, area: WRect(1440, 1500, -1378, -1254), fill: 0.5) }
    step("af terminal lot") { KitVehicles.parkingLot(ctx, area: WRect(1524, 1622, -1372, -1292), fill: 0.55, maxVehicles: 30) }
    step("af bus line") { KitVehicles.busLine(ctx, from: float2(1520, -1262), to: float2(1640, -1262)) }
    // Forklifts and loads working the hangar doors.
    step("af hangar yard") {
        if let h = hangar {
            let s = h.spec
            for (x, z, t) in [(s.x0 - 9, s.z0 + 14, 3), (s.x1 + 9, s.z1 - 14, 1), (s.x0 + 22, s.z1 + 8, 2)] as [(Float, Float, Int)] {
                _ = KitIndustrial.forklift(ctx.outdoors(x, z, turn: t), paint: .yellow, fork: 0.5, loaded: true)
                _ = KitIndustrial.palletLoad(ctx.outdoors(x + 3, z + 4, turn: 0), kind: .crates)
                _ = KitIndustrial.drumGroup(ctx.outdoors(x - 4, z + 3, turn: 0))
            }
        }
    }
    // Cargo: container yards west of the apron and east of the services.
    step("af containers W") { KitCover.containerYard(ctx, rect: WRect(975, 1045, -1372, -1322)) }
    step("af containers E") { KitCover.containerYard(ctx, rect: WRect(1632, 1714, -1372, -1318)) }
    // The new building site at the east end, a scrapyard at the west end.
    step("af construction") { KitCover.constructionSite(ctx, rect: WRect(1722, 1818, -1372, -1262)) }
    step("af wrecks") { KitCover.wreckField(ctx, at: float2(915, -1320), radius: 11) }
    step("af mil cluster") {
        KitCover.cluster(ctx, at: float2(1190, -1310), radius: 10, style: .military)
        lootAt(ctx, 1190, -1310, tier: 3)
    }
    // Fight pockets down the runway: sandbag nests, blocks and wrecks, with the runway still open between them.
    step("af runway clusters") {
        let styles: [KitCover.ClusterStyle] = [.military, .mixed, .urban, .military, .junk, .urban, .mixed, .military]
        var x: Float = 935
        var n = 0
        while x < 1805 {
            if x > 1215 && x < 1545 { x += 30; continue }   // the apron has its own pockets
            let z: Float = n % 2 == 0 ? -1424 : -1396
            let style = styles[n % styles.count]
            KitCover.cluster(ctx, at: float2(x, z), radius: 10, style: style)
            lootAt(ctx, x, z, tier: 2)
            x += 40 + Float(ctx.rng.int(16))
            n += 1
        }
        // A few pockets on the apron itself, off the hangar doors' lanes.
        for (x, z, style) in [(1262, -1294, KitCover.ClusterStyle.urban), (1385, -1396, .military), (1305, -1255, .mixed), (1480, -1262, .urban),
                                  (1262, -1340, .military), (1470, -1346, .mixed), (1288, -1386, .urban), (1380, -1366, .military)] as [(Float, Float, KitCover.ClusterStyle)] {
            KitCover.cluster(ctx, at: float2(x, z), radius: 8, style: style)
        }
    }
    step("af sandbags") {
        KitCover.sandbagPosition(ctx, at: float2(1262, -1394), turn: 2)
        KitCover.sandbagPosition(ctx, at: float2(1492, -1392), turn: 2)
        KitCover.sandbagPosition(ctx, at: float2(1262, -1254), turn: 0)
    }
    step("af runway barricades") {
        let kinds: [KitCover.BarrierKind] = [.jersey, .sandbag, .hesco, .blocks, .jerseyTall, .mixed]
        for (n, x) in ([1000, 1085, 1165, 1590, 1670, 1775] as [Float]).enumerated() {
            KitCover.barricadeLine(ctx, from: float2(x, -1438), to: float2(x, -1382), kind: kinds[n % kinds.count], runLength: 9, gapWidth: 4)
        }
    }
    step("af barricades") {
        KitCover.barricadeLine(ctx, from: float2(1240, -1396), to: float2(1240, -1256), kind: .jersey, runLength: 12, gapWidth: 3)
        KitCover.barricadeLine(ctx, from: float2(1510, -1396), to: float2(1510, -1256), kind: .hesco, runLength: 10, gapWidth: 3)
    }
    // Around the tower: cover and a few abandoned cars.
    step("af tower yard") {
        KitCover.cluster(ctx, at: float2(1442, -1296), radius: 8, style: .urban)
        KitVehicles.carCluster(ctx, at: float2(1450, -1330), radius: 9)
        KitVehicles.carCluster(ctx, at: float2(1268, -1318), radius: 8)
        KitVehicles.carCluster(ctx, at: float2(1335, -1392), radius: 8)
    }
    // Loot in the open: three tiers by how exposed.
    let lootSpots: [(Float, Float, Int)] = [(1335, -1390, 3), (1265, -1345, 2), (1395, -1345, 2), (1470, -1300, 2), (1000, -1290, 2), (1070, -1330, 2),
                                            (1640, -1330, 2), (1770, -1315, 2), (1190, -1395, 2), (1530, -1395, 2), (1335, -1252, 2), (1415, -1252, 2)]
    for (x, z, tier) in lootSpots { lootAt(ctx, x, z, tier: tier) }
    scatterLoot(ctx, WRect(1252, 1500, -1380, -1252), count: 10, tier: 2)
    scatterLoot(ctx, WRect(930, 1240, -1438, -1384), count: 8, tier: 2)
    scatterLoot(ctx, WRect(1515, 1810, -1438, -1384), count: 8, tier: 2)
    scatterLoot(ctx, WRect(1722, 1818, -1372, -1262), count: 4, tier: 2)
    scatterLoot(ctx, WRect(1548, 1702, -1236, -1150), count: 5, tier: 1)
    scatterLoot(ctx, WRect(1400, 1450, -1345, -1305), count: 3, tier: 3)
}

/// Loot at random free spots of a rectangle of open ground.
private func scatterLoot(_ ctx: DecorContext, _ r: WRect, count: Int, tier: Int) {
    for _ in 0..<count {
        for _ in 0..<6 {
            let x = ctx.rng.range(r.x0, r.x1), z = ctx.rng.range(r.z0, r.z1)
            let before = ctx.lootAdded
            lootAt(ctx, x, z, tier: tier)
            if ctx.lootAdded > before { break }
        }
    }
}

/// A loot spot on open ground, if there is room (outdoors the placer refuses anything solid, roads and other loot).
private func lootAt(_ ctx: DecorContext, _ x: Float, _ z: Float, tier: Int) {
    let p = ctx.outdoors(x, z, turn: 0)
    if p.fits(-0.6, 0.6, -0.6, 0.6) { p.loot(0, 0, tier: tier) }
}

private func furnishHangar(_ r: BuildingRecord, _ ctx: DecorContext) {
    let rooms = roomsOf(r, floor: 0)
    for room in rooms {
        // More planes than the kit's single one in the middle: two more along the room, noses every way.
        for fa in [0.17, 0.83] as [Float] {
            for t in 0..<4 {
                let p = ctx.placer(room, u: fa, v: 0.5, turn: (t + ctx.rng.int(4)) % 4)
                if KitIndustrial.lightPlane(p, stripe: ctx.rng.chance(0.5) ? .red : .navy) { break }
            }
        }
        KitIndustrial.furnishHangar(room, ctx)
    }
    if let roof = DecorRoof(record: r) {
        KitRooftop.roofSolarField(roof, ctx)
        KitRooftop.dressRoof(roof, ctx, flavor: .mechanical, amount: 1)
        KitRooftop.roofCover(roof, ctx, amount: 1.4)   // (KitCover.roofCover sinks its boxes 0.45 m, through the slab)
    }
    KitRooftop.dressFacade(r, ctx, amount: 1)
    r.furnished = true
}

/// The control tower: a control room on every floor, consoles against the walls and a couple of cabinets to hide behind.
private func furnishTower(_ r: BuildingRecord, _ ctx: DecorContext) {
    for f in r.floors.indices {
        for room in roomsOf(r, floor: f) {
            let top = f == r.floors.count - 1
            for _ in 0..<(top ? 5 : 3) {
                _ = wallSpot(room, ctx, tries: 20) { KitOffice.workstation($0, width: 1.6, monitors: ctx.rng.chance(0.5) ? 2 : 1) }
            }
            _ = wallSpot(room, ctx) { KitOffice.filingCabinet($0, drawers: 3) }
            _ = wallSpot(room, ctx) { KitOffice.filingCabinet($0, drawers: 4) }
            if f % 3 == 0 { _ = wallSpot(room, ctx) { KitOffice.coffeeStation($0) } }
            _ = wallSpot(room, ctx) { KitOffice.plant($0, height: 1.0) }
        }
    }
    r.furnished = true
}

private func furnishShed(_ r: BuildingRecord, _ ctx: DecorContext) {
    let kind = ctx.rng.int(3)
    for (i, room) in roomsOf(r, floor: 0).enumerated() {
        switch (kind + i) % 3 {
        case 0: KitIndustrial.furnishWarehouse(room, ctx)
        case 1: KitIndustrial.furnishWorkshop(room, ctx)
        default: KitIndustrial.furnishLoadingBay(room, ctx)
        }
    }
    if let roof = DecorRoof(record: r) { KitRooftop.dressRoof(roof, ctx, flavor: .auto, amount: 0.8) }
    let f = r.footprint
    // Beside the building, not in front of its doors (they are on the long sides).
    let mz = (f.z0 + f.z1) * 0.5
    KitCover.cluster(ctx, at: float2(f.x0 - 11, mz), radius: 7, style: .junk)
    KitCover.cluster(ctx, at: float2(f.x1 + 11, mz), radius: 7, style: .construction)
    r.furnished = true
}

// MARK: apartments

private func furnishApartment(_ r: BuildingRecord, _ ctx: DecorContext, rank: Int) {
    let hub = rank < 14
    for f in r.floors.indices {
        let rooms = roomsOf(r, floor: f)
        for (i, room) in rooms.enumerated() {
            if f == 0 && i == 0 && hub {
                // Ground floor: a clubhouse lounge, a cafe or a shop on the street side.
                switch ctx.rng.int(5) {
                case 0, 1: step("apt lounge") { KitHome.furnishLounge(room, ctx, lean: true) }
                case 2: step("apt restaurant") { KitKitchen.furnishRestaurant(room, ctx) }
                case 3: step("apt store") { _ = KitShop.furnishGeneralStore(room, ctx) }
                default: step("apt boutique") { _ = KitShop.furnishBoutique(room, ctx) }
                }
            } else if rank < 6 && f == 1 {
                step("apt hub flats") { KitHome.furnishHome(room, ctx, lean: true) }
            } else {
                step("apt light") { lightRoom(room, ctx, perGroup: 70, maxGroups: hub ? 3 : 2) }
            }
        }
    }
    step("apt roof") {
        if let roof = DecorRoof(record: r) { KitRooftop.dressRoof(roof, ctx, flavor: .auto, amount: hub ? 0.8 : 0.4) }
    }
    if rank < 30 { step("apt facade") { KitRooftop.dressFacade(r, ctx, amount: hub ? 1.0 : 0.6) } }
    r.furnished = true
}

private func apartmentOutside(_ r: BuildingRecord, _ ctx: DecorContext) {
    guard ctx.boxesAdded < S06Mueller.softCap else { return }
    let f = r.footprint
    let back = -frontSign(r, ctx)
    let area = back > 0 ? WRect(f.x0 - 2, f.x1 + 2, f.z1 + 4, f.z1 + 17) : WRect(f.x0 - 2, f.x1 + 2, f.z0 - 17, f.z0 - 4)
    step("apt lot") { KitVehicles.parkingLot(ctx, area: area, fill: 0.4, maxVehicles: 6) }
}

// MARK: houses

private func furnishHouse(_ r: BuildingRecord, _ ctx: DecorContext, rank: Int, of count: Int) {
    for f in r.floors.indices {
        for (i, room) in roomsOf(r, floor: f).enumerated() {
            if rank < 36 && f == 0 {
                step("house full") {
                    if i == 1 && ctx.rng.chance(0.5) { KitKitchen.furnishKitchen(room, ctx) } else { KitHome.furnishHome(room, ctx, lean: true) }
                }
            } else {
                step("house light") { lightRoom(room, ctx, perGroup: 65, maxGroups: rank < 200 ? 2 : 1) }
            }
        }
    }
    r.furnished = true
}

/// A few low pieces: enough to read as a lived-in room and to crouch behind, nothing tall near the windows.
private func lightRoom(_ room: DecorRoom, _ ctx: DecorContext, perGroup: Float = 60, maxGroups: Int = 3) {
    let area = room.width * room.depth
    let groups = Swift.max(1, Swift.min(maxGroups, Int(area / perGroup)))
    for _ in 0..<groups {
        switch ctx.rng.int(3) {
        case 0: lightBedroom(room, ctx)
        case 1: lightLiving(room, ctx)
        default: lightDen(room, ctx)
        }
    }
}

private func wallSpot(_ room: DecorRoom, _ ctx: DecorContext, tries: Int = 8, _ build: (Placer) -> Bool) -> Bool {
    for _ in 0..<tries {
        let w = pick(DecorRoom.Wall.allCases, ctx)
        let p = ctx.placer(room, wall: w, at: ctx.rng.range(0.15, 0.85))
        if build(p) { return true }
    }
    return false
}

private func lightBedroom(_ room: DecorRoom, _ ctx: DecorContext) {
    let size: KitHome.BedSize = ctx.rng.chance(0.5) ? .double : .queen
    let blanket = pick([KitHome.navy, KitHome.sage, KitHome.rust, KitHome.denim, KitHome.mustard], ctx)
    _ = wallSpot(room, ctx) { p in
        guard KitHome.bed(p, size: size, blanket: blanket, gap: 0.05) else { return false }
        _ = KitHome.nightstand(p.moved(size == .queen ? 1.12 : 1.08, 0), gap: 0.05)
        return true
    }
}

private func lightLiving(_ room: DecorRoom, _ ctx: DecorContext) {
    let tint = pick([KitHome.navy, KitHome.grey, KitHome.charcoal, KitHome.sage, KitHome.rust, KitHome.leather], ctx)
    _ = wallSpot(room, ctx) { p in
        guard KitHome.sofa(p, seats: 3, tint: tint, gap: 0.1) else { return false }
        _ = KitHome.coffeeTable(p.moved(0, 1.4))
        return true
    }
}

private func lightDen(_ room: DecorRoom, _ ctx: DecorContext) {
    _ = wallSpot(room, ctx) { p in
        guard KitHome.armchair(p, gap: 0.1) else { return false }
        _ = KitHome.sideTable(p.moved(0.95, 0), lamp: true, gap: 0.05)
        return true
    }
    _ = wallSpot(room, ctx) { KitHome.bookshelf($0, width: 0.9, height: 1.2, books: false) }
}

// MARK: streets

private func streets(_ ctx: DecorContext) {
    // Local streets: east-west rows of the ranch district and the apartments, joined by the north-south ones.
    let rows: [Float] = [-1952, -1856, -1760, -1664, -1568, -1192, -1096]
    let cols: [Float] = [1030, 1290, 1550, 1810]
    for (n, z) in rows.enumerated() {
        guard ctx.boxesAdded < S06Mueller.softCap - 3000 else { break }
        // Poles along the verge, parked cars at the kerb between the cross streets.
        step("st poles") { KitStreet.utilityLine(ctx, from: float2(900, z + 6.5), to: float2(2040, z + 6.5), spacing: 46) }
        if n == 3 || n == 4 {
            ctx.space.allowRoad = true
            var x0: Float = 910
            for cx in cols + [2040] {
                let x1 = cx - 9
                if x1 - x0 > 30 {
                    KitVehicles.curbParking(ctx, from: float2(x0, z + 3.3), to: float2(x1, z + 3.3), density: 0.16)
                    KitVehicles.curbParking(ctx, from: float2(x0, z - 3.3), to: float2(x1, z - 3.3), density: 0.16, reverse: true)
                }
                x0 = cx + 9
            }
            ctx.space.allowRoad = false
        }
    }
    // The main roads: Airport Blvd along the west side and MLK along the south.
    step("st sidewalks") {
    KitStreet.dressSidewalk(ctx, from: float2(909.5, -1260), to: float2(909.5, -1690), density: 0.5)
    KitStreet.dressSidewalk(ctx, from: float2(908, -1010), to: float2(2040, -1010), density: 0.25)
    KitStreet.dressSidewalk(ctx, from: float2(909, -1660), to: float2(2040, -1660), density: 0.2)
    }
    // A bus stop at each end of the apron road, and the lake park south of the apron.
    KitStreet.busStop(ctx, at: float2(910, -1380), toward: float2(-1, 0))
    step("st park") { KitPark.dressPark(ctx, rect: WRect(1545, 1705, -1238, -1148), density: 0.8) }
}

// MARK: pictures

private func roomShot(_ ctx: DecorContext, _ r: BuildingRecord, floor f: Int, part: Int, _ label: String) {
    guard let room = r.room(floor: f, part: part) else { return }
    let rr = room.rect
    // From one end looking down the room's long axis, from a corner (not through the doorway).
    let eye = r.world(rr.a0 + 0.9, rr.b0 + rr.depth * 0.5, room.y + 1.65)
    let target = r.world(rr.a1 - 1, rr.b0 + rr.depth * 0.5, room.y + 0.8)
    ctx.showcase(eye, looking: target, label)
}

private func showcases(_ ctx: DecorContext, hangar: BuildingRecord?, tower: BuildingRecord?, apartments: [BuildingRecord], houses: [BuildingRecord]) {
    func gy(_ x: Float, _ z: Float) -> Float { ctx.ground(x, z) }
    if let h = hangar {
        let s = h.spec
        let y = h.base
        ctx.showcase(float3(s.x0 + 3, y + 1.7, s.z0 + 4), looking: float3(s.x1 - 10, y + 1, s.z1 - 12), "hangar_floor")
        ctx.showcase(float3(s.x1 - 4, y + 1.7, s.z1 - 4), looking: float3(s.x0 + 20, y + 1.2, s.z0 + 14), "hangar_far_end")
    }
    ctx.showcase(float3(1330, gy(1330, -1400) + 1.8, -1400), looking: float3(1330, gy(1330, -1350) + 1.5, -1350), "hangar_from_runway")
    ctx.showcase(float3(1262, gy(1262, -1384) + 1.8, -1384), looking: float3(1400, gy(1400, -1340) + 1.5, -1340), "apron_planes")
    ctx.showcase(float3(1100, gy(1100, -1400) + 1.8, -1400), looking: float3(1000, gy(1000, -1330) + 1.5, -1330), "runway_west")
    ctx.showcase(float3(1230, 78, -1485), looking: float3(1170, 24, -1330), "airfield_aerial_west")
    ctx.showcase(float3(1600, 78, -1485), looking: float3(1620, 24, -1330), "airfield_aerial_east")
    ctx.showcase(float3(1360, 70, -1215), looking: float3(1360, 24, -1320), "apron_aerial")
    ctx.showcase(float3(1790, gy(1790, -1390) + 1.8, -1390), looking: float3(1700, gy(1700, -1330) + 1.5, -1330), "building_site")
    ctx.showcase(float3(1560, gy(1560, -1252) + 1.8, -1252), looking: float3(1620, gy(1620, -1200) + 1, -1200), "lake_park")
    ctx.showcase(float3(1480, gy(1480, -1270) + 14, -1270), looking: float3(1370, gy(1370, -1340), -1340), "tower_view")
    if let t = tower {
        roomShot(ctx, t, floor: 0, part: 0, "tower_ground")
        roomShot(ctx, t, floor: t.floors.count - 1, part: 0, "tower_top_room")
    }
    if let h = hangar {
        let r = h.inner.inset(2)
        ctx.showcase(h.world(r.a0 + 1, r.b0 + 1, h.roofY + 1.7), looking: h.world(r.a1 - 8, r.b1 - 6, h.roofY + 0.8), "hangar_roof")
    }
    let hubApts = apartments.sorted { length($0.center - S06Mueller.hub) < length($1.center - S06Mueller.hub) }
    if hubApts.count > 3 {
        let a = hubApts[0]
        let f = a.footprint
        let s = frontSign(a, ctx)
        let z = s > 0 ? f.z1 + 14 : f.z0 - 14
        ctx.showcase(float3(a.center.x, gy(a.center.x, z) + 1.8, z), looking: float3(a.center.x, gy(a.center.x, f.z0) + 3, s > 0 ? f.z1 : f.z0), "apartment_front")
        roomShot(ctx, a, floor: 0, part: 0, "apartment_ground")
        roomShot(ctx, hubApts[2], floor: 1, part: 0, "apartment_flat")
        let ar = hubApts[1].inner.inset(1.5)
        ctx.showcase(hubApts[1].world(ar.a0 + 1, ar.b0 + 1, hubApts[1].roofY + 1.7), looking: hubApts[1].world(ar.a1 - 3, ar.b1 - 1, hubApts[1].roofY + 0.8), "apartment_roof")
        roomShot(ctx, hubApts[hubApts.count - 1], floor: 1, part: 1, "apartment_far_flat")
    }
    if houses.count > 200 {
        roomShot(ctx, houses[3], floor: 0, part: 0, "house_full")
        roomShot(ctx, houses[220], floor: 0, part: 0, "house_light")
        let h = houses[10]
        let f = h.footprint
        let z = f.z1 + 16
        ctx.showcase(float3(h.center.x, gy(h.center.x, z) + 1.8, z), looking: float3(h.center.x, gy(h.center.x, f.z1) + 2, f.z1), "house_street")
    }
}
