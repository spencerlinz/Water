import Foundation
import simd

// Windows at work (`Glass.swift`). Whole, nobody gets through one. A bullet, a pellet, a blade, a grenade or a rocket on
// its way through, a blast near it, or a mech's hull against it bursts it, and then it can be climbed through for the
// rest of the match. Nothing is slowed by the glass it breaks. A bot (or one of the dead) whose way is through a window
// puts its gun through the glass: so nobody is ever shut in a room by it.
//
// The host says which are broken (`NetEvent.glassBroken`, and `LootSyncPacket.glass` for someone joining part way).

extension Game {
    private var glass: GlassField? { world.glass }

    /// How long a bot leans on a pane before it puts its gun through it.
    static let glassPress: Float = 0.25

    func resetGlass() { glass?.mend() }

    /// Each step, on every Mac: glass gone with its wall; on the host, what mechs walk against.
    func updateGlass() {
        guard let f = glass else { return }
        f.settle(world.damage)
        guard role != .client else { return }
        for m in mechs where m.landed && !m.inRift && !m.wrecked && !m.phasm.attached && m.speed > 0.5 {
            let r = m.spec.radius + 0.15
            let ks = f.touching(AABB(min: m.pos + float3(-r, 0, -r), max: m.pos + float3(r, m.spec.height, r)))
            if !ks.isEmpty { breakGlass(ks, from: m.pos + float3(0, m.spec.height * 0.5, 0)) }
        }
    }

    /// On the host: whatever goes from `o` along `d` for `len` breaks the windows it goes through.
    func glassStruck(from o: float3, dir d: float3, len: Float) {
        guard role != .client, let f = glass, len > 0 else { return }
        let ks = f.crossed(o, d, len)
        if !ks.isEmpty { breakGlass(ks, from: o) }
    }

    /// On the host: a blast or a blow at `p` takes out the windows round it, further off than it hurts the wall, but not
    /// those with a wall in between.
    func blastGlass(at p: float3, reach: Float) {
        guard role != .client, let f = glass, reach > 0 else { return }
        let far = reach * 1.5 + 1.5
        let ks = f.touching(AABB(min: p - far, max: p + far)).filter { k in
            let b = f.boxes[Int(k)], n = f.panes[Int(k)]
            let near = simd_clamp(p, b.min, b.max)
            let away = length(near - p)
            guard away < far else { return false }
            if away < 0.6 { return true }
            // (To a step off it on the blast's side, so the wall it is in is not in the way.)
            let side: Float = simd_dot(p - n.middle, n.face.out) > 0 ? 1 : -1
            return world.collisionClear(p, n.middle + n.face.out * (0.4 * side)) || world.collisionClear(p, near + n.face.out * (0.2 * side))
        }
        if !ks.isEmpty { breakGlass(ks, from: p) }
    }

    /// How someone going the way `wish` gets through the broken window in front of them, if they don't as they are: ducking,
    /// or first to one side (the post down the middle of a shop's front stands when its glass has gone).
    func throughGlass(_ s: Soldier, wish: float3) -> (duck: Bool, aside: float3)? {
        guard let f = glass, length_squared(wish) > 0.01 else { return nil }
        let w = normalize(wish) * 0.35, hw = Body.halfWidth - 0.02
        func ahead(_ height: Float) -> AABB {
            AABB(min: s.pos + float3(w.x - hw, 0.05, w.z - hw), max: s.pos + float3(w.x + hw, height, w.z + hw))
        }
        guard let k = f.opening(ahead(Body.standHeight)) else { return nil }
        let p = f.panes[k]
        guard abs(simd_dot(w, p.face.out)) > 0.15, world.overlaps(ahead(Body.standHeight - 0.02)) else { return nil }
        if !world.overlaps(ahead(Body.crouchHeight - 0.02)) { return (true, .zero) }
        let along = simd_dot(s.pos - p.middle, p.face.right)
        guard p.width > 1.6, abs(along) < 0.42 else { return nil }
        return (false, p.face.right * (along >= 0 ? 1 : -1))
    }

    /// On the host: someone who isn't a player walking the way `wish` with a pane in their way.
    func leanOnGlass(_ s: Soldier, wish: float3, dt: Float) {
        guard role != .client, let f = glass, length_squared(wish) > 0.01 else { return }
        let w = normalize(wish)
        let b = s.box
        let ks = f.touching(AABB(min: b.min + float3(-0.06, 0.05, -0.06), max: b.max + float3(0.06, 0.4, 0.06))).filter { k in
            let n = f.panes[Int(k)]
            let side: Float = simd_dot(s.pos - n.middle, n.face.out) > 0 ? 1 : -1
            return simd_dot(w, n.face.out) * side < -0.4
        }
        guard let k = ks.first else {
            s.glassT = 0
            return
        }
        s.glassT += dt
        guard s.glassT >= Game.glassPress else { return }
        s.glassT = 0
        breakGlass([k], from: s.eye)
    }

    /// On the host: these windows are broken, by something that came from `o`.
    func breakGlass(_ ks: [Int32], from o: float3) {
        guard role != .client else { return }
        let new = ks.filter { applyGlassBroken($0, from: o) }
        var i = 0
        while i < new.count {
            onNetEvent?(.glassBroken(panes: new[i..<Swift.min(i + 32, new.count)].map(UInt32.init), from: o))
            i += 32
        }
    }

    /// On every Mac. `from` nil: it lies broken already.
    @discardableResult
    func applyGlassBroken(_ k: Int32, from o: float3?) -> Bool {
        guard let f = glass, f.smash(k) else { return false }
        if let o { presentGlass(f.panes[Int(k)], from: o) }
        return true
    }

    var glassRecords: [UInt32] { glass?.smashed ?? [] }

    func applyGlassRecords(_ list: [UInt32]) {
        for k in list where k < UInt32(Int32.max) { applyGlassBroken(Int32(k), from: nil) }
    }

    /// The pane coming down in pieces: most of it on through, away from what broke it, the rest straight down.
    private func presentGlass(_ p: GlassField.Pane, from o: float3) {
        // (Only to be seen: what a headless run draws by lot is left as it was.)
        let kept = simRandom
        defer { simRandom = kept }
        let c = p.middle
        onSound?(.pieceBreak(c, .glass, size: saturate(p.width * p.height / 6)))
        // The marks shots left on it.
        effects.removeDecals(near: c, Swift.max(p.width, p.height) * 0.4)
        guard let eye = player?.pos else { return }
        let off = length(eye - c)
        guard off < 140 else { return }
        var r = SplitMix(UInt64(bitPattern: Int64(c.x * 100)) &* 31 &+ UInt64(bitPattern: Int64(c.y * 100 + c.z * 7)))
        let way: Float = simd_dot(o - c, p.face.out) > 0 ? -1 : 1
        let n = Int((14 + 9 * p.width * p.height) * (off < 45 ? 1 : 0.4))
        for _ in 0..<Swift.min(n, 60) {
            let at = c + p.face.right * r.range(-0.5, 0.5) * p.width + float3(0, r.range(-0.5, 0.5) * p.height, 0)
            let near = saturate(1 - length(at - c) / 2)
            let push = p.face.out * (way * r.range(0.2, 1.4 + 2.6 * near)) + p.face.right * r.range(-0.9, 0.9) + float3(0, r.range(-0.6, 1.2), 0)
            let life = r.range(0.9, 1.8)
            let g = r.range(0.75, 1.1)
            var b = Effects.Particle(pos: at, vel: push, life: life, maxLife: life, size: r.range(0.012, 0.055), growth: 0,
                                     color: float4(0.62 * g, 0.72 * g, 0.71 * g, 1), gravity: 9.8, drag: 0.3,
                                     floor: world.groundHeight(at: at + p.face.out * (way * 0.6), radius: 0) + 0.02, solid: true)
            b.look = .glass
            effects.add(b)
        }
    }
}
