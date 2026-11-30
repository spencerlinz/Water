import Foundation
import Metal
import simd

/// Part of `--destruction-test`: barrels on Saltline. Their events cross the network; every barrel is found; two
/// bullets don't set a red one off and the third does; it hurts an enemy beside it and not a teammate; it is gone from
/// what is shot and what is walked into; the one beside it catches; a frag beside another sets it off; it stays gone the
/// next round. Its bullet holes go with it. Any other barrel slides when shot, never goes off, and its collision and
/// the holes in it go with it. A new match brings them all back where they stood.
enum BarrelTest {
    static func run(_ report: (String, Bool, String) -> Void) {
        func check(_ name: String, _ ok: Bool, _ detail: String = "") { report(name, ok, detail) }
        let dt: Float = 1 / 60

        do {
            let e = NetEvent.barrelBlown(prop: 1234, pos: float3(1, 2, 3))
            var w = ByteWriter(kind: .snapshot)
            let head = w.count
            e.encode(&w)
            let tag = w.data[w.data.startIndex + head]
            var r = ByteReader(w.data)
            _ = (r.u32(), r.u8(), r.u8())
            check("barrels: one going up crosses the network whole, as event 70", NetEvent(&r) == e && r.remaining == 0 && tag == 70, "\(tag)")
            let push = NetEvent.barrelPushed(prop: 77, offset: float3(0.5, 0, -0.25), vel: float2(1.5, -0.5), turn: 0.3, spin: -1.2)
            var w2 = ByteWriter(kind: .snapshot)
            let head2 = w2.count
            push.encode(&w2)
            let tag2 = w2.data[w2.data.startIndex + head2]
            var r2 = ByteReader(w2.data)
            _ = (r2.u32(), r2.u8(), r2.u8())
            check("barrels: one shoved crosses the network whole, as event 71", NetEvent(&r2) == push && r2.remaining == 0 && tag2 == 71, "\(tag2)")
        }
        guard let device = MTLCreateSystemDefaultDevice() else {
            check("barrels: Metal", false, "no device")
            return
        }
        let textures = TextureLibrary(device: device)
        textures.geometryOnly = true
        let models = ModelLibrary(device: device, textures: textures)
        let map = GameMap(id: .saltline)
        MapBuilder.addPropColliders(map: map, models: models)
        let g = Game(map: map)
        var settings = MatchSettings()
        settings.setBotCount(2, team: .attackers)
        settings.setBotCount(2, team: .defenders)
        g.settings = settings
        g.setupTeams(player: CharacterRoster.fallback, name: "Shooter")
        g.startMatch()
        g.phase = .live
        g.timeLeft = Game.roundTime
        for s in g.soldiers { s.brain = nil }
        let count = map.props.filter { $0.name == Game.barrelModel }.count
        let others = map.props.filter { Game.pushableBarrels.contains($0.name) && $0.walk == nil }.count
        check("barrels: every red barrel on Saltline is found, and the others", g.barrels.filter(\.explosive).count == count && count >= 8
              && g.barrels.count == count + others, "\(g.barrels.filter(\.explosive).count) of \(count) red, \(g.barrels.count - count) of \(others) others")
        var events: [NetEvent] = []
        g.onNetEvent = { events.append($0) }
        let p = g.player!
        let enemy = g.soldiers.first { $0.team != p.team }!
        let mate = g.soldiers.first { $0.team == p.team && $0 !== p }!
        for s in g.soldiers where s !== p { s.pos = float3(200, -50, 200) }

        // A barrel with a neighbour close by, and somewhere 6 m off to shoot it from.
        func standing(at q: float3) -> float3 { float3(q.x, g.world.groundHeight(at: q + float3(0, 1.5, 0)), q.z) }
        var pick: (barrel: Int, from: float3)?
        for (i, b) in g.barrels.enumerated() where pick == nil && b.explosive {
            guard g.barrels.contains(where: { $0.explosive && $0.prop != b.prop && length($0.center - b.center) < Game.barrelChainReach }) else { continue }
            for k in 0..<16 {
                let a = Float(k) / 16 * 2 * .pi
                let q = standing(at: b.center + float3(cos(a), 0, sin(a)) * 6)
                guard abs(q.y - b.box.min.y) < 0.5, !g.world.overlaps(AABB(min: q + float3(-0.3, 0.1, -0.3), max: q + float3(0.3, 1.8, 0.3))) else { continue }
                let eye = q + float3(0, Body.standEye, 0)
                guard g.world.lineOfSight(eye, b.center + normalize(eye - b.center) * 0.5) else { continue }
                pick = (i, q)
                break
            }
        }
        guard let (i, from) = pick else {
            check("barrels: one to shoot at", false, "")
            return
        }
        let b = g.barrels[i]
        let middle = b.center
        let inside = AABB(min: middle - float3(0.08, 0.1, 0.08), max: middle + float3(0.08, 0.1, 0.08))
        check("barrels: one stands in the way, as drawn", g.world.overlaps(inside) && g.world.shotCast(origin: middle + float3(0, 3, 0), dir: float3(0, -1, 0), maxT: 3.1) != nil)
        p.pos = from
        p.give(.rifle)
        p.drawT = 0
        p.health = 100
        let to = middle - (p.pos + float3(0, Body.standEye, 0))
        p.yaw = atan2(-to.x, -to.z)
        p.pitch = asin(to.y / length(to))
        // An enemy by it, a teammate by it.
        let side = normalize(cross(normalize(float3(to.x, 0, to.z)), float3(0, 1, 0)))
        enemy.pos = standing(at: middle + side * 1.6)
        enemy.health = 100
        enemy.armor = 0
        enemy.alive = true
        mate.pos = standing(at: middle - side * 1.6)
        mate.health = 100
        mate.alive = true

        func pull(_ frames: Int) {
            for k in 0..<frames {
                var c = UserCmd(yaw: p.yaw, pitch: p.pitch)
                c.fire = k % 2 == 0
                c.firePressed = c.fire
                g.update(dt: dt, playerCmd: c)
            }
        }
        var frames = 0
        while g.barrels[i].hits < 2 && frames < 120 {
            pull(2)
            frames += 2
        }
        check("barrels: two bullets don't set one off", g.barrels[i].hits == 2 && !g.barrels[i].blown, "\(g.barrels[i].hits) hits")
        let marks = g.effects.decals.filter { $0.barrel == i }.count
        check("barrels: their holes are on it", marks >= 2, "\(marks) holes")
        while !g.barrels[i].blown && frames < 240 {
            pull(2)
            frames += 2
        }
        check("barrels: the third does", g.barrels[i].blown && g.barrels[i].hits == Game.barrelHits)
        check("barrels: and its holes go with it, not left in the air", !g.effects.decals.contains { $0.barrel == i })
        check("barrels: and the host tells everyone", events.contains { if case .barrelBlown(UInt16(b.prop), _) = $0 { return true }; return false })
        check("barrels: it goes off like a big grenade, hurting an enemy beside it", enemy.health < 30 || !enemy.alive, String(format: "%.0f health", enemy.health))
        check("barrels: and not a teammate", mate.health == 100 && mate.alive)
        let killed = g.killFeed.contains { $0.weapon == Game.barrelWeapon && $0.killer == p.name }
        check("barrels: a kill is the barrel's, credited to who set it off", !enemy.alive ? killed : true)
        check("barrels: gone from what is walked into and what is shot", !g.world.overlaps(inside)
              && (g.world.shotCast(origin: middle + float3(0, 3, 0), dir: float3(0, -1, 0), maxT: 3.1)?.position.y ?? -9) < b.box.min.y + 0.05)
        // (What is drawn is drawn from the barrels that stand: `Presenter.buildFrame`.)
        check("barrels: and from what is drawn", g.world.damage.current.gone.contains(Int32(b.prop)) && g.barrels[i].blown)
        g.update(dt: dt, playerCmd: UserCmd(yaw: p.yaw, pitch: p.pitch))
        for _ in 0..<60 { g.update(dt: dt, playerCmd: UserCmd(yaw: p.yaw, pitch: p.pitch)) }
        let near = g.barrels.indices.filter { $0 != i && g.barrels[$0].explosive && length(g.barrels[$0].center - middle) < Game.barrelChainReach }
        check("barrels: the one beside it catches", !near.isEmpty && near.allSatisfy { g.barrels[$0].blown }, "\(near.count) beside it")

        // A frag beside another.
        if let j = g.barrels.indices.first(where: { g.barrels[$0].explosive && !g.barrels[$0].blown && length(g.barrels[$0].center - middle) > 10 }) {
            g.blastDestruction(at: g.barrels[j].center + float3(0.9, 0, 0), wall: nil, kind: 0, by: p)
            for _ in 0..<40 { g.update(dt: dt, playerCmd: UserCmd(yaw: p.yaw, pitch: p.pitch)) }
            check("barrels: a frag going off beside one sets it off", g.barrels[j].blown)
        }

        // Any other barrel: shot, it slides the way the bullet went, and never goes off.
        // One with clear ground on one side, shot from the other.
        var shove: (k: Int, dir: float3)?
        for k in g.barrels.indices where shove == nil && !g.barrels[k].explosive {
            let b = g.barrels[k].box
            for a in 0..<8 {
                let ang = Float(a) / 8 * 2 * .pi
                let d = float3(cos(ang), 0, sin(ang))
                // (From past its own footprint: its own collision is there.)
                let clear = (3...6).allSatisfy { step in
                    let o = d * (Float(step) * 0.25)
                    return !g.world.overlaps(AABB(min: b.min + o + float3(0.02, 0.12, 0.02), max: b.max + o - float3(0.02, 0.02, 0.02)))
                }
                if clear { shove = (k, d); break }
            }
        }
        if let (k, d) = shove {
            // At rest first: a blast above may have thrown it.
            for _ in 0..<240 where g.barrels[k].moving { g.update(dt: dt, playerCmd: UserCmd(yaw: p.yaw, pitch: p.pitch)) }
            let other = g.barrels[k]
            let before = other.offset
            let start = other.center
            let half = (other.box.max.x - other.box.min.x) * 0.4
            // A bullet's hole in its side, as the bullet that shoves it leaves (`Bullets.swift`: the mark, then the shove).
            let hole = start - d * half + float3(0, 0.15, 0)
            g.effects.addImpact(at: hole, normal: -d, metal: true)
            let mark = g.effects.decals.last!
            for _ in 0..<3 { g.shootBarrel(at: start - d * half, dir: d, by: p) }
            for _ in 0..<120 { g.update(dt: dt, playerCmd: UserCmd(yaw: p.yaw, pitch: p.pitch)) }
            let now = g.barrels[k]
            let carried = g.effects.decals.first { $0.barrel == k }
            let before2 = mark.center - start, after2 = (carried?.center ?? .zero) - now.center
            check("barrels: a hole in one slides and turns with it, staying on its side", mark.barrel == k && carried != nil
                  && abs(length(after2) - length(before2)) < 0.03 && abs(after2.y - before2.y) < 0.03,
                  String(format: "%.2f m from its middle before, %.2f m after; the barrel turned %.0f degrees", length(before2), length(after2), now.turn * 180 / .pi))
            let along = dot(now.offset - before, d)
            check("barrels: another one shot slides the way the bullets went, and comes to a stop", along > 0.15 && !now.moving,
                  String(format: "moved %.2f m along, %.2f across", along, length(now.offset - before - d * along)))
            check("barrels: and never goes off", !now.blown && now.hits == 0)
            let wasThere = AABB(min: other.center - float3(0.05, 0.1, 0.05), max: other.center + float3(0.05, 0.1, 0.05))
            let isThere = AABB(min: now.center - float3(0.05, 0.1, 0.05), max: now.center + float3(0.05, 0.1, 0.05))
            check("barrels: its collision goes with it", g.world.overlaps(isThere) && (along < 0.4 || !g.world.overlaps(wasThere)))
            check("barrels: and so does what bullets meet", g.world.shotCast(origin: now.center + float3(0, 3, 0), dir: float3(0, -1, 0), maxT: 3.1).map { $0.position.y > now.box.min.y + 0.2 } ?? false)
        }

        // One use a match: still gone the next round, back for the next match.
        let blown = g.barrels.filter(\.blown).count
        g.startRound()
        check("barrels: gone for the rest of the match", g.barrels.filter(\.blown).count == blown && !g.world.overlaps(inside), "\(blown) blown")
        g.startMatch()
        let pushedProps = Set(g.barrels.filter { !$0.explosive }.map { Int32($0.prop) })
        check("barrels: a new match brings them all back where they stood", g.barrels.allSatisfy { !$0.blown && $0.hits == 0 && $0.offset == .zero }
              && g.world.overlaps(inside) && g.world.damage.current.gone == pushedProps && g.barrels.filter(\.explosive).count == count)
    }
}
