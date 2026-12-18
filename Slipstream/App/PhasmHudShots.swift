import Foundation
import Metal
import simd

/// `--phasm-hud-shots <dir>`: PHASM's mech panel (`HUD.drawPhasmRevolver`) from its pilot's seat, rendered with no window:
/// on the shotgun, changed over to the pistol with the swap key, two shots fired, and empty and reloading. For the
/// revolver slot's switcher, its shell and bullet icons lit and dim.
enum PhasmHudShots {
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
        var shot = 0
        func render() {
            presenter.directedCamera = nil
            presenter.buildFrame(frame, dt: 1 / 60)
            renderer.ui.begin(size: float2(Float(W), Float(H)))
            hud.draw(renderer.ui, dt: 1 / 60, cameraYaw: frame.yaw)
            if let cb = renderer.render(frame: frame, width: W, height: H) {
                cb.commit()
                cb.waitUntilCompleted()
            }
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
        func play(_ seconds: Float, _ edit: (inout UserCmd) -> Void = { _ in }, once: Bool = false) {
            var t: Float = 0, first = true
            while t < seconds {
                var c = UserCmd(yaw: me.yaw, pitch: me.pitch)
                if first || !once { edit(&c) }
                first = false
                game.update(dt: 1 / 60, playerCmd: c)
                render()
                t += 1 / 60
            }
        }
        func snap(_ name: String) {
            render()
            shot += 1
            let path = "\(directory)/\(String(format: "%02d", shot))_\(name).png"
            renderer.savePNG(to: path)
            print("saved \(path)")
        }
        // On open ground by a station, in PHASM with all it can have.
        let at = r.stations.first.map { $0.pos + float3(30, 0, 0) } ?? me.pos
        me.pos = float3(at.x, world.groundHeight(at: at + float3(0, 40, 0), radius: 0.2), at.z)
        me.vel = .zero
        me.onGround = true
        let m = Mech(id: 98, owner: me.id, squad: me.squad, at: me.pos + float3(4, 0, 0), yaw: me.yaw, kind: .phasm)
        m.dropT = 0
        m.features = .all
        m.health = m.spec.maxHealth
        m.pos.y = game.mechGround(m.pos + float3(0, 3, 0))
        game.mechs.append(m)
        game.boardMech(me, m)
        m.embarkT = 1
        play(0.6)
        settle()
        snap("shotgun")
        play(0.6, { $0.selectSlot = 1 }, once: true)
        snap("pistol")
        play(0.05, { $0.fire = true })
        play(0.3)
        play(0.05, { $0.fire = true })
        play(0.2)
        snap("pistol_two_fired")
        m.phasm.ammo = 0
        play(0.05, { $0.reload = true }, once: true)
        play(0.5)
        snap("pistol_reloading")
        play(0.6, { $0.selectSlot = 0 }, once: true)
        snap("back_to_shotgun")
    }
}
