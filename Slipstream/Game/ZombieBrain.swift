import Foundation
import simd

// How the dead move and fight, on the host (`Zombies.swift`). Each picks someone of the squad, goes for them and claws
// at them when in reach. A shambler goes for whoever is nearest, straight in; one with more `smarts` picks whoever is
// alone, hurt or down and fewest of its kind are already after, keeps to the bots' grid round the cabins and rocks
// (`RoyaleNav`), comes at them from the side (its `flank`) and weaves when it is being shot. None of them shoots, buys,
// loots or opens anything: the commands they give are only walking, turning and a hop.

extension Game {
    func zombieThink(_ s: Soldier, dt: Float) -> UserCmd {
        var m = s.zombieMind
        defer { s.zombieMind = m }
        var cmd = UserCmd(yaw: s.yaw, pitch: 0)
        guard s.alive, let t = s.zombie, let r = royale, let z = r.zombies, r.phase == .live, role != .client else { return cmd }
        m.retargetT -= dt
        m.swingT -= dt
        m.pathT -= dt
        m.losT -= dt
        m.hopT -= dt

        // Someone to go for.
        var victim = soldier(m.target)
        if m.retargetT <= 0 || victim.map({ !$0.alive || $0.npc }) ?? true {
            m.retargetT = 0.7 + z.rng.float() * 0.6
            victim = zombieTarget(s, t, z)
            if victim?.id != m.target {
                m.target = victim?.id ?? -1
                m.path = []
                m.bestDistance = .greatestFiniteMagnitude
                m.stuckT = 0
            }
        }
        guard let v = victim else {
            // Nobody left: stand and sway.
            m.swinging = false
            return cmd
        }
        let to = v.pos - s.pos
        let flat = float2(to.x, to.z)
        let d = length(flat)

        // A swipe under way lands a moment after it starts, on whoever is still in reach.
        if m.hitT > 0 {
            m.hitT -= dt
            if m.hitT <= 0 {
                if d < t.kind.reach + 0.45 && abs(to.y) < 1.7 && v.alive { zombieClaw(s, v, z) }
                m.swingT = t.kind.swingEvery
            }
        }
        m.swinging = m.hitT > 0 || m.swingT > t.kind.swingEvery - 0.25

        // On a wall like a spider (`Movement.spiderSlice`): square into it until it is over the top.
        if s.motion.spider {
            let n = s.motion.spiderNormal
            cmd.yaw = atan2(n.x, n.z)
            cmd.forward = 1
            m.climbTo = Swift.max(m.climbTo, v.pos.y)
            m.stuckT = 0
            m.bestDistance = d
            return cmd
        }

        // In reach: face them and swipe.
        if d < t.kind.reach && abs(to.y) < 1.6 {
            cmd.yaw = atan2(-to.x, -to.z)
            if m.hitT <= 0 && m.swingT <= 0 {
                m.hitT = t.kind == .brute ? 0.42 : 0.28
                z.statsSwipes += 1
            }
            // A step in, slowly, to keep them in reach as they back off.
            cmd.forward = d > t.kind.reach * 0.6 ? 0.3 : 0
            m.stuckT = 0
            return cmd
        }

        // Where to go: straight for them, or round to the side for the cleverer ones until close.
        var goal = v.pos
        if m.flank != 0 && d > 9 {
            let side = float3(-flat.y, 0, flat.x) / Swift.max(d, 0.01)
            goal = v.pos + side * m.flank * Swift.min(d * 0.45, 14)
        }
        // Someone up on something (a roof, a rock), not just up a slope: round to the foot of it outside, then straight
        // into the wall there and up it. Never in at a door to stand under them.
        // Already up there itself (on the roof, going up its slope to them): it walks.
        m.climbFootT -= dt
        let terrainY = world.terrain?.height(v.pos.x, v.pos.z) ?? 0
        let upHere = s.onGround && s.pos.y - (world.terrain?.height(s.pos.x, s.pos.z) ?? 0) > 1.3
        var atFoot = false, inFront = false
        if to.y > 0.9 && v.pos.y - terrainY > 1.3 && d < 40 && !upHere {
            if v.onGround && m.climbFootT <= 0 {
                // Where to go up from, found once for where they stand and shared; the nearest of them.
                if z.climbFeet[v.id].map({ length($0.at - v.pos) > 1.5 }) ?? true {
                    z.climbFeet[v.id] = (v.pos, zombieClimbFeet(to: v.pos))
                }
                let near = z.climbFeet[v.id]?.feet.min { length(float2($0.foot.x - s.pos.x, $0.foot.z - s.pos.z)) < length(float2($1.foot.x - s.pos.x, $1.foot.z - s.pos.z)) }
                m.climbFoot = near?.foot
                m.climbInto = near?.into ?? .zero
                m.climbFootT = 0.8 + z.rng.float() * 0.6
            }
            if let f = m.climbFoot {
                // At it: into the wall. Out in front of it: straight to it. Elsewhere: round by the grid to a place a
                // couple of metres out in front of it (the grid's squares are too coarse to find the foot of the wall
                // itself, and would as soon have it inside).
                let off = s.pos - f
                let flatOff = length(float2(off.x, off.z))
                let outward = dot(float3(off.x, 0, off.z), -m.climbInto)
                let aside = length(float3(off.x, 0, off.z) + m.climbInto * outward)
                if flatOff < 1.2 || (s.motion.wallT < 0.15 && dot(s.motion.wallNormal, -m.climbInto) > 0.7 && flatOff < 2.5) {
                    atFoot = true
                    goal = f + m.climbInto * 3
                } else if outward > 0.3 && outward < 3.5 && aside < 1.2 {
                    inFront = true
                    goal = f
                } else {
                    goal = f - m.climbInto * 2
                }
            }
        } else {
            m.climbFoot = nil
        }
        // Straight at them when there is nothing in the way: checked a few times a second.
        if m.losT <= 0 {
            m.losT = 0.3
            let near: Float = 10 + 22 * t.smarts
            m.direct = d < near && world.lineOfSight(s.pos + float3(0, 0.7, 0), v.pos + float3(0, 0.7, 0))
                && world.lineOfSight(s.pos + float3(0, 1.4, 0), v.pos + float3(0, 1.2, 0))
        }
        var steer: float3
        // Seeing them up there is no way round to a foot: the grid takes it there.
        let roundToFoot = m.climbFoot != nil && !atFoot && !inFront
        if (m.direct && !roundToFoot) || r.nav == nil || atFoot || inFront {
            steer = goal - s.pos
        } else {
            // The grid round what's in the way, searched again as the target moves or now and then.
            let stale = m.path.isEmpty || m.pathIndex >= m.path.count || length(float2(m.pathFor.x - goal.x, m.pathFor.z - goal.z)) > 5 + d * 0.15
            if (stale || m.pathT <= 0) && z.pathsLeft > 0, let nav = r.nav {
                z.pathsLeft -= 1
                z.statsPaths += 1
                m.path = nav.findPath(from: s.pos, to: goal, budget: 4000 + Int(t.smarts * 12000)) ?? []
                m.pathIndex = 0
                m.pathFor = goal
                // A shambler sticks to a stale way longer.
                m.pathT = 3 - 1.6 * t.smarts + z.rng.float()
            }
            while m.pathIndex < m.path.count && length(float2(m.path[m.pathIndex].x - s.pos.x, m.path[m.pathIndex].z - s.pos.z)) < 1.4 {
                m.pathIndex += 1
            }
            steer = m.pathIndex < m.path.count ? m.path[m.pathIndex] - s.pos : goal - s.pos
        }
        steer.y = 0
        let len = length(steer)
        if len < 0.01 { return cmd }
        var dir = steer / len

        // Not walking into the rest of the dead.
        var apart = float3.zero
        for o in soldiers where o !== s && o.alive && o.zombie != nil {
            let off = s.pos - o.pos
            let dd = length_squared(float2(off.x, off.z))
            if dd < 1.1 && dd > 1e-4 { apart += float3(off.x, 0, off.z) / dd }
        }
        if length_squared(apart) > 0 { dir = normalize(dir + apart * 0.35) }
        cmd.yaw = atan2(-dir.x, -dir.z) + sin(zombieSway(s, m)) * (t.kind == .runner ? 0.03 : 0.08)
        cmd.forward = 1
        // Being shot at, a clever one weaves as it comes.
        if t.smarts > 0.45 && s.hurtFlash > 0.2 && d > 5 {
            cmd.strafe = sin(time * 5 + m.phase) * t.smarts
        }

        // Up to them, or over what is in the way. At a wall, a leap twice a soldier's, and held square into it the
        // movement climbs it and pulls up over the top (`Movement`'s wall climb and mantle): someone above and close
        // with no way round to them (a roof, a porch, a rock) is gone after at once; a fence, a crate or a wall it has
        // been pushing into, after a moment.
        let touching = s.motion.wallT < 0.15 && length_squared(s.motion.wallNormal) > 0.5
        let pace = length(float2(s.vel.x, s.vel.z))
        // Walking into it, not along it: a wall brushed past on the way round is no reason to go up it.
        let into = touching ? dot(float3(-sin(cmd.yaw), 0, -cos(cmd.yaw)), -s.motion.wallNormal) : 0
        if s.onGround { m.pushT = into > 0.6 && pace < 0.35 * t.speed ? m.pushT + dt : 0 }
        let noWay = m.direct || m.pathIndex >= m.path.count
        let wallBetween = touching && dot(float3(flat.x, 0, flat.y) / Swift.max(d, 0.01), -s.motion.wallNormal) > 0.3
        // Someone above with no way up to them, or a wall it has been pushing into on its way to them: up it like a
        // spider, as high as it takes, round the eaves and over the top. Kept through the leap at the wall (`climbT`),
        // which takes it off the ground and so off pushing.
        // Up on something with a foot to go up from, only from there, never from inside under them.
        let overhead = to.y > 0.9 && d < 16 && (noWay || m.pushT > 0.3 || atFoot || (m.climbT > 0 && !s.onGround))
            && (m.climbFoot == nil || atFoot) && !upHere
        m.climbTo = overhead ? v.pos.y : -.greatestFiniteMagnitude
        let above = overhead && (wallBetween || (atFoot && touching))
        if s.onGround && m.hopT <= 0 && touching && (above || (m.pushT > 0.5 && !upHere)) {
            cmd.jump = true
            m.hopT = 0.9
            m.climbT = 1.6
            m.pushT = 0
            z.statsClimbs += 1
        }
        if m.climbT > 0 {
            m.climbT -= dt
            if !s.onGround && s.motion.wallT < 0.15 {
                let n = s.motion.wallNormal
                cmd.yaw = atan2(n.x, n.z)
            }
            cmd.forward = 1
            cmd.strafe = 0
            // Back on the ground, on top or not: done with this one.
            if s.onGround && m.climbT < 1.3 { m.climbT = 0 }
        }

        // Getting no closer for a while: a hop, and a fresh search; much longer, and it gives up on that one.
        if d < m.bestDistance - 1 {
            m.bestDistance = d
            m.stuckT = 0
        } else {
            m.stuckT += dt
        }
        let speed = length(float2(s.vel.x, s.vel.z))
        if m.stuckT > 2.5 && speed < 0.4 && m.hopT <= 0 && s.onGround {
            cmd.jump = true
            m.hopT = 1.2
            m.path = []
            m.direct = false
            m.losT = 0.6
        }
        if m.stuckT > 20 {
            // Somewhere it can't get from: back into the pool, to come again from somewhere else.
            m.stuckT = 0
            z.statsUnstuck += 1
            s.alive = false
            s.health = 0
            s.pos.y -= 400
            m.deadT = Zombies.corpseTime
            if z.phase == .wave { z.toSpawn += 1 }
        }
        return cmd
    }

    /// Where the dead go up to someone standing on top of something (a roof, a rock), with sky over them: places on the
    /// ground just off it (not on its slope), with open sky over them to above their head, each square to a wall that
    /// is solid low down and over a head (a window will do, never a door, a step or a fence) for a way to either side
    /// (not a corner), with the way into it. Looked for straight out from them along the four ways of the map, from
    /// where they are and from points either side of them a metre and a half apart, half a metre at a time to 14 m.
    /// None for someone under a roof (upstairs inside).
    func zombieClimbFeet(to v: float3) -> [(foot: float3, into: float3)] {
        guard !world.overlaps(AABB(min: v + float3(-0.25, 1.9, -0.25), max: v + float3(0.25, 6, 0.25))) else { return [] }
        let hw: Float = 0.35
        var feet: [(foot: float3, into: float3)] = []
        for out in [float3(1, 0, 0), float3(-1, 0, 0), float3(0, 0, 1), float3(0, 0, -1)] {
            let across = float3(-out.z, 0, out.x)
            for lane in -4...4 {
                let from = v + across * (Float(lane) * 1.5)
                var r: Float = 0.5
                while r <= 14 {
                    let p = from + out * r
                    let g = world.groundHeight(at: float3(p.x, v.y - 0.9, p.z), radius: hw)
                    let column = AABB(min: float3(p.x - hw, g + 0.05, p.z - hw), max: float3(p.x + hw, v.y + 2, p.z + hw))
                    // On the ground (or a step or a porch off it), not still on the slope of the roof they are on.
                    let land = world.terrain?.height(p.x, p.z) ?? 0
                    guard v.y - g > 0.9, g - land < 0.7, !world.overlaps(column) else {
                        r += 0.5
                        continue
                    }
                    // Off it, and out from under any eave. Back toward them, the first thing in the way of a body: a wall
                    // if it is solid low down (where a door would be open) and over a head (over any window or door), here
                    // and either side. The foot is against it, with room to stand.
                    func solid(_ back: Float, _ side: Float, _ y0: Float, _ y1: Float) -> Bool {
                        let w = p - out * back + across * side
                        return world.overlaps(AABB(min: float3(w.x - 0.05, g + y0, w.z - 0.05), max: float3(w.x + 0.05, g + y1, w.z + 0.05)))
                    }
                    if v.y - g < Move.spiderRise - 1,
                       let wall = stride(from: hw + 0.05, through: hw + Move.spiderOut + 0.3, by: 0.1).first(where: { solid($0, 0, 0.3, 2.8) }),
                       [-0.45, 0, 0.45].allSatisfy({ solid(wall + 0.1, $0, 0.25, 0.9) && solid(wall + 0.1, $0, 2.3, 2.8) }) {
                        let foot = p - out * Swift.max(0, wall - 0.45)
                        let room = AABB(min: float3(foot.x - 0.28, g + 0.05, foot.z - 0.28), max: float3(foot.x + 0.28, g + 1.8, foot.z + 0.28))
                        if !world.overlaps(room) { feet.append((float3(foot.x, g, foot.z), -out)) }
                    }
                    break
                }
            }
        }
        return feet
    }

    private func zombieSway(_ s: Soldier, _ m: ZombieMind) -> Float { time * (s.zombie?.kind == .runner ? 3.2 : 1.6) + m.phase }

    /// Whom one of the dead goes for. A shambler: whoever is nearest and standing. A clever one: whoever is alone, hurt
    /// or down, and not already set on by the rest.
    private func zombieTarget(_ s: Soldier, _ t: ZombieTraits, _ z: ZombieState) -> Soldier? {
        let squad = soldiers.filter { !$0.npc && $0.alive && !$0.kit.aboard }
        guard !squad.isEmpty else { return nil }
        var hunting: [Int: Int] = [:]
        if t.smarts > 0.3 {
            for o in soldiers where o.alive && o.zombie != nil && o !== s && o.zombieMind.target >= 0 { hunting[o.zombieMind.target, default: 0] += 1 }
        }
        var best: Soldier?
        var bestScore = Float.greatestFiniteMagnitude
        for v in squad {
            let d = length(v.pos - s.pos)
            var score = d
            if v.kit.downed {
                // Only the cleverer ones finish off the downed while others stand.
                score += t.smarts > 0.5 ? -18 * t.smarts : 35
            }
            if t.smarts > 0.3 {
                let alone = !squad.contains { $0 !== v && !$0.kit.downed && length($0.pos - v.pos) < 9 }
                if alone { score -= 16 * t.smarts }
                let worn = 1 - Swift.min(1, (v.health + v.kit.shield) / 150)
                score -= worn * 22 * t.smarts
                score += Float(hunting[v.id] ?? 0) * 3.5 * t.smarts
            }
            // Keeps to the one it was after unless another is much better.
            if v.id == s.zombieMind.target { score -= 6 }
            if score < bestScore {
                bestScore = score
                best = v
            }
        }
        return best
    }

    /// A swipe that lands: shields first, then health; down if a squadmate still stands, out otherwise. A brute's
    /// throws them back.
    private func zombieClaw(_ s: Soldier, _ v: Soldier, _ z: ZombieState) {
        guard let t = s.zombie else { return }
        z.statsClaws += 1
        var dmg = t.claw
        v.lastHitFrom = s.pos
        v.hurtFlash = 1
        onNetEvent?(.hurt(victim: UInt8(clamping: v.id), from: s.pos))
        if v === player { onSound?(.hitConfirm(headshot: false)) }
        if v.kit.downed {
            hurtDowned(v, dmg, by: s, weapon: "Claws", headshot: false)
            return
        }
        dmg = suitAbsorb(v, dmg)
        dmg = royaleAbsorb(v, dmg)
        v.health -= dmg
        v.brain?.notifyHit(by: s)
        var away = v.pos - s.pos
        away.y = 0
        if length_squared(away) > 1e-4 {
            v.vel += normalize(away) * (t.kind == .brute ? 5.5 : 1.2) + float3(0, t.kind == .brute ? 2.5 : 0, 0)
        }
        if v.health <= 0 { fall(v, by: s, weapon: "Claws", headshot: false) }
    }
}
