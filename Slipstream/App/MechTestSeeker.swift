import Foundation
import simd

/// `--mech-test`, THE SEEKER (`MechSeeker.swift`): its state crosses the network and a client takes it in; its parts file
/// agrees with the game's numbers; a station sells it for $20,000 with all 20,000 of its armour, and its vines after for
/// $12,000; it is about GABRIEL's height and slower than everything but its own walk; its fist breaks into a building in
/// front of it, knocking lumps out of it, and strikes a mech in front of it hard; Fire tears a lump out of a wall (a hole
/// left), Fire again throws it, and it comes down on an enemy mech and hurts it, and on someone on foot; the lump in its
/// claw swung instead hits harder, twice, then breaks up; the shove hurts and pushes a mech in front of it; its vines
/// left on the ground behind it poison enemies standing in them and nobody else, and wither; and the grasp holds every
/// enemy within its reach, poisoning them, mashing Jump tears them free, and a mech in it is slowed.
extension MechTest {
    static func seekerChecks(game: Game, map: GameMap, me: Soldier, fighters: [Soldier], station: BuyStation, check: (String, Bool, String) -> Void) {
        let dt: Float = 1 / 60
        let k = Mech.size
        func put(_ s: Soldier, _ p: float3) {
            s.pos = float3(p.x, map.world.groundHeight(at: p + float3(0, 2, 0), radius: 0.2), p.z)
            s.vel = .zero
            s.kit.aboard = false
            s.onGround = true
            s.motion = Motion()
        }
        // (Everyone this brings down could leave nobody standing against it, and the match would end: kept going.)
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
            s.vineFree = 0
        }
        func stand(_ who: Mech, at p: float3) {
            who.pos = float3(p.x, game.mechGround(p + float3(0, 3, 0)), p.z)
            who.vel = .zero
        }

        // MARK: the network

        do {
            var n = MechNet()
            n.id = 14; n.kind = Mech.Kind.seeker.rawValue; n.health = 20000
            var s = SeekerNet()
            s.rock = 2; s.punchT = 30; s.tearT = 0; s.throwT = 77; s.swingT = 0; s.shoveT = 12; s.shoveCool = 40
            s.graspT = 55; s.graspCool = 0; s.tearAt = float3(4, 1, -300); s.held = [3, 7, 11]; s.heldMechs = [2]
            n.seeker = s
            n.features = Mech.Features([.armor, .cannon, .sword, .grasp]).rawValue
            var w = ByteWriter(kind: .snapshot)
            n.encode(&w)
            var r = ByteReader(w.data)
            _ = (r.u32(), r.u8(), r.u8())
            check("THE SEEKER's boulder, moves, grasp and who it holds cross the network in a mech's state",
                  MechNet(&r) == n && r.ok && r.remaining == 0, "")
        }

        // MARK: its parts

        if let parts = MechLook.manifest(.seeker) {
            let s = Mech.Spec.seeker
            func near(_ a: float3?, _ b: float3) -> Bool { a.map { length($0 - b / k) < 2e-3 } ?? false }
            func nearRaw(_ a: float3?, _ b: float3) -> Bool { a.map { length($0 - b) < 2e-3 } ?? false }
            let missing = MechLook.needed(.seeker).filter { parts[$0] == nil }
            let joints = near(parts["pelvis"]?.points["hipR"], float3(s.hipHalf, 0, 0)) && near(parts["pelvis"]?.points["waist"], float3(0, s.waist, 0))
                && near(parts["torso"]?.points["shoulderR"], s.shoulder) && near(parts["torso"]?.points["eye"], s.cockpit)
                && near(parts["thigh"]?.points["knee"], float3(0, -s.thigh, 0)) && near(parts["shin"]?.points["ankle"], float3(0, -s.shin, 0))
                && nearRaw(parts["upper_arm_r"]?.points["elbow"], float3(0, -Mech.seekerUpperArm, 0))
                && nearRaw(parts["forearm_r"]?.points["wrist"], float3(0, -Mech.seekerWrist, 0))
            check("THE SEEKER's parts are all made, and their joints are where the game poses them", missing.isEmpty && joints,
                  missing.isEmpty ? "\(parts.count) parts" : "missing \(missing.joined(separator: ", "))")
            // Its cab (`MechBoardingSeeker.swift`): the eyes on the hatch where the game draws their glow, the seat's eye
            // behind the window, and the hatch, shut, closing on the head it was cut from.
            let hatch = parts["hatch"]?.points
            let eyes = nearRaw(hatch?["eyeR"], Mech.seekerEye(1) - Mech.seekerHinge) && nearRaw(hatch?["eyeL"], Mech.seekerEye(-1) - Mech.seekerHinge)
            check("THE SEEKER's eyes are on its hatch, and its pilot's eye is behind the window, in the head",
                  eyes && hatch?["lugR"] != nil && hatch?["boltR"] != nil && abs(Mech.seekerSeatEye.z - (-0.62)) < 0.05,
                  "eyeR \(hatch?["eyeR"].map { "\($0)" } ?? "none")")
        } else {
            check("THE SEEKER's parts file is there", false, "")
        }

        // MARK: its size and speed

        let seekerSpec = Mech.Spec.seeker
        check("it is about GABRIEL's height", abs(seekerSpec.height / Mech.Spec.cleric.height - 1) < 0.08,
              String(format: "%.1f m to %.1f m", seekerSpec.height, Mech.Spec.cleric.height))
        let others = Mech.Kind.allCases.filter { $0 != .seeker }
        check("and the slowest walker of all, with no dash", seekerSpec.walkSpeed < others.map(\.spec.walkSpeed).min() ?? 0 && seekerSpec.dashCharges == 0,
              String(format: "%.1f / %.1f m/s", seekerSpec.walkSpeed, seekerSpec.runSpeed))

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
        check("a station sells THE SEEKER beside the others, for $20,000", rows.contains { $0.item == .seeker && $0.price == 20000 && $0.code == 86 },
              rows.filter { $0.item.mechKind != nil }.map { "\($0.name) $\($0.price)" }.joined(separator: ", "))
        me.money = Game.maxMoney
        guard game.royaleBuy(RoyaleShopItem.seeker.rawValue, me), let m = game.mechs.first, m.isSeeker else {
            check("with the money, a SEEKER is sold at a station", false, "")
            return
        }
        check("with the money, a SEEKER is sold, and comes down where it was called", me.money == 10000 && m.owner == me.id && m.dropT > 0, "")
        let owned = game.royaleShop(for: me)
        let graspRow = owned.first { $0.item == .seekerGrasp }
        check("then its vines, for $12,000", graspRow?.price == Mech.seekerGraspPrice && graspRow?.code == 87,
              owned.filter { $0.item.mechFeature != nil }.map { "\($0.name) $\($0.price)" }.joined(separator: ", "))
        step(game.dropWait + 0.3)
        put(me, m.pos + float3(cos(m.yaw), 0, -sin(m.yaw)) * (m.spec.radius + 1.5))
        var use = UserCmd(yaw: me.yaw, pitch: 0)
        use.use = true
        step(0.1, cmd: use)
        step(0.1)
        step(m.spec.embarkTime)
        check("Use beside it climbs in: all 20,000 of its armour, its claw and its fist", me.mechID == m.id && m.health == 20000
              && m.features == [.armor, .cannon, .sword], "health \(Int(m.health))")
        let standing = game.pose(of: m)
        let top = m.shapes(standing).map { Swift.max($0.a.y, $0.b.y) + $0.r }.max() ?? 0
        check("standing, it is as tall as it says", abs(top - m.pos.y - m.spec.height) < m.spec.height * 0.12,
              String(format: "%.1f m", top - m.pos.y))
        // Climbing out: the way in played backward (`MechBoardingSeeker.swift`). The hatch drops open, the talons take
        // them off the step and set them down on the ground in front of it, and the hatch shuts behind them; then in again.
        do {
            step(0.2)
            var out = UserCmd(yaw: me.yaw, pitch: 0)
            out.use = true
            step(0.1, cmd: out)
            check("THE SEEKER: Use in the seat begins climbing out, still its pilot while it lets them down",
                  m.leaving && m.pilot == me.id && me.mechID == m.id, "")
            var opened: Float = 0, carried: Float = 0, shutAgain = false
            for _ in 0..<Int(m.spec.embarkTime * Mech.leaveTimeScale * 0.95 * 60) {
                step(1.0 / 60)
                let angle = Game.seekerHatchAngle(m)
                opened = Swift.max(opened, angle)
                if opened > 1 && angle < 0.05 { shutAgain = true }
                if let feet = game.leavingFeet(m), m.embarkT > Mech.boardGrip.1, m.embarkT < Mech.boardStepIn.0 {
                    let g = map.world.groundHeight(at: feet + float3(0, 3, 0), radius: 0.3)
                    carried = Swift.max(carried, feet.y - g)
                }
            }
            step(m.spec.embarkTime * Mech.leaveTimeScale * 0.05 + 0.4)
            let ground = map.world.groundHeight(at: me.pos + float3(0, 3, 0), radius: 0.3)
            let apart = length(float2(me.pos.x - m.pos.x, me.pos.z - m.pos.z))
            check("on the way out its hatch drops open and its talons carry them down; then they stand on the ground in front of it, out, and the hatch is shut",
                  opened > 1.4 && carried > 2 && shutAgain && Game.seekerHatchAngle(m) == 0
                  && me.mechID == nil && m.pilot == nil && !m.leaving && me.alive && abs(me.pos.y - ground) < 0.3 && apart > 2 && apart < m.spec.radius + 8,
                  String(format: "hatch %.2f, carried %.1f m up, %.1f m from it, %.2f m off the ground", opened, carried, apart, me.pos.y - ground))
            // (It sets them down at arm's length, further out than Use reaches: they walk back to it.)
            step(0.2)
            put(me, m.pos + float3(cos(m.yaw), 0, -sin(m.yaw)) * (m.spec.radius + 1.5))
            use = UserCmd(yaw: me.yaw, pitch: 0)
            use.use = true
            step(0.1, cmd: use)
            step(m.spec.embarkTime + 0.2)
            check("and Use beside it climbs back into THE SEEKER", me.mechID == m.id && m.pilot == me.id && m.embarkT >= 1, "")
        }

        let foes = fighters.filter { $0.squad != me.squad }
        let rival = foes.count > 4 ? foes[4] : foes[0]
        revive(rival)
        rival.brain = nil
        put(rival, seekerParking(station))
        func aimAt(_ q: float3) -> UserCmd {
            let a = Mech.aim(at: q, from: m, yaw: m.yaw)
            return UserCmd(yaw: a.yaw, pitch: a.pitch)
        }
        func face(_ yaw: Float) {
            m.yaw = yaw
            m.legYaw = yaw
        }
        func press(_ set: (inout UserCmd) -> Void, then seconds: Float) {
            var c = UserCmd(yaw: m.yaw, pitch: 0)
            set(&c)
            game.royale?.phase = .live; game.update(dt: dt, playerCmd: c)
            step(seconds, cmd: UserCmd(yaw: m.yaw, pitch: 0))
        }
        // A piece of debris put down in front of it, and picked up.
        func arm() {
            game.dropLump(at: m.pos + viewForward(yaw: m.yaw, pitch: 0) * 9, brick: false)
            press({ $0.fire = true }, then: Mech.tearTime + 0.1)
        }

        // MARK: the fist, at a building

        // A building's outer wall on the ground floor, with open level ground in front of it to stand on.
        let stoodAt = m.pos
        var walls: [(at: float3, n: float3, from: float3)] = []
        if let city = map.city {
            for b in city.boxes where walls.count < 6 && Game.isWallBox(b) && b.flags & CityBox.interior == 0 {
                let sz = b.max - b.min
                guard sz.y > 2.4, Swift.max(sz.x, sz.z) > 1.8, Swift.min(sz.x, sz.z) < 1, length(b.center - m.pos) < 2500 else { continue }
                let sides = sz.x < sz.z ? [float3(1, 0, 0), float3(-1, 0, 0)] : [float3(0, 0, 1), float3(0, 0, -1)]
                for n in sides where walls.count < 6 && !walls.contains(where: { length($0.at - b.center) < 40 }) {
                    var at = b.center
                    if n.x > 0 { at.x = b.max.x } else if n.x < 0 { at.x = b.min.x } else if n.z > 0 { at.z = b.max.z } else { at.z = b.min.z }
                    let from = at + n * 11
                    let g = game.mechGround(from + float3(0, 3, 0))
                    guard abs(b.min.y - g) < 1.5, LevelGround.unevenness(map.world, at, reach: 20) < 1, !game.mechBlocked(float3(from.x, g, from.z), .seeker),
                          !game.mechBlocked(float3(from.x, g, from.z) + n * 6, .seeker) else { continue }
                    at.y = g + 6
                    guard game.structureAlong(at + n * 3, at - n * 0.5, within: 0.5) != nil,
                          // (Plain wall for a metre and a half round where the fist lands.)
                          [float2(0, 0), float2(-1.5, 0), float2(1.5, 0), float2(0, -1.5), float2(0, 1.5)].allSatisfy({
                              game.planHole(at: at + float3(-n.z, 0, n.x) * $0.x + float3(0, $0.y, 0), normal: n, kind: WallHole.fist) != nil }),
                          // (And as tall as its shoulder, not a roof there.)
                          game.structureAlong(at + n * 3 + float3(0, 6, 0), at - n * 0.5 + float3(0, 6, 0), within: 0.5) != nil else { continue }
                    walls.append((at, n, float3(from.x, g, from.z)))
                }
            }
        }
        // The first of them that its shoulder's line meets as plain wall, not a window or a ledge over it.
        let wall = walls.first { w in
            stand(m, at: w.from)
            let holes = game.world.damage.current.holes.count
            face(atan2(w.n.x, w.n.z))
            step(0.6, cmd: UserCmd(yaw: m.yaw, pitch: 0))
            press({ $0.melee = true }, then: Mech.punchTime + 0.1)
            let made = game.world.damage.current.holes.count > holes
            game.resetDestruction()
            return made
        } ?? walls.first
        // Nothing to throw yet: Fire does nothing.
        game.collapse.lumps.removeAll()
        press({ $0.fire = true }, then: Mech.tearTime + 0.1)
        check("with no debris in reach, Fire does nothing", m.seeker.rock == 0 && m.seeker.tearT == 0 && game.lumpsInReach(m) == 0, "")
        if let w = wall {
            stand(m, at: w.from)
            face(atan2(w.n.x, w.n.z))
            step(0.6, cmd: UserCmd(yaw: m.yaw, pitch: 0))
            let pieces = game.collapse.lumps.count
            let holes = game.world.damage.current.holes.count
            let debris = game.collapse.debris.count
            let hurt = game.collapse.hurt.values.reduce(0, +)
            press({ $0.melee = true }, then: Mech.punchTime + 0.1)
            let made = game.world.damage.current.holes.count - holes
            let lumps = game.collapse.debris.count - debris
            let struck = game.collapse.hurt.values.reduce(0, +) - hurt
            check("its fist breaks into the building in front of it: a hole, the wall round it hurt, and lumps of it knocked loose",
                  made >= 1 && struck > 0 && lumps > 0, String(format: "%d holes, %.0f hurt, %d lumps", made, struck, lumps))
            check("and a piece of debris left lying at its foot, in its claw's reach", game.collapse.lumps.count >= pieces + 1 && game.lumpsInReach(m) >= 1,
                  "\(game.collapse.lumps.count - pieces) pieces, \(game.lumpsInReach(m)) in reach")
            // Punched again and again, the wall gives: parts of the building come down.
            let down = game.world.damage.current.down.count
            let beforeFall = game.collapse.lumps.count
            for _ in 0..<8 { press({ $0.melee = true }, then: Mech.punchTime + Mech.punchRest + 0.05) }
            step(1)
            check("punched on, parts of the building come down, leaving more debris lying about", game.world.damage.current.down.count > down
                  && game.collapse.lumps.count > beforeFall, "\(game.world.damage.current.down.count - down) parts down, \(game.collapse.lumps.count - beforeFall) pieces")

            // MARK: the claw: debris picked up

            step(0.5, cmd: UserCmd(yaw: m.yaw, pitch: 0))
            let lying = game.collapse.lumps.count
            press({ $0.fire = true }, then: Mech.tearTime + 0.1)
            check("Fire with debris in reach picks a piece up: in the claw, and gone from the ground",
                  m.seeker.rock != 0 && game.collapse.lumps.count == lying - 1 && m.seeker.swings == Mech.rockSwings, "rock \(m.seeker.rock)")

            // MARK: the claw: rubble

            // The heap where the building came down, with no debris lying about (as if it fell before there was a
            // SEEKER): stood on top of it, Fire pulls chunk after chunk out of it.
            let heaps = game.world.damage.current.fallen.values.filter { !$0.field.isEmpty }
            var peak: float3?
            for f in heaps {
                let fd = f.field
                for k in 0..<fd.nz { for i in 0..<fd.nx {
                    let c = k * fd.nx + i
                    for l in fd.layers where !l.floor[c].isNaN && l.top[c] - l.floor[c] > 1 && l.top[c] > (peak?.y ?? -1e9) {
                        peak = float3(fd.x0 + (Float(i) + 0.5) * HeapField.cell, l.top[c], fd.z0 + (Float(k) + 0.5) * HeapField.cell)
                    }
                } }
            }
            if let top = peak {
                game.collapse.lumps.removeAll()
                m.seeker.rock = 0
                stand(m, at: top + float3(0, 2, 0))
                step(0.5, cmd: UserCmd(yaw: m.yaw, pitch: 0))
                let raised = m.pos.y - game.mechGround(w.from + float3(0, 3, 0))
                var pulled = 0
                for _ in 0..<3 {
                    m.seeker.rock = 0
                    press({ $0.fire = true }, then: Mech.tearTime + 0.1)
                    if m.seeker.rock != 0 && game.collapse.lumps.isEmpty { pulled += 1 }
                }
                check("stood on a heap of rubble with no debris lying about, Fire pulls chunk after chunk out of it",
                      pulled == 3 && game.rubbleInReach(m) != nil, String(format: "%d of 3, standing %.1f m up on it", pulled, raised))
                // And the debris below, from up on the heap.
                let below = float3(m.pos.x, m.pos.y - 9, m.pos.z) + viewForward(yaw: m.yaw, pitch: 0) * 8
                game.collapse.lumps = [SeekerLump(at: below, brick: false, born: game.time, turn: 0)]
                check("and from up on it, debris lying 9 m below is in reach", game.lumpsInReach(m) == 1, "")
                game.collapse.lumps.removeAll()
            } else {
                check("a heap of rubble where the building came down", false, "\(heaps.count) heaps")
            }
            m.seeker.rock = 0

            func fin(_ v: float3) -> Bool { v.x.isFinite && v.y.isFinite && v.z.isFinite }
            // Pressed into the wall, its shoulder inside it: the punch's line has no length (once a NaN way that
            // crashed the game in the ground's raycast).
            let facing = m.yaw
            for into: Float in [0, 0.5, 2, 4] {
                m.pos = float3(w.at.x, w.from.y, w.at.z) - w.n * into
                m.vel = .zero
                face(atan2(w.n.x, w.n.z))
                press({ $0.melee = true }, then: Mech.punchTime + Mech.punchRest + 0.05)
                press({ $0.scopeToggle = true }, then: Mech.shoveTime + 0.2)
                m.seeker.shoveCool = 0
            }
            check("punching and shoving from inside a wall it is pressed into breaks nothing, and nothing goes NaN",
                  fin(m.pos) && m.health.isFinite && game.collapse.lumps.allSatisfy { fin($0.at) }, "")
            stand(m, at: w.from)
            face(facing)
            m.seeker.punchCool = 0; m.seeker.shoveCool = 0
        } else {
            check("a building's wall to punch", false, "")
        }
        // Back where it stood, out in the open.
        stand(m, at: stoodAt)
        step(0.3, cmd: UserCmd(yaw: m.yaw, pitch: 0))

        // MARK: the throw, at a mech

        let yaw = m.yaw
        let front = viewForward(yaw: yaw, pitch: 0)
        let theirs = Mech(id: 95, owner: rival.id, squad: rival.squad, at: m.pos + front * 60, yaw: yaw + .pi)
        theirs.dropT = 0
        stand(theirs, at: theirs.pos)
        game.mechs.append(theirs)
        theirs.health = 12000
        let theirChest = theirs.pos + float3(0, theirs.spec.hipHeight, 0)
        if m.seeker.rock == 0 { arm() }
        step(0.4, cmd: aimAt(theirChest))
        var throwCmd = aimAt(theirChest)
        throwCmd.fire = true
        game.royale?.phase = .live; game.update(dt: dt, playerCmd: throwCmd)
        var flew = false
        var t: Float = 0
        while t < 4 {
            game.royale?.phase = .live; game.update(dt: dt, playerCmd: aimAt(theirChest))
            if game.projectiles.contains(where: { $0.kind.isBoulder }) { flew = true }
            if flew && !game.projectiles.contains(where: { $0.kind.isBoulder }) { break }
            t += dt
        }
        let thrown = 12000 - theirs.health
        check("Fire again throws it: it flies, comes down on an enemy mech 60 m off, and hurts it badly",
              flew && m.seeker.rock == 0 && thrown > Mech.rockBlast.mech * 0.5, String(format: "%.0f off it in %.1f s", thrown, t))
        game.mechs.removeAll { $0 === theirs }
        // (The throw followed through: a straight throw lands before its arm comes down.)
        step(Mech.rockThrowTime, cmd: UserCmd(yaw: m.yaw, pitch: 0))

        // MARK: the throw, at someone on foot

        revive(rival)
        put(rival, m.pos + front * 45)
        arm()
        step(0.3, cmd: aimAt(rival.pos + float3(0, 0.3, 0)))
        var throwFoot = aimAt(rival.pos + float3(0, 0.3, 0))
        throwFoot.fire = true
        game.royale?.phase = .live; game.update(dt: dt, playerCmd: throwFoot)
        step(3, cmd: aimAt(rival.pos + float3(0, 0.3, 0)))
        check("and on someone on foot, it brings them down", !rival.alive || rival.kit.downed || rival.health < 30,
              String(format: "health %.0f", rival.health))
        revive(rival)
        put(rival, seekerParking(station))

        step(Mech.rockThrowTime, cmd: UserCmd(yaw: m.yaw, pitch: 0))

        // MARK: swung

        do {
            let close = Mech(id: 96, owner: rival.id, squad: rival.squad, at: m.pos + front * 15, yaw: yaw + .pi)
            close.dropT = 0
            stand(close, at: close.pos)
            game.mechs.append(close)
            close.health = 12000
            arm()
            step(0.3, cmd: UserCmd(yaw: yaw, pitch: 0))
            press({ $0.melee = true }, then: Mech.rockSwingTime + Mech.punchRest + 0.05)
            let one = 12000 - close.health
            let left = m.seeker.rock
            press({ $0.melee = true }, then: Mech.rockSwingTime + Mech.punchRest + 0.05)
            check("the lump in its claw swung hits a mech in front of it harder than the fist, and breaks up after its second swing",
                  one > Mech.punchVsMech && left != 0 && m.seeker.rock == 0 && 12000 - close.health > one * 1.5,
                  String(format: "%.0f, then %.0f in all", one, 12000 - close.health))
            close.health = 12000
            press({ $0.melee = true }, then: Mech.punchTime + Mech.punchRest + 0.05)
            check("its fist strikes a mech in front of it", 12000 - close.health > Mech.punchVsMech * 0.6, String(format: "%.0f", 12000 - close.health))

            // MARK: the shove

            close.health = 12000
            stand(close, at: m.pos + front * 11)
            let was = close.pos
            press({ $0.scopeToggle = true }, then: Mech.shoveTime + 0.4)
            let pushed = dot(close.pos - was, front)
            check("the shove hurts a mech in front of it and pushes it away", 12000 - close.health > Mech.shoveVsMech * 0.6 && pushed > 1,
                  String(format: "%.0f, %.1f m back", 12000 - close.health, pushed))
            check("then it must wait before it shoves again", m.seeker.shoveCool > Mech.shoveCooldown - 1, String(format: "%.1f s", m.seeker.shoveCool))
            game.mechs.removeAll { $0 === close }
        }

        // MARK: the vines behind it

        do {
            m.seeker.trail.removeAll()
            var walk = UserCmd(yaw: yaw, pitch: 0)
            walk.forward = 1
            step(4, cmd: walk)
            step(0.5, cmd: UserCmd(yaw: yaw, pitch: 0))
            let patches = m.seeker.trail
            check("walking, it leaves a trail of vines behind it", patches.count >= 5, "\(patches.count) patches")
            let mates = fighters.filter { $0.squad == me.squad && $0 !== me }
            if let spot = patches.dropLast(2).last, let mate = mates.first {
                revive(rival)
                put(rival, spot.at)
                revive(mate)
                mate.brain = nil
                put(mate, spot.at + float3(0.8, 0, 0))
                step(2, cmd: UserCmd(yaw: yaw, pitch: 0))
                check("an enemy standing in them is poisoned", rival.health < 100 - Mech.trailHurt * 1.2 && rival.health > 100 - Mech.trailHurt * 2.8,
                      String(format: "health %.0f after 2 s", rival.health))
                check("a squadmate is not", mate.health == 100, String(format: "%.0f", mate.health))
                revive(rival)
                put(rival, seekerParking(station))
                put(mate, seekerParking(station) + float3(30, 0, 0))
            } else {
                check("vines to stand in, and a squadmate", false, "")
            }
            step(Mech.trailLife + 1, cmd: UserCmd(yaw: yaw, pitch: 0))
            check("and they wither", !m.seeker.trail.contains { game.time - $0.born > Mech.trailLife }, "\(m.seeker.trail.count) left")
        }

        // MARK: the grasp

        do {
            var g0 = UserCmd(yaw: m.yaw, pitch: 0)
            g0.grenade = true
            game.royale?.phase = .live; game.update(dt: dt, playerCmd: g0)
            check("its vines don't come out before they're bought", m.seeker.graspT == 0, "")
            let savedPos = m.pos
            stand(m, at: station.pos + float3(sin(station.yaw), 0, cos(station.yaw)) * 12)
            me.money = Mech.seekerGraspPrice
            check("its vines are sold for $12,000", game.royaleBuy(RoyaleShopItem.seekerGrasp.rawValue, me) && m.has(.grasp) && me.money == 0, "$\(me.money)")
            stand(m, at: savedPos)
            step(0.5, cmd: UserCmd(yaw: m.yaw, pitch: 0))
            let ahead = viewForward(yaw: m.yaw, pitch: 0), across = float3(cos(m.yaw), 0, -sin(m.yaw))
            let enemies = foes.filter { $0 !== rival }
            guard enemies.count >= 3 else {
                check("enemies to hold", false, "")
                return
            }
            let a = enemies[0], b = enemies[1], far = enemies[2]
            for s in [a, b, far] {
                revive(s)
                s.brain = nil
            }
            put(a, m.pos + ahead * 14)
            put(b, m.pos - ahead * 20 + across * 6)
            put(far, m.pos + ahead * (m.graspReach + 15))
            let foeMech = Mech(id: 97, owner: rival.id, squad: rival.squad, at: m.pos + across * 22, yaw: m.yaw)
            foeMech.dropT = 0
            stand(foeMech, at: foeMech.pos)
            game.mechs.append(foeMech)
            let aAt = a.pos
            game.royale?.phase = .live; game.update(dt: dt, playerCmd: g0)
            step(1, cmd: UserCmd(yaw: m.yaw, pitch: 0))
            check("the grenade key puts its vines out: every enemy within reach held, on foot and in a mech; not those further off",
                  m.seeker.graspT > 0 && a.vinedBy == m.id && b.vinedBy == m.id && far.vinedBy == nil && foeMech.vinedBy == m.id
                    && Set(m.seeker.held) == [a.id, b.id] && m.seeker.heldMechs == [foeMech.id],
                  "held \(m.seeker.held), mechs \(m.seeker.heldMechs)")
            step(2, cmd: UserCmd(yaw: m.yaw, pitch: 0))
            check("those held are poisoned and can't move", a.health <= 100 - Mech.graspHurt * 2 + 0.5 && length(a.pos - aAt) < 0.3 && far.health == 100,
                  String(format: "health %.0f, moved %.2f m", a.health, length(a.pos - aAt)))
            // Someone held mashing Jump: free after enough presses.
            var presses = 0
            while b.vinedBy != nil && presses < 60 {
                var c = UserCmd(yaw: 0, pitch: 0)
                c.jump = presses % 2 == 0
                game.vineHold(b, &c, dt: dt)
                presses += 1
            }
            check("mashing Jump tears them free", b.vinedBy == nil && presses / 2 <= Int(1 / Mech.graspTear) + 1, "\(presses / 2) presses")
            // A mech held is slowed.
            let rivalWas = rival.pos
            revive(rival)
            put(rival, foeMech.pos)
            game.boardMech(rival, foeMech)
            foeMech.embarkT = 1
            _ = rivalWas
            var held: Float = 0
            let mechAt = foeMech.pos
            let brain = rival.brain
            rival.brain = nil
            for _ in 0..<Int(1.5 / dt) {
                game.royale?.phase = .live; game.update(dt: dt, playerCmd: UserCmd(yaw: m.yaw, pitch: 0))
                held = Swift.max(held, foeMech.speed)
            }
            _ = mechAt
            check("a mech held only crawls", held <= foeMech.spec.walkSpeed * Mech.graspSlow + 0.3, String(format: "%.1f m/s", held))
            rival.brain = brain
            step(m.graspLasts, cmd: UserCmd(yaw: m.yaw, pitch: 0))
            check("then the vines let go, and wait", m.seeker.graspT <= 0 && m.seeker.held.isEmpty && a.vinedBy == nil && m.seeker.graspCool > 0, "")
            game.mechs.removeAll { $0 === foeMech }
            rival.mechID = nil
            for s in [a, b, far, rival] {
                revive(s)
                put(s, seekerParking(station) + float3(Float(s.id) * 3, 0, 0))
            }
        }

        // MARK: the throw's path

        do {
            // Let go straight at the crosshair's point, fast.
            m.seeker.rock = 1
            let from = m.seekerHold(game.pose(of: m))
            let aimed = game.mechAim(m)
            let before = game.projectiles.count
            game.throwRock(me, m)
            let thrown = game.projectiles.count > before ? game.projectiles.last : nil
            let along = thrown.map { dot(normalize($0.vel), normalize(aimed - from)) } ?? 0
            check("the debris is thrown straight at the crosshair's point, fast, with no lob", along > 0.9999 && abs((thrown.map { length($0.vel) } ?? 0) - Mech.rockSpeed) < 1,
                  String(format: "%.5f along the aim, %.0f m/s", along, thrown.map { length($0.vel) } ?? 0))
            game.projectiles.removeAll()
            // Up in the clear, thrown level: how far below the line it is at 40 m and at 150 m.
            func drop(at range: Float) -> Float {
                let start = float3(m.pos.x, 900, m.pos.z)
                var r = Projectile(pos: start, vel: float3(Mech.rockSpeed, 0, 0), shooter: me.id, mech: m.id, power: 1)
                r.kind = .boulder
                r.life = r.kind.life
                game.projectiles = [r]
                var low: Float = 0
                for _ in 0..<600 {
                    game.royale?.phase = .live
                    game.update(dt: dt, playerCmd: UserCmd(yaw: m.yaw, pitch: 0))
                    guard let q = game.projectiles.first else { break }
                    if q.pos.x - start.x >= range { low = start.y - q.pos.y; break }
                }
                game.projectiles.removeAll()
                return low
            }
            let near = drop(at: 40), far = drop(at: 150)
            check("it lands on the crosshair at short range, and only a little low far off: hold over a long throw",
                  near < 0.35 && far > 1.5 && far < 4.5, String(format: "%.2f m low at 40 m, %.2f m at 150 m", near, far))
            m.seeker.rock = 0
        }

        // MARK: a client takes it in

        do {
            m.seeker.rock = 1
            let saved = game.role
            let net = (game.royaleNet()?.mechs ?? []).map { n -> MechNet in
                var x = n
                x.pilot = 254
                return x
            }
            let hostMechs = game.mechs
            game.mechs.removeAll()
            game.role = .client
            game.applyMechNet(net)
            let c = game.mechs.first { $0.id == m.id }
            check("a client takes it in as THE SEEKER, with the lump in its claw", c?.isSeeker == true && c?.seeker.rock == 1, "")
            game.mechs = hostMechs
            game.role = saved
            me.mechID = m.id
            m.seeker.rock = 0
        }
        var out = UserCmd(yaw: m.yaw, pitch: 0)
        out.use = true
        step(0.2, cmd: out)
        step(1)
        game.mechs.removeAll()
        me.mechID = nil
    }

    /// Somewhere well away from the station, to put someone out of the way.
    private static func seekerParking(_ st: BuyStation) -> float3 {
        st.pos + float3(sin(st.yaw), 0, cos(st.yaw)) * -400
    }
}
