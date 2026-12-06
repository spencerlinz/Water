import Foundation
import simd

// Smoke grenades.
//
// One is thrown like a frag (`Grenades.swift`): it rolls to a stop, pops after `Game.smokeFuse`, and the canister lies
// there hissing out a thick white cloud that grows to about five and a half metres across in a second and a half,
// holds for a quarter of a minute, drifts a little on the wind and thins away by `SmokeCloud.life`. Nobody sees
// through it either way (`World.canSee`, which bots, aim assist and the rest look by), but bullets, blasts and flashes
// go straight through (`World.lineOfSight` is the solid world only). A digital sight (`Sight.digital`) picks people
// out inside or behind it as it does anywhere: its marks test only the solid scene's depth, which the cloud never
// writes (`Renderer.drawSightMarks`).
//
// The cloud's shape is the same here and in the picture (`Shaders/Smoke.msl`): six soft lobes round the canister,
// cut where a wall or a ceiling stands in the way (`reachLow`, `reachHigh`, `ceiling`, found once as it pops), so it
// piles up against a wall rather than through it. The picture adds billows to it with noise; seeing through it is
// judged on the shape alone, a little thinned to allow for them.
//
// The host decides when one pops and tells clients (`NetEvent.grenadeBlast` with `GrenadeKind.smoke`); each side then
// grows its own cloud from the grenade's number (its seed) and the walls round it, so the two agree without more said.

/// A smoke grenade's cloud, from the moment it pops.
struct SmokeCloud {
    /// Seconds from the pop until it is gone, and until it starts to thin.
    static let life: Float = 20
    static let thinning: Float = 13.5
    /// The size of the lobes' pattern once grown, metres: the cloud is about twice this across and a little taller.
    static let radius: Float = 2.6
    /// The lobes are lower than they are wide, and the layer it spreads into along the ground much lower: smoke hugs
    /// the ground.
    static let squash: Float = 0.82
    static let poolSquash: Float = 0.36
    /// How many ways round its spread is looked for, and the most it is looked for.
    static let directions = 12
    static let maxReach: Float = 7.5
    /// How much each metre of the thick of it dims what is behind (extinction, per metre).
    static let thickness: Float = 4.2
    /// How much of what is behind a line through it must be lost before nobody sees along it (optical depth: 2.3 lets a
    /// tenth through).
    static let blocking: Float = 2.3
    static let lobeCount = 6

    var id: UInt16
    var owner: Int
    /// Where the canister lies, and how it lies (the grenade's tumble when it stopped).
    var origin: float3
    var spin: Float
    var age: Float = 0
    /// What its lobes and drift are made from: the grenade's number, so host and clients grow the same cloud.
    var seed: UInt32
    /// How far it may spread each way round (12 ways, from +x turning toward +z) before something solid stops it, at
    /// knee height and at head height; and how high before a ceiling does.
    var reachLow: [Float]
    var reachHigh: [Float]
    var ceiling: Float
    /// Which way and how fast it drifts, m/s, and how far the whole of it sits off the canister, away from walls close by.
    var wind: float2
    var shift: float2
    /// Its lobes as they are now (xyz the middle, w the radius across; `squash` of that up and down), and the low layer
    /// along the ground (`poolSquash` of it up and down): set by `advance`.
    private(set) var lobes: [float4] = []
    private(set) var pool = float4.zero

    init(id: UInt16, owner: Int, origin: float3, spin: Float, world: World) {
        self.id = id
        self.owner = owner
        self.origin = origin
        self.spin = spin
        seed = UInt32(id) &* 2654435761 ^ 0x5EED
        // How far it can go each way, at knee and at head height: as far as is drawn (walls, cars, trunks), less a little.
        // Ground rising ahead (what faces up) is no wall: it hides the smoke behind it by itself, and the cloud rides
        // up over it.
        var low = [Float](repeating: SmokeCloud.maxReach, count: SmokeCloud.directions)
        var high = low
        for k in 0..<SmokeCloud.directions {
            let a = Float(k) / Float(SmokeCloud.directions) * 2 * .pi
            let dir = float3(cos(a), 0, sin(a))
            for (h, isHigh) in [(Float(0.35), false), (0.9, false), (1.7, true), (2.6, true)] {
                let o = origin + float3(0, h, 0)
                var t = SmokeCloud.maxReach
                if let hit = world.shotCast(origin: o, dir: dir, maxT: SmokeCloud.maxReach), hit.normal.y < 0.5 { t = hit.t }
                if isHigh { high[k] = Swift.min(high[k], t) } else { low[k] = Swift.min(low[k], t) }
            }
        }
        reachLow = low
        reachHigh = high
        ceiling = world.shotCast(origin: origin + float3(0, 0.3, 0), dir: float3(0, 1, 0), maxT: 9).map { $0.t + 0.3 } ?? 9.3
        let w = SmokeCloud.unit(seed, 1) * 2 * .pi
        wind = float2(cos(w), sin(w)) * (0.07 + 0.08 * SmokeCloud.unit(seed, 2))
        // Pushed out from walls close by, toward the open: the middle of what is clear round it, within its size.
        var open = float2.zero
        for k in 0..<SmokeCloud.directions {
            let a = Float(k) / Float(SmokeCloud.directions) * 2 * .pi
            open += float2(cos(a), sin(a)) * Swift.min(low[k], SmokeCloud.radius)
        }
        shift = open / Float(SmokeCloud.directions) * 0.75
        advance(0)
    }

    /// A number from 0 to 1 that only the seed and `k` decide.
    static func unit(_ seed: UInt32, _ k: UInt32) -> Float {
        var x = seed &+ k &* 0x9E3779B9
        x ^= x >> 16
        x = x &* 0x7FEB352D
        x ^= x >> 15
        x = x &* 0x846CA68B
        x ^= x >> 16
        return Float(x & 0xFFFFFF) / Float(0x1000000)
    }

    /// How big its lobes' pattern is at an age: a puff at the pop, nearly all of it in a second and a half, then spreading
    /// a little more as it hangs there.
    static func size(at age: Float) -> Float {
        radius * (0.16 + 0.84 * (1 - exp(-age / 0.5))) + 0.022 * Swift.max(0, age - 2.5)
    }

    /// How thick it is, 0 to 1: all at once at the pop, then thinning away at the end.
    var fade: Float { smoothstep(0, 0.3, age) * (1 - smoothstep(SmokeCloud.thinning, SmokeCloud.life, age)) }
    var gone: Bool { age >= SmokeCloud.life }
    /// The canister still pouring it out, for its hiss (`Audio`): strong for the first seconds, dying away by twelve.
    var hiss: Float { age < 0.05 ? 0 : 1 - smoothstep(6, 12, age) }

    /// Where the middle of it is, and a sphere it all fits in.
    var bounds: float4 {
        let R = SmokeCloud.size(at: age)
        let base = drifted
        return float4(base + float3(0, 0.45 * R, 0), 1.3 * R + 0.3)
    }

    /// The canister, moved with the wind and lifted a touch over time: where the lobes are laid round.
    private var drifted: float3 {
        let d = wind * Swift.max(0, age - 1.2)
        return origin + float3(shift.x + d.x, 0.012 * age, shift.y + d.y)
    }

    mutating func advance(_ dt: Float) {
        age += dt
        let R = SmokeCloud.size(at: age)
        let base = drifted
        var out: [float4] = []
        out.reserveCapacity(SmokeCloud.lobeCount)
        // The main dome over the canister, four round it, and one on top.
        out.append(float4(base + float3(0, 0.4 * R, 0), 0.8 * R))
        let a0 = SmokeCloud.unit(seed, 3) * 2 * .pi
        for k in 0..<4 {
            let u = UInt32(k)
            let a = a0 + Float(k) * .pi / 2 + (SmokeCloud.unit(seed, 10 + u) - 0.5) * 0.8
            let r = (0.5 + 0.14 * SmokeCloud.unit(seed, 40 + u)) * R
            // Not out through a wall: no further that way than it is clear, less most of its own size.
            let room = Swift.max(reach(angle: a, high: false) - r * 0.55, 0)
            let off = Swift.min((0.42 + 0.18 * SmokeCloud.unit(seed, 20 + u)) * R, room)
            let h = (0.22 + 0.2 * SmokeCloud.unit(seed, 30 + u)) * R
            out.append(float4(base + float3(cos(a) * off, h, sin(a) * off), r))
        }
        let at = SmokeCloud.unit(seed, 50) * 2 * .pi
        out.append(float4(base + float3(cos(at) * 0.15 * R, 0.86 * R, sin(at) * 0.15 * R), 0.46 * R))
        lobes = out
        pool = float4(base + float3(0, 0.1 * R, 0), 1.1 * R)
    }

    /// How far it is clear from the canister at an angle round it (radians from +x toward +z).
    func reach(angle a: Float, high: Bool) -> Float {
        let n = Float(SmokeCloud.directions)
        var f = a / (2 * .pi) * n
        f -= floor(f / n) * n
        let i0 = Int(f) % SmokeCloud.directions, i1 = (i0 + 1) % SmokeCloud.directions
        let t = f - floor(f)
        let r = high ? reachHigh : reachLow
        return r[i0] + (r[i1] - r[i0]) * t
    }

    /// How much of the cloud is let be at a point by the walls and ceiling round it, 0 to 1.
    func room(at p: float3) -> Float {
        let y = p.y - origin.y
        var c = 1 - smoothstep(ceiling - 0.4, ceiling, y)
        let h = float2(p.x - origin.x, p.z - origin.z)
        let d = length(h)
        if d > 0.3 {
            let a = atan2(h.y, h.x)
            let r = simd_mix(reach(angle: a, high: false), reach(angle: a, high: true), smoothstep(0.6, 1.8, y))
            c *= 1 - smoothstep(r - 0.4, r + 0.1, d)
        }
        return c
    }

    /// How thick it is at a point, 0 to 1, without the billows the picture adds (`smokeShape` in `Shaders/Smoke.msl`
    /// is the same).
    func density(at p: float3) -> Float {
        var d: Float = 0
        for l in lobes {
            var q = p - float3(l.x, l.y, l.z)
            q.y /= SmokeCloud.squash
            let t = 1 - length_squared(q) / (l.w * l.w)
            if t > 0 { d += t }
        }
        var q = p - float3(pool.x, pool.y, pool.z)
        q.y /= SmokeCloud.poolSquash
        let t = 1 - length_squared(q) / (pool.w * pool.w)
        if t > 0 { d += t * 0.9 }
        guard d > 0 else { return 0 }
        return Swift.min(d * 1.15, 1) * room(at: p) * fade
    }

    /// How much it dims a line from `a` to `b` (optical depth): 0 where the line misses it.
    func opticalDepth(_ a: float3, _ b: float3) -> Float {
        let s = bounds
        let c = float3(s.x, s.y, s.z)
        let d = b - a
        let l = length(d)
        guard l > 1e-4 else { return 0 }
        let dir = d / l
        // Where the line is inside the sphere it all fits in.
        let oc = a - c
        let bq = dot(oc, dir), cq = length_squared(oc) - s.w * s.w
        let disc = bq * bq - cq
        guard disc > 0 else { return 0 }
        let root = sqrt(disc)
        let t0 = Swift.max(-bq - root, 0), t1 = Swift.min(-bq + root, l)
        guard t1 > t0 else { return 0 }
        // A step a quarter of a metre long; the billows thin the edge, so a little of the shape counts for less.
        let steps = Swift.max(Int(((t1 - t0) / 0.25).rounded(.up)), 1)
        let step = (t1 - t0) / Float(steps)
        var depth: Float = 0
        for i in 0..<steps {
            let p = a + dir * (t0 + (Float(i) + 0.5) * step)
            let rho = density(at: p)
            if rho > 0 { depth += rho * rho * SmokeCloud.thickness * step }
        }
        return depth
    }
}

/// The smoke clouds hanging in a world, as far as seeing goes (`World.canSee`).
struct SmokeField {
    var clouds: [SmokeCloud] = []
    var isEmpty: Bool { clouds.isEmpty }

    /// How much smoke a line passes through (optical depth), all clouds together.
    func opticalDepth(_ a: float3, _ b: float3) -> Float {
        var d: Float = 0
        for c in clouds { d += c.opticalDepth(a, b) }
        return d
    }

    /// Whether smoke hides `b` from `a`.
    func blocks(_ a: float3, _ b: float3) -> Bool {
        var d: Float = 0
        for c in clouds {
            d += c.opticalDepth(a, b)
            if d >= SmokeCloud.blocking { return true }
        }
        return false
    }

    /// Whether a point is inside a cloud's thick.
    func inside(_ p: float3) -> Bool { clouds.contains { $0.density(at: p) > 0.35 } }
}

extension Game {
    /// A smoke grenade pops this long after it leaves the hand: time to roll to a stop first.
    static let smokeFuse: Float = 1.3
    /// The 5v5 buy menu (one at a time, as the flashbang), and the royale buy station's price and how many are carried.
    static let smokePrice = 400
    static let maxSmokes = 1
    static let smokeBuyCode = 12

    var smokes: [SmokeCloud] { world.smoke.clouds }

    /// A smoke grenade pops: the cloud starts to pour out of it, here and, told of it, on every client.
    func popSmoke(_ g: ThrownGrenade) {
        onNetEvent?(.grenadeBlast(id: g.id, pos: g.pos, kind: .smoke))
        presentSmoke(id: g.id, owner: g.owner, at: g.pos, spin: g.spin)
    }

    /// Everything you see and hear of a smoke grenade popping, on the host and on clients alike: the pop and the hiss,
    /// a puff from the canister, and the cloud itself, which then grows by itself (`updateSmokes`).
    func presentSmoke(id: UInt16, owner: Int, at p: float3, spin: Float) {
        // One already there by this number (a client told twice): the same cloud.
        guard !world.smoke.clouds.contains(where: { $0.id == id }) else { return }
        onSound?(.smokePop(p))
        world.smoke.clouds.append(SmokeCloud(id: id, owner: owner, origin: p, spin: spin, world: world))
        // A small flash and crack of the igniter, a cough of smoke out of the canister.
        effects.addLight(p + float3(0, 0.2, 0), color: float3(3, 2.6, 2.0), radius: 3, life: 0.08)
        // Many on one spot: the oldest goes first.
        if world.smoke.clouds.count > 12 { world.smoke.clouds.removeFirst() }
    }

    /// The clouds grow, drift and thin; those that are done go.
    func updateSmokes(dt: Float) {
        guard !world.smoke.clouds.isEmpty else { return }
        for i in world.smoke.clouds.indices { world.smoke.clouds[i].advance(dt) }
        world.smoke.clouds.removeAll { $0.gone }
    }

    func clearSmokes() { world.smoke.clouds.removeAll() }
}
