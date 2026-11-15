import Foundation
import simd

/// A level pad cut and filled into the hills for buildings to stand on: a rectangle, the height it is levelled to
/// (the ground's mean over it when nil), and how far out it blends back into the hillside.
struct HillPad {
    var x0: Float, x1: Float, z0: Float, z1: Float
    var y: Float?
    var feather: Float = 10
    init(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float, y: Float? = nil, feather: Float = 10) {
        self.x0 = x0; self.x1 = x1; self.z0 = z0; self.z1 = z1; self.y = y; self.feather = feather
    }
    var center: float2 { float2((x0 + x1) * 0.5, (z0 + z1) * 0.5) }
}

/// A road, track or trail graded into the hills: its line, how wide its surface is and how far its cut and fill banks
/// reach, the steepest it climbs (rise per metre), and the lowest it goes (a ford just over the water).
struct HillRoute {
    enum Kind { case highway, road, trail }
    var name: String
    var kind: Kind
    var points: [float2]
    var width: Float
    var shoulder: Float
    var grade: Float
    var lowest: Float = -100
    /// Heights its ends are held to (a bridge's abutment), if any.
    var startY: Float?
    var endY: Float?
    /// Filled in by grading: the line a metre a point, and the surface's height along it.
    var line: [float2] = []
    var profile: [Float] = []

    init(_ name: String, _ kind: Kind, _ points: [float2], grade: Float? = nil, lowest: Float = -100, startY: Float? = nil, endY: Float? = nil) {
        self.name = name
        self.kind = kind
        self.points = points
        self.lowest = lowest
        self.startY = startY
        self.endY = endY
        switch kind {
        case .highway: width = 9; shoulder = 7; self.grade = 0.10
        case .road: width = 6; shoulder = 6; self.grade = 0.16
        case .trail: width = 4; shoulder = 3.5; self.grade = 0.38
        }
        if let grade { self.grade = grade }
    }
}

/// Where everything is on Hill Country: the named places, the pads they stand on, and the roads and trails between.
enum HillPlan {
    struct Place {
        var name: String
        var center: float2
        var radius: Float
        var tier: Int
    }

    /// The named places, in the order their decorating sections are numbered.
    static let places: [Place] = [
        Place(name: "Juniper Springs", center: float2(20, 395), radius: 130, tier: 2),
        Place(name: "Radio Ridge", center: float2(-455, -455), radius: 140, tier: 2),
        Place(name: "Mesa Lodge", center: float2(40, -420), radius: 120, tier: 2),
        Place(name: "Cut Rock Quarry", center: float2(450, -430), radius: 130, tier: 1),
        Place(name: "Hackberry Ranch", center: float2(-500, -200), radius: 100, tier: 1),
        Place(name: "Bluebonnet Dam", center: float2(-262, 0), radius: 110, tier: 2),
        Place(name: "Deer Camp", center: float2(500, 410), radius: 100, tier: 0),
        Place(name: "Blue Hole", center: float2(-40, 75), radius: 95, tier: 1),
        Place(name: "Hamilton Bridge", center: float2(205, -20), radius: 110, tier: 1),
        Place(name: "Low Water Crossing", center: float2(505, 120), radius: 95, tier: 0),
        Place(name: "Lime Kiln", center: float2(-430, 330), radius: 100, tier: 1),
        Place(name: "Twin Oaks Winery", center: float2(430, -130), radius: 115, tier: 1),
    ]

    /// A building between the places: footprint, facade, storeys, what it is.
    typealias Homestead = (x0: Float, x1: Float, z0: Float, z1: Float, facade: Facade, floors: Int, tag: String)

    /// Farmhouses, barns, cabins and hunting camps scattered between the places, about one every 120 m where the
    /// ground is level enough, away from the places, the roads and the canyon: somewhere to land, loot and hide on the
    /// way across. Worked out from the natural ground, before any grading, so the same on every Mac. Each has its pad.
    static let homesteads: [Homestead] = {
        var out: [Homestead] = []
        var r = SplitMix(0x4011E5)
        let step: Float = 100
        var z: Float = -600
        var row = 0
        while z <= 600 {
            var x: Float = -600 + (row % 2 == 0 ? 0 : step * 0.5)
            while x <= 600 {
                let c = float2(x + r.range(-34, 34), z + r.range(-34, 34))
                let kind = r.int(6), turn = r.chance(0.5), barn = r.chance(0.55)
                x += step
                guard abs(c.x) < 605, abs(c.y) < 605 else { continue }
                guard !places.contains(where: { length($0.center - c) < $0.radius + 32 }) else { continue }
                guard HillLand.nearest(c, HillLand.river).d > 90 else { continue }
                guard !routes.contains(where: { r in r.points.indices.dropLast().contains { i in
                    let a = r.points[i], b = r.points[i + 1], ab = b - a
                    let t = simd_clamp(dot(c - a, ab) / dot(ab, ab), 0, 1)
                    return length(c - (a + ab * t)) < 26
                } }) else { continue }
                // Level enough: the natural ground over the yard within 7 m.
                var lo = Float.greatestFiniteMagnitude, hi = -Float.greatestFiniteMagnitude
                for dz in stride(from: Float(-16), through: 16, by: 8) {
                    for dx in stride(from: Float(-16), through: 16, by: 8) {
                        let h = HillLand.natural(c.x + dx, c.y + dz)
                        lo = Swift.min(lo, h)
                        hi = Swift.max(hi, h)
                    }
                }
                guard hi - lo < 9, lo > HillLand.lake + 2 || c.x > HillLand.damX + 40 else { continue }
                // A house, a cabin, a two-storey ranch house or a hay barn; a barn beside most houses.
                let w: Float = kind == 2 ? 14 : kind == 3 ? 18 : kind == 1 ? 9 : 12
                let d: Float = kind == 2 ? 11 : kind == 3 ? 12 : kind == 1 ? 7 : 10
                let (hw, hd) = turn ? (d, w) : (w, d)
                let tags = ["farmhouse", "cabin", "ranch house", "hay barn", "farmhouse", "hunting cabin"]
                out.append((c.x - hw * 0.5, c.x + hw * 0.5, c.y - hd * 0.5, c.y + hd * 0.5, kind == 3 ? .warehouse : .house, kind == 2 ? 2 : 1, tags[kind]))
                let bx = c.x + (turn ? 0 : w * 0.5 + 14), bz = c.y + (turn ? w * 0.5 + 14 : 0)
                let clearOfRoads = !routes.contains { r in r.points.indices.dropLast().contains { i in
                    let a = r.points[i], b = r.points[i + 1], ab = b - a
                    let t = simd_clamp(dot(float2(bx, bz) - a, ab) / dot(ab, ab), 0, 1)
                    return length(float2(bx, bz) - (a + ab * t)) < 40
                } }
                if barn && kind != 3 && kind != 1 && clearOfRoads {
                    out.append((bx - 9, bx + 9, bz - 6, bz + 6, .warehouse, 1, "barn"))
                }
            }
            z += step * 0.87
            row += 1
        }
        return out
    }()

    static let pads: [HillPad] = placePads + homesteads.map { HillPad($0.x0 - 4, $0.x1 + 4, $0.z0 - 4, $0.z1 + 4, feather: 9) }

    static let placePads: [HillPad] = [
        // Hackberry Ranch: the yard on its knoll.
        HillPad(-555, -445, -240, -160, feather: 18),
        // Juniper Springs: the square and the blocks round it.
        HillPad(-75, 110, 300, 495, feather: 24),
        // Bluebonnet Dam: the powerhouse at the foot, the control house at the crest's north end.
        HillPad(-246, -200, -44, -14, y: 6.2, feather: 4),
        HillPad(-305, -268, -62, -38, y: 30, feather: 6),
        HillPad(-345, -300, -125, -95, feather: 12),
        HillPad(-235, -195, 95, 125, feather: 12),
        // Blue Hole: the camp on the flood terrace, and the ledge on the far bank where the cliff trail starts.
        HillPad(-80, -5, 45, 82, y: 8.5, feather: 10),
        HillPad(18, 60, 134, 150, y: 4.7, feather: 6),
        // Hamilton Bridge: the bridgeheads.
        HillPad(165, 265, -135, -82, feather: 14),
        HillPad(150, 250, 62, 112, feather: 14),
        // Low Water Crossing: the trading post and RV park on the north bank.
        HillPad(512, 556, 48, 92, feather: 12),
        // Lime Kiln: the floor of the draw widened for the mill, and the rim above it.
        HillPad(-462, -425, 290, 330, feather: 6),
        HillPad(-400, -360, 320, 370, feather: 10),
        HillPad(-500, -470, 250, 285, feather: 10),
        // Twin Oaks Winery.
        HillPad(375, 475, -185, -125, feather: 16),
        // Deer Camp.
        HillPad(455, 545, 370, 440, feather: 16),
        // Cut Rock Quarry: the yard on the rim.
        HillPad(355, 420, -375, -340, y: 92, feather: 10),
        HillPad(505, 555, -375, -340, y: 92, feather: 10),
    ]

    /// How high the bridge's deck is.
    static let bridgeDeck: Float = 50
    static let bridge = (x: Float(205), north: Float(-62), south: Float(26))

    static let routes: [HillRoute] = [
        // Ranch Road 12: in from the south, past the square, down to the bridge; on from the far side up past the quarry.
        HillRoute("RR 12 south", .highway, [float2(45, 720), float2(60, 600), float2(75, 500), float2(80, 440), float2(80, 340), float2(110, 250),
                                             float2(170, 175), float2(205, 110), float2(205, bridge.south)], endY: bridgeDeck),
        HillRoute("RR 12 north", .highway, [float2(205, bridge.north), float2(205, -110), float2(215, -200), float2(260, -250), float2(320, -290),
                                             float2(345, -330), float2(342, -380), float2(330, -470), float2(360, -560), float2(420, -640),
                                             float2(470, -720)], startY: bridgeDeck),
        // Up Mesa Lodge's east side in switchbacks.
        HillRoute("Lodge road", .road, [float2(300, -282), float2(215, -300), float2(140, -328), float2(105, -345), float2(130, -365),
                                         float2(205, -392), float2(200, -425), float2(160, -442), float2(120, -440)]),
        // The cedar trail up its west end from the saddle.
        HillRoute("Lodge trail", .trail, [float2(-205, -330), float2(-140, -350), float2(-120, -375), float2(-80, -385), float2(-55, -395)]),
        // Radio Ridge: the ranch road in switchbacks up the south talus, and a trail up from the saddle.
        HillRoute("Radio Ridge road", .road, [float2(-470, -232), float2(-385, -262), float2(-372, -278), float2(-400, -290), float2(-520, -296),
                                               float2(-548, -308), float2(-520, -322), float2(-420, -322), float2(-395, -335), float2(-430, -352),
                                               float2(-470, -372), float2(-470, -400)], grade: 0.19),
        HillRoute("Radio Ridge trail", .trail, [float2(-215, -360), float2(-275, -378), float2(-255, -405), float2(-300, -418), float2(-340, -425)]),
        // The ranch to the dam's north end.
        HillRoute("Dam road north", .road, [float2(-460, -190), float2(-400, -140), float2(-340, -112), float2(-300, -96), float2(-282, -72),
                                             float2(-282, -52)], grade: 0.22, endY: 30),
        // From the dam's south end up past the cottage, over to the kiln, and through the Backbone's saddle to town.
        HillRoute("Dam road south", .road, [float2(-262, 36), float2(-245, 62), float2(-222, 92), float2(-232, 150), float2(-300, 222),
                                             float2(-375, 280), float2(-395, 312), float2(-380, 345), float2(-320, 385), float2(-245, 425),
                                             float2(-150, 432), float2(-75, 405)], grade: 0.2, startY: 30),
        // The east road from town to the deer camp.
        HillRoute("East road", .road, [float2(110, 400), float2(200, 382), float2(300, 392), float2(420, 402), float2(470, 400)]),
        // From the deer camp down to the low water crossing, across, and up past the winery to RR 12. Steep, as the
        // canyon's sides are here: at a road's usual grade it was a causeway thirty metres over the river, damming it.
        HillRoute("Crossing road", .road, [float2(500, 378), float2(490, 300), float2(490, 230), float2(495, 190), float2(495, 150),
                                            float2(500, 110), float2(505, 72), float2(490, 30), float2(468, -10), float2(445, -60),
                                            float2(430, -110), float2(400, -200), float2(360, -260), float2(330, -290)], grade: 0.32,
                  lowest: HillLand.water + 0.3),
        // Down from RR 12 into the canyon to Blue Hole.
        HillRoute("Blue Hole road", .road, [float2(215, -160), float2(130, -125), float2(60, -85), float2(10, -35), float2(-22, 15),
                                             float2(-40, 50)], grade: 0.18),
        // The cliff trail from the ledge across the water from Blue Hole up to town.
        HillRoute("Cliff trail", .trail, [float2(41, 145), float2(82, 158), float2(46, 178), float2(88, 198), float2(64, 222), float2(50, 246)], grade: 0.34),
        // Down the gorge's north wall from the dam's garage to the powerhouse at its foot.
        HillRoute("Powerhouse road", .road, [float2(-322, -98), float2(-270, -82), float2(-220, -68), float2(-186, -58), float2(-180, -45),
                                              float2(-204, -32)], grade: 0.25),
        // Ways out of the lake: the ranch's boat ramp on the north shore, a cattle trail up the south shore.
        HillRoute("Boat ramp", .road, [float2(-436, -172), float2(-462, -138), float2(-492, -108), float2(-515, -84)], grade: 0.2),
        HillRoute("South shore trail", .trail, [float2(-560, 70), float2(-540, 40), float2(-520, 14), float2(-505, -6), float2(-496, -22)]),
        HillRoute("Dam landing", .trail, [float2(-322, -18), float2(-310, -30), float2(-298, -44)]),
        HillRoute("Lake trail", .trail, [float2(-340, 60), float2(-355, 36), float2(-370, 14), float2(-382, -2)]),
        // The quarry's haul road down the benches, and the stairs down its north wall.
        HillRoute("Haul road", .road, [float2(370, -368), float2(420, -388), float2(500, -392), float2(532, -410), float2(520, -440),
                                        float2(480, -450)], grade: 0.19),
        HillRoute("Quarry stairs", .trail, [float2(455, -535), float2(455, -470)], grade: 0.6),
    ]
}

/// Levels the pads and grades the roads into a grid of heights (rows from `origin`, `cell` apart). Pure: the same
/// heights and plan always give the same ground.
enum HillGrading {
    static func apply(heights: inout [Float], size: Int, origin: float2, cell: Float, pads: [HillPad], routes: inout [HillRoute]) {
        @inline(__always) func at(_ i: Int, _ j: Int) -> Float { heights[Swift.min(Swift.max(j, 0), size - 1) * size + Swift.min(Swift.max(i, 0), size - 1)] }
        func sample(_ p: float2) -> Float {
            let fx = (p.x - origin.x) / cell, fz = (p.y - origin.y) / cell
            let i = Int(fx.rounded(.down)), j = Int(fz.rounded(.down))
            let tx = fx - Float(i), tz = fz - Float(j)
            return (at(i, j) * (1 - tx) + at(i + 1, j) * tx) * (1 - tz) + (at(i, j + 1) * (1 - tx) + at(i + 1, j + 1) * tx) * tz
        }
        func cells(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float) -> (Int, Int, Int, Int) {
            (Swift.max(0, Int(((x0 - origin.x) / cell).rounded(.down))), Swift.min(size - 1, Int(((x1 - origin.x) / cell).rounded(.up))),
             Swift.max(0, Int(((z0 - origin.y) / cell).rounded(.down))), Swift.min(size - 1, Int(((z1 - origin.y) / cell).rounded(.up))))
        }
        // Pads.
        for pad in pads {
            var target = pad.y ?? 0
            if pad.y == nil {
                var sum: Float = 0, n: Float = 0
                let (i0, i1, j0, j1) = cells(pad.x0, pad.x1, pad.z0, pad.z1)
                for j in j0...j1 { for i in i0...i1 { sum += heights[j * size + i]; n += 1 } }
                target = sum / Swift.max(n, 1)
            }
            let f = pad.feather
            let (i0, i1, j0, j1) = cells(pad.x0 - f, pad.x1 + f, pad.z0 - f, pad.z1 + f)
            for j in j0...j1 {
                for i in i0...i1 {
                    let x = origin.x + Float(i) * cell, z = origin.y + Float(j) * cell
                    let dx = Swift.max(pad.x0 - x, x - pad.x1, 0), dz = Swift.max(pad.z0 - z, z - pad.z1, 0)
                    let w = 1 - smoothstep(0, f, (dx * dx + dz * dz).squareRoot())
                    heights[j * size + i] += (target - heights[j * size + i]) * w
                }
            }
        }
        // Roads, in order: a later one's surface wins where they meet; nothing's banks spoil another's surface.
        var core = [Bool](repeating: false, count: size * size)
        for r in routes.indices {
            var route = routes[r]
            let line = HillLand.smooth(route.points, step: 1)
            var y = line.map { sample($0) }
            // Smoothed over a dozen metres, then held to the steepest grade both ways.
            let k = 6
            var avg = y
            for i in y.indices {
                var s: Float = 0, n: Float = 0
                for q in Swift.max(0, i - k)...Swift.min(y.count - 1, i + k) { s += y[q]; n += 1 }
                avg[i] = s / n
            }
            y = avg
            var steps: [Float] = [0]
            for i in 1..<line.count { steps.append(length(line[i] - line[i - 1])) }
            for _ in 0..<6 {
                for i in 1..<y.count { y[i] = simd_clamp(y[i], y[i - 1] - route.grade * steps[i], y[i - 1] + route.grade * steps[i]) }
                for i in stride(from: y.count - 2, through: 0, by: -1) {
                    y[i] = simd_clamp(y[i], y[i + 1] - route.grade * steps[i + 1], y[i + 1] + route.grade * steps[i + 1])
                }
            }
            // Held at the ends (to the ground there unless told otherwise), eased in over the grade it may climb.
            let a = route.startY ?? sample(line[0]), b = route.endY ?? sample(line[line.count - 1])
            var run: Float = 0
            for i in y.indices {
                y[i] = simd_clamp(y[i], a - route.grade * run, a + route.grade * run)
                if i + 1 < y.count { run += steps[i + 1] }
            }
            run = 0
            for i in stride(from: y.count - 1, through: 0, by: -1) {
                y[i] = simd_clamp(y[i], b - route.grade * run, b + route.grade * run)
                run += steps[i]
            }
            for i in y.indices { y[i] = Swift.max(y[i], route.lowest) }
            let ford = y.map { $0 <= route.lowest + 0.05 }
            route.line = line
            route.profile = y
            routes[r] = route
            // How far each point's banks reach: further where it cuts or fills deep, so the banks stay walkable.
            let raw = line.map { sample($0) }
            let half = route.width * 0.5
            // (A ford's causeway, just over the water, has short banks.)
            let banks = y.indices.map { ford[$0] ? 1.5 : Swift.min(36, Swift.max(route.shoulder, abs(y[$0] - raw[$0]) * 1.5)) }
            let reach = half + (banks.max() ?? route.shoulder)
            var lo = float2(repeating: .greatestFiniteMagnitude), hi = float2(repeating: -.greatestFiniteMagnitude)
            for p in line { lo = simd_min(lo, p); hi = simd_max(hi, p) }
            let (i0, i1, j0, j1) = cells(lo.x - reach, hi.x + reach, lo.y - reach, hi.y + reach)
            let w = i1 - i0 + 1, hgt = j1 - j0 + 1
            var bestD = [Float](repeating: .greatestFiniteMagnitude, count: w * hgt)
            var bestY = [Float](repeating: 0, count: w * hgt)
            var bestB = [Float](repeating: 0, count: w * hgt)
            let rc = Int((reach / cell).rounded(.up)) + 1
            for (n, p) in line.enumerated() {
                let ci = Int(((p.x - origin.x) / cell).rounded()), cj = Int(((p.y - origin.y) / cell).rounded())
                for j in Swift.max(j0, cj - rc)...Swift.min(j1, cj + rc) {
                    for i in Swift.max(i0, ci - rc)...Swift.min(i1, ci + rc) {
                        let q = float2(origin.x + Float(i) * cell, origin.y + Float(j) * cell)
                        let d = length(q - p)
                        let at = (j - j0) * w + (i - i0)
                        if d < bestD[at] && d < half + banks[n] {
                            bestD[at] = d
                            bestY[at] = y[n]
                            bestB[at] = banks[n]
                        }
                    }
                }
            }
            for j in j0...j1 {
                for i in i0...i1 {
                    let at = (j - j0) * w + (i - i0)
                    let d = bestD[at]
                    guard d < half + bestB[at] else { continue }
                    let g = j * size + i
                    if d <= half + 0.5 {
                        heights[g] = bestY[at]
                        core[g] = true
                    } else if !core[g] {
                        // A straight bank, as steep as it needs and no steeper, so it can be walked up.
                        let t = 1 - simd_clamp((d - half - 0.5) / Swift.max(bestB[at] - 0.5, 0.5), 0, 1)
                        heights[g] += (bestY[at] - heights[g]) * t
                    }
                }
            }
        }
    }
}
