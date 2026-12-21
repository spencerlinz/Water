import Foundation
import simd

// Money and buy stations, in a battle royale.
//
// Everyone starts with $1,000 ($10,000 in Mech Royale, where everything pays more: `HexRules`). Knocking an enemy down pays, finishing one pays more, and wiping out a squad pays
// whoever did it and their squad. A buy station stands in the open at each named place on the map: stand at one
// and press Buy for the menu, then pay the gunsmith to work on a gun (`Upgrades.swift`), get a better shield plate,
// recharge the shield, or buy heals, grenades and rounds.
//
// A mobile buy station is sold folded, one carried at a time: Buy anywhere away from a station plants it on the ground
// in front of them (`plantStation`), and from then on it is a station like the rest, for anyone, to the end of the match.
// Planted, another may be bought. A suit's battery and a mech's armour are charged at a station for as much as they
// have lost (`Game.priceForShare`).

extension Royale {
    /// What everyone has as a match starts (Mech Royale: `HexRules.startMoney`).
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
    /// What fights one: a rocket launcher (loaded, with two rockets more), two rockets. (The grenade launcher, retired, keeps
    /// its number and is never sold.)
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
        case .mechSword, .anvilSmash: return .sword
        case .clericBubble, .seekerGrasp: return .bubble
        case .phasmCloak: return .cloak
        case .phasmCluster: return .cluster
        case .sylvaraUltra: return .ultra
        case .sylvaraRifle, .clericSpear, .phasmPistol, .seekerClaw: return .cannon
        case .seekerFist, .raijinBlade: return .sword
        case .raijinCore: return .cannon
        case .raijinCombo: return .combo
        case .raijinArmor: return .armor
        case .sylvaraWings, .phasmBlink: return .boost
        case .sylvaraArmor, .clericArmor, .phasmArmor, .seekerArmor: return .armor
        default: return nil
        }
    }
    var mechKind: Mech.Kind? {
        switch self {
        case .mech, .mechArmor, .mechCannon, .mechRockets, .mechBoost, .mechSword: return .standard
        case .anvil, .anvilArmor, .anvilPlasma, .anvilRockets, .anvilBoost, .anvilSmash: return .anvil
        case .sylvara, .sylvaraRifle, .sylvaraWings, .sylvaraArmor, .sylvaraUltra: return .sylvara
        case .cleric, .clericBubble, .clericSpear, .clericArmor: return .cleric
        case .phasm, .phasmCloak, .phasmCluster, .phasmPistol, .phasmBlink, .phasmArmor: return .phasm
        case .seeker, .seekerGrasp, .seekerClaw, .seekerFist, .seekerArmor: return .seeker
        case .raijin, .raijinCore, .raijinCombo, .raijinBlade, .raijinArmor: return .raijin
        default: return nil
        }
    }

    static func item(for f: Mech.Features, kind: Mech.Kind = .standard) -> RoyaleShopItem {
        if f == .bubble { return kind == .seeker ? .seekerGrasp : .clericBubble }
        if f == .cloak { return .phasmCloak }
        if f == .cluster { return kind == .sylvara ? .sylvaraUltra : .phasmCluster }
        // What a kind comes with, sold only as its marks (`MechMarks.swift`).
        switch (kind, f) {
        case (.sylvara, .cannon): return .sylvaraRifle
        case (.sylvara, .boost): return .sylvaraWings
        case (.sylvara, .armor): return .sylvaraArmor
        case (.cleric, .cannon): return .clericSpear
        case (.cleric, .armor): return .clericArmor
        case (.phasm, .cannon): return .phasmPistol
        case (.phasm, .boost): return .phasmBlink
        case (.phasm, .armor): return .phasmArmor
        case (.seeker, .cannon): return .seekerClaw
        case (.seeker, .sword): return .seekerFist
        case (.seeker, .armor): return .seekerArmor
        case (.raijin, .cannon): return .raijinCore
        case (.raijin, .combo): return .raijinCombo
        case (.raijin, .sword): return .raijinBlade
        case (.raijin, .armor): return .raijinArmor
        default: break
        }
        if kind == .anvil {
            return [Mech.Features.armor: RoyaleShopItem.anvilArmor, .cannon: .anvilPlasma, .rockets: .anvilRockets, .boost: .anvilBoost, .sword: .anvilSmash][f]!
        }
        return [Mech.Features.armor: RoyaleShopItem.mechArmor, .cannon: .mechCannon, .rockets: .mechRockets, .boost: .mechBoost, .sword: .mechSword][f]!
    }
    /// The anti-mech suit (`Suit.swift`). Numbered apart from the rest, clear of what else may be added after them.
    case antiMechSuit = 50
    /// The FAL's 6x sniper scope (`Sight.sniper`), put on the FAL they carry. Offered only to someone carrying one.
    case falScope = 51
    /// The anti-mech suit's battery charged full (`Suit.swift`), for as much as it has run down. Offered to someone
    /// wearing one.
    case suitCharge = 52
    /// A mobile buy station, folded, to plant; and planting it (no line of its own: Buy away from a station).
    case mobileStation = 53, plantStation = 54
    /// A mech's armour charged full: the one they pilot, else their own, for as much as it has lost.
    case mechBattery = 55
    /// A smoke grenade (`Smoke.swift`).
    case smoke = 56
    /// The ANVIL (`MechAnvil.swift`), dropped in front of the station as a mech is, and what it is bought a feature at a
    /// time: its armour, the plasma cannons in its fists, the rocket boxes on its shoulders, its thrusters and its ground smash.
    case anvil = 60, anvilArmor, anvilPlasma, anvilRockets, anvilBoost, anvilSmash
    /// SYLVARA (`MechSylvara.swift`): bought whole, with nothing to add to it after.
    case sylvara = 70
    /// GABRIEL, the cleric (`MechCleric.swift`): bought whole, its bubble bought after.
    case cleric = 72, clericBubble = 73
    /// PHASM (`MechPhasm.swift`): its cloak and its cluster grenades bought after.
    case phasm = 74, phasmCloak = 75, phasmCluster = 76
    /// The marks of what a kind comes with (`MechMarks.swift`).
    case sylvaraRifle = 77, sylvaraWings, sylvaraArmor, clericSpear, clericArmor, phasmPistol, phasmBlink, phasmArmor
    /// SYLVARA's MK-Ultra Shot (`MindControl.swift`).
    case sylvaraUltra = 85
    /// THE SEEKER (`MechSeeker.swift`), bought whole; its grasp bought after; the marks of its claw, its fist and its armour.
    case seeker = 86, seekerGrasp = 87, seekerClaw = 88, seekerFist = 89, seekerArmor = 90
    /// RAIJIN (`MechRaijin.swift`), bought whole; the marks of its core, its combo, its blade and its armour.
    case raijin = 91, raijinCore = 92, raijinCombo = 93, raijinBlade = 94, raijinArmor = 95
    /// A flashbang, one to a space in the inventory (`Inventory.swift`).
    case flash = 58
    /// Downpour (`DownpourShop.swift`): a gun, sold whole (each its own code, `Downpour.gunCode`), and the garage's mech
    /// called down.
    case gun = 57, callMech = 59
    /// Downpour (`DownpourStations.swift`): a shield over the station they are at, and hired guns sent out from it.
    case stationShield = 96, gruntSpawner = 97

    static let platePrices = [0, 400, 900, 1600]
    static let mobileStationPrice = 2000
    /// A mech's armour charged full from nothing costs this share of what the mech does.
    static let mechBatteryShare: Float = 0.5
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
    func openGround(_ q: float2) -> float3? {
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

    // MARK: mobile stations

    /// Where a mobile station would stand if they planted it now: on the ground a couple of metres in front of them,
    /// level, dry, clear of anything and of every other station, facing them. Nil when there is no room, or they can't
    /// (in a mech, in the air, down, at a station already).
    func plantSpot(for s: Soldier) -> BuyStation? {
        guard let r = royale, r.phase == .live, s.alive, !s.kit.downed, !s.kit.aboard, s.mechID == nil, s.onGround, buyStation(near: s) == nil else { return nil }
        let fwd = float2(-sin(s.yaw), -cos(s.yaw))
        for d: Float in [2.4, 1.9, 3.0] {
            let q = float2(s.pos.x, s.pos.z) + fwd * d
            let y = world.groundHeight(at: float3(q.x, s.pos.y + 1.2, q.y))
            guard abs(y - s.pos.y) < 0.6, world.waterLevel(q.x, q.y).map({ $0 < y + 0.2 }) ?? true else { continue }
            let p = float3(q.x, y, q.y)
            var level = true
            for o in [float2(0.7, 0), float2(-0.7, 0), float2(0, 0.7), float2(0, -0.7)] {
                if abs(world.groundHeight(at: float3(q.x + o.x, y + 1.2, q.y + o.y)) - y) > 0.3 { level = false }
            }
            guard level, !world.overlaps(AABB(min: p + float3(-0.6, 0.25, -0.5), max: p + float3(0.6, 2.2, 0.5))),
                  !r.stations.contains(where: { length($0.pos - p) < 4 }) else { continue }
            // Its screen toward them.
            return BuyStation(pos: p, yaw: atan2(fwd.x, fwd.y) + .pi, owner: s.id)
        }
        return nil
    }

    /// Plants the mobile station they carry, there. On the host. False if they carry none or there is no room.
    @discardableResult
    func plantStation(_ s: Soldier) -> Bool {
        guard let r = royale, s.kit.mobileStation, let st = plantSpot(for: s) else { return false }
        s.kit.mobileStation = false
        r.stations.append(st)
        return true
    }

    /// On a client: the stations planted, as the host has them, after the map's own.
    func applyPlantedNet(_ list: [PlantedNet]) {
        guard let r = royale else { return }
        r.stations.removeAll { $0.planted }
        r.stations += list.map { BuyStation(pos: $0.pos, yaw: $0.yaw, owner: Int($0.owner)) }
    }

    /// The station a soldier is at, if any: on foot, at its front; piloting a mech, with the mech standing over it.
    func buyStation(near s: Soldier) -> BuyStation? {
        guard let r = royale else { return nil }
        // Downpour: only their own side's (`DownpourShop.swift`).
        let side = downpourMode ? s.squad : nil
        if let m = mech(piloting: s) {
            return r.stations.first { length(float2($0.pos.x - m.pos.x, $0.pos.z - m.pos.z)) < Royale.mechStationReach && abs($0.pos.y - m.pos.y) < 4
                && (side == nil || stationSide($0) == side) }
        }
        return r.stations.first { length(float2($0.pos.x - s.pos.x, $0.pos.z - s.pos.z)) < Royale.stationReach && abs($0.pos.y - s.pos.y) < 2
            && (side == nil || stationSide($0) == side) }
    }

    func royaleCanBuy(_ s: Soldier) -> Bool {
        // From landing (the match is still in its dropship phase until the ship leaves) to the end.
        guard let r = royale, r.phase != .ended else { return false }
        // Mech Killstreak: out, from anywhere, for the mech they'll come back in (`killstreakGarage`).
        if killstreakGarage(s) != nil { return true }
        guard s.alive, !s.kit.downed, !s.kit.aboard else { return false }
        return buyStation(near: s) != nil
    }

    // MARK: paying

    /// Pay for knocking an enemy down.
    func payKnock(_ by: Soldier?, _ v: Soldier) {
        guard let s = by, s !== v, isEnemy(s, v) else { return }
        pay(s, royalePay(Royale.knockPay), .knock)
    }

    /// A squad has just been wiped out by `by`: they and their squad are paid.
    /// Solo, every kill is a whole squad, and the kill pays for it already.
    func payWipe(_ by: Soldier?, squad: Int) {
        guard let s = by, s.squad != squad, royale?.solo != true else { return }
        pay(s, royalePay(Royale.wipePay), .squadWipe)
        for m in soldiers where m !== s && m.squad == s.squad && m.alive { pay(m, royalePay(Royale.wipeMatePay), .squadWipe) }
    }

    // MARK: buying

    /// What's on sale to a soldier: name, price, a note, and whether they can have it now. Squadmates to buy back come
    /// first.
    func royaleShop(for s: Soldier) -> [RoyaleShopRow] {
        var rows: [RoyaleShopRow] = []
        func add(_ item: RoyaleShopItem, _ name: String, _ price: Int, _ note: String, _ available: Bool, code: Int? = nil) {
            rows.append(RoyaleShopRow(item: item, name: name, price: price, note: note, available: available, code: code ?? item.rawValue))
        }
        // Mech Killstreak: everyone is always in a mech, so only what is for it (`MechKillstreak.swift`).
        if royale?.killstreak != nil { return killstreakShop(for: s) }
        // Downpour: its own pages, and the garage (`DownpourShop.swift`).
        if royale?.downpour != nil { return downpourShop(for: s) }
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
        // What goes in the inventory's spaces needs room there (`Inventory.swift`).
        let bag = s.kit.bag
        func fits(_ i: BagItem, _ n: Int = 1) -> Bool { bag.room(for: i) >= n }
        let full = "No room in your inventory: drop something first."
        add(.medpack, "MED PACK", 300, fits(.medpack) ? "Full health. Two to a space." : full, fits(.medpack))
        add(.battery, "SHIELD BATTERY", 350, fits(.battery) ? "Full shield. Two to a space." : full, fits(.battery))
        add(.frag, "FRAG GRENADE", 200, fits(.frag) ? "Two to a space. Your explosive slot throws it." : full, fits(.frag))
        add(.flash, "FLASHBANG", 250, fits(.flash) ? "Blinds all who see it go off. One to a space." : full, fits(.flash))
        add(.smoke, "SMOKE GRENADE", 250, fits(.smoke) ? "A cloud nobody sees through for 15 s, but a digital sight does. One to a space." : full,
            fits(.smoke))
        // Carrying a FAL: its scope (not over the digital scope, which is as strong and dearer).
        if !s.kit.suit, s.primary == .fal {
            let fitted = s.mods[0].sight.isScope
            add(.falScope, "FAL SNIPER SCOPE", Sight.sniper.price(on: .fal),
                fitted ? (s.mods[0].sight == .sniper ? "Your FAL has it." : "Your FAL has a digital scope.")
                    : "6x on a side mount, for your FAL. Goes where the gun goes.", !fitted)
        }
        // In the suit its own guns are all there is: no gun in hand to buy for.
        let gun: WeaponKind? = s.kit.suit ? nil : s.ammoGun
        if royaleRules.mechs {
            // A mech of their own standing: its features, those not bought yet first (only its own kind's).
            // (The buy center shows these on the mech itself, `BuyCenter.drawMechDetail`.)
            if let m = upgradeMech(s) { rows += markRows(m) }
            // The mech they pilot, else their own: its armour charged back for what it has lost.
            if let m = batteryMech(s) {
                let lost = 1 - m.health / m.maxHealth
                add(.mechBattery, "MECH BATTERY", mechBatteryPrice(m),
                    lost > 0.001 ? "Its armor full again: \(Int(m.health.rounded())) of \(Int(m.maxHealth)) now. You pay for what it has lost." : "Its armor is full.",
                    m.landed && lost > 0.001)
            }
            add(.antiMechSuit, "ANTI-MECH SUIT", Suit.price,
                s.kit.suit ? "You're wearing it." : "1.5x speed, 3x jump, double jump. Grapple onto a mech to commandeer it. Uzi, rocket pistol, laser katana (Q). Runs on a battery.",
                canBuySuit(s))
            if s.kit.suit {
                let left = Int((s.suitGuns.battery * 100).rounded())
                add(.suitCharge, "SUIT BATTERY", suitChargePrice(s),
                    canChargeSuit(s) ? "Its battery full again (\(left)% now): you pay for what it has used. Running, jumping, both guns and its armor coming back use it." : "Its battery is full.",
                    canChargeSuit(s))
            }
            // Every kind, always: another while theirs still stands, which stays where it is.
            let again = ownMech(s) != nil ? "Another, dropped here: yours stays where it stands. " : ""
            add(.mech, "MECH", Mech.price, again + "Walks, runs and crushes, its rotary cannon fitted; half armor. The rest after.", canBuyMech(s))
            add(.anvil, Mech.Spec.anvil.name, Mech.Spec.anvil.price,
                again + "Heavy and slow, its plasma fists fitted: armor to spare. Half armor; rockets and the rest after.", canBuyMech(s))
            add(.sylvara, Mech.Spec.sylvara.name, Mech.Spec.sylvara.price,
                again + "Flies, then drops. A sniper that charges 2 s behind a laser: a 5-yard blast. Fragile; bought whole, with marks to upgrade.",
                canBuyMech(s))
            add(.cleric, Mech.Spec.cleric.name, Mech.Spec.cleric.price,
                again + "LEGENDARY. The squad's tank and healer: 20,000 armor, the slowest of all. A spear it throws through buildings and calls back, a shield from its feet to its head. Bubble after.",
                canBuyMech(s))
            add(.phasm, Mech.Spec.phasm.name, Mech.Spec.phasm.price,
                again + "The fastest. Climbs anything (crouch), blinks (jump). A six-shot revolver that fires like a shotgun: deadly close, weak far. Fragile. Its cloak and cluster grenades after.",
                canBuyMech(s))
            add(.seeker, Mech.Spec.seeker.name, Mech.Spec.seeker.price,
                again + "A vine-grown giant, slow as GABRIEL: 20,000 armor that grows back. Punches buildings in, shoves small ones down, throws the debris it makes. Its trail poisons. Grasp after.",
                canBuyMech(s))
            add(.raijin, Mech.Spec.raijin.name, Mech.Spec.raijin.price,
                again + "A quick samurai: 8,000 armor. A katana combo that throws it about, a spin that stabs and drains whoever is behind it, and a beam out of its chest charged by damage to mechs.",
                canBuyMech(s))
            let rockets = s.kit.ammo[AmmoType.rocket.rawValue]
            add(.rocketLauncher, "ROCKET LAUNCHER", WeaponDef.rocketLauncher.price,
                s.launcher == .rocketLauncher ? "You have one." : "Locks onto a mech, sights up. Comes with 3 rockets. Carried as well as your guns.",
                s.launcher != .rocketLauncher && !s.kit.suit)
            add(.rockets, "ROCKETS x2", 500, fits(.rockets, 2) ? "Four to a space. \(rockets) carried." : full, fits(.rockets, 2))
            // (The grenade launcher is retired, archived in `Archive/grenade-launcher`: a gun's underbarrel launcher, from
            // the gunsmith, fires the frags now. `Attachments.swift`.)
        }
        add(.mobileStation, "MOBILE BUY STATION", RoyaleShopItem.mobileStationPrice,
            s.kit.mobileStation ? "You're carrying one. Plant it from your explosive slot, away from a station."
                : !fits(.station) ? full : "Folds into a space, one at a time. Plant it from your explosive slot: a station for anyone, to the end.",
            !s.kit.mobileStation && fits(.station))
        if let g = gun, g.ownRounds {
            add(.ammo, "AMMO", RoyaleShopItem.ammoPrice, "No .50 rounds are sold: what is in the gun is all it will ever have.", false)
        } else if let g = gun {
            let a = AmmoType.of(g)
            add(.ammo, "\(a.loot.name.uppercased())", RoyaleShopItem.ammoPrice, fits(a.item, a.perBox) ? "A box of \(a.perBox) rounds for the gun in hand." : full,
                fits(a.item, a.perBox))
        } else {
            add(.ammo, "AMMO", RoyaleShopItem.ammoPrice, s.kit.suit ? "The suit's guns load themselves." : "Take a gun in hand to buy its rounds.", false)
        }
        return rows
    }

    /// Each line of upgrades a mech has with a mark still to buy: the next mark of it (`MechMarks.swift`).
    private func markRows(_ m: Mech, note extra: String = "") -> [RoyaleShopRow] {
        Mech.tracks(m.kind).compactMap { t in
            guard let o = markOffer(m, t) else { return nil }
            let item = RoyaleShopItem.item(for: t.feature, kind: m.kind)
            return RoyaleShopRow(item: item, name: o.mark > 1 ? "\(t.name) \(Mech.markNames[o.mark])" : t.name, price: o.price,
                                 note: o.note + extra, available: m.landed, code: item.rawValue)
        }
    }

    /// Mech Killstreak's shop: squadmates to buy back, the next marks of the upgrades for the mech they pilot, and its
    /// battery. Out, the upgrades of the mech they'll come back in (`killstreakGarage`), from anywhere.
    private func killstreakShop(for s: Soldier) -> [RoyaleShopRow] {
        var rows: [RoyaleShopRow] = []
        let again = " Yours again each time you come back in it."
        if let m = killstreakGarage(s) { return markRows(m, note: again) }
        guard let m = mech(piloting: s) else { return rows }
        for (mate, code) in buyBackChoices(for: s) {
            rows.append(RoyaleShopRow(item: .buyBack, name: "BUY BACK \(mate.name.uppercased())", price: Killstreak.buyBackPrice,
                                      note: "Back in by this station now, in a \(royale?.killstreak?.pick(of: mate, isPlayer: mate === player).spec.name ?? "mech"), with their upgrades.",
                                      available: m.landed, code: code))
        }
        rows += markRows(m, note: again)
        let lost = 1 - m.health / m.maxHealth
        rows.append(RoyaleShopRow(item: .mechBattery, name: "MECH BATTERY", price: mechBatteryPrice(m),
                                  note: lost > 0.001 ? "Its armor full again: \(Int(m.health.rounded())) of \(Int(m.maxHealth)) now. You pay for what it has lost."
                                      : "Its armor is full.", available: m.landed && lost > 0.001, code: RoyaleShopItem.mechBattery.rawValue))
        return rows
    }

    /// Buys from a station, on the host. False if they can't have it or can't afford it.
    func royaleBuy(_ code: Int, _ s: Soldier) -> Bool {
        guard royaleCanBuy(s), let row = royaleShop(for: s).first(where: { $0.code == code }), row.available, s.money >= row.price else { return false }
        // Downpour's own: a gun, the garage's mech called down (`DownpourShop.swift`).
        if downpourMode, let done = downpourBuy(code, s, row) {
            guard done else { return false }
            s.money -= row.price
            royale?.statsBought[row.item, default: 0] += 1
            return true
        }
        switch row.item {
        case .gun, .callMech, .stationShield, .gruntSpawner:
            return false
        case .betterPlate:
            s.kit.plate += 1
            s.kit.shield = s.kit.maxShield
        case .rechargeShield:
            s.kit.shield = s.kit.maxShield
        case .medpack:
            guard s.kit.bag.add(.medpack, 1) == 1 else { return false }
        case .battery:
            guard s.kit.bag.add(.battery, 1) == 1 else { return false }
        case .frag:
            guard s.kit.bag.add(.frag, 1) == 1 else { return false }
            noteDownpourGrenade(s, .frag)
        case .flash:
            guard s.kit.bag.add(.flash, 1) == 1 else { return false }
            noteDownpourGrenade(s, .flash)
        case .smoke:
            guard s.kit.bag.add(.smoke, 1) == 1 else { return false }
            noteDownpourGrenade(s, .smoke)
        case .mech, .anvil, .sylvara, .cleric, .phasm, .seeker, .raijin:
            guard callMech(for: s, kind: row.item.mechKind ?? .standard) != nil else { return false }
        case .antiMechSuit:
            wearSuit(s)
        case .suitCharge:
            s.suitGuns.battery = 1
        case .mechBattery:
            guard let m = batteryMech(s), m.landed else { return false }
            m.health = Swift.max(m.health, m.maxHealth)
        case .mobileStation:
            guard !s.kit.mobileStation, s.kit.bag.add(.station, 1) == 1 else { return false }
            // Downpour: the next costs twice this one.
            if let d = royale?.downpour { d.stationsBought[s.id, default: 0] += 1 }
        case .plantStation:
            return false
        case .rocketLauncher, .grenadeLauncher:
            let kind: WeaponKind = row.item == .rocketLauncher ? .rocketLauncher : .grenadeLauncher
            // It goes in the launcher's own slot: the one it takes the place of, if any, goes down at their feet (a rocket
            // loaded back with the rest).
            // (Rockets that don't fit in the spaces go down at their feet.)
            if let old = s.launcher, let r = royale {
                if old == .rocketLauncher {
                    let back = s.mag[2], got = s.kit.bag.add(.rockets, back)
                    if back > got { putDown(BagStack(item: .rockets, count: back - got), by: s, into: nil) }
                }
                r.addLoot(LootItem(type: .gun, gun: old, pos: s.pos + float3(0.4, 0.05, 0)))
            }
            s.equip(kind, mag: kind == .rocketLauncher ? 1 : 0, reserve: 0)
            if kind == .rocketLauncher {
                let got = s.kit.bag.add(.rockets, 2)
                if got < 2 { putDown(BagStack(item: .rockets, count: 2 - got), by: s, into: nil) }
            }
        case .rockets:
            guard s.kit.bag.add(.rockets, 2) > 0 else { return false }
        case .falScope:
            guard s.primary == .fal, !s.mods[0].sight.isScope else { return false }
            var m = s.mods[0]
            m.sight = .sniper
            fitMods(s, slot: 0, m)
        case .mechArmor, .mechCannon, .mechRockets, .mechBoost, .mechSword, .anvilArmor, .anvilPlasma, .anvilRockets, .anvilBoost, .anvilSmash,
             .clericBubble, .phasmCloak, .phasmCluster, .sylvaraRifle, .sylvaraWings, .sylvaraArmor, .clericSpear, .clericArmor,
             .phasmPistol, .phasmBlink, .phasmArmor, .sylvaraUltra, .seekerGrasp, .seekerClaw, .seekerFist, .seekerArmor,
             .raijinCore, .raijinCombo, .raijinBlade, .raijinArmor:
            // The next mark of it (`MechMarks.swift`).
            // (Downpour: on the mech in their garage, and their own of that kind standing: `DownpourShop.swift`.)
            guard let f = row.item.mechFeature, let m = downpourMode ? downpourGarage(s) : killstreakGarage(s) ?? upgradeMech(s),
                  m.kind == row.item.mechKind, nextMark(m, f) != nil else { return false }
            fitNextMark(m, f)
            // Mech Killstreak: they come back with it, in this kind (`MechKillstreak.swift`).
            noteKillstreakUpgrade(s, m)
            if downpourMode { noteDownpourUpgrade(s, m, f) }
        case .buyBack:
            let members = squadMembers(s.squad)
            let i = code - Royale.buyBackCode
            guard i >= 0, i < members.count, let st = buyStation(near: s) else { return false }
            if let k = royale?.killstreak {
                // Mech Killstreak: back in by the station in their mech, the streak going on.
                guard !members[i].alive, deployMech(members[i], near: st.pos, k) != nil else { return false }
            } else {
                buyBack(members[i], over: st, by: s)
            }
        case .ammo:
            guard let g = s.ammoGun, !g.ownRounds else { return false }
            let a = AmmoType.of(g)
            guard s.kit.bag.add(a.item, a.perBox) > 0 else { return false }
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
    /// Who planted it, for a mobile one (`Game.plantStation`); -1 for the map's own.
    var owner = -1
    var planted: Bool { owner >= 0 }

    /// Whether its model has been made (`Tools/build_buy_station.py`).
    static let drawn = FileManager.default.fileExists(atPath: AssetPath.root.appendingPathComponent("models/buy_station/buy_station.gltf").path)

    /// Its frame: the middle of its base, its screen facing +Z. A mobile one stands a little smaller.
    var frame: float4x4 { float4x4(translation: pos) * float4x4(rotationY: yaw) * (planted ? float4x4(scale: float3(repeating: 0.85)) : .identity) }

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
