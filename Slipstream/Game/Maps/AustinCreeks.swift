import Foundation
import simd

// The creeks' draws through the city (`AustinFeatures.draws`): kept open, with a gravel bed, trees along the banks and a
// culvert under every street that crosses; and the steps up Mount Bonnell.
extension AustinGenerator {
    /// Where a street goes over a creek on an embankment.
    struct Culvert {
        /// The middle of the crossing, how far the street's edge is from its middle, and whether it runs east-west.
        var at: float2
        var half: Float
        var eastWest: Bool
    }

    /// Finds the culverts, once the streets are settled: for each street that crosses a draw where it is deep enough.
    func findCulverts(_ streets: [AustinGrading.Street]) {
        let compact = plan.kind == .compact
        for d in AustinFeatures.draws(compact: compact) {
            var run: Float = 0
            for k in 0..<(d.points.count - 1) {
                let a = d.points[k], u = d.points[k + 1] - a, l = simd_length(u)
                defer { run += l }
                for s in streets {
                    for m in 0..<(s.points.count - 1) {
                        let q = s.points[m], v = s.points[m + 1] - q, lv = simd_length(v)
                        // (Streets run along the grid; a creek between two of them runs nearly north-south.)
                        guard abs(v.y) < abs(v.x) * 0.05 else { continue }
                        let den = u.x * v.y - u.y * v.x, w = q - a
                        let t = (w.x * v.y - w.y * v.x) / den, f = (w.x * u.y - w.y * u.x) / den
                        guard t >= 0, t < 1, f > 10 / lv, f < 1 - 10 / lv, run + t * l > 45 else { continue }
                        let at = a + u * t
                        culverts.append(Culvert(at: at, half: s.half, eastWest: true))
                        s.culverts.append(s.run[m] + f * lv)
                    }
                }
            }
        }
    }

    /// Keeps the draws clear of buildings and gives them their beds, once the roads are painted.
    func markDraws() {
        let c = city!
        for d in AustinFeatures.draws(compact: plan.kind == .compact) {
            let i0 = Swift.max(0, Int(d.lo.x + c.half)), i1 = Swift.min(c.coverSize - 1, Int(d.hi.x + c.half))
            let j0 = Swift.max(0, Int(d.lo.y + c.half)), j1 = Swift.min(c.coverSize - 1, Int(d.hi.y + c.half))
            for j in j0...j1 {
                for i in i0...i1 {
                    let k = j * c.coverSize + i, x = Float(i) - c.half + 0.5, z = Float(j) - c.half + 0.5
                    guard b.occ[k] == 0 else { continue }
                    let (off, along) = AustinLand.distance(float2(x, z), d.points)
                    guard off < d.floor + 8, along > 20 else { continue }
                    b.occ[k] = 4
                    let ragged = 1.6 * Noise.value(x / 5, z / 7, seed: 91)
                    if off < d.floor - 0.8 + ragged { c.cover[k] = GroundType.gravel.rawValue }
                    else if off < d.floor + 1.8 + ragged * 1.5 { c.cover[k] = GroundType.forest.rawValue }
                }
            }
        }
    }

    /// The culverts' headwalls, and what grows and lies in the draws.
    func dressDraws() {
        // (They hold up the street, so they stay up themselves.)
        b.fixture {
            headwalls()
            gardenWalls()
            bluffSteps()
        }
        plantDraws()
    }

    /// Limestone walls holding up the back gardens where one row of lots steps down to the next: a face of stone with a
    /// coping, the higher garden's turf level with it.
    func gardenWalls() {
        for d in plan.kind == .compact ? AustinGenerator.compactDistricts : AustinGenerator.fullDistricts where d.kind != .mixed && d.kind != .mansions {
            let streets = AustinGenerator.rowStreets(d)
            guard streets.count > 1 else { continue }
            for k in 1..<streets.count {
                // The step is between the last row of ground heights before the line and the one on it (`City.heightCell`).
                let mid = (((streets[k - 1] + streets[k]) * 0.5) / 2).rounded(.up) * 2, back = mid - 2
                var x = (d.x0 / 2).rounded(.up) * 2
                while x + 2 <= d.x1 {
                    defer { x += 2 }
                    let n0 = g(x, back), n1 = g(x + 2, back), s0 = g(x, mid), s1 = g(x + 2, mid)
                    let up: Float = Swift.min(n0 - s0, n1 - s1) > 0.75 ? -1 : Swift.min(s0 - n0, s1 - n1) > 0.75 ? 1 : 0
                    // (A bluff has rock for its face, and no wall half way up it.)
                    guard up != 0, Swift.max(abs(n0 - s0), abs(n1 - s1)) < 3.6, abs(g(x, mid + 7) - g(x, back - 7)) < 4.4, b.isFree(x, x + 2, back, mid) else { continue }
                    let top = (up < 0 ? Swift.max(n0, n1) : Swift.max(s0, s1)) + 0.06, low = (up < 0 ? Swift.min(s0, s1) : Swift.min(n0, n1)) - 0.5
                    // Its face stands on the lower garden; behind it, up to where the higher ground is level again.
                    let face = up < 0 ? mid + 0.35 : back - 0.35, rear = up < 0 ? back - 0.05 : mid + 0.05
                    func slab(_ p: Float, _ q: Float, _ y0: Float, _ y1: Float, _ m: CityMat, _ t: UInt8, _ flags: UInt8) {
                        b.box(x, x + 2, Swift.min(p, q), Swift.max(p, q), y0, y1, m, tint: t, flags: flags)
                    }
                    slab(face, face + up * 0.55, low, top + 0.12, .ashlar, CityTint.limestone, CityBox.solid | CityBox.noBottom)
                    slab(face - up * 0.05, face + up * 0.6, top + 0.12, top + 0.22, .dressed, CityTint.limestone, CityBox.solid | CityBox.small)
                    slab(face + up * 0.55, rear, low, top, .turf, CityTint.lawn, CityBox.solid | CityBox.noBottom)
                    b.take(x, x + 2, back, mid, 2)
                }
            }
        }
    }

    private func headwalls() {
        for v in culverts {
            for side: Float in [-1, 1] {
                let edge = v.at.y + side * v.half, face = edge + side * 3.7
                let top = Swift.max(g(v.at.x - 6, edge), g(v.at.x + 6, edge), g(v.at.x, edge)) + 0.04
                let floor = g(v.at.x, face + side * 2)
                guard top - floor > 2.4 else { continue }
                let z0 = Swift.min(edge + side * 0.1, face), z1 = Swift.max(edge + side * 0.1, face)
                b.box(v.at.x - 6.5, v.at.x + 6.5, z0, z1, floor - 1.2, top, .concrete, tint: CityTint.lightConcrete, flags: CityBox.solid | CityBox.noBottom)
                // A parapet over the drop, and wing walls stepping down the banks.
                func rail(_ x0: Float, _ x1: Float, _ y0: Float, _ y1: Float) {
                    b.box(x0, x1, Swift.min(face, face - side * 0.35), Swift.max(face, face - side * 0.35), y0, y1, .concrete, tint: CityTint.lightConcrete)
                }
                rail(v.at.x - 6.5, v.at.x + 6.5, top, top + 0.95)
                for way: Float in [-1, 1] {
                    for (n, drop) in [Float(1.2), 2.6].enumerated() {
                        let a = v.at.x + way * (6.5 + Float(n) * 2.2), e = a + way * 2.2
                        rail(Swift.min(a, e), Swift.max(a, e), floor - 0.6, top - drop)
                    }
                }
                // The mouth of the pipe: too dark to see into, and grated.
                let tall = Swift.min(top - floor - 0.7, 2.7)
                func mouth(_ hw: Float, _ up: Float, _ out: Float, _ m: CityMat, _ t: UInt8) {
                    b.box(v.at.x - hw, v.at.x + hw, Swift.min(face, face + side * out), Swift.max(face, face + side * out), floor - 0.6, floor + up, m, tint: t,
                          flags: CityBox.small)
                }
                mouth(2.1, tall + 0.35, 0.07, .dressed, CityTint.limestone)
                mouth(1.7, tall, 0.1, .concrete, CityTint.tar)
                for k in -2...2 {
                    let x = v.at.x + Float(k) * 0.62
                    b.beam(float3(x, floor - 0.2, face + side * 0.16), float3(x, floor + tall, face + side * 0.16), radius: 0.035, .iron)
                }
                b.take(v.at.x - 9, v.at.x + 9, z0, z1, 4)
            }
        }
    }

    private func plantDraws() {
        var r = SplitMix(1207)
        for d in AustinFeatures.draws(compact: plan.kind == .compact) {
            for k in 0..<(d.points.count - 1) {
                let a = d.points[k], u = d.points[k + 1] - a, l = simd_length(u), across = float2(-u.y, u.x) / l
                var s: Float = 4
                while s < l {
                    let q = a + u * (s / l)
                    s += r.range(6, 11)
                    guard plan.within(q, 20) else { continue }
                    let off = (r.chance(0.5) ? 1 : -1) * (d.floor + r.range(1.5, 7)), p = q + across * off
                    if b.occupancy(p.x, p.y) == 4, r.chance(0.8) { b.tree(p.x, p.y, kind: r.chance(0.25) ? 2 : 0, scale: r.range(0.6, 0.95)) }
                    let e = q + across * r.range(-3, 3)
                    guard b.occupancy(e.x, e.y) == 4 else { continue }
                    let roll = r.float()
                    if roll < 0.3 {
                        let name = r.chance(0.5) ? "ls_rock_a" : "ls_rock_c", yaw = r.range(0, 6.28), scale = r.range(0.35, 0.8)
                        if b.rockFits(name, e.x, e.y, yaw: yaw, scale: scale) { b.prop(name, e.x, e.y, yaw: yaw, scale: scale) }
                    } else if roll < 0.42 {
                        b.addLoot(float3(e.x, g(e.x, e.y) + 0.05, e.y), tier: r.chance(0.3) ? 2 : 1)
                    }
                }
            }
        }
    }

    /// Public steps up the bluffs between the rows of lots, one every hundred metres or so where nothing stands: the way
    /// up on foot without going round by the cross street.
    private func bluffSteps() {
        for d in plan.kind == .compact ? AustinGenerator.compactDistricts : AustinGenerator.fullDistricts where d.kind != .mixed && d.kind != .mansions {
            let streets = AustinGenerator.rowStreets(d)
            guard streets.count > 1 else { continue }
            for k in 1..<streets.count {
                let mid = (streets[k - 1] + streets[k]) * 0.5
                var x = d.x0 + 36 + Float(k % 3) * 18
                while x < d.x1 - 24 {
                    let north = g(x, mid - 9), south = g(x, mid + 9)
                    guard abs(north - south) > 6.5, b.isFree(x - 13, x + 13, mid - 12, mid + 12) else {
                        x += 8
                        continue
                    }
                    let down: Float = north > south ? 1 : -1, top = float2(x, mid - down * 8)
                    hillSteps(from: top, height: g(top.x, top.y) + 0.05, to: float2(x, mid + down * 13))
                    b.take(x - 13, x + 13, mid - 12, mid + 12, 2)
                    x += 110
                }
            }
        }
    }

    /// Stone steps from the top of Mount Bonnell down to the road, going back and forth across the slope where it is
    /// too steep to go straight down.
    func hillSteps(from top: float2, height: Float, to road: float2) {
        let tread: Float = 0.9, rise: Float = 0.4
        let start = top, straight = simd_normalize(road - top)
        let across = float2(-straight.y, straight.x)
        var p = top, y = height, way: Float = 1, heading = straight
        for _ in 0..<520 {
            let e: Float = 2.5
            let fall = float2(g(p.x - e, p.y) - g(p.x + e, p.y), g(p.x, p.y - e) - g(p.x, p.y + e)) / (2 * e)
            let steep = simd_length(fall), ahead = simd_normalize(road - p)
            var want = ahead
            if simd_dot(fall, ahead) > 0.4 {
                // Down across the slope, turning back when it is far enough to one side.
                let down = fall / steep, side = float2(-down.y, down.x), c = 0.36 / steep
                if simd_dot(p - start, across) * way > 11 { way = -way }
                let lean = simd_dot(side, across) > 0 ? way : -way
                want = down * c + side * lean * (1 - c * c).squareRoot()
            }
            heading = simd_normalize(heading * 0.45 + want)
            let next = p + heading * tread
            let target = g(next.x, next.y)
            if y - target < 0.05 && simd_length(road - next) < 20 { break }
            if simd_length(road - next) < 3 { break }
            // Each step drops at most `rise` and never floats more than that over the ground.
            let ny = Swift.max(target + 0.02, y - rise)
            let lo = Swift.min(g(p.x, p.y), target, g(next.x - 0.9, next.y), g(next.x + 0.9, next.y), g(next.x, next.y - 0.9), g(next.x, next.y + 0.9)) - 0.5
            b.box(Swift.min(p.x, next.x) - 0.8, Swift.max(p.x, next.x) + 0.8, Swift.min(p.y, next.y) - 0.8, Swift.max(p.y, next.y) + 0.8, lo, ny, .ashlar,
                  tint: CityTint.limestone, flags: CityBox.solid | CityBox.small | CityBox.noBottom)
            p = next
            y = ny
        }
    }
}
