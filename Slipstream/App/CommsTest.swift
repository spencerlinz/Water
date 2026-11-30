import Foundation
import QuartzCore
import simd

/// `--comms-test`: squad comms (`Comms.swift`, `HUDComms.swift`), headless. Offline, in a royale on the test map: a
/// ping reaches the squad and not the enemy, makes a callout, and goes when its time is up; pinging your own marker
/// takes it down; a ping on an enemy marks them; the rate limit holds; a bot pings an enemy it sees and heads for a
/// human's "Going here"; the compass's bearings; name tags for friendlies only; the ping key's taps, double taps and
/// wheel. Online, between copies in one process over loopback (port 0, never the game's own): in a team match and in a
/// royale, a ping reaches the pinger's side and never the other, is taken down again, and goes in time.
enum CommsTest {
    static func run() -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { failures += 1 }
        }
        offline(check)
        keys(check)
        online(check)
        onlineRoyale(check)
        print(failures == 0 ? "ALL COMMS CHECKS PASSED" : "\(failures) FAILED")
        return failures == 0
    }

    static func testRoyaleMap() -> GameMap {
        let map = GameMap(id: .timberfall)
        if map.royale == nil { map.royale = RoyaleSim.makeTestLayout(map) }
        return map
    }

    /// A place on open ground with a clear look a good way along `yaw`: somewhere to stand and ping the ground ahead.
    static func openGround(_ game: Game, near: float3) -> (pos: float3, yaw: Float)? {
        let w = game.world
        for ring in 0..<12 {
            for k in 0..<12 {
                let a = Float(k) / 12 * 2 * .pi
                var p = near + float3(cos(a), 0, sin(a)) * Float(ring) * 9
                p.y = w.groundHeight(at: p + float3(0, 3, 0), radius: 0.3)
                for j in 0..<8 {
                    let yaw = Float(j) / 8 * 2 * .pi
                    let d = viewForward(yaw: yaw, pitch: 0)
                    let eye = p + float3(0, Body.standEye, 0)
                    // Nothing for 45 m at chest height, and the ground 25 m out about level with here.
                    guard w.raycast(origin: eye - float3(0, 0.4, 0), dir: d, maxT: 45) == nil else { continue }
                    let far = p + d * 25
                    let g = w.groundHeight(at: far + float3(0, 3, 0), radius: 0.3)
                    guard abs(g - p.y) < 1.2, w.waterLevel(far.x, far.z) == nil, w.waterLevel(p.x, p.z) == nil else { continue }
                    return (p, yaw)
                }
            }
        }
        return nil
    }

    // MARK: offline

    static func offline(_ report: (String, Bool, String) -> Void) {
        func check(_ name: String, _ ok: Bool, _ detail: String = "") { report(name, ok, detail) }
        let map = testRoyaleMap()
        let game = Game(map: map)
        simRandom.state = 11
        game.setupRoyale(player: CharacterRoster.fallback, name: "Tester", squads: 3, size: 3, seed: 4)
        guard let r = game.royale, let me = game.player else {
            check("a royale to test in", false, "")
            return
        }
        let dt: Float = 1 / 60
        r.phase = .live
        r.stages = []
        r.radius = 1e6
        r.nextRadius = 1e6
        let mates = game.soldiers.filter { $0.squad == me.squad && $0 !== me }
        let enemies = game.soldiers.filter { $0.squad != me.squad && !$0.npc }
        guard mates.count == 2, enemies.count >= 3, let spot = openGround(game, near: map.royale!.loot[0].position) else {
            check("squads and open ground to test on", false, "\(mates.count) mates, \(enemies.count) enemies")
            return
        }
        func put(_ s: Soldier, _ p: float3, yaw: Float = 0) {
            s.alive = true
            s.health = 100
            s.kit.downed = false
            s.kit.aboard = false
            s.pos = float3(p.x, game.world.groundHeight(at: p + float3(0, 3, 0), radius: 0.3), p.z)
            s.vel = .zero
            s.onGround = true
            s.motion = Motion()
            s.yaw = yaw
            s.pitch = 0
            s.brain?.reset()
            s.brain?.aimYaw = yaw
        }
        let ahead = viewForward(yaw: spot.yaw, pitch: 0)
        let side = float3(-ahead.z, 0, ahead.x)
        put(me, spot.pos, yaw: spot.yaw)
        put(mates[0], spot.pos - side * 3, yaw: spot.yaw)
        put(mates[1], spot.pos + side * 3, yaw: spot.yaw)
        // Everyone else out of it: held aboard the ship, high overhead, where nobody sees them and nothing happens to
        // them, so the match goes on.
        func park(_ s: Soldier) {
            s.kit.aboard = true
            s.vel = .zero
            s.pos = spot.pos + float3(0, 400, 0)
        }
        for e in enemies {
            park(e)
            e.brain = nil
        }
        for s in game.soldiers where s.npc { s.alive = false }
        // Nothing lying about to be pinged in place of the ground.
        r.eachLoot(near: spot.pos, within: 80) { r.loot[$0].taken = true }
        func step(_ seconds: Float, _ cmd: UserCmd? = nil) {
            var first = cmd
            for _ in 0..<Int(seconds / dt) {
                game.update(dt: dt, playerCmd: first ?? UserCmd(yaw: me.yaw, pitch: me.pitch))
                first = nil
            }
        }
        func ping(_ req: PingRequest?) {
            var c = UserCmd(yaw: me.yaw, pitch: me.pitch)
            c.ping = req
            step(dt, c)
        }
        // Bots keep their brains for later: for now they stand.
        let brains = mates.map { $0.brain }
        for m in mates { m.brain = nil }

        // A tap at the ground ahead: "Going here".
        let down = viewForward(yaw: spot.yaw, pitch: -0.18)
        let req = game.resolvePing(.quick, by: me, eye: me.eye, dir: down)
        check("a tap at the ground ahead is \"Going here\"", req?.kind == .going, "\(req.map { "\($0.kind)" } ?? "nothing")")
        ping(req)
        let made = game.comms.pings.first { $0.owner == me.id }
        check("the ping is up", made?.kind == .going && made.map { length($0.pos - (req?.pos ?? .zero)) < 0.01 } == true)
        let mateSees = game.pings(seenBy: mates[0]).contains { $0.owner == me.id }
        let enemySees = enemies.contains { e in game.pings(seenBy: e).contains { $0.owner == me.id } }
        check("squadmates see it, enemies don't", mateSees && !enemySees)
        check("it makes a callout with the pinger's name", game.comms.callouts.last.map { $0.name == "Tester" && $0.text == "Going here" } == true,
              game.comms.callouts.last.map { "\($0.name): \($0.text)" } ?? "none")
        // Pinging the marker again takes it down.
        if let m = made {
            let back = game.resolvePing(.quick, by: me, eye: me.eye, dir: m.pos - me.eye)
            check("a tap on your own marker is a cancel for it", back?.kind == .cancel && back?.target == Int32(m.id), "\(back.map { "\($0.kind)" } ?? "nothing")")
            ping(back)
            check("and it is gone", !game.comms.pings.contains { $0.id == m.id })
        }
        // Up again, it lasts its fifteen seconds and goes.
        ping(req)
        step(14)
        let stillUp = game.comms.pings.contains { $0.owner == me.id && $0.kind == .going }
        step(1.2)
        let gone = !game.comms.pings.contains { $0.owner == me.id && $0.kind == .going }
        check("a place pinged lasts about 15 s, then goes", stillUp && gone)
        // A new place takes the old one's place.
        ping(req)
        ping(game.resolvePing(.danger, by: me, eye: me.eye, dir: viewForward(yaw: spot.yaw, pitch: -0.12)))
        let places = game.comms.pings.filter { $0.owner == me.id && $0.kind.holdsPlace }
        check("a double tap is danger, and takes the place of the last place pinged", places.count == 1 && places.first?.kind == .danger,
              places.map { "\($0.kind)" }.joined(separator: " "))

        // An enemy 30 m ahead, in the open.
        game.comms.pings.removeAll { $0.owner == me.id }
        let e = enemies[0]
        // Somewhere from 18 to 40 m ahead where they can be seen whole: the test map is hilly.
        var range: Float = 18
        while range <= 40 {
            put(e, spot.pos + ahead * range, yaw: spot.yaw + .pi)
            if game.world.lineOfSight(me.eye, e.chest) && game.world.lineOfSight(me.eye, e.headCenter) && game.world.lineOfSight(me.eye, e.pos + float3(0, 0.3, 0)) { break }
            range += 2
        }
        print(String(format: "the enemy stands %.0f m ahead", range))
        let onEnemy = game.resolvePing(.quick, by: me, eye: me.eye, dir: e.chest - me.eye)
        check("a tap on an enemy is \"Enemy!\" on them", onEnemy?.kind == .enemy && onEnemy?.target == Int32(e.id), "\(onEnemy.map { "\($0.kind)" } ?? "nothing")")
        // A little off them still counts at that range.
        let nearly = game.resolvePing(.quick, by: me, eye: me.eye, dir: e.chest + side * 0.5 - me.eye)
        check("a little off them still marks them", nearly?.kind == .enemy)
        ping(onEnemy)
        let mark = game.comms.pings.first { $0.kind == .enemy && $0.owner == me.id }
        check("the enemy is marked, in red, just over them", mark.map { length($0.pos - e.chest) < 1.5 && $0.pos.y > e.headCenter.y && $0.kind.isEnemy } == true)
        check("its callout is \"Enemy!\"", game.comms.callouts.last?.text == "Enemy!")
        step(5)
        let enemyUp = game.comms.pings.contains { $0.kind == .enemy && $0.owner == me.id }
        step(1.2)
        check("an enemy mark lasts about 6 s", enemyUp && !game.comms.pings.contains { $0.kind == .enemy && $0.owner == me.id })
        park(e)

        // The wheel: "Need ammo" over the pinger.
        ping(game.resolvePing(.wheel(.needAmmo), by: me, eye: me.eye, dir: down))
        let ammo = game.comms.pings.first { $0.kind == .needAmmo }
        check("the wheel's \"Need ammo\" goes over the pinger", ammo.map { length(float2($0.pos.x - me.pos.x, $0.pos.z - me.pos.z)) < 0.5 && $0.pos.y > me.pos.y + 1.5 } == true)

        // The rate limit: ten at once gets four through.
        step(6)
        var accepted = 0
        for k in 0..<10 {
            if game.requestPing(PingRequest(kind: .looking, pos: spot.pos + ahead * Float(10 + k)), by: me) != nil { accepted += 1 }
        }
        check("pinging can't be spammed: ten at once, four get through", accepted == 4, "\(accepted)")
        step(1.3)
        check("and one more a little after", game.requestPing(PingRequest(kind: .looking, pos: spot.pos + ahead * 12), by: me) != nil)

        // Name tags: the two squadmates, never the player or an enemy.
        let hud = HUD(game: game)
        let tagged = Set(hud.nameTagSubjects(for: me).map(\.id))
        check("name tags for squadmates only", tagged == Set(mates.map(\.id)), "\(tagged.sorted())")
        mates[1].kit.downed = true
        check("a downed squadmate keeps theirs", hud.nameTagSubjects(for: me).contains { $0 === mates[1] })
        mates[1].kit.downed = false

        // The compass: north is -z, east +x.
        let bearings = [HUD.compassBearing(yaw: 0), HUD.compassBearing(yaw: -.pi / 2), HUD.compassBearing(yaw: .pi), HUD.compassBearing(yaw: .pi / 2)]
        let facing = bearings.enumerated().allSatisfy { abs($0.element - Float($0.offset) * 90) < 0.01 }
        check("the compass reads 0, 90, 180, 270 facing north, east, south, west", facing, bearings.map { String(format: "%.0f", $0) }.joined(separator: " "))
        let o = float3(5, 0, 5)
        let toward = [float3(5, 0, -20), float3(30, 0, 5), float3(5, 0, 30), float3(-20, 0, 5)].map { HUD.compassBearing(from: o, to: $0) }
        let placed = toward.enumerated().allSatisfy { abs($0.element - Float($0.offset) * 90) < 0.01 }
        check("a marker to the north, east, south and west sits at 0, 90, 180, 270", placed, toward.map { String(format: "%.0f", $0) }.joined(separator: " "))
        check("north is the map's north", abs(HUD.compassBearing(from: .zero, to: FacadeFace.north.out)) < 0.01 && abs(HUD.compassBearing(from: .zero, to: FacadeFace.east.out) - 90) < 0.01)
        // Facing north-east, a marker due east is 45 degrees right of the middle; one due north 45 left; and across north.
        let heading = HUD.compassBearing(yaw: -.pi / 4)
        let offs = [HUD.compassOffset(bearing: 90, heading: heading), HUD.compassOffset(bearing: 0, heading: heading), HUD.compassOffset(bearing: 10, heading: 350)]
        check("markers sit at the right place along it", abs(heading - 45) < 0.01 && abs(offs[0] - 45) < 0.01 && abs(offs[1] + 45) < 0.01 && abs(offs[2] - 20) < 0.01,
              offs.map { String(format: "%.0f", $0) }.joined(separator: " "))

        // A bot that sees an enemy pings it for the human.
        for (m, b) in zip(mates, brains) { m.brain = b }
        game.comms.clear()
        let bot = mates[0]
        put(bot, spot.pos - side * 3, yaw: spot.yaw)
        put(mates[1], spot.pos + side * 3, yaw: spot.yaw)
        put(e, spot.pos + ahead * 35 - side * 3, yaw: spot.yaw + .pi)
        e.alive = true
        e.health = 100
        var botPing: Ping?
        for _ in 0..<120 {
            step(dt)
            botPing = game.comms.pings.first { p in p.kind == .enemy && mates.contains { $0.id == p.owner } }
            if botPing != nil { break }
        }
        check("a bot that sees an enemy pings it", botPing.map { length($0.pos - e.chest) < 3 } == true,
              botPing.map { "by \(game.soldiers[$0.owner].name)" } ?? "no ping")
        check("and the human hears of it", game.comms.callouts.contains { line in line.enemy && mates.contains { $0.id == line.owner } })
        // Not every second: the squad's bots don't ping the same enemy again straight away.
        step(1.5)
        let marks = game.comms.pings.filter { p in p.kind == .enemy && mates.contains { $0.id == p.owner } }.count
        check("without pinging them over and over", marks == 1, "\(marks)")
        park(e)

        // A human's "Going here": the bots go there.
        step(1)
        let goal = spot.pos + ahead * 26 + side * 4
        put(bot, spot.pos - side * 3, yaw: spot.yaw)
        put(mates[1], spot.pos + side * 3, yaw: spot.yaw)
        put(me, spot.pos, yaw: spot.yaw)
        var goReq = game.resolvePing(.quick, by: me, eye: me.eye, dir: goal + float3(0, 0.05, 0) - me.eye)
        if goReq?.kind != .going {
            print("the tap at the place came out as \(goReq.map { "\($0.kind)" } ?? "nothing"); pinging it as a place")
            goReq = PingRequest(kind: .going, pos: float3(goal.x, game.world.groundHeight(at: goal + float3(0, 3, 0), radius: 0.3), goal.z))
        }
        ping(goReq)
        let going = game.comms.pings.first { $0.owner == me.id && $0.kind == .going }
        check("the bots say they're on their way", game.comms.callouts.contains { line in line.text == "On my way" && mates.contains { $0.id == line.owner } })
        var arrived = false
        var closest: Float = 999
        if let g = going {
            for _ in 0..<Int(14 / dt) {
                step(dt)
                let d = length(float2(bot.pos.x - g.pos.x, bot.pos.z - g.pos.z))
                closest = Swift.min(closest, d)
                if d < 5 {
                    arrived = true
                    break
                }
            }
        }
        check("a bot heads to a human's \"Going here\"", arrived, String(format: "closest %.1f m; match %@, me %@", closest, "\(r.phase)", me.alive ? "up" : "down"))
        let mate2 = length(float2(mates[1].pos.x - goal.x, mates[1].pos.z - goal.z))
        check("and so does the other", mate2 < 9, String(format: "%.1f m away", mate2))
    }

    // MARK: the ping key

    static func keys(_ report: (String, Bool, String) -> Void) {
        func check(_ name: String, _ ok: Bool, _ detail: String = "") { report(name, ok, detail) }
        let input = PingInput()
        let dt: Float = 1 / 60
        func hold(_ seconds: Float, look: float2 = .zero) -> [PingIntent] {
            var out: [PingIntent] = []
            for _ in 0..<Swift.max(1, Int(seconds / dt)) { if let i = input.step(down: true, look: look, dt: dt) { out.append(i) } }
            return out
        }
        func release(_ seconds: Float) -> [PingIntent] {
            var out: [PingIntent] = []
            for _ in 0..<Swift.max(1, Int(seconds / dt)) { if let i = input.step(down: false, look: .zero, dt: dt) { out.append(i) } }
            return out
        }
        var got = hold(0.08) + release(0.6)
        check("a tap is a quick ping", got == [.quick], "\(got)")
        got = hold(0.08) + release(0.12) + hold(0.08) + release(0.6)
        check("two taps close together: a ping, then danger", got == [.quick, .danger], "\(got)")
        got = hold(0.6)
        check("held, the wheel opens", input.wheelOpen && got.isEmpty)
        got = hold(0.2, look: float2(12, 0))
        got += release(0.1)
        check("moved right and let go: the wheel's choice to the right", got == [.wheel(PingKind.wheel[2])], "\(got)")
        _ = release(0.6)
        got = hold(0.6) + release(0.1)
        check("let go in the middle: nothing", got.isEmpty && !input.wheelOpen, "\(got)")
        check("the wheel has seven choices, from Going here to Need healing", PingKind.wheel.count == 7 && PingKind.wheel.first == .going && PingKind.wheel.last == .needHealing)
    }

    // MARK: online

    static func wait(_ seconds: Double, _ body: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if body() { return true }
            Thread.sleep(forTimeInterval: 0.002)
        }
        return false
    }

    /// A team match: the host and one client attacking, another client defending.
    static func online(_ report: (String, Bool, String) -> Void) {
        func check(_ name: String, _ ok: Bool, _ detail: String = "") { report(name, ok, detail) }
        let hostGame = Game(map: GameMap()), gameA = Game(map: GameMap()), gameB = Game(map: GameMap())
        hostGame.playerAutopilot = true
        let host = NetHost(game: hostGame, hostName: "Host", hostCharacter: "rook")
        host.start(port: 0, advertise: false)
        check("online: the host opens a port of its own", wait(3) { host.server.boundPort != 0 } && host.server.boundPort != NetConfig.defaultPort, "\(host.server.boundPort)")
        func join(_ name: String, _ character: String, _ g: Game) -> NetGameClient {
            let socket = NetClient(host: "127.0.0.1", port: host.server.boundPort)!
            socket.simulatedDelay = 0.02
            socket.simulatedLoss = 0.05
            let c = NetGameClient(client: socket, game: g, name: name, characterId: character)
            c.onMapChange = { print("unexpected map change to \($0)") }
            c.start()
            return c
        }
        host.server.simulatedDelay = 0.02
        host.server.simulatedLoss = 0.05
        let a = join("Ally", "kade", gameA), b = join("Foe", "osei", gameB)
        let dt: Float = 1 / 60
        var cmdA: UserCmd?, cmdB: UserCmd?
        func step() {
            host.pump()
            if host.started { hostGame.update(dt: dt, playerCmd: nil) }
            host.flush(dt: dt)
            let ca = cmdA ?? gameA.player.map { UserCmd(yaw: $0.yaw, pitch: $0.pitch) }
            let cb = cmdB ?? gameB.player.map { UserCmd(yaw: $0.yaw, pitch: $0.pitch) }
            cmdA = nil
            cmdB = nil
            a.tick(dt: dt, cmd: a.state == .playing ? ca : nil)
            b.tick(dt: dt, cmd: b.state == .playing ? cb : nil)
        }
        check("online: both reach the lobby", wait(6) {
            step()
            return a.state == .lobby && b.state == .lobby && host.playerCount == 3
        }, "")
        host.beginMatch()
        check("online: both enter the match", wait(8) {
            step()
            return a.state == .playing && b.state == .playing
        }, "")
        guard let youA = gameA.player, let youB = gameB.player else {
            check("online: players", false, "")
            return
        }
        let hostA = hostGame.soldiers[youA.id], hostB = hostGame.soldiers[youB.id]
        check("online: one on each side", hostA.team == hostGame.player.team && hostB.team != hostA.team, "\(hostA.team.name) / \(hostB.team.name)")
        // Nobody fights: the host's bots stand still.
        for s in hostGame.soldiers where !s.remoteControlled { s.brain = nil }
        hostGame.playerAutopilot = false
        _ = wait(1.5) {
            step()
            return hostGame.phase == .live
        }

        // The ally pings a place.
        let at = youA.pos + viewForward(yaw: youA.yaw, pitch: 0) * 8
        var c = UserCmd(yaw: youA.yaw, pitch: youA.pitch)
        c.ping = PingRequest(kind: .going, pos: at)
        cmdA = c
        var hostHas = false, allyHas = false
        // (The callout is looked for all along: bots on the same side call out what they see, and the list keeps six.)
        var calledOut = false
        _ = wait(3) {
            step()
            hostHas = hostGame.comms.pings.contains { $0.owner == youA.id && $0.kind == .going }
            allyHas = gameA.comms.pings.contains { $0.owner == youA.id && $0.kind == .going }
            calledOut = calledOut || gameA.comms.callouts.contains { $0.owner == youA.id && $0.text == "Going here" }
            return hostHas && allyHas
        }
        check("online: a client's ping reaches the host", hostHas)
        check("online: and comes back to the pinger and their team", allyHas && hostGame.pings(seenBy: hostGame.player).contains { $0.owner == youA.id })
        _ = wait(1) {
            step()
            calledOut = calledOut || gameA.comms.callouts.contains { $0.owner == youA.id && $0.text == "Going here" }
            return false
        }
        check("online: the other team never hears of it", !gameB.comms.pings.contains { $0.owner == youA.id } && !gameB.comms.callouts.contains { $0.owner == youA.id },
              "\(gameB.comms.pings.count) pings on their side")
        check("online: the callout reaches the pinger's team", calledOut)
        let numbered = gameA.comms.pings.first { $0.owner == youA.id }
        // Taken down again.
        if let p = numbered {
            var cancel = UserCmd(yaw: youA.yaw, pitch: youA.pitch)
            cancel.ping = PingRequest(kind: .cancel, pos: p.pos, target: Int32(p.id))
            cmdA = cancel
            let down = wait(3) {
                step()
                return !hostGame.comms.pings.contains { $0.id == p.id } && !gameA.comms.pings.contains { $0.id == p.id }
            }
            check("online: pinging your own marker again takes it down for everyone", down)
        }

        // The foe marks the ally: only the foe's side has it, and it goes in about 6 s.
        var e = UserCmd(yaw: youB.yaw, pitch: youB.pitch)
        e.ping = PingRequest(kind: .enemy, pos: hostA.chest, target: Int32(hostA.id))
        cmdB = e
        var foeHas = false
        _ = wait(3) {
            step()
            foeHas = gameB.comms.pings.contains { $0.owner == youB.id && $0.kind == .enemy }
            return foeHas
        }
        check("online: an enemy mark reaches the marker's side", foeHas)
        check("online: and not the one marked", !gameA.comms.pings.contains { $0.kind == .enemy })
        var frames = 0
        let gone = wait(10) {
            step()
            frames += 1
            return !gameB.comms.pings.contains { $0.owner == youB.id && $0.kind == .enemy }
        }
        let seconds = Float(frames) * dt
        check("online: it goes after about 6 s, on the client too", gone && seconds > 4.5 && seconds < 7, String(format: "%.1f s", seconds))

        host.endMatch(result: "done")
        a.stop()
        b.stop()
        host.stop()
    }

    /// A royale on the test map: the host and a friend in one squad, someone else in another.
    static func onlineRoyale(_ report: (String, Bool, String) -> Void) {
        func check(_ name: String, _ ok: Bool, _ detail: String = "") { report(name, ok, detail) }
        let hostGame = Game(map: testRoyaleMap()), gameA = Game(map: testRoyaleMap()), gameB = Game(map: testRoyaleMap())
        hostGame.settings.royaleSquadSize = 3
        hostGame.settings.royaleBots = 6
        hostGame.playerAutopilot = true
        let host = NetHost(game: hostGame, hostName: "Host", hostCharacter: "rook")
        host.hostSquad = 1
        host.start(port: 0, advertise: false)
        guard wait(3, { host.server.boundPort != 0 }) else {
            check("royale online: a port", false, "")
            return
        }
        func join(_ name: String, _ character: String, _ g: Game, squad: UInt8) -> NetGameClient {
            let socket = NetClient(host: "127.0.0.1", port: host.server.boundPort)!
            let c = NetGameClient(client: socket, game: g, name: name, characterId: character)
            c.squad = squad
            c.onMapChange = { print("unexpected map change to \($0)") }
            c.start()
            return c
        }
        let a = join("Pal", "hale", gameA, squad: 1), b = join("Other", "kade", gameB, squad: 2)
        let dt: Float = 1 / 60
        var cmdA: UserCmd?
        func step() {
            host.pump()
            if host.started { hostGame.update(dt: dt, playerCmd: nil) }
            host.flush(dt: dt)
            let ca = cmdA ?? gameA.player.map { UserCmd(yaw: $0.yaw, pitch: $0.pitch) }
            cmdA = nil
            a.tick(dt: dt, cmd: a.state == .playing ? ca : nil)
            b.tick(dt: dt, cmd: b.state == .playing ? gameB.player.map { UserCmd(yaw: $0.yaw, pitch: $0.pitch) } : nil)
        }
        _ = wait(6) {
            step()
            return a.state == .lobby && b.state == .lobby && host.playerCount == 3
        }
        host.beginMatch()
        let playing = wait(10) {
            step()
            return a.state == .playing && b.state == .playing
        }
        guard playing, let youA = gameA.player, let youB = gameB.player else {
            check("royale online: both in the match", false, "\(a.state) \(b.state)")
            return
        }
        let squadOK = youA.squad == hostGame.player.squad && youB.squad != youA.squad
        check("royale online: the friend in the host's squad, the other in another", squadOK, "host \(hostGame.player.squad), \(youA.squad), \(youB.squad)")
        // From the dropship: where to land.
        let ground = float3(youA.pos.x + 20, hostGame.world.groundHeight(at: float3(youA.pos.x + 20, 200, youA.pos.z)), youA.pos.z)
        var c = UserCmd(yaw: youA.yaw, pitch: youA.pitch)
        c.ping = PingRequest(kind: .going, pos: ground)
        cmdA = c
        var hostHas = false, palHas = false
        _ = wait(3) {
            step()
            hostHas = hostGame.comms.pings.contains { $0.owner == youA.id }
            palHas = gameA.comms.pings.contains { $0.owner == youA.id }
            return hostHas && palHas
        }
        check("royale online: a ping from the dropship reaches the squad", hostHas && palHas && hostGame.pings(seenBy: hostGame.player).contains { $0.owner == youA.id },
              "aboard \(youA.kit.aboard)")
        _ = wait(1) {
            step()
            return false
        }
        check("royale online: another squad never hears of it", !gameB.comms.pings.contains { $0.owner == youA.id } && !gameB.comms.callouts.contains { $0.owner == youA.id })
        host.endMatch(result: "done")
        a.stop()
        b.stop()
        host.stop()
    }
}
