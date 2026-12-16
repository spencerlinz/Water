import Foundation
import Metal
import simd

/// The shotguns and the gunsmith's attachments (`Shotguns.swift`, `Attachments.swift`), run from `--feature-test` on
/// its own game: the pellets and what they add up to, the pump loaded a shell at a time, buying them, what fits where,
/// the laser's tighter hip fire, the underbarrel launcher and the light, and the royale's shells.
enum ShotgunTest {
    /// `--shotgun-test`: these alone, on their own game.
    static func standalone() -> Bool {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return false }
        let map = GameMap(id: .saltline)
        _ = MapBuilder.buildGeometry(map: map, renderer: renderer)
        let game = Game(map: map)
        game.setupTeams(player: CharacterRoster.fallback, name: "Tester")
        var failures = 0
        run({ name, ok, detail in
            print("\(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { failures += 1 }
        }, game: game)
        print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
        return failures == 0
    }

    static func run(_ report: (String, Bool, String) -> Void, game shared: Game) {
        func check(_ name: String, _ ok: Bool, _ detail: String = "") { report(name, ok, detail) }
        // A game of its own on the same map, whatever the tests before left the shared one doing.
        let game = Game(map: shared.map)
        game.setupTeams(player: CharacterRoster.fallback, name: "Tester")
        let dt: Float = 1 / 60
        let pistol = WeaponDef.pistolShotgun, pump = WeaponDef.pumpShotgun, auto = WeaponDef.autoShotgun

        // What every pellet adds up to.
        let pumpAll = pump.damage * Float(pump.pellets), autoAll = auto.damage * Float(auto.pellets)
        check("the pump does 540 if every pellet lands, the AUTO-12 58% of that, and the HOWDAH holds two",
              abs(pumpAll - 540) < 0.01 && abs(autoAll / pumpAll - 0.583) < 0.01 && pistol.magazine == 2 && pistol.pellets > 1,
              String(format: "%.0f, %.1f, %d", pumpAll, autoAll, pistol.magazine))

        // The pattern: one pellet down the middle, the rest in rings inside the spread, no two the same.
        let ahead = float3(0, 0, -1)
        var seed: UInt64 = 7
        func jitter(_ a: Float, _ b: Float) -> Float {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return a + (b - a) * Float(seed >> 40) / Float(1 << 24)
        }
        let dirs = (0..<pump.pellets).map { pump.pelletDirection(ahead, index: $0, jitter: jitter) }
        let angles = dirs.map { acos(simd_clamp(dot($0, ahead), -1, 1)) }
        let distinct = Set(dirs.map { SIMD3<Int>(Int($0.x * 1e4), Int($0.y * 1e4), Int($0.z * 1e4)) }).count
        check("a pump's ten pellets spread inside its cone, one near the middle and none the same",
              angles.allSatisfy { $0 <= pump.pelletSpread * 1.25 } && angles[0] < pump.pelletSpread * 0.2 && distinct == pump.pellets,
              angles.map { String(format: "%.3f", $0) }.joined(separator: " "))
        check("pellets lose their bite with range down to a tenth, bullets only to 40%",
              Game.rangeScale(pump, distance: 2) > 0.9 && Game.rangeScale(pump, distance: 40) == Shotguns.falloffFloor
              && Game.rangeScale(WeaponDef.rifle, distance: 400) == 0.4)

        // A live round with every bot parked out of the way.
        game.startMatch()
        game.phase = .live
        for s in game.soldiers where !s.isPlayer {
            s.brain = nil
            s.pos = float3(s.team == .attackers ? -40 : 40, 0, 35)
        }
        let p = game.player!
        // Open ground on whatever map this is: nothing overhead or ahead, and level ground four metres on.
        func ground(_ q: float3) -> float3 { float3(q.x, game.world.groundHeight(at: q + float3(0, 2, 0)), q.z) }
        let spot: float3 = {
            for r in stride(from: Float(0), through: 120, by: 6) {
                for k in 0..<max(1, Int(r)) {
                    let a = Float(k) / Float(max(1, Int(r))) * 2 * .pi
                    let q = ground(float3(cos(a) * r, 0, 25 + sin(a) * r))
                    let eye = q + float3(0, Body.standEye, 0)
                    let there = ground(q + float3(0, 0, -4))
                    guard abs(there.y - q.y) < 0.2, game.world.waterLevel(q.x, q.z) == nil,
                          game.world.raycast(origin: eye, dir: viewForward(yaw: 0, pitch: 0.9), maxT: 120) == nil,
                          game.world.lineOfSight(eye, there + float3(0, 1.2, 0)),
                          game.world.lineOfSight(eye, eye + float3(0, 0, -12)) else { continue }
                    return q
                }
            }
            return ground(float3(0, 0, 25))
        }()
        func reset() {
            p.pos = spot
            p.vel = .zero
            p.yaw = 0
            p.pitch = 0
            p.alive = true
            p.health = 100
            p.drawT = 0
            p.reloadT = 0
            p.cooldown = 0
            p.money = 16000
            p.adsT = 0
            p.scoped = false
            p.triggerHeld = false
            p.grenadeInHand = 0
            p.holdingCharge = false
            p.holdingKnife = false
            p.throwT = 0
            p.plantT = 0
            p.hasBomb = false
            p.heat = 0
        }
        func run(_ seconds: Float, _ cmd: UserCmd = UserCmd()) {
            var c = cmd
            c.yaw = p.yaw
            c.pitch = p.pitch
            for _ in 0..<Int(seconds / dt) { game.update(dt: dt, playerCmd: c) }
        }

        // One pump shot at a soldier a few steps away.
        reset()
        let victim = game.soldiers.first { $0.team != p.team && !$0.isPlayer }!
        victim.alive = true
        victim.health = 100
        victim.armor = 0
        victim.pos = ground(p.pos + float3(0, 0, -4))
        victim.vel = .zero
        p.equip(.pumpShotgun, mag: 6, reserve: 24)
        p.drawT = 0
        let to = victim.chest - p.eye
        p.yaw = atan2(-to.x, -to.z)
        p.pitch = asin(to.y / length(to))
        var shoot = UserCmd(yaw: p.yaw, pitch: p.pitch)
        shoot.fire = true
        game.simulate(p, cmd: &shoot, dt: dt)
        let shotPitch = p.pitch, shotYaw = p.yaw
        for _ in 0..<12 {
            var idle = UserCmd(yaw: shotYaw, pitch: shotPitch)
            game.simulate(p, cmd: &idle, dt: dt)
            game.update(dt: dt, playerCmd: idle)
        }
        check("one pump shot from four metres all but kills", !victim.alive || victim.health <= 35,
              victim.alive ? String(format: "%.0f health left", victim.health) : "dead")
        check("and leaves five in the tube", p.mag[0] == 5)
        // Into the open sky, where every pellet is still in the air a moment later.
        p.cooldown = 0
        p.triggerHeld = false
        p.pitch = 0.9
        let before = game.bullets.count
        var up = UserCmd(yaw: p.yaw, pitch: p.pitch)
        up.fire = true
        game.simulate(p, cmd: &up, dt: dt)
        check("one shot is ten pellets", game.bullets.count - before == pump.pellets, "\(game.bullets.count - before)")

        // Loaded a shell at a time: from two, four more go in, and the reload takes just that long.
        reset()
        p.equip(.pumpShotgun, mag: 2, reserve: 10)
        p.drawT = 0
        game.startReload(p)
        let length = p.reloadT, expected = p.singleLoadTime(rounds: 4)
        run(length + 0.1)
        check("the pump loads a shell at a time: four into a tube of two, in the time four take",
              p.mag[0] == 6 && p.reserve[0] == 6 && abs(length - expected) < 0.01, String(format: "%d/%d in %.2f s", p.mag[0], p.reserve[0], length))

        // The HOWDAH likewise: one shell into each empty chamber in turn, each heard going home; one fired, one goes in.
        reset()
        p.equip(.pistolShotgun, mag: 0, reserve: 6)
        p.slot = 1
        p.drawT = 0
        let heard = game.onSound
        var clicks = 0
        game.onSound = { if case .shellIn = $0 { clicks += 1 }; heard?($0) }
        game.startReload(p)
        let twoTake = p.reloadT
        var halfway = -1
        run(Shotguns.howdahOpen + Shotguns.howdahPerShell + 0.05)
        halfway = p.mag[1]
        run(twoTake)
        p.mag[1] = 1
        game.startReload(p)
        let one = p.reloadT
        run(one + 0.1)
        game.onSound = heard
        check("the HOWDAH loads a shell at a time: one in, then the other, each heard; with one left, one goes in",
              halfway == 1 && p.mag[1] == 2 && clicks == 3 && abs(twoTake - p.singleLoadTime(rounds: 2)) < 0.01 && abs(one - p.singleLoadTime(rounds: 1)) < 0.01,
              String(format: "%d after the first turn, %d at the end, %d clicks, %.2f s and %.2f s", halfway, p.mag[1], clicks, twoTake, one))

        // Bought in a team match: the keys 13 to 15, the HOWDAH as the sidearm. In the buy zone, with the round's time.
        reset()
        p.pos = p.team == .defenders ? (game.map.defenderBuy.min + game.map.defenderBuy.max) * 0.5 : (game.map.attackerBuy.min + game.map.attackerBuy.max) * 0.5
        p.pos.y = game.world.groundHeight(at: p.pos + float3(0, 2, 0))
        game.timeLeft = Game.roundTime
        p.primary = nil
        p.equip(.pistol, mag: WeaponDef.pistol.magazine, reserve: 0)
        let bought = game.buy(14, for: p) && p.primary == .pumpShotgun && game.buy(15, for: p) && p.primary == .autoShotgun
            && game.buy(13, for: p) && p.sidearm == .pistolShotgun && p.hasSidearm
        check("the shotguns are bought as 13 to 15, the HOWDAH as the sidearm", bought && p.money == 16000 - pump.price - auto.price - pistol.price,
              "\(p.money)")

        // What fits where.
        func offer(_ k: WeaponKind, _ part: GunPart, _ value: Int = 1) -> String? {
            p.equip(k, mag: WeaponDef.def(k).magazine, reserve: 0)
            return game.gunsmithOffer(p, slot: WeaponDef.def(k).isHandgun ? 1 : 0, part: part, value: value).refusal
        }
        let launchers = WeaponKind.allCases.filter { offer($0, .underbarrel) == nil }
        check("the underbarrel launcher goes on the AK, the M4 and the two big shotguns, and nothing else (not the MP5)",
              Set(launchers) == [.rifle, .carbine, .pumpShotgun, .autoShotgun], "\(launchers)")
        let noLight = WeaponKind.allCases.filter { !$0.isLauncher && $0 != .frag && offer($0, .light) != nil }
        check("the light goes on everything but the snipers and the FAL", Set(noLight) == [.marksman, .fifty, .fal], "\(noLight)")
        var kit = GunMods()
        kit.stock = Attachments.laserLevel
        let lasers = WeaponDef.all.filter { kit.hasLaser(on: $0) }.map(\.kind)
        kit.stock = Attachments.laserLevel - 1
        check("the recoil kit's third level brings a laser, not on the FAL or the scoped rifles",
              !lasers.contains(.fal) && !lasers.contains(.marksman) && !lasers.contains(.fifty) && lasers.contains(.rifle) && lasers.contains(.pistolShotgun)
              && !WeaponDef.all.contains { kit.hasLaser(on: $0) } && GunPart.stock.levelTitle(3, on: WeaponDef.rifle).contains("LASER"))
        check("the HOWDAH takes no bigger magazine and no sight but its bead",
              offer(.pistolShotgun, .magazine) != nil && Sight.allCases.filter { $0.fits(pistol) } == [.iron])
        check("every gun an attachment fits has a place for it, and its models are there",
              WeaponDef.all.allSatisfy { w in (!Attachments.takesLauncher(w) || w.launcherMount != nil) && (!Attachments.takesLight(w) || w.lightMount != nil)
                  && (!Attachments.takesLaser(w) || w.laserMount != nil) }
              && [WeaponDef.launcherModel, WeaponDef.laserModel, "weapon_light", "weapon_light_pistol", "shotgun_shell", "loot_ammo_shells"].allSatisfy {
                  FileManager.default.fileExists(atPath: AssetPath.root.appendingPathComponent("models/\($0)/\($0).gltf").path) })

        // The codes the gunsmith takes, and the work's sixteen bits.
        var codesBack = true
        for slot in 0...1 {
            for part in GunPart.allCases {
                for v in 0...min(part.maxLevel, 7) {
                    let code = Game.modCode(slot: slot, part: part, value: v)
                    if let back = Game.decodeMod(code), back.slot == slot, back.part == part, back.value == v, code < 180 { continue }
                    codesBack = false
                }
            }
        }
        var every = GunMods()
        every.sight = .holo
        every.magazine = 2
        every.barrel = 1
        every.stock = 3
        every.underbarrel = 1
        every.light = 1
        every.lightOn = true
        check("every piece of work has its own code and comes back from it, and the attachments pack into the gun's 16 bits",
              codesBack && GunMods(packed: every.packed) == every && GunMods(packed: GunMods().packed) == GunMods())

        // From the hip, a laser bunches the shots.
        reset()
        p.equip(.rifle, mag: 30, reserve: 90)
        p.drawT = 0
        p.heat = 0
        let plain = game.currentSpread(p)
        var lased = GunMods()
        lased.stock = Attachments.laserLevel
        p.mods[0] = lased
        let tighter = game.currentSpread(p)
        check("a laser tightens hip fire", tighter < plain * 0.95, String(format: "%.4f to %.4f", plain, tighter))

        // The underbarrel launcher fires a frag carried; the light goes on and off.
        reset()
        var both = GunMods()
        both.underbarrel = 1
        both.light = 1
        p.equip(.rifle, mag: 30, reserve: 90, mods: both)
        p.drawT = 0
        p.grenades = 2
        p.pitch = 0.2
        let lobs = game.projectiles.count
        var b = UserCmd(yaw: p.yaw, pitch: p.pitch)
        b.attachment = true
        game.simulate(p, cmd: &b, dt: dt)
        game.simulate(p, cmd: &b, dt: dt)
        check("the attachment key fires the underbarrel launcher: one frag a pull, not faster than it loads",
              game.projectiles.count == lobs + 1 && game.projectiles.last?.kind == .grenade && p.grenades == 1)
        check("the explosives menu offers the grenade launcher while the gun in hand has one",
              p.carries(.grenadeLauncher) && p.explosives.contains(.grenadeLauncher))
        var hold = UserCmd(yaw: p.yaw, pitch: p.pitch)
        hold.lightSwitch = true
        game.simulate(p, cmd: &hold, dt: dt)
        let on = p.mods[0].lightShining(on: WeaponDef.rifle)
        game.simulate(p, cmd: &hold, dt: dt)
        check("holding it switches the light on and off", on && !p.mods[0].lightOn)
        var lightOnly = GunMods()
        lightOnly.light = 1
        p.equip(.carbine, mag: 30, reserve: 90, mods: lightOnly)
        var tap = UserCmd(yaw: p.yaw, pitch: p.pitch)
        tap.attachment = true
        game.simulate(p, cmd: &tap, dt: dt)
        check("on a gun with no launcher a tap does it", p.mods[0].lightOn)
        check("and not on a gun without one", !p.carries(.grenadeLauncher))
        check("the network is a version on from before the shotguns", NetProtocol.version >= 84)

        // A royale: shells and shotguns about, no grenade launcher.
        do {
            let map = GameMap(id: .timberfall)
            if map.royale == nil { map.royale = RoyaleSim.makeTestLayout(map) }
            let g = Game(map: map)
            g.setupRoyale(player: CharacterRoster.fallback, squads: 4, size: 2, seed: 4)
            let loot = g.royale!.loot
            let guns = Set(loot.filter { $0.type == .gun }.map(\.gun))
            check("a royale's floors have shells and the three shotguns, and no grenade launcher",
                  loot.contains { $0.type == .shells } && guns.isSuperset(of: [.pistolShotgun, .pumpShotgun, .autoShotgun]) && !guns.contains(.grenadeLauncher),
                  "\(loot.filter { $0.type == .shells }.count) boxes of shells")
        }
    }
}
