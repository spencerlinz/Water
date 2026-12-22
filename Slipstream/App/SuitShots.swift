import Foundation
import Metal
import simd

/// `--suit-shots <dir>`: the anti-mech suit on Big Austin, rendered with the HUD and no window, from its own
/// over-the-shoulder view: standing, mid double jump with the thrusters lit, on the grapple toward a building and toward
/// a mech and riding the mech's hull, firing both guns; then as someone else sees it, close up on its hands, and a strip
/// of frames through a run and a jump seen from the side, for the pose.
enum SuitShots {
    static func run(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let map = GameMap(id: .austin)
        let items = MapBuilder.buildGeometry(map: map, renderer: renderer)
        let game = Game(map: map)
        simRandom.state = 5
        game.setupRoyale(player: CharacterRoster.fallback, players: 30, seed: 5)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: items)
        let hud = HUD(game: game)
        hud.inputName = { InputCode.label(ControlSettings().keyboardCode($0)) }
        let frame = RenderFrame()
        guard let r = game.royale, let me = game.player else { return }
        for s in game.soldiers where s.kit.aboard { game.leaveShip(s, r) }
        r.phase = .live
        for s in game.soldiers where s !== me { s.brain = nil; s.pos = float3(5000, 0, 5000); if s.npc { s.alive = false } }
        me.brain = nil
        let dt: Float = 1 / 60
        var shot = 0
        var watcher: Soldier?
        var showHUD = true
        func draw() {
            presenter.buildFrame(frame, dt: dt, cameraSoldierOverride: watcher)
            renderer.ui.begin(size: UIAudit.ui(1600, 900))
            if showHUD { hud.draw(renderer.ui, dt: dt, cameraYaw: frame.yaw) }
            if let cb = renderer.render(frame: frame, width: UIAudit.pixels(1600, 900).w, height: UIAudit.pixels(1600, 900).h) {
                cb.commit()
                cb.waitUntilCompleted()
            }
        }
        var cmd = UserCmd()
        func settle(_ seconds: Float, _ c: UserCmd? = nil, every: ((Float) -> Void)? = nil) {
            var t: Float = 0
            while t < seconds - 1e-4 {
                game.update(dt: dt, playerCmd: c ?? cmd)
                // A press counts once.
                cmd.grapple = false
                cmd.scopeToggle = false
                every?(t)
                draw()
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
        func put(_ s: Soldier, _ p: float3) {
            s.pos = float3(p.x, map.world.groundHeight(at: p + float3(0, 2, 0), radius: 0.2), p.z)
            s.vel = .zero
            s.onGround = true
            s.motion = Motion()
            s.alive = true
        }
        /// The view that puts the middle of the picture on a point.
        func aim(_ s: Soldier, at q: float3) -> (yaw: Float, pitch: Float) {
            var yaw = s.yaw, pitch = s.pitch
            for _ in 0..<5 {
                s.yaw = yaw
                s.pitch = pitch
                let to = q - game.suitPivot(s)
                yaw = atan2(-to.x, -to.z)
                pitch = asin(to.y / length(to))
            }
            return (yaw, pitch)
        }

        // Somewhere open near a station, with a tall building in reach of the grapple and room down the street.
        func room(_ p: float3, _ yaw: Float) -> Float {
            map.world.raycast(origin: p + float3(0, 1.5, 0), dir: viewForward(yaw: yaw, pitch: 0), maxT: 60)?.t ?? 60
        }
        var best: (station: BuyStation, spot: float3, wall: float3, street: Float, score: Float)?
        for st in r.stations.prefix(40) {
            for k in 0..<12 {
                let a = Float(k) * .pi / 6
                let spot0 = st.pos + float3(cos(a), 0, sin(a)) * 14
                let spot = float3(spot0.x, map.world.groundHeight(at: spot0 + float3(0, 3, 0), radius: 0.3), spot0.z)
                guard abs(spot.y - st.pos.y) < 0.5, !map.world.overlaps(AABB(min: spot + float3(-2, 0.2, -2), max: spot + float3(2, 2.5, 2))) else { continue }
                var wall: (Float, float3)?
                for j in 0..<24 {
                    let yaw = Float(j) * .pi / 12
                    let d = viewForward(yaw: yaw, pitch: 0)
                    guard let low = map.world.raycast(origin: spot + float3(0, 6, 0), dir: d, maxT: 34), low.t > 18,
                          let high = map.world.raycast(origin: spot + float3(0, 12, 0), dir: d, maxT: 40), abs(high.t - low.t) < 1.5 else { continue }
                    if wall == nil || low.t > wall!.0 { wall = (low.t, spot + d * low.t + float3(0, 9, 0)) }
                }
                guard let w = wall else { continue }
                let street = (0..<16).map { Float($0) * .pi / 8 }.max { room(spot, $0) < room(spot, $1) }!
                let score = room(spot, street) + w.0
                if best == nil || score > best!.score { best = (st, spot, w.1, street, score) }
            }
        }
        guard let stage = best else { print("no open spot by a station"); return }
        let here = stage.spot, wallPoint = stage.wall
        print(String(format: "staged at (%.0f %.0f %.0f), %.0f m of street", here.x, here.y, here.z, room(here, stage.street)))
        put(me, stage.station.pos + float3(sin(stage.station.yaw), 0, cos(stage.station.yaw)) * 1.5)
        me.money = Suit.price
        _ = game.royaleBuy(RoyaleShopItem.antiMechSuit.rawValue, me)
        print("suit on: \(me.kit.suit), $\(me.money) left")
        put(me, here)
        let along = stage.street
        // Standing, looking down the street.
        cmd = UserCmd(yaw: along, pitch: -0.04)
        settle(3)
        snap("standing")

        // The pair with each sidearm, the main gun at the hip and down its sights, the launcher, and the katana.
        do {
            for (name, k) in [("pair_deagle", WeaponKind.heavyPistol), ("pair_howdah", .pistolShotgun)] {
                me.give(k)
                settle(1, cmd)
                snap(name)
            }
            me.give(.pistol)
            settle(0.4, cmd)
            me.mag[1] = 3
            var load = cmd
            load.reload = true
            settle(dt, load)
            settle(me.reloadTime * 0.5, cmd)
            snap("pair_reloading")
            settle(2, cmd)
            for (name, k) in [("main_rifle", WeaponKind.rifle), ("main_smg", .smg), ("main_fal", .fal), ("main_fifty", .fifty), ("launcher", .rocketLauncher)] {
                me.give(k)
                settle(1.5, cmd)
                snap(name)
                if k == .rifle {
                    var sights = cmd
                    sights.scopeToggle = true
                    settle(dt, sights)
                    settle(0.6, cmd)
                    snap("main_rifle_aimed")
                    settle(dt, sights)
                    settle(0.5, cmd)
                }
            }
            me.launcher = nil
            me.give(.carbine)
            var pick = cmd
            pick.selectSlot = 4
            settle(dt, pick)
            settle(0.6, cmd)
            snap("katana")
            pick.selectSlot = 1
            settle(dt, pick)
            settle(1.2, cmd)
        }

        // Crouched, through their own eyes (never inside their own body): ahead, down, up, and creeping forward.
        do {
            var low = cmd
            low.crouch = true
            settle(1, low)
            snap("crouched")
            low.pitch = -0.7
            settle(0.5, low)
            snap("crouched_down")
            low.pitch = 0.6
            settle(0.5, low)
            snap("crouched_up")
            low.pitch = -0.04
            low.forward = 1
            settle(0.6, low)
            snap("crouched_walking")
            settle(1, cmd)
            put(me, here)
            settle(0.5, cmd)
        }

        // A jump, and the double jump at its top: the thrusters lit.
        var jump = cmd
        jump.jump = true
        jump.forward = 1
        settle(dt, jump)
        var up = cmd
        up.forward = 1
        settle(0.6, up)
        settle(dt, jump)
        settle(0.07, up)
        snap("double_jump")
        settle(1.5, cmd)

        // The grapple at the building: the hook flying, then hauling them up toward it.
        put(me, here)
        me.motion.grappleCool = 0
        let w = aim(me, at: wallPoint)
        cmd = UserCmd(yaw: w.yaw, pitch: w.pitch)
        settle(0.3)
        cmd.grapple = true
        settle(dt * 4)
        snap("grapple_flying")
        settle(0.3)
        snap("grapple_building")
        settle(0.35)
        snap("grapple_building_late")
        settle(2.5)

        // A mech of another squad up the street: the grapple bites its hull and reels them up to it.
        let enemy = game.soldiers.first { !$0.npc && $0.squad != me.squad }!
        let street = viewForward(yaw: along, pitch: 0)
        put(me, here)
        let mech = Mech(id: 77, owner: enemy.id, squad: enemy.squad, at: here + street * 32, yaw: along + .pi)
        mech.dropT = 0
        mech.pos.y = game.mechGround(mech.pos + float3(0, 3, 0))
        game.mechs.append(mech)
        enemy.kit = RoyaleKit()
        put(enemy, mech.pos + float3(8, 0, 8))
        game.boardMech(enemy, mech)
        mech.embarkT = 1
        me.motion.grappleCool = 0
        let m = aim(me, at: mech.pos + float3(0, Mech.hipHeight + Mech.waist + 1.2, 0))
        cmd = UserCmd(yaw: m.yaw, pitch: m.pitch)
        settle(1.2)
        snap("mech_ahead")
        cmd.grapple = true
        settle(0.3)
        snap("grapple_mech")
        settle(1.5) { _ in
            // Kept on the hull: the view stays on it.
            let a = aim(me, at: mech.pos + float3(0, Mech.hipHeight + Mech.waist + 1.2, 0))
            cmd.yaw = a.yaw
            cmd.pitch = a.pitch
        }
        snap("riding_mech")
        // Point blank: both guns at it.
        cmd.fire = true
        cmd.scopeToggle = true
        settle(0.05)
        snap("riding_mech_firing")
        cmd.fire = false
        var off = cmd
        off.jump = true
        settle(dt, off)
        settle(2.5)

        // Firing both guns at it, down the street.
        put(me, here)
        me.suitGuns = SuitGuns()
        let at = aim(me, at: mech.pos + float3(0, Mech.hipHeight, 0))
        cmd = UserCmd(yaw: at.yaw, pitch: at.pitch)
        settle(0.5)
        cmd.fire = true
        cmd.scopeToggle = true
        settle(0.05)
        snap("firing_both")
        settle(0.3)
        snap("firing_rocket_away")
        cmd.fire = false
        settle(0.8)
        game.projectiles.removeAll()
        game.mechs.removeAll()
        game.leaveMech(enemy, mech, ejected: false)
        enemy.pos = float3(5000, 0, 5000)

        // As someone else sees it: a soldier a few metres off, in first person, their own gun in hand.
        let other = game.soldiers.first { !$0.npc && $0.squad != me.squad && $0 !== enemy }!
        other.kit = RoyaleKit()
        cmd = UserCmd(yaw: along, pitch: 0)
        let side = float3(cos(along), 0, -sin(along))
        let ahead = viewForward(yaw: along, pitch: 0)
        func look(from p: float3, at q: float3) {
            put(other, p)
            let to = q - other.eye
            other.yaw = atan2(-to.x, -to.z)
            other.pitch = asin(to.y / length(to))
        }
        look(from: me.pos + ahead * 5 + side * 2, at: me.pos + float3(0, 1.2, 0))
        watcher = other
        showHUD = false
        settle(0.6)
        snap("seen_by_another")
        cmd.fire = true
        settle(0.08)
        snap("seen_by_another_firing")
        cmd.fire = false
        settle(0.3)

        // Close up on the body and hands, their own gun out of the picture.
        presenter.showViewModel = false
        func closeUp(_ name: String, from p: float3, at q: float3) {
            look(from: p, at: q)
            settle(0.15)
            snap(name)
        }
        let hands = me.pos + float3(0, 1.35, 0) + ahead * 0.45
        closeUp("grips_front", from: me.pos + ahead * 2.2 + side * 0.6, at: hands)
        closeUp("grips_left_side", from: me.pos - side * 1.6 + ahead * 0.6, at: hands)
        closeUp("grips_right_side", from: me.pos + side * 1.6 + ahead * 0.6, at: hands)
        closeUp("grips_above_behind", from: me.pos - ahead * 1.2 + side * 0.5 + float3(0, 0.5, 0), at: hands)
        closeUp("whole_front", from: me.pos + ahead * 3.6 + side * 1.2, at: me.pos + float3(0, 1.0, 0))
        closeUp("whole_back", from: me.pos - ahead * 3.6 - side * 1.2, at: me.pos + float3(0, 1.0, 0))
        me.slot = 0
        settle(0.8)
        closeUp("main_gun_front", from: me.pos + ahead * 2.6 + side * 1.0, at: me.pos + float3(0, 1.2, 0))
        closeUp("main_gun_side", from: me.pos - side * 2.2 + ahead * 0.6, at: me.pos + float3(0, 1.2, 0))
        me.slot = 1
        settle(0.8)
        // Looking up and down: the arms go with the aim.
        for (name, pitch) in [("aim_up", Float(0.7)), ("aim_down", Float(-0.6))] {
            cmd = UserCmd(yaw: along, pitch: pitch)
            closeUp(name, from: me.pos - side * 2.4 + ahead * 0.8, at: me.pos + float3(0, 1.2, 0))
        }
        cmd = UserCmd(yaw: along, pitch: 0)

        // A strip through a run cycle and a jump, seen from the side by someone keeping pace.
        put(me, here)
        var run = UserCmd(yaw: along, pitch: 0)
        run.forward = 1
        run.sprint = true
        settle(0.6, run)
        func beside() {
            look(from: me.pos + side * 4.2 + ahead * 0.3, at: me.pos + float3(0, 0.95, 0))
        }
        for k in 0..<10 {
            settle(0.03, run)
            beside()
            snap("run_\(k)")
        }
        var leap = run
        leap.jump = true
        settle(dt, leap)
        for k in 0..<8 {
            settle(0.1, k == 4 ? leap : run)
            beside()
            snap("jump_\(k)")
        }

        // Stepped out of: the suit left standing empty, and its wearer beside it; then the panel with a low battery.
        put(me, here)
        settle(0.6, UserCmd(yaw: along, pitch: 0))
        var out = UserCmd(yaw: along, pitch: 0)
        out.drop = true
        settle(dt, out)
        put(me, here + side * 1.6 - ahead * 0.6)
        settle(0.8, UserCmd(yaw: along + 0.6, pitch: 0))
        look(from: here + ahead * 4.5 + side * 1.2 + float3(0, 1.6, 0), at: here + float3(0, 0.8, 0))
        snap("left_standing_empty")
        var back = UserCmd(yaw: along, pitch: 0)
        back.use = true
        put(me, here + side * 0.5)
        settle(dt, back)
        me.suitGuns.battery = 0.12
        settle(0.5, UserCmd(yaw: along, pitch: 0))
        watcher = nil
        showHUD = true
        snap("battery_low")
    }
}
