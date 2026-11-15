import Foundation
import simd

/// The lie of Hill Country's land: the Texas Hill Country just west of Austin, 1.3 km a side.
///
/// A limestone plateau cut by a river canyon. The river (think of the Pedernales) comes in from the west as a reservoir
/// held back by a dam, drops through the dam's gorge and winds east between cliffs and gravel bars: a cliff on the
/// outside of each bend, a gentle bank and a bar on the inside, so every bend has a way down and a wall. North of the
/// canyon the ground rises to two flat-topped mesas with caprock cliffs and stepped talus (Radio Ridge, the highest,
/// and Mesa Lodge), a rounded knob between them, and a quarried hill to the north-east. South of it is the plateau the
/// town stands on, a long ridge (the Backbone) with a saddle, a draw running down past the old lime kiln to the lake,
/// and wooded rolling ground to the south-east. Everything rises into hills past the playable square.
///
/// Heights come from `natural`, a function of x and z, then the generator flattens pads for buildings and grades the
/// roads and trails into them (`HillGrading`). -Z is north, +X east, metres. Pure functions of their arguments: every
/// Mac in a match builds the same ground.
enum HillLand {
    /// The river below the dam, and the reservoir above it.
    static let water: Float = 4
    static let lake: Float = 26
    /// The city model's half side, and the playable square's.
    static let half: Float = 1536
    static let box: Float = 650
    /// The dam runs north-south across the gorge at this x; the lake is everything wet west of it.
    static let damX: Float = -262
    /// The reservoir's water, as a pool: west of the dam's upstream face, over the canyon.
    static let lakeRect = (x0: Float(-1500), x1: damX - 6, z0: Float(-330), z1: Float(260))

    /// West to east, through these points. Bends alternate, so the cliffs and the ways down alternate banks.
    static let riverPoints: [float2] = [
        float2(-1500, -230), float2(-1100, -190), float2(-860, -140), float2(-700, -110), float2(-560, -62), float2(-440, -46),
        float2(-340, -14), float2(-262, 4), float2(-190, 40), float2(-110, 100), float2(-20, 122), float2(70, 92), float2(140, 22),
        float2(205, -22), float2(285, -24), float2(360, 28), float2(430, 112), float2(500, 160), float2(590, 172), float2(700, 150),
        float2(900, 112), float2(1500, 60),
    ]
    /// The river as a smooth curve, a point every few metres.
    static let river: [float2] = smooth(riverPoints, step: 8)

    /// A Catmull-Rom curve through the points, a point about every `step` metres.
    static func smooth(_ pts: [float2], step: Float) -> [float2] {
        var out: [float2] = []
        let p = [pts[0] * 2 - pts[1]] + pts + [pts[pts.count - 1] * 2 - pts[pts.count - 2]]
        for i in 0..<(pts.count - 1) {
            let a = p[i], b = p[i + 1], c = p[i + 2], d = p[i + 3]
            let n = Swift.max(Int((length(c - b) / step).rounded(.up)), 1)
            for k in 0..<n {
                let t = Float(k) / Float(n)
                let p0: float2 = b * 2, p1: float2 = (c - a) * t
                let k2: float2 = a * 2 - b * 5 + c * 4 - d
                let k3: float2 = b * 3 - a - c * 3 + d
                let p2: float2 = k2 * (t * t), p3: float2 = k3 * (t * t * t)
                out.append((p0 + p1 + p2 + p3) * 0.5)
            }
        }
        out.append(pts[pts.count - 1])
        return out
    }

    /// Side canyons: a line from the head down to the mouth, the floor's height at each end, and the floor's width.
    struct Draw {
        var points: [float2]
        var head: Float
        var mouth: Float
        var width: Float
        var wall: Float
    }

    static let draws: [Draw] = drawPoints.map { Draw(points: smooth($0.points, step: 8), head: $0.head, mouth: $0.mouth, width: $0.width, wall: $0.wall) }
    static let drawPoints: [Draw] = [
        // Kiln Creek: from the south-west hills past the lime kiln and down into the lake.
        Draw(points: [float2(-640, 640), float2(-560, 540), float2(-470, 430), float2(-430, 330), float2(-420, 220), float2(-430, 110), float2(-440, 10),
                      float2(-450, -45)],
             head: 62, mouth: 21, width: 9, wall: 0.9),
        // Hackberry Draw: from the saddle between the mesas down to the river at Blue Hole.
        Draw(points: [float2(-190, -360), float2(-170, -250), float2(-130, -150), float2(-90, -40), float2(-60, 60), float2(-45, 115)],
             head: 82, mouth: 5, width: 7, wall: 0.8),
        // Vineyard Creek: from under the quarry down past the winery to the river.
        Draw(points: [float2(610, -380), float2(575, -260), float2(565, -140), float2(560, -20), float2(560, 150), float2(565, 200)],
             head: 70, mouth: 5, width: 6, wall: 0.75),
        // Pecan Draw: the south-east woods down to the river below the crossing.
        Draw(points: [float2(330, 600), float2(380, 470), float2(430, 360), float2(480, 270), float2(520, 180), float2(530, 140)],
             head: 64, mouth: 5, width: 6, wall: 0.7),
    ]

    // MARK: shapes

    @inline(__always) static func gauss(_ p: float2, _ c: float2, _ s: Float) -> Float {
        let d = p - c
        return exp(-dot(d, d) / (2 * s * s))
    }

    @inline(__always) static func smin(_ a: Float, _ b: Float, _ k: Float) -> Float {
        let h = simd_clamp(0.5 + 0.5 * (b - a) / k, 0, 1)
        return b + (a - b) * h - k * h * (1 - h)
    }

    @inline(__always) static func softplus(_ x: Float, _ k: Float) -> Float {
        x > 6 * k ? x : k * log(1 + exp(x / k))
    }

    /// Distance from a point to a line through points, how far along it the nearest point is, which side it's on
    /// (+1 left of the way the line runs, looking down with +Z south), and the segment.
    @inline(__always) static func nearest(_ p: float2, _ line: [float2]) -> (d: Float, along: Float, side: Float, seg: Int, t: Float) {
        var best = Float.greatestFiniteMagnitude, bestAlong: Float = 0, run: Float = 0, side: Float = 1, seg = 0, bt: Float = 0
        // Every eighth point is on the line, so the nearest of them bounds the answer: then most segments are skipped.
        var bound = Float.greatestFiniteMagnitude
        for i in stride(from: 0, to: line.count, by: 8) { bound = Swift.min(bound, length_squared(p - line[i])) }
        bound = bound.squareRoot() + 0.01
        for i in 0..<(line.count - 1) {
            let a = line[i], b = line[i + 1]
            let ab = b - a
            let len = length(ab)
            // Past the nearest so far whichever point of the segment: skip it.
            let gx = Swift.max(Swift.min(a.x, b.x) - p.x, p.x - Swift.max(a.x, b.x), 0), gz = Swift.max(Swift.min(a.y, b.y) - p.y, p.y - Swift.max(a.y, b.y), 0)
            if gx * gx + gz * gz > Swift.min(best, bound) * Swift.min(best, bound) {
                run += len
                continue
            }
            let t = simd_clamp(dot(p - a, ab) / (len * len), 0, 1)
            let d = length(p - (a + ab * t))
            if d < best {
                best = d
                bestAlong = run + t * len
                let c = ab.x * (p.y - a.y) - ab.y * (p.x - a.x)
                side = c >= 0 ? 1 : -1
                seg = i
                bt = t
            }
            run += len
        }
        return (best, bestAlong, side, seg, bt)
    }

    /// How far along the river the dam stands.
    static let damAlong: Float = {
        nearest(float2(damX, 4), river).along
    }()

    /// How much the river turns at each of its points (radians, + to the left), for which bank of a bend is inside.
    /// Measured over 60 m either side, so it changes smoothly along the curve.
    static let turns: [Float] = {
        var t = [Float](repeating: 0, count: river.count)
        let w = 8
        for i in w..<(river.count - w) {
            let a = normalize(river[i] - river[i - w]), b = normalize(river[i + w] - river[i])
            t[i] = atan2(a.x * b.y - a.y * b.x, dot(a, b))
        }
        return t
    }()

    /// A mesa: flat on top, a caprock cliff, a bench of talus, a lower ledge, and talus down to the ground round it.
    /// Its rim wanders in lobes and notches.
    static func mesa(_ h: Float, _ p: float2, c: float2, r: float2, angle: Float, top: Float, seed: Int32) -> Float {
        let d0 = p - c
        let ca = cos(angle), sa = sin(angle)
        let q = float2(d0.x * ca + d0.y * sa, -d0.x * sa + d0.y * ca) / r
        var d = length(q)
        guard d < 2.6 else { return h }
        let a = atan2(q.y, q.x)
        d *= 1 + 0.11 * Noise.fbm(cos(a) * 1.7 + Float(seed), sin(a) * 1.7, octaves: 3, seed: seed)
            + 0.05 * Noise.value(p.x / 23, p.y / 23, seed: seed + 3)
        let t: Float
        if d <= 1 {
            t = 1
        } else if d < 1.035 {
            t = 1 - 0.38 * smoothstep(1, 1.035, d)
        } else if d < 1.33 {
            let u = (d - 1.035) / 0.295
            t = 0.62 - 0.17 * (1 - (1 - u) * (1 - u))
        } else if d < 1.39 {
            // A lower ledge: a step in the talus you can still scramble up.
            t = 0.45 - 0.08 * smoothstep(1.33, 1.39, d)
        } else {
            let u = Swift.min(1, (d - 1.39) / 1.0)
            t = 0.37 * (1 - u) * (1 - u)
        }
        let flat = top + 0.7 * Noise.fbm(p.x / 40, p.y / 40, octaves: 2, seed: seed + 9)
        guard flat > h else { return h }
        return h + (flat - h) * t
    }

    /// Stair-stepped hillsides: each `step` metres of rise a broad tread and a short steep riser, as the limestone
    /// beds weather out. `amount` blends it in.
    @inline(__always) static func terrace(_ h: Float, step: Float, amount: Float) -> Float {
        let k = h / step
        let f = k - k.rounded(.down)
        let g: Float = f < 0.68 ? f * (0.32 / 0.68) : 0.32 + (f - 0.68) * (0.68 / 0.32)
        let t = (k.rounded(.down) + g) * step
        return h + (t - h) * amount
    }

    /// A long ridge from `a` to `b`: a rounded crest `height` over the ground round it, `width` either side, dipping
    /// to a saddle at `saddle` (0...1 along it) by `dip`.
    static func ridge(_ p: float2, _ a: float2, _ b: float2, height: Float, width: Float, saddle: Float, dip: Float) -> Float {
        let ab = b - a
        let t = simd_clamp(dot(p - a, ab) / dot(ab, ab), 0, 1)
        let d = length(p - (a + ab * t))
        guard d < width * 3 else { return 0 }
        let ends = smoothstep(0, 0.18, t) * smoothstep(1, 0.82, t)
        let sad = 1 - dip * exp(-pow((t - saddle) / 0.07, 2))
        return height * exp(-(d * d) / (width * width)) * ends * sad
    }

    /// The quarry's pit: benches 8 m apart stepping in 12 m each time, from the rim at 92 to the floor at 60.
    static let quarry = (c: float2(455, -450), half: float2(95, 68), rim: Float(92), bench: Float(8), inset: Float(12), levels: 4)

    static func quarryDistance(_ p: float2) -> Float {
        // A rounded rectangle: negative inside.
        let q = abs(p - quarry.c) - (quarry.half - 18)
        return length(simd_max(q, float2(0, 0))) + Swift.min(Swift.max(q.x, q.y), 0) - 18
    }

    // MARK: the ground

    static func natural(_ x: Float, _ z: Float) -> Float {
        let p = float2(x, z)
        // The plateau, rolling, rising to the uplands in the north and a little to the south.
        var h: Float = 48 + 15 * Noise.fbm(x / 420, z / 420, octaves: 3, seed: 101) + 6 * Noise.fbm(x / 150, z / 150, octaves: 2, seed: 103)
            + 2.5 * Noise.fbm(x / 60, z / 60, octaves: 2, seed: 102)
        h += 30 * smoothstep(-40, -440, z)
        h += 12 * smoothstep(240, 640, z)
        // Cedar Knob between the mesas, the deer camp's hill, the winery's slope up to the quarry hill.
        h += 22 * gauss(p, float2(-175, -290), 62)
        h += 24 * gauss(p, float2(530, 480), 80)
        h += 22 * gauss(p, float2(-575, 185), 70)
        h += 10 * gauss(p, float2(-560, -250), 90)
        // Knobs on the open ground north of the canyon and south of Blue Hole, to break up the long views.
        h += 14 * gauss(p, float2(70, -225), 45)
        h += 9 * gauss(p, float2(-110, 235), 50)
        // The kiln's hills, for its draw to cut down into.
        h += 16 * gauss(p, float2(-470, 390), 170)
        h += 12 * gauss(p, float2(420, -250), 160)
        h += 16 * gauss(p, quarry.c, 140)
        // The Backbone: a long ridge between the town and the lime kiln, with a saddle the west road goes over.
        h += ridge(p, float2(-170, 190), float2(-300, 640), height: 40, width: 52, saddle: 0.42, dip: 0.45)
        // A low ridge in the east between the town and the crossing.
        h += ridge(p, float2(210, 260), float2(330, 560), height: 16, width: 45, saddle: 0.5, dip: 0.5)
        h = terrace(h, step: 6.5, amount: 0.5)
        // The mesas.
        h = mesa(h, p, c: float2(-448, -452), r: float2(150, 108), angle: 0.35, top: 146, seed: 31)
        h = mesa(h, p, c: float2(40, -418), r: float2(122, 92), angle: -0.28, top: 124, seed: 47)
        // The quarry: the hill's top cut flat at the rim, then the benches.
        let qd = quarryDistance(p)
        if qd < 40 {
            let rim = quarry.rim
            if qd < 0 {
                var level = 0
                for k in 1...quarry.levels where qd < -quarry.inset * Float(k) { level = k }
                // A smooth riser a couple of metres wide at each bench's edge.
                let inner = -quarry.inset * Float(level + 1)
                let edge = level < quarry.levels ? smoothstep(inner + 2.2, inner, qd) : 0
                let y = rim - quarry.bench * (Float(level) + edge)
                h = Swift.min(h, y)
            } else {
                h = Swift.min(h, rim + qd * 0.35 + 2 * Noise.value(x / 20, z / 20, seed: 61))
            }
        }
        // Hills past the edge of the map close the view.
        let e = Swift.max(abs(x), abs(z)) - box
        if e > 20 { h += smoothstep(20, 650, e) * (45 + 55 * (0.5 + 0.5 * Noise.fbm(x / 420, z / 420, octaves: 3, seed: 11))) }
        // Side canyons.
        for d in draws {
            let n = nearest(p, d.points)
            guard n.d < 120 else { continue }
            var total: Float = 0
            for i in 0..<(d.points.count - 1) { total += length(d.points[i + 1] - d.points[i]) }
            let f = n.along / total
            let floor = d.head + (d.mouth - d.head) * pow(f, 0.8)
            let wd = n.d + 4 * Noise.value(n.along / 40, 2, seed: 71)
            let out = wd - d.width
            let wall = d.wall * (1 + 0.3 * Noise.value(n.along / 55, 5, seed: 73))
            var y = floor + softplus(out, 3) * wall
            y = terrace(y, step: 5, amount: 0.2)
            h = smin(h, y, 3)
        }
        // The river's canyon.
        h = smin(h, canyon(p), 3)
        return h
    }

    /// How high the canyon's floor and walls are at a point: the channel, a gravel bar on the inside of a bend, and a
    /// wall rising to the plateau, a cliff on the outside of the bend and a slope you can walk on the inside.
    static func canyon(_ p: float2) -> Float {
        let n = nearest(p, river)
        guard n.d < 420 else { return 1000 }
        // Upstream of the dam the floor is the reservoir's bed.
        let below = smoothstep(damAlong - 6, damAlong + 6, n.along)
        let floor: Float = 15 - 12 * below
        let w: Float = 15 + 3 * Noise.value(n.along / 60, 1, seed: 81)
        // Which bank of the bend this is: + inside.
        let turn = turns[n.seg] + (turns[n.seg + 1] - turns[n.seg]) * n.t
        let inside = turn * n.side
        var cliff = smoothstep(0.08, -0.16, inside)
        cliff = Swift.max(cliff, 0.6 * smoothstep(0.2, 0.7, Noise.value(n.along / 90, n.side * 3, seed: 83)))
        // A gorge at the dam and at the bridge: cliffs both sides. Gentle both sides at the crossing.
        cliff = Swift.max(cliff, gauss(p, float2(damX, 4), 55), gauss(p, float2(205, -22), 60))
        cliff *= 1 - gauss(p, float2(500, 150), 90)
        // The reservoir's banks slope (steep, but they can be climbed out of anywhere) except in the gorge at the dam.
        if below < 0.5 {
            let up = p.x - damX
            cliff = Swift.min(cliff, 0.17 + 0.83 * exp(-up * up / (2 * 26 * 26)))
        }
        // The inside of a bend: a gravel bar, then a flood terrace a few metres up, then a slope.
        let bar = (1 - cliff) * (38 + 16 * Noise.value(n.along / 45, n.side, seed: 85))
        let slope: Float = 0.42 + 2.8 * cliff
        if n.d < w {
            let k = n.d / w
            return floor - (below > 0.5 ? 3.2 : 4.5) * (1 - k * k)
        }
        let e = n.d - w
        let bed = floor + Swift.min(e, 10) * 0.11 + smoothstep(14, 26, e) * Swift.min(bar, 26) * 0.2
        let out = e - bar + 3 * Noise.value(n.along / 30, n.side * 5, seed: 87)
        var y = bed + softplus(out, 2) * slope
        y = terrace(y, step: 7.5, amount: 0.5 * cliff)
        // The walls stop at the plateau: past 60 m up they turn up sharply, so the canyon never eats far into the hills.
        let over = y - floor - 60
        if over > 0 { y += over * over * 0.08 }
        return y
    }
}
