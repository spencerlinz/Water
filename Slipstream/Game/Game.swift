import Foundation
import simd

enum RoundPhase {
    case freeze, live, planted, ended
}

enum RoundEnd {
    case eliminated(Team), bombExploded, bombDefused, timeUp
    /// Territory: a team holds every area, or held more of them when time ran out.
    case captured(Team), heldMore(Team), bledOut(Team)
}

struct KillEntry {
    var killer: String
    var killerTeam: Team
    var victim: String
    var victimTeam: Team
    var weapon: String
    var headshot: Bool
    var age: Float = 0
}

/// Sound and combat events the audio layer and the bots react to.
enum GameSound {
    case shot(WeaponKind, float3, own: Bool)
    case step(float3, own: Bool)
    case impact(float3, metal: Bool)
    case hit(float3)
    case hitConfirm(headshot: Bool)
    case kill
    /// The player's own death by a shot in the head.
    case headshotDeath
    case reload(own: Bool)
    case dryFire
    case bombBeep(float3)
    case plantComplete
    case explosion(float3)
    case grenadeBlast(float3)
    case grenadePin
    /// A flashbang going off, and the ringing it leaves in the player's ears: how badly, 0 to 1.
    case flashBang(float3)
    case earsRinging(Float)
    case defused
    case roundStart
    case roundWin
    case roundLose
    /// The worst kills-to-deaths card at the end of a match.
    case worstCard
    case buy
    /// Someone reached level 100.
    case fanfare
    case pickup
}

enum NetRole {
    case offline, host, client
}

final class Game {
    var role = NetRole.offline
    /// Everything other machines need to hear about (host only).
    var onNetEvent: ((NetEvent) -> Void)?
    /// The local player earned experience toward their level: on a host or alone straight from the match, on a
    /// joiner's Mac when the host says so.
    var onCareer: ((CareerReason) -> Void)?
    /// The finish on each of the local player's guns, which their soldier is given.
    var playerSkins = [UInt8](repeating: 0, count: WeaponKind.allCases.count)
    /// How many times the player of this copy has reached level 100.
    var playerStars = 0
    /// The characters they have given a red bandana (`Career.bandanaMask`).
    var playerBandanas: UInt8 = 0
    /// Someone reached level 100: everyone is told, on every Mac.
    var onTopReached: ((Soldier) -> Void)?

    /// Finishes as they may be: one for every kind of gun, and each either none or one that is for that gun.
    static func cleanSkins(_ skins: [UInt8]) -> [UInt8] {
        (0..<WeaponKind.allCases.count).map { i in
            guard i < skins.count, let skin = WeaponSkin.skin(skins[i]), skin.kind.rawValue == i else { return 0 }
            return skin.id
        }
    }
    /// True while the client re-simulates input after a correction: no sounds.
    var replayingPrediction = false
    /// A purchase waiting to go to the host (client only).
    var pendingBuy = 0
    /// Guns lying on the ground. The host owns these; clients get the list as it changes.
    var worldWeapons: [WorldWeapon] = []
    var worldWeaponRevision: UInt32 = 0
    var nextWorldWeaponId: UInt16 = 0
    /// Frag grenades in the air or on the ground.
    var thrownGrenades: [ThrownGrenade] = []
    var nextGrenadeId: UInt16 = 0
    var statsGrenades = 0
    var statsFlashed = 0
    var statsGrenadeKills = 0
    var statsGrenadeHits = 0
    var statsMachineGuns = 0

    /// The final scoreboard stays up this long before everyone goes back to the lobby.
    static let resultsHoldTime: Float = 8
    var pointsToWin: Int { mode == .territory ? Swift.min(settings.pointsToWin, Game.territoryRoundsToWin) : settings.pointsToWin }
    /// How long the final scoreboard has been showing.
    var resultsTime: Float = 0
    static let freezeTime: Float = 6
    static let roundTime: Float = 115
    static let bombTime: Float = 40
    static let plantDuration: Float = 3.2
    static let defuseDuration: Float = 7
    static let endDelay: Float = 5.5

    private(set) var map: GameMap
    private(set) var world: World
    private(set) var nav: NavGrid
    /// Every standing place in each team's spawn zone, shuffled out at the start of each round.
    private var spawnPlaces: [[float3]] = [[], []]
    var settings = MatchSettings()
    let effects = Effects()
    var soldiers: [Soldier] = []
    var player: Soldier!
    /// The outfit each soldier wears, indexed by soldier id.
    var characterIDs: [String] = []

    var phase: RoundPhase = .freeze
    var phaseTime: Float = 0
    var timeLeft: Float = 0
    var roundNumber = 0
    var scores = [0, 0]
    var matchOver = false
    var lossStreak = [0, 0]
    /// The underdog bonus: rounds each team has lost in a row since it last had it, the team that will have it next
    /// round, and the team that has it this round.
    var underdogLosses = [0, 0]
    var underdogNext: Team?
    var underdogTeam: Team?
    var banner = ""
    var bannerSub = ""
    var bannerColor = float4(1, 1, 1, 1)
    var killFeed: [KillEntry] = []
    /// The cards for the round that just ended. Clients are told these by the host.
    var highlights: [RoundHighlight] = []
    var time: Float = 0

    // Bomb state
    var bombPlanted = false
    var bombPos = float3.zero
    var bombTimer: Float = 0
    var bombBeep: Float = 0
    var bombDropped = false
    var bombSite = 0
    var defuser: Soldier?
    /// Who planted this round's charge, to pay them again if it goes off.
    var bombPlanter: Soldier?
    /// What people have said. It carries on from round to round and match to match.
    var chatLines: [ChatLine] = []
    /// What the player just earned, for the HUD.
    var moneyToasts: [MoneyToast] = []

    // Territory: who holds each of the map's areas (a team's raw value, or -1), who is taking it and how far along
    // they are, and how long until the dead come back.
    var areaOwner: [Int] = []
    var areaProgress: [Float] = []
    var areaCapturer: [Int] = []
    var waveTimer: Float = 0
    /// Each team's points, by Team.rawValue. They drain for every area the other team holds; at none, the match is lost.
    var tickets: [Float] = [0, 0]
    var areaPlaces: [[float3]] = []
    var statsAreasTaken = 0
    /// Where bots got stuck, to the nearest two metres, for the map report.
    var statsStuckPlaces: [SIMD2<Int32>: Int] = [:]

    // Team-wide bot plan for this round
    var attackSiteIndex = 0
    /// Seconds into the round before attackers commit to the site.
    var attackPushTime: Float = 25
    var skill: Float = 0.75 // 0 easy .. 1 hard

    var onSound: ((GameSound) -> Void)?
    /// Bots listen for recent loud events.
    var noiseEvents: [(pos: float3, team: Team, age: Float)] = []
    var hitMarker: Float = 0
    var hitMarkerHead = false
    var shake: Float = 0
    var playerAutopilot = false
    /// The battle royale in progress, in a royale match.
    var royale: RoyaleState?

    // Stats for the headless simulation check
    var statsShots = 0
    var statsHits = 0
    var statsShotDist: Float = 0
    var statsKills = 0
    var statsStuckEvents = 0
    /// Those among them during a fight, where a bot sidestepping back and forth can look stuck when it isn't.
    var statsStuckFighting = 0
    var roundLog: [String] = []

    init(map: GameMap) {
        self.map = map
        world = map.world
        nav = NavGrid(world: world, area: map.playArea, ceiling: map.navCeiling)
        print("nav: \(nav.walkableCount) walkable cells")
        buildSpawnPlaces()
        setupTeams(player: CharacterRoster.fallback)
    }

    /// For measuring aim on a bare floor, with nothing in the way.
    func replaceWorldForMeasuring(_ w: World) { world = w }

    /// Moves the game to another map. Call setupTeams and startMatch afterwards.
    func load(map newMap: GameMap) {
        map = newMap
        world = newMap.world
        nav = NavGrid(world: world, area: newMap.playArea, ceiling: newMap.navCeiling)
        buildSpawnPlaces()
        droppedOnLoad()
    }

    private func droppedOnLoad() {
        effects.clear()
        noiseEvents.removeAll()
        killFeed.removeAll()
    }

    private func buildSpawnPlaces() {
        // Only ground connected to the rest of the map counts: not a sealed pocket that happens to be in the zone.
        guard let first = map.attackerSpawns.first else { return }
        let reachable = nav.reachable(from: first)
        func places(named: [float3], zone: AABB) -> [float3] {
            // The grid keeps clear of the map's own spawn points, so nobody starts inside anybody else.
            named + nav.positions(in: zone, spacing: 1.5, allowed: reachable).filter { p in !named.contains { length($0 - p) < 1.2 } }
        }
        spawnPlaces[0] = places(named: map.attackerSpawns, zone: map.attackerBuy)
        spawnPlaces[1] = places(named: map.defenderSpawns, zone: map.defenderBuy)
        laneEndPlaces = map.lanes.map { lane in
            guard let end = lane.last else { return [] }
            let from = lane.count > 1 ? lane[lane.count - 2] : first
            let onward = float2(end.x - from.x, end.z - from.z)
            // Behind or beside the end of the lane, never past it: past it is where the defenders can see them.
            return standingPlaces(around: end, radius: 12).filter { dot(float2($0.x - end.x, $0.z - end.z), onward) <= 0 }
        }
        sitePlaces = mode == .territory ? [[], []] : [roomForATeam(around: map.siteA.center), roomForATeam(around: map.siteB.center)]
        bombPlaces = []
        buildAreaPlaces()
        resetAreas()
    }

    // Where a crowd stands: bots share these out rather than all heading for one point.
    private(set) var laneEndPlaces: [[float3]] = []
    private(set) var sitePlaces: [[float3]] = [[], []]
    private var bombPlaces: [float3] = []
    private var bombPlacesAt = float3.zero

    private func standingPlaces(around centre: float3, radius: Float) -> [float3] {
        nav.standingPlaces(around: centre, radius: radius, spacing: 2.6) { [world] place, middle in
            world.lineOfSight(middle + float3(0, 1.4, 0), place + float3(0, 1.4, 0))
        }
    }

    /// Places around a site, reaching further out if walls or machinery leave little room close by.
    private func roomForATeam(around centre: float3) -> [float3] {
        var radius: Float = 11
        var places = standingPlaces(around: centre, radius: radius)
        while places.count < 33 && radius < 20 {
            radius += 3
            places = standingPlaces(around: centre, radius: radius)
        }
        return places
    }

    /// Spots around the planted charge.
    func placesAroundBomb() -> [float3] {
        if bombPlaces.isEmpty || length(bombPlacesAt - bombPos) > 0.5 {
            bombPlaces = standingPlaces(around: bombPos, radius: 7)
            bombPlacesAt = bombPos
        }
        return bombPlaces
    }

    /// Hands out places evenly through a list that is nearest first, so that a small team doesn't all stand at the front.
    func sharedPlace(_ places: [float3], index: Int, of count: Int) -> float3? {
        guard !places.isEmpty else { return nil }
        return places[count >= places.count ? index % places.count : index * places.count / Swift.max(count, 1)]
    }

    private func spawns(_ team: Team, count: Int) -> [float3] {
        let places = spawnPlaces[team.rawValue]
        guard !places.isEmpty else { return Array(repeating: .zero, count: count) }
        // The map's own spawns fill first, so small teams start together in the good spots.
        let named = (team == .attackers ? map.attackerSpawns : map.defenderSpawns).count
        var out = Array(places.prefix(named)).shuffled()
        out += Array(places.dropFirst(named)).shuffled()
        while out.count < count { out += places.shuffled() }
        return Array(out.prefix(count))
    }

    /// Creates both teams with the local player on their character's team and the configured bots.
    func setupTeams(player character: PlayableCharacter, name: String = "You") {
        setupTeams(humans: [NetHuman(name: name, characterId: character.id, isLocal: true, peer: nil)])
    }

    // MARK: round flow

    func startMatch() {
        scores = [0, 0]
        lossStreak = [0, 0]
        underdogLosses = [0, 0]
        underdogNext = nil
        underdogTeam = nil
        for s in soldiers { s.bank = nil }
        matchOver = false
        resultsTime = 0
        roundNumber = 0
        for s in soldiers {
            s.money = Game.startingMoney
            s.kills = 0
            s.deaths = 0
            s.matchKills = 0
            s.matchDamage = 0
            s.matchHeadshots = 0
            s.primary = nil
            s.gunLevel = [0, 0]
            s.armor = 0
            s.alive = false
            if !s.isPlayer && !s.remoteControlled { s.wantedClass = botClass() }
            s.spawnChoice = -1
            s.classUnlocked = 0
            s.classLevel = [0, 0, 0, 0]
            s.xp = 0
            s.advancesTaken = 0
            s.bigMagazine = 0
            if mode == .territory && !s.isPlayer && !s.remoteControlled { s.classUnlocked = 1 << UInt8(s.wantedClass.rawValue) }
        }
        startRound()
    }

    func startRound() {
        roundNumber += 1
        // The underdog bonus: the most money there is, for this round, with their own put by until it ends.
        underdogTeam = underdogNext
        underdogNext = nil
        if let team = underdogTeam {
            for s in soldiers where s.team == team {
                s.bank = s.money
                s.money = Game.maxMoney
            }
            onNetEvent?(.underdog(team: UInt8(team.rawValue)))
        }
        phase = .freeze
        phaseTime = Game.freezeTime
        timeLeft = mode == .territory ? Game.territoryRoundTime : Game.roundTime
        resetAreas()
        bombPlanted = false
        bombDropped = false
        bombTimer = 0
        defuser = nil
        bombPlanter = nil
        moneyToasts.removeAll()
        worldWeapons.removeAll()
        worldWeaponRevision &+= 1
        thrownGrenades.removeAll()
        banner = ""
        highlights.removeAll()
        killFeed.removeAll()
        effects.clear()
        attackSiteIndex = Int.random(in: 0...1)
        attackPushTime = randf(18, 48)
        noiseEvents.removeAll()

        let attackers = soldiers.filter { $0.team == .attackers }
        let defenders = soldiers.filter { $0.team == .defenders }
        let aSpawns = spawns(.attackers, count: attackers.count)
        let dSpawns = spawns(.defenders, count: defenders.count)
        for (i, s) in attackers.enumerated() {
            s.resetForRound(at: aSpawns[i], facing: map.attackerFacing)
            s.brain?.reset()
        }
        for (i, s) in defenders.enumerated() {
            s.resetForRound(at: dSpawns[i], facing: map.defenderFacing)
            s.brain?.reset()
        }
        if mode == .territory {
            // Nobody buys and nobody carries a charge: everyone starts with what their class carries.
            for s in soldiers { equip(s) }
        } else {
            attackers.randomElement()?.hasBomb = true
            // Bot purchases
            for s in soldiers where (!s.isPlayer && !s.remoteControlled) || playerAutopilot { botBuy(s) }
        }
        assignRoles(attackers: attackers, defenders: defenders)
        onSound?(.roundStart)
        onNetEvent?(.roundStart)
    }

    private func assignRoles(attackers: [Soldier], defenders: [Soldier]) {
        let order = Array(map.lanes.indices).shuffled()
        let direct = map.preferredLane[attackSiteIndex]
        let others = order.filter { $0 != direct }
        var inLane = [Int](repeating: 0, count: Swift.max(map.lanes.count, 1))
        for (i, s) in attackers.enumerated() {
            // In a small team half head straight for the target and the rest spread across the lanes. Past that, two in
            // every five take the direct lane: enough for a real push at the target, without most of the team in one lane.
            let lane: Int
            if order.isEmpty {
                lane = 0
            } else if i < 8 {
                lane = i % 2 == 0 ? direct : order[(i / 2) % order.count]
            } else if i % 5 < 2 || others.isEmpty {
                lane = direct
            } else {
                lane = others[i % others.count]
            }
            s.brain?.lane = lane
            s.brain?.queueIndex = inLane[lane]
            s.brain?.teamIndex = i
            s.brain?.teamSize = attackers.count
            // They set off one at a time, with room between them, rather than as a pack.
            s.brain?.departDelay = Float(inLane[lane]) * 0.45
            inLane[lane] += 1
        }
        // More defenders on one site than the other, chosen per round. Past the map's hold spots, bots share them out
        // with a place of their own close by. Scattering them over the whole site instead makes it nearly impossible to
        // attack: on Cloister at 32v32 attackers won about 1 round in 10, against about 1 in 2 this way.
        let heavy = Int.random(in: 0...1)
        let heavyCount = (defenders.count * 3 + 4) / 5
        let aSpots = map.holdA.shuffled()
        let bSpots = map.holdB.shuffled()
        for (i, s) in defenders.shuffled().enumerated() {
            s.brain?.teamIndex = i
            s.brain?.teamSize = defenders.count
            let site = i < heavyCount ? heavy : 1 - heavy
            let list = site == 0 ? aSpots : bSpots
            guard !list.isEmpty else { continue }
            let n = i < heavyCount ? i : i - heavyCount
            var spot = list[n % list.count]
            if n >= list.count {
                // Nearest first, and the first is the hold spot itself.
                let nearby = standingPlaces(around: spot.position, radius: 6.5)
                let turn = n / list.count
                if turn < nearby.count {
                    spot.position = nearby[turn]
                } else {
                    let a = randf(0, 2 * .pi), r = randf(1.5, 5)
                    spot.position += float3(cos(a) * r, 0, sin(a) * r)
                }
            }
            s.brain?.holdSpot = spot
            s.brain?.holdSite = site
            s.brain?.departDelay = Float(n) * 0.35
        }
    }

    private func botBuy(_ s: Soldier) {
        let rifle = WeaponDef.teamRifle(s.team)
        let rifleDef = WeaponDef.def(rifle)
        if s.primary == nil {
            if s.money >= WeaponDef.marksman.price + 1000 && Int.random(in: 0..<10) == 0 {
                s.money -= WeaponDef.marksman.price
                s.give(.marksman)
            } else if s.money >= WeaponDef.machineGun.price + Game.armorPrice && Int.random(in: 0..<4) == 0 {
                statsMachineGuns += 1
                s.money -= WeaponDef.machineGun.price
                s.give(.machineGun)
            } else if s.money >= rifleDef.price && Int.random(in: 0..<6) > 0 {
                s.money -= rifleDef.price
                s.give(rifle)
            } else if s.money >= WeaponDef.smg.price {
                // A cheap SMG when the rifle is out of reach, and now and then by preference.
                s.money -= WeaponDef.smg.price
                s.give(.smg)
            }
        }
        // Pistol rounds and well-off soldiers sometimes spring for the Desert Eagle.
        let spare = s.primary == nil ? 0 : Game.armorPrice
        if s.sidearm == .pistol && s.money >= WeaponDef.heavyPistol.price + spare
            && Int.random(in: 0..<(s.primary == nil ? 2 : 4)) == 0 {
            s.money -= WeaponDef.heavyPistol.price
            dropForPurchase(of: .heavyPistol, by: s)
            s.give(.heavyPistol, draw: s.primary == nil)
        }
        if s.armor < 50 && s.money >= Game.armorPrice {
            s.money -= Game.armorPrice
            s.armor = 100
        }
        // Money to spare goes into the main gun, a step at a time.
        while let t = upgradeTarget(s), t.slot == 0, s.slot == 0, s.money >= t.price + 2500, Int.random(in: 0..<3) > 0 {
            _ = upgradeGun(s)
        }
        // With the essentials paid for, grenades.
        while s.grenades < Game.maxGrenades && s.money >= Game.grenadePrice + 600 && Int.random(in: 0..<2) == 0 {
            s.money -= Game.grenadePrice
            s.grenades += 1
        }
    }

    static let armorPrice = 650

    /// Purchase for the human player; returns a status message.
    @discardableResult
    func buy(_ item: Int, for buyer: Soldier? = nil) -> Bool {
        let p = buyer ?? player!
        if mode == .territory { return !matchOver && chooseInTerritory(item, for: p) }
        guard canBuy(p) else { return false }
        if role == .client {
            // The host decides; its answer arrives with the next snapshot.
            pendingBuy = item
            return true
        }
        switch item {
        case 1, 2, 3, 4, 6:
            // Armor keeps 5, so that the keys people already know don't move.
            let kinds: [Int: WeaponKind] = [1: WeaponDef.teamRifle(p.team), 2: .smg, 3: .marksman, 4: .heavyPistol, 6: .machineGun]
            let k = kinds[item]!
            let d = WeaponDef.def(k)
            let owned = d.isHandgun ? p.sidearm == k : p.primary == k
            guard !owned, p.money >= d.price else { return false }
            p.money -= d.price
            dropForPurchase(of: k, by: p)
            p.give(k)
        case 5:
            guard p.armor < 100, p.money >= Game.armorPrice else { return false }
            p.money -= Game.armorPrice
            p.armor = 100
        case 7:
            guard p.grenades < Game.maxGrenades, p.money >= Game.grenadePrice else { return false }
            p.money -= Game.grenadePrice
            p.grenades += 1
        case 8:
            guard p.flashbangs < Game.maxFlashbangs, p.money >= Game.flashPrice else { return false }
            p.money -= Game.flashPrice
            p.flashbangs += 1
        case 9:
            guard upgradeGun(p) else { return false }
        default:
            return false
        }
        if p === player { onSound?(.buy) }
        onNetEvent?(.buy(soldier: UInt8(p.id)))
        return true
    }

    var canBuy: Bool { canBuy(player) }

    func canBuy(_ p: Soldier) -> Bool {
        // In a territory match the menu is the class list, and it can be changed at any time for the next life.
        if mode == .territory { return !matchOver && highlightAge == nil }
        guard p.alive else { return false }
        let zone = p.team == .attackers ? map.attackerBuy : map.defenderBuy
        return (phase == .freeze || (phase == .live && Game.roundTime - timeLeft < 20)) && zone.contains(p.pos)
    }

    func endRound(_ reason: RoundEnd) {
        guard phase != .ended else { return }
        phase = .ended
        let winner: Team
        var why = ""
        switch reason {
        case .eliminated(let t):
            winner = t
            why = "ENEMY TEAM ELIMINATED"
        case .bombExploded:
            winner = .attackers
            why = "THE CHARGE DETONATED"
        case .bombDefused:
            winner = .defenders
            why = "THE CHARGE WAS DEFUSED"
        case .timeUp:
            winner = .defenders
            why = "TIME RAN OUT"
        case .captured(let t):
            winner = t
            why = "EVERY AREA TAKEN"
        case .heldMore(let t):
            winner = t
            why = "HELD THE MOST GROUND"
        case .bledOut(let t):
            winner = t
            why = "THE ENEMY RAN OUT OF POINTS"
        }
        scores[winner.rawValue] += 1
        lossStreak[winner.rawValue] = 0
        lossStreak[winner.other.rawValue] += 1
        // A round played on the underdog bonus is over: their own money comes back, with what they earned in it.
        for s in soldiers {
            if let bank = s.bank { s.money = bank }
            s.bank = nil
        }
        underdogTeam = nil
        // Three lost in a row, where the host has it on, and the losers have the bonus next round. Then they need
        // another three.
        if mode == .charge && settings.underdogBonus {
            let loser = winner.other.rawValue
            underdogLosses[winner.rawValue] = 0
            underdogLosses[loser] += 1
            if underdogLosses[loser] >= Game.underdogStreak {
                underdogLosses[loser] = 0
                underdogNext = winner.other
            }
        } else {
            underdogLosses = [0, 0]
            underdogNext = nil
        }
        for s in soldiers {
            if s.team == winner {
                if mode == .charge { award(s, .roundWon) }
                pay(s, Game.roundWinReward, .roundWon)
            } else {
                pay(s, Game.roundLossReward(streak: lossStreak[winner.other.rawValue]), .roundLost)
            }
        }
        banner = "\(winner.name) WIN"
        bannerSub = why
        bannerColor = winner.color
        onSound?(winner == player.team ? .roundWin : .roundLose)
        roundLog.append("round \(roundNumber): \(winner.name) - \(why) | A \(scores[0]) D \(scores[1]) | alive A \(soldiers.filter { $0.team == .attackers && $0.alive }.count) D \(soldiers.filter { $0.team == .defenders && $0.alive }.count) | t=\(Int(Game.roundTime - timeLeft))")
        if scores[winner.rawValue] >= pointsToWin {
            matchOver = true
            banner = "\(winner.name) WIN THE MATCH"
            bannerSub = "\(scores[0]) - \(scores[1])"
            for s in soldiers {
                award(s, .matchPlayed)
                if s.team == winner { award(s, .matchWon) }
            }
        }
        // The cards come in after the result. At the end of a match they're for the whole match, and the final
        // scoreboard follows them.
        highlights = matchOver ? matchHighlights() : roundHighlights()
        phaseTime = highlights.isEmpty ? (matchOver ? 0 : Game.endDelay) : Game.bannerTime + cardsTime
        onNetEvent?(.roundEnd(winner: UInt8(winner.rawValue), banner: banner, sub: bannerSub, matchOver: matchOver, highlights: highlights))
    }

    // MARK: per-frame

    /// A whole team setting off together shares its path searches out over a few frames.
    private static let pathSearchesPerFrame = 4
    private var pathSearchesLeft = 0

    func takePathSearch() -> Bool {
        // A client never runs `update`, and has one brain at most: the automated test's stand-in for a player.
        if role == .client { return true }
        guard pathSearchesLeft > 0 else { return false }
        pathSearchesLeft -= 1
        return true
    }

    func update(dt: Float, playerCmd: UserCmd?) {
        time += dt
        for s in soldiers where s.blind > 0 || s.deaf > 0 {
            s.blind = Swift.max(0, s.blind - dt)
            s.deaf = Swift.max(0, s.deaf - dt)
        }
        // A pose nothing has drawn for a while says nothing about where anyone is now.
        for s in soldiers where s.anim.headPoint != nil && time - s.anim.posedAt > 0.25 {
            s.anim.headPoint = nil
            s.anim.chestPoint = nil
            s.anim.hitShapes = []
        }
        resultsTime = matchResultsShowing ? resultsTime + dt : 0
        pathSearchesLeft = Game.pathSearchesPerFrame
        effects.update(dt: dt)
        updateGrenades(dt: dt)
        hitMarker = Swift.max(0, hitMarker - dt)
        shake = Swift.max(0, shake - dt * 3)
        for i in noiseEvents.indices { noiseEvents[i].age += dt }
        noiseEvents.removeAll { $0.age > 3 }
        for i in killFeed.indices { killFeed[i].age += dt }
        killFeed.removeAll { $0.age > 7 }

        if mode == .royale {
            updateRoyale(dt: dt)
        } else {
        switch phase {
        case .freeze:
            phaseTime -= dt
            if phaseTime <= 0 {
                phase = .live
                onSound?(.roundStart)
                onNetEvent?(.roundStart)
            }
        case .live:
            if mode == .territory {
                updateTerritory(dt: dt)
            } else {
                timeLeft -= dt
                if timeLeft <= 0 { endRound(.timeUp) }
            }
        case .planted:
            updateBomb(dt)
        case .ended:
            phaseTime -= dt
            if phaseTime <= 0 && !matchOver { startRound() }
        }

        }
        if phase == .ended && bombPlanted && bombTimer > 0 {
            bombTimer = 0
        }

        for s in soldiers {
            if s.remoteControlled {
                s.hurtFlash = Swift.max(0, s.hurtFlash - dt * 2)
                if !s.alive {
                    s.vel = .zero
                    if let last = s.pendingCommands.last { s.appliedCommand = last.seq }
                    s.pendingCommands.removeAll()
                    s.inputCredit = 0
                    continue
                }
                playRemoteInput(s, dt: dt)
                continue
            }
            var cmd: UserCmd
            if s.isPlayer && !playerAutopilot {
                cmd = playerCmd ?? UserCmd(yaw: s.yaw, pitch: s.pitch)
            } else {
                cmd = s.brain?.think(game: self, dt: dt) ?? UserCmd(yaw: s.yaw, pitch: s.pitch)
            }
            s.hurtFlash = Swift.max(0, s.hurtFlash - dt * 2)
            if !s.alive {
                s.vel = .zero
                continue
            }
            // Aboard the dropship nobody moves: Jump leaves it.
            if s.kit.aboard {
                s.yaw = cmd.yaw
                s.pitch = cmd.pitch
                if s.isPlayer && !playerAutopilot && cmd.jump { playerJump() }
                continue
            }
            simulate(s, cmd: &cmd, dt: dt)
        }
        checkElimination()
    }

    /// How much of a remote player's input may wait before the host plays it faster to catch up, in seconds.
    static let inputSlack: Float = 0.035

    /// Plays a remote player's input at the pace it was made rather than the pace it arrived. Over the internet
    /// their commands come in bunches: none for a frame or two, then three at once. Played as they came, their
    /// soldier stood still and then jumped. Each command still replays exactly the time it covered on their machine,
    /// but only as that much time passes here, so one that is early waits its turn. That keeps about one command in
    /// hand, which is what covers the next one being late. If more than `inputSlack` piles up, it is played a little
    /// faster until it is worked off, and at once if it is a great deal.
    func playRemoteInput(_ s: Soldier, dt: Float) {
        s.inputCredit += dt
        let waiting = s.pendingCommands.reduce(Float(0)) { $0 + $1.dt }
        let behind = waiting - s.inputCredit
        if behind > 0.25 {
            s.inputCredit = waiting - Game.inputSlack
        } else if behind > Game.inputSlack {
            s.inputCredit += dt * 0.15
        }
        var played = 0
        for c in s.pendingCommands where s.alive {
            guard c.dt <= s.inputCredit + 0.0005 else { break }
            var cmd = c.cmd
            simulate(s, cmd: &cmd, dt: c.dt)
            s.inputCredit -= c.dt
            s.appliedCommand = c.seq
            played += 1
        }
        s.pendingCommands.removeFirst(played)
        // With nothing waiting they are owed nothing: time they sent no input for is not made up in a burst later.
        if s.pendingCommands.isEmpty { s.inputCredit = Swift.min(s.inputCredit, 0) }
        s.inputCredit = Swift.max(s.inputCredit, -0.001)
    }

    /// One soldier, one command. On a client this is prediction, and only the host's objective logic counts.
    func simulate(_ s: Soldier, cmd: inout UserCmd, dt: Float) {
        s.yaw = cmd.yaw
        s.pitch = cmd.pitch
        if phase == .freeze {
            cmd.forward = 0
            cmd.strafe = 0
            cmd.jump = false
            cmd.fire = false
            cmd.firePressed = false
            cmd.use = false
            cmd.grenade = false
        }
        if mode == .royale {
            let before = royaleBefore(s, cmd: &cmd, dt: dt)
            if let h = cmd.heal, h >= 0 && h < Consumable.allCases.count { startUsing(s, Consumable.allCases[h]) }
            move(s, cmd: cmd, dt: dt)
            if s.kit.using == nil { weaponLogic(s, cmd: cmd, dt: dt) }
            let pressedUse = cmd.use && !s.useWasHeld
            s.useWasHeld = cmd.use
            if pressedUse { _ = royaleUse(s) }
            royaleAfter(s, before: before)
            return
        }
        move(s, cmd: cmd, dt: dt)
        weaponLogic(s, cmd: cmd, dt: dt)
        if role != .client {
            handleWorldWeapons(s, cmd: cmd)
            objective(s, cmd: cmd, dt: dt)
        }
    }

    private func checkElimination() {
        guard mode == .charge, phase == .live || phase == .planted else { return }
        let aliveA = soldiers.contains { $0.team == .attackers && $0.alive }
        let aliveD = soldiers.contains { $0.team == .defenders && $0.alive }
        // A team set up with nobody on it can't be eliminated: that player just has the map to themselves.
        let hasA = soldiers.contains { $0.team == .attackers }
        let hasD = soldiers.contains { $0.team == .defenders }
        if hasD && !aliveD {
            endRound(.eliminated(.attackers))
        } else if hasA && !aliveA && !bombPlanted {
            endRound(.eliminated(.defenders))
        }
    }

    // MARK: movement

    private func sweep(_ s: Soldier, axis: Int, amount: Float) -> (moved: Float, hit: Bool) {
        guard amount != 0 else { return (0, false) }
        let skin: Float = 0.001
        let box = s.box
        let a1 = (axis + 1) % 3, a2 = (axis + 2) % 3
        var allowed = amount
        var hit = false
        /// Something in the way from `lo` to `hi` along the axis.
        func block(_ lo: Float, _ hi: Float) {
            if amount > 0 {
                let gap = lo - box.max[axis]
                if gap >= -0.002 && gap - skin < allowed {
                    allowed = Swift.max(gap - skin, 0)
                    hit = true
                }
            } else {
                let gap = hi - box.min[axis]
                if gap <= 0.002 && gap + skin > allowed {
                    allowed = Swift.min(gap + skin, 0)
                    hit = true
                }
            }
        }
        // Only what lies along the way: the box, stretched by how far it is going.
        var x0 = box.min.x, x1 = box.max.x, z0 = box.min.z, z1 = box.max.z
        if axis == 0 {
            x0 += Swift.min(amount, 0) - 0.01
            x1 += Swift.max(amount, 0) + 0.01
        } else if axis == 2 {
            z0 += Swift.min(amount, 0) - 0.01
            z1 += Swift.max(amount, 0) + 0.01
        }
        world.eachSolid(x0: x0, x1: x1, z0: z0, z1: z1) { o in
            if o.max[a1] <= box.min[a1] || o.min[a1] >= box.max[a1] { return }
            if o.max[a2] <= box.min[a2] || o.min[a2] >= box.max[a2] { return }
            block(o.min[axis], o.max[axis])
        }
        // A prop's prism is in the way where its outline crosses the band the soldier moves through.
        func across(_ o: AABB) -> Bool {
            !(o.max[a1] <= box.min[a1] || o.min[a1] >= box.max[a1] || o.max[a2] <= box.min[a2] || o.min[a2] >= box.max[a2])
        }
        world.eachPrism(where: across) { i in
            let p = world.prisms[i]
            guard across(p.bounds) else { return }
            if axis == 1 {
                if p.footprintOverlaps(x0: box.min.x, x1: box.max.x, z0: box.min.z, z1: box.max.z) { block(p.y0, p.y1) }
            } else {
                let other = axis == 0 ? 2 : 0
                if let (lo, hi) = p.extent(along: axis, from: box.min[other], to: box.max[other]) { block(lo, hi) }
            }
        }
        s.pos[axis] += allowed
        return (allowed, hit)
    }

    private func moveHorizontal(_ s: Soldier, delta: float3) -> float3 {
        let mx = sweep(s, axis: 0, amount: delta.x)
        let mz = sweep(s, axis: 2, amount: delta.z)
        return float3(mx.moved, 0, mz.moved)
    }

    func move(_ s: Soldier, cmd: UserCmd, dt: Float) {
        // Stance
        s.wantsCrouch = cmd.crouch
        let target: Float = s.wantsCrouch ? 1 : 0
        if target < s.crouch {
            // Standing up needs headroom.
            let test = AABB(min: s.pos - float3(Body.halfWidth, -0.1, Body.halfWidth),
                            max: s.pos + float3(Body.halfWidth, Body.standHeight, Body.halfWidth))
            if !world.overlaps(test) {
                s.crouch = Swift.max(target, s.crouch - dt * 7)
            }
        } else if target > s.crouch {
            s.crouch = Swift.min(target, s.crouch + dt * 7)
        }

        let yawF = float3(-sin(s.yaw), 0, -cos(s.yaw))
        let yawR = float3(cos(s.yaw), 0, -sin(s.yaw))
        var wish = yawF * cmd.forward + yawR * cmd.strafe
        let wl = length(wish)
        if wl > 1 { wish /= wl }
        let wishLen = length(wish)
        var maxSpeed: Float = 5.7 * s.weapon.moveScale
        if s.scoped { maxSpeed *= 0.55 }
        if cmd.crouch { maxSpeed *= 0.38 } else if cmd.walk { maxSpeed *= 0.5 }
        let wishSpeed = wishLen * maxSpeed
        let wishDir = wishLen > 1e-4 ? wish / wishLen : float3.zero

        var horizontal = float3(s.vel.x, 0, s.vel.z)
        if s.onGround {
            let speed = length(horizontal)
            if speed > 1e-3 {
                let drop = Swift.max(speed, 2.5) * 7.5 * dt
                horizontal *= Swift.max(speed - drop, 0) / speed
            }
            let cur = dot(horizontal, wishDir)
            let add = wishSpeed - cur
            if add > 0 {
                horizontal += wishDir * Swift.min(add, 80 * dt * Swift.max(wishSpeed, 0.1) / Swift.max(maxSpeed, 0.1))
            }
            if cmd.jump {
                s.vel.y = Body.jumpSpeed
                s.onGround = false
            }
        } else {
            let cur = dot(horizontal, wishDir)
            let capped = Swift.min(wishSpeed, 0.8)
            let add = capped - cur
            if add > 0 { horizontal += wishDir * Swift.min(add, 50 * dt) }
        }
        s.vel.x = horizontal.x
        s.vel.z = horizontal.z
        let rise = s.vel.y
        if !s.onGround { s.vel.y -= Body.gravity * dt } else { s.vel.y = Swift.min(s.vel.y, s.vel.y > 0 ? s.vel.y : 0) }

        let delta = float3(s.vel.x, 0, s.vel.z) * dt
        let start = s.pos
        var moved = moveHorizontal(s, delta: delta)
        // Step up: retry the move from a raised position and keep whichever got further.
        if s.onGround && length_squared(moved) + 1e-7 < length_squared(delta) {
            let flat = s.pos
            s.pos = start
            let up = sweep(s, axis: 1, amount: 0.46)
            let raisedMoved = moveHorizontal(s, delta: delta)
            if length_squared(raisedMoved) > length_squared(moved) + 1e-6 {
                _ = sweep(s, axis: 1, amount: -up.moved)
                moved = raisedMoved
            } else {
                s.pos = flat
            }
        }
        // Hills: a slope is walked up and a bank too steep for that is a wall, which they slide along if either
        // way along it can be walked.
        if let terrain = world.terrain, s.pos.y < terrain.height(s.pos.x, s.pos.z) {
            let wanted = s.pos
            // Up onto the ground where they have got to, unless something solid overhangs the slope there: a boulder
            // is wider at its waist than at its foot.
            func climb() -> Bool {
                let rise = terrain.height(s.pos.x, s.pos.z) - s.pos.y
                return rise <= 0 || !sweep(s, axis: 1, amount: rise).hit
            }
            if !terrain.walkable(from: start, to: wanted) || !climb() {
                s.pos = start
                moved = .zero
                for axis in abs(wanted.x - start.x) > abs(wanted.z - start.z) ? [0, 2] : [2, 0] {
                    var along = start
                    along[axis] = wanted[axis]
                    guard along[axis] != start[axis], terrain.walkable(from: start, to: along) else { continue }
                    var step = float3.zero
                    step[axis] = along[axis] - start[axis]
                    let got = moveHorizontal(s, delta: step)
                    if climb() {
                        moved = got
                        break
                    }
                    s.pos = start
                }
            }
        }
        if delta.x != 0 && abs(moved.x) < abs(delta.x) * 0.5 { s.vel.x = 0 }
        if delta.z != 0 && abs(moved.z) < abs(delta.z) * 0.5 { s.vel.z = 0 }

        // Vertical. The distance is the mean of the speeds at the start and end of the step, which is exact under
        // constant gravity: a jump peaks at the same height at any frame rate.
        let wasGround = s.onGround
        let dy = (rise + s.vel.y) * 0.5 * dt
        if s.vel.y > 0 {
            let r = sweep(s, axis: 1, amount: dy)
            if r.hit { s.vel.y = 0 }
            s.onGround = false
        } else {
            let probe = dy - 0.03
            let r = sweep(s, axis: 1, amount: probe)
            if r.hit {
                s.onGround = true
                s.vel.y = 0
            } else {
                // Walking off small drops stays glued; bigger ones become falls.
                s.onGround = false
                if wasGround { s.vel.y = -0.5 }
            }
            // On a hill: down onto the ground, or walking down a slope, which falls away a little under every step.
            if let terrain = world.terrain {
                let ground = terrain.height(s.pos.x, s.pos.z)
                // Down a slope goes through the same sweep as any fall, so a low wall at the foot of one is landed on.
                let followed = wasGround && !r.hit && s.pos.y - ground < 0.35 && s.pos.y > ground + 0.001
                if followed && sweep(s, axis: 1, amount: ground - s.pos.y).hit {
                    s.onGround = true
                    s.vel.y = 0
                } else if s.pos.y <= ground + 0.001 || followed {
                    s.pos.y = ground
                    s.vel.y = 0
                    let n = terrain.normal(s.pos.x, s.pos.z)
                    if n.y < Terrain.slideBelow {
                        // Too steep to stand on: no footing to jump from, and down it they go. Jumping at a bank
                        // gets nobody up it.
                        s.onGround = false
                        s.vel.x += n.x * n.y * Body.gravity * dt
                        s.vel.z += n.z * n.y * Body.gravity * dt
                    } else {
                        s.onGround = true
                    }
                }
            }
        }
        // Stay in the playable bounds no matter what.
        s.pos.y = Swift.max(s.pos.y, world.terrain?.height(s.pos.x, s.pos.z) ?? 0)

        // Footsteps
        let speed = length(float3(s.vel.x, 0, s.vel.z))
        if s.onGround && speed > 3.2 && !replayingPrediction {
            s.moveStepAccum += speed * dt
            if s.moveStepAccum > 2.3 {
                s.moveStepAccum = 0
                onSound?(.step(s.pos, own: s === player))
                onNetEvent?(.step(soldier: UInt8(s.id)))
                noiseEvents.append((s.pos, s.team, 2.2))
            }
        }
    }

    // MARK: weapons

    func weaponLogic(_ s: Soldier, cmd: UserCmd, dt: Float) {
        s.cooldown = Swift.max(0, s.cooldown - dt)
        s.drawT = Swift.max(0, s.drawT - dt)
        if !cmd.fire { s.shotIndex = 0 }
        let w = s.weapon

        // Recoil and heat recover once the trigger is released.
        let recover = cmd.fire && s.cooldown < w.interval ? 0.0 : 1.0
        if recover > 0 || !w.automatic {
            s.recoil = s.recoil * exp(-dt * 7)
            s.heat = Swift.max(0, s.heat - dt * 0.09)
        }

        // A grenade taken in hand is thrown with the trigger, like firing a gun.
        var throwing = cmd
        if s.grenadeInHand != 0 && cmd.fire && !s.triggerHeld && s.drawT <= 0 {
            if s.grenadeInHand == 1 { throwing.grenade = true } else { throwing.flash = true }
        }
        if updateThrow(s, cmd: throwing, dt: dt) {
            s.triggerHeld = cmd.fire
            return
        }

        // What is in hand: 0 the main gun, 1 the sidearm, 2 a frag, 3 a flashbang.
        if let slot = cmd.selectSlot {
            if slot >= 2 {
                let kind: UInt8 = slot == 2 ? 1 : 2
                if kind != s.grenadeInHand, (kind == 1 ? s.grenades : s.flashbangs) > 0 {
                    s.grenadeInHand = kind
                    s.reloadT = 0
                    s.scoped = false
                    s.drawT = WeaponDef.frag.drawTime
                    s.heat = 0
                }
            } else if slot != s.slot || s.grenadeInHand != 0, slot == 1 ? s.hasSidearm : s.hasPrimary {
                s.grenadeInHand = 0
                s.slot = slot
                s.reloadT = 0
                s.scoped = false
                s.drawT = s.weapon.drawTime
                s.heat = 0
            }
        }
        // One that has gone some other way (the last frag thrown with the grenade key) is not still in hand.
        if s.grenadeInHand != 0, role != .client, (s.grenadeInHand == 1 ? s.grenades : s.flashbangs) == 0 { s.grenadeInHand = 0 }
        if s.grenadeInHand != 0 {
            s.triggerHeld = cmd.fire
            return
        }

        if s.reloadT > 0 {
            s.reloadT -= dt
            if s.reloadT <= 0 && role != .client {
                let need = s.magazineSize - s.mag[s.slot]
                let got = Swift.min(need, s.reserve[s.slot])
                s.mag[s.slot] += got
                // In a territory match nobody runs out of pistol rounds.
                if !(mode == .territory && s.slot == 1) { s.reserve[s.slot] -= got }
            }
            s.triggerHeld = cmd.fire
            return
        }

        if cmd.scopeToggle && w.kind == .marksman {
            s.scoped.toggle()
        }
        if w.kind != .marksman { s.scoped = false }

        let wantsReload = cmd.reload && s.mag[s.slot] < s.magazineSize && s.reserve[s.slot] > 0
        if wantsReload {
            startReload(s)
            s.triggerHeld = cmd.fire
            return
        }

        let pulled = w.automatic ? cmd.fire : (cmd.fire && !s.triggerHeld)
        s.triggerHeld = cmd.fire
        guard pulled, s.cooldown <= 0, s.drawT <= 0 else { return }
        if s.mag[s.slot] <= 0 {
            if s.reserve[s.slot] > 0 {
                startReload(s)
            } else if s === player {
                onSound?(.dryFire)
                s.cooldown = 0.3
            } else if s.slot == 0 && s.hasSidearm {
                s.slot = 1
                s.drawT = WeaponDef.def(s.sidearm).drawTime
            }
            return
        }
        fire(s, w)
    }

    func startReload(_ s: Soldier) {
        s.reloadT = s.reloadTime
        s.scoped = false
        onSound?(.reload(own: s === player))
        onNetEvent?(.reload(soldier: UInt8(s.id)))
    }

    func currentSpread(_ s: Soldier) -> Float {
        let w = s.weapon
        var spread = w.spreadBase
        if w.kind == .marksman && s.scoped { spread = 0.0004 }
        let speed = length(float2(s.vel.x, s.vel.z))
        let t = saturate((speed - 1.2) / 4.2)
        spread += w.spreadMove * t * t
        if !s.onGround { spread += w.spreadMove * 1.4 + (w.kind == .smg ? 0.008 : 0.03) }
        spread += s.heat
        if s.crouch > 0.5 { spread *= 0.75 }
        return spread
    }

    private func fire(_ s: Soldier, _ w: WeaponDef) {
        statsShots += 1
        // A client only predicts the feel of a shot. The host counts ammo and decides what it hit.
        if role != .client { s.mag[s.slot] -= 1 }
        s.cooldown = w.interval

        let spread = currentSpread(s)
        let ang = randf(0, 2 * .pi)
        let rad = spread * sqrt(randf(0, 1))
        let yawOff = cos(ang) * rad
        let pitchOff = sin(ang) * rad
        // Bullets land where the view recoil points, plus a bit more (it "climbs" past the crosshair).
        let aimYaw = s.yaw + s.recoil.x * 1.6 + yawOff
        let aimPitch = s.pitch + s.recoil.y * 1.6 + pitchOff
        let dir = viewForward(yaw: aimYaw, pitch: aimPitch)
        let origin = s.eye

        // Recoil grows: a straight climb then a side-to-side wander.
        let n = Float(s.shotIndex)
        s.recoil.y += w.kick * (n < 8 ? 1.0 : 0.25)
        s.recoil.x += w.kick * 0.6 * (n < 4 ? randf(-0.3, 0.3) : sin(n * 0.55) * 1.3)
        s.recoil.y = Swift.min(s.recoil.y, 0.14)
        s.shotIndex += 1
        s.heat = Swift.min(s.heat + w.heatPerShot, w.heatMax)
        if w.kind == .marksman { s.scoped = false }
        s.anim.fireKick = 1
        s.anim.muzzleFlash = 0.05

        onSound?(.shot(w.kind, s.pos, own: s === player))
        noiseEvents.append((s.pos, s.team, 0))
        if role == .client { return }

        // Trace against the world, then against enemies.
        let maxRange: Float = 300
        let wall = world.raycast(origin: origin, dir: dir, maxT: maxRange)
        var best = wall?.t ?? maxRange
        var victim: Soldier?
        var zone = 0
        for t in soldiers where t.alive && isEnemy(t, s) && !t.kit.aboard {
            if let (d, z) = hitTest(t, origin: origin, dir: dir, maxT: best) {
                best = d
                victim = t
                zone = z
            }
        }
        let end = origin + dir * best
        statsShotDist += best
        if victim != nil { statsHits += 1 }
        // The tracer starts at the muzzle, not the eye.
        let muzzle = s === player && !playerAutopilot
            ? origin + viewForward(yaw: s.yaw, pitch: s.pitch) * 0.6 + float3(0, -0.08, 0)
            : s.eye + float3(0, -0.2, 0) + viewForward(yaw: s.yaw, pitch: s.pitch) * 0.8
        effects.addTracer(from: muzzle, to: end)
        onNetEvent?(.shot(soldier: UInt8(s.id), weapon: UInt8(w.kind.rawValue), muzzle: muzzle, end: end))

        if let v = victim {
            applyDamage(v, from: s, weapon: w, zone: zone, distance: best, dir: dir)
            effects.addHitSmoke(at: end, dir: -dir, headshot: zone == 0)
            onSound?(.hit(end))
            onNetEvent?(.hitSmoke(pos: end, dir: -dir, headshot: zone == 0))
        } else if let h = wall {
            effects.addImpact(at: h.position, normal: h.normal, metal: h.isMetal)
            onSound?(.impact(h.position, metal: h.isMetal))
            onNetEvent?(.impact(pos: h.position, normal: h.normal, metal: h.isMetal))
        }
    }

    /// zone: 0 head, 1 body and arms, 2 legs. Normally the pieces of the soldier as last drawn (`SoldierAnim.hitShapes`),
    /// put where they stand now, so that arms and legs count wherever the animation has them. With no pose to go on
    /// (nothing drawing, as in the tests) a simpler figure: a ball round the skull from the chin to the crown, and a
    /// capsule from the hips up to the base of the neck with a bar across the shoulders, so that the body stops short of
    /// the head and a shot at the face is a headshot from any side.
    func hitTest(_ t: Soldier, origin: float3, dir: float3, maxT: Float) -> (Float, Int)? {
        let h = t.height
        let p = t.pos
        // Nowhere near them
        let middle = p + float3(0, h * 0.5, 0)
        guard length(origin + dir * Swift.max(dot(middle - origin, dir), 0) - middle) < 1.6 else { return nil }
        var result: (Float, Int)?
        func nearer(_ d: Float?, _ zone: Int) {
            if let d = d, d < (result?.0 ?? maxT) { result = (d, zone) }
        }
        if time - t.anim.posedAt < 0.25 && !t.anim.hitShapes.isEmpty {
            let root = float4x4(translation: p) * float4x4(rotationY: t.yaw + .pi / 2)
            for s in t.anim.hitShapes {
                nearer(rayCapsule(origin: origin, dir: dir, a: root.transformPoint(s.a), b: root.transformPoint(s.b), r: s.radius), s.zone)
            }
            return result
        }
        let across = normalize(cross(viewForward(yaw: t.yaw, pitch: 0), float3(0, 1, 0))) * 0.17
        let shoulders = p + float3(0, h - 0.36, 0)
        nearer(raySphere(origin: origin, dir: dir, center: t.headCenter, r: 0.145), 0)
        nearer(rayCapsule(origin: origin, dir: dir, a: p + float3(0, h * 0.52, 0), b: p + float3(0, h - 0.52, 0), r: 0.25), 1)
        nearer(rayCapsule(origin: origin, dir: dir, a: shoulders - across, b: shoulders + across, r: 0.075), 1)
        nearer(rayCapsule(origin: origin, dir: dir, a: p + float3(0, 0.12, 0), b: p + float3(0, h * 0.5, 0), r: 0.2), 2)
        return result
    }

    func applyDamage(_ v: Soldier, from s: Soldier, weapon w: WeaponDef, zone: Int, distance: Float, dir: float3) {
        var dmg = w.damage * Game.damageScale(level: gunLevel(of: s, firing: w)) * Swift.max(0.4, 1 - w.rangeFalloff * distance / 10)
        switch zone {
        case 0: dmg *= w.headMultiplier
        case 2: dmg *= 0.75
        default: break
        }
        if mode == .royale {
            dmg = royaleAbsorb(v, dmg)
        } else if v.armor > 0 {
            let reduced = dmg * w.armorPen
            v.armor = Swift.max(0, v.armor - (dmg - reduced) * 0.5)
            dmg = reduced
        }
        if zone == 0 && w.headshotKills { dmg = Swift.max(dmg, v.health) }
        if isEnemy(v, s) { s.credit(damage: Swift.min(dmg, Swift.max(v.health, 0)), headshot: zone == 0) }
        v.health -= dmg
        v.lastHitFrom = s.pos
        v.hurtFlash = 1
        onNetEvent?(.hurt(victim: UInt8(v.id), from: s.pos))
        onNetEvent?(.hitConfirm(shooter: UInt8(s.id), headshot: zone == 0))
        v.brain?.notifyHit(by: s)
        if s === player {
            hitMarker = 0.22
            hitMarkerHead = zone == 0
            onSound?(.hitConfirm(headshot: zone == 0))
        }
        if v.health <= 0 {
            kill(v, by: s, weapon: w.name, headshot: zone == 0)
        }
    }

    /// `reward` is what the kill pays, for a weapon that isn't the one in the killer's hands.
    func kill(_ v: Soldier, by s: Soldier?, weapon: String, headshot: Bool, reward: Int? = nil) {
        guard v.alive else { return }
        v.alive = false
        v.health = 0
        v.deaths += 1
        v.deadFor = 0
        v.missedWave = false
        v.streak = 0
        v.blind = 0
        v.deaf = 0
        v.grenadeInHand = 0
        // The one shot in the head hears it.
        if v === player && headshot { onSound?(.headshotDeath) }
        v.scoped = false
        v.reloadT = 0
        statsKills += 1
        // In a territory match everyone carries their class's kit: none of it is left lying about to pick up.
        if mode == .charge { dropOnDeath(v) }
        onNetEvent?(.kill(killer: s.map { Int8($0.id) } ?? -1, victim: UInt8(v.id), weapon: weapon, headshot: headshot))
        if let s = s, s !== v {
            s.kills += 1
            if isEnemy(s, v) { s.creditKill() }
            if isEnemy(s, v) && mode == .territory {
                earn(s, Game.killPoints)
                resupply(s)
            }
            if isEnemy(s, v) {
                award(s, .kill)
                if headshot { award(s, .headshot) }
            }
            if isEnemy(s, v) { pay(s, reward ?? s.weapon.killReward, .kill) }
            if s === player { onSound?(.kill) }
            killFeed.append(KillEntry(killer: s.name, killerTeam: s.team, victim: v.name, victimTeam: v.team, weapon: weapon, headshot: headshot))
            // Ten in a row without dying, in a territory match, earns a flashbang: said after the kill that did it.
            if isEnemy(s, v) {
                s.streak += 1
                if mode == .territory && s.streak % Game.streakForFlash == 0 { earnFlash(s) }
            }
        } else {
            killFeed.append(KillEntry(killer: "", killerTeam: v.team, victim: v.name, victimTeam: v.team, weapon: weapon, headshot: false))
        }
        if killFeed.count > 6 { killFeed.removeFirst() }
        if v.hasBomb {
            v.hasBomb = false
            bombDropped = true
            bombPos = float3(v.pos.x, world.groundHeight(at: v.pos + float3(0, 0.5, 0)), v.pos.z)
        }
        if defuser === v { defuser = nil }
        if mode == .royale { royaleDeath(v) }
    }

    // MARK: objective

    private func objective(_ s: Soldier, cmd: UserCmd, dt: Float) {
        // Pick up a dropped charge
        if s.team == .attackers && bombDropped && !bombPlanted && length(s.pos - bombPos) < 1.4 {
            bombDropped = false
            s.hasBomb = true
            if s === player { onSound?(.pickup) }
            onNetEvent?(.pickup(soldier: UInt8(s.id)))
        }

        let speed = length(float2(s.vel.x, s.vel.z))
        // Plant
        if s.team == .attackers && s.hasBomb && phase == .live, let site = map.isInSite(s.pos) {
            if cmd.use && s.onGround && speed < 1.0 {
                s.plantT += dt
                if s.plantT >= Game.plantDuration {
                    plant(by: s, site: site)
                }
            } else {
                s.plantT = 0
            }
        } else {
            s.plantT = 0
        }

        // Defuse
        if s.team == .defenders && bombPlanted && phase == .planted {
            if cmd.use && length(s.pos - bombPos) < 1.8 && speed < 1.0 {
                if defuser == nil { defuser = s }
                if defuser === s {
                    s.defuseT += dt
                    if s.defuseT >= Game.defuseDuration {
                        onSound?(.defused)
                        onNetEvent?(.defused)
                        award(s, .defuse)
                        payObjective(.defenders, hero: s, heroAmount: Game.defuseReward, teamAmount: Game.defuseTeamReward, .defuse)
                        bombPlanted = false
                        defuser = nil
                        endRound(.bombDefused)
                    }
                }
            } else {
                s.defuseT = 0
                if defuser === s { defuser = nil }
            }
        }
    }

    private func plant(by s: Soldier, site: Int) {
        s.hasBomb = false
        s.plantT = 0
        pay(s, Game.plantReward, .plant)
        award(s, .plant)
        bombPlanter = s
        bombPlanted = true
        bombDropped = false
        bombSite = site
        bombPos = float3(s.pos.x, s.pos.y, s.pos.z)
        bombTimer = Game.bombTime
        bombBeep = 0
        phase = .planted
        onSound?(.plantComplete)
        onNetEvent?(.planted)
        banner = ""
    }

    private func updateBomb(_ dt: Float) {
        bombTimer -= dt
        bombBeep -= dt
        if bombBeep <= 0 {
            let urgency = saturate(1 - bombTimer / Game.bombTime)
            bombBeep = lerp(1.1, 0.14, urgency * urgency)
            onSound?(.bombBeep(bombPos))
        }
        if bombTimer <= 0 {
            explodeBomb()
        }
    }

    private func explodeBomb() {
        bombPlanted = false
        onSound?(.explosion(bombPos))
        onNetEvent?(.explosion(pos: bombPos))
        effects.addExplosion(at: bombPos)
        shake = 1.3
        for s in soldiers where s.alive {
            let d = length(s.pos - bombPos)
            if d < 22 {
                let damage = 220 * (1 - d / 22)
                s.health -= damage
                s.hurtFlash = 1
                if s.health <= 0 {
                    kill(s, by: nil, weapon: "charge", headshot: false)
                }
            }
        }
        payObjective(.attackers, hero: bombPlanter, heroAmount: Game.detonationReward, teamAmount: Game.detonationTeamReward, .detonation)
        endRound(.bombExploded)
    }
}
