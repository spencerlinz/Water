import Foundation
import simd

/// `Strike --net-test`: exercises the protocol and a real UDP socket on loopback, with deliberate packet loss.
/// It needs no window or GPU, and uses no Bonjour, so it triggers no Local Network permission prompt.
enum NetSelfTest {
    static func run() -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { failures += 1 }
        }

        // Codec round trips ------------------------------------------------------------------
        func soldier(_ i: Int) -> SoldierState {
            var s = SoldierState()
            s.name = "Player \(i)"
            s.outfit = "rook"
            s.team = UInt8(i % 2)
            s.pos = float3(Float(i), 1.5, -3.25)
            s.vel = float3(1, 0, -1)
            s.yaw = 1.25
            s.pitch = -0.5
            s.crouch = 1
            s.flags = SoldierState.flagAlive | SoldierState.flagOnGround
            // Some carry a gun with a finish on it.
            if i % 3 == 0 { s.skins[WeaponKind.rifle.rawValue] = 1 }
            if i % 4 == 0 { s.skins[WeaponKind.heavyPistol.rawValue] = 7 }
            s.health = 73.5
            s.armor = 50
            s.money = 4200
            s.kills = 3
            s.deaths = 2
            s.slot = 0
            s.primary = 3
            s.mag0 = 30
            s.mag1 = 12
            s.reserve0 = 90
            s.reserve1 = 48
            // A full inventory on some, an empty one on others (`Bag`).
            s.bag = (0..<(i % 2 == 0 ? Bag.spaces : i % 3)).map { BagStack(item: BagItem.allCases[$0 % BagItem.allCases.count], count: 1 + $0 % 4) }
            s.picks = UInt8(i % 4) | UInt8(i % 6) << 2
            s.reloadT = 0.5
            return s
        }
        let allEvents: [NetEvent] = [
            .shot(soldier: 1, weapon: 2, muzzle: float3(1, 2, 3), end: float3(4, 5, 6)),
            .impact(pos: float3(1, 1, 1), normal: float3(0, 1, 0), metal: true),
            .hitSmoke(pos: float3(2, 2, 2), dir: float3(1, 0, 0), headshot: true),
            .kill(killer: -1, victim: 4, weapon: "charge", headshot: false),
            .hurt(victim: 2, from: float3(9, 8, 7)),
            .hitConfirm(shooter: 3, headshot: true),
            .step(soldier: 5), .reload(soldier: 6), .planted, .defused,
            .explosion(pos: float3(5, 0, 5)), .roundStart,
            .roundEnd(winner: 1, banner: "DEFENDERS WIN", sub: "TIME RAN OUT", matchOver: true, highlights: [
                RoundHighlight(kind: .kills, soldier: 3, kills: 4, damage: 412, headshots: 2, deaths: 5),
                RoundHighlight(kind: .headshots, soldier: 7, kills: 1, damage: 90, headshots: 3),
                RoundHighlight(kind: .worstKD, soldier: 9, kills: 2, damage: 310, headshots: 0, deaths: 11),
            ]),
            .buy(soldier: 7), .pickup(soldier: 8), .money(soldier: 9, amount: 3250, reason: MoneyReason.roundWon.rawValue),
            .grenadeThrown(id: 300, owner: 4, pos: float3(1, 2, 3), vel: float3(4, 5, 6), kind: .frag), .grenadeBlast(id: 300, pos: float3(7, 8, 9), kind: .frag),
            .grenadeThrown(id: 301, owner: 5, pos: float3(1, 2, 3), vel: float3(4, 5, 6), kind: .flash), .grenadeBlast(id: 301, pos: float3(7, 8, 9), kind: .flash),
            .grenadeThrown(id: 302, owner: 6, pos: float3(1, 2, 3), vel: float3(4, 5, 6), kind: .smoke), .grenadeBlast(id: 302, pos: float3(7, 8, 9), kind: .smoke),
            .blinded(soldier: 6, tenths: 47), .flashEarned(soldier: 2), .underdog(team: 1), .topReached(soldier: 3, stars: 2),
            .career(soldier: 3, reason: CareerReason.capture.rawValue),
            // Territory: what a player has earned and chosen, every class's level and the work on all seven class guns.
            .progress(soldier: 4, xp: 1234, taken: 6, levels: [0, 4, 1, 2], mods: [1, 2, 3, 4, 5, 600, 700]),
            .classChosen(soldier: 5, gun: UInt8(WeaponKind.fal.rawValue), spawn: -1),
            .classChosen(soldier: 6, gun: UInt8(WeaponKind.machineGun.rawValue), spawn: 3),
        ]
        var snap = SnapshotPacket()
        snap.tick = 77
        snap.you = 3
        snap.ackCommand = 991
        snap.full = true
        // As many as one part of a real snapshot carries (`NetHost.flush` splits the rest across more packets).
        snap.totalSoldiers = 6
        snap.phase = 2
        snap.phaseTime = 1.5
        snap.timeLeft = 88
        snap.roundNumber = 9
        snap.scoreA = 4
        snap.scoreD = 5
        snap.bombPlanted = true
        snap.bombPos = float3(35, 1.2, -19)
        snap.bombTimer = 12
        snap.bombSite = 1
        snap.soldiers = (0..<6).map(soldier)
        snap.firstEvent = 100
        snap.events = allEvents
        do {
            var r = ByteReader(snap.encode())
            check("snapshot header", r.header() == .snapshot)
            let back = SnapshotPacket(&r, previous: [])
            check("full snapshot round trip", back == snap)
            check("packet fits one datagram", snap.encode().count <= NetConfig.maxPacket, "\(snap.encode().count) bytes")
        }
        do {
            var delta = snap
            delta.full = false
            delta.events = []
            let bytes = delta.encode()
            var r = ByteReader(bytes)
            _ = r.header()
            let back = SnapshotPacket(&r, previous: snap.soldiers)
            check("delta snapshot keeps names", back?.soldiers.first?.name == "Player 0" && back?.soldiers == snap.soldiers, "\(bytes.count) bytes")
            var r2 = ByteReader(bytes)
            _ = r2.header()
            check("delta without a full snapshot is refused", SnapshotPacket(&r2, previous: []) == nil)
            // Not everyone in every snapshot (`SnapshotThinning`): whose each is, and the last part, cross whole.
            var some = delta
            some.soldiers = [snap.soldiers[4], snap.soldiers[1]]
            some.indices = [4, 1]
            some.sparseLast = true
            some.royaleAhead = true
            var r3 = ByteReader(some.encode())
            _ = r3.header()
            let part = SnapshotPacket(&r3, previous: snap.soldiers)
            check("a snapshot of only some soldiers says whose each is", part == some && part?.index(of: 0) == 4 && part?.index(of: 1) == 1
                  && part?.soldiers.last?.name == "Player 1" && part?.isLastPart == true && part?.royaleAhead == true)
            var first = some
            first.sparseLast = false
            var r4 = ByteReader(first.encode())
            _ = r4.header()
            check("and one that isn't the last part says so", SnapshotPacket(&r4, previous: snap.soldiers)?.isLastPart == false)
            // A big Mech Royale's mechs spread over a tick's parts: the first's roster of them all, and a part of
            // mechs alone, cross whole, and the latter is not the tick's last part.
            var spread = snap
            spread.events = []
            var rn = RoyaleNet()
            var a = MechNet(), b = MechNet(), c = MechNet()
            a.id = 3; b.id = 9; c.id = 12
            b.kind = Mech.Kind.sylvara.rawValue; b.ultra = 40; b.ultraCool = 7; b.bound = 5; b.trance = 30
            c.contestBy = 2; c.contest = 128; c.tide = true
            rn.mechs = [a]
            rn.roster = [3, 9, 12]
            spread.royale = rn
            var r5 = ByteReader(spread.encode())
            _ = r5.header()
            check("a snapshot's first part carries every mech's number when the mechs are spread", SnapshotPacket(&r5, previous: [])?.royale == rn)
            var more = snap
            more.events = []
            more.soldiers = []
            more.firstSoldier = 0
            more.royaleAhead = true
            more.moreMechs = [b, c]
            var r6 = ByteReader(more.encode())
            _ = r6.header()
            let mp = SnapshotPacket(&r6, previous: snap.soldiers)
            check("and a part of mechs alone crosses whole, and is not the last part", mp == more && mp?.isLastPart == false, "\(more.encode().count) bytes")
            check("a run from the first soldier still ends the tick when it reaches the last", delta.isLastPart && !{ var d = delta; d.soldiers.removeLast(); return d.isLastPart }())
        }
        do {
            var input = InputPacket()
            input.ackEvent = 12
            input.ackSnapshot = 34
            var c = NetCommand()
            c.seq = 5
            c.dt = 1 / 120
            c.forward = 1
            c.strafe = -1
            c.yaw = 2
            c.pitch = -0.25
            c.buttons = NetCommand.Buttons([.fire, .jump, .smoke]).rawValue
            c.selectSlot = 1
            c.buy = 3
            input.commands = [c, c]
            var r = ByteReader(input.encode())
            check("input header", r.header() == .input)
            check("input round trip", InputPacket(&r) == input)

            var lobby = LobbyPacket()
            lobby.hostName = "Host"
            lobby.started = true
            lobby.yourIndex = 2
            lobby.matchId = 700
            lobby.randomMap = true
            lobby.pointsToWin = 13
            lobby.teamAllowance = 10
            lobby.lastResult = "DEFENDERS WON 3 - 8"
            lobby.lastWinner = 1
            lobby.players = [.init(name: "A", characterId: "rook", isHost: true, level: 23, input: 1), .init(name: "B", characterId: "osei", isHost: false, nomination: MapPick.random.code)]
            var lr = ByteReader(lobby.encode())
            check("lobby header", lr.header() == .lobby)
            let back = LobbyPacket(&lr)
            check("lobby round trip", back == lobby)
            check("the lobby says what each player plays with", back?.players.map(\.input) == [1, 0])
            var ir = ByteReader(HelloPacket(name: "A", characterId: "mina", squad: 2, input: 1).encode())
            _ = ir.header()
            let pad = HelloPacket(&ir)
            check("hello says they play on a controller", pad?.input == 1 && pad?.squad == 2)
            var hr = ByteReader(HelloPacket(name: "Sp\u{00E9}ncer", characterId: "mina").encode())
            check("hello header", hr.header() == .hello)
            check("hello keeps non-ASCII names", HelloPacket(&hr)?.name == "Sp\u{00E9}ncer")
            var nr = ByteReader(HelloPacket(name: "A", characterId: "mina", nomination: MapPick.map(.foundry).code).encode())
            check("hello carries a nomination", nr.header() == .hello && HelloPacket(&nr)?.nomination == MapPick.map(.foundry).code)
            var mine = [UInt8](repeating: 0, count: WeaponKind.allCases.count)
            mine[WeaponKind.rifle.rawValue] = 1
            // A finish that isn't for that gun, and one there is no such thing as.
            mine[WeaponKind.pistol.rawValue] = 1
            mine[WeaponKind.smg.rawValue] = 200
            var kr = ByteReader(HelloPacket(name: "A", characterId: "mina", level: 12 | 1 << 8, skins: mine, bandanas: 4).encode())
            _ = kr.header()
            let said = HelloPacket(&kr)
            check("hello carries a level and the finishes on their guns, and only real ones", said?.level == 12 | 1 << 8 && said?.bandanas == 4 && said?.skins[WeaponKind.rifle.rawValue] == 1
                  && said?.skins[WeaponKind.pistol.rawValue] == 0 && said?.skins[WeaponKind.smg.rawValue] == 0 && said?.skins.count == WeaponKind.allCases.count)
            let saying = ChatSayPacket(seq: 7, heard: 3, text: "hello there")
            var sr = ByteReader(saying.encode())
            check("chat from a player round trip", sr.header() == .chatSay && ChatSayPacket(&sr) == saying)
            var told = ChatLogPacket()
            told.said = 7
            told.firstSeq = 4
            told.messages = [ChatMessage(name: "A", team: 0, text: "one"), ChatMessage(name: "B", team: 1, text: "two")]
            var tr = ByteReader(told.encode())
            check("chat to a player round trip", tr.header() == .chatLog && ChatLogPacket(&tr) == told)
            var log = ChatLog()
            check("an empty chat has nothing to send", log.unheard(after: 0).messages.isEmpty)
            let longest = String(repeating: "W", count: ChatLine.maxLength)
            for i in 0..<300 { log.append(ChatMessage(name: "Person \(i)", team: 0, text: longest)) }
            let page = log.unheard(after: 299)
            check("the chat log numbers from where you got to", page.first == 300 && page.messages.first?.name == "Person 299" && page.messages.count == 1)
            let old = log.unheard(after: 0)
            check("someone far behind skips what's gone", old.first == 45 && old.messages.first?.name == "Person 44", "from \(old.first)")
            var big = ChatLogPacket()
            (big.firstSeq, big.messages) = old
            check("a page of chat fits one packet", big.encode().count <= NetConfig.maxPacket && big.messages.count > 1, "\(big.messages.count) messages, \(big.encode().count) bytes")
            var full = LobbyPacket()
            full.players = (0..<NetProtocol.maxPlayers).map { _ in .init(name: String(repeating: "W", count: 20), characterId: "lindqvist", isHost: false, nomination: 1) }
            check("a full lobby fits one packet", full.encode().count <= NetConfig.maxPacket, "\(full.encode().count) bytes")
        }

        // Garbage must never crash: every truncation of a valid packet, and random bytes.
        do {
            let good = snap.encode()
            var refused = 0
            for n in 0..<good.count {
                var r = ByteReader(good.prefix(n))
                if let kind = r.header(), kind == .snapshot {
                    if SnapshotPacket(&r, previous: []) == nil { refused += 1 }
                } else {
                    refused += 1
                }
            }
            check("every truncated packet is refused", refused == good.count, "\(refused)/\(good.count)")
            var survived = true
            for _ in 0..<2000 {
                var r = ByteReader(Data((0..<Int.random(in: 0...200)).map { _ in UInt8.random(in: 0...255) }))
                _ = r.header()
                _ = SnapshotPacket(&r, previous: snap.soldiers)
                survived = survived && true
            }
            check("random bytes don't crash the reader", survived)
            var wrong = ByteWriter(kind: .hello).data
            wrong[4] = NetProtocol.version &+ 1
            var vr = ByteReader(wrong)
            check("other protocol versions are refused", vr.header() == nil)
        }

        // An oversized event backlog is split across snapshots, losing nothing.
        do {
            var big = snap
            big.events = (0..<400).map { .kill(killer: 1, victim: UInt8($0 % 10), weapon: "long weapon name \($0)", headshot: false) }
            var r = ByteReader(big.encode())
            _ = r.header()
            let back = SnapshotPacket(&r, previous: [])
            let got = back?.events.count ?? 0
            check("large backlog is trimmed to one datagram", big.encode().count <= NetConfig.maxPacket && got > 0 && got < 400, "\(got) of 400 events")
        }

        // Event log acknowledgement ---------------------------------------------------------
        do {
            var log = EventLog()
            for _ in 0..<5 { log.append(.planted) }
            let (f, e) = log.unacknowledged(after: 2)
            check("log resends past the ack", f == 3 && e.count == 3)
            check("fully acknowledged log sends nothing", log.unacknowledged(after: 5).events.isEmpty)
            for _ in 0..<2000 { log.append(.defused) }
            let (f2, e2) = log.unacknowledged(after: 0)
            check("rolling log skips what it dropped", f2 == log.firstSeq && e2.count == 512)
        }

        // Real sockets on loopback, losing 30% of packets both ways -----------------------------
        let server = NetServer()
        server.start(port: 0, advertise: nil)
        func pump(_ seconds: Double, _ body: () -> Bool) -> Bool {
            let end = Date().addingTimeInterval(seconds)
            while Date() < end {
                if body() { return true }
                Thread.sleep(forTimeInterval: 0.005)
            }
            return false
        }
        check("server binds a port", pump(3) { server.boundPort != 0 }, "port \(server.boundPort)")
        guard let client = NetClient(host: "127.0.0.1", port: server.boundPort) else {
            print("FAIL  client could not be created")
            return false
        }
        client.start()

        var peer: Int?
        var joined = false
        let hello = HelloPacket(name: "Tester", characterId: "kade")
        var receivedHello: HelloPacket?
        check("host sees the client's hello", pump(3) {
            client.send(hello.encode())
            for e in server.drain() {
                switch e {
                case .joined(let p):
                    peer = p
                    joined = true
                case let .data(p, d):
                    peer = p
                    var r = ByteReader(d)
                    if r.header() == .hello { receivedHello = HelloPacket(&r) }
                case .left:
                    break
                }
            }
            return receivedHello != nil
        })
        check("the connection registers as a join", joined)
        check("hello arrives intact", receivedHello == hello)

        // The game exchange: a stream of commands and snapshots, each direction dropping 30%.
        var log = EventLog()
        var nextCmd: UInt32 = 1
        var pending: [NetCommand] = []
        var hostLastApplied: UInt32 = 0
        var appliedInOrder = true
        var appliedCount = 0
        var clientAckEvent: UInt32 = 0
        var clientSeen: [NetEvent] = []
        var clientAckedCommand: UInt32 = 0
        var clientKnownSoldiers: [SoldierState] = []
        var hostAckEvent: UInt32 = 0
        var hostSentFull = false
        var tick: UInt32 = 0
        var sentEvents: [NetEvent] = []
        var lastSnapshotTick: UInt32 = 0
        let totalCommands: UInt32 = 300
        let totalEvents = 200
        var dropped = 0, sent = 0

        func lossySend(_ action: () -> Void) {
            sent += 1
            if Double.random(in: 0...1) < 0.3 { dropped += 1 } else { action() }
        }

        let finished = pump(20) {
            // Client side: one command each step, resending everything unacknowledged.
            if nextCmd <= totalCommands {
                var c = NetCommand()
                c.seq = nextCmd
                c.dt = 1 / 120
                pending.append(c)
                nextCmd += 1
            }
            pending.removeAll { $0.seq <= clientAckedCommand }
            var input = InputPacket()
            input.ackEvent = clientAckEvent
            input.ackSnapshot = lastSnapshotTick
            input.commands = Array(pending.prefix(40))
            let inputData = input.encode()
            lossySend { client.send(inputData) }

            // Host side
            for e in server.drain() {
                guard case let .data(p, d) = e, p == peer else { continue }
                var r = ByteReader(d)
                guard r.header() == .input, let i = InputPacket(&r) else { continue }
                hostAckEvent = max(hostAckEvent, i.ackEvent)
                if i.ackSnapshot > 0 { hostSentFull = true }
                for c in i.commands where c.seq > hostLastApplied {
                    // Repeats are skipped by sequence number, so a gap would show here.
                    if c.seq != hostLastApplied + 1 { appliedInOrder = false }
                    hostLastApplied = c.seq
                    appliedCount += 1
                }
            }
            if sentEvents.count < totalEvents {
                let e = NetEvent.kill(killer: 1, victim: 2, weapon: "event \(sentEvents.count)", headshot: false)
                sentEvents.append(e)
                log.append(e)
            }
            tick += 1
            var s = SnapshotPacket()
            s.tick = tick
            s.you = 0
            s.ackCommand = hostLastApplied
            s.full = !hostSentFull
            s.totalSoldiers = 6
            s.soldiers = (0..<6).map(soldier)
            let (first, events) = log.unacknowledged(after: hostAckEvent)
            s.firstEvent = first
            s.events = Array(events)
            let snapData = s.encode()
            lossySend { server.send(snapData, to: peer ?? 0) }

            // Client side: dedupe events by sequence number.
            for d in client.drain() {
                var r = ByteReader(d)
                guard r.header() == .snapshot, let got = SnapshotPacket(&r, previous: clientKnownSoldiers) else { continue }
                if got.full { clientKnownSoldiers = got.soldiers }
                if clientKnownSoldiers.isEmpty { continue }
                lastSnapshotTick = max(lastSnapshotTick, got.tick)
                clientAckedCommand = max(clientAckedCommand, got.ackCommand)
                for (i, e) in got.events.enumerated() {
                    let seq = got.firstEvent + UInt32(i)
                    if seq == clientAckEvent + 1 {
                        clientSeen.append(e)
                        clientAckEvent = seq
                    }
                }
            }
            return hostLastApplied >= totalCommands && clientSeen.count >= totalEvents
        }
        check("exchange completes despite loss", finished, "\(dropped) of \(sent) packets dropped")
        check("every command applied once, in order", appliedInOrder && appliedCount == Int(totalCommands), "\(appliedCount)")
        check("every event delivered once, in order", clientSeen == sentEvents, "\(clientSeen.count)/\(sentEvents.count)")
        check("client learned identities from a full snapshot", clientKnownSoldiers.first?.name == "Player 0")

        // Showing the others by the host's clock ------------------------------------------------
        do {
            // Thirty snapshots a second, each taking 40 ms to arrive give or take 18, and one in twelve lost.
            var rng = SeededGenerator(seed: 7)
            func rnd() -> Double { Double(rng.next() >> 11) / Double(1 << 53) }
            var arrivals: [(at: Double, host: Double)] = []
            for k in 0..<300 where k % 12 != 7 {
                let host = Double(k) / 30
                arrivals.append((host + 0.04 + (rnd() - 0.5) * 0.036, host))
            }
            arrivals.sort { $0.at < $1.at }
            // A client drawing 120 frames a second. What it shows is a moment on the host's clock: for someone
            // walking steadily, how far that moves each frame is how far they are seen to move.
            var clock = PlaybackClock()
            var times: [Double] = [], came: [Double] = []
            var next = 0, now = 0.0
            var byClock: [Double] = [], byArrival: [Double] = []
            while now < 9.5 {
                while next < arrivals.count && arrivals[next].at <= now {
                    clock.hear(hostTime: arrivals[next].host, at: arrivals[next].at)
                    if times.last.map({ $0 < arrivals[next].host }) ?? true {
                        times.append(arrivals[next].host)
                        came.append(arrivals[next].at)
                    }
                    next += 1
                }
                clock.advance(dt: 1.0 / 120)
                if now > 4, let head = clock.playhead(at: now), let at = PlaybackClock.place(head, among: times) {
                    byClock.append(times[at.from] + (times[at.to] - times[at.from]) * Double(at.part) + Double(at.past))
                    // As it was: snapshots timed by when they came, shown 70 ms behind that, held at the newest.
                    let old = now - 0.07
                    var shown = times[times.count - 1]
                    for i in 0..<(came.count - 1) where came[i] <= old && came[i + 1] >= old {
                        shown = times[i] + (times[i + 1] - times[i]) * (old - came[i]) / Swift.max(came[i + 1] - came[i], 1e-6)
                    }
                    byArrival.append(shown)
                }
                now += 1.0 / 120
            }
            func steps(_ shown: [Double]) -> (stopped: Int, worst: Double) {
                let each = zip(shown.dropFirst(), shown).map { $0 - $1 }
                return (each.filter { $0 < 1e-6 }.count, each.map { abs($0 * 120 - 1) }.max() ?? 9)
            }
            let new = steps(byClock), old = steps(byArrival)
            check("on an uneven connection the others never stop and start", new.stopped == 0 && byClock.count > 500, "\(new.stopped) frames stopped; timed by arrival, \(old.stopped)")
            check("and move at an even speed", new.worst < 0.12, String(format: "at most %.0f%% off; timed by arrival, %.0f%%", new.worst * 100, old.worst * 100))
            check("which timing by arrival did not manage", old.stopped > 0 || old.worst > 0.5)
            check("the delay settles at what the connection needs", clock.delay > 0.07 && clock.delay < 0.14, String(format: "%.0f ms", clock.delay * 1000))
            // A steady connection is shown closer behind.
            var steady = PlaybackClock()
            for k in 0..<240 {
                steady.hear(hostTime: Double(k) / 30, at: Double(k) / 30 + 0.02)
                for _ in 0..<4 { steady.advance(dt: 1.0 / 120) }
            }
            check("a steady one is shown closer behind", abs(steady.delay - 0.055) < 0.003, String(format: "%.0f ms", steady.delay * 1000))
            check("a late snapshot is coasted through, but not for long", PlaybackClock.place(1.05, among: [0.9, 1.0])?.past == 0.05 && PlaybackClock.place(3, among: [0.9, 1.0])?.past == Float(PlaybackClock.coast))
        }

        // A remote player's input played at the pace it was made --------------------------------
        do {
            let g = Game(map: GameMap(id: .zarichne))
            g.settings.setBotCount(1, team: .attackers)
            g.settings.setBotCount(1, team: .defenders)
            g.setupTeams(player: CharacterRoster.fallback, name: "Host")
            g.startMatch()
            for s in g.soldiers { s.brain = nil }
            g.phase = .live
            let s = g.soldiers.first { !$0.isPlayer }!
            s.remoteControlled = true
            s.pos = float3(-80, 0, 0)
            s.vel = .zero
            // Sixty commands a second, walking east down the depot yard: none arrive, none, then three at once.
            var seq: UInt32 = 0
            var moved: [Float] = []
            for frame in 0..<144 {
                if frame % 3 == 2 {
                    for _ in 0..<3 {
                        seq += 1
                        s.pendingCommands.append((UserCmd(forward: 1, yaw: -.pi / 2, pitch: 0), 1.0 / 60, seq))
                    }
                }
                let before = s.pos
                g.update(dt: 1.0 / 60, playerCmd: UserCmd())
                if frame >= 72 { moved.append(length(s.pos - before)) }
            }
            let mean = moved.reduce(0, +) / Float(moved.count)
            check("input that arrives in bunches is played out evenly: they move every frame", mean > 0.05 && (moved.min() ?? 0) > mean * 0.8 && (moved.max() ?? 9) < mean * 1.2,
                  String(format: "%.1f to %.1f cm a frame", (moved.min() ?? 0) * 100, (moved.max() ?? 0) * 100))
            check("they are told of what has been played, not what has arrived", s.appliedCommand > 120 && s.appliedCommand < seq && seq - s.appliedCommand <= 4, "\(s.appliedCommand) of \(seq)")
            // A second's worth all at once, after a stall: caught up, not played a second late for ever after.
            for _ in 0..<60 {
                seq += 1
                s.pendingCommands.append((UserCmd(yaw: -.pi / 2, pitch: 0), 1.0 / 60, seq))
            }
            g.update(dt: 1.0 / 60, playerCmd: UserCmd())
            check("a pile of it is caught up at once", s.pendingCommands.reduce(Float(0)) { $0 + $1.dt } <= Game.inputSlack + 0.02, "\(s.pendingCommands.count) left waiting")
        }

        // Closing --------------------------------------------------------------------------
        let target = peer ?? 0
        server.drop(target)
        var sawLeave = false
        check("dropping a player reports they left", pump(2) {
            for e in server.drain() {
                if case let .left(p) = e, p == target { sawLeave = true }
            }
            return sawLeave
        })
        client.stop()
        server.stop()
        print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
        return failures == 0
    }
}
