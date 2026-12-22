import Foundation
import simd

/// `--collapse-test`: buildings coming down on Big Austin, headless (`GameCollapse.swift`, `Structure.swift`,
/// `CollapseHeap.swift`). A stage of one crosses the network whole, and what has come down goes to someone joining part
/// way. A ground-floor pier the wall over it is bridged across comes down alone. Breaking a stretch of ground-floor
/// piers brings down what rested on them and nothing else: it groans first, then falls, and what is gone no longer
/// collides or stops a bullet. Breaking every ground-floor wall of a building brings down everything above, crushing
/// whoever is under it, carrying whoever is on it down onto the rubble, and leaving whoever is beside it alone; the
/// heap it leaves is drawn, met by bullets, solid and walked on, and a bot gets across it. Another Mac told each stage,
/// and someone joining part way sent the catch-up, end up with the same world, and a new match puts it all back. And
/// SYLVARA's shot burns through three walls, a hole in each, and no more.
enum CollapseTest {
    static func run() -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { failures += 1 }
        }
        let dt: Float = 1 / 60

        // MARK: the network (it needs no map)

        do {
            let locals: [UInt16] = [0, 1, 7, 8, 63, 64, 200, 1023]
            let bits = BuildingDown.bits(locals)
            check("parts go a bit each, and come back the same", BuildingDown.locals(bits) == locals && bits.count == 128, "\(bits.count) bytes up to part 1023")
            let e = BuildingDown(building: 1234, down: bits, doomed: BuildingDown.bits([2, 3, 300]))
            var w = ByteWriter(kind: .snapshot)
            let head = w.count
            NetEvent.buildingDown(e).encode(&w)
            let tag = w.data[w.data.startIndex + head]
            var r = ByteReader(w.data)
            _ = (r.u32(), r.u8(), r.u8())
            check("a stage of a building coming down crosses the network whole, as event 42", NetEvent(&r) == .buildingDown(e) && r.remaining == 0 && tag == 42,
                  "\(w.count - head) bytes")
            var many: [BuildingDown] = []
            for k in 0..<60 {
                let top = UInt16(40 + k * 7)
                let locals: [UInt16] = (0..<top).filter { $0 % 3 != 1 }
                many.append(BuildingDown(building: UInt16(k * 3 + 1), down: BuildingDown.bits(locals), doomed: []))
            }
            let parts = LootSyncPacket.parts(matchId: 9, seq: 77, items: [], buildings: many)
            var back: [BuildingDown] = []
            var biggest = 0
            var whole = true
            for p in parts {
                let data = p.encode()
                biggest = Swift.max(biggest, data.count)
                var rd = ByteReader(data)
                guard rd.header() == .lootSync, let q = LootSyncPacket(&rd) else {
                    whole = false
                    continue
                }
                back += q.buildings
            }
            check("what has come down goes to someone joining part way with the loot, each part one datagram",
                  whole && back == many && biggest <= NetConfig.maxPacket, "\(parts.count) parts, largest \(biggest) bytes")
        }

        // MARK: Austin

        let t0 = Date()
        let map = GameMap(id: .austin)
        let game = Game(map: map)
        simRandom.state = 21
        game.setupRoyale(player: CharacterRoster.fallback, players: 40, seed: 17)
        print(String(format: "Austin ready in %.1f s", Date().timeIntervalSince(t0)))
        guard let r = game.royale, let city = map.city, let s = city.structure else {
            check("Austin has a battle royale, a city, and buildings made of parts", false)
            return false
        }
        // Bullets meet what is drawn once it is ready: wait for it.
        let waitStart = Date()
        while map.world.shots == nil && Date().timeIntervalSince(waitStart) < 90 { Thread.sleep(forTimeInterval: 0.05) }
        check("the shot scene is ready", map.world.shots != nil, String(format: "%.1f s", Date().timeIntervalSince(waitStart)))
        let world = map.world
        let pristine = DestructionTest.solidsHash(world)
        let solidCount = world.solids.count

        func real(_ id: UInt32) -> Bool {
            let q = s.bounds(id)
            return q.min.x <= q.max.x
        }
        func building(_ b: Int32) -> StructureBuilding { s.buildings[Int(b)] }
        let kindCount = Int(PartKind.piece.rawValue) + 1
        var kinds = [Int](repeating: 0, count: kindCount)
        for p in s.parts { kinds[Int(p.kind.rawValue)] += 1 }
        let tg = Date()
        var orphans = 0
        for b in s.buildings.indices { orphans += s.graph(Int32(b)).orphans.count }
        let graphTime = Date().timeIntervalSince(tg)
        let tallOnes = s.buildings.indices.filter { !s.buildings[$0].tower && s.buildings[$0].storeys >= 2 && s.buildings[$0].bounds.min.x <= s.buildings[$0].bounds.max.x }
            .map { Int32($0) }
        let kindList = (0..<kindCount).compactMap { k in PartKind(rawValue: UInt8(k)).map { "\(kinds[k]) \($0.name)" } }.joined(separator: ", ")
        check("Austin's buildings are made of parts, and what holds each up is worked out quickly",
              tallOnes.count > 20 && kinds[Int(PartKind.pier.rawValue)] > 500 && kinds[Int(PartKind.slab.rawValue)] > 100 && graphTime < 2,
              String(format: "%d buildings (%d of two storeys or more): %@; every building's in %.2f s, %d parts nothing was found holding up",
                     s.buildings.count, tallOnes.count, kindList, graphTime, orphans))

        var events: [NetEvent] = []
        game.onNetEvent = { events.append($0) }
        func sentStages() -> [BuildingDown] {
            events.compactMap { e -> BuildingDown? in
                if case let .buildingDown(b) = e { return b }
                return nil
            }
        }
        let fighters = game.soldiers.filter { !$0.npc }
        for f in fighters where f.kit.aboard { game.leaveShip(f, r) }
        r.phase = .live
        for f in game.soldiers where f.npc { f.alive = false }
        let me = game.player!
        me.brain = nil
        // A squadmate bot kept back for the rubble, three others to be caught (or not) by a building coming down, and
        // everyone else well out of the way.
        let mate = fighters.first { $0 !== me && $0.squad == me.squad && $0.brain != nil }
        let mateBrain = mate?.brain
        let others = fighters.filter { $0 !== me && $0 !== mate }
        for f in fighters where f !== me {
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
        // Those parked out of the way aren't burnt by the ring, which would end the match.
        func tick(_ cmd: UserCmd? = nil) {
            r.damage = 0
            game.update(dt: dt, playerCmd: cmd ?? UserCmd(yaw: me.yaw, pitch: me.pitch))
        }
        func step(_ seconds: Float) {
            for _ in 0..<Int((seconds / dt).rounded()) { tick() }
        }
        func downNow() -> PartBits { world.damage.current.down }
        func fallen() -> Set<UInt32> {
            var out = Set<UInt32>()
            for f in world.damage.current.fallen.values { out.formUnion(f.parts) }
            return out
        }
        func buried(_ i: Int32) -> Bool { world.solids[Int(i)].min.y < -1e4 }
        func flat(_ v: float3) -> float2 { float2(v.x, v.z) }
        func body(_ p: float3) -> AABB { AABB(min: p + float3(-0.3, 0.3, -0.3), max: p + float3(0.3, 1.75, 0.3)) }
        func kindsOf(_ ids: [UInt32]) -> String {
            var n: [PartKind: Int] = [:]
            for id in ids { n[s.info(id).kind, default: 0] += 1 }
            return n.sorted { $0.key.rawValue < $1.key.rawValue }.map { "\($0.value) \($0.key.name)" }.joined(separator: ", ")
        }
        /// Every collision box near `areas` still there, sorted: two worlds alike have the same.
        func nearSolids(_ areas: [AABB]) -> [[Float]] {
            var seen = Set<Int>()
            var out: [[Float]] = []
            for a in areas {
                world.eachSolidIndex(x0: a.min.x, x1: a.max.x, z0: a.min.z, z1: a.max.z) { i in
                    guard seen.insert(i).inserted else { return }
                    let q = world.solids[i]
                    guard q.min.y > -1e4, q.overlaps(a) else { return }
                    out.append([q.min.x, q.min.y, q.min.z, q.max.x, q.max.y, q.max.z, Float(world.solidTags[i])])
                }
            }
            return out.sorted { $0.lexicographicallyPrecedes($1) }
        }
        func liveCount() -> Int { world.solids.reduce(0) { $0 + ($1.min.y > -1e4 ? 1 : 0) } }

        // MARK: one pier, and a stretch of them

        // A ground-floor pier along a side, away from the corners, whose neighbours bridge the wall over it; and the
        // first run of one to three that leaves only wall with nothing under it (no floor, so nothing is crushed).
        var alone: (b: Int32, pier: UInt32)?
        var stretch: (b: Int32, broken: [UInt32], held: [UInt32])?
        search: for b in tallOnes {
            let bd = building(b), g = s.graph(b)
            for side in UInt8(0)..<4 {
                let alongX = side < 2
                let piers = bd.parts.filter { id in
                    let p = s.info(id)
                    return p.kind == .pier && p.storey == 0 && p.side == side && real(id)
                }.sorted { alongX ? s.bounds($0).min.x < s.bounds($1).min.x : s.bounds($0).min.z < s.bounds($1).min.z }
                for k in 1...3 where piers.count - k > 1 {
                    for i in 1..<(piers.count - k) {
                        let run = Array(piers[i..<(i + k)])
                        let set = Set(run)
                        let loose = g.unsupported(down: { set.contains($0) })
                        if k == 1 && loose.isEmpty && alone == nil { alone = (b, run[0]) }
                        if stretch == nil && !loose.isEmpty && loose.allSatisfy({ s.info($0).kind.isWall }) { stretch = (b, run, loose) }
                        if alone != nil && stretch != nil { break search }
                    }
                }
            }
        }
        if let a = alone {
            game.bringDown(a.b, [a.pier], by: -1)
            step(Game.groanTime + 2.5)
            let fell = fallen()
            check("a ground-floor pier whose neighbours bridge the wall over it comes down alone",
                  fell == [a.pier] && game.collapse.stages.isEmpty && game.collapse.doomed.isEmpty, "\(fell.count) parts down")
            game.resetDestruction()
        } else {
            check("a ground-floor pier whose neighbours bridge the wall over it", false, "none found")
        }
        guard let st = stretch else {
            check("a stretch of ground-floor piers with wall resting on it", false, "none found")
            return false
        }
        let bd1 = building(st.b)
        let expected1 = Set(st.broken).union(st.held)
        // Before: a ray from outside at the middle of each part above meets it.
        var rays: [(from: float3, dir: float3)] = []
        for id in st.held {
            let p = s.info(id), q = s.bounds(id)
            guard p.side < 4, let face = FacadeFace(rawValue: p.side) else { continue }
            let from = (q.min + q.max) * 0.5 + face.out * 3
            if let h = world.shotCast(origin: from, dir: -face.out, maxT: 6), h.t > 2.4, h.t < 3.2 { rays.append((from, -face.out)) }
        }
        let hadSolids = expected1.filter { !(city.partSolids[$0] ?? []).isEmpty }
        events.removeAll()
        let tb = Date()
        game.bringDown(st.b, st.broken, by: -1)
        let bringTime = Date().timeIntervalSince(tb)
        let first = sentStages()
        check("broken, the piers come down at once; what rested on them is lined up to follow, groaning",
              fallen() == Set(st.broken) && st.held.allSatisfy { game.collapse.doomed.contains($0) && !downNow().contains($0) } && !game.collapse.groans.isEmpty,
              String(format: "%d piers broken, %d parts over them (%@); %.1f ms", st.broken.count, st.held.count, kindsOf(st.held), bringTime * 1000))
        check("and the others are told both at once, in one small event",
              first.count == 1 && first.first.map { BuildingDown.locals($0.down) == st.broken.map { s.local($0) }.sorted()
                && Set(BuildingDown.locals($0.doomed)) == Set(st.held.map { s.local($0) }) } ?? false,
              "\(first.count) sent, \(first.first.map { 6 + $0.down.count + $0.doomed.count } ?? 0) bytes")
        step(Game.groanTime - 0.1)
        let stillUp = st.held.allSatisfy { !downNow().contains($0) }
        step(0.2)
        let fellThen = st.held.allSatisfy { downNow().contains($0) }
        check("it groans for \(Game.groanTime) s, then falls", stillUp && fellThen)
        step(4)
        let final1 = fallen()
        check("breaking the supports brings down what rested on them, and nothing else",
              final1 == expected1 && downNow().count == expected1.count && Set(world.damage.current.fallen.keys) == [st.b]
                && game.collapse.stages.isEmpty && game.collapse.doomed.isEmpty,
              "\(final1.count) down of \(expected1.count) expected, \(world.damage.current.fallen.count) buildings touched")
        let othersKept = bd1.parts.filter { !expected1.contains($0) }.allSatisfy { id in (city.partSolids[id] ?? []).allSatisfy { !buried($0) } }
        check("what came down no longer collides, and the rest of the building still does",
              !hadSolids.isEmpty && hadSolids.allSatisfy { id in city.partSolids[id]!.allSatisfy(buried) } && othersKept,
              "\(hadSolids.count) parts' boxes gone")
        let through = rays.filter { ray in
            guard let h = world.shotCast(origin: ray.from, dir: ray.dir, maxT: 6) else { return true }
            return h.t > 3.2
        }.count
        check("and bullets pass where it was", !rays.isEmpty && through == rays.count, "\(through) of \(rays.count) shots")

        // MARK: a whole building

        // Two storeys or more, well away from the first, with a floor over the ground floor to stand under, a top floor
        // to stand on, and a way across it from open ground to open ground.
        func crossings(_ b: Int32) -> [(from: float3, to: float3)] {
            let bd = building(b)
            let c = float3((bd.x0 + bd.x1) * 0.5, bd.base, (bd.z0 + bd.z1) * 0.5)
            var out: [(from: float3, to: float3)] = []
            for d in [float3(1, 0, 0), float3(-1, 0, 0), float3(0, 0, 1), float3(0, 0, -1)] {
                let half = abs(d.x) > 0 ? (bd.x1 - bd.x0) * 0.5 : (bd.z1 - bd.z0) * 0.5
                func standable(_ p: float3) -> float3? {
                    let g = world.groundHeight(at: float3(p.x, bd.base + 2.5, p.z), radius: 0.3)
                    let q = float3(p.x, g, p.z)
                    guard abs(g - bd.base) < 1.2, !world.overlaps(body(q)), r.nav?.passable(q) ?? true else { return nil }
                    return q
                }
                if let a = standable(c - d * (half + 7)), let z = standable(c + d * (half + 7)) { out.append((a, z)) }
            }
            return out
        }
        func under(_ b: Int32) -> float3? {
            // Under the biggest bay of the first floor: what comes down on whoever is there is heaviest.
            let bays = building(b).parts.filter { s.info($0).kind == .slab && s.info($0).storey == 0 && real($0) }.sorted { s.volume($0) > s.volume($1) }
            for id in bays {
                let q = s.bounds(id)
                let mid = (q.min + q.max) * 0.5
                let g = world.groundHeight(at: float3(mid.x, q.min.y - 0.1, mid.z), radius: 0.2)
                let p = float3(mid.x, g, mid.z)
                if q.min.y - g > 2, !world.overlaps(body(p)) { return p }
            }
            return nil
        }
        func onTop(_ b: Int32) -> float3? {
            let slabs = building(b).parts.filter { s.info($0).kind == .slab && real($0) }.sorted { s.bounds($0).max.y > s.bounds($1).max.y }
            for id in slabs {
                let q = s.bounds(id)
                let p = float3((q.min.x + q.max.x) * 0.5, q.max.y, (q.min.z + q.max.z) * 0.5)
                if s.info(id).storey >= 1, !world.overlaps(body(p)) { return p }
            }
            return nil
        }
        let farFrom = float2((bd1.x0 + bd1.x1) * 0.5, (bd1.z0 + bd1.z1) * 0.5)
        var whole: (b: Int32, under: float3, top: float3, ways: [(from: float3, to: float3)])?
        for b in tallOnes where b != st.b && whole == nil {
            let bd = building(b)
            guard length(float2((bd.x0 + bd.x1) * 0.5, (bd.z0 + bd.z1) * 0.5) - farFrom) > 60, let u = under(b), let t = onTop(b) else { continue }
            let ways = crossings(b)
            if !ways.isEmpty { whole = (b, u, t, ways) }
        }
        guard let wb = whole, others.count >= 3 else {
            check("a building to bring down whole, with room round it", false, "none found")
            return false
        }
        let b2 = wb.b, bd2 = building(b2), g2 = s.graph(b2)
        let base2 = bd2.base
        let walls2 = bd2.parts.filter { s.info($0).kind.isWall && s.info($0).storey == 0 && real($0) }
        let wallSet = Set(walls2)
        let expected2 = wallSet.union(g2.unsupported(down: { wallSet.contains($0) }))
        let above = bd2.parts.filter { $0 != bd2.foundation && real($0) && s.bounds($0).min.y >= base2 + bd2.fh - 0.6 }
        let (victim, rider, bystander) = (others[0], others[1], others[2])
        put(victim, wb.under, onto: wb.under.y)
        put(rider, wb.top, onto: wb.top.y)
        // Beside it, beyond where its walls fall.
        let side2 = wb.ways[0].from
        let out2 = normalize(float3(side2.x - (bd2.x0 + bd2.x1) * 0.5, 0, side2.z - (bd2.z0 + bd2.z1) * 0.5))
        put(bystander, side2 + out2 * 4)
        put(me, side2 + out2 * 25)
        step(0.3)
        let riderFrom = rider.pos.y
        events.removeAll()
        game.bringDown(b2, walls2, by: -1)
        step(Game.groanTime + 0.3)
        let fellBy = fallen().intersection(Set(bd2.parts))
        step(5)
        let final2 = fallen().intersection(Set(bd2.parts))
        let missing = above.filter { !final2.contains($0) }
        check("breaking every ground-floor wall of a building brings down all above, and nothing else",
              final2 == expected2 && missing.isEmpty && !downNow().contains(bd2.foundation) && Set(world.damage.current.fallen.keys) == [st.b, b2],
              "\(walls2.count) walls broken, \(final2.count) parts down (\(kindsOf(Array(final2)))), \(fellBy.count) of them \(Game.groanTime + 0.3) s in; \(missing.count) above left standing (\(kindsOf(missing)))")
        check("whoever is under it takes 80 damage, once", victim.alive && !victim.kit.downed && abs(victim.health - (100 - Game.collapseHit)) < 0.01,
              String(format: "health %.0f", victim.health))
        let riderTop = world.damage.current.fallen[b2].flatMap { Game.rubbleTop($0.field, at: rider.pos, below: rider.pos.y + 0.5) }
        check("whoever stood on it rides it down, hurt, onto the rubble and not into it",
              rider.alive && !rider.kit.downed && rider.health < 100 && rider.pos.y < riderFrom - 2 && !world.overlaps(body(rider.pos))
                && riderTop.map { rider.pos.y >= $0 - 0.05 } ?? true,
              String(format: "health %.0f, %.1f m down, %.2f m above the floor, rubble top %@", rider.health, riderFrom - rider.pos.y, rider.pos.y - base2,
                     riderTop.map { String(format: "%.2f", $0 - base2) } ?? "none there"))
        check("and whoever is beside it is left alone", bystander.alive && bystander.health == 100)
        // A building coming down on someone does 80 damage (their shield first), and none again for 5 s.
        do {
            let v = bystander
            v.kit.shield = 50
            v.collapseHitAt = -100
            game.hitByCollapse(v, Game.collapseHit, from: v.pos, by: nil)
            let first = (v.health, v.kit.shield)
            step(Game.collapseGrace - 1)
            game.hitByCollapse(v, Game.collapseHit, from: v.pos, by: nil)
            let again = v.health
            step(1.1)
            v.health = 100
            game.hitByCollapse(v, Game.collapseHit, from: v.pos, by: nil)
            check("a building coming down on someone does 80 damage, their shield first, and can't again for 5 s",
                  first.0 == 100 - (Game.collapseHit - 50) && first.1 == 0 && again == first.0 && v.health == 100 - Game.collapseHit,
                  String(format: "health %.0f and shield %.0f from 100 and 50; %.0f after a second 4 s on; %.0f from 100 once 5 s are up", first.0, first.1, again, v.health))
            put(v, v.pos)
        }
        let stages2 = sentStages()
        let biggestStage = stages2.map { 6 + $0.down.count + $0.doomed.count }.max() ?? 0
        check("each stage goes to the others as one small event, the last with all of it down",
              !stages2.isEmpty && biggestStage < 200 && stages2.last.map { Set(BuildingDown.locals($0.down)) == Set(final2.map { s.local($0) }) && $0.doomed.isEmpty } ?? false,
              "\(stages2.count) stages, the biggest \(biggestStage) bytes")

        // The heap.
        let f2 = world.damage.current.fallen[b2]
        let heapBoxes = game.collapse.heapSolids[b2] ?? []
        check("a heap of rubble is left where it fell, drawn and solid",
              (f2.map { !$0.heap.vertices.isEmpty && !$0.field.isEmpty } ?? false) && !heapBoxes.isEmpty
                && heapBoxes.allSatisfy { world.solidTags[$0] == SolidTag.rubble && !buried(Int32($0)) },
              "\(heapBoxes.count) boxes, \(f2?.heap.vertices.count ?? 0) vertices")
        var peak: float3?, steepest: Float = 0, cells = 0
        if let f = f2?.field {
            for l in f.layers {
                for k in 0..<(f.nx * f.nz) where !l.floor[k].isNaN {
                    let i = k % f.nx, j = k / f.nx
                    if l.top[k] > l.floor[k] + 0.05 { cells += 1 }
                    if l.top[k] - l.floor[k] > (peak.map { $0.y - base2 } ?? 0.3) {
                        peak = float3(f.x0 + (Float(i) + 0.5) * HeapField.cell, l.top[k], f.z0 + (Float(j) + 0.5) * HeapField.cell)
                    }
                    // From one cell of rubble to the next (where it meets a wall still standing, or a kerb, it is the
                    // wall or the kerb that is steep).
                    func rubble(_ c: Int) -> Bool { !l.floor[c].isNaN && l.top[c] > l.floor[c] + 0.02 }
                    guard rubble(k) else { continue }
                    if i + 1 < f.nx, rubble(k + 1) { steepest = Swift.max(steepest, abs(l.top[k + 1] - l.top[k])) }
                    if j + 1 < f.nz, rubble(k + f.nx) { steepest = Swift.max(steepest, abs(l.top[k + f.nx] - l.top[k])) }
                }
            }
        }
        if let p = peak {
            let shot = world.shotCast(origin: p + float3(0.05, 3, 0.03), dir: float3(0, -1, 0), maxT: 6)
            let ground = world.groundHeight(at: p + float3(0, 1.5, 0), radius: 0.3)
            check("bullets meet the heap, and it is stood on, at its highest",
                  shot.map { abs((p.y + 3) - $0.t - p.y) < 0.4 } ?? false && abs(ground - p.y) < 0.45,
                  String(format: "%.2f m high; a shot down meets it %.2f m off, the feet %.2f m off", p.y - base2,
                         shot.map { (p.y + 3 - $0.t) - p.y } ?? 99, ground - p.y))
        } else {
            check("bullets meet the heap, and it is stood on, at its highest", false, "no heap")
        }
        check("and it can be walked up and over: no step from rubble to rubble a soldier can't take", cells > 20 && steepest <= HeapField.maxStep + 0.01,
              String(format: "%d cells of rubble, the steepest step %.2f m", cells, steepest))
        check("bots' map of the way round has it open", peak.map { r.nav?.passable($0) ?? false } ?? false)
        let near2 = nearSolids([Game.fallenBounds(bd2)])
        let th = Date()
        game.rebuildHeap(b2, dust: false)
        let heapTime = Date().timeIntervalSince(th)
        check("made again from what is down, the heap is the same", nearSolids([Game.fallenBounds(bd2)]) == near2,
              String(format: "%.1f ms with the bots' map round it brought up to date", heapTime * 1000))

        // MARK: bots get across it

        if let bot = mate, let brain = mateBrain {
            var results: [String] = []
            var allReached = true, stuck = 0
            for way in wb.ways.prefix(2) {
                put(bot, way.from)
                bot.brain = brain
                brain.reset()
                let back = normalize(flat(way.from - way.to))
                put(me, way.from + float3(back.x, 0, back.y) * 3)
                game.comms.following[bot.id] = nil
                let stuck0 = game.statsStuckEvents
                var t: Float = 0, over: Float = -9, lastPing: Float = -9
                while t < 45 {
                    if game.comms.following[bot.id] == nil {
                        if length(flat(bot.pos - way.to)) < 5 { break }
                        if t - lastPing > 1 {
                            lastPing = t
                            _ = game.requestPing(PingRequest(kind: .going, pos: way.to + float3(0, 0.1, 0)), by: me)
                        }
                    }
                    tick()
                    t += dt
                    if bot.pos.x > bd2.x0 && bot.pos.x < bd2.x1 && bot.pos.z > bd2.z0 && bot.pos.z < bd2.z1 { over = Swift.max(over, bot.pos.y - base2) }
                }
                let reached = length(flat(bot.pos - way.to)) < 5 && bot.alive
                allReached = allReached && reached
                stuck += game.statsStuckEvents - stuck0
                results.append(String(format: "%@ in %.1f s, %@", reached ? "across" : "not across", t,
                                      over > -9 ? String(format: "up to %.1f m over the floor where it stood", over) : "round it"))
                bot.brain = nil
            }
            check("a bot sent across the rubble gets there, and isn't stuck on the way", allReached && stuck <= 1,
                  results.joined(separator: "; ") + ", stuck \(stuck) times")
        } else {
            check("a squadmate bot to send across the rubble", false)
        }

        // MARK: another Mac, someone joining part way, and a new match

        let hostDown = downNow()
        let areas = world.damage.current.fallen.values.map(\.bounds)
        let hostNear = nearSolids(areas)
        let hostLive = liveCount()
        let hostHeaps = world.damage.current.fallen.mapValues { $0.heap.vertices.count }
        let sent = sentStages()
        events.removeAll()
        // Every stage the host sent, both buildings.
        var all: [BuildingDown] = []
        do {
            // What was sent for the first building went before `events` was emptied for the second: the record of it
            // stands in for those.
            let rec = game.collapseRecords
            all = rec.filter { $0.building == UInt16(st.b) } + sent
        }
        let records = game.collapseRecords
        game.resetDestruction()
        step(0.1)
        check("a new match puts every part of every building back", DestructionTest.solidsHash(world) == pristine && world.solids.count == solidCount
              && world.damage.current.isEmpty && world.damage.current.fallen.isEmpty && game.collapse.debris.isEmpty && game.collapse.heapSolids.isEmpty)
        for e in all {
            game.applyBuildingDownEvent(e)
            step(0.05)
        }
        step(5)
        let replayHeaps = world.damage.current.fallen.mapValues { $0.heap.vertices.count }
        check("another Mac told each stage as it came ends up with the same world: the same parts down, the same rubble",
              downNow() == hostDown && nearSolids(areas) == hostNear && liveCount() == hostLive && replayHeaps == hostHeaps,
              "\(all.count) stages, \(downNow().count) parts down, \(hostNear.count) boxes round them")
        game.resetDestruction()
        var got: [BuildingDown] = []
        for p in LootSyncPacket.parts(matchId: 1, seq: 5, items: [], buildings: records) {
            var rd = ByteReader(p.encode())
            if rd.header() == .lootSync, let q = LootSyncPacket(&rd) { got += q.buildings }
        }
        let tl = Date()
        game.applyCollapseRecords(got)
        let lateTime = Date().timeIntervalSince(tl)
        let lateHeaps = world.damage.current.fallen.mapValues { $0.heap.vertices.count }
        check("someone joining part way is sent what has come down and ends up with the same world",
              downNow() == hostDown && nearSolids(areas) == hostNear && liveCount() == hostLive && lateHeaps == hostHeaps,
              String(format: "%d buildings in %d bytes, made in %.0f ms", records.count, records.reduce(0) { $0 + 6 + $1.down.count }, lateTime * 1000))
        game.resetDestruction()
        check("and a new match puts it all back again", DestructionTest.solidsHash(world) == pristine && world.solids.count == solidCount && world.damage.current.isEmpty)

        // MARK: a mech's rocket at a brick pier

        // One is enough to bring a stretch of brick down (`Game.structureBlast`): the hole it blows goes with the pier,
        // its broken edge where the pier stood taken away with it.
        do {
            var aim: (id: UInt32, at: float3, n: float3)?
            for b in tallOnes where aim == nil {
                for id in building(b).parts where aim == nil {
                    let p = s.info(id)
                    guard p.kind == .pier, p.storey == 0, p.side < 4, s.material(id) == .brick, real(id), let face = FacadeFace(rawValue: p.side) else { continue }
                    let q = s.bounds(id)
                    let n = face.out
                    let wide = abs(n.x) > 0.5 ? q.max.z - q.min.z : q.max.x - q.min.x
                    guard wide > 0.8 else { continue }
                    var at = (q.min + q.max) * 0.5
                    at.y = q.min.y + 1.2
                    at += n * ((abs(n.x) > 0.5 ? q.max.x - q.min.x : q.max.z - q.min.z) * 0.5)
                    guard let h = world.shotCast(origin: at + n * 8, dir: -n, maxT: 9), abs(h.t - 8) < 0.3, dot(h.normal, n) > 0.7 else { continue }
                    aim = (id, at, n)
                }
            }
            if let a = aim {
                let holes0 = world.damage.current.holes.count
                game.projectiles.append(Projectile(kind: .mechRocket, pos: a.at + a.n * 8, vel: -a.n * Mech.rocketSpeed, shooter: me.id, mech: -1, life: 3))
                step(Game.groanTime + 3)
                let st = world.damage.current
                let q = s.bounds(a.id)
                let inner = AABB(min: q.min + float3(0.06, 0.06, 0.06), max: q.max - float3(0.06, 0.06, 0.06))
                var left = 0
                for m in st.meshes {
                    var i = 0
                    while i + 2 < m.vertices.count {
                        let v = m.vertices[i], u = m.vertices[i + 1], w = m.vertices[i + 2]
                        let mid = float3(v.px + u.px + w.px, v.py + u.py + w.py, v.pz + u.pz + w.pz) / 3
                        if inner.contains(mid) { left += 1 }
                        i += 3
                    }
                }
                check("a mech's rocket at a brick pier blows a hole and brings the pier down, the hole's broken edge there going with it",
                      st.holes.count == holes0 + 1 && st.down.contains(a.id) && left == 0,
                      "\(st.holes.count - holes0) holes, \(fallen().count) parts down, \(left) triangles of broken edge left where the pier was")
            } else {
                check("a brick pier to fire a mech's rocket at", false)
            }
            game.resetDestruction()
        }

        // MARK: towers

        // The towers downtown are built in sections a few storeys high and ten metres or so across, each standing on the
        // one under it or carried by those either side; a level with too few of its sections left gives way under all
        // that is over it.
        let towers = s.buildings.indices.filter { s.buildings[$0].tower && s.buildings[$0].bounds.min.x <= s.buildings[$0].bounds.max.x }.map { Int32($0) }
        func blocks(_ b: Int32, level: Int? = nil) -> [UInt32] {
            building(b).parts.filter { s.info($0).kind == .block && real($0) && (level == nil || Int(s.info($0).storey) == level!) }
        }
        func height(_ b: Int32) -> Float { building(b).roofTop - building(b).base }
        let sectionCount = towers.reduce(0) { $0 + blocks($1).count }
        let tallest = towers.max { height($0) < height($1) }
        check("the towers are built in sections, each a few storeys high and ten metres or so across",
              towers.count >= 12 && sectionCount > towers.count * 10 && towers.allSatisfy { s.graph($0).orphans.isEmpty },
              String(format: "%d towers, %d sections; the tallest %.0f m in %d", towers.count, sectionCount, tallest.map { height($0) } ?? 0,
                     tallest.map { blocks($0).count } ?? 0))
        // Big enough across for a section with one either side of it, out of the way of the others tested.
        let wide = towers.filter { blocks($0, level: 0).count >= 6 }.sorted { height($0) > height($1) }
        func heapStats(_ f: HeapField, over base: Float) -> (steepest: Float, out: Float, top: Float) {
            var steepest: Float = 0, top: Float = 0
            for l in f.layers {
                for k in 0..<(f.nx * f.nz) where !l.floor[k].isNaN {
                    func rubble(_ c: Int) -> Bool { !l.floor[c].isNaN && l.top[c] > l.floor[c] + 0.02 }
                    guard rubble(k) else { continue }
                    top = Swift.max(top, l.top[k] - base)
                    let i = k % f.nx, j = k / f.nx
                    if i + 1 < f.nx, rubble(k + 1) { steepest = Swift.max(steepest, abs(l.top[k + 1] - l.top[k])) }
                    if j + 1 < f.nz, rubble(k + f.nx) { steepest = Swift.max(steepest, abs(l.top[k + f.nx] - l.top[k])) }
                }
            }
            return (steepest, 0, top)
        }
        if let tb = wide.first(where: { $0 != tallest }) ?? wide.first {
            let bd = building(tb), g = s.graph(tb)
            let ground = blocks(tb, level: 0)
            let all = Set(blocks(tb))
            let fallTime = (2 * height(tb) / 9.8).squareRoot() + 2
            // One at the foot with one either side: the one over it is carried across, and it alone comes down.
            if let mid = ground.first(where: { id in s.info(id).side < 4 && g.unsupported(down: { $0 == id }).isEmpty }) {
                game.bringDown(tb, [mid], by: -1)
                step(Game.groanTime + 1.5)
                let gone = fallen().intersection(all)
                check("a section at a tower's foot with sections either side comes down alone", gone == [mid], "\(gone.count) down")
                game.resetDestruction()
            } else {
                check("a section at a tower's foot with sections either side of it", false)
            }
            // One at a corner: nothing carries what is over it, and the corner comes down floor by floor; the rest stands.
            if let corner = ground.first(where: { id in !g.unsupported(down: { $0 == id }).isEmpty }) {
                let column = Set([corner] + g.unsupported(down: { $0 == corner }))
                game.bringDown(tb, [corner], by: -1)
                step(Game.groanTime + fallTime)
                let gone = fallen().intersection(all)
                check("a section at a tower's corner brings down the corner over it, and the rest stands",
                      gone == column && gone.count < all.count / 2, "\(gone.count) of \(all.count) sections down")
                game.resetDestruction()
            } else {
                check("a section at a tower's corner", false)
            }
            // Over two fifths of the sections at its foot: it gives way, and all of it comes down into a heap that spreads
            // wide round it, burying whoever is beside it and a mech there too.
            let take = Int((Float(ground.count) * (1 - SupportGraph.towerHold)).rounded(.down)) + 1
            let buried = others[0]
            // Open street a few metres out from its walls: one side for whoever is beside it, another for a mech.
            func besideIt(_ out: Float, mech: Bool, not taken: UInt8? = nil) -> (p: float3, side: UInt8)? {
                let c = float3((bd.x0 + bd.x1) * 0.5, bd.base, (bd.z0 + bd.z1) * 0.5)
                for side in UInt8(0)..<4 where side != taken {
                    guard let face = FacadeFace(rawValue: side) else { continue }
                    let o = face.out
                    let half = abs(o.x) > 0.5 ? (bd.x1 - bd.x0) * 0.5 : (bd.z1 - bd.z0) * 0.5
                    let at = c + o * (half + out)
                    if mech {
                        let g = game.mechGround(float3(at.x, bd.base + 3, at.z))
                        if abs(g - bd.base) < 2.5, !game.mechBlocked(float3(at.x, g, at.z), Mech.Kind.anvil.spec) { return (float3(at.x, g, at.z), side) }
                    } else {
                        let g = world.groundHeight(at: float3(at.x, bd.base + 2, at.z), radius: 0.3)
                        if abs(g - bd.base) < 0.8, !world.overlaps(body(float3(at.x, g, at.z))) { return (float3(at.x, g, at.z), side) }
                    }
                }
                return nil
            }
            let footAt = besideIt(5, mech: false)
            let mechAt = besideIt(Mech.Kind.anvil.spec.radius + 3, mech: true, not: footAt?.side)
            put(buried, footAt?.p ?? float3(5000, 0, 5000))
            game.mechSerial += 1
            let anvil = Mech(id: game.mechSerial, owner: -1, squad: buried.squad &+ 1, at: mechAt?.p ?? float3(5100, 0, 5100), yaw: 0, kind: .anvil)
            anvil.dropT = 0
            anvil.health = anvil.spec.maxHealth
            game.mechs.append(anvil)
            let mechBefore = anvil.health
            let t0 = Date()
            game.bringDown(tb, Array(ground.prefix(take)), by: -1)
            step(Game.groanTime + fallTime + 1)
            let took = Date().timeIntervalSince(t0)
            let gone = fallen().intersection(all)
            let f = world.damage.current.fallen[tb]
            let stats = f.map { heapStats($0.field, over: bd.base) }
            let reach = f.map { Swift.min(bd.x0 - $0.field.bounds.min.x, $0.field.bounds.max.x - bd.x1, bd.z0 - $0.field.bounds.min.z, $0.field.bounds.max.z - bd.z1) } ?? 0
            check(String(format: "%d of a tower's %d sections at its foot broken: it gives way, all of it, and nothing else", take, ground.count),
                  // (The mech beside it smashes what is out in the open where it stands.)
                  gone == all && !downNow().contains(bd.foundation) && Set(world.damage.current.fallen.keys.filter { !s.buildings[Int($0)].piece }) == [tb],
                  String(format: "%d of %d sections down, %.0f m tall, worked out in %.1f s", gone.count, all.count, height(tb), took))
            let heapBoxes = game.collapse.heapSolids[tb] ?? []
            check("its rubble spreads wide round it, and can be walked over",
                  reach > 12 && (stats?.steepest ?? 1) <= HeapField.maxStep + 0.01 && !heapBoxes.isEmpty,
                  String(format: "out %.0f m from its walls, up to %.1f m high, the steepest step %.2f m; %d boxes, %d vertices", reach, stats?.top ?? 0,
                         stats?.steepest ?? 0, heapBoxes.count, f?.heap.vertices.count ?? 0))
            let top = f.flatMap { Game.rubbleTop($0.field, at: buried.pos, below: buried.pos.y + 0.5) }
            check("whoever was beside it is buried, takes 80 damage, and ends up on top of the rubble; a mech there takes 80",
                  footAt != nil && mechAt != nil && buried.alive && abs(buried.health - (100 - Game.collapseHit)) < 0.01 && top.map { buried.pos.y >= $0 - 0.05 } ?? false
                    && abs(mechBefore - anvil.health - Game.collapseHit) < 0.01,
                  String(format: "health %.0f, %.1f m up on the rubble %.0f m out; the mech %.0f m out took %.0f and stands %.1f m up", buried.health,
                         buried.pos.y - bd.base, Float(5), Mech.Kind.anvil.spec.radius + 3, mechBefore - anvil.health, anvil.pos.y - bd.base))
            // On the heap's slope, jumping where it rises ahead climbs up onto it, faster than walking up it.
            do {
                var spot: (p: float3, yaw: Float, top: Float)?
                if let fl = f?.field {
                    search: for k in stride(from: 0, to: fl.nx * fl.nz, by: 7) {
                        let p = float3(fl.x0 + (Float(k % fl.nx) + 0.5) * HeapField.cell, 0, fl.z0 + (Float(k / fl.nx) + 0.5) * HeapField.cell)
                        guard let t0 = Game.rubbleTop(fl, at: p, below: bd.base + 1), t0 > bd.base + 0.5 else { continue }
                        let feet = world.groundHeight(at: float3(p.x, t0 + 1, p.z), radius: 0.3)
                        guard abs(feet - t0) < 0.45, !world.overlaps(body(float3(p.x, feet + 0.02, p.z))) else { continue }
                        for a in 0..<4 {
                            let yaw = Float(a) * .pi / 2
                            let fwd = float3(-sin(yaw), 0, -cos(yaw))
                            if let t = Game.rubbleTop(fl, at: p + fwd * 2, below: bd.base + 1), t > feet + 0.6,
                               Game.rubbleTop(fl, at: p + fwd * 1.2, below: bd.base + 1) != nil {
                                spot = (float3(p.x, feet, p.z), yaw, t)
                                break search
                            }
                        }
                    }
                }
                if let sp = spot, let v = Optional(others[1]) {
                    put(v, sp.p, onto: sp.p.y)
                    v.yaw = sp.yaw
                    step(0.2)
                    var jumpCmd = UserCmd(yaw: v.yaw, pitch: 0)
                    jumpCmd.jump = true
                    let from = v.pos.y
                    game.move(v, cmd: jumpCmd, dt: dt)
                    for _ in 0..<60 { game.move(v, cmd: UserCmd(yaw: v.yaw, pitch: 0), dt: dt) }
                    check("jumping at the foot of the rubble puts you up on it",
                          v.pos.y > from + 0.6 && v.onGround && !world.overlaps(body(v.pos)),
                          String(format: "%.1f m up (the rubble %.1f m up just ahead)", v.pos.y - from, sp.top - from))
                } else {
                    check("a place at the foot of the rubble, higher than a step just ahead", false)
                }
            }
            // A mech walks up the heap from the street on top of it, its feet on the rubble all the way, not wading
            // into it.
            if let fl = f?.field {
                let c = float3((bd.x0 + bd.x1) * 0.5, bd.base, (bd.z0 + bd.z1) * 0.5)
                var start: (p: float3, o: float3)?
                for side in UInt8(0)..<4 where side != mechAt?.side {
                    guard let face = FacadeFace(rawValue: side) else { continue }
                    let o = face.out
                    let half = abs(o.x) > 0.5 ? (bd.x1 - bd.x0) * 0.5 : (bd.z1 - bd.z0) * 0.5
                    var out = half + 2
                    while out < half + 90, Game.rubbleTop(fl, at: c + o * out, below: bd.base + 80) != nil { out += 1 }
                    let at = c + o * (out + 8)
                    let g = game.mechGround(float3(at.x, bd.base + 3, at.z))
                    if abs(g - bd.base) < 1.5, !game.mechBlocked(float3(at.x, g, at.z), Mech.Kind.anvil.spec) {
                        start = (float3(at.x, g, at.z), o)
                        break
                    }
                }
                if let st = start {
                    if let sm = me.mechID.flatMap({ id in game.mechs.first { $0.id == id } }) { game.leaveMech(me, sm, ejected: false) }
                    game.mechSerial += 1
                    let walker = Mech(id: game.mechSerial, owner: me.id, squad: me.squad, at: me.pos, yaw: atan2(st.o.x, st.o.z), kind: .anvil)
                    walker.features = .all
                    walker.dropT = 0
                    walker.health = walker.spec.maxHealth
                    game.mechs.append(walker)
                    put(me, me.pos)
                    game.boardMech(me, walker)
                    step(walker.spec.embarkTime + 0.2)
                    walker.pos = st.p
                    walker.vel = .zero
                    walker.yaw = atan2(st.o.x, st.o.z)
                    walker.legYaw = walker.yaw
                    var walk = UserCmd(yaw: walker.yaw, pitch: 0)
                    walk.forward = 1
                    var deepest: Float = 0, highest: Float = 0, onHeap = 0
                    for _ in 0..<Int(14 / dt) {
                        tick(walk)
                        let top = Game.rubbleTop(fl, at: walker.pos, below: walker.pos.y + Mech.height)
                        if let t = top, t > bd.base + 0.3 {
                            onHeap += 1
                            deepest = Swift.max(deepest, t - walker.pos.y)
                        }
                        highest = Swift.max(highest, walker.pos.y - bd.base)
                        if length(flat(walker.pos - c)) < 12 { break }
                    }
                    let went = length(flat(walker.pos - st.p))
                    check("a mech walks up onto the rubble, on top of it, not into it",
                          onHeap > 30 && deepest < 0.6 && highest > 5 && went > 20,
                          String(format: "%.0f m walked, up to %.1f m up, at most %.2f m into it", went, highest, deepest))
                    game.leaveMech(me, walker, ejected: false)
                    game.mechs.removeAll { $0 === walker }
                } else {
                    check("open street for a mech beside the heap", false)
                }
            }
            game.mechs.removeAll { $0 === anvil }
            game.resetDestruction()
            // Mech rockets at its foot, one section after another: what it takes to bring a tower down.
            var rockets = 0
            let feet = ground.filter { s.info($0).side < 4 }.sorted { (s.info($0).side, s.bounds($0).min.x + s.bounds($0).min.z) < (s.info($1).side, s.bounds($1).min.x + s.bounds($1).min.z) }
            let topOnes = Set(blocks(tb).filter { s.bounds($0).max.y >= bd.roofTop - 0.5 })
            shoot: for id in feet {
                guard let face = FacadeFace(rawValue: s.info(id).side) else { continue }
                let n = face.out, r = s.bounds(id)
                var at = (r.min + r.max) * 0.5
                at.y = r.min.y + 1.5
                at += n * ((abs(n.x) > 0.5 ? r.max.x - r.min.x : r.max.z - r.min.z) * 0.5)
                guard let h = world.shotCast(origin: at + n * 8, dir: -n, maxT: 9), abs(h.t - 8) < 0.4 else { continue }
                while !downNow().contains(id) && !game.collapse.doomed.contains(id) && rockets < 60 {
                    game.projectiles.append(Projectile(kind: .mechRocket, pos: at + n * 8, vel: -n * Mech.rocketSpeed, shooter: me.id, mech: -1, life: 3))
                    rockets += 1
                    step(0.4)
                    if topOnes.contains(where: { downNow().contains($0) || game.collapse.doomed.contains($0) }) { break shoot }
                }
            }
            step(Game.groanTime + fallTime)
            let down2 = fallen().intersection(all)
            check("a tower comes down under a mech's rockets at its foot", down2 == all && rockets <= 24,
                  "\(rockets) rockets, \(down2.count) of \(all.count) sections down")
            game.resetDestruction()
        } else {
            check("a tower three sections across to bring down", false, "none of \(towers.count)")
        }

        // MARK: SYLVARA's shot

        game.mechSerial += 1
        let m = Mech(id: game.mechSerial, owner: me.id, squad: me.squad, at: me.pos, yaw: 0, kind: .sylvara)
        m.features = .all
        m.health = m.spec.maxHealth
        m.dropT = 0
        game.mechs.append(m)
        put(me, me.pos)
        game.boardMech(me, m)
        step(m.spec.embarkTime + 0.2)
        func aimAt(_ point: float3) -> UserCmd {
            let a = Mech.aim(at: point, from: m, yaw: m.yaw)
            return UserCmd(yaw: a.yaw, pitch: a.pitch)
        }
        // From open ground in front of a building, through it and on: three walls on the way, and a fourth that stops it.
        var shot: (target: float3, pierced: [RayHit])?
        var tried = 0
        aim: for b in tallOnes {
            let bd = building(b)
            let c = float3((bd.x0 + bd.x1) * 0.5, bd.base + bd.fh * 1.5, (bd.z0 + bd.z1) * 0.5)
            for side in UInt8(0)..<4 {
                guard let face = FacadeFace(rawValue: side) else { continue }
                let o = face.out
                let half = abs(o.x) > 0.5 ? (bd.x1 - bd.x0) * 0.5 : (bd.z1 - bd.z0) * 0.5
                let at = c + o * (half + 18)
                let g = game.mechGround(float3(at.x, bd.base + 3, at.z))
                guard abs(g - bd.base) < 0.8, LevelGround.unevenness(world, at, reach: 20) < 1.5, !game.mechBlocked(float3(at.x, g, at.z), m.spec) else { continue }
                tried += 1
                m.pos = float3(at.x, g, at.z)
                m.vel = .zero
                m.yaw = atan2(o.x, o.z)
                let target = c - o * (half + 30)
                for _ in 0..<30 { tick(aimAt(target)) }
                // Traced from where the rifle will be when it fires: up at its shoulder, not carried low (`SylvaraCarry.swift`).
                m.states.rifleUp = 1
                let tr = game.sylvaraTrace(m, game.pose(of: m))
                if tr.pierced.count == Mech.sniperWalls, tr.wall != nil,
                   tr.pierced.allSatisfy({ game.planHole(at: $0.position, normal: $0.normal, kind: WallHole.laser) != nil }) {
                    // (With a metre to spare: it comes a little off the line as it fires.)
                    let sure = [float3(0, 1, 0), float3(0, -1, 0), float3(o.z, 0, o.x), -float3(o.z, 0, o.x)].allSatisfy { off in
                        for _ in 0..<10 { tick(aimAt(target + off)) }
                        m.states.rifleUp = 1
                        return game.sylvaraTrace(m, game.pose(of: m)).pierced.count == Mech.sniperWalls
                    }
                    for _ in 0..<10 { tick(aimAt(target)) }
                    if sure {
                        shot = (target, tr.pierced)
                        break aim
                    }
                }
                if tried > 80 { break aim }
            }
        }
        if let sh = shot {
            let holesBefore = world.damage.current.holes.count
            var fire = aimAt(sh.target)
            fire.fire = true
            tick(fire)
            var t: Float = dt
            // The line it fires down, as it fires (held on the same mark through the charge, it can still come a
            // fraction of a degree off the line first traced, and on a building's far side meet another wall).
            var fired = sh.pierced
            while t < Mech.chargeTime + 0.4 {
                let traced = game.sylvaraTrace(m, game.pose(of: m)).pierced, before = world.damage.current.holes.count
                tick(aimAt(sh.target))
                if world.damage.current.holes.count > before { fired = traced }
                t += dt
            }
            let holes = Array(world.damage.current.holes.dropFirst(holesBefore))
            let each = fired.count == Mech.sniperWalls && fired.allSatisfy { h in holes.contains { length($0.center - h.position) < 1.2 } }
            check("SYLVARA's shot burns through three walls, a hole in each, and the fourth stops it",
                  each && holes.count >= Mech.sniperWalls && !game.collapse.hurt.isEmpty,
                  String(format: "%d holes, walls %@ m away (holes %@ m from where it burnt through); %d parts of buildings hurt", holes.count,
                         fired.map { String(format: "%.0f", $0.t) }.joined(separator: ", "),
                         fired.map { h in String(format: "%.1f", holes.map { length($0.center - h.position) }.min() ?? -1) }.joined(separator: ", "),
                         game.collapse.hurt.count))
        } else {
            check("a building to shoot SYLVARA's laser through", false, "\(tried) tried")
        }
        game.resetDestruction()

        // MARK: a mech's smash and sword

        // Piloted up against a building's brick wall and facing it, an ANVIL's smash hurts it, and a few bring a stretch of
        // it down; so does the first mech's sword.
        if let sm = me.mechID.flatMap({ id in game.mechs.first { $0.id == id } }) { game.leaveMech(me, sm, ejected: false) }
        game.mechs.removeAll { $0 === m }
        for kind in [Mech.Kind.anvil, .standard] {
            let spec = kind.spec
            var wall: (id: UInt32, b: Int32, at: float3, n: float3)?
            for b in tallOnes where wall == nil {
                for id in building(b).parts where wall == nil {
                    let p = s.info(id)
                    guard p.kind == .pier, p.storey == 0, p.side < 4, s.material(id) == .brick, real(id), let face = FacadeFace(rawValue: p.side) else { continue }
                    let q = s.bounds(id), n = face.out
                    var at = (q.min + q.max) * 0.5
                    at += n * ((abs(n.x) > 0.5 ? q.max.x - q.min.x : q.max.z - q.min.z) * 0.5)
                    let spot = at + n * (spec.radius + 1.5)
                    let g = game.mechGround(float3(spot.x, q.min.y + 3, spot.z))
                    guard abs(g - q.min.y) < 0.8, !game.mechBlocked(float3(spot.x, g, spot.z), spec) else { continue }
                    wall = (id, b, at, n)
                }
            }
            let what = kind == .anvil ? "an ANVIL's smash" : "a mech's sword"
            guard let w = wall else {
                check("a brick wall for \(what)", false)
                continue
            }
            game.mechSerial += 1
            let a = Mech(id: game.mechSerial, owner: me.id, squad: me.squad, at: me.pos, yaw: atan2(w.n.x, w.n.z), kind: kind)
            a.features = .all
            a.dropT = 0
            a.health = spec.maxHealth
            game.mechs.append(a)
            put(me, me.pos)
            game.boardMech(me, a)
            step(spec.embarkTime + 0.2)
            // As close as it can stand.
            func standAt(_ d: Float) -> float3 {
                let p = w.at + w.n * d
                return float3(p.x, game.mechGround(float3(p.x, w.at.y + 3, p.z)), p.z)
            }
            var d: Float = spec.radius + 6
            while d > 0.5 && !game.mechBlocked(standAt(d - 0.2), spec) { d -= 0.2 }
            a.pos = standAt(d)
            a.vel = .zero
            a.yaw = atan2(w.n.x, w.n.z)
            // Squarely facing it, looking down at it. (Aimed at with the view, which pivots from over the right
            // shoulder, a point this close in front turns the mech side-on to the wall.)
            let to = w.at - Mech.viewPivot(of: a, yaw: a.yaw)
            let look = UserCmd(yaw: a.yaw, pitch: asin(simd_clamp(to.y / length(to), -1, 1)))
            for _ in 0..<30 { tick(look) }
            let parts = Set(building(w.b).parts)
            func hurtThere() -> Float { game.collapse.hurt.filter { parts.contains($0.key) }.values.reduce(0, +) }
            var blows = 0, first: Float = 0
            var seen = ""
            while blows < 8 && fallen().intersection(parts).isEmpty {
                var hit = look
                hit.melee = true
                tick(hit)
                for _ in 0..<Int(((a.swingLength + a.swingRest) / dt).rounded()) + 3 {
                    let before = a.swingT
                    tick(look)
                    // Where the blade or the fist is as the blow lands, against the wall's face (for the record).
                    if blows == 0 && seen.isEmpty && before < a.swingLands && a.swingT >= a.swingLands {
                        let p = game.pose(of: a)
                        let at = kind == .anvil ? a.smashPoint(p) : a.blade(p).tip
                        let face = dot(at - w.at, -w.n)
                        seen = String(format: "; as it lands, %@ %.1f m in past the wall's face, %.1f m up", kind == .anvil ? "the fists" : "the tip", face, at.y - a.pos.y)
                        if kind != .anvil, let cut = game.swordCut(a) {
                            seen += String(format: "; it cut into the wall %.1f m up", cut.y - a.pos.y)
                        }
                    }
                }
                blows += 1
                if blows == 1 { first = hurtThere() + Float(fallen().intersection(parts).count) * 1000 }
            }
            step(Game.groanTime + 1)
            let down = fallen().intersection(parts)
            check("piloted up against a brick wall, \(what) hurts it, and a few bring a stretch of it down", first > 0 && !down.isEmpty && blows <= 4,
                  String(format: "%.1f m from the wall; %.0f from the first, %d blows to bring down %d parts (%@)", d - spec.radius, Swift.min(first, 999), blows,
                         down.count, kindsOf(Array(down))) + seen)
            game.leaveMech(me, a, ejected: false)
            game.mechs.removeAll { $0 === a }
            game.resetDestruction()
        }

        // MARK: the overpass

        if let bi = s.buildings.indices.first(where: { s.buildings[$0].bridge }).map({ Int32($0) }) {
            game.resetDestruction()
            let bd = building(bi)
            let g = s.graph(bi)
            let spans = bd.parts.filter { s.info($0).kind == .deck && real($0) }
            let columns = bd.parts.filter { s.info($0).kind == .column && real($0) }
            let lowerSpans = spans.filter { s.info($0).storey == 0 }, upperSpans = spans.filter { s.info($0).storey == 1 }
            let held = spans.filter { !g.ways[Int($0 - g.first)].isEmpty }
            check("I-35's decks are a bridge: spans on rows of columns, each held up at both ends",
                  lowerSpans.count >= 20 && upperSpans.count >= 25 && columns.count >= 90 && held.count == spans.count && g.orphans.isEmpty,
                  "\(lowerSpans.count) spans of the lower deck and \(upperSpans.count) of the upper, \(columns.count) columns; \(held.count) of \(spans.count) spans held up, \(g.orphans.count) parts by nothing")
            func centre(_ id: UInt32) -> float3 {
                let q = s.bounds(id)
                return (q.min + q.max) * 0.5
            }
            /// The spans with an end on any of `cols`.
            func resting(on cols: [UInt32]) -> [UInt32] {
                spans.filter { sp in
                    let P = s.bounds(sp)
                    return cols.contains { c in
                        let Q = s.bounds(c)
                        return abs(Q.max.y - P.min.y) < 0.1 && Q.min.z <= P.max.z + 0.06 && Q.max.z >= P.min.z - 0.06 && Q.min.x <= P.max.x + 0.06
                            && Q.max.x >= P.min.x - 0.06
                    }
                }
            }
            func isCar(_ q: Int32) -> Bool {
                let name = city.propModels[Int(city.props[Int(q)].model)]
                return CarIndex.isCar(name) || name == "covered_car"
            }
            func carsOn(_ ids: [UInt32]) -> [Int32] { ids.flatMap { (s.riderProps[$0] ?? []).filter(isCar) } }
            // The rows with two columns under each deck, from the south end north.
            var byZ: [Int: [UInt32]] = [:]
            for c in columns { byZ[Int(centre(c).z.rounded()), default: []].append(c) }
            let rows = byZ.keys.sorted(by: >).compactMap { z -> (lower: [UInt32], upper: [UInt32])? in
                let cs = byZ[z]!
                let lo = cs.filter { s.info($0).storey == 0 }.sorted(), up = cs.filter { s.info($0).storey == 1 }.sorted()
                guard lo.count == 2, up.count == 2, resting(on: lo).count == 2 else { return nil }
                return (lo, up)
            }
            let ground: (float3) -> Float = { p in city.heightAt(p.x, p.z) }
            if rows.count >= 9 {
                // Rows well apart, in the middle: the one with the most cars parked on the lower spans resting on it.
                let middle = Array(rows[2..<(rows.count - 2)])
                let rowA = middle.max { carsOn(resting(on: $0.lower)).count < carsOn(resting(on: $1.lower)).count }!
                let ia = rows.firstIndex { $0.lower == rowA.lower }!
                let rowB = rows[ia >= rows.count / 2 ? ia - 4 : ia + 4]
                let lowA = resting(on: rowA.lower).filter { s.info($0).storey == 0 }
                let upA = resting(on: rowA.upper)
                let cars = carsOn(lowA)
                let navBefore = rowA.lower.map { c -> Bool in
                    let q = centre(c)
                    return r.nav?.passable(float3(q.x, ground(q), q.z)) ?? true
                }
                // Someone under a lower span, someone on the other one's road, someone on the upper deck over them.
                let a0 = s.bounds(lowA[0]), a1 = s.bounds(lowA[1])
                let mid0 = (a0.min + a0.max) * 0.5, mid1 = (a1.min + a1.max) * 0.5
                let under = others[0], rider = others[1], above = others[2]
                put(under, float3(566, 0, mid0.z), onto: ground(float3(566, 0, mid0.z)))
                put(rider, float3(550, 0, mid1.z), onto: a1.min.y + 1.43)
                put(above, float3(570, 0, mid1.z), onto: s.bounds(upA[0]).min.y + 1.43)
                put(me, float3(625, 0, mid0.z))
                step(0.5)
                // Mech rockets at the lower deck's columns at the row, from along the road under it.
                func rocketAt(_ col: UInt32, most: Int) -> Int {
                    let q = s.bounds(col)
                    let at = float3((q.min.x + q.max.x) * 0.5, q.min.y + (q.max.y - q.min.y) * 0.5, q.max.z + 8)
                    var n = 0
                    while !downNow().contains(col) && !game.collapse.doomed.contains(col) && n < most {
                        game.projectiles.append(Projectile(kind: .mechRocket, pos: at, vel: float3(0, 0, -Mech.rocketSpeed), shooter: me.id, mech: -1, life: 3))
                        n += 1
                        step(0.4)
                    }
                    return n
                }
                let first = rocketAt(rowA.lower[0], most: 40)
                step(Game.groanTime + 1)
                let afterOne = Set(lowA).intersection(fallen()).isEmpty && downNow().contains(rowA.lower[0])
                check("a mech's rockets bring down a column of the overpass, ten or so of them, and with its other column there the deck stays up",
                      afterOne && first >= 6 && first <= 16, "\(first) rockets (a tower's whole foot takes 24 or fewer)")
                let second = rocketAt(rowA.lower[1], most: 40)
                step(Game.groanTime + 4.5)
                let downA = fallen().intersection(Set(bd.parts))
                let expectA = Set(lowA + rowA.lower)
                check("with both columns there gone, the two spans of the lower deck resting on them come down, and nothing else",
                      downA == expectA, "\(second) more rockets; down: \(kindsOf(Array(downA)))")
                check("whoever is under it takes 80, whoever rode it down is hurt and lands on the rubble, whoever is on the deck above is left alone",
                      under.alive && abs(under.health - (100 - Game.collapseHit)) < 0.01 && rider.alive && rider.health < 100 && above.health == 100
                        && abs(above.pos.y - (s.bounds(upA[0]).min.y + 1.43)) < 0.2,
                      String(format: "under %.0f, rider %.0f at %.1f m over the ground, above %.0f", under.health, rider.health, rider.pos.y - ground(rider.pos), above.health))
                // The rubble: on the ground under where it was, low enough to walk over, nothing of it left up there.
                let f = world.damage.current.fallen[bi]
                var tops: [Float] = []
                var steepest: Float = 0
                if let fl = f?.field {
                    for sp in lowA {
                        let q = s.bounds(sp)
                        var z = q.min.z + 2
                        while z < q.max.z - 2 {
                            var x = q.min.x + 2
                            while x < q.max.x - 2 {
                                let p = float3(x, 0, z)
                                if let t = Game.rubbleTop(fl, at: p, below: q.min.y - 1) { tops.append(t - ground(p)) } else { tops.append(-1) }
                                x += 4
                            }
                            z += 4
                        }
                    }
                    for l in fl.layers {
                        for k in 0..<fl.nz {
                            for i in 0..<(fl.nx - 1) {
                                let c = k * fl.nx + i
                                if !l.floor[c].isNaN && !l.floor[c + 1].isNaN && l.top[c] > l.floor[c] + 0.02 && l.top[c + 1] > l.floor[c + 1] + 0.02 {
                                    steepest = Swift.max(steepest, abs(l.top[c] - l.top[c + 1]))
                                }
                            }
                        }
                    }
                }
                let leftUp = lowA.flatMap { sp -> [[Float]] in
                    var q = s.bounds(sp)
                    q.min.x += 0.5; q.max.x -= 0.5; q.min.z += 0.5; q.max.z -= 0.5
                    return nearSolids([q])
                }
                var who: [String] = []
                for sp in lowA {
                    var q = s.bounds(sp)
                    q.min.x += 0.5; q.max.x -= 0.5; q.min.z += 0.5; q.max.z -= 0.5
                    world.eachSolidIndex(x0: q.min.x, x1: q.max.x, z0: q.min.z, z1: q.max.z) { i in
                        let b = world.solids[i]
                        guard b.min.y > -1e4, b.overlaps(q), who.count < 4 else { return }
                        let owner = city.propSolids.first { $0.value.contains(Int32(i)) }?.key
                        let rides = owner.flatMap { o in s.riderProps.first { $0.value.contains(o) }?.key }
                        let st = world.damage.current
                        who.append("; solid \(i) tag \(world.solidTags[i]): prop " + (owner.map { o in
                            "\(o) \(city.propModels[Int(city.props[Int(o)].model)]) at y \(city.props[Int(o)].position.y), riding " + (rides.map { "\(s.info($0).kind.name) \($0)\(lowA.contains($0) ? " (down)" : "")" } ?? "nothing")
                                + ", gone \(st.gone.contains(o)), wrecked \(st.wrecks[o] != nil)"
                        } ?? "none"))
                    }
                }
                check("its rubble lies on the ground under where it was, a metre or so deep, and nothing of it is left up there",
                      !tops.isEmpty && tops.allSatisfy { $0 > 0.2 && $0 < 3.5 } && steepest <= HeapField.maxStep + 0.01 && leftUp.isEmpty,
                      String(format: "%d spots, %.1f to %.1f m deep; steepest step %.2f m; %d boxes left where it was", tops.count, tops.min() ?? 0, tops.max() ?? 0, steepest, leftUp.count)
                        + leftUp.prefix(2).map { b in String(format: " [%.1f..%.1f, %.1f..%.1f, %.1f..%.1f tag %.0f]", b[0], b[3], b[1], b[4], b[2], b[5], b[6]) }.joined()
                        + who.joined())
                let st = world.damage.current
                let lying = cars.filter { q in
                    guard let w = st.wrecks[q], !st.gone.contains(q) else { return false }
                    let p = city.props[Int(q)].position
                    return w.center.y < ground(p) + 3.5 && w.center.y > ground(p)
                }
                check("the cars parked on it come down with it and lie crushed on its rubble", lying.count == cars.count,
                      "\(lying.count) of \(cars.count)")
                let navAfter = rowA.lower.map { c -> Bool in
                    let q = centre(c)
                    return r.nav?.passable(float3(q.x, ground(q), q.z)) ?? false
                }
                check("bots' map of the way has it open where the columns stood", navAfter.allSatisfy { $0 },
                      "open before: \(navBefore), after: \(navAfter)")
                // A bot sent across under the overpass, over the rubble.
                let westZ = mid0.z, from = float3(518, 0, westZ), to = float3(602, 0, westZ)
                if let bot = mate, let brain = mateBrain {
                    put(bot, float3(from.x, 0, from.z))
                    bot.brain = brain
                    brain.reset()
                    put(me, float3(from.x - 3, 0, from.z))
                    game.comms.following[bot.id] = nil
                    let stuck0 = game.statsStuckEvents
                    var t: Float = 0, lastPing: Float = -9, over: Float = 0
                    let dest = float3(to.x, ground(to), to.z)
                    while t < 40 && length(flat(bot.pos - dest)) >= 5 {
                        if t - lastPing > 1 {
                            lastPing = t
                            _ = game.requestPing(PingRequest(kind: .going, pos: dest + float3(0, 0.1, 0)), by: me)
                        }
                        tick()
                        t += dt
                        if bot.pos.x > 541 && bot.pos.x < 579 { over = Swift.max(over, bot.pos.y - ground(bot.pos)) }
                    }
                    let across = length(flat(bot.pos - dest)) < 5 && bot.alive
                    check("a bot sent across under the overpass climbs over its rubble and gets there", across && game.statsStuckEvents - stuck0 <= 1,
                          String(format: "%@ in %.1f s, up to %.1f m over the ground, stuck %d times", across ? "across" : "not across", t, over, game.statsStuckEvents - stuck0))
                    bot.brain = nil
                    put(bot, float3(5000, 0, 5000))
                }
                // The upper deck coming down on the lower: the columns under it at another row.
                let upB = resting(on: rowB.upper).filter { s.info($0).storey == 1 }
                let lowB = resting(on: rowB.lower).filter { s.info($0).storey == 0 }
                let caught = others[3]
                let b0 = s.bounds(lowB[0])
                put(caught, float3(552, 0, (b0.min.z + b0.max.z) * 0.5), onto: b0.min.y + 1.43)
                put(me, float3(625, 0, (b0.min.z + b0.max.z) * 0.5))
                step(0.3)
                game.bringDown(bi, rowB.upper, by: me.id)
                step(Game.groanTime + Game.crushDelay.upperBound + 5)
                let downB = fallen().intersection(Set(bd.parts)).subtracting(downA)
                let expectB = Set(upB + lowB + rowB.upper)
                check("brought down, the upper deck lands on the lower deck under it, which gives way under it; its columns stand",
                      downB == expectB && !rowB.lower.contains(where: { downNow().contains($0) }),
                      "down: \(kindsOf(Array(downB))), of \(kindsOf(Array(expectB)))")
                check("and whoever was on the lower deck under it is caught by it", caught.alive && abs(caught.health - (100 - Game.collapseHit)) < 0.01,
                      String(format: "%.0f health", caught.health))
                // A mech walked across the rubble where both decks came down (it stands too tall to go under the upper one).
                if let fl = world.damage.current.fallen[bi]?.field {
                    let crossZ = (b0.min.z + b0.max.z) * 0.5, from = float3(518, 0, crossZ), to = float3(602, 0, crossZ)
                    if let sm = me.mechID.flatMap({ id in game.mechs.first { $0.id == id } }) { game.leaveMech(me, sm, ejected: false) }
                    game.mechSerial += 1
                    let start = float3(from.x - 6, game.mechGround(float3(from.x - 6, ground(from) + 3, from.z)), from.z)
                    // (Facing east: a mech's forward is -z turned by its yaw.)
                    let walker = Mech(id: game.mechSerial, owner: me.id, squad: me.squad, at: start, yaw: -.pi / 2, kind: .anvil)
                    walker.features = .all
                    walker.dropT = 0
                    walker.health = walker.spec.maxHealth
                    game.mechs.append(walker)
                    put(me, start)
                    game.boardMech(me, walker)
                    step(walker.spec.embarkTime + 0.2)
                    walker.pos = start
                    walker.vel = .zero
                    walker.yaw = -.pi / 2
                    walker.legYaw = walker.yaw
                    var walk = UserCmd(yaw: walker.yaw, pitch: 0)
                    walk.forward = 1
                    var deepest: Float = 0, onHeap = 0
                    for _ in 0..<Int(16 / dt) {
                        tick(walk)
                        if let t = Game.rubbleTop(fl, at: walker.pos, below: walker.pos.y + Mech.height), t > ground(walker.pos) + 0.3 {
                            onHeap += 1
                            deepest = Swift.max(deepest, t - walker.pos.y)
                        }
                        if walker.pos.x > to.x + 4 { break }
                    }
                    let went = walker.pos.x - start.x
                    check("a mech walks across the rubble where the overpass came down, on top of it, not into it", onHeap > 10 && deepest < 0.6 && went > 60,
                          String(format: "%.0f m walked, %d steps on the rubble, at most %.2f m into it", went, onHeap, deepest))
                    game.leaveMech(me, walker, ejected: false)
                    game.mechs.removeAll { $0 === walker }
                }
                // What a span itself takes: mech rockets at the middle of its underside.
                let rowC = rows[ia >= rows.count / 2 ? ia - 2 : ia + 2]
                let target = resting(on: rowC.lower).filter { s.info($0).storey == 0 && !downNow().contains($0) }.first { sp in
                    let q = s.bounds(sp)
                    return !resting(on: rowA.lower + rowB.lower).contains(sp) && q.max.z - q.min.z > 30
                }
                if let sp = target {
                    let q = s.bounds(sp)
                    let at = float3(552, ground(float3(552, 0, (q.min.z + q.max.z) * 0.5)) + 1.5, (q.min.z + q.max.z) * 0.5)
                    put(me, float3(625, 0, at.z))
                    var n = 0
                    while !downNow().contains(sp) && n < 80 {
                        game.projectiles.append(Projectile(kind: .mechRocket, pos: at, vel: float3(0, Mech.rocketSpeed, 0), shooter: me.id, mech: -1, life: 3))
                        n += 1
                        step(0.4)
                    }
                    step(Game.groanTime + 4.5)
                    let spanDown = downNow().contains(sp)
                    let upOver = resting(on: rowC.upper).filter { s.info($0).storey == 1 && s.bounds($0).min.z < q.max.z - 1 && s.bounds($0).max.z > q.min.z + 1 }
                    check("a span of deck itself comes down under mech rockets, but only after twenty or so: much harder than a building",
                          spanDown && n >= 15 && n <= 30 && !upOver.contains(where: { downNow().contains($0) }),
                          "\(n) rockets at its middle (a building's wall takes two, a tower's whole foot 24 or fewer); the deck over it \(upOver.contains(where: { downNow().contains($0) }) ? "came down too" : "stands")")
                } else {
                    check("a span of the lower deck to fire at", false)
                }
            } else {
                check("rows of columns under both decks of the overpass", false, "\(rows.count) found")
            }
            game.resetDestruction()
        } else {
            check("the overpass is a bridge that can come down", false, "no bridge in Austin")
        }

        // MARK: a house's pitched roof

        // Its roof comes down as a few big slabs that keep the slope's shape, fold in and lie flat: never a block of
        // pieces standing up over where the roof was. Alone, onto the house's top floor; and with the whole house.
        do {
            let houses = s.buildings.indices.filter { i in
                let b = s.buildings[i]
                return !b.tower && !b.piece && !b.bridge && b.storeys <= 2 && b.x1 - b.x0 < 18 && b.z1 - b.z0 < 18 && b.bounds.min.x <= b.bounds.max.x
                    && b.parts.contains { s.info($0).kind == .roof && real($0) }
            }.map { Int32($0) }
            /// Where the roof of house `b` was over a point, or nil off it.
            func roofline(_ b: Int32, _ p: float2) -> Float? {
                var best: Float?
                for id in building(b).parts where s.info(id).kind == .roof && real(id) {
                    let q = s.bounds(id)
                    guard p.x >= q.min.x - 0.05, p.x <= q.max.x + 0.05, p.y >= q.min.z - 0.05, p.y <= q.max.z + 0.05 else { continue }
                    let across = building(b).alongX ? (p.y - (q.min.z + q.max.z) * 0.5) / ((q.max.z - q.min.z) * 0.5)
                        : (p.x - (q.min.x + q.max.x) * 0.5) / ((q.max.x - q.min.x) * 0.5)
                    best = Swift.max(best ?? -.greatestFiniteMagnitude, q.min.y + (q.max.y - q.min.y) * Swift.max(0, 1 - abs(across)))
                }
                return best
            }
            func eaves(_ b: Int32) -> Float { building(b).base + Float(building(b).storeys) * building(b).fh }
            /// The pieces falling from house `b`, and how far the highest corner of any stands over the roof as it was, or
            /// over lying flat on its top floor (0.6 m over the eaves), whichever is higher.
            func mine(_ b: Int32) -> [DebrisChunk] {
                let bd = building(b)
                return game.collapse.debris.filter { $0.origin.x > bd.x0 - 1 && $0.origin.x < bd.x1 + 1 && $0.origin.z > bd.z0 - 1 && $0.origin.z < bd.z1 + 1 }
            }
            func above(_ b: Int32) -> Float {
                var worst: Float = -.greatestFiniteMagnitude
                for c in mine(b) {
                    let h = c.half * c.scale
                    for k in 0..<8 {
                        let p = c.pos + c.rot.act(float3(k & 1 == 0 ? -h.x : h.x, k & 2 == 0 ? -h.y : h.y, k & 4 == 0 ? -h.z : h.z))
                        worst = Swift.max(worst, p.y - Swift.max(roofline(b, flat(p)) ?? eaves(b), eaves(b) + 0.6))
                    }
                }
                return worst
            }
            func lean(_ c: DebrisChunk) -> Float { acos(Swift.min(1, abs(c.rot.act(float3(0, 1, 0)).y))) }
            if houses.count >= 2 {
                game.resetDestruction()
                game.collapse.debris.removeAll()
                // A roof alone.
                let hb = houses[houses.count / 3]
                let bd = building(hb)
                let roofs = bd.parts.filter { s.info($0).kind == .roof && real($0) }
                game.bringDown(hb, roofs, by: -1)
                let slabs = mine(hb)
                let area = slabs.map { 4 * $0.half.x * $0.half.z }.min() ?? 0
                check("a house's roof brought down alone breaks into a few big slabs, tiles up, just where its slopes were",
                      !slabs.isEmpty && slabs.allSatisfy { $0.slab } && slabs.count >= 2 * roofs.count && slabs.count <= 8 * roofs.count && area > 2,
                      String(format: "%d sections: %d pieces, the smallest %.1f m², all slabs: %@", roofs.count, slabs.count, area, slabs.allSatisfy { $0.slab } ? "yes" : "no"))
                var worst = above(hb)
                for _ in 0..<Int(2.5 / dt) {
                    tick()
                    worst = Swift.max(worst, above(hb))
                }
                let lying = mine(hb)
                let flatNow = lying.filter { lean($0) < 0.05 }.count
                let top = lying.map { $0.pos.y + $0.half.y }.max() ?? 0
                check("it folds in and lies flat on the top floor, never standing over where the roof was",
                      worst <= 0.05 && flatNow == lying.count && !lying.isEmpty && top <= eaves(hb) + 0.6,
                      String(format: "at most %.2f m over the roofline; %d of %d lying flat 2.5 s on, the highest at %.2f m over the eaves", worst, flatNow, lying.count,
                             top - eaves(hb)))
                // A whole house.
                let hw = houses[2 * houses.count / 3]
                let bw = building(hw)
                let wallsW = bw.parts.filter { s.info($0).kind.isWall && s.info($0).storey == 0 && real($0) }
                game.bringDown(hw, wallsW, by: -1)
                var worstW = above(hw)
                var slabsW = 0
                for _ in 0..<Int(7 / dt) {
                    tick()
                    worstW = Swift.max(worstW, above(hw))
                    slabsW = Swift.max(slabsW, mine(hw).filter { $0.slab }.count)
                }
                let heapTop = game.collapse.heapSolids[hw].map { $0.map { world.solids[$0].max.y }.max() ?? 0 } ?? 0
                check("a whole house coming down: its roof in slabs that never stand over where it was, and its rubble lies under its eaves",
                      worstW <= 0.05 && slabsW >= 4 && heapTop > bw.base && heapTop < eaves(hw) - 1,
                      String(format: "%d storeys: at most %.2f m over the roofline, %d slabs of roof; the heap's top %.1f m up, the eaves %.1f m", bw.storeys, worstW,
                             slabsW, heapTop - bw.base, eaves(hw) - bw.base))
                game.resetDestruction()
            } else {
                check("houses with pitched roofs", false, "\(houses.count) found")
            }
        }

        print(failures == 0 ? "ALL COLLAPSE CHECKS PASSED" : "\(failures) FAILED")
        return failures == 0
    }
}
