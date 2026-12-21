import Foundation
import simd

// Downpour's stations (`Downpour.swift`): each side's own, where its people come back in and shop. The other side's
// can't be used. A station's shop has three pages and the gunsmith (`BuyCenter`):
//
// - WEAPONS: every gun, sold whole (`Downpour.guns`), the rocket launcher and its rockets, rounds for the gun in hand.
// - GEAR: shield plates, heals, grenades, the anti-mech suit, and mobile buy stations, each one dearer than the last
//   (`stationPrice`, doubling).
// - MECH: the garage. Pick a kind and buy its upgrades a mark at a time while it stands nowhere (`downpourGarage`); then
//   call it down for its own price, as often as it is wrecked, with all it has been bought (`downpourCallMech`). It
//   drops out of the sky in front of the station (`SkyDrop.swift`).
//
// What is bought stays bought: everyone comes back in with the guns they had (the gunsmith's work on them too), their
// plate, the suit if they wore it, and as many grenades as they have bought (`DownpourKit`). Heals and rounds are
// made up fresh each time.

extension Downpour {
    /// What is sold whole on the weapons page, in the order shown: the main guns, then the sidearms.
    static let guns: [WeaponKind] = [.smg, .carbine, .rifle, .fal, .marksman, .machineGun, .pumpShotgun, .autoShotgun, .fifty,
                                     .pistol, .pistolShotgun, .heavyPistol]
    /// Buying a gun: this plus its kind's number.
    static let gunCode = 216
    /// What everyone may start with: the P9 or the HOWDAH, picked in the lobby (`MatchSettings.downpourSidearm`); and the
    /// code that tells the host which, from anywhere.
    static let sidearms: [WeaponKind] = [.pistol, .pistolShotgun]
    static let sidearmCode = 232
    /// The first mobile buy station's price; each one after costs twice the one before.
    static let stationPrice = 2000
    /// The most grenades of each kind someone comes back in with.
    static let keptGrenades = 3
    /// Boxes of rounds for each gun at each life.
    static let ammoBoxes = 3
    /// A kill's box of rounds is handed over while they carry fewer than this many: twice what a main gun comes with.
    static let killBoxesMost = 2 * ammoBoxes

    /// A few words on each gun, for its tile.
    static func gunNote(_ k: WeaponKind) -> String {
        switch k {
        case .smg: return "Cheap and fast, fades at range."
        case .carbine: return "Accurate with light recoil."
        case .rifle: return "Hits hard, kicks hard."
        case .fal: return "7.62 battle rifle: two body shots. Takes a 6x scope."
        case .marksman: return "One-shot body kill at any range."
        case .machineGun: return "100-round belt. Slow to walk with and to reload."
        case .pumpShotgun: return "Every pellet lands: one shot."
        case .autoShotgun: return "Automatic 12-gauge, four shots a second."
        case .fifty: return "One hit kills. Twelve rounds; two back a kill."
        case .pistol: return "Sidearm. Twelve rounds, quick and steady."
        case .pistolShotgun: return "Sidearm. Two shells of 12-gauge, close."
        case .heavyPistol: return "Sidearm. Huge damage, big kick."
        default: return ""
        }
    }
}

/// What someone has bought in Downpour, which they come back in with. On the host. (A gun bought in place of another
/// takes its place here at once: `downpourBuy`.)
struct DownpourKit {
    var primary: WeaponKind?
    var primaryMods = GunMods()
    var sidearm: WeaponKind = .pistol
    var sidearmMods = GunMods()
    var launcher = false
    var plate = 0
    var frags = 0
    var flashes = 0
    var smokes = 0
    var suit = false
}

extension Game {
    // MARK: the side's stations

    /// Whose a station is: a mobile one its planter's side's, the map's own by the half it stands in.
    func stationSide(_ st: BuyStation) -> Int {
        if st.owner >= 0, let s = soldier(st.owner) { return s.squad }
        return st.pos.x < 0 ? 0 : 1
    }

    /// A side's stations, the map's own and those planted.
    func sideStations(_ side: Int) -> [BuyStation] { royale?.stations.filter { stationSide($0) == side } ?? [] }

    /// What a mobile buy station costs `s` now: twice the last one they bought.
    func downpourStationPrice(_ s: Soldier) -> Int {
        let n = Swift.min(royale?.downpour?.stationsBought[s.id] ?? 0, 8)
        return Downpour.stationPrice << n
    }

    // MARK: the garage

    /// The mech `s` has picked in the garage, as their own screen has it.
    func downpourPick(_ s: Soldier) -> Mech.Kind {
        guard let d = royale?.downpour else { return .standard }
        return (s === player ? d.pendingPick : nil) ?? d.picks[s.id] ?? .standard
    }

    /// The mech in the garage: the kind `s` has picked, with what they have bought for it. It stands nowhere: it is for
    /// the shop to show and sell upgrades for, and what is called down.
    func downpourGarage(_ s: Soldier) -> Mech? {
        guard let d = royale?.downpour, d.phase != .over, !s.npc else { return nil }
        let kind = downpourPick(s)
        let m: Mech
        if let g = d.garage[s.id], g.kind == kind {
            m = g
        } else {
            m = Mech(id: -1, owner: s.id, squad: s.squad, at: .zero, yaw: 0, kind: kind)
            m.dropT = 0
            d.garage[s.id] = m
        }
        let l = d.bought[s.id]?[kind]
        m.features = Mech.startingFeatures(kind).union(l?.features ?? [])
        m.marks = l?.marks ?? Mech.Marks()
        m.health = m.maxHealth
        return m
    }

    /// An upgrade bought in the garage: kept for that kind, and fitted to their own of it standing too. On the host.
    func noteDownpourUpgrade(_ s: Soldier, _ m: Mech, _ f: Mech.Features) {
        guard let d = royale?.downpour else { return }
        d.bought[s.id, default: [:]][m.kind] = Mech.Loadout(features: m.features, marks: m.marks)
        for o in mechs where o.owner == s.id && o.kind == m.kind && !o.wrecked && o !== m && nextMark(o, f) != nil {
            fitNextMark(o, f)
        }
    }

    /// The garage's mech called down in front of the station `s` is at, with everything bought for it. On the host.
    @discardableResult
    func downpourCallMech(_ s: Soldier) -> Mech? {
        guard let d = royale?.downpour, d.phase == .fight, let g = downpourGarage(s), let m = callMech(for: s, kind: g.kind) else { return nil }
        m.features = g.features
        m.marks = g.marks
        m.health = m.maxHealth
        m.dashes = m.dashCharges
        if m.isPhasm {
            m.phasm.clusters = m.clusterCarry
            m.phasm.ammo = m.pistolRounds
        }
        d.log.append(String(format: "%.0fs: %@ calls a %@ down", d.clock, s.name, m.spec.name))
        return m
    }

    /// The kind `s` will call down next. On the host (a client's comes as a buy code, `Killstreak.pickCode`).
    @discardableResult
    func pickDownpourMech(_ s: Soldier, _ kind: Mech.Kind) -> Bool {
        guard let d = royale?.downpour, d.phase != .over else { return false }
        d.picks[s.id] = kind
        return true
    }

    /// The sidearm `s` starts with: swapped in at once if they still carry the one they started with. On the host.
    @discardableResult
    func pickDownpourSidearm(_ s: Soldier, _ k: WeaponKind) -> Bool {
        guard let d = royale?.downpour, Downpour.sidearms.contains(k) else { return false }
        let had = d.kits[s.id]?.sidearm ?? .pistol
        d.startSidearm[s.id] = k
        guard Downpour.sidearms.contains(had) else { return true }
        d.kits[s.id, default: DownpourKit()].sidearm = k
        if s.alive && (s.sidearm == had || !s.hasSidearm) {
            s.equip(k, mag: WeaponDef.def(k).magazine, reserve: 0)
            s.slot = s.primary == nil ? 1 : 0
            let a = AmmoType.of(k)
            s.kit.bag.add(a.item, a.perBox * 2)
        }
        return true
    }

    /// A kill, a pilot or an enemy hired gun, hands the killer a box of rounds for each gun they carry, up to
    /// `Downpour.killBoxesMost` boxes; the .50, two of its own. No rockets: those are bought. On the host.
    func downpourResupply(_ s: Soldier) {
        guard role != .client, s.alive, !s.npc else { return }
        if s.primary?.ownRounds == true { s.refillFifty(slot: 0) }
        var given: [AmmoType] = []
        for g in [s.primary, s.hasSidearm ? s.sidearm : nil].compactMap({ $0 }) where !g.ownRounds {
            let a = AmmoType.of(g)
            guard !given.contains(a) else { continue }
            given.append(a)
            let room = a.perBox * Downpour.killBoxesMost - s.kit.bag.count(a.item)
            if room > 0 { s.kit.bag.add(a.item, Swift.min(a.perBox, room)) }
        }
    }

    // MARK: what is kept

    /// What `s` has bought, taken from them as they fall (their guns and the work on them, their plate, the suit), to
    /// come back with. On the host.
    func keepDownpourKit(_ s: Soldier, _ d: DownpourState) {
        var k = d.kits[s.id] ?? DownpourKit()
        k.primary = s.primary
        k.primaryMods = s.mods[0]
        if s.hasSidearm {
            k.sidearm = s.sidearm
            k.sidearmMods = s.mods[1]
        }
        k.launcher = s.launcher == .rocketLauncher
        k.plate = s.kit.plate
        k.suit = s.kit.suit
        d.kits[s.id] = k
    }

    /// Someone coming back in, armed with all they have bought. On the host.
    func armFromDownpourKit(_ s: Soldier, _ d: DownpourState) {
        var k = d.kits[s.id] ?? DownpourKit()
        if d.kits[s.id] == nil {
            k.sidearm = d.startSidearm[s.id] ?? .pistol
            d.kits[s.id] = k
        }
        s.primary = nil
        s.launcher = nil
        s.hasSidearm = false
        s.mods = [GunMods(), GunMods(), GunMods()]
        s.equip(k.sidearm, mag: WeaponDef.def(k.sidearm).magazine, reserve: 0, mods: k.sidearmMods)
        let side = AmmoType.of(k.sidearm)
        s.kit.bag.add(side.item, side.perBox * 2)
        // In the suit, its own guns are all there is.
        if k.suit {
            k.primary = nil
            k.launcher = false
        }
        if k.launcher {
            s.equip(.rocketLauncher, mag: 1, reserve: 0)
            s.kit.bag.add(.rockets, 2)
        }
        if let g = k.primary {
            // (The .50 with its own seven to load.)
            s.equip(g, mag: Game.moddedMagazine(WeaponDef.def(g).magazine, level: k.primaryMods.magazine),
                    reserve: g.ownRounds ? WeaponDef.def(g).reserve : 0, mods: k.primaryMods)
            if !g.ownRounds {
                let a = AmmoType.of(g)
                s.kit.bag.add(a.item, a.perBox * Downpour.ammoBoxes)
            }
            s.slot = 0
        } else {
            s.slot = 1
        }
        if k.frags > 0 { s.kit.bag.add(.frag, k.frags) }
        if k.flashes > 0 { s.kit.bag.add(.flash, k.flashes) }
        if k.smokes > 0 { s.kit.bag.add(.smoke, k.smokes) }
        if k.plate > 0 {
            s.kit.plate = k.plate
            s.kit.shield = s.kit.maxShield
        }
        if k.suit { wearSuit(s) }
    }

    /// A grenade bought: one more to come back with each time, up to `keptGrenades` of a kind. On the host.
    func noteDownpourGrenade(_ s: Soldier, _ item: RoyaleShopItem) {
        guard let d = royale?.downpour else { return }
        var k = d.kits[s.id] ?? DownpourKit()
        switch item {
        case .frag: k.frags = Swift.min(Downpour.keptGrenades, k.frags + 1)
        case .flash: k.flashes = Swift.min(Downpour.keptGrenades, k.flashes + 1)
        case .smoke: k.smokes = Swift.min(Downpour.keptGrenades, k.smokes + 1)
        default: break
        }
        d.kits[s.id] = k
    }

    // MARK: the shop

    /// The page of the shop a row goes on.
    static func downpourPage(_ item: RoyaleShopItem) -> Int {
        switch item {
        case .gun, .rocketLauncher, .rockets, .ammo, .falScope: return 0
        case .mech, .anvil, .sylvara, .cleric, .phasm, .seeker, .raijin, .callMech, .mechBattery: return 2
        default: return item.mechFeature != nil ? 2 : 1
        }
    }

    /// Downpour's shop: the weapons, the gear, the garage and calling its mech down.
    func downpourShop(for s: Soldier) -> [RoyaleShopRow] {
        var rows: [RoyaleShopRow] = []
        func add(_ item: RoyaleShopItem, _ name: String, _ price: Int, _ note: String, _ available: Bool, code: Int? = nil) {
            rows.append(RoyaleShopRow(item: item, name: name, price: price, note: note, available: available, code: code ?? item.rawValue))
        }
        let bag = s.kit.bag
        func fits(_ i: BagItem, _ n: Int = 1) -> Bool { bag.room(for: i) >= n }
        let full = "No room in your inventory: drop something first."
        let suited = s.kit.suit
        // Weapons.
        for g in Downpour.guns {
            let d = WeaponDef.def(g)
            let owned = d.isHandgun ? s.hasSidearm && s.sidearm == g : s.primary == g
            let swap = d.isHandgun ? (s.hasSidearm ? "In place of your \(WeaponDef.def(s.sidearm).name). " : "")
                : (s.primary.map { "In place of your \(WeaponDef.def($0).name). " } ?? "")
            add(.gun, d.name, d.price, suited ? "The suit's guns are all it carries." : owned ? "You have it." : swap + Downpour.gunNote(g),
                !owned && !suited, code: Downpour.gunCode + g.rawValue)
        }
        let rockets = s.kit.ammo[AmmoType.rocket.rawValue]
        add(.rocketLauncher, "ROCKET LAUNCHER", WeaponDef.rocketLauncher.price,
            s.launcher == .rocketLauncher ? "You have one." : "Locks onto a mech, sights up. Comes with 3 rockets each life.",
            s.launcher != .rocketLauncher && !suited)
        add(.rockets, "ROCKETS x2", 500, fits(.rockets, 2) ? "Four to a space. \(rockets) carried." : full, fits(.rockets, 2))
        if let g = s.ammoGun, !g.ownRounds {
            let a = AmmoType.of(g)
            add(.ammo, a.loot.name.uppercased(), RoyaleShopItem.ammoPrice, fits(a.item, a.perBox) ? "A box of \(a.perBox) rounds for the gun in hand." : full,
                fits(a.item, a.perBox))
        }
        // Gear.
        let next = Swift.min(s.kit.plate + 1, 3)
        add(.betterPlate, s.kit.plate >= 3 ? "SHIELD PLATE III" : "SHIELD PLATE \(["I", "II", "III"][next - 1])",
            s.kit.plate >= 3 ? 0 : RoyaleShopItem.platePrices[next], s.kit.plate >= 3 ? "You have the best plate." : "\(next * 25) shield, full each life.",
            s.kit.plate < 3)
        add(.rechargeShield, "RECHARGE SHIELD", RoyaleShopItem.rechargePrice, s.kit.plate == 0 ? "No plate to charge." : "Fills your plate.",
            s.kit.plate > 0 && s.kit.shield < s.kit.maxShield)
        add(.medpack, "MED PACK", 300, fits(.medpack) ? "Full health. Two to a space." : full, fits(.medpack))
        add(.battery, "SHIELD BATTERY", 350, fits(.battery) ? "Full shield. Two to a space." : full, fits(.battery))
        add(.frag, "FRAG GRENADE", 200, fits(.frag) ? "Yours each life, up to \(Downpour.keptGrenades)." : full, fits(.frag))
        add(.flash, "FLASHBANG", 250, fits(.flash) ? "Blinds all who see it. Yours each life, up to \(Downpour.keptGrenades)." : full, fits(.flash))
        add(.smoke, "SMOKE GRENADE", 250, fits(.smoke) ? "A cloud nobody sees through. Yours each life, up to \(Downpour.keptGrenades)." : full, fits(.smoke))
        add(.antiMechSuit, "ANTI-MECH SUIT", Suit.price,
            suited ? "You're wearing it, and come back in it." : "1.5x speed, 3x jump. Grapple onto a mech to take it. Yours each life, its battery full.",
            canBuySuit(s))
        if suited {
            add(.suitCharge, "SUIT BATTERY", suitChargePrice(s), canChargeSuit(s) ? "Its battery full again." : "Its battery is full.", canChargeSuit(s))
        }
        add(.mobileStation, "BUY STATION", downpourStationPrice(s),
            s.kit.mobileStation ? "You're carrying one. Plant it from your explosive slot."
                : !fits(.station) ? full : "Plant it anywhere: your side comes back in at it, and shops there. Each costs twice the last.",
            !s.kit.mobileStation && fits(.station))
        // This station's own: its shield and its hired guns (`DownpourStations.swift`).
        rows += downpourStationRows(s)
        // The garage: each kind, the one picked showing its upgrades; then calling it down.
        let pick = downpourPick(s)
        let items: [RoyaleShopItem] = [.mech, .anvil, .sylvara, .cleric, .phasm, .seeker, .raijin]
        for (i, kind) in Killstreak.kinds.enumerated() {
            let item = items.first { $0.mechKind == kind } ?? .mech
            add(item, kind.spec.name, 0, kind == pick ? "In your garage: its upgrades are yours to buy before you call it down." : "Pick it for your garage.",
                true, code: Killstreak.pickCode + i)
        }
        let standing = ownMech(s)
        add(.callMech, "CALL DOWN \(pick.spec.name)", pick.spec.price,
            (standing != nil ? "Yours still stands: this is another. " : "") + "Dropped out of the sky in front of this station, with every upgrade you've bought it.",
            true)
        if let m = batteryMech(s) {
            let lost = 1 - m.health / m.maxHealth
            add(.mechBattery, "MECH BATTERY", mechBatteryPrice(m),
                lost > 0.001 ? "Its armor full again: \(Int(m.health.rounded())) of \(Int(m.maxHealth)) now." : "Its armor is full.",
                m.landed && lost > 0.001)
        }
        // The garage mech's upgrades (shown on the mech itself, in the panel).
        if let g = downpourGarage(s) {
            rows += Mech.tracks(g.kind).compactMap { t in
                guard let o = markOffer(g, t) else { return nil }
                let item = RoyaleShopItem.item(for: t.feature, kind: g.kind)
                return RoyaleShopRow(item: item, name: o.mark > 1 ? "\(t.name) \(Mech.markNames[o.mark])" : t.name, price: o.price,
                                     note: o.note + " Yours each time you call it down.", available: true, code: item.rawValue)
            }
        }
        return rows
    }

    /// Buys from Downpour's shop what isn't bought as anywhere else: a gun, the garage's pick, the call. On the host.
    /// Nil for anything else (bought by `royaleBuy` as usual).
    func downpourBuy(_ code: Int, _ s: Soldier, _ row: RoyaleShopRow) -> Bool? {
        switch row.item {
        case .gun:
            guard let k = WeaponKind(rawValue: code - Downpour.gunCode), !s.kit.suit else { return false }
            let d = WeaponDef.def(k)
            s.equip(k, mag: d.magazine, reserve: k.ownRounds ? d.reserve : 0)
            s.drawT = d.drawTime
            if !k.ownRounds {
                let a = AmmoType.of(k)
                s.kit.bag.add(a.item, a.perBox * Downpour.ammoBoxes)
            }
            if let dp = royale?.downpour {
                if d.isHandgun { dp.kits[s.id, default: DownpourKit()].sidearm = k } else { dp.kits[s.id, default: DownpourKit()].primary = k }
            }
            return true
        case .callMech:
            return downpourCallMech(s) != nil
        case .stationShield, .gruntSpawner:
            return buyForStation(row.item, s)
        default:
            return nil
        }
    }
}
