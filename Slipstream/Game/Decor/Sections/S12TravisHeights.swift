import Foundation
import simd

/// Section 12: Travis Heights. Travis Heights and Riverside, south-east of the river.
/// Decorated with the kits in `Decor/Kits/` (catalog: `Docs/decor/`). See `Docs/decor/SECTIONS.md` for the rules.
struct S12TravisHeights: DecorSectionPlan {
    let name = "Travis Heights"

    func decorate(_ ctx: DecorContext) {
        let plan = TravisPlan(ctx)
        plan.run()
    }
}

// MARK: - cheap furniture (a few boxes each) for the many houses

private enum Mini {
    static let fabrics: [UInt8] = [KitHome.navy, KitHome.grey, KitHome.sage, KitHome.leather, KitHome.sand, KitHome.rust, KitHome.denim, KitHome.blush, KitHome.teal]
    static let blankets: [UInt8] = [KitHome.navy, KitHome.rust, KitHome.mustard, KitHome.forest, KitHome.plum, KitHome.denim, KitHome.blush]

    /// A two-seat sofa, 2 m wide: 4 boxes.
    @discardableResult
    static func sofa(_ p: Placer, tint: UInt8) -> Bool {
        guard p.reserve(-1, 1, 0, 0.9) else { return false }
        p.box(-1, 1, 0, 0.9, 0.05, 0.42, .linen, tint: tint)
        p.box(-1, 1, 0, 0.22, 0.42, 0.88, .linen, tint: tint)
        p.box(-1, -0.8, 0.22, 0.9, 0.42, 0.64, .linen, tint: tint)
        p.box(0.8, 1, 0.22, 0.9, 0.42, 0.64, .linen, tint: tint)
        return true
    }

    /// A double bed, head at v = 0: 4 boxes.
    @discardableResult
    static func bed(_ p: Placer, blanket: UInt8) -> Bool {
        guard p.reserve(-0.8, 0.8, 0, 2.1) else { return false }
        p.box(-0.8, 0.8, 0, 2.1, 0.05, 0.4, .wood, tint: 11)
        p.box(-0.76, 0.76, 0.05, 2.06, 0.4, 0.55, .linen, tint: 0)
        p.box(-0.76, 0.76, 0.75, 2.06, 0.55, 0.6, .linen, tint: blanket)
        p.box(-0.8, 0.8, 0, 0.1, 0.4, 1.0, .wood, tint: 11)
        return true
    }

    /// A low table or counter run, `w` wide: 1 box.
    @discardableResult
    static func table(_ p: Placer, w: Float, d: Float, h: Float, mat: CityMat = .wood, tint: UInt8 = 11) -> Bool {
        guard p.reserve(-w / 2, w / 2, 0, d) else { return false }
        p.box(-w / 2, w / 2, 0, d, 0, h, mat, tint: tint)
        return true
    }

    /// A kitchen run against a wall: counter, a sink basin and a fridge-height cupboard at the end only when it is away
    /// from windows (`low`): 3 boxes.
    @discardableResult
    static func kitchen(_ p: Placer, w: Float, tint: UInt8) -> Bool {
        guard p.reserve(-w / 2, w / 2, 0, 0.62) else { return false }
        p.box(-w / 2, w / 2, 0, 0.62, 0, 0.88, .linen, tint: tint)
        p.box(-w / 2 - 0.02, w / 2 + 0.02, 0, 0.66, 0.88, 0.94, .white, tint: 0)
        p.box(-0.3, 0.3, 0.1, 0.5, 0.94, 1.0, .steel, tint: 0, solid: false)
        return true
    }

    /// A TV on a low stand: 2 boxes.
    @discardableResult
    static func tv(_ p: Placer) -> Bool {
        guard p.reserve(-0.7, 0.7, 0, 0.45) else { return false }
        p.box(-0.7, 0.7, 0, 0.45, 0, 0.5, .wood, tint: 11)
        p.box(-0.5, 0.5, 0.15, 0.2, 0.55, 1.05, .linen, tint: KitHome.charcoal, solid: false)
        return true
    }

    /// A dresser or low shelf: 1 box.
    @discardableResult
    static func dresser(_ p: Placer, w: Float = 1.2, h: Float = 0.9) -> Bool {
        table(p, w: w, d: 0.5, h: h, mat: .wood, tint: 0)
    }

    /// A rug on the floor: 1 box, not solid.
    static func rug(_ p: Placer, w: Float, d: Float, tint: UInt8) {
        guard p.fits(-w / 2, w / 2, 0, d) else { return }
        p.box(-w / 2, w / 2, 0, d, 0, 0.012, .linen, tint: tint, solid: false)
    }

    /// A kitchen table with a pair of chairs: 3 boxes.
    @discardableResult
    static func diner(_ p: Placer) -> Bool {
        guard p.reserve(-0.6, 0.6, 0, 1.4) else { return false }
        p.box(-0.6, 0.6, 0.2, 1.2, 0.72, 0.78, .wood, tint: 0)
        p.box(-0.1, 0.1, 0.6, 0.8, 0, 0.72, .wood, tint: 11)
        p.box(-0.6, 0.6, 0.2, 1.2, 0.12, 0.2, .wood, tint: 11, solid: false)
        return true
    }
}

// MARK: - the plan

private final class TravisPlan {
    let ctx: DecorContext
    /// Houses turned into shops, cafes and bars along the main roads, by building id.
    var shops: [Int: ShopKind] = [:]
    /// Places worth a picture: what, where.
    var notes: [(String, float2)] = []
    var shopRecs: [(ShopKind, BuildingRecord)] = []

    /// The two hot spots the map names: Travis Heights' middle, and Riverside's.
    static let heart = float2(450, 1000)
    static let riverside = float2(600, 540)

    enum ShopKind: CaseIterable { case store, boutique, gift, cafe, bar, market }
    enum Tier { case core, mid, far }

    init(_ ctx: DecorContext) { self.ctx = ctx }

    func tier(_ r: BuildingRecord) -> Tier {
        let c = r.center
        let d = length(c - Self.heart)
        if d < 150 { return .core }
        if d < 360 || length(c - Self.riverside) < 240 { return .mid }
        return .far
    }

    func run() {
        riversideGround()
        heartSets()
        shopStrips()
        roadScenes()
        scatterFights()
        streetFurniture()
        for r in ctx.buildings {
            switch r.purpose {
            case .apartment:
                furnishApartment(r)
            case .house:
                if let k = shops[r.id] {
                    furnishShop(r, k)
                } else {
                    let t = tier(r)
                    furnishHouse(r, t)
                    houseProps(r)
                    yard(r, t)
                }
            default:
                ctx.plainFurniture(r)
            }
        }
        outdoorLoot()
        showcases()
    }


    // MARK: loot

    /// A few loot spots out in the open, by the places people will fight round.
    func outdoorLoot() {
        var placed = 0
        for (label, at) in notes where label != "riverside parking" && label != "I-35 roadblock" && placed < 44 {
            for _ in 0..<8 {
                let x = at.x + ctx.rng.range(-6, 6), z = at.y + ctx.rng.range(-6, 6)
                let p = ctx.outdoors(x, z, turn: 0)
                if p.reserve(-0.7, 0.7, -0.7, 0.7) {
                    p.loot(0, 0, tier: label == "construction site" || label == "ball field" ? 2 : 1)
                    placed += 1
                    break
                }
            }
        }
    }

    // MARK: pictures

    /// A picture from a corner of a room, looking at the far corner.
    func inside(_ r: BuildingRecord, floor: Int, part: Int = 0, _ label: String) {
        guard let room = r.room(floor: floor, part: part) else { return }
        let rr = room.rect
        ctx.showcase(r.world(rr.a0 + 0.8, rr.b0 + 0.8, room.y + 1.6), looking: r.world(rr.a1 - 1, rr.b1 - 1, room.y + 0.7), label)
    }

    func showcases() {
        func look(_ label: String, _ at: float2, dist: Float = 26, up: Float = 13) {
            let g = ctx.ground(at.x, at.y)
            // From the side that has open ground to stand over.
            for dir in [float2(0.3, 1), float2(-0.3, 1), float2(1, 0.3), float2(-1, 0.3), float2(0.3, -1), float2(-1, -0.3), float2(1, -0.3)] {
                let e = at + normalize(dir) * dist
                if ctx.space.at(e.x, e.y) == 0 || ctx.space.at(e.x, e.y) == 1 {
                    ctx.showcase(float3(e.x, g + up, e.y), looking: float3(at.x, g + 1, at.y), label)
                    return
                }
            }
            ctx.showcase(float3(at.x, g + up + 14, at.y + 14), looking: float3(at.x, g, at.y), label)
        }
        func air(_ label: String, _ at: float2, up: Float, back: Float) {
            let g = ctx.ground(at.x, at.y)
            ctx.showcase(float3(at.x, g + up, at.y + back), looking: float3(at.x, g, at.y), label)
        }
        air("Riverside from above", Self.riverside + float2(0, 10), up: 95, back: 85)
        air("Travis Heights from above", Self.heart, up: 120, back: 110)
        air("Oltorf shops from above", float2(560, 1300), up: 60, back: 55)
        // From the air: Riverside's strip, the pool court, the park in the middle.
        let wanted = ["apartment pool", "riverside court", "ball field", "playground", "food truck patio", "construction site", "public pool", "I-35 roadblock"]
        for w in wanted {
            if let n = notes.first(where: { $0.0 == w }) { look(w, n.1) }
        }
        // Down at street level in the middle of the neighbourhood.
        if let n = notes.first(where: { $0.0 == "street scene" }) { look("Travis Heights street scene", n.1, dist: 13, up: 1.8) }
        if let n = notes.first(where: { $0.0 == "cover pocket" }) { look("Travis Heights back lawn cover", n.1, dist: 14, up: 1.8) }
        // Down on the pavement at the shops.
        if let (k, r) = shopRecs.first(where: { $0.0 == .cafe }) ?? shopRecs.first, let d = door(of: r, nearestTo: nearestMainRoad(r.center)) {
            let out = normalize(float2(d.x, d.z) - r.center)
            let eye = float2(d.x, d.z) + out * 12
            ctx.showcase(float3(eye.x, ctx.ground(eye.x, eye.y) + 1.7, eye.y), looking: float3(d.x, d.y + 1.5, d.z), "Oltorf shop front \(k)")
        }
        if let (k, r) = shopRecs.first(where: { $0.0 == .store }) { inside(r, floor: 0, "corner store \(k)") }
        if let r = ctx.buildings.first(where: { $0.purpose == .house && tier($0) == .core && shops[$0.id] == nil }) { inside(r, floor: 0, "Travis Heights living room") }
        if let r = ctx.buildings.first(where: { $0.purpose == .house && tier($0) == .mid && $0.floors.count == 2 && shops[$0.id] == nil }) {
            inside(r, floor: 0, "Bungalow ground floor")
            inside(r, floor: 1, "Bungalow bedroom upstairs")
        }
        if let r = ctx.buildings.first(where: { $0.purpose == .house && tier($0) == .far && shops[$0.id] == nil }) { inside(r, floor: 0, "Far house") }
        if let r = ctx.buildings.first(where: { $0.purpose == .apartment }) {
            inside(r, floor: 0, "Riverside apartment ground floor")
            let g = r.world(r.inner.a0 + 2, r.inner.b0 + 2, r.roofY + 1.7)
            ctx.showcase(g, looking: r.world(r.inner.a1 - 2, r.inner.b1 - 2, r.roofY + 1.0), "Riverside roof")
        }
    }

    // MARK: helpers

    /// A random free square somewhere in `area` (`half` m each way), or nil.
    func openSpot(_ area: WRect, half: Float, tries: Int = 60) -> float2? {
        for _ in 0..<tries {
            let x = ctx.rng.range(area.x0, area.x1), z = ctx.rng.range(area.z0, area.z1)
            if !ctx.inSection(x, z) { continue }
            if ctx.space.isClear(WRect(x - half, x + half, z - half, z + half), y: 0) { return float2(x, z) }
        }
        return nil
    }

    func withRoads(_ body: () -> Void) {
        let was = ctx.space.allowRoad
        ctx.space.allowRoad = true
        body()
        ctx.space.allowRoad = was
    }

    func note(_ label: String, _ at: float2, _ n: Int) {
        if n > 0 { notes.append((label, at)) }
    }

    func region(_ c: float2, _ r: Float) -> WRect { WRect(c.x - r, c.x + r, c.y - r, c.y + r) }

    // MARK: Riverside: the apartment strip along Riverside Drive

    func riversideGround() {
        let apts = ctx.buildings.filter { $0.purpose == .apartment }
        // Behind each building: a pool court or a parking lot; in front, along the river side, lots for the cars.
        for r in apts {
            let f = r.footprint
            let northRow = r.center.y < 525
            let backZ0 = northRow ? f.z0 - 24 : f.z1 + 4
            let backZ1 = northRow ? f.z0 - 4 : f.z1 + 24
            let rect = WRect(f.x0 + 2, f.x1 - 2, backZ0, backZ1)
            if northRow {
                // The strip between Riverside Drive and the block: parking.
                note("riverside parking", f.center + float2(0, -14), KitVehicles.parkingLot(ctx, area: WRect(f.x0 - 4, f.x1 + 4, backZ0, backZ1), fill: 0.55, maxVehicles: 22))
            } else if ctx.rng.chance(0.55) {
                note("apartment pool", f.center + float2(0, 12), KitYard.poolCourt(ctx, rect: WRect(f.center.x - 11, f.center.x + 11, f.z1 + 5, f.z1 + 18)))
            } else {
                _ = KitVehicles.parkingLot(ctx, area: rect, fill: 0.5, maxVehicles: 20)
            }
        }
        // The long lawn south of the south block: an open fight with cover, courts and a pocket park.
        let lawn = WRect(210, 1000, 568, 636)
        for _ in 0..<7 {
            if let c = openSpot(lawn, half: 6) { note("riverside cover", c, KitCover.cluster(ctx, at: c, radius: 8, density: 0.8, style: .urban)) }
        }
        for _ in 0..<3 {
            if let at = KitPark.findSpot(ctx, in: lawn, u: -7...7, v: -0.8...20.8) { note("riverside court", at, KitPark.courtYard(ctx, at: at)) }
        }
        for _ in 0..<4 {
            if let c = openSpot(lawn, half: 8) { _ = KitPark.picnicGrove(ctx, at: c, radius: 8) }
        }
        for _ in 0..<2 {
            if let c = openSpot(lawn, half: 10) { _ = KitPark.playground(ctx, at: c, radius: 9) }
        }
        if let c = openSpot(lawn, half: 14) { note("construction site", c, KitCover.constructionSite(ctx, rect: WRect(c.x - 14, c.x + 14, c.y - 12, c.y + 12))) }
        for _ in 0..<2 {
            if let at = KitPark.findSpot(ctx, in: lawn, u: -8.5...8.5, v: 0...9.5) { _ = KitPark.foodTruckPatio(ctx, at: at, turn: 0, tables: 4, bay: true, truck: { KitVehicles.foodTruck($0) }) }
        }
        // The bus stops on Riverside Drive.
        withRoads {
            var x: Float = 260
            while x < 980 {
                _ = KitStreet.busStop(ctx, at: float2(x, 482), toward: float2(0, -1))
                x += 230
            }
        }
    }

    // MARK: the middle of Travis Heights

    func heartSets() {
        let around = WRect(Self.heart.x - 260, Self.heart.x + 260, Self.heart.y - 130, Self.heart.y + 130)
        // A park with a ball field, courts and picnics.
        if let at = KitPark.findSpot(ctx, in: around, u: -11...11, v: -2...20) { note("ball field", at, KitPark.ballfield(ctx, at: at)) }
        for _ in 0..<2 {
            if let at = KitPark.findSpot(ctx, in: around, u: -7...7, v: -0.8...20.8) { note("basketball court", at, KitPark.courtYard(ctx, at: at, turn: 0)) }
        }
        for _ in 0..<3 {
            if let c = openSpot(around, half: 10) { note("playground", c, KitPark.playground(ctx, at: c, radius: 9)) }
        }
        for _ in 0..<3 {
            if let c = openSpot(around, half: 9) { note("picnic grove", c, KitPark.picnicGrove(ctx, at: c, radius: 9)) }
        }
        if let c = openSpot(around, half: 9) { note("fountain garden", c, KitPark.fountainGarden(ctx, at: c, radius: 8)) }
        if let at = KitPark.findSpot(ctx, in: around, u: -4.5...4.5, v: 0...12) { note("barbecue pavilion", at, KitPark.barbecueArea(ctx, at: at)) }
        for _ in 0..<3 {
            if let at = KitPark.findSpot(ctx, in: around, u: -8.5...8.5, v: 0...9.5) {
                note("food truck patio", at, KitPark.foodTruckPatio(ctx, at: at, turn: ctx.rng.int(4), tables: 5, bay: true, truck: { KitVehicles.foodTruck($0) }))
            }
        }
        // A lot with something being built, and a junk lot.
        if let c = openSpot(around, half: 12) { note("construction site", c, KitCover.constructionSite(ctx, rect: WRect(c.x - 12, c.x + 12, c.y - 11, c.y + 11))) }
        if let c = openSpot(around, half: 10) { note("wrecks", c, KitCover.wreckField(ctx, at: c, radius: 9)) }
        if let c = openSpot(around, half: 10) { note("public pool", c, KitYard.poolCourt(ctx, rect: WRect(c.x - 11, c.x + 11, c.y - 7, c.y + 7))) }
        for _ in 0..<14 {
            if let c = openSpot(around, half: 5) { note("cover pocket", c, KitCover.cluster(ctx, at: c, radius: 8, density: 0.8, style: [.urban, .mixed, .junk][ctx.rng.int(3)])) }
        }
        for _ in 0..<6 {
            if let c = openSpot(around, half: 5) { _ = KitVehicles.carCluster(ctx, at: c, radius: 7, count: 3) }
        }
    }

    // MARK: houses turned into businesses along the main roads

    func shopStrips() {
        // (is it a line of constant z?, the coordinate, extent along it)
        let roads: [(Bool, Float, Float, Float, Float)] = [(true, 1300, 150, 1900, 0.3), (true, 1900, 150, 1900, 0.12), (false, 560, 600, 1980, 0.2), (false, 1500, 480, 1980, 0.15)]
        for r in ctx.buildings where r.purpose == .house {
            let c = r.center
            for (alongX, line, lo, hi, p) in roads {
                let along = alongX ? c.x : c.y, across = alongX ? c.y : c.x
                guard along > lo, along < hi, abs(across - line) < 38 else { continue }
                let near = alongX && line == 1300 && along > 300 && along < 850
                if ctx.rng.chance(near ? 0.7 : p) {
                    shops[r.id] = ShopKind.allCases[ctx.rng.int(ShopKind.allCases.count)]
                }
                break
            }
        }
        // The kerb in front of the busiest stretch of Oltorf: parked cars, a bus stop, benches and bins.
        withRoads {
            for side: Float in [-1, 1] {
                _ = KitVehicles.curbParking(ctx, from: float2(300, 1300 + side * 7.4), to: float2(860, 1300 + side * 7.4), density: 0.45, reverse: side > 0)
            }
        }
        for side: Float in [-1, 1] {
            _ = KitStreet.dressSidewalk(ctx, from: float2(300, 1300 + side * 10.5), to: float2(860, 1300 + side * 10.5), density: 1.2)
        }
        withRoads {
            _ = KitStreet.busStop(ctx, at: float2(450, 1291), toward: float2(0, 1))
            _ = KitStreet.busStop(ctx, at: float2(700, 1309), toward: float2(0, -1))
        }
    }

    func door(of r: BuildingRecord, nearestTo p: float2) -> float3? {
        r.doors.min { length(float2($0.x, $0.z) - p) < length(float2($1.x, $1.z) - p) }
    }

    func furnishShop(_ r: BuildingRecord, _ k: ShopKind) {
        shopRecs.append((k, r))
        let ground = r.floors[0]
        for (i, rect) in r.rooms(ground).enumerated() {
            let room = DecorRoom(record: r, floor: ground, rect: rect)
            clearDoors(room)
            if i == 1 { KitIndustrial.furnishStockroom(room, ctx); continue }
            switch k {
            case .store: _ = KitShop.furnishGeneralStore(room, ctx)
            case .boutique: _ = KitShop.furnishBoutique(room, ctx)
            case .gift: _ = KitShop.furnishGiftShop(room, ctx)
            case .market: _ = KitShop.furnishMarket(room, ctx)
            case .cafe: KitKitchen.furnishRestaurant(room, ctx)
            case .bar: KitNightlife.furnishBar(room, ctx)
            }
        }
        for f in r.floors.dropFirst() {
            for rect in r.rooms(f) {
                let room = DecorRoom(record: r, floor: f, rect: rect)
                clearDoors(room)
                bedCorner(room, rich: false)
            }
        }
        shopFront(r, k)
        r.furnished = true
    }

    /// Signs on the wall and goods or tables on the ground outside the door that faces the road.
    func shopFront(_ r: BuildingRecord, _ k: ShopKind) {
        guard let d = door(of: r, nearestTo: nearestMainRoad(r.center)) else { return }
        let turn = Placer.turn(facing: normalize(float2(d.x, d.z) - r.center))
        // A placer right on the wall (no area: it only hangs signs).
        let wall = Placer(ctx.b, origin: d, facing: turn, area: nil, interior: false, ctx: ctx)
        let brand = ctx.rng.int(6)
        _ = KitShop.wallSign(wall, width: 3.0, height: 0.6, y: 2.5, brand: brand, style: ctx.rng.int(2))
        _ = KitShop.bladeSign(wall.moved(2.4, 0), y: 2.5, brand: (brand + 1) % 6)
        let out = wall.forward, side = wall.right
        func at(_ u: Float, _ v: Float) -> Placer {
            let x = d.x + side.x * u + out.x * v, z = d.z + side.y * u + out.y * v
            return ctx.outdoors(x, z, turn: turn)
        }
        switch k {
        case .store, .market:
            _ = KitShop.vendingMachine(at(-2.4, 1.6), brand: brand)
            _ = KitShop.spinnerRack(at(2.4, 1.6), brand: brand)
        case .boutique, .gift:
            _ = KitShop.clothesRack(at(-2.2, 1.6))
            _ = KitShop.clothesRack(at(-3.6, 1.6))
            _ = KitShop.saleBin(at(2.4, 1.6), width: 1.4)
        case .cafe:
            _ = KitKitchen.arrangePatioDining(ctx, x: d.x + out.x * 2.0, z: d.z + out.y * 2.0, width: 9, depth: 4, turn: turn)
        case .bar:
            _ = KitNightlife.furnishDoorQueue(ctx, x: d.x + out.x * 1.8 - side.x * 0.5, z: d.z + out.y * 1.8 - side.y * 0.5, turn: turn)
        }
        _ = KitShop.aFrameSign(at(-4.2, 2.6))
    }

    /// The point on the main road nearest a house (Oltorf, Ben White, I-35 or Pleasant Valley).
    func nearestMainRoad(_ c: float2) -> float2 {
        let cands = [float2(c.x, 1300), float2(c.x, 1900), float2(560, c.y), float2(1500, c.y)]
        return cands.min { length($0 - c) < length($1 - c) }!
    }

    // MARK: roads

    func roadScenes() {
        withRoads {
            // I-35 south of the river: a roadblock at the bridge head and stalled traffic further on.
            note("I-35 roadblock", float2(560, 660), KitVehicles.policeBlockade(ctx, from: float2(540, 660), to: float2(580, 660)))
            for z: Float in [900, 1180, 1500, 1800] {
                _ = KitVehicles.carCluster(ctx, at: float2(560, z + ctx.rng.range(-30, 30)), radius: 14, count: 9)
            }
            // Pleasant Valley.
            for z: Float in [800, 1250, 1700] {
                _ = KitVehicles.carCluster(ctx, at: float2(1500, z), radius: 9, count: 5)
            }
        }
    }

    // MARK: cover in the open

    func scatterFights() {
        // Out in the back lawns: small fight pockets, thinning out with distance from the middle.
        let all = WRect(160, 2000, 640, 1980)
        for _ in 0..<60 {
            guard let c = openSpot(all, half: 5) else { continue }
            let d = length(c - Self.heart)
            if d < 150 { continue }
            if d > 380 && ctx.rng.chance(0.4) { continue }
            switch ctx.rng.int(5) {
            case 0: _ = KitYard.cluster(ctx, at: c, radius: 7)
            case 1: _ = KitVehicles.carCluster(ctx, at: c, radius: 7, count: 3)
            case 2: _ = KitCover.cluster(ctx, at: c, radius: 7, density: 0.7, style: .junk)
            default: _ = KitCover.cluster(ctx, at: c, radius: 7, density: 0.7, style: .urban)
            }
        }
    }

    // MARK: streets

    func streetFurniture() {
        // Cars parked along the kerbs: Riverside's apartment street, and the streets round the middle.
        withRoads {
            for side: Float in [-1, 1] {
                _ = KitVehicles.curbParking(ctx, from: float2(215, 528 + side * 3.9), to: float2(1000, 528 + side * 3.9), density: 0.35, reverse: side > 0)
            }
            for z: Float in [840, 936, 1032, 1128] {
                for side: Float in [-1, 1] {
                    _ = KitVehicles.curbParking(ctx, from: float2(Self.heart.x - 230, z + side * 3.9), to: float2(Self.heart.x + 230, z + side * 3.9), density: 0.22, reverse: side > 0)
                }
            }
        }
        // Little street scenes on open corners: a newsstand, a market, a rest stop, a transit stop.
        let around = WRect(Self.heart.x - 230, Self.heart.x + 230, Self.heart.y - 160, Self.heart.y + 160)
        for theme in [0, 1, 2, 4, 1, 3] {
            if let c = openSpot(around, half: 5) { note("street scene", c, KitStreet.cluster(ctx, at: c, radius: 7, theme: theme)) }
        }
        // The corners of the crossings round the middle: signals, hydrants, news boxes, bins.
        for x: Float in [190, 450, 710] {
            var z: Float = 648
            while z < 1900 {
                if length(float2(x, z) - Self.heart) < 230 {
                    for (sx, sz) in [(Float(-1), Float(-1)), (1, -1), (-1, 1), (1, 1)] where ctx.rng.chance(0.6) {
                        withRoads { _ = KitStreet.streetCorner(ctx, at: float2(x + sx * 7.5, z + sz * 7.5), toward: float2(-sx, -sz)) }
                    }
                }
                z += 96
            }
        }
        // Poles along the east-west streets near the middle; mailboxes and the odd hydrant along the verges.
        var z: Float = 648
        while z < 1900 {
            if abs(z - Self.heart.y) < 260 {
                _ = KitStreet.utilityLine(ctx, from: float2(Self.heart.x - 260, z + 6.5), to: float2(Self.heart.x + 260, z + 6.5), spacing: 40)
            }
            z += 96
        }
    }

    // MARK: houses

    /// Whether a wall of a room is a wall of the building (so it may have windows).
    func isOuter(_ room: DecorRoom, _ w: DecorRoom.Wall) -> Bool {
        let i = room.record.inner, r = room.rect
        switch w {
        case .a0: return abs(r.a0 - i.a0) < 0.3
        case .a1: return abs(r.a1 - i.a1) < 0.3
        case .b0: return abs(r.b0 - i.b0) < 0.3
        case .b1: return abs(r.b1 - i.b1) < 0.3
        }
    }

    /// Keeps a wide, deep patch inside every outside door free, so whoever comes in can turn either way.
    func clearDoors(_ room: DecorRoom) {
        let r = room.record, i = r.inner
        // And a wider berth round the stairs than the kits' own, whatever the floor.
        if let z = r.stairZone { room.area.claim(r.worldRect(DRect(z.a0 - 1.5, z.a1 + 1.5, z.b0 - 1.8, z.b1 + 1.8)), y: room.y) }
        guard room.isGroundFloor else { return }
        for d in r.doors {
            let l = r.local(d)
            let rect: DRect
            if abs(l.y - i.b0) < 0.8 { rect = DRect(l.x - 2.1, l.x + 2.1, i.b0, i.b0 + 3.8) }
            else if abs(l.y - i.b1) < 0.8 { rect = DRect(l.x - 2.1, l.x + 2.1, i.b1 - 3.8, i.b1) }
            else if abs(l.x - i.a0) < 0.8 { rect = DRect(i.a0, i.a0 + 3.8, l.y - 2.1, l.y + 2.1) }
            else { rect = DRect(i.a1 - 3.8, i.a1, l.y - 2.1, l.y + 2.1) }
            room.area.claim(r.worldRect(rect), y: room.y)
        }
    }

    /// Tries a piece against each of the walls, at a few spots along them, until one fits; returns where it went.
    @discardableResult
    func put(_ room: DecorRoom, _ walls: [DecorRoom.Wall], ts: [Float] = [0.5, 0.2, 0.8, 0.35, 0.65], _ build: (Placer) -> Bool) -> Placer? {
        for w in walls {
            for t in ts {
                let p = ctx.placer(room, wall: w, at: t)
                if build(p) { return p }
            }
        }
        return nil
    }

    func walls(ends: Bool) -> [DecorRoom.Wall] {
        var w: [DecorRoom.Wall] = ends ? [.a0, .a1, .b0, .b1] : [.b0, .b1, .a0, .a1]
        if ctx.rng.chance(0.5) { w.swapAt(0, 1) }
        return w
    }

    func livingCorner(_ room: DecorRoom, rich: Bool, ws: [DecorRoom.Wall]? = nil) {
        let tint = Mini.fabrics[ctx.rng.int(Mini.fabrics.count)]
        let ws = ws ?? walls(ends: true)
        var sofaP: Placer?
        if rich {
            let accent = KitHome.accents[ctx.rng.int(KitHome.accents.count)]
            sofaP = put(room, ws) { KitHome.sofa($0, seats: 2, tint: tint, accent: accent, gap: 0.3) }
        } else {
            sofaP = put(room, ws) { Mini.sofa($0, tint: tint) }
        }
        if let p = sofaP {
            let q = p.moved(0, 1.45)
            if rich { _ = KitHome.coffeeTable(q.turned(2), gap: 0.05) } else {
                Mini.rug(p.moved(0, 0.95), w: 2.4, d: 2.0, tint: [KitHome.blush, KitHome.denim, KitHome.sand, KitHome.rust][ctx.rng.int(4)])
                _ = Mini.table(q, w: 1.0, d: 0.55, h: 0.42)
            }
            if rich { _ = KitHome.rug(p.moved(0, 0.9), width: 2.4, depth: 1.8, style: .border, tint: KitHome.blush, accent: KitHome.navy) }
        }
        let others = Array(ws.reversed())
        if rich { put(room, others) { KitHome.tvStand($0, width: 1.3, gap: 0.3) } } else {
            put(room, others) { Mini.tv($0) }
            put(room, ws) { Mini.table($0, w: 1.0, d: 0.35, h: 1.05, mat: .wood, tint: 0) }
        }
        if rich { put(room, others) { KitHome.armchair($0, tint: tint, gap: 0.3) } }
        if rich && ctx.rng.chance(0.5) {
            let size = 1.0 + ctx.rng.float() * 0.5
            put(room, ws) { KitHome.pottedPlant($0, size: size) }
        }
    }

    func bedCorner(_ room: DecorRoom, rich: Bool, ws: [DecorRoom.Wall]? = nil) {
        let blanket = Mini.blankets[ctx.rng.int(Mini.blankets.count)]
        let ws = ws ?? walls(ends: true)
        let bedP: Placer?
        if rich { bedP = put(room, ws) { KitHome.bed($0, size: .double, blanket: blanket, gap: 0.3) } }
        else { bedP = put(room, ws) { Mini.bed($0, blanket: blanket) } }
        if let p = bedP, rich {
            _ = KitHome.nightstand(p.moved(-1.15, 0), gap: 0.05)
            _ = KitHome.nightstand(p.moved(1.15, 0), gap: 0.05)
        }
        if rich { put(room, ws) { KitHome.dresser($0, width: 1.1, mirror: false, gap: 0.3) } } else { put(room, ws) { Mini.dresser($0) } }
    }

    func kitchenCorner(_ room: DecorRoom, ws: [DecorRoom.Wall]? = nil) {
        let ws = ws ?? walls(ends: true)
        let tint = [UInt8(0), 12, 41, 39][ctx.rng.int(4)]
        if let p = put(room, ws, { Mini.kitchen($0, w: 2.6, tint: tint) }) {
            _ = Mini.diner(p.moved(0, 1.5))
        }
    }

    func furnishHouse(_ r: BuildingRecord, _ t: Tier) {
        let rich = t != .far
        let ground = r.floors[0]
        let rooms = r.rooms(ground)
        for (i, rect) in rooms.enumerated() {
            let room = DecorRoom(record: r, floor: ground, rect: rect)
            clearDoors(room)
            if t == .core {
                KitHome.furnishHome(room, ctx, lean: true)
                continue
            }
            if rooms.count == 2 {
                if i == 0 { livingCorner(room, rich: rich) } else { kitchenCorner(room); if r.floors.count == 1 { bedCorner(room, rich: rich) } }
            } else {
                livingCorner(room, rich: rich)
                kitchenCorner(room)
                if r.floors.count == 1 { bedCorner(room, rich: rich) }
            }
        }
        for f in r.floors.dropFirst() {
            for rect in r.rooms(f) {
                let room = DecorRoom(record: r, floor: f, rect: rect)
                clearDoors(room)
                if t == .core { KitHome.furnishBedroom(room, ctx, lean: true) } else { bedCorner(room, rich: rich) }
            }
        }
        r.furnished = true
    }

    /// Bins, an air conditioner and the like against the outside of a house: props, which cost no boxes.
    func houseProps(_ r: BuildingRecord) {
        let i = r.inner
        var doorsA: [Float] = []
        for d in r.doors { doorsA.append(r.local(d).x) }
        func spot(_ a: Float, _ b: Float) -> Placer {
            let w = r.world(a, b, 0)
            return ctx.outdoors(w.x, w.z, turn: 0)
        }
        // An air conditioner on a long wall, away from the doors.
        if ctx.rng.chance(0.5) {
            let a = ctx.rng.range(i.a0 + 2, i.a1 - 2)
            if !doorsA.contains(where: { abs($0 - a) < 2.6 }) {
                let back = ctx.rng.chance(0.5)
                let b = back ? i.b1 + 0.9 : i.b0 - 0.9
                let q = spot(a, b)
                q.prop("exterior_aircon_unit", 0, 0, y: 0.04, yaw: back ? 0 : .pi, scale: 0.9)
            }
        }
        // The bins by the end wall.
        if ctx.rng.chance(0.55) {
            let end = ctx.rng.chance(0.5)
            let a = end ? i.a1 + 1.6 : i.a0 - 1.6
            let b = ctx.rng.range(i.b0 + 1.5, i.b1 - 1.5)
            let q = spot(a, b)
            if q.fits(-0.5, 0.5, -0.5, 0.5) {
                q.prop("metal_trash_can", 0, 0, y: 0.02, yaw: ctx.rng.range(0, 6.28), scale: 0.9, solid: float3(0.5, 0.85, 0.5))
                if ctx.rng.chance(0.4) { q.prop("trashbag", 0.6, 0.1, y: 0.02, yaw: ctx.rng.range(0, 6.28)) }
            }
        }
        // A pot or two by the door.
        if ctx.rng.chance(0.35), let d = r.doors.first {
            let out = normalize(float2(d.x, d.z) - r.center)
            let side = float2(-out.y, out.x)
            let at = float2(d.x, d.z) + out * 0.8 + side * 1.4
            ctx.outdoors(at.x, at.y, turn: 0).prop("planter_pot_clay", 0, 0, y: 0.02)
        }
    }

    /// The ground round a house: a full yard in the middle of things, a thin one further out.
    func yard(_ r: BuildingRecord, _ t: Tier) {
        switch t {
        case .core: _ = KitYard.dressHouseYard(ctx, house: r, density: 0.6)
        case .mid: if ctx.rng.chance(0.6) { _ = KitYard.dressHouseYard(ctx, house: r, density: 0.3) }
        case .far: if ctx.rng.chance(0.07) { _ = KitYard.dressHouseYard(ctx, house: r, density: 0.15) }
        }
    }

    // MARK: apartments

    /// Splits a room along its length into cells of about `target` metres.
    func cells(_ rect: DRect, target: Float = 7.5) -> [DRect] {
        let n = Swift.max(1, Int((rect.width / target).rounded()))
        let w = rect.width / Float(n)
        return (0..<n).map { DRect(rect.a0 + Float($0) * w, rect.a0 + Float($0 + 1) * w, rect.b0, rect.b1) }
    }

    func furnishApartment(_ r: BuildingRecord) {
        for f in r.floors {
            for rect in r.rooms(f) {
                let cs = cells(rect)
                for (ci, c) in cs.enumerated() {
                    let room = DecorRoom(record: r, floor: f, rect: c)
                    clearDoors(room)
                    // Only the real walls: the long walls, and an end wall where the cell really meets one.
                    var ws: [DecorRoom.Wall] = [.b0, .b1]
                    if ci == 0 { ws.append(.a0) }
                    if ci == cs.count - 1 { ws.append(.a1) }
                    let rich = f.index == 0
                    if f.index == 0 && ci == cs.count / 2 && abs(rect.b0 - r.inner.b0) < 0.3 {
                        KitOffice.furnishReception(room, ctx)
                        continue
                    }
                    switch (ci + f.index) % 3 {
                    case 0: livingCorner(room, rich: rich, ws: ws); kitchenCorner(room, ws: ws)
                    case 1: bedCorner(room, rich: rich, ws: ws); livingCorner(room, rich: false, ws: ws)
                    default: bedCorner(room, rich: rich, ws: ws); kitchenCorner(room, ws: ws)
                    }
                }
            }
        }
        if let roof = DecorRoof(record: r), r.hasFlatRoofAccess {
            KitRooftop.dressRoof(roof, ctx)
            // A prize for whoever holds the roof.
            for _ in 0..<8 {
                let p = ctx.placer(roof, u: ctx.rng.range(0.15, 0.85), v: ctx.rng.range(0.2, 0.8))
                if p.reserve(-0.6, 0.6, -0.6, 0.6) { p.loot(0, 0, tier: 2); break }
            }
        }
        KitRooftop.dressFacade(r, ctx, amount: 0.6)
        r.furnished = true
    }
}
