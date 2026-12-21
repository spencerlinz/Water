import Foundation
import Metal
import simd

/// `--killstreak-test`: Mech Killstreak without a window, on big Austin open (`MechKillstreak.swift`). The map and the
/// mode; everyone in the mech they picked at the start, squads spread over the city, no ring and nothing to pick up;
/// the opening holding everyone still while a pick swaps the mech; a buy station's shop from the cockpit (mech things
/// only); a wreck killing its pilot, paying and counting to the squad's streak; someone back beside a squadmate; a
/// squad wiped out back together, away from the rest, its streak at 0; what was bought coming back with them; nobody
/// climbing out; the snapshot's part for it there and back; the win at 20; and bots left to it hunting each other down.
/// Saves nothing of the player's.
enum KillstreakTest {
    static func run() -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { failures += 1 }
        }

        // The map and the mode.
        check("Mech Killstreak is big Austin's own entry, ninth on the wire, the maps before it where they were",
              MapID.austinKillstreak.kind == .mechKillstreak && MapID.allCases.firstIndex(of: .austinKillstreak) == 9
                && MapID.allCases.firstIndex(of: .timberfallNight) == 8 && MapID.allCases.firstIndex(of: .austin) == 5)
        check("it is a royale kind, with mechs and no people of the map's own",
              GameKind.mechKillstreak.isRoyale && RoyaleRules.of(.austinKillstreak).mechs && RoyaleRules.of(.austinKillstreak).npcGroups == 0)
        var master = GameMaster()
        var picked = Set<GameKind>()
        for _ in 0..<300 {
            let plan = master.next(playerTeam: .attackers)
            master.begin(plan)
            picked.insert(plan.kind)
        }
        check("the game master never picks it: it is chosen from the menu", !picked.contains(.mechKillstreak))
        var asked = MatchSettings()
        asked.killstreakSquads = 99
        asked.killstreakMech = 9
        if let data = try? JSONEncoder().encode(asked), let back = try? JSONDecoder().decode(MatchSettings.self, from: data) {
            check("settings keep the squads and the mech in range", back.killstreakSquads == Killstreak.squadsRange.upperBound
                  && back.killstreakMech == Killstreak.kinds.count - 1, "\(back.killstreakSquads) squads, mech \(back.killstreakMech)")
        } else {
            check("settings with Mech Killstreak's decode", false)
        }

        // Four squads of three, the player picking GABRIEL.
        let map = GameMap(id: .austinKillstreak)
        let game = Game(map: map)
        game.settings.killstreakMech = Killstreak.index(of: .cleric)
        let t0 = Date()
        game.setupRoyale(player: CharacterRoster.fallback, size: 3, players: 12, seed: 31, skill: 0.7)
        guard let r = game.royale, let k = r.killstreak, let me = game.player else {
            check("a Mech Killstreak match is set up", false)
            return false
        }
        print(String(format: "set up in %.1f s", Date().timeIntervalSince(t0)))
        check("it is on at once, with no hexes, no ring and nothing on the ground",
              game.killstreakMode && r.phase == .live && r.hexes == nil && r.zombies == nil && r.loot.isEmpty && r.radius >= 10_000 && r.damage == 0,
              "\(r.loot.count) loot, ring \(Int(r.radius))")
        check("places to come in at, all over the city", k.spawns.count > 100, "\(k.spawns.count)")
        let people = game.soldiers.filter { !$0.npc }
        check("twelve, in four squads", people.count == 12 && r.squadCount == 4 && !game.soldiers.contains { $0.npc })
        check("everyone in a mech of their own, standing", people.allSatisfy { s in
            s.alive && game.mech(piloting: s).map { $0.landed && $0.owner == s.id && $0.squad == s.squad && !$0.wrecked } == true
        })
        check("the player in the one they picked", game.mech(piloting: me)?.kind == .cleric, "\(game.mech(piloting: me)?.spec.name ?? "none")")
        check("the bots in all sorts", Set(people.compactMap { game.mech(piloting: $0)?.kind }).count >= 3)
        func centre(_ squad: Int) -> float2 {
            let ms = people.filter { $0.squad == squad }.compactMap { game.mech(piloting: $0) }
            return ms.reduce(float2.zero) { $0 + float2($1.pos.x, $1.pos.z) } / Float(Swift.max(ms.count, 1))
        }
        var closest: Float = .infinity
        for a in 0..<4 { for b in (a + 1)..<4 { closest = Swift.min(closest, length(centre(a) - centre(b))) } }
        var farthest: Float = 0
        for a in 0..<4 { farthest = Swift.max(farthest, length(centre(a) - (float2(r.layout.playable.min.x, r.layout.playable.min.z) + float2(r.layout.playable.max.x, r.layout.playable.max.z)) * 0.5)) }
        check("squads start far apart", closest > 250, "\(Int(closest)) m between the closest two")
        check("but not out at the corners: within reach of the middle", farthest <= Killstreak.startReach(squads: 4) + 40 && closest < 900,
              "the furthest \(Int(farthest)) m from the middle, within \(Int(Killstreak.startReach(squads: 4))) m")
        let together = (0..<4).allSatisfy { sq in
            people.filter { $0.squad == sq }.allSatisfy { length(float2($0.pos.x, $0.pos.z) - centre(sq)) < 40 }
        }
        check("and each squad together", together)

        // The opening: nobody moves, whatever they press; a pick swaps the mech at once.
        let dt: Float = 1 / 60
        var push = UserCmd(yaw: me.yaw, pitch: 0)
        push.forward = 1
        push.sprint = true
        push.fire = true
        push.firePressed = true
        let before = game.mech(piloting: me)!.pos
        for _ in 0..<60 { game.update(dt: dt, playerCmd: push) }
        check("the opening holds everyone still", length(game.mech(piloting: me)!.pos - before) < 0.3 && k.opening > 0,
              String(format: "moved %.2f m, %.1f s to go", length(game.mech(piloting: me)!.pos - before), k.opening))
        let mechsBefore = game.mechs.count
        check("a pick in the opening swaps the mech for one of that kind where it stood",
              game.buy(Killstreak.pickCode + Killstreak.index(of: .phasm)) && game.mech(piloting: me)?.kind == .phasm
                && game.mechs.count == mechsBefore && length(game.mech(piloting: me)!.pos - before) < 25 && k.picks[me.id] == .phasm)
        check("the player can pick while it lasts", game.killstreakChoosing(me))
        while k.opening > 0 { game.update(dt: dt, playerCmd: UserCmd(yaw: me.yaw, pitch: 0)) }
        check("and not once it's over and they're in", !game.killstreakChoosing(me))
        // Each way in turn for most of a second (one of them may be into a wall beside where they came in).
        var ways: [Float] = []
        for turn in 0..<4 {
            var go = UserCmd(yaw: me.yaw + Float(turn) * .pi / 2, pitch: 0)
            go.forward = 1
            let from = game.mech(piloting: me)!.pos
            for _ in 0..<45 { game.update(dt: dt, playerCmd: go) }
            ways.append(length(game.mech(piloting: me)!.pos - from))
        }
        check("then they can move", (ways.max() ?? 0) > 3, ways.map { String(format: "%.1f", $0) }.joined(separator: " / ") + " m")

        // Nobody climbs out.
        var out = UserCmd(yaw: me.yaw, pitch: 0)
        out.use = true
        for i in 0..<30 {
            out.use = i % 2 == 0
            game.update(dt: dt, playerCmd: out)
        }
        check("Use never climbs out", me.mechID != nil && me.alive)

        // A buy station from the cockpit: mech things only.
        let myMech = game.mech(piloting: me)!
        if let st = r.stations.first {
            let spot = float3(st.pos.x + 10, game.mechGround(float3(st.pos.x + 10, st.pos.y + 3, st.pos.z)), st.pos.z)
            myMech.pos = spot
            me.pos = spot
            let rows = game.royaleShop(for: me)
            check("in a mech by a station, its shop can be used from the cockpit", game.royaleCanBuy(me) && game.canBuy(me))
            check("the shop has only what is for the mech: its battery and its upgrades",
                  rows.contains { $0.item == .mechBattery } && !rows.contains { [.mech, .anvil, .sylvara, .cleric, .phasm, .medpack, .antiMechSuit].contains($0.item) },
                  rows.map(\.name).joined(separator: ", "))
            myMech.health = myMech.maxHealth * 0.5
            me.money = 20_000
            let had = me.money
            check("its battery can be bought from the cockpit", game.buy(RoyaleShopItem.mechBattery.rawValue) && myMech.health >= myMech.maxHealth - 1 && me.money < had)
            if let row = game.royaleShop(for: me).first(where: { $0.item != .mechBattery && $0.available }) {
                check("an upgrade too: \(row.name)", game.buy(row.code))
            }
            check("and nobody else's mech", !game.buy(RoyaleShopItem.anvil.rawValue))
            let far = float3(spot.x + 200, spot.y, spot.z)
            myMech.pos = far
            me.pos = far
            check("away from a station, no shop (Reload vents, as ever)", !game.canBuy(me) || r.stations.contains { length($0.pos - far) < 30 })
        } else {
            check("the map has buy stations", false)
        }
        let boughtFeatures = myMech.features

        // A wreck: its pilot dies, the wrecker is paid, the squad's streak goes up; the pilot out while their squad stands.
        func foe(of squad: Int, not: Int? = nil) -> Soldier? {
            people.first { $0.squad != squad && $0.squad != not && $0.alive && game.mech(piloting: $0) != nil }
        }
        guard let v = foe(of: me.squad), let vm = game.mech(piloting: v) else {
            check("an enemy in a mech", false)
            return false
        }
        // Money well under the cap, for everyone in the player's squad: the pay is what it should be to the dollar.
        let myMates = people.filter { $0.squad == me.squad && $0 !== me }
        for s in [me] + myMates { s.money = 1000 }
        me.streak = 0
        // Damage done to an enemy's mech counts as damage done (the end screen's, and online the client's), only what
        // came off it; a squadmate's doesn't.
        let dealtBefore = me.matchDamage
        game.damageMech(vm, 500, by: me, at: vm.pos + float3(0, vm.spec.hipHeight, 0), field: true)
        let dealt = me.matchDamage - dealtBefore
        if let mate = myMates.first, let mm = game.mech(piloting: mate) {
            let hp = mm.health
            game.damageMech(mm, 100, by: me, at: mm.pos + float3(0, mm.spec.hipHeight, 0), field: true)
            mm.health = hp
        }
        check("damage done to an enemy's mech counts toward the match, a squadmate's not", abs(dealt - 500) < 0.01 && abs(me.matchDamage - dealtBefore - 500) < 0.01,
              String(format: "%.0f to the enemy counted, %.0f in all", dealt, me.matchDamage - dealtBefore))
        let leftOnIt = vm.health
        game.damageMech(vm, leftOnIt + 50_000, by: me, at: vm.pos + float3(0, vm.spec.hipHeight, 0), field: true)
        check("and a blow that wrecks one counts what it had left, not the overkill", abs(me.matchDamage - dealtBefore - 500 - leftOnIt) < 1 && vm.health <= 0,
              String(format: "%.0f counted for %.0f left", me.matchDamage - dealtBefore - 500, leftOnIt))
        game.wreckMech(vm, by: me)
        check("a wreck kills its pilot", !v.alive && v.mechID == nil)
        check("pays the one who did it the squad's $1000 and their own $1000", me.money == 1000 + Killstreak.squadPay + Killstreak.wreckerPay(streak: 1)
              && Killstreak.wreckerPay(streak: 1) == 1000, "$\(me.money - 1000)")
        check("and each of their squad $1000", myMates.allSatisfy { $0.money == 1000 + Killstreak.squadPay }, myMates.map { "$\($0.money - 1000)" }.joined(separator: " "))
        check("and counts to their squad's streak", k.streak(of: me.squad) == 1 && k.best[me.squad] == 1)
        let vMates = people.filter { $0.squad == v.squad && $0 !== v && $0.alive }
        check("the dead stay out, with no clock, while their squad still stands", !v.alive && k.back[v.id] == nil && !k.regrouping.contains(v.squad)
              && !vMates.isEmpty)
        var waited: Float = 0
        while waited < 12 && vMates.contains(where: { $0.alive }) {
            game.update(dt: dt, playerCmd: nil)
            waited += dt
        }
        check("and are still out 12 s later", !v.alive && game.mech(piloting: v) == nil && k.back[v.id] == nil,
              String(format: "%.1f s, %d of the squad standing", waited, vMates.filter(\.alive).count))

        // The rest of that squad wrecked: the squad wiped out, and all back together, the one already out with them,
        // away from everyone, the streak at 0.
        let wipedSquad = v.squad
        k.streak[wipedSquad] = 7
        k.best[wipedSquad] = 7
        let squadMechs = people.filter { $0.squad == wipedSquad }.compactMap { game.mech(piloting: $0) }
        let moneyBefore = me.money, streakBefore = me.streak
        for m in squadMechs { game.wreckMech(m, by: me) }
        let owed = (1...squadMechs.count).reduce(0) { $0 + Killstreak.squadPay + Killstreak.wreckerPay(streak: streakBefore + $1) }
        check("each kill in a row pays the wrecker $100 more than the last", me.streak == streakBefore + squadMechs.count && me.money == moneyBefore + owed
              && Killstreak.wreckerPay(streak: 2) == 1100 && Killstreak.wreckerPay(streak: 4) == 1300,
              "\(me.streak) in a row, +$\(me.money - moneyBefore) of $\(owed)")
        check("wiped out: the streak is back to 0, the best kept", k.streak(of: wipedSquad) == 0 && k.best[wipedSquad] == 7 && k.wipes[wipedSquad] == 1)
        check("they all wait together", k.regrouping.contains(wipedSquad)
              && people.filter { $0.squad == wipedSquad }.allSatisfy { abs((k.back[$0.id] ?? 0) - Killstreak.wipeRespawnTime) < 0.01 })
        check("and the wreckers' streak went up by each", k.streak(of: me.squad) == 1 + squadMechs.count)
        waited = 0
        while people.contains(where: { $0.squad == wipedSquad && !$0.alive }) && waited < Killstreak.wipeRespawnTime + 1 {
            game.update(dt: dt, playerCmd: nil)
            waited += dt
        }
        let wiped = people.filter { $0.squad == wipedSquad }
        let wc = wiped.reduce(float2.zero) { $0 + float2($1.pos.x, $1.pos.z) } / Float(Swift.max(wiped.count, 1))
        check("all back after the longer wait", wiped.allSatisfy { $0.alive && game.mech(piloting: $0) != nil } && !k.regrouping.contains(wipedSquad),
              String(format: "%.1f s", waited))
        check("together", wiped.allSatisfy { length(float2($0.pos.x, $0.pos.z) - wc) < 60 })
        let nearestFoe = game.mechs.filter { !$0.wrecked && $0.squad != wipedSquad }.map { length(float2($0.pos.x, $0.pos.z) - wc) }.min() ?? 0
        check("away from the rest", nearestFoe > 120, "\(Int(nearestFoe)) m from the nearest enemy")

        // The player wrecked: back in with what they bought for that kind.
        if let them = foe(of: me.squad), let mine = game.mech(piloting: me) {
            let money = me.money
            game.wreckMech(mine, by: them)
            check("the player dies with their mech, keeping their money", !me.alive && me.money == money)
            check("and can pick again while they're out", game.killstreakChoosing(me))
            let myMates = people.filter { $0.squad == me.squad && $0 !== me }
            check("out with no clock while their squad stands", k.back[me.id] == nil && myMates.contains { $0.alive })
            // The rest of the player's squad wrecked: the streak gone, and a clock for all of them.
            let myStreak = k.streak(of: me.squad)
            for m in myMates.compactMap({ game.mech(piloting: $0) }) { game.wreckMech(m, by: them) }
            check("the last of the squad down: the streak back to 0, all back in 10 s", myStreak > 0 && k.streak(of: me.squad) == 0
                  && myMates.allSatisfy { !$0.alive } && abs((k.back[me.id] ?? 0) - Killstreak.wipeRespawnTime) < 0.01,
                  "a streak of \(myStreak) to \(k.streak(of: me.squad))")
            waited = 0
            while !me.alive && waited < Killstreak.wipeRespawnTime + 1 {
                game.update(dt: dt, playerCmd: nil)
                waited += dt
            }
            let again = game.mech(piloting: me)
            check("their run of kills starts again", me.streak == 0)
            check("back in the same kind with what they bought for it", me.alive && again?.kind == .phasm && again.map { $0.features.isSuperset(of: boughtFeatures) } == true,
                  "\(again?.features.rawValue ?? 0) of \(boughtFeatures.rawValue)")
        }

        // GABRIEL's dome bought, then its pilot out and back in one: the dome comes back with them, ready to go up again.
        // Another kind they never bought for comes with none of it; GABRIEL again, the dome is still theirs.
        func comeBack(in kind: Mech.Kind) -> Mech? {
            guard k.winner == nil, let them = foe(of: me.squad) else { return nil }
            if let mine = game.mech(piloting: me) { game.wreckMech(mine, by: them) }
            game.buy(Killstreak.pickCode + Killstreak.index(of: kind))
            for s in people where s.squad == me.squad { if let m = game.mech(piloting: s) { game.wreckMech(m, by: them) } }
            // (So many times over that those wrecks, and the bots' own, would win it for them.)
            k.streak[them.squad] = 0
            var t: Float = 0
            while !me.alive && t < Killstreak.wipeRespawnTime + 1 {
                game.update(dt: dt, playerCmd: nil)
                t += dt
            }
            return game.mech(piloting: me)
        }
        if let st = r.stations.first, let g = comeBack(in: .cleric) {
            check("GABRIEL, never bought for: no dome yet", g.kind == .cleric && !g.features.contains(.bubble))
            let spot = float3(st.pos.x + 10, game.mechGround(float3(st.pos.x + 10, st.pos.y + 3, st.pos.z)), st.pos.z)
            g.pos = spot
            me.pos = spot
            me.money = 20_000
            check("GABRIEL's dome bought at a station", game.buy(RoyaleShopItem.clericBubble.rawValue) && g.features.contains(.bubble))
            // Used before it goes down: cooling.
            game.raiseBubble(g)
            g.bubbleT = 0
            g.bubbleCool = Mech.bubbleCooldown
            if let again = comeBack(in: .cleric) {
                check("its pilot out and back in a GABRIEL: the dome with it", again.kind == .cleric && again.features.contains(.bubble),
                      "\(again.spec.name), features \(again.features.rawValue)")
                check("ready to go up again", again.bubbleT <= 0 && again.bubbleCool <= 0, String(format: "cooling %.0f s", again.bubbleCool))
                game.raiseBubble(again)
                check("and up it goes", again.bubbleT > 0)
            } else {
                check("back in a GABRIEL", false)
            }
            if let other = comeBack(in: .anvil) {
                let fresh = Mech(id: -1, owner: me.id, squad: me.squad, at: other.pos, yaw: 0, kind: .anvil).features
                check("back in an ANVIL instead, never bought for: none of its upgrades, nor the dome",
                      other.kind == .anvil && other.features == fresh, "features \(other.features.rawValue), new \(fresh.rawValue)")
            } else {
                check("back in an ANVIL", false)
            }
            if let back = comeBack(in: .cleric) {
                check("GABRIEL again: the dome still theirs", back.kind == .cleric && back.features.contains(.bubble))
            } else {
                check("back in a GABRIEL again", false)
            }
        } else {
            check("a station, and the player back in a GABRIEL", false)
        }

        // Marks, buying while out, buying a squadmate back, and the tidemark (`MechMarks.swift`).
        func fairPlay() { for i in k.streak.indices where i != me.squad { k.streak[i] = Swift.min(k.streak[i], 2) } }
        fairPlay()
        if let g = comeBack(in: .cleric), let st = r.stations.first {
            let spot = float3(st.pos.x + 10, game.mechGround(float3(st.pos.x + 10, st.pos.y + 3, st.pos.z)), st.pos.z)
            func goToStation() { g.pos = spot; g.vel = .zero; me.pos = spot }
            goToStation()
            // Two marks more of the spear, then no more to buy of it.
            me.money = 50_000
            let spear = RoyaleShopItem.clericSpear.rawValue
            let first = game.royaleShop(for: me).first { $0.code == spear }
            let two = game.buy(spear), paidTwo = 50_000 - me.money
            let second = game.royaleShop(for: me).first { $0.code == spear }
            let three = game.buy(spear), paidThree = 50_000 - paidTwo - me.money
            check("GABRIEL's spear goes up a mark, then another, each at its price, and no further",
                  two && three && g.mark(.cannon) == 3 && paidTwo == first?.price && paidThree == second?.price && paidThree > paidTwo
                    && !game.buy(spear) && !game.royaleShop(for: me).contains { $0.code == spear },
                  "\(first?.name ?? "-") $\(paidTwo), \(second?.name ?? "-") $\(paidThree)")
            // Its armour: what the mark adds comes full.
            let hpBefore = g.health, topBefore = g.maxHealth
            check("more armor, at once", game.buy(RoyaleShopItem.clericArmor.rawValue) && g.maxHealth == topBefore * 1.25 && g.health >= hpBefore + topBefore * 0.25 - 1,
                  "\(Int(topBefore)) to \(Int(g.maxHealth))")

            // A squadmate down, bought back at the station while the squad stands.
            if let mate = people.first(where: { $0.squad == me.squad && $0 !== me && $0.alive }), let mm = game.mech(piloting: mate), let them = foe(of: me.squad) {
                k.streak[me.squad] = 9
                game.wreckMech(mm, by: them)
                goToStation()
                me.money = Killstreak.buyBackPrice - 1
                let row = game.royaleShop(for: me).first { $0.item == .buyBack }
                check("a squadmate down is for sale at the station, for $\(Killstreak.buyBackPrice)", row?.price == Killstreak.buyBackPrice && row?.available == true
                      && row.map { !game.buy($0.code) } == true && !mate.alive, row?.name ?? "no row")
                me.money = Killstreak.buyBackPrice + 5
                let bought = row.map { game.buy($0.code) } ?? false
                let theirs = game.mech(piloting: mate)
                check("bought: back in at once, in their mech, by the station, the streak going on",
                      bought && mate.alive && theirs?.kind == k.picks[mate.id] && theirs.map { length(float2($0.pos.x - st.pos.x, $0.pos.z - st.pos.z)) < 80 } == true
                        && me.money == 5 && k.streak(of: me.squad) == 9,
                      "\(theirs.map { String(format: "%.0f m from it", length(float2($0.pos.x - st.pos.x, $0.pos.z - st.pos.z))) } ?? "no mech"), streak \(k.streak(of: me.squad))")
                check("and nobody else to buy back", !game.royaleShop(for: me).contains { $0.item == .buyBack })
            } else {
                check("a squadmate to buy back", false)
            }

            // Out, with the squad standing: upgrades from anywhere, for the kind they've picked.
            if let mine = game.mech(piloting: me), let them = foe(of: me.squad) {
                fairPlay()
                game.wreckMech(mine, by: them)
                me.money = 30_000
                check("out, the shop is open from anywhere, with only upgrades in it", !me.alive && game.canBuy(me)
                      && game.royaleShop(for: me).allSatisfy { $0.item.mechFeature != nil } && !game.royaleShop(for: me).isEmpty,
                      game.royaleShop(for: me).map(\.name).joined(separator: ", "))
                check("for the mech they went down in, marks and all", game.shopMech(me)?.kind == .cleric && game.shopMech(me)?.mark(.cannon) == 3)
                game.buy(Killstreak.pickCode + Killstreak.index(of: .sylvara))
                let had = me.money
                let rifle = game.royaleShop(for: me).first { $0.item == .sylvaraRifle }
                let got = game.buy(RoyaleShopItem.sylvaraRifle.rawValue) && game.buy(RoyaleShopItem.sylvaraWings.rawValue)
                check("another kind picked, its own upgrades bought while out", got && me.money < had && rifle?.name == "SYLVARA RIFLE MK II"
                      && game.shopMech(me)?.kind == .sylvara && game.shopMech(me)?.mark(.cannon) == 2 && !me.alive,
                      "\(rifle?.name ?? "-"), $\(had - me.money)")
                check("but not the other kind's, nor a squadmate", !game.buy(RoyaleShopItem.clericArmor.rawValue))
                if let back = comeBack(in: .sylvara) {
                    check("and it comes back in with them", back.kind == .sylvara && back.mark(.cannon) == 2 && back.mark(.boost) == 2 && back.mark(.armor) == 1
                          && back.chargeTime < Mech.chargeTime && back.flightTime == 10,
                          String(format: "rifle mk %d, charges in %.2f s; wings mk %d, %.0f s", back.mark(.cannon), back.chargeTime, back.mark(.boost), back.flightTime))
                }
                check("back in, no shop away from a station", !game.canBuy(me) || r.stations.contains { length($0.pos - me.pos) < 30 })
            }
        } else {
            check("the player back in a GABRIEL, by a station", false)
        }

        // The tidemark: at fifteen, and not before; the life after the next wipe-out, and no longer.
        fairPlay()
        k.streak[me.squad] = Killstreak.tidemark - 2
        game.creditKillstreak(me.squad)
        check("a streak of \(Killstreak.tidemark - 1) is owed nothing", !k.marked.contains(me.squad))
        game.creditKillstreak(me.squad)
        check("a streak of \(Killstreak.tidemark) is: the tidemark, and they're told", k.marked.contains(me.squad) && !k.riding.contains(me.squad)
              && game.royaleNotice?.title == "TIDEMARK", "\"\(game.royaleNotice?.title ?? "-")\"")
        check("their mechs no better yet", people.filter { $0.squad == me.squad }.compactMap { game.mech(piloting: $0) }.allSatisfy { !$0.tide })
        if let g = comeBack(in: .cleric) {
            let mates = people.filter { $0.squad == me.squad }.compactMap { game.mech(piloting: $0) }
            check("wiped out, the whole squad comes back on the tide", g.tide && mates.count == 3 && mates.allSatisfy(\.tide)
                  && k.riding.contains(me.squad) && !k.marked.contains(me.squad) && k.streak(of: me.squad) == 0)
            check("every upgrade a mark higher: Mk III to Mk IV, Mk II to III", g.mark(.cannon) == 4 && g.mark(.armor) == 3 && g.maxHealth == Mech.Spec.cleric.maxHealth * 1.5
                  && g.health == g.maxHealth, "spear mk \(g.mark(.cannon)), armor mk \(g.mark(.armor)): \(Int(g.maxHealth))")
            check("and the bubble", g.mark(.bubble) == 2 && g.bubbleHold == 30000, "\(g.bubbleHold)")
            check("what was bought is no more than it was", g.marks.of(.cannon) == 3 && g.features == k.bought[me.id]?[.cleric]?.features.union(Mech.startingFeatures(.cleric)))
            check("they're told so", game.royaleNotice?.title == "BACK IN ON THE TIDE", "\"\(game.royaleNotice?.title ?? "-")\"")
            fairPlay()
            if let next = comeBack(in: .anvil) {
                check("the life after that, off it again", !next.tide && !k.riding.contains(me.squad))
            }
        } else {
            check("the player's squad back on the tide", false)
        }
        // Never bought: lent at Mk I. In a kind nothing has been bought for.
        k.bought[me.id]?[.standard] = nil
        k.marked.insert(me.squad)
        fairPlay()
        if let m = comeBack(in: .standard) {
            check("what was never bought is lent: every upgrade it has", m.tide && Mech.tracks(.standard).allSatisfy { m.has($0.feature) }
                  && !m.features.contains(.rockets) && m.maxHealth == Mech.Spec.standard.maxHealth)
        }
        fairPlay()
        // For the wire below: a squad at the tidemark, one on the tide, and someone out with things bought.
        k.marked.insert(0)
        k.riding = [me.squad]
        if let mine = game.mech(piloting: me), let them = foe(of: me.squad) { game.wreckMech(mine, by: them) }
        k.bought[me.id, default: [:]][k.picks[me.id] ?? .standard] = Mech.Loadout(features: [.cannon, .rockets], marks: Mech.Marks(raw: 0x0214))

        // The snapshot's part for it, there and back.
        game.creditKillstreak(wipedSquad)
        let net = game.killstreakNet(k)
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
        let decoded = all.killstreak ?? KillstreakNet()
        check("its snapshot part comes back the same, after the rest of the royale's", all.killstreak == net && whole.killstreak == net && rd.ok
              && all.zombies == nil && all.hex == nil)
        let other = KillstreakState(squads: 4)
        game.applyKillstreakNet(decoded, other)
        check("and gives a client the same streaks and picks", other.streak == k.streak && other.best == k.best
              && people.allSatisfy { other.picks[$0.id] == k.picks[$0.id] })
        check("and each one's damage done, to the ten", me.matchDamage > 500 && net.damage.count == people.count
              && zip(people, net.damage).allSatisfy { s, d in abs(Float(d) * 10 - s.matchDamage) <= 5 },
              String(format: "the player's %.0f sent as %d tens", me.matchDamage, net.damage.first.map(Int.init) ?? -1))
        check("and who is on the tide, or will be, and what those out have bought", other.marked == k.marked && other.riding == k.riding && !net.kits.isEmpty
              && other.bought[me.id]?[k.picks[me.id] ?? .standard] == k.bought[me.id]?[k.picks[me.id] ?? .standard], "\(net.kits.count) out with something bought")

        // The win at the goal.
        k.streak[me.squad] = Killstreak.goal - 1
        if let last = foe(of: me.squad), let lm = game.mech(piloting: last) {
            game.wreckMech(lm, by: me)
        }
        check("a streak of \(Killstreak.goal) wins", k.winner == me.squad && r.winnerSquad == me.squad && game.matchOver && r.phase == .ended,
              "\(game.banner), the streaks \(k.streak)")
        check("the winners first", people.filter { $0.squad == me.squad }.allSatisfy { $0.kit.placement == 1 })
        check("nobody can pick once it is won", !game.killstreakChoosing(me))

        // Bots left to it: they go after each other's mechs, wreck them, and come back.
        let botGame = Game(map: map)
        botGame.playerAutopilot = true
        botGame.setupRoyale(player: CharacterRoster.fallback, size: 2, players: 8, seed: 5, skill: 0.75)
        guard let br = botGame.royale, let bk = br.killstreak else {
            check("a bots' match is set up", false)
            return false
        }
        let start = Date()
        var simT: Float = 0
        var closestEver: Float = .infinity
        func spread() -> Float {
            var d: Float = .infinity
            for a in botGame.mechs where !a.wrecked {
                for b in botGame.mechs where !b.wrecked && b.squad != a.squad { d = Swift.min(d, length(float2(a.pos.x - b.pos.x, a.pos.z - b.pos.z))) }
            }
            return d
        }
        let firstSpread = spread()
        // Who comes back, and whether any did while a squadmate still stood.
        var wasAlive = Dictionary(uniqueKeysWithValues: botGame.soldiers.map { ($0.id, $0.alive) })
        var comebacks = 0, early = 0
        while simT < 240 && bk.best.max() ?? 0 < 2 && Date().timeIntervalSince(start) < 240 {
            let standing = Set(botGame.soldiers.filter { $0.alive && !$0.npc }.map(\.squad))
            botGame.update(dt: dt, playerCmd: nil)
            simT += dt
            if Int(simT * 60) % 60 == 0 { closestEver = Swift.min(closestEver, spread()) }
            for s in botGame.soldiers where !s.npc {
                if s.alive && wasAlive[s.id] == false {
                    comebacks += 1
                    if standing.contains(s.squad) { early += 1 }
                }
                wasAlive[s.id] = s.alive
            }
        }
        let deaths = botGame.soldiers.reduce(0) { $0 + $1.deaths }
        print(String(format: "bots: %.0f s played in %.0f s, streaks %@, %d deaths", simT, Date().timeIntervalSince(start),
                     bk.streak.map(String.init).joined(separator: " "), deaths))
        check("the bots close in on each other", closestEver < firstSpread * 0.5, "\(Int(firstSpread)) m to \(Int(closestEver)) m")
        check("and wreck each other's mechs", deaths > 0 && (bk.best.max() ?? 0) > 0)
        // Everyone is in, or out while a squadmate stands, or on the clock to come back with their squad.
        let people2 = botGame.soldiers.filter { !$0.npc }
        check("and those wrecked wait for their squad, or come back with it", deaths == 0 || people2.allSatisfy { s in
            s.alive || bk.back[s.id] != nil || people2.contains { $0.squad == s.squad && $0.alive }
        })
        check("and none comes back while a squadmate stands, but those bought back", early == br.statsBought[.buyBack] ?? 0,
              "\(comebacks) back, \(early) of them early, \(br.statsBought[.buyBack] ?? 0) bought back")
        let spent = br.statsBought.filter { $0.key.mechFeature != nil }.values.reduce(0, +)
        check("and they buy upgrades", spent > 0 || comebacks == 0, "\(spent) bought")
        for line in k.log + bk.log { print("  \(line)") }
        print(failures == 0 ? "killstreak test: all passed" : "killstreak test: \(failures) failed")
        return failures == 0
    }
}

extension KillstreakTest {
    /// `--killstreak-soak [minutes]`: a Mech Killstreak bot match on Austin, drawn every frame without a window, for
    /// finding what grows over a match. Every 10 s of play it prints the memory the process uses, what is broken in
    /// the city, the world stream's own counts and its slowest `prepare` since the last line. Saves nothing.
    static func soak(minutes: Float) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else {
            print("no Metal device")
            return
        }
        func footprintMB() -> Int {
            var info = task_vm_info_data_t()
            var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
            let kr = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
            }
            return kr == KERN_SUCCESS ? Int(info.phys_footprint / 1_048_576) : -1
        }
        let map = GameMap(id: .austinKillstreak)
        let items = MapBuilder.buildGeometry(map: map, renderer: renderer)
        let game = Game(map: map)
        game.playerAutopilot = true
        game.setupRoyale(player: CharacterRoster.fallback, size: 3, players: 18, seed: 7, skill: 0.75)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: items)
        let frame = RenderFrame()
        let dt: Float = 1 / 60
        var t: Float = 0, next: Float = 0, worstPrepare = 0.0
        var frames = 0
        let started = Date()
        print("soak: \(minutes) min of Mech Killstreak, 18 bots, drawn every frame at 960x540")
        print("  play   wall  memMB  holes shapes meshVerts fallen heapVerts revision solids  stream(MB built evicted) worstPrepareMs wreckedMechs")
        while t <= minutes * 60 {
            autoreleasepool {
                game.update(dt: dt, playerCmd: nil)
                presenter.buildFrame(frame, dt: dt)
                renderer.ui.begin(size: float2(960, 540))
                if let cb = renderer.render(frame: frame, width: 960, height: 540) {
                    cb.commit()
                    cb.waitUntilCompleted()
                }
            }
            frames += 1
            worstPrepare = Swift.max(worstPrepare, renderer.worldStream?.stats.prepareMs ?? 0)
            if t >= next {
                next += 10
                let d = game.world.damage.current
                let meshVerts = d.meshes.reduce(0) { $0 + $1.vertices.count }
                let heapVerts = d.fallen.values.reduce(0) { $0 + $1.heap.vertices.count }
                let st = renderer.worldStream?.stats
                print(String(format: "  %4.0fs %5.0fs %6d  %5d %6d %9d %6d %9d %8d %6d  %6d %5d %7d  %8.1f %4d", t, Date().timeIntervalSince(started), footprintMB(),
                             d.holes.count, d.shapes.count, meshVerts, d.fallen.count, heapVerts, d.revision, game.world.solids.count,
                             (st?.bytes ?? 0) / 1_048_576, st?.built ?? 0, st?.evicted ?? 0, worstPrepare, game.mechs.filter(\.wrecked).count))
                fflush(stdout)
                worstPrepare = 0
            }
            t += dt
        }
        print(String(format: "soak done: %d frames in %.0f s", frames, Date().timeIntervalSince(started)))
    }
}
