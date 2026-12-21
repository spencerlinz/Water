import simd

// How a bought mech coming down out of the sky is drawn (`SkyDrop.swift`): its hidden bubble, seen only where and while
// it is struck, a ring of light spreading from each blow as GABRIEL's does and the whole of it glimpsed for a moment;
// and the rockets it hangs on, which cut out as it is let go. (Falling, the smoke behind it is the game's own, in
// `Game.skyStep`.)

extension Presenter {
    func addSkyDrop(_ f: RenderFrame, _ m: Mech, right: float3, up: float3) {
        // Hanging: its rockets under it, for any kind (three kinds burn under them already as they come).
        if m.skyHeld && !(m.kind == .standard || m.isAnvil || m.isSylvara) {
            let under = m.shownPos + float3(0, -0.4, 0)
            addFlash(to: &f.particles, at: under, size: 2.2 * Mech.size, right: right, up: up, color: float4(9, 5, 2, 0))
            f.lights.append(DynamicLight(position: under, radius: 25, color: float3(12, 7, 3)))
        }
        guard m.skyHeld else { return }
        // The bubble: nothing until struck. The newest blow shows all of it, fading as that blow's ring does.
        let c = game.skyBubbleCenter(m), R = game.skyBubbleRadius(m)
        let fresh = m.bubblePings.map { game.time - $0.born }.filter { $0 >= 0 && $0 < Mech.bubblePingTime }.min()
        guard let age = fresh else { return }
        let left = 1 - age / Mech.bubblePingTime
        // Fainter as it wears down; near breaking, it flickers.
        let hp = saturate(m.skyShield / Mech.skyShieldHealth)
        let worn = (0.45 + 0.55 * hp) * (hp < 0.25 ? 0.55 + 0.45 * abs(sin(f.time * 23)) : 1)
        let line = float4(1.4, 0.75, 0.25, 0) * (left * left) * worn
        func at(_ around: Float, _ rise: Float) -> float3 { c + float3(cos(around) * cos(rise), sin(rise), sin(around) * cos(rise)) * R }
        let spin = f.time * 0.3
        for rise: Float in [-1.1, -0.6, 0, 0.6, 1.1] {
            let n = 28
            for j in 0..<n {
                let a0 = Float(j) / Float(n) * 2 * .pi + spin, a1 = Float(j + 1) / Float(n) * 2 * .pi + spin
                addBeamQuad(f, from: at(a0, rise), to: at(a1, rise), width: 0.12, color: line)
            }
        }
        for j in 0..<8 {
            let a = Float(j) / 8 * 2 * .pi + spin
            var prev = at(a, -.pi / 2 + 0.01)
            for s in 1...10 {
                let q = at(a, -.pi / 2 + 0.01 + Float(s) / 10 * (.pi - 0.02))
                addBeamQuad(f, from: prev, to: q, width: 0.12, color: line)
                prev = q
            }
        }
        // Each blow: a ring spreading over it from the spot, and a flash there.
        for ping in m.bubblePings {
            let t = game.time - ping.born
            guard t >= 0, t < Mech.bubblePingTime else { continue }
            let n = ping.dir
            let t1 = normalize(cross(abs(n.y) < 0.95 ? float3(0, 1, 0) : float3(1, 0, 0), n)), t2 = cross(n, t1)
            func on(_ a: Float, _ reach: Float) -> float3 {
                let th = reach / R
                return c + (n * cos(th) + (t1 * cos(a) + t2 * sin(a)) * sin(th)) * (R + 0.05)
            }
            let k = (1 - t / Mech.bubblePingTime) * (1 - t / Mech.bubblePingTime)
            let radius = Swift.min(0.6 + t * Mech.bubblePingSpeed * 0.6, R * 1.5), inner = Swift.max(0, radius - 0.8)
            let ring = float3(2.6, 1.4, 0.45) * k
            let sides = 32
            for j in 0..<sides {
                let a0 = Float(j) / Float(sides) * 2 * .pi, a1 = Float(j + 1) / Float(sides) * 2 * .pi
                func pv(_ q: float3, _ b: Float) -> ParticleVertex {
                    ParticleVertex(px: q.x, py: q.y, pz: q.z, u: 0.5, v: 0.5, mode: 3, r: ring.x * b, g: ring.y * b, b: ring.z * b, a: 0)
                }
                let v0 = pv(on(a0, inner), 0.25), v1 = pv(on(a0, radius), 1), v2 = pv(on(a1, radius), 1), v3 = pv(on(a1, inner), 0.25)
                f.particles.append(contentsOf: [v0, v1, v2, v0, v2, v3])
            }
            if t < 0.15 {
                addFlash(to: &f.particles, at: c + n * (R + 0.1), size: 2.4, right: right, up: up, color: float4(5, 2.8, 0.9, 0) * (1 - t / 0.15))
                f.lights.append(DynamicLight(position: c + n * (R + 0.6), radius: 14, color: float3(5, 2.6, 0.8)))
            }
        }
    }
}
