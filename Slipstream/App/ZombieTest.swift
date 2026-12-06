import Foundation
import simd

/// `--zombie-test`: zombie mode without a window, on Timberfall at night. The map and its night; the squad of up to
/// fifteen armed in the lodge's yard, and the pool of the dead with their looks (the same from the same seed, each kind
/// its own run of them); how the waves grow and harden; then a night played out by bots: the waves come after the
/// breather, each bigger than the last and its dead faster, tougher and cleverer; the bots hold round the lodge and put
/// the dead down; the fallen come back between waves; and the night ends when the whole squad is down.
enum ZombieTest {
    static func run() -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { failures += 1 }
        }

        // The map and the mode.
        let map = GameMap(id: .timberfallNight)
        check("Timberfall at night is zombie mode, with loot to find and nothing to hold",
              map.id.kind == .zombies && map.royale != nil && !(map.royale?.loot.isEmpty ?? true) && map.areas.isEmpty,
              "\(map.royale?.loot.count ?? 0) loot spots")
        check("it is night: the night sky, a dim moon, a dark haze", map.environment.skyFile == "sky_night.jpg"
              && simd_reduce_max(map.environment.sunColor) < 1.2 && simd_reduce_max(map.environment.fogColor) < 0.1)
        check("its code on the wire is last, after every map before it", MapID.allCases.last == .timberfallNight)
        var master = GameMaster()
        var picked = Set<GameKind>()
        for _ in 0..<300 {
            let plan = master.next(playerTeam: .attackers)
            master.begin(plan)
            picked.insert(plan.kind)
        }
        check("the game master never makes a night of it: zombies is chosen from the menu", !picked.contains(.zombies), picked.map(\.title).sorted().joined(separator: ", "))
        var asked = MatchSettings()
        asked.zombieSquad = 99
        if let data = try? JSONEncoder().encode(asked), let bad = try? JSONDecoder().decode(MatchSettings.self, from: data) {
            check("a squad asked for bigger than fifteen is fifteen", bad.zombieSquad == MatchSettings.zombieSquadMax, "\(bad.zombieSquad)")
        } else {
            check("settings with a zombie squad decode", false)
        }

        // A full squad, and the pool.
        let game = Game(map: map)
        game.playerAutopilot = true
        game.setupRoyale(player: CharacterRoster.fallback, size: 15, players: 15, seed: 21, skill: 0.7)
        guard let r = game.royale, let z = r.zombies else {
            check("a zombie night is set up", false)
            return false
        }
        check("the game is in zombie mode", game.zombieMode && game.mode == .royale)
        let squad = game.soldiers.filter { !$0.npc }
        let pool = game.soldiers.filter { $0.zombie != nil }
        check("a squad of fifteen, all in one squad", squad.count == 15 && Set(squad.map(\.squad)).count == 1, "\(squad.count)")
        check("and a pool of the dead, every one of them down until sent in", pool.count == Zombies.pool && pool.allSatisfy { !$0.alive && $0.npc },
              "\(pool.count)")
        check("each kind in its places in the pool", ZombieKind.allCases.allSatisfy { k in
            pool.enumerated().filter { $0.element.zombie?.kind == k }.allSatisfy { Zombies.slots[k]!.contains($0.offset) }
        })
        check("everyone in the squad starts in the lodge's yard with a gun and a pistol", squad.allSatisfy {
            length(float2($0.pos.x - z.camp.x, $0.pos.z - z.camp.z)) < 9 && $0.primary != nil && $0.hasSidearm && !$0.kit.aboard
        })
        check("no ship and no ring", r.phase == .live && r.stages.isEmpty && r.radius > 10_000)
        check("the dead have places to come from all round", z.spawnPoints.count > 40, "\(z.spawnPoints.count)")

        // The dead's looks.
        let looks = pool.compactMap(\.zombieLook)
        check("every one of the dead has a look of its own", looks.count == pool.count)
        let again = Game(map: map)
        again.playerAutopilot = true
        again.setupRoyale(player: CharacterRoster.fallback, size: 15, players: 15, seed: 21, skill: 0.7)
        let lookAgain = again.soldiers.compactMap(\.zombieLook)
        check("the same on every Mac: the same seed makes the same dead", lookAgain == looks && again.characterIDs == game.characterIDs)
        let other = Game(map: map)
        other.setupRoyale(player: CharacterRoster.fallback, size: 4, players: 4, seed: 22, skill: 0.7)
        check("and another night, others", other.soldiers.compactMap(\.zombieLook) != looks)
        func kindLooks(_ k: ZombieKind) -> [ZombieLook] { pool.filter { $0.zombie?.kind == k }.compactMap(\.zombieLook) }
        let rotters = kindLooks(.rotter), runners = kindLooks(.runner), brutes = kindLooks(.brute), lurkers = kindLooks(.lurker)
        check("lurkers look nearly alive: upright, hardly turned, whole", lurkers.allSatisfy { $0.decay < 0.3 && $0.hunch < 0.1 && $0.missing == .none && $0.limp == 0 })
        check("runners are the freshly dead, flailing", runners.allSatisfy { $0.decay < 0.45 && $0.arms == .flail })
        check("brutes are big and far gone", brutes.allSatisfy { $0.decay >= 0.6 && $0.scale > 1.2 })
        check("rotters every way gone, some missing a hand or an arm, some dragging a leg",
              rotters.contains { $0.missing != .none } && rotters.contains { $0.limp != 0 } && rotters.contains { $0.decay > 0.85 } && rotters.contains { $0.decay < 0.55 },
              "\(rotters.filter { $0.missing != .none }.count) missing something, \(rotters.filter { $0.limp != 0 }.count) limping")
        check("in all sorts of clothes, and a few soldiers still in their kit",
              Set(rotters.map { "\($0.shirt)" }).count >= 6 && rotters.contains { $0.soldier } && Set(looks.map(\.arms)).count >= 4)
        let bodies = Set(game.characterIDs[pool[0].id...])
        check("built from few enough faces that a full squad's own fit the rig's cache beside them", bodies.count <= 16 && bodies.count + 15 <= 40, "\(bodies.count) faces")
        let cut = ZombieLook.Missing.leftForearm
        var probe = looks[0]
        probe.missing = cut
        let names = ["Hips", "Spine", "LeftArm", "LeftForeArm", "LeftHand", "LeftHandIndex1", "RightArm", "RightForeArm", "RightHand"]
        let parents = [-1, 0, 1, 2, 3, 4, 1, 6, 7]
        let bits = probe.cut(names: names, parents: parents)
        check("a lost forearm takes the hand and fingers with it, nothing else", bits.x == 0b111000 && bits.y == 0, String(bits.x, radix: 2))

        // The numbers.
        let squads = [1, 4, 8, 15]
        check("every wave is bigger than the last, and a bigger squad gets more", (1...20).allSatisfy { w in
            squads.allSatisfy { Zombies.total(wave: w + 1, squad: $0) > Zombies.total(wave: w, squad: $0) }
                && Zombies.total(wave: w, squad: 15) > Zombies.total(wave: w, squad: 4)
        }, "squad of 8: " + (1...6).map { "\(Zombies.total(wave: $0, squad: 8))" }.joined(separator: ", "))
        check("and its dead faster, tougher, harder-hitting and cleverer", (1...7).allSatisfy {
            Zombies.speedScale(wave: $0 + 1) > Zombies.speedScale(wave: $0) && Zombies.healthScale(wave: $0 + 1) > Zombies.healthScale(wave: $0)
                && Zombies.clawScale(wave: $0 + 1) > Zombies.clawScale(wave: $0) && Zombies.smarts(wave: $0 + 1) > Zombies.smarts(wave: $0)
        })
        check("runners from the third wave, brutes from the fourth, lurkers from the fifth", Zombies.mix(wave: 2).allSatisfy { $0.0 == .rotter || $0.1 == 0 }
              && Zombies.mix(wave: 3).contains { $0.0 == .runner && $0.1 > 0 } && Zombies.mix(wave: 4).contains { $0.0 == .brute && $0.1 > 0 }
              && Zombies.mix(wave: 5).contains { $0.0 == .lurker && $0.1 > 0 } && !Zombies.mix(wave: 4).contains { $0.0 == .lurker && $0.1 > 0 })

        // A night played out by bots.
        let dt: Float = 1 / 60
        var breatherSeenAt: Float?
        var holdSamples = 0, holdFar = 0
        var cameBack = false, deadMidWave = Set<Int>()
        var seenLeft = false
        var lastWave = 0
        while r.time < 900 && z.wave < 6 && z.phase != .over {
            game.update(dt: dt, playerCmd: nil)
            if z.phase == .breather && z.wave == 0 { breatherSeenAt = r.time }
            if z.phase == .wave {
                if z.left > 0 { seenLeft = true }
                for s in squad where !s.alive { deadMidWave.insert(s.id) }
                // Where the bots are in a wave: round the lodge, not off in the trees.
                if Int(r.time * 60) % 30 == 0 {
                    for s in squad where s.alive && !s.kit.downed {
                        holdSamples += 1
                        if length(float2(s.pos.x - z.camp.x, s.pos.z - z.camp.z)) > 30 { holdFar += 1 }
                    }
                }
            }
            if z.wave != lastWave {
                lastWave = z.wave
            }
            if z.phase == .breather && z.wave > 0 && !deadMidWave.isEmpty {
                cameBack = cameBack || deadMidWave.contains { id in game.soldiers[id].alive }
            }
        }
        for line in z.log { print("  " + line) }
        let waves = z.waveTimes
        check("the first wave waits for the breather", (breatherSeenAt ?? 0) > Zombies.firstBreather - 1, String(format: "%.0f s", breatherSeenAt ?? 0))
        check("waves come and are put down, one after another", waves.count >= 3, "\(waves.count) waves over by \(Int(r.time)) s")
        check("each bigger than the last", zip(waves, waves.dropFirst()).allSatisfy { $1.total > $0.total }, waves.map { "\($0.total)" }.joined(separator: ", "))
        let stats = z.statsWave.sorted { $0.key < $1.key }
        for (w, st) in stats {
            print(String(format: "  wave %d: fastest %.1f m/s, toughest %.0f, hardest swipe %.0f, cleverest %.2f, kinds %@", w, st.speed, st.health, st.claw, st.smarts,
                         st.kinds.sorted().map { ZombieKind(rawValue: $0)!.name }.joined(separator: " ")))
        }
        if let first = z.statsWave[1], let later = z.statsWave[Swift.max(1, z.wave - 1)], z.wave >= 3 {
            let rotterHealth1 = ZombieKind.rotter.health * Zombies.healthScale(wave: 1), rotterHealthN = ZombieKind.rotter.health * Zombies.healthScale(wave: z.wave - 1)
            check("later waves' dead are faster, tougher, harder-hitting and cleverer than the first's",
                  later.speed > first.speed && rotterHealthN > rotterHealth1 && later.claw > first.claw && later.smarts > first.smarts + 0.1,
                  String(format: "speed %.1f to %.1f, swipe %.0f to %.0f, smarts %.2f to %.2f", first.speed, later.speed, first.claw, later.claw, first.smarts, later.smarts))
        } else {
            check("the night gets far enough to compare the waves", false, "wave \(z.wave)")
        }
        check("from the third wave on, runners among them", z.wave < 3 || (z.statsWave[3]?.kinds.contains(ZombieKind.runner.rawValue) ?? false)
              || (z.statsWave[4]?.kinds.contains(ZombieKind.runner.rawValue) ?? false))
        check("the cleverer ones come round the side and keep to the grid round what's in the way", z.statsFlanked > 0 && z.statsPaths > 0,
              "\(z.statsFlanked) flanked, \(z.statsPaths) paths searched")
        check("the dead claw at the squad", z.statsSwipes > 0, "\(z.statsSwipes) swipes")
        check("the squad's bots put the dead down", z.statsBotKills > 10, "\(z.statsBotKills) by bots, \(z.killed) in all")
        check("and are paid for it", squad.contains { $0.money > 1000 }, squad.map { "\($0.money)" }.joined(separator: " "))
        check("the bots hold round the lodge in a wave", holdSamples > 50 && holdFar * 5 < holdSamples, "\(holdFar) of \(holdSamples) samples more than 30 m out")
        check("the dead left this wave are counted", seenLeft)
        check("the dead never outnumber the most allowed at once", pool.filter(\.alive).count <= Zombies.cap(wave: Swift.max(z.wave, 1), squad: 15))
        if !deadMidWave.isEmpty { check("those who fall in a wave come back at the lodge after it", cameBack, "\(deadMidWave.count) fell") }
        check("few of the dead get stuck for good", z.statsUnstuck <= z.killed / 5 + 2, "\(z.statsUnstuck) sent back to the pool of \(z.killed) put down")

        // The end: the squad falls. Disarmed and worn down, so the dead can finish the job.
        if z.phase != .over {
            for s in squad where s.alive {
                s.health = 4
                s.kit.shield = 0
                s.primary = nil
                s.hasSidearm = false
                s.mag = [0, 0, 0]
                s.reserve = [0, 0, 0]
                s.kit.ammo = s.kit.ammo.map { _ in 0 }
            }
        }
        let endBy = r.time + 400
        while r.time < endBy && z.phase != .over {
            if z.phase == .breather { z.timer = Swift.min(z.timer, 0.5) }
            for s in squad where s.alive && !s.kit.downed && s.health > 4 { s.health = 4 }
            game.update(dt: dt, playerCmd: nil)
        }
        check("the night ends when the whole squad is down", z.phase == .over && r.phase == .ended && game.matchOver && squad.allSatisfy { !$0.alive },
              "\(z.phase), \(squad.filter(\.alive).count) still in")
        check("and says how far they got", game.banner == "THE DEAD TOOK THE NIGHT" && game.bannerSub.contains("\(z.killed)"), game.bannerSub)
        check("nobody is called the winner", r.winnerSquad == nil && squad.allSatisfy { $0.kit.placement >= 1 })
        print(failures == 0 ? "ALL ZOMBIE CHECKS PASSED" : "\(failures) FAILED")
        return failures == 0
    }
}
