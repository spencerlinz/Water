import Foundation
import simd

/// `--bot-mech-test`, the .50 (`FiftyCal.swift`): on Big Austin, a bot with an SMG picks up a .50 lying near it, with
/// its twelve rounds. Someone in the open well off, it takes them on with it: only through the scope, a shot at a time,
/// and one hit is the end of them. Its rounds are its own, so it walks past a box of marksman rounds; and a .50 with
/// nothing left in it is worth less than any gun, so it takes another lying near in its place.
extension BotMechTest {
    static func fiftyBots(game: Game, map: GameMap, me: Soldier, fighters: [Soldier], station: BuyStation, parking: float3,
                          check: (String, Bool, String) -> Void) {
        let dt: Float = 1 / 60
        guard let r = game.royale else { return }
        func ground(_ p: float3) -> float3 { float3(p.x, map.world.groundHeight(at: p + float3(0, 2, 0), radius: 0.2), p.z) }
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
        let front = float3(sin(station.yaw), 0, cos(station.yaw))
        let side = normalize(cross(front, float3(0, 1, 0)))

        guard let gunner = fighters.first(where: { $0.squad != me.squad }),
              let rival = fighters.first(where: { $0.squad != me.squad && $0.squad != gunner.squad }) else {
            check("two bots of other squads for the .50", false, "")
            return
        }
        for (k, s) in fighters.enumerated() where s.squad == gunner.squad && s !== gunner { put(s, parking + float3(Float(k), 0, -60)) }
        for (k, s) in fighters.enumerated() where s !== gunner && s !== rival && s.alive && length(s.pos - station.pos) < 300 {
            put(s, parking + float3(Float(k), 0, 60))
        }
        put(rival, parking + float3(0, 0, 120))
        rival.brain = nil
        gunner.mechID = nil
        put(gunner, station.pos + front * 30)
        gunner.kit = RoyaleKit()
        gunner.launcher = nil
        gunner.mods = [GunMods(), GunMods(), GunMods()]
        gunner.equip(.smg, mag: WeaponDef.smg.magazine, reserve: 0)
        gunner.kit.bag.add(.lightAmmo, BagItem.lightAmmo.perSpace * 2)
        gunner.kit.plate = 3
        gunner.kit.shield = gunner.kit.maxShield
        for c in Consumable.allCases { gunner.kit.bag.add(c.item, c.item.perSpace) }
        gunner.grenades = 3
        gunner.money = 0
        gunner.drawT = 0
        let brain = BotBrain(soldier: gunner)
        gunner.brain = brain

        // A .50 lying a few metres off, as the map's loot puts one out.
        r.addLoot(LootItem(type: .gun, gun: .fifty, pos: ground(gunner.pos + side * 6 + front * 2)))
        let tPick = step(25) { gunner.primary == .fifty }
        check("a bot with an SMG picks up a .50 lying near, with its twelve rounds", gunner.primary == .fifty && gunner.mag[0] == 5 && gunner.reserve[0] == 7,
              String(format: "%.1f s; %@ %d/%d", tPick, gunner.primary.map { WeaponDef.def($0).name } ?? "none", gunner.mag[0], gunner.reserve[0]))

        // A box of marksman rounds a few metres off, and nobody about: no use to a .50, so left where it lies.
        let marksmanBefore = gunner.kit.ammo[AmmoType.marksman.rawValue]
        r.addLoot(LootItem(type: .marksmanAmmo, count: AmmoType.marksman.perBox, pos: ground(gunner.pos - side * 5)))
        let box = r.loot.count - 1
        _ = step(8)
        check("its rounds are its own: it leaves a box of marksman rounds lying", !r.loot[box].taken && gunner.kit.ammo[AmmoType.marksman.rawValue] == marksmanBefore
              && gunner.primary == .fifty && gunner.mag[0] + gunner.reserve[0] == FiftyCal.rounds,
              "box taken \(r.loot[box].taken), \(gunner.mag[0])/\(gunner.reserve[0])")

        // Someone standing in the open well off, in sight, with a full shield; out in the open, with no cover out in
        // the open near the line between them (`StructurePieces.swift`), where there is such a spot.
        let eyeUp = Body.standEye
        let st = map.city?.structure
        // Pieces out in the open within 2.5 m of the line from `a` to `b`.
        func piecesBetween(_ a: float3, _ b: float3) -> [Int32] {
            guard let st else { return [] }
            let lineBox = AABB(min: simd_min(a, b) - float3(2, 1, 2), max: simd_max(a, b) + float3(2, 4, 2))
            return st.buildings(near: lineBox).filter { i in
                guard st.buildings[Int(i)].piece else { return false }
                let r = st.bounds(st.buildings[Int(i)].foundation + 1)
                let c = (r.min + r.max) * 0.5, d = b - a
                let u = simd_clamp(dot(c - a, d) / dot(d, d), 0, 1)
                let q = a + d * u
                return simd_distance(float2(q.x, q.z), float2(c.x, c.z)) < 2.5
            }
        }
        var foeAt: float3?, inSight: float3?
        func search(from here: float3) {
            for d in [90, 80, 100, 70, 110] as [Float] where foeAt == nil {
                for k in 0..<48 {
                    let ang = Float(k) / 48 * 2 * .pi
                    let q = ground(here + float3(cos(ang), 0, sin(ang)) * d)
                    guard abs(q.y - here.y) < 3, map.world.waterLevel(q.x, q.z) == nil else { continue }
                    let from = here + float3(0, eyeUp, 0)
                    if [q + float3(0, eyeUp, 0), q + float3(0, 1.0, 0)].allSatisfy({ map.world.lineOfSight(from, $0) }) {
                        if inSight == nil { inSight = q }
                        if piecesBetween(here, q).isEmpty {
                            foeAt = q
                            break
                        }
                    }
                }
            }
        }
        search(from: gunner.pos)
        // None in the open from where it stands (cover pieces on every line): it is taken, .50 and all, to the street in
        // front of another station, until one is. (Where it wandered in the seconds before is no part of the test.)
        for st in r.stations where foeAt == nil {
            let here = ground(st.pos + float3(sin(st.yaw), 0, cos(st.yaw)) * 30)
            guard map.world.waterLevel(here.x, here.z) == nil else { continue }
            search(from: here)
            if foeAt != nil {
                put(gunner, here)
                brain.reset()
            }
        }
        guard let at = foeAt ?? inSight else {
            check("open ground in sight of the bot to put someone on", false, "")
            return
        }
        put(rival, at)
        rival.kit.plate = 3
        rival.kit.shield = rival.kit.maxShield
        rival.kit.downed = false
        let to = rival.pos - gunner.pos
        gunner.yaw = atan2(-to.x, -to.z)
        brain.reset()
        var shots = 0, unscoped = 0
        var lastMag = gunner.mag[0], lastReserve = gunner.reserve[0]
        // Firing takes the scope off the eye to work the bolt, so whether a shot went through it is how the gun was
        // held the moment before.
        var wasScoped = gunner.scoped && gunner.adsT >= 1
        let tKill = step(40) {
            // A round gone from the magazine, not loaded into it: a shot.
            if gunner.mag[0] < lastMag && gunner.reserve[0] == lastReserve {
                shots += lastMag - gunner.mag[0]
                if !wasScoped { unscoped += 1 }
            }
            lastMag = gunner.mag[0]
            lastReserve = gunner.reserve[0]
            wasScoped = gunner.scoped && gunner.adsT >= 1
            // Kept standing there, for the bot to have something to shoot.
            rival.vel = .zero
            return !rival.alive
        }
        // (Pieces out in the open between them, and how many came down.)
        let between = piecesBetween(gunner.pos, at)
        let downBetween = between.filter { map.world.damage.current.down.contains(st!.buildings[Int($0)].foundation + 1) }.count
        check("someone in the open \(Int(length(to))) m off: it takes them on with the .50, through the scope, and one hit kills through a full shield",
              !rival.alive && !rival.kit.downed && unscoped == 0 && shots >= 1 && shots <= 7,
              String(format: "%.1f s, %d shots (%d not through the scope), rival alive %@ downed %@; %d pieces between, %d of them down; at (%.0f, %.0f) from (%.0f, %.0f)",
                     tKill, shots, unscoped, "\(rival.alive)", "\(rival.kit.downed)", between.count, downBetween, at.x, at.z, gunner.pos.x, gunner.pos.z))

        // Its rounds all gone: any gun is better than an empty .50. A carbine lying near, with its rounds beside it (and
        // the SMG it put down for the .50 is about too).
        put(rival, parking + float3(0, 0, 120))
        rival.alive = false
        gunner.mag[0] = 0
        gunner.reserve[0] = 0
        gunner.reloadT = 0
        let gunAt = ground(gunner.pos + side * 6)
        r.addLoot(LootItem(type: .gun, gun: .carbine, pos: gunAt))
        r.addLoot(LootItem(type: AmmoType.of(.carbine).loot, count: AmmoType.of(.carbine).perBox, pos: ground(gunAt + float3(0.5, 0, 0.3))))
        let tSwap = step(25) { gunner.primary != .fifty }
        check("its .50 empty, it takes another gun lying near in its place", gunner.primary != nil && gunner.primary != .fifty,
              String(format: "%.1f s; %@", tSwap, gunner.primary.map { WeaponDef.def($0).name } ?? "none"))
        gunner.brain = nil
    }
}
