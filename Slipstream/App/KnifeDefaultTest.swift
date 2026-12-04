import Foundation
import simd

/// Part of `--melee-test`: the knife as everyone's own weapon, and the chat cheats. A team match starts everyone with
/// only the knife, which the trigger cuts with; the P9 is bought for $200 and drawn at once; bots buy one; the dead
/// start the next round with the knife again. A royale lands everyone with only the knife, and the fallen leave their P9.
/// `!god` keeps someone alive with their money full, and `!all` puts one of every gun down round them.
enum KnifeDefaultTest {
    static func run(_ report: (String, Bool, String) -> Void) {
        func check(_ name: String, _ ok: Bool, _ detail: String = "") { report(name, ok, detail) }
        let dt: Float = 1 / 60

        // A team match ---------------------------------------------------------------------------------
        let map = GameMap(id: .saltline)
        let g = Game(map: map)
        var settings = MatchSettings()
        settings.setBotCount(3, team: .attackers)
        settings.setBotCount(3, team: .defenders)
        g.settings = settings
        g.setupTeams(player: CharacterRoster.fallback, name: "Knifer")
        g.startMatch()
        let p = g.player!
        check("a team match starts you with only the knife, in hand", p.knifeOnly && p.knifeInHand && p.mag == [0, 0, 0] && p.reserve == [0, 0, 0],
              "primary \(String(describing: p.primary)), sidearm \(p.hasSidearm)")
        let bots = g.soldiers.filter { $0 !== p }
        check("the bots buy a pistol with their first $800", bots.allSatisfy { $0.hasSidearm && $0.mag[1] > 0 },
              bots.map { "\($0.hasSidearm ? WeaponDef.def($0.sidearm).name : "knife") $\($0.money)" }.joined(separator: ", "))

        // Buying the P9.
        let zone = p.team == .attackers ? map.attackerBuy : map.defenderBuy
        p.pos = (zone.min + zone.max) * 0.5
        p.money = Game.startingMoney
        check("the P9 is for sale, for $200", g.canBuy(p) && g.buy(10, for: p) && p.money == Game.startingMoney - 200,
              "can buy \(g.canBuy(p)), $\(p.money)")
        check("and it is in hand at once, loaded", p.hasSidearm && p.sidearm == .pistol && p.slot == 1 && !p.knifeInHand && p.mag[1] == 12 && p.reserve[1] > 0)
        check("one is enough", !g.buy(10, for: p) && p.money == Game.startingMoney - 200)

        // The trigger cuts with the knife when it is all there is.
        p.hasSidearm = false
        p.mag = [0, 0, 0]
        p.reserve = [0, 0, 0]
        g.phase = .live
        g.timeLeft = Game.roundTime
        // Everyone else stands still.
        g.directedCommand = { s in s === p ? nil : UserCmd(yaw: s.yaw, pitch: s.pitch) }
        let shots = g.statsShots
        var fire = UserCmd(yaw: p.yaw, pitch: p.pitch)
        fire.fire = true
        fire.firePressed = true
        g.update(dt: dt, playerCmd: fire)
        check("with only the knife the trigger cuts, and fires nothing", p.knifeOut && g.statsShots == shots)
        var slashes = 1
        var last = p.melee.t
        for _ in 0..<Int(1.5 / dt) {
            g.update(dt: dt, playerCmd: fire)
            if p.melee.t < last { slashes += 1 }
            last = p.melee.t
        }
        check("held, it keeps cutting", slashes >= 3 && g.statsShots == shots, "\(slashes) slashes in 1.5 s")
        var scope = UserCmd(yaw: p.yaw, pitch: p.pitch)
        scope.scopeToggle = true
        for _ in 0..<40 { g.update(dt: dt, playerCmd: UserCmd(yaw: p.yaw, pitch: p.pitch)) }
        g.update(dt: dt, playerCmd: scope)
        check("there are no sights to raise", !p.scoped)
        g.directedCommand = nil

        // Dead, the next round starts with the knife again; alive, they keep what they had.
        let survivor = bots.first { $0.team == p.team }!
        survivor.alive = true
        survivor.give(.smg)
        p.alive = false
        g.startRound()
        check("the dead start the next round with only the knife", p.knifeOnly && p.knifeInHand)
        check("the living keep their guns", survivor.primary == .smg && survivor.hasSidearm)

        // The cheats, in a team match.
        p.alive = true
        p.health = 100
        g.phase = .live
        check("!god and !all are what chat reads as cheats", Cheat.parse(" !GOD ") == .god && Cheat.parse("!all") == .all && Cheat.parse("god") == nil)
        let said = g.runCheat(.god, for: p)
        check("!god turns god mode on", p.god && p.money == Game.godMoney && said.contains("on"), said)
        let enemy = g.soldiers.first { $0.team != p.team }!
        for _ in 0..<20 { g.applyDamage(p, from: enemy, weapon: WeaponDef.def(.marksman), zone: 0, distance: 2, dir: float3(1, 0, 0)) }
        g.knifeDamage(p, from: enemy, at: p.chest)
        g.kill(p, by: enemy, weapon: "test", headshot: false)
        g.update(dt: dt, playerCmd: UserCmd(yaw: p.yaw, pitch: p.pitch))
        check("in god mode nothing kills you", p.alive && p.health == 100)
        p.money = 3
        g.update(dt: dt, playerCmd: UserCmd(yaw: p.yaw, pitch: p.pitch))
        check("and the money doesn't run out", p.money == Game.godMoney)
        g.runCheat(.god, for: p)
        check("typed again, it goes off", !p.god)
        g.worldWeapons.removeAll()
        g.runCheat(.all, for: p)
        let kinds = Set(g.worldWeapons.map(\.kind))
        check("!all puts one of every gun down round you", kinds == Set(Game.cheatGuns) && g.worldWeapons.count == Game.cheatGuns.count
              && g.worldWeapons.allSatisfy { length(float2($0.pos.x - p.pos.x, $0.pos.z - p.pos.z)) < 2.5 },
              "\(g.worldWeapons.count) of \(Game.cheatGuns.count)")

        // A royale -----------------------------------------------------------------------------------
        let rmap = GameMap(id: .timberfall)
        if rmap.royale == nil { rmap.royale = RoyaleSim.makeTestLayout(rmap) }
        let rg = Game(map: rmap)
        rg.playerAutopilot = true
        rg.setupRoyale(player: CharacterRoster.fallback, squads: 2, size: 2, seed: 5)
        guard let r = rg.royale else {
            check("royale: set up", false, "")
            return
        }
        rg.startRoyale()
        check("royale: everyone lands with only the knife", rg.soldiers.filter { !$0.npc }.allSatisfy { $0.knifeOnly && $0.mag == [0, 0, 0] })
        let pistolsLying = r.loot.filter { $0.type == .gun && $0.gun == .pistol }.count
        let eagles = r.loot.filter { $0.type == .gun && $0.gun == .heavyPistol }.count
        check("royale: there are pistols to find, more than Desert Eagles", pistolsLying > 0 && pistolsLying >= eagles, "\(pistolsLying) P9s, \(eagles) Desert Eagles")
        // Someone who found a P9 leaves it when they fall.
        r.phase = .live
        let a = rg.soldiers.first { $0.squad == 0 }!
        let b = rg.soldiers.first { $0.squad == 1 }!
        for s in rg.soldiers { s.kit.aboard = false; s.brain = nil }
        b.equip(.pistol, mag: 12, reserve: 0)
        let before = r.loot.count
        rg.kill(b, by: a, weapon: "test", headshot: false)
        check("royale: the fallen leave their P9", r.loot[before...].contains { $0.type == .gun && $0.gun == .pistol })
        let lootBefore = r.loot.count
        rg.runCheat(.all, for: a)
        let added = r.loot[lootBefore...]
        check("royale: !all puts every gun down, with every kind of ammunition",
              Set(added.filter { $0.type == .gun }.map(\.gun)) == Set(Game.cheatGuns)
              && [LootType.lightAmmo, .heavyAmmo, .marksmanAmmo, .rockets].allSatisfy { t in added.contains { $0.type == t } },
              "\(added.count) items")
        rg.runCheat(.god, for: a)
        for _ in 0..<10 { rg.applyDamage(a, from: b, weapon: WeaponDef.def(.marksman), zone: 0, distance: 2, dir: float3(1, 0, 0)) }
        check("royale: in god mode you aren't even knocked down", a.alive && !a.kit.downed)
    }
}
