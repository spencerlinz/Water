import Carbon.HIToolbox
import Foundation
import Metal
import simd

/// `--smoke-test`: smoke grenades (`Smoke.swift`), without a window. The cloud grows, holds and goes; it hides people
/// from each other (both ways, and from bots, aim assist and pings) but not from bullets or blasts; a digital sight still
/// picks out people in it and behind it while a holographic shows nothing of them; where they come from and how many are
/// carried; the keys; bots buying them and throwing them to cover a revive or a way out; and a smoke thrown by a client
/// online, over loopback on a port the system picks.
enum SmokeTest {
    /// Whether the pixel at `i` of a finished picture (blue, green, red, alpha) is a digital sight's foe orange, its fill
    /// or the glow round it, or its friend teal.
    static func sightOrange(_ px: [UInt8], _ i: Int) -> Bool {
        let b = Int(px[i]), g = Int(px[i + 1]), r = Int(px[i + 2])
        return r > 150 && r - g > 55 && g - b > 25 && r - b > 100
    }
    static func sightTeal(_ px: [UInt8], _ i: Int) -> Bool {
        let b = Int(px[i]), g = Int(px[i + 1]), r = Int(px[i + 2])
        return g > 110 && b > 95 && g - r > 50 && b - r > 35 && abs(g - b) < 60
    }

    static func run() -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { failures += 1 }
        }
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return false }
        let dt: Float = 1 / 60

        // The cloud and seeing ------------------------------------------------------------------------------------------
        let map = GameMap(id: .saltline)
        let items = MapBuilder.buildGeometry(map: map, renderer: renderer)
        let game = Game(map: map)
        game.setupTeams(player: CharacterRoster.fallback, name: "Tester")
        game.startMatch()
        game.phase = .live
        game.timeLeft = 999
        for s in game.soldiers where !s.isPlayer {
            s.brain = nil
            s.hasBomb = false
            s.pos = float3(s.team == .attackers ? -40 : 40, 0, 35)
        }
        let w = game.world
        let p = game.player!
        let enemy = game.soldiers.first { $0.team != p.team }!
        func place(_ s: Soldier, _ at: float3) {
            s.alive = true
            s.health = 100
            s.pos = at
            s.vel = .zero
        }
        // The open line down the middle the aim-assist checks use.
        place(p, float3(0, 0, 28))
        place(enemy, float3(0, 0, 14))
        func face(_ s: Soldier, _ t: float3) {
            let d = t - s.eye
            s.yaw = atan2(-d.x, -d.z)
            s.pitch = asin(d.y / length(d))
        }
        face(p, enemy.chest)
        face(enemy, p.chest)
        check("nothing between them to begin with", w.canSee(p.eye, enemy.chest) && w.canSee(enemy.eye, p.chest))
        let spot = float3(0, 0, 20.5)
        game.presentSmoke(id: 41, owner: p.id, at: spot + float3(0, Game.grenadeRadius, 0), spin: 0.7)
        let early = w.smoke.clouds.first.map { $0.bounds.w } ?? 0
        for _ in 0..<90 { game.updateSmokes(dt: dt) }
        guard let cloud = w.smoke.clouds.first else {
            check("a smoke grenade pops into a cloud", false)
            return false
        }
        let across = cloud.bounds.w * 2
        check("it grows from a puff to a cloud about eleven metres across in a second and a half", early < 2.2 && across > 10 && across < 19,
              String(format: "%.1f m round at the pop, %.1f m at 1.5 s; lobes reach %.1f m", early * 2, across, cloud.lobes.map { length(float2($0.x - spot.x, $0.z - spot.z)) + $0.w }.max() ?? 0))
        check("it is thick in the middle and thin at the edge", cloud.density(at: cloud.origin + float3(0, 1, 0)) > 0.8 && cloud.density(at: cloud.origin + float3(10, 1, 0)) == 0)
        check("nobody sees through it, either way", !w.canSee(p.eye, enemy.chest) && !w.canSee(enemy.eye, p.chest) && !w.canSee(p.eye, enemy.headCenter),
              String(format: "optical depth %.1f", w.smoke.opticalDepth(p.eye, enemy.chest)))
        check("but bullets and blasts go through it", w.lineOfSight(p.eye, enemy.chest) && game.world.raycast(origin: p.eye, dir: normalize(enemy.chest - p.eye), maxT: length(enemy.chest - p.eye) - 0.6) == nil)
        check("someone in the thick of it is in it", w.smoke.inside(cloud.origin + float3(0, 1.2, 0)) && !w.smoke.inside(p.eye))
        // On this side of it, the line is clear again (the street is too narrow to see past it to one side).
        place(enemy, float3(0.6, 0, 25))
        check("someone in front of it is seen", w.canSee(p.eye, enemy.chest),
              String(format: "optical depth %.2f, leaves %.2f, %@", w.smoke.opticalDepth(p.eye, enemy.chest), w.foliage.cover(p.eye, enemy.chest),
                     w.lineOfSight(p.eye, enemy.chest) ? "nothing solid between" : "a wall between"))
        place(enemy, float3(0, 0, 14))

        // Aim assist doesn't hold on someone it hides.
        let assist = AimAssist()
        face(p, enemy.chest)
        var out = assist.update(game: game, me: p, strength: 1, stickActive: true, moving: false, firing: false, dt: dt)
        check("aim assist doesn't lock on through it", out.target == nil && out.lookScale == 1, "target \(out.target.map(String.init) ?? "none")")
        // A ping on them through it doesn't land on them.
        let look = viewForward(yaw: p.yaw, pitch: p.pitch)
        let ping = game.pingTarget(by: p, eye: p.eye, dir: look, hit: w.raycast(origin: p.eye, dir: look, maxT: 200))
        check("nobody behind it can be pinged", ping == nil || ping?.kind != .enemy, ping.map { "\($0.kind)" } ?? "nothing")

        // A bot facing them across it doesn't see them, and doesn't shoot; without it, it does.
        func botDuel(smoke: Bool) -> (saw: Bool, shots: Int, hurt: Float) {
            game.clearSmokes()
            if smoke {
                game.presentSmoke(id: 42, owner: p.id, at: spot + float3(0, Game.grenadeRadius, 0), spin: 0.7)
                for _ in 0..<90 { game.updateSmokes(dt: dt) }
            }
            place(enemy, float3(0, 0, 14))
            place(p, float3(0, 0, 28))
            enemy.equip(.rifle, mag: 30, reserve: 90)
            enemy.slot = 0
            enemy.drawT = 0
            enemy.botSkills = BotSkills(movement: 2, aim: 3, strategy: 3)
            // Only its gun: a frag lobbed over at where it last heard of them is another matter.
            enemy.grenades = 0
            enemy.flashbangs = 0
            enemy.smokes = 0
            let b = BotBrain(soldier: enemy)
            enemy.brain = b
            b.reset()
            b.aimYaw = enemy.yaw
            b.aimPitch = 0
            p.health = 1000
            let before = game.statsShots
            var saw = false
            // The bot stands its ground: only what it sees and does is wanted here.
            for _ in 0..<180 {
                game.update(dt: dt, playerCmd: UserCmd(yaw: p.yaw, pitch: p.pitch))
                enemy.pos = float3(0, 0, 14)
                if b.target === p && b.hasLOS { saw = true }
            }
            enemy.brain = nil
            return (saw, game.statsShots - before, 1000 - p.health)
        }
        let clear = botDuel(smoke: false)
        check("a bot sees and shoots someone in the open", clear.saw && clear.shots > 0, "\(clear.shots) shots, \(Int(clear.hurt)) damage")
        let blind = botDuel(smoke: true)
        check("a bot doesn't see or shoot someone across the smoke", !blind.saw && blind.hurt == 0, "\(blind.shots) shots, \(Int(blind.hurt)) damage")
        p.health = 100

        // It holds for a quarter of a minute, thins, and goes; and a round's start clears any left.
        game.clearSmokes()
        game.presentSmoke(id: 43, owner: p.id, at: spot + float3(0, Game.grenadeRadius, 0), spin: 0.7)
        for _ in 0..<(60 * 13) { game.updateSmokes(dt: dt) }
        place(enemy, float3(0, 0, 14))
        check("it still hides them at 13 s", !w.canSee(p.eye, enemy.chest))
        for _ in 0..<(60 * 5) { game.updateSmokes(dt: dt) }
        check("by 18 s it is thin enough to see through", w.canSee(p.eye, enemy.chest), String(format: "optical depth %.2f", w.smoke.opticalDepth(p.eye, enemy.chest)))
        for _ in 0..<(60 * 3) { game.updateSmokes(dt: dt) }
        check("and by 20 s it is gone", w.smoke.isEmpty)
        // Against a wall it piles up on this side rather than through it.
        do {
            game.clearSmokes()
            // The kiosk at the crossroads: smoke popped beside it on the near side doesn't reach past it.
            let near = float3(0, 0, 8)
            let wallHit = w.shotCast(origin: near + float3(0, 1, 0), dir: float3(0, 0, -1), maxT: 10)
            if let hit = wallHit {
                let foot = float3(0, 0, near.z - hit.t + 0.8)
                game.presentSmoke(id: 44, owner: p.id, at: foot + float3(0, Game.grenadeRadius, 0), spin: 0.2)
                for _ in 0..<120 { game.updateSmokes(dt: dt) }
                let c = w.smoke.clouds[0]
                let beyond = hit.position + float3(0, 0, -1.2)
                check("against a wall it stays on its own side", c.density(at: foot + float3(0, 1, 0)) > 0.5 && c.density(at: float3(beyond.x, 1, beyond.z)) < 0.05,
                      String(format: "wall %.1f m off, %.2f beyond it", hit.t, c.density(at: float3(beyond.x, 1, beyond.z))))
            } else {
                check("against a wall it stays on its own side", false, "no wall found")
            }
            game.clearSmokes()
        }

        // The digital sight sees people in it and behind it; the holographic doesn't -----------------------------------
        do {
            let presenter = Presenter(game: game, renderer: renderer, staticItems: items)
            let frame = RenderFrame()
            let W = 960, H = 540
            func render() -> [UInt8] {
                renderer.ui.begin(size: float2(Float(W), Float(H)))
                if let cb = renderer.render(frame: frame, width: W, height: H) {
                    cb.commit()
                    cb.waitUntilCompleted()
                }
                return renderer.finalPixels() ?? []
            }
            func orange(_ px: [UInt8]) -> Int {
                var n = 0
                for i in stride(from: 0, to: px.count, by: 4) where SmokeTest.sightOrange(px, i) { n += 1 }
                return n
            }
            func differ(_ a: [UInt8], _ b: [UInt8]) -> Int {
                guard a.count == b.count else { return -1 }
                var n = 0
                for i in stride(from: 0, to: a.count, by: 4) where abs(Int(a[i]) - Int(b[i])) + abs(Int(a[i + 1]) - Int(b[i + 1])) + abs(Int(a[i + 2]) - Int(b[i + 2])) > 30 { n += 1 }
                return n
            }
            place(p, float3(0, 0, 28))
            place(enemy, float3(0, 0, 15))
            enemy.equip(.rifle, mag: 30, reserve: 90)
            enemy.brain = nil
            p.equip(.rifle, mag: 30, reserve: 90)
            p.slot = 0
            p.drawT = 0
            p.reloadT = 0
            // Aimed at where they stand, whether they are there or not. Whether they show is judged with the gun out of
            // the picture (it sways between one look and the next; a holographic sight doesn't magnify).
            let aimAt = enemy.chest
            func look(_ sight: Sight, gun: Bool = true) -> [UInt8] {
                var m = GunMods()
                m.sight = sight
                p.mods[0] = m
                p.scoped = true
                p.adsT = 1
                face(p, aimAt)
                presenter.showViewModel = gun
                for _ in 0..<40 { presenter.buildFrame(frame, dt: dt) }
                if !gun {
                    frame.vmItems.removeAll()
                    frame.vmSkins.removeAll()
                    frame.vmParticles.removeAll()
                    frame.sightOn = 0
                }
                let px = render()
                presenter.showViewModel = true
                return px
            }
            func lookWithout(_ sight: Sight, gun: Bool = true) -> [UInt8] {
                let at = enemy.pos
                enemy.pos.y -= 300
                let px = look(sight, gun: gun)
                enemy.pos = at
                return px
            }
            // Each picture by itself: gathered into the frames before it, every edge differs a little from one to the next.
            let gathers = renderer.gathersFrames
            renderer.gathersFrames = false
            let openWith = look(.holo, gun: false), openWithout = lookWithout(.holo, gun: false)
            let openSeen = differ(openWith, openWithout)
            game.presentSmoke(id: 45, owner: p.id, at: float3(0, Game.grenadeRadius, 18.5), spin: 1.1)
            for _ in 0..<150 { game.updateSmokes(dt: dt) }
            let smokeSeen = differ(look(.holo, gun: false), lookWithout(.holo, gun: false))
            // And as it is played, frames gathered: where they stand, nothing more changes for their being there than does
            // without them.
            renderer.gathersFrames = gathers
            func gatheredLook(_ there: Bool) -> [UInt8] {
                var px: [UInt8] = []
                for _ in 0..<12 { px = there ? look(.holo, gun: false) : lookWithout(.holo, gun: false) }
                return px
            }
            func differThere(_ a: [UInt8], _ b: [UInt8]) -> Int {
                var n = 0
                func off(_ p: [UInt8], _ q: [UInt8], _ i: Int) -> Int { (0..<3).reduce(0) { $0 + abs(Int(p[i + $1]) - Int(q[i + $1])) } }
                for i in stride(from: 0, to: Swift.min(a.count, b.count), by: 4) where off(openWith, openWithout, i) > 30 && off(a, b, i) > 30 { n += 1 }
                return n
            }
            let gatheredWith = gatheredLook(true), gatheredWithout = gatheredLook(false), gatheredAgain = gatheredLook(false)
            let gatheredSeen = differThere(gatheredWith, gatheredWithout), gatheredNoise = differThere(gatheredAgain, gatheredWithout)
            let smokeHolo = look(.holo)
            let smokeDigital = look(.digital)
            let emptyDigital = lookWithout(.digital)
            check("without smoke, they are seen", openSeen > 300, "\(openSeen) px change with them there")
            check("through smoke, nothing of them is seen", smokeSeen < openSeen / 50, "\(smokeSeen) px change, against \(openSeen) in the open")
            check("nor with frames gathered into one another", gatheredSeen <= gatheredNoise + openSeen / 50,
                  "\(gatheredSeen) px where they stand, \(gatheredNoise) with nobody there either time")
            check("and nothing is lit in the holographic", orange(smokeHolo) < 20, "\(orange(smokeHolo)) px orange")
            check("the digital sight lights them up through the smoke", orange(smokeDigital) > 150 && orange(emptyDigital) < 20,
                  "\(orange(smokeDigital)) px orange with them there, \(orange(emptyDigital)) without")
            p.scoped = false
            p.adsT = 0
            game.clearSmokes()
        }

        // The keys, and holding one -----------------------------------------------------------------------------------
        let controls = ControlSettings()
        check("a smoke has no key of its own: the grenade's wheel chooses it, and its key throws it",
              controls.keyboardCode(.grenade) == kVK_ANSI_G && GameAction.allCases.allSatisfy { controls.keyboardCode($0) >= 0 })
        place(p, float3(0, 0, 28))
        p.grenades = 0
        p.flashbangs = 0
        p.smokes = 1
        var cmd = UserCmd()
        cmd.flash = true
        check("with no flashbang, the flashbang's key throws a smoke", Game.grenadeToThrow(p, cmd: cmd) == .smoke)
        cmd = UserCmd()
        cmd.grenade = true
        check("with no frag or flashbang, nor does the grenade key (R3 on a controller)", Game.grenadeToThrow(p, cmd: cmd) == .smoke)
        p.grenades = 1
        check("but a frag comes first on it", Game.grenadeToThrow(p, cmd: cmd) == .frag)
        cmd = UserCmd()
        cmd.smoke = true
        check("the smoke's own key throws the smoke", Game.grenadeToThrow(p, cmd: cmd) == .smoke)
        cmd = UserCmd()
        cmd.selectSlot = 6
        game.update(dt: dt, playerCmd: cmd)
        check("its slot takes it in hand", p.grenadeInHand == GrenadeKind.smoke.rawValue && p.holding == 6 && p.smokeInHand)
        for _ in 0..<30 { game.update(dt: dt, playerCmd: UserCmd(yaw: p.yaw, pitch: p.pitch)) }
        cmd = UserCmd(yaw: p.yaw, pitch: p.pitch)
        cmd.fire = true
        cmd.firePressed = true
        let shotsBefore = game.statsShots
        game.update(dt: dt, playerCmd: cmd)
        for _ in 0..<40 { game.update(dt: dt, playerCmd: UserCmd(yaw: p.yaw, pitch: p.pitch)) }
        let thrown = game.thrownGrenades.first { $0.kind == .smoke }
        check("the trigger let go throws it, and fires nothing", thrown != nil && p.smokes == 0 && game.statsShots == shotsBefore && p.grenadeInHand == 0 && p.grenades == 1,
              "\(game.thrownGrenades.count) flying, \(p.smokes) left")
        check("a smoke in the air is not a frag to run from", game.grenadeThreat(to: p) == nil)
        for _ in 0..<90 { game.update(dt: dt, playerCmd: UserCmd(yaw: p.yaw, pitch: p.pitch)) }
        check("it pops where it stopped", game.thrownGrenades.isEmpty && w.smoke.clouds.count == 1 && game.statsSmokes >= 1)
        game.clearSmokes()

        // Buying in a 5v5 match: $400, one at a time -------------------------------------------------------------------
        p.pos = (p.team == .attackers ? game.map.attackerBuy.min + game.map.attackerBuy.max : game.map.defenderBuy.min + game.map.defenderBuy.max) * 0.5
        p.pos.y = 0
        game.timeLeft = Game.roundTime
        p.smokes = 0
        p.money = 1000
        check("a smoke is bought in a 5v5 match for $400", game.buy(Game.smokeBuyCode) && p.smokes == 1 && p.money == 600, "$\(p.money)")
        check("and only one is carried", !game.buy(Game.smokeBuyCode) && p.smokes == 1 && p.money == 600)
        p.pos = float3(0, 0, 28)

        // Royale: loot, the fallen, the station; and bots ------------------------------------------------------------
        do {
            let rmap = GameMap(id: .timberfall)
            if rmap.royale == nil { rmap.royale = RoyaleSim.makeTestLayout(rmap) }
            let g = Game(map: rmap)
            g.setupRoyale(player: CharacterRoster.fallback, squads: 4, size: 2, seed: 4)
            let r = g.royale!
            let smokesOnMap = r.loot.filter { $0.type == .smoke }.count
            check("smoke grenades lie about with the supplies", smokesOnMap > 0, "\(smokesOnMap) piles, \(r.loot.filter { $0.type == .frag }.count) of frags")
            for s in g.soldiers where s.kit.aboard { g.leaveShip(s, r) }
            r.phase = .live
            for s in g.soldiers { s.brain = nil }
            let me = g.player!
            let st = r.stations[0]
            let ahead = float3(sin(st.yaw), 0, cos(st.yaw))
            me.pos = st.pos + ahead * 1.5
            me.pos.y = g.world.groundHeight(at: me.pos + float3(0, 2, 0))
            me.vel = .zero
            me.alive = true
            me.kit.downed = false
            me.money = 2000
            let row = g.royaleShop(for: me).first { $0.item == .smoke }
            check("the buy station sells them: code 56, $250", row != nil && row!.available && row!.code == 56 && row!.price == 250)
            // In the inventory: one to a space (`Inventory.swift`).
            me.kit.bag.clear()
            check("one is bought into a space of the inventory", g.buy(RoyaleShopItem.smoke.rawValue) && me.smokes == 1 && me.kit.bag.used == 1
                  && me.money == 1750, "\(me.smokes), \(me.kit.bag.used) spaces, $\(me.money)")
            check("a second takes a second space", g.buy(RoyaleShopItem.smoke.rawValue) && me.smokes == 2 && me.kit.bag.used == 2, "\(me.kit.bag.used) spaces")
            while me.kit.bag.free > 0 { _ = me.kit.bag.add(.medpack, 2) }
            let fullRow = g.royaleShop(for: me).first { $0.item == .smoke }
            check("with the inventory full, the station won't sell one", fullRow?.available == false && !g.buy(RoyaleShopItem.smoke.rawValue)
                  && me.smokes == 2 && me.money == 1500, "\(me.smokes), $\(me.money)")
            // Walked over by a person: left lying, room or none. Use takes them while there's room.
            r.addLoot(LootItem(type: .smoke, count: 2, pos: me.pos + float3(0, 0.05, 0)))
            let pile = r.loot.count - 1
            g.royaleAfter(me, before: me.reserve)
            check("full, walked over, a pile is left", !r.loot[pile].taken && r.loot[pile].count == 2 && me.smokes == 2)
            me.kit.bag.clear()
            _ = me.kit.bag.add(.medpack, 2 * (Bag.spaces - 1))
            g.royaleAfter(me, before: me.reserve)
            check("with room, walked over, it is still left: people pick up with Use", me.smokes == 0 && r.loot[pile].count == 2 && !r.loot[pile].taken,
                  "\(me.smokes) carried, \(r.loot[pile].count) left")
            g.takeLoot(pile, by: me)
            check("with one space free, Use takes one and leaves one", me.smokes == 1 && r.loot[pile].count == 1 && !r.loot[pile].taken,
                  "\(me.smokes) carried, \(r.loot[pile].count) left")
            me.kit.bag.clear()
            g.takeLoot(pile, by: me)
            check("with room, the rest is taken", me.smokes == 1 && r.loot[pile].taken, "\(me.smokes) carried, \(r.loot[pile].count) left")
            // Someone killed with smokes leaves them, in the death box.
            let other = g.soldiers.first { !$0.isPlayer && $0.squad != me.squad }!
            other.alive = true
            other.smokes = 2
            let before = r.loot.count
            g.kill(other, by: me, weapon: "test", headshot: false)
            check("someone killed with smokes leaves them, in the death box", r.loot[before...].contains { $0.type == .smoke && $0.count == 2 && $0.box >= 0 })

            // A bot hurt in a fight, getting out of it, throws one between itself and them; and one going to a squadmate
            // the enemy can see, between them.
            let bot = g.soldiers.first { !$0.isPlayer && $0.squad == me.squad }!
            let foe = g.soldiers.first { $0.squad != me.squad && $0 !== other }!
            func standAt(_ s: Soldier, _ q: float3) {
                s.alive = true
                s.kit.downed = false
                s.health = 100
                s.pos = float3(q.x, g.world.groundHeight(at: q + float3(0, 3, 0)), q.z)
                s.vel = .zero
            }
            // Find a clear line 18 m long for the two of them, round the station (the forest is thick), on flat ground with
            // nothing low in the way for the first few metres, so a smoke thrown along it lands where it is thrown.
            var lineFound = false
            var tried = 0, walled = 0
            search: for ring: Float in [6, 10, 14, 18, 24] {
                for j in 0..<8 {
                    let ja = Float(j) / 8 * 2 * .pi + ring
                    let open = st.pos + float3(cos(ja), 0, sin(ja)) * ring
                    for k in 0..<24 {
                        let a = Float(k) / 24 * 2 * .pi
                        let dir = float3(cos(a), 0, sin(a))
                        standAt(bot, open)
                        standAt(foe, open + dir * 18)
                        tried += 1
                        if !g.world.lineOfSight(bot.eye, foe.chest) { walled += 1 }
                        let knee = float3(0, 0.3, 0)
                        let flat = (1...7).allSatisfy { abs(g.world.groundHeight(at: bot.pos + dir * Float($0) + float3(0, 2, 0)) - bot.pos.y) < 0.5 }
                        if flat, g.world.lineOfSight(bot.pos + knee, bot.pos + dir * 8 + knee),
                           g.world.canSee(bot.eye, foe.chest) && g.world.canSee(foe.eye, bot.chest) {
                            lineFound = true
                            break search
                        }
                    }
                }
            }
            check("a clear line for the bot test", lineFound, "\(tried) tried, \(walled) walled off, the rest behind leaves")
            bot.botSkills = BotSkills(movement: 2, aim: 3, strategy: 3)
            let b = BotBrain(soldier: bot)
            bot.brain = b
            b.reset()
            func decide(engaged: Bool) -> (thrown: Bool, at: float3?) {
                b.smokeT = 0
                for _ in 0..<80 {
                    var c = UserCmd()
                    b.target = foe
                    b.hasLOS = true
                    b.lastSeenAge = 0
                    bot.grenadeTarget = nil
                    b.smokeCover(g, cmd: &c, engaged: engaged, dt: 0.25)
                    if c.smoke { return (true, bot.grenadeTarget) }
                }
                return (false, nil)
            }
            bot.smokes = 1
            bot.health = 100
            b.coverSpot = nil
            check("a healthy bot in a fight keeps its smoke", !decide(engaged: true).thrown)
            bot.health = 30
            b.coverSpot = bot.pos - normalize(foe.pos - bot.pos) * 6
            let away = decide(engaged: true)
            let toFoe = normalize(float2(foe.pos.x - bot.pos.x, foe.pos.z - bot.pos.z))
            let landed = away.at.map { float2($0.x - bot.pos.x, $0.z - bot.pos.z) }
            check("a hurt bot going for cover throws one between itself and them", away.thrown && landed.map { dot($0, toFoe) > 2 && length($0) < 6 } == true,
                  landed.map { String(format: "%.1f m toward them, %.1f m off", dot($0, toFoe), length($0)) } ?? "none")
            // Thrown for real: it flies and pops into a cloud between them.
            bot.grenadeTarget = away.at
            var go = UserCmd()
            go.smoke = true
            _ = g.updateThrow(bot, cmd: go, dt: dt)
            for _ in 0..<40 { _ = g.updateThrow(bot, cmd: UserCmd(), dt: dt); g.updateGrenades(dt: dt) }
            for _ in 0..<200 { g.updateGrenades(dt: dt) }
            let popped = g.smokes.first
            check("and it pops there, hiding them from each other", g.smokes.count == 1 && !g.world.canSee(foe.eye, bot.chest) && bot.smokes == 0,
                  "\(g.smokes.count) clouds, \(g.thrownGrenades.count) flying" + (popped.map { c in
                    String(format: ", %.1f m from the bot, %.1f from where it was aimed, %.1f s old, optical depth %.2f, ceiling %.1f, low reach %.1f-%.1f",
                           length(c.origin - bot.pos), length(c.origin - (away.at ?? c.origin)), c.age, g.world.smoke.opticalDepth(foe.eye, bot.chest),
                           c.ceiling, c.reachLow.min() ?? 0, c.reachLow.max() ?? 0) } ?? ""))
            g.clearSmokes()
            // A downed squadmate the enemy can see, with this bot on its way to them.
            bot.health = 100
            b.coverSpot = nil
            bot.smokes = 1
            let mate = me
            standAt(mate, bot.pos + normalize(foe.pos - bot.pos) * 5)
            mate.kit.downed = true
            mate.kit.reviver = -1
            for s in g.soldiers where s.squad == me.squad && s !== bot && s !== mate { s.pos.y -= 300 }
            let revive = decide(engaged: false)
            let fromMate = revive.at.map { float2($0.x - mate.pos.x, $0.z - mate.pos.z) }
            let mateToFoe = normalize(float2(foe.pos.x - mate.pos.x, foe.pos.z - mate.pos.z))
            check("a bot going to revive a squadmate the enemy can see smokes them first", revive.thrown && fromMate.map { dot($0, mateToFoe) > 1 && length($0) < 3.5 } == true,
                  fromMate.map { String(format: "%.1f m out from them toward the enemy", dot($0, mateToFoe)) } ?? "none")
            bot.smokes = 0
            check("and without one, nothing", !decide(engaged: false).thrown)
            mate.kit.downed = false
            // Bots value smokes lying about, while they have none and room to spare.
            bot.kit.bag.clear()
            check("a bot without a smoke wants one off the floor", b.lootValue(LootItem(type: .smoke, count: 1, pos: bot.pos), g) > 0
                  && { bot.smokes = 1; return b.lootValue(LootItem(type: .smoke, count: 1, pos: bot.pos), g) == 0 }())
        }

        // Bots in a 5v5 match buy smokes and throw them -------------------------------------------------------------
        do {
            let m = GameMap(id: .saltline)
            _ = MapBuilder.buildGeometry(map: m, renderer: renderer)
            let g = Game(map: m)
            g.setupTeams(player: CharacterRoster.fallback, name: "Tester")
            g.playerAutopilot = true
            g.startMatch()
            var bought = 0, steps = 0, rounds = 0, last = g.roundNumber
            while g.statsSmokes == 0 && rounds < 20 && steps < 60 * 60 * 50 {
                if g.matchOver {
                    g.startMatch()
                    last = g.roundNumber
                }
                g.update(dt: dt, playerCmd: nil)
                steps += 1
                if g.phase == .freeze { bought = Swift.max(bought, g.soldiers.filter { $0.smokes > 0 }.count) }
                if g.roundNumber != last {
                    last = g.roundNumber
                    rounds += 1
                }
            }
            check("bots buy smokes in a 5v5 match", bought > 0, "up to \(bought) carrying one in a freeze")
            check("and throw them in a fight", g.statsSmokes > 0, "\(g.statsSmokes) thrown in \(rounds) rounds")
        }

        // Online: a client's smoke, thrown through the host and seen by both ----------------------------------------
        online(renderer, check: check)

        print(failures == 0 ? "smoke-test: all passed" : "smoke-test: \(failures) failed")
        return failures == 0
    }

    /// A host and a client in one process on loopback (a port the system picks): the client throws a smoke with its own
    /// key, the host throws it for them, and both grow the same cloud that both are blind through.
    private static func online(_ renderer: Renderer, check: (String, Bool, String) -> Void) {
        let hostMap = GameMap(), clientMap = GameMap()
        _ = MapBuilder.buildGeometry(map: clientMap, renderer: renderer)
        _ = MapBuilder.buildGeometry(map: hostMap, renderer: renderer)
        let hostGame = Game(map: hostMap), clientGame = Game(map: clientMap)
        hostGame.playerAutopilot = false
        let host = NetHost(game: hostGame, hostName: "SmokeHost", hostCharacter: "rook")
        host.start(port: 0, advertise: false)
        func wait(_ seconds: Double, _ body: () -> Bool) -> Bool {
            let end = Date().addingTimeInterval(seconds)
            while Date() < end {
                if body() { return true }
                Thread.sleep(forTimeInterval: 0.002)
            }
            return false
        }
        let dt: Float = 1 / 60
        guard wait(3, { host.server.boundPort != 0 }), host.server.boundPort != 27777 else {
            check("online: the host opens a port of its own", false, "")
            return
        }
        let socket = NetClient(host: "127.0.0.1", port: host.server.boundPort)!
        let client = NetGameClient(client: socket, game: clientGame, name: "SmokeClient", characterId: "osei")
        client.start()
        func stepHost() {
            host.pump()
            if host.started { hostGame.update(dt: dt, playerCmd: nil) }
            host.flush(dt: dt)
        }
        func expect(_ name: String, _ ok: Bool, _ detail: String = "") { check(name, ok, detail) }
        expect("online: the client reaches the lobby", wait(5) {
            stepHost()
            client.tick(dt: dt, cmd: nil)
            return client.state == .lobby
        })
        host.beginMatch()
        expect("online: and the match", wait(5) {
            stepHost()
            client.tick(dt: dt, cmd: nil)
            return client.state == .playing
        })
        guard client.state == .playing, let you = clientGame.player else { return }
        let remote = hostGame.soldiers[you.id]
        // Nobody else doing anything, the round live.
        for s in hostGame.soldiers where s !== remote { s.brain = nil }
        func play(_ seconds: Double, _ cmd: () -> UserCmd = { UserCmd() }, until done: () -> Bool) -> Bool {
            wait(seconds) {
                hostGame.phase = .live
                hostGame.timeLeft = 999
                stepHost()
                var c = cmd()
                c.yaw = you.yaw
                c.pitch = you.pitch
                client.tick(dt: dt, cmd: c)
                return done()
            }
        }
        remote.smokes = 1
        remote.grenades = 0
        remote.flashbangs = 0
        expect("online: the client is told it carries a smoke", play(4) { you.smokes == 1 })
        var held = 0
        let threw = play(4, {
            held += 1
            var c = UserCmd()
            c.smoke = held < 8
            return c
        }) { hostGame.thrownGrenades.contains { $0.kind == .smoke && $0.owner == remote.id } || !hostGame.smokes.isEmpty }
        expect("online: the client's smoke key throws one on the host", threw && remote.smokes == 0, "\(remote.smokes) left on the host")
        expect("online: the client sees it fly as a smoke", play(2) { clientGame.thrownGrenades.contains { $0.kind == .smoke } || !clientGame.smokes.isEmpty })
        expect("online: it pops on both", play(5) { !hostGame.smokes.isEmpty && !clientGame.smokes.isEmpty },
               "host \(hostGame.smokes.count), client \(clientGame.smokes.count)")
        _ = play(1.5) { false }
        if let h = hostGame.smokes.first, let c = clientGame.smokes.first {
            let apart = zip(h.lobes, c.lobes).map { length(float3($0.x, $0.y, $0.z) - float3($1.x, $1.y, $1.z)) + abs($0.w - $1.w) }.max() ?? 99
            expect("online: the same cloud, grown the same way on both", h.id == c.id && length(h.origin - c.origin) < 0.01 && apart < 0.35 && h.reachLow == c.reachLow,
                   String(format: "lobes within %.2f m, ages %.2f and %.2f s", apart, h.age, c.age))
            let mid = float3(h.bounds.x, h.origin.y + 1.3, h.bounds.z)
            let a = mid + float3(6, 0, 0.3), b = mid - float3(6, 0, -0.3)
            expect("online: and both are blind through it", !hostGame.world.canSee(a, b) && !clientGame.world.canSee(a, b))
        }
        client.stop()
        host.stop()
    }
}
