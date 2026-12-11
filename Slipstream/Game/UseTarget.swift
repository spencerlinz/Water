import Foundation
import simd

/// What Use would do where a soldier stands, without doing it. On a controller Use and Reload share one button, Apex's
/// way (`GameView.padPressed`): with something in front of them to use, a press uses it (and held, keeps using it: a
/// revive, a defuse), else it reloads. The prompts on the HUD go by the same tests, so the button does what they say.
extension Game {
    func hasUseTarget(_ s: Soldier) -> Bool {
        // On a mech's hull to take it, or fighting off someone who is (`Commandeer.swift`).
        if mashes(s) { return true }
        // (Piloting a mech, Reload's tap and hold are the mech's: by a buy station the tap opens its shop, `inputPressed`.)
        guard s.alive, !s.kit.downed, !s.kit.aboard, s.mechID == nil else { return false }
        if ziplineInReach(s) || towerUnderfoot(s) != nil { return true }
        if mode == .royale {
            return royaleUseTarget(s) != nil || reviveTarget(s) != nil || mechToBoard(s) != nil || suitToEnter(s) != nil || royaleCanBuy(s)
        }
        if s.team == .defenders && bombPlanted && phase == .planted && length(s.pos - bombPos) < 1.8 { return true }
        if s.team == .attackers && s.chargeInHand && phase == .live && map.isInSite(s.pos) != nil { return true }
        return lookingAtWeapon(s) != nil
    }

    /// A gun on the ground in reach that they're looking toward (or standing right on): what Use picks up, the prompt
    /// for it, and on a controller what makes the shared button pick up rather than reload.
    func lookingAtWeapon(_ s: Soldier) -> WorldWeapon? {
        guard let w = weaponInReach(of: s) else { return nil }
        let to = w.pos - s.pos
        let d = length(float2(to.x, to.z))
        if d < 0.6 { return w }
        let flat = float3(-sin(s.yaw), 0, -cos(s.yaw))
        return dot(float3(to.x, 0, to.z) / d, flat) > 0.35 ? w : nil
    }

    /// A zipline close enough to grab with Use (`Movement.grabZipline`).
    func ziplineInReach(_ s: Soldier) -> Bool {
        guard s.motion.zipCooldown <= 0, s.motion.state != .zipline else { return false }
        let hands = s.pos + float3(0, Zipline.hang, 0)
        for z in world.ziplines where world.ziplineUp(z) {
            let ab = z.b - z.a
            let len = length(ab)
            guard len > 2 else { continue }
            let along = simd_clamp(dot(hands - z.a, ab / len), 0, len)
            guard along > 0.6, along < len - 0.6 else { continue }
            if length(z.a + ab / len * along - hands) <= Move.zipUseGrab { return true }
        }
        return false
    }
}
