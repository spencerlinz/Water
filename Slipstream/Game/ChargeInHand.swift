import Foundation
import simd

/// Charge mode's charge, Apex-style: it rides in the inventory until it's wanted, is taken in hand from there (the
/// inventory's own button, or its key), and the trigger held, standing still in a site, plants it. In hand it puts the
/// guns away, as the knife does; planted, the gun comes back out. Swap (Y) goes back to the gun, and Drop puts the charge
/// down for a teammate.
extension Soldier {
    /// The charge is what is in their hands.
    var chargeInHand: Bool { holdingCharge && hasBomb && grenadeInHand == 0 && throwT <= 0 && !kit.suit }
}

extension Game {
    /// Taking the charge in hand.
    static let chargeDrawTime: Float = 0.45
    /// How long whoever put the charge down is kept from walking straight back over it.
    static let chargeDropGrace: Float = 2

    /// Puts the charge in hand down in front of them, for a teammate (or themselves, a moment later) to pick up.
    @discardableResult
    func dropCharge(_ s: Soldier) -> Bool {
        guard s.alive, s.hasBomb, !bombPlanted else { return false }
        let at = tossTarget(s)
        s.hasBomb = false
        s.holdingCharge = false
        s.drawT = s.knifeInHand ? Knife.drawTime : s.weapon.drawTime
        bombDropped = true
        bombPos = float3(at.x, world.groundHeight(at: at + float3(0, 0.5, 0)), at.z)
        bombDroppedBy = s.id
        bombDroppedAt = time
        return true
    }
}
