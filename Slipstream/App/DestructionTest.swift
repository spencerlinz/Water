import Foundation
import simd

/// `--destruction-test`: cars and walls on Big Austin, headless. A mech walking onto a car blows it up (it is left a
/// low wreck that collides and is shot as drawn) and hurts someone beside it; a mech landing on a car and a rocket
/// coming down on one do too. A rocket against a building's wall blows a hole in it that a soldier walks through and a
/// bullet passes, while one at the wall beside it stops; a frag makes a smaller one; floors, the ground and solid towers
/// are never holed. The ANVIL landing on a car crushes it; its plasma bolts set cars alight and, three to one spot, melt
/// a hole through a wall. The events and the catch-up for someone joining part way cross the network, and the catch-up
/// rebuilds the same world; a new match puts it all back.
enum DestructionTest {
    static func run() -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { failures += 1 }
        }
        let dt: Float = 1 / 60

        // The network first: it needs no map.
        let sample = WallHole(center: float3(12.5, 3.25, -40.75), face: 2, radius: 1.1, seed: 0xDEAD_BEEF, thickness: 0.3, yMin: 0.255,
                              yMax: WallHole.open, kind: 1, mat: 13, tint: 18)
        do {
            let events: [NetEvent] = [.carBlown(prop: 123_456, pos: float3(1, 2, 3)), .wallHole(sample)]
            var ok = true
            var tags: [UInt8] = []
            for e in events {
                var w = ByteWriter(kind: .snapshot)
                let head = w.count
                e.encode(&w)
                tags.append(w.data[w.data.startIndex + head])
                var r = ByteReader(w.data)
                _ = (r.u32(), r.u8(), r.u8())
                if NetEvent(&r) != e || r.remaining != 0 { ok = false }
            }
            check("a car blown up and a hole in a wall cross the network whole, as events 40 and 41", ok && tags == [40, 41], "\(tags)")
            var holes: [WallHole] = []
            for k in 0..<60 {
                var h = sample
                h.seed = UInt32(k * 7919 + 1)
                h.center.x += Float(k)
                holes.append(h)
            }
            let items = (0..<50).map { LootSyncPacket.Item(index: UInt32($0), type: 1, gun: 2, count: 3, taken: $0 % 2 == 0, pos: float3(Float($0), 0, 0)) }
            let parts = LootSyncPacket.parts(matchId: 9, seq: 77, items: items, wrecks: (0..<500).map { UInt32($0 * 3) }, holes: holes)
            var back: [LootSyncPacket] = []
            var biggest = 0
            for p in parts {
                let data = p.encode()
                biggest = Swift.max(biggest, data.count)
                var r = ByteReader(data)
                guard r.header() == .lootSync, let q = LootSyncPacket(&r) else { continue }
                back.append(q)
            }
            let whole = back.count == parts.count && back.flatMap(\.items) == items && back.flatMap(\.wrecks) == (0..<500).map { UInt32($0 * 3) }
                && back.flatMap(\.holes) == holes && back.allSatisfy { $0.parts == UInt8(parts.count) && $0.seq == 77 }
            check("what has been destroyed goes to someone joining part way with the loot, each part one datagram", whole && biggest <= NetConfig.maxPacket,
                  "\(parts.count) parts, largest \(biggest) bytes")
        }

        let t0 = Date()
        let map = GameMap(id: .austin)
        let game = Game(map: map)
        // Holes on their own: what they do to the parts of buildings is `--collapse-test`'s.
        game.buildingsStand = true
        simRandom.state = 21
        game.setupRoyale(player: CharacterRoster.fallback, players: 40, seed: 17)
        print(String(format: "Austin ready in %.1f s", Date().timeIntervalSince(t0)))
        guard let r = game.royale, let city = map.city else {
            check("Austin has a battle royale and a city", false)
            return false
        }
        // Bullets meet what is drawn once it is ready: wait for it.
        let waitStart = Date()
        while map.world.shots == nil && Date().timeIntervalSince(waitStart) < 90 { Thread.sleep(forTimeInterval: 0.05) }
        check("the shot scene is ready", map.world.shots != nil, String(format: "%.1f s", Date().timeIntervalSince(waitStart)))
        let world = map.world
        let pristine = solidsHash(world)
        let solidCount = world.solids.count

        var events: [NetEvent] = []
        game.onNetEvent = { events.append($0) }
        let fighters = game.soldiers.filter { !$0.npc }
        for s in fighters where s.kit.aboard { game.leaveShip(s, r) }
        r.phase = .live
        for s in game.soldiers where s.npc { s.alive = false }
        let me = game.player!
        me.brain = nil
        for s in fighters where s !== me { s.brain = nil; s.pos = float3(5000, 0, 5000) }
        func put(_ s: Soldier, _ p: float3) {
            s.pos = float3(p.x, world.groundHeight(at: p + float3(0, 1.5, 0), radius: 0.2), p.z)
            s.vel = .zero
            s.kit.aboard = false
            s.onGround = true
            s.motion = Motion()
            s.alive = true
            s.health = 100
            s.kit.downed = false
        }
        func step(_ seconds: Float, cmd: UserCmd? = nil) {
            for _ in 0..<Int((seconds / dt).rounded()) { game.update(dt: dt, playerCmd: cmd ?? UserCmd(yaw: me.yaw, pitch: me.pitch)) }
        }
        func blown(_ prop: Int32) -> Bool { world.damage.current.wrecks[prop] != nil }

        // MARK: a mech walking onto a car

        let cars = city.cars
        check("Austin's parked cars can be blown up", cars.cars.count > 200, "\(cars.cars.count) cars")
        // A low car in the open, room for a mech to walk up to it, nothing else in its way, and somewhere to stand beside it.
        var plan: (car: CarIndex.Car, from: float3, yaw: Float, bystander: float3)?
        for c in cars.cars where plan == nil {
            let size = c.bounds.max - c.bounds.min
            guard size.y > 1.1, size.y < 2.0, c.solids.count > 0 else { continue }
            let mid = c.bounds.center
            for d in [float3(1, 0, 0), float3(-1, 0, 0), float3(0, 0, 1), float3(0, 0, -1)] where plan == nil {
                let half = abs(d.x) > 0 ? size.x * 0.5 : size.z * 0.5
                let from = mid + d * (half + 11)
                let g0 = game.mechGround(float3(from.x, mid.y + 3, from.z))
                guard abs(g0 - c.bounds.min.y) < 0.6, !game.mechBlocked(float3(from.x, g0, from.z)) else { continue }
                var clear = true
                for k in 0...Int(half + 11) {
                    let q = mid + d * Float(k)
                    let g = world.groundHeight(at: float3(q.x, mid.y + 2, q.z))
                    if Float(k) > half + 1, abs(g - g0) > 0.6 || game.mechBlocked(float3(q.x, g0, q.z)) { clear = false; break }
                    cars.near(q, radius: 4.5) { o in if o.prop != c.prop { clear = false } }
                }
                guard clear else { continue }
                let side = float3(d.z, 0, -d.x)
                let sideHalf = abs(side.x) > 0 ? size.x * 0.5 : size.z * 0.5
                let by = mid + side * (sideHalf + 2.4)
                let gb = world.groundHeight(at: by + float3(0, 2, 0), radius: 0.3)
                let body = AABB(min: float3(by.x - 0.3, gb + 0.3, by.z - 0.3), max: float3(by.x + 0.3, gb + 1.75, by.z + 0.3))
                guard abs(gb - c.bounds.min.y) < 0.5, !world.overlaps(body), world.lineOfSight(mid + float3(0, 1, 0), float3(by.x, gb + 1.3, by.z)) else { continue }
                plan = (c, float3(from.x, g0, from.z), atan2(d.x, d.z), float3(by.x, gb, by.z))
            }
        }
        guard let walkPlan = plan else {
            check("a car a mech can walk up to", false)
            return false
        }
        let car = walkPlan.car
        let base = city.props[Int(car.prop)].position.y
        let top = car.bounds.max.y
        let mid = car.bounds.center
        // Collision and bullets over the roof before.
        let roofProbe = AABB(min: float3(mid.x - 0.25, base + 1.0, mid.z - 0.25), max: float3(mid.x + 0.25, top - 0.15, mid.z + 0.25))
        let collidedBefore = world.overlaps(roofProbe)
        let shotDownBefore = world.shotCast(origin: float3(mid.x, top + 3, mid.z), dir: float3(0, -1, 0), maxT: 8)
        let mech = Mech(id: 1, owner: me.id, squad: me.squad, at: walkPlan.from, yaw: walkPlan.yaw)
        mech.dropT = 0
        game.mechs.append(mech)
        put(me, walkPlan.from + float3(cos(walkPlan.yaw), 0, -sin(walkPlan.yaw)) * (Mech.radius + 1.2))
        game.boardMech(me, mech)
        step(Mech.embarkTime + 0.1, cmd: UserCmd(yaw: walkPlan.yaw, pitch: 0))
        let bystander = fighters.first { $0 !== me && $0.squad != me.squad }!
        put(bystander, walkPlan.bystander)
        bystander.kit = RoyaleKit()
        let bystanderBefore = bystander.health + bystander.kit.shield
        let hullBefore = mech.health
        var walk = UserCmd(yaw: walkPlan.yaw, pitch: 0)
        walk.forward = 1
        var walked: Float = 0
        while walked < 5 && !blown(car.prop) {
            step(0.1, cmd: walk)
            walked += 0.1
        }
        check("a mech walking onto a car blows it up", blown(car.prop), String(format: "after %.1f s", walked))
        check("and the host tells everyone", events.contains { if case .carBlown(UInt32(car.prop), _) = $0 { return true }; return false })
        let wreckTop = base + (top - base) * Game.wreckFlatten
        let collidedAfter = world.overlaps(roofProbe)
        let wreckStill = world.overlaps(AABB(min: float3(mid.x - 0.25, base + 0.25, mid.z - 0.25), max: float3(mid.x + 0.25, wreckTop - 0.1, mid.z + 0.25)))
        check("the car stops colliding where it stood, a low wreck in its place", collidedBefore && !collidedAfter && wreckStill,
              String(format: "roof %.2f m, wreck %.2f m over its foot", top - base, wreckTop - base))
        let shotDownAfter = world.shotCast(origin: float3(mid.x, top + 3, mid.z), dir: float3(0, -1, 0), maxT: 8)
        let hitBefore = shotDownBefore.map { $0.position.y } ?? -1, hitAfter = shotDownAfter.map { $0.position.y } ?? -1
        check("a bullet down onto it meets the wreck as drawn, not the car", hitBefore > base + 0.9 && hitAfter < wreckTop + 0.05 && hitAfter > base - 0.3,
              String(format: "met at %.2f m before, %.2f m after", hitBefore - base, hitAfter - base))
        // Shots across where the car stood, just over the wreck and through it: none meets anything over it, each one
        // through it meets it.
        var over = 0, lowerHits = 0, sweeps = 0
        var overAt: [String] = []
        for k in 0..<24 {
            let along = car.bounds.min + (car.bounds.max - car.bounds.min) * float3(Float(k % 6) / 5, 0, Float(k / 6) / 3)
            for (dy, pass) in [(Float(0.12), true), (Float(-0.25), false)] {
                for d in [float3(1, 0, 0), float3(0, 0, 1)] {
                    var o = along - d * 8
                    o.y = wreckTop + dy
                    guard dy > 0 || (along.x > car.bounds.min.x + 0.3 && along.x < car.bounds.max.x - 0.3 && along.z > car.bounds.min.z + 0.3 && along.z < car.bounds.max.z - 0.3) else { continue }
                    let h = world.shotCast(origin: o, dir: d, maxT: 16)
                    let inCar = h.map { car.bounds.contains($0.position + d * 0.01) || car.bounds.contains($0.position - d * 0.01) } ?? false
                    if pass {
                        sweeps += 1
                        if inCar, let h { over += 1; overAt.append(String(format: "%.2f", h.position.y - base)) }
                    } else if inCar {
                        lowerHits += 1
                    }
                }
            }
        }
        check("shots skimming just over the wreck pass it, and shots lower meet it", over == 0 && lowerHits > 0,
              "\(over) of \(sweeps) over it met something \(overAt.prefix(5)); \(lowerHits) lower met it")
        check("someone beside it is hurt by the blast", bystander.health + bystander.kit.shield < bystanderBefore,
              String(format: "%.0f to %.0f", bystanderBefore, bystander.health + bystander.kit.shield))
        check("the mech that stamped on it barely feels it", mech.health < hullBefore && hullBefore - mech.health <= Game.carStompVsMech + 1,
              String(format: "hull %.0f to %.0f", hullBefore, mech.health))
        game.leaveMech(me, mech, ejected: false)
        game.mechs.removeAll()

        // A mech coming down from the sky onto a car.
        let landOn = cars.cars.first { c in
            !blown(c.prop) && c.solids.count > 0 && length(c.bounds.center - mid) > 30 && c.bounds.max.y - c.bounds.min.y < 2.0
                && !game.mechBlocked(float3(c.bounds.center.x, c.bounds.min.y, c.bounds.center.z))
        }
        if let c = landOn {
            let m = Mech(id: 2, owner: me.id, squad: me.squad, at: float3(c.bounds.center.x, c.bounds.min.y, c.bounds.center.z), yaw: 0)
            m.dropT = 0.05
            game.mechs.append(m)
            step(0.2)
            check("a mech landing on a car crushes it, and stands on the wreck", blown(c.prop) && m.landed && m.pos.y < c.bounds.max.y - 0.3,
                  String(format: "stands %.2f m over the car's foot", m.pos.y - c.bounds.min.y))
            game.mechs.removeAll()
        }
        // A rocket coming down on one.
        if let c = cars.cars.first(where: { !blown($0.prop) && length($0.bounds.center - mid) > 30 && $0.prop != landOn?.prop }) {
            let start = float3(c.bounds.center.x, c.bounds.max.y + 2.5, c.bounds.center.z)
            game.projectiles.append(Projectile(kind: .rocket, pos: start, vel: float3(0, -60, 0), shooter: me.id, mech: -1, life: 3))
            step(0.3)
            check("a rocket going off on a car blows it up", blown(c.prop))
        }

        // MARK: a rocket against a wall

        // The outside walls as they were put up. A building's wall is cut into parts a few metres long that each come
        // down on their own (`Structure.swift`), so the pieces of one stretch, end to end in the same plane and the same
        // height, are joined again here: one box each, in the order of their first piece in the city.
        let walls: [CityBox] = {
            struct Plane: Hashable { var alongX: Bool; var w0, w1, y0, y1: Int32 }
            func cm(_ v: Float) -> Int32 { Int32((v * 100).rounded()) }
            var planes: [Plane: [Int]] = [:], order: [Plane] = []
            for (i, b) in city.boxes.enumerated() where Game.isWallBox(b) && b.flags & CityBox.interior == 0 {
                let alongX = b.max.x - b.min.x >= b.max.z - b.min.z
                let key = Plane(alongX: alongX, w0: cm(alongX ? b.min.z : b.min.x), w1: cm(alongX ? b.max.z : b.max.x), y0: cm(b.min.y), y1: cm(b.max.y))
                if planes[key] == nil { order.append(key) }
                planes[key, default: []].append(i)
            }
            var runs: [(first: Int, box: CityBox)] = []
            for key in order {
                let u = key.alongX ? 0 : 2
                var run: (first: Int, box: CityBox)?
                for i in planes[key]!.sorted(by: { city.boxes[$0].min[u] < city.boxes[$1].min[u] }) {
                    let b = city.boxes[i]
                    if var r = run, b.min[u] <= r.box.max[u] + 0.01 {
                        r.box.max[u] = Swift.max(r.box.max[u], b.max[u])
                        r.first = Swift.min(r.first, i)
                        run = r
                    } else {
                        if let r = run { runs.append(r) }
                        run = (i, b)
                    }
                }
                if let r = run { runs.append(r) }
            }
            return runs.sorted { $0.first < $1.first }.map(\.box)
        }()

        // A stretch of a building's ground floor wall with no windows in it, open ground outside, room inside: room for
        // the rocket's hole and some wall either side of it.
        let roomFor = 2 * (WallHole.radius(of: Projectile.Kind.mechRocket.rawValue) * 1.25 + 0.6)
        var wallPlan: (box: CityBox, face: FacadeFace, at: float3)?
        for b in walls where wallPlan == nil {
            let s = b.max - b.min
            for face in [FacadeFace.north, .south, .west, .east] where wallPlan == nil {
                let alongX = face == .west || face == .east
                let t = alongX ? s.x : s.z, w = alongX ? s.z : s.x
                guard t > 0.2, t < 0.4, w > roomFor, s.y > 2.6 else { continue }
                let n = face.out
                var at = b.center
                at.y = b.min.y + 1.1
                if alongX { at.x = n.x > 0 ? b.max.x : b.min.x } else { at.z = n.z > 0 ? b.max.z : b.min.z }
                // Outside: the ground a step below the floor, nothing in the way for eight metres.
                let out1 = at + n * 1.5, out8 = at + n * 8
                let g1 = world.groundHeight(at: float3(out1.x, b.min.y + 0.5, out1.z), radius: 0.3)
                guard b.min.y - g1 < 0.35, b.min.y - g1 > -0.05 else { continue }
                guard let hit = world.shotCast(origin: out8, dir: -n, maxT: 9), abs(hit.t - 8) < 0.6, dot(hit.normal, n) > 0.7 else { continue }
                var clear = true
                for k in 1...7 {
                    let q = at + n * Float(k)
                    let g = world.groundHeight(at: float3(q.x, b.min.y + 0.5, q.z), radius: 0.3)
                    if world.overlaps(AABB(min: float3(q.x - 0.35, g + 0.3, q.z - 0.35), max: float3(q.x + 0.35, g + 1.8, q.z + 0.35))) { clear = false }
                }
                // Inside: the floor clear for two and a half metres (no stairs up the wall, no furniture), and a ceiling.
                let rt = float3(n.z, 0, -n.x)
                var lo = float3(repeating: .greatestFiniteMagnitude), hi = -lo
                for p in [at - n * (t + 0.03) + rt * 0.8, at - n * (t + 2.5) - rt * 0.8] {
                    lo = simd_min(lo, p)
                    hi = simd_max(hi, p)
                }
                lo.y = b.min.y + 0.25
                hi.y = b.min.y + 2.1
                if world.overlaps(AABB(min: lo, max: hi)) { clear = false }
                guard clear, world.lineOfSight(at + n * 3, at + n * 0.2) else { continue }
                // The open sky above the outside.
                guard world.raycast(origin: at + n * 3 + float3(0, 1.5, 0), dir: float3(0, 1, 0), maxT: 80) == nil else { continue }
                // It is the wall's outside: the wall behind the point holds a room, not the outdoors.
                guard world.raycast(origin: at - n * (t + 0.1) + float3(0, 1.5, 0), dir: float3(0, 1, 0), maxT: 8) != nil else { continue }
                wallPlan = (b, face, at)
            }
        }
        guard let wp = wallPlan else {
            check("a building's wall to blow a hole in", false)
            return false
        }
        let n = wp.face.out, right = wp.face.right
        let thick = abs(n.x) > 0 ? wp.box.max.x - wp.box.min.x : wp.box.max.z - wp.box.min.z
        let holesBefore = world.damage.current.holes.count
        let from = wp.at + n * 8
        game.projectiles.append(Projectile(kind: .mechRocket, pos: from, vel: -n * Mech.rocketSpeed, shooter: me.id, mech: -1, life: 3))
        step(0.4)
        let afterRocket = world.damage.current
        guard afterRocket.holes.count == holesBefore + 1, let hole = afterRocket.holes.last, let shape = afterRocket.shapes.last else {
            check("a rocket against a building's wall blows a hole in it", false, "\(afterRocket.holes.count - holesBefore) holes")
            return false
        }
        let rocketHole = WallHole.radius(of: Projectile.Kind.mechRocket.rawValue)
        check(String(format: "a rocket against a building's wall blows a hole in it, %.1f m across", rocketHole * 2), hole.weapon == Projectile.Kind.mechRocket.rawValue
              && abs(hole.radius - rocketHole) < 0.01 && length(float2(hole.center.x - wp.at.x, hole.center.z - wp.at.z)) < 1.5,
              String(format: "radius %.2f m%@", hole.radius, hole.isBreach ? ", through to the floor" : ""))
        check("and the host tells everyone", events.contains { if case .wallHole(hole) = $0 { return true }; return false })
        let fromInside = game.planHole(at: wp.at - n * thick + float3(0, 0.3, 0), normal: -n, kind: Projectile.Kind.rocket.rawValue)
        check("a building's outside wall struck from inside is still holed from its outer face, trim and all",
              hole.face == wp.face.rawValue && fromInside?.face == wp.face.rawValue && fromInside.map { abs(dot($0.center - wp.at, n)) < 0.01 } == true)
        let c = hole.center
        let floorY = wp.box.min.y
        // Collision: a person fits through it; the wall beside it is still there.
        var lo = float3(repeating: .greatestFiniteMagnitude), hi = -lo
        for u: Float in [-0.3, 0.3] {
            for sd in [0.05, -(thick + 0.05)] {
                for y in [floorY + 0.35, floorY + 1.75] {
                    var p = c + right * u + n * sd
                    p.y = y
                    lo = simd_min(lo, p)
                    hi = simd_max(hi, p)
                }
            }
        }
        let throughBox = AABB(min: lo, max: hi)
        check("the collision has the hole in it: a standing soldier fits through", !world.overlaps(throughBox))
        let sideU = shape.rMax + 0.35
        let besideAt = c + right * (dot(wp.box.center - c, right) >= 0 ? sideU : -sideU)
        let besideBox = AABB(min: besideAt - float3(0.15, 0.2, 0.15) - n * 0.0, max: besideAt + float3(0.15, 0.2, 0.15))
        check("the wall beside it still collides", world.overlaps(besideBox))
        // Walking through.
        put(me, c + n * 2.6)
        me.yaw = atan2(n.x, n.z)
        me.pitch = 0
        var go = UserCmd(yaw: me.yaw, pitch: 0)
        go.forward = 1
        step(2.2, cmd: go)
        let depthIn = dot(me.pos - c, n)
        check("a soldier walks in through the hole", depthIn < -thick - 0.5, String(format: "%.2f m in from the wall's face", -depthIn))
        if depthIn >= -thick - 0.5 {
            // What stopped them.
            let ahead = me.pos - n * 0.35
            let probe = AABB(min: float3(ahead.x - 0.3, me.pos.y + 0.3, ahead.z - 0.3), max: float3(ahead.x + 0.3, me.pos.y + 1.75, ahead.z + 0.3))
            print(String(format: "  stuck at (%.2f %.2f %.2f), hole (%.2f %.2f %.2f) radius %.2f seed %u, floor %.2f, alive %@ downed %@",
                         me.pos.x, me.pos.y, me.pos.z, c.x, c.y, c.z, hole.radius, hole.seed, floorY, "\(me.alive)", "\(me.kit.downed)"))
            print("  outline radii: \(shape.corners.map { String(format: "%.2f", length($0)) }.joined(separator: " "))")
            world.eachSolidIndex(x0: probe.min.x, x1: probe.max.x, z0: probe.min.z, z1: probe.max.z) { i in
                let b = world.solids[i]
                if b.overlaps(probe) {
                    print(String(format: "  in the way: solid %d tag %d (%.2f %.2f %.2f)-(%.2f %.2f %.2f)", i, world.solidTags[i], b.min.x, b.min.y, b.min.z, b.max.x, b.max.y, b.max.z))
                }
            }
            print("  terrain/props overlap: \(world.overlaps(probe))")
        }
        // Bullets and sight: through the hole they pass, at the wall beside it they stop.
        let eyeOut = c + n * 3
        let through = world.shotCast(origin: eyeOut, dir: -n, maxT: 20)
        check("a bullet fired through the hole passes it", (through?.t ?? 20) > 3 + thick + 0.05, through.map { String(format: "met something %.2f m on", $0.t) } ?? "met nothing")
        let besideEye = besideAt + n * 3
        let stopped = world.shotCast(origin: besideEye, dir: -n, maxT: 20)
        check("one fired at the wall beside it stops there", stopped.map { $0.t > 2.3 && $0.t < 3.05 } ?? false, stopped.map { String(format: "at %.2f m", $0.t) } ?? "none")
        if !(stopped.map { $0.t > 2.3 && $0.t < 3.05 } ?? false) {
            // What is there: the wall's boxes at that point, whether the holes take it, and what a shot meets with none.
            print(String(format: "  beside (%.2f %.2f %.2f); hole (%.2f %.2f %.2f) radius %.2f, out to %.2f, %.2f to %.2f up; the stretch (%.2f %.2f %.2f) to (%.2f %.2f %.2f)",
                         besideAt.x, besideAt.y, besideAt.z, c.x, c.y, c.z, hole.radius, shape.rMax, hole.yMin, hole.yMax,
                         wp.box.min.x, wp.box.min.y, wp.box.min.z, wp.box.max.x, wp.box.max.y, wp.box.max.z))
            let near = AABB(min: besideAt - float3(0.5, 0.5, 0.5), max: besideAt + float3(0.5, 0.5, 0.5))
            for (i, b) in city.boxes.enumerated() where b.aabb.overlaps(near) {
                print(String(format: "  box %d (%.2f %.2f %.2f) to (%.2f %.2f %.2f) flags %d part %u wall %@", i, b.min.x, b.min.y, b.min.z, b.max.x, b.max.y, b.max.z,
                             Int(b.flags), b.part, Game.isWallBox(b) ? "yes" : "no"))
            }
            let bare = world.shotCast(origin: besideEye, dir: -n, maxT: 20, damage: CityDamage.State())
            print("  cut by the holes: \(world.damage.current.cuts(besideAt)); a shot with nothing destroyed: \(bare.map { String(format: "%.2f m", $0.t) } ?? "none")")
        }
        check("sight goes through the hole, not through the wall beside it",
              world.lineOfSight(eyeOut, c - n * (thick + 1.5)) && !world.lineOfSight(besideEye, besideAt - n * (thick + 1.5)))
        // The hole is cut where its broken edge is drawn: shots straight at the wall just inside its edge pass through,
        // just outside it (where there is wall) they meet the wall's face.
        let rects = game.wallRects(shape)
        var edgeTried = 0, edgeBad: [String] = []
        for k in 0..<shape.corners.count {
            let a = shape.corners[k], b = shape.corners[(k + 1) % shape.corners.count]
            let e = b - a
            let outward = normalize(float2(e.y, -e.x))
            for f: Float in [0.25, 0.5, 0.75] {
                let m = a + e * f
                let y = m.y + c.y
                guard y > hole.yMin + 0.1, y < hole.yMax - 0.1 else { continue }
                let vin = m - outward * 0.03, vout = m + outward * 0.03
                edgeTried += 1
                if let h = world.shotCast(origin: shape.world(vin.x, vin.y, 0.6), dir: -shape.n, maxT: 0.6 + thick + 0.2), h.t < 0.6 + thick - 0.01 {
                    edgeBad.append(String(format: "in %.2f", h.t))
                }
                let wallThere = rects.contains { vout.x > $0.u0 + 0.05 && vout.x < $0.u1 - 0.05 && vout.y > $0.v0 + 0.05 && vout.y < $0.v1 - 0.05 }
                if wallThere {
                    let h = world.shotCast(origin: shape.world(vout.x, vout.y, 0.6), dir: -shape.n, maxT: 0.6 + thick + 0.2)
                    if (h?.t ?? 99) > 0.62 { edgeBad.append(String(format: "out %.2f", h?.t ?? -1)) }
                }
            }
        }
        check("the hole is cut exactly where its broken edge is: shots 3 cm inside the edge pass, 3 cm outside meet the wall",
              edgeTried > 40 && edgeBad.isEmpty, "\(edgeTried) places, \(edgeBad.count) wrong \(edgeBad.prefix(4))")
        let rimProbe = afterRocket.meshes.last.map { !$0.tris.isEmpty } ?? false
        check("the hole has a broken edge and rubble, which bullets meet", rimProbe, "\(afterRocket.meshes.last?.tris.count ?? 0) triangles")

        // MARK: a frag against a wall

        var fragHole: WallHole?
        var fragTried = 0
        for b in walls where fragHole == nil && fragTried < 40 {
            let s = b.max - b.min
            guard s.y > 2.4, s.x > 3 || s.z > 3, length(b.center - wp.box.center) > 30 else { continue }
            let face: FacadeFace = s.x < s.z ? .east : .south
            let nn = face.out
            var at = b.center
            if s.x < s.z { at.x = b.max.x } else { at.z = b.max.z }
            at.y = b.min.y
            let spot = at + nn * 0.2
            let g = world.groundHeight(at: float3(spot.x, b.min.y + 0.4, spot.z), radius: 0.05)
            guard abs(g - b.min.y) < 0.6, let h = world.shotCast(origin: spot + float3(0, 0.3, 0) + nn * 0.5, dir: -nn, maxT: 1.2), abs(h.t - 0.7) < 0.15 else { continue }
            fragTried += 1
            let count = world.damage.current.holes.count
            game.thrownGrenades.append(ThrownGrenade(id: 999, owner: me.id, pos: float3(spot.x, g + 0.05, spot.z), vel: .zero, fuse: 0.02, resting: true))
            step(0.1)
            if world.damage.current.holes.count == count + 1 { fragHole = world.damage.current.holes.last }
        }
        check("a frag going off against a wall blows a smaller hole in it", fragHole.map { $0.weapon == WallHole.frag && $0.radius < hole.radius } ?? false,
              fragHole.map { String(format: "radius %.2f m against the rocket's %.2f", $0.radius, hole.radius) } ?? "none")

        // MARK: the ANVIL's

        // Coming down from the sky onto a car, as the first mech does.
        if let c = cars.cars.first(where: { c in
            !blown(c.prop) && c.solids.count > 0 && length(c.bounds.center - mid) > 60 && c.bounds.max.y - c.bounds.min.y < 2.0
                && !game.mechBlocked(float3(c.bounds.center.x, c.bounds.min.y, c.bounds.center.z), .anvil)
        }) {
            let a = Mech(id: 3, owner: me.id, squad: me.squad, at: float3(c.bounds.center.x, c.bounds.min.y, c.bounds.center.z), yaw: 0, kind: .anvil)
            a.dropT = 0.05
            game.mechs.append(a)
            step(0.2)
            check("an ANVIL landing on a car crushes it, and stands on the wreck", blown(c.prop) && a.landed && a.pos.y < c.bounds.max.y - 0.3,
                  String(format: "stands %.2f m over the car's foot", a.pos.y - c.bounds.min.y))
            game.mechs.removeAll()
        }
        // A plasma bolt bursting on a car sets it alight, and it goes up a moment later.
        if let c = cars.cars.first(where: { !blown($0.prop) && $0.solids.count > 0 && length($0.bounds.center - mid) > 40 }) {
            let top = float3(c.bounds.center.x, c.bounds.max.y + 5, c.bounds.center.z)
            game.projectiles.append(Projectile(kind: .plasma, pos: top, vel: float3(0, -Mech.plasmaSpeed, 0), shooter: me.id, mech: -1, life: 1))
            step(0.1)
            let alight = game.pendingCarBlasts.contains { $0.prop == c.prop } && !blown(c.prop)
            step(1.2)
            check("a plasma bolt bursting on a car sets it alight, and it goes up a moment later", alight && blown(c.prop), "")
        }
        // Bolts at a building's wall: one only scorches it; three to one spot melt a hole through it.
        var melted: WallHole?, oneHoled = true, plasmaTried = 0
        for b in walls where melted == nil && plasmaTried < 30 {
            let sz = b.max - b.min
            guard sz.y > 2.6, sz.x > 4 || sz.z > 4, length(b.center - wp.box.center) > 40,
                  fragHole.map({ length(b.center - $0.center) > 30 }) ?? true else { continue }
            let face: FacadeFace = sz.x < sz.z ? .east : .south
            let nn = face.out
            var at = b.center
            if sz.x < sz.z { at.x = b.max.x } else { at.z = b.max.z }
            at.y = b.min.y + 1.4
            let from = at + nn * 4
            guard let h = world.shotCast(origin: from, dir: -nn, maxT: 5), abs(h.t - 4) < 0.25, dot(h.normal, nn) > 0.7,
                  game.planHole(at: h.position, normal: h.normal, kind: Projectile.Kind.plasma.rawValue) != nil else { continue }
            plasmaTried += 1
            let count = world.damage.current.holes.count
            game.projectiles.append(Projectile(kind: .plasma, pos: from, vel: -nn * Mech.plasmaSpeed, shooter: me.id, mech: -1, life: 1))
            step(0.25)
            if world.damage.current.holes.count != count { oneHoled = false }
            for _ in 0..<2 {
                game.projectiles.append(Projectile(kind: .plasma, pos: from + float3(0, 0.2, 0), vel: -nn * Mech.plasmaSpeed, shooter: me.id, mech: -1, life: 1))
                step(0.25)
            }
            if world.damage.current.holes.count == count + 1 { melted = world.damage.current.holes.last }
        }
        check("a plasma bolt only scorches a wall, but three to one spot melt a hole through it", oneHoled && melted.map {
            $0.weapon == Projectile.Kind.plasma.rawValue && abs($0.radius - Mech.plasmaHole) < 0.3 } ?? false,
              melted.map { String(format: "radius %.2f m", $0.radius) } ?? "none, \(plasmaTried) walls tried")

        // MARK: never floors, the ground or a tower

        let holesNow = world.damage.current.holes.count
        // Straight down onto the street, and onto a roof.
        let street = c + n * 6
        game.projectiles.append(Projectile(kind: .mechRocket, pos: street + float3(0, 6, 0), vel: float3(0, -80, 0), shooter: me.id, mech: -1, life: 3))
        step(0.3)
        var roofTried = false
        if let roof = city.boxes.first(where: { $0.flags & CityBox.solid != 0 && $0.flags & CityBox.detail != 0 && $0.flags & CityBox.interior == 0 && $0.max.y - $0.min.y < 0.4
                                               && $0.max.x - $0.min.x > 6 && $0.max.z - $0.min.z > 6 && $0.max.y > 8 }) {
            let above = float3(roof.center.x, roof.max.y + 5, roof.center.z)
            if world.lineOfSight(above, float3(roof.center.x, roof.max.y + 0.2, roof.center.z)) {
                roofTried = true
                game.projectiles.append(Projectile(kind: .mechRocket, pos: above, vel: float3(0, -80, 0), shooter: me.id, mech: -1, life: 3))
                step(0.3)
            }
        }
        // At a tower's face: one solid block, nothing behind it to see into.
        var towerTried = false
        if let tower = city.boxes.first(where: { $0.flags & CityBox.solid != 0 && $0.flags & CityBox.detail == 0 && $0.facade & 15 != 0
                                                && $0.max.x - $0.min.x > 12 && $0.max.z - $0.min.z > 12 && $0.max.y - $0.min.y > 30 }) {
            let face = float3(tower.max.x, tower.min.y + 12, tower.center.z)
            let start = face + float3(6, 0, 0)
            if let h = world.shotCast(origin: start, dir: float3(-1, 0, 0), maxT: 7), h.t > 5 {
                towerTried = true
                game.projectiles.append(Projectile(kind: .mechRocket, pos: start, vel: float3(-80, 0, 0), shooter: me.id, mech: -1, life: 3))
                step(0.3)
            }
        }
        check("rockets into the street, onto a roof and at a tower's face blow no holes", world.damage.current.holes.count == holesNow,
              "roof \(roofTried ? "tried" : "not found"), tower \(towerTried ? "tried" : "not found")")
        check("nothing but a wall can be holed", game.planHole(at: street, normal: float3(0, 1, 0), kind: 0) == nil
              && game.planHole(at: c + n * 0.01, normal: float3(0, 0.9, 0.3), kind: 0) == nil)

        // MARK: someone joining part way, and a new match

        let damaged = world.damage.current
        let damagedHash = solidsHash(world)
        let damagedCount = world.solids.count
        let rec = game.destructionRecords
        var items: [LootSyncPacket] = []
        for p in LootSyncPacket.parts(matchId: 1, seq: 5, items: [], wrecks: rec.wrecks, holes: rec.holes) {
            var rd = ByteReader(p.encode())
            if rd.header() == .lootSync, let q = LootSyncPacket(&rd) { items.append(q) }
        }
        game.resetDestruction()
        let clean = world.damage.current
        check("a new match puts every wall and car back as built", clean.isEmpty && world.solids.count == solidCount && solidsHash(world) == pristine,
              "\(damagedCount - solidCount) boxes the damage added, gone")
        game.applyDestruction(wrecks: items.flatMap(\.wrecks), holes: items.flatMap(\.holes))
        let rebuilt = world.damage.current
        check("someone joining part way is sent what was destroyed and ends up with the same world",
              rebuilt.holes == damaged.holes && Set(rebuilt.wrecks.keys) == Set(damaged.wrecks.keys) && rebuilt.gone == damaged.gone && world.solids.count == damagedCount
                && solidsHash(world) == damagedHash && rebuilt.meshes.map(\.tris.count) == damaged.meshes.map(\.tris.count),
              "\(rebuilt.wrecks.count) wrecks, \(rebuilt.holes.count) holes")
        print(String(format: "  %d wrecks, %d holes, %d props blown off walls with them: %d collision boxes changed, %d added; broken edges and rubble %d triangles",
                     damaged.wrecks.count, damaged.holes.count, damaged.gone.count, world.damagedSolids.changed, world.damagedSolids.added,
                     damaged.meshes.reduce(0) { $0 + $1.tris.count }))
        // What a shot costs with the holes there, against without.
        let casts = 20_000
        var rng = SplitMix(4)
        let probes = (0..<casts).map { _ -> (float3, float3) in
            let o = c + float3(rng.range(-60, 60), rng.range(0.5, 12), rng.range(-60, 60))
            let d = normalize(float3(rng.range(-1, 1), rng.range(-0.3, 0.3), rng.range(-1, 1)))
            return (o, d)
        }
        func time() -> Double {
            let s = Date()
            for (o, d) in probes { _ = world.shotCast(origin: o, dir: d, maxT: 120) }
            return Date().timeIntervalSince(s) / Double(casts) * 1e6
        }
        let withHoles = time()
        game.resetDestruction()
        let without = time()
        print(String(format: "  a shot costs %.2f us with %d holes and %d wrecks about, %.2f us without", withHoles, damaged.holes.count, damaged.wrecks.count, without))
        _ = r
        // Its barrels are live, as on any map and in any mode (`Barrels.swift`): found, red ones among them; what is
        // shot meets them; three bullets set a red one off; a plain one slides when shot. Then all back for a new match.
        do {
            let reds = game.barrels.indices.filter { game.barrels[$0].explosive }
            let plain = game.barrels.indices.filter { !game.barrels[$0].explosive }
            check("Austin's barrels are live: found, red ones among them", !reds.isEmpty && !plain.isEmpty, "\(reds.count) red, \(plain.count) others")
            let me = game.player!
            /// A clear shot at barrel `i` from a couple of metres off: where the bullet meets it, and its way.
            func shot(at i: Int) -> (float3, float3, float3)? {
                let b = game.barrels[i].box
                let c = (b.min + b.max) * 0.5
                for k in 0..<12 {
                    let a = Float(k) * .pi / 6
                    let dir = -float3(cos(a), 0.15, sin(a))
                    let from = c - dir * 2.5
                    if let h = world.shotCast(origin: from, dir: dir, maxT: 3), h.t > 1.7, length(from + dir * h.t - c) < 0.6 {
                        return (from + dir * h.t, dir, h.normal)
                    }
                }
                return nil
            }
            var blew = false, tried = 0
            for i in reds where !blew && tried < 6 {
                guard let (at, dir, n) = shot(at: i) else { continue }
                tried += 1
                for _ in 0..<2 { game.shootBarrel(at: at, dir: dir, normal: n, weapon: .rifle, by: me) }
                let held = !game.barrels[i].blown
                game.shootBarrel(at: at, dir: dir, normal: n, weapon: .rifle, by: me)
                blew = held && game.barrels[i].blown
            }
            check("a red one there meets bullets, and three set it off", blew, "\(tried) tried")
            var slid = false
            tried = 0
            for i in plain where !slid && tried < 6 {
                guard let (at, dir, n) = shot(at: i) else { continue }
                tried += 1
                game.shootBarrel(at: at, dir: dir, normal: n, weapon: .rifle, by: me)
                for _ in 0..<30 { game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: me.yaw, pitch: me.pitch)) }
                slid = length(game.barrels[i].offset) > 0.02 || game.barrels[i].turn != 0 || game.barrels[i].tilt > 0.01
            }
            check("a plain one there is shoved by a bullet", slid, "\(tried) tried")
            game.resetBarrels()
            check("and a new match brings them all back whole, where they stood",
                  game.barrels.allSatisfy { !$0.blown && $0.offset == .zero && $0.dents.isEmpty } && game.barrels.count == reds.count + plain.count)
        }
        // Red barrels on the team maps (`Barrels.swift`).
        BarrelTest.run(check)
        print(failures == 0 ? "ALL DESTRUCTION CHECKS PASSED" : "\(failures) FAILED")
        return failures == 0
    }

    /// Every collision box, summed up: two worlds alike have the same.
    static func solidsHash(_ w: World) -> Double {
        var h: Double = 0
        for (i, s) in w.solids.enumerated() {
            let k = Double(i % 977 + 1)
            h += k * (Double(s.min.x) * 1.3 + Double(s.min.y) * 1.7 + Double(s.min.z) * 1.9 + Double(s.max.x) * 2.3 + Double(s.max.y) * 2.9 + Double(s.max.z) * 3.1)
        }
        return h
    }
}
