import Carbon.HIToolbox
import Foundation
import Metal
import QuartzCore
import simd

/// `--melee-test`: the knife, headless. What a slash does from the front and from behind, through Kevlar and through a
/// royale's shield; how far it reaches and how wide it sweeps, the lunge, and that it stops at a wall; finishing someone
/// knocked down; glancing off a mech and the anti-mech suit; how it gets on with reloading, the sights, grenades,
/// sprinting, sliding, being knocked down and skydiving; bots knifing up close; the key and the controls; and the whole
/// thing between a host and a client over loopback (an OS-chosen port, never the game's own).
enum MeleeTest {
    static func run() -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { failures += 1 }
        }
        let dt: Float = 1 / 60
        simRandom.state = 9

        // The wire and the controls -------------------------------------------------------------------
        do {
            var ok = true
            for e in [NetEvent.melee(soldier: 140, swing: 3), .knifeHit(pos: float3(1, 2, 3), dir: float3(0, 1, 0), kind: KnifeSound.metal.rawValue)] {
                var w = ByteWriter(kind: .snapshot)
                e.encode(&w)
                var r = ByteReader(w.data)
                _ = (r.u32(), r.u8(), r.u8())
                if NetEvent(&r) != e { ok = false }
            }
            check("the knife's events cross the network", ok)
            var press = UserCmd(yaw: 0.5, pitch: 0)
            press.melee = true
            press.lunge = float3(3, 0, 0)
            let back = UserCmd(NetCommand(press, dt: dt, seq: 7))
            check("the knife's press crosses the network, its lunge doesn't", back.melee && back.lunge == nil && !UserCmd(NetCommand(UserCmd(), dt: dt, seq: 8)).melee)
            check("the protocol says it's a new version", NetProtocol.version > 41)
            let fresh = ControlSettings()
            check("V is the knife, R3 on a controller", fresh.keyboardCode(.melee) == kVK_ANSI_V && fresh.padCode(.melee) == InputCode.pad(.rightStick))
            var old = ControlSettings()
            old.layout = 2
            old.keyboard["melee"] = nil
            old.pad["melee"] = nil
            old.keyboard["spectateView"] = kVK_ANSI_V
            old.pad["spectateView"] = InputCode.pad(.leftBumper)
            old.bringUpToDate()
            old.addMissingDefaults()
            check("controls saved before the knife: V and LB go to it (which changes the spectate view while dead); LB later to R3",
                  old.keyboardCode(.melee) == kVK_ANSI_V && old.padCode(.melee) == InputCode.pad(.rightStick) && old.keyboard["spectateView"] == nil
                  && old.layout == ControlSettings.currentLayout)
            var mine = ControlSettings()
            mine.layout = 2
            mine.keyboard["melee"] = nil
            mine.keyboard["spectateView"] = kVK_ANSI_N
            mine.keyboard["reload"] = kVK_ANSI_V
            mine.bringUpToDate()
            mine.addMissingDefaults()
            check("but keys the player chose are left alone (the knife takes a spare one)", mine.keyboardCode(.reload) == kVK_ANSI_V && mine.keyboardCode(.melee) >= 0
                  && mine.keyboardCode(.melee) != kVK_ANSI_V)
            check("every action has a keyboard input", GameAction.allCases.allSatisfy { fresh.keyboardCode($0) >= 0 })
        }

        // A team match on a bare floor, with one wall --------------------------------------------------
        let map = GameMap(id: .saltline)
        let game = Game(map: map)
        var solo = MatchSettings()
        solo.setBotCount(2, team: .attackers)
        solo.setBotCount(2, team: .defenders)
        game.settings = solo
        game.setupTeams(player: CharacterRoster.fallback, name: "Knifer")
        game.startMatch()
        game.phase = .live
        let bare = World()
        bare.addSolid(AABB(min: float3(-500, -1, -500), max: float3(500, 0, 500)))
        bare.addSolid(AABB(min: float3(49.9, 0, -5), max: float3(50.1, 3, 5)))
        game.replaceWorldForMeasuring(bare)
        var events: [NetEvent] = []
        game.onNetEvent = { events.append($0) }
        for s in game.soldiers {
            s.brain = nil
            s.pos = float3(400 + Float(s.id) * 10, 0, 400)
        }
        guard let a = game.soldiers.first(where: { $0.team == .attackers }),
              let d = game.soldiers.first(where: { $0.team == .defenders }) else { return false }
        func facing(_ from: float3, _ to: float3) -> Float { atan2(-(to.x - from.x), -(to.z - from.z)) }
        func reset(_ s: Soldier, at p: float3, yaw: Float) {
            s.alive = true
            s.health = 100
            s.armor = 0
            s.pos = p
            s.vel = .zero
            s.yaw = yaw
            s.pitch = 0
            s.onGround = true
            s.motion = Motion()
            s.crouch = 0
            s.melee = MeleeState()
            s.scoped = false
            s.adsT = 0
            s.reloadT = 0
            s.drawT = 0
            s.throwT = 0
            s.grenadeInHand = 0
            s.kit = RoyaleKit()
            s.mechID = nil
            s.anim.posedAt = -.infinity
        }
        /// The knifer at `p` looking along +x, the other `distance` away at `angle` off to the side, facing back at them
        /// (or away, `back`).
        func stage(distance: Float, angle: Float = 0, back: Bool = false, at p: float3 = float3(0, 0, 0)) {
            reset(a, at: p, yaw: -.pi / 2)
            let q = p + float3(cos(angle), 0, sin(angle)) * distance
            reset(d, at: q, yaw: back ? facing(p, q) : facing(q, p))
        }
        func step(_ seconds: Float, _ cmds: [Int: UserCmd] = [:]) {
            for _ in 0..<Int((seconds / dt).rounded()) {
                game.time += dt
                for s in [a, d] where s.alive {
                    var cmd = cmds[s.id] ?? UserCmd(yaw: s.yaw, pitch: s.pitch)
                    game.simulate(s, cmd: &cmd, dt: dt)
                }
            }
        }
        /// Presses the knife, and again at `again` seconds in, then plays the slashes out.
        func slash(pressAgain again: Float? = nil, hold: UserCmd? = nil) {
            var t: Float = 0
            var first = true, second = again != nil
            repeat {
                var cmd = hold ?? UserCmd(yaw: a.yaw, pitch: a.pitch)
                cmd.yaw = a.yaw
                cmd.pitch = a.pitch
                if first { cmd.melee = true; first = false }
                if second, let at = again, t >= at { cmd.melee = true; second = false }
                game.time += dt
                if a.alive { game.simulate(a, cmd: &cmd, dt: dt) }
                if d.alive {
                    var still = UserCmd(yaw: d.yaw, pitch: d.pitch)
                    game.simulate(d, cmd: &still, dt: dt)
                }
                t += dt
            } while (a.knifeOut || t < 0.05) && t < 3
        }

        stage(distance: 1.4)
        slash()
        check("a slash from the front takes 20", abs(d.health - 80) < 0.01, String(format: "%.1f health left", d.health))
        check("the hit goes out: hurt, a hit marker, a knife strike", events.contains { if case .hitConfirm(UInt8(a.id), false) = $0 { return true }; return false }
              && events.contains { if case .knifeHit(_, _, KnifeSound.flesh.rawValue) = $0 { return true }; return false })
        check("the slash goes out to everyone", events.contains { if case .melee(UInt8(a.id), 0) = $0 { return true }; return false })
        check("the slash is over in half a second", !a.knifeOut)

        stage(distance: 1.4)
        d.armor = 100
        events.removeAll()
        slash(pressAgain: 0.15)
        check("two slashes through full armour take 17 each", abs(d.health - 66) < 0.01, String(format: "%.1f health, %.0f armour", d.health, d.armor))
        check("the second press cuts back the other way", events.contains { if case .melee(UInt8(a.id), 3) = $0 { return true }; return false })
        stage(distance: 1.4)
        d.armor = 100
        d.health = 30
        a.money = 1000
        events.removeAll()
        game.killFeed.removeAll()
        slash(pressAgain: 0.15)
        check("and kill someone they leave with nothing", !d.alive, String(format: "%.1f health, %.0f armour", d.health, d.armor))
        check("the kill feed has the knife", game.killFeed.last?.weapon == Knife.name && game.killFeed.last?.killer == a.name)
        check("a knife kill pays $1500 in a team match", a.money == 2500, "$\(a.money)")
        check("and counts as a kill", a.kills >= 1 && a.matchKills >= 1)

        stage(distance: 1.3, back: true)
        d.armor = 0
        slash()
        check("from behind, a cut takes twice as much: 40", d.alive && abs(d.health - 60) < 0.01, String(format: "%.1f health", d.health))
        stage(distance: 1.3, angle: 0.5, back: false)
        d.yaw = facing(d.pos, a.pos) + 1.4
        slash()
        check("side on isn't behind", d.alive && abs(d.health - 80) < 0.01, String(format: "%.1f health", d.health))

        // Reach and sweep. Off to the side (out of the lunge's cone) there's no lunge.
        let side: Float = 0.38
        stage(distance: 1.95, angle: side)
        slash()
        check("reaches someone 2 m away, off to the side", d.health < 100, String(format: "%.1f health", d.health))
        stage(distance: 2.7, angle: side)
        slash()
        check("but not 2.7 m away off to the side", d.health == 100)
        stage(distance: 2.9)
        let start = a.pos
        slash()
        let lunged = length(a.pos - start)
        check("2.9 m straight ahead: a lunge closes and cuts", d.health < 100 && lunged > 0.5 && lunged < 2.2, String(format: "%.2f m lunge, %.0f health", lunged, d.health))
        stage(distance: 4.2)
        slash()
        check("4.2 m ahead is too far, and there's no lunge", d.health == 100 && length(a.pos) < 0.05, String(format: "moved %.2f m", length(a.pos)))
        stage(distance: 1.4, angle: 0.45)
        slash()
        check("the sweep takes someone 26 degrees off", d.health < 100)
        stage(distance: 1.4, angle: 1.0)
        slash()
        check("but not 57 degrees off", d.health == 100)
        stage(distance: 2.0, at: float3(48.95, 0, 0))
        events.removeAll()
        slash()
        let scraped = events.contains { if case .knifeHit(_, _, KnifeSound.wall.rawValue) = $0 { return true }; return false }
        check("it doesn't cut through a wall: it scrapes it", d.health == 100 && scraped, String(format: "%.0f health on the far side", d.health))

        // Downward at someone crouched, and at someone on a slope above.
        stage(distance: 1.3)
        d.crouch = 1
        a.pitch = -0.35
        slash()
        check("reaches someone crouched in front, looking down at them", d.health < 100)

        // With other things in hand, and on the move ---------------------------------------------------
        stage(distance: 1.4)
        a.give(WeaponDef.teamRifle(a.team))
        a.drawT = 0
        a.mag[0] = 3
        a.reserve[0] = 60
        a.reloadT = 1.2
        slash()
        check("a reload waits while the knife is out", abs(a.reloadT - 1.2) < 0.02 && d.health < 100, String(format: "%.2f s left", a.reloadT))
        step(1.3)
        check("and carries on after it", a.reloadT <= 0 && a.mag[0] == a.magazineSize, "\(a.mag[0]) rounds")

        stage(distance: 1.4)
        a.scoped = true
        a.adsT = 1
        var saw = false
        var t: Float = 0
        var press = UserCmd(yaw: a.yaw, pitch: 0)
        press.melee = true
        repeat {
            game.time += dt
            game.simulate(a, cmd: &press, dt: dt)
            press = UserCmd(yaw: a.yaw, pitch: 0)
            if a.knifeOut && a.melee.t > 0.12 && !a.scoped && a.adsT < 0.6 { saw = true }
            t += dt
        } while a.knifeOut && t < 2
        check("the sights come down for the knife", saw)
        check("and go back up after it", a.scoped)
        a.scoped = false

        stage(distance: 1.4)
        a.grenades = 1
        var throwIt = UserCmd(yaw: a.yaw, pitch: 0)
        throwIt.grenade = true
        step(0.02, [a.id: throwIt])
        check("a grenade throw has started", a.throwT > 0)
        var knifeNow = UserCmd(yaw: a.yaw, pitch: 0)
        knifeNow.melee = true
        step(0.02, [a.id: knifeNow])
        check("no knife in the middle of a throw", !a.knifeOut && d.health == 100)
        step(1)
        stage(distance: 1.4)
        a.grenades = 1
        step(0.02, [a.id: knifeNow])
        step(0.05, [a.id: throwIt])
        check("no throw while the knife is out", a.knifeOut && a.throwT == 0 && a.grenades == 1)
        step(1)

        stage(distance: 3.5)
        var run = UserCmd(yaw: a.yaw, pitch: 0)
        run.forward = 1
        run.sprint = true
        step(0.3, [a.id: run])
        let wasSprinting = a.motion.sprinting
        slash(hold: run)
        check("sprinting: the knife comes out, and the sprint carries on", wasSprinting && d.health < 100 && a.motion.sprinting, "sprinting \(a.motion.sprinting)")

        stage(distance: 5.5)
        step(0.4, [a.id: run])
        var dive = run
        dive.crouch = true
        step(0.05, [a.id: dive])
        let sliding = a.moveState == .slide
        slash(hold: dive)
        check("sliding: the knife comes out mid-slide", sliding && d.health < 100, "\(a.moveState)")

        stage(distance: 1.4)
        a.motion.state = .skydive
        a.onGround = false
        check("no knife skydiving, on a zipline, mantling or swimming",
              !game.canKnife(a) && [MoveState.zipline, .mantle, .swim].allSatisfy { a.motion.state = $0; return !game.canKnife(a) })
        a.motion.state = .ground
        a.kit.suit = true
        check("nor in the anti-mech suit", !game.canKnife(a))
        a.kit.suit = false
        a.mechID = 3
        check("nor piloting a mech", !game.canKnife(a))
        a.mechID = nil

        // Bots, up close ------------------------------------------------------------------------------
        func botFight(_ seconds: Float, setup: () -> Void) -> (killed: Bool, byKnife: Bool) {
            game.killFeed.removeAll()
            game.phase = .live
            game.timeLeft = 100
            setup()
            // Nothing lying about from the fight before: a gun walked over would be picked up and fired instead.
            game.worldWeapons.removeAll()
            a.brain = BotBrain(soldier: a)
            a.brain?.reset()
            a.skill = 0.9
            var t: Float = 0
            while t < seconds && d.alive {
                game.update(dt: dt, playerCmd: nil)
                t += dt
            }
            a.brain = nil
            return (!d.alive, game.killFeed.contains { $0.weapon == Knife.name && $0.killer == a.name })
        }
        game.playerAutopilot = true
        for s in game.soldiers where s !== a && s !== d { s.alive = false }
        let close = botFight(8) {
            stage(distance: 1.2, at: float3(20, 0, 20))
            a.give(WeaponDef.teamRifle(a.team))
            a.drawT = 0
        }
        check("a bot with a loaded gun shoots someone right in front of it: the knife is no quicker now", close.killed && !close.byKnife)
        // Whether it stays in reach while it reacts depends on which way it happens to step, so three goes, two of them
        // with the knife.
        var knifed: [Bool] = []
        for _ in 0..<3 {
            let reloading = botFight(8) {
                stage(distance: 1.9, at: float3(20, 0, 20))
                a.give(WeaponDef.teamRifle(a.team))
                a.hasSidearm = true
                a.drawT = 0
                a.mag[0] = 0
                a.reserve[0] = 60
            }
            knifed.append(reloading.killed && reloading.byKnife)
        }
        check("a bot with an empty gun knifes rather than wait on the reload", knifed.filter { $0 }.count >= 2, "knifed \(knifed)")
        let away = botFight(4) {
            stage(distance: 7, at: float3(20, 0, 20))
            a.give(WeaponDef.teamRifle(a.team))
            a.drawT = 0
        }
        check("but shoots someone further off", away.killed && !away.byKnife)
        let shotsBefore = game.statsShots
        let rush = botFight(10) {
            stage(distance: 8, at: float3(20, 0, 20))
            a.primary = nil
            a.hasSidearm = false
            a.mag = [0, 0, 0]
            a.reserve = [0, 0, 0]
            a.drawT = 0
        }
        check("a bot with only the knife runs at someone and cuts them down", rush.killed && rush.byKnife && game.statsShots == shotsBefore)
        a.hasSidearm = true

        // A battle royale: shields, the knocked down, mechs and the suit --------------------------------
        do {
            let rmap = GameMap(id: .timberfall)
            if rmap.royale == nil { rmap.royale = RoyaleSim.makeTestLayout(rmap) }
            let rg = Game(map: rmap)
            rg.playerAutopilot = true
            rg.setupRoyale(player: CharacterRoster.fallback, squads: 2, size: 2, seed: 4)
            guard let r = rg.royale else { return false }
            rg.startRoyale()
            r.phase = .live
            r.stages = []
            r.radius = 1e6
            let spot = rmap.royale!.loot.first!.position
            var revents: [NetEvent] = []
            rg.onNetEvent = { revents.append($0) }
            for (i, s) in rg.soldiers.enumerated() {
                s.kit.aboard = false
                s.brain = nil
                s.pos = spot + float3(Float(i) * 30, 0, 40)
                s.pos.y = rg.world.groundHeight(at: s.pos + float3(0, 2, 0))
                s.onGround = true
            }
            let k = rg.soldiers.first { $0.squad == 0 }!
            let e1 = rg.soldiers.first { $0.squad == 1 }!
            let e2 = rg.soldiers.last { $0.squad == 1 }!
            func put(_ s: Soldier, _ p: float3, look: float3) {
                s.pos = p
                s.pos.y = rg.world.groundHeight(at: p + float3(0, 2, 0))
                s.vel = .zero
                s.yaw = facing(s.pos, look)
                s.pitch = 0
                s.onGround = true
                s.motion = Motion()
                s.melee = MeleeState()
            }
            func cut(_ times: Int) {
                var t: Float = 0
                var pressed = 0
                repeat {
                    var cmd = UserCmd(yaw: k.yaw, pitch: k.pitch)
                    if pressed < times && (pressed == 0 || t > 0.15 * Float(pressed)) { cmd.melee = true; pressed += 1 }
                    rg.time += dt
                    rg.simulate(k, cmd: &cmd, dt: dt)
                    t += dt
                } while (k.knifeOut || t < 0.05) && t < 3
            }
            let here = spot + float3(0, 0, -20)
            put(k, here, look: here + float3(1, 0, 0))
            put(e1, here + float3(1.4, 0, 0), look: here)
            e1.health = 100
            e1.kit.shield = 75
            cut(1)
            check("royale: a slash takes 30, the shield first", e1.kit.shield == 45 && abs(e1.health - 100) < 0.01, String(format: "shield %.0f, health %.0f", e1.kit.shield, e1.health))
            put(k, here, look: here + float3(1, 0, 0))
            e1.kit.shield = 0
            e1.health = 25
            cut(1)
            check("royale: a cut that takes the last of them puts them down", e1.kit.downed && e1.alive)
            rg.killFeed.removeAll()
            let paid = k.money
            k.pitch = -0.45
            cut(1)
            check("royale: one cut finishes someone knocked down", !e1.alive, String(format: "%.0f bleed left", e1.kit.bleed))
            check("royale: the kill is the knife's, and pays", rg.killFeed.last?.weapon == Knife.name && k.money > paid, "$\(k.money - paid)")
            k.pitch = 0

            // The suit: the blade glances off.
            put(e2, here + float3(1.4, 0, 0), look: here)
            put(k, here, look: here + float3(1, 0, 0))
            e2.kit.suit = true
            e2.health = 100
            e2.kit.shield = 0
            revents.removeAll()
            cut(2)
            let clang = revents.contains { if case .knifeHit(_, _, KnifeSound.metal.rawValue) = $0 { return true }; return false }
            check("royale: the anti-mech suit can't be cut: a clang and nothing else", e2.health == 100 && clang)
            e2.kit.suit = false

            // A mech: the same.
            e2.pos = here + float3(0, 0, 200)
            put(k, here, look: here + float3(1, 0, 0))
            let mech = Mech(id: 1, owner: e2.id, squad: e2.squad, at: here + float3(4, 0, 0), yaw: 0)
            mech.dropT = 0
            mech.pos.y = rg.world.groundHeight(at: mech.pos + float3(0, 2, 0))
            rg.mechs.append(mech)
            var found = false
            for dx in stride(from: Float(1.5), through: 8, by: 0.25) {
                mech.pos = here + float3(dx, 0, 0)
                mech.pos.y = rg.world.groundHeight(at: mech.pos + float3(0, 2, 0))
                if case .armour = rg.knifeTarget(k) { found = true; break }
            }
            let before = mech.health
            revents.removeAll()
            cut(2)
            let clanged = revents.contains { if case .knifeHit(_, _, KnifeSound.metal.rawValue) = $0 { return true }; return false }
            check("royale: a mech can't be cut either", found && mech.health == before && clanged, "reached it \(found), health \(mech.health) of \(before)")
            rg.mechs.removeAll()

            // Knocked down, no knife; and a bot walks up to finish someone knocked down.
            put(e2, here + float3(1.4, 0, 0), look: here)
            e2.health = 100
            e2.kit.shield = 0
            k.kit.downed = true
            check("royale: knocked down, no knife", !rg.canKnife(k))
            k.kit.downed = false
            for s in rg.soldiers where s !== k && s !== e2 && s.squad == 0 { s.pos = here + float3(-60, 0, 0) }
            put(k, here, look: here + float3(1, 0, 0))
            put(e2, here + float3(1.8, 0, 0.3), look: here)
            // Down, but the squad still has someone standing far off.
            e1.alive = true
            e1.health = 100
            e1.kit.downed = false
            e1.pos = here + float3(0, 0, 300)
            rg.applyDamage(e2, from: k, weapon: WeaponDef.def(.rifle), zone: 1, distance: 4, dir: float3(1, 0, 0))
            for _ in 0..<12 where !e2.kit.downed { rg.applyDamage(e2, from: k, weapon: WeaponDef.def(.rifle), zone: 1, distance: 4, dir: float3(1, 0, 0)) }
            k.give(.rifle)
            k.drawT = 0
            k.brain = BotBrain(soldier: k)
            k.brain?.reset()
            k.skill = 0.9
            rg.killFeed.removeAll()
            var tt: Float = 0
            var slashes = 0, pressed = 0
            let startGap = length(e2.pos - k.pos)
            while tt < 6 && e2.alive {
                rg.time += dt
                var cmd = k.brain!.think(game: rg, dt: dt)
                if cmd.melee { pressed += 1 }
                let before = k.knifeOut
                rg.simulate(k, cmd: &cmd, dt: dt)
                if k.knifeOut && !before { slashes += 1 }
                tt += dt
            }
            let b = k.brain!
            check("royale: a bot finishes someone knocked down within reach with the knife",
                  !e2.alive && rg.killFeed.contains { $0.weapon == Knife.name },
                  String(format: "%.1f s, downed %@, gap %.2f -> %.2f m (height %.2f), target %@, sees %@, reaction %.2f, pressed %d, slashes %d",
                         tt, e2.kit.downed ? "yes" : "no", startGap, length(e2.pos - k.pos), e2.pos.y - k.pos.y,
                         b.target === e2 ? "them" : b.target == nil ? "nobody" : "someone else", b.hasLOS ? "yes" : "no", b.reaction, pressed, slashes))
        }

        // Online: a client's slash, decided by the host; a host bot's slash, seen on the client ----------
        KnifeDefaultTest.run(check)
        online(check)

        print(failures == 0 ? "melee test: all passed" : "melee test: \(failures) failed")
        return failures == 0
    }

    private static func online(_ check: (String, Bool, String) -> Void) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else {
            check("online: Metal", false, "no device")
            return
        }
        let hostMap = GameMap(), clientMap = GameMap()
        _ = MapBuilder.buildGeometry(map: clientMap, renderer: renderer)
        _ = MapBuilder.buildGeometry(map: hostMap, renderer: renderer)
        let hostGame = Game(map: hostMap), clientGame = Game(map: clientMap)
        hostGame.playerAutopilot = true
        let host = NetHost(game: hostGame, hostName: "TestHost", hostCharacter: "rook")
        host.start(port: 0, advertise: false)
        func wait(_ seconds: Double, _ body: () -> Bool) -> Bool {
            let end = Date().addingTimeInterval(seconds)
            while Date() < end {
                if body() { return true }
                Thread.sleep(forTimeInterval: 0.002)
            }
            return false
        }
        guard wait(3, { host.server.boundPort != 0 }), host.server.boundPort != 27777 else {
            check("online: the host opens a port of its own", false, "\(host.server.boundPort)")
            return
        }
        let socket = NetClient(host: "127.0.0.1", port: host.server.boundPort)!
        let client = NetGameClient(client: socket, game: clientGame, name: "Knifer", characterId: "osei")
        client.start()
        let dt: Float = 1 / 60
        func stepHost() {
            host.pump()
            if host.started { hostGame.update(dt: dt, playerCmd: nil) }
            host.flush(dt: dt)
        }
        guard wait(5, {
            stepHost()
            client.tick(dt: dt, cmd: nil)
            return client.state == .lobby && client.lobby.players.count == 2
        }) else {
            check("online: the client reaches the lobby", false, "")
            return
        }
        host.beginMatch()
        guard wait(5, {
            stepHost()
            client.tick(dt: dt, cmd: nil)
            return client.state == .playing
        }), let you = clientGame.player else {
            check("online: the client enters the match", false, "")
            return
        }
        hostGame.phase = .live
        let remote = hostGame.soldiers[you.id]
        guard let victim = hostGame.soldiers.first(where: { $0.team != remote.team }),
              let watched = hostGame.soldiers.first(where: { $0.team == remote.team && $0 !== remote }) else {
            check("online: someone to cut", false, "")
            return
        }
        // Everyone else out of the way and still.
        for s in hostGame.soldiers {
            s.brain = nil
            if s !== remote && s !== victim && s !== watched { s.pos = s.pos + float3(0, 0, 0); s.alive = false }
        }
        let spot = hostMap.defenderSpawns[0]
        remote.pos = spot
        victim.pos = spot + float3(1.3, 0, 0)
        victim.yaw = atan2(1.3, 0)
        victim.health = 40
        victim.armor = 0
        watched.pos = spot + float3(-3, 0, 3)
        let yaw: Float = atan2(-1.3, 0)
        var fleshHeard = false, sawMarker = false
        clientGame.onSound = { e in
            if case .knife(.flesh, _, _) = e { fleshHeard = true }
        }
        // Let the client's view of where it stands catch up with the host's.
        _ = wait(1.5) {
            stepHost()
            client.tick(dt: dt, cmd: UserCmd(yaw: yaw, pitch: -0.1))
            Thread.sleep(forTimeInterval: 0.004)
            return false
        }
        var frames = 0
        _ = wait(4) {
            var cmd = UserCmd(yaw: yaw, pitch: -0.1)
            if frames == 0 || frames == 10 { cmd.melee = true }
            frames += 1
            stepHost()
            client.tick(dt: dt, cmd: cmd)
            if clientGame.hitMarker > 0 { sawMarker = true }
            Thread.sleep(forTimeInterval: 0.004)
            return !victim.alive && clientGame.killFeed.contains { $0.weapon == Knife.name }
        }
        check("online: the client's two slashes kill someone at 40 on the host", !victim.alive, String(format: "%.0f health", victim.health))
        check("online: the client gets the hit marker and hears the cut", sawMarker && fleshHeard, "")
        check("online: the knife kill reaches the client's kill feed", clientGame.killFeed.contains { $0.weapon == Knife.name && $0.killer == "Knifer" },
              clientGame.killFeed.map { "\($0.killer) \($0.weapon) \($0.victim)" }.joined(separator: ", "))
        // A slash by someone on the host, seen on the client.
        var seen = false
        var pressed = false
        hostGame.directedCommand = { s in
            guard s === watched, !pressed else { return nil }
            pressed = true
            var cmd = UserCmd(yaw: s.yaw, pitch: s.pitch)
            cmd.melee = true
            return cmd
        }
        _ = wait(3) {
            stepHost()
            client.tick(dt: dt, cmd: UserCmd(yaw: yaw, pitch: 0))
            if clientGame.soldiers[watched.id].knifeOut { seen = true }
            Thread.sleep(forTimeInterval: 0.004)
            return seen && !clientGame.soldiers[watched.id].knifeOut
        }
        hostGame.directedCommand = nil
        check("online: someone else's slash plays on the client", seen && !clientGame.soldiers[watched.id].knifeOut, "")
        client.stop()
        host.stop()
    }
}
