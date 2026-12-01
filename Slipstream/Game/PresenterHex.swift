import Foundation
import simd

/// Mech Royale's walls in the world (`HexRoyale.swift`): a glowing curtain along each side between hexes that stands,
/// see-through, from below the ground to high in the sky, with a honeycomb shimmer running through it and a bright
/// seam on the ground. Where a shot strikes one, a ring of light spreads out from the spot.
extension Presenter {
    /// Teal, apart from the ring's blue.
    static let hexWallColor = float3(0.2, 1.0, 0.8)

    func addHexWalls(_ f: RenderFrame, _ hx: HexState, eye: float3) {
        // The hexes the bombers have been at, for the shaders to bring down and char. One bombed flat before this Mac saw
        // the bombs (joined part way) is down already.
        let hit = (0..<HexBoard.count).filter { hx.flattened[$0] || hx.struckAt[$0] >= 0 }
        if !hit.isEmpty {
            f.hexBoard = float4(hx.board.centers[0].x, hx.board.centers[0].y, hx.board.size, 1)
            for k in f.hexStruck.indices { f.hexStruck[k] = -1 }
            for h in hit {
                let slot = hx.board.burnBit(h)
                f.hexStruck[slot] = hx.struckAt[h] >= 0 ? hx.struckAt[h] : -1000
                f.hexBase[slot] = hx.lowGround[h]
            }
        }
        let e2 = float2(eye.x, eye.z)
        let t = game.time
        let rows: [Float] = [-20, 0, 1.0, 5, 16, 40, 100, 240, 520]
        let fade: [Float] = [1.0, 1.0, 1.0, 0.8, 0.5, 0.28, 0.12, 0.04, 0]
        let base = Presenter.hexWallColor * 0.13 * ringGlow
        /// A vertex of the wall: the honeycomb (particle mode 4) is laid on in metres along it and up it, drifting up.
        func v(_ p: float2, _ y: Float, _ along: Float, _ up: Float, _ k: Float) -> ParticleVertex {
            ParticleVertex(px: p.x, py: y, pz: p.y, u: along, v: up - t * 1.2, mode: 4, r: base.x * k, g: base.y * k, b: base.z * k, a: 0)
        }
        /// Slow bands of light drifting along and up through it.
        func shimmer(_ along: Float, _ y: Float) -> Float {
            0.78 + 0.14 * sin(along * 0.03 + t * 0.7) + 0.1 * sin(y * 0.05 - t * 1.3 + along * 0.01)
        }
        // High over the city the curtains are too thin to see: each wall is drawn as a glowing band on the ground too,
        // wider the further off.
        let high = eye.y - (game.world.terrain?.height(eye.x, eye.z) ?? 0) > 120
        for wall in hx.standingWalls() {
            let ab = wall.b - wall.a
            let len = length(ab)
            if high {
                let across = normalize(float2(-ab.y, ab.x))
                let pieces = 24
                for k in 0..<pieces {
                    let p0 = wall.a + ab * Float(k) / Float(pieces), p1 = wall.a + ab * Float(k + 1) / Float(pieces)
                    let mid: float2 = (p0 + p1) * 0.5
                    let off: Float = length(mid - e2) * 0.004 + abs(eye.y) * 0.002
                    let w: Float = simd_clamp(off, 2, 14)
                    let g0 = (game.world.terrain?.height(p0.x, p0.y) ?? 0) + 1, g1 = (game.world.terrain?.height(p1.x, p1.y) ?? 0) + 1
                    let k0: Float = 1.3
                    func gv(_ p: float2, _ y: Float) -> ParticleVertex {
                        ParticleVertex(px: p.x, py: y, pz: p.y, u: 0.5, v: 0.5, mode: 3, r: base.x * k0, g: base.y * k0, b: base.z * k0, a: 0)
                    }
                    let a = gv(p0 - across * w, g0), b = gv(p1 - across * w, g1), c = gv(p1 + across * w, g1), d = gv(p0 + across * w, g0)
                    f.particles.append(contentsOf: [a, b, c, a, c, d])
                }
            }
            let s = simd_clamp(dot(e2 - wall.a, ab) / (len * len), 0, 1)
            let dist = length(wall.a + ab * s - e2)
            guard dist < 1500 else { continue }
            // Pieces about 15 m long near the eye, longer further off.
            let pieces = Swift.max(8, Swift.min(64, Int(len / (dist < 250 ? 15 : 35))))
            let fadeFar = saturate((1500 - dist) / 400)
            for k in 0..<pieces {
                let f0 = Float(k) / Float(pieces), f1 = Float(k + 1) / Float(pieces)
                let p0 = wall.a + ab * f0, p1 = wall.a + ab * f1
                let g0 = game.world.terrain?.height(p0.x, p0.y) ?? 0, g1 = game.world.terrain?.height(p1.x, p1.y) ?? 0
                for row in 0..<(rows.count - 1) {
                    let y0 = rows[row], y1 = rows[row + 1]
                    let seam: Float = row == 1 ? 2.4 : 1
                    let k00 = fade[row] * shimmer(f0 * len, y0) * seam * fadeFar, k10 = fade[row] * shimmer(f1 * len, y0) * seam * fadeFar
                    let k01 = fade[row + 1] * shimmer(f0 * len, y1) * seam * fadeFar, k11 = fade[row + 1] * shimmer(f1 * len, y1) * seam * fadeFar
                    let a = v(p0, g0 + y0, f0 * len, y0, k00), b = v(p1, g1 + y0, f1 * len, y0, k10)
                    let c = v(p1, g1 + y1, f1 * len, y1, k11), d = v(p0, g0 + y1, f0 * len, y1, k01)
                    f.particles.append(contentsOf: [a, b, c, a, c, d])
                }
            }
        }
        addHexBombers(f, hx, eye: eye)
        // Where shots struck it: a ring of light spreading on the wall, and a flash at the spot.
        let now = game.royale?.time ?? 0
        for ping in hx.pings {
            let age = now - ping.born
            guard age >= 0, age < 1.2, length(ping.p - eye) < 400 else { continue }
            let along = float3(-ping.n.z, 0, ping.n.x), up = float3(0, 1, 0)
            let radius = 0.4 + age * 7
            let k = (1 - age / 1.2) * (1 - age / 1.2)
            let col = float3(0.5, 1.6, 1.3) * k
            let n = 28
            for i in 0..<n {
                let a0 = Float(i) / Float(n) * 2 * .pi, a1 = Float(i + 1) / Float(n) * 2 * .pi
                let d0 = along * cos(a0) + up * sin(a0), d1 = along * cos(a1) + up * sin(a1)
                let inner: Float = Swift.max(0, radius - 0.35), outer = radius
                func pv(_ q: float3, _ b: Float) -> ParticleVertex {
                    ParticleVertex(px: q.x, py: q.y, pz: q.z, u: 0.5, v: 0.5, mode: 3, r: col.x * b, g: col.y * b, b: col.z * b, a: 0)
                }
                let a = pv(ping.p + d0 * inner, 0.3), b = pv(ping.p + d0 * outer, 1), c = pv(ping.p + d1 * outer, 1), d = pv(ping.p + d1 * inner, 0.3)
                f.particles.append(contentsOf: [a, b, c, a, c, d])
            }
            if age < 0.12 { f.lights.append(DynamicLight(position: ping.p + ping.n * 0.3, radius: 5, color: float3(0.6, 2.2, 1.8))) }
        }
    }

    /// The bombers over the hexes left behind (`HexGame.hexSchedule`): a jet for each bomb, coming in low over the city
    /// with its burners lit, and the bomb falling from it. Where each goes off is the game's (`presentHexBomb`).
    func addHexBombers(_ f: RenderFrame, _ hx: HexState, eye: float3) {
        // A hex's bomb: a white flash over everything, full for a moment and fading over a couple of seconds, more the
        // nearer it is and the more it is in front. The hex comes down under it.
        let look = viewForward(yaw: f.yaw, pitch: f.pitch)
        for b in hx.blasts {
            let age = game.time - b.at
            guard age >= 0, age < 4 else { continue }
            let to = b.p + float3(0, 120, 0) - eye
            // Full from the hex next door (its middle is under a kilometre off), gone by the far side of the city.
            let near = saturate((2200 - length(to)) / 1400)
            let facing = Swift.max(0, dot(look, normalize(to)))
            let w = 0.97 * near * (0.55 + 0.45 * facing) * (age < 0.15 ? 1 : exp(-(age - 0.15) * 1.5))
            if w > f.flash.w { f.flash = float4(1, 0.96, 0.88, Swift.min(w, 0.97)) }
        }
        guard !hx.bombs.isEmpty else { return }
        let jet = renderer.models.model("bomber"), bomb = renderer.models.model("bomber_bomb")
        for b in hx.bombs {
            let tau = hx.bombClock - (b.at - HexRules.bombFall)
            guard tau > -9, tau < 7 else { continue }
            let yaw = atan2(-b.heading.x, -b.heading.y)
            let at = b.jet(at: tau)
            if length(at - eye) < 3000 {
                // A slight bank as it comes over, and the nose up a touch once the bomb is away.
                let bank = 0.25 * sin(Swift.min(Swift.max(tau, -3), 3) * 0.5)
                let m = float4x4(translation: at) * float4x4(rotationY: yaw) * float4x4(rotationZ: bank) * float4x4(rotationX: tau > 0 ? Swift.min(tau * 0.04, 0.12) : 0)
                f.items.append(DrawItem(model: jet, matrix: m * float4x4(translation: -jet.bounds.center), vertexLight: true))
                // The burners.
                for side: Float in [-0.62, 0.62] {
                    f.lights.append(DynamicLight(position: m.transformPoint(float3(side, 0.02, 9)), radius: 14, color: float3(3.2, 1.6, 0.6)))
                }
            }
            if tau >= 0 && tau < HexRules.bombFall {
                let fall = b.fall(at: tau)
                guard length(fall.pos - eye) < 2500 else { continue }
                // Nose along the way it falls.
                let z = -fall.dir, x = normalize(cross(float3(0, 1, 0), z) + float3(1e-4, 0, 0)), y = cross(z, x)
                let basis = float4x4(columns: (float4(x, 0), float4(y, 0), float4(z, 0), float4(fall.pos, 1)))
                f.items.append(DrawItem(model: bomb, matrix: basis * float4x4(translation: -bomb.bounds.center), vertexLight: true))
            }
        }
    }
}
