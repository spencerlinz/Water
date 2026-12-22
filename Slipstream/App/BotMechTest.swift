import Foundation
import simd

/// `--bot-mech-test`: bots and mechs on Big Austin, and buying squadmates back, headless. A bot that has the money
/// walks to a station, buys a mech and climbs in; piloting, it gets about the streets, shoots someone on foot, and puts
/// rockets into an enemy mech. A bot that would rather have the ANVIL buys one and fights in it (`BotMechTestAnvil.swift`).
/// A bot on foot picks up a rocket launcher and takes it to an enemy mech, and lobs a grenade launcher's frags onto one
/// (`BotMechTestLaunchers.swift`). A hurt bot heals to full before moving on, gets out of sight to heal in a fight, goes
/// further for heals when it has none, and after a kill takes the better plate and the heals from the body
/// (`BotMechTestCare.swift`). A bot picks up a .50 and kills with it at range through the scope, leaves ammunition it
/// can't use, and swaps it empty for another gun (`BotMechTestFifty.swift`).
/// A squadmate who is out can be bought back at a station, by the player or by a bot: they fall from the sky over it
/// and land by it. Not in the last circles, and never in a solo match.
enum BotMechTest {
    static func run() -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { failures += 1 }
        }
        let dt: Float = 1 / 60
        let t0 = Date()
        let map = GameMap(id: .austin)
        let game = Game(map: map)
        simRandom.state = 99
        game.setupRoyale(player: CharacterRoster.fallback, players: 60, seed: 11)
        print(String(format: "Austin ready in %.1f s", Date().timeIntervalSince(t0)))
        guard let r = game.royale, let me = game.player else {
            check("Austin has a battle royale", false)
            return false
        }
        for line in r.log { print("  \(line)") }

        // The mechs' own map: open along the streets, and a way across the city on it.
        guard let nav = r.mechNav else {
            check("Austin has a map of where a mech can go", false)
            return false
        }
        let far = r.stations.sorted { length($0.pos) < length($1.pos) }
        let a = far.first!.pos, b = far.last!.pos
        let path = nav.findPath(from: a, to: b, budget: 200000) ?? []
        let end = path.last.map { length(float2($0.x - b.x, $0.z - b.z)) } ?? 9999
        check("a mech can find its way across the city on its own map", !path.isEmpty && end < 20,
              String(format: "%.0f m across, %d corners, ends %.0f m off", length(a - b), path.count, end))
        let openFronts = r.stations.filter { nav.passable($0.pos + float3(sin($0.yaw), 0, cos($0.yaw)) * 12) }.count
        check("the street in front of most stations is open to a mech", openFronts * 3 >= r.stations.count * 2, "\(openFronts) of \(r.stations.count)")

        // Everyone off the ship and standing still where they are; the locals gone.
        let fighters = game.soldiers.filter { !$0.npc }
        // Every bot here a normal one all round: what is measured is what they do in and against mechs, not a roll of
        // their skills (`BotSkills`).
        for s in fighters { s.botSkills = BotSkills() }
        for s in fighters where s.kit.aboard { game.leaveShip(s, r) }
        r.phase = .live
        for s in game.soldiers where s.npc { s.alive = false }
        func put(_ s: Soldier, _ p: float3) {
            s.pos = float3(p.x, map.world.groundHeight(at: p + float3(0, 2, 0), radius: 0.2), p.z)
            s.vel = .zero
            s.kit.aboard = false
            s.onGround = true
            s.motion = Motion()
            s.alive = true
            s.health = 100
            s.kit.downed = false
        }
        let parking = r.stations[r.stations.count / 2].pos
        for (k, s) in fighters.enumerated() {
            s.brain = nil
            put(s, parking + float3(Float(k % 8) * 3, 0, Float(k / 8) * 3))
        }
        func step(_ seconds: Float, until done: () -> Bool = { false }) -> Float {
            var t: Float = 0
            while t < seconds {
                game.update(dt: dt, playerCmd: UserCmd(yaw: me.yaw, pitch: me.pitch))
                t += dt
                if done() { break }
            }
            return t
        }
        /// A station with open street in front of it, away from the parked crowd.
        let station = LevelGround.station(r, near: -600, -1640)!
        let front = float3(sin(station.yaw), 0, cos(station.yaw))

        // A bot with the money buys a mech and climbs in.
        // One that saves for the first mech (the others save for theirs: `BotMechTestAnvil.swift` and on).
        let pilot = fighters.first { $0.squad != me.squad && BotBrain(soldier: $0).mechChoice == .standard }!
        let mates = fighters.filter { $0.squad == pilot.squad && $0 !== pilot }
        pilot.brain = BotBrain(soldier: pilot)
        put(pilot, station.pos + front * 30)
        pilot.money = Mech.price + 800
        let tBuy = step(60) { game.ownMech(pilot) != nil }
        check("a bot with the money walks to a station and buys a mech", game.ownMech(pilot) != nil && pilot.money == 800,
              String(format: "%.0f s, $%d left", tBuy, pilot.money))
        let tBoard = step(30) { pilot.mechID != nil }
        guard let m = game.mech(piloting: pilot) else {
            check("the bot climbs into its mech once it lands", false, String(format: "after %.0f s, mode %@", tBoard, pilot.brain?.royaleMind.mode ?? "-"))
            return false
        }
        check("the bot climbs into its mech once it lands", true, String(format: "%.0f s", tBoard))

        // Piloting: it gets about the city, and doesn't stay stuck.
        let start = m.pos
        var travelled: Float = 0
        var last = m.pos
        var stillFor: Float = 0, longestStill: Float = 0
        for _ in 0..<Int(40 / dt) {
            game.update(dt: dt, playerCmd: UserCmd(yaw: me.yaw, pitch: me.pitch))
            travelled += length(float2(m.pos.x - last.x, m.pos.z - last.z))
            stillFor = length(float2(m.pos.x - last.x, m.pos.z - last.z)) < 0.02 ? stillFor + dt : 0
            longestStill = Swift.max(longestStill, stillFor)
            last = m.pos
        }
        check("piloting, a bot walks and runs the streets of the city", travelled > 250 && length(m.pos - start) > 80,
              String(format: "%.0f m walked in 40 s, %.0f m from where it started, longest standing still %.1f s", travelled, length(m.pos - start), longestStill))

        // With money, it goes to a station and buys its mech features, the cannon first.
        pilot.money = 16000
        let tFeatures = step(90) { m.features == .all }
        // (The cannon it came with.)
        check("piloting, a bot buys its mech each feature at a station as the money comes", m.features == .all && pilot.money == 3500,
              String(format: "%.0f s, features %d, $%d left", tFeatures, m.features.rawValue, pilot.money))

        // Someone on foot in front of it: it shoots them.
        let foe = fighters.first { $0.squad != pilot.squad && $0.squad != me.squad }!
        /// Open, dry ground `d` away in sight of the mech's cockpit and of the pilot's own eyes (what a bot sees by): in
        /// front of it if there is any, then further round, since from its seat a pilot sees everything but what is
        /// behind it.
        func open(from p: float3, distance d: Float, seeHeight: Float? = nil, level: Float = 3) -> float3? {
            let ahead: Float = atan2(-cos(m.yaw), -sin(m.yaw))
            for k in 0..<32 {
                let side: Float = k % 2 == 0 ? 1 : -1
                let ang: Float = ahead + Float((k + 1) / 2) * side * (2 * Float.pi / 32)
                var q = p + float3(cos(ang), 0, sin(ang)) * d
                // (Up or down the street: on the ground there, no further from the mech's level than a street climbs.)
                let land = map.world.terrain?.height(q.x, q.z) ?? p.y, hill = level < 3 ? 0 : d * 0.15
                if hill > 0, abs(land - p.y) < hill { q.y = land }
                let g = map.world.groundHeight(at: q + float3(0, 3, 0), radius: 0.3)
                // Near the mech's own level (`level`: for someone to be reached on foot, not up on a ledge a bot can't
                // climb), and dry.
                guard abs(g - p.y) < level || (hill > 0 && abs(g - q.y) < 0.5 && abs(land - p.y) < hill), map.world.waterLevel(q.x, q.z) == nil else { continue }
                let pivot = Mech.viewPivot(of: m, yaw: atan2(-(q.x - p.x), -(q.z - p.z)))
                // (Where the pilot has to see it, from its own eyes: past the street's trees too.)
                if let h = seeHeight, !map.world.canSee(pilot.eye, float3(q.x, g + h, q.z)) { continue }
                if map.world.lineOfSight(pivot, float3(q.x, g + 1.3, q.z)) { return float3(q.x, g, q.z) }
            }
            return nil
        }
        if let spot = open(from: m.pos, distance: 55) {
            put(foe, spot)
            foe.kit.plate = 0
            foe.kit.shield = 0
            print("  the pilot is soldier \(pilot.id), the one on foot \(foe.id), \(Int(length(spot - m.pos))) m off")
            // The cannon, or now and then a salvo of rockets: either will do.
            var fired = false, rocketed = false
            _ = step(12) {
                if m.firing && m.spin >= 1 { fired = true }
                if game.projectiles.contains(where: { $0.mech == m.id }) { rocketed = true }
                return !foe.alive || foe.kit.downed
            }
            let down = !foe.alive || foe.kit.downed || foe.health < 50
            check("piloting, a bot spins up the cannon on someone on foot and brings them down", (fired || rocketed) && down,
                  String(format: "health %.0f, cannon %@, rockets %@", foe.health, fired ? "yes" : "no", rocketed ? "yes" : "no"))
        } else {
            check("open ground in sight of the mech to put someone on", false)
        }
        // Whatever is left of them out of it (brought below half, they may still be up): the enemy mech next is the
        // pilot's only fight.
        foe.alive = false
        pilot.brain?.target = nil

        // An enemy mech: rockets go into it.
        let rival = fighters.first { $0.squad != pilot.squad && $0.squad != me.squad && $0.squad != foe.squad }!
        // In it, the rival sits up in its cockpit: that is what the pilot has to see.
        let seat = Mech.Kind.standard.spec.hipHeight + Mech.Kind.standard.spec.waist + Mech.Kind.standard.spec.viewUp
        // Waded out into the lake on its walk, with nothing dry in sight to put a mech on: back on the street it set out
        // from.
        if map.world.waterLevel(m.pos.x, m.pos.z) != nil {
            m.pos = start
            m.vel = .zero
            _ = step(0.5) { false }
        }
        // (Nearer or further where the streets it walked to leave nothing in sight at about a hundred metres.)
        if let spot = [95, 85, 105, 75, 115, 65, 125, 55, 135].lazy.compactMap({ open(from: m.pos, distance: Float($0), seeHeight: seat) }).first {
            let theirs = Mech(id: 90, owner: rival.id, squad: rival.squad, at: spot, yaw: 0)
            theirs.dropT = 0
            theirs.pos.y = game.mechGround(spot + float3(0, 3, 0))
            game.mechs.append(theirs)
            put(rival, spot)
            game.boardMech(rival, theirs)
            let health = theirs.health
            var rockets = 0
            var seen = Set<Float>()
            // `BOT_MECH_TRACE=1`: the pilot, its money and whether it can see the rival, twice a second.
            let trace = ProcessInfo.processInfo.environment["BOT_MECH_TRACE"] != nil
            var traceT: Float = 0
            if trace { print("  rival \(rival.id) in mech \(theirs.id) at \(Int(length(theirs.pos - m.pos))) m; pilot $\(pilot.money)") }
            _ = step(15) {
                for p in game.projectiles where p.mech == m.id && !seen.contains(p.life + p.pos.x) { seen.insert(p.life + p.pos.x); rockets += 1 }
                traceT += dt
                if trace && traceT >= 0.5 {
                    traceT = 0
                    // (And what is in the way of its eyes, and what has come down: buildings, by `GameCollapse.swift`.)
                    let to = rival.headCenter - pilot.eye
                    let blocked = game.world.shotCast(origin: pilot.eye, dir: normalize(to), maxT: length(to))
                    print(String(format: "  pilot $%d, mech moved to %.0f m from the rival, sees head %d chest %d, rival alive %d aboard %d mech %d; in the way %@; %d buildings down, %d holes",
                                 pilot.money, length(m.pos - theirs.pos), game.world.canSee(pilot.eye, rival.headCenter) ? 1 : 0,
                                 game.world.canSee(pilot.eye, rival.chest) ? 1 : 0, rival.alive ? 1 : 0, rival.kit.aboard ? 1 : 0, rival.mechID ?? -1,
                                 blocked.map { String(format: "%.0f m on at (%.0f, %.1f, %.0f)", $0.t, $0.position.x, $0.position.y, $0.position.z) } ?? "nothing",
                                 game.world.damage.current.fallen.count, game.world.damage.current.holes.count))
                }
                return theirs.health < health - 2500
            }
            check("piloting, a bot fights an enemy mech, rockets and all", theirs.health < health - 1500 && rockets > 0,
                  String(format: "%.0f of %.0f left, %d rockets seen", theirs.health, health, rockets))
            game.mechs.removeAll { $0 === theirs }
            rival.mechID = nil
            rival.alive = false
        } else {
            check("open ground in sight of the mech to put an enemy mech on", false,
                  String(format: "the mech at (%.0f, %.1f, %.0f), the land there %.1f", m.pos.x, m.pos.y, m.pos.z, map.world.terrain?.height(m.pos.x, m.pos.z) ?? -1))
        }

        // A squadmate down with nobody else to help: it climbs out and gets them up, then back in.
        pilot.brain?.target = nil
        do {
            let mate = mates[0]
            for o in mates where o !== mate { o.pos = parking + float3(400, 0, 0) }
            if let spot = open(from: m.pos, distance: 25, level: 0.6) {
                put(mate, spot)
                game.fall(mate, by: nil, weapon: "test", headshot: false)
                let tOut = step(30) { pilot.mechID == nil }
                let tUp = step(40) { !mate.kit.downed }
                let tBack = step(40) { pilot.mechID != nil }
                check("a bot in a mech climbs out to get a downed squadmate up, then back in", !mate.kit.downed && mate.alive && pilot.mechID == m.id,
                      String(format: "out %.0f s, up %.0f s, back in %.0f s", tOut, tUp, tBack))
            }
        }

        // With an enemy mech about and $15,000, a bot buys the anti-mech suit, then goes at the mech with the rocket
        // pistol and the grapple.
        do {
            let suited = fighters.first { $0.squad != me.squad && $0.squad != pilot.squad && $0.alive && $0 !== foe && $0 !== rival }!
            // Its squad all standing, so it keeps nothing back to buy one of them in.
            for (k, s) in fighters.enumerated() where s.squad == suited.squad && s !== suited { s.brain = nil; put(s, parking + float3(Float(k), 0, -20)) }
            suited.brain = BotBrain(soldier: suited)
            put(suited, station.pos + front * 25)
            suited.money = 15500
            pilot.brain = nil
            let tSuit = step(60) { suited.kit.suit }
            check("with enemy mechs about and the money, a bot buys the anti-mech suit", suited.kit.suit && suited.money == 500,
                  String(format: "%.0f s, $%d left", tSuit, suited.money))
            if suited.kit.suit, let spot = open(from: m.pos, distance: 40) {
                put(suited, spot)
                let hull = m.health
                var rockets = 0, grappled = false
                let trace = ProcessInfo.processInfo.environment["BOT_MECH_TRACE"] != nil
                var traceT: Float = 0
                _ = step(15) {
                    rockets = Swift.max(rockets, game.projectiles.filter { $0.kind == .suitRocket && $0.shooter == suited.id }.count)
                    if suited.motion.hook != .none { grappled = true }
                    traceT += dt
                    if trace && traceT >= 0.5, let b = suited.brain {
                        traceT = 0
                        let aimAt = m.shownPos + float3(0, m.spec.hipHeight + m.spec.waist + 0.6 * Mech.size, 0)
                        let to = aimAt - game.suitPivot(suited)
                        let wantYaw = atan2(-to.x, -to.z)
                        print(String(format: "  suit: %.0f m, target %d (in mech %d) los %d reaction %.2f, yaw off %.2f, pitch %.2f want %.2f, state %@, suit %d, knife-only %d, slot %d, katana %d/%.2f, rockets %d, hook %d, mode %@",
                                     length(suited.pos - m.pos), b.target?.id ?? -1, b.target?.mechID ?? -1, b.hasLOS ? 1 : 0, b.reaction, wrapAngle(wantYaw - b.aimYaw), b.aimPitch,
                                     asin(to.y / length(to)), "\(suited.moveState)", suited.kit.suit ? 1 : 0, suited.knifeOnly ? 1 : 0, suited.slot,
                                     suited.katana.drawn ? 1 : 0, suited.katana.drawT, suited.suitGuns.rockets, suited.motion.hook == .none ? 0 : 1, b.royaleMind.mode)
                              + String(format: ", sees pilot %d/%d hull %d", game.world.canSee(suited.eye, pilot.headCenter) ? 1 : 0,
                                       game.world.canSee(suited.eye, pilot.chest) ? 1 : 0, game.world.canSee(suited.eye, BotBrain.hullPoint(m, game)) ? 1 : 0))
                    }
                    return m.health < hull - 2000
                }
                let b = suited.brain
                check("in the suit, a bot goes at a mech with the rocket pistol and the grapple", rockets > 0 && m.health < hull,
                      String(format: "hull %.0f to %.0f, grappled %d; target %d los %d mode %@ %.0f m from it, alive %d, rockets left %d",
                             hull, m.health, grappled ? 1 : 0, b?.target?.id ?? -1, b?.hasLOS == true ? 1 : 0, b?.royaleMind.mode ?? "-",
                             length(suited.pos - m.pos), suited.alive ? 1 : 0, suited.suitGuns.rockets))
            }
            suited.brain = nil
            suited.alive = false
            pilot.brain = BotBrain(soldier: pilot)
        }

        // The ANVIL (`BotMechTestAnvil.swift`), with the first mech out of the way.
        if let old = game.mech(piloting: pilot) { game.leaveMech(pilot, old, ejected: false) }
        game.mechs.removeAll()
        for s in fighters { s.brain = nil }
        anvilBots(game: game, map: map, me: me, fighters: fighters, station: station, parking: parking, check: check)
        // And SYLVARA (`BotMechTestSylvara.swift`).
        game.mechs.removeAll()
        for s in fighters { s.brain = nil }
        sylvaraBots(game: game, map: map, me: me, fighters: fighters, station: station, parking: parking, check: check)
        // And GABRIEL, the cleric (`BotMechTestCleric.swift`).
        game.mechs.removeAll()
        for s in fighters { s.brain = nil }
        clericBots(game: game, map: map, me: me, fighters: fighters, station: station, parking: parking, check: check)
        // And THE SEEKER (`BotMechTestSeeker.swift`).
        game.mechs.removeAll()
        for s in fighters { s.brain = nil }
        // Each from here on with its own draws, not what the mechs before it happened to leave (GABRIEL's climb in takes
        // seconds, and a second more anywhere above would otherwise change every one below).
        simRandom.state = 301
        seekerBots(game: game, map: map, me: me, fighters: fighters, station: station, parking: parking, check: check)
        // And bots on foot with the rocket and grenade launchers (`BotMechTestLaunchers.swift`).
        game.mechs.removeAll()
        for s in fighters { s.brain = nil }
        simRandom.state = 302
        launcherBots(game: game, map: map, me: me, fighters: fighters, station: station, parking: parking, check: check)
        // And bots healing first, and looking over the bodies of the fallen (`BotMechTestCare.swift`).
        game.mechs.removeAll()
        for s in fighters { s.brain = nil }
        simRandom.state = 303
        careBots(game: game, map: map, me: me, fighters: fighters, station: station, parking: parking, check: check)
        // And a bot with the .50 (`BotMechTestFifty.swift`).
        game.mechs.removeAll()
        for s in fighters { s.brain = nil }
        simRandom.state = 304
        fiftyBots(game: game, map: map, me: me, fighters: fighters, station: station, parking: parking, check: check)
        // And PHASM (`BotMechTestPhasm.swift`).
        game.mechs.removeAll()
        for s in fighters { s.brain = nil }
        simRandom.state = 305
        phasmBots(game: game, map: map, me: me, fighters: fighters, station: station, parking: parking, check: check)

        // Buying back: the player, at a station, a squadmate who is out.
        for s in fighters { s.brain = nil }
        // (Squads wiped above were stood up again for the next check, and the match counts each wipe: counted afresh, or it
        // ends here with most of them on their feet.)
        r.squadsLeft = Set(fighters.map(\.squad)).count
        let mine = fighters.filter { $0.squad == me.squad && $0 !== me }
        let gone = mine[0]
        gone.brain = BotBrain(soldier: gone)
        put(gone, station.pos + front * 12)
        game.kill(gone, by: nil, weapon: "test", headshot: false)
        // Their dog tag: where they fell, not for an enemy, picked up by walking over it, and what buying them back takes.
        let tag = r.tagLoot.last { r.loot[$0].count == gone.id && !r.loot[$0].taken }
        check("a fallen soldier's dog tag lies where they fell", tag.map { length(r.loot[$0].pos - gone.pos) < 2 } == true)
        put(me, station.pos + front * 1.5)
        let noTag = game.royaleShop(for: me).first { $0.item == .buyBack }
        check("without it, they can't be bought back", noTag != nil && !noTag!.available && noTag!.note.contains("tag") && !game.buy(noTag?.code ?? 0, for: me),
              noTag?.note ?? "no row")
        if let t = tag {
            let enemy = fighters.first { $0.squad != me.squad }!
            put(enemy, r.loot[t].pos)
            _ = step(0.2)
            check("an enemy walking over it leaves it", enemy.kit.tags.isEmpty && !r.loot[t].taken)
            put(enemy, parking + float3(0, 0, 60))
            put(me, r.loot[t].pos)
            _ = step(0.2)
            check("walking over it picks it up", me.kit.tags == [gone.id] && r.loot[t].taken, "\(me.kit.tags)")
        }
        put(me, station.pos + front * 1.5)
        me.money = 1400
        let row = game.royaleShop(for: me).first { $0.item == .buyBack }
        check("a squadmate who is out can be bought back at a station", row != nil && row!.available && row!.name.contains(gone.name.uppercased())
              && row!.code == Royale.buyBackCode + game.squadMembers(me.squad).firstIndex { $0 === gone }!, row.map { "\($0.name) $\($0.price) code \($0.code)" } ?? "no row")
        check("buying back needs the money", !game.buy(row?.code ?? 0, for: me) && !gone.alive)
        me.money = 2000
        let bought = game.buy(row?.code ?? 0, for: me)
        check("the tag is spent", !me.kit.tags.contains(gone.id))
        check("bought back, they're alive again, high over the station, falling", bought && gone.alive && gone.moveState == .skydive
              && gone.pos.y > station.pos.y + 200 && length(float2(gone.pos.x - station.pos.x, gone.pos.z - station.pos.z)) < 40 && me.money == 500,
              String(format: "%.0f m up, $%d left", gone.pos.y - station.pos.y, me.money))
        check("they come back with a pistol and a magazine, and the squad is told", gone.primary == nil && gone.hasSidearm && gone.mag[1] > 0
              && game.royaleNotice?.title.contains(gone.name.uppercased()) == true, game.royaleNotice?.title ?? "no notice")
        let tLand = step(60) { gone.onGround }
        let off = length(float2(gone.pos.x - station.pos.x, gone.pos.z - station.pos.z))
        check("they come down by the station", gone.onGround && off < 90, String(format: "%.0f s to land, %.0f m from it", tLand, off))

        // A bot buys the player back. The ring held wide, so it has no reason to run for it instead.
        r.nextCenter = float2(station.pos.x, station.pos.z)
        r.center = r.nextCenter
        r.nextRadius = 3000
        r.radius = 4000
        r.shrinking = false
        do {
            let buyer = mine.count > 1 ? mine[1] : gone
            for s in mine { put(s, parking + float3(0, 0, 30)) }
            buyer.brain = BotBrain(soldier: buyer)
            buyer.brain?.reset()
            put(buyer, station.pos + front * 40)
            buyer.equip(.rifle, mag: 30, reserve: 60)
            buyer.money = 2500
            let boughtBefore = r.statsBought[.buyBack] ?? 0
            game.kill(me, by: nil, weapon: "test", headshot: false)
            var said: [String] = [], nextSay: Float = 0, clock: Float = 0
            let tBack = step(90) {
                clock += 1 / 60
                if clock >= nextSay {
                    nextSay += 10
                    said.append(String(format: "     %.0f s: soldier %d %@ at (%.0f %.0f %.0f), %.0f m from the station, tags %d, %@; match %@ over %d time %.1f, squads standing %@, money %d", clock, buyer.id, buyer.alive ? "alive" : "dead",
                                       buyer.pos.x, buyer.pos.y, buyer.pos.z, length(buyer.pos - station.pos), buyer.kit.tags.count, buyer.brain?.royaleMind.mode ?? "no mind",
                                       "\(game.phase)", game.matchOver ? 1 : 0, r.time, "\(Set(fighters.filter { $0.alive && !$0.kit.downed }.map(\.squad)).sorted())", buyer.money))
                }
                return me.alive
            }
            if !me.alive {
                said.forEach { print($0) }
                for i in r.tagLoot where r.loot[i].count == me.id && !r.loot[i].taken { print("     the tag lies at \(r.loot[i].pos), they fell at \(me.pos)") }
            }
            check("a bot squadmate fetches the player's tag, goes to a station and buys them back", me.alive && me.moveState == .skydive && r.statsBought[.buyBack] == boughtBefore + 1,
                  String(format: "%.0f s, notice %@, alive %d, state %@, buyer $%d", tBack, game.royaleNotice?.title ?? "-", me.alive ? 1 : 0, "\(me.moveState)", buyer.money))
            buyer.brain = nil
        }

        // Too late, and never solo.
        game.kill(gone, by: nil, weapon: "test", headshot: false)
        put(me, station.pos + front * 1.5)
        me.money = 5000
        let stage = r.stage
        r.stage = r.stages.count - 2
        me.kit.tags = [gone.id]
        let late = game.royaleShop(for: me).first { $0.item == .buyBack }
        check("in the last circles nobody can be bought back", late != nil && !late!.available && !game.buy(late!.code, for: me) && !gone.alive)
        r.stage = stage

        let soloGame = Game(map: map)
        soloGame.setupRoyale(player: CharacterRoster.fallback, size: 1, players: 20, seed: 3)
        if let sr = soloGame.royale {
            sr.phase = .live
            soloGame.kill(soloGame.soldiers[1], by: nil, weapon: "test", headshot: false)
            check("a solo match has nobody to buy back", soloGame.buyBackChoices(for: soloGame.player).isEmpty)
        }

        print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
        return failures == 0
    }
}
