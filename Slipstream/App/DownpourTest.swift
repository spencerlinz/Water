import Foundation
import simd

/// `--downpour-test`: Downpour without a window, on downtown Austin (`Downpour.swift`, `DownpourShop.swift`). The map and
/// the mode; three stations a side; the player held out at the start till they pick a station of their side's (not
/// the other side's) and in at once there, the bots on foot at their own ends with a sidearm (the P9 or the HOWDAH,
/// never the Deagle); a dozen hired guns a side waiting off the map till stations are paid to send them out (three a
/// side at most); who is an enemy of whom; the quick legs; kills paying and lives lost; the other side's stations
/// refused; a gun, its gunsmith's work, a plate and grenades bought and kept through a death; coming back in, left to
/// the host, at the side's station nearest the fight but clear of it, and at the one picked when one is, through two deaths; mobile stations at twice the last one's price, planted as the
/// side's; a station's shield (no harm across it either way, enemies kept out, always clear to come back in at); the garage: a kind picked, upgraded while it stands nowhere, and called down for its price, out of the sky:
/// held over the skyline in a hidden bubble of 100,000 that a shot shows and enough breaks, then falling at 200 mph,
/// crushing the other side's under it and sparing its own, and called out; the time up, the river, someone making it and
/// someone caught; the snapshot's part there and back; and bots left to it, buying, calling their mechs down and climbing
/// in, through to the end. Saves nothing.
enum DownpourTest {
    static func run() -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { failures += 1 }
        }

        // The map and the mode.
        check("Downpour is downtown Austin's own entry, last on the wire, the maps before it where they were",
              MapID.austinDownpour.kind == .downpour && MapID.allCases.last == .austinDownpour
                && MapID.allCases.firstIndex(of: .austinKillstreak) == 9 && MapID.allCases.firstIndex(of: .austin) == 5)
        check("it is built on the royale, with mechs, its own stations and none of the map's own people",
              GameKind.downpour.isRoyale && RoyaleRules.of(.austinDownpour).mechs && RoyaleRules.of(.austinDownpour).npcGroups == 0
                && RoyaleRules.of(.austinDownpour).stationSpacing == 0)
        check("its name and pitch say nothing of any other game", GameKind.downpour.title == "DOWNPOUR" && !GameKind.downpour.pitch.lowercased().contains("titan"))
        var master = GameMaster()
        var picked = Set<GameKind>()
        for _ in 0..<300 {
            let plan = master.next(playerTeam: .attackers)
            master.begin(plan)
            picked.insert(plan.kind)
        }
        check("the game master never picks it: it is chosen from the menu", !picked.contains(.downpour))
        var asked = MatchSettings()
        asked.downpourSide = 99
        if let data = try? JSONEncoder().encode(asked), let back = try? JSONDecoder().decode(MatchSettings.self, from: data) {
            check("settings keep the side's size in range", back.downpourSide == Downpour.sideRange.upperBound, "\(back.downpourSide)")
        } else {
            check("settings with Downpour's decode", false)
        }

        // Four a side, the player on MIDLAND.
        let map = GameMap(id: .austinDownpour)
        let game = Game(map: map)
        let t0 = Date()
        game.setupRoyale(player: CharacterRoster.fallback, size: 4, players: 8, seed: 41, skill: 0.7)
        guard let r = game.royale, let d = r.downpour, let me = game.player else {
            check("a Downpour match is set up", false)
            return false
        }
        print(String(format: "set up in %.1f s", Date().timeIntervalSince(t0)))
        let people = game.soldiers.filter { !$0.npc }
        let grunts = game.soldiers.filter(\.npc)
        check("it is on at once, no loot, the storm's ground as the ring",
              game.downpourMode && r.phase == .live && r.loot.isEmpty && r.killstreak == nil && r.hexes == nil
                && r.radius == Downpour.radius && r.center == Downpour.center && r.damage > 0 && d.phase == .fight)
        check("three stations a side to start, each in its own half", r.stations.count == 6 && game.sideStations(0).count == 3 && game.sideStations(1).count == 3
              && game.sideStations(0).allSatisfy { $0.pos.x < -40 } && game.sideStations(1).allSatisfy { $0.pos.x > 40 },
              "\(r.stations.count): \(r.stations.map { String(format: "%.0f", $0.pos.x) }.joined(separator: " "))")
        check("eight pilots in two sides of four", people.count == 8 && r.squadCount == 2 && (0..<2).allSatisfy { sq in people.filter { $0.squad == sq }.count == 4 })
        check("each side has \(Downpour.livesPerPlayer) lives a pilot, at least \(Downpour.minLives)",
              d.lives == [80, 80] && d.livesStart == d.lives && Downpour.timeLimit == 15 * 60, "\(d.lives)")
        check("a dozen hired guns a side, after the pilots, all waiting off the map: none till a station pays them",
              grunts.count == 2 * Downpour.gruntsPerSide
              && (0..<2).allSatisfy { sq in grunts.filter { $0.squad == sq }.count == Downpour.gruntsPerSide }
              && game.soldiers.firstIndex { $0.npc } == people.count && grunts.allSatisfy { !$0.alive && game.gruntBenched($0) })
        // The player picks where they come in; the bots are in already.
        check("the player waits at the start to pick where they come in, for \(Int(Downpour.startWait)) s at most", !me.alive && d.starting == [me.id]
              && d.back[me.id] == Downpour.startWait && game.downpourWaiting(me) && game.downpourPerson(me) && game.downpourPicked(me) == -1)
        let mineAtStart = game.downpourPickable(side: 0), theirsAtStart = game.downpourPickable(side: 1)
        check("the picker's stations are their own side's three", mineAtStart.count == 3 && mineAtStart.allSatisfy { r.stations[$0].pos.x < 0 } && theirsAtStart.count == 3)
        check("one of the other side's can't be picked", !game.buy(Game.downpourPickCode(theirsAtStart[0])) && d.spawnAt[me.id] == nil && !me.alive)
        let forwardPick = mineAtStart.max { r.stations[$0].pos.x < r.stations[$1].pos.x }!
        check("a station picked", game.buy(Game.downpourPickCode(forwardPick)) && d.spawnAt[me.id] == forwardPick && game.downpourPicked(me) == forwardPick)
        game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: me.yaw, pitch: 0))
        let atPick = length(float2(me.pos.x - r.stations[forwardPick].pos.x, me.pos.z - r.stations[forwardPick].pos.z))
        check("and at the start that brings them in at once, there", me.alive && atPick < 14 && d.starting.isEmpty && d.back[me.id] == nil && !game.downpourWaiting(me),
              String(format: "%.1f m from it", atPick))
        check("the bots on foot at their own end, MIDLAND west, BRAZOS east",
              people.allSatisfy { $0 === me || ($0.alive && $0.mechID == nil && !$0.kit.aboard && ($0.squad == 0 ? $0.pos.x < -150 : $0.pos.x > 150)) },
              people.map { String(format: "%.0f", $0.pos.x) }.joined(separator: " "))
        check("standing on the ground, not in a wall or the air", people.allSatisfy { abs($0.pos.y - game.world.groundHeight(at: $0.pos + float3(0, 1, 0), radius: 0.2)) < 0.6 })
        check("a sidearm and nothing else: the P9 or the HOWDAH, never the Deagle, and its rounds",
              people.allSatisfy { $0.primary == nil && $0.launcher == nil && $0.hasSidearm && Downpour.sidearms.contains($0.sidearm) }
                && people.contains { $0.sidearm == .pistol } && people.contains { $0.sidearm == .pistolShotgun } && me.kit.bag.count(.lightAmmo) > 0)
        check("and their money", people.allSatisfy { $0.money == Downpour.startMoney })
        check("the lobby's HOWDAH: swapped in at once", game.buy(Downpour.sidearmCode + 1) && me.sidearm == .pistolShotgun && me.hasSidearm)
        let gruntA = grunts.first { $0.squad == 0 }!, gruntB = grunts.first { $0.squad == 1 }!
        let foe = people.first { $0.squad == 1 }!, mate = people.first { $0.squad == 0 && $0 !== me }!
        check("the sides' hired guns are each other's enemies, and their own side's friends",
              game.isEnemy(gruntA, gruntB) && !game.isEnemy(gruntA, me) && game.isEnemy(gruntB, me) && game.isEnemy(foe, me) && !game.isEnemy(mate, me))

        // The legs: a sprint on the flat, a jump, and one more in the air. On a quiet spot of their own end.
        let dt: Float = 1 / 60
        let others = game.soldiers.filter { $0 !== me }
        let parked: [(Soldier, float3)] = others.map { ($0, $0.pos) }
        game.directedCommand = { s in s === me ? nil : UserCmd(yaw: s.yaw, pitch: s.pitch) }
        func runSprint() -> Float {
            var run = UserCmd(yaw: me.yaw, pitch: 0)
            run.forward = 1
            run.sprint = true
            var best: Float = 0
            for _ in 0..<90 {
                game.update(dt: dt, playerCmd: run)
                best = Swift.max(best, length(float2(me.vel.x, me.vel.z)))
            }
            return best
        }
        // Along a street: the way with the most room ahead.
        let ways = (0..<16).map { Float($0) * .pi / 8 }
        me.yaw = ways.max { a, b in
            let fa = float3(-sin(a), 0, -cos(a)), fb = float3(-sin(b), 0, -cos(b))
            return (game.world.raycast(origin: me.eye, dir: fa, maxT: 60)?.t ?? 60) < (game.world.raycast(origin: me.eye, dir: fb, maxT: 60)?.t ?? 60)
        } ?? 0
        let top = runSprint()
        check("a sprint a quarter faster than anyone's elsewhere", top > Move.sprintSpeed * 1.15, String(format: "%.1f m/s (%.1f elsewhere)", top, Move.sprintSpeed))
        let still = UserCmd(yaw: me.yaw, pitch: 0)
        for _ in 0..<40 { game.update(dt: dt, playerCmd: still) }
        let floor = me.pos.y
        var hop = UserCmd(yaw: me.yaw, pitch: 0)
        hop.jump = true
        game.update(dt: dt, playerCmd: hop)
        var apex: Float = 0
        for _ in 0..<50 {
            game.update(dt: dt, playerCmd: still)
            apex = Swift.max(apex, me.pos.y - floor)
        }
        check("a jump higher than anyone's elsewhere", apex > Body.jumpHeight * 1.35, String(format: "%.2f m", apex))
        for _ in 0..<40 { game.update(dt: dt, playerCmd: still) }
        game.update(dt: dt, playerCmd: hop)
        for _ in 0..<18 { game.update(dt: dt, playerCmd: still) }
        let atSecond = me.pos.y - floor
        game.update(dt: dt, playerCmd: hop)
        var apex2: Float = 0
        for _ in 0..<60 {
            game.update(dt: dt, playerCmd: still)
            apex2 = Swift.max(apex2, me.pos.y - floor)
        }
        check("and one more off nothing in the air", apex2 > apex + 0.6, String(format: "%.2f m (second jump from %.2f m)", apex2, atSecond))
        for _ in 0..<60 { game.update(dt: dt, playerCmd: still) }
        for (s, p) in parked where s.alive { s.pos = p; s.vel = .zero }

        // Hired guns: paid for at a station, which sends out four, one at a time, to walk the street at the enemy.
        let endA = game.sideStations(0).min { $0.pos.x < $1.pos.x }!, endB = game.sideStations(1).max { $0.pos.x < $1.pos.x }!
        func standHere(_ s: Soldier, _ st: BuyStation) {
            let front = float2(sin(st.yaw), cos(st.yaw))
            let q = float2(st.pos.x, st.pos.z) + front * 1.9
            s.pos = float3(q.x, game.world.groundHeight(at: float3(q.x, st.pos.y + 2, q.y), radius: 0.2), q.y)
            s.vel = .zero
            s.onGround = true
        }
        let myPlace = me.pos, foePlace = foe.pos
        standHere(me, endA)
        standHere(foe, endB)
        me.money += Downpour.spawnerPrice
        foe.money += Downpour.spawnerPrice
        var wallet = me.money
        let hireRow = game.royaleShop(for: me).first { $0.item == .gruntSpawner }
        check("HIRED GUNS at their station, $\(Downpour.spawnerPrice)", hireRow?.available == true && hireRow?.price == Downpour.spawnerPrice
              && game.royaleBuy(RoyaleShopItem.gruntSpawner.rawValue, me) && me.money == wallet - Downpour.spawnerPrice && d.spawners.count == 1)
        check("not twice at one station", game.royaleShop(for: me).first { $0.item == .gruntSpawner }?.available == false)
        check("and BRAZOS's at theirs", game.royaleBuy(RoyaleShopItem.gruntSpawner.rawValue, foe) && d.spawners.count == 2)
        me.pos = myPlace
        foe.pos = foePlace
        game.update(dt: dt, playerCmd: still)
        check("one out of each at once", (0..<2).allSatisfy { sq in grunts.filter { $0.alive && $0.squad == sq }.count == 1 })
        for _ in 0..<Int((Float(Downpour.gruntsPerSpawner) * Downpour.spawnerEvery + 0.5) / dt) { game.update(dt: dt, playerCmd: still) }
        let sentFrom = grunts.filter(\.alive).map { g in length(float2(g.pos.x, g.pos.z) - float2((g.squad == 0 ? endA : endB).pos.x, (g.squad == 0 ? endA : endB).pos.z)) }
        check("then \(Downpour.gruntsPerSpawner) of each, one every \(Downpour.spawnerEvery) s, on the street from the station that sent them",
              (0..<2).allSatisfy { sq in grunts.filter { $0.alive && $0.squad == sq }.count == Downpour.gruntsPerSpawner } && sentFrom.allSatisfy { $0 < 32 },
              sentFrom.map { String(format: "%.0f", $0) }.joined(separator: " ") + " m from it")
        let others2 = game.sideStations(0).filter { $0.pos != endA.pos }
        me.money += 3 * Downpour.spawnerPrice
        var hired = 0
        for st in others2 {
            standHere(me, st)
            if game.royaleBuy(RoyaleShopItem.gruntSpawner.rawValue, me) { hired += 1 }
        }
        check("the side's other two hire too", hired == 2 && game.spawnerCount(d, side: 0) == 3)
        me.pos = myPlace
        me.vel = .zero

        // Kills pay; a pilot down costs their side a life.
        wallet = me.money
        game.kill(gruntB, by: me, weapon: "Rifle", headshot: false)
        check("a hired gun of theirs down: $\(Downpour.gruntPay), no life", me.money == wallet + Downpour.gruntPay && d.lives == [80, 80], "$\(me.money - wallet)")
        let mateGrunt = grunts.first { $0.squad == 0 && $0.alive }!
        wallet = me.money
        game.kill(mateGrunt, by: me, weapon: "Rifle", headshot: false)
        check("one of our own: nothing", me.money == wallet)
        check("the hired guns down wait to come back", d.gruntBack[gruntB.id] != nil && d.gruntBack[mateGrunt.id] != nil)
        wallet = me.money
        let foeWallet = foe.money
        game.kill(foe, by: me, weapon: "Rifle", headshot: false)
        check("and theirs for going down: $\(Downpour.deathPay), toward what got them", foe.money == foeWallet + Downpour.deathPay, "$\(foe.money - foeWallet)")
        check("a pilot of theirs: $\(Downpour.pilotPay), and a life off BRAZOS", me.money == wallet + Downpour.pilotPay && d.lives == [80, 79] && d.lostAt[1] == d.clock)
        check("they're out, back in \(Int(Downpour.respawnTime)) s", !foe.alive && abs((d.back[foe.id] ?? 0) - Downpour.respawnTime) < 0.01)
        let wait5 = Int((Downpour.respawnTime + 0.5) / dt)
        for _ in 0..<wait5 { game.update(dt: dt, playerCmd: still) }
        let gruntWait = Int((Downpour.gruntRespawn - Downpour.respawnTime) / dt) + 30
        check("back in at one of their own stations, with their sidearm", foe.alive && game.sideStations(1).contains { length($0.pos - foe.pos) < 14 } && foe.hasSidearm,
              String(format: "x %.0f", foe.pos.x))
        for _ in 0..<gruntWait { game.update(dt: dt, playerCmd: still) }
        check("and the hired guns down are back too, at the station that sent them, \(Int(Downpour.gruntRespawn)) s on", gruntB.alive
              && length(float2(gruntB.pos.x - endB.pos.x, gruntB.pos.z - endB.pos.z)) < 12 && d.gruntBack[gruntB.id] == nil)

        // The stations: their own side's only.
        func standAt(_ st: BuyStation) {
            let front = float2(sin(st.yaw), cos(st.yaw))
            let q = float2(st.pos.x, st.pos.z) + front * 1.9
            me.pos = float3(q.x, game.world.groundHeight(at: float3(q.x, st.pos.y + 2, q.y), radius: 0.2), q.y)
            me.vel = .zero
            me.onGround = true
            me.yaw = atan2(front.x, front.y)
        }
        let home = game.sideStations(0).min { length(float2($0.pos.x, $0.pos.z) - Downpour.center) < length(float2($1.pos.x, $1.pos.z) - Downpour.center) }!
        let theirStation = game.sideStations(1)[0]
        me.money = 60_000
        standAt(theirStation)
        check("at the other side's station: nothing to buy", game.buyStation(near: me) == nil && !game.canBuy(me)
              && !game.buy(Downpour.gunCode + WeaponKind.smg.rawValue) && me.primary == nil)
        standAt(home)
        check("at their own: the shop", game.buyStation(near: me) != nil && game.canBuy(me))
        let rows = game.royaleShop(for: me)
        check("it sells every gun but the HOWDAH in hand, the gear, the suit, buy stations and the garage",
              Downpour.guns.allSatisfy { g in rows.contains { $0.code == Downpour.gunCode + g.rawValue && $0.available == (g != .pistolShotgun) } }
                && [RoyaleShopItem.betterPlate, .frag, .flash, .smoke, .antiMechSuit, .mobileStation, .rocketLauncher, .callMech].allSatisfy { i in rows.contains { $0.item == i } }
                && Killstreak.kinds.indices.allSatisfy { i in rows.contains { $0.code == Killstreak.pickCode + i } })

        // Bought: a carbine and work on it, two plates, two frags.
        wallet = me.money
        check("a carbine, whole, with its rounds", game.buy(Downpour.gunCode + WeaponKind.carbine.rawValue) && me.primary == .carbine
              && me.money == wallet - WeaponDef.def(.carbine).price && me.kit.bag.count(AmmoType.of(.carbine).item) > 0)
        check("the gunsmith's bigger magazine on it", game.buy(Game.modCode(slot: 0, part: .magazine, value: 1)) && me.mods[0].magazine == 1)
        check("two plates and two frags", game.buy(RoyaleShopItem.betterPlate.rawValue) && game.buy(RoyaleShopItem.betterPlate.rawValue)
              && game.buy(RoyaleShopItem.frag.rawValue) && game.buy(RoyaleShopItem.frag.rawValue) && me.kit.plate == 2 && me.kit.bag.count(.frag) == 2)
        // Kills hand out rounds: a box for each gun, up to six; the .50, which comes with its twelve, two of its own.
        let main = AmmoType.of(.carbine)
        func mainRounds() -> Int { me.kit.bag.count(main.item) }
        me.kit.bag.remove(main.item, mainRounds())
        let gruntToShoot = grunts.first { $0.squad == 1 && $0.alive }!
        game.kill(gruntToShoot, by: me, weapon: "Rifle", headshot: false)
        check("a hired gun down hands over a box of rounds", mainRounds() == main.perBox, "\(mainRounds())")
        let theirPilot = people.first { $0.squad == 1 && $0 !== foe && $0.alive }!
        game.kill(theirPilot, by: me, weapon: "Rifle", headshot: false)
        check("a pilot down, another", mainRounds() == 2 * main.perBox, "\(mainRounds())")
        let ownGrunt = grunts.first { $0.squad == 0 && $0.alive }!
        game.kill(ownGrunt, by: me, weapon: "Rifle", headshot: false)
        check("one of their own, none", mainRounds() == 2 * main.perBox, "\(mainRounds())")
        for _ in 0..<10 { game.downpourResupply(me) }
        check("and \(Downpour.killBoxesMost) boxes at most", mainRounds() == Downpour.killBoxesMost * main.perBox, "\(mainRounds())")
        // (By hand, on someone else, so the player's carbine is still theirs.)
        let gunner = mate
        let gunnerAt = gunner.pos, gunnerPrimary = gunner.primary
        standHere(gunner, home)
        gunner.money = 60_000
        check("the .50 bought here has its twelve: five in it, seven to load", game.royaleBuy(Downpour.gunCode + WeaponKind.fifty.rawValue, gunner)
              && gunner.primary == .fifty && gunner.mag[0] == 5 && gunner.reserve[0] == 7, "\(gunner.mag[0])/\(gunner.reserve[0])")
        gunner.reserve[0] = 0
        game.downpourResupply(gunner)
        check("a kill with it: two to load", gunner.reserve[0] == FiftyCal.perKill, "\(gunner.reserve[0])")
        for _ in 0..<6 { game.downpourResupply(gunner) }
        check("and seven at most", gunner.reserve[0] == 7, "\(gunner.reserve[0])")
        gunner.reserve[0] = 1
        game.downpourSpawn(gunner, d)
        check("come back with, it has its twelve again", gunner.primary == .fifty && gunner.mag[0] == 5 && gunner.reserve[0] == 7, "\(gunner.mag[0])/\(gunner.reserve[0])")
        d.kits[gunner.id]?.primary = gunnerPrimary
        gunner.pos = gunnerAt
        d.lives = [80, 79]

        // A buy station: then another at twice the price, once the first is planted.
        wallet = me.money
        check("a buy station for $\(Downpour.stationPrice)", game.buy(RoyaleShopItem.mobileStation.rawValue) && me.kit.mobileStation && me.money == wallet - Downpour.stationPrice)
        let before = r.stations.count
        let out = float2(sin(home.yaw), cos(home.yaw))
        var planted = false
        for k in 0..<40 where !planted {
            let a = Float(k) * 2.39996, q = float2(home.pos.x, home.pos.z) + out * 14 + float2(cos(a), sin(a)) * Float(k) * 0.8
            me.pos = float3(q.x, game.world.groundHeight(at: float3(q.x, home.pos.y + 3, q.y), radius: 0.2), q.y)
            me.yaw = Float(k)
            me.onGround = true
            planted = game.plantSpot(for: me) != nil && game.buy(RoyaleShopItem.plantStation.rawValue)
        }
        check("planted, it is MIDLAND's: a station and a place to come back in", planted && r.stations.count == before + 1
              && game.stationSide(r.stations.last!) == 0 && game.sideStations(0).count == 4 && game.downpourPickable(side: 0).contains(r.stations.count - 1))
        standAt(r.stations.last!)
        check("\(Downpour.spawnersPerSide) of a side's stations at most hire: as many as its hired guns go round",
              game.royaleShop(for: me).first { $0.item == .gruntSpawner }?.available == false && !game.royaleBuy(RoyaleShopItem.gruntSpawner.rawValue, me)
                && game.spawnerCount(d, side: 0) == 3)
        standAt(home)
        check("the next costs twice as much", game.royaleShop(for: me).first { $0.item == .mobileStation }?.price == 2 * Downpour.stationPrice)

        // The garage: SYLVARA picked, its rifle's next mark bought while it stands nowhere.
        check("the garage holds the first mech till they pick", game.downpourGarage(me)?.kind == .standard && game.ownMech(me) == nil)
        check("SYLVARA picked", game.buy(Killstreak.pickCode + Killstreak.index(of: .sylvara)) && game.downpourGarage(me)?.kind == .sylvara && game.ownMech(me) == nil)
        wallet = me.money
        check("its rifle's Mk II bought, on the mech in the garage", game.buy(RoyaleShopItem.sylvaraRifle.rawValue) && game.downpourGarage(me)?.mark(.cannon) == 2
              && me.money < wallet && game.mechs.isEmpty)
        check("the store opens on the garage's own upgrades for it", game.shopMech(me)?.kind == .sylvara)

        // Died: everything bought comes back with them, at the station nearest the fight, clear of it.
        let theirPilots = people.filter { $0.squad == 1 }
        func gather(_ spots: [float2]) {
            for (i, s) in theirPilots.enumerated() where s.alive {
                let q = spots[i % spots.count]
                s.pos = float3(q.x, game.world.groundHeight(at: float3(q.x, 40, q.y), radius: 0.2), q.y)
                s.vel = .zero
            }
        }
        game.mechs.removeAll()
        check("nearest the fight picked again: left to the host", game.buy(Game.downpourPickCode(-1)) && d.spawnAt[me.id] == nil && game.downpourPicked(me) == -1)
        let fight = float2(60, -45)
        gather([fight])
        game.kill(me, by: foe, weapon: "Rifle", headshot: false)
        check("down: a life off MIDLAND", d.lives[0] == 79)
        var waited: Float = 0
        while !me.alive && waited < 8 {
            gather([fight])
            game.update(dt: dt, playerCmd: still)
            waited += dt
        }
        check("back in \(Int(Downpour.respawnTime)) s", me.alive && abs(waited - Downpour.respawnTime) < 0.3, String(format: "%.1f s", waited))
        check("with the carbine and its magazine, the HOWDAH, two plates' shield and two frags",
              me.primary == .carbine && me.mods[0].magazine == 1 && me.sidearm == .pistolShotgun && me.kit.plate == 2 && me.kit.shield == me.kit.maxShield
                && me.kit.bag.count(.frag) == 2 && me.kit.bag.count(AmmoType.of(.carbine).item) > 0)
        check("and its garage: SYLVARA, Mk II", game.downpourGarage(me)?.kind == .sylvara && game.downpourGarage(me)?.mark(.cannon) == 2)
        let nearest = theirPilots.filter(\.alive).map { length(float2($0.pos.x, $0.pos.z) - float2(me.pos.x, me.pos.z)) }.min() ?? 0
        check("at their station nearest the fight, up the middle, not at their far end", me.pos.x > -150 && game.sideStations(0).contains { length($0.pos - me.pos) < 14 }
              && nearest >= Downpour.spawnClear - 5, String(format: "x %.0f, %.0f m from the nearest enemy", me.pos.x, nearest))
        // The fight on top of those: the next one back, clear of it.
        let crowded = game.sideStations(0).filter { abs($0.pos.x) < 180 }.map { float2($0.pos.x + 8, $0.pos.z) }
        gather(crowded.isEmpty ? [fight] : crowded)
        game.kill(me, by: foe, weapon: "Rifle", headshot: false)
        waited = 0
        while !me.alive && waited < 8 {
            gather(crowded.isEmpty ? [fight] : crowded)
            game.update(dt: dt, playerCmd: still)
            waited += dt
        }
        let clear = theirPilots.filter(\.alive).map { length(float2($0.pos.x, $0.pos.z) - float2(me.pos.x, me.pos.z)) }.min() ?? 0
        check("with the enemy on the stations up the middle: the next back, clear of them", me.alive && clear >= Downpour.spawnClear - 5 && me.pos.x < -180,
              String(format: "x %.0f, %.0f m from the nearest enemy", me.pos.x, clear))
        // Picked: there, enemy or no, and again after.
        let northPick = game.downpourPickable(side: 0).filter { k in abs(r.stations[k].pos.x) < 180 }.min { r.stations[$0].pos.z < r.stations[$1].pos.z }!
        check("a station picked while standing", game.buy(Game.downpourPickCode(northPick)) && d.spawnAt[me.id] == northPick)
        for death in 0..<2 {
            game.kill(me, by: foe, weapon: "Rifle", headshot: false)
            check(death == 0 ? "down, they're shown it, and the wait" : "down again: still picked", game.downpourWaiting(me) && game.downpourPicked(me) == northPick
                  && abs((d.back[me.id] ?? 0) - Downpour.respawnTime) < 0.01)
            waited = 0
            while !me.alive && waited < 8 {
                gather(crowded.isEmpty ? [fight] : crowded)
                game.update(dt: dt, playerCmd: still)
                waited += dt
            }
            let off = length(float2(me.pos.x - r.stations[northPick].pos.x, me.pos.z - r.stations[northPick].pos.z))
            check(death == 0 ? "back at the one they picked, though the enemy is at it" : "and there again", me.alive && off < 14 && abs(waited - Downpour.respawnTime) < 0.3,
                  String(format: "%.1f m from it, %.1f s", off, waited))
        }
        game.buy(Game.downpourPickCode(-1))

        // A shield over a station: nothing harms across it, no enemy gets in, and it is always clear to come back in at.
        let shielded = game.sideStations(0).min { $0.pos.x < $1.pos.x }!
        standAt(shielded)
        me.money = 20_000
        wallet = me.money
        let shieldRow = game.royaleShop(for: me).first { $0.item == .stationShield }
        check("STATION SHIELD at their station, $\(Downpour.shieldPrice)", shieldRow?.available == true && game.buy(RoyaleShopItem.stationShield.rawValue)
              && me.money == wallet - Downpour.shieldPrice && d.shields.count == 1)
        let si = r.stations.firstIndex { $0.pos == shielded.pos }!
        check("over the station it was bought at, and not again", d.shields.contains(si) && game.stationShield(at: me.chest) == si
              && game.royaleShop(for: me).first { $0.item == .stationShield }?.available == false)
        let outsideAt = float2(shielded.pos.x + Downpour.shieldRadius + 12, shielded.pos.z)
        foe.pos = float3(outsideAt.x, game.world.groundHeight(at: float3(outsideAt.x, shielded.pos.y + 3, outsideAt.y), radius: 0.2), outsideAt.y)
        mate.pos = foe.pos + float3(0, 0, 3)
        check("a shot from outside doesn't reach them in it", game.bubbleTakes(40, squad: me.squad, at: me.chest, from: foe, or: foe.pos) == 0)
        check("nor theirs out of it: it's no place to fight from", game.bubbleTakes(40, squad: foe.squad, at: foe.chest, from: me, or: me.pos) == 0)
        check("it lights where it is struck", d.shieldPings.contains { $0.station == si })
        check("outside it, harm as ever", game.bubbleTakes(40, squad: foe.squad, at: foe.chest, from: mate, or: mate.pos) == 40)
        let inAt = float2(shielded.pos.x + 2, shielded.pos.z + 2)
        foe.pos = float3(inAt.x, game.world.groundHeight(at: float3(inAt.x, shielded.pos.y + 3, inAt.y), radius: 0.2), inAt.y)
        for _ in 0..<5 { game.update(dt: dt, playerCmd: still) }
        let foeOff = length(float2(foe.pos.x - shielded.pos.x, foe.pos.z - shielded.pos.z))
        check("an enemy walked into it is put back out", foeOff >= Downpour.shieldRadius, String(format: "%.1f m from the station", foeOff))
        // The enemy right on it: still where they come back in, nearest the fight.
        let onIt = [float2(shielded.pos.x + Downpour.shieldRadius + 4, shielded.pos.z)]
        gather(onIt)
        game.kill(me, by: foe, weapon: "Rifle", headshot: false)
        waited = 0
        while !me.alive && waited < 8 {
            gather(onIt)
            game.update(dt: dt, playerCmd: still)
            waited += dt
        }
        check("with the enemy at its edge, it is still clear to come back in at", me.alive && length(float2(me.pos.x - shielded.pos.x, me.pos.z - shielded.pos.z)) < 12,
              String(format: "x %.0f z %.0f", me.pos.x, me.pos.z))
        gather([float2(150, -45)])

        // Called down, out of the sky.
        standAt(home)
        me.money = 40_000
        wallet = me.money
        let mechsBefore = game.mechs.count
        check("CALL IT DOWN", game.buy(RoyaleShopItem.callMech.rawValue))
        guard let called = game.ownMech(me) else {
            check("a mech of the player's, called down", false)
            return false
        }
        game.update(dt: dt, playerCmd: still)
        check("their SYLVARA, its Mk II rifle, for its price", game.mechs.count == mechsBefore + 1 && called.kind == .sylvara && called.mark(.cannon) == 2
              && called.owner == me.id && called.pilot == nil && me.money == wallet - Mech.Spec.sylvara.price, "$\(wallet - me.money)")
        let skyline = game.world.tallest()
        check("it hangs over the tallest building in the city, in a bubble of 100,000",
              called.skyH > 0 && called.pos.y + called.skyH >= skyline + Mech.skyClearance - 1 && called.skyShield == Mech.skyShieldHealth && !called.landed,
              String(format: "%.0f m up, the skyline %.0f m", called.pos.y + called.skyH, skyline))
        check("called out, to everyone", game.skyCallouts.contains { $0.mech == called.id && $0.kind == .sylvara && !$0.enemy })
        while called.dropT > called.skyFallTime + 1 { game.update(dt: dt, playerCmd: still) }
        check("held up there, the bubble round it", called.skyHeld && !called.skyFalling && called.dropLift > called.skyH - 5,
              String(format: "%.0f m up", called.dropLift))
        _ = game.strikeSkyBubble(called, 60_000, at: game.skyBubbleCenter(called))
        check("shot: the bubble shows, and holds", called.skyHeld && called.skyShield == 40_000)
        // One of theirs and one of ours where it will land.
        let victim = grunts.first { $0.squad == 1 && $0.alive }!, spared = grunts.first { $0.squad == 0 && $0.alive }!
        let sparedWas = spared.pos
        victim.pos = called.pos + float3(0.5, 0, 0)
        spared.pos = called.pos + float3(-0.5, 0, 0)
        game.directedCommand = { s in s === me ? nil : UserCmd(yaw: s.yaw, pitch: s.pitch) }
        _ = game.strikeSkyBubble(called, 50_000, at: game.skyBubbleCenter(called))
        check("broken: it falls at once", !called.skyHeld && called.skyFalling && called.skyShield == 0)
        var lift = called.dropLift, fastest: Float = 0, fell: Float = 0
        while !called.landed && fell < 10 {
            game.update(dt: dt, playerCmd: still)
            fell += dt
            fastest = Swift.max(fastest, (lift - called.dropLift) / dt)
            lift = called.dropLift
            victim.pos = called.pos + float3(0.5, 0, 0)
            spared.pos = called.pos + float3(-0.5, 0, 0)
        }
        check("at 200 mph as it hits", called.landed && abs(fastest - Mech.skyFallSpeed) < 9, String(format: "%.0f m/s (%.0f mph), %.1f s down", fastest, fastest * 2.237, fell))
        game.update(dt: dt, playerCmd: still)
        check("it lands: theirs under it crushed", !victim.alive)
        check("ours under it spared", spared.alive)
        spared.pos = sparedWas
        // A mech of theirs wrecked pays.
        let theirs = Mech(id: game.freshMechID(), owner: foe.id, squad: foe.squad, at: called.pos + float3(40, 0, 0), yaw: 0, kind: .standard)
        theirs.dropT = 0
        theirs.pos.y = game.mechGround(theirs.pos + float3(0, 5, 0))
        game.mechs.append(theirs)
        wallet = me.money
        game.wreckMech(theirs, by: me)
        check("a mech of theirs wrecked: $\(Downpour.mechPay)", me.money >= wallet + Downpour.mechPay, "$\(me.money - wallet)")

        // A jump at its hull: a fight for it.
        let target = Mech(id: game.freshMechID(), owner: foe.id, squad: foe.squad, at: me.pos + float3(30, 0, 0), yaw: 0, kind: .anvil)
        target.dropT = 0
        target.pos.y = game.mechGround(target.pos + float3(0, 5, 0))
        game.mechs.append(target)
        target.pilot = foe.id
        foe.mechID = target.id
        foe.pos = target.pos
        me.pos = target.pos + float3(target.spec.radius + 1.6, 0, 0)
        me.pos.y = game.world.groundHeight(at: me.pos + float3(0, 2, 0), radius: 0.2) + 1.6
        me.onGround = false
        me.vel = float3(0, 1, 0)
        me.motion.state = .air
        check("a jump at an enemy mech's hull, on foot: there to fight for", game.hatchToFight(me) === target)
        game.leaveMech(foe, target, ejected: false)
        game.mechs.removeAll { $0 === target }
        game.directedCommand = nil

        // The snapshot's part, there and back.
        d.escaped = [foe.id]
        d.starting = [mate.id]
        d.spawnAt[me.id] = forwardPick
        let net = game.downpourNet(d)
        guard let whole = game.royaleNet() else {
            check("the royale's snapshot part", false)
            return false
        }
        var w = ByteWriter(kind: .snapshot)
        whole.encode(&w)
        var rd = ByteReader(w.data)
        _ = rd.u32()
        _ = rd.u8()
        _ = rd.u8()
        let all = RoyaleNet(&rd)
        check("its snapshot part comes back the same, after the rest of the royale's", all.downpour == net && rd.ok && all.killstreak == nil && all.zombies == nil)
        let other = DownpourState()
        game.applyDownpourNet(all.downpour ?? DownpourNet(), other)
        check("and gives a client the same lives, garages, stations bought, shields, hired guns and river", other.lives == d.lives && other.livesStart == d.livesStart && other.tally == d.tally
              && other.escaped == d.escaped && other.picks[me.id] == .sylvara && other.bought[me.id]?[.sylvara] == d.bought[me.id]?[.sylvara]
              && other.stationsBought[me.id] == 1 && other.shields == d.shields && !d.shields.isEmpty && other.spawners == d.spawners && d.spawners.count == 4)
        check("and who is in yet, and each one's station picked", other.starting == [mate.id] && other.spawnAt[me.id] == forwardPick && other.spawnAt[mate.id] == nil)
        d.escaped = []
        d.starting = []
        d.spawnAt[me.id] = nil

        // The time up, MIDLAND ahead: the river for BRAZOS.
        d.lives = [50, 30]
        d.clock = Downpour.timeLimit - 0.01
        game.update(dt: dt, playerCmd: still)
        check("time up: the side with more lives has the storm, and the river begins", d.phase == .river && d.winner == 0 && d.loser == 1 && d.riverLeft > Downpour.escapeTime - 0.5
              && game.royaleNotice?.title == "MIDLAND HAS THE STORM", "\"\(game.royaleNotice?.title ?? "-")\"")
        check("nobody comes back now", d.back.isEmpty && d.gruntBack.isEmpty)
        let runners = people.filter { $0.squad == 1 && $0.alive }
        guard runners.count >= 2 else {
            check("two of BRAZOS standing to run", false, "\(runners.count)")
            return false
        }
        // One into the lake, one shot short of it.
        let swimmer = runners[0], caught = runners[1]
        let lake = Downpour.lakePoint(from: swimmer.pos)
        let level = game.world.waterLevel(lake.x, lake.y)
        check("the lake is where the runners are sent", level != nil, "\(lake)")
        if let level {
            if let m = game.mech(piloting: swimmer) { game.leaveMech(swimmer, m, ejected: false) }
            swimmer.pos = float3(lake.x, level - 1.3, lake.y)
            swimmer.motion.state = .swim
            game.update(dt: dt, playerCmd: still)
            check("in the water: away down the river", d.escaped.contains(swimmer.id) && !swimmer.alive)
        }
        game.kill(caught, by: me, weapon: "Rifle", headshot: false)
        check("shot short of it: caught, and not back", d.caught.contains(caught.id) && d.back[caught.id] == nil)
        let livesFrozen = d.lives
        game.kill(grunts.first { $0.squad == 1 && $0.alive }!, by: me, weapon: "Rifle", headshot: false)
        check("the lives stand once the fight is won", d.lives == livesFrozen)
        // The rest out of time.
        d.riverLeft = 0.01
        game.update(dt: dt, playerCmd: still)
        check("the river over: the match is", d.phase == .over && game.matchOver && r.phase == .ended && r.winnerSquad == 0)
        check("the winners first", people.allSatisfy { $0.kit.placement == ($0.squad == 0 ? 1 : 2) })
        check("the banner says so", game.banner == "MIDLAND HAS THE STORM" && game.bannerSub.contains("made the river"), "\(game.banner): \(game.bannerSub)")
        for line in d.log { print("  \(line)") }

        // Bots left to it: they buy guns, fight up the streets, call their mechs down out of the sky and climb in.
        let botGame = Game(map: map)
        botGame.playerAutopilot = true
        botGame.setupRoyale(player: CharacterRoster.fallback, size: 5, players: 10, seed: 7, skill: 0.7)
        guard let br = botGame.royale, let bd = br.downpour else {
            check("a bots' match is set up", false)
            return false
        }
        let start = Date()
        var simT: Float = 0
        var callers = Set<Int>(), boarded = Set<Int>(), landed = Set<Int>(), respawned = 0, armed = Set<Int>()
        var wasAlive = Dictionary(uniqueKeysWithValues: botGame.soldiers.map { ($0.id, $0.alive) })
        var gruntWalk: Float = 0, gruntWalkers = 0
        while simT < 420 && bd.phase == .fight && Date().timeIntervalSince(start) < 400 {
            botGame.update(dt: dt, playerCmd: nil)
            simT += dt
            for m in botGame.mechs {
                callers.insert(m.owner)
                if m.landed { landed.insert(m.id) }
                if let p = m.pilot { boarded.insert(p) }
            }
            for s in botGame.soldiers where !s.npc {
                if s.alive && wasAlive[s.id] == false { respawned += 1 }
                wasAlive[s.id] = s.alive
                if s.primary != nil { armed.insert(s.id) }
            }
            // How far MIDLAND's hired guns out have got from the stations that sent them, toward BRAZOS.
            if abs(simT - 150) < dt * 0.5 {
                let out = botGame.soldiers.filter { $0.npc && $0.squad == 0 && $0.alive && bd.gruntHome[$0.id] != nil }
                gruntWalkers = out.count
                gruntWalk = out.map { $0.pos.x - br.stations[bd.gruntHome[$0.id]!].pos.x }.reduce(0, +) / Float(Swift.max(out.count, 1))
            }
            if Int(simT * 60) % 1800 == 0 {
                print(String(format: "  %3.0fs: %@ %d - %d %@ lives  (hired guns %d/%d, pilots %d/%d, mechs %d/%d)  %d mechs standing, %d armed", simT, Downpour.side(0), bd.lives[0], bd.lives[1], Downpour.side(1),
                             bd.tally[0][0], bd.tally[1][0], bd.tally[0][1], bd.tally[1][1], bd.tally[0][2], bd.tally[1][2], botGame.mechs.filter { !$0.wrecked }.count, armed.count))
            }
        }
        print(String(format: "bots: %.0f s played in %.0f s, lives %d - %d", simT, Date().timeIntervalSince(start), bd.lives[0], bd.lives[1]))
        check("bots pay stations for hired guns, both sides", (0..<2).allSatisfy { botGame.spawnerCount(bd, side: $0) >= 1 },
              "\(botGame.spawnerCount(bd, side: 0)) and \(botGame.spawnerCount(bd, side: 1)) stations")
        check("the hired guns walk up their streets", gruntWalkers > 0 && gruntWalk > 12, String(format: "MIDLAND's %d out, %.0f m on from their stations at 150 s", gruntWalkers, gruntWalk))
        check("bots buy main guns", armed.count >= 6, "\(armed.count) of 10")
        check("both sides lose lives", bd.lives[0] < bd.livesStart[0] && bd.lives[1] < bd.livesStart[1], "\(bd.lives)")
        check("hired guns and pilots both fall", bd.tally[0][0] + bd.tally[1][0] > 5 && bd.tally[0][1] + bd.tally[1][1] > 2, "\(bd.tally)")
        check("pilots come back in", respawned > 2, "\(respawned)")
        check("bots call their mechs down", callers.count >= 2, "\(callers.count) called")
        check("out of the sky, to land", !landed.isEmpty, "\(landed.count) landed")
        check("and climb into them", !boarded.isEmpty, "\(boarded.count) boarded")
        check("nobody of either side stands outside the storm for long", botGame.soldiers.filter { $0.alive && br.outside($0.pos) }.count <= 2)
        // On to the end: two lives a side, then bots to it.
        bd.lives = [2, 2]
        var endT: Float = 0
        while bd.phase != .over && endT < 240 {
            botGame.update(dt: dt, playerCmd: nil)
            endT += dt
        }
        check("bots play it out: a side out of lives, the river and the end", bd.phase == .over && botGame.matchOver, String(format: "%.0f s more; %d made the river, %d caught", endT, bd.escaped.count, bd.caught.count))
        for line in bd.log { print("  \(line)") }
        print(failures == 0 ? "downpour test: all passed" : "downpour test: \(failures) failed")
        return failures == 0
    }
}
