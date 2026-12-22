import Foundation
import simd

/// Hill Country: a battle royale in the Texas Hill Country just west of Austin, 1.3 km a side.
///
/// The land is `HillLand` (a river canyon held back by a dam, two mesas, a quarried hill, draws and ridges); the places,
/// pads and roads are `HillPlan`. Twelve small places of three to nine buildings each, built with the city's own
/// buildings (furnished floors, loot, facades) and dressed by `HillCountryDecor`, the city's kits. Every place has high
/// and low ground and more than one way in; ziplines and jump towers get people up the mesas and out of the canyon.
///
/// Everything is generated from fixed seeds, so every Mac in a match builds the same map.
extension GameMap {
    func buildHillCountry() {
        let start = Date()
        HillCountryGenerator(map: self).build()
        print(String(format: "hill-country: built in %.2fs", Date().timeIntervalSince(start)))
    }
}

final class HillCountryGenerator {
    let map: GameMap
    var city: CityModel!
    var b: CityBuilder!
    var terrain: Terrain!
    var routes: [HillRoute] = []
    var pois: [PointOfInterest] = []
    var ziplines: [Zipline] = []
    var jumpTowers: [JumpTower] = []
    var prisms: [Prism] = []
    /// The low water crossing's slab (`crossing()`): its rectangle and its top.
    var ford = (x0: Float(491), x1: Float(499), z0: Float(130), z1: Float(175), top: Float(4.42))
    /// Bluebonnet Dam's spillway (`dam()`): the dam's upstream face, the downstream edge of the spillway's crest, the
    /// notch's sides and the crest's height.
    var spillway = (x0: Float(0), crestX1: Float(0), z0: Float(0), z1: Float(0), crestY: Float(0))
    /// Places worth a picture (`--hill-shots`).
    static var views: [(name: String, eye: float3, target: float3)] = []
    /// Spots the places leave for ziplines to start or end at.
    var anchors: [String: float3] = [:]
    var rng = SplitMix(0x4111_C0DE)

    static let playable = AABB(min: float3(-HillLand.box, 0, -HillLand.box), max: float3(HillLand.box, 0, HillLand.box))

    init(map: GameMap) {
        self.map = map
    }

    func build() {
        let t0 = Date()
        HillCountryDecor.install()
        HillCountryGenerator.views = []
        city = CityModel(half: HillLand.half, heightCell: 2, heightMargin: 1024)
        city.waterLevel = HillLand.water
        let L = HillLand.lakeRect
        city.pools = [(L.x0, L.x1, L.z0, L.z1, HillLand.lake)]
        city.waterColor = float3(0.07, 0.17, 0.15)
        city.fillHeights { HillLand.natural($0, $1) }
        routes = HillPlan.routes
        HillGrading.apply(heights: &city.heights, size: city.heightSize, origin: city.heightOrigin, cell: city.heightCell, pads: HillPlan.pads, routes: &routes)
        terrain = city.makeTerrain()
        let t1 = Date()
        b = CityBuilder(city: city, terrain: terrain, seed: 0x5EED_4111)
        cover()
        markWater()
        paintRoutes()
        let t2 = Date()
        juniperSprings()
        radioRidge()
        mesaLodge()
        quarry()
        ranch()
        dam()
        deerCamp()
        blueHole()
        bridge()
        crossing()
        limeKiln()
        winery()
        homesteads()
        DecorPass.run(b)
        let t3 = Date()
        trees()
        limestone()
        boulders()
        // (Ziplines and jump towers are left whole: `StructurePieces.swift`.)
        b.fixture { movement() }
        layout()
        let t4 = Date()
        city.finalize()
        city.structure = CityStructure(city: city, recorder: b.structure)
        FacadePlanner.plan(b)
        city.structure?.assignFacades(city)
        DoorField.plan(b)
        finish()
        print(String(format: "hill-country: ground %.2fs, cover and roads %.2fs, places %.2fs, trees and layout %.2fs, finish %.2fs",
                     t1.timeIntervalSince(t0), t2.timeIntervalSince(t1), t3.timeIntervalSince(t2), t4.timeIntervalSince(t3), Date().timeIntervalSince(t4)))
        print("hill-country: \(city.boxes.count) boxes, \(city.trees.count) trees, \(city.props.count) props, \(b.loot.count) loot spots, "
              + "\(b.records.count) buildings")
    }

    func g(_ x: Float, _ z: Float) -> Float { terrain.height(x, z) }
    func ground(_ p: float2) -> float3 { float3(p.x, g(p.x, p.y), p.y) }
    func inLake(_ x: Float, _ z: Float) -> Bool {
        let L = HillLand.lakeRect
        return x > L.x0 && x < L.x1 && z > L.z0 && z < L.z1 && g(x, z) < HillLand.lake
    }
    func wet(_ x: Float, _ z: Float) -> Bool { g(x, z) < HillLand.water + 0.3 || inLake(x, z) }
    func inPlayable(_ p: float2, _ margin: Float = 0) -> Bool { abs(p.x) < HillLand.box - margin && abs(p.y) < HillLand.box - margin }

    // MARK: ground cover

    /// What the ground is: dry grass on the open plateau, cedar brakes (litter under the junipers) on the slopes,
    /// green grass in the draws and bottoms, bare caprock on the mesas, cobbles on the river's bars and mud and sand at
    /// the water. Steep ground shows limestone whatever it is (the shader does that).
    func cover() {
        let c = city!
        let n = c.coverSize
        let draws = HillLand.draws
        c.cover.withUnsafeMutableBufferPointer { buf in
            let p = buf.baseAddress!
            DispatchQueue.concurrentPerform(iterations: n) { j in
                let z = c.coverOrigin.y + Float(j) + 0.5
                for i in 0..<n {
                    let x = c.coverOrigin.x + Float(i) + 0.5
                    let h = self.terrain.height(x, z)
                    let up = self.terrain.normal(x, z).y
                    let wild = Noise.fbm(x / 130, z / 130, octaves: 3, seed: 17)
                    let fine = Noise.fbm(x / 35, z / 35, octaves: 2, seed: 19)
                    var t: GroundType = .dryGrass
                    let outside = abs(x) > HillLand.box + 20 || abs(z) > HillLand.box + 20
                    if outside {
                        t = wild > 0.22 ? .forest : .dryGrass
                    } else {
                        if up < 0.97 && wild > -0.26 { t = .forest } else if wild > -0.04 { t = .forest } else if fine < -0.24 { t = .grass }
                        if h > 118 && up > 0.97 { t = fine > 0.12 ? .rock : (fine < -0.25 ? .grass : .dryGrass) }
                        var bottom = false
                        for d in draws {
                            let q = HillLand.nearest(float2(x, z), d.points)
                            if q.d < d.width + 7 { bottom = true; break }
                        }
                        if bottom { t = fine > 0.2 ? .gravel : .grass }
                        let r = HillLand.nearest(float2(x, z), HillLand.river)
                        if r.d < 80 && h < HillLand.water + 7 { t = fine > -0.1 ? .gravel : .grass }
                        if h < HillLand.water + 0.2 { t = .mud } else if h < HillLand.water + 0.9 && r.d < 80 { t = .sand }
                    }
                    p[j * n + i] = t.rawValue
                }
            }
        }
    }

    /// The water's edges, and keeping building and trees off the water.
    func markWater() {
        let c = city!
        let L = HillLand.lakeRect
        for j in 0..<c.coverSize {
            let z = c.coverOrigin.y + Float(j) + 0.5
            for i in 0..<c.coverSize {
                let x = c.coverOrigin.x + Float(i) + 0.5
                let h = g(x, z)
                let lake = x > L.x0 && x < L.x1 && z > L.z0 && z < L.z1
                let k = j * c.coverSize + i
                if lake && h < HillLand.lake + 0.9 {
                    if h < HillLand.lake + 0.2 { c.cover[k] = GroundType.mud.rawValue } else { c.cover[k] = GroundType.sand.rawValue }
                }
                if h < HillLand.water + 0.6 || (lake && h < HillLand.lake + 0.6) { b.occ[k] = 3 }
            }
        }
    }

    /// Roads and trails painted on and kept clear: Ranch Road 12 is asphalt with caliche shoulders, the rest caliche,
    /// the trails trodden earth.
    func paintRoutes() {
        let c = city!
        for r in routes {
            let dry: (Float, Float) -> Bool = { x, z in self.g(x, z) < HillLand.water + 0.15 }
            switch r.kind {
            case .highway:
                c.paintLine(r.line, width: r.width + 3, .dirt, skip: dry)
                c.paintLine(r.line, width: r.width, .asphalt, skip: dry)
            case .road:
                c.paintLine(r.line, width: r.width, .dirt, skip: dry)
            case .trail:
                c.paintLine(r.line, width: r.width - 0.6, .dirt, skip: dry)
            }
            let hw = r.width * 0.5 + (r.kind == .highway ? 1.5 : 0.5)
            for (i, p) in r.line.enumerated() where i % 2 == 0 {
                b.take(p.x - hw, p.x + hw, p.y - hw, p.y + hw, 1)
            }
            let sparse = stride(from: 0, to: r.line.count, by: 6).map { r.line[$0] } + [r.line[r.line.count - 1]]
            let colour: float4 = r.kind == .highway ? float4(0.30, 0.30, 0.32, 0.9) : r.kind == .road ? float4(0.62, 0.55, 0.42, 0.75)
                : float4(0.55, 0.45, 0.32, 0.5)
            map.mapLines.append((sparse, r.width, colour))
        }
    }

    func route(_ name: String) -> HillRoute? { routes.first { $0.name == name } }

    // MARK: building helpers

    /// A building with insides on the ground (or a pad). Hill Country's: limestone, board and batten, metal roofs.
    @discardableResult
    func building(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float, floors: Int = 1, facade: Facade = .house, wall: CityMat = .ashlar,
                  tint: UInt8 = CityTint.limestone, roof: RoofKind = .gable, roofMat: CityMat = .metal, roofTint: UInt8 = 6,
                  access: Bool = true, doors: [Side] = [.south], tier: Int = 1, loot: ClosedRange<Int> = 3...5, glass: UInt8 = 0,
                  tag: String) -> Float? {
        let spec = BuildingSpec(x0: x0, x1: x1, z0: z0, z1: z1, floors: floors, facade: facade, wallMat: wall, wallTint: tint, floorMat: facade == .warehouse ? .concrete : .wood,
                                roof: roof, roofMat: roof == .flat && roofMat == .metal ? .cinder : roofMat, roofTint: roof == .flat && roofMat == .metal ? CityTint.tar : roofTint,
                                roofAccess: roof == .flat && access, doors: doors, lootTier: tier, lootPerFloor: loot, glass: glass, tag: tag)
        let base = b.building(spec)
        if base == nil { print("hill-country: \(tag) at (\(x0), \(z0)) left out: the ground is too uneven") }
        return base
    }

    /// A post and a platform for a cable, or a mast.
    func pole(_ x: Float, _ z: Float, top: Float) {
        let gy = g(x, z)
        b.box(x - 0.25, x + 0.25, z - 0.25, z + 0.25, gy - 0.5, top + 0.8, .steel, tint: CityTint.burntOrange)
        b.box(x - 1.2, x + 1.2, z - 1.2, z + 1.2, gy - 0.3, gy + 0.2, .concrete, tint: CityTint.lightConcrete)
    }

    func addPOI(_ index: Int, y: Float? = nil) {
        let p = HillPlan.places[index]
        pois.append(PointOfInterest(name: p.name, center: float3(p.center.x, y ?? g(p.center.x, p.center.y), p.center.y), radius: p.radius, tier: p.tier))
    }

    func view(_ name: String, from eye: float3, to target: float3) {
        HillCountryGenerator.views.append((name, eye, target))
    }

    /// A ring of flat stones for collision round a shape drawn as a cylinder or dome.
    func ring(_ c: float2, _ radius: Float, _ y0: Float, _ y1: Float, sides: Int = 16) {
        let pts = (0..<sides).map { k -> float2 in
            let a = Float(k) / Float(sides) * 2 * .pi
            return float2(c.x + cos(a) * radius, c.y + sin(a) * radius)
        }
        prisms.append(Prism(points: pts, y0: y0, y1: y1))
    }

    // MARK: Juniper Springs

    /// The county seat: a limestone courthouse on a square of live oaks, shops facing it across the streets on three
    /// sides, a church and a gas station on the fourth. Ranch Road 12 runs up its east side.
    func juniperSprings() {
        let c = city!
        let gy = g(20, 390)
        // The square: lawn, walks crossing it, the street round it.
        c.paint(-25, 65, 345, 435, .grass)
        c.paintLine([float2(-25, 345), float2(65, 435)], width: 3, .plaza)
        c.paintLine([float2(-25, 435), float2(65, 345)], width: 3, .plaza)
        c.paint(2, 38, 374, 406, .plaza)
        let streets: [[float2]] = [[float2(-36, 334), float2(-36, 446)], [float2(-36, 334), float2(80, 334)], [float2(-36, 446), float2(80, 446)]]
        for s in streets {
            c.paintLine(s, width: 15, .sidewalk)
            c.paintLine(s, width: 9, .asphalt)
            b.take(Swift.min(s[0].x, s[1].x) - 7.5, Swift.max(s[0].x, s[1].x) + 7.5, Swift.min(s[0].y, s[1].y) - 7.5, Swift.max(s[0].y, s[1].y) + 7.5, 1)
            map.mapLines.append((s, 9, float4(0.30, 0.30, 0.32, 0.9)))
        }
        c.paint(84, 90, 334, 446, .sidewalk, unless: { $0 == .asphalt })
        // The courthouse: three storeys of limestone with a clock tower over the middle.
        let ch = building(8, 32, 381, 399, floors: 3, facade: .stone, wall: .dressed, tint: CityTint.limestone, roof: .flat, doors: [.south, .north, .east, .west],
                          tier: 2, loot: 3...4, tag: "courthouse")
        if let base = ch {
            let roof = base + 3 * Facade.stone.style.fh
            let tx0: Float = 16, tx1: Float = 24, tz0: Float = 386, tz1: Float = 394
            b.box(tx0, tx1, tz0, tz1, roof, roof + 7, .dressed, tint: CityTint.limestone, facade: Facade.stone.rawValue)
            b.box(tx0 - 0.4, tx1 + 0.4, tz0 - 0.4, tz1 + 0.4, roof + 7, roof + 7.6, .dressed, tint: CityTint.limestone)
            // Clock faces, then an open belfry of four piers, then a domed cap.
            for (x0, x1, z0, z1) in [(18.2, 21.8, tz0 - 0.5, tz0 - 0.4), (18.2, 21.8, tz1 + 0.4, tz1 + 0.5), (tx0 - 0.5, tx0 - 0.4, 388.2, 391.8), (tx1 + 0.4, tx1 + 0.5, 388.2, 391.8)] as [(Float, Float, Float, Float)] {
                b.box(x0, x1, z0, z1, roof + 3.4, roof + 6.6, .white, tint: CityTint.lightConcrete, flags: CityBox.small)
            }
            for (px, pz) in [(tx0, tz0), (tx1 - 1.2, tz0), (tx0, tz1 - 1.2), (tx1 - 1.2, tz1 - 1.2)] as [(Float, Float)] {
                b.box(px, px + 1.2, pz, pz + 1.2, roof + 7.6, roof + 12, .dressed, tint: CityTint.limestone)
            }
            b.box(tx0 - 0.3, tx1 + 0.3, tz0 - 0.3, tz1 + 0.3, roof + 12, roof + 12.8, .dressed, tint: CityTint.limestone)
            b.box(tx0 + 0.5, tx1 - 0.5, tz0 + 0.5, tz1 - 0.5, roof + 12.8, roof + 17, .metal, tint: 6, flags: CityBox.noBottom, shape: .dome)
            b.box(19.85, 20.15, 389.85, 390.15, roof + 16.5, roof + 20, .iron, tint: 6, flags: CityBox.small)
            ring(float2(20, 390), 3.4, roof + 12.8, roof + 15.5, sides: 12)
            // Over the porticoes: pediments of a sort.
            b.box(14, 26, 399, 401.5, base, base + 0.4, .dressed, tint: CityTint.limestone)
            anchors["courthouse"] = float3(20, roof + 7.6, 390)
            view("juniper_springs_square", from: float3(-28, gy + 1.7, 448), to: float3(20, roof + 4, 390))
            view("courthouse_clock_tower", from: float3(-10, roof + 0.2 + 1.7, 384), to: float3(140, 50, 330))
        }
        // North side of the square: a general store, a café, a feed and hardware store.
        building(-22, -4, 309, 327, floors: 2, facade: .shop, wall: .ashlar, roof: .flat, doors: [.south, .north], tier: 2, glass: 2, tag: "general store")
        building(0, 16, 311, 327, facade: .shop, wall: .wood, tint: CityTint.siding(6), roof: .flat, doors: [.south], tier: 1, glass: 1, tag: "cafe")
        building(20, 46, 307, 327, facade: .shop, wall: .metal, tint: CityTint.wall(6), roof: .flat, doors: [.south, .east], tier: 1, glass: 3, tag: "feed store")
        // West side: the bank in limestone, and the dance hall in white board and batten.
        building(-64, -46, 350, 370, floors: 2, facade: .stone, wall: .dressed, tint: CityTint.limestone, roof: .flat, doors: [.east], tier: 2, tag: "bank")
        building(-68, -46, 380, 404, facade: .warehouse, wall: .wood, tint: CityTint.siding(0), roof: .gable, roofMat: .metal, roofTint: CityTint.lightConcrete,
                 doors: [.east, .north], tier: 1, loot: 3...5, tag: "dance hall")
        // East side, over RR 12: the hotel.
        building(92, 110, 352, 384, floors: 2, facade: .apartment, wall: .ashlar, roof: .flat, doors: [.west, .north], tier: 1, tag: "hotel")
        // South side: the church and the gas station.
        if let base = building(-2, 12, 452, 474, facade: .stone, wall: .ashlar, roof: .gable, roofMat: .metal, roofTint: CityTint.lightConcrete,
                               access: false, doors: [.north], tier: 1, tag: "church") {
            // A steeple over the door.
            // (It stands on the walls, over the ceiling: the floor under it stays clear.)
            let top = base + Facade.stone.style.fh
            b.box(2.5, 7.5, 452, 456, top, top + 9, .ashlar, tint: CityTint.limestone)
            b.box(2.8, 7.2, 452.3, 455.7, top + 9, top + 15, .metal, tint: CityTint.lightConcrete, flags: CityBox.noBottom, shape: .pyramid)
        }
        building(36, 50, 454, 464, facade: .shop, wall: .plaster, tint: CityTint.wall(0), roof: .flat, doors: [.north, .west], tier: 1, glass: 4, tag: "gas station")
        // The gas station's canopy over the pumps.
        let cy = g(55, 432) + 0.2
        for (px, pz) in [(48.0, 424.0), (62.0, 424.0), (48.0, 436.0), (62.0, 436.0)] as [(Float, Float)] {
            b.box(px - 0.25, px + 0.25, pz - 0.25, pz + 0.25, cy - 0.3, cy + 5, .steel, tint: CityTint.lightConcrete, flags: CityBox.solid | CityBox.small)
        }
        b.box(45, 65, 421, 439, cy + 5, cy + 5.8, .metal, tint: CityTint.wall(0), flags: CityBox.solid)
        for px in [Float(52), 58] {
            b.box(px - 0.5, px + 0.5, 428.5, 431.5, cy - 0.2, cy + 1.6, .metal, tint: CityTint.wall(3), flags: CityBox.solid | CityBox.small)
        }
        b.take(44, 66, 420, 440, 4)
        addPOI(0, y: gy)
        view("juniper_springs_main_street", from: float3(-36, gy + 1.7, 338), to: float3(-36, gy + 3, 452))
    }

    // MARK: Radio Ridge

    /// The highest mesa: an observatory with its dome, a lattice radio mast you can see from everywhere, the transmitter
    /// building, a caretaker's house and a visitors' centre. A road switchbacks up from the ranch, a trail climbs the
    /// east end from the saddle, and ziplines run off to the ranch and across to Mesa Lodge.
    func radioRidge() {
        let top = g(-448, -452)
        if let base = building(-482, -462, -472, -456, floors: 2, facade: .stone, wall: .dressed, tint: CityTint.limestone, roof: .flat, doors: [.south, .east],
                               tier: 2, loot: 3...4, tag: "observatory") {
            // The dome on its drum, on the roof's east half.
            let roof = base + 2 * Facade.stone.style.fh
            let c = float2(-467, -464)
            b.box(c.x - 5, c.x + 5, c.y - 5, c.y + 5, roof, roof + 2.4, .white, tint: CityTint.lightConcrete, flags: CityBox.noBottom, shape: .cylinder)
            b.box(c.x - 5, c.x + 5, c.y - 5, c.y + 5, roof + 2.4, roof + 7.4, .metal, tint: CityTint.lightConcrete, flags: CityBox.noBottom, shape: .dome)
            b.box(c.x - 0.6, c.x + 0.6, c.y - 5.2, c.y - 1, roof + 3, roof + 7.2, .steel, tint: 6, flags: CityBox.small)
            ring(c, 5, roof, roof + 2.4)
            for k in 0..<4 {
                let t0 = Float(k) / 4, t1 = Float(k + 1) / 4
                ring(c, 5 * (1 - t0 * t0).squareRoot(), roof + 2.4 + 5 * t0, roof + 2.4 + 5 * t1)
            }
            view("radio_ridge_observatory", from: float3(-440, top + 1.7, -430), to: float3(-467, roof + 3, -464))
        }
        building(-424, -408, -452, -440, facade: .warehouse, wall: .concrete, tint: CityTint.lightConcrete, roof: .flat, doors: [.south, .west], tier: 2, tag: "transmitter")
        building(-520, -506, -436, -426, facade: .house, wall: .ashlar, roof: .gable, roofMat: .metal, roofTint: CityTint.wall(3), doors: [.south, .east], tier: 1, tag: "caretaker house")
        building(-452, -436, -424, -414, facade: .shop, wall: .ashlar, roof: .flat, doors: [.south, .west], tier: 1, glass: 2, tag: "visitor center")
        building(-436, -428, -500, -494, facade: .warehouse, wall: .metal, tint: CityTint.wall(6), roof: .flat, access: false, doors: [.west], tier: 1, loot: 1...2, tag: "generator shed")
        // The radio mast: four legs braced every few metres, a light on top. Nothing to climb.
        let m = float2(-396, -472)
        let my = g(m.x, m.y)
        let H: Float = 62, w0: Float = 3.2, w1: Float = 0.5
        b.box(m.x - 3.6, m.x + 3.6, m.y - 3.6, m.y + 3.6, my - 0.5, my + 0.4, .concrete, tint: CityTint.lightConcrete)
        var legs: [[float3]] = []
        for (sx, sz) in [(-1, -1), (1, -1), (1, 1), (-1, 1)] as [(Float, Float)] {
            legs.append([float3(m.x + sx * w0, my + 0.4, m.y + sz * w0), float3(m.x + sx * w1, my + H, m.y + sz * w1)])
            b.beam(float3(m.x + sx * w0, my + 0.4, m.y + sz * w0), float3(m.x + sx * w1, my + H, m.y + sz * w1), radius: 0.16, .steel, tint: CityTint.burntOrange)
            b.box(m.x + sx * w0 - 0.25, m.x + sx * w0 + 0.25, m.y + sz * w0 - 0.25, m.y + sz * w0 + 0.25, my, my + 3, .steel, tint: CityTint.burntOrange,
                  flags: CityBox.solid | CityBox.small)
        }
        var y: Float = 4
        var k = 0
        while y < H - 2 {
            let f0 = y / H, f1 = Swift.min(1, (y + 5) / H)
            for i in 0..<4 {
                let a0 = legs[i][0] + (legs[i][1] - legs[i][0]) * f0, b0 = legs[(i + 1) % 4][0] + (legs[(i + 1) % 4][1] - legs[(i + 1) % 4][0]) * f0
                let a1 = legs[i][0] + (legs[i][1] - legs[i][0]) * f1
                b.beam(a0, b0, radius: 0.06, .steel, tint: k % 2 == 0 ? CityTint.lightConcrete : CityTint.burntOrange)
                b.beam(b0, a1, radius: 0.05, .steel, tint: CityTint.lightConcrete)
            }
            y += 5
            k += 1
        }
        b.box(m.x - 0.3, m.x + 0.3, m.y - 0.3, m.y + 0.3, my + H, my + H + 6, .steel, tint: CityTint.lightConcrete, flags: CityBox.small, shape: .cylinder)
        b.box(m.x - 0.45, m.x + 0.45, m.y - 0.45, m.y + 0.45, my + H + 6, my + H + 6.6, .white, tint: CityTint.burntOrange, flags: CityBox.small, shape: .dome)
        b.take(m.x - 5, m.x + 5, m.y - 5, m.y + 5, 2)
        for k in 0..<3 { b.addLoot(float3(m.x - 5.5 + Float(k) * 5.5, my + 0.05, m.y + 5.5), tier: 2) }
        // Where the ziplines leave from: the south rim over the ranch and the east rim over the saddle.
        anchors["radio.south"] = rim(from: float2(-520, -445), toward: float2(-540, -200), top: top)
        anchors["radio.east"] = rim(from: float2(-400, -440), toward: float2(-60, -395), top: top)
        addPOI(1, y: top)
        view("radio_ridge_mast", from: float3(-420, top + 1.7, -500), to: float3(m.x, my + 35, m.y))
        let edge = rim(from: float2(-440, -450), toward: float2(-150, 200), top: top) - float3(normalize(float2(290, 650)).x * 4, 0, normalize(float2(290, 650)).y * 4)
        view("mesa_top_looking_out", from: edge + float3(0, 1.7, 0), to: float3(-150, 30, 200))
    }

    /// The last standable ground before the slope turns to cliff, going from `from` toward `toward`, a little back.
    func edge(from: float2, toward: float2) -> float3 {
        let dir = normalize(toward - from)
        var p = from
        for _ in 0..<600 {
            let q = p + dir
            if terrain.normal(q.x, q.y).y < 0.72 { break }
            p = q
        }
        p -= dir * 2
        return float3(p.x, g(p.x, p.y), p.y)
    }

    /// The last point of level top before the cliff, going from `from` toward `toward`, a metre back from the edge.
    func rim(from: float2, toward: float2, top: Float) -> float3 {
        let dir = normalize(toward - from)
        var p = from
        for _ in 0..<400 {
            let q = p + dir
            if g(q.x, q.y) < top - 1.2 { break }
            p = q
        }
        p -= dir * 1.5
        return float3(p.x, g(p.x, p.y), p.y)
    }

    // MARK: Mesa Lodge

    /// The lower mesa: a stone lodge, three guest cabins, a pool and a lookout over the canyon. The road switchbacks up
    /// its east side from RR 12; a cedar trail climbs its west end from the saddle.
    func mesaLodge() {
        let top = g(40, -418)
        building(8, 40, -444, -428, floors: 2, facade: .house, wall: .ashlar, roof: .gable, roofMat: .metal, roofTint: CityTint.wall(11), doors: [.south, .north, .east],
                 tier: 2, loot: 3...4, tag: "lodge")
        building(66, 76, -474, -465, facade: .house, wall: .wood, tint: CityTint.siding(9), roof: .gable, roofMat: .metal, roofTint: 6, doors: [.south], tier: 1, tag: "cabin")
        building(84, 94, -448, -439, facade: .house, wall: .wood, tint: CityTint.siding(6), roof: .gable, roofMat: .metal, roofTint: 6, doors: [.west], tier: 1, tag: "cabin")
        building(-24, -14, -458, -449, facade: .house, wall: .wood, tint: CityTint.siding(10), roof: .gable, roofMat: .metal, roofTint: 6, doors: [.east], tier: 1, tag: "cabin")
        building(50, 64, -404, -394, facade: .shop, wall: .ashlar, roof: .flat, doors: [.south, .west], tier: 1, glass: 2, tag: "lodge store")
        anchors["lodge.west"] = rim(from: float2(0, -410), toward: float2(-300, -410), top: top)
        anchors["lodge.south"] = rim(from: float2(30, -400), toward: float2(-40, 60), top: top)
        anchors["lodge.east"] = rim(from: float2(80, -430), toward: float2(380, -360), top: top)
        anchors["lodge.southeast"] = rim(from: float2(70, -410), toward: float2(216, -72), top: top)
        addPOI(2, y: top)
        view("mesa_lodge", from: float3(12, g(12, -404) + 1.7, -404), to: float3(24, top + 4, -436))
    }

    // MARK: Cut Rock Quarry

    /// A limestone quarry cut into the hill: four benches stepping down to the pit floor, a haul road down them and steel
    /// stairs down the north wall, a crusher on the floor with its conveyor and stockpiles, the office, scale house and
    /// shop on the rim.
    func quarry() {
        let q = HillLand.quarry
        let floorY = q.rim - q.bench * Float(q.levels)
        building(362, 380, -370, -356, floors: 2, facade: .office, wall: .concrete, tint: CityTint.lightConcrete, roof: .flat, doors: [.west, .south], tier: 1, glass: 3, tag: "quarry office")
        building(386, 396, -364, -356, facade: .shop, wall: .metal, tint: CityTint.wall(6), roof: .flat, access: false, doors: [.west], tier: 1, loot: 1...2, tag: "scale house")
        building(512, 538, -370, -352, facade: .warehouse, wall: .metal, tint: CityTint.wall(7), roof: .flat, doors: [.south, .west], tier: 1, loot: 3...4, tag: "shop")
        building(422, 432, -442, -434, facade: .warehouse, wall: .concrete, tint: CityTint.darkConcrete, roof: .flat, doors: [.east], tier: 2, loot: 2...3, tag: "blast shelter")
        // The crusher: a steel frame on legs with a hopper on top, a conveyor up to it and another out to a stockpile.
        let cx: Float = 432, cz: Float = -458
        let fy = g(cx, cz)
        for (px, pz) in [(cx - 4, cz - 3), (cx + 3.5, cz - 3), (cx - 4, cz + 2.5), (cx + 3.5, cz + 2.5)] as [(Float, Float)] {
            b.box(px, px + 0.5, pz, pz + 0.5, fy - 0.3, fy + 9, .steel, tint: CityTint.wall(7), flags: CityBox.solid | CityBox.small)
        }
        b.box(cx - 4.5, cx + 4.5, cz - 3.5, cz + 3.5, fy + 9, fy + 9.4, .steel, tint: 6)
        b.box(cx - 3.5, cx + 3.5, cz - 2.5, cz + 2.5, fy + 9.4, fy + 13, .metal, tint: CityTint.wall(7), facade: Facade.warehouse.rawValue)
        b.box(cx - 3, cx + 3, cz - 2, cz + 2, fy + 13, fy + 16, .metal, tint: CityTint.burntOrange, flags: CityBox.noBottom, shape: .pyramid)
        b.box(cx - 4.5, cx - 4.3, cz - 3.5, cz + 3.5, fy + 9.4, fy + 10.5, .steel, tint: 6, flags: CityBox.small)
        b.box(cx + 4.3, cx + 4.5, cz - 3.5, cz + 3.5, fy + 9.4, fy + 10.5, .steel, tint: 6, flags: CityBox.small)
        // Steps up to its deck.
        for k in 0..<30 {
            let top = fy + 9 * Float(k + 1) / 30
            let x0 = cx + 4.5 + 7.6 - Float(k + 1) * 0.28
            b.box(x0, x0 + 0.28, cz + 3.5, cz + 4.7, top - 0.2, top, .steel, tint: 6, flags: CityBox.solid | CityBox.small)
        }
        b.addLoot(float3(cx - 2.5, fy + 9.45, cz + 2.8), tier: 2)
        b.addLoot(float3(cx + 2.5, fy + 9.45, cz - 2.8), tier: 2)
        b.beam(float3(cx - 1, fy + 14, cz), float3(cx - 26, fy + 1, cz + 12), radius: 0.5, .steel, tint: 6)
        b.beam(float3(cx + 1, fy + 9, cz), float3(cx + 30, fy + 3, cz + 6), radius: 0.5, .steel, tint: 6)
        b.take(cx - 6, cx + 13, cz - 5, cz + 6, 2)
        // Stockpiles of crushed stone, stepped cones.
        for (px, pz, r) in [(cx - 30, cz + 13, Float(8)), (cx + 34, cz + 7, Float(7)), (cx + 52, cz + 4, Float(6))] as [(Float, Float, Float)] {
            let py = g(px, pz)
            for s in 0..<4 {
                let rr = r * (1 - Float(s) * 0.24)
                b.box(px - rr, px + rr, pz - rr, pz + rr, py - 0.5, py + Float(s + 1) * 1.1, .rock, tint: CityTint.lightConcrete,
                      flags: CityBox.solid, shape: .cylinder)
            }
            b.take(px - r, px + r, pz - r, pz + r, 2)
        }
        anchors["quarry.floor"] = float3(470, floorY, -445)
        anchors["quarry.rim"] = float3(455, g(455, -548), -548)
        addPOI(3, y: floorY + 16)
        view("quarry_pit", from: float3(366, g(366, -452) + 1.7, -452), to: float3(cx + 30, fy + 4, cz))
        view("quarry_floor", from: float3(495, floorY + 1.7, -440), to: float3(cx, fy + 8, cz))
    }

    // MARK: Hackberry Ranch

    /// A working ranch on a knoll above the lake: the stone ranch house, a red barn, an equipment shed, a bunkhouse, a
    /// windmill over a stock tank and pens. The road up Radio Ridge starts at its gate.
    func ranch() {
        let gy = g(-500, -200)
        building(-542, -526, -226, -215, floors: 2, facade: .house, wall: .ashlar, roof: .gable, roofMat: .metal, roofTint: CityTint.lightConcrete, doors: [.south, .east],
                 tier: 1, tag: "ranch house")
        building(-504, -482, -234, -218, facade: .warehouse, wall: .metal, tint: CityTint.wall(3), roof: .gable, roofMat: .metal, roofTint: 6, doors: [.south, .north, .east],
                 tier: 1, loot: 3...4, tag: "barn")
        building(-504, -486, -186, -176, facade: .warehouse, wall: .metal, tint: CityTint.wall(6), roof: .flat, doors: [.south, .west], tier: 1, tag: "equipment shed")
        building(-548, -536, -188, -180, facade: .house, wall: .wood, tint: CityTint.siding(5), roof: .gable, roofMat: .metal, roofTint: 6, doors: [.south], tier: 1, tag: "bunkhouse")
        building(-530, -518, -204, -196, facade: .house, wall: .wood, tint: CityTint.siding(1), roof: .gable, roofMat: .metal, roofTint: CityTint.lightConcrete, doors: [.south, .west], tier: 1, tag: "foreman house")
        windmill(float2(-516, -172))
        // The stock tank under it.
        let sy = g(-524, -170)
        b.box(-528, -520, -174, -166, sy - 0.3, sy + 0.9, .steel, tint: CityTint.lightConcrete, flags: CityBox.solid, shape: .cylinder)
        b.take(-529, -519, -175, -165, 2)
        b.addLoot(float3(-524, sy + 0.05, -163.5), tier: 1)
        anchors["ranch"] = float3(-470, g(-470, -205), -205)
        addPOI(4, y: gy)
        view("hackberry_ranch", from: float3(-462, gy + 1.7, -160), to: float3(-510, gy + 4, -215))
    }

    /// A windmill: a steel tower with a fan and tail on top.
    func windmill(_ p: float2) {
        let gy = g(p.x, p.y)
        let H: Float = 11
        let top = float3(p.x, gy + H, p.y)
        for (sx, sz) in [(-1, -1), (1, -1), (1, 1), (-1, 1)] as [(Float, Float)] {
            b.beam(float3(p.x + sx * 1.6, gy, p.y + sz * 1.6), top + float3(sx * 0.3, 0, sz * 0.3), radius: 0.07, .steel, tint: CityTint.lightConcrete)
            b.box(p.x + sx * 1.6 - 0.12, p.x + sx * 1.6 + 0.12, p.y + sz * 1.6 - 0.12, p.y + sz * 1.6 + 0.12, gy, gy + 2, .steel, tint: CityTint.lightConcrete,
                  flags: CityBox.solid | CityBox.small)
        }
        for k in 0..<3 {
            let y = gy + 2.5 + Float(k) * 3
            let w = 1.6 - Float(k) * 0.4
            b.beam(float3(p.x - w, y, p.y - w), float3(p.x + w, y, p.y - w), radius: 0.04, .steel, tint: CityTint.lightConcrete)
            b.beam(float3(p.x - w, y, p.y + w), float3(p.x + w, y, p.y + w), radius: 0.04, .steel, tint: CityTint.lightConcrete)
        }
        b.box(p.x - 0.5, p.x + 0.5, p.y - 0.5, p.y + 0.5, gy + H, gy + H + 0.8, .metal, tint: 6, flags: CityBox.small)
        let hub = top + float3(0, 0.6, 0.9)
        for k in 0..<12 {
            let a = Float(k) / 12 * 2 * .pi
            b.beam(hub, hub + float3(cos(a) * 2.2, sin(a) * 2.2, 0), radius: 0.09, .metal, tint: CityTint.lightConcrete)
        }
        b.beam(top + float3(0, 0.6, -0.4), top + float3(0, 0.6, -3.2), radius: 0.06, .steel, tint: 6)
        b.box(p.x - 0.05, p.x + 0.05, p.y - 3.6, p.y - 2.2, gy + H + 0.1, gy + H + 1.3, .metal, tint: CityTint.wall(3), flags: CityBox.small)
        b.take(p.x - 2, p.x + 2, p.y - 2, p.y + 2, 2)
    }

    // MARK: Bluebonnet Dam

    /// A concrete gravity dam across the gorge, holding the lake: a road over its crest, its downstream face stepped in
    /// metre risers you can climb, the intake tower out in the lake on a walkway, the powerhouse at its foot below, a
    /// control house at the north end and a garage and cottage on the rims.
    func dam() {
        let x = HillLand.damX
        let crest: Float = HillLand.lake + 3.5
        // Where the gorge's walls come up to the crest.
        var zn: Float = 4, zs: Float = 4
        while zn > -120 && g(x, zn) < crest + 0.3 { zn -= 1 }
        while zs < 120 && g(x, zs) < crest + 0.3 { zs += 1 }
        zn -= 3
        zs += 3
        // Layers a metre and a bit tall, each stepping back from the face below it: wide at the foot, 9 m at the crest.
        // The spillway is a notch in the middle of the crest, its sill just under the lake: the layers above the sill
        // stop either side of it, and the water skims down the steps below between training walls.
        let up = x - 6
        let sill: Float = 25.6
        let s0: Float = -5, s1: Float = 13
        let pierZ: Float = (s0 + s1) * 0.5
        var y: Float = -2
        var layer = 0
        while y < crest - 0.01 {
            let y1 = Swift.min(crest, y + 1.15)
            let thick = 9 + (crest - y1) * 0.78
            let flags = CityBox.solid | (layer == 0 ? CityBox.noBottom : 0)
            if y >= sill - 0.01 {
                b.box(up, up + thick, zn, s0, y, y1, .concrete, tint: CityTint.lightConcrete, flags: flags)
                b.box(up, up + thick, s1, zs, y, y1, .concrete, tint: CityTint.lightConcrete, flags: flags)
            } else {
                b.box(up, up + thick, zn, zs, y, y1, .concrete, tint: CityTint.lightConcrete, flags: flags)
                if y1 > HillCountryGenerator.riverTop - 1 && y1 < sill + 0.01 {
                    // The training walls, stepping down the face on each step's tread.
                    let back = 9 + (crest - y1 - 1.15) * 0.78
                    b.box(up + back, up + thick, s0 - 0.5, s0, y1, y1 + 1.3, .concrete, tint: CityTint.lightConcrete, flags: CityBox.solid)
                    b.box(up + back, up + thick, s1, s1 + 0.5, y1, y1 + 1.3, .concrete, tint: CityTint.lightConcrete, flags: CityBox.solid)
                }
            }
            y = y1
            layer += 1
        }
        // The road's deck over the notch, on a pier between its two bays.
        b.box(up, up + 9, s0, s1, crest - 0.7, crest, .concrete, tint: CityTint.lightConcrete, flags: CityBox.solid)
        b.box(up - 0.6, up + 9, pierZ - 0.6, pierZ + 0.6, sill - 0.2, crest - 0.7, .concrete, tint: CityTint.lightConcrete, flags: CityBox.solid)
        spillway = (up, up + 9 + (crest - sill) * 0.78, s0, s1, sill)
        // The crest road and its parapets, a gap at each end.
        b.box(up, up + 9, zn, zs, crest, crest + 0.03, .asphalt, tint: CityTint.asphalt, flags: CityBox.noBottom)
        b.box(up, up + 0.4, zn + 3, zs - 3, crest, crest + 1.1, .concrete, tint: 7, flags: CityBox.solid)
        b.box(up + 8.6, up + 9, zn + 3, zs - 3, crest, crest + 1.1, .concrete, tint: 7, flags: CityBox.solid)
        // Lamp posts along it.
        var lz = zn + 6
        while lz < zs - 4 {
            b.box(up + 8.65, up + 8.95, lz, lz + 0.3, crest + 1.1, crest + 5.5, .steel, tint: 6, flags: CityBox.solid | CityBox.small)
            b.box(up + 7.5, up + 8.95, lz - 0.1, lz + 0.4, crest + 5.5, crest + 5.8, .steel, tint: 6, flags: CityBox.small)
            lz += 14
        }
        b.take(up - 1, up + 10, zn, zs, 2)
        city.shadeRect(up + 9, up + 30, zn, zs, to: 0.6, feather: 6)
        for k in 0..<4 { b.addLoot(float3(up + 4.5, crest + 0.05, zn + 6 + Float(k) * (zs - zn - 12) / 3), tier: 1) }
        // The intake tower out in the lake, and its walkway to the crest.
        let tc = float2(x - 26, -4)
        let bed = g(tc.x, tc.y)
        b.box(tc.x - 4, tc.x + 4, tc.y - 4, tc.y + 4, bed - 1, crest + 4, .concrete, tint: CityTint.lightConcrete, flags: CityBox.solid | CityBox.noBottom, shape: .cylinder)
        ring(tc, 4, bed - 1, crest + 4)
        b.box(tc.x - 4.4, tc.x + 4.4, tc.y - 4.4, tc.y + 4.4, crest + 4, crest + 4.4, .concrete, tint: 7)
        b.box(tc.x - 2.2, tc.x + 2.2, tc.y - 2.2, tc.y + 2.2, crest + 4.4, crest + 7.2, .concrete, tint: CityTint.wall(6), facade: Facade.office.rawValue)
        b.box(tc.x - 2.6, tc.x + 2.6, tc.y - 2.6, tc.y + 2.6, crest + 7.2, crest + 7.6, .metal, tint: 6)
        // Its rail, with gaps for the walkway.
        b.box(tc.x - 4.4, tc.x + 4.4, tc.y - 4.4, tc.y - 4.1, crest + 4.4, crest + 5.4, .steel, tint: 6, flags: CityBox.solid | CityBox.small)
        b.box(tc.x - 4.4, tc.x + 4.4, tc.y + 4.1, tc.y + 4.4, crest + 4.4, crest + 5.4, .steel, tint: 6, flags: CityBox.solid | CityBox.small)
        b.box(tc.x - 4.4, tc.x - 4.1, tc.y - 4.1, tc.y + 4.1, crest + 4.4, crest + 5.4, .steel, tint: 6, flags: CityBox.solid | CityBox.small)
        // The walkway: a ramp up from the crest.
        let w0 = up, w1 = tc.x + 4.4
        let steps = 14
        for k in 0..<steps {
            let xa = w0 - (w0 - w1) * Float(k) / Float(steps), xb = w0 - (w0 - w1) * Float(k + 1) / Float(steps)
            let top = crest + 0.2 + 4.2 * Float(k + 1) / Float(steps)
            b.box(xb, xa, tc.y - 1.2, tc.y + 1.2, top - 0.3, top, .steel, tint: 6, flags: CityBox.solid | CityBox.small | CityBox.noBottom)
        }
        b.box(w1, w0, tc.y - 1.3, tc.y - 1.2, crest, crest + 5.4, .steel, tint: 6, flags: CityBox.small)
        b.box(w1, w0, tc.y + 1.2, tc.y + 1.3, crest, crest + 5.4, .steel, tint: 6, flags: CityBox.small)
        b.addLoot(float3(tc.x - 2.8, crest + 4.45, tc.y + 2.8), tier: 2)
        b.addLoot(float3(tc.x + 2.8, crest + 4.45, tc.y - 2.8), tier: 2)
        // The powerhouse at the foot, the control house at the crest's north end, the garage and the cottage on the rims.
        building(-240, -208, -40, -22, facade: .warehouse, wall: .concrete, tint: CityTint.lightConcrete, roof: .flat, doors: [.east, .north, .south], tier: 2, loot: 3...5, tag: "powerhouse")
        building(-300, -286, -58, -46, floors: 2, facade: .office, wall: .concrete, tint: CityTint.lightConcrete, roof: .flat, doors: [.east, .south], tier: 2, glass: 3, tag: "control house")
        building(-338, -316, -120, -104, facade: .warehouse, wall: .metal, tint: CityTint.wall(6), roof: .flat, doors: [.south, .east], tier: 1, tag: "garage")
        building(-224, -212, 102, 112, facade: .house, wall: .ashlar, roof: .gable, roofMat: .metal, roofTint: CityTint.wall(11), doors: [.north, .west], tier: 1, tag: "cottage")
        // Penstocks from the dam to the powerhouse.
        for pz in [Float(-34), -28] {
            b.beam(float3(up + 9 + (crest - 14) * 0.78, 13, pz), float3(-240, 8, pz), radius: 1.1, .steel, tint: CityTint.wall(6))
        }
        anchors["dam.crest.north"] = float3(up + 8, crest, zn + 2.5)
        anchors["dam.crest.south"] = float3(up + 4.5, crest, zs - 2)
        anchors["dam.foot"] = float3(-214, g(-214, -18), -18)
        addPOI(5, y: crest)
        view("dam_from_below", from: float3(-150, g(-150, 4) + 1.7, 28), to: float3(x, crest - 6, 4))
        view("dam_crest", from: float3(up + 4.5, crest + 1.7, zs - 6), to: float3(up + 4.5, crest, zn))
        view("lake_from_dam", from: float3(up - 1, crest + 1.7, zn + 10), to: float3(-600, 30, -100))
    }

    // MARK: Deer Camp

    /// A hunting camp in the south-east woods: the camp house, a bunk cabin, a skinning shed and a feed barn round a
    /// clearing, with box blinds up on legs at the clearing's edges and a feeder in the middle.
    func deerCamp() {
        let gy = g(500, 405)
        building(470, 484, 378, 387, facade: .house, wall: .wood, tint: CityTint.siding(9), roof: .gable, roofMat: .metal, roofTint: 6, doors: [.south, .east], tier: 1, tag: "camp house")
        building(500, 510, 378, 385, facade: .house, wall: .wood, tint: CityTint.siding(5), roof: .gable, roofMat: .metal, roofTint: 6, doors: [.south], tier: 1, tag: "bunk cabin")
        building(522, 536, 398, 408, facade: .warehouse, wall: .metal, tint: CityTint.wall(6), roof: .flat, doors: [.west], tier: 1, tag: "skinning shed")
        building(468, 480, 420, 430, facade: .warehouse, wall: .wood, tint: CityTint.siding(10), roof: .gable, roofMat: .metal, roofTint: 6, doors: [.east, .north], tier: 1, tag: "feed barn")
        building(526, 536, 380, 387, facade: .house, wall: .wood, tint: CityTint.siding(1), roof: .gable, roofMat: .metal, roofTint: 6, doors: [.south], tier: 1, tag: "bunk cabin")
        // The feeder: a drum on legs.
        let f = float2(500, 410)
        let fy = g(f.x, f.y)
        for (sx, sz) in [(-1, -1), (1, -1), (0, 1)] as [(Float, Float)] {
            b.beam(float3(f.x + sx * 1.1, fy, f.y + sz * 1.1), float3(f.x, fy + 2.4, f.y), radius: 0.05, .steel, tint: 6)
        }
        b.box(f.x - 0.4, f.x + 0.4, f.y - 0.4, f.y + 0.4, fy + 2.2, fy + 3.2, .metal, tint: CityTint.wall(4), flags: CityBox.small, shape: .cylinder)
        for p in [float2(436, 358), float2(566, 392), float2(528, 470), float2(444, 448), float2(410, 405)] { blind(p) }
        addPOI(6, y: gy)
        view("deer_camp", from: float3(540, gy + 1.7, 440), to: float3(480, gy + 2, 390))
    }

    /// A box blind on four legs, stairs up its back, a slot window all round, room inside for one or two.
    func blind(_ p: float2) {
        guard b.isFree(p.x - 3, p.x + 3, p.y - 3, p.y + 5.5) else { return }
        let gy = g(p.x, p.y)
        let (lo, hi) = b.groundRange(p.x - 1.4, p.x + 1.4, p.y - 1.4, p.y + 1.4)
        guard hi - lo < 2.5 else { return }
        let floor = hi + 3.2
        for (sx, sz) in [(-1, -1), (1, -1), (-1, 1), (1, 1)] as [(Float, Float)] {
            b.box(p.x + sx * 1.1 - 0.1, p.x + sx * 1.1 + 0.1, p.y + sz * 1.1 - 0.1, p.y + sz * 1.1 + 0.1, lo - 0.3, floor, .steel, tint: 6,
                  flags: CityBox.solid | CityBox.small)
        }
        let wood: UInt8 = CityTint.siding(9)
        b.box(p.x - 1.3, p.x + 1.3, p.y - 1.3, p.y + 1.3, floor - 0.15, floor, .wood, tint: wood)
        // Walls to the sill, posts in the corners, the slot, and the roof; a door at the back.
        b.box(p.x - 1.3, p.x + 1.3, p.y - 1.3, p.y - 1.2, floor, floor + 1.0, .wood, tint: wood)
        b.box(p.x - 1.3, p.x - 1.2, p.y - 1.2, p.y + 1.3, floor, floor + 1.0, .wood, tint: wood)
        b.box(p.x + 1.2, p.x + 1.3, p.y - 1.2, p.y + 1.3, floor, floor + 1.0, .wood, tint: wood)
        b.box(p.x - 1.3, p.x - 0.4, p.y + 1.2, p.y + 1.3, floor, floor + 1.0, .wood, tint: wood)
        b.box(p.x + 0.4, p.x + 1.3, p.y + 1.2, p.y + 1.3, floor, floor + 1.0, .wood, tint: wood)
        for (sx, sz) in [(-1, -1), (1, -1), (-1, 1), (1, 1)] as [(Float, Float)] {
            b.box(p.x + sx * 1.2 - 0.1, p.x + sx * 1.2 + 0.1, p.y + sz * 1.2 - 0.1, p.y + sz * 1.2 + 0.1, floor + 1.0, floor + 2.1, .wood, tint: wood,
                  flags: CityBox.solid | CityBox.small)
        }
        b.box(p.x - 1.45, p.x + 1.45, p.y - 1.45, p.y + 1.45, floor + 2.1, floor + 2.35, .metal, tint: 6)
        // Stairs down the back.
        let n = Int(((floor - gy) / 0.24).rounded(.up))
        for k in 0..<n {
            let top = floor - Float(k + 1) * (floor - gy) / Float(n + 1) + 0.0
            let z0 = p.y + 1.3 + Float(k) * 0.24
            b.box(p.x - 0.4, p.x + 0.4, z0, z0 + 0.26, g(p.x, z0) - 0.3, top, .wood, tint: wood, flags: CityBox.solid | CityBox.small | CityBox.noBottom)
        }
        b.take(p.x - 1.6, p.x + 1.6, p.y - 1.6, p.y + 1.3 + Float(n) * 0.24, 2)
        b.addLoot(float3(p.x, floor + 0.05, p.y - 0.3), tier: 2)
    }

    // MARK: Blue Hole

    /// The swimming hole: a camp on the flood terrace inside the bend (camp store, bathhouse, cabins), the gravel bar and
    /// the deep green pool under the cliff opposite, with a rope swing, a ledge to jump from and a trail cut up the cliff
    /// to town.
    func blueHole() {
        let gy: Float = 8.5
        building(-74, -60, 51, 61, facade: .shop, wall: .wood, tint: CityTint.siding(6), roof: .flat, doors: [.south, .north], tier: 1, glass: 1, tag: "camp store")
        building(-52, -42, 51, 59, facade: .house, wall: .ashlar, roof: .flat, doors: [.south], tier: 1, loot: 2...3, tag: "bathhouse")
        building(-76, -68, 68, 75, facade: .house, wall: .wood, tint: CityTint.siding(9), roof: .gable, roofMat: .metal, roofTint: 6, doors: [.north], tier: 1, tag: "cabin")
        building(-60, -52, 69, 76, facade: .house, wall: .wood, tint: CityTint.siding(3), roof: .gable, roofMat: .metal, roofTint: 6, doors: [.north], tier: 1, tag: "cabin")
        building(-30, -20, 52, 60, facade: .house, wall: .wood, tint: CityTint.siding(10), roof: .gable, roofMat: .metal, roofTint: 6, doors: [.west], tier: 1, tag: "cabin")
        // The jumping ledge on the far cliff, off the cliff trail, over the deep water.
        if let t = route("Cliff trail") {
            let i = t.line.count / 3
            let p = t.line[i], y = t.profile[i]
            b.box(p.x - 3, p.x + 1, p.y - 6, p.y, y - 0.6, y, .rock, tint: CityTint.limestone, flags: CityBox.solid)
            b.addLoot(float3(p.x - 1, y + 0.05, p.y - 3), tier: 1)
            anchors["bluehole.cliff"] = float3(t.line[t.line.count - 1].x, t.profile[t.profile.count - 1], t.line[t.line.count - 1].y)
        }
        // The rope swing: a pole leaning out over the pool.
        let s = float2(-20, 98)
        let sy = g(s.x, s.y)
        b.beam(float3(s.x, sy - 0.5, s.y - 2), float3(s.x + 1, sy + 9, s.y + 6), radius: 0.18, .wood, tint: CityTint.oak)
        b.beam(float3(s.x + 1, sy + 9, s.y + 6), float3(s.x + 1, sy + 2.5, s.y + 6), radius: 0.03, .wood, tint: CityTint.sand)
        anchors["bluehole.bar"] = float3(-18, g(-18, 88), 88)
        anchors["bluehole.rim"] = edge(from: float2(-15, 230), toward: float2(-15, 90))
        addPOI(7, y: gy)
        view("blue_hole", from: float3(-60, gy + 1.7, 86), to: float3(20, 10, 135))
        view("canyon_from_blue_hole", from: float3(-10, g(-10, 95) + 1.7, 95), to: float3(220, 30, -30))
    }

    // MARK: Hamilton Bridge

    /// A steel deck truss bridge carrying RR 12 fifty metres over the gorge on two concrete piers, with a café and the
    /// county's maintenance yard at its north end and an old toll house and a motel at its south end.
    func bridge() {
        let x = HillPlan.bridge.x, z0 = HillPlan.bridge.north - 1, z1 = HillPlan.bridge.south + 1
        let top = HillPlan.bridgeDeck
        let w: Float = 6
        // The deck in three lengths, so each lies in the chunks it passes over.
        let cuts: [Float] = [z0, z0 + (z1 - z0) / 3, z0 + (z1 - z0) * 2 / 3, z1]
        for k in 0..<3 {
            b.box(x - w, x + w, cuts[k], cuts[k + 1], top - 1.3, top, .concrete, tint: CityTint.lightConcrete)
            b.box(x - w + 1.5, x + w - 1.5, cuts[k], cuts[k + 1], top, top + 0.03, .asphalt, tint: CityTint.asphalt, flags: CityBox.noBottom)
            b.box(x - w, x - w + 0.35, cuts[k], cuts[k + 1], top, top + 1.1, .concrete, tint: 7)
            b.box(x + w - 0.35, x + w, cuts[k], cuts[k + 1], top, top + 1.1, .concrete, tint: 7)
        }
        // The truss under the deck: chords and diagonals down to a lower chord, panels of 8 m.
        let depth: Float = 6
        var zz = z0
        var panel = 0
        while zz < z1 - 0.5 {
            let zb = Swift.min(z1, zz + 8)
            for sx in [x - w + 0.6, x + w - 0.6] {
                b.beam(float3(sx, top - 1.3, zz), float3(sx, top - 1.3 - depth, zb), radius: 0.18, .steel, tint: CityTint.wall(10))
                b.beam(float3(sx, top - 1.3 - depth, zz), float3(sx, top - 1.3 - depth, zb), radius: 0.22, .steel, tint: CityTint.wall(10))
                b.beam(float3(sx, top - 1.3, zz), float3(sx, top - 1.3 - depth, zz), radius: 0.15, .steel, tint: CityTint.wall(10))
            }
            if panel % 2 == 0 {
                b.beam(float3(x - w + 0.6, top - 1.3 - depth, zz), float3(x + w - 0.6, top - 1.3 - depth, zz), radius: 0.12, .steel, tint: CityTint.wall(10))
            }
            zz = zb
            panel += 1
        }
        // Two piers on the gorge's walls.
        for pz in [z0 + (z1 - z0) * 0.3, z0 + (z1 - z0) * 0.72] {
            let bed = Swift.min(g(x - 4, pz), g(x + 4, pz), g(x, pz - 2), g(x, pz + 2))
            b.box(x - 4.5, x + 4.5, pz - 1.8, pz + 1.8, bed - 2, top - 1.3 - depth, .concrete, tint: CityTint.wall(6))
            b.box(x - 5, x + 5, pz - 2.2, pz + 2.2, top - 1.3 - depth - 0.8, top - 1.3 - depth, .concrete, tint: CityTint.lightConcrete)
        }
        city.shadeRect(x - w, x + w, z0, z1, to: 0.35, feather: 5)
        b.take(x - w - 2, x + w + 2, z0, z1, 1)
        for k in 0..<4 { b.addLoot(float3(x + (k % 2 == 0 ? -3.5 : 3.5), top + 0.06, z0 + 10 + Float(k) * (z1 - z0 - 20) / 3), tier: 1) }
        anchors["bridge.deck"] = float3(x + w - 0.8, top, z0 + (z1 - z0) * 0.55)
        // The bridgeheads.
        building(220, 236, -128, -116, facade: .shop, wall: .wood, tint: CityTint.siding(1), roof: .flat, doors: [.west, .south], tier: 1, glass: 1, tag: "cafe")
        building(168, 190, -132, -114, facade: .warehouse, wall: .metal, tint: CityTint.wall(6), roof: .flat, doors: [.east, .south], tier: 1, tag: "maintenance yard")
        building(176, 186, 66, 74, facade: .house, wall: .ashlar, roof: .gable, roofMat: .metal, roofTint: CityTint.wall(11), doors: [.east], tier: 1, tag: "toll house")
        building(222, 250, 88, 98, floors: 2, facade: .apartment, wall: .plaster, tint: CityTint.wall(1), roof: .flat, doors: [.west, .south], tier: 1, glass: 2, tag: "motel")
        addPOI(8, y: top)
        view("hamilton_bridge", from: float3(150, g(150, -60) + 1.7, -60), to: float3(x, top - 8, -18))
        view("bridge_deck", from: float3(x - 3, top + 1.7, z1 - 4), to: float3(x, top + 1, z0))
        view("gorge_under_bridge", from: float3(260, 6, -20), to: float3(x, top - 10, -18))
    }

    // MARK: Low Water Crossing

    /// Where the road crosses the river on a concrete slab barely over the water: a trading post, a laundry block and a
    /// cabin on the bank above, an RV park round them.
    func crossing() {
        let gy = g(534, 70)
        building(516, 534, 54, 66, facade: .shop, wall: .wood, tint: CityTint.siding(6), roof: .flat, doors: [.west, .south], tier: 1, glass: 1, tag: "trading post")
        building(518, 528, 75, 83, facade: .house, wall: .plaster, tint: CityTint.wall(0), roof: .flat, doors: [.west], tier: 1, loot: 1...2, tag: "laundry")
        building(538, 548, 74, 82, facade: .house, wall: .wood, tint: CityTint.siding(9), roof: .gable, roofMat: .metal, roofTint: 6, doors: [.south], tier: 1, tag: "cabin")
        building(538, 548, 54, 62, facade: .house, wall: .wood, tint: CityTint.siding(3), roof: .gable, roofMat: .metal, roofTint: 6, doors: [.north], tier: 1, tag: "cabin")
        // The slab over the water, with marker posts and a depth gauge.
        if let r = route("Crossing road") {
            var on = false
            var start = 0
            for i in r.line.indices {
                let wetHere = HillLand.nearest(r.line[i], HillLand.river).d < 30 && r.profile[i] <= r.lowest + 0.05
                if wetHere && !on { on = true; start = i }
                if (!wetHere || i == r.line.count - 1) && on {
                    on = false
                    let a = r.line[start], c = r.line[i]
                    let x0 = Swift.min(a.x, c.x) - 3.5, x1 = Swift.max(a.x, c.x) + 3.5
                    b.box(x0, x1, Swift.min(a.y, c.y), Swift.max(a.y, c.y), r.lowest - 1.2, r.lowest + 0.12, .concrete, tint: CityTint.lightConcrete,
                          flags: CityBox.solid | CityBox.noBottom)
                    ford = (x0, x1, Swift.min(a.y, c.y), Swift.max(a.y, c.y), r.lowest + 0.12)
                    var k = Swift.min(a.y, c.y) + 2
                    while k < Swift.max(a.y, c.y) {
                        for px in [x0 + 0.2, x1 - 0.2] {
                            b.box(px - 0.08, px + 0.08, k - 0.08, k + 0.08, r.lowest, r.lowest + 1.0, .white, tint: CityTint.lightConcrete, flags: CityBox.small)
                        }
                        k += 6
                    }
                    b.box(x1 - 0.2, x1, k - 0.2, k, r.lowest - 0.5, r.lowest + 2.4, .metal, tint: CityTint.wall(0), flags: CityBox.solid | CityBox.small)
                    view("low_water_crossing", from: float3(x1 + 30, r.lowest + 2.5, (a.y + c.y) * 0.5 + 12), to: float3((x0 + x1) * 0.5, r.lowest, (a.y + c.y) * 0.5))
                }
            }
        }
        anchors["crossing.bank"] = float3(500, g(500, 196), 196)
        view("low_water_crossing_from_south", from: float3(497, g(497, 212) + 1.7, 212), to: float3(497, HillLand.water + 1, 130))
        addPOI(9, y: gy)
        view("crossing_trading_post", from: float3(500, g(500, 100) + 1.7, 100), to: float3(526, gy + 3, 60))
    }

    // MARK: Lime Kiln

    /// An old lime kiln built into the side of Kiln Creek's draw: loaded from the rim at the top, drawn from an arch at
    /// the foot. The stone mill on the draw's floor, a cottage and a storage barn on the rims.
    func limeKiln() {
        let fy = g(-445, 310)
        building(-460, -444, 296, 310, floors: 2, facade: .stone, wall: .ashlar, roof: .gable, roofMat: .metal, roofTint: 6, doors: [.east, .south], tier: 1, tag: "mill")
        building(-392, -380, 334, 344, facade: .house, wall: .ashlar, roof: .gable, roofMat: .metal, roofTint: CityTint.wall(11), doors: [.south, .west], tier: 1, tag: "cottage")
        building(-496, -476, 258, 272, facade: .warehouse, wall: .wood, tint: CityTint.siding(10), roof: .gable, roofMat: .metal, roofTint: 6, doors: [.east, .south], tier: 1, tag: "storage barn")
        building(-396, -386, 356, 364, facade: .house, wall: .wood, tint: CityTint.siding(5), roof: .gable, roofMat: .metal, roofTint: 6, doors: [.west], tier: 1, tag: "cabin")
        // The kiln: a tapering stone stack against the east wall, its top level with the rim, an arch at the floor.
        let k = float2(-430, 322)
        let base = g(k.x - 5, k.y)
        let rimY = Swift.max(g(k.x + 12, k.y), base + 8)
        let topY = rimY + 0.4
        let r0: Float = 5, r1: Float = 3.8
        let layers = 6
        for i in 0..<layers {
            let y0 = base - 0.5 + (topY - base + 0.5) * Float(i) / Float(layers), y1 = base - 0.5 + (topY - base + 0.5) * Float(i + 1) / Float(layers)
            let r = r0 + (r1 - r0) * Float(i) / Float(layers - 1)
            if i == 0 {
                // The draw arch: the ground course in two halves with the opening between.
                b.box(k.x - r, k.x + r, k.y - r, k.y - 1.3, y0, y1 + 1.2, .ashlar, tint: CityTint.limestone)
                b.box(k.x - r, k.x + r, k.y + 1.3, k.y + r, y0, y1 + 1.2, .ashlar, tint: CityTint.limestone)
                b.box(k.x - 1.5, k.x + r, k.y - 1.3, k.y + 1.3, y0, y1 + 1.2, .ashlar, tint: CityTint.limestone)
                b.addLoot(float3(k.x - 3.5, base + 0.05, k.y), tier: 2)
            } else {
                b.box(k.x - r, k.x + r, k.y - r, k.y + r, Swift.max(y0, base + (topY - base) / Float(layers) + 1.2), y1, .ashlar, tint: CityTint.limestone)
            }
        }
        // The loading bridge from the rim to its top, and a parapet round the top.
        b.box(k.x + r1 - 0.2, k.x + 16, k.y - 1.2, k.y + 1.2, topY - 0.4, topY, .wood, tint: CityTint.oak)
        b.box(k.x - r1, k.x + r1, k.y - r1, k.y - r1 + 0.4, topY, topY + 0.9, .ashlar, tint: CityTint.limestone)
        b.box(k.x - r1, k.x + r1, k.y + r1 - 0.4, k.y + r1, topY, topY + 0.9, .ashlar, tint: CityTint.limestone)
        b.box(k.x - r1, k.x - r1 + 0.4, k.y - r1 + 0.4, k.y + r1 - 0.4, topY, topY + 0.9, .ashlar, tint: CityTint.limestone)
        b.take(k.x - r0 - 1, k.x + 16, k.y - r0 - 1, k.y + r0 + 1, 2)
        b.addLoot(float3(k.x - 1.5, topY + 0.05, k.y + 1.5), tier: 2)
        anchors["kiln.floor"] = float3(-446, fy, 335)
        anchors["kiln.rim"] = float3(-486, g(-486, 280), 280)
        addPOI(10, y: fy + 6)
        view("lime_kiln", from: float3(-446, g(-446, 362) + 1.7, 362), to: float3(k.x, base + 7, k.y))
        view("kiln_draw_from_rim", from: float3(-395, g(-395, 300) + 1.7, 300), to: float3(-450, fy, 330))
    }

    // MARK: Twin Oaks Winery

    /// A winery on the slope above the canyon: the stone winery with a roof terrace, a tasting room with a patio, a
    /// barrel barn, the owners' house, and terraced vineyard rows down the hill toward the river.
    func winery() {
        let gy = g(425, -155)
        building(380, 406, -182, -168, floors: 2, facade: .stone, wall: .ashlar, roof: .flat, doors: [.south, .east], tier: 2, loot: 3...4, tag: "winery")
        building(432, 448, -152, -142, facade: .shop, wall: .ashlar, roof: .flat, doors: [.south, .west], tier: 1, glass: 2, tag: "tasting room")
        building(446, 468, -183, -171, facade: .warehouse, wall: .wood, tint: CityTint.siding(10), roof: .gable, roofMat: .metal, roofTint: 6, doors: [.south, .west], tier: 1, tag: "barrel barn")
        building(382, 395, -148, -138, floors: 2, facade: .house, wall: .ashlar, roof: .gable, roofMat: .metal, roofTint: CityTint.wall(11), doors: [.south, .east], tier: 1, tag: "house")
        // Vineyard rows across the slope below: posts and a leafy row on wires, gaps to walk through.
        var r = SplitMix(0x7177E)
        var z: Float = -112
        while z < -36 {
            var x: Float = 360
            while x < 525 {
                let len = r.range(14, 22)
                let x1 = Swift.min(x + len, 525)
                let gy0 = g(x, z), gy1 = g(x1, z)
                if b.isFree(x, x1, z - 0.6, z + 0.6) && abs(gy0 - gy1) < 3 && Swift.min(gy0, gy1) > 40 {
                    // Leaves: a low hedge to the post tops; posts every few metres.
                    var px = x
                    while px < x1 - 0.5 {
                        let px1 = Swift.min(px + 4, x1)
                        let y0 = g(px, z), y1 = g(px1, z)
                        b.box(px, px1, z - 0.35, z + 0.35, Swift.min(y0, y1) + 0.35, Swift.max(y0, y1) + 1.35, .lawn, tint: CityTint.oak,
                              flags: CityBox.small, walk: .foliage)
                        b.box(px - 0.05, px + 0.05, z - 0.05, z + 0.05, y0 - 0.2, y0 + 1.5, .wood, tint: CityTint.oak, flags: CityBox.solid | CityBox.small)
                        px = px1
                    }
                    b.take(x, x1, z - 0.8, z + 0.8, 2)
                }
                x = x1 + r.range(4, 7)
            }
            z += 4.5
        }
        anchors["winery"] = float3(430, g(430, -100), -100)
        addPOI(11, y: gy)
        view("twin_oaks_winery", from: float3(432, g(432, -206) + 1.7, -206), to: float3(400, gy + 4, -168))
        view("vineyard_rows", from: float3(372, g(372, -26) + 4, -26), to: float3(470, g(470, -100), -100))
    }

    // MARK: homesteads between the places

    /// Farmhouses, barns and cabins along the roads between the places: somewhere to loot and hide on the way.
    func homesteads() {
        let spots = HillPlan.homesteads.map { ($0.x0, $0.x1, $0.z0, $0.z1, $0.facade, $0.floors, $0.tag) }
        for s in spots {
            let (x0, x1, z0, z1, facade, floors, tag) = s
            guard b.isFree(x0 - 2, x1 + 2, z0 - 2, z1 + 2) else { continue }
            let (lo, hi) = b.groundRange(x0 - 1, x1 + 1, z0 - 1, z1 + 1)
            guard hi - lo < 3.4, lo > HillLand.water + 2 else {
                print("hill-country: \(tag) at (\(x0), \(z0)) left out: \(hi - lo) m of slope")
                continue
            }
            let wood = facade == .house && rng.chance(0.5)
            let flat = facade == .warehouse && rng.chance(0.4)
            let wide = x1 - x0 >= z1 - z0
            building(x0, x1, z0, z1, floors: floors, facade: facade, wall: facade == .warehouse ? .metal : (wood ? .wood : .ashlar),
                     tint: facade == .warehouse ? CityTint.wall(rng.chance(0.5) ? 3 : 6) : (wood ? CityTint.siding(rng.int(12)) : CityTint.limestone),
                     roof: flat ? .flat : .gable, roofMat: .metal, roofTint: rng.chance(0.5) ? 6 : CityTint.lightConcrete,
                     doors: wide ? [.south, .north] : [.east, .west], tier: 1, loot: 3...4, tag: tag)
        }
    }

    // MARK: trees

    /// Ashe juniper thick on the slopes (the cedar brakes), live oak mottes on the open plateau, cedar elm and pecan in
    /// the draws and bottoms, bald cypress along the river and the lake, and scrub under it all. Thinner past the edge.
    func trees() {
        let c = city!
        var r = SplitMix(0x7EE5)
        let step: Float = 7
        var z = -c.half + 4
        while z < c.half - 4 {
            var x = -c.half + 4
            while x < c.half - 4 {
                let px = x + r.range(-3, 3), pz = z + r.range(-3, 3)
                let roll = r.float(), pick = r.float(), size = r.float()
                x += step
                // Past the edge, thinner and thinner: a quarter of the squares near it, none past 700 m out.
                let out = Swift.max(abs(px), abs(pz)) - HillLand.box
                let outside = out > 30
                if outside && (out > 520 || (Int((px + 2000) / step) % 2 != 0 || Int((pz + 2000) / step) % 2 != 0) || roll > 0.3 + 0.7 * (1 - out / 520)) { continue }
                guard b.occupancy(px, pz) == 0 else { continue }
                let h = g(px, pz)
                guard h > HillLand.water + 1.2, !inLake(px, pz), !(inLake(px + 3, pz) && h < HillLand.lake + 1) else { continue }
                let up = terrain.normal(px, pz).y
                guard up > 0.74 else { continue }
                let t = c.groundType(px, pz)
                let motte = Noise.fbm(px / 55, pz / 55, octaves: 2, seed: 41)
                let river = HillLand.nearest(float2(px, pz), HillLand.river).d
                var species: TreeSpecies?
                if river < 70 && h < HillLand.water + 9 {
                    if roll < 0.32 { species = TreeSpecies.pick(pick, [(.cypress, 0.65), (.pecan, 0.15), (.cedarElm, 0.12), (.liveOak, 0.08)]) }
                } else {
                    switch t {
                    case .forest:
                        if roll < 0.5 { species = TreeSpecies.pick(pick, [(.juniper, 0.72), (.liveOak, 0.14), (.bush, 0.09), (.cedarElm, 0.05)]) }
                    case .grass:
                        if roll < 0.22 { species = TreeSpecies.pick(pick, [(.cedarElm, 0.35), (.pecan, 0.25), (.liveOak, 0.3), (.bush, 0.1)]) }
                    case .dryGrass:
                        let p: Float = motte > 0.22 ? 0.36 : 0.03
                        if roll < p { species = TreeSpecies.pick(pick, motte > 0.22 ? [(.liveOak, 0.7), (.juniper, 0.2), (.bush, 0.1)] : [(.liveOak, 0.3), (.juniper, 0.4), (.bush, 0.3)]) }
                    case .rock:
                        if roll < 0.08 { species = TreeSpecies.pick(pick, [(.juniper, 0.7), (.bush, 0.3)]) }
                    case .gravel:
                        if roll < 0.06 { species = .bush }
                    default:
                        break
                    }
                }
                guard let s = species else { continue }
                if outside && s == .bush { continue }
                let scale = s.scales.lowerBound + (s.scales.upperBound - s.scales.lowerBound) * size
                guard b.roomForTree(px, pz, kind: s, scale: scale) else { continue }
                b.tree(px, pz, kind: s.rawValue, scale: scale)
            }
            z += step
        }
        // Live oaks round the courthouse square and along its walks, and in the yards of the places.
        var o = SplitMix(0x0A75)
        for p in [float2(-16, 352), float2(56, 352), float2(-16, 428), float2(56, 428), float2(-16, 390), float2(56, 390)] {
            if b.occupancy(p.x, p.y) == 0 { b.tree(p.x, p.y, kind: TreeSpecies.liveOak.rawValue, scale: o.range(0.66, 0.8)) }
        }
        for (i, poi) in HillPlan.places.enumerated() where i != 0 {
            for _ in 0..<12 {
                let p = poi.center + float2(o.range(-poi.radius, poi.radius), o.range(-poi.radius, poi.radius)) * 0.7
                guard b.occupancy(p.x, p.y) == 0, !wet(p.x, p.y), terrain.normal(p.x, p.y).y > 0.85 else { continue }
                let s: TreeSpecies = o.chance(0.7) ? .liveOak : .cedarElm
                b.tree(p.x, p.y, kind: s.rawValue, scale: s.scales.lowerBound + (s.scales.upperBound - s.scales.lowerBound) * o.float())
            }
        }
        var counts = [Int](repeating: 0, count: TreeSpecies.allCases.count)
        for t in c.trees {
            counts[Int(t.kind)] += 1
            c.shadeDisc(t.position.x, t.position.z, radius: CityModel.treeRadius(t) * 0.9, to: 0.6)
        }
        print("hill-country: trees by species: " + TreeSpecies.allCases.map { "\($0.name) \(counts[Int($0.rawValue)])" }.joined(separator: ", "))
    }

    // MARK: limestone

    /// Limestone ledges weathering out of the slopes too steep for soil: the canyon's walls, the mesas' talus, the
    /// draws, the quarry's benches. Each faces downhill, sunk into the slope.
    func limestone() {
        let c = city!
        var r = SplitMix(0x11E5)
        var near = Set<Int64>()
        func key(_ x: Float, _ z: Float) -> Int64 { Int64((x / 8).rounded(.down)) << 32 | Int64(UInt32(bitPattern: Int32((z / 8).rounded(.down)))) }
        for l in b.loot { near.insert(key(l.position.x, l.position.z)) }
        var trunks = Set<Int64>()
        for t in c.trees where t.kind != TreeSpecies.bush.rawValue { trunks.insert(key(t.position.x * 2, t.position.z * 2)) }
        func clear(_ x: Float, _ z: Float) -> Bool {
            for dz in [-5, 0, 5] as [Float] {
                for dx in [-5, 0, 5] as [Float] where near.contains(key(x + dx, z + dz)) { return false }
            }
            return !trunks.contains(key(x * 2, z * 2))
        }
        let names = ["ls_ledge_a", "ls_ledge_b", "ls_ledge_c"]
        var cliff = 0
        var placed = 0
        let step: Float = 7
        var z = -HillLand.box - 60
        while z < HillLand.box + 60 {
            var x = -HillLand.box - 60
            while x < HillLand.box + 60 {
                let px = x + r.range(-2.5, 2.5), pz = z + r.range(-2.5, 2.5)
                let roll = r.float(), pick = r.int(names.count), sc = r.range(1.0, 1.9)
                x += step
                let n = terrain.normal(px, pz)
                // On the cliffs themselves: bigger blocks, standing out of the face. Only to look at: nobody climbs them.
                // (Only with more cliff above them, so none stands up over the rim.)
                let above = g(px - n.x / Swift.max(0.2, length(float2(n.x, n.z))) * 4, pz - n.z / Swift.max(0.2, length(float2(n.x, n.z))) * 4)
                if n.y < 0.48 && n.y > 0.12 && roll < 0.5 && above > g(px, pz) + 2.5 && !wet(px, pz) && g(px, pz) > HillLand.water + 1.5 && b.occupancy(px, pz) != 2 {
                    let big = 1.1 + sc * 0.4
                    // Only where it can sit in the cliff with its foot in the ground all round (`RockSeat`).
                    guard b.rockFits(names[pick], px, pz, yaw: atan2(n.x, n.z), scale: big) else { continue }
                    b.prop(names[pick], px, pz, y: g(px, pz) - 1.1 * big, yaw: atan2(n.x, n.z), scale: big, solidSize: nil)
                    cliff += 1
                    continue
                }
                guard roll < 0.34 else { continue }
                guard n.y > 0.5, n.y < 0.86 else { continue }
                guard b.occupancy(px, pz) == 0, !wet(px, pz), g(px, pz) > HillLand.water + 2.5, clear(px, pz) else { continue }
                let yaw = atan2(n.x, n.z)
                guard b.rockFits(names[pick], px, pz, yaw: yaw, scale: sc) else { continue }
                b.prop(names[pick], px, pz, y: g(px, pz) - 0.7 * sc, yaw: yaw, scale: sc, solidSize: float3(2.6, 1.9, 2.6))
                placed += 1
            }
            z += step
        }
        print("hill-country: \(placed) limestone ledges on the slopes, \(cliff) on the cliffs")
    }

    /// Boulders fallen from the cliffs: at the foot of the mesas' caprock, on the river's bars and on the open plateau.
    /// Cover on open ground.
    func boulders() {
        var r = SplitMix(0xB0B0)
        let names = ["fr_rock_a", "fr_rock_b", "fr_rock_c"]
        let sizes: [float3] = [float3(3.3, 1.5, 3.3), float3(5.2, 2.1, 5.2), float3(1.7, 0.75, 1.7)]
        var placed = 0
        for _ in 0..<5000 where placed < 900 {
            let p = float2(r.range(-HillLand.box + 10, HillLand.box - 10), r.range(-HillLand.box + 10, HillLand.box - 10))
            let k = r.int(3), sc = r.range(0.6, 1.25), yaw = r.range(0, 6.28), roll = r.float()
            let h = g(p.x, p.y)
            let up = terrain.normal(p.x, p.y).y
            // Under the cliffs (a steep slope just uphill) more than anywhere.
            let uphill = terrain.normal(p.x + 6, p.y).y < 0.7 || terrain.normal(p.x - 6, p.y).y < 0.7 || terrain.normal(p.x, p.y + 6).y < 0.7 || terrain.normal(p.x, p.y - 6).y < 0.7
            let bar = h < HillLand.water + 5 && HillLand.nearest(p, HillLand.river).d < 70
            guard roll < (uphill ? 0.9 : bar ? 0.6 : 0.18) else { continue }
            guard up > 0.72, b.occupancy(p.x, p.y) == 0, !wet(p.x, p.y), !wet(p.x + 3, p.y), !wet(p.x - 3, p.y) else { continue }
            let half = sizes[k].x * 0.5 * sc
            guard b.isFree(p.x - half, p.x + half, p.y - half, p.y + half) else { continue }
            let (lo, hi) = b.groundRange(p.x - half, p.x + half, p.y - half, p.y + half)
            guard hi - lo < 2.4, b.rockFits(names[k], p.x, p.y, yaw: yaw, scale: sc) else { continue }
            b.prop(names[k], p.x, p.y, y: lo - 0.35, yaw: yaw, scale: sc, solidSize: sizes[k])
            b.take(p.x - half, p.x + half, p.y - half, p.y + half, 2)
            placed += 1
        }
        print("hill-country: \(placed) boulders")
    }

    // MARK: ziplines and jump towers

    /// Ziplines tie the heights together and get people out of the low ground both ways (a cable can be ridden up as
    /// well as down); jump towers in the low places throw people back up into the sky.
    func movement() {
        /// Where along the cable (0 to 1) a rider would first hit the ground or something solid, if anywhere.
        func blocked(_ a: float3, _ c: float3) -> Float? {
            let lo = simd_min(a, c) - float3(1, Zipline.hang + 1, 1), hi = simd_max(a, c) + 1
            let near = city.boxes.filter { $0.flags & CityBox.solid != 0 && $0.max.x > lo.x && $0.min.x < hi.x && $0.max.z > lo.z && $0.min.z < hi.z && $0.max.y > lo.y && $0.min.y < hi.y }
            let n = Int(length(c - a) / 1.5)
            for k in 1..<Swift.max(n, 2) {
                let t = Float(k) / Float(n)
                let p = a + (c - a) * t
                if length(p - a) < 4 || length(p - c) < 4 { continue }
                if p.y - Zipline.hang - 0.6 < g(p.x, p.z) { return t }
                let body = AABB(min: p - float3(0.35, Zipline.hang, 0.35), max: p + float3(0.35, -0.2, 0.35))
                if near.contains(where: { $0.aabb.overlaps(body) }) { return t }
            }
            return nil
        }
        /// A cable between two spots on the ground (a rim, a bar, a pad): each end 3.4 m up a pole, an end raised on a
        /// platform with steps up to it where the cable needs more height to clear the ground between.
        func line(_ name: String, _ a0: float3?, _ c0: float3?) {
            guard let a0, let c0 else {
                print("hill-country: zipline \(name) left out: no anchor")
                return
            }
            var a = a0 + float3(0, 3.4, 0), c = c0 + float3(0, 3.4, 0)
            var ra: Float = 0, rc: Float = 0
            while let t = blocked(a, c) {
                // Raise the end nearer what's in the way.
                if (t > 0.5 && rc < 18) || ra >= 18 {
                    guard rc < 18 else { break }
                    c.y += 1.5
                    rc += 1.5
                } else {
                    a.y += 1.5
                    ra += 1.5
                }
            }
            if blocked(a, c) != nil {
                print("hill-country: zipline \(name) from \(a0) to \(c0) left out: something is in the way")
                return
            }
            for (e, e0, other) in [(a, a0, c), (c, c0, a)] {
                pole(e.x, e.z, top: e.y)
                let deck = e.y - 3.4
                if deck > e0.y + 1.4 {
                    // A platform under the cable, and steps down from it, away from the cable.
                    b.box(e.x - 1.5, e.x + 1.5, e.z - 1.5, e.z + 1.5, deck - 0.3, deck, .steel, tint: 6)
                    let away = float2(e.x - other.x, e.z - other.z)
                    let dir: float2 = abs(away.x) > abs(away.y) ? float2(away.x > 0 ? 1 : -1, 0) : float2(0, away.y > 0 ? 1 : -1)
                    let side = float2(-dir.y, dir.x)
                    for k in 0..<160 {
                        let top = deck - Float(k) * 0.2
                        let m = float2(e.x, e.z) + dir * (1.5 + (Float(k) + 0.5) * 0.28)
                        let gy = g(m.x, m.y)
                        if top <= gy + 0.05 { break }
                        let p0 = m - dir * 0.14 - side * 1.1, p1 = m + dir * 0.14 + side * 1.1
                        b.box(Swift.min(p0.x, p1.x), Swift.max(p0.x, p1.x), Swift.min(p0.y, p1.y), Swift.max(p0.y, p1.y), gy - 0.4, top, .steel, tint: 6,
                              flags: CityBox.solid | CityBox.small | CityBox.noBottom)
                    }
                }
                b.take(e.x - 1.6, e.x + 1.6, e.z - 1.6, e.z + 1.6, 2)
            }
            ziplines.append(Zipline(a: a, b: c))
            b.beam(a, c, radius: 0.04, .steel, tint: 6, walk: .cable)
            print(String(format: "hill-country: zipline %@, %.0f m, %.0f m to %.0f m", name, length(c - a), a.y, c.y))
        }
        let A = anchors
        line("Radio Ridge to the ranch", A["radio.south"], A["ranch"])
        line("Radio Ridge to Mesa Lodge", A["radio.east"], A["lodge.west"])
        line("Mesa Lodge to the quarry", A["lodge.east"], float3(368, g(368, -388), -388))
        line("Mesa Lodge to the bridge", A["lodge.southeast"], float3(216, g(216, -72), -72))
        line("quarry floor to rim", A["quarry.floor"], A["quarry.rim"])
        line("dam foot to crest", A["dam.foot"], A["dam.crest.north"])
        line("Blue Hole to the cliff top", A["bluehole.bar"], A["bluehole.rim"])
        line("kiln floor to rim", A["kiln.floor"], A["kiln.rim"])
        line("crossing to the north rim", A["crossing.bank"], float3(450, g(450, -10), -10))
        line("Mesa Lodge down to Hackberry Draw", A["lodge.south"], float3(-110, g(-110, -150), -150))

        // Jump towers: in the low places.
        let pads: [float2] = [float2(-30, 84), float2(-224, -18), float2(478, -446), float2(-448, 330), float2(497, 200), float2(-140, -150), float2(250, 16)]
        for p in pads {
            var q = p
            for _ in 0..<40 where b.occupancy(q.x, q.y) == 2 || b.occupancy(q.x, q.y) == 3 || wet(q.x, q.y) || terrain.normal(q.x, q.y).y < 0.8 {
                q += float2(rng.range(-6, 6), rng.range(-6, 6))
            }
            let (lo, hi) = b.groundRange(q.x - 1.8, q.x + 1.8, q.y - 1.8, q.y + 1.8)
            let top = hi + 0.4
            b.box(q.x - 1.8, q.x + 1.8, q.y - 1.8, q.y + 1.8, lo - 0.3, top, .steel, tint: CityTint.burntOrange)
            for (dx, dz) in [(-1.6, -1.6), (1.4, -1.6), (-1.6, 1.4), (1.4, 1.4)] as [(Float, Float)] {
                b.box(q.x + dx, q.x + dx + 0.2, q.y + dz, q.y + dz + 0.2, top, top + 7, .steel, tint: 6, flags: CityBox.small)
            }
            b.box(q.x - 1.8, q.x + 1.8, q.y - 1.8, q.y + 1.8, top + 7, top + 7.3, .steel, tint: CityTint.burntOrange, flags: CityBox.small | CityBox.noBottom)
            b.take(q.x - 2, q.x + 2, q.y - 2, q.y + 2, 2)
            jumpTowers.append(JumpTower(base: float3(q.x, top, q.y)))
        }
        if let z = ziplines.first {
            let d = normalize(float3(z.b.x - z.a.x, 0, z.b.z - z.a.z)), side = float3(-d.z, 0, d.x)
            var e = z.a - d * 7 + side * 2.5
            e.y = g(e.x, e.z) + 2.2
            view("zipline", from: e, to: z.a + (z.b - z.a) * 0.4)
        }
        if ziplines.count > 1 {
            let z = ziplines[1]
            view("zipline_mesa_to_mesa", from: z.a + float3(2, 1, 2), to: z.b)
        }
    }

    // MARK: battle royale layout

    func layout() {
        // Loot lying about outdoors on the open ground and in the bottoms; better at the hot places.
        var r = SplitMix(0x1007)
        var placed = 0
        for _ in 0..<5000 where placed < 950 {
            let x = r.range(-HillLand.box + 6, HillLand.box - 6), z = r.range(-HillLand.box + 6, HillLand.box - 6)
            guard b.occupancy(x, z) == 0 || b.occupancy(x, z) == 4, !wet(x, z), terrain.normal(x, z).y > 0.85 else { continue }
            b.addLoot(float3(x, g(x, z) + 0.05, z), tier: 0)
            placed += 1
        }
        for i in b.loot.indices {
            let p = b.loot[i].position
            for poi in pois where poi.tier >= 2 && length(float2(p.x - poi.center.x, p.z - poi.center.z)) < poi.radius {
                b.loot[i].tier = Swift.min(3, Swift.max(b.loot[i].tier, 1) + 1)
                break
            }
        }
    }

    func finish() {
        let c = city!
        map.city = c
        map.props.append(contentsOf: c.barrelProps)
        map.terrain = terrain
        map.world.bounds = AABB(min: float3(-c.half, -20, -c.half), max: float3(c.half, 700, c.half))
        c.addCollision(to: map.world)
        let shapesFrom = map.world.props.count
        for p in prisms { map.world.addProp([p]) }
        c.structure?.attachShapes(map.world, from: shapesFrom, city: c)
        // A zipline from a roof goes when that roof comes down (`Structure.swift`).
        map.world.ziplines = ziplines.map { z in
            var z = z
            z.part = c.structure?.roofBay(at: z.a.y >= z.b.y ? z.a : z.b) ?? 0
            return z
        }
        map.world.jumpTowers = jumpTowers
        let t = terrain!
        let L = HillLand.lakeRect
        // The lake, flat; the river below the dam, stepping down its course as it is drawn.
        let field = buildWater()
        c.water = field
        map.world.water = [
            WaterBody(level: HillLand.lake, contains: { x, z in x > L.x0 && x < L.x1 && z > L.z0 && z < L.z1 && t.height(x, z) < HillLand.lake }),
            WaterBody(level: HillCountryGenerator.riverTop, contains: { x, z in field.wet(x, z, ground: t.height(x, z)) != nil },
                      surface: { x, z in field.surface(x, z) ?? HillCountryGenerator.riverTop }),
        ]
        // Drop the loot spots that ended up inside something or floating: every one left can be stood at.
        let loot = b.loot.filter { l in
            !map.world.overlaps(AABB(min: l.position + float3(-0.3, 0.12, -0.3), max: l.position + float3(0.3, 1.0, 0.3)))
                && l.position.y - map.world.groundHeight(at: l.position + float3(0, 0.3, 0), radius: 0.2) < 0.25
        }
        map.royale = RoyaleLayout(pois: pois, loot: loot, ziplines: ziplines, jumpTowers: jumpTowers, playable: HillCountryGenerator.playable, dropHeight: 400)
        map.environment.skyFile = "sky.jpg"
        map.environment.fogColor = float3(0.72, 0.76, 0.82)
        map.environment.fogDensity = 0.00036
        map.environment.ambient = 1.0
        // The small square a stand-in navigation grid covers until bots can roam the whole map: the courthouse lawn.
        // Roomy enough that 64 bots in a team game spread through the town rather than queue in its streets.
        map.playArea = AABB(min: float3(-55, 0, 320), max: float3(95, 0, 465))
        map.navCeiling = 3
        let spots: [(Float, Float)] = [(-14, 352), (-10, 352), (-6, 352), (-14, 356), (-10, 356)]
        map.attackerSpawns = spots.map { float3($0.0, g($0.0, $0.1), $0.1) }
        map.defenderSpawns = spots.map { float3($0.0 + 60, g($0.0 + 60, $0.1 + 70), $0.1 + 70) }
        map.attackerBuy = AABB(min: float3(-24, -5, 346), max: float3(0, 120, 366))
        map.defenderBuy = AABB(min: float3(40, -5, 414), max: float3(64, 120, 434))
        map.lineUpOrigin = float3(-6, g(-6, 420), 420)
        map.menuCenter = float3(0, 70, 0)
        map.menuRadius = 520
        map.menuHeight = 230
        // Pictures from the air.
        view("dropship_view", from: float3(-700, 400, 700), to: float3(0, 40, -50))
        view("full_map", from: float3(0, 1250, 220), to: float3(0, 0, 0))
        view("canyon", from: float3(110, 40, 60), to: float3(-150, 10, 60))
        print("hill-country: \(loot.count) of \(b.loot.count) loot spots kept, \(ziplines.count) ziplines, \(jumpTowers.count) jump towers")
    }
}
