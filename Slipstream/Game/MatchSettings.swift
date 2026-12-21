import Foundation

/// A bot's tier, from what its three skills add up to (`BotSkills`, each 1 to 3): a newb's are 3 (1, 1, 1), a normal
/// bot's 4 to 7, a hard one's 8, an evil one's 9 (3, 3, 3). (Kept as 0 to 3, so a newb is what was saved as easy.)
enum BotDifficulty: Int, Codable, CaseIterable {
    case newb, normal, hard, evil

    var label: String {
        switch self {
        case .newb: return "NEWB"
        case .normal: return "NORMAL"
        case .hard: return "HARD"
        case .evil: return "EVIL"
        }
    }

    /// What its skills add up to.
    var totals: ClosedRange<Int> {
        switch self {
        case .newb: return 3...3
        case .normal: return 4...7
        case .hard: return 8...8
        case .evil: return 9...9
        }
    }

    /// The old single number, 0 a beginner and 1 sharp (what the match recorder notes, and the map's own people use).
    var skill: Float {
        switch self {
        case .newb: return 0.25
        case .normal: return 0.65
        case .hard: return 0.85
        case .evil: return 1.0
        }
    }

    var next: BotDifficulty { BotDifficulty(rawValue: (rawValue + 1) % BotDifficulty.allCases.count)! }

    /// A bot set to a tier by its aim alone, moving and playing as a normal bot does: for the duels that measure aim.
    var byAim: BotSkills { BotSkills(movement: 2, aim: self == .newb ? 1 : self == .normal ? 2 : 3, strategy: 2) }
}

/// A bot's three skills, each from 1 (a beginner's) to 3: how it moves (sidestepping in a fight, running, a hop when
/// shot), how it aims (`BotAim`), and how it plays (grenades, how far it hears, how long it keeps after someone it
/// lost sight of, whom it goes for). See `Bot.swift`.
struct BotSkills: Equatable {
    var movement = 2
    var aim = 2
    var strategy = 2

    var total: Int { movement + aim + strategy }
    /// The tier they add up to.
    var tier: BotDifficulty { BotDifficulty.allCases.first { $0.totals.contains(total) } ?? .normal }
    /// "M2 A3 S1"
    var label: String { "M\(movement) A\(aim) S\(strategy)" }

    /// Every set of skills there is.
    static let all: [BotSkills] = (1...3).flatMap { m in (1...3).flatMap { a in (1...3).map { s in BotSkills(movement: m, aim: a, strategy: s) } } }

    /// A bot's skills for a tier: any set that adds up to one of its totals, each as likely as the next.
    static func roll(_ tier: BotDifficulty) -> BotSkills {
        let fits = all.filter { tier.totals.contains($0.total) }
        return fits[Int.random(in: 0..<fits.count, using: &simRandom)]
    }

    /// A royale's bot: each skill on its own, round `skill` (0 to 1), a little either way.
    static func around(_ skill: Float, jitter: () -> Float) -> BotSkills {
        func level() -> Int {
            let v = skill + jitter()
            return v < 0.45 ? 1 : v < 0.8 ? 2 : 3
        }
        return BotSkills(movement: level(), aim: level(), strategy: level())
    }
}

/// A choice of map in the lobby: a particular one, or whichever comes up when the match starts.
enum MapPick: Equatable {
    case map(MapID)
    case random

    private static let randomCode: UInt8 = 255

    /// For the wire: 0 means no pick at all.
    var code: UInt8 {
        switch self {
        case .map(let id): return UInt8((MapID.allCases.firstIndex(of: id) ?? 0) + 1)
        case .random: return MapPick.randomCode
        }
    }

    init?(code: UInt8) {
        if code == MapPick.randomCode {
            self = .random
        } else if code > 0, Int(code) <= MapID.allCases.count {
            self = .map(MapID.allCases[Int(code) - 1])
        } else {
            return nil
        }
    }
}

/// How a match is set up: the map, each team's bots and the rules. Humans play in addition to the bots listed here.
struct MatchSettings: Codable, Equatable {
    static let maxBotsPerTeam = 32
    static let pointsRange = 1...30
    static var allowanceRange: ClosedRange<Int> { 1...(NetProtocol.maxPlayers - 1) }

    var map = MapID.saltline
    /// One entry per bot, indexed by Team.rawValue.
    var bots: [[BotDifficulty]] = [Array(repeating: .normal, count: 4), Array(repeating: .normal, count: 5)]
    /// Pick a map when the match starts instead of playing `map`.
    var randomMap = false
    /// Rounds a team must win to take the match.
    var pointsToWin = 8
    /// The most people one team may have over the other. Bots don't count: the host sets those by hand.
    var teamAllowance = 2
    /// The host's underdog bonus: a team that loses three rounds in a row has the most money there is for the next
    /// one. Off unless the host turns it on.
    var underdogBonus = false
    /// Bots in a battle royale, besides the people: up to 300 alone; online the whole match holds `royaleOnlineMax`.
    var royaleBots = 99
    static let royaleBotsRange = 0...300
    /// How many to a squad in a battle royale: 1 plays solo, every soldier for themselves.
    var royaleSquadSize = 3
    static let royaleSquadSizes = [1, 2, 3]
    /// Let the game master pick each match, one after another (playing alone).
    var gameMaster = false
    /// Zombie mode: how many in the one squad, people and bots together (`Zombies.swift`).
    var zombieSquad = 8
    static let zombieSquadMax = 15
    static let zombieSquadRange = 1...zombieSquadMax
    /// Mech Killstreak: how many squads (of `royaleSquadSize`), people and bots together (`MechKillstreak.swift`).
    var killstreakSquads = Killstreak.defaultSquads
    /// Mech Killstreak: the mech the player picked last (its place in `Killstreak.kinds`), to start in next time.
    var killstreakMech = 0
    /// Downpour: how many on each side, people and bots together (`Downpour.swift`), and the sidearm the player starts
    /// with, its place in `Downpour.sidearms` (the P9 or the HOWDAH).
    var downpourSide = Downpour.defaultSide
    var downpourSidearm = 0
    /// Online, soldiers are numbered in one byte (and a killer in a signed one), so a match holds at most this many.
    static let royaleOnlineMax = 120

    var mapPick: MapPick { randomMap ? .random : .map(map) }
    /// The weather and time of day the host wants for the next match (`WeatherPick.code`). Chance unless the host
    /// picks one in the lobby, and back to chance once that match starts: never saved, so every session starts random.
    var weather: UInt8 = WeatherPick.random.code
    var weatherPick: WeatherPick {
        get { WeatherPick(code: weather) }
        set { weather = newValue.code }
    }

    private enum CodingKeys: String, CodingKey {
        case map, bots, randomMap, pointsToWin, teamAllowance, underdogBonus, royaleBots, royaleSquadSize, gameMaster, zombieSquad, killstreakSquads,
             killstreakMech, downpourSide, downpourSidearm
    }

    private static let key = "matchSettings"

    static func load() -> MatchSettings {
        guard let data = UserDefaults.standard.data(forKey: key),
              let s = try? JSONDecoder().decode(MatchSettings.self, from: data), s.bots.count == 2 else { return MatchSettings() }
        return s
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: MatchSettings.key) }
    }

    mutating func setBotCount(_ count: Int, team: Team) {
        let n = Swift.min(Swift.max(count, 0), MatchSettings.maxBotsPerTeam)
        var list = bots[team.rawValue]
        while list.count < n { list.append(list.last ?? .normal) }
        if list.count > n { list.removeLast(list.count - n) }
        bots[team.rawValue] = list
    }
}

extension MatchSettings {
    /// Settings saved by an older version keep what they have and take the defaults for the rest.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        map = try c.decode(MapID.self, forKey: .map)
        bots = try c.decode([[BotDifficulty]].self, forKey: .bots)
        randomMap = try c.decodeIfPresent(Bool.self, forKey: .randomMap) ?? false
        pointsToWin = try c.decodeIfPresent(Int.self, forKey: .pointsToWin) ?? 8
        teamAllowance = try c.decodeIfPresent(Int.self, forKey: .teamAllowance) ?? 2
        underdogBonus = try c.decodeIfPresent(Bool.self, forKey: .underdogBonus) ?? false
        royaleBots = try c.decodeIfPresent(Int.self, forKey: .royaleBots) ?? 99
        let size = try c.decodeIfPresent(Int.self, forKey: .royaleSquadSize) ?? 3
        royaleSquadSize = MatchSettings.royaleSquadSizes.contains(size) ? size : 3
        gameMaster = try c.decodeIfPresent(Bool.self, forKey: .gameMaster) ?? false
        let squad = try c.decodeIfPresent(Int.self, forKey: .zombieSquad) ?? 8
        zombieSquad = Swift.min(Swift.max(squad, MatchSettings.zombieSquadRange.lowerBound), MatchSettings.zombieSquadMax)
        let squads = try c.decodeIfPresent(Int.self, forKey: .killstreakSquads) ?? Killstreak.defaultSquads
        killstreakSquads = Swift.min(Swift.max(squads, Killstreak.squadsRange.lowerBound), Killstreak.squadsRange.upperBound)
        let mech = try c.decodeIfPresent(Int.self, forKey: .killstreakMech) ?? 0
        killstreakMech = Swift.min(Swift.max(mech, 0), Killstreak.kinds.count - 1)
        let side = try c.decodeIfPresent(Int.self, forKey: .downpourSide) ?? Downpour.defaultSide
        downpourSide = Swift.min(Swift.max(side, Downpour.sideRange.lowerBound), Downpour.sideRange.upperBound)
        let sidearm = try c.decodeIfPresent(Int.self, forKey: .downpourSidearm) ?? 0
        downpourSidearm = Swift.min(Swift.max(sidearm, 0), Downpour.sidearms.count - 1)
    }

    /// Can someone join `team`, with `people` already on each side not counting them? Joining the smaller side is
    /// always fine, even if the host has since made the allowance too small for the teams as they stand.
    static func allowsJoining(_ team: Team, people: [Int], allowance: Int) -> Bool {
        people[team.rawValue] + 1 - people[team.other.rawValue] <= allowance
    }

    func teamsFit(people: [Int]) -> Bool {
        abs(people[0] - people[1]) <= teamAllowance
    }
}

/// Names for bots, enough for the largest teams. Attackers take from the front, defenders from the back half.
enum BotNames {
    static let attackers = ["Marlow", "Ibarra", "Kessler", "Tanaka", "Novak", "Brandt", "Castel", "Doyle", "Ferro", "Gale", "Hanley", "Iverson",
                            "Jarrett", "Keane", "Lowell", "Mercer", "Nolan", "Ortega", "Pryce", "Quill", "Rask", "Silva", "Teague", "Ulrich",
                            "Varga", "Wren", "Yates", "Zeller", "Abara", "Bishop", "Crane", "Duarte", "Ellis"]
    static let defenders = ["Okafor", "Reyes", "Volkov", "Lindqvist", "Haddad", "Amari", "Baptiste", "Chen", "Dahl", "Eriksen", "Farrow", "Grimes",
                            "Holt", "Ito", "Janssen", "Kato", "Lund", "Moreau", "Nakata", "Oduya", "Petrov", "Rahman", "Sato", "Tolan",
                            "Unger", "Vance", "Weiss", "Xiong", "Yilmaz", "Zhou", "Adler", "Brennan", "Cortez"]
}
