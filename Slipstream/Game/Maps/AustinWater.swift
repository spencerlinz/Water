import Foundation
import simd

/// Austin's water (`WaterField`): Lady Bird Lake, the Colorado held back by Longhorn Dam, flat at 4 m, green and a
/// little silty, its current all but still; Barton Springs pool, flat, still and spring-clear; and Barton Creek, a
/// thin, clear stream over its limestone bed, its surface following the bed down through pools behind ledges and
/// quick, white riffles to the lake.
extension AustinGenerator {
    func buildWater() -> WaterField {
        let level = AustinLand.waterLevel
        let ground = { (x: Float, z: Float) -> Float in self.city.heightAt(x, z) }
        let river = HillLand.smooth(AustinLand.river, step: 8)
        // The creek runs from its mouth upstream; the water runs the other way.
        let creek = Array(HillLand.smooth(AustinLand.creek, step: 4).reversed())
        let pool = AustinLand.pool

        // Everywhere the lake can reach: along the river, wherever the ground is under its level, and up the creek.
        var lo = float2(pool.x0, pool.z0), hi = float2(pool.x1, pool.z1)
        for p in river { lo = simd_min(lo, p - 130); hi = simd_max(hi, p + 130) }
        for p in creek { lo = simd_min(lo, p - 50); hi = simd_max(hi, p + 50) }
        let n = city.heightSize
        for j in 0..<n {
            for i in 0..<n where city.heights[j * n + i] < level + 0.5 {
                let p = city.heightOrigin + float2(Float(i), Float(j)) * city.heightCell
                lo = simd_min(lo, p - 8)
                hi = simd_max(hi, p + 8)
            }
        }
        let edge = city.half + 1000
        lo = simd_max(lo, float2(-edge, -edge))
        hi = simd_min(hi, float2(edge, edge))
        let field = WaterField(min: lo, max: hi, cell: 4)

        // Barton Springs pool: spring-fed, clear to the bottom, a slow drift from the springs to the dam at its end.
        field.fillRect(pool.x0, pool.x1, pool.z0, pool.z1, level: pool.level, clarity: 1, current: SIMD2<Float>(0.03, 0))

        // Barton Creek: a hand or so of water over the lowest of its bed. Where a road crosses it on a bank, the water goes
        // under (the bed's bump is ignored: it is measured against the bed's median either side). The surface never
        // rises downstream: behind a ledge it pools, a little, level with the ledge's lip.
        var ch = WaterField.Channel(line: creek, reach: 40, meanDepth: 0.15)
        let alongs = ch.alongs
        var lowest: [Float] = [], offsets: [Float] = []
        for i in creek.indices {
            let a = creek[Swift.max(i - 1, 0)], b = creek[Swift.min(i + 1, creek.count - 1)]
            let d = normalize(b - a)
            // The side `WaterField.add` counts as +.
            let nrm = float2(-d.y, d.x)
            var bed = Float.greatestFiniteMagnitude, at: Float = 0
            for o in stride(from: Float(-10), through: 10, by: 2) {
                let p = creek[i] + nrm * o
                let g = ground(p.x, p.y)
                if g < bed { bed = g; at = o }
            }
            lowest.append(bed)
            offsets.append(at)
        }
        // The stream follows the lowest of its bed, smoothly.
        ch.center = creek.indices.map { i in
            let w = offsets[Swift.max(0, i - 6)...Swift.min(creek.count - 1, i + 6)]
            return w.reduce(0, +) / Float(w.count)
        }
        var raw: [Float] = []
        for i in creek.indices {
            let window = lowest[Swift.max(0, i - 10)...Swift.min(creek.count - 1, i + 10)].sorted()
            let bed = Swift.min(lowest[i], window[window.count / 2] + 0.3)
            raw.append(bed + 0.13 + 0.05 * Noise.value(alongs[i] / 55, 7, seed: 91))
        }
        var levels = raw
        for i in stride(from: creek.count - 2, through: 0, by: -1) { levels[i] = Swift.max(raw[i], Swift.min(levels[i + 1], raw[i] + 0.12)) }
        levels = levels.map { Swift.max($0, level) }
        ch.level = levels
        var speed: [Float] = [], white: [Float] = []
        for i in creek.indices {
            let a = Swift.max(i - 2, 0), b = Swift.min(i + 2, creek.count - 1)
            let slope = Swift.max(0, (levels[a] - levels[b]) / Swift.max(alongs[b] - alongs[a], 1))
            speed.append(simd_clamp(0.12 + slope * 11, 0.12, 1.4))
            white.append(0.85 * smoothstep(0.045, 0.12, slope))
        }
        ch.speed = speed
        ch.white = white
        ch.trail = RiverProfile.trail(alongs, white: white, fade: 35)
        ch.clarity = [Float](repeating: 0.94, count: creek.count)
        // Ten metres wide or so, wandering a little over its bed.
        ch.halfWidth = alongs.map { 4.5 + 2.2 * Noise.value($0 / 70, 3, seed: 93) }
        ch.holds = { _, s in
            var a = 0, b = alongs.count - 1
            while b - a > 1 {
                let m = (a + b) / 2
                if alongs[m] > s { b = m } else { a = m }
            }
            return levels[a] > level + 0.03 && levels[b] > level + 0.03
        }
        field.add(ch, ground: ground)

        // Lady Bird Lake: green, flat, drifting east toward Longhorn Dam.
        var lake = WaterField.Channel(line: river, reach: 130, meanDepth: 3.5)
        lake.level = [Float](repeating: level, count: river.count)
        lake.speed = [Float](repeating: 0.09, count: river.count)
        lake.clarity = [Float](repeating: 0.32, count: river.count)
        field.add(lake, ground: ground)
        field.fillRest(level: level, clarity: 0.32)
        field.smooth(passes: 2)
        field.addSounds(ch)
        field.addSprays(ch, halfWidth: 4)
        return field
    }
}
