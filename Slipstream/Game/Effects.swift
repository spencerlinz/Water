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
        /// Where it comes to rest (the ground under it; the old flat maps' zero if not said).
        var floor: Float = 0.02
        /// Drawn as a solid chip (debris), not a soft puff.
        var solid = false
    }

    /// A car's wreck burning: flames and black smoke for a while, then smoke alone, dying away.
    struct Fire {
        var pos: float3
        var size: Float
        var life: Float
        var maxLife: Float
        var emit: Float = 0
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
    private(set) var fires: [Fire] = []
    private(set) var pendingLights: [(DynamicLight, Float)] = []
    private var lights: [(light: DynamicLight, life: Float, maxLife: Float)] = []
    private let maxDecals = 180

    func clear() {
        fires.removeAll()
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
            if particles[i].pos.y < particles[i].floor {
                particles[i].pos.y = particles[i].floor
                particles[i].vel.y = abs(particles[i].vel.y) * 0.2
                if particles[i].solid { particles[i].vel.x *= 0.4; particles[i].vel.z *= 0.4 }
            }
            particles[i].size += particles[i].growth * dt
            i += 1
        }
        for t in tracers.indices { tracers[t].life -= dt }
        tracers.removeAll { $0.life <= 0 }
        for l in lights.indices { lights[l].life -= dt }
        lights.removeAll { $0.life <= 0 }
        updateFires(dt: dt)
    }

    // MARK: destruction

    func clearFires() { fires.removeAll() }

    func addFire(at p: float3, size: Float, life: Float) {
        // A battle's worth at most: the oldest goes out first.
        if fires.count >= 24 { fires.removeFirst() }
        fires.append(Fire(pos: p, size: size, life: life, maxLife: life))
    }

    private func updateFires(dt: Float) {
        guard !fires.isEmpty else { return }
        for f in fires.indices {
            fires[f].life -= dt
            let left = fires[f].life / fires[f].maxLife
            // Flames for the first two thirds, then embers and smoke.
            let flame = saturate((left - 0.3) / 0.25)
            let smoke = saturate(left / 0.15)
            fires[f].emit += dt * (55 * flame + 9 * smoke)
            let p = fires[f].pos, k = fires[f].size
            while fires[f].emit >= 1 {
                fires[f].emit -= 1
                // Along the wreck's length and across it, more in the middle.
                let spot = p + float3(randf(-1, 1) * randf(0.3, 1.2), randf(-0.1, 0.25), randf(-1, 1) * randf(0.3, 1.2)) * k
                if randf(0, 1) < flame * 0.8 {
                    // Tongues of flame: hot and yellow low down, licking up and thinning to orange.
                    let up = randf(1.2, 3.0)
                    let hot = randf(0.7, 1.15)
                    particles.append(Particle(pos: spot, vel: float3(randf(-0.25, 0.25), up, randf(-0.25, 0.25)), life: randf(0.3, 0.75), maxLife: 0.75,
                                              size: randf(0.16, 0.38) * k, growth: -0.28,
                                              color: float4(4.6, 1.75 * hot, 0.32, 0) * hot, gravity: -2.2, drag: 1.4))
                } else {
                    let grey = randf(0.025, 0.05)
                    particles.append(Particle(pos: spot + float3(0, 0.7, 0) * k, vel: float3(randf(-0.35, 0.35), randf(1.4, 2.8), randf(-0.35, 0.35)),
                                              life: randf(2.5, 5), maxLife: 5, size: randf(0.5, 0.95) * k, growth: 0.95,
                                              color: float4(grey, grey * 0.95, grey * 0.9, 0.6), gravity: -0.3, drag: 0.55))
                }
            }
            // Its light flickers on what is round it.
            if flame > 0.05 && Int.random(in: 0..<3, using: &simRandom) == 0 {
                addLight(p + float3(0, 1.0, 0), color: float3(9, 4.2, 1.2) * flame * randf(0.7, 1.15), radius: 9, life: 0.12)
            }
        }
        fires.removeAll { $0.life <= 0 }
    }

    /// A car going up: hot metal and glass flung out, black lumps of it raining down round it.
    func addCarWreckage(at p: float3) {
        let floor = p.y - 0.5
        for _ in 0..<26 {
            let d = normalize(float3(randf(-1, 1), randf(0.4, 1.6), randf(-1, 1)))
            let dark = randf(0.03, 0.08)
            let life = randf(1.4, 2.6)
            particles.append(Particle(pos: p + float3(0, 0.3, 0), vel: d * randf(5, 13), life: life, maxLife: life * 0.35,
                                      size: randf(0.05, 0.14), growth: 0, color: float4(dark, dark, dark * 0.9, 1), gravity: 13, drag: 0.6,
                                      floor: floor, solid: true))
        }
        for _ in 0..<30 {
            let d = normalize(float3(randf(-1, 1), randf(0.2, 1.4), randf(-1, 1)))
            particles.append(Particle(pos: p + float3(0, 0.3, 0), vel: d * randf(8, 20), life: randf(0.3, 0.9), maxLife: 0.9,
                                      size: 0.025, growth: -0.02, color: float4(4, 2.4, 0.8, 0), gravity: 9, drag: 0.8, floor: floor))
        }
    }

    /// A wall giving way: a cloud of its dust out both sides, and lumps of it, most blown in, falling to the floors.
    /// `center` is in the wall, `out` the way out of it, `color` its broken inside.
    func addBreach(center c: float3, out n: float3, right: float3, radius r: Float, color: float3, floorIn: Float, floorOut: Float, big: Bool) {
        // Dust: thin and brownish grey, billowing out of both sides and hanging.
        let dust = (color * 0.5 + float3(0.2, 0.18, 0.15)) * 0.55
        for k in 0..<(big ? 54 : 34) {
            let a = randf(0, 2 * .pi), d = sqrt(randf(0, 1)) * r
            let at = c + right * (cos(a) * d) + float3(0, sin(a) * d, 0)
            let inward = k % 3 != 0
            let v = n * (inward ? -randf(1.5, 6) : randf(1.5, 5)) + right * randf(-2, 2) + float3(0, randf(-0.4, 1.4), 0)
            let alpha = randf(0.22, 0.4)
            particles.append(Particle(pos: at, vel: v, life: randf(2, 4.5), maxLife: 4.5, size: randf(0.4, 1.0) * (big ? 1 : 0.75), growth: 1.6,
                                      color: float4(dust.x * alpha, dust.y * alpha, dust.z * alpha, alpha), gravity: -0.04, drag: 1.6,
                                      floor: inward ? floorIn : floorOut))
        }
        for k in 0..<(big ? 42 : 24) {
            let a = randf(0, 2 * .pi), d = sqrt(randf(0, 1)) * r * 0.9
            let at = c + right * (cos(a) * d) + float3(0, sin(a) * d, 0)
            let inward = k % 4 != 0
            let v = n * (inward ? -randf(3, 11) : randf(2, 7)) + right * randf(-2.5, 2.5) + float3(0, randf(-0.5, 3.5), 0)
            let shade = randf(0.55, 1.05)
            let life = randf(1.8, 3.2)
            particles.append(Particle(pos: at, vel: v, life: life, maxLife: life * 0.3, size: randf(0.035, 0.11) * (big ? 1 : 0.8), growth: 0,
                                      color: float4(color.x * shade, color.y * shade, color.z * shade, 1), gravity: 11, drag: 0.4,
                                      floor: inward ? floorIn : floorOut, solid: true))
        }
    }

    /// Takes away the marks on what is no longer there (a hole blown through them).
    func removeDecals(where gone: (float3) -> Bool) {
        decals.removeAll { gone($0.center) }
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
            quad(p.pos - r + u, p.pos + r + u, p.pos + r - u, p.pos - r - u, mode: p.solid ? 3 : 0, color: col)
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
