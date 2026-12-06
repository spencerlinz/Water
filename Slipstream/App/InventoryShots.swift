import Foundation
import Metal
import simd

/// `--inventory-shots <dir>`: the inventory without a window, in a battle royale on Timberfall's test layout: the slots
/// along the bottom with the keyboard's keys and with a controller's buttons, the explosive wheel held open, the swap
/// prompt with the pack full, the prompt over a death box, and the inventory screen with the mouse (a space chosen) and
/// with a controller (a death box open beside the pack).
enum InventoryShots {
    /// The controller's buttons as the controller session lays them out (`ControlSettings.defaultPad` there): the d-pad's
    /// down, left and right the heal used, the next heal and the explosive, View the inventory, Y the swap between guns.
    static let padLabels: [GameAction: PadButton] = [.inventory: .view, .healUse: .dpadDown, .healCycle: .dpadLeft, .explosive: .dpadRight,
                                                     .swap: .y, .use: .rightBumper, .reload: .x, .melee: .leftBumper, .grenade: .rightStick]

    static func run(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let map = GameMap(id: .timberfall)
        if map.royale == nil { map.royale = RoyaleSim.makeTestLayout(map) }
        let items = MapBuilder.buildGeometry(map: map, renderer: renderer)
        let game = Game(map: map)
        simRandom.state = 3
        game.setupRoyale(player: CharacterRoster.fallback, squads: 4, size: 3, seed: 3)
        guard let r = game.royale, let me = game.player else { return }
        let presenter = Presenter(game: game, renderer: renderer, staticItems: items)
        let hud = HUD(game: game)
        var pad = false
        hud.inputName = { a in
            if pad { return InventoryShots.padLabels[a].map { InputCode.label(InputCode.pad($0)) } ?? "-" }
            return InputCode.label(ControlSettings().keyboardCode(a))
        }
        hud.usingController = { pad }
        let wheel = ExplosiveInput()
        hud.explosiveInput = wheel
        let screen = InventoryScreen(game: game, hud: hud)
        for s in game.soldiers where s.kit.aboard { game.leaveShip(s, r) }
        r.phase = .live
        r.stages = []
        r.radius = 1e6
        let spot = map.royale!.loot.first!.position
        for s in game.soldiers {
            s.brain = nil
            s.pos = float3(5000, 0, 5000)
        }
        me.pos = float3(spot.x, game.world.groundHeight(at: spot + float3(0, 2, 0)), spot.z)
        me.yaw = -0.55
        me.pitch = -0.2
        for i in r.loot.indices where length(r.loot[i].pos - me.pos) < 12 { r.loot[i].taken = true }
        me.equip(.carbine, mag: 24, reserve: 0)
        me.equip(.pistol, mag: 9, reserve: 0)
        me.equip(.grenadeLauncher, mag: 0, reserve: 0)
        me.mods[0].sight = .redDot2x
        me.mods[0].magazine = 2
        me.slot = 0
        me.money = 2350
        me.kit.plate = 2
        me.kit.shield = 38
        me.health = 74
        me.kit.bag.clear()
        me.kit.bag.add(.heavyAmmo, 90)
        me.kit.bag.add(.lightAmmo, 60)
        me.kit.bag.add(.marksmanAmmo, 9)
        me.kit.bag.add(.patch, 4)
        me.kit.bag.add(.cell, 6)
        me.kit.bag.add(.battery, 1)
        me.kit.bag.add(.frag, 3)
        me.kit.bag.add(.flash, 1)
        me.kit.bag.add(.station, 1)
        me.healPick = .cell
        me.explosivePick = .frag
        let frame = RenderFrame()
        let dt: Float = 1 / 60
        var showScreen = false

        func snap(_ name: String, frames: Int = 3, before: ((Int) -> Void)? = nil) {
            for k in 0..<frames {
                before?(k)
                screen.update(dt: dt)
                presenter.buildFrame(frame, dt: dt)
                renderer.ui.begin(size: float2(1600, 900))
                hud.draw(renderer.ui, dt: dt, cameraYaw: frame.yaw)
                if showScreen {
                    screen.usingController = pad
                    screen.draw(renderer.ui)
                }
                if let cb = renderer.render(frame: frame, width: 1600, height: 900) {
                    cb.commit()
                    cb.waitUntilCompleted()
                }
            }
            let path = "\(directory)/inventory_\(name).png"
            renderer.savePNG(to: path)
            print("saved \(path)")
        }
        func settle(_ seconds: Float) {
            var t: Float = 0
            while t < seconds {
                game.update(dt: dt, playerCmd: UserCmd(yaw: me.yaw, pitch: me.pitch))
                // The bodies fall as they're drawn.
                presenter.buildFrame(frame, dt: dt)
                t += dt
            }
        }
        settle(0.5)

        // The slots along the bottom, keyboard then controller.
        snap("hud_keyboard")
        pad = true
        snap("hud_controller")
        // The explosive wheel, held open and pointed at the grenade launcher.
        wheel.showWheel(pointing: .grenadeLauncher)
        snap("wheel_controller")
        pad = false
        wheel.showWheel(pointing: .flash)
        snap("wheel_keyboard")
        wheel.reset()

        // The pack full, a stack of shield batteries in front: the swap prompt.
        let saved = me.kit.bag
        while me.kit.bag.free > 0 { me.kit.bag.add(.heavyAmmo, 60) }
        let fwd = float3(-sin(me.yaw), 0, -cos(me.yaw))
        var at = me.pos + fwd * 1.1
        at.y = game.lootRest(at) + 0.02
        r.addLoot(LootItem(type: .medpack, count: 2, pos: at))
        let medpacks = r.loot.count - 1
        snap("swap_prompt")
        r.loot[medpacks].taken = true
        me.kit.bag = saved

        // A death box in front, where someone fell: the prompt over it.
        let fallen = game.soldiers.first { $0.squad != me.squad }!
        fallen.pos = at
        fallen.equip(.marksman, mag: 7, reserve: 0)
        fallen.kit.bag.clear()
        fallen.kit.bag.add(.marksmanAmmo, 24)
        fallen.kit.bag.add(.medpack, 2)
        fallen.kit.bag.add(.frag, 2)
        fallen.kit.plate = 3
        fallen.money = 420
        game.kill(fallen, by: me, weapon: "carbine", headshot: false)
        let box = r.loot.lastIndex { $0.type == .box && !$0.taken }
        settle(2.5)
        me.pitch = -0.55
        snap("box_prompt")

        // The screen: with the mouse, a space chosen and the pointer on DROP ALL.
        showScreen = true
        pad = false
        screen.open()
        screen.show(selected: 2)
        snap("screen_mouse", frames: 4) { k in
            if k == 2, let rc = screen.rects["button 0"] { screen.mouse = float2(rc.x + rc.z * 0.5, rc.y + rc.w * 0.5) }
        }
        // With a controller and the death box open beside the pack, the focus on what's in it.
        pad = true
        screen.open(box: box)
        screen.show(focus: 10 + 12 + 1)
        snap("screen_controller_box", frames: 4)
        // With the mouse, the box open and the pointer on its plate.
        pad = false
        screen.mouse = float2(-1, -1)
        snap("screen_mouse_box", frames: 4) { k in
            if k == 2, let b = box, let i = game.boxContents(b).first(where: { r.loot[$0].type == .plate3 }), let rc = screen.rects["box \(i)"] {
                screen.mouse = float2(rc.x + rc.z * 0.5, rc.y + rc.w * 0.5)
            }
        }
    }
}
