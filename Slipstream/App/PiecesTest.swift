import Foundation
import simd

/// `--pieces-test`: things out in the open break, on Big Austin, headless (`StructurePieces.swift`, `GamePieces.swift`).
/// The cover in the open (stacks of crates, barriers, low walls, dumpsters, tyres, containers) and the props standing on
/// their own are pieces, each a building of one part, and none is in a building or fixed to one. A rocket breaks a stack
/// of crates; a container takes two or three, a boxcar three or four. What was on one or in it goes with it, whoever
/// stood on it drops unhurt, and loot in it ends on the ground. A mech walking through a ring of cover smashes what it
/// walks into. Every container on the ground is a 40 ft high cube standing open with loot in it; the boxcars on the
/// siding are 50 ft cars with their doors open and loot in each, and a soldier walks up the steps into one. Another Mac
/// told of each break as it came, and someone joining part way, end up with the same world, and a new match puts it back.
enum PiecesTest {
    static func run() -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { failures += 1 }
        }
        let dt: Float = 1 / 60
        StructureRecorder.keepPieceStats = true
        // (The first boxcar on the East Austin siding: why any of it isn't in a piece.)
        StructureRecorder.traceRegion = AABB(min: float3(1055, -100, -662), max: float3(1063, 100, -644))

        let t0 = Date()
        let map = GameMap(id: .austin)
        let game = Game(map: map)
        simRandom.state = 21
        game.setupRoyale(player: CharacterRoster.fallback, players: 40, seed: 17)
        print(String(format: "Austin ready in %.1f s", Date().timeIntervalSince(t0)))
        guard let r = game.royale, let city = map.city, let s = city.structure, let layout = map.royale else {
            check("Austin has a battle royale, a city, and things made of parts", false)
            return false
        }
        let waitStart = Date()
        while map.world.shots == nil && Date().timeIntervalSince(waitStart) < 90 { Thread.sleep(forTimeInterval: 0.05) }
        check("the shot scene is ready", map.world.shots != nil, String(format: "%.1f s", Date().timeIntervalSince(waitStart)))
        let world = map.world
        let pristine = DestructionTest.solidsHash(world)
        let solidCount = world.solids.count

        func pid(_ b: Int32) -> UInt32 { s.buildings[Int(b)].foundation + 1 }
        func bounds(_ b: Int32) -> AABB { s.bounds(pid(b)) }
        func size(_ q: AABB) -> float3 { q.max - q.min }
        func mid(_ q: AABB) -> float3 { (q.min + q.max) * 0.5 }
        func ground(_ p: float3) -> Float { city.heightAt(p.x, p.z) }
        func downNow() -> PartBits { world.damage.current.down }
        func isDown(_ b: Int32) -> Bool { downNow().contains(pid(b)) }

        // MARK: what they are

        let pieces = s.buildings.indices.filter { s.buildings[$0].piece }.map { Int32($0) }
        let real = s.buildings.indices.filter { !s.buildings[$0].piece && !s.buildings[$0].bridge }
        let stats = StructureRecorder.pieceStats
        let props = pieces.filter { s.buildings[Int($0)].parts.count == 2 && city.partSolids[pid($0)] == nil }
        print("    pieces: \(pieces.count) (\(props.count) props on their own) among \(s.buildings.count) buildings")
        print("    left whole, and why: " + stats.filter { !$0.key.hasPrefix("prop piece: ") }.sorted { $0.value > $1.value }
            .map { "\($0.value) \($0.key)" }.joined(separator: ", "))
        print("    props on their own: " + stats.filter { $0.key.hasPrefix("prop piece: ") }.sorted { $0.value > $1.value }.prefix(24)
            .map { "\($0.value) \($0.key.dropFirst(12))" }.joined(separator: ", "))
        var byMat: [String: [Float]] = [:]
        for b in pieces { byMat[String(describing: s.material(pid(b))), default: []].append(Game.health(of: pid(b), in: s)) }
        for (m, hs) in byMat.sorted(by: { $0.value.count > $1.value.count }) {
            let o = hs.sorted()
            print(String(format: "    %@: %d, health %.0f / %.0f / %.0f (least, middle, most)", m, o.count, o[0], o[o.count / 2], o[o.count - 1]))
        }
        check("the cover and clutter out in the open are pieces, and every building still fits the network's building number",
              pieces.count > 800 && props.count > 100 && s.buildings.count < 65_000, "\(pieces.count) pieces, \(s.buildings.count) buildings in all")

        // None is in a building.
        var grid: [SIMD2<Int32>: [Int]] = [:]
        func key(_ x: Float, _ z: Float) -> SIMD2<Int32> { SIMD2(Int32((x / 32).rounded(.down)), Int32((z / 32).rounded(.down))) }
        for i in real {
            let b = s.buildings[i]
            for gx in Int32((b.x0 / 32).rounded(.down))...Int32((b.x1 / 32).rounded(.down)) {
                for gz in Int32((b.z0 / 32).rounded(.down))...Int32((b.z1 / 32).rounded(.down)) { grid[SIMD2(gx, gz), default: []].append(i) }
            }
        }
        var inside: [String] = []
        for p in pieces {
            let c = mid(bounds(p))
            for i in grid[key(c.x, c.z)] ?? [] {
                let b = s.buildings[i]
                if c.x > b.x0 + 0.05, c.x < b.x1 - 0.05, c.z > b.z0 + 0.05, c.z < b.z1 - 0.05 {
                    inside.append(String(format: "(%.0f, %.0f, %.0f)", c.x, c.y, c.z))
                    break
                }
            }
        }
        check("none of them is in a building", inside.isEmpty, "\(inside.count) are: \(inside.prefix(5).joined(separator: ", "))")

        // The containers on the ground and the boxcars.
        func lootIn(_ q: AABB) -> [LootSpot] {
            layout.loot.filter { Game.near(q, $0.position, 0.15) }
        }
        let holds = pieces.filter { b in
            let z = size(bounds(b))
            let long = Swift.max(z.x, z.z), short = Swift.min(z.x, z.z)
            return long > 11.9 && long < 13.4 && short > 2.3 && short < 3.0 && z.y > 2.8 && z.y < 3.7
        }
        let stacks = pieces.filter { b in
            let z = size(bounds(b))
            let long = Swift.max(z.x, z.z), short = Swift.min(z.x, z.z)
            return long > 11.9 && long < 15 && short > 2.3 && short < 3.0 && z.y > 5.3 && z.y < 9.4
        }
        let small = pieces.filter { b in
            let z = size(bounds(b))
            let long = Swift.max(z.x, z.z), short = Swift.min(z.x, z.z)
            return long > 5.8 && long < 6.4 && short > 2.3 && short < 2.7 && z.y > 2.4 && z.y < 3.3 && bounds(b).min.y < ground(mid(bounds(b))) + 0.2
        }
        let filled = holds.filter { !lootIn(bounds($0)).isEmpty }
        let stackFilled = stacks.filter { !lootIn(bounds($0)).isEmpty }
        check("containers on the ground are 40 ft high cubes standing open, something worth having in each",
              holds.count >= 10 && filled.count == holds.count && stackFilled.count == stacks.count,
              "\(holds.count) standing open (\(filled.count) with loot), \(stacks.count) stacks (\(stackFilled.count) with loot); \(small.count) 20 ft ones left on the ground")
        let cars = pieces.filter { b in
            let q = bounds(b), z = size(q)
            return z.z > 16 && z.z < 17.6 && z.x > 3.1 && z.x < 5 && z.y > 4.4 && z.y < 5.4 && q.min.z > -680 && q.max.z < -120
        }.sorted { bounds($0).min.z < bounds($1).min.z }
        let carsFilled = cars.filter { !lootIn(bounds($0)).isEmpty }
        if cars.count != 29 {
            // What there is on the siding (x 1059 on Big Austin), and what of the first car's boxes is in no piece.
            let there = pieces.filter { b in
                let q = bounds(b)
                return q.max.x > 1054 && q.min.x < 1064 && q.max.z > -665 && q.min.z < -620
            }
            for b in there.prefix(8) {
                let q = bounds(b)
                print(String(format: "    a piece on the siding: (%.1f..%.1f, %.1f..%.1f, %.1f..%.1f)", q.min.x, q.max.x, q.min.y, q.max.y, q.min.z, q.max.z))
            }
            let loose = city.boxes.filter { $0.part == 0 && $0.min.x > 1056 && $0.max.x < 1062 && $0.min.z > -662 && $0.max.z < -644 && $0.flags & CityBox.solid != 0 }
            print("    \(there.count) pieces on the siding by the first cars; \(loose.count) solid boxes of the first car in none")
            for t in StructureRecorder.trace.prefix(30) { print("      " + t) }
        }
        check("the boxcars on the siding are 50 ft cars, each breaking on its own, loot in every one", cars.count == 29 && carsFilled.count == cars.count,
              cars.first.map { b -> String in
                  let z = size(bounds(b))
                  return String(format: "%d cars (%d with loot), %.1f long, %.1f across with the steps, %.1f high", cars.count, carsFilled.count, z.z, z.x, z.y)
              } ?? "no cars found")

        // MARK: a match to break them in

        var events: [NetEvent] = []
        game.onNetEvent = { events.append($0) }
        let fighters = game.soldiers.filter { !$0.npc }
        for f in fighters where f.kit.aboard { game.leaveShip(f, r) }
        r.phase = .live
        for f in game.soldiers where f.npc { f.alive = false }
        let me = game.player!
        me.brain = nil
        let others = fighters.filter { $0 !== me }
        for f in others {
            f.brain = nil
            f.pos = float3(5000, 0, 5000)
        }
        func put(_ v: Soldier, _ p: float3, onto y: Float? = nil) {
            v.kit = RoyaleKit()
            v.pos = float3(p.x, y ?? world.groundHeight(at: p + float3(0, 1.5, 0), radius: 0.2), p.z)
            v.vel = .zero
            v.onGround = true
            v.motion = Motion()
            v.alive = true
            v.health = 100
            v.collapseHitAt = -100
        }
        func tick(_ cmd: UserCmd? = nil) {
            r.damage = 0
            game.update(dt: dt, playerCmd: cmd ?? UserCmd(yaw: me.yaw, pitch: me.pitch))
        }
        func step(_ seconds: Float) {
            for _ in 0..<Int((seconds / dt).rounded()) { tick() }
        }
        var pieceSolids = Set<Int>()
        for b in pieces { for i in city.partSolids[pid(b)] ?? [] { pieceSolids.insert(Int(i)) } }
        /// Nothing but pieces (and low things) between `a` and `b`, `half` either side.
        func clear(_ a: float3, _ b: float3, half: Float) -> Bool {
            let lo = simd_min(a, b) - float3(half, 0, half), hi = simd_max(a, b) + float3(half, 0, half)
            guard s.buildings(near: AABB(min: float3(lo.x, -1e3, lo.z), max: float3(hi.x, 1e3, hi.z))).allSatisfy({ s.buildings[Int($0)].piece }) else { return false }
            let g = ground(a)
            guard abs(ground(b) - g) < 1.5, abs(ground((a + b) * 0.5) - g) < 1.5 else { return false }
            var ok = true
            world.eachSolidIndex(x0: lo.x, x1: hi.x, z0: lo.z, z1: hi.z) { i in
                guard ok, !pieceSolids.contains(i) else { return }
                let q = world.solids[i]
                guard q.min.y > -1e4, q.max.x > lo.x, q.min.x < hi.x, q.max.z > lo.z, q.min.z < hi.z else { return }
                if q.max.y > g + 0.9 && q.min.y < g + 9 { ok = false }
            }
            return ok
        }
        /// A clear line to `b`'s side from 14 m out, at the height of its middle (or chest height): where to fire from.
        func aim(_ b: Int32) -> (from: float3, at: float3)? {
            let q = bounds(b), c = mid(q)
            let at = float3(c.x, Swift.min(c.y, q.min.y + 1.4), c.z)
            for d in [float3(1, 0, 0), float3(-1, 0, 0), float3(0, 0, 1), float3(0, 0, -1)] {
                let from = at + d * 14 + float3(0, 0.3, 0)
                let dir = simd_normalize(at - from)
                guard ground(from) < from.y - 0.8, let hit = world.raycast(origin: from, dir: dir, maxT: 20) else { continue }
                if Game.near(q, hit.position, 0.35) { return (from, at) }
            }
            return nil
        }
        /// Rockets from a launcher at `b` until it breaks: how many it took, or nil if `most` didn't.
        func rockets(_ b: Int32, _ kind: Projectile.Kind = .rocket, most: Int = 10) -> Int? {
            guard let (from, at) = aim(b) else { return nil }
            put(me, from + simd_normalize(from - at) * 6)
            var n = 0
            while !isDown(b) && n < most {
                game.projectiles.append(Projectile(kind: kind, pos: from, vel: simd_normalize(at - from) * Launchers.rocketSpeed, shooter: me.id, mech: -1, life: 3))
                n += 1
                step(0.6)
            }
            return isDown(b) ? n : nil
        }
        func firstAimable(_ list: [Int32], where ok: (Int32) -> Bool = { _ in true }) -> Int32? {
            list.first { !isDown($0) && ok($0) && aim($0) != nil }
        }

        // MARK: rockets

        let crates = pieces.filter { b in
            let z = size(bounds(b))
            return s.material(pid(b)) == .wood && z.x < 4 && z.z < 4 && z.y > 0.8 && z.y < 2.5 && city.partSolids[pid(b)] != nil
        }
        if let b = firstAimable(crates) {
            let riders = s.riderProps[pid(b)] ?? []
            let n = rockets(b)
            step(1.5)
            let gone = world.damage.current.gone
            check("a rocket breaks a stack of crates out in the open, and what was on it goes with it",
                  n == 1 && riders.allSatisfy { gone.contains($0) },
                  "\(n.map(String.init) ?? "more than 10") rockets; \(riders.count) props on it, \(riders.filter { gone.contains($0) }.count) gone; health \(Int(Game.health(of: pid(b), in: s)))")
            let solidsGone = (city.partSolids[pid(b)] ?? []).allSatisfy { world.solids[Int($0)].min.y < -1e4 }
            let debris = game.collapse.debris.count
            check("what is gone no longer stops anyone, and it lies about in pieces", solidsGone && debris > 0, "\(debris) pieces of it about")
        } else {
            check("a stack of crates out in the open to fire at", false, "\(crates.count) stacks of crates, none with a clear line to it")
        }
        if let b = firstAimable(holds) {
            let n = rockets(b)
            check("a container takes two or three", n.map { (2...3).contains($0) } ?? false,
                  "\(n.map(String.init) ?? "more than 10") rockets; health \(Int(Game.health(of: pid(b), in: s)))")
        } else {
            check("a container out in the open to fire at", false)
        }
        let jerseys = pieces.filter { b in
            let z = size(bounds(b))
            let long = Swift.max(z.x, z.z), short = Swift.min(z.x, z.z)
            return s.material(pid(b)) == .concrete && long > 2.5 && long < 4.2 && short < 0.9 && z.y > 0.6 && z.y < 1.4
        }
        if let b = firstAimable(jerseys, where: { LevelGround.unevenness(world, mid(bounds($0)), reach: 20) < 0.5 }) {
            let n = rockets(b)
            check("a jersey barrier takes a rocket or two", n.map { (1...2).contains($0) } ?? false,
                  "\(n.map(String.init) ?? "more than 10") rockets; health \(Int(Game.health(of: pid(b), in: s)))")
        } else {
            print("    (no jersey barrier with a clear line to it: \(jerseys.count) of them)")
        }

        // MARK: a boxcar: in through its door, then it breaks under rockets

        if let car = cars.first(where: { aim($0) != nil }) ?? cars.first {
            let q = bounds(car)
            let c = mid(q)
            let floorTop = s.buildings[Int(car)].base + 1.25
            // Its doorways face +x and -x: a soldier walks up the steps on the +x side and in.
            let start = float3(q.max.x + 1.4, 0, c.z)
            put(me, start)
            me.yaw = .pi / 2
            var walk = UserCmd(yaw: .pi / 2, pitch: 0)
            walk.forward = 1
            // (Up to its middle: on, it goes out of the far door.)
            for _ in 0..<Int(3 / dt) {
                tick(walk)
                if me.pos.x < c.x { break }
            }
            let inCar = me.pos.x < c.x + 0.2 && me.pos.x > c.x - 1.4 && abs(me.pos.y - floorTop) < 0.15
            check("a soldier walks up the steps into a boxcar", inCar,
                  String(format: "from %.1f m out to %.1f m from its middle, %.2f m above its floor", start.x - c.x, me.pos.x - c.x, me.pos.y - floorTop))
            put(me, start + float3(30, 0, 0))
            let loot = r.loot.indices.filter { Game.near(q, r.loot[$0].pos, 0.15) && !r.loot[$0].taken }
            let n = rockets(car, most: 12)
            step(3)
            let dropped = loot.filter { abs(r.loot[$0].pos.y - world.groundHeight(at: r.loot[$0].pos + float3(0, 0.4, 0), radius: 0.05) - 0.05) < 0.1 }
            check("a boxcar takes three or four, and the loot in it ends on the ground", n.map { (3...4).contains($0) } ?? false && dropped.count == loot.count,
                  "\(n.map(String.init) ?? "more than 12") rockets, health \(Int(Game.health(of: pid(car), in: s))); \(dropped.count) of \(loot.count) things in it on the ground")
            let nextOK = cars.filter { $0 != car && abs(bounds($0).min.z - q.min.z) < 20 }.allSatisfy { !isDown($0) }
            check("the cars either side of it stand", nextOK)
        }

        // MARK: standing on one

        if let b = holds.first(where: { !isDown($0) }) {
            let q = bounds(b)
            put(me, mid(q), onto: q.max.y)
            step(0.5)
            let wasOn = me.pos.y > q.max.y - 0.3
            game.bringDown(b, [pid(b)], by: -1)
            step(2.5)
            check("whoever stood on a container drops when it breaks, and isn't hurt by it", wasOn && me.alive && me.health == 100 && me.pos.y < ground(me.pos) + 0.6,
                  String(format: "%.1f m up on it, now %.2f m above the ground, health %.0f", q.max.y - ground(mid(q)), me.pos.y - ground(me.pos), me.health))
        }

        // MARK: a mech walking through a ring of cover

        var walked = false
        for b in pieces where !walked && !isDown(b) {
            let q = bounds(b), c = mid(q)
            guard size(q).x < 5, size(q).z < 5, q.min.y < ground(c) + 0.3 else { continue }
            let near = pieces.filter { $0 != b && !isDown($0) && simd_distance_squared(mid(bounds($0)) * float3(1, 0, 1), c * float3(1, 0, 1)) < 81 }
            guard near.count >= 2 else { continue }
            for d in [float3(1, 0, 0), float3(-1, 0, 0), float3(0, 0, 1), float3(0, 0, -1)] where !walked {
                let from = c - d * 24, to = c + d * 20
                guard clear(from, to, half: 5) else { continue }
                walked = true
                if let sm = me.mechID.flatMap({ id in game.mechs.first { $0.id == id } }) { game.leaveMech(me, sm, ejected: false) }
                game.mechSerial += 1
                let yaw = atan2(-d.x, -d.z)
                let start = float3(from.x, game.mechGround(float3(from.x, ground(from) + 3, from.z)), from.z)
                let walker = Mech(id: game.mechSerial, owner: me.id, squad: me.squad, at: start, yaw: yaw, kind: .anvil)
                walker.features = .all
                walker.dropT = 0
                walker.health = walker.spec.maxHealth
                game.mechs.append(walker)
                put(me, start)
                game.boardMech(me, walker)
                step(walker.spec.embarkTime + 0.2)
                walker.pos = start
                walker.vel = .zero
                walker.yaw = yaw
                walker.legYaw = yaw
                var walk = UserCmd(yaw: yaw, pitch: 0)
                walk.forward = 1
                var path: [float3] = []
                for _ in 0..<Int(14 / dt) {
                    tick(walk)
                    path.append(walker.pos)
                    if simd_dot(walker.pos - to, d) > 0 { break }
                }
                let went = simd_dot(walker.pos - start, d)
                let rad = walker.spec.radius
                let inWay = ([b] + near).filter { p in
                    let pq = bounds(p)
                    guard pq.min.y < walker.pos.y + walker.spec.hipHeight - 1 else { return false }
                    return path.contains { m in
                        let dx = Swift.max(pq.min.x - m.x, 0, m.x - pq.max.x), dz = Swift.max(pq.min.z - m.z, 0, m.z - pq.max.z)
                        return dx * dx + dz * dz < (rad - 0.3) * (rad - 0.3)
                    }
                }
                let smashed = inWay.filter(isDown)
                let aside = near.filter { p in !inWay.contains(p) && isDown(p) }
                check("a mech walking through a ring of cover smashes what it walks into, and keeps going",
                      !inWay.isEmpty && smashed.count == inWay.count && went > 36,
                      String(format: "%d of the %d pieces in its way smashed (%d beside it too), %.0f m walked, at (%.0f, %.0f)", smashed.count, inWay.count, aside.count, went, c.x, c.z))
                game.leaveMech(me, walker, ejected: false)
                game.mechs.removeAll { $0 === walker }
            }
        }
        if !walked { check("a ring of cover with clear ground either side for a mech to walk through", false) }

        // MARK: things a mech walks over stay what they were, in pieces

        // With a SEEKER in the match (it is what boulders lie about for). One of each kind of prop standing on its own,
        // and cover of each material: each walked over in turn, and what is left of it looked at as it bursts and when
        // it has settled.
        do {
            var seen: [String: Int] = [:]
            var walkOver: [(b: Int32, what: String)] = []
            for b in pieces where !isDown(b) && s.lights.light(ofBuilding: b) == nil {
                let q = bounds(b), c = mid(q)
                // (Where a mech has room to stand.)
                guard q.min.x <= q.max.x, !game.mechBlocked(float3(c.x, ground(c), c.z)), abs(game.mechGround(float3(c.x, ground(c) + 3, c.z)) - ground(c)) < 1, q.min.y < ground(c) + 0.3, LevelGround.unevenness(world, c, reach: 5) < 1.5 else { continue }
                let alone = city.partSolids[pid(b)] == nil
                let what = alone ? (s.riderProps[pid(b)] ?? []).first.map { city.propModels[Int(city.props[Int($0)].model)] } : String(describing: s.material(pid(b)))
                guard let what, seen[what, default: 0] < 2 else { continue }
                seen[what, default: 0] += 1
                walkOver.append((b, what))
            }
            var stood: [String] = [], boulders: [String] = [], foreign: [String] = [], tooBig: [String] = [], alike: [String] = [], empty: [String] = []
            var settled = 0, off: [String] = [], moving = 0
            for (b, what) in walkOver where !isDown(b) {
                let id = pid(b), q = bounds(b), c = mid(q)
                game.collapse.debris.removeAll()
                game.collapse.lumps.removeAll()
                // (However long this takes: nothing is smashed once a match is over.)
                r.phase = .live
                // (A new one each time: one left empty doesn't last.)
                game.mechSerial += 1
                let sk = Mech(id: game.mechSerial, owner: me.id, squad: me.squad, at: float3(c.x, game.mechGround(float3(c.x, ground(c) + 3, c.z)), c.z), yaw: 0, kind: .seeker)
                sk.dropT = 0
                sk.health = sk.spec.maxHealth
                game.mechs.append(sk)
                defer { game.mechs.removeAll { $0 === sk } }
                for _ in 0..<6 where !isDown(b) { tick() }
                guard isDown(b) else {
                    stood.append(String(format: "%@ (%.1f, %.1f to %.1f; mech %.1f, %.1f m off, the match %@)", what, ground(c), q.min.y, q.max.y, sk.pos.y, length(float2(sk.pos.x - c.x, sk.pos.z - c.z)), "\(r.phase)"))
                    continue
                }
                game.mechs.removeAll { $0 === sk }     // (Out of the way of what is left.)
                if !game.collapse.lumps.isEmpty { boulders.append(what) }
                // Its neighbours may have gone with it: only what this one was made of is its own.
                let near = pieces.filter { isDown($0) && Game.near(bounds($0), c, sk.spec.radius + 4) }
                var mats = Set<PieceSound>(), own = Set<Int32>()
                for n in near {
                    mats.insert(PieceSound(s.material(pid(n))))
                    for i in s.boxes(of: n, in: city)[pid(n)] ?? [] { mats.insert(PieceSound(city.boxes[Int(i)].mat)) }
                    own.formUnion(s.riderProps[pid(n)] ?? [])
                }
                let most = near.map { length(size(bounds($0))) }.max() ?? length(size(q))
                let bits = game.collapse.debris
                if bits.isEmpty && !CityModel.scanned.keys.contains(what) { empty.append(what) }
                for d in bits {
                    if d.prop >= 0 {
                        if !own.contains(d.prop) { foreign.append(what) }
                    } else {
                        let out = PieceSound(CityMat(rawValue: UInt8(d.info & 0xFF)) ?? .concrete), core = PieceSound(CityMat(rawValue: UInt8(d.core & 0xFF)) ?? .concrete)
                        if !mats.contains(out) || core != out { foreign.append(what) }
                    }
                    if length(d.half) * 2 * d.scale > most * 1.15 + 0.05 { tooBig.append(what) }
                }
                let cut = bits.filter { $0.prop < 0 && !$0.fine }
                if cut.count > 5 {
                    // (The most there are of any one shape and size.)
                    var same: [String: Int] = [:]
                    for d in cut { same["\(SIMD3<Int32>(d.half * 500)) \(d.shape) \(d.variant)", default: 0] += 1 }
                    let most = same.values.max() ?? 0
                    if cut.contains(where: { $0.shape == .box }) || most > Swift.max(4, cut.count / 8) { alike.append("\(what) (\(most) the same of \(cut.count))") }
                }
                step(6)
                for d in game.collapse.debris {
                    guard d.rest > 0 else { moving += 1; continue }
                    // Its lowest point, against the ground right under that point.
                    var low = float3(0, .greatestFiniteMagnitude, 0)
                    let h = d.half * d.scale
                    let points = d.shape == .prop || d.shape == .box
                        ? (0..<8).map { float3($0 & 1 == 0 ? -1 : 1, $0 & 2 == 0 ? -1 : 1, $0 & 4 == 0 ? -1 : 1) } : BrokenShape.shape(d.shape, d.variant).points
                    for p in points {
                        let w = d.pos + d.rot.act(p * h)
                        if w.y < low.y { low = w }
                    }
                    let gap = low.y - world.groundHeight(at: low + float3(0, 0.3, 0), radius: 0)
                    settled += 1
                    if gap > 0.04 || gap < -0.12 { off.append(String(format: "%@ %.2f", what, gap)) }
                }
            }
            func some(_ l: [String]) -> String { l.isEmpty ? "" : ": " + Set(l).sorted().prefix(40).joined(separator: ", ") }
            print("    walked over by a SEEKER: \(walkOver.count) kinds; left standing \(stood.count)\(some(stood)); with nothing to show \(empty.count)\(some(empty))")
            check("a SEEKER walking over a thing leaves no boulder where it was", walkOver.count > 15 && stood.isEmpty && boulders.isEmpty,
                  "\(boulders.count) of \(walkOver.count) did\(some(boulders))")
            check("what is left of it is of itself, inside and out: its own model, or what it was made of", foreign.isEmpty && empty.isEmpty, "\(foreign.count) bits aren't\(some(foreign))")
            check("no bit of it is bigger than it was", tooBig.isEmpty, "\(tooBig.count) are\(some(tooBig))")
            check("it breaks unevenly, not into boxes all alike", alike.isEmpty, some(alike))
            check("and its pieces come to rest on the ground, not over it or sunk in it", settled > 100 && off.count * 33 < settled && moving * 50 < settled,
                  "\(off.count) of \(settled) are off\(some(off)); \(moving) still moving")
        }

        // A boxcar standing: a mech neither stands on it nor is stopped by it, on any Mac (it smashes it, on the host).
        if let car = cars.first(where: { !isDown($0) }) {
            let q = bounds(car), c = mid(q)
            let tagged = (map.city?.partSolids[pid(car)] ?? []).allSatisfy { world.solidTags[Int($0)] == SolidTag.piece }
            let onIt = game.mechGround(float3(c.x, ground(c) + 1, c.z)) - ground(c)
            check("a mech goes through a boxcar as if it weren't there, the same on every Mac, and smashes it",
                  tagged && onIt < 0.5 && !game.mechBlocked(float3(c.x, ground(c), c.z)),
                  String(format: "its solids a piece's %@, the mech's ground %.2f m above the land", "\(tagged)", onIt))
        }

        // MARK: another Mac, someone joining part way, and a new match

        step(2)
        let sent = events.compactMap { e -> BuildingDown? in
            if case let .buildingDown(b) = e { return b }
            return nil
        }
        let hostDown = downNow()
        let hostGone = world.damage.current.gone
        let areas = world.damage.current.fallen.values.map(\.bounds)
        func nearSolids() -> [[Float]] {
            var seen = Set<Int>()
            var out: [[Float]] = []
            for a in areas {
                world.eachSolidIndex(x0: a.min.x, x1: a.max.x, z0: a.min.z, z1: a.max.z) { i in
                    guard seen.insert(i).inserted else { return }
                    let q = world.solids[i]
                    guard q.min.y > -1e4, q.overlaps(a) else { return }
                    out.append([q.min.x, q.min.y, q.min.z, q.max.x, q.max.y, q.max.z])
                }
            }
            return out.sorted { $0.lexicographicallyPrecedes($1) }
        }
        let hostNear = nearSolids()
        let records = game.collapseRecords
        let pieceCount = Set(sent.map(\.building)).count
        game.resetDestruction()
        step(0.1)
        check("a new match puts every piece back", DestructionTest.solidsHash(world) == pristine && world.solids.count == solidCount
              && world.damage.current.isEmpty && game.collapse.heapSolids.isEmpty)
        for e in sent {
            game.applyBuildingDownEvent(e)
            step(0.05)
        }
        step(3)
        check("another Mac told of each break as it came ends up with the same world",
              !sent.isEmpty && downNow() == hostDown && world.damage.current.gone == hostGone && nearSolids() == hostNear,
              "\(sent.count) breaks of \(pieceCount) pieces, \(hostGone.count) props gone with them, \(hostNear.count) boxes round them")
        game.resetDestruction()
        var got: [BuildingDown] = []
        for p in LootSyncPacket.parts(matchId: 1, seq: 5, items: [], buildings: records) {
            var rd = ByteReader(p.encode())
            if rd.header() == .lootSync, let q = LootSyncPacket(&rd) { got += q.buildings }
        }
        game.applyCollapseRecords(got)
        check("someone joining part way is sent what has broken and ends up with the same world",
              downNow() == hostDown && world.damage.current.gone == hostGone && nearSolids() == hostNear,
              "\(records.count) records in \(records.reduce(0) { $0 + 6 + $1.down.count }) bytes")
        game.resetDestruction()
        check("and a new match puts it all back again", DestructionTest.solidsHash(world) == pristine && world.solids.count == solidCount && world.damage.current.isEmpty)

        print(failures == 0 ? "ALL PIECES CHECKS PASSED" : "\(failures) FAILED")
        return failures == 0
    }
}
