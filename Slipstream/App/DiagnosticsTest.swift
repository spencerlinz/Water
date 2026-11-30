import Foundation
import simd

/// `--diagnostics-test`: the match recorder (`Diagnostics.swift`), writing to a folder of its own in the temporary
/// directory. A match on Saltline is opened with what it is, sampled once a second, a kill and the player being hurt go
/// down as they happen, walking into a wall shows as blocked with what is ahead, and the end has every soldier.
enum DiagnosticsTest {
    static func run() -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { failures += 1 }
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("slipstream-diagnostics-\(UUID().uuidString)")
        MatchRecorder.folderOverride = folder
        defer { try? FileManager.default.removeItem(at: folder) }
        let game = Game(map: GameMap(id: .saltline))
        game.settings.setBotCount(2, team: .attackers)
        game.settings.setBotCount(2, team: .defenders)
        game.setupTeams(player: CharacterRoster.fallback, name: "Tester")
        game.startMatch()
        game.phase = .live
        game.timeLeft = Game.roundTime
        for s in game.soldiers { s.brain = nil }
        let p = game.player!
        let dt: Float = 1 / 60
        let recorder = MatchRecorder()
        // Into a wall: the nearest one, from half a metre off it.
        var wall: (pos: float3, yaw: Float)?
        for a in 0..<16 where wall == nil {
            let yaw = Float(a) * .pi / 8
            let d = float3(-sin(yaw), 0, -cos(yaw))
            if let h = game.world.raycast(origin: p.pos + float3(0, 1, 0), dir: d, maxT: 30), h.t > 1 {
                var q = p.pos + d * (h.t - 0.45)
                q.y = game.world.groundHeight(at: q + float3(0, 1, 0))
                wall = (q, yaw)
            }
        }
        if let w = wall {
            p.pos = w.pos
            p.yaw = w.yaw
        }
        let enemy = game.soldiers.first { $0.team != p.team }!
        for k in 0..<Int(2.5 / dt) {
            var cmd = UserCmd(yaw: p.yaw, pitch: 0)
            cmd.forward = 1
            game.update(dt: dt, playerCmd: cmd)
            if k == 30 { game.applyDamage(p, from: enemy, weapon: WeaponDef.pistol, zone: 1, distance: 5, dir: float3(1, 0, 0)) }
            if k == 60 { game.kill(enemy, by: p, weapon: "test", headshot: false) }
            recorder.frame(game: game, playing: true, cmd: cmd, rawDt: dt, online: "offline", network: nil)
        }
        recorder.close(game: game, reason: "the test is over")
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        check("one file for the match, named for when, where and what", files.count == 1 && files[0].lastPathComponent.contains("saltline"),
              files.map(\.lastPathComponent).joined(separator: ", "))
        guard let file = files.first, let text = try? String(contentsOf: file, encoding: .utf8) else { return false }
        let lines = text.split(separator: "\n").compactMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
        let types = lines.compactMap { $0["type"] as? String }
        check("every line is JSON", lines.count == text.split(separator: "\n").count && !lines.isEmpty, "\(lines.count) lines")
        check("it opens with what the match is", types.first == "match" && (lines.first?["map"] as? String) == "saltline")
        check("a sample a second", types.filter { $0 == "sample" }.count == 2, "\(types.filter { $0 == "sample" }.count)")
        check("the player hurt goes down", types.contains("hurt"))
        check("so does the kill, with who and how far", lines.contains { $0["type"] as? String == "kill" && $0["victim"] as? String == enemy.name && $0["distance"] != nil })
        check("walking into a wall shows as blocked, with what is ahead", wall == nil || lines.contains { $0["type"] as? String == "blocked" && ($0["probes"] as? [Any])?.count == 3 },
              wall == nil ? "no wall near" : "")
        check("and it ends with every soldier", types.last == "end" && ((lines.last?["soldiers"] as? [Any])?.count ?? 0) == game.soldiers.count)
        print(failures == 0 ? "diagnostics test: all passed" : "diagnostics test: \(failures) failed")
        return failures == 0
    }
}
