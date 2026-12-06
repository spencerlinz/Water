import Foundation
import Metal
import QuartzCore
import simd

/// `Strike --net-match`: two complete games in one process, talking over real UDP sockets on loopback through a
/// simulated bad Wi-Fi link. The "player" on the client is driven by a bot brain, which feeds its input through
/// exactly the path a person's would take. Needs no window, and stays off Bonjour.
enum NetMatchTest {
    static func run() -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { failures += 1 }
        }
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else {
            print("no Metal device")
            return false
        }
        let hostMap = GameMap(), clientMap = GameMap()
        _ = MapBuilder.buildGeometry(map: clientMap, renderer: renderer)
        _ = MapBuilder.buildGeometry(map: hostMap, renderer: renderer)
        let hostGame = Game(map: hostMap), clientGame = Game(map: clientMap)
        hostGame.playerAutopilot = true   // the host's own player is a bot too in this test
        Headless.applyBotArgument(hostGame)

        let host = NetHost(game: hostGame, hostName: "TestHost", hostCharacter: "rook")
        host.start(port: 0, advertise: false)

        func wait(_ seconds: Double, _ body: () -> Bool) -> Bool {
            let end = Date().addingTimeInterval(seconds)
            while Date() < end {
                if body() { return true }
                Thread.sleep(forTimeInterval: 0.002)
            }
            return false
        }
        check("host opens a port", wait(3) { host.server.boundPort != 0 })

        let delay = 0.025, loss = 0.08
        host.server.simulatedDelay = delay
        host.server.simulatedLoss = loss
        func connect(_ name: String, _ character: String, into target: Game? = nil) -> (NetGameClient, NetClient) {
            let socket = NetClient(host: "127.0.0.1", port: host.server.boundPort)!
            socket.simulatedDelay = delay
            socket.simulatedLoss = loss
            let c = NetGameClient(client: socket, game: target ?? clientGame, name: name, characterId: character)
            c.onMapChange = { print("unexpected map change to \($0)") }
            c.start()
            return (c, socket)
        }
        var (client, _) = connect("TestClient", "osei")

        // Lobby -----------------------------------------------------------------------------------
        let dt: Float = 1 / 60
        func stepHost() {
            host.pump()
            if host.started { hostGame.update(dt: dt, playerCmd: nil) }
            host.flush(dt: dt)
        }
        check("client reaches the lobby", wait(5) {
            stepHost()
            client.tick(dt: dt, cmd: nil)
            return client.state == .lobby && client.lobby.players.count == 2
        }, "\(client.lobby.players.map(\.name))")
        check("lobby shows the chosen character", client.lobby.players.last?.characterId == "osei")

        // Start -----------------------------------------------------------------------------------
        host.beginMatch()
        check("client enters the match", wait(5) {
            stepHost()
            client.tick(dt: dt, cmd: nil)
            return client.state == .playing
        })
        client.autopilot = true
        let you = clientGame.player!
        check("client plays their chosen team", you.team == .defenders, you.team.name)
        check("client is wearing their character", clientGame.characterIDs[you.id] == "osei", clientGame.characterIDs[you.id])
        let remote = hostGame.soldiers[you.id]
        check("host marks them as a remote player", remote.remoteControlled && remote.name == "TestClient")
        check("rosters agree", hostGame.soldiers.map(\.name) == clientGame.soldiers.map(\.name), clientGame.soldiers.map(\.name).joined(separator: " "))
        // In the freeze, the client buys the FAL and has the gunsmith scope it: the host decides, and the gun and its scope
        // come back to the client, and are what everyone sees it carrying.
        do {
            remote.money = 16000
            func play(_ seconds: Double, until done: () -> Bool) -> Bool {
                wait(seconds) {
                    stepHost()
                    client.tick(dt: dt, cmd: UserCmd(yaw: you.yaw, pitch: you.pitch))
                    return done()
                }
            }
            _ = play(1) { you.money == 16000 }
            _ = clientGame.buy(9)
            check("the client buys the FAL through the host", play(4) { remote.primary == .fal && you.primary == .fal }, "\(remote.primary.map { "\($0)" } ?? "none")")
            _ = clientGame.buy(Game.modCode(slot: 0, part: .sight, value: Int(Sight.sniper.rawValue)))
            check("and has it scoped, which the client sees on its own gun", play(4) { remote.mods[0].sight == .sniper && you.mods[0].sight == .sniper },
                  "host \(remote.mods[0].sight), client \(you.mods[0].sight)")
            let seen = clientGame.soldiers[you.id]
            check("the scope is on the money the host took", remote.money == 16000 - WeaponDef.fal.price - Sight.sniper.price(on: WeaponDef.fal) && seen.money == remote.money,
                  "$\(remote.money)")
            let other = hostGame.soldiers.first { !$0.remoteControlled && $0.alive }!
            var scoped = GunMods()
            scoped.sight = .sniper
            other.equip(.pistol, mag: 12, reserve: 24)
            other.equip(.fal, mag: 20, reserve: 60, mods: scoped)
            check("a host soldier's scoped FAL reaches the client too", play(3) {
                let o = clientGame.soldiers[other.id]
                return o.primary == .fal && o.mods[0].sight == .sniper
            })

            // The .50 (`FiftyCal.swift`): bought through the host with its twelve rounds, loaded a round at a time with
            // the client seeing each go in as the host has it, and a kill with it reaching the client by its name.
            remote.money = 16000
            _ = play(1) { you.money == 16000 }
            _ = clientGame.buy(11)
            check("the client buys the .50 through the host, with its twelve rounds", play(4) {
                remote.primary == .fifty && you.primary == .fifty && remote.mag[0] == 5 && remote.reserve[0] == 7 && you.mag[0] + you.reserve[0] == FiftyCal.rounds
            }, "host \(remote.mag[0])/\(remote.reserve[0]), client \(you.mag[0])/\(you.reserve[0])")
            remote.mag[0] = 1
            remote.reserve[0] = 6
            remote.slot = 0
            _ = play(2) { you.mag[0] == 1 && you.reserve[0] == 6 }
            var seenOnClient: [Int] = [you.mag[0]]
            var asked = 0
            let loaded = wait(12) {
                stepHost()
                var c = UserCmd(yaw: you.yaw, pitch: you.pitch)
                // Asked for a few frames, so that a lost packet doesn't lose it.
                if asked < 6 && remote.reloadT <= 0 && remote.mag[0] < 5 { c.reload = true; asked += 1 }
                client.tick(dt: dt, cmd: c)
                if you.mag[0] != seenOnClient.last { seenOnClient.append(you.mag[0]) }
                return remote.mag[0] == 5 && remote.reloadT <= 0 && you.mag[0] == 5 && you.reserve[0] == 2
            }
            let steps = zip(seenOnClient, seenOnClient.dropFirst()).map { $1 - $0 }
            check("its reload loads a round at a time on the host, and the client sees each go in", loaded && steps.allSatisfy { $0 == 1 } && seenOnClient.count >= 4
                  && remote.reserve[0] == 2, "client saw \(seenOnClient), host \(remote.mag[0])/\(remote.reserve[0])")
            if let foe = hostGame.soldiers.first(where: { !$0.remoteControlled && $0.alive && $0.team != remote.team }) {
                foe.health = 100
                foe.armor = 100
                hostGame.applyDamage(foe, from: remote, weapon: WeaponDef.fifty, zone: 1, distance: 120, dir: float3(0, 0, 1))
                check("one .50 hit kills an armoured soldier, and the client sees them fall to it", !foe.alive && play(3) {
                    !clientGame.soldiers[foe.id].alive && clientGame.killFeed.contains { $0.weapon == WeaponDef.fifty.name }
                }, "host alive \(foe.alive), client alive \(clientGame.soldiers[foe.id].alive)")
            }
        }
        you.brain = BotBrain(soldier: you)
        you.brain?.reset()
        you.brain?.holdSpot = hostMap.holdA[0]

        // Play a real match, sampling how closely the two games agree -----------------------------
        var positionError: Float = 0, samples = 0, worstError: Float = 0
        var scoreMismatchFrames = 0, phaseMismatchFrames = 0
        var clientMoved: Float = 0
        var lastPos = you.pos
        var hostKillsSeenOnClient = 0
        var clientSawRounds = Set<Int>()
        var feedMax = 0
        var frames = 0
        var clientShots = 0
        var round = hostGame.roundNumber
        var maxRound = round
        var roundsCompleted = 0
        var hostRoundEnds: [(Int, Int)] = []
        var cardsSeenOnClient = 0
        var paidOnClient = Set<String>()
        hostGame.onNetEvent = { [weak host, weak hostGame] e in
            _ = host
            if case .shot(let s, _, _, _) = e, Int(s) == you.id { clientShots += 1 }
            if case .roundEnd = e, let g = hostGame { hostRoundEnds.append((g.scores[0], g.scores[1])) }
        }
        // The observer above replaced the host's log writer, so forward to the log through a fresh hook.
        host.reattachLog(extra: hostGame.onNetEvent)

        let start = CACurrentMediaTime()
        while roundsCompleted < 6 && !hostGame.matchOver && CACurrentMediaTime() - start < 240 {
            stepHost()
            client.tick(dt: dt, cmd: nil)
            frames += 1
            if hostGame.roundNumber != round {
                round = hostGame.roundNumber
                maxRound = Swift.max(maxRound, round)
                roundsCompleted += 1
            }
            clientSawRounds.insert(clientGame.roundNumber)
            feedMax = Swift.max(feedMax, clientGame.killFeed.count)
            hostKillsSeenOnClient = Swift.max(hostKillsSeenOnClient, clientGame.soldiers.map(\.kills).reduce(0, +))
            for t in clientGame.moneyToasts { paidOnClient.insert(t.reason.text) }
            if !hostGame.highlights.isEmpty && clientGame.highlights == hostGame.highlights && clientGame.highlightAge != nil {
                cardsSeenOnClient = Swift.max(cardsSeenOnClient, hostGame.highlights.count)
            }
            if you.alive && hostGame.soldiers[you.id].alive && hostGame.phase == .live {
                let e = length(you.pos - remote.pos)
                positionError += e
                samples += 1
                worstError = Swift.max(worstError, e)
                clientMoved += length(you.pos - lastPos)
            }
            lastPos = you.pos
            // Only count a mismatch once it has had time to arrive.
            if frames % 60 == 0 {
                if hostGame.scores != clientGame.scores { scoreMismatchFrames += 1 }
                if hostGame.phase != clientGame.phase { phaseMismatchFrames += 1 }
            }
            // Roughly real time: the sockets need a moment to deliver.
            Thread.sleep(forTimeInterval: 0.0015)
        }
        for _ in 0..<40 {
            stepHost()
            client.tick(dt: dt, cmd: nil)
            Thread.sleep(forTimeInterval: 0.005)
        }
        print("played \(roundsCompleted) rounds, \(frames) frames, in \(String(format: "%.0f", CACurrentMediaTime() - start)) s")
        check("a full set of rounds completes", roundsCompleted >= 3 || hostGame.matchOver, "\(roundsCompleted) rounds")
        check("client moved under its own input", clientMoved > 20, String(format: "%.0f m", clientMoved))
        check("host received the client's shots", clientShots > 0, "\(clientShots) shots")
        check("client saw every round", clientSawRounds.count >= roundsCompleted, "\(clientSawRounds.sorted())")
        check("kill feed reached the client", feedMax > 0)
        check("kills reach the client", hostKillsSeenOnClient > 0, "\(hostKillsSeenOnClient)")
        check("the client is told why it was paid", paidOnClient.contains(MoneyReason.roundWon.text) || paidOnClient.contains(MoneyReason.roundLost.text), paidOnClient.sorted().joined(separator: ", "))
        check("the round's highlight cards reach the client", cardsSeenOnClient > 0, "up to \(cardsSeenOnClient) cards")
        let meanError = samples > 0 ? positionError / Float(samples) : 99
        check("client and host agree on where the player is", meanError < 0.9, String(format: "mean %.2f m, worst %.2f m, %d samples", meanError, worstError, samples))
        check("prediction corrections stay small", client.averageCorrection < 0.25, String(format: "mean %.3f m, largest %.2f m", client.averageCorrection, client.largestCorrection))
        check("scores match", hostGame.scores == clientGame.scores, "host \(hostGame.scores), client \(clientGame.scores); \(scoreMismatchFrames) of \(frames / 60) samples differed")
        check("scores rarely lag", scoreMismatchFrames <= 3)
        // This test runs several times faster than real time, so a fixed network delay spans more game frames.
        let samplesTaken = Swift.max(frames / 60, 1)
        check("phases rarely lag", phaseMismatchFrames * 20 <= samplesTaken, "\(phaseMismatchFrames) of \(samplesTaken) samples")
        let same = zip(hostGame.soldiers, clientGame.soldiers).allSatisfy {
            $0.alive == $1.alive && abs($0.health - $1.health) < 1 && $0.money == $1.money && $0.kills == $1.kills
        }
        check("every soldier's health, money and kills match", same)

        // Back to the lobby, then another match -----------------------------------------------------
        func both(_ seconds: Double = 5, _ done: () -> Bool) -> Bool {
            wait(seconds) {
                stepHost()
                client.tick(dt: dt, cmd: nil)
                return done()
            }
        }
        hostGame.scores = [hostGame.pointsToWin - 1, 0]
        hostGame.phase = .live
        hostGame.endRound(.bombExploded)
        check("the client hears the match is over", both { clientGame.matchOver })
        let firstMatch = host.matchId
        host.endMatch(result: "ATTACKERS WON", winner: .attackers)
        check("the end of a match sends the client back to the lobby", both { client.state == .lobby }, "\(client.state)")
        check("the lobby says how it went", both { client.lobby.lastResult == "ATTACKERS WON" && client.lobby.lastWinner == 0 })

        host.sendLatePacketsForTest(matchId: firstMatch, started: true)
        _ = both(0.3) { false }
        check("a late snapshot from the finished match doesn't restart it", client.state == .lobby, "\(client.state)")

        // Nominating
        let mapBefore = hostGame.map.id, pickBefore = hostGame.settings.mapPick
        let nominated = MapID.allCases.first { $0 != mapBefore } ?? .foundry
        client.nomination = MapPick.map(nominated).code
        check("a nomination reaches the host", both { host.lobbyPlayers.last?.nomination == MapPick.map(nominated).code })
        check("and everyone else", both { client.lobby.players.last?.nomination == MapPick.map(nominated).code })
        check("but changes nothing", hostGame.map.id == mapBefore && hostGame.settings.mapPick == pickBefore)
        client.nomination = MapPick.random.code
        check("random can be nominated", both { host.lobbyPlayers.last?.nomination == MapPick.random.code })

        // The host's rules
        hostGame.settings.pointsToWin = 3
        check("the points to win reach the client", both { clientGame.pointsToWin == 3 })

        // The allowance: host on the attackers, client on the defenders.
        hostGame.settings.teamAllowance = 1
        check("the client knows it can't join a team that's full enough", both { client.lobby.teamAllowance == 1 } && client.canChoose(.defenders) && !client.canChoose(.attackers))
        let thirdGame = Game(map: GameMap()), fourthGame = Game(map: GameMap())
        let third = connect("Third", "rook", into: thirdGame).0
        check("someone can join a team within the allowance", both {
            third.tick(dt: dt, cmd: nil)
            return host.lobbyPlayers.first { $0.name == "Third" }?.characterId == "rook"
        })
        let fourth = connect("Fourth", "kade", into: fourthGame).0
        check("someone who'd break it goes to the other team", both {
            third.tick(dt: dt, cmd: nil)
            fourth.tick(dt: dt, cmd: nil)
            return host.lobbyPlayers.first { $0.name == "Fourth" }.map { CharacterRoster.character(id: $0.characterId)?.team == .defenders } == true
        }, host.lobbyPlayers.map { "\($0.name):\($0.characterId)" }.joined(separator: " "))
        check("and is told", both(4) {
            third.tick(dt: dt, cmd: nil)
            fourth.tick(dt: dt, cmd: nil)
            return CharacterRoster.character(id: fourth.characterId)?.team == .defenders
        }, fourth.characterId)
        check("teams fit the allowance", hostGame.settings.teamsFit(people: LobbyPacket.people(host.lobbyPlayers)), "\(LobbyPacket.people(host.lobbyPlayers))")

        client.characterId = "kade"
        _ = both(0.5) {
            third.tick(dt: dt, cmd: nil)
            fourth.tick(dt: dt, cmd: nil)
            return false
        }
        check("the host refuses a switch that would break it", host.lobbyPlayers.first { $0.name == "TestClient" }?.characterId == "osei")
        check("and the client goes back to what it had", both(4) {
            third.tick(dt: dt, cmd: nil)
            fourth.tick(dt: dt, cmd: nil)
            return client.characterId == "osei"
        }, client.characterId)
        hostGame.settings.teamAllowance = 10
        client.characterId = "kade"
        check("a bigger allowance lets them switch", both {
            third.tick(dt: dt, cmd: nil)
            fourth.tick(dt: dt, cmd: nil)
            return host.lobbyPlayers.first { $0.name == "TestClient" }?.characterId == "kade"
        })
        client.characterId = "osei"
        _ = both(0.5) { false }

        // Chat in the lobby, over the same bad link
        func tickAll() {
            third.tick(dt: dt, cmd: nil)
            fourth.tick(dt: dt, cmd: nil)
        }
        let beforeJoining = thirdGame.chatLines.count
        client.say("from the client")
        host.say("from the host")
        let games = [hostGame, clientGame, thirdGame, fourthGame]
        check("chat in the lobby reaches everyone", both {
            tickAll()
            return games.allSatisfy { $0.chatLines.count == beforeJoining + 2 }
        }, "\(games.map(\.chatLines.count))")
        check("in the same order everywhere", games.allSatisfy { $0.chatLines.map(\.text) == hostGame.chatLines.map(\.text) }, "\(clientGame.chatLines.map(\.text))")

        // Voice in the lobby: everyone hears it but whoever is talking. Counted for the host, the client, the third
        // and the fourth.
        var heard = [0, 0, 0, 0]
        var speakers = Set<UInt8>()
        let word = Data(repeating: 7, count: 70)
        host.onVoice = { heard[0] += 1; speakers.insert($0.speaker) }
        client.onVoice = { _ in heard[1] += 1 }
        third.onVoice = { heard[2] += 1; speakers.insert($0.speaker) }
        fourth.onVoice = { heard[3] += 1; speakers.insert($0.speaker) }
        for n in 1...40 { client.sendVoice(VoicePacket(speaker: 99, seq: UInt16(n), opus: word)) }
        _ = both(0.6) {
            tickAll()
            return false
        }
        let talkerIndex = host.lobbyPlayers.firstIndex { $0.name == "TestClient" } ?? -1
        check("voice in the lobby reaches everyone but the speaker", heard[0] > 20 && heard[2] > 20 && heard[3] > 20 && heard[1] == 0, "\(heard)")
        check("and the host says who it was, whatever the packet claimed", speakers == [UInt8(talkerIndex)], "\(speakers) for player \(talkerIndex)")
        check("with who said it and their team", clientGame.chatLines.first { $0.text == "from the client" }.map { $0.name == "TestClient" && $0.team == .defenders } == true
              && clientGame.chatLines.first { $0.text == "from the host" }.map { $0.name == "TestHost" && $0.team == .attackers } == true)
        for i in 0..<12 { client.say("burst \(i)") }
        check("a burst survives losing packets, once each and in order", both(8) {
            tickAll()
            return hostGame.chatLines.filter { $0.text.hasPrefix("burst") }.count >= 12 && thirdGame.chatLines.filter { $0.text.hasPrefix("burst") }.count >= 12
        })
        let burst = (0..<12).map { "burst \($0)" }
        _ = both(0.6) {
            tickAll()
            return false
        }
        check("nothing was doubled", [hostGame, clientGame, thirdGame].allSatisfy { $0.chatLines.filter { $0.text.hasPrefix("burst") }.map(\.text) == burst }, "\(thirdGame.chatLines.filter { $0.text.hasPrefix("burst") }.count)")
        client.say("   ")
        client.say("caf\u{00E9} " + String(repeating: "x", count: 300))
        _ = both(1) {
            tickAll()
            return false
        }
        let last = hostGame.chatLines.last?.text ?? ""
        check("blank messages aren't sent, and long ones are cut", last.hasPrefix("caf x") && last.count == ChatLine.maxLength && hostGame.chatLines.dropLast().last?.text == "burst 11", "\(last.count)")
        let lateGame2 = Game(map: GameMap())
        let latecomer = connect("Latecomer", "rook", into: lateGame2).0
        hostGame.settings.teamAllowance = 10
        _ = both(1.5) {
            tickAll()
            latecomer.tick(dt: dt, cmd: nil)
            return false
        }
        host.say("welcome")
        check("someone new hears from when they arrived", both {
            tickAll()
            latecomer.tick(dt: dt, cmd: nil)
            return lateGame2.chatLines.map(\.text) == ["welcome"]
        }, "\(lateGame2.chatLines.map(\.text))")
        latecomer.stop()

        third.stop()
        fourth.stop()
        check("people can leave the lobby", both { host.lobbyPlayers.count == 2 }, "\(host.lobbyPlayers.map(\.name))")

        // The next match
        host.beginMatch()
        check("the next match starts for the client", both { client.state == .playing && host.started && !clientGame.matchOver && clientGame.scores == [0, 0] }, "\(client.state)")
        check("with everyone in it", clientGame.soldiers.map(\.name) == hostGame.soldiers.map(\.name))
        let secondSnapshots = client.snapshotsReceived
        _ = both(1) { false }
        check("and keeps going", client.snapshotsReceived > secondSnapshots && client.state == .playing, "\(client.snapshotsReceived - secondSnapshots) snapshots")
        // Chat during a match
        client.say("in the match")
        host.say("me too")
        check("chat in a match reaches everyone", both {
            [hostGame, clientGame].allSatisfy { $0.chatLines.suffix(2).map(\.text).sorted() == ["in the match", "me too"] }
        }, "\(clientGame.chatLines.suffix(2).map(\.text))")
        // Voice during a match goes to the speaker's team only: the host attacks, the client defends.
        heard = [0, 0, 0, 0]
        for n in 100...130 {
            client.sendVoice(VoicePacket(seq: UInt16(n), opus: word))
            host.sendVoice(VoicePacket(seq: UInt16(n), opus: word))
        }
        _ = both(0.6) { false }
        check("in a match the other team doesn't hear", heard[0] == 0 && heard[1] == 0 && hostGame.player.team != clientGame.player.team, "\(heard)")
        host.sendLatePacketsForTest(matchId: firstMatch, started: false)
        _ = both(0.3) { false }
        check("a late lobby from before it doesn't end it", client.state == .playing, "\(client.state)")
        hostGame.scores = [hostGame.pointsToWin - 1, 0]
        hostGame.phase = .live
        hostGame.endRound(.bombExploded)
        check("the host's points decide it", hostGame.matchOver && hostGame.scores[0] == 3)

        // A third match, with the end of the last one lost entirely.
        let lostEnd = host.matchId
        host.endMatch()
        host.beginMatch()
        check("a new match replaces the old even if the client missed the end", both { host.matchId == lostEnd + 1 && client.state == .playing && clientGame.scores == [0, 0] && !clientGame.matchOver })
        hostGame.settings.pointsToWin = 8

        // A client who walks away becomes a bot, and the match carries on ---------------------------
        let leaverId = clientGame.player.id
        client.stop()
        let gone = wait(3) {
            stepHost()
            return !hostGame.soldiers[leaverId].remoteControlled
        }
        check("a player who leaves is replaced by a bot", gone, hostGame.soldiers[leaverId].name)

        // Someone can join a match already in progress ---------------------------------------------
        let lateGame = clientGame
        lateGame.role = .offline
        client = connect("LateJoiner", "kade").0
        check("a late joiner gets into the running match", wait(6) {
            stepHost()
            client.tick(dt: dt, cmd: nil)
            return client.state == .playing && hostGame.soldiers.contains { $0.name == "LateJoiner" && $0.remoteControlled }
        })
        check("the late joiner controls a soldier on their team", lateGame.player.name == "LateJoiner" && lateGame.player.team == .attackers,
              "\(lateGame.player.name) \(lateGame.player.team.name)")
        heard = [0, 0, 0, 0]
        client.onVoice = { _ in heard[1] += 1 }
        for n in 200...230 {
            client.sendVoice(VoicePacket(seq: UInt16(n), opus: word))
            host.sendVoice(VoicePacket(seq: UInt16(n), opus: word))
        }
        _ = wait(0.6) {
            stepHost()
            client.tick(dt: dt, cmd: nil)
            return false
        }
        check("teammates hear each other", heard[0] > 15 && heard[1] > 15, "\(heard)")

        // A silent player times out -------------------------------------------------------------
        let silent = hostGame.soldiers.first { $0.name == "LateJoiner" }
        let timedOut = wait(NetHost.timeout + 3) {
            stepHost()
            return silent?.remoteControlled == false
        }
        check("a silent player times out", timedOut)

        // The host leaving tells everyone ----------------------------------------------------------
        client = connect("Stayer", "hale").0
        _ = wait(5) {
            stepHost()
            client.tick(dt: dt, cmd: nil)
            return client.state == .playing
        }
        host.stop()
        let told = wait(3) {
            client.tick(dt: dt, cmd: nil)
            if case .disconnected = client.state { return true }
            return false
        }
        check("the host leaving is noticed", told, "\(client.state)")

        // A match played alone, opened to a friend part way through --------------------------------
        let soloGame = Game(map: hostMap)
        soloGame.playerAutopilot = true
        soloGame.setupTeams(player: CharacterRoster.fallback, name: "Alone")
        soloGame.startMatch()
        for _ in 0..<600 { soloGame.update(dt: dt, playerCmd: nil) }
        let opened = NetHost(game: soloGame, hostName: "Alone", hostCharacter: "rook")
        opened.start(port: 0, advertise: false)
        _ = wait(3) { opened.server.boundPort != 0 }
        let countBefore = soloGame.soldiers.count, roundBefore = soloGame.roundNumber, scoresBefore = soloGame.scores
        let botsBefore = soloGame.soldiers.filter { !$0.isPlayer && !$0.remoteControlled }.count
        opened.adoptMatch()
        let friendGame = Game(map: clientMap)
        let friendSocket = NetClient(host: "127.0.0.1", port: opened.server.boundPort)!
        let friend = NetGameClient(client: friendSocket, game: friendGame, name: "Friend", characterId: "osei")
        friend.onMapChange = { print("unexpected map change to \($0)") }
        friend.start()
        let friendIn = wait(8) {
            opened.pump()
            soloGame.update(dt: dt, playerCmd: nil)
            opened.flush(dt: dt)
            friend.tick(dt: dt, cmd: nil)
            return friend.state == .playing
        }
        check("a friend joins a match someone was playing alone", friendIn && soloGame.soldiers.contains { $0.remoteControlled && $0.name == "Friend" }, "\(friend.state)")
        let botsAfter = soloGame.soldiers.filter { !$0.isPlayer && !$0.remoteControlled }.count
        check("the match carries on as it was, the friend in a bot's place",
              soloGame.soldiers.count == countBefore && botsAfter == botsBefore - 1 && soloGame.roundNumber >= roundBefore
              && soloGame.scores[0] >= scoresBefore[0] && soloGame.scores[1] >= scoresBefore[1] && soloGame.role == .host,
              "\(countBefore) soldiers, bots \(botsBefore) -> \(botsAfter), round \(roundBefore) -> \(soloGame.roundNumber)")
        _ = wait(1) {
            opened.pump()
            soloGame.update(dt: dt, playerCmd: nil)
            opened.flush(dt: dt)
            friend.tick(dt: dt, cmd: nil)
            return false
        }
        check("the friend sees the same match", friendGame.soldiers.map(\.name) == soloGame.soldiers.map(\.name) && friendGame.scores == soloGame.scores)
        friend.stop()
        opened.stop()

        // Territory online: a client picks a class, and the gun it comes with, through the host ---------------------
        do {
            let hostTerritory = GameMap(id: .zarichne), clientTerritory = GameMap(id: .zarichne)
            _ = MapBuilder.buildGeometry(map: clientTerritory, renderer: renderer)
            _ = MapBuilder.buildGeometry(map: hostTerritory, renderer: renderer)
            let tHostGame = Game(map: hostTerritory), tClientGame = Game(map: clientTerritory)
            tHostGame.playerAutopilot = true
            tHostGame.settings.setBotCount(2, team: .attackers)
            tHostGame.settings.setBotCount(2, team: .defenders)
            let tHost = NetHost(game: tHostGame, hostName: "TerritoryHost", hostCharacter: "rook")
            tHost.start(port: 0, advertise: false)
            _ = wait(3) { tHost.server.boundPort != 0 }
            let tSocket = NetClient(host: "127.0.0.1", port: tHost.server.boundPort)!
            tSocket.simulatedDelay = delay
            tSocket.simulatedLoss = loss
            let tClient = NetGameClient(client: tSocket, game: tClientGame, name: "Picker", characterId: "osei")
            tClient.onMapChange = { print("unexpected map change to \($0)") }
            tClient.start()
            func stepBoth(_ cmd: UserCmd?) {
                tHost.pump()
                if tHost.started { tHostGame.update(dt: dt, playerCmd: nil) }
                tHost.flush(dt: dt)
                tClient.tick(dt: dt, cmd: cmd)
            }
            _ = wait(5) {
                stepBoth(nil)
                return tClient.state == .lobby && tClient.lobby.players.count == 2
            }
            tHost.beginMatch()
            // The freeze is where a class is taken there and then: it is held long enough for the picks (the host runs
            // faster than the clock here).
            tHostGame.phaseTime = 600
            let inMatch = wait(5) {
                stepBoth(nil)
                return tClient.state == .playing
            }
            let me = tClientGame.player!, them = tHostGame.soldiers[me.id]
            check("an online territory match starts", inMatch && tHostGame.mode == .territory && tClientGame.mode == .territory && them.remoteControlled
                  && tHostGame.phase == .freeze, "\(tClient.state)")
            func play(_ seconds: Double, until done: () -> Bool) -> Bool {
                wait(seconds) {
                    stepBoth(UserCmd(yaw: me.yaw, pitch: me.pitch))
                    return done()
                }
            }
            _ = play(0.5) { false }
            _ = tClientGame.buy(5)
            check("a client takes the sniper with the FAL through the host", play(4) { them.classGun == .fal && them.primary == .fal && me.primary == .fal && me.classGun == .fal },
                  "host \(them.primary.map { "\($0)" } ?? "none"), client \(me.primary.map { "\($0)" } ?? "none")")
            _ = tClientGame.buy(4)
            let light = WeaponDef.machineGun.magazine
            check("then the machine gunner, light on both sides: a \(light)-round belt", play(4) {
                them.primary == .machineGun && me.primary == .machineGun && me.wantedClass == .machineGunner
                    && them.magazineSize(of: 0) == light && me.magazineSize(of: 0) == light && me.mag[0] == light
            }, "host \(them.mag[0])/\(them.magazineSize(of: 0)), client \(me.mag[0])/\(me.magazineSize(of: 0))")
            tHostGame.earn(them, 3)
            _ = tClientGame.buy(Game.upgradeChoice)
            check("and its upgrade, which the client sees in its belt", play(4) {
                me.classLevel[SoldierClass.machineGunner.rawValue] == 1 && me.armor == 100 && me.magazineSize(of: 0) == 62 && me.mag[0] == 62
            }, "client level \(me.classLevel), belt \(me.mag[0])/\(me.magazineSize(of: 0))")
            _ = tClientGame.buy(2)
            check("and the rifleman with the M4, whichever side they are on", play(4) { them.primary == .carbine && me.primary == .carbine && me.magazineSize(of: 0) == 30 },
                  "\(me.team.name)")
            let bots = tHostGame.soldiers.filter { !$0.isPlayer && !$0.remoteControlled }
            check("each of the host's bots has a class and carries its gun", !bots.isEmpty && bots.allSatisfy { $0.primary != nil && $0.primary == $0.classGun },
                  bots.map { "\($0.primary.map { "\($0)" } ?? "none")" }.joined(separator: " "))
            check("and the client sees the guns they carry", bots.allSatisfy { tClientGame.soldiers[$0.id].primary == $0.primary })
            tClient.stop()
            tHost.stop()
        }

        print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
        return failures == 0
    }
}
