import Foundation
import Metal
import simd

/// `--hex-shots <dir>`: Mech Royale on Big Austin (`HexRoyale.swift`), rendered with the HUD and no window. From the
/// ground facing a hex wall, and a shot lighting it up; the board from the air and on the map; the walls down for the
/// move, with the prompt; cut off as the walls go back up; the bombers coming over the hexes left behind, frame by
/// frame; and those hexes bombed flat and charred, from the air and from across the wall.
enum HexShots {
    static func run(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let map = GameMap(id: .austin)
        let items = MapBuilder.buildGeometry(map: map, renderer: renderer)
        while map.world.shots == nil { usleep(20_000) }
        let game = Game(map: map)
        simRandom.state = 5
        game.royaleHexes = true
        game.setupRoyale(player: CharacterRoster.fallback, players: HexRules.players, seed: 21)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: items)
        let hud = HUD(game: game)
        hud.inputName = { InputCode.label(ControlSettings().keyboardCode($0)) }
        let picture = MapPicture.make(device: device, game: game), ruins = MapPicture.makeRuined(device: device, game: game)
        hud.mapPicture = { picture }
        hud.ruinedMapPicture = { ruins }
        let frame = RenderFrame()
        guard let r = game.royale, let hx = r.hexes, let me = game.player else { return }
        let b = hx.board
        for s in game.soldiers where s !== me { s.brain = nil; s.alive = false }
        me.brain = nil
        let dt: Float = 1 / 60
        var shot = 0
        func draw() {
            presenter.buildFrame(frame, dt: dt)
            renderer.ui.begin(size: UIAudit.ui(1600, 900))
            hud.draw(renderer.ui, dt: dt, cameraYaw: frame.yaw)
            if let cb = renderer.render(frame: frame, width: UIAudit.pixels(1600, 900).w, height: UIAudit.pixels(1600, 900).h) {
                cb.commit()
                cb.waitUntilCompleted()
            }
        }
        var cmd = UserCmd()
        func settle(_ seconds: Float, drawing: Bool = true) {
            var t: Float = 0
            while t < seconds - 1e-4 {
                game.update(dt: dt, playerCmd: cmd)
                if drawing { draw() }
                t += dt
            }
        }
        func snap(_ name: String) {
            draw()
            shot += 1
            let path = "\(directory)/\(String(format: "%02d", shot))_\(name).png"
            renderer.savePNG(to: path)
            print("saved \(path)")
        }
        func ground(_ q: float2) -> float3 { float3(q.x, map.world.groundHeight(at: float3(q.x, 400, q.y)), q.y) }
        /// Open ground in hex `h` about `inward` metres in from its side toward `other`, along it as near the middle as
        /// can be had: not under a roof, not in water.
        func spot(_ h: Int, toward other: Int, inward: Float) -> float3 {
            let n = HexBoard.normal(b.side(between: h, other)!), along = float2(-n.y, n.x)
            for k in [0, 1, -1, 2, -2, 3, -3, 4, -4, 5, -5, 6, -6] {
                let q = b.centers[h] + n * (b.inradius - inward) + along * Float(k) * 20
                let p = ground(q)
                guard map.world.waterLevel(q.x, q.y) == nil, p.y - (map.world.terrain?.height(q.x, q.y) ?? 0) < 0.5,
                      map.world.raycast(origin: p + float3(0, 1, 0), dir: float3(0, 1, 0), maxT: 100) == nil else { continue }
                return p
            }
            return ground(b.centers[h] + n * (b.inradius - inward))
        }
        func put(_ p: float3, facing q: float3) {
            me.pos = p
            me.vel = .zero
            me.onGround = true
            me.motion = Motion()
            me.kit.hex = -1
            let to = q - (p + float3(0, 1.6, 0))
            cmd = UserCmd(yaw: atan2(-to.x, -to.z), pitch: asin(simd_clamp(to.y / length(to), -1, 1)))
        }

        // On the ground, facing the wall toward the hex this one moves on to.
        let home = hx.members(0)[0], onward = hx.next[home]
        let n = HexBoard.normal(b.side(between: home, onward)!), n3 = float3(n.x, 0, n.y)
        let start = spot(home, toward: onward, inward: 28)
        let wallPoint = float3(start.x, start.y, start.z) + n3 * (b.inradius - dot(float2(start.x, start.z) - b.centers[home], n))
        put(start, facing: wallPoint + float3(0, 6, 0))
        settle(1.5)
        snap("wall_facing")
        // A shot at it.
        let eye = me.pos + float3(0, 1.6, 0)
        game.spawnBullet(me, WeaponDef.def(.rifle), origin: eye, dir: normalize(wallPoint + float3(0, 2, 0) - eye), muzzle: eye, visual: false)
        settle(0.15)
        snap("wall_ping")

        // The board from the air, and on the map.
        presenter.directedCamera = DirectedCamera(eye: float3(b.centers[home].x, 700, b.centers[home].y) - n3 * 600, target: float3(b.centers[0].x, 0, b.centers[0].y), fov: 60)
        settle(0.3)
        snap("board_from_the_air")
        presenter.directedCamera = nil
        hud.showScoreboard = true
        snap("map")
        hud.showScoreboard = false

        // The move: the last ring done, the walls along each way through drop.
        hx.ring = 2
        hx.closing = true
        hx.t = hx.closeTime(2) - 0.05
        put(start, facing: wallPoint + float3(0, 6, 0))
        settle(1.0)
        snap("move_walls_down")
        hud.showScoreboard = true
        snap("move_map")
        hud.showScoreboard = false

        // The walls back up, still in the old hex: cut off.
        hx.t = hx.window - 0.05
        settle(0.5)
        snap("cut_off")

        // Into the next hex, and the bombers come over the one left: from 150 m in, looking back across the wall.
        let watch = spot(onward, toward: home, inward: 45)
        let across = float3(b.centers[home].x, watch.y + 40, b.centers[home].y)
        put(watch, facing: across)
        settle(0.2)
        presenter.directedCamera = DirectedCamera(eye: watch + float3(0, 25, 0), target: across, fov: 70)
        var t: Float = 0
        for mark: Float in [5, 6.5, 7.5, 8.5, 10, 12, 16, 22] {
            settle(mark - t)
            t = mark
            snap(String(format: "bombers_%04.1fs", mark))
            if mark == 8.5 || mark == 12 {
                // The map as they go: each hex flashes and comes through bombed flat.
                hud.showScoreboard = true
                snap(String(format: "bombers_map_%04.1fs", mark))
                hud.showScoreboard = false
            }
        }
        // The rest of the bombing, unseen, then the hexes bombed flat.
        while !hx.bombs.isEmpty { settle(1, drawing: false) }
        settle(2)
        snap("charred_across_the_wall")
        presenter.directedCamera = DirectedCamera(eye: watch + float3(0, 320, 0) - n3 * 250, target: across - float3(0, 40, 0), fov: 60)
        settle(0.3)
        snap("charred_from_the_air")
        // Standing in it, the coals at their feet.
        var foot = across - n3 * 30
        foot.y = map.world.groundHeight(at: float3(foot.x, 400, foot.z))
        presenter.directedCamera = DirectedCamera(eye: foot + float3(0, 1.7, 0), target: foot + n3 * 7, fov: 70)
        settle(0.5)
        snap("charred_at_their_feet")
        presenter.directedCamera = nil
        hud.showScoreboard = true
        snap("map_after")
    }
}
