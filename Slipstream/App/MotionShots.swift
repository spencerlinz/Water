import Foundation
import Metal
import simd

/// `--motion-shots <dir> [--only city|people] [--no-taa] [--quality 0-4]`: consecutive frames, a sixtieth of a second
/// apart, with the camera and people moving, to see that thin things don't crawl and nothing leaves a trail behind it
/// (`PostChain`). `city`: walking up Congress Avenue, turning on the spot, and standing still, with no one in it;
/// `people`: on Saltline, someone running across the view while the player stands, strafes and turns, gun in hand. The
/// last eight frames of each are saved as `<name>_<k>.png`, and how much neighbouring frames of the standing ones differ
/// is printed.
enum MotionShots {
    static func run(directory: String) {
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let a = CommandLine.arguments
        let only = a.firstIndex(of: "--only").flatMap { $0 + 1 < a.count ? a[$0 + 1] : nil }
        if only != "people" { city(directory) }
        if only != "city" { people(directory) }
    }

    private static let keep = 8

    /// Draws a frame and, if it is one of the last, saves it. How far it is from the frame before, the mean over the
    /// picture in levels and the share of it that changed by more than sixteen.
    private static func draw(_ renderer: Renderer, _ frame: RenderFrame, _ name: String, _ k: Int, of n: Int, _ directory: String,
                             before: inout [UInt8]) -> (Double, Double)? {
        let w = 1920, h = 1080
        renderer.ui.begin(size: float2(Float(w), Float(h)))
        guard let cb = renderer.render(frame: frame, width: w, height: h) else { return nil }
        cb.commit()
        cb.waitUntilCompleted()
        guard k >= n - keep else { return nil }
        renderer.savePNG(to: "\(directory)/\(name)_\(k - (n - keep)).png")
        guard let px = renderer.finalPixels() else { return nil }
        defer { before = px }
        guard before.count == px.count else { return nil }
        var sum = 0, big = 0
        var i = 1
        while i < px.count {
            let d = abs(Int(px[i]) - Int(before[i]))
            sum += d
            if d > 16 { big += 1 }
            i += 4
        }
        return (Double(sum) / Double(px.count / 4), Double(big) / Double(px.count / 4) * 100)
    }

    private static func report(_ name: String, _ d: [(Double, Double)]) {
        guard !d.isEmpty else { return }
        let n = Double(d.count)
        print(String(format: "%@  between frames: mean %.2f levels, %.2f%% of pixels by more than 16",
                     name.padding(toLength: 22, withPad: " ", startingAt: 0), d.map(\.0).reduce(0, +) / n, d.map(\.1).reduce(0, +) / n))
    }

    private static func city(_ directory: String) {
        guard let (renderer, map) = FrameBench.setUp() else { return }
        func stand(_ x: Float, _ z: Float) -> float3 { float3(x, map.world.groundHeight(at: float3(x, 500, z)) + 1.65, z) }
        renderer.apply(environment: map.environment, area: map.playArea)
        let barrels = Array(map.barrelItems.values)
        let frame = RenderFrame()
        let paths: [(String, (Float) -> (float3, float3))] = [
            ("still", { _ in (stand(-4, 170), float3(0, 60, -790)) }),
            ("walk", { t in (stand(-4, 170 - t * 5.5), float3(0, 60, -790)) }),
            ("strafe", { t in (stand(-4 + t * 5.5, 170), float3(t * 5.5, 60, -790)) }),
            ("turn", { t in (stand(-4, 170), stand(-4, 170) + float3(sin((t - 0.8) * 1.6) * 100, 12, -cos((t - 0.8) * 1.6) * 100)) }),
            ("trees", { t in (stand(-848 + t * 3, -1867.5), stand(-863, -1872) + float3(0, 3, 0)) }),
        ]
        for (name, at) in paths {
            func place(_ t: Float) {
                let (eye, target) = at(t)
                frame.reset()
                frame.items = barrels
                frame.eye = eye
                (frame.yaw, frame.pitch) = FrameBench.look(from: eye, at: target)
                frame.fovY = 74 * .pi / 180
                frame.exposure = map.environment.exposure
                frame.time = 3 + t
            }
            place(0)
            FrameBench.settle(renderer, frame, width: 1920, height: 1080, maxFrames: 500)
            var before: [UInt8] = [], d: [(Double, Double)] = []
            let n = 56
            for k in 0..<n {
                place(Float(k) / 60)
                if let x = draw(renderer, frame, name, k, of: n, directory, before: &before) { d.append(x) }
            }
            report(name, d)
        }
    }

    private static func people(_ directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        renderer.quality = .preset(GraphicsQuality.forced ?? GraphicsQuality.top)
        let map = GameMap(id: .saltline)
        let game = Game(map: map)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: MapBuilder.buildGeometry(map: map, renderer: renderer))
        let frame = RenderFrame()
        game.setupTeams(player: CharacterRoster.fallback, name: "Tester")
        game.startMatch()
        game.phase = .live
        game.playerAutopilot = false
        guard let p = game.player, let other = game.soldiers.first(where: { !$0.isPlayer }) else { return }
        for s in game.soldiers {
            s.brain = nil
            if s !== p && s !== other { s.pos = float3(0, -60, 0) }
            s.give(WeaponDef.teamRifle(s.team))
            s.drawT = 0
        }
        let dt: Float = 1 / 60
        let c = map.siteA.center
        func ground(_ q: float3) -> float3 { float3(q.x, game.world.groundHeight(at: float3(q.x, map.siteA.min.y + 2, q.z)), q.z) }
        /// The player's own turn and sideways walk, and how fast the other runs across.
        for (name, turn, strafe) in [("run_past", Float(0), Float(0)), ("run_past_strafe", 0, 1), ("run_past_turn", 1.4, 0)] {
            p.pos = ground(c + float3(0, 0, 5))
            other.pos = ground(c + float3(-3.5, 0, 1.9))
            for s in [p, other] {
                s.vel = .zero
                s.motion = Motion()
                s.motion.state = .ground
                s.onGround = true
            }
            var before: [UInt8] = [], d: [(Double, Double)] = []
            let n = 50
            for k in 0..<n {
                let yaw = turn * (Float(k) / 60 - 0.45)
                p.yaw = yaw
                p.pitch = -0.05
                var mine = MoveTest.command(yaw: yaw, pitch: -0.05, forward: 0, sprint: false, crouch: false, jump: false, use: false)
                mine.strafe = strafe
                game.move(p, cmd: mine, dt: dt)
                other.yaw = -.pi / 2
                game.move(other, cmd: MoveTest.command(yaw: -.pi / 2, pitch: 0, forward: 1, sprint: true, crouch: false, jump: false, use: false), dt: dt)
                game.time += dt
                presenter.buildFrame(frame, dt: dt)
                if let x = draw(renderer, frame, name, k, of: n, directory, before: &before) { d.append(x) }
            }
            report(name, d)
        }
    }
}
