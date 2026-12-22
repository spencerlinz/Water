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

    /// SYLVARA's shot (`MechSylvara.swift`): a bolt of blue-white light from the rifle to where it landed, fading.
    struct Beam {
        var a: float3
        var b: float3
        var life: Float
        /// SYLVARA's MK-Ultra Shot: violet (`MindControl.swift`).
        var mind = false
        /// SYLVARA's special rounds (`SylvaraRounds.swift`): the glow round the beam and its core, in their colour.
        var tint: (glow: float4, core: float4)?
        static let time: Float = 0.45
    }

    struct Decal {
        var center: float3
        var right: float3
        var up: float3
        var color: float4
        /// The barrel it is on (`Game.barrels`), which carries it as it slides and turns; -1 on what stays put.
        var barrel = -1
    }

    /// Which barrel a bullet's mark at this point is on, if any (`Barrels.swift`): the mark goes where the barrel goes.
    var decalBarrel: ((float3) -> Int?)?

    private(set) var particles: [Particle] = []
    private(set) var tracers: [Tracer] = []
    private(set) var beams: [Beam] = []
    private(set) var decals: [Decal] = []
    private(set) var fires: [Fire] = []
    private(set) var pendingLights: [(DynamicLight, Float)] = []
    private var lights: [(light: DynamicLight, life: Float, maxLife: Float)] = []
    private let maxDecals = 180

    func clear() {
        fires.removeAll()
        particles.removeAll(keepingCapacity: true)
        tracers.removeAll(keepingCapacity: true)
        beams.removeAll(keepingCapacity: true)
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
        for k in beams.indices { beams[k].life -= dt }
        beams.removeAll { $0.life <= 0 }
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

    /// The marks on barrel `i`, moved as it has: `m` takes where it was to where it is.
    func carryDecals(onBarrel i: Int, by m: float4x4) {
        for k in decals.indices where decals[k].barrel == i {
            decals[k].center = m.transformPoint(decals[k].center)
            decals[k].right = m.transformDir(decals[k].right)
            decals[k].up = m.transformDir(decals[k].up)
        }
    }

    /// The marks on barrel `i` moved where `f` takes them (a dent pushing in the surface under them).
    func moveDecals(onBarrel i: Int, _ f: (float3) -> float3) {
        for k in decals.indices where decals[k].barrel == i { decals[k].center = f(decals[k].center) }
    }

    /// The marks on barrel `i` (every barrel's, with nil) taken away: it has gone up, or they are all back home.
    func removeDecals(onBarrel i: Int?) {
        decals.removeAll { i == nil ? $0.barrel >= 0 : $0.barrel == i }
    }

    /// A particle made elsewhere: the trailer's smoke trails and dust.
    func add(_ p: Particle) {
        particles.append(p)
    }

    func addLight(_ pos: float3, color: float3, radius: Float, life: Float) {
        lights.append((DynamicLight(position: pos, radius: radius, color: color), life, life))
    }

    func addBeam(from a: float3, to b: float3, mind: Bool = false, tint: (glow: float4, core: float4)? = nil) {
        if beams.count > 8 { beams.removeFirst() }
        beams.append(Beam(a: a, b: b, life: Beam.time, mind: mind, tint: tint))
        if mind || tint != nil { return }
        // Sparks of light hanging along it a moment, and the air lit round the muzzle.
        let d = b - a
        let n = Int(Swift.min(40, length(d) / 6))
        for k in 0..<n {
            let p = a + d * (Float(k) + randf(0, 1)) / Float(Swift.max(n, 1))
            particles.append(Particle(pos: p, vel: float3(randf(-0.4, 0.4), randf(0, 0.6), randf(-0.4, 0.4)), life: randf(0.25, 0.6), maxLife: 0.6,
                                      size: randf(0.08, 0.16), growth: 0.3, color: float4(1.2, 2.6, 6, 0), gravity: 0, drag: 2))
        }
    }

    /// SYLVARA's rifle firing: a hard blue-white flash at the muzzle brake, a ring of smoke blown out of its ports.
    /// A mech coming down onto the ground: a low ring of dust rolling out from under it, rising a little and hanging.
    /// `strength` 0–1, how hard it came down.
    func addLandingDust(at p: float3, ground: Float, radius r: Float, strength k: Float) {
        // Grey-brown street dust, thin: lit by the sun, anything paler reads as a pool of light.
        let dust = float3(0.17, 0.155, 0.135)
        for _ in 0..<Int(14 + 22 * k) {
            let a = randf(0, 2 * .pi)
            let out = float3(cos(a), 0, sin(a))
            let at = float3(p.x, ground + randf(0.2, 0.8), p.z) + out * (r * randf(0.4, 1.0))
            let v = out * randf(1.5, 5) * (0.6 + 0.8 * k) + float3(0, randf(0.8, 2.6) * (0.6 + 0.4 * k), 0)
            let alpha = randf(0.1, 0.22)
            let life = randf(1.4, 2.8)
            particles.append(Particle(pos: at, vel: v, life: life, maxLife: 2.8, size: randf(0.6, 1.3) * (0.7 + 0.5 * k), growth: 1.8,
                                      color: float4(dust.x * alpha, dust.y * alpha, dust.z * alpha, alpha), gravity: -0.15, drag: 1.8,
                                      floor: ground + 0.05))
        }
    }

    func addSylvaraFlash(at p: float3) {
        addLight(p, color: float3(6, 10, 18), radius: 24, life: 0.2)
        for _ in 0..<4 {
            particles.append(Particle(pos: p, vel: float3(randf(-1, 1), randf(-1, 1), randf(-1, 1)), life: randf(0.06, 0.12), maxLife: 0.12,
                                      size: randf(0.9, 1.6), growth: 4, color: float4(3, 5.5, 11, 0), gravity: 0, drag: 8))
        }
        for k in 0..<14 {
            let a = Float(k) / 14 * 2 * .pi
            let d = float3(cos(a), sin(a) * 0.6 + 0.2, sin(a) * 0.3)
            let shade = randf(0.2, 0.3)
            particles.append(Particle(pos: p, vel: d * randf(3, 7), life: randf(0.6, 1.2), maxLife: 1.2,
                                      size: randf(0.4, 0.8), growth: 1.6, color: float4(shade, shade, shade * 1.05, 0.4), gravity: -0.3, drag: 2.4))
        }
    }

    func addTracer(from a: float3, to b: float3) {
        if tracers.count > 64 { tracers.removeFirst() }
        tracers.append(Tracer(a: a, b: b, life: 0.05))
    }

    /// The marks within `r` of a point go (a door's, as it swings away from under them).
    func removeDecals(near p: float3, _ r: Float) {
        decals.removeAll { $0.barrel < 0 && length_squared($0.center - p) < r * r }
    }

    private func addDecal(at p: float3, normal: float3, size: Float, color: float4, barrel: Int = -1) {
        if decals.count >= maxDecals { decals.removeFirst() }
        var t = abs(normal.y) > 0.9 ? float3(1, 0, 0) : normalize(cross(float3(0, 1, 0), normal))
        let a = randf(0, 2 * .pi)
        let b0 = cross(normal, t)
        t = t * cos(a) + b0 * sin(a)
        let b = cross(normal, t)
        decals.append(Decal(center: p + normal * 0.012, right: t * size, up: b * size, color: color, barrel: barrel))
    }

    /// A bullet's strike: its hole (`size` half across, by the round's width: `WeaponDef.holeSize`), dust and sparks.
    func addImpact(at p: float3, normal: float3, metal: Bool, size: Float = 0.055) {
        addDecal(at: p, normal: normal, size: size, color: float4(0.0, 0.0, 0.0, 0.85), barrel: decalBarrel?(p) ?? -1)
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

    /// A small crack in the ground (a blade driven down into it): a dark bruise, thin dark lines running out from it
    /// unevenly, chips thrown up, and a low ring of dust rolling out.
    func addCrack(at p: float3, normal n: float3) {
        let t0 = abs(n.y) > 0.9 ? float3(1, 0, 0) : normalize(cross(float3(0, 1, 0), n))
        let b0 = cross(n, t0)
        func mark(_ c: float3, along d: float3, length: Float, width: Float, alpha: Float) {
            if decals.count >= maxDecals { decals.removeFirst() }
            decals.append(Decal(center: c + n * 0.012, right: d * length, up: cross(n, d) * width, color: float4(0, 0, 0, alpha)))
        }
        mark(p, along: t0, length: 0.2, width: 0.2, alpha: 0.5)
        let arms = 6 + Int(randf(0, 3))
        for k in 0..<arms {
            var a = Float(k) / Float(arms) * 2 * .pi + randf(-0.3, 0.3)
            var c = p
            // Each line in two or three short kinked pieces, thinning as it goes.
            for piece in 0..<(2 + Int(randf(0, 2))) {
                a += randf(-0.45, 0.45)
                let d = t0 * cos(a) + b0 * sin(a)
                let len = randf(0.12, 0.24) * (1 - Float(piece) * 0.2)
                c += d * len
                mark(c, along: d, length: len, width: randf(0.012, 0.022) * (1 - Float(piece) * 0.25), alpha: 0.75)
                c += d * len
            }
        }
        // Chips, and dust rolling out low.
        for _ in 0..<10 {
            let v = n * randf(1.5, 3.5) + (t0 * randf(-1, 1) + b0 * randf(-1, 1)) * 1.6
            particles.append(Particle(pos: p + n * 0.05, vel: v, life: randf(0.35, 0.7), maxLife: 0.7, size: randf(0.02, 0.04), growth: 0,
                                      color: float4(0.22, 0.2, 0.18, 1), gravity: 9, drag: 0.6))
        }
        for k in 0..<14 {
            let a = Float(k) / 14 * 2 * .pi + randf(-0.2, 0.2)
            let d = t0 * cos(a) + b0 * sin(a)
            particles.append(Particle(pos: p + n * 0.08 + d * 0.15, vel: d * randf(1.2, 2.6) + n * randf(0.1, 0.5),
                                      life: randf(0.6, 1.2), maxLife: 1.2, size: randf(0.12, 0.22), growth: 0.9,
                                      color: float4(0.55, 0.5, 0.43, 0.32), gravity: -0.1, drag: 2.6))
        }
    }

    /// A bullet glancing off a blade: a burst of bright sparks thrown back the way it came, and a flash. No hole.
    func addDeflect(at p: float3, normal: float3) {
        addLight(p, color: float3(9, 7, 4), radius: 4, life: 0.07)
        for _ in 0..<14 {
            let v = normal * randf(2, 6) + float3(randf(-2.5, 2.5), randf(-1, 3.5), randf(-2.5, 2.5))
            particles.append(Particle(pos: p, vel: v, life: randf(0.1, 0.32), maxLife: 0.32,
                                      size: randf(0.014, 0.024), growth: -0.03,
                                      color: float4(3.8, 2.8, 1.3, 0), gravity: 9, drag: 1))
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

    /// Mech Royale's bomb on a hex (`HexGame.swift`): a fireball the size of a city block rising as it burns, a column
    /// of smoke climbing into a mushroom cap half a kilometre up with its underside lit for the first seconds, and a
    /// shockwave of dust racing out across the hex. The flash over the picture is drawn by the presenter.
    func addMegaBlast(at p: float3) {
        addLight(p + float3(0, 150, 0), color: float3(2600, 2000, 1300), radius: 2000, life: 2.5)
        for _ in 0..<70 {
            let d = normalize(float3(randf(-1, 1), randf(0.05, 1.0), randf(-1, 1)))
            particles.append(Particle(pos: p + float3(0, 30, 0) + d * randf(0, 60), vel: d * randf(60, 240), life: randf(2.0, 4.5), maxLife: 4.5,
                                      size: randf(80, 170), growth: 2.5, color: float4(7, 4.2, 1.6, 0), gravity: -8, drag: 1.8, floor: p.y))
        }
        for k in 0..<45 {
            let h = Float(k) / 45
            particles.append(Particle(pos: p + float3(randf(-40, 40), h * 60, randf(-40, 40)), vel: float3(randf(-6, 6), 60 + 140 * h, randf(-6, 6)),
                                      life: randf(14, 22), maxLife: 22, size: randf(70, 120), growth: 1.6, color: float4(0.09, 0.08, 0.07, 0.65),
                                      gravity: 0, drag: 0.35, floor: p.y))
        }
        for k in 0..<60 {
            let a = Float(k) / 60 * 2 * .pi, r = randf(0.3, 1)
            let spread = float3(cos(a), 0, sin(a))
            particles.append(Particle(pos: p + spread * 40 * r + float3(0, 80, 0), vel: spread * randf(30, 70) + float3(0, randf(150, 220), 0),
                                      life: randf(16, 26), maxLife: 26, size: randf(140, 240), growth: 1.4, color: float4(0.12, 0.1, 0.09, 0.6),
                                      gravity: 0, drag: 0.4, floor: p.y))
            if k % 2 == 0 {
                particles.append(Particle(pos: p + spread * 40 * r + float3(0, 70, 0), vel: spread * randf(30, 60) + float3(0, randf(140, 200), 0),
                                          life: randf(3, 5), maxLife: 5, size: randf(120, 200), growth: 1.3, color: float4(4, 1.8, 0.45, 0),
                                          gravity: 0, drag: 0.4, floor: p.y))
            }
        }
        for k in 0..<90 {
            let a = Float(k) / 90 * 2 * .pi + randf(-0.03, 0.03)
            let d = float3(cos(a), 0.03, sin(a))
            particles.append(Particle(pos: p + float3(0, 8, 0) + d * 40, vel: d * randf(300, 420), life: randf(3, 6), maxLife: 6,
                                      size: randf(50, 90), growth: 2.2, color: float4(0.4, 0.34, 0.27, 0.5), gravity: 0, drag: 1.0, floor: p.y))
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

    /// On top of a grenade's blast, for a launcher's or a mech's rocket: a fireball twice the size, burning pieces
    /// flung out and falling, black lumps, a ring of dust kicked up off the ground (`ground`, if it is close under it)
    /// and a column of dirty smoke.
    func addRocketBlast(at p: float3, ground: Float?) {
        addLight(p + float3(0, 1.0, 0), color: float3(34, 21, 8), radius: 26, life: 0.42)
        let floor = ground ?? (p.y - 3)
        for i in 0..<56 {
            let d = normalize(float3(randf(-1, 1), randf(-0.05, 1.1), randf(-1, 1)))
            let speed = i < 24 ? randf(0.3, 3.5) : randf(4, 15)
            particles.append(Particle(pos: p + float3(0, 0.4, 0), vel: d * speed, life: randf(0.16, 0.48), maxLife: 0.48,
                                      size: randf(0.4, 1.0), growth: 2.5, color: float4(4.2, 2.2, 0.7, 0), gravity: 0.4, drag: 4.5))
        }
        for _ in 0..<26 {
            let d = normalize(float3(randf(-1, 1), randf(0.3, 1.5), randf(-1, 1)))
            let life = randf(0.6, 1.5)
            particles.append(Particle(pos: p + float3(0, 0.3, 0), vel: d * randf(6, 17), life: life, maxLife: life,
                                      size: randf(0.035, 0.07), growth: -0.02, color: float4(3.4, 1.7, 0.5, 0), gravity: 9.8, drag: 0.7, floor: floor))
        }
        for _ in 0..<18 {
            let d = normalize(float3(randf(-1, 1), randf(0.3, 1.6), randf(-1, 1)))
            let dark = randf(0.03, 0.08)
            let life = randf(1.4, 2.6)
            particles.append(Particle(pos: p + float3(0, 0.3, 0), vel: d * randf(5, 13), life: life, maxLife: life * 0.35,
                                      size: randf(0.05, 0.13), growth: 0, color: float4(dark, dark, dark * 0.9, 1), gravity: 12, drag: 0.6,
                                      floor: floor, solid: true))
        }
        if let g = ground {
            for k in 0..<36 {
                let a = Float(k) / 36 * 2 * .pi + randf(-0.08, 0.08)
                let d = float3(cos(a), 0, sin(a))
                let alpha = randf(0.22, 0.38)
                let c = float3(0.36, 0.33, 0.29) * alpha
                particles.append(Particle(pos: float3(p.x, g + 0.25, p.z) + d * 0.6, vel: d * randf(5, 11) + float3(0, randf(0.5, 1.6), 0),
                                          life: randf(1.6, 3.2), maxLife: 3.2, size: randf(0.6, 1.3), growth: 1.7,
                                          color: float4(c.x, c.y, c.z, alpha), gravity: -0.05, drag: 2.2, floor: g))
            }
        }
        for _ in 0..<26 {
            let grey = randf(0.07, 0.12)
            particles.append(Particle(pos: p + float3(randf(-0.6, 0.6), 0.6, randf(-0.6, 0.6)), vel: float3(randf(-1.2, 1.2), randf(2, 5), randf(-1.2, 1.2)),
                                      life: randf(2.5, 5), maxLife: 5, size: randf(0.7, 1.5), growth: 1.3,
                                      color: float4(grey, grey * 0.93, grey * 0.86, 0.55), gravity: -0.35, drag: 1.4))
        }
    }

    func addScorch(at p: float3, normal: float3, size: Float = 0.8) {
        addDecal(at: p, normal: normal, size: size, color: float4(0, 0, 0, 0.6))
    }

    /// PHASM's bomblet going off (`MechPhasm.swift`), two dozen together over a circle: each a fireball bigger than a
    /// mech rocket's, climbing as it burns, with tongues of fire shot up out of it (each dim enough that two dozen
    /// together stay fire, not white); burning pieces, earth and stones flung high, plumes of dirt falling back, a ring
    /// of dust racing out over the ground (`ground`, if it is close under it) and black smoke climbing out of it all
    /// and hanging over the lot.
    func addBombletBlast(at p: float3, ground: Float?) {
        addLight(p + float3(0, 2, 0), color: float3(28, 15, 5), radius: 28, life: 0.55)
        let floor = ground ?? (p.y - 3)
        for i in 0..<44 {
            let d = normalize(float3(randf(-1, 1), randf(0.1, 1.6), randf(-1, 1)))
            let speed = i < 18 ? randf(0.5, 4) : randf(5, 15)
            particles.append(Particle(pos: p + float3(0, 0.5, 0), vel: d * speed, life: randf(0.35, 0.9), maxLife: 0.9,
                                      size: randf(0.7, 1.5), growth: 2.6, color: float4(2.4, 1.0, 0.24, 0), gravity: -8, drag: 3.0, floor: floor))
        }
        for _ in 0..<16 {
            particles.append(Particle(pos: p + float3(0, 0.6, 0), vel: float3(randf(-2.5, 2.5), randf(14, 24), randf(-2.5, 2.5)),
                                      life: randf(0.6, 1.1), maxLife: 1.1, size: randf(0.7, 1.4), growth: 2.0,
                                      color: float4(2.6, 1.05, 0.22, 0), gravity: -3, drag: 2.0, floor: floor))
        }
        for _ in 0..<30 {
            let d = normalize(float3(randf(-1, 1), randf(0.6, 2.2), randf(-1, 1)))
            let life = randf(0.9, 2.0)
            particles.append(Particle(pos: p + float3(0, 0.3, 0), vel: d * randf(10, 26), life: life, maxLife: life,
                                      size: randf(0.04, 0.08), growth: -0.02, color: float4(3.6, 1.7, 0.45, 0), gravity: 9.8, drag: 0.6, floor: floor))
        }
        for _ in 0..<28 {
            let d = normalize(float3(randf(-1, 1), randf(1.0, 3.0), randf(-1, 1)))
            let dark = randf(0.04, 0.09)
            let life = randf(1.6, 3.0)
            particles.append(Particle(pos: p + float3(0, 0.2, 0), vel: d * randf(8, 20), life: life, maxLife: life * 0.35,
                                      size: randf(0.06, 0.2), growth: 0, color: float4(dark, dark * 0.85, dark * 0.7, 1), gravity: 12, drag: 0.5,
                                      floor: floor, solid: true))
        }
        for _ in 0..<12 {
            let alpha = randf(0.55, 0.7)
            let c = float3(0.16, 0.12, 0.08) * alpha
            particles.append(Particle(pos: p + float3(randf(-0.6, 0.6), 0.4, randf(-0.6, 0.6)), vel: float3(randf(-2.5, 2.5), randf(9, 16), randf(-2.5, 2.5)),
                                      life: randf(1.4, 2.4), maxLife: 2.4, size: randf(0.6, 1.2), growth: 1.4,
                                      color: float4(c.x, c.y, c.z, alpha), gravity: 7, drag: 1.0, floor: floor))
        }
        if let g = ground {
            for k in 0..<30 {
                let a = Float(k) / 30 * 2 * .pi + randf(-0.1, 0.1)
                let d = float3(cos(a), 0, sin(a))
                let alpha = randf(0.22, 0.34)
                let c = float3(0.26, 0.23, 0.19) * alpha
                particles.append(Particle(pos: float3(p.x, g + 0.3, p.z) + d * 0.8, vel: d * randf(9, 18) + float3(0, randf(0.6, 2), 0),
                                          life: randf(1.8, 3.4), maxLife: 3.4, size: randf(0.9, 1.7), growth: 2.0,
                                          color: float4(c.x, c.y, c.z, alpha), gravity: -0.05, drag: 2.0, floor: g))
            }
        }
        for _ in 0..<16 {
            let grey = randf(0.025, 0.05)
            particles.append(Particle(pos: p + float3(randf(-1, 1), 1.5, randf(-1, 1)), vel: float3(randf(-1.2, 1.2), randf(4, 9), randf(-1.2, 1.2)),
                                      life: randf(5, 9), maxLife: 9, size: randf(1.2, 2.2), growth: 1.3,
                                      color: float4(grey, grey * 0.94, grey * 0.88, 0.7), gravity: -0.4, drag: 0.7))
        }
    }

    // MARK: the ANVIL's

    /// A plasma bolt bursting: a hard blue-white flash that lights what is round it, a spray of hot sparks, a puff of
    /// ionised haze, and on a surface (`normal` not zero) a scorch with a glowing rim for a moment.
    func addPlasmaHit(at p: float3, normal: float3) {
        let surface = length_squared(normal) > 0.25
        let n = surface ? normalize(normal) : float3(0, 1, 0)
        addLight(p + n * 0.6, color: float3(4, 8, 20), radius: 13, life: 0.3)
        // A small hot core that blooms and is gone, and a spray of sparks.
        for _ in 0..<5 {
            let d = normalize(n * randf(0.3, 1) + float3(randf(-1, 1), randf(-0.5, 1), randf(-1, 1)))
            particles.append(Particle(pos: p + n * 0.1, vel: d * randf(0.3, 1.5), life: randf(0.08, 0.18), maxLife: 0.18,
                                      size: randf(0.18, 0.32), growth: 2.4, color: float4(0.9, 1.9, 5.2, 0), gravity: 0, drag: 6))
        }
        for _ in 0..<22 {
            let d = normalize(n * randf(0.2, 1.2) + float3(randf(-1, 1), randf(-0.6, 1), randf(-1, 1)))
            particles.append(Particle(pos: p + n * 0.05, vel: d * randf(5, 15), life: randf(0.15, 0.5), maxLife: 0.5,
                                      size: 0.025, growth: -0.03, color: float4(2.2, 3.8, 8, 0), gravity: 7, drag: 1.2))
        }
        for _ in 0..<7 {
            let d = normalize(n + float3(randf(-0.8, 0.8), randf(0, 0.8), randf(-0.8, 0.8)))
            let grey = randf(0.05, 0.09)
            particles.append(Particle(pos: p + n * 0.15, vel: d * randf(0.5, 2), life: randf(0.7, 1.5), maxLife: 1.5,
                                      size: randf(0.2, 0.4), growth: 0.8, color: float4(grey, grey * 1.05, grey * 1.2, 0.3), gravity: -0.4, drag: 2))
        }
        guard surface else { return }
        addDecal(at: p, normal: n, size: 0.45, color: float4(0, 0, 0, 0.7))
        // The rim stays hot a moment.
        for _ in 0..<5 {
            let a = randf(0, 2 * .pi)
            let t = abs(n.y) > 0.9 ? float3(1, 0, 0) : normalize(cross(float3(0, 1, 0), n))
            let b = cross(n, t)
            particles.append(Particle(pos: p + n * 0.04 + (t * cos(a) + b * sin(a)) * randf(0.1, 0.3), vel: .zero, life: randf(0.4, 0.9), maxLife: 0.9,
                                      size: randf(0.05, 0.1), growth: -0.05, color: float4(2.6, 1.2, 0.35, 0), gravity: 0, drag: 0))
        }
    }

    /// The ANVIL's cannons venting: `amount` puffs of steam (fractions carry over at random) blown out along `dir`, lit
    /// blue-white from inside while it is too hot.
    func addVentSteam(at p: float3, dir: float3, amount: Float, hot: Bool) {
        var n = Int(amount)
        if randf(0, 1) < amount - Float(n) { n += 1 }
        for _ in 0..<n {
            // Thin and fast out of the vent, slowing and spreading as it rises.
            let v = dir * randf(4, 9) + float3(randf(-0.7, 0.7), randf(-0.2, 0.6), randf(-0.7, 0.7))
            let white = randf(0.55, 0.75)
            let alpha = randf(0.1, 0.18)
            particles.append(Particle(pos: p + float3(randf(-0.25, 0.25), 0, randf(-0.25, 0.25)), vel: v, life: randf(1, 2), maxLife: 2,
                                      size: randf(0.15, 0.3), growth: 1.6, color: float4(white * alpha, white * alpha, white * alpha * 1.04, alpha),
                                      gravity: -0.8, drag: 1.4))
            if hot && randf(0, 1) < 0.25 {
                particles.append(Particle(pos: p, vel: v * 0.5, life: randf(0.08, 0.2), maxLife: 0.2, size: randf(0.12, 0.25), growth: 1.0,
                                          color: float4(0.5, 1.0, 2.6, 0), gravity: 0, drag: 3))
            }
        }
    }

    /// A rocket leaving one of the ANVIL's shoulder boxes: a flash at the tube and a puff of smoke blown back out of it.
    func addRocketLaunch(at p: float3, dir: float3) {
        addLight(p, color: float3(10, 6, 2.5), radius: 9, life: 0.12)
        for _ in 0..<6 {
            particles.append(Particle(pos: p, vel: dir * randf(2, 6) + float3(randf(-1, 1), randf(-0.5, 1), randf(-1, 1)), life: randf(0.06, 0.14), maxLife: 0.14,
                                      size: randf(0.25, 0.45), growth: 1.5, color: float4(4, 2.4, 0.8, 0), gravity: 0, drag: 6))
        }
        for _ in 0..<10 {
            let grey = randf(0.12, 0.2)
            let back = -dir * randf(2, 6) + float3(randf(-1.2, 1.2), randf(-0.3, 1.2), randf(-1.2, 1.2))
            particles.append(Particle(pos: p - dir * 0.3, vel: back, life: randf(0.8, 1.8), maxLife: 1.8, size: randf(0.3, 0.6), growth: 1.4,
                                      color: float4(grey * 0.4, grey * 0.38, grey * 0.36, 0.4), gravity: -0.3, drag: 1.8))
        }
    }

    /// The ANVIL's punch landing: a flash and a burst of sparks off the fist, and a ring of dust thrown out ahead of it.
    func addPunch(at p: float3, dir: float3) {
        addLight(p, color: float3(18, 13, 8), radius: 14, life: 0.2)
        for _ in 0..<36 {
            let d = normalize(dir * randf(0.3, 1.4) + float3(randf(-1, 1), randf(-0.5, 1), randf(-1, 1)))
            particles.append(Particle(pos: p, vel: d * randf(6, 18), life: randf(0.15, 0.5), maxLife: 0.5,
                                      size: 0.03, growth: -0.04, color: float4(3.6, 2.4, 0.9, 0), gravity: 9, drag: 1))
        }
        for k in 0..<28 {
            let a = Float(k) / 28 * 2 * .pi
            let d = normalize(float3(cos(a), 0.15, sin(a)) + dir * 0.6)
            let shade = randf(0.16, 0.26)
            particles.append(Particle(pos: p + d * 0.5, vel: d * randf(5, 11), life: randf(0.6, 1.3), maxLife: 1.3,
                                      size: randf(0.45, 0.9), growth: 1.8, color: float4(shade, shade * 0.95, shade * 0.85, 0.5), gravity: -0.2, drag: 2.6))
        }
    }

    /// The ANVIL's smash landing: a flash at its fists; a wall of dust thrown out along the ground to `R` all round, a
    /// thin hot ring racing ahead of it, earth and stones flung up out of the middle, cracks run out over the ground
    /// and a haze hanging after. `ground` is the height of the ground by a point.
    func addSmash(at p: float3, radius R: Float, ground: (float3) -> Float) {
        addLight(p + float3(0, 2.5, 0), color: float3(40, 26, 12), radius: 34, life: 0.4)
        for _ in 0..<40 {
            let d = normalize(float3(randf(-1, 1), randf(0.1, 1.2), randf(-1, 1)))
            particles.append(Particle(pos: p + float3(0, 0.4, 0), vel: d * randf(2, 9), life: randf(0.12, 0.3), maxLife: 0.3,
                                      size: randf(0.5, 1.1), growth: 3, color: float4(4.5, 2.7, 1.0, 0), gravity: 0, drag: 5))
        }
        // The shock: hot and thin, then the dust, as far out as it reaches (a particle goes its speed over its drag).
        let n = 320
        for k in 0..<n {
            let a = Float(k) / Float(n) * 2 * .pi + randf(-0.03, 0.03)
            let d = float3(cos(a), 0, sin(a))
            let floor = ground(p + d * (R * 0.5))
            particles.append(Particle(pos: p + d * 1.5 + float3(0, 0.4, 0), vel: d * (R * 4.5), life: randf(0.22, 0.34), maxLife: 0.34,
                                      size: randf(0.05, 0.11), growth: 0.35, color: float4(2.6, 1.45, 0.55, 0), gravity: 0, drag: 3.4, floor: floor))
            if k % 4 != 0 { continue }
            for j in 0..<3 {
                let far = R * (0.42 + 0.29 * Float(j)) * randf(0.9, 1.08)
                let alpha = randf(0.3, 0.5)
                let c = float3(0.30, 0.265, 0.22) * alpha
                // (Rising as it spreads, so the ground doesn't cut across it.)
                particles.append(Particle(pos: p + d * 1.2 + float3(0, 0.8, 0), vel: d * (far * 2.4) + float3(0, randf(2, 5), 0),
                                          life: randf(1.4, 2.8), maxLife: 2.8, size: randf(0.7, 1.3), growth: 1.1,
                                          color: float4(c.x, c.y, c.z, alpha), gravity: -0.9, drag: 2.4, floor: ground(p + d * far)))
            }
        }
        // Earth and stones, and sparks off the steel.
        for _ in 0..<70 {
            let d = normalize(float3(randf(-1, 1), randf(0.5, 2.2), randf(-1, 1)))
            let dark = randf(0.05, 0.12), life = randf(1.2, 2.6)
            particles.append(Particle(pos: p + float3(randf(-2, 2), 0.3, randf(-2, 2)), vel: d * randf(7, 21), life: life, maxLife: life * 0.35,
                                      size: randf(0.06, 0.26), growth: 0, color: float4(dark, dark * 0.92, dark * 0.82, 1), gravity: 14, drag: 0.4,
                                      floor: p.y, solid: true))
        }
        for _ in 0..<60 {
            let d = normalize(float3(randf(-1, 1), randf(0.05, 0.9), randf(-1, 1)))
            particles.append(Particle(pos: p + float3(0, 0.3, 0), vel: d * randf(12, 34), life: randf(0.25, 0.8), maxLife: 0.8,
                                      size: 0.045, growth: -0.04, color: float4(5, 3.1, 1.1, 0), gravity: 9, drag: 1))
        }
        // Plumes thrown up in a ring half way out, as the shock goes under them.
        for k in 0..<20 {
            let a = Float(k) / 20 * 2 * .pi + randf(-0.1, 0.1), r = R * randf(0.3, 0.75)
            var q = p + float3(cos(a), 0, sin(a)) * r
            q.y = ground(q) + 0.2
            let alpha = randf(0.4, 0.6)
            let c = float3(0.24, 0.205, 0.16) * alpha
            for _ in 0..<3 {
                particles.append(Particle(pos: q + float3(randf(-0.5, 0.5), 0, randf(-0.5, 0.5)), vel: float3(randf(-1, 1), randf(5, 13), randf(-1, 1)),
                                          life: randf(0.9, 1.9), maxLife: 1.9, size: randf(0.4, 0.9), growth: 1.6,
                                          color: float4(c.x, c.y, c.z, alpha), gravity: 8, drag: 0.8, floor: q.y))
            }
        }
        // The ground cracked: dark and jagged, out from under the fists.
        addScorch(at: p, normal: float3(0, 1, 0), size: 2.4)
        for k in 0..<9 {
            var a = Float(k) / 9 * 2 * .pi + randf(-0.25, 0.25), r: Float = 1.8
            let end = R * randf(0.35, 0.6)
            while r < end {
                var q = p + float3(cos(a), 0, sin(a)) * r
                q.y = ground(q) + 0.02
                addScorch(at: q, normal: float3(0, 1, 0), size: 0.65 * (1 - 0.7 * r / end))
                r += 1.1
                a += randf(-0.09, 0.09)
            }
        }
    }

    /// A blade, a fist or a spear biting into something: a hard white flash, a fan of long hot sparks thrown along
    /// `dir` and bouncing down, and a ring of white-hot streaks across it. `size` 1 for a mech's blow, less for a hand's.
    func addMeleeSparks(at p: float3, dir: float3, size: Float) {
        let k = Swift.min(Swift.max(size, 0.1), 1.5)
        let d0 = length_squared(dir) > 1e-4 ? normalize(dir) : float3(0, 1, 0)
        addLight(p, color: float3(34, 25, 12) * k, radius: 3 + 19 * k, life: 0.14 + 0.14 * k)
        for _ in 0..<Int(4 + 7 * k) {
            let d = normalize(float3(randf(-1, 1), randf(-1, 1), randf(-1, 1)))
            particles.append(Particle(pos: p, vel: d * randf(0.5, 3) * k, life: randf(0.08, 0.2), maxLife: 0.2,
                                      size: randf(0.5, 1.0) * k, growth: 5 * k, color: float4(7, 5.6, 3.4, 0), gravity: 0, drag: 5))
        }
        for i in 0..<Int(14 + 86 * k) {
            let spread = normalize(float3(randf(-1, 1), randf(-0.5, 1), randf(-1, 1)))
            let d = normalize(d0 * (i % 3 == 0 ? randf(0.6, 1.6) : 0.15) + spread)
            let life = randf(0.25, 1.0) * (0.4 + 0.6 * Swift.min(k, 1))
            particles.append(Particle(pos: p, vel: d * randf(9, 32) * (0.35 + 0.65 * k), life: life, maxLife: life,
                                      size: randf(0.04, 0.085) * (0.3 + 0.7 * k), growth: -0.03 * k,
                                      color: i % 4 == 0 ? float4(6, 5.4, 4.4, 0) : float4(5.2, 2.9, 0.8, 0), gravity: 11, drag: 0.7))
        }
        let side = normalize(abs(d0.y) < 0.9 ? cross(d0, float3(0, 1, 0)) : cross(d0, float3(1, 0, 0))), over = cross(side, d0)
        let n = Int(8 + 20 * k)
        for j in 0..<n {
            let a = Float(j) / Float(n) * 2 * .pi
            let out = side * cos(a) + over * sin(a)
            particles.append(Particle(pos: p + out * 0.3 * k, vel: out * (5 + 17 * k), life: 0.22, maxLife: 0.22,
                                      size: 0.16 * k, growth: -0.4 * k, color: float4(7, 6, 4, 0), gravity: 0, drag: 2))
        }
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
        for t in beams {
            let dir = t.b - t.a
            let len = length(dir)
            guard len > 0.1 else { continue }
            let toEye = eye - (t.a + t.b) * 0.5
            var side = cross(dir / len, toEye)
            let l = length(side)
            guard l > 1e-3 else { continue }
            let k = saturate(t.life / Beam.time)
            // A wide soft glow, and a white-hot core that thins as it fades.
            side = side / l
            quad(t.a + side * 0.32 * k, t.b + side * 0.32 * k, t.b - side * 0.32 * k, t.a - side * 0.32 * k, mode: 1, color: (t.tint?.glow ?? (t.mind ? float4(5, 1, 8, 0) : float4(1.2, 2.6, 7, 0))) * k)
            quad(t.a + side * 0.07, t.b + side * 0.07, t.b - side * 0.07, t.a - side * 0.07, mode: 1, color: (t.tint?.core ?? (t.mind ? float4(13, 8, 15, 0) : float4(9, 11, 14, 0))) * k * k)
        }
        for l in lights {
            var light = l.light
            light.color *= saturate(l.life / l.maxLife)
            frame.lights.append(light)
        }
    }
}
