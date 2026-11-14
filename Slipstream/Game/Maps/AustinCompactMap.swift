import Foundation
import simd

/// Austin Compact: the same city in two kilometres a side instead of four, for a quicker, closer battle royale.
///
/// It is built by the same generator as Austin (`AustinMap.swift`). The middle of the city keeps Austin's own
/// coordinates: downtown and Sixth Street, the Capitol and Congress Avenue, the university and its stadium, I-35 on its
/// two decks, Rainey Street, the lake's middle reach with its bridges, Auditorium Shores and the north end of South
/// Congress. The places further out are brought in close and the empty ground between is left out:
///
/// - Zilker Park and Barton Springs move into what was Bouldin Creek, between Lamar and South First;
/// - Barton Creek turns west under MoPac into a shorter greenbelt canyon in the south-west hills;
/// - the river bends north sooner, past Mount Bonnell on the west edge, with Tarrytown between it and Lamar;
/// - Mueller's airfield (with a shorter runway) sits north-east, just over I-35 from the stadium;
/// - East Austin's warehouses, railway and bungalows are a strip east of I-35;
/// - Travis Heights, Riverside and West Lake Hills are a few streets each, and Hyde Park is the streets west of campus.
///
/// Everything outside `playable` is open hills.
extension GameMap {
    func buildAustinCompact() {
        let start = Date()
        AustinGenerator(map: self, plan: .compact).build()
        print(String(format: "austin-compact: built in %.2fs", Date().timeIntervalSince(start)))
    }
}

/// What differs between Austin and Austin Compact. `AustinPlan.current` is the one being built (or last built): the
/// decorating sections read the river, the sections' middles and how far each section's place was moved from it.
struct AustinPlan {
    enum Kind { case full, compact }
    var kind: Kind
    var name: String
    /// Half the city's side (its square is centred on the origin) and the battle royale's square inside it.
    var half: Float
    var playable: AABB
    var river: [float2]
    var creek: [float2]
    var pool: (x0: Float, x1: Float, z0: Float, z1: Float, level: Float)
    var height: (Float, Float) -> Float

    /// The north edge of the campus's halls and of the shops on the Drag; where South Congress's shops end.
    var campusNorth: Float
    var dragNorth: Float
    var socoEnd: Float
    /// Zilker Park, the open middle of its lawn kept clear of trees, and how many trees round it.
    var zilker: (x0: Float, x1: Float, z0: Float, z1: Float)
    var zilkerOpen: (x0: Float, x1: Float, z0: Float, z1: Float)
    var zilkerTrees: Int
    var parkPOIs: [(name: String, at: float2, radius: Float, tier: Int)]
    /// The x range of the paths along the lake's banks.
    var bankPaths: (Float, Float)
    /// Mueller: how far it moves from where Austin has it, its runway's ends in Austin's own x, and the containers on it.
    var muellerShift: float2
    var runway: (Float, Float)
    var containers: (count: Int, x0: Float, x1: Float)
    var railX: Float
    /// Where to look for Mount Bonnell's top, and the end of the road the steps come down to.
    var bonnell: float2
    var bonnellRoad: float2
    var greenbelt: (at: float2, radius: Float)
    /// The creek's first point in the canyon (for the rocks on its floor), and how many rocks.
    var canyonFrom: Int
    var creekRocks: Int
    var pads: [float2]
    /// Tries at loot lying about outdoors.
    var outdoorLoot: Int
    /// Each decor section's middle (nil for the river, which goes by distance from the water).
    var sectionAnchors: [float2?]
    /// How far each section's place was moved from where Austin has it: the sections add it to Austin's coordinates.
    var sectionShift: [float2]

    static var current = AustinPlan.full

    /// Within `margin` of the playable square (edges included).
    func within(_ p: float2, _ margin: Float) -> Bool {
        p.x >= playable.min.x - margin && p.x <= playable.max.x + margin && p.y >= playable.min.z - margin && p.y <= playable.max.z + margin
    }

    /// Strictly inside the playable square.
    func inPlayable(_ p: float2) -> Bool {
        p.x > playable.min.x && p.x < playable.max.x && p.y > playable.min.z && p.y < playable.max.z
    }

    static let full = AustinPlan(
        kind: .full, name: "austin", half: 2048,
        playable: AABB(min: float3(-1900, 0, -1900), max: float3(1900, 0, 1900)),
        river: AustinLand.fullRiver, creek: AustinLand.fullCreek, pool: AustinLand.fullPool, height: { AustinLand.height($0, $1) },
        campusNorth: -1460, dragNorth: -1480, socoEnd: 1880,
        zilker: (-1130, -640, 480, 990), zilkerOpen: (-1020, -760, 540, 760), zilkerTrees: 260,
        parkPOIs: [("Zilker Park", float2(-880, 640), 260, 1), ("Barton Springs", float2(-940, 815), 110, 1)],
        bankPaths: (-1450, 2000),
        muellerShift: .zero, runway: (900, 1820), containers: (26, 1000, 1760), railX: 1050,
        bonnell: float2(-1560, -820), bonnellRoad: float2(-1460, -860), greenbelt: (float2(-1500, 1380), 320),
        canyonFrom: 2, creekRocks: 120, pads: [], outdoorLoot: 900,
        sectionAnchors: [
            float2(0, -60), float2(430, -260), float2(0, -790), float2(180, -1220), float2(0, -1800), float2(1400, -1400),
            float2(1300, -300), float2(-1000, -700), float2(-880, 700), nil, float2(0, 1200), float2(650, 900),
            float2(-1650, 900), float2(-900, 1700),
        ],
        sectionShift: [float2](repeating: .zero, count: 14))

    static let compact = AustinPlan(
        kind: .compact, name: "austin-compact", half: 1536,
        playable: AABB(min: float3(AustinCompactLand.box.x0, 0, AustinCompactLand.box.z0), max: float3(AustinCompactLand.box.x1, 0, AustinCompactLand.box.z1)),
        river: AustinCompactLand.river, creek: AustinCompactLand.creek, pool: AustinCompactLand.pool, height: { AustinCompactLand.height($0, $1) },
        campusNorth: -1250, dragNorth: -1240, socoEnd: 790,
        zilker: (-605, -186, 478, 795), zilkerOpen: (-556, -296, 465, 685), zilkerTrees: 110,
        parkPOIs: [("Zilker Park", float2(-420, 590), 190, 1), ("Barton Springs", float2(-476, 740), 90, 1)],
        bankPaths: (-600, 1000),
        muellerShift: AustinCompactLand.muellerShift, runway: (1260, 1630), containers: (12, 1270, 1600), railX: 830,
        bonnell: AustinCompactLand.bonnell, bonnellRoad: float2(-800, -664), greenbelt: (float2(-830, 650), 210),
        canyonFrom: 5, creekRocks: 70,
        pads: [float2(-212, -2), float2(-416, 575), float2(-150, 440), float2(0, -1110), float2(750, -1230), float2(930, -300),
               float2(30, 700), float2(470, 720), float2(-900, 330), float2(-690, -400), float2(-760, 560)],
        outdoorLoot: 420,
        sectionAnchors: [
            float2(0, -60), float2(430, -260), float2(0, -790), float2(180, -1220), float2(-460, -1140), float2(800, -1120),
            float2(880, -400), float2(-760, -560), float2(-380, 620), nil, float2(60, 700), float2(560, 700),
            float2(-900, 300), float2(-820, 700),
        ],
        // Downtown, Sixth Street, the Capitol, the campus, Hyde Park's Drag, the lake, South Congress, Travis Heights,
        // Tarrytown and the greenbelt keep Austin's coordinates (Bonnell's top, the greenbelt's trail and Hyde Park's
        // village are given for the compact map where they're used); Mueller, East Austin, Zilker and West Lake Hills moved.
        sectionShift: [
            .zero, .zero, .zero, .zero, .zero, AustinCompactLand.muellerShift,
            float2(-220, 0), .zero, AustinCompactLand.zilkerShift, .zero, .zero, .zero,
            float2(700, -770), .zero,
        ])
}

/// The lie of the compact map's land: Austin's (`AustinLand`) where the middle of the city is, the river bent north
/// sooner, the creek turned west, and the hills brought in.
enum AustinCompactLand {
    /// The playable square.
    static let box = (x0: Float(-1000), x1: Float(1000), z0: Float(-1270), z1: Float(800))
    /// How far Zilker and Mueller move from where Austin has them.
    static let zilkerShift = float2(464, -75)
    static let muellerShift = float2(-630, 180)
    static let bonnell = float2(-900, -620)

    /// Down the west edge past Mount Bonnell, round east, and from (-300, 335) on the same as Austin's.
    static let river: [float2] = [
        float2(-1300, -1700), float2(-1170, -1350), float2(-1080, -1050), float2(-1040, -800), float2(-1020, -560), float2(-990, -330),
        float2(-920, -120), float2(-830, 40), float2(-730, 150), float2(-620, 240), float2(-500, 310), float2(-300, 335),
        float2(0, 330), float2(250, 345), float2(480, 400), float2(700, 395), float2(1000, 360), float2(1400, 380), float2(1800, 450),
        float2(2200, 520),
    ]
    /// From the river south beside Lamar, then west under MoPac into the hills.
    static let creek: [float2] = [
        float2(-655, 205), float2(-658, 330), float2(-660, 450), float2(-662, 560), float2(-668, 640), float2(-710, 662), float2(-780, 652),
        float2(-880, 632), float2(-980, 612), float2(-1100, 585), float2(-1300, 545), float2(-1600, 500),
    ]
    /// Barton Springs, moved with Zilker.
    static let pool = (x0: Float(-546), x1: Float(-406), z0: Float(725), z1: Float(755), level: Float(9.2))

    static func calm(_ x: Float, _ z: Float) -> Float {
        1 - 0.8 * Swift.max(AustinLand.rect(x, z, -650, 620, -1000, 260, 120), AustinLand.rect(x, z, 610, 1060, -1300, -1030, 80))
    }

    static func bankSlope(_ x: Float, _ z: Float) -> Float {
        var s: Float = 0.35
        s = s + (0.12 - s) * AustinLand.rect(x, z, -420, -40, 380, 600, 60)
        s = s + (1.6 - s) * AustinLand.gauss(x, z, -1010, -620, 190)
        s = s + (0.7 - s) * AustinLand.rect(x, z, -1700, -1060, -1800, -100, 120)
        return s
    }

    static func height(_ x: Float, _ z: Float) -> Float {
        let L = AustinLand.self
        var h: Float = z < 450 ? 17 - 0.0035 * z : 15.4 + (z - 450) * 0.022
        h += 14 * L.gauss(x, z, 0, -790, 230)
        h += 5 * L.gauss(x, z, 0, -1250, 380)
        h += 12 * L.gauss(x, z, 400, 760, 230)
        // The west: hill country rising from Lamar, Mount Bonnell over the river, the greenbelt's hills to the south-west.
        let wf = smoothstep(-600, -980, x)
        if wf > 0 { h += (26 + 36 * Noise.fbm(x / 520, z / 520, octaves: 4, seed: 3)) * wf }
        h += 16 * smoothstep(600, 760, z) * smoothstep(-640, -820, x)
        h += 70 * L.gauss(x, z, bonnell.x, bonnell.y, 100)
        h += 3.5 * Noise.fbm(x / 260, z / 260, octaves: 3, seed: 7) * calm(x, z)
        // Level ground for Zilker, the airfield and the stadium's field.
        let zilker = L.rect(x, z, -605, -186, 478, 795, 70)
        if zilker > 0 { h = h + (10 + 1.2 * Noise.fbm(x / 120, z / 120, octaves: 2, seed: 5) - h) * zilker }
        let mueller = L.rect(x, z, 615, 1060, -1300, -1030, 60)
        if mueller > 0 { h = h + (24 - h) * mueller }
        let field = L.rect(x, z, 285, 355, -1250, -1110, 40)
        if field > 0 { h = h + (21 - h) * field }
        // Hills past the edge of the map close the view.
        let e = Swift.max(box.x0 - x, x - box.x1, box.z0 - z, z - box.z1)
        if e > 50 { h += smoothstep(50, 950, e) * (30 + 70 * (0.5 + 0.5 * Noise.fbm(x / 500, z / 500, octaves: 3, seed: 11))) }
        // I-35's decks come down to the ground on embankments at their north ends, as in Austin.
        if z < -950 && z > -1400 {
            let side = Swift.max(0, abs(x - 560) - 20) * 0.7
            if z > -1110 { h = Swift.max(h, 25 - (-950 - z) * 0.07 - side) }
            if z < -1150 { h = Swift.max(h, 32.5 - (-1150 - z) * 0.07 - side) }
        }
        // Barton Creek: shallow beside Lamar, a canyon with limestone walls from MoPac west.
        let c = L.distance(float2(x, z), creek)
        if c.d < 260 {
            let floor = 5.5 + Swift.max(0, c.along - 430) * 0.03
            let exits = Noise.value(c.along / 90, 0, seed: 21) > 0.35
            let slope: Float = exits ? 0.55 : 1.6 + 0.4 * Noise.value(c.along / 40, 3, seed: 23)
            let wd = c.d + 7 * Noise.value(c.along / 70, 1, seed: 22) + 2.5 * Noise.value(c.along / 17, x / 23 + z / 29, seed: 24)
            let out = wd - 14
            var canyon = floor + (out > 12 ? out : 3 * log(1 + exp(out / 3))) * slope
            if c.along < 470 { canyon = Swift.max(canyon, h - 3.5) }
            h = L.smin(h, canyon, 2)
        }
        // The river.
        let r = L.distance(float2(x, z), river)
        let w = L.riverHalfWidth(z)
        if r.d < w + 400 {
            let bed: Float
            if r.d < w {
                bed = L.waterLevel - 0.3 - Swift.min(4.7, (w - r.d) * 0.25)
            } else {
                bed = L.waterLevel - 0.3 + (r.d - w) * bankSlope(x, z)
            }
            h = L.smin(h, bed, 3)
        }
        // Barton Springs pool.
        let p = pool
        if x > p.x0 - 1 && x < p.x1 + 1 && z > p.z0 - 1 && z < p.z1 + 1 {
            let inPool = L.rect(x, z, p.x0, p.x1, p.z0, p.z1, 0.01)
            let shallow = smoothstep(p.x1 - 18, p.x1, x)
            let bed = p.level - 2.6 + 2.3 * shallow
            h = Swift.min(h, inPool > 0.5 ? bed : h)
        }
        return h
    }
}

// MARK: the compact map's own roads, bridges, streets and movement

extension AustinGenerator {
    func compactArterials() {
        road([float2(-600, -2048), float2(-600, 465)], width: 24, walk: 3)                  // Lamar, ending at Barton Springs Road
        road([float2(-255, 210), float2(-255, -2048)], width: 18, walk: 3)                  // Guadalupe
        road([float2(0, -640), float2(0, 2048)], width: 30, walk: 4)                         // Congress / South Congress
        road([float2(-170, 330), float2(-170, 2048)], width: 18, walk: 2)                   // South First
        road([float2(-800, 2048), float2(-800, -150)], width: 30, walk: 0)                  // MoPac, over the greenbelt and the river
        road([float2(170, -1040), float2(170, -2048)], width: 14, walk: 2)                  // Speedway
        road([float2(-600, 210), float2(2048, 210)], width: 24, walk: 3)                    // Cesar Chavez
        road([float2(-600, 465), float2(2048, 470)], width: 18, walk: 2)                    // Barton Springs Rd / Riverside
        road([float2(-1100, -1000), float2(2048, -1000)], width: 22, walk: 3)               // MLK
        road([float2(605, -300), float2(2048, -300)], width: 16, walk: 2)                   // East 7th
        road([float2(605, -640), float2(2048, -640)], width: 14, walk: 2)                   // East 12th
        road([float2(605, -830), float2(2048, -830)], width: 16, walk: 2)                   // Manor Road, under Mueller
        road([float2(-1100, -150), float2(-600, -150)], width: 14, walk: 2)                 // Enfield
        road([float2(-600, -664), float2(-800, -664)], width: 10, walk: 0)                  // up toward Mount Bonnell
    }

    func compactBridges(_ pz: (Float) -> Float) {
        bridge(x: 0, z: pz(0), width: 30)                   // Congress Avenue
        bridge(x: -170, z: pz(-170), width: 20)             // South First
        bridge(x: -600, z: pz(-600), width: 26)             // Lamar
        bridge(x: -520, z: pz(-520), width: 6, pedestrian: true)
        bridge(x: -800, z: pz(-800), width: 32)             // MoPac
        bridge(x: plan.railX, z: pz(plan.railX), width: 8, rail: true)
        bridge(x: 560, z: pz(560), width: 40)               // I-35
        // MoPac over Barton Creek.
        canyonBridge(x: -800, width: 32, from: 520, to: 780)
    }

    func compactNeighborhoods() {
        let districts: [District] = [
            District(x0: -1000, x1: -615, z0: -1262, z1: -1012, kind: .bungalows),    // Rosedale
            District(x0: -585, x1: -315, z0: -1262, z1: -1015, kind: .bungalows),     // Hyde Park's streets, west of campus
            District(x0: -1000, x1: -790, z0: -1000, z1: -770, kind: .mansions),      // Bonnell's north slope
            District(x0: -770, x1: -615, z0: -1000, z1: 90, kind: .ranch),            // Tarrytown
            District(x0: -620, x1: 520, z0: -995, z1: -910, kind: .mixed),            // north of the Capitol
            District(x0: -600, x1: -160, z0: -900, z1: -650, kind: .mixed),           // either side of the Capitol
            District(x0: 160, x1: 515, z0: -900, z1: -650, kind: .mixed),
            District(x0: 620, x1: 815, z0: -815, z1: 190, kind: .warehouses),         // East Austin by the railway
            District(x0: 845, x1: 1000, z0: -815, z1: 260, kind: .bungalows),         // East Austin
            District(x0: 620, x1: 1000, z0: -1062, z1: -842, kind: .apartments),      // Mueller's new streets
            District(x0: 200, x1: 1000, z0: 480, z1: 600, kind: .apartments),         // Riverside
            District(x0: 60, x1: 1000, z0: 600, z1: 798, kind: .bungalows),           // Travis Heights
            District(x0: -1000, x1: -815, z0: -20, z1: 545, kind: .mansions),         // West Lake Hills
            District(x0: -785, x1: -690, z0: 230, z1: 545, kind: .ranch),             // Barton Hills
        ]
        var r = SplitMix(808)
        for d in districts { district(d, r: &r) }
        pois.append(PointOfInterest(name: "East Side", center: float3(880, g(880, -330), -330), radius: 230, tier: 1))
        pois.append(PointOfInterest(name: "Hyde Park", center: float3(-450, g(-450, -1140), -1140), radius: 190, tier: 0))
        pois.append(PointOfInterest(name: "Tarrytown", center: float3(-690, g(-690, -420), -420), radius: 230, tier: 0))
        pois.append(PointOfInterest(name: "Travis Heights", center: float3(470, g(470, 700), 700), radius: 200, tier: 0))
        pois.append(PointOfInterest(name: "West Lake Hills", center: float3(-900, g(-900, 280), 280), radius: 220, tier: 1))
        pois.append(PointOfInterest(name: "Riverside", center: float3(650, g(650, 540), 540), radius: 200, tier: 0))
    }

    /// The ziplines (the cable helpers are `movement()`'s): the same as Austin's where the places are the same.
    func compactMovement(line: (float3, float3, Bool, Bool) -> Void, lineDown: (float3, float2, Bool, Bool) -> Void,
                         mast: (float3) -> Void, roofEnd: (float3) -> float3, groundEnd: (Float, Float) -> float3) {
        if towerRoofs.count >= 2 {
            let ra = roofEnd(towerRoofs[0] + float3(6, 0, 0)), rb = roofEnd(towerRoofs[1] + float3(-4, 0, 0))
            mast(ra)
            mast(rb)
            line(ra, rb, false, false)
            lineDown(roofEnd(towerRoofs[1] + float3(4, 0, 6)), float2(395, 240), false, true)
            lineDown(roofEnd(towerRoofs[0] + float3(-6, 0, -8)), float2(-200, 15), false, true)
        }
        lineDown(roofEnd(raineyRoof), float2(470, 130), false, true)
        // From the top of Mount Bonnell down over Tarrytown.
        lineDown(bonnellTop + float3(5, 4.5, 3), float2(-690, -460), false, false)
        lineDown(utDeck + float3(0, 3, 0.8), float2(0, -1100), false, false)
        lineDown(capitolDrumTop + float3(0, 3.5, 0), float2(0, -600), false, false)
        lineDown(roofEnd(muellerTower + float3(2, 0, 2)), float2(890, -1220), false, true)
        // Across the lake from Auditorium Shores to the north bank.
        line(groundEnd(-300, 445) + float3(0, 9, 0), groundEnd(-300, 200), true, true)
        // Rim to rim across the greenbelt, beside the MoPac bridge.
        lineDown(groundEnd(-880, 572), float2(-900, 712), true, false)
        // Zilker's lawn down to the springs.
        line(groundEnd(-296, 525), groundEnd(-416, 712), true, true)
    }
}
