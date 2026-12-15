import Foundation
import QuartzCore
import simd

/// `Slipstream --net-killstreak`: Mech Killstreak (`MechKillstreak.swift`) between two copies of the game in one process,
/// over real UDP on loopback (port 0, so never the game's own) through a simulated bad link. Checks that the client
/// builds the same match with no mechs of its own making, sees everyone in their mech and the opening's clock; that its
/// pick reaches the host and swaps its mech; that the streaks, a wreck's death, the wait to come back and the comeback
/// all reach it; and that it hears who won.
enum NetKillstreakTest {
    static func run() -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { failures += 1 }
        }
        let t0 = CACurrentMediaTime()
        let hostGame = Game(map: GameMap(id: .austinKillstreak)), clientGame = Game(map: GameMap(id: .austinKillstreak))
        print(String(format: "two Austins built in %.1f s", CACurrentMediaTime() - t0))
        hostGame.playerAutopilot = true
        hostGame.settings.killstreakSquads = 3
        hostGame.settings.royaleSquadSize = 2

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
        func step() {
            host.pump()
            if host.started { hostGame.update(dt: dt, playerCmd: nil) }
            host.flush(dt: dt)
            // As the game does while playing, alive or not: standing still, aim kept (a buy rides it to the host).
            client.tick(dt: dt, cmd: clientGame.player.map { UserCmd(yaw: $0.yaw, pitch: $0.pitch) })
        }
        func run(_ seconds: Double) { _ = wait(seconds) { step(); return false } }
        check("client reaches the lobby", wait(5) {
            step()
            return client.state == .lobby && client.lobby.players.count == 2
        })
        check("the client's lobby shows the squads: three of two", client.lobby.squadSize == 2 && client.lobby.botsAttackers == 3,
              "\(client.lobby.botsAttackers) of \(client.lobby.squadSize)")
        let t1 = CACurrentMediaTime()
        host.beginMatch()
        print(String(format: "the host's match set up in %.1f s", CACurrentMediaTime() - t1))
        check("client enters the match", wait(20) {
            step()
            return client.state == .playing && clientGame.royale?.killstreak != nil && clientGame.mechs.count >= 6
        })
        guard let hr = hostGame.royale, let hk = hr.killstreak, let cr = clientGame.royale, let ck = cr.killstreak, let you = clientGame.player else {
            check("both sides have Mech Killstreak", false)
            return false
        }
        let remote = hostGame.soldiers[you.id]
        check("both are in Mech Killstreak, the same match", hostGame.killstreakMode && clientGame.killstreakMode && cr.seed == hr.seed
              && hostGame.soldiers.count == 6 && clientGame.soldiers.count == 6 && remote.remoteControlled && remote.name == "Kid")
        check("the client has the host's mechs and none of its own making", clientGame.mechs.count == hostGame.mechs.count
              && Set(clientGame.mechs.map { $0.id & 255 }) == Set(hostGame.mechs.map { $0.id & 255 }), "\(clientGame.mechs.count) / \(hostGame.mechs.count)")
        check("the client is in its mech", you.mechID != nil && clientGame.mech(piloting: you) != nil)
        check("and sees the opening's clock", ck.opening > 0 && ck.opening <= Killstreak.openingTime, String(format: "%.1f s", ck.opening))

        // Its pick: sent as a buy, the mech swapped on the host and so on the client.
        clientGame.buy(Killstreak.pickCode + Killstreak.index(of: .cleric))
        check("the client's pick shows at once on its own screen", ck.pick(of: you, isPlayer: true) == .cleric)
        let swapped = wait(4) {
            step()
            return hostGame.mech(piloting: remote)?.kind == .cleric && clientGame.mech(piloting: you)?.kind == .cleric
        }
        check("and reaches the host, which swaps its mech; the client sees it", swapped,
              "\(hostGame.mech(piloting: remote)?.spec.name ?? "none") / \(clientGame.mech(piloting: you)?.spec.name ?? "none")")
        check("the pick confirmed, nothing left pending", wait(2) { step(); return ck.pendingPick == nil && ck.picks[you.id] == .cleric })
        hk.opening = 0.02
        check("the opening ends on the client too", wait(3) { step(); return ck.opening == 0 })

        // A wreck by the client: its squad's streak.
        if let foe = hostGame.soldiers.first(where: { $0.squad != remote.squad && $0.alive }), let fm = hostGame.mech(piloting: foe) {
            // The client's damage to it: counted on the host, shown on the client's own screen.
            hostGame.damageMech(fm, 1234, by: remote, at: fm.pos + float3(0, fm.spec.hipHeight, 0), field: true)
            check("damage the client does to an enemy mech reaches its screen", remote.matchDamage >= 1234
                  && wait(3) { step(); return abs(you.matchDamage - remote.matchDamage) <= 5 },
                  String(format: "%.0f on the host, %.0f on the client", remote.matchDamage, you.matchDamage))
            hostGame.wreckMech(fm, by: remote)
            check("the client's squad's streak reaches it", wait(3) { step(); return ck.streak(of: you.squad) == 1 },
                  ck.streak.map(String.init).joined(separator: " "))
            let mirror = clientGame.soldiers[foe.id]
            check("and the wreck's pilot dead there, out with no clock while its squad stands", wait(3) { step(); return !mirror.alive }
                  && ck.back[foe.id] == nil && clientGame.soldiers.contains { $0.squad == foe.squad && $0.alive })
        }

        // The client wrecked: it's out while its squad stands, its pick can change, and it comes back with its squad.
        if let them = hostGame.soldiers.first(where: { $0.squad != remote.squad && $0.alive }), let mine = hostGame.mech(piloting: remote) {
            hostGame.wreckMech(mine, by: them)
            check("wrecked, the client is dead, out with no clock while its squad stands", wait(3) { step(); return !you.alive }
                  && ck.back[you.id] == nil && clientGame.soldiers.contains { $0.squad == you.squad && $0 !== you && $0.alive })
            check("and can pick again", clientGame.killstreakChoosing(you))
            clientGame.buy(Killstreak.pickCode + Killstreak.index(of: .phasm))
            run(1)
            check("still out a second later", !you.alive && !remote.alive)
            for mate in hostGame.soldiers where mate.squad == remote.squad && mate !== remote && mate.alive {
                if let mm = hostGame.mech(piloting: mate) { hostGame.wreckMech(mm, by: them) }
            }
            check("the rest of its squad wrecked: the client sees how long until they're all back", wait(3) { step(); return (ck.back[you.id] ?? 0) > 0 },
                  String(format: "%.1f s", ck.back[you.id] ?? -1))
            let back = wait(Double(Killstreak.wipeRespawnTime) + 6) { step(); return you.alive && clientGame.mech(piloting: you) != nil }
            check("it comes back in, in its new pick", back && clientGame.mech(piloting: you)?.kind == .phasm && hostGame.mech(piloting: remote)?.kind == .phasm,
                  "\(clientGame.mech(piloting: you)?.spec.name ?? "none")")
        }

        // Out again, its squad at the tidemark: upgrades bought from where it watches, then back in on the tide with them;
        // and out once more, bought back at a station by its squadmate.
        if let them = hostGame.soldiers.first(where: { $0.squad != remote.squad && $0.alive }), let mine = hostGame.mech(piloting: remote),
           let mate = hostGame.soldiers.first(where: { $0.squad == remote.squad && $0 !== remote && $0.alive }) {
            hk.marked.insert(remote.squad)
            check("the tidemark reaches the client", wait(3) { step(); return ck.marked.contains(you.squad) })
            hostGame.wreckMech(mine, by: them)
            remote.money = 20_000
            check("out again, the client can buy for the mech it will come back in", wait(3) { step(); return !you.alive && you.money == 20_000 && clientGame.canBuy(you) }
                  && clientGame.shopMech(you)?.kind == .phasm, "$\(you.money)")
            clientGame.buy(RoyaleShopItem.phasmPistol.rawValue)
            check("bought: the host has it, the client's shop shows it, the money spent", wait(3) {
                step()
                return hk.bought[remote.id]?[.phasm]?.marks.of(.cannon) == 2 && clientGame.shopMech(you)?.marks.of(.cannon) == 2 && you.money < 20_000
            }, "$\(you.money)")
            for mm in [mate].compactMap({ hostGame.mech(piloting: $0) }) { hostGame.wreckMech(mm, by: them) }
            let back = wait(Double(Killstreak.wipeRespawnTime) + 6) { step(); return you.alive && clientGame.mech(piloting: you) != nil }
            run(0.3)
            let cm = clientGame.mech(piloting: you), hm = hostGame.mech(piloting: remote)
            check("back in on the tide, the pistol at Mk III on both, the armor as much on both", back && cm?.tide == true && hm?.tide == true && cm?.mark(.cannon) == 3
                  && hm?.mark(.cannon) == 3 && cm?.maxHealth == hm?.maxHealth && cm?.has(.cloak) == true,
                  "mk \(cm?.mark(.cannon) ?? 0) / \(hm?.mark(.cannon) ?? 0), armor \(Int(cm?.maxHealth ?? 0)) / \(Int(hm?.maxHealth ?? 0)); \"\(clientGame.royaleNotice?.title ?? "-")\"")

            // (A while after: someone back within a couple of seconds of the rest came back with them.)
            run(2.2)
            if let st = hr.stations.first, let mm = hostGame.mech(piloting: mate), let hm {
                hostGame.wreckMech(hm, by: them)
                _ = wait(3) { step(); return !you.alive }
                let at = float3(st.pos.x + 10, hostGame.mechGround(float3(st.pos.x + 10, st.pos.y + 3, st.pos.z)), st.pos.z)
                mm.pos = at
                mate.pos = at
                mate.money = Killstreak.buyBackPrice
                let row = hostGame.royaleShop(for: mate).first { $0.item == .buyBack }
                let streak = hk.streak(of: remote.squad)
                check("its squadmate buys it back at a station", row.map { hostGame.royaleBuy($0.code, mate) } ?? false)
                check("and the client is back in, and told it was bought back", wait(4) {
                    step()
                    return you.alive && clientGame.mech(piloting: you) != nil && clientGame.royaleNotice?.title == "BOUGHT BACK"
                } && hk.streak(of: remote.squad) >= streak, "\"\(clientGame.royaleNotice?.title ?? "-")\"")
            }
        } else {
            check("the client and its squadmate standing", false)
        }

        // The win.
        hk.streak[remote.squad] = Killstreak.goal - 1
        if let foe = hostGame.soldiers.first(where: { $0.squad != remote.squad && $0.alive }), let fm = hostGame.mech(piloting: foe) {
            hostGame.wreckMech(fm, by: remote)
        }
        check("a streak of \(Killstreak.goal) wins on the host", hk.winner == remote.squad && hr.phase == .ended)
        check("the client hears it won", wait(3) { step(); return cr.phase == .ended && ck.winner == you.squad && clientGame.banner == "YOUR SQUAD WINS" },
              "\"\(clientGame.banner)\"")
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
        print(failures == 0 ? "ALL ONLINE MECH KILLSTREAK CHECKS PASSED" : "\(failures) FAILED")
        return failures == 0
    }
}
