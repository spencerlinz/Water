import Foundation
import Metal
import simd

/// `--reload-shots <dir>`: every gun's magazine change (`PresenterReload.swift`), headless on Saltline. For each gun, a
/// strip of first-person frames through its reload (the off hand to the magazine, out, down, a full one up, in, home),
/// and the gun by itself from the side with its magazine pulled out below it, for checking what of the model is taken
/// for the magazine.
enum ReloadShots {
    static let kinds: [WeaponKind] = [.rifle, .carbine, .smg, .machineGun, .pistol, .heavyPistol, .marksman, .fal, .fifty]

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
        func settle(_ frames: Int) { for _ in 0..<frames { presenter.buildFrame(frame, dt: 1 / 60) } }
        func save(_ name: String, width: Int, height: Int) -> String {
            renderer.ui.begin(size: float2(Float(width), Float(height)))
            if let cb = renderer.render(frame: frame, width: width, height: height) {
                cb.commit()
                cb.waitUntilCompleted()
            }
            let path = "\(directory)/\(name).png"
            renderer.savePNG(to: path)
            return path
        }
        let moments: [Float] = [0.1, 0.18, 0.26, 0.34, 0.58, 0.68, 0.76, 0.84, 0.95]
        for kind in kinds {
            let w = WeaponDef.def(kind)
            me.alive = true
            me.pos = at
            me.vel = .zero
            me.yaw = 0
            me.pitch = -0.08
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
            settle(40)
            var files: [String] = []
            // The .50 loads five, a round at a time (`FiftyReload`): the bolt opened (the hand to its knob, turned up,
            // drawn back), the first round (the hand down for it, up with it, pressing it in), the bolt closed (run
            // home, turned down, the hand back). Its own times, from the end of the reload.
            let fifty = FiftyCal.timing(me)
            let fiftyTimes: [Float] = [0.2, 0.45, 0.75].map { fifty.close + 5 * fifty.round + fifty.open * (1 - $0) }
                + [0.15, 0.5, 0.8].map { fifty.close + 5 * fifty.round - $0 * fifty.round }
                + [0.3, 0.65, 0.9].map { fifty.close * (1 - $0) }
            if kind == .fifty { me.mag[0] = 0 }
            for (i, t) in moments.enumerated() {
                me.reloadT = kind == .fifty ? fiftyTimes[i] : me.reloadTime * (1 - t)
                settle(3)
                files.append(save(String(format: "%@_fp_%02d", "\(kind)", i), width: 960, height: 540))
            }
            me.reloadT = 0
            MoveShots.stitch(files, columns: 3, to: "\(directory)/\(kind)_fp_strip.png")

            // The gun by itself, side on, its magazine drawn 12 cm under where it sits.
            let model = presenter.weaponModel(kind, skin: 0)
            if let parts = kind == .fifty ? presenter.fiftyParts(model).map({ (body: $0.body, magazine: $0.bolt) }) : kind == .marksman ? presenter.boltParts(model, w) : presenter.magazineParts(model, w) {
                let place = float4x4(translation: at + float3(0, 1.4, -2)) * float4x4(rotationY: .pi / 2) * w.align
                frame.items.removeAll()
                frame.vmItems.removeAll()
                frame.vmSkins.removeAll()
                frame.skins.removeAll()
                let baked = float4(0.05, 0.05, 0.05, 1)
                frame.items.append(DrawItem(model: parts.body, matrix: place, baked: baked))
                frame.items.append(DrawItem(model: parts.magazine, matrix: float4x4(translation: float3(0, -0.12, 0)) * place, baked: baked))
                let target = at + float3(0, 1.38, -2)
                frame.eye = target + float3(1.1, 0.05, 0)
                frame.yaw = .pi / 2
                frame.pitch = -0.04
                frame.fovY = 0.55
                _ = save("\(kind)_parts", width: 960, height: 540)
            } else {
                print("\(kind): no magazine found")
            }
            print("saved \(kind)")
        }
    }
}
