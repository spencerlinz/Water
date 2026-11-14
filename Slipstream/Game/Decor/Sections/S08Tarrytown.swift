import Foundation
import simd

/// Section 8: Tarrytown. Tarrytown's big houses and Mount Bonnell's cedar hill in the north-west.
/// Decorated with the kits in `Decor/Kits/` (catalog: `Docs/decor/`). See `Docs/decor/SECTIONS.md` for the rules.
struct S08Tarrytown: DecorSectionPlan {
    let name = "Tarrytown"

    /// Tarrytown's heart (the map's point of interest) and the old streets round it.
    static var heart: float2 { AustinPlan.current.kind == .compact ? float2(-690, -420) : float2(-880, -500) }

    /// Places worth a picture, noted as the section is decorated.
    final class Notes { var spots: [(label: String, at: float2)] = [] }

    enum Tier { case hotEstate, estate, core, full, light }

    func decorate(_ ctx: DecorContext) {
        let notes = Notes()
        let summit = Self.summit(ctx)
        let hot = hotEstates(ctx, summit: summit)
        let trailhead = AustinPlan.current.bonnellRoad

        // The hill and the open lots first: they want the open ground.
        decorateSummit(ctx, summit: summit, trailhead: trailhead)
        pocketParks(ctx, notes)
        downtownEdge(ctx)

        // Every building.
        var shots = Shots()
        for r in ctx.buildings {
            switch r.purpose {
            case .house:
                let t = tier(of: r, summit: summit, hot: hot)
                furnishHouse(r, ctx, tier: t)
                if let roof = DecorRoof(record: r), r.hasFlatRoofAccess { KitRooftop.dressRoof(roof, ctx, amount: t == .hotEstate ? 0.6 : 0.25) }
                yard(r, ctx, tier: t)
                r.furnished = true
                shots.consider(r, "house \(t)", t == .hotEstate ? 0 : t == .core ? 1 : 5)
            case .office:
                if r.spec.floors >= 3 || r.footprint.x1 - r.footprint.x0 > 24 { furnishTower(r, ctx) } else { furnishStateOffice(r, ctx) }
                r.furnished = true
                shots.consider(r, "office", 3)
            case .apartment:
                furnishTower(r, ctx)
                r.furnished = true
                shots.consider(r, "apartment", 4)
            default:
                ctx.plainFurniture(r)
            }
        }

        streets(ctx)
        coverClusters(ctx, notes)
        shoot(ctx, summit: summit, shots: shots, notes: notes)
    }

    // MARK: Mount Bonnell

    /// Where the map put the stone pavilion (the highest spot near the top).
    static func summit(_ ctx: DecorContext) -> float2 {
        let c0 = AustinPlan.current.bonnell
        var peak = c0, best: Float = 0
        for dz in stride(from: Float(-60), through: 60, by: 4) {
            for dx in stride(from: Float(-60), through: 60, by: 4) where ctx.ground(c0.x + dx, c0.y + dz) > best {
                best = ctx.ground(c0.x + dx, c0.y + dz)
                peak = float2(c0.x + dx, c0.y + dz)
            }
        }
        return peak
    }

    /// A free flat rectangle of the given size near a point, if there is one.
    func findClear(_ ctx: DecorContext, near c: float2, radius: Float, w: Float, d: Float, tries: Int = 300) -> WRect? {
        for _ in 0..<tries {
            let x = c.x + ctx.rng.range(-radius, radius), z = c.y + ctx.rng.range(-radius, radius)
            let r = WRect(x - w / 2, x + w / 2, z - d / 2, z + d / 2)
            if ctx.space.isClear(r, y: 0) { return r }
        }
        return nil
    }

    func findClear(_ ctx: DecorContext, in region: WRect, w: Float, d: Float, tries: Int = 400) -> WRect? {
        guard region.x1 - region.x0 > w, region.z1 - region.z0 > d else { return nil }
        for _ in 0..<tries {
            let x = ctx.rng.range(region.x0 + w / 2, region.x1 - w / 2), z = ctx.rng.range(region.z0 + d / 2, region.z1 - d / 2)
            let r = WRect(x - w / 2, x + w / 2, z - d / 2, z + d / 2)
            if ctx.space.isClear(r, y: 0) { return r }
        }
        return nil
    }

    /// A loot spot on free ground within `radius` of a point.
    @discardableResult
    func addLoot(_ ctx: DecorContext, near c: float2, radius: Float, tier: Int) -> Bool {
        for _ in 0..<40 {
            let q = ctx.outdoors(c.x + ctx.rng.range(-radius, radius), c.y + ctx.rng.range(-radius, radius), turn: 0)
            if q.reserve(-0.7, 0.7, -0.7, 0.7, gap: 0.6) { q.loot(0, 0, tier: tier); return true }
        }
        return false
    }

    func decorateSummit(_ ctx: DecorContext, summit P: float2, trailhead R: float2) {
        // Limestone walls with gaps in a loose ring round the lookout, and across the plateau it is approached over: chest-high cover, lanes between.
        let wall = { (from: float2, to: float2) in
            KitCover.barricadeLine(ctx, from: from, to: to, kind: .lowWall, runLength: ctx.rng.range(5, 8), gapWidth: ctx.rng.range(2.2, 3.2))
        }
        wall(P + float2(24, -26), P + float2(24, 26))
        wall(P + float2(8, -27), P + float2(24, -27))
        wall(P + float2(8, 27), P + float2(24, 27))
        wall(P + float2(38, -14), P + float2(38, 14))
        // Boulders, cedar logs, benches facing out over the river: more cover on every side.
        var placed = 0
        for _ in 0..<320 {
            let a = ctx.rng.range(0, 2 * .pi), rr = ctx.rng.range(9.5, 52)
            let x = P.x + cos(a) * rr, z = P.y + sin(a) * rr
            let out = float2(cos(a), sin(a))
            let q = ctx.outdoors(x, z, turn: Placer.turn(facing: out))
            let roll = ctx.rng.float()
            var ok = false
            if roll < 0.30 { ok = KitCover.lowWall(q, length: ctx.rng.range(2.6, 5), height: ctx.rng.range(1.0, 1.35), style: .stone, tint: KitCover.Paint.limestone) }
            else if roll < 0.46 { ok = KitWaterfront.boulder(q, size: ctx.rng.range(1.5, 2.8), seed: ctx.rng.next()) }
            else if roll < 0.60 { ok = KitWaterfront.rockPile(q, size: ctx.rng.range(2.0, 3.4), seed: ctx.rng.next()) }
            else if roll < 0.74 { ok = KitWaterfront.fallenLog(q, length: ctx.rng.range(3.5, 6), radius: ctx.rng.range(0.28, 0.42), seed: ctx.rng.next()) }
            else if roll < 0.86 { ok = KitStreet.concreteBench(q.turned(2), length: 2.2) }
            else if roll < 0.93 { ok = KitStreet.hedgePlanter(q, length: 2.4) }
            else { ok = KitStreet.bench(q.turned(2)) }
            if ok { placed += 1 }
            if placed >= 84 { break }
        }
        // A few extra caches up here: a lookout worth the climb.
        for k in 0..<8 {
            let a = Float(k) / 8 * 2 * .pi + 0.4
            addLoot(ctx, near: P + float2(cos(a), sin(a)) * 20, radius: 6, tier: 2)
        }
        // Cedar and limestone on the wild ground round the top and down the slopes.
        KitWaterfront.wildGround(ctx, at: P, radius: 62, density: 0.55)
        KitWaterfront.wildGround(ctx, at: P + float2(60, -35), radius: 40, density: 0.35)
        KitWaterfront.wildGround(ctx, at: P + float2(60, 40), radius: 40, density: 0.35)
        // A ruined limestone cabin and a camp on the hill below.
        if let r = findClear(ctx, near: P + float2(45, 0), radius: 40, w: 15, d: 13) {
            KitWaterfront.ruins(ctx, at: r.center, size: float2(12, 10))
            addLoot(ctx, near: r.center, radius: 5, tier: 2)
            addLoot(ctx, near: r.center, radius: 5, tier: 2)
        }
        if let r = findClear(ctx, near: P + float2(30, 40), radius: 40, w: 10, d: 10) { KitWaterfront.campsite(ctx, at: r.center, radius: 5) }
        // The path down: signs, markers and a rest stop.
        KitPark.trailDress(ctx, from: P + float2(10, 3), to: R, spacing: 16)
        if let r = findClear(ctx, near: R + float2(-12, -14), radius: 30, w: 16, d: 16) { KitPark.picnicGrove(ctx, at: r.center, radius: 7) }
        // The trailhead: cars along the road's verge, toilets, a map board and a bench or two.
        // Cars left by the hikers, on the flat bits at the top of the road.
        var cars = 0
        for _ in 0..<80 where cars < 6 {
            let q = float2(R.x + ctx.rng.range(-60, 12), R.y + ctx.rng.range(-18, 18))
            cars += KitVehicles.driveway(ctx, at: q, turn: ctx.rng.int(4), cars: 1)
        }
        KitStreet.cluster(ctx, at: R + float2(6, -6), radius: 8, theme: 2)
        KitVehicles.carCluster(ctx, at: R + float2(-10, 12), radius: 7, count: 3)
        addLoot(ctx, near: R + float2(-4, 0), radius: 14, tier: 1)
        addLoot(ctx, near: R + float2(-30, 0), radius: 14, tier: 1)
    }

    // MARK: parks and open lots

    func pocketParks(_ ctx: DecorContext, _ notes: Notes) {
        let core = WRect(-1120, -630, -1000, 190)
        let north = WRect(-1120, -630, -1940, -1030)
        let hills = WRect(-1990, -1180, -1990, -1060)
        let slopes = WRect(-1500, -1180, -1000, 240)
        // A ball field, a court and two playgrounds in the old neighbourhood.
        if let at = KitPark.findSpot(ctx, in: core, u: -11...11, v: -2...20, turn: 0) { notes.spots.append(("ball field", at + float2(0, 9))); KitPark.ballfield(ctx, at: at, turn: 0); addLoot(ctx, near: at + float2(0, 8), radius: 16, tier: 1) }
        for _ in 0..<2 { if let at = KitPark.findSpot(ctx, in: core, u: -7...7, v: -0.8...20.8, turn: 0) { if !notes.spots.contains(where: { $0.label == "court" }) { notes.spots.append(("court", at + float2(0, 10))) }; KitPark.courtYard(ctx, at: at, turn: 0); addLoot(ctx, near: at + float2(0, 10), radius: 12, tier: 0) } }
        for (i, region) in [core, core, north, north, slopes].enumerated() {
            if let r = findClear(ctx, in: region, w: 24, d: 24) { if i == 0 { notes.spots.append(("playground", r.center)) }; KitPark.playground(ctx, at: r.center, radius: 9, fenced: i < 2); addLoot(ctx, near: r.center, radius: 14, tier: 0) }
        }
        for region in [core, core, north, hills, slopes] {
            if let r = findClear(ctx, in: region, w: 22, d: 22) { KitPark.picnicGrove(ctx, at: r.center, radius: 9); addLoot(ctx, near: r.center, radius: 13, tier: 0) }
        }
        // Courts and a pool for the big houses in the north-west hills.
        if let at = KitPark.findSpot(ctx, in: hills, u: -7...7, v: -0.8...20.8, turn: 0) { KitPark.courtYard(ctx, at: at, turn: 0); addLoot(ctx, near: at + float2(0, 10), radius: 12, tier: 1) }
        if let r = findClear(ctx, in: hills, w: 18, d: 14) { notes.spots.append(("pool court", r.center)); KitYard.poolCourt(ctx, rect: r); addLoot(ctx, near: r.center, radius: 14, tier: 1) }
        // The neighbourhood pool.
        for region in [core, north] {
            if let r = findClear(ctx, in: region, w: 18, d: 14) { KitYard.poolCourt(ctx, rect: r) }
        }
        // Gardens, cookouts and play yards in empty lots.
        for region in [core, core, core, north, north, hills, slopes, slopes] {
            if let r = findClear(ctx, in: region, w: 14, d: 14) { KitYard.cluster(ctx, at: r.center, radius: 6) }
        }
    }

    // MARK: Downtown's west edge

    func downtownEdge(_ ctx: DecorContext) {
        for (x, w) in [(Float(-600), Float(24)), (-510, 16), (-425, 16)] {
            for side: Float in [-1, 1] {
                let lx = x + side * (w / 2 + 1.5)
                KitStreet.dressSidewalk(ctx, from: float2(lx, -640), to: float2(lx, -290), density: 0.4)
            }
        }
        for (z, w) in [(Float(-300), Float(16)), (-385, 16), (-470, 16), (-555, 16), (-640, 18)] {
            for side: Float in [-1, 1] {
                let lz = z + side * (w / 2 + 1.5)
                KitStreet.dressSidewalk(ctx, from: float2(-612, lz), to: float2(-470, lz), density: 0.4)
            }
        }
        // Lamar's long sidewalks up the east edge of Tarrytown.
        for side: Float in [-1, 1] {
            let lx = -600 + side * 13.5
            KitStreet.dressSidewalk(ctx, from: float2(lx, -1990), to: float2(lx, -650), density: 0.15)
        }
        // A bus stop or two.
        KitStreet.busStop(ctx, at: float2(-614, -700), toward: float2(1, 0))
        KitStreet.busStop(ctx, at: float2(-614, -1300), toward: float2(1, 0))
    }

    // MARK: streets

    func streets(_ ctx: DecorContext) {
        // Poles and wires along every other east-west street in the old neighbourhood.
        var z: Float = -952
        var k = 0
        while z < 170 {
            if k % 2 == 0 { KitStreet.utilityLine(ctx, from: float2(-1125, z + 6.5), to: float2(-625, z + 6.5), spacing: 40) }
            z += 96
            k += 1
        }
        z = -1902
        k = 0
        while z < -1030 {
            if k % 3 == 0 { KitStreet.utilityLine(ctx, from: float2(-1125, z + 6.5), to: float2(-625, z + 6.5), spacing: 44) }
            z += 96
            k += 1
        }
    }

    func coverClusters(_ ctx: DecorContext, _ notes: Notes) {
        // Abandoned cars on the verges at the crossings of the old streets, stone garden walls across the big lawns: something to duck behind in the open.
        let xs: [Float] = [-1000, -740]
        var z: Float = -952
        var i = 0
        while z < 100 {
            for x in xs where (i + (x == -1000 ? 0 : 1)) % 2 == 0 {
                let sx: Float = ctx.rng.chance(0.5) ? 1 : -1, sz: Float = ctx.rng.chance(0.5) ? 1 : -1
                KitVehicles.carCluster(ctx, at: float2(x + sx * 11, z + sz * 11), radius: 6, count: 2)
            }
            z += 96
            i += 1
        }
        let core = WRect(-1110, -640, -990, 180)
        for _ in 0..<40 {
            let x = ctx.rng.range(core.x0, core.x1), zz = ctx.rng.range(core.z0, core.z1)
            let len = ctx.rng.range(22, 40)
            let alongX = ctx.rng.chance(0.5)
            let n = KitCover.barricadeLine(ctx, from: float2(x, zz), to: alongX ? float2(x + len, zz) : float2(x, zz + len), kind: .lowWall, runLength: ctx.rng.range(6, 9), gapWidth: 2.6)
            if n > 2 && notes.spots.filter({ $0.label == "garden wall" }).count < 1 { notes.spots.append(("garden wall", float2(x + (alongX ? len / 2 : 0), zz + (alongX ? 0 : len / 2)))) }
        }
    }

    // MARK: houses

    func isEstate(_ r: BuildingRecord) -> Bool {
        let fp = r.footprint
        return max(fp.x1 - fp.x0, fp.z1 - fp.z0) >= 17 && r.floors.count >= 2
    }

    /// The big houses nearest the hill's top and Tarrytown's heart get the rich treatment.
    func hotEstates(_ ctx: DecorContext, summit: float2) -> Set<Int> {
        let ranked = ctx.buildings.filter { $0.purpose == .house && isEstate($0) }
            .sorted { min(length($0.center - summit), length($0.center - Self.heart)) < min(length($1.center - summit), length($1.center - Self.heart)) }
        return Set(ranked.prefix(12).map { $0.id })
    }

    func tier(of r: BuildingRecord, summit: float2, hot: Set<Int>) -> Tier {
        let c = r.center
        let dS = length(c - summit), dH = length(c - Self.heart)
        if isEstate(r) { return hot.contains(r.id) ? .hotEstate : .estate }
        if dH < 130 || dS < 150 { return .core }
        if dH < 240 || dS < 240 { return .full }
        return .light
    }

    /// Which half of the ground floor the first door opens into.
    func frontPart(_ r: BuildingRecord) -> Int {
        guard let d = r.floors.first?.divider, let door = r.doors.first else { return 0 }
        return r.local(door).y < d.b ? 0 : 1
    }

    /// Part of a room, along its long side (fractions 0...1).
    func slice(_ room: DecorRoom, _ t0: Float, _ t1: Float) -> DecorRoom? {
        let r = room.rect
        let a0 = r.a0 + r.width * t0, a1 = r.a0 + r.width * t1
        guard a1 - a0 >= 3.4, r.depth >= 3 else { return nil }
        return DecorRoom(record: room.record, floor: room.floor, rect: DRect(a0, a1, r.b0, r.b1))
    }

    /// Spots along a wall of the given length, nearest an end first (the middle of a house's walls is kept clear for its doors).
    func endSpots(_ len: Float, _ ds: [Float], _ ctx: DecorContext) -> [Float] {
        var out: [Float] = []
        let flip = ctx.rng.chance(0.5)
        for d in ds {
            let t = d / len
            out.append(flip ? 1 - t : t)
            out.append(flip ? t : 1 - t)
        }
        return out
    }

    /// A sofa on the outside wall with a coffee table, and low pieces against the same wall (the dividing wall keeps 0.7 m clear for
    /// its doorways, and tall things stay off windows): the cheapest room that reads as a living room.
    func liteLiving(_ room: DecorRoom, part: Int, divided: Bool, _ ctx: DecorContext, extra: Bool = false) {
        let outer: DecorRoom.Wall = part == 0 ? .b0 : .b1
        let opposite: DecorRoom.Wall = part == 0 ? .b1 : .b0
        let tint = KitHome.upholstery[ctx.rng.int(KitHome.upholstery.count)]
        let len = room.wallLength(outer)
        for (seats, ds) in [(3, [Float(1.3), 1.55, 1.9, 2.4]), (2, [1.0, 1.25, 1.6, 2.0])] {
            for t in endSpots(len, ds, ctx) {
                let p = ctx.placer(room, wall: outer, at: t)
                guard KitHome.sofa(p, seats: seats, tint: tint) else { continue }
                KitHome.rug(p.moved(0, 1.2), width: 2.6, depth: 1.8, style: .border, tint: KitHome.blush, accent: tint)
                KitHome.coffeeTable(p.moved(0, 1.7))
                if !divided { KitHome.tvStand(ctx.placer(room, wall: opposite, at: t), tv: false) }
                if extra {
                    let far = t < 0.5 ? 1 - 1.0 / len : 1.0 / len
                    KitHome.bookshelf(ctx.placer(room, wall: outer, at: far), width: 0.9, height: 0.9)
                    KitHome.pottedPlant(ctx.placer(room, wall: outer, at: t < 0.5 ? 1 - 2.2 / len : 2.2 / len), size: 1.2)
                }
                return
            }
        }
    }

    /// A dining table with chairs standing in an open spot of the room (the middle is kept clear for the doors).
    func liteDining(_ room: DecorRoom, _ ctx: DecorContext, seats: Int = 4) {
        for fa in [Float(0.14), 0.86, 0.3, 0.7, 0.5] {
            for fb in [Float(0.2), 0.5] {
                if KitKitchen.diningSet(ctx.placer(room, u: fa, v: fb), seats: seats) { return }
            }
        }
    }

    /// A bed with a nightstand either side, and a dresser further along the wall.
    func liteBedroom(_ room: DecorRoom, part: Int, divided: Bool, _ ctx: DecorContext) {
        let outer: DecorRoom.Wall = part == 0 ? .b0 : .b1
        let blanket = KitHome.upholstery[ctx.rng.int(KitHome.upholstery.count)]
        let len = room.wallLength(outer)
        for (size, off, ds) in [(KitHome.BedSize.queen, Float(1.2), [Float(1.6), 1.9, 2.4, 3.0]), (.single, 0.8, [1.1, 1.4, 1.8, 2.4])] {
            for t in endSpots(len, ds, ctx) {
                let p = ctx.placer(room, wall: outer, at: t)
                guard KitHome.bed(p, size: size, blanket: blanket, gap: 0.05) else { continue }
                KitHome.nightstand(p.moved(-off, 0), gap: 0.05)
                KitHome.nightstand(p.moved(off, 0), gap: 0.05)
                KitHome.dresser(ctx.placer(room, wall: outer, at: t < 0.5 ? 1 - 1.0 / len : 1.0 / len), width: 1.2, mirror: false)
                return
            }
        }
    }

    func furnishHouse(_ r: BuildingRecord, _ ctx: DecorContext, tier t: Tier) {
        let nF = r.floors.count
        let front = frontPart(r)
        for fi in 0..<nF {
            let divided = r.floors[fi].divider != nil
            let n = r.rooms(r.floors[fi]).count
            for part in 0..<n {
                guard let room = r.room(floor: fi, part: part) else { continue }
                let isFront = part == front
                if fi == 0 {
                    if isFront {
                        switch t {
                        case .hotEstate: KitHome.furnishLivingRoom(room, ctx, lean: true)
                        case .estate: liteLiving(room, part: part, divided: divided, ctx, extra: true)
                        case .core:
                            if !divided && ctx.rng.chance(0.4) { KitHome.furnishStudioFlat(room, ctx, lean: true) } else { KitHome.furnishLivingRoom(room, ctx, lean: true) }
                        case .full:
                            liteLiving(room, part: part, divided: divided, ctx, extra: true)
                            // One big room: the bed goes on the far wall.
                            if !divided {
                                liteBedroom(room, part: 1, divided: false, ctx)
                                liteDining(room, ctx)
                            }
                        case .light:
                            liteLiving(room, part: part, divided: divided, ctx)
                            if !divided && ctx.rng.chance(0.3) { liteBedroom(room, part: 1, divided: false, ctx) }
                        }
                    } else {
                        switch t {
                        case .hotEstate:
                            if room.width >= 14, let a = slice(room, 0, 0.5) { KitKitchen.furnishDiningRoom(a, ctx) }
                            else { KitKitchen.furnishDiningRoom(room, ctx) }
                        case .estate: liteDining(room, ctx, seats: 4)
                        case .core, .full: liteBedroom(room, part: part, divided: divided, ctx)
                        case .light: if ctx.rng.chance(0.25) { liteBedroom(room, part: part, divided: divided, ctx) }
                        }
                    }
                } else {
                    switch t {
                    case .hotEstate:
                        if isFront { KitHome.furnishBedroom(room, ctx, lean: true) }
                        else { liteBedroom(room, part: part, divided: divided, ctx) }
                    case .estate:
                        liteBedroom(room, part: part, divided: divided, ctx)
                    case .core:
                        liteBedroom(room, part: part, divided: divided, ctx)
                    case .full:
                        if isFront { liteBedroom(room, part: part, divided: divided, ctx) }
                    case .light:
                        break
                    }
                }
            }
        }
    }

    func frontDir(_ r: BuildingRecord) -> float2 {
        let fp = r.footprint
        let door = r.doors.first ?? float3(r.center.x, 0, fp.z1)
        let d: [(float2, Float)] = [(float2(0, -1), abs(door.z - fp.z0)), (float2(0, 1), abs(door.z - fp.z1)), (float2(-1, 0), abs(door.x - fp.x0)), (float2(1, 0), abs(door.x - fp.x1))]
        return d.min { $0.1 < $1.1 }!.0
    }

    func yard(_ r: BuildingRecord, _ ctx: DecorContext, tier t: Tier) {
        switch t {
        case .hotEstate:
                            poolYard(r, ctx)
                KitYard.backyard(ctx, rect: KitYard.backRect(r, depth: 16), theme: .cookout, density: 0.3)
                KitYard.frontYard(ctx, house: r, density: 0.5)
                estateGate(r, ctx, chance: 0.8)
        case .estate:
                            KitYard.frontYard(ctx, house: r, density: 0.3)
                if ctx.rng.chance(0.3) { poolYard(r, ctx) }
                estateGate(r, ctx, chance: 0.5)
        case .core:
                            KitYard.frontYard(ctx, house: r, density: 1)
                KitYard.backyard(ctx, rect: KitYard.backRect(r, depth: 9), theme: nil, density: 0.3)
        case .full:
            KitYard.frontYard(ctx, house: r, density: 0.6)
        case .light:
            KitYard.frontYard(ctx, house: r, density: 0.3)
        }
    }

    /// An in-ground pool behind the house with a couple of loungers.
    func poolYard(_ r: BuildingRecord, _ ctx: DecorContext) {
        let f = frontDir(r)
        let back = KitYard.backRect(r, depth: 12)
        let c = back.center
        let site = KitYard.Site(ctx)
        let turn = Placer.turn(facing: -f)
        let side = float2(-f.y, f.x)
        let poolAt = c + (-f) * 1.0
        guard KitYard.put(site, poolAt.x, poolAt.y, turn: turn, w: 7.2, d: 4.4, { KitYard.pool($0, width: 6.4, depth: 3.6) }) else { return }
        for k: Float in [-1, 1] {
            let q = poolAt + side * k * 5.2
            _ = KitYard.put(site, q.x, q.y, turn: turn, w: 1.2, d: 2.2, { KitYard.sunLounger($0) })
        }
    }

    func estateGate(_ r: BuildingRecord, _ ctx: DecorContext, chance: Float) {
        guard ctx.rng.chance(chance), let door = r.doors.first else { return }
        let f = frontDir(r)
        let p = float2(door.x, door.z) + f * 5.6
        let q = ctx.outdoors(p.x, p.y, turn: Placer.turn(facing: -f))
        KitYard.estateGate(q)
    }

    // MARK: towers and offices (Downtown's west edge, the state offices by the Capitol)

    func furnishTower(_ r: BuildingRecord, _ ctx: DecorContext) {
        let office = r.purpose == .office
        let front = frontPart(r)
        for fi in r.floors.indices {
            let n = r.rooms(r.floors[fi]).count
            for part in 0..<n {
                guard let room = r.room(floor: fi, part: part) else { continue }
                if fi == 0 {
                    if part == front {
                        if office { KitOffice.furnishReception(room, ctx) }
                        else if let a = slice(room, 0, 0.3) { KitHome.furnishLivingRoom(a, ctx, lean: true) }
                    } else if let a = slice(room, 0.0, 0.26) {
                        if office { KitOffice.furnishOpenOffice(a, ctx) } else { KitHome.furnishStudioFlat(a, ctx, lean: true) }
                    }
                } else if fi % 2 == 1 && part == (fi / 2) % 2 {
                    let t0: Float = (fi / 2) % 2 == 0 ? 0 : 0.75
                    guard let a = slice(room, t0, t0 + 0.25) else { continue }
                                            if office { if fi % 3 == 0 { KitOffice.furnishMeetingRoom(a, ctx) } else { KitOffice.furnishOpenOffice(a, ctx) } }
                        else { KitHome.furnishStudioFlat(a, ctx, lean: true) }
                }
            }
        }
        if let roof = DecorRoof(record: r), r.hasFlatRoofAccess { KitRooftop.dressRoof(roof, ctx, amount: 0.6) }
        KitRooftop.dressFacade(r, ctx, amount: 0.4)
    }

    func furnishStateOffice(_ r: BuildingRecord, _ ctx: DecorContext) {
        let front = frontPart(r)
        for fi in r.floors.indices {
            let n = r.rooms(r.floors[fi]).count
            for part in 0..<n {
                guard let room = r.room(floor: fi, part: part) else { continue }
                if fi == 0 {
                    if part == front { KitOffice.furnishReception(room, ctx) }
                    else if let a = slice(room, 0.0, 0.5) { KitOffice.furnishOpenOffice(a, ctx) }
                } else if part == front, let a = slice(room, 0.0, 0.5) { KitOffice.furnishOpenOffice(a, ctx) }
            }
        }
        if let roof = DecorRoof(record: r), r.hasFlatRoofAccess { KitRooftop.dressRoof(roof, ctx, amount: 0.6) }
        KitRooftop.dressFacade(r, ctx, amount: 0.4)
    }

    // MARK: pictures

    struct Shots {
        /// Best candidates: kind index -> (building, label).
        var picks: [Int: (BuildingRecord, String)] = [:]
        mutating func consider(_ r: BuildingRecord, _ label: String, _ kind: Int) {
            if picks[kind] == nil { picks[kind] = (r, label) }
        }
    }

    func roomShot(_ ctx: DecorContext, _ r: BuildingRecord, floor f: Int, part: Int, _ label: String) {
        guard let room = r.room(floor: f, part: part) else { return }
        let rr = room.rect
        let eye = r.world(rr.a0 + 0.9, rr.b0 + 0.9, room.y + 1.65)
        let target = r.world(rr.a1 - 1, rr.b1 - 1, room.y + 0.9)
        ctx.showcase(eye, looking: target, label)
    }

    func shoot(_ ctx: DecorContext, summit P: float2, shots: Shots, notes: Notes) {
        let gy = { (p: float2) in ctx.ground(p.x, p.y) }
        ctx.showcase(float3(P.x + 34, gy(P) + 3, P.y + 8), looking: float3(P.x, gy(P) + 2, P.y), "lookout from the east")
        ctx.showcase(float3(P.x + 38, gy(P) + 40, P.y + 30), looking: float3(P.x - 4, gy(P), P.y), "lookout from the air")
        for n in notes.spots where ["ball field", "playground", "garden wall"].contains(n.label) {
            let g = ctx.ground(n.at.x, n.at.y)
            if n.label == "garden wall" {
                ctx.showcase(float3(n.at.x + 16, g + 1.7, n.at.y + 14), looking: float3(n.at.x, g + 0.8, n.at.y), n.label)
            } else {
                ctx.showcase(float3(n.at.x + 12, g + 22, n.at.y + 22), looking: float3(n.at.x, g, n.at.y), n.label)
            }
        }
        for (kind, s) in shots.picks.sorted(by: { $0.key < $1.key }) {
            let (r, label) = s
            let c = r.center
            switch kind {
            case 0:
                roomShot(ctx, r, floor: 0, part: frontPart(r), "\(label) ground floor")
                ctx.showcase(float3(c.x + 22, ctx.ground(c.x, c.y) + 9, c.y + 22), looking: float3(c.x, ctx.ground(c.x, c.y) + 1.5, c.y), "\(label) from outside")
            case 1:
                roomShot(ctx, r, floor: 0, part: frontPart(r), "\(label) ground floor")
            case 3:
                roomShot(ctx, r, floor: 0, part: frontPart(r), "\(label) ground floor")
            case 4:
                if r.floors.count > 1 { roomShot(ctx, r, floor: 1, part: 0, "\(label) upstairs") }
                ctx.showcase(float3(c.x + 14, r.roofY + 14, c.y + 14), looking: float3(c.x, r.roofY, c.y), "\(label) roof")
            default:
                break
            }
        }
    }
}
