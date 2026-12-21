import Foundation
import simd

/// `--mech-test`, GABRIEL, the cleric (`MechCleric.swift`): its state crosses the network and a client takes it in; its
/// parts file agrees with the game's numbers; a station sells it for $20,000 with all 20,000 of its armour, and its
/// bubble after for $15,000; it is a third taller than the tallest of the others and the slowest of them all; its shield
/// raised covers the whole of it seen from in front and takes 90% of every blow that comes at it from there, and down
/// at its side it still takes 90% of what strikes it, while blows from behind come through whole; its spear, thrown, goes
/// through an enemy mech and hurts it, and called back with the same button goes through it again and hurts it again,
/// and the same to someone on foot; it can't be thrown again until its wait is over; it goes straight through a building,
/// holing it twice as wide as SYLVARA's laser does, and on until it meets the ground; its jab reaches; and its bubble,
/// each second for 20, does 200 to every enemy in it and heals every squadmate in it 200 (4,000 in all) and a suit's
/// battery 2%, keeps 90% of what enemies outside fire at those in it off them, and then waits a minute.
extension MechTest {
    static func clericChecks(game: Game, map: GameMap, me: Soldier, fighters: [Soldier], station: BuyStation, check: (String, Bool, String) -> Void) {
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
            for _ in 0..<Int((seconds / dt).rounded()) { game.update(dt: dt, playerCmd: cmd ?? UserCmd(yaw: me.yaw, pitch: me.pitch)) }
        }
        func revive(_ s: Soldier) {
            s.alive = true
            s.health = 100
            s.kit = RoyaleKit()
        }

        // MARK: the network

        do {
            var n = MechNet()
            n.id = 12; n.kind = Mech.Kind.cleric.rawValue; n.health = 20000
            var c = ClericNet()
            c.flags = 1; c.guardK = 200; c.phase = ClericSpear.Phase.stuck.rawValue; c.spearAt = float3(10, 2, -300)
            c.spearYaw = 12000; c.spearPitch = -900; c.throwT = 30; c.jabT = 0; c.catchT = 255; c.spearCool = 40; c.bubbleT = 150; c.bubbleCool = 0
            c.bubbleHP = 7400
            n.cleric = c
            n.features = Mech.Features([.armor, .cannon, .sword, .bubble]).rawValue
            var w = ByteWriter(kind: .snapshot)
            n.encode(&w)
            var r = ByteReader(w.data)
            _ = (r.u32(), r.u8(), r.u8())
            check("the cleric's shield, spear, throw and bubble cross the network in a mech's state, and its 20,000 armour",
                  MechNet(&r) == n && r.ok && r.remaining == 0, "")
            var plain = MechNet()
            plain.kind = Mech.Kind.standard.rawValue
            var pw = ByteWriter(kind: .snapshot)
            plain.encode(&pw)
            var pr = ByteReader(pw.data)
            _ = (pr.u32(), pr.u8(), pr.u8())
            check("and another kind's state is as it was, without them", MechNet(&pr) == plain && pr.remaining == 0, "")
        }

        // MARK: its parts

        if let parts = MechLook.manifest(.cleric) {
            let s = Mech.Spec.cleric
            func near(_ a: float3?, _ b: float3) -> Bool { a.map { length($0 - b / k) < 2e-3 } ?? false }
            func nearRaw(_ a: float3?, _ b: float3) -> Bool { a.map { length($0 - b) < 2e-3 } ?? false }
            let missing = MechLook.needed(.cleric).filter { parts[$0] == nil }
            let joints = near(parts["pelvis"]?.points["hipR"], float3(s.hipHalf, 0, 0)) && near(parts["pelvis"]?.points["waist"], float3(0, s.waist, 0))
                && near(parts["torso"]?.points["shoulderR"], s.shoulder) && near(parts["torso"]?.points["eye"], s.cockpit)
                && near(parts["thigh"]?.points["knee"], float3(0, -s.thigh, 0)) && near(parts["shin"]?.points["ankle"], float3(0, -s.shin, 0))
                && near(parts["foot"]?.points["sole"], float3(0, -s.ankle, 0))
                && nearRaw(parts["upper_arm_r"]?.points["elbow"], float3(0, -Mech.clericUpperArm, 0))
                && nearRaw(parts["forearm_r"]?.points["grip"], float3(0, -Mech.clericForearm, 0))
                && nearRaw(parts["pelvis"]?.points["tabard"], Mech.clericTabard) && nearRaw(parts["torso"]?.points["cape"], Mech.clericCape)
                && nearRaw(parts["spear"]?.points["tip"], float3(0, 0, -Mech.spearTip)) && nearRaw(parts["spear"]?.points["butt"], float3(0, 0, Mech.spearButt))
                && nearRaw(parts["spear"]?.points["gem"], float3(0, 0, -Mech.spearGem))
            check("the cleric's parts are all made, and their joints are where the game poses them", missing.isEmpty && joints,
                  missing.isEmpty ? "\(parts.count) parts" : "missing \(missing.joined(separator: ", "))")
        } else {
            check("the cleric's parts file is there", false, "")
        }

        // MARK: its size and speed

        // (THE SEEKER, as big and as slow, aside: `MechTestSeeker.swift`.)
        let others = Mech.Kind.allCases.filter { $0 != .cleric && $0 != .seeker }
        let tallest = others.map(\.spec.height).max() ?? 1
        let slowest = others.map(\.spec.runSpeed).min() ?? 0
        let walkers = others.map(\.spec.walkSpeed).min() ?? 0
        check("it is a third taller than the tallest of the others", abs(Mech.Spec.cleric.height / tallest - 4 / 3) < 0.02,
              String(format: "%.1f m to %.1f m", Mech.Spec.cleric.height, tallest))
        check("and the slowest of them all, walking and running", Mech.Spec.cleric.runSpeed < slowest && Mech.Spec.cleric.walkSpeed < walkers,
              String(format: "%.0f / %.0f m/s", Mech.Spec.cleric.walkSpeed, Mech.Spec.cleric.runSpeed))

        // MARK: buying

        guard let r = game.royale else { return }
        // Its checks kill people (with its spear, in its bubble). Checks run before these, other mechs' in one game, may
        // have left a single other squad standing, and a kill here would then end the match, after which nothing about a
        // mech steps (`updateRoyale`): its spear would hang where it was called back, and its bubble and waits stand still.
        // So the match can't end while they run; after, it has the squads it really has left.
        r.phase = .live
        r.squadsLeft = r.squadCount + 1000
        defer { r.squadsLeft = Set(game.soldiers.filter { !$0.npc && $0.alive }.map(\.squad)).count }
        game.mechs.removeAll()
        game.projectiles.removeAll()
        for s in game.soldiers where s.npc { s.alive = false }
        revive(me)
        me.mechID = nil
        put(me, station.pos + float3(sin(station.yaw), 0, cos(station.yaw)) * 1.5)
        me.money = 0
        let rows = game.royaleShop(for: me)
        check("a station sells GABRIEL beside the others, for $20,000", rows.contains { $0.item == .cleric && $0.price == 20000 && $0.code == 72 },
              rows.filter { $0.item.mechKind != nil }.map { "\($0.name) $\($0.price)" }.joined(separator: ", "))
        me.money = 19999
        check("not to someone without the money", !game.royaleBuy(RoyaleShopItem.cleric.rawValue, me) && game.mechs.isEmpty, "")
        me.money = Game.maxMoney
        check("someone can hold $30,000", me.money == 30000, "\(me.money)")
        guard game.royaleBuy(RoyaleShopItem.cleric.rawValue, me), let m = game.mechs.first, m.isCleric else {
            check("with the money, a GABRIEL is sold at a station", false, "")
            return
        }
        check("with the money, a GABRIEL is sold, and comes down where it was called", me.money == 10000 && m.owner == me.id && m.dropT > 0, "")
        let owned = game.royaleShop(for: me)
        let bubbleRow = owned.first { $0.item == .clericBubble }
        check("then its bubble, for $15,000, and the next marks of its spear and armor", bubbleRow?.price == 15000 && bubbleRow?.code == 73
              && owned.filter { $0.item.mechFeature != nil }.map(\.item) == [.clericBubble, .clericSpear, .clericArmor], owned.filter { $0.item.mechFeature != nil }.map(\.name).joined(separator: ", "))
        step(Mech.dropTime + 0.3)

        // MARK: climbing in

        put(me, m.pos + float3(cos(m.yaw), 0, -sin(m.yaw)) * (m.spec.radius + 1.5))
        var use = UserCmd(yaw: me.yaw, pitch: 0)
        use.use = true
        step(0.1, cmd: use)
        step(0.1)
        check("Use beside it climbs in", me.mechID == m.id && m.pilot == me.id, "")
        step(m.spec.embarkTime)
        check("it has all 20,000 of its armour, its spear and its shield", m.health == 20000 && m.maxHealth == 20000
              && m.features == [.armor, .cannon, .sword], "health \(Int(m.health)) of \(Int(m.maxHealth))")

        // MARK: climbing out (the way in played backward)

        do {
            step(0.2)
            var out = UserCmd(yaw: me.yaw, pitch: 0)
            out.use = true
            step(0.1, cmd: out)
            check("Use in the seat begins climbing out: still its pilot while it lets them down", m.leaving && m.pilot == me.id && me.mechID == m.id, "")
            var opened: Float = 0, knelt: Float = 0, held = false, carried: Float = 0
            let start = m.embarkT
            for _ in 0..<Int(m.spec.embarkTime * Mech.leaveTimeScale * start * 0.97 * 60) {
                step(1.0 / 60)
                opened = Swift.max(opened, Game.canopyAngle(m))
                knelt = Swift.max(knelt, m.states.kneel)
                // In its hand on the way down: their feet in its fist's grip, coming down from by its face.
                if m.embarkT > Mech.gabrielGrip.1 && m.embarkT < Mech.gabrielRelease.0 {
                    let b = game.boardingState(m, game.pose(of: m, boarding: false)).boarding
                    if let feet = b.feet, let fist = b.hand?.translation, abs(fist.y - feet.y - Mech.gabrielWaist) < 0.05 {
                        held = true
                        carried = Swift.max(carried, feet.y - m.pos.y)
                    }
                }
            }
            step(m.spec.embarkTime * Mech.leaveTimeScale * 0.05 + 0.5)
            let ground = map.world.groundHeight(at: me.pos + float3(0, 3, 0), radius: 0.3)
            let apart = length(float2(me.pos.x - m.pos.x, me.pos.z - m.pos.z))
            check("on the way out it kneels and its visor opens, its hand carries them down from its face, and they stand on the ground before it, out",
                  opened > 1.3 && knelt > 0.9 && held && carried > 4 && me.mechID == nil && m.pilot == nil && !m.leaving && me.alive
                  && abs(me.pos.y - ground) < 0.3 && apart > 2 && apart < m.spec.radius + 10,
                  String(format: "visor %.2f, kneel %.2f, held %@ from %.1f m up, %.1f m from it, %.2f m off the ground", opened, knelt, held ? "yes" : "no",
                         carried, apart, me.pos.y - ground))
            check("its spear is back in its hand", m.spear.phase == .hand, "")
            step(0.2)
            step(0.1, cmd: use)
            step(m.spec.embarkTime + 0.3)
            check("and Use climbs back in", me.mechID == m.id && m.pilot == me.id && m.embarkT >= 1 && !m.leaving, String(format: "%.2f in", m.embarkT))
        }
        let standing = game.pose(of: m)
        let top = m.shapes(standing).map { Swift.max($0.a.y, $0.b.y) + $0.r }.max() ?? 0
        check("standing, it is as tall as it says", abs(top - m.pos.y - m.spec.height) < m.spec.height * 0.08,
              String(format: "%.1f m", top - m.pos.y))
        var walk = UserCmd(yaw: m.yaw, pitch: 0)
        walk.forward = 1
        walk.sprint = true
        step(3, cmd: walk)
        check("it runs, slower than anything", m.speed > m.spec.walkSpeed && m.speed <= m.spec.runSpeed + 0.5, String(format: "%.1f m/s", m.speed))
        step(2)

        // MARK: the shield

        let foes = fighters.filter { $0.squad != me.squad }
        let rival = foes.count > 4 ? foes[4] : foes[0]
        revive(rival)
        let yaw = m.yaw
        let front = viewForward(yaw: yaw, pitch: 0), side = float3(cos(yaw), 0, -sin(yaw))
        var guardCmd = UserCmd(yaw: yaw, pitch: 0)
        guardCmd.katanaGuard = true
        step(Mech.guardTime + 0.3, cmd: guardCmd)
        let raised = game.pose(of: m)
        // From straight in front of it, at each part of it (each of its shapes' ends and middles): every line meets the
        // shield before it.
        var points: [float3] = []
        for c in m.shapes(raised) { points += [c.a, c.b, (c.a + c.b) * 0.5] }
        var uncovered: [Int] = []
        var taken: [Float] = []
        for (i, q) in points.enumerated() {
            let o = q + front * 80
            let d = normalize(q - o)
            guard let t = game.mechHit(m, origin: o, dir: d, maxT: 120), let s = m.shieldRay(raised, origin: o, dir: d), s <= t + 1e-3 else {
                uncovered.append(i)
                continue
            }
            if i % 3 == 2 {
                let before = m.health
                game.damageMech(m, 1000, by: rival, at: o + d * t, from: o)
                taken.append(before - m.health)
                m.health = 20000
            }
        }
        let missed = uncovered.map { i -> String in
            let l = raised.shield.inverse.transformPoint(points[i]) / k
            return String(format: "shape %d (%.2f, %.2f, %.2f)", i / 3, l.x, l.y, l.z)
        }
        check("its shield raised covers the whole of it from in front: every line to it meets the shield first", m.guardUp && uncovered.isEmpty,
              "\(points.count - uncovered.count) of \(points.count) lines" + (missed.isEmpty ? "" : "; open: " + missed.joined(separator: ", ")))
        check("and takes 90% of every blow from there", !taken.isEmpty && taken.allSatisfy { abs($0 - 100) < 0.5 },
              taken.map { String(format: "%.0f", $0) }.joined(separator: " "))
        let chest = raised.torso.transformPoint(float3(0, 1.1, 0) * k)
        let before = m.health
        game.damageMech(m, 1000, by: rival, at: chest, from: chest - front * 80)
        let behind = before - m.health
        m.health = 20000
        game.damageMech(m, 1000, by: rival, at: chest, from: chest + side * 80 + front * 5)
        let flank = 20000 - m.health
        m.health = 20000
        check("a blow from behind it, or from its open side, comes through whole", behind == 1000 && flank == 1000,
              String(format: "%.0f behind, %.0f from the side", behind, flank))
        // A grenade or rocket going off on the ground in front of the shield: most of it kept off.
        let blastAt = raised.shield.transformPoint(float3(0, -3.6, -2.5) * k)
        game.blastMechs(at: blastAt, by: rival, radius: 30, damage: 1000)
        let blasted = 20000 - m.health
        m.health = 20000
        check("and a blast in front of its shield", blasted > 0 && blasted < 150, String(format: "%.0f", blasted))
        // Lowered: a blow striking the shield at its side is still mostly kept off; one at its chest from in front isn't.
        step(Mech.guardTime + 0.3, cmd: UserCmd(yaw: yaw, pitch: 0))
        let lowered = game.pose(of: m)
        let shieldMiddle = lowered.shield.transformPoint((Mech.shieldBoxes[0].lo + Mech.shieldBoxes[0].hi) * 0.5 * k)
        let outward = normalize(lowered.shield.transformDir(float3(0, 0, -1)))
        let so = shieldMiddle + outward * 60
        let st = game.mechHit(m, origin: so, dir: -outward, maxT: 100) ?? -1
        game.damageMech(m, 1000, by: rival, at: so - outward * st, from: so)
        let atSide = 20000 - m.health
        m.health = 20000
        let open = lowered.torso.transformPoint(float3(0.4, 1.1, 0) * k)
        game.damageMech(m, 1000, by: rival, at: open, from: open + front * 80)
        let unguarded = 20000 - m.health
        m.health = 20000
        check("lowered, it still takes 90% of a blow striking it at its side; its chest is open from in front",
              !m.guardUp && st > 0 && abs(atSide - 100) < 0.5 && unguarded == 1000, String(format: "%.0f, %.0f", atSide, unguarded))
        // Held up, it only walks.
        var guardRun = guardCmd
        guardRun.forward = 1
        guardRun.sprint = true
        step(2, cmd: guardRun)
        check("behind it raised, it only walks", m.speed <= m.spec.walkSpeed + 0.3, String(format: "%.1f m/s", m.speed))
        step(Mech.guardTime + 0.5)

        // MARK: the spear, at a mech

        func aimAt(_ q: float3) -> UserCmd {
            let a = Mech.aim(at: q, from: m, yaw: m.yaw)
            return UserCmd(yaw: a.yaw, pitch: a.pitch)
        }
        func stand(_ who: Mech, at p: float3) {
            who.pos = float3(p.x, game.mechGround(p + float3(0, 3, 0)), p.z)
            who.vel = .zero
        }
        let theirs = Mech(id: 90, owner: rival.id, squad: rival.squad, at: m.pos + front * 75, yaw: yaw + .pi)
        theirs.dropT = 0
        stand(theirs, at: theirs.pos)
        game.mechs.append(theirs)
        put(rival, theirs.pos)
        game.boardMech(rival, theirs)
        theirs.embarkT = 1
        theirs.health = 12000
        let theirChest = theirs.pos + float3(0, theirs.spec.hipHeight + theirs.spec.waist + 0.9 * k, 0)
        var throwCmd = aimAt(theirChest)
        throwCmd.fire = true
        game.update(dt: dt, playerCmd: throwCmd)
        var out: Float = 0
        while out < 3 && (m.spear.phase == .hand || m.spear.phase == .out) && m.spear.flown < 150 {
            game.update(dt: dt, playerCmd: aimAt(theirChest))
            out += dt
        }
        let afterOut = theirs.health
        // (Where on it the spear struck: `Game.hitZone`.)
        let toward = normalize(float3(m.pos.x - theirs.pos.x, 0, m.pos.z - theirs.pos.z))
        let spearZone = game.hitZone(theirs, at: theirChest + toward * theirs.spec.radius, from: m.pos + float3(0, m.spec.hipHeight, 0)).scale
        check("Fire throws the spear, and it goes through an enemy mech, hurting it (not much)", m.spear.phase != .hand
              && abs(12000 - afterOut - Mech.spearVsMech * spearZone) < 1, String(format: "%.0f off it (times %.1f where it struck), spear %.0f m out", 12000 - afterOut, spearZone, m.spear.flown))
        // Fire again: it comes back, through them again.
        step(0.3, cmd: aimAt(theirChest))
        var recall = aimAt(theirChest)
        recall.fire = true
        game.update(dt: dt, playerCmd: recall)
        var back: Float = 0
        while back < 6 && m.spear.phase != .hand {
            game.update(dt: dt, playerCmd: aimAt(theirChest))
            back += dt
        }
        check("Fire again calls it back, and on its way back it goes through them again", m.spear.phase == .hand
              && abs(afterOut - theirs.health - Mech.spearVsMech) < 1, String(format: "%.0f more, back in %.1f s", afterOut - theirs.health, back))
        check("once back it waits before it can be thrown again", abs(m.spearCool - Mech.spearCooldown) < 0.1, String(format: "%.1f s", m.spearCool))
        game.update(dt: dt, playerCmd: throwCmd)
        step(1, cmd: aimAt(theirChest))
        check("and Fire meanwhile doesn't throw it", m.spear.phase == .hand && m.throwT == 0, "")
        game.mechs.removeAll { $0 === theirs }
        rival.mechID = nil
        step(Mech.spearCooldown)

        // MARK: the spear, at someone on foot

        revive(rival)
        put(rival, m.pos + front * 45)
        rival.brain = nil
        var throwFoot = aimAt(rival.chest)
        throwFoot.fire = true
        game.update(dt: dt, playerCmd: throwFoot)
        out = 0
        while out < 3 && (m.spear.phase == .hand || m.spear.phase == .out) {
            game.update(dt: dt, playerCmd: aimAt(rival.chest))
            out += dt
        }
        let footOut = 100 - rival.health
        step(0.3)
        var recallFoot = UserCmd(yaw: m.yaw, pitch: m.pitch)
        recallFoot.fire = true
        game.update(dt: dt, playerCmd: recallFoot)
        back = 0
        while back < 6 && m.spear.phase != .hand {
            game.update(dt: dt, playerCmd: UserCmd(yaw: m.yaw, pitch: m.pitch))
            back += dt
        }
        check("someone on foot it goes by is hurt on its way out, and again on its way back",
              abs(footOut - Mech.spearVsSoldier) < 1 && (rival.health <= 100 - 2 * Mech.spearVsSoldier + 1 || rival.kit.downed || !rival.alive),
              String(format: "%.0f out, health %.0f after", footOut, rival.health))
        revive(rival)
        put(rival, parkingFar(station))
        step(Mech.spearCooldown)

        // MARK: the spear, through a building

        // Stood facing a building's outer wall (one with insides, that can be holed) a few storeys up, off on open ground, so
        // the spear goes in nearly level and on through the building (into the ground, it would stop).
        let stoodAt = (pos: m.pos, yaw: m.yaw)
        var plan: (wall: float3, n: float3, from: float3)?
        var tried = [0, 0, 0, 0]
        if let city = map.city {
            for b in city.boxes where plan == nil && Game.isWallBox(b) && b.flags & CityBox.interior == 0 {
                let sz = b.max - b.min
                // A building's wall is cut into pieces a few metres long (`Structure.swift`): one of those, thin and a storey tall.
                guard sz.y > 2.4, Swift.max(sz.x, sz.z) > 1.8, Swift.min(sz.x, sz.z) < 1, length(b.center - m.pos) < 3000 else { continue }
                tried[0] += 1
                let sides = sz.x < sz.z ? [float3(1, 0, 0), float3(-1, 0, 0)] : [float3(0, 0, 1), float3(0, 0, -1)]
                for (n, off) in sides.flatMap({ n in [Float(70), 55].map { (n, $0) } }) where plan == nil {
                    var at = b.center
                    if n.x > 0 { at.x = b.max.x } else if n.x < 0 { at.x = b.min.x } else if n.z > 0 { at.z = b.max.z } else { at.z = b.min.z }
                    at.y = b.min.y + 1.6
                    let from = at + n * off
                    let g = game.mechGround(from + float3(0, 3, 0))
                    guard b.min.y - g > 6, b.min.y - g < 13 else { continue }
                    tried[1] += 1
                    guard !game.mechBlocked(float3(from.x, g, from.z), .cleric) else { continue }
                    tried[2] += 1
                    let release = float3(from.x, g + 15, from.z)
                    let d = normalize(at - release)
                    guard let h = map.world.shotCast(origin: release, dir: d, maxT: 120), length(h.position - at) < 1, !h.fence,
                          game.planHole(at: h.position, normal: h.normal, kind: WallHole.spear) != nil else { continue }
                    tried[3] += 1
                    plan = (at, n, float3(from.x, g, from.z))
                }
            }
        }
        if let w = plan {
            stand(m, at: w.from)
            let face = atan2(w.n.x, w.n.z)
            m.yaw = face
            m.legYaw = face
            step(0.5, cmd: aimAt(w.wall))
            let holes = game.world.damage.current.holes.count
            let o = m.pos
            var throwWall = aimAt(w.wall)
            throwWall.fire = true
            game.update(dt: dt, playerCmd: throwWall)
            out = 0
            while out < 4 && (m.spear.phase == .hand || m.spear.phase == .out) {
                game.update(dt: dt, playerCmd: aimAt(w.wall))
                out += dt
            }
            let made = game.world.damage.current.holes.suffix(game.world.damage.current.holes.count - holes)
            let toWall = dot(w.wall - o, -w.n)
            let past = dot(m.spear.at - o, -w.n)
            check("thrown at a building, the spear goes into it, holing every wall on its way, and on through it",
                  made.count >= 1 && past > toWall + 6, String(format: "%d holes, %.0f m on (the wall at %.0f m), %@", made.count, past, toWall,
                                                          m.spear.phase == .stuck ? "stuck" : "flying"))
            check("each hole twice as wide as SYLVARA's laser makes",
                  !made.isEmpty && WallHole.radius(of: WallHole.spear) == 2 * WallHole.radius(of: WallHole.laser)
                    && made.allSatisfy { abs($0.radius - WallHole.radius(of: WallHole.spear)) < 0.5 },
                  made.map { String(format: "%.2f", $0.radius) }.joined(separator: " "))
            var recallWall = aimAt(w.wall)
            recallWall.fire = true
            game.update(dt: dt, playerCmd: recallWall)
            step(4)
            check("called back, it comes back through it all to the hand", m.spear.phase == .hand, "")
            // Back where it stood, on open ground (by the station, those brought in beside it would tread on its cars).
            stand(m, at: stoodAt.pos)
            m.yaw = stoodAt.yaw
            m.legYaw = stoodAt.yaw
        } else {
            check("a building's wall to throw the spear through", false, "walls \(tried[0]), on level ground \(tried[1]), room to stand \(tried[2]), in sight \(tried[3])")
        }
        step(Mech.spearCooldown + 0.2)

        // MARK: the jab

        do {
            let theirs = Mech(id: 91, owner: rival.id, squad: rival.squad, at: m.pos + viewForward(yaw: m.yaw, pitch: 0) * 16, yaw: m.yaw + .pi)
            theirs.dropT = 0
            stand(theirs, at: theirs.pos)
            game.mechs.append(theirs)
            step(0.5, cmd: UserCmd(yaw: m.yaw, pitch: 0))
            theirs.health = 12000
            var jab = UserCmd(yaw: m.yaw, pitch: 0)
            jab.melee = true
            game.update(dt: dt, playerCmd: jab)
            step(Mech.jabTime + 0.1, cmd: UserCmd(yaw: m.yaw, pitch: 0))
            check("its jab strikes a mech in front of it quickly", abs(12000 - theirs.health - Mech.jabVsMech) < 1 && Mech.jabStrike < 0.3,
                  String(format: "%.0f", 12000 - theirs.health))
            game.mechs.removeAll { $0 === theirs }
        }

        // MARK: the bubble

        me.money = 14999
        check("its bubble isn't sold without the money", !game.royaleBuy(RoyaleShopItem.clericBubble.rawValue, me), "")
        me.money = 15000
        var g0 = UserCmd(yaw: m.yaw, pitch: 0)
        g0.grenade = true
        game.update(dt: dt, playerCmd: g0)
        check("nor put up before it's bought", m.bubbleT == 0, "")
        // Bought at the station it was called from: walked back there first.
        let savedPos = m.pos
        stand(m, at: station.pos + float3(sin(station.yaw), 0, cos(station.yaw)) * 12)
        let bought = game.royaleBuy(RoyaleShopItem.clericBubble.rawValue, me)
        check("its bubble is sold for $15,000", bought && m.features.contains(.bubble) && me.money == 0, "$\(me.money) left")
        // Its marks: bigger numbers, then as it was for the rest of this.
        me.money = 20000
        let two = game.royaleBuy(RoyaleShopItem.clericBubble.rawValue, me), three = game.royaleBuy(RoyaleShopItem.clericBubble.rawValue, me)
        check("its bubble goes to Mk III: holds 40,000, heals 400 a second, up 30 s, again in 45 s", two && three && me.money == 0 && m.bubbleHold == 40000
              && m.bubbleHealRate == 400 && m.bubbleLasts == 30 && m.bubbleRest == 45 && !game.royaleBuy(RoyaleShopItem.clericBubble.rawValue, me), "")
        m.marks = Mech.Marks()
        stand(m, at: savedPos)
        step(0.5)
        // Round it: a squadmate's mech badly hurt, a squadmate on foot hurt, one in the suit with its battery low; an enemy
        // mech and an enemy on foot in it; an enemy on foot outside it.
        let mates = fighters.filter { $0.squad == me.squad && $0 !== me }
        let enemies = foes.filter { $0 !== rival }
        guard mates.count >= 2, enemies.count >= 3 else {
            check("squadmates and enemies to put round the bubble", false, "")
            return
        }
        let mate = mates[0], suited = mates[1]
        let ahead = viewForward(yaw: m.yaw, pitch: 0), across = float3(cos(m.yaw), 0, -sin(m.yaw))
        let friend = Mech(id: 92, owner: mate.id, squad: me.squad, at: m.pos + across * 14, yaw: m.yaw)
        friend.dropT = 0
        stand(friend, at: friend.pos)
        friend.health = 2000
        game.mechs.append(friend)
        let foeMech = Mech(id: 93, owner: enemies[0].id, squad: enemies[0].squad, at: m.pos - across * 15, yaw: m.yaw)
        foeMech.dropT = 0
        stand(foeMech, at: foeMech.pos)
        foeMech.health = 10000
        game.mechs.append(foeMech)
        revive(mate)
        mate.brain = nil
        put(mate, m.pos + ahead * 10)
        mate.health = 40
        revive(suited)
        suited.brain = nil
        put(suited, m.pos + ahead * 8 + across * 4)
        game.wearSuit(suited)
        suited.suitGuns.battery = 0.5
        let inside = enemies[1], outside = enemies[2]
        revive(inside)
        inside.brain = nil
        put(inside, m.pos - ahead * 12)
        revive(outside)
        outside.brain = nil
        put(outside, m.pos - ahead * (Mech.bubbleRadius + 12))
        m.health = 12000
        // Kept going: its first second may finish off the last enemy squad left (how many are, by now, is up to how the
        // bots' own fights went), and a match that's over stops.
        game.royale?.squadsLeft = Swift.max(game.royale?.squadsLeft ?? 0, 6)
        game.update(dt: dt, playerCmd: g0)
        let up = m.bubbleT > 0 && !m.shieldWhole
        check("it goes up holding 20,000", m.bubbleHP == Mech.bubbleHealth, String(format: "%.0f", m.bubbleHP))
        step(5.05, cmd: UserCmd(yaw: m.yaw, pitch: 0))
        check("the grenade key puts it up: its shield breaks into its twelve pieces round it", up && Mech.shards == 12, "")
        check("each second, every enemy in it takes 200", abs(10000 - foeMech.health - 5 * Mech.bubbleHurt) < 1 && (!inside.alive || inside.kit.downed),
              String(format: "their mech %.0f off in 5 s", 10000 - foeMech.health))
        check("not those outside it", outside.alive && outside.health == 100 && !outside.kit.downed, "")
        check("and every squadmate in it is healed 200: mechs, those on foot, and a suit's battery 2%",
              abs(friend.health - 2000 - 5 * Mech.bubbleHeal) < 1 && mate.health == 100 && abs(suited.suitGuns.battery - 0.6) < 0.03,
              String(format: "mech %.0f, on foot %.0f, battery %.2f", friend.health, mate.health, suited.suitGuns.battery))
        check("and itself: GABRIEL heals 200 a second in its own bubble", abs(m.health - 12000 - 5 * Mech.bubbleHeal) < 1,
              String(format: "%.0f, from 12,000", m.health))
        // Fired at from outside it, the bubble takes it all, and those in it nothing; from inside it, all of it reaches them.
        let friendAt = friend.pos + float3(0, friend.spec.hipHeight, 0)
        let fb = friend.health, hp0 = m.bubbleHP
        game.damageMech(friend, 1000, by: outside, at: friendAt, from: outside.eye)
        let tookOut = fb - friend.health, heldOut = hp0 - m.bubbleHP
        let mh = mate.health
        var shot: Float = 60
        game.hurtByMech(mate, &shot, by: outside, weapon: "test", headshot: false)
        let mateHeld = hp0 - 1000 - m.bubbleHP
        let fbIn = friend.health
        game.damageMech(friend, 300, by: inside, at: friendAt, from: inside.eye)
        check("fired at from outside it, the bubble takes it all and those in it nothing; from inside it, all of it",
              tookOut == 0 && abs(heldOut - 1000) < 0.5 && mate.health == mh && abs(mateHeld - 60) < 0.5 && abs(fbIn - friend.health - 300) < 0.5,
              String(format: "mech took %.0f, bubble %.0f; on foot took %.0f, bubble %.0f; from inside %.0f", tookOut, heldOut, mh - mate.health, mateHeld, fbIn - friend.health))
        // What strikes it is stopped on its face, which rings there, as a hex wall does (`bubbleStruck`).
        do {
            let keep = (hp: m.bubbleHP, t: m.bubbleT, tick: m.bubbleTick, friend: friend.health, at: m.pos)
            // A way at it with nothing else in it.
            var face = m.pos, from = m.pos
            for i in 0..<48 {
                let a = Float(i) * 0.7, rise = 0.25 + 0.02 * Float(i)
                let d = normalize(float3(cos(a), rise, sin(a)))
                face = m.pos + d * Mech.bubbleRadius
                from = face + d * 6
                if map.world.shotCast(origin: from, dir: -d, maxT: 10) == nil && map.world.shotCast(origin: m.pos + d * 24, dir: d, maxT: 16) == nil { break }
            }
            let fired = normalize(face - from)
            var pings = 0
            func struck(_ name: String, _ go: () -> Void) {
                m.bubblePings.removeAll()
                let before = m.bubbleHP
                go()
                let there = m.bubblePings.first.map { length(m.pos + $0.dir * Mech.bubbleRadius - face) } ?? 99
                let ok = there < 3 && (m.bubbleHP < before || name == "a grenade" || name == "an enemy spear")
                if ok { pings += 1 }
                check("\(name) at the bubble stops on its face, which rings there", ok,
                      String(format: "%d rings, %.1f m from the spot, the bubble %.0f less", m.bubblePings.count, there, before - m.bubbleHP))
            }
            struck("a bullet") { game.spawnBullet(outside, WeaponDef.def(.carbine), origin: from, dir: fired, muzzle: from, visual: false) }
            let gunner = Mech(id: 250, owner: outside.id, squad: outside.squad, at: outside.pos, yaw: 0)
            gunner.dropT = 0
            struck("a mech's cannon") {
                game.traceMechShot(outside, gunner, from: from, dir: fired, soldierDamage: 30, mechDamage: 60, weapon: "test")
            }
            // The heavy ones go off on its face, and it is hard against them: half their weight comes off it (`bubbleHard`).
            var halves: [String] = []
            for (kind, name) in [(Projectile.Kind.mechRocket, "a mech's rocket"), (.plasma, "a plasma bolt"), (.rocket, "a launcher's rocket"),
                                 (.boulder, "a thrown boulder")] {
                let before = m.bubbleHP
                struck(name) {
                    game.projectiles = [Projectile(kind: kind, pos: from, vel: fired * 60, shooter: outside.id, mech: 250, life: 2)]
                    for _ in 0..<15 where !game.projectiles.isEmpty { game.update(dt: dt, playerCmd: UserCmd(yaw: m.yaw, pitch: 0)) }
                    game.projectiles = []
                }
                let took = before - m.bubbleHP, half = kind.blast.mech * Mech.bubbleHard
                if abs(took - half) > 0.5 { halves.append(String(format: "%@ took %.0f, not %.0f", name, took, half)) }
            }
            check("and it is hard against rockets, plasma and boulders: each takes half its weight off it", halves.isEmpty,
                  halves.joined(separator: "; "))
            struck("a grenade") {
                game.thrownGrenades = [ThrownGrenade(id: 900, owner: outside.id, pos: from, vel: fired * 20)]
                for _ in 0..<25 where m.bubblePings.isEmpty { game.update(dt: dt, playerCmd: UserCmd(yaw: m.yaw, pitch: 0)) }
            }
            check("and the grenade bounces off it", game.thrownGrenades.allSatisfy { !game.inBubble(m, $0.pos) && dot($0.vel, fired) < 0 }, "")
            game.thrownGrenades = []
            m.bubblePings.removeAll()
            let hp = m.bubbleHP
            let out = normalize(from - face)
            game.spawnBullet(mate, WeaponDef.def(.carbine), origin: from, dir: fired, muzzle: from, visual: false)
            game.spawnBullet(outside, WeaponDef.def(.carbine), origin: face - out * 8, dir: out, muzzle: face, visual: false)
            check("its own squad's bullets go through it, and an enemy's inside it out", m.bubblePings.isEmpty && m.bubbleHP == hp, "")
            check("and none of it reached those in it", friend.health >= keep.friend, String(format: "%.0f then %.0f", keep.friend, friend.health))
            // The ring's own: gone in a moment, and it crosses the network.
            var w = ByteWriter(kind: .snapshot)
            NetEvent.bubblePing(mech: 7, pos: float3(1, 2, 3)).encode(&w)
            var rd = ByteReader(w.data)
            _ = (rd.u32(), rd.u8(), rd.u8())
            check("a ring crosses the network", NetEvent(&rd) == .bubblePing(mech: 7, pos: float3(1, 2, 3)), "")
            // As it was, so what follows comes out to the second.
            game.bullets.removeAll()
            (m.bubbleHP, m.bubbleT, m.bubbleTick, friend.health) = (keep.hp, keep.t, keep.tick, keep.friend)
            put(outside, m.pos - ahead * (Mech.bubbleRadius + 12))
        }
        step(Mech.bubbleTime - 5.05 + 0.2, cmd: UserCmd(yaw: m.yaw, pitch: 0))
        check("it lasts 20 seconds, healing 4,000 in all", m.bubbleT == 0 && abs(friend.health - (2000 + 4000 - 300)) < 1,
              String(format: "mech %.0f", friend.health))
        game.update(dt: dt, playerCmd: g0)
        check("then it waits a minute before it can go up again", m.bubbleT == 0 && m.bubbleCool > Mech.bubbleCooldown - 1, String(format: "%.0f s", m.bubbleCool))
        step(1.2)
        check("and its shield is whole again", m.shieldWhole, "")

        // MARK: the client's view of it

        do {
            m.bubbleCool = 0
            game.update(dt: dt, playerCmd: g0)
            var held = UserCmd(yaw: m.yaw, pitch: 0)
            held.katanaGuard = true
            step(0.6, cmd: held)
            game.damageMech(friend, 2500, by: outside, at: friend.pos + float3(0, friend.spec.hipHeight, 0), from: outside.eye)
            let saved = game.role
            let net = (game.royaleNet()?.mechs ?? []).map { n -> MechNet in
                var x = n
                x.pilot = 254
                return x
            }
            let hostMech = m
            let hostMechs = game.mechs
            game.mechs.removeAll()
            game.role = .client
            game.applyMechNet(net)
            let c = game.mechs.first { $0.id == m.id }
            check("a client takes it in as the cleric, its bubble up as the host has it",
                  c?.isCleric == true && abs((c?.bubbleT ?? 0) - hostMech.bubbleT) < 0.15 && c?.features.contains(.bubble) == true,
                  String(format: "bubble %.1f / %.1f", c?.bubbleT ?? -1, hostMech.bubbleT))
            check("and what the bubble can still take", c.map { abs($0.bubbleHP - hostMech.bubbleHP) < 1 } == true && hostMech.bubbleHP == Mech.bubbleHealth - 2500,
                  String(format: "%.0f / %.0f", c?.bubbleHP ?? -1, hostMech.bubbleHP))
            game.clientStepMechs(dt: 0.5)
            check("and its bubble runs down there", c.map { abs($0.bubbleT - (hostMech.bubbleT - 0.5)) < 0.15 } == true, "")
            // Broken on the host: the client brings it down at its word.
            let broken = net.map { n -> MechNet in
                var x = n
                if x.id == UInt8(clamping: hostMech.id) { x.cleric?.bubbleT = 0; x.cleric?.bubbleHP = 0; x.cleric?.bubbleCool = UInt8(Mech.bubbleCooldown * 4) }
                return x
            }
            game.applyMechNet(broken)
            check("broken on the host, it comes down on a client at once", c.map { $0.bubbleT == 0 && $0.bubbleHP == 0 && $0.bubbleCool > Mech.bubbleCooldown - 1 } == true,
                  String(format: "%.1f s up, %.0f, cooling %.0f", c?.bubbleT ?? -1, c?.bubbleHP ?? -1, c?.bubbleCool ?? -1))
            game.mechs = hostMechs
            game.role = saved
            me.mechID = hostMech.id
        }
        // Once it has taken 20,000 it breaks: down, a minute's wait, and what it couldn't hold gets through; then all does.
        do {
            let at = friend.pos + float3(0, friend.spec.hipHeight, 0)
            let left = m.bubbleHP, fb = friend.health
            game.damageMech(friend, left + 2000, by: outside, at: at, from: outside.eye)
            let through = fb - friend.health
            check("once it has taken 20,000 it breaks: down, a minute before it can go up again, and what it couldn't hold gets through",
                  left > 0 && m.bubbleT == 0 && m.bubbleHP == 0 && m.bubbleCool > Mech.bubbleCooldown - 0.1 && abs(through - 2000) < 0.5,
                  String(format: "held %.0f; %.1f s up, cooling %.0f; %.0f through", left, m.bubbleT, m.bubbleCool, through))
            let fb2 = friend.health
            game.damageMech(friend, 500, by: outside, at: at, from: outside.eye)
            check("and after, all of what's fired reaches them", abs(fb2 - friend.health - 500) < 0.5, String(format: "%.0f", fb2 - friend.health))
        }
        game.mechs.removeAll { $0 === friend || $0 === foeMech }
        for s in [mate, suited, inside, outside] { revive(s) }
        step(0.5)

        // MARK: every mark bought, and on the tide

        for tide in [false, true] {
            m.features = [.armor, .cannon, .sword, .bubble]
            for f in [Mech.Features.armor, .cannon, .bubble] { m.marks.set(f, Mech.topMark) }
            m.tide = tide
            m.spear = ClericSpear()
            m.spearCool = 0
            m.throwT = 0
            m.jabT = 0
            m.jabCool = 0
            m.bubbleT = 0
            m.bubbleCool = 0
            m.catchT = 9
            step(0.5, cmd: UserCmd(yaw: m.yaw, pitch: 0))
            let said = tide ? "on the tide" : "at Mk III"
            var fire = UserCmd(yaw: m.yaw, pitch: 0)
            fire.fire = true
            game.update(dt: dt, playerCmd: fire)
            step(0.6, cmd: UserCmd(yaw: m.yaw, pitch: 0))
            check("with every mark bought (\(said)), Fire still throws the spear", me.mechID == m.id && m.spear.phase != .hand,
                  "piloting \(me.mechID == m.id), spear \(m.spear.phase), cooling \(m.spearCool), throw \(m.throwT), catch \(m.catchT)")
            game.update(dt: dt, playerCmd: fire)
            step(6.5, cmd: UserCmd(yaw: m.yaw, pitch: 0))
            m.spearCool = 0
            step(0.5, cmd: UserCmd(yaw: m.yaw, pitch: 0))
            var jab = UserCmd(yaw: m.yaw, pitch: 0)
            jab.melee = true
            game.update(dt: dt, playerCmd: jab)
            check("and the melee key still jabs with it (\(said))", m.jabT > 0, "spear \(m.spear.phase), jab cool \(m.jabCool), catch \(m.catchT)")
            step(1.5, cmd: UserCmd(yaw: m.yaw, pitch: 0))
            // With its bubble up, too.
            var g = UserCmd(yaw: m.yaw, pitch: 0)
            g.grenade = true
            game.update(dt: dt, playerCmd: g)
            step(0.3, cmd: UserCmd(yaw: m.yaw, pitch: 0))
            game.update(dt: dt, playerCmd: fire)
            step(0.6, cmd: UserCmd(yaw: m.yaw, pitch: 0))
            check("and with its bubble up (\(said)), Fire throws it", m.bubbleT > 0 && m.spear.phase != .hand,
                  "bubble \(m.bubbleT), spear \(m.spear.phase), cooling \(m.spearCool)")
            game.update(dt: dt, playerCmd: fire)
            step(6.5, cmd: UserCmd(yaw: m.yaw, pitch: 0))
        }
        m.tide = false
        m.marks = Mech.Marks()
        m.features = [.armor, .cannon, .sword]
    }

    /// Somewhere well away from the station, to put someone out of the way.
    private static func parkingFar(_ st: BuyStation) -> float3 {
        st.pos + float3(sin(st.yaw), 0, cos(st.yaw)) * -400
    }
}
