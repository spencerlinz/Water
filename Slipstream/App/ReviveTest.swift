import Foundation
import simd

/// `--revive-test`: knockdowns and revives in a royale, on the test map. Knocked down instead of killed while a
/// squadmate stands; crawling, no shooting; enemy fire and bleeding take the downed health; a revive takes five seconds
/// of holding Use and stops if let go; the last one standing going down takes the squad out; 100-player setup.
enum ReviveTest {
    static func run() -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { failures += 1 }
        }
        let map = GameMap(id: .timberfall)
        if map.royale == nil { map.royale = RoyaleSim.makeTestLayout(map) }
        let game = Game(map: map)
        game.playerAutopilot = true
        let dt: Float = 1 / 60

        // 100 players in threes: 32 squads of three and two duos. Straight after a team match, as the game master does.
        game.banner = "ATTACKERS WIN THE MATCH"
        game.setupRoyale(player: CharacterRoster.fallback, size: 3, players: 100, seed: 4)
        check("nothing left on screen from the match before", game.banner.isEmpty, game.banner)
        let sizes = Dictionary(grouping: game.soldiers, by: \.squad).mapValues(\.count)
        check("100 players", game.soldiers.count == 100, "\(game.soldiers.count)")
        let duos: Int = sizes.values.filter { $0 == 2 }.count
        let left: Int = game.royale?.squadsLeft ?? 0
        check("34 squads, two of them duos", sizes.count == 34 && duos == 2 && left == 34)

        // Choosing a squad online: where people asked while there's room, the rest filling the first places.
        check("a squad's room matches how the match is set up", Game.squadRoom(players: 100, size: 3) == Array(repeating: 3, count: 32) + [2, 2])
        let placed = Game.placeInSquads(choices: [3, 0, 3, 3, 3, 0], room: [3, 3, 3, 2])
        check("people go in the squad they asked for while it has room; the rest fill the first places", placed == [2, 0, 2, 2, 0, 0], "\(placed)")
        let humans = [NetHuman(name: "Host", characterId: "rook", isLocal: true, peer: nil, squad: 2),
                      NetHuman(name: "Pal", characterId: "hale", isLocal: false, peer: 7, squad: 2),
                      NetHuman(name: "Other", characterId: "kade", isLocal: false, peer: 8, squad: 4)]
        let assigned = game.setupRoyaleOnline(humans: humans, players: 30, size: 3)
        let host = game.player!, pal = assigned[7].map { game.soldiers[$0] }, other = assigned[8].map { game.soldiers[$0] }
        let squadSizes = Dictionary(grouping: game.soldiers, by: \.squad).mapValues(\.count)
        check("online, the host and a friend play in the squad they chose, someone else in theirs, bots in the rest",
              host.squad == 1 && pal?.squad == 1 && pal?.remoteControlled == true && other?.squad == 3 && other?.name == "Other"
              && squadSizes.values.allSatisfy { $0 == 3 } && game.soldiers.filter { $0.squad == 1 }.count == 3,
              "host \(host.squad), pal \(pal?.squad ?? -1), other \(other?.squad ?? -1)")
        game.role = .offline

        game.setupRoyale(player: CharacterRoster.fallback, squads: 2, size: 3, seed: 4)
        guard let r = game.royale else { return false }
        let spot = map.royale!.loot.first!.position
        func reset() {
            game.startRoyale()
            r.phase = .live
            r.stages = []
            r.radius = 1e6
            for (i, s) in game.soldiers.enumerated() {
                s.kit.aboard = false
                s.brain = nil
                s.pos = spot + float3(Float(i % 3) * 1.2, 0, Float(i / 3) * 30)
                s.pos.y = game.world.groundHeight(at: s.pos + float3(0, 2, 0))
                s.vel = .zero
                s.motion = Motion()
                s.onGround = true
            }
        }
        reset()
        let a = game.soldiers[0], b = game.soldiers[1], c = game.soldiers[2], enemy = game.soldiers[3]
        func step(_ seconds: Float, _ cmds: [Int: UserCmd] = [:]) {
            for _ in 0..<Int(seconds / dt) {
                for s in game.soldiers where s.alive {
                    var cmd = cmds[s.id] ?? UserCmd(yaw: s.yaw, pitch: s.pitch)
                    game.simulate(s, cmd: &cmd, dt: dt)
                }
                game.updateRoyale(dt: dt)
            }
        }
        func shoot(_ v: Soldier, times: Int) {
            for _ in 0..<times where v.alive && (times == 1 || !v.kit.downed) { game.applyDamage(v, from: enemy, weapon: WeaponDef.def(.rifle), zone: 1, distance: 5, dir: float3(1, 0, 0)) }
        }

        shoot(a, times: 30)
        check("out of health with squadmates up: knocked down, not dead", a.alive && a.kit.downed && a.kit.bleed == 100)
        check("the knock is in the feed", game.killFeed.last?.knock == true)
        let p0 = a.pos
        a.mag[a.slot] = 10
        var crawl = UserCmd(yaw: 0, pitch: 0)
        crawl.forward = 1
        crawl.sprint = true
        crawl.fire = true
        crawl.firePressed = true
        step(2, [a.id: crawl])
        let crawled = length(float2(a.pos.x - p0.x, a.pos.z - p0.z)) / 2
        check("downed: crawls slowly", crawled > 0.5 && crawled < 1.6, String(format: "%.2f m/s", crawled))
        check("downed: can't shoot", a.mag[a.slot] == 10)
        check("downed: bleeds", a.kit.bleed < 100 && a.kit.bleed > 95, String(format: "%.1f", a.kit.bleed))
        shoot(a, times: 1)
        check("downed: shots take the downed health", a.kit.bleed < 90 && a.alive, String(format: "%.1f", a.kit.bleed))

        // Reviving: B next to A holding Use. Let go at 2 s: it starts again.
        b.pos = a.pos + float3(0.8, 0, 0)
        b.yaw = .pi / 2
        var hold = UserCmd(yaw: .pi / 2, pitch: 0)
        hold.use = true
        step(2, [b.id: hold])
        check("reviving counts up", a.kit.reviveT > 1.8 && a.kit.reviver == b.id, String(format: "%.2f", a.kit.reviveT))
        step(0.5)
        check("let go: the revive starts again", a.kit.reviveT == 0 && a.kit.reviver == -1)
        step(Royale.reviveTime + 0.1, [b.id: hold])
        check("five seconds of Use: back up with 30 health", !a.kit.downed && a.alive && a.health == Royale.revivedHealth, String(format: "%.0f", a.health))

        // Bleeding out.
        shoot(a, times: 30)
        step(Royale.bleedTime + 1)
        check("left alone: bleeds out", !a.alive)

        // The last one standing going down takes the downed with them.
        reset()
        shoot(a, times: 30)
        shoot(b, times: 30)
        check("two down, one standing", a.kit.downed && b.kit.downed && c.alive && !c.kit.downed)
        shoot(c, times: 30)
        check("the last one standing goes down: the whole squad is out", !a.alive && !b.alive && !c.alive, "\(a.alive) \(b.alive) \(c.alive)")
        check("and the match is over for them", r.squadsLeft == 1 && r.phase == .ended, "squads left \(r.squadsLeft)")

        // A squad of one isn't knocked: they die.
        reset()
        game.kill(b, by: enemy, weapon: "test", headshot: false)
        game.kill(c, by: enemy, weapon: "test", headshot: false)
        shoot(a, times: 30)
        check("alone: killed outright", !a.alive)

        // Shields found are full; one dropped for a better one keeps what it had left.
        reset()
        a.kit.plate = 0
        a.kit.shield = 0
        // Clear what the earlier checks left lying here (the dead drop their kit), so Use finds the plate.
        r.eachLoot(near: a.pos, within: 4) { r.loot[$0].taken = true }
        r.addLoot(LootItem(type: .plate3, pos: a.pos))
        _ = game.royaleUse(a)
        check("a purple plate found is full: all three bars", a.kit.plate == 3 && a.kit.shield == 75, String(format: "level %d, %.0f", a.kit.plate, a.kit.shield))
        a.kit.plate = 1
        a.kit.shield = 10
        let before = r.loot.count
        r.eachLoot(near: a.pos, within: 4) { r.loot[$0].taken = true }
        r.addLoot(LootItem(type: .plate2, pos: a.pos))
        _ = game.royaleUse(a)
        let dropped = r.loot.count > before + 1 ? r.loot[r.loot.count - 1] : nil
        check("a blue plate found is full", a.kit.plate == 2 && a.kit.shield == 50, String(format: "level %d, %.0f", a.kit.plate, a.kit.shield))
        check("the plate swapped out keeps its 10", dropped?.type == .plate1 && dropped?.plateCharge == 10, "\(dropped?.plateCharge ?? -1)")

        // A soldier's record and badges from a royale: damage to shields counts, and so do 20 kills and 4,000 damage.
        reset()
        var ledger = MatchLedger()
        _ = ledger.observe(game)
        let me = game.player!
        let foe = game.soldiers.first { $0.squad != me.squad && $0.alive }!
        foe.kit.plate = 3
        foe.kit.shield = 75
        foe.health = 100
        let done = me.matchDamage
        game.applyDamage(foe, from: me, weapon: WeaponDef.def(.rifle), zone: 1, distance: 5, dir: float3(1, 0, 0))
        let taken = (75 - foe.kit.shield) + (100 - foe.health)
        check("damage to a shield counts as damage done", foe.kit.shield < 75 && abs(me.matchDamage - done - taken) < 0.01,
              String(format: "dealt %.1f, counted %.1f", taken, me.matchDamage - done))
        var soldier = SoldierProfile(name: "Tester")
        var step = ledger.observe(game)!
        _ = soldier.apply(step, mode: ledger.mode, this: &ledger.awarded)
        me.matchKills = 20
        me.matchDamage = 4000
        step = ledger.observe(game)!
        var got = soldier.apply(step, mode: ledger.mode, this: &ledger.awarded).map(\.id)
        check("20 kills and 4,000 damage in a royale are both legendary badges", Set(got) == ["br_20_bomb", "br_4k", "br_10", "br_2500", "br_5"]
              && Badge.badge("br_20_bomb")?.tier == .legendary && Badge.badge("br_4k")?.tier == .legendary, "\(got)")
        step = ledger.observe(game)!
        got = soldier.apply(step, mode: ledger.mode, this: &ledger.awarded).map(\.id)
        check("a badge is counted once a match", got.isEmpty && soldier.badges["br_20_bomb"] == 1)
        me.kit.placement = 1
        step = ledger.observe(game)!
        got = soldier.apply(step, mode: ledger.mode, this: &ledger.awarded).map(\.id)
        _ = soldier.apply(ledger.observe(game)!, mode: ledger.mode, this: &ledger.awarded)
        let record = soldier.record(.royale)
        check("a win in squads is a win and a top ten, not a lone wolf", Set(got) == ["br_win", "br_top10"], "\(got)")
        check("the record keeps the match once, with its kills and damage", record.matches == 1 && record.wins == 1 && record.topTen == 1
              && record.kills == 20 && record.bestKills == 20 && record.bestDamage == 4000, "\(record)")

        print(failures == 0 ? "ALL REVIVE CHECKS PASSED" : "\(failures) FAILED")
        return failures == 0
    }
}
