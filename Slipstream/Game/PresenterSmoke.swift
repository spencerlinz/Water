import simd

// Smoke grenades' clouds in the picture (`Shaders/Smoke.msl`): each handed to the renderer with its shape as the game
// has it (`SmokeCloud`), and the map's lamps near it to light it at night; and the spent canister lying where it popped,
// still pouring.

extension Presenter {
    func addSmokes(_ f: RenderFrame) {
        let clouds = game.smokes
        guard !clouds.isEmpty else { return }
        let lamps = game.map.lamps, fixtures = game.map.lampFixtures
        for c in clouds where c.lobes.count == SmokeCloud.lobeCount {
            var g = SmokeGPU()
            let b = c.bounds
            let mid = float3(b.x, b.y, b.z)
            g.bounds = b
            let l = c.lobes
            g.lobes = (l[0], l[1], l[2], l[3], l[4], l[5])
            g.pool = c.pool
            g.origin = float4(c.origin, c.ceiling)
            let low = c.reachLow, high = c.reachHigh
            g.reachLow = (float4(low[0], low[1], low[2], low[3]), float4(low[4], low[5], low[6], low[7]), float4(low[8], low[9], low[10], low[11]))
            g.reachHigh = (float4(high[0], high[1], high[2], high[3]), float4(high[4], high[5], high[6], high[7]), float4(high[8], high[9], high[10], high[11]))
            // The lamps whose light reaches it (not from the far side of a wall), nearest first.
            var near: [(d: Float, lamp: Lamp)] = []
            for (k, lamp) in lamps.enumerated() {
                let d = length(lamp.position - mid)
                guard d < lamp.radius + b.w, game.world.lampReaches(mid, lamp, fixture: k < fixtures.count ? fixtures[k] : nil) else { continue }
                near.append((d, lamp))
            }
            near.sort { $0.d < $1.d }
            var pos = [float4](repeating: .zero, count: Int(SMOKE_LAMPS)), col = pos
            for (i, n) in near.prefix(Int(SMOKE_LAMPS)).enumerated() {
                pos[i] = float4(n.lamp.position, n.lamp.radius)
                col[i] = float4(n.lamp.color, 0)
            }
            g.lampPos = (pos[0], pos[1], pos[2], pos[3])
            g.lampColor = (col[0], col[1], col[2], col[3])
            g.look = float4(c.fade, c.age, Float(c.seed & 0xFFFF) / 65535, Float(Swift.min(near.count, Int(SMOKE_LAMPS))))
            // The billows sheared along the way it drifts.
            g.drift = float4(float3(c.wind.x, 0, c.wind.y) * c.age * 1.5, SmokeCloud.size(at: c.age))
            f.smokes.append(g)

            // The canister on its side where it stopped, turned as it lay.
            guard c.age < SmokeCloud.life - 1 else { continue }
            let vis = game.world.skyVisibility(at: c.origin + float3(0, 0.3, 0), samples: lightSamples)
            let at = c.origin + float3(0, 0.0305 - Game.grenadeRadius, 0)
            f.items.append(DrawItem(model: smokeModel, matrix: float4x4(translation: at) * float4x4(rotationY: c.spin * 2.3),
                                    baked: float4(0.08, 0.08, 0.08, vis * 0.9 + 0.05)))
        }
    }
}
