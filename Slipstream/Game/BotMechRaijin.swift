import Foundation
import simd

// A bot in RAIJIN (`MechRaijin.swift`): it runs in on whoever it fights, sliding in from a distance; up close and in
// front it cuts its whole combo; whoever is behind it gets the spin and the stab; and once its core is charged, an enemy
// mech in its sights gets the beam.

extension BotBrain {
    /// The fight, every tick it has someone in sight.
    func raijinFight(_ g: Game, _ m: Mech, foe t: Soldier, mech theirs: Mech?, d: Float, onTarget: Bool, cmd: inout UserCmd, mind: inout MechMind) {
        let st = m.raijin
        let flatD = length(float2(t.pos.x - m.pos.x, t.pos.z - m.pos.z))
        let off = abs(wrapAngle(atan2(-(t.pos.x - m.pos.x), -(t.pos.z - m.pos.z)) - m.yaw))
        let wide = theirs?.spec.radius ?? 0
        let busy = st.stabT > 0 || st.pinT > 0 || st.laserT > 0
        // The beam: charged, and a mech in its sights (or a few of them on foot near together).
        if st.charge >= 1 && !busy && onTarget && d < 260 && (theirs != nil || g.raijinCrowd(m, near: t.pos) >= 3) {
            cmd.grenade = true
            return
        }
        // Behind it, near: spin and stab.
        if !busy && st.moveT <= 0 && st.stabCool <= 0 && raijinBehind(g, m) {
            cmd.melee = true
            return
        }
        // In front and in reach: the combo, pressed again and again to chain it (it lets go between presses).
        let reach = Mech.raijinMoves[0].reach + wide
        if !busy && flatD < reach * 0.9 && off < 0.6 && st.comboCool <= 0 {
            cmd.fire = !st.fireHeld
        }
        // Far: run, and slide the last of the way in.
        if !busy && st.moveT <= 0 && flatD > 30 && flatD < 55 && st.slideCool <= 0 && off < 0.4 {
            cmd.sprint = true
            cmd.forward = 1
            cmd.crouch = st.slideT > 0 || (!st.crouchHeld && m.speed > Mech.raijinSlideMin)
        }
    }

    /// Whether an enemy is behind it, within the stab's reach.
    func raijinBehind(_ g: Game, _ m: Mech) -> Bool {
        let back = float2(sin(m.yaw), cos(m.yaw))
        func behind(_ q: float3, _ wide: Float) -> Bool {
            let d = float2(q.x - m.pos.x, q.z - m.pos.z), l = length(d)
            guard l < Mech.stabReach * 0.85 + wide, l > 0.5 else { return false }
            return dot(d / l, back) > cos(Mech.stabArc * 0.8)
        }
        for o in g.mechs where o !== m && o.landed && !o.wrecked && o.squad != m.squad && behind(o.pos, o.spec.radius) { return true }
        for v in g.soldiers where v.alive && v.mechID == nil && !v.kit.aboard && v.squad != m.squad && behind(v.pos, 0.8) { return true }
        return false
    }
}

extension Game {
    /// How many enemies of a RAIJIN's on foot are within a few metres of a point.
    func raijinCrowd(_ m: Mech, near p: float3) -> Int {
        soldiers.filter { $0.alive && $0.mechID == nil && $0.squad != m.squad && length($0.pos - p) < 8 }.count
    }
}
