import Foundation

/// The best zombie night on this Mac, shown on the main menu: how many waves the squad lived through, how many of the
/// dead it put down, and who played it. People only: the squad's bots are never named. Kept in the Mac's defaults, and
/// written only from a night someone played (`GameView`), never by a test or a bot playing for the player.
struct ZombieRecord: Codable, Equatable {
    var waves: Int
    var killed: Int
    var names: [String]
    /// How many the squad was, people and bots.
    var squad: Int
    var date: Date

    static let key = "zombieBestNight"

    /// The night as it stands: waves lived through (all those before the one being fought, or every one so far in a
    /// breather) and the dead put down, with the people who played it. Nil without anyone to name.
    init?(_ z: ZombieState, people: [String], date: Date = Date()) {
        guard !people.isEmpty else { return nil }
        waves = z.phase == .breather ? z.wave : Swift.max(0, z.wave - 1)
        killed = z.killed
        names = people
        squad = z.squadSize
        self.date = date
    }

    /// Better than another: more waves, or as many and more of the dead.
    func beats(_ o: ZombieRecord?) -> Bool {
        guard let o else { return true }
        return waves != o.waves ? waves > o.waves : killed > o.killed
    }

    static func load(_ d: UserDefaults = .standard) -> ZombieRecord? {
        d.data(forKey: key).flatMap { try? JSONDecoder().decode(ZombieRecord.self, from: $0) }
    }

    func save(_ d: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { d.set(data, forKey: ZombieRecord.key) }
    }
}

extension Game {
    /// The people in a zombie night's squad, never its bots: the player, those playing from another Mac (on the host),
    /// and anyone in it by a name from the lobby, which is how a client knows them. The player first.
    func zombiePeople(lobby: Set<String>) -> [String] {
        var out: [String] = []
        if let p = player, p.zombie == nil { out.append(p.name) }
        for s in soldiers where !s.npc && s.zombie == nil && s !== player && (s.isPlayer || s.remoteControlled || lobby.contains(s.name)) {
            if !out.contains(s.name) { out.append(s.name) }
        }
        return out
    }
}
