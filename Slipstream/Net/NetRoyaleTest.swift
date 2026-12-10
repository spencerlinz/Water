import Foundation
import QuartzCore
import simd

/// `Slipstream --net-royale`: a whole battle royale on Austin between two copies of the game in one process, talking
/// over real UDP on loopback (port 0, so never the game's own) through a simulated bad link. The client's player is
/// driven by a bot brain through the same path a person's input takes. Checks that the two agree on the loot, the
/// ring, everyone's kit and the end, that the client's movement is predicted well, and that movement sounds arrive.
enum NetRoyaleTest {
    static func run() -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { failures += 1 }
        }
        let t0 = CACurrentMediaTime()
        let hostGame = Game(map: GameMap(id: .austin)), clientGame = Game(map: GameMap(id: .austin))
        // Someone who joins part way through, once the looting is well under way.
        let lateGame = Game(map: GameMap(id: .austin))
        print(String(format: "three Austins built in %.1f s", CACurrentMediaTime() - t0))
        hostGame.playerAutopilot = true
        // `--solo`: every soldier for themselves.
        let solo = CommandLine.arguments.contains("--solo")
        if solo { hostGame.settings.royaleSquadSize = 1 }

        let host = NetHost(game: hostGame, hostName: "Host", hostCharacter: "rook")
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
        let delay = 0.03, loss = 0.05
        host.server.simulatedDelay = delay
        host.server.simulatedLoss = loss
        let socket = NetClient(host: "127.0.0.1", port: host.server.boundPort)!
        socket.simulatedDelay = delay
        socket.simulatedLoss = loss
        let client = NetGameClient(client: socket, game: clientGame, name: "Kid", characterId: "osei")
        client.onMapChange = { print("unexpected map change to \($0)") }
        client.start()

        let dt: Float = 1 / 60
        var cmd: UserCmd?
        var late: NetGameClient?
        func step() {
            host.pump()
            if host.started { hostGame.update(dt: dt, playerCmd: nil) }
            host.flush(dt: dt)
            client.tick(dt: dt, cmd: cmd)
            if let late {
                let me = lateGame.player
                late.tick(dt: dt, cmd: me.flatMap { $0.alive ? $0.brain?.think(game: lateGame, dt: dt) : nil })
            }
        }
        var lateJoinedAt: Float?, lateSynced = false, lateLootSame = false, lateSoldier: (alive: Bool, squad: Int, hostSquad: Int, taken: Bool)?
        var lateBehindAfterSync = 0
        check("client reaches the lobby", wait(5) {
            step()
            return client.state == .lobby && client.lobby.players.count == 2
        })

        if solo { check("the client's lobby shows solo", client.lobby.squadSize == 1, "\(client.lobby.squadSize)") }
        host.beginMatch()
        check("client enters the match", wait(8) {
            step()
            return client.state == .playing
        })
        guard let hr = hostGame.royale, let cr = clientGame.royale, let you = clientGame.player else {
            check("both sides have a royale", false)
            return false
        }
        check("the client built the same match", cr.seed == hr.seed && cr.loot.count == hr.loot.count,
              "seed \(cr.seed == hr.seed ? "same" : "differs"), loot \(cr.loot.count) / \(hr.loot.count)")
        let lootSame = zip(hr.loot, cr.loot).allSatisfy { $0.type == $1.type && $0.gun == $1.gun && $0.count == $1.count && length($0.pos - $1.pos) < 0.01 }
        check("item for item", lootSame)
        let remote = hostGame.soldiers[you.id]
        if solo {
            let squads: Set<Int> = Set(hostGame.soldiers.map { $0.squad })
            let ownSquad: Bool = you.squad != hostGame.player.squad
            let isKid: Bool = remote.remoteControlled && remote.name == "Kid"
            let allAlone: Bool = cr.squadSize == 1 && squads.count == hostGame.soldiers.count
            check("solo: the client plays a squad of their own", ownSquad && isKid && allAlone, "id \(you.id) squad \(you.squad)")
        } else {
            check("the client plays a soldier in the first squad", you.squad == 0 && remote.remoteControlled && remote.name == "Kid", "id \(you.id) squad \(you.squad)")
        }
        check("rosters agree", hostGame.soldiers.map(\.name) == clientGame.soldiers.map(\.name))
        check("squads agree", hostGame.soldiers.map(\.squad) == clientGame.soldiers.map(\.squad))
        you.brain?.reset()

        var otherStates = Set<MoveState>(), ownStates = Set<MoveState>()
        var heardMoves = 0
        var downedSeen = Set<Int>(), revivesSeen = Set<Int>()
        clientGame.onSound = { s in
            if case .move(_, _, own: false) = s { heardMoves += 1 }
        }
        var hostSawHeal = false, hostSawUse = false
        var ringError: Float = 0, ringSamples = 0
        var lootMismatch = 0, lootSamples = 0, itemsBehind = 0, worstBehind = 0
        var groundError: Float = 0, groundSamples = 0
        // Squad by squad, once it is out: whom its dead watch, on the client against the host (`RoyaleSpectate.swift`).
        var watchSamples = 0, watchDiffer = 0
        var frames = 0
        var jumpedAt: Float?
        // As the client lands, the host puts a carbine down at its feet. The bot driving it finds its own loot well enough
        // in most matches, but not all: it can come down beside guns it can't get to (in a building with the door round
        // the block), or into a fight, and die without one. This way each match checks a pickup through the host: the
        // gun has to reach the client, and the client's Use the host. When it landed, the carbine (its loot index), and
        // when the host first saw it holding a long gun or wearing a plate.
        var landedAt: Float?, handed: Int?, handedSeen = false, armedAt: Float?
        // Before the third player joins, the host blows up a car and a hole in a wall (as well as whatever the bots do).
        var destroyedEarly = false
        // A FAL with its scope, put down and carried, once the match is under way: whether the client sees the scope.
        var scopeCheck: (soldier: Int, loot: Int, at: Float)?
        var scopeLootSeen = false, scopeCarriedSeen = false, scopeLooked = false
        // And calls an ANVIL down for a bot, which fires its plasma cannons now and then: the client sees both.
        var anvil: Mech?, anvilSeen = false, plasmaSeen = false
        // A little after, it brings a building down (every wall of its ground floor gone at once, as if to rockets), and
        // the client watches it come down stage by stage: what the host sends in the ten seconds before and the four
        // after, and at the end that everyone has the same parts down and the same rubble (`GameCollapse.swift`).
        var felled: Int32?, felledParts = 0
        // Towers brought down whole: one before the third player joins (sent it with the catch-up), one after (as it
        // comes down), and what it cost the host's upload in the 4 s after each.
        var towersFelled: [(b: Int32, at: Float, bytes: Int)] = []
        var overpass: (b: Int32, at: Float)?
        // Things out in the open the host breaks: a dozen before the third player joins and a dozen after.
        var piecesBroken: [(b: [Int32], at: Float)] = []
        var towerRates: [Double] = []
        // Against the host's upload in the 4 s before each (the second comes down with a third player in).
        var towerBefore: [Double] = []
        var sentLog: [(t: Float, bytes: Int)] = []
        var beforeCollapse: (time: Float, bytes: Int)?, collapseAt: (time: Float, bytes: Int)?
        var collapseRates: (before: Double, during: Double)?
        let start = CACurrentMediaTime()
        // What the host sends the one joiner, per second of the match, until the third player joins.
        var sentFrom: (time: Float, bytes: Int, packets: Int)?
        var sentRate: (kbit: Double, packets: Double)?
        // Big Austin's ring runs about 32 minutes, and squadmates bought back keep squads in it longer.
        while hr.phase != .ended && hr.time < 2200 && CACurrentMediaTime() - start < 600 {
            // The client's player: jumps a little way along the ship's line, then plays as a bot would.
            if you.kit.aboard {
                var c = UserCmd(yaw: you.yaw, pitch: you.pitch)
                c.jump = cr.shipT > 0.3 && frames % 2 == 0
                cmd = c
            } else if you.alive, let brain = you.brain {
                cmd = brain.think(game: clientGame, dt: dt)
            } else {
                cmd = UserCmd(yaw: you.yaw, pitch: you.pitch)
            }
            if jumpedAt == nil && !remote.kit.aboard { jumpedAt = hr.time }
            if cmd?.heal != nil || remote.kit.using != nil { hostSawHeal = hostSawHeal || remote.kit.using != nil }
            step()
            frames += 1
            if !destroyedEarly && hr.time > 140 && hr.phase == .live, let city = hostGame.map.city {
                destroyedEarly = true
                if let car = city.cars.cars.first(where: { hostGame.world.damage.current.wrecks[$0.prop] == nil }) {
                    hostGame.blowCar(car.prop, by: hostGame.player)
                }
                for b in city.boxes where Game.isWallBox(b) && b.flags & CityBox.interior == 0 && b.max.z - b.min.z > 4 && b.max.x - b.min.x < 0.4 && b.max.y - b.min.y > 2.6 {
                    let at = float3(b.max.x, b.min.y + 1.2, b.center.z)
                    if hostGame.blastWall(at: at, hit: RayHit(t: 0, position: at, normal: float3(1, 0, 0), isMetal: false), kind: Projectile.Kind.rocket.rawValue) != nil { break }
                }
            }
            if scopeCheck == nil && hr.time > 120 && hr.phase == .live,
               let bot = hostGame.soldiers.first(where: { $0 !== remote && $0.alive && !$0.kit.downed && !$0.kit.aboard && $0.mechID == nil && !$0.kit.suit && !$0.npc }) {
                var scoped = GunMods()
                scoped.sight = .sniper
                bot.equip(.fal, mag: 20, reserve: 0, mods: scoped)
                hr.addLoot(LootItem(type: .gun, gun: .fal, mods: scoped, pos: bot.pos + float3(0, 0.05, 0)))
                scopeCheck = (bot.id, hr.loot.count - 1, hr.time)
            }
            if let sc = scopeCheck, !scopeLooked, hr.time > sc.at + 3 {
                scopeLooked = true
                scopeLootSeen = sc.loot < cr.loot.count && cr.loot[sc.loot].gun == .fal && cr.loot[sc.loot].mods.sight == .sniper
                // Unless the bot has already swapped it or fallen.
                let h = hostGame.soldiers[sc.soldier], o = clientGame.soldiers[sc.soldier]
                let still = h.alive && h.primary == .fal && h.mods[0].sight == .sniper
                scopeCarriedSeen = !still || (o.primary == .fal && o.mods[0].sight == .sniper)
            }
            if anvil == nil && hr.time > 140 && hr.phase == .live,
               let bot = hostGame.soldiers.first(where: { $0.alive && !$0.npc && !$0.remoteControlled && !$0.isPlayer && !$0.kit.aboard && $0.mechID == nil
                                                     && !$0.kit.downed && hostGame.ownMech($0) == nil }) {
                hostGame.mechSerial += 1
                // Standing on open ground near them (not on them).
                var at = bot.pos
                for k in 0..<16 {
                    let ang = Float(k) * 0.785
                    let q = bot.pos + float3(cos(ang), 0, sin(ang)) * (12 + Float(k / 8) * 8)
                    let g = hostGame.mechGround(q + float3(0, 3, 0))
                    if abs(g - bot.pos.y) < 2, !hostGame.mechBlocked(float3(q.x, g, q.z), .anvil) { at = float3(q.x, g, q.z); break }
                }
                let a = Mech(id: hostGame.mechSerial, owner: bot.id, squad: bot.squad, at: at, yaw: bot.yaw, kind: .anvil)
                a.features = .all
                a.health = a.spec.maxHealth
                a.dropT = 0
                hostGame.mechs.append(a)
                anvil = a
            }
            if let a = anvil, frames % 45 == 0, hostGame.mechs.contains(where: { $0 === a }), a.landed, let owner = hostGame.soldier(a.owner) {
                hostGame.firePlasma(owner, a, hostGame.pose(of: a), side: frames % 90 == 0 ? 0 : 1)
            }
            if beforeCollapse == nil && hr.time > 133 && hr.phase == .live { beforeCollapse = (hr.time, host.server.sentBytes) }
            if felled == nil && hr.time > 143 && hr.phase == .live, let st = hostGame.map.city?.structure {
                // The first building of two storeys or more with nobody in it or beside it.
                let clear = st.buildings.indices.first { b in
                    let bd = st.buildings[b]
                    guard !bd.tower, bd.storeys >= 2, bd.bounds.min.x <= bd.bounds.max.x else { return false }
                    return !hostGame.soldiers.contains { $0.alive && $0.pos.x > bd.x0 - 10 && $0.pos.x < bd.x1 + 10 && $0.pos.z > bd.z0 - 10 && $0.pos.z < bd.z1 + 10 }
                }
                if let b = clear {
                    let walls = st.buildings[b].parts.filter { id in
                        let q = st.bounds(id)
                        return st.info(id).kind.isWall && st.info(id).storey == 0 && q.min.x <= q.max.x
                    }
                    felled = Int32(b)
                    collapseAt = (hr.time, host.server.sentBytes)
                    hostGame.bringDown(Int32(b), walls, by: -1)
                }
            }
            if sentLog.last.map({ hr.time - $0.t >= 0.5 }) ?? true { sentLog.append((hr.time, host.server.sentBytes)) }
            if (towersFelled.isEmpty && hr.time > 146 || towersFelled.count == 1 && hr.time > 165) && hr.phase == .live,
               let st = hostGame.map.city?.structure {
                // The tallest tower with nobody near it: more than two fifths of the sections at its foot broken.
                let clear = st.buildings.indices.filter { b in
                    let bd = st.buildings[b]
                    guard bd.tower, bd.bounds.min.x <= bd.bounds.max.x, !towersFelled.contains(where: { $0.b == Int32(b) }),
                          hostGame.world.damage.current.fallen[Int32(b)] == nil else { return false }
                    return !hostGame.soldiers.contains { $0.alive && $0.pos.x > bd.x0 - 40 && $0.pos.x < bd.x1 + 40 && $0.pos.z > bd.z0 - 40 && $0.pos.z < bd.z1 + 40 }
                }.max { st.buildings[$0].roofTop - st.buildings[$0].base < st.buildings[$1].roofTop - st.buildings[$1].base }
                if let b = clear {
                    let foot = st.buildings[b].parts.filter { st.info($0).kind == .block && st.info($0).storey == 0 && st.bounds($0).min.x <= st.bounds($0).max.x }
                    let take = Int((Float(foot.count) * (1 - SupportGraph.towerHold)).rounded(.down)) + 1
                    towersFelled.append((Int32(b), hr.time, host.server.sentBytes))
                    if let ago = sentLog.last(where: { $0.t <= hr.time - 4 }) {
                        towerBefore.append(Double(host.server.sentBytes - ago.bytes) * 8 / 1000 / Double(hr.time - ago.t))
                    }
                    hostGame.bringDown(Int32(b), Array(foot.prefix(take)), by: -1)
                }
            }
            if overpass == nil && hr.time > 147 && hr.phase == .live, let st = hostGame.map.city?.structure,
               let bi = st.buildings.indices.first(where: { st.buildings[$0].bridge }) {
                // The overpass: both columns of a row under its upper deck with nobody near, and that deck comes down on
                // the lower one.
                var byZ: [Int: [UInt32]] = [:]
                for c in st.buildings[bi].parts where st.info(c).kind == .column && st.info(c).storey == 1 {
                    let q = st.bounds(c)
                    guard q.min.x <= q.max.x else { continue }
                    byZ[Int(((q.min.z + q.max.z) * 0.5).rounded()), default: []].append(c)
                }
                if let z = byZ.keys.sorted().first(where: { z in
                    byZ[z]!.count == 2 && z > -900 && z < 0
                        && !hostGame.soldiers.contains { $0.alive && abs($0.pos.z - Float(z)) < 60 && abs($0.pos.x - 560) < 50 }
                }) {
                    overpass = (Int32(bi), hr.time)
                    hostGame.bringDown(Int32(bi), byZ[z]!, by: -1)
                }
            }
            if piecesBroken.count < 2 && hr.phase == .live && hr.time > (piecesBroken.isEmpty ? 144 : 153), let st = hostGame.map.city?.structure {
                let down = hostGame.world.damage.current.down
                let free = st.buildings.indices.filter { b in
                    let bd = st.buildings[b]
                    guard bd.piece, !down.contains(bd.foundation + 1) else { return false }
                    return !hostGame.soldiers.contains { $0.alive && $0.pos.x > bd.x0 - 15 && $0.pos.x < bd.x1 + 15 && $0.pos.z > bd.z0 - 15 && $0.pos.z < bd.z1 + 15 }
                }
                let pick = stride(from: piecesBroken.count * 7, to: free.count, by: Swift.max(1, free.count / 12)).prefix(12).map { Int32(free[$0]) }
                for b in pick { hostGame.bringDown(b, [st.buildings[Int(b)].foundation + 1], by: -1) }
                piecesBroken.append((pick, hr.time))
            }
            if let t = towersFelled.last, towerRates.count < towersFelled.count, hr.time > t.at + 4 {
                towerRates.append(Double(host.server.sentBytes - t.bytes) * 8 / 1000 / Double(hr.time - t.at))
            }
            if collapseRates == nil, let a = collapseAt, let p = beforeCollapse, hr.time > a.time + 4 {
                collapseRates = (Double(a.bytes - p.bytes) * 8 / 1000 / Double(a.time - p.time), Double(host.server.sentBytes - a.bytes) * 8 / 1000 / Double(hr.time - a.time))
                felledParts = felled.flatMap { hostGame.world.damage.current.fallen[$0]?.parts.count } ?? 0
            }
            if clientGame.mechs.contains(where: { $0.isAnvil && $0.features == .all }) { anvilSeen = true }
            if clientGame.projectiles.contains(where: { $0.kind == .plasma }) { plasmaSeen = true }
            if sentFrom == nil { sentFrom = (hr.time, host.server.sentBytes, host.server.sentPackets) }
            // A third player joins once everyone has landed and the loot has been picked over for a while.
            if late == nil && hr.time > 150 && hr.phase == .live {
                if let f = sentFrom, hr.time > f.time {
                    let span = Double(hr.time - f.time)
                    sentRate = (Double(host.server.sentBytes - f.bytes) * 8 / 1000 / span, Double(host.server.sentPackets - f.packets) / span)
                }
                let socket = NetClient(host: "127.0.0.1", port: host.server.boundPort)!
                socket.simulatedDelay = delay
                socket.simulatedLoss = loss
                let c = NetGameClient(client: socket, game: lateGame, name: "Late", characterId: "hale")
                c.onMapChange = { print("unexpected map change to \($0)") }
                c.start()
                late = c
                lateJoinedAt = hr.time
                print(String(format: "a third player joins at %.0f s, with %d items changed since the start", hr.time, hr.changedLoot.count))
            }
            if let c = late, lateSoldier == nil, c.state == .playing, let me = lateGame.player, let s = hostGame.soldiers.first(where: { $0.name == "Late" }) {
                lateSoldier = (s.alive, s.squad, hostGame.player.squad, s.remoteControlled && me.id == s.id)
                me.brain?.reset()
            }
            if late != nil && !lateSynced, let peer = host.peers.last, !host.syncingLoot(peer), lateSoldier != nil {
                lateSynced = true
                // Once it has the catch-up, the late player's loot is the host's but for what is still on its way.
                _ = wait(0.5) {
                    step()
                    return false
                }
                if let lr = lateGame.royale {
                    lateBehindAfterSync = abs(lr.loot.count - hr.loot.count) + zip(hr.loot, lr.loot).filter { $0.taken != $1.taken || $0.count != $1.count }.count
                    lateLootSame = lateBehindAfterSync <= 12
                }
            }
            if you.alive && !you.kit.aboard { ownStates.insert(you.moveState) }
            for s in clientGame.soldiers where s !== you && s.alive && !s.kit.aboard { otherStates.insert(s.moveState) }
            for s in clientGame.soldiers where s.alive && s.kit.downed { downedSeen.insert(s.id) }
            for s in clientGame.soldiers where s.kit.reviver >= 0 { revivesSeen.insert(s.id) }
            if landedAt == nil && remote.alive && !remote.kit.aboard && remote.onGround {
                landedAt = hr.time
                if remote.primary == nil && remote.kit.plate == 0 {
                    let ahead = normalize(float3(remote.forward.x, 0, remote.forward.z) + float3(0.001, 0, 0))
                    hr.addLoot(LootItem(type: .gun, gun: .carbine, pos: remote.pos + ahead * 0.5 + float3(0, 0.05, 0)))
                    handed = hr.loot.count - 1
                }
            }
            // Once the client has heard of it, its bot looks round again (it may have set off for something else).
            if let h = handed, !handedSeen, h < cr.loot.count, cr.loot[h].gun == .carbine {
                handedSeen = true
                you.brain?.reset()
            }
            if remote.primary != nil || remote.kit.plate > 0 {
                hostSawUse = true
                if armedAt == nil { armedAt = hr.time }
            }
            if you.alive && remote.alive && !you.kit.aboard && !remote.kit.aboard && you.moveState == .ground && remote.moveState == .ground {
                groundError += length(you.pos - remote.pos)
                groundSamples += 1
            }
            if frames % 60 == 0 {
                ringError += abs(cr.radius - hr.radius) + length(cr.center - hr.center)
                ringSamples += 1
                lootSamples += 1
                // How many items the client has yet to hear about: one in flight is normal with 100 players looting.
                let behind = abs(cr.loot.count - hr.loot.count) + zip(hr.loot, cr.loot).filter { $0.taken != $1.taken || $0.count != $1.count }.count
                if behind > 0 { lootMismatch += 1 }
                itemsBehind += behind
                worstBehind = Swift.max(worstBehind, behind)
                if hr.phase == .live {
                    let centre = float3(hr.center.x, 0, hr.center.y)
                    for sq in 0..<hr.squadCount where !hostGame.royaleSquadIn(sq) {
                        watchSamples += 1
                        if hostGame.royaleWatchedSquad(from: sq, near: centre) != clientGame.royaleWatchedSquad(from: sq, near: centre) { watchDiffer += 1 }
                    }
                }
            }
            Thread.sleep(forTimeInterval: 0.0012)
        }
        // Let the last of it arrive.
        cmd = nil
        _ = wait(1.5) {
            step()
            return false
        }
        print(String(format: "match: %.0f s of play, %d frames, in %.0f s; the client jumped at %.0f s", hr.time, frames, CACurrentMediaTime() - start, jumpedAt ?? -1))
        check("the match ends with a winner", hr.phase == .ended && hr.winnerSquad != nil, "\(hr.phase)")
        check("someone can join a royale part way through", lateJoinedAt != nil && lateSoldier != nil,
              lateJoinedAt.map { String(format: "joined at %.0f s", $0) } ?? "never tried")
        if let ls = lateSoldier {
            check("they take over a bot still standing, in the host's squad if one is left there", ls.alive && ls.taken,
                  "squad \(ls.squad), the host's \(ls.hostSquad)")
        }
        check("and are sent the loot as it is, which then agrees with the host's", lateSynced && lateLootSame, "\(lateBehindAfterSync) items differ just after")
        if let lr = lateGame.royale {
            let lateFinal = lr.loot.count == hr.loot.count && zip(hr.loot, lr.loot).allSatisfy { $0.taken == $1.taken && $0.count == $1.count && $0.type == $1.type }
            check("the late player's loot agrees at the end too", lateFinal, "\(lr.loot.count) / \(hr.loot.count) items")
            check("down to the scopes on the guns", zip(hr.loot, lr.loot).allSatisfy { $0.mods == $1.mods },
                  "\(zip(hr.loot, lr.loot).filter { $0.mods != $1.mods }.count) differ")
        }
        // What was destroyed: the same cars wrecked and the same holes, for the client and for the one who joined late.
        let hostDamage = hostGame.world.damage.current, clientDamage = clientGame.world.damage.current
        // In whatever order they came: someone joining part way hears of the newest before the catch-up arrives.
        func sameHoles(_ a: [WallHole], _ b: [WallHole]) -> Bool { a.sorted { $0.seed < $1.seed } == b.sorted { $0.seed < $1.seed } }
        check("the client has the same cars wrecked and holes blown as the host", destroyedEarly && !hostDamage.holes.isEmpty && !hostDamage.wrecks.isEmpty
              && sameHoles(clientDamage.holes, hostDamage.holes) && Set(clientDamage.wrecks.keys) == Set(hostDamage.wrecks.keys),
              "\(hostDamage.wrecks.count) wrecks, \(hostDamage.holes.count) holes on the host; \(clientDamage.wrecks.count), \(clientDamage.holes.count) on the client")
        let lateDamage = lateGame.world.damage.current
        check("and so does the one who joined part way, sent what was destroyed before they came", sameHoles(lateDamage.holes, hostDamage.holes)
              && Set(lateDamage.wrecks.keys) == Set(hostDamage.wrecks.keys), "\(lateDamage.wrecks.count) wrecks, \(lateDamage.holes.count) holes")
        // Buildings: the one the host brought down, and any parts of others the bots' rockets and grenades did.
        func downParts(_ d: CityDamage.State) -> Set<UInt32> { Set(d.fallen.values.flatMap(\.parts)) }
        func heaps(_ d: CityDamage.State) -> [Int32: Int] { d.fallen.mapValues { $0.heap.vertices.count } }
        let hostDown = downParts(hostDamage)
        check("a building the host brings down comes down for the client too, part for part, with the same rubble",
              felled.map { hostDamage.fallen[$0] != nil } ?? false && felledParts > 20 && downParts(clientDamage) == hostDown && heaps(clientDamage) == heaps(hostDamage),
              "\(felledParts) parts of it down 4 s in; \(hostDown.count) parts of \(hostDamage.fallen.count) buildings down on the host, \(downParts(clientDamage).count) on the client")
        check("and for the one who joined part way, sent what had come down before they came",
              downParts(lateDamage) == hostDown && heaps(lateDamage) == heaps(hostDamage), "\(downParts(lateDamage).count) parts down")
        // The towers: every section down on all three, the same rubble, the second seen coming down by the one who joined.
        let towerParts = towersFelled.map { t in hostGame.map.city?.structure.map { st in st.buildings[Int(t.b)].parts.filter { st.info($0).kind == .block }.count } ?? 0 }
        let towersDown = towersFelled.enumerated().map { k, t in (hostDamage.fallen[t.b]?.parts.filter { id in hostGame.map.city?.structure?.info(id).kind == .block }.count ?? 0) == towerParts[k] }
        check("towers the host brings down come down whole for the client and the one who joined part way, with the same rubble",
              towersFelled.count == 2 && towersDown.allSatisfy { $0 }
                && towersFelled.allSatisfy { t in clientDamage.fallen[t.b]?.parts.count == hostDamage.fallen[t.b]?.parts.count
                    && lateDamage.fallen[t.b]?.parts.count == hostDamage.fallen[t.b]?.parts.count
                    && clientDamage.fallen[t.b]?.heap.vertices.count == hostDamage.fallen[t.b]?.heap.vertices.count
                    && lateDamage.fallen[t.b]?.heap.vertices.count == hostDamage.fallen[t.b]?.heap.vertices.count },
              towersFelled.enumerated().map { k, t in
                  String(format: "%d sections at %.0f s (%@ the third player joined), %d rubble vertices; %.0f kbit/s up in the 4 s after", towerParts[k], t.at,
                         t.at < (lateJoinedAt ?? .greatestFiniteMagnitude) ? "before" : "after", hostDamage.fallen[t.b]?.heap.vertices.count ?? 0,
                         k < towerRates.count ? towerRates[k] : -1)
              }.joined(separator: "; "))
        if let o = overpass, let st = hostGame.map.city?.structure {
            let spans = hostDamage.fallen[o.b]?.parts.filter { st.info($0).kind == .deck } ?? []
            func same(_ d: CityDamage.State) -> Bool {
                Set(d.fallen[o.b]?.parts ?? []) == Set(hostDamage.fallen[o.b]?.parts ?? []) && d.fallen[o.b]?.heap.vertices.count == hostDamage.fallen[o.b]?.heap.vertices.count
            }
            check("a stretch of the overpass the host brings down comes down for the client and the one who joined part way, with the same rubble",
                  spans.count == 4 && same(clientDamage) && same(lateDamage),
                  String(format: "%d spans of deck down at %.0f s, %d rubble vertices", spans.count, o.at, hostDamage.fallen[o.b]?.heap.vertices.count ?? 0))
        } else {
            check("a stretch of the overpass the host brings down comes down for the client and the one who joined part way", false, "never brought down")
        }
        if piecesBroken.count == 2, let st = hostGame.map.city?.structure {
            let ids = piecesBroken.flatMap(\.b).map { st.buildings[Int($0)].foundation + 1 }
            let riders = ids.flatMap { st.riderProps[$0] ?? [] }
            func broke(_ d: CityDamage.State) -> Bool { ids.allSatisfy { d.down.contains($0) } && riders.allSatisfy { d.gone.contains($0) } }
            check("things out in the open the host breaks, before and after the third player joined, break for the client and for them too, with what was on them",
                  !ids.isEmpty && broke(hostDamage) && broke(clientDamage) && broke(lateDamage),
                  String(format: "%d pieces at %.0f and %.0f s, %d props on them", ids.count, piecesBroken[0].at, piecesBroken[1].at, riders.count))
        } else {
            check("things out in the open the host breaks break for the client and the one who joined part way", false, "never broken")
        }
        check("bringing down a tower costs the host no more upload than before it",
              towerRates.count == 2 && towerBefore.count == 2 && zip(towerRates, towerBefore).allSatisfy { $0 < $1 * 1.25 + 40 },
              zip(towerRates, towerBefore).map { String(format: "%.0f kbit/s in the 4 s after, %.0f in the 4 s before", $0, $1) }.joined(separator: "; "))
        if let cr = collapseRates {
            check("bringing it down costs the host no more upload than before", cr.during < 1300 && cr.during < cr.before * 1.25 + 40,
                  String(format: "%.0f kbit/s in the 4 s after, %.0f in the 10 s before", cr.during, cr.before))
        } else {
            check("bringing it down costs the host no more upload than before", false, "never brought down")
        }
        check("the client sees an ANVIL as the host has it, and the bolts from its plasma cannons fly", anvilSeen && plasmaSeen,
              "ANVIL \(anvilSeen ? "seen" : "not seen"), bolts \(plasmaSeen ? "seen" : "not seen")")
        check("the client hears it's over", cr.phase == .ended && clientGame.matchOver && cr.winnerSquad == hr.winnerSquad && !clientGame.banner.isEmpty, "\(cr.phase) \"\(clientGame.banner)\"")
        check("the client's jump from the ship reached the host", jumpedAt != nil && (jumpedAt ?? 999) < 200)
        var picked = "gun \(remote.primary.map { "\($0)" } ?? "none"), plate \(remote.kit.plate)"
        if let a = armedAt, let l = landedAt { picked += String(format: ", %.1f s after it landed", a - l) }
        if handed == nil { picked += "; nothing put down for it" } else if !handedSeen { picked += "; the carbine put down for it never reached it" }
        check("the client picked things up through the host", hostSawUse, picked)
        let finalLoot = cr.loot.count == hr.loot.count && zip(hr.loot, cr.loot).allSatisfy { $0.taken == $1.taken && $0.count == $1.count && $0.type == $1.type }
        check("the loot agrees at the end", finalLoot, "\(cr.loot.count) / \(hr.loot.count) items")
        check("a FAL put down with its scope reaches the client scoped", scopeLooked && scopeLootSeen)
        check("and a bot carrying one is seen with it", scopeLooked && scopeCarriedSeen)
        check("the scopes and the rest of the gunsmith's work on the loot agree at the end", zip(hr.loot, cr.loot).allSatisfy { $0.mods == $1.mods },
              "\(zip(hr.loot, cr.loot).filter { $0.mods != $1.mods }.count) differ")
        // A sample is behind when any one of thousands of items has changed and not yet arrived: with an item on every
        // floor of every building, that's often. What matters is that it's only ever a few, briefly: the average. At
        // worst a whole squad's kits spill at once, each a death box of up to 14 items (the box, two kinds of rounds,
        // four heals, a plate, frags, two guns and the cash: `dropKit`), so three of them and a few more in flight.
        check("and rarely lags", worstBehind <= 3 * 14 + 5 && Double(itemsBehind) / Double(Swift.max(lootSamples, 1)) < 1.5,
              String(format: "%d of %d samples had something in flight; %.2f items behind on average, %d at worst", lootMismatch, lootSamples,
                     Double(itemsBehind) / Double(Swift.max(lootSamples, 1)), worstBehind))
        let meanRing = ringSamples > 0 ? ringError / Float(ringSamples) : 99
        check("the ring agrees", meanRing < 2, String(format: "mean %.2f m", meanRing))
        let kitsSame = zip(hostGame.soldiers, clientGame.soldiers).allSatisfy {
            $0.kit.ammo == $1.kit.ammo && $0.kit.consumables == $1.kit.consumables && $0.kit.plate == $1.kit.plate && $0.alive == $1.alive && $0.kit.placement == $1.kit.placement
        }
        let kitDiffer = zip(hostGame.soldiers, clientGame.soldiers).filter {
            $0.kit.ammo != $1.kit.ammo || $0.kit.consumables != $1.kit.consumables || $0.kit.plate != $1.kit.plate || $0.alive != $1.alive || $0.kit.placement != $1.kit.placement
        }.prefix(3).map { h, c in
            "\(h.name)\(h.npc ? " (npc)" : ""): ammo \(h.kit.ammo)/\(c.kit.ammo) heals \(h.kit.consumables)/\(c.kit.consumables) plate \(h.kit.plate)/\(c.kit.plate) alive \(h.alive)/\(c.alive) placed \(h.kit.placement)/\(c.kit.placement)"
        }
        check("everyone's kit and placing agree", kitsSame, kitDiffer.joined(separator: "; "))
        // Who wiped out whom, from the kill events alone: the dead follow it from squad to squad, with no free camera.
        check("the client knows which squad wiped out which, as the host does", !hr.wipedBy.isEmpty && cr.wipedBy == hr.wipedBy,
              "\(hr.wipedBy.count) squads on the host, \(cr.wipedBy.count) on the client, \(hr.wipedBy.filter { cr.wipedBy[$0.key] != $0.value }.count) differ")
        check("so a dead player there watches the same squad as the host would have them watch", watchSamples > 0 && watchDiffer * 20 <= watchSamples,
              "\(watchDiffer) of \(watchSamples) samples differ (a death on its way)")
        if let lr = lateGame.royale {
            check("and the one who joined late knows it for every squad hit since", !lr.wipedBy.isEmpty && lr.wipedBy.allSatisfy { hr.wipedBy[$0.key] == $0.value },
                  "\(lr.wipedBy.count) squads, \(lr.wipedBy.filter { hr.wipedBy[$0.key] != $0.value }.count) differ")
        }
        check("the client sees others skydive, run and more", otherStates.isSuperset(of: [.skydive, .ground, .air]), otherStates.map { "\($0)" }.sorted().joined(separator: " "))
        check("the client's own movement goes through the new states", ownStates.isSuperset(of: [.skydive, .ground]), ownStates.map { "\($0)" }.sorted().joined(separator: " "))
        check("movement sounds arrive from others", heardMoves > 20, "\(heardMoves)")
        let knocksInFeed = clientGame.killFeed.filter(\.knock).count
        if solo {
            let noKnocks: Bool = hr.statsKnocks == 0 && downedSeen.isEmpty
            check("solo: nobody is knocked down, only killed", noKnocks, "\(hr.statsKnocks) knocks")
        } else {
            check("the client sees soldiers knocked down", downedSeen.count > 5, "\(downedSeen.count) seen down, \(hr.statsKnocks) knocks on the host, \(knocksInFeed) in the feed now")
            check("and revives under way", !revivesSeen.isEmpty, "\(revivesSeen.count) soldiers revived or being revived; \(hr.statsRevives) revives on the host")
        }
        let meanGround = groundSamples > 0 ? groundError / Float(groundSamples) : 99
        // The client is ahead of the host by the link's delay, and this test runs several times faster than real time,
        // so that delay spans far more game time than it would in play. What prediction gets wrong is the correction.
        print(String(format: "on foot the client is ahead of the host by %.2f m on average (%d frames)", meanGround, groundSamples))
        check("prediction corrections stay small", client.averageCorrection < 0.25, String(format: "mean %.3f m, largest %.2f m", client.averageCorrection, client.largestCorrection))
        print("host heals seen: \(hostSawHeal)")

        host.endMatch(result: "done")
        check("back to the lobby", wait(5) {
            step()
            return client.state == .lobby
        }, "\(client.state)")
        client.stop()
        late?.stop()
        // A hundred and fifty soldiers, every one of them in every snapshot, was 5.4 Mbit/s of the host's upload for each
        // joiner; 0.86 sent as often as each can tell (`SnapshotThinning`).
        if let r = sentRate {
            check("a joiner costs the host little upload, even with a hundred in the match", !SnapshotThinning.on || r.kbit < 1300,
                  String(format: "%.0f kbit/s in %.0f packets a second, %d soldiers%@", r.kbit, r.packets, hostGame.soldiers.count, SnapshotThinning.on ? "" : " (all in every snapshot)"))
        }
        let sentMean = host.server.sentPackets > 0 ? Double(host.server.sentBytes) / Double(host.server.sentPackets) : 0
        check("nothing the host sends is too big for one Wi-Fi frame", host.server.fragmentedSent == 0,
              String(format: "%d of %d too big, the biggest %d bytes, %.0f on average", host.server.fragmentedSent, host.server.sentPackets, host.server.largestSent, sentMean))
        host.stop()
        print(failures == 0 ? "ALL ONLINE ROYALE CHECKS PASSED" : "\(failures) FAILED")
        return failures == 0
    }
}
