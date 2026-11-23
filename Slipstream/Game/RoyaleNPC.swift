import Foundation
import simd

// The map's own people, in a battle royale on a map that has them (`RoyaleRules.npcGroups`): armed locals holding
// places round the city in small groups. They stay near where they are, fight whoever comes close or shoots at them,
// and carry cash, which with their gun is what they leave behind. They are soldiers like any other, so they are drawn,
// sent over the network and shot the same way, but in no squad: nobody counts them toward who is left, they never
// fight each other, and they never board the ship or pick anything up.

/// What one of them is up to.
struct NPCMind {
    /// Where they hold.
    var home = float3.zero
    /// Who they are fighting (a soldier id), or -1.
    var target = -1
    /// Seconds they keep after someone they've lost sight of.
    var alert: Float = 0
    var lastSeen = float3.zero
    /// Until the next look round for someone to fight.
    var lookT: Float = 0
    /// Before they start shooting at someone just seen.
    var react: Float = 0
    /// Firing for this long, then holding off for `pause`.
    var burst: Float = 0
    var pause: Float = 0
    /// How far off their aim is, picked afresh every so often.
    var miss = float2.zero
    var missT: Float = 0
    /// Stepping to one side in a fight.
    var strafe: Float = 0
    var strafeT: Float = 0
    /// A spot near home they are walking to, and how long they stand once there.
    var wander: float3?
    var idle: Float = 0
}

extension Game {
    /// How far an NPC sees someone to fight, and how far from home they'll go after them.
    static let npcSight: Float = 46
    static let npcLeash: Float = 22

    var royaleRules: RoyaleRules { map.royale == nil ? RoyaleRules() : RoyaleRules.of(map.id) }

    /// Places the map's people for a new match: the same on every Mac in it, from the match's seed. Those of a match
    /// before go first.
    func placeNPCs(_ r: RoyaleState) {
        if let first = soldiers.firstIndex(where: { $0.npc }) {
            soldiers.removeSubrange(first...)
            if characterIDs.count > first { characterIDs.removeSubrange(first...) }
        }
        let groups = royaleRules.npcGroups
        guard groups > 0, !r.layout.pois.isEmpty else { return }
        var rng = SeededRandom(seed: r.seed ^ 0x5EED_A11E)
        // The places, busiest first, each taken once before any twice.
        var pois = r.layout.pois.sorted { $0.tier > $1.tier }
        for i in pois.indices.reversed() where i > 0 {
            let j = rng.int(i + 1)
            if pois[i].tier == pois[j].tier { pois.swapAt(i, j) }
        }
        let looks = CharacterRoster.all
        let guns: [WeaponKind] = [.smg, .pistol, .rifle, .smg, .carbine, .pistol]
        for g in 0..<groups {
            let poi = pois[g % pois.count]
            // Where they hold: a spot of loot near the place's middle, out of doors when there is one.
            let near = r.layout.loot.filter { length(float2($0.position.x - poi.center.x, $0.position.z - poi.center.z)) < poi.radius * 0.8 }
            let outdoors = near.filter { $0.building < 0 }
            let pool = outdoors.isEmpty ? near : outdoors
            guard !pool.isEmpty else { continue }
            let base = pool[rng.int(pool.count)].position
            let size = 3 + rng.int(2)
            for k in 0..<size {
                let a = rng.range(0, 2 * .pi), d = Float(k) * 1.6
                var p = base + float3(cos(a) * d, 0, sin(a) * d)
                let ground = world.groundHeight(at: p + float3(0, 1.2, 0), radius: 0.2)
                if abs(ground - base.y) > 0.6 || world.overlaps(AABB(min: float3(p.x - 0.3, ground + 0.1, p.z - 0.3), max: float3(p.x + 0.3, ground + 1.7, p.z + 0.3))) {
                    p = base
                } else {
                    p.y = ground
                }
                let look = looks[rng.int(looks.count)]
                let s = Soldier(id: soldiers.count, name: "Local", team: look.team, isPlayer: false)
                s.npc = true
                s.squad = s.id
                s.skill = rng.range(0.2, 0.45)
                s.pos = p
                s.yaw = rng.range(-.pi, .pi)
                s.alive = true
                s.health = 100
                s.kit = RoyaleKit()
                s.kit.aboard = false
                for t in [AmmoType.light, .heavy, .marksman] { s.kit.ammo[t.rawValue] = 9999 }
                let gun = guns[rng.int(guns.count)]
                if WeaponDef.def(gun).isHandgun {
                    s.primary = nil
                    s.hasSidearm = true
                    s.sidearm = gun
                    s.slot = 1
                    s.mag = [0, WeaponDef.def(gun).magazine]
                } else {
                    s.equip(gun, mag: WeaponDef.def(gun).magazine, reserve: 9999)
                    s.slot = 0
                }
                s.money = (1 + rng.int(5)) * 50 + 100
                s.npcMind = NPCMind()
                s.npcMind.home = p
                s.npcMind.idle = rng.range(0, 4)
                soldiers.append(s)
                characterIDs.append(look.id)
            }
        }
    }

    /// What an NPC does this step: look about near home, or fight.
    func npcThink(_ s: Soldier, dt: Float) -> UserCmd {
        var m = s.npcMind
        defer { s.npcMind = m }
        var cmd = UserCmd(yaw: s.yaw, pitch: s.pitch)
        guard s.alive, royale?.phase != .ended else { return cmd }

        // Look round for someone to fight, a few times a second.
        m.lookT -= dt
        if m.lookT <= 0 {
            m.lookT = 0.25 + randf(0, 0.1)
            let facing = viewForward(yaw: s.yaw, pitch: 0)
            var best: Soldier?
            var bestD = Game.npcSight
            for t in soldiers where t.alive && !t.npc && !t.kit.aboard {
                let to = t.pos - s.pos
                let d = length(to)
                guard d < bestD else { continue }
                // In front of them, unless close, or they're already fighting.
                let ahead = dot(to / Swift.max(d, 0.01), facing)
                guard d < 9 || ahead > -0.2 || m.target >= 0 else { continue }
                guard world.lineOfSight(s.eye, t.chest) || world.lineOfSight(s.eye, t.eye) else { continue }
                best = t
                bestD = d
            }
            if let b = best {
                if m.target != b.id { m.react = 0.55 - 0.4 * s.skill + randf(0, 0.35) }
                m.target = b.id
                m.alert = 7
                m.lastSeen = b.pos
            } else if m.target >= 0 {
                m.alert -= 0.3
                if m.alert <= 0 { m.target = -1 }
            }
        }
        // Shot at by someone they haven't seen: they turn to where it came from.
        if m.target < 0 && s.hurtFlash > 0.95, let from = s.lastHitFrom {
            m.lastSeen = from
            m.alert = 4
            let away = from - s.pos
            if length(away) > 0.5 { s.yaw = atan2(-away.x, -away.z) }
        }

        let homeOff = s.pos - m.home
        let farFromHome = length(float2(homeOff.x, homeOff.z)) > Game.npcLeash
        if m.target >= 0, let t = soldier(m.target), t.alive {
            // Fighting: turn to them, a little off, and shoot in bursts once they've had a moment to react.
            m.missT -= dt
            if m.missT <= 0 {
                m.missT = 0.3 + randf(0, 0.25)
                let spread = 0.075 - 0.05 * s.skill
                m.miss = float2(randf(-spread, spread), randf(-spread * 0.6, spread * 0.6))
            }
            let see = length(t.pos - m.lastSeen) < 0.01 || m.alert > 6.5
            let aimAt = see ? t.chest : m.lastSeen + float3(0, 1.3, 0)
            let to = aimAt - s.eye
            let want = (yaw: atan2(-to.x, -to.z) + m.miss.x, pitch: asin(simd_clamp(to.y / Swift.max(length(to), 0.01), -1, 1)) + m.miss.y)
            let turn = Swift.min(1, dt * (5 + 4 * s.skill))
            cmd.yaw = s.yaw + wrapAngle(want.yaw - s.yaw) * turn
            cmd.pitch = s.pitch + (want.pitch - s.pitch) * turn
            m.react -= dt
            let onTarget = abs(wrapAngle(want.yaw - cmd.yaw)) < 0.2
            if m.react <= 0 && onTarget && see {
                if m.burst > 0 {
                    m.burst -= dt
                    cmd.fire = true
                    if m.burst <= 0 { m.pause = 0.5 + randf(0, 0.8) }
                } else {
                    m.pause -= dt
                    if m.pause <= 0 { m.burst = 0.4 + randf(0, 0.7) }
                }
            }
            // A step to one side and back, and back home if the fight has drawn them too far.
            m.strafeT -= dt
            if m.strafeT <= 0 {
                m.strafeT = 0.8 + randf(0, 1.2)
                m.strafe = [Float(-1), 0, 1][Int(randf(0, 2.99))]
            }
            cmd.strafe = m.strafe * 0.6
            if farFromHome {
                let back = m.home - s.pos
                let rel = wrapAngle(atan2(-back.x, -back.z) - cmd.yaw)
                cmd.forward = cos(rel)
                cmd.strafe = -sin(rel)
            }
            return cmd
        }
        m.target = -1

        // Nothing to fight: stand about near home, now and then walking a few metres.
        if let w = m.wander {
            let to = w - s.pos
            if length(float2(to.x, to.z)) < 0.8 {
                m.wander = nil
                m.idle = 3 + randf(0, 6)
            } else {
                cmd.yaw = s.yaw + wrapAngle(atan2(-to.x, -to.z) - s.yaw) * Swift.min(1, dt * 4)
                cmd.pitch = s.pitch * 0.9
                cmd.forward = 0.45
                m.idle -= dt
                // Walked into something: give up on it.
                if m.idle < -8 { m.wander = nil; m.idle = 2 }
            }
        } else {
            m.idle -= dt
            if m.idle <= 0 {
                let a = randf(0, 2 * .pi), d = randf(1.5, 7)
                m.wander = m.home + float3(cos(a) * d, 0, sin(a) * d)
                m.idle = 0
            }
            // Looking about.
            cmd.yaw = s.yaw + sin(time * 0.4 + Float(s.id)) * dt * 0.3
            cmd.pitch = s.pitch * 0.95
        }
        return cmd
    }
}
