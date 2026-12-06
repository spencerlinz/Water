import Foundation
import QuartzCore
import simd

/// `Slipstream --net-zombies`: zombie mode on Timberfall at night between two copies of the game in one process, over
/// real UDP on loopback (port 0, so never the game's own) through a simulated bad link, and a third who joins part way.
/// The client's player is driven by a bot brain through the same path a person's input takes. Checks that both build
/// the same night (the squad, the pool of the dead and every one of their looks), that the waves, the dead and their
/// claws agree as the night goes on, that someone joining takes over one of the squad and not one of the dead, and that
/// both hear the night is over when the whole squad is down.
enum NetZombieTest {
    static func run() -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { failures += 1 }
        }
        let t0 = CACurrentMediaTime()
        let hostGame = Game(map: GameMap(id: .timberfallNight)), clientGame = Game(map: GameMap(id: .timberfallNight))
        let lateGame = Game(map: GameMap(id: .timberfallNight))
        print(String(format: "three Timberfalls at night built in %.1f s", CACurrentMediaTime() - t0))
        hostGame.playerAutopilot = true
        hostGame.settings.zombieSquad = 15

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
                late.tick(dt: dt, cmd: me.flatMap { $0.alive && !$0.kit.downed ? $0.brain?.think(game: lateGame, dt: dt) : nil })
            }
        }
        check("client reaches the lobby", wait(5) {
            step()
            return client.state == .lobby && client.lobby.players.count == 2
        })
        check("the client's lobby shows the squad's size", client.lobby.squadSize == 15, "\(client.lobby.squadSize)")
        host.beginMatch()
        check("client enters the match", wait(8) {
            step()
            return client.state == .playing
        })
        guard let hr = hostGame.royale, let hz = hr.zombies, let cr = clientGame.royale, let cz = cr.zombies, let you = clientGame.player else {
            check("both sides have a zombie night", false)
            return false
        }
        check("both are in zombie mode", hostGame.zombieMode && clientGame.zombieMode)
        check("the client built the same night", cr.seed == hr.seed && cr.loot.count == hr.loot.count,
              "seed \(cr.seed == hr.seed ? "same" : "differs"), loot \(cr.loot.count) / \(hr.loot.count)")
        let remote = hostGame.soldiers[you.id]
        let squad = hostGame.soldiers.filter { !$0.npc }
        check("one squad of fifteen, the client in it", squad.count == 15 && Set(squad.map(\.squad)).count == 1 && you.squad == squad[0].squad
              && remote.remoteControlled && remote.name == "Kid", "\(squad.count) in the squad, the client's id \(you.id)")
        check("rosters agree", hostGame.soldiers.map(\.name) == clientGame.soldiers.map(\.name))
        check("squads agree", hostGame.soldiers.map(\.squad) == clientGame.soldiers.map(\.squad))
        let hostPool = hostGame.soldiers.filter { $0.zombie != nil }, clientPool = clientGame.soldiers.filter { $0.zombie != nil }
        check("the same pool of the dead, each kind in the same places", hostPool.count == Zombies.pool && clientPool.map(\.id) == hostPool.map(\.id)
              && zip(hostPool, clientPool).allSatisfy { $0.zombie?.kind == $1.zombie?.kind }, "\(clientPool.count) / \(hostPool.count)")
        check("every one of them looking the same on both", zip(hostPool, clientPool).allSatisfy { $0.zombieLook != nil && $0.zombieLook == $1.zombieLook }
              && hostGame.characterIDs == clientGame.characterIDs)
        you.brain?.reset()

        // As the night goes on: the wave and its count, every second; who of the dead is up and where, against the host.
        var netSamples = 0, netDiffer = 0, worstLeft = 0, worstKilled = 0
        var aliveSamples = 0, aliveDiffer = 0
        var posErrors: [Float] = []
        // The one furthest off, to say what it was doing.
        var worstPos: Float = 0, worstWhat = ""
        // When each of the dead was last sent in on the host: the client hears of it a moment later, so for that moment
        // it is still where it lay in the pool.
        var sentInAt: [Int: Float] = [:], hostUp = Set<Int>()
        var hostSwings = 0, clientSwings = 0
        var clientDeaths = 0, clientWaves = Set<Int>(), clientPhases = Set<UInt8>()
        var wasUp = Set<Int>()
        var lateJoinedAt: Float?, lateSoldier: (npc: Bool, squad: Int, taken: Bool)?
        var lateLooksSame = false
        var frames = 0
        let start = CACurrentMediaTime()
        while hz.wave < 3 && hr.time < 400 && CACurrentMediaTime() - start < 300 {
            if you.alive && !you.kit.downed, let brain = you.brain {
                cmd = brain.think(game: clientGame, dt: dt)
            } else {
                cmd = UserCmd(yaw: you.yaw, pitch: you.pitch)
            }
            // Every ten seconds of a wave, one of the dead is put within reach of whoever it is after, so that it claws
            // at them whether or not the squad would have let it get that close.
            if hz.phase == .wave && frames % 600 == 0,
               let z = hostPool.first(where: { $0.alive && hostGame.soldier($0.zombieMind.target).map { $0.alive && !$0.npc } ?? false }),
               let v = hostGame.soldier(z.zombieMind.target) {
                var away = float3(z.pos.x - v.pos.x, 0, z.pos.z - v.pos.z)
                away = length(away) > 0.01 ? normalize(away) : float3(1, 0, 0)
                z.pos = v.pos + away * 0.8
                z.vel = .zero
            }
            step()
            frames += 1
            for s in hostPool where s.zombieMind.swinging { hostSwings += 1 }
            for s in clientPool where s.zombieMind.swinging { clientSwings += 1 }
            for s in hostPool {
                if s.alive { if hostUp.insert(s.id).inserted { sentInAt[s.id] = hr.time } } else { hostUp.remove(s.id) }
            }
            for s in clientPool {
                if s.alive { wasUp.insert(s.id) } else if wasUp.remove(s.id) != nil { clientDeaths += 1 }
            }
            clientWaves.insert(cz.wave)
            clientPhases.insert(cz.phase.rawValue)
            // Someone joins in the first wave's breather after it.
            if late == nil && hz.wave == 1 && hz.phase == .breather {
                let socket = NetClient(host: "127.0.0.1", port: host.server.boundPort)!
                socket.simulatedDelay = delay
                socket.simulatedLoss = loss
                let c = NetGameClient(client: socket, game: lateGame, name: "Late", characterId: "hale")
                c.onMapChange = { print("unexpected map change to \($0)") }
                c.start()
                late = c
                lateJoinedAt = hr.time
                print(String(format: "a third player joins at %.0f s, in the breather after wave 1", hr.time))
            }
            if let c = late, lateSoldier == nil, c.state == .playing, let me = lateGame.player, let s = hostGame.soldiers.first(where: { $0.name == "Late" }) {
                lateSoldier = (s.npc, s.squad, s.remoteControlled && me.id == s.id)
                lateLooksSame = lateGame.soldiers.map(\.zombieLook) == hostGame.soldiers.map(\.zombieLook) && lateGame.characterIDs == hostGame.characterIDs
                me.brain?.reset()
            }
            if frames % 60 == 0 {
                netSamples += 1
                let h = hostGame.zombieNet(hz), c = clientGame.zombieNet(cz)
                // The count can be a kill or two behind; the wave and whether it's on can be behind for a moment, at the turn.
                if h.wave != c.wave || h.phase != c.phase { netDiffer += 1 } else { worstLeft = Swift.max(worstLeft, abs(Int(h.left) - Int(c.left))) }
                worstKilled = Swift.max(worstKilled, abs(Int(h.killed) - Int(c.killed)))
                for (h, c) in zip(hostPool, clientPool) {
                    aliveSamples += 1
                    if h.alive != c.alive { aliveDiffer += 1 }
                    if h.alive && c.alive && hr.time - (sentInAt[h.id] ?? 0) > 1 {
                        let e = length(float2(h.pos.x - c.pos.x, h.pos.z - c.pos.z))
                        posErrors.append(e)
                        if e > worstPos {
                            worstPos = e
                            worstWhat = String(format: "; worst: %@ %d at %.0f s, up %.1f s, host (%.1f, %.1f, %.1f) %@, client (%.1f, %.1f, %.1f) %@",
                                               h.zombie?.kind.name ?? "?", h.id, hr.time, hr.time - (sentInAt[h.id] ?? 0),
                                               h.pos.x, h.pos.y, h.pos.z, h.motion.climbing ? "climbing" : h.onGround ? "on the ground" : "in the air",
                                               c.pos.x, c.pos.y, c.pos.z, c.motion.climbing ? "climbing" : c.onGround ? "on the ground" : "in the air")
                        }
                    }
                }
            }
            Thread.sleep(forTimeInterval: 0.0012)
        }
        print(String(format: "the night: %.0f s of play, %d frames, in %.0f s; wave %d", hr.time, frames, CACurrentMediaTime() - start, hz.wave))
        // Let the last of it arrive.
        cmd = nil
        _ = wait(0.5) {
            step()
            return false
        }
        check("the waves come for the client too", clientWaves.isSuperset(of: [1, 2]) && clientPhases.count == 2,
              "waves \(clientWaves.sorted()), \(clientPhases.count) phases")
        check("the wave and whether it's on agree", netSamples > 0 && netDiffer * 25 <= netSamples, "\(netDiffer) of \(netSamples) seconds differ (at the turn)")
        check("and the dead left and put down, but for a kill or two on its way", worstLeft <= 3 && worstKilled <= 3,
              "at worst \(worstLeft) left, \(worstKilled) put down")
        check("who of the dead is up agrees", aliveSamples > 0 && Double(aliveDiffer) / Double(aliveSamples) < 0.01,
              String(format: "%d of %d differ (%.2f%%)", aliveDiffer, aliveSamples, 100 * Double(aliveDiffer) / Double(Swift.max(aliveSamples, 1))))
        // The client draws others a little in the past (`NetGameClient`'s interpolation), and this test runs about six
        // times faster than real time, so that moment is longer here than in play: the dead are steadily a metre or so
        // behind, never far off.
        let sorted = posErrors.sorted()
        func at(_ q: Float) -> Float { sorted.isEmpty ? 99 : sorted[Swift.min(sorted.count - 1, Int(Float(sorted.count) * q))] }
        let meanPos = sorted.isEmpty ? 99 : sorted.reduce(0, +) / Float(sorted.count)
        check("and where they are", sorted.count > 100 && at(0.5) < 2 && at(0.95) < 3 && (sorted.last ?? 99) < 6,
              String(format: "half within %.2f m, 95%% within %.2f m, %.2f m on average, %.1f m at worst, %d samples", at(0.5), at(0.95), meanPos, sorted.last ?? 0, sorted.count) + ((sorted.last ?? 0) >= 6 ? worstWhat : ""))
        check("the client sees the dead fall", clientDeaths > 10, "\(clientDeaths), \(hz.killed) put down on the host")
        check("and sees them claw", hostSwings > 0 && clientSwings > 0, "\(clientSwings) frames on the client, \(hostSwings) on the host")
        check("someone can join a zombie night part way through", lateJoinedAt != nil && lateSoldier != nil,
              lateJoinedAt.map { String(format: "joined at %.0f s", $0) } ?? "never tried")
        if let ls = lateSoldier {
            check("they take over one of the squad, not one of the dead", !ls.npc && ls.taken && ls.squad == squad[0].squad, "squad \(ls.squad)")
        }
        check("and see the same dead", lateLooksSame)
        if let lz = lateGame.royale?.zombies {
            check("and the same night", lz.wave == hz.wave && lz.phase == hz.phase && abs(lz.killed - hz.killed) <= 3, "wave \(lz.wave), \(lz.killed) put down / \(hz.killed)")
        }

        // The end: the squad falls, one by one, on the host.
        let ended = wait(20) {
            for s in hostGame.soldiers where !s.npc && s.alive { hostGame.fall(s, by: nil, weapon: "Claws", headshot: false) }
            step()
            return hr.phase == .ended
        }
        _ = wait(1.5) {
            step()
            return false
        }
        check("the night ends when the whole squad is down", ended && hr.phase == .ended, "\(hr.phase)")
        check("the client hears it's over, and how far they got", cr.phase == .ended && clientGame.matchOver && clientGame.banner == hostGame.banner
              && !clientGame.banner.isEmpty, "\"\(clientGame.banner)\" / \"\(hostGame.banner)\"")
        check("so does the one who joined", lateGame.royale?.phase == .ended && lateGame.banner == hostGame.banner, "\"\(lateGame.banner)\"")
        check("nobody is called the winner", hr.winnerSquad == nil && cr.winnerSquad == nil)

        host.endMatch(result: "done")
        check("back to the lobby", wait(5) {
            step()
            return client.state == .lobby
        }, "\(client.state)")
        client.stop()
        late?.stop()
        let sentMean = host.server.sentPackets > 0 ? Double(host.server.sentBytes) / Double(host.server.sentPackets) : 0
        check("nothing the host sends is too big for one Wi-Fi frame, with all the dead up", host.server.fragmentedSent == 0,
              String(format: "%d of %d too big, the biggest %d bytes, %.0f on average", host.server.fragmentedSent, host.server.sentPackets, host.server.largestSent, sentMean))
        host.stop()
        print(failures == 0 ? "ALL ONLINE ZOMBIE CHECKS PASSED" : "\(failures) FAILED")
        return failures == 0
    }
}
