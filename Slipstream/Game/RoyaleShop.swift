import Foundation
import simd

// Money and buy stations, in a battle royale.
//
// Everyone starts with $1,000. Knocking an enemy down pays, finishing one pays more, and wiping out a squad pays
// whoever did it and their squad. A buy station stands in the open at each named place on the map: stand at one
// and press Buy for the menu, then pay the gunsmith to work on a gun (`Upgrades.swift`), get a better shield plate,
// recharge the shield, or buy heals, grenades and rounds.

extension Royale {
    /// What everyone has as a match starts, in either battle royale.
    static let startMoney = 1000
    static let knockPay = 150
    static let killPay = 350
    static let wipePay = 500
    static let wipeMatePay = 200
    /// How close to a station's front you have to be to use it, and how close a mech's feet, for its pilot.
    static let stationReach: Float = 3.2
    static let mechStationReach: Float = 16
}

/// What a buy station sells. The raw values are what `Game.buy` and the network carry.
enum RoyaleShopItem: Int, CaseIterable {
    case betterPlate = 32, rechargeShield, medpack, battery, frag, ammo
    /// A mech, dropped in front of the station (`Mech.swift`), on a map that has them.
    case mech
    /// What fights one: a rocket launcher (loaded, with two rockets more), two rockets, a grenade launcher.
    case rocketLauncher, rockets, grenadeLauncher
    /// A squadmate who is out, bought back (`RoyaleBuyBack.swift`). Each has a code of its own: `Royale.buyBackCode`
    /// and their place in the squad.
    case buyBack
    /// What a mech of their own is bought, a feature at a time (`Mech.Features`).
    case mechArmor, mechCannon, mechRockets, mechBoost, mechSword

    /// The mech feature this item is, if it is one, and the kind of mech it is for.
    var mechFeature: Mech.Features? {
        switch self {
        case .mechArmor, .anvilArmor: return .armor
        case .mechCannon, .anvilPlasma: return .cannon
        case .mechRockets, .anvilRockets: return .rockets
        case .mechBoost, .anvilBoost: return .boost
        case .mechSword, .anvilPunch: return .sword
        default: return nil
        }
    }
    var mechKind: Mech.Kind? {
        switch self {
        case .mech, .mechArmor, .mechCannon, .mechRockets, .mechBoost, .mechSword: return .standard
        case .anvil, .anvilArmor, .anvilPlasma, .anvilRockets, .anvilBoost, .anvilPunch: return .anvil
        case .sylvara: return .sylvara
        default: return nil
        }
    }

    static func item(for f: Mech.Features, kind: Mech.Kind = .standard) -> RoyaleShopItem {
        if kind == .anvil {
            return [Mech.Features.armor: RoyaleShopItem.anvilArmor, .cannon: .anvilPlasma, .rockets: .anvilRockets, .boost: .anvilBoost, .sword: .anvilPunch][f]!
        }
        return [Mech.Features.armor: RoyaleShopItem.mechArmor, .cannon: .mechCannon, .rockets: .mechRockets, .boost: .mechBoost, .sword: .mechSword][f]!
    }
    /// The anti-mech suit (`Suit.swift`). Numbered apart from the rest, clear of what else may be added after them.
    case antiMechSuit = 50
    /// The FAL's 6x sniper scope (`Sight.sniper`), put on the FAL they carry. Offered only to someone carrying one.
    case falScope = 51
    /// The anti-mech suit's battery charged full (`Suit.swift`). Offered to someone wearing one.
    case suitCharge = 52
    /// The ANVIL (`MechAnvil.swift`), dropped in front of the station as a mech is, and what it is bought a feature at a
    /// time: its armour, the plasma cannons in its fists, the rocket boxes on its shoulders, its thrusters and its punch.
    case anvil = 60, anvilArmor, anvilPlasma, anvilRockets, anvilBoost, anvilPunch
    /// SYLVARA (`MechSylvara.swift`): bought whole, with nothing to add to it after.
    case sylvara = 70

    static let platePrices = [0, 400, 900, 1600]
    static let rechargePrice = 300
    static let ammoPrice = 100
}

extension Game {
    // MARK: stations

    /// One station near the middle of each named place, on open ground (not indoors, on a roof or in water), facing
    /// the middle. Made from the map alone, so every Mac in a match puts them in the same places.
    func placeBuyStations(_ r: RoyaleState) {
        // Placed once on this map, they stand there for every match after (they'd be in the way of placing them again).
        if let placed = world.buyStations {
            r.stations = placed
            return
        }
        defer {
            world.buyStations = r.stations
            for st in r.stations { world.addShotProp(BuyStation.shape(at: st)) }
        }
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
        // More between the places, on a map that asks for them: one on open ground every so far, where none is near.
        let spacing = royaleRules.stationSpacing
        guard spacing > 0 else { return }
        let L = r.layout.playable
        var z = L.min.z + spacing * 0.5
        while z < L.max.z {
            var x = L.min.x + spacing * 0.5
            while x < L.max.x {
                let c = float2(x, z)
                defer { x += spacing }
                guard !r.stations.contains(where: { length(float2($0.pos.x, $0.pos.z) - c) < spacing * 0.6 }) else { continue }
                for k in 0..<50 {
                    let a = Float(k) * 2.39996, d = Float(k) * 3.5
                    let q = c + float2(cos(a), sin(a)) * d
                    guard let p = openGround(q) else { continue }
                    // Facing the way with the most room in front, of the four.
                    let yaws: [Float] = [0, .pi / 2, .pi, -.pi / 2]
                    let yaw = yaws.max { a, b in
                        let fa = float3(sin(a), 0, cos(a)), fb = float3(sin(b), 0, cos(b))
                        let ra = world.raycast(origin: p + float3(0, 1.2, 0), dir: fa, maxT: 20)?.t ?? 20
                        let rb = world.raycast(origin: p + float3(0, 1.2, 0), dir: fb, maxT: 20)?.t ?? 20
                        return ra < rb
                    } ?? 0
                    r.stations.append(BuyStation(pos: p, yaw: yaw))
                    break
                }
            }
            z += spacing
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

    /// The station a soldier is at, if any: on foot, at its front; piloting a mech, with the mech standing over it.
    func buyStation(near s: Soldier) -> BuyStation? {
        guard let r = royale else { return nil }
        if let m = mech(piloting: s) {
            return r.stations.first { length(float2($0.pos.x - m.pos.x, $0.pos.z - m.pos.z)) < Royale.mechStationReach && abs($0.pos.y - m.pos.y) < 4 }
        }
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
    /// Solo, every kill is a whole squad, and the kill pays for it already.
    func payWipe(_ by: Soldier?, squad: Int) {
        guard let s = by, s.squad != squad, royale?.solo != true else { return }
        pay(s, Royale.wipePay, .squadWipe)
        for m in soldiers where m !== s && m.squad == s.squad && m.alive { pay(m, Royale.wipeMatePay, .squadWipe) }
    }

    // MARK: buying

    /// What's on sale to a soldier: name, price, a note, and whether they can have it now. Squadmates to buy back come
    /// first.
    func royaleShop(for s: Soldier) -> [RoyaleShopRow] {
        var rows: [RoyaleShopRow] = []
        func add(_ item: RoyaleShopItem, _ name: String, _ price: Int, _ note: String, _ available: Bool, code: Int? = nil) {
            rows.append(RoyaleShopRow(item: item, name: name, price: price, note: note, available: available, code: code ?? item.rawValue))
        }
        let open = buyBackOpen
        for (mate, code) in buyBackChoices(for: s) {
            let tag = holdsTag(s, of: mate)
            add(.buyBack, "BUY BACK \(mate.name.uppercased())", Royale.buyBackPrice,
                !open ? "Too late: the ring is nearly closed." : !tag ? "Bring their dog tag: it's where they fell."
                    : "Drops in from the sky over this station, with a pistol.", open && tag, code: code)
        }
        let next = Swift.min(s.kit.plate + 1, 3)
        add(.betterPlate, s.kit.plate >= 3 ? "SHIELD PLATE III" : "SHIELD PLATE \(["I", "II", "III"][next - 1])",
            s.kit.plate >= 3 ? 0 : RoyaleShopItem.platePrices[next], s.kit.plate >= 3 ? "You have the best plate." : "Comes full: \(next * 25) shield.",
            s.kit.plate < 3)
        add(.rechargeShield, "RECHARGE SHIELD", RoyaleShopItem.rechargePrice, s.kit.plate == 0 ? "No plate to charge." : "Fills your plate.",
            s.kit.plate > 0 && s.kit.shield < s.kit.maxShield)
        add(.medpack, "MED PACK", 300, "Full health. Carry 2.", s.kit.consumables[Consumable.medpack.rawValue] < Consumable.medpack.carryMax)
        add(.battery, "SHIELD BATTERY", 350, "Full shield. Carry 2.", s.kit.consumables[Consumable.battery.rawValue] < Consumable.battery.carryMax)
        add(.frag, "FRAG GRENADE", 200, "Carry \(Royale.fragCarry).", s.grenades < Royale.fragCarry)
        // Carrying a FAL: its scope.
        if !s.kit.suit, s.primary == .fal {
            let fitted = s.mods[0].sight == .sniper
            add(.falScope, "FAL SNIPER SCOPE", Sight.sniper.price(on: .fal),
                fitted ? "Your FAL has it." : "6x on a side mount, for your FAL. Goes where the gun goes.", !fitted)
        }
        // In the suit its own guns are all there is: no gun in hand to buy for.
        let gun: WeaponKind? = s.kit.suit ? nil : s.ammoGun
        if royaleRules.mechs {
            // A mech of their own standing: its features, those not bought yet first (only its own kind's).
            if let m = ownMech(s) ?? mech(piloting: s), m.owner == s.id {
                for f in m.spec.shop where !m.features.contains(f.feature) {
                    add(RoyaleShopItem.item(for: f.feature, kind: m.kind), f.name, f.price, f.note, m.landed)
                }
            }
            add(.antiMechSuit, "ANTI-MECH SUIT", Suit.price,
                s.kit.suit ? "You're wearing it." : "1.5x speed, 3x jump, double jump, grapple. Uzi, rocket pistol and a laser katana (Q). Runs on a battery.",
                canBuySuit(s))
            if s.kit.suit {
                let left = Int((s.suitGuns.battery * 100).rounded())
                add(.suitCharge, "SUIT RECHARGE", Suit.chargePrice,
                    canChargeSuit(s) ? "Its battery full again (\(left)% now). Sprinting, jumping and both guns run it down." : "Its battery is full.",
                    canChargeSuit(s))
            }
            let mine = ownMech(s) != nil || s.mechID != nil
            // Every kind while they have none; while theirs stands, only its own kind.
            let owned = ownMech(s)?.kind
            if owned == nil || owned == .standard {
                add(.mech, "MECH", Mech.price, mine ? "Yours is still standing." : "Walks, runs and crushes, its rotary cannon fitted; half armor. The rest after.", canBuyMech(s))
            }
            if owned == nil || owned == .anvil {
                add(.anvil, Mech.Spec.anvil.name, Mech.Spec.anvil.price,
                    mine ? "Yours is still standing." : "Heavy and slow, its plasma fists fitted: armor to spare. Half armor; rockets and the rest after.", canBuyMech(s))
            }
            if owned == nil || owned == .sylvara {
                add(.sylvara, Mech.Spec.sylvara.name, Mech.Spec.sylvara.price,
                    mine ? "Yours is still standing." : "Flies, then drops. A sniper that charges 2 s behind a laser: a 5-yard blast. Fragile; bought whole, no upgrades.",
                    canBuyMech(s))
            }
            let rockets = s.kit.ammo[AmmoType.rocket.rawValue]
            add(.rocketLauncher, "ROCKET LAUNCHER", WeaponDef.rocketLauncher.price,
                s.launcher == .rocketLauncher ? "You have one." : "Locks onto a mech, sights up. Comes with 3 rockets. Carried as well as your guns.",
                s.launcher != .rocketLauncher && !s.kit.suit)
            add(.rockets, "ROCKETS x2", 500, "Carry \(AmmoType.rocket.carryMax).", rockets < AmmoType.rocket.carryMax)
            add(.grenadeLauncher, "GRENADE LAUNCHER", WeaponDef.grenadeLauncher.price,
                s.launcher == .grenadeLauncher ? "You have one." : "Fires the frags you carry. Carried as well as your guns.",
                s.launcher != .grenadeLauncher && !s.kit.suit)
        }
        if let g = gun {
            let a = AmmoType.of(g)
            add(.ammo, "\(a.loot.name.uppercased())", RoyaleShopItem.ammoPrice, "A box of rounds for the gun in hand.", s.kit.ammo[a.rawValue] < a.carryMax)
        } else {
            add(.ammo, "AMMO", RoyaleShopItem.ammoPrice, s.kit.suit ? "The suit's guns load themselves." : "Take a gun in hand to buy its rounds.", false)
        }
        return rows
    }

    /// Buys from a station, on the host. False if they can't have it or can't afford it.
    func royaleBuy(_ code: Int, _ s: Soldier) -> Bool {
        guard royaleCanBuy(s), let row = royaleShop(for: s).first(where: { $0.code == code }), row.available, s.money >= row.price else { return false }
        switch row.item {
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
        case .mech, .anvil, .sylvara:
            guard callMech(for: s, kind: row.item.mechKind ?? .standard) != nil else { return false }
        case .antiMechSuit:
            wearSuit(s)
        case .suitCharge:
            s.suitGuns.battery = 1
        case .rocketLauncher, .grenadeLauncher:
            let kind: WeaponKind = row.item == .rocketLauncher ? .rocketLauncher : .grenadeLauncher
            // It goes in the launcher's own slot: the one it takes the place of, if any, goes down at their feet (a rocket
            // loaded back with the rest).
            if let old = s.launcher, let r = royale {
                if old == .rocketLauncher {
                    s.kit.ammo[AmmoType.rocket.rawValue] = Swift.min(AmmoType.rocket.carryMax, s.kit.ammo[AmmoType.rocket.rawValue] + s.mag[2])
                }
                r.addLoot(LootItem(type: .gun, gun: old, pos: s.pos + float3(0.4, 0.05, 0)))
            }
            s.equip(kind, mag: kind == .rocketLauncher ? 1 : 0, reserve: 0)
            if kind == .rocketLauncher {
                s.kit.ammo[AmmoType.rocket.rawValue] = Swift.min(AmmoType.rocket.carryMax, s.kit.ammo[AmmoType.rocket.rawValue] + 2)
            }
        case .rockets:
            s.kit.ammo[AmmoType.rocket.rawValue] = Swift.min(AmmoType.rocket.carryMax, s.kit.ammo[AmmoType.rocket.rawValue] + 2)
        case .falScope:
            guard s.primary == .fal, s.mods[0].sight != .sniper else { return false }
            var m = s.mods[0]
            m.sight = .sniper
            fitMods(s, slot: 0, m)
        case .mechArmor, .mechCannon, .mechRockets, .mechBoost, .mechSword, .anvilArmor, .anvilPlasma, .anvilRockets, .anvilBoost, .anvilPunch:
            guard let f = row.item.mechFeature, let m = ownMech(s), m.kind == row.item.mechKind, !m.features.contains(f) else { return false }
            m.features.insert(f)
            // The other half of its armour goes on whole.
            if f == .armor { m.health += m.spec.maxHealth - m.spec.baseHealth }
        case .buyBack:
            let members = squadMembers(s.squad)
            let i = code - Royale.buyBackCode
            guard i >= 0, i < members.count, let st = buyStation(near: s) else { return false }
            buyBack(members[i], over: st, by: s)
        case .ammo:
            guard let g = s.ammoGun else { return false }
            let a = AmmoType.of(g)
            s.kit.ammo[a.rawValue] = Swift.min(a.carryMax, s.kit.ammo[a.rawValue] + a.perBox)
        }
        s.money -= row.price
        royale?.statsBought[row.item, default: 0] += 1
        return true
    }
}

/// A line in a station's menu: what it is, the code that buys it (its raw value, or for buying back a squadmate, their
/// own), the price, a note, and whether it can be had now.
struct RoyaleShopRow {
    var item: RoyaleShopItem
    var name: String
    var price: Int
    var note: String
    var available: Bool
    var code: Int
}

/// A buy station: a supply terminal standing on open ground (`Tools/build_buy_station.py`).
struct BuyStation {
    var pos: float3
    var yaw: Float

    /// Whether its model has been made (`Tools/build_buy_station.py`).
    static let drawn = FileManager.default.fileExists(atPath: AssetPath.root.appendingPathComponent("models/buy_station/buy_station.gltf").path)

    /// Its frame: the middle of its base, its screen facing +Z.
    var frame: float4x4 { float4x4(translation: pos) * float4x4(rotationY: yaw) }

    /// Its collision, in its own frame: the boxes `Assets/models/buy_station.json` gives (cabinet, console, hood, mast,
    /// sign, crates), or the cabinet alone without it.
    static let boxes: [AABB] = {
        let file = AssetPath.root.appendingPathComponent("models/buy_station.json")
        guard let data = try? Data(contentsOf: file), let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = j["collision"] as? [[String: Any]] else {
            return [AABB(min: float3(-0.5, 0, -0.4), max: float3(0.5, 2.1, 0.4))]
        }
        return list.compactMap { b in
            guard let lo = b["min"] as? [NSNumber], let hi = b["max"] as? [NSNumber], lo.count == 3, hi.count == 3 else { return nil }
            return AABB(min: float3(lo[0].floatValue, lo[1].floatValue, lo[2].floatValue), max: float3(hi[0].floatValue, hi[1].floatValue, hi[2].floatValue))
        }
    }()

    /// Its collision placed where it stands, turned as it is: one prism a box.
    static func shape(at st: BuyStation) -> [Prism] {
        let c = cos(st.yaw), s = sin(st.yaw)
        func turn(_ x: Float, _ z: Float) -> float2 { float2(st.pos.x + x * c + z * s, st.pos.z - x * s + z * c) }
        return boxes.map { b in
            Prism(points: [turn(b.min.x, b.min.z), turn(b.max.x, b.min.z), turn(b.max.x, b.max.z), turn(b.min.x, b.max.z)],
                  y0: st.pos.y + b.min.y, y1: st.pos.y + b.max.y)
        }
    }
}
