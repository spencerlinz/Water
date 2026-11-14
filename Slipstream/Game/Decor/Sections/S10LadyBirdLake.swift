import Foundation
import simd

/// Section 10: Lady Bird Lake. The river and its banks: Auditorium Shores, the hike-and-bike trail, docks and boathouses,
/// the bridges and their approaches. Decorated with the kits in `Decor/Kits/` (catalog: `Docs/decor/`).
///
/// Plan:
/// - the 17 buildings (riverside apartments, cottages) are furnished, the apartments with yards, parking and roofs;
/// - every road bridge gets a stalled traffic jam, a police blockade on the big ones, wrecks, lamps and roadblocks at the
///   heads; the footbridge and the rail bridge get staggered cover (decks have their own placement area, `DeckArea`);
/// - Auditorium Shores is the festival lawn (food trucks, tents, a dog park, barbecue, playground, a rowing landing, the
///   statue on the trail, fight pockets, cars at the kerb); Zilker's lakeside gets boat landings, groves and ruins; the
///   bank east of Congress gets a bandshell terrace cut into the slope;
/// - the whole shore is dressed with docks, kayak racks, boats, lifeguard towers, reeds and rocks (denser where people
///   land), with loot docks and stone overlook terraces every so often;
/// - the hike-and-bike trail on both banks gets signs, benches, lamps and rest stops;
/// - the bank crest gets cover pockets and rest stops, the slope gets rocks, the foot of every bridge a camp.
struct S10LadyBirdLake: DecorSectionPlan {
    let name = "Lady Bird Lake"

    func decorate(_ ctx: DecorContext) {
        let bank = Riverbank()
        var overlooks: [float2] = []
        furnishBuildings(ctx)
        bridges(ctx, bank)
        auditoriumShores(ctx)
        zilkerLakeside(ctx)
        eastParks(ctx, bank)
        overlookTerraces(ctx, bank, &overlooks)
        underBridges(ctx, bank)
        boardwalks(ctx, bank)
        shoreRichZones(ctx, bank)
        crestPockets(ctx, bank)
        parkNodes(ctx, bank)
        lootDocks(ctx, bank)
        trails(ctx)
        shoreDressing(ctx, bank)
        showcases(ctx, bank, overlooks)
    }
}

// MARK: river geometry

private struct Reach {
    var c: float2
    /// Unit normal pointing to the first bank (north, or east where the river runs north-south).
    var n: float2
    var w: Float
}

/// The river's middle line resampled every 8 m, with each point's normal and half width, so a bank line is
/// `point(i, side, off)`: `off` metres beyond the water's edge on side +1 (north / east) or -1 (south / west).
private final class Riverbank {
    var st: [Reach] = []
    init() {
        let line = AustinLand.river
        var pts: [float2] = []
        for i in 0..<(line.count - 1) {
            let a = line[i], b = line[i + 1]
            let len = simd_length(b - a)
            var d: Float = 0
            while d < len { pts.append(a + (b - a) * (d / len)); d += 8 }
        }
        pts.append(line.last!)
        for i in pts.indices {
            let a = pts[max(0, i - 3)], b = pts[min(pts.count - 1, i + 3)]
            let t = simd_normalize(b - a)
            st.append(Reach(c: pts[i], n: float2(t.y, -t.x), w: AustinLand.riverHalfWidth(pts[i].y)))
        }
    }

    func p(_ i: Int, _ side: Float, _ off: Float) -> float2 { st[i].c + st[i].n * side * (st[i].w + off) }

    /// Station indices whose river middle is inside the playable map and has x in a range.
    func range(_ x0: Float, _ x1: Float) -> [Int] {
        st.indices.filter { st[$0].c.x >= x0 && st[$0].c.x < x1 && abs(st[$0].c.y) < 1880 }
    }

    func nearest(x: Float) -> Int {
        var best = 0
        var bd = Float.greatestFiniteMagnitude
        for i in st.indices where abs(st[i].c.x - x) < bd && abs(st[i].n.x) < 0.5 { bd = abs(st[i].c.x - x); best = i }
        return best
    }
}

// MARK: buildings

private func furnishBuildings(_ ctx: DecorContext) {
    for r in ctx.buildings {
        switch r.purpose {
        case .apartment:
            // Riverside blocks: furnished flats, balconies, and a roof worth fighting over.
            for room in r.allRooms { KitHome.furnishHome(room, ctx, lean: room.floor.index > 0) }
            KitRooftop.dressFacade(r, ctx)
            if let roof = DecorRoof(record: r) {
                let flavors: [KitRooftop.RoofFlavor] = [.lounge, .garden, .solar, .lounge, .auto]
                KitRooftop.dressRoof(roof, ctx, flavor: flavors[r.id % flavors.count])
            }
            // The lawn between the block and the river.
            let f = r.footprint
            KitYard.backyard(ctx, rect: WRect(f.x0 - 3, f.x1 + 3, 481, 499), theme: r.id % 2 == 0 ? .pool : .cookout, density: 0.8)
            if r.id % 2 == 1 { KitVehicles.parkingLot(ctx, area: WRect(f.x0, f.x1, f.z1 + 1.5, f.z1 + 7.2), fill: 0.55, maxVehicles: 10) }
        case .house:
            for room in r.allRooms { KitHome.furnishHome(room, ctx, lean: false) }
            KitYard.dressHouseYard(ctx, house: r, density: 0.9)
        default:
            for room in r.allRooms { KitHome.furnishHome(room, ctx, lean: true) }
        }
        r.furnished = true
    }
}

// MARK: bridges

/// A bridge deck's own area: the map's decks are over water, which the outdoor area refuses, so decks keep their own
/// list of taken rectangles.
private final class DeckArea: DecorArea {
    let bounds: WRect
    var taken: [WRect] = []
    init(_ b: WRect) { bounds = b }
    func isClear(_ r: WRect, y: Float) -> Bool {
        guard r.x0 >= bounds.x0 - 0.001, r.x1 <= bounds.x1 + 0.001, r.z0 >= bounds.z0 - 0.001, r.z1 <= bounds.z1 + 0.001 else { return false }
        return !taken.contains { $0.overlaps(r) }
    }
    func claim(_ r: WRect, y: Float) { taken.append(r) }
}

private struct Deck {
    var x0: Float, x1: Float, zn: Float, zs: Float, top: Float
    var width: Float { x1 - x0 }
    var mid: float2 { float2((x0 + x1) * 0.5, (zn + zs) * 0.5) }
}

private struct BridgeSpec {
    var x: Float
    var width: Float
    var kind: Int          // 0 road, 1 footbridge, 2 rail
    var jam: Float         // traffic density
    var blockade: Bool
    var wrecks: Int
}

/// Where a bridge's deck runs, found the way the map found it.
private func deckFor(_ ctx: DecorContext, x: Float, width: Float) -> Deck {
    let top = AustinLand.deckTop
    var best: Float = 0, bd = Float.greatestFiniteMagnitude
    for z in stride(from: Float(-1500), through: 1000, by: 2) {
        let d = AustinLand.distance(float2(x, z), AustinLand.river).d
        if d < bd { bd = d; best = z }
    }
    var zn = best, zs = best
    while zn > best - 500 && ctx.ground(x, zn) < top - 0.05 { zn -= 1 }
    while zs < best + 500 && ctx.ground(x, zs) < top - 0.05 { zs += 1 }
    return Deck(x0: x - width * 0.5, x1: x + width * 0.5, zn: zn - 2, zs: zs + 2, top: top)
}

private func bridges(_ ctx: DecorContext, _ bank: Riverbank) {
    let specs: [BridgeSpec] = AustinPlan.current.kind == .compact ? [
        BridgeSpec(x: 0, width: 30, kind: 0, jam: 0.55, blockade: true, wrecks: 4),        // Congress Avenue
        BridgeSpec(x: -170, width: 20, kind: 0, jam: 0.4, blockade: false, wrecks: 2),     // South First
        BridgeSpec(x: -600, width: 26, kind: 0, jam: 0.5, blockade: true, wrecks: 3),      // Lamar
        BridgeSpec(x: -520, width: 6, kind: 1, jam: 0, blockade: false, wrecks: 0),        // the footbridge
        BridgeSpec(x: -800, width: 32, kind: 0, jam: 0.4, blockade: true, wrecks: 3),      // MoPac
        BridgeSpec(x: AustinPlan.current.railX, width: 8, kind: 2, jam: 0, blockade: false, wrecks: 0),  // the railway
        BridgeSpec(x: 560, width: 40, kind: 0, jam: 0.5, blockade: true, wrecks: 5),       // I-35
    ] : [
        BridgeSpec(x: 0, width: 30, kind: 0, jam: 0.55, blockade: true, wrecks: 4),        // Congress Avenue
        BridgeSpec(x: -170, width: 20, kind: 0, jam: 0.4, blockade: false, wrecks: 2),     // South First
        BridgeSpec(x: -600, width: 26, kind: 0, jam: 0.5, blockade: true, wrecks: 3),      // Lamar
        BridgeSpec(x: -520, width: 6, kind: 1, jam: 0, blockade: false, wrecks: 0),        // the footbridge
        BridgeSpec(x: 1500, width: 20, kind: 0, jam: 0.35, blockade: false, wrecks: 2),    // Pleasant Valley
        BridgeSpec(x: -1150, width: 32, kind: 0, jam: 0.4, blockade: true, wrecks: 3),     // MoPac
        BridgeSpec(x: 1050, width: 8, kind: 2, jam: 0, blockade: false, wrecks: 0),        // the railway
        BridgeSpec(x: 560, width: 40, kind: 0, jam: 0.5, blockade: true, wrecks: 5),       // I-35
    ]
    for s in specs {
        let deck = deckFor(ctx, x: s.x, width: s.width)
        let area = DeckArea(WRect(deck.x0 + 0.6, deck.x1 - 0.6, deck.zn + 5, deck.zs - 5))
        func at(_ x: Float, _ z: Float, _ turn: Int) -> Placer {
            Placer(ctx.b, origin: float3(x, deck.top + 0.03, z), facing: turn, area: area, interior: false, ctx: ctx)
        }
        let site = KitVehicles.Site(bounds: area.bounds, place: { x, z, t in at(x, z, t) })
        let zmid = deck.mid.y
        let roadX0 = deck.x0 + 3.2, roadX1 = deck.x1 - 3.2

        switch s.kind {
        case 0:
            // Police blockade across the middle (claimed first), wrecks either side of it, then the stalled lanes.
            var r = ctx.rng
            if s.blockade {
                KitVehicles.blockade(site, &r, from: float2(roadX0, zmid), to: float2(roadX1, zmid))
            }
            for k in 0..<s.wrecks {
                let lane = roadX0 + r.range(0.1, 0.9) * (roadX1 - roadX0)
                let dz = (r.chance(0.5) ? 1 : -1) * r.range(14, 60) + (k % 2 == 0 ? 0 : 20)
                let piece: KitCover.Piece = [.carWreck, .carFlipped, .truckWreck, .carWreck][k % 4]
                let p = at(lane, zmid + dz, r.int(4)).moved(0, -piece.size.depth * 0.5)
                KitCover.build(piece, p, variant: r.int(1000), gap: 1.2)
            }
            let W = roadX1 - roadX0
            let lanes = max(2, Int(W / 3.5))
            let laneW = W / Float(lanes)
            let kinds: [KitVehicles.Kind] = [.sedan, .sedan, .hatchback, .suv, .suv, .pickup, .van, .taxi, .boxTruck, .coveredCar, .sedan, .bus]
            let z0 = deck.zn + 8, z1 = deck.zs - 8
            let gapA: Float = s.blockade ? 9 : 0
            for i in 0..<lanes {
                let lx = roadX0 + (Float(i) + 0.5) * laneW
                let heavy = i % 2 == 0
                let d = s.jam * (heavy ? 1.0 : 0.45)
                let reverse = i >= lanes / 2
                if s.blockade {
                    // Cars queue up to the blockade from both ends.
                    KitVehicles.line(site, &r, from: float2(lx, z0), to: float2(lx, zmid - gapA), kinds: kinds, density: d, gapMin: 0.8, gapMax: 4.5, reverse: reverse)
                    KitVehicles.line(site, &r, from: float2(lx, zmid + gapA + 8), to: float2(lx, z1), kinds: kinds, density: d, gapMin: 0.8, gapMax: 4.5, reverse: reverse)
                } else {
                    KitVehicles.line(site, &r, from: float2(lx, z0), to: float2(lx, z1), kinds: kinds, density: d * 0.8, gapMin: 1.0, gapMax: 6, reverse: reverse)
                }
            }
            ctx.rng = r
            // Lamps on both footways, every 30 m.
            var z = deck.zn + 16
            var side = 0
            while z < deck.zs - 12 {
                for (lx, t) in [(deck.x0 + 1.7, 3), (deck.x1 - 1.7, 1)] {
                    let p = at(lx, z + (t == 3 ? 0 : 15), t)
                    KitStreet.streetLamp(p, height: 6.2, arm: 1.2, double: false)
                }
                z += 30
                side += 1
            }
            // Loot behind the blockade and by the wrecks.
            for k in 0..<(s.blockade ? 3 : 1) where ctx.lootAdded < 100 {
                let lx = roadX0 + (Float(k) + 0.8) * (roadX1 - roadX0) / 3.4
                let lz = zmid + (k % 2 == 0 ? 9.5 : -9.5)
                let q = at(lx, lz, 0)
                if q.reserve(-0.6, 0.6, -0.6, 0.6, gap: 0.3) { q.loot(0, 0, tier: 2) }
            }
            // Roadblocks on the approaches: jersey barriers with gaps, a sandbag line behind.
            KitCover.barricadeLine(ctx, from: float2(deck.x0 + 1, deck.zn - 7), to: float2(deck.x1 - 1, deck.zn - 7), kind: .jersey, runLength: 7, gapWidth: 3.2, onRoad: true)
            KitCover.barricadeLine(ctx, from: float2(deck.x0 + 1, deck.zs + 7), to: float2(deck.x1 - 1, deck.zs + 7), kind: .jersey, runLength: 7, gapWidth: 3.2, onRoad: true)
            KitCover.barricadeLine(ctx, from: float2(deck.x0 + 3, deck.zn - 12), to: float2(deck.x1 - 3, deck.zn - 12), kind: .sandbag, runLength: 5, gapWidth: 3.0, onRoad: true)
            KitCover.barricadeLine(ctx, from: float2(deck.x0 + 3, deck.zs + 12), to: float2(deck.x1 - 3, deck.zs + 12), kind: .sandbag, runLength: 5, gapWidth: 3.0, onRoad: true)
        case 1:
            // The footbridge: staggered sandbag walls leave a 2.5 m weave, a bench halfway.
            var z = deck.zn + 30
            var k = 0
            while z < deck.zs - 20 {
                let left = k % 2 == 0
                let p = at(deck.x0 + (left ? 1.9 : 4.1), z, 0).moved(0, -0.3)
                KitCover.build(.sandbagWall, p, variant: k % 3, gap: 0.1)
                z += 24
                k += 1
            }
            var zl = deck.zn + 55
            while zl < deck.zs - 40 {
                KitStreet.lampPost(at(deck.x0 + 3, zl, 0))
                zl += 48
            }
        default:
            // The railway bridge: a few crate stacks staggered along the track bed.
            var z = deck.zn + 25
            var k = 0
            while z < deck.zs - 20 {
                let left = k % 2 == 0
                let p = at(deck.x0 + (left ? 1.7 : 5.4), z, 0).moved(0, -0.5)
                KitCover.build(k % 3 == 2 ? .cratesBig : .crates, p, variant: k, gap: 0.1)
                z += 21
                k += 1
            }
        }
    }
}

// MARK: Auditorium Shores

private func loot(_ ctx: DecorContext, _ x: Float, _ z: Float, tier: Int) {
    let p = ctx.outdoors(x, z, turn: 0)
    if p.reserve(-0.6, 0.6, -0.6, 0.6, gap: 0.3) { p.loot(0, 0, tier: tier) }
}

private func auditoriumShores(_ ctx: DecorContext) {
    // The statue on the trail: a plinth, the bronze, a bench either side and lanterns.
    statuePlaza(ctx, at: float2(-206, 417))
    // The crowd lane in front of the stage stays open.
    ctx.space.claim(WRect(-384, -338, 408, 428), y: 0)
    // Rowing and paddle landing in the middle of the shore.
    KitWaterfront.boathouseLanding(ctx, at: float2(-296, 443), toward: float2(0, -1))
    // Festival: food trucks along the road edge, tents, toilets, bleachers beside the stage.
    KitVehicles.foodTruckRow(ctx, from: float2(-336, 450.5), to: float2(-236, 450.5), serviceSide: 1)
    for (x, z) in [(-326.0, 441.0), (-318.0, 445.0), (-246.0, 441.0)] as [(Float, Float)] {
        KitPark.vendorTent(ctx.outdoors(x, z, turn: 2), size: 3.0, canopy: x < -300 ? KitPark.whitePaint : KitPark.toyBlue, trim: KitPark.toyOrange)
    }
    for x in [Float(-338), -334] { KitCover.place(.toilet, ctx, x, 454, turn: 2) }
    KitPark.bleachers(ctx.outdoors(-343, 438, turn: 1), rows: 4, width: 8)
    KitPark.bleachers(ctx.outdoors(-343, 449, turn: 1), rows: 3, width: 6)
    // Dog park, barbecue, playground, groves.
    KitPark.fenceEnclosure(ctx, WRect(-188, -150, 430, 452), style: .chainLink, gates: 2)
    for (x, z, t) in [(-178.0, 441.0, 0), (-160.0, 441.0, 2)] as [(Float, Float, Int)] {
        KitStreet.bench(ctx.outdoors(x, z, turn: t))
    }
    KitPark.drinkingFountain(ctx.outdoors(-169, 433, turn: 0))
    KitPark.litterBins(ctx.outdoors(-185, 447, turn: 0))
    KitCover.place(.tires, ctx, -172, 446, turn: 0, variant: 1)
    KitCover.place(.lowWall, ctx, -164, 436, turn: 1, variant: 2)
    KitCover.place(.hay, ctx, -179, 435, turn: 0, variant: 3)
    KitPark.barbecueArea(ctx, at: float2(-108, 452), turn: 2)
    KitPark.playground(ctx, at: float2(-52, 436), radius: 9)
    KitPark.picnicGrove(ctx, at: float2(-228, 436), radius: 11)
    KitPark.picnicGrove(ctx, at: float2(-130, 424), radius: 7)
    // Fight pockets on the open lawn, with car clusters where the crowd parks.
    KitCover.cluster(ctx, at: float2(-300, 424), radius: 8, style: .urban)
    KitCover.cluster(ctx, at: float2(-262, 432), radius: 9, style: .mixed)
    KitCover.cluster(ctx, at: float2(-200, 424), radius: 9, style: .urban)
    KitCover.cluster(ctx, at: float2(-92, 428), radius: 8, style: .urban)
    KitCover.cluster(ctx, at: float2(-30, 420), radius: 7, style: .military)
    KitVehicles.carCluster(ctx, at: float2(-210, 446), radius: 8, count: 5)
    KitVehicles.carCluster(ctx, at: float2(-70, 450), radius: 6, count: 3)
    // Cars along the kerb of the road behind the lawn.
    ctx.space.allowRoad = true
    KitVehicles.curbParking(ctx, from: float2(-396, 459.4), to: float2(-40, 459.4), density: 0.5)
    ctx.space.allowRoad = false
    // The stage: its top is a perch with loot, the lawn has some scattered.
    let sy = ctx.ground(-360, 440)
    for (x, z) in [(-366.0, 436.0), (-356.0, 443.0)] as [(Float, Float)] {
        ctx.b.addLoot(float3(x, sy + 1.42, z), tier: 2)
        ctx.lootAdded += 1
    }
    for (x, z, t) in [(-345.0, 432.0, 2), (-320.0, 435.0, 2), (-250.0, 424.0, 1), (-150.0, 424.0, 1), (-60.0, 424.0, 1), (-195.0, 440.0, 1)] as [(Float, Float, Int)] {
        loot(ctx, x, z, tier: t)
    }
}

/// A small plaza on the trail: a stone plinth with a statue, benches facing it, lanterns.
private func statuePlaza(_ ctx: DecorContext, at c: float2) {
    let p = ctx.outdoors(c.x, c.y, turn: 0)
    guard p.reserve(-1.0, 1.0, -1.0, 1.0, gap: 0.6) else { return }
    p.box(-0.9, 0.9, -0.9, 0.9, -0.4, 0.35, .ashlar, tint: CityTint.limestone)
    p.box(-0.6, 0.6, -0.6, 0.6, 0.35, 1.0, .ashlar, tint: CityTint.limestone)
    p.prop("gothic_statue", 0, 0, y: 1.0, yaw: .pi, scale: 0.8, solid: nil)
    KitStreet.bench(ctx.outdoors(c.x - 3.2, c.y - 0.5, turn: 3))
    KitStreet.bench(ctx.outdoors(c.x + 3.2, c.y - 0.5, turn: 1))
    KitWaterfront.lanternPost(ctx.outdoors(c.x - 2.2, c.y + 2.2, turn: 0))
    KitWaterfront.lanternPost(ctx.outdoors(c.x + 2.2, c.y + 2.2, turn: 0))
}

// MARK: Zilker's lakeside

private func zilkerLakeside(_ ctx: DecorContext) {
    KitWaterfront.boathouseLanding(ctx, at: float2(-880, 440), toward: float2(0, -1))
    KitWaterfront.boathouseLanding(ctx, at: float2(-700, 438), toward: float2(0, -1))
    KitWaterfront.ruins(ctx, at: float2(-1030, 440), size: float2(16, 12))
    KitWaterfront.wildGround(ctx, at: float2(-762, 430), radius: 14, density: 0.9)
    KitPark.picnicGrove(ctx, at: float2(-985, 436), radius: 9)
    KitPark.picnicGrove(ctx, at: float2(-800, 442), radius: 9)
    KitPark.barbecueArea(ctx, at: float2(-930, 453), turn: 2)
    KitVehicles.boatYard(ctx, area: WRect(-846, -812, 436, 452), fill: 0.6)
    for (x, z, st) in [(-960.0, 430.0, KitCover.ClusterStyle.urban), (-840.0, 428.0, .mixed), (-740.0, 428.0, .urban), (-1060.0, 426.0, .junk)] as [(Float, Float, KitCover.ClusterStyle)] {
        KitCover.cluster(ctx, at: float2(x, z), radius: 9, style: st)
    }
    for (x, z) in [(-880.0, 432.0), (-700.0, 430.0), (-985.0, 428.0), (-1030.0, 440.0), (-800.0, 430.0)] as [(Float, Float)] {
        loot(ctx, x, z, tier: 1)
    }
}

// MARK: under the bridges

private func underBridges(_ ctx: DecorContext, _ bank: Riverbank) {
    for x in AustinPlan.current.kind == .compact ? [Float(0), -170, -600, 560, -800] : [Float(0), -170, -600, 560, 1500, -1150] {
        let i = bank.nearest(x: x)
        for side in [Float(1), -1] {
            for (dx, off, k) in [(Float(-8), Float(13), 0), (8, 15, 1)] {
                let q = bank.p(i, side, off) + float2(dx, 0)
                if k == 0 {
                    KitCover.cluster(ctx, at: q, radius: 7, density: 0.9, style: .junk)
                } else {
                    KitWaterfront.campsite(ctx, at: q, radius: 5)
                }
            }
            loot(ctx, bank.p(i, side, 12).x, bank.p(i, side, 12).y, tier: 1)
        }
    }
}

// MARK: shore

private func shoreRichZones(_ ctx: DecorContext, _ bank: Riverbank) {
    // Reeds, rocks and driftwood at a few stretches that stay wild.
    for i in bank.range(-1250, 1900) where i % 40 == 7 {
        for side in [Float(1), -1] {
            let q = bank.p(i, side, 9)
            KitWaterfront.wildGround(ctx, at: q, radius: 8, density: 0.7)
        }
    }
}

private func crestPockets(_ ctx: DecorContext, _ bank: Riverbank) {
    var k = 0
    for i in bank.range(-1250, 1900) where i % 6 == 3 {
        let side: Float = k % 2 == 0 ? 1 : -1
        let styles: [KitCover.ClusterStyle] = [.urban, .mixed, .urban, .military]
        var q = bank.p(i, side, 46)
        var got = 0
        for off in [Float(46), 40, 52, 34, 28] {
            q = bank.p(i, side, off)
            got = KitCover.cluster(ctx, at: q, radius: 9, density: 1.0, style: styles[k % styles.count])
            if got > 0 { break }
        }
        if k % 2 == 0 && ctx.lootAdded < 105 { loot(ctx, q.x, q.y, tier: 1) }
        let q2 = bank.p(i + 4, -side, 24)
        KitWaterfront.wildGround(ctx, at: q2, radius: 7, density: 0.6)
        k += 1
    }
}

/// Rest stops and small gardens along the bank crest: groves, fountain gardens, yards, street clusters.
private func parkNodes(_ ctx: DecorContext, _ bank: Riverbank) {
    var k = 0
    for i in bank.range(-1200, 1900) where i % 20 == 10 {
        let side: Float = k % 2 == 0 ? -1 : 1
        for off in [Float(44), 38, 50, 32] {
            let q = bank.p(i, side, off)
            let n: Int
            switch k % 4 {
            case 0: n = KitPark.picnicGrove(ctx, at: q, radius: 8)
            case 1: n = KitPark.fountainGarden(ctx, at: q, radius: 8)
            case 2: n = KitYard.cluster(ctx, at: q, radius: 7)
            default: n = KitStreet.cluster(ctx, at: q, radius: 7)
            }
            if n > 0 { break }
        }
        k += 1
    }
}

private func lootDocks(_ ctx: DecorContext, _ bank: Riverbank) {
    let site = KitWaterfront.Site(ctx)
    var k = 0
    for i in bank.range(-1250, 1900) where i % 24 == 11 {
        let side: Float = k % 2 == 0 ? -1 : 1
        k += 1
        let pos = bank.p(i, side, 9)
        guard let sh = site.shore(pos.x, pos.y, maxD: 24), sh.k >= 4 else { continue }
        let q = site.spot(pos, sh.turn, along: sh.k - 3)
        let len: Float = 10
        guard KitWaterfront.dock(q, length: len, width: 2.4, tHead: true, rails: k % 3 == 0) else { continue }
        KitWaterfront.lifeRingPost(site.spot(pos, sh.turn, along: sh.k - 2.6, lateral: 2.2))
        // The loot lies on the bank beside the foot of the dock (bots can walk there; the deck is over water).
        if ctx.lootAdded < 100 {
            let foot = site.spot(pos, sh.turn, along: sh.k - 1.6, lateral: -2.6)
            if foot.reserve(-0.6, 0.6, -0.6, 0.6, gap: 0.3) { foot.loot(0, 0, tier: k % 4 == 0 ? 2 : 1) }
        }
    }
}

private func shoreDressing(_ ctx: DecorContext, _ bank: Riverbank) {
    // Density by reach: the downtown stretch and Zilker are busy, the far reaches wild.
    func density(_ x: Float, _ side: Float) -> Float {
        if x < -1250 { return 0.5 }
        if x < -700 { return side < 0 ? 1.3 : 0.6 }
        if x < 350 { return side < 0 ? 1.7 : 1.0 }
        return 0.9
    }
    let idx = bank.range(-1500, 1900)
    var i = 0
    while i + 6 < idx.count {
        let a = idx[i], b = idx[i + 6]
        for side in [Float(1), -1] {
            let d = density(bank.st[a].c.x, side)
            KitWaterfront.dressShore(ctx, from: bank.p(a, side, 7), to: bank.p(b, side, 7), density: d)
        }
        i += 6
    }
}

// MARK: trails

private func trails(_ ctx: DecorContext) {
    // The hike-and-bike trail the map painted: 14 m outside the water, both banks.
    var north: [float2] = [], south: [float2] = []
    for x in stride(from: Float(-1250), through: 2000, by: 20) {
        var zc: Float = 0, best = Float.greatestFiniteMagnitude
        for z in stride(from: Float(-200), through: 700, by: 4) {
            let d = AustinLand.distance(float2(x, z), AustinLand.river).d
            if d < best { best = d; zc = z }
        }
        let w = AustinLand.riverHalfWidth(zc)
        north.append(float2(x, zc - w - 14))
        south.append(float2(x, zc + w + 14))
    }
    let water = ctx.b.city.waterLevel
    for line in [north, south] {
        // Runs of the trail that are dry and ours.
        var run: [float2] = []
        var runs: [[float2]] = []
        for p in line {
            if ctx.ground(p.x, p.y) > water + 0.8 && ctx.inSection(p.x, p.y) {
                run.append(p)
            } else {
                if run.count > 2 { runs.append(run) }
                run = []
            }
        }
        if run.count > 2 { runs.append(run) }
        for r in runs {
            KitPark.trailDress(ctx, path: r, spacing: 70)
            trailFurniture(ctx, r)
        }
    }
}

private func trailFurniture(_ ctx: DecorContext, _ path: [float2]) {
    var carried: Float = 12
    var k = 0
    for j in 1..<path.count {
        let a = path[j - 1], b = path[j]
        let len = simd_length(b - a)
        guard len > 0.1 else { continue }
        let dir = (b - a) / len
        let perp = float2(-dir.y, dir.x)
        var d = carried
        while d < len {
            let pos = a + dir * d
            let side: Float = ctx.rng.chance(0.5) ? 1 : -1
            let q = pos + perp * side * 2.3
            let turn = Placer.turn(facing: -perp * side)
            let p = ctx.outdoors(q.x, q.y, turn: turn)
            switch k % 6 {
            case 0, 3: KitStreet.bench(p)
            case 1: KitStreet.lampPost(p)
            case 2: KitPark.litterBins(p)
            case 4: KitPark.drinkingFountain(p)
            default: KitPark.trailMarker(p)
            }
            k += 1
            d += ctx.rng.range(24, 38)
        }
        carried = d - len
    }
}

// MARK: overlooks, parks and boardwalks

private func cellsFree(_ ctx: DecorContext, _ r: WRect) -> Bool {
    var z = r.z0
    while z <= r.z1 {
        var x = r.x0
        while x <= r.x1 {
            if ctx.space.at(x, z) != 0 || !ctx.inSection(x, z) { return false }
            x += 1
        }
        z += 1
    }
    return true
}

/// A stone terrace cut into the bank: a flat slab with its top just above the highest ground under it, so it is level
/// on the uphill side and a stone platform on the downhill side. Returns a placer standing on it (its own area, so kit
/// pieces can be put on the slab) and the slab rectangle, or nil if the ground is not free or drops too far.
/// `turn` faces downhill (the river).
private func makeTerrace(_ ctx: DecorContext, at c: float2, turn: Int, width: Float, depth: Float, maxDrop: Float = 3.0) -> (Placer, WRect)? {
    let g = ctx.outdoors(c.x, c.y, turn: turn)
    let r = g.rect(-width / 2, width / 2, -depth / 2, depth / 2)
    guard cellsFree(ctx, r.inset(-0.5)) else { return nil }
    let (lo, hi) = ctx.b.groundRange(r.x0, r.x1, r.z0, r.z1)
    guard hi - lo < maxDrop else { return nil }
    let top = hi + 0.25
    let p = Placer(ctx.b, origin: float3(c.x, top, c.y), facing: turn, area: nil, interior: false, ctx: ctx)
    let hw = width / 2, hd = depth / 2
    p.box(-hw, hw, -hd, hd, lo - top - 0.7, -0.1, .ashlar, tint: CityTint.limestone)
    p.box(-hw, hw, -hd, hd, -0.1, 0, .pavers, tint: CityTint.lightConcrete)
    let area = DeckArea(WRect(r.x0 + 0.6, r.x1 - 0.6, r.z0 + 0.6, r.z1 - 0.6))
    ctx.space.claim(r.inset(-1.2), y: 0)
    return (Placer(ctx.b, origin: float3(c.x, top, c.y), facing: turn, area: area, interior: false, ctx: ctx), r)
}

/// A viewing terrace on the bank: a balustrade on the river side with a gap in the middle, benches, lanterns and a map
/// board. A perch over the water, entered from the uphill side.
@discardableResult
private func overlook(_ ctx: DecorContext, at c: float2, turn: Int, width: Float = 12, depth: Float = 6) -> Bool {
    guard let (q, _) = makeTerrace(ctx, at: c, turn: turn, width: width, depth: depth) else { return false }
    let hw = width / 2, hd = depth / 2
    let rail: Float = 1.05
    for (u0, u1) in [(-hw, -1.4), (1.4, hw)] as [(Float, Float)] {
        q.box(u0, u1, hd - 0.35, hd, 0, rail, .ashlar, tint: CityTint.limestone)
    }
    for s in [Float(-1), 1] {
        let u0 = s * (hw - 0.35), u1 = s * hw
        q.box(Swift.min(u0, u1), Swift.max(u0, u1), hd - 3.2, hd, 0, rail, .ashlar, tint: CityTint.limestone)
    }
    KitStreet.bench(q.moved(-3.6, hd - 1.9), length: 1.8)
    KitStreet.bench(q.moved(3.6, hd - 1.9), length: 1.8)
    KitPark.trailMapKiosk(q.moved(0, -hd + 1.3).turned(2))
    KitWaterfront.lanternPost(q.moved(-hw + 0.9, -hd + 0.8).turned(2))
    KitWaterfront.lanternPost(q.moved(hw - 0.9, -hd + 0.8).turned(2))
    if ctx.lootAdded < 105 { q.loot(0, 0.6, y: 0.02, tier: 1) }
    return true
}

private func overlookTerraces(_ ctx: DecorContext, _ bank: Riverbank, _ spots: inout [float2]) {
    var k = 0
    for i0 in bank.range(-1150, 1900) where i0 % 22 == 9 {
        let side: Float = k % 2 == 0 ? 1 : -1
        k += 1
        var done = false
        for di in [0, 2, -2, 4, -4, 6] where !done {
            let i = i0 + di
            guard i >= 0, i < bank.st.count else { continue }
            let n = bank.st[i].n
            for off in [Float(19), 22, 17, 25] where !done {
                let c = bank.p(i, side, off)
                let toward = Placer.turn(facing: -n * side)
                if overlook(ctx, at: c, turn: toward, width: toward % 2 == 0 ? 12 : 6, depth: toward % 2 == 0 ? 6 : 12) {
                    spots.append(c)
                    done = true
                }
            }
        }
    }
}

private func eastParks(_ ctx: DecorContext, _ bank: Riverbank) {
    // East of the Congress bridge on the south shore: a concert lawn, a bat-watching terrace, a food truck patio.
    // A bandshell on a terrace cut into the slope east of the bridge, facing the water, a crowd lane kept open below it
    // (the bank is too steep for the kit's stage arrangements, so the stage stands on its own slab).
    if let (q, r) = makeTerrace(ctx, at: float2(112, 441), turn: 2, width: 16, depth: 8, maxDrop: 3.4) {
        KitPark.smallStage(q.moved(0, -3.2), width: 12, depth: 6.4)
        ctx.space.claim(WRect(r.x0 - 8, r.x1 + 8, r.z0 - 16, r.z0), y: 0)
        KitPark.foodCart(ctx.outdoors(r.x0 - 4, r.z0 - 2, turn: 2), body: KitPark.toyOrange, umbrella: KitPark.toyYellow)
        KitPark.foodCart(ctx.outdoors(r.x1 + 4, r.z0 - 2, turn: 2), body: KitPark.toyBlue, umbrella: KitPark.toyGreen)
    }
    KitVehicles.foodTruckRow(ctx, from: float2(150, 450.5), to: float2(250, 450.5), serviceSide: 1)
    KitPark.bleachers(ctx.outdoors(-40, 428, turn: 3), rows: 4, width: 8)
    KitPark.bleachers(ctx.outdoors(40, 428, turn: 1), rows: 4, width: 8)
    KitStreet.cluster(ctx, at: float2(46, 440), radius: 7, theme: 1)
    KitPark.barbecueArea(ctx, at: float2(260, 453), turn: 2)
    // Plateau parks: Fiesta Gardens on the north bank, a riverside park on the south.
    for (x0, x1, side) in [(Float(700), Float(930), Float(1)), (1060, 1300, -1), (1560, 1760, 1)] {
        let i = bank.nearest(x: (x0 + x1) / 2)
        let a = bank.p(i, side, 40), b = bank.p(i, side, 58)
        KitPark.dressPark(ctx, rect: WRect(x0, x1, Swift.min(a.y, b.y), Swift.max(a.y, b.y)), density: 0.9)
    }
}

private func boardwalks(_ ctx: DecorContext, _ bank: Riverbank) {
    for (x0, x1, side) in [(Float(-215), Float(-120), Float(-1)), (Float(30), Float(130), Float(-1)), (Float(-940), Float(-840), Float(-1)), (Float(-690), Float(-640), Float(-1))] {
        let idx = bank.range(x0, x1)
        guard idx.count > 4 else { continue }
        KitWaterfront.boardwalkRun(ctx, from: bank.p(idx.first!, side, 5.5), to: bank.p(idx.last!, side, 5.5), width: 2.4)
    }
}

// MARK: showcases

private func showcases(_ ctx: DecorContext, _ bank: Riverbank, _ overlooks: [float2]) {
    /// Eye `dist` metres from `target` in direction `from`, `height` above the target's ground, looking at it.
    func drone(_ label: String, target: float2, from: float2, dist: Float, height: Float, aim: Float = 1.0) {
        let e = target + simd_normalize(from) * dist
        ctx.showcase(float3(e.x, ctx.ground(target.x, target.y) + height, e.y), looking: float3(target.x, ctx.ground(target.x, target.y) + aim, target.y), label)
    }
    drone("Auditorium Shores: the festival lawn and stage", target: float2(-318, 438), from: float2(0.5, 1), dist: 38, height: 16)
    drone("Auditorium Shores: dog park, barbecue and playground", target: float2(-120, 440), from: float2(0.2, 1), dist: 42, height: 20)
    drone("Rowing landing from the water", target: float2(-296, 424), from: float2(0.2, -1), dist: 34, height: 8)
    drone("Zilker boat landing", target: float2(-880, 424), from: float2(0.2, -1), dist: 36, height: 9)
    drone("Zilker ruins and groves", target: float2(-1030, 440), from: float2(0.3, 1), dist: 30, height: 14)
    let deck = deckFor(ctx, x: 0, width: 30)
    ctx.showcase(float3(9, deck.top + 15, deck.mid.y - 62), looking: float3(0, deck.top, deck.mid.y), "Congress bridge: the jam and the blockade")
    ctx.showcase(float3(5, deck.top + 6, deck.mid.y - 30), looking: float3(-1, deck.top + 1.2, deck.mid.y), "Congress bridge blockade close")
    if let o = overlooks.first(where: { $0.x > 100 }) ?? overlooks.first {
        let i = bank.nearest(x: o.x)
        let side: Float = simd_dot(o - bank.st[i].c, bank.st[i].n) > 0 ? 1 : -1
        let e = bank.p(i, side, -16)
        ctx.showcase(float3(e.x, 11, e.y), looking: float3(o.x, ctx.ground(o.x, o.y) + 1.5, o.y), "An overlook terrace from the water")
    }
    drone("South bank: docks and kayaks", target: bank.p(bank.nearest(x: 300), -1, 8), from: float2(0, -1), dist: 30, height: 10)
    drone("North bank: slope, trail and crest cover", target: bank.p(bank.nearest(x: 800), 1, 26), from: float2(0, 1), dist: 40, height: 18)
    drone("Riverside apartments", target: float2(690, 500), from: float2(0, -1), dist: 55, height: 20, aim: 4)
    drone("Congress bridge south head and the bat terrace", target: float2(0, 435), from: float2(0, 1), dist: 40, height: 16)
    drone("The statue on the trail and the rowing landing", target: float2(-210, 420), from: float2(0, -1), dist: 14, height: 7)
    drone("Under the Congress bridge", target: float2(0, 418), from: float2(-1, -0.2), dist: 24, height: 5, aim: 2)
    let fd = deckFor(ctx, x: -520, width: 6)
    ctx.showcase(float3(-519, fd.top + 3.2, fd.zn + 50), looking: float3(-520, fd.top + 1.0, fd.zn + 110), "The footbridge")
}
