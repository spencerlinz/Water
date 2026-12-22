import Foundation
import Metal
import simd

/// `--room-shots <dir>`: rooms on Big Austin as they are fought in, rendered with no window: your gun in your hands, and
/// two others standing in the room, one six metres off and one across it. By day, at sunset, by night and under cloud
/// (`NN_<room>_<weather>.png`). For looking at the light on people and guns indoors (`roomLight`, Interiors.msl), and prints
/// how much each of the two stands out: the difference in brightness between them and what is right behind them, from two
/// pictures, with them there and without. With `gpu` after the directory: no pictures, the GPU time of each room and of a
/// street at each step of the graphics slider instead, with rooms as they are and as they were (`InteriorField.off`).
enum RoomShots {
    static func run(directory: String, timing: Bool = false) {
        guard timing else { return shoot(directory: directory, timing: false) }
        for old in [true, false] {
            InteriorField.off = old
            print(old ? "== rooms as they were" : "== rooms")
            autoreleasepool { shoot(directory: directory, timing: true) }
        }
    }

    private static func shoot(directory: String, timing: Bool) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let map = GameMap(id: .austin)
        let items = MapBuilder.buildGeometry(map: map, renderer: renderer)
        let game = Game(map: map)
        simRandom.state = 8
        game.setupRoyale(player: CharacterRoster.fallback, players: 12, seed: 8)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: items)
        let frame = RenderFrame()
        guard let r = game.royale, let me = game.player, let ws = renderer.worldStream else { return }
        for v in game.soldiers where v.kit.aboard { game.leaveShip(v, r) }
        r.phase = .live
        let others = Array(game.soldiers.filter { $0 !== me }.prefix(2))
        for v in game.soldiers {
            v.brain = nil
            v.vel = .zero
            game.setState(v, .ground)
            v.onGround = true
            v.give(.fal)
            if v !== me { v.pos = float3(5000, 0, 5000) }
            if v !== me, !others.contains(where: { $0 === v }) { v.alive = false }
        }
        let W = 1920, H = 1080
        var gpu: Double = 0
        func render() -> Bool {
            renderer.ui.begin(size: float2(Float(W), Float(H)))
            guard let cb = renderer.render(frame: frame, width: W, height: H) else { return false }
            cb.commit()
            cb.waitUntilCompleted()
            gpu = (cb.gpuEndTime - cb.gpuStartTime) * 1000
            return true
        }
        func luminance() -> [Float] {
            guard let px = renderer.finalPixels() else { return [] }
            return stride(from: 0, to: px.count - 3, by: 4).map { (Float(px[$0]) * 0.114 + Float(px[$0 + 1]) * 0.587 + Float(px[$0 + 2]) * 0.299) }
        }
        let rooms: [(RoomKind, Int, Int)] = [(.office, 1, 1), (.home, 4, 1), (.bar, 1, 0), (.warehouse, 1, 0), (.shop, 2, 0), (.lobby, 1, 0)]
        /// The median GPU time, in milliseconds, from where the camera is at each step.
        func times() -> String {
            var line = ""
            for step in (0...GraphicsQuality.top).reversed() {
                renderer.quality = .preset(step)
                var all: [Double] = []
                for k in 0..<240 {
                    presenter.buildFrame(frame, dt: 1 / 60)
                    guard render() else { return line }
                    if k >= 40 { all.append(gpu) }
                }
                line += String(format: "  step %d: %.2f ms", step, all.sorted()[all.count / 2])
            }
            renderer.quality = .preset(GraphicsQuality.top)
            return line
        }
        if timing {
            let eye = float3(-4, map.world.groundHeight(at: float3(-4, 500, 170)) + 1.65, 170)
            me.pos = eye - float3(0, 1.65, 0)
            (me.yaw, me.pitch) = FrameBench.look(from: eye, at: float3(0, 45, -790))
            for k in 0..<700 {
                presenter.buildFrame(frame, dt: 1 / 60)
                guard render() else { return }
                if k > 60 && ws.isSettled && ws.stats.fallbacks == 0 { break }
            }
            print("00_street                 " + times())
        }
        var shot = 0
        for (kind, n, floor) in rooms {
            guard let (eye, at) = InteriorBuilding.corner(of: kind, n, floor: floor, in: map.city) else { continue }
            let ahead = simd_normalize(float3(at.x - eye.x, 0, at.z - eye.z)), right = float3(-ahead.z, 0, ahead.x)
            let feet = eye.y - 1.65
            for weather in timing ? [Weather.midday, .night] : [Weather.midday, .goldenHour, .night, .overcast] {
                map.setWeather(weather)
                renderer.apply(environment: map.environment, area: map.playArea)
                me.pos = float3(eye.x, feet, eye.z)
                me.vel = .zero
                if shot == 0 {
                    // Long enough to have the gun up.
                    for _ in 0..<120 {
                        r.damage = 0
                        game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: me.yaw, pitch: 0))
                    }
                    me.pos = float3(eye.x, feet, eye.z)
                    me.vel = .zero
                }
                (me.yaw, me.pitch) = FrameBench.look(from: eye, at: float3(at.x, eye.y - 0.25, at.z))
                var seen: [[Float]] = []
                for here in [false, true] {
                    for (k, o) in others.enumerated() {
                        let p = float3(eye.x, feet, eye.z) + ahead * (k == 0 ? 5.5 : 12) + right * (k == 0 ? -1.3 : -0.5)
                        o.pos = here ? p : float3(5000, 0, 5000)
                        o.vel = .zero
                        o.yaw = me.yaw + (k == 0 ? 2.6 : 3.6)
                    }
                    var calm = 0
                    for k in 0..<700 {
                        presenter.buildFrame(frame, dt: 1 / 60)
                        guard render() else { return }
                        if ws.isSettled && ws.stats.fallbacks == 0 { calm += 1 } else { calm = 0 }
                        if calm >= 4 && k > 20 { break }
                    }
                    if !timing { seen.append(luminance()) }
                }
                shot += 1
                let name = "\(String(format: "%02d", shot))_\(kind)_\(weather.key)"
                if timing {
                    print(name.padding(toLength: 26, withPad: " ", startingAt: 0) + times())
                    continue
                }
                renderer.savePNG(to: "\(directory)/\(name).png")
                // Where the picture changed, away from the gun: the people. How bright they and what they hide are.
                var with: Float = 0, without: Float = 0, off: Float = 0, count: Float = 0
                if seen[0].count == W * H, seen[1].count == W * H {
                    for y in (H / 4)..<(H * 3 / 5) {
                        for x in (W / 4)..<(W * 53 / 100) {
                            let i = y * W + x, a = seen[1][i], b = seen[0][i]
                            if abs(a - b) < 3 { continue }
                            with += a; without += b; off += abs(a - b); count += 1
                        }
                    }
                }
                count = Swift.max(count, 1)
                print(String(format: "%@: people %.0f of 255, what is behind them %.0f, apart by %.0f over %.0f px", name.padding(toLength: 26, withPad: " ", startingAt: 0),
                             with / count, without / count, off / count, count))
            }
        }
    }
}
