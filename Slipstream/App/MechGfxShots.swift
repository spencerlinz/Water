import Foundation
import Metal
import simd

/// `--mech-gfx <dir> [--only <text>] [--kinds standard,anvil…] [--weather <key>|own] [--quality 0-4] [--at x,z]`: every mech as
/// it looks, for judging its materials: standing in a sunlit street of Big Austin with someone at its feet for scale, from
/// in front as somebody on the pavement sees it, from behind, up its leg from beside its foot, at its chest, close to its
/// shin; and out of its seat (ahead, down, left), with no HUD. `--weather` draws the lot under one weather. Beside each
/// picture's name, its median time on the GPU with the mech drawn, with it drawn plain and without it (only worth reading with nothing else
/// drawing). `MARKS=3` in the environment puts every upgrade on at that mark, `HEALTH=0.2` hurts it.
enum MechGfxShots {
    static let names: [Mech.Kind: String] = [.standard: "standard", .anvil: "anvil", .sylvara: "sylvara", .cleric: "gabriel", .phasm: "phasm", .seeker: "seeker", .raijin: "raijin"]

    static func run(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let env = ProcessInfo.processInfo.environment
        let map = GameMap(id: .austin)
        let items = MapBuilder.buildGeometry(map: map, renderer: renderer)
        renderer.quality = .preset(GraphicsQuality.forced ?? GraphicsQuality.top)
        let game = Game(map: map)
        simRandom.state = 5
        game.setupRoyale(player: CharacterRoster.fallback, players: 30, seed: 5)
        if let w = GfxShots.value("--weather") {
            map.setWeather(Weather(key: w))
            renderer.apply(environment: map.environment, area: map.playArea)
        }
        let presenter = Presenter(game: game, renderer: renderer, staticItems: items)
        let frame = RenderFrame()
        guard let r = game.royale, let me = game.player, let ws = renderer.worldStream else { return }
        let world = map.world
        let waitStart = Date()
        while world.shots == nil && Date().timeIntervalSince(waitStart) < 90 { Thread.sleep(forTimeInterval: 0.05) }
        for s in game.soldiers where s.kit.aboard { game.leaveShip(s, r) }
        r.phase = .live
        for s in game.soldiers where s !== me { s.brain = nil; s.pos = float3(5000, 0, 5000) }
        for s in game.soldiers where s.npc { s.alive = false }
        me.brain = nil
        let W = 1600, H = 900
        var plain = false           // with none of what `dressMech` adds: what that costs
        @discardableResult
        func render() -> Double {
            presenter.buildFrame(frame, dt: 1 / 60)
            if plain {
                frame.items.removeAll { $0.mech.x == Presenter.MechCoat.kit.rawValue }
                for i in frame.items.indices { frame.items[i].mech = .zero; frame.items[i].mechSoot = .zero }
                frame.cabGlass.removeAll()
            }
            renderer.ui.begin(size: float2(Float(W), Float(H)))
            guard let cb = renderer.render(frame: frame, width: W, height: H) else { return 0 }
            cb.commit()
            cb.waitUntilCompleted()
            return (cb.gpuEndTime - cb.gpuStartTime) * 1000
        }
        func settle() {
            var calm = 0
            for _ in 0..<900 {
                render()
                if ws.isSettled && ws.stats.fallbacks == 0 { calm += 1 } else { calm = 0 }
                if calm >= 4 { return }
                Thread.sleep(forTimeInterval: 0.002)
            }
        }

        // Down Congress Avenue, the first place the sun reaches a mech's shins and shoulders both, with room in front of it.
        var spot = float3(0, 0, 40)
        if let at = GfxShots.value("--at")?.split(separator: ",").compactMap({ Float($0) }), at.count == 2 {
            spot = float3(at[0], 0, at[1])
        } else {
            let sun = normalize(float3(0.673, 0.504, -0.545))
            search: for z in stride(from: Float(150), through: -760, by: -6) {
                for x: Float in [0, 6, -6] {
                    let g = world.groundHeight(at: float3(x, 60, z), radius: 0.5)
                    let lit = [Float(1), 5, 9, 14].allSatisfy { world.raycast(origin: float3(x, g + $0, z), dir: sun, maxT: 400) == nil }
                    let clear = [Float(1.5), 4, 8].allSatisfy { world.raycast(origin: float3(x, g + $0, z), dir: float3(0, 0, -1), maxT: 60) == nil }
                    if lit && clear { spot = float3(x, 0, z); break search }
                }
            }
        }
        print("mech-gfx: at \(spot.x), \(spot.z)")
        let only = GfxShots.value("--only")
        let kinds = GfxShots.value("--kinds")?.split(separator: ",").map(String.init)
        let marks = env["MARKS"].flatMap { Int($0) } ?? 0
        for kind in Mech.Kind.allCases {
            let name = names[kind] ?? "\(kind)"
            if let kinds, !kinds.contains(name) { continue }
            game.effects.clear()
            let m = Mech(id: 90 + Int(kind.rawValue), owner: me.id, squad: me.squad, at: spot, yaw: 0, kind: kind)
            m.dropT = 0
            let loadout = Mech.Loadout.every(kind, at: marks)
            m.features = marks > 0 ? loadout.features : .all
            if marks > 0 { m.marks = loadout.marks }
            m.health = m.maxHealth * (env["HEALTH"].flatMap { Float($0) } ?? 1)
            m.pos.y = game.mechGround(m.pos + float3(0, 30, 0))
            game.mechs.append(m)
            me.pos = m.pos + float3(3, 0, 0)
            game.boardMech(me, m)
            m.embarkT = 1
            m.states.kneel = 0
            for _ in 0..<120 { game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: m.yaw, pitch: 0)); m.states.kneel = 0 }
            // Someone by its foot, for its size.
            if let o = game.soldiers.first(where: { $0 !== me && !$0.npc }) {
                let p = m.pos + float3(m.spec.height * 0.3 + 0.6, 0, -2.2)
                o.pos = float3(p.x, world.groundHeight(at: p + float3(0, 2, 0), radius: 0.2), p.z)
                o.yaw = 2.6
                o.vel = .zero
                o.onGround = true
                o.motion = Motion()
            }
            func shot(_ view: String, _ camera: DirectedCamera?) {
                if let only, !"\(name)_\(view)".contains(only) { return }
                presenter.directedCamera = camera
                settle()
                renderer.savePNG(to: "\(directory)/\(name)_\(view).png")
                // By turns, so that the clock's ups and downs fall on all three alike.
                var took = [[Double]](repeating: [], count: 3)
                for _ in 0..<40 {
                    for k in 0..<3 {
                        plain = k == 1
                        presenter.skipMech = k == 2 ? m.id : nil
                        render()
                        took[k].append(render())
                    }
                }
                plain = false
                presenter.skipMech = nil
                render()
                let mid = took.map { $0.sorted()[$0.count / 2] }
                print(String(format: "%@  GPU %.2f ms, %.2f undressed, %.2f without it", "\(name)_\(view)".padding(toLength: 20, withPad: " ", startingAt: 0), mid[0], mid[1], mid[2]))
            }
            let h = m.spec.height, base = m.pos
            let p = game.drawnPose(of: m)
            func ground(_ x: Float, _ z: Float, _ up: Float) -> float3 {
                float3(base.x + x, world.groundHeight(at: float3(base.x + x, base.y + 3, base.z + z), radius: 0.1) + up, base.z + z)
            }
            // (It faces -Z; the sun is ahead of it and to its right.)
            shot("front", DirectedCamera(eye: ground(h * 0.62, -h * 1.35, 1.7), target: base + float3(0, h * 0.52, 0), fov: 48))
            shot("back", DirectedCamera(eye: ground(h * 0.85, h * 1.1, 1.7), target: base + float3(0, h * 0.52, 0), fov: 48))
            shot("up", DirectedCamera(eye: ground(h * 0.2, -h * 0.42, 1.7), target: base + float3(0, h * 0.72, 0), fov: 70))
            let chest = p.torso.transformPoint(float3(0, 0.9, -0.3) * Mech.size)
            shot("chest", DirectedCamera(eye: chest + normalize(float3(0.75, 0.25, -1)) * h * 0.42, target: chest, fov: 50))
            let shin = p.shin[0].transformPoint(float3(0, -0.5, 0) * Mech.size)
            shot("shin", DirectedCamera(eye: shin + normalize(float3(0.9, 0.1, -1)) * Swift.max(3.2, h * 0.24), target: shin, fov: 45))
            for (look, dyaw, pitch) in [("seat", Float(0), Float(0)), ("seat_down", 0, -0.45), ("seat_left", 0.9, -0.1)] {
                if let only, !"\(name)_\(look)".contains(only) { continue }
                presenter.directedCamera = nil
                let cmd = UserCmd(yaw: m.yaw + dyaw, pitch: pitch)
                for _ in 0..<90 { game.update(dt: 1 / 60, playerCmd: cmd); render() }
                shot(look, nil)
            }
            presenter.directedCamera = nil
            game.leaveMech(me, m, ejected: false)
            game.mechs.removeAll { $0 === m }
        }
    }
}
