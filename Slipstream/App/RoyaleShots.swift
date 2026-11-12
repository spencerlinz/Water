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
        let frame = RenderFrame()
        var shot = 0
        func snap(_ name: String, map showMap: Bool = false) {
            hud.showScoreboard = showMap
            presenter.buildFrame(frame, dt: 1 / 60)
            renderer.ui.begin(size: float2(1600, 900))
            hud.draw(renderer.ui, dt: 1 / 60, cameraYaw: frame.yaw)
            if let cb = renderer.render(frame: frame, width: 1600, height: 900) {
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
        run(20)
        snap("looting")
        snap("full_map", map: true)
        run(600, until: { game.soldiers.contains { $0.alive && $0 !== p && game.isEnemy($0, p) && length($0.pos - p.pos) < 40 } })
        snap("contact")
        run(1500, until: { r.phase == .ended || !p.alive })
        snap(p.alive ? "end" : "dead")
        run(1500, until: { r.phase == .ended })
        run(1)
        snap("results")
    }
}
