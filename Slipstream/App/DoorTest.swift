import Foundation
import simd

/// `--door-test`: the city's doors at work (`GameDoors.swift`), headless on Austin. They hang shut and hide what is behind
/// them; each opens before whoever walks up to it, away from them, on both sides, and shuts behind them; nobody is ever
/// slowed or turned by one, person, bot or zombie; a rifle's round goes through timber the weaker for it and through
/// nothing of steel; hits, blasts and mechs break one for the rest of the match; a new match hangs them all again; and a
/// host, a guest and someone joining part way have the same doors open, shut and broken.
enum DoorTest {
    static func run() -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { failures += 1 }
        }
        let dt: Float = 1 / 60
        let map = GameMap(id: .austin)
        let game = Game(map: map)
        simRandom.state = 5
        game.setupRoyale(player: CharacterRoster.fallback, players: 40, seed: 17)
        guard let r = game.royale, let me = game.player, let f = map.world.doors else {
            check("Austin has a battle royale and doors", false)
            return false
        }
        let world = map.world
        let waitStart = Date()
        while world.shots == nil && Date().timeIntervalSince(waitStart) < 90 { Thread.sleep(forTimeInterval: 0.05) }
        check("the shot scene is ready", world.shots != nil)
        check("a map without a city has no doors", GameMap(id: .timberfall).world.doors == nil)

        // MARK: the doors there are, and their measurements

        var styles = Set<DoorStyle>()
        for d in f.doors { styles.insert(d.style) }
        check("the city has hundreds of doors, of every kind", f.doors.count > 300 && f.doors.count < 65_000 && styles.count == DoorStyle.allCases.count, "\(f.doors.count) doors, \(styles.count) kinds")
        check("what stops a ray is what the models are", sameAsModels())

        let foe = game.soldiers.filter { game.isEnemy($0, me) && !$0.npc }
        for s in game.soldiers {
            s.brain = nil
            s.kit.aboard = false
            s.pos = float3(4000 + Float(s.id) * 3, 0, 4000)
            s.vel = .zero
        }
        var events: [NetEvent] = []
        game.onNetEvent = { events.append($0) }
        func put(_ s: Soldier, _ p: float3, yaw: Float) {
            s.pos = float3(p.x, p.y + 0.02, p.z)
            s.vel = .zero
            s.onGround = true
            s.yaw = yaw
            s.pitch = 0
        }
        func away() {
            for s in game.soldiers { put(s, float3(4000 + Float(s.id) * 3, 0, 4000), yaw: 0) }
            for m in game.mechs { m.pos = float3(-4000, 0, 4000) }
        }
        func facing(_ d: float3) -> Float { atan2(-d.x, -d.z) }
        func tick(_ cmd: UserCmd? = nil) {
            r.time = Swift.min(r.time, 60)
            game.update(dt: dt, playerCmd: cmd ?? UserCmd(yaw: me.yaw, pitch: me.pitch))
        }
        let walkable = f.doors.indices.filter { clear(f.doors[$0], world) }
        func some(_ want: (CityDoor) -> Bool) -> Int32? { walkable.first { want(f.doors[$0]) }.map(Int32.init) }
        check("most of them have a way straight through", walkable.count > f.doors.count / 3, "\(walkable.count)")

        // MARK: shut, a door hides what is behind it

        game.resetDoors()
        var through = 0, tried = 0, openBlocked = 0
        for k in walkable {
            let d = f.doors[k]
            for x: Float in [-0.4, 0.4] {
                // (A lobby's glass comes down to a hand's breadth or two off the floor.)
                let a = d.origin + d.right * x + d.out * 1.6 + float3(0, d.style == .lobbyGlass ? 0.2 : 0.45, 0), b = a - d.out * 3.2
                tried += 1
                if world.lineOfSight(a, b) { through += 1 }
                f.show(Int32(k), DoorPose(angles: simd_abs(d.angles)))
                if !world.lineOfSight(a, b) { openBlocked += 1 }
                f.show(Int32(k), nil)
            }
        }
        check("shut, none of them can be seen through below its panes", through == 0, "\(tried) looks, \(through) through")
        check("open, nothing of them is in the way", openBlocked * 50 < tried, "\(openBlocked) of \(tried) looks blocked")
        if let k = some({ $0.style == .lobbyGlass }) {
            let d = f.doors[Int(k)]
            let a = d.origin + d.right * 0.36 + d.out * 1.6 + float3(0, 1.2, 0)
            check("a glass door is seen through", world.lineOfSight(a, a - d.out * 3.2))
        }

        // MARK: walking through, from both sides, at every pace, person, bot and zombie alike

        struct Walk { var path: [float3] = []; var openAt: Float = 0; var way: Float = 0; var seen = false }
        func walk(_ s: Soldier, _ k: Int32, side: Float, sprint: Bool, aside: Float = 0, time: Float = 1.6, doors on: Bool) -> Walk {
            away()
            game.resetDoors()
            world.doors = on ? f : nil
            let d = f.doors[Int(k)]
            let way = -d.out * side
            put(s, d.origin + d.out * side * 3 + d.right * aside, yaw: facing(way))
            var w = Walk()
            var cmd = UserCmd(yaw: s.yaw, pitch: 0)
            cmd.forward = 1
            cmd.sprint = sprint
            game.directedCommand = { $0 === s ? cmd : nil }
            simRandom.state = 99
            for _ in 0..<Int((sprint ? time * 0.7 : time) / dt) {
                tick(s === me ? cmd : nil)
                w.path.append(s.pos)
                let z = simd_dot(s.pos - d.origin, d.out) - d.style.leaves.hz
                if !w.seen, let p = f.poses[k], z * side < 0.42 {
                    w.openAt = Swift.min(abs(p.angles.x), abs(p.angles.y))
                    w.way = p.angles.x
                    w.seen = true
                }
            }
            game.directedCommand = nil
            world.doors = f
            return w
        }
        var same = 0, opened = 0, awayFrom = 0, crossed = 0, runs = 0, narrow: Float = 9
        for style in DoorStyle.allCases {
            let of = walkable.filter { f.doors[$0].style == style }
            for n in [0, of.count / 2] where n < of.count {
                let k = Int32(of[n])
                for side: Float in [1, -1] {
                    for sprint in [false, true] {
                        // (Each after the same walk, so both set out in the same step of the same stride.)
                        _ = walk(me, k, side: side, sprint: sprint, aside: n == 0 ? 0 : 0.3, doors: false)
                        let w = walk(me, k, side: side, sprint: sprint, aside: n == 0 ? 0 : 0.3, doors: true)
                        _ = walk(me, k, side: side, sprint: sprint, aside: n == 0 ? 0 : 0.3, doors: false)
                        let bare = walk(me, k, side: side, sprint: sprint, aside: n == 0 ? 0 : 0.3, doors: false)
                        let off = zip(w.path, bare.path).map { length($0 - $1) }.max() ?? 0
                        if off == 0 { same += 1 } else { print("     door \(k) \(style) side \(side) sprint \(sprint): \(off) m off") }
                        runs += 1
                        let end = simd_dot(w.path.last! - f.doors[Int(k)].origin, f.doors[Int(k)].out) * side
                        if end < -0.6 { crossed += 1 }
                        if w.seen && w.openAt > 0.9 { opened += 1 }
                        if w.seen { narrow = Swift.min(narrow, w.openAt) }
                        if w.way * side > 0 { awayFrom += 1 }
                    }
                }
            }
        }
        check("nobody walking or running through a door is slowed, turned or caught by it", same == runs && runs > 30, "\(same) of \(runs) the same to the millimetre as with no doors")
        check("they get through", crossed == runs, "\(crossed) of \(runs)")
        check("it stands open by the time they are in it", opened == runs, String(format: "%d of %d, the least %.0f degrees", opened, runs, narrow * 180 / .pi))
        check("and swings away from them, whichever side they come from", awayFrom == runs, "\(awayFrom) of \(runs)")
        if let k = some({ $0.style == .innerPanel }), let bot = game.soldiers.first(where: { $0 !== me && !$0.npc }) {
            _ = walk(bot, k, side: 1, sprint: false, time: 3.5, doors: false)
            let w = walk(bot, k, side: 1, sprint: false, time: 3.5, doors: true)
            _ = walk(bot, k, side: 1, sprint: false, time: 3.5, doors: false)
            let bare = walk(bot, k, side: 1, sprint: false, time: 3.5, doors: false)
            check("a bot goes through as a person does", w.seen && w.openAt > 0.9 && w.path == bare.path && simd_dot(w.path.last! - f.doors[Int(k)].origin, f.doors[Int(k)].out) < -0.6)
        }

        // MARK: open and shut

        guard let front = some({ $0.style == .shopTimber || $0.style == .barTimber }) ?? some({ !$0.style.metal }), let steel = some({ $0.style == .steelService }) else {
            check("there is a shop's door and a steel one to try", false)
            return false
        }
        let d = f.doors[Int(front)]
        away()
        game.resetDoors()
        put(me, d.origin + d.out * 2.4, yaw: facing(-d.out))
        for _ in 0..<60 { tick() }
        check("it stays shut with somebody standing two metres off", f.poses[front] == nil)
        events.removeAll()
        put(me, d.origin - d.out * 0.15, yaw: facing(-d.out))
        for _ in 0..<Int(6 / dt) { tick() }
        check("it stands open as long as somebody is in it", (f.poses[front].map { abs($0.angles.x) } ?? 0) > 1.3)
        away()
        var shutAfter: Float = 0
        while f.poses[front] != nil && shutAfter < 10 {
            tick()
            shutAfter += dt
        }
        check("and shuts a moment after they have gone", shutAfter > 1 && shutAfter < 4, String(format: "%.1f s", shutAfter))
        let told = events.compactMap { e -> UInt8? in if case let .door(k, s) = e, k == UInt16(front) { return s } else { return nil } }
        check("the host tells the others once as it opens and once as it shuts", told.count == 2 && told[0] != 0 && told[1] == 0, "\(told)")

        // MARK: sight and bullets

        guard let victim = foe.first else {
            check("there is somebody to shoot at", false)
            return false
        }
        func stage(_ k: Int32) -> (from: float3, dir: float3) {
            away()
            game.resetDoors()
            let d = f.doors[Int(k)]
            put(me, d.origin + d.out * 2.6 + d.right * 0.3, yaw: facing(-d.out))
            put(victim, d.origin - d.out * 2.6 + d.right * 0.3, yaw: facing(d.out))
            victim.alive = true
            victim.health = 100
            victim.kit.shield = 0
            victim.kit.downed = false
            // Low, below the panes: at the belt.
            return (d.origin + d.out * 2.0 + d.right * 0.3 + float3(0, 0.78, 0), -d.out)
        }
        func shoot(_ k: Int32, _ gun: WeaponKind, open: Bool = false) -> Float {
            let (from, dir) = stage(k)
            if open { f.show(k, DoorPose(angles: simd_abs(f.doors[Int(k)].angles))) }
            game.spawnBullet(me, WeaponDef.def(gun), origin: from, dir: dir, muzzle: from, visual: false)
            for _ in 0..<6 { game.updateBullets(dt: dt) }
            let hurt = 100 - victim.health
            f.show(k, nil)
            return hurt
        }
        _ = stage(front)
        check("two people either side of a shut door can't see each other", !world.canSee(me.pos + float3(0, 0.8, 0), victim.pos + float3(0, 0.8, 0)))
        game.openDoor(front, way: 1, guess: false)
        for _ in 0..<20 { game.updateDoors(dt: dt) }
        check("open, they can", world.canSee(me.pos + float3(0, 0.8, 0), victim.pos + float3(0, 0.8, 0)))
        let bare = shoot(front, .rifle, open: true), timber = shoot(front, .rifle)
        check("a rifle's round goes through a timber door, the weaker for it", bare > 5 && timber > bare * 0.5 && timber < bare * 0.75, String(format: "%.1f through it, %.1f with it open", timber, bare))
        check("a pistol's doesn't", shoot(front, .pistol, open: true) > 0 && shoot(front, .pistol) == 0)
        check("and neither goes through steel", shoot(steel, .rifle, open: true) > 0 && shoot(steel, .rifle) == 0 && shoot(steel, .marksman) == 0)

        // MARK: broken

        func shots(_ k: Int32, _ gun: WeaponKind) -> Int {
            let (from, dir) = stage(k)
            victim.pos = float3(4000, 0, 4000)
            for n in 1...80 {
                game.spawnBullet(me, WeaponDef.def(gun), origin: from, dir: dir, muzzle: from, visual: false)
                for _ in 0..<3 { game.updateBullets(dt: dt) }
                if (game.doors.swings[k]?.gone ?? 0) & 3 != 0 { return n }
            }
            return 99
        }
        events.removeAll()
        let timberShots = shots(front, .rifle)
        let gone = game.doors.swings[front]?.gone ?? 0
        check("a few rounds bring one leaf of a timber door down", timberShots >= 3 && timberShots <= 12 && (gone == 1 || gone == 2), "\(timberShots) rounds")
        check("and the others are told", events.contains { if case let .doorBroken(k, g) = $0 { return k == UInt16(front) && g == gone } else { return false } })
        away()
        for _ in 0..<Int(6 / dt) { tick() }
        let q = d.origin + d.right * 0.3 + float3(0, 0.78, 0)
        check("where it hung there is nothing in the way, and it stays down", world.lineOfSight(q + d.out * 2, q - d.out * 2) && f.poses[front]?.gone == gone && (f.poses[front]?.fall.max() ?? 0) == 1)
        let steelShots = shots(steel, .rifle)
        check("a steel one takes a good many more", steelShots > timberShots * 2 && steelShots < 40, "\(steelShots) rounds")
        away()
        game.resetDoors()
        game.blastStructure(at: d.origin + d.out * 1.0 + float3(0, 0.4, 0), kind: WallHole.frag, by: me)
        check("a frag by a door smashes it", (game.doors.swings[front]?.gone ?? 0) & 3 == 3)
        game.resetDoors()
        game.blastStructure(at: d.origin + d.out * 8 + float3(0, 0.4, 0), kind: WallHole.frag, by: me)
        check("one across the road doesn't", game.doors.swings[front] == nil)
        if let k = some({ $0.style == .yard }) ?? some({ $0.style == .lobbyGlass }) {
            let y = f.doors[Int(k)]
            let pos = y.origin + y.out * 1.2
            let mech = Mech(id: 901, owner: me.id, squad: me.squad, at: pos, yaw: 0, kind: .standard)
            mech.dropT = 0
            game.mechs.append(mech)
            game.updateDoors(dt: dt)
            check("a mech up against one smashes it", (game.doors.swings[k]?.gone ?? 0) & 3 == 3)
            game.mechs.removeAll()
        }

        // MARK: another Mac, and someone joining part way

        game.resetDoors()
        events.removeAll()
        let three = Array(walkable.prefix(3)).map(Int32.init)
        game.breakDoor(three[0], leaves: 1, smashed: false)
        game.breakDoor(three[1], leaves: 3, smashed: true)
        game.openDoor(three[2], way: -1, guess: false)
        for _ in 0..<30 { game.updateDoors(dt: dt) }
        let records = game.doorRecords, was = f.poses
        let parts = LootSyncPacket.parts(matchId: 3, seq: 9, items: [], doors: records)
        let back = parts.compactMap { p -> LootSyncPacket? in
            var r = ByteReader(p.encode())
            return r.header() == .lootSync ? LootSyncPacket(&r) : nil
        }
        check("the doors go to someone joining part way", back.flatMap(\.doors) == records && records.count == 3)
        for e: NetEvent in [.door(door: 513, state: 2), .doorBroken(door: 40_001, gone: 7)] {
            var w = ByteWriter(kind: .snapshot)
            e.encode(&w)
            var r = ByteReader(w.data)
            _ = (r.u32(), r.u8(), r.u8())
            check("a door's event crosses the network whole", NetEvent(&r) == e && r.remaining == 0)
        }
        game.resetDoors()
        game.role = .client
        game.applyDoorRecords(back.flatMap(\.doors))
        for _ in 0..<30 { game.updateDoors(dt: dt) }
        check("who finds them as they are", Set(f.poses.keys) == Set(was.keys) && f.poses.allSatisfy { was[$0.key]?.gone == $0.value.gone })
        game.role = .offline
        game.resetDestruction()
        check("a new match hangs them all again, shut", f.poses.isEmpty && game.doors.swings.isEmpty && game.doors.hurt.isEmpty)

        // MARK: what it costs

        away()
        for (n, s) in game.soldiers.enumerated() {
            let e = f.doors[walkable[(n * 37) % walkable.count]]
            put(s, e.origin + e.out * 0.2, yaw: 0)
        }
        for _ in 0..<30 { game.updateDoors(dt: dt) }
        var t0 = Date()
        for _ in 0..<2000 { game.updateDoors(dt: dt) }
        let step = Date().timeIntervalSince(t0) / 2000 * 1e6
        var dice = SplitMix(4), hits = 0
        let rays = (0..<4000).map { _ -> (float3, float3) in
            let a = f.doors[dice.int(f.doors.count)].origin + float3(dice.range(-20, 20), 1.5, dice.range(-20, 20))
            return (a, normalize(float3(dice.range(-1, 1), dice.range(-0.05, 0.05), dice.range(-1, 1))))
        }
        t0 = Date()
        for (o, v) in rays where f.cast(origin: o, dir: v, maxT: 200, world: world) != nil { hits += 1 }
        let ray = Date().timeIntervalSince(t0) / Double(rays.count) * 1e6
        check("forty people in forty doorways cost next to nothing a step", step < 120, String(format: "%.1f us a step", step))
        check("and a ray through the city little more than before", ray < 6, String(format: "%.2f us a ray, %d of %d met a door", ray, hits, rays.count))

        online(check: check)
        print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
        return failures == 0
    }

    /// Whether somebody could walk straight through this doorway, three metres out to three in, on the level.
    private static func clear(_ d: CityDoor, _ world: World) -> Bool {
        for x: Float in [-0.35, 0, 0.35] {
            for y: Float in [0.5, 1.0, 1.6] {
                let a = d.origin + d.right * x + d.out * 3 + float3(0, y, 0)
                if !world.collisionClear(a, a - d.out * 6) { return false }
            }
        }
        for z: Float in [-3, -1.5, 1.5, 3] {
            let g = world.groundHeight(at: d.origin + d.out * z + float3(0, 0.6, 0), radius: 0.3)
            if abs(g - d.origin.y) > 0.25 { return false }
        }
        return true
    }

    /// The table rays go by against the models' own measurements.
    private static func sameAsModels() -> Bool {
        guard let text = try? Data(contentsOf: AssetPath.root.appendingPathComponent("models/doors/doors.json")),
              let json = (try? JSONSerialization.jsonObject(with: text)) as? [String: Any], let list = json["styles"] as? [[String: Any]],
              list.count == DoorStyle.allCases.count else { return false }
        for (s, m) in zip(DoorStyle.allCases, list) {
            let l = s.leaves
            func num(_ k: String) -> Float { (m[k] as? NSNumber)?.floatValue ?? -99 }
            func holes(_ k: String) -> [SIMD4<Float>] { (m[k] as? [[Double]] ?? []).map { SIMD4(Float($0[0]), Float($0[1]), Float($0[2]), Float($0[3])) } }
            func near(_ a: Float, _ b: Float) -> Bool { abs(a - b) < 0.002 }
            func alike(_ a: [SIMD4<Float>], _ b: [SIMD4<Float>]) -> Bool { a.count == b.count && zip(a, b).allSatisfy { simd_reduce_max(simd_abs($0 - $1)) < 0.002 } }
            guard near(l.hx, num("hx")), near(l.hz, num("hz")), near(l.y0, num("y0")), near(l.y1, num("y1")), near(l.a, num("widthA")), near(l.b, num("widthB")),
                  alike(l.holesA, holes("glazedA")), alike(l.holesB, holes("glazedB")) else {
                print("     \(s) differs")
                return false
            }
        }
        return true
    }

    /// A host and a guest in one process on loopback (a port the system picks), on a link that loses packets.
    private static func online(check: (String, Bool, String) -> Void) {
        let hostGame = Game(map: GameMap(id: .austin)), guestGame = Game(map: GameMap(id: .austin))
        let host = NetHost(game: hostGame, hostName: "DoorHost", hostCharacter: "rook")
        host.start(port: 0, advertise: false)
        func wait(_ seconds: Double, _ body: () -> Bool) -> Bool {
            let end = Date().addingTimeInterval(seconds)
            while Date() < end {
                if body() { return true }
                Thread.sleep(forTimeInterval: 0.002)
            }
            return false
        }
        guard wait(3, { host.server.boundPort != 0 }), host.server.boundPort != 27777, let socket = NetClient(host: "127.0.0.1", port: host.server.boundPort) else {
            check("online: the host opens a port of its own", false, "")
            return
        }
        host.server.simulatedDelay = 0.03
        host.server.simulatedLoss = 0.05
        socket.simulatedDelay = 0.03
        socket.simulatedLoss = 0.05
        let guest = NetGameClient(client: socket, game: guestGame, name: "DoorGuest", characterId: "osei")
        guest.start()
        let dt: Float = 1 / 60
        var cmd: UserCmd?
        func step() {
            host.pump()
            if host.started { hostGame.update(dt: dt, playerCmd: nil) }
            host.flush(dt: dt)
            guest.tick(dt: dt, cmd: cmd)
        }
        guard wait(30, { step(); return guest.state == .lobby }) else {
            check("online: the guest reaches the lobby", false, "")
            return
        }
        host.beginMatch()
        guard wait(90, { step(); return guest.state == .playing }), let you = guestGame.player, let hf = hostGame.world.doors, let gf = guestGame.world.doors else {
            check("online: and the match, both with doors", false, "")
            return
        }
        check("online: both have the same doors", hf.doors.count == gf.doors.count && zip(hf.doors, gf.doors).allSatisfy { $0.origin == $1.origin && $0.style == $1.style }, "\(hf.doors.count)")
        let remote = hostGame.soldiers[you.id]
        for s in hostGame.soldiers { s.brain = nil }
        // A door with room before it.
        guard let k = hf.doors.indices.first(where: { i in
            hf.doors[i].style == .shopTimber && clear(hf.doors[i], hostGame.world)
        }) else {
            check("online: a door to walk through", false, "")
            return
        }
        let d = hf.doors[k], id = Int32(k)
        remote.kit.aboard = false
        remote.pos = d.origin + d.out * 3 + float3(0, 0.05, 0)
        remote.vel = .zero
        remote.yaw = atan2(d.out.x, d.out.z)
        cmd = UserCmd(yaw: remote.yaw, pitch: 0)
        _ = wait(6) {
            step()
            return !you.kit.aboard && length(you.pos - remote.pos) < 0.3 && you.onGround
        }
        check("online: the guest stands before it", !you.kit.aboard && length(you.pos - remote.pos) < 0.5, String(format: "%.2f m apart", length(you.pos - remote.pos)))
        var guestAt: Int?, hostAt: Int?, corrections: Float = 0, n = 0
        var hostWay: Float = 0, guestWay: Float = 0
        _ = wait(8) {
            var c = UserCmd(yaw: remote.yaw, pitch: 0)
            let z = simd_dot(you.pos - d.origin, d.out)
            c.forward = z > -2.6 ? 1 : 0
            cmd = c
            step()
            n += 1
            if guestAt == nil, let p = gf.poses[id] { (guestAt, guestWay) = (n, p.angles.x) }
            if hostAt == nil, let p = hf.poses[id] { (hostAt, hostWay) = (n, p.angles.x) }
            corrections = Swift.max(corrections, abs(simd_dot(you.pos - d.origin, d.right)))
            return z <= -2.6
        }
        check("online: the guest's door opens on its own screen at once, and on the host's a moment later", guestAt != nil && hostAt != nil && guestAt! <= hostAt!, "steps \(guestAt ?? -1) and \(hostAt ?? -1)")
        check("online: the same way on both", hostWay * guestWay > 0, "")
        check("online: and nothing of it pushes them off their line", corrections < 0.15, String(format: "%.2f m", corrections))
        cmd = UserCmd(yaw: remote.yaw, pitch: 0)
        var open = false
        _ = wait(1) {
            step()
            open = open || (hf.poses[id] != nil && gf.poses[id] != nil)
            return false
        }
        check("online: both have it standing open", open, "")
        check("online: and both shut it", wait(8) { step(); return hf.poses[id] == nil && gf.poses[id] == nil }, "")
        hostGame.breakDoor(id, leaves: 1, smashed: false)
        let other = Int32((k + 7) % hf.doors.count)
        hostGame.breakDoor(other, leaves: 3, smashed: true)
        check("online: what the host breaks is broken for the guest", wait(4) { step(); return gf.poses[id]?.gone == 1 && gf.poses[other]?.gone == 15 }, "\(gf.poses[id]?.gone ?? 0) and \(gf.poses[other]?.gone ?? 0)")
        guest.stop()
        host.stop()
    }
}
