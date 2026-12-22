import Foundation
import simd

/// `--mech-test`, RAIJIN (`MechRaijin.swift`):
/// - its state crosses the network, and its parts file agrees with the game's numbers;
/// - it is between SYLVARA's height and the first mech's, with 8,000 armour;
/// - a station sells it for $18,000, with its four lines at Mk I;
/// - Fire, again and again, cuts a combo of three where it stands: down, left and right, hurting the mech in front of it.
///   At Mk III, six: those, down into a crouch, an upswing that snaps it into the air, and a smash down all round where
///   it lands;
/// - damage to mechs charges its core, and nothing else does;
/// - charged, the grenade key fires the beam: 2,000 every half second to a mech in it, a building in its way torn through,
///   spent after 8 s;
/// - the sights key holds it on guard, turning half of what its blade can; charged, Melee heals it whole;
/// - Crouch takes it into the void: unseen, untouchable, quicker, unable to strike, for 4 s or until Crouch again; Jump jumps it.
extension MechTest {
    static func raijinChecks(game: Game, map: GameMap, me: Soldier, fighters: [Soldier], station: BuyStation, check: (String, Bool, String) -> Void) {
        let dt: Float = 1 / 60
        let k = Mech.size
        func put(_ s: Soldier, _ p: float3) {
            s.pos = float3(p.x, map.world.groundHeight(at: p + float3(0, 2, 0), radius: 0.2), p.z)
            s.vel = .zero
            s.kit.aboard = false
            s.onGround = true
            s.motion = Motion()
        }
        func step(_ seconds: Float, cmd: UserCmd? = nil) {
            for _ in 0..<Int((seconds / dt).rounded()) {
                game.royale?.phase = .live
                game.update(dt: dt, playerCmd: cmd ?? UserCmd(yaw: me.yaw, pitch: me.pitch))
            }
        }
        func revive(_ s: Soldier) {
            s.alive = true
            s.health = 100
            s.kit = RoyaleKit()
            s.vinedBy = nil
        }
        func stand(_ who: Mech, at p: float3) {
            who.pos = float3(p.x, game.mechGround(p + float3(0, 3, 0)), p.z)
            who.vel = .zero
        }

        // MARK: the network

        do {
            var n = MechNet()
            n.id = 15; n.kind = Mech.Kind.raijin.rawValue; n.health = 8000
            var r = RaijinNet()
            r.step = 3; r.moveT = 41; r.healT = 37; r.laserT = 612; r.voidT = 317; r.voidCool = 141; r.charge = 200; r.flash = 9; r.guardK = 140
            n.raijin = r
            n.features = Mech.Features([.armor, .cannon, .combo, .sword]).rawValue
            var w = ByteWriter(kind: .snapshot)
            n.encode(&w)
            var rd = ByteReader(w.data)
            _ = (rd.u32(), rd.u8(), rd.u8())
            check("RAIJIN's combo, void, guard, healing, beam and charge cross the network in a mech's state",
                  MechNet(&rd) == n && rd.ok && rd.remaining == 0, "")
        }

        // MARK: its parts

        if let parts = MechLook.manifest(.raijin) {
            let s = Mech.Spec.raijin
            func near(_ a: float3?, _ b: float3) -> Bool { a.map { length($0 - b / k) < 2e-3 } ?? false }
            func nearRaw(_ a: float3?, _ b: float3) -> Bool { a.map { length($0 - b) < 2e-3 } ?? false }
            let missing = MechLook.needed(.raijin).filter { parts[$0] == nil }
            let joints = near(parts["pelvis"]?.points["hipR"], float3(s.hipHalf, 0, 0)) && near(parts["pelvis"]?.points["waist"], float3(0, s.waist, 0))
                && near(parts["torso"]?.points["shoulderR"], s.shoulder) && near(parts["torso"]?.points["eye"], s.cockpit)
                && near(parts["thigh"]?.points["knee"], float3(0, -s.thigh, 0)) && near(parts["shin"]?.points["ankle"], float3(0, -s.shin, 0))
                && nearRaw(parts["upper_arm_r"]?.points["elbow"], float3(0, -Mech.raijinUpperArm, 0))
                && nearRaw(parts["forearm_r"]?.points["grip"], float3(0, -Mech.raijinForearm, 0))
                && nearRaw(parts["katana"]?.points["tip"], float3(0, 0, -Mech.katanaTip))
                && nearRaw(parts["torso"]?.points["core"], Mech.raijinCore)
            check("RAIJIN's parts are all made, and their joints are where the game poses them", missing.isEmpty && joints,
                  missing.isEmpty ? "\(parts.count) parts" : "missing \(missing.joined(separator: ", "))")
        } else {
            check("RAIJIN's parts file is there", false, "")
        }

        // MARK: its size

        let rs = Mech.Spec.raijin
        check("it stands between SYLVARA's height and the first mech's, with 8,000 armour",
              rs.height > Mech.Spec.sylvara.height && rs.height < Mech.Spec.standard.height && rs.maxHealth == 8000,
              String(format: "%.1f m between %.1f and %.1f", rs.height, Mech.Spec.sylvara.height, Mech.Spec.standard.height))

        // MARK: buying

        guard game.royale != nil else { return }
        game.mechs.removeAll()
        game.projectiles.removeAll()
        for s in game.soldiers where s.npc { s.alive = false }
        revive(me)
        me.mechID = nil
        put(me, station.pos + float3(sin(station.yaw), 0, cos(station.yaw)) * 1.5)
        me.money = 0
        let rows = game.royaleShop(for: me)
        check("a station sells RAIJIN beside the others, for $18,000", rows.contains { $0.item == .raijin && $0.price == 18000 && $0.code == 91 },
              rows.filter { $0.item.mechKind != nil }.map { "\($0.name) $\($0.price)" }.joined(separator: ", "))
        me.money = Game.maxMoney
        guard game.royaleBuy(RoyaleShopItem.raijin.rawValue, me), let m = game.mechs.first, m.isRaijin else {
            check("with the money, a RAIJIN is sold at a station", false, "")
            return
        }
        let owned = game.royaleShop(for: me)
        let lines = owned.filter { [.raijinCore, .raijinCombo, .raijinBlade, .raijinArmor].contains($0.item) }
        check("then its core, combo, blade and armour, a mark at a time", lines.count == 4,
              owned.filter { $0.item.mechFeature != nil }.map { "\($0.name) $\($0.price)" }.joined(separator: ", "))
        step(game.dropWait + 0.3)
        // Out in the open, away from the station and the buildings round it.
        var open = station.pos + float3(sin(station.yaw), 0, cos(station.yaw)) * 40
        for r: Float in [40, 80, 120, 160, 220, 300] {
            var found = false
            for a in stride(from: Float(0), to: 2 * .pi, by: 0.4) {
                let c = station.pos + float3(cos(a), 0, sin(a)) * r
                let g = game.mechGround(c + float3(0, 3, 0))
                let ok = (0..<12).allSatisfy { j -> Bool in
                    let b = Float(j) / 12 * 2 * .pi
                    let q = c + float3(cos(b), 0, sin(b)) * 26
                    return !game.mechBlocked(float3(q.x, g, q.z), .raijin) && abs(game.mechGround(q + float3(0, 3, 0)) - g) < 1.5
                } && !game.mechBlocked(float3(c.x, g, c.z), .raijin)
                if ok { open = float3(c.x, g, c.z); found = true; break }
            }
            if found { break }
        }
        stand(m, at: open)
        put(me, m.pos + float3(cos(m.yaw), 0, -sin(m.yaw)) * (m.spec.radius + 1.5))
        var use = UserCmd(yaw: me.yaw, pitch: 0)
        use.use = true
        step(0.1, cmd: use)
        step(0.1)
        step(m.spec.embarkTime)
        check("Use beside it climbs in: all 8,000 of its armour, its core, combo and blade at Mk I", me.mechID == m.id && m.health == 8000
              && m.features == [.armor, .cannon, .combo, .sword] && m.comboLength == 3, "health \(Int(m.health)), \(m.comboLength) moves")
        let standing = game.pose(of: m)
        let top = m.shapes(standing).map { Swift.max($0.a.y, $0.b.y) + $0.r }.max() ?? 0
        check("standing, it is as tall as it says", abs(top - m.pos.y - m.spec.height) < m.spec.height * 0.15,
              String(format: "%.1f m", top - m.pos.y))

        // Climbing out: the way in played backward (`MechBoardingRaijin.swift`): it kneels and bows, the katana aside,
        // the bowl tips up and the face drops, its hand lifts them out and sets them down, and they walk clear of it.
        // Then in again, for what follows.
        do {
            step(0.2)
            var out = UserCmd(yaw: me.yaw, pitch: 0)
            out.use = true
            step(0.1, cmd: out)
            check("RAIJIN: Use in the seat begins climbing out, still its pilot while its hand lifts them out",
                  m.leaving && m.pilot == me.id && me.mechID == m.id, "")
            var lid: Float = 0, face: Float = 0, knelt: Float = 0, aside: Float = 0, lifted: Float = 0
            for _ in 0..<Int(m.spec.embarkTime * Mech.leaveTimeScale * 0.9 * 60) {
                step(1.0 / 60)
                let leaves = Game.raijinLeaves(m)
                lid = Swift.max(lid, leaves.lid)
                face = Swift.max(face, leaves.face)
                knelt = Swift.max(knelt, m.states.kneel)
                aside = Swift.max(aside, m.raijinSwordAside)
                if let feet = game.boardingState(m, game.pose(of: m, boarding: false)).boarding.feet {
                    lifted = Swift.max(lifted, feet.y - m.pos.y)
                }
            }
            step(m.spec.embarkTime * Mech.leaveTimeScale * 0.1 + 0.4)
            let ground = map.world.groundHeight(at: me.pos + float3(0, 3, 0), radius: 0.3)
            let apart = length(float2(me.pos.x - m.pos.x, me.pos.z - m.pos.z))
            check("on the way out its bowl tips up and its face drops, it kneels with the katana aside, and its hand carries them down",
                  lid > Mech.raijinLidOpen * 0.9 && face > Mech.raijinFaceOpen * 0.9 && knelt > 0.9 && aside > 0.9 && lifted > 4,
                  String(format: "bowl %.0f°, face %.0f°, kneel %.2f, katana aside %.2f, carried %.1f m up", lid * 180 / .pi,
                         face * 180 / .pi, knelt, aside, lifted))
            check("then they stand on the ground clear of its hand, out, where its way out walks them",
                  me.mechID == nil && m.pilot == nil && !m.leaving && me.alive && abs(me.pos.y - ground) < 0.3
                  && apart > m.spec.radius + 2.5 && apart < m.spec.radius + 14,
                  String(format: "%.1f m from it, %.2f m off the ground", apart, me.pos.y - ground))
            put(me, m.pos + float3(cos(m.yaw), 0, -sin(m.yaw)) * (m.spec.radius + 1.5))
            step(0.1, cmd: use)
            step(0.1)
            step(m.spec.embarkTime)
            check("and Use beside it lifts them in again", me.mechID == m.id && m.pilot == me.id && m.embarkT >= 1 && !m.leaving, "")
        }

        let foes = fighters.filter { $0.squad != me.squad }
        let rival = foes.count > 5 ? foes[5] : foes[0]
        revive(rival)
        rival.brain = nil
        put(rival, raijinParking(station))
        func face(_ yaw: Float) {
            m.yaw = yaw
            m.legYaw = yaw
            me.yaw = yaw
        }
        func cmd(_ set: (inout UserCmd) -> Void = { _ in }) -> UserCmd {
            var c = UserCmd(yaw: m.yaw, pitch: 0)
            set(&c)
            return c
        }
        func press(_ set: (inout UserCmd) -> Void, then seconds: Float) {
            game.royale?.phase = .live
            game.update(dt: dt, playerCmd: cmd(set))
            step(seconds, cmd: cmd())
        }
        let yaw0 = m.yaw
        let fwd = float3(-sin(yaw0), 0, -cos(yaw0)), right = float3(cos(yaw0), 0, -sin(yaw0))
        func enemyMech(_ id: Int, _ kind: Mech.Kind, at p: float3, yaw: Float) -> Mech {
            let o = Mech(id: id, owner: rival.id, squad: rival.squad, at: p, yaw: yaw, kind: kind)
            o.dropT = 0
            stand(o, at: p)
            game.mechs.append(o)
            return o
        }

        // MARK: the combo

        do {
            let o = enemyMech(101, .seeker, at: m.pos + fwd * 13, yaw: yaw0 + .pi)
            o.health = 20000
            face(yaw0)
            let before = o.health
            let from = m.pos
            var rose: Float = 0, aloft: Float = 0
            var steps: [Int] = []
            // Pressed again each time a move is cutting, as a player chains it.
            for _ in 0..<Int(3 / dt) {
                let press = m.raijin.moveT <= 0 || m.raijin.moveT > 0.1
                var c = cmd()
                c.fire = press && !m.raijin.fireHeld
                game.royale?.phase = .live
                game.update(dt: dt, playerCmd: c)
                rose = Swift.max(rose, m.pos.y - game.mechGround(m.pos))
                if m.raijin.moveT > 0 && m.pos.y > game.mechGround(m.pos) + 0.3 { aloft += dt }
                if m.raijin.moveT > 0 && steps.last != m.raijin.step { steps.append(m.raijin.step) }
                // Back where it was, the mech it fights kept in front of it.
                if steps.count >= 3 && m.raijin.moveT <= 0 { break }
            }
            let slid = length(float2(m.pos.x - from.x, m.pos.z - from.z))
            check("Fire, again and again, chains three moves at Mk I and no more", steps == [0, 1, 2], "\(steps)")
            check("down, left and right: all cut where it stands, on the ground", abs(slid) < 2.5 && rose < 0.5 && aloft == 0,
                  String(format: "%.1f m moved, %.1f m up", slid, rose))
            let dealt = before - o.health
            check("its cuts hurt the mech in front of it", dealt >= Mech.raijinVsMech * 2, String(format: "%.0f", dealt))
            check("and every bit of that charges its core", abs(m.raijin.charge - dealt / Mech.coreCharge) < 0.01,
                  String(format: "%.3f for %.0f", m.raijin.charge, dealt))
            game.mechs.removeAll { $0 === o }
        }

        // MARK: damage to people charges nothing

        do {
            stand(m, at: open)
            face(yaw0)
            step(0.6, cmd: cmd())
            m.raijin.charge = 0
            revive(rival)
            put(rival, m.pos + fwd * 10)
            press({ $0.fire = true }, then: Mech.raijinMoves[0].time + 0.1)
            check("cutting down someone on foot charges nothing", m.raijin.charge == 0 && rival.health < 100,
                  String(format: "%.3f, they have %.0f", m.raijin.charge, rival.health))
            revive(rival)
            put(rival, raijinParking(station))
            step(Mech.comboRest + 0.1, cmd: cmd())
        }

        // MARK: the upswing and the smash

        do {
            game.fitNextMark(m, .combo)
            game.fitNextMark(m, .combo)
            check("its COMBO at Mk III: six moves", m.comboLength == 6, "\(m.comboLength)")
            stand(m, at: open)
            face(yaw0)
            step(0.5, cmd: cmd())
            // A mech in front for the cuts to strike (a combo goes on only while it strikes someone), and someone on foot
            // just behind it, out of every cut's way but in the smash's, all round where it lands.
            let block = enemyMech(102, .seeker, at: m.pos + fwd * 11, yaw: yaw0 + .pi)
            block.health = 1e7
            defer { game.mechs.removeAll { $0 === block } }
            revive(rival)
            put(rival, m.pos - fwd * 4.5)
            let target = rival.pos
            var hitBefore: Float = 100
            let from = m.pos
            var steps: [Int] = []
            var top: Float = 0, aloft: Float = 0, rest: Float = 0
            var crouched: Float = 0
            var smashShook = false
            for _ in 0..<Int(5 / dt) {
                var c = cmd()
                c.fire = !m.raijin.fireHeld && (m.raijin.moveT <= 0 || m.raijin.moveT > 0.1)
                game.royale?.phase = .live
                game.update(dt: dt, playerCmd: c)
                rival.pos = target
                rival.vel = .zero
                block.pos = float3(m.pos.x, block.pos.y, m.pos.z) + fwd * 11
                block.vel = .zero
                let up = m.pos.y - game.mechGround(m.pos)
                top = Swift.max(top, up)
                if m.raijin.moveT > 0 && up > 0.3 { aloft += dt }
                if m.raijin.moveT > 0 && m.raijin.step < 4 && up > 0.3 { rest += dt }
                if m.raijin.step == 3 && m.raijin.moveT > 0 { crouched = Swift.max(crouched, m.raijinLow) }
                if m.raijin.step < 5 { hitBefore = rival.health }
                if m.raijin.step == 5 && m.raijin.slammed { smashShook = true }
                if m.raijin.moveT > 0 && steps.last != m.raijin.step { steps.append(m.raijin.step) }
                if steps.count >= 6 && m.raijin.moveT <= 0 { break }
            }
            let moved = length(float2(m.pos.x - from.x, m.pos.z - from.z))
            check("at Mk III it chains all six: down, left, right, down, the upswing and the smash", steps == [0, 1, 2, 3, 4, 5], "\(steps)")
            check("the first four keep it on the ground, the fourth down into a crouch", rest == 0 && crouched > 0.6,
                  String(format: "%.2f s off the ground, %.2f low", rest, crouched))
            check("the upswing snaps it up and the smash slams it back down, quick", top > Mech.hopHeight * 0.7 && aloft < 0.7,
                  String(format: "%.1f m up, %.2f s off the ground", top, aloft))
            check("and the smash comes down where it stands, all round it", smashShook && moved < 3 && hitBefore >= 100 && (!rival.alive || rival.health < 100),
                  String(format: "moved %.1f m; behind it they had %.0f before the smash, %.0f after", moved, hitBefore, rival.health))
            revive(rival)
            put(rival, raijinParking(station))
        }

        // MARK: the beam

        do {
            stand(m, at: open)
            face(yaw0)
            step(Mech.comboRest + 0.2, cmd: cmd())
            m.raijin.charge = 0.99
            press({ $0.grenade = true }, then: 0.1)
            check("its core not quite charged: the grenade key fires nothing", m.raijin.laserT == 0 && m.raijin.healT == 0, "")
            // As it comes (CORE Mk I) the charge only heals it, whichever key; the beam comes with the first upgrade.
            check("it comes with CORE Mk I, and no beam", m.mark(.cannon) == 1 && !m.raijinLaser, "Mk \(m.mark(.cannon))")
            m.health = 3000
            m.raijin.charge = 1
            press({ $0.grenade = true }, then: Mech.raijinHealTime * 0.5)
            let halfway = m.health
            step(Mech.raijinHealTime * 0.5 + 0.1, cmd: cmd())
            check("charged at CORE Mk I, the grenade key heals it whole instead, over a moment; no beam",
                  m.raijin.laserT == 0 && abs(halfway - 5500) < 400 && m.health == m.maxHealth && m.raijin.charge == 0,
                  String(format: "%.0f halfway, %.0f of %.0f after", halfway, m.health, m.maxHealth))
            game.fitNextMark(m, .cannon)
            m.health = 3000
            m.raijin.charge = 1
            press({ $0.melee = true }, then: Mech.raijinHealTime + 0.1)
            check("at CORE Mk II the melee key still heals it whole", m.raijin.laserT == 0 && m.health == m.maxHealth && m.raijin.charge == 0,
                  String(format: "%.0f", m.health))
            check("and it has its beam", m.raijinLaser && m.beamTime == 8, String(format: "%.0f s", m.beamTime))
            let o = enemyMech(102, .seeker, at: m.pos + fwd * 70, yaw: yaw0 + .pi)
            o.health = 20000
            m.raijin.charge = 1
            // Aimed at its middle.
            let aimAt = o.pos + float3(0, o.spec.hipHeight, 0)
            let a = Mech.aim(at: aimAt, from: m, yaw: yaw0)
            var fire = UserCmd(yaw: a.yaw, pitch: a.pitch)
            fire.grenade = true
            game.royale?.phase = .live
            game.update(dt: dt, playerCmd: fire)
            let firing = m.raijin.laserT > 0
            // Held on target, as a hand on the mouse holds it: its recoil throws the view about each step (up, and
            // left and right), and the beam goes where the view looks.
            var climbed: Float = 0, left: Float = 0, right: Float = 0, offView: Float = 0
            for _ in 0..<Int(2.02 / dt) {
                game.royale?.phase = .live
                game.update(dt: dt, playerCmd: UserCmd(yaw: a.yaw, pitch: a.pitch))
                climbed += Swift.max(me.pitch - a.pitch, 0)
                let aside = wrapAngle(a.yaw - me.yaw)
                left = Swift.min(left, aside); right = Swift.max(right, aside)
                let (from, to) = game.beamLine(m)
                offView = Swift.max(offView, acos(simd_clamp(dot(normalize(to - from), normalize(game.mechAim(m) - from)), -1, 1)))
            }
            check("its recoil kicks its pilot's view, up and to both sides, for the hand to hold", climbed > 0 && left < -1e-4 && right > 1e-4,
                  String(format: "up %.4f in all, aside %.4f to %.4f rad", climbed, left, right))
            check("and the beam goes where the view looks", offView < 0.001, String(format: "%.4f rad off", offView))
            let took = 20000 - o.health
            check("charged, the grenade key fires the beam", firing, "")
            check("400 every tenth of a second (2,000 a half second) to a mech in it", took >= 19 * Mech.beamDamage && took <= 21 * Mech.beamDamage + 1
                  && took.truncatingRemainder(dividingBy: Mech.beamDamage) < 1, String(format: "%.0f in 2 s", took))
            check("and nothing it does charges it again", m.raijin.charge < 1, String(format: "%.2f", m.raijin.charge))
            step(m.beamTime - 2, cmd: UserCmd(yaw: a.yaw, pitch: a.pitch))
            check("spent after 8 s", m.raijin.laserT == 0 && m.raijin.charge == 0, String(format: "%.2f s", m.raijin.laserT))
            game.mechs.removeAll { $0 === o }
        }

        // MARK: the beam through a building

        var wall: (at: float3, n: float3, from: float3)?
        if let city = map.city {
            for b in city.boxes where wall == nil && Game.isWallBox(b) && b.flags & CityBox.interior == 0 {
                let sz = b.max - b.min
                guard sz.y > 2.4, Swift.max(sz.x, sz.z) > 1.8, Swift.min(sz.x, sz.z) < 1, length(b.center - m.pos) < 2500 else { continue }
                let sides = sz.x < sz.z ? [float3(1, 0, 0), float3(-1, 0, 0)] : [float3(0, 0, 1), float3(0, 0, -1)]
                for n in sides where wall == nil {
                    var at = b.center
                    if n.x > 0 { at.x = b.max.x } else if n.x < 0 { at.x = b.min.x } else if n.z > 0 { at.z = b.max.z } else { at.z = b.min.z }
                    let from = at + n * 40
                    let g = game.mechGround(from + float3(0, 3, 0))
                    guard abs(b.min.y - g) < 1.5, LevelGround.unevenness(map.world, at, reach: 20) < 1, !game.mechBlocked(float3(from.x, g, from.z), .raijin) else { continue }
                    at.y = g + 6
                    guard game.structureAlong(at + n * 3, at - n * 0.5, within: 0.5) != nil,
                          game.structureAlong(from + float3(0, 8, 0), at + n * 4, within: 0.5) == nil else { continue }
                    wall = (at, n, float3(from.x, g, from.z))
                }
            }
        }
        if let w = wall {
            stand(m, at: w.from)
            face(atan2(w.n.x, w.n.z))
            let a = Mech.aim(at: w.at, from: m, yaw: m.yaw)
            step(0.3, cmd: UserCmd(yaw: a.yaw, pitch: a.pitch))
            let holes = game.world.damage.current.holes.count
            let hurt = game.collapse.hurt.values.reduce(0, +)
            let down = game.world.damage.current.down.count
            m.raijin.charge = 1
            var fire = UserCmd(yaw: a.yaw, pitch: a.pitch)
            fire.grenade = true
            game.royale?.phase = .live
            game.update(dt: dt, playerCmd: fire)
            step(1.6, cmd: UserCmd(yaw: a.yaw, pitch: a.pitch))
            let made = game.world.damage.current.holes.count - holes
            let struck = game.collapse.hurt.values.reduce(0, +) - hurt
            let fell = game.world.damage.current.down.count - down
            check("the beam tears through a building in its way", made >= 1 && (struck > 0 || fell > 0),
                  String(format: "%d holes, %.0f hurt, %d parts down", made, struck, fell))
            m.raijin.laserT = 0
            m.raijin.charge = 0
        } else {
            check("a building to fire the beam through", false, "none found")
        }

        // MARK: a combo that meets no one, and the guard

        do {
            stand(m, at: open)
            face(yaw0)
            step(Mech.comboRest + 0.2, cmd: cmd())
            var steps: [Int] = []
            for _ in 0..<Int(2 / dt) {
                let press = m.raijin.moveT <= 0 || m.raijin.moveT > 0.1
                var c = cmd()
                c.fire = press && !m.raijin.fireHeld && steps.count < 3
                game.royale?.phase = .live
                game.update(dt: dt, playerCmd: c)
                if m.raijin.moveT > 0 && (steps.last != m.raijin.step || m.raijin.moveT < dt * 1.5) { steps.append(m.raijin.step) }
            }
            check("a cut that strikes no one is never followed: only ever the first move", !steps.isEmpty && steps.allSatisfy { $0 == 0 },
                  "\(steps)")

            step(0.4, cmd: cmd { $0.katanaGuard = true })
            let up = m.raijin.guardK
            m.health = 8000
            game.damageMech(m, 1000, by: rival, at: m.pos + float3(0, m.spec.hipHeight, 0), zoned: false, parry: true)
            let parried = 8000 - m.health
            m.health = 8000
            game.damageMech(m, 1000, by: rival, at: m.pos + float3(0, m.spec.hipHeight, 0))
            let blast = 8000 - m.health
            check("the sights key held puts it on guard: half of a bullet or a blade turned, none of a blast", up >= 1
                  && abs(parried - 500) < 1 && abs(blast - 1000) < 1, String(format: "guard %.2f, %.0f and %.0f of 1000", up, parried, blast))
            step(0.4, cmd: cmd())
            m.health = 8000
            game.damageMech(m, 1000, by: rival, at: m.pos + float3(0, m.spec.hipHeight, 0), parry: true)
            check("and off guard, all of it", abs(8000 - m.health - 1000) < 1, String(format: "%.0f", 8000 - m.health))
            m.health = m.maxHealth
        }

        // MARK: a cut through a building

        // (The nearest building still whole, of a few storeys: not one the beam has been through.)
        let downNow = game.world.damage.current.down
        if let city = game.map.city?.structure, !game.buildingsStand,
           let b = city.buildings.indices.filter({ i in
               let bd = city.buildings[i]
               return !bd.piece && bd.parts.count >= 12 && bd.bounds.max.y - bd.bounds.min.y > 9 && !bd.parts.contains { downNow.contains($0) }
                   && length(bd.bounds.center - open) < 600
           }).min(by: { length(city.buildings[$0].bounds.center - open) < length(city.buildings[$1].bounds.center - open) }) {
            let box = city.buildings[b].bounds
            let c = box.center
            var away = float3(open.x - c.x, 0, open.z - c.z)
            away = length(away) > 0.1 ? normalize(away) : float3(1, 0, 0)
            let half = Swift.max(box.max.x - box.min.x, box.max.z - box.min.z) * 0.5
            let spot = float3(c.x, 0, c.z) + away * (half + m.spec.radius + 4)
            // Out of the blade's reach, nothing.
            let far = spot + away * 8
            stand(m, at: float3(far.x, game.mechGround(far), far.z))
            face(atan2(away.x, away.z))
            let untouched = game.world.damage.current.down.count
            m.raijin.step = 0
            game.raijinStrike(me, m)
            step(1.5, cmd: cmd())
            check("a cut that doesn't reach a building leaves it standing", game.world.damage.current.down.count == untouched,
                  "\(game.world.damage.current.down.count - untouched) parts down")
            stand(m, at: float3(spot.x, game.mechGround(spot), spot.z))
            face(atan2(away.x, away.z))
            let before = game.world.damage.current.down.count
            m.raijin.step = 0
            game.raijinStrike(me, m)
            step(3, cmd: cmd())
            let after = game.world.damage.current.down.count
            let whole = city.buildings[b].parts.count
            check("one cut breaks the building in front of it: its ground storey cut through, and what stood on it after", after >= before + whole / 3,
                  "\(after - before) of its \(whole) parts down")
            stand(m, at: open)
        }

        // MARK: the void and the jump

        do {
            stand(m, at: open)
            face(yaw0)
            m.raijin.voidCool = 0
            m.raijin.charge = 0
            step(0.3, cmd: cmd())
            let foe = enemyMech(105, .seeker, at: m.pos + fwd * 40, yaw: yaw0 + .pi)
            let run = cmd { $0.forward = 1; $0.sprint = true }
            step(1.2, cmd: run)
            let running = m.speed
            // Running hard, the katana in its right hand alone, its point dragging along the ground.
            var heights: [Float] = [], hands: Float = 0, bent: Float = 0, outs: [Float] = []
            var elbows: [Float] = [], swing: [(hand: Float, foot: Float)] = []
            for _ in 0..<Int(0.8 / dt) {
                game.royale?.phase = .live
                game.update(dt: dt, playerCmd: run)
                guard m.speed > m.spec.walkSpeed + 6 else { continue }
                let tip = m.katana(game.pose(of: m)).tip
                heights.append(tip.y - game.mechGround(tip))
                hands = Swift.max(hands, m.raijinHold.twoHands)
                // Arm and blade one line: the bend from the shoulder's line to the blade's, and how far out from its
                // side the line leans, seen from behind (out to its right against straight down).
                let p = game.pose(of: m), blade = m.katana(p)
                let shoulder = p.armR.transformPoint(.zero)
                let fistR = p.fore[0].transformPoint(float3(0, -Mech.raijinForearm * Mech.size, 0))
                let arm = normalize(blade.tip - shoulder), sword = normalize(blade.tip - blade.grip)
                // (From the shoulder to the fist, against the blade: the elbow and the wrist both.)
                bent = Swift.max(bent, acos(simd_clamp(dot(normalize(fistR - shoulder), sword), -1, 1)))
                let right = float3(cos(m.yaw), 0, -sin(m.yaw))
                outs.append(atan2(dot(arm, right), -arm.y))
                // The left arm: its elbow's bend, and how far forward its fist is against how far forward its foot is.
                let upperL = normalize(p.armL.transformDir(float3(0, -1, 0))), foreL = normalize(p.fore[1].transformDir(float3(0, -1, 0)))
                elbows.append(acos(simd_clamp(dot(upperL, foreL), -1, 1)) * 180 / .pi)
                let ahead = float3(-sin(m.yaw), 0, -cos(m.yaw))
                let fistL = p.fore[1].transformPoint(float3(0, -Mech.raijinForearm * Mech.size, 0))
                swing.append((dot(fistL - p.armL.transformPoint(.zero), ahead), dot(p.foot[0].transformPoint(.zero) - m.pos, ahead)))
            }
            heights.sort()
            if heights.isEmpty { heights = [99] }
            let tipLow = heights[heights.count / 10], tipMid = heights[heights.count / 2], tipHigh = heights[heights.count * 9 / 10]
            outs.sort()
            let out = outs.isEmpty ? 0 : outs[outs.count / 2] * 180 / .pi
            check("its arm and the katana one straight line, out 30° from its side", bent < 0.2 && abs(out - 30) < 8,
                  String(format: "%.0f° out, bent %.0f° at most", out, bent * 180 / .pi))
            elbows.sort()
            let elbow = elbows.isEmpty ? 0 : elbows[elbows.count / 2]
            func corr(_ xs: [(hand: Float, foot: Float)]) -> Float {
                guard xs.count > 2 else { return 0 }
                let n = Float(xs.count), mh = xs.map(\.hand).reduce(0, +) / n, mf = xs.map(\.foot).reduce(0, +) / n
                let c = xs.map { ($0.hand - mh) * ($0.foot - mf) }.reduce(0, +)
                let vh = xs.map { ($0.hand - mh) * ($0.hand - mh) }.reduce(0, +), vf = xs.map { ($0.foot - mf) * ($0.foot - mf) }.reduce(0, +)
                return c / Swift.max((vh * vf).squareRoot(), 1e-6)
            }
            let against = corr(swing)
            check("its left arm runs: the elbow square, the fist swinging forward as the left foot goes back", abs(elbow - 90) < 15 && against < -0.5,
                  String(format: "elbow %.0f°, fist against foot %.2f", elbow, against))
            check("sprinting, it holds the katana in one hand, its point dragging along the ground",
                  hands < 0.1 && tipLow > -0.6 && tipHigh < 0.6,
                  String(format: "the point %.2f / %.2f / %.2f m off the ground (10%%, half, 90%%; %.2f at most)", tipLow, tipMid, tipHigh, heights.last ?? 0))
            game.royale?.phase = .live
            game.update(dt: dt, playerCmd: cmd { $0.forward = 1; $0.sprint = true; $0.crouch = true })
            step(Mech.raijinVoidOpen * 0.5, cmd: run)
            let tearing = m.raijin.voidT > 0 && !m.inRift
            let hp0 = m.health
            game.damageMech(m, 500, by: rival, at: m.pos + float3(0, m.spec.hipHeight, 0))
            check("Crouch tears open the void: a moment first, when it can still be hit",
                  tearing && m.health < hp0, String(format: "%.2f s in, %.0f taken", m.raijin.voidT, hp0 - m.health))
            m.health = m.maxHealth
            step(Mech.raijinVoidOpen, cmd: run)
            var fastest: Float = 0
            for _ in 0..<Int(1.0 / dt) {
                game.royale?.phase = .live
                game.update(dt: dt, playerCmd: run)
                fastest = Swift.max(fastest, m.speed)
            }
            check("then it is in the void, quicker than it runs", m.inVoid && m.inRift && fastest > running * 1.25,
                  String(format: "%.0f m/s against %.0f", fastest, running))
            let mid = m.pos + float3(0, m.spec.height * 0.5, 0)
            game.damageMech(m, 3000, by: rival, at: mid)
            let missed = game.mechHit(m, origin: mid + fwd * 30, dir: -fwd, maxT: 60) == nil
            check("nothing reaches it there, and no shot finds it", m.health == m.maxHealth && missed, String(format: "%.0f", m.health))
            let theirs = foe.health
            press({ $0.fire = true }, then: 0.6)
            check("and it can't strike: Fire does nothing", m.raijin.moveT <= 0 && foe.health == theirs, "")
            step(Mech.raijinVoidTime, cmd: run)
            check("it comes out after 4 s, and must wait to go again", m.raijin.voidT <= 0 && !m.inRift
                  && m.raijin.voidCool > Mech.raijinVoidCool - 3, String(format: "%.1f s to wait", m.raijin.voidCool))
            press({ $0.crouch = true }, then: 0.4)
            check("Crouch does nothing while it waits", m.raijin.voidT <= 0, "")
            m.raijin.voidCool = 0
            press({ $0.crouch = true }, then: Mech.raijinVoidOpen + Mech.raijinVoidMin + 0.1)
            let inside = m.inVoid
            press({ $0.crouch = true }, then: 0.1)
            check("and Crouch again brings it out early", inside && m.raijin.voidT <= 0 && m.raijin.voidCool > Mech.raijinVoidCool - 1, "")
            game.mechs.removeAll { $0 === foe }
            step(0.5, cmd: cmd())
            stand(m, at: open)
            step(0.3, cmd: cmd())
            var high: Float = 0
            game.royale?.phase = .live
            game.update(dt: dt, playerCmd: cmd { $0.jump = true })
            for _ in 0..<Int(1.6 / dt) {
                game.royale?.phase = .live
                game.update(dt: dt, playerCmd: cmd())
                high = Swift.max(high, m.pos.y - game.mechGround(m.pos))
            }
            check("Jump jumps it", high > 5, String(format: "%.1f m", high))
        }
        game.mechs.removeAll()
        me.mechID = nil
    }

    private static func raijinParking(_ st: BuyStation) -> float3 {
        st.pos + float3(sin(st.yaw), 0, cos(st.yaw)) * -420
    }
}
