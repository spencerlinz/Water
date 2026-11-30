import Foundation
import Metal
import simd

/// `--day-shots <dir>`: the latest changes, rendered with the HUD, on Saltline. The knife taken in hand while carrying
/// guns (the key list); the FAL with the 2x red dot on its dust cover, from the hip, aimed and from outside; an AK spray
/// aimed and left alone, at its start and a second and a half in (and how far the view climbed); and barrels before and
/// after a red one goes up and a plain one is shot along.
enum DayShots {
    static func run(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let map = GameMap(id: .saltline)
        let items = MapBuilder.buildGeometry(map: map, renderer: renderer)
        let game = Game(map: map)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: items)
        let hud = HUD(game: game)
        hud.inputName = { InputCode.label(ControlSettings().keyboardCode($0)) }
        let frame = RenderFrame()
        hud.comms.camera = frame
        game.setupTeams(player: CharacterRoster.fallback, name: "You")
        game.startMatch()
        game.phase = .live
        game.timeLeft = Game.roundTime
        let me = game.player!
        let model = game.soldiers.first { $0 !== me && $0.team == me.team }!
        for s in game.soldiers where s !== me {
            s.brain = nil
            s.pos = float3(0, -60, 0)
        }
        let dt: Float = 1 / 60
        func ground(_ p: float3) -> float3 { float3(p.x, game.world.groundHeight(at: p + float3(0, 2, 0)), p.z) }
        func render(_ name: String, hudOn: Bool = true, width: Int = 1600, height: Int = 900) {
            renderer.ui.begin(size: float2(1600, 900))
            if hudOn { hud.draw(renderer.ui, dt: dt, cameraYaw: frame.yaw) }
            if let cb = renderer.render(frame: frame, width: width, height: height) {
                cb.commit()
                cb.waitUntilCompleted()
            }
            renderer.savePNG(to: "\(directory)/\(name).png")
            print("saved \(name)")
        }
        func step(_ cmd: UserCmd, frames: Int = 1) {
            for _ in 0..<frames {
                var c = cmd
                c.yaw = me.yaw
                c.pitch = me.pitch
                game.update(dt: dt, playerCmd: c)
                presenter.buildFrame(frame, dt: dt)
            }
        }
        let spot = ground(float3(0, 0, 22))
        me.pos = spot
        me.yaw = 0
        me.pitch = -0.04

        // The knife in hand, guns and all carried.
        me.give(WeaponDef.teamRifle(me.team))
        me.give(.pistol, draw: false)
        me.drawT = 0
        var knife = UserCmd()
        knife.selectSlot = 4
        step(knife)
        step(UserCmd(), frames: 30)
        render("knife_in_hand_with_guns")
        var gun = UserCmd()
        gun.selectSlot = 0
        step(gun)
        step(UserCmd(), frames: 40)
        render("gun_back_in_hand")

        // The FAL with the 2x red dot on its dust cover.
        me.give(.fal)
        var mods = GunMods()
        mods.sight = .redDot2x
        me.mods[0] = mods
        me.drawT = 0
        step(UserCmd(), frames: 40)
        render("fal_reddot2x_hip")
        me.scoped = true
        step(UserCmd(), frames: 40)
        render("fal_reddot2x_aimed")
        me.scoped = false
        step(UserCmd(), frames: 30)
        // From outside: someone holding it, side on and from the front quarter.
        model.alive = true
        model.give(.fal)
        model.mods[0] = mods
        model.drawT = 0
        model.pos = ground(spot + float3(0, 0, -4))
        model.yaw = .pi / 2
        model.pitch = 0
        model.vel = .zero
        game.playerAutopilot = true
        for _ in 0..<60 { presenter.buildFrame(frame, dt: dt) }
        for (name, side) in [("fal_reddot2x_side", Float.pi / 2), ("fal_reddot2x_quarter", Float.pi - 0.6)] {
            presenter.buildFrame(frame, dt: dt)
            frame.vmItems.removeAll()
            frame.vmSkins.removeAll()
            let target = model.pos + float3(0, 1.35, 0)
            let eye = target + float3(sin(side) * 1.4, 0.15, cos(side) * 1.4)
            let d = normalize(target - eye)
            frame.eye = eye
            frame.yaw = atan2(-d.x, -d.z)
            frame.pitch = asin(d.y)
            frame.fovY = 0.6
            render(name, hudOn: false, width: 1200, height: 900)
        }
        game.playerAutopilot = false
        model.pos = float3(0, -60, 0)

        // An AK spray, aimed, left alone: the view climbs.
        me.give(.rifle)
        me.mods[0] = GunMods()
        me.drawT = 0
        me.pitch = -0.02
        me.scoped = true
        step(UserCmd(), frames: 30)
        render("recoil_aimed_start")
        let before = me.pitch
        var fire = UserCmd()
        fire.fire = true
        fire.firePressed = true
        var shots = 0
        let fired0 = game.statsShots
        for k in 0..<Int(1.5 / dt) {
            fire.firePressed = k == 0
            step(fire)
            shots = game.statsShots - fired0
            if me.mag[0] == 0 { break }
        }
        print(String(format: "an AK spray aimed, left alone: %d shots, the view climbed %.1f degrees and turned %.1f", shots,
                     (me.pitch - before) * 180 / .pi, 0.0))
        render("recoil_aimed_after_1_5s")
        me.scoped = false
        step(UserCmd(), frames: 20)

        // Barrels: a red one in plain view from a few metres, and the plain barrel nearest it, before and after.
        var found: (red: Int, stand: float3)?
        for red in game.barrels.indices where found == nil && game.barrels[red].explosive {
            let r = game.barrels[red].center
            for k in 0..<24 {
                let a = Float(k) / 24 * 2 * .pi
                let q = ground(r + float3(cos(a), 0, sin(a)) * 6.5)
                guard abs(q.y - game.barrels[red].box.min.y) < 0.4,
                      !game.world.overlaps(AABB(min: q + float3(-0.3, 0.2, -0.3), max: q + float3(0.3, 1.8, 0.3))) else { continue }
                let eye = q + float3(0, Body.standEye, 0)
                // The barrel's near side in sight, and its middle.
                let near = r + normalize(float3(eye.x - r.x, 0, eye.z - r.z)) * 0.35
                guard game.world.lineOfSight(eye, near + float3(0, 0.1, 0)) else { continue }
                found = (red, q)
                break
            }
        }
        guard let (red, stand) = found else {
            print("no red barrel in plain view")
            return
        }
        let r = game.barrels[red].center
        let plain = game.barrels.indices.filter { !game.barrels[$0].explosive }.min { length(game.barrels[$0].center - r) < length(game.barrels[$1].center - r) }
        me.pos = stand
        let to = r - (stand + float3(0, Body.standEye, 0))
        me.yaw = atan2(-to.x, -to.z)
        me.pitch = asin(to.y / length(to))
        me.scoped = false
        step(UserCmd(), frames: 30)
        render("barrels_before")
        // (Close enough to be caught in it: kept standing for the pictures.)
        me.god = true
        game.blowBarrel(red, by: me)
        step(UserCmd(), frames: 8)
        render("barrels_blast")
        step(UserCmd(), frames: 150)
        render("barrels_after_red")
        if let plain {
            // The plain one: put in view, beside where the red one stood, and shot along.
            let p = game.barrels[plain].center
            let to2 = p - (stand + float3(0, Body.standEye, 0))
            me.yaw = atan2(-to2.x, -to2.z)
            me.pitch = asin(to2.y / length(to2))
            step(UserCmd(), frames: 10)
            render("plain_barrel_before")
            let along = normalize(float3(to2.x, 0, to2.z))
            game.shootBarrel(at: p - along * 0.25 + game.barrels[plain].offset, dir: along, by: me)
            game.shootBarrel(at: p - along * 0.25 + game.barrels[plain].offset, dir: along, by: me)
            step(UserCmd(), frames: 150)
            render("plain_barrel_after")
            print(String(format: "the plain barrel %.1f m off moved %.2f m", length(to2), length(game.barrels[plain].offset)))
        }
        print("the red one is \(game.barrels[red].blown ? "gone" : "still there")")
    }
}
