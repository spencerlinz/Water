import AVFoundation
import Carbon.HIToolbox
import Foundation
import Metal
import simd

/// `Strike --feature-test`: rules that don't need a window. Weapons on the ground, aim assist, control bindings
/// and large teams.
enum FeatureTest {
    static func run() -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { failures += 1 }
        }
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return false }
        let map = GameMap(id: .saltline)
        _ = MapBuilder.buildGeometry(map: map, renderer: renderer)
        let game = Game(map: map)
        let dt: Float = 1 / 60
        game.setupTeams(player: CharacterRoster.fallback, name: "Tester")

        /// A quiet live round with every bot parked out of the way, so only the tester acts.
        func freshRound() -> Soldier {
            game.startMatch()
            game.phase = .live
            let open = float3(0, 0, 25)
            for s in game.soldiers where !s.isPlayer {
                s.brain = nil
                s.primary = nil
                s.hasBomb = false
                s.pos = float3(s.team == .attackers ? -40 : 40, 0, 35)
            }
            // What the bots left behind when they bought at the start of the round isn't part of these tests.
            game.worldWeapons.removeAll { $0.droppedBy != 99 }
            let p = game.player!
            p.pos = open
            p.yaw = 0
            p.pitch = 0
            p.hasBomb = false
            p.primary = nil
            p.money = 16000
            p.alive = true
            p.health = 100
            p.armor = 0
            p.slot = 1
            p.drawT = 0
            p.reloadT = 0
            p.mag = [0, WeaponDef.pistol.magazine, 0]
            p.reserve = [0, WeaponDef.pistol.reserve, 0]
            p.sidearm = .pistol
            p.hasSidearm = true
            return p
        }
        func step(_ cmd: UserCmd = UserCmd(), frames: Int = 1) {
            let p = game.player!
            var c = cmd
            c.yaw = p.yaw
            c.pitch = p.pitch
            for _ in 0..<frames { game.update(dt: dt, playerCmd: c) }
        }

        // Dropping ---------------------------------------------------------------------------------
        var p = freshRound()
        var c = UserCmd()
        c.drop = true
        step(c)
        check("throwing away your only gun leaves the knife in hand", game.worldWeapons.count == 1 && game.worldWeapons[0].kind == .pistol
              && p.knifeOnly && p.knifeInHand)
        step(c)
        check("and the knife can't be thrown away", game.worldWeapons.count == 1 && p.knifeOnly)
        game.worldWeapons.removeAll()

        p.give(.rifle)
        p.mag[0] = 17
        p.reserve[0] = 44
        p.drawT = 0
        step(c)
        check("dropping leaves the gun on the ground", game.worldWeapons.count == 1 && game.worldWeapons[0].kind == .rifle)
        check("dropping keeps its ammunition", game.worldWeapons.first?.mag == 17 && game.worldWeapons.first?.reserve == 44)
        check("the soldier switches to what's left", !p.hasPrimary && p.slot == 1 && p.weapon.kind == .pistol)
        let landed = game.worldWeapons.first?.pos ?? .zero
        check("it lands in front, on the ground", landed.y == 0 && length(landed - p.pos) > 0.5 && length(landed - p.pos) < 2, "\(landed)")
        step(frames: 30)
        check("no instant re-pickup while standing on it", !p.hasPrimary)

        // Picking up -------------------------------------------------------------------------------
        var e = UserCmd()
        e.use = true
        step(e)
        check("E picks up the gun in reach", p.primary == .rifle && game.worldWeapons.isEmpty && p.slot == 0)
        check("the picked up gun keeps its ammunition", p.mag[0] == 17 && p.reserve[0] == 44, "\(p.mag[0])/\(p.reserve[0])")
        step(UserCmd(), frames: 2)

        // Holding E shouldn't repeatedly swap
        game.spawnWorldWeapon(.smg, mag: 9, reserve: 5, near: p.pos, yaw: 0, droppedBy: 99)
        step(e, frames: 10)
        check("E swaps for a gun of the same class once", p.primary == .smg && p.mag[0] == 9 && game.worldWeapons.count == 1 && game.worldWeapons[0].kind == .rifle,
              "\(p.primary.map { "\($0)" } ?? "none"), ground \(game.worldWeapons.map(\.kind))")
        check("the swapped-out gun keeps its ammunition", game.worldWeapons.first?.mag == 17)
        step(UserCmd(), frames: 2)

        // Handguns go in the other slot.
        game.worldWeapons.removeAll()
        game.spawnWorldWeapon(.heavyPistol, mag: 3, reserve: 7, near: p.pos, yaw: 0, droppedBy: 99)
        step(e)
        check("a handgun goes in the sidearm slot", p.sidearm == .heavyPistol && p.primary == .smg && p.slot == 1 && p.mag[1] == 3)
        step(UserCmd(), frames: 2)

        // An enemy's gun: the whole point of this.
        p = freshRound()
        let enemy = game.soldiers.first { $0.team != p.team }!
        enemy.give(.carbine)
        enemy.mag[0] = 11
        enemy.pos = p.pos + float3(0, 0, -1)
        game.kill(enemy, by: p, weapon: "test", headshot: false)
        check("a dead enemy drops their gun", game.worldWeapons.first?.kind == .carbine && game.worldWeapons.first?.mag == 11)
        check("the enemy's slot empties", !enemy.hasPrimary)
        step(frames: 1)
        check("a person walking over a gun leaves it: guns are picked up with Use", !p.hasPrimary)
        if !p.hasPrimary {
            step(e)
        }
        check("an enemy's gun can be taken", p.primary == .carbine && p.mag[0] == 11)

        // Teammate's gun
        p = freshRound()
        let mate = game.soldiers.first { $0.team == p.team && !$0.isPlayer }!
        mate.give(.marksman)
        mate.pos = p.pos + float3(0.4, 0, 0)
        game.kill(mate, by: nil, weapon: "test", headshot: false)
        step(frames: 1)
        if !p.hasPrimary { step(e) }
        check("a teammate's gun can be taken", p.primary == .marksman)

        // The charge is planted from the hands (taken there from the inventory: `ChargeInHand.swift`). Carried but not in
        // hand, Use picks up as ever; in hand, planting wins over picking up.
        p = freshRound()
        p.hasBomb = true
        p.pos = float3(game.map.siteB.center.x, 0, game.map.siteB.center.z)
        p.pos.y = game.world.groundHeight(at: p.pos + float3(0, 2, 0))
        p.give(.smg)
        game.spawnWorldWeapon(.rifle, mag: 30, reserve: 90, near: p.pos, yaw: 0, droppedBy: 99)
        game.worldWeapons[0].pos = p.pos
        step(e, frames: 5)
        check("in a site with the charge carried, not in hand, E picks up and doesn't plant", p.primary == .rifle && p.plantT == 0 && p.hasBomb,
              "plant \(p.plantT)")
        p = freshRound()
        p.hasBomb = true
        p.pos = float3(game.map.siteB.center.x, 0, game.map.siteB.center.z)
        p.pos.y = game.world.groundHeight(at: p.pos + float3(0, 2, 0))
        p.give(.smg)
        p.holdingCharge = true
        p.drawT = 0
        game.spawnWorldWeapon(.rifle, mag: 30, reserve: 90, near: p.pos, yaw: 0, droppedBy: 99)
        game.worldWeapons[0].pos = p.pos
        step(e, frames: 5)
        check("in a site with the charge in hand, E plants rather than picks up", p.primary == .smg && p.plantT > 0, "plant \(p.plantT)")
        var trigger = UserCmd()
        trigger.fire = true
        p.plantT = 0
        step(trigger, frames: 5)
        check("and so does the trigger, firing nothing", p.plantT > 0 && p.mag[0] == WeaponDef.smg.magazine, "plant \(p.plantT)")

        // A new round clears the ground.
        game.spawnWorldWeapon(.rifle, mag: 30, reserve: 90, near: float3(0, 0, 0), yaw: 0, droppedBy: 99)
        p = freshRound()
        check("a new round clears the ground", game.worldWeapons.isEmpty)
        for i in 0..<100 { game.spawnWorldWeapon(.rifle, mag: i, reserve: 0, near: float3(0, 0, 20), yaw: 0, droppedBy: 99) }
        check("the number of guns on the ground is capped", game.worldWeapons.count == Game.maxWorldWeapons && game.worldWeapons.last?.mag == 99)
        check("a sidearm thrown away doesn't come back next round: the knife is what everyone has", { () -> Bool in
            let s = freshRound()
            s.give(.rifle)
            s.drawT = 0
            s.slot = 1
            var drop = UserCmd()
            drop.drop = true
            step(drop)
            let lost = !s.hasSidearm
            s.resetForRound(at: .zero, facing: 0)
            return lost && !s.hasSidearm && s.primary == .rifle && s.slot == 0
        }())
        check("the dead start the next round with only the knife", { () -> Bool in
            let s = freshRound()
            s.give(.rifle)
            s.alive = false
            s.resetForRound(at: .zero, facing: 0)
            return s.knifeOnly && s.knifeInHand && s.mag == [0, 0, 0] && s.reserve == [0, 0, 0]
        }())

        // Bots use guns on the ground.
        do {
            let g2 = Game(map: map)
            g2.settings.setBotCount(1, team: .attackers)
            g2.settings.setBotCount(1, team: .defenders)
            g2.setupTeams(player: CharacterRoster.fallback, name: "Tester")
            g2.startMatch()
            g2.phase = .live
            let bot = g2.soldiers.first { !$0.isPlayer && $0.team == .attackers }!
            let other = g2.soldiers.first { $0.team == .defenders }!
            other.pos = float3(40, 0, -40)
            bot.primary = nil
            bot.slot = 1
            bot.hasBomb = false
            g2.player.hasBomb = false
            g2.player.pos = float3(-45, 0, 35)
            bot.pos = float3(0, 0, 25)
            g2.spawnWorldWeapon(.rifle, mag: 30, reserve: 90, near: float3(4, 0, 25), yaw: 0, droppedBy: 99)
            var frames = 0
            while !bot.hasPrimary && frames < 600 && g2.phase == .live {
                g2.update(dt: dt, playerCmd: UserCmd(yaw: g2.player.yaw, pitch: g2.player.pitch))
                frames += 1
            }
            check("a bot with only a sidearm goes and takes a nearby gun", bot.hasPrimary, "\(frames) frames")
        }

        // Aim assist ----------------------------------------------------------------------------------
        p = freshRound()
        let assist = AimAssist()
        let target = game.soldiers.first { $0.team != p.team }!
        p.pos = float3(0, 0, 28)
        target.alive = true
        target.pos = float3(0, 0, 14)
        func aimAt(_ yawOffset: Float, _ pitchOffset: Float = 0) {
            let to = target.chest - p.eye
            p.yaw = atan2(-to.x, -to.z) + yawOffset
            p.pitch = asin(to.y / length(to)) + pitchOffset
        }
        aimAt(0)
        var out = assist.update(game: game, me: p, strength: 1, stickActive: true, moving: false, firing: false, dt: dt)
        check("aiming over an enemy slows the stick", out.lookScale < 0.6 && out.target == target.id, "scale \(out.lookScale)")
        assist.reset()
        out = assist.update(game: game, me: p, strength: 0, stickActive: true, moving: false, firing: false, dt: dt)
        check("aim assist off does nothing", out.lookScale == 1 && out.yaw == 0 && out.target == nil)
        aimAt(1.0)
        assist.reset()
        out = assist.update(game: game, me: p, strength: 1, stickActive: true, moving: false, firing: false, dt: dt)
        check("nothing happens aiming far from an enemy", out.lookScale == 1 && out.yaw == 0 && out.target == nil)

        aimAt(0.07)
        assist.reset()
        out = assist.update(game: game, me: p, strength: 1, stickActive: false, moving: false, firing: false, dt: dt)
        check("hands off, it never aims by itself", out.yaw == 0 && out.pitch == 0, "\(out.yaw)")
        assist.reset()
        out = assist.update(game: game, me: p, strength: 1, stickActive: true, moving: false, firing: false, dt: dt)
        check("while aiming near an enemy it pulls toward them", out.yaw < 0 && abs(out.yaw) < 0.07, "\(out.yaw)")
        // Follows a strafing enemy: tracks part of their movement, not all of it.
        aimAt(0)
        assist.reset()
        _ = assist.update(game: game, me: p, strength: 1, stickActive: false, moving: true, firing: false, dt: dt)
        let before = p.yaw
        target.pos.x += 0.1
        let to = target.chest - p.eye
        let wanted = wrapAngle(atan2(-to.x, -to.z) - before)
        out = assist.update(game: game, me: p, strength: 1, stickActive: false, moving: true, firing: false, dt: dt)
        check("it follows a moving enemy, but only partly", out.yaw * wanted > 0 && abs(out.yaw) < abs(wanted) && abs(out.yaw) > abs(wanted) * 0.3, "\(out.yaw) of \(wanted)")
        target.pos.x = 0
        // Never through walls: the kiosk at the crossroads blocks this line.
        target.pos = float3(0, 0, -6)
        p.pos = float3(0, 0, 8)
        aimAt(0)
        assist.reset()
        out = assist.update(game: game, me: p, strength: 1, stickActive: true, moving: false, firing: false, dt: dt)
        check("no help through a wall", out.target == nil && out.lookScale == 1)
        // Not on teammates or the dead.
        target.pos = float3(0, 0, 14)
        p.pos = float3(0, 0, 28)
        aimAt(0)
        target.alive = false
        assist.reset()
        out = assist.update(game: game, me: p, strength: 1, stickActive: true, moving: false, firing: false, dt: dt)
        check("no help on the dead", out.target == nil)
        target.alive = true
        let friend = game.soldiers.first { $0.team == p.team && !$0.isPlayer }!
        friend.pos = target.pos
        target.pos = float3(40, 0, 35)
        let toF = friend.chest - p.eye
        p.yaw = atan2(-toF.x, -toF.z)
        p.pitch = asin(toF.y / length(toF))
        assist.reset()
        out = assist.update(game: game, me: p, strength: 1, stickActive: true, moving: false, firing: false, dt: dt)
        check("no help on teammates", out.target == nil)

        // Bindings -------------------------------------------------------------------------------------
        var controls = ControlSettings()
        check("the scope is on F by default", controls.keyboardCode(.scope) == 3 && InputCode.label(controls.keyboardCode(.scope)) == "F")
        check("mouse buttons have names", InputCode.label(InputCode.mouse(1)) == "Right click")
        check("every action has a keyboard input (its row's, held or tapped twice for some)", GameAction.allCases.allSatisfy { controls.keyboardCode($0) >= 0 })
        controls.bind(.scope, to: InputCode.mouse(1))
        check("scope can move to right click", controls.action(for: InputCode.mouse(1)) == .scope && controls.action(for: 3) == nil)
        let reloadKey = controls.keyboardCode(.reload)
        controls.bind(.scope, to: reloadKey)
        check("taking a key in use swaps it", controls.action(for: reloadKey) == .scope && controls.keyboardCode(.reload) == InputCode.mouse(1))
        controls.bind(.fire, to: InputCode.pad(.a))
        check("controller inputs bind separately", controls.padCode(.fire) == InputCode.pad(.a) && controls.padCode(.jump) == InputCode.pad(.rightTrigger) && controls.keyboardCode(.fire) == InputCode.mouse(0))
        check("settings survive being saved", { () -> Bool in
            guard let d = try? JSONEncoder().encode(controls), let back = try? JSONDecoder().decode(ControlSettings.self, from: d) else { return false }
            return back == controls
        }())
        check("dead zone ignores a resting stick", applyDeadZone(float2(0.1, 0)) == .zero && abs(length(applyDeadZone(float2(1, 0))) - 1) < 0.001)

        // Big teams --------------------------------------------------------------------------------------
        var big = MatchSettings()
        big.setBotCount(99, team: .attackers)
        big.setBotCount(32, team: .defenders)
        big.bots[1] = big.bots[1].enumerated().map { $0.offset % 2 == 0 ? .hard : .newb }
        check("teams are capped at 32 bots", big.bots[0].count == 32 && big.bots[1].count == 32)
        let g3 = Game(map: map)
        g3.settings = big
        g3.setupTeams(player: CharacterRoster.fallback, name: "Tester")
        check("32 bots plus the human", g3.soldiers.count == 65, "\(g3.soldiers.count)")
        check("every soldier has a unique id in order", g3.soldiers.enumerated().allSatisfy { $0.offset == $0.element.id })
        check("each bot gets its own difficulty", g3.soldiers.filter { $0.team == .defenders && !$0.isPlayer }.enumerated().allSatisfy { i, s in
            s.skill == (i % 2 == 0 ? BotDifficulty.hard : .newb).skill && s.botSkills.tier == (i % 2 == 0 ? BotDifficulty.hard : .newb)
        })
        g3.startMatch()
        let attackersAt = g3.soldiers.filter { $0.team == .attackers }.map(\.pos)
        var closest: Float = 99
        for (i, a) in attackersAt.enumerated() {
            for b in attackersAt[(i + 1)...] { closest = Swift.min(closest, length(a - b)) }
        }
        check("big teams spawn apart from each other", closest > 0.9, String(format: "closest %.2f m", closest))
        check("everyone spawns in their zone", g3.soldiers.allSatisfy { g3.canBuy($0) }, "\(g3.soldiers.filter { !g3.canBuy($0) }.count) outside")
        check("nobody spawns inside geometry", g3.soldiers.allSatisfy { !g3.world.overlaps(AABB(min: $0.box.min + float3(0.05, 0.05, 0.05), max: $0.box.max - float3(0.05, 0.05, 0.05))) })
        check("names don't repeat much", Set(g3.soldiers.map(\.name)).count > 60, "\(Set(g3.soldiers.map(\.name)).count) distinct")

        // An empty team: nobody to fight, but the round must not end at once.
        var empty = MatchSettings()
        empty.setBotCount(0, team: .attackers)
        empty.setBotCount(0, team: .defenders)
        let g4 = Game(map: map)
        g4.settings = empty
        g4.setupTeams(player: CharacterRoster.fallback, name: "Tester")
        g4.startMatch()
        g4.phase = .live
        for _ in 0..<120 { g4.update(dt: dt, playerCmd: UserCmd(yaw: 0, pitch: 0)) }
        check("playing alone doesn't end the round", g4.phase == .live && g4.soldiers.count == 1)

        // Spectating ---------------------------------------------------------------------------
        do {
            let presenter = Presenter(game: game, renderer: renderer, staticItems: [])
            let frame = RenderFrame()
            func show() { presenter.buildFrame(frame, dt: dt) }
            let p = freshRound()
            show()
            check("alive: the camera is the player's own eyes", length(frame.eye - p.viewEye) < 0.01)
            p.alive = false
            presenter.spectateMode = .firstPerson
            show()
            check("just died: the camera circles the body first", presenter.spectateStatus.subject == nil && frame.vmSkins.isEmpty)
            presenter.spectateNext()
            show()
            guard let first = presenter.spectateStatus.subject else { fatalError("nobody to watch") }
            check("first person: through a living teammate's eyes", first.alive && first.team == p.team && length(frame.eye - first.viewEye) < 0.01)
            check("first person: their gun in view and their body hidden", !frame.vmSkins.isEmpty && frame.skins.contains { !$0.visibleInScene })
            let mate = game.soldiers.first { $0.team == p.team && $0 !== first && $0 !== p }!
            let enemy = game.soldiers.first { $0.team != p.team }!
            // Everyone else well away from the camera first, because the parked bots are all standing on one spot.
            let parked = game.soldiers.map(\.pos)
            for (i, s) in game.soldiers.enumerated() where s !== first { s.pos = first.pos + float3(0, 0, Float(i + 3) * 3) }
            show()
            let hiddenAlone = frame.skins.filter { !$0.visibleInScene }.count
            mate.pos = first.pos + float3(0.3, 0, 0)
            enemy.pos = first.pos + float3(-0.3, 0, 0)
            show()
            check("a teammate on top of the camera is hidden, an enemy isn't", frame.skins.filter { !$0.visibleInScene }.count == hiddenAlone + 1, "\(hiddenAlone) then \(frame.skins.filter { !$0.visibleInScene }.count)")
            for (s, pos) in zip(game.soldiers, parked) { s.pos = pos }
            presenter.spectateNext()
            show()
            let second = presenter.spectateStatus.subject
            check("click moves to the next teammate", second != nil && second !== first)
            presenter.spectateNext(-1)
            show()
            check("the other key moves back", presenter.spectateStatus.subject === first)
            second?.alive = false
            show()
            check("someone else dying doesn't move the camera", presenter.spectateStatus.subject === first)
            first.alive = false
            show()
            let third = presenter.spectateStatus.subject
            check("when the person watched dies, it moves to someone alive", third != nil && third !== first && third?.alive == true)

            presenter.spectateMode = .thirdPerson
            show()
            let thirdEye = frame.eye
            let toHead = third.map { length(frame.eye - ($0.pos + float3(0, 1.5, 0))) } ?? 0
            check("third person: behind them, with no first-person gun", toHead > 0.25 && toHead <= 3.3 && frame.vmSkins.isEmpty && !frame.skins.contains { !$0.visibleInScene }, "\(toHead) m")

            presenter.spectateMode = .free
            show()
            check("free camera takes off from where the camera was", length(frame.eye - thirdEye) < 0.01)
            check("free camera has no first-person gun", frame.vmSkins.isEmpty)
            let startYaw = frame.yaw
            presenter.flyFreeCamera(look: float2(0.3, 0), move: .zero, fast: false, dt: dt)
            show()
            check("free camera turns", abs(wrapAngle(frame.yaw - startYaw - 0.3)) < 0.01)
            let before = frame.eye
            presenter.flyFreeCamera(look: .zero, move: float3(0, 1, 0), fast: false, dt: 0.5)
            show()
            check("free camera flies", abs(frame.eye.y - before.y - 5) < 0.01, "\(frame.eye.y - before.y) m")
            presenter.flyFreeCamera(look: .zero, move: float3(1, 1, 1), fast: true, dt: 100)
            show()
            let area = map.playArea
            check("free camera can't leave the map", frame.eye.x <= area.max.x + 15 && frame.eye.x >= area.min.x - 15 && frame.eye.z <= area.max.z + 15 && frame.eye.z >= area.min.z - 15 && frame.eye.y <= 45)

            presenter.spectateMode = .thirdPerson
            presenter.cycleSpectateMode()
            check("the view key goes third, free", presenter.spectateMode == .free)
            presenter.cycleSpectateMode()
            check("then first", presenter.spectateMode == .firstPerson)

            for s in game.soldiers where s.team == p.team { s.alive = false }
            show()
            check("with the whole team down, it watches whoever is left", presenter.spectateStatus.subject?.team != nil && presenter.spectateStatus.subject?.team != p.team)
            p.alive = true
            show()
            check("back alive: the camera returns to the player", length(frame.eye - p.viewEye) < 0.01 && presenter.spectateStatus.subject == nil)
        }

        // Spectating in a battle royale: by squad, never by the colour a character wears; the player's own squad, then the
        // squad that wiped it out, then the squad that wiped that one out; and no free camera ----------------------------
        do {
            let map = GameMap(id: .timberfall)
            if map.royale == nil { map.royale = RoyaleSim.makeTestLayout(map) }
            let g = Game(map: map)
            g.setupRoyale(player: CharacterRoster.fallback, squads: 5, size: 3, seed: 9)
            let r = g.royale!
            for s in g.soldiers where s.kit.aboard { g.leaveShip(s, r) }
            r.phase = .live
            let p = g.player!
            func squad(_ n: Int) -> [Soldier] { g.soldiers.filter { $0.squad == n && !$0.npc } }
            // The colours crossed on purpose: the player's squadmates all wear the other one, and the player's is worn in
            // other squads, so going by colour would pick the wrong people.
            for m in squad(0) where m !== p && m.team == p.team {
                if let o = g.soldiers.first(where: { !$0.npc && $0.squad != 0 && $0.team != p.team }) { (m.squad, o.squad) = (o.squad, m.squad) }
            }
            let crossed = squad(0).allSatisfy { $0 === p || $0.team != p.team } && g.soldiers.contains { !$0.npc && $0.squad != 0 && $0.team == p.team }
            // Each squad on the ground in a row of its own, 8 m on from the last.
            let base = r.stations[0].pos
            for s in g.soldiers where !s.npc {
                s.brain = nil
                s.kit.aboard = false
                s.vel = .zero
                let k = squad(s.squad).firstIndex { $0 === s } ?? 0
                s.pos = base + float3(Float(s.squad) * 8, 0, Float(k) * 2)
                s.pos.y = g.world.groundHeight(at: s.pos + float3(0, 2, 0))
            }
            let presenter = Presenter(game: g, renderer: renderer, staticItems: [])
            let frame = RenderFrame()
            func show() { presenter.buildFrame(frame, dt: dt) }
            func watched() -> Soldier? { presenter.spectateStatus.subject }
            /// Whom the next (or previous) key goes through, from here, over two rounds of it.
            func goRound(_ step: Int) -> [Soldier] {
                var seen: [Soldier] = []
                for _ in 0..<6 {
                    presenter.spectateNext(step)
                    show()
                    if let s = watched() { seen.append(s) }
                }
                return seen
            }
            func everyOne(of list: [Soldier], in sq: Int) -> Bool {
                let living = squad(sq).filter(\.alive)
                return list.allSatisfy { $0.squad == sq && $0.alive } && living.allSatisfy { m in list.contains { $0 === m } }
            }
            show()
            presenter.spectateMode = .firstPerson
            // Killed by squad 1; their two squadmates still up.
            g.kill(p, by: squad(1)[0], weapon: "Test", headshot: false)
            show()
            presenter.endFall()
            show()
            let first = watched()
            check("royale, dead: the camera watches a squadmate, by squad and not by colour", crossed && first?.squad == 0 && first !== p && first?.team != p.team,
                  "squad \(first?.squad ?? -1)\(crossed ? "" : ", colours not crossed")")
            let around = goRound(1), back = goRound(-1)
            check("royale: next and previous go round the living squadmates and nobody else", everyOne(of: around, in: 0) && everyOne(of: back, in: 0)
                  && presenter.spectateStatus.canSwitch, around.map { "\($0.squad)" }.joined(separator: " "))

            // No free camera: the view key goes between first and third person, and a free view chosen elsewhere is third
            // person here, on the same squadmate, which the free camera's keys don't move.
            presenter.spectateMode = .thirdPerson
            presenter.cycleSpectateMode()
            let thirdToFirst = presenter.spectateMode == .firstPerson
            presenter.cycleSpectateMode()
            check("royale: the view key goes first, third, first: never the free camera", thirdToFirst && presenter.spectateMode == .thirdPerson)
            presenter.spectateMode = .free
            show()
            let eye = frame.eye
            presenter.flyFreeCamera(look: float2(0.4, 0.2), move: float3(1, 1, 1), fast: true, dt: 1)
            show()
            let subject = watched()
            let toHead = subject.map { length(frame.eye - ($0.pos + float3(0, 1.5, 0))) } ?? 99
            check("royale: a free view chosen for other modes is third person here, on a squadmate, and doesn't fly",
                  presenter.spectateView == .thirdPerson && presenter.spectateStatus.mode == .thirdPerson && subject?.squad == 0
                  && toHead <= 3.7 && length(frame.eye - eye) < 0.05, String(format: "%.2f m from their head", toHead))
            check("royale: the view key says it goes to first person from there", presenter.spectateStatus.next == .firstPerson)
            presenter.cycleSpectateMode()
            check("and does", presenter.spectateMode == .firstPerson)

            // Squad 2 puts the squad out (squad 1 only killed the player): the camera goes to squad 2.
            let mates = squad(0).filter { $0 !== p }
            for (k, m) in mates.enumerated() { g.kill(m, by: squad(2)[k], weapon: "Test", headshot: false) }
            show()
            let second = watched()
            check("royale: with the squad out, the camera goes to the squad that wiped it out (not whoever killed the player)",
                  r.wipedBy[0] == 2 && second?.squad == 2, "watching squad \(second?.squad ?? -1), wiped by \(r.wipedBy[0] ?? -1)")
            let theirs = goRound(1)
            check("royale: next and previous go round that squad's living and nobody else", everyOne(of: theirs, in: 2) && everyOne(of: goRound(-1), in: 2),
                  theirs.map { "\($0.squad)" }.joined(separator: " "))
            presenter.spectateMode = .free
            show()
            check("royale: still no free camera watching them", presenter.spectateStatus.mode == .thirdPerson && watched()?.squad == 2)
            presenter.spectateMode = .firstPerson

            // Squad 3 puts squad 2 out, the ring taking the last of them: the squad that did the killing is credited.
            let twos = squad(2)
            g.kill(twos[0], by: squad(3)[0], weapon: "Test", headshot: false)
            g.kill(twos[1], by: squad(3)[1], weapon: "Test", headshot: false)
            show()
            check("royale: one of the squad watched dying leaves the camera on that squad", watched()?.squad == 2 && watched()?.alive == true)
            g.kill(twos[2], by: nil, weapon: "Ring", headshot: false)
            show()
            let third = watched()
            check("royale: when that squad is out too, the squad that wiped them out", r.wipedBy[2] == 3 && third?.squad == 3,
                  "watching squad \(third?.squad ?? -1)")

            // The ring takes all of squad 3, so nobody is credited: the camera goes to the squad still in nearest to
            // where it was (squad 4's row is 8 m on, squad 1's 16 m back).
            for m in squad(3) { g.kill(m, by: nil, weapon: "Ring", headshot: false) }
            show()
            check("royale: a squad nobody wiped out hands over to the nearest squad still in", r.wipedBy[3] == nil && watched()?.squad == 4,
                  "watching squad \(watched()?.squad ?? -1)")
            check("royale: the line of who wiped out whom is followed from the player's squad", g.royaleWatchedSquad(from: 0, near: squad(1)[0].pos) == 1
                  && g.royaleWatchedSquad(from: 2, near: squad(4)[0].pos) == 4 && g.royaleWatchedSquad(from: 1, near: .zero) == 1)
            // And it goes in a circle no further than once: squads that wiped each other out hand over the same way.
            r.wipedBy[3] = 2
            check("royale: a loop in the line still ends on a squad still in", [1, 4].contains(g.royaleWatchedSquad(from: 0, near: base) ?? -1))
            r.wipedBy[3] = nil

            // One of them in a mech. Through their eyes is the view they have themselves, from its cockpit (not with the
            // rifle they had on foot); over their shoulder, from behind and above the mech, pulled back further.
            presenter.spectateMode = .firstPerson
            let pilot = squad(4)[0]
            for _ in 0..<4 where watched() !== pilot {
                presenter.spectateNext(1)
                show()
            }
            let gunOnFoot = watched() === pilot && !frame.vmItems.isEmpty
            pilot.yaw = 0.7
            pilot.pitch = -0.1
            let mech = Mech(id: 77, owner: pilot.id, squad: pilot.squad, at: pilot.pos, yaw: pilot.yaw)
            mech.dropT = 0
            mech.pos.y = g.mechGround(mech.pos + float3(0, 3, 0))
            g.mechs.append(mech)
            g.boardMech(pilot, mech)
            mech.embarkT = 1
            show()
            let seat = g.pose(of: mech).torso.transformPoint(mech.spec.cockpit)
            check("royale: watching a pilot through their eyes is their own view, from its cockpit, with no rifle drawn",
                  gunOnFoot && watched() === pilot && length(frame.eye - seat) < 0.3 && frame.vmItems.isEmpty && frame.vmSkins.isEmpty,
                  String(format: "%.2f m from its seat, %d gun parts drawn%@", length(frame.eye - seat), frame.vmItems.count, gunOnFoot ? "" : ", no gun on foot before"))
            let view = Mech.chaseView(of: mech, yaw: pilot.yaw, pitch: pilot.pitch)
            let reach = g.mechEyeBack(pivot: view.pivot, forward: view.forward, back: mech.spec.viewBack)
            presenter.spectateMode = .thirdPerson
            show()
            let out = frame.eye - view.pivot
            let alongTheirs = length(out) > 0.1 && dot(normalize(out), -view.forward) > 0.999
            check("royale: over a pilot's shoulder, behind and above their mech, along their aim, no rifle drawn",
                  watched() === pilot && alongTheirs && length(out) >= reach - 0.01 && frame.vmItems.isEmpty,
                  String(format: "%.1f m back (theirs %.1f)", length(out), reach))
            // SYLVARA scoped in: through their eyes is through its scope, as they see it; over the shoulder it isn't.
            let sniper = squad(4)[1]
            let sylvara = Mech(id: 78, owner: sniper.id, squad: sniper.squad, at: sniper.pos + float3(0, 0, 6), yaw: 0.3, kind: .sylvara)
            sylvara.dropT = 0
            sylvara.pos.y = g.mechGround(sylvara.pos + float3(0, 3, 0))
            g.mechs.append(sylvara)
            g.boardMech(sniper, sylvara)
            sylvara.embarkT = 1
            sniper.scoped = true
            presenter.spectateMode = .firstPerson
            for _ in 0..<4 where watched() !== sniper {
                presenter.spectateNext(1)
                show()
            }
            let scopeEye = g.pose(of: sylvara).armR.transformPoint(Mech.sylvaraScopeEye)
            let throughScope = watched() === sniper && presenter.hiddenMech == sylvara.id && length(frame.eye - scopeEye) < 0.05
            presenter.spectateMode = .thirdPerson
            show()
            check("royale: watching SYLVARA scoped in, through their eyes is its scope; over their shoulder isn't",
                  throughScope && presenter.hiddenMech == nil && watched() === sniper)
            presenter.spectateMode = .firstPerson
            // Team modes keep all three views and their teammates-then-anyone rule (checked above).
        }

        // Paying to make a gun better: it is the gun's, and goes where the gun goes ---------------------
        do {
            let g = Game(map: GameMap(id: .saltline))
            g.settings.setBotCount(2, team: .attackers)
            g.settings.setBotCount(2, team: .defenders)
            g.setupTeams(player: CharacterRoster.fallback, name: "Tester")
            g.startMatch()
            for s in g.soldiers { s.brain = nil }
            let p = g.player!, mate = g.soldiers.first { $0.team == p.team && $0 !== p }!, enemy = g.soldiers.first { $0.team != p.team }!
            let rifle = WeaponDef.teamRifle(p.team), def = WeaponDef.def(rifle)
            // (A match starts with only the knife: a P9 first, for the sidearm's checks.)
            p.give(.pistol)
            p.primary = nil
            p.money = 16000
            g.buy(1)
            let after = p.money
            check("a bought gun is plain", p.primary == rifle && p.mods == [GunMods(), GunMods(), GunMods()] && p.magazineSize == def.magazine)
            func hurt(by s: Soldier) -> Float {
                enemy.health = 1000
                enemy.armor = 0
                g.applyDamage(enemy, from: s, weapon: s.weapon, zone: 1, distance: 0, dir: float3(0, 0, 1))
                return 1000 - enemy.health
            }
            let plain = hurt(by: p)
            p.mag[0] = 3
            let mag1 = Game.modCode(slot: 0, part: .magazine, value: 1)
            check("an extended magazine is paid for and comes full, 15% bigger", g.buy(mag1) && p.mods[0].magazine == 1 && p.money == after - GunPart.price(.magazine, level: 1)
                  && p.magazineSize == def.magazine + Int((Float(def.magazine) * 0.15).rounded()) && p.mag[0] == p.magazineSize, "\(p.magazineSize)")
            check("a level can't be skipped", !g.buy(Game.modCode(slot: 0, part: .barrel, value: 2)) && p.mods[0].barrel == 0)
            check("nor bought twice", !g.buy(mag1) && p.mods[0].magazine == 1)
            check("a match barrel hits 6% harder", g.buy(Game.modCode(slot: 0, part: .barrel, value: 1)) && abs(hurt(by: p) - plain * 1.06) < 0.01, "\(plain) then \(hurt(by: p))")
            check("a sight goes on the gun", g.buy(Game.modCode(slot: 0, part: .sight, value: Int(Sight.redDot2x.rawValue))) && p.mods[0].sight == .redDot2x && p.sight == .redDot2x)
            check("and zooms and tightens the aim", p.aim.zoom == 0.5 && p.aim.spread < def.aim.spread && p.aim.sight.y > def.aim.sight.y + 0.01, "\(p.aim.zoom) \(p.aim.sight)")
            check("another sight takes its place", g.buy(Game.modCode(slot: 0, part: .sight, value: Int(Sight.holo.rawValue))) && p.mods[0].sight == .holo && p.aim.zoom == def.aim.zoom)
            // The digital sight: the holographic's housing and window, a screen that picks people out (`Renderer.drawSightMarks`).
            do {
                let holoAim = p.aim
                p.money += Sight.digital.price(on: def)
                let before = p.money
                check("the digital sight is sight 6 and fits what the holographic fits, and handguns", Sight.digital.rawValue == 6
                      && WeaponKind.allCases.allSatisfy { k in
                          let d = WeaponDef.def(k)
                          return Sight.digital.fits(d) == (Sight.holo.fits(d) || k == .pistol || k == .heavyPistol)
                      })
                check("it goes on in the holographic's place, for $950, looked through the same window from the same place",
                      g.buy(Game.modCode(slot: 0, part: .sight, value: Int(Sight.digital.rawValue))) && p.mods[0].sight == .digital && p.sight == .digital
                      && p.money == before - 950 && p.aim.sight == holoAim.sight && p.aim.eyeRelief == holoAim.eyeRelief && p.aim.zoom == holoAim.zoom
                      && p.aim.spread == holoAim.spread && p.aim.time > holoAim.time, "$\(before - p.money)")
                let optic = Sight.digital.optic(handgun: false)
                check("its model is the holographic's size, with the same line of sight, and is in the game's files",
                      optic?.model == "optic_digital" && optic?.height == Sight.holo.optic(handgun: false)?.height && optic?.length == Sight.holo.optic(handgun: false)?.length
                      && FileManager.default.fileExists(atPath: AssetPath.root.appendingPathComponent("models/optic_digital/optic_digital.gltf").path))
                check("its screen is the inside of the window, round the line of sight", Sight.digitalScreen.count == 4
                      && abs(Sight.digitalScreen.map(\.y).reduce(0, +) / 4 - (optic?.height ?? 0)) < 0.001 && Sight.digitalScreen.allSatisfy { abs($0.z) < 0.02 })
                var m = GunMods()
                m.sight = .digital
                m.magazine = 3
                m.stock = 2
                check("and it packs into a gun's sixteen bits and back with the rest of the work", GunMods(packed: m.packed) == m)
            }
            check("the sidearm is worked on apart", g.buy(Game.modCode(slot: 1, part: .stock, value: 1)) && p.mods[1].stock == 1 && p.mods[0].stock == 0)
            check("a handgun takes no holographic, but the small red dot", !g.buy(Game.modCode(slot: 1, part: .sight, value: Int(Sight.holo.rawValue)))
                  && g.buy(Game.modCode(slot: 1, part: .sight, value: Int(Sight.redDot.rawValue))) && p.mods[1].sight == .redDot)
            // The digital sight on a handgun's slide: the rifle's at three quarters of its size.
            do {
                let pistol = WeaponDef.def(.pistol)
                p.money += 700
                let before = p.money
                check("and the digital sight, for $700 on either handgun", g.buy(Game.modCode(slot: 1, part: .sight, value: Int(Sight.digital.rawValue)))
                      && p.mods[1].sight == .digital && p.money == before - 700 && Sight.digital.price(on: WeaponDef.def(.heavyPistol)) == 700, "$\(before - p.money)")
                let small = Sight.digital.optic(handgun: true), big = Sight.digital.optic(handgun: false)
                /// A model's bounds, as its file gives them.
                func span(_ name: String) -> [Double] {
                    guard let d = try? Data(contentsOf: AssetPath.root.appendingPathComponent("models/\(name)/\(name).gltf")),
                          let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let a = (j["accessors"] as? [[String: Any]])?.first,
                          let lo = a["min"] as? [Double], let hi = a["max"] as? [Double], lo.count == 3, hi.count == 3 else { return [] }
                    return (0..<3).map { hi[$0] - lo[$0] }
                }
                let smallSpan = span("optic_digital_mini"), bigSpan = span("optic_digital")
                check("its model is three quarters of the rifle's every way, its line of sight too",
                      small?.model == "optic_digital_mini" && abs((small?.height ?? 0) - (big?.height ?? 0) * 0.75) < 1e-5
                      && abs((small?.length ?? 0) - (big?.length ?? 0) * 0.75) < 1e-5 && smallSpan.count == 3 && bigSpan.count == 3
                      && (0..<3).allSatisfy { abs(smallSpan[$0] - bigSpan[$0] * 0.75) < 0.0005 } && abs(smallSpan[0] - Double(small?.length ?? 0)) < 0.0005,
                      "\(smallSpan) against \(bigSpan)")
                let screen = Sight.digitalScreen(handgun: true)
                check("its screen is three quarters as wide and as tall, round its line of sight, and the rifle's is as it was",
                      screen.count == 4 && zip(screen, Sight.digitalScreen).allSatisfy { simd_length($0 - $1 * 0.75) < 1e-6 }
                      && Sight.digitalScreen(handgun: false) == Sight.digitalScreen && abs(screen.map(\.y).reduce(0, +) / 4 - (small?.height ?? 0)) < 0.001)
                let aimed = pistol.aim(with: .digital)
                check("a handgun looks along its line of sight, a moment slower up than with the small red dot",
                      aimed.sight.y == pistol.opticMount!.y + (small?.height ?? 0) && aimed.time > pistol.aim(with: .redDot).time, "\(aimed.sight)")
                // The red dot back on, for the checks after.
                p.mods[1].sight = .redDot
            }
            p.money = 16000
            for part in [GunPart.magazine, .barrel, .stock] {
                for level in 1...3 { g.buy(Game.modCode(slot: 0, part: part, value: level)) }
            }
            check("each part goes to level 3 and no further", p.mods[0].magazine == 3 && p.mods[0].barrel == 3 && p.mods[0].stock == 3
                  && !g.buy(Game.modCode(slot: 0, part: .stock, value: 4)) && abs(hurt(by: p) - plain * 1.2) < 0.01 && p.magazineSize == def.magazine + def.magazine / 2)
            // The recoil kit takes out half the hip kick at level 3; aimed, the pattern is the gun's own.
            do {
                p.recoil = .zero
                p.shotIndex = 0
                p.adsT = 0
                let before = p.recoil
                p.mag[0] = 30
                p.cooldown = 0
                p.drawT = 0
                p.reloadT = 0
                g.weaponLogic(p, cmd: UserCmd(yaw: p.yaw, pitch: p.pitch, fire: true), dt: 1 / 60)
                check("a full recoil kit halves the kick from the hip", abs((p.recoil.y - before.y) - def.kick * 0.5) < 1e-4, "\(p.recoil.y)")
            }
            // Buying another gun leaves the old one on the ground, as it was.
            let worked = p.mods[0]
            let lying = g.worldWeapons.count
            let rounds = p.mag[0]
            p.money = 16000
            check("buying a gun drops the one you had, work and all, and the new one is plain", g.buy(2) && p.primary == .smg && p.mods[0].isPlain
                  && g.worldWeapons.count == lying + 1 && g.worldWeapons.last?.kind == rifle && g.worldWeapons.last?.mods == worked
                  && g.worldWeapons.last?.mag == rounds, "\(g.worldWeapons.count - lying)")
            let hadSidearm = p.sidearm
            check("and so does buying a sidearm", g.buy(4) && p.sidearm == .heavyPistol && g.worldWeapons.count == lying + 2 && g.worldWeapons.last?.kind == hadSidearm
                  && g.worldWeapons.last?.mods.sight == .redDot)
            g.worldWeapons.removeLast(2)
            p.equip(rifle, mag: rounds, reserve: def.reserve, mods: worked)
            p.money = 0
            check("and not without the money", !g.buy(Game.modCode(slot: 1, part: .barrel, value: 1)) && p.mods[1].barrel == 0)
            p.slot = 0
            // Dropped, it keeps what was done to it, for whoever picks it up.
            g.phase = .live
            g.dropCurrentWeapon(p)
            check("dropped, the gun keeps its work and the soldier has none", g.worldWeapons.last?.mods == worked && p.primary == nil && p.mods[0].isPlain)
            mate.primary = nil
            mate.pos = g.worldWeapons.last!.pos
            g.handleWorldWeapons(mate, cmd: UserCmd())
            check("whoever picks it up has it", mate.primary == rifle && mate.mods[0] == worked, "\(mate.mods[0])")
            // Living through the round keeps the gun as it is; dying loses it. (With no money to spend on it as the round
            // starts: a bot would have a launcher or a light put on it.)
            mate.money = 0
            g.endRound(.eliminated(p.team))
            g.startRound()
            check("someone who lives through the round keeps their gun and its work", mate.primary == rifle && mate.mods[0] == worked && mate.mag[0] == mate.magazineSize(of: 0), "\(mate.mag)")
            g.phase = .live
            g.kill(mate, by: enemy, weapon: "test", headshot: false)
            check("someone killed drops it, work and all", g.worldWeapons.contains { $0.kind == rifle && $0.mods == worked } && mate.mods[0].isPlain)
            g.endRound(.eliminated(enemy.team))
            // Bots shop as the round starts, and one buying a Desert Eagle drops its pistol in the spawn (or works
            // on a gun it just bought): with no money, nothing on the ground or in hand can come from this round.
            for s in g.soldiers where s !== p { s.money = 0 }
            g.startRound()
            check("and starts the next round with nothing done to anything", mate.mods.allSatisfy { $0.isPlain } && g.worldWeapons.isEmpty,
                  "\(mate.mods), \(g.worldWeapons.map { "\($0.kind)" })")
            var st = p.netState(outfit: "rook")
            st.mods0 = worked.packed
            st.mods1 = GunMods(packed: 0x1FF).packed
            var w = ByteWriter(kind: .snapshot)
            st.encode(&w, full: false)
            var r = ByteReader(w.data)
            _ = r.header()
            let back = SoldierState(&r, full: false, previous: st)
            check("the work goes to the other players with the gun", GunMods(packed: back.mods0) == worked && back.mods1 == st.mods1 && w.data.count - 6 == st.encodedSize(full: false), "\(w.data.count)")
            var every = GunMods()
            every.sight = .redDot3x
            every.magazine = 3
            every.barrel = 2
            every.stock = 1
            check("and packs into 16 bits and back", GunMods(packed: every.packed) == every)
        }

        // The FN FAL: a 7.62 battle rifle between the automatic rifles and the bolt-action, one shot a pull, and the 6x
        // scope that fits it and nothing else, bought in a match's buy menu and at a royale station.
        do {
            let fal = WeaponDef.fal
            check("the FAL is kind 10, a long gun with a 20-round magazine, one shot a pull", WeaponKind.fal.rawValue == 10 && WeaponDef.def(.fal).kind == .fal
                  && fal.magazine == 20 && !fal.automatic && !fal.isHandgun && fal.model == "fal_rifle")
            check("it fires a shot every 0.17 s at most: slower than the automatic rifles, eight times the bolt-action's rate",
                  fal.interval == 0.17 && fal.interval > WeaponDef.rifle.interval && fal.interval * 7.9 < WeaponDef.marksman.interval,
                  String(format: "%.0f rounds a minute", 60 / fal.interval))
            check("a shot hits harder than the automatic rifles' and softer than the marksman's, here and in a royale",
                  fal.damage > WeaponDef.rifle.damage && fal.damage < WeaponDef.marksman.damage
                  && fal.royale.damage > WeaponDef.rifle.royale.damage && fal.royale.damage < WeaponDef.marksman.royale.damage)
            let g = Game(map: GameMap(id: .saltline))
            g.settings.setBotCount(2, team: .attackers)
            g.settings.setBotCount(2, team: .defenders)
            g.setupTeams(player: CharacterRoster.fallback, name: "Tester")
            g.startMatch()
            for s in g.soldiers { s.brain = nil }
            let p = g.player!, mate = g.soldiers.first { $0.team == p.team && $0 !== p }!, enemy = g.soldiers.first { $0.team != p.team }!
            p.primary = nil
            p.money = 16000
            check("the FAL is in the buy menu, on 9, and comes plain and full", g.buy(9) && p.primary == .fal && p.mag[0] == 20 && p.mods[0].isPlain && p.money == 16000 - fal.price,
                  "\(p.primary.map { "\($0)" } ?? "none") $\(p.money)")
            func hurt(armor: Float, zone: Int = 1, distance: Float = 0, health: Float = 1000) -> Float {
                enemy.alive = true
                enemy.health = health
                enemy.armor = armor
                g.applyDamage(enemy, from: p, weapon: fal, zone: zone, distance: distance, dir: float3(0, 0, 1))
                return health - enemy.health
            }
            let bare = hurt(armor: 0), far = hurt(armor: 0, distance: 100), armoured = hurt(armor: 100)
            check("three body shots kill someone without armour, out past 100 m; two don't", bare * 3 >= 100 && bare * 2 < 100 && far * 3 >= 100, "\(bare), \(far) at 100 m")
            check("four kill someone with armour; three don't", armoured * 4 >= 100 && armoured * 3 < 100, "\(armoured)")
            _ = hurt(armor: 100, zone: 0, distance: 120, health: 100)
            check("a headshot kills outright, through a helmet", enemy.health <= 0)
            enemy.alive = true
            enemy.health = 100
            // Firing: one round a pull, no faster than its interval, and holding the trigger fires only once.
            p.slot = 0
            p.drawT = 0
            p.reloadT = 0
            p.cooldown = 0
            p.mag[0] = 20
            p.triggerHeld = false
            var held = UserCmd(yaw: p.yaw, pitch: p.pitch)
            held.fire = true
            for _ in 0..<60 { g.weaponLogic(p, cmd: held, dt: 1 / 60) }
            check("holding the trigger fires one round", p.mag[0] == 19, "\(p.mag[0])")
            var pulls = 0
            for frame in 0..<60 {
                var c = UserCmd(yaw: p.yaw, pitch: p.pitch)
                c.fire = frame % 2 == 0
                let before = p.mag[0]
                g.weaponLogic(p, cmd: c, dt: 1 / 60)
                if p.mag[0] < before { pulls += 1 }
            }
            check("pulled as fast as a finger can, it fires five or six times a second", pulls >= 5 && pulls <= 6, "\(pulls) in a second")

            // The scope: the FAL's own, on nothing else, and nothing else on the FAL.
            check("the sniper scope is sight 5, 6x, and fits the FAL alone", Sight.sniper.rawValue == 5 && Sight.sniper.magnification == 6
                  && WeaponKind.allCases.filter { Sight.sniper.fits(WeaponDef.def($0)) } == [.fal])
            check("the FAL takes its scope, the digital scope and the 2x and 3x red dots, nothing else",
                  Sight.allCases.filter { $0.fits(fal) } == [.iron, .redDot2x, .redDot3x, .sniper, .digitalScope])
            // The digital scope: the sniper scope's 6x with the digital sight's screen, on the FAL's side mount or in place
            // of the marksman rifle's own scope.
            do {
                let marksman = WeaponDef.marksman
                check("the digital scope is sight 7, a 6x scope, and fits the FAL and the marksman rifle alone",
                      Sight.digitalScope.rawValue == 7 && Sight.digitalScope.magnification == 6 && Sight.digitalScope.isScope
                      && Set(WeaponKind.allCases.filter { Sight.digitalScope.fits(WeaponDef.def($0)) }) == [.fal, .marksman])
                check("it costs $1500 on either, over the sniper scope", Sight.digitalScope.price(on: fal) == 1500
                      && Sight.digitalScope.price(on: marksman) == 1500 && Sight.sniper.price(on: fal) < 1500)
                check("the marksman rifle keeps its own scope or takes the digital one, nothing else",
                      Sight.allCases.filter { $0.fits(marksman) } == [.iron, .digitalScope] && Sight.iron.title(on: marksman) == "ITS OWN SCOPE")
                let scoped = fal.aim(with: .sniper), digital = fal.aim(with: .digitalScope)
                check("on the FAL it aims as the sniper scope does, from its own eyepiece, a moment slower up",
                      digital.zoom == scoped.zoom && digital.spread == scoped.spread && digital.heat == scoped.heat && digital.walk == scoped.walk
                      && digital.eyeRelief == scoped.eyeRelief && digital.sight == WeaponDef.falDigitalScopeEye && digital.time > scoped.time,
                      "\(digital.time) against \(scoped.time)")
                let own = marksman.aim, screen = marksman.aim(with: .digitalScope)
                check("on the marksman rifle it aims as the rifle's own scope, a moment slower up", screen.spread == own.spread
                      && screen.sight == own.sight && screen.zoom == own.zoom && abs(screen.time - own.time - 0.03) < 1e-6)
                check("each gun has its own model of it, in the game's files, where the builder put it",
                      Sight.digitalScope.optic(on: fal)?.model == "optic_sniper_digital" && Sight.digitalScope.optic(on: marksman)?.model == "optic_marksman_digital"
                      && ["optic_sniper_digital", "optic_marksman_digital"].allSatisfy {
                          FileManager.default.fileExists(atPath: AssetPath.root.appendingPathComponent("models/\($0)/\($0).gltf").path)
                      }
                      && fal.opticMount(for: .digitalScope) == WeaponDef.falDigitalScopeMount && marksman.opticMount(for: .digitalScope) == WeaponDef.marksmanDigitalScopeMount)
                let sniper = Soldier(id: 990, name: "Scope", team: .attackers, isPlayer: false)
                sniper.give(.marksman)
                sniper.mods[0].sight = .digitalScope
                sniper.scoped = true
                sniper.adsT = 0
                check("on the marksman rifle its picture comes up at once, as the rifle's own does", sniper.throughScope && sniper.sight == .digitalScope)
                var m = GunMods()
                m.sight = .digitalScope
                m.magazine = 3
                m.barrel = 2
                m.stock = 3
                check("and it packs into a gun's sixteen bits and back with the rest of the work", GunMods(packed: m.packed) == m)
            }
            let scope = Game.modCode(slot: 0, part: .sight, value: Int(Sight.sniper.rawValue))
            p.money = 5000
            check("the gunsmith fits it in the buy zone, for its price", g.buy(scope) && p.mods[0].sight == .sniper && p.sight == .sniper && p.money == 5000 - Sight.sniper.price(on: fal),
                  "$\(p.money)")
            p.scoped = true
            p.adsT = 0.5
            p.heat = 0
            p.vel = .zero
            p.onGround = true
            let rising = p.throughScope
            p.adsT = 1
            check("its picture takes the view once the gun is nearly at the eye", !rising && p.throughScope)
            check("and aimed it is all but pin-point", p.aim.spread < fal.aim.spread * 0.4 && g.currentSpread(p) < 0.0005, String(format: "%.5f", g.currentSpread(p)))
            p.scoped = false
            p.adsT = 0
            mate.give(WeaponDef.teamRifle(mate.team))
            mate.money = 5000
            check("it can't go on another gun", !g.buy(scope, for: mate) && mate.mods[0].sight == .iron)
            // Dropped and picked up, the scope goes with the gun.
            let worked = p.mods[0]
            g.phase = .live
            g.dropCurrentWeapon(p)
            check("dropped, the scope stays on the FAL", g.worldWeapons.last?.kind == .fal && g.worldWeapons.last?.mods.sight == .sniper)
            mate.primary = nil
            mate.pos = g.worldWeapons.last!.pos
            g.handleWorldWeapons(mate, cmd: UserCmd())
            check("and whoever picks it up has it scoped", mate.primary == .fal && mate.mods[0] == worked, "\(mate.mods[0])")
            var all = GunMods()
            all.sight = .sniper
            all.magazine = 3
            all.barrel = 3
            all.stock = 3
            check("a scoped gun's work packs into 16 bits and back, for the network", GunMods(packed: all.packed) == all)
            var ew = ByteWriter(kind: .snapshot)
            NetEvent.lootAdd(index: 77, type: UInt8(LootType.gun.rawValue), gun: UInt8(WeaponKind.fal.rawValue), count: 1, pos: float3(1, 2, 3), mods: all.packed, box: 5).encode(&ew)
            var er = ByteReader(ew.data)
            _ = er.header()
            check("loot put down goes over the network with its work", NetEvent(&er) == .lootAdd(index: 77, type: UInt8(LootType.gun.rawValue), gun: 10, count: 1,
                                                                                                  pos: float3(1, 2, 3), mods: all.packed, box: 5))
            check("the network is a version on from before the FAL", NetProtocol.version > 41)
        }

        // The FAL in a battle royale: on the floors, its scope at a station, and the scope going with the gun.
        do {
            let map = GameMap(id: .timberfall)
            if map.royale == nil { map.royale = RoyaleSim.makeTestLayout(map) }
            let g = Game(map: map)
            g.setupRoyale(player: CharacterRoster.fallback, squads: 4, size: 2, seed: 4)
            let r = g.royale!
            check("FALs lie about with the other guns, with heavy rounds beside them", r.loot.contains { $0.type == .gun && $0.gun == .fal } && AmmoType.of(.fal) == .heavy,
                  "\(r.loot.filter { $0.type == .gun && $0.gun == .fal }.count) of \(r.loot.filter { $0.type == .gun }.count) guns")
            for s in g.soldiers where s.kit.aboard { g.leaveShip(s, r) }
            r.phase = .live
            for s in g.soldiers { s.brain = nil }
            let p = g.player!
            let st = r.stations[0]
            let face = float3(sin(st.yaw), 0, cos(st.yaw))
            p.pos = st.pos + face * 1.5
            p.pos.y = g.world.groundHeight(at: p.pos + float3(0, 2, 0))
            p.vel = .zero
            p.kit.downed = false
            p.alive = true
            p.money = 5000
            check("at a station, no scope is offered to someone without a FAL", g.royaleCanBuy(p) && !g.royaleShop(for: p).contains { $0.item == .falScope })
            p.equip(.fal, mag: 20, reserve: 0)
            let row = g.royaleShop(for: p).first { $0.item == .falScope }
            check("with a FAL it is: code 51, $1200", row != nil && row!.available && row!.code == 51 && row!.price == Sight.sniper.price(on: WeaponDef.fal))
            check("bought, it goes on the FAL", g.buy(RoyaleShopItem.falScope.rawValue) && p.mods[0].sight == .sniper && p.money == 5000 - 1200, "$\(p.money)")
            check("and isn't sold twice", !g.buy(RoyaleShopItem.falScope.rawValue) && p.money == 3800 && g.royaleShop(for: p).first { $0.item == .falScope }?.available == false)
            p.mods[0].sight = .digitalScope
            check("nor over the digital scope", !g.buy(RoyaleShopItem.falScope.rawValue) && p.mods[0].sight == .digitalScope && p.money == 3800
                  && g.royaleShop(for: p).first { $0.item == .falScope }?.available == false)
            p.mods[0].sight = .sniper
            // Swapped for another gun off the floor, the scoped FAL goes down scoped, and comes back up scoped.
            let feet = p.pos + float3(0, 0.05, 0)
            r.addLoot(LootItem(type: .gun, gun: .carbine, pos: feet))
            p.pitch = -1.3
            p.useWasHeld = false
            _ = g.royaleUse(p)
            let down = r.loot.lastIndex { $0.type == .gun && $0.gun == .fal && !$0.taken }
            check("swapped for a carbine, the FAL lies there with its scope", p.primary == .carbine && down.map { r.loot[$0].mods.sight == .sniper } == true && p.mods[0].isPlain)
            _ = g.royaleUse(p)
            check("and picked up again, it is scoped still", p.primary == .fal && p.mods[0].sight == .sniper && p.mag[0] == 20)
            // Fallen, the one carrying it leaves it scoped.
            let other = g.soldiers.first { !$0.isPlayer && $0.squad != p.squad }!
            var scoped = GunMods()
            scoped.sight = .sniper
            other.equip(.fal, mag: 20, reserve: 0, mods: scoped)
            let before = r.loot.count
            g.kill(other, by: p, weapon: "test", headshot: false)
            check("someone killed with one drops it scoped", r.loot[before...].contains { $0.type == .gun && $0.gun == .fal && $0.mods.sight == .sniper })
            // Bots with a FAL and the money go for the scope; without either, they don't.
            let bot = g.soldiers.first { !$0.isPlayer && $0.squad == p.squad && $0.alive }!
            bot.brain = BotBrain(soldier: bot)
            bot.pos = st.pos + face * 30
            bot.equip(.fal, mag: 20, reserve: 0)
            bot.money = 2000
            let trip = bot.brain!.shoppingTrip(g, bot.brain!.royaleMind)
            check("a bot carrying a FAL with money to spare goes to a station for its scope", trip?.code == RoyaleShopItem.falScope.rawValue)
            bot.money = 900
            check("but not without the money", bot.brain!.shoppingTrip(g, bot.brain!.royaleMind)?.code != RoyaleShopItem.falScope.rawValue)
        }

        // The .50 (`FiftyCal.swift`): one hit kills anyone on foot, twelve rounds a gun and never any more, and they are
        // loaded a round at a time.
        do {
            let fifty = WeaponDef.fifty
            check("the .50 is kind 11, a scoped bolt-action: five in it and seven to load, its own model",
                  WeaponKind.fifty.rawValue == 11 && WeaponDef.def(.fifty).kind == .fifty && fifty.magazine == 5 && fifty.reserve == 7 && FiftyCal.rounds == 12
                  && !fifty.automatic && !fifty.isHandgun && fifty.hasScope && fifty.model == "fifty_cal" && WeaponKind.allCases.filter { $0.ownRounds } == [.fifty])
            check("250 a hit and 500 to the head, here and in a royale", fifty.damage == 250 && fifty.damage * fifty.headMultiplier == 500
                  && fifty.royale.damage * fifty.royale.head == 500)
            check("a mech takes 350 a hit, far more than small arms' share of any bullet", FiftyCal.vsMech == 350
                  && FiftyCal.vsMech > WeaponDef.marksman.damage * Mech.smallArms * 3)
            let g = Game(map: GameMap(id: .saltline))
            g.settings.setBotCount(2, team: .attackers)
            g.settings.setBotCount(2, team: .defenders)
            g.setupTeams(player: CharacterRoster.fallback, name: "Tester")
            g.startMatch()
            for s in g.soldiers { s.brain = nil }
            let p = g.player!, mate = g.soldiers.first { $0.team == p.team && $0 !== p }!, enemy = g.soldiers.first { $0.team != p.team }!
            p.primary = nil
            p.money = 16000
            check("it is in the buy menu as 11, at $6500, with its twelve rounds", g.buy(11) && p.primary == .fifty && p.mag[0] == 5 && p.reserve[0] == 7
                  && p.money == 16000 - 6500 && fifty.price == 6500, "\(p.primary.map { "\($0)" } ?? "none") \(p.mag[0])/\(p.reserve[0]) $\(p.money)")
            check("and isn't sold again to someone carrying one: no more rounds that way", !g.buy(11) && p.money == 16000 - 6500)
            func hurt(zone: Int, distance: Float, health: Float = 100, armor: Float = 100) {
                enemy.alive = true
                enemy.health = health
                enemy.armor = armor
                g.applyDamage(enemy, from: p, weapon: fifty, zone: zone, distance: distance, dir: float3(0, 0, 1))
            }
            let kills = [(1, 0), (1, 300), (2, 300), (0, 300)].map { (zone: Int, d: Float) -> Bool in
                hurt(zone: zone, distance: d)
                return enemy.health <= 0
            }
            check("one hit kills through kevlar: to the body, at 300 m, in the legs there, and to the head", kills == [true, true, true, true], "\(kills)")
            // Someone in the anti-mech suit has its own numbers.
            enemy.kit.suit = true
            enemy.suitGuns.shield = Suit.shieldMax
            hurt(zone: 1, distance: 0, armor: 0)
            let suitBody = (enemy.health, enemy.suitGuns.shield)
            enemy.suitGuns.shield = Suit.shieldMax
            hurt(zone: 0, distance: 0, armor: 0)
            let suitHead = enemy.health
            enemy.kit.suit = false
            check("someone in the anti-mech suit lives through a body shot, on 50 with its shield gone, but not one to the head",
                  abs(suitBody.0 - 50) < 0.01 && suitBody.1 == 0 && suitHead <= 0, "\(suitBody.0) left, shield \(suitBody.1); \(suitHead) after the head")
            enemy.alive = true
            enemy.health = 100
            // Firing: a shot, then the bolt worked before the next.
            p.slot = 0
            p.drawT = 0
            p.reloadT = 0
            p.cooldown = 0
            p.mag[0] = 5
            p.reserve[0] = 7
            p.triggerHeld = false
            let idle = UserCmd(yaw: p.yaw, pitch: p.pitch)
            var pull = idle
            pull.fire = true
            var reload = idle
            reload.reload = true
            var pulls = 0
            for frame in 0..<120 {
                let before = p.mag[0]
                g.weaponLogic(p, cmd: frame % 2 == 0 ? pull : idle, dt: 1 / 60)
                if p.mag[0] < before { pulls += 1 }
            }
            check("pulled as fast as a finger can, two shots in two seconds: the bolt is worked between", pulls == 2 && fifty.interval == 1.6, "\(pulls)")
            // Loading: a round at a time, from what it has left.
            p.mag[0] = 1
            p.reserve[0] = 6
            p.cooldown = 0
            g.weaponLogic(p, cmd: reload, dt: 1 / 60)
            let length = p.reloadT
            var seen = [p.mag[0]], t: Float = 0
            while p.reloadT > 0 && t < 10 {
                g.weaponLogic(p, cmd: idle, dt: 1 / 60)
                t += 1 / 60
                if p.mag[0] != seen.last! { seen.append(p.mag[0]) }
            }
            check("it loads a round at a time: four into the one left, in 4.1 s, and has two left to load",
                  seen == [1, 2, 3, 4, 5] && p.mag[0] == 5 && p.reserve[0] == 2 && abs(length - FiftyCal.reloadTime(p, rounds: 4)) < 0.02
                  && abs(FiftyCal.open + 4 * FiftyCal.perRound + FiftyCal.close - 4.1) < 0.001,
                  "\(seen), \(p.mag[0])/\(p.reserve[0]), \(length) s")
            check("full, there is nothing to load", { g.weaponLogic(p, cmd: reload, dt: 1 / 60); return p.reloadT == 0 }())
            // A pull of the trigger partway stops it: the rounds in stay in, and it fires.
            p.mag[0] = 1
            p.reserve[0] = 6
            g.weaponLogic(p, cmd: reload, dt: 1 / 60)
            t = 0
            while p.mag[0] < 2 && t < 5 {
                g.weaponLogic(p, cmd: idle, dt: 1 / 60)
                t += 1 / 60
            }
            g.weaponLogic(p, cmd: pull, dt: 1 / 60)
            let stopped = p.reloadT
            t = 0
            while p.reloadT > 0 && t < 2 {
                g.weaponLogic(p, cmd: pull, dt: 1 / 60)
                t += 1 / 60
            }
            let afterStop = [p.mag[0], p.reserve[0]]
            g.weaponLogic(p, cmd: idle, dt: 1 / 60)
            g.weaponLogic(p, cmd: pull, dt: 1 / 60)
            check("a pull of the trigger partway stops the loading: the bolt runs home, the round loaded stays, and the next pull fires",
                  abs(stopped - FiftyCal.timing(p).close) < 0.001 && afterStop == [2, 5] && p.mag[0] == 1 && p.reserve[0] == 5,
                  "\(stopped) s to go, \(afterStop), then \(p.mag[0])/\(p.reserve[0])")
            // Kept through a round, dropped and picked up: always just what is left.
            p.mag[0] = 2
            p.reserve[0] = 3
            p.resetForRound(at: p.pos, facing: p.yaw)
            check("living through a round, it keeps what is left: nothing tops it up", p.primary == .fifty && p.mag[0] == 2 && p.reserve[0] == 3, "\(p.mag[0])/\(p.reserve[0])")
            g.phase = .live
            p.slot = 0
            _ = g.dropCurrentWeapon(p)
            let lying = g.worldWeapons.last
            check("dropped, its rounds stay in it", lying?.kind == .fifty && lying?.mag == 2 && lying?.reserve == 3)
            mate.primary = nil
            mate.pos = lying!.pos
            g.handleWorldWeapons(mate, cmd: UserCmd())
            check("and whoever picks it up has just those", mate.primary == .fifty && mate.mag[0] == 2 && mate.reserve[0] == 3, "\(mate.mag[0])/\(mate.reserve[0])")
            mate.money = 9000
            check("the gunsmith won't give it a bigger magazine, and no sight goes on it but its own scope",
                  g.gunsmithOffer(mate, slot: 0, part: .magazine, value: 1).refusal != nil && Sight.allCases.filter { $0.fits(fifty) } == [.iron])
            // In a territory match it is the sniper's third gun, and its rounds don't grow or come back.
            check("in a territory match its rounds stay twelve, upgraded or not", (0...4).allSatisfy { Game.magazine(of: .fifty, level: $0) == 5 && Game.reserve(of: .fifty, level: $0) == 7 })
            // Over the network, a .50 put down in a royale carries its rounds in its count.
            var ew = ByteWriter(kind: .snapshot)
            let packed = FiftyCal.lootCount(mag: 5, reserve: 7)
            NetEvent.lootAdd(index: 9, type: UInt8(LootType.gun.rawValue), gun: 11, count: UInt16(packed), pos: float3(1, 2, 3), mods: 0, box: -1).encode(&ew)
            var er = ByteReader(ew.data)
            _ = er.header()
            let full = FiftyCal.rounds(fromLoot: packed), fresh = FiftyCal.rounds(fromLoot: 1), empty = FiftyCal.rounds(fromLoot: FiftyCal.lootCount(mag: 0, reserve: 0))
            check("a .50 lying in a royale keeps its rounds in its count, and that goes over the network",
                  NetEvent(&er) == .lootAdd(index: 9, type: UInt8(LootType.gun.rawValue), gun: 11, count: 1507, pos: float3(1, 2, 3), mods: 0, box: -1)
                  && full.mag == 5 && full.reserve == 7 && fresh.mag == 5 && fresh.reserve == 7 && empty.mag == 0 && empty.reserve == 0)
            check("the network is a version on from before the .50", NetProtocol.version > 63)
        }

        // The .50 in a battle royale: rare on the floors with nothing beside it, no rounds at a station, its rounds going
        // with it wherever it goes, and a hit that kills outright.
        do {
            let map = GameMap(id: .timberfall)
            if map.royale == nil { map.royale = RoyaleSim.makeTestLayout(map) }
            let g = Game(map: map)
            g.setupRoyale(player: CharacterRoster.fallback, squads: 4, size: 2, seed: 4)
            let r = g.royale!
            let fifties = r.loot.filter { $0.type == .gun && $0.gun == .fifty }
            let marksmen = r.loot.filter { $0.type == .gun && $0.gun == .marksman }.count, guns = r.loot.filter { $0.type == .gun }.count
            let boxes = r.loot.filter { $0.type == .marksmanAmmo }
            check("a .50 lies about here and there, in place of one marksman rifle in four (the second, the sixth...), and no rounds lie beside it",
                  !fifties.isEmpty && fifties.count < marksmen && fifties.allSatisfy { f in f.count < FiftyCal.lootMark && !boxes.contains { length($0.pos - f.pos) < 1.2 } },
                  "\(fifties.count) .50s, \(marksmen) M62s, \(guns) guns")
            for s in g.soldiers where s.kit.aboard { g.leaveShip(s, r) }
            r.phase = .live
            for s in g.soldiers { s.brain = nil }
            let p = g.player!
            let st = r.stations[0]
            let face = float3(sin(st.yaw), 0, cos(st.yaw))
            p.pos = st.pos + face * 1.5
            p.pos.y = g.world.groundHeight(at: p.pos + float3(0, 2, 0))
            p.vel = .zero
            p.kit.downed = false
            p.alive = true
            p.money = 5000
            let marksmanRounds = AmmoType.marksman.rawValue
            p.kit.ammo[marksmanRounds] = 24
            p.equip(.carbine, mag: 30, reserve: 0)
            // Picked up as it was left: two in it and three to load.
            let feet = p.pos + float3(0, 0.05, 0)
            r.addLoot(LootItem(type: .gun, gun: .fifty, count: FiftyCal.lootCount(mag: 2, reserve: 3), pos: feet))
            p.pitch = -1.3
            p.useWasHeld = false
            _ = g.royaleUse(p)
            check("picked up, a .50 has what was left in it", p.primary == .fifty && p.mag[0] == 2 && p.reserve[0] == 3, "\(p.mag[0])/\(p.reserve[0])")
            if let carbine = r.loot.lastIndex(where: { $0.type == .gun && $0.gun == .carbine && !$0.taken }) { r.loot[carbine].taken = true }
            p.slot = 0
            p.drawT = 0
            for _ in 0..<30 { g.update(dt: 1 / 60, playerCmd: UserCmd(yaw: p.yaw, pitch: p.pitch)) }
            check("marksman rounds carried don't become its spares", p.mag[0] == 2 && p.reserve[0] == 3 && p.kit.ammo[marksmanRounds] == 24,
                  "\(p.mag[0])/\(p.reserve[0]), \(p.kit.ammo[marksmanRounds]) carried")
            p.drawT = 0
            var reload = UserCmd(yaw: p.yaw, pitch: p.pitch)
            reload.reload = true
            g.update(dt: 1 / 60, playerCmd: reload)
            for _ in 0..<400 { g.update(dt: 1 / 60, playerCmd: UserCmd(yaw: p.yaw, pitch: p.pitch)) }
            check("loaded, it takes its own three and nothing carried", p.mag[0] == 5 && p.reserve[0] == 0 && p.kit.ammo[marksmanRounds] == 24,
                  "\(p.mag[0])/\(p.reserve[0]), \(p.kit.ammo[marksmanRounds]) carried")
            let row = g.royaleShop(for: p).first { $0.item == .ammo }
            p.money = 5000
            check("at a station no rounds are sold for it", g.royaleCanBuy(p) && row?.available == false && !g.buy(RoyaleShopItem.ammo.rawValue)
                  && p.money == 5000 && p.reserve[0] == 0 && p.kit.ammo[marksmanRounds] == 24)
            // Swapped for another gun, it goes down with its rounds, and comes back up with them.
            p.mag[0] = 3
            p.reserve[0] = 1
            r.addLoot(LootItem(type: .gun, gun: .carbine, pos: feet))
            p.useWasHeld = false
            _ = g.royaleUse(p)
            let down = r.loot.lastIndex { $0.type == .gun && $0.gun == .fifty && !$0.taken }
            let left = down.map { FiftyCal.rounds(fromLoot: r.loot[$0].count) }
            check("swapped for a carbine, the .50 lies there with its rounds, and none of them go into the pack",
                  p.primary == .carbine && left?.mag == 3 && left?.reserve == 1 && p.kit.ammo[marksmanRounds] == 24, "\(left.map { "\($0.mag)/\($0.reserve)" } ?? "none")")
            _ = g.royaleUse(p)
            check("and picked up again, it has them still", p.primary == .fifty && p.mag[0] == 3 && p.reserve[0] == 1, "\(p.mag[0])/\(p.reserve[0])")
            // The fallen leave it with what was in it.
            let other = g.soldiers.first { !$0.isPlayer && $0.squad != p.squad }!
            other.equip(.fifty, mag: 1, reserve: 4)
            let before = r.loot.count
            g.kill(other, by: p, weapon: "test", headshot: false)
            check("someone killed with one leaves it with what was in it", r.loot[before...].contains {
                $0.type == .gun && $0.gun == .fifty && FiftyCal.rounds(fromLoot: $0.count).mag == 1 && FiftyCal.rounds(fromLoot: $0.count).reserve == 4 })
            // A hit kills outright through a full shield, squadmates up or not; an M62's doesn't.
            let foes = g.soldiers.filter { !$0.isPlayer && $0.squad != p.squad && $0.squad != other.squad }
            check("two others to shoot", foes.count >= 2, "\(foes.count)")
            for f in foes.prefix(2) where foes.count >= 2 {
                f.alive = true
                f.health = 100
                f.kit.downed = false
                f.kit.plate = 3
                f.kit.shield = f.kit.maxShield
            }
            if foes.count >= 2 {
                g.applyDamage(foes[1], from: p, weapon: WeaponDef.marksman, zone: 1, distance: 150, dir: float3(0, 0, 1))
                g.applyDamage(foes[0], from: p, weapon: WeaponDef.fifty, zone: 2, distance: 150, dir: float3(0, 0, 1))
                let matesUp = g.soldiers.contains { $0.squad == foes[0].squad && $0 !== foes[0] && $0.alive }
                check("a .50 in the legs at 150 m kills through a full shield outright, squadmates up: no knock, and the feed names it",
                      !foes[0].alive && !foes[0].kit.downed && matesUp && g.killFeed.last?.weapon == WeaponDef.fifty.name,
                      "alive \(foes[0].alive) downed \(foes[0].kit.downed) mates up \(matesUp) feed \(g.killFeed.last?.weapon ?? "none")")
                check("an M62 to the body doesn't", foes[1].alive && !foes[1].kit.downed, "\(foes[1].health) health, shield \(foes[1].kit.shield)")
                // The dead in a zombies match (a royale underneath) take its plain damage: 250, and 500 to the head.
                let dead = foes[1]
                dead.zombie = ZombieTraits(kind: .brute)
                dead.kit.shield = 0
                dead.health = 420
                g.applyDamage(dead, from: p, weapon: WeaponDef.fifty, zone: 1, distance: 0, dir: float3(0, 0, 1))
                let body = dead.health
                dead.health = 600
                g.applyDamage(dead, from: p, weapon: WeaponDef.fifty, zone: 0, distance: 0, dir: float3(0, 0, 1))
                let head = 600 - dead.health
                dead.zombie = nil
                check("the dead in a zombies match take its plain damage: 250 off a brute's 420 to the body, 500 to the head",
                      abs(body - 170) < 0.01 && abs(head - 500) < 0.01 && dead.alive, "\(420 - body), \(head)")
            }
        }

        // Bots don't see through leaves: a big oak between two soldiers hides one from the other, though a bullet
        // would go through, and they see each other again with it gone.
        do {
            let world = World()
            check("nothing in the way: seen", world.canSee(float3(0, 1.6, 0), float3(40, 1.6, 0)))
            world.foliage.addTree(.liveOak, at: float3(20, 0, 0), scale: 0.7)
            check("a live oak's crown hides someone standing behind it", !world.canSee(float3(0, 6, 0), float3(40, 6, 0)) && world.lineOfSight(float3(0, 6, 0), float3(40, 6, 0)))
            check("but not someone in the clear beside it", world.canSee(float3(0, 1.6, 12), float3(40, 1.6, 12)))
            world.foliage.addTree(.bush, at: float3(10, 0, 30), scale: 0.8)
            check("a bush hides someone crouched behind it", !world.canSee(float3(0, 1.0, 30), float3(20, 1.0, 30)))
            check("but not someone standing tall over it, seen from high up", world.canSee(float3(0, 4, 30), float3(20, 3.5, 30)))
            check("the edge of a crown is seen through", world.canSee(float3(0, 6, 7.4), float3(40, 6, 7.4)), "cover \(world.foliage.cover(float3(0, 6, 7.4), float3(40, 6, 7.4)))")
        }

        // A career: levels, packs and the finishes out of them -------------------------------------------
        do {
            check("each level takes fifty more than the last: 100, 150, 200, and level 5 is 700 in all",
                  Career.experience(for: 1) == 0 && Career.experience(for: 2) == 100 && Career.experience(for: 3) == 250 && Career.experience(for: 5) == 700)
            var c = Career()
            check("everyone starts at level 1 with nothing", c.level == 1 && c.packsWaiting == 0 && c.owned.isEmpty && c.progress.into == 0 && c.progress.of == 100)
            let first = c.add(260)
            check("experience reaches levels, and every level brings a common pack", c.level == 3 && first.reached == [2, 3] && first.packs == 2 && first.golds == 0 && !first.top
                  && c.progress.into == 10 && c.progress.of == 200 && c.packsEarned(.common) == 2 && c.packsEarned(.gold) == 0 && c.nextGoldLevel == 10, "\(first.reached)")
            var fresh = Career()
            check("no pack can be opened before one is earned", fresh.openPack() == nil && c.openPack(.gold) == nil)
            let fifth = c.add(440)
            check("two more levels, two more packs", c.level == 5 && fifth.reached == [4, 5] && fifth.packs == 2 && c.packsWaiting == 4)
            let got = c.openPack { _ in 0 }
            check("a pack has one finish in it, for one gun", got?.rarity == .common && c.owned == [got?.id ?? 0] && c.packsWaiting == 3, got?.title ?? "nothing")
            let other = WeaponSkin.all.first { $0.kind != got?.kind }!
            check("a finish goes only on the gun it is for, and only if they have it", got != nil && c.equip(got!.id, on: got!.kind) && c.equipped[got!.kind.rawValue] == got!.id
                  && !c.equip(got!.id, on: other.kind) && !c.equip(other.id, on: other.kind) && c.equip(0, on: got!.kind) && c.equipped.allSatisfy { $0 == 0 })
            c.equip(got!.id, on: got!.kind)
            check("every finish is made for every gun and the knife: seven camouflages and gold", WeaponSkin.guns.count == 8 && WeaponSkin.all.count == 72
                  && Set(WeaponSkin.all.map(\.id)).count == 72 && WeaponSkin.lockerList.last == WeaponSkin.knifeKind
                  && WeaponSkin.skins(for: WeaponSkin.knifeKind).first?.title == "WOODLAND KNIFE"
                  && WeaponSkin.lockerList.allSatisfy { kind in
                      let its = WeaponSkin.skins(for: kind)
                      return its.count == 8 && its.filter { $0.rarity == .gold }.count == 1 && Set(its.map(\.name)).count == 8
                  } && WeaponSkin.all.allSatisfy { WeaponSkin.skin($0.id) == $0 } && WeaponSkin.skin(0) == nil && WeaponSkin.skin(73) == nil)
            // Gold packs, and the top.
            let tenth = c.add(Career.experience(for: 10) - c.xp)
            check("level 10 brings a gold pack as well", c.level == 10 && tenth.golds == 1 && tenth.packs == 5 && c.packsWaiting(.gold) == 1 && c.nextGoldLevel == 20)
            let gold = c.openPack(.gold) { _ in 0 }
            check("a gold pack has a gold gun in it", gold?.rarity == .gold && gold?.name == "Gold" && c.packsWaiting(.gold) == 0 && c.openPack(.gold) == nil, gold?.title ?? "nothing")
            let nearly = c.add(Career.experience(for: 100) - 1 - c.xp)
            check("level 99 is as far as a time through goes, with gold at 20, 50 and 75 on the way", c.level == 99 && !nearly.top && nearly.golds == 3 && c.stars == 0 && !c.veteran
                  && c.packsWaiting(.gold) == 3 && c.nextGoldLevel == 100 && Career.experience(for: 100) == 252_450, "level \(c.level)")
            var opened = 0
            while c.openPack() != nil { opened += 1 }
            check("there is a common pack for every common finish and no more", opened == 62 && c.ownedCount(.common) == 63 && c.packsWaiting(.common) == 0 && !c.commonsLeft, "\(opened) more opened")
            let top = c.add(1 + 30)
            check("level 100 gives a star and a gold pack, and starts them again at level 1", top.top && top.reached.last == 100 && top.golds == 1 && c.stars == 1 && c.veteran && c.level == 1
                  && c.xp == 30 && c.packsWaiting(.gold) == 4)
            let first8 = CharacterRoster.all[0].id, second8 = CharacterRoster.all[1].id
            var none = Career()
            check("the bandana goes to one character of their choosing, once", !none.giveBandana(to: first8) && c.bandanasToGive == 1 && !c.giveBandana(to: "nobody") && c.giveBandana(to: first8)
                  && c.bandanasToGive == 0 && !c.giveBandana(to: second8) && c.bandanas == [first8] && Career.wears(c.bandanaMask, character: first8) && !Career.wears(c.bandanaMask, character: second8))
            check("levels take twice as long after that", c.progress.of == 200 && Career.experience(for: 5, stars: 1) == 1400 && Career.experience(for: 5, stars: 3) == 1400)
            check("a level and stars go to other players as one number", Career.level(of: c.rank) == 1 && Career.stars(of: c.rank) == 1 && Career.label(c.rank).hasPrefix("LV 1 ")
                  && Career.label(Career().rank) == "LV 1")
            _ = c.add(Career.experience(for: 100, stars: 1))
            while c.openPack(.gold) != nil {}
            check("a second time at level 100 is a bandana for another character", c.bandanasToGive == 1 && !c.giveBandana(to: first8) && c.giveBandana(to: second8) && c.bandanas.count == 2
                  && Career.wears(c.bandanaMask, character: second8))
            check("twice through and every gun and the knife is gold", c.stars == 2 && c.ownedCount(.gold) == 9 && c.nextGoldLevel == nil && Set(c.owned).count == 72)

            // Kept on this Mac, in a file of its own.
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("strike-career-test-\(ProcessInfo.processInfo.processIdentifier).json")
            defer { try? FileManager.default.removeItem(at: file) }
            check("with nothing saved it is a new career", Career.load(from: file) == Career())
            c.save(to: file)
            check("a career comes back as it was saved", Career.load(from: file) == c)
            var cheat = Career()
            cheat.xp = 120
            cheat.owned = [1, 1, 99, 2, 8]
            cheat.bandanas = [CharacterRoster.all[0].id]
            cheat.equipped[WeaponKind.rifle.rawValue] = 1
            cheat.equipped[WeaponKind.carbine.rawValue] = 9
            cheat.save(to: file)
            let cleaned = Career.load(from: file)
            check("one saved with finishes its level hasn't earned loses them", cleaned.xp == 120 && cleaned.bandanas.isEmpty && cleaned.owned == [1] && cleaned.equipped[WeaponKind.rifle.rawValue] == 1
                  && cleaned.equipped[WeaponKind.carbine.rawValue] == 0, "\(cleaned.owned)")
            try? Data(#"{"xp":5000,"owned":[1,2],"equipped":[0,1,0,2,0,0,0,0]}"#.utf8).write(to: file)
            check("a career from before these rules starts again", Career.load(from: file) == Career())
            try? Data("not a career".utf8).write(to: file)
            check("a damaged file is a new career, not a crash", Career.load(from: file) == Career())

            // On the guns themselves.
            let plain = renderer.models.model("ak_rifle"), painted = renderer.models.model("ak_rifle", skin: "woodland")
            check("a finish is other pictures on the same model", painted.vertexBuffer === plain.vertexBuffer && painted.indexBuffer === plain.indexBuffer
                  && painted.submeshes.count == plain.submeshes.count && painted.submeshes[0].material.albedo !== plain.submeshes[0].material.albedo
                  && painted.submeshes[0].material.normal === plain.submeshes[0].material.normal)
            check("a finish there are no pictures for is the gun as it comes", renderer.models.model("ak_rifle", skin: "nothing") === plain)
            let shown = Presenter(game: game, renderer: renderer, staticItems: [])
            check("every finish has its pictures", WeaponSkin.all.allSatisfy { skin in
                skin.kind == WeaponSkin.knifeKind ? renderer.models.model(Knife.model, skin: skin.folder) !== renderer.models.model(Knife.model)
                                                   : shown.weaponModel(skin.kind, skin: skin.id) !== shown.weaponModel(skin.kind, skin: 0)
            })
            do {
                let holder = Soldier(id: 900, name: "Edge", team: .attackers, isPlayer: false)
                let plainKnife = shown.knifeModel(holder)
                holder.weaponSkins[WeaponSkin.knifeKind.rawValue] = WeaponSkin.skins(for: WeaponSkin.knifeKind).last!.id
                check("the knife in hand is in the finish put on it", plainKnife === renderer.models.model(Knife.model)
                      && shown.knifeModel(holder) === renderer.models.model(Knife.model, skin: "gold"))
            }
            check("a finish for another gun is not put on this one", shown.weaponModel(.carbine, skin: 1) === shown.weaponModel(.carbine, skin: 0))
            check("only real finishes get through", Game.cleanSkins([9, 1, 1, 9]) == [0, 1, 0, 9] + [UInt8](repeating: 0, count: WeaponKind.allCases.count - 4))

            // In a match: the player's soldier carries their finishes, and what they do earns experience.
            var seen: [CareerReason] = []
            let g = Game(map: GameMap(id: .saltline))
            g.settings.setBotCount(2, team: .attackers)
            g.settings.setBotCount(3, team: .defenders)
            g.onCareer = { seen.append($0) }
            g.playerSkins[WeaponKind.rifle.rawValue] = 1
            g.playerSkins[WeaponKind.heavyPistol.rawValue] = 55
            g.playerStars = 1
            g.playerBandanas = Career.mask(of: [CharacterRoster.fallback.id])
            g.setupTeams(player: CharacterRoster.fallback, name: "Tester")
            g.startMatch()
            for s in g.soldiers { s.brain = nil }
            g.phase = .live
            let p = g.player!
            check("the player's soldier is given their finishes, and bots none", p.weaponSkins[WeaponKind.rifle.rawValue] == 1 && p.weaponSkins[WeaponKind.heavyPistol.rawValue] == 55
                  && g.soldiers.filter { !$0.isPlayer }.allSatisfy { $0.weaponSkins.allSatisfy { $0 == 0 } })
            let enemy = g.soldiers.first { $0.team != p.team }!, mate = g.soldiers.first { $0.team == p.team && $0 !== p }!
            // What level 100 gives: the bandana's wearer reloads a little faster, and everyone hears of a new one.
            check("the player's soldier is told which characters wear their bandana", Career.wears(p.bandanas, character: CharacterRoster.fallback.id) && mate.bandanas == 0)
            check("someone who has reached level 100 reloads in nine tenths of the time, and nobody else does", p.veteran && abs(p.reloadTime - p.weapon.reloadTime * 0.9) < 0.0001
                  && !mate.veteran && mate.reloadTime == mate.weapon.reloadTime)
            p.mag[p.slot] = 1
            g.startReload(p)
            check("and their reload is timed so", abs(p.reloadT - p.weapon.reloadTime * 0.9) < 0.0001, "\(p.reloadT)")
            p.reloadT = 0
            var told: [NetEvent] = [], toldLocal = 0
            g.onNetEvent = { told.append($0) }
            g.onTopReached = { _ in toldLocal += 1 }
            g.reachedTop(mate, stars: 1)
            check("reaching level 100 in a match is told to everyone, and the bandana goes on", mate.veteran && toldLocal == 1 && told.contains(.topReached(soldier: UInt8(mate.id), stars: 1)))
            g.onNetEvent = nil
            mate.stars = 0
            g.kill(enemy, by: p, weapon: "test", headshot: true)
            check("a kill earns experience, and a headshot more", seen == [.kill, .headshot], "\(seen)")
            g.kill(mate, by: p, weapon: "test", headshot: false)
            let another = g.soldiers.first { $0.team != p.team && $0.alive }!
            g.kill(another, by: mate, weapon: "test", headshot: false)
            check("killing a teammate earns nothing, and nor does someone else's kill", seen.count == 2, "\(seen)")
            seen.removeAll()
            g.scores = [0, 0]
            g.endRound(.eliminated(p.team))
            check("winning a round earns experience", seen == [.roundWon], "\(seen)")
            seen.removeAll()
            g.scores[p.team.rawValue] = g.pointsToWin - 1
            g.phase = .live
            g.endRound(.eliminated(p.team))
            check("and winning the match, on top of having played it", Set(seen) == [.roundWon, .matchPlayed, .matchWon] && g.matchOver, "\(seen)")
            // The underdog bonus, where the host has it on: three rounds lost in a row, and the losers have the most
            // money there is for the next one.
            let u = Game(map: GameMap(id: .saltline))
            u.settings.setBotCount(2, team: .attackers)
            u.settings.setBotCount(2, team: .defenders)
            u.settings.underdogBonus = true
            u.settings.pointsToWin = 30
            u.setupTeams(player: CharacterRoster.fallback, name: "Tester")
            u.startMatch()
            for s in u.soldiers { s.brain = nil }
            let me = u.player!, losers = me.team, winners = me.team.other
            func lose(_ team: Team) {
                u.phase = .live
                u.endRound(.eliminated(team.other))
                u.startRound()
            }
            lose(losers)
            lose(losers)
            check("two rounds lost in a row bring nothing yet", u.underdogTeam == nil && me.bank == nil && me.money < Game.maxMoney)
            lose(losers)
            let put = me.bank ?? -1
            check("the third brings the most money there is, to everyone on the team, for the round", u.underdogTeam == losers && me.money == Game.maxMoney && u.soldiers.filter { $0.team == losers }.allSatisfy { $0.bank != nil && $0.money > Game.maxMoney - 9000 }
                  && u.soldiers.filter { $0.team == winners }.allSatisfy { $0.bank == nil && $0.money < Game.maxMoney }, "$\(me.money), their own $\(put) put by")
            me.money -= 5000
            u.pay(me, 300, .kill)
            check("what they earn that round goes to their own money", me.bank == put + 300 && me.money == Game.maxMoney - 5000)
            lose(losers)
            check("when it ends their own money is back, with that round's pay", me.bank == nil && u.underdogTeam == nil && me.money == put + 300 + Game.roundLossReward(streak: 4), "$\(me.money)")
            lose(losers)
            check("and it takes three more in a row to have it again", u.underdogTeam == nil && u.underdogLosses[losers.rawValue] == 2)
            lose(winners)
            lose(losers)
            lose(losers)
            check("a round won in between starts the count again", u.underdogTeam == nil && u.underdogLosses[losers.rawValue] == 2)
            lose(losers)
            check("three in a row after that brings it back", u.underdogTeam == losers && me.money == Game.maxMoney)
            u.settings.underdogBonus = false
            u.startMatch()
            for _ in 0..<4 { lose(losers) }
            check("with the host's option off there is no such thing", u.underdogTeam == nil && me.bank == nil && me.money < Game.maxMoney)

            check("eight kills, four of them headshots, and a win is level 2 and a bit", CareerReason.kill.points * 8 + CareerReason.headshot.points * 4 + CareerReason.matchWon.points + CareerReason.matchPlayed.points == 200)

            // Soldiers: each with their own career, record and badges, kept together in a file of their own.
            let soldiersFile = FileManager.default.temporaryDirectory.appendingPathComponent("strike-soldiers-test-\(ProcessInfo.processInfo.processIdentifier).json")
            defer { try? FileManager.default.removeItem(at: soldiersFile) }
            var pfBefore = Career()
            _ = pfBefore.add(Career.experience(for: 14))
            _ = pfBefore.openPack(.common)
            let pfLook = CharacterLook.presets[1].1.id
            var pfAll = Profiles.load(from: soldiersFile, legacyCareer: { pfBefore }, legacyLook: pfLook, legacyWearing: pfLook, legacyName: "Spencer")
            check("the first time, what was there before becomes the first soldier", pfAll.soldiers.count == 1 && pfAll.active.name == "Spencer"
                  && pfAll.active.career == pfBefore && pfAll.active.look == pfLook && pfAll.active.wearing == pfLook && pfAll.active.career.level == 14)
            var pfSecond = SoldierProfile(name: pfAll.freshName())
            pfSecond.career.equip(0, on: .rifle)
            pfSecond.badges["ch_ace"] = 2
            pfAll.soldiers.append(pfSecond)
            pfAll.current = pfSecond.id
            pfAll.save(to: soldiersFile)
            let pfBack = Profiles.load(from: soldiersFile, legacyCareer: { Career() }, legacyName: "Nobody")
            check("soldiers come back as they were saved, and who was playing", pfBack == pfAll && pfBack.active.name == "SOLDIER 2" && pfBack.active.career.level == 1
                  && pfBack.soldiers[0].career.level == 14, "\(pfBack.soldiers.map(\.name))")
            try? Data("not soldiers".utf8).write(to: soldiersFile)
            check("a damaged file starts again from what there was before", Profiles.load(from: soldiersFile, legacyCareer: { pfBefore }, legacyName: "Spencer").active.career == pfBefore)

            // The charge game's record: kills and deaths as they happen, round badges once a round.
            let pfGame = Game(map: GameMap(id: .saltline))
            pfGame.settings.setBotCount(2, team: .attackers)
            pfGame.settings.setBotCount(3, team: .defenders)
            pfGame.setupTeams(player: CharacterRoster.fallback, name: "Tester")
            pfGame.startMatch()
            for s in pfGame.soldiers { s.brain = nil }
            pfGame.phase = .live
            var pfLedger = MatchLedger()
            check("the ledger starts counting from the match it first sees", pfLedger.observe(pfGame) == nil)
            var pfMe = SoldierProfile(name: "Tester")
            let pfP = pfGame.player!
            pfP.matchKills = 3
            pfP.roundKills = 3
            pfP.deaths = 1
            var pfGot = pfMe.apply(pfLedger.observe(pfGame)!, mode: pfLedger.mode, this: &pfLedger.awarded).map(\.id)
            check("three in a round is a triple", pfGot == ["ch_triple"] && pfMe.record(.charge).kills == 3 && pfMe.record(.charge).deaths == 1, "\(pfGot)")
            pfP.matchKills = 5
            pfP.roundKills = 5
            pfGot = pfMe.apply(pfLedger.observe(pfGame)!, mode: pfLedger.mode, this: &pfLedger.awarded).map(\.id)
            check("five in a round is an ace, and a quad on the way", Set(pfGot) == ["ch_ace", "ch_quad"] && Badge.badge("ch_ace")?.tier == .legendary, "\(pfGot)")
            pfGame.startRound()
            pfGame.phase = .live
            pfP.matchKills = 10
            pfP.roundKills = 5
            pfGot = pfMe.apply(pfLedger.observe(pfGame)!, mode: pfLedger.mode, this: &pfLedger.awarded).map(\.id)
            check("another ace next round counts again", pfMe.badges["ch_ace"] == 2 && pfMe.badges["ch_triple"] == 2, "\(pfMe.badges)")
            pfP.deaths = 4
            _ = pfMe.apply(pfLedger.observe(pfGame)!, mode: pfLedger.mode, this: &pfLedger.awarded)
            check("charge K/D is kills over deaths", pfMe.record(.charge).kills == 10 && pfMe.record(.charge).deaths == 4 && ModeRecord.kdText(pfMe.record(.charge).kd) == "2.50",
                  "\(pfMe.record(.charge))")
            pfGame.startMatch()
            check("a new match starts the counts again", pfLedger.observe(pfGame) == nil && pfLedger.awarded.isEmpty)
        }

        // Controls saved by an older version ------------------------------------------------------
        var older = ControlSettings()
        older.keyboard["melee"] = nil
        older.pad["melee"] = nil
        older.addMissingDefaults()
        check("old saved controls get the new action's keys", older.keyboardCode(.melee) == ControlSettings.defaultKeyboard["melee"] && older.padCode(.melee) == ControlSettings.defaultPad["melee"])
        var rebound = ControlSettings()
        rebound.keyboard["melee"] = nil
        rebound.keyboard["reload"] = ControlSettings.defaultKeyboard["melee"]
        rebound.addMissingDefaults()
        check("but never take a key the player has used: a spare one instead", rebound.keyboardCode(.melee) >= 0
              && rebound.keyboardCode(.melee) != ControlSettings.defaultKeyboard["melee"] && rebound.keyboardCode(.reload) == ControlSettings.defaultKeyboard["melee"])
        // One key a row: Q the weapon (twice the knife, held the launcher), R reload and use (held, drop), Tab the
        // inventory (held, the scoreboard).
        let fresh = ControlSettings()
        check("Q switches weapon, twice the knife, held the launcher; R reloads and uses, held drops; Tab the inventory, held the scores",
              fresh.keyboardCode(.swap) == kVK_ANSI_Q && fresh.keyboardCode(.knife) == InputCode.keyDouble(kVK_ANSI_Q)
              && fresh.keyboardCode(.launcher) == InputCode.keyHold(kVK_ANSI_Q) && fresh.keyboardCode(.use) == kVK_ANSI_R
              && fresh.keyboardCode(.drop) == InputCode.keyHold(kVK_ANSI_R) && fresh.keyboardCode(.inventory) == kVK_Tab
              && fresh.keyboardCode(.scores) == InputCode.keyHold(kVK_Tab) && fresh.keyboardCode(.buy) == kVK_Tab
              && fresh.action(for: InputCode.keyHold(kVK_ANSI_Q)) == .launcher && fresh.action(for: InputCode.keyDouble(kVK_ANSI_Q)) == .knife
              && fresh.action(for: InputCode.keyHold(kVK_ANSI_G)) == nil)
        check("the prompts name them so", InputCode.label(fresh.keyboardCode(.knife)) == "Double-tap Q" && InputCode.label(fresh.keyboardCode(.drop)) == "Hold R")
        check("only rows are bound: nothing on the number keys", !fresh.keyboard.values.contains(kVK_ANSI_1) && fresh.keyboard.count == GameAction.rows.count)
        var layout3 = ControlSettings()
        layout3.layout = 3
        layout3.keyboard["knife"] = nil
        layout3.keyboard["sidearm"] = kVK_ANSI_1
        layout3.keyboard["primary"] = kVK_ANSI_2
        layout3.keyboard["fragSlot"] = kVK_ANSI_3
        layout3.keyboard["flashSlot"] = kVK_ANSI_4
        layout3.bringUpToDate()
        layout3.addMissingDefaults()
        check("controls saved with 1 the pistol come up to today's", layout3.keyboard == fresh.keyboard && layout3.layout == ControlSettings.currentLayout)
        var asItWas = ControlSettings()
        asItWas.layout = nil
        // (Saved before the knife had a key of its own.)
        asItWas.keyboard["knife"] = nil
        asItWas.keyboard["primary"] = kVK_ANSI_1
        asItWas.keyboard["sidearm"] = kVK_ANSI_2
        asItWas.keyboard["fragSlot"] = nil
        asItWas.keyboard["flashSlot"] = nil
        asItWas.bringUpToDate()
        asItWas.addMissingDefaults()
        check("controls saved with the old order take the new one", asItWas.keyboard == fresh.keyboard && asItWas.layout == ControlSettings.currentLayout)
        var theirOwn = ControlSettings()
        theirOwn.layout = nil
        theirOwn.keyboard["reload"] = kVK_ANSI_5
        theirOwn.keyboard["swap"] = kVK_ANSI_2
        theirOwn.bringUpToDate()
        check("but keys the player chose are left alone", theirOwn.keyboardCode(.reload) == kVK_ANSI_5 && theirOwn.keyboardCode(.swap) == kVK_ANSI_2)

        // Bot aim up close ------------------------------------------------------------------------
        if let d = Headless.makeDuel(renderer: renderer) {
            let rifle = WeaponDef.teamRifle(d.bot.team)
            let easy = Headless.duel(d, difficulty: .newb, weapon: rifle, armor: 100, range: 4, trials: 100)
            let normal = Headless.duel(d, difficulty: .normal, weapon: rifle, armor: 100, range: 4, trials: 100)
            let hard = Headless.duel(d, difficulty: .hard, weapon: rifle, armor: 100, range: 4, trials: 100)
            func describe(_ r: Headless.DuelResult) -> String { String(format: "first shot %.2f s, hits %.0f%%, kill %.2f s", r.firstShot, r.hitRate * 100, r.medianKill) }
            check("easy bots miss a lot up close", easy.hitRate < 0.4 && easy.medianKill > 2.2 && easy.firstShot > 0.5, describe(easy))
            check("normal bots sit in between", normal.hitRate > 0.3 && normal.hitRate < 0.55 && normal.medianKill > 1.2 && normal.medianKill < 3, describe(normal))
            // What hard bots did before easy and normal were changed: 75% of shots, 0.85 s, first shot at 0.25 s.
            check("hard bots stay as sharp as they were", hard.hitRate > 0.65 && hard.medianKill < 1.1 && hard.firstShot > 0.18 && hard.firstShot < 0.32, describe(hard))
            check("each difficulty is better than the last", easy.hitRate < normal.hitRate && normal.hitRate < hard.hitRate && easy.medianKill > normal.medianKill && normal.medianKill > hard.medianKill)
        }

        // Pathfinding -----------------------------------------------------------------------------
        for id in MapID.allCases {
            let m = GameMap(id: id)
            _ = MapBuilder.buildGeometry(map: m, renderer: renderer)
            let g = Game(map: m)
            let nav = g.nav
            // Places a soldier can stand but not walk to: tops of crates and the like.
            let islands = m.world.solids.map { float3($0.center.x, $0.max.y, $0.center.z) }.filter { nav.isWalkable($0) && $0.y > 0.5 && !nav.isOnMainArea($0) }
            let spawn = m.attackerSpawns[0]
            var goalsWork = true, startsWork = true
            let before = nav.statExpanded
            for top in islands.prefix(20) {
                if let path = nav.findPath(from: spawn, to: top), let end = path.last {
                    if length(float2(end.x - top.x, end.z - top.z)) > 8 { goalsWork = false }
                } else {
                    goalsWork = false
                }
                if nav.findPath(from: top, to: spawn) == nil { startsWork = false }
            }
            check("\(id.rawValue): a goal on a crate gives a path to beside it", goalsWork, "\(islands.count) places")
            check("\(id.rawValue): a bot on a crate gets a path off it", startsWork)
            let searched = Double(nav.statExpanded - before) / Double(Swift.max(islands.prefix(20).count * 2, 1))
            check("\(id.rawValue): those searches don't flood the map", searched < Double(nav.walkableCount) * 0.75, "\(Int(searched)) of \(nav.walkableCount) cells")

            g.settings.setBotCount(32, team: .attackers)
            g.settings.setBotCount(32, team: .defenders)
            g.setupTeams(player: CharacterRoster.fallback, name: "Tester")
            g.playerAutopilot = true
            g.startMatch()
            g.phaseTime = 0
            let startSearches = nav.statSearches
            var overlapping = 0, attackerSamples = 0, biggestTotal = 0, groupSamples = 0
            for frame in 0..<(60 * 30) {
                g.update(dt: dt, playerCmd: nil)
                guard frame % 15 == 0 else { continue }
                let list = g.soldiers.filter { $0.alive && $0.team == .attackers }
                guard !list.isEmpty else { continue }
                var seen = Set<Int>(), biggest = 0
                for s in list {
                    for o in list where o !== s && length(float2(s.pos.x - o.pos.x, s.pos.z - o.pos.z)) < 1 { overlapping += 1 }
                    guard !seen.contains(s.id) else { continue }
                    var stack = [s], size = 0
                    seen.insert(s.id)
                    while let c = stack.popLast() {
                        size += 1
                        for o in list where !seen.contains(o.id) && length(float2(c.pos.x - o.pos.x, c.pos.z - o.pos.z)) < 2 {
                            seen.insert(o.id)
                            stack.append(o)
                        }
                    }
                    biggest = Swift.max(biggest, size)
                }
                attackerSamples += list.count
                biggestTotal += biggest
                groupSamples += 1
            }
            let meanBiggest = Float(biggestTotal) / Float(Swift.max(groupSamples, 1))
            let meanOverlap = Float(overlapping) / Float(Swift.max(attackerSamples, 1))
            // On Foundry these were a group of 15 and 1.6 teammates within a metre.
            check("\(id.rawValue): big teams don't move as one blob", meanBiggest < 9, String(format: "biggest group %.1f", meanBiggest))
            check("\(id.rawValue): bots don't stand on each other", meanOverlap < 0.15, String(format: "%.2f teammates within 1 m", meanOverlap))
            if g.mode == .charge { check("\(id.rawValue): sites have room for a team", g.sitePlaces.allSatisfy { $0.count >= 20 }, "\(g.sitePlaces.map(\.count)) places") }
            let perFrame = Double(nav.statSearches - startSearches) / Double(60 * 30)
            check("\(id.rawValue): 32v32 bots don't search constantly", perFrame < 1.5, String(format: "%.2f a frame", perFrame))
        }

        // Jumping -------------------------------------------------------------------------------------
        // Soldiers are athletes. Standing against it and jumping with forward held lands them on a table, on
        // Foundry's timber cases and on Cloister's market counters, and in Slipstream they mantle onto a 1.1 m crate
        // too (--move-test checks walls up to 4 m).
        do {
            p = freshRound()
            step(frames: 2)
            var jump = UserCmd()
            jump.jump = true
            step(jump)
            var peak = p.pos.y
            for _ in 0..<90 where !p.onGround {
                step()
                peak = Swift.max(peak, p.pos.y)
            }
            check("a jump lifts the feet a metre", abs(peak - Body.jumpHeight) < 0.02 && p.onGround, String(format: "%.3f m", peak))
            // The same on a slow machine.
            p = freshRound()
            step(frames: 2)
            var slowJump = jump
            slowJump.yaw = p.yaw
            game.update(dt: 1 / 30, playerCmd: slowJump)
            var slowPeak = p.pos.y
            for _ in 0..<45 where !p.onGround {
                var idle = UserCmd()
                idle.yaw = p.yaw
                game.update(dt: 1 / 30, playerCmd: idle)
                slowPeak = Swift.max(slowPeak, p.pos.y)
            }
            check("and at 30 frames a second", abs(slowPeak - Body.jumpHeight) < 0.02, String(format: "%.3f m", slowPeak))

            let kept = game.world.solids.count
            for (name, height, lands) in [("a table", Float(0.75), true), ("a timber case", 0.84, true),
                                          ("a market counter", 0.92, true), ("a 1.1 m crate", 1.1, true)] {
                p = freshRound()
                let edge = p.pos.z - Body.halfWidth - 0.4
                game.world.addSolid(AABB(min: float3(-1, 0, edge - 0.8), max: float3(1, height, edge)))
                var walk = UserCmd()
                walk.forward = 1
                step(walk, frames: 30)
                var up = walk
                up.jump = true
                step(up)
                for _ in 0..<90 where !p.onGround { step(walk) }
                let onTop = abs(p.pos.y - height) < 0.02
                check(lands ? "a jump lands on \(name) (\(height) m)" : "\(name) is out of reach", p.onGround && onTop == lands,
                      String(format: "feet at %.2f m", p.pos.y))
                game.world.removeSolids(keepingFirst: kept)
            }
        }

        // Machine gun and grenades ------------------------------------------------------------------
        // Last, because it leaves a wall behind in the open area the other tests use.
        do {
            game.setupTeams(player: CharacterRoster.fallback, name: "Tester")
            let p = freshRound()
            p.pos = (game.map.attackerBuy.min + game.map.attackerBuy.max) * 0.5
            if p.team == .defenders { p.pos = (game.map.defenderBuy.min + game.map.defenderBuy.max) * 0.5 }
            p.pos.y = 0
            game.timeLeft = Game.roundTime
            check("the M249 can be bought, light: a 50-round belt and two more", game.buy(6) && p.primary == .machineGun && p.mag[0] == 50 && p.reserve[0] == 100
                  && p.magazineSize(of: 0) == 50, "\(p.primary.map { "\($0)" } ?? "none") \(p.mag[0]) / \(p.reserve[0])")
            check("a second M249 is refused", !game.buy(6))
            let money = p.money
            check("grenades can be bought", game.buy(7) && game.buy(7) && p.grenades == 2 && p.money == money - 2 * Game.grenadePrice, "\(p.grenades), $\(p.money)")
            check("no more than two grenades", !game.buy(7) && p.grenades == 2)

            // The throw
            func placeOnly(_ who: [Soldier]) {
                for s in game.soldiers where !s.isPlayer && !who.contains(where: { $0 === s }) { s.pos = float3(s.team == .attackers ? -40 : 40, 0, 35) }
            }
            p.pos = float3(0, 0, 25)
            p.primary = nil
            p.slot = 1
            p.drawT = 0
            placeOnly([])
            var throwIt = UserCmd()
            throwIt.grenade = true
            step(throwIt)
            check("the throw starts and the grenade is in hand", p.throwT > 0 && p.heldWeapon.kind == .frag && game.thrownGrenades.isEmpty)
            var fire = UserCmd()
            fire.fire = true
            let shots = game.statsShots
            step(fire, frames: 6)
            check("the gun can't fire during a throw", game.statsShots == shots)
            step(UserCmd(), frames: 30)
            check("the grenade leaves the hand", p.throwT == 0 && p.grenades == 1 && game.thrownGrenades.count == 1 && p.heldWeapon.kind != .frag, "\(game.thrownGrenades.count) flying, \(p.grenades) left")
            let thrownFrom = p.pos
            step(UserCmd(), frames: Int((Game.grenadeFuse - 0.3) * 60))
            if let g = game.thrownGrenades.first {
                let flat = length(float2(g.pos.x - thrownFrom.x, g.pos.z - thrownFrom.z))
                check("it flies a good distance and comes to rest on the ground", flat > 10 && g.pos.y < 3 && g.pos.y > 0, "\(flat) m away at height \(g.pos.y)")
            } else {
                check("it is still live before the fuse runs out", false)
            }
            step(UserCmd(), frames: 24)
            check("it goes off when the fuse runs out", game.thrownGrenades.isEmpty)
            step(UserCmd(), frames: 40)
            check("the last grenade can be thrown too", { step(throwIt); return p.throwT > 0 }())
            step(UserCmd(), frames: 40)
            check("none left afterwards", p.grenades == 0)
            step(throwIt)
            check("no grenades, no throw", p.throwT == 0)
            game.thrownGrenades.removeAll()

            // The blast. Set off where it's wanted, with everyone standing still.
            let enemies = game.soldiers.filter { $0.team != p.team }
            let friends = game.soldiers.filter { $0.team == p.team && !$0.isPlayer }
            let near = enemies[0], far = enemies[1], covered = enemies[2]
            func blast(at spot: float3) {
                game.thrownGrenades = [ThrownGrenade(id: 1, owner: p.id, pos: spot, vel: .zero, fuse: 0.001, resting: true)]
                step()
            }
            let spot = float3(0, 0.03, 25)
            placeOnly([near, far, covered] + friends.prefix(1))
            for (s, at) in [(near, spot + float3(3, -0.03, 0)), (far, spot + float3(-12, -0.03, 0)), (covered, spot + float3(0, -0.03, -5))] {
                s.alive = true
                s.health = 100
                s.armor = 0
                s.pos = at
            }
            // A wall between the grenade and the third enemy: solid, and drawn, which is what a blast reaches by.
            let wall = [float2(spot.x - 2, spot.z - 3), float2(spot.x + 2, spot.z - 3), float2(spot.x + 2, spot.z - 2.5), float2(spot.x - 2, spot.z - 2.5)]
            game.world.addShotProp([Prism(points: wall, y0: spot.y - 1, y1: spot.y + 5)], metal: false)
            let friend = friends[0]
            friend.alive = true
            friend.health = 100
            friend.pos = spot + float3(0, -0.03, 2)
            p.pos = spot + float3(-30, -0.03, 0)
            p.health = 100
            blast(at: spot)
            check("the blast hurts an enemy nearby", near.health < 70 && near.health > 0, "\(near.health)")
            check("it can't reach beyond its radius", far.health == 100, "\(far.health)")
            check("a wall stops it", covered.health == 100, "\(covered.health)")
            check("teammates are safe", friend.health == 100, "\(friend.health)")
            check("the thrower is safe at a distance", p.health == 100, "\(p.health)")

            near.health = 100
            near.armor = 100
            let unarmored = near.health
            blast(at: spot)
            let withArmor = 100 - near.health
            near.armor = 0
            near.health = 100
            blast(at: spot)
            let without = 100 - near.health
            check("armor takes some of it", withArmor > 0 && withArmor < without && unarmored == 100, "\(withArmor) against \(without)")

            near.health = 5
            let kills = p.kills
            p.give(.machineGun)
            p.slot = 0
            p.money = 1000
            check("the thrower has another gun in hand", p.weapon.killReward != WeaponDef.frag.killReward)
            blast(at: spot)
            check("a blast kill pays a frag's rate, not the gun in hand", p.money == 1000 + WeaponDef.frag.killReward, "$\(p.money)")
            p.primary = nil
            p.slot = 1
            check("a blast kill goes to the thrower", !near.alive && p.kills == kills + 1 && game.killFeed.last?.weapon == "FRAG", "\(game.killFeed.last?.weapon ?? "none")")
            check("blast damage and kills count toward the round's cards", p.roundDamage > 0 && p.roundKills > 0, "\(p.roundDamage) damage, \(p.roundKills) kills")

            p.pos = spot + float3(1, -0.03, 0)
            p.health = 100
            blast(at: spot)
            check("your own grenade can hurt you", p.health < 60, "\(p.health)")
            p.health = 100

            // The flashbang: dear, and one at a time. (Their own grenade may just have killed them.)
            p.alive = true
            p.health = 100
            p.armor = 0
            p.throwT = 0
            p.drawT = 0
            p.pos = (p.team == .attackers ? game.map.attackerBuy.min + game.map.attackerBuy.max : game.map.defenderBuy.min + game.map.defenderBuy.max) * 0.5
            p.pos.y = 0
            game.timeLeft = Game.roundTime
            p.money = Game.flashPrice - 1
            check("a flashbang costs $2000", Game.flashPrice == 2000 && !game.buy(8) && p.flashbangs == 0)
            p.money = 4500
            check("and only one can be bought", game.buy(8) && !game.buy(8) && p.flashbangs == 1 && p.money == 2500, "\(p.flashbangs), $\(p.money)")
            p.pos = float3(0, 0, 25)
            p.grenades = 1
            var throwFlash = UserCmd()
            throwFlash.flash = true
            step(throwFlash)
            step(UserCmd(), frames: 34)
            check("its own key throws it, and leaves the frag", p.flashbangs == 0 && p.grenades == 1 && game.thrownGrenades.count == 1 && game.thrownGrenades[0].flash
                  && game.thrownGrenades[0].fuse < Game.flashFuse, "\(game.thrownGrenades.count) flying")
            check("a flashbang in the air is not a frag to run from", game.grenadeThreat(to: p) == nil)
            game.thrownGrenades.removeAll()
            p.flashbangs = 1
            p.grenades = 0
            step(UserCmd(), frames: 30)
            step(throwIt)
            check("with no frag left, the grenade key throws it", p.throwT > 0 && p.throwingFlash, "throwing for \(p.throwT) s, \(p.flashbangs) flashbangs, \(p.grenades) frags, alive \(p.alive)")
            step(UserCmd(), frames: 40)
            check("and then there is nothing to throw", p.flashbangs == 0 && { step(throwIt); return p.throwT == 0 }())
            game.thrownGrenades.removeAll()

            // The flash. An enemy looking at it from six metres, one the same way off with their back to it, one
            // behind the wall, a teammate looking at it, and the thrower thirty metres off.
            func flash(at spot: float3) {
                game.thrownGrenades = [ThrownGrenade(id: 2, owner: p.id, pos: spot, vel: .zero, fuse: 0.001, resting: true, flash: true)]
                step()
            }
            // (The one with their back to it stands beside the first, turned to look straight away from it.)
            let away = far
            for (s, at, yaw) in [(near, spot + float3(6, -0.03, 0), Float.pi / 2), (away, spot + float3(5, -0.03, 3), atan2(Float(-5), -3)),
                                 (covered, spot + float3(0, -0.03, -5), Float.pi), (friend, spot + float3(0, -0.03, 4), 0)] {
                s.alive = true
                s.health = 100
                s.pos = at
                s.yaw = yaw
                s.pitch = 0
                s.blind = 0
            }
            p.pos = spot + float3(-30, -0.03, 0)
            p.blind = 0
            flash(at: spot)
            check("a flashbang blinds an enemy looking at it for seconds", near.blind > 4.5 && near.blind <= Game.flashBlindTime, "\(near.blind) s")
            check("one with their back to it is caught for much less", away.blind > 0.5 && away.blind < near.blind * 0.3, "\(away.blind) s")
            check("a wall stops it", covered.blind == 0)
            check("teammates who look at it are blinded as long", friend.blind > 4.5, "\(friend.blind) s")
            check("thirty metres off, it is only a bang", p.blind == 0)
            check("it hurts nobody", [near, away, covered, friend].allSatisfy { $0.health == 100 } && near.alive)
            let atFirst = near.blind
            step(UserCmd(), frames: 60)
            check("blindness wears off", abs(near.blind - (atFirst - 1)) < 0.05, "\(atFirst) s, then \(near.blind) s a second later")
            // A blinded bot can't find anyone to shoot.
            // (The player stands five metres in front of it: a new bot looks north.)
            p.pos = near.pos + float3(0, 0, -5)
            p.health = 100
            near.yaw = 0
            near.brain = BotBrain(soldier: near)
            near.give(.rifle)
            near.blind = 2
            let held = game.statsShots
            step(UserCmd(), frames: 80)
            let whileBlind = game.statsShots - held
            near.blind = 0
            step(UserCmd(), frames: 150)
            check("a blinded bot holds its fire, and finds its target again when it can see", whileBlind == 0 && game.statsShots > held, "\(whileBlind) shots blind, \(game.statsShots - held) after")
            near.brain = nil
            p.health = 100
            p.pos = float3(0, 0, 25)

            // Grenades as weapons: taken in hand with their own keys and thrown with the trigger. (The bot that
            // could see again may have shot the player.)
            game.thrownGrenades.removeAll()
            p.alive = true
            p.health = 100
            // (And a round that ended with that has started the next: nothing is thrown while it waits to begin.)
            game.phase = .live
            game.timeLeft = Game.roundTime
            p.hasSidearm = true
            p.sidearm = .pistol
            p.give(.rifle)
            p.slot = 0
            p.grenadeInHand = 0
            p.grenades = 2
            p.flashbangs = 1
            p.throwT = 0
            p.drawT = 0
            var take = UserCmd()
            take.selectSlot = 2
            step(take)
            check("3 takes a frag in hand", p.grenadeInHand == 1 && p.holding == 2 && p.heldWeapon.kind == .frag && p.throwT == 0 && p.grenades == 2)
            step(UserCmd(), frames: 24)
            let quiet = game.statsShots
            var pull = UserCmd()
            pull.fire = true
            step(pull)
            step(pull, frames: 20)
            check("the trigger held shows where it would go, and throws nothing", p.throwAim && p.throwT == 0 && game.throwPath() != nil)
            step(UserCmd())
            check("let go, it throws, and no shot is fired", p.throwT > 0 && !p.throwingFlash && game.statsShots == quiet)
            step(UserCmd(), frames: 36)
            check("with another left, the next is in hand", p.grenades == 1 && p.grenadeInHand == 1 && game.thrownGrenades.count == 1 && !game.thrownGrenades[0].flash)
            step(UserCmd(), frames: 30)
            step(pull)
            step(UserCmd(), frames: 36)
            check("after the last one the gun is back in hand", p.grenades == 0 && p.grenadeInHand == 0 && p.holding == 0, "\(p.grenades) left, holding \(p.holding)")
            step(take)
            check("with none to take, 3 does nothing", p.holding == 0)
            take.selectSlot = 3
            step(take)
            check("4 takes the flashbang", p.grenadeInHand == 2 && p.holding == 3)
            // Q goes back to what was in hand before, whatever it was.
            check("the quick swap goes back to the gun held before it", p.swapTarget(before: 0) == 0)
            take.selectSlot = 0
            step(take)
            check("and from the gun back to the flashbang", p.holding == 0 && p.swapTarget(before: 3) == 3)
            take.selectSlot = 1
            step(take)
            check("1 is the pistol whatever was in hand", p.holding == 1 && p.grenadeInHand == 0 && p.swapTarget(before: 0) == 0, "holding \(p.holding), sidearm \(p.hasSidearm), primary \(p.hasPrimary), swap gives \(p.swapTarget(before: 0))")
            p.flashbangs = 0
            check("something thrown away can't be swapped back to: it is the other gun", p.swapTarget(before: 3) == 0 && p.swapTarget(before: 2) == 0)
            step(UserCmd(), frames: 30)
            p.grenades = 1
            step(throwIt)
            check("the grenade key still throws one at once, without taking it in hand", p.throwT > 0 && p.grenadeInHand == 0)
            step(UserCmd(), frames: 40)
            check("and the pistol comes back", p.holding == 1 && p.grenades == 0)
            game.thrownGrenades.removeAll()
            p.primary = nil
            p.slot = 1
        }

        // Headshots -----------------------------------------------------------------------------------
        do {
            let p = freshRound()
            let target = game.soldiers.first { $0.team != p.team }!
            // What one headshot leaves of someone on full health, through a helmet or with no armor at all.
            func headshot(_ k: WeaponKind, at distance: Float, armor: Float) -> Float {
                target.alive = true
                target.health = 100
                target.armor = armor
                game.applyDamage(target, from: p, weapon: WeaponDef.def(k), zone: 0, distance: distance, dir: float3(0, 0, -1))
                return target.health
            }
            for k in [WeaponKind.rifle, .heavyPistol, .marksman] {
                let left = [2, 40, 150].map { headshot(k, at: Float($0), armor: 100) }
                check("one headshot from the \(WeaponDef.def(k).name) kills through a helmet, near or far", left.allSatisfy { $0 <= 0 } && !target.alive, "\(left)")
            }
            for k in [WeaponKind.carbine, .machineGun] {
                let near = headshot(k, at: 5, armor: 100), far = headshot(k, at: 60, armor: 100)
                // The M249 hits a little lighter than the M4 and leaves a little more.
                let most: (Float, Float) = k == .machineGun ? (22, 33) : (12, 25)
                check("one headshot from the \(WeaponDef.def(k).name) through a helmet leaves only a few health", near > 0 && near < most.0 && far > near && far < most.1,
                      String(format: "%.1f at 5 m, %.1f at 60 m", near, far))
                check("and with no armor it kills up close", headshot(k, at: 5, armor: 0) <= 0)
            }
            check("the M249 hits a little lighter than the M4", headshot(.machineGun, at: 5, armor: 100) > headshot(.carbine, at: 5, armor: 100))
            check("a pistol headshot still doesn't kill through a helmet", headshot(.pistol, at: 5, armor: 100) > 30)
            check("nor does a body shot from the AK", { target.alive = true; target.health = 100; target.armor = 100
                game.applyDamage(target, from: p, weapon: WeaponDef.def(.rifle), zone: 1, distance: 5, dir: float3(0, 0, -1))
                return target.alive }())

            // Where shots land, from every side, on someone standing still facing along -z.
            target.alive = true
            target.pos = float3(0, 0, 25)
            target.yaw = 0
            target.crouch = 0
            func zone(from side: float3, height: Float, across: Float = 0) -> Int? {
                let aim = target.pos + float3(across, height, 0)
                return game.hitTest(target, origin: aim + side * 12, dir: -side, maxT: 100)?.1
            }
            let sides = [float3(0, 0, -1), float3(0, 0, 1), float3(1, 0, 0), float3(-1, 0, 0)]
            for (part, height) in [("chin", Float(1.56)), ("mouth", 1.61), ("eyes", 1.66), ("forehead", 1.74), ("crown", 1.79)] {
                let zones = sides.map { zone(from: $0, height: height) }
                check("a shot at the \(part) is a headshot from every side", zones.allSatisfy { $0 == 0 }, "\(zones)")
            }
            for (part, height, expected) in [("upper chest", Float(1.4), 1), ("belly", 1.0, 1), ("thigh", 0.55, 2)] {
                let zones = sides.map { zone(from: $0, height: height) }
                check("a shot at the \(part) hits the \(expected == 1 ? "body" : "legs")", zones.allSatisfy { $0 == expected }, "\(zones)")
            }
            check("the top of a shoulder still counts", zone(from: float3(0, 0, -1), height: 1.47, across: 0.2) == 1 && zone(from: float3(0, 0, -1), height: 1.47, across: -0.2) == 1)
            check("a shot past the shoulder misses", zone(from: float3(0, 0, -1), height: 1.47, across: 0.3) == nil)

            // Drawn, the soldier is hit where the animation has them: arms out to the gun and legs mid-stride included.
            let presenter = Presenter(game: game, renderer: renderer, staticItems: [])
            let frame = RenderFrame()
            target.give(WeaponDef.teamRifle(target.team))
            target.slot = 0
            target.drawT = 0
            target.vel = float3(0, 0, -5.7)
            for _ in 0..<40 { presenter.buildFrame(frame, dt: dt) }
            let rig = renderer.rig
            let root = float4x4(translation: target.pos) * float4x4(rotationY: target.yaw + .pi / 2)
            func joint(_ j: Int) -> float3 { root.transformPoint(target.anim.globals[j].translation) }
            func zone(at point: float3, from side: float3) -> Int? { game.hitTest(target, origin: point + side * 12, dir: -side, maxT: 100)?.1 }
            let skull = root.transformPoint((target.anim.globals[rig.head] * rig.invBind[rig.head]).transformPoint(Presenter.skullCentre))
            let limbs: [(String, float3, float3, Int)] = [
                ("head", skull, float3(0, 0, -1), 0),
                ("left forearm", (joint(rig.lFore) + joint(rig.lHand)) * 0.5, float3(-1, 0, 0), 1),
                ("right hand", joint(rig.rHand), float3(1, 0, 0), 1),
                ("left shin", (joint(rig.lLeg) + joint(rig.lFoot)) * 0.5, float3(-1, 0, 0), 2),
                ("right foot", joint(rig.rFoot), float3(1, 0, 0), 2),
            ]
            for (part, point, side, expected) in limbs {
                check("running, a shot at the \(part) counts", zone(at: point, from: side) == expected, "\(zone(at: point, from: side).map(String.init) ?? "missed")")
            }
            check("the pieces are where they're drawn now, not a frame behind", { target.pos.z -= 0.1
                defer { target.pos.z += 0.1 }
                return zone(at: skull - float3(0, 0, 0.1), from: float3(-1, 0, 0)) == 0 }())
            check("bots aim where the head is drawn", length(target.headCenter - skull) < 0.001)
            target.vel = .zero
            for s in game.soldiers {
                s.anim.posedAt = -.infinity
                s.anim.hitShapes = []
                s.anim.headPoint = nil
                s.anim.chestPoint = nil
            }
            target.pos = float3(40, 0, 35)
        }

        // Props are solid where they're drawn ----------------------------------------------------------
        do {
            let world = game.world
            // A barrel standing alone at (-30, 15), 1.1 times its size: round, not a square box.
            let barrel = renderer.models.model("Barrel_01").bounds
            let r = (barrel.max.x - barrel.min.x) * 0.5 * 1.1, height = barrel.max.y * 1.1
            let centre = float3(-30, 0, 15)
            let diagonal = normalize(float3(1, 0, 1))
            func hits(_ from: float3, _ dir: float3) -> Float? { world.raycast(origin: from, dir: dir, maxT: 5).map(\.t) }
            let straight = hits(centre + float3(1, height * 0.5, 0), float3(-1, 0, 0)).map { 1 - $0 }
            check("a shot at a barrel stops at its side", straight.map { abs($0 - r) < 0.02 } ?? false, "\(straight ?? -1) from the middle, radius \(r)")
            let atCorner = hits(centre + diagonal + float3(0, height * 0.5, 0), -diagonal).map { 1 - $0 }
            check("and at its round edge, not the corner of a box round it", atCorner.map { abs($0 - r) < 0.02 } ?? false, "\(atCorner ?? -1) from the middle")
            let grazing = centre + float3(r * 1.1, height * 0.5, -3)
            check("a shot just past its edge where the old box's corner was goes by", hits(grazing, float3(0, 0, 1)) == nil)
            // A soldier can stand diagonally off it, clear of its round side but inside the square that used to be round it.
            let d = r * 1.2 + Body.halfWidth * Float(2).squareRoot() + 0.01
            let corner = centre + diagonal * d
            let standing = AABB(min: corner - float3(Body.halfWidth, -0.05, Body.halfWidth), max: corner + float3(Body.halfWidth, Body.standHeight, Body.halfWidth))
            check("a soldier fits where the old box's corner stood in the way", d / Float(2).squareRoot() < r + Body.halfWidth && !world.overlaps(standing), "\(d) m out")
            check("but not in the barrel", world.overlaps(AABB(min: centre + float3(r - 0.05, 0.1, -0.1), max: centre + float3(r + 0.5, 1.5, 0.1))))
            check("its top is where it's drawn", abs(world.groundHeight(at: centre + float3(0, 3, 0)) - height) < 0.06, "\(world.groundHeight(at: centre + float3(0, 3, 0)))")

            // A road barrier at (-33, 31), sloping in from its foot to its narrow top.
            let barrier = renderer.models.model("concrete_road_barrier").bounds
            let top = barrier.max.y * 1.2, foot = (barrier.max.z - barrier.min.z) * 0.5 * 1.2
            func face(at y: Float) -> Float? { hits(float3(-33, y, 31 + 2), float3(0, 0, -1)).map { 2 - $0 } }
            let low = face(at: 0.1), high = face(at: top * 0.85)
            check("a road barrier is as wide as its foot at the bottom", low.map { $0 > foot - 0.06 } ?? false, "\(low ?? -1) from its middle, foot \(foot)")
            check("and narrow near the top, not a wall as wide as its foot", high.map { $0 < foot * 0.6 } ?? false, "\(high ?? -1) from its middle near the top")
        }

        // The cards between rounds ------------------------------------------------------------------
        do {
            let p = freshRound()
            let mates = game.soldiers.filter { $0.team == p.team && $0 !== p }
            let enemies = game.soldiers.filter { $0.team != p.team }
            let a = enemies[0], b = enemies[1], mate = mates[0]
            func clearRound() {
                for s in game.soldiers {
                    s.roundKills = 0
                    s.roundDamage = 0
                    s.roundHeadshots = 0
                }
            }
            clearRound()
            check("nobody did anything, so no cards", game.roundHighlights().isEmpty)

            // Through the real hit code, without the spread of a real shot.
            func shoot(_ target: Soldier, from shooter: Soldier, head: Bool, health: Float = 100) {
                target.alive = true
                target.health = health
                target.armor = 0
                game.applyDamage(target, from: shooter, weapon: WeaponDef.def(.rifle), zone: head ? 0 : 1, distance: 6, dir: float3(0, 0, -1))
            }
            shoot(a, from: p, head: false)
            let bodyDamage = p.roundDamage
            check("damage counts what came off their health", bodyDamage > 1 && abs(bodyDamage - (100 - a.health)) < 0.01 && p.roundHeadshots == 0, "\(bodyDamage)")
            let before = p.roundDamage
            shoot(a, from: p, head: true, health: 5)
            check("damage past zero health doesn't count", abs(p.roundDamage - before - 5) < 0.01, "\(p.roundDamage - before)")
            check("a headshot and the kill both count", p.roundHeadshots == 1 && p.roundKills == 1 && !a.alive, "\(p.roundHeadshots) headshots, \(p.roundKills) kills")

            clearRound()
            game.kill(b, by: mate, weapon: "test", headshot: false)
            let kills = p.roundKills
            b.alive = true
            game.kill(mate, by: p, weapon: "test", headshot: false)
            check("killing a teammate isn't a highlight", p.roundKills == kills)
            mate.alive = true

            // Who gets which card, ties included.
            clearRound()
            p.roundKills = 3
            p.roundDamage = 240
            a.roundKills = 3
            a.roundDamage = 300.4
            a.roundHeadshots = 0
            mate.roundKills = 1
            mate.roundDamage = 100
            mate.roundHeadshots = 1
            var cards = game.roundHighlights()
            check("no headshot card goes to someone with none, and the others are there", cards.map(\.kind) == [.kills, .damage, .headshots], "\(cards.map(\.kind))")
            check("tied on kills, it goes to who did more damage", cards[0].soldier == UInt8(a.id))
            check("most damage is rounded and credited", cards[1].soldier == UInt8(a.id) && cards[1].damage == 300, "\(cards[1].damage)")
            check("a card carries that player's whole round", cards[2].soldier == UInt8(mate.id) && cards[2].kills == 1 && cards[2].damage == 100 && cards[2].headshots == 1)
            mate.roundHeadshots = 0
            cards = game.roundHighlights()
            check("a round with no headshots has no headshot card", cards.map(\.kind) == [.kills, .damage])

            // Timing
            game.phase = .live
            game.endRound(.timeUp)
            check("a round with cards waits for them", game.phase == .ended && abs(game.phaseTime - (Game.bannerTime + Game.highlightTime)) < 0.01, "\(game.phaseTime)")
            check("the result comes first", game.highlightAge == nil)
            game.update(dt: Game.bannerTime + 0.1, playerCmd: nil)
            check("then the cards", game.highlightAge != nil, "\(game.highlightAge ?? -1)")
            for _ in 0..<(60 * 7) where game.phase == .ended { game.update(dt: dt, playerCmd: nil) }
            check("then the next round's buy time", game.phase == .freeze && game.highlights.isEmpty)
            check("this round's numbers start again", game.soldiers.allSatisfy { $0.roundKills == 0 && $0.roundDamage == 0 && $0.roundHeadshots == 0 })

            let quiet = freshRound()
            _ = quiet
            for s in game.soldiers {
                s.roundKills = 0
                s.roundDamage = 0
                s.roundHeadshots = 0
            }
            game.endRound(.timeUp)
            check("a round nobody fought goes straight on", game.highlights.isEmpty && abs(game.phaseTime - Game.endDelay) < 0.01 && game.highlightAge == nil)

            // The last round of a match: the whole match's cards, then the worst kills-to-deaths ratio on its own.
            let last = freshRound()
            let enemy = game.soldiers.first { $0.team != last.team }!
            shoot(enemy, from: last, head: true)
            check("damage, headshots and kills count toward the match too", last.matchKills == 1 && last.matchHeadshots == 1 && abs(last.matchDamage - 100) < 0.01,
                  "\(last.matchKills) kills, \(last.matchHeadshots) headshots, \(last.matchDamage) damage")
            game.kill(game.soldiers.first { $0.team == last.team && $0 !== last }!, by: last, weapon: "test", headshot: false)
            check("a teammate killed doesn't", last.matchKills == 1 && last.kills == 2)
            let others = game.soldiers.filter { $0 !== last }
            for s in game.soldiers {
                s.matchKills = 2
                s.matchDamage = 150
                s.matchHeadshots = 0
                s.deaths = 4
            }
            last.matchKills = 9
            last.matchDamage = 900
            last.matchHeadshots = 5
            last.deaths = 2
            let sorry = others[2], sorrier = others[3]
            sorry.matchKills = 1
            sorry.deaths = 6
            sorry.matchDamage = 200
            sorrier.matchKills = 1
            sorrier.deaths = 6
            sorrier.matchDamage = 120
            var match = game.matchHighlights()
            check("the match's cards: most kills, damage and headshots, then the worst ratio", match.map(\.kind) == [.kills, .damage, .headshots, .worstKD], "\(match.map(\.kind))")
            check("the best are for the whole match", match[0].soldier == UInt8(last.id) && match[0].kills == 9 && match[1].damage == 900 && match[2].headshots == 5)
            check("the worst ratio, tied, goes to whoever did less damage", match.last?.soldier == UInt8(sorrier.id) && abs((match.last?.ratio ?? 0) - 1.0 / 6) < 0.001
                  && match.last?.deaths == 6, "\(match.last.map { "\($0.soldier): \($0.kills)/\($0.deaths)" } ?? "none")")
            sorrier.deaths = 5
            match = game.matchHighlights()
            check("a lower ratio is worse than more deaths", match.last?.soldier == UInt8(sorry.id))
            for s in game.soldiers where s !== sorry { s.deaths = 0 }
            sorry.deaths = 1
            sorry.matchKills = 3
            match = game.matchHighlights()
            check("only someone who died can have the worst ratio", match.last?.soldier == UInt8(sorry.id) && match.last?.kind == .worstKD)
            sorry.deaths = 0
            check("and if nobody died there's no worst card", game.matchHighlights().allSatisfy { $0.kind != .worstKD })
            sorry.deaths = 6
            sorry.matchKills = 1

            game.scores = [game.pointsToWin - 1, 0]
            game.endRound(.bombExploded)
            check("the winning round shows the match's cards, the worst last", game.matchOver && !game.matchResultsShowing
                  && game.highlights.map(\.kind) == [.kills, .damage, .headshots, .worstKD], "\(game.highlights.map(\.kind))")
            check("the result, then the best and then the worst", abs(game.phaseTime - (Game.bannerTime + Game.highlightTime + Game.worstTime)) < 0.01, "\(game.phaseTime)")
            game.update(dt: Game.bannerTime + 0.1, playerCmd: nil)
            check("the best come in first", game.highlightAge != nil && game.worstAge == nil)
            game.update(dt: Game.highlightTime, playerCmd: nil)
            check("then the worst on its own", game.worstAge.map { $0 > 0 && $0 < 0.2 } ?? false, "\(game.worstAge ?? -1)")
            game.update(dt: Game.worstTime, playerCmd: nil)
            check("then the final scoreboard", game.matchResultsShowing && game.highlightAge == nil)
            game.startMatch()
            check("a new match starts the match's numbers again", game.soldiers.allSatisfy { $0.matchKills == 0 && $0.matchDamage == 0 && $0.matchHeadshots == 0 && $0.deaths == 0 })
        }

        // Money ---------------------------------------------------------------------------------------
        do {
            var use = UserCmd()
            use.use = true

            // A kill
            var me = freshRound()
            var enemy = game.soldiers.first { $0.team != me.team }!
            var mate = game.soldiers.first { $0.team == me.team && $0 !== me }!
            me.give(.smg)
            me.slot = 0
            me.money = 1000
            game.moneyToasts.removeAll()
            game.kill(enemy, by: me, weapon: "test", headshot: false)
            check("a kill pays the rate of the gun used", me.money == 1000 + WeaponDef.smg.killReward, "$\(me.money)")
            check("and says so", game.moneyToasts == [MoneyToast(amount: WeaponDef.smg.killReward, reason: .kill)])
            game.kill(mate, by: me, weapon: "test", headshot: false)
            check("a teammate's death pays nothing", me.money == 1000 + WeaponDef.smg.killReward, "$\(me.money)")

            // Plant, then the charge goes off with the planter already dead
            me = freshRound()
            enemy = game.soldiers.first { $0.team != me.team }!
            mate = game.soldiers.first { $0.team == me.team && $0 !== me }!
            check("the tester is an attacker", me.team == .attackers)
            me.money = 1000
            me.hasBomb = true
            me.holdingCharge = true
            me.drawT = 0
            me.pos = float3(game.map.siteB.center.x, 0, game.map.siteB.center.z)
            me.pos.y = game.world.groundHeight(at: me.pos + float3(0, 2, 0))
            game.moneyToasts.removeAll()
            let mateBefore = mate.money, enemyBefore = enemy.money
            for _ in 0..<(60 * 10) where !game.bombPlanted { step(use) }
            check("planting pays the planter", game.bombPlanted && me.money == 1000 + Game.plantReward, "$\(me.money)")
            check("and nobody else yet", mate.money == mateBefore && enemy.money == enemyBefore)
            game.kill(me, by: nil, weapon: "test", headshot: false)
            game.bombTimer = 0.001
            game.update(dt: dt, playerCmd: nil)
            check("the charge went off", game.phase == .ended && !game.bombPlanted)
            check("it pays the planter again, even dead", me.money == 1000 + Game.plantReward + Game.detonationReward + Game.roundWinReward, "$\(me.money)")
            check("it pays the other attackers less", mate.money == mateBefore + Game.detonationTeamReward + Game.roundWinReward, "$\(mate.money)")
            check("the defenders get only the losing pay", enemy.money == enemyBefore + Game.roundLossReward(streak: 1), "$\(enemy.money)")
            check("each payment says why", game.moneyToasts.map(\.reason) == [.plant, .detonation, .roundWon], "\(game.moneyToasts.map(\.reason.text))")

            // Defuse, by a defender the test drives directly, seen from the attacker's screen
            me = freshRound()
            let defuser = game.soldiers.first { $0.team == .defenders }!
            mate = game.soldiers.first { $0.team == .defenders && $0 !== defuser }!
            defuser.pos = me.pos + float3(3, 0, 0)
            let defuserBefore = defuser.money, mate2Before = mate.money
            me.money = 1000
            game.phase = .planted
            game.bombPlanted = true
            game.bombTimer = 30
            game.bombPos = defuser.pos
            game.moneyToasts.removeAll()
            for _ in 0..<(60 * 15) where game.bombPlanted {
                var c = use
                game.simulate(defuser, cmd: &c, dt: dt)
            }
            check("defusing pays the defuser most", game.phase == .ended && defuser.money == defuserBefore + Game.defuseReward + Game.roundWinReward, "$\(defuser.money)")
            check("it pays the other defenders less", mate.money == mate2Before + Game.defuseTeamReward + Game.roundWinReward, "$\(mate.money)")
            check("the attackers get only the losing pay", me.money == 1000 + Game.roundLossReward(streak: 1), "$\(me.money)")
            check("and are told just that", game.moneyToasts.map(\.reason) == [.roundLost], "\(game.moneyToasts.map(\.reason.text))")

            // Losing streaks are as they were
            check("losing pay climbs and stops", [1, 2, 3, 5, 6].map { Game.roundLossReward(streak: $0) } == [1400, 1900, 2400, 3400, 3400])

            // The cap, and who is told
            me = freshRound()
            mate = game.soldiers.first { $0 !== me }!
            me.money = Game.maxMoney - 100
            game.moneyToasts.removeAll()
            game.pay(me, 300, .kill)
            check("money stops at the cap", me.money == Game.maxMoney, "$\(me.money)")
            check("and the pop-up shows what actually arrived", game.moneyToasts.last?.amount == 100)
            let shown = game.moneyToasts.count
            game.pay(me, 300, .kill)
            check("nothing pops up at the cap", game.moneyToasts.count == shown)

            var told: [NetEvent] = []
            game.onNetEvent = { told.append($0) }
            me.money = 0
            mate.money = 0
            game.pay(mate, 300, .kill)
            check("a bot's pay isn't sent to anyone", told.isEmpty && mate.money == 300)
            mate.remoteControlled = true
            game.pay(mate, 300, .kill)
            check("a remote player's pay is", told == [.money(soldier: UInt8(mate.id), amount: 300, reason: MoneyReason.kill.rawValue)])
            check("and pops up only on their own screen", game.moneyToasts.count == shown)
            mate.remoteControlled = false
            game.onNetEvent = nil

            game.ageMoneyToasts(dt: Game.moneyToastTime + 0.1)
            check("pop-ups go away", game.moneyToasts.isEmpty)
            game.pay(me, 300, .kill)
            game.startRound()
            check("a new round clears them", game.moneyToasts.isEmpty)
            game.startMatch()
        }

        // Chat ----------------------------------------------------------------------------------------
        do {
            check("chat keeps ordinary text", ChatLine.clean("  gg, wp! (2-1)  ") == "gg, wp! (2-1)")
            check("chat drops what the font can't show", ChatLine.clean("caf\u{00E9}\n\tok") == "cafok")
            check("nothing to say is nothing to send", ChatLine.clean("") == nil && ChatLine.clean("    ") == nil && ChatLine.clean("\u{00E9}\u{00E9}") == nil)
            check("chat has a limit", ChatLine.clean(String(repeating: "a", count: 500))?.count == ChatLine.maxLength)
            let wide: (String) -> Float = { Float($0.count) * 10 }
            check("a short line stays whole", ChatLine.wrap("gg wp", indent: 50, width: 200, measure: wide) == ["gg wp"])
            check("the name leaves less room on the first line", ChatLine.wrap("aaaa bbbb cccc", indent: 120, width: 200, measure: wide) == ["aaaa", "bbbb cccc"], "\(ChatLine.wrap("aaaa bbbb cccc", indent: 120, width: 200, measure: wide))")
            let long = ChatLine.wrap(String(repeating: "x", count: 45), indent: 50, width: 200, measure: wide)
            check("a very long word is broken", long.allSatisfy { !$0.isEmpty } && long.joined().count == 45 && long.first?.count == 15 && long[1].count == 20, "\(long.map(\.count))")
            check("nothing is lost in wrapping", ChatLine.wrap("one two three four five six seven", indent: 30, width: 90, measure: wide).joined(separator: " ") == "one two three four five six seven")
            game.chatLines.removeAll()
            for i in 0..<60 { game.addChat(name: "A", team: .attackers, text: "\(i)") }
            check("old chat is forgotten", game.chatLines.count == 40 && game.chatLines.last?.text == "59")
            game.ageChat(dt: 3)
            game.startRound()
            check("chat carries over rounds", game.chatLines.count == 40 && game.chatLines[0].age == 3)
            game.chatLines.removeAll()
            var saved = ControlSettings()
            saved.keyboard["chat"] = nil
            saved.addMissingDefaults()
            check("older saved controls get the chat key", saved.keyboardCode(.chat) == kVK_ANSI_Y, InputCode.label(saved.keyboardCode(.chat)))
            check("the chat key is free by default", ControlSettings.defaultKeyboard.values.filter { $0 == kVK_ANSI_Y }.count == 1 && ControlSettings().padCode(.chat) == -1)
        }

        // The lobby's rules ---------------------------------------------------------------------------
        do {
            // Settings saved before these rules existed
            let old = #"{"map":"foundry","bots":[[2,0],[1]]}"#
            let loaded = try? JSONDecoder().decode(MatchSettings.self, from: Data(old.utf8))
            check("older saved settings keep their map and bots", loaded?.map == .foundry && loaded?.bots == [[.hard, .newb], [.normal]], old)
            check("and get the new rules' defaults", loaded?.pointsToWin == 8 && loaded?.teamAllowance == 2 && loaded?.randomMap == false)
            var saved = MatchSettings()
            saved.randomMap = true
            saved.pointsToWin = 13
            saved.teamAllowance = 10
            let round = (try? JSONEncoder().encode(saved)).flatMap { try? JSONDecoder().decode(MatchSettings.self, from: $0) }
            check("the new rules save and load", round == saved)

            // The allowance
            func joins(_ team: Team, _ a: Int, _ d: Int, _ allowance: Int) -> Bool { MatchSettings.allowsJoining(team, people: [a, d], allowance: allowance) }
            check("10 lets 5 play 15", joins(.defenders, 5, 14, 10))
            check("but not 5 against 16", !joins(.defenders, 5, 15, 10))
            check("it works the other way around", joins(.attackers, 14, 5, 10) && !joins(.attackers, 15, 5, 10))
            check("the smaller team can always grow", joins(.attackers, 2, 20, 1))
            check("an allowance of 1 keeps teams even", joins(.attackers, 0, 0, 1) && !joins(.attackers, 1, 0, 1) && joins(.defenders, 1, 0, 1))
            var rules = MatchSettings()
            rules.teamAllowance = 10
            check("5 v 15 fits an allowance of 10", rules.teamsFit(people: [5, 15]))
            rules.teamAllowance = 9
            check("but not 9", !rules.teamsFit(people: [5, 15]))
            check("20 people fit in a game", NetProtocol.maxPlayers >= 20 && MatchSettings.allowanceRange.contains(10))

            // Map picks on the wire
            let picks: [MapPick] = MapID.allCases.map { .map($0) } + [.random]
            check("map picks survive the wire", picks.allSatisfy { MapPick(code: $0.code) == $0 } && Set(picks.map(\.code)).count == picks.count)
            check("no nomination is no pick", MapPick(code: 0) == nil && MapPick(code: 200) == nil && !picks.contains { $0.code == 0 })

            // Lopsided teams of people
            let big = Game(map: map)
            big.settings.setBotCount(0, team: .attackers)
            big.settings.setBotCount(0, team: .defenders)
            var humans = [NetHuman(name: "Host", characterId: "rook", isLocal: true, peer: nil)]
            for i in 0..<4 { humans.append(NetHuman(name: "A\(i)", characterId: "kade", isLocal: false, peer: i)) }
            for i in 4..<19 { humans.append(NetHuman(name: "D\(i)", characterId: "hale", isLocal: false, peer: i)) }
            big.setupTeams(humans: humans)
            big.startMatch()
            check("5 people can play 15", big.soldiers.filter { $0.team == .attackers }.count == 5 && big.soldiers.filter { $0.team == .defenders }.count == 15)
            let spots = big.soldiers.map(\.pos)
            let overlapping = spots.indices.contains { i in spots.indices.contains { j in j > i && length(spots[i] - spots[j]) < 0.4 } }
            check("and nobody spawns inside anyone else", !overlapping)

            // Points to win
            let short = freshRound()
            _ = short
            game.settings.pointsToWin = 2
            game.endRound(.timeUp)
            check("one point isn't enough for a match to two", !game.matchOver && game.scores[1] == 1)
            for _ in 0..<(60 * 12) where game.phase == .ended { game.update(dt: dt, playerCmd: nil) }
            game.phase = .live
            game.endRound(.timeUp)
            check("two is", game.matchOver && game.scores[1] == 2)
            game.highlights.removeAll()
            game.phaseTime = 0
            check("the results don't wait yet", game.resultsTime == 0)
            game.update(dt: 1, playerCmd: nil)
            check("the final scoreboard counts toward the lobby", game.matchResultsShowing && game.resultsTime == 1, "\(game.resultsTime)")
            game.settings = MatchSettings()
            game.startMatch()
            check("a new match starts the count again", game.resultsTime == 0 && !game.matchOver)
        }

        // Spectating with few left --------------------------------------------------------------------
        do {
            let presenter = Presenter(game: game, renderer: renderer, staticItems: [])
            let frame = RenderFrame()
            let p = freshRound()
            for s in game.soldiers where s.team == p.team && s !== p { s.alive = false }
            let mate = game.soldiers.first { $0.team == p.team && $0 !== p }!
            mate.alive = true
            p.alive = false
            presenter.spectateMode = .firstPerson
            func show() { presenter.buildFrame(frame, dt: 1 / 60) }
            presenter.spectateNext()
            show()
            check("one teammate left: that's who it watches", presenter.spectateStatus.subject === mate)
            presenter.spectateNext()
            show()
            check("against bots, next goes on to the other team", presenter.spectateStatus.subject?.team != p.team && presenter.spectateStatus.canSwitch)
            presenter.spectateNext(-1)
            show()
            check("and previous comes back", presenter.spectateStatus.subject === mate)
            game.role = .host
            presenter.spectateNext()
            show()
            check("online, it stays with the last teammate", presenter.spectateStatus.subject === mate && !presenter.spectateStatus.canSwitch)
            game.role = .offline
            presenter.spectateNext()
            show()
            let enemy = presenter.spectateStatus.subject
            mate.alive = false
            enemy?.alive = false
            show()
            check("when someone watched dies it still prefers teammates or whoever's left", presenter.spectateStatus.subject?.alive == true)
            game.startMatch()
        }

        // Dying: the view stays in the head and goes down with it -------------------------------------
        do {
            let presenter = Presenter(game: game, renderer: renderer, staticItems: [])
            let frame = RenderFrame()
            let p = freshRound()
            presenter.spectateMode = .firstPerson
            func show(_ frames: Int = 1) { for _ in 0..<frames { presenter.buildFrame(frame, dt: 1 / 60) } }
            show(30)
            let standing = frame.eye
            check("alive, the view is level", frame.roll == 0 && abs(standing.y - p.viewEye.y) < 0.01)
            let killer = game.soldiers.first { $0.team != p.team }!
            game.kill(p, by: killer, weapon: "test", headshot: true)
            show(1)
            check("the moment they die the view has not jumped anywhere", length(frame.eye - standing) < 0.12, "\(length(frame.eye - standing)) m")
            show(20)
            presenter.cycleSpectateMode()
            presenter.cycleSpectateMode()
            presenter.cycleSpectateMode()
            check("nothing pressed moves the view on while they fall", presenter.falling && presenter.spectateMode == .firstPerson && presenter.spectateStatus.falling)
            let mine = game.soldiers.firstIndex { $0 === p }!
            check("dead, they look out of their own head: their body isn't drawn in front of them, and there is no gun",
                  !frame.skins[mine].visibleInScene && frame.vmSkins.isEmpty && frame.vmItems.isEmpty && presenter.spectateStatus.subject == nil)
            show(80)
            let fallen = frame.eye
            check("the view goes down with them to the ground", fallen.y < standing.y - 0.9 && fallen.y >= p.pos.y + 0.1 && length(float2(fallen.x - p.pos.x, fallen.z - p.pos.z)) < 2.2, "\(standing.y) to \(fallen.y)")
            check("and tips over as the head does", abs(frame.roll) > 0.05 || abs(frame.pitch) > 0.3, "roll \(frame.roll), pitch \(frame.pitch)")
            show(60)
            check("after two seconds it moves on to someone alive", !presenter.falling && presenter.spectateStatus.subject?.alive == true && frame.roll == 0 && frame.skins[mine].visibleInScene)
            game.startMatch()
        }

        // Territory: classes instead of buying, ground taken by standing on it, and coming back to life on it.
        do {
            let t = Game(map: GameMap(id: .zarichne))
            t.settings.setBotCount(2, team: .attackers)
            t.settings.setBotCount(2, team: .defenders)
            t.setupTeams(player: CharacterRoster.fallback, name: "Tester")
            check("the maps that say they are territory maps are the ones with areas", MapID.allCases.allSatisfy { $0.isTerritory == !GameMap(id: $0).areas.isEmpty })
            t.startMatch()
            check("each team starts with a hundred points for every point the lobby is set to: 800 as it comes", t.tickets == [800, 800] && Game.ticketsPerPoint == 100, "\(t.tickets)")
            t.settings.pointsToWin = 10
            t.startMatch()
            check("1000 at ten", t.tickets == [1000, 1000] && t.pointsToWin == 1, "\(t.tickets)")
            t.settings.pointsToWin = 5
            t.startMatch()
            let p = t.player!
            check("a map with areas is a territory match, and 5 is 500 points", t.mode == .territory && t.areaOwner == [0, -1, -1, -1, -1, -1, 1] && t.tickets == [500, 500], "\(t.areaOwner)")
            check("nobody carries a charge or money matters", !t.soldiers.contains { $0.hasBomb })
            // Four classes, any of which can be taken at any time; the rifleman and the sniper each with one of two guns.
            check("four classes and seven guns to take them with: the rifleman's AKM or M4, the MP5, the M249, the sniper's FAL, M62 or .50",
                  SoldierClass.allCases.count == 4 && SoldierClass.choices == [.rifle, .carbine, .smg, .machineGun, .fal, .marksman, .fifty]
                  && SoldierClass.choices.allSatisfy { SoldierClass(gun: $0) != nil } && Game.upgradeChoice == 8)
            check("before choosing, a player is the rifleman with their team's own rifle", p.wantedGun == nil && p.wantedClass == .rifleman
                  && p.primary == WeaponDef.teamRifle(p.team), "\(p.primary.map { "\($0)" } ?? "none")")
            let bots = t.soldiers.filter { !$0.isPlayer }
            check("every bot has picked a class and a gun of it, and carries that gun", bots.allSatisfy { $0.wantedGun != nil && $0.primary == $0.classGun && $0.soldierClass == $0.wantedClass },
                  bots.map { "\($0.primary.map { "\($0)" } ?? "none")" }.joined(separator: " "))
            let picks = (0..<600).map { _ in t.botChoice() }
            check("bots take every class, the machine gun too, and both guns where there are two", Set(picks) == Set(SoldierClass.choices),
                  "\(Set(picks).count) of \(SoldierClass.choices.count)")
            check("the machine gun can be had from the start, for nothing", t.buy(4) && p.primary == .machineGun && p.wantedClass == .machineGunner && p.xp == 0 && p.advancesTaken == 0)
            check("light, as it is everywhere: a 50-round belt and two more besides", p.mag[0] == 50 && p.magazineSize(of: 0) == 50 && p.reserve[0] == 100,
                  "\(p.mag[0]) / \(p.reserve[0])")
            let target = t.soldiers.first { $0.team != p.team }!
            func hitFor(_ w: WeaponDef) -> Float {
                target.alive = true
                target.health = 100
                target.armor = 0
                t.applyDamage(target, from: p, weapon: w, zone: 1, distance: 0, dir: float3(0, 0, -1))
                return 100 - target.health
            }
            check("and 27 a hit, a little less than the full gun's 30", abs(hitFor(.machineGun) - 27) < 0.01 && WeaponDef.machineGun.damage == 27 && Game.fullMachineGunDamage == 30,
                  "\(hitFor(.machineGun))")
            check("only for the machine gunner: the others do what their guns do", abs(hitFor(.rifle) - 35) < 0.01 && abs(hitFor(.fal) - 39) < 0.01)
            check("a class is taken with its gun: the MP5 for the submachine gunner", t.buy(3) && p.primary == .smg && p.xp == 0)
            check("a class starts bare: no kevlar, no grenades, a plain pistol", p.armor == 0 && p.grenades == 0 && p.sidearm == .pistol && p.mag[0] == 30)
            check("nothing more without earning it", !t.buy(Game.upgradeChoice))
            t.earn(p, 3)
            check("an advance upgrades the class: kevlar first, and a bigger magazine", t.buy(Game.upgradeChoice) && p.armor == 100 && p.grenades == 0 && p.mag[0] == 40 && p.xp == 0, "\(p.mag[0])")
            check("the submachine gun gains ten rounds a magazine each time, and magazines to match", p.reserve[0] == 160 && Game.magazine(of: .smg, level: 4) == 70, "\(p.reserve[0])")
            check("the other guns gain a tenth", Game.magazine(of: .rifle, level: 1) == 33 && Game.magazine(of: .carbine, level: 2) == 36
                  && Game.magazine(of: .marksman, level: 4) == 7 && Game.magazine(of: .fal, level: 1) == 22)
            check("the M249's belt grows a quarter of the way to the full hundred with each", (0...4).map { Game.magazine(of: .machineGun, level: $0) } == [50, 62, 75, 87, 100]
                  && Game.reserve(of: .machineGun, level: 4) == 200)
            t.earn(p, 4)
            check("the next costs more", !t.buy(Game.upgradeChoice) && Game.advanceCost(taken: 1) == 5)
            t.earn(p, 1)
            check("upgrades are each class's own: the machine gunner is still light", t.buy(4) && p.primary == .machineGun && p.armor == 0 && p.mag[0] == 50)
            check("and its first upgrade gives it full damage", t.buy(Game.upgradeChoice) && p.mag[0] == 62 && p.armor == 100 && abs(hitFor(.machineGun) - 30) < 0.01,
                  "\(p.mag[0]), \(hitFor(.machineGun)) a hit")
            t.buy(3)
            for _ in 0..<3 { t.earn(p, 20); t.buy(Game.upgradeChoice) }
            check("then a grenade, the Desert Eagle, and a second grenade", p.primary == .smg && p.grenades == 2 && p.sidearm == .heavyPistol && p.armor == 100 && p.mag[0] == 70, "\(p.grenades) \(p.mag[0])")
            check("and that is all of them", !t.buy(Game.upgradeChoice))
            // The rifleman and the sniper: the gun is picked with the class, whichever side the player is on.
            check("the rifleman with the M4", t.buy(2) && p.primary == .carbine && p.wantedClass == .rifleman && p.mag[0] == 30)
            check("or with the AKM", t.buy(1) && p.primary == .rifle && p.wantedClass == .rifleman)
            check("the sniper with the FAL", t.buy(5) && p.primary == .fal && p.wantedClass == .sniper && p.mag[0] == 20 && p.reserve[0] == 60)
            t.earn(p, 20)
            check("the sniper upgraded with the FAL", t.buy(Game.upgradeChoice) && p.mag[0] == 22 && p.armor == 100)
            check("or with the M62, which shares the class's upgrades", t.buy(6) && p.primary == .marksman && p.wantedClass == .sniper && p.armor == 100 && p.mag[0] == 6,
                  "\(p.mag[0])")
            check("or with the .50, five in it and seven to load however far the class is upgraded", t.buy(7) && p.primary == .fifty && p.wantedClass == .sniper
                  && p.mag[0] == 5 && p.reserve[0] == 7 && p.magazineSize(of: 0) == 5, "\(p.mag[0])/\(p.reserve[0])")
            p.reserve[0] = 3
            t.resupply(p)
            check("and a kill hands it two more", p.reserve[0] == 5, "\(p.reserve[0])")
            t.resupply(p)
            t.resupply(p)
            check("never past the seven it comes with", p.reserve[0] == 7, "\(p.reserve[0])")
            check("choices past the seven aren't classes", !t.buy(9) && !t.buy(0))
            check("back to the M62", t.buy(6) && p.primary == .marksman)
            for s in t.soldiers { s.brain = nil }
            t.phase = .live
            var areasEarned = 0
            t.onCareer = { if $0 == .capture { areasEarned += 1 } }
            // Ammunition: pistols never run dry, and the main gun is fed by kills.
            p.slot = 1
            p.drawT = 0
            p.mag[1] = 0
            let pistolRounds = p.reserve[1]
            for _ in 0..<300 { t.update(dt: dt, playerCmd: UserCmd(yaw: p.yaw, pitch: 0, reload: true)) }
            check("a pistol reloads from nothing and uses nothing up", p.mag[1] == p.magazineSize(of: 1) && p.reserve[1] == pistolRounds, "\(p.mag[1]) / \(p.reserve[1])")
            p.slot = 0
            p.reserve[0] = 3
            let fed = t.soldiers.first { $0.team != p.team }!
            t.kill(fed, by: p, weapon: "test", headshot: false)
            check("a kill hands the killer a magazine for their main gun", p.reserve[0] == 3 + p.magazineSize(of: 0), "\(p.reserve[0])")
            p.reserve[0] = 10_000
            t.kill(fed, by: p, weapon: "test", headshot: false)
            check("but never past what they could carry", p.reserve[0] == 10_000)
            // Ten enemies killed without dying earn a flashbang.
            p.streak = 0
            p.flashbangs = 0
            func down() {
                fed.alive = true
                t.kill(fed, by: p, weapon: "test", headshot: false)
            }
            for _ in 0..<9 { down() }
            check("nine kills without dying earn nothing yet", p.flashbangs == 0 && p.streak == 9, "\(p.streak) in a row")
            down()
            check("the tenth earns a flashbang, and everyone is told", p.flashbangs == 1 && t.killFeed.last?.weapon == "earned" && t.killFeed.last?.killer == p.name, t.killFeed.last?.weapon ?? "")
            for _ in 0..<25 { down() }
            check("another ten earn another, and two is all that can be held", p.flashbangs == Game.maxFlashbangsEarned && p.streak == 35)
            t.kill(p, by: fed, weapon: "test", headshot: false)
            check("dying starts the count again, but what was earned is kept", p.streak == 0 && p.flashbangs == 2)
            p.alive = true
            p.health = 100
            p.flashbangs = 0
            // (8, the flashbang in a round-based match, is the upgrade here.)
            check("no flashbangs are sold in a territory match", Game.upgradeChoice == 8 && !t.buy(9) && p.flashbangs == 0)
            // The gunsmith works here too, on the class's gun, paid for with what kills and areas earn.
            do {
                let gun = p.classGun, kept = SoldierClass.choice(of: gun)!
                let earned = p.money
                check("kills pay money in a territory match too", earned >= Game.territoryKillPay, "$\(earned)")
                p.money = 2000
                let bought = t.buy(Game.modCode(slot: 0, part: .barrel, value: 1))
                check("the gunsmith works on the class's gun", bought && p.classGunMods[kept].barrel == 1 && p.money == 2000 - GunPart.price(.barrel, level: 1))
                check("and the gun in hand, if it is that gun", p.primary != gun || p.mods[0].barrel == 1)
                t.equip(p)
                check("and the class's gun comes with the work each life", p.primary == gun && p.mods[0].barrel == 1)
                t.buy(5)
                check("the work is the gun's: the sniper's FAL has none of what the M62 has", gun == .marksman && t.gunsmithTarget(p, slot: 0)?.kind == .fal
                      && t.gunsmithTarget(p, slot: 0)?.mods.barrel == 0)
                t.buy(6)
                p.money = 0
                check("but not without the money", !t.buy(Game.modCode(slot: 0, part: .barrel, value: 2)) && p.classGunMods[kept].barrel == 1)
            }
            fed.alive = true
            fed.health = 100
            fed.pos = t.map.defenderSpawns[0]
            p.mag[0] = 0
            p.reserve[0] = 5
            p.drawT = 0
            for _ in 0..<360 { t.update(dt: dt, playerCmd: UserCmd(yaw: p.yaw, pitch: 0, reload: true)) }
            check("and the main gun's rounds are still used up", p.mag[0] == 5 && p.reserve[0] == 0, "\(p.mag[0]) / \(p.reserve[0])")
            // Alone in the farmsteads, the tester takes them.
            let farm = t.map.areas[1].box.center
            p.pos = float3(farm.x, 0, farm.z + 4)
            for _ in 0..<Int(Game.captureTime * 0.5 * 60) { t.update(dt: dt, playerCmd: UserCmd(yaw: p.yaw, pitch: 0)) }
            check("standing in an area starts taking it", t.areaCapturer[1] == p.team.rawValue && t.areaProgress[1] > 0.3 && t.areaOwner[1] == -1, "\(t.areaProgress[1])")
            let enemy = t.soldiers.first { $0.team != p.team }!
            enemy.pos = float3(farm.x, 0, farm.z - 4)
            let before = t.areaProgress[1]
            for _ in 0..<60 { t.update(dt: dt, playerCmd: UserCmd(yaw: p.yaw, pitch: 0)) }
            check("an enemy in it stops that", abs(t.areaProgress[1] - before) < 0.01)
            enemy.pos = t.map.defenderSpawns[0]
            for _ in 0..<Int(Game.captureTime * 60) { t.update(dt: dt, playerCmd: UserCmd(yaw: p.yaw, pitch: 0)) }
            check("left alone there, the area is theirs", t.areaOwner[1] == p.team.rawValue, "\(t.areaOwner)")
            check("and taking it earns experience toward their level", areasEarned == 1, "\(areasEarned)")
            // Points: none while both sides hold ground. The tester's side holds two, theirs one.
            let pointsBefore = t.tickets
            for _ in 0..<Int(20 * 60) { t.update(dt: dt, playerCmd: UserCmd(yaw: p.yaw, pitch: 0)) }
            let lost = [pointsBefore[0] - t.tickets[0], pointsBefore[1] - t.tickets[1]]
            check("nobody loses points while both sides hold ground", lost == [0, 0], "\(lost)")
            t.areaOwner = t.areaOwner.map { _ in p.team.rawValue }
            let from = t.tickets
            for _ in 0..<Int(10 * 60) {
                // (Held for them: the other side would be back on its ground within seconds.)
                for i in t.areaOwner.indices { (t.areaOwner[i], t.areaProgress[i]) = (p.team.rawValue, 0) }
                t.update(dt: dt, playerCmd: UserCmd(yaw: p.yaw, pitch: 0))
            }
            check("a side with no ground left loses 100 every ten seconds, and the match goes on", abs(from[p.team.other.rawValue] - t.tickets[p.team.other.rawValue] - 100) < 0.5
                  && t.tickets[p.team.rawValue] == from[p.team.rawValue] && !t.matchOver, "\(from) \(t.tickets)")
            t.kill(enemy, by: p, weapon: "test", headshot: false)
            t.areaOwner = t.areaOwner.map { _ in p.team.rawValue }
            for _ in 0..<Int((Game.waveTime * 2 + 1) * 60) { t.update(dt: dt, playerCmd: UserCmd(yaw: p.yaw, pitch: 0)) }
            let end = enemy.team == .attackers ? t.map.attackerSpawns : t.map.defenderSpawns
            check("and its dead still come back, at their own end", enemy.alive && end.contains { length($0 - enemy.pos) < 12 }, "\(enemy.alive) \(enemy.pos)")
            t.areaOwner = t.areaOwner.map { _ in p.team.rawValue }
            t.tickets[p.team.other.rawValue] = 0.05
            let roundBefore = t.scores
            for _ in 0..<60 { t.update(dt: dt, playerCmd: UserCmd(yaw: p.yaw, pitch: 0)) }
            check("a team with no points left loses the match", t.matchOver && t.scores[p.team.rawValue] == roundBefore[p.team.rawValue] + 1, t.bannerSub)
            t.startMatch()
            for s in t.soldiers { s.brain = nil }
            t.phase = .live
            t.areaOwner[1] = p.team.rawValue
            t.buy(6)
            t.equip(p)
            // Dead, they come back with the next wave, in the area just taken, as the class they asked for.
            t.buy(3)
            check("a class chosen in play waits for the next life", p.primary == .marksman)
            t.kill(p, by: enemy, weapon: "test", headshot: false)
            check("no gun is left on the ground", t.worldWeapons.isEmpty)
            for _ in 0..<Int((Game.waveTime + 1) * 60) { t.update(dt: dt, playerCmd: nil) }
            check("the dead come back with the wave, on ground their team took",
                  p.alive && t.map.areas[1].box.contains(p.pos) && p.primary == .smg, "\(p.alive) \(p.pos)")
            check("only ground their team holds can be picked", !t.buy(14) && t.buy(11))
            t.kill(p, by: enemy, weapon: "test", headshot: false)
            for _ in 0..<Int((Game.waveTime + 1) * 60) { t.update(dt: dt, playerCmd: nil) }
            check("or in the area they picked on the map", p.alive && t.map.areas[0].box.contains(p.pos), "\(p.pos)")
            // Killed just before a wave, they still get their two seconds of watching themselves fall.
            t.waveTimer = 0.5
            t.kill(p, by: enemy, weapon: "test", headshot: true)
            for _ in 0..<60 { t.update(dt: dt, playerCmd: nil) }
            check("someone killed as a wave goes watches their fall first", !p.alive && t.waveTimer > 5)
            for _ in 0..<75 { t.update(dt: dt, playerCmd: nil) }
            check("and follows it two seconds after dying", p.alive)
            for i in t.areaOwner.indices { t.areaOwner[i] = p.team.rawValue }
            t.update(dt: dt, playerCmd: nil)
            check("holding every area doesn't win the match by itself", t.phase == .live && !t.matchOver)
            t.tickets[p.team.other.rawValue] = 0.01
            t.update(dt: dt, playerCmd: nil)
            check("holding every area until their points are gone does", t.phase == .ended && t.matchOver && t.scores[p.team.rawValue] == 1, t.bannerSub)
            var packet = SnapshotPacket()
            t.fillNetState(&packet)
            var reader = ByteReader(packet.encode())
            _ = reader.header()
            let back = SnapshotPacket(&reader, previous: [])
            check("the areas go over the network", back?.areas == packet.areas && packet.areas.count == 7 && back?.ticketsA == packet.ticketsA)
        }

        // Hills: Timberfall's ground rises and falls, and soldiers, shots and bots all go by it.
        do {
            let t = Game(map: GameMap(id: .timberfall))
            t.settings.setBotCount(1, team: .attackers)
            t.settings.setBotCount(1, team: .defenders)
            t.setupTeams(player: CharacterRoster.fallback, name: "Tester")
            t.startMatch()
            for s in t.soldiers { s.brain = nil }
            t.phase = .live
            let p = t.player!
            let land = t.map.terrain!
            let area = t.map.playArea
            func stand(_ x: Float, _ z: Float) {
                p.pos = t.map.onGround(x, z)
                p.vel = .zero
                p.onGround = true
            }
            func walk(_ frames: Int, yaw: Float, jumpEvery: Int? = nil) {
                p.yaw = yaw
                for i in 0..<frames {
                    var c = UserCmd(forward: 1, yaw: yaw, pitch: 0)
                    if let n = jumpEvery, i % n == 0 { c.jump = true }
                    t.update(dt: dt, playerCmd: c)
                }
            }
            check("the forest is twice the village's ground, with seven areas and hills", (area.max.x - area.min.x) * (area.max.z - area.min.z) >= 1.95 * 168 * 132
                  && t.mode == .territory && t.map.areas.count == 7 && land.maxHeight > 12, "highest \(land.maxHeight)")
            // Up the track to the fire tower. Yaw 0 looks north.
            stand(10.5, -30)
            let foot = p.pos
            walk(110, yaw: 0)
            check("a soldier walks up a hill with their feet on it", p.pos.z < foot.z - 5 && p.pos.y > foot.y + 0.8 && abs(p.pos.y - land.height(p.pos.x, p.pos.z)) < 0.03 && p.onGround, "\(foot) to \(p.pos)")
            // The rock step on that hill's east face, come at from below along a line no tree stands on.
            var lane: Float?
            for z in [-51, -50, -52, -49, -53, -48, -54] as [Float] where lane == nil {
                var clear = true
                t.world.eachSolid(x0: 27, x1: 39, z0: z - 0.9, z1: z + 0.9) { s in
                    if s.max.x > 27 && s.min.x < 39 && s.max.z > z - 0.9 && s.min.z < z + 0.9 { clear = false }
                }
                if clear { lane = z }
            }
            if let z = lane {
                let low = land.height(33.5, z), high = land.height(28.5, z)
                stand(37.5, z)
                walk(150, yaw: .pi / 2)
                check("a rock step is a wall from below", high - low > 2 && p.pos.x > 30.6 && p.pos.y < low + (high - low) * 0.5, "\(p.pos), step \(low) to \(high)")
                // (Its ends taper out, and those are the way round: this is the middle of it.)
                walk(200, yaw: .pi / 2, jumpEvery: 24)
                check("and jumping at it gets nobody up", p.pos.x > 30.2 && p.pos.y < low + (high - low) * 0.6, "\(p.pos)")
            } else {
                check("there is a clear way to the rock step", false)
            }
            // The bank round the valley: set down half way up it, they slide to its foot.
            stand(124.6, -40)
            for _ in 0..<180 { t.update(dt: dt, playerCmd: UserCmd(yaw: 0, pitch: 0)) }
            check("nobody stands on the bank round the valley", p.pos.x < 122.8 && p.onGround, "\(p.pos)")
            let west = t.map.onGround(-14, -50) + float3(0, 1.6, 0), east = t.map.onGround(40, -50) + float3(0, 1.6, 0)
            check("a hill hides what is behind it", !t.world.lineOfSight(west, east))
            let down = t.world.raycast(origin: float3(46, 30, 4), dir: float3(0, -1, 0), maxT: 60)
            check("a shot at the ground hits it", down.map { abs(30 - $0.t - land.height(46, 4)) < 0.05 } ?? false)
            check("bots can find their way from one end to the other", t.nav.findPath(from: t.map.attackerSpawns[0], to: t.map.defenderSpawns[0]) != nil)
            check("trees are in the way: their trunks are solid", t.world.solids.count > 500, "\(t.world.solids.count) solids")
        }

        // Voice chat: speech survives being packed up and sent, and stale or doubled packets are thrown away. None of
        // this opens a microphone or makes a sound.
        do {
            // A second of something like a voice: a low note with overtones, rising and falling four times.
            let speech: [Float] = (0..<48000).map { i in
                let t = Double(i) / 48000
                return Float((0.25 * sin(2 * .pi * 140 * t) + 0.12 * sin(2 * .pi * 560 * t) + 0.08 * sin(2 * .pi * 1900 * t)) * (0.55 + 0.45 * sin(2 * .pi * 4 * t)))
            }
            let talker = VoiceChat(audio: nil), listener = VoiceChat(audio: nil)
            talker.speakForTest(speech)
            let packets = talker.takeOutgoing()
            let bits = packets.reduce(0) { $0 + $1.opus.count } * 8
            check("a second of talk is fifty small packets", packets.count == 50 && packets.allSatisfy { $0.opus.count < 200 }, "\(packets.count), largest \(packets.map(\.opus.count).max() ?? 0) bytes")
            check("at about 24 kilobits a second", bits > 12000 && bits < 40000, "\(bits) bits")
            check("numbered in order", packets.map(\.seq) == Array(1...50))
            if packets.count == 50 {
                var r = ByteReader(packets[3].encode())
                _ = r.header()
                check("a voice packet survives the trip", VoicePacket(&r) == packets[3])
                var short = ByteReader(packets[3].encode().dropLast(5))
                _ = short.header()
                check("and a cut-off one is refused", VoicePacket(&short) == nil)
                // What comes out the other end: as long as what went in, as loud, and still the same notes.
                var out: [Float] = []
                if let decoder = VoiceDecoder() {
                    decoder.gain = 1
                    for p in packets {
                        if let b = decoder.decode(p.opus), let x = b.floatChannelData?[0] { out.append(contentsOf: UnsafeBufferPointer(start: x, count: Int(b.frameLength))) }
                    }
                }
                func power(_ x: [Float], _ hz: Double) -> Float {
                    var re: Float = 0, im: Float = 0
                    for (i, v) in x.enumerated() {
                        let a = Float(2 * .pi * hz * Double(i) / 48000)
                        re += v * cos(a)
                        im += v * sin(a)
                    }
                    return (re * re + im * im).squareRoot() / Float(Swift.max(x.count, 1))
                }
                let voice = power(out, 140), overtone = power(out, 560), elsewhere = power(out, 3100)
                check("the voice comes out the other end", out.count > 46000 && voice > 0.02 && overtone > 0.008 && elsewhere < voice * 0.1,
                      String(format: "%d samples, 140 Hz %.3f, 560 Hz %.3f, 3100 Hz %.4f", out.count, voice, overtone, elsewhere))
                // The listener: one packet lost, one doubled, one late.
                var now = 100.0
                for (i, p) in packets.enumerated() where i != 20 {
                    listener.receive(p, now: now)
                    if i == 10 {
                        listener.receive(p, now: now)
                        listener.receive(packets[5], now: now)
                    }
                    now += 0.02
                    listener.update(now: now)
                }
                check("each packet is played once, and a lost one doesn't stop it", listener.statsPackets == 49 && listener.statsDropped == 2 && listener.statsFrames > 45000,
                      "\(listener.statsPackets) played, \(listener.statsDropped) dropped, \(listener.statsFrames) samples")
                check("the listener knows who is talking, and when they stop", listener.talkers(now: now) == [0] && listener.talkers(now: now + 1).isEmpty)
                // And through the game's own sound engine, rendered to memory rather than to the speakers.
                let engine = AudioSystem(offline: true)
                let quiet = engine.measure(seconds: 0.2).rms
                let player = VoiceChat(audio: engine)
                var at = 200.0
                for p in packets {
                    player.receive(p, now: at)
                    at += 0.02
                    player.update(now: at)
                }
                let loud = engine.measure(seconds: 1.0)
                check("a voice plays through the game's sound engine", quiet < 0.0005 && loud.rms > 0.02 && loud.peak <= 1.0,
                      String(format: "silence %.4f, voice %.3f rms, %.2f peak", quiet, loud.rms, loud.peak))
                player.stop()
                let muted = VoiceChat(audio: nil)
                muted.enabled = false
                muted.receive(packets[0], now: now)
                check("with voice off nothing is played", muted.statsPackets == 0 && muted.talkers(now: now).isEmpty)
            }
            // A microphone at another rate with two channels: brought to one channel at 48 kHz on the way in.
            if let stereo = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2), let buffer = AVAudioPCMBuffer(pcmFormat: stereo, frameCapacity: 4410),
               let encoder = VoiceEncoder(), let channels = buffer.floatChannelData {
                var made = 0
                for block in 0..<10 {
                    buffer.frameLength = 4410
                    for i in 0..<4410 {
                        let v = Float(0.2 * sin(2 * .pi * 200 * Double(block * 4410 + i) / 44100))
                        channels[0][i] = v
                        channels[1][i] = v
                    }
                    made += encoder.feed(buffer).count
                }
                check("a 44.1 kHz stereo microphone still makes fifty packets a second", made >= 48 && made <= 50, "\(made)")
            } else {
                check("a 44.1 kHz stereo microphone still makes fifty packets a second", false, "couldn't set up")
            }
        }

        check("an invitation link gives the address to join", AppDelegate.inviteAddress(in: "slipstream://join/203.0.113.7:27778\n") == "203.0.113.7:27778"
              && AppDelegate.inviteAddress(in: "slipstream://join/my-mac.example.net") == "my-mac.example.net")
        let said = GameView.inviteText(link: "https://example.com/strike")
        check("the invitation says how to join, how to update and how to install, in that order",
              said.contains("https://example.com/strike") && said.contains("UPDATE FROM HOST") && said.contains("Applications") && said.contains("Open Anyway")
              && (said.range(of: "Open the invitation")?.lowerBound ?? said.endIndex) < (said.range(of: "UPDATE FROM HOST")?.lowerBound ?? said.startIndex)
              && (said.range(of: "UPDATE FROM HOST")?.lowerBound ?? said.endIndex) < (said.range(of: "Download it here")?.lowerBound ?? said.startIndex), "\(said.count) characters")
        check("and nothing else gets through it", AppDelegate.inviteAddress(in: "slipstream://join/") == nil && AppDelegate.inviteAddress(in: "http://example.com") == nil
              && AppDelegate.inviteAddress(in: "slipstream://join/1.2.3.4/../x; rm") == "1.2.3.4")

        // Joining at any time: what the host tells someone arriving part way through, and what a game master match says.
        do {
            var items: [LootSyncPacket.Item] = []
            for i in 0..<100 { items.append(.init(index: UInt32(i * 3), type: UInt8(i % 12), gun: UInt8(i % 11), count: UInt16(i), taken: i % 2 == 0, pos: float3(Float(i), 1, -2), mods: UInt16(i * 37 % 512))) }
            let parts = LootSyncPacket.parts(matchId: 7, seq: 900, items: items)
            var back: [LootSyncPacket.Item] = []
            var whole = true
            for p in parts {
                var r = ByteReader(p.encode())
                guard r.header() == .lootSync, let q = LootSyncPacket(&r), q.matchId == 7, q.seq == 900, Int(q.parts) == parts.count else { whole = false; continue }
                back += q.items
            }
            check("a royale's loot goes to a late joiner in parts that come back whole", whole && back == items && parts.count == 3 && parts.allSatisfy { $0.encode().count < 1100 },
                  "\(parts.count) parts, largest \(parts.map { $0.encode().count }.max() ?? 0) bytes")
            var l = LobbyPacket()
            l.gameMaster = true
            l.loading = true
            l.nextTitle = "CHARGE ON FOUNDRY"
            l.nextDetail = "First to 4 rounds"
            l.players = [.init(name: "A", characterId: "rook", isHost: true)]
            var r = ByteReader(l.encode())
            check("the lobby says when the game master's next match is loading, and that it counts", r.header() == .lobby && LobbyPacket(&r) == l)
            check("only an address the internet can reach counts as the router's", PortMapper.isPublic([203, 0, 113, 7]) && !PortMapper.isPublic([192, 168, 1, 1])
                  && !PortMapper.isPublic([10, 0, 0, 1]) && !PortMapper.isPublic([100, 72, 3, 4]) && !PortMapper.isPublic([172, 20, 0, 1]))
            var soldier = SoldierProfile(name: "Test")
            var step = MatchLedger.Step()
            step.kills = 20
            step.badges = ["br_20_bomb"]
            var this = Set<String>()
            let byHand = soldier.apply(step, mode: .royale, this: &this, badges: false)
            let mastered = soldier.apply(step, mode: .royale, this: &this, badges: true)
            check("a match set up by hand earns no badges, the game master's do; both go on the record",
                  byHand.isEmpty && mastered.map(\.id) == ["br_20_bomb"] && soldier.record(.royale).kills == 40)
        }

        // Aiming down the sights: every gun, its own recoil pattern aimed (the same every time), and from the hip a looser
        // kick that's different each time.
        do {
            /// One magazine's worth (or 12 taps of a handgun) without pulling against it: the view's recoil after each shot.
            func spray(_ kind: WeaponKind, aimed: Bool) -> [float2] {
                let p = freshRound()
                p.give(kind)
                p.drawT = 0
                p.recoil = .zero
                p.heat = 0
                if aimed {
                    var c = UserCmd()
                    c.scopeToggle = true
                    step(c)
                    step(frames: Int(WeaponDef.def(kind).aim.time * 60) + 3)
                }
                let w = WeaponDef.def(kind)
                let shots = w.automatic ? Swift.min(w.magazine, 30) : 12
                var path: [float2] = []
                var last = p.mag[p.slot]
                var frames = 0
                // Where the next shot goes, from where the spray began: the view itself (aimed, the kicks go into it,
                // some still to come in) and the hip's recoil on top of it.
                p.viewKick = .zero
                let yaw0 = p.yaw, pitch0 = p.pitch
                while path.count < shots && frames < 60 * 20 {
                    var c = UserCmd()
                    c.fire = w.automatic || frames % Int(ceil(w.interval * 60) + 2) == 0
                    step(c)
                    frames += 1
                    if p.mag[p.slot] < last {
                        let f = Game.recoilFollow(adsT: p.adsT)
                        path.append(float2(wrapAngle(p.yaw - yaw0) - p.viewKick.x, p.pitch - pitch0 + p.viewKick.y) + p.recoil * f)
                    }
                    last = p.mag[p.slot]
                }
                p.yaw = yaw0
                p.pitch = pitch0
                step(frames: 30)
                return path
            }
            for kind in [WeaponKind.rifle, .carbine, .smg, .machineGun, .pistol, .heavyPistol] {
                let w = WeaponDef.def(kind)
                let p = freshRound()
                p.give(kind)
                p.drawT = 0
                p.vel = .zero
                let hip = game.currentSpread(p)
                var c = UserCmd()
                c.scopeToggle = true
                step(c)
                step(frames: 2)
                let early = p.adsT
                step(frames: Int(w.aim.time * 60) + 3)
                check("\(w.name) aims down its sights", p.scoped && early > 0 && early < 1 && p.adsT == 1, String(format: "%.2f then %.2f", early, p.adsT))
                let aimed = game.currentSpread(p)
                check("\(w.name) is tighter aimed", aimed < hip * 0.6, String(format: "%.4f against %.4f", aimed, hip))
                p.reloadT = 0
                p.mag[p.slot] = 1
                var r = UserCmd()
                r.reload = true
                step(r)
                check("\(w.name) lowers the sights to reload and keeps aiming", p.reloadT > 0 && p.scoped)
                step(frames: Int(w.reloadTime * 60) + Int(w.aim.time * 60) + 4)
                check("\(w.name) comes back up after the reload", p.adsT == 1)
                step(c)
                check("\(w.name) toggles back to the hip", !p.scoped)

                let a1 = spray(kind, aimed: true), a2 = spray(kind, aimed: true)
                let h1 = spray(kind, aimed: false), h2 = spray(kind, aimed: false)
                let n = Swift.min(a1.count, a2.count, h1.count, h2.count)
                func apart(_ x: [float2], _ y: [float2]) -> Float { (0..<n).map { length(x[$0] - y[$0]) }.max() ?? 0 }
                let reach = a1.map { length($0) }.max() ?? 1
                let aimedApart = apart(a1, a2) / reach, hipApart = apart(h1, h2) / Swift.max(h1.map { length($0) }.max() ?? 1, 1e-6)
                // (The M249 bucks aimed, never quite the same twice: `Aim.jitter`.)
                let bucks = w.aim.jitter > 0.2
                check("\(w.name) aimed sprays follow the same pattern", n >= 10 && aimedApart < (bucks ? 0.8 : 0.15), String(format: "%d shots, %.0f%% apart", n, aimedApart * 100))
                check("\(w.name) hip sprays differ more", w.automatic && w.aim.side > 0 && !bucks ? hipApart > aimedApart : true, String(format: "%.0f%% apart from the hip", hipApart * 100))
                // Down the sights the rounds go where the sights point: a quarter of a degree of scatter at most, after the
                // longest burst (the M249 alone bucks more, standing).
                let worstAimed = w.spreadBase * w.aim.spread + w.heatMax * w.aim.heat
                if !bucks {
                    check("\(w.name) aimed puts its rounds where its sights point", worstAimed < 0.0046, String(format: "%.2f degrees of scatter at most", worstAimed * 180 / .pi))
                }
                if kind == .smg {
                    let top = a1.last ?? .zero, aside = (a1.map { abs($0.x) }.max() ?? 0) * 180 / .pi
                    check("the MP5 aimed climbs straight up, about 10 degrees a magazine, never aside", top.y * 180 / .pi > 9 && aside < 0.03
                          && (h1.map { abs($0.x) }.max() ?? 1) < 0.0005, String(format: "%.1f degrees up, %.2f aside at most", top.y * 180 / .pi, aside))
                }
                if kind == .machineGun {
                    // Standing it is wild; crouched it settles right down.
                    let standing = worstAimed, crouched = worstAimed * w.aim.crouch
                    check("the M249 is wild standing, aimed: over a degree of scatter after a long burst and a kick that bucks", standing > 0.0175
                          && w.aim.jitter >= 0.4 && w.aim.kick > 1.2, String(format: "%.2f degrees", standing * 180 / .pi))
                    check("and far steadier crouched: a quarter of the scatter and under half the kick", crouched < 0.0075 && w.aim.crouchKick < 0.5,
                          String(format: "%.2f degrees", crouched * 180 / .pi))
                }
                // For the pattern charts: where each shot of the aimed and hip sprays went, in degrees from the start.
                func line(_ x: [float2]) -> String { x.map { String(format: "%.3f,%.3f", -$0.x * 180 / .pi, $0.y * 180 / .pi) }.joined(separator: " ") }
                print("pattern \(kind) aimed \(line(a1))")
                print("pattern \(kind) hip \(line(h1))")
                print("pattern \(kind) hip2 \(line(h2))")
            }
            let p = freshRound()
            p.give(.marksman)
            p.drawT = 0
            var c = UserCmd()
            c.scopeToggle = true
            step(c)
            step(frames: 20)
            c.scopeToggle = false
            c.fire = true
            step(c)
            check("the marksman's scope still comes off the eye to work the bolt", !p.scoped)
        }

        // A made character: sent as a few dozen bytes, worn by id, on the side it chose, and built the same everywhere.
        do {
            var look = CharacterLook.presets[2].1
            look.team = .defenders
            look.headgear = .helmetAndHeadset
            look.hairCut = -1
            look["nose_length"] = 0.5
            look["feminine"] = 1
            let id = look.id
            check("a made character's look survives being sent", CharacterLook(id: id)?.id == id && CharacterLook(id: id)?.headgear == look.headgear, "\(id.count) characters")
            check("a made character is small enough for a packet's string", id.utf8.count < 255)
            check("a made character fights on the side they chose", CharacterRoster.character(id: id)?.team == .defenders)
            let rig = renderer.rig
            if let kit = rig.custom {
                let t0 = Date()
                let full = rig.outfit(id: id)
                let ms = Date().timeIntervalSince(t0) * 1000
                check("a made character is built from their look", full != nil, String(format: "%.0f ms", ms))
                check("and has lighter versions for far away", rig.outfit(id: id, distance: 30) !== full)
                check("and first-person arms in their side's colours", rig.arms(id: id) != nil)
                check("every slider in the creator does something", CharacterLook.sliderIDs.allSatisfy { sid in kit.sliders.contains { $0.id == sid } },
                      "\(kit.sliders.count) sliders")
                // Their face moved: the same look without the nose changed is drawn differently.
                var plain = look
                plain["nose_length"] = 0
                // Built again with the pictures already loaded, as each move of a slider in the creator is.
                let t1 = Date()
                let again = rig.outfit(id: plain.id)
                let rebuild = Date().timeIntervalSince(t1) * 1000
                check("a look is rebuilt quickly enough to follow a slider", rebuild < 120, String(format: "%.0f ms", rebuild))
                if let a = full, let b = again {
                    let n = a.vertexBuffer.length / MemoryLayout<Float>.size
                    let pa = a.vertexBuffer.contents().bindMemory(to: Float.self, capacity: n)
                    let pb = b.vertexBuffer.contents().bindMemory(to: Float.self, capacity: n)
                    var moved = 0
                    for i in stride(from: 0, to: n, by: 12) where abs(pa[i] - pb[i]) + abs(pa[i + 1] - pb[i + 1]) + abs(pa[i + 2] - pb[i + 2]) > 1e-4 { moved += 1 }
                    check("a slider moves the face", moved > 200, "\(moved) vertices")
                }
                var bare = look
                bare.headgear = .bare
                bare.hairCut = 2
                let parts = rig.outfit(id: bare.id)?.parts.count ?? 0, helmeted = full?.parts.count ?? 0
                check("bareheaded, the helmet comes off and the hair goes on", parts > 0 && parts != helmeted, "\(helmeted) parts, \(parts) bareheaded")
                // A ponytail is simulated: it has a chain down it, every version of it bends by the chain, and a helmet has none.
                let swinging = rig.outfit(id: bare.id), far = rig.outfit(id: bare.id, distance: 30)
                let bends = swinging?.parts.contains { $0.sways } == true && far?.parts.contains { $0.sways } == true
                check("a ponytail swings on a chain, near and far, and a helmet has none",
                      swinging?.hairChain?.points.count == Int(HAIR_SEGMENTS) + 1 && far?.hairChain != nil && bends && full?.hairChain == nil,
                      "\(swinging?.hairChain?.points.count ?? 0) points")
            } else {
                check("the made character's files are in the build", false)
            }
            // In a match, the made character's soldier wears it.
            let g = Game(map: map)
            g.setupTeams(player: CharacterRoster.made(look), name: "Maker")
            check("in a match, a made character plays for their side in their look",
                  g.player.team == .defenders && g.characterIDs[g.player.id] == id)
        }

        // Solid unless walk-through: nothing drawn on any map can be walked through but what is meant to be.
        // (`--leak-report` lists where, and what is walk-through on purpose.)
        check("nothing drawn on any map can be walked through but leaves, paint, water, doorways and windows", LeakReport.run(quiet: true))
        let lamps = LeakReport.darkLamps.values
        check("every lamp lights the room round it, its light out of its own lantern",
              lamps.reduce(0) { $0 + $1.lamps } >= 20 && lamps.allSatisfy { $0.dark == 0 },
              LeakReport.darkLamps.filter { $0.value.lamps > 0 }.map { "\($0.key.rawValue): \($0.value.dark) of \($0.value.lamps) dark" }.joined(separator: ", "))
        // ...and nothing collides where nothing is drawn: a parked car is as low over its bonnet and boot as it looks.
        let carWalls = LeakReport.carWalls.values
        check("parked cars collide as they are drawn, with no wall in the air over the bonnet or boot",
              carWalls.reduce(0) { $0 + $1.cars } > 50 && carWalls.allSatisfy { $0.walled == 0 },
              LeakReport.carWalls.map { "\($0.key.rawValue): \($0.value.walled) of \($0.value.cars)" }.joined(separator: ", "))

        // Bullets meet what is drawn (`ShotScene`), not the collision people bump into.
        do {
            let sc = ShotScene()
            sc.add(box: AABB(min: float3(4, 0, -1), max: float3(5, 2, 1)))
            sc.add(capsule: float3(0, 0, 6), float3(0, 2, 6), radius: 0.5)
            // A one-metre square of wall in its own frame, placed twice as big five metres north, its top half rolled up.
            let quad = sc.mesh("test:quad") { [(float3(0, 0, 0), float3(1, 0, 0), float3(1, 1, 0)), (float3(0, 0, 0), float3(1, 1, 0), float3(0, 1, 0))] }!
            sc.add(instance: quad, at: float4x4(translation: float3(0, 0, -5)) * float4x4(scale: float3(repeating: 2)), clipTop: 0.5)
            sc.finish()
            let o = float3(1, 0.5, 0)
            let box = sc.cast(origin: o, dir: float3(1, 0, 0), maxT: 50)?.t ?? -1
            let round = sc.cast(origin: float3(0, 1, 0), dir: float3(0, 0, 1), maxT: 50)?.t ?? -1
            let wall = sc.cast(origin: o, dir: float3(0, 0, -1), maxT: 50)
            let rolledUp = sc.cast(origin: float3(1, 1.5, 0), dir: float3(0, 0, -1), maxT: 50)
            check("a shot meets a box, a trunk and a placed model where they are, and not what is rolled up",
                  abs(box - 3) < 1e-3 && abs(round - 5.5) < 1e-3 && abs((wall?.t ?? -1) - 5) < 1e-3 && abs((wall?.normal.z ?? 0) - 1) < 1e-3 && rolledUp == nil,
                  String(format: "box %.3f, trunk %.3f, wall %.3f, rolled up %@", box, round, wall?.t ?? -1, rolledUp == nil ? "missed" : "hit"))
        }
        if let car = map.props.first(where: { $0.name == "covered_car" }), map.world.shots != nil {
            // Shots skimming a covered car: some the collision round it stopped go on over the tarp, and every one at
            // its middle still meets it.
            var rng = SplitMix(5)
            var over = 0, meets = 0, middles = 0
            for _ in 0..<400 {
                let a = rng.range(-.pi, .pi), d = rng.range(3, 8)
                let eye = car.position + float3(cos(a) * d, 1.6, sin(a) * d)
                let target = car.position + float3(rng.range(-2.5, 2.5), rng.range(0.3, 2.0), rng.range(-2.5, 2.5))
                let dir = normalize(target - eye)
                let walk = map.world.raycast(origin: eye, dir: dir, maxT: 30)?.t ?? 30
                let shot = map.world.shotCast(origin: eye, dir: dir, maxT: 30)?.t ?? 30
                if shot > walk + 1 { over += 1 }
                let middle = normalize(car.position + float3(0, 0.6, 0) - eye)
                middles += 1
                if let h = map.world.shotCast(origin: eye, dir: middle, maxT: 30), h.t < d + 0.5 { meets += 1 }
            }
            check("a shot skimming a covered car goes on over the tarp where its collision stood, and one at it meets it",
                  over > 0 && meets == middles, "\(over) of 400 go on over, \(meets) of \(middles) meet it")
        } else {
            check("a match map has its shapes for bullets as soon as it is built", false)
        }

        // Bullets that travel and drop (`BulletTest.swift`).
        BulletTest.run(check)
        // Bots' three skills (`BotSkillTest.swift`).
        BotSkillTest.run(check)
        // A team map's trees met as drawn (`TreeShotTest.swift`).
        TreeShotTest.run(check, renderer: renderer)
        // The shotguns and the attachments (`ShotgunTest.swift`).
        ShotgunTest.run(check, game: game)
        // What the announcer says in each kind of match (`AnnouncerTest.swift`).
        AnnouncerTest.run(check)

        print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
        return failures == 0
    }
}
