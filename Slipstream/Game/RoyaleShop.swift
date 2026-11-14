import Foundation
import simd

// Money and buy stations, in a battle royale.
//
// Everyone starts with nothing. Knocking an enemy down pays, finishing one pays more, and wiping out a squad pays
// whoever did it and their squad. A buy station stands in the open at each named place on the map: stand at one
// and press Buy for the menu, then pay to upgrade the gun in hand, get a better shield plate, recharge the shield,
// or buy heals, grenades and rounds.

extension Royale {
    static let knockPay = 150
    static let killPay = 250
    static let wipePay = 500
    static let wipeMatePay = 200
    /// How close to a station's front you have to be to use it.
    static let stationReach: Float = 3.2
}

/// What a buy station sells. The raw values are what `Game.buy` and the network carry.
enum RoyaleShopItem: Int, CaseIterable {
    case upgradeGun = 31, betterPlate, rechargeShield, medpack, battery, frag, ammo

    static let platePrices = [0, 400, 900, 1600]
    static let rechargePrice = 300
    static let ammoPrice = 100
}

extension Game {
    // MARK: stations

    /// One station near the middle of each named place, on open ground (not indoors, on a roof or in water), facing
    /// the middle. Made from the map alone, so every Mac in a match puts them in the same places.
    func placeBuyStations(_ r: RoyaleState) {
        r.stations.removeAll()
        for poi in r.layout.pois {
            let c = float2(poi.center.x, poi.center.z)
            // Out from the centre in a spiral, a few metres a step.
            var found: (float3, Float)?
            for k in 0..<160 {
                let a = Float(k) * 2.39996, d = 6 + Float(k) * 2.2
                let q = c + float2(cos(a), sin(a)) * d
                guard let p = openGround(q) else { continue }
                let face = c - q
                found = (p, length(face) > 0.1 ? atan2(face.x, face.y) : 0)
                break
            }
            if let (p, yaw) = found, !r.stations.contains(where: { length($0.pos - p) < 60 }) {
                r.stations.append(BuyStation(pos: p, yaw: yaw))
            }
        }
    }

    /// The ground at a point if a station can stand there: dry, level, nothing over it or in the way.
    private func openGround(_ q: float2) -> float3? {
        let top = float3(q.x, 400, q.y)
        let y = world.groundHeight(at: top)
        let terrain = world.terrain?.height(q.x, q.y) ?? y
        // On the ground itself, not a roof or a bridge.
        guard abs(y - terrain) < 0.3, world.waterLevel(q.x, q.y) == nil else { return nil }
        let p = float3(q.x, y, q.y)
        // Level enough, and nothing standing in a box round it.
        for o in [float2(1.2, 0), float2(-1.2, 0), float2(0, 1.2), float2(0, -1.2)] {
            let h = world.groundHeight(at: float3(q.x + o.x, y + 1.5, q.y + o.y))
            if abs(h - y) > 0.35 { return nil }
        }
        guard !world.overlaps(AABB(min: p + float3(-1.4, 0.2, -1.4), max: p + float3(1.4, 2.4, 1.4))) else { return nil }
        // Open sky over it, so it isn't under a bridge or an awning.
        if world.raycast(origin: p + float3(0, 2.6, 0), dir: float3(0, 1, 0), maxT: 40) != nil { return nil }
        return p
    }

    /// The station a soldier is at, if any.
    func buyStation(near s: Soldier) -> BuyStation? {
        guard let r = royale else { return nil }
        return r.stations.first { length(float2($0.pos.x - s.pos.x, $0.pos.z - s.pos.z)) < Royale.stationReach && abs($0.pos.y - s.pos.y) < 2 }
    }

    func royaleCanBuy(_ s: Soldier) -> Bool {
        // From landing (the match is still in its dropship phase until the ship leaves) to the end.
        guard let r = royale, r.phase != .ended, s.alive, !s.kit.downed, !s.kit.aboard else { return false }
        return buyStation(near: s) != nil
    }

    // MARK: paying

    /// Pay for knocking an enemy down.
    func payKnock(_ by: Soldier?, _ v: Soldier) {
        guard let s = by, s !== v, isEnemy(s, v) else { return }
        pay(s, Royale.knockPay, .knock)
    }

    /// A squad has just been wiped out by `by`: they and their squad are paid.
    func payWipe(_ by: Soldier?, squad: Int) {
        guard let s = by, s.squad != squad else { return }
        pay(s, Royale.wipePay, .squadWipe)
        for m in soldiers where m !== s && m.squad == s.squad && m.alive { pay(m, Royale.wipeMatePay, .squadWipe) }
    }

    // MARK: buying

    /// What's on sale to a soldier: name, price, a note, and whether they can have it now.
    func royaleShop(for s: Soldier) -> [(item: RoyaleShopItem, name: String, price: Int, note: String, available: Bool)] {
        var rows: [(item: RoyaleShopItem, name: String, price: Int, note: String, available: Bool)] = []
        if let t = upgradeTarget(s) {
            rows.append((.upgradeGun, "UPGRADE \(WeaponDef.def(t.kind).name.uppercased()) TO LEVEL \(s.gunLevel[t.slot] + 1)", t.price,
                         "+5% damage and a bigger magazine. The gun in hand.", true))
        } else {
            let maxed = (s.slot == 0 ? s.hasPrimary : s.hasSidearm) && s.gunLevel[s.slot] >= Game.maxGunLevel
            rows.append((.upgradeGun, "UPGRADE GUN IN HAND", 0, maxed ? "Fully upgraded." : "Take a gun in hand to upgrade it.", false))
        }
        let next = Swift.min(s.kit.plate + 1, 3)
        rows.append((.betterPlate, s.kit.plate >= 3 ? "SHIELD PLATE III" : "SHIELD PLATE \(["I", "II", "III"][next - 1])",
                     s.kit.plate >= 3 ? 0 : RoyaleShopItem.platePrices[next], s.kit.plate >= 3 ? "You have the best plate." : "Comes full: \(next * 25) shield.",
                     s.kit.plate < 3))
        rows.append((.rechargeShield, "RECHARGE SHIELD", RoyaleShopItem.rechargePrice, s.kit.plate == 0 ? "No plate to charge." : "Fills your plate.",
                     s.kit.plate > 0 && s.kit.shield < s.kit.maxShield))
        rows.append((.medpack, "MED PACK", 300, "Full health. Carry 2.", s.kit.consumables[Consumable.medpack.rawValue] < Consumable.medpack.carryMax))
        rows.append((.battery, "SHIELD BATTERY", 350, "Full shield. Carry 2.", s.kit.consumables[Consumable.battery.rawValue] < Consumable.battery.carryMax))
        rows.append((.frag, "FRAG GRENADE", 200, "Carry 3.", s.grenades < 3))
        let gun: WeaponKind? = s.slot == 0 ? s.primary : (s.hasSidearm ? s.sidearm : nil)
        if let g = gun {
            let a = AmmoType.of(g)
            rows.append((.ammo, "\(a.loot.name.uppercased())", RoyaleShopItem.ammoPrice, "A box of rounds for the gun in hand.", s.kit.ammo[a.rawValue] < a.carryMax))
        } else {
            rows.append((.ammo, "AMMO", RoyaleShopItem.ammoPrice, "Take a gun in hand to buy its rounds.", false))
        }
        return rows
    }

    /// Buys from a station, on the host. False if they can't have it or can't afford it.
    func royaleBuy(_ code: Int, _ s: Soldier) -> Bool {
        guard royaleCanBuy(s), let item = RoyaleShopItem(rawValue: code),
              let row = royaleShop(for: s).first(where: { $0.item == item }), row.available, s.money >= row.price else { return false }
        switch item {
        case .upgradeGun:
            guard upgradeGun(s) else { return false }
            return true
        case .betterPlate:
            s.kit.plate += 1
            s.kit.shield = s.kit.maxShield
        case .rechargeShield:
            s.kit.shield = s.kit.maxShield
        case .medpack:
            s.kit.consumables[Consumable.medpack.rawValue] += 1
        case .battery:
            s.kit.consumables[Consumable.battery.rawValue] += 1
        case .frag:
            s.grenades += 1
        case .ammo:
            guard let g = s.slot == 0 ? s.primary : (s.hasSidearm ? s.sidearm : nil) else { return false }
            let a = AmmoType.of(g)
            s.kit.ammo[a.rawValue] = Swift.min(a.carryMax, s.kit.ammo[a.rawValue] + a.perBox)
        }
        s.money -= row.price
        return true
    }
}

/// A buy station: a kiosk standing on open ground.
struct BuyStation {
    var pos: float3
    var yaw: Float
}
