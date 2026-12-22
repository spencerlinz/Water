import Foundation
import Metal
import simd

/// `--blast-shots <dir> [--only <text>] [--quality 0-4]`: how long a weapon's blast hides what it went off against, on Big
/// Austin with no window. A soldier or a mech stands in the street and a rocket, a grenade or PHASM's two dozen bomblets go
/// off between them and the eye; at each moment after it the view is saved with them there and without them
/// (`<scene>_<seconds>_with.png`, `_none.png`, and `_clear_` for before the blast): what differs between the two is all
/// that can still be seen of them (`Tools/gfx/blast_seen.py` adds it up).
enum BlastShots {
    static func run(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let map = GameMap(id: .austin)
        let items = MapBuilder.buildGeometry(map: map, renderer: renderer)
        renderer.quality = .preset(GraphicsQuality.forced ?? GraphicsQuality.top)
        let game = Game(map: map)
        simRandom.state = 5
        game.setupRoyale(player: CharacterRoster.fallback, players: 30, seed: 5)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: items)
        let frame = RenderFrame()
        guard let r = game.royale, let me = game.player else { return }
        for s in game.soldiers where s.kit.aboard { game.leaveShip(s, r) }
        r.phase = .live
        let away = float3(5000, 0, 5000)
        for s in game.soldiers where !s.npc && s !== me { s.brain = nil; s.pos = away }
        me.brain = nil
        guard let them = game.soldiers.first(where: { !$0.npc && $0.squad != me.squad }) else { return }
        func ground(_ p: float3) -> Float { map.world.groundHeight(at: float3(p.x, 60, p.z)) }
        func put(_ s: Soldier, _ p: float3) {
            s.pos = float3(p.x, ground(p), p.z)
            s.vel = .zero
            s.onGround = true
            s.motion = Motion()
        }
        func draw(_ dt: Float) {
            presenter.buildFrame(frame, dt: dt)
            renderer.ui.begin(size: float2(960, 540))
            if let cb = renderer.render(frame: frame, width: 960, height: 540) {
                cb.commit()
                cb.waitUntilCompleted()
            }
        }
        // Down Congress Avenue.
        let street = float3(3, 0, 40), ahead = normalize(float3(-0.06, 0, -1)), side = float3(-ahead.z, 0, ahead.x)
        func at(_ d: Float, _ h: Float = 0, _ s: Float = 0) -> float3 {
            let p = street + ahead * d + side * s
            return float3(p.x, ground(p) + h, p.z)
        }
        struct Scene {
            var name: String
            var far: Float
            var mech: Bool
            /// What goes off, and when after the first of it.
            var bursts: [(Float, () -> Void)]
        }
        func bomblets(_ d: Float) -> [(Float, () -> Void)] {
            (0..<24).map { k in
                let a = Float(k) * 2.4, r = 6 * (Float(k) / 24).squareRoot()
                return (0.4 * Float((k * 7) % 24) / 24, { game.presentBombletBlast(at: at(d + sin(a) * r, 0.2, cos(a) * r), id: UInt16(k)) })
            }
        }
        let hull = Mech.hipHeight + Mech.waist * 0.5
        let scenes = [
            Scene(name: "rocket_person", far: 14, mech: false, bursts: [(0, { game.presentRocketBlast(at: at(12.5, 0.3)) })]),
            Scene(name: "rocket_mech", far: 32, mech: true, bursts: [(0, { game.presentRocketBlast(at: at(32 - Mech.radius - 0.5, hull)) })]),
            Scene(name: "grenade_person", far: 10, mech: false, bursts: [(0, { game.presentGrenadeBlast(at: at(8.5, 0.1)) })]),
            Scene(name: "bomblets_person", far: 32, mech: false, bursts: bomblets(31)),
            Scene(name: "bomblets_mech", far: 32, mech: true, bursts: bomblets(31)),
        ]
        let only = GfxShots.value("--only")
        for scene in scenes where only == nil || scene.name.contains(only!) {
            game.effects.clear()
            game.mechs.removeAll()
            put(me, street)
            me.health = 100
            var m: Mech?
            if scene.mech {
                let x = Mech(id: 77, owner: them.id, squad: them.squad, at: at(scene.far), yaw: atan2(ahead.x, ahead.z))
                x.dropT = 0
                x.pos.y = game.mechGround(x.pos + float3(0, 3, 0))
                m = x
            }
            func show(_ yes: Bool) {
                if let m {
                    game.mechs.removeAll()
                    if yes { game.mechs.append(m) }
                } else if yes {
                    put(them, at(scene.far))
                    them.alive = true
                    them.health = 100
                } else {
                    them.pos = away
                }
            }
            let look = at(scene.far, scene.mech ? hull : 1.1) - me.eye
            me.yaw = atan2(-look.x, -look.z)
            me.pitch = asin(look.y / length(look))
            func step() {
                game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: me.yaw, pitch: me.pitch))
                game.shake = 0
            }
            func pair(_ when: String) {
                for yes in [false, true] {
                    show(yes)
                    for _ in 0..<2 { draw(0) }
                    renderer.savePNG(to: "\(directory)/\(scene.name)_\(when)_\(yes ? "with" : "none").png")
                }
            }
            show(true)
            for _ in 0..<150 { step(); draw(1 / 60) }
            game.effects.clear()
            pair("clear")
            var left = scene.bursts.sorted { $0.0 < $1.0 }
            let last = left.last!.0
            var t: Float = 0, marks: [Float] = [0.1, 0.2, 0.3, 0.4, 0.5, 0.7, 1, 1.5, 2.5, 4]
            while !marks.isEmpty {
                while let b = left.first, b.0 <= t + 0.001 { b.1(); left.removeFirst() }
                step()
                draw(1 / 60)
                t += 1 / 60
                if t - last >= marks[0] - 0.005 { pair(String(format: "%.1f", marks.removeFirst())) }
            }
            print("\(scene.name) done")
            them.pos = away
        }
    }
}
