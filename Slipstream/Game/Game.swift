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
    /// Knocked down rather than killed (royale).
    var knock = false
    var age: Float = 0
}

/// Sound and combat events the audio layer and the bots react to.
enum GameSound {
    case shot(WeaponKind, float3, own: Bool)
    case step(float3, on: Footing = .hard, own: Bool)
    case impact(float3, metal: Bool)
    case hit(float3)
    case hitConfirm(headshot: Bool)
    case kill
    /// The player's own death by a shot in the head.
    case headshotDeath
    case reload(own: Bool)
    case dryFire
    /// A pump shotgun racked after a shot (`Shotguns.swift`); a shell going into the player's own gun; a weapon light
    /// switched on or off (`Attachments.swift`).
    case pump(float3, own: Bool)
    case shellIn
    case lightClick(float3, own: Bool)
    case bombBeep(float3)
    case plantComplete
    case explosion(float3)
    case grenadeBlast(float3)
    case grenadePin
    /// A flashbang going off, and the ringing it leaves in the player's ears: how badly, 0 to 1.
    case flashBang(float3)
    case earsRinging(Float)
    /// A smoke grenade popping (`Smoke.swift`): the crack of its igniter. The canister's hiss after is a loop of its own
    /// (`AudioSystem.setSmokeHiss`).
    case smokePop(float3)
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
    /// Jumps, landings, slides and the rest (`Movement.swift`).
    case move(MoveSound, float3, own: Bool)
    /// Zombie mode (`ZombieNoise.swift`, heard in `ZombieAudio.swift`): one of the dead crying out (its kind, a
    /// `ZombieKind`'s raw value, and a number to pick a take by), a footfall (dragging a leg or not), its claws landing
    /// on someone (`own` on the player), and a wave coming or put down.
    case zombie(ZombieCry, float3, kind: Int, take: Int)
    case zombieStep(float3, kind: Int, drag: Bool)
    case zombieClaw(float3, own: Bool)
    case zombieWave(start: Bool)
    /// Royale: the player knocked someone down; the player was knocked down; someone got back up.
    case knock
    case knockedDown
    case revived
    /// A ping for the player's side (`Comms.swift`).
    case ping(PingCue)
    /// The ANVIL (`MechAnvil.swift`): a plasma cannon firing, a bolt bursting, its cannons venting their heat.
    case plasma(float3, own: Bool)
    /// The anti-mech suit's katana drawn or put away, and swung (`Katana.swift`).
    case katana(KatanaSound, float3, own: Bool)
    /// A mech's thrusters firing for a dash, and a round from its cannon (`Mech.swift`).
    case mechDash(float3, own: Bool)
    /// SYLVARA's jets (`MechSylvara.swift`): the same roar as a dash, softer, as they hold it up (`burst` false), a
    /// little louder as they light for a takeoff or a roll.
    case sylvaraJet(float3, own: Bool, burst: Bool)
    case mechCannon(float3, own: Bool)
    /// PHASM (`MechPhasm.swift`): its blink, torn open where it goes in and where it comes out; its cloak going on or off.
    case phasmBlink(float3, float3, own: Bool)
    /// RAIJIN (`MechRaijin.swift`): into the void (a suck of air and a thunderclap) or out of it (a crack and a rising
    /// shimmer); its beam firing (a thunderous blast), and its crackling hum, again every couple of seconds it lasts.
    case raijinVoid(float3, into: Bool, own: Bool)
    case raijinBeam(float3, start: Bool, own: Bool)
    case phasmCloak(float3, on: Bool)
    case plasmaHit(float3)
    case vent(float3)
    /// SYLVARA's rifle (`MechSylvara.swift`): its charge, and the shot.
    case sniperCharge(float3, own: Bool)
    case sniperShot(float3, own: Bool)
    /// The knife: its cut through the air, and what it meets (`Knife.swift`).
    case knife(KnifeSound, float3, own: Bool)
    /// Mech Royale: a hex wall struck, and a bomber passing over as it lets a bomb go (`HexGame.swift`).
    case wallPing(float3)
    case jetPass(float3)
    /// Mech Royale: a hex's bomb (`HexGame.swift`): a blast heard and felt across the city.
    case megaBlast(float3)
    /// The announcer, saying what is happening (`Assets/audio/announcer/`).
    case announce(AnnouncerLine)
    /// In the cockpit (`HUDRoyale.watchMechHits`): the pilot's mech hit, with an alarm under it when its armour is low;
    /// and a rocket locking onto it, faster once locked.
    /// `damage` is how much armour the blow took (a round, a rocket, a sword), for how hard it sounds.
    case mechHit(damage: Float, low: Bool)
    case lockTone(locked: Bool)
    /// An enemy SYLVARA's laser on the pilot's mech (`HUDRoyale.watchMechHits`).
    case mechTargeted
    /// A mech's foot coming down (`MechSounds.swift`): which foot (0 or 1), and how hard (about 0.5 walking, 1
    /// running); and coming down to the ground from a height (0 to 1 by how hard).
    case mechStep(float3, kind: Mech.Kind, foot: Int, strength: Float, own: Bool)
    case mechLand(float3, kind: Mech.Kind, strength: Float, own: Bool)
    /// A mech's rocket leaving its pod (`Mech.fireRocket`).
    case mechRocket(float3, own: Bool)
    /// A sword stroke or a punch starting, and landing (`Mech.swordStrike`, `MechAnvil.presentSmash`).
    case mechSwing(float3, own: Bool)
    case mechStrike(float3, punch: Bool, own: Bool)
    /// The player climbing into a mech (its hatch and its power coming up), and out (powering down).
    case mechBoard(Mech.Kind)
    case mechLeave(Mech.Kind)
    /// A mech wrecked (`MechStates.swift`): its power dying with a whine and its frame groaning as its knees give, and
    /// its hull hitting the ground; kneeling, empty, or rising as its pilot climbs in, on its hydraulics.
    case mechPowerDown(float3, kind: Mech.Kind)
    case mechCollapse(float3, kind: Mech.Kind)
    case mechKneel(float3, kind: Mech.Kind, rising: Bool, own: Bool)
    /// A building's parts about to come down: a crack and a long creak (`GameCollapse.swift`); and coming down, a crash
    /// and the roar of it, `size` 0 to 1 by how much.
    case buildingGroan(float3)
    case buildingCollapse(float3, size: Float)
    /// Something out in the open breaking (`GamePieces.swift`): boards splintering, steel tearing, concrete cracking
    /// apart; `size` 0 to 1 by how much of it there was.
    case pieceBreak(float3, PieceSound, size: Float)
    /// A street light giving way to a mech (`GameStreetLights.swift`): its pole creaking as it bends, breaking, and
    /// hitting the ground; `size` 0 to 1 by how tall it is.
    case streetLight(float3, StreetLightSound, size: Float)
    /// A door swinging open, its latch and the shove; or shut, into its frame (`GameDoors.swift`).
    case door(float3, open: Bool, metal: Bool)
    /// The cleric's bubble going up (its shield breaking into it: a deep swell and a shimmer of bells), or coming down
    /// (`MechCleric.swift`).
    case clericBubble(float3, up: Bool)
}

enum NetRole {
    case offline, host, client
}

final class Game {
    var role = NetRole.offline
    /// Soldiers on foot with a SYLVARA surge round's electricity in them (`SylvaraRounds.swift`), by id.
    var surged: [Int: SurgeOnFoot] = [:]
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
    /// Royale: the mechs bought this match (`Mech.swift`), the rockets they have fired, and the last mech's number.
    var mechs: [Mech] = []
    var projectiles: [Projectile] = []
    /// While a blast goes off on the face of a cleric's bubble (`MechCleric.swift`): whose, which has taken it whole.
    var bubbleSheltering: Mech?
    /// Mechs bought and coming down out of the sky that the player has been told of (`SkyDrop.swift`), newest last; and
    /// every one seen coming, by id, so each is told once.
    var skyCallouts: [SkyCallout] = []
    var skySeen: Set<Int> = []
    /// Royale: anti-mech suits standing empty (`Suit.swift`), and the last one's number.
    var emptySuits: [EmptySuit] = []
    var nextSuitID = 0
    /// Cars set alight by one beside them going off, about to go up themselves (`GameDestruction.swift`).
    var pendingCarBlasts: [PendingCarBlast] = []
    /// Buildings coming down: what each part has taken, what is about to go, the pieces falling (`GameCollapse.swift`).
    var collapse = CollapseState()
    /// Street lights bent by mechs or lying where they fell (`GameStreetLights.swift`).
    var streetLights = StreetLightState()
    /// The city's doors that aren't simply shut (`GameDoors.swift`).
    var doors = DoorState()
    /// Rubble landed or a building's parts gone in this box: what bots find their way round has changed.
    var rubbleChanged: ((AABB) -> Void)?
    /// For `--destruction-test`, which looks at holes in walls on their own: blasts and blows don't hurt the parts of
    /// buildings (`GameCollapse.swift`).
    var buildingsStand = false
    /// The team maps' barrels, and the red ones set alight a moment ago (`Barrels.swift`).
    var barrels: [MapBarrel] = []
    var pendingBarrelBlasts: [PendingBarrelBlast] = []
    /// Bullets on their way (`Bullets.swift`).
    var bullets: [Bullet] = []
    /// Where the ANVIL's plasma bolts have struck a wall lately, how many, and when the last did (`MechAnvil.swift`): a
    /// few to one spot melt a hole through it.
    var plasmaMarks: [(pos: float3, hits: Int, t: Float)] = []
    var mechSerial = 0
    var nextGrenadeId: UInt16 = 0
    var statsGrenades = 0
    /// Smoke grenades thrown (`Smoke.swift`).
    var statsSmokes = 0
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
    /// Whether `--try-cockpit`'s mech has been put down this match (`MechBoarding.swift`).
    var triedCockpit = false
    /// The outfit each soldier wears, indexed by soldier id.
    var characterIDs: [String] = []

    var phase: RoundPhase = .freeze
    var phaseTime: Float = 0
    var timeLeft: Float = 0
    var roundNumber = 0
    var scores = [0, 0]
    var matchOver = false
    /// Goes up with every match started, team or royale: how a watcher tells one match from the next.
    var matchSerial = 0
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
    /// Who put the charge down on purpose, and when: they don't walk straight back over it (`dropCharge`).
    var bombDroppedBy = -1
    var bombDroppedAt: Float = 0
    var bombSite = 0
    var defuser: Soldier?
    /// Who planted this round's charge, to pay them again if it goes off.
    var bombPlanter: Soldier?
    /// What people have said. It carries on from round to round and match to match.
    var chatLines: [ChatLine] = []
    /// What the player just earned, for the HUD.
    var moneyToasts: [MoneyToast] = []
    /// Royale: someone in the squad has just been bought back.
    var royaleNotice: RoyaleNotice?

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
    /// The attackers have been called to the charge: they leave their lanes and all go where it goes.
    var chargeCalled = false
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
    /// Input for a soldier from outside, in place of their own or their bot's (the trailer's directed scenes): nil
    /// leaves them to it.
    var directedCommand: ((Soldier) -> UserCmd?)?
    /// The battle royale in progress, in a royale match.
    var royale: RoyaleState?
    /// Whether the next royale set up is Mech Royale (`HexRoyale.swift`): big Austin's, in the game; off for the tests
    /// that use the map, unless they ask for it.
    var royaleHexes = false
    /// The last Mech Royale's final three on this Mac, so the next ends somewhere else (`freshHexSeed`).
    var lastHexTrio: [Int] = []
    /// Pings and their callouts (`Comms.swift`).
    let comms = SquadComms()

    /// The host's record of where everyone was at each snapshot it sent, for the last second (`LagCompensation.swift`).
    var rewindHistory: [RewindFrame] = []

    // Stats for the headless simulation check
    var statsShots = 0
    var statsHits = 0
    var statsShotDist: Float = 0
    /// How far bots' targets were when they fired (the shot distance above is where the bullet stopped).
    var statsTargetDist: Float = 0
    var statsTargetShots = 0
    var statsShotTable: [String: SIMD2<Int>] = [:]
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
        findBarrels()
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
        findBarrels()
        droppedOnLoad()
    }

    private func droppedOnLoad() {
        clearMechsLeftOver()
        effects.clear()
        noiseEvents.removeAll()
        killFeed.removeAll()
    }

    /// The mechs, empty suits and plasma scorch of a match gone by.
    func clearMechsLeftOver() {
        mechs.removeAll()
        emptySuits.removeAll()
        plasmaMarks.removeAll()
        for s in soldiers { s.mechID = nil }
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
        // By the collision: on a big map the drawn scene may not be built yet, and these must come out the same every time.
        nav.standingPlaces(around: centre, radius: radius, spacing: 2.6) { [world] place, middle in
            world.collisionClear(middle + float3(0, 1.4, 0), place + float3(0, 1.4, 0))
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
        matchSerial += 1
        scores = [0, 0]
        lossStreak = [0, 0]
        underdogLosses = [0, 0]
        underdogNext = nil
        underdogTeam = nil
        for s in soldiers { s.bank = nil }
        matchOver = false
        resultsTime = 0
        roundNumber = 0
        // Red barrels are one use a match, not a round: back for a new match.
        resetBarrels()
        // A royale places its own mechs; any other match has none, whatever the last one left (Game Master goes
        // straight from a Mech Royale to a Territory, a mech still dropping in would hang in the sky).
        if royale == nil { clearMechsLeftOver() }
        for s in soldiers {
            s.money = Game.startingMoney
            s.kills = 0
            s.deaths = 0
            s.matchKills = 0
            s.matchDamage = 0
            s.matchHeadshots = 0
            s.primary = nil
            s.launcher = nil
            s.mods = [GunMods(), GunMods(), GunMods()]
            s.classGunMods = [GunMods](repeating: GunMods(), count: SoldierClass.choices.count)
            s.armor = 0
            s.alive = false
            // A player keeps the class they chose last time; each bot picks one, and the gun it takes it with.
            if !s.isPlayer && !s.remoteControlled { s.wantedGun = botChoice() }
            s.spawnChoice = -1
            s.classLevel = [0, 0, 0, 0]
            s.xp = 0
            s.advancesTaken = 0
            s.bigMagazine = 0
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
        bullets.removeAll()
        worldWeaponRevision &+= 1
        thrownGrenades.removeAll()
        clearSmokes()
        banner = ""
        highlights.removeAll()
        killFeed.removeAll()
        effects.clear()
        attackSiteIndex = Int.random(in: 0...1)
        chargeCalled = false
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
            if s.money >= WeaponDef.fifty.price + 1000 && Int.random(in: 0..<40) == 0 {
                // Rarely the .50, when there is a lot to spend.
                s.money -= WeaponDef.fifty.price
                s.give(.fifty)
            } else if s.money >= WeaponDef.marksman.price + 1000 && Int.random(in: 0..<10) == 0 {
                s.money -= WeaponDef.marksman.price
                s.give(.marksman)
            } else if s.money >= WeaponDef.fal.price + Game.armorPrice && Int.random(in: 0..<7) == 0 {
                // Now and then the FAL, with armour still to buy; the gunsmith below may scope it.
                s.money -= WeaponDef.fal.price
                s.give(.fal)
            } else if s.money >= WeaponDef.autoShotgun.price + Game.armorPrice && Int.random(in: 0..<9) == 0 {
                // Now and then a shotgun, for the close rooms: the AUTO-12 with money, else the pump.
                s.money -= WeaponDef.autoShotgun.price
                s.give(.autoShotgun)
            } else if s.money >= WeaponDef.pumpShotgun.price && Int.random(in: 0..<9) == 0 {
                s.money -= WeaponDef.pumpShotgun.price
                s.give(.pumpShotgun)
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
        // Pistol rounds and well-off soldiers sometimes spring for the Desert Eagle. Anyone with no sidearm buys the P9
        // otherwise, while they can: it is that or the knife.
        let spare = s.primary == nil ? 0 : Game.armorPrice
        let basic = !s.hasSidearm || s.sidearm == .pistol
        if basic && s.money >= WeaponDef.pistolShotgun.price + spare && Int.random(in: 0..<8) == 0 {
            // Now and then the HOWDAH: two shells for the corner.
            s.money -= WeaponDef.pistolShotgun.price
            dropForPurchase(of: .pistolShotgun, by: s)
            s.give(.pistolShotgun, draw: s.primary == nil)
        } else if basic && s.money >= WeaponDef.heavyPistol.price + spare
            && Int.random(in: 0..<(s.primary == nil ? 2 : 4)) == 0 {
            s.money -= WeaponDef.heavyPistol.price
            dropForPurchase(of: .heavyPistol, by: s)
            s.give(.heavyPistol, draw: s.primary == nil)
        } else if !s.hasSidearm && s.money >= WeaponDef.pistol.price {
            s.money -= WeaponDef.pistol.price
            s.give(.pistol, draw: s.primary == nil)
        }
        if s.armor < 50 && s.money >= Game.armorPrice {
            s.money -= Game.armorPrice
            s.armor = 100
        }
        // Money to spare goes into the main gun, a part at a time.
        if s.primary != nil { botGunsmith(s, slot: 0, keep: 2500) }
        // With the essentials paid for, grenades.
        while s.grenades < Game.maxGrenades && s.money >= Game.grenadePrice + 600 && Int.random(in: 0..<2) == 0 {
            s.money -= Game.grenadePrice
            s.grenades += 1
        }
        // And now and then a smoke, to cover a plant, a defuse or a way out.
        if s.smokes < Game.maxSmokes && s.money >= Game.smokePrice + 900 && Int.random(in: 0..<3) == 0 {
            s.money -= Game.smokePrice
            s.smokes += 1
        }
    }

    static let armorPrice = 650

    /// Purchase for the human player; returns a status message.
    @discardableResult
    func buy(_ item: Int, for buyer: Soldier? = nil) -> Bool {
        let p = buyer ?? player!
        if mode == .territory { return !matchOver && chooseInTerritory(item, for: p) }
        // Planting a mobile buy station: away from the stations, so before asking whether they're at one.
        if mode == .royale && item == RoyaleShopItem.plantStation.rawValue {
            guard p.kit.mobileStation, plantSpot(for: p) != nil else { return false }
            if role == .client {
                pendingBuy = item
                return true
            }
            guard plantStation(p) else { return false }
            if p === player { onSound?(.buy) }
            onNetEvent?(.buy(soldier: UInt8(p.id)))
            return true
        }
        // Mech Killstreak: the mech to come in next, from anywhere at any time (`MechKillstreak.swift`).
        if mode == .royale, killstreakMode, item >= Killstreak.pickCode, item < Killstreak.pickCode + Killstreak.kinds.count {
            let kind = Killstreak.pick(item - Killstreak.pickCode)
            if role == .client {
                royale?.killstreak?.pendingPick = kind
                royale?.killstreak?.pendingSentAt = time
                pendingBuy = item
                return true
            }
            return pickKillstreakMech(p, kind)
        }
        // Downpour: the mech in the garage and the sidearm to start with, from anywhere (`DownpourShop.swift`).
        if mode == .royale, let d = royale?.downpour {
            if item >= Killstreak.pickCode, item < Killstreak.pickCode + Killstreak.kinds.count {
                let kind = Killstreak.pick(item - Killstreak.pickCode)
                if role == .client {
                    d.pendingPick = kind
                    pendingBuy = item
                    return true
                }
                return pickDownpourMech(p, kind)
            }
            // Where they come in, from anywhere at any time (`DownpourPick.swift`).
            if item >= Downpour.pickCode, item < Downpour.pickCode + 1 + Downpour.pickStations {
                let k = item - Downpour.pickCode - 1
                if role == .client {
                    d.pendingSpawn = k
                    d.pendingSpawnSentAt = time
                    pendingBuy = item
                    return true
                }
                return pickDownpourStation(p, k)
            }
            if item >= Downpour.sidearmCode, item < Downpour.sidearmCode + Downpour.sidearms.count {
                if role == .client {
                    pendingBuy = item
                    return true
                }
                return pickDownpourSidearm(p, Downpour.sidearms[item - Downpour.sidearmCode])
            }
        }
        guard canBuy(p) else { return false }
        if role == .client {
            // The host decides; its answer arrives with the next snapshot.
            pendingBuy = item
            return true
        }
        if Game.decodeMod(item) != nil {
            guard buyMod(p, code: item) else { return false }
            if p === player { onSound?(.buy) }
            onNetEvent?(.buy(soldier: UInt8(p.id)))
            return true
        }
        if mode == .royale {
            guard royaleBuy(item, p) else { return false }
            if p === player { onSound?(.buy) }
            onNetEvent?(.buy(soldier: UInt8(p.id)))
            return true
        }
        switch item {
        case 1, 2, 3, 4, 6, 9, 10, 11, 13, 14, 15:
            // Armor keeps 5, so that the keys people already know don't move; the FAL came later and is 9, the P9 (once
            // everyone had one free) 10, the .50 11; the smoke took 12, and the shotguns 13 to 15 (`Shotguns.swift`).
            let kinds: [Int: WeaponKind] = [1: WeaponDef.teamRifle(p.team), 2: .smg, 3: .marksman, 4: .heavyPistol, 6: .machineGun, 9: .fal, 10: .pistol, 11: .fifty,
                                            13: .pistolShotgun, 14: .pumpShotgun, 15: .autoShotgun]
            let k = kinds[item]!
            let d = WeaponDef.def(k)
            let owned = d.isHandgun ? p.hasSidearm && p.sidearm == k : p.primary == k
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
        case Game.smokeBuyCode:
            guard p.smokes < Game.maxSmokes, p.money >= Game.smokePrice else { return false }
            p.money -= Game.smokePrice
            p.smokes += 1
        default:
            return false
        }
        if p === player { onSound?(.buy) }
        onNetEvent?(.buy(soldier: UInt8(p.id)))
        return true
    }

    var canBuy: Bool { canBuy(player) }

    /// Buy pressed away from a station, carrying a mobile one: plants it where there is room. Whether it did (or, on a
    /// client, asked the host to).
    func plantFromBuyKey() -> Bool {
        guard mode == .royale, let p = player, p.kit.mobileStation, !canBuy(p) else { return false }
        return buy(RoyaleShopItem.plantStation.rawValue)
    }

    func canBuy(_ p: Soldier) -> Bool {
        if mode == .royale { return royaleCanBuy(p) }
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
        tryCockpit()
        updateBullets(dt: dt)
        updateBarrels(dt: dt)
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
        // Buildings coming down (`GameCollapse.swift`): what is due falls, and the pieces in the air.
        updateCollapse(dt: dt)
        updateCollapseEffects(dt: dt)
        updateGrenades(dt: dt)
        updateComms(dt: dt)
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
                followCharge()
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
            if let directed = directedCommand?(s) {
                cmd = directed
            } else if s.isPlayer && !playerAutopilot {
                cmd = playerCmd ?? UserCmd(yaw: s.yaw, pitch: s.pitch)
            } else {
                cmd = s.zombie != nil ? zombieThink(s, dt: dt) : s.npc ? npcThink(s, dt: dt) : s.brain?.think(game: self, dt: dt) ?? UserCmd(yaw: s.yaw, pitch: s.pitch)
            }
            s.hurtFlash = Swift.max(0, s.hurtFlash - dt * 2)
            if !s.alive {
                s.vel = .zero
                continue
            }
            // Aboard the dropship nobody moves: Jump leaves it. They can ping where to land.
            if s.kit.aboard {
                takePing(s, &cmd)
                s.yaw = cmd.yaw
                s.pitch = cmd.pitch
                if s.isPlayer && !playerAutopilot && cmd.jump { playerJump() }
                continue
            }
            simulate(s, cmd: &cmd, dt: dt)
        }
        keepGods()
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
    /// On an uneven connection more is kept in hand than `inputSlack` (`InputArrival`).
    func playRemoteInput(_ s: Soldier, dt: Float) {
        s.inputCredit += dt
        let waiting = s.pendingCommands.reduce(Float(0)) { $0 + $1.dt }
        let behind = waiting - s.inputCredit
        let slack = s.inputArrival.slack
        if behind > 0.25 {
            s.inputCredit = waiting - slack
        } else if behind > slack {
            s.inputCredit += dt * 0.15
        }
        var played = 0
        for c in s.pendingCommands where s.alive {
            guard c.dt <= s.inputCredit + 0.0005 else { break }
            var cmd = c.cmd
            s.seenAt = cmd.view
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
        takePing(s, &cmd)
        // Up here: a pilot's step ends early.
        if isHuman(s) { s.shoulderView = cmd.shoulderView }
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
            cmd.melee = false
        }
        // Mech Killstreak's opening: everyone stands still in their mech, looking about, while they pick.
        if killstreakOpening { cmd = UserCmd(view: cmd.view, yaw: cmd.yaw, pitch: cmd.pitch, ping: cmd.ping) }
        // One of the dead only walks (`ZombieBrain.swift`): no guns, no loot, nothing used.
        if s.zombie != nil {
            move(s, cmd: cmd, dt: dt)
            return
        }
        if mode == .royale {
            // Aboard the dropship (someone playing over the network, or a client predicting): Jump leaves it, and
            // only the host decides that.
            if s.kit.aboard {
                if cmd.jump && role != .client, let r = royale, r.phase == .dropship { leaveShip(s, r) }
                return
            }
            // In a mech: it is the mech that moves and shoots. A client turns and moves its own at once, as the host
            // will (`mechPredict`); the host shoots.
            if let m = mech(piloting: s) {
                if role == .client {
                    if s === player && predictsMech(m) { mechPredict(s, m, cmd: cmd, dt: dt) }
                    return
                }
                // Someone else's mind has it (`MindControl.swift`): they ride along, helpless.
                if m.captive == s.id {
                    captiveRide(s, m, cmd: cmd)
                    return
                }
                if s.kit.downed {
                    leaveMech(s, m, ejected: false)
                } else {
                    mechSimulate(s, m, cmd: cmd, dt: dt)
                    return
                }
            }
            // Something done in the inventory screen (on the host: a client hears of it in the snapshot).
            if let a = cmd.inv, role != .client { inventoryAction(a, by: s) }
            // On an enemy mech's hull by the grapple, or on foot by a mech: Use fights for it (`Commandeer.swift`).
            boardStep(s, &cmd)
            // Held in a SEEKER's vines (`MechSeeker.swift`): rooted where they stand, Jump to tear free.
            vineHold(s, &cmd, dt: dt)
            let before = royaleBefore(s, cmd: &cmd, dt: dt)
            if s.kit.downed {
                downedCommand(&cmd)
                s.useWasHeld = true
                move(s, cmd: cmd, dt: dt)
                royaleAfter(s, before: before)
                return
            }
            if let h = cmd.heal, h >= 0 && h < Consumable.allCases.count { startUsing(s, Consumable.allCases[h]) }
            let heldUse = cmd.use
            let reviving = reviveStep(s, cmd: &cmd, dt: dt)
            move(s, cmd: cmd, dt: dt)
            if !mechs.isEmpty {
                pushOutOfMechs(s)
                // Out of a mech's legs, but never through a hex's wall: the wall has the last word.
                if let hx = royale?.hexes { hexKeep(s, hx) }
                // Holding on to one they are fighting for, wherever it goes.
                keepHoldingOn(s)
            }
            if s.kit.using == nil && !reviving { weaponLogic(s, cmd: cmd, dt: dt) } else if s.knifeOut { s.melee = MeleeState() }
            let pressedUse = heldUse && !s.useWasHeld && !reviving
            s.useWasHeld = heldUse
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

    // Movement is in Movement.swift.

    // MARK: weapons

    func weaponLogic(_ s: Soldier, cmd given: UserCmd, dt: Float) {
        applyViewKick(s, dt: dt)
        // The drop key steps out of the anti-mech suit, on the host (`Suit.swift`).
        if s.kit.suit && given.drop && role != .client { leaveSuit(s) }
        var cmd = given
        // In the anti-mech suit, the katana in place of the knife; else what is in hand works as it does out of it, but
        // for the rocket pistol beside the sidearm (`Suit.swift`).
        if s.kit.suit {
            suitShieldTick(s, dt: dt)
            if suitHands(s, cmd: &cmd, dt: dt) { return }
        }
        // The charge in hand: the trigger plants it (`objective`), and there is no gun to reload or aim.
        if s.chargeInHand {
            cmd.reload = false
            cmd.scopeToggle = false
            s.scoped = false
        }
        // Nothing but the knife in hand: the trigger cuts with it, and held, keeps cutting (`Knife.swift`).
        if s.knifeInHand {
            if cmd.fire { cmd.melee = true }
            cmd.reload = false
            cmd.scopeToggle = false
            s.scoped = false
        }
        s.cooldown = Swift.max(0, s.cooldown - dt)
        s.drawT = Swift.max(0, s.drawT - dt)
        if !cmd.fire { s.shotIndex = 0 }
        let w = s.weapon
        // The sights come up to the eye, or go back down: never while reloading, drawing or with a grenade in hand.
        let raised = s.scoped && s.reloadT <= 0 && s.drawT <= 0 && s.grenadeInHand == 0 && s.throwT <= 0
        let upTime = s.aim.time
        s.adsT = raised ? Swift.min(1, s.adsT + dt / upTime) : Swift.max(0, s.adsT - dt / (upTime * 0.8))

        // Recoil and heat recover once the trigger is released.
        let recover = cmd.fire && s.cooldown < w.interval ? 0.0 : 1.0
        if recover > 0 || !w.automatic {
            s.recoil = s.recoil * exp(-dt * 7)
            s.heat = Swift.max(0, s.heat - dt * 0.09)
        }

        // The knife (`Knife.swift`): while it is out the hands are busy with it, and a reload waits.
        if meleeLogic(s, cmd: cmd, dt: dt) {
            s.throwAim = false
            s.triggerHeld = cmd.fire
            return
        }

        // A grenade taken in hand: the trigger held winds it up and shows where it would go (`throwPath`), and letting go
        // throws it there. The sights' input calls it off.
        var throwing = cmd
        if s.grenadeInHand == 0 || s.throwT > 0 {
            s.throwAim = false
        } else if cmd.fire && !s.triggerHeld {
            s.throwAim = true
            if s === player { onSound?(.grenadePin) }
        }
        if s.throwAim && cmd.scopeToggle { s.throwAim = false }
        if s.throwAim && !cmd.fire {
            s.throwAim = false
            switch GrenadeKind(rawValue: s.grenadeInHand) {
            case .frag?: throwing.grenade = true
            case .flash?: throwing.flash = true
            case .smoke?: throwing.smoke = true
            case .cluster?, .bomblet?, nil: break
            }
        }
        if updateThrow(s, cmd: throwing, dt: dt) {
            s.triggerHeld = cmd.fire
            return
        }

        // What is in hand: 0 the main gun, 1 the sidearm, 2 a frag, 3 a flashbang, 4 the knife, 5 the launcher, 6 a smoke,
        // 7 the charge.
        if let pick = cmd.selectSlot {
            // The guns' own slots: the launcher's is 2.
            let slot = pick == 5 ? 2 : pick
            if pick == 7 {
                // The charge, from the inventory: the guns put away until it is planted (`ChargeInHand.swift`).
                if s.hasBomb && (!s.holdingCharge || s.grenadeInHand != 0) {
                    s.holdingCharge = true
                    s.holdingKnife = false
                    s.grenadeInHand = 0
                    s.reloadT = 0
                    s.scoped = false
                    s.heat = 0
                    s.drawT = Game.chargeDrawTime
                }
            } else if pick == 4 {
                // The knife: the guns put away.
                if !s.holdingKnife || s.grenadeInHand != 0 || s.holdingCharge {
                    s.holdingKnife = true
                    s.holdingCharge = false
                    s.grenadeInHand = 0
                    s.reloadT = 0
                    s.scoped = false
                    s.heat = 0
                    s.drawT = Knife.drawTime
                }
            } else if pick == 2 || pick == 3 || pick == 6 {
                let kind: GrenadeKind = pick == 2 ? .frag : pick == 3 ? .flash : .smoke
                if kind.rawValue != s.grenadeInHand, s.carried(kind) > 0 {
                    s.grenadeInHand = kind.rawValue
                    s.holdingCharge = false
                    s.reloadT = 0
                    s.scoped = false
                    s.drawT = WeaponDef.frag.drawTime
                    s.heat = 0
                }
            } else if s.knifeOnly && (s.grenadeInHand != 0 || s.holdingCharge) {
                // No gun to go back to: the grenade (or the charge) goes away and the knife is in hand again.
                s.grenadeInHand = 0
                s.holdingCharge = false
                s.drawT = Knife.drawTime
            } else if slot != s.slot || s.grenadeInHand != 0 || s.holdingKnife || s.holdingCharge, s.has(slot: slot) {
                s.holdingKnife = false
                s.holdingCharge = false
                s.grenadeInHand = 0
                s.slot = slot
                s.reloadT = 0
                s.scoped = false
                s.drawT = s.weapon.drawTime
                s.heat = 0
            }
        }
        // One that has gone some other way (the last frag thrown with the grenade key) is not still in hand.
        if let held = GrenadeKind(rawValue: s.grenadeInHand), role != .client, s.carried(held) == 0 { s.grenadeInHand = 0 }
        if s.grenadeInHand != 0 || s.knifeInHand || s.chargeInHand {
            s.triggerHeld = cmd.fire
            return
        }

        // In the suit with the sidearm out, that key fires the rocket pistol beside it (`Suit.swift`).
        suitPairAim(s, cmd: &cmd)
        // Aim down the sights (or through the scope). Asked for while reloading, the sights come up when it's done.
        if cmd.scopeToggle { s.scoped.toggle() }
        // The underbarrel launcher and the light (`Attachments.swift`).
        attachmentLogic(s, cmd: cmd, dt: dt)
        // A launcher fires what it fires its own way (`Launchers.swift`).
        let held = s.weapon
        if held.kind.isLauncher {
            launcherLogic(s, held, cmd: cmd, dt: dt)
            return
        }

        // The .50 and the pump load a round at a time, and a pull of the trigger can stop it (`Shotguns.swift`).
        if s.reloadT > 0 && held.kind.loadsSingly {
            singleLoadStep(s, cmd: cmd, dt: dt)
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
        // The .50's is as long as the rounds it will load.
        s.reloadT = s.weapon.kind.loadsSingly ? s.singleLoadTime(rounds: s.singleLoadCount) : s.reloadTime
        // The scope comes off the eye to work the bolt and load; open sights come back up after the reload.
        if s.weapon.hasScope { s.scoped = false }
        onSound?(.reload(own: s === player))
        onNetEvent?(.reload(soldier: UInt8(s.id)))
    }

    /// How far bullets follow the view's recoil: past it from the hip, onto it down the sights.
    static func recoilFollow(adsT: Float) -> Float { lerp(1.6, 1.0, saturate(adsT)) }

    /// How much harder a shot kicks down the sights than the gun's pattern alone: into the view itself, for good.
    static let aimedKick: Float = 5

    /// A shot fired down the sights turns the view: up by `up`, right by `side` (radians), where it stays. The player's
    /// view is the soldier's own (the next command carries it on); a bot's aim takes it too, less what it pulls back down.
    /// A player on another Mac kicks their own view, there.
    func kickView(_ s: Soldier, up: Float, side: Float) {
        // (Replaying predicted commands, the kick was had already: it is still coming in.)
        guard !s.remoteControlled, !replayingPrediction else { return }
        var held: Float = 0
        if let b = s.brain {
            // A bot pulls most of it back down as it fires, as a player's hand does on the mouse, the better ones more
            // (easy 70%, normal 80%, hard 92%): what is left over is what throws its aim off.
            held = simd_clamp(0.55 + 0.25 * b.aim.recoilControl, 0, 0.95)
        }
        s.viewKick += float2(side, up) * (1 - held)
    }

    /// How long a kick takes to come into the view: most of it in this long, all of it in about twice.
    static let kickTime: Float = 0.04

    /// Each step: some of what is left of the kicks comes into the view (and a bot's aim), so the sights climb rather
    /// than jump from one place to the next.
    func applyViewKick(_ s: Soldier, dt: Float) {
        guard s.viewKick != .zero, !replayingPrediction else { return }
        var d = s.viewKick * (1 - exp(-dt / Game.kickTime))
        if length(s.viewKick - d) < 1e-5 { d = s.viewKick }
        s.viewKick -= d
        s.pitch = Swift.min(1.5, s.pitch + d.y)
        s.yaw = wrapAngle(s.yaw - d.x)
        if let b = s.brain {
            b.aimPitch = Swift.min(1.4, b.aimPitch + d.y)
            b.aimYaw = wrapAngle(b.aimYaw - d.x)
        }
    }

    /// Test only (`NetLagTest`): every shot goes exactly where its shooter looks, no scatter and no recoil, so that a miss
    /// is the network's doing.
    static var perfectAim = false

    func currentSpread(_ s: Soldier) -> Float {
        if Game.perfectAim { return 0 }
        let w = s.weapon
        // Aimed, the sights tighten the scatter as they come up: the scope all at once, once it's at the eye.
        let a = w.hasScope ? (s.scoped && s.adsT >= 1 ? 1 : 0) : s.adsT
        let aim = s.aim
        var spread = w.spreadBase * lerp(1, aim.spread, a)
        if w.hasScope && a >= 1 { spread = 0.0004 }
        let speed = length(float2(s.vel.x, s.vel.z))
        let t = saturate((speed - 1.2) / 4.2)
        spread += w.spreadMove * t * t * lerp(1, aim.moveSpread, a)
        if !s.onGround { spread += w.spreadMove * 1.4 + (w.kind == .smg ? 0.008 : 0.03) }
        spread += s.heat * lerp(1, aim.heat, a)
        if s.crouch > 0.5 { spread *= aim.crouch }
        // A laser on the gun puts its dot where the shots go: from the hip they bunch tighter round it (`Attachments.swift`).
        if mods(of: s, firing: w).hasLaser(on: w) { spread *= lerp(Attachments.laserHipSpread, 1, a) }
        if s.suitPair { spread *= Suit.pairSpread }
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
        // From the hip, bullets land where the view recoil points plus a bit more (they "climb" past the crosshair).
        // Down the sights they go where the sights point.
        let aimed = s.adsT
        let follow = Game.perfectAim ? 0 : Game.recoilFollow(adsT: aimed)
        let aimYaw = s.yaw + s.recoil.x * follow + yawOff
        let aimPitch = s.pitch + s.recoil.y * follow + pitchOff
        let dir = viewForward(yaw: aimYaw, pitch: aimPitch)
        let origin = s.eye

        let n = s.shotIndex
        if aimed >= 0.5 {
            // Down the sights: the gun's own pattern, the same every time, give or take a little, kicks the view itself up
            // (and a little aside), and the sights go with it, so they are always where the next shot goes. Nothing
            // brings it back down but the hand on the mouse: held on, a spray climbs and climbs (an AK's magazine about
            // 40 degrees, the M4's 25, an SMG's hardly at all). Controlling it is the whole of firing aimed.
            let aim = s.aim
            // Crouched, a gun that bucks standing settles (`Aim.crouchKick`).
            let steady = s.crouch > 0.5 ? aim.crouchKick : 1
            let k = w.kick * aim.kick * Game.aimedKick * steady
            let step = aim.pattern.step(n)
            let j = aim.jitter * steady
            kickView(s, up: step.y * k * randf(0.93 - j, 1.07 + j), side: (step.x + randf(-0.06 - j, 0.06 + j)) * k * 0.6 * aim.side)
        } else {
            // From the hip: a straight climb, then a loose side-to-side wander that's different every time. A recoil
            // kit on the gun takes some of it out.
            let k = Float(n)
            let kick = w.kick * GunMods.hipKick[mods(of: s, firing: w).stock] * (s.crouch > 0.5 ? s.aim.crouchKick : 1)
            s.recoil.y += kick * (k < 8 ? 1.0 : 0.25)
            s.recoil.x += kick * 0.6 * (k < 4 ? randf(-0.3, 0.3) : sin(k * 0.55) * 1.3 + randf(-0.35, 0.35)) * s.aim.side
            s.recoil.y = Swift.min(s.recoil.y, 0.14)
        }
        s.shotIndex += 1
        s.heat = Swift.min(s.heat + w.heatPerShot, w.heatMax)
        if w.kind == .marksman || w.kind == .fifty { s.scoped = false }
        s.anim.fireKick = 1
        s.anim.muzzleFlash = 0.05

        onSound?(.shot(w.kind, s.pos, own: s === player))
        noiseEvents.append((s.pos, s.team, 0))
        // The bullet goes from the eye, as the sights see it; its tracer from the muzzle.
        let muzzle = s.suitPair ? suitMuzzle(s, right: false) : s === player && !playerAutopilot
            ? origin + viewForward(yaw: s.yaw, pitch: s.pitch) * 0.6 + float3(0, -0.08, 0)
            : s.eye + float3(0, -0.2, 0) + viewForward(yaw: s.yaw, pitch: s.pitch) * 0.8
        if role == .client {
            // A client draws its own at once; the host decides what it hits.
            if s === player {
                for k in 0..<w.pellets {
                    spawnBullet(s, w, origin: origin, dir: w.pelletDirection(dir, index: k, jitter: randf), muzzle: muzzle, visual: true, pellet: k)
                }
            }
            return
        }
        if let t = s.brain?.target {
            statsTargetDist += length(t.pos - s.pos)
            statsTargetShots += 1
        }
        onNetEvent?(.shot(soldier: UInt8(s.id), weapon: UInt8(w.kind.rawValue), muzzle: muzzle, end: muzzle + dir * 100))
        // It travels (`Bullets.swift`).
        // A shotgun's pellets each go on their own way, round the shot's (`Shotguns.swift`).
        for k in 0..<w.pellets {
            spawnBullet(s, w, origin: origin, dir: w.pelletDirection(dir, index: k, jitter: randf), muzzle: muzzle, visual: false,
                        seenAt: s.remoteControlled ? s.seenAt : 0, pellet: k)
        }
        if w.kind == .pumpShotgun { onSound?(.pump(s.pos, own: s === player)) }
    }

    /// zone: 0 head, 1 body and arms, 2 legs. Normally the pieces of the soldier as last drawn (`SoldierAnim.hitShapes`),
    /// put where they stand now, so that arms and legs count wherever the animation has them. With no pose to go on
    /// (nothing drawing, as in the tests) a simpler figure: a ball round the skull from the chin to the crown, and a
    /// capsule from the hips up to the base of the neck with a bar across the shoulders, so that the body stops short of
    /// the head and a shot at the face is a headshot from any side.
    func hitTest(_ t: Soldier, origin: float3, dir: float3, maxT: Float, pad: Float = 0) -> (Float, Int)? {
        let h = t.height
        let p = t.pos
        // Nowhere near them
        let middle = p + float3(0, h * 0.5, 0)
        guard length(origin + dir * Swift.max(dot(middle - origin, dir), 0) - middle) < 1.6 + pad else { return nil }
        var result: (Float, Int)?
        func nearer(_ d: Float?, _ zone: Int) {
            if let d = d, d < (result?.0 ?? maxT) { result = (d, zone) }
        }
        if time - t.anim.posedAt < 0.25 && !t.anim.hitShapes.isEmpty {
            let root = float4x4(translation: p) * float4x4(rotationY: t.yaw + .pi / 2)
            for s in t.anim.hitShapes {
                nearer(rayCapsule(origin: origin, dir: dir, a: root.transformPoint(s.a), b: root.transformPoint(s.b), r: s.radius + pad), s.zone)
            }
            return result
        }
        let across = normalize(cross(viewForward(yaw: t.yaw, pitch: 0), float3(0, 1, 0))) * 0.17
        let shoulders = p + float3(0, h - 0.36, 0)
        nearer(raySphere(origin: origin, dir: dir, center: t.headCenter, r: 0.145 + pad), 0)
        nearer(rayCapsule(origin: origin, dir: dir, a: p + float3(0, h * 0.52, 0), b: p + float3(0, h - 0.52, 0), r: 0.25 + pad), 1)
        nearer(rayCapsule(origin: origin, dir: dir, a: shoulders - across, b: shoulders + across, r: 0.075 + pad), 1)
        nearer(rayCapsule(origin: origin, dir: dir, a: p + float3(0, 0.12, 0), b: p + float3(0, h * 0.5, 0), r: 0.2 + pad), 2)
        return result
    }

    /// `barrel` is the barrel work on the gun the bullet came from, when it may not be the one in hand now.
    func applyDamage(_ v: Soldier, from s: Soldier, weapon w: WeaponDef, zone: Int, distance: Float, dir: float3, barrel: Int? = nil, keeps: Float = 1) {
        // A royale has its own numbers: fights there are against health and a shield, and last longer.
        let royaleStats = mode == .royale ? w.royale : nil
        var dmg = (royaleStats?.damage ?? w.damage) * GunMods.damageScales[barrel ?? mods(of: s, firing: w).barrel] * Game.rangeScale(w, distance: distance)
            * classDamage(s, firing: w) * keeps
        switch zone {
        case 0: dmg *= royaleStats?.head ?? w.headMultiplier
        case 2: dmg *= 0.75
        default: break
        }
        // The .50: nobody on foot lives through a hit; the suit and the dead have their own numbers (`FiftyCal.swift`).
        var fiftyKills = false
        if w.kind == .fifty {
            let hit = fiftyHit(on: v, zone: zone, damage: dmg)
            dmg = hit.damage
            fiftyKills = hit.kills
        }
        // In a cleric's bubble, from outside it: the bubble takes it, and only what it couldn't hold gets through
        // (`MechCleric.swift`).
        let reaches = bubbleTakes(dmg, squad: v.squad, at: v.chest, from: s, or: s.pos)
        if reaches < dmg {
            dmg = reaches
            fiftyKills = false
            if dmg <= 0 { return }
        }
        if mode == .royale && v.kit.downed {
            v.lastHitFrom = s.pos
            v.hurtFlash = 1
            onNetEvent?(.hurt(victim: UInt8(v.id), from: s.pos))
            onNetEvent?(.hitConfirm(shooter: UInt8(s.id), headshot: zone == 0))
            if s === player {
                hitMarker = 0.22
                hitMarkerHead = zone == 0
                onSound?(.hitConfirm(headshot: zone == 0))
            }
            hurtDowned(v, dmg, by: s, weapon: w.name, headshot: zone == 0)
            return
        }
        // What a shield soaks up counts as damage done, as the royale's end screen and badges reckon it.
        var soaked: Float = 0
        // The anti-mech suit's shield first (`Suit.swift`).
        do {
            let before = dmg
            dmg = suitAbsorb(v, dmg)
            soaked = before - dmg
        }
        if mode == .royale {
            let before = dmg
            dmg = royaleAbsorb(v, dmg)
            soaked += before - dmg
        } else if v.armor > 0 {
            let reduced = dmg * w.armorPen
            v.armor = Swift.max(0, v.armor - (dmg - reduced) * 0.5)
            dmg = reduced
        }
        if zone == 0 && w.headshotKills && mode != .royale { dmg = Swift.max(dmg, v.health) }
        if fiftyKills { dmg = Swift.max(dmg, v.health) }
        if isEnemy(v, s) { s.credit(damage: soaked + Swift.min(dmg, Swift.max(v.health, 0)), headshot: zone == 0) }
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
            // A .50 hit kills outright: no knock first, even with squadmates up.
            if fiftyKills { kill(v, by: s, weapon: w.name, headshot: zone == 0) } else { fall(v, by: s, weapon: w.name, headshot: zone == 0) }
        }
    }

    /// `reward` is what the kill pays, for a weapon that isn't the one in the killer's hands.
    func kill(_ v: Soldier, by s: Soldier?, weapon: String, headshot: Bool, reward: Int? = nil) {
        if v.god && v.alive {
            v.health = 100
            return
        }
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
        v.melee = MeleeState()
        // The one shot in the head hears it.
        if v === player && headshot { onSound?(.headshotDeath) }
        v.scoped = false
        v.reloadT = 0
        statsKills += 1
        // In a territory match everyone carries their class's kit: none of it is left lying about to pick up.
        if mode == .charge { dropOnDeath(v) }
        onNetEvent?(.kill(killer: s.map { Int8(truncatingIfNeeded: $0.id) } ?? -1, victim: UInt8(v.id), weapon: weapon, headshot: headshot))
        // One of the map's own people: no reward, record or feed, only what they leave on the ground.
        if v.npc {
            if Mech.debug { print("local \(v.id) killed by \(s?.id ?? -1) with \(weapon)") }
            if s === player { onSound?(.kill) }
            // Bringing one down pays, whoever does it. One of the dead pays by its kind (`Zombies.swift`).
            if v.zombie != nil {
                zombieDown(v, by: s)
            } else if let s, !s.npc, mode == .royale, downpourMode {
                // Downpour: the other side's hired guns pay; its own, nothing.
                if isEnemy(s, v) {
                    pay(s, Downpour.gruntPay, .kill)
                    downpourResupply(s)
                }
            } else if let s, !s.npc, mode == .royale {
                pay(s, Game.npcPay * (mechRoyale ? HexRules.wreckScale : 1), .local)
            }
            if mode == .royale { royaleDeath(v, by: s) }
            return
        }
        if let s = s, s !== v {
            s.kills += 1
            if isEnemy(s, v) { s.creditKill() }
            if isEnemy(s, v) && mode == .territory {
                earn(s, Game.killPoints)
                resupply(s)
            }
            // Downpour's kills hand out rounds too (`DownpourShop.swift`).
            if isEnemy(s, v) && downpourMode { downpourResupply(s) }
            if isEnemy(s, v) {
                award(s, .kill)
                if headshot { award(s, .headshot) }
            }
            // (In Mech Killstreak the wreck is the kill, and paid as one: `wreckMech`.)
            if isEnemy(s, v) && royale?.killstreak == nil {
                // (Downpour pays a pilot down `Downpour.pilotPay`; a hired gun, above.)
                let royal = downpourMode ? Downpour.pilotPay : royalePay(Royale.killPay)
                pay(s, mode == .royale ? royal : mode == .territory ? Game.territoryKillPay : reward ?? s.weapon.killReward, .kill)
            }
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
        v.holdingCharge = false
        if v.hasBomb {
            v.hasBomb = false
            bombDropped = true
            bombPos = float3(v.pos.x, world.groundHeight(at: v.pos + float3(0, 0.5, 0)), v.pos.z)
            bombDroppedBy = v.id
            bombDroppedAt = time
        }
        if defuser === v { defuser = nil }
        if mode == .royale { royaleDeath(v, by: s) }
    }

    // MARK: objective

    /// The attackers go where the charge is. Left on the ground for a moment, it calls the whole team, and if it lies
    /// by the other site that one becomes the target; so does the site a person carries it into.
    private func followCharge() {
        if bombDropped {
            guard time - bombDroppedAt > 2 else { return }
            chargeCalled = true
            func far(_ b: AABB) -> Float { length(float2(b.center.x - bombPos.x, b.center.z - bombPos.z)) }
            let now = attackSiteIndex == 0 ? far(map.siteA) : far(map.siteB), other = attackSiteIndex == 0 ? far(map.siteB) : far(map.siteA)
            if other < now * 0.6 { attackSiteIndex = 1 - attackSiteIndex }
        } else if let c = soldiers.first(where: { $0.alive && $0.hasBomb }), c.brain == nil || (c.isPlayer && !playerAutopilot),
                  let site = map.isInSite(c.pos), site != attackSiteIndex {
            attackSiteIndex = site
            chargeCalled = true
        }
    }

    private func objective(_ s: Soldier, cmd: UserCmd, dt: Float) {
        // Pick up a dropped charge
        // (Not by whoever has just put it down: `dropCharge`.)
        if s.team == .attackers && bombDropped && !bombPlanted && length(s.pos - bombPos) < 1.4
            && !(bombDroppedBy == s.id && time - bombDroppedAt < Game.chargeDropGrace) {
            bombDropped = false
            s.hasBomb = true
            if s === player { onSound?(.pickup) }
            onNetEvent?(.pickup(soldier: UInt8(s.id)))
        }

        let speed = length(float2(s.vel.x, s.vel.z))
        // Plant: the charge taken in hand from the inventory, then the trigger (or Use) held, standing still in a site.
        if s.team == .attackers && s.hasBomb && phase == .live, let site = map.isInSite(s.pos) {
            if s.chargeInHand && (cmd.fire || cmd.use) && s.drawT <= 0 && s.onGround && speed < 1.0 {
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
        // The gun comes back out.
        if s.holdingCharge {
            s.holdingCharge = false
            s.drawT = s.knifeInHand ? Knife.drawTime : s.weapon.drawTime
        }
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
                let damage = suitAbsorb(s, 220 * (1 - d / 22))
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
