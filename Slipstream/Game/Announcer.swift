import Foundation

/// The announcer's lines: `Assets/audio/announcer/<raw value>.m4a`, said by `AudioSystem.announce`. One voice for
/// every kind of match, designed with Qwen3-TTS VoiceDesign and performed with Fish Audio Drama 3 on this Mac, every
/// word checked by whisper (README, "The announcer").
enum AnnouncerLine: String, CaseIterable {
    // Mech Royale (`HexGame.hexAnnounce`).
    case welcome, ringClosing = "ring_closing", wallsDown = "walls_down", wallsUp = "walls_up", hexSurvived = "hex_survived"
    case bombers, finalThree = "final_three", victory
    // Charge and territory.
    case chargeWelcome = "charge_welcome", territoryWelcome = "territory_welcome", roundStart = "round_start"
    case roundWon = "round_won", roundLost = "round_lost", matchWon = "match_won", matchLost = "match_lost"
    case matchPointUs = "match_point_us", matchPointThem = "match_point_them", lastOne = "last_one"
    case plantedAttack = "planted_attack", plantedDefend = "planted_defend", defused
    case areaTaken = "area_taken", areaLost = "area_lost", enemyTook = "enemy_took"
    case pointsLowUs = "points_low_us", pointsLowThem = "points_low_them"
    // The battle royale (and Mech Royale where it says so).
    case royaleWelcome = "royale_welcome", finalRing = "final_ring"
    case tenSquads = "ten_squads", fiveSquads = "five_squads", twoSquads = "two_squads"
    case tenLeft = "ten_left", fiveLeft = "five_left", twoLeft = "two_left"
    case youreOut = "youre_out", victorySolo = "victory_solo", backIn = "back_in", mateBack = "mate_back"
    // Zombie mode: the night and its waves (`Game.zombieTell`), the last of the squad standing and the night lost
    // (`AnnouncerWatch`). The fallen coming back share the battle royale's `backIn` and `mateBack`.
    case nightFalls = "night_falls", waveComing = "wave_coming", waveCleared = "wave_cleared"
    case runners, brutes, lurkers, bruteLeads = "brute_leads", lastStanding = "last_standing", nightLost = "night_lost"
    // Downpour (`Downpour.swift`): the welcome, the player's mech paid for, their side taking the lead or losing it,
    // their side's lives running low, the river begun for either side, the player away down it, and the match.
    case downpourWelcome = "downpour_welcome", cloudburstReady = "cloudburst_ready"
    case leadTaken = "lead_taken", leadLost = "lead_lost", riverRun = "river_run", riverHunt = "river_hunt", madeRiver = "made_river"
    case livesLow = "lives_low"
    // Every royale (`SkyDrop.swift`): a mech coming down out of the sky, by its kind.
    case mechEnters = "mech_enters", anvilEnters = "anvil_enters", sylvaraEnters = "sylvara_enters", gabrielEnters = "gabriel_enters"
    case phasmEnters = "phasm_enters", seekerEnters = "seeker_enters", raijinEnters = "raijin_enters"

    /// "<Its name> enters the battlefield."
    static func enters(_ kind: Mech.Kind) -> AnnouncerLine {
        switch kind {
        case .standard: return .mechEnters
        case .anvil: return .anvilEnters
        case .sylvara: return .sylvaraEnters
        case .cleric: return .gabrielEnters
        case .phasm: return .phasmEnters
        case .seeker: return .seekerEnters
        case .raijin: return .raijinEnters
        }
    }

    /// Seconds left before she says it, for the sound it comes with to be heard first: a wave put down's two-note tone
    /// (`ZombieAudio.waveClearedTone`), whose second note would land on her first word. A wave's horn swells up low,
    /// under the radio's band, so she calls the wave over it at once.
    var lead: Double { self == .waveCleared ? 0.6 : 0 }
}

/// What the announcer says outside Mech Royale's own moments (which `HexGame.hexAnnounce` calls as they happen): what
/// has just happened to the player's side, in every kind of match. It looks at the game once a frame and compares it
/// with the frame before, so it says the same offline, hosting or joining, where a client knows most of these only from
/// the state the host sends. `GameView` gives what it returns to the audio.
///
/// - Charge: the match's welcome, each round going live, the charge planted (hold it, or find it), defused, rounds
///   won and lost, match point either way, the player the last of their side, and the match won or lost.
/// - Territory: the welcome, going live, ground taken by either side or lost, either side's points running low, and
///   the match.
/// - Battle royale: the welcome aboard the ship, each ring closing and the final one, ten, five and two squads (or
///   players) left, the player's squad out, bought back (them or a squadmate), and the win. Mech Royale shares the
///   counts, the out, the buy-backs and the win.
/// - Zombie mode: none of the battle royale's (no ship, ring or squads to count); the night and each wave are called
///   by `Game.zombieTell` as they come. Here: the player the last of the squad on their feet in a wave, the fallen
///   back at the lodge, and the night lost.
struct AnnouncerWatch {
    private var serial = -1
    private var mode = GameMode.charge
    // The team kinds.
    private var phase = RoundPhase.freeze
    private var round = 0
    private var scores = [0, 0]
    private var planted = false
    private var matchOver = false
    private var owners: [Int] = []
    private var lowSaid = [false, false]
    private var lastOneSaid = false
    private var areaSaidAt: Float = -99
    // The battle royale.
    private var royale: ObjectIdentifier?
    private var shrinking = false
    private var squadsLeft = 0
    private var out = false
    private var alive: [Int: Bool] = [:]
    private var lastOneWave = -1
    private var nightOver = false
    // Downpour.
    private var lead: Int?
    private var leadSaidAt: Float = -99
    private var ready = false
    private var downpourPhase = DownpourState.Phase.fight
    private var away = false
    private var lowLives = false
    // A mech out of the sky: the last one told of.
    private var skyLast = -1

    mutating func observe(_ g: Game) -> [AnnouncerLine] {
        guard let me = g.player else { return [] }
        var said: [AnnouncerLine] = []
        // A new match: a client of a team match only sees it in the rounds starting over.
        let fresh = g.matchSerial != serial || g.mode != mode
            || (g.mode != .royale && (g.roundNumber < round || (matchOver && !g.matchOver)))
        serial = g.matchSerial
        mode = g.mode
        if g.mode == .royale {
            royaleLines(g, me, fresh: fresh, &said)
        } else {
            teamLines(g, me, fresh: fresh, &said)
        }
        return said
    }

    // MARK: charge and territory

    private mutating func teamLines(_ g: Game, _ me: Soldier, fresh: Bool, _ said: inout [AnnouncerLine]) {
        let us = me.team.rawValue, them = me.team.other.rawValue
        defer {
            phase = g.phase
            round = g.roundNumber
            scores = g.scores
            planted = g.bombPlanted
            matchOver = g.matchOver
            owners = g.areaOwner
        }
        if fresh {
            lowSaid = [false, false]
            lastOneSaid = false
            areaSaidAt = -99
            if !g.matchOver { said.append(g.mode == .charge ? .chargeWelcome : .territoryWelcome) }
            return
        }
        // A round over: whose score went up. The deciding one is the match.
        if g.scores != scores && g.scores.count == 2 && scores.count == 2 {
            let won = g.scores[us] > scores[us], lost = g.scores[them] > scores[them]
            if g.mode == .charge && planted && g.phase == .ended && g.scores[Team.defenders.rawValue] > scores[Team.defenders.rawValue] {
                // The charge was down and the defenders took the round as it ended: with it planted, only a defuse
                // does that.
                said.append(.defused)
            }
            let decided = g.matchOver || g.scores.contains { $0 >= g.pointsToWin }
            if decided {
                if won || lost { said.append(won ? .matchWon : .matchLost) }
            } else if won {
                said.append(.roundWon)
            } else if lost {
                said.append(.roundLost)
            }
        }
        // The next round's buy time: match point either way.
        if g.mode == .charge && g.phase == .freeze && (phase != .freeze || g.roundNumber != round) && !g.matchOver {
            lastOneSaid = false
            if g.scores.count == 2 && g.pointsToWin > 1 {
                if g.scores[us] == g.pointsToWin - 1 {
                    said.append(.matchPointUs)
                } else if g.scores[them] == g.pointsToWin - 1 {
                    said.append(.matchPointThem)
                }
            }
        }
        // Going live.
        if phase == .freeze && g.phase == .live && !g.matchOver { said.append(.roundStart) }
        guard !g.matchOver, g.phase == .live || g.phase == .planted else { return }
        if g.mode == .charge {
            if g.bombPlanted && !planted { said.append(me.team == .attackers ? .plantedAttack : .plantedDefend) }
            // The last of their side standing, with someone left to beat.
            if !lastOneSaid && me.alive {
                let mine = g.soldiers.filter { $0.team == me.team }
                if mine.count > 1 && mine.filter(\.alive).count == 1 && g.soldiers.contains(where: { $0.team != me.team && $0.alive }) {
                    said.append(.lastOne)
                    lastOneSaid = true
                }
            }
        } else {
            // Ground changing hands: lost first, then taken, then taken by them; one at a time, a few seconds apart.
            if g.areaOwner.count == owners.count && g.time - areaSaidAt > 5 {
                var line: AnnouncerLine?
                for (k, now) in g.areaOwner.enumerated() where now != owners[k] {
                    if owners[k] == us {
                        line = .areaLost
                    } else if now == us, line != .areaLost {
                        line = .areaTaken
                    } else if now == them, line == nil {
                        line = .enemyTook
                    }
                }
                if let line {
                    said.append(line)
                    areaSaidAt = g.time
                }
            }
            // Either side's points running low, once each.
            let low = g.startTickets * 0.25
            if g.tickets.count == 2 && low > 0 {
                if !lowSaid[us] && g.tickets[us] > 0 && g.tickets[us] < low {
                    lowSaid[us] = true
                    said.append(.pointsLowUs)
                }
                if !lowSaid[them] && g.tickets[them] > 0 && g.tickets[them] < low {
                    lowSaid[them] = true
                    said.append(.pointsLowThem)
                }
            }
        }
    }

    // MARK: Downpour

    /// Downpour's own: the player with the money for their garage's mech and none out (`cloudburstReady`), the lead in
    /// lives changing hands (not more than every 20 s), their side down to `Downpour.livesLow`, the river begun, the player away down it, and the match. Nobody is told of everyone coming back, all match long.
    private mutating func downpourLines(_ g: Game, _ me: Soldier, _ d: DownpourState, _ said: inout [AnnouncerLine]) {
        defer {
            downpourPhase = d.phase
            away = d.escaped.contains(me.id)
        }
        if d.phase != downpourPhase {
            if d.phase == .river, let w = d.winner { said.append(w == me.squad ? .riverHunt : .riverRun) }
            if d.phase == .over, let w = d.winner { said.append(w == me.squad ? .matchWon : .matchLost) }
            return
        }
        if d.escaped.contains(me.id) && !away {
            said.append(.madeRiver)
            return
        }
        guard d.phase == .fight else { return }
        // Enough money for the mech in their garage, with none of theirs standing: once, until it is spent.
        let full = me.alive && me.mechID == nil && g.ownMech(me) == nil && me.money >= g.downpourPick(me).spec.price
        if full && !ready { said.append(.cloudburstReady) }
        ready = full
        // Their side's lives running low: once.
        let side = Swift.min(Swift.max(me.squad, 0), 1)
        let low = d.lives[side] <= Downpour.livesLow && d.lives[side] > 0
        if low && !lowLives { said.append(.livesLow) }
        lowLives = low
        // A lead that changes hands again within 20 s is said when the 20 s are up, if it still stands.
        if let now = d.leader, now != lead, g.time - leadSaidAt > 20 {
            said.append(now == me.squad ? .leadTaken : .leadLost)
            leadSaidAt = g.time
            lead = now
        }
    }

    // MARK: the battle royale

    private mutating func royaleLines(_ g: Game, _ me: Soldier, fresh: Bool, _ said: inout [AnnouncerLine]) {
        guard let r = g.royale else { return }
        let mates = g.soldiers.filter { $0.squad == me.squad && !$0.npc }
        defer {
            shrinking = r.shrinking
            squadsLeft = r.squadsLeft
            out = me.kit.placement > 0
            for s in mates { alive[s.id] = s.alive }
        }
        let id = ObjectIdentifier(r)
        if fresh || id != royale {
            royale = id
            alive.removeAll()
            lastOneWave = -1
            nightOver = r.phase == .ended
            squadsLeft = r.squadsLeft
            // Mech Royale says its own welcome, and zombie mode its night falling (`zombieTell`).
            if r.hexes == nil && r.zombies == nil && r.phase == .dropship { said.append(.royaleWelcome) }
            if let d = r.downpour {
                lead = d.leader
                leadSaidAt = g.time
                ready = me.money >= g.downpourPick(me).spec.price
                lowLives = false
                downpourPhase = d.phase
                away = d.escaped.contains(me.id)
                if d.phase == .fight { said.append(.downpourWelcome) }
            }
            skyLast = g.skyCallouts.last?.mech ?? -1
            return
        }
        // A mech out of the sky (`Game.noteSkyArrivals`): its name, while it is news.
        if let c = g.skyCallouts.last, c.mech != skyLast {
            skyLast = c.mech
            if g.time - c.at < 1.5 { said.append(.enters(c.kind)) }
        }
        if let d = r.downpour {
            downpourLines(g, me, d, &said)
            return
        }
        if r.zombies != nil && r.phase == .ended && !nightOver {
            nightOver = true
            said.append(.nightLost)
        }
        guard r.phase != .ended else { return }
        // Zombie mode: the player the last of the squad on their feet in a wave, once a wave; and the fallen coming back.
        if let z = r.zombies {
            let standing = mates.filter { $0.alive && !$0.kit.downed }
            if z.phase == .wave && mates.count > 1 && standing.count == 1 && standing[0] === me && lastOneWave != z.wave {
                lastOneWave = z.wave
                said.append(.lastStanding)
            }
            // The fallen come back together after a wave: one line for all of them.
            let back = mates.filter { alive[$0.id] == false && $0.alive }
            if back.contains(where: { $0 === me }) { said.append(.backIn) } else if !back.isEmpty { said.append(.mateBack) }
            return
        }
        // Out: the squad's place is set as it goes.
        if !out && me.kit.placement > 1 {
            said.append(.youreOut)
            return
        }
        guard me.kit.placement == 0 else { return }
        // Each ring closing in, and the last (Mech Royale's rings are its hexes', `hexAnnounce`).
        if r.hexes == nil && r.shrinking && !shrinking {
            said.append(r.stage >= r.stages.count - 1 ? .finalRing : .ringClosing)
        }
        // How many squads (or, solo, players) are left.
        for (n, squads, players) in [(10, AnnouncerLine.tenSquads, AnnouncerLine.tenLeft), (5, .fiveSquads, .fiveLeft), (2, .twoSquads, .twoLeft)]
        where squadsLeft > n && r.squadsLeft <= n && r.squadsLeft > 1 && r.squadCount > n {
            said.append(r.solo ? players : squads)
        }
        // Bought back: the player, or a squadmate.
        if r.phase == .live {
            for s in mates where alive[s.id] == false && s.alive {
                said.append(s === me ? .backIn : .mateBack)
            }
        }
    }
}
