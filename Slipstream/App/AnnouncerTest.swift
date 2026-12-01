import Foundation

/// The announcer's watcher (`Announcer.swift`) fed each kind of match's moments by hand: what it says at each, and that
/// it says nothing when nothing has happened. Part of `--feature-test`.
enum AnnouncerTest {
    static func run(_ report: (String, Bool, String) -> Void) {
        func check(_ name: String, _ ok: Bool, _ detail: String = "") { report(name, ok, detail) }
        func names(_ lines: [AnnouncerLine]) -> String { "[" + lines.map(\.rawValue).joined(separator: ", ") + "]" }

        // A charge match.
        do {
            let g = Game(map: GameMap(id: .saltline))
            g.setupTeams(player: CharacterRoster.fallback, name: "Tester")
            g.startMatch()
            let me = g.player!
            let us = me.team.rawValue, them = me.team.other.rawValue
            var w = AnnouncerWatch()
            func said(_ expected: [AnnouncerLine], _ name: String) {
                let got = w.observe(g)
                check("announcer, charge: " + name, got == expected, names(got))
            }
            said([.chargeWelcome], "a new match is welcomed")
            said([], "and nothing more while nothing happens")
            g.phase = .live
            said([.roundStart], "the round going live")
            g.bombPlanted = true
            g.phase = .planted
            said([me.team == .attackers ? .plantedAttack : .plantedDefend], "the charge planted, said to the player's side")
            g.scores[Team.defenders.rawValue] += 1
            g.phase = .ended
            said([.defused, me.team == .defenders ? .roundWon : .roundLost], "the defenders take the round with it down: defused, and the round")
            g.bombPlanted = false
            g.roundNumber += 1
            g.phase = .freeze
            g.scores[them] = g.pointsToWin - 1
            said([.roundLost, .matchPointThem], "a round lost, and their match point as the next begins")
            g.phase = .live
            said([.roundStart], "live again")
            for s in g.soldiers where s.team == me.team && s !== me { s.alive = false }
            said([.lastOne], "the last of the player's side")
            said([], "once")
            g.scores[them] = g.pointsToWin
            g.matchOver = true
            g.phase = .ended
            said([.matchLost], "the deciding round is the match, not the round")
            _ = us
            g.startMatch()
            said([.chargeWelcome], "the next match is welcomed again")
        }

        // A territory match.
        do {
            let g = Game(map: GameMap(id: .timberfall))
            g.setupTeams(player: CharacterRoster.fallback, name: "Tester")
            g.startMatch()
            let me = g.player!
            let us = me.team.rawValue, them = me.team.other.rawValue
            var w = AnnouncerWatch()
            func said(_ expected: [AnnouncerLine], _ name: String) {
                let got = w.observe(g)
                check("announcer, territory: " + name, got == expected, names(got))
            }
            said([.territoryWelcome], "a new match is welcomed")
            g.phase = .live
            said([.roundStart], "going live")
            if let k = g.areaOwner.firstIndex(where: { $0 != us }), let k2 = g.areaOwner.indices.last(where: { $0 != k }) {
                g.areaOwner[k] = us
                said([.areaTaken], "ground taken")
                g.areaOwner[k2] = them == g.areaOwner[k2] ? us : them
                said([], "and not another a moment later")
                g.time += 6
                g.areaOwner[k] = them
                said([.areaLost], "ground lost, a while after")
            } else {
                check("announcer, territory: the map has areas to take", false, "\(g.areaOwner)")
            }
            g.tickets[them] = g.startTickets * 0.2
            said([.pointsLowThem], "their points running low")
            said([], "once")
            g.scores[us] = 1
            g.matchOver = true
            g.phase = .ended
            said([.matchWon], "the match won")
        }

        // A battle royale.
        do {
            let map = GameMap(id: .timberfall)
            if map.royale == nil { map.royale = RoyaleSim.makeTestLayout(map) }
            let g = Game(map: map)
            g.setupRoyale(player: CharacterRoster.fallback, squads: 12, size: 3, seed: 9)
            let r = g.royale!
            let me = g.player!
            var w = AnnouncerWatch()
            func said(_ expected: [AnnouncerLine], _ name: String) {
                let got = w.observe(g)
                check("announcer, battle royale: " + name, got == expected, names(got))
            }
            said([.royaleWelcome], "welcomed aboard the ship")
            for s in g.soldiers where s.kit.aboard { g.leaveShip(s, r) }
            r.phase = .live
            said([], "nothing for the jump")
            r.shrinking = true
            said([.ringClosing], "a ring closing")
            r.shrinking = false
            r.squadsLeft = 10
            said([.tenSquads], "ten squads left")
            if let mate = g.soldiers.first(where: { $0.squad == me.squad && $0 !== me && !$0.npc }) {
                mate.alive = false
                said([], "a squadmate down and out")
                mate.alive = true
                said([.mateBack], "and bought back")
            }
            r.stage = r.stages.count - 1
            r.shrinking = true
            said([.finalRing], "the final ring")
            me.kit.placement = 6
            said([.youreOut], "the squad out")
            said([], "once")
        }
    }
}
