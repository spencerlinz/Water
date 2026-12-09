import Foundation
import Metal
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
        // (Mech Killstreak's Austin came after it, and is last now.)
        check("its code on the wire is after every map before it, and stays where it was", MapID.allCases.firstIndex(of: .timberfallNight) == 8)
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
        check("everyone in the squad starts in the lodge's yard with only a pistol, in hand", squad.allSatisfy {
            length(float2($0.pos.x - z.camp.x, $0.pos.z - z.camp.z)) < 9 && $0.primary == nil && $0.hasSidearm && $0.sidearm == .pistol && $0.slot == 1
                && $0.mag[1] == WeaponDef.pistol.magazine && !$0.kit.aboard
        }, squad.map { "\($0.primary.map { "\($0)" } ?? "-")/\($0.slot)" }.joined(separator: " "))
        check("no ship and no ring", r.phase == .live && r.stages.isEmpty && r.radius > 10_000)
        check("no guns lie about, only supplies: guns come from the dead", !r.loot.contains { $0.type == .gun } && r.loot.count > 40,
              "\(r.loot.filter { $0.type == .gun }.count) guns in \(r.loot.count) loot")

        // What the dead leave, by how good they are (`Zombies.drops`).
        func share(_ g: Float, _ pick: (ZombieDrop) -> Bool) -> Float {
            let w = Zombies.dropWeights(grade: g)
            return w.filter { pick($0.drop) }.reduce(0) { $0 + $1.weight } / w.reduce(0) { $0 + $1.weight }
        }
        func top(_ g: Float) -> [ZombieDrop] { Zombies.dropWeights(grade: g).sorted { $0.weight > $1.weight }.map(\.drop) }
        let longGuns: Set<WeaponKind> = [.smg, .rifle, .carbine, .marksman, .fal, .machineGun, .fifty]
        func isLong(_ d: ZombieDrop) -> Bool { if case let .gun(k) = d { return longGuns.contains(k) } else { return false } }
        let basics: Set<ZombieDrop> = [.gun(.heavyPistol), .cell, .patch, .rounds]
        check("the first rotters are the lowest grade, brutes tough as they come, and elite later in the night",
              Zombies.grade(.rotter, wave: 1) == 0 && Zombies.grade(.runner, wave: 3) < 0.5 && Zombies.grade(.brute, wave: 4) >= 1
                && Zombies.grade(.brute, wave: 7) >= 1.5 && Zombies.grade(.brute, wave: 11) == 2 && Zombies.grade(.rotter, wave: 6) < 1,
              ZombieKind.allCases.map { k in "\(k.name) " + [1, 4, 8, 12].map { String(format: "%.1f", Zombies.grade(k, wave: $0)) }.joined(separator: "/") }.joined(separator: ", "))
        let grades: [Float] = [0, 0.5, 1, 1.5, 2]
        check("anything can come from any of them", grades.allSatisfy { g in Zombies.dropWeights(grade: g).allSatisfy { $0.weight > 0 } }
                && abs(Zombies.drops.reduce(0) { $0 + $1.common } - 100) < 0.01 && abs(Zombies.drops.reduce(0) { $0 + $1.tough } - 100) < 0.01
                && abs(Zombies.drops.reduce(0) { $0 + $1.elite } - 100) < 0.01)
        check("the first leave mostly Desert Eagles, shield cells, patch kits and rounds", share(0) { basics.contains($0) } >= 0.75,
              String(format: "%.0f%%", 100 * share(0) { basics.contains($0) }))
        check("the tough, AKs and M4s above all", Set(top(1).prefix(2)) == [.gun(.rifle), .gun(.carbine)] && share(1) { $0 == .gun(.rifle) || $0 == .gun(.carbine) } >= 0.35,
              String(format: "%.0f%%", 100 * share(1) { $0 == .gun(.rifle) || $0 == .gun(.carbine) }))
        let big: (ZombieDrop) -> Bool = { $0 == .gun(.machineGun) || $0 == .gun(.fifty) || $0 == .gun(.fal) || $0 == .gun(.marksman) }
        check("the elite, machine guns above all, then .50 cals, and the big rifles", top(2).first == .gun(.machineGun)
                && top(2).dropFirst().first == .gun(.fifty) && share(2, big) >= 0.45,
              String(format: "%.0f%%", 100 * share(2, big)))
        check("the better they are, the more often they leave something, and the likelier a long gun",
              zip(grades, grades.dropFirst()).allSatisfy { Zombies.dropChance(grade: $0) < Zombies.dropChance(grade: $1) && share($0, isLong) < share($1, isLong) }
                && Zombies.dropChance(grade: 2) == 1,
              grades.map { String(format: "%.0f%%/%.0f%%", 100 * Zombies.dropChance(grade: $0), 100 * share($0, isLong)) }.joined(separator: " "))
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

        // What the dead leave as they are put down (`zombieDown`), four hundred at a time, on that other night: the first
        // rotters, brutes as they first come, and brutes late in the night.
        func sample(_ kind: ZombieKind, wave: Int) -> (rate: Float, drops: [LootItem], boxed: Bool) {
            guard let or = other.royale, let oz = or.zombies, let v = other.soldiers.first(where: { $0.zombie?.kind == kind }) else { return (0, [], false) }
            oz.wave = wave
            v.pos = oz.camp + float3(12, 0, 0)
            var drops: [LootItem] = [], boxed = true
            for _ in 0..<400 {
                let before = or.loot.count
                other.zombieDown(v, by: nil)
                guard or.loot.count > before else { continue }
                let d = or.loot[before]
                drops.append(d)
                // A gun comes with a box of its rounds, but for the .50, loaded with its own, as it comes.
                if d.type == .gun && d.gun.ownRounds {
                    if or.loot.count != before + 1 || FiftyCal.rounds(fromLoot: d.count) != (WeaponDef.fifty.magazine, WeaponDef.fifty.reserve) { boxed = false }
                } else if d.type == .gun && (or.loot.count != before + 2 || or.loot[before + 1].type != AmmoType.of(d.gun).loot) { boxed = false }
            }
            return (Float(drops.count) / 400, drops, boxed)
        }
        func part(_ list: [LootItem], _ pick: (LootItem) -> Bool) -> Float { list.isEmpty ? 0 : Float(list.filter(pick).count) / Float(list.count) }
        func gunCount(_ list: [LootItem]) -> [(WeaponKind, Int)] {
            Dictionary(grouping: list.filter { $0.type == .gun }, by: \.gun).map { ($0.key, $0.value.count) }.sorted { $0.1 > $1.1 }
        }
        func tallyLoot(_ s: (rate: Float, drops: [LootItem], boxed: Bool)) -> String {
            String(format: "%.0f%% leave something: ", 100 * s.rate) + Dictionary(grouping: s.drops) { $0.type == .gun ? WeaponDef.all[$0.gun.rawValue].name : $0.type.name }
                .map { ($0.key, $0.value.count) }.sorted { $0.1 > $1.1 }.map { "\($0.0) \($0.1)" }.joined(separator: ", ")
        }
        let isAmmo: (LootItem) -> Bool = { [.lightAmmo, .heavyAmmo, .marksmanAmmo].contains($0.type) }
        let longKinds: Set<WeaponKind> = [.smg, .rifle, .carbine, .marksman, .fal, .machineGun, .fifty]
        let firstRotters = sample(.rotter, wave: 1)
        check("the first rotters leave something two times in five, mostly Desert Eagles, shield cells, patch kits and rounds",
              firstRotters.rate > 0.3 && firstRotters.rate < 0.5
                && part(firstRotters.drops) { ($0.type == .gun && $0.gun == .heavyPistol) || $0.type == .cell || $0.type == .patch || isAmmo($0) } >= 0.7
                && firstRotters.drops.contains { $0.type == .gun && longKinds.contains($0.gun) },
              tallyLoot(firstRotters))
        let newBrutes = sample(.brute, wave: 4)
        check("brutes as they come leave something most times, AKs and M4s above all",
              newBrutes.rate > 0.7 && Set(gunCount(newBrutes.drops).prefix(2).map(\.0)) == [.rifle, .carbine]
                && part(newBrutes.drops) { $0.type == .gun && ($0.gun == .rifle || $0.gun == .carbine) } >= 0.25,
              tallyLoot(newBrutes))
        let eliteBrutes = sample(.brute, wave: 11)
        check("brutes late in the night always do, machine guns above all, .50 cals next, and long guns most of the time",
              eliteBrutes.rate == 1 && gunCount(eliteBrutes.drops).first?.0 == .machineGun
                && part(eliteBrutes.drops) { $0.type == .gun && $0.gun == .machineGun } >= 0.15
                && part(eliteBrutes.drops) { $0.type == .gun && $0.gun == .fifty } >= 0.07
                && part(eliteBrutes.drops) { $0.type == .gun && longKinds.contains($0.gun) } >= 0.55,
              tallyLoot(eliteBrutes))
        check("every gun the dead leave comes with a box of its rounds (a .50 loaded with its own)", firstRotters.boxed && newBrutes.boxed && eliteBrutes.boxed)
        bagged(other, check)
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
        // What the night sounds like where the player is (`ZombieNoise.swift`).
        var heard: [String: Int] = [:]
        var mostArmed = 0
        // What the radio says (`zombieTell`).
        var radio: [AnnouncerLine] = []
        game.onSound = { e in
            switch e {
            case let .announce(line): radio.append(line)
            case let .zombie(cry, _, _, _): heard["\(cry)", default: 0] += 1
            case .zombieStep: heard["step", default: 0] += 1
            case .zombieClaw: heard["claw", default: 0] += 1
            case let .zombieWave(start): heard[start ? "horn" : "cleared", default: 0] += 1
            default: break
            }
        }
        while r.time < 900 && z.wave < 6 && z.phase != .over {
            game.update(dt: dt, playerCmd: nil)
            mostArmed = Swift.max(mostArmed, squad.filter { $0.alive && $0.primary != nil }.count)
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
        print("  \(z.statsClimbs) leaps at walls in the night")
        check("the cleverer ones come round the side and keep to the grid round what's in the way", z.statsFlanked > 0 && z.statsPaths > 0,
              "\(z.statsFlanked) flanked, \(z.statsPaths) paths searched")
        // A full squad of bots often holds them off altogether in the first waves: the swipes are counted to the end.
        let swipesInWaves = z.statsSwipes
        check("the squad's bots put the dead down", z.statsBotKills > 10, "\(z.statsBotKills) by bots, \(z.killed) in all")
        check("and are paid for it", squad.contains { $0.money > 1000 }, squad.map { "\($0.money)" }.joined(separator: " "))
        check("the bots hold round the lodge in a wave", holdSamples > 50 && holdFar * 5 < holdSamples, "\(holdFar) of \(holdSamples) samples more than 30 m out")
        check("the dead left this wave are counted", seenLeft)
        check("the dead never outnumber the most allowed at once", pool.filter(\.alive).count <= Zombies.cap(wave: Swift.max(z.wave, 1), squad: 15))
        if !deadMidWave.isEmpty { check("those who fall in a wave come back at the lodge after it", cameBack, "\(deadMidWave.count) fell") }
        let wavesDone = z.phase == .breather ? z.wave : z.wave - 1
        check("the dead are heard coming: groans, footfalls, snarls as they swipe, and their last breath",
              (heard["groan"] ?? 0) > 20 && (heard["step"] ?? 0) > 50 && (heard["death"] ?? 0) > 10
                && (heard["snarl"] ?? 0) * 2 >= z.statsSwipes && (z.statsSwipes == 0 || (heard["snarl"] ?? 0) > 0),
              heard.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
        let lowDrops = z.statsDrops.filter { $0.grade < 0.5 }
        let lowBasics = lowDrops.filter { basics.contains($0.drop) }.count
        func tally(_ list: [(grade: Float, drop: ZombieDrop)]) -> String {
            Dictionary(grouping: list) { d -> String in if case let .gun(k) = d.drop { return WeaponDef.all[k.rawValue].name } else { return "\(d.drop)" } }
                .map { ($0.key, $0.value.count) }.sorted { $0.1 > $1.1 }.map { "\($0.0) \($0.1)" }.joined(separator: ", ")
        }
        check("in the night, the first of the dead leave mostly Desert Eagles, cells, patches and rounds", lowDrops.count > 20 && lowBasics * 2 > lowDrops.count,
              "\(lowDrops.count) things from the first grade, \(z.statsDrops.count) in all from \(z.killed) put down: \(tally(lowDrops)); from the tough: \(tally(z.statsDrops.filter { $0.grade >= 1 }))")
        // With none lying about at the start, every gun on the ground came from the dead or the fallen.
        let takenGuns = r.loot.filter { $0.type == .gun && $0.taken }.count
        check("and the squad takes up the guns they leave", takenGuns >= 3 && mostArmed >= 5,
              "\(takenGuns) of \(r.loot.filter { $0.type == .gun }.count) guns on the ground taken; at most \(mostArmed) of the squad with a long gun")
        check("a horn as each wave comes, and a sign each one is put down", heard["horn"] == z.wave && heard["cleared"] == wavesDone,
              "\(heard["horn"] ?? 0) horns in \(z.wave) waves, \(heard["cleared"] ?? 0) cleared of \(wavesDone)")
        var called: [AnnouncerLine] = [.nightFalls]
        for w in 1...Swift.max(1, z.wave) {
            called.append(w == 3 ? .runners : w == 4 ? .brutes : w == 5 ? .lurkers : w % 5 == 0 ? .bruteLeads : .waveComing)
            if w <= wavesDone { called.append(.waveCleared) }
        }
        check("the radio calls the night: the dark coming, each wave and who is new in it, each put down",
              radio == called && z.wave >= 5, radio.map(\.rawValue).joined(separator: ", "))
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
        check("the dead claw at the squad", z.statsSwipes > 0, "\(swipesInWaves) swipes in the waves, \(z.statsSwipes) by the end")
        check("their claws are heard landing", z.statsClaws > 0 && (heard["claw"] ?? 0) * 2 >= z.statsClaws, "\(heard["claw"] ?? 0) heard of \(z.statsClaws) that landed")
        game.onSound = nil

        // The best night, for the main menu: people only, never the squad's bots.
        let people = game.zombiePeople(lobby: ["Somebody not here"])
        check("the night's people are the player, not the squad's bots", people == [game.player!.name] && squad.count == 15, people.joined(separator: ", "))
        let bot = squad.first { !$0.isPlayer }!
        let withFriend = game.zombiePeople(lobby: [bot.name])
        check("and anyone in it by a name from the lobby (how a client knows them)", withFriend == [game.player!.name, bot.name], withFriend.joined(separator: ", "))
        if let night = ZombieRecord(z, people: people) {
            check("the record is the waves lived through and the dead put down", night.waves == Swift.max(0, z.wave - 1) && night.killed == z.killed
                  && night.squad == 15 && night.names == people, "\(night.waves) waves, \(night.killed)")
            var fewer = night, sameFewerDead = night, sameMoreDead = night
            fewer.waves -= 1
            sameFewerDead.killed -= 1
            sameMoreDead.killed += 1
            check("a night beats the best for more waves, or as many and more of the dead", night.beats(nil) && night.beats(fewer) && night.beats(sameFewerDead)
                  && !night.beats(sameMoreDead) && !night.beats(night) && !fewer.beats(night))
            let suite = "zombie-test-\(UUID().uuidString)"
            if let d = UserDefaults(suiteName: suite) {
                night.save(d)
                let back = ZombieRecord.load(d)
                d.removePersistentDomain(forName: suite)
                check("the best night is kept", back?.waves == night.waves && back?.killed == night.killed && back?.names == night.names)
            }
        } else {
            check("the night makes a record", false)
        }
        z.phase = .breather
        check("left in a breather, every wave so far counts", ZombieRecord(z, people: people)?.waves == z.wave)
        z.phase = .over
        check("a night with nobody to name makes no record", ZombieRecord(z, people: []) == nil)
        climbing(check)
        print(failures == 0 ? "ALL ZOMBIE CHECKS PASSED" : "\(failures) FAILED")
        return failures == 0
    }

    /// What the dead leave goes in the inventory (`Inventory.swift`) like anything found: heals, frags and rounds left
    /// lying when walked over and taken with Use, a gun into its slot and its box of rounds into the spaces to feed it, and
    /// a .50 loaded with its own.
    private static func bagged(_ g: Game, _ check: (String, Bool, String) -> Void) {
        guard let r = g.royale, let z = r.zombies, let p = g.player, g.isHuman(p),
              let v = g.soldiers.first(where: { $0.zombie?.kind == .brute }) else {
            check("what the dead leave goes in the bag", false, "no player or brute")
            return
        }
        // Late brutes leave everything there is; what isn't wanted is cleared away.
        for i in r.loot.indices { r.loot[i].taken = true }
        z.wave = 11
        p.alive = true
        p.kit = RoyaleKit()
        p.primary = nil
        var spot = 0
        func leave(_ want: (LootItem) -> Bool) -> Range<Int>? {
            for _ in 0..<3000 {
                v.pos = z.camp + float3(12, 0, 4 + Float(spot) * 3.5)
                let before = r.loot.count
                g.zombieDown(v, by: nil)
                guard r.loot.count > before else { continue }
                if want(r.loot[before]) {
                    spot += 1
                    return before..<r.loot.count
                }
                for i in before..<r.loot.count { r.loot[i].taken = true }
            }
            return nil
        }
        // Standing a step short of it, looking at it, as Use wants.
        func look(at i: Int) {
            let at = r.loot[i].pos
            p.pos = float3(at.x - 0.9, at.y - 0.05, at.z)
            p.kit.dropped = []
            let to = normalize(at + float3(0, 0.15, 0) - p.eye)
            p.pitch = asin(to.y)
            p.yaw = atan2(-to.x, -to.z)
        }
        func walkOver(_ i: Int) {
            p.pos = r.loot[i].pos - float3(0, 0.05, 0)
            p.kit.dropped = []
            g.royaleAfter(p, before: p.reserve)
        }
        var notes: [String] = []
        // Heals and frags: left lying when walked over, and taken into the spaces with Use.
        var walked = true
        for t in [LootType.patch, .cell, .medpack, .battery, .frag] {
            guard let at = leave({ $0.type == t }), let b = BagItem(t) else {
                walked = false
                notes.append("no \(t.name) left")
                continue
            }
            let i = at.lowerBound, n = r.loot[i].count, had = p.kit.bag.count(b)
            // (Only it to point at: what else the brute left is cleared away.)
            for j in at where j != i { r.loot[j].taken = true }
            walkOver(i)
            let stayed = !r.loot[i].taken && p.kit.bag.count(b) == had
            look(at: i)
            let ok = stayed && g.royaleUse(p) && r.loot[i].taken && p.kit.bag.count(b) == had + n
            if !ok { walked = false }
            notes.append("\(t.name) \(n): \(ok ? "in" : stayed ? "left, \(p.kit.bag.count(b)) carried" : "walked up")")
        }
        check("the heals and frags the dead leave stay down when walked over, and go in the bag with Use", walked && p.kit.bag.stacks.count == 5,
              notes.joined(separator: ", "))
        // Rounds: left by walking over, taken with Use.
        notes = []
        var used = true
        for t in [LootType.lightAmmo, .heavyAmmo, .marksmanAmmo] {
            guard let at = leave({ $0.type == t }), let b = BagItem(t) else {
                used = false
                notes.append("no \(t.name) left")
                continue
            }
            let i = at.lowerBound, n = r.loot[i].count
            walkOver(i)
            let stayed = !r.loot[i].taken
            look(at: i)
            let took = g.royaleUse(p) && r.loot[i].taken && p.kit.bag.count(b) == n
            if !(stayed && took) { used = false }
            notes.append("\(t.name) \(n): \(stayed ? "" : "walked up, ")\(took ? "taken with Use" : "not taken with Use")")
        }
        check("and their rounds are taken with Use", used, notes.joined(separator: ", "))
        // A long gun into the main slot, its box into the spaces, and the two together make the gun's reserve.
        p.kit = RoyaleKit()
        if let at = leave({ $0.type == .gun && !$0.gun.ownRounds && Soldier.slot(for: $0.gun) == 0 }), at.count == 2 {
            let gun = r.loot[at.lowerBound].gun, a = AmmoType.of(gun)
            look(at: at.lowerBound)
            let tookGun = g.royaleUse(p) && p.primary == gun
            look(at: at.lowerBound + 1)
            let tookBox = g.royaleUse(p) && r.loot[at.lowerBound + 1].taken
            var cmd = UserCmd()
            _ = g.royaleBefore(p, cmd: &cmd, dt: 0)
            check("a gun they leave goes in its slot, and its box of rounds in the bag to feed it",
                  tookGun && tookBox && p.kit.bag.count(a.item) == a.perBox && p.reserve[0] == a.perBox
                    && p.mag[0] == WeaponDef.def(gun).magazine,
                  "\(WeaponDef.def(gun).name): \(tookGun ? "in hand" : "not taken"), box \(tookBox ? "taken" : "left"), \(p.mag[0]) in it, \(p.reserve[0]) to carry")
        } else {
            check("a gun they leave goes in its slot, and its box of rounds in the bag to feed it", false, "no long gun left")
        }
        // The .50: loaded with its own, nothing in the bag.
        p.primary = nil
        p.kit = RoyaleKit()
        if let at = leave({ $0.type == .gun && $0.gun == .fifty }) {
            look(at: at.lowerBound)
            let took = g.royaleUse(p) && p.primary == .fifty
            check("and a .50 is taken loaded, needing nothing from the bag",
                  took && at.count == 1 && p.mag[0] == WeaponDef.fifty.magazine && p.reserve[0] == WeaponDef.fifty.reserve && p.kit.bag.stacks.isEmpty,
                  "\(took ? "in hand" : "not taken"), \(p.mag[0]) in it, \(p.reserve[0]) more")
        } else {
            check("and a .50 is taken loaded, needing nothing from the bag", false, "no .50 left")
        }
    }

    /// The dead leap twice a soldier's height, and climb: someone up on a roof, a woodpile or a rock near the lodge is
    /// no safer. One of the dead sent in at the foot of the wall below them gets up to them.
    private static func climbing(_ check: (String, Bool, String) -> Void) {
        // With the props' collision as the game has it (`MapBuilder.addPropColliders`): the cabins' pitched roofs and
        // their eaves, the rocks.
        let map = GameMap(id: .timberfallNight)
        if let device = MTLCreateSystemDefaultDevice() {
            let textures = TextureLibrary(device: device)
            textures.geometryOnly = true
            MapBuilder.addPropColliders(map: map, models: ModelLibrary(device: device, textures: textures))
        }
        check("the props collide as in the game, roofs and all", map.propCollidersAdded, "")
        let game = Game(map: map)
        game.playerAutopilot = true
        game.setupRoyale(player: CharacterRoster.fallback, size: 1, players: 1, seed: 23, skill: 0.7)
        guard let r = game.royale, let z = r.zombies, let me = game.player else { return check("a night to climb in", false, "") }
        let dt: Float = 1 / 60
        z.wave = 3
        var hold = true
        game.directedCommand = { s in s === me && hold ? UserCmd(yaw: s.yaw, pitch: 0) : nil }
        guard game.sendInZombie(z, r), let dead = game.soldiers.first(where: { $0.zombie != nil && $0.alive }) else {
            return check("one of the dead to climb with", false, "")
        }
        func run(_ seconds: Float, until done: () -> Bool = { false }) -> Float {
            var t: Float = 0
            while t < seconds && !done() {
                z.phase = .breather
                z.timer = 999
                game.update(dt: dt, playerCmd: nil)
                t += dt
            }
            return t
        }
        func put(_ s: Soldier, _ p: float3, facing to: float3) {
            s.pos = p
            s.vel = .zero
            s.onGround = true
            s.motion = Motion()
            s.yaw = atan2(-(to.x - p.x), -(to.z - p.z))
        }
        // How high it leaps on open ground, beside a soldier's jump: the player far off, out of its way.
        let open = z.camp + float3(0, 0, 40)
        let ground = float3(open.x, game.world.groundHeight(at: open + float3(0, 30, 0)), open.z)
        put(me, ground + float3(0, 0, 60), facing: ground)
        put(dead, ground, facing: ground + float3(1, 0, 0))
        dead.zombieMind = ZombieMind()
        hold = true
        var leapCmd = true
        let brain = game.directedCommand
        game.directedCommand = { s in
            if s === dead {
                var c = UserCmd(yaw: s.yaw, pitch: 0)
                c.jump = leapCmd
                leapCmd = false
                return c
            }
            return brain?(s)
        }
        var top: Float = 0
        _ = run(1.2) {
            top = Swift.max(top, dead.pos.y - ground.y)
            return false
        }
        check("the dead leap twice as high as a soldier", abs(top - 2 * Body.jumpHeight) < 0.25, String(format: "%.2f m (a soldier's is %.1f)", top, Body.jumpHeight))
        game.directedCommand = brain

        let spots = climbSpots(game, near: z.camp, out: 2.5)
        var reached = 0
        var notes: [String] = []
        let climbsBefore = z.statsClimbs
        for spot in spots {
            put(me, spot.top + float3(0, 0.01, 0), facing: spot.foot)
            put(dead, spot.foot + float3(0, 0.01, 0), facing: spot.top)
            dead.alive = true
            dead.health = 500
            var m = ZombieMind()
            m.target = me.id
            m.retargetT = 5
            dead.zombieMind = m
            let took = run(14) { dead.pos.y > spot.top.y - 0.4 && length(float2(dead.pos.x - me.pos.x, dead.pos.z - me.pos.z)) < 3 }
            let up = took < 14
            if up { reached += 1 }
            notes.append(String(format: "%.1f m %@", spot.rise, up ? String(format: "in %.1f s", took) : String(format: "no (got to %.1f m)", dead.pos.y - spot.foot.y)))
        }
        check("someone up on a roof or a rock is climbed to", spots.count >= 2 && reached * 4 >= spots.count * 3,
              "\(reached) of \(spots.count): " + notes.joined(separator: ", ") + ", \(z.statsClimbs - climbsBefore) leaps")

        // Someone on the very top of a cabin's roof, one of the dead on the ground off one of its walls: up the wall like
        // a spider (`Movement.spiderSlice`), out round the eave and over it, and up the roof to them.
        let roofs = roofSpots(game)
        var onRoof = 0, roundEave = 0, roofNotes: [String] = []
        for spot in roofs {
            put(me, spot.top + float3(0, 0.01, 0), facing: spot.foot)
            me.alive = true
            me.health = 100
            put(dead, spot.foot + float3(0, 0.01, 0), facing: spot.top)
            dead.alive = true
            dead.health = 500
            var m = ZombieMind()
            m.target = me.id
            m.retargetT = 30
            dead.zombieMind = m
            var highest: Float = 0, spidered = false, outMost: Float = 0, clock: Float = 0, firstClimb: Float = -1
            var trace: [String] = []
            let took = run(20) {
                clock += dt
                // Where it was each second, from them, and the foot it was making for: told if it never gets there.
                if Int(clock / dt) % 60 == 0 {
                    let o = dead.pos - me.pos
                    let foot = dead.zombieMind.climbFoot.map { String(format: " for (%.1f, %.1f, %.1f)", $0.x - me.pos.x, $0.y - me.pos.y, $0.z - me.pos.z) } ?? " no foot"
                    trace.append(String(format: "%.0f s (%.1f, %.1f, %.1f) %@", clock, o.x, o.y, o.z, dead.motion.spider ? "spider" : "\(dead.motion.state)") + foot)
                }
                highest = Swift.max(highest, dead.pos.y - spot.foot.y)
                if dead.motion.spider {
                    if !spidered { firstClimb = clock }
                    spidered = true
                    outMost = Swift.max(outMost, dead.motion.spiderOut)
                }
                // Standing up there by them, not hanging off the edge.
                return dead.onGround && !dead.motion.spider && dead.pos.y > spot.top.y - 0.7
                    && length(float2(dead.pos.x - me.pos.x, dead.pos.z - me.pos.z)) < 2.2
            }
            let up = took < 20
            if up { onRoof += 1 }
            if up && spidered && outMost > 0.1 { roundEave += 1 }
            // Not there: where each of them ended, from the foot and the top.
            let away = String(format: ", them %.1f m off the top, it %.1f m across from them, %@", me.pos.y - spot.top.y,
                              length(float2(dead.pos.x - me.pos.x, dead.pos.z - me.pos.z)),
                              dead.motion.spider ? "on the wall" : dead.onGround ? "standing" : "\(dead.motion.state)") + ": " + trace.joined(separator: ", ")
            roofNotes.append(String(format: "%@ %.1f m: %@%@", spot.name, spot.rise, up ? String(format: "in %.1f s", took) : String(format: "no (up %.1f m, ended %.1f m%@)", highest, dead.pos.y - spot.foot.y, away),
                                    spidered ? String(format: ", climbed at %.1f s, out %.1f m", firstClimb, outMost) : ", never climbed"))
        }
        check("someone on top of a cabin's roof: the dead go up the wall like spiders, round the eave and over, to them",
              roofs.count >= 4 && onRoof == roofs.count && roundEave == roofs.count,
              "\(onRoof) of \(roofs.count), \(roundEave) up the wall and round the eave: " + roofNotes.joined(separator: "; "))
    }

    /// The very top of Timberfall's cabins' roofs (`TimberfallMap`), each with a place on the ground off one of its walls,
    /// the middle of a side with room to stand, and how high the top is over it. The lodge and its bunkhouse, the ford
    /// cabin, the ridge cabins and the trapper's.
    static func roofSpots(_ game: Game) -> [(name: String, top: float3, foot: float3, rise: Float)] {
        let cabins: [(String, Float, Float, Float, Float)] = [
            ("lodge", -117, -101, -38, -29), ("bunkhouse", -98, -91, -38, -31), ("ford cabin", -2, 6, 21, 28),
            ("ridge cabin", -48, -40, 46, 53), ("trapper's cabin", 26.5, 34.5, -8, -1), ("north-west cabin", -108, -100, 53, 60),
        ]
        var out: [(name: String, top: float3, foot: float3, rise: Float)] = []
        for (k, (name, x0, x1, z0, z1)) in cabins.enumerated() {
            let c = float3((x0 + x1) * 0.5, 0, (z0 + z1) * 0.5)
            let topY = game.world.groundHeight(at: float3(c.x, 90, c.z))
            // A different side for each, round the four.
            for j in 0..<4 {
                let side = (k + j) % 4
                let (dx, dz): (Float, Float) = [(1, 0), (0, 1), (-1, 0), (0, -1)][side]
                let foot0 = float3(dx > 0 ? x1 + 2.5 : dx < 0 ? x0 - 2.5 : c.x, 0, dz > 0 ? z1 + 2.5 : dz < 0 ? z0 - 2.5 : c.z)
                // On the ground, with sky over it (not under another roof's eave).
                let y = game.world.groundHeight(at: float3(foot0.x, topY + 3, foot0.z))
                let land = game.world.terrain?.height(foot0.x, foot0.z) ?? 0
                let body = AABB(min: float3(foot0.x - 0.4, y + 0.05, foot0.z - 0.4), max: float3(foot0.x + 0.4, topY + 2, foot0.z + 0.4))
                let rise = topY - y
                guard rise > 2.5, rise < 12, y - land < 0.7, !game.world.overlaps(body) else { continue }
                out.append((name, float3(c.x, topY, c.z), float3(foot0.x, y, foot0.z), rise))
                break
            }
        }
        return out
    }

    /// Tops 2 to 4.5 m above the ground beside them, with room to stand, near a place: where each is, the foot of its
    /// wall `out` metres from it on its first open side, and how high it is.
    static func climbSpots(_ game: Game, near: float3, out gap: Float) -> [(top: float3, foot: float3, rise: Float)] {
        var spots: [(top: float3, foot: float3, rise: Float)] = []
        for b in game.world.solids where b.max.x - b.min.x > 1.4 && b.max.z - b.min.z > 1.4 && spots.count < 6 {
            let c = (b.min + b.max) * 0.5
            guard length(float2(c.x - near.x, c.z - near.z)) < 80 else { continue }
            let topY = game.world.groundHeight(at: float3(c.x, b.max.y + 0.4, c.z))
            guard abs(topY - b.max.y) < 0.05 else { continue }
            let stand = AABB(min: float3(c.x - 0.4, topY + 0.05, c.z - 0.4), max: float3(c.x + 0.4, topY + 1.8, c.z + 0.4))
            guard !game.world.overlaps(stand) else { continue }
            var found: (float3, Float)?
            for (dx, dz) in [(-1, 0), (1, 0), (0, -1), (0, 1)] as [(Float, Float)] where found == nil {
                let out = float3(dx < 0 ? b.min.x - gap : dx > 0 ? b.max.x + gap : c.x, 0, dz < 0 ? b.min.z - gap : dz > 0 ? b.max.z + gap : c.z)
                let y = game.world.groundHeight(at: float3(out.x, b.min.y + 0.6, out.z))
                let rise = topY - y
                let body = AABB(min: float3(out.x - 0.4, y + 0.05, out.z - 0.4), max: float3(out.x + 0.4, y + 1.8, out.z + 0.4))
                if rise >= 2, rise <= 4.5, !game.world.overlaps(body) { found = (float3(out.x, y, out.z), rise) }
            }
            if let (foot, rise) = found, !spots.contains(where: { length($0.top - float3(c.x, topY, c.z)) < 6 }) {
                spots.append((float3(c.x, topY, c.z), foot, rise))
            }
        }
        return spots
    }
}
