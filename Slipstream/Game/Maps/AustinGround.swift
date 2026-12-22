import Foundation
import simd

// The shape of Austin's land, on the whole city and on Austin Compact.
//
// It is made in four steps, each a pure function of the plan, so every Mac in a match builds the same ground:
//
// 1. `AustinRelief`: the big, smooth forms. The city lies in a valley, the river along the bottom of it. Congress climbs
//    27 m from the lake to a brow at Sixth Street, dips, climbs 33 m more to the Capitol on its hill, and past the campus
//    goes on up to Hyde Park, 90 m over the lake. The cross streets fall away west to Shoal Creek and east to Waller
//    Creek and the interstate. East Austin is a ridge over the interstate and, past the railway, one long hillside to a
//    crest 110 m high; the south-east has another. South Congress goes up over three hills, each higher, to 106 m,
//    between Bouldin and Blunn creeks; Tarrytown and Barton Hills climb from Lamar to an escarpment by MoPac; the west is
//    hill country, with Mount Bonnell a long ridge over the river. Past the edge of the map ranges of hills, 200 to 300 m
//    high, stand all round, open only where the river and Barton Creek come and go.
//    The hills north to south go up in steps, a block at a time: two rows of lots nearly level, then one 13 or 14 m up,
//    which is as steep as the cross streets go. (So the heights in the profiles below are given at the rows' streets.)
// 2. `AustinFeatures`: what is sharper than a street: the neighbourhoods' rows of lots stepped down those hillsides, with
//    a bank or a garden wall between them, or a bluff of bare rock where the step is two or three storeys; the bluff over
//    Riverside; the creeks' draws through the grid, level lawns and pads, knolls in the parks.
// 3. `AustinGrading`: every street is cut and filled into that along its own line, taken from the smooth forms and held
//    to a grade that can be driven, level from kerb to kerb, meeting the streets it crosses at one height. What is left
//    between a street and the land beside it is a bank: a cutting, or an embankment across a creek's draw.
// 4. The plan's `carve`: the interstate's ramps, Barton Creek's canyon, the river and Barton Springs (`AustinLand`).

/// A smooth line through given points that never overshoots them (a monotone cubic), level past its ends.
struct LandProfile {
    let x: [Float], y: [Float], m: [Float]

    init(_ p: [(Float, Float)]) {
        x = p.map { $0.0 }
        y = p.map { $0.1 }
        let n = p.count
        let d = (0..<(n - 1)).map { (p[$0 + 1].1 - p[$0].1) / (p[$0 + 1].0 - p[$0].0) }
        var m = [Float](repeating: 0, count: n)
        m[0] = d[0]
        m[n - 1] = d[n - 2]
        for i in 1..<Swift.max(n - 1, 1) where d[i - 1] * d[i] > 0 {
            let h0 = p[i].0 - p[i - 1].0, h1 = p[i + 1].0 - p[i].0
            let w1 = 2 * h1 + h0, w2 = h1 + 2 * h0
            m[i] = (w1 + w2) / (w1 / d[i - 1] + w2 / d[i])
        }
        self.m = m
    }

    func callAsFunction(_ q: Float) -> Float {
        let n = x.count
        if q <= x[0] { return y[0] }
        if q >= x[n - 1] { return y[n - 1] }
        var i = 0
        while x[i + 1] <= q { i += 1 }
        let h = x[i + 1] - x[i], t = (q - x[i]) / h, u = 1 - t
        let a = y[i] * (1 + 2 * t) * u * u + h * m[i] * t * u * u
        return a + y[i + 1] * t * t * (3 - 2 * t) + h * m[i + 1] * t * t * (t - 1)
    }
}

/// The big, smooth forms of the land: what the streets run over.
enum AustinRelief {
    // Heights north to south (z): Congress Avenue and the hills it runs over; Shoal Creek's valley, by Lamar; Waller
    // Creek's, by the interstate; South Congress and the creeks either side of it; Pleasant Valley; the railway.
    static let congress = LandProfile([(-2048, 96), (-1952, 102), (-1856, 107), (-1760, 98), (-1664, 84), (-1568, 71), (-1430, 62), (-1320, 60),
                                       (-1225, 61), (-1170, 59), (-1060, 46), (-1000, 43), (-930, 50), (-860, 63), (-790, 66), (-735, 65),
                                       (-640, 56), (-555, 45), (-470, 35), (-385, 32.5), (-300, 38), (-215, 43), (-130, 41.5), (-45, 34), (40, 25),
                                       (125, 18), (200, 15.8), (300, 15.4)])
    static let shoal = LandProfile([(-2048, 64), (-1650, 49), (-1400, 38), (-1250, 32.5), (-1000, 27.5), (-640, 23), (-300, 19.5), (0, 17),
                                    (200, 15.8), (300, 15.4)])
    static let waller = LandProfile([(-2048, 60), (-1650, 43), (-1400, 31), (-1250, 25), (-950, 19), (-640, 18.2), (-300, 17.4), (0, 16.6),
                                     (200, 15.8), (300, 15.4)])
    /// Across downtown, how much of the way up from the creeks to Congress's own height each street is.
    static let acrossWest = LandProfile([(-600, 0), (-510, 0.13), (-425, 0.42), (-340, 0.72), (-255, 0.74), (-170, 0.86), (-85, 0.98), (0, 1)])
    static let acrossEast = LandProfile([(0, 1), (85, 0.95), (170, 0.80), (255, 0.68), (340, 0.47), (425, 0.22), (515, 0)])
    static let soco = LandProfile([(300, 15.4), (480, 15.8), (530, 20), (620, 33), (710, 46), (770, 52), (840, 50), (930, 45), (990, 46), (1080, 58),
                                   (1180, 71), (1250, 78), (1340, 76), (1440, 72), (1500, 74), (1610, 88), (1720, 101), (1800, 106), (1900, 104),
                                   (2048, 100)])
    static let bouldin = LandProfile([(300, 15.4), (480, 15.4), (700, 22), (900, 32), (1200, 47), (1500, 60), (1800, 75), (2048, 86)])
    static let blunn = LandProfile([(300, 15.4), (470, 15.4), (560, 17.5), (700, 24), (900, 33), (1200, 48), (1500, 60), (1800, 75), (2048, 86)])
    static let pleasant = LandProfile([(300, 15.4), (480, 15.6), (700, 22), (1000, 31), (1300, 41), (1600, 52), (1900, 63), (2048, 68)])
    static let railFull = LandProfile([(-2048, 48), (-1700, 41), (-1500, 38), (-1150, 34), (-1000, 29.5), (-740, 22.5), (-60, 22.5), (210, 18.8),
                                       (300, 18.5), (480, 18.5), (700, 23.5), (1200, 37.5), (1700, 51.5), (2048, 61)])
    // (Compact's railway climbs with the whole of its East Side, a hillside over the interstate.)
    static let railCompact = LandProfile([(-2048, 46), (-1300, 40), (-1000, 41), (-780, 42), (-560, 39), (-360, 33.5), (-120, 26.5), (80, 20.5), (210, 18.8),
                                          (300, 18.5), (480, 18.5), (560, 20), (700, 23.5), (900, 28), (2048, 44)])
    // How high each of the hills stands, north to south, with the saddles the crossing streets take between them. East
    // Austin has a ridge over the interstate and, past the railway, one great hill; so has the south-east. Tarrytown and
    // Barton Hills climb from Lamar to the escarpment by MoPac, and Bouldin and Travis Heights look down on their creeks.
    static let ridge1 = LandProfile([(-2048, 8), (-1952, 16), (-1856, 30), (-1760, 33), (-1664, 19), (-1568, 11), (-1472, 14), (-1376, 28), (-1280, 31),
                                     (-1184, 17), (-1088, 11), (-935, 23), (-805, 33), (-675, 17), (-545, 19), (-415, 34), (-285, 18), (-155, 33), (-25, 31),
                                     (105, 14), (200, 5), (300, 2)])
    static let eastHill = LandProfile([(-2048, 54), (-1952, 62), (-1856, 55), (-1760, 41), (-1664, 27), (-1568, 16), (-1080, 10), (-952, 27),
                                       (-856, 41), (-760, 45), (-664, 59), (-568, 73), (-472, 87), (-376, 90), (-280, 77), (-184, 72), (-88, 58),
                                       (8, 44), (104, 30), (200, 16), (300, 4)])
    static let tarry = LandProfile([(-2048, 40), (-1902, 46), (-1806, 44), (-1710, 30), (-1614, 28), (-1518, 42), (-1422, 55), (-1326, 52), (-1230, 38),
                                    (-1134, 34), (-1040, 36), (-952, 39), (-856, 53), (-760, 57), (-664, 43), (-568, 45), (-472, 31), (-376, 33), (-280, 35),
                                    (-184, 21), (-88, 18), (8, 6), (104, 1), (190, 0)])
    static let ridgeBouldin = LandProfile([(478, 0), (538, 4), (634, 16), (730, 19), (826, 30), (922, 29), (1018, 16), (1114, 14), (1210, 25),
                                           (1306, 28), (1402, 16), (1498, 14), (1594, 25), (1690, 28), (1786, 16), (1882, 17), (1978, 28),
                                           (2048, 26)])
    static let bartonHills = LandProfile([(990, 0), (1048, 2), (1144, 15), (1240, 18), (1336, 32), (1432, 36), (1528, 23), (1624, 21), (1720, 35),
                                          (1816, 45), (1912, 42), (2048, 36)])
    static let ridgeTravis = LandProfile([(478, 0), (528, 2), (648, 15), (744, 25), (840, 24), (936, 12), (1032, 13), (1128, 23), (1224, 26),
                                          (1320, 16), (1416, 8), (1512, 18), (1608, 27), (1704, 26), (1800, 14), (1896, 17), (1992, 13), (2048, 16)])
    static let ridge4 = LandProfile([(478, 0), (528, 2), (648, 16), (744, 28), (840, 28), (936, 15), (1032, 13), (1128, 24), (1224, 30), (1320, 21),
                                     (1416, 11), (1512, 14), (1608, 25), (1704, 30), (1800, 20), (1896, 16), (1992, 25), (2048, 25)])
    static let southEastHill = LandProfile([(478, 0), (528, 2), (624, 14), (720, 25), (816, 27), (912, 38), (1008, 42), (1104, 53), (1200, 60),
                                            (1296, 55), (1392, 51), (1488, 39), (1584, 27), (1680, 30), (1776, 41), (1872, 51), (1968, 49),
                                            (2048, 45)])
    // Austin Compact's: there the East Side is one long hillside, the railway half way up it.
    static let compactEast = LandProfile([(-2048, 6), (-1000, 3), (-750, 13), (-620, 3), (-490, 14), (-360, 3), (-230, 5), (-100, 17), (30, 16), (160, 4),
                                          (300, 1)])
    static let compactFarEast = LandProfile([(-2048, 20), (-1000, 14), (-767, 27), (-671, 14), (-575, 16), (-479, 29), (-383, 31), (-287, 18), (-191, 20),
                                             (-95, 33), (1, 31), (97, 18), (193, 7), (300, 2)])
    static let compactTarry = LandProfile([(-2048, 14), (-1310, 14), (-1214, 14), (-1118, 26), (-1030, 20), (-952, 14), (-856, 25), (-760, 27), (-664, 14),
                                           (-568, 13), (-472, 26), (-376, 28), (-280, 16), (-184, 18), (-88, 8), (8, 3), (110, 0)])
    /// Where the airfield is level: Mueller, and how wide the slopes down to it are.
    static let airfield: Float = 36, airfieldCompact: Float = 40

    /// 0 to 1 from `a` to `b` (either way round) as a hillside climbs: rounded at the foot and at the brow, one even
    /// slope between, so it is no steeper anywhere than it must be.
    @inline(__always) static func climb(_ a: Float, _ b: Float, _ x: Float) -> Float {
        let t = simd_clamp((x - a) / (b - a), 0, 1), r: Float = 0.2, k = 1 / (2 * r * (1 - r))
        return t < r ? k * t * t : t > 1 - r ? 1 - k * (1 - t) * (1 - t) : (t - r * 0.5) / (1 - r)
    }

    /// 0 at `a` and at `b`, 1 at `c` between them: a ridge's cross-section.
    @inline(__always) static func hump(_ x: Float, _ a: Float, _ c: Float, _ b: Float) -> Float {
        x <= a || x >= b ? 0 : x < c ? climb(a, c, x) : climb(b, c, x)
    }

    /// A noise along one line, `size` metres to a step.
    @inline(__always) static func wander(_ z: Float, _ amount: Float, _ size: Float, _ at: Float, _ seed: Int32) -> Float {
        amount * Noise.value(z / size, at, seed: seed)
    }

    /// Everything about one line of latitude, worked out once for all the points on it.
    struct Row {
        let z: Float
        let compact: Bool
        let north: Bool
        // The middle's crest and its valleys to the west and the east (Congress, Shoal and Waller north of the river;
        // South Congress, Bouldin and Blunn south of it).
        var crest: Float = 0, west: Float = 0, east: Float = 0, rail: Float = 0, vale: Float = 0
        // Ridges: how high, and where their crests (or the creeks between them) are.
        var h0: Float = 0, h1: Float = 0, h2: Float = 0, h3: Float = 0, w0: Float = 0
        var c0: Float = 0, c1: Float = 0, c2: Float = 0, c3: Float = 0, k: Float = 0, open: Float = 0

        /// The river and the creek: a row's own copies where rows are filled side by side (`own`), or every core would be
        /// counting references to the same two arrays, which takes seconds over the whole land.
        let river: [float2], creek: [float2]

        init(_ z: Float, compact c: Bool, own: Bool = false) {
            self.z = z
            compact = c
            let wet = c ? AustinCompactLand.river : AustinLand.fullRiver, dry = c ? AustinCompactLand.creek : AustinLand.fullCreek
            river = own ? wet.map { $0 } : wet
            creek = own ? dry.map { $0 } : dry
            north = z < 335
            rail = c ? AustinRelief.railCompact(z) : AustinRelief.railFull(z)
            if north {
                crest = AustinRelief.congress(z)
                open = smoothstep(-1330, -1480, z)
                west = AustinRelief.shoal(z)
                east = AustinRelief.waller(z)
                if c {
                    h0 = AustinRelief.compactTarry(z)
                    h1 = AustinRelief.compactEast(z)
                    c1 = 716 + wander(z, 12, 300, 49.32, 36)
                    h2 = AustinRelief.compactFarEast(z)
                } else {
                    h0 = AustinRelief.tarry(z)
                    h1 = AustinRelief.ridge1(z)
                    c1 = 812 + wander(z, 30, 420, 49.32, 36)
                    h2 = AustinRelief.eastHill(z)
                    c2 = 1700 + wander(z, 45, 420, 52.06, 38)
                }
            } else {
                crest = AustinRelief.soco(z)
                west = AustinRelief.bouldin(z)
                east = AustinRelief.blunn(z)
                vale = AustinRelief.pleasant(z)
                c0 = -330 + wander(z, 35, 420, 71.24, 52)
                k = 235 + wander(z, 28, 420, 79.46, 58)
                h0 = AustinRelief.ridgeBouldin(z)
                h1 = AustinRelief.ridgeTravis(z)
                c1 = 400 + wander(z, 20, 420, 82.2, 60)
                h2 = AustinRelief.ridge4(z)
                h3 = AustinRelief.southEastHill(z)
                w0 = AustinRelief.bartonHills(z)
                if !c {
                    c2 = 800 + wander(z, 35, 420, 87.68, 64)
                    c3 = 1700 + wander(z, 45, 420, 90.42, 66)
                }
            }
        }

        /// The land before the hills in the west and the rolling of the ground.
        @inline(__always) func city(_ x: Float) -> Float {
            let R = AustinRelief.self
            if north {
                if x > 600 {
                    // (Compact's hillside goes on climbing past the edge of the game.)
                    if compact { return east + (rail - east) * smoothstep(606, 822, x) + h1 * R.hump(x, 606, c1, 822) + h2 * R.climb(840, 1012, x) }
                    let floor = x < 1050 ? east + (rail - east) * smoothstep(610, 1050, x) : rail + 4 * smoothstep(1100, 1900, x)
                    return floor + h1 * R.hump(x, 604, c1, 1038) + h2 * R.hump(x, 1062, c2, 2500)
                }
                // (Past the campus, all the way across in one slope each side.)
                if x >= 0 { return east + (crest - east) * (R.acrossEast(x) + (R.climb(515, 0, x) - R.acrossEast(x)) * open) }
                if x >= -600 { return west + (crest - west) * (R.acrossWest(x) + (R.climb(-600, 0, x) - R.acrossWest(x)) * open) }
                // (Compact's is a bluff over the river: from Lamar up to a brow by MoPac.)
                if compact { return west + h0 * R.climb(-608, -776, x) }
                return west + h0 * R.climb(-607, -1120, x) * (1 - 0.65 * smoothstep(-1150, -1420, x))
            }
            if x < 0 {
                let h = west + (crest - west) * R.climb(c0, -28, x) + h0 * R.climb(c0, -520, x)
                return compact || x > -620 ? h : h + w0 * R.climb(-620, -1110, x) * (1 - 0.65 * smoothstep(-1150, -1420, x))
            }
            if x < k { return east + (crest - east) * R.climb(k, 28, x) }
            if x < 556 { return east + h1 * R.hump(x, k, c1, 556) }
            if compact {
                if x < 822 { return east + (rail - east) * smoothstep(566, 820, x) + 0.6 * h2 * R.hump(x, 566, 700, 822) }
                return rail + 0.72 * h3 * R.climb(840, 1000, x)
            }
            if x < 1050 { return east + (rail - east) * smoothstep(560, 1050, x) + h2 * R.hump(x, 566, c2, 1038) }
            return rail + (vale - rail) * smoothstep(1060, 1500, x) + h3 * R.hump(x, 1062, c3, 2500)
        }

        /// The land's height there.
        func height(_ x: Float) -> Float {
            let L = AustinLand.self
            var h = city(x)
            // Rolling ground, though not downtown nor where something level or straight is.
            var core = L.rect(x, z, -600, 600, -1330, 460, 130)
            if compact {
                core = Swift.max(core, L.rect(x, z, 615, 1060, -1300, -1030, 60), L.rect(x, z, -660, -186, 470, 800, 50))
                core = Swift.max(core, L.rect(x, z, 820, 840, -2048, 2048, 30), L.rect(x, z, -60, 60, 300, 2048, 60) * 0.8)
                if core < 1 { h += 6 * Noise.fbm(x / 260 + 0.31 * z / 260, z / 260 - 0.27 * x / 260, octaves: 2, seed: 71) * (1 - core) }
            } else {
                core = Swift.max(core, L.rect(x, z, 880, 1850, -1700, -1100, 130), L.rect(x, z, -1200, -560, 360, 1000, 60))
                core = Swift.max(core, L.rect(x, z, 1040, 1060, -2048, 2048, 30), L.rect(x, z, -60, 60, 300, 2048, 60) * 0.8)
                if core < 1 { h += 9 * Noise.fbm(x / 330 + 0.31 * z / 330, z / 330 - 0.27 * x / 330, octaves: 2, seed: 71) * (1 - core) }
            }
            // The hill country in the west, and Mount Bonnell: a long ridge, its river side a cliff.
            if compact {
                let wf = smoothstep(-812, -1080, x)
                if wf > 0 {
                    let (r, k) = AustinRelief.ridges(x / 0.7, z / 0.7)
                    // (Lower round Mount Bonnell, so that it stands clear with its lookout at the very top.)
                    h += (20 + (42 * r + 18 * k) * (1 - 0.85 * AustinRelief.gauss(x + 900, z + 620, 130, 170))) * wf
                }
                h += 16 * smoothstep(600, 760, z) * smoothstep(-700, -840, x)
                h += 82 * AustinRelief.gauss(x + 900, z + 620, x < -900 ? 75 : 60, 120)
            } else {
                let wf = smoothstep(-1165, -1640, x)
                if wf > 0 {
                    let (r, k) = AustinRelief.ridges(x, z)
                    h += (28 + (58 * r + 24 * k) * (1 - 0.85 * AustinRelief.gauss(x + 1560, z + 820, 190, 260))) * wf
                }
                h += 104 * AustinRelief.gauss(x + 1560, z + 850, x < -1560 ? 95 : 105, z < -850 ? 160 : 235)
            }
            // Past the edge of the map the ground climbs into ranges of hills that close the view all round, the highest
            // in the west.
            let e: Float, near: Float, far: Float
            if compact {
                let b = AustinCompactLand.box
                (e, near, far) = (Swift.max(b.x0 - x, x - b.x1, b.z0 - z, z - b.z1), 40, 560)
            } else {
                (e, near, far) = (Swift.max(abs(x), abs(z)), 1930, 2700)
            }
            if e > near {
                let r = 1 - abs(Noise.fbm(x / 820 + 7.3, z / 700 - 3.1, octaves: 3, seed: 11)) * 1.9, k = Noise.fbm(x / 360, z / 360, octaves: 2, seed: 13)
                let west = smoothstep(200, -1500, x)
                // (The river and Barton Creek come and go through wide valleys between them.)
                let q = float2(x, z), river = L.distance(q, self.river).d
                let creek = L.distance(q, self.creek).d
                h += smoothstep(near, far, e) * smoothstep(90, 850, river) * smoothstep(40, 600, creek)
                    * Swift.max(30, 62 + 30 * west + (112 + 50 * west) * r + 38 * k)
            }
            // The airfield.
            return compact ? AustinRelief.level(h, x, z, (622, 1060, -1300, -1030), 44, AustinRelief.airfieldCompact)
                : AustinRelief.level(h, x, z, (880, 1850, -1700, -1100), 150, AustinRelief.airfield)
        }
    }

    @inline(__always) static func gauss(_ dx: Float, _ dz: Float, _ sx: Float, _ sz: Float) -> Float {
        exp(-(dx * dx / (2 * sx * sx) + dz * dz / (2 * sz * sz)))
    }

    /// The hill country's long ridges, and the hollows across them.
    @inline(__always) static func ridges(_ x: Float, _ z: Float) -> (Float, Float) {
        let u = x * 0.94 + z * 0.34, v = -x * 0.34 + z * 0.94
        return (1 - abs(Noise.fbm(u / 620, v / 760, octaves: 3, seed: 61)) * 1.7, Noise.fbm(u / 300, v / 300, octaves: 2, seed: 63))
    }

    /// Level at `y` inside a rectangle, sloping to the land round it over `feather`, its edge wandering out by up to `lobes`.
    @inline(__always) static func level(_ h: Float, _ x: Float, _ z: Float, _ r: (x0: Float, x1: Float, z0: Float, z1: Float), _ feather: Float,
                                        _ y: Float, lobes: Float = 0) -> Float {
        let dx = Swift.max(r.x0 - x, x - r.x1, 0), dz = Swift.max(r.z0 - z, z - r.z1, 0)
        var d = (dx * dx + dz * dz).squareRoot()
        if d >= feather + lobes { return h }
        if lobes > 0 { d = Swift.max(0, d - lobes * (0.5 + 0.5 * Noise.value(x / 45, z / 45, seed: 85))) }
        return h + (y - h) * (1 - smoothstep(0, feather, d))
    }

    /// The land at a point.
    static func height(_ x: Float, _ z: Float, compact: Bool) -> Float { Row(z, compact: compact).height(x) }
}

/// What the land has that is sharper than a street can follow.
struct AustinFeatures {
    /// A creek's draw: its line from the head down, half its floor's width, how deep it is cut, how steep its sides are.
    struct Draw {
        var points: [float2]
        var floor: Float
        var depth: Float
        var wall: Float
        var lo: float2, hi: float2

        init(_ p: [float2], floor: Float, depth: Float, wall: Float) {
            points = p
            self.floor = floor
            self.depth = depth
            self.wall = wall
            lo = p.reduce(p[0]) { simd_min($0, $1) } - float2(40, 30)
            hi = p.reduce(p[0]) { simd_max($0, $1) } + float2(40, 30)
        }
    }

    /// Shoal Creek and Waller Creek down either side of downtown, one block at a time between the streets' embankments;
    /// Blunn Creek and Bouldin Creek down to the south bank.
    static func draws(compact: Bool) -> [Draw] {
        var d = [
            Draw([float2(-566, -905), float2(-574, -760), float2(-562, -600), float2(-572, -430), float2(-561, -260), float2(-570, -90), float2(-560, 60),
                  float2(-568, 190), float2(-556, 300)], floor: 4, depth: 5.5, wall: 0.55),
            Draw([float2(498, -905), float2(486, -760), float2(497, -600), float2(488, -430), float2(498, -260), float2(487, -90), float2(497, 60),
                  float2(488, 190), float2(492, 330)], floor: 4, depth: 5, wall: 0.55),
        ]
        d.append(Draw([compact ? float2(236, 1100) : float2(232, 1400), compact ? float2(240, 960) : float2(250, 1150), float2(226, 900), float2(240, 740),
                       float2(228, 600), float2(236, 470), float2(232, 400)], floor: 4, depth: 5, wall: 0.55))
        if !compact {
            d.append(Draw([float2(-330, 1750), float2(-318, 1500), float2(-342, 1250), float2(-322, 1000), float2(-338, 760), float2(-326, 560),
                           float2(-335, 400)], floor: 4, depth: 5, wall: 0.55))
        }
        return d
    }

    /// Knolls in the parks: where, how high, how wide.
    static func knolls(compact: Bool) -> [(at: float2, height: Float, width: Float)] {
        compact ? [(float2(-215, 437), 4, 15), (float2(-330, 500), 8, 26), (float2(-230, 650), 8, 26), (float2(-560, 600), 6, 20)]
            : [(float2(-215, 437), 4, 15), (float2(-690, 900), 17, 42), (float2(-1060, 560), 15, 40), (float2(-760, 480), 6, 22),
               (float2(-1050, 940), 11, 32), (float2(-700, 700), 7, 22)]
    }

    /// The great lawn of Zilker Park.
    @inline(__always) static func lawn(_ h: Float, _ x: Float, _ z: Float, compact: Bool) -> Float {
        let y = 10 + 1.2 * Noise.fbm(x / 120, z / 120, octaves: 2, seed: 5)
        return compact ? AustinRelief.level(h, x, z, (-600, -206, 478, 780), 34, y, lobes: 14)
            : AustinRelief.level(h, x, z, (-1100, -650, 435, 942), 44, y, lobes: 18)
    }

    /// Stair-stepped hillsides, as the limestone beds weather out: a broad tread and a short steep riser to each `step`.
    @inline(__always) static func bench(_ h: Float, step: Float, amount: Float) -> Float {
        let k = h / step, f = k - k.rounded(.down)
        let g: Float = f < 0.66 ? f * (0.30 / 0.66) : 0.30 + (f - 0.66) * (0.70 / 0.34)
        return h + ((k.rounded(.down) + g) * step - h) * amount
    }

    /// A neighbourhood's rows of lots, each nearly level with the street through it: what the land is along each street.
    struct Rows {
        let x0: Float, x1: Float, z0: Float, z1: Float
        let pitch: Float, flat: Float, keep: Float
        /// Half as wide as a bluff between two rows is.
        let bluff: Float
        let walled: Bool
        let count: Int
        /// How high each street is, every two metres from `x0`.
        let line: [[Float]]
    }

    /// The bluff over Riverside: from the foot of Travis Heights the ground falls sheer to the flats by the lake, which
    /// are as high as the street along them. How high that is, every two metres.
    static let bluffZ: Float = 580
    let flats: [Float]
    let flatsX: [(Float, Float)]

    let compact: Bool
    let rows: [Rows]
    let draws: [Draw]
    let knolls: [(at: float2, height: Float, width: Float)]

    init(compact c: Bool, districts: [(AustinGenerator.District, [AustinGrading.Street])]) {
        compact = c
        draws = AustinFeatures.draws(compact: c)
        let along = AustinRelief.Row(528, compact: c)
        flats = (0...1000).map { along.height(Float($0) * 2) }
        flatsX = c ? [(62, 546), (606, 818), (842, 1000)] : [(62, 546), (582, 1036), (1064, 1484), (1516, 1990)]
        knolls = AustinFeatures.knolls(compact: c)
        rows = districts.compactMap { d, streets in
            guard d.kind != .mixed, !streets.isEmpty else { return nil }
            let pitch = AustinGenerator.rowPitch(d.kind)
            let n = Int((d.x1 - d.x0) / 2) + 2
            return Rows(x0: d.x0, x1: d.x1, z0: d.z0, z1: d.z1, pitch: pitch, flat: pitch * 0.5 - (d.kind == .mansions ? 35 : d.kind == .warehouses ? 13 : 9),
                        keep: d.kind == .mansions ? 0.3 : 0.22, bluff: d.kind == .mansions ? 35 : d.kind == .warehouses ? 5.5 : 4.5, walled: d.kind != .mansions, count: streets.count, line: streets.map { r in (0..<n).map { r.y(Float($0) * 2) } })
        }
    }

    /// Copies of all of it that one line of latitude goes through, for that row alone (see `AustinRelief.Row.river`).
    func along(_ z: Float) -> AustinFeatures { AustinFeatures(self, along: z) }

    private init(_ o: AustinFeatures, along z: Float) {
        compact = o.compact
        flats = z > 500 && z < 615 ? o.flats.map { $0 } : []
        flatsX = o.flatsX.map { $0 }
        knolls = o.knolls.map { $0 }
        draws = o.draws.filter { z > $0.lo.y && z < $0.hi.y }.map {
            var d = $0
            d.points = d.points.map { $0 }
            return d
        }
        rows = o.rows.filter { z >= $0.z0 && z <= $0.z1 }.map {
            Rows(x0: $0.x0, x1: $0.x1, z0: $0.z0, z1: $0.z1, pitch: $0.pitch, flat: $0.flat, keep: $0.keep, bluff: $0.bluff, walled: $0.walled,
                 count: $0.count, line: $0.line.map { $0.map { $0 } })
        }
    }

    /// The land at (x, z) with everything in it but the streets, from its smooth height there. `near` is the rows of
    /// lots this line of latitude goes through.
    func height(_ x: Float, _ z: Float, smooth s: Float, near: [Rows]) -> Float {
        var h = s
        for r in near where x >= r.x0 && x <= r.x1 {
            let k = Swift.min(Swift.max(Int((z - r.z0) / r.pitch), 0), r.count - 1)
            let from = z - (r.z0 + r.pitch * (Float(k) + 0.5)), dz = abs(from)
            let f = (x - r.x0) / 2, i = Int(f)
            let street = r.line[k][i] + (r.line[k][i + 1] - r.line[k][i]) * (f - Float(i))
            // Where the row behind is a storey or less up or down, the back gardens meet at a wall here and there
            // (`AustinGenerator.gardenWalls`), and are level right up to it.
            // (Where it is two storeys and more, they are the foot and the brow of a bluff.)
            var edge: Float = 0, flat = r.flat
            let next = from > 0 ? k + 1 : k - 1
            if next >= 0, next < r.count, r.walled {
                let other = r.line[next][i] + (r.line[next][i + 1] - r.line[next][i]) * (f - Float(i)), step = abs(other - street) * (1 - r.keep)
                flat += (r.pitch * 0.5 - r.bluff - r.flat) * smoothstep(5.5, 8.5, step)
                edge = smoothstep(1.0, 1.4, step) * (1 - smoothstep(2.9, 3.4, step)) * smoothstep(-0.1, 0.12, Noise.value(x / 34, Float(Swift.max(k, next)) * 7.3 + r.z0 / 50, seed: 93))
            }
            let half = r.pitch * 0.5
            let amount = smoothstep(0, 18, Swift.min(x - r.x0, r.x1 - x)) * smoothstep(0, 12, Swift.min(z - r.z0, r.z1 - z))
                * (1 - smoothstep(flat + (half - 0.5 - flat) * edge, half + 4 * edge, dz))
            h += (street + r.keep * (s - street) - s) * amount
        }
        let benched: Float = compact ? smoothstep(-840, -960, x) : smoothstep(-1190, -1420, x)
        if benched > 0 { h = AustinFeatures.bench(h, step: 7.5, amount: 0.5 * benched) }
        if z > 500, z < 615, x > 62, x < 1990 {
            for f in flatsX where x > f.0 && x < f.1 {
                let i = Int(x / 2), low = flats[i] + (flats[i + 1] - flats[i]) * (x / 2 - Float(i))
                let foot = AustinFeatures.bluffZ + 6 * Noise.value(x / 38, 3.7, seed: 89), over = z - foot
                let face = low + (over < 0 ? 0 : 1.35 * over)
                h -= Swift.max(0, h - face) * smoothstep(0, 16, Swift.min(x - f.0, f.1 - x))
            }
        }
        for d in draws where x > d.lo.x && x < d.hi.x && z > d.lo.y && z < d.hi.y {
            let (dist, along) = AustinLand.distance(float2(x, z), d.points)
            let out = Swift.max(dist + 2.5 * Noise.value(x / 14, z / 14, seed: 87) - d.floor, 0)
            h = AustinLand.smin(h, s - d.depth * smoothstep(0, 70, along) + out * d.wall, 1.2)
        }
        h = AustinFeatures.lawn(h, x, z, compact: compact)
        // The stadium's field in the side of the campus's hill, the Capitol's terrace, the Tower's.
        h = AustinRelief.level(h, x, z, (250, 388, -1275, -1105), 38, 24)
        h = AustinRelief.level(h, x, z, (-68, 68, -852, -762), 34, 65.5)
        h = AustinRelief.level(h, x, z, (-52, 52, -1240, -1181), 22, 59.5)
        for k in knolls {
            let d = float2(x, z) - k.at
            if abs(d.x) < k.width * 4 && abs(d.y) < k.width * 4 { h += k.height * AustinRelief.gauss(d.x, d.y, k.width, k.width) }
        }
        return h
    }
}

/// The streets, cut and filled into the land.
final class AustinGrading {
    /// A street, its line, and its height along it.
    final class Street {
        let points: [float2]
        /// How far along it each of its points is.
        let run: [Float]
        let length: Float
        /// Half its width, its pavements with it: level across so far.
        let half: Float
        let step: Float
        /// How much its height counts for where it meets another, and the steepest it goes.
        let weight: Float
        let grade: Float
        /// The land along it (`natural`; `land` is what it is to follow), and its own height, every `step`.
        let natural: [Float]
        var land: [Float]
        var height: [Float]
        /// Where other streets cross it: how far along it, which, how far along that.
        var crossings: [(at: Float, other: Int, along: Float)] = []
        /// The crossings near each eight metres of it, once every street is settled.
        var near: [[(at: Float, other: Street, base: Float)]] = []
        /// Whether the land beside it moves with it.
        var leads = true
        /// Where a creek goes under it: how far along it.
        var culverts: [Float] = []
        /// Heights it must be at: a bridge's ends.
        var pins: [(at: Float, y: Float)] = []
        let deepest: Float

        init(_ p: [float2], width: Float, walk: Float, weight: Float, grade: Float, deepest: Float, land f: (float2) -> Float) {
            points = p
            var r: [Float] = [0]
            for i in 1..<p.count { r.append(r[i - 1] + simd_length(p[i] - p[i - 1])) }
            run = r
            length = r[r.count - 1]
            half = width * 0.5 + walk + 0.5
            self.weight = weight
            self.grade = grade
            self.deepest = deepest
            let n = Int(length / 4) + 2
            step = length / Float(n - 1)
            var h: [Float] = []
            for i in 0..<n {
                let s = Float(i) * step
                var k = 0
                while k < p.count - 2 && s > r[k + 1] { k += 1 }
                h.append(f(p[k] + (p[k + 1] - p[k]) * ((s - r[k]) / (r[k + 1] - r[k]))))
            }
            natural = h
            land = h
            height = h
        }

        /// A copy sharing nothing with it, for one core to work from (see `AustinRelief.Row.river`).
        init(own o: Street) {
            points = o.points.map { $0 }
            run = o.run.map { $0 }
            (length, half, step, weight, grade, deepest) = (o.length, o.half, o.step, o.weight, o.grade, o.deepest)
            natural = o.natural.map { $0 }
            height = o.height.map { $0 }
            land = []
            crossings = o.crossings.map { $0 }
            leads = o.leads
            culverts = o.culverts.map { $0 }
        }

        @inline(__always) func y(_ s: Float) -> Float {
            let f = simd_clamp(s / step, 0, Float(height.count - 1) - 0.001), i = Int(f)
            return height[i] + (height[i + 1] - height[i]) * (f - Float(i))
        }

        /// How far it is cut (below 0) or filled there.
        @inline(__always) func moved(_ s: Float) -> Float {
            let f = simd_clamp(s / step, 0, Float(height.count - 1) - 0.001), i = Int(f)
            let a = height[i] - natural[i], b = height[i + 1] - natural[i + 1]
            return a + (b - a) * (f - Float(i))
        }

        /// How far a point is from its line, and how far along the nearest place is.
        @inline(__always) func nearest(_ p: float2) -> (d: Float, along: Float) {
            var best = Float.greatestFiniteMagnitude, at: Float = 0
            for k in 0..<(points.count - 1) {
                let a = points[k], u = points[k + 1] - a, l = run[k + 1] - run[k]
                let t = simd_clamp(simd_dot(p - a, u) / (l * l), 0, 1)
                let d = simd_length_squared(p - (a + u * t))
                if d < best {
                    best = d
                    at = run[k] + t * l
                }
            }
            return (best.squareRoot(), at)
        }

        func point(_ s: Float) -> float2 {
            var k = 0
            while k < points.count - 2 && s > run[k + 1] { k += 1 }
            return points[k] + (points[k + 1] - points[k]) * ((s - run[k]) / (run[k + 1] - run[k]))
        }

        func findCrossings(_ all: [Street]) {
            let bins = Int(length / 8) + 1
            near = [[(at: Float, other: Street, base: Float)]](repeating: [], count: bins)
            for c in crossings {
                let o = all[c.other], w = o.half + 30
                for b in Swift.max(0, Int((c.at - w) / 8))...Swift.min(bins - 1, Swift.max(0, Int((c.at + w) / 8))) { near[b].append((c.at, o, o.y(c.along))) }
            }
        }

        /// Its height along it: the land's, held to its grade by cutting the crests and filling the dips, through its pins
        /// and the heights of the streets already done where it meets them.
        func settle(_ all: [Street], done: [Bool]) {
            let n = land.count, k = grade * step
            var lo = land, hi = land
            for i in 1..<n {
                lo[i] = Swift.min(lo[i], lo[i - 1] + k)
                hi[i] = Swift.max(hi[i], hi[i - 1] - k)
            }
            for i in stride(from: n - 2, through: 0, by: -1) {
                lo[i] = Swift.min(lo[i], lo[i + 1] + k)
                hi[i] = Swift.max(hi[i], hi[i + 1] - k)
            }
            let fixed = pins + crossings.filter { done[$0.other] }.map { (at: $0.at, y: all[$0.other].y($0.along)) }
            var p = [Float](repeating: 0, count: n)
            for i in 0..<n {
                p[i] = (lo[i] + hi[i]) * 0.5
                var a = -Float.greatestFiniteMagnitude, b = Float.greatestFiniteMagnitude
                for f in fixed {
                    let d = abs(Float(i) * step - f.at) * grade
                    a = Swift.max(a, f.y - d)
                    b = Swift.min(b, f.y + d)
                }
                p[i] = a > b ? (a + b) * 0.5 : simd_clamp(p[i], a, b)
                if pins.isEmpty { p[i] = simd_clamp(p[i], land[i] - deepest, land[i] + deepest) }
            }
            for _ in 0..<12 {
                var q = p
                for i in 1..<(n - 1) { q[i] = 0.25 * p[i - 1] + 0.5 * p[i] + 0.25 * p[i + 1] }
                p = q
            }
            // Smoothing moved it off its pins a little: put back, the difference spread along it.
            for f in fixed {
                let s = simd_clamp(f.at / step, 0, Float(n - 1) - 0.001), j = Int(s)
                let e = f.y - (p[j] + (p[j + 1] - p[j]) * (s - Float(j)))
                let i0 = Swift.max(0, Int((f.at - 40) / step)), i1 = Swift.min(n - 1, Int((f.at + 40) / step) + 1)
                for i in i0...i1 { p[i] += e * (0.5 + 0.5 * cos(.pi * Swift.min(abs(Float(i) * step - f.at) / 40, 1))) }
            }
            height = p
        }
    }

    /// The steepest a street in town goes.
    static let steepest: Float = 0.145

    var streets: [Street] = []

    /// Works out every street's height: the wider first, the narrower meeting them.
    func settle() {
        for i in streets.indices {
            for j in (i + 1)..<Swift.max(streets.count, i + 1) { cross(i, j) }
        }
        let order = streets.indices.sorted { streets[$0].weight != streets[$1].weight ? streets[$0].weight > streets[$1].weight : $0 < $1 }
        var done = [Bool](repeating: false, count: streets.count)
        for i in order {
            streets[i].settle(streets, done: done)
            done[i] = true
        }
    }

    private func cross(_ i: Int, _ j: Int) {
        let a = streets[i], b = streets[j]
        for m in 0..<(a.points.count - 1) {
            let p = a.points[m], u = a.points[m + 1] - p, lu = simd_length(u)
            for n in 0..<(b.points.count - 1) {
                let q = b.points[n], v = b.points[n + 1] - q, lv = simd_length(v)
                let den = u.x * v.y - u.y * v.x
                guard abs(den) > 0.2 * lu * lv else { continue }
                let w = q - p
                let t = (w.x * v.y - w.y * v.x) / den, s = (w.x * u.y - w.y * u.x) / den
                // (Ending at the other's kerb counts.)
                let ea = (b.half + 3) / lu, eb = (a.half + 3) / lv
                guard t >= -ea, t <= 1 + ea, s >= -eb, s <= 1 + eb else { continue }
                let sa = a.run[m] + simd_clamp(t, 0, 1) * lu, sb = b.run[n] + simd_clamp(s, 0, 1) * lv
                a.crossings.append((sa, j, sb))
                b.crossings.append((sb, i, sa))
            }
        }
    }

    /// How steep the banks beside a street are, on average, and how far they may reach.
    static let bank: Float = 0.42
    static let reach: Float = 30

    /// The land between the streets goes up or down with them, so a block is as high as the streets round it, not a pit
    /// between their banks nor a bump over their cuttings.
    static let follow: Float = 64

    /// The heights of the model and what is summed over them for each point.
    struct Grid {
        let h: UnsafeMutablePointer<Float>
        let n: Int
        let origin: float2
        let cell: Float
    }

    /// Goes through every point within `reach` of the kerbs of every street, in bands of rows side by side:
    /// `body(street, point, its index, how far outside the kerb, how far along the street)`. `then` sees each band after.
    private func each(_ g: Grid, reach: Float, crossings: Bool = false, _ body: (Street, float2, Int, Float, Float) -> Void, then: (Range<Int>) -> Void) {
        let bands = 48
        DispatchQueue.concurrentPerform(iterations: bands) { band in
            let rows = (band * g.n / bands)..<((band + 1) * g.n / bands)
            let own = streets.map { Street(own: $0) }
            if crossings { for r in own { r.findCrossings(own) } }
            for r in own {
                for k in 0..<(r.points.count - 1) {
                    let a = r.points[k], u = r.points[k + 1] - a, l = r.run[k + 1] - r.run[k], ll = l * l, far = r.half + reach
                    let lo = (simd_min(a, a + u) - far - g.origin) / g.cell, hi = (simd_max(a, a + u) + far - g.origin) / g.cell
                    let i0 = Swift.max(0, Int(lo.x)), i1 = Swift.min(g.n - 1, Int(hi.x) + 1)
                    let j0 = Swift.max(rows.lowerBound, Int(lo.y)), j1 = Swift.min(rows.upperBound - 1, Int(hi.y) + 1)
                    guard i0 <= i1, j0 <= j1 else { continue }
                    for j in j0...j1 {
                        for i in i0...i1 {
                            let p = g.origin + float2(Float(i), Float(j)) * g.cell
                            let t = simd_clamp(simd_dot(p - a, u) / ll, 0, 1)
                            let d = simd_length(p - (a + u * t)) - r.half
                            if d < reach { body(r, p, j * g.n + i, d, r.run[k] + t * l) }
                        }
                    }
                }
            }
            then((rows.lowerBound * g.n)..<(rows.upperBound * g.n))
        }
    }

    /// Moves the land between the streets with them.
    func lead(_ g: Grid) {
        let weight = UnsafeMutablePointer<float3>.allocate(capacity: g.n * g.n)
        weight.initialize(repeating: .zero, count: g.n * g.n)
        defer { weight.deallocate() }
        each(g, reach: AustinGrading.follow, { r, _, at, d, s in
            guard r.leads else { return }
            let w = 1 - smoothstep(0, AustinGrading.follow, d), o = Swift.max(d, 0) / 6
            let q = w * w / (1 + o * o), m = r.moved(s)
            // (Beside a street cut through a brow, more than half the way down: the rest is the cutting's banks.)
            weight[at] = float3(weight[at].x + q, weight[at].y + q * (m < 0 ? m * 0.6 : m), Swift.max(weight[at].z, w))
        }, then: { for i in $0 where weight[i].x > 0 { g.h[i] += weight[i].y / weight[i].x * weight[i].z } })
    }

    /// Cuts the streets into the land, level from kerb to kerb, with a bank either side.
    func carve(_ g: Grid) {
        let weight = UnsafeMutablePointer<float3>.allocate(capacity: g.n * g.n)
        weight.initialize(repeating: .zero, count: g.n * g.n)
        defer { weight.deallocate() }
        each(g, reach: AustinGrading.reach, crossings: true, { r, p, at, d, s in
            var y = r.y(s)
            // Where another street crosses, the ground goes with that one's slope as well as its own, easing back to
            // level across past the corner.
            for c in r.near[Swift.min(Int(s / 8), r.near.count - 1)] {
                let fade = 1 - smoothstep(c.other.half + 4, c.other.half + 22, abs(s - c.at))
                if fade > 0 { y += simd_clamp(c.other.y(c.other.nearest(p).along) - c.base, -3, 3) * fade }
            }
            var bank = simd_clamp(abs(y - g.h[at]) / AustinGrading.bank, 3.5, AustinGrading.reach)
            // (Upright behind a culvert's headwall.)
            for c in r.culverts { bank = 3.5 + (bank - 3.5) * smoothstep(6, 13, abs(s - c)) }
            let w: Float = d <= 0 ? 1 : 1 - smoothstep(0, bank, d)
            guard w > 0 else { return }
            let q = w * w * w * r.weight / 300
            weight[at] = float3(weight[at].x + q, weight[at].y + q * y, Swift.max(weight[at].z, w))
        }, then: { for i in $0 where weight[i].x > 0 { g.h[i] += (weight[i].y / weight[i].x - g.h[i]) * weight[i].z } })
    }
}

extension AustinGenerator {
    /// The heights of the whole model: the land, the streets cut into it, then the water's own cuts.
    func shapeLand(_ city: CityModel) {
        let compact = plan.kind == .compact
        let districts = compact ? AustinGenerator.compactDistricts : AustinGenerator.fullDistricts
        let land = { (p: float2) in AustinRelief.height(p.x, p.y, compact: compact) }
        let grading = AustinGrading()
        for r in roadList {
            let mid = r.points.reduce(.zero, +) / Float(r.points.count)
            let hills = mid.x < (compact ? -820 : -1160)
            let highway = r.width >= 30 && r.walk == 0
            // (On Austin, Barton Springs Road goes down across Zilker's lawn and up again.)
            let low = !compact && r.points[0] == float2(-1100, 465)
            let s = AustinGrading.Street(r.points, width: r.width, walk: r.walk, weight: low ? 0.01 : r.width * r.width, grade: highway ? 0.08 : hills ? 0.24 : AustinGrading.steepest,
                                         deepest: hills ? 7 : 12, land: low ? { AustinFeatures.lawn(land($0), $0.x, $0.y, compact: false) } : land)
            s.leads = !low
            pinBridge(s)
            pinUnderpass(s)
            grading.streets.append(s)
        }
        var lots: [(District, [AustinGrading.Street])] = []
        for d in districts {
            let hills = (d.x0 + d.x1) * 0.5 < (compact ? -820 : -1160)
            let own = AustinGenerator.streets(of: d).map {
                AustinGrading.Street($0, width: AustinGenerator.streetWidth(d.kind), walk: 0, weight: 60, grade: hills ? 0.24 : AustinGrading.steepest, deepest: hills ? 7 : 12, land: land)
            }
            for r in own { pinUnderpass(r) }
            lots.append((d, Array(own.prefix(AustinGenerator.rowStreets(d).count))))
            grading.streets += own
        }
        // The railway: nothing steeper than a train climbs, and the streets come to it. Its siding is beside it.
        let P = plan.playable
        let rail = AustinGrading.Street([float2(plan.railX + 3, P.min.z - 40), float2(plan.railX + 3, P.max.z + 40)], width: 20, walk: 0, weight: 5000, grade: 0.03,
                                        deepest: 12, land: { land(float2(self.plan.railX, $0.y)) })
        pinBridge(rail)
        grading.streets.append(rail)
        grading.settle()
        findCulverts(grading.streets)

        city.fillHeightRows { z, x0, step, out, n in
            let row = AustinRelief.Row(z, compact: compact, own: true)
            for i in 0..<n { out[i] = row.height(x0 + Float(i) * step) }
        }
        let features = AustinFeatures(compact: compact, districts: lots)
        let carve = plan.carve
        city.heights.withUnsafeMutableBufferPointer {
            grading.lead(AustinGrading.Grid(h: $0.baseAddress!, n: city.heightSize, origin: city.heightOrigin, cell: city.heightCell))
        }
        city.fillHeightRows { z, x0, step, out, n in
            let own = features.along(z)
            for i in 0..<n { out[i] = own.height(x0 + Float(i) * step, z, smooth: out[i], near: own.rows) }
        }
        city.heights.withUnsafeMutableBufferPointer {
            grading.carve(AustinGrading.Grid(h: $0.baseAddress!, n: city.heightSize, origin: city.heightOrigin, cell: city.heightCell))
        }
        city.fillHeightRows { z, x0, step, out, n in
            for i in 0..<n { out[i] = Swift.max(0, carve(out[i], x0 + Float(i) * step, z)) }
        }
    }

    /// The streets that end beside I-35 are down on the valley's floor there, however high the hills they come off: they
    /// would lift the ground between them up through its lower deck.
    private func pinUnderpass(_ s: AustinGrading.Street) {
        // (And I-35's own road from the end of its decks to the river: the hills over the water are not to lift it.)
        if s.points[0] == float2(560, 100), let shore = s.pins.map(\.at).min() {
            for at in stride(from: Float(0), to: shore - 20, by: 24) { s.pins.append((at, s.y(at))) }
        }
        for (p, at) in [(s.points[0], Float(0)), (s.points[s.points.count - 1], s.length)] where p.x > 500 && p.x < 625 && p.y > -900 && p.y < 110 {
            guard abs(s.points[0].y - s.points[s.points.count - 1].y) < 5 else { continue }
            s.pins.append((at, Swift.min(AustinRelief.height(560, p.y, compact: plan.kind == .compact), 18.2)))
        }
    }

    /// A street that goes over the river comes down to its bridge's deck at both banks.
    private func pinBridge(_ s: AustinGrading.Street) {
        // MoPac over Barton Creek's canyon: as high at one rim as at the other (`canyonBridge`).
        let compact = plan.kind == .compact
        if s.half > 15, s.points[0].x == (compact ? -800 : -1150), s.points[0].x == s.points[1].x {
            var mid: Float = 0, best = Float.greatestFiniteMagnitude
            for z in stride(from: Float(compact ? 520 : 900), through: compact ? 780 : 1300, by: 2) {
                let d = AustinLand.distance(float2(s.points[0].x, z), AustinLand.creek).d
                if d < best { best = d; mid = z }
            }
            let at = [mid - 75, mid + 75].map { abs($0 - s.points[0].y) }, y = (s.y(at[0]) + s.y(at[1])) * 0.5 + 1
            for i in s.land.indices where abs(Float(i) * s.step - (at[0] + at[1]) * 0.5) <= 77 { s.land[i] = y }
            for a in at { s.pins.append((a, y)) }
        }
        let river = AustinLand.river
        var spans: [(Int, Int)] = [], from = -1, wet = false
        for i in s.land.indices {
            let p = s.point(Float(i) * s.step)
            let d = AustinLand.distance(p, river).d - AustinLand.riverHalfWidth(p.y)
            if d < 38 {
                if from < 0 { from = i; wet = false }
                // (Over the middle, not only along the bank.)
                if d < -40 { wet = true }
            }
            if from >= 0 && (d >= 38 || i == s.land.count - 1) {
                if wet { spans.append((from, i)) }
                from = -1
            }
        }
        for (a, b) in spans where a > 0 && b < s.land.count - 1 {
            for i in a...b { s.land[i] = AustinLand.deckTop + 0.4 }
            s.pins.append((Float(a) * s.step, AustinLand.deckTop + 0.4))
            s.pins.append((Float(b) * s.step, AustinLand.deckTop + 0.4))
        }
    }

    // MARK: the neighbourhoods' streets

    static func rowPitch(_ k: District.Kind) -> Float { k == .mansions ? 150 : k == .warehouses ? 130 : 96 }
    static func streetWidth(_ k: District.Kind) -> Float { k == .mansions ? 8 : 10 }

    /// Where a neighbourhood's east-west streets are (z).
    static func rowStreets(_ d: District) -> [Float] {
        var out: [Float] = []
        var z = d.z0 + rowPitch(d.kind) * 0.5
        while z < d.z1 - 20 {
            out.append(z)
            z += rowPitch(d.kind)
        }
        return out
    }

    /// Its streets' lines: east-west every so often, a north-south one every few hundred metres.
    static func streets(of d: District) -> [[float2]] {
        var out = rowStreets(d).map { [float2(d.x0, $0), float2(d.x1, $0)] }
        let pitch: Float = d.kind == .mansions ? 400 : 260
        var x = d.x0 + pitch * 0.5
        while x < d.x1 - 20 {
            out.append([float2(x, d.z0), float2(x, d.z1)])
            x += pitch
        }
        return out
    }
}

extension CityModel {
    /// Fills the heights a row at a time, in parallel: z, the first x, the step in x, and the row to fill (as it is).
    func fillHeightRows(_ f: (_ z: Float, _ x0: Float, _ step: Float, _ out: UnsafeMutablePointer<Float>, _ n: Int) -> Void) {
        let n = heightSize
        heights.withUnsafeMutableBufferPointer { buf in
            let p = buf.baseAddress!
            DispatchQueue.concurrentPerform(iterations: n) { j in
                f(heightOrigin.y + Float(j) * heightCell, heightOrigin.x, heightCell, p + j * n, n)
            }
        }
    }
}
