import Foundation
import Metal
import simd

/// `--mech-shots <dir>`: Big Austin's mechs, locals and cash, rendered with the HUD and no window: a mech falling from
/// the sky and standing where it landed, the pilot's view standing, walking and firing, a group of locals, and cash.
enum MechShots {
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
        // The camera, for what the HUD puts over the world: name tags, and enemy mechs' armour.
        hud.comms.camera = frame
        guard let r = game.royale, let me = game.player else { return }
        for s in game.soldiers where s.kit.aboard { game.leaveShip(s, r) }
        r.phase = .live
        for s in game.soldiers where !s.npc && s !== me { s.brain = nil; s.pos = float3(5000, 0, 5000) }
        me.brain = nil
        var shot = 0
        func draw() {
            presenter.buildFrame(frame, dt: 1 / 60)
            renderer.ui.begin(size: UIAudit.ui(1600, 900))
            hud.draw(renderer.ui, dt: 1 / 60, cameraYaw: frame.yaw)
            if let cb = renderer.render(frame: frame, width: UIAudit.pixels(1600, 900).w, height: UIAudit.pixels(1600, 900).h) {
                cb.commit()
                cb.waitUntilCompleted()
            }
        }
        /// Frames until the city round the camera has streamed in.
        // (And a mech crashing down beside the player, at moments after it lands: how soon its blast clears.)
        var coming: Mech?, down: Float = 0, moments: [Float] = [0.1, 0.3, 0.5, 1]
        func settle(_ seconds: Float = 2, cmd: UserCmd? = nil) {
            var t: Float = 0
            while t < seconds {
                game.update(dt: 1 / 60, playerCmd: cmd ?? UserCmd(yaw: me.yaw, pitch: me.pitch))
                draw()
                t += 1 / 60
                if let m = coming, m.dropT <= 0, let next = moments.first {
                    down += 1 / 60
                    if down >= next - 0.005 { renderer.savePNG(to: "\(directory)/landing_\(moments.removeFirst()).png") }
                }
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
        }
        // A station in the open, the player in front of it with the money for a mech.
        let station = r.stations.max { a, b in
            func room(_ st: BuyStation) -> Float {
                let d = float3(sin(st.yaw), 0, cos(st.yaw))
                return map.world.raycast(origin: st.pos + float3(0, 2, 0) + d * 2, dir: d, maxT: 40)?.t ?? 40
            }
            return room(a) < room(b)
        }!
        let face = float3(sin(station.yaw), 0, cos(station.yaw))
        put(me, station.pos + face * 1.5)
        me.yaw = atan2(face.x, face.z)
        me.pitch = 0
        me.money = 30000
        settle(3)
        snap("station")
        _ = game.royaleBuy(RoyaleShopItem.mech.rawValue, me)
        guard let m = game.mechs.first else { print("no mech"); return }
        m.features = .all
        m.health = Mech.maxHealth
        // Looking up at it coming down.
        let toMech = m.pos - me.eye
        me.yaw = atan2(-toMech.x, -toMech.z)
        me.pitch = 0.75
        settle(1.2)
        snap("falling")
        settle(1.5)
        me.pitch = 0.45
        snap("landed")
        // From further off, in the street.
        let back = m.pos - normalize(float3(toMech.x, 0, toMech.z)) * 30
        put(me, back)
        let look = m.pos + float3(0, 7, 0) - me.eye
        me.yaw = atan2(-look.x, -look.z)
        me.pitch = asin(look.y / length(look))
        settle(0.5)
        snap("standing")
        // Climbing in, the pilot's view.
        put(me, m.pos + float3(cos(m.yaw), 0, -sin(m.yaw)) * (Mech.radius + 1.5))
        var use = UserCmd(yaw: me.yaw, pitch: 0)
        use.use = true
        game.update(dt: 1 / 60, playerCmd: use)
        settle(1.2, cmd: UserCmd(yaw: m.yaw, pitch: -0.05))
        snap("pilot")
        // Walking down the street, mid stride.
        let ways = (0..<16).map { Float($0) * .pi / 8 }
        func room(_ yaw: Float) -> Float {
            let d = viewForward(yaw: yaw, pitch: 0)
            return [Float(3), 8].map { h in map.world.raycast(origin: m.pos + float3(0, h, 0), dir: d, maxT: 80)?.t ?? 80 }.min()!
        }
        let open = ways.max { room($0) < room($1) }!
        var walk = UserCmd(yaw: open, pitch: -0.08)
        walk.forward = 1
        walk.sprint = true
        settle(1.6, cmd: walk)
        snap("running")
        // Firing at someone ahead.
        let target = game.soldiers.first { !$0.npc && $0.squad != me.squad }!
        target.alive = true
        target.health = 100
        put(target, m.pos + viewForward(yaw: open, pitch: 0) * 40)
        var fire = UserCmd(yaw: open, pitch: -0.3)
        fire.fire = true
        settle(0.9, cmd: fire)
        snap("firing")
        var rockets = UserCmd(yaw: open, pitch: -0.05)
        rockets.grenade = true
        game.update(dt: 1 / 60, playerCmd: rockets)
        settle(0.35, cmd: UserCmd(yaw: open, pitch: -0.05))
        snap("rockets")
        // The sword: from the cockpit as it cuts, then from the street, where the mech can be seen whole.
        do {
            m.vel = .zero
            m.swingT = Mech.swingTime * 0.5
            settle(0.02, cmd: UserCmd(yaw: m.yaw, pitch: -0.05))
            m.swingT = Mech.swingTime * 0.5
            snap("sword_pilot")
            let p0 = me.pos
            game.leaveMech(me, m, ejected: false)
            // Off to the side, with nothing between: the first of a few angles that sees its hull and feet.
            let hull = m.pos + float3(0, Mech.hipHeight, 0)
            var watch = m.pos + float3(cos(m.yaw), 0, -sin(m.yaw)) * 26
            for k in 0..<16 {
                let a = m.yaw + Float(k) * .pi / 8 + .pi / 4
                let q = m.pos + float3(cos(a), 0, -sin(a)) * 26
                let g = map.world.groundHeight(at: q + float3(0, 3, 0), radius: 0.3)
                let eye = float3(q.x, g + Body.standEye, q.z)
                if abs(g - m.pos.y) < 2, map.world.lineOfSight(eye, hull), map.world.lineOfSight(eye, m.pos + float3(0, 1, 0)) { watch = q; break }
            }
            put(me, watch)
            let look = m.pos + float3(0, 9, 0) - me.eye
            me.yaw = atan2(-look.x, -look.z)
            me.pitch = asin(look.y / length(look))
            m.swingT = Mech.swingTime * 0.3
            draw()
            m.swingT = Mech.swingTime * 0.3
            snap("sword_windup")
            m.swingT = Mech.swingTime * 0.52
            snap("sword_cut")
            m.swingT = 0
            put(me, p0)
            game.boardMech(me, m)
            m.embarkT = 1
        }
        // Out of it, and over to a group of locals.
        if let local = game.soldiers.first(where: { $0.npc && $0.alive }) {
            game.leaveMech(me, m, ejected: false)
            let home = local.npcMind.home
            let d = viewForward(yaw: local.yaw, pitch: 0)
            put(me, home + d * 9)
            let at = home + float3(0, 1.3, 0) - me.eye
            me.yaw = atan2(-at.x, -at.z)
            me.pitch = asin(at.y / length(at))
            me.health = 100
            for s in game.soldiers where s.npc { s.npcMind.target = -1; s.npcMind.lookT = 10 }
            settle(1.5)
            snap("locals")
        }
        // A rocket launcher locking onto someone else's mech down the street, and the rocket on its way.
        do {
            let enemy = game.soldiers.first { !$0.npc && $0.squad != me.squad }!
            let them = Mech(id: 77, owner: enemy.id, squad: enemy.squad, at: m.pos + viewForward(yaw: open, pitch: 0) * 70, yaw: open + .pi)
            them.dropT = 0
            them.pos.y = game.mechGround(them.pos + float3(0, 3, 0))
            game.mechs.append(them)
            if me.mechID != nil { game.leaveMech(me, m, ejected: false) }
            put(me, m.pos + float3(cos(open), 0, -sin(open)) * (Mech.radius + 2))
            me.equip(.rocketLauncher, mag: 1, reserve: 0)
            me.kit.ammo[AmmoType.rocket.rawValue] = 3
            let c = them.pos + float3(0, Mech.hipHeight + Mech.waist, 0) - me.eye
            let aim = UserCmd(yaw: atan2(-c.x, -c.z), pitch: asin(c.y / length(c)))
            me.yaw = aim.yaw
            me.pitch = aim.pitch
            settle(1.2, cmd: aim)
            snap("rocket_launcher")
            me.scoped = true
            settle(1.5, cmd: aim)
            snap("rocket_lock")
            var fire = aim
            fire.fire = true
            game.update(dt: 1 / 60, playerCmd: fire)
            me.scoped = false
            settle(0.45, cmd: aim)
            snap("rocket_flight")
            if m.dropT > 0 { coming = m }
            settle(1.2, cmd: aim)
            snap("rocket_hit")
            var launcher = GunMods()
            launcher.underbarrel = 1
            me.equip(.rifle, mag: 30, reserve: 90, mods: launcher)
            me.grenades = 6
            settle(1.2, cmd: aim)
            snap("underbarrel_launcher")
        }
        // Cash on the ground at the player's feet.
        var at = me.pos + viewForward(yaw: me.yaw, pitch: 0) * 2.2
        at.y = map.world.groundHeight(at: at + float3(0, 1.5, 0))
        r.addLoot(LootItem(type: .cash, count: 350, pos: at))
        me.pitch = -0.55
        settle(0.3)
        snap("cash")
    }
}
