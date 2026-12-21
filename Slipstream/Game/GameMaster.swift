import Foundation

/// The kinds of match: rounds over a charge, a fight for territory, a battle royale, and Mech Royale (the battle royale
/// on big Austin's walled hexes, `HexRoyale.swift`), and zombies (one squad against waves of the dead, at night on
/// Timberfall, `Zombies.swift`), and Mech Killstreak (squads of mechs on big Austin, open, first to a streak of 20,
/// `MechKillstreak.swift`). The map decides which.
enum GameKind: Int, CaseIterable {
    case charge, territory, royale, mechRoyale, zombies, mechKillstreak, downpour

    /// Either battle royale: squads, bots and a drop. (Downpour is built on the battle royale too: two sides as two
    /// squads, `Downpour.swift`.)
    var isRoyale: Bool { self == .royale || self == .mechRoyale || self == .mechKillstreak || self == .downpour }

    var title: String {
        switch self {
        case .charge: return "CHARGE"
        case .territory: return "TERRITORY"
        case .royale: return "BATTLE ROYALE"
        case .mechRoyale: return "MECH ROYALE"
        case .zombies: return "ZOMBIES"
        case .mechKillstreak: return "MECH KILLSTREAK"
        case .downpour: return "DOWNPOUR"
        }
    }

    /// One line on what playing it is like.
    var pitch: String {
        switch self {
        case .charge: return "Rounds: plant the charge or stop it. Buy between rounds."
        case .territory: return "Take and hold ground. Pick a class, come back when you fall."
        case .royale: return "Drop in, find a gun, be the last one standing."
        case .mechRoyale: return "Big Austin in 19 walled hexes. Survive each one or be bombed."
        case .zombies: return "One squad of up to 15 against waves of the dead, all night long."
        case .mechKillstreak: return "Pick a mech, fight other squads. First to 20 kills without all dying wins."
        case .downpour: return "Two sides grind through their lives. Buy a mech and it drops from the sky."
        }
    }

    var maps: [MapID] { MapID.allCases.filter { $0.kind == self } }
}

extension MapID {
    var kind: GameKind {
        self == .timberfallNight ? .zombies : self == .austinKillstreak ? .mechKillstreak : self == .austinDownpour ? .downpour : self == .austin ? .mechRoyale
            : isRoyale ? .royale : isTerritory ? .territory : .charge
    }

    /// The blurb without the kind it opens with, for where the kind is already plain.
    var shortBlurb: String {
        for lead in ["Battle royale: ", "Mech Royale: ", "Territory: ", "Zombies: ", "Mech Killstreak: ", "Downpour: "] where blurb.hasPrefix(lead) {
            let rest = blurb.dropFirst(lead.count)
            return rest.prefix(1).uppercased() + rest.dropFirst()
        }
        return blurb
    }
}

/// The game master: one match after another, each made up as the last ends. It keeps the kinds turning over (never
/// the same kind three times running, rarely twice), moves round the maps, and sets how big and how hard each match
/// is from how the last ones went: win and the next is harder, lose and it eases off.
struct GameMaster {
    /// A match as the game master makes it up.
    struct Plan: Equatable {
        var map: MapID
        var pointsToWin: Int
        /// Bots on each side, by team: attackers, defenders.
        var bots: [[BotDifficulty]]
        var royaleBots: Int
        var squadSize: Int
        /// How well the royale's bots play, 0 to 1.
        var royaleSkill: Float

        var kind: GameKind { map.kind }

        var title: String { "\(kind.title) ON \(map.title.uppercased())" }

        /// Its size and rules in a line.
        func detail(playerTeam: Team) -> String {
            switch kind {
            case .charge, .territory:
                let mine = bots[playerTeam.rawValue].count + 1, theirs = bots[playerTeam.other.rawValue].count
                let goal = kind == .charge ? "First to \(pointsToWin) rounds" : "\(pointsToWin * Game.ticketsPerPoint) tickets each"
                return "\(goal)  -  \(mine) v \(theirs)  -  \(GameMaster.label(bots[playerTeam.other.rawValue])) bots"
            case .royale, .mechRoyale:
                let squads = squadSize == 1 ? "solo" : squadSize == 2 ? "duos" : "trios"
                let skill = royaleSkill < 0.5 ? "easy" : royaleSkill < 0.68 ? "normal" : "hard"
                // Mech Royale always has the most a match holds.
                return "\(kind == .mechRoyale ? HexRules.players : royaleBots + 1) players  -  \(squads)  -  \(skill) bots"
            case .zombies:
                return "A squad of \(squadSize)  -  waves of the dead until the squad falls"
            case .mechKillstreak:
                let squads = squadSize == 1 ? "solo" : squadSize == 2 ? "duos" : "trios"
                return "Mechs only  -  \(squads)  -  first squad to a streak of \(Killstreak.goal)"
            case .downpour:
                return "\(squadSize) v \(squadSize)  -  hired guns  -  \(Downpour.livesPerPlayer) lives a player"
            }
        }
    }

    /// How hard the matches are, 0 to 1: up after a win, down after a loss.
    private(set) var challenge: Float = 0.45
    /// What has been played, latest last.
    private(set) var played: [Plan] = []
    private(set) var wins = 0
    private(set) var games = 0
    private var rng = SystemRandomNumberGenerator()

    /// How a match just played went: won or not, and for a royale, the place as a share of the field (0 first, 1 last).
    mutating func record(_ plan: Plan, won: Bool, place: Float? = nil) {
        games += 1
        if won { wins += 1 }
        var change: Float = won ? 0.1 : -0.1
        if let place {
            change = place <= 0.1 ? 0.12 : place <= 0.5 ? 0.04 : place <= 0.75 ? -0.08 : -0.12
        }
        challenge = Swift.min(Swift.max(challenge + change, 0.1), 0.9)
    }

    /// The match after the ones played so far (`played` gets it once it starts: see `begin`).
    mutating func next(playerTeam: Team) -> Plan {
        let kind = pickKind()
        let map = pickMap(kind)
        var plan = Plan(map: map, pointsToWin: 4, bots: [[], []], royaleBots: 59, squadSize: 3, royaleSkill: 0.6)
        switch kind {
        case .charge:
            plan.pointsToWin = Int.random(in: 3...5, using: &rng)
            let side = Int.random(in: 3...5, using: &rng)
            plan.bots = teams(side: side, playerTeam: playerTeam)
        case .territory:
            plan.pointsToWin = Int.random(in: 3...5, using: &rng)
            let side = Int.random(in: 6...10, using: &rng)
            plan.bots = teams(side: side, playerTeam: playerTeam)
        case .zombies:
            // Never picked (`pickKind`), but whole all the same.
            plan.squadSize = MatchSettings.zombieSquadMax
        case .mechKillstreak:
            // Never picked (`pickKind`) either: chosen from the menu.
            plan.squadSize = pickSquadSize()
        case .downpour:
            // Never picked (`pickKind`) either: chosen from the menu.
            plan.squadSize = Downpour.defaultSide
        case .royale, .mechRoyale:
            plan.squadSize = pickSquadSize()
            var low: Float = 69, high: Float = 99
            if map == .austinCompact {
                low = 39
                high = 69
            } else if map == .hillCountry {
                low = 49
                high = 79
            }
            let share: Float = 0.3 + 0.7 * challenge
            let jitter: Float = Float.random(in: 0.85...1, using: &rng)
            let count: Float = low + (high - low) * share * jitter
            plan.royaleBots = Int(count.rounded())
            plan.royaleSkill = 0.4 + 0.45 * challenge
        }
        return plan
    }

    /// A plan has started: it counts as played from now.
    mutating func begin(_ plan: Plan) {
        played.append(plan)
        if played.count > 12 { played.removeFirst(played.count - 12) }
    }

    static func label(_ list: [BotDifficulty]) -> String {
        guard !list.isEmpty else { return "no" }
        let hard = list.filter { $0 == .hard || $0 == .evil }.count, newb = list.filter { $0 == .newb }.count
        if list.allSatisfy({ $0 == .evil }) { return "evil" }
        if hard * 2 > list.count { return "hard" }
        if newb * 2 > list.count { return "newb" }
        return hard > 0 ? "normal and hard" : newb > 0 ? "newb and normal" : "normal"
    }

    // MARK: choosing

    private mutating func pickKind() -> GameKind {
        let recent = played.suffix(3).map(\.kind)
        // Mech Royale is the longest match (about twenty minutes): it comes up less often.
        var weights: [GameKind: Float] = [.charge: 1, .territory: 0.85, .royale: 1, .mechRoyale: 0.6]
        if let last = recent.last { weights[last, default: 1] *= 0.15 }
        if recent.count >= 2 { weights[recent[recent.count - 2], default: 1] *= 0.6 }
        // A couple of short team matches in a row, and the big one is due.
        if recent.suffix(2).count == 2 && !recent.suffix(2).contains(where: \.isRoyale) { weights[.royale, default: 1] *= 1.6 }
        if recent.count >= 2 && recent.suffix(2).allSatisfy({ $0 == recent.last }) { weights[recent.last!] = 0 }
        var options: [(GameKind, Float)] = []
        // Zombies is a night in of its own, chosen from the menu, not one match among others; Mech Killstreak too.
        for k in GameKind.allCases where k != .zombies && k != .mechKillstreak && k != .downpour { options.append((k, weights[k] ?? 1)) }
        return weighted(options)
    }

    private mutating func pickMap(_ kind: GameKind) -> MapID {
        let recent = Set(played.suffix(4).map(\.map))
        var maps = kind.maps.filter { !recent.contains($0) }
        if maps.isEmpty { maps = kind.maps.filter { $0 != played.last?.map } }
        if maps.isEmpty { maps = kind.maps }
        // The compact city plays quickest: it comes up most.
        var options: [(MapID, Float)] = []
        for m in maps {
            let w: Float = m == .austinCompact ? 2 : m == .hillCountry ? 1.5 : 1
            options.append((m, w))
        }
        return weighted(options)
    }

    private mutating func pickSquadSize() -> Int {
        let last = played.last { $0.kind.isRoyale }?.squadSize
        var options: [(Int, Float)] = [(1, 1), (2, 0.8), (3, 1)]
        for i in options.indices where options[i].0 == last { options[i].1 *= 0.4 }
        return weighted(options)
    }

    /// Both teams for a side of `side`: the player's side one bot short (the player makes it up), the other side as
    /// hard as the challenge, one bigger when the challenge is high.
    private mutating func teams(side: Int, playerTeam: Team) -> [[BotDifficulty]] {
        let theirs = Swift.min(side + (challenge > 0.7 ? 1 : 0), MatchSettings.maxBotsPerTeam)
        var enemy: [BotDifficulty] = []
        for _ in 0..<theirs {
            let v = challenge + Float.random(in: -0.15...0.15, using: &rng)
            enemy.append(v < 0.33 ? .newb : v < 0.66 ? .normal : v < 0.92 ? .hard : .evil)
        }
        let friends = Array(repeating: BotDifficulty.normal, count: Swift.max(side - 1, 0))
        var bots: [[BotDifficulty]] = [[], []]
        bots[playerTeam.rawValue] = friends
        bots[playerTeam.other.rawValue] = enemy
        return bots
    }

    private mutating func weighted<T>(_ options: [(T, Float)]) -> T {
        var total: Float = 0
        for o in options { total += o.1 }
        var pick = Float.random(in: 0..<Swift.max(total, 1e-6), using: &rng)
        for (value, w) in options {
            if pick < w { return value }
            pick -= w
        }
        return options[options.count - 1].0
    }
}
