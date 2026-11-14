import Foundation
import simd

/// How far West Lake Hills moved from where Austin has it (zero on Austin): added to every Austin coordinate here.
private var ws: float2 { DecorSections.shift(12) }

/// Section 13: West Lake Hills. West Lake Hills: houses on steep cedar hills in the south-west.
/// Decorated with the kits in `Decor/Kits/` (catalog: `Docs/decor/`). See `Docs/decor/SECTIONS.md` for the rules.
///
/// The section is 126 two-storey hill-country mansions (half with a flat, reachable roof) on 8 m lanes, Bee Caves Road
/// running through the north-west and the POI "West Lake Hills" in the middle. The plan:
///  - houses nearest the POI are the landing houses: full great rooms, bedrooms, facade, roof terrace and yard; the
///    further out, the lighter (a budget governor downgrades the far houses so the section stays under budget);
///  - open hillside between the rows gets cover meadows, rock outcrops, a hilltop overlook, an estate pool court,
///    building sites, a roadside market on Bee Caves Road with a traffic jam and a roadblock, and a trailhead.
struct S13WestLakeHills: DecorSectionPlan {
    let name = "West Lake Hills"

    func decorate(_ ctx: DecorContext) {
        WestLakePlan(ctx).run()
    }
}

private final class WestLakePlan {
    let ctx: DecorContext
    let hub = float2(-1600 + ws.x, 1000 + ws.y)
    /// Stay under the section budget with room to spare.
    let boxCap = 92_000
    var foot: [WRect] = []
    var picks: [float2] = []
    var heroes: [BuildingRecord] = []
    var pocketShots: [float2] = []

    init(_ c: DecorContext) {
        ctx = c
        foot = c.buildings.map { $0.footprint }
    }

    // MARK: finding ground

    /// A flat free patch of ground, best score first (lowest), away from buildings and from earlier picks.
    func findFlat(w: Float, d: Float, around c: float2, radius: Float, step: Float = 5, margin: Float = 1.5, buffer: Float = 8,
                  sep: Float = 0, score: ((float2) -> Float)? = nil) -> WRect? {
        var best: WRect?
        var bestScore = Float.greatestFiniteMagnitude
        let n = Int(radius / step)
        for j in -n...n {
            for i in -n...n {
                let p = c + float2(Float(i), Float(j)) * step
                if length(p - c) > radius { continue }
                let r = WRect(p.x - w * 0.5, p.x + w * 0.5, p.y - d * 0.5, p.y + d * 0.5)
                let s = score?(p) ?? length(p - c)
                if s >= bestScore { continue }
                if !ctx.inSection(r.x0, r.z0) || !ctx.inSection(r.x1, r.z1) || !ctx.inSection(r.x0, r.z1) || !ctx.inSection(r.x1, r.z0) { continue }
                if foot.contains(where: { $0.overlaps(r, margin: buffer) }) { continue }
                if sep > 0 && picks.contains(where: { length($0 - p) < sep }) { continue }
                if !ctx.space.isClear(r.inset(-margin), y: 0) { continue }
                best = r
                bestScore = s
            }
        }
        return best
    }

    func pick(_ r: WRect) { picks.append(r.center) }

    func isFree(_ x: Float, _ z: Float) -> Bool { ctx.inSection(x, z) && ctx.space.at(x, z) == 0 }

    func nearDoor(_ x: Float, _ z: Float, _ d: Float) -> Bool {
        for r in ctx.buildings {
            for dr in r.doors where abs(dr.x - x) < d && abs(dr.z - z) < d { return true }
        }
        return false
    }

    /// Loot on free ground near a point (a few tries).
    func loot(near c: float2, radius: Float, tier: Int) {
        guard ctx.lootAdded < ctx.lootBudget else { return }
        for _ in 0..<12 {
            let p = c + float2(ctx.rng.range(-radius, radius), ctx.rng.range(-radius, radius))
            if isFree(p.x, p.y), isFree(p.x + 0.8, p.y), isFree(p.x, p.y + 0.8), !nearDoor(p.x, p.y, 4) {
                ctx.outdoors(p.x, p.y, turn: 0).loot(0, 0, tier: tier)
                ctx.space.mark(WRect(p.x - 0.9, p.x + 0.9, p.y - 0.9, p.y + 0.9), 4)
                return
            }
        }
    }

    // MARK: natural cover

    /// Three to five cedar-hill boulders in a loose group, sunk into the slope. They are cover on open ground.
    @discardableResult
    func outcrop(_ c: float2, spread: Float = 4.5, count: Int? = nil) -> Int {
        let n = count ?? (3 + ctx.rng.int(3))
        var placed = 0
        let models: [(String, Float, float3)] = [("fr_rock_a", 4.2, float3(3.3, 1.5, 3.3)), ("fr_rock_b", 6.7, float3(5.2, 2.1, 5.2)),
                                                 ("fr_rock_c", 2.2, float3(1.7, 0.75, 1.7))]
        for _ in 0..<n {
            let p = c + float2(ctx.rng.range(-spread, spread), ctx.rng.range(-spread, spread))
            let k = ctx.rng.int(10) < 4 ? 0 : (ctx.rng.int(10) < 3 ? 1 : 2)
            let (name, size, solid) = models[k]
            let sc = ctx.rng.range(0.7, 1.05)
            let h = size * 0.5 * sc
            let r = WRect(p.x - h, p.x + h, p.y - h, p.y + h)
            // Every metre under it free, in the section, off the doors.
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
            if !ok || nearDoor(p.x, p.y, 7) { continue }
            let (lo, hi) = ctx.b.groundRange(r.x0, r.x1, r.z0, r.z1)
            if hi - lo > 2.6 { continue }
            ctx.space.mark(r.inset(-0.3), 4)
            let pl = ctx.outdoors(p.x, p.y, turn: 0)
            let y = lo - ctx.ground(p.x, p.y) - 0.35
            pl.prop(name, 0, 0, y: y, yaw: ctx.rng.range(0, 6.28), scale: sc, solid: solid)
            placed += 1
        }
        return placed
    }

    // MARK: hill-country walls

    /// A dry-stone limestone wall segment, sunk into the slope so it stands on any ground a metre or so out of true.
    @discardableResult
    func wallSeg(_ cx: Float, _ cz: Float, len: Float, alongX: Bool, thick: Float = 0.7, h: Float = 1.15) -> Bool {
        let hx = alongX ? len * 0.5 : thick * 0.5, hz = alongX ? thick * 0.5 : len * 0.5
        let r = WRect(cx - hx, cx + hx, cz - hz, cz + hz)
        let nx = max(1, Int((r.x1 - r.x0) / 0.9)), nz = max(1, Int((r.z1 - r.z0) / 0.9))
        for j in 0...nz {
            for i in 0...nx {
                let x = r.x0 + (r.x1 - r.x0) * Float(i) / Float(nx), z = r.z0 + (r.z1 - r.z0) * Float(j) / Float(nz)
                if !isFree(x, z) { return false }
            }
        }
        let (lo, hi) = ctx.b.groundRange(r.x0, r.x1, r.z0, r.z1)
        if hi - lo > 1.2 { return false }
        ctx.space.mark(r.inset(-0.2), 4)
        ctx.b.box(r.x0, r.x1, r.z0, r.z1, lo - 0.5, hi + h, .ashlar, tint: CityTint.limestone, flags: CityBox.solid | CityBox.small)
        ctx.boxesAdded += 1
        return true
    }

    /// A fight pocket made of limestone walls on a hillside: three or four walls round a middle with open corners.
    @discardableResult
    func pocket(_ c: float2) -> Int {
        var n = 0
        let r: Float = 4.3
        let sides: [(Float, Float, Bool)] = [(r, 0, false), (-r, 0, false), (0, r, true), (0, -r, true)]
        let skip = ctx.rng.int(4)
        for (i, s) in sides.enumerated() where i != skip {
            if wallSeg(c.x + s.0, c.y + s.1, len: ctx.rng.range(3.4, 4.8), alongX: s.2) { n += 1 }
        }
        if n > 0 { outcrop(c + float2(ctx.rng.range(-9, 9), ctx.rng.range(-9, 9)), spread: 2, count: 2) }
        return n
    }

    /// A long wall across the slope with gaps, the way ranchers dry-stacked the hills.
    @discardableResult
    func stoneLine(from a: float2, to b: float2, gap: Float = 3.5) -> Int {
        let alongX = abs(b.x - a.x) >= abs(b.y - a.y)
        let L = alongX ? abs(b.x - a.x) : abs(b.y - a.y)
        var t: Float = 0
        var n = 0
        while t < L {
            let seg = min(ctx.rng.range(4, 7), L - t)
            if seg < 2 { break }
            let c = alongX ? float2(min(a.x, b.x) + t + seg * 0.5, a.y) : float2(a.x, min(a.y, b.y) + t + seg * 0.5)
            if wallSeg(c.x, c.y, len: seg, alongX: alongX) { n += 1 }
            t += seg + (ctx.rng.chance(0.5) ? gap : 0.05)
        }
        return n
    }

    // MARK: the plan

    func run() {
        setPieces()
        roads()
        houses()
        meadows()
        rocks()
        showcases()
    }

    /// A picture of something at `c`, from `dist` metres away toward `from`, a few metres up.
    func look(_ c: float2, from dir: float2, dist: Float, up: Float = 4, aim: Float = 1.2, _ label: String) {
        let d = normalize(dir)
        let e = c + d * dist
        let y = max(ctx.ground(e.x, e.y), ctx.ground(c.x, c.y)) + up
        ctx.showcase(float3(e.x, y, e.y), looking: float3(c.x, ctx.ground(c.x, c.y) + aim, c.y), label)
    }

    // MARK: set pieces

    func setPieces() {
        let highScore: (float2) -> Float = { [ctx] p in -ctx.ground(p.x, p.y) }

        // Hilltop overlook above the middle of the POI: a gazebo and a picnic grove, the best view in the hills.
        if let r = findFlat(w: 20, d: 20, around: hub, radius: 300, score: highScore) {
            pick(r)
            let c = r.center
            KitPark.picnicGrove(ctx, at: c, radius: 8, tables: 3)
            KitPark.gazebo(ctx.outdoors(c.x, c.y - 2, turn: 0), size: 4.4)
            KitPark.drinkingFountain(ctx.outdoors(c.x + 6, c.y + 6, turn: 2))
            outcrop(c + float2(-8, 7), spread: 3)
            loot(near: c, radius: 6, tier: 2)
            loot(near: c, radius: 8, tier: 1)
            look(c, from: float2(-1, -1), dist: 16, up: 4, "Hilltop overlook: gazebo and picnic grove above the POI")
        }

        // An estate pool court on flat ground near the middle of the POI.
        if let r = findFlat(w: 20, d: 16, around: hub, radius: 280, sep: 30) {
            pick(r)
            KitYard.poolCourt(ctx, rect: r.inset(1))
            loot(near: r.center, radius: 6, tier: 1)
            look(r.center, from: float2(-1, -1), dist: 17, up: 6, aim: 0.3, "Estate pool court")
        }

        // New houses going up on cleared lots.
        let sites: [float2] = [float2(-1700 + ws.x, 1160 + ws.y), float2(-1480 + ws.x, 640 + ws.y), float2(-1850 + ws.x, 1330 + ws.y)]
        for (i, s) in sites.enumerated() {
            if let r = findFlat(w: 28, d: 24, around: s, radius: 140, sep: 40, score: { p in length(p - s) }) {
                pick(r)
                KitCover.constructionSite(ctx, rect: r, fenced: true)
                loot(near: r.center, radius: 8, tier: 1)
                if i == 0 { look(r.center, from: float2(-1, -1), dist: 22, up: 7, aim: 1.0, "Building site on a cleared hill lot") }
            }
        }

        // A water tank, a cell mast and a shed on the high ground in the north.
        if let r = findFlat(w: 16, d: 16, around: float2(-1450 + ws.x, 450 + ws.y), radius: 180, sep: 40, score: highScore) {
            pick(r)
            let c = r.center
            KitRooftop.waterTank(ctx.outdoors(c.x - 4, c.y - 4, turn: 0))
            KitRooftop.antennaMast(ctx.outdoors(c.x + 4, c.y - 4, turn: 0), height: 13)
            KitRooftop.utilityShed(ctx.outdoors(c.x, c.y + 4, turn: 0))
            KitStreet.utilityLine(ctx, from: float2(c.x - 10, c.y + 8), to: float2(c.x + 10, c.y + 8), spacing: 12)
            KitCover.cluster(ctx, at: c, radius: 8, density: 0.7, style: .urban)
            loot(near: c, radius: 8, tier: 2)
            look(c, from: float2(1, -1), dist: 20, up: 6, aim: 3, "Water tank and cell mast on the north ridge")
        }

        // An estate court (a fenced basketball court) and a ranch paddock with hay, the hill-country way.
        if let r = findFlat(w: 18, d: 26, around: hub + float2(160, -140), radius: 260, sep: 40) {
            pick(r)
            KitPark.courtYard(ctx, at: float2(r.center.x, r.z0 + 3), width: 12, depth: 20, turn: 0)
            loot(near: r.center, radius: 9, tier: 1)
        }
        if let r = findFlat(w: 34, d: 26, around: hub + float2(-190, 150), radius: 300, margin: 0.5, sep: 40) {
            pick(r)
            let c = r.center
            KitPark.fenceEnclosure(ctx, r.inset(1), style: .splitRail, gates: 2)
            KitCover.barricadeLine(ctx, from: float2(c.x - 8, c.y), to: float2(c.x + 8, c.y), kind: .hay, runLength: 5, gapWidth: 3)
            KitYard.shed(ctx.outdoors(c.x + 6, c.y - 8, turn: 0))
            KitYard.firewoodRack(ctx.outdoors(c.x - 9, c.y + 7, turn: 0))
            loot(near: c, radius: 8, tier: 1)
            look(c, from: float2(-1, -1), dist: 24, up: 7, aim: 0.8, "Ranch paddock with hay bales")
        }

        // A trailhead at the south end, where the lanes run out into the greenbelt.
        let th = float2(-1560 + ws.x, 1480 + ws.y)
        if let r = findFlat(w: 18, d: 14, around: th, radius: 160, sep: 30, score: { p in length(p - th) }) {
            pick(r)
            let c = r.center
            KitPark.trailMapKiosk(ctx.outdoors(c.x, c.y, turn: 0))
            KitPark.picnicGrove(ctx, at: c + float2(0, 6), radius: 6, tables: 2)
            KitPark.trailDress(ctx, from: c + float2(0, 8), to: c + float2(30, 70), spacing: 35)
            KitVehicles.driveway(ctx, at: c + float2(-6, -5), turn: 0, cars: 2)
            loot(near: c, radius: 7, tier: 0)
        }
    }

    // MARK: roads

    func roads() {
        // Utility poles down every lane, cedar-country style.
        var sz: Float = 375 + ws.y
        while sz < 1900 + ws.y {
            KitStreet.utilityLine(ctx, from: float2(-2030 + ws.x, sz - 5.5), to: float2(-1190 + ws.x, sz - 5.5), spacing: 46)
            sz += 150
        }
        for x in [Float(-1800) + ws.x, -1400 + ws.x] {
            KitStreet.utilityLine(ctx, from: float2(x + 5.5, 320 + ws.y), to: float2(x + 5.5, 1980 + ws.y), spacing: 52)
        }

        // Cars along the kerb near the middle of the POI.
        ctx.space.allowRoad = true
        for lane in [Float(825) + ws.y, 975 + ws.y, 1125 + ws.y, 1275 + ws.y, 1425 + ws.y] {
            KitVehicles.curbParking(ctx, from: float2(-1900 + ws.x, lane + 2.3), to: float2(-1300 + ws.x, lane + 2.3), density: 0.13)
            KitVehicles.curbParking(ctx, from: float2(-1900 + ws.x, lane - 2.3), to: float2(-1300 + ws.x, lane - 2.3), density: 0.1, reverse: true)
        }
        ctx.space.allowRoad = false

        // Bee Caves Road: a jam, roadblocks either side of it, bus stops and a roadside market.
        let b = float2(-1500 + ws.x, 760 + ws.y), cc = float2(-2048 + ws.x, 1080 + ws.y)
        let d = normalize(cc - b)
        let n = float2(-d.y, d.x)
        func road(_ t: Float) -> float2 { b + (cc - b) * t }
        ctx.space.allowRoad = true
        let jam = road(0.30)
        KitVehicles.carCluster(ctx, at: jam, radius: 12, count: 14)
        let a1 = road(0.14), a2 = road(0.50)
        KitCover.barricadeLine(ctx, from: a1 - n * 8.6, to: a1 + n * 8.6, kind: .jerseyTall, runLength: 6, gapWidth: 3, onRoad: true)
        KitCover.barricadeLine(ctx, from: a2 - n * 8.6, to: a2 + n * 8.6, kind: .mixed, runLength: 6, gapWidth: 3, onRoad: true)
        KitVehicles.policeBlockade(ctx, from: road(0.65) - n * 8, to: road(0.65) + n * 8)
        ctx.space.allowRoad = false
        for (t, side) in [(Float(0.22), Float(1)), (0.58, -1)] {
            for off: Float in [9.3, 10.5, 11.8, 13.0] {
                if KitStreet.busStop(ctx, at: road(t) + n * off * side, toward: -n * side) { break }
            }
        }
        look(jam, from: -d, dist: 26, up: 7, aim: 1.2, "Bee Caves Road: traffic jam and roadblock")
        look(road(0.65), from: d, dist: 24, up: 6, aim: 1.2, "Bee Caves Road: police blockade")

        let m = road(0.38) + n * 38
        if let r = findFlat(w: 24, d: 14, around: m, radius: 150, margin: 0.5, buffer: 6, sep: 20, score: { p in length(p - m) }) {
            pick(r)
            let c = r.center
            KitVehicles.foodTruckRow(ctx, from: float2(r.x0 + 3, r.z0 + 2.5), to: float2(r.x1 - 3, r.z0 + 2.5), serviceSide: 1)
            KitStreet.cluster(ctx, at: c + float2(0, 3), radius: 9, theme: 1)
            KitPark.umbrellaTable(ctx.outdoors(c.x - 8, c.y + 4, turn: 0))
            KitPark.umbrellaTable(ctx.outdoors(c.x + 8, c.y + 5, turn: 0))
            loot(near: c, radius: 8, tier: 1)
            look(c, from: float2(0, 1), dist: 16, up: 5, aim: 1.0, "Roadside market and food trucks off Bee Caves Road")
        } else {
            let c = road(0.38) + n * 14
            KitStreet.cluster(ctx, at: c, radius: 10, theme: 1)
            look(c, from: -n, dist: 18, up: 5, aim: 1.0, "Roadside stalls off Bee Caves Road")
        }
    }

    // MARK: cover meadows

    /// How much of the disc round a point is open ground (0...1).
    func openness(_ c: float2, _ r: Float) -> Float {
        var free = 0, all = 0
        for j in -2...2 {
            for i in -2...2 {
                let p = c + float2(Float(i), Float(j)) * (r * 0.5)
                if length(p - c) > r { continue }
                all += 1
                if isFree(p.x, p.y) { free += 1 }
            }
        }
        return Float(free) / Float(max(1, all))
    }

    func meadows() {
        // Fight pockets on the open hillside between the rows of houses, thickest near the POI.
        let styles: [KitCover.ClusterStyle] = [.urban, .mixed, .junk, .mixed]
        var made = 0
        for (ring, want) in [(Float(120), 5), (Float(240), 8), (Float(360), 8), (Float(480), 7)] {
            for k in 0..<want {
                let ang = (Float(k) + (ring.truncatingRemainder(dividingBy: 240) == 0 ? 0.5 : 0)) / Float(want) * 2 * .pi
                let c0 = hub + float2(cos(ang), sin(ang)) * ring
                // Look around the ideal spot for open ground.
                var best: float2?
                var bestO: Float = 0.7
                for _ in 0..<40 {
                    let p = c0 + float2(ctx.rng.range(-40, 40), ctx.rng.range(-40, 40))
                    if picks.contains(where: { length($0 - p) < 40 }) { continue }
                    if foot.contains(where: { $0.inset(-7).contains(p.x, p.y) }) { continue }
                    let o = openness(p, 7)
                    if o > bestO { bestO = o; best = p }
                }
                guard let c = best else { continue }
                picks.append(c)
                let n = KitCover.cluster(ctx, at: c, radius: 7, density: ring < 300 ? 0.9 : 0.7, style: styles[made % styles.count])
                if n < 3 { pocket(c) }
                loot(near: c, radius: 5, tier: ring < 300 ? 1 : 0)
                made += 1
            }
        }
        // More walled pockets and dry-stone lines over the open hillside.
        var pockets = 0, lines = 0
        for _ in 0..<420 where pockets < 44 {
            let p = hub + float2(ctx.rng.range(-520, 520), ctx.rng.range(-520, 520))
            if picks.contains(where: { length($0 - p) < 26 }) { continue }
            if foot.contains(where: { $0.inset(-6).contains(p.x, p.y) }) { continue }
            if openness(p, 6) < 0.8 { continue }
            picks.append(p)
            if pocket(p) > 1 {
                pockets += 1
                if pocketShots.count < 2 && length(p - hub) < 300 { pocketShots.append(p) }
                if pockets % 3 == 0 { loot(near: p, radius: 4, tier: 0) }
            }
        }
        for _ in 0..<120 where lines < 22 {
            let p = hub + float2(ctx.rng.range(-520, 520), ctx.rng.range(-520, 520))
            let q = ctx.rng.chance(0.5) ? p + float2(ctx.rng.range(24, 40), 0) : p + float2(0, ctx.rng.range(24, 40))
            if foot.contains(where: { $0.inset(-6).contains(p.x, p.y) || $0.inset(-6).contains(q.x, q.y) }) { continue }
            if stoneLine(from: p, to: q) > 2 { lines += 1 }
        }
    }

    // MARK: boulders

    func rocks() {
        // Cedar-hill boulders scattered over the open slopes: cover, and the look of the place.
        let b = ctx.bounds
        var tried = 0
        var made = 0
        while made < 220 && tried < 4000 {
            tried += 1
            let x = ctx.rng.range(max(b.x0, -2030 + ws.x), min(b.x1, -1190 + ws.x)), z = ctx.rng.range(320 + ws.y, 1990 + ws.y)
            if !isFree(x, z) { continue }
            // Bias toward the POI: thin out with distance.
            let dist = length(float2(x, z) - hub)
            if ctx.rng.float() > max(0.25, 1 - dist / 900) { continue }
            made += outcrop(float2(x, z)) > 0 ? 1 : 0
        }
    }

    // MARK: houses

    enum RoomKind { case living, lounge, den, kitchen, dining, bedroom, studio }

    /// One half (left or right of the middle) of a room: a smaller room for the lighter treatment.
    func half(_ room: DecorRoom, left: Bool) -> DecorRoom {
        let r = room.rect
        let mid = (r.a0 + r.a1) * 0.5
        return DecorRoom(record: room.record, floor: room.floor, rect: left ? DRect(r.a0, mid, r.b0, r.b1) : DRect(mid, r.a1, r.b0, r.b1))
    }

    func furnish(_ room: DecorRoom, _ k: RoomKind, lean: Bool) {
        switch k {
        case .living: KitHome.furnishLivingRoom(room, ctx, lean: lean)
        case .lounge: KitHome.furnishLounge(room, ctx, lean: lean)
        case .den: KitHome.furnishDen(room, ctx, lean: lean)
        case .kitchen: KitKitchen.furnishKitchen(room, ctx)
        case .dining: KitKitchen.furnishDiningRoom(room, ctx)
        case .bedroom: KitHome.furnishBedroom(room, ctx, lean: lean)
        case .studio: KitHome.furnishStudioFlat(room, ctx, lean: lean)
        }
    }

    func houses() {
        let order = ctx.buildings.sorted { length($0.center - hub) < length($1.center - hub) }
        var roofN = 0
        for (rank, r) in order.enumerated() {
            var level = rank < 24 ? 3 : (rank < 62 ? 2 : 1)
            // Never run past the cap: the far houses give way.
            let left = order.count - rank
            if boxCap - ctx.boxesAdded < 1300 + (left - 1) * 220 { level = min(level, rank < 24 ? 2 : 1) }
            if boxCap - ctx.boxesAdded < 700 + (left - 1) * 220 { level = 1 }
            let hero = rank < 10 && level == 3
            interior(r, level: level, hero: hero, extra: rank < 92)
            // The outside: a pool behind some landing houses, then the yard, facade and roof.
            if level == 3, let br = backRect(r) { KitYard.backyard(ctx, rect: br, theme: rank % 3 == 1 ? .pool : nil, density: 1) }
            KitYard.dressHouseYard(ctx, house: r, density: level == 3 ? 0.9 : (level == 2 ? 0.55 : 0.3))
            frontage(r, walls: level == 1 ? 1 : 2, cars: level == 3 && rank % 2 == 0 ? 1 + rank % 3 % 2 : (level == 2 && rank % 3 == 0 ? 1 : 0))
            if level >= 2 && rank % 2 == 1 { loot(near: r.center + streetDir(r) * 11, radius: 4, tier: level == 3 ? 1 : 0) }
            if level == 3 { KitRooftop.dressFacade(r, ctx, amount: 0.5) }
            if r.hasFlatRoofAccess, let roof = DecorRoof(record: r) {
                let flavors: [KitRooftop.RoofFlavor] = level == 3 ? [.lounge, .garden, .lounge, .solar, .garden, .mechanical] : [.garden, .solar, .mechanical]
                KitRooftop.dressRoof(roof, ctx, flavor: flavors[roofN % flavors.count], amount: level == 3 ? 1.0 : 0.6)
                roofN += 1
            }
            r.furnished = true
            if hero || (level == 3 && heroes.count < 12) { heroes.append(r) }
        }
    }

    /// The direction from a house's middle to the side its lane is on (the door whose approach meets the road).
    func streetDir(_ r: BuildingRecord) -> float2 {
        for d in r.doors {
            let out = normalize(float2(d.x, d.z) - r.center)
            for dist: Float in [4, 7, 10, 13] {
                let q = float2(d.x, d.z) + out * dist
                if ctx.space.at(q.x, q.y) == 1 { return out }
            }
        }
        guard let d = r.doors.first else { return float2(0, 1) }
        return normalize(float2(d.x, d.z) - r.center)
    }

    /// Low limestone garden walls either side of the front path, and a car or two up the drive.
    func frontage(_ r: BuildingRecord, walls: Int, cars: Int) {
        let sd = streetDir(r)
        let f = r.footprint, c = r.center
        let alongZ = abs(sd.y) >= abs(sd.x)
        let out: Float = 4.4
        var placed = 0
        for side: Float in [-1, 1] where placed < walls {
            let off = side * ctx.rng.range(6.0, 7.5)
            let ok: Bool
            if alongZ {
                let z = (sd.y > 0 ? f.z1 : f.z0) + sd.y * out
                ok = !nearDoor(c.x + off, z, 3.5) && wallSeg(c.x + off, z, len: ctx.rng.range(3.6, 5), alongX: true)
            } else {
                let x = (sd.x > 0 ? f.x1 : f.x0) + sd.x * out
                ok = !nearDoor(x, c.y + off, 3.5) && wallSeg(x, c.y + off, len: ctx.rng.range(3.6, 5), alongX: false)
            }
            if ok { placed += 1 }
        }
        if cars > 0 {
            // Up the side drive, nose to the lane.
            if alongZ {
                let x = f.x1 + 3.6
                KitVehicles.driveway(ctx, at: float2(x, sd.y > 0 ? c.y - 4 : c.y + 4), turn: sd.y > 0 ? 0 : 2, cars: cars)
            } else {
                let z = f.z1 + 3.6
                KitVehicles.driveway(ctx, at: float2(sd.x > 0 ? c.x - 4 : c.x + 4, z), turn: sd.x > 0 ? 3 : 1, cars: cars)
            }
        }
    }

    /// The ground behind a house (the side away from its lane).
    func backRect(_ r: BuildingRecord) -> WRect? {
        let f = r.footprint
        let v = -streetDir(r)
        if abs(v.y) >= abs(v.x) {
            return v.y > 0 ? WRect(f.x0, f.x1, f.z1 + 1, f.z1 + 15) : WRect(f.x0, f.x1, f.z0 - 15, f.z0 - 1)
        }
        return v.x > 0 ? WRect(f.x1 + 1, f.x1 + 15, f.z0, f.z1) : WRect(f.x0 - 15, f.x0 - 1, f.z0, f.z1)
    }

    func interior(_ r: BuildingRecord, level: Int, hero: Bool, extra: Bool) {
        let lean = !hero
        let a = ctx.rng.int(100)
        let frontKind: RoomKind = a < 50 ? .living : (a < 75 ? .lounge : .den)
        let upperKinds: [RoomKind] = [.bedroom, .studio, .bedroom, .den]
        let leftFirst = ctx.rng.int(2) == 0
        switch level {
        case 3:
            if let g = r.room(floor: 0, part: 0) { furnish(g, frontKind, lean: lean) }
            if let g = r.room(floor: 0, part: 1) { furnish(g, ctx.rng.int(100) < 75 ? .kitchen : .dining, lean: lean) }
            for f in 1..<max(1, r.floors.count) {
                if let u = r.room(floor: f, part: 0) { furnish(u, .bedroom, lean: lean) }
                if let u = r.room(floor: f, part: 1) { furnish(u, upperKinds[ctx.rng.int(upperKinds.count)], lean: true) }
            }
        case 2:
            if let g = r.room(floor: 0, part: 0) { furnish(g, frontKind == .lounge ? .living : frontKind, lean: true) }
            if let g = r.room(floor: 0, part: 1) { furnish(half(g, left: leftFirst), .kitchen, lean: true) }
            for f in 1..<max(1, r.floors.count) {
                if let u = r.room(floor: f, part: 0) { furnish(u, .bedroom, lean: true) }
            }
        default:
            if let g = r.room(floor: 0, part: 0) { furnish(half(g, left: leftFirst), .living, lean: true) }
            if extra, let g = r.room(floor: 0, part: 1) { furnish(half(g, left: !leftFirst), .dining, lean: true) }
            for f in 1..<max(1, r.floors.count) {
                if let u = r.room(floor: f, part: 1) { furnish(half(u, left: !leftFirst), .bedroom, lean: true) }
            }
        }
    }

    // MARK: showcases

    func showcases() {
        guard let h = heroes.first else { return }
        // Inside the first landing house: the great room, the kitchen and a bedroom.
        for (f, part, label) in [(0, 0, "Great room of a hilltop mansion"), (0, 1, "Kitchen and dining of a hilltop mansion"), (1, 0, "Master bedroom upstairs")] {
            guard let room = h.room(floor: f, part: part) else { continue }
            let mid = (room.rect.b0 + room.rect.b1) * 0.5
            let eye = h.world(room.rect.a0 + 1.4, mid, room.y + 1.6)
            let target = h.world(room.rect.a1 - 2.5, mid, room.y + 0.9)
            ctx.showcase(eye, looking: target, label)
        }
        if heroes.count > 3 {
            let h2 = heroes[3]
            if let room = h2.room(floor: 0, part: 0) {
                let mid = (room.rect.b0 + room.rect.b1) * 0.5
                ctx.showcase(h2.world(room.rect.a1 - 1.4, mid, room.y + 1.6), looking: h2.world(room.rect.a0 + 2.5, mid, room.y + 0.9), "Second landing house, great room from the other end")
            }
        }
        // A landing house from its lane, and a roof terrace.
        look(h.center, from: streetDir(h), dist: 30, up: 3, aim: 4, "A landing house from the lane")
        if let rh = heroes.first(where: { $0.hasFlatRoofAccess }) {
            let c = rh.center
            ctx.showcase(float3(c.x - 8, rh.roofY + 1.8, c.y - 6), looking: float3(c.x + 4, rh.roofY + 0.8, c.y + 3), "Roof terrace of a landing house")
        }
        for (i, p) in pocketShots.enumerated() { look(p, from: float2(i == 0 ? 1 : -1, -1), dist: 15, up: 5, aim: 0.8, "Hillside limestone pocket and boulders") }
        if heroes.count > 5 {
            let hb = heroes[5]
            look(hb.center, from: -streetDir(hb), dist: 26, up: 4, aim: 2.5, "Back yard of a landing house")
        }
    }
}
