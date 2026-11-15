import Foundation
import simd

/// Hill Country's decorating: a section for each of its twelve places (`HillPlan.places`, in order) and one for the
/// wild ground between them. Every building is furnished from the kits by what it is (its tag): a courthouse gets a
/// lobby, a chamber and a library, a barn a workshop, a cabin a home, a dance hall a music venue. Each place is then
/// dressed with its own things (pens and hay at the ranch, a pool at the lodge, campsites and kayaks at Blue Hole),
/// and the ground between gets cover along the roads and trails: stone walls, outcrops, hay, old cars.
enum HillCountryDecor {
    static var wilds: Int { HillPlan.places.count }

    /// Makes these the sections the decorating pass, the facades and the tools go by, for this map.
    static func install() {
        let places = HillPlan.places
        let index: (Float, Float) -> Int = { x, z in
            var best = places.count
            var bestD = Float.greatestFiniteMagnitude
            for (i, p) in places.enumerated() {
                let d = length(float2(x, z) - p.center) / (p.radius * 1.15)
                if d < 1 && d < bestD {
                    bestD = d
                    best = i
                }
            }
            return best
        }
        var bounds = places.map { p in WRect(p.center.x - p.radius * 1.15, p.center.x + p.radius * 1.15, p.center.y - p.radius * 1.15, p.center.y + p.radius * 1.15) }
        bounds.append(WRect(-HillLand.half, HillLand.half, -HillLand.half, HillLand.half))
        DecorSections.custom = DecorMapSections(all: (0...places.count).map { HillSection(index: $0) }, index: index, bounds: bounds,
                                                playable: HillCountryGenerator.playable, liveSections: [0], billboardSections: [], graffitiSection: -1)
    }
}

struct HillSection: DecorSectionPlan {
    let index: Int
    var name: String { index < HillPlan.places.count ? HillPlan.places[index].name : "Hill Country" }

    func decorate(_ ctx: DecorContext) {
        HillDecorator(ctx, index).run()
    }
}

private final class HillDecorator {
    let ctx: DecorContext
    let index: Int
    var rng: SplitMix

    init(_ ctx: DecorContext, _ index: Int) {
        self.ctx = ctx
        self.index = index
        rng = SplitMix(0x4111_DEC0 &+ UInt64(index) &* 7919)
    }

    var b: CityBuilder { ctx.b }
    func g(_ x: Float, _ z: Float) -> Float { ctx.ground(x, z) }

    func run() {
        for r in ctx.buildings { furnish(r) }
        switch index {
        case 0: town()
        case 1: radioRidge()
        case 2: lodge()
        case 3: quarry()
        case 4: ranch()
        case 5: dam()
        case 6: deerCamp()
        case 7: blueHole()
        case 8: bridge()
        case 9: crossing()
        case 10: kiln()
        case 11: winery()
        default: wilds()
        }
        if index < HillPlan.places.count {
            let p = HillPlan.places[index]
            // Something to hide behind in the open parts of every place, and a little loot about.
            for k in 0..<6 {
                let a = Float(k) / 6 * 2 * .pi + rng.range(0, 0.6)
                let c = p.center + float2(cos(a), sin(a)) * p.radius * rng.range(0.45, 0.85)
                if k % 2 == 0 { outcrop(c, spread: 3.5) } else { _ = KitCover.cluster(ctx, at: c, radius: 5, density: 0.6, style: index == 3 ? .construction : .junk) }
            }
            for _ in 0..<5 { loot(near: p.center + float2(rng.range(-p.radius, p.radius), rng.range(-p.radius, p.radius)) * 0.6, radius: 8, tier: 1) }
        }
    }

    // MARK: furnishing

    /// Each room by what the building is.
    func furnish(_ r: BuildingRecord) {
        let tag = r.spec.tag
        let rooms = r.allRooms
        for (i, room) in rooms.enumerated() {
            let f = room.floor.index
            switch tag {
            case "courthouse":
                if f == 0 { KitCivic.furnishLobby(room, ctx) } else if f == 1 { KitCivic.furnishChamber(room, ctx) } else if i % 2 == 0 { KitCivic.furnishLibrary(room, ctx) } else { KitOffice.furnishPrivateOffice(room, ctx) }
            case "bank":
                if f == 0 { KitCivic.furnishWaitingRoom(room, ctx) } else { KitOffice.furnishPrivateOffice(room, ctx) }
            case "church":
                KitCivic.furnishChamber(room, ctx)
            case "observatory", "visitor center":
                if f == 0 { KitCivic.furnishMuseum(room, ctx) } else { KitCivic.furnishLibrary(room, ctx) }
            case "transmitter", "control house":
                if i % 2 == 0 { KitOffice.furnishServerRoom(room, ctx) } else { KitOffice.furnishOpenOffice(room, ctx) }
            case "quarry office":
                if f == 0 { KitOffice.furnishReception(room, ctx) } else { KitOffice.furnishOpenOffice(room, ctx) }
            case "general store", "trading post", "gas station", "camp store", "lodge store", "feed store", "scale house":
                if f == 0 { _ = KitShop.furnishGeneralStore(room, ctx) } else { KitIndustrial.furnishStockroom(room, ctx) }
            case "cafe":
                if i % 2 == 0 { KitKitchen.furnishRestaurant(room, ctx) } else { KitKitchen.furnishRestaurantKitchen(room, ctx) }
            case "dance hall":
                if i % 2 == 0 { KitNightlife.furnishMusicVenue(room, ctx) } else { KitNightlife.furnishBar(room, ctx) }
            case "tasting room":
                KitNightlife.furnishTaproom(room, ctx)
            case "winery":
                if f == 0 { KitIndustrial.furnishWarehouse(room, ctx) } else { KitNightlife.furnishLounge(room, ctx) }
            case "lodge":
                if f == 0 { if i % 2 == 0 { KitHome.furnishLounge(room, ctx) } else { KitKitchen.furnishDiningRoom(room, ctx) } } else { KitHome.furnishBedroom(room, ctx) }
            case "hotel", "motel":
                if f == 0 && i == 0 { KitOffice.furnishReception(room, ctx) } else { KitHome.furnishBedroom(room, ctx) }
            case "bunkhouse", "bunk cabin":
                KitHome.furnishDormitory(room, ctx)
            case "barn", "hay barn", "feed barn", "storage barn", "barrel barn", "equipment shed", "skinning shed", "generator shed":
                if i % 2 == 0 { KitIndustrial.furnishWorkshop(room, ctx) } else { KitIndustrial.furnishWarehouse(room, ctx) }
            case "garage", "shop", "maintenance yard":
                KitIndustrial.furnishGarage(room, ctx)
            case "powerhouse":
                KitIndustrial.furnishHangar(room, ctx)
            case "mill":
                if f == 0 { KitIndustrial.furnishWorkshop(room, ctx) } else { KitIndustrial.furnishStockroom(room, ctx) }
            case "blast shelter", "laundry", "bathhouse":
                KitIndustrial.furnishStockroom(room, ctx)
            default:
                KitHome.furnishHome(room, ctx)
            }
        }
        if r.hasFlatRoofAccess, let roof = DecorRoof(record: r) { KitRooftop.dressRoof(roof, ctx, amount: 0.7) }
        if r.purpose == .shop { KitRooftop.dressFacade(r, ctx, amount: 0.6) }
        if r.purpose == .house && !tag.contains("bath") { _ = KitYard.dressHouseYard(ctx, house: r, density: 0.7) }
        r.furnished = true
    }

    // MARK: helpers

    func isFree(_ x: Float, _ z: Float) -> Bool { ctx.inSection(x, z) && ctx.space.at(x, z) == 0 }

    func loot(near c: float2, radius: Float, tier: Int) {
        guard ctx.lootAdded < ctx.lootBudget else { return }
        for _ in 0..<12 {
            let p = c + float2(rng.range(-radius, radius), rng.range(-radius, radius))
            if isFree(p.x, p.y), isFree(p.x + 0.8, p.y), isFree(p.x, p.y + 0.8), b.terrain.normal(p.x, p.y).y > 0.85 {
                ctx.outdoors(p.x, p.y, turn: 0).loot(0, 0, tier: tier)
                ctx.space.mark(WRect(p.x - 0.9, p.x + 0.9, p.y - 0.9, p.y + 0.9), 4)
                return
            }
        }
    }

    /// Two to four boulders in a loose group, sunk into the slope.
    @discardableResult
    func outcrop(_ c: float2, spread: Float = 4, count: Int? = nil) -> Int {
        let n = count ?? (2 + rng.int(3))
        var placed = 0
        let models: [(String, Float, float3)] = [("fr_rock_a", 4.2, float3(3.3, 1.5, 3.3)), ("fr_rock_b", 6.7, float3(5.2, 2.1, 5.2)),
                                                 ("fr_rock_c", 2.2, float3(1.7, 0.75, 1.7))]
        for _ in 0..<n {
            let p = c + float2(rng.range(-spread, spread), rng.range(-spread, spread))
            let k = rng.int(10) < 4 ? 0 : (rng.int(10) < 3 ? 1 : 2)
            let (name, size, solid) = models[k]
            let sc = rng.range(0.7, 1.05)
            let h = size * 0.5 * sc
            let r = WRect(p.x - h, p.x + h, p.y - h, p.y + h)
            var ok = true
            var sx = r.x0
            while sx <= r.x1 && ok {
                var sz = r.z0
                while sz <= r.z1 {
                    if !isFree(sx, sz) { ok = false; break }
                    sz += 1
                }
                sx += 1
            }
            guard ok else { continue }
            let (lo, hi) = b.groundRange(r.x0, r.x1, r.z0, r.z1)
            guard hi - lo < 2.6 else { continue }
            ctx.space.mark(r.inset(-0.3), 4)
            ctx.outdoors(p.x, p.y, turn: 0).prop(name, 0, 0, y: lo - g(p.x, p.y) - 0.35, yaw: rng.range(0, 6.28), scale: sc, solid: solid)
            placed += 1
        }
        return placed
    }

    /// A dry-stone limestone wall, sunk into the slope.
    @discardableResult
    func stoneWall(_ cx: Float, _ cz: Float, len: Float, alongX: Bool) -> Bool {
        let hx = alongX ? len * 0.5 : 0.35, hz = alongX ? 0.35 : len * 0.5
        let r = WRect(cx - hx, cx + hx, cz - hz, cz + hz)
        let nx = max(1, Int((r.x1 - r.x0) / 0.9)), nz = max(1, Int((r.z1 - r.z0) / 0.9))
        for j in 0...nz {
            for i in 0...nx where !isFree(r.x0 + (r.x1 - r.x0) * Float(i) / Float(nx), r.z0 + (r.z1 - r.z0) * Float(j) / Float(nz)) { return false }
        }
        let (lo, hi) = b.groundRange(r.x0, r.x1, r.z0, r.z1)
        guard hi - lo < 1.2 else { return false }
        ctx.space.mark(r.inset(-0.2), 4)
        b.box(r.x0, r.x1, r.z0, r.z1, lo - 0.5, hi + 1.1, .ashlar, tint: CityTint.limestone, flags: CityBox.solid | CityBox.small)
        ctx.boxesAdded += 1
        return true
    }

    /// Tries a few spots round `c` for something built by `make` (given an outdoor placer facing `turn`).
    @discardableResult
    func place(near c: float2, radius: Float, turn: Int? = nil, tries: Int = 10, _ make: (Placer) -> Bool) -> Bool {
        for k in 0..<tries {
            let p = k == 0 ? c : c + float2(rng.range(-radius, radius), rng.range(-radius, radius))
            guard ctx.inSection(p.x, p.y) else { continue }
            if make(ctx.outdoors(p.x, p.y, turn: turn ?? rng.int(4))) { return true }
        }
        return false
    }

    /// A vehicle parked somewhere near `c`.
    func park(_ kind: KitVehicles.Kind, near c: float2, radius: Float = 6, turn: Int? = nil, color: Int? = nil) {
        let col = color ?? rng.int(8)
        place(near: c, radius: radius, turn: turn) { KitVehicles.build(kind, $0, color: col) }
    }

    /// Cover beside a road or trail every so often: outcrops, stone walls, hay, an old car.
    func roadside(_ route: HillRoute, every: Float, offset: ClosedRange<Float>) {
        var along: Float = rng.range(10, every)
        while Int(along) < route.line.count - 2 {
            let i = Int(along)
            let p = route.line[i], q = route.line[Swift.min(i + 2, route.line.count - 1)]
            let dir = normalize(q - p)
            let side = float2(-dir.y, dir.x) * (rng.chance(0.5) ? 1 : -1)
            let c = p + side * (route.width * 0.5 + rng.range(offset.lowerBound, offset.upperBound))
            if ctx.inSection(c.x, c.y) {
                switch rng.int(5) {
                case 0, 1: outcrop(c, spread: 3)
                case 2: stoneWall(c.x, c.y, len: rng.range(4, 7), alongX: abs(dir.x) > abs(dir.y))
                case 3: place(near: c, radius: 2, turn: abs(dir.x) > abs(dir.y) ? 1 : 0) { KitCover.hayBales($0, length: 3.6, courses: 2) }
                default: place(near: c, radius: 3) { KitCover.carWreck($0, colour: .rust, burnt: false, variant: self.rng.int(3)) }
                }
                if rng.chance(0.3) { loot(near: c, radius: 4, tier: 0) }
            }
            along += every * rng.range(0.7, 1.3)
        }
    }

    // MARK: the places

    func town() {
        // The courthouse's flags and benches round the square, lamps along the walks.
        KitCivic.arrangeFlagPlaza(ctx, x: 20, z: 412, turn: 0)
        for (x, z, t) in [(-10, 360, 0), (50, 360, 0), (-10, 420, 2), (50, 420, 2), (0, 390, 3), (40, 390, 1)] as [(Float, Float, Int)] {
            place(near: float2(x, z), radius: 3, turn: t) { KitStreet.bench($0, length: 1.8) }
        }
        for (x, z) in [(-22, 348), (62, 348), (-22, 432), (62, 432), (20, 350), (20, 430)] as [(Float, Float)] {
            place(near: float2(x, z), radius: 2, turn: 0) { KitStreet.streetLamp($0, height: 4.5, arm: 0.6) }
        }
        // Sidewalks dressed, cars parked along the square.
        _ = KitStreet.dressSidewalk(ctx, from: float2(-28, 324), to: float2(62, 324), density: 0.8)
        _ = KitStreet.dressSidewalk(ctx, from: float2(-44, 344), to: float2(-44, 440), density: 0.6)
        _ = KitVehicles.curbParking(ctx, from: float2(-30, 340), to: float2(66, 340), density: 0.6)
        _ = KitVehicles.curbParking(ctx, from: float2(-30, 440), to: float2(66, 440), density: 0.5)
        _ = KitKitchen.arrangePatioDining(ctx, x: 8, z: 333, width: 12, depth: 3, turn: 0)
        // Pickups at the feed store, a truck at the gas station.
        park(.pickup, near: float2(52, 318), turn: 1)
        park(.pickup, near: float2(50, 302), turn: 1)
        park(.suv, near: float2(55, 430), turn: 0)
        park(.boxTruck, near: float2(30, 470), turn: 1)
        _ = KitVehicles.parkingLot(ctx, area: WRect(-72, -50, 412, 440), fleet: .everyday, fill: 0.5, maxVehicles: 8)
        _ = KitCover.cluster(ctx, at: float2(100, 470), radius: 7, density: 0.7, style: .junk)
        ctx.showcase(float3(-28, g(-28, 446) + 1.8, 446), looking: float3(20, g(20, 390) + 6, 390), "The courthouse square")
    }

    func radioRidge() {
        place(near: float2(-404, -430), radius: 4) { KitRooftop.satelliteDish($0, size: 3) }
        place(near: float2(-425, -430), radius: 4) { KitRooftop.generator($0) }
        place(near: float2(-430, -486), radius: 4) { KitRooftop.waterTank($0, legs: 3) }
        park(.pickup, near: float2(-460, -405), turn: 0)
        park(.van, near: float2(-435, -404), turn: 0)
        _ = KitPark.picnicGrove(ctx, at: float2(-520, -470), radius: 7, tables: 3)
        place(near: float2(-470, -380), radius: 4, turn: 0) { KitPark.trailSign($0) }
        _ = KitCover.cluster(ctx, at: float2(-410, -500), radius: 7, density: 0.8, style: .urban)
        for k in 0..<5 { outcrop(float2(-560 + Float(k) * 50, -430 - Float(k % 2) * 40), spread: 4) }
        stoneWall(-490, -440, len: 6, alongX: true)
        stoneWall(-440, -480, len: 6, alongX: false)
    }

    func lodge() {
        place(near: float2(25, -410), radius: 4, turn: 0) { KitYard.pool($0, width: 8, depth: 4) }
        place(near: float2(5, -408), radius: 3) { KitYard.firePit($0, fire: false) }
        place(near: float2(40, -340), radius: 6, turn: 0) { KitPark.pavilion($0, width: 7, depth: 5) }
        _ = KitPark.picnicGrove(ctx, at: float2(-10, -370), radius: 7, tables: 3)
        park(.suv, near: float2(70, -420), turn: 1)
        park(.pickup, near: float2(80, -410), turn: 1)
        park(.sedan, near: float2(60, -420), turn: 1)
        for c in [float2(-40, -420), float2(100, -470), float2(120, -420), float2(-30, -470)] { outcrop(c, spread: 4) }
    }

    func quarry() {
        let q = HillLand.quarry
        _ = KitCover.containerYard(ctx, rect: WRect(480, 500, -470, -455))
        place(near: float2(460, -460), radius: 6) { KitCover.miniExcavator($0) }
        place(near: float2(495, -432), radius: 5) { KitCover.culvertRings($0, count: 3) }
        place(near: float2(420, -470), radius: 5) { KitCover.materialPile($0, kind: .gravel) }
        place(near: float2(470, -466), radius: 5) { KitCover.materialPile($0, kind: .sand) }
        park(.boxTruck, near: float2(445, -440), turn: 1, color: 2)
        park(.pickup, near: float2(400, -350), turn: 0)
        park(.pickup, near: float2(545, -345), turn: 1)
        _ = KitVehicles.serviceYard(ctx, area: WRect(505, 555, -345, -335), fill: 0.6)
        _ = KitCover.cluster(ctx, at: float2(380, -346), radius: 6, density: 0.8, style: .construction)
        _ = KitCover.cluster(ctx, at: float2(450, -410), radius: 6, density: 0.8, style: .construction)
        _ = KitCover.cluster(ctx, at: float2(500, -500), radius: 6, density: 0.8, style: .construction)
        ctx.showcase(float3(380, q.rim + 2, -515), looking: float3(450, q.rim - 20, -450), "The quarry's benches")
    }

    func ranch() {
        // Pens east of the barn, the house's yard, hay and the trucks.
        _ = KitPark.fenceEnclosure(ctx, WRect(-470, -448, -220, -190), style: .splitRail, gates: 2)
        _ = KitPark.fenceEnclosure(ctx, WRect(-472, -450, -180, -162), style: .splitRail, gates: 1)
        place(near: float2(-480, -205), radius: 4, turn: 0) { KitCover.hayBales($0, length: 3.6, courses: 3) }
        place(near: float2(-510, -240), radius: 4, turn: 1) { KitCover.hayBales($0, length: 3.6, courses: 2) }
        park(.pickup, near: float2(-515, -205), turn: 0)
        park(.pickup, near: float2(-495, -170), turn: 1, color: 3)
        place(near: float2(-480, -165), radius: 5, turn: 1) { KitVehicles.utilityTrailer($0, loaded: true) }
        place(near: float2(-550, -205), radius: 4) { KitYard.smoker($0) }
        place(near: float2(-545, -168), radius: 4) { KitYard.firewoodRack($0) }
        _ = KitCover.cluster(ctx, at: float2(-470, -245), radius: 6, density: 0.7, style: .junk)
        stoneWall(-560, -200, len: 8, alongX: false)
        stoneWall(-560, -185, len: 8, alongX: false)
        stoneWall(-540, -245, len: 9, alongX: true)
    }

    func dam() {
        _ = KitCover.barricadeLine(ctx, from: float2(-330, -80), to: float2(-310, -70), kind: .jersey, runLength: 6, gapWidth: 2.5)
        park(.pickup, near: float2(-310, -100), turn: 1, color: 1)
        park(.van, near: float2(-325, -95), turn: 1)
        place(near: float2(-212, -18), radius: 4) { KitIndustrial.drumGroup($0) }
        place(near: float2(-235, -18), radius: 4) { KitRooftop.electricalCabinet($0) }
        place(near: float2(-280, -45), radius: 3) { KitRooftop.electricalCabinet($0) }
        _ = KitCover.cluster(ctx, at: float2(-205, -36), radius: 5, density: 0.8, style: .urban)
        _ = KitCover.cluster(ctx, at: float2(-320, -125), radius: 6, density: 0.7, style: .construction)
        park(.suv, near: float2(-205, 108), turn: 0)
        place(near: float2(-200, 95), radius: 4, turn: 2) { KitPark.picnicTable($0) }
    }

    func deerCamp() {
        place(near: float2(495, 395), radius: 3) { KitYard.firePit($0, fire: false) }
        place(near: float2(488, 392), radius: 3) { KitYard.smoker($0) }
        place(near: float2(512, 392), radius: 4, turn: 2) { KitPark.picnicTable($0) }
        place(near: float2(462, 410), radius: 4) { KitYard.firewoodRack($0) }
        place(near: float2(520, 420), radius: 4, turn: 1) { KitCover.hayBales($0, length: 3.6, courses: 2) }
        park(.pickup, near: float2(490, 425), turn: 0, color: 4)
        park(.pickup, near: float2(515, 430), turn: 0)
        place(near: float2(540, 425), radius: 5, turn: 1) { KitVehicles.utilityTrailer($0, loaded: true, enclosed: true) }
        for c in [float2(450, 380), float2(550, 440), float2(470, 455)] { outcrop(c, spread: 4) }
    }

    func blueHole() {
        _ = KitWaterfront.campsite(ctx, at: float2(-75, 88), radius: 6)
        _ = KitWaterfront.campsite(ctx, at: float2(-100, 72), radius: 6)
        _ = KitPark.picnicGrove(ctx, at: float2(-40, 80), radius: 7, tables: 4)
        place(near: float2(-10, 72), radius: 4, turn: 2) { KitPark.pavilion($0, width: 7, depth: 5) }
        place(near: float2(-55, 92), radius: 4, turn: 2) { KitWaterfront.kayaks($0, count: 4) }
        place(near: float2(-25, 92), radius: 4) { KitWaterfront.lifeRingPost($0) }
        _ = KitWaterfront.dressShore(ctx, from: float2(-120, 95), to: float2(30, 100), density: 0.8)
        // Parked on the terrace, clear of the road's last bend.
        park(.van, near: float2(-12, 66), radius: 4, turn: 1)
        park(.pickup, near: float2(-12, 76), radius: 4, turn: 1)
        place(near: float2(-82, 64), radius: 4, turn: 0) { KitVehicles.boatOnTrailer($0) }
        ctx.showcase(float3(-60, 10.2, 86), looking: float3(20, 10, 135), "Blue Hole and the cliff")
    }

    func bridge() {
        // Wrecks and a stalled truck on the deck: cover in the middle of the long open span.
        let x = HillPlan.bridge.x, top = HillPlan.bridgeDeck
        for (dz, side, truck) in [(Float(-40), Float(-2.2), false), (-18, 2.4, true), (4, -2.0, false)] as [(Float, Float, Bool)] {
            let p = Placer(b, origin: float3(x + side, top, dz), facing: rng.chance(0.5) ? 0 : 2, area: nil, interior: false, ctx: ctx)
            if truck { _ = KitCover.truckWreck(p, colour: .white, burnt: false) } else { _ = KitCover.carWreck(p, colour: .rust, burnt: rng.chance(0.4), variant: rng.int(3)) }
        }
        _ = KitKitchen.arrangePatioDining(ctx, x: 228, z: -110, width: 10, depth: 4, turn: 0)
        park(.pickup, near: float2(180, -100), turn: 0)
        place(near: float2(175, -105), radius: 5) { KitCover.materialPile($0, kind: .gravel) }
        place(near: float2(165, -98), radius: 5) { KitCover.culvertRings($0, count: 2) }
        _ = KitVehicles.parkingLot(ctx, area: WRect(214, 246, 94, 108), fleet: .everyday, fill: 0.5, maxVehicles: 6)
        _ = KitCover.cluster(ctx, at: float2(170, 92), radius: 6, density: 0.7, style: .junk)
    }

    func crossing() {
        // RVs and a camp round the trading post, a bait stand at the water.
        place(near: float2(545, 56), radius: 5, turn: 1) { KitVehicles.build(.trailer, $0, color: 0) }
        place(near: float2(508, 86), radius: 5, turn: 0) { KitVehicles.boatOnTrailer($0) }
        park(.van, near: float2(548, 92), turn: 1)
        park(.pickup, near: float2(510, 60), turn: 0)
        place(near: float2(522, 100), radius: 5) { KitWaterfront.baitStand($0) }
        _ = KitWaterfront.campsite(ctx, at: float2(470, 95), radius: 6)
        place(near: float2(535, 105), radius: 4, turn: 2) { KitPark.picnicTable($0) }
        _ = KitWaterfront.dressShore(ctx, from: float2(420, 120), to: float2(560, 150), density: 0.7)
    }

    func kiln() {
        _ = KitWaterfront.ruins(ctx, at: float2(-410, 280), size: float2(12, 10))
        place(near: float2(-455, 335), radius: 5) { KitCover.materialPile($0, kind: .soil) }
        place(near: float2(-440, 290), radius: 5) { KitWaterfront.logPile($0, length: 3) }
        place(near: float2(-385, 352), radius: 4) { KitYard.firewoodRack($0) }
        park(.pickup, near: float2(-370, 330), turn: 1, color: 5)
        place(near: float2(-480, 285), radius: 5, turn: 0) { KitVehicles.utilityTrailer($0, loaded: true) }
        for c in [float2(-470, 360), float2(-400, 400), float2(-470, 240)] { outcrop(c, spread: 4) }
    }

    func winery() {
        _ = KitKitchen.arrangePatioDining(ctx, x: 440, z: -136, width: 12, depth: 6, turn: 0)
        place(near: float2(425, -136), radius: 3) { KitNightlife.stringLights($0, length: 8) }
        place(near: float2(470, -165), radius: 4) { KitIndustrial.drumGroup($0, cols: 3, rows: 2, spill: false) }
        place(near: float2(412, -160), radius: 4) { KitIndustrial.drumGroup($0, cols: 2, rows: 2, spill: false) }
        park(.suv, near: float2(400, -195), turn: 1)
        park(.sedan, near: float2(410, -195), turn: 1)
        park(.pickup, near: float2(470, -190), turn: 1, color: 6)
        place(near: float2(372, -150), radius: 4, turn: 0) { KitYard.pergola($0) }
    }

    /// The ground between the places: cover along every road and trail, and here and there a camp or a ruin.
    func wilds() {
        for r in HillPlan.routes {
            roadside(r, every: r.kind == .trail ? 40 : 55, offset: 3...10)
        }
        for c in [float2(-620, 0), float2(-300, 560), float2(150, 560), float2(600, -560), float2(-100, -560), float2(250, -480), float2(600, 300)] {
            if rng.chance(0.5) { _ = KitWaterfront.ruins(ctx, at: c, size: float2(10, 9)) } else { _ = KitWaterfront.campsite(ctx, at: c, radius: 6) }
            loot(near: c, radius: 8, tier: 1)
        }
        // Scattered outcrops on the open plateau to break the long views.
        for _ in 0..<160 {
            let c = float2(rng.range(-620, 620), rng.range(-620, 620))
            guard ctx.inSection(c.x, c.y), b.terrain.normal(c.x, c.y).y > 0.9 else { continue }
            outcrop(c, spread: 4)
        }
    }
}
