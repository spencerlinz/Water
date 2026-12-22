import Foundation
import simd

/// What a thrown grenade is. The raw values are what a grenade taken in hand is (`Soldier.grenadeInHand`) and what the
/// network carries.
enum GrenadeKind: UInt8, CaseIterable {
    /// Blows up and hurts whoever it reaches.
    case frag = 1
    /// Blinds and deafens, and hurts nobody.
    case flash
    /// Pops and pours out a cloud nobody sees through (`Smoke.swift`).
    case smoke
    /// PHASM's cluster grenade (`MechPhasm.swift`): splits into bomblets `Mech.clusterAhead` short of what it is about to
    /// hit (a mech, a wall, the ground), after `Mech.clusterSplit`, or on whatever it meets sooner.
    case cluster
    /// One of them (`Bomblets.swift`): sticks to whatever it first touches. On a wall or the ground it lies in wait for
    /// `Mech.bombletLie`, and sticks to an enemy mech that treads on it; on a mech it goes off `Mech.bombletFuse` after;
    /// either way up to `Mech.bombletRoll` more (one after another, by its number).
    case bomblet

    var fuse: Float {
        switch self {
        case .frag: return Game.grenadeFuse
        case .flash: return Game.flashFuse
        case .smoke: return Game.smokeFuse
        case .cluster: return Mech.clusterSplit
        case .bomblet: return Mech.bombletLie + 5
        }
    }

    /// What the HUD calls one in hand.
    var title: String {
        switch self {
        case .frag: return "FRAG GRENADE"
        case .flash: return "FLASHBANG"
        case .smoke: return "SMOKE GRENADE"
        case .cluster: return "CLUSTER GRENADE"
        case .bomblet: return "BOMBLET"
        }
    }
}

/// A grenade in flight or lying on the ground. The host decides when it goes off. Clients fly their own copy
/// from the throw it told them about, purely to draw it, and remove it when told about the blast.
struct ThrownGrenade {
    var id: UInt16
    var owner: Int
    var pos: float3
    var vel: float3
    var fuse: Float = Game.grenadeFuse
    var spin: Float = 0
    var resting = false
    var kind = GrenadeKind.frag
    /// A bomblet stuck to a mech, and where on it (`Bomblets.swift`).
    var stuck: StuckTo?
    /// A frag set to go off on what it first hits (`ControlSettings.grenadeImpact`), how long it has flown (it arms
    /// clear of the hand), and the mech it struck square, if it did: that one takes `Mech.fragDirect`. On the host.
    var impact = false
    var flown: Float = 0
    var direct: Int?
    /// A flashbang: it blinds and deafens, and hurts nobody.
    var flash: Bool { kind == .flash }

    init(id: UInt16, owner: Int, pos: float3, vel: float3, fuse: Float = Game.grenadeFuse, spin: Float = 0, resting: Bool = false, kind: GrenadeKind = .frag) {
        self.id = id
        self.owner = owner
        self.pos = pos
        self.vel = vel
        self.fuse = fuse
        self.spin = spin
        self.resting = resting
        self.kind = kind
    }

    init(id: UInt16, owner: Int, pos: float3, vel: float3, fuse: Float = Game.grenadeFuse, spin: Float = 0, resting: Bool = false, flash: Bool) {
        self.init(id: id, owner: owner, pos: pos, vel: vel, fuse: fuse, spin: spin, resting: resting, kind: flash ? .flash : .frag)
    }
}

extension Game {
    static let grenadePrice = 300
    static let maxGrenades = 2
    /// A flashbang costs most of a round's money, and only one can be bought. In a territory match nothing is
    /// bought: one is given for every `streakForFlash` enemies killed without dying, and two can be held.
    static let flashPrice = 2000
    static let maxFlashbangs = 1
    static let maxFlashbangsEarned = 2
    static let streakForFlash = 10
    static let flashFuse: Float = 1.5
    /// How far away it still blinds, how long it blinds someone looking straight at it from close by, and how far
    /// and how long it deafens.
    static let flashRadius: Float = 30
    static let flashBlindTime: Float = 5
    static let flashDeafRadius: Float = 16
    static let flashDeafTime: Float = 5
    /// Pulling the pin and winding up. The grenade leaves the hand at the end of this.
    static let throwTime: Float = 0.5
    /// One held wound up in the hand (`Soldier.throwAim`) has only this much of it left to go when it is let go.
    static let handThrowTime: Float = 0.2
    static let grenadeFuse: Float = 2.4
    /// A frag set to go off on contact: how long it flies before it is armed (clear of the hand), and how long it can go
    /// without hitting anything before it goes off anyway.
    static let impactArm: Float = 0.08
    static let impactFuseLimit: Float = 6
    static let throwSpeed: Float = 17
    static let grenadeGravity: Float = 12
    static let grenadeRadius: Float = 0.032
    static let blastRadius: Float = 9
    static let blastDamage: Float = 130
    /// The same fraction through armor as a rifle round.
    static let blastArmorPen: Float = 0.6

    /// Which grenade a command throws at once, if any: the frag's button a frag, or with none left a flashbang, or a
    /// smoke; the flashbang's button a flashbang, or with none a smoke; the smoke's button a smoke.
    static func grenadeToThrow(_ s: Soldier, cmd: UserCmd) -> GrenadeKind? {
        if cmd.smoke && s.smokes > 0 { return .smoke }
        if cmd.flash { return s.flashbangs > 0 ? .flash : s.smokes > 0 ? .smoke : nil }
        if cmd.grenade { return [GrenadeKind.frag, .flash, .smoke].first { s.carried($0) > 0 } }
        return nil
    }

    /// Runs the throw for one soldier. Returns true while their hands are busy with it.
    func updateThrow(_ s: Soldier, cmd: UserCmd, dt: Float) -> Bool {
        if let kind = Game.grenadeToThrow(s, cmd: cmd), s.throwT <= 0 && s.alive {
            s.throwing = kind
            let wound = s.grenadeInHand == kind.rawValue
            s.throwT = wound ? Game.handThrowTime : Game.throwTime
            s.reloadT = 0
            s.scoped = false
            s.drawT = 0
            if s === player && !wound { onSound?(.grenadePin) }
        }
        if isHuman(s) { s.impactFuse = cmd.impactFuse }
        guard s.throwT > 0 else { return false }
        s.throwT -= dt
        if s.throwT <= 0 {
            s.throwT = 0
            if role != .client { launchGrenade(s) }
            // With none of that kind left the hands go back to the gun, which comes up a little quicker than drawing
            // it from scratch. With another, the next is in hand.
            if let held = GrenadeKind(rawValue: s.grenadeInHand), role != .client, s.carried(held) == 0 { s.grenadeInHand = 0 }
            s.drawT = s.weapon.drawTime * 0.6
        }
        return true
    }

    private func launchGrenade(_ s: Soldier) {
        let kind = s.throwing
        s.throwing = .frag
        switch kind {
        case .flash:
            guard s.flashbangs > 0 else { return }
            s.flashbangs -= 1
        case .smoke:
            guard s.smokes > 0 else { return }
            s.smokes -= 1
            statsSmokes += 1
        case .frag:
            guard s.grenades > 0 else { return }
            s.grenades -= 1
            statsGrenades += 1
        case .cluster, .bomblet:
            return
        }
        var (start, vel) = handThrow(s)
        // A bot's goes off on contact when there is an enemy mech by what it throws at.
        let aimedAt = s.grenadeTarget ?? s.pos
        let impact = kind == .frag && (isHuman(s) ? s.impactFuse
            : mechs.contains { $0.landed && !$0.wrecked && $0.squad != s.squad && length($0.pos - aimedAt) < 25 })
        if let target = s.grenadeTarget {
            vel = Game.lobVelocity(from: start, to: target, gentle: kind == .smoke)
            s.grenadeTarget = nil
        }
        nextGrenadeId &+= 1
        var g = ThrownGrenade(id: nextGrenadeId, owner: s.id, pos: start, vel: vel, fuse: impact ? Game.impactFuseLimit : kind.fuse, kind: kind)
        g.impact = impact
        thrownGrenades.append(g)
        onNetEvent?(.grenadeThrown(id: nextGrenadeId, owner: UInt8(s.id), pos: start, vel: vel, kind: kind))
    }

    /// Where a soldier's grenade would leave their hand now, and how fast: a little above where they look.
    func handThrow(_ s: Soldier) -> (start: float3, vel: float3) {
        let dir = viewForward(yaw: s.yaw, pitch: s.pitch + 0.16)
        let right = float3(cos(s.yaw), 0, -sin(s.yaw))
        var start = s.eye + dir * 0.3 + right * 0.12 + float3(0, -0.05, 0)
        // Standing against a wall: let go from the eye, so it can't start on the far side.
        if !world.lineOfSight(s.eye, start) { start = s.eye }
        return (start, dir * Game.throwSpeed + s.vel * 0.4)
    }

    /// The launch velocity on the low arc that lands on `b`, or the longest throw there is if it's out of range.
    /// `gentle`: no harder than it takes to land there on a high arc (a smoke a few steps off, which thrown flat and hard
    /// would skid on another ten metres).
    static func lobVelocity(from a: float3, to b: float3, gentle: Bool = false, speed: Float = throwSpeed) -> float3 {
        let to = b - a
        let flat = float3(to.x, 0, to.z)
        let d = Swift.max(length(flat), 0.1)
        let g = grenadeGravity
        var v = speed
        if gentle && d - to.y > 0.5 { v = Swift.min(speed, (g * d * d / (d - to.y)).squareRoot() * 1.05) }
        let disc = v * v * v * v - g * (g * d * d + 2 * to.y * v * v)
        let angle = disc >= 0 ? atan((v * v - sqrt(disc)) / (g * d)) : Float.pi / 4
        return flat / d * cos(angle) * v + float3(0, sin(angle) * v, 0)
    }

    /// Is the way out clear? A bot won't bounce one off the wall in front of its own face.
    func canLob(_ s: Soldier, at target: float3, gentle: Bool = false) -> Bool {
        let dir = normalize(Game.lobVelocity(from: s.eye, to: target, gentle: gentle))
        return world.raycast(origin: s.eye, dir: dir, maxT: 4) == nil
    }

    func updateGrenades(dt: Float) {
        updateSmokes(dt: dt)
        guard !thrownGrenades.isEmpty else { return }
        var expired: [ThrownGrenade] = []
        for i in thrownGrenades.indices {
            thrownGrenades[i].fuse -= dt
            if thrownGrenades[i].kind == .bomblet { bombletStep(&thrownGrenades[i]) }
            if !thrownGrenades[i].resting { fly(&thrownGrenades[i], dt: dt) }
            // PHASM's canister: far enough from the hand and near enough what it is about to hit, it splits.
            if role != .client, thrownGrenades[i].kind == .cluster, thrownGrenades[i].fuse > 0,
               thrownGrenades[i].fuse < Mech.clusterSplit - Mech.clusterArm, clusterComing(thrownGrenades[i]) != nil {
                thrownGrenades[i].fuse = 0
            }
            if thrownGrenades[i].fuse <= 0 { expired.append(thrownGrenades[i]) }
        }
        if role == .client {
            // The host's blast event normally removes it first. This only catches one that went missing.
            thrownGrenades.removeAll { $0.fuse < -2 }
            return
        }
        guard !expired.isEmpty else { return }
        thrownGrenades.removeAll { $0.fuse <= 0 }
        for g in expired { detonate(g) }
    }

    private func fly(_ g: inout ThrownGrenade, dt: Float) {
        g.vel.y -= Game.grenadeGravity * dt
        g.spin += length(g.vel) * dt * 2.5
        let travel = g.vel * dt
        let distance = length(travel)
        guard distance > 1e-5 else { return }
        let dir = travel / distance
        // An enemy cleric's bubble: it bounces off its face, which rings (PHASM's cluster splits on it).
        if let owner = soldier(g.owner), let b = bubbleWall(g.pos, dir, maxT: distance + Game.grenadeRadius, squad: owner.squad) {
            let p = g.pos + dir * b.t
            let n = normalize(p - b.center)
            g.pos = p + n * (Game.grenadeRadius + 0.02)
            let into = -dot(g.vel, n)
            if into > 0 { g.vel = (g.vel + n * into * 1.5) * 0.7 }
            if g.kind == .cluster { g.fuse = Swift.min(g.fuse, 0) }
            if g.kind == .bomblet { g.fuse = Swift.min(g.fuse, Mech.bombletFuse) }
            if role != .client { bubbleStruck(b.cleric, at: p) }
            return
        }
        // It bounces off what is drawn, as bullets strike it: not off the collision, which stands proud of the
        // picture in places (a trunk as the outline round it over a body's height, a prop wrapped in prisms, a dome as
        // the boxes that fill it) and faces only six ways.
        let struck = world.shotCast(origin: g.pos, dir: dir, maxT: distance + Game.grenadeRadius)
        glassStruck(from: g.pos, dir: dir, len: struck?.t ?? distance)
        g.flown += dt
        let armed = g.impact && g.flown > Game.impactArm
        // A frag meets an enemy mech: set to go off on contact, it does, square on it; otherwise it bounces off its hull.
        if role != .client, g.kind == .frag, let owner = soldier(g.owner),
           let (m, t) = mechInWay(g.pos, dir, maxT: struck?.t ?? (distance + Game.grenadeRadius), squad: owner.squad) {
            g.pos += dir * t
            if armed {
                g.direct = m.id
                g.fuse = Swift.min(g.fuse, 0)
                return
            }
            let axis = m.shownPos + float3(0, simd_clamp(g.pos.y - m.shownPos.y, 0, m.spec.height), 0)
            var n = g.pos - axis
            n.y = 0
            n = length(n) > 0.01 ? normalize(n) : -dir
            g.pos += n * 0.08
            let into = -dot(g.vel, n)
            if into > 0 {
                g.vel = (g.vel + n * into * 1.42) * 0.6
                onSound?(.impact(g.pos, metal: true))
            }
            return
        }
        // PHASM's: an enemy mech in the way of one. A bomblet sticks to it, the canister splits on it.
        if role != .client, g.kind == .bomblet || g.kind == .cluster, let owner = soldier(g.owner),
           let (m, t) = mechInWay(g.pos, dir, maxT: struck?.t ?? (distance + Game.grenadeRadius), squad: owner.squad) {
            g.pos += dir * t
            if g.kind == .cluster { g.fuse = Swift.min(g.fuse, 0) } else { stick(&g, to: m) }
            return
        }
        guard let hit = struck else {
            g.pos += travel
            if g.pos.y < world.bounds.min.y { g.fuse = Swift.min(g.fuse, 0) }
            return
        }
        g.pos = hit.position + hit.normal * Game.grenadeRadius
        // Set to go off on contact: it does, on whatever it meets.
        if armed && role != .client {
            g.fuse = Swift.min(g.fuse, 0)
            return
        }
        // PHASM's cluster splits on whatever it meets; a bomblet stays there.
        if g.kind == .cluster { g.fuse = Swift.min(g.fuse, 0) }
        if g.kind == .bomblet {
            // It sticks where it struck, wall or ground, and lies in wait.
            g.fuse = Swift.min(g.fuse, Mech.bombletLie + g.roll)
            g.pos = hit.position + hit.normal * 0.06
            g.vel = .zero
            g.resting = true
            return
        }
        let into = -dot(g.vel, hit.normal)
        guard into > 0 else { return }
        if into > 1.4 {
            g.vel += hit.normal * into * 1.42
            g.vel *= 0.78
            onSound?(.impact(g.pos, metal: true))
        } else {
            // Rolling to a stop.
            g.vel += hit.normal * into
            g.vel *= exp(-5 * dt)
            if length(g.vel) < 0.35 && hit.normal.y > 0.5 {
                g.vel = .zero
                g.resting = true
            }
        }
    }

    /// How long a flash at `from` blinds a soldier. Nothing if a wall is between it and their eyes or it is too far
    /// off. Most for someone looking at it from close by. Someone looking away is caught by the light off everything
    /// round them, for about a fifth as long.
    func blindness(of v: Soldier, from: float3) -> Float {
        let eye = v.eye
        let d = length(from - eye)
        guard d < Game.flashRadius, world.lineOfSight(from, eye) else { return 0 }
        let facing = d > 0.01 ? dot(viewForward(yaw: v.yaw, pitch: v.pitch), (from - eye) / d) : 1
        let looking = Swift.max(smoothstep(-0.3, 0.5, facing), 0.22)
        let near = 1 - smoothstep(10, Game.flashRadius, d)
        return Game.flashBlindTime * looking * near
    }

    /// A flashbang goes off: everyone who can see it is blinded, whichever side they are on, the thrower included.
    private func flashBang(_ g: ThrownGrenade) {
        presentFlash(at: g.pos)
        onNetEvent?(.grenadeBlast(id: g.id, pos: g.pos, kind: .flash))
        if let owner = soldiers.first(where: { $0.id == g.owner }) { noiseEvents.append((g.pos, owner.team, 0)) }
        let from = g.pos + float3(0, 0.15, 0)
        for v in soldiers where v.alive {
            let seconds = blindness(of: v, from: from)
            guard seconds > 0.2 else { continue }
            v.blind = Swift.max(v.blind, seconds)
            statsFlashed += 1
            // Someone playing from another Mac is told, so that their own screen goes white.
            if v.remoteControlled { onNetEvent?(.blinded(soldier: UInt8(v.id), tenths: UInt8(clamping: Int(seconds * 10)))) }
        }
    }

    /// Everything you see and hear of a flashbang, on the host and on clients alike: the bang, the light, and for
    /// the player the ringing in their ears if it was close.
    func presentFlash(at p: float3) {
        onSound?(.flashBang(p))
        effects.addLight(p + float3(0, 0.3, 0), color: float3(60, 60, 64), radius: 34, life: 0.22)
        effects.addImpact(at: p, normal: float3(0, 1, 0), metal: true)
        if let me = player, me.alive {
            let d = length(me.eye - p)
            let seconds = Game.flashDeafTime * saturate(1 - d / Game.flashDeafRadius)
            if seconds > me.deaf {
                me.deaf = seconds
                onSound?(.earsRinging(saturate(seconds / Game.flashDeafTime)))
            }
            shake = Swift.max(shake, 0.5 * saturate(1 - d / 12))
        }
    }

    /// Ten enemies killed without dying, in a territory match: a flashbang, if there is room for one.
    func earnFlash(_ s: Soldier) {
        guard s.flashbangs < Game.maxFlashbangsEarned else { return }
        s.flashbangs += 1
        killFeed.append(KillEntry(killer: s.name, killerTeam: s.team, victim: "A FLASHBANG", victimTeam: s.team, weapon: "earned", headshot: false))
        onNetEvent?(.flashEarned(soldier: UInt8(s.id)))
    }

    private func detonate(_ g: ThrownGrenade) {
        if g.kind == .flash { return flashBang(g) }
        if g.kind == .smoke { return popSmoke(g) }
        if g.kind == .cluster { return clusterBurst(g) }
        if g.kind == .bomblet { return bombletBlast(g) }
        presentGrenadeBlast(at: g.pos)
        onNetEvent?(.grenadeBlast(id: g.id, pos: g.pos, kind: .frag))
        // Against a wall, it blows a hole in it; by a car, it sets it off.
        blastDestruction(at: g.pos, wall: nil, kind: WallHole.frag, by: soldiers.first(where: { $0.id == g.owner }))
        guard let owner = soldiers.first(where: { $0.id == g.owner }) else { return }
        noiseEvents.append((g.pos, owner.team, 0))
        // Struck square, a mech takes the whole of it; the blast reaches the others.
        if let id = g.direct, let m = mechs.first(where: { $0.id == id }) { damageMech(m, Mech.fragDirect, by: owner, at: g.pos) }
        blastMechs(at: g.pos, by: owner, radius: Game.blastRadius * 1.2, damage: Mech.fragVsMech, sparing: g.direct)
        let from = g.pos + float3(0, 0.15, 0)
        // It hurts enemies and whoever threw it. Teammates are safe, as they are from bullets.
        for v in soldiers where v.alive && (v === owner || v.team != owner.team) {
            let exposed = [v.chest, v.headCenter, v.pos + float3(0, 0.3, 0)].filter { world.lineOfSight(from, $0) }
            guard let d = exposed.map({ length($0 - from) }).min(), d < Game.blastRadius else { continue }
            var damage = bubbleTakes(Game.blastDamage * pow(1 - d / Game.blastRadius, 1.3), squad: v.squad, at: v.chest, from: owner, or: g.pos)
            if damage <= 0 { continue }
            if v.armor > 0 {
                let reduced = damage * Game.blastArmorPen
                v.armor = Swift.max(0, v.armor - (damage - reduced) * 0.5)
                damage = reduced
            }
            if mode == .royale && v.kit.downed {
                v.lastHitFrom = g.pos
                v.hurtFlash = 1
                onNetEvent?(.hurt(victim: UInt8(v.id), from: g.pos))
                hurtDowned(v, damage, by: owner, weapon: "FRAG", headshot: false, reward: WeaponDef.frag.killReward)
                continue
            }
            // The suit's armour, or out of it a royale's plate (`shieldAbsorb`).
            let unshielded = damage
            damage = shieldAbsorb(v, damage)
            let soaked = unshielded - damage
            if v !== owner && isEnemy(v, owner) { owner.credit(damage: soaked + Swift.min(damage, Swift.max(v.health, 0))) }
            v.health -= damage
            if v !== owner { statsGrenadeHits += 1 }
            v.lastHitFrom = g.pos
            v.hurtFlash = 1
            onNetEvent?(.hurt(victim: UInt8(v.id), from: g.pos))
            if v !== owner {
                onNetEvent?(.hitConfirm(shooter: UInt8(owner.id), headshot: false))
                v.brain?.notifyHit(by: owner)
                if owner === player {
                    hitMarker = 0.22
                    hitMarkerHead = false
                    onSound?(.hitConfirm(headshot: false))
                }
            }
            if v.health <= 0 {
                if v !== owner { statsGrenadeKills += 1 }
                fall(v, by: owner, weapon: "FRAG", headshot: false, reward: WeaponDef.frag.killReward)
            }
        }
    }

    /// What a heavy rocket going off is sent as (`NetEvent.grenadeBlast`'s id): `UInt16.max` is any other projectile's.
    static let heavyBlastID = UInt16.max - 1
    /// THE SEEKER's (`MechSeeker.swift`), told as blasts with no grenade: a boulder landing (concrete, brick), one breaking
    /// up in its claw, and the dust of a wall it struck or tore into.
    static let rockLandID = UInt16.max - 2
    static let rockLandBrickID = UInt16.max - 3
    static let rockBreakID = UInt16.max - 4
    static let rockDustID = UInt16.max - 5
    /// A piece of debris left lying for a SEEKER to pick up (concrete, brick), and one picked up (`MechSeeker.swift`).
    static let lumpID = UInt16.max - 6
    static let lumpBrickID = UInt16.max - 7
    static let lumpTakenID = UInt16.max - 8

    /// A launcher's or a mech's rocket going off, on the host and on clients alike: a grenade's blast and scorch, a
    /// fireball twice its size, burning pieces and a ring of dust thrown out, and a deep boom felt close by.
    func presentRocketBlast(at p: float3) {
        presentGrenadeBlast(at: p, heard: .explosion(p))
        let ground = world.groundHeight(at: p + float3(0, 0.3, 0), radius: 0.1)
        effects.addRocketBlast(at: p, ground: p.y - ground < 4 ? ground : nil)
        if let me = player, me.alive { shake = Swift.max(shake, 1.1 * saturate(1 - length(me.pos - p) / 26)) }
    }

    /// Everything you see and hear of a blast, on the host and on clients alike.
    func presentGrenadeBlast(at p: float3, heard: GameSound? = nil) {
        onSound?(heard ?? .grenadeBlast(p))
        effects.addGrenadeBlast(at: p)
        if let ground = world.raycast(origin: p, dir: float3(0, -1, 0), maxT: 0.5) {
            effects.addScorch(at: ground.position, normal: ground.normal)
        }
        // And on a wall it went off against (round a hole in it, if it made one; a solid tower's face just blackened).
        if map.city != nil {
            var near: RayHit?
            for d in [float3(1, 0, 0), float3(-1, 0, 0), float3(0, 0, 1), float3(0, 0, -1)] {
                if let h = world.shotCast(origin: p + float3(0, 0.2, 0), dir: d, maxT: 0.7), h.t < (near?.t ?? .greatestFiniteMagnitude) { near = h }
            }
            if let h = near { effects.addScorch(at: h.position, normal: h.normal) }
        }
        if let me = player, me.alive {
            shake = Swift.max(shake, 0.85 * saturate(1 - length(me.pos - p) / 16))
        }
    }

    /// A live grenade close enough to worry the player, and with a clear path to them.
    func grenadeThreat(to s: Soldier) -> ThrownGrenade? {
        thrownGrenades.first { $0.kind == .frag && length($0.pos - s.chest) < Game.blastRadius * 0.7 && world.lineOfSight($0.pos + float3(0, 0.15, 0), s.chest) }
    }
}
