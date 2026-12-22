import Foundation
import simd

/// `--mech-test`: Big Austin's own rules, headless. The ring takes three times as long; there are buy stations between
/// the named places; the map's own people hold places, fight, and drop cash and their guns; cash on the ground is
/// money; and a mech can be bought, falls in front of the station crushing what is under it, is climbed into, walks,
/// runs and dashes faster than anyone on foot, shoots, takes hits for its pilot, and throws them clear when wrecked.
/// Also the mechs' state and events round-trip over the network. Then the same for the second kind, the ANVIL
/// (`MechTestAnvil.swift`).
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
        for s in fighters where s !== me { s.brain = nil; s.pos = float3(5000, 0, 5000); s.health = 1e7 }
        // (Out beyond the ring, which burns them: with health to spare, or the match is won while the mechs are tried.)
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
        func seen(_ p: float3) -> Bool {
            let g = map.world.groundHeight(at: p + float3(0, 2, 0), radius: 0.2)
            return abs(g - home.y) < 2 && map.world.lineOfSight(local.eye, float3(p.x, g + 1.4, p.z)) && map.world.lineOfSight(local.eye, float3(p.x, g + 0.9, p.z))
        }
        for k in 0..<24 where !seen(spot) {
            let a = Float(k) * 0.5
            spot = home + float3(cos(a), 0, sin(a)) * 10
        }
        put(me, spot)
        me.health = 100
        let before = me.health + me.kit.shield
        step(6)
        // (Locals are poor shots: as long again if every round went wide.)
        if me.alive && me.health + me.kit.shield >= before { step(6) }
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

        // Cash: walked over, it stays down (people pick up with Use); taken, it is money.
        if let i = r.loot.indices.first(where: { r.loot[$0].type == .cash && !r.loot[$0].taken }) {
            me.alive = true
            me.health = 100
            me.kit.downed = false
            let money = me.money
            let amount = r.loot[i].count
            put(me, r.loot[i].pos)
            step(0.2)
            let walked = me.money == money && !r.loot[i].taken
            game.takeLoot(i, by: me, swapping: true)
            check("cash walked over stays down, and picked up is money", walked && me.money == money + amount && r.loot[i].taken,
                  "$\(money) to $\(me.money), stack $\(amount)")
        }

        // Buying a mech.
        for s in npcs { s.alive = false }
        guard let station = LevelGround.station(r, near: -600, -80) else {
            check("a station to buy a mech at", false)
            return false
        }
        put(me, station.pos + float3(sin(station.yaw), 0, cos(station.yaw)) * 1.5)
        me.alive = true
        me.health = 100
        me.kit.downed = false

        // A mobile buy station: bought at a station, carried one at a time, planted with Buy away from the stations; a
        // station for anyone from then on.
        do {
            let before = r.stations.count
            let code = RoyaleShopItem.mobileStation.rawValue, plant = RoyaleShopItem.plantStation.rawValue
            me.money = RoyaleShopItem.mobileStationPrice + 100
            check("a station sells a mobile buy station for $2,000, and they carry it", game.royaleBuy(code, me) && me.kit.mobileStation && me.money == 100)
            me.money = 5000
            check("one carried at a time", game.royaleShop(for: me).first { $0.item == .mobileStation }?.available == false && !game.royaleBuy(code, me))
            check("at a station, Buy doesn't plant it", !game.buy(plant, for: me) && r.stations.count == before && me.kit.mobileStation)
            // Out in the open, well away from every station.
            var open = false
            for k in 0..<48 where !open {
                let a = Float(k) * 2.39996, d = 30 + Float(k) * 2
                let q = station.pos + float3(cos(a), 0, sin(a)) * d
                guard !r.stations.contains(where: { length(float2($0.pos.x - q.x, $0.pos.z - q.z)) < 12 }) else { continue }
                put(me, q)
                me.yaw = a
                open = game.plantSpot(for: me) != nil
            }
            check("open ground away from the stations to plant it on", open)
            let planted = game.buy(plant, for: me)
            let st = r.stations.last
            check("Buy there plants it in front of them: a station like the rest, theirs no longer to carry", planted && r.stations.count == before + 1
                  && st?.planted == true && st?.owner == me.id && !me.kit.mobileStation && st.map { length(float2($0.pos.x - me.pos.x, $0.pos.z - me.pos.z)) < 3.5 } == true, "")
            if let st {
                put(me, st.pos + float3(sin(st.yaw), 0, cos(st.yaw)) * 1.5)
                check("at its front, it's a station to buy at, and another mobile one can be bought there", game.royaleCanBuy(me) && game.royaleBuy(code, me) && me.kit.mobileStation)
            }
            me.kit.mobileStation = false
            r.stations.removeAll { $0.planted }
            put(me, station.pos + float3(sin(station.yaw), 0, cos(station.yaw)) * 1.5)
        }

        me.money = Mech.price - 1
        check("a mech isn't sold to someone without the money", !game.royaleBuy(RoyaleShopItem.mech.rawValue, me))
        me.money = Mech.price + 1000
        check("with the money ($10,000), a mech is sold at a station", game.royaleBuy(RoyaleShopItem.mech.rawValue, me) && me.money == 1000 && game.mechs.count == 1)
        guard let mech = game.mechs.first else { return false }
        check("with one of their own standing, they may still buy another", game.canBuyMech(me))
        // Someone standing where it comes down.
        let victim = fighters.first { $0 !== me && $0.squad != me.squad }!
        put(victim, mech.pos)
        victim.alive = true
        victim.health = 100
        step(game.dropWait + 0.3)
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
        // (Less a little if it came down on a car, which blows up under it.)
        check("it comes with half its armor and its cannon, nothing else", mech.health > Mech.baseHealth - 400 && mech.health <= Mech.baseHealth
              && mech.maxHealth == Mech.baseHealth && mech.features == .starting, "health \(Int(mech.health))")
        // Climbing out: the way in played backward (`MechBoarding.swift`), and down on their feet before it; then in again.
        do {
            step(0.2)
            var out = UserCmd(yaw: me.yaw, pitch: 0)
            out.use = true
            step(0.1, cmd: out)
            check("Use in the seat begins climbing out: still its pilot while it lets them down", mech.leaving && mech.pilot == me.id && me.mechID == mech.id)
            var opened: Float = 0, knelt: Float = 0
            for _ in 0..<Int(Mech.embarkTime * Mech.leaveTimeScale * 0.9 * 60) {
                step(1.0 / 60)
                opened = Swift.max(opened, Game.canopyAngle(mech))
                knelt = Swift.max(knelt, mech.states.kneel)
            }
            step(Mech.embarkTime * Mech.leaveTimeScale * 0.1 + 0.4)
            let ground = map.world.groundHeight(at: me.pos + float3(0, 3, 0), radius: 0.3)
            let apart = length(float2(me.pos.x - mech.pos.x, me.pos.z - mech.pos.z))
            check("on the way out its visor opens and it kneels; then they stand on the ground in front of it, out", opened > 1 && knelt > 0.9
                  && me.mechID == nil && mech.pilot == nil && !mech.leaving && me.alive && abs(me.pos.y - ground) < 0.3 && apart > Mech.radius && apart < Mech.radius + 8,
                  String(format: "visor %.2f, kneel %.2f, %.1f m from it, %.2f m off the ground", opened, knelt, apart, me.pos.y - ground))
            step(0.2)
            step(0.1, cmd: use)
            step(Mech.embarkTime + 0.2)
            check("and Use climbs back in", me.mechID == mech.id && mech.pilot == me.id && mech.embarkT >= 1)
        }
        let landedHealth = mech.health
        do {
            var bare = UserCmd(yaw: mech.yaw, pitch: 0)
            bare.fire = true
            bare.jump = true
            bare.grenade = true
            bare.drop = true
            step(0.6, cmd: bare)
            check("as it comes, the trigger fires its cannon, and it has no rockets, dash or sword", mech.spin > 0 && mech.salvoLeft == 0 && mech.rocketCool == 0
                  && mech.dashes == Mech.dashCharges && mech.swingT == 0 && !game.projectiles.contains { $0.mech == mech.id })
            step(0.3)
        }
        // Each feature, bought for it at the station it stands over, from the cockpit.
        me.money = 20000
        let offered = game.royaleShop(for: me).filter { $0.item.mechFeature != nil }
        let featureRows = offered.filter { $0.item.mechFeature.map { !mech.features.contains($0) } == true }
        check("the station sells its pilot each feature it hasn't got, armor first, and its cannon's next mark",
              featureRows.map(\.item) == [.mechArmor, .mechRockets, .mechBoost, .mechSword] && offered.filter { $0.item == .mechCannon }.map(\.name) == ["MECH CANNON MK II"]
              && featureRows.first?.price == 5000, featureRows.map { "\($0.name) $\($0.price)" }.joined(separator: ", "))
        var spent = 0
        for row in featureRows where game.buy(row.code, for: me) { spent += row.price }
        check("bought, it has them all, and the other half of its armor is on", mech.features == .all && mech.health == landedHealth + Mech.maxHealth - Mech.baseHealth
              && me.money == 20000 - spent && spent == 12500,
              "$\(spent), health \(Int(mech.health))")
        // The marks after it (`MechMarks.swift`): two more of each, each dearer and each doing more; then no more.
        do {
            let before = (gun: mech.power(.cannon), salvo: mech.salvoSize, dashes: mech.dashCharges, reach: mech.bladeReach, top: mech.maxHealth)
            var prices: [Mech.Features: [Int]] = [:], dearer = true
            for mark in 2...3 {
                let rows = game.royaleShop(for: me).filter { $0.item.mechFeature != nil }
                check("all five can go to \(Mech.markNames[mark])", rows.count == 5 && rows.allSatisfy { $0.name.hasSuffix(" " + Mech.markNames[mark]) },
                      rows.map { "\($0.name) $\($0.price)" }.joined(separator: ", "))
                for row in rows {
                    me.money = row.price
                    let bought = game.buy(row.code, for: me)
                    let f = row.item.mechFeature!
                    if !bought || me.money != 0 || mech.mark(f) != mark || row.price <= (prices[f]?.last ?? 0) { dearer = false }
                    prices[f, default: []].append(row.price)
                }
            }
            check("each at its price, the next dearer", dearer)
            check("at Mk III: half as much armor again, harder hits, four more rockets, two more dashes, a longer blade",
                  mech.maxHealth == before.top * 1.5 && mech.power(.cannon) == 1.65 && mech.salvoSize == before.salvo + 4 && mech.dashCharges == before.dashes + 2
                    && mech.bladeReach == 6 && before.reach == 0 && mech.power(.sword) == 1.65 && mech.heatScale < 1 && mech.rocketLoadTime < Mech.rocketReload,
                  "armor \(Int(mech.maxHealth)), salvo \(mech.salvoSize), dashes \(Int(mech.dashCharges))")
            me.money = 30000
            check("and nothing more to buy for it", !game.royaleShop(for: me).contains { $0.item.mechFeature != nil } && !game.buy(RoyaleShopItem.mechArmor.rawValue, for: me))
            // Mk III armour seals itself, once it has gone unhit a while.
            mech.health = mech.maxHealth * 0.5
            mech.sinceHit = Mech.sealAfter - 0.5
            let hurt = mech.health
            step(0.4)
            let still = mech.health
            step(1.1)
            check("its Mk III armor seals itself, \(Int(Mech.sealAfter)) s after it was last hit", still == hurt && mech.health > hurt + mech.maxHealth * 0.006,
                  "\(Int(hurt)), \(Int(still)), then \(Int(mech.health)) of \(Int(mech.maxHealth))")
            // On the tide, one more.
            mech.tide = true
            check("on the tide, Mk IV", mech.mark(.armor) == 4 && mech.maxHealth == before.top * 1.8 && mech.power(.cannon) == 2 && mech.salvoSize == before.salvo + 6)
            mech.tide = false
            // A rocket from it hits harder, and its mark crosses the network.
            var n = MechNet()
            n.marks = mech.marks.raw
            n.tide = true
            n.dashes = UInt8(clamping: Int(mech.dashCharges * 50))
            var w = ByteWriter(kind: .snapshot)
            n.encode(&w)
            var r = ByteReader(w.data)
            _ = (r.u32(), r.u8(), r.u8())
            let there = MechNet(&r)
            check("the marks and the tide cross the network", there == n && r.ok && Mech.Marks(raw: there.marks).of(.armor) == 3 && there.tide)
            mech.marks = Mech.Marks()
            mech.health = mech.maxHealth
            mech.dashes = mech.dashCharges
        }

        // Its battery: its armour back for as much as it has lost.
        do {
            // (Full first: it may have come down on a car.)
            mech.health = mech.maxHealth
            let full = mech.health
            mech.health = full * 0.5
            let row = game.royaleShop(for: me).first { $0.item == .mechBattery }
            let price = Game.priceForShare(Int(Float(Mech.price) * RoyaleShopItem.mechBatteryShare), of: 0.5)
            me.money = price + 10
            check("a mech's battery is priced by the armor it has lost: half gone, $2,500", price == 2500 && row?.price == price && row?.available == true,
                  "\(row.map { "$\($0.price)" } ?? "none")")
            check("bought, its armor is full again", game.buy(RoyaleShopItem.mechBattery.rawValue, for: me) && mech.health == full && me.money == 10)
            check("full, there is nothing to charge", game.royaleShop(for: me).first { $0.item == .mechBattery }?.available == false)
            mech.health = full - mech.maxHealth * 0.1
            check("a tenth gone costs a tenth as much", game.royaleShop(for: me).first { $0.item == .mechBattery }?.price == 500)
            mech.health = full
        }

        // Another mech while this one stands, bought from its cockpit: it drops in by the station, clear of this one,
        // and this one is still theirs, the one the station's upgrades are for while they pilot it.
        do {
            me.money = Mech.price + 100
            let bought = game.buy(RoyaleShopItem.mech.rawValue, for: me)
            let second = game.mechs.first { $0 !== mech }
            check("a second mech can be bought while the first stands, from its cockpit", bought && game.mechs.count == 2 && second?.owner == me.id && me.money == 100
                  && second.map { length(float2($0.pos.x - mech.pos.x, $0.pos.z - mech.pos.z)) > Mech.radius * 2 } == true, "")
            check("both are theirs: the station upgrades the one they pilot; the last bought is their own mech", mech.owner == me.id
                  && game.upgradeMech(me) === mech && game.ownMech(me) === second, "")
            game.mechs.removeAll { $0 !== mech }
        }
        me.money = 1000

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

        // Stuck (`MechStuck.swift`). Wedged part way into a wall (walked off a ledge beside it, come down out of the air
        // next to it), it slides out by itself, the shortest way.
        do {
            step(1)
            let w = map.world
            let kept = w.solids.count
            let r = mech.spec.radius
            let axes = [float3(1, 0, 0), float3(-1, 0, 0), float3(0, 0, 1), float3(0, 0, -1)]
            let away = axes.first { a in (1...4).allSatisfy { !game.mechBlocked(mech.pos + a * Float($0), mech.spec) } } ?? axes[0]
            let side = float3(abs(away.z), 0, abs(away.x))
            let c = mech.pos - away * (r * 0.5 + 3)
            w.addSolid(AABB(min: c - float3(3, 0, 3) - side * 6 - float3(0, 1, 0), max: c + float3(3, 0, 3) + side * 6 + float3(0, 25, 0)))
            let from = mech.pos
            let wedged = game.mechBlocked(mech.pos, mech.spec)
            step(1, cmd: UserCmd(yaw: mech.yaw, pitch: 0))
            let slid = dot(mech.pos - from, away)
            check("wedged into a wall, a mech slides out of it by itself, the shortest way", wedged && !game.mechBlocked(mech.pos, mech.spec)
                  && slid > r * 0.5 - 0.1 && slid < r * 0.5 + 0.6, String(format: "%.2f m out", slid))
            w.removeSolids(keepingFirst: kept)

            // Penned in (walls all round, too high to step over): pushed and getting nowhere, its pilot is told how to
            // break free, and held, it is lifted out onto the nearest open ground.
            let pen = mech.pos, inner = r + 1.5
            for a in axes {
                let mid = pen + a * (inner + 1)
                let along = float3(abs(a.z), 0, abs(a.x)) * (inner + 2)
                w.addSolid(AABB(min: mid - float3(1, 0, 1) - along - float3(0, 1, 0), max: mid + float3(1, 0, 1) + along + float3(0, 30, 0)))
            }
            var push = UserCmd(yaw: mech.yaw, pitch: 0)
            push.forward = 1
            step(Mech.stuckShow - 0.3, cmd: push)
            let early = mech.stuckT >= Mech.stuckShow
            step(0.6, cmd: push)
            let told = mech.stuckT >= Mech.stuckShow && length(float2(mech.pos.x - pen.x, mech.pos.z - pen.z)) < inner
            let stuckFor = mech.stuckT
            var hold = push
            hold.crouch = true
            step(Mech.freeTime * 0.5, cmd: hold)
            let filling = mech.freeT > 0 && mech.freeT < Mech.freeTime && length(float2(mech.pos.x - pen.x, mech.pos.z - pen.z)) < inner
            step(Mech.freeTime * 0.5 + 0.1, cmd: hold)
            step(1.5)
            let out = length(float2(mech.pos.x - pen.x, mech.pos.z - pen.z))
            check("penned in and pushed, its pilot is told how to break free, not straight away", !early && told, String(format: "stuck for %.1f s", stuckFor))
            check("held, it is lifted out onto the nearest open ground, and stands there", filling && out > inner + 2 + r && out < 30
                  && !game.mechBlocked(mech.pos, mech.spec) && mech.pos.y <= game.mechGround(mech.pos) + 0.05 && me.mechID == mech.id && mech.stuckT < Mech.stuckShow,
                  String(format: "%.1f m from where it was penned", out))
            w.removeSolids(keepingFirst: kept)
        }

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

        // The sword: someone in front, within its reach, is cut down; someone behind it isn't.
        step(1.5)
        // From the end of the list: the checks after this use the first ones.
        let front = fighters.last { $0 !== me && $0.squad != me.squad && $0 !== victim && $0 !== target }!
        let behind = fighters.last { $0 !== me && $0.squad != me.squad && $0 !== victim && $0 !== target && $0 !== front }!
        let ahead = viewForward(yaw: mech.yaw, pitch: 0)
        for v in [front, behind] { v.alive = true; v.health = 100; v.kit = RoyaleKit(); v.kit.plate = 3; v.kit.shield = 75 }
        put(front, mech.pos + ahead * 9)
        put(behind, mech.pos - ahead * 9)
        var cut = UserCmd(yaw: mech.yaw, pitch: 0)
        cut.drop = true
        game.update(dt: dt, playerCmd: cut)
        let swung = mech.swingT > 0
        step(Mech.swingTime, cmd: UserCmd(yaw: mech.yaw, pitch: 0))
        check("the sword swings out and cuts down someone in front, shield and all, and not someone behind", swung && (!front.alive || front.kit.downed)
              && behind.alive && !behind.kit.downed, String(format: "front %.0f, behind %.0f", front.health, behind.health))

        // Walking over someone crushes them.
        let under = behind
        let side = float3(cos(mech.yaw), 0, -sin(mech.yaw))
        put(under, mech.pos + ahead * 8 + side * (Mech.hipHalf + 0.05 * Mech.size))
        under.health = 100
        var stride = UserCmd(yaw: mech.yaw, pitch: 0)
        stride.forward = 1
        step(2.5, cmd: stride)
        check("walking over someone crushes them", !under.alive || under.kit.downed, String(format: "health %.0f", under.health))
        for v in [front, behind] { v.alive = false; v.kit = RoyaleKit() }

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
        check("a rocket launcher goes in a slot of its own, in hand, and the main gun is still carried",
              shooter.slot == 2 && shooter.holding == 5 && shooter.launcher == .rocketLauncher && shooter.primary == .rifle && shooter.weapon.kind == .rocketLauncher,
              "slot \(shooter.slot), main gun \(shooter.primary.map { "\($0)" } ?? "-")")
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
        check("and no harder than half what rockets once did to a mech, in every mode: the launcher's, a mech's, the suit's, the hired guns'",
              hullBeforeRocket - mech.health <= Launchers.rocketVsMech * 1.05 && Launchers.rocketVsMech == 1000 && Mech.rocketVsMech == 450
                && Suit.rocketVsMech == 350 && Game.npcRocketVsMech == 300
                && [Projectile.Kind.rocket, .mechRocket, .suitRocket, .localRocket].map(\.blast.mech) == [1000, 450, 350, 300])
        check("the next rocket goes in from those carried", shooter.reloadT > 0 || shooter.mag[2] == 1)

        // The main gun's key and the launcher's go between them.
        for _ in 0..<Int(3 / dt) {
            var idle = UserCmd(yaw: shooter.yaw, pitch: shooter.pitch)
            game.simulate(shooter, cmd: &idle, dt: dt)
        }
        var toGun = UserCmd(yaw: shooter.yaw, pitch: shooter.pitch)
        toGun.selectSlot = 0
        game.simulate(shooter, cmd: &toGun, dt: dt)
        let gunInHand = shooter.weapon.kind == .rifle && shooter.holding == 0
        var toLauncher = UserCmd(yaw: shooter.yaw, pitch: shooter.pitch)
        toLauncher.selectSlot = 5
        game.simulate(shooter, cmd: &toLauncher, dt: dt)
        check("the main gun's key takes the rifle in hand, and the launcher's the rocket launcher again",
              gunInHand && shooter.weapon.kind == .rocketLauncher && shooter.holding == 5 && shooter.swapTarget(before: 0) == 0)

        // A launcher found on the ground takes the place of the one carried, which goes down with its rocket counted
        // back in with the rest; the rifle is still carried.
        do {
            shooter.pitch = -0.9
            let flat = float3(-sin(shooter.yaw), 0, -cos(shooter.yaw))
            let spot = shooter.pos + flat * 0.9 + float3(0, 0.05, 0)
            _ = spot
            var st = shooter.netState(outfit: "rook")
            var w = ByteWriter(kind: .snapshot)
            st.mag2 = 4
            st.encode(&w, full: false)
            var rd = ByteReader(w.data)
            _ = rd.header()
            let back = SoldierState(&rd, full: false, previous: st)
            let copy = Soldier(id: 250, name: "copy", team: shooter.team, isPlayer: false)
            copy.applyNetState(back, isYou: false, keepWeaponState: false, firstOfRound: false)
            check("the launcher and what it has loaded go to the other players", copy.launcher == .rocketLauncher && copy.mag[2] == 4
                  && copy.primary == .rifle && copy.slot == 2 && w.data.count - 6 == st.encodedSize(full: false), "\(w.data.count)")
        }

        // Over an enemy mech, its armour; over your own squad's, nothing.
        let hud = HUD(game: game)
        check("enemy mechs get an armour bar and your own squad's don't",
              !hud.mechBarSubjects(for: me).contains { $0 === mech } && hud.mechBarSubjects(for: shooter).contains { $0 === mech })

        // An underbarrel launcher fires the frags its carrier has, and they go off where they land.
        let lobber = fighters.first { $0 !== me && $0.squad != me.squad && $0 !== victim && $0 !== target && $0 !== shooter }!
        let mark = fighters.first { $0 !== me && $0.squad != lobber.squad && $0 !== victim && $0 !== target && $0 !== shooter && $0 !== lobber && $0.squad != me.squad }!
        lobber.alive = true
        mark.alive = true
        mark.health = 100
        mark.kit = RoyaleKit()
        // 40 m off the mech, on level ground with nothing between them (the street's kerbs and furniture can be in the way
        // of the lob, wherever the mech has got to by now).
        let across = float3(cos(mech.yaw), 0, -sin(mech.yaw)), along = viewForward(yaw: mech.yaw, pitch: 0)
        for off in [across * 40, -across * 40, along * 40, -along * 40, across * 30, -across * 30] {
            put(lobber, mech.pos + off)
            put(mark, lobber.pos + float3(12, 0, 0))
            let d = mark.chest - lobber.eye
            if abs(mark.pos.y - lobber.pos.y) < 0.3 && map.world.raycast(origin: lobber.eye, dir: normalize(d), maxT: length(d)) == nil { break }
        }
        var underbarrel = GunMods()
        underbarrel.underbarrel = 1
        lobber.equip(.rifle, mag: 30, reserve: 90, mods: underbarrel)
        lobber.grenades = 3
        lobber.drawT = 0
        let at = mark.pos - lobber.eye
        var lob = UserCmd(yaw: atan2(-at.x, -at.z), pitch: asin(at.y / length(at)))
        lob.attachment = true
        game.simulate(lobber, cmd: &lob, dt: dt)
        let fired = game.projectiles.contains { $0.kind == .grenade && $0.shooter == lobber.id }
        for _ in 0..<Int(1.5 / dt) {
            var idle = UserCmd(yaw: lobber.yaw, pitch: lobber.pitch)
            game.simulate(lobber, cmd: &idle, dt: dt)
            game.update(dt: dt, playerCmd: UserCmd(yaw: mech.yaw, pitch: 0))
        }
        check("the AK's underbarrel launcher fires one of the frags carried, and it goes off where it lands", fired && lobber.grenades == 2
              && (mark.health < 100 || !mark.alive || mark.kit.downed), String(format: "%d frags left, mark at %.0f", lobber.grenades, mark.health))

        // At a station.
        let rows = game.royaleShop(for: me).map(\.item)
        check("a station sells a mech, the rocket launcher and rockets, and no grenade launcher",
              [RoyaleShopItem.mech, .rocketLauncher, .rockets].allSatisfy(rows.contains) && !rows.contains(.grenadeLauncher))

        // Locals hate mechs: one in sight, they put their guns away for rocket launchers and fire at it.
        do {
            let hull = mech.health
            let locals = npcs.prefix(4)
            var placed = 0
            for (k, n) in locals.enumerated() {
                for t in 0..<24 {
                    let a = Float(t) / 24 * 2 * .pi + Float(k)
                    let q = mech.pos + float3(cos(a), 0, sin(a)) * 60
                    let g = map.world.groundHeight(at: q + float3(0, 3, 0), radius: 0.3)
                    let eye = float3(q.x, g + Body.standEye, q.z)
                    if abs(g - mech.pos.y) < 3 && map.world.lineOfSight(eye, mech.pos + float3(0, Mech.hipHeight + Mech.waist, 0)) {
                        put(n, float3(q.x, g, q.z))
                        n.alive = true
                        n.health = Game.npcHealth
                        n.npcMind.home = n.pos
                        n.npcMind.target = -1
                        placed += 1
                        break
                    }
                }
            }
            var rocketsSeen = 0
            for _ in 0..<Int(12 / dt) {
                game.update(dt: dt, playerCmd: UserCmd(yaw: mech.yaw, pitch: 0))
                rocketsSeen = Swift.max(rocketsSeen, game.projectiles.filter { $0.kind == .localRocket }.count)
            }
            check("locals in sight of a mech whip out rocket launchers and fire at it", placed >= 2 && locals.contains { $0.launcher == .rocketLauncher }
                  && rocketsSeen > 0 && mech.health < hull, "\(placed) placed, hull \(Int(hull)) to \(Int(mech.health))")
            let money = me.money
            if let n = locals.first(where: { $0.alive && $0.launcher == .rocketLauncher }) {
                game.kill(n, by: me, weapon: "test", headshot: false)
                check("bringing a local down pays, and they drop the rocket launcher", me.money == money + Game.npcPay
                      && r.loot.suffix(6).contains { $0.type == .gun && $0.gun == .rocketLauncher })
            } else {
                check("bringing a local down pays, and they drop the rocket launcher", false,
                      "no local left standing with one: \(locals.map { "\($0.alive ? "up" : "down") \($0.launcher.map { "\($0)" } ?? "-")" })")
            }
            check("locals are easier to kill than anyone playing", Game.npcHealth < 100 && npcs.dropFirst(4).allSatisfy { !$0.alive || $0.health <= Game.npcHealth })
        }

        // Wrecked: the pilot is thrown clear, it collapses where it stands, and a moment later it goes up. On open ground,
        // with room for its hull to come down whichever way it goes: the fighting round it may have left a heap by it
        // (cover broken, then the building behind it hit).
        do {
            let here = mech.pos
            func level(_ q: float3) -> Bool {
                let land = map.world.terrain?.height(q.x, q.z) ?? q.y
                for k in 0..<12 {
                    for d in [Float(0), 6, 12] {
                        let a = Float(k) * .pi / 6
                        let p = q + float3(cos(a), 0, sin(a)) * d
                        let g = map.world.terrain?.height(p.x, p.z) ?? land
                        if abs(g - land) > 0.8 || abs(game.mechGround(float3(p.x, land + 0.5, p.z)) - g) > 0.05 || game.mechBlocked(float3(p.x, g, p.z), mech.spec) { return false }
                    }
                }
                return true
            }
            if !level(here), let open = Swift.stride(from: Float(10), through: 150, by: 10).lazy.flatMap({ d in
                (0..<16).lazy.map { k -> float3 in
                    let a = Float(k) * .pi / 8
                    var q = here + float3(cos(a), 0, sin(a)) * d
                    q.y = map.world.terrain?.height(q.x, q.z) ?? here.y
                    return q
                }
            }).first(where: level) {
                mech.pos = open
                mech.vel = .zero
                step(1)
            }
        }
        let standingHips = game.pose(of: mech).pelvis.translation.y - mech.pos.y
        game.damageMech(mech, mech.health + 1, by: shooter, at: mech.pos + float3(0, 3, 0))
        let left = mech.health
        game.damageMech(mech, 500, by: shooter, at: mech.pos + float3(0, 3, 0))
        check("wrecked, it throws its pilot clear, alive, and stays where it stood, past hurting, nobody's to climb into",
              game.mechs.contains { $0 === mech } && mech.wrecked && mech.health == left && me.mechID == nil && me.alive && me.vel.y > 10
                && game.ownMech(me) == nil)
        step(1)
        let downHips = game.pose(of: mech).pelvis.translation.y - mech.pos.y
        check("its knees give and its hull comes down", game.mechs.contains { $0 === mech } && downHips < standingHips * 0.75,
              String(format: "hips %.1f m up standing, %.1f m a second after the blow", standingHips, downHips))
        step(Mech.wreckTime - 1 + 0.1)
        check("and it goes up", game.mechs.isEmpty)
        step(4)
        check("the pilot comes down again", me.alive && me.onGround, String(format: "at %.1f m", me.pos.y - map.world.groundHeight(at: me.pos + float3(0, 1, 0))))
        check("and may buy another", game.canBuyMech(me))
        check("a mech's features, sword stroke and states cross the network", {
            var n = MechNet()
            n.features = Mech.Features.all.rawValue
            n.swing = 128
            n.states = 0xA5
            var w = ByteWriter(kind: .snapshot)
            n.encode(&w)
            var rd = ByteReader(w.data)
            _ = (rd.u32(), rd.u8(), rd.u8())
            return MechNet(&rd) == n && rd.ok
        }())

        // The second kind, the ANVIL (`MechTestAnvil.swift`).
        anvilChecks(game: game, map: map, me: me, fighters: fighters, station: station, check: check)
        // The third, SYLVARA (`MechTestSylvara.swift`).
        sylvaraChecks(game: game, map: map, me: me, fighters: fighters, station: station, check: check)
        // The fourth, GABRIEL, the cleric (`MechTestCleric.swift`).
        clericChecks(game: game, map: map, me: me, fighters: fighters, station: station, check: check)
        // The fifth, THE SEEKER (`MechTestSeeker.swift`).
        seekerChecks(game: game, map: map, me: me, fighters: fighters, station: station, check: check)
        // The sixth, RAIJIN (`MechTestRaijin.swift`).
        raijinChecks(game: game, map: map, me: me, fighters: fighters, station: station, check: check)

        // Game Master goes from a Mech Royale straight to a Territory on the same game: nothing of the royale's mechs
        // comes along, not even one still falling in (it hung in the sky, drawn, where the royale had it).
        do {
            let falling = Mech(id: 90, owner: me.id, squad: me.squad, at: me.pos + float3(0, 40, 0), yaw: 0, kind: .cleric)
            falling.dropT = Mech.dropTime
            game.mechs.append(falling)
            me.mechID = falling.id
            game.emptySuits.removeAll()
            game.load(map: GameMap(id: .timberfall))
            check("a new map brings none of the last match's mechs", game.mechs.isEmpty && me.mechID == nil, "\(game.mechs.count) left")
            let late = Mech(id: 91, owner: me.id, squad: me.squad, at: me.pos + float3(0, 40, 0), yaw: 0, kind: .cleric)
            game.mechs.append(late)
            game.royale = nil
            game.setupTeams(player: CharacterRoster.fallback, name: "Tester")
            game.startMatch()
            for _ in 0..<120 { game.update(dt: dt, playerCmd: nil) }
            check("a Territory after a Mech Royale has no mech in it, falling or standing", game.mechs.isEmpty && game.soldiers.allSatisfy { $0.mechID == nil },
                  "\(game.mechs.count) mechs")
        }

        print(failures == 0 ? "ALL MECH CHECKS PASSED" : "\(failures) FAILED")
        return failures == 0
    }
}
