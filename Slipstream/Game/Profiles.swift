import Foundation

// MARK: badges

/// How hard a badge is to earn, which is also its colour.
enum BadgeTier: Int, Codable, CaseIterable, Comparable {
    case common, rare, epic, legendary

    var title: String { ["COMMON", "RARE", "EPIC", "LEGENDARY"][rawValue] }
    /// Grey-white, blue, purple, gold.
    var color: SIMD4<Float> {
        switch self {
        case .common: return SIMD4(0.78, 0.8, 0.82, 1)
        case .rare: return SIMD4(0.35, 0.65, 1, 1)
        case .epic: return SIMD4(0.75, 0.45, 1, 1)
        case .legendary: return SIMD4(1, 0.76, 0.25, 1)
        }
    }
    static func < (a: BadgeTier, b: BadgeTier) -> Bool { a.rawValue < b.rawValue }
}

/// The game types a soldier's record is kept for, each with its own badges.
enum RecordMode: String, Codable, CaseIterable {
    case royale, charge, territory

    init(_ mode: GameMode) {
        switch mode {
        case .royale: self = .royale
        case .charge: self = .charge
        case .territory: self = .territory
        }
    }

    var title: String {
        switch self {
        case .royale: return "BATTLE ROYALE"
        case .charge: return "CHARGE"
        case .territory: return "TERRITORY"
        }
    }
}

/// Something done in one game type, once or more: earned the first time, counted every time after.
struct Badge: Equatable {
    let id: String
    let mode: RecordMode
    let tier: BadgeTier
    let name: String
    let how: String

    static let all: [Badge] = [
        Badge(id: "br_20_bomb", mode: .royale, tier: .legendary, name: "20 BOMB", how: "20 kills in one battle royale"),
        Badge(id: "br_4k", mode: .royale, tier: .legendary, name: "4K", how: "4,000 damage in one battle royale"),
        Badge(id: "br_lone_wolf", mode: .royale, tier: .epic, name: "LONE WOLF", how: "Win a solo battle royale"),
        Badge(id: "br_10", mode: .royale, tier: .epic, name: "DOUBLE DIGITS", how: "10 kills in one battle royale"),
        Badge(id: "br_win", mode: .royale, tier: .rare, name: "VICTORY", how: "Win a battle royale"),
        Badge(id: "br_2500", mode: .royale, tier: .rare, name: "HEAVY HITTER", how: "2,500 damage in one battle royale"),
        Badge(id: "br_5", mode: .royale, tier: .common, name: "FIVE DOWN", how: "5 kills in one battle royale"),
        Badge(id: "br_top10", mode: .royale, tier: .common, name: "TOP TEN", how: "Finish a battle royale in the top ten"),

        Badge(id: "ch_ace", mode: .charge, tier: .legendary, name: "ACE", how: "5 kills in one round"),
        Badge(id: "ch_30", mode: .charge, tier: .legendary, name: "30 BOMB", how: "30 kills in one charge match"),
        Badge(id: "ch_clutch", mode: .charge, tier: .epic, name: "CLUTCH", how: "Win a round alone against three or more"),
        Badge(id: "ch_quad", mode: .charge, tier: .epic, name: "QUAD", how: "4 kills in one round"),
        Badge(id: "ch_win", mode: .charge, tier: .rare, name: "MATCH WON", how: "Win a charge match"),
        Badge(id: "ch_defuse", mode: .charge, tier: .rare, name: "DEFUSER", how: "Defuse the charge"),
        Badge(id: "ch_triple", mode: .charge, tier: .common, name: "TRIPLE", how: "3 kills in one round"),
        Badge(id: "ch_plant", mode: .charge, tier: .common, name: "PLANTED", how: "Plant the charge"),

        Badge(id: "tr_rampage", mode: .territory, tier: .legendary, name: "RAMPAGE", how: "20 kills without dying"),
        Badge(id: "tr_40", mode: .territory, tier: .legendary, name: "40 BOMB", how: "40 kills in one territory match"),
        Badge(id: "tr_streak", mode: .territory, tier: .epic, name: "ON A ROLL", how: "10 kills without dying"),
        Badge(id: "tr_25", mode: .territory, tier: .epic, name: "25 DOWN", how: "25 kills in one territory match"),
        Badge(id: "tr_win", mode: .territory, tier: .rare, name: "MATCH WON", how: "Win a territory match"),
        Badge(id: "tr_land", mode: .territory, tier: .rare, name: "LAND GRAB", how: "Take 5 areas in one match"),
        Badge(id: "tr_10", mode: .territory, tier: .common, name: "TEN DOWN", how: "10 kills in one territory match"),
        Badge(id: "tr_take", mode: .territory, tier: .common, name: "AREA TAKEN", how: "Take an area"),
    ]

    static func badge(_ id: String) -> Badge? { all.first { $0.id == id } }
    static func badges(_ mode: RecordMode) -> [Badge] { all.filter { $0.mode == mode } }
}

// MARK: a soldier's record

/// What one soldier has done in one game type, over every match.
struct ModeRecord: Codable, Equatable {
    var matches = 0
    var wins = 0
    var kills = 0
    var deaths = 0
    var headshots = 0
    var damage = 0.0
    var bestKills = 0
    var bestDamage = 0.0
    /// Charge: rounds won and played.
    var roundsWon = 0
    var rounds = 0
    var plants = 0
    var defuses = 0
    /// Territory: areas taken.
    var captures = 0
    /// Royale: finishes in the top ten.
    var topTen = 0

    /// Kills for each death; with no deaths, the kills.
    var kd: Double { Double(kills) / Double(Swift.max(deaths, 1)) }
    static func kdText(_ kd: Double) -> String { String(format: "%.2f", kd) }
}

/// A soldier someone plays as: a name, a look, and everything earned in it. Two people on one Mac each have their
/// own, with their own level, finishes, record and badges.
struct SoldierProfile: Codable, Equatable {
    var id: String
    var name: String
    /// The soldier made in the creator for them (a `CharacterLook` id), if one has been.
    var look: String?
    /// What they go into a match wearing: their own look, or one of the roster.
    var wearing: String
    var career = Career()
    var records: [RecordMode: ModeRecord] = [:]
    /// Each badge earned, by id, and how many times.
    var badges: [String: Int] = [:]

    init(name: String, look: String? = nil, wearing: String? = nil) {
        id = UUID().uuidString
        self.name = name
        self.look = look
        self.wearing = wearing ?? look ?? CharacterRoster.fallback.id
    }

    func record(_ mode: RecordMode) -> ModeRecord { records[mode] ?? ModeRecord() }

    /// Earned badges, the hardest first, then by the order they are listed in.
    var earnedBadges: [Badge] {
        Badge.all.enumerated().filter { badges[$0.element.id, default: 0] > 0 }
            .sorted { ($0.element.tier, -$0.offset) > ($1.element.tier, -$1.offset) }
            .map(\.element)
    }

    static let longestName = 16

    /// A name the on-screen font can draw: plain ASCII that prints, not too long.
    static func clean(_ name: String) -> String {
        let kept = name.filter { $0.isASCII && $0.asciiValue.map { $0 >= 32 && $0 < 127 } == true }
        return String(kept.prefix(longestName)).trimmingCharacters(in: .whitespaces)
    }

    enum CodingKeys: String, CodingKey { case id, name, look, wearing, career, records, badges }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "SOLDIER"
        look = try c.decodeIfPresent(String.self, forKey: .look)
        wearing = try c.decodeIfPresent(String.self, forKey: .wearing) ?? CharacterRoster.fallback.id
        career = (try? c.decodeIfPresent(Career.self, forKey: .career)).flatMap { $0 }.map { $0.cleaned() } ?? Career()
        let raw = (try? c.decodeIfPresent([String: ModeRecord].self, forKey: .records)).flatMap { $0 } ?? [:]
        records = Dictionary(uniqueKeysWithValues: raw.compactMap { k, v in RecordMode(rawValue: k).map { ($0, v) } })
        badges = ((try? c.decodeIfPresent([String: Int].self, forKey: .badges)).flatMap { $0 } ?? [:]).filter { Badge.badge($0.key) != nil && $0.value > 0 }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encodeIfPresent(look, forKey: .look)
        try c.encode(wearing, forKey: .wearing)
        try c.encode(career, forKey: .career)
        try c.encode(Dictionary(uniqueKeysWithValues: records.map { ($0.key.rawValue, $0.value) }), forKey: .records)
        try c.encode(badges, forKey: .badges)
    }
}

/// Everyone who plays on this Mac, and who is playing now. Kept beside the app, like the career it took over from.
struct Profiles: Codable, Equatable {
    var soldiers: [SoldierProfile] = []
    var current = ""

    static var file: URL { UpdateStore.directory.appendingPathComponent("soldiers.json") }

    var index: Int { soldiers.firstIndex { $0.id == current } ?? 0 }

    /// The soldier being played. There is always one.
    var active: SoldierProfile {
        get { soldiers[index] }
        set { soldiers[index] = newValue }
    }

    /// A name no one else here has: "SOLDIER 2", "SOLDIER 3"...
    func freshName(_ base: String = "SOLDIER") -> String {
        var n = soldiers.count + 1
        while soldiers.contains(where: { $0.name == "\(base) \(n)" }) { n += 1 }
        return "\(base) \(n)"
    }

    /// What was saved; or, the first time, one soldier made from what this Mac had before there were several: the
    /// career, the made look, the character worn and the name.
    static func load(from file: URL = Profiles.file, legacyCareer: () -> Career = { Career.load() },
                     legacyLook: String? = nil, legacyWearing: String? = nil, legacyName: String = "PLAYER") -> Profiles {
        if let data = try? Data(contentsOf: file), var p = try? JSONDecoder().decode(Profiles.self, from: data), !p.soldiers.isEmpty {
            var seen = Set<String>()
            p.soldiers = p.soldiers.filter { seen.insert($0.id).inserted }
            if !p.soldiers.contains(where: { $0.id == p.current }) { p.current = p.soldiers[0].id }
            return p
        }
        let look = legacyLook.flatMap { CharacterLook(id: $0) }?.id
        let wearing = legacyWearing.flatMap { CharacterRoster.character(id: $0)?.id }
        var first = SoldierProfile(name: SoldierProfile.clean(legacyName).isEmpty ? "Player" : SoldierProfile.clean(legacyName),
                                   look: look, wearing: wearing ?? look)
        first.career = legacyCareer()
        return Profiles(soldiers: [first], current: first.id)
    }

    func save(to file: URL = Profiles.file) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(self) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }
}

// MARK: keeping the record during a match

/// Watches the player through a match and writes what they do into their soldier's record: kills and deaths as they
/// happen (so leaving early doesn't keep a bad match off it), rounds and matches as they end, and badges the moment
/// they are earned. It reads only what every machine knows about its own player, so it works when joined to a host.
struct MatchLedger {
    var serial = -1
    var mode = RecordMode.charge
    var kills = 0, deaths = 0, headshots = 0
    var damage: Float = 0
    var roundKills = 0
    var round = 0
    var scores = [0, 0]
    var finished = false
    /// Charge: the most enemies standing while the player was their side's last one alive, this round.
    var clutchAgainst = 0
    /// Territory: kills since the player last died, and areas taken this match.
    var streak = 0
    var captures = 0
    /// Badges already counted this match. One a round can be earned again next round, and one a life next life.
    var awarded = Set<String>()
    static let roundBadges: Set<String> = ["ch_ace", "ch_quad", "ch_triple", "ch_clutch"]
    static let lifeBadges: Set<String> = ["tr_rampage", "tr_streak"]

    /// What happened since the last look, for the soldier's record.
    struct Step {
        var kills = 0, deaths = 0, headshots = 0
        var damage = 0.0
        var roundWon: Bool?
        var matchEnded = false
        var won = false
        var placement = 0
        var badges: [String] = []
        var matchKills = 0
        var matchDamage = 0.0
    }

    /// Reads the player now. `serial` changes with every match started, which starts the counts again.
    mutating func observe(_ game: Game) -> Step? {
        guard let p = game.player else { return nil }
        let m = RecordMode(game.mode)
        if game.matchSerial != serial {
            serial = game.matchSerial
            mode = m
            kills = p.matchKills
            deaths = p.deaths
            headshots = p.matchHeadshots
            damage = p.matchDamage
            roundKills = p.roundKills
            round = game.roundNumber
            scores = game.scores
            finished = game.matchOver
            clutchAgainst = 0
            streak = 0
            captures = 0
            awarded = []
            return nil
        }
        var step = Step()
        // Anything that went down was started again under the same match: start counting from there.
        func delta(_ now: Int, _ was: inout Int) -> Int {
            let d = now >= was ? now - was : now
            was = now
            return d
        }
        step.kills = delta(p.matchKills, &kills)
        step.deaths = delta(p.deaths, &deaths)
        step.headshots = delta(p.matchHeadshots, &headshots)
        let dd = p.matchDamage >= damage ? p.matchDamage - damage : p.matchDamage
        damage = p.matchDamage
        step.damage = Double(dd)
        step.matchKills = p.matchKills
        step.matchDamage = Double(p.matchDamage)
        if step.deaths > 0 {
            streak = 0
            awarded.subtract(MatchLedger.lifeBadges)
        }
        streak += step.kills

        switch mode {
        case .royale:
            if p.matchKills >= 20 { step.badges.append("br_20_bomb") }
            if p.matchKills >= 10 { step.badges.append("br_10") }
            if p.matchKills >= 5 { step.badges.append("br_5") }
            if p.matchDamage >= 4000 { step.badges.append("br_4k") }
            if p.matchDamage >= 2500 { step.badges.append("br_2500") }
            // Out, or the match over: the place the squad finished is settled.
            if !finished, let r = game.royale, p.kit.placement > 0 || game.matchOver {
                finished = true
                step.matchEnded = true
                step.placement = p.kit.placement > 0 ? p.kit.placement : (r.winnerSquad == p.squad ? 1 : 0)
                step.won = step.placement == 1
                if step.won { step.badges.append("br_win") }
                if step.won && r.solo { step.badges.append("br_lone_wolf") }
                if step.placement > 0 && step.placement <= 10 { step.badges.append("br_top10") }
            }
        case .charge:
            let rk = p.roundKills
            if game.roundNumber != round {
                round = game.roundNumber
                awarded.subtract(MatchLedger.roundBadges)
            }
            if rk >= 5 { step.badges.append("ch_ace") }
            if rk >= 4 { step.badges.append("ch_quad") }
            if rk >= 3 { step.badges.append("ch_triple") }
            if p.matchKills >= 30 { step.badges.append("ch_30") }
            roundKills = rk
            if game.phase == .live && p.alive {
                let mates = game.soldiers.contains { $0 !== p && $0.team == p.team && $0.alive }
                let enemies = game.soldiers.filter { $0.team != p.team && $0.alive }.count
                if !mates { clutchAgainst = Swift.max(clutchAgainst, enemies) }
            }
            if game.scores != scores {
                let mine = p.team.rawValue
                let won = game.scores[mine] > scores[mine]
                step.roundWon = won
                if won && clutchAgainst >= 3 && p.alive { step.badges.append("ch_clutch") }
                clutchAgainst = 0
                scores = game.scores
            }
            if game.phase != .live && game.phase != .ended { clutchAgainst = 0 }
        case .territory:
            if streak >= 20 { step.badges.append("tr_rampage") }
            if streak >= 10 { step.badges.append("tr_streak") }
            if p.matchKills >= 40 { step.badges.append("tr_40") }
            if p.matchKills >= 25 { step.badges.append("tr_25") }
            if p.matchKills >= 10 { step.badges.append("tr_10") }
            if captures >= 5 { step.badges.append("tr_land") }
        }
        if mode != .royale && !finished && game.matchOver {
            finished = true
            step.matchEnded = true
            step.won = game.scores[p.team.rawValue] >= game.pointsToWin
            if step.won { step.badges.append(mode == .charge ? "ch_win" : "tr_win") }
        }
        return step
    }
}

extension SoldierProfile {
    /// Writes a step of a match into the record. Says which badges were earned for the first time in this match:
    /// a badge already earned this match isn't counted again, `this` being the ones so far.
    /// Only a match the game master made up, played as it made it, earns badges (`badges`); every match goes on the
    /// record.
    mutating func apply(_ step: MatchLedger.Step, mode: RecordMode, this: inout Set<String>, badges: Bool = true) -> [Badge] {
        var r = record(mode)
        r.kills += step.kills
        r.deaths += step.deaths
        r.headshots += step.headshots
        r.damage += step.damage
        r.bestKills = Swift.max(r.bestKills, step.matchKills)
        r.bestDamage = Swift.max(r.bestDamage, step.matchDamage.rounded())
        if let won = step.roundWon {
            r.rounds += 1
            if won { r.roundsWon += 1 }
        }
        if step.matchEnded {
            r.matches += 1
            if step.won { r.wins += 1 }
            if mode == .royale && step.placement > 0 && step.placement <= 10 { r.topTen += 1 }
        }
        records[mode] = r
        return badges ? earn(step.badges, this: &this) : []
    }

    /// Counts badges, once a match each. Returns the ones new this match.
    mutating func earn(_ ids: [String], this: inout Set<String>) -> [Badge] {
        var got: [Badge] = []
        for id in ids where this.insert(id).inserted {
            guard let b = Badge.badge(id) else { continue }
            badges[id, default: 0] += 1
            got.append(b)
        }
        return got
    }
}
