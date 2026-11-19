import Foundation

/// One card on the screen shown between rounds: who led the round in something, and how their round went. At the end
/// of a match the cards are for the whole match, and then one more comes in on its own, for whoever had the worst
/// kills-to-deaths ratio.
struct RoundHighlight: Equatable {
    enum Kind: UInt8, CaseIterable {
        case kills, damage, headshots, worstKD

        var word: String {
            switch self {
            case .kills: return "KILLS"
            case .damage: return "DAMAGE"
            case .headshots: return "HEADSHOTS"
            case .worstKD: return "K/D RATIO"
            }
        }
    }

    var kind: Kind
    var soldier: UInt8
    var kills: UInt16
    var damage: UInt16
    var headshots: UInt16
    /// Only on the match's cards.
    var deaths: UInt16 = 0

    /// The number a card counts up to. The worst card shows its `ratio` instead.
    var value: Int {
        switch kind {
        case .kills: return Int(kills)
        case .damage: return Int(damage)
        case .headshots: return Int(headshots)
        case .worstKD: return 0
        }
    }

    /// Kills for each death, a match without a death counting as one.
    var ratio: Float { Float(kills) / Float(Swift.max(deaths, 1)) }
}

extension Game {
    /// The result is announced for this long before the cards come in.
    static let bannerTime: Float = 2.5
    static let highlightTime: Float = 6.5
    /// At the end of a match the best cards give way to the worst kills-to-deaths ratio, on its own, for this long.
    static let worstTime: Float = 6.5

    /// What a card says about someone.
    typealias CardStats = (kills: Int, damage: Float, headshots: Int, deaths: Int)

    func roundHighlights() -> [RoundHighlight] {
        leaderCards { ($0.roundKills, $0.roundDamage, $0.roundHeadshots, 0) }
    }

    /// The last round's cards are the whole match's: who led it in each thing, then whoever had the worst
    /// kills-to-deaths ratio. Only someone who died can have that one. Ties go to whoever died more, then to whoever
    /// did less damage, then to the lower id.
    func matchHighlights() -> [RoundHighlight] {
        func stats(_ s: Soldier) -> CardStats { (s.matchKills, s.matchDamage, s.matchHeadshots, s.deaths) }
        func misery(_ s: Soldier) -> (Float, Float, Float) {
            (-Float(s.matchKills) / Float(s.deaths), Float(s.deaths), -s.matchDamage.rounded())
        }
        var worst: Soldier?
        for s in soldiers where s.deaths > 0 {
            if let w = worst, misery(s) <= misery(w) { continue }
            worst = s
        }
        var cards = leaderCards(stats)
        if let s = worst { cards.append(card(.worstKD, s, stats(s))) }
        return cards
    }

    /// A card for each thing anyone actually did, so a round with no headshots has no headshot card and a round nobody
    /// fired in has none at all. Ties go to whoever did more of the other things, then to the lower id.
    private func leaderCards(_ stats: (Soldier) -> CardStats) -> [RoundHighlight] {
        func leader(_ kind: RoundHighlight.Kind, _ score: (CardStats) -> (Float, Float, Float)) -> RoundHighlight? {
            var best: Soldier?
            var bestScore: (Float, Float, Float) = (0, 0, 0)
            for s in soldiers {
                let v = score(stats(s))
                if v.0 > 0 && v > bestScore {
                    best = s
                    bestScore = v
                }
            }
            return best.map { card(kind, $0, stats($0)) }
        }
        return [
            leader(.kills) { (Float($0.kills), $0.damage, Float($0.headshots)) },
            leader(.damage) { ($0.damage.rounded(), Float($0.kills), Float($0.headshots)) },
            leader(.headshots) { (Float($0.headshots), Float($0.kills), $0.damage) },
        ].compactMap { $0 }
    }

    private func card(_ kind: RoundHighlight.Kind, _ s: Soldier, _ stats: CardStats) -> RoundHighlight {
        RoundHighlight(kind: kind, soldier: UInt8(clamping: s.id), kills: UInt16(clamping: stats.kills),
                       damage: UInt16(clamping: Int(stats.damage.rounded())), headshots: UInt16(clamping: stats.headshots),
                       deaths: UInt16(clamping: stats.deaths))
    }

    /// The cards that come in together: a round's, or at the end of a match its best.
    var bestCards: [RoundHighlight] { highlights.filter { $0.kind != .worstKD } }
    /// At the end of a match, the one that comes in after them.
    var worstCard: RoundHighlight? { highlights.first { $0.kind == .worstKD } }

    /// How long the cards are up: the best for `highlightTime`, then the worst, if there is one, for `worstTime`.
    var cardsTime: Float {
        (bestCards.isEmpty ? 0 : Game.highlightTime) + (worstCard == nil ? 0 : Game.worstTime)
    }

    /// Seconds since the cards came in, or nil when they aren't up.
    var highlightAge: Float? {
        let length = cardsTime
        guard phase == .ended, !highlights.isEmpty, phaseTime > 0, phaseTime <= length else { return nil }
        return length - phaseTime
    }

    /// Seconds since the worst card came in, once the best have gone, or nil.
    var worstAge: Float? {
        guard let age = highlightAge, worstCard != nil else { return nil }
        let best: Float = bestCards.isEmpty ? 0 : Game.highlightTime
        return age >= best ? age - best : nil
    }

    /// At the end of a match the final scoreboard waits for the last round's cards.
    var matchResultsShowing: Bool {
        matchOver && (highlights.isEmpty || phaseTime <= 0)
    }

    /// The character whose look a card shows.
    func portraitOutfit(of h: RoundHighlight) -> String {
        let i = Int(h.soldier)
        if i < characterIDs.count, CharacterRoster.character(id: characterIDs[i]) != nil || CharacterLook.isLook(characterIDs[i]) { return characterIDs[i] }
        let team = i < soldiers.count ? soldiers[i].team : Team.attackers
        return (CharacterRoster.all.first { $0.team == team } ?? CharacterRoster.fallback).id
    }

    /// The picture on a card: the character, or on the worst card the character hanging their head.
    func portraitID(of h: RoundHighlight) -> String {
        portraitOutfit(of: h) + (h.kind == .worstKD ? "-sad" : "")
    }
}
