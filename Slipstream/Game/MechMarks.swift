import Foundation
import simd

// Marks: every upgrade a mech has goes further than buying it. What a station sells first is its Mk I (or the kind comes
// with it: a SYLVARA's rifle and wings, GABRIEL's spear and armour, PHASM's pistol, blink and armour, every gun the
// first mech and the ANVIL have in hand); Mk II and Mk III are bought after, at a station like the rest, each dearer.
// A mark does more of what the upgrade does: more armour, harder hits, more rockets to a salvo, more dashes, a bigger
// and kinder bubble, a cloak that falls quicker. At Mk III each does something more besides (armour seals itself,
// the cannon runs cooler, the pod loads quicker).
//
// Mk IV is sold nowhere. In Mech Killstreak, a squad whose streak reaches the tidemark (`Killstreak.tidemark`) comes
// back from its next wipe-out on the tide: for that whole life every mech of theirs has every upgrade of its kind one
// mark higher than they bought it (those they never bought at Mk I), Mk III going to Mk IV (`Mech.tide`).
//
// What is bought is kept as two bits a feature beside the features themselves (`Mech.Marks`); the tide goes on top of
// it, and both go to every Mac with the mech (`MechNet`), which reckons the numbers the same from them.

extension Mech {
    static let markNames = ["", "MK I", "MK II", "MK III", "MK IV"]
    /// The most a station sells, and the most there is (on the tide).
    static let topMark = 3
    static let tideMark = 4

    /// Each feature's mark as bought, less one, two bits a feature in the order of their bits (`Features`).
    struct Marks: Hashable {
        var raw: UInt16 = 0
        private static func shift(_ f: Features) -> UInt16 { UInt16(f.rawValue.trailingZeroBitCount * 2) }
        /// The mark bought, 1 to 3, for a feature that is fitted (`features` says which are).
        func of(_ f: Features) -> Int { Int((raw >> Marks.shift(f)) & 3) + 1 }
        mutating func set(_ f: Features, _ mark: Int) {
            let s = Marks.shift(f)
            raw = (raw & ~(3 << s)) | (UInt16(Swift.min(Swift.max(mark, 1), 4) - 1) << s)
        }
    }

    /// What a mech has been bought: its features, and the mark of each.
    struct Loadout: Hashable {
        var features: Features = []
        var marks = Marks()
    }

    /// One line of upgrades a kind has: a feature, its name at a station, and its marks (I, II, III): each one's price
    /// and what it does. `builtIn`: the kind comes with it (its Mk I is never sold).
    struct Track {
        let feature: Features
        let name: String
        let builtIn: Bool
        let steps: [(price: Int, note: String)]
        /// What it does on the tide, past Mk III.
        let tideNote: String
    }

    /// What each kind comes with, before anything is bought.
    static func startingFeatures(_ kind: Kind) -> Features {
        switch kind {
        case .standard, .anvil: return .starting
        // SYLVARA comes whole: its rifle, its wings and its armour (there is no more armour to buy it, only marks); the
        // MK-Ultra Shot is bought after.
        case .sylvara: return [.cannon, .boost, .armor]
        // The cleric comes with its spear and shield and all its armour: its bubble is bought after.
        case .cleric: return [.armor, .cannon, .sword]
        // PHASM comes with its pistol, its blink and all its armour: its cloak and its cluster grenades are bought after.
        case .phasm: return [.armor, .cannon, .boost]
        // THE SEEKER comes with its claw (`cannon`: its boulders), its fist (`sword`) and all its armour: its grasp is
        // bought after.
        case .seeker: return [.armor, .cannon, .sword]
        // RAIJIN comes with all four of its lines at Mk I: its core (`cannon`), its combo, its blade (`sword`) and its armour.
        case .raijin: return [.armor, .cannon, .combo, .sword]
        }
    }

    /// A kind's lines of upgrades, in the order a station lists them: its shop's (`Spec.shop`), each with its marks,
    /// and what it comes with that has marks of its own.
    static func tracks(_ kind: Kind) -> [Track] { trackTable[Int(kind.rawValue)] }
    /// The features a kind has lines for.
    static func trackFeatures(_ kind: Kind) -> Features { trackSets[Int(kind.rawValue)] }
    private static let trackTable: [[Track]] = Kind.allCases.map { makeTracks($0) }
    private static let trackSets: [Features] = trackTable.map { $0.reduce(Features()) { $0.union($1.feature) } }

    private static func makeTracks(_ kind: Kind) -> [Track] {
        let built = startingFeatures(kind)
        func track(_ f: Features, _ name: String, _ first: (price: Int, note: String), _ two: (Int, String), _ three: (Int, String), tide: String) -> Track {
            Track(feature: f, name: name, builtIn: built.contains(f), steps: [first, two, three], tideNote: tide)
        }
        func shop(_ f: Features) -> (name: String, step: (price: Int, note: String)) {
            let line = kind.spec.shop.first { $0.feature == f }
            return (line?.name ?? "", (line?.price ?? 0, line?.note ?? ""))
        }
        switch kind {
        case .standard, .anvil:
            let anvil = kind == .anvil
            let armor = shop(.armor), gun = shop(.cannon), rockets = shop(.rockets), boost = shop(.boost), blade = shop(.sword)
            let a = Int(kind.spec.maxHealth)
            let salvo = anvil ? Mech.anvilSalvo : Mech.salvo
            return [
                track(.armor, armor.name, armor.step,
                      (anvil ? 6000 : 5000, "Plate over plate: \(grand(a * 5 / 4)) in all."),
                      (anvil ? 9000 : 7500, "\(grand(a * 3 / 2)) in all, and it seals itself: back a little every second once it has gone \(Int(Mech.sealAfter)) s unhit."),
                      tide: "\(grand(a * 9 / 5)) in all, sealing faster."),
                track(.cannon, gun.name, gun.step,
                      (anvil ? 4500 : 4000, anvil ? "Hotter bolts: 30% more damage." : "Hardened rounds: 30% more damage."),
                      (anvil ? 6500 : 6000, anvil ? "65% more damage, and the fists shed their heat a third faster." : "Depleted uranium: 65% more damage, and it runs a third cooler."),
                      tide: "Double the damage, cooler still."),
                track(.rockets, rockets.name, rockets.step,
                      (4000, "\(salvo + 2) rockets a salvo."),
                      (6000, "\(salvo + 4) a salvo, and loaded again 30% sooner."),
                      tide: "\(salvo + 6) a salvo, loaded quicker still."),
                track(.boost, boost.name, boost.step,
                      (2500, "Three charges."),
                      (4000, "Four charges, each back twice as fast."),
                      tide: "Five charges, back quicker still."),
                track(.sword, blade.name, blade.step,
                      (anvil ? 3000 : 3500, anvil ? "30% harder, out to 25 m." : "A longer blade: 30% more damage, 3 m more reach."),
                      (anvil ? 4500 : 5000, anvil ? "65% harder, out to 28 m." : "An arc edge: 65% more damage, 6 m more reach."),
                      tide: "Double the damage, 9 m more reach."),
            ]
        case .sylvara:
            return [
                track(.ultra, "SPECIAL ROUNDS", (8000, "MK-ULTRA round: on the ground, she kneels and fires her mind into an enemy mech, 12 s in control of it, SYLVARA left behind helpless. Again in 60 s."),
                      (6000, "MEND round: whatever mech it strikes, friend or foe, gets 10,000 armour back, past full into a shield. Again in \(Int(Mech.mendRest)) s."),
                      (9000, "SURGE round: electricity through an enemy, half of all its armour over 5 s, whoever it is. Again in \(Int(Mech.surgeRest)) s."),
                      tide: "Every round ready again in half the time."),
                track(.cannon, "SYLVARA RIFLE", (0, "A sniper that charges 2 s behind a laser: a 5-yard blast."),
                      (5000, "Charges in 1.6 s; 30% more damage."),
                      (7500, "Charges in 1.25 s; 65% more damage."),
                      tide: "Charges in 1 s; double the damage."),
                track(.boost, "SYLVARA WINGS", (0, "7 s in the air on a tank of fuel."),
                      (3500, "10 s in the air, refilled faster."),
                      (5500, "14 s in the air, refilled faster still."),
                      tide: "18 s in the air."),
                track(.armor, "SYLVARA ARMOR", (0, "3,000: fragile."),
                      (4000, "3,750 in all."),
                      (6000, "4,500 in all, and it seals itself once it has gone \(Int(Mech.sealAfter)) s unhit."),
                      tide: "5,400 in all, sealing faster."),
            ]
        case .cleric:
            let bubble = shop(.bubble)
            return [
                track(.bubble, bubble.name, bubble.step,
                      (8000, "Holds 30,000; heals 300 a second; 25 s."),
                      (12000, "Holds 40,000; heals 400 a second; 30 s; ready again in 45 s."),
                      tide: "Holds 52,000; heals 500 a second; 35 s."),
                track(.cannon, "GABRIEL SPEAR", (0, "Thrown through buildings and called back; jabs up close."),
                      (4000, "A two-move combo; 30% more damage; thrown again in 5.5 s."),
                      (6000, "A three-move combo; 65% more damage; thrown again in 4 s."),
                      tide: "Double the damage, ready again in 3 s."),
                track(.armor, "GABRIEL ARMOR", (0, "20,000: the toughest there is."),
                      (6000, "25,000 in all."),
                      (9000, "30,000 in all, and it seals itself once it has gone \(Int(Mech.sealAfter)) s unhit."),
                      tide: "36,000 in all, sealing faster."),
            ]
        case .phasm:
            let cloak = shop(.cloak), cluster = shop(.cluster)
            return [
                track(.cloak, cloak.name, cloak.step,
                      (3000, "Gone after 2 s still; its first shot out of it does 5x."),
                      (4500, "Gone after 1.2 s still; 6x."),
                      tide: "Gone after 0.6 s; 7x."),
                track(.cluster, cluster.name, cluster.step,
                      (4000, "Three carried, one back every 9 s."),
                      (6000, "Four carried, one back every 6 s."),
                      tide: "Five carried, one back every 5 s."),
                track(.cannon, "PHASM PISTOL", (0, "Six shots: a shotgun's spread, or a pistol's long reach (swap); fires as it reloads."),
                      (3000, "Seven shots, 30% more damage."),
                      (4500, "Eight shots, 65% more damage, reloaded in 2 s."),
                      tide: "Double the damage, reloaded in 1.6 s."),
                track(.boost, "PHASM BLINK", (0, "Into a rift and out 25 m on; again in 6 s."),
                      (2500, "Again in 4 s."),
                      (4000, "35 m, and again in 2.5 s."),
                      tide: "40 m, again in 1.8 s."),
                track(.armor, "PHASM ARMOR", (0, "Fragile: speed is its armor."),
                      (3500, "A quarter more armor."),
                      (5500, "Half as much again, and it seals itself once it has gone \(Int(Mech.sealAfter)) s unhit."),
                      tide: "80% more armor, sealing faster."),
            ]
        case .raijin:
            return [
                track(.cannon, "RAIJIN CORE", (0, "Damage to mechs charges the ring in its chest; charged, Melee heals it whole."),
                      (6000, "Or the charge fires a beam: 8 s, 400 every tenth of a second, through buildings."),
                      (9000, "The beam lasts 10 s."),
                      tide: "The beam lasts 12 s."),
                track(.combo, "RAIJIN COMBO", (0, "Three moves: down, a cut left, a cut right."),
                      (4500, "Four: down into a crouch."),
                      (7000, "Six: an upswing into the air, and a smash down."),
                      tide: "Six, harder."),
                track(.sword, "RAIJIN BLADE", (0, "A lightning katana."),
                      (4000, "30% more damage."),
                      (6000, "65% more damage."),
                      tide: "Double the damage."),
                track(.armor, "RAIJIN ARMOR", (0, "8,000: lean, cables bare."),
                      (5000, "10,000 in all: shoulder plates, a war mask."),
                      (7500, "12,000 in all, a full samurai's armour, and it seals itself once it has gone \(Int(Mech.sealAfter)) s unhit."),
                      tide: "14,400 in all, sealing faster."),
            ]
        case .seeker:
            let grasp = shop(.grasp)
            return [
                track(.grasp, grasp.name, grasp.step,
                      (7000, "Holds 10 s, out to 37 m; grows back in 35 s."),
                      (10000, "Holds 12 s, out to 41 m; grows back in 30 s."),
                      tide: "Holds 14 s, out to 45 m; grows back in 25 s."),
                track(.cannon, "SEEKER CLAW", (0, "Picks up the debris its fists make and pitches it: 2,200 where it lands."),
                      (4500, "Boulders 30% harder."),
                      (6500, "Boulders 65% harder."),
                      tide: "Double the damage."),
                track(.sword, "SEEKER FIST", (0, "A punch that breaks buildings in; a shove that brings small ones down whole."),
                      (4000, "Fist and shove 30% harder."),
                      (6000, "Fist and shove 65% harder."),
                      tide: "Double the damage."),
                track(.armor, "SEEKER ARMOR", (0, "20,000, and its vines grow back over the damage."),
                      (6000, "25,000 in all."),
                      (9000, "30,000 in all, and its metal seals itself too once it has gone \(Int(Mech.sealAfter)) s unhit."),
                      tide: "36,000 in all, sealing faster."),
            ]
        }
    }

    /// 15000 as "15,000".
    static func grand(_ n: Int) -> String {
        n >= 1000 ? "\(n / 1000),\(String(format: "%03d", n % 1000))" : "\(n)"
    }

    // MARK: what a mark does

    /// Armour that seals itself (Mk III and up) starts once it has gone this long unhit, a share of all of it each second.
    static let sealAfter: Float = 6
    static let sealRate: [Float] = [0, 0, 0, 0.008, 0.012]

    /// Each feature's mark now: what was bought, one higher on the tide (and every line of its kind at Mk I at least on
    /// it), 0 for one it doesn't have.
    func mark(_ f: Features) -> Int {
        let bought = features.contains(f) ? marks.of(f) : 0
        guard tide, Mech.trackFeatures(kind).contains(f) else { return bought }
        return Swift.min(bought + 1, Mech.tideMark)
    }
    /// Whether it has a feature to use: bought, come with, or lent it by the tide.
    func has(_ f: Features) -> Bool { mark(f) > 0 }

    /// The number for a feature's mark, of five: without it, then Mk I to Mk IV.
    private func at<T>(_ f: Features, _ byMark: [T]) -> T { byMark[Swift.min(Swift.max(mark(f), 0), byMark.count - 1)] }

    /// How much harder a weapon hits at its mark.
    static func power(_ mark: Int) -> Float { [1, 1, 1.3, 1.65, 2][Swift.min(Swift.max(mark, 0), 4)] }
    func power(_ f: Features) -> Float { Mech.power(mark(f)) }

    /// Its armour, all of it, at the armour's mark.
    var armorTop: Float {
        let k = mark(.armor)
        guard k > 0 else { return spec.baseHealth }
        return spec.maxHealth * at(.armor, [1, 1, 1.25, 1.5, 1.8])
    }

    /// The cannon's (and the ANVIL's plasma's) heat a shot, as a share of the first mark's.
    var heatScale: Float { at(.cannon, [1, 1, 1, 0.67, 0.55]) }
    /// Rockets a salvo, and how long the pod takes to load again.
    var salvoSize: Int { (isAnvil ? Mech.anvilSalvo : Mech.salvo) + 2 * Swift.max(mark(.rockets) - 1, 0) }
    var rocketLoadTime: Float { (isAnvil ? Mech.anvilRocketReload : Mech.rocketReload) * at(.rockets, [1, 1, 1, 0.7, 0.55]) }
    /// Dash charges and how long each takes to come back (the first mech's and the ANVIL's thrusters).
    var dashCharges: Float { spec.dashCharges > 0 ? spec.dashCharges + Float(Swift.max(mark(.boost) - 1, 0)) : spec.dashCharges }
    var dashRechargeTime: Float { spec.dashRecharge * at(.boost, [1, 1, 1, 0.5, 0.4]) }
    /// How much further the sword (the ANVIL's smash) reaches.
    var bladeReach: Float { at(.sword, [0, 0, 3, 6, 9]) }
    /// SYLVARA: how long its rifle charges, and how long its fuel lasts and takes to fill.
    var chargeTime: Float { Mech.chargeTime * at(.cannon, [1, 1, 0.8, 0.625, 0.5]) }
    /// Its special rounds (`SylvaraRounds.swift`), each mark a new kind: MK-Ultra, then the mend, then the surge; on the
    /// tide, all of them back in half the time. The MK-Ultra Shot: how long it holds a mech, and how long till it can again.
    var ultraTime: Float { 12 }
    var ultraRest: Float { 60 * roundWaits }
    var roundWaits: Float { at(.ultra, [1, 1, 1, 1, 0.5]) }
    var mendRest: Float { Mech.mendRest * roundWaits }
    var surgeRest: Float { Mech.surgeRest * roundWaits }
    var flightTime: Float { at(.boost, [Mech.flightTime, Mech.flightTime, 10, 14, 18]) }
    var flightRefill: Float { Mech.flightRefill * at(.boost, [1, 1, 0.8, 0.65, 0.55]) }
    /// GABRIEL's bubble: how much it holds, how much it heals a second, how long it stays up and how long till it can
    /// again. Its spear: how long till it can be thrown again.
    var bubbleHold: Float { at(.bubble, [Mech.bubbleHealth, Mech.bubbleHealth, 30000, 40000, 52000]) }
    var bubbleHealRate: Float { at(.bubble, [Mech.bubbleHeal, Mech.bubbleHeal, 300, 400, 500]) }
    var bubbleLasts: Float { at(.bubble, [Mech.bubbleTime, Mech.bubbleTime, 25, 30, 35]) }
    var bubbleRest: Float { at(.bubble, [Mech.bubbleCooldown, Mech.bubbleCooldown, Mech.bubbleCooldown, 45, 40]) }
    var spearRest: Float { at(.cannon, [Mech.spearCooldown, Mech.spearCooldown, 5.5, 4, 3]) }
    /// PHASM: how long it holds still to be gone, and how hard its first shot out hits; cluster grenades carried and
    /// how often one comes back; its pistol's reload; its blink's reach and rest.
    var cloakStill: Float { at(.cloak, [Mech.phasmStill, Mech.phasmStill, 2, 1.2, 0.6]) }
    var sneakTimes: Float { at(.cloak, [Mech.sneakAttack, Mech.sneakAttack, 5, 6, 7]) }
    var clusterCarry: Int { at(.cluster, [Mech.clusterCarry, Mech.clusterCarry, 3, 4, 5]) }
    var clusterEvery: Float { at(.cluster, [Mech.clusterEvery, Mech.clusterEvery, 9, 6, 5]) }
    /// The revolver's chambers: six, then seven and eight as it gets bigger; and how long each round takes to go in.
    var pistolRounds: Int { at(.cannon, [Mech.pistolShots, Mech.pistolShots, 7, 8, 8]) }
    var pistolRoundTime: Float { pistolReload / Float(pistolRounds) }
    var pistolReload: Float { at(.cannon, [Mech.pistolReload, Mech.pistolReload, Mech.pistolReload, 2, 1.6]) }
    var blinkReach: Float { at(.boost, [Mech.blinkReach, Mech.blinkReach, Mech.blinkReach, 35, 40]) }
    var blinkRest: Float { at(.boost, [Mech.blinkCooldown, Mech.blinkCooldown, 4, 2.5, 1.8]) }

    /// Its armour sealing itself (Mk III and up), once it has gone `sealAfter` unhit. On the host.
    func seal(_ dt: Float) {
        sinceHit += dt
        let rate = at(.armor, Mech.sealRate)
        guard rate > 0, sinceHit >= Mech.sealAfter, health > 0, health < maxHealth else { return }
        health = Swift.min(maxHealth, health + maxHealth * rate * dt)
    }
}

extension Game {
    // MARK: buying marks

    /// The next mark of a line a mech can be bought, if there is one: 1 for a feature not yet bought.
    func nextMark(_ m: Mech, _ f: Mech.Features) -> Int? {
        let bought = m.features.contains(f) ? m.marks.of(f) : 0
        return bought < Mech.topMark ? bought + 1 : nil
    }

    /// A line's next mark, as a station sells it: the price and what it does. Nil when it is all bought.
    func markOffer(_ m: Mech, _ t: Mech.Track) -> (mark: Int, price: Int, note: String)? {
        guard let next = nextMark(m, t.feature) else { return nil }
        let step = t.steps[next - 1]
        return (next, step.price, step.note)
    }

    /// The next mark of a feature put on: the feature itself at Mk I, else its mark up one. The armour put on whole at
    /// once (what it adds, added). On the host.
    func fitNextMark(_ m: Mech, _ f: Mech.Features) {
        let rounds = m.pistolRounds
        let top = m.maxHealth
        if m.features.contains(f) {
            m.marks.set(f, m.marks.of(f) + 1)
        } else {
            m.features.insert(f)
            m.marks.set(f, 1)
        }
        if f == .armor { m.health = Swift.max(m.health, Swift.min(m.maxHealth, m.health + Swift.max(0, m.maxHealth - top))) }
        // A shorter wait for the bubble, at once.
        if f == .bubble { m.bubbleCool = Swift.min(m.bubbleCool, Swift.max(0, m.bubbleRest - Mech.bubbleForm)) }
        // A bigger cylinder, its new chambers loaded.
        if f == .cannon, m.isPhasm { m.phasm.ammo += Swift.max(0, m.pistolRounds - rounds) }
        if f == .cluster, m.isPhasm { m.phasm.clusters = Swift.max(m.phasm.clusters, Swift.min(m.clusterCarry, m.phasm.clusters + 1)) }
    }
}
