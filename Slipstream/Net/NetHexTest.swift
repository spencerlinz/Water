import Foundation
import QuartzCore
import simd

/// `Slipstream --net-hex`: Mech Royale online (`HexRoyale.swift`), a host and a joiner in one process over UDP on
/// loopback (port 0, so never the game's own) with 30 ms of delay and 5% loss each way, the joiner played by a bot
/// brain through the normal input path, at three times the pace, through the first move and the bombing after it.
/// Checks that the joiner builds the same board and plan from the seed, follows the clock and the walls, is kept in
/// by them where it predicts its own movement, is paid for getting through, and sees the same bombers.
enum NetHexTest {
    static func run() -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name)  \(detail)")
            if !ok { failures += 1 }
        }
        let t0 = CACurrentMediaTime()
        let hostGame = Game(map: GameMap(id: .austin)), clientGame = Game(map: GameMap(id: .austin))
        print(String(format: "two Austins built in %.1f s", CACurrentMediaTime() - t0))
        hostGame.playerAutopilot = true
        hostGame.royaleHexes = true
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
        host.server.simulatedLoss = 0.05
        let socket = NetClient(host: "127.0.0.1", port: host.server.boundPort)!
        socket.simulatedDelay = 0.03
        socket.simulatedLoss = 0.05
        let client = NetGameClient(client: socket, game: clientGame, name: "Kid", characterId: "osei")
        client.start()
        let dt: Float = 1 / 60
        var cmd: UserCmd?
        func step() {
            host.pump()
            if host.started { hostGame.update(dt: dt, playerCmd: nil) }
            host.flush(dt: dt)
            client.tick(dt: dt, cmd: cmd)
        }
        check("client reaches the lobby", wait(5) {
            step()
            return client.state == .lobby && client.lobby.players.count == 2
        })
        host.beginMatch()
        check("client enters the match", wait(8) {
            step()
            return client.state == .playing
        })
        guard let hr = hostGame.royale, let hx = hr.hexes, let you = clientGame.player else {
            check("the host plays Mech Royale", false)
            return false
        }
        // The client's royale comes with the first snapshot that carries it.
        _ = wait(5) {
            step()
            return clientGame.royale?.hexes != nil
        }
        guard let cr = clientGame.royale, let cx = cr.hexes else {
            check("the client plays Mech Royale too", false)
            return false
        }
        check("the client plays Mech Royale, with the most players a match holds", clientGame.royaleHexes && clientGame.soldiers.filter { !$0.npc }.count == HexRules.players,
              "\(clientGame.soldiers.filter { !$0.npc }.count)")
        check("the client works out the same plan", cx.trio == hx.trio && cx.next == hx.next && cx.plan.first == hx.plan.first && cx.plan.ruined == hx.plan.ruined
              && cx.circles == hx.circles && cx.earlyCircles == hx.earlyCircles && cx.finalTo == hx.finalTo, "ends at \(hx.trio)")
        // Quicker than in the game, the same on both.
        hx.pace = 0.35
        cx.pace = 0.35
        you.brain?.reset()
        var explosions = 0
        clientGame.onSound = { s in if case .megaBlast = s { explosions += 1 } }
        let remote = hostGame.soldiers[you.id]
        var clockSamples = 0, clockOff = 0, wallSamples = 0, wallOff = 0
        var crossed = 0, lastHex = -1
        var moneyBefore = 0, madeIt = false, paid = false, cutOff = false
        var bombsMatched: Bool?
        var stage = hx.stage
        let start = CACurrentMediaTime()
        while hr.phase != .ended && CACurrentMediaTime() - start < 400 && (hx.stage < 1 || !hx.bombs.isEmpty || hx.bombClock < 3) {
            cmd = you.alive ? you.brain?.think(game: clientGame, dt: dt) : UserCmd(yaw: you.yaw, pitch: you.pitch)
            if hx.phase == .move { moneyBefore = you.money }
            step()
            // The clock and the walls, when both are in the same part of it.
            if cx.stage == hx.stage && cx.phase == hx.phase && cx.ring == hx.ring && cx.closing == hx.closing {
                clockSamples += 1
                if abs(cx.t - hx.t) > 0.5 { clockOff += 1 }
                wallSamples += 1
                if (0..<19).contains(where: { a in (0..<19).contains { cx.open(a, $0) != hx.open(a, $0) } }) { wallOff += 1 }
            }
            // The joiner's own soldier as it predicts itself: never through a standing wall.
            if you.alive, let h = cx.board.hex(at: float2(you.pos.x, you.pos.z)) {
                if lastHex >= 0 && h != lastHex && !cx.open(lastHex, h) { crossed += 1 }
                lastHex = h
            } else {
                lastHex = -1
            }
            if hx.stage != stage {
                stage = hx.stage
                madeIt = remote.alive && hx.board.hex(at: float2(remote.pos.x, remote.pos.z)).map { hx.isMember($0) } == true
                cutOff = remote.alive && !madeIt
                // A moment for the bombers' plan and the pay to reach the joiner.
                _ = wait(2) {
                    step()
                    return cx.stage == hx.stage && !cx.bombs.isEmpty
                }
                bombsMatched = cx.bombs.count == hx.bombs.count && zip(cx.bombs, hx.bombs).allSatisfy {
                    $0.hex == $1.hex && length($0.pos - $1.pos) < 0.1 && abs($0.at - $1.at) < 0.01 && length($0.heading - $1.heading) < 1e-3
                }
                _ = wait(2) {
                    step()
                    return you.money >= Swift.min(moneyBefore + HexRules.survivalPay, HexRules.maxMoney) || !madeIt
                }
                paid = you.money >= Swift.min(moneyBefore + HexRules.survivalPay, HexRules.maxMoney)
            }
        }
        // The last bomb's news is a moment on its way to the joiner.
        _ = wait(3) {
            step()
            return (0..<19).allSatisfy { hx.struckAt[$0] < 0 || cx.struckAt[$0] >= 0 }
        }
        print(String(format: "host at %.0f s: stage %d, %@; the joiner %@", hr.time, hx.stage + 1, "\(hx.phase)", madeIt ? "got through" : cutOff ? "was cut off" : "was out"))
        check("the clock agrees", clockSamples > 1000 && clockOff * 50 < clockSamples, "\(clockOff) of \(clockSamples) off by more than half a second")
        check("the walls agree", wallSamples > 1000 && wallOff * 100 < wallSamples, "\(wallOff) of \(wallSamples)")
        check("the joiner never predicts itself through a standing wall", crossed == 0, "\(crossed)")
        check("the move happened", hx.stage >= 1)
        check("the joiner has the same bombers as the host", bombsMatched == true)
        check("and sees the bombs go off", explosions > 0, "\(explosions)")
        check("the hexes the bombs began on are brought down on the joiner too", (0..<19).allSatisfy { hx.struckAt[$0] < 0 || cx.struckAt[$0] >= 0 })
        if madeIt { check("the joiner was paid $20,000 for getting through", paid, "\(moneyBefore) -> \(you.money)") }
        client.stop()
        let sentMean = host.server.sentPackets > 0 ? Double(host.server.sentBytes) / Double(host.server.sentPackets) : 0
        check("nothing the host sends is too big for one Wi-Fi frame", host.server.fragmentedSent == 0,
              String(format: "%d of %d too big, the biggest %d bytes, %.0f on average", host.server.fragmentedSent, host.server.sentPackets, host.server.largestSent, sentMean))
        host.stop()
        print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
        return failures == 0
    }
}
