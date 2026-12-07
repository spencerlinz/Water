import Foundation
import QuartzCore
import simd

/// `Slipstream --net-lag`: how the game plays over the internet rather than at home. Two copies of the game in one
/// process, over real UDP on loopback (port 0, never the game's own), in real time, through links like real ones: the
/// same house, the same city, across the country, and far away or on busy Wi-Fi (`LinkSimulation`). On each, the joiner
/// stands and shoots at the host's own player as they dodge side to side and as they run across, aiming exactly where
/// the joiner's own screen shows them with a gun that goes exactly where it is aimed (`Game.perfectAim`), and the test
/// counts how many of those shots the host says hit (before lag compensation, `LagCompensation.swift`: none of forty at
/// someone running across, even in the same house). Then the joiner runs about, and the test measures how far the
/// host's word moves them from where they had themselves (rubber-banding), and how evenly they move on the host's own
/// screen (`InputArrival`: before it, they stood still or jumped ahead one frame in ten on the worst link). And what
/// each player costs the host's upload, and that nothing is too big for one packet. About two and a half minutes.
enum NetLagTest {
    struct Profile {
        let name: String
        /// One way, each way: so the round trip is twice this, and a little more.
        let delay: Double
        let jitter: Double
        let loss: Double
        /// The share of shots on target that must count, at someone running across, and how many of the host's frames
        /// may show the joiner standing still or jumping ahead.
        var landed = 0.9
        var uneven = 0.04
    }

    static let profiles = [
        Profile(name: "same house", delay: 0.001, jitter: 0.0005, loss: 0),
        Profile(name: "same city", delay: 0.015, jitter: 0.003, loss: 0.002),
        Profile(name: "across the country", delay: 0.035, jitter: 0.006, loss: 0.005),
        Profile(name: "far away or busy Wi-Fi", delay: 0.06, jitter: 0.02, loss: 0.02, landed: 0.85, uneven: 0.06),
    ]

    static func run() -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { failures += 1 }
        }
        Game.perfectAim = true
        defer { Game.perfectAim = false }
        let t0 = CACurrentMediaTime()
        let hostGame = Game(map: GameMap(id: .austinCompact)), clientGame = Game(map: GameMap(id: .austinCompact))
        print(String(format: "two Austins built in %.1f s", CACurrentMediaTime() - t0))
        hostGame.playerAutopilot = false
        hostGame.royaleHexes = false
        hostGame.settings.royaleSquadSize = 1
        hostGame.settings.royaleBots = 2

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
        let socket = NetClient(host: "127.0.0.1", port: host.server.boundPort)!
        let client = NetGameClient(client: socket, game: clientGame, name: "Kid", characterId: "osei")
        client.onMapChange = { print("unexpected map change to \($0)") }
        client.start()

        // In real time, as people play: each frame waits its turn, so the link's delay is as long as it would be.
        let dt: Float = 1 / 60
        var cmd: UserCmd?
        var hostCmd: UserCmd?
        /// Runs on the host after each of its frames.
        var hostFrame: (() -> Void)?
        /// Runs on the joiner's Mac before each of its frames, to aim and shoot.
        var clientFrame: (() -> Void)?
        var frameAt = CACurrentMediaTime()
        func step() {
            host.pump()
            if host.started { hostGame.update(dt: dt, playerCmd: hostCmd) }
            hostFrame?()
            host.flush(dt: dt)
            clientFrame?()
            client.tick(dt: dt, cmd: cmd)
            frameAt += Double(dt)
            let wait = frameAt - CACurrentMediaTime()
            if wait > 0 { Thread.sleep(forTimeInterval: wait) } else { frameAt = CACurrentMediaTime() }
        }
        func play(_ seconds: Float) {
            for _ in 0..<Int((seconds / dt).rounded()) { step() }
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
        guard let hr = hostGame.royale, let you = clientGame.player, let target = hostGame.player, you.id < hostGame.soldiers.count else {
            check("both sides have a royale", false)
            return false
        }
        let me = hostGame.soldiers[you.id]
        check("the joiner is a person on the host", me.remoteControlled)

        // Everyone down out of the dropship; the bots far off and standing still.
        hr.phase = .live
        for s in hostGame.soldiers where s.kit.aboard {
            s.kit.aboard = false
            s.motion = Motion()
            s.onGround = true
        }
        let world = hostGame.world
        func ground(_ p: float3) -> float3 { float3(p.x, world.groundHeight(at: p + float3(0, 2, 0), radius: 0.2), p.z) }
        func clear(_ a: float3, _ b: float3) -> Bool {
            let d = b - a
            return world.shotCast(origin: a, dir: normalize(d), maxT: length(d)) == nil
        }
        // Open, level ground: the joiner at `s`, the host's player 10 m off with 5 m either side to dodge into, all in
        // sight of the joiner and nothing to trip over.
        func open(_ s: float3, _ yaw: Float) -> (shooter: float3, centre: float3, across: float3)? {
            let fwd = viewForward(yaw: yaw, pitch: 0), across = float3(fwd.z, 0, -fwd.x)
            let c = ground(s + fwd * 10)
            for k in -5...5 {
                let p = ground(c + across * Float(k))
                if abs(p.y - s.y) > 0.4 || !clear(s + float3(0, 1.6, 0), p + float3(0, 1.1, 0)) { return nil }
            }
            for h: Float in [0.3, 1.0, 1.7] where !clear(c - across * 5.5 + float3(0, h, 0), c + across * 5.5 + float3(0, h, 0)) { return nil }
            return (s, c, across)
        }
        var spot: (shooter: float3, centre: float3, across: float3)?
        search: for st in hr.stations {
            for r: Float in [6, 15, 25, 40] {
                for a in 0..<8 {
                    let s = ground(st.pos + float3(cos(Float(a) * .pi / 4), 0, sin(Float(a) * .pi / 4)) * r)
                    for y in 0..<12 {
                        if let o = open(s, Float(y) * .pi / 6) {
                            spot = o
                            break search
                        }
                    }
                }
            }
        }
        guard let spot else {
            check("open ground to shoot across", false)
            return false
        }
        check("open ground to shoot across", true, String(format: "at (%.0f, %.0f)", spot.shooter.x, spot.shooter.z))
        for (k, s) in hostGame.soldiers.enumerated() where s !== me && s !== target {
            s.brain = nil
            s.pos = ground(spot.shooter + float3(300 + Float(k) * 20, 0, 300))
        }
        let faceYaw: Float = {
            let d = spot.shooter - spot.centre
            return atan2(-d.x, -d.z)
        }()
        func place() {
            me.pos = spot.shooter
            target.pos = spot.centre
            for s in [me, target] {
                s.vel = .zero
                s.motion = Motion()
            }
            target.yaw = faceYaw
        }
        place()
        me.equip(.pistol, mag: 12, reserve: 48)
        // Nobody dies here: the test is about where shots land, not what they do.
        hostFrame = {
            for s in [me, target] {
                s.health = 100
                s.kit.downed = false
            }
            if me.mag[me.slot] < 4 { me.mag[me.slot] = 12 }
        }
        hostCmd = UserCmd(yaw: faceYaw, pitch: 0)
        cmd = UserCmd(yaw: you.yaw, pitch: 0)
        play(1.5)

        // What the host says hit, from the joiner's shots.
        var hits = 0
        host.reattachLog { e in
            if case let .hitConfirm(shooter, _) = e, Int(shooter) == you.id { hits += 1 }
        }

        for profile in profiles {
            host.server.link.delay = profile.delay
            host.server.link.jitter = profile.jitter
            host.server.link.loss = profile.loss
            socket.link.delay = profile.delay
            socket.link.jitter = profile.jitter
            socket.link.loss = profile.loss
            place()
            clientFrame = nil
            cmd = UserCmd(yaw: you.yaw, pitch: 0)
            hostCmd = UserCmd(yaw: faceYaw, pitch: 0)
            // Time for the joiner's Mac to measure the new link.
            play(3)

            // Shooting at someone moving: dodging side to side, then running across.
            var lines: [String] = []
            var checks: [(String, Bool, String)] = []
            for moving in ["dodging side to side", "running across"] {
                place()
                play(0.5)
                var shots = 0, seenHits = 0
                var misses: [Float] = []
                hits = 0
                let firstShots = hostGame.statsShots
                var flipT: Float = 0, dir: Float = 1, fireT: Float = 0
                let pattern: [Float] = [0.55, 0.8, 0.45, 0.95, 0.6, 0.7]
                var flips = 0
                clientFrame = {
                    // Aim at the middle of their chest, where they are drawn here.
                    let drawn = clientGame.soldiers[target.id]
                    let aim = drawn.pos + float3(0, drawn.height * 0.61, 0)
                    let d = normalize(aim - you.eye)
                    var c = UserCmd(yaw: atan2(-d.x, -d.z), pitch: asin(d.y))
                    fireT += dt
                    if fireT >= 0.25 {
                        fireT = 0
                        c.fire = true
                        c.firePressed = true
                        shots += 1
                        if clientGame.hitTest(drawn, origin: you.eye, dir: d, maxT: 100) != nil { seenHits += 1 }
                    }
                    cmd = c
                }
                var shotsSeen = hostGame.statsShots
                hostFrame = { [hostFrame] in
                    hostFrame?()
                    // Where they really were, on the host, as it took the shot.
                    if hostGame.statsShots > shotsSeen {
                        shotsSeen = hostGame.statsShots
                        let d = viewForward(yaw: me.yaw, pitch: me.pitch)
                        let along = target.pos + float3(0, target.height * 0.61, 0) - me.eye
                        misses.append(length(along - d * dot(along, d)))
                    }
                    let off = dot(target.pos - spot.centre, spot.across)
                    flipT += dt
                    var h = UserCmd(yaw: faceYaw, pitch: 0)
                    if moving == "dodging side to side" {
                        if flipT >= pattern[flips % pattern.count] || (off * dir > 4) {
                            flipT = 0
                            flips += 1
                            dir = off > 3 ? -1 : off < -3 ? 1 : -dir
                        }
                        // Strafing right is +across when facing the joiner.
                        h.strafe = dir
                    } else {
                        if off * dir > 4.5 { dir = -dir }
                        let runYaw = atan2(-(spot.across.x * dir), -(spot.across.z * dir))
                        h = UserCmd(yaw: runYaw, pitch: 0)
                        h.forward = 1
                        h.sprint = true
                    }
                    hostCmd = h
                }
                play(10)
                clientFrame = nil
                hostFrame = {
                    for s in [me, target] {
                        s.health = 100
                        s.kit.downed = false
                    }
                    if me.mag[me.slot] < 4 { me.mag[me.slot] = 12 }
                }
                cmd = UserCmd(yaw: you.yaw, pitch: 0)
                hostCmd = UserCmd(yaw: faceYaw, pitch: 0)
                play(0.6)
                let fired = hostGame.statsShots - firstShots
                misses.sort()
                let median = misses.isEmpty ? 0 : misses[misses.count / 2]
                let line = String(format: "%@: %d of %d shots the joiner saw on target hit (%.0f%%); %d of them seen on target, %d fired on the host; the target was %.2f m from the shot on average (median %.2f)",
                                  moving, hits, shots, shots > 0 ? Double(hits) * 100 / Double(shots) : 0, seenHits, fired,
                                  misses.isEmpty ? 0 : misses.reduce(0, +) / Float(misses.count), median)
                lines.append(line)
                checks.append((String(format: "%@, at someone %@: shots on target count", profile.name, moving),
                               shots >= 30 && seenHits == shots && Double(hits) >= Double(shots) * profile.landed, String(format: "%d of %d", hits, shots)))
            }

            // Running about: how far the host's word moves the joiner from where they had themselves.
            let c0 = client.correctionCount, t0c = client.correctionTotal
            var runT: Float = 0
            let biggest0 = client.largestCorrection
            clientFrame = {
                runT += dt
                var c = UserCmd(yaw: faceYaw + .pi + sin(runT * 0.7) * 1.2, pitch: 0)
                c.forward = 1
                c.strafe = sin(runT * 2.3) > 0 ? 1 : -1
                c.sprint = Int(runT / 1.5) % 2 == 0
                c.jump = Int(runT * 10) % 25 == 0
                cmd = c
            }
            let sent0 = host.server.sentBytes, got0 = socket.sentBytes, pk0 = host.server.sentPackets, cpk0 = socket.sentPackets
            // How evenly the joiner moves on the host's own screen, which shows them as their commands are played.
            var steps: [Float] = []
            var lastSeen = me.pos
            hostFrame = { [hostFrame] in
                hostFrame?()
                steps.append(length(float2(me.pos.x - lastSeen.x, me.pos.z - lastSeen.z)))
                lastSeen = me.pos
            }
            let bwStart = CACurrentMediaTime()
            play(5)
            let span = CACurrentMediaTime() - bwStart
            clientFrame = nil
            hostFrame = {
                for s in [me, target] {
                    s.health = 100
                    s.kit.downed = false
                }
                if me.mag[me.slot] < 4 { me.mag[me.slot] = 12 }
            }
            let moving = steps.dropFirst(30).filter { $0 > 0.01 }.sorted()
            let typical = moving.isEmpty ? 0 : moving[moving.count / 2]
            let all = steps.dropFirst(30)
            let stalls = all.filter { $0 < typical * 0.25 }.count, bursts = all.filter { $0 > typical * 1.75 }.count
            let n = client.correctionCount - c0
            let avg = n > 0 ? (client.correctionTotal - t0c) / Float(n) : 0
            lines.append(String(format: "running about: the host moved the joiner %.3f m on average, %d times%@", avg, n,
                                client.largestCorrection > biggest0 ? String(format: ", %.2f m at most", client.largestCorrection) : ""))
            lines.append(String(format: "on the host's screen the joiner stood still %d frames of %d and jumped ahead %d (a frame's step %.2f m)", stalls, all.count, bursts, typical))
            lines.append(String(format: "the host sends this player %.0f kbit/s in %.0f packets a second; they send %.0f kbit/s in %.0f; others are shown %.0f ms behind the host",
                                Double(host.server.sentBytes - sent0) * 8 / 1000 / span, Double(host.server.sentPackets - pk0) / span,
                                Double(socket.sentBytes - got0) * 8 / 1000 / span, Double(socket.sentPackets - cpk0) / span, client.playback.delay * 1000))
            checks.append(("\(profile.name): the joiner's own movement is not put right by the host (no rubber-banding)", n > 50 && avg < 0.05, String(format: "%.3f m", avg)))
            checks.append(("\(profile.name): the host shows the joiner moving evenly", Double(stalls + bursts) <= Double(all.count) * profile.uneven,
                           "\(stalls + bursts) of \(all.count) frames"))
            let down = Double(host.server.sentBytes - sent0) * 8 / 1000 / span, up = Double(socket.sentBytes - got0) * 8 / 1000 / span
            checks.append(("\(profile.name): a player costs the host little upload, and sends little", down < 400 && up < 400, String(format: "%.0f and %.0f kbit/s", down, up)))
            print("== \(profile.name): \(Int(profile.delay * 2000)) ms there and back, give or take \(Int(profile.jitter * 2000)), \(profile.loss * 100)% lost")
            for l in lines { print("   " + l) }
            for c in checks { check(c.0, c.1, c.2) }
        }
        check("nothing either sends is too big for one packet", host.server.largestSent <= NetConfig.maxPacket && socket.largestSent <= NetConfig.maxPacket,
              "host \(host.server.largestSent), joiner \(socket.largestSent) bytes")
        client.stop()
        host.server.stop()
        print("\(failures == 0 ? "PASS" : "FAIL")  net lag: \(failures) failures")
        return failures == 0
    }
}
