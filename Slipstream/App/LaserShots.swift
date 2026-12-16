import Foundation
import Metal
import simd

/// `--laser-shots <dir>`: the laser (`Presenter.addGunLights`) in first person on the guns that take one, standing with
/// the gun up and then sprinting, headless on Saltline. Prints how far each barrel points off the shots' way and how much
/// the beam follows the barrel: up, it should be none (the dot where the shots go); running, all of it.
enum LaserShots {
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
        func save(_ name: String) {
            renderer.ui.begin(size: float2(960, 540))
            if let cb = renderer.render(frame: frame, width: 960, height: 540) {
                cb.commit()
                cb.waitUntilCompleted()
            }
            renderer.savePNG(to: "\(directory)/\(name).png")
        }
        var files: [String] = []
        for kind in [WeaponKind.rifle, .smg, .pumpShotgun, .pistol] where Attachments.takesLaser(WeaponDef.def(kind)) {
            let w = WeaponDef.def(kind)
            me.equip(kind, mag: w.magazine, reserve: w.reserve)
            me.slot = w.isHandgun ? 1 : 0
            me.mods[me.slot].stock = Attachments.laserLevel
            for sprint in [false, true] {
                for _ in 0..<50 {
                    me.alive = true
                    me.pos = at
                    me.yaw = 0
                    me.pitch = -0.12
                    me.onGround = true
                    me.drawT = 0
                    me.reloadT = 0
                    me.motion.sprinting = sprint
                    me.vel = sprint ? viewForward(yaw: 0, pitch: 0) * Move.sprintSpeed : .zero
                    presenter.buildFrame(frame, dt: 1 / 60)
                }
                let name = "\(kind)_\(sprint ? "sprint" : "up")"
                save(name)
                files.append("\(directory)/\(name).png")
                print(String(format: "%@: barrel %.3f rad off the shots, follows it %.2f", name, presenter.laserOff.angle, presenter.laserOff.follow))
            }
        }
        MoveShots.stitch(files, columns: 2, to: "\(directory)/laser_strip.png")
    }
}
