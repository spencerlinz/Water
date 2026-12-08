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
        var kinds = [Int](repeating: 0, count: 8)
        for p in s.parts { kinds[Int(p.kind.rawValue)] += 1 }
        let tg = Date()
        var orphans = 0
        for b in s.buildings.indices { orphans += s.graph(Int32(b)).orphans.count }
        let graphTime = Date().timeIntervalSince(tg)
        let tallOnes = s.buildings.indices.filter { s.buildings[$0].storeys >= 2 && s.buildings[$0].bounds.min.x <= s.buildings[$0].bounds.max.x }.map { Int32($0) }
        let kindList = (0..<8).compactMap { k in PartKind(rawValue: UInt8(k)).map { "\(kinds[k]) \($0.name)" } }.joined(separator: ", ")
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
        check("whoever is under it is crushed", !victim.alive || victim.kit.downed, String(format: "health %.0f", victim.health))
        let riderTop = world.damage.current.fallen[b2].flatMap { Game.rubbleTop($0.field, at: rider.pos, below: rider.pos.y + 0.5) }
        check("whoever stood on it rides it down, hurt, onto the rubble and not into it",
              rider.alive && !rider.kit.downed && rider.health < 100 && rider.pos.y < riderFrom - 2 && !world.overlaps(body(rider.pos))
                && riderTop.map { rider.pos.y >= $0 - 0.05 } ?? true,
              String(format: "health %.0f, %.1f m down, %.2f m above the floor, rubble top %@", rider.health, riderFrom - rider.pos.y, rider.pos.y - base2,
                     riderTop.map { String(format: "%.2f", $0 - base2) } ?? "none there"))
        check("and whoever is beside it is left alone", bystander.alive && bystander.health == 100)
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
                guard abs(g - bd.base) < 1.5, !game.mechBlocked(float3(at.x, g, at.z), m.spec) else { continue }
                tried += 1
                m.pos = float3(at.x, g, at.z)
                m.vel = .zero
                m.yaw = atan2(o.x, o.z)
                let target = c - o * (half + 30)
                for _ in 0..<30 { tick(aimAt(target)) }
                let tr = game.sylvaraTrace(m, game.pose(of: m))
                if tr.pierced.count == Mech.sniperWalls, tr.wall != nil,
                   tr.pierced.allSatisfy({ game.planHole(at: $0.position, normal: $0.normal, kind: WallHole.laser) != nil }) {
                    shot = (target, tr.pierced)
                    break aim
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
            while t < Mech.chargeTime + 0.4 {
                tick(aimAt(sh.target))
                t += dt
            }
            let holes = Array(world.damage.current.holes.dropFirst(holesBefore))
            let each = sh.pierced.allSatisfy { h in holes.contains { length($0.center - h.position) < 1.2 } }
            check("SYLVARA's shot burns through three walls, a hole in each, and the fourth stops it",
                  each && holes.count >= Mech.sniperWalls && !game.collapse.hurt.isEmpty,
                  String(format: "%d holes, walls %@ m away; %d parts of buildings hurt", holes.count,
                         sh.pierced.map { String(format: "%.0f", $0.t) }.joined(separator: ", "), game.collapse.hurt.count))
        } else {
            check("a building to shoot SYLVARA's laser through", false, "\(tried) tried")
        }
        game.resetDestruction()

        print(failures == 0 ? "ALL COLLAPSE CHECKS PASSED" : "\(failures) FAILED")
        return failures == 0
    }
}
