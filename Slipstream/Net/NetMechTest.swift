import Foundation
import QuartzCore
import simd

/// `Slipstream --net-mech`: a battle royale between two copies of the game in one process, over real UDP on loopback
/// (port 0, never the game's own) through a simulated bad link, where the joining player pilots a SYLVARA. Their mech
/// turns the moment they aim and moves the moment they steer, as the host's does for its own pilot (`mechPredict`),
/// and the host's word puts it right without jumps (`reconcileMech`): walking and running with sprint always on, taking
/// off, rolling and hovering, the scope. Climbed out of with the scope up, they are not left aiming down their own
/// sights on foot, and sprint there. And nothing the host sends is too big for one Wi-Fi frame.
enum NetMechTest {
    static func run() -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { failures += 1 }
        }
        // How the joiner moves crosses whole, every field of it.
        do {
            var m = Motion()
            m.sprintWind = 0.21
            m.sprinting = true
            m.stateT = 1.5
            var w = ByteWriter(kind: .snapshot)
            m.encode(&w)
            var r = ByteReader(w.data)
            _ = (r.u32(), r.u8(), r.u8())
            let back = Motion(&r)
            check("the joiner's own movement crosses with its sprint's wind-up", back.sprintWind == 0.21 && back.sprinting && back.stateT == 1.5 && r.ok && r.remaining == 0,
                  String(format: "wind-up %.2f", back.sprintWind))
            let fields = Mirror(reflecting: Motion()).children.count
            check("and every other field of it: none added and not sent", fields == Motion.fieldsSent,
                  "\(fields) fields, \(Motion.fieldsSent) sent: send the new one in `Motion.encode` and count it")
        }
        let t0 = CACurrentMediaTime()
        let hostGame = Game(map: GameMap(id: .austinCompact)), clientGame = Game(map: GameMap(id: .austinCompact))
        print(String(format: "two Austins built in %.1f s", CACurrentMediaTime() - t0))
        hostGame.playerAutopilot = true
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
        let delay = 0.04, loss = 0.05
        host.server.simulatedDelay = delay
        host.server.simulatedLoss = loss
        let socket = NetClient(host: "127.0.0.1", port: host.server.boundPort)!
        socket.simulatedDelay = delay
        socket.simulatedLoss = loss
        let client = NetGameClient(client: socket, game: clientGame, name: "Kid", characterId: "osei")
        client.onMapChange = { print("unexpected map change to \($0)") }
        client.start()

        // In real time, as a person plays: each frame waits its turn, so the link's delay is as long as it would be.
        let dt: Float = 1 / 60
        var cmd: UserCmd?
        var frameAt = CACurrentMediaTime()
        func step() {
            host.pump()
            if host.started { hostGame.update(dt: dt, playerCmd: nil) }
            host.flush(dt: dt)
            client.tick(dt: dt, cmd: cmd)
            frameAt += Double(dt)
            let wait = frameAt - CACurrentMediaTime()
            if wait > 0 { Thread.sleep(forTimeInterval: wait) } else { frameAt = CACurrentMediaTime() }
        }
        func play(_ seconds: Float, _ c: UserCmd? = nil) {
            if let c { cmd = c }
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
        guard let hr = hostGame.royale, let you = clientGame.player, you.id < hostGame.soldiers.count else {
            check("both sides have a royale", false)
            return false
        }
        let me = hostGame.soldiers[you.id]
        check("the joiner is a person on the host", me.remoteControlled, "")

        // Everyone down out of the dropship; the others far off and standing still; the joiner at a buy station, where
        // a SYLVARA is called for them, comes down, and they climb in.
        hr.phase = .live
        for s in hostGame.soldiers where s.kit.aboard {
            s.kit.aboard = false
            s.motion = Motion()
            s.onGround = true
        }
        func ground(_ p: float3) -> float3 { float3(p.x, hostGame.world.groundHeight(at: p + float3(0, 2, 0), radius: 0.2), p.z) }
        // Room to walk `dist` metres that way from `p`, for a SYLVARA.
        func room(_ p: float3, _ dir: float3, _ dist: Float) -> Bool {
            var d: Float = 2
            while d <= dist {
                var q = p + dir * d
                q.y = hostGame.mechGround(q + float3(0, 3, 0))
                if hostGame.mechBlocked(q, .sylvara) || abs(q.y - p.y) > 3 { return false }
                d += 2
            }
            return true
        }
        var called: Mech?
        var runYaw: Float = 0
        for st in hr.stations where called == nil {
            me.pos = ground(st.pos + float3(sin(st.yaw), 0, cos(st.yaw)) * 1.5)
            guard let m = hostGame.callMech(for: me, kind: .sylvara) else { continue }
            // A way to run with nearly a hundred metres of open ground ahead.
            if let yaw = (0..<24).map({ Float($0) * .pi / 12 }).first(where: { room(m.pos, viewForward(yaw: $0, pitch: 0), 90) }) {
                runYaw = yaw
                called = m
            } else {
                hostGame.mechs.removeAll { $0 === m }
            }
        }
        guard let mech = called else {
            check("a SYLVARA comes down at a station with room to run", false)
            return false
        }
        for (k, s) in hostGame.soldiers.enumerated() where s !== me {
            s.brain = nil
            s.pos = ground(mech.pos + float3(300 + Float(k) * 20, 0, 300))
        }
        me.vel = .zero
        me.motion = Motion()
        func footState(_ s: Soldier) -> String {
            String(format: "scoped %@ ads %.2f cooldown %.2f crouch %.2f %@ ground %@ wind %.2f knife %@ using %@ suit %@ downed %@ speed %.1f",
                   "\(s.scoped)", s.adsT, s.cooldown, s.crouch, "\(s.motion.state)", "\(s.onGround)", s.motion.sprintWind, "\(s.knifeInHand)",
                   "\(String(describing: s.kit.using))", "\(s.kit.suit)", "\(s.kit.downed)", length(float2(s.vel.x, s.vel.z)))
        }
        // On foot first, before the mech: sprint always on sprints.
        do {
            var run = UserCmd(yaw: runYaw + .pi, pitch: 0)
            run.forward = 1
            run.sprint = true
            play(1.5, run)
            check("on foot with sprint always on, the joiner sprints", you.motion.sprinting && me.motion.sprinting,
                  "here: " + footState(you) + "; host: " + footState(me))
            play(0.5, UserCmd(yaw: runYaw, pitch: 0))
        }
        // A mobile buy station, planted from the joiner's own Mac: Buy away from a station asks the host, which plants
        // it, and it stands on both.
        do {
            me.kit.mobileStation = true
            _ = wait(2) {
                step()
                return you.kit.mobileStation
            }
            let spot = clientGame.plantSpot(for: you) != nil
            let asked = clientGame.plantFromBuyKey()
            let seen = wait(3) {
                step()
                return clientGame.royale?.stations.contains { $0.planted && $0.owner == you.id } == true
            }
            check("the joiner plants a mobile buy station from their own Mac: the host plants it, and it stands on both",
                  spot && asked && seen && hr.stations.contains { $0.planted && $0.owner == me.id } && !me.kit.mobileStation && !you.kit.mobileStation,
                  "room here \(spot), asked \(asked), seen \(seen)")
            hr.stations.removeAll { $0.planted }
            check("taken away on the host, it goes on the joiner's Mac too", wait(2) {
                step()
                return clientGame.royale?.stations.contains { $0.planted } == false
            })
        }
        mech.dropT = 0
        mech.yaw = me.yaw
        hostGame.boardMech(me, mech)
        mech.embarkT = 1
        let startYaw = wrapAngle(runYaw - 1.2)
        mech.yaw = startYaw
        cmd = UserCmd(yaw: startYaw, pitch: 0)
        _ = wait(3) {
            step()
            return clientGame.mech(piloting: you) != nil && clientGame.predictsMech(clientGame.mech(piloting: you)!)
        }
        guard let mine = clientGame.mech(piloting: you) else {
            check("the joiner is in their mech, on their own Mac too", false)
            return false
        }
        check("the joiner is in their mech, on their own Mac too, and steers it there", mine.isSylvara && clientGame.predictsMech(mine), "")
        play(0.5)

        // Aim: the mech turns with the mouse the frame it moves, not when the host says so.
        do {
            var c = UserCmd(yaw: wrapAngle(startYaw + 1.2), pitch: 0.2)
            c.sprint = true
            cmd = c
            step()
            check("it turns and looks up the moment they aim", abs(wrapAngle(mine.yaw - c.yaw)) < 1e-4 && abs(mine.pitch - 0.2) < 1e-4,
                  String(format: "yaw %.3f of %.3f", mine.yaw, c.yaw))
            let arm = clientGame.pose(of: mine).armR.transformDir(float3(0, 0, -1))
            let aim = viewForward(yaw: c.yaw, pitch: 0)
            check("and its rifle with it", dot(normalize(float3(arm.x, 0, arm.z)), normalize(float3(aim.x, 0, aim.z))) > 0.95, "")
            play(0.5)
            check("as the host has it soon after", abs(wrapAngle(mech.yaw - c.yaw)) < 1e-3, String(format: "%.3f", mech.yaw))
        }

        // Steering: it moves off the frame they press forward, and runs with sprint always on, here and on the host.
        do {
            var c = UserCmd(yaw: mine.yaw, pitch: 0)
            c.forward = 1
            c.sprint = true
            let from = mine.pos
            cmd = c
            step()
            let first = length(mine.pos - from)
            check("it moves off the moment they steer, before the host has heard", first > 0.005 && mech.speed < 0.01,
                  String(format: "%.3f m here, the host's at %.2f m/s", first, mech.speed))
            play(2)
            check("with sprint always on it runs, on their Mac and on the host", abs(mine.speed - Mech.Spec.sylvara.runSpeed) < 0.5
                  && abs(mech.speed - Mech.Spec.sylvara.runSpeed) < 0.5, String(format: "%.1f and %.1f m/s", mine.speed, mech.speed))
            play(1, UserCmd(yaw: mine.yaw, pitch: 0))
            check("and stops where the host stops it", length(mine.pos - mech.pos) < 0.15, String(format: "%.2f m apart", length(mine.pos - mech.pos)))
        }

        // Flight: off the ground, climbing; a roll to the right; a hover.
        do {
            var up = UserCmd(yaw: mine.yaw, pitch: 0)
            up.jump = true
            cmd = up
            step()
            check("it takes off the moment Jump is pressed", mine.aloft, "")
            play(1.5)
            let right = float3(cos(mine.yaw), 0, -sin(mine.yaw))
            var roll = UserCmd(yaw: mine.yaw, pitch: 0)
            roll.roll = 1
            let rollFrom = mine.pos
            cmd = roll
            step()
            check("and rolls the moment they ask", mine.rollT > 0, "")
            play(Mech.rollTime, UserCmd(yaw: mine.yaw, pitch: 0))
            let side = dot(mine.pos - rollFrom, right)
            play(0.6)
            check("as far as the host takes it, and where the host has it", side > 22 && length(mine.pos - mech.pos) < 0.5,
                  String(format: "%.1f m across, %.2f m from the host's", side, length(mine.pos - mech.pos)))
            var tap = UserCmd(yaw: mine.yaw, pitch: 0)
            tap.jump = true
            play(dt, tap)
            play(dt * 4, UserCmd(yaw: mine.yaw, pitch: 0))
            play(dt, tap)
            play(1, UserCmd(yaw: mine.yaw, pitch: 0))
            check("a double tap of Jump hovers it, here and on the host", mine.hover && mech.hover, "\(mine.hover) \(mech.hover)")
            var dive = UserCmd(yaw: mine.yaw, pitch: 0)
            dive.crouch = true
            _ = wait(12) {
                cmd = dive
                step()
                return !mech.aloft && !mine.aloft
            }
            play(0.5, UserCmd(yaw: mine.yaw, pitch: 0))
            check("down again, both agree it is on the ground", !mech.aloft && !mine.aloft && length(mine.pos - mech.pos) < 0.3,
                  String(format: "%.2f m apart", length(mine.pos - mech.pos)))
        }
        check("what the host says moves their mech only a little from where their Mac had it",
              client.averageMechCorrection < 0.1 && client.largestMechCorrection < 2,
              String(format: "%d corrections, mean %.3f m, largest %.2f m", client.mechCorrectionCount, client.averageMechCorrection, client.largestMechCorrection))

        // The scope, up the moment they ask; climbed out with it up, they are not left aiming on foot, and sprint.
        do {
            var scope = UserCmd(yaw: mine.yaw, pitch: 0)
            scope.scopeToggle = true
            cmd = scope
            step()
            check("SYLVARA's scope comes up the moment they ask", you.scoped, "")
            play(0.5, UserCmd(yaw: mine.yaw, pitch: 0))
            check("and on the host", me.scoped, "")
            var out = UserCmd(yaw: mine.yaw, pitch: 0)
            out.use = true
            play(0.2, out)
            play(0.5, UserCmd(yaw: mine.yaw, pitch: 0))
            check("Use climbs out", me.mechID == nil && you.mechID == nil, "")
            check("and the scope goes down with it: not aiming down their own sights on foot", !me.scoped && !you.scoped, "\(me.scoped) \(you.scoped)")
            var run = UserCmd(yaw: you.yaw, pitch: 0)
            run.forward = 1
            run.sprint = true
            play(2, run)
            check("on foot with sprint always on, they sprint", you.motion.sprinting && me.motion.sprinting && length(float2(you.vel.x, you.vel.z)) > Move.jogSpeed + 0.5,
                  "here: " + footState(you) + "; host: " + footState(me))
        }

        let mean = host.server.sentPackets > 0 ? Double(host.server.sentBytes) / Double(host.server.sentPackets) : 0
        check("nothing the host sends is too big for one Wi-Fi frame", host.server.fragmentedSent == 0,
              String(format: "%d of %d too big, the biggest %d bytes, %.0f on average", host.server.fragmentedSent, host.server.sentPackets, host.server.largestSent, mean))
        check("nor anything the joiner sends", socket.largestSent <= NetConfig.unfragmented, "biggest \(socket.largestSent) bytes")
        client.stop()
        host.stop()
        print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
        return failures == 0
    }
}
