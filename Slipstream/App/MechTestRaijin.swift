import Foundation
import simd

/// `--mech-test`, RAIJIN (`MechRaijin.swift`):
/// - its state crosses the network, and its parts file agrees with the game's numbers;
/// - it is between SYLVARA's height and the first mech's, with 8,000 armour;
/// - a station sells it for $18,000, with its four lines at Mk I;
/// - Fire, again and again, cuts a combo of three: down, up off the ground, and a slide a mech's length to its right,
///   hurting the mech in front of it. At Mk III, five, the last a leap that homes in on the nearest enemy and comes down
///   on them;
/// - damage to mechs charges its core, and nothing else does;
/// - charged, the grenade key fires the beam: 2,000 every half second to a mech in it, a building in its way torn through,
///   spent after 8 s;
/// - the sights key spins it round and stabs whoever is behind it: stuck, drained 11% of all their health a second for 3 s,
///   all of it healing RAIJIN (a SEEKER's worth heals it whole); GABRIEL's shield turns it aside;
/// - Sprint and Crouch slide it faster than it runs; Jump jumps it.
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
            s.pinnedBy = nil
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
            r.step = 3; r.moveT = 41; r.slideT = 0; r.stabT = 12; r.pinT = 150; r.laserT = 612; r.charge = 200; r.stabCool = 33
            r.pinned = 1004; r.leapTo = float3(3, 2, -90); r.slideDir = float2(0.6, -0.8)
            n.raijin = r
            n.features = Mech.Features([.armor, .cannon, .combo, .sword]).rawValue
            var w = ByteWriter(kind: .snapshot)
            n.encode(&w)
            var rd = ByteReader(w.data)
            _ = (rd.u32(), rd.u8(), rd.u8())
            check("RAIJIN's combo, slide, stab, drain, beam and charge cross the network in a mech's state",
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
        step(Mech.dropTime + 0.3)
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
            var rose: Float = 0
            var steps: [Int] = []
            // Pressed again each time a move is cutting, as a player chains it.
            for _ in 0..<Int(3 / dt) {
                let press = m.raijin.moveT <= 0 || m.raijin.moveT > 0.1
                var c = cmd()
                c.fire = press && !m.raijin.fireHeld
                game.royale?.phase = .live
                game.update(dt: dt, playerCmd: c)
                rose = Swift.max(rose, m.pos.y - game.mechGround(m.pos))
                if m.raijin.moveT > 0 && steps.last != m.raijin.step { steps.append(m.raijin.step) }
                // Back where it was, the mech it fights kept in front of it.
                if steps.count >= 3 && m.raijin.moveT <= 0 { break }
            }
            let slid = dot(m.pos - from, right)
            check("Fire, again and again, chains three moves at Mk I and no more", steps == [0, 1, 2], "\(steps)")
            check("the second throws it up off the ground", rose > 1.5, String(format: "%.1f m up", rose))
            check("the third slides it a mech's length to its right", slid > Mech.raijinSlide * 0.7 && slid < Mech.raijinSlide * 1.5,
                  String(format: "%.1f m", slid))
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

        // MARK: the leap

        do {
            game.fitNextMark(m, .combo)
            game.fitNextMark(m, .combo)
            check("its COMBO at Mk III: five moves", m.comboLength == 5, "\(m.comboLength)")
            stand(m, at: open)
            face(yaw0)
            step(0.5, cmd: cmd())
            // Someone off to its left and ahead, out of its cuts' reach: the leap goes for them. A mech in front for
            // the first four to strike (a combo goes on only while it strikes someone), well clear of where it lands.
            revive(rival)
            put(rival, m.pos + fwd * 22 - right * 12)
            let target = rival.pos
            let block = enemyMech(102, .seeker, at: m.pos + fwd * 11, yaw: yaw0 + .pi)
            block.health = 1e7
            defer { game.mechs.removeAll { $0 === block } }
            var steps: [Int] = []
            var top: Float = 0
            for _ in 0..<Int(5 / dt) {
                var c = cmd()
                c.fire = !m.raijin.fireHeld && (m.raijin.moveT <= 0 || m.raijin.moveT > 0.1)
                game.royale?.phase = .live
                game.update(dt: dt, playerCmd: c)
                rival.pos = target
                rival.vel = .zero
                // Kept in front of it while it cuts; gone once the fourth has struck, before the leap picks its mark.
                if m.raijin.step < 3 || (m.raijin.step == 3 && !m.raijin.landed) {
                    block.pos = float3(m.pos.x, block.pos.y, m.pos.z) + fwd * 11
                    block.vel = .zero
                } else {
                    game.mechs.removeAll { $0 === block }
                }
                top = Swift.max(top, m.pos.y - game.mechGround(m.pos))
                if m.raijin.moveT > 0 && steps.last != m.raijin.step { steps.append(m.raijin.step) }
                if steps.count >= 5 && m.raijin.moveT <= 0 { break }
            }
            let landed = length(float2(m.pos.x - target.x, m.pos.z - target.z))
            check("at Mk III it chains all five", steps == [0, 1, 2, 3, 4], "\(steps)")
            check("the fifth leaps high", top > 4, String(format: "%.1f m", top))
            check("and comes down on the nearest enemy, homing in on them", landed < m.spec.radius + Mech.leapBlast,
                  String(format: "%.1f m from them", landed))
            check("its blade coming down where it lands", !rival.alive || rival.health < 100, String(format: "%.0f", rival.health))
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
            check("its core not quite charged: the grenade key fires nothing", m.raijin.laserT == 0, "")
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
            step(2.02, cmd: UserCmd(yaw: a.yaw, pitch: a.pitch))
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
                    guard abs(b.min.y - g) < 1.5, !game.mechBlocked(float3(from.x, g, from.z), .raijin) else { continue }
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

        // MARK: the stab

        do {
            stand(m, at: open)
            face(yaw0)
            step(0.4, cmd: cmd())
            // A SEEKER behind it, 20,000 armour: the drain heals RAIJIN whole.
            let o = enemyMech(103, .seeker, at: m.pos - fwd * 9, yaw: yaw0)
            o.health = 20000
            m.health = 2000
            press({ $0.melee = true }, then: Mech.stabStrike + 0.05)
            let stuck = m.raijin.pinned == o.id + 1000 && m.raijin.pinT > 0
            check("the sights key spins it round and stabs the mech behind it, stuck on the blade", stuck, "pinned \(m.raijin.pinned)")
            let at = o.pos
            step(Mech.drainTime + 0.1, cmd: cmd())
            let drained = 20000 - Mech.stabVsMech - o.health
            check("drained 33% of all its armour, in three ticks", abs(drained - 0.33 * o.maxHealth) < 1,
                  String(format: "%.0f of %.0f", drained, o.maxHealth))
            check("held where it was meanwhile", length(o.pos - at) < 0.5, String(format: "%.1f m", length(o.pos - at)))
            check("and every bit of it healing RAIJIN: a SEEKER's worth heals it whole", m.health == m.maxHealth,
                  String(format: "%.0f of %.0f", m.health, m.maxHealth))
            check("then it lets go, and waits", m.raijin.pinT == 0 && m.raijin.pinned < 0 && m.raijin.stabCool > 0, "")
            game.mechs.removeAll { $0 === o }

            // Someone on foot: 11 of their 100 a tick.
            step(m.raijin.stabCool + 0.1, cmd: cmd())
            revive(rival)
            put(rival, m.pos - fwd * 8)
            m.health = 2000
            press({ $0.melee = true }, then: Mech.stabStrike + 0.05)
            let pinned = rival.pinnedBy == m.id
            var walk = UserCmd(yaw: rival.yaw, pitch: 0)
            walk.forward = 1
            game.raijinPin(rival, &walk)
            check("someone on foot behind it is stuck too, and can't walk away", pinned && walk.forward == 0, "")
            let had = rival.health
            step(Mech.drainTime + 0.1, cmd: cmd())
            check("drained 11 a tick, three times, into RAIJIN", abs(had - rival.health - 33) < 0.5 && abs(m.health - 2033) < 0.5,
                  String(format: "they lost %.0f, it has %.0f", had - rival.health, m.health))
            check("and let go", rival.pinnedBy == nil, "")
            revive(rival)
            put(rival, raijinParking(station))

            // GABRIEL behind it, turned to face it (facing the way RAIJIN does, from behind it), its shield between them:
            // the stab glances off.
            step(m.raijin.stabCool + 0.1, cmd: cmd())
            let g = enemyMech(104, .cleric, at: m.pos - fwd * 11, yaw: yaw0)
            let had2 = g.health
            // Held up as its pilot would hold it (with nobody in it, it would come down).
            for i in 0..<Int((Mech.stabStrike + 0.05) / dt) + 1 {
                g.guardUp = true
                g.guardK = 1
                game.royale?.phase = .live
                game.update(dt: dt, playerCmd: cmd { if i == 0 { $0.melee = true } })
            }
            check("GABRIEL's shield turns the stab aside: nothing stuck, nothing drained", m.raijin.pinned < 0 && g.health == had2,
                  "pinned \(m.raijin.pinned), \(Int(had2 - g.health)) off it; shield whole \(g.shieldWhole), guard \(g.guardK), "
                  + "passes \(g.shieldPasses(game.pose(of: g), at: g.pos + float3(0, g.spec.hipHeight, 0), from: m.pos + float3(0, m.spec.hipHeight, 0)))")
            game.mechs.removeAll { $0 === g }
            step(Mech.stabTime, cmd: cmd())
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

        // MARK: the slide and the jump

        do {
            stand(m, at: open)
            face(yaw0)
            step(0.3, cmd: cmd())
            var run = cmd { $0.forward = 1; $0.sprint = true }
            step(1.2, cmd: run)
            run.crouch = true
            game.royale?.phase = .live
            game.update(dt: dt, playerCmd: run)
            var fastest: Float = 0
            for _ in 0..<Int(0.4 / dt) {
                game.royale?.phase = .live
                game.update(dt: dt, playerCmd: run)
                fastest = Swift.max(fastest, m.speed)
            }
            check("Sprint and Crouch slide it, faster than it runs", m.raijin.slideT > 0 || fastest > m.spec.runSpeed + 4,
                  String(format: "%.0f m/s against %.0f", fastest, m.spec.runSpeed))
            step(1.5, cmd: cmd())
            // As on foot, with sprint on toggle (Crouch turns it off): the speed is what starts it, pushed on, and it
            // runs on while Crouch is held, slowing, and stops when it's let go.
            stand(m, at: open)
            face(yaw0)
            step(0.3, cmd: cmd())
            step(1.2, cmd: cmd { $0.forward = 1; $0.sprint = true })
            let held = cmd { $0.forward = 1; $0.crouch = true }
            var pushed: Float = 0, sliding: Float = 0
            for _ in 0..<Int(0.9 / dt) {
                game.royale?.phase = .live
                game.update(dt: dt, playerCmd: held)
                pushed = Swift.max(pushed, m.speed)
                if m.raijin.slideT > 0 { sliding += dt }
            }
            let late = m.speed
            check("the slide works as on foot: Crouch at speed (sprint off), pushed on, and on while it's held, slowing",
                  pushed >= Mech.raijinSlideBoost - 0.5 && sliding > 0.8 && late < pushed - 3,
                  String(format: "%.0f m/s, %.2f s on, %.0f m/s by then", pushed, sliding, late))
            step(dt * 2, cmd: cmd { $0.forward = 1 })
            check("and Crouch let go ends it", m.raijin.slideT <= 0, "")
            stand(m, at: open)
            step(0.3, cmd: cmd())
            step(1.2, cmd: cmd { $0.forward = 1; $0.sprint = true })
            step(0.25, cmd: held)
            let into = m.speed
            game.royale?.phase = .live
            game.update(dt: dt, playerCmd: cmd { $0.crouch = true; $0.jump = true })
            step(0.3, cmd: cmd())
            check("a jump out of a slide keeps its speed", m.pos.y > game.mechGround(m.pos) + 1 && m.speed > into * 0.85,
                  String(format: "%.0f m/s into it, %.0f in the air", into, m.speed))
            step(1.5, cmd: cmd())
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
