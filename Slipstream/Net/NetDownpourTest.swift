import Foundation
import QuartzCore
import simd

/// `Slipstream --net-downpour`: Downpour (`Downpour.swift`) between two copies of the game in one process, over real UDP
/// on loopback (port 0, so never the game's own) through a simulated bad link. Checks that the client builds the same
/// match, hired guns and all, with the same sides; that it is on foot and armed at its own end; that the score and its
/// cloudburst reach it; that its call brings its mech down where the host has it and it climbs in; that its pick made
/// while out reaches the host, and it comes back in; that the river reaches it, its making the lake counts, and it hears
/// how it ended.
enum NetDownpourTest {
    static func run() -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { failures += 1 }
        }
        let t0 = CACurrentMediaTime()
        let hostGame = Game(map: GameMap(id: .austinDownpour)), clientGame = Game(map: GameMap(id: .austinDownpour))
        print(String(format: "two Austins built in %.1f s", CACurrentMediaTime() - t0))
        hostGame.playerAutopilot = true
        hostGame.settings.downpourSide = 3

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
        host.server.simulatedDelay = 0.03
        host.server.simulatedLoss = 0.03
        let socket = NetClient(host: "127.0.0.1", port: host.server.boundPort)!
        socket.simulatedDelay = 0.03
        socket.simulatedLoss = 0.03
        let client = NetGameClient(client: socket, game: clientGame, name: "Kid", characterId: "osei")
        client.onMapChange = { print("unexpected map change to \($0)") }
        client.start()

        let dt: Float = 1 / 60
        // What the client's player does: by default stands still, its aim kept (a buy rides it to the host).
        var clientCmd: () -> UserCmd? = { clientGame.player.map { UserCmd(yaw: $0.yaw, pitch: $0.pitch) } }
        func step() {
            host.pump()
            if host.started { hostGame.update(dt: dt, playerCmd: nil) }
            host.flush(dt: dt)
            client.tick(dt: dt, cmd: clientCmd())
        }
        func run(_ seconds: Double) { _ = wait(seconds) { step(); return false } }
        check("client reaches the lobby", wait(5) {
            step()
            return client.state == .lobby && client.lobby.players.count == 2
        })
        check("the client's lobby shows the sides: three on each", client.lobby.squadSize == 3 && client.lobby.botsAttackers == 3,
              "\(client.lobby.botsAttackers) of \(client.lobby.squadSize)")
        let t1 = CACurrentMediaTime()
        host.beginMatch()
        print(String(format: "the host's match set up in %.1f s", CACurrentMediaTime() - t1))
        check("client enters the match", wait(20) {
            step()
            return client.state == .playing && clientGame.royale?.downpour != nil && clientGame.player?.alive == true
        })
        guard let hr = hostGame.royale, let hd = hr.downpour, let cr = clientGame.royale, let cd = cr.downpour, let you = clientGame.player else {
            check("both sides have Downpour", false)
            return false
        }
        let remote = hostGame.soldiers[you.id]
        let hostGrunts = hostGame.soldiers.filter(\.npc), clientGrunts = clientGame.soldiers.filter(\.npc)
        check("both are in Downpour, the same match", hostGame.downpourMode && clientGame.downpourMode && cr.seed == hr.seed
              && hostGame.soldiers.count == clientGame.soldiers.count && remote.remoteControlled && remote.name == "Kid",
              "\(hostGame.soldiers.count) / \(clientGame.soldiers.count)")
        check("the client has the same hired guns on the same sides", clientGrunts.count == 2 * Downpour.gruntsPerSide
              && zip(hostGrunts, clientGrunts).allSatisfy { $0.id == $1.id && $0.squad == $1.squad })
        check("they stand where the host has them", wait(3) {
            step()
            return zip(hostGrunts, clientGrunts).filter { $0.alive && $1.alive }.allSatisfy { length($0.pos - $1.pos) < 4 }
        })
        check("the client is on foot at its own end, armed", you.alive && you.mechID == nil && (you.squad == 0 ? you.pos.x < -150 : you.pos.x > 150)
              && you.primary == .rifle && you.launcher == .rocketLauncher, String(format: "side %d at x %.0f", you.squad, you.pos.x))

        // The score.
        if let theirGrunt = hostGrunts.first(where: { $0.squad != remote.squad && $0.alive }) {
            let had = hd.score[remote.squad]
            hostGame.kill(theirGrunt, by: remote, weapon: "Rifle", headshot: false)
            check("a hired gun the client brought down: its side's point reaches it", wait(3) { step(); return cd.score[you.squad] == had + 1 },
                  "\(cd.score)")
        }

        // The cloudburst, full, and the call: the mech comes down on both, the client climbs in.
        hd.meter[remote.id] = 1
        check("its cloudburst full reaches it", wait(3) { step(); return cd.meter(of: you.id) >= 0.99 && clientGame.downpourCanCall(you) })
        you.pitch = -0.3
        check("the call goes", clientGame.buy(Downpour.callCode))
        check("the host brings its mech down", wait(3) { step(); return hostGame.ownMech(remote) != nil }, "\(hostGame.mechs.count) mechs")
        guard let hm = hostGame.ownMech(remote) else {
            check("its mech on the host", false)
            return false
        }
        check("and the client sees it coming down, its own", wait(3) { step(); return clientGame.mechs.contains { $0.id & 255 == hm.id & 255 && $0.owner == you.id } })
        check("the meter spent on both", wait(2) { step(); return cd.meter(of: you.id) < 0.05 } && hd.meter(of: remote.id) == 0)
        check("it lands on both", wait(5) { step(); return hm.landed && clientGame.mechs.first { $0.id & 255 == hm.id & 255 }?.landed == true })
        // Beside it: Use.
        let beside = hm.pos + float3(hm.spec.radius + 1.2, 0, 0)
        remote.pos = float3(beside.x, hostGame.world.groundHeight(at: beside + float3(0, 2, 0), radius: 0.2), beside.z)
        remote.vel = .zero
        run(0.4)
        var pressing = false
        clientCmd = {
            guard let p = clientGame.player else { return nil }
            var c = UserCmd(yaw: p.yaw, pitch: p.pitch)
            pressing.toggle()
            c.use = pressing
            return c
        }
        check("beside it, Use: the client is in it, on both", wait(4) {
            step()
            return remote.mechID == hm.id && you.mechID != nil && clientGame.mech(piloting: you) != nil
        }, "host \(remote.mechID.map(String.init) ?? "-"), client \(you.mechID.map(String.init) ?? "-")")
        clientCmd = { clientGame.player.map { UserCmd(yaw: $0.yaw, pitch: $0.pitch) } }

        // Wrecked and then shot: out, a pick, and back in.
        if let them = hostGame.soldiers.first(where: { $0.squad != remote.squad && $0.alive && !$0.npc }) {
            hostGame.wreckMech(hm, by: them)
            check("its mech wrecked: thrown clear, alive, on both", wait(3) { step(); return you.alive && you.mechID == nil } && remote.alive)
            let theirs = hd.score[them.squad]
            hostGame.kill(remote, by: them, weapon: "Rifle", headshot: false)
            check("shot: down on the client, with the wait to come back", wait(3) { step(); return !you.alive && (cd.back[you.id] ?? 0) > 0 }
                  && hd.score[them.squad] == theirs + Downpour.pilotPoints, String(format: "%.1f s", cd.back[you.id] ?? -1))
            check("and it can pick", clientGame.downpourChoosing(you))
            clientGame.buy(Killstreak.pickCode + Killstreak.index(of: .seeker))
            check("its pick shows at once on its own screen", cd.pick(of: you, isPlayer: true) == .seeker)
            check("and reaches the host", wait(3) { step(); return hd.picks[remote.id] == .seeker && cd.pendingPick == nil })
            check("back in, at its own end", wait(Double(Downpour.respawnTime) + 3) { step(); return you.alive && remote.alive }
                  && (remote.squad == 0 ? remote.pos.x < -150 : remote.pos.x > 150))
            run(0.3)
            hd.meter[remote.id] = 1
            _ = wait(2) { step(); return cd.meter(of: you.id) >= 0.99 }
            clientGame.buy(Downpour.callCode)
            check("and its next call is the SEEKER", wait(3) { step(); return hostGame.ownMech(remote)?.kind == .seeker })
        }

        // The river: the client's side loses the fight.
        let theirSide = 1 - remote.squad
        hd.score[theirSide] = Downpour.goal - 1
        if let foeGrunt = hostGrunts.first(where: { $0.squad == remote.squad && $0.alive }), let killer = hostGame.soldiers.first(where: { $0.squad == theirSide && $0.alive && !$0.npc }) {
            hostGame.kill(foeGrunt, by: killer, weapon: "Rifle", headshot: false)
        }
        check("the fight won by the other side: the river on the host", hd.phase == .river && hd.winner == theirSide)
        check("and on the client, told to make the river", wait(3) { step(); return cd.phase == .river && cd.winner == theirSide && clientGame.royaleNotice?.title == "MAKE THE RIVER" },
              "\"\(clientGame.royaleNotice?.title ?? "-")\"")
        check("with the river's clock", cd.riverLeft > 0 && cd.riverLeft <= Downpour.escapeTime, String(format: "%.1f s", cd.riverLeft))
        // Into the lake.
        if let m = hostGame.mech(piloting: remote) { hostGame.leaveMech(remote, m, ejected: false) }
        let lake = Downpour.lakePoint(from: remote.pos)
        if let level = hostGame.world.waterLevel(lake.x, lake.y) {
            remote.pos = float3(lake.x, level - 1.3, lake.y)
            remote.motion.state = .swim
        }
        check("in the lake: it made the river, on the client too", wait(3) { step(); return cd.escaped.contains(you.id) } && hd.escaped.contains(remote.id))
        hd.riverLeft = 0.02
        check("the river over: the client hears how it ended", wait(3) { step(); return cr.phase == .ended && cd.phase == .over && clientGame.banner == "THE STORM IS LOST" }
              && clientGame.bannerSub.contains("You made the river"), "\"\(clientGame.banner)\": \(clientGame.bannerSub)")
        run(0.5)

        host.endMatch(result: "done")
        check("back to the lobby", wait(5) {
            step()
            return client.state == .lobby
        }, "\(client.state)")
        client.stop()
        check("nothing the host sends is too big for one Wi-Fi frame", host.server.fragmentedSent == 0,
              "\(host.server.fragmentedSent) of \(host.server.sentPackets), the biggest \(host.server.largestSent) bytes")
        host.stop()
        print(failures == 0 ? "ALL ONLINE DOWNPOUR CHECKS PASSED" : "\(failures) FAILED")
        return failures == 0
    }
}
