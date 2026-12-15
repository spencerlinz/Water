import Foundation
import Metal
import simd

/// `--killstreak-end <dir>`: pictures of the end of a Mech Killstreak match, without a window: the squads on show in the
/// mechs they were last in (`Presenter.showMechs`), in threes, twos and alone.
enum KillstreakEndShots {
    static func run(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let map = GameMap(id: .austinKillstreak)
        let items = MapBuilder.buildGeometry(map: map, renderer: renderer)
        for size in [3, 2, 1] {
            let game = Game(map: map)
            game.settings.killstreakMech = Killstreak.index(of: .cleric)
            game.setupRoyale(player: CharacterRoster.fallback, size: size, players: size * 3, seed: 31, skill: 0.7)
            guard let r = game.royale, let k = r.killstreak, let me = game.player else { return }
            let presenter = Presenter(game: game, renderer: renderer, staticItems: items)
            let hud = HUD(game: game)
            hud.inputName = { InputCode.label(ControlSettings().keyboardCode($0)) }
            for _ in 0..<30 { game.update(dt: 1 / 60, playerCmd: nil) }
            // One of the player's squad wrecked: the mech they were in is still the one that stands there.
            if size > 1, let mate = game.soldiers.first(where: { $0.squad == me.squad && $0 !== me }), let m = game.mech(piloting: mate) {
                if let foe = game.soldiers.first(where: { $0.squad != me.squad }) { game.wreckMech(m, by: foe, now: true) }
                print("\(mate.name), in a \(m.kind.spec.name), wrecked; on show: \(k.last[mate.id]?.kind.spec.name ?? "-")")
            }
            // The player's squad all bought up to the top, on the tide.
            for s in game.soldiers where s.squad == me.squad {
                guard var l = k.last[s.id] else { continue }
                if s === me { l.loadout = .every(l.kind, at: Mech.topMark) }
                k.last[s.id] = l
            }
            let other = (me.squad + 1) % r.squadCount
            for _ in 0..<(Killstreak.goal + 1) { game.creditKillstreak(other) }
            print("won by \(k.winner ?? -1), ended \(game.matchOver)")
            let frame = RenderFrame()
            for t in [RoyaleShowcase.squadStart + 1, RoyaleShowcase.championsStart + 1] {
                guard let shown = RoyaleShowcase.shown(game, r, t: t) else { print("nothing at \(t)"); continue }
                presenter.showEnd(of: shown.squad)
                hud.showcase = (shown: shown, xs: (0..<3).map { presenter.showcaseScreenX($0) })
                for _ in 0..<90 { presenter.buildFrame(frame, dt: 1 / 60) }
                // (A few frames for the city round the stage to stream in.)
                for _ in 0..<12 {
                    renderer.ui.begin(size: UIAudit.ui(1600, 900))
                    hud.draw(renderer.ui, dt: 1 / 60, cameraYaw: frame.yaw)
                    if let cb = renderer.render(frame: frame, width: UIAudit.pixels(1600, 900).w, height: UIAudit.pixels(1600, 900).h) {
                        cb.commit()
                        cb.waitUntilCompleted()
                    }
                    presenter.buildFrame(frame, dt: 1 / 60)
                }
                let path = "\(directory)/\(size)_\(shown.champions ? "champions" : "squad").png"
                renderer.savePNG(to: path)
                print("saved \(path)  at \(frame.eye)")
            }
        }
    }
}
