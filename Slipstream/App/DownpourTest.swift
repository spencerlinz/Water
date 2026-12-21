import Foundation
import simd

/// `--downpour-test`: Downpour without a window, on downtown Austin (`Downpour.swift`). The map and the mode; two sides
/// on foot at their own ends, armed, a dozen hired guns each walking up their streets; who is an enemy of whom; the
/// quick legs; points for a hired gun, a pilot and a mech; the cloudburst filling by itself, with kills and with damage;
/// the mech called down where the player aims, crushing the other side's and sparing its own, boarded with Use, and none
/// called again while it stands; a pick made while out; a jump at an enemy mech's hull to fight for it; a wreck throwing
/// its pilot clear; coming back in; the fight won, the river, someone making it and someone caught; the snapshot's part
/// there and back; and bots left to it, scoring both ways, calling their mechs down and climbing in. Saves nothing.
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
        check("it is built on the royale, with mechs, no stations and none of the map's own people",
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

        // Four a side, the player on MIDLAND, calling GABRIEL.
        let map = GameMap(id: .austinDownpour)
        let game = Game(map: map)
        game.settings.killstreakMech = Killstreak.index(of: .cleric)
        let t0 = Date()
        game.setupRoyale(player: CharacterRoster.fallback, size: 4, players: 8, seed: 41, skill: 0.7)
        guard let r = game.royale, let d = r.downpour, let me = game.player else {
            check("a Downpour match is set up", false)
            return false
        }
        print(String(format: "set up in %.1f s", Date().timeIntervalSince(t0)))
        let people = game.soldiers.filter { !$0.npc }
        let grunts = game.soldiers.filter(\.npc)
        check("it is on at once, no loot, no stations, the storm's ground as the ring",
              game.downpourMode && r.phase == .live && r.loot.isEmpty && r.stations.isEmpty && r.killstreak == nil && r.hexes == nil
                && r.radius == Downpour.radius && r.center == Downpour.center && r.damage > 0 && d.phase == .fight)
        check("eight pilots in two sides of four", people.count == 8 && r.squadCount == 2 && (0..<2).allSatisfy { sq in people.filter { $0.squad == sq }.count == 4 })
        check("a dozen hired guns a side, after the pilots", grunts.count == 2 * Downpour.gruntsPerSide
              && (0..<2).allSatisfy { sq in grunts.filter { $0.squad == sq }.count == Downpour.gruntsPerSide }
              && game.soldiers.firstIndex { $0.npc } == people.count)
        check("everyone on foot at their own end, MIDLAND west, BRAZOS east",
              people.allSatisfy { $0.alive && $0.mechID == nil && !$0.kit.aboard && ($0.squad == 0 ? $0.pos.x < -150 : $0.pos.x > 150) }
                && grunts.allSatisfy { $0.alive && ($0.squad == 0 ? $0.pos.x < -150 : $0.pos.x > 150) },
              people.map { String(format: "%.0f", $0.pos.x) }.joined(separator: " "))
        check("standing on the ground, not in a wall or the air", people.allSatisfy { abs($0.pos.y - game.world.groundHeight(at: $0.pos + float3(0, 1, 0), radius: 0.2)) < 0.6 })
        check("armed: a rifle, a pistol, a rocket launcher with rockets, and rounds",
              people.allSatisfy { $0.primary == .rifle && $0.hasSidearm && $0.launcher == .rocketLauncher && $0.kit.bag.count(.rockets) >= 3 && $0.kit.bag.count(.heavyAmmo) >= 100 })
        check("the player will call down the mech they picked", d.picks[me.id] == .cleric)
        check("the bots in all sorts", Set(people.filter { $0 !== me }.compactMap { d.picks[$0.id] }).count >= 3)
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

        // Points: a hired gun, a pilot, a mech; and the meter with them.
        d.meter[me.id] = 0
        let before = d.score
        game.kill(gruntB, by: me, weapon: "Rifle", headshot: false)
        check("a hired gun of theirs down: 1 to MIDLAND, the meter up", d.score[0] == before[0] + Downpour.gruntPoints && d.score[1] == before[1]
              && abs(d.meter(of: me.id) - Downpour.meterGrunt) < 0.001, "\(d.score), meter \(d.meter(of: me.id))")
        game.kill(gruntA, by: foe, weapon: "Rifle", headshot: false)
        check("one of ours down by them: 1 to BRAZOS", d.score[1] == before[1] + 1)
        let mateGrunt = grunts.first { $0.squad == 0 && $0.alive }!
        game.kill(mateGrunt, by: me, weapon: "Rifle", headshot: false)
        check("one of our own: nothing", d.score[0] == before[0] + 1)
        check("the hired guns down wait to come back", d.gruntBack[gruntB.id] != nil && d.gruntBack[mateGrunt.id] != nil)
        let meterBefore = d.meter(of: me.id)
        game.kill(foe, by: me, weapon: "Rifle", headshot: false)
        check("a pilot of theirs: \(Downpour.pilotPoints), the meter up again", d.score[0] == before[0] + 1 + Downpour.pilotPoints
              && abs(d.meter(of: me.id) - meterBefore - Downpour.meterPilot) < 0.001)
        check("they're out, back in \(Int(Downpour.respawnTime)) s", !foe.alive && abs((d.back[foe.id] ?? 0) - Downpour.respawnTime) < 0.01)

        // The meter by itself.
        d.meter[me.id] = 0
        for _ in 0..<600 { game.update(dt: dt, playerCmd: still) }
        let tenSeconds = d.meter(of: me.id)
        check("the cloudburst fills by itself", abs(tenSeconds - 10 / Downpour.fillSeconds(at: d.clock)) < 0.01,
              String(format: "%.3f in 10 s (%.0f s to fill now)", tenSeconds, Downpour.fillSeconds(at: d.clock)))
        check("faster the longer the match goes", Downpour.fillSeconds(at: Downpour.meterRampTime) < Downpour.fillSeconds(at: 0) * 0.6)
        check("the one who fell is back in, at their own end, armed", foe.alive && foe.pos.x > 150 && foe.primary == .rifle && foe.launcher == .rocketLauncher && d.back[foe.id] == nil,
              String(format: "x %.0f", foe.pos.x))
        check("and the hired guns down are back too, at their end", gruntB.alive && gruntB.pos.x > 150 && d.gruntBack[gruntB.id] == nil)
        check("not full, no mech to call", !game.downpourCanCall(me) && !game.buy(Downpour.callCode))

        // The call: where the player aims, falling, crushing the other side's under it and sparing their own.
        d.meter[me.id] = 1
        check("full: the player can call it down", game.downpourCanCall(me))
        me.pitch = -0.35
        let aimed = game.world.raycast(origin: me.eye, dir: viewForward(yaw: me.yaw, pitch: me.pitch), maxT: Downpour.callRange)?.position
        let mechsBefore = game.mechs.count
        check("the inventory key's call goes", game.buy(Downpour.callCode))
        guard let called = game.ownMech(me) else {
            check("a mech of the player's, called down", false)
            return false
        }
        check("a GABRIEL of the player's, coming down out of the sky", game.mechs.count == mechsBefore + 1 && called.kind == .cleric && called.owner == me.id
              && called.squad == me.squad && called.pilot == nil && !called.landed && called.dropT > 1)
        check("with everything its kind can have, there being nowhere to buy it", Mech.trackFeatures(.cleric).isSubset(of: called.features)
              && called.has(.armor) && called.health == called.maxHealth && called.maxHealth >= called.spec.maxHealth,
              "\(called.features.rawValue)")
        if let aimed {
            check("where they aimed", length(float2(called.pos.x - aimed.x, called.pos.z - aimed.z)) < 30,
                  String(format: "%.0f m from the aim", length(float2(called.pos.x - aimed.x, called.pos.z - aimed.z))))
        }
        check("the meter spent", d.meter(of: me.id) == 0 && !game.downpourCanCall(me))
        // One of theirs and one of ours where it will land.
        let under = called.pos
        let victim = grunts.first { $0.squad == 1 && $0.alive }!, spared = grunts.first { $0.squad == 0 && $0.alive }!
        let (victimWas, sparedWas) = (victim.pos, spared.pos)
        victim.pos = under + float3(0.5, 0, 0)
        spared.pos = under + float3(-0.5, 0, 0)
        let scoreBefore = d.score[0]
        game.directedCommand = { s in s === victim || s === spared ? UserCmd(yaw: s.yaw, pitch: s.pitch) : nil }
        while !called.landed { game.update(dt: dt, playerCmd: still) }
        game.update(dt: dt, playerCmd: still)
        check("it lands: theirs under it crushed, for a point", !victim.alive && d.score[0] >= scoreBefore + 1)
        check("ours under it spared", spared.alive)
        spared.pos = sparedWas
        _ = victimWas
        game.directedCommand = nil
        d.meter[me.id] = 1
        check("while it stands, no other is called, however full", !game.downpourCanCall(me) && game.downpourCall(me) == nil)
        // In with Use, beside it.
        me.pos = called.pos + float3(called.spec.radius + 1.2, 0, 0)
        me.pos.y = game.world.groundHeight(at: me.pos + float3(0, 2, 0), radius: 0.2)
        var use = UserCmd(yaw: me.yaw, pitch: 0)
        use.use = true
        for i in 0..<6 {
            use.use = i % 2 == 0
            game.update(dt: dt, playerCmd: use)
        }
        check("beside it, Use: in", me.mechID == called.id && called.pilot == me.id, game.mechToBoard(me) == nil ? "(none to board)" : "")
        check("in it, no meter fills", { d.meter[me.id] = 0; for _ in 0..<120 { game.update(dt: dt, playerCmd: still) }; return d.meter(of: me.id) == 0 }())

        // Their mech, wrecked by us: 8; ours wrecked by them: the pilot thrown clear, alive.
        let theirs = Mech(id: game.freshMechID(), owner: foe.id, squad: foe.squad, at: called.pos + float3(40, 0, 0), yaw: 0, kind: .standard)
        theirs.dropT = 0
        theirs.pos.y = game.mechGround(theirs.pos + float3(0, 5, 0))
        game.mechs.append(theirs)
        let mechScore = d.score[0]
        game.wreckMech(theirs, by: me)
        check("a mech of theirs wrecked: \(Downpour.mechPoints)", d.score[0] == mechScore + Downpour.mechPoints)
        let theirsScore = d.score[1]
        game.wreckMech(called, by: foe)
        check("ours wrecked: \(Downpour.mechPoints) to them, and the pilot thrown clear, alive", d.score[1] == theirsScore + Downpour.mechPoints && me.alive && me.mechID == nil)
        for _ in 0..<Int(Mech.wreckTime / dt) + 30 { game.update(dt: dt, playerCmd: still) }
        check("then the meter fills again", d.meter(of: me.id) > 0 && !game.downpourHasMech(me))

        // Damage to their mech fills it.
        let target = Mech(id: game.freshMechID(), owner: foe.id, squad: foe.squad, at: me.pos + float3(30, 0, 0), yaw: 0, kind: .anvil)
        target.dropT = 0
        target.pos.y = game.mechGround(target.pos + float3(0, 5, 0))
        game.mechs.append(target)
        d.meter[me.id] = 0
        game.damageMech(target, 2000, by: me, at: target.pos + float3(0, target.spec.hipHeight, 0), field: true)
        check("damage to their mech fills the cloudburst", abs(d.meter(of: me.id) - 2 * Downpour.meterMechDamage) < 0.002, String(format: "%.3f", d.meter(of: me.id)))

        // A jump at its hull: a fight for it.
        target.pilot = foe.id
        foe.mechID = target.id
        foe.pos = target.pos
        me.pos = target.pos + float3(target.spec.radius + 1.6, 0, 0)
        me.pos.y = game.world.groundHeight(at: me.pos + float3(0, 2, 0), radius: 0.2) + 1.6
        me.onGround = false
        me.vel = float3(0, 1, 0)
        me.motion.state = .air
        check("a jump at an enemy mech's hull, on foot: there to fight for", game.hatchToFight(me) === target)
        me.pos.y -= 1.6
        me.onGround = true
        me.motion.state = .ground
        check("from the street, standing: not", game.hatchToFight(me) == nil || me.eye.y >= target.pos.y + target.spec.hipHeight)
        game.leaveMech(foe, target, ejected: false)
        game.mechs.removeAll { $0 === target }

        // Out, the player picks another; the next call brings it.
        game.kill(me, by: foe, weapon: "Rifle", headshot: false)
        check("down, they can pick", !me.alive && game.downpourChoosing(me))
        check("a number key's pick: the ANVIL", game.buy(Killstreak.pickCode + Killstreak.index(of: .anvil)) && d.picks[me.id] == .anvil)
        var waited: Float = 0
        while !me.alive && waited < 8 {
            game.update(dt: dt, playerCmd: still)
            waited += dt
        }
        check("back in \(Int(Downpour.respawnTime)) s, at their own end", me.alive && me.pos.x < -150 && abs(waited - Downpour.respawnTime) < 0.3, String(format: "%.1f s", waited))
        d.meter[me.id] = 1
        if let m = game.downpourCall(me, ahead: true) {
            check("and the next call is the ANVIL", m.kind == .anvil)
        } else {
            check("a second call", false)
        }

        // The snapshot's part, there and back.
        d.escaped = [foe.id]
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
        check("and gives a client the same score, meters, picks and river", other.score == d.score && other.tally == d.tally && other.escaped == d.escaped
              && people.allSatisfy { other.picks[$0.id] == d.picks[$0.id] && abs(other.meter(of: $0.id) - d.meter(of: $0.id)) < 0.005 })
        d.escaped = []

        // The time up, MIDLAND ahead: the river for BRAZOS.
        d.score = [120, 80]
        d.clock = Downpour.timeLimit - 0.01
        game.update(dt: dt, playerCmd: still)
        check("time up: the side ahead has the storm, and the river begins", d.phase == .river && d.winner == 0 && d.loser == 1 && d.riverLeft > Downpour.escapeTime - 0.5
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
        let scoreFrozen = d.score
        game.kill(grunts.first { $0.squad == 1 && $0.alive }!, by: me, weapon: "Rifle", headshot: false)
        check("the score stands once the fight is won", d.score == scoreFrozen)
        // The rest out of time.
        d.riverLeft = 0.01
        game.update(dt: dt, playerCmd: still)
        check("the river over: the match is", d.phase == .over && game.matchOver && r.phase == .ended && r.winnerSquad == 0)
        check("the winners first", people.allSatisfy { $0.kit.placement == ($0.squad == 0 ? 1 : 2) })
        check("the banner says so", game.banner == "MIDLAND HAS THE STORM" && game.bannerSub.contains("made the river"), "\(game.banner): \(game.bannerSub)")
        for line in d.log { print("  \(line)") }

        // A side that never gets to the river: the whole side down, it's over at once.
        // Bots left to it: they fight up the streets, score both ways, call their mechs down and climb in.
        let botGame = Game(map: map)
        botGame.playerAutopilot = true
        botGame.setupRoyale(player: CharacterRoster.fallback, size: 5, players: 10, seed: 7, skill: 0.7)
        guard let br = botGame.royale, let bd = br.downpour else {
            check("a bots' match is set up", false)
            return false
        }
        let start = Date()
        var simT: Float = 0
        var callers = Set<Int>(), boarded = Set<Int>(), respawned = 0
        var wasAlive = Dictionary(uniqueKeysWithValues: botGame.soldiers.map { ($0.id, $0.alive) })
        let gruntX0 = botGame.soldiers.filter { $0.npc && $0.squad == 0 }.map(\.pos.x).reduce(0, +) / Float(Downpour.gruntsPerSide)
        var gruntX20: Float = gruntX0
        while simT < 300 && bd.phase == .fight && Date().timeIntervalSince(start) < 300 {
            botGame.update(dt: dt, playerCmd: nil)
            simT += dt
            for m in botGame.mechs { callers.insert(m.owner); if let p = m.pilot { boarded.insert(p) } }
            for s in botGame.soldiers where !s.npc {
                if s.alive && wasAlive[s.id] == false { respawned += 1 }
                wasAlive[s.id] = s.alive
            }
            if abs(simT - 20) < dt * 0.5 {
                gruntX20 = botGame.soldiers.filter { $0.npc && $0.squad == 0 && $0.alive }.map(\.pos.x).reduce(0, +)
                    / Float(Swift.max(botGame.soldiers.filter { $0.npc && $0.squad == 0 && $0.alive }.count, 1))
            }
            if Int(simT * 60) % 1800 == 0 {
                print(String(format: "  %3.0fs: %@ %d - %d %@  (hired guns %d/%d, pilots %d/%d, mechs %d/%d)  %d mechs standing", simT, Downpour.side(0), bd.score[0], bd.score[1], Downpour.side(1),
                             bd.tally[0][0], bd.tally[1][0], bd.tally[0][1], bd.tally[1][1], bd.tally[0][2], bd.tally[1][2], botGame.mechs.filter { !$0.wrecked }.count))
            }
        }
        print(String(format: "bots: %.0f s played in %.0f s, %d - %d", simT, Date().timeIntervalSince(start), bd.score[0], bd.score[1]))
        check("the hired guns walk up their streets", gruntX20 > gruntX0 + 15, String(format: "MIDLAND's from x %.0f to %.0f in 20 s", gruntX0, gruntX20))
        check("both sides score", bd.score[0] > 10 && bd.score[1] > 10, "\(bd.score)")
        check("hired guns and pilots both fall", bd.tally[0][0] + bd.tally[1][0] > 5 && bd.tally[0][1] + bd.tally[1][1] > 2, "\(bd.tally)")
        check("pilots come back in", respawned > 2, "\(respawned)")
        check("bots call their mechs down", callers.count >= 3, "\(callers.count) called")
        check("and climb into them", boarded.count >= 2, "\(boarded.count) boarded")
        check("nobody of either side stands outside the storm for long", botGame.soldiers.filter { $0.alive && br.outside($0.pos) }.count <= 2)
        // On to the end: the goal near, then bots to it.
        bd.score = [Downpour.goal - 3, Downpour.goal - 3]
        var endT: Float = 0
        while bd.phase != .over && endT < 240 {
            botGame.update(dt: dt, playerCmd: nil)
            endT += dt
        }
        check("bots play it out: the goal, the river and the end", bd.phase == .over && botGame.matchOver, String(format: "%.0f s more; %d made the river, %d caught", endT, bd.escaped.count, bd.caught.count))
        for line in bd.log { print("  \(line)") }
        print(failures == 0 ? "downpour test: all passed" : "downpour test: \(failures) failed")
        return failures == 0
    }
}
