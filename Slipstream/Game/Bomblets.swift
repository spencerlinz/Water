import Foundation
import simd

/// Where on a mech a bomblet is stuck: which of its shapes (`Mech.shapes`), how far along that, and out from it to the
/// skin (turned with the mech).
struct StuckTo: Equatable {
    var mech: Int
    var shape: Int
    var along: Float
    var out: float3
}

extension ThrownGrenade {
    /// The bomblets go off one after another: how much later this one does than the first.
    var roll: Float { Mech.bombletRoll * Float(id % 8) / 7 }
}

extension Mech {
    /// How far short of what it is about to hit the canister splits, and seconds out of the hand before it can.
    static let clusterAhead: Float = 15
    static let clusterArm: Float = 0.12
    /// How hard PHASM throws one: 170 m at most, over level ground.
    static let clusterSpeed: Float = 45.25
    /// How long a bomblet lies in wait on the ground or a wall, and how near a mech has to come to have it stick to it.
    static let bombletLie: Float = 6
    static let bombletTread: Float = 0.9
    /// How far round they go onto a mech the canister was coming at: about as big as one, so most of them take.
    static let bombletOnMech: Float = 2.6
    /// Coming down this near an enemy mech (at its feet, between its legs) is coming at it.
    static let bombletNearMech: Float = 3
}

/// PHASM's bomblets: what the canister is coming at and how they fan out onto it, what they stick to, and mechs that
/// walk onto those lying in wait; and the path a throw would take, shown as it is aimed (`PresenterThrow.swift`).
extension Game {
    /// The nearest enemy mech a thing going this way meets, and how far off.
    func mechInWay(_ o: float3, _ d: float3, maxT: Float, squad: Int) -> (mech: Mech, t: Float)? {
        var best: (Mech, Float)?
        for m in mechs where m.landed && !m.wrecked && m.squad != squad {
            if let t = mechHit(m, origin: o, dir: d, maxT: best?.1 ?? maxT) { best = (m, t) }
        }
        return best
    }

    /// What the canister will hit within `Mech.clusterAhead` of flight: in how long, where, facing which way, and
    /// whether it is a mech. Nil when it has further to go than that.
    func clusterComing(_ g: ThrownGrenade) -> (time: Float, at: float3, normal: float3, mech: Mech?)? {
        let squad = soldier(g.owner)?.squad ?? -1
        guard var hit = flight(from: g.pos, vel: g.vel, squad: squad, mechs: true, maxTime: 4, maxLength: Mech.clusterAhead) else { return nil }
        if hit.mech == nil, let m = mechNear(hit.at, squad: squad) {
            hit.mech = m
            hit.normal = -normalize(g.vel)
        }
        return hit
    }

    /// An enemy mech whose feet (or any of it) a cluster coming down here would land at (`Mech.bombletNearMech`).
    func mechNear(_ p: float3, squad: Int) -> Mech? {
        mechs.filter { m in
            m.landed && !m.wrecked && m.squad != squad && length(float2(m.pos.x - p.x, m.pos.z - p.z)) < m.spec.radius + Mech.bombletNearMech + 2
        }.map { ($0, blastDistance($0, p)) }.filter { $0.1 < Mech.bombletNearMech }.min { $0.1 < $1.1 }?.0
    }

    /// Flies something thrown from `p` at `v` until it hits: the world, an enemy cleric's bubble, or (`mechs`) an enemy
    /// mech. Nil if it hits nothing in `maxTime` seconds and `maxLength` metres. `path` is told of each step.
    func flight(from p: float3, vel v: float3, squad: Int, mechs: Bool, maxTime: Float, maxLength: Float = 400,
                path: ((float3) -> Void)? = nil) -> (time: Float, at: float3, normal: float3, mech: Mech?)? {
        var p = p, v = v, time: Float = 0, far: Float = 0
        let dt: Float = 1 / 60
        while time < maxTime && far < maxLength {
            v.y -= Game.grenadeGravity * dt
            let l = length(v) * dt
            guard l > 1e-5 else { return nil }
            let dir = v * dt / l
            var t = l + Game.grenadeRadius
            var normal: float3?
            var struck: Mech?
            if let h = world.shotCast(origin: p, dir: dir, maxT: t) { (t, normal) = (h.t, h.normal) }
            if let b = bubbleWall(p, dir, maxT: t, squad: squad) { (t, normal) = (b.t, normalize(p + dir * b.t - b.cleric.pos)) }
            if mechs, let (m, at) = mechInWay(p, dir, maxT: t, squad: squad) { (t, normal, struck) = (at, -dir, m) }
            if let normal {
                path?(p + dir * t)
                return (time + dt * t / l, p + dir * t, normal, struck)
            }
            p += v * dt
            time += dt
            far += l
            path?(p)
            if p.y < world.bounds.min.y { return nil }
        }
        return nil
    }

    /// How each bomblet leaves the canister to come down in its own share of a circle on what it is coming at (a
    /// sunflower's seeds: each the golden angle round from the last, further out as the square root of how many before
    /// it), flat to it: the ground, a wall, or the side of a mech. Already on it, or with nothing near, they go out
    /// over the circle below where it split.
    func bombletThrows(_ g: ThrownGrenade) -> [float3] {
        let turn = randf(0, 2 * .pi)
        let golden = Float.pi * (3 - Float(5).squareRoot())
        func share(_ k: Int) -> Float { ((Float(k) + 0.5) / Float(Mech.bomblets)).squareRoot() * randf(0.9, 1.1) }
        if let c = clusterComing(g), c.time > 0.06 {
            let n = c.normal
            let u = normalize(cross(n, abs(n.y) > 0.9 ? float3(1, 0, 0) : float3(0, 1, 0)))
            let w = cross(n, u)
            let wide = c.mech != nil ? Mech.bombletOnMech : Mech.bombletSpread
            // However near it is, no faster out than lets them be seen to spread.
            let time = Swift.max(c.time, 0.15)
            // Onto a mech, they go for the middle of it rather than round wherever it would have been struck (a shin).
            var to = g.vel
            if let m = c.mech {
                let off = m.shownPos + float3(0, m.spec.hipHeight + m.spec.waist * 0.5, 0) - c.at
                to += off * Swift.min(1, 4 / Swift.max(length(off), 0.1)) / time
            }
            return (0..<Mech.bomblets).map { k in
                let a = turn + Float(k) * golden + randf(-0.1, 0.1)
                return to + (u * cos(a) + w * sin(a)) * (wide * share(k) / time)
            }
        }
        let up: Float = 3.5, gravity = Game.grenadeGravity
        let height = world.shotCast(origin: g.pos, dir: float3(0, -1, 0), maxT: 80)?.t ?? 0
        let airborne = (up + (up * up + 2 * gravity * height).squareRoot()) / gravity
        return (0..<Mech.bomblets).map { k in
            let a = turn + Float(k) * golden + randf(-0.1, 0.1)
            return float3(cos(a), 0, sin(a)) * (Mech.bombletSpread * share(k) / airborne) + float3(0, up, 0) + float3(g.vel.x, 0, g.vel.z) * 0.1
        }
    }

    // MARK: sticking

    /// A bomblet takes hold of a mech, where it touches it, and is about to go off. On the host.
    func stick(_ g: inout ThrownGrenade, to m: Mech) {
        let p = g.pos
        var best: (shape: Int, along: Float, out: float3, far: Float)?
        for (i, c) in m.shapes(pose(of: m)).enumerated() {
            let ab = c.b - c.a
            let t = simd_clamp(dot(p - c.a, ab) / Swift.max(dot(ab, ab), 1e-4), 0, 1)
            let off = p - (c.a + ab * t), l = length(off)
            guard l - c.r < best?.far ?? .greatestFiniteMagnitude else { continue }
            best = (i, t, (l > 1e-3 ? off / l : float3(0, 1, 0)) * (c.r + 0.05), l - c.r)
        }
        guard let b = best else { return }
        g.stuck = StuckTo(mech: m.id, shape: b.shape, along: b.along, out: turned(b.out, by: -m.yaw))
        g.resting = true
        g.vel = .zero
        g.fuse = Mech.bombletFuse + g.roll
        if let at = stuckAt(g.stuck!) { g.pos = at }
        if g.id % 3 == 0 { onSound?(.impact(g.pos, metal: true)) }
        onNetEvent?(.grenadeStuck(id: g.id, mech: UInt8(truncatingIfNeeded: m.id), shape: UInt8(clamping: b.shape), along: b.along, out: g.stuck!.out))
    }

    /// The host says a bomblet has stuck to a mech.
    func clientStuck(id: UInt16, mech: Int, shape: Int, along: Float, out: float3) {
        guard let i = thrownGrenades.firstIndex(where: { $0.id == id }), let m = mechs.first(where: { $0.id & 255 == mech }) else { return }
        thrownGrenades[i].stuck = StuckTo(mech: m.id, shape: shape, along: along, out: out)
        thrownGrenades[i].resting = true
        thrownGrenades[i].vel = .zero
        thrownGrenades[i].fuse = Mech.bombletFuse + thrownGrenades[i].roll
        if id % 3 == 0 { onSound?(.impact(thrownGrenades[i].pos, metal: true)) }
    }

    /// Where something stuck to a mech is now. Nil once that mech is gone.
    func stuckAt(_ s: StuckTo) -> float3? {
        guard let m = mechs.first(where: { $0.id == s.mech }), !m.wrecked else { return nil }
        let shapes = m.shapes(pose(of: m))
        guard s.shape < shapes.count else { return nil }
        let c = shapes[s.shape]
        return c.a + (c.b - c.a) * s.along + turned(s.out, by: m.yaw)
    }

    private func turned(_ v: float3, by yaw: Float) -> float3 { float4x4(rotationY: yaw).transformDir(v) }

    /// A bomblet each step: one stuck to a mech goes with it (off a wreck, it goes off); one lying in wait sticks to
    /// an enemy mech that treads on it.
    func bombletStep(_ g: inout ThrownGrenade) {
        if let s = g.stuck {
            if let at = stuckAt(s) { g.pos = at } else if role != .client { g.fuse = Swift.min(g.fuse, 0) }
            return
        }
        guard g.resting, role != .client, g.fuse > 0, let owner = soldier(g.owner) else { return }
        for m in mechs where m.landed && !m.wrecked && m.squad != owner.squad && !m.inRift {
            let flat = length(float2(m.pos.x - g.pos.x, m.pos.z - g.pos.z))
            guard flat < m.spec.radius + 4, abs(g.pos.y - m.pos.y) < m.spec.height + 2, blastDistance(m, g.pos) < Mech.bombletTread else { continue }
            stick(&g, to: m)
            return
        }
    }

    // MARK: the path of a throw

    /// The path of the throw the player is aiming, from their hand to what it will hit.
    struct ThrowPath {
        var points: [float3] = []
        /// What it comes to: where, which way that faces, and whether it is an enemy mech. Nil if it goes off in the air.
        var end: (at: float3, normal: float3, mech: Bool)?
        /// How far round it a ring is drawn: a cluster's spread.
        var ring: Float = 0.6
        /// Of `points`, the one a cluster splits at.
        var splits: Int?
    }

    /// The path of what the player is aiming to throw, if they are: a soldier's grenade held wound up (`Soldier.throwAim`),
    /// or PHASM's (`PhasmState.grenadeAim`).
    func throwPath() -> ThrowPath? {
        guard let me = player, me.alive else { return nil }
        var path = ThrowPath()
        if let m = mech(piloting: me) {
            guard m.isPhasm, m.phasm.grenadeAim else { return nil }
            let (start, vel) = clusterThrow(m, pose(of: m))
            path.points.append(start)
            let hit = flight(from: start, vel: vel, squad: m.squad, mechs: true, maxTime: Mech.clusterSplit) { path.points.append($0) }
            guard let hit else { return path }
            let onMech = hit.mech != nil || mechNear(hit.at, squad: m.squad) != nil
            path.end = (hit.at, hit.normal, onMech)
            path.ring = onMech ? Mech.bombletOnMech : Mech.bombletSpread
            var left = Mech.clusterAhead
            for i in stride(from: path.points.count - 1, to: 0, by: -1) {
                left -= length(path.points[i] - path.points[i - 1])
                if left <= 0 { path.splits = i; break }
            }
            return path
        }
        guard me.throwAim, let kind = GrenadeKind(rawValue: me.grenadeInHand), me.mechID == nil else { return nil }
        let (start, vel) = handThrow(me)
        path.points.append(start)
        if let hit = flight(from: start, vel: vel, squad: me.squad, mechs: false, maxTime: kind.fuse, path: { path.points.append($0) }) {
            path.end = (hit.at, hit.normal, false)
        }
        return path
    }
}
