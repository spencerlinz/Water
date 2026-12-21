import Foundation
import simd

/// `--mech-test`, the ANVIL (`MechAnvil.swift`): its state and events cross the network and a client takes them in; its
/// parts file agrees with the game's numbers; a station sells it beside the first mech, and only its own features once
/// it is yours; it falls, crushes, is climbed into, and has nothing until bought; then walks, runs, sways and dashes,
/// fires plasma bolts that fly (from one fist and then the other) into someone on foot and into a mech, overheats and
/// vents, fires a salvo from both shoulder boxes, punches, stomps someone underfoot, and throws its pilot clear when
/// wrecked.
extension MechTest {
    static func anvilChecks(game: Game, map: GameMap, me: Soldier, fighters: [Soldier], station: BuyStation, check: (String, Bool, String) -> Void) {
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
            n.id = 9; n.kind = Mech.Kind.anvil.rawValue; n.vent = 77; n.flags = 4; n.features = Mech.Features.all.rawValue; n.heat = 140
            var w = ByteWriter(kind: .snapshot)
            n.encode(&w)
            var r = ByteReader(w.data)
            _ = (r.u32(), r.u8(), r.u8())
            check("the ANVIL's kind and venting cross the network in a mech's state", MechNet(&r) == n && r.ok && NetProtocol.version > 41, "")
            let events: [NetEvent] = [.plasmaShot(mech: 9, side: 1, pos: float3(1, 2, 3), vel: float3(0, -4, -130)), .plasmaHit(pos: float3(4, 5, 6), normal: float3(0, 1, 0)),
                                      .mechSmash(mech: 9, pos: float3(-7, 8, 9))]
            var ok = true
            var tags: [UInt8] = []
            for e in events {
                var ew = ByteWriter(kind: .snapshot)
                let head = ew.count
                e.encode(&ew)
                tags.append(ew.data[ew.data.startIndex + head])
                var er = ByteReader(ew.data)
                _ = (er.u32(), er.u8(), er.u8())
                if NetEvent(&er) != e || er.remaining != 0 { ok = false }
            }
            check("a plasma bolt fired, one bursting and a punch cross the network, as events 50, 51 and 52", ok && tags == [50, 51, 52], "\(tags)")
            check("a plasma bolt is projectile kind 5", Projectile.Kind(rawValue: 5) == .plasma, "")
        }

        // MARK: its parts

        if let parts = MechLook.manifest(.anvil) {
            let s = Mech.Spec.anvil
            func near(_ a: float3?, _ b: float3) -> Bool { a.map { length($0 - b / k) < 1e-3 } ?? false }
            let have = MechLook.needed(.anvil).allSatisfy { parts[$0] != nil }
            let joints = near(parts["pelvis"]?.points["hipR"], float3(s.hipHalf, 0, 0)) && near(parts["pelvis"]?.points["waist"], float3(0, s.waist, 0))
                && near(parts["hull"]?.points["shoulderR"], s.shoulder) && near(parts["hull"]?.points["podR"], Mech.anvilPod)
                && near(parts["hull"]?.points["eye"], s.cockpit) && near(parts["thigh"]?.points["knee"], float3(0, -s.thigh, 0))
                && near(parts["shin"]?.points["ankle"], float3(0, -s.shin, 0)) && near(parts["foot"]?.points["sole"], float3(0, -s.ankle, 0))
                && near(parts["upper_arm"]?.points["elbow"], Mech.anvilElbow) && near(parts["fist"]?.points["muzzle"], Mech.anvilMuzzle)
                && near(parts["pod"]?.points["muzzle"], Mech.anvilTube) && near(parts["pod"]?.points["t0"], Mech.anvilTube + float3(-1, 1, 0) * Mech.anvilTubeStep)
            check("the ANVIL's parts are all made, and their joints and muzzles are where the game poses them", have && joints, "\(parts.count) parts")
        } else {
            check("the ANVIL's parts file is there", false, "")
        }
        if let parts = MechLook.manifest(.standard) {
            func near(_ a: float3?, _ b: float3) -> Bool { a.map { length($0 - b / k) < 1e-3 } ?? false }
            check("and the first mech's still agree with its numbers", near(parts["torso"]?.points["shoulderR"], Mech.shoulder)
                  && near(parts["thigh"]?.points["knee"], float3(0, -Mech.thigh, 0)) && near(parts["arm_gun"]?.points["muzzle"], Mech.gunMuzzle), "")
        }

        // MARK: buying

        guard let r = game.royale else { return }
        game.mechs.removeAll()
        game.projectiles.removeAll()
        // The map's own people out of it: they fire at mechs.
        for s in game.soldiers where s.npc { s.alive = false }
        put(me, station.pos + float3(sin(station.yaw), 0, cos(station.yaw)) * 1.5)
        revive(me)
        me.mechID = nil
        me.money = 0
        let rows = game.royaleShop(for: me)
        check("a station sells the ANVIL beside the first mech, for $12,000", rows.contains { $0.item == .mech } && rows.contains { $0.item == .anvil && $0.price == 12000 && $0.code == 60 },
              rows.filter { $0.item.mechKind != nil }.map { "\($0.name) $\($0.price)" }.joined(separator: ", "))
        me.money = 11999
        check("not to someone without the money", !game.royaleBuy(RoyaleShopItem.anvil.rawValue, me) && game.mechs.isEmpty, "")
        me.money = 12500
        let bought = game.royaleBuy(RoyaleShopItem.anvil.rawValue, me)
        guard bought, let m = game.mechs.first, m.isAnvil else {
            check("with the money, an ANVIL is sold at a station", false, "")
            return
        }
        check("with the money, an ANVIL is sold at a station, and comes down where it was called", me.money == 500 && m.owner == me.id && m.dropT > 0, "")
        let owned = game.royaleShop(for: me)
        check("while it stands, the station shows its features and not the first mech's, and another mech of any kind",
              owned.filter { $0.item.mechFeature != nil }.map(\.item) == [.anvilArmor, .anvilPlasma, .anvilRockets, .anvilBoost, .anvilSmash]
                && [RoyaleShopItem.mech, .anvil, .sylvara].allSatisfy { k in owned.first { $0.item == k }?.available == true },
              owned.filter { $0.item.mechKind != nil }.map(\.name).joined(separator: ", "))
        me.money = 50000
        check("and won't sell it the first mech's cannon", !game.royaleBuy(RoyaleShopItem.mechCannon.rawValue, me) && m.features == .starting, "")
        let victim = fighters.first { $0 !== me && $0.squad != me.squad }!
        put(victim, m.pos)
        revive(victim)
        step(game.dropWait + 0.3)
        check("it falls from the sky and crushes whoever was under it", m.landed && !victim.alive, "")

        // MARK: climbing in

        put(me, m.pos + float3(cos(m.yaw), 0, -sin(m.yaw)) * (m.spec.radius + 1.5))
        var use = UserCmd(yaw: me.yaw, pitch: 0)
        use.use = true
        step(0.1, cmd: use)
        step(0.1)
        check("Use beside it climbs in", me.mechID == m.id && m.pilot == me.id, "")
        // Lifted in by the grab off its right fist (`MechBoardingAnvil.swift`): the canopy swings up and back, they are
        // held up at the sill, clear of the fist all the way, set in the seat, and the canopy comes down again.
        do {
            var widest: Float = 0, highest: Float = -9, nearest: Float = 9, heldAt: Float = 9, nearestAt: (Float, Float) = (0, 0)
            let ground = m.pos.y
            while m.embarkT < 1 && Game.boarding(m) {
                step(dt)
                let p = game.pose(of: m)
                let b = game.boardingState(m, game.pose(of: m, boarding: false)).boarding
                widest = Swift.max(widest, Game.anvilCanopyAngle(m))
                guard let feet = b.feet else { continue }
                highest = Swift.max(highest, feet.y - ground)
                if m.embarkT > 0.56 && m.embarkT < 0.6 { heldAt = Swift.min(heldAt, length(feet - p.torso.transformPoint(Mech.anvilHeld * k))) }
                // Their body (feet to head) against the fist's block and the forearm.
                for h in stride(from: Float(0.1), through: 1.8, by: 0.1) {
                    let q = p.fore[0].inverse.transformPoint(feet + float3(0, h, 0)) / k
                    let r = (q.x * q.x + q.y * q.y).squareRoot()
                    let gap: Float = q.z < -0.6 && q.z > -1.25 ? (r - 0.4) * k : q.z <= -0.1 && q.z >= -0.6 ? (r - 0.25) * k : 9
                    if gap < nearest { nearest = gap; nearestAt = (m.embarkT, h) }
                }
            }
            step(0.1)
            let seat = game.cockpit(of: m, game.pose(of: m))
            check("it lifts them in with its grab: the canopy swings up and back 150°, they're held over the sill, clear of its fist, and seated with the canopy shut",
                  widest > Mech.anvilCanopyOpen - 0.01 && highest > 6 && heldAt < 0.05 && nearest > 0 && Game.anvilCanopyAngle(m) == 0
                    && length(me.eye - seat) < 0.3,
                  String(format: "canopy %.0f°, feet %.1f m up, %.2f m from the sill, %.2f m from the fist at nearest (at %.2f, %.1f m up them), %.2f m from the seat",
                         widest * 180 / .pi, highest, heldAt, nearest, nearestAt.0, nearestAt.1, length(me.eye - seat)))
        }
        step(m.spec.embarkTime)
        check("it comes with half its armor (8,000) and its plasma fists, nothing else", m.health > 7600 && m.health <= 8000 && m.maxHealth == 8000 && m.features == .starting,
              "health \(Int(m.health))")
        // Climbing out: the way in played backward. The canopy swings up, they step up out of the seat onto the sill,
        // the grab comes back down round them, lifts them out clear of the fist and sets them on the ground in front of
        // it; then they climb in again.
        do {
            var out = UserCmd(yaw: me.yaw, pitch: 0)
            out.use = true
            step(0.1, cmd: out)
            check("Use in the seat begins climbing out: still its pilot while it lets them down", m.leaving && m.pilot == me.id && me.mechID == m.id, "")
            var widest: Float = 0, highest: Float = -9, nearest: Float = 9, knelt: Float = 0
            let ground = m.pos.y
            while m.leaving && m.pilot == me.id {
                step(dt)
                guard Game.boarding(m) else { continue }
                let p = game.pose(of: m)
                let b = game.boardingState(m, game.pose(of: m, boarding: false)).boarding
                widest = Swift.max(widest, Game.anvilCanopyAngle(m))
                knelt = Swift.max(knelt, m.states.kneel)
                guard let feet = b.feet else { continue }
                highest = Swift.max(highest, feet.y - ground)
                for h in stride(from: Float(0.1), through: 1.8, by: 0.1) {
                    let q = p.fore[0].inverse.transformPoint(feet + float3(0, h, 0)) / k
                    let r = (q.x * q.x + q.y * q.y).squareRoot()
                    nearest = Swift.min(nearest, q.z < -0.6 && q.z > -1.25 ? (r - 0.4) * k : q.z <= -0.1 && q.z >= -0.6 ? (r - 0.25) * k : 9)
                }
            }
            step(0.3)
            let g = map.world.groundHeight(at: me.pos + float3(0, 3, 0), radius: 0.3)
            let fwd = float3(-sin(m.yaw), 0, -cos(m.yaw))
            let rel = float2(me.pos.x - m.pos.x, me.pos.z - m.pos.z)
            let apart = length(rel), ahead = dot(rel, float2(fwd.x, fwd.z))
            check("on the way out its canopy swings open, it kneels, its grab lifts them out clear of its fist, and they stand on the ground in front of it",
                  widest > Mech.anvilCanopyOpen - 0.01 && knelt > 0.9 && highest > 6 && nearest > 0 && me.mechID == nil && m.pilot == nil && !m.leaving
                    && me.alive && abs(me.pos.y - g) < 0.3 && apart > m.spec.radius && apart < m.spec.radius + 14 && ahead > 0,
                  String(format: "canopy %.0f°, kneel %.2f, feet %.1f m up, %.2f m from the fist at nearest, %.1f m from it (%.1f m ahead), %.2f m off the ground",
                         widest * 180 / .pi, knelt, highest, nearest, apart, ahead, me.pos.y - g))
            var back = UserCmd(yaw: me.yaw, pitch: 0)
            back.use = true
            step(0.1, cmd: back)
            step(0.1)
            step(m.spec.embarkTime + 0.3)
            check("and Use there climbs in again", me.mechID == m.id && m.pilot == me.id && m.embarkT >= 1 && !m.leaving, "")
        }
        do {
            var bare = UserCmd(yaw: m.yaw, pitch: 0)
            bare.fire = true
            bare.jump = true
            bare.grenade = true
            bare.drop = true
            step(0.6, cmd: bare)
            check("as it comes, the trigger fires its plasma, and it has no rockets, dash or punch", m.heat > 0 && m.salvoLeft == 0 && m.dashes == m.spec.dashCharges
                  && m.swingT == 0 && !game.projectiles.contains { $0.mech == m.id && $0.kind == .mechRocket }, "")
            step(0.3)
        }
        let landedHealth = m.health
        me.money = 20000
        let featureRows = game.royaleShop(for: me).filter { $0.item.mechFeature.map { !m.features.contains($0) } == true }
        var spent = 0
        for row in featureRows where game.buy(row.code, for: me) { spent += row.price }
        check("bought from the cockpit a feature at a time, it has them all, and the other half of its armor is on: $13,500",
              m.features == .all && m.health == landedHealth + 8000 && spent == 13500 && me.money == 6500,
              featureRows.map { "\($0.name) $\($0.price)" }.joined(separator: ", ") + ", health \(Int(m.health))")
        // Its marks (`MechMarks.swift`): the same again and again, then as it was.
        do {
            for _ in 0..<2 { for f in [Mech.Features.armor, .cannon, .rockets, .boost, .sword] { game.fitNextMark(m, f) } }
            check("at Mk III it has 24,000 armor, its fists hit two thirds harder and run cooler, its punch reaches 6 m more",
                  m.maxHealth == 24000 && m.health > 23000 && m.power(.cannon) == 1.65 && m.heatScale < 1 && m.bladeReach == 6 && m.salvoSize == Mech.anvilSalvo + 4
                    && game.nextMark(m, .armor) == nil, "\(Int(m.health)) of \(Int(m.maxHealth))")
            m.marks = Mech.Marks()
            m.health = Swift.min(m.health, m.maxHealth)
            m.dashes = Swift.min(m.dashes, m.dashCharges)
        }

        // MARK: walking

        let ways = (0..<16).map { Float($0) * .pi / 8 }
        func room(_ yaw: Float) -> Float {
            let d = viewForward(yaw: yaw, pitch: 0)
            return [Float(3), 7, 12].map { h in map.world.raycast(origin: m.pos + float3(0, h, 0) + d * m.spec.radius, dir: d, maxT: 60)?.t ?? 60 }.min()!
        }
        let open = ways.max { room($0) < room($1) }!
        m.yaw = open
        m.legYaw = open
        me.yaw = open
        let start = m.pos
        var walk = UserCmd(yaw: open, pitch: 0)
        walk.forward = 1
        /// The whole body over a stride or two: how far the hips sway and bob, how far the hull twists and rolls, how
        /// straight the knees get, and how fast a foot bearing its weight slides over the ground.
        struct Gait {
            var sway = (lo: Float(0), hi: Float(0))
            var bob = (lo: Float.greatestFiniteMagnitude, hi: -Float.greatestFiniteMagnitude)
            var twist = (lo: Float(0), hi: Float(0))
            var roll = (lo: Float(0), hi: Float(0))
            var knee = (lo: Float(180), hi: Float(0))
            var slide: Float = 0
            var slideSum: Float = 0
            var planted = 0
            var last: [float3?] = [nil, nil]
            var description: String {
                String(format: "hips sway %.2f to %.2f m and bob %.2f m, hull twists %.1f°, rolls %.1f°, knees %.0f° to %.0f°, a planted foot slides %.2f m/s at most (%.2f on average)",
                       sway.lo, sway.hi, bob.hi - bob.lo, (twist.hi - twist.lo) * 180 / .pi, (roll.hi - roll.lo) * 180 / .pi, knee.lo, knee.hi,
                       slide, planted > 0 ? slideSum / Float(planted) : 0)
            }
        }
        func gait(_ cmd: UserCmd, seconds: Float) -> Gait {
            var g = Gait()
            for _ in 0..<Int(seconds / dt) {
                game.update(dt: dt, playerCmd: cmd)
                let p = game.pose(of: m)
                let right = float3(cos(m.legYaw), 0, -sin(m.legYaw)), fwd = float3(-sin(m.legYaw), 0, -cos(m.legYaw))
                let off = dot(p.pelvis.translation - m.pos, right)
                g.sway = (Swift.min(g.sway.lo, off), Swift.max(g.sway.hi, off))
                let up = p.pelvis.translation.y - m.pos.y
                g.bob = (Swift.min(g.bob.lo, up), Swift.max(g.bob.hi, up))
                let hullFwd = -float3(p.torso.columns.2.x, p.torso.columns.2.y, p.torso.columns.2.z)
                let tw = atan2(dot(hullFwd, -right), dot(hullFwd, fwd)) - wrapAngle(m.yaw - m.legYaw)
                g.twist = (Swift.min(g.twist.lo, tw), Swift.max(g.twist.hi, tw))
                let hullUp = float3(p.torso.columns.1.x, p.torso.columns.1.y, p.torso.columns.1.z)
                let rl = asin(simd_clamp(dot(hullUp, right), -1, 1))
                g.roll = (Swift.min(g.roll.lo, rl), Swift.max(g.roll.hi, rl))
                for i in 0..<2 {
                    let a = normalize(p.hip[i] - p.knee[i]), b = normalize(p.ankle[i] - p.knee[i])
                    let angle = acos(simd_clamp(dot(a, b), -1, 1)) * 180 / .pi
                    g.knee = (Swift.min(g.knee.lo, angle), Swift.max(g.knee.hi, angle))
                    // Bearing its weight: from setting the foot down to lifting it (`Mech.pose`).
                    let sole = p.ankle[i] - float3(0, m.spec.ankle, 0)
                    let down = sin(m.stride + (i == 0 ? 0 : .pi)) >= 0
                    if down, let was = g.last[i] {
                        let v = length(float2(sole.x - was.x, sole.z - was.z)) / dt
                        g.slide = Swift.max(g.slide, v)
                        g.slideSum += v
                        g.planted += 1
                    }
                    g.last[i] = down ? sole : nil
                }
            }
            return g
        }
        // Up to speed first; then two strides or more.
        _ = gait(walk, seconds: 1.2)
        let walkGait = gait(walk, seconds: 1.8)
        let walked = length(float2(m.pos.x - start.x, m.pos.z - start.z))
        print("  walking: " + walkGait.description)
        check("it walks, slower than the first mech, its hips swaying over the foot that is down, its feet planted, its knees never locked",
              walked > 12 && walked < 32 && walkGait.sway.lo < -0.15 && walkGait.sway.hi > 0.15 && walkGait.knee.hi < 176 && walkGait.slide < 0.6
                && (walkGait.twist.hi - walkGait.twist.lo) < 0.25, String(format: "%.1f m in 3 s", walked))
        var run = walk
        run.sprint = true
        _ = gait(run, seconds: 1.2)
        let runGait = gait(run, seconds: 1.5)
        print("  running: " + runGait.description)
        check("and runs at 15 m/s, three quarters of the first mech's pace, its feet planted as it goes", m.speed > 12 && m.speed < 15.5 && runGait.slide < 1.0
              && runGait.knee.hi < 177, String(format: "%.1f m/s", m.speed))
        var dash = run
        dash.jump = true
        let dashesBefore = m.dashes
        step(0.1, cmd: dash)
        check("Jump dashes, using a charge", m.dashes < dashesBefore && (m.speed > m.spec.runSpeed + 4 || m.dashT > 0), String(format: "%.1f m/s", m.speed))
        step(0.8, cmd: UserCmd(yaw: m.yaw, pitch: 0))
        check("the pilot rides in its dome", length(me.eye - game.cockpit(of: m, game.pose(of: m))) < 0.3, "")
        step(1)

        // MARK: the plasma cannons, at someone on foot

        func aimAt(_ point: float3) -> UserCmd {
            let a = Mech.aim(at: point, from: m, yaw: m.yaw)
            return UserCmd(yaw: a.yaw, pitch: a.pitch)
        }
        let target = fighters.first { $0 !== me && $0.squad != me.squad && $0 !== victim }!
        revive(target)
        put(target, m.pos + viewForward(yaw: m.yaw, pitch: 0) * 32)
        var fire = aimAt(target.chest)
        fire.fire = true
        // The first bolt, flying: a few frames after it left it is still on its way, at the speed of a bolt.
        var firstMuzzles: [float3] = []
        var inFlight = false, speedOK = false
        for f in 0..<Int(1.4 / dt) {
            fire = aimAt(target.chest)
            fire.fire = true
            game.update(dt: dt, playerCmd: fire)
            for b in game.projectiles where b.kind == .plasma && b.mech == m.id && b.life > Mech.plasmaLife - dt * 0.5 {
                if firstMuzzles.count < 2 { firstMuzzles.append(b.pos) }
            }
            if f == 4, let b = game.projectiles.first(where: { $0.kind == .plasma && $0.mech == m.id }) {
                inFlight = length(b.pos - target.chest) > 5
                speedOK = abs(length(b.vel) - Mech.plasmaSpeed) < 1
            }
            if !target.alive || target.kit.downed { break }
        }
        check("the plasma cannons fire bolts that fly, at 130 m/s, a fist at a time", inFlight && speedOK && firstMuzzles.count == 2
              && length(firstMuzzles[0] - firstMuzzles[1]) > 3, firstMuzzles.count == 2 ? String(format: "the first two left %.1f m apart", length(firstMuzzles[0] - firstMuzzles[1])) : "")
        check("and bring down someone on foot in front of it", !target.alive || target.kit.downed || target.health < 40,
              String(format: "health %.0f, heat %.2f", target.health, m.heat))

        // MARK: at an enemy mech

        step(1.5)
        let rival = fighters.first { $0 !== me && $0.squad != me.squad && $0 !== victim && $0 !== target }!
        revive(rival)
        let theirs = Mech(id: 88, owner: rival.id, squad: rival.squad, at: m.pos + viewForward(yaw: m.yaw, pitch: 0) * 45, yaw: m.yaw + .pi)
        theirs.dropT = 0
        theirs.pos.y = game.mechGround(theirs.pos + float3(0, 3, 0))
        game.mechs.append(theirs)
        put(rival, theirs.pos)
        game.boardMech(rival, theirs)
        theirs.embarkT = 1
        let hullBefore = theirs.health
        for _ in 0..<Int(1.2 / dt) {
            var f = aimAt(theirs.pos + float3(0, Mech.hipHeight + Mech.waist, 0))
            f.fire = true
            game.update(dt: dt, playerCmd: f)
        }
        check("its bolts burst on another mech and hurt it", hullBefore - theirs.health > 600, String(format: "hull %.0f to %.0f", hullBefore, theirs.health))

        // MARK: overheating and venting

        var shotsWhileVenting = 0, ventedAt: Float = -1, heatTop: Float = 0
        var t: Float = 0
        while t < 8 {
            var f = aimAt(theirs.pos + float3(0, Mech.hipHeight + Mech.waist, 0))
            f.fire = true
            game.update(dt: dt, playerCmd: f)
            t += dt
            heatTop = Swift.max(heatTop, m.heat)
            if m.venting > 0 && ventedAt < 0 { ventedAt = t }
            if ventedAt >= 0 && m.venting > 0.1 && t > ventedAt + 0.1 {
                shotsWhileVenting += game.projectiles.filter { $0.kind == .plasma && $0.mech == m.id && $0.life > Mech.plasmaLife - dt * 0.5 }.count
            }
            if ventedAt >= 0 && m.venting <= 0 { break }
        }
        check("held on the trigger it heats until too hot, then locks and vents", heatTop >= 1 && ventedAt > 2 && ventedAt < 6 && shotsWhileVenting == 0,
              String(format: "too hot after %.1f s; %d shots while venting", ventedAt, shotsWhileVenting))
        // (The step it is done venting, the trigger still held, it fires again.)
        check("and after venting it is cool and fires again", m.heat < 0.1 && !m.overheated && m.venting == 0
              && game.projectiles.contains { $0.kind == .plasma && $0.mech == m.id && $0.life > Mech.plasmaLife - dt * 0.5 }, String(format: "heat %.2f, after %.1f s", m.heat, t))
        for _ in 0..<Int(0.9 / dt) {
            var f = aimAt(theirs.pos + float3(0, Mech.hipHeight + Mech.waist, 0))
            f.fire = true
            game.update(dt: dt, playerCmd: f)
        }
        let warm = m.heat
        var vent = UserCmd(yaw: m.yaw, pitch: m.pitch)
        vent.reload = true
        game.update(dt: dt, playerCmd: vent)
        check("Reload vents it sooner, for less time the cooler it is", warm > 0.15 && m.venting > 0 && m.venting < Mech.ventTime * 0.6,
              String(format: "heat %.2f, %.1f s to vent", warm, m.venting))
        step(Mech.ventTime)

        // MARK: the shoulder rockets

        var salvo = aimAt(theirs.pos + float3(0, Mech.hipHeight + Mech.waist, 0))
        salvo.grenade = true
        var seen: [float3] = []
        for f in 0..<Int(0.9 / dt) {
            game.update(dt: dt, playerCmd: f == 0 ? salvo : aimAt(theirs.pos + float3(0, Mech.hipHeight + Mech.waist, 0)))
            for b in game.projectiles where b.kind == .mechRocket && b.mech == m.id && b.life > 5 - dt * 0.5 { seen.append(b.pos) }
        }
        let right = float3(cos(m.yaw), 0, -sin(m.yaw))
        let sides = seen.map { dot($0 - m.pos, right) }
        check("Grenade fires a salvo of six from both shoulder boxes, three from each", seen.count == 6 && sides.filter { $0 > 1.5 }.count == 3
              && sides.filter { $0 < -1.5 }.count == 3 && m.rocketCool > 0, "\(seen.count) rockets, \(sides.map { String(format: "%.1f", $0) })")
        step(1.5)
        game.mechs.removeAll { $0 === theirs }
        rival.mechID = nil
        rival.alive = false

        // MARK: the ground smash

        let front = fighters.last { $0 !== me && $0.squad != me.squad && $0 !== victim && $0 !== target && $0 !== rival }!
        let behind = fighters.last { $0 !== me && $0.squad != me.squad && $0 !== victim && $0 !== target && $0 !== rival && $0 !== front }!
        let farOff = fighters.last { s in s !== me && s.squad != me.squad && ![victim, target, rival, front, behind].contains { $0 === s } }!
        let ahead = viewForward(yaw: m.yaw, pitch: 0)
        for v in [front, behind, farOff] { revive(v) }
        for v in [front, behind] { v.kit.plate = 3; v.kit.shield = 75 }
        put(front, m.pos + ahead * 9)
        put(behind, m.pos - ahead * 15)
        put(farOff, m.pos - ahead * (Mech.smashRadius + 12))
        // And a mech of another squad's beside it, out of its arms' reach.
        game.mechSerial += 1
        let beside = Mech(id: game.mechSerial, owner: rival.id, squad: rival.squad, at: m.pos + float3(cos(m.yaw), 0, -sin(m.yaw)) * 16, yaw: 0, kind: .standard)
        beside.dropT = 0
        beside.health = 12000
        game.mechs.append(beside)
        var smash = UserCmd(yaw: m.yaw, pitch: 0)
        smash.drop = true
        game.update(dt: dt, playerCmd: smash)
        let swung = m.swingT > 0
        var highest: Float = 0, lowest: Float = 100, fellAt: Float = 0
        for f in 0..<Int(Mech.smashTime / dt) {
            game.update(dt: dt, playerCmd: UserCmd(yaw: m.yaw, pitch: 0))
            let p = game.pose(of: m), y = m.smashPoint(p).y - m.pos.y
            highest = Swift.max(highest, y)
            lowest = Swift.min(lowest, y)
            if fellAt == 0, !front.alive || front.kit.downed { fellAt = Float(f + 1) * dt }
        }
        check("Drop smashes the ground: both fists over its head, then into the ground, and everyone round it goes down as they land, in front and behind, shield and all, but nobody past its reach",
              swung && (!front.alive || front.kit.downed) && (!behind.alive || behind.kit.downed) && farOff.alive && !farOff.kit.downed
                && highest > m.spec.hipHeight + 4 && lowest < 2.2 && abs(fellAt - Mech.smashStrike) < 0.15,
              String(format: "front %.0f, behind %.0f, far off %.0f; its fists from %.1f m up to %.1f m; they fell %.2f s in", front.health, behind.health, farOff.health, highest, lowest, fellAt))
        check("and a mech beside it is badly hurt", beside.health < 12000 - 1500, String(format: "%.0f off it", 12000 - beside.health))
        game.mechs.removeAll { $0 === beside }
        game.update(dt: dt, playerCmd: smash)
        check("it can't smash again straight away", m.swingT <= 0 && m.swingCool > 3, String(format: "%.1f s to wait", m.swingCool))
        step(Mech.smashRest + 0.2)
        game.update(dt: dt, playerCmd: smash)
        check("but it can after its rest", m.swingT > 0, "")
        step(Mech.smashTime + 0.2)

        // MARK: stomping

        let under = behind
        revive(under)
        let across = float3(cos(m.yaw), 0, -sin(m.yaw))
        put(under, m.pos + ahead * 8 + across * (m.spec.hipHalf + m.spec.footOut * k))
        var stride = UserCmd(yaw: m.yaw, pitch: 0)
        stride.forward = 1
        step(3, cmd: stride)
        check("walking over someone crushes them", !under.alive || under.kit.downed, String(format: "health %.0f", under.health))
        for v in [front, behind, target, victim] { v.alive = false; v.kit = RoyaleKit() }

        // MARK: the client's view of it

        let saved = game.role
        let net = game.royaleNet()?.mechs ?? []
        let hostMech = m
        game.mechs.removeAll()
        game.role = .client
        game.applyMechNet(net)
        let seenThere = game.mechs.first
        check("a client takes it in as an ANVIL, armed as the host has it", seenThere?.isAnvil == true && seenThere?.features == .all
              && seenThere?.health == hostMech.health.rounded(.up), "")
        let before = game.projectiles.count
        if let c = seenThere {
            game.applyNetEvent(.plasmaShot(mech: UInt8(c.id & 255), side: 1, pos: c.pos + float3(0, 9, 0), vel: float3(0, 0, -130)), you: -1)
        }
        let flying = game.projectiles.count == before + 1 && game.projectiles.last?.kind == .plasma && seenThere?.fistKick[1] == 1
        game.clientStepMechs(dt: 0.1)
        let moved = game.projectiles.last.map { $0.kind == .plasma && abs($0.pos.z - (seenThere!.pos.z - 13)) < 1 } ?? false
        if let b = game.projectiles.last { game.applyNetEvent(.plasmaHit(pos: b.pos, normal: float3(0, 1, 0)), you: -1) }
        check("and sees its bolts fly from the fist the host says, until the host says where they burst", flying && moved
              && !game.projectiles.contains { $0.kind == .plasma }, "")
        game.mechs = [hostMech]
        game.role = saved
        me.mechID = hostMech.id

        // MARK: wrecked

        game.damageMech(hostMech, hostMech.health + 1, by: nil, at: hostMech.pos + float3(0, 3, 0))
        check("wrecked, it throws its pilot clear, alive, and collapses", game.mechs.contains { $0 === hostMech } && hostMech.wrecked
              && me.mechID == nil && me.alive && me.vel.y > 10, "")
        step(Mech.wreckTime + 0.1)
        check("and goes up a moment later", game.mechs.isEmpty, "")
        step(4)
        check("and they may buy another, of either kind", game.canBuyMech(me) && r.phase == .live, "")
    }
}
