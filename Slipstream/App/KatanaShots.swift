import Foundation
import Metal
import simd

/// `--katana-shots <dir>`: someone in the anti-mech suit with the katana on Saltline, seen from outside: drawing it, at
/// the ready, on guard against bullets, and through each cut (the ground's down, across and spin; the air's sweep and
/// cleave) at the moments that matter, from the side and from in front. For checking the hands on the handle and the
/// body through each cut.
enum KatanaShots {
    static func run(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let map = GameMap(id: .saltline)
        let items = MapBuilder.buildGeometry(map: map, renderer: renderer)
        let game = Game(map: map)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: items)
        let frame = RenderFrame()
        game.setupTeams(player: CharacterRoster.fallback, name: "You")
        game.startMatch()
        game.phase = .live
        let me = game.player!
        let model = game.soldiers.first { $0 !== me }!
        for s in game.soldiers where s !== model {
            s.brain = nil
            s.pos = float3(0, -60, 0)
        }
        model.brain = nil
        let dt: Float = 1 / 60
        func ground(_ p: float3) -> float3 { float3(p.x, game.world.groundHeight(at: p + float3(0, 2, 0)), p.z) }
        model.alive = true
        model.kit.suit = true
        model.pos = ground(float3(0, 0, 22))
        model.yaw = 0
        model.pitch = 0
        model.vel = .zero
        model.onGround = true
        game.playerAutopilot = true
        for _ in 0..<40 { presenter.buildFrame(frame, dt: dt) }

        func render(_ name: String, side: Float) {
            presenter.buildFrame(frame, dt: dt)
            frame.vmItems.removeAll()
            frame.vmSkins.removeAll()
            let target = model.pos + float3(0, 1.15, 0)
            let eye = target + float3(sin(side) * 3.4, 0.35, cos(side) * 3.4)
            let d = normalize(target - eye)
            frame.eye = eye
            frame.yaw = atan2(-d.x, -d.z)
            frame.pitch = asin(d.y)
            frame.fovY = 0.75
            renderer.ui.begin(size: float2(1000, 900))
            if let cb = renderer.render(frame: frame, width: 1000, height: 900) {
                cb.commit()
                cb.waitUntilCompleted()
            }
            renderer.savePNG(to: "\(directory)/\(name).png")
            print("saved \(name)")
        }
        // Facing -Z: from the right side, and from in front a little to its right (in front is -Z).
        let views: [(String, Float)] = [("side", .pi / 2), ("front", .pi - 0.5)]
        func pose(_ k: KatanaState, _ name: String) {
            model.katana = k
            for _ in 0..<3 { presenter.buildFrame(frame, dt: dt) }
            for (v, a) in views { render("\(name)_\(v)", side: a) }
        }
        var k = KatanaState()
        k.drawn = true
        k.drawT = Katana.drawTime * 0.5
        pose(k, "00_drawing")
        k.drawT = 0
        pose(k, "01_guard")
        // On guard against bullets (right click held), at two moments of its weave.
        k.guarding = true
        for (i, t) in [Float(0), 0.21].enumerated() {
            game.time = 40 + t
            model.anim.katanaGuard = 1
            pose(k, "01b_on_guard_\(i)")
        }
        k.guarding = false
        model.anim.katanaGuard = 0
        let moments: [Katana.Strike: [Float]] = [.down: [0.28, 0.46, 0.62], .diagonal: [0.26, 0.46, 0.64], .spin: [0.3, 0.5, 0.7],
                                                .airSweep: [0.24, 0.48, 0.66], .airCleave: [0.3, 0.5, 0.7]]
        var n = 2
        for strike in Katana.Strike.allCases {
            for u in moments[strike] ?? [] {
                k.strike = strike
                k.t = u * strike.duration
                pose(k, String(format: "%02d_%@_%02d", n, "\(strike)", Int(u * 100)))
                n += 1
            }
        }
    }
}
