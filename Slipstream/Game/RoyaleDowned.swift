import Foundation
import simd

// Knockdowns and revives, in a battle royale.
//
// Running out of health doesn't kill someone while a squadmate is still on their feet: they are knocked down. Down,
// they crawl, can't shoot, heal or pick anything up, and have 100 health of their own (`RoyaleKit.bleed`) that drains
// over `Royale.bleedTime` and that enemy fire takes off (shields don't help). A squadmate who stands over them and
// holds Use for `Royale.reviveTime` gets them back up with `Royale.revivedHealth`; the bleeding stops while they do.
// When nobody in the squad is left standing, everyone down is out.

extension Game {
    func soldier(_ id: Int) -> Soldier? { id >= 0 && id < soldiers.count ? soldiers[id] : nil }

    /// Health ran out: knocked down if a squadmate is still standing (in a royale), killed otherwise.
    func fall(_ v: Soldier, by s: Soldier?, weapon: String, headshot: Bool, reward: Int? = nil) {
        if v.god {
            v.health = 100
            return
        }
        // (Never in Mech Killstreak, where everyone is in a mech and comes back.)
        guard mode == .royale, royale?.killstreak == nil, royale?.downpour == nil, v.alive, !v.kit.downed, role != .client, !v.npc,
              soldiers.contains(where: { $0 !== v && $0.squad == v.squad && $0.alive && !$0.kit.downed && !$0.kit.aboard }) else {
            kill(v, by: s, weapon: weapon, headshot: headshot, reward: reward)
            return
        }
        knock(v, by: s, weapon: weapon, headshot: headshot)
    }

    private func knock(_ v: Soldier, by s: Soldier?, weapon: String, headshot: Bool) {
        royale?.statsKnocks += 1
        v.health = 0
        v.kit.downed = true
        v.kit.bleed = 100
        v.kit.reviveT = 0
        v.kit.reviver = -1
        v.kit.knockedBy = s?.id ?? -1
        v.kit.using = nil
        stopReviving(v)
        v.reloadT = 0
        v.scoped = false
        v.grenadeInHand = 0
        // Crouch is held from here, so the knock isn't taken as a press (which would start a slide).
        v.motion.crouchHeld = true
        if let s, s !== v {
            killFeed.append(KillEntry(killer: s.name, killerTeam: s.team, victim: v.name, victimTeam: v.team, weapon: weapon, headshot: headshot, knock: true))
        } else {
            killFeed.append(KillEntry(killer: "", killerTeam: v.team, victim: v.name, victimTeam: v.team, weapon: weapon, headshot: false, knock: true))
        }
        if killFeed.count > 6 { killFeed.removeFirst() }
        payKnock(s, v)
        if s === player && s !== v { onSound?(.knock) }
        if v === player { onSound?(.knockedDown) }
        onNetEvent?(.knock(knocker: s.map { Int8(truncatingIfNeeded: $0.id) } ?? -1, victim: UInt8(v.id), weapon: weapon, headshot: headshot))
    }

    /// Back on their feet.
    private func revive(_ v: Soldier, by m: Soldier) {
        royale?.statsRevives += 1
        v.kit.downed = false
        v.kit.bleed = 0
        v.kit.reviveT = 0
        v.kit.reviver = -1
        v.kit.knockedBy = -1
        v.health = Royale.revivedHealth
        m.kit.reviving = -1
        if m === player || v === player { onSound?(.revived) }
        onNetEvent?(.revive(reviver: UInt8(m.id), victim: UInt8(v.id)))
    }

    private func stopReviving(_ m: Soldier) {
        if m.kit.reviving >= 0, let t = soldier(m.kit.reviving), t.kit.reviver == m.id {
            t.kit.reviveT = 0
            t.kit.reviver = -1
        }
        m.kit.reviving = -1
    }

    /// Bleeding, on the host: a revive under way holds it off; one let go of starts again from nothing.
    func updateDowned(_ r: RoyaleState, dt: Float) {
        guard role != .client else { return }
        for s in soldiers where s.alive && s.kit.downed {
            if s.kit.reviver >= 0 && r.time - s.kit.reviveTouched > 0.2 {
                s.kit.reviveT = 0
                s.kit.reviver = -1
            }
            if s.kit.reviver >= 0 { continue }
            s.kit.bleed -= dt * 100 / Royale.bleedTime
            if s.kit.bleed <= 0 {
                r.statsBledOut += 1
                kill(s, by: soldier(s.kit.knockedBy), weapon: "Bled out", headshot: false)
            }
        }
    }

    /// Damage that reaches a downed soldier comes off what they have left, and can finish them.
    func hurtDowned(_ v: Soldier, _ dmg: Float, by s: Soldier?, weapon: String, headshot: Bool, reward: Int? = nil) {
        if let s, isEnemy(v, s) { s.credit(damage: Swift.min(dmg, Swift.max(v.kit.bleed, 0)), headshot: headshot) }
        v.kit.bleed -= dmg
        if v.kit.bleed <= 0 { kill(v, by: s, weapon: weapon, headshot: headshot, reward: reward) }
    }

    /// Down: crawl, nothing else.
    func downedCommand(_ cmd: inout UserCmd) {
        cmd.fire = false
        cmd.firePressed = false
        cmd.reload = false
        cmd.selectSlot = nil
        cmd.grenade = false
        cmd.flash = false
        cmd.smoke = false
        cmd.heal = nil
        cmd.jump = false
        cmd.sprint = false
        cmd.use = false
        cmd.scopeToggle = false
        cmd.grapple = false
        cmd.drop = false
        cmd.melee = false
        cmd.crouch = true
        cmd.forward *= Royale.crawl
        cmd.strafe *= Royale.crawl
    }

    /// The downed squadmate a soldier would revive with Use: the nearest in reach, preferring one in front of them.
    func reviveTarget(_ s: Soldier) -> Soldier? {
        guard mode == .royale, s.alive, !s.kit.downed else { return nil }
        var best: Soldier?
        var bestScore = Float.greatestFiniteMagnitude
        let fwd = s.forward
        for t in soldiers where t !== s && t.alive && t.kit.downed && t.squad == s.squad {
            let d = t.pos - s.pos
            let flat = length(float2(d.x, d.z))
            guard flat < Royale.reviveReach, abs(d.y) < 1.3 else { continue }
            let facing = flat > 0.01 ? dot(float3(d.x, 0, d.z) / flat, float3(fwd.x, 0, fwd.z)) : 1
            let score = flat * (2 - facing)
            if score < bestScore {
                bestScore = score
                best = t
            }
        }
        return best
    }

    /// Holding Use over a downed squadmate: crouched beside them, still and not shooting, the revive counting up.
    /// Returns whether a revive is going on.
    func reviveStep(_ s: Soldier, cmd: inout UserCmd, dt: Float) -> Bool {
        guard cmd.use, let t = reviveTarget(s), t.kit.reviver < 0 || t.kit.reviver == s.id else {
            if s.kit.reviving >= 0 { stopReviving(s) }
            return false
        }
        if s.kit.reviving != t.id { stopReviving(s) }
        s.kit.reviving = t.id
        s.kit.using = nil
        cmd.forward = 0
        cmd.strafe = 0
        cmd.jump = false
        cmd.sprint = false
        cmd.crouch = true
        cmd.fire = false
        cmd.firePressed = false
        cmd.grenade = false
        cmd.flash = false
        cmd.smoke = false
        cmd.use = false
        t.kit.reviver = s.id
        t.kit.reviveTouched = royale?.time ?? 0
        t.kit.reviveT += dt
        if t.kit.reviveT >= Royale.reviveTime && role != .client { revive(t, by: s) }
        return true
    }
}
