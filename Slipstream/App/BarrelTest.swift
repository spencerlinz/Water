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
            let push = NetEvent.barrelPushed(prop: 77, offset: float3(0.5, 0, -0.25), vel: float2(1.5, -0.5), turn: 0.3, spin: -1.2,
                                             tilt: 0.4, tiltVel: 1.7, tipDir: float2(0.6, 0.8))
            var w2 = ByteWriter(kind: .snapshot)
            let head2 = w2.count
            push.encode(&w2)
            let tag2 = w2.data[w2.data.startIndex + head2]
            var r2 = ByteReader(w2.data)
            _ = (r2.u32(), r2.u8(), r2.u8())
            check("barrels: one shoved or tipped crosses the network whole, as event 71", NetEvent(&r2) == push && r2.remaining == 0 && tag2 == 71, "\(tag2)")
            let dent = NetEvent.barrelDented(prop: 12, at: float3(0.1, 0.5, 0.3), dir: float3(0, 0, -1), radius: 0.07, depth: 0.012)
            var w3 = ByteWriter(kind: .snapshot)
            let head3 = w3.count
            dent.encode(&w3)
            let tag3 = w3.data[w3.data.startIndex + head3]
            var r3 = ByteReader(w3.data)
            _ = (r3.u32(), r3.u8(), r3.u8())
            check("barrels: a dent crosses the network whole, as event 72", NetEvent(&r3) == dent && r3.remaining == 0 && tag3 == 72, "\(tag3)")
            let hole = NetEvent.impact(pos: float3(1, 2, 3), normal: float3(0, 1, 0), metal: true, size: UInt8(WeaponDef.def(.carbine).holeSize * 1000))
            var w4 = ByteWriter(kind: .snapshot)
            hole.encode(&w4)
            var r4 = ByteReader(w4.data)
            _ = (r4.u32(), r4.u8(), r4.u8())
            check("bullet holes: their size crosses the network", NetEvent(&r4) == hole && r4.remaining == 0)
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
        check("barrels: and from its own shape for bullets", (g.world.castShotMeshes(origin: middle + float3(0, 3, 0), dir: float3(0, -1, 0), maxT: 3.1)?.position.y ?? -9) < b.box.min.y + 0.05)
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
        // (The blasts above may have thrown them, or over: at rest, then stood back up where they are.)
        for _ in 0..<300 where g.barrels.contains(where: { !$0.explosive && $0.moving }) { g.update(dt: dt, playerCmd: UserCmd(yaw: p.yaw, pitch: p.pitch)) }
        for j in g.barrels.indices where !g.barrels[j].explosive {
            let b = g.barrels[j]
            g.applyBarrelPush(prop: b.prop, offset: b.offset, vel: .zero, turn: b.turn, spin: 0)
        }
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
            check("barrels: its shape for bullets as drawn too", g.world.castShotMeshes(origin: now.center + float3(0, 3, 0), dir: float3(0, -1, 0), maxT: 3.1).map { abs($0.position.y - now.box.max.y) < 0.05 } ?? false)
        }

        // One use a match: still gone the next round, back for the next match.
        let blown = g.barrels.filter(\.blown).count
        g.startRound()
        check("barrels: gone for the rest of the match", g.barrels.filter(\.blown).count == blown && !g.world.overlaps(inside), "\(blown) blown")
        g.startMatch()
        let allProps = Set(g.barrels.map { Int32($0.prop) })
        check("barrels: a new match brings them all back where they stood, whole", g.barrels.allSatisfy { !$0.blown && $0.hits == 0 && $0.offset == .zero && $0.dents.isEmpty && $0.tilt == 0 }
              && g.world.overlaps(inside) && g.world.damage.current.gone == allProps && g.barrels.filter(\.explosive).count == count
              && g.world.castShotMeshes(origin: middle + float3(0, 3, 0), dir: float3(0, -1, 0), maxT: 3.1) != nil)

        // Bullet size, dents, tipping over and rolling (`Barrels.swift`).
        if let (k, d) = shove { knockAbout(g, k, d, p, check) }
    }

    /// A plain barrel with clear ground toward `d`, shot from the other side.
    private static func knockAbout(_ g: Game, _ k: Int, _ d: float3, _ p: Soldier, _ report: (String, Bool, String) -> Void) {
        func check(_ name: String, _ ok: Bool, _ detail: String = "") { report(name, ok, detail) }
        let dt: Float = 1 / 60
        func settle(_ frames: Int) { for _ in 0..<frames { g.update(dt: dt, playerCmd: UserCmd(yaw: p.yaw, pitch: p.pitch)) } }
        func still() {
            g.barrels[k].vel = .zero
            g.barrels[k].spin = 0
        }
        /// Where a ray toward the barrel along `dir`, at `height` up it and `side` across, meets it as bullets do.
        func surface(_ height: Float, side: Float = 0, along dir: float3? = nil) -> RayHit? {
            let b = g.barrels[k]
            let way = dir ?? d
            let across = normalize(cross(way, float3(0, 1, 0)))
            let from = float3(b.center.x, b.box.min.y + height, b.center.z) - way * 2 + across * side
            return g.world.castShotMeshes(origin: from, dir: way, maxT: 3)
        }
        let h = g.barrels[k].box.max.y - g.barrels[k].box.min.y

        // How hard a round shoves: by its momentum.
        guard let low = surface(0.18, side: -0.12), let low2 = surface(0.18, side: 0.12) else {
            check("barrels: its shape for bullets is there", false, "")
            return
        }
        g.shootBarrel(at: low.position, dir: d, normal: low.normal, weapon: .pistol, by: p)
        let pistol = length(g.barrels[k].vel)
        still()
        g.shootBarrel(at: low2.position, dir: d, normal: low2.normal, weapon: .fal, by: p)
        let fal = length(g.barrels[k].vel)
        still()
        check("barrels: a heavier, faster round shoves harder", fal > pistol * 1.6,
              String(format: "%.2f m/s from the P9, %.2f from the FAL", pistol, fal))
        let dents = g.barrels[k].dents
        check("barrels: and dents deeper and wider", dents.count == 2 && dents[1].depth > dents[0].depth * 1.3 && dents[1].radius > dents[0].radius,
              dents.map { String(format: "%.1f cm deep, %.1f wide", $0.depth * 100, $0.radius * 200) }.joined(separator: "; "))
        check("bullet holes: the size of the round", WeaponDef.def(.heavyPistol).holeSize > WeaponDef.def(.rifle).holeSize
              && WeaponDef.def(.rifle).holeSize > WeaponDef.def(.carbine).holeSize)

        // Bullets meet it dented: the same ray goes in further.
        if let again = surface(0.18, side: 0.12) {
            check("barrels: bullets meet a dent as it is drawn", length(again.position - low2.position) > dents[1].depth * 0.5,
                  String(format: "%.1f cm further in", length(again.position - low2.position) * 100))
        }

        // A pistol round high on it rocks it and it settles back on its base.
        guard let top = surface(h * 0.92) else { return }
        g.shootBarrel(at: top.position, dir: d, normal: top.normal, weapon: .pistol, by: p)
        var most: Float = 0
        for _ in 0..<120 {
            settle(1)
            most = Swift.max(most, g.barrels[k].tilt)
        }
        check("barrels: a pistol round high on one rocks it, and it settles back", most > 0.02 && g.barrels[k].tilt == 0 && !g.barrels[k].moving,
              String(format: "rocked %.0f degrees", most * 180 / .pi))

        // A FAL round high on it tips it over, onto its side, the way the round went.
        still()
        let before = g.barrels[k].center
        guard let top2 = surface(h * 0.92) else { return }
        g.shootBarrel(at: top2.position, dir: d, normal: top2.normal, weapon: .fal, by: p)
        settle(120)
        let fallen = g.barrels[k]
        let lyingHeight = fallen.box.max.y - fallen.box.min.y
        check("barrels: a FAL round high on one tips it onto its side", fallen.lying && lyingHeight < h * 0.85,
              String(format: "tipped %.0f degrees, %.2f m tall now, %.2f standing", fallen.tilt * 180 / .pi, lyingHeight, h))
        check("barrels: the way the round went", dot(fallen.center - before, d) > h * 0.25,
              String(format: "%.2f m on", dot(fallen.center - before, d)))
        let cover = AABB(min: fallen.center + float3(-0.05, lyingHeight * 0.5 - 0.05, -0.05), max: fallen.center + float3(0.05, lyingHeight * 0.5 + 0.1, 0.05))
        check("barrels: lying, its collision is low", !g.world.overlaps(AABB(min: cover.min + float3(0, 0.12, 0), max: cover.max + float3(0, 0.3, 0)))
              && g.world.overlaps(AABB(min: fallen.center - float3(0.05, 0.05, 0.05), max: fallen.center + float3(0.05, 0.05, 0.05))))
        let downOnto = g.world.castShotMeshes(origin: fallen.center + float3(0, 2, 0), dir: float3(0, -1, 0), maxT: 3)
        check("barrels: and so is its shape for bullets", downOnto.map { abs($0.position.y - fallen.box.max.y) < 0.06 } ?? false,
              String(format: "met at %.2f, its top %.2f", downOnto?.position.y ?? -1, fallen.box.max.y))

        // On its side, shot across its length, it rolls. (Laid on open, level ground for it: where it fell may be
        // against something.)
        still()
        let axis = float3(fallen.tipDir.x, 0, fallen.tipDir.y)
        let across = normalize(cross(axis, float3(0, 1, 0)))
        var open: float3?
        let home = g.map.props[g.barrels[k].prop].position
        search: for ring in 1...12 {
            for a in 0..<(ring * 6) {
                let ang = Float(a) / Float(ring * 6) * 2 * .pi
                let q = home + float3(cos(ang), 0, sin(ang)) * (Float(ring) * 1.5)
                let y = g.world.groundHeight(at: q + float3(0, 1.5, 0))
                let spot = float3(q.x, y, q.z)
                let level = [float3(1.6, 0, 1.6), float3(-1.6, 0, 1.6), float3(1.6, 0, -1.6), float3(-1.6, 0, -1.6)].allSatisfy {
                    abs(g.world.groundHeight(at: spot + $0 + float3(0, 1.5, 0)) - y) < 0.08
                }
                guard level, !g.world.overlaps(AABB(min: spot + float3(-1.8, 0.1, -1.8), max: spot + float3(1.8, 1.4, 1.8))) else { continue }
                open = spot
                break search
            }
        }
        if let open {
            let lay = g.barrels[k]
            g.applyBarrelPush(prop: lay.prop, offset: open - home - axis * (lyingHeight * 0.5) + float3(0, 0.02, 0), vel: .zero, turn: lay.turn,
                              spin: 0, tilt: Game.barrelLying, tiltVel: 0, tipDir: lay.tipDir)
            settle(5)
        }
        let roll: float3? = open == nil ? nil : across
        if let roll {
            let start = g.barrels[k].center, turn0 = g.barrels[k].turn
            if let side = g.world.castShotMeshes(origin: start - roll * 2, dir: roll, maxT: 3) {
                g.shootBarrel(at: side.position, dir: roll, normal: side.normal, weapon: .pistol, by: p)
                settle(150)
                let moved = dot(g.barrels[k].center - start, roll)
                let turned = abs(g.barrels[k].turn - turn0)
                let radius = lyingHeight * 0.5
                check("barrels: on its side, shot across, it rolls", moved > 0.3 && abs(turned * radius - moved) < moved * 0.35,
                      String(format: "%.2f m, turning %.0f degrees (%.2f m round)", moved, turned * 180 / .pi, turned * radius))
            }
        } else {
            check("barrels: open ground to roll one on", false, "")
        }
    }
}
