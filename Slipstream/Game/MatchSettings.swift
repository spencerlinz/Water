import Foundation

enum BotDifficulty: Int, Codable, CaseIterable {
    case easy, normal, hard

    var label: String {
        switch self {
        case .easy: return "EASY"
        case .normal: return "NORMAL"
        case .hard: return "HARD"
        }
    }

    /// 0 is a beginner, 1 sharp reactions and tight aim.
    var skill: Float {
        switch self {
        case .easy: return 0.25
        case .normal: return 0.65
        case .hard: return 1.0
        }
    }

    var next: BotDifficulty { BotDifficulty(rawValue: (rawValue + 1) % 3)! }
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
    /// Online, soldiers are numbered in one byte (and a killer in a signed one), so a match holds at most this many.
    static let royaleOnlineMax = 120

    var mapPick: MapPick { randomMap ? .random : .map(map) }

    private enum CodingKeys: String, CodingKey {
        case map, bots, randomMap, pointsToWin, teamAllowance, underdogBonus, royaleBots, royaleSquadSize, gameMaster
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
