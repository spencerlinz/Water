import Foundation
import Metal
import simd

/// `--sight-shots <dir>`: every gun down its iron sights in first person on Saltline, with a thin red cross at the very
/// middle of the picture (where the round goes, `Game.fire`), for checking that each gun's sights sit on it.
enum SightShots {
    static let kinds: [WeaponKind] = [.rifle, .carbine, .smg, .machineGun, .pistol, .heavyPistol, .fal]

    static func run(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let map = GameMap(id: .saltline)
        let items = MapBuilder.buildGeometry(map: map, renderer: renderer)
        let game = Game(map: map)
        game.setupTeams(player: CharacterRoster.fallback, name: "You")
        game.startMatch()
        game.phase = .live
        let presenter = Presenter(game: game, renderer: renderer, staticItems: items)
        let frame = RenderFrame()
        let me = game.player!
        for s in game.soldiers where s !== me {
            s.brain = nil
            s.pos = float3(0, -60, 0)
        }
        me.brain = nil
        game.playerAutopilot = false
        let at = float3(0, map.world.groundHeight(at: float3(0, 4, 22)), 22)
        let W = 1600, H = 900
        for kind in kinds {
            let w = WeaponDef.def(kind)
            me.alive = true
            me.pos = at
            me.vel = .zero
            me.yaw = 0
            me.pitch = 0
            me.onGround = true
            if w.isHandgun {
                me.primary = nil
                me.equip(kind, mag: w.magazine, reserve: w.reserve)
                me.slot = 1
            } else {
                me.equip(kind, mag: w.magazine, reserve: w.reserve)
                me.slot = 0
            }
            me.drawT = 0
            me.reloadT = 0
            me.scoped = true
            me.adsT = 1
            for _ in 0..<60 { presenter.buildFrame(frame, dt: 1 / 60) }
            let ui = renderer.ui
            ui.begin(size: float2(Float(W), Float(H)))
            let cx = Float(W) / 2, cy = Float(H) / 2
            ui.rect(cx - 0.5, cy - 14, 1, 10, float4(1, 0.1, 0.1, 1))
            ui.rect(cx - 0.5, cy + 4, 1, 10, float4(1, 0.1, 0.1, 1))
            ui.rect(cx - 14, cy - 0.5, 10, 1, float4(1, 0.1, 0.1, 1))
            ui.rect(cx + 4, cy - 0.5, 10, 1, float4(1, 0.1, 0.1, 1))
            if let cb = renderer.render(frame: frame, width: W, height: H) {
                cb.commit()
                cb.waitUntilCompleted()
            }
            renderer.savePNG(to: "\(directory)/\(kind)_sights.png")
            print("saved \(kind)")
        }
    }
}
