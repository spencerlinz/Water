import Foundation
import QuartzCore

/// Water's always-on server (`--dedicated-server`): a game hosted with nobody at the keyboard, for friends to join
/// whenever they like, from the same network or anywhere else. It runs no window and makes no sound, and it never saves
/// anything of the player's (settings, career or soldiers): it only reads the game's own files.
///
/// - The game master picks every match (`GameMaster`), one after another, as it does for someone playing on their own:
///   whoever is connected goes from one into the next together, behind the same loading screen.
/// - Anyone can join at any time. In the middle of a match they take a bot's place (`NetHost.assignLateJoiner`);
///   between matches they see the next one being got ready and go into it with everyone else.
/// - Its own soldier plays as a bot (`Game.playerAutopilot`), under a bot's name. The lobby lists the server as the host.
/// - With nobody connected the match stands still and costs next to nothing. Someone back within `staleAfter` carries on
///   in it; after that it is over, and the next match is got ready for whoever comes.
/// - Once everyone playing is out of a royale, the next match comes after `outWait`, as for someone playing alone.
///
/// `run()` is the real thing, kept going by a login agent (`Tools/water-server`). The rest steps on a clock it is given,
/// for `DedicatedServerTest`.
final class DedicatedServer {
    struct Config {
        var port: UInt16 = NetConfig.defaultPort
        /// On Bonjour, so it shows in games-on-your-network lists.
        var advertise = true
        /// Asks the router to let people in from the internet (`PortMapper`). Never in tests.
        var mapPort = true
        var name = NetConfig.serverName
        /// The least time the loading screen is up between matches, as `GameView.loadingShortest`.
        var loadingShortest: Float = 1.5
        /// How long after everyone playing is out of a royale the next match comes, as `GameView.gameMasterOutWait`.
        var outWait: Float = 10
        /// How long a match waits with nobody connected before it is given up.
        var staleAfter: Float = 180
        /// Matches to play in this order instead of the game master's, for tests.
        var script: [GameMaster.Plan]?
    }

    enum Phase: Equatable {
        /// Getting a match ready: its map built (off the main thread) and the loading screen up for anyone connected.
        case loading
        case playing
    }

    let config: Config
    let game: Game
    let host: NetHost
    private(set) var phase = Phase.loading
    /// The match being played or got ready.
    private(set) var plan: GameMaster.Plan
    private var master = GameMaster()
    private var script: [GameMaster.Plan]
    /// The map being built for the next match, handed over from the thread building it.
    private let buildLock = NSLock()
    private var built: GameMap?
    private var building: MapID?
    private var loadingAge: Float = 0
    private var outTime: Float = 0
    private var emptyTime: Float = 0
    private var lastWeather: Weather?
    /// Who was connected at the last step, for the log.
    private var lastNames: [String] = []
    /// What happens, a line at a time (the log in the real thing).
    var log: (String) -> Void = { _ in }
    private(set) var matchesStarted = 0

    init(config: Config) {
        self.config = config
        var picker = GameMaster(), queue = config.script ?? []
        let first = queue.isEmpty ? picker.next(playerTeam: .attackers) : queue.removeFirst()
        master = picker
        script = queue
        plan = first
        game = Game(map: GameMap(id: first.map))
        game.playerAutopilot = true
        host = NetHost(game: game, hostName: config.name, hostCharacter: DedicatedServer.character)
        host.gameMaster = true
        host.loadingNext = (first.title, first.detail(playerTeam: .attackers))
        idle()
    }

    /// The server's own soldier: a bot, on the attackers' side.
    static let character = "rook"

    func start() {
        host.start(port: config.port, advertise: config.advertise, exclusive: true)
    }

    /// The people connected (said hello): everyone in the lobby but the server itself.
    var people: [LobbyPacket.Player] { Array(host.lobbyPlayers.dropFirst()) }

    /// One step of `dt` seconds.
    func step(dt: Float) {
        host.pump()
        noteArrivals()
        let anyone = !people.isEmpty
        switch phase {
        case .loading:
            // The loading screen is up a moment for whoever arrives, whether or not the map is ready, so they see
            // what is coming (and their game has the map in time).
            loadingAge = anyone ? loadingAge + dt : 0
            if adoptBuiltMap(), anyone, loadingAge >= config.loadingShortest { begin() }
        case .playing:
            if anyone {
                emptyTime = 0
                game.update(dt: dt, playerCmd: nil)
                watchEnd(dt: dt)
            } else {
                // Nobody here: the match stands still until someone is back, or until it has waited long enough.
                emptyTime += dt
                if emptyTime >= config.staleAfter {
                    log("nobody came back: \(plan.title) given up")
                    next(result: "")
                }
            }
        }
        host.flush(dt: dt)
    }

    // MARK: matches

    /// Ends the match being played and gets the next one ready.
    private func next(result: String) {
        record()
        plan = nextPlan()
        host.loadingNext = (plan.title, plan.detail(playerTeam: .attackers))
        host.endMatch(result: result)
        phase = .loading
        loadingAge = 0
        outTime = 0
        emptyTime = 0
        idle()
        if plan.map != game.map.id { buildMap(plan.map) }
        log("next: \(plan.title)")
    }

    private func nextPlan() -> GameMaster.Plan {
        if !script.isEmpty { return script.removeFirst() }
        if config.script != nil { return plan }
        return master.next(playerTeam: .attackers)
    }

    /// Starts the match got ready, for everyone connected.
    private func begin() {
        var s = MatchSettings()
        s.map = plan.map
        s.randomMap = false
        s.pointsToWin = plan.pointsToWin
        s.bots = plan.bots
        s.royaleBots = plan.royaleBots
        s.royaleSquadSize = plan.squadSize
        s.underdogBonus = false
        // People take bots' places rather than making their side bigger, as when someone hosts the game master.
        if !plan.kind.isRoyale {
            let people = LobbyPacket.people(host.lobbyPlayers)
            let mine = CharacterRoster.character(id: DedicatedServer.character)?.team ?? .attackers
            for t in [Team.attackers, .defenders] {
                let side = plan.bots[t.rawValue].count + (t == mine ? 1 : 0)
                s.bots[t.rawValue] = Array(plan.bots[t.rawValue].prefix(Swift.max(side - people[t.rawValue], 0)))
            }
        }
        game.settings = s
        rollWeather()
        game.royaleHexes = game.map.id == .austin
        host.gameMaster = true
        host.beginMatch(skill: plan.royaleSkill)
        // Its soldier is one of the bots, and goes by a bot's name.
        if let me = game.player {
            let taken = Set(game.soldiers.map(\.name))
            let names = me.team == .attackers ? BotNames.attackers : BotNames.defenders
            me.name = names.first { !taken.contains($0) } ?? "Bot"
        }
        if script.isEmpty && config.script == nil { master.begin(plan) }
        phase = .playing
        outTime = 0
        emptyTime = 0
        matchesStarted += 1
        log("started: \(plan.title), with \(people.map(\.name).joined(separator: ", "))")
    }

    /// Whether the match is over: played to its end, or, in a royale, with everyone connected out of it for a while.
    private func watchEnd(dt: Float) {
        if game.resultsTime >= Game.resultsHoldTime {
            var result = ""
            if game.matchOver && game.royale == nil {
                let winner: Team = game.scores[0] > game.scores[1] ? .attackers : .defenders
                result = "\(winner.name) WON \(game.scores[0]) - \(game.scores[1])"
            }
            log("over: \(plan.title)\(result.isEmpty ? "" : ", " + result)")
            next(result: result)
            return
        }
        let humans = game.soldiers.filter(\.remoteControlled)
        if game.royale != nil, !game.matchOver, !humans.isEmpty, humans.allSatisfy({ $0.kit.placement > 0 }) {
            outTime += dt
            if outTime >= config.outWait {
                log("everyone is out of \(plan.title)")
                next(result: "")
            }
        } else {
            outTime = 0
        }
    }

    /// How the match went for the people in it (the first of them), for the game master's next: harder after a win.
    private func record() {
        guard phase == .playing, script.isEmpty, config.script == nil else { return }
        guard let p = game.soldiers.first(where: \.remoteControlled) ?? game.player else { return }
        if plan.kind.isRoyale, let r = game.royale {
            let place: Int = p.kit.placement > 0 ? p.kit.placement : r.winnerSquad == p.squad ? 1 : Swift.max(r.squadsLeft, 1)
            master.record(plan, won: place == 1, place: Float(place - 1) / Float(Swift.max(r.squadCount - 1, 1)))
        } else if game.matchOver {
            master.record(plan, won: game.scores[p.team.rawValue] > game.scores[p.team.other.rawValue])
        }
    }

    /// The scene between matches: the server's soldier on its own, nothing moving.
    private func idle() {
        game.settings.bots = [[], []]
        game.setupTeams(player: CharacterRoster.character(id: DedicatedServer.character) ?? CharacterRoster.fallback, name: config.name)
        game.startMatch()
        game.phase = .freeze
        game.phaseTime = 9999
    }

    private func rollWeather() {
        var weather: Weather?
        if let forced = Weather.forced {
            weather = forced
        } else {
            var rng = WeatherRandom(state: UInt64(truncatingIfNeeded: Int64(Date().timeIntervalSince1970 * 1000)))
            weather = Weather.roll(avoiding: lastWeather, using: &rng)
        }
        if Weather.applies(to: game.map.id) { lastWeather = weather }
        game.map.setWeather(weather)
    }

    // MARK: maps

    private func buildMap(_ id: MapID) {
        buildLock.lock()
        building = id
        built = nil
        buildLock.unlock()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let map = GameMap(id: id)
            guard let self else { return }
            self.buildLock.lock()
            if self.building == id { self.built = map }
            self.buildLock.unlock()
        }
    }

    /// Puts the map built for the next match in place once it is ready. True once the next match's map is the game's.
    private func adoptBuiltMap() -> Bool {
        if game.map.id == plan.map { return true }
        buildLock.lock()
        let map = built?.id == plan.map ? built : nil
        if map != nil {
            built = nil
            building = nil
        }
        buildLock.unlock()
        guard let map else { return false }
        game.load(map: map)
        idle()
        return true
    }

    // MARK: the log

    private func noteArrivals() {
        let names = people.map(\.name)
        guard names != lastNames else { return }
        for n in names where !lastNames.contains(n) { log("\(n) joined") }
        for n in lastNames where !names.contains(n) { log("\(n) left") }
        lastNames = names
    }
}

// MARK: the real thing

extension DedicatedServer {
    /// Where the copy of the game this runs from comes from: the one in Applications. When that is replaced by a new
    /// build, this one stops (once nobody is playing) and the login agent starts the new one.
    static let installedApp = URL(fileURLWithPath: "/Applications/Water.app")

    /// The build number in an app's Info.plist, if it has one.
    static func build(of app: URL) -> UInt32? {
        let plist = app.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: plist),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let text = info["CFBundleVersion"] as? String else { return nil }
        return UInt32(text)
    }

    /// Whether to stop for a new build: the installed one is another (and readable), and nobody is playing.
    static func shouldRestart(installed: UInt32?, running: UInt32, anyoneConnected: Bool) -> Bool {
        guard let installed, installed != 0, running != 0 else { return false }
        return installed != running && !anyoneConnected
    }

    /// Hosts until stopped. Never returns.
    static func run() -> Never {
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyy-MM-dd HH:mm:ss"
        func say(_ line: String) { print("\(stamp.string(from: Date()))  \(line)") }
        say("Water server, build \(BuildInfo.number), starting")
        let server = DedicatedServer(config: Config())
        server.log = say
        server.start()
        say("first match: \(server.plan.title)")

        // Timers aren't put off to save power, and while anyone is playing the Mac doesn't go to sleep on them.
        let steady = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: "Water server")
        var awake: NSObjectProtocol?
        let mapper = PortMapper()
        var mapped = false
        var opened: Double?
        let began = CACurrentMediaTime()
        var last = began
        var lastVersionCheck = began
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { _ in
            let now = CACurrentMediaTime()
            let dt = Float(Swift.min(now - last, 0.05))
            last = now
            server.step(dt: dt)

            let port = server.host.server.boundPort
            if opened == nil, port != 0 {
                opened = now
                let here = localIPv4Addresses().map { "\($0):\(port)" }.joined(separator: ", ")
                say("open on port \(port): on this Mac's networks \(here.isEmpty ? "(none)" : here)")
                if server.config.mapPort {
                    mapper.onChange = {
                        if let ext = mapper.external {
                            say("the router lets people in from the internet at \(ext.address)\(ext.port == NetConfig.defaultPort ? "" : ":\(ext.port)")")
                        } else if mapper.failed {
                            say("the router didn't open the way in from the internet: forward UDP port \(port) to this Mac by hand, or join over Tailscale")
                        }
                    }
                    mapper.start(port: port)
                    mapped = true
                }
            }
            if opened == nil, now - began > 3, let why = server.host.server.openFailure {
                // Most likely the game on this Mac is hosting on the same port: the login agent tries again shortly.
                say("couldn't open port \(server.config.port): \(why)")
                exit(1)
            }

            let anyone = !server.people.isEmpty
            if anyone, awake == nil {
                awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Water server: people playing")
            } else if !anyone, let a = awake {
                ProcessInfo.processInfo.endActivity(a)
                awake = nil
            }
            if now - lastVersionCheck > 30 {
                lastVersionCheck = now
                let installed = build(of: installedApp)
                if shouldRestart(installed: installed, running: BuildInfo.number, anyoneConnected: anyone) {
                    say("Applications has build \(installed ?? 0): stopping for it")
                    if mapped { mapper.stop() }
                    server.host.stop()
                    ProcessInfo.processInfo.endActivity(steady)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { exit(0) }
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        RunLoop.main.run()
        exit(0)
    }
}
