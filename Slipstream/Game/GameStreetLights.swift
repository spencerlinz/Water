import Foundation
import simd

// Street lights, lamp posts and signals giving way to a mech (`StreetLights.swift` says which, and how they're drawn).
//
// A mech's hull reaching one leans it the way the mech is going: the pole bows and springs first, then crumples over its
// base and stays bent, further the further the mech pushes on. Past `StreetLight.breakLean` it gives: it falls the rest
// of the way and lies along the way it was pushed, folded over its base or snapped off it, dark, for the rest of the
// match. Nothing of it ever stops the mech.
//
// Every Mac works out the bending for itself, from where its mechs are. That one has come down is the host's to say, as
// with anything that breaks (`bringDown`): it goes out as a piece out in the open breaking does, and then, on every Mac,
// it no longer stops anyone or anything where it stood. Until a client hears, a light there bends as far as
// `StreetLight.clientLean` and no further. The bend itself is only seen: two Macs a little apart on it agree on all that
// matters.

extension StreetLight {
    /// It springs back from less than this (radians), bends for good past it, and breaks past `breakLean`.
    static let springLean: Float = 0.16
    static let breakLean: Float = 0.78
    /// As far as one leans on a client that hasn't yet heard it break.
    static let clientLean: Float = 1.1
    /// Only what happens this near the player is seen as more than the light itself (sparks, dust).
    static let effectsRange: Float = 220

    /// A number of its own, 0 to 1, the same on every Mac.
    func chance(_ salt: UInt64) -> Float {
        var r = SplitMix(UInt64(part) &* 0x9E37_79B9_7F4A_7C15 &+ salt)
        return r.float()
    }

    /// Where a point of it as built (from its joint: across, up, across) is, drawn this way: the shaders' `bendLight`.
    static func bent(_ q: float3, _ g: StreetLightGPU) -> float3 {
        let lean = g.at.w
        let at = float3(g.at.x, g.at.y, g.at.z)
        // (From where it bends, which for a tower isn't its middle.)
        guard lean > 1e-3 else { return float3(g.foot.x, g.foot.y, g.foot.z) + q }
        let turned = float2(q.x * g.way.z - q.z * g.way.w, q.x * g.way.w + q.z * g.way.z)
        let d = float2(g.way.x, g.way.y)
        let along = simd_dot(turned, d), across = turned - d * along
        let fold = Swift.max(g.foot.w, 0.01)
        let t = lean * simd_clamp(q.y / fold, 0, 1), over = Swift.max(q.y - fold, 0)
        let x = fold / lean * (1 - cos(t)) + over * sin(lean) + along * cos(t)
        let y = (q.y > 0 ? fold / lean * sin(t) : q.y) + over * cos(lean) - along * sin(t)
        return at + float3(d.x * x + across.x, y, d.y * x + across.y)
    }
}

/// A street light that isn't as it was built.
struct BentLight {
    enum Phase { case standing, falling, down }
    var phase = Phase.standing
    /// Standing: how it leans now (which way, across, as long as how far in radians), how fast that is changing, and
    /// how far it has been bent for good.
    var lean = float2.zero
    var leanV = float2.zero
    var bent = float2.zero
    /// Whether a mech is against it this step, whether one was last step, which way that has been pushing, and how fast
    /// it was going.
    var pushed = false
    var against = false
    var push = float2.zero
    var pushSpeed: Float = 0
    /// Falling and down: which way, how far over it is and how fast it goes, where from and where it comes to rest; and
    /// whether it snapped off its base (or only folded over it), and the ground it lies on there.
    var way = float2(0, -1)
    var tilt: Float = 0
    var tiltV: Float = 0
    var from: Float = 0
    var rest: Float = .pi / 2
    var snapped = false
    var landed = false
    var ground: Float = 0
    /// Whether it has bent for good (and been heard to), how long its lamp still flickers, and whether that is out.
    var given = false
    var flicker: Float = 0
    var out = false
}

/// What the game keeps of its street lights (`Game.streetLights`): those that aren't as built, and which of them move.
struct StreetLightState {
    var bent: [Int32: BentLight] = [:]
    var moving = Set<Int32>()
}

enum StreetLightSound: UInt8 {
    /// Its pole crumpling, breaking, and hitting the ground.
    case bend, snap, land
}

extension Game {
    private var lightField: StreetLightField? { map.city?.structure?.lights }

    /// A new match: every street light as it was built.
    func resetStreetLights() {
        streetLights = StreetLightState()
        lightField?.showAllStanding()
    }

    /// Each step, on every Mac: the mechs lean on the lights they reach, and those that are bending or falling go on.
    func updateStreetLights(dt: Float) {
        guard let f = lightField, !f.all.isEmpty else { return }
        for m in mechs where m.landed && !m.inRift && !m.wrecked { lean(m, f) }
        guard !streetLights.moving.isEmpty else { return }
        for k in streetLights.moving.sorted() {
            guard var b = streetLights.bent[k] else {
                streetLights.moving.remove(k)
                continue
            }
            let l = f.all[Int(k)]
            if b.flicker > 0 {
                b.flicker -= dt
                if b.flicker <= 0 { b.out = true }
            }
            var still = false
            switch b.phase {
            case .standing: still = sway(&b, l, dt: dt)
            case .falling: still = fall(&b, l, dt: dt)
            case .down: still = true
            }
            b.against = b.pushed
            b.pushed = false
            if still && b.flicker <= 0 { streetLights.moving.remove(k) }
            // Sprung back upright with no harm done: as if it had never been touched.
            if still && b.phase == .standing && !b.given && simd_length(b.bent) < 0.01 {
                streetLights.bent[k] = nil
                f.show(k, nil)
            } else {
                streetLights.bent[k] = b
                f.show(k, Game.pose(l, b))
            }
        }
    }

    // MARK: a mech against one

    /// Leans whatever light mech `m` has reached the way it is going; on the host, breaks one pushed far enough.
    private func lean(_ m: Mech, _ f: StreetLightField) {
        let p = m.shownPos
        for k in f.near(p.x, p.z) {
            let l = f.all[Int(k)]
            let was = streetLights.bent[k]
            guard (was?.phase ?? .standing) == .standing, let (lean, way) = reached(l, m, p, was) else { continue }
            var b = was ?? BentLight()
            b.push = way
            b.pushSpeed = m.speed
            b.pushed = true
            // Over toward where the mech has it, quickly but not at once: steel has some give.
            // (No less than it has been bent for good.)
            var goal = way * (role == .client ? Swift.min(lean, StreetLight.clientLean) : lean)
            if simd_length(goal) < simd_length(b.bent) { goal = b.bent }
            b.leanV = (goal - b.lean) * 22
            streetLights.bent[k] = b
            streetLights.moving.insert(k)
            if role != .client, !buildingsStand, simd_length(b.lean) > StreetLight.breakLean { bringDown(l.building, [l.part], by: m.pilot ?? m.owner) }
        }
    }

    /// How far over mech `m`, at `p`, has light `l`, and which way; nil if it doesn't reach it.
    private func reached(_ l: StreetLight, _ m: Mech, _ p: float3, _ was: BentLight?) -> (lean: Float, way: float2)? {
        // (Not one whose top its feet are over, nor one up on a bridge over its head.)
        guard p.y < l.foot.y + l.height * 0.9, p.y + m.spec.height > l.foot.y + 0.5 else { return nil }
        let at = float2(p.x, p.z), v = float2(m.vel.x, m.vel.z), speed = simd_length(v)
        let held = was.flatMap { $0.against && simd_length($0.push) > 0.5 ? $0.push : nil }
        var best: (lean: Float, way: float2)?
        /// Its hull, `reach` round its middle, against the light at `q`; over by how far it would push it along the
        /// ground at `up` above its joint.
        func touch(_ q: float2, reach: Float, up: Float) {
            let to = q - at, d = simd_length(to)
            guard d < reach else { return }
            let out = d > 0.05 ? to / d : speed > 0.1 ? v / speed : float2(0, -1)
            var lean: Float, way: float2
            if speed > 1, simd_dot(v, held ?? to) > 0 {
                // Walking into it: over by how far it has come on since its hull first met it, from nothing to all the
                // way across its hull. One it passes to the side of is pushed less, and aside; one a leg could meet is
                // pushed till it breaks.
                let go = v / speed, ahead = simd_dot(to, go)
                let off = to - go * ahead, aside = simd_length(off), k = aside / reach
                lean = atan2((Swift.max(reach * reach - aside * aside, 0).squareRoot() - ahead) * (1 - k * k), up)
                way = simd_normalize(go + (aside > 0.01 ? off / aside : .zero) * (0.8 * k))
            } else if speed <= 1, let h = held {
                // Standing against it: there it stays.
                let ahead = simd_dot(to, h), aside2 = Swift.max(d * d - ahead * ahead, 0)
                lean = atan2((Swift.max(reach * reach - aside2, 0).squareRoot() - ahead) * (1 - aside2 / (reach * reach)), up)
                way = h
            } else {
                // Backing off it, or come down onto it: its hull only holds it aside.
                lean = atan2(reach - d, up)
                way = out
            }
            if best == nil || lean > best!.lean { best = (lean, way) }
        }
        let foot = float2(l.foot.x, l.foot.z)
        touch(foot, reach: m.spec.radius + l.edge, up: Swift.min(l.height, 7) * 0.5)
        if l.kind == .signal && p.y < l.foot.y + l.height - 1 {
            // Its legs against a signal's arm, out over the road: that takes the pole over too.
            let a = foot + l.arm * 0.2, ab = l.arm * 0.8
            let t = simd_clamp(simd_dot(at - a, ab) / Swift.max(simd_dot(ab, ab), 1e-3), 0, 1)
            touch(a + ab * t, reach: m.spec.radius * 0.65, up: 4)
        }
        return best
    }

    // MARK: bending and falling

    /// One still standing: over with the mech against it, or springing back once that has gone by. Whether it is still.
    private func sway(_ b: inout BentLight, _ l: StreetLight, dt: Float) -> Bool {
        if b.pushed {
            let step = b.leanV * dt
            // (`leanV` is toward where the mech has it: no further than there however long the step.)
            b.lean += step * (22 * dt > 0.9 ? 0.9 / (22 * dt) : 1)
            let n = simd_length(b.leanV)
            if n > 6 { b.leanV *= 6 / n }
        } else {
            // Like the spring it is, with little to stop it: a few swings.
            b.leanV += ((b.bent - b.lean) * 170 - b.leanV * 4.5) * dt
            b.lean += b.leanV * dt
        }
        let lean = simd_length(b.lean)
        // Past what it springs back from, it stays bent most of the way.
        let keep = Swift.max(0, lean - StreetLight.springLean) * 0.9
        if b.pushed && keep > simd_length(b.bent) {
            b.bent = b.lean * (keep / lean)
            if !b.given {
                b.given = true
                b.flicker = 0.45
                onSound?(.streetLight(l.joint, .bend, size: saturate(l.height / 8)))
                if seesLight(l) { sparks(at: l.joint, n: 8, up: 1.5, seed: UInt64(l.part) &* 31) }
            }
        }
        return !b.pushed && simd_length(b.lean - b.bent) < 0.002 && simd_length(b.leanV) < 0.02
    }

    /// One coming down: over under its own weight till it is lying on something. Whether it is.
    private func fall(_ b: inout BentLight, _ l: StreetLight, dt: Float) -> Bool {
        b.tiltV += 15 / Swift.max(l.height, 3) * sin(Swift.min(b.tilt, 2)) * dt * 1.4
        b.tilt += b.tiltV * dt
        guard b.tilt >= b.rest else { return false }
        b.tilt = b.rest
        let hard = b.tiltV
        if !b.landed {
            b.landed = true
            onSound?(.streetLight(tip(l, b), .land, size: saturate(l.height / 8)))
            if seesLight(l) { landing(l, b) }
            if let me = player, me.alive, me.mechID == nil { shake = Swift.max(shake, 0.1 * saturate(1 - length(me.pos - l.foot) / 14)) }
        }
        // It jumps a little.
        guard hard > 0.7 else {
            b.phase = .down
            return true
        }
        b.tiltV = -hard * 0.16
        return false
    }

    /// On every Mac: a street light is down (`applyBuildingDown`): it falls the way it was being pushed, or with nothing
    /// pushing it (shot down, blown over) away from whatever mech is by it, or any way. Not `animate`d, it lies there.
    func lightDown(_ k: Int32, animate: Bool) {
        guard let f = lightField, Int(k) < f.all.count else { return }
        let l = f.all[Int(k)]
        var b = streetLights.bent[k] ?? BentLight()
        guard b.phase == .standing else { return }
        let lean = simd_length(b.lean)
        b.way = lean > 0.05 ? b.lean / lean : fallWay(l)
        b.tilt = Swift.max(lean, 0.02)
        b.from = b.tilt
        // A hard enough knock, or the luck of it, takes it off its base; otherwise its foot folds.
        b.snapped = l.kind != .tower && (b.pushSpeed > 16 || l.chance(7) < 0.35)
        let at = l.foot + float3(b.way.x, 0, b.way.y) * 0.4
        b.ground = world.groundHeight(at: at + float3(0, 0.6, 0), radius: 0)
        b.rest = restLean(l, b)
        b.given = true
        b.out = true
        b.flicker = 0
        if animate {
            b.phase = .falling
            b.tiltV = Swift.max(simd_length(b.leanV), 0.5 + Swift.min(b.pushSpeed, 20) * 0.11)
            let head = StreetLight.bent(float3(l.arm.x, l.length, l.arm.y), Game.pose(l, b))
            onSound?(.streetLight(l.joint, .snap, size: saturate(l.height / 8)))
            if seesLight(l) {
                sparks(at: l.joint, n: 22, up: 3, seed: UInt64(l.part) &* 17)
                sparks(at: head, n: 18, up: 1, seed: UInt64(l.part) &* 19)
                effects.addLight(head, color: float3(7, 9, 14), radius: 11, life: 0.14)
                effects.addLight(l.joint, color: float3(9, 6, 2.5), radius: 5, life: 0.1)
            }
            streetLights.moving.insert(k)
        } else {
            b.phase = .down
            b.landed = true
            b.tilt = b.rest
            streetLights.moving.remove(k)
        }
        streetLights.bent[k] = b
        f.show(k, Game.pose(l, b))
    }

    /// On every Mac: something within `reach` has broken: a light lying on it goes on down.
    func settleLights(_ reach: AABB, animate: Bool) {
        guard !streetLights.bent.isEmpty, let f = lightField else { return }
        for k in streetLights.bent.keys.sorted() {
            guard var b = streetLights.bent[k], b.phase != .standing else { continue }
            let l = f.all[Int(k)], tip = l.joint + float3(b.way.x, 0, b.way.y) * l.length
            let lo = simd_min(l.joint, tip) - 1, hi = simd_max(l.joint, tip) + 1
            guard lo.x < reach.max.x, hi.x > reach.min.x, lo.z < reach.max.z, hi.z > reach.min.z else { continue }
            let rest = restLean(l, b)
            guard rest > b.rest + 0.03 else { continue }
            b.rest = rest
            if b.phase == .down {
                // (Its foot stays where it is.)
                b.from = -100
                b.tiltV = 0
                if animate {
                    b.phase = .falling
                    streetLights.moving.insert(k)
                } else {
                    b.tilt = rest
                    f.show(k, Game.pose(l, b))
                }
            }
            streetLights.bent[k] = b
        }
    }

    /// Which way a light nothing has been pushing falls.
    private func fallWay(_ l: StreetLight) -> float2 {
        let foot = float2(l.foot.x, l.foot.z)
        var near: (d: Float, way: float2)?
        for m in mechs where m.landed {
            let to = foot - float2(m.pos.x, m.pos.z), d = simd_length(to)
            guard d < 12, d > 0.1, d < near?.d ?? .infinity else { continue }
            let v = float2(m.vel.x, m.vel.z)
            near = (d, simd_length(v) > 2 && simd_dot(v, to) > 0 ? simd_normalize(v) : to / d)
        }
        if let n = near { return n.way }
        let a = l.chance(3) * 2 * .pi
        return float2(cos(a), sin(a))
    }

    /// How far over a light comes to rest, falling the way it is: till it lies on the ground (up a bank, down a slope,
    /// over a bench), or against a wall.
    private func restLean(_ l: StreetLight, _ b: BentLight) -> Float {
        let way = float3(b.way.x, 0, b.way.y)
        var most: Float = 2.2
        let low = l.joint + float3(0, 0.8, 0)
        func wall(_ o: float3) -> Float? {
            guard let h = world.raycast(origin: o, dir: way, maxT: l.length), abs(h.normal.y) < 0.5 else { return nil }
            return h.t
        }
        if let w = wall(low) {
            // As high as it would meet it: over something low it goes on down.
            let up = Swift.max(0.8, (l.length * l.length - w * w).squareRoot() - 0.5)
            if let w2 = wall(l.joint + float3(0, up, 0)), w2 < l.length { most = Swift.max(0.3, asin(simd_clamp((Swift.min(w, w2) - 0.25) / l.length, 0, 1))) }
        }
        var over: Float = 0.4
        while over < most {
            var c = b
            c.phase = .falling
            c.tilt = over + 0.02
            c.from = over - 1
            c.rest = over + 0.02
            let g = Game.pose(l, c)
            for part: Float in [0.45, 0.7, 1] {
                let p = StreetLight.bent(float3(0, l.length * part, 0), g)
                if p.y - l.girth < world.groundHeight(at: p + float3(0, 0.6, 0), radius: 0) { return over }
            }
            over += 0.02
        }
        return most
    }

    // MARK: how it looks

    /// A lamp's glass with its light out: near black (a city vertex's `info`).
    private static let darkGlass = UInt32(CityMat.white.rawValue) | 52 << 8

    /// How a light leaning or lying so is drawn.
    static func pose(_ l: StreetLight, _ b: BentLight) -> StreetLightGPU {
        var way = b.way, lean = b.tilt
        if b.phase == .standing {
            lean = simd_length(b.lean)
            way = lean > 1e-4 ? b.lean / lean : float2(0, -1)
        }
        // Bowed along most of its length while it would still spring back; once it gives, crumpled near its foot.
        var fold = l.kind == .tower ? l.crumple : l.length * 0.8
        fold += (l.crumple - fold) * smoothstep(StreetLight.springLean, StreetLight.springLean + 0.4, lean)
        let joint = l.joint + float3(way.x, 0, way.y) * l.edge
        var at = joint
        if b.phase != .standing && b.snapped {
            // Its foot off its base and down beside it.
            let k = b.rest > b.from ? saturate((b.tilt - b.from) / (b.rest - b.from)) : 1
            fold *= 1 - k
            at += float3(way.x, 0, way.y) * (0.4 * k)
            at.y += (b.ground + l.girth - at.y) * k * k
        }
        // As it goes over, its arms swing round to lie flat to either side.
        var turn: Float = 0
        if simd_length(l.arm) > 0.1 {
            let a = atan2(l.arm.y, l.arm.x), d = atan2(way.y, way.x)
            func wrap(_ x: Float) -> Float { x - (x / (2 * .pi)).rounded() * 2 * .pi }
            let left = wrap(d + .pi / 2 - a), right = wrap(d - .pi / 2 - a)
            turn = (abs(left) < abs(right) ? left : right) * smoothstep(0.2, 1.2, lean)
        }
        // (Out, or flickering out.)
        let dark = b.flicker > 0 ? Int(b.flicker * 23) % 2 == 0 : b.out
        return StreetLightGPU(foot: float4(joint.x, joint.y, joint.z, Swift.max(fold, 0.01)), at: float4(at.x, at.y, at.z, lean),
                              way: float4(way.x, way.y, cos(turn), sin(turn)), look: float4(dark ? 1 : 0, Float(darkGlass), 0, 0))
    }

    private func tip(_ l: StreetLight, _ b: BentLight) -> float3 { StreetLight.bent(float3(0, l.length, 0), Game.pose(l, b)) }

    private func seesLight(_ l: StreetLight) -> Bool {
        guard let me = player else { return true }
        return length(me.pos - l.foot) < StreetLight.effectsRange
    }

    /// Hot sparks thrown out of torn steel and a lamp shorting.
    private func sparks(at p: float3, n: Int, up: Float, seed: UInt64) {
        var rng = SplitMix(seed &+ 0xE1EC)
        let floor = world.groundHeight(at: p, radius: 0) + 0.02
        for _ in 0..<n {
            let life = rng.range(0.25, 0.8)
            effects.add(Effects.Particle(pos: p, vel: float3(rng.range(-3.5, 3.5), rng.range(0.2, 2.5) + up * 0.6, rng.range(-3.5, 3.5)), life: life, maxLife: life,
                                         size: rng.range(0.018, 0.035), growth: -0.02, color: float4(4.5, 3.0, 1.2, 0), gravity: 9.8, drag: 0.6, floor: floor))
        }
    }

    /// It hits the ground: dust along it, sparks and bits of its lamp at the end.
    private func landing(_ l: StreetLight, _ b: BentLight) {
        var rng = SplitMix(UInt64(l.part) &* 0x2545_F491 &+ 0xD057)
        let g = Game.pose(l, b)
        let dust = float3(0.17, 0.155, 0.135)
        for k in 0..<10 {
            let p = StreetLight.bent(float3(0, l.length * (0.25 + 0.75 * Float(k) / 9), 0), g)
            let a = rng.range(0.08, 0.17)
            let side = float3(-b.way.y, 0, b.way.x) * (rng.chance(0.5) ? 1 : -1)
            effects.add(Effects.Particle(pos: p, vel: side * rng.range(0.4, 2) + float3(0, rng.range(0.3, 1.1), 0), life: rng.range(1.0, 2.0), maxLife: 2.0,
                                         size: rng.range(0.3, 0.6), growth: 1.1, color: float4(dust.x * a, dust.y * a, dust.z * a, a), gravity: -0.05, drag: 2,
                                         floor: p.y - l.girth + 0.05))
        }
        let end = StreetLight.bent(float3(l.arm.x, l.length, l.arm.y), g)
        sparks(at: end, n: 12, up: 1.5, seed: UInt64(l.part) &* 23)
        // Its lamp's glass.
        for _ in 0..<10 {
            let life = rng.range(0.8, 1.6)
            effects.add(Effects.Particle(pos: end, vel: float3(rng.range(-2.5, 2.5), rng.range(0.8, 3), rng.range(-2.5, 2.5)), life: life, maxLife: life * 0.4,
                                         size: rng.range(0.015, 0.04), growth: 0, color: float4(0.6, 0.62, 0.6, 1), gravity: 9.8, drag: 0.3,
                                         floor: end.y - l.girth + 0.02, solid: true))
        }
    }
}
