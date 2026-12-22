import Foundation
import simd

/// `--bot-mech-test`, bots looking after themselves (`BotCare.swift`): a hurt bot heals to full, health and then its
/// shield, before it goes on to the plate lying near it; low in a fight with heals, it gets out of the enemy's sight
/// and heals rather than trade shots; hurt with no heals, it goes further than it would for loot to fetch one; and
/// after a kill it goes to the body, further off than it looks for loot, and takes the better plate and the heals.
extension BotMechTest {
    static func careBots(game: Game, map: GameMap, me: Soldier, fighters: [Soldier], station: BuyStation, parking: float3,
                         check: (String, Bool, String) -> Void) {
        let dt: Float = 1 / 60
        guard let r = game.royale else { return }
        let w = map.world
        func ground(_ p: float3) -> float3 { float3(p.x, w.groundHeight(at: p + float3(0, 2, 0), radius: 0.2), p.z) }
        func put(_ s: Soldier, _ p: float3) {
            s.pos = ground(p)
            s.vel = .zero
            s.kit.aboard = false
            s.onGround = true
            s.motion = Motion()
            s.alive = true
            s.health = 100
            s.kit.downed = false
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
        func flat(_ a: float3, _ b: float3) -> Float { length(float2(a.x - b.x, a.z - b.z)) }
        /// Open, dry ground `d` from `c` near its level, in plain sight from `c`.
        func spot(around c: float3, distance d: Float) -> float3? {
            for k in 0..<48 {
                let ang = Float(k) / 48 * 2 * .pi
                let q = ground(c + float3(cos(ang), 0, sin(ang)) * d)
                guard abs(q.y - c.y) < Swift.max(1.5, d * 0.13), w.waterLevel(q.x, q.z) == nil, r.nav?.passable(q) != false else { continue }
                if w.lineOfSight(c + float3(0, Body.standEye, 0), q + float3(0, 1.2, 0)) && w.lineOfSight(c + float3(0, 0.5, 0), q + float3(0, 0.5, 0)) { return q }
            }
            return nil
        }
        let front = float3(sin(station.yaw), 0, cos(station.yaw))
        let side = normalize(cross(front, float3(0, 1, 0)))
        let patch = Consumable.patch.rawValue, medpack = Consumable.medpack.rawValue, cell = Consumable.cell.rawValue

        guard let medic = fighters.first(where: { $0.squad != me.squad }),
              let foe = fighters.first(where: { $0.squad != me.squad && $0.squad != medic.squad }) else {
            check("two bots of other squads to look after themselves", false, "")
            return
        }
        // Its squad and everyone else out of the way, and nothing lying about near: what it takes is what is put there.
        for (k, s) in fighters.enumerated() where s.squad == medic.squad && s !== medic { put(s, parking + float3(Float(k), 0, -60)) }
        for (k, s) in fighters.enumerated() where s !== medic && s !== foe && s.alive && length(s.pos - station.pos) < 300 {
            put(s, parking + float3(Float(k), 0, 60))
        }
        put(foe, parking + float3(0, 0, 90))
        medic.mechID = nil
        foe.mechID = nil
        r.eachLoot(near: station.pos, within: 260) { i in r.loot[i].taken = true }
        let brain = BotBrain(soldier: medic)
        func kitOut(health: Float, plate: Int, shield: Float, heals: [Int]) {
            medic.kit = RoyaleKit()
            medic.launcher = nil
            medic.mods = [GunMods(), GunMods(), GunMods()]
            medic.equip(.rifle, mag: WeaponDef.rifle.magazine, reserve: 0)
            let light = AmmoType.of(.rifle)
            medic.kit.bag.add(light.item, light.item.perSpace * 2)
            medic.grenades = 0
            medic.money = 0
            medic.drawT = 0
            medic.reloadT = 0
            medic.slot = 0
            medic.health = health
            medic.kit.plate = plate
            medic.kit.shield = shield
            medic.kit.consumables = heals
            medic.brain = brain
            brain.reset()
        }

        // 1. Hurt, with its shield broken: it heals to full, the medpack first and then cells for the shield, before it
        //    goes for the better plate lying ten metres off.
        put(medic, station.pos + front * 30)
        kitOut(health: 35, plate: 2, shield: 0, heals: [4, 1, 4, 0])
        let plateAt = ground(medic.pos + side * 10)
        r.addLoot(LootItem(type: .plate3, pos: plateAt))
        let start = medic.pos
        var order: [Consumable] = []
        var was: Consumable?
        var moved: (health: Float, shield: Float, t: Float)?
        var t: Float = 0
        _ = step(45) {
            t += dt
            if let u = medic.kit.using, was == nil { order.append(u) }
            was = medic.kit.using
            if moved == nil && flat(medic.pos, start) > 1.5 { moved = (medic.health, medic.kit.shield, t) }
            return medic.kit.plate == 3
        }
        check("a hurt bot heals to full, health and then its shield, before it moves on to loot",
              moved.map { $0.health >= 98 && $0.shield >= 49 } == true && order.first == .medpack && order.contains(.cell) && medic.kit.plate == 3,
              String(format: "healed with %@; moved off after %.1f s at health %.0f, shield %.0f; plate %d after %.1f s, ring urgent %@",
                     order.map(\.name).joined(separator: ", "), moved?.t ?? -1, moved?.health ?? -1, moved?.shield ?? -1, medic.kit.plate, t,
                     "\(brain.royaleMind.ringUrgent)"))

        // 2. Low in a fight, with heals: out of the enemy's sight, and heals there, rather than trading shots. (Placed
        //    where there is cover within a short run of it.)
        kitOut(health: 40, plate: 0, shield: 0, heals: [2, 1, 0, 0])
        foe.brain = nil
        foe.kit = RoyaleKit()
        foe.equip(.rifle, mag: WeaponDef.rifle.magazine, reserve: 0)
        var placed = false
        search: for d in [Float(30), 22, 38, 50, 65, 80] {
            for k in [Float(0), 1, -1, 2, -2] {
                let here = ground(station.pos + front * d + side * k * 9)
                guard abs(here.y - station.pos.y) < 3, w.waterLevel(here.x, here.z) == nil, r.nav?.passable(here) != false else { continue }
                put(medic, here)
                guard let there = spot(around: here, distance: 28) else { continue }
                put(foe, there)
                brain.coverT = 0
                if brain.cover(game, from: foe, dt: 0) != nil {
                    placed = true
                    break search
                }
            }
        }
        if placed {
            medic.health = 40
            let to = foe.pos - medic.pos
            medic.yaw = atan2(-to.x, -to.z)
            brain.reset()
            let from = medic.pos
            var shots = 0
            var hid: Float?
            t = 0
            func hidden() -> Bool { !w.canSee(foe.eye, medic.chest) && !w.canSee(foe.eye, medic.headCenter) }
            _ = step(20) {
                t += dt
                if medic.triggerHeld && medic.cooldown > 0 { shots += 1 }
                if hid == nil && hidden() { hid = t }
                return medic.health >= 98
            }
            check("low in a fight with heals, a bot gets out of the enemy's sight and heals there, not trading shots",
                  hid.map { $0 < 6 } == true && hidden() && medic.health >= 98,
                  String(format: "out of sight after %.1f s, %.1f m off where it stood, %d frames firing; health 40 to %.0f in %.1f s",
                         hid ?? -1, flat(medic.pos, from), shots, medic.health, t))
        } else {
            check("a place in the street with cover a short run off, for the bot low in a fight", false, "")
        }
        put(foe, parking + float3(0, 0, 90))

        // 3. Hurt with nothing to heal it: a patch further off than it looks for loot is worth the walk.
        put(medic, station.pos + front * 30)
        kitOut(health: 40, plate: 0, shield: 0, heals: [0, 0, 0, 0])
        let from3 = medic.pos
        if let far = [70, 60, 80, 55].lazy.compactMap({ spot(around: medic.pos, distance: Float($0)) }).first {
            r.addLoot(LootItem(type: .patch, count: 2, pos: far))
            let tFetch = step(40) { medic.kit.consumables[patch] > 0 }
            let got = medic.kit.consumables[patch] > 0
            _ = step(8) { medic.health > 60 }
            check("hurt with no heals, a bot goes further than it would for loot to fetch one, and heals",
                  got && medic.health > 60,
                  String(format: "%.0f m off; picked up %@ after %.1f s, health 40 to %.0f", flat(far, from3), "\(got)", tFetch, medic.health))
        } else {
            check("open ground in sight of the bot for a patch further off", false, "")
        }

        // 4. A kill, further off than it looks for loot: it goes to the body and takes the better plate and the heals.
        put(medic, station.pos + front * 30)
        kitOut(health: 100, plate: 1, shield: 25, heals: [0, 0, 0, 0])
        if let there = [75, 65, 85, 58].lazy.compactMap({ spot(around: medic.pos, distance: Float($0)) }).first {
            put(foe, there)
            foe.kit = RoyaleKit()
            foe.equip(.smg, mag: WeaponDef.smg.magazine, reserve: 0)
            foe.kit.plate = 3
            foe.kit.consumables = [3, 1, 2, 0]
            foe.money = 0
            let off = flat(foe.pos, medic.pos)
            game.kill(foe, by: medic, weapon: "test", headshot: false)
            // (What the kill paid would send it shopping.)
            medic.money = 0
            let body = foe.pos
            let knew = brain.royaleMind.bodies.contains { $0.id == foe.id }
            var closest = off
            t = 0
            _ = step(45) {
                t += dt
                closest = Swift.min(closest, flat(medic.pos, body))
                return medic.kit.plate == 3 && medic.kit.consumables[patch] > 0 && medic.kit.consumables[medpack] > 0 && medic.kit.consumables[cell] > 0
            }
            _ = step(2)
            let pending = brain.royaleMind.bodies.contains { $0.id == foe.id && !$0.done }
            check("after a kill a bot goes to the body, further off than it looks for loot, takes the better plate and the heals, and marks it looked over",
                  knew && off > 50 && closest < 2.5 && medic.kit.plate == 3 && medic.kit.consumables[patch] > 0 && medic.kit.consumables[medpack] > 0 && !pending,
                  String(format: "noted %@, %.0f m off, got to %.1f m of it; plate %d, patches %d, medpacks %d, cells %d after %.1f s; still to look over %@",
                         "\(knew)", off, closest, medic.kit.plate, medic.kit.consumables[patch], medic.kit.consumables[medpack],
                         medic.kit.consumables[cell], t, "\(pending)"))
        } else {
            check("open ground in sight of the bot for the one it kills", false, "")
        }
        medic.brain = nil
        medic.alive = false
        foe.alive = false
    }
}
