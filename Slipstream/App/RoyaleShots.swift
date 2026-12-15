import Foundation
import Metal
import QuartzCore
import simd

/// `--royale-shots <dir> [--map <id>]`: renders a royale match at moments worth looking at (on the ship, falling,
/// landed, looting, in a fight, the full map, the end) with the HUD, without a window.
enum RoyaleShots {
    static func run(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let mapID = RoyaleSim.arg("--map").flatMap(MapID.init(rawValue:)) ?? .timberfall
        let map = GameMap(id: mapID)
        if map.royale == nil { map.royale = RoyaleSim.makeTestLayout(map) }
        let items = MapBuilder.buildGeometry(map: map, renderer: renderer)
        let game = Game(map: map)
        game.playerAutopilot = true
        game.setupRoyale(player: CharacterRoster.fallback, squads: 8, size: 3, seed: 3, pace: 0.6)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: items)
        let hud = HUD(game: game)
        hud.inputName = { InputCode.label(ControlSettings().keyboardCode($0)) }
        let mapPicture = MapPicture.make(device: renderer.device, game: game)
        hud.mapPicture = { mapPicture }
        let frame = RenderFrame()
        var shot = 0
        func snap(_ name: String, map showMap: Bool = false) {
            hud.showScoreboard = showMap
            presenter.buildFrame(frame, dt: 1 / 60)
            renderer.ui.begin(size: UIAudit.ui(1600, 900))
            hud.draw(renderer.ui, dt: 1 / 60, cameraYaw: frame.yaw)
            if let cb = renderer.render(frame: frame, width: UIAudit.pixels(1600, 900).w, height: UIAudit.pixels(1600, 900).h) {
                cb.commit()
                cb.waitUntilCompleted()
            }
            shot += 1
            let path = "\(directory)/\(String(format: "%02d", shot))_\(name).png"
            renderer.savePNG(to: path)
            print("saved \(path)")
        }
        func run(_ seconds: Float, until: (() -> Bool)? = nil) {
            var t: Float = 0
            while t < seconds {
                game.update(dt: 1 / 60, playerCmd: nil)
                presenter.buildFrame(frame, dt: 1 / 60)
                t += 1 / 60
                if let u = until, u() { return }
            }
        }
        let r = game.royale!
        // Keep the player aboard for the first shots.
        let p = game.player!
        p.kit.dropTarget = nil
        run(2)
        snap("aboard")
        run(30, until: { !p.kit.aboard })
        run(1.5)
        snap("skydive")
        run(60, until: { p.onGround })
        run(1)
        snap("landed")
        // One of every kind of loot in a row on the ground in front of the player, near and further off: each must be
        // known by its shape.
        do {
            let saved = (p.pos, p.yaw, p.pitch)
            // Standing and unhurt, whatever the bots have done to them by now, so nothing but the loot is in the picture.
            p.alive = true
            p.health = 100
            p.kit.downed = false
            p.hurtFlash = 0
            p.pos.y = game.world.groundHeight(at: p.pos + float3(0, 1.5, 0))
            let fwd = float3(-sin(p.yaw), 0, -cos(p.yaw)), side = float3(cos(p.yaw), 0, -sin(p.yaw))
            let kinds = LootType.allCases
            for (k, type) in kinds.enumerated() {
                let row = Float(k / 6), col = Float(k % 6) - 2.5
                var at = p.pos + fwd * (3.2 + row * 0.9) + side * col * 0.7
                at.y = game.world.groundHeight(at: at + float3(0, 1.5, 0))
                r.addLoot(type == .gun ? LootItem(type: .gun, gun: .carbine, pos: at) : LootItem(type: type, pos: at))
            }
            p.pitch = -0.5
            snap("loot_kinds_near")
            p.pos -= fwd * 5
            p.pitch = -0.28
            snap("loot_kinds_mid")
            (p.pos, p.yaw, p.pitch) = saved
        }
        run(20)
        snap("looting")
        snap("full_map", map: true)
        // Loot on open ground, from near, middling and far: how well it stands out.
        if let gun = r.loot.indices.filter({ i in
            let it = r.loot[i]
            let ground = game.world.terrain?.height(it.pos.x, it.pos.z) ?? 0
            return !it.taken && it.type == .gun && abs(it.pos.y - ground) < 0.4
        }).min(by: { length(r.loot[$0].pos - p.pos) < length(r.loot[$1].pos - p.pos) }) {
            let target = r.loot[gun].pos
            let saved = (p.pos, p.yaw, p.pitch)
            for (name, d) in [("loot_near", Float(5)), ("loot_mid", 18), ("loot_far", 45)] {
                var at = target + float3(d * 0.8, 0, d * 0.6)
                at.y = game.world.groundHeight(at: at + float3(0, 3, 0))
                p.pos = at
                let to = target - p.eye
                p.yaw = atan2(-to.x, -to.z)
                p.pitch = atan2(to.y, length(float2(to.x, to.z)))
                presenter.buildFrame(frame, dt: 1 / 60)
                snap(name)
            }
            (p.pos, p.yaw, p.pitch) = saved
        }
        func look(from at: float3, to target: float3) {
            p.pos = at
            let to = target - p.eye
            p.yaw = atan2(-to.x, -to.z)
            p.pitch = atan2(to.y, length(float2(to.x, to.z)))
        }
        let saved = (p.pos, p.yaw, p.pitch)
        // A buy station: from a few metres off, then standing at it with the menu open and some money.
        if let st = r.stations.min(by: { length($0.pos - p.pos) < length($1.pos - p.pos) }) {
            let front = float3(sin(st.yaw), 0, cos(st.yaw))
            var at = st.pos + front * 6 + float3(-front.z, 0, front.x) * 2
            at.y = game.world.groundHeight(at: at + float3(0, 3, 0))
            look(from: at, to: st.pos + float3(0, 1.2, 0))
            snap("station")
            at = st.pos + front * 1.6
            at.y = game.world.groundHeight(at: at + float3(0, 3, 0))
            look(from: at, to: st.pos + float3(0, 1.2, 0))
            p.money = 1450
            snap("station_prompt")
            hud.showBuy = true
            snap("station_menu")
            hud.showBuy = false
        }
        // A squadmate in the crosshair: their outline and name.
        if let mate = game.soldiers.first(where: { $0 !== p && $0.squad == p.squad && $0.alive }) {
            let back = float3(sin(mate.yaw), 0, cos(mate.yaw))
            // Stand where the mate stands, a few metres behind them, so they're in plain view.
            mate.pos = p.pos + float3(4, 0, -6)
            mate.pos.y = game.world.groundHeight(at: mate.pos + float3(0, 3, 0))
            var at = mate.pos + back * 7 + float3(1, 0, 0)
            at.y = game.world.groundHeight(at: at + float3(0, 3, 0))
            look(from: at, to: mate.pos + float3(0, 1.15, 0))
            snap("teammate")
        }
        // Upstairs in a building: the guns and supplies on a floor.
        if let up = r.loot.indices.first(where: { i in
            let it = r.loot[i]
            let ground = game.world.terrain?.height(it.pos.x, it.pos.z) ?? 0
            return it.type == .gun && it.pos.y - ground > 3 && it.pos.y - ground < 6 && length(it.pos - p.pos) < 400
        }) {
            let target = r.loot[up].pos
            var best: float3?
            for k in 0..<16 {
                let a = Float(k) * .pi / 8
                var at = target + float3(cos(a), 0, sin(a)) * 3.2
                at.y = target.y - 0.05
                if !game.world.overlaps(AABB(min: at + float3(-0.3, 0.1, -0.3), max: at + float3(0.3, 1.8, 0.3))),
                   game.world.lineOfSight(at + float3(0, 1.6, 0), target + float3(0, 0.2, 0)) { best = at; break }
            }
            if let at = best {
                look(from: at, to: target)
                p.pitch -= 0.15
                snap("indoor_loot")
            }
        }
        (p.pos, p.yaw, p.pitch) = saved
        run(600, until: { game.soldiers.contains { $0.alive && $0 !== p && game.isEnemy($0, p) && length($0.pos - p.pos) < 40 } })
        snap("contact")
        run(1500, until: { r.phase == .ended || !p.alive })
        snap(p.alive ? "end" : "dead")
        run(1500, until: { r.phase == .ended || game.soldiers.filter { $0.squad == p.squad && !$0.alive }.count >= 2 })
        snap("map_deaths", map: true)
        run(1500, until: { r.phase == .ended })
        run(1)
        // The squads on show: the player's, then the champions (skipped if they're the same).
        for t in [RoyaleShowcase.squadStart + 1, RoyaleShowcase.championsStart + 1] {
            guard let shown = RoyaleShowcase.shown(game, r, t: t) else { continue }
            presenter.showSquad(RoyaleShowcase.members(game, squad: shown.squad))
            hud.showcase = (shown: shown, xs: (0..<3).map { presenter.showcaseScreenX($0) })
            for _ in 0..<90 { presenter.buildFrame(frame, dt: 1 / 60) }
            snap(shown.champions ? "showcase_champions" : "showcase_squad")
        }
        presenter.showSquad(nil)
        hud.showcase = nil
        snap("results")
    }
}

/// `--match-bench [--width w --height h] [--seed n]`: renders a whole royale match on Austin, every frame, with all the
/// soldiers, the HUD and the simulation, and reports frame times by stage of the match. The camera is the player's
/// (an autopilot bot), then whoever it spectates once it is dead.
enum MatchBench {
    static func run() {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        let w = RoyaleSim.arg("--width").flatMap(Int.init) ?? 1920, h = RoyaleSim.arg("--height").flatMap(Int.init) ?? 1080
        let map = GameMap(id: RoyaleSim.royaleMap)
        let items = MapBuilder.buildGeometry(map: map, renderer: renderer)
        let game = Game(map: map)
        game.playerAutopilot = true
        game.setupRoyale(player: CharacterRoster.fallback, size: 3, players: RoyaleSim.arg("--players").flatMap(Int.init) ?? Game.royalePlayers, seed: RoyaleSim.arg("--seed").flatMap(UInt64.init) ?? 5)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: items)
        let hud = HUD(game: game)
        hud.inputName = { InputCode.label(ControlSettings().keyboardCode($0)) }
        let frame = RenderFrame()
        let r = game.royale!
        var stats: [String: (cpu: [Double], gpu: [Double], frame: [Double])] = [:]
        var order: [String] = []
        let start = CACurrentMediaTime()
        var last = start
        var watched: Soldier?
        while r.phase != .ended && r.time < 1500 {
            let p = game.player!
            let stage: String
            if p.kit.aboard { stage = "dropship" }
            else if !p.alive { stage = "spectating" }
            else if !p.onGround && p.pos.y - map.world.groundHeight(at: p.pos) > 10 { stage = "skydive" }
            else { stage = r.stage < 3 ? "ground, early rings" : "ground, late rings" }
            let t0 = CACurrentMediaTime()
            game.update(dt: 1 / 60, playerCmd: nil)
            if !p.alive && (watched == nil || !watched!.alive) { watched = game.soldiers.first { $0.alive } }
            presenter.buildFrame(frame, dt: 1 / 60, cameraSoldierOverride: p.alive ? nil : watched)
            renderer.ui.begin(size: UIAudit.ui(1600, 900))
            hud.draw(renderer.ui, dt: 1 / 60, cameraYaw: frame.yaw)
            guard let cb = renderer.render(frame: frame, width: w, height: h) else { continue }
            let t1 = CACurrentMediaTime()
            cb.commit()
            cb.waitUntilCompleted()
            let t2 = CACurrentMediaTime()
            if stats[stage] == nil {
                stats[stage] = ([], [], [])
                order.append(stage)
            }
            stats[stage]!.cpu.append((t1 - t0) * 1000)
            stats[stage]!.gpu.append((cb.gpuEndTime - cb.gpuStartTime) * 1000)
            stats[stage]!.frame.append((t2 - t0) * 1000)
            if t2 - last > 15 {
                last = t2
                print(String(format: "  %.0f s of match rendered (%@), %d alive", r.time, stage, game.soldiers.filter(\.alive).count))
            }
        }
        func pct(_ a: [Double], _ q: Double) -> Double {
            let s = a.sorted()
            return s.isEmpty ? 0 : s[Swift.min(s.count - 1, Int(Double(s.count) * q))]
        }
        print(String(format: "GPU %@, %dx%d, %d soldiers, match %.0f s, rendered in %.0f s", device.name, w, h, game.soldiers.count, r.time, CACurrentMediaTime() - start))
        print("stage                 frames   CPU (sim+frame+encode) p50/p95/p99/max   GPU p50/p95/p99/max      whole frame p50/p99/max")
        var all: [Double] = []
        for k in order {
            let s = stats[k]!
            all += s.frame
            print(String(format: "%-20@ %7d   %5.2f/%5.2f/%5.2f/%6.2f            %5.2f/%5.2f/%5.2f/%6.2f    %5.2f/%5.2f/%6.2f",
                         k as NSString, s.cpu.count, pct(s.cpu, 0.5), pct(s.cpu, 0.95), pct(s.cpu, 0.99), s.cpu.max() ?? 0,
                         pct(s.gpu, 0.5), pct(s.gpu, 0.95), pct(s.gpu, 0.99), s.gpu.max() ?? 0, pct(s.frame, 0.5), pct(s.frame, 0.99), s.frame.max() ?? 0))
        }
        let over = all.filter { $0 > 16.67 }.count
        print(String(format: "all %d frames: p50 %.2f ms, p99 %.2f ms, p99.9 %.2f ms, max %.2f ms; %d over 16.7 ms", all.count, pct(all, 0.5), pct(all, 0.99), pct(all, 0.999), all.max() ?? 0, over))
    }
}

/// `--dropship-shots <dir>`: the royale's dropship over Austin from the chase camera aboard, then from round about it
/// (side, below, ahead, above, under the ramp, the cockpit), and from a skydiver just after jumping. No window.
enum DropshipShots {
    static func run(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let map = GameMap(id: RoyaleSim.royaleMap)
        let items = MapBuilder.buildGeometry(map: map, renderer: renderer)
        let game = Game(map: map)
        game.playerAutopilot = false
        game.setupRoyale(player: CharacterRoster.fallback, squads: 4, size: 3, seed: 5, pace: 0.6)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: items)
        let frame = RenderFrame()
        let r = game.royale!
        let p = game.player!
        func step(_ seconds: Float) {
            var t: Float = 0
            while t < seconds {
                game.update(dt: 1 / 60, playerCmd: nil)
                t += 1 / 60
            }
        }
        func snap(_ name: String, eye: ((float3, float3, float3) -> (float3, float3))? = nil) {
            presenter.buildFrame(frame, dt: 1 / 60)
            if let eye {
                let fwd = r.shipDir, right = float3(-fwd.z, 0, fwd.x), up = float3(0, 1, 0)
                let (at, look) = eye(fwd, right, up)
                let o = r.shipPos + at
                let d = normalize(r.shipPos + look - o)
                frame.eye = o
                frame.yaw = atan2(-d.x, -d.z)
                frame.pitch = asin(d.y)
                frame.vmItems.removeAll()
                frame.vmSkins.removeAll()
                frame.vmParticles.removeAll()
            }
            if let cb = renderer.render(frame: frame, width: UIAudit.pixels(1600, 900).w, height: UIAudit.pixels(1600, 900).h) {
                cb.commit()
                cb.waitUntilCompleted()
            }
            let path = "\(directory)/\(name).png"
            renderer.savePNG(to: path)
            print("saved \(path)")
        }
        step(3)
        p.yaw = atan2(-r.shipDir.x, -r.shipDir.z)
        p.pitch = -0.12
        snap("01_chase")
        p.yaw += 0.9
        p.pitch = -0.3
        snap("02_chase_turned")
        // Further on, over the city.
        step(12)
        snap("03_side", eye: { f, r, u in (r * 48 + u * 3, f * 1) })
        snap("03b_side_close", eye: { f, r, u in (r * 26 + u * 4 - f * 3, -f * 3) })
        snap("04_below_behind", eye: { f, r, u in (-f * 40 - u * 26 + r * 12, f * 2) })
        snap("05_front_quarter", eye: { f, r, u in (f * 42 + r * 28 + u * 8, .zero) })
        snap("06_above_rear", eye: { f, r, u in (-f * 30 - r * 26 + u * 22, .zero) })
        snap("07_ramp", eye: { f, r, u in (-f * 24 - u * 9 + r * 3, f * 6 - u * 1) })
        snap("08_below", eye: { f, r, u in (-u * 30 + f * 4 + r * 3, f * 0.5) })
        snap("09_cockpit_close", eye: { f, r, u in (f * 24 + r * 9 + u * 4, f * 13) })
        game.playerJump()
        step(0.8)
        // Where the skydiver is, looking back up at the ship.
        snap("10_after_jump", eye: { _, _, _ in (p.pos + float3(0, 1.5, 0) - r.shipPos, .zero) })
    }
}
