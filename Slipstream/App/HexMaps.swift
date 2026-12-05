import Foundation
import simd

/// `--hex-maps <dir> [--games 4]`: Mech Royale played out between bots on Big Austin a few times over, with no window,
/// for diagrams of how matches go. The matches are picked to end in different places. For each, `<dir>/game_<k>.json`:
/// the board, the plan (the hexes played first and second, the final three, those bombed from the start, where each
/// moves on), each hex's rings, the final ring, where everyone still in it was every few seconds, a snapshot at each
/// turn of the match (who was alive where, which hexes were flat), who died where and how, and who won. With it the map
/// as it is (`map.png`) and bombed flat (`map_ruined.png`). `Tools/hex_diagrams.py` draws the diagrams from them.
enum HexMaps {
    static func run(directory: String) {
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let games = RoyaleSim.arg("--games").flatMap(Int.init) ?? 4
        let map = GameMap(id: .austin)
        while map.city != nil && map.world.shots == nil { usleep(20_000) }

        // Which matches: as far apart as can be in where they end.
        let probe = Game(map: map)
        probe.royaleHexes = true
        probe.setupRoyale(player: CharacterRoster.fallback, size: 3, players: HexRules.players, seed: 1)
        guard let r0 = probe.royale, let board = r0.hexes?.board else { print("no hexes"); return }
        for (name, ruined) in [("map", false), ("map_ruined", true)] {
            guard let rgb = MapPicture.paint(game: probe, ruined: ruined) else { continue }
            var bgra = [UInt8](repeating: 255, count: rgb.count * 4)
            for (k, c) in rgb.enumerated() {
                let q = simd_clamp(c, float3(repeating: 0), float3(repeating: 1)) * 255
                bgra[k * 4] = UInt8(q.z)
                bgra[k * 4 + 1] = UInt8(q.y)
                bgra[k * 4 + 2] = UInt8(q.x)
            }
            RiverShots.writePNG(bgra, width: MapPicture.size, height: MapPicture.size, to: "\(directory)/\(name).png")
        }
        var seeds: [UInt64] = [], ends: [float2] = []
        var seen = Set<[Int]>()
        var candidates: [(seed: UInt64, end: float2)] = []
        for s in UInt64(1)...400 {
            let t = HexPlan.trio(board, seed: s)
            guard seen.insert(t).inserted else { continue }
            candidates.append((s, t.map { board.centers[$0] }.reduce(.zero, +) / 3))
        }
        while seeds.count < games, !candidates.isEmpty {
            // The next the furthest from those already picked (the first, the one ending nearest the middle).
            let best = candidates.indices.max { a, b in
                func score(_ i: Int) -> Float {
                    ends.isEmpty ? -length(candidates[i].end - board.centers[0]) : ends.map { length(candidates[i].end - $0) }.min()!
                }
                return score(a) < score(b)
            }!
            seeds.append(candidates[best].seed)
            ends.append(candidates[best].end)
            candidates.remove(at: best)
        }

        for (k, seed) in seeds.enumerated() {
            let t0 = Date()
            let game = Game(map: map)
            game.playerAutopilot = true
            game.royaleHexes = true
            simRandom.state = 41 + UInt64(k)
            game.setupRoyale(player: CharacterRoster.fallback, size: 3, players: HexRules.players, seed: seed)
            guard let r = game.royale, let hx = r.hexes else { continue }
            func p2(_ p: float2) -> [Double] { [round1(p.x), round1(p.y)] }
            func round1(_ v: Float) -> Double { Double((v * 10).rounded() / 10) }
            let players = game.soldiers.filter { !$0.npc }
            var snapshots: [[String: Any]] = []
            func snapshot(_ label: String) {
                snapshots.append([
                    "label": label, "time": round1(r.time), "stage": hx.stage, "phase": "\(hx.phase)", "ring": hx.ring,
                    "alive": players.filter(\.alive).map { [round1($0.pos.x), round1($0.pos.z), Double($0.squad)] },
                    "flattened": (0..<HexBoard.count).filter { hx.flattened[$0] },
                    "doomed": (0..<HexBoard.count).filter { hx.doomed[$0] },
                    "rings": hx.ringedHexes.compactMap { h in hx.circle(h).map { [Double(h), round1($0.c.x), round1($0.c.y), round1($0.r)] } },
                ])
            }
            var trails: [[[Double]]] = players.map { _ in [] }
            var key = "", every: Float = 0
            let dt: Float = 1 / 30
            snapshot("drop")
            while r.phase != .ended && r.time < 2400 {
                game.update(dt: dt, playerCmd: nil)
                let now = "\(hx.stage) \(hx.phase) \(hx.ring) \(hx.bombs.isEmpty)"
                if now != key {
                    if !key.isEmpty { snapshot(hx.bombs.isEmpty ? "\(hx.phase)" : "bombers") }
                    key = now
                }
                every -= dt
                if every <= 0 {
                    every = 3
                    for (i, s) in players.enumerated() where s.alive { trails[i].append([round1(r.time), round1(s.pos.x), round1(s.pos.z)]) }
                }
            }
            snapshot("end")
            let plan: [String: Any] = [
                "seed": seed, "winnerSquad": r.winnerSquad ?? -1, "time": round1(r.time),
                "playable": [round1(r.layout.playable.min.x), round1(r.layout.playable.min.z), round1(r.layout.playable.max.x), round1(r.layout.playable.max.z)],
                "size": round1(board.size), "inradius": round1(board.inradius),
                "centers": board.centers.map(p2),
                "corners": (0..<HexBoard.count).map { h in (0..<6).map { p2(board.corner(h, $0)) } },
                "first": hx.members(0), "second": hx.members(1), "trio": hx.trio, "ruined": hx.plan.ruined,
                "next": hx.next,
                "circles": (0..<HexBoard.count).map { h in hx.circles[h].map { [round1($0.c.x), round1($0.c.y), round1($0.r)] } },
                "early": (0..<HexBoard.count).map { h in hx.earlyCircles[h].map { [round1($0.c.x), round1($0.c.y), round1($0.r)] } },
                "lastSpots": (0..<HexBoard.count).map { h in hx.lastSpots[h].map { "\($0)" } ?? "" },
                "finalFrom": [round1(hx.finalFrom.c.x), round1(hx.finalFrom.c.y), round1(hx.finalFrom.r)],
                "finalTo": [round1(hx.finalTo.c.x), round1(hx.finalTo.c.y), round1(hx.finalTo.r)],
                "struckAt": hx.struckAt.map(round1),
                "squads": players.map(\.squad),
                "deaths": r.deaths.map { d in ["id": d.id, "time": round1(d.time), "cause": d.cause, "x": round1(d.at.x), "z": round1(d.at.z)] as [String: Any] },
                "lost": hx.lost.sorted(),
                "trails": trails,
                "snapshots": snapshots,
                "log": Array(r.log.suffix(60)),
            ]
            let url = URL(fileURLWithPath: "\(directory)/game_\(k + 1).json")
            if let data = try? JSONSerialization.data(withJSONObject: plan, options: [.sortedKeys]) { try? data.write(to: url) }
            let byCause = Dictionary(grouping: r.deaths, by: \.cause).mapValues(\.count)
            print(String(format: "game %d: seed %llu, first %@, second %@, final three %@, ruined from the start %@; won by squad %d at %.0f s; deaths %@ (%.0f s to play)",
                         k + 1, seed, "\(hx.members(0))", "\(hx.members(1))", "\(hx.trio)", "\(hx.plan.ruined)", r.winnerSquad ?? -1, r.time,
                         "\(byCause)", Date().timeIntervalSince(t0)))
        }
    }
}
