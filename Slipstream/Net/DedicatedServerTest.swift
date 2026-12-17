import Foundation
import QuartzCore

/// `--server-test`: the always-on server (`DedicatedServer`), on port 0, off Bonjour and with the router left alone.
/// The port is its alone, and a game hosted on the same Mac goes on another. Nobody there: nothing starts. Someone joins:
/// the game master's match starts for them, its own soldier a bot under a bot's name, the person in a bot's place.
/// Someone joining part way goes straight in. A match over: everyone goes into the next together. Everyone out of a
/// royale: the next comes. Everyone gone: the match stands still, and after a while is given up; whoever comes next
/// gets a new one. It knows when Applications has another build.
enum DedicatedServerTest {
    static func run() -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { failures += 1 }
        }
        func wait(_ seconds: Double, _ body: () -> Bool) -> Bool {
            let end = Date().addingTimeInterval(seconds)
            while Date() < end {
                if body() { return true }
                Thread.sleep(forTimeInterval: 0.002)
            }
            return false
        }

        // The port.
        let only = NetServer()
        only.start(port: 0, advertise: nil, exclusive: true)
        _ = wait(3) { only.boundPort != 0 }
        let taken = only.boundPort
        let shared = NetServer()
        shared.start(port: taken, advertise: nil)
        _ = wait(3) { shared.boundPort != 0 }
        check("a game hosted on the same Mac finds the server's port taken and goes on another",
              shared.boundPort != 0 && shared.boundPort != taken, "server on \(taken), game on \(shared.boundPort)")
        let second = NetServer()
        second.start(port: taken, advertise: nil, exclusive: true)
        _ = wait(3) { second.openFailure != nil || second.boundPort != 0 }
        check("a second server can't have the port", second.boundPort == 0 && second.openFailure != nil, second.openFailure ?? "bound \(second.boundPort)")
        only.stop()
        shared.stop()
        second.stop()

        let plans = [
            GameMaster.Plan(map: .saltline, pointsToWin: 3, bots: [[.normal, .normal], [.normal, .normal, .normal]], royaleBots: 0, squadSize: 3, royaleSkill: 0.6),
            GameMaster.Plan(map: .austinCompact, pointsToWin: 4, bots: [[], []], royaleBots: 11, squadSize: 1, royaleSkill: 0.5),
            GameMaster.Plan(map: .foundry, pointsToWin: 3, bots: [[.normal], [.normal]], royaleBots: 0, squadSize: 3, royaleSkill: 0.6),
        ]
        var config = DedicatedServer.Config()
        config.port = 0
        config.advertise = false
        config.mapPort = false
        config.loadingShortest = 0.5
        config.outWait = 1.5
        config.staleAfter = 3
        config.script = plans
        let t0 = CACurrentMediaTime()
        let server = DedicatedServer(config: config)
        print(String(format: "server up on %@ in %.1f s", server.game.map.id.title, CACurrentMediaTime() - t0))
        server.log = { print("server: \($0)") }
        server.start()
        check("the server opens a port", wait(3) { server.host.server.boundPort != 0 }, "port \(server.host.server.boundPort)")
        let hostGame = server.game

        /// A friend's game builds a new map off the main thread here, so it goes on talking to the server meanwhile.
        final class Friend {
            let net: NetGameClient
            let game: Game
            let lock = NSLock()
            var built: GameMap?
            /// The map it is building or has, so it builds each once however often the server names it.
            var wanted: MapID?
            init(net: NetGameClient, game: Game) {
                self.net = net
                self.game = game
            }
            func adopt() {
                lock.lock()
                let map = built
                built = nil
                lock.unlock()
                if let map { game.load(map: map) }
            }
        }
        var friends: [Friend] = []
        var sawLoading = false
        func join(_ name: String, _ look: String) -> Friend {
            let game = Game(map: GameMap(id: server.game.map.id))
            let socket = NetClient(host: "127.0.0.1", port: server.host.server.boundPort)!
            let c = NetGameClient(client: socket, game: game, name: name, characterId: look)
            let f = Friend(net: c, game: game)
            c.onMapChange = { [weak f] id in
                guard let f, f.wanted != id else { return }
                f.wanted = id
                DispatchQueue.global(qos: .userInitiated).async { [weak f] in
                    let map = GameMap(id: id)
                    f?.lock.lock()
                    f?.built = map
                    f?.lock.unlock()
                }
            }
            c.start()
            friends.append(f)
            return f
        }
        func leave(_ f: Friend) {
            f.net.stop()
            friends.removeAll { $0 === f }
        }
        let dt: Float = 1 / 60
        func step() {
            server.step(dt: dt)
            for f in friends {
                f.adopt()
                f.net.tick(dt: dt, cmd: nil)
                if f.net.lobby.loading && !f.net.lobby.started { sawLoading = true }
            }
        }
        func play(_ seconds: Float) {
            for _ in 0..<Int(seconds / dt) {
                step()
                Thread.sleep(forTimeInterval: 0.001)
            }
        }

        // Nobody there.
        play(1)
        check("with nobody connected, nothing starts", server.phase == .loading && !server.host.started && server.matchesStarted == 0)

        // Someone joins.
        let ana = join("Ana", "osei")
        let anaTeam = CharacterRoster.character(id: "osei")?.team ?? .attackers
        let started = wait(30) {
            step()
            return ana.net.state == .playing
        }
        check("someone joining an empty server goes into the game master's match, after its loading screen",
              started && sawLoading && server.matchesStarted == 1 && hostGame.map.id == .saltline && ana.game.map.id == .saltline,
              "state \(ana.net.state), loading seen \(sawLoading), matches \(server.matchesStarted), map \(hostGame.map.id) / \(ana.game.map.id)")
        check("the lobby says it is the game master's", ana.net.lobby.gameMaster)
        let me = hostGame.player
        check("the server's own soldier plays as a bot, under a bot's name",
              hostGame.playerAutopilot && me != nil && me!.name != config.name && !me!.remoteControlled && me!.brain != nil,
              me?.name ?? "none")
        let sides = [Team.attackers, .defenders].map { t in hostGame.soldiers.filter { $0.team == t }.count }
        let planned = [Team.attackers, .defenders].map { t in plans[0].bots[t.rawValue].count + (t == .attackers ? 1 : 0) }
        check("the person takes a bot's place, so the sides stay the size the game master made them",
              sides == planned && hostGame.soldiers.contains { $0.remoteControlled && $0.name == "Ana" && $0.team == anaTeam },
              "sides \(sides), planned \(planned)")

        // Someone joining part way.
        play(2)
        let bo = join("Bo", "rook")
        let boIn = wait(20) {
            step()
            return bo.net.state == .playing
        }
        check("someone joining part way goes straight into the match", boIn && server.matchesStarted == 1
              && hostGame.soldiers.filter(\.remoteControlled).count == 2, "state \(bo.net.state), people \(hostGame.soldiers.filter(\.remoteControlled).map(\.name))")

        // The match is over: everyone goes into the next.
        let firstMatch = ana.net.lobby.matchId
        hostGame.matchOver = true
        hostGame.resultsTime = Game.resultsHoldTime
        sawLoading = false
        var nextTitle = ""
        let second2 = wait(150) {
            step()
            if ana.net.lobby.loading { nextTitle = ana.net.lobby.nextTitle }
            return server.matchesStarted == 2 && ana.net.state == .playing && bo.net.state == .playing && ana.net.lobby.matchId != firstMatch
                && ana.game.map.id == .austinCompact
        }
        check("a match over, everyone sees the next got ready and goes into it together",
              second2 && sawLoading && nextTitle == plans[1].title && hostGame.royale != nil && ana.game.map.id == .austinCompact,
              "next \"\(nextTitle)\", matches \(server.matchesStarted), states \(ana.net.state) / \(bo.net.state), map \(ana.game.map.id)")

        // Everyone out of the royale.
        play(1)
        for s in hostGame.soldiers where s.remoteControlled { s.kit.placement = 7 }
        let third = wait(90) {
            step()
            return server.matchesStarted == 3 && ana.net.state == .playing
        }
        check("everyone connected out of a royale, the next match comes", third && hostGame.map.id == .foundry && hostGame.royale == nil,
              "matches \(server.matchesStarted), map \(hostGame.map.id)")

        // Everyone leaves.
        play(1)
        for f in friends { leave(f) }
        _ = wait(5) {
            step()
            return server.people.isEmpty
        }
        let before = hostGame.time
        play(1)
        check("with everyone gone the match stands still", server.phase == .playing && hostGame.time == before,
              String(format: "game time %.2f then %.2f", before, hostGame.time))
        play(3)
        check("after a while with nobody back it is given up", server.phase == .loading && !server.host.started)

        // Someone comes.
        let cy = join("Cy", "osei")
        let fourth = wait(30) {
            step()
            return cy.net.state == .playing
        }
        check("whoever comes next gets a new match", fourth && server.matchesStarted == 4, "matches \(server.matchesStarted)")
        leave(cy)
        server.host.stop()

        // A new build in Applications.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("server-test-\(getpid()).app")
        try? FileManager.default.createDirectory(at: dir.appendingPathComponent("Contents"), withIntermediateDirectories: true)
        let info = try? PropertyListSerialization.data(fromPropertyList: ["CFBundleVersion": "1797000123"], format: .xml, options: 0)
        try? info?.write(to: dir.appendingPathComponent("Contents/Info.plist"))
        let found = DedicatedServer.build(of: dir)
        try? FileManager.default.removeItem(at: dir)
        check("it reads the build in an app", found == 1_797_000_123, found.map { "\($0)" } ?? "nil")
        check("it stops for another build once nobody is playing",
              DedicatedServer.shouldRestart(installed: 2, running: 1, anyoneConnected: false)
              && !DedicatedServer.shouldRestart(installed: 2, running: 1, anyoneConnected: true)
              && !DedicatedServer.shouldRestart(installed: 1, running: 1, anyoneConnected: false)
              && !DedicatedServer.shouldRestart(installed: nil, running: 1, anyoneConnected: false))

        print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
        return failures == 0
    }
}
