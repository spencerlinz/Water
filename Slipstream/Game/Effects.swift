import Foundation
import simd

/// World-space particles, tracers and decals. All of it is rebuilt into camera-facing quads per frame.
final class Effects {
    struct Particle {
        var pos: float3
        var vel: float3
        var life: Float
        var maxLife: Float
        var size: Float
        var growth: Float
        var color: float4
        var gravity: Float
        var drag: Float
    }

    struct Tracer {
        var a: float3
        var b: float3
        var life: Float
    }

    struct Decal {
        var center: float3
        var right: float3
        var up: float3
        var color: float4
    }

    private(set) var particles: [Particle] = []
    private(set) var tracers: [Tracer] = []
    private(set) var decals: [Decal] = []
    private(set) var pendingLights: [(DynamicLight, Float)] = []
    private var lights: [(light: DynamicLight, life: Float, maxLife: Float)] = []
    private let maxDecals = 180

    func clear() {
        particles.removeAll(keepingCapacity: true)
        tracers.removeAll(keepingCapacity: true)
        decals.removeAll(keepingCapacity: true)
        lights.removeAll(keepingCapacity: true)
    }

    func update(dt: Float) {
        var i = 0
        while i < particles.count {
            particles[i].life -= dt
            if particles[i].life <= 0 {
                particles.swapAt(i, particles.count - 1)
                particles.removeLast()
                continue
            }
            particles[i].vel.y -= particles[i].gravity * dt
            particles[i].vel *= exp(-particles[i].drag * dt)
            particles[i].pos += particles[i].vel * dt
            if particles[i].pos.y < 0.02 {
                particles[i].pos.y = 0.02
                particles[i].vel.y = abs(particles[i].vel.y) * 0.2
            }
            particles[i].size += particles[i].growth * dt
            i += 1
        }
        for t in tracers.indices { tracers[t].life -= dt }
        tracers.removeAll { $0.life <= 0 }
        for l in lights.indices { lights[l].life -= dt }
        lights.removeAll { $0.life <= 0 }
    }

    /// A particle made elsewhere: the trailer's smoke trails and dust.
    func add(_ p: Particle) {
        particles.append(p)
    }

    func addLight(_ pos: float3, color: float3, radius: Float, life: Float) {
        lights.append((DynamicLight(position: pos, radius: radius, color: color), life, life))
    }

    func addTracer(from a: float3, to b: float3) {
        if tracers.count > 64 { tracers.removeFirst() }
        tracers.append(Tracer(a: a, b: b, life: 0.05))
    }

    private func addDecal(at p: float3, normal: float3, size: Float, color: float4) {
        if decals.count >= maxDecals { decals.removeFirst() }
        var t = abs(normal.y) > 0.9 ? float3(1, 0, 0) : normalize(cross(float3(0, 1, 0), normal))
        let a = randf(0, 2 * .pi)
        let b0 = cross(normal, t)
        t = t * cos(a) + b0 * sin(a)
        let b = cross(normal, t)
        decals.append(Decal(center: p + normal * 0.012, right: t * size, up: b * size, color: color))
    }

    func addImpact(at p: float3, normal: float3, metal: Bool) {
        addDecal(at: p, normal: normal, size: 0.055, color: float4(0.0, 0.0, 0.0, 0.85))
        let dust = metal ? float3(0.5, 0.5, 0.5) : float3(0.55, 0.47, 0.36)
        for _ in 0..<5 {
            let v = normal * randf(0.4, 1.8) + float3(randf(-0.7, 0.7), randf(-0.2, 0.9), randf(-0.7, 0.7))
            particles.append(Particle(pos: p + normal * 0.03, vel: v, life: randf(0.25, 0.65), maxLife: 0.65,
                                      size: randf(0.05, 0.1), growth: 0.5,
                                      color: float4(dust.x, dust.y, dust.z, 0.34), gravity: 0.6, drag: 3.5))
        }
        let sparks = metal ? 8 : 2
        for _ in 0..<sparks {
            let v = (normal * randf(1.5, 4) + float3(randf(-2, 2), randf(-1, 3), randf(-2, 2)))
            particles.append(Particle(pos: p + normal * 0.03, vel: v, life: randf(0.08, 0.26), maxLife: 0.26,
                                      size: 0.018, growth: -0.03,
                                      color: float4(3.4, 2.2, 0.8, 0), gravity: 9, drag: 1))
        }
    }

    /// A soldier was hit: a soft puff of grey smoke.
    func addHitSmoke(at p: float3, dir: float3, headshot: Bool) {
        for _ in 0..<(headshot ? 12 : 7) {
            let v = dir * randf(0.2, 1.2) + float3(randf(-0.5, 0.5), randf(0, 0.7), randf(-0.5, 0.5))
            let grey = randf(0.32, 0.5)
            particles.append(Particle(pos: p, vel: v, life: randf(0.3, 0.7), maxLife: 0.7,
                                      size: randf(0.06, 0.12), growth: 0.55,
                                      color: float4(grey, grey, grey, 0.5) * 0.5, gravity: -0.15, drag: 3))
        }
    }

    func addExplosion(at p: float3) {
        addLight(p + float3(0, 1.5, 0), color: float3(40, 25, 10), radius: 36, life: 0.55)
        for _ in 0..<90 {
            let d = normalize(float3(randf(-1, 1), randf(0.05, 1.2), randf(-1, 1)))
            let v = d * randf(4, 19)
            particles.append(Particle(pos: p + float3(0, 0.4, 0), vel: v, life: randf(0.3, 0.95), maxLife: 0.95,
                                      size: randf(0.5, 1.5), growth: 2.8,
                                      color: float4(5.2, 2.5, 0.7, 0), gravity: 0.5, drag: 3.2))
        }
        for _ in 0..<70 {
            let d = normalize(float3(randf(-1, 1), randf(0.1, 1.4), randf(-1, 1)))
            particles.append(Particle(pos: p + float3(0, 0.6, 0), vel: d * randf(2, 10), life: randf(1.8, 4.5), maxLife: 4.5,
                                      size: randf(0.9, 2.2), growth: 1.7,
                                      color: float4(0.09, 0.08, 0.07, 0.52), gravity: -0.4, drag: 1.6))
        }
    }

    /// Much smaller than the charge: a hard flash, a burst of hot fragments and a quick ball of dirty smoke.
    func addGrenadeBlast(at p: float3) {
        addLight(p + float3(0, 0.6, 0), color: float3(24, 15, 6), radius: 15, life: 0.28)
        // Fire from the middle outward, so that the ball stays filled as it grows.
        for i in 0..<40 {
            let d = normalize(float3(randf(-1, 1), randf(-0.1, 1), randf(-1, 1)))
            let speed = i < 18 ? randf(0.2, 2.5) : randf(3, 11)
            particles.append(Particle(pos: p + float3(0, 0.25, 0), vel: d * speed, life: randf(0.1, 0.32), maxLife: 0.32,
                                      size: randf(0.2, 0.55), growth: 2.0,
                                      color: float4(3.6, 2.0, 0.65, 0), gravity: 0.5, drag: 5))
        }
        for _ in 0..<40 {
            let d = normalize(float3(randf(-1, 1), randf(0, 1), randf(-1, 1)))
            particles.append(Particle(pos: p + float3(0, 0.05, 0), vel: d * randf(9, 24), life: randf(0.15, 0.5), maxLife: 0.5,
                                      size: 0.022, growth: -0.03,
                                      color: float4(3.6, 2.3, 0.8, 0), gravity: 9, drag: 1))
        }
        for _ in 0..<30 {
            let d = normalize(float3(randf(-1, 1), randf(0.1, 1.2), randf(-1, 1)))
            let grey = randf(0.07, 0.13)
            particles.append(Particle(pos: p + float3(0, 0.2, 0), vel: d * randf(1, 6), life: randf(0.8, 2.2), maxLife: 2.2,
                                      size: randf(0.35, 0.9), growth: 1.1,
                                      color: float4(grey, grey * 0.92, grey * 0.84, 0.5), gravity: -0.3, drag: 2.2))
        }
    }

    func addScorch(at p: float3, normal: float3) {
        addDecal(at: p, normal: normal, size: 0.8, color: float4(0, 0, 0, 0.6))
    }

    /// Appends all visible effects as billboards.
    func build(into frame: RenderFrame, eye: float3, right: float3, up: float3) {
        func vert(_ p: float3, _ u: Float, _ v: Float, _ mode: Float, _ c: float4) -> ParticleVertex {
            ParticleVertex(px: p.x, py: p.y, pz: p.z, u: u, v: v, mode: mode, r: c.x, g: c.y, b: c.z, a: c.w)
        }
        func quad(_ a: float3, _ b: float3, _ c: float3, _ d: float3, mode: Float, color: float4) {
            let va = vert(a, 0, 0, mode, color), vb = vert(b, 1, 0, mode, color)
            let vc = vert(c, 1, 1, mode, color), vd = vert(d, 0, 1, mode, color)
            frame.particles.append(contentsOf: [va, vb, vc, va, vc, vd])
        }
        for d in decals {
            quad(d.center - d.right + d.up, d.center + d.right + d.up, d.center + d.right - d.up, d.center - d.right - d.up,
                 mode: 0, color: d.color)
        }
        for p in particles {
            let fade = saturate(p.life / p.maxLife)
            let col = float4(p.color.x * fade, p.color.y * fade, p.color.z * fade, p.color.w * fade)
            let r = right * p.size, u = up * p.size
            quad(p.pos - r + u, p.pos + r + u, p.pos + r - u, p.pos - r - u, mode: 0, color: col)
        }
        for t in tracers {
            let dir = t.b - t.a
            let len = length(dir)
            guard len > 0.1 else { continue }
            let toEye = eye - t.a
            var side = cross(dir / len, toEye)
            let l = length(side)
            guard l > 1e-3 else { continue }
            side = side / l * 0.018
            let k = saturate(t.life / 0.05)
            quad(t.a + side, t.b + side, t.b - side, t.a - side, mode: 1, color: float4(6, 4.6, 2.4, 0) * k)
        }
        for l in lights {
            var light = l.light
            light.color *= saturate(l.life / l.maxLife)
            frame.lights.append(light)
        }
    }
}
