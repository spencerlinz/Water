import CoreGraphics
import Foundation
import Metal
import simd

/// `--takeover-shots <dir>`: what came with mechs changing hands, on Big Austin, rendered with no window: a soldier's
/// grenade and PHASM's, their paths shown as they're aimed; a cluster splitting, and stuck to a mech; SYLVARA kneeling
/// for the MK-Ultra Shot, firing it, and the mech it took, from in it, from the helpless pilot's seat and from outside;
/// a mech commandeered, from both sides; the ANVIL's ground smash; GABRIEL's combo, and a crosshair in reach of a blow.
enum TakeoverShots {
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
        // What the player sees while their own mech is SYLVARA's (`HijackFeed`), on the shots' clock.
        let feed = HijackFeed(device: device)
        guard let r = game.royale, let me = game.player, let ws = renderer.worldStream else { return }
        let world = map.world
        for s in game.soldiers where s.kit.aboard { game.leaveShip(s, r) }
        r.phase = .live
        for s in game.soldiers where s !== me { s.brain = nil; s.pos = float3(5000, 0, 5000); if s.npc { s.alive = false } }
        me.brain = nil
        let dt: Float = 1 / 60
        let (W, H) = UIAudit.pixels(1600, 900)
        var shot = 0
        var camera: (eye: float3, at: float3, fov: Float)?
        func render() {
            presenter.directedCamera = camera.map { DirectedCamera(eye: $0.eye, target: $0.at, fov: $0.fov) }
            presenter.buildFrame(frame, dt: dt)
            if hud.hijacked {
                feed.step(dt: dt)
                hud.feed = feed.texture
            } else {
                feed.stop()
                hud.feed = nil
            }
            renderer.ui.begin(size: UIAudit.ui(1600, 900))
            if camera == nil { hud.draw(renderer.ui, dt: dt, cameraYaw: frame.yaw) }
            if let cb = renderer.render(frame: frame, width: W, height: H) {
                cb.commit()
                cb.waitUntilCompleted()
            }
        }
        func settle() {
            var calm = 0
            for _ in 0..<600 {
                render()
                if ws.isSettled && ws.stats.fallbacks == 0 { calm += 1 } else { calm = 0 }
                if calm >= 4 { return }
                Thread.sleep(forTimeInterval: 0.002)
            }
        }
        func play(_ seconds: Float, _ c: UserCmd? = nil, draw: Bool = true) {
            for _ in 0..<Swift.max(1, Int((seconds / dt).rounded())) {
                game.update(dt: dt, playerCmd: c ?? UserCmd(yaw: me.yaw, pitch: me.pitch))
                if draw { render() }
            }
        }
        func snap(_ name: String) {
            render()
            shot += 1
            let path = "\(directory)/\(String(format: "%02d", shot))_\(name).png"
            renderer.savePNG(to: path)
            print("saved \(path)")
        }
        func ground(_ p: float3) -> float3 { float3(p.x, game.mechGround(float3(p.x, p.y + 3, p.z)), p.z) }
        func put(_ s: Soldier, _ p: float3) {
            s.pos = float3(p.x, world.groundHeight(at: p + float3(0, 2, 0), radius: 0.2), p.z)
            s.vel = .zero
            s.onGround = true
            s.motion = Motion()
            s.alive = true
            s.health = 100
        }
        // Open ground.
        var field: (at: float3, yaw: Float)?
        let waitStart = Date()
        while world.shots == nil && Date().timeIntervalSince(waitStart) < 90 { Thread.sleep(forTimeInterval: 0.05) }
        func sees(_ a: float3, _ b: float3) -> Bool { world.lineOfSight(a, b) && world.foliage.cover(a, b) < 0.05 }
        for st in r.stations where field == nil {
            for ring in [Float(25), 45, 70, 110, 150] where field == nil {
                for k in 0..<12 where field == nil {
                    let a = Float(k) * .pi / 6
                    let p = ground(st.pos + float3(cos(a), 0, sin(a)) * ring)
                    for j in 0..<8 where field == nil {
                        let yaw = Float(j) * .pi / 4
                        var ok = true
                        var d: Float = -8
                        while ok && d <= 60 {
                            for side in [Float(-10), 0, 10] {
                                let q = ground(p + viewForward(yaw: yaw, pitch: 0) * d + float3(cos(yaw), 0, -sin(yaw)) * side)
                                ok = ok && abs(q.y - p.y) < 1.5 && !game.mechBlocked(q, .anvil)
                            }
                            d += 4
                        }
                        let ahead = viewForward(yaw: yaw, pitch: 0), right = float3(cos(yaw), 0, -sin(yaw))
                        func up(_ h: Float) -> float3 { float3(0, h, 0) }
                        ok = ok && [Float(1.5), 4, 8, 12].allSatisfy { sees(p - ahead * 6 + up($0), p + ahead * 50 + up(Swift.max($0, 4))) }
                        // And the cameras: from the side, high and low.
                        ok = ok && [(Float(34), Float(6), Float(12)), (30, 8, 10), (26, 34, 9), (13, 9, 5), (34, 18, 12), (14, 31, 8), (16, 14, 9)].allSatisfy { c in
                            let eye = p + right * c.0 + ahead * c.1 + up(c.2)
                            return sees(eye, p + ahead * c.1 + up(6)) && sees(eye, p + ahead * Swift.min(c.1 + 8, 45) + up(8)) && sees(eye, p + ahead * Swift.max(c.1 - 8, 0) + up(8))
                        }
                        if ok { field = (p, yaw) }
                    }
                }
            }
        }
        guard let field else { print("nowhere open"); return }
        let ahead = viewForward(yaw: field.yaw, pitch: 0), right = float3(cos(field.yaw), 0, -sin(field.yaw))
        let foe = game.soldiers.first { !$0.npc && $0.squad != me.squad }!
        func mech(_ kind: Mech.Kind, of s: Soldier, at p: float3, yaw: Float) -> Mech {
            game.mechSerial += 1
            let m = Mech(id: game.mechSerial, owner: s.id, squad: s.squad, at: ground(p), yaw: yaw, kind: kind)
            m.dropT = 0
            m.features = Mech.Features(rawValue: 255)
            m.health = m.maxHealth
            game.mechs.append(m)
            s.alive = true
            s.yaw = yaw
            game.boardMech(s, m)
            m.embarkT = 1
            m.useHeld = false
            return m
        }
        func clean() {
            game.mechs.removeAll()
            game.thrownGrenades.removeAll()
            for s in [me, foe] {
                s.boarding = nil
                s.boardCool = 0
                s.mechID = nil
                s.captive = false
                s.kit = RoyaleKit()
                s.grenadeInHand = 0
                s.throwAim = false
            }
            put(foe, field.at + right * 300)
            put(me, field.at)
            me.yaw = field.yaw
            me.pitch = 0
            camera = nil
            // Not shot down by anyone, nor drifting on a countdown.
            game.timeLeft = 1000
        }
        func hip(_ m: Mech) -> float3 { m.shownPos + float3(0, m.spec.hipHeight + m.spec.waist * 0.5, 0) }
        func aim(_ m: Mech, at q: float3) -> UserCmd {
            let want = Mech.aim(at: q, from: m, yaw: m.yaw)
            return UserCmd(yaw: want.yaw, pitch: want.pitch)
        }

        // MARK: throwing

        clean()
        me.grenades = 2
        let look = UserCmd(yaw: field.yaw, pitch: 0.12)
        var take = look
        take.selectSlot = 2
        play(dt, take)
        play(1, look)
        settle()
        snap("grenade_in_hand")
        var hold = look
        hold.fire = true
        hold.firePressed = true
        play(dt, hold)
        hold.firePressed = false
        play(0.5, hold)
        snap("soldier_throw_path")
        play(0.15, look)
        snap("soldier_throwing")

        clean()
        let ph = mech(.phasm, of: me, at: field.at, yaw: field.yaw)
        let target = mech(.standard, of: foe, at: field.at + ahead * 45, yaw: field.yaw + .pi)
        target.health = 90000
        func phasmAim(_ q: float3) -> UserCmd { aim(ph, at: q) }
        play(0.5, phasmAim(hip(target)))
        ph.phasm.grenadeOut = true
        play(0.4, phasmAim(hip(target)))
        snap("phasm_grenade_out")
        ph.phasm.grenadeAim = true
        play(0.4, phasmAim(hip(target)))
        snap("phasm_path_on_mech")
        play(0.4, phasmAim(ground(field.at + ahead * 30 + right * 8)))
        snap("phasm_path_on_ground")
        ph.phasm.grenadeAim = false
        ph.phasm.grenadeOut = false
        play(0.4, phasmAim(hip(target)))
        var lob = phasmAim(hip(target))
        lob.grenade = true
        play(dt, lob)
        camera = (field.at + ahead * 34 + right * 26 + float3(0, 9, 0), field.at + ahead * 38 + float3(0, 8, 0), 60)
        for _ in 0..<200 {
            play(dt, phasmAim(hip(target)))
            if game.thrownGrenades.contains(where: { $0.kind == .bomblet }) { break }
        }
        play(0.12, phasmAim(hip(target)))
        snap("cluster_spreading")
        for _ in 0..<120 {
            play(dt, phasmAim(hip(target)))
            if game.thrownGrenades.filter({ $0.stuck != nil }).count > 10 { break }
        }
        camera = (target.pos + right * 10 - ahead * 11 + float3(0, 8, 0), hip(target), 60)
        play(0.1, phasmAim(hip(target)))
        snap("cluster_stuck")
        play(0.9, phasmAim(hip(target)))
        snap("cluster_going_off")

        // MARK: the MK-Ultra Shot

        clean()
        let s = mech(.sylvara, of: me, at: field.at, yaw: field.yaw)
        let t = mech(.standard, of: foe, at: field.at + ahead * 45, yaw: field.yaw + .pi)
        func at() -> UserCmd { aim(s, at: hip(t)) }
        play(0.8, at())
        snap("sylvara_ready")
        var go = at()
        go.grenade = true
        play(dt, go)
        play(Mech.ultraCharge * 0.7, at())
        snap("ultra_charging_pilot")
        camera = (s.pos + right * 13 + ahead * 9 + float3(0, 5, 0), s.pos + float3(0, 6, 0), 60)
        play(dt, at())
        snap("ultra_charging")
        for _ in 0..<60 {
            play(dt, at())
            if me.mechID == t.id { break }
        }
        camera = (field.at + ahead * 18 + right * 34 + float3(0, 12, 0), field.at + ahead * 22 + float3(0, 7, 0), 70)
        play(dt, UserCmd(yaw: t.yaw, pitch: 0))
        snap("ultra_shot")
        camera = nil
        play(0.8, UserCmd(yaw: t.yaw, pitch: 0))
        snap("controlling_their_mech")
        camera = (t.pos + right * 14 + ahead * -14 + float3(0, 8, 0), hip(t), 60)
        play(0.3, UserCmd(yaw: t.yaw, pitch: 0))
        snap("their_mech_controlled")
        camera = (s.pos + right * 12 + ahead * 12 + float3(0, 6, 0), s.pos + float3(0, 6, 0), 60)
        play(0.3, UserCmd(yaw: t.yaw, pitch: 0))
        snap("sylvara_entranced")
        // And the other way: the player's own taken.
        clean()
        let theirs = mech(.sylvara, of: foe, at: field.at + ahead * 50, yaw: field.yaw + .pi)
        let mine = mech(.standard, of: me, at: field.at, yaw: field.yaw)
        play(0.4, UserCmd(yaw: field.yaw, pitch: 0))
        let mate = game.soldiers.first { !$0.npc && $0.squad == me.squad && $0 !== me }
        if let mate { put(mate, field.at + right * 14 + ahead * 6) }
        hud.chatShown = true
        game.addChat(name: mate?.name ?? "Mate", team: me.team, text: "said before: this one shows")
        play(0.4, UserCmd(yaw: field.yaw, pitch: 0))
        snap("my_mech_before")
        game.beginMindControl(foe, theirs, mine)
        play(0.8, UserCmd(yaw: field.yaw, pitch: 0))
        snap("my_mech_taken")
        // Their squad talks meanwhile: none of it reaches them.
        game.addChat(name: mate?.name ?? "Mate", team: me.team, text: "said while hijacked: never shown")
        if let mate { game.addPing(Ping(id: 9100, owner: mate.id, kind: .enemy, pos: field.at + ahead * 30, target: -1, label: "", life: PingKind.enemy.life)) }
        play(2.5, UserCmd(yaw: field.yaw, pitch: 0))
        snap("my_mech_taken_feed_later")
        play(4.5, UserCmd(yaw: field.yaw + 0.8, pitch: 0))
        snap("my_mech_taken_next_clip")
        // SYLVARA's pilot, in it: what it sees.
        let wasFor = game.player
        game.player = foe
        play(0.1, UserCmd(yaw: field.yaw, pitch: 0))
        snap("sylvara_pilot_sees_from_it")
        game.player = wasFor
        game.endMindControl(theirs)
        play(0.5, UserCmd(yaw: field.yaw, pitch: 0))
        snap("my_mech_back")
        hud.chatShown = false

        // MARK: commandeering

        clean()
        let prize = mech(.anvil, of: foe, at: field.at + ahead * 28, yaw: field.yaw + .pi)
        me.kit.suit = true
        me.suitGuns = SuitGuns()
        func suitLook() -> UserCmd {
            var yaw = me.yaw, pitch = me.pitch
            for _ in 0..<4 {
                (me.yaw, me.pitch) = (yaw, pitch)
                let to = hip(prize) - game.suitPivot(me)
                yaw = atan2(-to.x, -to.z)
                pitch = asin(to.y / length(to))
            }
            return UserCmd(yaw: yaw, pitch: pitch)
        }
        var hook = suitLook()
        hook.grapple = true
        play(dt, hook)
        for _ in 0..<240 {
            play(dt, suitLook())
            if me.motion.hookRide > 0.2 { break }
        }
        snap("commandeer_prompt")
        foe.remoteControlled = true
        for k in 0..<50 {
            var c = suitLook()
            c.use = k % 8 < 4
            play(dt, c)
        }
        snap("commandeering")
        camera = (prize.pos + right * 16 + ahead * -14 + float3(0, 9, 0), hip(prize), 60)
        play(dt, suitLook())
        snap("commandeering_seen")
        foe.remoteControlled = false
        // And theirs of the player's.
        clean()
        let held = mech(.standard, of: me, at: field.at, yaw: field.yaw)
        play(0.4, UserCmd(yaw: field.yaw, pitch: 0))
        held.contestBy = foe.id
        held.contest = 0.62
        render()
        snap("being_commandeered")
        held.contestBy = nil

        // MARK: boarding on foot

        let other = game.soldiers.first { !$0.npc && $0.squad != me.squad && $0.squad != foe.squad }!
        func eyeOn(_ q: float3) -> UserCmd {
            let to = q - me.eye
            return UserCmd(yaw: atan2(-to.x, -to.z), pitch: asin(simd_clamp(to.y / length(to), -1, 1)))
        }
        func mashing(_ frames: Int, _ q: float3, rate: Int = 8) {
            for k in 0..<frames {
                var c = eyeOn(q)
                c.use = k % rate < rate / 2
                play(dt, c)
            }
        }
        clean()
        let lone = mech(.standard, of: foe, at: field.at + ahead * 12, yaw: field.yaw + .pi * 0.75)
        game.leaveMech(foe, lone, ejected: false)
        put(foe, field.at + right * 300)
        let flank = float3(cos(lone.yaw), 0, -sin(lone.yaw))
        put(me, lone.pos + flank * (lone.spec.radius + 1.5) - ahead * 2)
        put(other, field.at + right * 320)
        play(0.4, eyeOn(hip(lone)))
        snap("board_empty_prompt")
        mashing(18, hip(lone))
        snap("boarding_empty")
        // Someone else comes to fight them for it.
        put(other, lone.pos - flank * (lone.spec.radius + 1.5))
        other.yaw = atan2(-(lone.pos.x - other.pos.x), -(lone.pos.z - other.pos.z))
        mashing(6, hip(lone), rate: 12)
        snap("boarding_fought_for")
        camera = (lone.pos + right * 14 - ahead * 9 + float3(0, lone.spec.height + 2, 0), lone.pos + float3(0, lone.spec.height * 0.75, 0), 50)
        for k in 0..<4 {
            mashing(10, hip(lone), rate: 12)
            snap("boarding_fought_for_seen_\(k)")
        }
        camera = nil
        mashing(720, hip(lone), rate: 12)
        snap("boarded_after_the_fight")
        // An enemy in it: from above its hips.
        clean()
        let walker = mech(.standard, of: foe, at: field.at + ahead * 14, yaw: field.yaw + .pi * 0.75)
        walker.health = 90000
        put(other, field.at + right * 320)
        let side = float3(cos(walker.yaw), 0, -sin(walker.yaw))
        put(me, walker.pos + side * (walker.spec.radius + 1.2))
        play(0.3, eyeOn(hip(walker)))
        snap("manned_from_the_ground_no_prompt")
        me.pos = walker.pos + side * (walker.spec.radius + 1.2) + float3(0, walker.spec.hipHeight - 0.6, 0)
        me.vel = .zero
        me.onGround = false
        play(dt, eyeOn(hip(walker) + float3(0, 2, 0)))
        snap("manned_above_hips_prompt")
        foe.remoteControlled = true
        mashing(40, hip(walker) + float3(0, 2, 0))
        snap("commandeering_on_foot")
        camera = (walker.pos + right * 14 - ahead * 9 + float3(0, walker.spec.height + 2, 0), walker.pos + float3(0, walker.spec.height * 0.75, 0), 50)
        mashing(8, hip(walker) + float3(0, 2, 0))
        snap("commandeering_on_foot_seen")
        camera = nil
        foe.remoteControlled = false
        for s in [other] { put(s, field.at + right * 320) }

        // MARK: blows

        clean()
        let anvil = mech(.anvil, of: me, at: field.at, yaw: field.yaw)
        let near = mech(.standard, of: foe, at: field.at + ahead * 17, yaw: field.yaw + .pi)
        near.health = 90000
        play(0.5, UserCmd(yaw: field.yaw, pitch: 0))
        snap("crosshair_in_reach")
        near.pos = ground(field.at + ahead * 55)
        play(0.3, UserCmd(yaw: field.yaw, pitch: 0))
        snap("crosshair_out_of_reach")
        near.pos = ground(field.at + ahead * 18)
        var smash = UserCmd(yaw: field.yaw, pitch: 0)
        smash.melee = true
        camera = (anvil.pos + right * 34 + ahead * 6 + float3(0, 12, 0), anvil.pos + ahead * 5 + float3(0, 7, 0), 60)
        settle()
        play(dt, smash)
        for (name, until) in [("smash_up", Float(0.4)), ("smash_down", Mech.smashStrike + 0.03), ("smash_shock", Mech.smashStrike + 0.22), ("smash_after", 0.95)] {
            while anvil.swingT > 0 && anvil.swingT < until { play(dt, UserCmd(yaw: field.yaw, pitch: 0)) }
            snap(name)
        }
        clean()
        let g = mech(.cleric, of: me, at: field.at, yaw: field.yaw)
        g.marks.set(.cannon, 3)
        let dummy = mech(.anvil, of: foe, at: field.at + ahead * 15, yaw: field.yaw + .pi)
        dummy.health = 90000
        play(0.5, UserCmd(yaw: field.yaw, pitch: 0))
        camera = (g.pos + right * 30 + ahead * 8 + float3(0, 10, 0), g.pos + ahead * 7 + float3(0, 9, 0), 60)
        settle()
        var strike = UserCmd(yaw: field.yaw, pitch: 0)
        for k in 0..<110 {
            strike.melee = k % 8 == 0 && k < 70
            play(dt, strike)
            if k % 8 == 4 && k < 100 { snap("combo_\(k)") }
        }
        camera = nil
        strike.melee = true
        play(dt, strike)
        play(0.24, UserCmd(yaw: field.yaw, pitch: 0))
        snap("spear_strike_own_view")
    }
}

