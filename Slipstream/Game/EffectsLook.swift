import Foundation
import simd

// How the effects look (`Effects.swift` says when and where): what each particle is drawn as, and blasts, fires, strikes
// and flashes put together out of them. Drawn by `EffectsRenderer`, shaded by `Shaders/Gfx/Effects.msl`.
//
// Bot matches are repeatable by their random numbers (`randf`), which the effects used to draw from too. What is new here
// has numbers of its own (`fx`), and what it took the place of still draws as many as it did (`burn`).

/// The part of a number after its point (simd has it for vectors only).
@inline(__always) func fract(_ x: Float) -> Float { x - x.rounded(.down) }

extension EffectSprite {
    /// A muzzle's or a blast's flash end on, `size` half across.
    static func star(_ p: float3, _ size: Float, _ color: float4, seed: Float) -> EffectSprite {
        EffectSprite(pos: float4(p, size), axis: float4(seed * 40, 1, 0, 0), color: color, look: float4(4, 0, 0, seed))
    }

    static func glow(_ p: float3, _ size: Float, _ color: float4) -> EffectSprite {
        EffectSprite(pos: float4(p, size), axis: float4(0, 1, 0, 0), color: color, look: float4(5, 0, 0, 0))
    }

    /// A tongue of flame out of a mouth at `p`, as far as `along`, `width` half across. (Its axis runs from its far end back.)
    static func jet(_ p: float3, along: float3, width: Float, _ color: float4, seed: Float) -> EffectSprite {
        EffectSprite(pos: float4(p, width), axis: float4(-along, 0), color: color, look: float4(6, 0, 0, seed))
    }
}

extension Effects {
    /// What a particle is drawn as.
    enum Look: UInt8 {
        /// By its size, colour and speed: how every particle that doesn't say is drawn.
        case auto
        /// Smoke or dust; a fireball burning out into smoke; a flame.
        case puff, fireball, flame
        /// A spark; a muzzle flash; a soft light; a ring racing out along the ground.
        case spark, star, glow, ring
        /// Solid: rubble, bent metal, splinters, glass, a spent case.
        case rubble, scrap, splinter, glass, casing
    }

    /// What a bullet struck.
    enum Surface: UInt8 { case stone, metal, wood, glass, earth, water, sand }

    enum Mark: Int { case bruise = 0, stone, metal, wood, glass, earth, scorch, crack }

    /// Uses up `n` of the simulation's random numbers.
    func burn(_ n: Int) {
        for _ in 0..<n { _ = randf(0, 1) }
    }

    /// The effects' own random numbers.
    func fx(_ a: Float, _ b: Float) -> Float { own.range(a, b) }

    /// Any way at all; and any way within a cone round `d`, `wide` 0 (straight) to 1 (a half ball).
    func anyWay() -> float3 {
        let z = fx(-1, 1), a = fx(0, 2 * .pi), r = (1 - z * z).squareRoot()
        return float3(r * cos(a), z, r * sin(a))
    }

    func spread(_ d: float3, _ wide: Float) -> float3 { normalize(d + anyWay() * wide * 0.98) }

    // MARK: drawing

    /// Everything as it is now, for the renderer.
    func buildFrame(into frame: RenderFrame) {
        frame.fx.removeAll()
        for p in particles where p.wait <= 0 { draw(p, &frame.fx) }
        for f in fires { draw(f, &frame.fx, time: frame.time) }
        for d in decals {
            // (The pits and cracks round a hole reach past it.)
            let k: Float = switch d.mark {
            case .scorch: 1.35
            case .crack, .bruise: 1
            case .glass: 4.4
            default: 2.5
            }
            let hot: Float = d.hot * Swift.max(0, 1 - d.age / d.cools)
            frame.fx.marks.append(EffectMark(center: float4(d.center, Float(d.mark.rawValue)), right: float4(d.right * k, d.seed), up: float4(d.up * k, hot), color: d.color))
        }
        for t in tracers {
            let k = saturate(t.life / t.whole)
            let d = t.b - t.a
            guard length_squared(d) > 0.01 else { continue }
            // Thin and hot, the light trailing off behind it.
            frame.fx.sharp.append(EffectSprite(pos: float4(t.b, t.width), axis: float4(d, 0), color: float4(8.5, 4.6, 1.6, 0) * k,
                                               look: float4(3, 0, 0, 0)))
        }
    }

    /// How much of its thickness a weapon's blast still has: it thins fast where people look through it, less once it has
    /// climbed over their heads. (The same on every step of the graphics slider: nothing here or in its shader asks.)
    private func veil(_ p: Particle) -> Float {
        guard p.clears > 0 else { return 1 }
        let gone: Float = smoothstep(0.35, 1, p.age / p.clears)
        let over: Float = smoothstep(0, 1, (p.pos.y - 0.7 * p.size - p.eyeline) / 1.5)
        return 1 - gone * (1 - p.keepsLow - (p.keepsHigh - p.keepsLow) * over)
    }

    private func draw(_ p: Particle, _ f: inout EffectFrame) {
        let t = saturate(p.age / Swift.max(p.age + p.life, 1e-4))
        var look = p.look
        if look == .auto {
            if p.solid {
                look = p.color.x + p.color.y + p.color.z < 0.33 && p.seed < 0.6 ? .scrap : .rubble
            } else if p.color.w <= 0 {
                look = p.size < 0.2 ? (length_squared(p.vel) > 2.2 ? .spark : .glow) : p.color.x > p.color.z * 1.6 && p.color.x > 1.5 ? .fireball : .glow
            } else {
                look = .puff
            }
        }
        switch look {
        case .puff:
            // Its colour comes times how thick it is.
            let auto = p.look == .auto
            let a: Float = Swift.min(p.color.w, 0.97)
            var c = float3(p.color.x, p.color.y, p.color.z)
            if auto { c = simd_min(c / Swift.max(a, 0.02), float3(repeating: 0.72)) }
            let come: Float = Swift.min(1, p.age / 0.05)
            let go: Float = auto ? 1 - t : 1 - smoothstep(0.35, 1, t)
            // (One that doesn't say hides what it always hid, however it is drawn: at its thickest `a` of what is behind it,
            // told as a minus.)
            let thick: Float = (auto ? -a : -log(1 - a) * 1.5) * come * go
            // (How far it has cleared, in what is left over of its kind.)
            let cleared: Float = 0.4 * (1 - veil(p))
            // The book opens on a burst; what is already a cloud starts a little way in.
            var page: Float = auto ? 0.12 + 0.7 * t : p.page + (0.92 - p.page) * t
            let glow: Float = p.fire * Swift.max(0, 1 - p.age / Swift.max(p.cools, 0.01))
            var axis = float4(p.seed * 41 + p.turn, 1, 0, 0)
            // The small ones are wisps, drawn out along the way they go, and open where the book's burst has come apart.
            let thin: Float = p.flat < 1 ? 0 : 1 - smoothstep(0.22, 0.6, p.size)
            if p.flat < 1 { axis = float4((p.seed - 0.5) * 0.4, p.flat, 1, 0) }
            if thin > 0.02 {
                let v: Float = length(p.vel)
                let drawn: Float = 1 + thin * Swift.min(1.3, v * 0.4)
                let way: float3 = length_squared(p.way) > 1.5 ? p.way : v > 0.01 ? p.vel * (drawn / v) : float3(0, 1, 0)
                axis = float4(way, thin)
                let from: Float = 0.26 + 0.2 * p.seed
                page = Swift.max(page, thin * (from + (0.92 - from) * t))
            }
            f.soft.append(EffectSprite(pos: float4(p.pos, p.size * ((auto ? 1.1 : 1.25) + 0.35 * thin)), axis: axis, color: float4(c, thick), look: float4(cleared, page, glow, p.seed)))
        case .fireball:
            let auto = p.look == .auto
            let heat: Float = auto ? 0.95 : p.fire
            let c = auto ? float3(0.09, 0.08, 0.07) : float3(p.color.x, p.color.y, p.color.z)
            let thick: Float = (auto ? 0.8 : p.color.w) * (1 - smoothstep(0.72, 1, t))
            let turn: Float = (p.seed - 0.5) * (auto ? 6 : 0.7) + p.turn
            let page: Float = auto ? 0.06 + 0.6 * t : p.page + (1 - p.page) * t
            f.soft.append(EffectSprite(pos: float4(p.pos, p.size * (auto ? 1.15 : 1)), axis: float4(turn, 1, auto ? 0 : 1, 0), color: float4(c, thick), look: float4(1 + 0.4 * (1 - veil(p)), page, heat, p.seed)))
        case .flame:
            let k: Float = smoothstep(0, 0.15, t) * (1 - smoothstep(0.6, 1, t))
            let page: Float = p.seed * 5 + p.age * 0.47 / Swift.max(p.size, 0.3).squareRoot()
            f.soft.append(EffectSprite(pos: float4(p.pos, p.size), axis: float4(0, 2, 1, 0), color: float4(1, 1, 1, k), look: float4(2, page, p.fire, p.seed)))
        case .spark:
            // As long as it goes in a thirtieth of a second, cooling from white to red.
            let v: Float = length(p.vel), fade: Float = p.fade
            let cool = p.color.x > p.color.z ? float4(1, 0.45 + 0.55 * fade, 0.25 + 0.75 * fade, 0) : float4(1, 1, 1, 0)
            let l: Float = simd_clamp(v * 0.026, p.size * 1.5, 2.2)
            let way = v > 0.05 ? p.vel / v : float3(0, 1, 0)
            let c: float4 = p.color * cool * (fade * 1.5)
            f.sharp.append(EffectSprite(pos: float4(p.pos, Swift.max(p.size, 0.004) * 0.42), axis: float4(way * l, 0), color: c, look: float4(3, t, 0, p.seed)))
        case .star:
            f.sharp.append(EffectSprite(pos: float4(p.pos, p.size), axis: float4(p.seed * 40, 1, 0, 0), color: p.color * (1 - t * t), look: float4(4, t, 0, p.seed)))
        case .glow where p.size > 0.35:
            // (Softly, with the smoke: a card this big would be cut off in a line by the ground.)
            let c: float4 = p.color * (p.fade * 1.25)
            f.soft.append(EffectSprite(pos: float4(p.pos, p.size * 1.3), axis: float4(0, 1, 0, 0), color: float4(c.x, c.y, c.z, 1), look: float4(5, 0, 1, p.seed)))
        case .glow:
            f.sharp.append(EffectSprite(pos: float4(p.pos, p.size * 1.2), axis: float4(0, 1, 0, 0), color: p.color * p.fade * 1.25, look: float4(5, t, 0, p.seed)))
        case .ring:
            f.sharp.append(EffectSprite(pos: float4(p.pos, p.size), axis: float4(p.way, 0), color: p.color * (1 - t) * (1 - t), look: float4(7, t, 0, p.seed)))
        case .rubble, .scrap, .splinter, .glass, .casing:
            let shape: EffectsRenderer.Shape
            let s: Float = p.size, k: Float = p.seed, j: Float = fract(p.seed * 57.3)
            let e: float3
            switch look {
            case .rubble:
                shape = k < 0.33 ? .rubbleA : k < 0.66 ? .rubbleB : .rubbleC
                e = float3(1, 0.6 + 0.4 * j, 0.7 + 0.3 * k)
            case .scrap:
                shape = .scrap
                e = float3(1.3, 0.8 + j, 0.6 + 0.6 * k)
            case .splinter:
                shape = .splinter
                e = float3(0.16 + 0.1 * j, 1.3 + 0.8 * k, 0.12 + 0.1 * k)
            case .glass:
                shape = .shard
                e = float3(0.7 + 0.5 * j, 0.06, 0.6 + 0.6 * k)
            default:
                shape = .casing
                e = float3(0.21, 1, 0.21)
            }
            let axis: float3 = normalize(float3(cos(k * 17), sin(k * 29) + 0.2, cos(k * 47)))
            let q = simd_quatf(angle: p.turn + k * 30, axis: axis)
            // It shrinks away at the last, rather than vanishing.
            let gone: Float = p.life < 0.25 ? p.life / 0.25 : 1
            let shine: Float = look == .casing ? 1 : look == .glass ? 0.8 : look == .scrap ? 0.25 : 0
            let hot: Float = p.fire * Swift.max(0, 1 - p.age / Swift.max(p.cools, 0.01))
            let at = float3(p.pos.x, p.pos.y + s * 0.3, p.pos.z)
            f.chips[shape.rawValue].append(EffectChip(pos: float4(at, 0), size: float4(e * (s * gone), shine), turn: float4(q.imag, q.real),
                                                      color: float4(p.color.x, p.color.y, p.color.z, hot)))
        case .auto: break
        }
    }

    // MARK: fires

    /// A burning wreck: tongues of flame standing over it, each at its own place in the book.
    private func draw(_ fire: Fire, _ f: inout EffectFrame, time: Float) {
        let left: Float = fire.life / fire.maxLife
        let caught: Float = saturate((fire.maxLife - fire.life) / 0.7 + 0.15)
        let burning: Float = saturate((left - 0.3) / 0.25) * caught
        guard burning > 0.02 else { return }
        let thick: Float = Swift.min(1, burning * 1.6)
        let tall: Float = fire.size * 1.35 * (0.45 + 0.55 * burning)
        for k in 0..<8 {
            let i = Float(k)
            let h: Float = fract(fire.seed * 13.7 + i * 0.618)
            let g: Float = fract(fire.seed * 5.3 + i * 0.381)
            let a: Float = i * 0.7854 + fire.seed * 6
            let out: Float = k == 0 ? 0 : 0.22 + 0.6 * h
            // Each flares and sinks in its own time.
            let beat: Float = sin(time * (1.3 + h) + g * 9)
            let flare: Float = 0.72 + 0.28 * beat * sin(time * 2.7 + h * 20)
            let base: Float = k == 0 ? 0.95 : 0.42 + 0.42 * g
            let s: Float = base * tall * flare
            let off = float3(cos(a) * out, -0.22, sin(a) * out) * fire.size
            let pace: Float = (0.42 + 0.12 * h) / Swift.max(base * tall, 0.3).squareRoot()
            let page: Float = time * pace + h * 7
            let hot: Float = 0.92 + 0.16 * g
            f.soft.append(EffectSprite(pos: float4(fire.pos + off, s), axis: float4(0, 2, 1, 0), color: float4(1, 1, 1, thick), look: float4(2, page, hot, h)))
        }
    }

    /// Its smoke and embers.
    func feed(_ fire: Fire, flame: Float, smoke: Float, dt: Float) {
        let k = fire.size
        // (What a bomblet or a barrel leaves burning a few seconds smokes little: it burns where people fight.)
        let small = fire.maxLife < 12
        if fx(0, 1) < dt * (2.2 + 5.5 * smoke) * (small ? 0.5 : 1) {
            let grey = fx(0.035, 0.07) + (1 - flame) * 0.06
            var p = Particle(pos: fire.pos + float3(fx(-0.35, 0.35), 0.45 + 0.65 * flame, fx(-0.35, 0.35)) * k,
                             vel: float3(fx(-0.25, 0.25), fx(1.9, 3.0), fx(-0.25, 0.25)) + Effects.wind * 0.4,
                             life: fx(4.2, 6.5), maxLife: 6.5, size: fx(0.38, 0.6) * k, growth: 0.68 * k,
                             color: float4(grey, grey * 0.96, grey * 0.92, fx(0.5, 0.68) * (0.45 + 0.55 * smoke)), gravity: -0.25, drag: 0.42)
            p.look = .puff
            p.page = 0.16
            p.fire = 0.9 * flame
            p.cools = 0.55
            p.drift = 0.5
            if small {
                p.color.w *= 0.4
                p.growth *= 0.6
                p.life *= 0.6
            }
            put(p)
        }
        if flame > 0.1, fx(0, 1) < dt * 14 * flame {
            var p = Particle(pos: fire.pos + float3(fx(-0.8, 0.8), fx(0.2, 1.0), fx(-0.8, 0.8)) * k, vel: float3(fx(-0.8, 0.8), fx(1.5, 4), fx(-0.8, 0.8)),
                             life: fx(0.7, 1.9), maxLife: 1.2, size: fx(0.012, 0.022), growth: 0, color: float4(4.5, 1.9, 0.5, 0), gravity: -0.9, drag: 0.9)
            p.look = .spark
            p.drift = 2.4
            put(p)
        }
    }

    // MARK: blasts

    /// The way the air moves: smoke leans with it.
    static let wind = float3(0.75, 0, 0.4)

    /// A blast `s` metres across its fire's radius: two frames of hard flash; a fireball that boils up and burns out into
    /// smoke; a ring and a skirt of dust racing out over the ground, if it is close over it (`ground`), and earth thrown up
    /// from it; bits flung out, some trailing smoke; sparks and embers; dark smoke rolling up out of it all, lit at first
    /// by the fire in it.
    func blast(at p: float3, ground: Float?, size s: Float, smoke: Int, smokeLife: Float, bits: Int, sparks: Int, dust: Int, plumes: Int,
               soil: float3 = float3(0.36, 0.32, 0.26), heat: Float = 1.12, bulges: Int = 4, clears: Float = 0) {
        let floor = ground ?? p.y - 3
        let eyeline = Swift.max(p.y + 0.7 * s, (ground ?? p.y) + 2.2)
        // (Each of two dozen at once has to thin much further, for all of them together to be seen through.)
        let low: Float = heat < 1.05 ? 0.03 : 0.1
        // The flash. (A cooler one is one of two dozen at once, PHASM's bomblets: together they are to be fire, not white.)
        let glare: Float = heat < 1.05 ? 0.25 : 1
        var f = Particle(pos: p + float3(0, 0.25 * s, 0), vel: .zero, life: 0.05, maxLife: 0.05, size: s * 0.85, growth: s * 8, color: float4(5, 3.6, 2, 0) * glare, gravity: 0, drag: 0)
        f.look = .star
        put(f)
        f.look = .glow
        f.life = 0.11
        f.size = s * 1.7
        f.growth = s * 4
        f.color = float4(1.5, 0.82, 0.32, 0) * glare
        put(f)
        // The fire: one that climbs, and lesser ones bulging out of its sides.
        func ball(_ off: float3, _ size: Float, wait: Float, life: Float, vel: float3, hot: Float) {
            var b = Particle(pos: p + off + float3(0, size * 0.5, 0), vel: vel, life: life, maxLife: life, size: size, growth: size * 0.12,
                             color: float4(0.105, 0.095, 0.085, 1.25), gravity: -0.3, drag: 2.6, floor: floor)
            b.look = .fireball
            b.fire = hot
            b.wait = wait
            b.turn = fx(-0.25, 0.25)
            b.clears = clears > 0 ? clears - wait : 0
            b.eyeline = eyeline
            b.keepsLow = low
            if heat < 1.05 { b.keepsHigh = 0.2 }
            put(b)
        }
        let pace = 0.75 + 0.22 * s
        ball(.zero, s * 1.75, wait: 0, life: 1.05 * pace, vel: float3(0, s * 0.5, 0), hot: heat)
        for k in 0..<bulges {
            let a = Float(k) * 1.57 + fx(-0.5, 0.5)
            let d = float3(cos(a), fx(0.05, 0.75), sin(a))
            ball(d * s * 0.42, s * fx(0.8, 1.2), wait: fx(0, 0.06), life: fx(0.65, 0.95) * pace, vel: d * s * fx(1.0, 1.9), hot: heat * fx(0.85, 1.05))
        }
        // Dark smoke out of the top of it as it dies, climbing and leaning with the wind.
        for k in 0..<smoke {
            let a = fx(0, 2 * .pi), r = fx(0, 0.55) * s
            let grey = fx(0.07, 0.13)
            let life = fx(0.6, 1) * smokeLife
            var b = Particle(pos: p + float3(cos(a) * r, fx(0.3, 1.1) * s, sin(a) * r), vel: float3(cos(a) * 0.5, fx(0.9, 1.7), sin(a) * 0.5) * (0.8 + 0.35 * s) + Effects.wind * 0.5,
                             life: life, maxLife: life, size: fx(0.55, 0.8) * s, growth: 0.36 * s, color: float4(grey, grey * 0.94, grey * 0.88, fx(0.45, 0.65)),
                             gravity: -0.22, drag: 0.75, floor: floor)
            b.look = .puff
            b.page = 0.12
            b.wait = 0.1 + 0.35 * pace * Float(k) / Float(Swift.max(smoke, 1))
            if clears > 0 {
                // A weapon's goes up over people's heads at once, and is thin until it is there.
                b.pos.y += 0.6 * s
                b.vel.y *= 2.2
                b.gravity = -2.2
                if heat < 1.05 { b.keepsHigh = 0.22 }
                b.clears = Swift.max(0.02, clears - b.wait)
                b.eyeline = eyeline
                b.keepsLow = low
            }
            b.fire = 2.2
            b.cools = 0.55 * pace
            b.drift = 0.4
            put(b)
        }
        if let g = ground {
            // The shock over the ground, then its dust.
            var r = Particle(pos: float3(p.x, g + 0.12, p.z), vel: .zero, life: 0.17, maxLife: 0.17, size: s * 0.6, growth: s * 19, color: float4(0.5, 0.44, 0.36, 0), gravity: 0, drag: 0)
            r.look = .ring
            put(r)
            for k in 0..<dust {
                let a = (Float(k) + fx(-0.35, 0.35)) / Float(dust) * 2 * .pi
                let d = float3(cos(a), 0, sin(a))
                let life = fx(1.3, 2.5) * (0.8 + 0.12 * s)
                var b = Particle(pos: float3(p.x, g + 0.18 * s, p.z) + d * s * 0.4, vel: d * s * fx(3.0, 5.2) + float3(0, fx(0.1, 0.7) * s, 0), life: life, maxLife: life,
                                 size: fx(0.3, 0.48) * s, growth: 0.42 * s, color: float4(soil * fx(0.9, 1.25), fx(0.32, 0.5)), gravity: -0.05, drag: 2.7, floor: g + 0.1)
                b.look = .puff
                b.page = 0.1
                b.wait = 0.02
                b.fire = 0.8
                b.cools = 0.25
                if clears > 0 {
                    // A weapon's lies low and wide, and is thinner once it has run out: a person stands up out of it.
                    b.flat = 0.5
                    b.size *= 0.62
                    b.growth *= 0.5
                    b.vel.y *= 0.4
                    b.clears = clears
                    b.eyeline = 1e6
                    b.keepsLow = heat < 1.05 ? 0.06 : 0.42
                }
                put(b)
            }
            // Earth thrown up in fingers and falling back.
            for k in 0..<plumes {
                let a = (Float(k) + fx(-0.4, 0.4)) / Float(Swift.max(plumes, 1)) * 2 * .pi
                let d = normalize(float3(cos(a) * fx(0.25, 0.8), 1, sin(a) * fx(0.25, 0.8)))
                let v = s * fx(3.2, 5.4)
                for j in 0..<4 {
                    let q = Float(j) / 3
                    var b = Particle(pos: float3(p.x, g + 0.1, p.z) + d * s * (0.15 + 0.3 * q), vel: d * v * (0.45 + 0.65 * q), life: fx(0.9, 1.5), maxLife: 1.5,
                                     size: s * (0.26 - 0.13 * q), growth: s * 0.24, color: float4(soil * fx(0.45, 0.65), 0.8 - 0.3 * q), gravity: 7.5, drag: 0.9, floor: g + 0.05)
                    b.look = .puff
                    b.page = 0.05
                    b.clears = clears
                    b.eyeline = eyeline
                    b.keepsLow = low
                    put(b)
                }
            }
        }
        // Bits of whatever was there.
        for k in 0..<bits {
            let d = normalize(float3(fx(-1, 1), fx(0.25, 1.5), fx(-1, 1)))
            let life = fx(1.6, 3.2)
            let shade = fx(0.35, 0.9)
            var b = Particle(pos: p + d * 0.3 * s, vel: d * fx(3.2, 7.5) * (1.1 + 0.45 * s), life: life, maxLife: life, size: fx(0.018, 0.05) * (0.8 + 0.3 * s), growth: 0,
                             color: float4(k % 2 == 0 ? soil * shade * 0.8 : float3(repeating: 0.05 + 0.06 * shade), 1), gravity: 11, drag: 0.35, floor: floor, solid: true)
            b.look = k % 5 == 1 ? .scrap : .rubble
            b.fire = k % 3 == 0 ? 0.8 : 0.25
            b.cools = fx(0.4, 1.3)
            if k < bits / 4 + 1 {
                b.trail = 0.055 * (0.9 + 0.4 * s)
                b.size *= 1.5
            }
            put(b)
        }
        for _ in 0..<sparks {
            let d = normalize(float3(fx(-1, 1), fx(-0.05, 1.2), fx(-1, 1)))
            let life = fx(0.15, 0.7) * (0.7 + 0.2 * s)
            var b = Particle(pos: p + d * 0.2 * s, vel: d * fx(8, 24) * (0.7 + 0.22 * s), life: life, maxLife: life, size: fx(0.012, 0.026) * (0.8 + 0.2 * s), growth: 0,
                             color: float4(6, 3.4, 1.1, 0), gravity: 9, drag: 1.3, floor: floor)
            b.look = .spark
            put(b)
        }
        // Embers that hang and wander.
        for _ in 0..<(sparks / 3) {
            let life = fx(0.9, 2.4)
            var b = Particle(pos: p + anyWay() * s * 0.5 + float3(0, s * 0.6, 0), vel: anyWay() * s * 1.3 + float3(0, s * 1.2, 0), life: life, maxLife: life * 0.7, size: fx(0.012, 0.024),
                             growth: 0, color: float4(4.2, 1.6, 0.35, 0), gravity: 0.3, drag: 1.4, floor: floor)
            b.look = .spark
            b.wait = fx(0.05, 0.3)
            b.drift = 3
            put(b)
        }
    }

    // MARK: strikes

    /// What flies off what a bullet strikes, by what it is.
    func strike(at p: float3, normal n: float3, surface: Surface, size: Float, tint: float3) {
        // A .50 kicks up a good deal more than a pistol.
        let k = simd_clamp(size / 0.055, 0.7, 2.6)
        func dust(_ count: Int, _ c: float3, thick: Float, speed: Float, size s: Float, life: Float, up: Float = 0.25, gravity: Float = 0.15) {
            for j in 0..<count {
                let v = spread(n, 0.45) * speed * fx(0.35, 1) * (j == 0 ? 1.4 : 1) + float3(0, up, 0)
                let l = life * fx(0.7, 1.1)
                var b = Particle(pos: p + n * 0.04, vel: v, life: l, maxLife: l, size: s * fx(0.7, 1.15) * k, growth: s * 2.6 * k, color: float4(c * fx(0.9, 1.1), thick),
                                 gravity: gravity, drag: 4.2)
                b.look = .puff
                b.page = 0.06
                put(b)
            }
        }
        func chips(_ count: Int, _ look: Look, _ c: float3, speed: Float, size s: Float) {
            for _ in 0..<Int(Float(count) * Swift.min(k, 1.7)) {
                let l = fx(0.5, 1.1)
                var b = Particle(pos: p + n * 0.03, vel: spread(n, 0.85) * speed * fx(0.35, 1.1) + float3(0, fx(0, 1), 0), life: l, maxLife: l, size: s * fx(0.5, 1.3) * Swift.min(k, 1.6), growth: 0,
                                 color: float4(c * fx(0.75, 1.15), 1), gravity: 9.8, drag: 0.6, floor: p.y - 6, solid: true)
                b.look = look
                put(b)
            }
        }
        func sparks(_ count: Int, speed: Float, _ c: float4 = float4(6.5, 4.0, 1.5, 0)) {
            for _ in 0..<Int(Float(count) * Swift.min(k, 1.6)) {
                let l = fx(0.08, 0.34)
                var b = Particle(pos: p + n * 0.02, vel: spread(n, 0.95) * speed * fx(0.3, 1.2), life: l, maxLife: l, size: fx(0.006, 0.013), growth: 0, color: c, gravity: 9.8, drag: 1.2,
                                 floor: p.y - 6)
                b.look = .spark
                put(b)
            }
        }
        func flash(_ s: Float, _ c: float4) {
            var b = Particle(pos: p + n * 0.05, vel: .zero, life: 0.035, maxLife: 0.035, size: s * k, growth: 0, color: c, gravity: 0, drag: 0)
            b.look = .star
            put(b)
        }
        switch surface {
        case .stone:
            dust(4, simd_min(tint, float3(repeating: 0.55)) * 0.8, thick: 0.36 / Swift.max(k, 1), speed: 2.4, size: 0.075, life: 0.85)
            chips(6, .rubble, tint * 0.9, speed: 3.6, size: 0.011)
            sparks(2, speed: 5)
        case .metal:
            flash(0.13, float4(5, 3.4, 1.7, 0))
            sparks(15, speed: 8.5)
            dust(1, float3(0.3, 0.3, 0.3), thick: 0.2, speed: 1.2, size: 0.05, life: 0.5)
        case .wood:
            dust(2, float3(0.46, 0.36, 0.25), thick: 0.32, speed: 1.7, size: 0.06, life: 0.7)
            chips(9, .splinter, float3(0.50, 0.35, 0.20), speed: 3.4, size: 0.022)
        case .glass:
            flash(0.05, float4(1.2, 1.3, 1.4, 0))
            chips(14, .glass, float3(0.62, 0.70, 0.70), speed: 3.0, size: 0.018)
            dust(1, float3(0.7, 0.72, 0.72), thick: 0.16, speed: 1.4, size: 0.05, life: 0.45)
        case .earth, .sand:
            // A finger of soil thrown up, falling back.
            let up = normalize(n + float3(0, 0.4, 0))
            for j in 0..<5 {
                let q = Float(j) / 4, l = fx(0.4, 0.75)
                var b = Particle(pos: p + up * 0.04, vel: spread(up, 0.16) * (1.4 + 3.2 * q) * k.squareRoot(), life: l, maxLife: l, size: (0.075 - 0.03 * q) * k, growth: 0.16 * k,
                                 color: float4(tint * fx(0.55, 0.8), 0.72 - 0.3 * q), gravity: 8, drag: 1.2)
                b.look = .puff
                b.page = 0.05
                put(b)
            }
            dust(2, tint * 1.1, thick: surface == .sand ? 0.4 : 0.26, speed: 1.0, size: 0.09, life: 1.0)
            chips(6, .rubble, tint * 0.5, speed: 3.6, size: 0.01)
        case .water:
            for j in 0..<6 {
                let q = Float(j) / 5, l = fx(0.35, 0.6)
                var b = Particle(pos: p + float3(0, 0.03, 0), vel: spread(float3(0, 1, 0), 0.12) * (1.5 + 4.2 * q) * k.squareRoot(), life: l, maxLife: l, size: (0.07 - 0.025 * q) * k,
                                 growth: 0.14 * k, color: float4(0.72, 0.75, 0.76, 0.55 - 0.2 * q), gravity: 9.8, drag: 0.6, floor: p.y - 0.05)
                b.look = .puff
                b.page = 0.05
                put(b)
            }
        }
    }

    /// A foot coming down, `size` half across: dust squeezed out from under it, by what it comes down on (a boot raises none
    /// off a road), and off soft ground a few clods with a mech's.
    func addStep(at p: float3, size s: Float, strength: Float) {
        let big = s > 0.3
        guard let eye = seenFrom, length_squared(eye - p) < (big ? 140 * 140 : 30 * 30), particles.count < 1500 else { return }
        let (surface, tint) = surfaceAt?(p, float3(0, 1, 0), false) ?? (.stone, float3(0.4, 0.38, 0.35))
        let soft = surface == .earth || surface == .sand
        guard big || (soft && strength > 0.5), surface != .water else { return }
        let n = big ? 9 : 2
        for k in 0..<n {
            let a: Float = (Float(k) + fx(-0.4, 0.4)) / Float(n) * 2 * .pi
            let d = float3(cos(a), 0, sin(a))
            let l: Float = fx(0.7, 1.3) * (big ? 1.4 : 0.7)
            let thick: Float = (soft ? 0.34 : 0.2) * strength * (big ? 1 : 0.6)
            wisp(at: p + d * (s * 0.8) + float3(0, s * 0.25, 0), vel: d * (s * fx(1.6, 3.4) * strength) + float3(0, s * fx(0.2, 0.9), 0), life: l, size: s * fx(0.45, 0.75),
                 growth: s * 0.9, color: tint * fx(0.95, 1.2), thick: thick, drag: 2.4, gravity: 0.05)
        }
        guard big, soft else { return }
        for _ in 0..<5 {
            let l = fx(0.5, 1.0)
            var b = Particle(pos: p + float3(0, 0.1, 0), vel: spread(float3(0, 1, 0), 0.8) * (fx(2, 4.5) * strength), life: l, maxLife: l, size: fx(0.02, 0.06), growth: 0,
                             color: float4(tint * 0.6, 1), gravity: 9.8, drag: 0.4, floor: p.y, solid: true)
            b.look = .rubble
            put(b)
        }
    }

    /// A gun going off, seen by whoever sees it: a wisp of smoke left hanging at its muzzle. (`PresenterFlash.swift` draws the flash.)
    func addMuzzleSmoke(at p: float3, dir: float3, size s: Float, thin: Float = 1) {
        guard particles.count < 1200 else { return }
        for k in 0..<2 {
            let l = fx(0.35, 0.75)
            let grey = fx(0.4, 0.52)
            var b = Particle(pos: p + dir * 0.04, vel: dir * fx(0.8, 2.6) + anyWay() * 0.22 + float3(0, 0.25, 0), life: l, maxLife: l, size: s * fx(0.5, 0.8), growth: s * 3.4,
                             color: float4(grey, grey, grey, (k == 0 ? 0.13 : 0.09) * thin), gravity: -0.3, drag: 5)
            b.look = .puff
            b.page = 0.1
            put(b)
        }
    }

    /// A spent case thrown out of a gun.
    func addCasing(at p: float3, vel: float3, length l: Float, floor: Float) {
        var b = Particle(pos: p, vel: vel + anyWay() * 0.35, life: 2.4, maxLife: 2.4, size: l * 0.5, growth: 0, color: float4(0.62, 0.44, 0.17, 1), gravity: 9.8, drag: 0.15,
                         floor: floor, solid: true)
        b.look = .casing
        b.turn = fx(0, 6)
        put(b)
    }
}
