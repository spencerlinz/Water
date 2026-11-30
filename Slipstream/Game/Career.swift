import Foundation

/// How rare a finish is, which is also the kind of pack it comes in.
enum Rarity: Int, Codable, CaseIterable {
    case common, gold

    var title: String { self == .gold ? "GOLD" : "COMMON" }
}

/// A finish for a gun: other pictures on the same model. `Tools/build_weapon_skins.py` paints them.
struct WeaponSkin: Equatable {
    /// Its number, the same for every player: what is saved and what is sent. 0 is the gun as it comes.
    let id: UInt8
    let kind: WeaponKind
    let name: String
    /// The folder of its pictures, in the gun's `skins`.
    let folder: String
    let rarity: Rarity

    /// The guns that can have a finish, in the order the locker lists them.
    static let guns: [WeaponKind] = [.rifle, .carbine, .smg, .machineGun, .marksman, .pistol, .heavyPistol, .fal]
    /// The knife has no kind of its own: its finishes take the frag grenade's place (a grenade has none), so they are
    /// kept, put on, checked and sent to other players as any gun's are.
    static let knifeKind = WeaponKind.frag
    /// What the locker lists: every gun, then the knife.
    static let lockerList: [WeaponKind] = guns + [knifeKind]
    /// A locker entry's name: the gun's, or the knife's.
    static func lockerName(_ kind: WeaponKind) -> String { kind == knifeKind ? Knife.name : WeaponDef.def(kind).name }

    /// The finishes there are, each made for every gun: seven camouflages, and gold.
    static let finishes: [(name: String, folder: String, rarity: Rarity)] = [
        ("Woodland", "woodland", .common), ("Desert", "desert", .common), ("Night", "night", .common),
        ("Tiger Stripe", "tiger", .common), ("Arctic", "arctic", .common), ("Digital", "digital", .common),
        ("Copperhead", "copperhead", .common), ("Gold", "gold", .gold),
    ]

    /// Every finish on every gun, then the knife's. A gun's are numbered together, eight to a gun, from 1.
    static let all: [WeaponSkin] = lockerList.enumerated().flatMap { g, kind in
        finishes.enumerated().map { f, finish in
            WeaponSkin(id: UInt8(g * 8 + f + 1), kind: kind, name: finish.name, folder: finish.folder, rarity: finish.rarity)
        }
    }

    static func skin(_ id: UInt8) -> WeaponSkin? {
        id >= 1 && Int(id) <= all.count ? all[Int(id) - 1] : nil
    }
    static func skins(for kind: WeaponKind) -> [WeaponSkin] { all.filter { $0.kind == kind } }
    static func count(_ rarity: Rarity) -> Int { all.filter { $0.rarity == rarity }.count }

    /// "WOODLAND AKM RIFLE", "GOLD KNIFE"
    var title: String { "\(name.uppercased()) \(WeaponSkin.lockerName(kind))" }
}

/// What earns experience, and how much.
enum CareerReason: UInt8 {
    case kill, headshot, capture, plant, defuse, roundWon, matchWon, matchPlayed

    var points: Int {
        switch self {
        case .kill: return 10
        case .headshot: return 5
        case .capture: return 25
        case .plant: return 25
        case .defuse: return 40
        case .roundWon: return 15
        case .matchWon: return 60
        case .matchPlayed: return 40
        }
    }

    var text: String {
        switch self {
        case .kill: return "KILL"
        case .headshot: return "HEADSHOT"
        case .capture: return "AREA TAKEN"
        case .plant: return "CHARGE PLANTED"
        case .defuse: return "CHARGE DEFUSED"
        case .roundWon: return "ROUND WON"
        case .matchWon: return "MATCH WON"
        case .matchPlayed: return "MATCH PLAYED"
        }
    }
}

/// What a player has earned across every match: experience, and through it a level, packs and the finishes out
/// of them. It is kept on their own Mac, beside the app and not in it, so an update leaves it alone.
struct Career: Codable, Equatable {
    /// The rules this was earned under. A career from before them starts again.
    static let rules = 2
    var rules = Career.rules
    /// Experience since level 1, this time through.
    var xp = 0
    /// How many times they have reached level 100 and started again.
    var stars = 0
    /// The characters they have given a red bandana, by id: one for each time they have reached level 100.
    var bandanas: [String] = []
    /// The finishes they have, by id.
    var owned: [UInt8] = []
    /// The finish on each gun, by the gun's kind: 0 for none.
    var equipped = [UInt8](repeating: 0, count: WeaponKind.allCases.count)

    // MARK: levels

    /// The level that ends a time through: reaching it starts the next from level 1.
    static let top = 100
    /// Each time through after the first takes this many times the experience.
    static let again = 2

    /// The experience it takes to be at `level`, the first time through. Each level takes 50 more than the one
    /// before: 100 to reach the second, 150 more for the third, and so on. Level 5 is 700; level 100 is 252450.
    static func experience(for level: Int) -> Int {
        let n = Swift.max(level - 1, 0)
        return 100 * n + 25 * n * (n - 1)
    }

    /// The same for someone who has been through `stars` times.
    static func experience(for level: Int, stars: Int) -> Int {
        experience(for: level) * (stars > 0 ? again : 1)
    }

    var level: Int {
        var l = 1
        while l < Career.top - 1 && Career.experience(for: l + 1, stars: stars) <= xp { l += 1 }
        return l
    }

    /// How far into this level, and how much the level takes.
    var progress: (into: Int, of: Int) {
        let l = level, from = Career.experience(for: l, stars: stars)
        return (xp - from, Career.experience(for: l + 1, stars: stars) - from)
    }

    /// Level and stars in one number, for telling other players: the level in the low byte.
    var rank: UInt16 { UInt16(Swift.min(stars, 255)) << 8 | UInt16(level) }
    static func level(of rank: UInt16) -> Int { Swift.max(Int(rank & 0xFF), 1) }
    static func stars(of rank: UInt16) -> Int { Int(rank >> 8) }
    /// "LV 12", or "LV 12 *2" for someone on their third time through. The star is the font's own.
    static func label(_ rank: UInt16) -> String {
        let stars = Career.stars(of: rank)
        return "LV \(level(of: rank))" + (stars > 0 ? "  \(FontAtlas.starText)\(stars > 1 ? "\(stars)" : "")" : "")
    }

    // MARK: packs

    /// The levels that bring a gold pack as well. The last is the top, reached as the time through ends.
    static let goldLevels = [10, 20, 50, 75, 100]

    /// Packs of a kind earned so far: a common one for every level reached, a gold one at each gold level.
    func packsEarned(_ rarity: Rarity) -> Int {
        switch rarity {
        case .common: return stars * (Career.top - 1) + level - 1
        case .gold: return stars * Career.goldLevels.count + Career.goldLevels.filter { $0 <= level }.count
        }
    }

    func ownedCount(_ rarity: Rarity) -> Int {
        owned.filter { WeaponSkin.skin($0)?.rarity == rarity }.count
    }

    /// Packs earned and not yet opened. Each has one finish in it that they haven't got, so there are never more
    /// than there are finishes of that kind still to have.
    func packsWaiting(_ rarity: Rarity) -> Int {
        Swift.max(0, Swift.min(packsEarned(rarity), WeaponSkin.count(rarity)) - ownedCount(rarity))
    }

    var packsWaiting: Int { packsWaiting(.common) + packsWaiting(.gold) }

    /// The level the next gold pack comes at, while there is a gold left to be in one.
    var nextGoldLevel: Int? {
        guard packsEarned(.gold) < WeaponSkin.count(.gold) else { return nil }
        return Career.goldLevels.first { $0 > level }
    }

    /// Whether a level still brings a common pack.
    var commonsLeft: Bool { packsEarned(.common) < WeaponSkin.count(.common) }

    /// Adds experience. Says which levels that reached, if any, how many packs of each kind came with them, and
    /// whether it reached the top: then a star is theirs and they are at level 1 again.
    mutating func add(_ points: Int) -> (reached: [Int], packs: Int, golds: Int, top: Bool) {
        let before = level, commons = packsWaiting(.common), golds = packsWaiting(.gold)
        var reached: [Int] = [], top = false
        xp += Swift.max(points, 0)
        let after = level
        if after > before { reached = Array((before + 1)...after) }
        let whole = Career.experience(for: Career.top, stars: stars)
        if xp >= whole {
            xp -= whole
            stars += 1
            top = true
            reached.append(Career.top)
            // Anything over carries into the next time through, but not past its end.
            xp = Swift.min(xp, Career.experience(for: Career.top, stars: stars) - 1)
        }
        return (reached, packsWaiting(.common) - commons, packsWaiting(.gold) - golds, top)
    }

    /// Opens a pack: a finish of that kind they haven't got, picked by `pick` from however many are left.
    mutating func openPack(_ rarity: Rarity = .common, pick: (Int) -> Int = { Int.random(in: 0..<$0) }) -> WeaponSkin? {
        guard packsWaiting(rarity) > 0 else { return nil }
        let left = WeaponSkin.all.filter { $0.rarity == rarity && !owned.contains($0.id) }
        guard !left.isEmpty else { return nil }
        let got = left[Swift.min(Swift.max(pick(left.count), 0), left.count - 1)]
        owned.append(got.id)
        return got
    }

    /// Puts a finish on a gun, or takes it off with 0. Only one they have, and only on the gun it is for.
    @discardableResult
    mutating func equip(_ skin: UInt8, on kind: WeaponKind) -> Bool {
        guard kind.rawValue < equipped.count else { return false }
        if skin != 0 {
            guard owned.contains(skin), WeaponSkin.skin(skin)?.kind == kind else { return false }
        }
        equipped[kind.rawValue] = skin
        return true
    }

    // MARK: what the top gives

    /// Anyone who has reached the top reloads a little faster, whoever they play as.
    var veteran: Bool { stars > 0 }

    /// Each time at the top is a red bandana to give to one character, for good. How many are still to give.
    var bandanasToGive: Int {
        Swift.max(0, Swift.min(stars, CharacterRoster.all.count) - bandanas.count)
    }

    /// Gives a character the bandana. Only while there is one to give, and only to one without.
    @discardableResult
    mutating func giveBandana(to character: String) -> Bool {
        guard bandanasToGive > 0, !bandanas.contains(character), CharacterRoster.all.contains(where: { $0.id == character }) else { return false }
        bandanas.append(character)
        return true
    }

    /// The characters with a bandana as one number, for telling other players: a bit for each, in the roster's order.
    var bandanaMask: UInt8 { Career.mask(of: bandanas) }
    static func mask(of characters: [String]) -> UInt8 {
        var mask: UInt8 = 0
        for (i, c) in CharacterRoster.all.enumerated().prefix(8) where characters.contains(c.id) { mask |= 1 << UInt8(i) }
        return mask
    }
    static func wears(_ mask: UInt8, character: String) -> Bool {
        guard let i = CharacterRoster.all.firstIndex(where: { $0.id == character }), i < 8 else { return false }
        return mask & (1 << UInt8(i)) != 0
    }
    /// A veteran's reload takes this much of the time.
    static let veteranReload: Float = 0.9

    // MARK: keeping it

    static var file: URL { UpdateStore.directory.appendingPathComponent("career.json") }

    enum CodingKeys: String, CodingKey { case rules, xp, stars, bandanas, owned, equipped }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rules = try c.decodeIfPresent(Int.self, forKey: .rules) ?? 1
        xp = try c.decodeIfPresent(Int.self, forKey: .xp) ?? 0
        stars = try c.decodeIfPresent(Int.self, forKey: .stars) ?? 0
        bandanas = try c.decodeIfPresent([String].self, forKey: .bandanas) ?? []
        owned = try c.decodeIfPresent([UInt8].self, forKey: .owned) ?? []
        equipped = try c.decodeIfPresent([UInt8].self, forKey: .equipped) ?? []
    }

    /// What was saved, with anything in it that can't be so put right: a damaged file, or one from before these
    /// rules, which is a new career.
    static func load(from file: URL = Career.file) -> Career {
        guard let data = try? Data(contentsOf: file), let c = try? JSONDecoder().decode(Career.self, from: data) else { return Career() }
        return c.cleaned()
    }

    /// This, with anything that can't be so put right: from before these rules is a new career.
    func cleaned() -> Career {
        guard rules == Career.rules else { return Career() }
        var c = self
        c.stars = Swift.min(Swift.max(c.stars, 0), 255)
        c.xp = Swift.min(Swift.max(c.xp, 0), Career.experience(for: Career.top, stars: c.stars) - 1)
        var given = Set<String>()
        c.bandanas = Array(c.bandanas.filter { id in CharacterRoster.all.contains { $0.id == id } && given.insert(id).inserted }.prefix(c.stars))
        var seen = Set<UInt8>()
        c.owned = c.owned.filter { WeaponSkin.skin($0) != nil && seen.insert($0).inserted }
        // No more finishes of a kind than the level has given packs for.
        for rarity in Rarity.allCases {
            var allowed = c.packsEarned(rarity)
            c.owned = c.owned.filter { id in
                guard WeaponSkin.skin(id)?.rarity == rarity else { return true }
                allowed -= 1
                return allowed >= 0
            }
        }
        var equipped = [UInt8](repeating: 0, count: WeaponKind.allCases.count)
        for (i, skin) in c.equipped.prefix(equipped.count).enumerated() where skin != 0 {
            if c.owned.contains(skin), WeaponSkin.skin(skin)?.kind.rawValue == i { equipped[i] = skin }
        }
        c.equipped = equipped
        return c
    }

    func save(to file: URL = Career.file) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }
}

extension Game {
    /// Gives a player experience for something they did. Only people earn it, and only the host says so: its own
    /// player is told here, and anyone else by an event sent to them.
    func award(_ s: Soldier, _ reason: CareerReason) {
        guard role != .client else { return }
        if s === player, !playerAutopilot {
            onCareer?(reason)
        } else if s.remoteControlled {
            onNetEvent?(.career(soldier: UInt8(s.id), reason: reason.rawValue))
        }
    }
}

extension Game {
    /// A player reached level 100 and starts again with a star: the bandana and the faster reload are theirs from
    /// now, and everyone in the match is told. The host says so.
    func reachedTop(_ s: Soldier, stars: Int) {
        guard role != .client else { return }
        s.stars = Swift.max(stars, 1)
        onTopReached?(s)
        onNetEvent?(.topReached(soldier: UInt8(s.id), stars: UInt8(clamping: s.stars)))
    }
}
