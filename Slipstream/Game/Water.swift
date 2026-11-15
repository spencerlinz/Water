import Foundation
import simd

/// A big map's water as it is drawn and swum in: a grid of surface heights over every lake, pool and river, each point
/// with the current there, how white the water is, the foam it carries downstream and how clear it is.
///
/// Rivers are `Channel`s: a line from upstream to downstream with a profile along it (the surface's height, the
/// current's speed, white water). Their surface steps down along their course, through pools and riffles, rather than
/// lying flat. Lakes and pools are flat. The grid is built once with the map from fixed numbers and the ground, the same
/// on every Mac, and `surface(x, z)` reads it exactly as it is drawn (each square cut corner to corner as the ground's
/// are), so a swimmer floats on the water that is seen.
///
/// Besides the grid: sheets of falling water (a spillway's face), where the water is loud (for its sound) and where it
/// throws up spray (for the renderer). Neither touches play.
final class WaterField {
    /// Grid point (i, j) is at `origin + (i, j) * cell`.
    let origin: float2
    let cell: Float
    let nx: Int, nz: Int
    /// Per grid point: the surface's height (NaN where there is no water), the current (m/s in x and z), white water
    /// (0...1), foam carried down from white water upstream (0...1) and how clear the water is (0 a silty lake, 1 a spring).
    var level: [Float]
    var flow: [SIMD2<Float>]
    var white: [Float]
    var trail: [Float]
    var clarity: [Float]

    /// Water falling down a face: rows across it from top to bottom, how far down the face each row is, and how fast
    /// the water runs at the bottom.
    struct Sheet {
        var rows: [[float3]]
        var along: [Float]
        var speed: Float
    }
    var sheets: [Sheet] = []

    /// Somewhere the water can be heard: how loud it is there (0...1), and whether it roars (a fall) or babbles (a riffle).
    struct Sound {
        var position: float3
        var loudness: Float
        var roar: Bool
    }
    var sounds: [Sound] = []

    /// Spray: a box of water surface it rises from (centre, half size in x and z), which way it drifts, how much there
    /// is (0...1) and how high it rises.
    struct Spray {
        var center: float3
        var half: float2
        var drift: float2
        var amount: Float
        var rise: Float
    }
    var sprays: [Spray] = []

    init(min lo: float2, max hi: float2, cell: Float) {
        self.cell = cell
        origin = float2((lo.x / cell).rounded(.down) * cell, (lo.y / cell).rounded(.down) * cell)
        nx = Int(((hi.x - origin.x) / cell).rounded(.up)) + 1
        nz = Int(((hi.y - origin.y) / cell).rounded(.up)) + 1
        let n = nx * nz
        level = [Float](repeating: .nan, count: n)
        flow = [SIMD2<Float>](repeating: .zero, count: n)
        white = [Float](repeating: 0, count: n)
        trail = [Float](repeating: 0, count: n)
        clarity = [Float](repeating: 0.5, count: n)
    }

    @inline(__always) func point(_ i: Int, _ j: Int) -> float2 { origin + float2(Float(i), Float(j)) * cell }

    /// The surface over a point as it is drawn, or nil where there is no water grid.
    func surface(_ x: Float, _ z: Float) -> Float? {
        let tx = (x - origin.x) / cell, tz = (z - origin.y) / cell
        guard tx >= 0, tz >= 0 else { return nil }
        let i = Int(tx), j = Int(tz)
        guard i < nx - 1, j < nz - 1 else { return nil }
        let k = j * nx + i
        let a = level[k], b = level[k + 1], c = level[k + nx], d = level[k + nx + 1]
        guard !(a.isNaN || b.isNaN || c.isNaN || d.isNaN) else { return nil }
        let fx = tx - Float(i), fz = tz - Float(j)
        return fx > fz ? a + (b - a) * fx + (d - b) * fz : a + (c - a) * fz + (d - c) * fx
    }

    /// Whether a point is in water: the surface is above the ground there.
    func wet(_ x: Float, _ z: Float, ground: Float) -> Float? {
        guard let s = surface(x, z), s > ground else { return nil }
        return s
    }

    // MARK: building

    /// A flat body of water filling a rectangle (grown by one grid square, so that its edge squares are whole and flat:
    /// past the rectangle the ground stands above it), unless something else already holds the points.
    func fillRect(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float, level h: Float, clarity c: Float, current: SIMD2<Float> = .zero) {
        let i0 = Swift.max(0, Int(((x0 - origin.x) / cell).rounded(.down)) - 1), i1 = Swift.min(nx - 1, Int(((x1 - origin.x) / cell).rounded(.up)) + 1)
        let j0 = Swift.max(0, Int(((z0 - origin.y) / cell).rounded(.down)) - 1), j1 = Swift.min(nz - 1, Int(((z1 - origin.y) / cell).rounded(.up)) + 1)
        guard i0 <= i1, j0 <= j1 else { return }
        for j in j0...j1 {
            for i in i0...i1 {
                let k = j * nx + i
                guard level[k].isNaN else { continue }
                level[k] = h
                flow[k] = current
                clarity[k] = c
            }
        }
    }

    /// Flat water at `h` at every point nothing else holds: what lies under it wherever the ground is lower.
    func fillRest(level h: Float, clarity c: Float) {
        for k in level.indices where level[k].isNaN {
            level[k] = h
            clarity[k] = c
        }
    }

    /// A river or a lake's current along a line, from upstream to downstream.
    struct Channel {
        /// A point every few metres.
        var line: [float2]
        /// At each point: the surface, the mean speed of the current, white water and how clear it is.
        var level: [Float]
        var speed: [Float]
        var white: [Float]
        var trail: [Float]
        var clarity: [Float]
        /// How far either side of the line it holds the water, and the depth at which the current runs at its mean speed
        /// (shallower runs slower, deeper faster).
        var reach: Float
        var meanDepth: Float
        /// Which points it holds, given where they are and how far along the line they are nearest.
        var holds: (float2, Float) -> Bool = { _, _ in true }
        /// Only sets the current of points something else already holds (a lake's drift under its own flat surface).
        var currentOnly = false
        /// A stream narrower than the flat bed it runs on: its half width at each point. Past it the surface dips under
        /// the bed, so the water's edge is where it meets the ground rather than a cut.
        var halfWidth: [Float]? = nil
        /// Where the stream runs across its bed: how far from the line, + toward (-dz, dx) of the line's direction (dx, dz).
        var center: [Float]? = nil

        init(line: [float2], reach: Float, meanDepth: Float) {
            self.line = line
            self.reach = reach
            self.meanDepth = meanDepth
            level = [Float](repeating: 0, count: line.count)
            speed = [Float](repeating: 0.3, count: line.count)
            white = [Float](repeating: 0, count: line.count)
            trail = [Float](repeating: 0, count: line.count)
            clarity = [Float](repeating: 0.6, count: line.count)
        }

        /// How far along the line each point is.
        var alongs: [Float] {
            var a: [Float] = [0]
            for i in 1..<line.count { a.append(a[i - 1] + length(line[i] - line[i - 1])) }
            return a
        }
    }

    /// Lays a channel onto the grid: each grid point within reach of its line takes the profile at the nearest point
    /// of the line, and a current along the line, slower where the water is shallow.
    func add(_ ch: Channel, ground: (Float, Float) -> Float) {
        let n = nx * nz
        var best = [Float](repeating: ch.reach, count: n)
        var side = [Float](repeating: 1, count: n)
        var seg = [Int32](repeating: -1, count: n)
        var segT = [Float](repeating: 0, count: n)
        for s in 0..<(ch.line.count - 1) {
            let a = ch.line[s], b = ch.line[s + 1]
            let ab = b - a
            let len2 = Swift.max(dot(ab, ab), 1e-6)
            let lo = simd_min(a, b) - ch.reach, hi = simd_max(a, b) + ch.reach
            let i0 = Swift.max(0, Int(((lo.x - origin.x) / cell).rounded(.down))), i1 = Swift.min(nx - 1, Int(((hi.x - origin.x) / cell).rounded(.up)))
            let j0 = Swift.max(0, Int(((lo.y - origin.y) / cell).rounded(.down))), j1 = Swift.min(nz - 1, Int(((hi.y - origin.y) / cell).rounded(.up)))
            guard i0 <= i1, j0 <= j1 else { continue }
            for j in j0...j1 {
                for i in i0...i1 {
                    let p = point(i, j)
                    let t = simd_clamp(dot(p - a, ab) / len2, 0, 1)
                    let d = length(p - (a + ab * t))
                    let k = j * nx + i
                    if d < best[k] {
                        best[k] = d
                        seg[k] = Int32(s)
                        segT[k] = t
                        side[k] = ab.x * (p.y - a.y) - ab.y * (p.x - a.x) >= 0 ? 1 : -1
                    }
                }
            }
        }
        let alongs = ch.alongs
        for k in 0..<n where seg[k] >= 0 {
            let s = Int(seg[k]), t = segT[k]
            let along = alongs[s] + (alongs[s + 1] - alongs[s]) * t
            let p = point(k % nx, k / nx)
            guard ch.holds(p, along) else { continue }
            func lerp(_ v: [Float]) -> Float { v[s] + (v[s + 1] - v[s]) * t }
            let dir = normalize(ch.line[s + 1] - ch.line[s])
            if ch.currentOnly {
                guard !level[k].isNaN else { continue }
                let depth = Swift.max(level[k] - ground(p.x, p.y), 0)
                flow[k] = dir * (lerp(ch.speed) * simd_clamp(pow(depth / ch.meanDepth, 0.6), 0.1, 1.4))
                continue
            }
            guard level[k].isNaN else { continue }
            var h = lerp(ch.level)
            if let w = ch.halfWidth {
                let off = abs(best[k] * side[k] - (ch.center.map { lerp($0) } ?? 0))
                h -= Swift.max(0, off - lerp(w)) * 0.12
            }
            level[k] = h
            let depth = Swift.max(h - ground(p.x, p.y), 0)
            flow[k] = dir * (lerp(ch.speed) * simd_clamp(pow(depth / ch.meanDepth, 0.6), 0.12, 1.5))
            white[k] = lerp(ch.white)
            trail[k] = lerp(ch.trail)
            clarity[k] = lerp(ch.clarity)
        }
    }

    /// Smooths the current, white water and foam over the grid (not the surface's height), so nothing jumps where the
    /// nearest point of a line changes from one segment to the next.
    func smooth(passes: Int) {
        for _ in 0..<passes {
            let f0 = flow, w0 = white, t0 = trail
            for j in 1..<(nz - 1) {
                for i in 1..<(nx - 1) {
                    let k = j * nx + i
                    guard !level[k].isNaN else { continue }
                    var fs = SIMD2<Float>.zero, ws: Float = 0, ts: Float = 0, c: Float = 0
                    for q in [k, k - 1, k + 1, k - nx, k + nx] where !level[q].isNaN && abs(level[q] - level[k]) < 1 {
                        fs += f0[q]; ws += w0[q]; ts += t0[q]; c += 1
                    }
                    flow[k] = fs / c
                    white[k] = ws / c
                    trail[k] = ts / c
                }
            }
        }
    }
}

/// A river's profile along its line, from a few events: riffles where the surface drops and the water runs white, and
/// the current's speed from how much water the channel holds at each point (a narrow gorge runs fast, a wide pool slow).
struct RiverProfile {
    /// A riffle or rapid: where along the line, how far the surface drops through it, over how long, and how white it runs.
    struct Riffle {
        var at: Float
        var drop: Float
        var length: Float
        var white: Float
    }

    /// The surface along a line: `top` at the start, stepping down through each riffle.
    static func levels(_ alongs: [Float], top: Float, riffles: [Riffle]) -> [Float] {
        alongs.map { s in
            var h = top
            for r in riffles { h -= r.drop * smoothstep(r.at - r.length * 0.5, r.at + r.length * 0.5, s) }
            return h
        }
    }

    /// White water through each riffle, peaking a little below its middle where the water runs fastest.
    static func white(_ alongs: [Float], riffles: [Riffle]) -> [Float] {
        alongs.map { s in
            var w: Float = 0
            for r in riffles {
                let x = (s - r.at - r.length * 0.12) / (r.length * 0.42)
                w = Swift.max(w, r.white * exp(-x * x))
            }
            return w
        }
    }

    /// The current's mean speed at each point: the same flow through every cross-section, so the speed is the flow over
    /// the cross-section's area (measured across the line on the ground), quicker again through each riffle.
    static func speeds(line: [float2], levels: [Float], alongs: [Float], riffles: [Riffle], pool: Float, range: ClosedRange<Float>,
                       halfWidth: Float, ground: (Float, Float) -> Float) -> [Float] {
        var areas: [Float] = []
        for i in line.indices {
            let a = line[Swift.max(i - 1, 0)], b = line[Swift.min(i + 1, line.count - 1)]
            let d = normalize(b - a)
            let n = float2(-d.y, d.x)
            var area: Float = 0
            for o in stride(from: -halfWidth, through: halfWidth, by: 2) {
                let p = line[i] + n * o
                area += Swift.max(0, levels[i] - ground(p.x, p.y)) * 2
            }
            areas.append(Swift.max(area, 1))
        }
        let median = areas.sorted()[areas.count / 2]
        let q = pool * median
        // Over a stretch, not point by point: the channel's width wanders.
        var smoothed = areas
        for i in areas.indices {
            var s: Float = 0, c: Float = 0
            for k in Swift.max(0, i - 4)...Swift.min(areas.count - 1, i + 4) { s += areas[k]; c += 1 }
            smoothed[i] = s / c
        }
        return alongs.indices.map { i in
            var v = simd_clamp(q / smoothed[i], range.lowerBound, range.upperBound)
            for r in riffles {
                let x = (alongs[i] - r.at) / (r.length * 0.55)
                v *= 1 + 1.6 * r.white * exp(-x * x)
            }
            return v
        }
    }

    /// Foam carried downstream from white water, fading over `fade` metres.
    static func trail(_ alongs: [Float], white: [Float], fade: Float) -> [Float] {
        var t = white
        for i in 1..<alongs.count {
            let keep = exp(-(alongs[i] - alongs[i - 1]) / fade)
            t[i] = Swift.max(white[i], t[i - 1] * keep)
        }
        return t
    }
}

extension WaterField {
    /// The loud water that sounds loudest from a point (a riffle's babble, or a fall's roar), and how loud it is where
    /// it is; nil past earshot.
    func loudest(from p: float3, roar: Bool) -> (float3, Float)? {
        var best: (float3, Float)?
        var bestScore: Float = 0
        for s in sounds where s.roar == roar {
            let d2 = length_squared(s.position - p)
            guard d2 < (roar ? 400 * 400 : 220 * 220) else { continue }
            let score = s.loudness / (1 + d2 / 400)
            if score > bestScore {
                bestScore = score
                best = (s.position, s.loudness)
            }
        }
        return best
    }

    /// Where the river is loud: a point every 12 m along a channel where it runs white or fast.
    func addSounds(_ ch: Channel) {
        let alongs = ch.alongs
        var next: Float = 0
        for i in ch.line.indices where alongs[i] >= next {
            next = alongs[i] + 12
            let loud = simd_clamp(ch.white[i] * 1.1 + (ch.speed[i] - 0.3) * 0.35, 0, 1)
            guard loud > 0.05 else { continue }
            sounds.append(Sound(position: float3(ch.line[i].x, ch.level[i] + 0.3, ch.line[i].y), loudness: loud, roar: false))
        }
    }

    /// Spray over each stretch of white water.
    func addSprays(_ ch: Channel, halfWidth: Float) {
        let alongs = ch.alongs
        var i = 0
        while i < ch.line.count {
            guard ch.white[i] > 0.35 else { i += 1; continue }
            // The stretch's middle and how white it runs.
            var j = i
            var peak: Float = 0, at = i
            while j < ch.line.count && ch.white[j] > 0.35 {
                if ch.white[j] > peak { peak = ch.white[j]; at = j }
                j += 1
            }
            let p = ch.line[at]
            let span = Swift.max(alongs[Swift.min(j, ch.line.count - 1)] - alongs[i], 6)
            let a = ch.line[Swift.max(at - 1, 0)], b = ch.line[Swift.min(at + 1, ch.line.count - 1)]
            let d = normalize(b - a)
            sprays.append(Spray(center: float3(p.x, ch.level[at], p.y), half: float2(Swift.max(abs(d.x) * span * 0.5, halfWidth * 0.6), Swift.max(abs(d.y) * span * 0.5, halfWidth * 0.6)),
                                drift: d * 0.6, amount: peak * 0.5, rise: 0.8))
            i = j
        }
    }
}
