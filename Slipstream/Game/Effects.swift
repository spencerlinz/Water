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
        /// What it is drawn as (`EffectsLook.swift`), and its own number, for its shape and turn.
        var look = Look.auto
        var seed = Effects.nextSeed()
        /// How long it has been going, and how long it waits before it starts.
        var age: Float = 0
        var wait: Float = 0
        /// How hot the fire in it is, and how long that takes to go out.
        var fire: Float = 0
        var cools: Float = 1
        /// How far it has turned, radians; where in its picture book it opens, 0..1.
        var turn: Float = 0
        var page: Float = 0
        /// How much the air stirs it about, m/s².
        var drift: Float = 0
        /// The size of the puffs of smoke it leaves behind it, 0 for none, and how far it has gone since the last.
        var trail: Float = 0
        var trailed: Float = 0
        /// For a weapon's blast, which must not go on hiding what it went off against: how long until what hides of it is
        /// thin, 0 for never; the share of itself it keeps then, and the share over a height, where nobody looks through it.
        var clears: Float = 0
        var eyeline: Float = 0
        var keepsLow: Float = 0.1
        var keepsHigh: Float = 0.5
        /// Lies low: how high it stands for how wide it is, 1 for as high.
        var flat: Float = 1
        /// The way a ring faces.
        var way = float3(0, 1, 0)
        /// How bright it still is, by how much of `maxLife` is left.
        var fade: Float { saturate(life / Swift.max(maxLife, 1e-4)) }
    }

    private static var seeds: UInt32 = 0
    static func nextSeed() -> Float {
        seeds &+= 1
        let h = (seeds &* 0x9E37_79B1) ^ (seeds >> 7)
        return Float((h &* 0x85EB_CA6B) >> 8) / Float(1 << 24)
    }

    /// The effects' own random numbers, so that how they look never changes how a match goes (`randf` is the match's).
    var own = SplitMix(20261221)

    /// A car's wreck burning: flames and black smoke for a while, then smoke alone, dying away.
    struct Fire {
        var pos: float3
        var size: Float
        var life: Float
        var maxLife: Float
        var emit: Float = 0
        var seed = Effects.nextSeed()
    }

    struct Tracer {
        var a: float3
        var b: float3
        var life: Float
        /// Half its thickness, and how long it lasts in all.
        var width: Float = 0.011
        var whole: Float = 0.05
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
        /// What made it, its own number, and how hot it is at first, for how long.
        var mark = Mark.bruise
        var seed = Effects.nextSeed()
        var hot: Float = 0
        var cools: Float = 1
        var age: Float = 0
    }

    /// Which barrel a bullet's mark at this point is on, if any (`Barrels.swift`): the mark goes where the barrel goes.
    var decalBarrel: ((float3) -> Int?)?
    /// What a point on a surface is made of, and its colour (`Game.surface(at:)`).
    var surfaceAt: ((float3, float3, Bool) -> (Surface, float3))?
    /// Whether there is anything of the map's at a point for a mark to be on, facing a way.
    var markable: ((float3, float3) -> Bool)?
    /// The ground, or the water, under a point.
    var groundAt: ((float3) -> Float)?
    /// Where they were last seen from: what is struck far off is not looked into closely.
    var seenFrom: float3?
    /// Where the last blast's particles start, for one that takes its place (a rocket's, on top of a grenade's).
    var lastBlast: (at: float3, from: Int)?

    /// How many bomblets have gone off just now: past a few, each is a smaller part of one great blast.
    private var crowd: Float = 0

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
            if particles[i].wait > 0 {
                particles[i].wait -= dt
                i += 1
                continue
            }
            particles[i].age += dt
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
            stir(i, dt)
            i += 1
        }
        for k in decals.indices where decals[k].hot > 0 { decals[k].age += dt }
        crowd *= exp(-1.5 * dt)
        for t in tracers.indices { tracers[t].life -= dt }
        tracers.removeAll { $0.life <= 0 }
        for k in beams.indices { beams[k].life -= dt }
        beams.removeAll { $0.life <= 0 }
        for l in lights.indices { lights[l].life -= dt }
        lights.removeAll { $0.life <= 0 }
        updateFires(dt: dt)
    }

    /// What else goes on with a particle on its way: solid ones tumble, light ones wander, burning ones smoke.
    private func stir(_ i: Int, _ dt: Float) {
        let p = particles[i]
        if p.solid {
            particles[i].turn += Swift.min(length(p.vel) * 2.2, 26) * (p.seed > 0.5 ? dt : -dt)
        } else if p.look == .auto || p.look == .puff {
            particles[i].turn += (p.seed - 0.5) * 0.5 * dt
        }
        if p.drift > 0 {
            let t = p.age * 2.3 + p.seed * 50
            particles[i].vel += float3(sin(t * 1.3 + p.seed * 9), 0.6 * sin(t * 1.9), cos(t * 1.1)) * (p.drift * dt)
        }
        if p.trail > 0, p.age < 1.1, particles.count < 700 {
            let went = p.trailed + length(p.vel) * dt
            guard went > p.trail * 2.2 else { particles[i].trailed = went; return }
            particles[i].trailed = 0
            let grey = own.range(0.16, 0.26)
            let life = own.range(0.5, 1.1)
            var q = Particle(pos: p.pos, vel: p.vel * 0.08, life: life, maxLife: life, size: p.trail * (0.95 - 0.5 * p.age), growth: p.trail * 2.2,
                             color: float4(grey, grey * 0.95, grey * 0.9, 0.42 * (1 - p.age * 0.7)), gravity: -0.2, drag: 2)
            q.look = .puff
            // (Drawn out to meet the last one.)
            q.way = p.vel * (Swift.max(1.8, went / (p.trail * 1.3)) / Swift.max(length(p.vel), 0.01))
            q.fire = p.fire * 2.5 * Swift.max(0, 1 - p.age / Swift.max(p.cools, 0.01))
            q.cools = 0.12
            particles.append(q)
        }
    }

    func put(_ p: Particle) { particles.append(p) }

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
                // (What each lick of flame or puff of smoke used to draw.)
                burn(12)
            }
            feed(fires[f], flame: flame, smoke: smoke, dt: dt)
            // Its light flickers on what is round it.
            if flame > 0.05 && Int.random(in: 0..<3, using: &simRandom) == 0 {
                addLight(p + float3(0, 1.0, 0), color: float3(9, 4.2, 1.2) * flame * randf(0.7, 1.15), radius: 9, life: 0.12)
            }
        }
        fires.removeAll { $0.life <= 0 }
    }

    /// A car going up: hot metal and glass flung out, black lumps of it raining down round it.
    func addCarWreckage(at p: float3) {
        burn(332)
        let floor = p.y - 0.5
        for k in 0..<30 {
            let d = normalize(float3(fx(-1, 1), fx(0.4, 1.7), fx(-1, 1)))
            let dark = fx(0.03, 0.10)
            let life = fx(1.8, 3.4)
            var b = Particle(pos: p + float3(0, 0.3, 0), vel: d * fx(5, 14), life: life, maxLife: life, size: fx(0.05, 0.13), growth: 0,
                             color: float4(dark, dark, dark * 0.9, 1), gravity: 12, drag: 0.45, floor: floor, solid: true)
            b.look = k % 3 == 0 ? .glass : .scrap
            if k % 3 == 0 {
                b.size *= 0.4
                b.color = float4(0.55, 0.62, 0.62, 1)
            } else {
                b.fire = fx(0.3, 0.9)
                b.cools = fx(0.6, 1.8)
                if k % 6 == 1 {
                    b.size *= 1.8
                    b.trail = 0.13
                }
            }
            put(b)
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
        burn(76)
        flash(at: p, size: 2.3, life: 0.06, color: float4(3, 5.5, 11, 0))
        for k in 0..<14 {
            let a = Float(k) / 14 * 2 * .pi
            let d = float3(cos(a), sin(a) * 0.6 + 0.2, sin(a) * 0.3)
            wisp(at: p + d * 0.2, vel: d * fx(3, 7), life: fx(0.6, 1.2), size: fx(0.3, 0.5), growth: 1.5, color: float3(repeating: fx(0.5, 0.62)), thick: 0.3, drag: 2.4, gravity: -0.3)
        }
    }

    func addTracer(from a: float3, to b: float3, width: Float = 0.011, life: Float = 0.05) {
        if tracers.count > 64 { tracers.removeFirst() }
        tracers.append(Tracer(a: a, b: b, life: life, width: width, whole: life))
    }

    /// The marks within `r` of a point go (a door's, as it swings away from under them).
    func removeDecals(near p: float3, _ r: Float) {
        decals.removeAll { $0.barrel < 0 && length_squared($0.center - p) < r * r }
    }

    func addDecal(at p: float3, normal: float3, size: Float, color: float4, barrel: Int = -1, mark: Mark = .bruise, hot: Float = 0, cools: Float = 1) {
        if decals.count >= maxDecals { decals.removeFirst() }
        var t = abs(normal.y) > 0.9 ? float3(1, 0, 0) : normalize(cross(float3(0, 1, 0), normal))
        let a = randf(0, 2 * .pi)
        let b0 = cross(normal, t)
        t = t * cos(a) + b0 * sin(a)
        let b = cross(normal, t)
        decals.append(Decal(center: p + normal * 0.012, right: t * size, up: b * size, color: color, barrel: barrel, mark: mark, hot: hot, cools: cools))
    }

    /// A bullet's strike: its hole (`size` half across, by the round's width: `WeaponDef.holeSize`), dust and sparks.
    func addImpact(at p: float3, normal: float3, metal: Bool, size: Float = 0.055) {
        let barrel = decalBarrel?(p) ?? -1
        let near = seenFrom.map { length_squared($0 - p) < 90 * 90 } ?? false
        let (surface, tint) = (near ? surfaceAt?(p, normal, metal) : nil) ?? (metal ? .metal : .stone, float3(0.5, 0.47, 0.42))
        let mark: Mark = switch surface {
        case .stone: .stone
        case .metal: .metal
        case .wood: .wood
        case .glass: .glass
        case .earth, .sand, .water: .earth
        }
        if near, barrel < 0, markable?(p, normal) == false {
            // Off a mech, or in the air: nothing there to be marked.
            burn(1)
        } else {
            addDecal(at: p, normal: normal, size: size, color: float4(tint, surface == .water ? 0 : 1), barrel: barrel, mark: mark, hot: metal ? 0.6 : 0, cools: 0.3)
        }
        burn(metal ? 70 : 40)
        strike(at: p, normal: normal, surface: surface, size: size, tint: tint)
    }

    /// A small crack in the ground (a blade driven down into it): a dark bruise, thin dark lines running out from it
    /// unevenly, chips thrown up, and a low ring of dust rolling out.
    func addCrack(at p: float3, normal n: float3) {
        let t0 = abs(n.y) > 0.9 ? float3(1, 0, 0) : normalize(cross(float3(0, 1, 0), n))
        let b0 = cross(n, t0)
        func mark(_ c: float3, along d: float3, length: Float, width: Float, alpha: Float) {
            if decals.count >= maxDecals { decals.removeFirst() }
            decals.append(Decal(center: c + n * 0.012, right: d * length, up: cross(n, d) * width, color: float4(0, 0, 0, alpha), mark: width < 0.1 ? .crack : .bruise))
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
                                      color: float4(0.22, 0.2, 0.18, 1), gravity: 9, drag: 0.6, look: .rubble))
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

    /// (`clears`: how soon what hides of it is thin, for one that goes off on someone rather than as a wreck; 0 for its heavy smoke.)
    func addExplosion(at p: float3, clears: Float = 0) {
        addLight(p + float3(0, 1.5, 0), color: float3(40, 25, 10), radius: 36, life: 0.55)
        burn(960)
        let (g, soil) = under(p)
        blast(at: p, ground: g, size: 3.6, smoke: 14, smokeLife: 4.6, bits: 26, sparks: 60, dust: 18, plumes: 0, soil: soil, clears: clears)
    }

    /// Mech Royale's bomb on a hex (`HexGame.swift`): a fireball the size of a city block rising as it burns, a column
    /// of smoke climbing into a mushroom cap half a kilometre up with its underside lit for the first seconds, and a
    /// shockwave of dust racing out across the hex. The flash over the picture is drawn by the presenter.
    func addMegaBlast(at p: float3) {
        addLight(p + float3(0, 150, 0), color: float3(2600, 2000, 1300), radius: 2000, life: 2.5)
        burn(1540)
        func puff(_ at: float3, _ vel: float3, life: Float, size: Float, growth: Float, color: float3, thick: Float, drag: Float, glow: Float = 0, cools: Float = 1) {
            var b = Particle(pos: at, vel: vel, life: life, maxLife: life, size: size, growth: growth, color: float4(color, thick), gravity: 0, drag: drag, floor: p.y)
            b.look = .puff
            b.page = 0.1
            b.fire = glow
            b.cools = cools
            put(b)
        }
        // The fire: one ball the size of a block, and more bulging out of it as it climbs.
        for k in 0..<12 {
            let a = Float(k) * 2.4, r: Float = k == 0 ? 0 : 1
            let d = float3(cos(a), fx(0.1, 0.9), sin(a)) * r
            let life = k == 0 ? 5.0 : fx(2.8, 4.4)
            var b = Particle(pos: p + float3(0, 110, 0) + d * 60, vel: d * fx(60, 130) + float3(0, 55, 0), life: life, maxLife: life, size: k == 0 ? 210 : fx(100, 150), growth: 14,
                             color: float4(0.1, 0.09, 0.08, 1.3), gravity: -8, drag: 1.2, floor: p.y)
            b.look = .fireball
            b.fire = 1.15
            b.wait = k == 0 ? 0 : fx(0, 0.35)
            put(b)
        }
        // A column climbing after it, and the cap it rolls out into, lit from under for the first seconds.
        for k in 0..<34 {
            let h = Float(k) / 34
            puff(p + float3(fx(-40, 40), h * 60, fx(-40, 40)), float3(fx(-6, 6), 60 + 140 * h, fx(-6, 6)), life: fx(14, 22), size: fx(65, 100), growth: 2.5,
                 color: float3(0.15, 0.135, 0.12), thick: 0.72, drag: 0.35, glow: 1.6 * (1 - h), cools: 3)
        }
        for k in 0..<54 {
            let a = Float(k) / 54 * 2 * .pi, r = fx(0.3, 1)
            let out = float3(cos(a), 0, sin(a))
            puff(p + out * 40 * r + float3(0, 80, 0), out * fx(30, 70) + float3(0, fx(150, 220), 0), life: fx(16, 26), size: fx(120, 200), growth: 2.5,
                 color: float3(0.18, 0.155, 0.14), thick: 0.72, drag: 0.4, glow: 2.6, cools: fx(3, 5))
        }
        // The shock's dust racing out over the ground.
        for k in 0..<80 {
            let a = Float(k) / 80 * 2 * .pi + fx(-0.03, 0.03)
            let d = float3(cos(a), 0.03, sin(a))
            puff(p + float3(0, 12, 0) + d * 40, d * fx(300, 420), life: fx(3, 6), size: fx(40, 70), growth: 7, color: float3(0.42, 0.36, 0.29), thick: 0.55, drag: 1.0)
        }
    }

    /// Much smaller than the charge: a hard flash, a burst of hot fragments and a quick ball of dirty smoke.
    func addGrenadeBlast(at p: float3) {
        addLight(p + float3(0, 0.6, 0), color: float3(24, 15, 6), radius: 15, life: 0.28)
        burn(650)
        let (g, soil) = under(p)
        lastBlast = (p, particles.count)
        blast(at: p, ground: g, size: 1.5, smoke: 6, smokeLife: 2.1, bits: 18, sparks: 46, dust: 12, plumes: 6, soil: soil, clears: 0.32)
    }

    /// On top of a grenade's blast, for a launcher's or a mech's rocket: a fireball twice the size, burning pieces
    /// flung out and falling, black lumps, a ring of dust kicked up off the ground (`ground`, if it is close under it)
    /// and a column of dirty smoke.
    func addRocketBlast(at p: float3, ground: Float?) {
        addLight(p + float3(0, 1.0, 0), color: float3(34, 21, 8), radius: 26, life: 0.42)
        burn(ground == nil ? 826 : 1042)
        // (In place of the grenade's, not on top of it.)
        if let l = lastBlast, length(l.at - p) < 1, l.from < particles.count, particles[l.from].age == 0 { particles.removeSubrange(l.from...) }
        lastBlast = nil
        blast(at: p, ground: ground, size: 2.5, smoke: 11, smokeLife: 4.4, bits: 24, sparks: 60, dust: 16, plumes: 7, soil: under(p).soil, clears: 0.36)
    }

    func addScorch(at p: float3, normal: float3, size: Float = 0.8) {
        addDecal(at: p, normal: normal, size: size, color: float4(0, 0, 0, 0.75), mark: .scorch, hot: size > 0.7 ? 0.7 : 0, cools: 1.6)
    }

    /// PHASM's bomblet going off (`MechPhasm.swift`), two dozen together over a circle: each a fireball bigger than a
    /// mech rocket's, climbing as it burns, with tongues of fire shot up out of it (each dim enough that two dozen
    /// together stay fire, not white); burning pieces, earth and stones flung high, plumes of dirt falling back, a ring
    /// of dust racing out over the ground (`ground`, if it is close under it) and black smoke climbing out of it all
    /// and hanging over the lot.
    func addBombletBlast(at p: float3, ground: Float?) {
        addLight(p + float3(0, 2, 0), color: float3(28, 15, 5), radius: 28, life: 0.55)
        burn(ground == nil ? 944 : 1124)
        // (Few of each: there are two dozen of these at once.)
        let many = crowd > 5
        crowd += 1
        blast(at: p, ground: ground, size: 2.7, smoke: many ? 1 : 3, smokeLife: 7.5, bits: many ? 7 : 14, sparks: many ? 14 : 22, dust: many ? 4 : 8, plumes: many ? 2 : 5,
              soil: under(p).soil, heat: 1.02, bulges: many ? 2 : 4, clears: 0.36)
    }

    /// The ground close under a point, if it is, and the colour of its dust.
    func under(_ p: float3) -> (ground: Float?, soil: float3) {
        let g = groundAt?(p) ?? p.y - 0.4
        guard p.y - g < 3.2 else { return (nil, float3(0.36, 0.32, 0.26)) }
        // (Not the paint of a car it went off in; and dust is never white.)
        guard let (surface, tint) = surfaceAt?(float3(p.x, g, p.z), float3(0, 1, 0), false), surface != .metal, surface != .glass else { return (g, float3(0.33, 0.28, 0.21)) }
        return (g, simd_min(tint, float3(0.42, 0.39, 0.35)))
    }

    /// A hard flash: a burst of points with a soft light round it.
    func flash(at p: float3, size s: Float, life: Float, color c: float4) {
        var f = Particle(pos: p, vel: .zero, life: life, maxLife: life, size: s, growth: s * 5, color: c, gravity: 0, drag: 0)
        f.look = .star
        put(f)
        f.look = .glow
        f.life = life * 1.7
        f.maxLife = life * 1.7
        f.size = s * 1.5
        f.color = c * 0.22
        put(f)
    }

    /// One puff of smoke, dust or steam.
    func wisp(at p: float3, vel: float3, life: Float, size: Float, growth: Float, color: float3, thick: Float, drag: Float, gravity: Float, glow: Float = 0) {
        var b = Particle(pos: p, vel: vel, life: life, maxLife: life, size: size, growth: growth, color: float4(color, thick), gravity: gravity, drag: drag)
        b.look = .puff
        b.page = 0.08
        b.fire = glow
        b.cools = life * 0.3
        put(b)
    }

    /// Sparks thrown out within `wide` of `d`.
    func sprayOfSparks(_ n: Int, at p: float3, dir d: float3, wide: Float, speed: ClosedRange<Float>, life: ClosedRange<Float>, size: Float, color: float4, floor: Float = 0.02) {
        for _ in 0..<n {
            let l = fx(life.lowerBound, life.upperBound)
            var b = Particle(pos: p, vel: spread(d, wide) * fx(speed.lowerBound, speed.upperBound), life: l, maxLife: l, size: size * fx(0.6, 1.3), growth: 0, color: color,
                             gravity: 9, drag: 1, floor: floor)
            b.look = .spark
            put(b)
        }
    }

    // MARK: the ANVIL's

    /// A plasma bolt bursting: a hard blue-white flash that lights what is round it, a spray of hot sparks, a puff of
    /// ionised haze, and on a surface (`normal` not zero) a scorch with a glowing rim for a moment.
    func addPlasmaHit(at p: float3, normal: float3) {
        let surface = length_squared(normal) > 0.25
        let n = surface ? normalize(normal) : float3(0, 1, 0)
        addLight(p + n * 0.6, color: float3(4, 8, 20), radius: 13, life: 0.3)
        burn(surface ? 236 : 216)
        flash(at: p + n * 0.12, size: 0.75, life: 0.07, color: float4(1.8, 3.6, 9, 0))
        sprayOfSparks(26, at: p + n * 0.05, dir: n, wide: 0.95, speed: 5...17, life: 0.15...0.5, size: 0.018, color: float4(2.4, 4.4, 9.5, 0), floor: p.y - 6)
        for _ in 0..<5 {
            wisp(at: p + n * 0.15, vel: spread(n, 0.6) * fx(0.5, 2), life: fx(0.7, 1.5), size: fx(0.16, 0.3), growth: 0.7, color: float3(0.2, 0.21, 0.24), thick: 0.26, drag: 2, gravity: -0.4)
        }
        guard surface else { return }
        // (The scorch's rim stays hot a moment.)
        addDecal(at: p, normal: n, size: 0.45, color: float4(0, 0, 0, 0.8), mark: .scorch, hot: 1.1, cools: 0.9)
    }

    /// A mech's round bursting (`Game.presentMechRound`), `s` 1 for the biggest: a hot flash that lights what is round it,
    /// sparks thrown all ways and a puff of dust. (Few of each: a cannon lands a dozen a second.)
    func addRoundBurst(at p: float3, size s: Float) {
        addLight(p, color: float3(16, 9, 3) * s, radius: 4 + 8 * s, life: 0.12 + 0.1 * s)
        flash(at: p, size: 0.25 + 0.6 * s, life: 0.05 + 0.03 * s, color: float4(8, 4.2, 1.4, 0))
        sprayOfSparks(3 + Int(16 * s), at: p, dir: float3(0, 1, 0), wide: 1.3, speed: 4...(8 + 9 * s), life: 0.12...0.42, size: 0.016, color: float4(8, 4.2, 1.4, 0), floor: p.y - 4)
        for _ in 0..<(1 + Int(3 * s)) {
            wisp(at: p, vel: spread(float3(0, 1, 0), 0.9) * fx(0.6, 2.4), life: fx(0.5, 1.2), size: 0.2 + 0.35 * s, growth: 0.9, color: float3(0.33, 0.3, 0.26), thick: 0.28, drag: 2.2, gravity: -0.2)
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
        burn(106)
        flash(at: p + dir * 0.2, size: 0.6, life: 0.06, color: float4(6, 3.8, 1.6, 0))
        sprayOfSparks(8, at: p, dir: dir, wide: 0.5, speed: 5...14, life: 0.1...0.35, size: 0.014, color: float4(5.5, 2.8, 0.8, 0), floor: p.y - 30)
        for k in 0..<9 {
            wisp(at: p - dir * 0.3, vel: -dir * fx(2, 6) + anyWay() * 1.1, life: fx(0.8, 1.8), size: fx(0.22, 0.42), growth: 1.2, color: float3(repeating: fx(0.36, 0.5)), thick: 0.42, drag: 1.8,
                 gravity: -0.3, glow: k < 4 ? 2 : 0)
        }
    }

    /// The ANVIL's punch landing: a flash and a burst of sparks off the fist, and a ring of dust thrown out ahead of it.
    func addPunch(at p: float3, dir: float3) {
        addLight(p, color: float3(18, 13, 8), radius: 14, life: 0.2)
        burn(328)
        flash(at: p, size: 0.8, life: 0.06, color: float4(6, 4.4, 2.4, 0))
        sprayOfSparks(40, at: p, dir: dir, wide: 0.9, speed: 6...20, life: 0.15...0.55, size: 0.02, color: float4(6, 3.6, 1.2, 0), floor: p.y - 8)
        for k in 0..<18 {
            let a = Float(k) / 18 * 2 * .pi
            let d = normalize(float3(cos(a), 0.15, sin(a)) + dir * 0.6)
            wisp(at: p + d * 0.5, vel: d * fx(5, 11), life: fx(0.6, 1.3), size: fx(0.35, 0.65), growth: 1.6, color: float3(0.40, 0.37, 0.32), thick: 0.42, drag: 2.6, gravity: -0.2)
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
        burn(Int(4 + 7 * k) * 6)
        flash(at: p, size: 0.9 * k, life: 0.06, color: float4(7, 5.6, 3.4, 0))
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

    /// Everything there is to see of the effects, into the frame.
    func build(into frame: RenderFrame, eye: float3, right: float3, up: float3) {
        seenFrom = eye
        buildFrame(into: frame)
        func vert(_ p: float3, _ u: Float, _ v: Float, _ mode: Float, _ c: float4) -> ParticleVertex {
            ParticleVertex(px: p.x, py: p.y, pz: p.z, u: u, v: v, mode: mode, r: c.x, g: c.y, b: c.z, a: c.w)
        }
        func quad(_ a: float3, _ b: float3, _ c: float3, _ d: float3, mode: Float, color: float4) {
            let va = vert(a, 0, 0, mode, color), vb = vert(b, 1, 0, mode, color)
            let vc = vert(c, 1, 1, mode, color), vd = vert(d, 0, 1, mode, color)
            frame.particles.append(contentsOf: [va, vb, vc, va, vc, vd])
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
