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

        // Zombie mode: the night and its waves called by `zombieTell`, the rest by the watcher.
        do {
            let g = Game(map: GameMap(id: .timberfallNight))
            g.setupRoyale(player: CharacterRoster.fallback, size: 4, players: 4, seed: 5, skill: 0.5)
            if let r = g.royale, let z = r.zombies, let me = g.player {
                var told: [AnnouncerLine] = []
                g.onSound = { if case let .announce(line) = $0 { told.append(line) } }
                func tells(_ expected: [AnnouncerLine], _ name: String) {
                    g.zombieTell(z)
                    check("announcer, zombies: " + name, told == expected, names(told))
                    told.removeAll()
                }
                var w = AnnouncerWatch()
                func said(_ expected: [AnnouncerLine], _ name: String) {
                    let got = w.observe(g)
                    check("announcer, zombies: " + name, got == expected, names(got))
                }
                said([], "no welcome aboard a ship, and none of the battle royale's")
                tells([.nightFalls], "the night falling")
                tells([], "once")
                z.wave = 1
                z.phase = .wave
                tells([.waveComing], "a wave coming")
                z.phase = .breather
                tells([.waveCleared], "and put down")
                for (wave, line) in [(3, AnnouncerLine.runners), (4, .brutes), (5, .lurkers), (6, .waveComing), (10, .bruteLeads)] {
                    z.wave = wave
                    z.phase = .wave
                    tells([line], "wave \(wave): " + line.rawValue)
                }
                g.onSound = nil
                let mates = g.soldiers.filter { $0.squad == me.squad && !$0.npc && $0 !== me }
                for s in mates { s.alive = false }
                said([.lastStanding], "the last of the squad standing in a wave")
                said([], "once a wave")
                mates.first?.alive = true
                said([.mateBack], "a squadmate back at the lodge")
                r.phase = .ended
                said([.nightLost], "the night lost")
                said([], "once")
            } else {
                check("announcer, zombies: a night is set up", false)
            }
        }

        // Downpour: the welcome, the player's mech paid for, the lead in lives changing hands (not more than every 20 s),
        // their side's lives running low, a mech out of the sky, the river from both sides, the player away down it, and
        // the match.
        do {
            let g = Game(map: GameMap(id: .austinDownpour))
            g.setupRoyale(player: CharacterRoster.fallback, size: 3, players: 6, seed: 7, skill: 0.5)
            if let r = g.royale, let d = r.downpour, let me = g.player {
                // (In at once, without the picker.)
                if !me.alive { g.downpourSpawn(me, d) }
                let us = me.squad, them = 1 - me.squad
                var w = AnnouncerWatch()
                func said(_ expected: [AnnouncerLine], _ name: String) {
                    let got = w.observe(g)
                    check("announcer, downpour: " + name, got == expected, names(got))
                }
                said([.downpourWelcome], "a new match is welcomed, and not as a battle royale")
                said([], "and nothing more while nothing happens")
                me.money = g.downpourPick(me).spec.price
                said([.cloudburstReady], "the money for the mech in the garage")
                said([], "once")
                me.money = 0
                said([], "spent: nothing")
                g.time += 30
                d.lives[them] -= 3
                said([.leadTaken], "the player's side ahead in lives")
                d.lives[us] -= 6
                g.time += 5
                said([], "behind again within 20 s: not said")
                g.time += 20
                said([.leadLost], "and said once 20 s have passed")
                said([], "once")
                d.lives[them] = 9
                d.lives[us] = Downpour.livesLow
                said([.livesLow], "their side's lives running low")
                d.lives[us] -= 1
                said([], "once")
                g.skyCallouts.append(SkyCallout(mech: 900, kind: .sylvara, squad: them, owner: -1, at: g.time, enemy: true))
                said([.sylvaraEnters], "a SYLVARA out of the sky: it enters the battlefield")
                said([], "once")
                g.skyCallouts.append(SkyCallout(mech: 901, kind: .cleric, squad: us, owner: me.id, at: g.time - 5, enemy: false))
                said([], "one told of long after it came: not")
                g.skyCallouts.append(SkyCallout(mech: 902, kind: .cleric, squad: us, owner: me.id, at: g.time, enemy: false))
                said([.gabrielEnters], "GABRIEL by its own name")
                d.winner = them
                d.phase = .river
                said([.riverRun], "the storm lost: run for the river")
                d.escaped.insert(me.id)
                said([.madeRiver], "the player away down the river")
                said([], "once")
                d.phase = .over
                said([.matchLost], "the match lost")
                said([], "once")
                var w2 = AnnouncerWatch()
                _ = w2.observe(g)
                d.phase = .fight
                d.winner = nil
                d.escaped.removeAll()
                _ = w2.observe(g)
                d.winner = us
                d.phase = .river
                let hunt = w2.observe(g)
                check("announcer, downpour: the storm won: stop them at the river", hunt == [.riverHunt], names(hunt))
            } else {
                check("announcer, downpour: a match is set up", false)
            }
        }
    }
}
