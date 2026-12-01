import Foundation
import simd

/// Diagnostics (Settings → DIAGNOSTICS): while it is on, every match played is written down, a line of JSON at a time,
/// in `~/Library/Application Support/Slipstream/Diagnostics/`, one file a match, for going over afterwards to make the
/// game better: the bots, movement and collision, performance, the network. Nothing leaves the Mac.
///
/// Each file starts with what the match was (`"type": "match"`: the build, map, mode, online or not, the player's
/// settings), then:
/// - `sample`, once a second: where the player is and how they are moving, health, what is in hand, aimed or not, money,
///   frames a second and the worst frame, shots and hits in that second, and (online, as a client) the network's state;
/// - `kill`: every kill and knock-down in the feed, who by, with what, from how far, bot or person;
/// - `hurt`: the player taking damage, how much, from where;
/// - `death` and `spawn`, the player's;
/// - `blocked`: the player pushing to move on the ground and getting nowhere for half a second, with what the collision
///   and what is drawn each say is ahead at three heights (an invisible wall shows as collision much nearer than
///   anything drawn);
/// - `hitch`: a frame over 50 ms, with how much was going on;
/// - `buy`: money spent, and what the player then carries;
/// - `end`: the score, and every soldier's kills, deaths and damage, bot or person, and the match's own counts (shots,
///   hits, knocks, revives, where bots got stuck most).
final class MatchRecorder {
    static var folder: URL {
        if let f = folderOverride { return f }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("Slipstream/Diagnostics", isDirectory: true)
    }
    /// Somewhere else to write, for the checks (`--diagnostics-test`), which must not touch the player's own folder.
    static var folderOverride: URL?

    private var handle: FileHandle?
    private var key: String?
    private(set) var path: URL?
    private var clock: Double = 0
    private var sampleT: Float = 0
    private var frames: [Float] = []
    private var shots = 0, hits = 0
    private var lastMag: (slot: Int, count: Int, gun: String)?
    private var lastHitMarker: Float = 0
    private var lastHealth: Float = 100
    private var wasAlive = false
    private var lastMoney = 0
    private var blockedFor: Float = 0
    private var blockedAt: [float3] = []
    private var hitchesThisMinute = 0
    private var minuteT: Float = 0
    private var ended = false

    /// Each frame, while the setting is on.
    func frame(game: Game, playing: Bool, cmd: UserCmd?, rawDt: Float, online: String, network: [String: Any]?) {
        guard playing, let p = game.player else {
            close(game: game, reason: "left the match")
            return
        }
        let matchKey = "\(game.map.id.rawValue) \(game.matchSerial) \(game.royale.map { ObjectIdentifier($0).hashValue } ?? 0)"
        if matchKey != key {
            close(game: game, reason: "a new match")
            open(game: game, key: matchKey, online: online)
        }
        guard handle != nil else { return }
        clock += Double(rawDt)
        frames.append(rawDt)
        minuteT += rawDt
        if minuteT > 60 {
            minuteT = 0
            hitchesThisMinute = 0
        }
        if rawDt > 0.05 && hitchesThisMinute < 20 {
            hitchesThisMinute += 1
            write(["type": "hitch", "ms": ms(rawDt), "alive": game.soldiers.filter(\.alive).count, "mechs": game.mechs.count,
                   "bullets": game.thrownGrenades.count, "pos": vec(p.pos)])
        }

        // Shots and hits, the player's.
        let gun = p.weapon.name
        if let m = lastMag, m.slot == p.slot, m.gun == gun, p.mag[p.slot] < m.count, p.reloadT <= 0 { shots += m.count - p.mag[p.slot] }
        lastMag = (p.slot, p.mag[p.slot], gun)
        if game.hitMarker > lastHitMarker + 0.1 { hits += 1 }
        lastHitMarker = game.hitMarker

        // The feed: what has just come into it.
        for e in game.killFeed where e.age <= rawDt + 1e-4 {
            let killer = game.soldiers.first { $0.name == e.killer }, victim = game.soldiers.first { $0.name == e.victim }
            var line: [String: Any] = ["type": "kill", "killer": e.killer, "victim": e.victim, "weapon": e.weapon, "headshot": e.headshot,
                                       "knock": e.knock]
            if let k = killer { line["killerBot"] = k.brain != nil; line["killerPos"] = vec(k.pos) }
            if let v = victim { line["victimBot"] = v.brain != nil; line["victimPos"] = vec(v.pos) }
            if let k = killer, let v = victim { line["distance"] = round1(length(k.pos - v.pos)) }
            write(line)
        }

        // The player: hurt, dying, coming back, spending.
        if p.alive && p.health < lastHealth - 0.5 {
            var line: [String: Any] = ["type": "hurt", "amount": round1(lastHealth - p.health), "health": round1(p.health), "pos": vec(p.pos)]
            if let from = p.lastHitFrom { line["from"] = vec(from); line["distance"] = round1(length(from - p.pos)) }
            write(line)
        }
        if wasAlive && !p.alive { write(["type": "death", "pos": vec(p.pos)]) }
        if !wasAlive && p.alive { write(["type": "spawn", "pos": vec(p.pos)]) }
        if p.money < lastMoney && p.alive {
            write(["type": "buy", "spent": lastMoney - p.money, "money": p.money, "primary": p.primary.map { WeaponDef.def($0).name } ?? "",
                   "sidearm": p.hasSidearm ? WeaponDef.def(p.sidearm).name : "", "armor": round1(p.armor)])
        }
        lastHealth = p.alive ? p.health : 100
        wasAlive = p.alive
        lastMoney = p.money

        // Pushing to move and getting nowhere: what is in the way?
        if let c = cmd, p.alive, p.onGround, p.moveState == .ground, p.mechID == nil, !p.kit.aboard,
           abs(c.forward) + abs(c.strafe) > 0.5, length(float2(p.vel.x, p.vel.z)) < 0.4 {
            blockedFor += rawDt
            if blockedFor > 0.5 && !blockedAt.contains(where: { length($0 - p.pos) < 1 }) {
                blockedAt.append(p.pos)
                let f = float3(-sin(p.yaw), 0, -cos(p.yaw)), r = float3(cos(p.yaw), 0, -sin(p.yaw))
                var wish = f * c.forward + r * c.strafe
                wish = length(wish) > 0.01 ? normalize(wish) : f
                var probes: [[String: Any]] = []
                for h: Float in [0.3, 1.0, 1.6] {
                    let o = p.pos + float3(0, h, 0)
                    let col = game.world.raycast(origin: o, dir: wish, maxT: 2)?.t
                    let drawn = game.world.shotCast(origin: o, dir: wish, maxT: 2)?.t
                    probes.append(["height": h, "collision": col.map(round2) ?? NSNull(), "drawn": drawn.map(round2) ?? NSNull()])
                }
                write(["type": "blocked", "pos": vec(p.pos), "dir": vec(wish), "probes": probes])
            }
        } else {
            blockedFor = 0
        }

        // Once a second, a sample.
        sampleT += rawDt
        if sampleT >= 1 {
            sampleT = 0
            let worst = frames.max() ?? 0
            let mean = frames.isEmpty ? 0 : frames.reduce(0, +) / Float(frames.count)
            var line: [String: Any] = [
                "type": "sample", "pos": vec(p.pos), "yaw": round2(p.yaw), "pitch": round2(p.pitch),
                "speed": round1(length(float2(p.vel.x, p.vel.z))), "state": "\(p.moveState)", "alive": p.alive,
                "health": round1(p.health), "armor": round1(p.armor), "shield": round1(p.kit.shield), "weapon": p.knifeInHand ? Knife.name : gun,
                "aimed": p.adsT > 0.5, "money": p.money, "fps": mean > 0 ? round1(1 / mean) : 0, "worstMs": ms(worst),
                "shots": shots, "hits": hits, "mech": p.mechID != nil,
            ]
            if let r = game.royale { line["ring"] = r.stage; line["squadsLeft"] = Set(game.soldiers.filter(\.alive).map(\.squad)).count }
            if let n = network { line["net"] = n }
            write(line)
            frames.removeAll(keepingCapacity: true)
            shots = 0
            hits = 0
        }

        if !ended && (game.matchOver || game.royale?.phase == .ended) {
            ended = true
            writeEnd(game: game, reason: "match over")
        }
    }

    /// A new file, and what the match is.
    private func open(game: Game, key: String, online: String) {
        self.key = key
        clock = 0
        ended = false
        blockedAt.removeAll()
        lastMag = nil
        wasAlive = game.player?.alive ?? false
        lastHealth = game.player?.health ?? 100
        lastMoney = game.player?.money ?? 0
        try? FileManager.default.createDirectory(at: MatchRecorder.folder, withIntermediateDirectories: true)
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyy-MM-dd_HHmmss"
        let name = "\(stamp.string(from: Date()))_\(game.map.id.rawValue)_\(game.mode).jsonl"
        let url = MatchRecorder.folder.appendingPathComponent(name)
        FileManager.default.createFile(atPath: url.path, contents: nil)
        handle = try? FileHandle(forWritingTo: url)
        path = url
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        let bots = game.soldiers.filter { $0.brain != nil }.map(\.skill)
        let controls = ControlSettings.load()
        write(["type": "match", "build": build, "map": game.map.id.rawValue, "mode": "\(game.mode)", "online": online,
               "soldiers": game.soldiers.count, "bots": bots.count, "botSkill": bots.isEmpty ? 0 : round2(bots.reduce(0, +) / Float(bots.count)),
               "sprint": controls.autoSprint ? "auto" : controls.toggleSprint ? "toggle" : "hold",
               "date": ISO8601DateFormatter().string(from: Date())])
    }

    /// The end of a match, and the file closed.
    func close(game: Game?, reason: String) {
        guard handle != nil else { return }
        if !ended, let g = game { writeEnd(game: g, reason: reason) }
        try? handle?.close()
        handle = nil
        key = nil
    }

    private func writeEnd(game: Game, reason: String) {
        let soldiers: [[String: Any]] = game.soldiers.filter { !$0.npc }.map { s in
            ["name": s.name, "bot": s.brain != nil, "you": s === game.player, "team": s.team.rawValue, "squad": s.squad,
             "kills": s.matchKills, "deaths": s.deaths, "damage": Int(s.matchDamage), "headshots": s.matchHeadshots, "skill": round2(s.skill), "skills": s.botSkills.label]
        }
        var line: [String: Any] = ["type": "end", "reason": reason, "seconds": Int(clock), "scores": game.scores, "soldiers": soldiers,
                                   "shots": game.statsShots, "hits": game.statsHits, "kills": game.statsKills,
                                   "botStuck": game.statsStuckEvents,
                                   "botStuckWorst": game.statsStuckPlaces.sorted { $0.value > $1.value }.prefix(10).map { ["x": $0.key.x, "z": $0.key.y, "times": $0.value] }]
        if let r = game.royale {
            line["knocks"] = r.statsKnocks
            line["revives"] = r.statsRevives
            line["winnerSquad"] = r.winnerSquad ?? -1
        }
        write(line)
    }

    private func write(_ line: [String: Any]) {
        guard let h = handle else { return }
        var l = line
        l["t"] = round1(Float(clock))
        guard JSONSerialization.isValidJSONObject(l), var data = try? JSONSerialization.data(withJSONObject: l, options: [.sortedKeys]) else { return }
        data.append(0x0A)
        h.write(data)
    }

    private func vec(_ v: float3) -> [Float] { [round2(v.x), round2(v.y), round2(v.z)] }
    private func round1(_ x: Float) -> Float { (x * 10).rounded() / 10 }
    private func round2(_ x: Float) -> Float { (x * 100).rounded() / 100 }
    private func ms(_ x: Float) -> Float { round1(x * 1000) }
}
