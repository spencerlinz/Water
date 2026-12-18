import Foundation
import simd

// A bot in RAIJIN (`MechRaijin.swift`): it runs in on whoever it fights, through the void from a distance; up close and in
// front it cuts its whole combo; and once its core is charged it heals itself when it's hurt, or, if it has the beam and
// isn't, an enemy mech in its sights gets the beam. Badly hurt with nothing to heal it, it goes into the void to get away.

extension BotBrain {
    /// The fight, every tick it has someone in sight.
    func raijinFight(_ g: Game, _ m: Mech, foe t: Soldier, mech theirs: Mech?, d: Float, onTarget: Bool, cmd: inout UserCmd, mind: inout MechMind) {
        let st = m.raijin
        let flatD = length(float2(t.pos.x - m.pos.x, t.pos.z - m.pos.z))
        let off = abs(wrapAngle(atan2(-(t.pos.x - m.pos.x), -(t.pos.z - m.pos.z)) - m.yaw))
        let wide = theirs?.spec.radius ?? 0
        let busy = st.healT > 0 || st.laserT > 0 || st.voidT > 0
        let voidReady = st.voidT <= 0 && st.voidCool <= 0 && st.moveT <= 0 && !st.crouchHeld
        // Badly hurt, uncharged: into the void, and away.
        if !busy && voidReady && st.charge < 1 && m.health < m.maxHealth * 0.3 {
            cmd.crouch = true
            cmd.sprint = true
            cmd.forward = -1
            return
        }
        // Charged and badly hurt (or charged with no beam to fire, and hurt at all): heal.
        if st.charge >= 1 && !busy && (m.health < m.maxHealth * 0.45 || (!m.raijinLaser && m.health < m.maxHealth * 0.8)) {
            cmd.melee = true
            return
        }
        // The beam: charged, and a mech in its sights (or a few of them on foot near together).
        if st.charge >= 1 && !busy && m.raijinLaser && onTarget && d < 260 && (theirs != nil || g.raijinCrowd(m, near: t.pos) >= 3) {
            cmd.grenade = true
            return
        }
        // In front and in reach: the combo, pressed again and again to chain it (it lets go between presses).
        let reach = Mech.raijinMoves[0].reach + wide
        if !busy && flatD < reach * 0.9 && off < 0.6 && st.comboCool <= 0 {
            cmd.fire = !st.fireHeld
        }
        // Far: run in, through the void for the last of the way, unseen.
        if !busy && st.moveT <= 0 && flatD > 45 && flatD < 110 && off < 0.4 {
            cmd.sprint = true
            cmd.forward = 1
            cmd.crouch = voidReady
        }
    }
}

extension Game {
    /// How many enemies of a RAIJIN's on foot are within a few metres of a point.
    func raijinCrowd(_ m: Mech, near p: float3) -> Int {
        soldiers.filter { $0.alive && $0.mechID == nil && $0.squad != m.squad && length($0.pos - p) < 8 }.count
    }
}
