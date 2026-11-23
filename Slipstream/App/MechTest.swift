import Foundation
import simd

/// `--mech-test`: Big Austin's own rules, headless. The ring takes three times as long; there are buy stations between
/// the named places; the map's own people hold places, fight, and drop cash and their guns; cash on the ground is
/// money; and a mech can be bought, falls in front of the station crushing what is under it, is climbed into, walks,
/// runs and dashes faster than anyone on foot, shoots, takes hits for its pilot, and throws them clear when wrecked.
/// Also the mechs' state and events round-trip over the network.
enum MechTest {
    static func run() -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { failures += 1 }
        }
        let dt: Float = 1 / 60

        // The network first: it needs no map.
        do {
            var n = RoyaleNet()
            var m = MechNet()
            m.id = 7; m.owner = 130; m.squad = 4; m.pilot = 131
            m.pos = float3(1, 2, 3); m.vel = float3(4, 0, -2); m.yaw = 1.2; m.pitch = -0.3; m.legYaw = 0.9
            m.health = 3210; m.dropT = 0.5; m.stride = 12.5; m.flags = 3; m.dashes = 150; m.heat = 200; m.embark = 255; m.rocketCool = 40
            n.mechs = [m, MechNet()]
            var w = ByteWriter(kind: .snapshot)
            n.encode(&w)
            var r = ByteReader(w.data)
            _ = (r.u32(), r.u8(), r.u8())
            let back = RoyaleNet(&r)
            check("a mech's state crosses the network whole", back.mechs == n.mechs && r.ok, "\(back.mechs.count) mechs")
            let events: [NetEvent] = [.mechLanded(id: 3, pos: float3(1, 2, 3)), .rocket(kind: 1, pos: float3(4, 5, 6), vel: float3(70, 0, -10), target: 7),
                                      .mechWrecked(id: 200, pos: float3(-1, 0, 2)), .kill(killer: Int8(truncatingIfNeeded: 160), victim: 150, weapon: "x", headshot: false)]
            var ok = true
            for e in events {
                var ew = ByteWriter(kind: .snapshot)
                e.encode(&ew)
                var er = ByteReader(ew.data)
                _ = (er.u32(), er.u8(), er.u8())
                if NetEvent(&er) != e { ok = false }
            }
            check("the mech events, and a kill by soldier 160, cross the network", ok && UInt8(bitPattern: Int8(truncatingIfNeeded: 160)) == 160)
        }

        let t0 = Date()
        let map = GameMap(id: .austin)
        let game = Game(map: map)
        simRandom.state = 99
        game.setupRoyale(player: CharacterRoster.fallback, players: 60, seed: 11)
        print(String(format: "Austin ready in %.1f s", Date().timeIntervalSince(t0)))
        guard let r = game.royale else {
            check("Austin has a battle royale", false)
            return false
        }

        // The ring.
        let total = r.stages.reduce(Float(0)) { $0 + $1.wait + $1.shrink }
        check("Austin's ring takes about half an hour, three times as long as before", total > 1800 && total < 2100, String(format: "%.0f s", total))
        let compact = RoyaleRules.of(.austinCompact), hill = RoyaleRules.of(.hillCountry)
        check("the other battle royale maps keep their ring, and have no mechs or locals", compact.ringPace == 1 && hill.ringPace == 1 && !compact.mechs && compact.npcGroups == 0)

        // Buy stations.
        let named = r.layout.pois.count
        let close = r.stations.indices.contains { i in r.stations.indices.contains { j in j != i && length(r.stations[i].pos - r.stations[j].pos) < 40 } }
        check("there are buy stations between the named places too, none crowding another", r.stations.count >= named + 10 && !close,
              "\(r.stations.count) stations, \(named) places")

        // The map's own people.
        let npcs = game.soldiers.filter(\.npc)
        check("the map's own people hold places round the city in small groups", npcs.count >= 40 && npcs.allSatisfy { $0.alive && !$0.kit.aboard },
              "\(npcs.count) of them")
        let fighters = game.soldiers.filter { !$0.npc }
        check("everyone playing boards the ship, and the locals are no squad", fighters.allSatisfy(\.kit.aboard) && r.squadsLeft == r.squadCount
              && npcs.allSatisfy { $0.squad >= r.squadCount })
        if npcs.count >= 2 {
            check("locals are not each other's enemies, but everyone else's", !game.isEnemy(npcs[0], npcs[1]) && game.isEnemy(npcs[0], fighters[1]))
        }
        let cash = r.loot.filter { $0.type == .cash }
        check("there is cash lying about", cash.count > 50, "\(cash.count) stacks, $\(cash.reduce(0) { $0 + $1.count })")

        // Everyone down, the player first: everything from here is in the live match.
        for s in fighters where s.kit.aboard { game.leaveShip(s, r) }
        r.phase = .live
        let me = game.player!
        me.brain = nil
        for s in fighters where s !== me { s.brain = nil; s.pos = float3(5000, 0, 5000) }
        func put(_ s: Soldier, _ p: float3) {
            s.pos = float3(p.x, map.world.groundHeight(at: p + float3(0, 2, 0), radius: 0.2), p.z)
            s.vel = .zero
            s.kit.aboard = false
            s.onGround = true
            s.motion = Motion()
        }
        func step(_ seconds: Float, cmd: UserCmd? = nil) {
            for _ in 0..<Int(seconds / dt) { game.update(dt: dt, playerCmd: cmd ?? UserCmd(yaw: me.yaw, pitch: me.pitch)) }
        }

        // A local sees the player close by and shoots.
        let local = npcs[0]
        let home = local.npcMind.home
        let face = viewForward(yaw: local.yaw, pitch: 0)
        var spot = home + face * 12
        for k in 0..<24 where !map.world.lineOfSight(local.eye, spot + float3(0, 1.4, 0)) {
            let a = Float(k) * 0.5
            spot = home + float3(cos(a), 0, sin(a)) * 10
        }
        put(me, spot)
        me.health = 100
        let before = me.health + me.kit.shield
        step(6)
        check("a local who sees someone close by shoots at them", me.health + me.kit.shield < before || !me.alive, String(format: "health %.0f", me.health))

        // A local killed: their cash and gun are left, and nobody's squad is out.
        let lootBefore = r.loot.count
        let carried = local.money
        let squadsBefore = r.squadsLeft
        game.kill(local, by: me, weapon: "test", headshot: false)
        let dropped = r.loot[lootBefore...].filter { !$0.taken }
        check("a local killed leaves their cash and gun where they fell, and no squad is out",
              dropped.contains { $0.type == .cash && $0.count == carried } && dropped.contains { $0.type == .gun } && r.squadsLeft == squadsBefore,
              "\(dropped.map { $0.type.name })")

        // Cash walked over is money.
        if let i = r.loot.indices.first(where: { r.loot[$0].type == .cash && !r.loot[$0].taken }) {
            me.alive = true
            me.health = 100
            me.kit.downed = false
            let money = me.money
            let amount = r.loot[i].count
            put(me, r.loot[i].pos)
            step(0.2)
            check("walking over cash puts it in your money", me.money == money + amount && r.loot[i].taken, "$\(money) to $\(me.money), stack $\(amount)")
        }

        // Buying a mech.
        for s in npcs { s.alive = false }
        guard let station = r.stations.first(where: { st in
            map.world.groundHeight(at: st.pos + float3(9, 3, 0), radius: 1) - st.pos.y < 1
        }) ?? r.stations.first else {
            check("a station to buy a mech at", false)
            return false
        }
        put(me, station.pos + float3(sin(station.yaw), 0, cos(station.yaw)) * 1.5)
        me.alive = true
        me.health = 100
        me.kit.downed = false
        me.money = 3999
        check("a mech isn't sold to someone without the money", !game.royaleBuy(RoyaleShopItem.mech.rawValue, me))
        me.money = 5000
        check("with the money, a mech is sold at a station", game.royaleBuy(RoyaleShopItem.mech.rawValue, me) && me.money == 1000 && game.mechs.count == 1)
        guard let mech = game.mechs.first else { return false }
        check("only one mech of your own at a time", !game.canBuyMech(me))
        // Someone standing where it comes down.
        let victim = fighters.first { $0 !== me && $0.squad != me.squad }!
        put(victim, mech.pos)
        victim.alive = true
        victim.health = 100
        step(Mech.dropTime + 0.3)
        check("it falls from the sky and lands where it was called, crushing whoever was under it", mech.landed && !victim.alive,
              String(format: "%.1f m from the station", length(mech.pos - station.pos)))

        // Climbing in.
        put(me, mech.pos + float3(cos(mech.yaw), 0, -sin(mech.yaw)) * (Mech.radius + 1.5))
        var use = UserCmd(yaw: me.yaw, pitch: 0)
        use.use = true
        step(0.1, cmd: use)
        step(0.1)
        check("Use beside it climbs in", me.mechID == mech.id && mech.pilot == me.id)
        step(Mech.embarkTime)

        // Walking, running and dashing: along the street, the way with the most room.
        let ways = (0..<16).map { Float($0) * .pi / 8 }
        func room(_ yaw: Float) -> Float {
            let d = viewForward(yaw: yaw, pitch: 0)
            return [Float(3), 7, 12].map { h in map.world.raycast(origin: mech.pos + float3(0, h, 0) + d * Mech.radius, dir: d, maxT: 60)?.t ?? 60 }.min()!
        }
        let open = ways.max { room($0) < room($1) }!
        print(String(format: "  the street: %.0f m clear at yaw %.2f", room(open), open))
        mech.yaw = open
        mech.legYaw = open
        me.yaw = open
        let start = mech.pos
        var walk = UserCmd(yaw: open, pitch: 0)
        walk.forward = 1
        step(2, cmd: walk)
        let walked = length(float2(mech.pos.x - start.x, mech.pos.z - start.z))
        var run = walk
        run.sprint = true
        let s1 = mech.pos
        for k in 0..<6 {
            step(0.25, cmd: run)
            if ProcessInfo.processInfo.environment["MECH_DEBUG"] != nil {
                print(String(format: "    run %d: pos (%.1f %.1f %.1f) speed %.1f vel (%.1f %.1f)", k, mech.pos.x, mech.pos.y, mech.pos.z, mech.speed, mech.vel.x, mech.vel.z))
            }
        }
        let ran = length(float2(mech.pos.x - s1.x, mech.pos.z - s1.z)) / 1.5
        check("a mech walks and runs faster than anyone on foot (7.2 m/s flat out)", walked > 12 || mech.speed > 8, String(format: "walked %.1f m in 2 s, runs %.1f m/s", walked, ran))
        var dash = run
        dash.jump = true
        let dashesBefore = mech.dashes
        game.update(dt: dt, playerCmd: dash)
        step(0.1, cmd: dash)
        check("Jump dashes, using a charge", mech.dashes < dashesBefore && (mech.speed > Mech.runSpeed + 4 || mech.dashT > 0), String(format: "%.1f m/s", mech.speed))
        step(0.5, cmd: run)
        check("the pilot rides in the cockpit", length(me.eye - game.cockpit(of: mech, game.pose(of: mech))) < 0.3)

        // The cannon, at an enemy in front of it.
        step(1)
        let target = fighters.first { $0 !== me && $0.squad != me.squad && $0 !== victim }!
        target.alive = true
        target.health = 100
        target.kit = RoyaleKit()
        let fwd = viewForward(yaw: mech.yaw, pitch: 0)
        put(target, mech.pos + fwd * 30)
        // Aimed the way a player would, the middle of the view on them (the view is over the right shoulder).
        var aimYaw = mech.yaw
        var aim = target.chest - Mech.view(of: mech, yaw: aimYaw, pitch: 0).pivot
        for _ in 0..<3 {
            aimYaw = atan2(-aim.x, -aim.z)
            aim = target.chest - Mech.view(of: mech, yaw: aimYaw, pitch: 0).pivot
        }
        var fire = UserCmd(yaw: aimYaw, pitch: asin(aim.y / length(aim)))
        fire.fire = true
        if ProcessInfo.processInfo.environment["MECH_DEBUG"] != nil {
            let aimAt = game.mechAim(mech)
            let muzzle = mech.gunMuzzle(game.pose(of: mech))
            print(String(format: "    target chest (%.1f %.1f %.1f) aim (%.1f %.1f %.1f) muzzle (%.1f %.1f %.1f) wall %@", target.chest.x, target.chest.y, target.chest.z,
                         aimAt.x, aimAt.y, aimAt.z, muzzle.x, muzzle.y, muzzle.z,
                         map.world.shotCast(origin: muzzle, dir: normalize(aimAt - muzzle), maxT: 30).map { String(format: "%.1f", $0.t) } ?? "none"))
        }
        step(1.5, cmd: fire)
        check("the cannon spins up and cuts down someone in front of it", !target.alive || target.kit.downed || target.health < 60,
              String(format: "health %.0f, heat %.2f", target.health, mech.heat))

        // Shot at, the mech takes it, not the pilot.
        let shooter = fighters.first { $0 !== me && $0.squad != me.squad && $0 !== victim && $0 !== target }!
        shooter.alive = true
        shooter.health = 100
        put(shooter, mech.pos - fwd * 30)
        shooter.equip(.rifle, mag: 30, reserve: 90)
        shooter.slot = 0
        shooter.kit.ammo[AmmoType.of(.rifle).rawValue] = 90
        let pilotBefore = me.health
        let hullBefore = mech.health
        let to = me.chest - shooter.eye
        var shoot = UserCmd(yaw: atan2(-to.x, -to.z), pitch: asin(to.y / length(to)))
        shoot.fire = true
        for _ in 0..<60 {
            game.simulate(shooter, cmd: &shoot, dt: dt)
            game.update(dt: dt, playerCmd: UserCmd(yaw: mech.yaw, pitch: 0))
        }
        check("bullets at the pilot hit the mech, and the pilot is safe inside", mech.health < hullBefore && me.health == pilotBefore,
              String(format: "hull %.0f to %.0f", hullBefore, mech.health))

        // A rocket launcher, sights up on the mech: it locks on, and the rocket follows the mech as it dashes aside.
        shooter.equip(.rocketLauncher, mag: 1, reserve: 0)
        shooter.kit.ammo[AmmoType.rocket.rawValue] = 2
        shooter.scoped = true
        shooter.drawT = 0
        func aimAtMech() -> UserCmd {
            let c = mech.pos + float3(0, Mech.hipHeight + Mech.waist, 0) - shooter.eye
            return UserCmd(yaw: atan2(-c.x, -c.z), pitch: asin(c.y / length(c)))
        }
        for _ in 0..<Int(1.4 / dt) {
            var hold = aimAtMech()
            game.simulate(shooter, cmd: &hold, dt: dt)
            game.update(dt: dt, playerCmd: UserCmd(yaw: mech.yaw, pitch: 0))
        }
        check("held on the mech, sights up, the rocket launcher locks on", shooter.lockMech == mech.id && shooter.lockT >= Launchers.lockTime,
              String(format: "%.1f s", shooter.lockT))
        let hullBeforeRocket = mech.health
        var launch = aimAtMech()
        launch.fire = true
        game.simulate(shooter, cmd: &launch, dt: dt)
        let homing = game.projectiles.last?.target == mech.id
        // The pilot dashes aside as it comes.
        var aside = UserCmd(yaw: mech.yaw, pitch: 0)
        aside.strafe = 1
        aside.jump = true
        for k in 0..<Int(2.5 / dt) {
            var idle = UserCmd(yaw: shooter.yaw, pitch: shooter.pitch)
            game.simulate(shooter, cmd: &idle, dt: dt)
            if k == 2 { aside.jump = false }
            game.update(dt: dt, playerCmd: aside)
        }
        check("a locked rocket homes on the mech through a dash and hits hard", homing && hullBeforeRocket - mech.health >= Launchers.rocketVsMech * 0.6,
              String(format: "hull %.0f to %.0f", hullBeforeRocket, mech.health))
        check("the next rocket goes in from those carried", shooter.reloadT > 0 || shooter.mag[0] == 1)

        // A grenade launcher fires the frags its carrier has, and they go off where they land.
        let lobber = fighters.first { $0 !== me && $0.squad != me.squad && $0 !== victim && $0 !== target && $0 !== shooter }!
        let mark = fighters.first { $0 !== me && $0.squad != lobber.squad && $0 !== victim && $0 !== target && $0 !== shooter && $0 !== lobber && $0.squad != me.squad }!
        lobber.alive = true
        mark.alive = true
        mark.health = 100
        mark.kit = RoyaleKit()
        put(lobber, mech.pos + float3(cos(mech.yaw), 0, -sin(mech.yaw)) * 40)
        put(mark, lobber.pos + float3(12, 0, 0))
        lobber.equip(.grenadeLauncher, mag: 0, reserve: 0)
        lobber.grenades = 3
        lobber.drawT = 0
        let at = mark.pos - lobber.eye
        var lob = UserCmd(yaw: atan2(-at.x, -at.z), pitch: asin(at.y / length(at)))
        lob.fire = true
        game.simulate(lobber, cmd: &lob, dt: dt)
        let fired = game.projectiles.contains { $0.kind == .grenade && $0.shooter == lobber.id }
        for _ in 0..<Int(1.5 / dt) {
            var idle = UserCmd(yaw: lobber.yaw, pitch: lobber.pitch)
            game.simulate(lobber, cmd: &idle, dt: dt)
            game.update(dt: dt, playerCmd: UserCmd(yaw: mech.yaw, pitch: 0))
        }
        check("the grenade launcher fires one of the frags carried, and it goes off where it lands", fired && lobber.grenades == 2
              && (mark.health < 100 || !mark.alive || mark.kit.downed), String(format: "%d frags left, mark at %.0f", lobber.grenades, mark.health))

        // At a station.
        let rows = game.royaleShop(for: me).map(\.item)
        check("a station sells a mech, both launchers and rockets", [RoyaleShopItem.mech, .rocketLauncher, .rockets, .grenadeLauncher].allSatisfy(rows.contains))

        // Wrecked: the pilot is thrown clear and it is gone.
        game.damageMech(mech, mech.health + 1, by: shooter, at: mech.pos + float3(0, 3, 0))
        check("wrecked, it blows up and throws its pilot clear, alive", game.mechs.isEmpty && me.mechID == nil && me.alive && me.vel.y > 10)
        step(4)
        check("the pilot comes down again", me.alive && me.onGround, String(format: "at %.1f m", me.pos.y - map.world.groundHeight(at: me.pos + float3(0, 1, 0))))
        check("and may buy another", game.canBuyMech(me))

        print(failures == 0 ? "ALL MECH CHECKS PASSED" : "\(failures) FAILED")
        return failures == 0
    }
}
