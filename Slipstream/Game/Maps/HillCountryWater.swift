import Foundation
import simd

/// Hill Country's water (`WaterField`): the reservoir, flat at 26 m behind Bluebonnet Dam and drifting toward its
/// spillway, and the river below it, which falls about a metre and a quarter on its way east through the canyon: a
/// stilling pool churned white under the spillway, then pools and riffles (white water at the riffles, the rapids below
/// Blue Hole the biggest), a sheet of water running over the low water crossing's slab and pouring off its downstream
/// edge. The spillway is a notch in the dam's crest just under the lake (`dam()`); the water skims down the stepped face
/// between training walls (`WaterField.Sheet`).
extension HillCountryGenerator {
    /// The river's surface at the foot of the dam, before it starts down the canyon.
    static let riverTop: Float = 4.85

    func buildWater() -> WaterField {
        let L = HillLand.lakeRect
        let river = HillLand.river
        var lo = float2(L.x0, L.z0), hi = float2(L.x1, L.z1)
        for p in river {
            lo = simd_min(lo, p - 160)
            hi = simd_max(hi, p + 160)
        }
        let edge = city.half + 1000
        lo = simd_max(lo, float2(-edge, -edge))
        hi = simd_min(hi, float2(edge, edge))
        let field = WaterField(min: lo, max: hi, cell: 2)
        let ground = { (x: Float, z: Float) -> Float in self.city.heightAt(x, z) }

        // The reservoir: flat, a little silty, drifting toward the dam.
        field.fillRect(L.x0, L.x1, L.z0, L.z1, level: HillLand.lake, clarity: 0.55)

        // The river below the dam.
        func along(_ x: Float, _ z: Float) -> Float { HillLand.nearest(float2(x, z), river).along }
        let dam = HillLand.damAlong
        let foot = along(-238, 5)
        // Where the crossing's slab's downstream edge meets the line.
        var fordAt = along(ford.x1, (ford.z0 + ford.z1) * 0.5)
        if let i = river.indices.first(where: { river[$0].x >= ford.x1 }), i > 0 {
            var run: Float = 0
            for k in 0..<(i - 1) { run += length(river[k + 1] - river[k]) }
            let a = river[i - 1], b = river[i]
            fordAt = run + length(b - a) * simd_clamp((ford.x1 - a.x) / Swift.max(b.x - a.x, 1e-3), 0, 1)
        }
        let riffles: [RiverProfile.Riffle] = [
            // The stilling pool: no drop, the water churned white under the spillway.
            .init(at: foot + 9, drop: 0, length: 34, white: 1),
            .init(at: along(-150, 72), drop: 0.13, length: 40, white: 0.45),
            // The rapids below Blue Hole.
            .init(at: along(110, 58), drop: 0.14, length: 46, white: 0.85),
            .init(at: along(330, 5), drop: 0.08, length: 36, white: 0.4),
            // Off the crossing's slab.
            .init(at: fordAt + 1.2, drop: 0.55, length: 5, white: 1),
            .init(at: along(640, 168), drop: 0.15, length: 40, white: 0.55),
            .init(at: along(1000, 100), drop: 0.15, length: 50, white: 0.5),
        ]
        var ch = WaterField.Channel(line: river, reach: 150, meanDepth: 2.6)
        let alongs = ch.alongs
        ch.level = RiverProfile.levels(alongs, top: HillCountryGenerator.riverTop, riffles: riffles)
        ch.white = RiverProfile.white(alongs, riffles: riffles)
        ch.trail = RiverProfile.trail(alongs, white: ch.white, fade: 70)
        ch.speed = RiverProfile.speeds(line: river, levels: ch.level, alongs: alongs, riffles: riffles, pool: 0.35, range: 0.15...0.9,
                                       halfWidth: 60, ground: ground)
        // Clear green water, clearest in the deep pool at Blue Hole.
        let blue = along(5, 125)
        ch.clarity = alongs.map { 0.8 + 0.12 * exp(-pow(($0 - blue) / 90, 2)) }
        ch.holds = { _, s in s > dam - 1 }
        field.add(ch, ground: ground)

        // The reservoir's drift toward the dam: slow, under its own flat surface.
        var drift = WaterField.Channel(line: river, reach: 400, meanDepth: 8)
        drift.speed = [Float](repeating: 0.05, count: river.count)
        drift.currentOnly = true
        drift.holds = { p, s in s < dam && p.x < L.x1 + 2 }
        field.add(drift, ground: ground)

        crossingWater(field, upstream: ch.level[Swift.max(0, alongs.firstIndex { $0 > fordAt - 20 } ?? 0)],
                      downstream: ch.level[Swift.min(alongs.count - 1, alongs.firstIndex { $0 > fordAt + 20 } ?? alongs.count - 1)])
        spillwayWater(field, foot: foot)
        field.smooth(passes: 2)

        // Its sound and spray.
        field.addSounds(ch)
        field.addSprays(ch, halfWidth: 12)
        return field
    }

    /// The low water crossing: the pool upstream stands a hand over the slab and runs across it in a thin sheet, then
    /// pours off its downstream edge into the pool below. Square to the slab, not to the river's line, which crosses it
    /// at a slant.
    private func crossingWater(_ field: WaterField, upstream: Float, downstream: Float) {
        let f = ford
        for j in 0..<field.nz {
            for i in 0..<field.nx {
                let p = field.point(i, j)
                guard p.x > f.x0 - 45, p.x < f.x1 + 45, p.y > f.z0 - 12, p.y < f.z1 + 12 else { continue }
                let k = j * field.nx + i
                guard !field.level[k].isNaN else { continue }
                let pour = smoothstep(f.x1 - 0.3, f.x1 + 2.4, p.x)
                field.level[k] = upstream + (downstream - upstream) * pour
                let onSlab = p.x > f.x0 && p.x < f.x1 && p.y > f.z0 && p.y < f.z1
                let square = smoothstep(f.x0 - 30, f.x0 - 4, p.x) * (1 - smoothstep(f.x1 + 6, f.x1 + 30, p.x))
                let across = SIMD2<Float>(onSlab ? 1.1 : 0.6 + 1.4 * (1 - smoothstep(f.x1, f.x1 + 12, p.x)) * pour, 0)
                field.flow[k] = field.flow[k] + (across - field.flow[k]) * square
                if onSlab {
                    field.white[k] = 0.12
                    field.trail[k] = 0.1
                } else if p.x >= f.x1 {
                    let w = 1 - smoothstep(f.x1 + 1, f.x1 + 9, p.x)
                    field.white[k] = Swift.max(field.white[k], w)
                    field.trail[k] = Swift.max(field.trail[k], w)
                }
            }
        }
        // Spray off the edge, and the sound of it.
        let mid = float3(f.x1 + 1.5, downstream + 0.1, (f.z0 + f.z1) * 0.5)
        field.sprays.append(WaterField.Spray(center: mid, half: float2(1.5, (f.z1 - f.z0) * 0.4), drift: float2(0.8, 0), amount: 0.7, rise: 0.7))
        field.sounds.append(WaterField.Sound(position: mid, loudness: 0.85, roar: false))
    }

    /// The spillway: the lake drawn toward the notch, the sheet down the stepped face, and the stilling pool under it.
    private func spillwayWater(_ field: WaterField, foot: Float) {
        let s = spillway
        let mid = (s.z0 + s.z1) * 0.5
        // The lake speeding up toward the notch.
        for j in 0..<field.nz {
            for i in 0..<field.nx {
                let p = field.point(i, j)
                guard p.x > s.x0 - 70, p.x < s.x0 + 3, abs(p.y - mid) < 70 else { continue }
                let k = j * field.nx + i
                guard field.level[k] == HillLand.lake else { continue }
                let target = float2(s.x0 + 1, simd_clamp(p.y, s.z0 + 1, s.z1 - 1))
                let d = target - p
                let r = length(d)
                guard r > 0.01 else { continue }
                let pull = 1.3 * exp(-r / 9) + 0.15 * exp(-r / 40)
                field.flow[k] = field.flow[k] + d / r * pull
            }
        }
        // The sheet: across the crest, then down the stepped face over the steps' noses into the pool at its foot.
        let crest = HillLand.lake + 3.5
        let thick = { (y1: Float) -> Float in 9 + (crest - y1) * 0.78 }
        let bottom = HillCountryGenerator.riverTop
        var profile: [float2] = [float2(s.x0 - 3, HillLand.lake + 0.004), float2(s.x0 + 0.5, HillLand.lake - 0.02),
                                 float2(s.x0 + 6, s.crestY + 0.33), float2(s.crestX1 - 0.4, s.crestY + 0.28)]
        var y = s.crestY
        while y > bottom + 0.6 {
            let y1 = y - 1.15
            // Over each step's nose, the water a little thicker than the steps are deep, then the last of it into the pool.
            let nose = float2(s.x0 + thick(y1), y1)
            profile.append(nose + float2(0.18, 0.27))
            y = y1
        }
        let last = profile[profile.count - 1], before = profile[profile.count - 2]
        let slope = (last.y - before.y) / (last.x - before.x)
        profile.append(float2(last.x + (bottom - 0.05 - last.y) / slope, bottom - 0.05))
        var sheet = WaterField.Sheet(rows: [], along: [], speed: 8)
        var run: Float = 0
        for (n, q) in profile.enumerated() {
            if n > 0 { run += length(q - profile[n - 1]) }
            var row: [float3] = []
            for z in stride(from: s.z0 + 0.05, through: s.z1 - 0.05, by: 1.0) { row.append(float3(q.x, q.y, z)) }
            row.append(float3(q.x, q.y, s.z1 - 0.05))
            sheet.rows.append(row)
            sheet.along.append(run)
        }
        field.sheets.append(sheet)
        // The stilling pool: thrown out from the foot of the face, churned white.
        let footX = profile[profile.count - 1].x
        for j in 0..<field.nz {
            for i in 0..<field.nx {
                let p = field.point(i, j)
                guard p.x > footX - 3, p.x < footX + 40, abs(p.y - mid) < 40 else { continue }
                let k = j * field.nx + i
                guard !field.level[k].isNaN, field.level[k] < 10 else { continue }
                let dx = p.x - footX, dz = p.y - mid
                let jet = exp(-pow(dz / ((s.z1 - s.z0) * 0.55 + dx * 0.35), 2)) * (1 - smoothstep(0, 38, dx))
                field.white[k] = Swift.max(field.white[k], jet)
                field.trail[k] = Swift.max(field.trail[k], jet)
                field.flow[k] = field.flow[k] + (SIMD2<Float>(2.6, dz * 0.03) - field.flow[k]) * jet
            }
        }
        let plunge = float3(footX + 3, bottom + 0.2, mid)
        field.sounds.append(WaterField.Sound(position: plunge, loudness: 1, roar: true))
        field.sounds.append(WaterField.Sound(position: float3(s.x0 + thick(15), 16, mid), loudness: 0.8, roar: true))
        field.sprays.append(WaterField.Spray(center: plunge, half: float2(4, (s.z1 - s.z0) * 0.5), drift: float2(1.2, 0), amount: 1, rise: 3.5))
        field.sprays.append(WaterField.Spray(center: float3(footX - 6, bottom + 6, mid), half: float2(4, (s.z1 - s.z0) * 0.45), drift: float2(0.8, 0),
                                             amount: 0.5, rise: 1.5))
        _ = foot
    }
}
