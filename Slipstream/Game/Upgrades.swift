import Foundation

/// Paying to make a gun better, in a charge match. The work is done on the gun, not the soldier: it goes with the
/// gun when it is dropped, to whoever picks it up, and is lost with it. Someone who lives through a round keeps
/// their guns and so what was done to them; someone who dies starts again with a plain one.
extension Game {
    /// How many times a gun can be upgraded.
    static let maxGunLevel = 5
    /// Each upgrade adds this much of the gun's own damage, and a tenth of its own magazine.
    static let upgradeDamage: Float = 0.05

    /// What the next upgrade costs: a quarter of the gun's price, and no less than $300, times the level it buys.
    /// So each costs more than the last: an AKM's are $650, $1350, $2000, $2700 and $3350.
    static func upgradePrice(of kind: WeaponKind, to level: Int) -> Int {
        let step = Swift.max(300, WeaponDef.def(kind).price / 4)
        return (step * level + 25) / 50 * 50
    }

    /// The rounds a magazine holds at a level.
    static func upgradedMagazine(_ size: Int, level: Int) -> Int {
        level > 0 ? size + Swift.max(1, size * level / 10) : size
    }

    /// How much harder a gun hits at a level.
    static func damageScale(level: Int) -> Float { 1 + upgradeDamage * Float(level) }

    /// The level of the gun a soldier is firing.
    func gunLevel(of s: Soldier, firing w: WeaponDef) -> Int {
        guard mode == .charge || mode == .royale, w.kind != .frag else { return 0 }
        if w.isHandgun { return s.hasSidearm && s.sidearm == w.kind ? s.gunLevel[1] : 0 }
        return s.primary == w.kind ? s.gunLevel[0] : 0
    }

    /// The gun an upgrade would go on: the one in hand.
    func upgradeTarget(_ s: Soldier) -> (slot: Int, kind: WeaponKind, price: Int)? {
        guard mode == .charge || mode == .royale else { return nil }
        let slot = s.slot
        guard slot == 0 ? s.hasPrimary : s.hasSidearm, s.gunLevel[slot] < Game.maxGunLevel else { return nil }
        let kind = slot == 0 ? s.primary! : s.sidearm
        return (slot, kind, Game.upgradePrice(of: kind, to: s.gunLevel[slot] + 1))
    }

    /// Buys the next upgrade for the gun in hand. The bigger magazine comes full.
    func upgradeGun(_ s: Soldier) -> Bool {
        guard let t = upgradeTarget(s), s.money >= t.price else { return false }
        s.money -= t.price
        s.gunLevel[t.slot] += 1
        s.mag[t.slot] = s.magazineSize(of: t.slot)
        s.reloadT = 0
        return true
    }
}
