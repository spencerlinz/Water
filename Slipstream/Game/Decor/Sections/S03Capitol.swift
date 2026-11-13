import Foundation
import simd

/// Section 3: Capitol. The Capitol on its hill and the state office blocks round it.
/// Decorated with the kits in `Decor/Kits/` (catalog: `Docs/decor/`). See `Docs/decor/SECTIONS.md` for the rules.
///
/// The plan:
/// - The Capitol itself (a 120 x 40 m block, three floors) is the hot drop: a rotunda lobby with security, history
///   museums, a gift shop and cafeteria on the ground floor, the House and Senate chambers above, committee rooms and
///   offices on the top floor, flagpoles, balustrades and plant on the roof round the dome. Its extension behind is the
///   state library and archives.
/// - The grounds: a portico on the front, a flag plaza and memorials on the south lawn, fountain gardens, benches and
///   hedges for cover on the lawns, bollards and lamps along the walk, a trooper blockade and cover clusters.
/// - The state office blocks north and south: reception and open offices below, floors of cubicles, private offices,
///   meeting rooms above; apartments in the grid to the south; lobbyists' offices in the old houses either side.
/// - The strip of shops at the northern edge (the Drag), two stone halls (court and library), and the streets.
struct S03Capitol: DecorSectionPlan {
    let name = "Capitol"

    func decorate(_ ctx: DecorContext) {
        // The Capitol (120 m wide) and its extension behind (44 m), found by size.
        let capitol = ctx.buildings.first { $0.purpose == .civic && $0.spec.x1 - $0.spec.x0 > 100 }
        let wing = ctx.buildings.first { $0.purpose == .civic && abs($0.spec.x1 - $0.spec.x0 - 44) < 2 && $0.spec.floors == 2 }
        if let c = capitol { Self.capitolHall(c, ctx) }
        if let w = wing { Self.extensionWing(w, ctx) }
        // Buildings first, so yards and fronts are laid out before the open ground fills in round them.
        for r in ctx.buildings where !r.furnished {
            switch r.purpose {
            case .office: Self.stateOffice(r, ctx)
            case .apartment: Self.condo(r, ctx)
            case .house: Self.lobbyistHouse(r, ctx)
            case .shop: Self.dragShop(r, ctx)
            case .civic: Self.stoneHall(r, ctx)
            case .warehouse: ctx.plainFurniture(r)
            }
        }
        if let r = ctx.buildings.first(where: { $0.id == 160 }) { Self.inside(ctx, r, floor: 0, from: float2(0.1, 0.5), to: float2(0.9, 0.5), "state office reception and cubicles") }
        if let r = ctx.buildings.first(where: { $0.id == 331 }) { Self.inside(ctx, r, floor: 0, from: float2(0.1, 0.3), to: float2(0.9, 0.7), "the Drag, a shop on Guadalupe") }
        Self.grounds(ctx)
        Self.lawnBlocks(ctx)
        Self.streets(ctx)
        Self.openGround(ctx)
    }

    // MARK: helpers

    /// A slice of one half of a floor (local a range), furnished as a room of its own.
    static func zone(_ r: BuildingRecord, floor f: Int, half: Int, _ a0: Float, _ a1: Float) -> DecorRoom? {
        guard let base = r.room(floor: f, part: half) else { return nil }
        let lo = max(a0, base.rect.a0), hi = min(a1, base.rect.a1)
        guard hi - lo > 3 else { return nil }
        return DecorRoom(record: r, floor: base.floor, rect: DRect(lo, hi, base.rect.b0, base.rect.b1))
    }

    /// A picture inside a building: from and to are fractions (0...1) across the floor's local a and b.
    static func inside(_ ctx: DecorContext, _ r: BuildingRecord, floor f: Int, from: float2, to: float2, _ label: String) {
        guard f < r.floors.count else { return }
        let y = r.floors[f].y
        let i = r.inner
        let a = r.world(i.a0 + i.width * from.x, i.b0 + i.depth * from.y, y + 1.6)
        let b = r.world(i.a0 + i.width * to.x, i.b0 + i.depth * to.y, y + 1.2)
        ctx.showcase(a, looking: b, label)
    }

    static func eye(_ r: BuildingRecord, floor f: Int, a: Float, b: Float) -> float3 {
        r.world(a, b, r.floors[min(f, r.floors.count - 1)].y + 1.65)
    }

    // MARK: the Capitol

    static func capitolHall(_ r: BuildingRecord, _ ctx: DecorContext) {
        let ia0 = r.inner.a0, ia1 = r.inner.a1
        // Ground floor, entrance half (south): west museum, the rotunda, east gift shop.
        if let z = zone(r, floor: 0, half: 1, ia0, -30) { KitCivic.furnishMuseum(z, ctx) }
        if let z = zone(r, floor: 0, half: 1, -28, 28) { KitCivic.furnishLobby(z, ctx) }
        if let z = zone(r, floor: 0, half: 1, 30, ia1) { _ = KitShop.furnishGiftShop(z, ctx) }
        // Ground floor, north half: cafeteria, the history hall, the visitors' waiting room.
        if let z = zone(r, floor: 0, half: 0, ia0, -30) { KitKitchen.furnishCafeteria(z, ctx) }
        if let z = zone(r, floor: 0, half: 0, -28, 28) { KitCivic.furnishMuseum(z, ctx) }
        if let z = zone(r, floor: 0, half: 0, 30, ia1) { KitCivic.furnishWaitingRoom(z, ctx) }
        // First floor: the chambers on the north side, committee rooms and a gallery of portraits on the south.
        if let z = zone(r, floor: 1, half: 0, ia0, -27) { KitCivic.furnishChamber(z, ctx) }
        if let z = zone(r, floor: 1, half: 0, -25, 25) { KitCivic.furnishMuseum(z, ctx) }
        if let z = zone(r, floor: 1, half: 0, 27, ia1) { KitCivic.furnishChamber(z, ctx) }
        if let z = zone(r, floor: 1, half: 1, ia0, -30) { KitOffice.furnishMeetingRoom(z, ctx) }
        if let z = zone(r, floor: 1, half: 1, -28, 28) { KitCivic.furnishMuseum(z, ctx) }
        if let z = zone(r, floor: 1, half: 1, 30, ia1) { KitOffice.furnishMeetingRoom(z, ctx) }
        // Second floor: the members' and officers' offices.
        if let z = zone(r, floor: 2, half: 1, ia0, -36) { KitOffice.furnishPrivateOffice(z, ctx) }
        if let z = zone(r, floor: 2, half: 1, -34, -12) { KitOffice.furnishMeetingRoom(z, ctx) }
        if let z = zone(r, floor: 2, half: 1, -10, 10) { KitCivic.furnishLobby(z, ctx) }
        if let z = zone(r, floor: 2, half: 1, 12, 34) { KitOffice.furnishMeetingRoom(z, ctx) }
        if let z = zone(r, floor: 2, half: 1, 36, ia1) { KitOffice.furnishPrivateOffice(z, ctx) }
        if let z = zone(r, floor: 2, half: 0, ia0, -20) { KitOffice.furnishCubicleFarm(z, ctx) }
        if let z = zone(r, floor: 2, half: 0, -18, 18) { KitCivic.furnishLibrary(z, ctx) }
        if let z = zone(r, floor: 2, half: 0, 20, ia1) { KitOffice.furnishOpenOffice(z, ctx) }
        r.furnished = true
        KitRooftop.dressFacade(r, ctx, amount: 1)
        if let roof = DecorRoof(record: r) { capitolRoof(r, roof, ctx) }

        // A look inside.
        ctx.showcase(eye(r, floor: 0, a: -26, b: -778), looking: r.world(5, -788, r.floors[0].y + 1.3), "Capitol rotunda lobby and security")
        ctx.showcase(r.world(-30, -799, r.floors[1].y + 1.65), looking: r.world(-52, -800, r.floors[1].y + 1.3), "House chamber")
    }

    static func capitolRoof(_ r: BuildingRecord, _ roof: DecorRoof, _ ctx: DecorContext) {
        // Keep clear of the dome's drum (a 16 m radius round the middle).
        roof.area.keep.append(WRect(-17.5, 17.5, -807.5, -772.5))
        // Flagpoles at the corners and balustrade runs along the front parapet and the back, for cover.
        for (u, v, t) in [(Float(0.02), Float(0.1), 0), (0.98, 0.1, 0), (0.02, 0.9, 2), (0.98, 0.9, 2)] {
            _ = KitRooftop.flagPole(ctx.placer(roof, u: u, v: v, turn: t), height: ctx.rng.range(6, 9))
        }
        for (u, v) in [(Float(0.14), Float(0.12)), (0.30, 0.12), (0.70, 0.12), (0.86, 0.12)] {
            KitCivic.balustrade(ctx.placer(roof, u: u, v: v, turn: 2), length: 4.5, height: 1.1)
        }
        for (u, v) in [(Float(0.14), Float(0.88)), (0.30, 0.88), (0.70, 0.88), (0.86, 0.88)] {
            KitCivic.balustrade(ctx.placer(roof, u: u, v: v, turn: 0), length: 4.5, height: 1.1)
        }
        KitRooftop.roofCover(roof, ctx, amount: 1.1)
        _ = KitCover.roofCover(roof, ctx, density: 0.6)
        ctx.showcase(float3(-44, roof.y + 1.7, -799), looking: float3(0, roof.y + 1.5, -786), "Capitol roof round the dome")
    }

    static func extensionWing(_ r: BuildingRecord, _ ctx: DecorContext) {
        // The state library and archives behind the Capitol.
        for room in r.allRooms {
            let f = room.floor.index
            if f == 0 {
                if room.rect.b0 < r.inner.center.y { KitCivic.furnishLibrary(room, ctx) } else { KitOffice.furnishFileRoom(room, ctx) }
            } else {
                if room.rect.b0 < r.inner.center.y { KitOffice.furnishPrivateOffice(room, ctx) } else { KitCivic.furnishChamber(room, ctx) }
            }
        }
        r.furnished = true
    }

    // MARK: the grounds

    /// Cover on open ground: pieces on a loose jittered grid, each turned a random way and chosen for the place.
    /// `style` 0 is civic lawn (hedges, stone walls, benches), 1 is city lot (barriers, planters, brick walls).
    /// `fill` is the share of grid cells that get a piece. Returns the number of pieces built.
    @discardableResult
    static func scatter(_ ctx: DecorContext, _ r: WRect, step: Float, fill: Float, style: Int, loot: Int = -1,
                        skip: ((Float, Float) -> Bool)? = nil) -> Int {
        var n = 0
        var z = r.z0 + step * 0.5
        while z < r.z1 {
            var x = r.x0 + step * 0.5
            while x < r.x1 {
                defer { x += step }
                let px = x + ctx.rng.range(-step * 0.3, step * 0.3), pz = z + ctx.rng.range(-step * 0.3, step * 0.3)
                guard ctx.rng.chance(fill), r.contains(px, pz), ctx.inSection(px, pz) else { continue }
                if let s = skip, s(px, pz) { continue }
                guard ctx.space.at(px, pz) == 0 else { continue }
                let t = ctx.rng.int(4)
                let p = ctx.outdoors(px, pz, turn: t)
                let k = ctx.rng.int(12)
                var built = false
                if style == 0 {
                    switch k {
                    case 0, 1, 2, 3: built = KitStreet.hedgePlanter(p, length: [3.6, 4.8, 6.0][ctx.rng.int(3)])
                    case 4, 5: built = KitCivic.memorialWall(p, length: 4 + Float(ctx.rng.int(3)))
                    case 6: built = KitStreet.planterBox(p, length: 3.0)
                    case 7: built = KitCivic.stoneBench(p, length: 1.8)
                    case 8: built = KitCover.lowWall(p, length: 5, height: 1.1, style: .stone, tint: CityTint.limestone)
                    case 9: built = KitCivic.balustrade(p, length: 3, height: 1.1)
                    case 10: built = loot >= 2 && ctx.rng.chance(0.5) ? KitCivic.monument(p) : KitCivic.bust(p)
                    default: built = KitStreet.hedgePlanter(p, length: 2.4)
                    }
                } else {
                    switch k {
                    case 0, 1: built = KitCover.jerseyBarrier(p, length: 3)
                    case 2, 3: built = KitCover.lowWall(p, length: 4.5, height: 1.1, style: .brick)
                    case 4, 5, 6: built = KitStreet.hedgePlanter(p, length: 3.6)
                    case 7, 8: built = KitStreet.planterBox(p, length: 3.0)
                    case 9: built = KitCover.concreteBlocks(p, length: 3.6)
                    case 10: built = KitStreet.utilityCabinet(p, width: 1.6)
                    default: built = KitStreet.concreteBench(p, length: 2.0)
                    }
                }
                if built {
                    n += 1
                    if loot >= 0 && ctx.rng.chance(loot >= 2 ? 0.14 : 0.04) { p.loot(0, -1.1, tier: loot) }
                }
            }
            z += step
        }
        return n
    }

    static func grounds(_ ctx: DecorContext) {
        func step(_ n: String, _ f: () -> Void) { f() }
        // South front: the portico on the plaza, the flag plaza and memorials on the lawn, fountain gardens either side.
        step("portico") { KitCivic.arrangePortico(ctx, x: 0, z: -768, turn: 0, columns: 8, height: 12) }
        step("flagplaza") { KitCivic.arrangeFlagPlaza(ctx, x: 0, z: -690, turn: 0) }
        step("memorialW") { KitCivic.arrangeMemorial(ctx, x: -50, z: -735, turn: 3) }
        step("memorialE") { KitCivic.arrangeMemorial(ctx, x: 50, z: -735, turn: 1) }
        step("fountW") { KitPark.fountainGarden(ctx, at: float2(-85, -700), radius: 11) }
        step("fountE") { KitPark.fountainGarden(ctx, at: float2(85, -700), radius: 11) }
        // The walk up from Congress: bollards and lamps both sides.
        step("bollards") {
            KitStreet.bollardLine(ctx, from: float2(-9, -751), to: float2(-9, -655), run: 3, heavy: true)
            KitStreet.bollardLine(ctx, from: float2(9, -751), to: float2(9, -655), run: 3, heavy: true)
        }
        step("lamps") {
            var z: Float = -745
            while z < -655 {
                for x: Float in [-11, 11] { KitStreet.lampPost(KitStreet.sidewalkSpot(ctx, x, z, turn: x < 0 ? 3 : 1), branches: 3) }
                z += 18
            }
        }
        // Guard positions at the plaza corners: sandbag nests facing out.
        step("nests") {
            for (x, z, t) in [(Float(-95), Float(-742), 0), (95, -742, 0), (-95, -840, 2), (95, -840, 2)] {
                KitCover.sandbagPosition(ctx, at: float2(x, z), turn: t)
            }
        }
        // The back: memorials by the extension, rest stops among the oaks.
        step("memN") { KitCivic.arrangeMemorial(ctx, x: -35, z: -868, turn: 2) }
        step("memN2") { KitCivic.arrangeMemorial(ctx, x: 35, z: -868, turn: 2) }
        for p in [float2(-125, -690), float2(125, -690), float2(-125, -775), float2(125, -775), float2(-125, -850), float2(125, -850),
                  float2(-70, -885), float2(70, -885), float2(0, -885)] {
            step("rest") { KitStreet.cluster(ctx, at: p, radius: 9, theme: 2) }
        }
        // A rally on the east lawn: a stage with its crowd lane, food carts at the corners.
        step("rally") { KitPark.concertLawn(ctx, at: float2(118, -720), width: 12, turn: 1) }
        step("rallyW") { KitPark.picnicGrove(ctx, at: float2(-118, -735), radius: 9) }
        // Cover over the whole hill: hedges, stone walls and benches, thicker near the building.
        let walk = { (x: Float, z: Float) -> Bool in abs(x) < 10 && z > -760 }
        let doors = { (x: Float, z: Float) -> Bool in (abs(x) < 8 && abs(z + 790) > 20) || (abs(x) > 54 && abs(x) < 80 && abs(z + 790) < 9) }
        step("lawnS") { scatter(ctx, WRect(-148, 148, -752, -652), step: 12, fill: 0.55, style: 0, loot: 2, skip: walk) }
        step("lawnN") { scatter(ctx, WRect(-148, 148, -898, -846), step: 12, fill: 0.5, style: 0, loot: 2, skip: { x, z in abs(x) < 8 }) }
        step("lawnW") { scatter(ctx, WRect(-148, -80, -846, -752), step: 12, fill: 0.55, style: 0, loot: 2) }
        step("lawnE") { scatter(ctx, WRect(80, 148, -846, -752), step: 12, fill: 0.55, style: 0, loot: 2) }
        step("plaza") { scatter(ctx, WRect(-80, 80, -828, -752), step: 11, fill: 0.5, style: 0, loot: 3, skip: doors) }
        let gy = { (x: Float, z: Float) in ctx.ground(x, z) }
        ctx.showcase(float3(0, gy(0, -630) + 1.7, -630), looking: float3(0, gy(0, -790) + 12, -790), "south approach to the Capitol")
        ctx.showcase(float3(0, gy(0, -520) + 90, -520), looking: float3(0, gy(0, -760), -760), "aerial over the south lawn")
        ctx.showcase(float3(98, gy(98, -696) + 1.7, -696), looking: float3(118, gy(118, -722) + 1.5, -722), "rally stage on the east lawn")
        ctx.showcase(float3(-20, gy(-20, -738) + 1.7, -738), looking: float3(0, gy(0, -768) + 4, -768), "portico")
    }

    /// The four lawn blocks south of the grounds, either side of Congress: each its own garden.
    static func lawnBlocks(_ ctx: DecorContext) {
        func step(_ n: String, _ f: () -> Void) { f() }
        let zc: Float = -596
        step("W2 memorial") {
            KitCivic.arrangeMemorial(ctx, x: -124, z: zc - 14, turn: 0)
            KitStreet.cluster(ctx, at: float2(-124, -575), radius: 8, theme: 0)
            scatter(ctx, WRect(-152, -96, -628, -564), step: 11, fill: 0.5, style: 0, loot: 2)
        }
        step("W1 fountain") {
            KitPark.fountainGarden(ctx, at: float2(-44, zc), radius: 13)
            scatter(ctx, WRect(-72, -16, -628, -564), step: 11, fill: 0.45, style: 0, loot: 2)
        }
        step("E1 sculpture") {
            KitCivic.arrangeFlagPlaza(ctx, x: 52, z: zc - 6, turn: 0)
            scatter(ctx, WRect(24, 80, -628, -564), step: 11, fill: 0.45, style: 0, loot: 2)
        }
        step("E2 picnic") {
            KitPark.picnicGrove(ctx, at: float2(132, zc), radius: 12)
            KitVehicles.foodTruckRow(ctx, from: float2(108, -572), to: float2(156, -572), serviceSide: -1)
            scatter(ctx, WRect(104, 160, -628, -564), step: 11, fill: 0.5, style: 1, loot: 2)
        }
        let gy = { (x: Float, z: Float) in ctx.ground(x, z) }
        ctx.showcase(float3(-44, gy(-44, -634) + 1.7, -634), looking: float3(-44, gy(-44, zc) + 1.5, zc), "fountain garden block")
    }

    /// Open grass, parking and plazas over the rest of the section: cover thinning out with distance from the Capitol.
    static func openGround(_ ctx: DecorContext) {
        let b = ctx.bounds
        let step: Float = 14
        var z = b.z0
        while z < b.z1 {
            var x = b.x0
            while x < b.x1 {
                defer { x += step }
                let d = length(float2(x, z) - float2(0, -790))
                let fill = min(max(0.75 - d / 600, 0.08), 0.6)
                scatter(ctx, WRect(x, x + step, z, z + step), step: step, fill: fill, style: d < 330 ? 0 : 1, loot: d < 420 ? 1 : -1)
            }
            z += step
        }
    }

    // MARK: state office blocks

    /// How far a building is from the Capitol's dome, in metres.
    static func dist(_ r: BuildingRecord) -> Float { length(r.center - float2(0, -790)) }

    static func stateOffice(_ r: BuildingRecord, _ ctx: DecorContext) {
        let n = r.floors.count
        let hot = dist(r) < 300
        let mid = r.inner.center.y
        for room in r.allRooms {
            let f = room.floor.index
            let front = room.rect.b0 < mid
            if f == 0 {
                if front && !(hot && r.floors[0].divider == nil) { KitOffice.furnishReception(room, ctx) } else { KitOffice.furnishCubicleFarm(room, ctx) }
            } else if f == n - 1 {
                if hot && n >= 4 && front { KitOffice.furnishMeetingRoom(room, ctx) } else { KitOffice.furnishPrivateOffice(room, ctx) }
            } else if hot && f == 1 {
                KitOffice.furnishPrivateOffice(room, ctx)
            }
        }
        r.furnished = true
        if r.hasFlatRoofAccess, let roof = DecorRoof(record: r) {
            if hot { KitRooftop.dressRoof(roof, ctx) } else if ctx.rng.chance(0.6) { KitRooftop.dressRoof(roof, ctx, amount: 0.4) }
        }
    }

    static func condo(_ r: BuildingRecord, _ ctx: DecorContext) {
        let mid = r.inner.center.y
        for room in r.allRooms where room.floor.index == 0 {
            if room.rect.b0 < mid { KitHome.furnishEntry(room, ctx, lean: true) } else if r.id % 6 == 0 { KitHome.furnishDen(room, ctx, lean: true) }
        }
        r.furnished = true
        if r.hasFlatRoofAccess, let roof = DecorRoof(record: r), ctx.rng.chance(0.6) { KitRooftop.dressRoof(roof, ctx, amount: 0.4) }
    }

    static func lobbyistHouse(_ r: BuildingRecord, _ ctx: DecorContext) {
        for room in r.allRooms where room.floor.index == 0 {
            if ctx.rng.chance(0.35) { KitOffice.furnishPrivateOffice(room, ctx) } else { KitHome.furnishHome(room, ctx, lean: true) }
        }
        r.furnished = true
        _ = KitYard.dressHouseYard(ctx, house: r, density: 0.5)
    }

    static func dragShop(_ r: BuildingRecord, _ ctx: DecorContext) {
        let mid = r.inner.center.y
        for room in r.allRooms where room.floor.index == 0 {
            if room.rect.b0 < mid {
                switch r.id % 4 {
                case 0: KitKitchen.furnishRestaurant(room, ctx)
                case 1: _ = KitShop.furnishGiftShop(room, ctx)
                case 2: _ = KitShop.furnishGeneralStore(room, ctx)
                default: _ = KitShop.furnishBoutique(room, ctx)
                }
            } else {
                _ = KitCover.furnishRoom(room, ctx, density: 0.6)
            }
        }
        r.furnished = true
        KitRooftop.dressFacade(r, ctx, amount: 1)
        // The Drag's pavement: cafe tables along the frontage.
        if let d = r.doors.first {
            let out = float2(d.x, d.z) - r.center
            if abs(out.x) > abs(out.y) {
                let sx: Float = out.x > 0 ? 1 : -1
                _ = KitStreet.cafeTerrace(ctx, from: float2(d.x + sx * 2.2, d.z - 9), to: float2(d.x + sx * 2.2, d.z + 9), rows: 1)
            }
        }
    }

    static func stoneHall(_ r: BuildingRecord, _ ctx: DecorContext) {
        for room in r.allRooms {
            switch room.floor.index {
            case 0: KitCivic.furnishWaitingRoom(room, ctx)
            case 1: KitCivic.furnishChamber(room, ctx)
            default: KitOffice.furnishPrivateOffice(room, ctx)
            }
        }
        r.furnished = true
    }

    // MARK: streets

    static func streets(_ ctx: DecorContext) {
        func step(_ n: String, _ f: () -> Void) { f() }
        let eastWest: [(Float, Float)] = [(-470, 16), (-555, 16), (-640, 18)]
        let northSouth: [(Float, Float)] = [(-510, 16), (-425, 16), (-340, 16), (-255, 18), (-170, 18), (-85, 18), (0, 30), (85, 18), (170, 18),
                                            (255, 18), (340, 16), (425, 16)]
        step("sidewalks") {
            for (z, w) in eastWest {
                for side: Float in [-1, 1] {
                    let zz = z + side * (w / 2 + 1.6)
                    _ = KitStreet.dressSidewalk(ctx, from: float2(-540, zz), to: float2(555, zz), density: 0.4)
                }
            }
            for (x, w) in northSouth {
                for side: Float in [-1, 1] {
                    let xx = x + side * (w / 2 + 1.6)
                    _ = KitStreet.dressSidewalk(ctx, from: float2(xx, -424), to: float2(xx, -648), density: x == 0 ? 1.0 : 0.4)
                }
            }
        }
        // MLK and the Drag (Guadalupe) on the northern edge.
        step("mlk+drag") {
            for side: Float in [-1, 1] {
                _ = KitStreet.dressSidewalk(ctx, from: float2(-540, -1000 + side * 12.6), to: float2(555, -1000 + side * 12.6), density: 0.35)
                _ = KitStreet.dressSidewalk(ctx, from: float2(-255 + side * 10.6, -652), to: float2(-255 + side * 10.6, -1272), density: 0.35)
            }
        }
        // The ring roads round the grounds.
        step("ringroads") {
            for z: Float in [-725, -810, -900] {
                for side: Float in [-1, 1] {
                    let zz = z + side * 8.6
                    _ = KitStreet.dressSidewalk(ctx, from: float2(-540, zz), to: float2(-160, zz), density: 0.3)
                    _ = KitStreet.dressSidewalk(ctx, from: float2(160, zz), to: float2(555, zz), density: 0.4)
                }
            }
        }
        // Crossings on the Congress approach.
        step("corners") {
            for z: Float in [-470, -555, -640] {
                for sx: Float in [-1, 1] {
                    for sz: Float in [-1, 1] {
                        _ = KitStreet.streetCorner(ctx, at: float2(sx * 17.5, z + sz * 10), toward: float2(-sx, -sz))
                    }
                }
            }
        }
        step("busstops") {
            _ = KitStreet.busStop(ctx, at: float2(-18, -520), toward: float2(1, 0))
            _ = KitStreet.busStop(ctx, at: float2(18, -600), toward: float2(-1, 0))
        }
        // Cars at the curbs of the grid streets.
        step("curbcars") {
            ctx.space.allowRoad = true
            for (z, w) in eastWest {
                for side: Float in [-1, 1] {
                    let zz = z + side * (w / 2 - 1.5)
                    KitVehicles.curbParking(ctx, from: float2(-540, zz), to: float2(555, zz), density: 0.15)
                }
            }
            for (x, w) in northSouth where x != 0 {
                for side: Float in [-1, 1] {
                    let xx = x + side * (w / 2 - 1.5)
                    KitVehicles.curbParking(ctx, from: float2(xx, -424), to: float2(xx, -640), density: 0.15)
                }
            }
            ctx.space.allowRoad = false
        }
        // Tour buses and a school trip parked on the ring roads beside the grounds.
        step("buses") {
            ctx.space.allowRoad = true
            KitVehicles.busLine(ctx, from: float2(-330, -731), to: float2(-190, -731))
            KitVehicles.busLine(ctx, from: float2(190, -719), to: float2(300, -719))
            ctx.space.allowRoad = false
        }
        // The Capitol's moonlight tower, and a checkpoint on the Congress approach.
        let gy = { (x: Float, z: Float) in ctx.ground(x, z) }
        ctx.showcase(float3(-4, gy(-4, -500) + 1.7, -500), looking: float3(0, gy(0, -700) + 10, -700), "Congress Avenue toward the Capitol")
        ctx.showcase(float3(-85, gy(-85, -690) + 1.7, -690), looking: float3(-100, gy(-100, -728) + 1.2, -728), "trooper perimeter on the south lawn")
        step("tower") { _ = KitStreet.moonlightTower(ctx.outdoors(-136, -664, turn: 0)) }
        step("checkpoint") {
            ctx.space.allowRoad = true
            KitCover.barricadeLine(ctx, from: float2(-16, -652), to: float2(-5, -652), kind: .jersey, runLength: 5, gapWidth: 2.5, onRoad: true)
            KitCover.barricadeLine(ctx, from: float2(5, -652), to: float2(16, -652), kind: .jersey, runLength: 5, gapWidth: 2.5, onRoad: true)
            ctx.space.allowRoad = false
            KitVehicles.policeBlockade(ctx, from: float2(-100, -748), to: float2(-100, -708))
            KitVehicles.policeBlockade(ctx, from: float2(100, -748), to: float2(100, -778))
        }
    }
}
