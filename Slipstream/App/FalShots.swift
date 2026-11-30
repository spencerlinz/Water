import Foundation
import Metal
import simd

/// `--fal-shots <dir>`: the FN FAL and its scope, rendered with the HUD and no window, in a battle royale on Timberfall:
/// first person at the hip, down the iron sights and close on them, a shot's flash, the magazine change frame by frame,
/// the scope on the gun, coming up and looked through; a soldier carrying it and aiming it, from either side; the gun
/// lying on the ground with its scope and without; and the buy station's scope row and the gunsmith's. It prints how far
/// each hand is from where the gun wants it, and how far each wrist bends.
enum FalShots {
    static func run(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let map = GameMap(id: .timberfall)
        if map.royale == nil { map.royale = RoyaleSim.makeTestLayout(map) }
        let items = MapBuilder.buildGeometry(map: map, renderer: renderer)
        let game = Game(map: map)
        simRandom.state = 7
        game.setupRoyale(player: CharacterRoster.fallback, squads: 4, size: 3, seed: 3, pace: 0.6)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: items)
        let hud = HUD(game: game)
        hud.inputName = { InputCode.label(ControlSettings().keyboardCode($0)) }
        let center = BuyCenter(game: game, hud: hud, presenter: presenter, renderer: renderer)
        let frame = RenderFrame()
        guard let r = game.royale, let me = game.player else { return }
        for s in game.soldiers where s.kit.aboard { game.leaveShip(s, r) }
        r.phase = .live
        game.playerAutopilot = false
        for s in game.soldiers where s !== me {
            s.brain = nil
            s.pos = float3(0, -200, 0)
            s.vel = .zero
        }
        me.brain = nil
        let rig = renderer.rig
        let W = 1600, H = 900
        var shot = 0

        func settle(_ frames: Int = 30) {
            for _ in 0..<frames { presenter.buildFrame(frame, dt: 1 / 60) }
        }
        /// The frame as it stands (built already, perhaps moved), with the HUD or without.
        func snap(_ name: String, hud withHUD: Bool = true, buy: Bool = false) {
            renderer.ui.begin(size: float2(Float(W), Float(H)))
            if withHUD { hud.draw(renderer.ui, dt: 1 / 60, cameraYaw: frame.yaw) }
            if buy { center.draw(renderer.ui) }
            if let cb = renderer.render(frame: frame, width: W, height: H) {
                cb.commit()
                cb.waitUntilCompleted()
            }
            shot += 1
            let path = "\(directory)/\(String(format: "%02d", shot))_\(name).png"
            renderer.savePNG(to: path)
            print("saved \(path)")
        }
        func put(_ s: Soldier, _ p: float3, yaw: Float) {
            s.pos = float3(p.x, map.world.groundHeight(at: p + float3(0, 2, 0), radius: 0.2), p.z)
            s.vel = .zero
            s.onGround = true
            s.motion = Motion()
            s.yaw = yaw
            s.pitch = 0
        }
        /// The hands on the gun, as first person last drew them.
        func hands(_ label: String) {
            print(String(format: "%@: grip hand %.1f mm off the grip, off hand %.1f mm off where it was going", label,
                         presenter.lastGripMiss * 1000, presenter.lastSupportMiss * 1000))
            guard let vm = presenter.viewModelHands else { return }
            for side in ["Left", "Right"] {
                let hand = rig.names.firstIndex(of: "\(side)Hand")!, fore = rig.parents[hand]
                let rest = normalize(rig.bindGlobal[hand].translation - rig.bindGlobal[fore].translation)
                let neutral = (simd_quatf(vm.joints[hand]) * simd_quatf(rig.bindGlobal[hand]).inverse).act(rest)
                let actual = normalize(vm.joints[hand].translation - vm.joints[fore].translation)
                print(String(format: "%@: %@ wrist bent %.0f degrees", label, side.lowercased(), acos(simd_clamp(dot(neutral, actual), -1, 1)) * 180 / .pi))
            }
        }

        // A spot by a station with open sky over it and a long clear view one way, with ground to stand someone on 45 m
        // out along it: the first person shots look that way.
        let w = map.world
        var choice: (station: BuyStation, spot: float3, yaw: Float, room: Float)?
        for st in r.stations {
            let face = float3(sin(st.yaw), 0, cos(st.yaw))
            for step in 0..<4 {
                let q = st.pos + face * (4 + Float(step) * 3)
                let p = float3(q.x, w.groundHeight(at: q + float3(0, 2, 0), radius: 0.2), q.z)
                let eye = p + float3(0, Body.standEye, 0)
                guard w.raycast(origin: eye, dir: float3(0, 1, 0), maxT: 60) == nil else { continue }
                for k in 0..<16 {
                    let yaw = Float(k) * .pi / 8
                    let d = viewForward(yaw: yaw, pitch: 0)
                    let room = w.raycast(origin: eye, dir: d, maxT: 70)?.t ?? 70
                    let far = p + d * 45
                    let farGround = w.groundHeight(at: far + float3(0, 3, 0), radius: 0.2)
                    guard room > 50, abs(farGround - p.y) < 3, w.lineOfSight(eye, float3(far.x, farGround + 1.4, far.z)) else { continue }
                    if room > (choice?.room ?? 0) { choice = (st, p, yaw, room) }
                }
            }
        }
        let fallbackStation = r.stations.first ?? BuyStation(pos: float3(0, w.groundHeight(at: float3(0, 60, 0)), 0), yaw: 0)
        let station = choice?.station ?? fallbackStation
        let face = float3(sin(station.yaw), 0, cos(station.yaw))
        let spot = choice?.spot ?? station.pos + face * 6
        let lookOut = choice?.yaw ?? atan2(-face.x, -face.z)
        print("first person from \(spot), looking \(Int(lookOut * 180 / .pi)) degrees round, \(Int(choice?.room ?? 0)) m clear")
        put(me, spot, yaw: lookOut)
        me.equip(.pistol, mag: 12, reserve: 24)
        me.equip(.fal, mag: 20, reserve: 60)
        me.kit.ammo[AmmoType.heavy.rawValue] = 120
        me.slot = 0
        me.drawT = 0
        me.money = 5000

        // Someone to aim at, 45 m out.
        let target = game.soldiers.first { !$0.isPlayer && !$0.npc && $0.squad != me.squad }!
        let ahead = viewForward(yaw: lookOut, pitch: 0)
        put(target, spot + ahead * 45, yaw: lookOut + .pi)
        target.alive = true
        target.health = 100
        target.give(.rifle)

        /// The hands on the gun up close, from its left, its right and underneath, as first person last drew them.
        func closeups(_ name: String) {
            guard let vm = presenter.viewModelHands else { return }
            let saved = (frame.eye, frame.yaw, frame.pitch, frame.vmFovY)
            for (view, focus, offset) in [("left", float3(0.2, 0.02, 0), float3(0.02, 0.05, -0.42)), ("right", float3(0.1, 0.0, 0), float3(0.0, 0.04, 0.42)),
                                          ("under", float3(0.2, -0.02, 0), float3(0.03, -0.42, 0.04)), ("grip", float3(0.0, 0.0, 0), float3(0.03, 0.03, -0.3))] {
                let eye = vm.gun.transformPoint(focus + offset), at = vm.gun.transformPoint(focus)
                let d = normalize(at - eye)
                frame.eye = eye
                frame.yaw = atan2(-d.x, -d.z)
                frame.pitch = simd_clamp(asin(d.y), -1.45, 1.45)
                frame.vmFovY = 0.75
                snap("\(name)_hands_\(view)", hud: false)
            }
            (frame.eye, frame.yaw, frame.pitch, frame.vmFovY) = saved
        }

        // For comparison: the AK at the hip, as it has always been held.
        me.equip(.rifle, mag: 30, reserve: 90)
        me.drawT = 0
        settle(60)
        snap("compare_ak_hip")
        hands("ak hip")
        me.equip(.fal, mag: 20, reserve: 60)
        me.drawT = 0

        // First person: the hip, the iron sights and close on them, a shot.
        settle(60)
        snap("fp_hip")
        hands("hip")
        closeups("fp_hip")
        me.scoped = true
        me.adsT = 1
        settle(40)
        snap("fp_ads")
        hands("aimed")
        let fov = frame.vmFovY
        frame.vmFovY = fov * 0.4
        frame.fovY *= 0.4
        snap("fp_ads_close", hud: false)
        me.scoped = false
        me.adsT = 0
        settle(30)
        me.anim.muzzleFlash = 0.05
        me.anim.fireKick = 1
        presenter.buildFrame(frame, dt: 1 / 60)
        snap("fp_fire")
        me.anim.muzzleFlash = 0
        me.anim.fireKick = 0
        settle(30)

        // The magazine change, frame by frame.
        let total = me.reloadTime
        for (name, t) in [("reload_1_hand", Float(0.12)), ("reload_2_rock_out", 0.21), ("reload_3_pull", 0.29), ("reload_4_new", 0.6),
                          ("reload_5_hook", 0.7), ("reload_6_rock_in", 0.78), ("reload_7_home", 0.86)] {
            me.reloadT = total * (1 - t)
            settle(3)
            snap("fp_\(name)")
            hands(name)
            if name == "reload_5_hook" { closeups("fp_reload") }
        }
        me.reloadT = 0
        settle(20)

        // The scope: on the gun at the hip, coming up, and looked through at the one 45 m out.
        var scoped = GunMods()
        scoped.sight = .sniper
        me.mods[0] = scoped
        settle(30)
        snap("fp_scope_hip")
        hands("scope at the hip")
        me.scoped = true
        me.adsT = 0.55
        settle(8)
        snap("fp_scope_raise")
        me.adsT = 1
        let toTarget = target.pos + float3(0, 1.45, 0) - me.eye
        me.yaw = atan2(-toTarget.x, -toTarget.z)
        me.pitch = asin(toTarget.y / length(toTarget))
        settle(40)
        snap("fp_scoped")
        me.scoped = false
        me.adsT = 0
        settle(20)

        // Third person: a squadmate carrying it with the scope on, from its right and its left, and aiming.
        let model = game.soldiers.first { !$0.isPlayer && !$0.npc && $0.squad == me.squad }!
        let side = spot + ahead * 8
        put(model, side, yaw: lookOut + .pi / 2)
        model.alive = true
        model.equip(.pistol, mag: 12, reserve: 24)
        model.equip(.fal, mag: 20, reserve: 60, mods: scoped)
        model.slot = 0
        model.drawT = 0
        model.motion = Motion()
        model.anim.reset()
        func thirdPerson(_ name: String, eye: float3, at point: float3, fov: Float = 0.6) {
            // The player out of the way under the ground, but near enough that what is shown is drawn in full detail
            // (soldiers further than 7 m from the player's eye are drawn lighter).
            me.pos = point + float3(0, -4.5, 0)
            me.vel = .zero
            settle(45)
            frame.vmItems.removeAll()
            frame.vmSkins.removeAll()
            frame.vmParticles.removeAll()
            let d = normalize(point - eye)
            frame.eye = eye
            frame.yaw = atan2(-d.x, -d.z)
            frame.pitch = asin(d.y)
            frame.fovY = fov
            snap(name, hud: false)
        }
        let chest = model.pos + float3(0, 1.25, 0)
        let mRight = float3(cos(model.yaw), 0, -sin(model.yaw)), mFwd = viewForward(yaw: model.yaw, pitch: 0)
        thirdPerson("tp_carry_right", eye: chest + mRight * 1.6 + mFwd * 0.5 + float3(0, 0.1, 0), at: chest + mFwd * 0.2)
        thirdPerson("tp_carry_left", eye: chest - mRight * 1.5 + mFwd * 0.6 + float3(0, 0.15, 0), at: chest + mFwd * 0.25)
        thirdPerson("tp_carry_front", eye: chest + mFwd * 2.4 - mRight * 0.6 + float3(0, 0.1, 0), at: chest, fov: 0.75)
        model.scoped = true
        model.adsT = 1
        model.anim.aimShown = 1
        thirdPerson("tp_aim_right", eye: chest + mRight * 1.5 + mFwd * 0.3 + float3(0, 0.25, 0), at: chest + mFwd * 0.3 + float3(0, 0.25, 0))
        thirdPerson("tp_aim_left", eye: chest - mRight * 1.4 + mFwd * 0.5 + float3(0, 0.25, 0), at: chest + mFwd * 0.3 + float3(0, 0.25, 0))
        model.scoped = false
        model.adsT = 0
        // In its gold finish, as someone who has it equipped carries it.
        model.weaponSkins[WeaponKind.fal.rawValue] = WeaponSkin.skins(for: .fal).first { $0.rarity == .gold }?.id ?? 0
        thirdPerson("tp_carry_gold", eye: chest + mRight * 1.6 + mFwd * 0.5 + float3(0, 0.1, 0), at: chest + mFwd * 0.2)
        model.weaponSkins[WeaponKind.fal.rawValue] = WeaponSkin.skins(for: .fal).first { $0.folder == "woodland" }?.id ?? 0
        thirdPerson("tp_carry_woodland", eye: chest - mRight * 1.5 + mFwd * 0.6 + float3(0, 0.15, 0), at: chest + mFwd * 0.25)
        model.weaponSkins[WeaponKind.fal.rawValue] = 0
        model.mods[0] = GunMods()
        thirdPerson("tp_carry_plain", eye: chest + mRight * 1.6 + mFwd * 0.5 + float3(0, 0.1, 0), at: chest + mFwd * 0.2)
        model.pos = float3(0, -200, 0)

        // On the ground: one with its scope, one without, as loot lies, and as a gun dropped in a match lies.
        let ground = spot + ahead * 3
        let g0 = float3(ground.x, map.world.groundHeight(at: ground + float3(0, 2, 0)) + 0.02, ground.z)
        let across = float3(cos(lookOut), 0, -sin(lookOut))
        r.addLoot(LootItem(type: .gun, gun: .fal, mods: scoped, pos: g0 - across * 0.45))
        r.addLoot(LootItem(type: .gun, gun: .fal, pos: g0 + across * 0.55 + ahead * 0.3))
        game.spawnWorldWeapon(.fal, mag: 20, reserve: 0, near: g0 + ahead * 1.6, yaw: lookOut + 0.4, droppedBy: 99, mods: scoped)
        game.worldWeapons[game.worldWeapons.count - 1].bornAt = game.time - 5
        thirdPerson("ground", eye: g0 - ahead * 1.6 + float3(0, 1.3, 0), at: g0 + ahead * 0.5, fov: 0.85)
        thirdPerson("ground_close", eye: g0 - across * 0.45 - ahead * 0.5 + float3(0.05, 0.55, 0.05), at: g0 - across * 0.45, fov: 0.75)

        // The buy station: its scope row under the pointer, then bought, then the gunsmith.
        me.mods[0] = GunMods()
        put(me, station.pos + face * 1.5, yaw: atan2(face.x, face.z))
        game.player.money = 2400
        hud.showBuy = true
        center.state.tab = .supplies
        func menu(_ name: String, pointing area: String?) {
            for k in 0..<3 {
                if k == 1, let area, let rect = center.rects[area] { center.mouse = float2(rect.x + rect.z * 0.5, rect.y + rect.w * 0.5) }
                center.sync(open: true, dt: 1 / 60)
                presenter.showcases = center.showcases()
                presenter.buildFrame(frame, dt: 1 / 60)
                if k < 2 {
                    renderer.ui.begin(size: float2(Float(W), Float(H)))
                    hud.draw(renderer.ui, dt: 1 / 60, cameraYaw: frame.yaw)
                    center.draw(renderer.ui)
                    _ = renderer.render(frame: frame, width: W, height: H).map { $0.commit(); $0.waitUntilCompleted() }
                }
            }
            snap(name, buy: true)
        }
        menu("station_scope_row", pointing: "supply \(RoyaleShopItem.falScope.rawValue)")
        let bought = game.buy(RoyaleShopItem.falScope.rawValue)
        print("bought the scope at the station: \(bought), sight now \(me.mods[0].sight), $\(me.money) left")
        center.mouse = float2(-1, -1)
        menu("station_scope_fitted", pointing: nil)
        center.state.tab = .gunsmith
        center.state.part = .sight
        menu("gunsmith_scope", pointing: "option SIGHT \(Sight.sniper.rawValue)")
        hud.showBuy = false
        center.sync(open: false, dt: 1 / 60)
    }
}
