import Foundation
import simd

// A bot in GABRIEL, the cleric (`MechCleric.swift`): it keeps with its squad, its shield up toward whoever is hurting it
// (or toward an enemy mech it faces), throws its spear through enemy mechs and calls it back through them again once it
// has gone well past, jabs whoever comes close in front, and puts the bubble up when enemies come into it or squadmates
// in it are hurt.

extension BotBrain {
    /// Where the cleric should be with no fight on: by the squadmate most in need of it (a hurt mech, or someone hurt on
    /// foot), else the nearest of the squad, within 300 m.
    func clericMate(_ g: Game, _ m: Mech) -> float3? {
        var best: (at: float3, score: Float)?
        for v in g.soldiers where v !== me && v.alive && v.squad == me.squad {
            let at = g.mech(piloting: v)?.pos ?? v.pos
            let d = length(at - m.pos)
            guard d < 300 else { continue }
            let need: Float = g.mech(piloting: v).map { 1 - $0.health / Swift.max($0.maxHealth, 1) } ?? (1 - v.health / 100)
            let score = d - need * 200
            if best == nil || score < best!.score { best = (at, score) }
        }
        return best?.at
    }

    /// The fight: the shield toward them when they're hurting it (or are a mech), the spear thrown at them from range,
    /// the jab when they're close in front.
    func clericFight(_ g: Game, _ m: Mech, foe t: Soldier, mech theirs: Mech?, d: Float, onTarget: Bool, cmd: inout UserCmd, mind: inout MechMind) {
        let flatD = length(float2(t.pos.x - m.pos.x, t.pos.z - m.pos.z))
        let inFront = abs(wrapAngle(atan2(-(t.pos.x - m.pos.x), -(t.pos.z - m.pos.z)) - m.yaw)) < Mech.jabArc * 0.6
        let jabNow = flatD < Mech.jabReach * 0.85 && inFront && m.spear.phase == .hand
        if jabNow && m.jabT <= 0 && m.jabCool <= 0 && m.throwT <= 0 && mind.swordT <= 0 {
            cmd.drop = true
            mind.swordT = 0.3
        }
        // And on through the rest of its combo, while they're still there.
        if jabNow && m.jabT > 0.1 && m.jabStep + 1 < m.comboMoves && !m.jabNext { cmd.drop = true }
        // The throw: a press, from range, when the spear is in hand and ready; into a mech always, someone on foot now
        // and then.
        let ready = m.spear.phase == .hand && m.spearCool <= 0 && m.throwT <= 0 && m.jabT <= 0 && m.catchT >= Mech.catchTime
        if ready && onTarget && d > 26 && d < Mech.spearRange * 0.85 && !jabNow && (theirs != nil || mind.rocketT <= 0) {
            if theirs == nil { mind.rocketT = randf(4, 8) }
            cmd.fire = !m.fireHeld
            mind.throwDist = d
        }
        // The shield up while being hurt, or facing a mech; not while it throws or jabs.
        cmd.katanaGuard = m.throwT <= 0 && m.jabT <= 0 && !jabNow && (royaleMind.hurt > 1 || theirs != nil)
    }

    /// The spear out: called back once it has gone well past whoever it was thrown at (so it goes through them again on
    /// the way back), or a moment after it sticks.
    func clericSpearBack(_ m: Mech, foe: Soldier?, cmd: inout UserCmd, mind: inout MechMind, dt: Float) {
        switch m.spear.phase {
        case .stuck:
            mind.spearStuckT += dt
            if mind.spearStuckT > 0.3 { cmd.fire = !m.fireHeld }
        case .out:
            mind.spearStuckT = 0
            if m.spear.flown > Swift.max(mind.throwDist, 20) + 30 { cmd.fire = !m.fireHeld }
        default:
            mind.spearStuckT = 0
        }
    }

    /// Whether to put the bubble up now: bought and ready, and an enemy is in it, or a squadmate in it is hurt, or it is
    /// itself badly hurt in a fight.
    func clericWantsBubble(_ g: Game, _ m: Mech, foe: Soldier?) -> Bool {
        guard m.has(.bubble), m.bubbleT <= 0, m.bubbleCool <= 0 else { return false }
        let r = Mech.bubbleRadius * 0.85
        for v in g.soldiers where v.alive && v !== me && length(v.pos - m.pos) < r {
            let theirMech = g.mech(piloting: v)
            if v.squad != me.squad && !v.kit.downed { return true }
            if v.squad == me.squad {
                if let tm = theirMech, tm.health < tm.maxHealth * 0.75 { return true }
                if theirMech == nil && v.health < 70 { return true }
            }
        }
        for o in g.mechs where o !== m && o.squad != m.squad && o.landed && !o.wrecked && length(o.pos - m.pos) < r + o.spec.radius { return true }
        return foe != nil && m.health < m.maxHealth * 0.5
    }
}
