import Foundation
import QuartzCore
import simd

/// A person in the game, before the match gives them a soldier.
struct NetHuman {
    var name: String
    var characterId: String
    var isLocal: Bool
    var peer: Int?
    /// The finish on each of their guns. The local player's are the game's own (`Game.playerSkins`).
    var skins: [UInt8] = []
    /// How many times they have reached level 100. The local player's is the game's own (`Game.playerStars`).
    var stars = 0
    var bandanas: UInt8 = 0
    /// The battle royale squad they asked for, from 1, or 0 for any.
    var squad = 0
}

/// Runs on the machine hosting the match: it owns the real game, feeds it everyone's input and tells everyone
/// what happened. The hosting player plays through the same Game like any other.
final class NetHost {
    private struct Client {
        var name = ""
        var characterId = ""
        var nomination: UInt8 = 0
        var chatHeard: UInt32 = 0
        var chatSaid: UInt32 = 0
        var chatSaidUntold = false
        var hasSaidHello = false
        var soldier: Int?
        var lastHeard = CACurrentMediaTime()
        var ackEvent: UInt32 = 0
        var ackSnapshot: UInt32 = 0
        var lastCommand: UInt32 = 0
        var level: UInt16 = 1
        var skins: [UInt8] = []
        var bandanas: UInt8 = 0
        /// The royale squad they asked for, from 1, or 0 for any.
        var squad: UInt8 = 0
        /// What they play with (`InputDevice`), for the lobby's list.
        var input: UInt8 = 0
        /// Joined a battle royale part way: the loot as it is now goes to them until they say they have it all, from
        /// at least event `lootSyncFloor`.
        var needsLootSync = false
        var lootSyncFloor: UInt32 = 0
        var lootSyncAccum: Float = 0
        /// For each soldier, the tick they last went to this player, and whether they were alive, down or aboard then
        /// (`SnapshotThinning`).
        var sentTick: [UInt32] = []
        var sentLife: [UInt8] = []
        /// Full snapshots until this tick: the number of soldiers changed.
        var fullUntil: UInt32 = 0
    }

    let server = NetServer()
    /// Tells joiners what build this is and hands it to those who ask.
    let updates = UpdateServer()
    private unowned let game: Game
    private var clients: [Int: Client] = [:]
    private var log = EventLog()
    private var snapshotAccum: Float = 0
    /// The host's clock starts when it does; every snapshot says when on it it was taken.
    private let clockStart = CACurrentMediaTime()
    private var lobbyAccum: Float = 1
    private var tick: UInt32 = 0
    private var weaponsAccum: Float = 0
    private var lastWeaponRevision: UInt32 = 0
    private(set) var started = false
    private(set) var matchId: UInt16 = 0
    /// How the last match ended, for the lobby.
    private var lastResult = ""
    private var lastWinner: UInt8 = 255
    private var chat = ChatLog()
    private var chatAccum: Float = 0
    var hostName: String
    var hostCharacter: String
    /// The game master picks the matches here, and the one being played (or got ready) is as it made it up: it counts
    /// for badges, for everyone in it.
    var gameMaster = false
    /// Between the game master's matches: what comes next, while the host gets it ready behind a loading screen.
    var loadingNext: (title: String, detail: String)?
    /// The host's own level, for the lobby's list.
    var hostLevel: UInt16 = 1
    /// The royale squad the host asked for, from 1, or 0 for any.
    var hostSquad: UInt8 = 0
    /// What the host plays with (`InputDevice`).
    var hostInput: UInt8 = 0

    /// The most bytes of mechs a snapshot's first part carries when they are spread over several (`moreMechs`):
    /// about six, leaving room for the events that only it carries.
    static let firstPartMechs = 420
    static let snapshotInterval: Float = 1 / 30
    static let traceSnapshots = ProcessInfo.processInfo.environment["NR_SNAP"] != nil
    static let timeout: Double = 6

    init(game: Game, hostName: String, hostCharacter: String) {
        self.game = game
        self.hostName = hostName
        self.hostCharacter = hostCharacter
    }

    func start(port: UInt16 = NetConfig.defaultPort, advertise: Bool, exclusive: Bool = false) {
        updates.prepare()
        server.start(port: port, advertise: advertise ? hostName : nil, exclusive: exclusive)
    }

    /// Everyone in the lobby, host first.
    var lobbyPlayers: [LobbyPacket.Player] {
        var out = [LobbyPacket.Player(name: hostName, characterId: hostCharacter, isHost: true, level: hostLevel, squad: hostSquad, input: hostInput)]
        for k in clients.keys.sorted() where clients[k]!.hasSaidHello {
            out.append(.init(name: clients[k]!.name, characterId: clients[k]!.characterId, isHost: false, nomination: clients[k]!.nomination, level: clients[k]!.level,
                             squad: clients[k]!.squad, input: clients[k]!.input))
        }
        return out
    }

    var playerCount: Int { lobbyPlayers.count }

    /// Can this person (nil for the host) move to `team`? Moving within your own team is always fine.
    func canChoose(_ team: Team, peer: Int? = nil) -> Bool {
        let players = lobbyPlayers
        var index: Int? = 0
        if let peer = peer {
            index = clients.keys.sorted().filter { clients[$0]!.hasSaidHello }.firstIndex(of: peer).map { $0 + 1 }
        }
        if let i = index, CharacterRoster.character(id: players[i].characterId)?.team == team { return true }
        return MatchSettings.allowsJoining(team, people: LobbyPacket.people(players, excluding: index), allowance: game.settings.teamAllowance)
    }

    /// Who someone ends up as when they ask for `wanted`: that, unless their team is already too far ahead. Someone
    /// new then goes to the other side, and someone already here keeps what they had.
    private func placed(_ peer: Int, wanted: String) -> String {
        let team = CharacterRoster.character(id: wanted)?.team ?? .attackers
        if canChoose(team, peer: peer) { return wanted }
        let current = clients[peer]?.characterId ?? ""
        if !current.isEmpty { return current }
        return (CharacterRoster.all.first { $0.team == team.other } ?? CharacterRoster.fallback).id
    }

    /// Builds the teams from whoever is here (bots take the rest) and starts the match for all of them.
    /// `skill` is how well a royale's bots play (the game master sets it).
    func beginMatch(skill: Float = 0.6) {
        var humans = [NetHuman(name: hostName, characterId: hostCharacter, isLocal: true, peer: nil, squad: Int(hostSquad))]
        for k in clients.keys.sorted() where clients[k]!.hasSaidHello {
            humans.append(NetHuman(name: clients[k]!.name, characterId: clients[k]!.characterId, isLocal: false, peer: k, skins: clients[k]!.skins,
                                   stars: Career.stars(of: clients[k]!.level), bandanas: clients[k]!.bandanas, squad: Int(clients[k]!.squad)))
        }
        matchId &+= 1
        // A new roster, and nothing of the last match's gunfire.
        for k in clients.keys {
            clients[k]?.ackSnapshot = 0
            clients[k]?.ackEvent = log.nextSeq &- 1
            clients[k]?.needsLootSync = false
        }
        // Mech Royale (big Austin, set by the game's lobby) is always full.
        let royalePlayers = game.royaleHexes ? MatchSettings.royaleOnlineMax
            : Swift.min(MatchSettings.royaleOnlineMax, Swift.max(humans.count + game.settings.royaleBots, humans.count))
        // Zombie mode: one squad, everyone here in it and bots for the rest (`Zombies.swift`).
        let zombieSquad = Swift.min(MatchSettings.zombieSquadMax, Swift.max(game.settings.zombieSquad, humans.count))
        // Mech Killstreak: the squads chosen, everyone here in them and bots for the rest (`MechKillstreak.swift`).
        let killstreakPlayers = Swift.min(MatchSettings.royaleOnlineMax,
                                          Swift.max(game.settings.killstreakSquads * game.settings.royaleSquadSize, humans.count))
        // Downpour: two sides of the size chosen, everyone here on them and bots for the rest (`Downpour.swift`).
        let downpourSide = Swift.max(game.settings.downpourSide, (humans.count + 1) / 2)
        let assignment = game.zombieMode ? game.setupRoyaleOnline(humans: humans, players: zombieSquad, size: zombieSquad, skill: skill)
            : game.downpourMode ? game.setupRoyaleOnline(humans: humans, players: downpourSide * 2, size: downpourSide, skill: skill)
            : game.killstreakMode ? game.setupRoyaleOnline(humans: humans, players: killstreakPlayers, size: game.settings.royaleSquadSize, skill: skill)
            : game.map.royale != nil ? game.setupRoyaleOnline(humans: humans, players: royalePlayers, size: game.settings.royaleSquadSize, skill: skill) : game.setupTeams(humans: humans)
        for (peer, soldier) in assignment { clients[peer]?.soldier = soldier }
        game.role = .host
        game.onNetEvent = { [weak self] e in self?.log.append(e) }
        if game.royale != nil {
            // Loot from here on is told to everyone; what was scattered at the start they build from the seed.
            game.royale?.notify = { [weak self] e in self?.log.append(e) }
        } else {
            game.startMatch()
        }
        started = true
        loadingNext = nil
        lobbyAccum = 1
    }

    /// Opens the match already being played alone (or in the lobby) to other people: it goes on as it is, and whoever
    /// joins takes over one of its bots (`assignLateJoiner`).
    func adoptMatch() {
        matchId &+= 1
        game.role = .host
        game.onNetEvent = { [weak self] e in self?.log.append(e) }
        game.royale?.notify = { [weak self] e in self?.log.append(e) }
        started = true
        lobbyAccum = 1
    }

    /// Everyone goes back to the lobby. `result` says how it went, if it was played to the end.
    func endMatch(result: String = "", winner: Team? = nil) {
        guard started else { return }
        started = false
        lastResult = result
        lastWinner = winner.map { UInt8($0.rawValue) } ?? 255
        for k in clients.keys {
            clients[k]?.soldier = nil
            clients[k]?.nomination = 0
        }
        game.onNetEvent = nil
        lobbyAccum = 1
    }

    /// Lets a test watch events as well as sending them.
    func reattachLog(extra: ((NetEvent) -> Void)?) {
        game.onNetEvent = { [weak self] e in
            self?.log.append(e)
            extra?(e)
        }
    }

    /// Before the game's update: takes in what players sent since last frame.
    func pump() {
        let now = CACurrentMediaTime()
        for e in server.drain() {
            switch e {
            case .joined(let peer):
                clients[peer] = Client()
            case .left(let peer):
                remove(peer)
            case let .data(peer, data):
                handle(peer, data, now: now)
            }
        }
        for (peer, c) in clients where now - c.lastHeard > NetHost.timeout {
            server.drop(peer)
        }
    }

    private func handle(_ peer: Int, _ data: Data, now: Double) {
        var r = ByteReader(data)
        guard let kind = r.header() else {
            // Not this version of the game: someone on another build saying hello, or fetching this one.
            updates.handle(data, from: peer, now: now) { [server] in server.send($0, to: peer) }
            return
        }
        if clients[peer] == nil { clients[peer] = Client() }
        clients[peer]?.lastHeard = now
        switch kind {
        case .hello:
            guard let hello = HelloPacket(&r) else { return }
            // Everyone is told what build this is: one with the same rules but an older build can still take it.
            if !updates.hasGreeted(peer) { updates.greet(peer, now: now) { [server] in server.send($0, to: peer) } }
            let isNew = clients[peer]?.hasSaidHello == false
            // The room is full when everyone already has a soldier; the rest stay out until someone leaves.
            if isNew && playerCount >= NetProtocol.maxPlayers { return }
            clients[peer]?.hasSaidHello = true
            // What was said before they arrived isn't sent to them.
            if isNew { clients[peer]?.chatHeard = chat.latest }
            clients[peer]?.name = String(hello.name.prefix(20))
            // A level 100 reached in the middle of a match: the host hears of it here, and tells everyone.
            if started, hello.level >> 8 > (clients[peer]?.level ?? 0) >> 8, clients[peer]?.hasSaidHello == true,
               let id = clients[peer]?.soldier, id < game.soldiers.count, !isNew {
                game.reachedTop(game.soldiers[id], stars: Career.stars(of: hello.level))
            }
            clients[peer]?.level = hello.level
            clients[peer]?.skins = hello.skins
            clients[peer]?.bandanas = hello.bandanas
            if started, let id = clients[peer]?.soldier, id < game.soldiers.count { game.soldiers[id].bandanas = hello.bandanas }
            if !started { clients[peer]?.nomination = hello.nomination }
            clients[peer]?.squad = hello.squad
            clients[peer]?.input = hello.input
            if !started || isNew {
                let look = placed(peer, wanted: hello.characterId)
                clients[peer]?.characterId = look
            }
            // Anyone arriving part way through a match goes straight into it, in place of a bot. In a royale they are
            // sent the loot as it is now as well.
            if started && clients[peer]?.soldier == nil { assignLateJoiner(peer) }
        case .input:
            guard let input = InputPacket(&r), var c = clients[peer] else { return }
            c.ackEvent = max(c.ackEvent, input.ackEvent)
            c.ackSnapshot = max(c.ackSnapshot, input.ackSnapshot)
            if c.needsLootSync && input.lootSynced != 0 && input.lootSynced >= c.lootSyncFloor { c.needsLootSync = false }
            if let id = c.soldier, id < game.soldiers.count {
                let s = game.soldiers[id]
                var made: Float = 0
                for command in input.commands where command.seq > c.lastCommand {
                    c.lastCommand = command.seq
                    if command.buy != 0 { game.buy(Int(command.buy), for: s) }
                    // (An inventory action rides the command: `Game.simulate` does it when the command is played.)
                    let dt = Swift.min(Swift.max(command.dt, 0), 0.1)
                    s.pendingCommands.append((UserCmd(command), dt, command.seq))
                    made += dt
                }
                if made > 0 { s.inputArrival.hear(made: Double(made), at: now) }
            }
            clients[peer] = c
        case .bye:
            server.drop(peer)
        case .chatSay:
            guard let say = ChatSayPacket(&r), var c = clients[peer], c.hasSaidHello else { return }
            c.chatHeard = max(c.chatHeard, say.heard)
            if say.seq > 0 {
                // Told again in case the last answer was lost. In order, so nothing is skipped or said twice.
                c.chatSaidUntold = true
                if say.seq == c.chatSaid + 1 {
                    c.chatSaid = say.seq
                    let team = c.soldier.flatMap { $0 < game.soldiers.count ? game.soldiers[$0].team : nil }
                        ?? CharacterRoster.character(id: c.characterId)?.team ?? .attackers
                    // Taken, but said to nobody, from a headset SYLVARA has (`hijacked`).
                    if !hijacked(peer) { post(name: c.name, team: team, text: say.text) }
                }
            }
            clients[peer] = c
        case .voice:
            guard var p = VoicePacket(&r), let c = clients[peer], c.hasSaidHello else { return }
            // Who it is comes from the connection, never from the packet.
            p.speaker = UInt8(clamping: (clients.keys.sorted().filter { clients[$0]!.hasSaidHello }.firstIndex(of: peer) ?? 0) + 1)
            relayVoice(p, from: peer)
        case .lobby, .snapshot, .weapons, .chatLog, .lootSync, .none:
            break
        }
    }

    /// Hears what the host's own team says (or everyone, in the lobby).
    var onVoice: ((VoicePacket) -> Void)?

    /// The host talks.
    func sendVoice(_ packet: VoicePacket) {
        var p = packet
        p.speaker = 0
        relayVoice(p, from: nil)
    }

    /// Who hears whom in a match: the host's (nil) or a player's side. Their squad in a royale, their team otherwise.
    /// In the lobby nobody has one yet.
    private func voiceTeam(_ peer: Int?) -> Int? {
        guard started else { return nil }
        let s: Soldier?
        if let peer = peer {
            s = clients[peer]?.soldier.flatMap { $0 < game.soldiers.count ? game.soldiers[$0] : nil }
        } else {
            s = game.player
        }
        guard let soldier = s else { return nil }
        return game.royale != nil ? 100 + soldier.squad : soldier.team.rawValue
    }

    /// The host's player (nil) or a client, in a match, whose mech SYLVARA's mind has (`MindControl.swift`): her feed
    /// is in their headset, so nobody hears them and they hear nobody.
    func hijacked(_ peer: Int?) -> Bool {
        guard started else { return false }
        let s: Soldier?
        if let peer = peer {
            s = clients[peer]?.soldier.flatMap { $0 < game.soldiers.count ? game.soldiers[$0] : nil }
        } else {
            s = game.player
        }
        guard let s, s.alive, s.captive, let m = game.mech(piloting: s) else { return false }
        return m.captive == s.id
    }

    /// Passes someone's voice on: to their own side in a match, to everyone in the lobby. Never back to them, and never
    /// to or from a headset SYLVARA has.
    private func relayVoice(_ p: VoicePacket, from: Int?) {
        guard !hijacked(from) else { return }
        let team = voiceTeam(from)
        func hears(_ listener: Int?) -> Bool {
            if hijacked(listener) { return false }
            guard started, let team = team, let theirs = voiceTeam(listener) else { return true }
            return theirs == team
        }
        let data = p.encode()
        for (peer, c) in clients where c.hasSaidHello && peer != from && hears(peer) { server.send(data, to: peer) }
        if from != nil && hears(nil) { onVoice?(p) }
    }

    /// The host speaks.
    func say(_ text: String) {
        post(name: hostName, team: CharacterRoster.character(id: hostCharacter)?.team ?? .attackers, text: text)
    }

    private func post(name: String, team: Team, text: String) {
        guard let clean = ChatLine.clean(text) else { return }
        chat.append(ChatMessage(name: name, team: UInt8(team.rawValue), text: clean))
        game.addChat(name: name, team: team, text: clean)
    }

    private func sendChat() {
        for (peer, c) in clients where c.hasSaidHello && (c.chatHeard < chat.latest || c.chatSaidUntold) {
            var p = ChatLogPacket()
            p.said = c.chatSaid
            (p.firstSeq, p.messages) = chat.unheard(after: c.chatHeard)
            server.send(p.encode(), to: peer)
            clients[peer]?.chatSaidUntold = false
        }
    }

    /// Someone joined mid-match: they take over a bot, on their own team if it has one to spare.
    private func assignLateJoiner(_ peer: Int) {
        guard var c = clients[peer] else { return }
        let wanted = CharacterRoster.character(id: c.characterId)?.team ?? .attackers
        let taken = { (s: Soldier) in !s.isPlayer && !s.remoteControlled && !s.npc }
        let s: Soldier
        if game.royale != nil {
            // A royale: a bot still standing, in the host's squad if one is left there, then in a squad with other
            // people in it, then the squad with the most still standing. With nobody left to take over, they wait in
            // the lobby for the next match.
            let free = { (s: Soldier) in taken(s) && s.alive && !s.kit.downed }
            let people = Set(game.soldiers.filter { $0.isPlayer || $0.remoteControlled }.map(\.squad))
            var standing: [Int: Int] = [:]
            for t in game.soldiers where t.alive { standing[t.squad, default: 0] += 1 }
            let candidates = game.soldiers.filter(free)
            guard let bot = candidates.first(where: { c.squad > 0 && $0.squad == Int(c.squad) - 1 })
                    ?? candidates.first(where: { $0.squad == game.player?.squad })
                    ?? candidates.first(where: { people.contains($0.squad) })
                    ?? candidates.max(by: { (standing[$0.squad] ?? 0, -$0.id) < (standing[$1.squad] ?? 0, -$1.id) }) else { return }
            s = bot
            c.needsLootSync = true
            c.lootSyncAccum = 1
        } else if let bot = game.soldiers.first(where: { $0.team == wanted && taken($0) }) ?? game.soldiers.first(where: taken) {
            s = bot
        } else {
            // No bot to take over: the match gets one more soldier, on the side they asked for. They start out of
            // it, and come in with the next round, or the next wave in a territory match.
            guard game.soldiers.count < 250 else { return }
            s = Soldier(id: game.soldiers.count, name: c.name, team: wanted, isPlayer: false)
            s.brain = BotBrain(soldier: s)
            s.alive = false
            s.health = 0
            s.pos = (wanted == .attackers ? game.map.attackerSpawns : game.map.defenderSpawns).first ?? .zero
            game.soldiers.append(s)
            game.characterIDs.append(c.characterId)
        }
        s.remoteControlled = true
        s.name = c.name
        s.weaponSkins = Game.cleanSkins(c.skins)
        s.stars = Career.stars(of: c.level)
        s.bandanas = c.bandanas
        if s.team == wanted || game.royale != nil { game.characterIDs[s.id] = c.characterId }
        // In a territory match they are told what the soldier they have taken over had earned and was set to be.
        game.sendProgress(s)
        c.soldier = s.id
        // Old gunfire is of no interest to someone arriving now.
        c.ackEvent = log.nextSeq &- 1
        c.lootSyncFloor = c.ackEvent
        clients[peer] = c
    }

    private func remove(_ peer: Int) {
        guard let c = clients.removeValue(forKey: peer) else { return }
        // Their soldier fights on as a bot so the teams stay even.
        if let id = c.soldier, id < game.soldiers.count {
            let s = game.soldiers[id]
            s.remoteControlled = false
            s.pendingCommands.removeAll()
            s.name = c.name + " (bot)"
            s.brain?.reset()
        }
    }

    /// After the game's update: tells everyone what the world looks like now.
    func flush(dt: Float) {
        lobbyAccum += dt
        if lobbyAccum >= (started ? 1 : 0.25) {
            lobbyAccum = 0
            sendLobby()
        }
        chatAccum += dt
        if chatAccum >= 0.1 {
            chatAccum = 0
            sendChat()
        }
        guard started else { return }
        weaponsAccum += dt
        if weaponsAccum >= 0.2 || game.worldWeaponRevision != lastWeaponRevision {
            weaponsAccum = 0
            lastWeaponRevision = game.worldWeaponRevision
            var packet = WeaponsPacket()
            packet.revision = game.worldWeaponRevision
            packet.items = game.worldWeapons.map { .init(id: $0.id, kind: UInt8($0.kind.rawValue), pos: $0.pos, yaw: $0.yaw, mods: $0.mods.packed) }
            let data = packet.encode()
            for (peer, c) in clients where c.soldier != nil { server.send(data, to: peer) }
        }
        sendLootSyncs(dt: dt)
        snapshotAccum += dt
        guard snapshotAccum >= NetHost.snapshotInterval else { return }
        snapshotAccum = 0
        tick += 1
        let states = game.soldiers.map { $0.netState(outfit: game.characterIDs[$0.id]) }
        var base = SnapshotPacket()
        base.tick = tick
        base.hostTime = UInt32(truncatingIfNeeded: Int((CACurrentMediaTime() - clockStart) * 1000))
        game.noteForRewind(ms: Double(base.hostTime))
        base.matchId = matchId
        base.totalSoldiers = UInt8(states.count)
        base.map = UInt8(MapID.allCases.firstIndex(of: game.map.id) ?? 0)
        game.fillNetState(&base)
        base.royale = game.royaleNet()
        let royale = base.royale != nil
        // A Mech Royale with everyone in a mech has more of them than one Wi-Fi frame holds. Then the first part takes
        // what it has room for (the player's own first: it is what their Mac plays their input on from), with every
        // mech's number, and the rest go in parts of their own (`moreMechs`) after the soldiers.
        let allMechs = base.royale?.mechs ?? []
        let mechSizes = allMechs.map(\.encodedSize)
        let spreadMechs = mechSizes.reduce(0, +) > NetHost.firstPartMechs
        if spreadMechs {
            base.royale?.roster = allMechs.map(\.id)
            base.royale?.mechs = []
        }
        // What each part carries besides soldiers and events: the header, the royale's state (with the mechs and suits
        // in the first part only) and, in the player's own part, how they move. The soldiers get what is left of one
        // Wi-Fi frame, or less.
        var probe = base
        probe.yourMotion = Motion()
        let fixedFirst = probe.encode().count
        // The parts after the first: the royale's state went in that (`royaleAhead`), and the player's own movement goes
        // with their own soldier, which is in the first part when not everyone is sent.
        probe.royale = nil
        probe.royaleAhead = base.royale != nil
        let fixedRest = probe.encode().count
        probe.yourMotion = nil
        let fixedBare = probe.encode().count
        for (peer, c) in clients where c.hasSaidHello {
            guard let id = c.soldier else { continue }
            // Names can change mid-match. Until a client confirms it has everyone, it gets full snapshots.
            // Who goes to them this time (`SnapshotThinning`): everyone in a full one. When the number of soldiers
            // changes, their Mac starts again and needs everyone's names, so it gets full ones for half a second.
            if c.sentTick.count != states.count {
                clients[peer]?.sentTick = Array(repeating: 0, count: states.count)
                clients[peer]?.sentLife = Array(repeating: 255, count: states.count)
                clients[peer]?.fullUntil = tick &+ 15
            }
            let full = c.ackSnapshot == 0 || tick % SnapshotThinning.fullEvery == 0 || Int32(bitPattern: (clients[peer]?.fullUntil ?? 0) &- tick) > 0
            let sent = clients[peer]?.sentTick ?? [], lives = clients[peer]?.sentLife ?? []
            var chosen = Array(states.indices)
            if !full, SnapshotThinning.on, id < game.soldiers.count {
                let me = game.soldiers[id]
                let eyes = SnapshotThinning.eyes(of: me, game: game)
                let look: float3? = me.alive ? viewForward(yaw: me.yaw, pitch: me.pitch) : nil
                chosen = states.indices.filter { j in
                    j >= game.soldiers.count || sent[j] == 0 || lives[j] != SnapshotThinning.life(states[j])
                        || SnapshotThinning.due(j, every: SnapshotThinning.every(game.soldiers[j], to: me, eyes: eyes, look: look, game: game), tick: tick)
                }
            }
            let sparse = chosen.count != states.count
            // Their own soldier first, with how they move, so the parts after carry neither.
            if sparse, let k = chosen.firstIndex(of: id) { chosen.insert(chosen.remove(at: k), at: 0) }
            for j in chosen {
                clients[peer]?.sentTick[j] = tick
                clients[peer]?.sentLife[j] = SnapshotThinning.life(states[j])
            }
            var mechOrder = Array(allMechs.indices)
            if spreadMechs, id < game.soldiers.count, let own = game.mech(piloting: game.soldiers[id]),
               let k = allMechs.firstIndex(where: { Int($0.id) == own.id & 255 }) {
                mechOrder.remove(at: k)
                mechOrder.insert(k, at: 0)
            }
            var mechIndex = 0
            /// The next of the mechs, up to `limit` bytes (at least one).
            func nextMechs(_ limit: Int) -> (list: [MechNet], bytes: Int) {
                var list: [MechNet] = [], bytes = 0
                while mechIndex < mechOrder.count {
                    let k = mechOrder[mechIndex]
                    if bytes + mechSizes[k] > limit && !list.isEmpty { break }
                    list.append(allMechs[k])
                    bytes += mechSizes[k]
                    mechIndex += 1
                }
                return (list, bytes)
            }
            let firstMechs = spreadMechs ? nextMechs(NetHost.firstPartMechs) : (list: [MechNet](), bytes: 0)
            var index = 0
            var first = true
            var traceParts = 0, traceBytes = 0
            defer {
                if NetHost.traceSnapshots && tick % 150 == 7 {
                    print("snap tick \(tick) full \(full): \(chosen.count) of \(states.count) soldiers (\(game.soldiers.filter { $0.kit.aboard }.count) aboard, \(game.soldiers.filter { !$0.alive }.count) dead), \(traceParts) parts, \(traceBytes) bytes; fixed \(fixedFirst)/\(fixedRest)/\(fixedBare)")
                }
            }
            repeat {
                var p = base
                if !first {
                    p.royale = nil
                    p.royaleAhead = base.royale != nil
                } else if spreadMechs {
                    p.royale?.mechs = firstMechs.list
                }
                p.you = UInt8(id)
                // What has been played, not what has arrived: the rest is still theirs to predict.
                p.ackCommand = id < game.soldiers.count ? Swift.min(game.soldiers[id].appliedCommand, c.lastCommand) : c.lastCommand
                p.full = full
                p.firstSoldier = sparse ? 0 : UInt8(index)
                // The first packet leaves room for events; the rest are all soldiers.
                // Each part also carries the royale's state and, in the player's own part, all of how they move.
                // In a royale, with events piling up (a landing rush: a hundred people taking loot off every floor while
                // they shoot), the first packet gives most of its room to them and the soldiers go in the next ones.
                let backlog = first && royale ? log.unacknowledged(after: c.ackEvent).events.count : 0
                // (Their own soldier, and their movement, are in a later part only when the first had no room for them.)
                let carriesYou = !sparse || (index < chosen.count && chosen[index] == id)
                let room = NetConfig.maxPacket - (first ? fixedFirst + firstMechs.bytes : carriesYou ? fixedRest : fixedBare)
                let budget = Swift.min(royale ? (first ? (backlog > 24 ? 120 : 450) : 1250) : (first ? 600 : 1250), room)
                var size = 0
                var chunk: [SoldierState] = []
                var whose: [UInt8] = []
                while index < chosen.count {
                    let j = chosen[index]
                    let cost = states[j].encodedSize(full: full) + (sparse ? 1 : 0)
                    // At least one soldier a part, but the first may have no room for any beside the mechs.
                    if size + cost > budget && (!chunk.isEmpty || (first && room < cost)) { break }
                    chunk.append(states[j])
                    whose.append(UInt8(j))
                    size += cost
                    index += 1
                }
                p.soldiers = chunk
                if sparse {
                    p.indices = whose
                    p.sparseLast = index >= chosen.count
                }
                if whose.contains(UInt8(truncatingIfNeeded: id)) && id < game.soldiers.count {
                    p.yourMotion = game.soldiers[id].motion
                }
                if first {
                    let (firstSeq, events) = log.unacknowledged(after: c.ackEvent)
                    p.firstEvent = firstSeq
                    // Pings only for the player's own side (`Comms.swift`).
                    p.events = game.commsFiltered(Array(events), for: id)
                }
                let data = p.encode()
                traceParts += 1
                traceBytes += data.count
                server.send(data, to: peer)
                first = false
            } while index < chosen.count
            // The mechs the first part had no room for, in parts with no soldiers (so none is the tick's last part).
            while mechIndex < mechOrder.count {
                var p = base
                p.royale = nil
                p.royaleAhead = true
                p.you = UInt8(id)
                p.ackCommand = id < game.soldiers.count ? Swift.min(game.soldiers[id].appliedCommand, c.lastCommand) : c.lastCommand
                p.full = full
                p.firstSoldier = 0
                if sparse {
                    p.indices = []
                    p.sparseLast = false
                }
                p.moreMechs = nextMechs(NetConfig.maxPacket - fixedBare - 1).list
                let data = p.encode()
                traceParts += 1
                traceBytes += data.count
                server.send(data, to: peer)
            }
        }
    }

    /// Twice a second, to each who joined a royale part way and hasn't said they have it: the loot as it is now, up to
    /// the latest event. Sent ahead of the snapshot that carries the events after it.
    private func sendLootSyncs(dt: Float) {
        guard let r = game.royale else { return }
        var packets: [Data]?
        let seq = log.nextSeq &- 1
        for (peer, c) in clients where c.needsLootSync && c.soldier != nil {
            clients[peer]?.lootSyncAccum += dt
            guard (clients[peer]?.lootSyncAccum ?? 0) >= 0.5 else { continue }
            clients[peer]?.lootSyncAccum = 0
            if packets == nil {
                let items = r.changedLoot.map { i -> LootSyncPacket.Item in
                    let it = r.loot[i]
                    return .init(index: UInt32(i), type: UInt8(it.type.rawValue), gun: UInt8(it.gun.rawValue), count: UInt16(clamping: it.count), taken: it.taken, pos: it.pos,
                                 mods: it.mods.packed, box: Int32(clamping: it.box))
                }
                // And what has been destroyed: cars blown up, holes in walls.
                let destroyed = game.destructionRecords
                packets = LootSyncPacket.parts(matchId: matchId, seq: seq, items: items, wrecks: destroyed.wrecks, holes: destroyed.holes,
                                               buildings: game.collapseRecords, doors: game.doorRecords, glass: game.glassRecords).map { $0.encode() }
            }
            for data in packets ?? [] { server.send(data, to: peer) }
        }
    }

    /// Whether someone is still being sent the royale's loot. For tests.
    func syncingLoot(_ peer: Int) -> Bool { clients[peer]?.needsLootSync ?? false }
    var peers: [Int] { clients.keys.sorted() }

    /// For tests: what a packet delayed on the network looks like when it finally arrives.
    func sendLatePacketsForTest(matchId old: UInt16, started wasStarted: Bool) {
        for (peer, c) in clients where c.hasSaidHello {
            var l = LobbyPacket()
            l.hostName = hostName
            l.started = wasStarted
            l.matchId = old
            l.pointsToWin = UInt8(clamping: game.settings.pointsToWin)
            l.players = lobbyPlayers
            server.send(l.encode(), to: peer)
            var p = SnapshotPacket()
            p.tick = tick
            p.matchId = old
            p.full = true
            p.you = UInt8(c.soldier ?? 0)
            p.soldiers = game.soldiers.map { $0.netState(outfit: game.characterIDs[$0.id]) }
            p.totalSoldiers = UInt8(p.soldiers.count)
            server.send(p.encode(), to: peer)
        }
    }

    private func sendLobby() {
        let players = lobbyPlayers
        for (peer, c) in clients where c.hasSaidHello {
            var l = LobbyPacket()
            l.hostName = hostName
            l.started = started
            l.matchId = matchId
            l.mapIndex = UInt8(MapID.allCases.firstIndex(of: game.map.id) ?? 0)
            l.randomMap = game.settings.randomMap
            l.weather = game.map.weather?.rawValue ?? 0
            l.weatherPick = game.settings.weather
            l.pointsToWin = UInt8(clamping: game.settings.pointsToWin)
            l.teamAllowance = UInt8(clamping: game.settings.teamAllowance)
            l.underdog = game.settings.underdogBonus
            l.lastResult = lastResult
            l.lastWinner = lastWinner
            // (In Mech Killstreak, how many squads.)
            l.botsAttackers = UInt8(clamping: game.killstreakMode ? game.settings.killstreakSquads
                : game.downpourMode ? game.settings.downpourSide
                : game.settings.map.isRoyale ? game.settings.royaleBots : game.settings.bots[0].count)
            l.botsDefenders = UInt8(game.settings.bots[1].count)
            l.squadSize = UInt8(clamping: game.zombieMode ? game.settings.zombieSquad : game.downpourMode ? game.settings.downpourSide : game.settings.royaleSquadSize)
            l.gameMaster = gameMaster
            l.loading = loadingNext != nil
            l.nextTitle = loadingNext?.title ?? ""
            l.nextDetail = loadingNext?.detail ?? ""
            l.players = players
            let keys = clients.keys.sorted().filter { clients[$0]!.hasSaidHello }
            l.yourIndex = UInt8((keys.firstIndex(of: peer) ?? 0) + 1)
            _ = c
            server.send(l.encode(), to: peer)
        }
    }

    func stop() {
        // A goodbye can be lost like any packet, so it goes out a few times before the socket closes.
        let bye = ByteWriter(kind: .bye).data
        for _ in 0..<3 {
            for peer in clients.keys { server.send(bye, to: peer) }
        }
        server.stop(after: 0.25)
        game.onNetEvent = nil
    }
}

/// Runs on a joining player's machine: sends their input, shows the host's world, and predicts their own
/// movement so it feels immediate.
final class NetGameClient {
    enum State: Equatable {
        case connecting
        case lobby
        case playing
        case disconnected(String)
    }

    private struct Pending {
        var net: NetCommand
        var cmd: UserCmd
    }

    private let client: NetClient
    private unowned let game: Game
    private(set) var state = State.connecting
    private(set) var lobby = LobbyPacket()
    var name: String
    var characterId: String {
        didSet { if characterId != oldValue { choiceTime = CACurrentMediaTime() } }
    }
    /// The map they'd like, as a `MapPick` code. The host sees it but isn't bound by it.
    var nomination: UInt8 = 0
    /// The battle royale squad this player asked for, from 1, or 0 for any.
    var squad: UInt8 = 0
    /// What this player plays with (`InputDevice`), for the lobby's list.
    var input: UInt8 = 0
    private var choiceTime: Double = 0
    /// The newest match the host has told us about, and the one we know has finished.
    private var matchSeen: UInt16 = 0
    private var matchFinished: UInt16?
    /// Said, but not yet confirmed by the host.
    private var chatOutbox: [(seq: UInt32, text: String)] = []
    private var chatNextSeq: UInt32 = 1
    private var chatHeard: UInt32 = 0
    private var chatToConfirm = false
    private var chatAccum: Float = 0
    /// Plays the match by itself (used only by automated tests).
    var autopilot = false
    /// The host is on a different map: it must be loaded before play.
    var onMapChange: ((MapID) -> Void)?
    /// The host's map is under other weather (nil: its own light).
    var onWeatherChange: ((Weather?) -> Void)?

    private var lastHeard = CACurrentMediaTime()
    private var helloAccum: Float = 1
    private var nextSeq: UInt32 = 1
    private var pending: [Pending] = []
    private var known: [SoldierState] = []
    /// When on the host's clock (s) each of `known` was last heard of: not everyone is in every snapshot.
    private var knownAt: [Double] = []
    private var ackEvent: UInt32 = 0
    private var lastTick: UInt32 = 0
    /// This player's level and the finishes on their guns, for the host to pass on.
    var level: UInt16 = 1
    var skins: [UInt8] = []
    var bandanas: UInt8 = 0
    /// What the host's build is, and the fetching of it if the player wants it.
    let update = UpdateClient()
    /// Recent snapshots of everyone, each with the host's time for it.
    private var history: [(time: Double, soldiers: [SoldierState])] = []
    /// The host's clock as heard here, and how far behind it the others are shown.
    private(set) var playback = PlaybackClock()
    /// The moment on the host's clock (s) everyone else was last drawn at, which the player's commands tell the host so
    /// their shots are tested against what they saw (`LagCompensation.swift`).
    private var shownAt: Double = 0
    private var round: UInt16 = 0
    private var haveRoster = false
    private var you = -1
    private var identitiesSeen = Set<Int>()
    private var lastWeaponRevision: UInt32 = 0
    /// The match and seed the royale here was built for.
    private var royaleBuilt: (match: UInt16, seed: UInt64)?
    /// Joined a royale part way: the parts of the host's loot catch-up so far (by its event number), and the latest
    /// taken in whole, which goes back to the host so it can stop sending.
    private var lootSyncSeq: UInt32 = 0
    private var lootSyncParts: [UInt8: LootSyncPacket] = [:]
    private(set) var lootSynced: UInt32 = 0

    // Statistics for tests and the network display
    private(set) var snapshotsReceived = 0
    private(set) var correctionTotal: Float = 0
    private(set) var correctionCount = 0
    private(set) var largestCorrection: Float = 0
    /// The same for the player's own mech.
    private(set) var mechCorrectionTotal: Float = 0
    private(set) var mechCorrectionCount = 0
    private(set) var largestMechCorrection: Float = 0
    var averageMechCorrection: Float { mechCorrectionCount > 0 ? mechCorrectionTotal / Float(mechCorrectionCount) : 0 }
    /// The tick the player's own mech was last put where the host has it, and whether Jump was held as of the last
    /// command the host had played.
    private var mechReconciled: UInt32 = 0
    private var ackedJump = false

    static let timeout: Double = 5
    static var traceCorrections = ProcessInfo.processInfo.environment["NR_CORR"] != nil
    /// Other soldiers are drawn this far in the past, so there are always two snapshots to blend between.

    init(client: NetClient, game: Game, name: String, characterId: String) {
        self.client = client
        self.game = game
        self.name = name
        self.characterId = characterId
    }

    func start() {
        client.start()
    }

    /// One frame. `cmd` is this frame's input, or nil outside a match.
    func tick(dt: Float, cmd: UserCmd?) {
        let now = CACurrentMediaTime()
        for data in client.drain() { handle(data, now: now) }
        if case .disconnected = state { return }
        update.tick(now: now) { [client] in client.send($0) }
        // While an update is being fetched or checked there is no game to hear from, and none to say hello to.
        if update.isBusy || update.state == .ready {
            lastHeard = now
            return
        }

        if now - lastHeard > NetGameClient.timeout {
            state = .disconnected(haveRoster ? "Lost contact with the host." : "Couldn't reach that game.")
            return
        }
        if let failure = client.failure {
            state = .disconnected("Connection failed: \(failure)")
            return
        }
        helloAccum += dt
        if helloAccum >= 0.5 {
            helloAccum = 0
            client.send(HelloPacket(name: name, characterId: characterId, nomination: nomination, level: level, skins: skins, bandanas: bandanas, squad: squad,
                                    input: input).encode())
        }
        if state != .connecting { sendChat(dt: dt) }
        guard state == .playing, haveRoster else { return }

        var input = cmd
        if autopilot, let s = game.player, let brain = s.brain {
            input = brain.think(game: game, dt: dt)
        }
        game.clientStep(dt: dt)
        playback.advance(dt: Double(dt))
        // What the player is aiming at is what the last frame drew.
        let seen = shownAt
        interpolateOthers(now: now)

        if let c = input {
            var cc = c
            var net = NetCommand(c, dt: dt, seq: nextSeq)
            net.view = seen > 0 ? UInt32(clamping: Int((seen * 1000).rounded())) : 0
            nextSeq &+= 1
            net.buy = UInt8(game.pendingBuy)
            game.pendingBuy = 0
            game.clientPredict(&cc, dt: dt)
            pending.append(Pending(net: net, cmd: cc))
        }
        var packet = InputPacket()
        packet.ackEvent = ackEvent
        // Only once the whole roster has arrived, so the host keeps sending names until then.
        packet.ackSnapshot = haveRoster ? lastTick : 0
        packet.lootSynced = lootSynced
        // Sending the unacknowledged commands every time means a lost packet costs nothing.
        packet.commands = pending.prefix(40).map(\.net)
        client.send(packet.encode())
    }

    /// Goes to the host, which sends it back to everyone including this player.
    func say(_ text: String) {
        guard let clean = ChatLine.clean(text), chatOutbox.count < 16 else { return }
        chatOutbox.append((chatNextSeq, clean))
        chatNextSeq += 1
        chatAccum = 1
    }

    private func sendChat(dt: Float) {
        chatAccum += dt
        guard chatAccum >= 0.1 else { return }
        chatAccum = 0
        if chatOutbox.isEmpty {
            if chatToConfirm { client.send(ChatSayPacket(heard: chatHeard).encode()) }
        } else {
            for m in chatOutbox.prefix(4) {
                client.send(ChatSayPacket(seq: m.seq, heard: chatHeard, text: m.text).encode())
            }
        }
        chatToConfirm = false
    }

    private func handle(_ data: Data, now: Double) {
        var r = ByteReader(data)
        guard let kind = r.header() else {
            // Not the game: the host saying what build it is, or part of an update from it.
            if UpdateWire.open(data) != nil {
                lastHeard = now
                update.handle(data, now: now)
            }
            return
        }
        switch kind {
        case .chatLog:
            guard let log = ChatLogPacket(&r) else { return }
            lastHeard = now
            chatOutbox.removeAll { $0.seq <= log.said }
            for (i, m) in log.messages.enumerated() {
                let seq = log.firstSeq + UInt32(i)
                guard seq > chatHeard else { continue }
                chatHeard = seq
                game.addChat(name: m.name, team: Team(rawValue: Int(m.team)) ?? .attackers, text: m.text)
            }
            // Even if we already had them: our last confirmation must have been lost.
            if !log.messages.isEmpty { chatToConfirm = true }
        case .lobby:
            guard let l = LobbyPacket(&r) else { return }
            lastHeard = now
            // Out of order, from before the match we're already in.
            guard l.matchId >= matchSeen else { return }
            enterMatch(l.matchId)
            lobby = l
            game.settings.pointsToWin = Int(l.pointsToWin)
            game.settings.underdogBonus = l.underdog
            if !l.started {
                matchFinished = l.matchId
                if state == .playing {
                    resetForLobby()
                    state = .lobby
                }
                // The host said no to the last choice, and has had time to hear it.
                if Int(l.yourIndex) < l.players.count, now - choiceTime > 1.5 {
                    characterId = l.players[Int(l.yourIndex)].characterId
                }
            }
            if Int(l.mapIndex) < MapID.allCases.count, MapID.allCases[Int(l.mapIndex)] != game.map.id {
                onMapChange?(MapID.allCases[Int(l.mapIndex)])
            }
            // The host's weather, once on the host's map.
            let weather = Weather(rawValue: l.weather)
            if Weather.applies(to: game.map.id), weather != game.map.weather { onWeatherChange?(weather) }
            if state == .connecting { state = .lobby }
        case .snapshot:
            guard let s = SnapshotPacket(&r, previous: known) else { return }
            lastHeard = now
            apply(s, now: now)
        case .bye:
            state = .disconnected("The host left the game.")
        case .weapons:
            guard let w = WeaponsPacket(&r), w.revision >= lastWeaponRevision else { return }
            lastWeaponRevision = w.revision
            game.applyNetWeapons(w)
        case .voice:
            guard let p = VoicePacket(&r) else { return }
            onVoice?(p)
        case .lootSync:
            guard let p = LootSyncPacket(&r) else { return }
            lastHeard = now
            takeLootSync(p)
        case .hello, .input, .chatSay, .none:
            break
        }
    }

    /// Someone on this player's team said something (or anyone, in the lobby).
    var onVoice: ((VoicePacket) -> Void)?

    func sendVoice(_ packet: VoicePacket) {
        client.send(packet.encode())
    }

    /// Forgets the previous match when a newer one is announced.
    private func enterMatch(_ id: UInt16) {
        guard id > matchSeen else { return }
        matchSeen = id
        if haveRoster { resetForLobby() }
    }

    private func resetForLobby() {
        haveRoster = false
        known.removeAll()
        identitiesSeen.removeAll()
        history.removeAll()
        pending.removeAll()
        round = 0
        lastTick = 0
        lastWeaponRevision = 0
        nomination = 0
        royaleBuilt = nil
        lootSyncSeq = 0
        lootSyncParts.removeAll()
        lootSynced = 0
    }

    /// A part of the loot as the host has it now. Once every part of one catch-up is here it replaces what the seed
    /// built, unless events newer than it have already been taken in (then the next one will do).
    private func takeLootSync(_ p: LootSyncPacket) {
        guard p.matchId == matchSeen, royaleBuilt?.match == p.matchId, let r = game.royale else { return }
        if p.seq != lootSyncSeq {
            lootSyncSeq = p.seq
            lootSyncParts.removeAll()
        }
        lootSyncParts[p.part] = p
        guard lootSyncParts.count == Int(p.parts), p.seq >= ackEvent || p.seq == lootSynced else { return }
        if p.seq != lootSynced {
            // What had been destroyed before this player came: the same cars wrecked, the same holes.
            let parts = (0..<p.parts).compactMap { lootSyncParts[$0] }
            game.applyDestruction(wrecks: parts.flatMap(\.wrecks), holes: parts.flatMap(\.holes))
            // And what of the buildings had come down, lying as it lies (the loot that fell with it after).
            game.applyCollapseRecords(parts.flatMap(\.buildings))
            game.applyDoorRecords(parts.flatMap(\.doors))
            game.applyGlassRecords(parts.flatMap(\.glass))
            let items = parts.flatMap(\.items).sorted { $0.index < $1.index }
            for it in items {
                guard let type = LootType(rawValue: Int(it.type)) else { continue }
                let item = LootItem(type: type, gun: WeaponKind(rawValue: Int(it.gun)) ?? .pistol, mods: GunMods(packed: it.mods), count: Int(it.count), pos: it.pos, taken: it.taken,
                                    box: Int(it.box))
                let i = Int(it.index)
                if i < r.loot.count {
                    r.loot[i] = item
                } else {
                    // Nothing goes missing in between: they come in order. Should one have, it is left empty.
                    while r.loot.count < i { r.addLoot(LootItem(type: type, count: 0, pos: it.pos, taken: true)) }
                    r.addLoot(item)
                }
            }
            ackEvent = Swift.max(ackEvent, p.seq)
        }
        lootSynced = p.seq
    }

    /// Can this player move to `team`, as far as they can tell? The host has the last word.
    func canChoose(_ team: Team) -> Bool {
        let i = Int(lobby.yourIndex)
        if i < lobby.players.count, CharacterRoster.character(id: lobby.players[i].characterId)?.team == team { return true }
        return MatchSettings.allowsJoining(team, people: LobbyPacket.people(lobby.players, excluding: i), allowance: Int(lobby.teamAllowance))
    }

    private func apply(_ s: SnapshotPacket, now: Double) {
        // Out of order, from a match that's over or has been replaced.
        guard s.matchId >= matchSeen, s.matchId != matchFinished else { return }
        enterMatch(s.matchId)
        snapshotsReceived += 1
        if Int(s.map) < MapID.allCases.count, MapID.allCases[Int(s.map)] != game.map.id {
            onMapChange?(MapID.allCases[Int(s.map)])
        }
        // A royale's loot is built here from the host's seed, before any event changes it.
        if let rn = s.royale {
            if royaleBuilt?.match != s.matchId || royaleBuilt?.seed != rn.seed || game.royale == nil {
                game.buildClientRoyale(rn)
                royaleBuilt = (s.matchId, rn.seed)
            }
        } else if game.royale != nil && !s.royaleAhead {
            game.royale = nil
            royaleBuilt = nil
        }
        // Events in order, once each, even when this snapshot is older than the state we already have.
        for (i, e) in s.events.enumerated() {
            let seq = s.firstEvent &+ UInt32(i)
            if seq > ackEvent {
                game.applyNetEvent(e, you: Int(s.you))
                ackEvent = seq
            }
        }
        // Parts of the same tick share its number; anything older has been overtaken.
        guard s.tick >= lastTick else { return }
        if s.tick > lastTick || history.isEmpty { playback.hear(hostTime: Double(s.hostTime) / 1000, at: now) }
        lastTick = s.tick
        you = Int(s.you)
        if known.count != Int(s.totalSoldiers) {
            known = Array(repeating: SoldierState(), count: Int(s.totalSoldiers))
            identitiesSeen.removeAll()
        }
        if knownAt.count != known.count { knownAt = Array(repeating: 0, count: known.count) }
        for (k, st) in s.soldiers.enumerated() {
            known[s.index(of: k)] = st
            knownAt[s.index(of: k)] = Double(s.hostTime) / 1000
        }
        if s.full {
            for k in s.soldiers.indices { identitiesSeen.insert(s.index(of: k)) }
            // The roster applies once everyone's name has arrived, however many packets that took.
            if identitiesSeen.count == known.count {
                game.applyNetRoster(known, you: you)
                identitiesSeen.removeAll()
                haveRoster = true
                if case .disconnected = state {} else { state = .playing }
            }
        }
        guard haveRoster else { return }

        let newRound = s.roundNumber != round
        if newRound {
            round = s.roundNumber
            game.netRoundReset()
            pending.removeAll()
        }
        // Whether Jump was held as of the last command the host has played: where a replay of the mech's input starts.
        if let last = pending.last(where: { $0.net.seq <= s.ackCommand }) { ackedJump = last.cmd.jump }
        pending.removeAll { $0.net.seq <= s.ackCommand }
        game.applyNetGameState(s)
        if let rn = s.royale {
            game.applyRoyaleNet(rn)
            // The player's own mech, once a tick, from the part that carries the mechs.
            if rn.mechsHere && s.tick != mechReconciled && reconcileMech(rn.mechs) { mechReconciled = s.tick }
        }
        if let more = s.moreMechs, game.royale != nil {
            game.applyMechNet(more, whole: false)
            if s.tick != mechReconciled && reconcileMech(more) { mechReconciled = s.tick }
        }
        let unsure = pending.contains {
            $0.cmd.reload || $0.cmd.selectSlot != nil || $0.cmd.scopeToggle || $0.cmd.drop || $0.cmd.grenade || $0.cmd.flash || $0.cmd.smoke
        }
        for (offset, st) in s.soldiers.enumerated() {
            let i = s.index(of: offset)
            guard i < game.soldiers.count else { continue }
            let had = game.soldiers[i].primary
            game.soldiers[i].applyNetState(st, isYou: i == you, keepWeaponState: i == you && unsure, firstOfRound: newRound)
            // A territory class's magazine follows from its gun and its upgrades. Events come before the state, so
            // progress sent with a new gun was fitted to the old one: worked out again now the gun has changed.
            if game.soldiers[i].primary != had { game.fitMagazine(game.soldiers[i]) }
            if i == you { reconcile(st, motion: s.yourMotion) }
        }
        // The last part of a tick completes the picture other soldiers are blended from.
        if s.isLastPart {
            // Those this one didn't carry (`SnapshotThinning`: the far off, the dead) are carried on at the speed they
            // were going since they were last heard of, so the blend between snapshots moves them evenly.
            let t = Double(s.hostTime) / 1000
            var shown = known
            for j in shown.indices where knownAt[j] < t - 0.001 && shown[j].flags & SoldierState.flagAlive != 0 {
                shown[j].pos += shown[j].vel * Float(Swift.min(t - knownAt[j], 0.5))
            }
            history.append((t, shown))
            if history.count > 24 { history.removeFirst(history.count - 24) }
        }
    }

    /// Takes the host's position for the local soldier, then replays input the host hasn't seen yet.
    private func reconcile(_ st: SoldierState, motion: Motion?) {
        guard let me = game.player, me.alive else { return }
        // Aboard the dropship there's nothing to predict: the player rides the ship, which flies on here by itself.
        if me.kit.aboard, let r = game.royale {
            me.pos = r.shipPos
            me.vel = r.shipDir * r.shipSpeed
            me.visualOffset = .zero
            if let m = motion { me.motion = m }
            return
        }
        // In a mech: it is the mech that moves, and the pilot rides in it. Their own moves here as they steer it
        // (`reconcileMech`), and carries them; Jump held stays as they hold it now, for a double tap's sake.
        if let m = game.mech(piloting: me) {
            me.visualOffset = .zero
            let held = me.motion.jumpHeld
            if let mo = motion { me.motion = mo }
            if game.predictsMech(m) {
                me.motion.jumpHeld = held
            } else {
                me.pos = st.pos
                me.vel = st.vel
            }
            return
        }
        let predicted = me.pos
        let yaw = me.yaw, pitch = me.pitch
        me.pos = st.pos
        me.vel = st.vel
        me.crouch = st.crouch
        me.onGround = st.flags & SoldierState.flagOnGround != 0
        if let m = motion { me.motion = m }
        game.replayingPrediction = true
        for p in pending { game.replayMove(me, cmd: p.cmd, dt: p.net.dt) }
        game.replayingPrediction = false
        me.yaw = yaw
        me.pitch = pitch
        let error = predicted - me.pos
        let size = length(error)
        if NetGameClient.traceCorrections && size > 0.5 {
            print(String(format: "correction %.2f m: state %@ host %@ pending %d vel %.1f pos (%.1f %.1f %.1f)", size, "\(me.moveState)", "\(MoveState(rawValue: st.moveState) ?? .ground)", pending.count, length(me.vel), me.pos.x, me.pos.y, me.pos.z))
        }
        correctionTotal += size
        correctionCount += 1
        largestCorrection = Swift.max(largestCorrection, size)
        // Small corrections melt away; a big one (a teleport or new round) just snaps.
        me.visualOffset = size < 1.5 ? me.visualOffset + error : .zero
    }

    /// The player's own mech: put where the host has it, then the input the host hasn't played yet played on again from
    /// there, as `reconcile` does for them on foot. A small difference is eased away on screen (`Mech.visualOffset`).
    /// Whether the player's own mech was in the list.
    @discardableResult
    private func reconcileMech(_ list: [MechNet]) -> Bool {
        guard let me = game.player, let m = game.mech(piloting: me), game.predictsMech(m),
              let n = list.first(where: { Int($0.id) == m.id & 255 }) else { return false }
        let predicted = m.pos
        let yaw = me.yaw, pitch = me.pitch, scoped = me.scoped
        game.takeHostMovement(m, n)
        me.motion.jumpHeld = ackedJump
        game.replayingPrediction = true
        for p in pending { game.mechPredict(me, m, cmd: p.cmd, dt: p.net.dt) }
        game.replayingPrediction = false
        // Where they look is theirs now, whatever the replay ended on.
        me.yaw = yaw
        me.pitch = pitch
        m.yaw = yaw
        m.pitch = simd_clamp(pitch, -0.95, 0.75)
        me.scoped = scoped
        let error = predicted - m.pos
        let size = length(error)
        mechCorrectionTotal += size
        mechCorrectionCount += 1
        largestMechCorrection = Swift.max(largestMechCorrection, size)
        m.visualOffset = size < 6 ? m.visualOffset + error : .zero
        return true
    }

    /// Puts everyone else where they were at the playhead: between the two snapshots either side of it, or, when the
    /// next one is late, a little past the newest at the speed they were going.
    private func interpolateOthers(now: Double) {
        guard let head = playback.playhead(at: now), let at = PlaybackClock.place(head, among: history.map(\.time)) else { return }
        shownAt = head
        let a = history[at.from], b = history[at.to]
        let t = at.part
        for i in game.soldiers.indices where i != you && i < a.soldiers.count && i < b.soldiers.count {
            let s = game.soldiers[i]
            let p = a.soldiers[i], q = b.soldiers[i]
            // A large jump means a respawn: don't draw them sliding across the map.
            if length(q.pos - p.pos) > 6 {
                s.pos = q.pos
                s.yaw = q.yaw
                s.pitch = q.pitch
            } else {
                s.pos = p.pos + (q.pos - p.pos) * t
                s.yaw = wrapAngle(p.yaw + wrapAngle(q.yaw - p.yaw) * t)
                s.pitch = p.pitch + (q.pitch - p.pitch) * t
                // Past the newest snapshot: carried on as they were going, not left standing until the next arrives.
                if at.past > 0, q.flags & SoldierState.flagAlive != 0 { s.pos += q.vel * at.past }
            }
            s.crouch = p.crouch + (q.crouch - p.crouch) * t
        }
    }

    private func saturating(_ x: Double, _ span: Double) -> Double {
        Swift.min(Swift.max(x / span, 0), 1)
    }

    func stop() {
        // A goodbye can be lost like any packet, so it goes out a few times before the socket closes.
        for _ in 0..<3 { client.send(ByteWriter(kind: .bye).data) }
        client.stop(after: 0.25)
        game.onNetEvent = nil
    }

    var averageCorrection: Float { correctionCount > 0 ? correctionTotal / Float(correctionCount) : 0 }
    var unacknowledgedCommands: Int { pending.count }
}

// MARK: conversions between game and wire types

extension UserCmd {
    init(_ n: NetCommand) {
        self.init()
        let b = NetCommand.Buttons(rawValue: n.buttons)
        forward = n.forwardValue
        strafe = n.strafeValue
        yaw = n.yaw
        pitch = n.pitch
        jump = b.contains(.jump)
        crouch = b.contains(.crouch)
        sprint = b.contains(.walk)
        fire = b.contains(.fire)
        firePressed = fire
        reload = b.contains(.reload)
        use = b.contains(.use)
        scopeToggle = b.contains(.scope)
        drop = b.contains(.drop)
        grenade = b.contains(.grenade)
        impactFuse = b.contains(.impactFuse)
        shoulderView = b.contains(.shoulderView)
        flash = b.contains(.flash)
        smoke = b.contains(.smoke)
        grapple = b.contains(.grapple)
        melee = b.contains(.melee)
        attachment = b.contains(.attachment)
        lightSwitch = b.contains(.lightSwitch)
        katana = b.contains(.katana)
        katanaGuard = b.contains(.katanaGuard)
        roll = b.contains(.rollRight) ? 1 : b.contains(.rollLeft) ? -1 : 0
        selectSlot = n.selectSlot >= 0 ? Int(n.selectSlot) : nil
        heal = n.heal >= 0 ? Int(n.heal) : nil
        inv = n.inv != 0 ? InvAction(code: n.inv) : nil
        ping = n.ping
        view = Double(n.view)
    }
}

extension NetCommand {
    init(_ c: UserCmd, dt: Float, seq: UInt32) {
        self.init()
        self.seq = seq
        self.dt = dt
        // Bots use fractional input, so analogue values are scaled rather than rounded to -1, 0, 1.
        forward = Int8(simd_clamp(c.forward, -1, 1) * 127)
        strafe = Int8(simd_clamp(c.strafe, -1, 1) * 127)
        yaw = c.yaw
        pitch = c.pitch
        var b: Buttons = []
        if c.jump { b.insert(.jump) }
        if c.crouch { b.insert(.crouch) }
        if c.sprint { b.insert(.walk) }
        if c.fire { b.insert(.fire) }
        if c.reload { b.insert(.reload) }
        if c.use { b.insert(.use) }
        if c.scopeToggle { b.insert(.scope) }
        if c.drop { b.insert(.drop) }
        if c.grenade { b.insert(.grenade) }
        if c.impactFuse { b.insert(.impactFuse) }
        if c.shoulderView { b.insert(.shoulderView) }
        if c.flash { b.insert(.flash) }
        if c.smoke { b.insert(.smoke) }
        if c.grapple { b.insert(.grapple) }
        if c.melee { b.insert(.melee) }
        if c.attachment { b.insert(.attachment) }
        if c.lightSwitch { b.insert(.lightSwitch) }
        if c.katana { b.insert(.katana) }
        if c.katanaGuard { b.insert(.katanaGuard) }
        if c.roll < 0 { b.insert(.rollLeft) }
        if c.roll > 0 { b.insert(.rollRight) }
        buttons = b.rawValue
        selectSlot = Int8(c.selectSlot ?? -1)
        heal = Int8(clamping: c.heal ?? -1)
        inv = c.inv?.code ?? 0
        ping = c.ping
    }

    var forwardValue: Float { Float(forward) / 127 }
    var strafeValue: Float { Float(strafe) / 127 }
}

extension Soldier {
    func netState(outfit: String) -> SoldierState {
        var st = SoldierState()
        st.name = name
        st.outfit = outfit
        st.team = UInt8(team.rawValue)
        st.skins = weaponSkins
        st.stars = UInt8(clamping: stars)
        st.bandanas = bandanas
        st.pos = pos
        st.vel = vel
        st.yaw = yaw
        st.pitch = pitch
        st.crouch = crouch
        var f: UInt8 = 0
        if alive { f |= SoldierState.flagAlive }
        if onGround { f |= SoldierState.flagOnGround }
        if scoped { f |= SoldierState.flagScoped }
        if hasBomb { f |= SoldierState.flagBomb }
        if isPlayer || remoteControlled { f |= SoldierState.flagHuman }
        if !hasSidearm { f |= SoldierState.flagNoSidearm }
        if grenadeInHand == 1 || grenadeInHand == 3 { f |= SoldierState.flagFragInHand }
        if grenadeInHand == 2 || grenadeInHand == 3 { f |= SoldierState.flagFlashInHand }
        st.flags = f
        st.health = health
        st.armor = armor
        st.money = UInt16(clamping: money)
        st.kills = UInt16(clamping: kills)
        st.deaths = UInt16(clamping: deaths)
        // The top bit: the charge in hand (`ChargeInHand.swift`).
        st.slot = UInt8(slot) | (holdingCharge ? SoldierState.slotCharge : 0)
        st.primary = primary.map { Int8($0.rawValue) } ?? -1
        st.sidearm = Int8(sidearm.rawValue)
        st.mag0 = UInt8(clamping: mag[0])
        st.mag1 = UInt8(clamping: mag[1])
        st.reserve0 = UInt16(clamping: reserve[0])
        st.reserve1 = UInt16(clamping: reserve[1])
        st.reloadT = reloadT
        st.drawT = drawT
        st.plantT = plantT
        st.defuseT = defuseT
        st.mods0 = mods[0].packed
        st.mods1 = mods[1].packed
        st.launcher = launcher.map { Int8($0.rawValue) } ?? -1
        st.mag2 = UInt8(clamping: mag[2])
        st.throwT = throwT
        st.squad = UInt8(clamping: squad)
        st.moveState = motion.state.rawValue
        var mb: UInt8 = 0
        if motion.sprinting { mb |= SoldierState.moveSprinting }
        if motion.launching { mb |= SoldierState.moveLaunching }
        if motion.climbing { mb |= SoldierState.moveClimbing }
        if kit.aboard { mb |= SoldierState.moveAboard }
        if kit.downed { mb |= SoldierState.moveDowned }
        if holdingKnife { mb |= SoldierState.moveKnife }
        if katana.drawn { mb |= SoldierState.moveKatana }
        if katana.guarding { mb |= SoldierState.moveKatanaGuard }
        st.moveBits = mb
        st.bleed = UInt8(simd_clamp(kit.bleed, 0, 100).rounded(.up))
        st.revive = UInt8(simd_clamp(kit.reviveT / Royale.reviveTime, 0, 1) * 255)
        st.reviver = kit.reviver >= 0 ? UInt8(clamping: kit.reviver) : 255
        st.mantleT = motion.mantleT
        st.mantleTime = motion.mantleTime
        st.mantleToY = motion.mantleTo.y
        st.eyeDrop = motion.eyeDrop
        st.bag = kit.bag.stacks
        st.picks = UInt8(healPick.rawValue & 3) | UInt8(explosivePick.rawValue & 7) << 2
        st.plate = UInt8(clamping: kit.plate)
        st.shield = kit.shield
        st.using = Int8(kit.using?.rawValue ?? -1)
        st.useT = kit.useT
        st.placement = UInt8(clamping: kit.placement)
        if kit.suit {
            var b = SoldierState.suitWorn
            if motion.hook == .flying { b |= SoldierState.suitHookFlying }
            if motion.hook == .holding { b |= SoldierState.suitHookHolding }
            if motion.airJumps > 0 { b |= SoldierState.suitAirJumped }
            if motion.boostT < 0.3 { b |= SoldierState.suitBoosting }
            if motion.hookRide > 0 { b |= SoldierState.suitRiding }
            st.suit = b
            // On a mech the point is in the mech's own frame, and the mech says where that is.
            st.hook = motion.hookAt
            st.hookMech = motion.hookMech >= 0 ? UInt8(motion.hookMech & 255) : 255
            st.grappleCool = UInt8(clamping: Int((motion.grappleCool * 10).rounded(.up)))
            st.suitRockets = UInt8(clamping: suitGuns.rockets)
            st.rocketReload = UInt8(clamping: Int((suitGuns.rocketReload * 50).rounded(.up)))
            st.suitShield = UInt8(clamping: Int(suitGuns.shield.rounded(.up)))
            st.suitBattery = UInt8(clamping: Int((suitGuns.battery * 255).rounded(.up)))
        }
        if zombieMind.swinging { st.suit |= SoldierState.zombieSwinging }
        st.tags = kit.tags.map { UInt8(clamping: $0) }
        return st
    }

    /// Takes the host's word for everything except what the local player is predicting.
    func applyNetState(_ st: SoldierState, isYou: Bool, keepWeaponState: Bool, firstOfRound: Bool) {
        let wasAlive = alive
        alive = st.flags & SoldierState.flagAlive != 0
        if alive && !wasAlive {
            anim.reset()
            melee = MeleeState()
            pos = st.pos
        }
        hasBomb = st.flags & SoldierState.flagBomb != 0
        health = st.health
        armor = st.armor
        money = Int(st.money)
        kills = Int(st.kills)
        deaths = Int(st.deaths)
        primary = st.primary >= 0 ? WeaponKind(rawValue: Int(st.primary)) : nil
        sidearm = WeaponKind(rawValue: Int(st.sidearm)) ?? .pistol
        hasSidearm = st.flags & SoldierState.flagNoSidearm == 0
        launcher = st.launcher >= 0 ? WeaponKind(rawValue: Int(st.launcher)) : nil
        mag = [Int(st.mag0), Int(st.mag1), Int(st.mag2)]
        reserve = [Int(st.reserve0), Int(st.reserve1), 0]
        plantT = st.plantT
        defuseT = st.defuseT
        mods = [GunMods(packed: st.mods0), GunMods(packed: st.mods1), GunMods()]
        let inHand: UInt8 = (st.flags & SoldierState.flagFragInHand != 0 ? 1 : 0) | (st.flags & SoldierState.flagFlashInHand != 0 ? 2 : 0)
        if !isYou {
            onGround = st.flags & SoldierState.flagOnGround != 0
            vel = st.vel
            slot = Int(st.slot & ~SoldierState.slotCharge)
            holdingCharge = st.slot & SoldierState.slotCharge != 0
            grenadeInHand = inHand
            scoped = st.flags & SoldierState.flagScoped != 0
            reloadT = st.reloadT
            drawT = st.drawT
            throwT = st.throwT
            // What they are throwing, for the picture: the one in their hand (`Presenter.inHand`).
            if throwT > 0, let k = GrenadeKind(rawValue: inHand) { throwing = k }
        } else if !keepWeaponState {
            slot = Int(st.slot & ~SoldierState.slotCharge)
            holdingCharge = st.slot & SoldierState.slotCharge != 0
            grenadeInHand = inHand
            scoped = st.flags & SoldierState.flagScoped != 0
            reloadT = st.reloadT
            drawT = st.drawT
            throwT = st.throwT
        }
        // Royale: the kit is the host's, and so is how the others are moving. The player's own movement is
        // reconciled separately, from the whole of it.
        squad = Int(st.squad)
        // The inventory is the host's (rounds without end stay as this Mac knows them: the map's own people, while they
        // live; the host empties the kit of one who falls).
        let endless = kit.bag.endless
        kit.bag = Bag(stacks: st.bag)
        kit.bag.endless = endless && alive
        // The player's own picks are theirs: the host hears of them (`InvAction.pick`).
        if !isYou {
            healPick = Consumable(rawValue: Int(st.picks & 3)) ?? .patch
            explosivePick = Explosive(rawValue: Int(st.picks >> 2) & 7) ?? .frag
        }
        kit.plate = Int(st.plate)
        kit.shield = st.shield
        kit.using = st.using >= 0 ? Consumable(rawValue: Int(st.using)) : nil
        kit.useT = st.useT
        kit.placement = Int(st.placement)
        kit.aboard = st.moveBits & SoldierState.moveAboard != 0
        holdingKnife = st.moveBits & SoldierState.moveKnife != 0
        // The katana out or away, as the host has it (the swing itself comes as its own event).
        let katanaOut = st.moveBits & SoldierState.moveKatana != 0
        if katanaOut != katana.drawn && katana.strike == nil {
            katana.drawn = katanaOut
            katana.drawT = Katana.drawTime
        }
        katana.guarding = st.moveBits & SoldierState.moveKatanaGuard != 0
        let wasDowned = kit.downed
        kit.downed = st.moveBits & SoldierState.moveDowned != 0
        // Just knocked: crouch counts as held, so the prediction doesn't take it as a press and slide.
        if kit.downed && !wasDowned { motion.crouchHeld = true }
        kit.bleed = Float(st.bleed)
        kit.tags = st.tags.map(Int.init)
        kit.reviveT = Float(st.revive) / 255 * Royale.reviveTime
        kit.reviver = st.reviver == 255 ? -1 : Int(st.reviver)
        // The anti-mech suit: worn or not, its guns (the player's own as the host counts them, unless they have just
        // fired or reloaded and the host hasn't heard yet), and how the others' grapples and thrusters look.
        kit.suit = st.suit & SoldierState.suitWorn != 0
        zombieMind.swinging = st.suit & SoldierState.zombieSwinging != 0
        if kit.suit {
            if !isYou || !keepWeaponState {
                suitGuns.rockets = Int(st.suitRockets)
                suitGuns.rocketReload = Float(st.rocketReload) / 50
            }
            // The shield and the battery are the host's to count, for the player too.
            suitGuns.shield = Float(st.suitShield)
            suitGuns.battery = Float(st.suitBattery) / 255
            if !isYou {
                let b = st.suit
                motion.hook = b & SoldierState.suitHookFlying != 0 ? .flying : b & SoldierState.suitHookHolding != 0 ? .holding : .none
                motion.hookAt = st.hook
                motion.hookMech = st.hookMech == 255 ? -1 : Int(st.hookMech)
                motion.hookRide = b & SoldierState.suitRiding != 0 ? Swift.max(motion.hookRide, 0.01) : 0
                motion.airJumps = b & SoldierState.suitAirJumped != 0 ? 1 : 0
                if b & SoldierState.suitBoosting != 0 && motion.boostT > 0.3 { motion.boostT = 0 }
                motion.grappleCool = Float(st.grappleCool) / 10
            }
        } else if !isYou {
            motion.hook = .none
        }
        if !isYou {
            motion.state = MoveState(rawValue: st.moveState) ?? .ground
            motion.sprinting = st.moveBits & SoldierState.moveSprinting != 0
            // The wind-up isn't sent: a sprint under way has finished it, anything else starts it again.
            motion.sprintWind = motion.sprinting ? Move.sprintWindUp : 0
            motion.launching = st.moveBits & SoldierState.moveLaunching != 0
            motion.climbing = st.moveBits & SoldierState.moveClimbing != 0
            motion.mantleT = st.mantleT
            motion.mantleTime = st.mantleTime
            motion.mantleTo.y = st.mantleToY
            motion.eyeDrop = st.eyeDrop
        }
        if isYou && firstOfRound {
            pos = st.pos
            vel = st.vel
            yaw = st.yaw
            pitch = st.pitch
            recoil = .zero
            heat = 0
            visualOffset = .zero
            slot = Int(st.slot & ~SoldierState.slotCharge)
            holdingCharge = st.slot & SoldierState.slotCharge != 0
        }
    }
}

extension Game {
    /// Creates both teams from the people playing plus `settings.bots`. Ids run through the attackers, then the
    /// defenders. Returns each remote player's soldier id.
    @discardableResult
    func setupTeams(humans: [NetHuman]) -> [Int: Int] {
        royale = nil
        soldiers.removeAll()
        characterIDs.removeAll()
        var teams: [[NetHuman]] = [[], []]
        for h in humans {
            let wanted = CharacterRoster.character(id: h.characterId)?.team ?? .attackers
            teams[wanted.rawValue].append(h)
        }
        var assignment: [Int: Int] = [:]
        for team in [Team.attackers, .defenders] {
            let people = teams[team.rawValue]
            let looks = CharacterRoster.all.filter { $0.team == team }.map(\.id)
            // Bots favour looks no human on this team has chosen, so a team shows as much variety as it can.
            var botLooks = looks.filter { id in !people.contains { $0.characterId == id } }
            if botLooks.isEmpty { botLooks = looks }
            for h in people {
                let s = Soldier(id: soldiers.count, name: h.name, team: team, isPlayer: h.isLocal)
                if h.isLocal { player = s } else { s.remoteControlled = true }
                s.weaponSkins = h.isLocal ? Game.cleanSkins(playerSkins) : Game.cleanSkins(h.skins)
                s.stars = h.isLocal ? playerStars : h.stars
                s.bandanas = h.isLocal ? playerBandanas : h.bandanas
                if let peer = h.peer { assignment[peer] = s.id }
                s.brain = BotBrain(soldier: s)
                soldiers.append(s)
                characterIDs.append(looks.contains(h.characterId) || CharacterLook.team(of: h.characterId) == team ? h.characterId : looks[0])
            }
            let names = team == .attackers ? BotNames.attackers : BotNames.defenders
            var namedLooks = Set(people.map(\.characterId))
            for (i, difficulty) in settings.bots[team.rawValue].enumerated() {
                let outfit = botLooks[i % botLooks.count]
                // The first bot in a look takes that character's name; the rest are other soldiers dressed alike.
                var name = names[i % names.count]
                if !namedLooks.contains(outfit), let c = CharacterRoster.character(id: outfit) { name = c.name }
                namedLooks.insert(outfit)
                let s = Soldier(id: soldiers.count, name: name, team: team, isPlayer: false)
                s.skill = difficulty.skill
                // Its three skills, any set adding up to its tier's totals.
                s.botSkills = BotSkills.roll(difficulty)
                s.brain = BotBrain(soldier: s)
                soldiers.append(s)
                characterIDs.append(outfit)
            }
        }
        // A player not among the humans (tests with an autopilot host) still needs a soldier to view.
        if player == nil || !soldiers.contains(where: { $0 === player }) { player = soldiers.first }
        return assignment
    }

    // MARK: host side

    func fillNetState(_ p: inout SnapshotPacket) {
        switch phase {
        case .freeze: p.phase = 0
        case .live: p.phase = 1
        case .planted: p.phase = 2
        case .ended: p.phase = 3
        }
        p.phaseTime = phaseTime
        p.timeLeft = timeLeft
        p.roundNumber = UInt16(clamping: roundNumber)
        p.scoreA = UInt8(clamping: scores[0])
        p.scoreD = UInt8(clamping: scores[1])
        p.matchOver = matchOver
        p.bombPlanted = bombPlanted
        p.bombDropped = bombDropped
        p.bombPos = bombPos
        p.bombTimer = bombTimer
        p.bombSite = UInt8(clamping: bombSite)
        p.areas = areaOwner.indices.map { SnapshotPacket.Area(owner: UInt8(areaOwner[$0] + 1), capturer: UInt8(areaCapturer[$0] + 1), progress: UInt8(saturate(areaProgress[$0]) * 255)) }
        p.waveTimer = waveTimer
        p.ticketsA = UInt16(clamping: Int(tickets[0].rounded(.up)))
        p.ticketsD = UInt16(clamping: Int(tickets[1].rounded(.up)))
    }

    // MARK: client side

    func applyNetRoster(_ states: [SoldierState], you: Int) {
        role = .client
        if soldiers.count != states.count {
            soldiers = states.enumerated().map { i, st in
                Soldier(id: i, name: st.name, team: Team(rawValue: Int(st.team)) ?? .attackers, isPlayer: i == you)
            }
        }
        characterIDs = states.map(\.outfit)
        for (i, st) in states.enumerated() {
            soldiers[i].name = st.name
            soldiers[i].isPlayer = i == you
            soldiers[i].remoteControlled = false
            soldiers[i].weaponSkins = Game.cleanSkins(st.skins)
            soldiers[i].stars = Int(st.stars)
            soldiers[i].bandanas = st.bandanas
        }
        if you < soldiers.count { player = soldiers[you] }
    }

    func applyNetGameState(_ s: SnapshotPacket) {
        switch s.phase {
        case 0: phase = .freeze
        case 1: phase = .live
        case 2: phase = .planted
        default: phase = .ended
        }
        phaseTime = s.phaseTime
        timeLeft = s.timeLeft
        roundNumber = Int(s.roundNumber)
        scores = [Int(s.scoreA), Int(s.scoreD)]
        matchOver = s.matchOver
        let plantedNow = s.bombPlanted && !bombPlanted
        bombPlanted = s.bombPlanted
        bombDropped = s.bombDropped
        bombPos = s.bombPos
        bombTimer = s.bombTimer
        bombSite = Int(s.bombSite)
        if plantedNow { bombBeep = 0 }
        if s.areas.count == areaOwner.count {
            for (i, a) in s.areas.enumerated() {
                areaOwner[i] = Int(a.owner) - 1
                areaCapturer[i] = Int(a.capturer) - 1
                areaProgress[i] = Float(a.progress) / 255
            }
        }
        waveTimer = s.waveTimer
        tickets = [Float(s.ticketsA), Float(s.ticketsD)]
    }

    func applyNetWeapons(_ p: WeaponsPacket) {
        let existing = Dictionary(uniqueKeysWithValues: worldWeapons.map { ($0.id, $0.bornAt) })
        worldWeapons = p.items.compactMap { i in
            guard let kind = WeaponKind(rawValue: Int(i.kind)) else { return nil }
            return WorldWeapon(id: i.id, kind: kind, mag: 0, reserve: 0, pos: i.pos, yaw: i.yaw, bornAt: existing[i.id] ?? time, droppedBy: -1, mods: GunMods(packed: i.mods))
        }
    }

    /// What a new round clears on the client; the host's startRound does the same work there.
    func netRoundReset() {
        banner = ""
        killFeed.removeAll()
        moneyToasts.removeAll()
        effects.clear()
        noiseEvents.removeAll()
        hitMarker = 0
        for s in soldiers {
            s.anim.reset()
            s.plantT = 0
            s.defuseT = 0
            s.hurtFlash = 0
            s.lastHitFrom = nil
        }
    }

    /// Timers and effects between snapshots.
    func clientStep(dt: Float) {
        time += dt
        // A bot brain driving this player (tests) gets its path searches here, as the host's `updateRoyale` gives them.
        if let r = royale {
            r.searchesLeft = 1
            r.localLeft = 3
            // The dead's groans and footfalls, from what the snapshots say of them (`ZombieNoise.swift`).
            if let z = r.zombies { zombieNoise(z, dt: dt) }
            // The ship flies on smoothly between snapshots (`applyRoyaleNet` keeps it near the host's), and
            // whoever is aboard rides with it.
            r.time += dt
            if r.shipT < 1 && r.shipLength > 0 { r.shipT = Swift.min(1, r.shipT + dt * r.shipSpeed / r.shipLength) }
            for s in soldiers where s.kit.aboard { s.pos = r.shipPos }
            // Mech Royale's clock runs on here between snapshots.
            if let hx = r.hexes {
                hx.t += dt
                hexClientStep(hx, dt: dt)
            }
            clientStepMechs(dt: dt)
        }
        resultsTime = matchResultsShowing ? resultsTime + dt : 0
        effects.update(dt: dt)
        updateCollapseEffects(dt: dt)
        updateGrenades(dt: dt)
        updateComms(dt: dt)
        hitMarker = Swift.max(0, hitMarker - dt)
        shake = Swift.max(0, shake - dt * 3)
        for i in noiseEvents.indices { noiseEvents[i].age += dt }
        noiseEvents.removeAll { $0.age > 3 }
        for i in killFeed.indices { killFeed[i].age += dt }
        killFeed.removeAll { $0.age > 7 }
        for s in soldiers {
            s.hurtFlash = Swift.max(0, s.hurtFlash - dt * 2)
            s.visualOffset *= exp(-dt * 16)
            // Everyone else's thrusters burn out here between snapshots; the player's own are predicted.
            if s !== player { s.motion.boostT += dt }
            s.blind = Swift.max(0, s.blind - dt)
            s.deaf = Swift.max(0, s.deaf - dt)
        }
        stepOthersMelee(dt: dt)
        stepOthersKatana(dt: dt)
        switch phase {
        case .freeze, .ended:
            phaseTime = Swift.max(0, phaseTime - dt)
        case .live:
            timeLeft = Swift.max(0, timeLeft - dt)
        case .planted:
            bombTimer = Swift.max(0, bombTimer - dt)
            bombBeep -= dt
            if bombBeep <= 0 {
                let urgency = saturate(1 - bombTimer / Game.bombTime)
                bombBeep = lerp(1.1, 0.14, urgency * urgency)
                onSound?(.bombBeep(bombPos))
            }
        }
    }

    /// Moves and fires the local soldier right away, ahead of the host's answer. `cmd` comes back as simulated.
    func clientPredict(_ cmd: inout UserCmd, dt: Float) {
        guard let s = player else { return }
        if !s.alive {
            s.vel = .zero
            s.yaw = cmd.yaw
            s.pitch = cmd.pitch
            return
        }
        simulate(s, cmd: &cmd, dt: dt)
        // A knife's lunge is kept with the command, for the replay to give it again.
        cmd.lunge = s.melee.lunge
        s.melee.lunge = nil
    }

    /// Replays one command's movement during reconciliation: no sounds and no weapon logic.
    func replayMove(_ s: Soldier, cmd: UserCmd, dt: Float) {
        if s.kit.aboard { return }
        s.yaw = cmd.yaw
        s.pitch = cmd.pitch
        move(s, cmd: cmd, dt: dt)
        if let push = cmd.lunge { s.vel += push }
    }

    func applyNetEvent(_ e: NetEvent, you: Int) {
        func soldier(_ i: UInt8) -> Soldier? { Int(i) < soldiers.count ? soldiers[Int(i)] : nil }
        switch e {
        case let .shot(id, weapon, muzzle, end):
            // The player's own mech's cannon is fired on the host: heard here as its rounds come back.
            if Int(id) == you, let s = soldier(id), s.mechID != nil {
                if let m = mech(piloting: s) { presentMechRound(m, from: muzzle, to: end) }
                onSound?(mech(piloting: s)?.isPhasm == true ? .shot(.fifty, muzzle, own: true) : .mechCannon(muzzle, own: true))
                return
            }
            // Someone else's bullet, drawn on its way (`Bullets.swift`); this player's own is drawn as they fire.
            guard Int(id) != you, let s = soldier(id), let kind = WeaponKind(rawValue: Int(weapon)) else { return }
            if let m = s.mechID == nil ? nil : mech(piloting: s) { presentMechRound(m, from: muzzle, to: end) } else { showBullet(kind, muzzle: muzzle, toward: end, squad: s.squad) }
            // A mech's cannon has its own sound (`Audio.swift`).
            let pistol = s.mechID != nil && mech(piloting: s)?.isPhasm == true
            onSound?(pistol ? .shot(.fifty, muzzle, own: false) : s.mechID != nil ? .mechCannon(muzzle, own: false) : .shot(kind, s.pos, own: false))
            s.anim.fireKick = 1
            s.anim.muzzleFlash = 0.05
            noiseEvents.append((s.pos, s.team, 0))
        case let .impact(pos, normal, metal, size):
            if size == 0 {
                // No size: a bullet glancing off a katana on guard (`katanaGlance`), sparks and a ring, no hole.
                effects.addDeflect(at: pos, normal: normal)
                onSound?(.katana(.deflect, pos, own: false))
            } else {
                effects.addImpact(at: pos, normal: normal, metal: metal, size: Float(size) / 1000)
                onSound?(.impact(pos, metal: metal))
                // On the player's own mech: the side it struck, which is where the shot came from near enough, for the
                // marks round their sights (`HUDRoyale.watchMechHits`). The host knows the shooter (`damageMech`).
                if metal, let me = player, let m = mech(piloting: me), blastDistance(m, pos) < 1.5 {
                    let out = float3(pos.x - m.pos.x, 0, pos.z - m.pos.z)
                    me.lastHitFrom = m.pos + (length(out) > 0.1 ? normalize(out) : float3(0, 0, -1)) * 40
                }
            }
        case let .hitSmoke(pos, dir, headshot):
            effects.addHitSmoke(at: pos, dir: dir, headshot: headshot)
            onSound?(.hit(pos))
        case let .kill(killer, victim, weapon, headshot):
            guard let v = soldier(victim) else { return }
            // Soldier numbers go past 127 (the map's own people come after everyone playing): read as unsigned, -1 none.
            let k = killer != -1 ? soldier(UInt8(bitPattern: killer)) : nil
            if killer != -1 && Int(UInt8(bitPattern: killer)) == you { onSound?(.kill) }
            if Int(victim) == you && headshot { onSound?(.headshotDeath) }
            if v.npc { return }
            // Who put whose squad out, as the host keeps it: the dead here watch along it.
            if mode == .royale { noteRoyaleKill(v, by: k) }
            killFeed.append(KillEntry(killer: k?.name ?? "", killerTeam: k?.team ?? v.team, victim: v.name, victimTeam: v.team,
                                      weapon: weapon, headshot: headshot))
            if killFeed.count > 6 { killFeed.removeFirst() }
        case let .hurt(victim, from):
            guard let v = soldier(victim) else { return }
            v.hurtFlash = 1
            if Int(victim) == you { v.lastHitFrom = from }
        case let .hitConfirm(shooter, headshot):
            if Int(shooter) == you {
                hitMarker = 0.22
                hitMarkerHead = headshot
                onSound?(.hitConfirm(headshot: headshot))
            }
        case let .step(id):
            if Int(id) != you, let s = soldier(id) {
                onSound?(.step(s.pos, on: footing(at: s.pos), own: false))
                effects.addStep(at: s.pos, size: 0.07, strength: 0.7)
            }
        case .reload:
            break
        case .planted:
            onSound?(.plantComplete)
            banner = ""
        case .defused:
            onSound?(.defused)
        case let .grenadeThrown(id, owner, pos, vel, kind):
            thrownGrenades.append(ThrownGrenade(id: id, owner: Int(owner), pos: pos, vel: vel, fuse: kind.fuse, kind: kind))
        case let .grenadeBlast(id, pos, kind):
            let flash = kind == .flash
            // A smoke: the cloud grows from where the host says it popped, lying as the client's copy came to lie.
            let thrown = thrownGrenades.first { $0.id == id }
            thrownGrenades.removeAll { $0.id == id }
            if kind == .smoke {
                presentSmoke(id: id, owner: thrown?.owner ?? -1, at: pos, spin: thrown?.spin ?? 0)
                break
            }
            // THE SEEKER's: a boulder landing (the one in the air here stops being drawn), breaking up, or dust.
            if id == Game.rockLandID || id == Game.rockLandBrickID {
                presentRockLanding(at: pos, brick: id == Game.rockLandBrickID)
                if let k = projectiles.indices.filter({ projectiles[$0].kind.isBoulder })
                    .min(by: { length(projectiles[$0].pos - pos) < length(projectiles[$1].pos - pos) }), length(projectiles[k].pos - pos) < 20 {
                    projectiles.remove(at: k)
                }
                break
            }
            if id == Game.rockBreakID {
                rockBurst(at: pos, dir: float3(0, 1, 0), brick: false, big: false)
                break
            }
            if id == Game.lumpID || id == Game.lumpBrickID {
                addLump(at: pos, brick: id == Game.lumpBrickID)
                break
            }
            if id == Game.lumpTakenID {
                lumpTaken(at: pos)
                break
            }
            if id == Game.rockDustID {
                rockBurst(at: pos, dir: float3(0, 1, 0), brick: brickAt(pos), big: false)
                break
            }
            // PHASM's cluster splitting: a pop, its bomblets told of as they're thrown.
            if kind == .cluster {
                presentClusterPop(at: pos)
                break
            }
            // One of its bomblets: a blast of its own, bigger than a mech rocket's.
            if kind == .bomblet {
                presentBombletBlast(at: pos, id: id)
                break
            }
            // A sword's cut (a mech swinging one, close by) is heard as the blade striking, not a grenade.
            let sword = id == UInt16.max && !flash ? mechs.first { !$0.isAnvil && $0.swingT > 0.15
                && length(float2($0.pos.x - pos.x, $0.pos.z - pos.z)) < Mech.swordReach + 4 } : nil
            if flash {
                presentFlash(at: pos)
            } else if id == Game.heavyBlastID {
                presentRocketBlast(at: pos)
            } else if let m = sword {
                presentGrenadeBlast(at: pos, heard: .mechStrike(pos, punch: false, own: m.pilot == you))
            } else {
                presentGrenadeBlast(at: pos)
            }
            // A mech's rocket: the one that went off there stops being drawn (not a plasma bolt: `plasmaHit` says of those).
            if id >= Game.heavyBlastID, let k = projectiles.indices.filter({ projectiles[$0].kind != .plasma })
                .min(by: { length(projectiles[$0].pos - pos) < length(projectiles[$1].pos - pos) }),
               length(projectiles[k].pos - pos) < 12 {
                projectiles.remove(at: k)
            }
        case let .mechLanded(id, pos):
            // Bought and dropped from over the skyline: the big crash (`SkyDrop.swift`).
            if let m = mechs.first(where: { $0.id & 255 == Int(id) }), m.skyH > 0 {
                skyCrashEffects(m, at: pos)
                m.dropT = 0
                break
            }
            effects.addGrenadeBlast(at: pos + float3(0, 0.3, 0))
            onSound?(.explosion(pos))
            onSound?(.mechLand(pos, kind: mechs.first { $0.id & 255 == Int(id) }?.kind ?? .standard, strength: 1, own: false))
            if let me = player, me.alive { shake = Swift.max(shake, saturate(1 - length(me.pos - pos) / 30)) }
        case let .rocket(kind, pos, vel, target):
            let k = Projectile.Kind(rawValue: kind) ?? .mechRocket
            projectiles.append(Projectile(kind: k, pos: pos, vel: vel, shooter: -1, mech: -1, life: k.life, target: target == 255 ? nil : Int(target)))
            if k == .mechRocket {
                // Out of the pod of the mech nearest where it left (the player's own, heard as their own).
                let from = mechs.filter { $0.landed }.min { length($0.shownPos - pos) < length($1.shownPos - pos) }
                let own = from.map { $0.pilot != nil && $0.pilot == you && length($0.shownPos - pos) < 30 } ?? false
                onSound?(.mechRocket(pos, own: own))
            } else if k != .suitRocket {
                // Someone's launcher, from where they fire it (a suit's is heard by its own event); the player heard
                // their own as they fired it.
                let mine = player.map { $0.alive && length($0.eye - pos) < 1.5 } ?? false
                if !mine { onSound?(.shot(k == .grenade ? .grenadeLauncher : .rocketLauncher, pos - float3(0, 1.4, 0), own: false)) }
            }
            // Out of an ANVIL's shoulder box: its flash and smoke.
            if k == .mechRocket, mechs.contains(where: { $0.isAnvil && length($0.shownPos - pos) < 25 }), length(vel) > 1 {
                effects.addRocketLaunch(at: pos, dir: normalize(vel))
            }
        case let .suitShot(id, rocket):
            guard Int(id) != you, let s = soldier(id) else { return }
            if rocket {
                s.anim.rocketFlash = 0.08
                s.anim.rocketKick = 1
                onSound?(.shot(.heavyPistol, s.pos, own: false))
                noiseEvents.append((s.pos, s.team, 0))
            }
        case let .mechWrecked(id, pos):
            effects.addExplosion(at: pos)
            onSound?(.explosion(pos))
            if let me = player, me.alive { shake = Swift.max(shake, saturate(1 - length(me.pos - pos) / 40)) }
            mechs.removeAll { $0.id & 255 == Int(id) }
            for s in soldiers where s.mechID.map({ $0 & 255 == Int(id) }) == true { s.mechID = nil }
        case let .carBlown(prop, pos):
            // Once: a late joiner may have had it in their catch-up already.
            if prop < UInt32(Int32.max), wreckCar(Int32(prop)) != nil { presentCarBlast(at: pos, stomped: false) }
        case let .wallHole(h):
            if applyHole(h) { presentHole(h) }
        case let .buildingDown(e):
            applyBuildingDownEvent(e)
        case let .door(k, state):
            applyDoorEvent(k, state)
        case let .doorBroken(k, gone):
            applyDoorBroken(Int32(k), gone: gone, animate: true)
        case let .glassBroken(ks, from):
            for k in ks where k < UInt32(Int32.max) { applyGlassBroken(Int32(k), from: from) }
        case let .barrelBlown(prop, pos):
            if removeBarrel(prop: Int(prop)) { presentBarrelBlast(at: pos) }
        case let .barrelPushed(prop, offset, vel, turn, spin, tilt, tiltVel, tipDir):
            applyBarrelPush(prop: Int(prop), offset: offset, vel: vel, turn: turn, spin: spin, tilt: tilt, tiltVel: tiltVel, tipDir: tipDir)
        case let .barrelDented(prop, at, dir, radius, depth):
            applyBarrelDent(prop: Int(prop), BarrelDent(at: at, dir: dir, radius: radius, depth: depth))
        case .ping, .pingCancel, .pingHidden:
            applyPingEvent(e)
        case let .plasmaShot(id, side, pos, vel):
            clientPlasmaShot(mech: Int(id), side: Int(side), pos: pos, vel: vel, own: mechs.first { $0.id & 255 == Int(id) }?.pilot == you)
        case let .plasmaHit(pos, normal):
            // The bolt that struck there stops being drawn.
            if let k = projectiles.indices.filter({ projectiles[$0].kind == .plasma }).min(by: { length(projectiles[$0].pos - pos) < length(projectiles[$1].pos - pos) }),
               length(projectiles[k].pos - pos) < 12 {
                projectiles.remove(at: k)
            }
            presentPlasmaHit(at: pos, normal: normal)
        case let .mechSmash(id, pos):
            presentSmash(at: pos, mech: mechs.first { $0.id & 255 == Int(id) })
        case let .ultraShot(id, from, to, took):
            presentUltraShot(from: from, to: to, hit: took != 255, own: mechs.first { $0.id & 255 == Int(id) }?.pilot == you)
        case let .sylvaraRound(id, round, from, to, target, soldier):
            clientRound(mech: Int(id), round: round, from: from, to: to, target: Int(target), soldier: Int(soldier), you: you)
        case let .commandeered(id, by, won, back):
            if let m = mechs.first(where: { $0.id & 255 == Int(id) }) { presentCommandeer(m, by: soldier(by), won: won, back: back) }
            // Thrown off: a wait before trying again, as on the host.
            if !won, Int(by) == you, let p = player, p.boarding != nil { p.boardCool = Mech.contestThrown }
            // Thrown out of their own: a wait before climbing into one again, as on the host.
            if won, Int(by) != you, let p = player, let m = mechs.first(where: { $0.id & 255 == Int(id) }),
               m.pilot == p.id || p.mechID == m.id {
                p.boardCool = Swift.max(p.boardCool, Mech.kickedOutWait)
            }
        case let .grenadeStuck(id, mech, shape, along, out):
            clientStuck(id: id, mech: Int(mech), shape: Int(shape), along: along, out: out)
        case let .meleeSparks(pos, dir, size):
            presentMeleeSparks(at: pos, dir: dir, size: Float(size) / 100)
        case let .sylvaraShot(id, from, to):
            clientSylvaraShot(mech: Int(id), from: from, to: to, you: you)
        case let .wallPing(pos):
            hexWallStruck(at: pos, sendOn: false)
        case let .bubblePing(id, pos):
            if let c = mechs.first(where: { $0.id & 255 == Int(id) && ($0.isCleric || $0.skyHeld) }) { bubbleStruck(c, at: pos, sendOn: false) }
        case let .hexBomb(pos):
            presentHexBomb(at: pos)
        case let .melee(id, swing):
            // The player's own slashes are already under way here.
            if Int(id) != you, let s = soldier(id), s.alive { showSlash(s, code: swing) }
        case let .knifeHit(pos, dir, kind):
            presentKnifeHit(at: pos, dir: dir, kind: KnifeSound(rawValue: kind) ?? .flesh)
        case let .katana(id, strike):
            // The player's own cuts are already under way here.
            if Int(id) != you, let s = soldier(id), s.alive { showKatanaCut(s, strike: strike) }
        case let .blinded(id, tenths):
            // The host works out who a flashbang caught. This player's own screen is what it is for.
            if Int(id) == you, let me = player, me.alive { me.blind = Swift.max(me.blind, Float(tenths) / 10) }
        case let .underdog(team):
            underdogTeam = Team(rawValue: Int(team))
        case let .topReached(id, stars):
            if let s = soldier(id) {
                s.stars = Int(stars)
                onTopReached?(s)
            }
        case let .flashEarned(id):
            if let s = soldier(id) {
                killFeed.append(KillEntry(killer: s.name, killerTeam: s.team, victim: "A FLASHBANG", victimTeam: s.team, weapon: "earned", headshot: false))
            }
        case let .explosion(pos):
            onSound?(.explosion(pos))
            effects.addExplosion(at: pos)
            shake = 1.3
        case .roundStart:
            thrownGrenades.removeAll()
            clearSmokes()
            moneyToasts.removeAll()
            onSound?(.roundStart)
        case let .roundEnd(winner, text, sub, over, cards):
            underdogTeam = nil
            highlights = cards
            banner = text
            bannerSub = sub
            let team = Team(rawValue: Int(winner)) ?? .attackers
            bannerColor = team.color
            matchOver = over
            onSound?(team == player.team ? .roundWin : .roundLose)
        case let .buy(id):
            if Int(id) == you { onSound?(.buy) }
        case let .pickup(id):
            if Int(id) == you { onSound?(.pickup) }
        case let .money(id, amount, why):
            if Int(id) == you, let reason = MoneyReason(rawValue: why) { addMoneyToast(Int(amount), reason) }
        case let .respawn(id):
            if let s = soldier(id) {
                s.anim.reset()
                s.hurtFlash = 0
                s.lastHitFrom = nil
                fitMagazine(s)
                // A royale squadmate bought back: the squad is told (and the sound is theirs).
                if mode == .royale { royaleBackIn(s, by: nil) } else if Int(id) == you { onSound?(.roundStart) }
            }
        case let .progress(id, xp, taken, levels, mods):
            if let s = soldier(id) {
                s.xp = Int(xp)
                s.advancesTaken = Int(taken)
                s.classLevel = levels.map { Int($0) }
                s.classGunMods = mods.map { GunMods(packed: $0) }
                fitMagazine(s)
            }
        case let .career(id, reason):
            if Int(id) == you, let why = CareerReason(rawValue: reason) { onCareer?(why) }
        case let .classChosen(id, gun, spawn):
            if let s = soldier(id) {
                if let g = WeaponKind(rawValue: Int(gun)), SoldierClass(gun: g) != nil { s.wantedGun = g }
                s.spawnChoice = Int(spawn)
            }
        case let .lootSet(index, count, taken):
            guard let r = royale, Int(index) < r.loot.count else { return }
            r.loot[Int(index)].count = Int(count)
            r.loot[Int(index)].taken = taken
        case let .lootAdd(index, type, gun, count, pos, mods, box):
            guard let r = royale, let t = LootType(rawValue: Int(type)) else { return }
            let item = LootItem(type: t, gun: WeaponKind(rawValue: Int(gun)) ?? .pistol, mods: GunMods(packed: mods), count: Int(count), pos: pos, box: Int(box))
            if Int(index) == r.loot.count {
                r.addLoot(item)
            } else if Int(index) < r.loot.count {
                r.loot[Int(index)] = item
            }
        case let .moveSound(id, kind):
            if Int(id) != you, let s = soldier(id), let k = MoveSound(rawValue: kind) { onSound?(.move(k, s.pos, own: false)) }
        case let .knock(knocker, victim, weapon, headshot):
            guard let v = soldier(victim) else { return }
            let k = knocker != -1 ? soldier(UInt8(bitPattern: knocker)) : nil
            if knocker != -1 && Int(UInt8(bitPattern: knocker)) == you && Int(victim) != you { onSound?(.knock) }
            if Int(victim) == you { onSound?(.knockedDown) }
            killFeed.append(KillEntry(killer: k?.name ?? "", killerTeam: k?.team ?? v.team, victim: v.name, victimTeam: v.team,
                                      weapon: weapon, headshot: headshot, knock: true))
            if killFeed.count > 6 { killFeed.removeFirst() }
        case let .revive(reviver, victim):
            if Int(reviver) == you || Int(victim) == you { onSound?(.revived) }
        case let .areaTaken(area, team):
            if let t = Team(rawValue: Int(team)), map.areas.indices.contains(Int(area)) {
                killFeed.append(KillEntry(killer: t.name, killerTeam: t, victim: map.areas[Int(area)].name, victimTeam: t, weapon: "took", headshot: false))
                onSound?(t == player.team ? .plantComplete : .bombBeep(player.pos))
            }
        }
    }
}
