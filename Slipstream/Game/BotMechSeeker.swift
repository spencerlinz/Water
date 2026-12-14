import Foundation
import simd

// A bot in THE SEEKER (`MechSeeker.swift`): it walks in slowly on whoever it fights, tears a lump out of whatever is near
// and throws it at them from range, punches (or swings the lump) at whoever comes close in front, shoves whatever is right
// in front of it, and puts its vines out when enemies come within their reach.

extension BotBrain {
    /// The fight, every tick it has someone in sight.
    func seekerFight(_ g: Game, _ m: Mech, foe t: Soldier, mech theirs: Mech?, d: Float, onTarget: Bool, cmd: inout UserCmd, mind: inout MechMind) {
        let st = m.seeker
        let busy = st.punchT > 0 || st.tearT > 0 || st.throwT > 0 || st.swingT > 0 || st.shoveT > 0
        let flatD = length(float2(t.pos.x - m.pos.x, t.pos.z - m.pos.z))
        let inFront = abs(wrapAngle(atan2(-(t.pos.x - m.pos.x), -(t.pos.z - m.pos.z)) - m.yaw)) < Mech.punchArc * 0.7
        let reach: Float = (st.rock != 0 ? Mech.rockSwingReach : Mech.punchReach) + (theirs?.spec.radius ?? 0)
        let close = flatD < reach * 0.85 && inFront
        // Up close: the fist, or the lump it holds swung, and the shove into a mech in front of it now and then.
        if close && !busy && st.punchCool <= 0 && m.has(.sword) && mind.swordT <= 0 {
            if theirs != nil && st.shoveCool <= 0 && flatD < Mech.shoveReach + (theirs?.spec.radius ?? 0) && Int.random(in: 0..<3, using: &simRandom) == 0 {
                cmd.scopeToggle = true
            } else {
                cmd.drop = true
            }
            mind.swordT = 0.3
        }
        // Debris in reach: picked up, then thrown at them from range. None: a wall in front of it punched for some.
        if !close && !busy && !st.fireHeld && m.has(.cannon) {
            if st.rock == 0 { cmd.fire = g.debrisInReach(m) }
            else if onTarget && d > 18 && d < 190 { cmd.fire = true }
        }
        if st.rock == 0 && !busy && st.punchCool <= 0 && m.has(.sword) && mind.swordT <= 0 && !g.debrisInReach(m) {
            let fwd = g.aimFlat(m), at = m.pos + float3(0, 2 * Mech.size, 0)
            if g.structureAlong(at, at + fwd * Mech.punchReach * 0.8, within: 0.5) != nil {
                cmd.drop = true
                mind.swordT = 0.3
            }
        }
        // The vines: when enough of them are within reach, or a mech is.
        if seekerWantsGrasp(g, m) { cmd.grenade = true }
    }

    /// Whether to put the vines out now: bought and ready, and an enemy mech or two enemies on foot (or one, if it is
    /// hurt) within their reach.
    func seekerWantsGrasp(_ g: Game, _ m: Mech) -> Bool {
        guard m.has(.grasp), m.seeker.graspT <= 0, m.seeker.graspCool <= 0 else { return false }
        let r = m.graspReach * 0.85
        var onFoot = 0
        for v in g.soldiers where v.alive && v !== me && v.squad != me.squad && !v.kit.downed && v.mechID == nil
            && length(v.pos - m.pos) < r { onFoot += 1 }
        for o in g.mechs where o !== m && o.squad != m.squad && o.landed && !o.wrecked && length(o.pos - m.pos) < r + o.spec.radius { return true }
        return onFoot >= 2 || (onFoot == 1 && m.health < m.maxHealth * 0.7)
    }

    /// Where to go for something to throw, with nothing in its claw: the nearest debris lying within 60 m; else in on
    /// them, to punch.
    func seekerAmmoGoal(_ g: Game, _ m: Mech, foe: Soldier) -> float3? {
        guard m.seeker.rock == 0, m.seeker.tearT <= 0, !g.debrisInReach(m) else { return nil }
        let near = g.collapse.lumps.filter { g.time - $0.born < Mech.lumpLife && length($0.at - m.pos) < 60 }
            .min { length($0.at - m.pos) < length($1.at - m.pos) }
        // Or the nearest heap of rubble where a building came down.
        let heap = g.world.damage.current.fallen.values.filter { !$0.field.isEmpty }
            .map { ($0.field.bounds.min + $0.field.bounds.max) * 0.5 }
            .filter { length(float2($0.x - m.pos.x, $0.z - m.pos.z)) < 60 }
            .min { length($0 - m.pos) < length($1 - m.pos) }
        return near?.at ?? heap ?? foe.pos
    }
}
