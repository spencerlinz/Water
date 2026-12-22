import Foundation
import Metal
import simd

/// `--end-shots <dir>`: the end of a battle royale, for one alone, a pair and three: the squad about the middle of the
/// picture, and a badge or a level just earned in a strip under them, never over them.
enum EndShots {
    static func run(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let map = GameMap(id: .austin)
        let items = MapBuilder.buildGeometry(map: map, renderer: renderer)
        for size in 1...3 {
            let game = Game(map: map)
            simRandom.state = 5
            game.setupRoyale(player: CharacterRoster.fallback, size: size, players: size * 10, seed: 5)
            guard let r = game.royale, let me = game.player else { return }
            let presenter = Presenter(game: game, renderer: renderer, staticItems: items)
            let hud = HUD(game: game)
            hud.inputName = { InputCode.label(ControlSettings().keyboardCode($0)) }
            for s in game.soldiers where s.kit.aboard { game.leaveShip(s, r) }
            r.phase = .live
            for s in game.soldiers where s.squad != me.squad && !s.npc && s.alive { game.kill(s, by: me, weapon: "Test", headshot: false) }
            print("\(game.matchOver ? "PASS" : "FAIL")  the match is over, \(r.squadsLeft) left")
            guard let shown = RoyaleShowcase.shown(game, r, t: RoyaleShowcase.squadStart + 1) else { print("FAIL  nothing on show for \(size)"); continue }
            let frame = RenderFrame()
            presenter.showEnd(of: shown.squad)
            let xs = (0..<size).map { presenter.showcaseScreenX($0) }
            hud.showcase = (shown: shown, xs: xs)
            let middle = xs.reduce(0, +) / Float(size)
            print("\(abs(middle - 0.5) < 0.002 ? "PASS" : "FAIL")  \(size) on show stand about the middle: \(xs)")
            if size == 2 { hud.showLevel(12, note: "A new pack to open") } else if let b = Badge.all.first(where: { $0.id == "br_win" }) { hud.showBadge(b) }
            for k in 0..<70 {
                presenter.buildFrame(frame, dt: 1 / 60)
                renderer.ui.begin(size: UIAudit.ui(1600, 900))
                hud.draw(renderer.ui, dt: 1 / 60, cameraYaw: frame.yaw)
                if k > 40, let cb = renderer.render(frame: frame, width: UIAudit.pixels(1600, 900).w, height: UIAudit.pixels(1600, 900).h) {
                    cb.commit()
                    cb.waitUntilCompleted()
                }
            }
            renderer.savePNG(to: "\(directory)/end_\(size).png")
        }
    }
}
