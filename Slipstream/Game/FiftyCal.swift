import Foundation
import simd

/// The .50 cal (`WeaponKind.fifty`, `WeaponDef.fifty`): a heavy bolt-action anti-materiel rifle.
///
/// - Twelve rounds a gun, five in it and seven to load, and that is all it will ever have: no box of .50 is found on the
///   ground or sold, kills and waves hand none out, and a soldier who lives through a round keeps what is left. The
///   rounds go with the gun: dropped, swapped or left by the dead, whoever picks it up gets what was in it.
/// - Loaded a round at a time: the bolt lifted and drawn back, each round pressed in through the port, the bolt run home.
///   A pull of the trigger with a round in stops the loading and runs the bolt home to fire.
/// - One hit kills anyone on foot, anywhere on them, through any armour or shield (500 to the head). In a royale it
///   kills outright, with no knock first. Someone in the anti-mech suit takes `vsSuit`; a mech `vsMech`; the dead in a
///   zombies match take its plain damage (a brute stands one body shot at the first wave).
enum FiftyCal {
    /// Every round one gun has.
    static let rounds = WeaponDef.fifty.magazine + WeaponDef.fifty.reserve
    /// Its reload, seconds: the bolt opened, each round loaded, the bolt closed.
    static let open: Float = 0.75
    static let perRound: Float = 0.7
    static let close: Float = 0.55
    /// A hit on a mech: its own number, not small arms' share of a bullet's (`Mech.smallArms`). 35 hits take a
    /// standard mech's full 12,000: a gun's twelve rounds take about a third of one.
    static let vsMech: Float = 350
    /// A hit on someone in the anti-mech suit, before its shield takes any: a body shot leaves a full suit on 50, a
    /// headshot kills it.
    static let vsSuit: (body: Float, head: Float) = (150, 300)
    /// A royale's ground loot: every this many marksman rifles it puts down, one is a .50 instead (with no rounds of
    /// its own beside it). Clients put out the same loot from the same seed, so this draws nothing from it.
    static let lootEvery = 4

    /// The timeline of a reload, scaled for a veteran's quicker hands.
    static func timing(_ s: Soldier) -> (open: Float, round: Float, close: Float) {
        let k: Float = s.veteran ? Career.veteranReload : 1
        return (open * k, perRound * k, close * k)
    }

    /// The rounds a reload starting now will load: as many as the gun has room for, out of what it has left.
    static func toLoad(_ s: Soldier) -> Int {
        Swift.max(0, Swift.min(s.magazineSize - s.mag[s.slot], s.reserve[s.slot]))
    }

    /// The reload's whole length for `n` rounds.
    static func reloadTime(_ s: Soldier, rounds n: Int) -> Float {
        let t = timing(s)
        return t.open + Float(n) * t.round + t.close
    }

    /// A .50 lying in a royale keeps its rounds in its loot `count`: past `lootMark`, a hundred for each in it and one for
    /// each to load. A count below it (the loot put out at the start) is a gun as it comes.
    static let lootMark = 1000
    static func lootCount(mag: Int, reserve: Int) -> Int { lootMark + Swift.max(0, mag) * 100 + Swift.max(0, Swift.min(99, reserve)) }
    static func rounds(fromLoot count: Int) -> (mag: Int, reserve: Int) {
        guard count >= lootMark else { return (WeaponDef.fifty.magazine, WeaponDef.fifty.reserve) }
        return ((count - lootMark) / 100, (count - lootMark) % 100)
    }
}

extension Soldier {
    /// Rounds a .50 in a slot has left, loaded and to load.
    func roundsLeft(slot: Int) -> Int { mag[slot] + reserve[slot] }

    /// In a royale, the rounds the gun in a slot has to fire: in it and carried for it (the .50's, its own).
    func royaleRounds(slot: Int) -> Int {
        guard let k = gun(in: slot) else { return 0 }
        if k.ownRounds { return roundsLeft(slot: slot) }
        return mag[slot] + (k.isLauncher ? 0 : kit.ammo[AmmoType.of(k).rawValue])
    }

    /// The `count` of the loot the gun in a slot becomes when it goes down in a royale: a .50's rounds, packed; 1 for
    /// any other gun, which brings no rounds of its own.
    func gunLootCount(slot: Int) -> Int {
        gun(in: slot)?.ownRounds == true ? FiftyCal.lootCount(mag: mag[slot], reserve: reserve[slot]) : 1
    }
}

extension Game {
    /// A reload under way on the .50, each step instead of the magazine's (`weaponLogic`). Every time the time left
    /// passes the end of a round's turn a round goes in, on the host; the bolt is drawn back before the first and run
    /// home after the last. A fresh pull of the trigger with a round in ends the loading there: the bolt closes.
    func fiftyReloadStep(_ s: Soldier, cmd: UserCmd, dt: Float) {
        let t = FiftyCal.timing(s)
        if cmd.fire && !s.triggerHeld && s.mag[s.slot] > 0 && s.reloadT > t.close {
            s.reloadT = t.close
            return
        }
        let before = s.reloadT
        s.reloadT = Swift.max(0, s.reloadT - dt)
        guard role != .client else { return }
        // The turns end at close, close + round, close + 2 rounds... from the end; the k'th from the end is a round's
        // only while there are more than k still to load (the one above them all ends the bolt's opening).
        var k = 0
        while true {
            let end = t.close + Float(k) * t.round
            guard end < before else { break }
            if s.reloadT <= end && k < FiftyCal.toLoad(s) {
                s.mag[s.slot] += 1
                s.reserve[s.slot] -= 1
            }
            k += 1
        }
    }

    /// How a .50's hit lands on `v`, for `applyDamage`: the damage before any shield or armour, and whether nothing on
    /// foot lives through it.
    func fiftyHit(on v: Soldier, zone: Int, damage: Float) -> (damage: Float, kills: Bool) {
        if v.kit.suit { return (zone == 0 ? FiftyCal.vsSuit.head : FiftyCal.vsSuit.body, false) }
        return (damage, v.zombie == nil)
    }
}
