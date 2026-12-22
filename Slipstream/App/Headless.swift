import Foundation
import Metal
import QuartzCore
import simd

/// Windowless runs used to verify the game automatically.
enum Headless {
    /// `--map <id>` picks the map for any windowless mode.
    static var mapArgument: MapID {
        if let i = CommandLine.arguments.firstIndex(of: "--map"), i + 1 < CommandLine.arguments.count,
           let m = MapID(rawValue: CommandLine.arguments[i + 1]) { return m }
        return .saltline
    }

    /// `--bots <attackers> <defenders>` sets the team sizes for any windowless mode.
    static func applyBotArgument(_ game: Game) {
        if let i = CommandLine.arguments.firstIndex(of: "--bots"), i + 2 < CommandLine.arguments.count,
           let a = Int(CommandLine.arguments[i + 1]), let d = Int(CommandLine.arguments[i + 2]) {
            game.settings.setBotCount(a, team: .attackers)
            game.settings.setBotCount(d, team: .defenders)
        }
    }

    /// Plays rounds with bots on both teams at maximum speed and reports what happened.
    static func simulate(rounds: Int, as character: PlayableCharacter = CharacterRoster.fallback) {
        let map = GameMap(id: mapArgument)
        // Colliders for props come from the model bounds, which need the GPU loader.
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else {
            print("no Metal device")
            return
        }
        _ = MapBuilder.buildGeometry(map: map, renderer: renderer)
        let game = Game(map: map)
        applyBotArgument(game)
        game.setupTeams(player: character)
        print("player is \(character.name), \(game.player.team.name), soldier \(game.player.id)")
        game.playerAutopilot = true
        game.startMatch()
        let dt: Float = 1 / 60
        var steps = 0
        var finishedRounds = 0
        var last = game.roundNumber
        let start = Date()
        var worstRound: Float = 0
        var outOfBounds = 0
        while finishedRounds < rounds && !game.matchOver && steps < 60 * 60 * 60 {
            game.update(dt: dt, playerCmd: nil)
            steps += 1
            for s in game.soldiers where s.alive {
                if !game.world.bounds.contains(s.pos) || game.world.overlaps(AABB(min: s.box.min + float3(0.05, 0.05, 0.05), max: s.box.max - float3(0.05, 0.05, 0.05))) {
                    outOfBounds += 1
                }
            }
            if game.roundNumber != last {
                last = game.roundNumber
                finishedRounds += 1
            }
            if steps % (60 * 25) == 0 {
                let dump = game.soldiers.filter { $0.team == .attackers }.map { s in
                    String(format: "%@(%.0f,%.0f %@)", s.name, s.pos.x, s.pos.z, s.alive ? (s.hasBomb ? "B" : "a") : "x")
                }.joined(separator: " ")
                print("t=\(steps / 60) phase=\(game.phase) site=\(game.attackSiteIndex) \(dump)")
            }
            worstRound = Swift.max(worstRound, Game.roundTime - game.timeLeft)
        }
        for l in game.roundLog { print(l) }
        print("simulated \(Float(steps) / 60) game seconds in \(String(format: "%.1f", Date().timeIntervalSince(start))) s")
        print("hits \(game.statsHits) avg-engagement-dist \(game.statsShotDist / Swift.max(Float(game.statsShots), 1))")
        for (name, a) in [("attack", map.attackerSpawns[0]), ("defend", map.defenderSpawns[0])] {
            for (site, b) in [("A", map.siteA), ("B", map.siteB)] {
                let path = game.nav.findPath(from: a, to: float3(b.center.x, 0, b.center.z))
                print("path \(name)->\(site): \(path.map { "\($0.count) nodes ending \($0.last!)" } ?? "NONE")")
            }
        }
        print("shots \(game.statsShots) kills \(game.statsKills) stuck-events \(game.statsStuckEvents) out-of-bounds-frames \(outOfBounds) match-over \(game.matchOver)")
        print("  grenades thrown \(game.statsGrenades), enemies hit \(game.statsGrenadeHits), frag kills \(game.statsGrenadeKills), M249s bought \(game.statsMachineGuns)")
        for s in game.soldiers {
            print("  \(s.team.name) \(s.name): K\(s.kills) D\(s.deaths) $\(s.money) weapons \(s.primary.map { WeaponDef.def($0).name + " + " } ?? "")\(WeaponDef.def(s.sidearm).name)")
        }
    }

    /// `--map-report <dir>`: everything needed to judge a map without playing it. Prints checks, ending in
    /// MAP OK or MAP PROBLEMS, and writes screenshots to `dir`.
    static func mapReport(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let map = GameMap(id: mapArgument)
        let items = MapBuilder.buildGeometry(map: map, renderer: renderer)
        let game = Game(map: map)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: items)
        var problems = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { problems += 1 }
        }
        print("map \(map.id.rawValue): \(map.boxes.count) boxes, \(map.props.count) props, \(game.nav.walkableCount) walkable cells")
        let inPlay = map.props.filter { $0.position.x > map.playArea.min.x && $0.position.x < map.playArea.max.x && $0.position.z > map.playArea.min.z && $0.position.z < map.playArea.max.z }
        let kinds = Dictionary(grouping: inPlay, by: \.name).mapValues(\.count).sorted { $0.value > $1.value }
        print("props in the play area: " + kinds.map { "\($0.value) \($0.key)" }.joined(separator: ", "))

        // Reachability ----------------------------------------------------------------------
        if map.areas.isEmpty { check("has spawns, sites, holds and lanes", !map.attackerSpawns.isEmpty && !map.defenderSpawns.isEmpty && !map.holdA.isEmpty && !map.holdB.isEmpty && !map.lanes.isEmpty)
        check("preferredLane is valid", map.preferredLane.count == 2 && map.preferredLane.allSatisfy { map.lanes.indices.contains($0) }) }
        let reach = game.nav.reachable(from: map.attackerSpawns.first ?? .zero)
        func reachable(_ p: float3) -> Bool {
            guard let c = game.nav.nearestWalkable(p) else { return false }
            return reach[c] && length(float2(game.nav.center(of: c).x - p.x, game.nav.center(of: c).z - p.z)) < 2.5
        }
        for p in map.attackerSpawns + map.defenderSpawns { check("spawn \(p) is connected", reachable(p)) }
        for z in [(name: "attacker", zone: map.attackerBuy, spawns: map.attackerSpawns), (name: "defender", zone: map.defenderBuy, spawns: map.defenderSpawns)] {
            let places = game.nav.positions(in: z.zone, spacing: 1.5, allowed: reach)
            check("\(z.name) zone fits 33 soldiers", places.count >= 33, "\(places.count) places")
            check("\(z.name) spawns are inside their buy zone", z.spawns.allSatisfy { z.zone.contains($0 + float3(0, 0.5, 0)) })
        }
        for v in map.vantages {
            let path = game.nav.findPath(from: map.attackerSpawns[0], to: v.at)
            let end = path?.last ?? .zero
            check("bots can walk up to the \(v.name)", path != nil && abs(end.y - v.at.y) < 0.4 && length(float2(end.x - v.at.x, end.z - v.at.z)) < 1.5, "ends at \(end)")
        }
        for (i, area) in map.areas.enumerated() {
            check("area \(area.name) has room to stand", game.areaPlaces[i].count >= 24, "\(game.areaPlaces[i].count) places")
            for (spawnName, s) in [("attackers", map.attackerSpawns[0]), ("defenders", map.defenderSpawns[0])] {
                check("\(spawnName) reach \(area.name)", game.nav.findPath(from: s, to: area.box.center) != nil || area.box.contains(s))
            }
        }
        for (name, site) in map.areas.isEmpty ? [("A", map.siteA), ("B", map.siteB)] : [] {
            let places = game.nav.positions(in: site, spacing: 1, allowed: reach)
            check("site \(name) has plantable ground", places.count >= 30, "\(places.count) places")
            for (spawnName, s) in [("attackers", map.attackerSpawns[0]), ("defenders", map.defenderSpawns[0])] {
                let path = game.nav.findPath(from: s, to: site.center)
                let len = path.map { p in zip(p, p.dropFirst()).reduce(Float(0)) { $0 + length($1.1 - $1.0) } } ?? -1
                check("\(spawnName) reach site \(name)", path != nil, String(format: "about %.0f m (%.0f s running)", len, len / 5.7))
            }
        }
        for (i, h) in (map.holdA + map.holdB).enumerated() { check("hold spot \(i) is reachable", reachable(h.position), "\(h.position)") }
        for (i, lane) in map.lanes.enumerated() {
            for p in lane { check("lane \(i) waypoint is reachable", reachable(p), "\(p)") }
        }
        check("line-up area is clear", !map.world.overlaps(AABB(min: map.lineUpOrigin + float3(-4.2, 0.1, -1), max: map.lineUpOrigin + float3(4.2, 2.2, 7))), "\(map.lineUpOrigin)")

        // Floating props and overlapping surfaces ---------------------------------------------
        let floating = floatingProps(map: map, renderer: renderer)
        check("no floating props", floating.isEmpty, floating.joined(separator: ", "))
        let conflicts = coplanarTopFaces(map)
        check("no overlapping top surfaces", conflicts == 0, "\(conflicts)")

        // Screenshots --------------------------------------------------------------------------
        let frame = RenderFrame()
        let area = map.playArea
        let mid = (area.min + area.max) * 0.5
        let span = Swift.max(area.max.x - area.min.x, area.max.z - area.min.z)
        for s in game.soldiers { s.pos = float3(0, -50, 0) }
        func shot(_ name: String, eye: float3, yaw: Float, pitch: Float, fov: Float = 74, clear: Bool = false) {
            // From high over a big map the mist would hide all of it: the overviews are taken on a clear day.
            var seen = map.environment
            if clear { seen.fogDensity = Swift.min(seen.fogDensity, 0.25 / span) }
            renderer.apply(environment: seen, area: map.playArea)
            presenter.buildFrame(frame, dt: 0)
            frame.vmItems.removeAll()
            frame.vmSkins.removeAll()
            frame.eye = eye
            frame.yaw = yaw
            frame.pitch = pitch
            frame.fovY = fov * .pi / 180
            renderer.ui.begin(size: float2(1600, 900))
            if let cb = renderer.render(frame: frame, width: 1600, height: 900) {
                cb.commit()
                cb.waitUntilCompleted()
                renderer.savePNG(to: "\(directory)/\(name).png")
            }
        }
        let lookingAt = { (from: float3, to: float3) -> (Float, Float) in
            let d = normalize(to - from)
            return (atan2(-d.x, -d.z), asin(d.y))
        }
        // North is up in the plan view.
        shot("plan", eye: float3(mid.x, span * 0.86, mid.z + 0.01), yaw: 0, pitch: -1.5607, fov: 60, clear: true)
        for (name, x, z) in [("oblique_ne", Float(1), Float(-1)), ("oblique_nw", -1, -1), ("oblique_se", 1, 1), ("oblique_sw", -1, 1)] {
            let e = mid + float3(x * span * 0.55, span * 0.42, z * span * 0.55)
            let (y, p) = lookingAt(e, mid)
            shot(name, eye: e, yaw: y, pitch: p, clear: true)
        }
        // Each area as someone walking into it sees it, and the view from each place up high.
        for (i, a) in map.areas.enumerated() {
            let c = a.box.center
            for (k, off) in [float3(-13, 0, 9), float3(12, 0, -10)].enumerated() {
                let at = float3(c.x + off.x, 0, c.z + off.z)
                let e = float3(at.x, game.world.groundHeight(at: float3(at.x, 60, at.z)) + 1.65, at.z)
                let (y, _) = lookingAt(e, float3(c.x, e.y, c.z))
                shot("area_\(i + 1)_\(k)", eye: e, yaw: y, pitch: -0.04)
            }
        }
        for v in map.vantages {
            let e = v.at + float3(0, 1.65, 0)
            let (y, _) = lookingAt(e, float3(mid.x, e.y, mid.z))
            shot("from_\(v.name.replacingOccurrences(of: " ", with: "_"))", eye: e, yaw: y, pitch: -0.12)
        }
        for (name, from, to) in [("attacker_spawn", map.attackerSpawns[0], map.siteA.center), ("defender_spawn", map.defenderSpawns[0], map.siteB.center),
                                 ("site_a", map.siteA.center + float3(3, 0, 3), map.siteA.center), ("site_a_rev", map.siteA.center - float3(3, 0, 3), map.siteA.center),
                                 ("site_b", map.siteB.center + float3(3, 0, 3), map.siteB.center), ("site_b_rev", map.siteB.center - float3(3, 0, 3), map.siteB.center)] {
            let ground = game.world.groundHeight(at: float3(from.x, 10, from.z))
            let e = float3(from.x, ground + 1.65, from.z)
            let (y, _) = lookingAt(e, float3(to.x, e.y, to.z))
            shot(name, eye: e, yaw: y, pitch: -0.03)
        }
        for (i, lane) in map.lanes.enumerated() {
            if let a = lane.first, let b = lane.last, a != b {
                let e = float3(a.x, game.world.groundHeight(at: float3(a.x, 10, a.z)) + 1.65, a.z)
                let (y, _) = lookingAt(e, float3(b.x, e.y, b.z))
                shot("lane_\(i)", eye: e, yaw: y, pitch: -0.03)
            }
        }
        presenter.showLineUp = true
        presenter.buildFrame(frame, dt: 1 / 60)
        renderer.ui.begin(size: float2(1600, 900))
        if let cb = renderer.render(frame: frame, width: 1600, height: 900) {
            cb.commit()
            cb.waitUntilCompleted()
            renderer.savePNG(to: "\(directory)/lineup.png")
        }
        presenter.showLineUp = false

        // Matches ----------------------------------------------------------------------------
        for (attackers, defenders, rounds) in [(4, 5, 8), (16, 16, 4)] {
            game.settings.setBotCount(attackers, team: .attackers)
            game.settings.setBotCount(defenders, team: .defenders)
            game.setupTeams(player: CharacterRoster.fallback)
            game.playerAutopilot = true
            game.roundLog.removeAll()
            game.statsKills = 0
            game.statsStuckEvents = 0
            game.statsAreasTaken = 0
            game.statsStuckPlaces.removeAll()
            game.startMatch()
            let dt: Float = 1 / 60
            var last = game.roundNumber, finished = 0, steps = 0, stuckInside = 0
            while finished < rounds && !game.matchOver && steps < 60 * 60 * 30 {
                game.update(dt: dt, playerCmd: nil)
                steps += 1
                if game.roundNumber != last {
                    last = game.roundNumber
                    finished += 1
                }
                if steps % 30 == 0 {
                    for s in game.soldiers where s.alive {
                        let inner = AABB(min: s.box.min + float3(0.05, 0.05, 0.05), max: s.box.max - float3(0.05, 0.05, 0.05))
                        if game.world.overlaps(inner) {
                            stuckInside += 1
                            if stuckInside <= 6 { print("inside geometry: \(s.name) at \(s.pos), ground \(game.world.terrain?.height(s.pos.x, s.pos.z) ?? 0), on ground \(s.onGround)") }
                        }
                    }
                }
            }
            let reasons = Dictionary(grouping: game.roundLog) { line -> String in
                line.components(separatedBy: " - ").last?.components(separatedBy: " |").first ?? "?"
            }.mapValues(\.count)
            print("match \(attackers + 1)v\(defenders): \(game.roundLog.count) rounds, scores \(game.scores), kills \(game.statsKills), stuck \(game.statsStuckEvents) in \(steps / 60) s, \(reasons)")
            let worst = game.statsStuckPlaces.sorted { $0.value > $1.value }.prefix(8).map { "(\($0.key.x), \($0.key.y)) x\($0.value)" }
            if !worst.isEmpty { print("stuck most at \(worst.joined(separator: " "))") }
            // What stands at the worst of them, to see why.
            for place in game.statsStuckPlaces.sorted(by: { $0.value > $1.value }).prefix(3) where place.value >= 4 {
                let near = map.props.filter { abs($0.position.x - Float(place.key.x)) < 3.5 && abs($0.position.z - Float(place.key.y)) < 3.5 }
                let built = map.boxes.filter { $0.solid && $0.box.min.x < Float(place.key.x) + 2.5 && $0.box.max.x > Float(place.key.x) - 2.5 && $0.box.min.z < Float(place.key.y) + 2.5 && $0.box.max.z > Float(place.key.y) - 2.5 }
                print("  \(built.count) solid boxes within 2.5 m, the first \(built.first.map { "\($0.mat) \($0.box.min) to \($0.box.max)" } ?? "-")")
                print("  at (\(place.key.x), \(place.key.y)): " + near.map { String(format: "%@ (%.1f, %.1f)", $0.name, $0.position.x, $0.position.z) }.joined(separator: ", "))
            }
            check("\(attackers + 1)v\(defenders) rounds finish", game.roundLog.count >= (game.mode == .territory ? 1 : Swift.min(rounds, 3)))
            check("\(attackers + 1)v\(defenders) no soldier inside geometry", stuckInside == 0, "\(stuckInside) samples")
            let timeouts = reasons["TIME RAN OUT"] ?? 0
            if game.mode == .territory {
                check("\(attackers + 1)v\(defenders) ground changes hands", game.statsAreasTaken >= 3 * game.roundLog.count, "\(game.statsAreasTaken) areas taken")
            } else {
                check("\(attackers + 1)v\(defenders) attackers don't just stall", timeouts * 2 <= game.roundLog.count, "\(timeouts) timed out")
            }
        }
        print(problems == 0 ? "MAP OK" : "MAP PROBLEMS: \(problems)")
    }

    /// Props above the ground should touch something; anything else is hanging in mid air.
    static func floatingProps(map: GameMap, renderer: Renderer) -> [String] {
        var out: [String] = []
        for p in map.props where p.position.y > 0.05 {
            let model = renderer.models.model(p.name)
            let m = float4x4(translation: p.position) * float4x4(rotationY: p.yaw) * float4x4(scale: float3(repeating: p.scale))
            var mn = float3(repeating: .greatestFiniteMagnitude), mx = -mn
            let b = model.bounds
            for x in [b.min.x, b.max.x] {
                for y in [b.min.y, b.max.y] {
                    for z in [b.min.z, b.max.z] {
                        let w = m.transformPoint(float3(x, y, z))
                        mn = simd_min(mn, w)
                        mx = simd_max(mx, w)
                    }
                }
            }
            let reach = AABB(min: mn - float3(repeating: 0.2), max: mx + float3(repeating: 0.2))
            // Its own collider, if it has one, doesn't count as support.
            let own = AABB(min: mn - float3(repeating: 0.001), max: mx + float3(repeating: 0.001))
            let supported = map.world.solids.contains { s in
                s.overlaps(reach) && !(own.contains(s.min) && own.contains(s.max))
            } || map.world.prisms.contains { s in
                s.overlaps(reach) && !(own.contains(s.bounds.min) && own.contains(s.bounds.max))
            }
            // On a map with hills, the ground itself holds things up.
            let onHill = map.terrain.map { abs(mn.y - $0.height((mn.x + mx.x) / 2, (mn.z + mx.z) / 2)) < 0.9 } ?? false
            if !supported && !onHill { out.append("\(p.name) at \(p.position)") }
        }
        return out
    }

    /// Solid or decorative boxes whose top faces overlap at the same height: those would flicker.
    static func coplanarTopFaces(_ map: GameMap) -> Int {
        var conflicts = 0
        let boxes = map.boxes.map(\.box)
        for i in boxes.indices {
            for j in (i + 1)..<boxes.count {
                let a = boxes[i], b = boxes[j]
                guard abs(a.max.y - b.max.y) < 0.0005 else { continue }
                let ou = Swift.min(a.max.x, b.max.x) - Swift.max(a.min.x, b.min.x)
                let ov = Swift.min(a.max.z, b.max.z) - Swift.max(a.min.z, b.min.z)
                if ou > 0.01 && ov > 0.01 {
                    conflicts += 1
                    if conflicts <= 5 { print("overlapping tops: \(map.boxes[i].mat) at \(a.center) and \(map.boxes[j].mat) at \(b.center), height \(a.max.y)") }
                }
            }
        }
        return conflicts
    }

    /// Lists visible map faces that share a plane and overlap: each pair would z-fight.
    static func checkMap() {
        let map = GameMap(id: mapArgument)
        var conflicts = 0
        let boxes = map.boxes
        let eps: Float = 0.0005
        func overlap(_ a0: Float, _ a1: Float, _ b0: Float, _ b1: Float) -> Float { Swift.min(a1, b1) - Swift.max(a0, b0) }
        for i in boxes.indices {
            for j in (i + 1)..<boxes.count {
                let a = boxes[i].box, b = boxes[j].box
                for axis in 0..<3 {
                    let u = (axis + 1) % 3, v = (axis + 2) % 3
                    let ou = overlap(a.min[u], a.max[u], b.min[u], b.max[u])
                    let ov = overlap(a.min[v], a.max[v], b.min[v], b.max[v])
                    guard ou > 0.01, ov > 0.01 else { continue }
                    let sameMax = abs(a.max[axis] - b.max[axis]) < eps
                    let sameMin = abs(a.min[axis] - b.min[axis]) < eps && (axis != 1 || a.min.y > 0.01)
                    if sameMax || sameMin {
                        conflicts += 1
                        if conflicts <= 25 {
                            print("coplanar axis \(axis) \(sameMax ? "max" : "min") \(boxes[i].mat)/\(boxes[j].mat) at \(a.center) & \(b.center), overlap \(ou)x\(ov)")
                        }
                    }
                }
            }
        }
        print("coplanar overlapping faces: \(conflicts)")
    }

    /// Renders pairs of frames a centimetre apart. Stable surfaces barely change; z-fighting flips colour.
    static func flicker(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let map = GameMap(id: mapArgument)
        let items = MapBuilder.buildGeometry(map: map, renderer: renderer)
        let game = Game(map: map)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: items)
        let frame = RenderFrame()
        game.startMatch()
        for s in game.soldiers { s.pos = float3(0, -50, 0) }
        renderer.ui.begin(size: float2(1600, 900))
        // Worked out from each map's own layout: across the roofs from up high, and up at whatever is over the sites.
        let area = map.playArea
        let mid = (area.min + area.max) * 0.5
        let span = Swift.max(area.max.x - area.min.x, area.max.z - area.min.z)
        func looking(from: float3, at: float3) -> (Float, Float) {
            let d = normalize(at - from)
            return (atan2(-d.x, -d.z), asin(d.y))
        }
        var views: [(String, float3, Float, Float)] = []
        for (name, x, z) in [("roofs_ne", Float(1), Float(-1)), ("roofs_nw", -1, -1), ("roofs_se", 1, 1), ("roofs_sw", -1, 1)] {
            let eye = mid + float3(x * span * 0.35, 16 - mid.y, z * span * 0.35)
            let (yaw, pitch) = looking(from: eye, at: float3(mid.x, 3, mid.z))
            views.append((name, eye, yaw, pitch))
        }
        for (name, site) in [("site_a", map.siteA), ("site_b", map.siteB)] {
            for (suffix, offset) in [("", float3(3, 0, 3)), ("_rev", float3(-3, 0, -3))] {
                let foot = site.center + offset
                // Searched from just above the site's floor, or an indoor site puts the camera on its roof.
                let eye = float3(foot.x, map.world.groundHeight(at: float3(foot.x, site.min.y + 2, foot.z)) + 1.65, foot.z)
                let (yaw, _) = looking(from: eye, at: float3(site.center.x, eye.y, site.center.z))
                views.append((name + suffix + "_low", eye, yaw, -0.2))
                views.append((name + suffix + "_up", eye, yaw, 0.35))
            }
        }
        if map.id == .saltline {
            // The original three, so results stay comparable with the first fix.
            views += [("roofs_a", float3(-20, 16, 40), -0.5, -0.45),
                      ("roofs_b", float3(26, 14, 16), 0.4, -0.42),
                      ("ceiling", float3(-30, 1.65, -10), 0.1, 0.35)]
        }
        for (name, p, yaw, pitch) in views {
            for k in 0..<2 {
                presenter.buildFrame(frame, dt: 0)
                frame.vmItems.removeAll()
                frame.vmSkins.removeAll()
                frame.eye = p + float3(Float(k) * 0.01, Float(k) * 0.006, 0)
                frame.yaw = yaw
                frame.pitch = pitch
                if let cb = renderer.render(frame: frame, width: 1600, height: 900) {
                    cb.commit()
                    cb.waitUntilCompleted()
                    renderer.savePNG(to: "\(directory)/\(name)_\(k).png")
                }
            }
        }
    }

    /// How loud things are in the mix, rendered without touching the speakers, since nobody can listen to a test.
    static func audioReport() {
        func decibels(_ v: Float) -> Float { 20 * log10(Swift.max(v, 1e-6)) }
        /// Plays a scene for a few seconds, a frame at a time.
        func render(ownVolume: Float, duckDepth: Float, ownFiring: Bool, crowd: Bool, ownSteps: Float = 0, otherSteps: Float = 0) -> (rms: Float, peak: Float) {
            let audio = AudioSystem(offline: true)
            audio.ownShotVolume = ownVolume
            audio.duckDepth = duckDepth
            let forward = float3(0, 0, -1)
            var result: (rms: Float, peak: Float) = (0, 0)
            var totalSquares: Float = 0, frames: Float = 0
            let seconds = 240
            for frame in 0..<seconds {
                let dt: Float = 1 / 60
                audio.setListener(position: .zero, forward: forward, dt: dt)
                // An AK at its fire rate.
                if ownFiring && frame % 6 == 0 { audio.handle(.shot(.rifle, .zero, own: true)) }
                // A firefight around the player: a shot every other frame from somewhere within 8 to 30 m.
                if crowd && frame % 2 == 0 {
                    let a = randf(0, 2 * .pi), r = randf(8, 30)
                    audio.handle(.shot(.rifle, float3(cos(a) * r, 0, sin(a) * r), own: false))
                }
                if ownSteps > 0 && frame % 20 == 0 { audio.handle(.step(.zero, own: true)) }
                if otherSteps > 0 && frame % 20 == 0 { audio.handle(.step(float3(otherSteps, 0, 0), own: false)) }
                let m = audio.measure(seconds: Double(dt))
                totalSquares += m.rms * m.rms
                frames += 1
                result.peak = Swift.max(result.peak, m.peak)
            }
            result.rms = sqrt(totalSquares / frames)
            return result
        }
        let (oldVolume, newVolume) = (Float(0.62), Float(0.85))
        let ownOld = render(ownVolume: oldVolume, duckDepth: 0, ownFiring: true, crowd: false)
        let ownNew = render(ownVolume: newVolume, duckDepth: 0.5, ownFiring: true, crowd: false)
        let crowdOld = render(ownVolume: 0, duckDepth: 0, ownFiring: true, crowd: true)
        let crowdNew = render(ownVolume: 0, duckDepth: 0.5, ownFiring: true, crowd: true)
        let bothNew = render(ownVolume: newVolume, duckDepth: 0.5, ownFiring: true, crowd: true)
        let crowdIdle = render(ownVolume: 0, duckDepth: 0.5, ownFiring: false, crowd: true)
        let stepOwn = render(ownVolume: 0, duckDepth: 0, ownFiring: false, crowd: false, ownSteps: 1)
        let stepOther = render(ownVolume: 0, duckDepth: 0, ownFiring: false, crowd: false, otherSteps: 5)
        print(String(format: "your shots, before: %.1f dB, now: %.1f dB", decibels(ownOld.rms), decibels(ownNew.rms)))
        print(String(format: "a firefight while you fire, before: %.1f dB, now: %.1f dB; while you don't: %.1f dB", decibels(crowdOld.rms), decibels(crowdNew.rms), decibels(crowdIdle.rms)))
        print(String(format: "your shots above a firefight, before: %+.1f dB, now: %+.1f dB", decibels(ownOld.rms) - decibels(crowdOld.rms), decibels(ownNew.rms) - decibels(crowdNew.rms)))
        print(String(format: "highest peak with both, full scale is 1: %.2f", bothNew.peak))
        print(String(format: "your footsteps %.1f dB, someone's 5 m away %.1f dB, your shots %.1f dB", decibels(stepOwn.rms), decibels(stepOther.rms), decibels(ownNew.rms)))
        // Running water: a riffle and a spillway at a few distances, settled for a few seconds first.
        func water(_ distance: Float, roar: Bool, loudness: Float) -> Float {
            let audio = AudioSystem(offline: true)
            var squares: Float = 0, frames: Float = 0
            for frame in 0..<420 {
                let dt: Float = 1 / 60
                audio.setListener(position: .zero, forward: float3(0, 0, -1), dt: dt)
                let spot = (float3(distance, 0, 0), loudness)
                audio.setWater(babble: roar ? nil : spot, roar: roar ? spot : nil, dt: dt)
                let m = audio.measure(seconds: Double(dt))
                if frame >= 240 {
                    squares += m.rms * m.rms
                    frames += 1
                }
            }
            return decibels(sqrt(squares / frames))
        }
        print(String(format: "a riffle 5 m away %.1f dB, 20 m %.1f dB, 60 m %.1f dB; a quiet stretch 5 m away %.1f dB; the spillway 15 m away %.1f dB, 60 m %.1f dB",
                     water(5, roar: false, loudness: 0.9), water(20, roar: false, loudness: 0.9), water(60, roar: false, loudness: 0.9),
                     water(5, roar: false, loudness: 0.15), water(15, roar: true, loudness: 1), water(60, roar: true, loudness: 1)))
    }

    struct DuelResult {
        var firstShot: Float
        var hitRate: Float
        var headRate: Float
        var medianKill: Float
        var fastestKill: Float
        var underOneSecond: Float
    }

    /// One bot and one target on a bare floor, so that the results are only about aim and nothing gets in the way.
    static func makeDuel(renderer: Renderer) -> (game: Game, target: Soldier, bot: Soldier)? {
        let map = GameMap(id: .saltline)
        _ = MapBuilder.buildGeometry(map: map, renderer: renderer)
        let game = Game(map: map)
        var solo = MatchSettings()
        solo.setBotCount(0, team: .attackers)
        solo.setBotCount(1, team: .defenders)
        game.settings = solo
        game.setupTeams(player: CharacterRoster.fallback, name: "Target")
        let bare = World()
        bare.addSolid(AABB(min: float3(-500, -1, -500), max: float3(500, 0, 500)))
        game.replaceWorldForMeasuring(bare)
        guard let bot = game.soldiers.first(where: { !$0.isPlayer }) else { return nil }
        return (game, game.player, bot)
    }

    /// The bot, already facing the target, against someone sidestepping back and forth: a fight where each side knows
    /// where the other is. The target doesn't shoot back, so this is how long a player has to win.
    static func duel(_ d: (game: Game, target: Soldier, bot: Soldier), difficulty: BotDifficulty, weapon: WeaponKind, armor: Float, range: Float, trials: Int) -> DuelResult {
        let (game, target, bot) = d
        let dt: Float = 1 / 60
        var shots = 0, hits = 0, heads = 0
        var clock: Float = 0
        var firstShot: Float?
        game.onNetEvent = { e in
            switch e {
            case .shot(let s, _, _, _):
                if Int(s) == bot.id {
                    shots += 1
                    if firstShot == nil { firstShot = clock }
                }
            case .hitSmoke(_, _, let headshot):
                hits += 1
                if headshot { heads += 1 }
            default:
                break
            }
        }
        var kills: [Float] = []
        var firsts: [Float] = []
        for _ in 0..<trials {
            game.startMatch()
            game.phase = .live
            game.timeLeft = 1000
            target.hasBomb = false
            bot.hasBomb = false
            target.pos = .zero
            target.vel = .zero
            target.armor = armor
            target.health = 100
            target.alive = true
            bot.alive = true
            bot.health = 100
            bot.skill = difficulty.skill
            bot.botSkills = difficulty.byAim
            bot.pos = float3(range, 0, 0)
            bot.vel = .zero
            bot.yaw = .pi / 2
            bot.pitch = 0
            bot.primary = nil
            bot.give(weapon)
            bot.drawT = 0
            bot.cooldown = 0
            bot.brain?.reset()
            clock = 0
            firstShot = nil
            var side: Float = Bool.random() ? 1 : -1
            var nextTurn = randf(0.35, 0.7)
            while target.alive && clock < 8 {
                nextTurn -= dt
                if nextTurn <= 0 {
                    side = -side
                    nextTurn = randf(0.35, 0.7)
                }
                var cmd = UserCmd(yaw: 0, pitch: 0)
                cmd.strafe = side
                game.update(dt: dt, playerCmd: cmd)
                clock += dt
            }
            kills.append(target.alive ? 99 : clock)
            if let f = firstShot { firsts.append(f) }
        }
        game.onNetEvent = nil
        kills.sort()
        return DuelResult(firstShot: firsts.reduce(0, +) / Float(Swift.max(firsts.count, 1)),
                          hitRate: Float(hits) / Float(Swift.max(shots, 1)),
                          headRate: Float(heads) / Float(Swift.max(hits, 1)),
                          medianKill: kills[kills.count / 2],
                          fastestKill: kills[kills.count / 10],
                          underOneSecond: Float(kills.filter { $0 < 1 }.count) / Float(kills.count))
    }

    static func duelReport() {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device), let d = makeDuel(renderer: renderer) else { return }
        print(String(format: "%-7@ %-16@ %5@ %8@ %6@ %6@ %8@ %8@ %8@", "bot" as NSString, "weapon" as NSString, "range" as NSString, "1st shot" as NSString, "hit" as NSString, "head" as NSString, "kill p50" as NSString, "fastest" as NSString, "under 1s" as NSString))
        for difficulty in BotDifficulty.allCases {
            for (name, weapon, armor) in [("rifle", WeaponDef.teamRifle(d.bot.team), Float(100)), ("pistol, armor", WeaponKind.pistol, Float(100)), ("pistol, no armor", WeaponKind.pistol, Float(0))] {
                for range in [Float(3), 6, 12, 25] {
                    let r = duel(d, difficulty: difficulty, weapon: weapon, armor: armor, range: range, trials: 300)
                    print(String(format: "%-7@ %-16@ %4.0fm %7.2fs %5.0f%% %5.0f%% %7.2fs %7.2fs %7.0f%%", difficulty.label as NSString, name as NSString, range, r.firstShot, r.hitRate * 100, r.headRate * 100, r.medianKill, r.fastestKill, r.underOneSecond * 100))
                }
            }
        }
    }

    /// How crowded the bots are over whole rounds, and whether the rounds still play out. Needs no GPU time.
    static func spreadReport() {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        let map = GameMap(id: mapArgument)
        _ = MapBuilder.buildGeometry(map: map, renderer: renderer)
        let game = Game(map: map)
        game.playerAutopilot = true
        applyBotArgument(game)
        game.setupTeams(player: CharacterRoster.fallback)
        // `--difficulty hard` and so on, for telling what comes from aim and what from anything else.
        if let i = CommandLine.arguments.firstIndex(of: "--difficulty"), i + 1 < CommandLine.arguments.count,
           let difficulty = BotDifficulty.allCases.first(where: { $0.label.lowercased() == CommandLine.arguments[i + 1] }) {
            for s in game.soldiers {
                s.skill = difficulty.skill
                s.botSkills = difficulty.byAim
            }
        }
        game.startMatch()
        game.phaseTime = 0
        game.roundLog.removeAll()
        var aliveAt: [Int: (attackers: Int, defenders: Int, rounds: Int)] = [:]
        var plants = 0, wasPlanted = false
        struct Bucket {
            var samples = 0, soldierSamples = 0
            var overlapping = 0, near = 0, packed = 0, largest = 0, places = 0
        }
        var buckets: [String: Bucket] = [:]
        func sample(_ list: [Soldier], into key: String) {
            guard !list.isEmpty else { return }
            var b = buckets[key] ?? Bucket()
            b.samples += 1
            b.soldierSamples += list.count
            var cells = Set<Int>()
            for s in list {
                var close = 0, closer = 0
                for o in list where o !== s {
                    let d = length(float2(s.pos.x - o.pos.x, s.pos.z - o.pos.z))
                    if d < 1 { closer += 1 }
                    if d < 2.5 { close += 1 }
                }
                b.overlapping += closer
                b.near += close
                if close >= 4 { b.packed += 1 }
                cells.insert(Int(floor(s.pos.x / 6)) * 1000 + Int(floor(s.pos.z / 6)))
            }
            b.places += cells.count
            // The biggest group of soldiers, each within 2 m of the next.
            var seen = Set<Int>(), biggest = 0
            for s in list where !seen.contains(s.id) {
                var stack = [s], size = 0
                seen.insert(s.id)
                while let c = stack.popLast() {
                    size += 1
                    for o in list where !seen.contains(o.id) && length(float2(c.pos.x - o.pos.x, c.pos.z - o.pos.z)) < 2 {
                        seen.insert(o.id)
                        stack.append(o)
                    }
                }
                biggest = Swift.max(biggest, size)
            }
            b.largest += biggest
            buckets[key] = b
        }
        let rounds = 10
        var steps = 0, finished = 0, last = game.roundNumber, firstKillTotal: Float = 0, firstKills = 0, killsAtRoundStart = 0, sawKill = false
        while finished < rounds && !game.matchOver && steps < 60 * 60 * 40 {
            game.update(dt: 1 / 60, playerCmd: nil)
            steps += 1
            if game.roundNumber != last {
                last = game.roundNumber
                finished += 1
                killsAtRoundStart = game.statsKills
                sawKill = false
            }
            guard game.phase == .live || game.phase == .planted else { continue }
            let elapsed = Game.roundTime - game.timeLeft
            if !sawKill && game.statsKills > killsAtRoundStart {
                sawKill = true
                firstKillTotal += elapsed
                firstKills += 1
            }
            if game.bombPlanted && !wasPlanted { plants += 1 }
            wasPlanted = game.bombPlanted
            if steps % 60 == 0 && Int(elapsed) % 10 == 0 {
                let slot = Int(elapsed)
                var entry = aliveAt[slot] ?? (0, 0, 0)
                entry.attackers += game.soldiers.filter { $0.alive && $0.team == .attackers }.count
                entry.defenders += game.soldiers.filter { $0.alive && $0.team == .defenders }.count
                entry.rounds += 1
                aliveAt[slot] = entry
            }
            if steps % 15 == 0 {
                let alive = game.soldiers.filter(\.alive)
                let attackers = alive.filter { $0.team == .attackers }, defenders = alive.filter { $0.team == .defenders }
                sample(attackers, into: elapsed < 30 ? "attackers, first 30 s" : "attackers, later")
                sample(defenders, into: elapsed < 30 ? "defenders, first 30 s" : "defenders, later")
            }
        }
        print("map \(map.id.rawValue), \(game.soldiers.count) soldiers; places: site A \(game.sitePlaces[0].count), site B \(game.sitePlaces[1].count), lane ends \(game.laneEndPlaces.map(\.count))")
        print(String(format: "%-24@ %9@ %9@ %8@ %8@ %8@", "" as NSString, "under 1 m" as NSString, "in 2.5 m" as NSString, "packed" as NSString, "biggest" as NSString, "places" as NSString))
        for key in buckets.keys.sorted() {
            let b = buckets[key]!
            let n = Double(Swift.max(b.soldierSamples, 1)), m = Double(Swift.max(b.samples, 1))
            print(String(format: "%-24@ %9.2f %9.2f %7.0f%% %8.1f %8.1f", key as NSString, Double(b.overlapping) / n, Double(b.near) / n, Double(b.packed) / n * 100, Double(b.largest) / m, Double(b.places) / m))
        }
        print("alive by time, attackers/defenders: " + aliveAt.keys.sorted().map { key in
            let e = aliveAt[key]!
            return "\(key)s \(e.attackers / Swift.max(e.rounds, 1))/\(e.defenders / Swift.max(e.rounds, 1))"
        }.joined(separator: "  "))
        print("charge planted in \(plants) of \(game.roundLog.count) rounds")
        let reasons = Dictionary(grouping: game.roundLog) { line -> String in
            line.components(separatedBy: " - ").last?.components(separatedBy: " |").first ?? "?"
        }.mapValues(\.count)
        print("\(game.roundLog.count) rounds, scores \(game.scores), kills \(game.statsKills), stuck \(game.statsStuckEvents - game.statsStuckFighting) + \(game.statsStuckFighting) in fights, \(steps / 60) s, first kill at \(String(format: "%.0f", firstKillTotal / Float(Swift.max(firstKills, 1)))) s, \(reasons)")
    }

    /// The same moment of a real fight seen through each spectator camera, overlay and all.
    static func spectateShots(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let map = GameMap(id: mapArgument)
        let items = MapBuilder.buildGeometry(map: map, renderer: renderer)
        let game = Game(map: map)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: items)
        let hud = HUD(game: game)
        hud.inputName = { InputCode.label(ControlSettings().keyboardCode($0)) }
        let frame = RenderFrame()
        game.playerAutopilot = true
        applyBotArgument(game)
        game.setupTeams(player: CharacterRoster.fallback)
        game.startMatch()
        game.phaseTime = 0
        for _ in 0..<(60 * 22) {
            game.update(dt: 1 / 60, playerCmd: nil)
            presenter.buildFrame(frame, dt: 1 / 60)
        }
        game.player.alive = false
        func shot(_ name: String) {
            presenter.buildFrame(frame, dt: 1 / 60)
            hud.spectate = presenter.spectateStatus
            renderer.ui.begin(size: float2(1600, 900))
            hud.draw(renderer.ui, dt: 1 / 60, cameraYaw: frame.yaw)
            if let cb = renderer.render(frame: frame, width: 1600, height: 900) {
                cb.commit()
                cb.waitUntilCompleted()
                renderer.savePNG(to: "\(directory)/\(name).png")
            }
        }
        presenter.spectateMode = .firstPerson
        shot("just_died")
        // The two seconds of falling, seen from inside the head: 0.3, 0.8, 1.3 and 2 seconds in.
        for (name, frames) in [("falling_03", 17), ("falling_08", 30), ("falling_13", 30), ("falling_20", 42)] {
            for _ in 0..<(frames - 1) { presenter.buildFrame(frame, dt: 1 / 60) }
            shot(name)
        }
        presenter.spectateNext()
        shot("first_person")
        presenter.spectateMode = .thirdPerson
        shot("third_person")
        presenter.spectateMode = .free
        shot("free_start")
        presenter.flyFreeCamera(look: float2(0, -0.5), move: float3(0, 1, -1), fast: true, dt: 0.6)
        shot("free_flown")
        // Watching a teammate with each gun: in the warehouse's shade, or on Foundry by site A's furnace, beside its glow.
        presenter.spectateMode = .firstPerson
        let furnace = mapArgument == .foundry
        if furnace, let bare = game.soldiers.first(where: { $0.team == game.player.team && !$0.isPlayer }) {
            // (Someone with bare arms, whose skin the light falls on.)
            for s in game.soldiers where s.team == game.player.team && s !== bare && !s.isPlayer { s.alive = false }
            bare.alive = true
            bare.health = 100
            game.characterIDs[bare.id] = "sable"
        }
        for (name, kind) in HandCheck.guns where kind != .frag {
            presenter.buildFrame(frame, dt: 1 / 60)
            guard let s = presenter.spectated, s.alive else { break }
            s.give(kind)
            s.slot = Soldier.slot(for: kind)
            s.pos = furnace ? float3(-20.3, 0, 28.7) : float3(-35.5, 0, -9.5)
            s.pos.y = game.world.groundHeight(at: s.pos + float3(0, 2, 0))
            if furnace { s.yaw = 1.866 }
            s.vel = .zero
            s.pitch = 0
            s.drawT = 0
            s.reloadT = 0
            for _ in 0..<90 { presenter.buildFrame(frame, dt: 1 / 60) }
            shot((furnace ? "furnace_" : "shade_") + name)
        }
    }

    /// A real round fought through to its end, then the cards at each stage of coming in, overlay and all. Also what
    /// each frame of them costs against the same view without them.
    static func highlightShots(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let map = GameMap(id: mapArgument)
        let items = MapBuilder.buildGeometry(map: map, renderer: renderer)
        let game = Game(map: map)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: items)
        let hud = HUD(game: game)
        hud.portrait = { renderer.portraitTexture($0) }
        hud.inputName = { InputCode.label(ControlSettings().keyboardCode($0)) }
        let frame = RenderFrame()
        game.playerAutopilot = true
        applyBotArgument(game)
        game.setupTeams(player: CharacterRoster.fallback)
        game.startMatch()
        game.phaseTime = 0
        let dt: Float = 1 / 60
        var steps = 0
        while game.phase != .ended && steps < 60 * 150 {
            game.update(dt: dt, playerCmd: nil)
            steps += 1
        }
        print("round over after \(steps / 60) s: \(game.banner), \(game.bannerSub)")
        for h in game.highlights {
            let s = game.soldiers[Int(h.soldier)]
            print("\(h.kind.word): \(s.name) (\(s.team.name), \(game.portraitOutfit(of: h))) - \(h.kills) kills, \(h.damage) damage, \(h.headshots) headshots")
        }
        func draw(save name: String?) -> Double {
            presenter.buildFrame(frame, dt: dt)
            hud.spectate = presenter.spectateStatus
            renderer.ui.begin(size: float2(1600, 900))
            hud.draw(renderer.ui, dt: dt, cameraYaw: frame.yaw)
            let start = CACurrentMediaTime()
            guard let cb = renderer.render(frame: frame, width: 3840, height: 2160) else { return 0 }
            cb.commit()
            cb.waitUntilCompleted()
            let cost = (CACurrentMediaTime() - start) * 1000
            if let name = name { renderer.savePNG(to: "\(directory)/\(name).png") }
            return cost
        }
        var before = 0.0
        for i in 0..<40 {
            let c = draw(save: i == 39 ? "banner" : nil)
            if i >= 20 { before += c / 20 }
        }
        var marks: [(Float, String)] = [(0.35, "a_rising"), (0.62, "b_flipping"), (1.05, "c_landed"), (1.75, "d_counting"), (3.5, "e_settled"), (6.3, "f_leaving")]
        var during = 0.0, samples = 0
        var shotsAtCards: Int?
        while let age = game.highlightAge ?? (game.phaseTime > Game.highlightTime ? 0 : nil) {
            game.update(dt: dt, playerCmd: nil)
            guard let now = game.highlightAge else { continue }
            if shotsAtCards == nil { shotsAtCards = game.statsShots }
            let name = now >= (marks.first?.0 ?? .infinity) ? marks.removeFirst().1 : nil
            let c = draw(save: name)
            if now > 1.5 && now < 6 {
                during += c
                samples += 1
            }
            _ = age
        }
        print("shots fired behind the cards: \(game.statsShots - (shotsAtCards ?? game.statsShots))")
        // The player's own card, a very long name and a round with two cards, in a wide window and a narrow one.
        let other = game.soldiers.first { $0 !== game.player }!
        other.name = "Maximilian Featherstonehaugh"
        for s in game.soldiers { s.alive = true }
        game.phase = .ended
        game.phaseTime = 3
        game.highlights = [
            RoundHighlight(kind: .kills, soldier: UInt8(game.player.id), kills: 12, damage: 1140, headshots: 7),
            RoundHighlight(kind: .damage, soldier: UInt8(other.id), kills: 9, damage: 1262, headshots: 3),
        ]
        _ = draw(save: "g_you_two_cards")
        game.highlights.append(RoundHighlight(kind: .headshots, soldier: UInt8(game.player.id), kills: 12, damage: 1140, headshots: 7))
        for _ in 0..<2 { presenter.buildFrame(frame, dt: dt) }
        renderer.ui.begin(size: float2(1100, 900))
        hud.draw(renderer.ui, dt: dt, cameraYaw: frame.yaw)
        if let cb = renderer.render(frame: frame, width: 1650, height: 1350) {
            cb.commit()
            cb.waitUntilCompleted()
            renderer.savePNG(to: "\(directory)/h_narrow_window.png")
        }
        // What you earned, alive and dead. Toasts sit over the money, so they're shown after the cards are done.
        game.highlights.removeAll()
        game.phase = .live
        game.phaseTime = 0
        game.moneyToasts = [
            MoneyToast(amount: 300, reason: .kill, age: 1.2),
            MoneyToast(amount: 500, reason: .plant, age: 0.9),
            MoneyToast(amount: 500, reason: .detonation, age: 0.6),
            MoneyToast(amount: 3250, reason: .roundWon, age: 0.5),
        ]
        _ = draw(save: "i_money_alive")
        game.player.alive = false
        _ = draw(save: "j_money_dead")
        game.player.alive = true

        // The end of a match: the best of the whole match, then the worst kills-to-deaths ratio on its own.
        game.moneyToasts.removeAll()
        let kills = [14, 9, 3, 11, 6, 2, 8, 12, 5, 7], deaths = [6, 10, 13, 8, 9, 15, 7, 9, 11, 10]
        for (i, s) in game.soldiers.enumerated() {
            s.matchKills = kills[i % kills.count]
            s.deaths = deaths[i % deaths.count]
            s.matchDamage = Float(s.matchKills * 96 + i * 13)
            s.matchHeadshots = s.matchKills / 2 + (i == 3 ? 6 : 0)
            s.alive = true
        }
        game.matchOver = true
        game.banner = "ATTACKERS WIN THE MATCH"
        game.bannerColor = Team.attackers.color
        game.highlights = game.matchHighlights()
        game.phase = .ended
        for h in game.highlights {
            let s = game.soldiers[Int(h.soldier)]
            print("match \(h.kind == .worstKD ? "worst" : "most") \(h.kind.word): \(s.name) - \(h.kills) kills, \(h.deaths) deaths, \(h.damage) damage, \(h.headshots) headshots")
        }
        let worstMarks: [(Float, String)] = [
            (3.5, "k_match_best"), (Game.highlightTime + 0.7, "l_worst_falling"), (Game.highlightTime + 1.6, "m_worst_swinging"),
            (Game.highlightTime + 3.2, "n_worst_hanging"), (Game.highlightTime + Game.worstTime - 0.2, "o_worst_leaving"),
        ]
        for (at, name) in worstMarks {
            game.phaseTime = game.cardsTime - at
            for i in 0..<3 { _ = draw(save: i == 2 ? name : nil) }
        }
        game.highlights.removeAll()
        game.matchOver = false
        print(String(format: "GPU time per frame at 4K: %.1f ms before the cards, %.1f ms with them", before, during / Double(Swift.max(samples, 1))))
    }

    /// Every prop on every map against its model as drawn: how far its collision stands off the model's surface (an
    /// invisible wall), as it was (one box round the whole model, square to the map) and as fitted now
    /// (`PropCollider`), and how far the model now sticks out of its collision anywhere. Measured slice by slice
    /// against the model's own triangles. The buildings need no measuring: each box is drawn as its collider.
    static func collisionReport() {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        typealias Tri = (float3, float3, float3)
        /// Where the surface crosses the height `y`.
        func section(_ tris: [Tri], at y: Float) -> [(float2, float2)] {
            var segments: [(float2, float2)] = []
            for (a, b, c) in tris {
                var ends: [float2] = []
                for (p, q) in [(a, b), (b, c), (c, a)] where (p.y - y) * (q.y - y) < 0 {
                    let r = p + (q - p) * ((y - p.y) / (q.y - p.y))
                    ends.append(float2(r.x, r.z))
                }
                if ends.count == 2 { segments.append((ends[0], ends[1])) }
            }
            return segments
        }
        func distance(_ p: float2, _ segments: [(float2, float2)]) -> Float {
            var best = Float.greatestFiniteMagnitude
            for (a, b) in segments {
                let ab = b - a
                let t = simd_clamp(dot(p - a, ab) / Swift.max(dot(ab, ab), 1e-12), 0, 1)
                best = Swift.min(best, length(p - (a + ab * t)))
            }
            return best
        }
        /// The model's surface as points about a centimetre apart, filed in 5 cm cells, to find how far a point is from it.
        final class Surface {
            static let cell: Float = 0.05
            var cells: [SIMD3<Int32>: [float3]] = [:]
            static func key(_ p: float3) -> SIMD3<Int32> {
                SIMD3(Int32((p.x / cell).rounded(.down)), Int32((p.y / cell).rounded(.down)), Int32((p.z / cell).rounded(.down)))
            }
            init(_ tris: [Tri]) {
                for (a, b, c) in tris {
                    let n = Swift.max(1, Int(Swift.max(length(b - a), length(c - a), length(c - b)) / 0.01))
                    for i in 0...n {
                        for j in 0...(n - i) {
                            let p = a + (b - a) * (Float(i) / Float(n)) + (c - a) * (Float(j) / Float(n))
                            cells[Surface.key(p), default: []].append(p)
                        }
                    }
                }
            }
            /// From a point to the nearest bit of surface, searching out shell by shell to `limit`.
            func distance(_ p: float3, limit: Float = 1.5) -> Float {
                let k = Surface.key(p)
                var best = Float.greatestFiniteMagnitude
                for r in 0...Int32(limit / Surface.cell) {
                    for x in -r...r {
                        for y in -r...r {
                            for z in -r...r where Swift.max(abs(x), abs(y), abs(z)) == r {
                                for q in cells[k &+ SIMD3(x, y, z)] ?? [] { best = Swift.min(best, length(q - p)) }
                            }
                        }
                    }
                    // Anything in a further shell is at least this far away.
                    if best <= Float(r) * Surface.cell { break }
                }
                return Swift.min(best, limit)
            }
        }
        /// The furthest any part of the collision's surface is from the model, in three dimensions: points every 2 cm
        /// round the sides of each piece at every 2.5 cm of height, and over its top, leaving out what's inside another piece.
        func wall(_ prisms: [Prism], _ surface: Surface) -> Float {
            func covered(_ p: float3, but own: Int) -> Bool {
                prisms.indices.contains { i in
                    i != own && p.y > prisms[i].y0 + 0.001 && p.y < prisms[i].y1 - 0.001
                        && PropCollider.distance(float2(p.x, p.z), to: prisms[i].points) == 0
                }
            }
            var worst: Float = 0
            for (n, pr) in prisms.enumerated() {
                let rows = Swift.max(1, Int((pr.y1 - pr.y0) / 0.025))
                for row in 0...rows {
                    let y = pr.y0 + (pr.y1 - pr.y0) * Float(row) / Float(rows)
                    for i in pr.points.indices {
                        let a = pr.points[i], b = pr.points[(i + 1) % pr.points.count]
                        let steps = Swift.max(1, Int(length(b - a) / 0.02))
                        for s in 0..<steps {
                            let q = a + (b - a) * (Float(s) / Float(steps))
                            let p = float3(q.x, y, q.y)
                            if !covered(p, but: n) { worst = Swift.max(worst, surface.distance(p)) }
                        }
                    }
                }
                // The top, on a 4 cm grid within the outline
                var x = pr.bounds.min.x
                while x <= pr.bounds.max.x {
                    var z = pr.bounds.min.z
                    while z <= pr.bounds.max.z {
                        let p = float3(x, pr.y1, z)
                        if PropCollider.distance(float2(x, z), to: pr.points) == 0 && !covered(p + float3(0, 0.002, 0), but: n) {
                            worst = Swift.max(worst, surface.distance(p))
                        }
                        z += 0.04
                    }
                    x += 0.04
                }
            }
            return worst
        }
        /// The furthest the model's surface reaches outside the collision, every 5 cm up.
        func outside(_ prisms: [Prism], _ tris: [Tri], from y0: Float, to y1: Float) -> Float {
            var worst: Float = 0
            var y = y0 + 0.025
            while y < y1 {
                let here = prisms.filter { $0.y0 <= y && $0.y1 >= y }
                for (a, b) in section(tris, at: y) {
                    for p in [a, b] { worst = Swift.max(worst, here.map { PropCollider.distance(p, to: $0.points) }.min() ?? 1) }
                }
                y += 0.05
            }
            return worst
        }

        // `--collision-dump <dir>`: each model's surface cut every 5 cm and its fitted prisms, in its own space, as JSON.
        var dumpDir: String?
        if let i = CommandLine.arguments.firstIndex(of: "--collision-dump"), i + 1 < CommandLine.arguments.count {
            dumpDir = CommandLine.arguments[i + 1]
            try? FileManager.default.createDirectory(atPath: dumpDir!, withIntermediateDirectories: true)
        }
        var dumped = Set<String>()
        var rows: [(map: MapID, name: String, at: float3, yaw: Float, before: Float, now: Float, out: Float, pieces: Int)] = []
        var known: [String: (Float, Float, Float, Int)] = [:]
        var pending: [(key: String, model: Model, m: float4x4)] = []
        for id in MapID.allCases {
            let map = GameMap(id: id)
            let start = Date()
            _ = MapBuilder.buildGeometry(map: map, renderer: renderer)
            print(String(format: "%@: %d props, %d boxes and %d prisms of collision, built in %.1f s", id.title, map.props.count,
                         map.world.solids.count, map.world.prisms.count, Date().timeIntervalSince(start)))
            for p in map.props where p.solid {
                let model = renderer.models.model(p.name)
                if let dir = dumpDir, dumped.insert(p.name).inserted {
                    let tris = PropCollider.triangles(model)
                    var cuts: [[String: Any]] = []
                    var y = model.bounds.min.y + 0.025
                    while y < model.bounds.max.y {
                        cuts.append(["y": y, "segments": section(tris, at: y).map { [$0.0.x, $0.0.y, $0.1.x, $0.1.y] }])
                        y += 0.05
                    }
                    let prisms = PropCollider.fit(model).map { ["y0": $0.y0, "y1": $0.y1, "points": $0.points.map { [$0.x, $0.y] }] as [String: Any] }
                    let b = model.bounds
                    let json: [String: Any] = ["name": p.name, "box": [b.min.x, b.min.y, b.min.z, b.max.x, b.max.y, b.max.z], "cuts": cuts, "prisms": prisms,
                                               "triangles": tris.map { [$0.0.x, $0.0.y, $0.0.z, $0.1.x, $0.1.y, $0.1.z, $0.2.x, $0.2.y, $0.2.z] }]
                    if let data = try? JSONSerialization.data(withJSONObject: json) {
                        try? data.write(to: URL(fileURLWithPath: "\(dir)/\(p.name).json"))
                    }
                }
                let m = float4x4(translation: p.position) * float4x4(rotationY: p.yaw) * float4x4(scale: float3(repeating: p.scale))
                let key = "\(p.name) \(p.yaw) \(p.scale)"
                if known[key] == nil { known[key] = (-1, 0, 0, 0) }
                pending.append((key, model, m))
                rows.append((id, p.name, p.position, p.yaw * 180 / .pi, 0, 0, 0, 0))
            }
        }
        // Each model at each turn and size once, all at the same time.
        let unique = Dictionary(pending.map { ($0.key, ($0.model, $0.m)) }, uniquingKeysWith: { a, _ in a })
        let keys = Array(unique.keys)
        var results = [(Float, Float, Float, Int)](repeating: (0, 0, 0, 0), count: keys.count)
        results.withUnsafeMutableBufferPointer { out in
            DispatchQueue.concurrentPerform(iterations: keys.count) { i in
                let (model, m) = unique[keys[i]]!
                let tris = PropCollider.triangles(model).map { (m.transformPoint($0.0), m.transformPoint($0.1), m.transformPoint($0.2)) }
                var lo = float3(repeating: .greatestFiniteMagnitude), hi = -lo
                for (a, b, c) in tris { lo = simd_min(lo, simd_min(a, simd_min(b, c))); hi = simd_max(hi, simd_max(a, simd_max(b, c))) }
                let box = Prism(points: [float2(lo.x, lo.z), float2(hi.x, lo.z), float2(hi.x, hi.z), float2(lo.x, hi.z)], y0: lo.y, y1: hi.y)
                let fitted = PropCollider.placed(model, at: m)
                let surface = Surface(tris)
                out[i] = (wall([box], surface), wall(fitted, surface), outside(fitted, tris, from: lo.y, to: hi.y), fitted.count)
            }
        }
        for (i, key) in keys.enumerated() { known[key] = results[i] }
        for i in rows.indices {
            let k = known[pending[i].key]!
            rows[i].before = k.0
            rows[i].now = k.1
            rows[i].out = k.2
            rows[i].pieces = k.3
        }
        rows.sort { $0.before > $1.before }
        print("\nprop                          map        where           turned   invisible wall before -> now   model outside now   pieces")
        for r in rows {
            print(String(format: "%-29@ %-10@ (%6.1f, %6.1f)  %5.0f°   %6.1f cm -> %4.1f cm          %4.1f cm          %2d",
                         r.name as NSString, r.map.title as NSString, r.at.x, r.at.z, r.yaw, r.before * 100, r.now * 100, r.out * 100, r.pieces))
        }
        let names = Set(rows.map(\.name))
        print(String(format: "\n%d props (%d different models). Invisible walls over 5 cm: %d before, %d now; worst %.1f cm before, %.1f cm now. The model sticks out of its collision by %.1f cm at most.",
                     rows.count, names.count, rows.filter { $0.before > 0.05 }.count, rows.filter { $0.now > 0.05 }.count,
                     (rows.map(\.before).max() ?? 0) * 100, (rows.map(\.now).max() ?? 0) * 100, (rows.map(\.out).max() ?? 0) * 100))
    }

    /// Whole rounds of real fighting with sound on (muted), paced like a 60 Hz display and timed phase by phase.
    /// `--bench` only ever sees the run-up to the first fight, and has no audio at all.
    static func fightBench() {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        let map = GameMap(id: mapArgument)
        let items = MapBuilder.buildGeometry(map: map, renderer: renderer)
        let game = Game(map: map)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: items)
        let hud = HUD(game: game)
        let frame = RenderFrame()
        let audio = AudioSystem()
        audio.muted = true
        var audioTime = 0.0, sounds = 0
        game.onSound = { s in
            let t = CACurrentMediaTime()
            audio.handle(s)
            audioTime += CACurrentMediaTime() - t
            sounds += 1
        }
        game.playerAutopilot = true
        applyBotArgument(game)
        game.setupTeams(player: CharacterRoster.fallback)
        game.startMatch()
        game.phaseTime = 0
        let seconds = Int(ProcessInfo.processInfo.environment["STRIKE_BENCH_SECONDS"] ?? "") ?? 120
        print("map \(map.id.rawValue), \(game.soldiers.count) soldiers, \(map.world.solids.count) solids, \(seconds) s at 3840x2160")
        var phases: [String: [Double]] = [:]
        var soundCounts: [Int] = []
        let (w, h) = (3840, 2160)
        var next = CACurrentMediaTime()
        for _ in 0..<(seconds * 60) {
            autoreleasepool {
                audioTime = 0
                sounds = 0
                let t0 = CACurrentMediaTime()
                game.update(dt: 1 / 60, playerCmd: nil)
                let t1 = CACurrentMediaTime()
                presenter.buildFrame(frame, dt: 1 / 60)
                audio.setListener(position: frame.eye, forward: viewForward(yaw: frame.yaw, pitch: frame.pitch), dt: 1 / 60)
                let t2 = CACurrentMediaTime()
                renderer.ui.begin(size: float2(1600, 900))
                hud.draw(renderer.ui, dt: 1 / 60, cameraYaw: frame.yaw)
                let t3 = CACurrentMediaTime()
                guard let cb = renderer.render(frame: frame, width: w, height: h) else { return }
                let t4 = CACurrentMediaTime()
                cb.commit()
                cb.waitUntilCompleted()
                let t5 = CACurrentMediaTime()
                phases["1 sim without audio", default: []].append(t1 - t0 - audioTime)
                phases["2 audio calls", default: []].append(audioTime)
                phases["3 pose + frame", default: []].append(t2 - t1)
                phases["4 hud", default: []].append(t3 - t2)
                phases["5 render encode", default: []].append(t4 - t3)
                phases["6 gpu wait", default: []].append(t5 - t4)
                phases["7 CPU (main thread)", default: []].append(t4 - t0)
                phases["8 whole frame", default: []].append(t5 - t0)
                soundCounts.append(sounds)
                next += 1.0 / 60
                let now = CACurrentMediaTime()
                if next > now { Thread.sleep(forTimeInterval: next - now) } else { next = now }
            }
        }
        print(String(format: "%-22@ %8@ %8@ %8@ %8@ %8@", "phase (ms)" as NSString, "mean" as NSString, "p50" as NSString, "p95" as NSString, "p99" as NSString, "worst" as NSString))
        for key in phases.keys.sorted() {
            let v = phases[key]!.sorted()
            func pct(_ q: Double) -> Double { v[Swift.min(v.count - 1, Int(Double(v.count) * q))] * 1000 }
            print(String(format: "%-22@ %8.2f %8.2f %8.2f %8.2f %8.2f", key as NSString, v.reduce(0, +) / Double(v.count) * 1000, pct(0.5), pct(0.95), pct(0.99), pct(0.999999)))
        }
        let whole = phases["8 whole frame"]!
        func over(_ ms: Double) -> Double { Double(whole.filter { $0 * 1000 > ms }.count) / Double(whole.count) * 100 }
        print(String(format: "frames over 16.7 ms: %.1f%%, over 33 ms: %.1f%%, over 100 ms: %.2f%%", over(16.7), over(33.3), over(100)))
        let nav = game.nav
        print(String(format: "path searches: %.1f per frame, %.0f cells per search", Double(nav.statSearches) / Double(whole.count), Double(nav.statExpanded) / Double(Swift.max(nav.statSearches, 1))))
        let sortedSounds = soundCounts.sorted()
        print("sounds per frame: mean \(String(format: "%.1f", Double(soundCounts.reduce(0, +)) / Double(soundCounts.count))), p99 \(sortedSounds[sortedSounds.count * 99 / 100]), most \(sortedSounds.last ?? 0)")
    }

    /// Measures full frame cost (simulation, pose building, GPU) during a live 5v5 round.
    static func benchmark() {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        let map = GameMap(id: mapArgument)
        let items = MapBuilder.buildGeometry(map: map, renderer: renderer)
        let game = Game(map: map)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: items)
        let hud = HUD(game: game)
        let frame = RenderFrame()
        game.playerAutopilot = true
        applyBotArgument(game)
        game.setupTeams(player: CharacterRoster.fallback)
        game.startMatch()
        game.phaseTime = 0
        print("GPU: \(device.name), \(game.soldiers.count) soldiers")
        for (w, h) in [(1600, 900), (3200, 1800)] {
            var cpu = 0.0, total = 0.0, worst = 0.0
            let n = 400
            for _ in 0..<n {
                let t0 = CACurrentMediaTime()
                game.update(dt: 1 / 60, playerCmd: nil)
                presenter.buildFrame(frame, dt: 1 / 60)
                renderer.ui.begin(size: float2(1600, 900))
                hud.draw(renderer.ui, dt: 1 / 60, cameraYaw: frame.yaw)
                guard let cb = renderer.render(frame: frame, width: w, height: h) else { continue }
                let t1 = CACurrentMediaTime()
                cb.commit()
                cb.waitUntilCompleted()
                let t2 = CACurrentMediaTime()
                cpu += t1 - t0
                total += t2 - t0
                worst = Swift.max(worst, t2 - t0)
            }
            print(String(format: "%dx%d: %.2f ms per frame (%.0f FPS), CPU side %.2f ms, worst %.1f ms", w, h, total / Double(n) * 1000, Double(n) / total, cpu / Double(n) * 1000, worst * 1000))
        }
    }

    /// Writes a set of PNGs to `directory`: fixed vantage points, a weapon gallery, and live gameplay.
    /// `--anim-shots <dir>`: one soldier, from the side and the front, through a cycle of each kind of movement:
    /// running, walking, strafing, diagonals, backing up and crouching, a jump from take-off to landing, and stairs.
    /// Each sequence is a numbered row of frames, `<name>_<n>.png`.
    static func animShots(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let map = GameMap(id: mapArgument)
        let game = Game(map: map)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: MapBuilder.buildGeometry(map: map, renderer: renderer))
        let frame = RenderFrame()
        game.setupTeams(player: CharacterRoster.fallback)
        game.startMatch()
        game.playerAutopilot = true
        guard let model = game.soldiers.first(where: { !$0.isPlayer }) else { return }
        for s in game.soldiers where s !== model { s.pos = float3(0, -50, 0) }
        model.give(WeaponDef.teamRifle(model.team))
        model.drawT = 0
        let spot = float3(0, 0, 22)
        let rig = renderer.rig
        for name in ["UAL_Walk", "UAL_Jog", "UAL_CrouchWalk", "Walk", "Run"] {
            guard let clip = rig.clipIfPresent(name) else { continue }
            let stride = rig.stride(clip)
            print(String(format: "%@: %.2f m a cycle in %.2f s, so %.1f m/s as made; at 5.7 m/s that's %.1f steps a second",
                         name, stride, clip.duration, stride / clip.duration, 2 * 5.7 / stride))
        }

        func render(_ name: String, from side: Float, height: Float = 0.95, distance: Float = 3.4, fov: Float = 0.75, dt: Float = 1 / 60) {
            presenter.buildFrame(frame, dt: dt)
            frame.vmItems.removeAll()
            frame.vmSkins.removeAll()
            let target = model.pos + float3(0, height, 0)
            let eye = target + float3(sin(side), 0.12, cos(side)) * distance
            let d = normalize(target - eye)
            frame.eye = eye
            frame.yaw = atan2(-d.x, -d.z)
            frame.pitch = asin(d.y)
            frame.fovY = fov
            renderer.ui.begin(size: float2(1600, 900))
            if let cb = renderer.render(frame: frame, width: 960, height: 720) {
                cb.commit()
                cb.waitUntilCompleted()
                renderer.savePNG(to: "\(directory)/\(name).png")
            }
        }
        func step(_ frames: Int) { for _ in 0..<frames { presenter.buildFrame(frame, dt: 1 / 60) } }

        // Where the head's hit zone sits against the head as drawn: the middle of the skull (in the bind pose, from the
        // meshes: chin 1.55 m, crown 1.80), carried by the head joint, from the middle of the zone.
        let skull = float3(0.03, 1.68, 0), headInverse = rig.bindGlobal[rig.head].inverse
        func headZoneMiss() -> float3 {
            let root = float4x4(translation: model.pos) * float4x4(rotationY: model.yaw + .pi / 2)
            return root.transformPoint((model.anim.globals[rig.head] * headInverse).transformPoint(skull)) - (model.pos + float3(0, model.height - 0.14, 0))
        }
        // How much of the body as drawn the hit zones cover: each vertex of the outfit, skinned into the pose, inside one
        // of the pieces (`SoldierAnim.hitShapes`) with a centimetre to spare, counted by the part that moves it most.
        let outfit = rig.outfit(id: game.characterIDs[model.id])
        /// The fixed figure used before the pose was: a ball for the head and two upright capsules, by height alone.
        func oldFigure() -> [HitCapsule] {
            let h = model.height
            return [HitCapsule(a: float3(0, h - 0.14, 0), b: float3(0, h - 0.14, 0), radius: 0.145, zone: 0),
                    HitCapsule(a: float3(0, h * 0.52, 0), b: float3(0, h - 0.36, 0), radius: 0.25, zone: 1),
                    HitCapsule(a: float3(0, 0.12, 0), b: float3(0, h * 0.5, 0), radius: 0.2, zone: 2)]
        }
        func coverage(_ shapes: [HitCapsule]? = nil) -> String {
            guard let outfit = outfit else { return "no outfit" }
            let count = outfit.vertexBuffer.length / MemoryLayout<Vertex>.stride
            let verts = outfit.vertexBuffer.contents().bindMemory(to: Vertex.self, capacity: count)
            let skins = outfit.skinBuffer.contents().bindMemory(to: SkinVertex.self, capacity: count)
            let g = model.anim.globals, shapes = shapes ?? model.anim.hitShapes
            func part(_ joint: Int) -> String {
                let n = rig.names[joint]
                if n.contains("Hand") { return "hands" }
                if n.contains("ForeArm") { return "forearms" }
                if n.contains("Arm") { return "upper arms" }
                if n.contains("UpLeg") { return "thighs" }
                if n.contains("Foot") || n.contains("Toe") { return "feet" }
                if n.contains("Leg") { return "shins" }
                if n.contains("Head") || n.contains("Neck") || n.contains("Eye") || n.contains("Jaw") { return "head" }
                return "trunk"
            }
            var tally: [String: (inside: Int, all: Int)] = [:]
            for i in 0..<count {
                let v = verts[i], s = skins[i]
                let joints = [Int(s.j0), Int(s.j1), Int(s.j2), Int(s.j3)], weights = [s.w0, s.w1, s.w2, s.w3]
                var p = float3.zero
                for k in 0..<4 where weights[k] > 0 {
                    p += (g[joints[k]] * rig.invBind[joints[k]]).transformPoint(float3(v.px, v.py, v.pz)) * weights[k]
                }
                let inside = shapes.contains { c in
                    let ab = c.b - c.a, l = dot(ab, ab)
                    let t = l > 1e-9 ? simd_clamp(dot(p - c.a, ab) / l, 0, 1) : 0
                    return length(p - (c.a + ab * t)) <= c.radius + 0.01
                }
                let key = part(joints[weights.indices.max { weights[$0] < weights[$1] } ?? 0])
                tally[key, default: (0, 0)].all += 1
                if inside { tally[key, default: (0, 0)].inside += 1 }
            }
            let total = tally.values.reduce((0, 0)) { ($0.0 + $1.inside, $0.1 + $1.all) }
            let parts = ["head", "trunk", "upper arms", "forearms", "hands", "thighs", "shins", "feet"].compactMap { k in
                tally[k].map { String(format: "%@ %.0f%%", k, Float($0.inside) / Float(Swift.max($0.all, 1)) * 100) }
            }
            return String(format: "%.1f%% of the body as drawn is inside a hit zone (", Float(total.0) / Float(Swift.max(total.1, 1)) * 100)
                + parts.joined(separator: ", ") + ")"
        }
        for (stance, crouch) in [("standing", Float(0)), ("crouched", 1)] {
            model.pos = spot
            model.yaw = 0
            model.vel = .zero
            model.onGround = true
            model.crouch = crouch
            step(90)
            let miss = headZoneMiss()
            print(String(format: "%@: the head as drawn is %.1f cm above the middle of the fixed figure's head zone, %.1f ahead of it and %.1f to the right",
                         stance, miss.y * 100, -miss.z * 100, miss.x * 100))
            print("\(stance): \(coverage()); the fixed figure's \(coverage(oldFigure()))")
        }

        // Moving on the spot, as on a treadmill: the soldier faces -Z (yaw 0); velocity is in world space.
        let moves: [(String, float3, Bool)] = [
            ("run", float3(0, 0, -5.7), false), ("walk", float3(0, 0, -2.85), false), ("strafe", float3(5.4, 0, 0), false),
            ("diagonal", float3(3.9, 0, -3.9), false), ("back", float3(0, 0, 5.0), false), ("crouch", float3(0, 0, -2.1), true),
        ]
        for (name, vel, crouch) in moves {
            model.pos = spot
            model.yaw = 0
            model.vel = vel
            model.onGround = true
            model.crouch = crouch ? 1 : 0
            step(90)
            // On the treadmill a planted foot should move back exactly as fast as the soldier says it moves on: anything
            // left over is the foot skating over the ground.
            let root = float4x4(translation: model.pos) * float4x4(rotationY: model.yaw + .pi / 2)
            var track: [[float3]] = []
            var misses: [Float] = []
            // The upper body: which way the line between the shoulders points (its turn about the vertical and its tilt),
            // and where the chest and head are, all in the body's own space.
            var turn: [Float] = [], tilt: [Float] = [], chest: [float3] = [], head: [float3] = []
            // The legs: each knee's angle (180° is straight) and the height of the hips.
            var knees: [Float] = [], hips: [Float] = []
            var headMiss: [Float] = [], headOffset = float3.zero
            for _ in 0..<120 {
                presenter.buildFrame(frame, dt: 1 / 60)
                headMiss.append(length(headZoneMiss()))
                headOffset += headZoneMiss() / 120
                let g = model.anim.globals
                for (up, leg, foot) in [(rig.lUp, rig.lLeg, rig.lFoot), (rig.rUp, rig.rLeg, rig.rFoot)] {
                    let thigh = normalize(g[up].translation - g[leg].translation), shin = normalize(g[foot].translation - g[leg].translation)
                    knees.append(acos(simd_clamp(dot(thigh, shin), -1, 1)) * 180 / .pi)
                }
                hips.append(g[rig.hips].translation.y)
                track.append([rig.lFoot, rig.rFoot].map { root.transformPoint(g[$0].translation) })
                misses.append(model.anim.supportMiss)
                let line = g[rig.rArm].translation - g[rig.lArm].translation
                turn.append(atan2(line.x, line.z) * 180 / .pi)
                tilt.append(atan2(line.y, length(float2(line.x, line.z))) * 180 / .pi)
                chest.append(g[rig.spine2].translation)
                head.append(g[rig.head].translation)
            }
            print(String(format: "%@: the off hand falls short of the gun by %.1f cm on average, %.1f at worst", name,
                         misses.reduce(0, +) / Float(misses.count) * 100, (misses.max() ?? 0) * 100))
            func range(_ v: [Float]) -> Float { (v.max() ?? 0) - (v.min() ?? 0) }
            print(String(format: "%@: the shoulders turn through %.1f° and tilt through %.1f°; the chest moves %.1f cm side to side and %.1f up and down, the head %.1f and %.1f",
                         name, range(turn), range(tilt), range(chest.map(\.z)) * 100, range(chest.map(\.y)) * 100,
                         range(head.map(\.z)) * 100, range(head.map(\.y)) * 100))
            print(String(format: "%@: the knees bend between %.0f° and %.0f°, locked straight in %.0f%% of frames; the hips rise and fall %.1f cm",
                         name, knees.min() ?? 0, knees.max() ?? 0, Float(knees.filter { $0 > 170 }.count) / Float(Swift.max(knees.count, 1)) * 100,
                         range(hips) * 100))
            print(String(format: "%@: the fixed figure's head zone is off the head as drawn by %.1f cm on average (the head %.1f cm above it, %.1f ahead, %.1f right), %.1f at worst", name,
                         headMiss.reduce(0, +) / Float(headMiss.count) * 100, headOffset.y * 100, -headOffset.z * 100, headOffset.x * 100, (headMiss.max() ?? 0) * 100))
            print("\(name): \(coverage()); the fixed figure's \(coverage(oldFigure()))")
            // Planted: within a couple of centimetres of that foot's lowest point.
            var skate: [Float] = []
            for k in 0..<2 {
                let lowest = track.map { $0[k].y }.min() ?? 0
                for i in 1..<track.count where track[i][k].y < lowest + 0.025 && track[i - 1][k].y < lowest + 0.025 {
                    let move = (track[i][k] - track[i - 1][k]) * 60
                    skate.append(length(float2(move.x, move.z) + float2(vel.x, vel.z)))
                }
            }
            let sorted = skate.sorted()
            print(String(format: "%@: planted foot skates %.2f m/s on average, %.2f at the median, moving %.1f m/s", name,
                         skate.reduce(0, +) / Float(Swift.max(skate.count, 1)), sorted.isEmpty ? 0 : sorted[sorted.count / 2], length(vel)))
            let cycle = 1 / Swift.max(length(vel) / rig.stride(rig.clip(length(vel) > 4 ? "Run" : "Walk")), 0.3)
            for i in 0..<6 {
                render("\(name)_side_\(i)", from: .pi / 2)
                step(Swift.max(1, Int(cycle * 60 / 6)))
            }
            render("\(name)_front", from: 0.35)
            render("\(name)_hands", from: .pi / 2 + 0.3, height: 1.3, distance: 1.3, fov: 0.6)
            if name == "run" || name == "walk" {
                // One whole cycle in 16 frames, from the front quarter and from the side: strung together, the motion
                // as it plays (`<name>_cycle_front_<n>.png`, `<name>_cycle_side_<n>.png`).
                let before = model.anim.phase
                step(1)
                var moved = model.anim.phase - before
                if moved < 0 { moved += 1 }
                let tick = 1 / Swift.max(moved * 60, 0.1) / 16
                for (view, side) in [("front", Float(0.55)), ("side", .pi / 2)] {
                    for k in 0..<16 { render(String(format: "%@_cycle_%@_%02d", name, view, k), from: side, dt: tick) }
                }
            }
        }
        model.crouch = 0

        // Standing and walking on Foundry's first stairs, side on: each foot on its own step.
        if map.id == .foundry {
            for (name, speed) in [("stairs_stand", Float(0)), ("stairs_walk", 2.85)] {
                var at = float3(-40, 0, 20.4)
                at.y = game.world.groundHeight(at: at + float3(0, 5, 0))
                model.pos = at
                model.yaw = .pi
                model.vel = float3(0, 0, speed)
                model.onGround = true
                step(60)
                for i in 0..<3 {
                    render("\(name)_\(i)", from: .pi / 2)
                    step(10)
                }
            }
            model.vel = .zero
        }

        // `--ads`: side on, at the hip and aimed down the sights, standing and crouched; then aimed in a slide and at the
        // top of a jump.
        if CommandLine.arguments.contains("--ads") {
            for (stance, crouch) in [("stand", Float(0)), ("crouch", 1)] {
                for aimed in [false, true] {
                    model.pos = spot
                    model.yaw = 0
                    model.vel = .zero
                    model.onGround = true
                    model.crouch = crouch
                    model.motion.state = .ground
                    model.scoped = aimed
                    model.adsT = aimed ? 1 : 0
                    step(60)
                    render("ads_\(stance)_\(aimed ? "aimed" : "hip")_side", from: .pi / 2)
                    render("ads_\(stance)_\(aimed ? "aimed" : "hip")_front", from: 0.55)
                }
            }
            model.crouch = 0
            model.pos = spot
            model.vel = float3(0, 0, -9)
            model.onGround = true
            model.motion.state = .slide
            model.scoped = true
            model.adsT = 1
            for _ in 0..<30 { model.pos = spot; model.motion.state = .slide; presenter.buildFrame(frame, dt: 1 / 60) }
            render("ads_slide_aimed_side", from: .pi / 2)
            model.motion.state = .ground
            model.vel = .zero
            model.pos = spot + float3(0, 0.55, 0)
            model.onGround = false
            for _ in 0..<12 { model.pos = spot + float3(0, 0.55, 0); presenter.buildFrame(frame, dt: 1 / 60) }
            render("ads_jump_aimed_side", from: .pi / 2)
            model.onGround = true
            model.pos = spot
            // A sidearm, aimed, standing.
            model.give(.pistol)
            model.slot = 1
            model.drawT = 0
            model.scoped = true
            model.adsT = 1
            step(60)
            render("ads_pistol_aimed_side", from: .pi / 2)
            render("ads_pistol_aimed_front", from: 0.55)
            model.slot = 0
            model.scoped = false
            model.adsT = 0
        }

        // A standing jump: up, over and down, then the landing.
        model.pos = spot
        model.vel = .zero
        model.onGround = true
        step(60)
        model.vel = float3(0, Body.jumpSpeed, 0)
        model.onGround = false
        var t: Float = 0, shotIndex = 0
        let marks: [Float] = [0.05, 0.16, 0.34, 0.5, 0.64, 0.72, 0.8, 0.95]
        while shotIndex < marks.count {
            let dt: Float = 1 / 60
            if !model.onGround {
                model.vel.y -= Body.gravity * dt
                model.pos.y += model.vel.y * dt
                if model.pos.y <= spot.y {
                    model.pos.y = spot.y
                    model.vel.y = 0
                    model.onGround = true
                }
            }
            presenter.buildFrame(frame, dt: dt)
            t += dt
            if t >= marks[shotIndex] {
                render("jump_side_\(shotIndex)", from: .pi / 2)
                shotIndex += 1
            }
        }
    }

    /// `--fp-shots <dir>`: the first-person view with every gun, in sun and shade, standing, walking and firing, and
    /// close-ups of the hands. `--fov <degrees>` sets the camera's field of view.
    /// Every gun and the knife as it comes and in its finish, each drawn by itself as the locker draws it: a sheet each.
    static func skinShots(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let map = GameMap(id: mapArgument)
        let game = Game(map: map)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: MapBuilder.buildGeometry(map: map, renderer: renderer))
        game.setupTeams(player: CharacterRoster.fallback)
        let frame = RenderFrame()
        // A sheet for each gun: as it comes, then in each finish.
        for (sheet, kind) in WeaponSkin.guns.enumerated() {
            var shown: [(id: String, kind: WeaponKind, skin: UInt8, turn: Float, mods: GunMods)] = [("gun \(kind.rawValue)", kind, 0, 0.3, GunMods())]
            for skin in WeaponSkin.skins(for: kind) { shown.append(("skin \(skin.id)", kind, skin.id, 0.3, GunMods())) }
            presenter.showcases = shown
            presenter.buildFrame(frame, dt: 1 / 60)
            let rows = (shown.count + 2) / 3
            let ui = renderer.ui
            ui.begin(size: float2(1800, Float(rows) * 300))
            ui.rect(0, 0, 1800, Float(rows) * 300, float4(0.05, 0.06, 0.07, 1))
            for (i, s) in shown.enumerated() {
                let x = Float(i % 3) * 600, y = Float(i / 3) * 300
                ui.image(renderer.showcaseTexture(s.id), x, y, 600, 300)
                ui.text(WeaponSkin.skin(s.skin)?.title ?? WeaponDef.def(s.kind).name, x + 14, y + 10, size: 20)
            }
            if let cb = renderer.render(frame: frame, width: 1800, height: rows * 300) {
                cb.commit()
                cb.waitUntilCompleted()
                renderer.savePNG(to: "\(directory)/skins_\(sheet + 1).png")
            }
        }
        // The knife's sheet, drawn as the locker draws it (a model showcase, "name@finish").
        do {
            let knives = [("knife", Knife.model, Knife.name)]
                + WeaponSkin.skins(for: WeaponSkin.knifeKind).map { ("knife \($0.id)", Knife.model + "@" + $0.folder, $0.title) }
            presenter.showcases = []
            presenter.modelShowcases = knives.map { ($0.0, $0.1, 0.3) }
            presenter.buildFrame(frame, dt: 1 / 60)
            let rows = (knives.count + 2) / 3
            let ui = renderer.ui
            ui.begin(size: float2(1800, Float(rows) * 300))
            ui.rect(0, 0, 1800, Float(rows) * 300, float4(0.05, 0.06, 0.07, 1))
            for (i, k) in knives.enumerated() {
                let x = Float(i % 3) * 600, y = Float(i / 3) * 300
                ui.image(renderer.showcaseTexture(k.0), x, y, 600, 300)
                ui.text(k.2, x + 14, y + 10, size: 20)
            }
            if let cb = renderer.render(frame: frame, width: 1800, height: rows * 300) {
                cb.commit()
                cb.waitUntilCompleted()
                renderer.savePNG(to: "\(directory)/skins_\(WeaponSkin.guns.count + 1)_knife.png")
            }
            presenter.modelShowcases = []
        }
        // What reaching a level looks like in a match.
        presenter.showcases = []
        game.startMatch()
        let hud = HUD(game: game)
        hud.inputName = { InputCode.label(ControlSettings().keyboardCode($0)) }
        hud.showCareer(.kill)
        hud.showCareer(.headshot)
        hud.showCareer(.capture)
        hud.showLevel(5, note: "COMMON PACK EARNED. OPEN IT IN THE LOCKER.")
        for _ in 0..<30 { game.update(dt: 1 / 60, playerCmd: nil) }
        presenter.buildFrame(frame, dt: 1 / 60)
        renderer.ui.begin(size: float2(1600, 900))
        hud.draw(renderer.ui, dt: 0.5, cameraYaw: frame.yaw)
        if let cb = renderer.render(frame: frame, width: 1600, height: 900) {
            cb.commit()
            cb.waitUntilCompleted()
            renderer.savePNG(to: "\(directory)/level_up.png")
        }
        // Level 100, a second and a half in, and what the others in the match see.
        for (name, age) in [("level_100", Float(1.5)), ("level_100_landing", 0.12)] {
            hud.showTop(stars: 1)
            presenter.buildFrame(frame, dt: 1 / 60)
            renderer.ui.begin(size: float2(1600, 900))
            hud.draw(renderer.ui, dt: age, cameraYaw: frame.yaw)
            if let cb = renderer.render(frame: frame, width: 1600, height: 900) {
                cb.commit()
                cb.waitUntilCompleted()
                renderer.savePNG(to: "\(directory)/\(name).png")
            }
            hud.draw(renderer.ui, dt: 60, cameraYaw: frame.yaw)
        }
        hud.showTopReached(name: "Alexandra Z")
        presenter.buildFrame(frame, dt: 1 / 60)
        renderer.ui.begin(size: float2(1600, 900))
        hud.draw(renderer.ui, dt: 0.5, cameraYaw: frame.yaw)
        if let cb = renderer.render(frame: frame, width: 1600, height: 900) {
            cb.commit()
            cb.waitUntilCompleted()
            renderer.savePNG(to: "\(directory)/level_100_other.png")
        }
        hud.draw(renderer.ui, dt: 60, cameraYaw: frame.yaw)
        // Half way out of a flashbang, with one in hand, and the armory that sells them.
        game.player.blind = 0.55
        game.player.flashbangs = 1
        game.player.grenades = 1
        hud.showBuy = true
        presenter.buildFrame(frame, dt: 1 / 60)
        renderer.ui.begin(size: float2(1600, 900))
        hud.draw(renderer.ui, dt: 6, cameraYaw: frame.yaw)
        if let cb = renderer.render(frame: frame, width: 1600, height: 900) {
            cb.commit()
            cb.waitUntilCompleted()
            renderer.savePNG(to: "\(directory)/flashbang.png")
        }
        // A frag taken in hand, to throw with the trigger.
        game.player.blind = 0
        game.player.grenades = 2
        game.player.grenadeInHand = 1
        hud.showBuy = false
        for _ in 0..<20 { presenter.buildFrame(frame, dt: 1 / 60) }
        renderer.ui.begin(size: float2(1600, 900))
        hud.draw(renderer.ui, dt: 6, cameraYaw: frame.yaw)
        if let cb = renderer.render(frame: frame, width: 1600, height: 900) {
            cb.commit()
            cb.waitUntilCompleted()
            renderer.savePNG(to: "\(directory)/grenade_in_hand.png")
        }
        // A flashbang in hand, and one of each lying thrown a little way ahead.
        game.player.flashbangs = 1
        game.player.grenadeInHand = 2
        let forward = float3(-sin(frame.yaw), 0, -cos(frame.yaw)), right = float3(cos(frame.yaw), 0, -sin(frame.yaw))
        for (k, flash) in [true, false].enumerated() {
            let at = float3(frame.eye.x, game.player.pos.y + 0.03, frame.eye.z) + forward * 1.3 + right * (Float(k) * 0.3 - 0.5)
            game.thrownGrenades.append(ThrownGrenade(id: UInt16(900 + k), owner: game.player.id, pos: at, vel: .zero, fuse: 60, spin: 0.4, resting: true, flash: flash))
        }
        for _ in 0..<20 { presenter.buildFrame(frame, dt: 1 / 60) }
        frame.pitch -= 0.35
        renderer.ui.begin(size: float2(1600, 900))
        hud.draw(renderer.ui, dt: 6, cameraYaw: frame.yaw)
        if let cb = renderer.render(frame: frame, width: 1600, height: 900) {
            cb.commit()
            cb.waitUntilCompleted()
            renderer.savePNG(to: "\(directory)/flashbang_in_hand.png")
        }
    }

    /// The first-person hands on the gun as the view stands: the off hand's fingers, knuckles and palm, how far each wrist
    /// bends (0 is straight), where the two palms are against the grip hand's fist, and whether the hands overlap.
    static func reportHands(_ name: String, presenter: Presenter, rig: HumanRig) {
        guard let vm = presenter.viewModelHands else { return }
        let toWeapon = vm.gun.inverse * vm.rig
        let at = { (n: String) in toWeapon.transformPoint(vm.joints[rig.names.firstIndex(of: n)!].translation) }
        let fingers = normalize(at("LeftHandMiddle1") - at("LeftHand"))
        let knuckles = normalize(at("LeftHandIndex1") - at("LeftHandPinky1"))
        let palm = normalize(cross(fingers, knuckles))
        print(String(format: "%@: left hand fingers (%.2f %.2f %.2f) knuckles (%.2f %.2f %.2f) palm (%.2f %.2f %.2f), wrist at (%.3f %.3f %.3f)",
                     name, fingers.x, fingers.y, fingers.z, knuckles.x, knuckles.y, knuckles.z, palm.x, palm.y, palm.z,
                     at("LeftHand").x, at("LeftHand").y, at("LeftHand").z))
        // How far each wrist bends away from the hand's line, as the bind pose has it: 0 is a straight wrist.
        for side in ["Left", "Right"] {
            let hand = rig.names.firstIndex(of: "\(side)Hand")!, fore = rig.parents[hand]
            let rest = normalize(rig.bindGlobal[hand].translation - rig.bindGlobal[fore].translation)
            let neutral = (simd_quatf(vm.joints[hand]) * simd_quatf(rig.bindGlobal[hand]).inverse).act(rest)
            let actual = normalize(vm.joints[hand].translation - vm.joints[fore].translation)
            print(String(format: "%@: %@ wrist bent %.0f degrees", name, side.lowercased(), acos(simd_clamp(dot(neutral, actual), -1, 1)) * 180 / .pi))
        }
        // Where the off hand is against the grip hand: the middle of each palm, and the bottom of the grip
        // hand's fist.
        func palmCentre(_ side: String) -> float3 { at("\(side)Hand") + (at("\(side)HandMiddle1") - at("\(side)Hand")) * 0.55 }
        let fist = ["Index", "Middle", "Ring", "Pinky"].flatMap { f in (1...3).map { at("RightHand\(f)\($0)") } }
        let right = palmCentre("Right"), left = palmCentre("Left")
        print(String(format: "%@: right palm at (%.3f %.3f %.3f), its fist from y %.3f to %.3f and x %.3f to %.3f; left palm at (%.3f %.3f %.3f)",
                     name, right.x, right.y, right.z, fist.map(\.y).min()!, fist.map(\.y).max()!, fist.map(\.x).min()!, fist.map(\.x).max()!,
                     left.x, left.y, left.z))
        // The two hands against each other: joints as balls, a finger's thickness or a palm's.
        func balls(_ side: String) -> [(p: float3, r: Float, name: String)] {
            ["Index", "Middle", "Ring", "Pinky", "Thumb"].flatMap { f in (1...3).map { (at("\(side)Hand\(f)\($0)"), Float(0.009), "\(f)\($0)") } }
                + [(palmCentre(side), Float(0.016), "palm")]
        }
        var closest = (Float.greatestFiniteMagnitude, "")
        for l in balls("Left") { for r in balls("Right") {
            let d = length(l.p - r.p) - l.r - r.r
            if d < closest.0 { closest = (d, "left \(l.name) and right \(r.name)") }
        } }
        print(String(format: "%@: hands %@, closest %@ at %.1f mm", name, closest.0 < 0 ? "OVERLAP" : "clear", closest.1, closest.0 * 1000))
    }

    /// With `--time`, prints what a picture costs the GPU: the middle of 24 tries.
    private static func timed(_ name: String, _ renderer: Renderer, _ frame: RenderFrame, _ width: Int, _ height: Int) {
        guard CommandLine.arguments.contains("--time") else { return }
        var ms: [Double] = []
        for _ in 0..<24 {
            guard let cb = renderer.render(frame: frame, width: width, height: height) else { return }
            cb.commit()
            cb.waitUntilCompleted()
            ms.append((cb.gpuEndTime - cb.gpuStartTime) * 1000)
        }
        print(String(format: "gpu %.2f ms  %@", ms.sorted()[ms.count / 2], name))
    }

    static func fpShots(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let map = GameMap(id: mapArgument)
        let game = Game(map: map)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: MapBuilder.buildGeometry(map: map, renderer: renderer))
        if let i = CommandLine.arguments.firstIndex(of: "--fov"), i + 1 < CommandLine.arguments.count, let v = Float(CommandLine.arguments[i + 1]) {
            presenter.fieldOfView = v
        }
        let hud = HUD(game: game)
        let frame = RenderFrame()
        let W = 1920, H = 1080
        let rig = renderer.rig
        let upper = length(rig.bindGlobal[rig.lFore].translation - rig.bindGlobal[rig.lArm].translation)
        let lower = length(rig.bindGlobal[rig.lHand].translation - rig.bindGlobal[rig.lFore].translation)
        let width = length(rig.bindGlobal[rig.lArm].translation - rig.bindGlobal[rig.rArm].translation)
        print(String(format: "arms: upper %.3f m, forearm %.3f m, shoulders %.3f m apart; field of view %.0f (%.0f across 16:9)",
                     upper, lower, width, presenter.fieldOfView, Presenter.wideFieldOfView(presenter.fieldOfView)))
        let who = CommandLine.arguments.firstIndex(of: "--as").flatMap { $0 + 1 < CommandLine.arguments.count ? CharacterRoster.character(id: CommandLine.arguments[$0 + 1]) : nil }
        // `--camo` shows every gun in its finish.
        if CommandLine.arguments.contains("--camo") {
            for skin in WeaponSkin.all { game.playerSkins[skin.kind.rawValue] = skin.id }
        }
        game.setupTeams(player: who ?? CharacterRoster.fallback)
        game.startMatch()
        game.playerAutopilot = false
        let p = game.player!
        for s in game.soldiers where s !== p { s.pos = float3(0, -50, 0) }

        func settle(_ frames: Int = 40) {
            for _ in 0..<frames { presenter.buildFrame(frame, dt: 1 / 60) }
        }
        func shot(_ name: String, hud withHUD: Bool = true) {
            let ui = renderer.ui
            ui.begin(size: float2(1600, 900))
            if withHUD { hud.draw(ui, dt: 1 / 60, cameraYaw: frame.yaw) }
            if let cb = renderer.render(frame: frame, width: W, height: H) {
                cb.commit()
                cb.waitUntilCompleted()
                renderer.savePNG(to: "\(directory)/\(name).png")
                timed(name, renderer, frame, W, H)
            }
        }
        func place(_ at: float3, yaw: Float) {
            p.pos = at
            p.pos.y = game.world.groundHeight(at: at + float3(0, 2, 0))
            p.vel = .zero
            p.yaw = yaw
            p.pitch = 0
        }
        let guns: [(String, WeaponKind)] = [("ak", .rifle), ("m4", .carbine), ("mp5", .smg), ("m249", .machineGun), ("marksman", .marksman), ("pistol", .pistol), ("deagle", .heavyPistol), ("fal", .fal),
                                            ("fifty", .fifty), ("rocket", .rocketLauncher),
                                            ("howdah", .pistolShotgun), ("pump", .pumpShotgun), ("auto12", .autoShotgun)]
        let only = CommandLine.arguments.firstIndex(of: "--guns").map { CommandLine.arguments[$0 + 1].split(separator: ",").map(String.init) }

        var triangles: [String: [float3]] = [:]
        func tris(_ def: WeaponDef) -> [float3] {
            if let t = triangles[def.model] { return t }
            let t = Presenter.weaponTriangles(def, models: renderer.models)
            triangles[def.model] = t
            return t
        }
        func section(_ def: WeaponDef, at x: Float) -> (lo: float2, hi: float2)? { Presenter.section(tris(def), at: x) }
        /// The nearest point of triangle abc to p (Ericson, Real-Time Collision Detection 5.1.5).
        func closest(_ p: float3, _ a: float3, _ b: float3, _ c: float3) -> float3 {
            let ab = b - a, ac = c - a, ap = p - a
            let d1 = dot(ab, ap), d2 = dot(ac, ap)
            if d1 <= 0 && d2 <= 0 { return a }
            let bp = p - b, d3 = dot(ab, bp), d4 = dot(ac, bp)
            if d3 >= 0 && d4 <= d3 { return b }
            let vc = d1 * d4 - d3 * d2
            if vc <= 0 && d1 >= 0 && d3 <= 0 { return a + ab * (d1 / (d1 - d3)) }
            let cp = p - c, d5 = dot(ab, cp), d6 = dot(ac, cp)
            if d6 >= 0 && d5 <= d6 { return c }
            let vb = d5 * d2 - d1 * d6
            if vb <= 0 && d2 >= 0 && d6 <= 0 { return a + ac * (d2 / (d2 - d6)) }
            let va = d3 * d6 - d5 * d4
            if va <= 0 && (d4 - d3) >= 0 && (d5 - d6) >= 0 { return b + (c - b) * ((d4 - d3) / ((d4 - d3) + (d5 - d6))) }
            let denom = 1 / (va + vb + vc)
            return a + ab * (vb * denom) + ac * (vc * denom)
        }
        /// Distance from p to the gun's surface, negative when p is behind the nearest triangle: inside the gun.
        func signedDistance(_ p: float3, _ t: [float3]) -> Float {
            var best = Float.greatestFiniteMagnitude, sign: Float = 1
            var i = 0
            while i + 2 < t.count {
                let q = closest(p, t[i], t[i + 1], t[i + 2])
                let d = length_squared(p - q)
                if d < best {
                    best = d
                    let n = cross(t[i + 1] - t[i], t[i + 2] - t[i])
                    sign = dot(p - q, n) < 0 ? -1 : 1
                }
                i += 3
            }
            return sqrt(best) * sign
        }
        /// How far each finger joint of a hand, and its palm, sits from the gun's surface, less a finger's thickness:
        /// negative means it is inside the gun.
        func clearance(_ def: WeaponDef, hand: String) -> (Float, String)? {
            guard let vm = presenter.viewModelHands else { return nil }
            let toWeapon = vm.gun.inverse * vm.rig
            var worst: (Float, String) = (.greatestFiniteMagnitude, "")
            func test(_ p: float3, _ radius: Float, _ name: String) {
                let d = signedDistance(toWeapon.transformPoint(p), tris(def)) - radius
                if d < worst.0 { worst = (d, name) }
            }
            for f in ["Index", "Middle", "Ring", "Pinky", "Thumb"] {
                for k in 1...3 {
                    guard let j = rig.names.firstIndex(of: "\(hand)Hand\(f)\(k)") else { continue }
                    test(vm.joints[j].translation, 0.009, "\(f)\(k)")
                }
            }
            if let h = rig.names.firstIndex(of: "\(hand)Hand"), let m = rig.names.firstIndex(of: "\(hand)HandMiddle1") {
                test(vm.joints[h].translation + (vm.joints[m].translation - vm.joints[h].translation) * 0.55, 0.014, "palm")
            }
            return worst
        }
        /// The hands up close from around the gun: its left, right, front and underneath.
        func closeups(_ name: String, _ def: WeaponDef) {
            guard let vm = presenter.viewModelHands else { return }
            let focus = def.isHandgun ? float3(0, -0.03, 0) : def.support + float3(0, -0.02, 0)
            let saved = (frame.eye, frame.yaw, frame.pitch, frame.vmFovY)
            for (view, offset) in [("left", float3(0, 0.02, -0.34)), ("right", float3(0, 0.02, 0.34)), ("front", float3(0.34, 0.03, 0.02)), ("under", float3(0.02, -0.34, 0.03)), ("top", float3(-0.02, 0.34, 0.01))] {
                let eye = vm.gun.transformPoint(focus + offset), target = vm.gun.transformPoint(focus)
                let d = normalize(target - eye)
                frame.eye = eye
                frame.yaw = atan2(-d.x, -d.z)
                frame.pitch = simd_clamp(asin(d.y), -1.45, 1.45)
                frame.vmFovY = 0.62
                shot("grip_\(name)_\(view)", hud: false)
            }
            (frame.eye, frame.yaw, frame.pitch, frame.vmFovY) = saved
        }

        for (name, kind) in guns where only?.contains(name) ?? true {
            place(float3(0, 0, 28), yaw: 0)
            if kind == .pistol {
                p.primary = nil
                p.give(.pistol)
                p.slot = 1
            } else {
                p.give(kind)
            }
            p.drawT = 0
            settle()
            shot("fp_\(name)")
            if kind == .fifty {
                // Through its scope; then the bolt worked after a shot, drawn back with the off hand on its knob.
                p.scoped = true
                p.adsT = 1
                settle()
                shot("fp_\(name)_scoped")
                p.scoped = false
                p.adsT = 0
                settle()
                for (tag, c) in [("bolt_up", Float(0.32)), ("bolt_back", 0.5)] {
                    p.cooldown = WeaponDef.fifty.interval * (1 - c)
                    settle(3)
                    shot("fp_\(name)_\(tag)")
                }
                p.cooldown = 0
                settle()
            } else if kind != .marksman {
                // Down the sights, and the sights up close.
                p.scoped = true
                p.adsT = 1
                settle()
                shot("fp_\(name)_ads")
                print(String(format: "%@ aimed: grip hand %.1f mm off the grip, support hand %.1f mm off", name, presenter.lastGripMiss * 1000, presenter.lastSupportMiss * 1000))
                let fov = frame.vmFovY
                frame.vmFovY = fov * 0.35
                shot("fp_\(name)_ads_close", hud: false)
                frame.vmFovY = fov
                p.scoped = false
                p.adsT = 0
                settle()
                if CommandLine.arguments.contains("--optics") {
                    // Each sight that fits it: on the gun at the hip, then down it, and down it close up.
                    let slot = WeaponDef.def(kind).isHandgun ? 1 : 0
                    for sight in Sight.allCases where sight != .iron && sight.fits(WeaponDef.def(kind)) {
                        p.mods[slot].sight = sight
                        let tag = "\(name)_\(sight)"
                        settle()
                        shot("fp_\(tag)")
                        p.scoped = true
                        p.adsT = 1
                        settle()
                        shot("fp_\(tag)_ads")
                        let fov = frame.vmFovY
                        frame.vmFovY = fov * 0.35
                        shot("fp_\(tag)_ads_close", hud: false)
                        frame.vmFovY = fov
                        p.scoped = false
                        p.adsT = 0
                    }
                    p.mods[slot] = GunMods()
                    settle()
                }
            }
            let def = WeaponDef.def(kind)
            if let s = section(def, at: def.support.x) {
                print(String(format: "%@: at the support hand the gun spans y %.3f to %.3f and z %.3f to %.3f (support point y %.3f z %.3f)",
                             name, s.lo.x, s.hi.x, s.lo.y, s.hi.y, def.support.y, def.support.z))
            }
            if CommandLine.arguments.contains("--grips") {
                // The grip's front edge at each height: where the gun's triangles cross a level plane, just in front of
                // the hand's origin.
                let t = tris(def)
                var line = "\(name) grip front edge x by height:"
                for y in stride(from: Float(-0.11), through: 0.011, by: 0.02) {
                    var front = -Float.greatestFiniteMagnitude, back = Float.greatestFiniteMagnitude
                    var i = 0
                    while i + 2 < t.count {
                        for (a, b) in [(t[i], t[i + 1]), (t[i + 1], t[i + 2]), (t[i + 2], t[i])] where (a.y - y) * (b.y - y) <= 0 && a.y != b.y {
                            let p = a + (b - a) * ((y - a.y) / (b.y - a.y))
                            if abs(p.x) < 0.07 && abs(p.z) < 0.03 { front = Swift.max(front, p.x); back = Swift.min(back, p.x) }
                        }
                        i += 3
                    }
                    if front > back { line += String(format: "  y %+.2f: %+.3f..%+.3f", y, back, front) }
                }
                print(line)
            }
            if CommandLine.arguments.contains("--sections") {
                for x in stride(from: Float(-0.3), through: 0.7, by: 0.05) {
                    if let s = section(def, at: x) {
                        print(String(format: "   %@ x %+.2f: y %.3f..%.3f z %+.3f..%+.3f", name, x, s.lo.x, s.hi.x, s.lo.y, s.hi.y))
                    }
                }
            }
            if CommandLine.arguments.contains("--sights") {
                // The top of the gun along its middle (a sight's width either side), a centimetre at a time: where the
                // rear sight and the front post stand.
                let t = tris(def)
                var line = "\(name) top along the middle (x: y):"
                for x in stride(from: Float(-0.30), through: def.muzzle.x + 0.005, by: 0.01) {
                    var top = -Float.greatestFiniteMagnitude
                    var i = 0
                    while i + 2 < t.count {
                        var pts: [float3] = []
                        for (a, b) in [(t[i], t[i + 1]), (t[i + 1], t[i + 2]), (t[i + 2], t[i])] where (a.x - x) * (b.x - x) <= 0 && a.x != b.x {
                            pts.append(a + (b - a) * ((x - a.x) / (b.x - a.x)))
                        }
                        if pts.count >= 2 {
                            // The crossing segment, cut to the middle band.
                            var (a, b) = (pts[0], pts[1])
                            let band: Float = 0.006
                            if a.z > b.z { swap(&a, &b) }
                            if b.z >= -band && a.z <= band {
                                let span = b.z - a.z
                                let lo = span > 1e-6 ? a + (b - a) * Swift.max(0, (-band - a.z) / span) : a
                                let hi = span > 1e-6 ? a + (b - a) * Swift.min(1, (band - a.z) / span) : b
                                top = Swift.max(top, lo.y, hi.y)
                            }
                        }
                        i += 3
                    }
                    if top > -1 { line += String(format: "  %+.2f: %.3f", x, top) }
                }
                print(line)
            }
            reportHands(name, presenter: presenter, rig: rig)
            if let vm = presenter.viewModelHands, let hale = rig.outfit(id: "hale", distance: nil) {
                // The skin itself against the gun, as `--hand-shots` measures it from outside.
                let skin = HandCheck.skin(hale, rig), gun = vm.rig.inverse * vm.gun
                func hand(left: Bool) -> HandCheck.Grip {
                    HandCheck.grip(rig, skin, left: left, globals: vm.joints, gun: gun, triangles: tris(def), alsoOtherHand: left && def.isHandgun)
                }
                print(HandCheck.line("\(name) first person", hand(left: false), hand(left: true)))
            }
            for hand in ["Left", "Right"] {
                if let (d, joint) = clearance(def, hand: hand) {
                    print(String(format: "%@: %@ hand %@, closest finger joint %@ is %.1f mm from the gun's surface",
                                 name, hand.lowercased(), d < 0 ? "INSIDE THE GUN" : "clear", joint, d * 1000))
                }
            }
            closeups(name, def)
            // The hands up close, from the eye.
            let eye = frame.eye, fov = frame.vmFovY
            frame.yaw = -0.22
            frame.pitch = -0.3
            frame.vmFovY = fov * 0.5
            shot("fp_\(name)_hands", hud: false)
            frame.eye = eye
            if name == "ak" || name == "pistol" || only != nil {
                // Out of the sun, and with the sun behind.
                place(float3(-35.5, 0, -9.5), yaw: -0.25)
                settle()
                shot("fp_\(name)_shade")
                place(float3(0, 0, 28), yaw: .pi)
                settle()
                shot("fp_\(name)_sun_behind")
                // Walking, mid-stride, and just after a shot.
                place(float3(0, 0, 28), yaw: 0)
                p.vel = float3(0, 0, -4.5)
                settle(23)
                shot("fp_\(name)_walk")
                p.vel = .zero
                settle()
                p.anim.fireKick = 1
                p.anim.muzzleFlash = 0.05
                presenter.buildFrame(frame, dt: 1 / 60)
                p.anim.fireKick = 0.9
                presenter.buildFrame(frame, dt: 1 / 60)
                shot("fp_\(name)_fire")
                settle()
                // Aimed, three frames after a shot: the sights should still be on the middle, where the shots go.
                p.scoped = true
                p.adsT = 1
                settle()
                p.anim.fireKick = 1
                presenter.buildFrame(frame, dt: 1 / 60)
                p.anim.fireKick = 0.9
                presenter.buildFrame(frame, dt: 1 / 60)
                presenter.buildFrame(frame, dt: 1 / 60)
                shot("fp_\(name)_ads_fire")
                p.scoped = false
                p.adsT = 0
                settle()
                p.reloadT = WeaponDef.def(kind).reloadTime * 0.5
                settle(3)
                shot("fp_\(name)_reload")
                p.reloadT = 0
            }
            if def.kind.isShotgun {
                // The pump worked after a shot; each one's loading, a moment at a time.
                if kind == .pumpShotgun {
                    p.cooldown = def.interval * (1 - (Shotguns.pumpRackStart + Shotguns.pumpRackEnd) * 0.5 + 0.06)
                    settle(2)
                    shot("fp_\(name)_rack", hud: false)
                    p.cooldown = 0
                }
                p.mag[p.slot] = kind == .pistolShotgun ? 0 : 2
                p.reserve[p.slot] = 20
                for share in [Float(0.25), 0.55, 0.65] {
                    p.reloadT = kind == .pumpShotgun ? p.singleLoadTime(rounds: 4) * (1 - share) : p.reloadTime * (1 - share)
                    settle(2)
                    shot("fp_\(name)_reload_\(Int(share * 100))", hud: false)
                }
                p.reloadT = 0
                p.mag[p.slot] = def.magazine
                settle()
            }
            if CommandLine.arguments.contains("--attachments") {
                // Every attachment that fits it, the light on: from the eye at the hip and aimed, the hands up close, and
                // another soldier holding it, seen from in front and from the side.
                let slot = def.isHandgun ? 1 : 0
                var all = GunMods()
                all.underbarrel = Attachments.takesLauncher(def) ? 1 : 0
                all.light = Attachments.takesLight(def) ? 1 : 0
                all.lightOn = true
                all.stock = Attachments.laserLevel
                p.mods[slot] = all
                p.grenades = 3
                place(float3(-35.5, 0, -9.5), yaw: -0.25)
                settle()
                shot("att_\(name)")
                p.scoped = true
                p.adsT = 1
                settle()
                shot("att_\(name)_ads")
                p.scoped = false
                p.adsT = 0
                settle()
                let eye = frame.eye, fov = frame.vmFovY
                frame.yaw = -0.3
                frame.pitch = -0.32
                frame.vmFovY = fov * 0.5
                shot("att_\(name)_hands", hud: false)
                frame.eye = eye
                frame.vmFovY = fov
                if let mate = game.soldiers.first(where: { $0 !== p }) {
                    // Your own light off, not shining in their face.
                    p.mods[slot].lightOn = false
                    mate.alive = true
                    mate.brain = nil
                    mate.equip(kind, mag: def.magazine, reserve: 0, mods: all)
                    mate.drawT = 0
                    for (tag, turn) in [("front", Float(0.6)), ("side", 1.45)] {
                        mate.pos = p.pos + viewForward(yaw: p.yaw, pitch: 0) * 1.5
                        mate.yaw = p.yaw + .pi - turn
                        mate.pitch = 0
                        settle()
                        // Without your own gun and arms in the way.
                        frame.vmItems.removeAll()
                        frame.vmSkins.removeAll()
                        frame.vmParticles.removeAll()
                        shot("tp_\(name)_\(tag)", hud: false)
                    }
                    mate.pos = float3(0, -50, 0)
                }
                p.mods[slot] = GunMods()
                settle()
            }
        }
    }

    /// `--face-shots <dir> [--as <id>]`: each character's face up close, from the front, three-quarters and the side,
    /// in the sun and in shade, and the head and shoulders at the distance of a highlight card. For judging skin, eyes
    /// and hair.
    static func faceShots(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let map = GameMap(id: mapArgument)
        let game = Game(map: map)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: MapBuilder.buildGeometry(map: map, renderer: renderer))
        let frame = RenderFrame()
        game.playerAutopilot = true
        game.startMatch()
        let rig = renderer.rig
        let only = CommandLine.arguments.firstIndex(of: "--as").flatMap { $0 + 1 < CommandLine.arguments.count ? CommandLine.arguments[$0 + 1] : nil }
        func shot(_ name: String) {
            renderer.ui.begin(size: float2(1600, 900))
            if let cb = renderer.render(frame: frame, width: 1600, height: 900) {
                cb.commit()
                cb.waitUntilCompleted()
                renderer.savePNG(to: "\(directory)/\(name).png")
            }
        }
        presenter.showLineUp = true
        for _ in 0..<60 { presenter.buildFrame(frame, dt: 1 / 30) }
        presenter.lineUpPosesManual = true
        let display = presenter.lineUpSoldiers
        // In the open, and in the warehouse's shade.
        let places: [(String, float3)] = [("sun", float3(0, 0, 22)), ("shade", float3(-35.5, 0, -12))]
        for (i, s) in display.enumerated() where only == nil || CharacterRoster.all[i].id == only {
            let id = CharacterRoster.all[i].id
            for (j, other) in display.enumerated() where j != i { other.pos = float3(0, -50, 0) }
            s.slot = 1
            s.primary = nil
            s.drawT = 0
            for (place, at) in places {
                s.pos = at
                s.pos.y = game.world.groundHeight(at: at + float3(0, 2, 0))
                // `--bandana` puts the red bandana of level 100 on them, and adds a view from behind.
                let banded = CommandLine.arguments.contains("--bandana")
                s.bandanas = banded ? 0xFF : 0
                var views: [(String, Float, Float, Float)] = [("front", Float(0), Float(0.62), Float(0.36)), ("three", 0.65, 0.62, 0.36),
                                                              ("side", 1.45, 0.62, 0.36), ("card", 0.3, 1.5, 0.5)]
                if banded { views.append(("back", 2.5, 0.75, 0.36)) }
                for (view, turn, distance, fov) in views {
                    // The soldier faces +z; the camera looks back at them from `turn` round to their left.
                    s.yaw = .pi
                    for _ in 0..<8 { presenter.buildFrame(frame, dt: 1 / 60) }
                    let toWorld = float4x4(translation: s.pos) * float4x4(rotationY: s.yaw + .pi / 2)
                    let head = toWorld.transformPoint(s.anim.globals[rig.head].translation)
                    let face = head + float3(0, view == "card" ? -0.12 : 0.075, 0.07)
                    let eye = face + float3(sin(turn), 0, cos(turn)) * distance
                    let d = normalize(face - eye)
                    frame.eye = eye
                    frame.yaw = atan2(-d.x, -d.z)
                    frame.pitch = asin(d.y)
                    frame.fovY = fov
                    frame.vmItems.removeAll()
                    frame.vmSkins.removeAll()
                    shot("face_\(id)_\(place)_\(view)")
                }
            }
        }
        presenter.showLineUp = false
    }

    /// One character up close, to judge their detail: the whole figure from every side, then the head, chest, back,
    /// belt, hands and boots, in the sun, at 2560 by 1440. `--as <id>` picks who, `--beside <id>` stands another next
    /// to them in the whole-figure views, and `--pistol` puts the rifle away so the chest is clear.
    static func characterShots(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let map = GameMap(id: mapArgument)
        let game = Game(map: map)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: MapBuilder.buildGeometry(map: map, renderer: renderer))
        let frame = RenderFrame()
        game.playerAutopilot = true
        game.startMatch()
        let rig = renderer.rig
        func argument(_ flag: String) -> String? {
            CommandLine.arguments.firstIndex(of: flag).flatMap { $0 + 1 < CommandLine.arguments.count ? CommandLine.arguments[$0 + 1] : nil }
        }
        let who = argument("--as") ?? CharacterRoster.all[CharacterRoster.all.count - 1].id
        let beside = argument("--beside")
        if let weather = argument("--weather").flatMap({ Weather(key: $0) }) {
            map.setWeather(weather)
            renderer.apply(environment: map.environment, area: map.playArea)
        }
        let pistol = CommandLine.arguments.contains("--pistol")
        presenter.showLineUp = true
        for _ in 0..<60 { presenter.buildFrame(frame, dt: 1 / 30) }
        presenter.lineUpPosesManual = true
        let display = presenter.lineUpSoldiers
        guard let index = CharacterRoster.all.firstIndex(where: { $0.id == who }) else {
            print("no character called \(who)")
            return
        }
        let s = display[index]
        let other = beside.flatMap { id in CharacterRoster.all.firstIndex { $0.id == id } }.map { display[$0] }
        let spot = float3(0, game.world.groundHeight(at: float3(0, 2, 22)), 22)
        for d in display { d.pos = float3(0, -50, 0) }
        for d in [s, other].compactMap({ $0 }) {
            d.primary = pistol ? nil : WeaponDef.teamRifle(d.team)
            d.slot = pistol ? 1 : 0
            d.drawT = 0
            d.yaw = .pi
        }
        func place(apart: Bool) {
            s.pos = spot + float3(apart && other != nil ? -0.5 : 0, 0, 0)
            other?.pos = apart ? spot + float3(0.5, 0, 0) : float3(0, -50, 0)
            for _ in 0..<8 { presenter.buildFrame(frame, dt: 1 / 60) }
        }
        /// The camera looks at `target` from `turn` round to the soldier's left (they face +z), `rise` above it.
        func shot(_ name: String, at target: float3, turn: Float, distance: Float, fov: Float, rise: Float = 0) {
            let eye = target + float3(sin(turn) * distance, rise, cos(turn) * distance)
            let d = normalize(target - eye)
            frame.eye = eye
            frame.yaw = atan2(-d.x, -d.z)
            frame.pitch = asin(d.y)
            frame.fovY = fov
            frame.vmItems.removeAll()
            frame.vmSkins.removeAll()
            renderer.ui.begin(size: float2(1600, 900))
            if let cb = renderer.render(frame: frame, width: 2560, height: 1440) {
                cb.commit()
                cb.waitUntilCompleted()
                renderer.savePNG(to: "\(directory)/\(who)_\(name).png")
                timed("\(who)_\(name)", renderer, frame, 2560, 1440)
            }
        }
        func joint(_ j: Int) -> float3 {
            (float4x4(translation: s.pos) * float4x4(rotationY: s.yaw + .pi / 2)).transformPoint(s.anim.globals[j].translation)
        }
        place(apart: true)
        let middle = spot + float3(0, 0.93, 0)
        for (name, turn) in [("full_front", Float(0)), ("full_quarter", 0.7), ("full_left", .pi / 2), ("full_back", .pi), ("full_right", -.pi / 2)] {
            shot(name, at: middle, turn: turn, distance: 3.3, fov: 0.6)
        }
        // The lighter versions drawn further off, seen through a long lens.
        shot("far_10m", at: middle, turn: 0.7, distance: 10, fov: 0.2)
        shot("far_25m", at: middle, turn: 0.7, distance: 25, fov: 0.08)
        place(apart: false)
        let head = joint(rig.head) + float3(0, 0.085, 0.02)
        let chest = joint(rig.spine2) + float3(0, 0.02, 0)
        let hips = joint(rig.hips)
        shot("upper_quarter", at: chest + float3(0, 0.1, 0), turn: 0.55, distance: 1.45, fov: 0.6)
        shot("upper_front", at: chest + float3(0, 0.1, 0), turn: 0, distance: 1.45, fov: 0.6)
        shot("upper_back", at: chest + float3(0, 0.1, 0), turn: .pi, distance: 1.45, fov: 0.6)
        shot("face_front", at: head, turn: 0, distance: 0.85, fov: 0.42)
        shot("face_quarter", at: head, turn: 0.65, distance: 0.85, fov: 0.42)
        shot("face_side", at: head, turn: 1.5, distance: 0.9, fov: 0.42)
        shot("head_back", at: head, turn: 2.6, distance: 0.95, fov: 0.42)
        shot("head_top", at: head + float3(0, 0.05, 0), turn: 0.4, distance: 0.85, fov: 0.42, rise: 0.55)
        shot("face_close", at: head + float3(0, -0.02, 0.06), turn: 0.35, distance: 0.42, fov: 0.42)
        shot("chest", at: chest + float3(0, -0.06, 0.1), turn: 0.25, distance: 0.75, fov: 0.55)
        shot("chest_side", at: chest + float3(0, -0.1, 0), turn: 1.35, distance: 0.8, fov: 0.55)
        shot("back", at: chest + float3(0, -0.05, -0.1), turn: 2.9, distance: 0.85, fov: 0.55)
        shot("belt_left", at: hips + float3(0, 0, 0), turn: 0.9, distance: 0.8, fov: 0.55)
        shot("belt_right", at: hips + float3(0, 0, 0), turn: -0.9, distance: 0.8, fov: 0.55)
        shot("legs", at: spot + float3(0, 0.5, 0), turn: 0.45, distance: 1.25, fov: 0.6)
        shot("boots", at: joint(rig.lFoot) + float3(0, 0.02, 0.05), turn: 0.6, distance: 0.75, fov: 0.55, rise: 0.25)
        shot("hand_left", at: joint(rig.lHand), turn: 0.9, distance: 0.42, fov: 0.5, rise: 0.08)
        shot("hand_right", at: joint(rig.rHand), turn: -0.7, distance: 0.42, fov: 0.5, rise: 0.08)
        // The lighter versions of an outfit that has them: each from as near as a match ever shows it, with the
        // version it takes over from at the same distance to compare.
        let gameFov = Presenter.defaultFieldOfView * .pi / 180
        for (name, detail, distance) in [("near_full", Float(0), Float(7)), ("near_lighter", 7.5, 7), ("far_lighter", 7.5, 20), ("far_lightest", 25, 20)] {
            presenter.lineUpDetail = detail
            for _ in 0..<2 { presenter.buildFrame(frame, dt: 1 / 60) }
            shot("lod_\(name)", at: middle, turn: 0.5, distance: distance, fov: gameFov)
        }
        presenter.lineUpDetail = nil
        presenter.showLineUp = false
    }

    /// `--views <dir> --map <id> --at "x,y,z,yaw,pitch;..."`: the map from each eye given, nobody in the way, no HUD.
    static func views(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--at"), i + 1 < args.count else { print("--at missing"); return }
        let map = GameMap(id: mapArgument)
        let staticItems = MapBuilder.buildGeometry(map: map, renderer: renderer)
        let game = Game(map: map)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: staticItems)
        let frame = RenderFrame()
        game.startMatch()
        for s in game.soldiers { s.pos = float3(0, -50, 0) }
        presenter.showMenuCamera = false
        for (k, spec) in args[i + 1].split(separator: ";").enumerated() {
            let n = spec.split(separator: ",").compactMap { Float($0.trimmingCharacters(in: .whitespaces)) }
            guard n.count == 5 else { continue }
            for _ in 0..<3 { presenter.buildFrame(frame, dt: 1 / 60) }
            frame.vmItems.removeAll()
            frame.vmSkins.removeAll()
            frame.eye = float3(n[0], n[1], n[2])
            frame.yaw = n[3]
            frame.pitch = n[4]
            renderer.ui.begin(size: float2(1600, 900))
            if let cb = renderer.render(frame: frame, width: 1600, height: 900) {
                cb.commit()
                cb.waitUntilCompleted()
                renderer.savePNG(to: "\(directory)/view_\(k).png")
            }
        }
    }

    static func capture(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else {
            print("no Metal device")
            return
        }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let map = GameMap(id: mapArgument)
        let staticItems = MapBuilder.buildGeometry(map: map, renderer: renderer)
        let game = Game(map: map)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: staticItems)
        let hud = HUD(game: game)
        let frame = RenderFrame()
        game.playerAutopilot = true
        game.startMatch()
        let W = 1600, H = 900

        func shot(_ name: String, withHUD: Bool = true) {
            let ui = renderer.ui
            ui.begin(size: float2(1600, 900))
            if withHUD { hud.draw(ui, dt: 1 / 60, cameraYaw: frame.yaw) }
            if let cb = renderer.render(frame: frame, width: W, height: H) {
                cb.commit()
                cb.waitUntilCompleted()
                renderer.savePNG(to: "\(directory)/\(name).png")
            }
        }

        // Static vantage points of the map, no soldiers in the way
        let views: [(String, float3, Float, Float)] = [
            ("view_spawn_yard", float3(0, 1.65, 41), 0, -0.02),
            ("view_mid_south", float3(0, 1.65, 28), 0, 0),
            ("view_street", float3(-20, 1.65, 1), -1.57, 0),
            ("view_east_lane", float3(33, 1.65, 26), 0, 0),
            ("view_site_a", float3(34, 1.65, -8), 0.25, -0.05),
            ("view_warehouse", float3(-35.5, 1.65, -9.5), -0.25, -0.05),
            ("view_warehouse2", float3(-20, 1.65, -25), 1.2, -0.05),
            ("view_tunnel", float3(6, 1.65, -14), -1.57, 0),
            ("view_overhead", float3(0, 60, 60), 0, -0.85),
        ]
        for s in game.soldiers { s.pos = float3(0, -50, 0) }
        for (name, p, yaw, pitch) in views {
            presenter.showMenuCamera = false
            presenter.buildFrame(frame, dt: 1 / 60)
            frame.vmItems.removeAll()
            frame.vmSkins.removeAll()
            frame.eye = p
            frame.yaw = yaw
            frame.pitch = pitch
            shot(name, withHUD: false)
        }

        // All six characters: the picker's line-up, then each alone from the front, back and side and up close,
        // with the three weapons in turn, and their hands on the weapon.
        presenter.showLineUp = true
        for _ in 0..<60 { presenter.buildFrame(frame, dt: 1 / 30) }
        shot("char_lineup", withHUD: false)
        presenter.lineUpPosesManual = true
        let display = presenter.lineUpSoldiers
        let home = display.map { $0.pos }
        for (i, s) in display.enumerated() {
            s.slot = i % 3 == 0 ? 1 : 0
            s.primary = i % 3 == 1 ? .rifle : (i % 3 == 2 ? .marksman : nil)
            // Already drawn, as they would be in a match: mid-draw the gun is still coming up from below.
            s.drawT = 0
            s.pos = home[i]
            s.pos.z = 22
        }
        let id = { (i: Int) in CharacterRoster.all[i].id }
        for (i, s) in display.enumerated() {
            for (j, other) in display.enumerated() where j != i { other.pos = float3(0, -50, 0) }
            s.pos = float3(0, 0, 22)
            for (n, yaw, ey, dist, fov) in [("front", Float.pi, Float(1.0), Float(3.4), Float(0.75)), ("back", Float(0), 1.0, 3.4, 0.75),
                                            ("side", -Float.pi / 2, 1.0, 3.4, 0.75), ("face", Float.pi + 0.35, 1.62, 1.0, 0.6)] {
                s.yaw = yaw
                for _ in 0..<5 { presenter.buildFrame(frame, dt: 1 / 60) }
                frame.eye = float3(0, ey, 22 + dist)
                frame.yaw = 0
                frame.pitch = 0
                frame.fovY = fov
                shot("char_\(id(i))_\(n)", withHUD: false)
            }
            // The head from every side, and moving: hats must hold in the clips where the head moves most.
            func headShot(_ name: String, eye: float3, pitch: Float, fov: Float) {
                frame.eye = eye
                frame.yaw = atan2(-(s.pos.x - eye.x), -(s.pos.z - eye.z))
                frame.pitch = pitch
                frame.fovY = fov
                shot("head_\(id(i))_\(name)", withHUD: false)
            }
            for (n, yaw) in [("back", Float(0)), ("side", -Float.pi / 2), ("quarter", Float.pi * 0.25)] {
                s.yaw = yaw
                for _ in 0..<5 { presenter.buildFrame(frame, dt: 1 / 60) }
                headShot(n, eye: float3(0, 1.7, 23.1), pitch: 0, fov: 0.5)
            }
            for _ in 0..<5 { presenter.buildFrame(frame, dt: 1 / 60) }
            headShot("top", eye: float3(0, 2.75, 22.5), pitch: -1.1, fov: 0.5)
            s.yaw = -.pi / 2
            s.vel = float3(-sin(s.yaw), 0, -cos(s.yaw)) * 5.5
            for _ in 0..<24 { presenter.buildFrame(frame, dt: 1 / 60) }
            headShot("run", eye: float3(0, 1.5, 24.2), pitch: -0.05, fov: 0.75)
            s.vel = .zero
            s.alive = false
            for _ in 0..<40 { presenter.buildFrame(frame, dt: 1 / 60) }
            headShot("death", eye: float3(0.3, 1.5, 24.4), pitch: -0.32, fov: 0.75)
            s.alive = true
            s.anim.reset()
            for _ in 0..<20 { presenter.buildFrame(frame, dt: 1 / 60) }
            s.yaw = -.pi / 2
            for _ in 0..<5 { presenter.buildFrame(frame, dt: 1 / 60) }
            let g = s.anim.globals[renderer.rig.rHand].translation
            let world = (float4x4(translation: s.pos) * float4x4(rotationY: s.yaw + .pi / 2)).transformPoint(g)
            for (n, off, yaw, pitch) in [("near", float3(0, 0.05, 0.42), Float(0), Float(-0.1)), ("top", float3(0, 0.45, 0.12), Float(0), Float(-1.3))] {
                presenter.buildFrame(frame, dt: 1 / 60)
                frame.eye = world + off
                frame.yaw = yaw
                frame.pitch = pitch
                frame.fovY = 0.8
                shot("hand_\(id(i))_\(n)", withHUD: false)
            }
        }
        presenter.showLineUp = false

        // Weapon alignment gallery: weapon space +X (muzzle) should point right, +Y up.
        // A red dot marks the muzzle, green the off-hand position, white the grip origin.
        for s in game.soldiers { s.pos = float3(0, -50, 0) }
        for (i, k) in WeaponKind.allCases.enumerated() {
            presenter.buildFrame(frame, dt: 1 / 60)
            frame.vmItems.removeAll()
            frame.vmSkins.removeAll()
            let def = WeaponDef.def(k)
            let origin = float3(0, 1.5, 25)
            frame.eye = origin + float3(0.15, 0, def.isHandgun ? 0.5 : 0.95)
            frame.yaw = 0
            frame.pitch = 0
            frame.items.append(DrawItem(model: renderer.models.model(def.model), matrix: float4x4(translation: origin) * def.align, baked: float4(0.5, 0.5, 0.5, 1), castsShadow: false))
            func dot(_ p: float3, _ c: float4) {
                let r: Float = 0.012
                let a = origin + p
                func v(_ x: float3, _ u: Float, _ w: Float) -> ParticleVertex {
                    ParticleVertex(px: x.x, py: x.y, pz: x.z + 0.05, u: u, v: w, mode: 3, r: c.x, g: c.y, b: c.z, a: c.w)
                }
                let q = [v(a + float3(-r, r, 0), 0, 0), v(a + float3(r, r, 0), 1, 0), v(a + float3(r, -r, 0), 1, 1), v(a + float3(-r, -r, 0), 0, 1)]
                frame.particles.append(contentsOf: [q[0], q[1], q[2], q[0], q[2], q[3]])
            }
            dot(.zero, float4(1, 1, 1, 1))
            dot(def.muzzle, float4(1, 0, 0, 1))
            dot(def.support, float4(0, 1, 0, 1))
            shot("gallery_\(i)", withHUD: false)
        }

        // First-person arms for each character, playing for their own team
        game.playerAutopilot = false
        for c in CharacterRoster.all {
            game.setupTeams(player: c)
            game.startMatch()
            let p = game.player!
            p.give(.rifle)
            p.slot = 0
            p.drawT = 0
            for _ in 0..<3 { presenter.buildFrame(frame, dt: 1 / 60) }
            shot("fp_\(c.id)")
            p.slot = 1
            p.drawT = 0
            for _ in 0..<3 { presenter.buildFrame(frame, dt: 1 / 60) }
            shot("fp_\(c.id)_pistol")
        }
        game.setupTeams(player: CharacterRoster.fallback)

        // First-person weapon per slot
        game.startMatch()
        game.playerAutopilot = false
        let p = game.player!
        p.pos = float3(0, 0, 28)
        p.yaw = 0
        for (name, kind) in [("fp_pistol", WeaponKind.pistol), ("fp_ak", .rifle), ("fp_m4", .carbine), ("fp_mp5", .smg), ("fp_marksman", .marksman), ("fp_deagle", .heavyPistol), ("fp_m249", .machineGun)] {
            if kind == .pistol {
                p.primary = nil
                p.give(.pistol)
                p.slot = 1
            } else {
                p.give(kind)
            }
            p.drawT = 0
            for _ in 0..<3 { presenter.buildFrame(frame, dt: 1 / 60) }
            shot(name)
        }
        // The throw, at three points, and then one in the air and its blast.
        p.give(.rifle)
        p.drawT = 0
        for (name, fraction) in [("fp_throw_up", Float(0.25)), ("fp_throw_back", 0.6), ("fp_throw_out", 0.92)] {
            p.throwT = Game.throwTime * (1 - fraction)
            for _ in 0..<3 { presenter.buildFrame(frame, dt: 1 / 60) }
            shot(name, withHUD: false)
        }
        p.throwT = 0
        game.thrownGrenades = [ThrownGrenade(id: 1, owner: p.id, pos: p.eye + float3(-0.28, -0.05, -1.0), vel: .zero, resting: true)]
        for _ in 0..<3 { presenter.buildFrame(frame, dt: 1 / 60) }
        shot("frag_air", withHUD: false)
        game.thrownGrenades = [ThrownGrenade(id: 1, owner: p.id, pos: p.pos + float3(0, 0.03, -2.2), vel: .zero, resting: true)]
        for _ in 0..<3 { presenter.buildFrame(frame, dt: 1 / 60) }
        shot("frag_threat")
        let blastAt = p.pos + float3(0, 0.03, -9)
        game.thrownGrenades.removeAll()
        game.presentGrenadeBlast(at: blastAt)
        for (name, frames) in [("frag_blast", 4), ("frag_blast_late", 14), ("frag_smoke", 40)] {
            for _ in 0..<frames {
                game.effects.update(dt: 1 / 60)
                presenter.buildFrame(frame, dt: 1 / 60)
            }
            shot(name)
        }
        game.effects.clear()
        // The view model's hands: zoomed in from the eye, from either side and from below, and the reload and draw.
        for (name, kind) in [("pistol", WeaponKind.pistol), ("ak", .rifle), ("m4", .carbine), ("mp5", .smg), ("marksman", .marksman), ("deagle", .heavyPistol), ("m249", .machineGun)] {
            p.give(kind)
            p.drawT = 0
            for _ in 0..<3 { presenter.buildFrame(frame, dt: 1 / 60) }
            let eye = frame.eye, fov = frame.vmFovY
            for (n, off, yaw, pitch, zoom) in [("zoom", float3.zero, Float(-0.2), Float(-0.26), Float(0.5)), ("left", float3(-0.75, -0.1, -0.5), -.pi / 2, 0, 0.8),
                                               ("right", float3(1, -0.1, -0.5), .pi / 2, 0, 0.8), ("under", float3(0.1, -0.85, -0.55), 0, 1.5, 0.8)] {
                frame.eye = eye + off
                frame.yaw = yaw
                frame.pitch = pitch
                frame.vmFovY = fov * zoom
                shot("vm_\(name)_\(n)", withHUD: false)
            }
            frame.vmFovY = fov
            let def = WeaponDef.def(kind)
            p.reloadT = def.reloadTime * 0.5
            for _ in 0..<3 { presenter.buildFrame(frame, dt: 1 / 60) }
            shot("vm_\(name)_reload")
            p.reloadT = 0
            p.drawT = def.drawTime * 0.6
            for _ in 0..<3 { presenter.buildFrame(frame, dt: 1 / 60) }
            shot("vm_\(name)_draw")
            p.drawT = 0
        }
        // Third-person close-up of how each weapon is held
        if let model = game.soldiers.first(where: { !$0.isPlayer }) {
            for s in game.soldiers where s !== model { s.pos = float3(0, -50, 0) }
            for (name, kind) in [("tp_ak", WeaponKind.rifle), ("tp_m4", .carbine), ("tp_mp5", .smg), ("tp_marksman", .marksman), ("tp_pistol", .pistol), ("tp_deagle", .heavyPistol), ("tp_m249", .machineGun)] {
                model.give(kind)
                model.drawT = 0
                model.pos = float3(0, 0, 22)
                model.vel = .zero
                model.pitch = 0
                model.yaw = -.pi / 2
                for _ in 0..<5 { presenter.buildFrame(frame, dt: 1 / 60) }
                frame.vmItems.removeAll()
                frame.vmSkins.removeAll()
                frame.eye = model.pos + float3(0.1, 1.3, 1.5)
                frame.yaw = 0
                frame.pitch = -0.1
                shot(name, withHUD: false)
                // The same from the off-hand side, closer.
                model.yaw = .pi / 2
                for _ in 0..<5 { presenter.buildFrame(frame, dt: 1 / 60) }
                frame.vmItems.removeAll()
                frame.vmSkins.removeAll()
                frame.eye = model.pos + float3(-0.1, 1.3, 1.0)
                frame.yaw = 0
                frame.pitch = -0.1
                shot("\(name)_left", withHUD: false)
            }
        }
        for (i, s) in display.enumerated() {
            s.yaw = .pi / 2
            s.pos = float3(Float(i) * 1.0 - 1.0, 0, 22)
        }

        // Live gameplay from the autopilot's eyes, sampled across a whole round
        game.playerAutopilot = true
        game.startMatch()
        let dt: Float = 1 / 60
        var t: Float = 0
        var idx = 0
        var nextShot: Float = 8
        var followed = false
        while t < 170 && idx < 16 {
            game.update(dt: dt, playerCmd: nil)
            presenter.buildFrame(frame, dt: dt)
            t += dt
            if !followed && game.player.alive == false { followed = true }
            let inFight = game.soldiers.contains { $0.anim.muzzleFlash > 0 }
            if t > nextShot && (inFight || t > nextShot + 6) {
                shot(String(format: "live_%02d", idx))
                idx += 1
                nextShot = t + 6
            }
        }
        for l in game.roundLog { print(l) }
    }
}
