import Foundation
import Metal
import simd

/// `--seat-views <dir>`: how well a pilot sees out of each mech. Every mech in turn stands in the same street with you
/// in its seat, and you look ahead, left, right, up and down. Each look is drawn three ways: as you see it, with no
/// panel (no HUD), and with the mech not drawn at all. Comparing them gives how much of the screen the cab and the HUD
/// cover, printed per mech; the pictures are `<mech>_<look>.png` (as seen), `_bare` and `_clear`.
enum SeatViews {
    static let looks: [(String, Float, Float)] = [("ahead", 0, 0), ("left", 0.9, 0), ("right", -0.9, 0), ("up", 0, 0.45), ("down", 0, -0.4)]

    static func run(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let map = GameMap(id: .austin)
        let items = MapBuilder.buildGeometry(map: map, renderer: renderer)
        let game = Game(map: map)
        simRandom.state = 5
        game.setupRoyale(player: CharacterRoster.fallback, players: 30, seed: 5)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: items)
        let hud = HUD(game: game)
        hud.inputName = { InputCode.label(ControlSettings().keyboardCode($0)) }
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
        func render(hudOn: Bool) {
            presenter.buildFrame(frame, dt: 1 / 60)
            renderer.ui.begin(size: float2(Float(W), Float(H)))
            if hudOn { hud.draw(renderer.ui, dt: 1 / 60, cameraYaw: frame.yaw) }
            if let cb = renderer.render(frame: frame, width: W, height: H) {
                cb.commit()
                cb.waitUntilCompleted()
            }
        }
        func settle() {
            var calm = 0
            for _ in 0..<900 {
                render(hudOn: true)
                if ws.isSettled && ws.stats.fallbacks == 0 { calm += 1 } else { calm = 0 }
                if calm >= 4 { return }
                Thread.sleep(forTimeInterval: 0.002)
            }
        }
        let at = r.stations.first.map { $0.pos + float3(30, 0, 0) } ?? me.pos
        for kind in Mech.Kind.allCases {
            let m = Mech(id: 90 + Int(kind.rawValue), owner: me.id, squad: me.squad, at: at, yaw: 0, kind: kind)
            m.dropT = 0
            m.features = .all
            m.health = m.spec.maxHealth
            m.pos.y = game.mechGround(m.pos + float3(0, 3, 0))
            game.mechs.append(m)
            me.pos = m.pos + float3(3, 0, 0)
            game.boardMech(me, m)
            m.embarkT = 1
            m.states.kneel = 0
            for _ in 0..<120 { game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: m.yaw, pitch: 0)); m.states.kneel = 0 }
            settle()
            for (name, dyaw, pitch) in looks {
                let cmd = UserCmd(yaw: m.yaw + dyaw, pitch: pitch)
                for _ in 0..<90 { game.update(dt: 1 / 60, playerCmd: cmd); render(hudOn: false) }
                settle()
                let base = "\(directory)/\(kind.spec.name.replacingOccurrences(of: " ", with: "_"))_\(name)"
                render(hudOn: true)
                renderer.savePNG(to: base + ".png")
                render(hudOn: false)
                renderer.savePNG(to: base + "_bare.png")
                presenter.skipMech = m.id
                render(hudOn: false)
                render(hudOn: false)
                renderer.savePNG(to: base + "_clear.png")
                presenter.skipMech = nil
                print(String(format: "%@ %@: eye %.2f m up, fov %.0f°", kind.spec.name, name, frame.eye.y - m.pos.y, frame.fovY * 180 / .pi))
            }
            game.leaveMech(me, m, ejected: false)
            game.mechs.removeAll { $0 === m }
        }
    }
}
