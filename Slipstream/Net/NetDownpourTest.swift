import Foundation
import QuartzCore
import simd

/// `Slipstream --net-downpour`: Downpour (`Downpour.swift`) between two copies of the game in one process, over real UDP
/// on loopback (port 0, so never the game's own) through a simulated bad link. Checks that the client builds the same
/// match, hired guns and all (waiting off the map), with the same sides; that it waits at the start to pick a station
/// and comes in there on foot with a sidearm, its pick on both; that the lives
/// reach it; that it buys a gun at its own side's station; that its garage pick and an upgrade for it reach the host,
/// and its call brings that mech down out of the sky on both, held in its bubble till it is broken, and it climbs in;
/// that it comes back in with the gun it bought, at the station it picked; that the river reaches it, its making the lake counts, and it hears how
/// it ended.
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
            return client.state == .playing && clientGame.royale?.downpour != nil && clientGame.player != nil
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
        // Held out at the start till it picks: its own end's station.
        check("the client waits at the start to pick where it comes in, on both", wait(3) {
            step()
            return hd.starting.contains(remote.id) && cd.starting.contains(you.id) && !you.alive && clientGame.downpourWaiting(you) && hd.back[remote.id] != nil
        }, "host \(hd.starting), client \(cd.starting), alive \(you.alive)")
        let mine = clientGame.downpourPickable(side: you.squad)
        let endPick = mine.max { abs(cr.stations[$0].pos.x) < abs(cr.stations[$1].pos.x) }!
        check("the client's stations to pick from are its side's three", mine.count == 3 && mine == hostGame.downpourPickable(side: remote.squad))
        check("its pick shows at once on its own screen", clientGame.buy(Game.downpourPickCode(endPick)) && clientGame.downpourPicked(you) == endPick)
        check("and reaches the host, which brings it in there", wait(4) {
            step()
            return hd.spawnAt[remote.id] == endPick && remote.alive && you.alive && cd.spawnAt[you.id] == endPick && cd.pendingSpawn == nil && cd.starting.isEmpty
        } && length(float2(remote.pos.x - hr.stations[endPick].pos.x, remote.pos.z - hr.stations[endPick].pos.z)) < 14,
              String(format: "host picked %d, alive %d; client alive %d", hd.spawnAt[remote.id] ?? -1, remote.alive ? 1 : 0, you.alive ? 1 : 0))
        run(0.3)
        check("the client is on foot at its own end, with a sidearm and no more", you.alive && you.mechID == nil && (you.squad == 0 ? you.pos.x < -150 : you.pos.x > 150)
              && you.primary == nil && you.hasSidearm && Downpour.sidearms.contains(you.sidearm),
              String(format: "side %d at x %.0f, alive %d, in a mech %d, primary %@, sidearm %@", you.squad, you.pos.x, you.alive ? 1 : 0, you.mechID != nil ? 1 : 0,
                     you.primary.map { WeaponDef.def($0).name } ?? "none", you.hasSidearm ? WeaponDef.def(you.sidearm).name : "none"))
        check("and no hired guns out on either: none till a station pays them", hostGrunts.allSatisfy { !$0.alive } && clientGrunts.allSatisfy { !$0.alive })
        check("the lives reach it", cd.lives == hd.lives && cd.livesStart == hd.livesStart && cd.lives[0] > 0, "\(cd.lives)")
        check("its lobby's HOWDAH reaches the host", clientGame.buy(Downpour.sidearmCode + 1) && wait(3) { step(); return remote.sidearm == .pistolShotgun && you.sidearm == .pistolShotgun })

        // A life lost, on both.
        if let mateBot = hostGame.soldiers.first(where: { $0.squad == remote.squad && $0 !== remote && !$0.npc && $0.alive }),
           let them = hostGame.soldiers.first(where: { $0.squad != remote.squad && !$0.npc }) {
            let had = hd.lives[remote.squad]
            hostGame.kill(mateBot, by: them, weapon: "Rifle", headshot: false)
            check("one of its side down: the life lost reaches it", wait(3) { step(); return cd.lives[you.squad] == had - 1 }, "\(cd.lives)")
        }

        // At its own side's station: a carbine.
        let home = hostGame.sideStations(remote.squad)[0]
        let front = float2(sin(home.yaw), cos(home.yaw))
        let spot = float2(home.pos.x, home.pos.z) + front * 1.9
        remote.pos = float3(spot.x, hostGame.world.groundHeight(at: float3(spot.x, home.pos.y + 2, spot.y), radius: 0.2), spot.y)
        remote.vel = .zero
        remote.money = 60_000
        check("at its own station, on both", wait(3) { step(); return clientGame.buyStation(near: you) != nil && you.money == 60_000 })
        check("it buys a carbine", clientGame.buy(Downpour.gunCode + WeaponKind.carbine.rawValue)
              && wait(3) { step(); return remote.primary == .carbine && you.primary == .carbine })
        // The station's own: its hired guns and its shield.
        let homeIndex = hostGame.royale!.stations.firstIndex { $0.pos == home.pos }!
        check("it pays this station for hired guns, and they come out on both", clientGame.buy(RoyaleShopItem.gruntSpawner.rawValue)
              && wait(6) {
                  step()
                  let out = zip(hostGrunts, clientGrunts).filter { $0.0.alive && $0.0.squad == remote.squad }
                  return hd.spawners.contains(homeIndex) && cd.spawners == hd.spawners && out.count >= 2 && out.allSatisfy { $1.alive && length($0.pos - $1.pos) < 4 }
              })
        check("and a shield over it, on both", clientGame.buy(RoyaleShopItem.stationShield.rawValue)
              && wait(3) { step(); return hd.shields == [homeIndex] && cd.shields == [homeIndex] && clientGame.stationShield(at: you.chest) == homeIndex })

        // Its garage: the SEEKER, its claw's next mark, then called down.
        clientGame.buy(Killstreak.pickCode + Killstreak.index(of: .seeker))
        check("its pick shows at once on its own screen", clientGame.downpourPick(you) == .seeker)
        check("and reaches the host", wait(3) { step(); return hd.picks[remote.id] == .seeker && cd.pendingPick == nil })
        check("the claw's next mark, bought in the garage", clientGame.buy(RoyaleShopItem.seekerClaw.rawValue)
              && wait(3) { step(); return hd.bought[remote.id]?[.seeker]?.marks.of(.cannon) == 2 && clientGame.downpourGarage(you)?.mark(.cannon) == 2 })
        check("the call goes", clientGame.buy(RoyaleShopItem.callMech.rawValue))
        check("the host brings its SEEKER down out of the sky", wait(3) { step(); return hostGame.ownMech(remote)?.kind == .seeker }, "\(hostGame.mechs.count) mechs")
        guard let hm = hostGame.ownMech(remote) else {
            check("its mech on the host", false)
            return false
        }
        check("with the mark it bought, in its bubble", hm.mark(.cannon) == 2 && hm.skyH > 0 && hm.skyShield == Mech.skyShieldHealth)
        func clientMech() -> Mech? { clientGame.mechs.first { $0.id & 255 == hm.id & 255 } }
        check("and the client sees it up there, its own, called out", wait(3) {
            step()
            return clientMech().map { $0.owner == you.id && $0.skyH > 0 && !$0.landed } == true && clientGame.skyCallouts.contains { $0.kind == .seeker }
        })
        _ = hostGame.strikeSkyBubble(hm, Mech.skyShieldHealth, at: hostGame.skyBubbleCenter(hm))
        check("its bubble broken: it falls, and lands on both", wait(6) { step(); return hm.landed && clientMech()?.landed == true })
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

        // Wrecked and then shot: out, and back in with the carbine.
        if let them = hostGame.soldiers.first(where: { $0.squad != remote.squad && $0.alive && !$0.npc }) {
            hostGame.wreckMech(hm, by: them)
            check("its mech wrecked: thrown clear, alive, on both", wait(3) { step(); return you.alive && you.mechID == nil } && remote.alive)
            let lives = hd.lives[remote.squad]
            hostGame.kill(remote, by: them, weapon: "Rifle", headshot: false)
            check("shot: down on the client, with the wait to come back", wait(3) { step(); return !you.alive && (cd.back[you.id] ?? 0) > 0 }
                  && hd.lives[remote.squad] == lives - 1, String(format: "%.1f s", cd.back[you.id] ?? -1))
            check("back in, at the station it picked, with the carbine it bought", wait(Double(Downpour.respawnTime) + 3) { step(); return you.alive && remote.alive }
                  && length(float2(remote.pos.x - hr.stations[endPick].pos.x, remote.pos.z - hr.stations[endPick].pos.z)) < 14 && remote.primary == .carbine
                  && wait(2) { step(); return you.primary == .carbine })
        }

        // The river: the client's side loses the fight.
        let theirSide = 1 - remote.squad
        hd.lives[remote.squad] = 1
        if let mate = hostGame.soldiers.first(where: { $0.squad == remote.squad && $0 !== remote && $0.alive && !$0.npc }),
           let killer = hostGame.soldiers.first(where: { $0.squad == theirSide && $0.alive && !$0.npc }) {
            hostGame.kill(mate, by: killer, weapon: "Rifle", headshot: false)
        }
        check("its side out of lives: the river on the host", hd.phase == .river && hd.winner == theirSide)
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
