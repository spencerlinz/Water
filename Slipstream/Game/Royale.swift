import Foundation
import simd

// Battle royale rules: squads drop from a ship crossing the map, loot what they land on, and fight while a ring
// closes in. The last squad with anyone standing wins. Movement (skydive included) lives in Movement.swift; the map
// supplies a `RoyaleLayout`.

/// A small deterministic random source, so a match laid out from one seed is the same on every machine.
struct SeededRandom {
    var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func float() -> Float { Float(next() >> 40) / Float(1 << 24) }
    mutating func range(_ a: Float, _ b: Float) -> Float { a + (b - a) * float() }
    mutating func int(_ n: Int) -> Int { n <= 0 ? 0 : Int(next() % UInt64(n)) }
}

enum LootType: Int, CaseIterable {
    case gun, lightAmmo, heavyAmmo, marksmanAmmo, plate1, plate2, plate3, patch, medpack, cell, battery, frag
    /// Banknotes: `count` is how many dollars. Walked over, they go straight into your money.
    case cash
    /// Rockets for the rocket launcher.
    case rockets
    /// A fallen soldier's dog tag: `count` is whose. Their squadmates pick it up by walking over it (it takes no space),
    /// and take it to a buy station to buy them back (`RoyaleBuyBack.swift`).
    case tag
    /// A flashbang, a smoke grenade and a mobile buy station, folded (`Inventory.swift`): one a space.
    case flash, smoke, station
    /// A death box: what someone carried when they fell, kept where they fell (`Game.dropKit`). `count` is whose. The
    /// things in it are loot like any other, with `LootItem.box` this one's index, and are taken from it in the inventory
    /// screen.
    case box
    /// 12-gauge shells for the shotguns.
    case shells

    var name: String {
        switch self {
        case .gun: return "Gun"
        case .lightAmmo: return "Light rounds"
        case .heavyAmmo: return "Heavy rounds"
        case .marksmanAmmo: return "Marksman rounds"
        case .plate1: return "Shield plate I"
        case .plate2: return "Shield plate II"
        case .plate3: return "Shield plate III"
        case .patch: return "Patch kit"
        case .medpack: return "Med pack"
        case .cell: return "Shield cell"
        case .battery: return "Shield pack"
        case .frag: return "Frag grenade"
        case .cash: return "Cash"
        case .rockets: return "Rockets"
        case .tag: return "Dog tag"
        case .flash: return "Flashbang"
        case .smoke: return "Smoke grenade"
        case .station: return "Mobile buy station"
        case .box: return "Death box"
        case .shells: return "Shotgun shells"
        }
    }

    var color: float4 {
        switch self {
        case .gun: return float4(0.9, 0.9, 0.9, 1)
        case .lightAmmo: return float4(0.95, 0.75, 0.3, 1)
        case .heavyAmmo: return float4(0.35, 0.85, 0.65, 1)
        case .marksmanAmmo: return float4(0.45, 0.55, 1, 1)
        case .plate1: return float4(0.85, 0.85, 0.85, 1)
        case .plate2: return float4(0.35, 0.65, 1, 1)
        case .plate3: return float4(0.75, 0.4, 1, 1)
        case .patch, .medpack: return float4(0.4, 1, 0.45, 1)
        case .cell, .battery: return float4(0.35, 0.7, 1, 1)
        case .frag: return float4(1, 0.5, 0.3, 1)
        case .cash: return float4(0.45, 0.95, 0.4, 1)
        case .rockets: return float4(1, 0.45, 0.25, 1)
        case .tag: return float4(1, 0.82, 0.35, 1)
        case .flash: return float4(0.95, 0.95, 0.75, 1)
        case .smoke: return float4(0.7, 0.75, 0.8, 1)
        case .station: return float4(0.45, 0.95, 0.4, 1)
        case .box: return float4(0.9, 0.75, 0.45, 1)
        case .shells: return float4(0.95, 0.3, 0.25, 1)
        }
    }

    /// Picked up by a bot just by walking over it, while there's room. Guns and plates need Use, so nobody swaps by
    /// accident; a death box is opened with Use.
    var walkOver: Bool { self != .gun && self != .plate1 && self != .plate2 && self != .plate3 && self != .box }

    /// What a person picks up just by walking over it: only a dog tag, which takes no space. Everything else they pick
    /// up with Use, as in Apex, so nothing goes in the bag (or the wallet) that they didn't choose.
    var walkedOverByPeople: Bool { self == .tag }
}

enum AmmoType: Int {
    case light = 0, heavy, marksman
    /// The rocket launcher's. (The grenade launcher fires the frags its carrier has: it has no rounds of its own.)
    case rocket
    /// The shotguns' 12-gauge shells.
    case shells

    static func of(_ k: WeaponKind) -> AmmoType {
        switch k {
        case .pistol, .smg, .heavyPistol, .frag: return .light
        // The FAL's 7.62 is a marksman's round, but a 20-round magazine on 12-round boxes would run dry by the second
        // fight: it takes the rifles' heavy rounds.
        case .rifle, .carbine, .machineGun, .fal: return .heavy
        // The .50's rounds are its own, in the gun (`WeaponKind.ownRounds`): this is only what its loot looks like.
        case .marksman, .fifty: return .marksman
        case .rocketLauncher, .grenadeLauncher: return .rocket
        case .pistolShotgun, .pumpShotgun, .autoShotgun: return .shells
        }
    }
    var loot: LootType { [LootType.lightAmmo, .heavyAmmo, .marksmanAmmo, .rockets, .shells][rawValue] }
    /// How much one box of it found on the ground holds. How much can be carried is the inventory's to say
    /// (`BagItem.perSpace`, `Bag.room`).
    var perBox: Int { [40, 36, 12, 2, 16][rawValue] }
    var item: BagItem { BagItem.of(self) }
}

/// The medical side of a soldier's kit: what they carry and what they're using.
enum Consumable: Int, CaseIterable {
    case patch = 0, medpack, cell, battery

    var loot: LootType { [LootType.patch, .medpack, .cell, .battery][rawValue] }
    var useTime: Float { [3.5, 7, 3, 5][rawValue] }
    var heals: Float { [25, 100, 0, 0][rawValue] }
    var shields: Float { [0, 0, 25, 100][rawValue] }
    var name: String { loot.name }
    var item: BagItem { BagItem.of(self) }
}

/// What a soldier carries in a royale match, on top of their guns.
struct RoyaleKit {
    /// Wearing the anti-mech suit (`Suit.swift`): bought at a station, worn until death, never dropped.
    var suit = false
    /// Everything carried in the twelve spaces (`Inventory.swift`): rounds, heals, grenades, a mobile station.
    var bag = Bag()
    /// Carrying a mobile buy station, folded, to plant (`RoyaleShop.swift`): one at a time, in a space.
    var mobileStation: Bool {
        get { bag.count(.station) > 0 }
        set { bag.set(.station, newValue ? 1 : 0) }
    }
    /// Rounds carried, by `AmmoType`: what the bag holds of each. Set, it is put in or taken out as far as the room goes.
    var ammo: [Int] {
        get { [bag.count(.lightAmmo), bag.count(.heavyAmmo), bag.count(.marksmanAmmo), bag.count(.rockets), bag.count(.shells)] }
        set { for (k, n) in newValue.prefix(5).enumerated() { bag.set(BagItem.of(AmmoType(rawValue: k)!), n) } }
    }
    /// Heals carried, by `Consumable`, likewise.
    var consumables: [Int] {
        get { [bag.count(.patch), bag.count(.medpack), bag.count(.cell), bag.count(.battery)] }
        set { for (k, n) in newValue.prefix(4).enumerated() { bag.set(BagItem.of(Consumable(rawValue: k)!), n) } }
    }
    /// On the host: what they have put down and not yet walked away from, by loot index. It isn't walked straight back up.
    var dropped: [Int] = []
    /// The best shield plate worn: 0 none, 1 to 3. The shield holds 25 points a level.
    var plate = 0
    var shield: Float = 0
    var maxShield: Float { Float(plate) * 25 }
    /// Healing under way: which, and how long it has been going.
    var using: Consumable?
    var useT: Float = 0
    /// Still aboard the dropship.
    var aboard = false
    /// Where they mean to land (bots), or nil.
    var dropTarget: float3?
    /// 1 for the last squad standing, and so on; 0 while still in it.
    var placement = 0
    var ringDamageTaken: Float = 0
    /// Knocked down: on the ground, crawling, no gun, until a squadmate gets them up or `bleed` runs out.
    var downed = false
    /// A downed soldier's own health: it drains by itself (`Royale.bleedTime` from full) and takes enemy fire.
    var bleed: Float = 0
    /// How far a squadmate has got reviving them, in seconds (`Royale.reviveTime` to finish), and who.
    var reviveT: Float = 0
    var reviver = -1
    /// Match time a squadmate last worked on the revive: it stops counting when they let go.
    var reviveTouched: Float = -1
    /// Who knocked them down, for the kill if they're finished off by the ring or bleeding out.
    var knockedBy = -1
    /// The downed squadmate this soldier is reviving, if any.
    var reviving = -1
    /// Mech Royale: the hex they are in, which its walls keep them in (`HexGame.swift`); -1 until worked out.
    var hex = -1
    /// The dog tags of fallen squadmates they carry, by soldier id: what buys those squadmates back.
    var tags: [Int] = []
}

/// Knockdowns and revives.
enum Royale {
    static let bleedTime: Float = 90
    static let reviveTime: Float = 5
    /// Health on getting back up.
    static let revivedHealth: Float = 30
    /// How close a squadmate must be to revive.
    static let reviveReach: Float = 2.2
    /// A downed soldier crawls at this share of crouch speed.
    static let crawl: Float = 0.5
}

extension WeaponDef {
    /// Damage to the body and the head's multiplier in a battle royale. Against full health and a full shield (175)
    /// a long gun takes about a second of steady hits, the SMG a little more up close; the marksman rifle takes three
    /// body shots. No gun kills with any one headshot. Strike's own modes keep `damage` and `headMultiplier`.
    var royale: (damage: Float, head: Float) {
        switch kind {
        case .pistol: return (11, 1.5)
        case .rifle: return (16, 1.75)
        case .carbine: return (14, 1.75)
        case .smg: return (11, 1.5)
        case .heavyPistol: return (36, 1.75)
        case .machineGun: return (13.5, 1.5)
        case .marksman: return (65, 1.75)
        // Six body shots through a full shield, about the time the automatic rifles take when paced, less sprayed;
        // three headshots.
        case .fal: return (23, 1.75)
        // The .50 goes through a full shield and kills (`FiftyCal.swift`): its own numbers everywhere.
        case .fifty: return (damage, headMultiplier)
        // A pellet's. Every pellet of the pump's: 100, through most of a full shield up close; the AUTO-12's 70 a pull,
        // the HOWDAH's 72 a barrel.
        case .pistolShotgun: return (8, 1.25)
        case .pumpShotgun: return (10, 1.25)
        case .autoShotgun: return (7, 1.25)
        case .frag: return (damage, headMultiplier)
        case .rocketLauncher, .grenadeLauncher: return (0, 1)
        }
    }
}

/// One thing lying on the ground.
struct LootItem {
    var type: LootType
    var gun: WeaponKind = .pistol
    /// What the gunsmith did to a gun lying here: it goes with the gun to whoever picks it up.
    var mods = GunMods()
    /// How many, for ammo, heals and grenades. For a shield plate, its charge: 1 (the default) is full, as plates
    /// are found on the ground and in what the fallen leave; a plate dropped for a better one keeps what it had.
    var count = 1
    var pos: float3
    var taken = false
    /// The death box it lies in (its index in the loot), or -1 for none: then it is taken from the box in the inventory
    /// screen, not walked over.
    var box = -1

    /// A shield plate's level, 1 to 3, or 0 for anything else.
    var plateLevel: Int { type == .plate1 ? 1 : type == .plate2 ? 2 : type == .plate3 ? 3 : 0 }
    /// The shield a plate gives whoever takes it.
    var plateCharge: Float { count >= 2 ? Swift.min(Float(count), Float(plateLevel) * 25) : Float(plateLevel) * 25 }
}

/// What a battle royale map adds to the common rules.
struct RoyaleRules {
    /// Multiplies every ring stage's wait and shrink: 3 is a match three times as long.
    var ringPace: Float = 1
    /// Buy stations besides the one at each named place: one on open ground every so many metres, or none at 0.
    var stationSpacing: Float = 0
    /// Groups of the map's own armed people, holding places round the map (`RoyaleNPC.swift`).
    var npcGroups = 0
    /// Mechs can be bought at a station and dropped from the sky (`Mech.swift`).
    var mechs = false

    static func of(_ id: MapID) -> RoyaleRules {
        switch id {
        case .austin: return RoyaleRules(ringPace: 3, stationSpacing: 520, npcGroups: 16, mechs: true)
        // Mech Killstreak: the same city's stations, nobody else's people and no ring (`MechKillstreak.swift`).
        case .austinKillstreak: return RoyaleRules(ringPace: 1, stationSpacing: 520, npcGroups: 0, mechs: true)
        // Downpour: its own stations, the sides' own hired guns (`Downpour.swift`).
        case .austinDownpour: return RoyaleRules(ringPace: 1, stationSpacing: 0, npcGroups: 0, mechs: true)
        default: return RoyaleRules()
        }
    }
}

struct RingStage {
    var wait: Float
    var shrink: Float
    var radius: Float
    var damage: Float
}

enum RoyalePhase {
    case dropship, live, ended
}

final class RoyaleState {
    var phase = RoyalePhase.dropship
    var time: Float = 0
    var rng: SeededRandom
    let seed: UInt64
    let layout: RoyaleLayout
    /// Where the buy stations stand, worked out from the map when the match starts.
    var stations: [BuyStation] = []
    /// Online, on the host: told of every change to the loot after the start, to pass on to everyone.
    var notify: ((NetEvent) -> Void)?

    // The ship: a straight run across the map at a constant height.
    var shipStart = float3.zero
    var shipEnd = float3.zero
    var shipSpeed: Float = 80
    var shipT: Float = 0
    var shipPos: float3 { shipStart + (shipEnd - shipStart) * Swift.min(shipT, 1) }
    var shipDir: float3 { normalize(shipEnd - shipStart) }
    var shipLength: Float { length(shipEnd - shipStart) }

    // The ring: it waits, then shrinks from (center, radius) to (nextCenter, nextRadius).
    var stages: [RingStage] = []
    var stage = 0
    var stageT: Float = 0
    var shrinking = false
    var center = float2.zero
    var radius: Float = 0
    var fromCenter = float2.zero
    var fromRadius: Float = 0
    var nextCenter = float2.zero
    var nextRadius: Float = 0
    var damage: Float = 1
    /// Multiplies every ring time: a quick match for tests.
    var pace: Float = 1

    var loot: [LootItem] = []
    /// How much of `loot` was scattered from the seed at the start, and which of those items have been picked from
    /// since. Everything else (`seededLoot` on) was dropped during the match. Someone joining part way builds the seed's
    /// loot and is sent the rest (`changedLoot`).
    var seededLoot = 0
    var touchedLoot = Set<Int>()
    /// The dog tags among the loot, by index: found without going through it all.
    var tagLoot: [Int] = []
    /// The items that are no longer as the seed left them, in order.
    var changedLoot: [Int] { touchedLoot.filter { $0 < seededLoot }.sorted() + Array(Swift.min(seededLoot, loot.count)..<loot.count) }
    /// Loot by 16 m square, so nearby items are found without looking at all of them.
    var lootGrid: [SIMD2<Int32>: [Int32]] = [:]
    static let lootCell: Float = 16
    /// The fastest the ring's edge moves, in metres a second.
    static let edgeSpeed: Float = 5.5

    var squadCount = 0
    var squadSize = 3
    /// Every soldier for themselves: squads of one.
    var solo: Bool { squadSize == 1 }
    /// Everyone in the match: `squadCount * squadSize`, less one for each of the last squads that is a duo.
    var players = 0
    var squadsLeft = 0
    var winnerSquad: Int?
    /// Squad by squad, the squad of whoever made the latest kill on it (or knocked that one down): once it is out, the
    /// squad that wiped it out. Kills nobody else is credited with (the ring, a fall, their own grenade, one of the
    /// map's own people) leave it as it was. The dead follow this from squad to squad (`RoyaleSpectate.swift`).
    var wipedBy: [Int: Int] = [:]
    var endedAt: Float = 0
    var log: [String] = []
    /// Where bots can go: built once per map and kept across matches.
    var nav: RoyaleNav?
    /// Where a mech can go, for bots piloting one, on a map that has them.
    var mechNav: RoyaleNav?
    weak var navWorld: World?
    /// Path searches left this step: they're the dearest thing bots do.
    var searchesLeft = 1
    /// The fine map round a bot, shared: each bot lays it out afresh when it needs it, a few a frame at most.
    let local = LocalNav()
    /// Loot no bot can get to from the ground, found out by one of them.
    var unreachable: Set<Int> = []
    var localLeft = 2
    var statsLootGiveUps = 0
    /// The longest any bot has wanted a search for a way and waited for its turn (`BotBrain.royaleSteer`), seconds.
    var statsSearchWait: Float = 0
    var statsKnocks = 0
    var statsRevives = 0
    var statsBledOut = 0
    var statsLootTrips = 0
    /// What was bought at stations, by item, for the headless report.
    var statsBought: [RoyaleShopItem: Int] = [:]
    /// Who died when, how, and where: for the headless report.
    var deaths: [(id: Int, time: Float, cause: String, at: float3)] = []
    /// Mech Royale's board and clock, in place of the one ring (`HexRoyale.swift`).
    var hexes: HexState?
    /// Zombie mode's waves, in place of the ring and the other squads (`Zombies.swift`).
    var zombies: ZombieState?
    /// Mech Killstreak's streaks and comebacks, in Mech Killstreak (`MechKillstreak.swift`).
    var killstreak: KillstreakState?
    /// Downpour's score, meters and river, in Downpour (`Downpour.swift`).
    var downpour: DownpourState?

    init(layout: RoyaleLayout, seed: UInt64) {
        self.layout = layout
        self.seed = seed
        rng = SeededRandom(seed: seed)
    }

    func timeToNextEvent() -> Float {
        if let hx = hexes { return hx.timeLeft }
        guard stage < stages.count else { return 0 }
        let s = stages[stage]
        return (shrinking ? s.shrink : s.wait) * pace - stageT
    }

    func addLoot(_ item: LootItem) {
        let i = Int32(loot.count)
        if item.type == .tag { tagLoot.append(Int(i)) }
        loot.append(item)
        lootGrid[RoyaleState.key(item.pos), default: []].append(i)
        notify?(.lootAdd(index: UInt32(i), type: UInt8(item.type.rawValue), gun: UInt8(item.gun.rawValue), count: UInt16(clamping: item.count), pos: item.pos,
                         mods: item.mods.packed, box: Int32(clamping: item.box)))
    }

    static func key(_ p: float3) -> SIMD2<Int32> {
        SIMD2(Int32((p.x / lootCell).rounded(.down)), Int32((p.z / lootCell).rounded(.down)))
    }

    /// Every item still lying within `r` of `p`.
    func eachLoot(near p: float3, within r: Float, _ body: (Int) -> Void) {
        let a = RoyaleState.key(p - float3(r, 0, r)), b = RoyaleState.key(p + float3(r, 0, r))
        for z in a.y...b.y {
            for x in a.x...b.x {
                guard let list = lootGrid[SIMD2(x, z)] else { continue }
                for i in list where !loot[Int(i)].taken && length_squared(loot[Int(i)].pos - p) <= r * r { body(Int(i)) }
            }
        }
    }

    /// Seconds until the closing ring's edge reaches a point, for someone standing there: 0 if outside already, and
    /// infinity if it never will this stage (the point is inside the circle it's closing to).
    func edgeArrival(_ p: float2) -> Float {
        if let hx = hexes { return hx.edgeArrival(p) }
        guard stage < stages.count else { return outside(float3(p.x, 0, p.y)) ? 0 : .infinity }
        let s = stages[stage]
        let c0 = shrinking ? fromCenter : center, r0 = shrinking ? fromRadius : radius
        let travel = r0 - nextRadius + length(nextCenter - c0)
        let dur = (shrinking ? s.shrink : Swift.max(s.shrink, travel / RoyaleState.edgeSpeed)) * pace
        let waitLeft = shrinking ? 0 : Swift.max(0, s.wait * pace - stageT)
        let t0 = shrinking ? Swift.min(1, stageT / Swift.max(dur, 0.01)) : 0
        if length(p - center) > radius { return 0 }
        var t = t0
        while t < 1 {
            t = Swift.min(1, t + 0.02)
            let c = c0 + (nextCenter - c0) * t, r = r0 + (nextRadius - r0) * t
            if length(p - c) > r { return waitLeft + (t - t0) * dur }
        }
        return .infinity
    }

    /// Whether a point is outside the ring (in x/z). In Mech Royale, its hex's ring (`HexState.outside`).
    func outside(_ p: float3) -> Bool {
        if let hx = hexes { return hx.outside(float2(p.x, p.z)) }
        return length(float2(p.x, p.z) - center) > radius
    }

    /// Whether someone in hex `home` can get to `p` without crossing a hex wall that stands: always, off Mech Royale.
    func within(_ home: Int, _ p: float3) -> Bool {
        guard let hx = hexes, home >= 0 else { return true }
        guard let h = hx.board.hex(at: float2(p.x, p.z)) else { return false }
        return h == home || hx.passable(from: home, to: h)
    }

    /// Where someone at `p` should be making for to stay ahead of the ring: the next circle; in Mech Royale, their own
    /// hex's, or in the move, the way into the next hex (`HexState.safeCircle`).
    func safeCircle(_ p: float2) -> GroundCircle {
        if let hx = hexes { return hx.safeCircle(p) }
        return GroundCircle(c: nextCenter, r: nextRadius)
    }
}

extension Game {
    var isRoyale: Bool { mode == .royale }

    /// The banner as a royale match ends: the last squad standing, or solo the last one.
    func showRoyaleResult(_ r: RoyaleState, winner: Int, me: Soldier, placement: Int) {
        let mine = winner == me.squad
        if r.solo {
            let name = soldiers.first { $0.squad == winner }?.name ?? "Someone"
            banner = mine ? "LAST ONE STANDING" : "\(name.uppercased()) WINS"
            bannerSub = mine ? "You won the match" : "You finished #\(placement)"
        } else {
            banner = mine ? "LAST SQUAD STANDING" : "SQUAD \(winner + 1) WINS"
            bannerSub = mine ? "Your squad won the match" : "Your squad finished #\(placement)"
        }
        bannerColor = mine ? float4(1, 0.85, 0.3, 1) : float4(0.9, 0.9, 0.9, 1)
        if mine { onSound?(.announce(r.solo ? .victorySolo : .victory)) }
    }

    /// Someone playing, here or over the network, rather than a bot.
    func isHuman(_ s: Soldier) -> Bool { (s.isPlayer && !playerAutopilot) || s.remoteControlled }

    /// Whether two soldiers are on opposite sides: other squads in a royale match, the other team otherwise.
    @inline(__always) func isEnemy(_ a: Soldier, _ b: Soldier) -> Bool {
        // (In Downpour the hired guns are each side's own, and fight the other side's: `Downpour.swift`.)
        mode == .royale ? a.squad != b.squad && (!(a.npc && b.npc) || map.id == .austinDownpour) && !a.captive && !b.captive : a.team != b.team
    }

    // MARK: setup

    /// Fills the map with squads of bots and the player, `squads` squads of `size`. The player leads squad 0.
    /// With `players`, as many squads as that takes instead, the last few one short so the count comes out exact
    /// (100 in threes: 32 squads of three and 2 duos).
    func setupRoyale(player character: PlayableCharacter, name: String = "You", squads squadsAsked: Int = 10, size: Int = 3,
                     players: Int? = nil, seed: UInt64 = UInt64(Date().timeIntervalSince1970), pace: Float = 1, skill botSkill: Float = 0.6) {
        guard let layout = map.royale else { return }
        // Every wall whole again and every car where it was parked, before anything is worked out from the world.
        resetDestruction()
        let squads = players.map { ($0 + size - 1) / size } ?? squadsAsked
        let total = players ?? squads * size
        let short = squads * size - total

        soldiers.removeAll()
        characterIDs.removeAll()
        let state = RoyaleState(layout: layout, seed: seed)
        state.squadCount = squads
        state.squadSize = size
        state.players = total
        state.pace = pace
        var area = layout.playable
        area.min -= float3(200, 0, 200)
        area.max += float3(200, 0, 200)
        if let old = royale, old.layout.playable.min == layout.playable.min, old.layout.playable.max == layout.playable.max, old.nav != nil, old.navWorld === world {
            state.nav = old.nav
            state.mechNav = old.mechNav
        } else {
            let t0 = Date()
            state.nav = RoyaleNav(world: world, area: area)
            state.log.append(String(format: "navigation grid built in %.2f s", Date().timeIntervalSince(t0)))
        }
        if royaleRules.mechs && state.mechNav == nil {
            let t0 = Date()
            state.mechNav = RoyaleNav(world: world, area: area, forMechs: true)
            state.log.append(String(format: "mech navigation grid built in %.2f s", Date().timeIntervalSince(t0)))
        }
        state.navWorld = world
        royale = state
        // Where a building comes down (or is put back for a new match), the bots' maps are worked out again there.
        rubbleChanged = { [weak self] r in
            guard let self, let st = self.royale else { return }
            st.nav?.refresh(world: self.world, region: r)
            st.mechNav?.refresh(world: self.world, region: r)
        }
        let looks = CharacterRoster.all
        var names = BotNames.attackers + BotNames.defenders
        for i in names.indices.reversed() {
            let j = state.rng.int(i + 1)
            names.swapAt(i, j)
        }
        var nameIndex = 0
        for sq in 0..<squads {
            for m in 0..<(sq >= squads - short ? size - 1 : size) {
                let isPlayer = sq == 0 && m == 0
                let look: PlayableCharacter = isPlayer ? character : looks[(sq * size + m + 3) % looks.count]
                var botName = names[nameIndex % names.count]
                if nameIndex >= names.count { botName += " \(nameIndex / names.count + 1)" }
                if !isPlayer { nameIndex += 1 }
                let s = Soldier(id: soldiers.count, name: isPlayer ? name : botName, team: look.team, isPlayer: isPlayer)
                s.squad = sq
                s.skill = Swift.min(1, Swift.max(0.15, botSkill + state.rng.range(-0.2, 0.2)))
                // Its three skills, each round its skill, a little either way: from a die of its own (by its place in
                // the match), so the match's own draws come out as they always have.
                var die = SplitMix(UInt64(s.id) &* 0x9E37_79B9_7F4A_7C15 &+ 0x5151)
                s.botSkills = BotSkills.around(s.skill) { die.range(-0.25, 0.25) }
                s.brain = BotBrain(soldier: s)
                if isPlayer {
                    player = s
                    s.weaponSkins = Game.cleanSkins(playerSkins)
                }
                soldiers.append(s)
                characterIDs.append(look.id)
            }
        }
        startRoyale()
    }

    func startRoyale() {
        guard let r = royale else { return }
        resetDestruction()
        matchSerial += 1
        let L = r.layout
        r.phase = .dropship
        r.time = 0
        matchOver = false
        resultsTime = 0
        phase = .live
        // Nothing left over from a match before (the game master goes on from a team match): its banner said who won.
        banner = ""
        royaleNotice = nil
        highlights.removeAll()
        killFeed.removeAll()
        worldWeapons.removeAll()
        worldWeaponRevision &+= 1
        thrownGrenades.removeAll()
        clearSmokes()

        // The ring starts round the whole playable square.
        let lo = float2(L.playable.min.x, L.playable.min.z), hi = float2(L.playable.max.x, L.playable.max.z)
        let half = (hi - lo) * 0.5
        r.center = lo + half
        // Round the playable square's sides: its far corners are wild hills, outside from the start.
        r.radius = Swift.max(half.x, half.y) * 1.03
        r.fromCenter = r.center
        r.fromRadius = r.radius
        let side = Swift.min(half.x, half.y) * 2
        // Radii as fractions of the map's side, so a smaller test map gets a proportionate ring.
        let plan: [(Float, Float, Float, Float)] = [
            (95, 70, 0.42, 2), (60, 55, 0.26, 4), (50, 45, 0.16, 6), (40, 40, 0.095, 10),
            (35, 35, 0.05, 15), (30, 30, 0.022, 22), (25, 30, 0, 30),
        ]
        // A map can ask for a slower ring: Austin's is three times as long, half an hour from the drop to the end.
        let slow = royaleRules.ringPace
        r.stages = plan.map { RingStage(wait: $0.0 * slow, shrink: $0.1 * slow, radius: $0.2 * side, damage: $0.3) }
        r.stage = 0
        r.stageT = 0
        r.shrinking = false
        r.damage = 1
        pickNextRing(r)
        clearHexes(r)

        // The ship crosses at a random heading, off-centre by up to a quarter of the map.
        let a = r.rng.range(0, 2 * .pi)
        let dir = float2(cos(a), sin(a))
        let off = float2(-dir.y, dir.x) * r.rng.range(-0.25, 0.25) * side
        let reach = length(half) + 150
        let mid = r.center + off
        r.shipStart = float3(mid.x - dir.x * reach, L.dropHeight, mid.y - dir.y * reach)
        r.shipEnd = float3(mid.x + dir.x * reach, L.dropHeight, mid.y + dir.y * reach)
        r.shipT = 0

        // Mech Killstreak: everyone is in a mech the whole match, so nothing lies about (and none is built from the seed).
        // Downpour: everyone comes in armed, and buys the rest.
        if killstreakMode || downpourMode { r.loot.removeAll(); r.lootGrid.removeAll() } else { scatterLoot(r) }
        r.seededLoot = r.loot.count
        r.touchedLoot.removeAll()
        if downpourMode { placeDownpourStations(r) } else { placeBuyStations(r) }

        // Everyone boards with a sidearm and one magazine.
        r.squadsLeft = r.squadCount
        r.winnerSquad = nil
        r.wipedBy.removeAll()
        for s in soldiers {
            s.alive = true
            s.health = 100
            s.armor = 0
            s.kills = 0
            s.deaths = 0
            s.matchKills = 0
            s.matchDamage = 0
            // Everyone starts with the same; the rest is earned in the match.
            s.money = Royale.startMoney
            s.bank = nil
            s.matchHeadshots = 0
            s.primary = nil
            s.launcher = nil
            s.mods = [GunMods(), GunMods(), GunMods()]
            s.grenades = 0
            s.flashbangs = 0
            // They land with the knife and nothing else (`Knife.swift`): every gun is found.
            s.sidearm = .pistol
            s.hasSidearm = false
            s.slot = 1
            s.mag = [0, 0, 0]
            s.reserve = [0, 0, 0]
            s.kit = RoyaleKit()
            s.kit.ammo[AmmoType.light.rawValue] = 24
            s.kit.aboard = !s.npc
            s.mechID = nil
            s.pos = r.shipPos
            s.vel = .zero
            s.yaw = atan2(-r.shipDir.x, -r.shipDir.z)
            s.pitch = -0.3
            s.brain?.reset()
        }
        mechs.removeAll()
        skyCallouts.removeAll()
        skySeen.removeAll()
        emptySuits.removeAll()
        plasmaMarks.removeAll()
        // Zombie mode: the dead's pool in place of the map's people, and the squad on the ground at the lodge.
        r.killstreak = nil
        r.downpour = nil
        if zombieMode {
            placeZombies(r)
            startZombies(r)
        } else if killstreakMode {
            // Mech Killstreak: everyone in their mech at once, squads spread over the city (`MechKillstreak.swift`).
            r.zombies = nil
            startKillstreak(r)
        } else if downpourMode {
            // Downpour: two sides on foot at their own ends, their hired guns with them (`Downpour.swift`).
            r.zombies = nil
            startDownpour(r)
        } else {
            r.zombies = nil
            placeNPCs(r)
        }
        // Mech Royale: the board instead of the ship, everyone over their own hex.
        if r.zombies != nil || r.killstreak != nil || r.downpour != nil {
            // (No ship: the squad starts on the ground, or every squad in its mechs.)
        } else if royaleHexes, map.royale != nil {
            setupHexes(r)
            for s in soldiers where !s.npc { s.money = HexRules.startMoney }
            if role != .client, let hx = r.hexes { hexDrop(r, hx) }
        } else {
            planDrops(r)
        }
        r.log.append("ship from (\(Int(r.shipStart.x)), \(Int(r.shipStart.z))) to (\(Int(r.shipEnd.x)), \(Int(r.shipEnd.z))), \(r.loot.count) loot")
    }

    private func pickNextRing(_ r: RoyaleState) {
        guard r.stage < r.stages.count else { return }
        let next = r.stages[r.stage].radius
        let room = Swift.max(0, r.radius - next)
        // The next circle lies wholly inside this one, and on land inside the playable square.
        let L = r.layout.playable
        for _ in 0..<12 {
            let a = r.rng.range(0, 2 * .pi)
            let d = sqrt(r.rng.float()) * room * 0.85
            let c = r.center + float2(cos(a), sin(a)) * d
            let inside = c.x > L.min.x + next * 0.3 && c.x < L.max.x - next * 0.3 && c.y > L.min.z + next * 0.3 && c.y < L.max.z - next * 0.3
            let dry = world.waterLevel(c.x, c.y) == nil
            r.nextCenter = c
            if inside && (dry || next > 400) { break }
        }
        r.nextRadius = next
    }

    /// Puts loot on the map's spots. Inside, every floor of every building (and a roof you can get onto) has two guns,
    /// each with a box of its rounds, and plenty besides: heals, shield cells and packs, plates, grenades and ammo,
    /// with nothing left bare. A floor with too few spots for that has the rest set down beside the ones it has.
    /// Outdoors, most spots have something. Better gear at hot places.
    ///
    /// Clients build the same loot from the same seed, so everything here goes in a fixed order.
    private func scatterLoot(_ r: RoyaleState) {
        r.loot.removeAll()
        r.lootGrid.removeAll()
        let longGuns: [WeaponKind] = [.smg, .rifle, .carbine, .smg, .rifle, .carbine, .marksman, .machineGun, .fal, .pumpShotgun, .autoShotgun]
        // Everyone lands with only the knife: the P9 is the handgun most often found.
        let handguns: [WeaponKind] = [.pistol, .pistol, .heavyPistol, .pistolShotgun]

        // Every few marksman rifles, a .50 in its place, with no box of rounds: it has its own (`FiftyCal.lootEvery`).
        var marksmen = 0
        func gun(at p: float3, tier: Int) {
            var item = LootItem(type: .gun, pos: p)
            // Better places have fewer handguns.
            item.gun = r.rng.float() < 0.8 + 0.05 * Float(tier) ? longGuns[r.rng.int(longGuns.count)] : handguns[r.rng.int(handguns.count)]
            if item.gun == .marksman {
                marksmen += 1
                if marksmen % FiftyCal.lootEvery == 2 { item.gun = .fifty }
            }
            r.addLoot(item)
            if item.gun.ownRounds { return }
            let ammo = AmmoType.of(item.gun)
            r.addLoot(LootItem(type: ammo.loot, count: ammo.perBox, pos: p + float3(0.45, 0, 0.2)))
        }
        func supplies(at p: float3, tier: Int) {
            var item = LootItem(type: .patch, pos: p)
            let roll = r.rng.float()
            switch roll {
            case ..<0.26:
                let t = [AmmoType.light, .heavy, .heavy, .light, .marksman, .shells][r.rng.int(6)]
                item.type = t.loot
                item.count = t.perBox
            case ..<0.42:
                let tierRoll = r.rng.float() + Float(tier) * 0.18
                item.type = tierRoll > 1.0 ? .plate3 : tierRoll > 0.62 ? .plate2 : .plate1
            case ..<0.7:
                item.type = [LootType.patch, .cell, .medpack, .cell, .patch, .battery][r.rng.int(6)]
            default:
                // A frag or two, a flashbang or, the top of the roll, a smoke (`Smoke.swift`): one draw however it
                // goes, so the rest of the match's loot is laid out as it was.
                let n = 1 + r.rng.int(3)
                if roll >= 0.92 {
                    item.type = .smoke
                    item.count = 1
                } else {
                    item.type = n == 3 ? .flash : .frag
                    item.count = n == 3 ? 1 : n
                }
            }
            r.addLoot(item)
        }
        /// Somewhere clear beside a spot, on the same floor: tried at a few angles and distances.
        func beside(_ p: float3) -> float3? {
            let start = r.rng.range(0, 2 * .pi)
            for k in 0..<10 {
                let a = start + Float(k) * 2.4, d: Float = 0.9 + Float(k % 3) * 0.45
                let q = p + float3(cos(a) * d, 0, sin(a) * d)
                guard !world.overlaps(AABB(min: q + float3(-0.3, 0.12, -0.3), max: q + float3(0.3, 1.0, 0.3))) else { continue }
                let ground = world.groundHeight(at: q + float3(0, 0.3, 0), radius: 0.2)
                guard abs(ground - p.y) < 0.2 else { continue }
                return float3(q.x, ground + 0.05, q.z)
            }
            return nil
        }

        // Group the indoor spots by building and floor, in the order the city made them.
        var floors: [[Int]] = []
        var floorOf: [SIMD2<Int32>: Int] = [:]
        for (i, spot) in r.layout.loot.enumerated() {
            if spot.building < 0 {
                // Outdoors: most spots have something; a gun on about one in four.
                if r.rng.float() > 0.75 + 0.08 * Float(spot.tier) { continue }
                // (Zombie mode: no guns lying about, only what the dead leave: `zombieDown`.)
                if r.rng.float() < 0.25 && !zombieMode { gun(at: spot.position, tier: spot.tier) } else { supplies(at: spot.position, tier: spot.tier) }
                continue
            }
            let key = SIMD2(spot.building, Int32(spot.floor))
            if let f = floorOf[key] {
                floors[f].append(i)
            } else {
                floorOf[key] = floors.count
                floors.append([i])
            }
        }
        for list in floors {
            let spots = list.map { r.layout.loot[$0] }
            let tier = spots.map(\.tier).max() ?? 0
            // Two guns, then supplies on every other spot; at least two lots of supplies besides, set down next to
            // the spots there are when there aren't enough.
            var places = spots.map(\.position)
            var k = 0
            while places.count < 4 + (tier >= 2 ? 1 : 0) && k < 12 {
                if let q = beside(spots[k % spots.count].position) { places.append(q) }
                k += 1
            }
            for (j, p) in places.enumerated() {
                if j < 2 && !zombieMode { gun(at: p, tier: tier) } else { supplies(at: p, tier: tier) }
            }
            // On a map with mechs, something to fight them with: now and then a launcher, and rockets.
            if royaleRules.mechs {
                let roll = r.rng.float()
                if roll < 0.035 + 0.015 * Float(tier), let q = beside(spots[0].position) {
                    r.addLoot(LootItem(type: .gun, gun: .rocketLauncher, pos: q))
                    r.addLoot(LootItem(type: .rockets, count: 2, pos: q + float3(0.5, 0, 0.3)))
                } else if roll < 0.075 + 0.025 * Float(tier) {
                    // Where a grenade launcher once lay: it is retired (`Archive/grenade-launcher`). The draw is still made,
                    // so the rest of the loot lies as it did.
                    _ = beside(spots[0].position)
                } else if roll < 0.14 + 0.03 * Float(tier), let q = beside(spots[spots.count - 1].position) {
                    r.addLoot(LootItem(type: .rockets, count: 2, pos: q))
                }
            }
            // Grenades on most floors besides, a few to a box.
            if r.rng.float() < 0.55 + 0.1 * Float(tier), let q = beside(spots[spots.count - 1].position) {
                r.addLoot(LootItem(type: .frag, count: 2 + r.rng.int(3), pos: q))
            }
            // Cash on some floors, more of it and more often at the busier places.
            if r.rng.float() < 0.12 + 0.06 * Float(tier), let q = beside(spots[0].position) {
                r.addLoot(LootItem(type: .cash, count: royaleHexes && !zombieMode && !killstreakMode ? HexRules.cashFound : (1 + r.rng.int(4)) * 50 + 50 * tier, pos: q))
            }
        }
    }

    /// Each bot squad picks a place to land; the player's squadmates go wherever the player goes.
    ///
    /// Bots land spread out over the first ring: the squads are placed one at a time, each on the building (a loot
    /// spot indoors) inside the first ring and in gliding reach of the ship that is furthest from every squad already
    /// placed, with a little pull toward hot places and guns so the big names aren't left empty.
    private func planDrops(_ r: RoyaleState) {
        let ring = r.nextRadius > 1 ? (center: r.nextCenter, radius: r.nextRadius) : (center: r.center, radius: r.radius)
        let pois = r.layout.pois
        func heat(_ p: float3) -> Float {
            var h: Float = 0
            for poi in pois where length(float2(p.x - poi.center.x, p.z - poi.center.z)) < poi.radius {
                h = Swift.max(h, Float(poi.tier))
            }
            return h
        }
        // Candidates: buildings' loot spots, inside the ring with a margin, in reach of the ship, a few thousand.
        var candidates: [float3] = []
        var heats: [Float] = []
        let spots = r.layout.loot
        let step = Swift.max(1, spots.count / 6000)
        var i = r.rng.int(step)
        while i < spots.count {
            let spot = spots[i]
            i += step
            let p = spot.position
            guard spot.building >= 0 else { continue }
            guard length(float2(p.x, p.z) - ring.center) < ring.radius * 0.85, distanceFromShipLine(r, p) < 1300 else { continue }
            candidates.append(p)
            heats.append(heat(p))
        }
        if candidates.isEmpty {
            // Nothing indoors in reach: the named places, as before.
            candidates = pois.map(\.center)
            heats = pois.map { Float($0.tier) }
        }
        guard !candidates.isEmpty else { return }
        var nearest = [Float](repeating: 1e9, count: candidates.count)
        for sq in 0..<r.squadCount where !soldiers.contains(where: { $0.squad == sq && isHuman($0) }) {
            var best = 0
            var bestScore = -Float.greatestFiniteMagnitude
            for k in candidates.indices {
                // Distance to the nearest squad already placed decides; a hot place counts for up to a quarter more.
                let spread = Swift.min(nearest[k], ring.radius)
                let score = spread * (1 + heats[k] * 0.12) + r.rng.float() * 10
                if score > bestScore {
                    bestScore = score
                    best = k
                }
            }
            let at = candidates[best]
            for k in candidates.indices { nearest[k] = Swift.min(nearest[k], length(candidates[k] - at)) }
            for s in soldiers where s.squad == sq {
                let spread = float3(Float(s.id % 3) - 1, 0, Float((s.id / 3) % 3) - 1) * 9
                s.kit.dropTarget = at + spread
            }
        }
    }

    private func distanceFromShipLine(_ r: RoyaleState, _ p: float3) -> Float {
        let a = float2(r.shipStart.x, r.shipStart.z), b = float2(r.shipEnd.x, r.shipEnd.z), q = float2(p.x, p.z)
        let t = simd_clamp(dot(q - a, b - a) / length_squared(b - a), 0, 1)
        return length(q - (a + (b - a) * t))
    }

    // MARK: each frame

    func updateRoyale(dt: Float) {
        guard let r = royale else { return }
        r.time += dt
        r.searchesLeft = 1
        r.localLeft = 3
        switch r.phase {
        case .dropship:
            r.shipT += dt * r.shipSpeed / r.shipLength
            let aboard = soldiers.filter { $0.kit.aboard }
            for s in aboard {
                s.pos = r.shipPos
                s.vel = r.shipDir * r.shipSpeed
            }
            // Bots leave when the ship is as close to their target as it will get.
            for s in aboard where !s.isPlayer || playerAutopilot {
                if shouldBotJump(s, r) { leaveShip(s, r) }
            }
            if r.shipT >= 1 {
                for s in soldiers where s.kit.aboard { leaveShip(s, r) }
            }
            if !soldiers.contains(where: { $0.kit.aboard }) { r.phase = .live }
            advanceRing(r, dt: dt)
        case .live:
            if r.shipT < 1 { r.shipT += dt * r.shipSpeed / r.shipLength }
            updateMechs(dt: dt)
            if let z = r.zombies {
                updateZombies(r, z, dt: dt)
                zombieNoise(z, dt: dt)
            } else if let hx = r.hexes {
                updateHexes(r, hx, dt: dt)
            } else if let k = r.killstreak {
                updateKillstreak(r, k, dt: dt)
            } else if let d = r.downpour {
                updateDownpour(r, d, dt: dt)
            } else {
                advanceRing(r, dt: dt)
            }
            if r.zombies == nil && r.killstreak == nil { ringDamage(r, dt: dt) }
            updateDowned(r, dt: dt)
        case .ended:
            if r.shipT < 1 { r.shipT += dt * r.shipSpeed / r.shipLength }
            resultsTime += 0
        }
    }

    private func shouldBotJump(_ s: Soldier, _ r: RoyaleState) -> Bool {
        // A person's squadmates jump with them.
        let people = soldiers.filter { $0.squad == s.squad && isHuman($0) }
        if !people.isEmpty { return people.contains { !$0.kit.aboard } }
        guard let t = s.kit.dropTarget else { return r.shipT > 0.5 }
        let ahead = dot(float2(t.x - s.pos.x, t.z - s.pos.z), float2(r.shipDir.x, r.shipDir.z))
        return ahead < 60 + Float(s.id % 3) * 4
    }

    /// Off the ship and into a skydive, with the ship's speed.
    func leaveShip(_ s: Soldier, _ r: RoyaleState) {
        guard s.kit.aboard else { return }
        s.kit.aboard = false
        // Off the end of the lowered ramp: behind the hold and well under the tail, clear of the airframe.
        let right = float3(-r.shipDir.z, 0, r.shipDir.x)
        s.pos = r.shipPos - r.shipDir * 11 - float3(0, 3.6, 0) + right * (Float(s.id % 3) - 1) * 1.2
        beginSkydive(s, velocity: r.shipDir * r.shipSpeed * 0.6)
        if isHuman(s) {
            // Squadmates follow the player down.
            for m in soldiers where m.squad == s.squad && m !== s {
                m.kit.dropTarget = nil
            }
        }
    }

    /// The player asked to jump out.
    func playerJump() {
        guard let r = royale, r.phase == .dropship, player.kit.aboard else { return }
        leaveShip(player, r)
    }

    private func advanceRing(_ r: RoyaleState, dt: Float) {
        guard r.stage < r.stages.count else { return }
        r.stageT += dt
        let s = r.stages[r.stage]
        if !r.shrinking {
            if r.stageT >= s.wait * r.pace {
                r.shrinking = true
                r.stageT = 0
                r.fromCenter = r.center
                r.fromRadius = r.radius
                // The edge never moves faster than a soldier can run (sprint is 7.2 m/s): a ring that has further to
                // go takes longer about it.
                let travel = r.fromRadius - r.nextRadius + length(r.nextCenter - r.fromCenter)
                r.stages[r.stage].shrink = Swift.max(s.shrink, travel / (RoyaleState.edgeSpeed * r.pace))
                r.log.append(String(format: "%.0fs: ring %d closing to %.0f m", r.time, r.stage + 1, r.nextRadius))
            }
        } else {
            let t = saturate(r.stageT / (s.shrink * r.pace))
            r.center = r.fromCenter + (r.nextCenter - r.fromCenter) * t
            r.radius = r.fromRadius + (r.nextRadius - r.fromRadius) * t
            r.damage = s.damage
            if t >= 1 {
                r.shrinking = false
                r.stageT = 0
                r.stage += 1
                pickNextRing(r)
            }
        }
    }

    private func ringDamage(_ r: RoyaleState, dt: Float) {
        for s in soldiers where s.alive && !s.kit.aboard && r.outside(s.pos) {
            // The ring burns health straight through shields.
            s.kit.ringDamageTaken += r.damage * dt
            if s.kit.downed {
                s.kit.bleed -= r.damage * dt
                if s.kit.bleed <= 0 { kill(s, by: soldier(s.kit.knockedBy), weapon: "Ring", headshot: false) }
                continue
            }
            s.health -= r.damage * dt
            if s.health <= 0 { fall(s, by: nil, weapon: "Ring", headshot: false) }
        }
    }

    /// After a death: has a squad been wiped out, and is it over?
    func royaleDeath(_ v: Soldier, by killer: Soldier? = nil) {
        guard let r = royale, r.phase != .ended else { return }
        let ringTaken = v.kit.ringDamageTaken
        let cause = r.hexes?.lost.contains(v.id) == true ? "bombed" : ringTaken > 0 && r.outside(v.pos) ? "ring" : "shot"
        r.deaths.append((v.id, r.time, cause, v.pos))
        if BotBrain.debugLoot, let b = v.brain {
            let m = b.royaleMind
            print(String(format: "death %d t=%.0f %@ at (%.1f %.1f %.1f) mode %@ urgent %d ringdmg %.0f local %d/%d reached %d goal %@ edge %.0f m",
                         v.id, r.time, ringTaken > 0 && r.outside(v.pos) ? "ring" : "shot", v.pos.x, v.pos.y, v.pos.z, m.mode, m.ringUrgent ? 1 : 0, ringTaken,
                         m.localIndex, m.local.count, m.localReached ? 1 : 0, m.localFor.map { String(format: "(%.0f %.0f %.0f)", $0.x, $0.y, $0.z) } ?? "-",
                         length(float2(v.pos.x, v.pos.z) - r.center) - r.radius))
        }
        // Whoever they were reviving is on their own now.
        if v.kit.reviving >= 0, let t = soldier(v.kit.reviving), t.kit.reviver == v.id { t.kit.reviveT = 0; t.kit.reviver = -1 }
        // Mech Killstreak: nothing spills (their money stays theirs) and they come back (`MechKillstreak.swift`).
        if let k = r.killstreak {
            if !v.npc { killstreakDeath(v, by: killer, r, k) }
            return
        }
        // Downpour: nothing spills, the points are counted and everyone comes back (`Downpour.swift`).
        if let d = r.downpour {
            downpourDeath(v, by: killer, r, d)
            return
        }
        // Their kit spills where they fell, and a suit they wore stays standing there.
        dropKit(v, r)
        // Bots that know of it go to look it over once the fighting is done (`BotCare.swift`).
        if !v.npc { noteBody(v, by: killer, r) }
        if v.kit.suit && role != .client { standSuitEmpty(v) }
        v.kit.ringDamageTaken = ringTaken
        // One of the map's own people: their cash is all there is to it.
        if v.npc { return }
        // Zombie mode: no tags (the fallen come back between waves), and the night ends with the squad.
        if let z = r.zombies {
            zombieSquadDeath(v, r, z)
            return
        }
        // Their dog tag, where they fell, for a squadmate to pick up and take to a station: not solo, and not someone
        // bombed out of a hex in Mech Royale, who can't come back.
        if !r.solo && r.hexes?.lost.contains(v.id) != true && role != .client {
            let at = float3(v.pos.x, lootRest(v.pos) + 0.05, v.pos.z)
            r.addLoot(LootItem(type: .tag, count: v.id, pos: at))
        }
        // In a mech: it goes down with them.
        if let m = mech(piloting: v) { leaveMech(v, m, ejected: false) }
        noteRoyaleKill(v, by: killer)
        let squad = v.squad
        // Nobody left standing to get the downed ones up: they're out too, credited to whoever knocked them.
        let downedMates = soldiers.filter { $0.squad == squad && $0.alive && $0.kit.downed }
        if !downedMates.isEmpty && !soldiers.contains(where: { $0.squad == squad && $0.alive && !$0.kit.downed }) {
            // Each of these deaths comes back through here; the last one settles the squad's place.
            for m in downedMates { kill(m, by: soldier(m.kit.knockedBy), weapon: "Squad wiped", headshot: false) }
            return
        }
        if !soldiers.contains(where: { $0.squad == squad && $0.alive }) {
            let place = r.squadsLeft
            for s in soldiers where s.squad == squad { s.kit.placement = place }
            r.squadsLeft -= 1
            payWipe(killer, squad: squad)
            r.log.append(String(format: "%.0fs: squad %d out, #%d (%d left)", r.time, squad, place, r.squadsLeft))
        }
        if r.squadsLeft <= 1 {
            let winner = soldiers.first { $0.alive }?.squad ?? squad
            r.winnerSquad = winner
            for s in soldiers where s.squad == winner { s.kit.placement = 1 }
            r.phase = .ended
            r.endedAt = r.time
            matchOver = true
            phase = .ended
            showRoyaleResult(r, winner: winner, me: player, placement: player.kit.placement)
            r.log.append(String(format: "%.0fs: squad %d wins", r.time, winner))
        }
    }

    /// How high something put down at `p` comes to rest: on the ground, or, where there is water over the ground, up
    /// on its surface, floating (`PresenterRoyale` bobs it there).
    func lootRest(_ p: float3) -> Float {
        let ground = world.groundHeight(at: p + float3(0, 1, 0))
        if let level = world.waterLevel(p.x, p.z), level > ground { return level }
        return ground
    }

    /// What they carried, in a death box where they fell (`Inventory.swift`): their guns, their plate, their stacks and
    /// their money, opened with Use and taken from in the inventory screen. The dog tags they carried go down beside it,
    /// for their own squads to walk over. An empty-handed one leaves no box.
    private func dropKit(_ v: Soldier, _ r: RoyaleState) {
        var items: [LootItem] = []
        // Each kind of thing once, however many spaces it filled: one row in the box, and fewer items to send. Taking it
        // takes what there's room for and leaves the rest in the box.
        var totals: [BagItem: Int] = [:]
        for st in v.kit.bag.stacks { totals[st.item, default: 0] += st.count }
        // The map's own people have rounds without end: a space's worth for the gun they had.
        if v.kit.bag.endless, let g = v.primary ?? (v.hasSidearm ? v.sidearm : nil), !g.isLauncher {
            totals[AmmoType.of(g).item, default: 0] += AmmoType.of(g).item.perSpace
        }
        for it in BagItem.allCases { if let n = totals[it], n > 0 { items.append(LootItem(type: it.loot, count: n, pos: v.pos)) } }
        if v.kit.plate > 0 { items.append(LootItem(type: [.plate1, .plate2, .plate3][v.kit.plate - 1], pos: v.pos)) }
        // (The .50's rounds go in it: `gunLootCount`.)
        if let p = v.primary { items.append(LootItem(type: .gun, gun: p, mods: v.mods[0], count: v.gunLootCount(slot: 0), pos: v.pos)) }
        if v.hasSidearm { items.append(LootItem(type: .gun, gun: v.sidearm, mods: v.mods[1], pos: v.pos)) }
        if let l = v.launcher { items.append(LootItem(type: .gun, gun: l, pos: v.pos)) }
        // All the money they had: they are out, and it is whoever gets there first's.
        if v.money > 0 {
            items.append(LootItem(type: .cash, count: Swift.min(v.money, Int(UInt16.max)), pos: v.pos))
            v.money = 0
        }
        if !items.isEmpty {
            // Someone who dies in the water: the box floats up.
            let at = float3(v.pos.x, lootRest(v.pos) + 0.02, v.pos.z)
            r.addLoot(LootItem(type: .box, count: v.id, pos: at))
            let box = r.loot.count - 1
            for var it in items {
                it.pos = at
                it.box = box
                r.addLoot(it)
            }
        }
        // The dog tags they carried, on the ground beside it.
        for (k, id) in v.kit.tags.enumerated() {
            let a = Float(k) * 2.4 + 0.8
            var p = v.pos + float3(cos(a), 0, sin(a)) * 0.9
            p.y = lootRest(p)
            r.addLoot(LootItem(type: .tag, count: id, pos: p))
        }
        // The anti-mech suit isn't loot: it stays on the body, and goes with it.
        let suited = v.kit.suit
        v.kit = RoyaleKit()
        v.kit.suit = suited
    }

    // MARK: per soldier, around each simulated command

    /// Ammunition lives in the kit; the guns' `reserve` is a view of it for the duration of a command.
    func royaleBefore(_ s: Soldier, cmd: inout UserCmd, dt: Float) -> [Int] {
        for i in 0..<3 {
            // A launcher keeps its own count (`Launchers.swift`), and the .50 its own rounds (`FiftyCal.swift`).
            if s.gun(in: i)?.ownRounds == true { continue }
            s.reserve[i] = s.gun(in: i).map { $0.isLauncher ? 0 : s.kit.bag.count(AmmoType.of($0).item) } ?? 0
        }
        // Using a heal: slow and no shooting, and anything else that takes the hands stops it.
        if let c = s.kit.using {
            if cmd.fire || cmd.reload || cmd.selectSlot != nil || cmd.grenade || cmd.flash || cmd.smoke {
                s.kit.using = nil
            } else {
                cmd.fire = false
                cmd.firePressed = false
                cmd.forward *= 0.45
                cmd.strafe *= 0.45
                s.kit.useT += dt
                if s.kit.useT >= c.useTime { finishUsing(s, c) }
            }
        }
        return s.reserve
    }

    func royaleAfter(_ s: Soldier, before: [Int]) {
        for i in 0..<3 {
            guard let kind = s.gun(in: i), !kind.isLauncher, !kind.ownRounds else { continue }
            let spent = before[i] - s.reserve[i]
            if spent > 0 { s.kit.bag.remove(AmmoType.of(kind).item, spent) }
        }
        guard s.alive, !s.kit.downed, !s.npc, let r = royale else { return }
        // What they put down, once they are away from it, is walked over like anything else.
        if !s.kit.dropped.isEmpty {
            s.kit.dropped.removeAll { $0 >= r.loot.count || r.loot[$0].taken || length(r.loot[$0].pos - s.pos) > 2.5 }
        }
        // A bot walking over heals, grenades and money takes them while there's room: the stacks carried are topped up
        // and free spaces filled, and no more (with no room, Use swaps: `royaleUseTarget`). It takes from a death box as
        // it walks over it, as off the floor, and takes rounds as it reaches them. People walk over dog tags only, and
        // pick up everything else with Use; what lies in a death box they take in the inventory screen.
        let person = isHuman(s)
        r.eachLoot(near: s.pos + float3(0, 0.4, 0), within: 1.3) { i in
            let item = r.loot[i]
            guard item.type.walkOver, abs(item.pos.y - s.pos.y) < 1.4, !s.kit.dropped.contains(i) else { return }
            if person && (item.box >= 0 || !item.type.walkedOverByPeople) { return }
            if !person, let b = s.brain, !b.takesWalkingOver(item, self) { return }
            takeLoot(i, by: s, swapping: false)
        }
    }

    func startUsing(_ s: Soldier, _ c: Consumable) {
        guard s.kit.consumables[c.rawValue] > 0, s.kit.using == nil, s.alive else { return }
        if c.heals > 0 && s.health >= 100 { return }
        if c.shields > 0 && (s.kit.plate == 0 || s.kit.shield >= s.kit.maxShield) { return }
        s.kit.using = c
        s.kit.useT = 0
        s.reloadT = 0
        s.scoped = false
    }

    private func finishUsing(_ s: Soldier, _ c: Consumable) {
        s.kit.using = nil
        s.kit.consumables[c.rawValue] -= 1
        s.health = Swift.min(100, s.health + c.heals)
        s.kit.shield = Swift.min(s.kit.maxShield, s.kit.shield + c.shields)
        if s === player { onSound?(.pickup) }
    }

    /// What Use would pick up: the nearest gun or plate in reach and roughly in view.
    func royaleUseTarget(_ s: Soldier) -> Int? {
        guard let r = royale else { return nil }
        var best: Int?
        var bestScore = Float.greatestFiniteMagnitude
        let eye = s.eye, fwd = s.forward
        let person = isHuman(s)
        r.eachLoot(near: s.pos, within: 2.4) { i in
            let item = r.loot[i]
            if item.type == .box {
                // A death box: people open it (`InventoryScreen`); a bot takes from it as off the floor.
                guard person else { return }
            } else if item.box >= 0 && person {
                return
            } else if item.type == .tag {
                // Walked over, by people and bots alike: never Use's.
                return
            } else if item.type == .cash {
                // A person picks up money with Use; a bot walks over it.
                guard person else { return }
            } else if item.type.walkOver {
                // A person picks up anything with Use while there's room; a bot walks over it. With no room, Use swaps a
                // stack for one (`swapPlan`); what they put down themselves a moment ago, Use takes back.
                guard let b = BagItem(item.type) else { return }
                let room = s.kit.bag.room(for: b) > 0
                let back = s.kit.dropped.contains(i) && room
                let byHand = person && room
                guard back || byHand || swapPlan(for: b, s) != nil else { return }
            }
            // In the suit both hands are full: no gun is picked up.
            if item.type == .gun && s.kit.suit { return }
            // A plate no better than the one worn can't be taken.
            if item.plateLevel > 0 && item.plateLevel <= s.kit.plate { return }
            let to = item.pos + float3(0, 0.15, 0) - eye
            let d = length(to)
            let facing = dot(to / Swift.max(d, 0.01), fwd)
            guard facing > 0.55 || d < 1.1 else { return }
            let score = d * (2 - facing)
            if score < bestScore {
                bestScore = score
                best = i
            }
        }
        return best
    }

    func royaleUse(_ s: Soldier) -> Bool {
        // Beside a mech of their own or their squad's: in they get.
        if role != .client, let m = mechToBoard(s) {
            boardMech(s, m)
            return true
        }
        // Beside a suit standing empty: into it.
        if role != .client, let suit = suitToEnter(s) {
            enterSuit(s, suit)
            return true
        }
        guard let r = royale, let i = royaleUseTarget(s) else { return false }
        // A death box is opened on their own Mac, in the inventory screen, and taken from there.
        if r.loot[i].type == .box { return false }
        return takeLoot(i, by: s, swapping: true)
    }

    /// Takes something lying on the ground or in a death box, on the host. A thing for the spaces goes in as far as there
    /// is room; with none, and `swapping`, the stack `swapPlan` names goes down where it was, to make room.
    @discardableResult
    func takeLoot(_ i: Int, by s: Soldier, swapping: Bool = false) -> Bool {
        // Only the host hands out loot; a client hears of it.
        guard role != .client, let r = royale, i < r.loot.count else { return false }
        var item = r.loot[i]
        // What the old one is put down as: back into the box it came out of, or beside where it lay.
        let box = item.box >= 0 && canReach(box: item.box, s) ? item.box : nil
        func putBack(_ old: LootItem, _ off: float3) {
            var it = old
            if let b = box {
                it.pos = r.loot[b].pos
                it.box = b
            } else {
                it.pos = item.pos + off
            }
            r.addLoot(it)
        }
        guard !item.taken else { return false }
        switch item.type {
        case .gun:
            guard !s.kit.suit else { return false }
            let def = WeaponDef.def(item.gun)
            // Into its own slot: a launcher is carried as well as the main gun and the sidearm.
            let slotIndex = Soldier.slot(for: item.gun)
            if let old = s.gun(in: slotIndex) {
                // Swapped: the old gun goes down where the new one was, keeping its magazine as rounds (the grenade
                // launcher's are the carrier's own frags).
                // (What doesn't fit in the spaces goes down beside it. The .50 keeps its rounds in it, and they go down with it.)
                let a = AmmoType.of(old)
                if old != .grenadeLauncher && !old.ownRounds {
                    let back = s.mag[slotIndex], got = s.kit.bag.add(a.item, back)
                    if back > got { putBack(LootItem(type: a.loot, count: back - got, pos: item.pos), float3(-0.3, 0, 0.3)) }
                }
                // With what the gunsmith did to it: a scope stays on its gun.
                putBack(LootItem(type: .gun, gun: old, mods: s.mods[slotIndex], count: s.gunLootCount(slot: slotIndex), pos: item.pos), float3(0.3, 0, -0.3))
            }
            if item.gun.ownRounds {
                // A .50 with what it was left with.
                let rounds = FiftyCal.rounds(fromLoot: item.count)
                s.equip(item.gun, mag: rounds.mag, reserve: rounds.reserve, mods: item.mods)
            } else {
                s.equip(item.gun, mag: Game.moddedMagazine(def.magazine, level: item.mods.magazine), reserve: s.kit.bag.count(AmmoType.of(item.gun).item),
                        mods: item.mods)
            }
            item.taken = true
        case .lightAmmo, .heavyAmmo, .marksmanAmmo, .rockets, .patch, .medpack, .cell, .battery, .frag, .flash, .smoke, .station, .shells:
            let b = BagItem(item.type)!
            if s.kit.bag.room(for: b) == 0 {
                // No room: a stack goes down for it, if they asked (Use, or taking it from a box) and one would make room.
                guard swapping, let k = swapPlan(for: b, s), let out = s.kit.bag.takeStack(at: k) else { return false }
                if let bx = box {
                    putDown(out, by: s, into: bx)
                } else {
                    putDown(out, by: s, into: nil, at: item.pos + float3(0.35, 0, 0.25))
                }
            }
            let got = s.kit.bag.add(b, item.count)
            guard got > 0 else { return false }
            item.count -= got
            item.taken = item.count <= 0
        case .plate1, .plate2, .plate3:
            let level = item.type == .plate1 ? 1 : item.type == .plate2 ? 2 : 3
            guard level > s.kit.plate else { return false }
            // The old plate goes down with the charge it had left (so swapping back and forth fills nothing), and the
            // new one is worn with its own: full, unless someone dropped it part used.
            if s.kit.plate > 0 {
                let left = Swift.max(2, Int(s.kit.shield.rounded()))
                putBack(LootItem(type: [.plate1, .plate2, .plate3][s.kit.plate - 1], count: left, pos: item.pos), float3(0.3, 0, 0.3))
            }
            s.kit.plate = level
            s.kit.shield = item.plateCharge
            item.taken = true
        case .box:
            return false
        case .cash:
            pay(s, item.count, .cash)
            item.count = 0
            item.taken = true
        case .tag:
            // Only by a squadmate of whoever it was, while they are out.
            guard let owner = soldier(item.count), owner !== s, owner.squad == s.squad, !owner.alive, !s.kit.tags.contains(owner.id) else { return false }
            s.kit.tags.append(owner.id)
            item.taken = true
        }
        r.loot[i] = item
        r.touchedLoot.insert(i)
        r.notify?(.lootSet(index: UInt32(i), count: UInt16(clamping: item.count), taken: item.taken))
        // The last thing out of a death box: the box goes.
        if item.taken, item.box >= 0, item.box < r.loot.count, r.loot[item.box].type == .box, !r.loot[item.box].taken, boxContents(item.box).isEmpty {
            r.loot[item.box].taken = true
            r.touchedLoot.insert(item.box)
            r.notify?(.lootSet(index: UInt32(item.box), count: UInt16(clamping: r.loot[item.box].count), taken: true))
        }
        if s === player { onSound?(.pickup) }
        if s.remoteControlled { onNetEvent?(.pickup(soldier: UInt8(clamping: s.id))) }
        return true
    }

    /// Damage to a soldier in a royale match comes off the shield first.
    func royaleAbsorb(_ v: Soldier, _ dmg: Float) -> Float {
        // In the anti-mech suit the plate is set aside: the suit's own armour takes blows (`suitAbsorb`).
        guard v.kit.shield > 0, !v.kit.suit else { return dmg }
        let soaked = Swift.min(v.kit.shield, dmg)
        v.kit.shield -= soaked
        return dmg - soaked
    }
}
