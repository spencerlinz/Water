import Foundation

/// After a battle royale ends: the player's squad on show, then the champions, before the results.
enum RoyaleShowcase {
    /// Seconds after the end: a moment to take in the last fight, the player's squad, the champions, then results.
    static let squadStart: Float = 2.5
    static let championsStart: Float = 9
    static let end: Float = 16

    struct Shown {
        var squad: Int
        var champions: Bool
        var title: String
        var subtitle: String
    }

    /// What's on show `t` seconds after the match ended, or nil before it starts and once it's done. A squad that won
    /// is shown once, as the champions.
    static func shown(_ game: Game, _ r: RoyaleState, t: Float) -> Shown? {
        guard t >= squadStart, t < end, let p = game.player else { return nil }
        // Zombie mode: the squad, and how far it got (`Zombies.swift`).
        if let z = r.zombies {
            let lived = Swift.max(0, z.wave - 1)
            return t < championsStart ? Shown(squad: p.squad, champions: false, title: "YOUR SQUAD",
                                              subtitle: "LIVED THROUGH \(lived) WAVE\(lived == 1 ? "" : "S")") : nil
        }
        let winner = r.winnerSquad ?? -1
        let streak = r.killstreak != nil ? "FIRST TO \(Killstreak.goal) IN A ROW" : nil
        let place = Swift.max(p.kit.placement, 1)
        if p.squad == winner {
            return Shown(squad: winner, champions: true, title: r.solo ? "CHAMPION" : "CHAMPIONS",
                         subtitle: streak ?? (r.solo ? "YOU WON, 1ST OF \(r.squadCount)" : "YOUR SQUAD WON, 1ST OF \(r.squadCount)"))
        }
        if t < championsStart {
            return Shown(squad: p.squad, champions: false, title: r.solo ? "YOU" : "YOUR SQUAD", subtitle: "PLACED #\(place) OF \(r.squadCount)")
        }
        guard winner >= 0 else { return nil }
        return Shown(squad: winner, champions: true, title: r.solo ? "CHAMPION" : "CHAMPIONS",
                     subtitle: streak ?? (r.solo ? "THE LAST ONE STANDING" : "THE LAST SQUAD STANDING"))
    }

    /// In Mech Killstreak, the mech each of the squad was last in, in their place; nil in any other match.
    static func mechs(_ game: Game, squad: Int) -> [KillstreakState.LastMech]? {
        guard let k = game.royale?.killstreak else { return nil }
        return members(game, squad: squad).map { s in
            k.last[s.id] ?? { let kind = k.pick(of: s, isPlayer: s === game.player)
                return KillstreakState.LastMech(kind: kind, loadout: .every(kind, at: 0), tide: false) }()
        }
    }

    /// The squad's members, in id order.
    static func members(_ game: Game, squad: Int) -> [Soldier] {
        game.soldiers.filter { $0.squad == squad }
    }
}
