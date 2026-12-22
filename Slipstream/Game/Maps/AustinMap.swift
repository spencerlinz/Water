import Foundation
import simd

/// Austin, Texas, squeezed into four kilometres a side for a battle royale. -Z is north, +X east, metres, the origin
/// in the middle. The Colorado River (Lady Bird Lake) comes down from the north-west past Mount Bonnell and runs
/// east across the south-middle of the map. Downtown's grid lies north of it with Congress Avenue running up to the
/// Capitol on its hill; the University of Texas and its tower are north of that, I-35 runs up the east side of
/// downtown on two decks, East Austin and Mueller's old airfield lie beyond. South of the river are Auditorium
/// Shores, South Congress, Zilker Park, Barton Springs and the Barton Creek greenbelt; the West Lake Hills and
/// Mount Bonnell are the high, cedar-covered west.
///
/// Everything is generated from a fixed seed, so every run and every player gets the same city.
extension GameMap {
    func buildAustin() {
        let start = Date()
        AustinGenerator(map: self).build()
        print(String(format: "austin: built in %.2fs", Date().timeIntervalSince(start)))
    }
}

/// The lie of the land: the river, the creek, the hills, and what is flattened for building.
enum AustinLand {
    static let waterLevel: Float = 4
    static let deckTop: Float = 15

    /// The river, the creek and Barton Springs pool of the map being built (Austin's own, or Austin Compact's).
    static var river: [float2] { AustinPlan.current.river }
    static var creek: [float2] { AustinPlan.current.creek }
    static var pool: (x0: Float, x1: Float, z0: Float, z1: Float, level: Float) { AustinPlan.current.pool }

    static let fullRiver: [float2] = [
        float2(-2600, -1700), float2(-2150, -1350), float2(-1800, -1050), float2(-1715, -800), float2(-1600, -450), float2(-1420, -100),
        float2(-1250, 180), float2(-1050, 320), float2(-700, 345), float2(-300, 335), float2(0, 330), float2(250, 345), float2(480, 400),
        float2(700, 395), float2(1000, 360), float2(1400, 380), float2(1800, 450), float2(2200, 520), float2(2700, 600),
    ]
    static let fullCreek: [float2] = [
        float2(-760, 400), float2(-720, 560), float2(-760, 760), float2(-880, 880), float2(-1000, 960), float2(-1200, 1100),
        float2(-1450, 1350), float2(-1750, 1600), float2(-2100, 1900), float2(-2700, 2300),
    ]
    static let fullPool = (x0: Float(-1010), x1: Float(-870), z0: Float(800), z1: Float(830), level: Float(9.2))

    /// Distance from a point to a line through points, and how far along the line the nearest point is.
    @inline(__always) static func distance(_ p: float2, _ line: [float2]) -> (d: Float, along: Float) {
        var best = Float.greatestFiniteMagnitude, bestAlong: Float = 0, run: Float = 0
        for i in 0..<(line.count - 1) {
            let a = line[i], b = line[i + 1]
            let ab = b - a
            let len = length(ab)
            let t = simd_clamp(dot(p - a, ab) / (len * len), 0, 1)
            let d = length(p - (a + ab * t))
            if d < best {
                best = d
                bestAlong = run + t * len
            }
            run += len
        }
        return (best, bestAlong)
    }

    static func riverHalfWidth(_ z: Float) -> Float { 55 + 17 * smoothstep(-250, 150, z) }

    @inline(__always) static func gauss(_ x: Float, _ z: Float, _ cx: Float, _ cz: Float, _ s: Float) -> Float {
        let dx = x - cx, dz = z - cz
        return exp(-(dx * dx + dz * dz) / (2 * s * s))
    }

    /// 1 inside the rectangle, falling to 0 over `feather` outside it.
    @inline(__always) static func rect(_ x: Float, _ z: Float, _ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float, _ feather: Float) -> Float {
        let dx = Swift.max(x0 - x, x - x1, 0), dz = Swift.max(z0 - z, z - z1, 0)
        return 1 - smoothstep(0, feather, (dx * dx + dz * dz).squareRoot())
    }

    @inline(__always) static func smin(_ a: Float, _ b: Float, _ k: Float) -> Float {
        let h = simd_clamp(0.5 + 0.5 * (b - a) / k, 0, 1)
        return b + (a - b) * h - k * h * (1 - h)
    }

    /// How steeply the river bank rises: gently at the parks, a cliff under Mount Bonnell.
    static func bankSlope(_ x: Float, _ z: Float) -> Float {
        var s: Float = 0.35
        s = s + (0.12 - s) * Swift.max(rect(x, z, -420, -40, 380, 600, 60), rect(x, z, -1100, -640, 360, 520, 60))
        s = s + (1.6 - s) * gauss(x, z, -1700, -760, 220)
        s = s + (0.7 - s) * rect(x, z, -2600, -1450, -1800, -200, 150)
        return s
    }

    /// Where downtown's grid is: the ground there only rises and falls gently.
    static func calm(_ x: Float, _ z: Float) -> Float {
        1 - 0.8 * Swift.max(rect(x, z, -650, 620, -1000, 260, 120), rect(x, z, 900, 1850, -1700, -1100, 100))
    }

    static func height(_ x: Float, _ z: Float) -> Float {
        var h: Float = z < 450 ? 17 - 0.0035 * z : 15.4 + (z - 450) * 0.022
        h += 14 * gauss(x, z, 0, -790, 230)
        h += 5 * gauss(x, z, 0, -1250, 380)
        h += 12 * gauss(x, z, 380, 950, 260)
        let wf = smoothstep(-650, -1450, x)
        if wf > 0 { h += (38 + 48 * Noise.fbm(x / 650, z / 650, octaves: 4, seed: 3)) * wf }
        h += 82 * gauss(x, z, -1560, -820, 170)
        h += 3.5 * Noise.fbm(x / 260, z / 260, octaves: 3, seed: 7) * calm(x, z)
        // Level ground for the parks and the airfield.
        let zilker = rect(x, z, -1150, -620, 430, 1000, 90)
        if zilker > 0 { h = h + (10 + 1.2 * Noise.fbm(x / 120, z / 120, octaves: 2, seed: 5) - h) * zilker }
        let mueller = rect(x, z, 880, 1850, -1700, -1100, 120)
        if mueller > 0 { h = h + (24 - h) * mueller }
        let field = rect(x, z, 285, 355, -1250, -1110, 40)
        if field > 0 { h = h + (21 - h) * field }
        // Hills past the edge of the map close the view.
        let e = Swift.max(abs(x), abs(z))
        if e > 1900 { h += smoothstep(1950, 2900, e) * (30 + 70 * (0.5 + 0.5 * Noise.fbm(x / 500, z / 500, octaves: 3, seed: 11))) }
        // I-35's decks come down to the ground on embankments at their north ends.
        if z < -950 && z > -1400 {
            let side = Swift.max(0, abs(x - 560) - 20) * 0.7
            if z > -1110 { h = Swift.max(h, 25 - (-950 - z) * 0.07 - side) }
            if z < -1150 { h = Swift.max(h, 32.5 - (-1150 - z) * 0.07 - side) }
        }
        // Barton Creek: a stony bed in a canyon with limestone walls, shallow through Zilker.
        let c = distance(float2(x, z), fullCreek)
        if c.d < 260 {
            let floor = 5.5 + Swift.max(0, c.along - 550) * 0.03
            let exits = Noise.value(c.along / 90, 0, seed: 21) > 0.35
            let slope: Float = exits ? 0.55 : 1.6 + 0.4 * Noise.value(c.along / 40, 3, seed: 23)
            // The walls wander in and out and have ledges.
            let wd = c.d + 7 * Noise.value(c.along / 70, 1, seed: 22) + 2.5 * Noise.value(c.along / 17, x / 23 + z / 29, seed: 24)
            // A rounded foot where the floor meets the wall.
            let out = wd - 14
            var canyon = floor + (out > 12 ? out : 3 * log(1 + exp(out / 3))) * slope
            if c.along < 650 { canyon = Swift.max(canyon, h - 3.5)
            }
            h = smin(h, canyon, 2)
        }
        // The river.
        let r = distance(float2(x, z), fullRiver)
        let w = riverHalfWidth(z)
        if r.d < w + 400 {
            let bed: Float
            if r.d < w {
                bed = waterLevel - 0.3 - Swift.min(4.7, (w - r.d) * 0.25)
            } else {
                bed = waterLevel - 0.3 + (r.d - w) * bankSlope(x, z)
            }
            h = smin(h, bed, 3)
        }
        // Barton Springs pool.
        let p = fullPool
        let inPool = rect(x, z, p.x0, p.x1, p.z0, p.z1, 0.01)
        if x > p.x0 - 1 && x < p.x1 + 1 && z > p.z0 - 1 && z < p.z1 + 1 {
            let shallow = smoothstep(p.x1 - 18, p.x1, x)
            let bed = p.level - 2.6 + 2.3 * shallow
            h = Swift.min(h, inPool > 0.5 ? bed : h)
        }
        return h
    }
}

/// Builds Austin into a map: terrain, roads, buildings, trees, loot and the battle royale layout.
final class AustinGenerator {
    let map: GameMap
    var city: CityModel!
    var b: CityBuilder!
    var terrain: Terrain!
    var pois: [PointOfInterest] = []
    var ziplines: [Zipline] = []
    var jumpTowers: [JumpTower] = []
    var landmarkPrisms: [Prism] = []
    var rng = SplitMix(0xA0571)
    /// Which Austin: the whole city, or the compact one (`AustinCompactMap.swift`).
    let plan: AustinPlan

    init(map: GameMap, plan: AustinPlan = .full) {
        self.map = map
        self.plan = plan
    }

    func build() {
        AustinPlan.current = plan
        DecorSections.custom = nil
        let t0 = Date()
        city = CityModel(half: plan.half, heightCell: 2, heightMargin: 1024)
        city.waterLevel = AustinLand.waterLevel
        city.pools = [(AustinLand.pool.x0, AustinLand.pool.x1, AustinLand.pool.z0, AustinLand.pool.z1, AustinLand.pool.level)]
        let height = plan.height
        city.fillHeights { height($0, $1) }
        terrain = city.makeTerrain()
        let t1 = Date()
        b = CityBuilder(city: city, terrain: terrain, seed: 0x5EED_A057)
        baseCover()
        let t2 = Date()
        markWater()
        roads()
        let t3 = Date()
        bridges()
        interstate()
        downtown()
        capitol()
        campus()
        rainey()
        southCongress()
        parks()
        mueller()
        railway()
        neighborhoods()
        mountBonnell()
        // Furnishing and decorating, section by section (`Decor/`), before the forests fill what's left.
        DecorPass.run(b)
        DecorGallery.build(b)
        let t4 = Date()
        forests()
        riversideTrees()
        assignSpecies()
        limestone()
        // (Ziplines and jump towers are left whole: `StructurePieces.swift`.)
        b.fixture { movement() }
        layout()
        let t5 = Date()
        city.finalize()
        city.structure = CityStructure(city: city, recorder: b.structure)
        FacadePlanner.plan(b)
        city.structure?.assignFacades(city)
        DoorField.plan(b)
        finishMap()
        print(String(format: "\(plan.name): heights %.2fs, cover %.2fs, roads %.2fs, buildings %.2fs, trees+layout %.2fs, finish %.2fs",
                     t1.timeIntervalSince(t0), t2.timeIntervalSince(t1), t3.timeIntervalSince(t2), t4.timeIntervalSince(t3),
                     t5.timeIntervalSince(t4), Date().timeIntervalSince(t5)))
        print("\(plan.name): \(city.boxes.count) boxes, \(city.trees.count) trees, \(city.props.count) props, \(b.loot.count) loot spots")
    }

    func g(_ x: Float, _ z: Float) -> Float { terrain.height(x, z) }

    // MARK: ground cover

    func baseCover() {
        let c = city!
        let n = c.coverSize
        let compact = plan.kind == .compact
        let P = plan.playable
        c.cover.withUnsafeMutableBufferPointer { buf in
            let p = buf.baseAddress!
            DispatchQueue.concurrentPerform(iterations: n) { j in
                let z = c.coverOrigin.y + Float(j) + 0.5
                for i in 0..<n {
                    let x = c.coverOrigin.x + Float(i) + 0.5
                    let wf = compact ? smoothstep(-640, -1000, x) : smoothstep(-650, -1300, x)
                    let wild = Noise.fbm(x / 140, z / 140, octaves: 3, seed: 17)
                    var t: GroundType = .grass
                    if wf > 0.4 && wild > -0.15 { t = .forest } else if wf > 0.3 || wild > 0.32 { t = .dryGrass }
                    if compact {
                        // Past the edge: open hills, thinly wooded, so the scenery costs little to draw.
                        if x < P.min.x - 20 || x > P.max.x + 20 || z < P.min.z - 20 || z > P.max.z + 20 { t = wild > 0.3 ? .forest : .dryGrass }
                    } else if Swift.max(abs(x), abs(z)) > 1900 { t = wild > 0 ? .forest : .dryGrass }
                    p[j * n + i] = t.rawValue
                }
            }
        }
    }

    /// Water, its banks, the creek bed, and keeping building off all of them.
    func markWater() {
        let c = city!
        let river = AustinLand.river, creek = AustinLand.creek
        for (line, reach, isRiver) in [(river, Float(110), true), (creek, Float(40), false)] {
            for s in 0..<(line.count - 1) {
                let a = line[s], bb = line[s + 1]
                let lo = simd_min(a, bb) - reach, hi = simd_max(a, bb) + reach
                let i0 = Swift.max(0, Int(lo.x + c.half)), i1 = Swift.min(c.coverSize - 1, Int(hi.x + c.half))
                let j0 = Swift.max(0, Int(lo.y + c.half)), j1 = Swift.min(c.coverSize - 1, Int(hi.y + c.half))
                guard i0 <= i1, j0 <= j1 else { continue }
                for j in j0...j1 {
                    for i in i0...i1 {
                        let x = Float(i) - c.half + 0.5, z = Float(j) - c.half + 0.5
                        let h = g(x, z)
                        let k = j * c.coverSize + i
                        if isRiver {
                            let w = AustinLand.riverHalfWidth(z)
                            let d = AustinLand.distance(float2(x, z), river).d
                            if h < c.waterLevel + 0.4 { c.cover[k] = GroundType.mud.rawValue } else if h < c.waterLevel + 1.6 { c.cover[k] = GroundType.sand.rawValue }
                            if d < w + 8 { b.occ[k] = 3 }
                        } else {
                            let d = AustinLand.distance(float2(x, z), creek)
                            if d.d < 14 { c.cover[k] = GroundType.gravel.rawValue }
                            if d.d < 28 { b.occ[k] = 3 }
                        }
                    }
                }
            }
        }
        // Barton Springs: the pool's surround is paved and the lawn slopes down to it.
        let p = AustinLand.pool
        c.paint(p.x0 - 6, p.x1 + 6, p.z0 - 6, p.z1 + 6, .sidewalk)
        c.paint(p.x0, p.x1, p.z0, p.z1, .rock)
        b.take(p.x0 - 8, p.x1 + 8, p.z0 - 8, p.z1 + 8, 3)
    }

    // MARK: roads

    struct Road {
        var points: [float2]
        var width: Float
        var walk: Float = 3
    }
    var roadList: [Road] = []

    func road(_ pts: [float2], width: Float, walk: Float = 0) {
        roadList.append(Road(points: pts, width: width, walk: walk))
    }

    /// Downtown's grid: streets north-south and east-west.
    static let gridX: [(Float, Float)] = [(-600, 24), (-510, 16), (-425, 16), (-340, 16), (-255, 18), (-170, 18), (-85, 18), (0, 30),
                                          (85, 18), (170, 18), (255, 18), (340, 16), (425, 16)]
    static let gridZ: [(Float, Float)] = [(210, 24), (125, 16), (40, 16), (-45, 16), (-130, 18), (-215, 18), (-300, 16), (-385, 16),
                                          (-470, 16), (-555, 16), (-640, 18), (-725, 14), (-810, 14), (-900, 14), (-1000, 22)]

    func roads() {
        let c = city!
        if plan.kind == .compact { compactArterials() } else {
        // Arterials, north-south.
        road([float2(-600, -2048), float2(-600, 2048)], width: 24, walk: 3)                  // Lamar
        road([float2(-255, 210), float2(-255, -2048)], width: 18, walk: 3)                  // Guadalupe
        road([float2(0, -640), float2(0, 2048)], width: 30, walk: 4)                         // Congress / South Congress
        road([float2(-170, 330), float2(-170, 2048)], width: 18, walk: 2)                   // South First
        road([float2(-1150, -2048), float2(-1150, 2048)], width: 30, walk: 0)               // MoPac
        road([float2(1500, -2048), float2(1500, 2048)], width: 18, walk: 2)                 // Pleasant Valley
        road([float2(170, -1040), float2(170, -2048)], width: 14, walk: 2)                  // Speedway
        // East-west.
        road([float2(-1150, 210), float2(2048, 210)], width: 24, walk: 3)                   // Cesar Chavez
        road([float2(-1100, 465), float2(-400, 465), float2(2048, 470)], width: 18, walk: 2) // Barton Springs Rd / Riverside
        road([float2(-1300, -1000), float2(2048, -1000)], width: 22, walk: 3)               // MLK
        road([float2(-1150, -1650), float2(2048, -1650)], width: 18, walk: 2)               // 38th
        road([float2(-1150, -1950), float2(2048, -1950)], width: 18, walk: 2)               // 51st
        road([float2(605, -300), float2(2048, -300)], width: 16, walk: 2)                   // East 7th
        road([float2(605, -640), float2(2048, -640)], width: 14, walk: 2)                   // East 12th
        road([float2(-600, 1300), float2(2048, 1300)], width: 18, walk: 2)                  // Oltorf
        road([float2(-1300, 1900), float2(2048, 1900)], width: 30, walk: 0)                 // Ben White
        road([float2(-1150, -150), float2(-600, -150)], width: 14, walk: 2)                 // Enfield
        road([float2(-1150, -860), float2(-1460, -860)], width: 10, walk: 0)                // up toward Mount Bonnell
        road([float2(-1150, 560), float2(-1500, 760), float2(-2048, 1080)], width: 16, walk: 0) // Bee Caves
        road([float2(605, -1000), float2(900, -1250), float2(900, -1700)], width: 16, walk: 2) // Airport Blvd
        }
        // Downtown grid.
        for (x, w) in AustinGenerator.gridX where x != -600 && x != 0 && x != -255 {
            road([float2(x, 210), float2(x, -640)], width: w, walk: 3)
        }
        for (z, w) in AustinGenerator.gridZ where z != 210 && z != -1000 {
            if z < -650 && z > -900 {
                // Round the Capitol's grounds.
                road([float2(-600, z), float2(-158, z)], width: w, walk: 3)
                road([float2(158, z), float2(515, z)], width: w, walk: 3)
            } else {
                road([float2(-600, z), float2(515, z)], width: w, walk: 3)
            }
        }
        // I-35 at ground level: north of its decks, and south over the river.
        road([float2(560, -1400), float2(560, -2048)], width: 40, walk: 0)
        road([float2(560, 100), float2(560, 2048)], width: 40, walk: 0)

        // Paint them: sidewalks first, then the carriageway over them. Nothing on the water.
        let wet: (Float, Float) -> Bool = { x, z in self.g(x, z) < c.waterLevel + 1.2 }
        for r in roadList where r.walk > 0 {
            c.paintLine(r.points, width: r.width + r.walk * 2, .sidewalk, skip: wet)
        }
        for r in roadList {
            c.paintLine(r.points, width: r.width, .asphalt, skip: wet)
        }
        // Keep buildings off them.
        for r in roadList {
            for s in 0..<(r.points.count - 1) {
                let a = r.points[s], bb = r.points[s + 1]
                let hw = r.width * 0.5 + r.walk
                if a.x == bb.x || a.y == bb.y {
                    b.take(Swift.min(a.x, bb.x) - hw, Swift.max(a.x, bb.x) + hw, Swift.min(a.y, bb.y) - hw, Swift.max(a.y, bb.y) + hw, 1)
                } else {
                    let len = length(bb - a)
                    let steps = Int(len / 4) + 1
                    for k in 0...steps {
                        let p = a + (bb - a) * (Float(k) / Float(steps))
                        b.take(p.x - hw, p.x + hw, p.y - hw, p.y + hw, 1)
                    }
                }
            }
        }
        map.mapLines = roadList.map { ($0.points, $0.width, float4(0.32, 0.32, 0.34, 0.8)) }
    }

    // MARK: bridges

    /// A bridge along z at `x`, across whatever is below the deck between where the ground comes up to it.
    func bridge(x: Float, z: Float, width: Float, pedestrian: Bool = false, rail: Bool = false) {
        let top = AustinLand.deckTop
        var zn = z, zs = z
        while zn > z - 500 && g(x, zn) < top - 0.05 { zn -= 1 }
        while zs < z + 500 && g(x, zs) < top - 0.05 { zs += 1 }
        zn -= 2
        zs += 2
        let x0 = x - width * 0.5, x1 = x + width * 0.5
        let deckMat: CityMat = pedestrian ? .wood : .concrete
        b.box(x0, x1, zn, zs, top - 1.3, top, deckMat, tint: pedestrian ? 0 : CityTint.lightConcrete, flags: CityBox.solid)
        if !pedestrian && !rail {
            b.box(x0 + 3.2, x1 - 3.2, zn, zs, top, top + 0.03, .asphalt, tint: CityTint.asphalt, flags: CityBox.noBottom)
        }
        // Railings.
        b.box(x0, x0 + 0.35, zn, zs, top, top + 1.1, .concrete, tint: 7, flags: CityBox.solid)
        b.box(x1 - 0.35, x1, zn, zs, top, top + 1.1, .concrete, tint: 7, flags: CityBox.solid)
        // Piers where the ground is low enough to need them.
        var pz = zn + 30
        while pz < zs - 20 {
            let bed = g(x, pz)
            if bed < top - 4 {
                b.box(x0 + 1.5, x1 - 1.5, pz - 1.6, pz + 1.6, bed - 1, top - 1.3, .concrete, tint: CityTint.wall(6), flags: CityBox.solid)
            }
            pz += pedestrian ? 45 : 36
        }
        if pedestrian || rail {
            // Trusses along each side.
            let h: Float = rail ? 7 : 3.5
            var zz = zn
            let step: Float = 8
            while zz < zs - step {
                for sx in [x0 + 0.17, x1 - 0.17] {
                    b.beam(float3(sx, top, zz), float3(sx, top + h, zz + step), radius: 0.15, .steel, tint: rail ? 6 : 7)
                    b.beam(float3(sx, top + h, zz), float3(sx, top + h, zz + step), radius: 0.15, .steel, tint: rail ? 6 : 7)
                    b.box(sx - 0.15, sx + 0.15, zz - 0.15, zz + 0.15, top, top + h, .steel, tint: rail ? 6 : 7, flags: CityBox.small)
                }
                zz += step
            }
        }
        // Shade under it.
        city.shadeRect(x0, x1, zn, zs, to: 0.3, feather: 4)
        b.take(x0 - 2, x1 + 2, zn, zs, 1)
    }

    func bridges() {
        let pz = { (x: Float) -> Float in
            // Where the river's middle is at this x.
            var best: Float = 0, bestD = Float.greatestFiniteMagnitude
            for z in stride(from: Float(-1500), through: 1000, by: 2) {
                let d = AustinLand.distance(float2(x, z), AustinLand.river).d
                if d < bestD { bestD = d; best = z }
            }
            return best
        }
        if plan.kind == .compact {
            compactBridges(pz)
            return
        }
        bridge(x: 0, z: pz(0), width: 30)                   // Congress Avenue
        bridge(x: -170, z: pz(-170), width: 20)             // South First
        bridge(x: -600, z: pz(-600), width: 26)             // Lamar
        bridge(x: -520, z: pz(-520), width: 6, pedestrian: true)
        bridge(x: 1500, z: pz(1500), width: 20)             // Pleasant Valley
        bridge(x: -1150, z: pz(-1150), width: 32)           // MoPac
        bridge(x: 1050, z: pz(1050), width: 8, rail: true)  // the railway
        bridge(x: 560, z: pz(560), width: 40)               // I-35
        // MoPac over Barton Creek.
        canyonBridge(x: -1150, width: 32)
    }

    func canyonBridge(x: Float, width: Float, from: Float = 900, to: Float = 1300) {
        var z0: Float = from, z1: Float = to
        // Where the road along x crosses the creek, and how wide the canyon is there.
        var mid: Float = 1100, best = Float.greatestFiniteMagnitude
        for z in stride(from: z0, through: z1, by: 2) {
            let d = AustinLand.distance(float2(x, z), AustinLand.creek).d
            if d < best { best = d; mid = z }
        }
        let rim = Swift.max(g(x, mid - 70), g(x, mid + 70))
        let top = rim
        z0 = mid
        z1 = mid
        while z0 > mid - 150 && g(x, z0) < top - 0.05 { z0 -= 1 }
        while z1 < mid + 150 && g(x, z1) < top - 0.05 { z1 += 1 }
        z0 -= 2
        z1 += 2
        let x0 = x - width * 0.5, x1 = x + width * 0.5
        b.box(x0, x1, z0, z1, top - 1.5, top, .concrete, tint: CityTint.lightConcrete)
        b.box(x0 + 3, x1 - 3, z0, z1, top, top + 0.03, .asphalt, tint: CityTint.asphalt, flags: CityBox.noBottom)
        b.box(x0, x0 + 0.35, z0, z1, top, top + 1.1, .concrete, tint: 7)
        b.box(x1 - 0.35, x1, z0, z1, top, top + 1.1, .concrete, tint: 7)
        var pz = z0 + 25
        while pz < z1 - 15 {
            let bed = g(x, pz)
            b.box(x0 + 2, x1 - 2, pz - 1.5, pz + 1.5, bed - 1, top - 1.5, .concrete, tint: CityTint.wall(6))
            pz += 30
        }
    }

    // MARK: I-35

    /// Two decks over frontage roads from the river to the north, coming down on embankments at their north ends. A
    /// bridge that can come down (`Structure.swift`): each span of each deck rests on the row of columns at either end
    /// of it, or on the embankment, and goes when both columns at one end of it have, or when it has taken enough.
    func interstate() {
        let x0: Float = 540, x1: Float = 580
        let lower: Float = 25, upper: Float = 32.5
        let south: Float = 100
        // The rows of columns, from the south end north; the upper deck's past the lower's end only where the
        // embankment under it is still low.
        var rows: [Float] = []
        var cz = south - 6
        while cz > -1146 {
            rows.append(cz)
            cz -= 42
        }
        func underUpper(_ z: Float) -> Bool { z > -948 || g(560, z) < upper - 4 }
        var lowest = Float.greatestFiniteMagnitude
        var zz = south
        while zz >= -1150 {
            for x in [x0 - 2.4, 560, x1 + 2.4] { lowest = Swift.min(lowest, g(x, zz)) }
            zz -= 6
        }
        let si = b.structure.beginBuilding(x0: x0 - 2.4, x1: x1 + 2.4, z0: -1150, z1: south, base: lowest, fh: 4, storeys: 0, alongX: false,
                                           wallMat: .concrete, bridge: true)
        // Its foundation: the retaining wall where the lower deck comes down onto its embankment.
        b.structure.current = b.structure.add(PartInfo(building: si, kind: .foundation, storey: 0, side: 255))
        b.box(x0, x1, -952, -950, g(560, -945) - 1, lower - 1.4, .concrete, tint: CityTint.wall(6))
        /// A span of deck from `z0` to `z1` (north to south) at `top`, on the ground at its north end (`groundNorth`) or
        /// its south (`groundSouth`) rather than on columns; the barrier across its south end if it is the deck's last.
        func deck(_ z0: Float, _ z1: Float, _ top: Float, storey: Int, groundNorth: Bool = false, groundSouth: Bool = false) {
            let side: UInt8 = (groundNorth ? 1 : 0) | (groundSouth ? 2 : 0)
            b.structure.current = b.structure.add(PartInfo(building: si, kind: .deck, storey: UInt8(storey), side: side))
            b.box(x0, x1, z0, z1, top - 1.4, top, .concrete, tint: CityTint.lightConcrete)
            b.box(x0 + 2, x1 - 2, z0, z1, top, top + 0.03, .asphalt, tint: CityTint.asphalt, flags: CityBox.noBottom)
            b.box(x0, x0 + 0.4, z0, z1, top, top + 1.1, .concrete, tint: 7)
            b.box(x1 - 0.4, x1, z0, z1, top, top + 1.1, .concrete, tint: 7)
            b.box(559.7, 560.3, z0, z1, top, top + 0.9, .concrete, tint: 7, flags: CityBox.solid | CityBox.small)
            if z1 >= south { b.box(x0, x1, south - 0.6, south, top, top + 1.1, .concrete, tint: 7) }
        }
        // The spans: from the south end to the second row, then row to row, the last to the embankment. (Each under 64 m,
        // so that each lies in the chunks it passes over.)
        let lowerRows = rows.filter { $0 > -948 }
        var ends = [south] + lowerRows.dropFirst() + [-950]
        for k in 0..<(ends.count - 1) { deck(ends[k + 1], ends[k], lower, storey: 0, groundNorth: k == ends.count - 2) }
        ends = [south] + rows.dropFirst() + [-1150]
        for k in 0..<(ends.count - 1) {
            let n = ends[k + 1], sz = ends[k]
            deck(n, sz, upper, storey: 1, groundNorth: k == ends.count - 2 || !underUpper(n), groundSouth: sz < south && !underUpper(sz))
        }
        // Columns: one under each side of each deck, each its own part, with the upper deck's going past the lower one
        // outside it, a bracket on top under the deck's edge.
        func column(_ storey: Int, _ boxes: () -> Void) {
            b.structure.current = b.structure.add(PartInfo(building: si, kind: .column, storey: UInt8(storey), side: 255))
            boxes()
        }
        for cz in rows {
            let gnd = g(560, cz)
            if cz > -948 {
                column(0) { b.box(x0 + 3, x0 + 5, cz - 1, cz + 1, gnd - 0.5, lower - 1.4, .concrete, tint: CityTint.wall(6)) }
                column(0) { b.box(x1 - 5, x1 - 3, cz - 1, cz + 1, gnd - 0.5, lower - 1.4, .concrete, tint: CityTint.wall(6)) }
                column(1) {
                    b.box(x0 - 2.4, x0 - 0.4, cz - 1, cz + 1, gnd - 0.5, upper - 1.4, .concrete, tint: CityTint.wall(6))
                    b.box(x0 - 2.4, x0, cz - 1, cz + 1, upper - 2.6, upper - 1.4, .concrete, tint: CityTint.wall(6))
                }
                column(1) {
                    b.box(x1 + 0.4, x1 + 2.4, cz - 1, cz + 1, gnd - 0.5, upper - 1.4, .concrete, tint: CityTint.wall(6))
                    b.box(x1, x1 + 2.4, cz - 1, cz + 1, upper - 2.6, upper - 1.4, .concrete, tint: CityTint.wall(6))
                }
            } else if underUpper(cz) {
                column(1) { b.box(x0 + 4, x0 + 6, cz - 1, cz + 1, gnd - 0.5, upper - 1.4, .concrete, tint: CityTint.wall(6)) }
                column(1) { b.box(x1 - 6, x1 - 4, cz - 1, cz + 1, gnd - 0.5, upper - 1.4, .concrete, tint: CityTint.wall(6)) }
            }
        }
        b.structure.current = 0
        b.structure.endBuilding(roofTop: upper + 1.1)
        city.paint(x0 - 2, x1 + 2, -1350, -950, .asphalt)
        city.shadeRect(x0 - 3, x1 + 3, -1150, south, to: 0.3, feather: 6)
        b.take(515, 605, -1400, south, 1)
        city.paint(515, 605, -1400, south, .asphalt)
        // Cars left on the decks: cover up there.
        var cars = SplitMix(35)
        for _ in 0..<26 {
            let top = cars.chance(0.5) ? lower : upper
            let zz = cars.range(-900, 60)
            let xx = cars.range(x0 + 3, x1 - 3)
            b.prop("covered_car", xx, zz, y: top, yaw: cars.chance(0.5) ? 0 : .pi, solidSize: float3(1.79, 1.5, 4.38))
        }
        for k in 0..<10 {
            let zz = -60 - Float(k) * 85
            b.addLoot(float3(x0 + 6 + Float(k % 3) * 9, lower + 0.05, zz), tier: 1)
            b.addLoot(float3(x1 - 6 - Float(k % 3) * 9, upper + 0.05, zz - 30), tier: 2)
        }
    }

    // MARK: downtown

    struct Block {
        var x0: Float, x1: Float, z0: Float, z1: Float
        var w: Float { x1 - x0 }
        var d: Float { z1 - z0 }
    }

    func downtownBlocks() -> [Block] {
        var out: [Block] = []
        let xs = AustinGenerator.gridX + [(527.5, 25)]
        let zs = Array(AustinGenerator.gridZ.prefix(11))
        for i in 0..<(xs.count - 1) {
            for j in 0..<(zs.count - 1) {
                let x0 = xs[i].0 + xs[i].1 * 0.5 + 3, x1 = xs[i + 1].0 - xs[i + 1].1 * 0.5 - 3
                let z1 = zs[j].0 - zs[j].1 * 0.5 - 3, z0 = zs[j + 1].0 + zs[j + 1].1 * 0.5 + 3
                out.append(Block(x0: x0, x1: x1, z0: z0, z1: z1))
            }
        }
        return out
    }

    func downtown() {
        var r = SplitMix(101)
        // The skyline: towers with their own shapes, south-central near the river.
        let landmarks: [(Float, Float, Float, Float, Float, Facade, CityMat, UInt8, UInt8, CityBuilder.Crown)] = [
            (-228, -198, 68, 98, 205, .condo, .linen, 16, 0, .jenga),             // the stacked tower
            (110, 134, 70, 100, 208, .condo, .steel, 21, 3, .crownRing),          // the slender tallest
            (30, 62, -104, -72, 150, .curtain, .steel, 6, 0, .pyramid),           // the pointed crown
            (-150, -110, 150, 178, 140, .curtain, .steel, 7, 5, .slanted(.west)),   // the sail
            (-312, -284, -20, 8, 165, .condo, .linen, 17, 1, .slanted(.south)),   // the slanted condo
            (196, 228, -30, 2, 130, .ribbon, .dressed, 18, 2, .stepped),          // the stepped one
            (-60, -32, 68, 96, 145, .curtain, .steel, 6, 6, .spire),             // the spire
            (110, 140, 145, 185, 120, .curtain, .steel, 6, 4, .flat),            // waterfront towers
            (30, 60, 140, 190, 112, .condo, .linen, 16, 0, .flat),
            (-60, -25, -100, -66, 118, .ribbon, .dressed, 19, 7, .stepped),
            (195, 235, 60, 100, 98, .curtain, .steel, 7, 1, .flat),
            (-140, -100, 60, 100, 128, .condo, .steel, 6, 3, .flat),
        ]
        var landmarkRoofs: [float3] = []
        for l in landmarks {
            let roof = b.tower(l.0, l.1, l.2, l.3, height: l.4, facade: l.5, mat: l.6, tint: l.7, glass: l.8, crown: l.9, roofLoot: 4)
            landmarkRoofs.append(float3((l.0 + l.1) * 0.5, roof, (l.2 + l.3) * 0.5))
        }
        towerRoofs = landmarkRoofs

        for blk in downtownBlocks() {
            let cx = (blk.x0 + blk.x1) * 0.5, cz = (blk.z0 + blk.z1) * 0.5
            // Leave the Capitol's grounds, Rainey Street and Republic Square to their own builders.
            if cz < -560 && abs(cx) < 160 { continue }
            if cx > 345 && cz > 110 { continue }
            if abs(cx - (-212)) < 40 && abs(cz - (-2)) < 40 { continue }
            // How close to the core: tall near the river and Congress, lower north toward the Capitol.
            let core = Swift.max(0, 1 - length(float2(cx * 0.8, cz - 60)) / 520)
            let sixth = abs(cz - (-172)) < 40 || abs(cz - (-258)) < 40
            if sixth && cx > 0 && cx < 430 {
                sixthStreetBlock(blk, r: &r)
                continue
            }
            // Fill in quarters.
            let midX = (blk.x0 + blk.x1) * 0.5, midZ = (blk.z0 + blk.z1) * 0.5
            let quarters = [(blk.x0, midX - 1.5, blk.z0, midZ - 1.5), (midX + 1.5, blk.x1, blk.z0, midZ - 1.5),
                            (blk.x0, midX - 1.5, midZ + 1.5, blk.z1), (midX + 1.5, blk.x1, midZ + 1.5, blk.z1)]
            let whole = r.chance(0.25 * core)
            if whole && b.isFree(blk.x0, blk.x1, blk.z0, blk.z1) {
                let h = 50 + core * r.range(30, 90)
                let styles: [Facade] = [.curtain, .ribbon, .condo, .office]
                b.tower(blk.x0 + 4, blk.x1 - 4, blk.z0 + 4, blk.z1 - 4, height: h, facade: styles[r.int(4)], mat: r.chance(0.5) ? .steel : .dressed,
                        tint: CityTint.wall(r.int(12)), glass: UInt8(r.int(8)), crown: r.chance(0.3) ? .stepped : .flat, roofLoot: 3)
                continue
            }
            for q in quarters {
                guard b.isFree(q.0, q.1, q.2, q.3) else { continue }
                let roll = r.float()
                if roll < 0.12 {
                    // A plaza or surface parking: open ground with a little cover.
                    city.paint(q.0, q.1, q.2, q.3, r.chance(0.5) ? .plaza : .parking)
                    for _ in 0..<3 {
                        let x = r.range(q.0 + 3, q.1 - 3), z = r.range(q.2 + 3, q.3 - 3)
                        b.prop("covered_car", x, z, yaw: r.chance(0.5) ? 0 : .pi / 2, solidSize: float3(1.79, 1.5, 4.38))
                    }
                    b.addLoot(float3((q.0 + q.1) * 0.5, g((q.0 + q.1) * 0.5, (q.2 + q.3) * 0.5) + 0.05, (q.2 + q.3) * 0.5), tier: 1)
                    b.take(q.0, q.1, q.2, q.3, 4)
                } else if roll < 0.12 + 0.5 * core {
                    let h = 30 + core * r.range(20, 80) + r.range(0, 20)
                    let styles: [Facade] = [.curtain, .ribbon, .condo, .office, .apartment]
                    b.tower(q.0 + 1.5, q.1 - 1.5, q.2 + 1.5, q.3 - 1.5, height: h, facade: styles[r.int(5)], mat: r.chance(0.5) ? .steel : .linen,
                            tint: CityTint.wall(r.int(12)), glass: UInt8(r.int(8)), crown: r.chance(0.15) ? .slanted(Side.allCases[r.int(4)]) : .flat, roofLoot: 2)
                } else {
                    // A mid-rise that can be entered: offices or flats over the street.
                    let floors = 3 + r.int(4)
                    let facade: Facade = r.chance(0.5) ? .office : .apartment
                    let mats: [CityMat] = [.brick, .dressed, .plaster, .limewash, .sootbrick, .linen]
                    let mat = mats[r.int(mats.count)]
                    let doorSide: Side = q.2 < midZ ? .north : .south
                    let spec = BuildingSpec(x0: q.0 + 1, x1: q.1 - 1, z0: q.2 + 1, z1: q.3 - 1, floors: floors, facade: facade, wallMat: mat,
                                            wallTint: CityTint.wall(r.int(12)), floorMat: .floor, roof: .flat, roofMat: .cinder, roofTint: CityTint.tar,
                                            roofAccess: true, doors: [doorSide, q.0 < midX ? .west : .east], lootTier: 2, lootPerFloor: 2...4,
                                            glass: UInt8(r.int(8)))
                    if b.building(spec) == nil {
                        city.paint(q.0, q.1, q.2, q.3, .plaza)
                    }
                }
            }
        }
        // Republic Square: a shady park in the grid.
        let rs = (x0: Float(-243), x1: Float(-181), z0: Float(-33), z1: Float(29))
        city.paint(rs.x0, rs.x1, rs.z0, rs.z1, .grass)
        city.paintLine([float2(rs.x0, rs.z0), float2(rs.x1, rs.z1)], width: 3, .plaza)
        city.paintLine([float2(rs.x0, rs.z1), float2(rs.x1, rs.z0)], width: 3, .plaza)
        b.take(rs.x0, rs.x1, rs.z0, rs.z1, 4)
        for k in 0..<9 {
            let a = Float(k) / 9 * 2 * .pi
            b.tree(-212 + cos(a) * 22, -2 + sin(a) * 22, kind: 0, scale: r.range(0.75, 0.95))
        }
        // Trees along Congress.
        var z: Float = 190
        while z > -620 {
            for x in [Float(-17.5), 17.5] where b.occupancy(x, z) <= 1 && city.groundType(x, z) == .sidewalk {
                b.tree(x, z, kind: 3, scale: r.range(0.9, 1.15))
            }
            z -= 14
        }
    }
    var towerRoofs: [float3] = []

    func sixthStreetBlock(_ blk: Block, r: inout SplitMix) {
        // Narrow old shopfronts along Sixth: two and three storeys of brick and limestone, open to the street.
        let facingNorth = blk.z1 < -215   // the block north of Sixth faces south onto it
        var x = blk.x0
        while x < blk.x1 - 12 {
            let w = Swift.min(r.range(18, 24), blk.x1 - x)
            let depth = r.range(18, 26)
            let z0 = facingNorth ? blk.z1 - depth : blk.z0
            let z1 = facingNorth ? blk.z1 : blk.z0 + depth
            let mats: [CityMat] = [.brick, .sootbrick, .ashlar, .plaster, .limewash]
            let spec = BuildingSpec(x0: x + 0.5, x1: x + w - 0.5, z0: z0, z1: z1, floors: 2 + r.int(2), facade: .shop, wallMat: mats[r.int(mats.count)],
                                    wallTint: CityTint.wall(r.int(12)), floorMat: .wood, roof: .flat, roofAccess: true,
                                    doors: [facingNorth ? .south : .north], lootTier: 2, lootPerFloor: 2...3, glass: UInt8(r.int(8)))
            b.building(spec)
            x += w
        }
        // The rest of the block: parking behind the bars.
        let rest = facingNorth ? (blk.z0, blk.z1 - 27) : (blk.z0 + 27, blk.z1)
        if rest.1 - rest.0 > 10 {
            city.paint(blk.x0, blk.x1, rest.0, rest.1, .parking)
            for _ in 0..<4 {
                b.prop("covered_car", r.range(blk.x0 + 3, blk.x1 - 3), r.range(rest.0 + 3, rest.1 - 3), yaw: r.chance(0.5) ? 0 : .pi / 2,
                       solidSize: float3(1.79, 1.5, 4.38))
            }
        }
    }

    // MARK: the Capitol

    func capitol() {
        let gx0: Float = -150, gx1: Float = 150, gz0: Float = -900, gz1: Float = -650
        city.paint(gx0, gx1, gz0, gz1, .grass)
        b.take(gx0, gx1, gz0, gz1, 4)
        // The walk up from Congress, and round the building.
        city.paint(-7, 7, -770, -650, .plaza)
        city.paint(-80, 80, -828, -752, .plaza)
        // The main block, in pink granite, with a wing behind.
        let base = b.building(BuildingSpec(x0: -60, x1: 60, z0: -810, z1: -770, floors: 3, facade: .stone, wallMat: .dressed, wallTint: CityTint.granite,
                                           floorMat: .flagstone, roof: .flat, roofMat: .roof, roofTint: CityTint.granite, roofAccess: true,
                                           doors: [.south, .north, .east, .west], lootTier: 3, lootPerFloor: 3...5)) ?? g(0, -790)
        b.building(BuildingSpec(x0: -22, x1: 22, z0: -846, z1: -811, floors: 2, facade: .stone, wallMat: .dressed, wallTint: CityTint.granite,
                                floorMat: .flagstone, roof: .flat, roofMat: .roof, roofTint: CityTint.granite, roofAccess: false,
                                doors: [.north, .east, .west], lootTier: 2, lootPerFloor: 2...4))
        // The dome: a drum of columns, the dome, the lantern, the statue on top.
        let roof = base + 3 * Facade.stone.style.fh
        let cx: Float = 0, cz: Float = -790
        let r: Float = 14
        b.box(cx - r - 2, cx + r + 2, cz - r - 2, cz + r + 2, roof, roof + 3, .dressed, tint: CityTint.granite, flags: CityBox.noBottom, shape: .cylinder)
        b.box(cx - r, cx + r, cz - r, cz + r, roof + 3, roof + 24, .dressed, tint: CityTint.granite, flags: CityBox.noBottom, shape: .cylinder)
        for k in 0..<16 {
            let a = Float(k) / 16 * 2 * .pi
            let px = cx + cos(a) * (r + 1.2), pz = cz + sin(a) * (r + 1.2)
            b.box(px - 0.6, px + 0.6, pz - 0.6, pz + 0.6, roof + 3, roof + 21, .white, tint: CityTint.limestone, flags: CityBox.small, shape: .cylinder)
        }
        b.box(cx - r - 1.8, cx + r + 1.8, cz - r - 1.8, cz + r + 1.8, roof + 21, roof + 24, .dressed, tint: CityTint.granite, flags: CityBox.noBottom, shape: .cylinder)
        b.box(cx - r, cx + r, cz - r, cz + r, roof + 24, roof + 42, .dressed, tint: CityTint.granite, flags: CityBox.noBottom, shape: .dome)
        b.box(cx - 3, cx + 3, cz - 3, cz + 3, roof + 40, roof + 49, .white, tint: CityTint.limestone, flags: CityBox.noBottom, shape: .cylinder)
        b.box(cx - 3.4, cx + 3.4, cz - 3.4, cz + 3.4, roof + 49, roof + 53, .dressed, tint: CityTint.granite, flags: CityBox.noBottom, shape: .dome)
        b.box(cx - 0.7, cx + 0.7, cz - 0.7, cz + 0.7, roof + 52.5, roof + 57, .iron, tint: 6, flags: CityBox.small, shape: .cone)
        // Its collision: the drum and the dome as stacked prisms.
        func ring(_ radius: Float, _ y0: Float, _ y1: Float) {
            let pts = (0..<16).map { k -> float2 in
                let a = Float(k) / 16 * 2 * .pi
                return float2(cx + cos(a) * radius, cz + sin(a) * radius)
            }
            landmarkPrisms.append(Prism(points: pts, y0: y0, y1: y1))
        }
        ring(r + 2, roof, roof + 3)
        ring(r, roof + 3, roof + 24)
        for k in 0..<5 {
            let t0 = Float(k) / 5, t1 = Float(k + 1) / 5
            ring(r * (1 - t0 * t0).squareRoot(), roof + 24 + 18 * t0, roof + 24 + 18 * t1)
        }
        capitolDrumTop = float3(cx, roof + 3, cz + r + 2)
        // Live oaks on the grounds, and loot among them.
        var rr = SplitMix(77)
        for _ in 0..<70 {
            let x = rr.range(gx0 + 6, gx1 - 6), z = rr.range(gz0 + 6, gz1 - 6)
            if abs(x) < 95 && z > -870 && z < -740 { continue }
            if abs(x) < 12 { continue }
            b.tree(x, z, kind: 0, scale: rr.range(0.8, 1.1))
        }
        for k in 0..<8 {
            let a = Float(k) / 8 * 2 * .pi
            let p = float2(cos(a) * 110, -790 + sin(a) * 95)
            b.addLoot(float3(p.x, g(p.x, p.y) + 0.05, p.y), tier: 1)
        }
        pois.append(PointOfInterest(name: "Capitol", center: float3(0, base, -790), radius: 160, tier: 2))
    }
    var capitolDrumTop = float3.zero

    // MARK: the university

    func campus() {
        var r = SplitMix(202)
        let ga = g(0, -1200)
        // The Main Building, and the Tower rising behind it.
        let mainBase = b.building(BuildingSpec(x0: -46, x1: 46, z0: -1215, z1: -1185, floors: 4, facade: .stone, wallMat: .dressed, wallTint: CityTint.limestone,
                                               floorMat: .flagstone, roof: .gable, roofMat: .roof, roofTint: 0, roofAccess: false,
                                               doors: [.south, .north], lootTier: 3, lootPerFloor: 3...5)) ?? ga
        let tx0: Float = -7.5, tx1: Float = 7.5, tz0: Float = -1231, tz1: Float = -1216
        let tb = mainBase - 0.25
        b.box(tx0, tx1, tz0, tz1, tb - 1, tb + 80, .dressed, tint: CityTint.limestone, flags: CityBox.solid | CityBox.noBottom, facade: Facade.stone.rawValue)
        // The observation deck: a floor with a balustrade and corner piers holding up the clock stage.
        let deck = tb + 80
        b.box(tx0 - 1.2, tx1 + 1.2, tz0 - 1.2, tz1 + 1.2, deck - 0.6, deck, .dressed, tint: CityTint.limestone)
        for (px, pz) in [(tx0 - 1.2, tz0 - 1.2), (tx1 - 0.3, tz0 - 1.2), (tx0 - 1.2, tz1 - 0.3), (tx1 - 0.3, tz1 - 0.3)] as [(Float, Float)] {
            b.box(px, px + 1.5, pz, pz + 1.5, deck, deck + 6, .dressed, tint: CityTint.limestone)
        }
        b.box(tx0 - 1.2, tx1 + 1.2, tz0 - 1.2, tz0 - 0.9, deck, deck + 1.1, .dressed, tint: CityTint.limestone)
        b.box(tx0 - 1.2, tx1 + 1.2, tz1 + 0.9, tz1 + 1.2, deck, deck + 1.1, .dressed, tint: CityTint.limestone)
        b.box(tx0 - 1.2, tx0 - 0.9, tz0 - 0.9, tz1 + 0.9, deck, deck + 1.1, .dressed, tint: CityTint.limestone)
        b.box(tx1 + 0.9, tx1 + 1.2, tz0 - 0.9, tz1 + 0.9, deck, deck + 1.1, .dressed, tint: CityTint.limestone)
        // The core of the tower carries on up through the deck.
        b.box(tx0 + 2.5, tx1 - 2.5, tz0 + 2.5, tz1 - 2.5, deck, deck + 6, .dressed, tint: CityTint.limestone)
        b.box(tx0 - 0.5, tx1 + 0.5, tz0 - 0.5, tz1 + 0.5, deck + 6, deck + 14, .dressed, tint: CityTint.limestone)
        // Clock faces on each side.
        let cy = deck + 10
        b.box(-2.6, 2.6, tz0 - 0.62, tz0 - 0.5, cy - 2.6, cy + 2.6, .white, tint: CityTint.lightConcrete, flags: CityBox.small)
        b.box(-2.6, 2.6, tz1 + 0.5, tz1 + 0.62, cy - 2.6, cy + 2.6, .white, tint: CityTint.lightConcrete, flags: CityBox.small)
        b.box(tx0 - 0.62, tx0 - 0.5, -1223.5 - 2.6, -1223.5 + 2.6, cy - 2.6, cy + 2.6, .white, tint: CityTint.lightConcrete, flags: CityBox.small)
        b.box(tx1 + 0.5, tx1 + 0.62, -1223.5 - 2.6, -1223.5 + 2.6, cy - 2.6, cy + 2.6, .white, tint: CityTint.lightConcrete, flags: CityBox.small)
        b.box(-0.1, 0.1, tz1 + 0.62, tz1 + 0.7, cy - 0.2, cy + 2.0, .iron, tint: 6, flags: CityBox.small)
        b.box(-0.1, 1.6, tz1 + 0.62, tz1 + 0.7, cy - 0.1, cy + 0.1, .iron, tint: 6, flags: CityBox.small)
        // The temple on top, and its cupola.
        b.box(tx0 + 0.5, tx1 - 0.5, tz0 + 0.5, tz1 - 0.5, deck + 14, deck + 18, .dressed, tint: CityTint.limestone)
        b.box(tx0 + 2, tx1 - 2, tz0 + 2, tz1 - 2, deck + 18, deck + 24, .dressed, tint: CityTint.limestone, flags: CityBox.noBottom, shape: .cylinder)
        b.box(tx0 + 2.5, tx1 - 2.5, tz0 + 2.5, tz1 - 2.5, deck + 24, deck + 30, .metal, tint: CityTint.burntOrange, flags: CityBox.noBottom, shape: .pyramid)
        utDeck = float3(0, deck, tz1 + 0.2)
        for k in 0..<4 {
            let p = [float3(tx0 - 0.3, deck + 0.05, -1223.5), float3(tx1 + 0.3, deck + 0.05, -1223.5), float3(0, deck + 0.05, tz0 - 0.3), float3(0, deck + 0.05, tz1 + 0.3)][k]
            b.addLoot(p, tier: 3)
        }
        b.take(tx0 - 2, tx1 + 2, tz0 - 2, tz1 + 2, 2)

        // The South Mall: a lawn down from the Main Building, with buildings either side and a fountain at the foot.
        city.paint(-40, 40, -1180, -1050, .grass)
        city.paint(-4, 4, -1185, -1045, .plaza)
        b.take(-42, 42, -1182, -1045, 4)
        b.box(-9, 9, -1046, -1032, g(0, -1040) - 0.5, g(0, -1040) + 0.7, .dressed, tint: CityTint.limestone, shape: .cylinder)
        for side: Float in [-1, 1] {
            for k in 0..<2 {
                let z0 = -1170 + Float(k) * 62
                b.building(BuildingSpec(x0: side < 0 ? -105 : 55, x1: side < 0 ? -55 : 105, z0: z0, z1: z0 + 40, floors: 3, facade: .stone, wallMat: .dressed,
                                        wallTint: CityTint.limestone, floorMat: .floor, roof: .gable, roofMat: .roof, roofTint: 0, roofAccess: false,
                                        doors: [side < 0 ? .east : .west, .south], lootTier: 2, lootPerFloor: 2...3))
            }
            for k in 0..<6 {
                b.tree(side * 34, -1170 + Float(k) * 22, kind: 0, scale: r.range(0.75, 0.9))
            }
        }
        // The stadium: stands rising round a field, open at the north end.
        stadium()
        // The rest of the campus: limestone halls under red tile roofs in a loose grid.
        var z: Float = plan.campusNorth
        while z < -1040 {
            var x: Float = -230
            while x < 230 {
                let w = r.range(34, 52), d = r.range(22, 30)
                let x0 = x + r.range(2, 8), z0 = z + r.range(2, 8)
                if b.isFree(x0 - 2, x0 + w + 2, z0 - 2, z0 + d + 2) && city.groundType(x0, z0) != .asphalt {
                    b.building(BuildingSpec(x0: x0, x1: x0 + w, z0: z0, z1: z0 + d, floors: 2 + r.int(3), facade: .stone, wallMat: r.chance(0.6) ? .dressed : .brick,
                                            wallTint: r.chance(0.6) ? CityTint.limestone : CityTint.wall(r.int(12)), floorMat: .floor, roof: .gable, roofMat: .roof,
                                            roofTint: 0, roofAccess: false, doors: [.south, .north], lootTier: 2, lootPerFloor: 1...3))
                }
                x += w + r.range(14, 26)
            }
            z += r.range(48, 64)
        }
        // Shops along the Drag, facing the campus across Guadalupe.
        var dz: Float = -1040
        while dz > plan.dragNorth {
            let len = r.range(20, 30)
            b.building(BuildingSpec(x0: -300, x1: -269, z0: dz - len, z1: dz - 0.5, floors: 2, facade: .shop, wallMat: r.chance(0.5) ? .brick : .plaster,
                                    wallTint: CityTint.wall(r.int(12)), floorMat: .wood, roof: .flat, roofAccess: true, doors: [.east], lootTier: 1, lootPerFloor: 1...3,
                                    glass: UInt8(r.int(8))))
            dz -= len
        }
        // Trees round the campus.
        for _ in 0..<160 {
            let x = r.range(-240, 240), zz = r.range(plan.dragNorth, -1030)
            if b.occupancy(x, zz) == 0 && city.groundType(x, zz) == .grass { b.tree(x, zz, kind: 0, scale: r.range(0.7, 1.0)) }
        }
        pois.append(PointOfInterest(name: "UT Tower", center: float3(0, ga, -1200), radius: 260, tier: 2))
    }
    var utDeck = float3.zero

    func stadium() {
        let fx0: Float = 295, fx1: Float = 345, fz0: Float = -1235, fz1: Float = -1125
        let gy = g(320, -1180)
        city.paint(fx0 - 6, fx1 + 6, fz0 - 6, fz1 + 6, .track)
        city.paint(fx0, fx1, fz0, fz1, .turf)
        city.paint(fx0, fx1, fz0, fz0 + 10, .track)
        city.paint(fx0, fx1, fz1 - 10, fz1, .track)
        // Yard lines.
        var z = fz0 + 10
        while z <= fz1 - 10 + 0.1 {
            b.box(fx0, fx1, z - 0.15, z + 0.15, gy - 0.1, gy + 0.03, .white, tint: CityTint.lightConcrete, flags: CityBox.small | CityBox.noBottom)
            z += 9
        }
        let rows = 26
        for k in 0..<rows {
            let inset = 8 + Float(k) * 0.9
            let top = gy + 1.2 + Float(k) * 0.55
            let x0 = fx0 - inset, x1 = fx1 + inset, z0 = fz0 - inset
            let tint = k % 9 == 8 ? CityTint.burntOrange : CityTint.lightConcrete
            b.box(x0, x0 + 0.9, z0, fz1 + 4, gy - 1, top, .concrete, tint: tint)
            b.box(x1 - 0.9, x1, z0, fz1 + 4, gy - 1, top, .concrete, tint: tint)
            b.box(x0 + 0.9, x1 - 0.9, z0, z0 + 0.9, gy - 1, top, .concrete, tint: tint)
        }
        // The press box over the west stand.
        let outer = 8 + Float(rows) * 0.9
        b.box(fx0 - outer - 6, fx0 - outer, fz0 - 20, fz1 - 10, gy - 1, gy + 26, .dressed, tint: CityTint.limestone, facade: Facade.ribbon.rawValue | (4 << 4))
        b.take(fx0 - outer - 8, fx1 + outer + 2, fz0 - outer - 2, fz1 + 8, 2)
        for k in 0..<6 {
            b.addLoot(float3(fx0 + 8 + Float(k % 3) * 17, gy + 0.05, fz0 + 20 + Float(k / 3) * 60), tier: 1)
        }
        b.addLoot(float3(fx0 - outer + 4, gy + 1.2 + Float(rows - 1) * 0.55 + 0.05, -1180), tier: 2)
        pois.append(PointOfInterest(name: "Stadium", center: float3(320, gy, -1180), radius: 120, tier: 1))
    }

    // MARK: Rainey Street

    func rainey() {
        var r = SplitMix(303)
        // Old bungalows, now bars, either side of Rainey Street, with new towers at its north end.
        road([float2(400, 120), float2(400, 300)], width: 10, walk: 2)
        city.paintLine([float2(400, 120), float2(400, 300)], width: 14, .sidewalk)
        city.paintLine([float2(400, 120), float2(400, 300)], width: 10, .asphalt)
        b.take(393, 407, 120, 300, 1)
        b.tower(355, 385, 132, 160, height: 132, facade: .condo, mat: .linen, tint: 16, glass: 5, crown: .flat, roofLoot: 2)
        b.tower(415, 445, 132, 158, height: 115, facade: .condo, mat: .steel, tint: 21, glass: 0, crown: .slanted(.east), roofLoot: 0)
        raineyRoof = float3(370, g(370, 146) + 132, 146)
        var z: Float = 166
        while z < 285 {
            let w = r.range(13, 17)
            for (x0, x1, door) in [(Float(372), Float(390), Side.east), (Float(410), Float(428), Side.west)] {
                guard b.isFree(x0, x1, z, z + w - 2) && g((x0 + x1) / 2, z) > city.waterLevel + 3 else { continue }
                let sidings: [CityMat] = [.wood, .plaster, .limewash, .brick]
                b.building(BuildingSpec(x0: x0, x1: x1, z0: z, z1: z + w - 2, floors: 1, facade: .house, wallMat: sidings[r.int(4)],
                                        wallTint: CityTint.siding(r.int(12)), floorMat: .wood, roof: .gable, roofMat: r.chance(0.5) ? .metal : .roof,
                                        roofTint: r.chance(0.5) ? 6 : 0, roofAccess: false, doors: [door, .north], lootTier: 2, lootPerFloor: 2...3, furnish: true))
                // A patio out back with string-light posts and picnic tables.
                let px = door == .east ? x0 - 8 : x1 + 8
                if b.isFree(px - 4, px + 4, z, z + w - 2) {
                    city.paint(px - 4, px + 4, z, z + w - 2, .flagstone)
                    b.box(px - 1.2, px + 1.2, z + 3, z + 4, g(px, z) , g(px, z) + 0.75, .wood, flags: CityBox.solid | CityBox.small)
                    b.tree(px, z + w * 0.6, kind: 0, scale: r.range(0.6, 0.8))
                }
            }
            z += w
        }
        pois.append(PointOfInterest(name: "Rainey Street", center: float3(400, g(400, 210), 210), radius: 120, tier: 1))
    }
    var raineyRoof = float3.zero

    // MARK: South Congress

    func southCongress() {
        var r = SplitMix(404)
        // A strip of low shops either side of the avenue as it climbs south from the river.
        for side: Float in [-1, 1] {
            var z: Float = 520
            while z < plan.socoEnd {
                let len = r.range(16, 28)
                let x0 = side < 0 ? -48 + r.range(0, 4) : 23, x1 = side < 0 ? -23 : 48 - r.range(0, 4)
                if b.isFree(x0, x1, z, z + len) {
                    let mats: [CityMat] = [.brick, .plaster, .limewash, .wood, .ashlar, .sootbrick]
                    let floors = r.chance(0.7) ? 1 : 2
                    b.building(BuildingSpec(x0: x0, x1: x1, z0: z, z1: z + len, floors: floors, facade: .shop, wallMat: mats[r.int(mats.count)],
                                            wallTint: CityTint.wall(r.int(12)), floorMat: .wood, roof: .flat, roofAccess: true,
                                            doors: [side < 0 ? .east : .west, .south], lootTier: 1, lootPerFloor: 1...3, glass: UInt8(r.int(8))))
                } else if b.isFree(x0, x1, z + 2, z + len - 2) {
                    city.paint(x0, x1, z, z + len, .parking)
                }
                z += len + r.range(0, 6)
            }
        }
        // Behind them, parking and food-truck lots.
        for _ in 0..<(plan.kind == .full ? 40 : 14) {
            let x = r.chance(0.5) ? r.range(-75, -52) : r.range(52, 75), z = r.range(520, plan.socoEnd)
            if b.occupancy(x, z) == 0 {
                b.prop("covered_car", x, z, yaw: r.chance(0.5) ? 0 : .pi / 2, solidSize: float3(1.79, 1.5, 4.38))
            }
        }
        let soco: Float = plan.kind == .full ? 1150 : 660
        pois.append(PointOfInterest(name: "South Congress", center: float3(0, g(0, soco), soco), radius: plan.kind == .full ? 420 : 200, tier: 1))
    }

    // MARK: parks

    func parks() {
        var r = SplitMix(505)
        // Auditorium Shores: open lawn on the south bank, a stage at its west end.
        city.paint(-400, -40, 420, 455, .grass, unless: { $0 == .mud || $0 == .sand })
        b.take(-400, -40, 415, 456, 4)
        let sy = g(-360, 440)
        b.box(-372, -350, 430, 450, sy - 0.5, sy + 1.4, .concrete, tint: CityTint.lightConcrete)
        b.box(-372, -350, 449, 450, sy + 1.4, sy + 8, .steel, tint: 6, flags: CityBox.solid | CityBox.small)
        b.box(-373, -349, 429, 451, sy + 8, sy + 8.6, .steel, tint: 6, flags: CityBox.solid)
        pois.append(PointOfInterest(name: "Auditorium Shores", center: float3(-220, g(-220, 440), 440), radius: 150, tier: 0))
        for _ in 0..<30 {
            let x = r.range(-390, -50), z = r.range(415, 455)
            if g(x, z) > city.waterLevel + 2 { b.tree(x, z, kind: 0, scale: r.range(0.7, 1.0)) }
        }
        // Zilker Park: the great lawn, ringed with trees, Barton Springs at its south-west corner.
        let zk = plan.zilker, open = plan.zilkerOpen
        city.paint(zk.x0, zk.x1, zk.z0, zk.z1, .grass, unless: { $0 == .gravel || $0 == .rock || $0 == .sidewalk || $0 == .asphalt })
        b.take(zk.x0, zk.x1, zk.z0, zk.z1, 4)
        for _ in 0..<plan.zilkerTrees {
            let x = r.range(zk.x0, zk.x1), z = r.range(zk.z0, zk.z1)
            // The middle of the lawn stays open.
            if AustinLand.rect(x, z, open.x0, open.x1, open.z0, open.z1, 1) > 0.5 { continue }
            // (On Austin Compact, not in Barton Springs: the park's claim on the ground covers the pool's.)
            if plan.kind == .compact && x > AustinLand.pool.x0 - 4 && x < AustinLand.pool.x1 + 4 && z > AustinLand.pool.z0 - 4 && z < AustinLand.pool.z1 + 4 { continue }
            if b.occ[Int(z + city.half) * b.occSize + Int(x + city.half)] == 3 { continue }
            if g(x, z) < city.waterLevel + 2 { continue }
            b.tree(x, z, kind: r.chance(0.8) ? 0 : 3, scale: r.range(0.7, 1.05))
        }
        // The bathhouse beside the pool.
        let p = AustinLand.pool
        b.building(BuildingSpec(x0: p.x0 + 20, x1: p.x0 + 70, z0: p.z1 + 8, z1: p.z1 + 22, floors: 1, facade: .house, wallMat: .ashlar, wallTint: CityTint.limestone,
                                floorMat: .flagstone, roof: .flat, roofAccess: true, doors: [.north, .south], lootTier: 2, lootPerFloor: 3...4))
        for k in 0..<6 {
            b.addLoot(float3(p.x0 + 10 + Float(k) * 22, g(p.x0 + 10 + Float(k) * 22, p.z0 - 4) + 0.05, p.z0 - 4), tier: 1)
        }
        for p in plan.parkPOIs { pois.append(PointOfInterest(name: p.name, center: float3(p.at.x, g(p.at.x, p.at.y), p.at.y), radius: p.radius, tier: p.tier)) }
        // A path along both banks of the lake.
        var north: [float2] = [], south: [float2] = []
        for x in stride(from: plan.bankPaths.0, through: plan.bankPaths.1, by: 20) {
            var zc: Float = 0, best = Float.greatestFiniteMagnitude
            for z in stride(from: Float(-200), through: 700, by: 4) {
                let d = AustinLand.distance(float2(x, z), AustinLand.river).d
                if d < best { best = d; zc = z }
            }
            let w = AustinLand.riverHalfWidth(zc)
            north.append(float2(x, zc - w - 14))
            south.append(float2(x, zc + w + 14))
        }
        let wet: (Float, Float) -> Bool = { x, z in self.g(x, z) < self.city.waterLevel + 0.8 }
        city.paintLine(north, width: 3, .dirt, unless: { $0 == .asphalt || $0 == .sidewalk }, skip: wet)
        city.paintLine(south, width: 3, .dirt, unless: { $0 == .asphalt || $0 == .sidewalk }, skip: wet)
    }

    // MARK: Mueller

    func mueller() {
        var r = SplitMix(606)
        let gy: Float = 24
        // Where Austin has it, plus how far the compact map moves it; the runway's ends in Austin's own x.
        let o = plan.muellerShift, rw = plan.runway
        // The old runway and apron, kept open, with the control tower and a hangar still standing.
        city.paint(o.x + rw.0, o.x + rw.1, o.y - 1440, o.y - 1380, .runway)
        city.paint(o.x + 1250, o.x + 1500, o.y - 1380, o.y - 1250, .runway)
        b.take(o.x + rw.0, o.x + rw.1, o.y - 1445, o.y - 1245, 4)
        var x: Float = o.x + rw.0 + 20
        while x < o.x + rw.1 - 20 {
            b.box(x, x + 9, o.y - 1410.4, o.y - 1409.6, gy - 0.1, gy + 0.04, .white, tint: CityTint.lightConcrete, flags: CityBox.small | CityBox.noBottom)
            x += 24
        }
        // The hangar: one great room, its doors open to the apron.
        b.building(BuildingSpec(x0: o.x + 1290, x1: o.x + 1370, z0: o.y - 1330, z1: o.y - 1272, floors: 1, facade: .warehouse, wallMat: .steel, wallTint: CityTint.wall(6),
                                floorMat: .concrete, roof: .flat, roofMat: .metal, roofTint: 6, roofAccess: true, doors: [.north, .south, .east, .west],
                                lootTier: 3, lootPerFloor: 5...7))
        // The control tower: a stair core up to a glass cab.
        let tower = BuildingSpec(x0: o.x + 1420, x1: o.x + 1430, z0: o.y - 1330, z1: o.y - 1320, floors: 9, facade: .office, wallMat: .concrete, wallTint: CityTint.wall(4),
                                 floorMat: .concrete, roof: .flat, roofAccess: true, doors: [.north], lootTier: 2, lootPerFloor: 0...1, furnish: false)
        if let tb = b.building(tower) {
            let top = tb + 9 * Facade.office.style.fh
            b.box(o.x + 1418.5, o.x + 1431.5, o.y - 1331.5, o.y - 1318.5, top + 1.0, top + 1.3, .steel, tint: 6, flags: CityBox.solid | CityBox.small)
            muellerTower = float3(o.x + 1425, top, o.y - 1325)
            b.addLoot(float3(o.x + 1425, top + 0.05, o.y - 1322), tier: 3)
        }
        // Containers and parked aircraft tugs on the apron for cover.
        // (40 ft high cubes standing open, loot in each; none through another.)
        var placed: [AABB] = []
        for _ in 0..<plan.containers.count {
            let cx = r.range(o.x + plan.containers.x0, o.x + plan.containers.x1), cz = r.range(o.y - 1435, o.y - 1385)
            if abs(cx - (o.x + 1330)) < 60 { continue }
            let along = r.chance(0.6)
            let (hx, hz): (Float, Float) = along ? (6.3, 1.5) : (1.5, 6.3)
            let tint = CityTint.wall(r.int(12))
            let room = AABB(min: float3(cx - hx, 0, cz - hz), max: float3(cx + hx, 1, cz + hz))
            if placed.contains(where: { $0.overlaps(AABB(min: room.min - 0.6, max: room.max + 0.6)) }) { continue }
            placed.append(room)
            openContainer(cx, cz, gy: gy, alongX: along, doorsAtPlus: Int(cx * 13 + cz * 7) & 1 == 0, tint: tint, tier: 2)
        }
        // New streets of houses round the old airfield, and the lake park.
        if plan.kind == .full {
            city.paint(1550, 1700, -1240, -1150, .grass)
            b.take(1550, 1700, -1240, -1150, 4)
        }
        pois.append(PointOfInterest(name: "Mueller", center: float3(o.x + 1360, gy, o.y - 1360), radius: plan.kind == .full ? 340 : 230, tier: 2))
    }
    var muellerTower = float3.zero

    /// A 40 ft high cube container (12.19 x 2.44 x 2.9 m) standing open on the ground at `gy`, centred at (cx, cz), along x
    /// or z: its doors at one end swung right back against its sides, its floor timber, something worth having on it.
    func openContainer(_ cx: Float, _ cz: Float, gy: Float, alongX: Bool, doorsAtPlus: Bool, tint: UInt8, tier: Int) {
        let hl: Float = 6.095, hw: Float = 1.22, top: Float = 2.9, roof0 = top - 0.1, wall: Float = 0.06
        let frame: UInt8 = 6
        let s: Float = doorsAtPlus ? 1 : -1
        // (u along it, its doors at u = +hl; v across.)
        func box(_ u0: Float, _ u1: Float, _ v0: Float, _ v1: Float, _ y0: Float, _ y1: Float, _ m: CityMat, tint t: UInt8, flags: UInt8 = CityBox.solid) {
            let a = s > 0 ? u0 : -u1, c = s > 0 ? u1 : -u0
            if alongX {
                b.box(cx + a, cx + c, cz + v0, cz + v1, gy + y0, gy + y1, m, tint: t, flags: flags)
            } else {
                b.box(cx + v0, cx + v1, cz + a, cz + c, gy + y0, gy + y1, m, tint: t, flags: flags)
            }
        }
        box(-hl + 0.14, hl - 0.14, -hw + wall, hw - wall, -0.2, 0.16, .wood, tint: 0)
        box(-hl, hl, -hw, hw, -0.2, 0.14, .steel, tint: frame)
        box(-hl, hl, -hw, -hw + wall, 0.14, roof0, .wagon, tint: tint)
        box(-hl, hl, hw - wall, hw, 0.14, roof0, .wagon, tint: tint)
        box(-hl, -hl + wall, -hw + wall, hw - wall, 0.14, roof0, .wagon, tint: tint)
        box(-hl, hl, -hw, hw, roof0, top, .wagon, tint: tint)
        // The door frame at the open end, the corner posts, the ribs down its sides.
        box(hl - 0.14, hl, -hw, hw, roof0 - 0.22, roof0, .steel, tint: frame, flags: 0)
        for u in [-hl, hl - 0.14] {
            box(u, u + 0.14, -hw, -hw + 0.14, 0.14, roof0, .steel, tint: frame, flags: 0)
            box(u, u + 0.14, hw - 0.14, hw, 0.14, roof0, .steel, tint: frame, flags: 0)
        }
        var u = -hl + 0.5
        while u < hl - 0.4 {
            box(u, u + 0.06, hw, hw + 0.03, 0.14, roof0, .wagon, tint: tint, flags: 0)
            box(u, u + 0.06, -hw - 0.03, -hw, 0.14, roof0, .wagon, tint: tint, flags: 0)
            u += 0.85
        }
        // Its two door leaves swung round flat against its sides, each with its two locking bars.
        let leaf = hw - 0.02
        for (v0, v1) in [(-hw - 0.1, -hw - 0.025), (hw + 0.025, hw + 0.1)] {
            box(hl - leaf, hl, v0, v1, 0.16, roof0 - 0.05, .wagon, tint: tint)
            let out: Float = v0 < 0 ? v0 - 0.035 : v1 + 0.005
            for k: Float in [0.3, 0.8] { box(hl - k - 0.02, hl - k + 0.02, out, out + 0.03, 0.24, roof0 - 0.12, .steel, tint: frame, flags: 0) }
        }
        let at = alongX ? float3(cx - s * 2.5, gy + 0.18, cz) : float3(cx, gy + 0.18, cz - s * 2.5)
        b.addLoot(at, tier: tier)
    }

    // MARK: the railway

    func railway() {
        let x: Float = plan.railX
        let half = city.half
        city.paintLine([float2(x, -half), float2(x, half)], width: 6, .gravel, skip: { xx, zz in self.g(xx, zz) < self.city.waterLevel + 1.5 })
        b.take(x - 4, x + 4, -half, half, 1)
        var z: Float = -half + 8
        while z < half - 8 {
            let gy = g(x, z + 16)
            if gy > city.waterLevel + 1.5 && abs(gy - g(x, z)) < 0.5 && abs(gy - g(x, z + 32)) < 0.5 {
                for rx in [x - 0.75, x + 0.75] {
                    b.box(rx - 0.05, rx + 0.05, z, z + 32, gy + 0.12, gy + 0.28, .steel, tint: 6, flags: CityBox.small)
                }
            }
            z += 32
        }
        // A freight train standing on a siding by East Austin's warehouses: boxcars, their doors slid open, something
        // worth having in each.
        let sx = x + 9
        city.paintLine([float2(sx, -700), float2(sx, -100)], width: 5, .gravel)
        b.take(sx - 3.5, sx + 3.5, -700, -100, 1)
        var cz: Float = -662
        var r = SplitMix(707)
        while cz + 17.2 <= -140 {
            boxcar(sx, cz, tint: CityTint.wall(r.int(12)), r: &r)
            cz += 17.6
        }
    }

    /// A 50 ft boxcar along z from `z0` (17.2 m coupler to coupler, 3.2 m wide, its roof 4.75 m up), standing on its
    /// wheels: open under it between its trucks, its sliding doors run back on both sides, a two-step stair up into
    /// each doorway, and loot on its floor. Its couplers stop short of the next car's: each car breaks on its own
    /// (`StructurePieces.swift`).
    func boxcar(_ sx: Float, _ z0: Float, tint: UInt8, r: inout SplitMix) {
        let gy = g(sx, z0 + 8.6)
        let a = z0 + 0.4, e = z0 + 16.8, zc = (a + e) * 0.5
        let hw: Float = 1.6, floorTop = gy + 1.25, roof = gy + 4.6, door: Float = 1.525
        let frame: UInt8 = 6
        // Two trucks, each a frame on two axles, the wheels on the ground; the centre sill and the floor over them.
        for t in [a + 1.2, e - 3.8] {
            b.box(sx - 1.0, sx + 1.0, t, t + 2.6, gy + 0.42, gy + 0.95, .steel, tint: frame)
            for w in [t + 0.2, t + 1.6] {
                for side: Float in [-1, 1] {
                    b.box(sx + side * 0.82 - 0.06, sx + side * 0.82 + 0.06, w, w + 0.8, gy - 0.05, gy + 0.85, .steel, tint: frame, flags: 0)
                }
                b.box(sx - 0.9, sx + 0.9, w + 0.3, w + 0.5, gy + 0.32, gy + 0.52, .steel, tint: frame, flags: 0)
            }
        }
        b.box(sx - 0.35, sx + 0.35, a, e, gy + 0.85, gy + 1.1, .steel, tint: frame)
        b.box(sx - hw, sx + hw, a, e, gy + 1.1, floorTop, .wood, tint: 0)
        // Couplers, short of the next car.
        b.box(sx - 0.15, sx + 0.15, z0 + 0.05, a, gy + 0.85, gy + 1.1, .iron, tint: frame, flags: 0)
        b.box(sx - 0.15, sx + 0.15, e, z0 + 17.15, gy + 0.85, gy + 1.1, .iron, tint: frame, flags: 0)
        // The sides, each with its doorway in the middle and the header over it; the ends; the roof and its walk.
        for side: Float in [-1, 1] {
            let x0 = side < 0 ? sx - hw : sx + hw - 0.08, x1 = x0 + 0.08
            b.box(x0, x1, a, zc - door, floorTop - 0.15, roof, .wagon, tint: tint)
            b.box(x0, x1, zc + door, e, floorTop - 0.15, roof, .wagon, tint: tint)
            b.box(x0, x1, zc - door, zc + door, floorTop + 3.0, roof, .wagon, tint: tint)
            // Its door, slid back along the side, on its tracks.
            let o0 = side < 0 ? sx - hw - 0.09 : sx + hw + 0.02, o1 = o0 + 0.07
            b.box(o0, o1, zc + door, zc + door + 3.05, floorTop - 0.05, floorTop + 3.05, .wagon, tint: tint)
            let t0 = side < 0 ? sx - hw - 0.12 : sx + hw, t1 = t0 + 0.12
            b.box(t0, t1, zc - door - 0.2, zc + door + 3.3, floorTop + 3.08, floorTop + 3.2, .steel, tint: frame, flags: 0)
            b.box(t0, t1, zc - door - 0.2, zc + door + 3.3, floorTop - 0.2, floorTop - 0.1, .steel, tint: frame, flags: 0)
            // Ribs down its side.
            var rz = a + 0.6
            while rz < e - 0.4 {
                if rz < zc - door - 0.1 || rz > zc + door + 3.1 {
                    let r0 = side < 0 ? sx - hw - 0.04 : sx + hw, r1 = r0 + 0.04
                    b.box(r0, r1, rz, rz + 0.08, floorTop - 0.15, roof, .steel, tint: tint, flags: 0)
                }
                rz += 1.25
            }
            // A stair of two steps up into the doorway, hung from the floor on brackets at its ends (solid: the stair is
            // the car's, and goes with it).
            let i0 = side < 0 ? sx - hw - 0.35 : sx + hw, i1 = i0 + 0.35
            let s0 = side < 0 ? sx - hw - 0.7 : sx + hw + 0.35, s1 = s0 + 0.35
            b.box(s0, s1, zc - 1.1, zc + 1.1, gy - 0.3, gy + 0.43, .steel, tint: frame)
            b.box(i0, i1, zc - 1.1, zc + 1.1, gy - 0.3, gy + 0.85, .steel, tint: frame)
            for bz in [zc - 1.1, zc + 1.04] {
                b.box(i0, i1, bz, bz + 0.06, gy + 0.85, floorTop - 0.13, .steel, tint: frame)
            }
        }
        for (z, w) in [(a, Float(0.08)), (e - 0.08, Float(0.08))] {
            b.box(sx - hw, sx + hw, z, z + w, floorTop - 0.15, roof, .wagon, tint: tint)
        }
        b.box(sx - hw - 0.06, sx + hw + 0.06, a - 0.06, e + 0.06, roof, roof + 0.14, .wagon, tint: tint)
        b.box(sx - 0.3, sx + 0.3, a, e, roof + 0.14, roof + 0.18, .wood, tint: 0, flags: 0)
        // A ladder at two corners. (Its uprights in two lengths each: a single 4 m upright up off the ground is taken for a
        // pole on a base, which might hold up wires, and keeps what it touches whole, `StructurePieces.swift`.)
        for (lx, lz) in [(sx + hw + 0.02, a + 0.15), (sx - hw - 0.08, e - 0.55)] {
            for dz: Float in [0, 0.36] {
                let half = (gy + 0.6 + roof + 0.1) * 0.5
                b.box(lx, lx + 0.06, lz + dz, lz + dz + 0.04, gy + 0.6, half, .steel, tint: frame, flags: 0)
                b.box(lx, lx + 0.06, lz + dz, lz + dz + 0.04, half, roof + 0.1, .steel, tint: frame, flags: 0)
            }
            var ry = gy + 0.75
            while ry < roof {
                b.box(lx, lx + 0.06, lz, lz + 0.4, ry, ry + 0.03, .steel, tint: frame, flags: 0)
                ry += 0.42
            }
        }
        // Something on its floor at each end, now and then better.
        b.addLoot(float3(sx, floorTop + 0.02, zc - 4.6), tier: r.chance(0.3) ? 2 : 1)
        if r.chance(0.6) { b.addLoot(float3(sx + r.range(-0.8, 0.8), floorTop + 0.02, zc + 5.2), tier: 1) }
    }

    // MARK: neighbourhoods

    struct District {
        var x0: Float, x1: Float, z0: Float, z1: Float
        var kind: Kind
        enum Kind { case bungalows, ranch, mansions, warehouses, apartments, mixed }
    }

    func neighborhoods() {
        if plan.kind == .compact {
            compactNeighborhoods()
            return
        }
        let districts: [District] = [
            District(x0: -600, x1: 520, z0: -2000, z1: -1500, kind: .bungalows),      // Hyde Park
            District(x0: -1130, x1: -620, z0: -1950, z1: -1020, kind: .bungalows),    // Rosedale, Tarrytown north
            District(x0: -1130, x1: -620, z0: -1000, z1: 190, kind: .ranch),          // Tarrytown, Clarksville
            District(x0: -620, x1: 520, z0: -995, z1: -910, kind: .mixed),            // north of the Capitol
            District(x0: -600, x1: -160, z0: -900, z1: -650, kind: .mixed),           // either side of the Capitol
            District(x0: 160, x1: 515, z0: -900, z1: -650, kind: .mixed),
            District(x0: 620, x1: 1040, z0: -1000, z1: 190, kind: .warehouses),       // East Austin by the railway
            District(x0: 1060, x1: 2000, z0: -1000, z1: 260, kind: .bungalows),       // East Austin
            District(x0: 620, x1: 880, z0: -2000, z1: -1010, kind: .bungalows),       // Cherrywood
            District(x0: 900, x1: 2000, z0: -2000, z1: -1450, kind: .ranch),          // north of Mueller
            District(x0: 900, x1: 2000, z0: -1240, z1: -1010, kind: .apartments),     // Mueller's new streets
            District(x0: -580, x1: -60, z0: 490, z1: 2000, kind: .bungalows),         // Bouldin Creek
            District(x0: 60, x1: 1000, z0: 600, z1: 2000, kind: .bungalows),          // Travis Heights
            District(x0: 200, x1: 1000, z0: 480, z1: 600, kind: .apartments),         // Riverside
            District(x0: 1020, x1: 2000, z0: 480, z1: 2000, kind: .ranch),            // south-east
            District(x0: -1130, x1: -620, z0: 1000, z1: 2000, kind: .ranch),          // Barton Hills
            District(x0: -2000, x1: -1170, z0: 300, z1: 2000, kind: .mansions),       // West Lake Hills
            District(x0: -2000, x1: -1170, z0: -2000, z1: -1050, kind: .mansions),    // north-west hills
            District(x0: -1500, x1: -1170, z0: -1000, z1: 250, kind: .mansions),      // Bonnell's slopes
        ]
        var r = SplitMix(808)
        for d in districts { district(d, r: &r) }
        pois.append(PointOfInterest(name: "East Side", center: float3(1250, g(1250, -350), -350), radius: 420, tier: 1))
        pois.append(PointOfInterest(name: "Hyde Park", center: float3(0, g(0, -1750), -1750), radius: 360, tier: 0))
        pois.append(PointOfInterest(name: "Tarrytown", center: float3(-880, g(-880, -500), -500), radius: 380, tier: 0))
        pois.append(PointOfInterest(name: "Travis Heights", center: float3(450, g(450, 1000), 1000), radius: 380, tier: 0))
        pois.append(PointOfInterest(name: "West Lake Hills", center: float3(-1600, g(-1600, 1000), 1000), radius: 420, tier: 1))
        pois.append(PointOfInterest(name: "Riverside", center: float3(600, g(600, 540), 540), radius: 260, tier: 0))
    }

    func district(_ d: District, r: inout SplitMix) {
        let c = city!
        // Local streets: east-west every so often, a north-south one every few hundred metres.
        let rowPitch: Float = d.kind == .mansions ? 150 : d.kind == .warehouses ? 130 : 96
        let colPitch: Float = d.kind == .mansions ? 400 : 260
        var streetsZ: [Float] = []
        var z = d.z0 + rowPitch * 0.5
        while z < d.z1 - 20 {
            streetsZ.append(z)
            z += rowPitch
        }
        let wet: (Float, Float) -> Bool = { x, z in self.g(x, z) < c.waterLevel + 1.2 || self.b.occupancy(x, z) == 3 }
        let streetW: Float = d.kind == .mansions ? 8 : 10
        for sz in streetsZ {
            let pts = [float2(d.x0, sz), float2(d.x1, sz)]
            c.paintLine(pts, width: streetW, .asphalt, unless: { $0 == .runway || $0 == .turf }, skip: wet)
            b.take(d.x0, d.x1, sz - streetW * 0.5, sz + streetW * 0.5, 1)
            map.mapLines.append((pts, streetW, float4(0.32, 0.32, 0.34, 0.6)))
        }
        var sx = d.x0 + colPitch * 0.5
        while sx < d.x1 - 20 {
            let pts = [float2(sx, d.z0), float2(sx, d.z1)]
            c.paintLine(pts, width: streetW, .asphalt, unless: { $0 == .runway || $0 == .turf }, skip: wet)
            b.take(sx - streetW * 0.5, sx + streetW * 0.5, d.z0, d.z1, 1)
            map.mapLines.append((pts, streetW, float4(0.32, 0.32, 0.34, 0.6)))
            sx += colPitch
        }
        // Lots either side of each east-west street.
        for sz in streetsZ {
            for side: Float in [-1, 1] {
                var x = d.x0 + r.range(2, 10)
                while x < d.x1 - 10 {
                    let lotW: Float
                    switch d.kind {
                    case .mansions: lotW = r.range(40, 60)
                    case .warehouses: lotW = r.range(34, 52)
                    case .apartments: lotW = r.range(38, 50)
                    default: lotW = r.range(20, 27)
                    }
                    defer { x += lotW }
                    let setback = streetW * 0.5 + (d.kind == .warehouses ? 4 : r.range(5, 8))
                    lot(d, x0: x, x1: x + lotW, front: sz + side * setback, side: side, r: &r)
                }
            }
        }
    }

    func lot(_ d: District, x0: Float, x1: Float, front: Float, side: Float, r: inout SplitMix) {
        let c = city!
        let w = x1 - x0
        // Mostly houses; some lots are left as yards with trees.
        if r.chance(d.kind == .mansions ? 0.25 : 0.12) {
            let tx = r.range(x0 + 4, x1 - 4), tz = front + side * r.range(6, 18)
            if b.occupancy(tx, tz) == 0 { b.tree(tx, tz, kind: d.kind == .mansions ? 1 : 0, scale: r.range(0.7, 1.0)) }
            return
        }
        var bw: Float, bd: Float, floors: Int, facade: Facade, roof: RoofKind
        var mats: [CityMat]
        var tint: UInt8
        var roofMat: CityMat = .roof, roofTint: UInt8 = 0
        switch d.kind {
        case .bungalows, .ranch:
            bw = Swift.min(w - 5, r.range(10, d.kind == .ranch ? 17 : 14))
            bd = r.range(9, 12)
            floors = r.chance(d.kind == .ranch ? 0.15 : 0.3) ? 2 : 1
            if floors == 2 { bw = Swift.max(bw, 12.5) }
            facade = .house
            roof = .gable
            mats = [.wood, .wood, .plaster, .brick, .limewash, .ashlar]
            tint = CityTint.siding(r.int(12))
            let roofs: [(CityMat, UInt8)] = [(.roof, 0), (.metal, 6), (.cinder, CityTint.tar), (.metal, CityTint.lightConcrete), (.roof, CityTint.wall(3))]
            (roofMat, roofTint) = roofs[r.int(roofs.count)]
        case .mansions:
            bw = Swift.min(w - 8, r.range(18, 26))
            bd = r.range(12, 16)
            floors = 2
            facade = .house
            roof = r.chance(0.6) ? .gable : .flat
            mats = [.ashlar, .limewash, .plaster, .dressed]
            tint = r.chance(0.5) ? CityTint.limestone : CityTint.wall(r.int(12))
            (roofMat, roofTint) = r.chance(0.5) ? (.metal, 6) : (.roof, 0)
        case .warehouses:
            bw = Swift.min(w - 6, r.range(26, 40))
            bd = r.range(18, 28)
            floors = 1
            facade = .warehouse
            roof = .flat
            mats = [.wagon, .steel, .brick, .sootbrick, .cinder]
            tint = CityTint.wall(r.int(12))
            (roofMat, roofTint) = (.metal, 6)
        case .apartments:
            bw = Swift.min(w - 6, r.range(26, 36))
            bd = r.range(13, 16)
            floors = 3
            facade = .apartment
            roof = .flat
            mats = [.plaster, .brick, .limewash, .wood]
            tint = CityTint.wall(r.int(12))
        case .mixed:
            if r.chance(0.5) {
                bw = Swift.min(w - 5, r.range(18, 26)); bd = r.range(12, 16); floors = 2 + r.int(2); facade = .office; roof = .flat
                mats = [.brick, .dressed, .plaster]
                tint = CityTint.wall(r.int(12))
            } else {
                bw = Swift.min(w - 5, r.range(10, 14)); bd = r.range(9, 12); floors = 2; facade = .house; roof = .gable
                mats = [.wood, .plaster, .brick]
                tint = CityTint.siding(r.int(12))
            }
        }
        guard bw >= 8 else { return }
        let cx = (x0 + x1) * 0.5 + r.range(-1.5, 1.5)
        let bx0 = cx - bw * 0.5, bx1 = cx + bw * 0.5
        let bz0 = side > 0 ? front : front - bd, bz1 = side > 0 ? front + bd : front
        guard b.isFree(bx0 - 1.5, bx1 + 1.5, bz0 - 1.5, bz1 + 1.5) else { return }
        // Off steep ground, out of the water.
        guard g(cx, (bz0 + bz1) * 0.5) > c.waterLevel + 2.5 else { return }
        let door: Side = side > 0 ? .north : .south
        let spec = BuildingSpec(x0: bx0, x1: bx1, z0: bz0, z1: bz1, floors: floors, facade: facade, wallMat: mats[r.int(mats.count)], wallTint: tint,
                                floorMat: d.kind == .warehouses ? .concrete : .wood, roof: roof, roofMat: roofMat, roofTint: roofTint,
                                roofAccess: roof == .flat, doors: [door, side > 0 ? .south : .north], lootTier: d.kind == .mansions ? 1 : 0,
                                lootPerFloor: d.kind == .warehouses ? 2...4 : 1...2)
        guard b.building(spec) != nil else { return }
        // A path to the door, a car in the drive, and trees in the yard.
        let pz0 = side > 0 ? front - 6 : front, pz1 = side > 0 ? front : front + 6
        c.paint(cx - 0.8, cx + 0.8, pz0, pz1, .sidewalk, unless: { $0 == .asphalt })
        if d.kind != .warehouses && r.chance(0.5) {
            let dx = bx1 + 2.2
            if dx + 1.4 < x1 && b.isFree(dx - 1.2, dx + 1.2, bz0, bz1) {
                c.paint(dx - 1.6, dx + 1.6, Swift.min(pz0, bz0), Swift.max(pz1, bz1), .parking)
                b.prop("covered_car", dx, (bz0 + bz1) * 0.5, yaw: 0, solidSize: float3(1.79, 1.5, 4.38))
            }
        }
        if d.kind != .warehouses {
            for _ in 0..<(1 + r.int(2)) {
                let tx = r.range(x0 + 2, x1 - 2), tz = side > 0 ? bz1 + r.range(4, 12) : bz0 - r.range(4, 12)
                if b.occupancy(tx, tz) == 0 && c.groundType(tx, tz) != .asphalt {
                    let kind: UInt8 = d.kind == .mansions ? (r.chance(0.6) ? 1 : 0) : (r.chance(0.75) ? 0 : 3)
                    b.tree(tx, tz, kind: kind, scale: r.range(0.65, 1.0))
                }
            }
        } else {
            c.paint(bx0 - 3, bx1 + 3, bz0 - 3, bz1 + 3, .parking, unless: { $0 == .asphalt })
            for _ in 0..<2 {
                let px = r.range(bx0, bx1), pz = side > 0 ? bz0 - 2 : bz1 + 2
                b.prop(r.chance(0.5) ? "Barrel_01" : "wooden_crate_01", px, pz, yaw: 0, solidSize: r.chance(0.5) ? float3(0.56, 0.88, 0.56) : float3(0.83, 0.35, 0.41))
            }
        }
    }

    // MARK: Mount Bonnell

    func mountBonnell() {
        // The top: a stone pavilion looking out over the river, and the long flight of steps up from the road.
        let c0 = plan.bonnell
        var peak = c0, best: Float = 0
        for dz in stride(from: Float(-60), through: 60, by: 4) {
            for dx in stride(from: Float(-60), through: 60, by: 4) where g(c0.x + dx, c0.y + dz) > best {
                best = g(c0.x + dx, c0.y + dz)
                peak = float2(c0.x + dx, c0.y + dz)
            }
        }
        let (lo, hi) = b.groundRange(peak.x - 7, peak.x + 7, peak.y - 5, peak.y + 5)
        let base = hi + 0.2
        b.box(peak.x - 7, peak.x + 7, peak.y - 5, peak.y + 5, lo - 1, base, .ashlar, tint: CityTint.limestone)
        for (px, pz) in [(peak.x - 6.5, peak.y - 4.5), (peak.x + 5.5, peak.y - 4.5), (peak.x - 6.5, peak.y + 3.5), (peak.x + 5.5, peak.y + 3.5)] {
            b.box(px, px + 1, pz, pz + 1, base, base + 3.2, .ashlar, tint: CityTint.limestone)
        }
        b.box(peak.x - 7.3, peak.x + 7.3, peak.y - 5.3, peak.y + 5.3, base + 3.2, base + 3.6, .ashlar, tint: CityTint.limestone)
        b.box(peak.x - 7.5, peak.x + 7.5, peak.y - 5.5, peak.y + 5.5, base + 3.6, base + 5.0, .roof, tint: 0, flags: CityBox.noBottom, shape: .gableX)
        b.take(peak.x - 9, peak.x + 9, peak.y - 7, peak.y + 7, 2)
        city.paintDisc(peak.x, peak.y, radius: 18, .rock)
        bonnellTop = float3(peak.x, base, peak.y)
        for k in 0..<5 {
            let a = Float(k) / 5 * 2 * .pi
            let p = float2(peak.x + cos(a) * 12, peak.y + sin(a) * 12)
            b.addLoot(float3(p.x, g(p.x, p.y) + 0.05, p.y), tier: 2)
        }
        b.addLoot(float3(peak.x, base + 0.05, peak.y), tier: 3)
        // Steps down the east side to the road.
        var p = peak + float2(9, 0)
        var y = base
        let road = plan.bonnellRoad
        let dir = normalize(road - p)
        var stepsLeft = 400
        // Austin Compact's road is nearer the top: steeper steps, and never on past the road.
        let rise: Float = plan.kind == .compact ? 0.42 : 0.2
        while stepsLeft > 0 {
            let next = p + dir * 0.9
            let target = g(next.x, next.y)
            if y - target < 0.05 && length(road - next) < 20 { break }
            if plan.kind == .compact && dot(road - next, dir) < 0 { break }
            // Each step drops at most `rise` and never floats more than that over the ground.
            let ny = Swift.max(target, y - rise)
            let lo2 = Swift.min(g(p.x, p.y), target) - 0.5
            b.box(Swift.min(p.x, next.x) - 0.9, Swift.max(p.x, next.x) + 0.9, Swift.min(p.y, next.y) - 0.9, Swift.max(p.y, next.y) + 0.9, lo2, ny, .ashlar,
                  tint: CityTint.limestone, flags: CityBox.solid | CityBox.small | CityBox.noBottom)
            p = next
            y = ny
            stepsLeft -= 1
        }
        pois.append(PointOfInterest(name: "Mount Bonnell", center: float3(peak.x, base, peak.y), radius: 170, tier: 2))
        let gb = plan.greenbelt
        pois.append(PointOfInterest(name: "Barton Creek Greenbelt", center: float3(gb.at.x, g(gb.at.x, gb.at.y), gb.at.y), radius: gb.radius, tier: 0))
        // Rocks along the greenbelt's floor.
        var r = SplitMix(909)
        let s0 = plan.canyonFrom
        for _ in 0..<plan.creekRocks {
            let t = r.range(0, 1)
            let i = Swift.min(Int(t * Float(AustinLand.creek.count - s0)) + s0, AustinLand.creek.count - 2)
            let a = AustinLand.creek[i], bb = AustinLand.creek[i + 1]
            let q = a + (bb - a) * r.float()
            let off = float2(r.range(-12, 12), r.range(-12, 12))
            let rp = q + off
            if !plan.within(rp, 50) { continue }
            let name = ["fr_rock_a", "fr_rock_b", "fr_rock_c"][r.int(3)], yaw = r.range(0, 6.28), sc = r.range(0.6, 1.3)
            // (Not where the bank is too steep for it to sit in: it would have to go most of the way under.)
            if b.rockFits(name, rp.x, rp.y, yaw: yaw, scale: sc) {
                b.prop(name, rp.x, rp.y, y: g(rp.x, rp.y) - 0.3, yaw: yaw, scale: sc, solidSize: float3(3.0, 1.2, 3.0))
            }
            if r.chance(0.3) { b.addLoot(float3(rp.x + 2.6, g(rp.x + 2.6, rp.y) + 0.05, rp.y), tier: 0) }
        }
    }
    var bonnellTop = float3.zero

    // MARK: trees

    func forests() {
        let c = city!
        var r = SplitMix(1001)
        // Cedar and live oak over the hills, thinning out into the city.
        let step: Float = 9
        let pools = plan.kind == .compact ? c.pools : []
        var z = -c.half + 4
        while z < c.half - 4 {
            var x = -c.half + 4
            while x < c.half - 4 {
                let px = x + r.range(-3.5, 3.5), pz = z + r.range(-3.5, 3.5)
                x += step
                let t = c.groundType(px, pz)
                let density: Float
                switch t {
                case .forest: density = 0.55
                case .dryGrass: density = 0.12
                case .grass: density = 0.03
                default: density = 0
                }
                guard density > 0, r.chance(density) else { continue }
                guard b.occupancy(px, pz) == 0, g(px, pz) > c.waterLevel + 1.5 else { continue }
                // (Austin Compact keeps trees out of Barton Springs pool, whose floor is above the river's.)
                guard !pools.contains(where: { px > $0.x0 - 3 && px < $0.x1 + 3 && pz > $0.z0 - 3 && pz < $0.z1 + 3 }) else { continue }
                let n = terrain.normal(px, pz)
                guard n.y > 0.75 else { continue }
                let cedar = t == .forest ? r.chance(0.65) : r.chance(0.25)
                b.tree(px, pz, kind: cedar ? 1 : 0, scale: cedar ? r.range(0.45, 0.7) : r.range(0.6, 0.95))
            }
            z += step
        }
        // Shade the ground under every tree.
        for t in c.trees {
            let rad = CityModel.treeRadius(t) * 0.9
            c.shadeDisc(t.position.x, t.position.z, radius: rad, to: 0.6)
        }
    }

    func riversideTrees() {
        var r = SplitMix(1101)
        for _ in 0..<(plan.kind == .full ? 700 : 300) {
            let i = r.int(AustinLand.river.count - 1)
            let a = AustinLand.river[i], bb = AustinLand.river[i + 1]
            let q = a + (bb - a) * r.float()
            let side = normalize(float2(-(bb - a).y, (bb - a).x)) * (r.chance(0.5) ? 1 : -1)
            let w = AustinLand.riverHalfWidth(q.y)
            let p = q + side * (w + r.range(6, 30))
            guard plan.kind == .full ? abs(p.x) < 1950 && abs(p.y) < 1950 : plan.within(p, 40) else { continue }
            guard g(p.x, p.y) > city.waterLevel + 1.0, b.occupancy(p.x, p.y) != 1, b.occupancy(p.x, p.y) != 2 else { continue }
            if city.groundType(p.x, p.y) == .asphalt || city.groundType(p.x, p.y) == .sidewalk { continue }
            b.tree(p.x, p.y, kind: r.chance(0.8) ? 0 : 2, scale: r.range(0.6, 1.0))
        }
    }

    // MARK: ziplines and jump towers

    func movement() {
        func pole(_ x: Float, _ z: Float, top: Float) {
            let gy = g(x, z)
            b.box(x - 0.25, x + 0.25, z - 0.25, z + 0.25, gy - 0.5, top + 0.8, .steel, tint: CityTint.burntOrange)
            b.box(x - 1.2, x + 1.2, z - 1.2, z + 1.2, gy - 0.3, gy + 0.2, .concrete, tint: CityTint.lightConcrete)
        }
        func mast(_ p: float3) {
            b.box(p.x - 0.2, p.x + 0.2, p.z - 0.2, p.z + 0.2, p.y - 3.5, p.y + 0.8, .steel, tint: CityTint.burntOrange, flags: CityBox.solid | CityBox.small)
        }
        // Ground ends come in at the ground's height: the pole goes up once the cable's height there is settled.
        func clear(_ a: float3, _ bb: float3) -> Bool {
            let lo = simd_min(a, bb) - float3(1, Zipline.hang + 1, 1), hi = simd_max(a, bb) + 1
            let near = city.boxes.filter { $0.flags & CityBox.solid != 0 && $0.max.x > lo.x && $0.min.x < hi.x && $0.max.z > lo.z && $0.min.z < hi.z && $0.max.y > lo.y && $0.min.y < hi.y }
            let n = Int(length(bb - a) / 1.5)
            for k in 1..<Swift.max(n, 2) {
                let p = a + (bb - a) * (Float(k) / Float(n))
                // Clear of the ends' own masts, the rider's feet over the ground and everything solid.
                if length(p - a) < 4 || length(p - bb) < 4 { continue }
                if p.y - Zipline.hang - 0.4 < g(p.x, p.z) { return false }
                let body = AABB(min: p - float3(0.35, Zipline.hang, 0.35), max: p + float3(0.35, -0.2, 0.35))
                if near.contains(where: { $0.aabb.overlaps(body) }) { return false }
            }
            return true
        }
        func line(_ a: float3, _ bb: float3, groundA: Bool = false, groundB: Bool = false) {
            var a = a, bb = bb
            if groundA { a.y += 3.4 }
            if groundB { bb.y += 3.4 }
            var raise: Float = 0
            while (groundA || groundB) && !clear(a, bb) && raise < 24 {
                if groundA { a.y += 2 }
                if groundB { bb.y += 2 }
                raise += 2
            }
            guard clear(a, bb) else {
                print("austin: zipline from \(a) to \(bb) left out: something is in the way")
                return
            }
            for (e, isGround) in [(a, groundA), (bb, groundB)] where isGround {
                pole(e.x, e.z, top: e.y)
                if raise > 0 {
                    // A tall pole: a platform under the cable and steps up to it.
                    let gy = g(e.x, e.z)
                    let deck = e.y - Zipline.hang
                    b.box(e.x - 1.5, e.x + 1.5, e.z + 0.3, e.z + 2.7, deck - 0.3, deck, .steel, tint: 6)
                    _ = gy
                    // Steps down from the platform, east, until they meet the ground.
                    var k: Float = 0
                    while k < 200 {
                        let top = deck - k * 0.2
                        let x0 = e.x + 1.5 + k * 0.28
                        let ground = g(x0 + 0.14, e.z + 1.5)
                        if top <= ground + 0.05 { break }
                        b.box(x0, x0 + 0.28, e.z + 0.3, e.z + 2.7, ground - 0.4, top, .steel, tint: 6, flags: CityBox.solid | CityBox.small | CityBox.noBottom)
                        k += 1
                    }
                }
            }
            ziplines.append(Zipline(a: a, b: bb))
            b.beam(a, bb, radius: 0.04, .steel, tint: 6, walk: .cable)
        }
        func groundEnd(_ x: Float, _ z: Float) -> float3 { float3(x, g(x, z), z) }
        /// A cable from `a` down to open ground somewhere near `near`, the nearest place the cable is clear all the way.
        func lineDown(_ a0: float3, near: float2, groundA: Bool = false, fromRoof: Bool = false) {
            let solids = fromRoof ? city.boxes.filter { $0.flags & CityBox.solid != 0 && abs($0.center.x - a0.x) < 60 && abs($0.center.z - a0.z) < 60 } : []
            func start(_ q: float2) -> float3 { fromRoof ? edge(a0, toward: q, solids) : a0 }
            func done(_ a: float3, _ q: float2) {
                if fromRoof { mast(a) }
                line(a, groundEnd(q.x, q.y), groundA: groundA, groundB: true)
            }
            for r: Float in [0, 15, 30, 45, 60, 80, 100, 130] {
                for k in 0..<(r == 0 ? 1 : 12) {
                    let ang = Float(k) / 12 * 2 * .pi
                    let q = near + float2(cos(ang), sin(ang)) * r
                    let o = b.occupancy(q.x, q.y)
                    guard o == 0 || o == 4, g(q.x, q.y) > city.waterLevel + 1 else { continue }
                    let a = start(q)
                    let aa = groundA ? a + float3(0, 3.4, 0) : a
                    if clear(aa, float3(q.x, g(q.x, q.y) + 3.4, q.y)) {
                        done(a, q)
                        return
                    }
                }
            }
            // Nothing clear near there: anywhere round the top, nearest first.
            for r: Float in stride(from: 70, through: 360, by: 25) {
                for k in 0..<24 {
                    let ang = Float(k) / 24 * 2 * .pi
                    let q = float2(a0.x, a0.z) + float2(cos(ang), sin(ang)) * r
                    let o = b.occupancy(q.x, q.y)
                    guard o == 0 || o == 4, g(q.x, q.y) > city.waterLevel + 1, plan.inPlayable(q) else { continue }
                    let a = start(q)
                    let aa = groundA ? a + float3(0, 3.4, 0) : a
                    // Not too steep to ride: at most one in two.
                    let drop = aa.y - g(q.x, q.y) - 3.4
                    guard drop < r * 0.5 else { continue }
                    if clear(aa, float3(q.x, g(q.x, q.y) + 3.4, q.y)) {
                        done(a, q)
                        return
                    }
                }
            }
            print("austin: no clear zipline down from \(a0) near \(near)")
        }
        func roofEnd(_ p: float3) -> float3 { float3(p.x, p.y + 3.5, p.z) }
        /// The point on a roof's edge toward `q`, a metre in, where a cable down to `q` should start.
        func edge(_ a: float3, toward q: float2, _ solids: [CityBox]) -> float3 {
            let dir = normalize(q - float2(a.x, a.z))
            var p = a
            for _ in 0..<120 {
                let next = p + float3(dir.x, 0, dir.y) * 0.5
                let probe = float3(next.x, a.y - 3.5 - 0.3, next.z)
                if !solids.contains(where: { $0.aabb.contains(probe) }) { break }
                p = next
            }
            return p - float3(dir.x, 0, dir.y) * 0.8
        }
        if plan.kind == .compact {
            compactMovement(line: { a, bb, ga, gb in line(a, bb, groundA: ga, groundB: gb) },
                            lineDown: { a, near, ga, roof in lineDown(a, near: near, groundA: ga, fromRoof: roof) },
                            mast: mast, roofEnd: roofEnd, groundEnd: groundEnd)
        } else {
        // Between the two tallest towers.
        if towerRoofs.count >= 2 {
            let ra = roofEnd(towerRoofs[0] + float3(6, 0, 0)), rb = roofEnd(towerRoofs[1] + float3(-4, 0, 0))
            mast(ra)
            mast(rb)
            line(ra, rb)
            // From the slender tower down to Rainey Street.
            lineDown(roofEnd(towerRoofs[1] + float3(4, 0, 6)), near: float2(395, 240), fromRoof: true)
            // From the pointed crown's neighbour down to Republic Square.
            lineDown(roofEnd(towerRoofs[0] + float3(-6, 0, -8)), near: float2(-200, 15), fromRoof: true)
        }
        lineDown(roofEnd(raineyRoof), near: float2(470, 130), fromRoof: true)
        // From the top of Mount Bonnell down over Tarrytown.
        lineDown(bonnellTop + float3(5, 4.5, 3), near: float2(-1280, -700))
        // From the UT Tower's deck down to the South Mall.
        lineDown(utDeck + float3(0, 3, 0.8), near: float2(0, -1100))
        // From the Capitol's drum down Congress.
        lineDown(capitolDrumTop + float3(0, 3.5, 0), near: float2(0, -600))
        // Mueller's control tower to the apron.
        lineDown(roofEnd(muellerTower + float3(2, 0, 2)), near: float2(1520, -1400), fromRoof: true)
        // Across the lake from Auditorium Shores to the north bank.
        line(groundEnd(-300, 445) + float3(0, 9, 0), groundEnd(-300, 200), groundA: true, groundB: true)
        // Rim to rim across the greenbelt.
        lineDown(groundEnd(-1440, 1290), near: float2(-1270, 1470), groundA: true)
        // Zilker's lawn down to the springs.
        line(groundEnd(-760, 600), groundEnd(-880, 790), groundA: true, groundB: true)
        }

        // Jump towers: pads that throw players back up into the sky.
        let pads: [float2] = plan.kind == .compact ? plan.pads : [float2(-212, -2), float2(-880, 650), float2(-150, 440), float2(0, -1110), float2(1380, -1410), float2(1250, -300),
                              float2(30, 1500), float2(470, 900), float2(-1640, 820), float2(-900, -400)]
        for p in pads {
            var q = p
            // Onto free ground near the spot.
            for _ in 0..<40 where b.occupancy(q.x, q.y) == 2 || b.occupancy(q.x, q.y) == 3 || g(q.x, q.y) < city.waterLevel + 1 {
                q += float2(rng.range(-6, 6), rng.range(-6, 6))
            }
            let (lo, hi) = b.groundRange(q.x - 1.8, q.x + 1.8, q.y - 1.8, q.y + 1.8)
            let top = hi + 0.4
            b.box(q.x - 1.8, q.x + 1.8, q.y - 1.8, q.y + 1.8, lo - 0.3, top, .steel, tint: CityTint.burntOrange)
            for (dx, dz) in [(-1.6, -1.6), (1.4, -1.6), (-1.6, 1.4), (1.4, 1.4)] as [(Float, Float)] {
                b.box(q.x + dx, q.x + dx + 0.2, q.y + dz, q.y + dz + 0.2, top, top + 7, .steel, tint: 6, flags: CityBox.small)
            }
            b.box(q.x - 1.8, q.x + 1.8, q.y - 1.8, q.y + 1.8, top + 7, top + 7.3, .steel, tint: CityTint.burntOrange, flags: CityBox.small | CityBox.noBottom)
            jumpTowers.append(JumpTower(base: float3(q.x, top, q.y)))
        }
    }

    // MARK: battle royale layout

    func layout() {
        pois.insert(PointOfInterest(name: "Downtown", center: float3(0, g(0, -40), -40), radius: 400, tier: 2), at: 0)
        pois.append(PointOfInterest(name: "Sixth Street", center: float3(210, g(210, -215), -215), radius: 190, tier: 2))
        pois.append(PointOfInterest(name: "I-35", center: float3(560, 25, -420), radius: 160, tier: 1))
        // Loot outside: in the parks, along the river, under the bridges. Tiers rise toward hot drops.
        var r = SplitMix(1201)
        let P = plan.playable
        for _ in 0..<plan.outdoorLoot {
            let x = r.range(P.min.x, P.max.x), z = r.range(P.min.z, P.max.z)
            guard b.occupancy(x, z) == 0 || b.occupancy(x, z) == 4 else { continue }
            guard g(x, z) > city.waterLevel + 0.8 else { continue }
            b.addLoot(float3(x, g(x, z) + 0.05, z), tier: 0)
        }
        // Each POI makes the loot in it a tier better.
        for i in b.loot.indices {
            let p = b.loot[i].position
            for poi in pois where poi.tier >= 2 && length(float2(p.x - poi.center.x, p.z - poi.center.z)) < poi.radius {
                b.loot[i].tier = Swift.min(3, Swift.max(b.loot[i].tier, 1) + (poi.tier >= 2 ? 1 : 0))
                break
            }
        }
    }

    func finishMap() {
        let c = city!
        map.city = c
        map.props.append(contentsOf: c.barrelProps)
        map.terrain = terrain
        map.world.bounds = AABB(min: float3(-c.half, -20, -c.half), max: float3(c.half, 700, c.half))
        c.addCollision(to: map.world)
        let shapesFrom = map.world.props.count
        for p in landmarkPrisms { map.world.addProp([p]) }
        c.structure?.attachShapes(map.world, from: shapesFrom, city: c)
        // A zipline from a roof goes when that roof comes down (`Structure.swift`), one fixed up over a roof or a ledge
        // (the Capitol's, by its dome) with what is under it; and its cable with it.
        map.world.ziplines = ziplines.map { z in
            var z = z
            let top = z.a.y >= z.b.y ? z.a : z.b
            let cable = c.beams.firstIndex { $0.walk == .cable && (($0.a == z.a && $0.b == z.b) || ($0.a == z.b && $0.b == z.a)) }
            z.part = c.structure?.roofBay(at: top) ?? c.structure?.partUnder(top, depth: 7, city: c) ?? cable.map { PartID.id(c.beams[$0].part) } ?? 0
            if z.part != 0, let i = cable { c.beams[i].part = z.part | PartID.rider }
            return z
        }
        map.world.jumpTowers = jumpTowers
        let level = c.waterLevel
        let t = terrain!
        let p = AustinLand.pool
        // The pool and the lake, flat as ever; Barton Creek between them, following its bed down, as it is drawn.
        let field = buildWater()
        c.water = field
        map.world.water = [
            WaterBody(level: p.level, contains: { x, z in x > p.x0 && x < p.x1 && z > p.z0 && z < p.z1 && t.height(x, z) < p.level }),
            WaterBody(level: level, contains: { x, z in field.wet(x, z, ground: t.height(x, z)) != nil },
                      surface: { x, z in field.surface(x, z) ?? level }),
            WaterBody(level: level, contains: { x, z in t.height(x, z) < level }),
        ]
        // Drop the few loot spots that ended up inside something (a crate on a roof, a step): every one left can be
        // stood at.
        let loot = b.loot.filter { l in
            !map.world.overlaps(AABB(min: l.position + float3(-0.3, 0.12, -0.3), max: l.position + float3(0.3, 1.0, 0.3)))
                && l.position.y - map.world.groundHeight(at: l.position + float3(0, 0.3, 0), radius: 0.2) < 0.25
        }
        map.royale = RoyaleLayout(pois: pois, loot: loot, ziplines: ziplines, jumpTowers: jumpTowers,
                                  playable: plan.playable, dropHeight: 420)
        map.environment.skyFile = "sky.jpg"
        map.environment.fogColor = float3(0.70, 0.75, 0.82)
        map.environment.fogDensity = 0.00042
        map.environment.ambient = 1.0
        // The small square a stand-in navigation grid covers until bots can roam the whole map: Republic Square.
        map.playArea = AABB(min: float3(-262, 0, -52), max: float3(-162, 0, 48))
        map.navCeiling = 3
        let spots: [(Float, Float)] = [(-222, -12), (-218, -12), (-214, -12), (-222, -8), (-218, -8)]
        map.attackerSpawns = spots.map { float3($0.0, g($0.0, $0.1), $0.1) }
        map.defenderSpawns = spots.map { float3($0.0 + 20, g($0.0 + 20, $0.1 + 22), $0.1 + 22) }
        map.attackerBuy = AABB(min: float3(-232, -5, -22), max: float3(-204, 60, 2))
        map.defenderBuy = AABB(min: float3(-212, -5, 0), max: float3(-184, 60, 24))
        map.lineUpOrigin = float3(-216, g(-216, 10), 10)
        map.menuCenter = float3(0, 60, 0)
        map.menuRadius = 600
        map.menuHeight = 260
    }
}
