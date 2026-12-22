import Foundation
import simd

/// `--glass-test`: the city's windows (`Glass.swift`), headless on Austin. Whole, nobody gets through one, however they
/// come at it; a shot goes on through and takes the glass out, and then they do; blasts, blades, grenades and mechs break
/// them too; bots shut in a house get out; a host, a guest and someone joining part way have the same ones broken; a new
/// match mends them. And PHASM climbs up, down and across the walls of houses, over their windows, and never into one.
/// With `--no-glass` the climbing alone, as it was before windows were wall to it.
enum GlassTest {
    static func run() -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { failures += 1 }
        }
        let dt: Float = 1 / 60
        let map = GameMap(id: .austin)
        let game = Game(map: map)
        let world = map.world
        simRandom.state = 5
        game.setupRoyale(player: CharacterRoster.fallback, players: 40, seed: 17)
        guard let r = game.royale, let me = game.player, let f = world.glass, let st = map.city?.structure else {
            check("Austin has windows", false)
            return false
        }
        let bare = CommandLine.arguments.contains("--no-glass")
        let waitStart = Date()
        while world.shots == nil && Date().timeIntervalSince(waitStart) < 90 { Thread.sleep(forTimeInterval: 0.05) }
        for s in game.soldiers where s.kit.aboard { game.leaveShip(s, r) }
        r.phase = .live
        var brains: [Int: BotBrain] = [:]
        for s in game.soldiers {
            brains[s.id] = s.brain
            s.brain = nil
            if s.npc { s.alive = false }
        }
        var events: [NetEvent] = []
        game.onNetEvent = { events.append($0) }
        func hold() { r.radius = 1e5; r.center = float2(me.pos.x, me.pos.z); r.shrinking = false; r.time = Swift.min(r.time, 60) }
        func put(_ s: Soldier, _ p: float3, yaw: Float = 0) {
            s.pos = p
            s.vel = .zero
            s.kit.aboard = false
            s.kit.downed = false
            s.motion = Motion()
            s.alive = true
            s.health = 100
            s.onGround = true
            s.yaw = yaw
            s.pitch = 0
        }
        func away() { for (i, s) in game.soldiers.enumerated() where !s.npc { put(s, float3(4000 + Float(i) * 3, 0, 4000)) } }
        func tick(_ cmd: UserCmd? = nil) {
            hold()
            game.update(dt: dt, playerCmd: cmd ?? UserCmd(yaw: me.yaw, pitch: me.pitch))
        }
        func facing(_ d: float3) -> Float { atan2(-d.x, -d.z) }
        away()
        if !bare && !CommandLine.arguments.contains("--phasm-only") {
        check("the city has thousands of windows", f.count > 1000, "\(f.count) windows, \(f.panes.count - f.count) doors")

        // MARK: a window to try: low, with clear ground outside and a floor inside

        func out(_ k: Int, _ p: float3) -> Float { simd_dot(p - f.panes[k].origin, f.panes[k].face.out) }
        let low = (0..<f.count).filter { k in
            let p = f.panes[k]
            guard p.width > 1.1, p.height > 1.3 else { return false }
            for z: Float in [0.7, 1.5, 2.5, -1.0, -1.6] {
                let q = p.origin + p.face.out * z
                let g = world.groundHeight(at: q + float3(0, 0.4, 0), radius: 0.3)
                guard p.origin.y - g > 0.25, p.origin.y - g < 1.15 else { return false }
                if world.overlaps(AABB(min: float3(q.x - 0.32, g + 0.1, q.z - 0.32), max: float3(q.x + 0.32, g + 1.9, q.z + 0.32))) { return false }
            }
            return true
        }
        let tries = stride(from: 0, to: low.count, by: Swift.max(1, low.count / 24)).map { low[$0] }
        check("there are windows people could climb in by", tries.count >= 12, "\(low.count)")
        /// Runs, slides or jumps at window `k` from `side` (1 outside) for two seconds and a half; how far out it ends.
        func charge(_ k: Int, side: Float, jump: Bool, crouch: Bool = false, tuck: Bool = false) -> Float {
            let p = f.panes[k]
            var at = p.origin + p.face.out * (side > 0 ? 2.4 : -1.5)
            // (By one side of a shop front: its middle post stays.)
            if p.width > 2.2 { at += p.face.right * (p.width * 0.25) }
            at.y = world.groundHeight(at: at + float3(0, 0.4, 0), radius: 0.3) + 0.02
            put(me, at, yaw: facing(-p.face.out * side))
            var least: Float = 99
            for n in 0..<150 {
                var c = UserCmd(yaw: me.yaw, pitch: 0)
                c.forward = 1
                c.sprint = true
                // (One press, held: a second in the air would kick off the wall.)
                c.jump = jump && n % 75 > 20
                c.crouch = crouch && n > 20 || tuck && n % 75 > 24
                tick(c)
                least = Swift.min(least, (out(k, me.pos) + (side > 0 ? 0 : CityBuilder.wall)) * side)
                if least < -0.4 { break }
            }
            return least
        }
        var stopped = 0, runs = 0, got = 0, standing = 0, after = 0
        for k in tries {
            for (side, jump, crouch) in [(Float(1), true, false), (1, false, true), (-1, true, false)] {
                game.resetGlass()
                runs += 1
                let d = charge(k, side: side, jump: jump, crouch: crouch)
                if d > 0.27 && f.whole(k) { stopped += 1 } else { print("     window \(k) side \(side) jump \(jump): \(d) out, whole \(f.whole(k))") }
            }
            game.resetGlass()
            game.breakGlass([Int32(k)], from: me.eye)
            after += 1
            // (Standing, or with the knees up in the air where the head would meet the frame.)
            var d = charge(k, side: 1, jump: true)
            if d < -0.3 { standing += 1 } else { d = charge(k, side: 1, jump: true, tuck: true) }
            if d < -0.3 { got += 1 } else { print("     window \(k) \(f.panes[k].width)x\(f.panes[k].height) broken: not got through, \(d), at \(simd_dot(me.pos - f.panes[k].origin, f.panes[k].face.right)) along, \(me.pos.y - f.panes[k].origin.y) up") }
        }
        check("whole, nobody runs, slides or jumps through one, from the street or the room", stopped == runs, "\(stopped) of \(runs)")
        check("broken, they climb in by it", got >= after * 9 / 10, "\(got) of \(after), \(standing) of them without crouching")
        // Falling at it from the sky, and flying at it fast.
        var flew = 0
        for k in tries {
            game.resetGlass()
            let p = f.panes[k]
            put(me, p.origin + p.face.out * 1.5 + float3(0, 0.3, 0))
            me.onGround = false
            me.vel = -p.face.out * 40
            for _ in 0..<20 { tick() }
            if out(k, me.pos) > 0.27 { flew += 1 }
        }
        check("nor thrown at one at 40 m/s", flew == tries.count, "\(flew) of \(tries.count)")

        // MARK: shots

        game.resetGlass()
        away()
        guard let k = tries.first(where: { k in
            let p = f.panes[k], a = p.middle + p.face.out * 2
            return world.shotCast(origin: a, dir: -p.face.out, maxT: 3.6) == nil
        }), let victim = game.soldiers.first(where: { game.isEnemy($0, me) && !$0.npc }) else {
            check("one can be seen through", false)
            return false
        }
        let p = f.panes[k]
        func shoot() -> Float {
            put(me, p.origin + p.face.out * 3)
            var b = p.middle - p.face.out * 1.4
            b.y = p.middle.y - 1.1
            put(victim, b)
            victim.kit.shield = 0
            victim.kit.downed = false
            let from = p.middle + p.face.out * 2
            game.spawnBullet(me, WeaponDef.def(.rifle), origin: from, dir: -p.face.out, muzzle: from, visual: false)
            for _ in 0..<6 { game.updateBullets(dt: dt) }
            return 100 - victim.health
        }
        events.removeAll()
        let first = shoot(), gone = !f.whole(k), second = shoot()
        check("a shot breaks it and goes on through with all its harm", first > 5 && gone && first == second, String(format: "%.0f, then %.0f with it gone", first, second))
        check("and the others are told, once", events.filter { if case let .glassBroken(ks, _) = $0 { return ks.contains(UInt32(k)) } else { return false } }.count == 1)
        away()
        func fresh(_ what: String, _ body: () -> Void) {
            game.resetGlass()
            let was = f.whole(k)
            body()
            check(what, was && !f.whole(k))
        }
        fresh("a frag going off by it breaks it") { game.blastStructure(at: p.middle + p.face.out * 2, kind: WallHole.frag, by: me) }
        game.resetGlass()
        game.blastStructure(at: p.middle + p.face.out * 25, kind: WallHole.frag, by: me)
        check("one across the road doesn't", f.whole(k))
        fresh("a grenade thrown through it breaks it") {
            game.glassStruck(from: p.middle + p.face.out * 0.4, dir: -p.face.out, len: 0.35)
        }
        fresh("a mech against it breaks it") {
            let m = Mech(id: 901, owner: me.id, squad: me.squad, at: p.origin + p.face.out * 1.6, yaw: 0, kind: .standard)
            m.dropT = 0
            m.vel = -p.face.out * 4
            game.mechs.append(m)
            game.updateGlass()
            game.mechs.removeAll()
        }

        // MARK: a bot at one, and bots shut in

        game.resetGlass()
        if let bot = game.soldiers.first(where: { $0 !== me && !$0.npc && brains[$0.id] != nil }) {
            var through = 0
            for k in tries.prefix(12) {
                game.resetGlass()
                let p = f.panes[k]
                var at = p.origin - p.face.out * 1.4
                at.y = world.groundHeight(at: at + float3(0, 0.4, 0), radius: 0.3) + 0.02
                put(bot, at, yaw: facing(p.face.out))
                bot.brain = brains[bot.id]
                var n = 0
                game.directedCommand = { s in
                    guard s === bot else { return nil }
                    var c = UserCmd(yaw: facing(p.face.out), pitch: 0)
                    c.forward = 1
                    // (Up onto the sill; not off it again once there.)
                    c.jump = n % 40 > 20 && !(bot.onGround && bot.pos.y > p.origin.y - 0.15)
                    return c
                }
                while n < 240 && out(k, bot.pos) < 0.5 {
                    tick()
                    n += 1
                    if CommandLine.arguments.contains("--why"), n % 12 == 0 {
                        print(String(format: "     %d: %.2f out, %.2f up, going %.1f out, on the ground %@, whole %@, crouch %.1f", n, out(k, bot.pos), bot.pos.y - p.origin.y,
                                     simd_dot(bot.vel, p.face.out), "\(bot.onGround)", "\(f.whole(k))", bot.crouch))
                    }
                }
                if out(k, bot.pos) >= 0.5 { through += 1 } else {
                    print(String(format: "     bot %d not through window %d: whole %@, %.1f m out, %.1f m up, alive %@, downed %@, mech %@", bot.id, k, "\(f.whole(k))",
                                 out(k, bot.pos), bot.pos.y - p.origin.y, "\(bot.alive)", "\(bot.kit.downed)", "\(bot.mechID != nil)"))
                    if CommandLine.arguments.contains("--why") {
                        let w = p.face.out * 0.35
                        for (name, h) in [("ducked", Body.crouchHeight), ("upright", Body.standHeight)] {
                            let b = AABB(min: bot.pos + float3(w.x - 0.28, 0.05, w.z - 0.28), max: bot.pos + float3(w.x + 0.28, h - 0.02, w.z + 0.28))
                            var l: [String] = []
                            world.eachSolid(x0: b.min.x, x1: b.max.x, z0: b.min.z, z1: b.max.z) { s in
                                if s.overlaps(b) {
                                    l.append(String(format: "[%.2f %.2f up, %.2f %.2f %.2f big]", s.min.y - p.origin.y, s.max.y - p.origin.y, s.max.x - s.min.x, s.max.y - s.min.y, s.max.z - s.min.z))
                                }
                            }
                            print(String(format: "       %@: window %.2f x %.2f, by the opening %@, fits %@: ", name, p.width, p.height, "\(f.opening(b) != nil)", "\(!world.overlaps(b))") + l.joined(separator: " "))
                        }
                    }
                }
            }
            game.directedCommand = nil
            bot.brain = nil
            check("a bot whose way is through a window breaks it and goes", through >= 9, "\(through) of 12")
        }
        // Dropped into rooms all over town, with their leader out in the street: all of them get out.
        for glassy in [false, true] {
            game.resetGlass()
            away()
            world.glass = glassy ? f : nil
            simRandom.state = 77
            let rooms = stride(from: 0, to: low.count, by: Swift.max(1, low.count / 30)).map { low[$0] }
            let bots = game.soldiers.filter { !$0.npc && $0 !== me && brains[$0.id] != nil }
            var set: [(Soldier, Int)] = []
            for (s, k) in zip(bots, rooms) {
                let p = f.panes[k]
                var at = p.origin - p.face.out * 1.6
                at.y = world.groundHeight(at: at + float3(0, 0.4, 0), radius: 0.3) + 0.02
                put(s, at)
                s.brain = brains[s.id]
                set.append((s, k))
            }
            var free = Set<Int>()
            var t: Float = 0
            while t < 75 && free.count < set.count {
                tick()
                t += dt
                for (s, _) in set where !free.contains(s.id) {
                    if !s.alive || world.raycast(origin: s.pos + float3(0, 1.9, 0), dir: float3(0, 1, 0), maxT: 60) == nil { free.insert(s.id) }
                }
            }
            let left = set.filter { !free.contains($0.0.id) }.map { "\($0.1)" }
            print(String(format: "     windows %@: %d of %d bots out of doors after %.0f s, %d windows broken, still in by windows %@", glassy ? "whole" : "empty", free.count, set.count, t,
                         f.smashed.count, left.joined(separator: " ")))
            if glassy { check("bots put down in rooms all over town get out", free.count >= set.count - 2, "\(free.count) of \(set.count)") }
            for (s, _) in set { s.brain = nil }
        }
        world.glass = f

        // MARK: someone joining part way, another Mac, a new match

        away()
        game.resetGlass()
        let some = (0..<600).map { Int32($0 * (f.count / 600)) }
        game.breakGlass(some, from: me.pos)
        let records = game.glassRecords
        let parts = LootSyncPacket.parts(matchId: 3, seq: 9, items: [], glass: records)
        let back = parts.compactMap { q -> LootSyncPacket? in
            var r = ByteReader(q.encode())
            return r.header() == .lootSync ? LootSyncPacket(&r) : nil
        }
        check("the broken windows go to someone joining part way", back.flatMap(\.glass) == records && records.count == 600, "\(records.count) in \(parts.count) packets")
        let e = NetEvent.glassBroken(panes: [3, 70_001], from: float3(1, 2, 3))
        var w = ByteWriter(kind: .snapshot)
        e.encode(&w)
        var rd = ByteReader(w.data)
        _ = (rd.u32(), rd.u8(), rd.u8())
        check("and a window breaking crosses the network whole", NetEvent(&rd) == e && rd.remaining == 0)
        game.resetGlass()
        game.role = .client
        game.applyGlassRecords(back.flatMap(\.glass))
        check("who finds them as they are", game.glassRecords == records)
        game.glassStruck(from: p.middle + p.face.out, dir: -p.face.out, len: 3)
        check("and breaks none on their own word", game.glassRecords == records)
        game.role = .offline
        game.resetDestruction()
        check("a new match mends them all", game.glassRecords.isEmpty && f.whole(k))
        // With its wall down, its glass is nothing in the way.
        if p.part != 0 {
            world.damage.change { $0.down.insert(PartID.id(p.part)) }
            game.updateGlass()
            check("glass goes with its wall", !f.whole(k))
            world.damage.change { $0.down.remove(PartID.id(p.part)) }
            game.updateGlass()
            check("and comes back with it", f.whole(k))
        }

        // MARK: what it costs

        var dice = SplitMix(4)
        let spots = (0..<20000).map { _ -> AABB in
            let q = f.panes[dice.int(f.count)].origin + float3(dice.range(-3, 3), 0, dice.range(-3, 3))
            return AABB(min: q + float3(-0.3, 0, -0.3), max: q + float3(0.3, 1.8, 0.3))
        }
        func cost(_ g: GlassField?) -> Double {
            world.glass = g
            var best = Double.greatestFiniteMagnitude
            var n = 0
            for _ in 0..<5 {
                let t0 = Date()
                for b in spots { world.eachSolid(x0: b.min.x, x1: b.max.x, z0: b.min.z, z1: b.max.z) { if $0.overlaps(b) { n += 1 } } }
                best = Swift.min(best, Date().timeIntervalSince(t0) / Double(spots.count) * 1e9)
            }
            return n >= 0 ? best : 0
        }
        let without = cost(nil), with = cost(f)
        check("asking what is in a body's way by a wall costs little more", with < without * 1.4, String(format: "%.0f ns, %.0f before", with, without))
        }

        // MARK: PHASM on the walls

        world.glass = f
        away()
        game.resetGlass()
        let m = Mech(id: 77, owner: me.id, squad: me.squad, at: .zero, yaw: 0, kind: .phasm)
        m.dropT = 0
        m.health = m.spec.maxHealth
        game.mechs = [m]
        me.mechID = m.id
        m.pilot = me.id
        m.embarkT = 1
        /// Whether its body is in a building: over a floor of one, with more of it overhead.
        func inside() -> Bool {
            let c = m.phasm.attached ? m.pos + m.phasm.normal * 1.0 : m.pos + float3(0, 2, 0)
            guard let b = st.building(at: c) else { return false }
            let bd = st.buildings[Int(b)]
            guard c.x > bd.x0 + 0.35, c.x < bd.x1 - 0.35, c.z > bd.z0 + 0.35, c.z < bd.z1 - 0.35 else { return false }
            return world.raycast(origin: c, dir: float3(0, 1, 0), maxT: 80) != nil && c.y < bd.roofTop - 0.6
        }
        var seenB = Set<Int32>()
        var sites: [(k: Int, stand: float3, kind: String)] = []
        for k in stride(from: 0, to: f.count, by: 7) {
            let p = f.panes[k]
            guard let b = st.building(at: p.middle, margin: 0.5), !seenB.contains(b) else { continue }
            let bd = st.buildings[Int(b)]
            guard p.origin.y - bd.base < 1.3, !bd.tower else { continue }
            let stand = p.origin + p.face.out * 7
            let g = game.mechGround(stand + float3(0, 1, 0))
            guard abs(g - (p.origin.y - 0.8)) < 1.5, !game.mechBlocked(float3(stand.x, g, stand.z), m.spec) else { continue }
            // Nothing between it and the wall (a fence, a porch, a car's too small to matter).
            let a = float3(stand.x, g + 1.2, stand.z)
            guard let h = game.phasmCast(a, -p.face.out, 9), abs(h.t - 7) < 0.6 else { continue }
            seenB.insert(b)
            sites.append((k, float3(stand.x, g, stand.z), bd.roofTop - bd.base < 9 ? "house" : "taller"))
        }
        // (As many low ones as tall.)
        let low2 = sites.filter { $0.kind == "house" }, high = sites.filter { $0.kind != "house" }
        func pick(_ l: [(k: Int, stand: float3, kind: String)], _ n: Int) -> [(k: Int, stand: float3, kind: String)] {
            l.isEmpty ? [] : stride(from: 0, to: l.count, by: Swift.max(1, l.count / n)).prefix(n).map { l[$0] }
        }
        let walls = pick(low2, 50) + pick(high, 25)
        // (The same walls with and without.)
        world.glass = bare ? nil : f
        let why = CommandLine.arguments.contains("--why")
        check("there are houses to climb", walls.count >= 40, "\(low2.count) low, \(high.count) taller")
        var tops = 0, ins = 0, stuck = 0, climbs = 0, held = 0, entered: [String] = [], jams: [String] = []
        for s in walls {
            let p = f.panes[s.k], n = p.face.out
            for aside: Float in [0, p.width * 0.5, -1.1, 2.3] {
                let from = s.stand + p.face.right * aside
                let g = game.mechGround(from + float3(0, 1, 0))
                guard abs(g - s.stand.y) < 0.6, !game.mechBlocked(float3(from.x, g, from.z), m.spec) else { continue }
                climbs += 1
                m.pos = float3(from.x, g, from.z)
                m.vel = .zero
                m.phasm = PhasmState()
                m.yaw = facing(-n)
                me.pos = m.pos
                me.alive = true
                let bd = st.buildings[Int(st.building(at: p.middle, margin: 0.5)!)]
                var bad = false, reached = false, on = false, still: Float = 0, last = m.pos, jam = false
                func go(_ seconds: Float, _ make: (inout UserCmd) -> Void, _ done: () -> Bool = { false }) {
                    var t: Float = 0
                    still = 0
                    while t < seconds {
                        var c = UserCmd(yaw: facing(-n), pitch: 0)
                        c.crouch = true
                        make(&c)
                        tick(c)
                        t += dt
                        if inside() { bad = true; if why { print("     in: \(s.k) at \(m.pos) n \(m.phasm.normal) base \(bd.base) roof \(bd.roofTop) top \(bd.bounds.max.y) x \(bd.x0)...\(bd.x1) z \(bd.z0)...\(bd.z1)") } }
                        if m.clinging { on = true }
                        still = length(m.pos - last) < 0.02 ? still + dt : 0
                        last = m.pos
                        if still > 1 { if why && !jam { print(String(format: "     jam: %d(%.1f) up %.2f of %.1f, out %.2f ", s.k, aside, m.pos.y - bd.base, bd.roofTop - bd.base, simd_dot(m.pos - p.origin, n)), m.phasm.normal) }; jam = true }
                        if done() || bad { return }
                    }
                }
                func onTop() -> Bool { m.phasm.attached && m.phasm.normal.y > 0.6 && m.pos.y > bd.roofTop - 1.5 }
                // Up, along to the right and the left, up to the roof, and down over the edge again.
                go(1.6, { $0.forward = 1 })
                go(1.0, { $0.strafe = 1 })
                go(1.6, { $0.strafe = -1 })
                let mid = jam
                go(10, { $0.forward = 1 }) { onTop() }
                reached = onTop()
                if reached && !bad {
                    go(0.3, { $0.forward = 1 })
                    let was = jam
                    go(5, { $0.yaw = facing(n); $0.pitch = -0.4; $0.forward = 1 }) { m.phasm.attached && m.pos.y < bd.base + 1.5 }
                    jam = was || (jam && m.pos.y > bd.base + 2)
                }
                if on { held += 1 }
                if reached { tops += 1 }
                if bad { ins += 1; entered.append(String(format: "%d(%.1f)", s.k, aside)) }
                if jam || mid { stuck += 1; jams.append(String(format: "%d(%.1f) at %.1f of %.1f m", s.k, aside, m.pos.y - bd.base, bd.roofTop - bd.base)) }
            }
        }
        check("PHASM never goes into a building through a window or a door", ins == 0, "\(ins) of \(climbs) climbs; at \(entered.prefix(12).joined(separator: " "))")
        check("it takes to the walls", held >= climbs * 97 / 100, "\(held) of \(climbs)")
print("     held up for a second somewhere, a corner, a pergola or a ridge: \(stuck) of \(climbs)\(why ? jams.joined(separator: ", ") : "")")
        // (Nine in ten on flat ground; on the hills some walls stand out of a slope it slides off or walks round.)
        check("and gets to the roof", tops >= climbs * 85 / 100, "\(tops) of \(climbs)")
        // Falling, kicked and blinking at a wall of windows with Crouch held.
        var cling = 0, badly = 0, tried = 0
        for s in walls {
            let p = f.panes[s.k], n = p.face.out
            for (n0, how) in ["fall", "blink", "kick"].enumerated() {
                tried += 1
                m.phasm = PhasmState()
                m.vel = .zero
                m.pos = p.origin + n * (how == "blink" ? 9 : 5) + float3(0, how == "blink" ? -p.origin.y + s.stand.y : 1.5, 0)
                m.yaw = facing(-n)
                me.pos = m.pos
                if how == "fall" { m.vel = -n * 14 + float3(0, 3, 0) }
                var bad = false, on = false
                for i in 0..<90 {
                    var c = UserCmd(yaw: facing(-n), pitch: how == "blink" ? 0.12 : 0)
                    c.crouch = true
                    c.jump = (how == "blink" && i == 1) || (how == "kick" && i == 40)
                    c.forward = how == "kick" ? 1 : 0
                    tick(c)
                    if m.clinging { on = true }
                    if inside() { bad = true; break }
                }
                _ = n0
                if on { cling += 1 }
                if bad { badly += 1; print("     \(how) at window \(s.k) went in: \(m.pos), roof \(st.buildings[Int(st.building(at: p.middle, margin: 0.5)!)].roofTop), on it \(m.phasm.attached) \(m.phasm.normal)") }
            }
        }
        check("falling, kicked off or blinking at one it never goes in either", badly == 0, "\(badly) of \(tried), on the wall \(cling)")
        world.glass = f
        print(failures == 0 ? "ALL GLASS CHECKS PASSED" : "\(failures) FAILED")
        return failures == 0
    }
}
