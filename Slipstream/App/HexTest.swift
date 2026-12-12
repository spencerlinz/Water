import Foundation
import QuartzCore
import simd

/// `--hex-test`: Mech Royale (`HexRoyale.swift`), headless. The board: 19 hexes over the playable square, each side
/// shared both ways. The plan: two outer hexes to each inner one, the inner ones to three that touch, each hex's
/// rings closing toward the side it is left by, the same plan worked out from the seed on a client. The walls: they
/// stop shots, sight, soldiers and the bots' paths, and a shot lights one up. Then a whole Mech Royale between 120 bots
/// on big Austin, quicker than in the game: nobody crosses a wall that stands, nearly everyone gets through each move
/// and is paid for it, the hexes left behind are bombed flat with nobody alive in them, nobody bombed out can be
/// bought back, and one squad wins.
enum HexTest {
    static func run() -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name)  \(detail)")
            if !ok { failures += 1 }
        }
        func f(_ v: Float, _ d: Int = 1) -> String { String(format: "%.\(d)f", v) }

        // MARK: the board, which needs no map
        print("== The board ==")
        let square = AABB(min: float3(-1900, 0, -1900), max: float3(1900, 0, 1900))
        let b = HexBoard(playable: square)
        check("19 hexes, 439 m to the corner on a 3.8 km square", b.centers.count == 19 && abs(b.size - 438.8) < 1, "size \(f(b.size))")
        var mutual = true, counts: [Int] = []
        for h in 0..<19 {
            for k in 0..<6 {
                let nb = b.neighbors[h][k]
                if nb >= 0 && b.neighbors[nb][(k + 3) % 6] != h { mutual = false }
            }
            counts.append(b.neighbors[h].filter { $0 >= 0 }.count)
        }
        check("every side is shared both ways", mutual)
        check("the centre and the inner six have six neighbours, the outer twelve three or four",
              counts[0...6].allSatisfy { $0 == 6 } && counts[7...].allSatisfy { $0 == 3 || $0 == 4 }, "\(counts)")
        check("each hex's centre is in it", (0..<19).allSatisfy { b.hex(at: b.centers[$0]) == $0 })
        let reach = b.centers.map { abs($0.x) + b.size }.max()!, reachZ = b.centers.map { abs($0.y) + b.inradius }.max()!
        check("the board fits the square", reach <= 1901 && reachZ <= 1901, "x \(f(reach)) z \(f(reachZ))")
        do {
            let side = b.side(between: 7, 1)!
            let n = HexBoard.normal(side)
            let inside = b.centers[7] + n * (b.inradius - 1), over = b.centers[7] + n * (b.inradius + 1)
            check("a step either side of a shared side is in one hex or the other", b.hex(at: inside) == 7 && b.hex(at: over) == 1)
            let o = float3(b.centers[7].x, 300, b.centers[7].y)
            let shut = b.wallCast(o, float3(n.x, 0, n.y), maxT: 2000) { _, _ in false }
            let through = b.wallCast(o, float3(n.x, 0, n.y), maxT: 2000) { x, y in Set([x, y]) == [7, 1] }
            check("a ray meets the wall at the side, or the far side of the next hex when that wall is down",
                  shut.map { abs($0.t - b.inradius) < 0.5 } == true && through.map { abs($0.t - 3 * b.inradius) < 0.5 } == true,
                  "\(shut.map { f($0.t) } ?? "-") / \(through.map { f($0.t) } ?? "-")")
            var p = float3(over.x, 0, over.y), v = float3(n.x, 0, n.y) * 9
            let pushed = b.keep(&p, &v, in: 7, radius: 0.3) { _, _ in false }
            check("someone over a wall is put back, and stops going into it",
                  b.contains(7, float2(p.x, p.z), margin: 0.29) && dot(float2(v.x, v.z), n) <= 0 && pushed > 1)
        }

        // MARK: plans, for many seeds
        print("== Where it ends, over 400 seeds ==")
        do {
            var trios = Set<[Int]>(), bad: [String] = [], firsts: [Int] = [], withCentre = 0
            for seed in UInt64(1)...400 {
                let p = HexPlan(board: b, seed: seed)
                trios.insert(p.trio)
                if p.trio.contains(0) { withCentre += 1 }
                firsts.append(p.first.count)
                let all = Set(p.first + p.second + p.trio + p.ruined)
                func touch(_ x: Int, _ y: Int) -> Bool { b.touch(x, y) }
                if !p.trio.allSatisfy({ x in p.trio.allSatisfy { $0 == x || touch(x, $0) } }) { bad.append("\(seed): three not touching") }
                if !p.first.allSatisfy({ p.second.contains(p.next[$0]) && touch($0, p.next[$0]) }) { bad.append("\(seed): a first hex with no way on") }
                if !p.second.allSatisfy({ p.trio.contains(p.next[$0]) && (p.next[$0] == $0 || touch($0, p.next[$0])) }) { bad.append("\(seed): a second hex with no way on") }
                if !Set(p.first).isDisjoint(with: p.second) || !Set(p.first).isDisjoint(with: p.trio) { bad.append("\(seed): a hex played twice") }
                if !p.second.allSatisfy({ s in p.first.contains { p.next[$0] == s } }) { bad.append("\(seed): a second hex nobody comes to") }
                if all.count != 19 { bad.append("\(seed): hexes left out") }
            }
            check("every plan has a way on from every hex to the final three", bad.isEmpty, bad.prefix(3).joined(separator: "; "))
            check("the end moves round the board, never in the middle", trios.count == 6 && withCentre == 0,
                  "\(trios.count) different final threes, \(withCentre) of 400 with the middle hex")
            check("everyone starts spread over eleven or twelve hexes", firsts.allSatisfy { $0 >= 11 }, "\(Set(firsts).sorted())")
        }

        // MARK: big Austin
        print("== On Big Austin ==")
        let t0 = Date()
        let map = GameMap(id: .austin)
        while map.city != nil && map.world.shots == nil { usleep(20_000) }
        let game = Game(map: map)
        game.playerAutopilot = true
        game.royaleHexes = true
        simRandom.state = 41
        game.setupRoyale(player: CharacterRoster.fallback, size: 3, players: HexRules.players, seed: 21)
        print(String(format: "Austin ready in %.1f s", Date().timeIntervalSince(t0)))
        guard let r = game.royale, let hx = r.hexes else {
            check("big Austin plays Mech Royale when asked", false)
            return false
        }
        do {
            let kept = game.lastHexTrio
            var last: [Int] = [], repeats = 0
            for k in 0..<60 {
                let s = game.freshHexSeed(UInt64(1000 + k * 7))
                let t = HexPlan.trio(b, seed: s)
                if t == last { repeats += 1 }
                last = t
                game.lastHexTrio = t
            }
            game.lastHexTrio = kept
            check("never the same final three twice running", repeats == 0, "\(repeats) repeats in 60 matches")
        }
        check("everyone in the match: always the most a match holds", game.soldiers.filter { !$0.npc }.count == HexRules.players,
              "\(game.soldiers.filter { !$0.npc }.count)")
        check("no ship: everyone falls from high over a hex played first or second", r.shipT >= 1 && game.soldiers.allSatisfy { !$0.kit.aboard }
              && game.soldiers.filter { !$0.npc }.allSatisfy { $0.pos.y > r.layout.dropHeight - 1 && (hx.isMember($0.kit.hex, stage: 0) || hx.isMember($0.kit.hex, stage: 1)) })
        let dropHexes = hx.members(0) + hx.members(1).filter { !hx.isMember($0, stage: 0) }
        let squadsPer = dropHexes.map { h in Set(game.soldiers.filter { !$0.npc && $0.kit.hex == h }.map(\.squad)).count }
        check("squads land in every hex played first or second, two or three to each", squadsPer.allSatisfy { $0 == 2 || $0 == 3 },
              "\(squadsPer) over \(hx.members(0).count) first and \(dropHexes.count - hx.members(0).count) second")
        check("each squad in one hex", (0..<r.squadCount).allSatisfy { sq in Set(game.soldiers.filter { $0.squad == sq }.map(\.kit.hex)).count == 1 })

        print("== The plan ==")
        print("this match: first \(hx.members(0)), second \(hx.members(1)), final three \(hx.trio), bombed from the start \(hx.plan.ruined)")
        let into = hx.members(1).map { s in hx.members(0).filter { hx.next[$0] == s }.count }
        check("each first hex goes to a second hex it touches, each of those fed", hx.members(0).allSatisfy { b.touch($0, hx.next[$0]) && hx.isMember(hx.next[$0], stage: 1) }
              && into.allSatisfy { $0 >= 1 && $0 <= 3 }, "\(into)")
        let trio = hx.trio
        check("the final three touch each other", trio.allSatisfy { x in trio.allSatisfy { $0 == x || b.touch(x, $0) } })
        check("each second hex goes to one of the final three it touches, or stays",
              hx.members(1).allSatisfy { trio.contains(hx.next[$0]) && (hx.next[$0] == $0 || b.touch($0, hx.next[$0])) })
        check("hexes too far to get there start bombed flat", hx.plan.ruined.allSatisfy { hx.flattened[$0] })
        // Where a hex's last circle should be, by the place it was given (`LastSpot`): just in from the side it's left
        // by, about the middle, or just in from the side across from that; in its hex whichever.
        func inPlace(_ x: HexState, _ h: Int) -> Bool {
            let c = x.circles[h], board = x.board
            guard c.count == 4, let kind = x.lastSpots[h], let side = board.side(between: h, x.toward[h]), board.contains(h, c[3].c) else { return false }
            let d = dot(c[3].c - board.centers[h], HexBoard.normal(side)), room = 40 * Swift.max(1, board.size / 440)
            switch kind {
            case .exit: return board.inradius - d > c[3].r && board.inradius - d < c[3].r + room
            case .far: return board.inradius + d > c[3].r && board.inradius + d < c[3].r + room
            case .middle: return length(c[3].c - board.centers[h]) < 0.4 * board.size
            }
        }
        var nested = true, placed = true, dryEnds = 0
        let played = hx.members(0) + hx.members(1)
        for h in played {
            let c = hx.circles[h]
            guard c.count == 4 else { nested = false; continue }
            for k in 1..<3 where length(c[k].c - c[k + 1].c) > c[k].r - c[k + 1].r + 0.5 { nested = false }
            if !inPlace(hx, h) { placed = false }
            if map.world.waterLevel(c[3].c.x, c[3].c.y) == nil { dryEnds += 1 }
        }
        print("last circles: " + Set(played).sorted().map { "\($0) \(hx.lastSpots[$0].map { "\($0)" } ?? "-")" }.joined(separator: ", "))
        check("each hex's rings sit one inside the last", nested)
        // Over many matches, every place comes up, and the far side often enough to matter.
        var spread: [LastSpot: Int] = [:]
        for k in 0..<20 {
            let other = HexState(board: HexBoard(playable: r.layout.playable), seed: UInt64(5000 + k * 13), world: map.world, spots: r.layout.loot)
            for h in Set(other.members(0) + other.members(1)) {
                if let kind = other.lastSpots[h] { spread[kind, default: 0] += 1 }
                if !inPlace(other, h) { placed = false }
            }
        }
        let spreadText = "by the way out \(spread[.exit] ?? 0), middle \(spread[.middle] ?? 0), far side \(spread[.far] ?? 0)"
        check("each hex's last circle is in its place: by the side it's left by, about the middle, or by the side across", placed)
        check("over 20 matches the last circles end up in all three places, the far side at least one in ten", (spread[.exit] ?? 0) > 0 && (spread[.middle] ?? 0) > 0
              && Float(spread[.far] ?? 0) >= 0.1 * Float(spread.values.reduce(0, +)), spreadText)
        // A hex played next (the final three among them) has rings of its own while the first stage plays, for the
        // squads dropped in it; no other hex has.
        let onlySecond = Set(hx.members(1)).subtracting(hx.members(0))
        var early = !onlySecond.isEmpty
        for h in 0..<HexBoard.count {
            let e = hx.earlyCircles[h]
            guard onlySecond.contains(h) else {
                if !e.isEmpty { early = false }
                continue
            }
            guard e.count == 4, length(e[0].c - b.centers[h]) < 0.01, b.contains(h, e[3].c) else {
                early = false
                continue
            }
            for k in 1..<3 where length(e[k].c - e[k + 1].c) > e[k].r - e[k + 1].r + 0.5 { early = false }
        }
        check("each hex played next has three rings of its own in the first stage, one inside the last, ending in it", early, "\(onlySecond.sorted())")
        check("every hex dropped into has a ring from the start, the final three's among them", hx.stage == 0 && hx.phase == .rings
              && dropHexes.allSatisfy { hx.circle($0) != nil && hx.ringed($0) }, "without: \(dropHexes.filter { hx.circle($0) == nil }), final three \(hx.trio)")
        let heaviest = WeaponDef.all.map(\.moveScale).min() ?? 1
        check("the move is timed at a sprint with the heaviest gun, plus 10 seconds", HexRules.runPace <= Move.sprintSpeed * heaviest && HexRules.spare == 10,
              String(format: "%.1f m/s against %.1f", HexRules.runPace, Move.sprintSpeed * heaviest))
        check("the last circles are on dry ground", dryEnds >= played.count - 2, "\(dryEnds) of \(played.count)")
        check("the way into each next hex is just over the side, inside it", played.filter { hx.next[$0] != $0 }.allSatisfy { h in
            hx.arrival[h].map { b.hex(at: $0.c) == hx.next[h] } == true })
        let client = HexState(board: HexBoard(playable: r.layout.playable), seed: r.seed, world: map.world, spots: r.layout.loot)
        check("a client works out the same plan from the seed", client.trio == hx.trio && client.next == hx.next && client.circles == hx.circles
              && client.lastSpots == hx.lastSpots && client.earlyCircles == hx.earlyCircles && client.finalTo == hx.finalTo)
        do {
            var n = game.royaleNet()!
            n.hex?.lost = [3, 140]
            var w = ByteWriter(kind: .snapshot)
            n.encode(&w)
            var rd = ByteReader(w.data)
            _ = (rd.u32(), rd.u8(), rd.u8())
            check("the clock crosses the network in the royale's state", RoyaleNet(&rd) == n && n.hex != nil && rd.ok)
        }

        print("== The walls ==")
        let h0 = hx.members(0)[0]
        let side = b.side(between: h0, hx.next[h0])!
        let n = HexBoard.normal(side), n3 = float3(n.x, 0, n.y)
        let edge = b.centers[h0] + n * b.inradius
        let high = float3(edge.x, 300, edge.y)
        let hit = map.world.shotCast(origin: high - n3 * 10, dir: n3, maxT: 40)
        check("a shot meets the wall", hit?.fence == true && abs((hit?.t ?? 0) - 10) < 0.5)
        check("nothing is seen through it", !map.world.lineOfSight(high - n3 * 10, high + n3 * 10) && map.world.lineOfSight(high - n3 * 10, high - n3 * 2))
        if let nav = r.nav {
            var a = b.centers[h0] + n * (b.inradius - 120), c = b.centers[h0] + n * (b.inradius + 120)
            a += float2(-n.y, n.x) * 60
            c += float2(-n.y, n.x) * 60
            let path = nav.findPath(from: float3(a.x, 0, a.y), to: float3(c.x, 0, c.y)) ?? []
            check("a bot's path stops at the wall", !path.isEmpty && path.allSatisfy { b.hex(at: float2($0.x, $0.z)) == h0 }, "\(path.count) points")
        }
        // A shot at the wall lights it up.
        let shooter = game.soldiers.first { !$0.npc }!
        let pingsBefore = hx.pings.count
        game.spawnBullet(shooter, WeaponDef.def(.rifle), origin: high - n3 * 20, dir: n3, muzzle: high - n3 * 20, visual: false)
        for _ in 0..<20 { game.updateBullets(dt: 1 / 60) }
        check("a shot at the wall lights it up where it struck", hx.pings.count > pingsBefore
              && hx.pings.last.map { length($0.p - high) < 1 } == true)

        // MARK: a whole match
        print("== A whole Mech Royale between bots ==")
        let dt: Float = 1 / 30
        var crossed = 0, crossings = 0
        var through: [(made: Int, cut: Int)] = []
        var paidBefore = game.soldiers.reduce(0) { $0 + $1.money }
        var paidAtWalls: [Int] = [], owedAtWalls: [Int] = []
        var ringDeaths = 0
        var moveTrace: [Int: [String]] = [:]
        var lastStage = hx.stage
        var aliveInFlattened = 0
        var lostBuyable = 0
        var steps = 0, total = 0.0, worst = 0.0
        var lastHex = [Int](repeating: -1, count: game.soldiers.count)
        var wasAlive = game.soldiers.map(\.alive)
        var report: Float = 0
        var searchWaits: [Float] = []
        var inMove = false
        while r.phase != .ended && r.time < 1800 {
            // The longest any bot waits for its turn to search for a way, through each move.
            if hx.phase == .move && !inMove {
                r.statsSearchWait = 0
                inMove = true
            }
            // Who is where as the walls stand, before.
            let openBefore = (0..<19).map { x in (0..<19).map { hx.open(x, $0) } }
            let moving = hx.phase == .move
            var beforeMove: (made: Int, cut: Int)?
            if moving {
                let alive = game.soldiers.filter { $0.alive && !$0.npc }
                let made = alive.filter { s in b.hex(at: float2(s.pos.x, s.pos.z)).map { hx.isMember($0, stage: hx.stage + 1) } == true }.count
                beforeMove = (made, alive.count - made)
            }
            // Their own money: with the underdog bonus it is put by (`Soldier.bank`), and what they earn goes there.
            let money = game.soldiers.map { $0.bank ?? $0.money }
            let placeBefore = game.soldiers.map { s in (s.pos, b.hex(at: float2(s.pos.x, s.pos.z)) ?? -1, s.kit.hex) }
            // Through each move, where every bot is every three seconds and what it is doing.
            if moving && Int(hx.t * 30) % 90 == 0 {
                for s in game.soldiers where s.alive && !s.npc {
                    let m = s.brain?.royaleMind
                    let h = b.hex(at: float2(s.pos.x, s.pos.z)) ?? -1
                    let d = hx.arrival[s.kit.hex >= 0 ? s.kit.hex : 0].map { length(float2(s.pos.x, s.pos.z) - $0.c) } ?? -1
                    // Where it is, the goal of its path, and the next point along it.
                    let goal = m?.pathGoal.map { String(format: "(%.0f,%.0f)", $0.x, $0.z) } ?? "-"
                    let next = m.flatMap { $0.pathIndex < $0.path.count ? $0.path[$0.pathIndex] : nil }.map { String(format: "(%.0f,%.0f)", $0.x, $0.z) } ?? "-"
                    moveTrace[s.id, default: []].append(String(format: "%.0fs hex %d %.0fm %@%@%@%@ path %d", hx.t, h, d, m?.ringUrgent == true ? "U" : "-",
                                                               s.brain?.target != nil && s.brain?.hasLOS == true ? "E" : "-", s.kit.using != nil ? "H" : "-",
                                                               s.kit.downed ? "D" : "-", m?.path.count ?? -1) + " " + (m?.mode ?? "")
                                                        + String(format: " at (%.0f,%.0f) to %@ via %@", s.pos.x, s.pos.z, goal, next))
                }
            }
            let a = CACurrentMediaTime()
            game.update(dt: dt, playerCmd: nil)
            let took = CACurrentMediaTime() - a
            total += took
            worst = Swift.max(worst, took)
            steps += 1
            for s in game.soldiers {
                let h = b.hex(at: float2(s.pos.x, s.pos.z)) ?? -1
                if s.alive && wasAlive[s.id] && lastHex[s.id] >= 0 && h != lastHex[s.id] {
                    crossings += 1
                    if h < 0 || !(openBefore[lastHex[s.id]][h] || hx.open(lastHex[s.id], h)) {
                        crossed += 1
                        if crossed <= 5 {
                            // What they were doing: in a mech or not (and the hex it is kept in), how they move, the hex
                            // they are kept in, and whether they are down.
                            let m = game.mech(piloting: s)
                            print("  crossed a standing wall: \(s.name) \(lastHex[s.id]) -> \(h) at \(s.pos), kept in \(s.kit.hex), \(s.motion.state)"
                                  + (s.kit.downed ? ", down" : "") + (s.kit.suit ? ", in the suit" : "")
                                  + (m.map { ", in mech \($0.id) (\($0.kind)) kept in \(hx.mechHex[$0.id] ?? -1), at \($0.pos)" } ?? ""))
                        }
                    }
                }
                lastHex[s.id] = s.alive ? h : -1
                wasAlive[s.id] = s.alive
            }
            if hx.stage != lastStage {
                searchWaits.append(r.statsSearchWait)
                inMove = false
                // Anyone paid other than they were owed, and why.
                for (i, s) in game.soldiers.enumerated() where s.alive && !s.npc {
                    let inside = b.hex(at: float2(s.pos.x, s.pos.z)).map { hx.isMember($0) } == true
                    let paid = hx.paidAtWalls[s.id] ?? 0, owed = inside ? Swift.min(HexRules.survivalPay, HexRules.maxMoney - money[i]) : 0
                    if paid != owed {
                        let was = placeBefore[i]
                        print("  paid \(paid), owed \(owed): \(s.name), money \(money[i]) -> \(s.money), bank \(s.bank.map(String.init) ?? "-"), in a hex played now \(inside)"
                              + String(format: "; before the walls rose at (%.1f, %.1f, %.1f) over hex %d (its hex %d), now (%.1f, %.1f, %.1f) over hex %d (its hex %d); mech %@, downed %d, player %d",
                                       was.0.x, was.0.y, was.0.z, was.1, was.2, s.pos.x, s.pos.y, s.pos.z, b.hex(at: float2(s.pos.x, s.pos.z)) ?? -1, s.kit.hex,
                                       s.mechID.map(String.init) ?? "-", s.kit.downed ? 1 : 0, s.isPlayer ? 1 : 0))
                    }
                }
                if let m = beforeMove { through.append(m) }
                // What everyone was paid as the walls went up, against what they were owed (no more than takes them to
                // the most anyone can hold).
                // As the game paid them (`HexState.paidAtWalls`): a bot may spend it the moment it has it, on a mech's
                // upgrade say.
                paidAtWalls.append(hx.paidAtWalls.values.reduce(0, +))
                owedAtWalls.append(game.soldiers.indices.filter { i in
                    let s = game.soldiers[i]
                    return s.alive && !s.npc && b.hex(at: float2(s.pos.x, s.pos.z)).map { hx.isMember($0) } == true
                }.reduce(0) { $0 + Swift.min(HexRules.survivalPay, HexRules.maxMoney - money[$1]) })
                // Who was cut off, and why.
                for s in game.soldiers where s.alive && !s.npc {
                    guard let h = b.hex(at: float2(s.pos.x, s.pos.z)), hx.doomed[h] else { continue }
                    let arrive = hx.arrival[h].map { length(float2(s.pos.x, s.pos.z) - $0.c) } ?? -1
                    let m = s.brain?.royaleMind
                    print(String(format: "  cut off: %@ in hex %d (to %d), %.0f m from the way in, downed %d, mech %d, mode %@, urgent %d, at (%.0f, %.1f, %.0f)",
                                 s.name, h, hx.next[h], arrive, s.kit.downed ? 1 : 0, s.mechID != nil ? 1 : 0, m?.mode ?? "-", m?.ringUrgent == true ? 1 : 0,
                                 s.pos.x, s.pos.y, s.pos.z))
                    print("     " + (moveTrace[s.id] ?? []).joined(separator: " | "))
                }
                lastStage = hx.stage
                moveTrace.removeAll()
            }
            // Deaths to the ring: where they were against their hex's ring, and what the bot was doing.
            for d in r.deaths.suffix(4) where d.cause == "ring" && abs(d.time - r.time) < 0.001 {
                guard let s = game.soldier(d.id), !s.npc else { continue }
                let h = b.hex(at: float2(d.at.x, d.at.z)) ?? -1
                let c = h >= 0 ? hx.circle(h) : nil
                let out = c.map { length(float2(d.at.x, d.at.z) - $0.c) - $0.r } ?? -1
                let m = s.brain?.royaleMind
                ringDeaths += 1
                if ringDeaths <= 25 {
                    print(String(format: "  ring death %.0fs: %@ hex %d (member %d) stage %d ring %d%@, %.0f m outside, downed %d, mode %@, urgent %d",
                                 r.time, s.name, h, h >= 0 && hx.isMember(h) ? 1 : 0, hx.stage + 1, hx.ring + 1, hx.closing ? "v" : "", out,
                                 s.kit.downed ? 1 : 0, m?.mode ?? "-", m?.ringUrgent == true ? 1 : 0))
                }
            }
            if hx.bombs.isEmpty {
                for s in game.soldiers where s.alive {
                    if let h = b.hex(at: float2(s.pos.x, s.pos.z)), hx.flattened[h] { aliveInFlattened += 1 }
                }
            }
            if steps % 300 == 0 {
                for s in game.soldiers where s.alive && !s.npc {
                    lostBuyable += game.buyBackChoices(for: s).filter { hx.lost.contains($0.mate.id) }.count
                }
            }
            if r.time >= report {
                report += 60
                let alive = game.soldiers.filter { $0.alive && !$0.npc }
                print(String(format: "%5.0fs  stage %d %@ ring %d%@  squads %2d  alive %3d  outside %2d  bombs left %3d  flattened %d",
                             r.time, hx.stage + 1, "\(hx.phase)", hx.ring + 1, hx.closing ? "v" : " ", r.squadsLeft, alive.count,
                             alive.filter { r.outside($0.pos) }.count, hx.bombs.count, hx.flattened.filter { $0 }.count))
            }
        }
        _ = paidBefore
        paidBefore = 0
        for line in r.log.suffix(40) { print("  " + line) }
        let byCause = Dictionary(grouping: r.deaths, by: \.cause).mapValues(\.count)
        print("deaths by cause: \(byCause), bombed out \(hx.lost.count)")
        print(String(format: "%d steps, %.2f ms a step on average, worst %.1f ms", steps, total / Double(Swift.max(steps, 1)) * 1000, worst * 1000))
        check("nobody crossed a wall that stands", crossed == 0, "\(crossed) of \(crossings) crossings")
        check("there were two moves", through.count == 2, "\(through.count)")
        for (i, m) in through.enumerated() {
            let share = Float(m.made) / Float(Swift.max(m.made + m.cut, 1))
            check("move \(i + 1): nearly everyone still standing got through", share >= 0.85, "\(m.made) through, \(m.cut) cut off")
        }
        check("in each move every bot got its turn to find a way within 2 s", searchWaits.count == 2 && searchWaits.allSatisfy { $0 < 2 },
              searchWaits.map { String(format: "%.1f s", $0) }.joined(separator: ", "))
        check("everyone through was paid $20,000 (or up to the most they can hold)", paidAtWalls.count == 2 && zip(paidAtWalls, owedAtWalls).allSatisfy { $0 >= $1 },
              "\(paidAtWalls) paid, \(owedAtWalls) owed, for \(through.map(\.made))")
        check("the hexes left behind were bombed flat", hx.flattened.filter { $0 }.count == 16, "\(hx.flattened.filter { $0 }.count) of 16")
        check("nobody is left alive in a hex bombed flat", aliveInFlattened == 0, "\(aliveInFlattened)")
        check("nobody bombed out could be bought back", lostBuyable == 0, "\(lostBuyable)")
        check("one squad won", r.phase == .ended && r.winnerSquad != nil, f(r.time, 0) + " s")

        // MARK: one bot's move, traced
        print("== One bot's move ==")
        do {
            let bot = game.soldiers.first { !$0.npc && !$0.isPlayer }!
            for s in game.soldiers where s !== bot { s.alive = false }
            game.mechs.removeAll()
            hx.stage = 0
            hx.phase = .move
            hx.t = 0
            hx.window = 600
            hx.bombs.removeAll()
            for h in 0..<19 { hx.doomed[h] = false; hx.flattened[h] = false; hx.struckAt[h] = -1 }
            hx.refreshWalls()
            game.hexNavFence(r, hx)
            r.phase = .live
            game.phase = .live
            game.matchOver = false
            var results: [String] = []
            var made = 0, tries = 0
            for h in hx.members(0).prefix(5) {
                let to = hx.next[h], side = b.side(between: h, to)!
                let n = HexBoard.normal(side), along = float2(-n.y, n.x)
                // Open ground 150 m in from the side.
                var start: float3?
                for k in [0, 1, -1, 2, -2, 3, -3, 4, -4] {
                    let q = b.centers[h] + n * (b.inradius - 150) + along * Float(k) * 25
                    let p = float3(q.x, 0, q.y)
                    guard r.nav?.passable(p) == true, map.world.waterLevel(q.x, q.y) == nil else { continue }
                    let g = map.world.groundHeight(at: float3(q.x, 300, q.y))
                    if g - (map.world.terrain?.height(q.x, q.y) ?? 0) < 0.5 { start = float3(q.x, g, q.y); break }
                }
                guard let p0 = start else { continue }
                tries += 1
                bot.alive = true
                bot.health = 100
                bot.kit = RoyaleKit()
                bot.pos = p0
                bot.vel = .zero
                bot.onGround = true
                bot.motion = Motion()
                bot.brain?.reset()
                var line = "hex \(h) to \(to):"
                var crossedAt: Float?
                for step in 0..<(40 * 30) {
                    hx.t = 0
                    game.update(dt: 1 / 30, playerCmd: nil)
                    if crossedAt == nil, b.hex(at: float2(bot.pos.x, bot.pos.z)) == to { crossedAt = Float(step) / 30 }
                    if step % 150 == 0 {
                        let a = hx.arrival[h]!
                        line += String(format: " %.0fs %.0fm", Float(step) / 30, length(float2(bot.pos.x, bot.pos.z) - a.c))
                    }
                }
                if let t = crossedAt { made += 1; line += String(format: "  through in %.1f s", t) } else { line += "  NOT THROUGH" }
                results.append(line)
            }
            for l in results { print("  " + l) }
            check("a bot alone 150 m from the way through gets into the next hex", tries > 0 && made == tries, "\(made) of \(tries)")

            // Both moves, every way through: from inside the hex's last circle, as everyone is when the walls come
            // down, into the next hex in the window the game gives, keen to go as every bot is when they drop.
            var late: [String] = []
            var made2 = 0, tries2 = 0, slowest: Float = 0
            for stage in 0..<2 {
                hx.stage = stage
                hx.phase = .move
                hx.refreshWalls()
                game.hexNavFence(r, hx)
                let window = game.hexMoveWindow(r, hx)
                print(String(format: "  move %d: %.0f s; ", stage + 1, window) + hx.members(stage).filter { hx.next[$0] != $0 }.map { h in
                    "\(h) \(hx.lastSpots[h].map { "\($0)" } ?? "-") " + (hx.walks[h].map { String(format: "%.0f m", $0) } ?? "unwalked")
                }.joined(separator: ", "))
                for h in hx.members(stage) where hx.next[h] != h && hx.circles[h].count == 4 {
                    let to = hx.next[h], c = hx.circles[h][3]
                    for k in 0..<5 {
                        let q = k == 0 ? c.c : c.c + float2(cos(Float(k) * 1.2566), sin(Float(k) * 1.2566)) * c.r * 0.85
                        guard r.nav?.passable(float3(q.x, 0, q.y)) == true, map.world.waterLevel(q.x, q.y) == nil else { continue }
                        let g = map.world.groundHeight(at: float3(q.x, 300, q.y))
                        guard g - (map.world.terrain?.height(q.x, q.y) ?? 0) < 0.5 else { continue }
                        tries2 += 1
                        bot.alive = true
                        bot.health = 100
                        bot.kit = RoyaleKit()
                        bot.kit.hex = h
                        bot.pos = float3(q.x, g, q.y)
                        bot.vel = .zero
                        bot.onGround = true
                        bot.motion = Motion()
                        bot.brain?.reset()
                        bot.brain?.royaleMind.ringUrgent = true
                        hx.t = 0
                        hx.window = window
                        var trace = String(format: "stage %d hex %d to %d from (%.0f, %.0f), window %.0f s:", stage + 1, h, to, q.x, q.y, window)
                        var crossedAt: Float?
                        var step = 0
                        while hx.t < window - 0.1 && crossedAt == nil {
                            game.update(dt: 1 / 30, playerCmd: nil)
                            if b.hex(at: float2(bot.pos.x, bot.pos.z)) == to { crossedAt = hx.t }
                            if step % 90 == 0 {
                                let a = hx.arrival[h]!
                                trace += String(format: " %.0fs %.0fm (%.0f,%.0f) p%d", hx.t, length(float2(bot.pos.x, bot.pos.z) - a.c), bot.pos.x, bot.pos.z,
                                                bot.brain?.royaleMind.path.count ?? -1)
                            }
                            step += 1
                        }
                        if let t = crossedAt {
                            made2 += 1
                            slowest = Swift.max(slowest, t / window)
                        } else {
                            late.append(trace)
                        }
                    }
                }
            }
            for l in late { print("  NOT THROUGH: " + l) }
            check("from inside each hex's last circle, through in the move's window, both moves", tries2 > 0 && made2 == tries2,
                  String(format: "%d of %d, the slowest using %.0f%% of the window", made2, tries2, slowest * 100))
        }

        // Someone dying in the river leaves what they had floating up on it (`Game.lootRest`).
        do {
            let world = map.world
            var wet: float3?
            let lo = r.layout.playable.min, hi = r.layout.playable.max
            search: for z in stride(from: lo.z, to: hi.z, by: 8) {
                for x in stride(from: lo.x, to: hi.x, by: 8) {
                    // A metre deep at least, with water all round, so nothing spilled lands on the bank.
                    func deep(_ x: Float, _ z: Float) -> Bool {
                        guard let level = world.waterLevel(x, z) else { return false }
                        return level > world.groundHeight(at: float3(x, level + 1, z)) + 1
                    }
                    guard deep(x, z), deep(x + 4, z), deep(x - 4, z), deep(x, z + 4), deep(x, z - 4) else { continue }
                    let level = world.waterLevel(x, z)!
                    wet = float3(x, world.groundHeight(at: float3(x, level + 1, z)), z)
                    break search
                }
            }
            if let p = wet, let v = game.soldiers.first(where: { !$0.npc && !$0.isPlayer }) {
                v.alive = true
                v.pos = p
                v.primary = .rifle
                v.kit.consumables[0] = 2
                let before = r.loot.count
                game.royaleDeath(v)
                let dropped = r.loot[before...]
                check("items dropped by someone who dies in the river float up to its surface", !dropped.isEmpty
                      && dropped.allSatisfy { abs($0.pos.y - (world.waterLevel($0.pos.x, $0.pos.z) ?? -99)) < 0.1 },
                      String(format: "%d items, the water at %.2f, the bed at %.2f, the items at %@", dropped.count, world.waterLevel(p.x, p.z) ?? 0, p.y,
                             dropped.map { String(format: "%.2f", $0.pos.y) }.joined(separator: " ")))
            } else {
                check("items dropped by someone who dies in the river float up to its surface", false, "no deep water found")
            }
        }

        print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
        return failures == 0
    }
}
