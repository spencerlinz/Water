import Foundation
import QuartzCore
import simd

/// `Slipstream --net-mech`: a battle royale between two copies of the game in one process, over real UDP on loopback
/// (port 0, never the game's own) through a simulated bad link, where the joining player pilots a SYLVARA. Their mech
/// turns the moment they aim and moves the moment they steer, as the host's does for its own pilot (`mechPredict`),
/// and the host's word puts it right without jumps (`reconcileMech`): walking and running with sprint always on, taking
/// off, rolling and hovering, the scope. Climbed out of with the scope up, they are not left aiming down their own
/// sights on foot, and sprint there. Someone else's mech walks there as on the host, kneels there when its pilot climbs
/// out, and wrecked, comes down there the same way. And nothing the host sends is too big for one Wi-Fi frame.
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
        // The host's own player's input, when they pilot a mech for the joiner to watch.
        var hostCmd: UserCmd?
        var frameAt = CACurrentMediaTime()
        func step() {
            host.pump()
            if host.started { hostGame.update(dt: dt, playerCmd: hostCmd) }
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
        // Room to walk `dist` metres that way from `p`, for a SYLVARA; with `level`, with no step up or down on the way
        // (onto a parked car and off it).
        func room(_ p: float3, _ dir: float3, _ dist: Float, level: Bool = false) -> Bool {
            var d: Float = 2
            var last = hostGame.mechGround(p + float3(0, 3, 0))
            while d <= dist {
                var q = p + dir * d
                q.y = hostGame.mechGround(q + float3(0, 3, 0))
                if hostGame.mechBlocked(q, .sylvara) || abs(q.y - p.y) > 3 || (level && abs(q.y - last) > 0.5) { return false }
                last = q.y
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
        let start = mech.pos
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
            play(1, UserCmd(yaw: mine.yaw, pitch: 0))
            check("with nothing held it hovers, here and on the host", mine.hover && mech.hover, "\(mine.hover) \(mech.hover)")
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
            // (Climbing out is the way in played backward: `MechBoarding.swift`.)
            play(mine.spec.embarkTime * Mech.leaveTimeScale + 0.5, UserCmd(yaw: mine.yaw, pitch: 0))
            check("Use climbs out", me.mechID == nil && you.mechID == nil, "")
            check("and the scope goes down with it: not aiming down their own sights on foot", !me.scoped && !you.scoped, "\(me.scoped) \(you.scoped)")
            var run = UserCmd(yaw: you.yaw, pitch: 0)
            run.forward = 1
            run.sprint = true
            play(2, run)
            check("on foot with sprint always on, they sprint", you.motion.sprinting && me.motion.sprinting && length(float2(you.vel.x, you.vel.z)) > Move.jogSpeed + 0.5,
                  "here: " + footState(you) + "; host: " + footState(me))
        }

        // Someone else's mech as the joiner sees it, walking and then stepping sideways: drawn as the host draws it at
        // each point of its stride (`Mech.pose`, from what is synced, the stride run on between the host's word).
        if let pilot = hostGame.player {
            // Steered by `hostCmd` meanwhile, not by the autopilot.
            hostGame.playerAutopilot = false
            pilot.alive = true
            // From beside where it came down, along the same way, where the ground ahead is level: the stride on open
            // ground is what this measures, not one onto a parked car and off it.
            let sideways = float3(cos(runYaw), 0, -sin(runYaw))
            let walkFrom = ([0, 4, -4, 8, -8, 12, -12, 16, -16] as [Float]).lazy.map { start + sideways * $0 }
                .first { room($0, viewForward(yaw: runYaw, pitch: 0), 30, level: true) } ?? start
            pilot.pos = walkFrom
            let other = Mech(id: hostGame.mechSerial + 1, owner: pilot.id, squad: pilot.squad, at: walkFrom, yaw: runYaw, kind: .sylvara)
            hostGame.mechSerial += 1
            other.dropT = 0
            other.pos.y = hostGame.mechGround(walkFrom + float3(0, 3, 0))
            hostGame.mechs.append(other)
            hostGame.boardMech(pilot, other)
            other.embarkT = 1
            other.useHeld = false
            hostCmd = UserCmd(yaw: runYaw, pitch: 0)
            play(0.6)
            struct Shape { var phase: Float; var at: [float3] }
            func shape(_ g: Game, _ m: Mech) -> Shape {
                let p = g.pose(of: m)
                let b = m.shownPos
                let r = float3(cos(m.legYaw), 0, -sin(m.legYaw)), back = float3(sin(m.legYaw), 0, cos(m.legYaw))
                func local(_ q: float3) -> float3 { let d = q - b; return float3(dot(d, r), d.y, dot(d, back)) }
                let phase = m.stride - 2 * .pi * (m.stride / (2 * .pi)).rounded(.down)
                return Shape(phase: phase, at: [local(p.ankle[0]), local(p.ankle[1]), local(p.knee[0]), local(p.knee[1]), local(p.pelvis.translation)])
            }
            /// For each of the joiner's, the host's at the same point in the stride (between the two of its frames either
            /// side of it): how far apart the feet, knees and hips are, the furthest of them.
            func compare(_ theirs: [Shape], _ host: [Shape]) -> (mean: Float, worst: Float, n: Int) {
                var errs: [Float] = []
                for c in theirs {
                    var best = Float.greatestFiniteMagnitude
                    for (h0, h1) in zip(host, host.dropFirst()) {
                        let span = wrapAngle(h1.phase - h0.phase), into = wrapAngle(c.phase - h0.phase)
                        guard span > 1e-4, span < 0.4, into >= 0, into <= span else { continue }
                        let t = into / span
                        best = Swift.min(best, zip(c.at, zip(h0.at, h1.at)).map { length($0 - ($1.0 + ($1.1 - $1.0) * t)) }.max() ?? 0)
                    }
                    if best < .greatestFiniteMagnitude { errs.append(best) }
                }
                errs.sort()
                let mean = errs.isEmpty ? 99 : errs.reduce(0, +) / Float(errs.count)
                return (mean, errs.isEmpty ? 99 : errs[Int(Float(errs.count - 1) * 0.9)], errs.count)
            }
            /// How far apart, and how far it went on the host meanwhile (metres).
            func walk(_ seconds: Float, _ c: UserCmd) -> (mean: Float, worst: Float, n: Int, moved: Float) {
                hostCmd = c
                play(0.8)
                let from = other.pos
                var host: [Shape] = [], theirs: [Shape] = []
                for _ in 0..<Int(seconds / dt) {
                    step()
                    host.append(shape(hostGame, other))
                    if let seen = clientGame.mechs.first(where: { $0.id & 255 == other.id & 255 }), !clientGame.predictsMech(seen) {
                        theirs.append(shape(clientGame, seen))
                    }
                }
                let e = compare(theirs, host)
                return (e.mean, e.worst, e.n, length(float2(other.pos.x - from.x, other.pos.z - from.z)))
            }
            var ahead = UserCmd(yaw: runYaw, pitch: 0)
            ahead.forward = 1
            let walked = walk(1.6, ahead)
            let side = float3(cos(runYaw), 0, -sin(runYaw))
            let strafe: Float = room(other.pos, side, 26) ? 1 : room(other.pos, -side, 26) ? -1 : 0
            var across = UserCmd(yaw: runYaw, pitch: 0)
            across.strafe = strafe
            let crabbed = strafe == 0 ? (mean: Float(0), worst: Float(0), n: 1, moved: Float(9)) : walk(1.2, across)
            hostCmd = UserCmd(yaw: runYaw, pitch: 0)
            play(0.6)
            check("someone else's mech walks on the joiner's Mac as on the host: feet, knees and hips where the host has them at each point of its stride",
                  walked.n > 40 && walked.moved > 4 && walked.mean < 0.12 && walked.worst < 0.3
                    && crabbed.n > 0 && crabbed.moved > 2 && crabbed.mean < 0.15 && crabbed.worst < 0.4,
                  String(format: "walking %.1f m: %.2f m apart on average, %.2f at most (90th), %d frames; stepping sideways %.1f m: %.2f, %.2f, %d frames%@",
                         walked.moved, walked.mean, walked.worst, walked.n, crabbed.moved, crabbed.mean, crabbed.worst, crabbed.n,
                         strafe == 0 ? " (no room: not tried)" : ""))
            var out = UserCmd(yaw: runYaw, pitch: 0)
            out.use = true
            hostCmd = out
            play(0.2)
            hostCmd = nil
            play(Mech.longestLeave + 0.3)

            // Left standing empty, it kneels on the joiner's Mac as on the host (`MechStates.swift`); wrecked from in
            // front, it comes down the same way on both, and goes up on both.
            func seen() -> Mech? { clientGame.mechs.first { $0.id & 255 == other.id & 255 } }
            func hips(_ g: Game, _ m: Mech) -> Float { g.pose(of: m).pelvis.translation.y - m.pos.y }
            play(Mech.kneelTime + 0.8)
            let hostHips = hips(hostGame, other), joinerHips = seen().map { hips(clientGame, $0) } ?? 99
            check("left empty, it kneels on the joiner's Mac as on the host", hostHips < other.spec.hipHeight * 0.75 && abs(joinerHips - hostHips) < 0.15,
                  String(format: "hips %.2f m up on the host, %.2f on the joiner's Mac (%.2f standing)", hostHips, joinerHips, other.spec.hipHeight))
            func body(_ g: Game, _ m: Mech) -> [float3] {
                let p = g.pose(of: m)
                return [p.pelvis.translation, p.torso.transformPoint(float3(0, 1, 0) * Mech.size), p.knee[0], p.knee[1], p.armR.translation]
            }
            let front = viewForward(yaw: other.legYaw, pitch: 0)
            hostGame.damageMech(other, other.health + 1, by: nil, at: other.pos + front * other.spec.radius + float3(0, other.spec.hipHeight, 0))
            var hostDown: [float3]?, joinerDown: [float3]?
            var collapsedThere = false
            func state(_ m: Mech) -> String {
                String(format: "at (%.2f, %.2f, %.2f) legs %.2f hull %.2f falls (%.2f, %.2f) t %.3f", m.pos.x, m.pos.y, m.pos.z, m.legYaw, m.yaw,
                       m.states.fallDir.x, m.states.fallDir.y, m.states.wreckT)
            }
            var hostState = "", joinerState = ""
            for _ in 0..<Int(2 / dt) {
                step()
                if hostDown == nil, other.states.wreckT >= 1.15, hostGame.mechs.contains(where: { $0 === other }) { hostDown = body(hostGame, other); hostState = state(other) }
                if let c = seen(), c.states.wreckT >= 0 {
                    collapsedThere = true
                    if joinerDown == nil && c.states.wreckT >= 1.15 { joinerDown = body(clientGame, c); joinerState = state(c) }
                }
            }
            let apart = hostDown.flatMap { h in joinerDown.map { j in zip(h, j).map { length($0 - $1) }.max() ?? 99 } } ?? 99
            check("wrecked, it comes down on the joiner's Mac as on the host, and goes up on both",
                  collapsedThere && apart < 0.35 && !hostGame.mechs.contains { $0 === other } && seen() == nil,
                  String(format: "down %@ on the host, %@ on the joiner's Mac, %.2f m apart at most; gone on the host %@, there %@",
                         "\(hostDown != nil)", "\(joinerDown != nil)", apart, "\(!hostGame.mechs.contains { $0 === other })", "\(seen() == nil)")
                    + (apart > 0.35 ? "; host " + hostState + ", joiner " + joinerState + "; apart by point: "
                        + (hostDown.flatMap { h in joinerDown.map { j in zip(h, j).map { String(format: "%.2f", length($0 - $1)) }.joined(separator: " ") } } ?? "") : ""))
            hostGame.playerAutopilot = true
        }

        // The cleric (`MechCleric.swift`) from the joiner's own Mac: its shield raised (held: up there at once, and on
        // the host), its spear thrown (the host flies it; it flies out on the joiner's Mac where the host has it) and
        // called back, and its bubble up on both.
        do {
            me.alive = true
            let cl = Mech(id: hostGame.mechSerial + 1, owner: me.id, squad: me.squad, at: start, yaw: runYaw, kind: .cleric)
            hostGame.mechSerial += 1
            cl.dropT = 0
            cl.pos.y = hostGame.mechGround(start + float3(0, 3, 0))
            cl.features.insert(.bubble)
            hostGame.mechs.append(cl)
            me.pos = cl.pos + float3(cos(runYaw), 0, -sin(runYaw)) * (cl.spec.radius + 1.5)
            hostGame.boardMech(me, cl)
            cl.embarkT = 1
            cl.useHeld = false
            let plain = UserCmd(yaw: runYaw, pitch: -0.05)
            cmd = plain
            _ = wait(3) {
                step()
                return clientGame.mech(piloting: you).map { $0.isCleric && clientGame.predictsMech($0) } == true
            }
            if let seen = clientGame.mech(piloting: you), seen.isCleric {
                play(0.4)
                var hold = plain
                hold.katanaGuard = true
                cmd = hold
                step()
                let atOnce = seen.guardUp
                play(Mech.guardTime + 0.4, hold)
                check("the joiner raises the cleric's shield: up on their own Mac at once, and on the host",
                      atOnce && seen.guardK > 0.95 && cl.guardUp && cl.guardK > 0.95, String(format: "%.2f here, %.2f on the host", seen.guardK, cl.guardK))
                play(Mech.guardTime + 0.3, plain)
                var fire = plain
                fire.fire = true
                play(dt, fire)
                _ = wait(3) {
                    cmd = plain
                    step()
                    return cl.spear.phase != .hand && seen.spear.phase != .hand
                }
                play(0.3, plain)
                let apart = length(seen.spear.at - cl.spear.at)
                check("its spear, thrown: flying out on the host, and on the joiner's Mac where the host has it",
                      cl.spear.phase != .hand && seen.spear.phase == cl.spear.phase && apart < 12,
                      String(format: "%.1f m apart, %.0f m out", apart, cl.spear.flown))
                play(dt, fire)
                let back = wait(6) {
                    cmd = plain
                    step()
                    return cl.spear.phase == .hand && seen.spear.phase == .hand
                }
                check("Fire again calls it back to the hand, on both", back && seen.spearCool > 0, "")
                var bubble = plain
                bubble.grenade = true
                play(dt, bubble)
                let up = wait(2) {
                    cmd = plain
                    step()
                    return seen.bubbleT > 0
                }
                play(0.5, plain)
                check("its bubble goes up on the host and on the joiner's Mac", up && cl.bubbleT > 0 && abs(seen.bubbleT - cl.bubbleT) < 0.4,
                      String(format: "%.1f s left here, %.1f on the host", seen.bubbleT, cl.bubbleT))
            } else {
                check("the joiner is in the cleric, on their own Mac too", false, "")
            }
            var out = plain
            out.use = true
            play(0.2, out)
            play(Mech.longestLeave + 0.3, plain)
            hostGame.mechs.removeAll { $0 === cl }
            play(0.3)
        }

        // PHASM for the joiner (`MechPhasm.swift`): it runs and crawls on their Mac as they steer it, where the host has it;
        // Jump blinks it there the moment they press it, and it comes out where the host has it; standing still it cloaks
        // on both; its pistol's rounds are the host's word.
        do {
            var found: Mech?
            var lane: Float = 0
            for st in hr.stations where found == nil {
                me.pos = ground(st.pos + float3(sin(st.yaw), 0, cos(st.yaw)) * 1.5)
                me.vel = .zero
                guard me.mechID == nil, let m = hostGame.callMech(for: me, kind: .phasm) else { continue }
                m.features.formUnion([.cloak, .cluster])
                if let yaw = (0..<24).map({ Float($0) * .pi / 12 }).first(where: { room(m.pos, viewForward(yaw: $0, pitch: 0), 70) }) {
                    lane = yaw
                    found = m
                } else {
                    hostGame.mechs.removeAll { $0 === m }
                }
            }
            if let pm = found {
                pm.dropT = 0
                pm.yaw = lane
                pm.legYaw = lane
                hostGame.boardMech(me, pm)
                pm.embarkT = 1
                cmd = UserCmd(yaw: lane, pitch: 0)
                _ = wait(3) {
                    step()
                    return clientGame.mech(piloting: you).map { $0.isPhasm && clientGame.predictsMech($0) } ?? false
                }
                if let pmine = clientGame.mech(piloting: you), pmine.isPhasm {
                    play(0.5, UserCmd(yaw: lane, pitch: 0))
                    var run = UserCmd(yaw: lane, pitch: 0)
                    run.forward = 1
                    run.sprint = true
                    play(1.0, run)
                    let speeds = (pmine.speed, pm.speed)
                    play(1, UserCmd(yaw: lane, pitch: 0))
                    check("the joiner's PHASM runs on their Mac as on the host, and stops where the host stops it",
                          abs(speeds.0 - Mech.Spec.phasm.runSpeed) < 1 && length(pmine.pos - pm.pos) < 0.2,
                          String(format: "%.1f and %.1f m/s; %.2f m apart", speeds.0, speeds.1, length(pmine.pos - pm.pos)))
                    var low = UserCmd(yaw: lane, pitch: 0)
                    low.crouch = true
                    cmd = low
                    step()
                    check("Crouch puts it low on its limbs the moment they press it", pmine.phasm.attached, "")
                    low.forward = 1
                    play(1.2, low)
                    low.forward = 0
                    play(0.8, low)
                    check("crawling, it is low on both, where the host has it", pm.phasm.attached && pmine.phasm.attached && length(pmine.pos - pm.pos) < 0.3,
                          String(format: "%.2f m apart", length(pmine.pos - pm.pos)))
                    play(0.6, UserCmd(yaw: lane, pitch: 0))
                    let from = pmine.pos
                    var jump = UserCmd(yaw: lane, pitch: 0)
                    jump.jump = true
                    cmd = jump
                    step()
                    let blinking = pmine.phasm.blinkT > 0
                    play(0.9, UserCmd(yaw: lane, pitch: 0))
                    let went = length(float2(pmine.pos.x - from.x, pmine.pos.z - from.z))
                    check("Jump blinks it the moment they press it, and it comes out 25 m on where the host has it",
                          blinking && abs(went - Mech.blinkReach) < 1.2 && length(pmine.pos - pm.pos) < 0.5,
                          String(format: "%.1f m; %.2f m from the host's", went, length(pmine.pos - pm.pos)))
                    play(Mech.phasmStill + Mech.phasmFadeOut + 0.8, UserCmd(yaw: lane, pitch: 0))
                    check("standing still it cloaks, on the host and on the joiner's Mac", pm.phasm.cloak >= 1 && pmine.phasm.cloak >= 1 && pmine.cloaked,
                          String(format: "%.2f and %.2f", pm.phasm.cloak, pmine.phasm.cloak))
                    var sights = UserCmd(yaw: lane, pitch: 0)
                    sights.scopeToggle = true
                    play(dt, sights)
                    play(0.5, UserCmd(yaw: lane, pitch: 0))
                    check("the sights key brings the revolver up to the eye the moment they press it, and the host has it aimed too",
                          you.scoped && pmine.phasm.aiming && pmine.phasm.ads > 0.9 && me.scoped && pm.phasm.aiming, "")
                    let shotFrom = pm.pos
                    var fire = UserCmd(yaw: lane, pitch: 0)
                    fire.fire = true
                    play(dt, fire)
                    play(0.8, UserCmd(yaw: lane, pitch: 0))
                    check("a pistol shot: a round fewer on both, and seen again", pm.phasm.ammo == Mech.pistolShots - 1 && pmine.phasm.ammo == Mech.pistolShots - 1
                          && pmine.phasm.cloak == 0, "\(pm.phasm.ammo) and \(pmine.phasm.ammo)")
                    let back = dot(shotFrom - pm.pos, viewForward(yaw: lane, pitch: 0))
                    check("its kick shoves it back, where the host and the joiner's Mac both have it", back > 0.8 && length(pmine.pos - pm.pos) < 0.3,
                          String(format: "%.2f m back; %.2f m apart", back, length(pmine.pos - pm.pos)))
                    // The swap key, as the joiner's own Mac asks (`GameView.phasmSwapSlot`: the load it isn't in): the other
                    // load and back, on the host and on their Mac.
                    let startPistol = pmine.phasm.pistol
                    for want in [!startPistol, startPistol] {
                        var swap = UserCmd(yaw: lane, pitch: 0)
                        swap.selectSlot = pmine.phasm.pistol ? 0 : 1
                        play(dt, swap)
                        play(0.6, UserCmd(yaw: lane, pitch: 0))
                        check("the joiner's swap key changes PHASM's load to the \(want ? "pistol" : "shotgun"), on the host and on their Mac",
                              pm.phasm.pistol == want && pmine.phasm.pistol == want, "host \(pm.phasm.pistol), theirs \(pmine.phasm.pistol)")
                    }
                    play(dt, sights)
                    play(0.3, UserCmd(yaw: lane, pitch: 0))
                    var out = UserCmd(yaw: lane, pitch: 0)
                    out.use = true
                    play(0.2, out)
                    play(Mech.longestLeave + 0.5, UserCmd(yaw: lane, pitch: 0))
                } else {
                    check("the joiner is in their PHASM, on their own Mac too", false, "")
                }
            } else {
                check("a PHASM comes down at a station with room to run", false, "")
            }
        }

        // THE SEEKER for the joiner (`MechSeeker.swift`): Fire tears up a lump (in its claw on both), Fire again throws
        // it (it flies on the joiner's Mac where the host has it, and is gone from both where it lands); walking, it
        // leaves its vines on both; its grasp holds an enemy on the host, and the joiner's Mac knows who it holds. Then
        // the joiner on foot, held in the host's SEEKER's vines: rooted on their own Mac too, and mashing Jump tears
        // them free on the host.
        do {
            me.alive = true
            var found: Mech?
            var lane: Float = 0
            for st in hr.stations where found == nil {
                me.pos = ground(st.pos + float3(sin(st.yaw), 0, cos(st.yaw)) * 1.5)
                me.vel = .zero
                guard me.mechID == nil, let m = hostGame.callMech(for: me, kind: .seeker) else { continue }
                m.features.insert(.grasp)
                if let yaw = (0..<24).map({ Float($0) * .pi / 12 }).first(where: { room(m.pos, viewForward(yaw: $0, pitch: 0), 70) }) {
                    lane = yaw
                    found = m
                } else {
                    hostGame.mechs.removeAll { $0 === m }
                }
            }
            if let sk = found {
                sk.dropT = 0
                sk.yaw = lane
                sk.legYaw = lane
                hostGame.boardMech(me, sk)
                sk.embarkT = 1
                sk.useHeld = false
                let plain = UserCmd(yaw: lane, pitch: -0.1)
                cmd = plain
                _ = wait(3) {
                    step()
                    return clientGame.mech(piloting: you).map { $0.isSeeker && clientGame.predictsMech($0) } ?? false
                }
                if let mine = clientGame.mech(piloting: you), mine.isSeeker {
                    play(0.5, plain)
                    var fire = plain
                    fire.fire = true
                    play(dt, fire)
                    play(Mech.tearTime + 0.3, plain)
                    let idle = sk.seeker.rock == 0 && mine.seeker.rock == 0
                    // Debris left lying in front of it (as a punch leaves it): there on the joiner's Mac too.
                    hostGame.dropLump(at: sk.pos + viewForward(yaw: lane, pitch: 0) * 9, brick: true)
                    let seenThere = wait(2) {
                        step()
                        return clientGame.lumpsInReach(mine) == 1
                    }
                    check("with no debris in reach the joiner's Fire does nothing; debris left lying shows on their Mac, in reach",
                          idle && seenThere, "")
                    play(0.3, plain)
                    play(dt, fire)
                    let torn = wait(4) {
                        cmd = plain
                        step()
                        return sk.seeker.rock == 2 && mine.seeker.rock == 2
                    }
                    play(0.3, plain)
                    check("then their Fire picks it up: in the SEEKER's claw on the host and on their own Mac, gone from the ground on both",
                          torn && hostGame.collapse.lumps.isEmpty && clientGame.collapse.lumps.isEmpty,
                          "host \(sk.seeker.rock), joiner \(mine.seeker.rock); lying \(hostGame.collapse.lumps.count) and \(clientGame.collapse.lumps.count)")
                    play(0.4, plain)
                    // At the ground 50 m or so ahead.
                    var aimFar = UserCmd(yaw: lane, pitch: -0.22)
                    cmd = aimFar
                    play(0.3)
                    aimFar.fire = true
                    play(dt, aimFar)
                    aimFar.fire = false
                    var flying = false, apart: Float = 99
                    _ = wait(4) {
                        cmd = aimFar
                        step()
                        if let h = hostGame.projectiles.first(where: { $0.kind.isBoulder }), let j = clientGame.projectiles.first(where: { $0.kind.isBoulder }) {
                            flying = true
                            apart = Swift.min(apart, length(h.pos - j.pos))
                        }
                        return flying && !hostGame.projectiles.contains { $0.kind.isBoulder }
                    }
                    play(0.5, plain)
                    check("Fire again throws it: it flies on the joiner's Mac where the host has it, and lands gone from both",
                          flying && apart < Mech.rockSpeed * 0.08 && sk.seeker.rock == 0 && mine.seeker.rock == 0 && !clientGame.projectiles.contains { $0.kind.isBoulder },
                          String(format: "%.1f m apart at closest; in the claw %d and %d; %d still flying there", apart, Int(sk.seeker.rock), Int(mine.seeker.rock),
                                 clientGame.projectiles.filter { $0.kind.isBoulder }.count))
                    var walk = plain
                    walk.forward = 1
                    sk.seeker.trail.removeAll()
                    mine.seeker.trail.removeAll()
                    play(4, walk)
                    play(0.5, plain)
                    let pairs = mine.seeker.trail.map { p in sk.seeker.trail.map { length($0.at - p.at) }.min() ?? 99 }
                    check("walking, it leaves its vines behind it on both, in the same places",
                          sk.seeker.trail.count >= 4 && mine.seeker.trail.count >= 4 && (pairs.max() ?? 99) < Mech.trailEvery + 0.5,
                          String(format: "%d on the host, %d on the joiner's Mac, %.1f m apart at most", sk.seeker.trail.count, mine.seeker.trail.count, pairs.max() ?? -1))
                    // An enemy bot in front of it, held.
                    let bot = hostGame.soldiers.first { $0 !== me && !$0.isPlayer && !$0.npc && $0.squad != me.squad }
                    if let bot {
                        bot.alive = true
                        bot.health = 100
                        bot.kit = RoyaleKit()
                        bot.brain = nil
                        bot.pos = ground(sk.pos + viewForward(yaw: lane, pitch: 0) * 16)
                        bot.vel = .zero
                        play(0.5, plain)
                        var grasp = plain
                        grasp.grenade = true
                        play(dt, grasp)
                        let held = wait(3) {
                            cmd = plain
                            step()
                            return clientGame.soldiers.first(where: { $0.id == bot.id })?.vinedBy == mine.id && mine.seeker.graspT > 0
                        }
                        check("its grasp holds an enemy on the host, and the joiner's Mac knows who it holds",
                              held && bot.vinedBy == sk.id && sk.seeker.held.contains(bot.id), "")
                        bot.pos = ground(sk.pos + float3(300, 0, 300))
                    } else {
                        check("an enemy bot to hold", false, "")
                    }
                    var out = plain
                    out.use = true
                    play(0.2, out)
                    play(Mech.longestLeave + 0.3, plain)
                } else {
                    check("the joiner is in their SEEKER, on their own Mac too", false, "")
                }
                hostGame.mechs.removeAll { $0 === sk }
                play(0.3)
            } else {
                check("a SEEKER comes down at a station with room", false, "")
            }

            // The joiner on foot, in the host's SEEKER's vines.
            if let pilot = hostGame.player, me.mechID == nil {
                hostGame.playerAutopilot = false
                pilot.alive = true
                pilot.kit = RoyaleKit()
                me.alive = true
                me.health = 100
                me.kit = RoyaleKit()
                let at = hostGame.mechGround(me.pos + float3(0, 3, 0))
                let toward = normalize(float3(1, 0, 0.3))
                let spot = float3(me.pos.x, at, me.pos.z) - toward * 18
                pilot.pos = spot
                let hs = Mech(id: hostGame.mechSerial + 1, owner: pilot.id, squad: pilot.squad, at: spot, yaw: atan2(-toward.x, -toward.z), kind: .seeker)
                hostGame.mechSerial += 1
                hs.dropT = 0
                hs.pos.y = hostGame.mechGround(spot + float3(0, 3, 0))
                hs.features.insert(.grasp)
                hostGame.mechs.append(hs)
                hostGame.boardMech(pilot, hs)
                hs.embarkT = 1
                hs.useHeld = false
                hostCmd = UserCmd(yaw: hs.yaw, pitch: 0)
                cmd = UserCmd(yaw: 0, pitch: 0)
                play(1)
                var g = UserCmd(yaw: hs.yaw, pitch: 0)
                g.grenade = true
                hostCmd = g
                play(dt)
                hostCmd = UserCmd(yaw: hs.yaw, pitch: 0)
                let caught = wait(3) {
                    step()
                    return you.vinedBy != nil
                }
                let from = you.pos
                var run = UserCmd(yaw: 0, pitch: 0)
                run.forward = 1
                run.sprint = true
                play(1, run)
                let moved = length(float2(you.pos.x - from.x, you.pos.z - from.z))
                check("held in the host's SEEKER's vines, the joiner is rooted where they stand, on their own Mac too",
                      caught && me.vinedBy == hs.id && moved < 0.4, String(format: "moved %.2f m trying to run", moved))
                var presses = 0
                let freed = wait(8) {
                    var c = UserCmd(yaw: 0, pitch: 0)
                    c.jump = presses % 6 < 3
                    cmd = c
                    step()
                    presses += 1
                    return me.vinedBy == nil
                }
                play(0.5, UserCmd(yaw: 0, pitch: 0))
                check("mashing Jump tears them free on the host, and their own Mac lets them go", freed && you.vinedBy == nil && hs.seeker.graspT > 0,
                      String(format: "%d presses, %.1f s", presses / 6, Float(presses) * dt))
                var out = UserCmd(yaw: hs.yaw, pitch: 0)
                out.use = true
                hostCmd = out
                play(0.2)
                hostCmd = nil
                play(Mech.longestLeave + 0.3)
                hostGame.mechs.removeAll { $0 === hs }
                hostGame.playerAutopilot = true
                play(0.3)
            }
        }

        // A bot's launcher in hand on the host is in its hand on the joiner's Mac too, and so is the rifle its brain puts
        // the launcher away for (`BotLaunchers.swift`). Any bot on its feet, where it stands: the host sends everyone.
        let bots = hostGame.soldiers.filter { !$0.npc && !$0.isPlayer && !$0.remoteControlled && $0.alive && !$0.kit.downed && $0.mechID == nil && !$0.kit.suit }
        if let bot = bots.first(where: { $0.squad == me.squad }) ?? bots.first {
            let oldBrain = bot.brain
            bot.brain = nil
            bot.equip(.rifle, mag: WeaponDef.rifle.magazine, reserve: 0)
            bot.kit.ammo[AmmoType.of(.rifle).rawValue] = 60
            bot.equip(.rocketLauncher, mag: 1, reserve: 0)
            play(1.5)
            let seen = clientGame.soldiers.first { $0.id == bot.id }
            let outThere = seen.map { $0.launcher == .rocketLauncher && $0.slot == 2 } ?? false
            bot.brain = BotBrain(soldier: bot)
            var hostAway = false, joinerAway = false
            for _ in 0..<Int(4 / dt) {
                step()
                if bot.slot == 0 { hostAway = true }
                if hostAway, let c = clientGame.soldiers.first(where: { $0.id == bot.id }), c.slot == 0, c.launcher == .rocketLauncher {
                    joinerAway = true
                    break
                }
            }
            check("a bot's launcher in its hand on the host is in its hand on the joiner's Mac, and so is the rifle it puts it away for",
                  outThere && hostAway && joinerAway, "soldier \(bot.id): launcher out there \(outThere), away on the host \(hostAway), on the joiner's Mac \(joinerAway)")
            bot.brain = oldBrain
        } else {
            check("a bot on its feet on the host, for its launcher", false, "")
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
