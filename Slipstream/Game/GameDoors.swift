import Foundation
import simd

// The doors at work (`Doors.swift` says which there are and what they look like). They hang shut; one swings open before
// whoever walks up to it, away from them, stands open while anyone is in the way of it and a moment longer, and swings
// shut. Nothing of one ever stops, pushes or catches anybody: the leaf is only drawn, and only what is shot, seen and
// thrown meets it (`DoorField.cast`, by `World.shotCast`): shut, it hides what is behind it from everyone, and stops
// bullets but where it is glazed; a rifle's round goes on through timber, the weaker for it. A few hits, a blast, or a
// mech up against it, breaks it for the rest of the match.
//
// The host says which stand open, shut and broken (`NetEvent.door`, `.doorBroken`), as with anything else that is
// destroyed; every Mac swings them for itself. A client opens the ones its own player walks up to at once, and shuts one
// again the host hasn't also opened within a second. Only doors with someone at them, and those not shut, cost anything.

/// A door that isn't simply hanging shut.
struct DoorSwing {
    /// Which way it is or was swung: 1 in, -1 out.
    var way: Float = 1
    /// 0 shut to 1 wide open.
    var open: Float = 0
    var opening = false
    /// How long till it shuts, with nobody at it.
    var hold: Float = 0
    /// On a client: opened by its own player's coming, and not yet by the host's word.
    var guess = false
    var gone: UInt8 = 0
    var fall = SIMD2<Float>(0, 0)
}

/// What the game keeps of its doors (`Game.doors`).
struct DoorState {
    var swings: [Int32: DoorSwing] = [:]
    /// On the host: how much each leaf of a door has taken.
    var hurt: [Int32: SIMD2<Float>] = [:]
    /// Those moving, or open, or about to shut.
    var busy = Set<Int32>()
}

extension Game {
    private var doorField: DoorField? { world.doors }

    static let doorOpenTime: Float = 0.24
    static let doorShutTime: Float = 0.75
    static let doorHold: Float = 1.6
    static let doorGuess: Float = 1.0
    /// A rifle's round through a timber leaf keeps this much of its harm.
    static let doorPierce: Float = 0.62
    /// How much a leaf takes before it comes off: a few rifle rounds for timber, a magazine for steel.
    static func doorHealth(_ s: DoorStyle) -> Float {
        switch s {
        case .steelService, .yard: return 420
        case .lobbyGlass: return 260
        case .innerPanel, .innerVeneer, .innerSwing: return 130
        default: return 170
        }
    }

    /// A new match, or a new round: every door hung and shut.
    func resetDoors() {
        doors = DoorState()
        doorField?.showAllShut()
        resetGlass()
    }

    // MARK: each step, on every Mac

    func updateDoors(dt: Float) {
        guard let f = doorField else { return }
        for s in soldiers where s.alive && !s.kit.aboard && s.mechID == nil && (role != .client || s === player) { walk(s, f) }
        if role != .client { for m in mechs where m.landed && !m.inRift && !m.wrecked { shove(m, f) } }
        guard !doors.busy.isEmpty else { return }
        for k in doors.busy.sorted() {
            guard var w = doors.swings[k] else {
                doors.busy.remove(k)
                continue
            }
            let was = w
            if w.opening {
                w.open = Swift.min(1, w.open + dt / Game.doorOpenTime)
                w.hold -= dt
                // The host shuts it, for everyone; a client only what it opened on its own word alone.
                if w.hold <= 0 && w.gone & 3 != 3 && (role != .client || w.guess) {
                    w.opening = false
                    w.guess = false
                    if role != .client { onNetEvent?(.door(door: UInt16(k), state: 0)) }
                }
            } else if w.open > 0 {
                w.open = Swift.max(0, w.open - dt / Game.doorShutTime)
                if w.open == 0 && w.gone & 3 != 3 { onSound?(.door(f.doors[Int(k)].middle, open: false, metal: f.doors[Int(k)].style.metal)) }
            }
            for i in 0..<2 where w.gone & (1 << UInt8(i)) != 0 && w.fall[i] < 1 {
                // Over under its own weight: slowly, then all at once.
                w.fall[i] = Swift.min(1, w.fall[i] + dt * (0.55 + 3.6 * w.fall[i]))
                if w.fall[i] >= 1 { doorLanded(f.doors[Int(k)]) }
            }
            let falling = (w.gone & 1 != 0 && w.fall.x < 1) || (w.gone & 2 != 0 && w.fall.y < 1)
            if !w.opening && w.open == 0 && !falling { doors.busy.remove(k) }
            if w.gone == 0 && !w.opening && w.open == 0 {
                doors.swings[k] = nil
                f.show(k, nil)
            } else {
                doors.swings[k] = w
                if w.open != was.open || w.fall != was.fall || w.gone != was.gone || w.way != was.way { f.show(k, Game.pose(f.doors[Int(k)], w)) }
            }
        }
    }

    static func pose(_ d: CityDoor, _ w: DoorSwing) -> DoorPose {
        // Quick off the latch and slowing as it comes round; shutting, slow to start and slow to meet the frame.
        let t = w.open
        let e = w.opening ? 1 - (1 - t) * (1 - t) * (1 - t) : t * t * (3 - 2 * t)
        // (Outward no further than square to the wall: the reveal is in the way.)
        let wide = w.way > 0 || d.style.inner ? simd_abs(d.angles) : simd_min(simd_abs(d.angles), SIMD2(1.52, 1.52))
        return DoorPose(angles: wide * (e * w.way), gone: w.gone, fall: w.fall)
    }

    /// Soldier `s` at whatever doors are about: opens one they are walking into, and holds open one they are in the way of.
    private func walk(_ s: Soldier, _ f: DoorField) {
        let p = s.pos
        let v = float2(s.vel.x, s.vel.z)
        f.near(p, reach: 1.2 + simd_length(v) * 0.24) { k in
            let d = f.doors[Int(k)], leaf = d.style.leaves
            let q = p - d.origin
            guard q.y > -0.9 && q.y < 1.3 else { return }
            let x = simd_dot(q, d.right), z = simd_dot(q, d.out) - leaf.hz
            let vx = v.x * d.right.x + v.y * d.right.z, vz = v.x * d.out.x + v.y * d.out.z
            let was = doors.swings[k]
            if let w = was, w.opening {
                // Open: nobody shuts it on anyone.
                if abs(x) < 1.15 && abs(z) < 1.25 {
                    doors.swings[k]!.hold = Swift.max(w.hold, w.guess ? 0.35 : Game.doorHold * 0.75)
                }
                return
            }
            if (was?.gone ?? 0) & 3 == 3 || f.down(d, world) { return }
            // Into it, or as good as in it already.
            let into = vz * z < 0 && abs(vz) > 0.3 && abs(z) < 0.62 + abs(vz) * 0.22
            let within = abs(z) < 0.34 && abs(x) < 0.72
            guard into || within else { return }
            if !within {
                let across = x + vx * abs(z / vz)
                guard abs(across) < 0.95 && abs(x) < 1.6 else { return }
            }
            var way: Float = z > 0 ? 1 : -1
            // (One still swinging shut goes back the way it came unless it is all but home.)
            if let w = was, w.open > 0.2 { way = w.way }
            openDoor(k, way: way, guess: role == .client)
            if role != .client { onNetEvent?(.door(door: UInt16(k), state: way > 0 ? 1 : 2)) }
        }
    }

    /// Mech `m`'s hull against a doorway: no door stands that.
    private func shove(_ m: Mech, _ f: DoorField) {
        let p = m.pos, r = m.spec.radius
        f.near(p, reach: r + 0.3) { k in
            let d = f.doors[Int(k)]
            let c = d.middle
            guard c.y > p.y - 0.8 && c.y < p.y + m.spec.height, simd_length(float2(c.x - p.x, c.z - p.z)) < r + 0.25 else { return }
            breakDoor(k, leaves: 3, smashed: true)
        }
    }

    /// On every Mac: a door starts to swing open.
    func openDoor(_ k: Int32, way: Float, guess: Bool) {
        guard let f = doorField, Int(k) < f.doors.count else { return }
        var w = doors.swings[k] ?? DoorSwing()
        let fresh = !w.opening
        if w.opening && !guess { w.guess = false }
        // What was going one way eased by `pose` goes on from where it is.
        if fresh { w.open = w.open > 0 ? Swift.max(0, 1 - pow(1 - w.open * w.open * (3 - 2 * w.open), 1 / 3)) : 0 }
        w.opening = true
        w.way = way
        w.hold = guess ? Game.doorGuess : Game.doorHold
        if fresh { w.guess = guess }
        doors.swings[k] = w
        doors.busy.insert(k)
        if fresh && w.gone & 3 != 3 {
            let at = f.doors[Int(k)].middle
            onSound?(.door(at, open: true, metal: f.doors[Int(k)].style.metal))
            // (The marks on it are the wall's, in the world's frame: they don't swing with it.)
            effects.removeDecals(near: at, 1.25)
        }
    }

    // MARK: hurt and broken

    /// On the host: a round, a pellet or a blade on one leaf of door `k` (0 A, 1 B). Whether that brought it down.
    @discardableResult
    func hurtDoor(_ k: Int32, leaf: Int, damage: Float) -> Bool {
        guard role != .client, let f = doorField, Int(k) < f.doors.count, damage > 0 else { return false }
        if (doors.swings[k]?.gone ?? 0) & (1 << UInt8(leaf)) != 0 { return false }
        var h = doors.hurt[k] ?? .zero
        h[leaf] += damage
        doors.hurt[k] = h
        guard h[leaf] >= Game.doorHealth(f.doors[Int(k)].style) else { return false }
        breakDoor(k, leaves: 1 << UInt8(leaf), smashed: false)
        return true
    }

    /// A round's meeting with a door (`stepBullet`): the leaf takes it, and a rifle's goes on through timber. Returns
    /// whether it flies on, from the other side. On a client, only drawn.
    func bulletMeetsDoor(_ b: inout Bullet, _ h: RayHit, dir: float3) -> Bool {
        guard let f = doorField, h.leaf >= 0 else { return false }
        let d = f.doors[Int(h.door)], w = WeaponDef.def(b.weapon)
        if !b.visual { hurtDoor(h.door, leaf: h.leaf, damage: (mode == .royale ? w.royale.damage : w.damage) * b.keeps * (b.weapon == .fifty ? 3 : 1)) }
        guard Game.pierces(b.weapon), !d.style.metal, b.keeps > 0.3 else { return false }
        if !b.visual {
            effects.addImpact(at: h.position, normal: h.normal, metal: false, size: w.holeSize)
            onSound?(.impact(h.position, metal: false))
            onNetEvent?(.impact(pos: h.position, normal: h.normal, metal: false, size: UInt8(clamping: Int((w.holeSize * 1000).rounded()))))
        }
        b.keeps *= Game.doorPierce
        b.vel *= 0.86
        b.pos = h.position + dir * (d.style.leaves.thick / Swift.max(abs(simd_dot(dir, h.normal)), 0.15) + 0.01)
        return true
    }

    /// Whether a gun's round goes through an inch or two of timber.
    static func pierces(_ k: WeaponKind) -> Bool {
        switch k {
        case .rifle, .carbine, .machineGun, .fal, .marksman, .fifty: return true
        default: return false
        }
    }

    /// On the host: a blade on whatever is at `p`, `n` out of its face: a door feels it.
    func bladeOnDoor(at p: float3, _ n: float3) {
        guard role != .client, let s = doorField?.cast(origin: p + n * 0.15, dir: -n, maxT: 0.4, world: world), s.leaf >= 0 else { return }
        hurtDoor(s.door, leaf: s.leaf, damage: 45)
    }

    /// On the host: a blast or a blow at `p` (`hurtStructure`'s, and any other blast's): what of a door is near enough is
    /// smashed, a little further off knocked down. A wall between them saves it.
    func blastDoors(at p: float3, damage: Float, reach: Float) {
        guard role != .client, let f = doorField, damage > 0 else { return }
        var hit: [Int32] = []
        f.near(p, reach: reach + 0.8) { hit.append($0) }
        for k in hit {
            let d = f.doors[Int(k)], c = d.middle
            let away = Swift.max(0, length(c - p) - 0.8)
            guard away < reach, (doors.swings[k]?.gone ?? 0) & 3 != 3 else { continue }
            // (From a step off the door on the blast's side, so the door itself is not in the way.)
            let side: Float = simd_dot(p - c, d.out) > 0 ? 1 : -1
            if away > 1, !world.collisionClear(p, c + d.out * (0.4 * side)) { continue }
            let harm = damage * 2.6 * (1 - 0.65 * away / reach)
            if harm >= Game.doorHealth(d.style) {
                breakDoor(k, leaves: 3, smashed: away < reach * 0.55)
            } else {
                hurtDoor(k, leaf: 0, damage: harm)
                hurtDoor(k, leaf: 1, damage: harm)
            }
        }
    }

    /// On the host: leaves of a door (1 A, 2 B) come off for good.
    func breakDoor(_ k: Int32, leaves: UInt8, smashed: Bool) {
        let left = leaves & 3 & ~(doors.swings[k]?.gone ?? 0)
        guard left != 0 else { return }
        applyDoorBroken(k, gone: left | (smashed ? left << 2 : 0), animate: true)
        onNetEvent?(.doorBroken(door: UInt16(k), gone: doors.swings[k]?.gone ?? 0))
    }

    /// On every Mac: so much of a door is gone (`DoorPose.gone`). Not `animate`d, it lies there already.
    func applyDoorBroken(_ k: Int32, gone: UInt8, animate: Bool) {
        guard let f = doorField, Int(k) < f.doors.count else { return }
        var w = doors.swings[k] ?? DoorSwing()
        let new = gone & ~w.gone
        guard new != 0 else { return }
        w.gone |= gone
        for i in 0..<2 where new & (1 << UInt8(i)) != 0 { w.fall[i] = animate && new & (4 << UInt8(i)) == 0 ? 0.02 : 1 }
        doors.swings[k] = w
        doors.busy.insert(k)
        f.show(k, Game.pose(f.doors[Int(k)], w))
        if animate { presentDoorBreak(f.doors[Int(k)], new) }
    }

    /// What has been opened and broken so far, for someone joining part way (`LootSyncPacket`): door, and how it is (its low
    /// four bits what is gone, then 16 open inward, 32 open outward).
    var doorRecords: [DoorRecord] {
        doors.swings.keys.sorted().map { k in
            let w = doors.swings[k]!
            return DoorRecord(door: UInt16(k), state: w.gone | (w.opening ? (w.way > 0 ? 16 : 32) : 0))
        }
    }

    func applyDoorRecords(_ list: [DoorRecord]) {
        for r in list {
            if r.state & 15 != 0 { applyDoorBroken(Int32(r.door), gone: r.state & 15, animate: false) }
            if r.state & 48 != 0 { openDoor(Int32(r.door), way: r.state & 16 != 0 ? 1 : -1, guess: false) }
        }
    }

    /// The host's word on a door (`NetEvent.door`): 0 shuts, 1 opens inward, 2 outward.
    func applyDoorEvent(_ k: UInt16, _ state: UInt8) {
        let k = Int32(k)
        if state == 0 {
            // (Not while its own player is walking through: the host will say it is open again.)
            guard var w = doors.swings[k], w.opening, !w.guess else { return }
            w.opening = false
            doors.swings[k] = w
            doors.busy.insert(k)
        } else {
            openDoor(k, way: state == 1 ? 1 : -1, guess: false)
        }
    }

    private func doorLanded(_ d: CityDoor) {
        onSound?(.pieceBreak(d.origin - d.out, d.style.metal ? .metal : .wood, size: 0.05))
    }

    /// Splinters, or bits of glass and metal, and the crack of it.
    private func presentDoorBreak(_ d: CityDoor, _ new: UInt8) {
        let smashed = new & 12 != 0
        let c = d.middle
        onSound?(.pieceBreak(c, d.style.metal ? .metal : .wood, size: smashed ? 0.4 : 0.15))
        guard let eye = player?.pos, length(eye - c) < 160 else { return }
        var r = SplitMix(UInt64(bitPattern: Int64(c.x * 100)) &* 31 &+ UInt64(new))
        func srgb(_ v: UInt8) -> Float { pow(Float(v) / 255, 2.2) }
        let paint = float3(srgb(d.leaf.x), srgb(d.leaf.y), srgb(d.leaf.z)) * 0.8
        let core = d.style.metal ? float3(0.25, 0.25, 0.25) : float3(0.42, 0.30, 0.18)
        for _ in 0..<(smashed ? 46 : 18) {
            let at = c + d.right * r.range(-0.7, 0.7) + float3(0, r.range(-1, 0.9), 0)
            let col = (r.chance(0.5) ? paint : core) * r.range(0.6, 1.1)
            let life = r.range(0.7, 1.6)
            let push = d.out * r.range(-3.5, 3.5) + d.right * r.range(-1.5, 1.5) + float3(0, r.range(0.5, 3.5), 0)
            effects.add(Effects.Particle(pos: at, vel: push, life: life, maxLife: life * 0.4, size: r.range(0.02, smashed ? 0.085 : 0.05), growth: 0,
                                         color: float4(col.x, col.y, col.z, 1), gravity: 9.8, drag: 0.4, floor: d.origin.y + 0.03, solid: true))
        }
        for _ in 0..<(smashed ? 5 : 2) {
            let at = c + d.right * r.range(-0.6, 0.6) + float3(0, r.range(-0.9, 0.7), 0)
            let a = r.range(0.08, 0.18)
            effects.add(Effects.Particle(pos: at, vel: float3(r.range(-0.8, 0.8), r.range(0.1, 0.7), r.range(-0.8, 0.8)), life: r.range(1, 2), maxLife: 2.2,
                                         size: r.range(0.3, 0.6), growth: 1, color: float4(core.x * a, core.y * a, core.z * a, a), gravity: 0.1, drag: 1.6, floor: d.origin.y + 0.04))
        }
    }
}

/// A door as it stands, in a joiner's catch-up.
struct DoorRecord: Equatable {
    var door: UInt16
    var state: UInt8
}
