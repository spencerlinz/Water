import Foundation
import simd

/// `--phasm-test`: PHASM (`MechPhasm.swift`) on Big Austin, headless. Its state crosses the network; its parts file
/// agrees with the game's numbers; a station sells it for $13,000, and its cloak ($2,000) and its cluster grenades
/// ($5,000) once it has landed; it has 3,000 armour and is the fastest mech. Use in the seat climbs out the way in
/// played backward: the hatch drops, the claw sets them down in front, and they walk on out, their back to it. Without the cloak bought it never cloaks,
/// without the cluster grenades Grenade throws nothing. Its cloak bought, standing still three seconds it cloaks, crawling
/// on it stays cloaked (but crawling doesn't cloak it), and moving, firing, throwing, being hit or blinking brings it back (a hit
/// keeps it from cloaking for two seconds more); cloaked, no rocket locks onto it and no bot sees it. Low on its limbs
/// it climbs a building's wall and goes over the roof's edge onto the roof, and its pilot can't climb out on the wall;
/// with its back or its right side to the wall, its pilot's view stays out of the building (a cleric's too).
/// The pistol fires like a shotgun: eight pellets spread from the hip, half as much aimed; 500 to a mech up close, much
/// less 55 m off; a pellet kills someone on foot up close (through a full shield with a squadmate still standing, and
/// in the anti-mech suit) and only hurts them 50 m off; nothing of it gets into their cleric's bubble, every pellet
/// stopping at its edge. Cloaked, its first shot does four times the damage; the next, as ever. Four shots a second,
/// six to the cylinder (seven and eight as the gun gets bigger), and it reloads in 2.8 s, a round at a time, firing what
/// is in as it does. A cluster grenade splits into 24 bomblets that blanket the circle
/// under it, the middle too, and go off one after another: together they wreck most of a mech they come down on, one
/// kills someone on foot beside it and hurts them 6 m off, and against a wall it blows a mech rocket's hole; it has
/// another back twelve seconds after. The blink goes 25 m along the aim in a quarter of a second, untouchable on
/// the way, stops short of a wall (clinging to it with Crouch held), and can't be used again for six seconds; on a wall
/// meanwhile Jump kicks off it. Crouch while sprinting slides.
enum PhasmTest {
    static func run() -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { failures += 1 }
        }
        let dt: Float = 1 / 60
        let k = Mech.size

        // MARK: the network

        do {
            var n = MechNet()
            n.id = 9; n.kind = Mech.Kind.phasm.rawValue; n.flags = 1
            var ph = PhasmState()
            ph.insect = true; ph.attached = true; ph.crouchHeld = true
            ph.normal = float3(1, 0, 0); ph.heading = float3(0, 1, 0); ph.blinkFrom = float3(1, 2, 3); ph.blinkTo = float3(20, 2, -9)
            ph.regrip = 0.2; ph.slideT = 0.4; ph.slideCool = 1.1; ph.stillT = 2.5; ph.cloak = 0.6; ph.cloakWait = 1.2; ph.reloadT = 1.7
            ph.fireCool = 0.1; ph.clusterT = 5.5; ph.throwT = 0.3; ph.throwCool = 0.7; ph.blinkCool = 3.3; ph.blinkT = 0.12; ph.riftT = 0.4
            ph.ammo = 4; ph.clusters = 1; ph.aiming = true; ph.shove = float3(1.5, 0, -2)
            n.phasm = ph
            var w = ByteWriter(kind: .snapshot)
            n.encode(&w)
            var r = ByteReader(w.data)
            _ = (r.u32(), r.u8(), r.u8())
            let back = MechNet(&r)
            let b = back.phasm
            let same = b.map { x in
                x.insect && x.attached && x.crouchHeld && x.normal == ph.normal && x.heading == ph.heading && x.blinkFrom == ph.blinkFrom
                    && x.blinkTo == ph.blinkTo && x.regrip == ph.regrip && x.slideT == ph.slideT && x.slideCool == ph.slideCool
                    && x.stillT == ph.stillT && x.cloak == ph.cloak && x.cloakWait == ph.cloakWait && x.reloadT == ph.reloadT
                    && x.fireCool == ph.fireCool && x.clusterT == ph.clusterT && x.throwT == ph.throwT && x.throwCool == ph.throwCool
                    && x.blinkCool == ph.blinkCool && x.blinkT == ph.blinkT && x.riftT == ph.riftT && x.ammo == 4 && x.clusters == 1
                    && x.aiming && x.shove == ph.shove
            } ?? false
            check("PHASM's climbing, cloak, pistol, grenades and blink cross the network in a mech's state", same && r.ok && r.remaining == 0
                  && NetProtocol.version >= 73, "")
            var other = MechNet()
            other.kind = Mech.Kind.sylvara.rawValue
            var ow = ByteWriter(kind: .snapshot)
            other.encode(&ow)
            var or = ByteReader(ow.data)
            _ = (or.u32(), or.u8(), or.u8())
            let plain = MechNet(&or)
            check("and only for PHASM: another kind's state is as long as it was", plain.phasm == nil && or.remaining == 0 && w.count > ow.count + 90,
                  "PHASM's \(w.count - ow.count) bytes more")
        }

        // MARK: its parts

        if let parts = MechLook.manifest(.phasm) {
            let s = Mech.Spec.phasm
            func near(_ a: float3?, _ b: float3) -> Bool { a.map { length($0 - b / k) < 1e-3 } ?? false }
            let have = MechLook.needed(.phasm).allSatisfy { parts[$0] != nil } && parts["cylinder"] != nil && parts["cluster"] != nil && parts["bomblet"] != nil
                && parts["forearm_support"] != nil
            let shoulders = zip(["UL", "UR", "LL", "LR"], Mech.phasmShoulders).allSatisfy { name, at in near(parts["torso"]?.points["shoulder" + name], at * k) }
            let joints = near(parts["pelvis"]?.points["hipR"], float3(s.hipHalf, 0, 0)) && near(parts["pelvis"]?.points["waist"], float3(0, s.waist, 0))
                && shoulders && near(parts["torso"]?.points["neck"], Mech.phasmNeck * k)
                && near(parts["thigh"]?.points["knee"], float3(0, -s.thigh, 0)) && near(parts["shin"]?.points["ankle"], float3(0, -s.shin, 0))
                && near(parts["foot"]?.points["sole"], float3(0, -s.ankle, 0)) && near(parts["upper_arm"]?.points["elbow"], float3(0, -Mech.phasmUpperArm, 0))
                && near(parts["forearm"]?.points["wrist"], float3(0, -Mech.phasmForearm, 0)) && near(parts["forearm_gun"]?.points["wrist"], float3(0, -Mech.phasmForearm, 0))
                && near(parts["pistol"]?.points["muzzle"], Mech.phasmMuzzle) && near(parts["pistol"]?.points["support"], Mech.phasmSupport)
                && near(parts["pistol"]?.points["sight_rear"], Mech.phasmSightRear) && near(parts["head"]?.points["eye"], Mech.phasmEye)
            check("PHASM's parts are all made, and their joints and muzzle are where the game poses them", have && joints, "\(parts.count) parts")
            // Its cab (`MechBoardingPhasm.swift`): the pilot's eye, the hatch's hinge, the claw's talons where the game turns them.
            let talons = zip(["talonR", "talonL", "thumb"], Mech.phasmTalonRoots).allSatisfy { name, at in near(parts["forearm_bare"]?.points[name], at * k) }
            check("its cab's parts are made, the pilot's eye, the hatch's hinge and the claw's talons where the game has them",
                  ["hatch", "hatch_glass", "hatch_ram_body", "hatch_ram_rod", "hatch_dash", "cab", "talon", "talon_left", "talon_thumb"].allSatisfy { parts[$0] != nil }
                    && near(parts["torso"]?.points["eye"], Mech.phasmCabEye * k) && s.cockpit == Mech.phasmCabEye * k
                    && near(parts["torso"]?.points["hatchHinge"], Mech.phasmHatchHinge * k) && talons, "")
        } else {
            check("PHASM's parts file is there", false, "")
        }
        let fastest = Mech.Kind.allCases.filter { $0 != .phasm }.allSatisfy { $0.spec.runSpeed < Mech.Spec.phasm.runSpeed }
        check("it is the fastest mech, and smaller than SYLVARA", fastest && Mech.Spec.phasm.height < Mech.Spec.sylvara.height, "")

        // MARK: Austin

        let t0 = Date()
        let map = GameMap(id: .austin)
        let game = Game(map: map)
        let world = map.world
        simRandom.state = 99
        game.setupRoyale(player: CharacterRoster.fallback, players: 60, seed: 11)
        print(String(format: "Austin ready in %.1f s", Date().timeIntervalSince(t0)))
        guard let r = game.royale, let me = game.player else {
            check("Austin has a battle royale", false)
            return false
        }
        let fighters = game.soldiers.filter { !$0.npc }
        for s in fighters where s.kit.aboard { game.leaveShip(s, r) }
        r.phase = .live
        for s in game.soldiers where s.npc { s.alive = false }
        for s in fighters { s.brain = nil }
        func put(_ s: Soldier, _ p: float3) {
            s.pos = float3(p.x, world.groundHeight(at: p + float3(0, 2, 0), radius: 0.2), p.z)
            s.vel = .zero
            s.kit.aboard = false
            s.onGround = true
            s.motion = Motion()
            s.alive = true
            s.health = 100
            s.kit.downed = false
        }
        // Everyone else well out of the way.
        for (i, s) in fighters.enumerated() where s !== me { put(s, r.stations[0].pos + float3(Float(i % 8) * 3, 0, 400 + Float(i / 8) * 3)) }
        func step(_ seconds: Float, _ cmd: UserCmd? = nil) {
            for _ in 0..<Int((seconds / dt).rounded()) { game.update(dt: dt, playerCmd: cmd ?? UserCmd(yaw: me.yaw, pitch: me.pitch)) }
        }
        /// Steps until `done`, at most `seconds`; how long it took.
        func step(until seconds: Float, _ cmd: UserCmd? = nil, _ done: () -> Bool) -> Float {
            var t: Float = 0
            while t < seconds {
                game.update(dt: dt, playerCmd: cmd ?? UserCmd(yaw: me.yaw, pitch: me.pitch))
                t += dt
                if done() { break }
            }
            return t
        }
        let station = LevelGround.stations(r, world).first { LevelGround.open(world, $0) } ?? r.stations[0]

        // MARK: buying

        put(me, station.pos + float3(sin(station.yaw), 0, cos(station.yaw)) * 1.5)
        me.money = 0
        let rows = game.royaleShop(for: me)
        check("a station sells PHASM beside the others, for $13,000", rows.contains { $0.item == .phasm && $0.price == 13000 && $0.code == 74 },
              rows.filter { $0.item.mechKind != nil }.map { "\($0.name) $\($0.price)" }.joined(separator: ", "))
        me.money = 13500
        guard game.royaleBuy(RoyaleShopItem.phasm.rawValue, me), let m = game.mechs.first(where: { $0.isPhasm }) else {
            check("with the money, a PHASM is sold at a station", false, "")
            return false
        }
        check("with the money, a PHASM is sold at a station", me.money == 500 && m.owner == me.id
              && !m.features.contains(.cloak) && !m.features.contains(.cluster), "")
        step(game.dropWait + 0.3)
        // Down, its cloak and its cluster grenades are sold for it, and bought.
        let extras = game.royaleShop(for: me).filter { $0.item.mechFeature != nil }
        let cloakRow = extras.first { $0.item == .phasmCloak }, clusterRow = extras.first { $0.item == .phasmCluster }
        me.money = Mech.cloakPrice + Mech.clusterPrice + 100
        let boughtCloak = game.royaleBuy(RoyaleShopItem.phasmCloak.rawValue, me)
        let boughtCluster = game.royaleBuy(RoyaleShopItem.phasmCluster.rawValue, me)
        check("landed, its cloak is sold for $2,000 and its cluster grenades for $5,000, and bought",
              extras.map(\.item) == [.phasmCloak, .phasmCluster, .phasmPistol, .phasmBlink, .phasmArmor] && cloakRow?.price == 2000 && cloakRow?.code == 75 && clusterRow?.price == 5000 && clusterRow?.code == 76
              && boughtCloak && boughtCluster && me.money == 100 && m.features.isSuperset(of: [.cloak, .cluster])
              && game.royaleShop(for: me).filter { $0.item.mechFeature != nil }.allSatisfy { $0.name.hasSuffix("MK II") },
              extras.map { "\($0.name) $\($0.price)" }.joined(separator: ", ") + ", $\(me.money) left")
        put(me, m.pos + float3(cos(m.yaw), 0, -sin(m.yaw)) * (m.spec.radius + 1.5))
        var use = UserCmd(yaw: me.yaw, pitch: 0)
        use.use = true
        step(0.1, use)
        step(0.1)
        step(m.spec.embarkTime)
        // (Coming down on a car costs it a little: `Game.carStompVsMech`.)
        check("Use beside it climbs in; it has 3,000 armor", me.mechID == m.id && m.pilot == me.id && m.maxHealth == 3000
              && m.health >= 3000 - 2 * Game.carStompVsMech, "health \(Int(m.health)) of \(Int(m.maxHealth))")
        m.health = m.maxHealth

        /// A command with the pilot's view as it is.
        func cmd(_ edit: (inout UserCmd) -> Void = { _ in }) -> UserCmd {
            var c = UserCmd(yaw: m.yaw, pitch: m.pitch)
            edit(&c)
            return c
        }
        /// Puts it standing at `p`, facing `yaw`, everything about it as when it came.
        func place(_ p: float3, yaw: Float) {
            let ground = game.mechGround(p + float3(0, 2, 0))
            m.pos = float3(p.x, ground, p.z)
            m.vel = .zero
            m.yaw = yaw
            m.legYaw = yaw
            m.pitch = 0
            let carry = (m.phasm.ammo, m.phasm.clusters)
            m.phasm = PhasmState()
            (m.phasm.ammo, m.phasm.clusters) = carry
            me.yaw = yaw
            me.pitch = 0
            step(0.2, cmd { $0.yaw = yaw; $0.pitch = 0 })
        }
        /// A way along open level ground from `p`, at least `length` long with nothing in the way: its yaw.
        func lane(from p: float3, length: Float) -> Float? {
            for i in 0..<32 {
                let yaw = Float(i) / 32 * 2 * .pi
                let d = float3(-sin(yaw), 0, -cos(yaw))
                let g0 = game.mechGround(p)
                var ok = game.phasmCast(p + float3(0, 2.5, 0), d, length) == nil && game.phasmCast(p + float3(0, 8, 0), d, length) == nil
                var t: Float = 0
                while ok && t <= length {
                    let q = p + d * t
                    if abs(game.mechGround(q + float3(0, 3, 0)) - g0) > 0.8 || game.mechBlocked(q, m.spec) || world.waterLevel(q.x, q.z) != nil { ok = false }
                    t += 4
                }
                if ok { return yaw }
            }
            return nil
        }
        func fwd(_ yaw: Float) -> float3 { float3(-sin(yaw), 0, -cos(yaw)) }

        // Open ground to work on: the first station with a long clear way from it.
        var field: (at: float3, yaw: Float)?
        for st in LevelGround.stations(r, world) where field == nil {
            for d in [float3(1, 0, 0), float3(-1, 0, 0), float3(0, 0, 1), float3(0, 0, -1)] where field == nil {
                let p = st.pos + d * 25
                if !game.mechBlocked(p, m.spec), let y = lane(from: p, length: 90) { field = (p, y) }
            }
        }
        guard let (fieldAt, fieldYaw) = field else {
            check("there is open ground to try it on", false, "")
            return false
        }

        // MARK: climbing out

        place(fieldAt, yaw: fieldYaw)
        do {
            step(0.1, cmd { $0.use = true })
            check("Use in the seat begins climbing out: still its pilot while it takes them out", m.leaving && m.pilot == me.id && me.mechID == m.id)
            let ahead = fwd(m.yaw), from = m.pos
            let leave = m.spec.embarkTime * Mech.leaveTimeScale
            var opened: Float = 0, knelt: Float = 0, held: Float = 0, faced: Float = 1, setDown: float3?, early = false
            for i in 0..<Int(leave * 0.9 / dt) {
                step(dt)
                opened = Swift.max(opened, Game.canopyAngle(m))
                knelt = Swift.max(knelt, m.states.kneel)
                let b = game.boardingState(m, game.pose(of: m, boarding: false)).boarding
                // The claw shut round them, high over the ground, and their back to it all the way out.
                if let e = b.eye { held = Swift.max(held, e.y - m.pos.y) }
                faced = Swift.min(faced, dot(float3(-sin(b.bodyYaw), 0, -cos(b.bodyYaw)), ahead))
                if setDown == nil && m.embarkT < Mech.phasmBoardGrip.0, let f = b.feet { setDown = f }
                if i == Int(leave * 0.5 / dt) { early = me.mechID == nil }
            }
            step(leave * 0.1 + 0.4)
            let ground = world.groundHeight(at: me.pos + float3(0, 3, 0), radius: 0.3)
            let rel = me.pos - from
            let out = dot(rel, ahead)
            let walked = setDown.map { length(float2(me.pos.x - $0.x, me.pos.z - $0.z)) * (dot(me.pos - $0, ahead) > 0 ? 1 : -1) } ?? 0
            check("on the way out its hatch drops open, it kneels and bows, the claw lifts them out over the sill, their back to it",
                  !early && opened > Mech.phasmHatchOpen * 0.9 && knelt > 0.9 && held > 2 && faced > 0.6,
                  String(format: "hatch %.0f°, kneel %.2f, held %.1f m up, facing %.2f", opened * 180 / .pi, knelt, held, faced))
            check("set down in front of it, they walk on out and stand on the ground, out of it",
                  me.mechID == nil && m.pilot == nil && !m.leaving && me.alive && abs(me.pos.y - ground) < 0.3
                  && out > m.spec.radius && length(float2(rel.x, rel.z)) < m.spec.radius + 10 && walked > Mech.phasmStepOff * 0.8,
                  String(format: "%.1f m in front, walked %.1f m on, %.2f m off the ground", out, walked, me.pos.y - ground))
            step(0.2)
            var use = UserCmd(yaw: me.yaw, pitch: 0)
            use.use = true
            step(0.1, use)
            step(m.spec.embarkTime + 0.3)
            check("and Use climbs back in", me.mechID == m.id && m.pilot == me.id && m.embarkT >= 1)
        }

        // MARK: speed

        place(fieldAt, yaw: fieldYaw)
        step(2.5, cmd { $0.forward = 1; $0.sprint = true })
        check("it runs at 26 m/s, faster than any other mech", abs(m.speed - Mech.Spec.phasm.runSpeed) < 0.6, String(format: "%.1f m/s", m.speed))

        // MARK: the slide

        let before = m.speed
        step(dt, cmd { $0.forward = 1; $0.sprint = true; $0.crouch = true })
        let slid = m.phasm.slideT > 0 && m.speed >= Mech.phasmSlideSpeed - 0.5
        step(0.5, cmd { $0.forward = 1; $0.sprint = true; $0.crouch = true })
        let eased = m.speed < Mech.phasmSlideSpeed && m.phasm.slideT > 0
        step(0.3, cmd { $0.forward = 0 })
        check("Crouch while sprinting slides, at 28 m/s or more, easing off; letting go stands it up", slid && eased && m.phasm.slideT == 0 && !m.phasm.attached,
              String(format: "%.1f m/s running, then %.1f", before, m.speed))

        // MARK: the cloak

        // Not bought, it never cloaks, however still it stands; and Grenade throws nothing.
        m.features.subtract([.cloak, .cluster])
        place(fieldAt, yaw: fieldYaw)
        step(Mech.phasmStill + Mech.phasmFadeOut + 0.5)
        let cloakedWithout = m.phasm.cloak > 0
        game.thrownGrenades.removeAll()
        step(dt, cmd { $0.grenade = true })
        step(Mech.clusterWindup + 0.2)
        let threwWithout = m.phasm.throwT > 0 || m.phasm.clusters < Mech.clusterCarry || game.thrownGrenades.contains { $0.kind == .cluster }
        m.features.formUnion([.cloak, .cluster])
        check("without its cloak bought it never cloaks, however still; without its cluster grenades, Grenade throws nothing",
              !cloakedWithout && !threwWithout, "\(cloakedWithout) \(threwWithout)")
        place(fieldAt, yaw: fieldYaw)
        step(Mech.phasmStill - 0.2)
        let notYet = m.phasm.cloak == 0
        step(0.25 + Mech.phasmFadeOut + 0.05)
        check("still for three seconds, it cloaks, fading out over 0.8 s", notYet && m.phasm.cloak == 1 && m.cloaked,
              String(format: "%.2f cloaked after %.2f s still", m.phasm.cloak, m.phasm.stillT))
        func cloakAgain() -> Bool {
            let t = step(until: 6) { m.phasm.cloak >= 1 }
            return t < 6
        }
        // What brings it back.
        step(Mech.phasmFadeIn + 0.05, cmd { $0.forward = 1 })
        let moved = m.phasm.cloak == 0
        step(0.3)
        _ = cloakAgain()
        step(dt, cmd { $0.fire = true })
        step(Mech.phasmFadeIn + 0.05)
        let fired = m.phasm.cloak == 0
        _ = cloakAgain()
        step(dt, cmd { $0.grenade = true })
        step(Mech.phasmFadeIn + 0.05)
        let threw = m.phasm.cloak == 0
        step(4)
        _ = cloakAgain()
        game.damageMech(m, 10, by: fighters.first { $0.squad != me.squad }, at: m.pos + float3(0, 5, 0))
        step(Mech.phasmFadeIn + 0.05)
        let hit = m.phasm.cloak == 0
        step(Mech.phasmHitWait + Mech.phasmStill - 0.4)
        let waited = m.phasm.cloak == 0
        let back = cloakAgain()
        check("moving, firing, throwing or being hit brings it back in 0.15 s", moved && fired && threw && hit, "\(moved) \(fired) \(threw) \(hit)")
        check("after a hit it can't cloak for two seconds more", waited && back, "")
        // Crouched, crawling on, it stays gone (its sneak attack too), and standing up where it stops; walking brings it
        // back. Crawling before it has gone counts as moving, but crouched and still it cloaks.
        let creptFrom = m.pos
        step(0.3, cmd { $0.crouch = true })
        step(1.2, cmd { $0.crouch = true; $0.forward = 1 })
        let crept = distance(m.pos, creptFrom)
        let creptOn = m.phasm.attached && crept > 5 && m.phasm.cloak == 1 && m.cloaked && m.phasm.stillT >= m.cloakStill
        // Down low, a bot aims into its body, not over its back where its hull would be standing.
        do {
            let low = game.pose(of: m)
            let body = m.shapes(low)[0]
            let aim = BotBrain.hullPoint(m, game)
            let t = simd_clamp(dot(aim - body.a, body.b - body.a) / Swift.max(length_squared(body.b - body.a), 1e-4), 0, 1)
            let off = length(aim - (body.a + (body.b - body.a) * t))
            let standing = m.shownPos.y + m.spec.hipHeight + m.spec.waist + 0.6 * Mech.size
            check("crouched, a bot aims into its body, well below where its hull is standing", off < body.r && aim.y < standing - 1,
                  String(format: "%.2f m from the middle of its body (%.2f thick), %.1f m below", off, body.r, standing - aim.y))
        }
        // Stopped, and up onto its feet.
        step(0.4, cmd { $0.crouch = true })
        step(0.5)
        let stoodHidden = !m.phasm.attached && m.phasm.cloak == 1
        step(Mech.phasmFadeIn + 0.05, cmd { $0.forward = 1 })
        let walkedSeen = m.phasm.cloak == 0
        check("crouched it crawls on cloaked, its sneak attack ready, and stands up cloaked; walking brings it back", creptOn && stoodHidden && walkedSeen,
              String(format: "crawled %.1f m %@; stood %@; walked %@", crept, creptOn ? "cloaked" : "SEEN", stoodHidden ? "cloaked" : "SEEN", walkedSeen ? "seen" : "STILL CLOAKED"))
        place(fieldAt, yaw: fieldYaw)
        step(Mech.phasmStill * 0.6, cmd { $0.crouch = true; $0.forward = 1 })
        step(Mech.phasmStill * 0.6, cmd { $0.crouch = true; $0.forward = -1 })
        let creptSeen = m.phasm.cloak == 0 && m.phasm.attached
        let lowStill = step(until: Mech.phasmStill + Mech.phasmFadeOut + 1, cmd { $0.crouch = true }) { m.phasm.cloak >= 1 }
        check("crawling before it has cloaked, it doesn't; crouched and still, it does", creptSeen && lowStill < Mech.phasmStill + Mech.phasmFadeOut + 0.4,
              String(format: "crawling %@; cloaked after %.2f s crouched and still", creptSeen ? "seen" : "hidden", lowStill))
        step(0.3)
        m.phasm.blinkCool = 0
        step(dt, cmd { $0.jump = true })
        step(Mech.blinkTime + 0.05)
        check("and so does a blink", m.phasm.cloak == 0, "")
        step(0.2)

        // Cloaked: no lock, no bot sees it. Someone out in front with a clear view of it: no leaves or smoke between.
        let foe = fighters.first { $0.squad != me.squad }!
        place(fieldAt, yaw: fieldYaw)
        let side = float3(cos(fieldYaw), 0, -sin(fieldYaw))
        var clearView = false
        for d in [Float(70), 55, 40, 30, 85] where !clearView {
            for x in [Float(0), 8, -8] where !clearView {
                put(foe, fieldAt + fwd(fieldYaw) * d + side * x)
                clearView = world.canSee(foe.eye, BotBrain.hullPoint(m, game))
            }
        }
        let toMech = m.pos + float3(0, m.spec.hipHeight + m.spec.waist, 0) - foe.eye
        foe.yaw = atan2(-toMech.x, -toMech.z)
        foe.pitch = asin(simd_clamp(normalize(toMech).y, -1, 1))
        let seenUncloaked = game.lockable(foe) === m
        _ = cloakAgain()
        let lockedCloaked = game.lockable(foe) != nil
        // A bot looking straight at it all the while.
        let brain = BotBrain(soldier: foe)
        foe.brain = brain
        func watch(_ seconds: Float, _ c: UserCmd? = nil) -> Bool {
            var saw = false
            for _ in 0..<Int((seconds / dt).rounded()) {
                let to = m.pos + float3(0, m.spec.hipHeight + m.spec.waist, 0) - foe.eye
                brain.aimYaw = atan2(-to.x, -to.z)
                foe.yaw = brain.aimYaw
                game.update(dt: dt, playerCmd: c ?? cmd())
                if brain.target === me { saw = true }
            }
            return saw
        }
        let botSaw = watch(1.5)
        step(0.3, cmd { $0.forward = 1 })
        let botSees = watch(1.5)
        let seenFrom = length(foe.pos - m.pos)
        foe.brain = nil
        put(foe, fieldAt + fwd(fieldYaw) * 400)
        check("cloaked, no rocket locks onto it; seen, one does", seenUncloaked && !lockedCloaked, "\(seenUncloaked) \(lockedCloaked)")
        check("cloaked, a bot looking at it doesn't see it; seen, it does", !botSaw && botSees,
              "\(botSaw) \(botSees), a clear view \(clearView), \(Int(seenFrom)) m")

        // MARK: the pistol

        place(fieldAt, yaw: fieldYaw)
        m.phasm.ammo = Mech.pistolShots
        // The big revolver in both lower hands: the other's wrist under the gun hand's fist.
        do {
            let p = game.pose(of: m)
            let off = p.phasm.map { length($0.wrist[2] - $0.gun.transformPoint(Mech.phasmSupport)) } ?? 99
            check("the revolver is held in both lower hands, the other under the gun hand's fist", off < 0.05, String(format: "%.2f m off", off))
        }
        // From the hip its pellets spread round where it aims; aimed down the sights, half as far.
        do {
            let muzzle = m.phasmMuzzle(game.pose(of: m))
            let exact = normalize(game.mechAim(m) - muzzle)
            // The furthest off the aim of many pellets, as an angle.
            func most() -> Float { (0..<300).map { _ in acos(Swift.min(1, dot(game.phasmShotDir(m, from: muzzle), exact))) }.max()! }
            m.phasm.aiming = false
            let hip = most()
            m.phasm.aiming = true
            let aimed = most()
            m.phasm.aiming = false
            let wide = Mech.pelletSpread, tight = Mech.pelletSpread * Mech.pelletAimed
            check("from the hip its pellets spread 2.9° round the aim; aimed down the sights, half that",
                  hip > wide * 0.85 && hip < wide * 1.01 && aimed > tight * 0.85 && aimed < tight * 1.01,
                  String(format: "hip %.2f°, aimed %.2f°", hip * 180 / .pi, aimed * 180 / .pi))
        }
        // The sights key brings the revolver up to the eye, its rear sight just under it on the line of the aim.
        step(dt, cmd { $0.scopeToggle = true })
        step(0.6)
        do {
            let p = game.pose(of: m)
            if let ph = p.phasm {
                let eye = p.torso.transformPoint(m.spec.cockpit)
                let aim = viewForward(yaw: m.yaw, pitch: simd_clamp(m.pitch, -0.95, 0.75))
                let rear = ph.gun.transformPoint(m.phasmOnGun(Mech.phasmSightRear))
                let ahead = dot(rear - eye, aim)
                let offLine = length(rear - eye - aim * ahead)
                let held = length(ph.wrist[2] - ph.gun.transformPoint(Mech.phasmSupport))
                // Its sights' line runs onto the mark in the middle of the view: where the shot goes.
                let mark = game.mechAim(m)
                let along = normalize(ph.gun.transformDir(float3(0, 0, -1)))
                let miss = length((mark - rear) - along * dot(mark - rear, along))
                check("the sights key brings it up to the eye, aimed down the sights, still in both hands",
                      me.scoped && m.phasm.aiming && m.phasm.ads > 0.95 && abs(ahead - Mech.phasmSightFromEye) < 0.6 && offLine < 0.35 && held < 0.05,
                      String(format: "rear sight %.2f m ahead of the eye, %.2f m off its line; other hand %.2f m off", ahead, offLine, held))
                check("and the line of its sights runs onto the mark in the middle of the view, where the shot goes", miss < 0.25 && dot(mark - rear, along) > 10,
                      String(format: "%.2f m off it, %.0f m out", miss, dot(mark - rear, along)))
            }
        }
        let target = Mech(id: 200, owner: foe.id, squad: foe.squad, at: fieldAt + fwd(fieldYaw) * 15, yaw: fieldYaw + .pi, kind: .standard)
        target.dropT = 0
        target.health = 6000
        game.mechs.append(target)
        func aimAt(_ p: float3) -> UserCmd {
            let a = Mech.aim(at: p, from: m, yaw: m.yaw)
            return UserCmd(yaw: a.yaw, pitch: a.pitch)
        }
        let hull = target.pos + float3(0, target.spec.hipHeight + target.spec.waist + 0.5 * k, 0)
        step(0.3, aimAt(hull))
        var shoot = aimAt(hull)
        shoot.fire = true
        step(dt, shoot)
        step(0.1, aimAt(hull))
        // (Facing away, it is struck in the back: a weak spot, `Game.hitZone`.)
        let toward = normalize(float3(m.pos.x - target.pos.x, 0, m.pos.z - target.pos.z))
        let zone = game.hitZone(target, at: hull + toward * target.spec.radius, from: m.pos + float3(0, m.spec.hipHeight, 0)).scale
        check("up close a shot does 500 to a mech, every pellet striking (times \(zone) where it lands)", abs(6000 - target.health - Mech.pistolVsMech * zone) < 1 && m.phasm.ammo == Mech.pistolShots - 1,
              "\(Int(6000 - target.health)), \(m.phasm.ammo) left")
        let shotsBefore = m.phasm.ammo
        step(1.0 - dt, shoot)
        let fired4 = shotsBefore - m.phasm.ammo
        step(1.0, shoot)
        let emptied = m.phasm.ammo <= 1 && m.phasm.reloadT > 0
        check("held, it fires four times a second, six to the cylinder, then reloads itself", (4...5).contains(fired4) && emptied,
              "\(fired4) in a second, then \(m.phasm.ammo) left reloading \(String(format: "%.1f", m.phasm.reloadT)) s")
        (m.phasm.ammo, m.phasm.reloadT, m.phasm.fireCool) = (0, 0, 0)
        var refill = aimAt(hull)
        refill.reload = true
        step(dt, refill)
        step(Mech.pistolReload * 0.5 + 0.1, aimAt(hull))
        let half = m.phasm.ammo
        step(Mech.pistolReload * 0.5 - 0.2, aimAt(hull))
        let nearly = m.phasm.ammo
        step(0.2, aimAt(hull))
        check("the reload takes 2.8 s, a round at a time, and fills all six", half == 3 && nearly == 5 && m.phasm.ammo == Mech.pistolShots && m.phasm.reloadT == 0,
              "\(half) in halfway, \(nearly) just before the end, then \(m.phasm.ammo)")
        // Two left, reloaded to four: four shots there and then.
        (m.phasm.ammo, m.phasm.reloadT, m.phasm.fireCool) = (2, 0, 0)
        step(dt, refill)
        let four = step(until: 3, aimAt(hull)) { m.phasm.ammo == 4 }
        let turned = m.phasm.turn
        step(0.9, shoot)
        check("reloading from two to four, it fires all four at once, and goes on reloading", Int(m.phasm.turn - turned) == 4 && m.phasm.ammo == 0
              && m.phasm.reloadT > 0, String(format: "four in after %.1f s, %.0f fired, %d left", four, m.phasm.turn - turned, m.phasm.ammo))
        // Fired as fast as they go in, it is no faster than a full cylinder emptied and filled.
        let turnsBefore = m.phasm.turn
        step(Mech.pistolReload + Mech.pistolInterval * 6, shoot)
        check("fired as they go in, no more rounds than a full cylinder in the time", (5...7).contains(Int(m.phasm.turn - turnsBefore)), "\(Int(m.phasm.turn - turnsBefore))")
        // Bigger: seven, then eight, the new chamber loaded.
        let marksWere = m.marks
        (m.phasm.ammo, m.phasm.reloadT) = (6, 0)
        game.fitNextMark(m, .cannon)
        let seven = (m.pistolRounds, m.phasm.ammo)
        game.fitNextMark(m, .cannon)
        let eight = (m.pistolRounds, m.phasm.ammo)
        check("the bigger revolvers hold seven, then eight", seven == (7, 7) && eight == (8, 8), "\(seven), \(eight)")
        m.phasm.ammo = 0
        step(dt, refill)
        step(m.pistolReload + 0.1, aimAt(hull))
        check("and fill all eight", m.phasm.ammo == 8, "\(m.phasm.ammo)")
        m.marks = marksWere
        (m.phasm.ammo, m.phasm.reloadT, m.phasm.fireCool) = (Mech.pistolShots, 0, 0)
        target.health = 6000
        step(0.5, aimAt(hull))
        step(dt, shoot)
        step(0.1, aimAt(hull))
        let partial = m.phasm.ammo
        var rl = aimAt(hull)
        rl.reload = true
        step(dt, rl)
        step(Mech.pistolReload + 0.1, aimAt(hull))
        check("Reload reloads one not yet empty", partial == Mech.pistolShots - 1 && m.phasm.ammo == Mech.pistolShots, "")
        // Cloaked, its first shot is a sneak attack: four times the damage. The next, as ever.
        place(fieldAt, yaw: fieldYaw)
        target.health = 6000
        let cloakT = step(until: Mech.phasmStill + Mech.phasmFadeOut + 1, aimAt(hull)) { m.phasm.cloak >= 1 }
        step(dt, shoot)
        step(0.1, aimAt(hull))
        let sneakHit = 6000 - target.health
        let seenAfter = !m.cloaked
        step(0.2, aimAt(hull))
        step(dt, shoot)
        step(0.1, aimAt(hull))
        let nextHit = 6000 - target.health - sneakHit
        check("cloaked, its first shot is a sneak attack: four times the damage, 2,000 to a mech up close; the next, 500",
              abs(sneakHit - Mech.pistolVsMech * Mech.sneakAttack * zone) < 1 && abs(nextHit - Mech.pistolVsMech * zone) < 1 && seenAfter,
              String(format: "cloaked in %.1f s, then %.0f, then %.0f", cloakT, sneakHit, nextHit))
        game.mechs.removeAll { $0 === target }
        // 55 m off, much less: its pellets fall off with distance.
        place(fieldAt, yaw: fieldYaw)
        let farOff = Mech(id: 204, owner: foe.id, squad: foe.squad, at: fieldAt + fwd(fieldYaw) * 55, yaw: fieldYaw + .pi, kind: .standard)
        farOff.dropT = 0
        farOff.health = 6000
        farOff.pos.y = game.mechGround(farOff.pos + float3(0, 3, 0))
        game.mechs.append(farOff)
        let farHull = farOff.pos + float3(0, farOff.spec.hipHeight + farOff.spec.waist + 0.5 * k, 0)
        (m.phasm.ammo, m.phasm.reloadT, m.phasm.fireCool) = (Mech.pistolShots, 0, 0)
        step(0.3, aimAt(farHull))
        var atFar = aimAt(farHull)
        atFar.fire = true
        step(dt, atFar)
        step(0.1, aimAt(farHull))
        let farDamage = 6000 - farOff.health
        game.mechs.removeAll { $0 === farOff }
        // Every pellet strikes the near side of its hull, 46 to 49 m from the muzzle as it happens to stand: about 0.4 of
        // the whole shot, either side of it. Under half is much less than up close.
        check("55 m off, a shot does much less to it: the pellets fall off with distance", farDamage > 0 && farDamage < Mech.pistolVsMech * 0.5 * zone,
              "\(Int(farDamage))")

        // The swap key changes the shotgun for the pistol: a moment before it fires, then one slug, 60% of a whole shot,
        // dead on down the sights; 300 m off a mech it has lost only a little (SYLVARA's falloff), where pellets do next to
        // nothing. The swap key again, the shotgun.
        place(fieldAt, yaw: fieldYaw)
        (m.phasm.ammo, m.phasm.reloadT, m.phasm.fireCool) = (Mech.pistolShots, 0, 0)
        step(dt, cmd { $0.selectSlot = 1 })
        let swapped = m.phasm.pistol && m.phasm.fireCool > Mech.gunSwap - 0.05
        do {
            let muzzle = m.phasmMuzzle(game.pose(of: m))
            let exact = normalize(game.mechAim(m) - muzzle)
            func most() -> Float { (0..<300).map { _ in acos(Swift.min(1, dot(game.phasmShotDir(m, from: muzzle), exact))) }.max()! }
            let was = m.phasm.aiming
            m.phasm.aiming = false
            let hip = most()
            m.phasm.aiming = true
            let aimed = most()
            m.phasm.aiming = was
            check("the swap key changes to the pistol, a moment before it fires; its slug spreads a little from the hip, none aimed",
                  swapped && hip < Mech.slugSpread * 1.01 && hip > Mech.slugSpread * 0.5 && aimed < 0.001,
                  String(format: "pistol %@, hip %.2f°, aimed %.3f°", m.phasm.pistol ? "yes" : "no", hip * 180 / .pi, aimed * 180 / .pi))
        }
        func pistolAt(_ metres: Float, id: Int) -> (damage: Float, zone: Float, end: String) {
            place(fieldAt, yaw: fieldYaw)
            let far = Mech(id: id, owner: foe.id, squad: foe.squad, at: fieldAt + fwd(fieldYaw) * metres, yaw: fieldYaw + .pi, kind: .standard)
            far.dropT = 0
            far.health = 6000
            far.pos.y = game.mechGround(far.pos + float3(0, 3, 0))
            game.mechs.append(far)
            defer { game.mechs.removeAll { $0 === far } }
            let aimHull = far.pos + float3(0, far.spec.hipHeight + far.spec.waist + 0.5 * k, 0)
            // (`place` starts it afresh, on the shotgun.)
            m.phasm.pistol = true
            (m.phasm.ammo, m.phasm.reloadT, m.phasm.fireCool) = (Mech.pistolShots, 0, 0)
            step(0.6, aimAt(aimHull))
            var fire = aimAt(aimHull)
            fire.fire = true
            // Where the slug went: the zone of the mech it struck there.
            var end: float3?
            let was = game.onNetEvent
            game.onNetEvent = { e in if case .shot(_, _, _, let to) = e { end = to } }
            step(dt, fire)
            game.onNetEvent = was
            step(0.1, aimAt(aimHull))
            let z = end.map { game.hitZone(far, at: $0, from: m.pos + float3(0, m.spec.hipHeight, 0)).scale } ?? 1
            let said = end.map { String(format: "%.0f m out, %.1f m off its hull's aim point", length($0 - m.pos), length($0 - aimHull)) } ?? "no shot"
            return (6000 - far.health, z, said)
        }
        let slug = Mech.pistolVsMech * Mech.slugShare
        let close = pistolAt(15, id: 205)
        check("up close the pistol's slug does 60% of a whole shotgun shot: 300", abs(close.damage - slug * close.zone) < slug * 0.02 * close.zone,
              "\(Int(close.damage)) (times \(close.zone)), \(close.end)")
        let distant = pistolAt(300, id: 206)
        let expect = slug * distant.zone * Mech.sniperFalloff(300)
        check("300 m off, the slug still does nearly all of it, falling off as SYLVARA's shot does", abs(distant.damage - expect) < expect * 0.03,
              String(format: "%.0f, %.0f expected; ", distant.damage, expect) + distant.end)
        let wasPistol = m.phasm.pistol
        step(dt, cmd { $0.selectSlot = 0 })
        step(Mech.gunSwap + 0.05)
        check("the swap key again: the shotgun", wasPistol && !m.phasm.pistol, "")

        // Someone on foot a pellet strikes up close dies of it, whatever they wear: a full shield, with a squadmate still
        // on their feet (anything else would only knock them down); in the anti-mech suit, its armour full. In their own
        // squad's cleric's bubble nothing of it reaches them: every pellet stops at its edge. 50 m off, a pellet only hurts.
        var ends: [float3] = []
        game.onNetEvent = { e in if case .shot(_, _, _, let end) = e { ends.append(end) } }
        func shootFoe(_ at: Float, shield: Float = 100, _ wear: () -> Void = {}) -> String {
            place(fieldAt, yaw: fieldYaw)
            put(foe, fieldAt + fwd(fieldYaw) * at)
            foe.kit.downed = false
            foe.kit.plate = shield > 0 ? 3 : 0
            foe.kit.shield = shield
            foe.health = 100
            wear()
            (m.phasm.ammo, m.phasm.reloadT, m.phasm.fireCool) = (Mech.pistolShots, 0, 0)
            step(0.3, aimAt(foe.chest))
            ends.removeAll()
            var atFoe = aimAt(foe.chest)
            atFoe.fire = true
            step(dt, atFoe)
            step(0.1, aimAt(foe.chest))
            return String(format: "%@, %.0f health, %.0f shield, %@", foe.alive ? "alive" : "dead", foe.health, foe.kit.shield,
                          foe.kit.downed ? "knocked down" : "not knocked down")
        }
        func dead() -> Bool { !foe.alive && !foe.kit.downed }
        let mateStanding = fighters.contains { $0 !== foe && $0.squad == foe.squad && $0.alive && !$0.kit.downed && !$0.kit.aboard }
        let shielded = shootFoe(12)
        check("and a pellet kills someone on foot up close: a full shield, a squadmate still standing", mateStanding && dead(), shielded)
        var armour: Float = 0
        let suited = shootFoe(12) {
            game.wearSuit(foe)
            armour = foe.suitGuns.shield
        }
        let suitDead = dead()
        foe.kit.suit = false
        foe.suitGuns = SuitGuns()
        check("in the anti-mech suit too, its armour full", armour >= Suit.shieldMax && suitDead, suited + String(format: ", %.0f armour", armour))
        let cleric = Mech(id: 202, owner: -1, squad: foe.squad, at: fieldAt + fwd(fieldYaw) * 40, yaw: fieldYaw, kind: .cleric)
        cleric.dropT = 0
        cleric.pos.y = game.mechGround(cleric.pos + float3(0, 3, 0))
        game.mechs.append(cleric)
        let inBubble = shootFoe(12) { cleric.bubbleT = 5; cleric.bubbleHP = Mech.bubbleHealth }
        let edge = ends.map { length($0 - cleric.pos) }
        let atEdge = edge.count == Mech.pellets && edge.allSatisfy { abs($0 - Mech.bubbleRadius) < 0.3 }
        game.mechs.removeAll { $0 === cleric }
        check("in their cleric's bubble nothing of it reaches them: every pellet stops at its edge",
              foe.alive && foe.health >= 100 && foe.kit.shield >= 100 && atEdge,
              inBubble + String(format: ", %d pellets, %.1f-%.1f m from its middle (the edge %.0f)", edge.count, edge.min() ?? 0, edge.max() ?? 0, Mech.bubbleRadius))
        // A shot at a time until one strikes them (the spread is wide that far off), each from them whole.
        var farHurt: Float = 0, farShots = 0, farKilled = false
        while farHurt == 0 && farShots < 12 {
            _ = shootFoe(50, shield: 0)
            farShots += 1
            farHurt = 100 - foe.health
            farKilled = farKilled || !foe.alive || foe.kit.downed
        }
        check("50 m off, its pellets only hurt someone on foot", farHurt > 0 && !farKilled,
              String(format: "%.0f of their 100 health from the shot that struck, after %d", farHurt, farShots))
        // Its rounds are big, for someone on foot: one that only just misses them strikes them all the same, and one
        // into the ground by them hurts them; a clear miss does nothing. The pistol, and then the shotgun, aimed.
        func shootBeside(_ at: Float, off: Float, ground: Bool, pistol: Bool) -> Float {
            place(fieldAt, yaw: fieldYaw)
            put(foe, fieldAt + fwd(fieldYaw) * at)
            foe.kit.downed = false
            (foe.kit.plate, foe.kit.shield, foe.health) = (0, 0, 100)
            m.phasm.pistol = pistol
            (m.phasm.ammo, m.phasm.reloadT, m.phasm.fireCool) = (Mech.pistolShots, 0, 0)
            let side = float3(cos(fieldYaw), 0, -sin(fieldYaw))
            let to = (ground ? foe.pos + float3(0, 0.05, 0) : foe.chest) + side * off
            step(0.3, aimAt(to))
            foe.health = 100
            ends.removeAll()
            var c = aimAt(to)
            c.fire = true
            step(dt, c)
            step(0.1, aimAt(to))
            let hurt = foe.alive && !foe.kit.downed ? 100 - foe.health : 100
            if hurt < 1 && off < 3 {
                print("     \(m.phasm.ammo) rounds left, foe at \(foe.pos), chest \(foe.chest), aimed at \(to), \(m.phasm.pistol ? "pistol" : "shotgun")")
                for e in ends { print(String(format: "     landed %.2f m from their feet, %.2f from their chest, in sight %@", length(e - foe.pos), length(e - foe.chest), game.world.lineOfSight(e + float3(0, 0.1, 0), foe.chest) ? "yes" : "no")) }
            }
            m.phasm.pistol = false
            return hurt
        }
        let sighted = me.scoped
        if !sighted { step(dt, cmd { $0.scopeToggle = true }) }
        let graze = shootBeside(40, off: 0.6, ground: false, pistol: true), slugNear = shootBeside(40, off: 1.8, ground: true, pistol: true)
        let slugWide = shootBeside(40, off: 6, ground: true, pistol: true), loadNear = shootBeside(30, off: 1.2, ground: true, pistol: false)
        let loadWide = shootBeside(30, off: 7, ground: true, pistol: false)
        check("the pistol's slug strikes someone it only just misses", graze >= 100, String(format: "%.0f of 100, 0.6 m off", graze))
        check("and bursts: badly hurt 1.8 m from where it lands, nothing 6 m off", slugNear > 45 && slugNear < 100 && slugWide < 1, String(format: "%.0f, %.2f", slugNear, slugWide))
        check("the shotgun's load too: hurt 1.2 m from where it is aimed, nothing 7 m off", loadNear > 45 && loadWide == 0, String(format: "%.0f, %.0f", loadNear, loadWide))
        // From all over: each gun, near and far, either side of them.
        for pistol in [true, false] {
            var said: [String] = [], struck = 0, tries = 0
            for at: Float in [15, 20, 25, 30, 35, 40] {
                for off: Float in [-1.2, 1.2] {
                    let h = shootBeside(at, off: off, ground: true, pistol: pistol)
                    tries += 1
                    if h > 25 { struck += 1 }
                    said.append(String(format: "%.0f m %.0f", at, h))
                }
            }
            check("the \(pistol ? "pistol" : "shotgun") hurts someone it lands 1.2 m beside, from 15 to 40 m off", struck >= tries - 1, "\(struck) of \(tries): " + said.joined(separator: ", "))
        }
        if !sighted { step(dt, cmd { $0.scopeToggle = true }) }
        game.onNetEvent = nil
        put(foe, fieldAt + fwd(fieldYaw) * 400)
        foe.kit.downed = false
        foe.kit.shield = 0
        foe.kit.plate = 0
        step(dt, cmd { $0.scopeToggle = true })
        step(0.4)
        check("and the sights key again lowers it", !me.scoped && !m.phasm.aiming && m.phasm.ads < 0.05, "")

        // The kick: each shot shoves it back the way it fired, a metre or two, straight back.
        place(fieldAt, yaw: fieldYaw)
        m.phasm.ammo = Mech.pistolShots
        let kickFrom = m.pos
        step(dt, cmd { $0.fire = true })
        let shoved = m.phasm.shove
        step(0.9)
        let kicked = dot(kickFrom - m.pos, fwd(fieldYaw))
        let aside = abs(dot(m.pos - kickFrom, float3(cos(fieldYaw), 0, -sin(fieldYaw))))
        check("each shot shoves it back the way it fired, a metre or two", m.phasm.ammo == Mech.pistolShots - 1 && length(shoved) > Mech.pistolShove - 0.5
              && kicked > 0.8 && kicked < 3.5 && aside < 0.3 && m.phasm.shove == .zero, String(format: "%.2f m back, %.2f aside", kicked, aside))

        // MARK: cluster grenades

        place(fieldAt, yaw: fieldYaw)
        m.phasm.clusters = Mech.clusterCarry
        let spot = fieldAt + fwd(fieldYaw) * 32
        let groundSpot = float3(spot.x, game.mechGround(spot + float3(0, 3, 0)), spot.z)
        let victim = Mech(id: 201, owner: foe.id, squad: foe.squad, at: groundSpot + fwd(fieldYaw) * 3, yaw: 0, kind: .standard)
        victim.dropT = 0
        victim.health = 20000
        game.mechs.append(victim)
        put(foe, groundSpot - fwd(fieldYaw) * 2 + float3(cos(fieldYaw), 0, -sin(fieldYaw)) * 3)
        foe.kit.shield = 0
        foe.health = 100
        game.thrownGrenades.removeAll()
        step(0.3, aimAt(groundSpot))
        var lob = aimAt(groundSpot)
        lob.grenade = true
        step(dt, lob)
        step(Mech.clusterWindup + 0.05, aimAt(groundSpot))
        let canisters = game.thrownGrenades.filter { $0.kind == .cluster }.count
        check("Grenade throws a cluster grenade after a short wind-up", canisters == 1 && m.phasm.clusters == Mech.clusterCarry - 1, "\(canisters)")
        var most = 0
        let split = step(until: 4, aimAt(groundSpot)) {
            most = Swift.max(most, game.thrownGrenades.filter { $0.kind == .bomblet }.count)
            return !game.thrownGrenades.contains { $0.kind == .cluster }
        }
        step(dt * 2, aimAt(groundSpot))
        most = Swift.max(most, game.thrownGrenades.filter { $0.kind == .bomblet }.count)
        let spread = game.thrownGrenades.filter { $0.kind == .bomblet }.map(\.pos)
        check("it splits into 24 bomblets", most == Mech.bomblets, String(format: "%d after %.1f s", most, split))
        let gone = step(until: 9, aimAt(groundSpot)) { !game.thrownGrenades.contains { $0.kind == .bomblet } }
        let landed = spread.isEmpty ? 0 : spread.map { length(float2($0.x - groundSpot.x, $0.z - groundSpot.z)) }.max()!
        check("which go off within a few seconds, hurting a mech near where they come down",
              gone < 8 && victim.health < 20000,
              String(format: "%.1f s, mech lost %.0f, split %.0f m from the mark", gone, 20000 - victim.health, landed))
        // One going off at someone's feet.
        put(foe, groundSpot + float3(30, 0, 0))
        foe.kit.shield = 0
        foe.kit.plate = 0
        foe.health = 100
        game.thrownGrenades.append(ThrownGrenade(id: 901, owner: me.id, pos: foe.pos + float3(1, 0.05, 0), vel: .zero, fuse: 0.02, resting: true, kind: .bomblet))
        step(0.1, aimAt(groundSpot))
        let killed = foe.kit.downed || !foe.alive
        put(foe, groundSpot + float3(30, 0, 0))
        foe.kit.shield = 0
        foe.kit.plate = 0
        foe.health = 100
        game.thrownGrenades.append(ThrownGrenade(id: 902, owner: me.id, pos: foe.pos + float3(6, 0.05, 0), vel: .zero, fuse: 0.02, resting: true, kind: .bomblet))
        step(0.1, aimAt(groundSpot))
        check("one going off by someone on foot kills them, and 6 m off still hurts them", killed && foe.alive && foe.health < 100,
              String(format: "%@; 6 m off %.0f left", killed ? "killed" : "not killed", foe.health))
        game.mechs.removeAll { $0 === victim }
        put(foe, fieldAt + fwd(fieldYaw) * 400)
        // Again onto open ground, nothing in the way: they blanket the circle, the middle too, nowhere within 4.5 m of
        // their middle further than 2.5 m from one (each reaches 8 m), one after another.
        var blasts: [(at: float2, frame: Int)] = []
        var frames = 0
        game.onNetEvent = { e in if case .grenadeBlast(_, let pos, let kind) = e, kind == .bomblet { blasts.append((float2(pos.x, pos.z), frames)) } }
        game.thrownGrenades.removeAll()
        (m.phasm.clusters, m.phasm.throwCool) = (1, 0)
        step(0.3, aimAt(groundSpot))
        step(dt, lob)
        _ = step(until: 12, aimAt(groundSpot)) {
            frames += 1
            return blasts.count >= Mech.bomblets && !game.thrownGrenades.contains { $0.kind == .bomblet || $0.kind == .cluster }
        }
        game.onNetEvent = nil
        let middle = blasts.map(\.at).reduce(.zero, +) / Float(Swift.max(blasts.count, 1))
        var worst: Float = 0
        for gx in stride(from: Float(-4.5), through: 4.5, by: 0.5) {
            for gz in stride(from: Float(-4.5), through: 4.5, by: 0.5) where gx * gx + gz * gz <= 4.5 * 4.5 {
                let q = middle + float2(gx, gz)
                worst = Swift.max(worst, blasts.map { length($0.at - q) }.min() ?? 99)
            }
        }
        let outs = blasts.map { length($0.at - middle) }
        let over = Float((blasts.map(\.frame).max() ?? 0) - (blasts.map(\.frame).min() ?? 0)) * dt
        check("on open ground they go off all over the circle under where it split, the middle too, one after another",
              blasts.count == Mech.bomblets && worst < 2.5 && (outs.min() ?? 9) < 1.2 && over > 0.25,
              String(format: "%d went off over %.2f s, %.1f to %.1f m from their middle; nowhere within 4.5 m of it more than %.1f m from one",
                     blasts.count, over, outs.min() ?? -1, outs.max() ?? -1, worst))
        // Once more, onto a mech standing where they came down: together they wreck most of one.
        victim.pos = float3(middle.x, game.mechGround(float3(middle.x, groundSpot.y + 3, middle.y)), middle.y)
        victim.health = 20000
        game.mechs.append(victim)
        game.thrownGrenades.removeAll()
        (m.phasm.clusters, m.phasm.throwCool) = (1, 0)
        step(0.3, aimAt(groundSpot))
        step(dt, lob)
        var seen = false
        _ = step(until: 12, aimAt(groundSpot)) {
            seen = seen || game.thrownGrenades.contains { $0.kind == .bomblet }
            return seen && !game.thrownGrenades.contains { $0.kind == .bomblet || $0.kind == .cluster }
        }
        let wrecked = 20000 - victim.health
        game.mechs.removeAll { $0 === victim }
        check("and onto a mech standing where they come down, they do over 5,000 to it: a whole unarmoured mech's worth",
              wrecked > 5000, String(format: "lost %.0f", wrecked))
        (m.phasm.clusters, m.phasm.clusterT) = (Mech.clusterCarry - 1, 0)
        step(Mech.clusterEvery + 0.2)
        check("another cluster grenade comes back twelve seconds later", m.phasm.clusters == Mech.clusterCarry, "\(m.phasm.clusters)")

        // A bomblet against a building's wall holes it.
        if let city = map.city {
            var holed = false
            var tried = 0
            for b in city.boxes where !holed && tried < 40 && Game.isWallBox(b) && b.flags & CityBox.interior == 0 {
                let s = b.max - b.min
                guard s.y > 2.4, s.x > 3 || s.z > 3 else { continue }
                let n = s.x < s.z ? float3(1, 0, 0) : float3(0, 0, 1)
                var at = b.center
                if s.x < s.z { at.x = b.max.x } else { at.z = b.max.z }
                let p = at + n * 0.2
                let g = world.groundHeight(at: float3(p.x, b.min.y + 0.4, p.z), radius: 0.05)
                guard abs(g - b.min.y) < 0.6, let h = world.shotCast(origin: p + float3(0, 0.3, 0) + n * 0.5, dir: -n, maxT: 1.2), abs(h.t - 0.7) < 0.15 else { continue }
                tried += 1
                let count = world.damage.current.holes.count
                game.thrownGrenades.append(ThrownGrenade(id: 900, owner: me.id, pos: float3(p.x, g + 0.05, p.z), vel: .zero, fuse: 0.02, resting: true, kind: .bomblet))
                step(0.1)
                holed = world.damage.current.holes.count > count && world.damage.current.holes.last?.weapon == Mech.bombletBreaks
            }
            check("a bomblet going off against a building's wall blows a mech rocket's hole in it", holed, "\(tried) tried")
        }

        // MARK: the blink

        place(fieldAt, yaw: fieldYaw)
        let from = m.pos
        step(dt, cmd { $0.jump = true })
        let inRift = m.inRift
        let health = m.health
        game.damageMech(m, 500, by: foe, at: m.pos + float3(0, 5, 0))
        let missed = game.mechHit(m, origin: from + float3(0, 6, 0) - fwd(fieldYaw) * 20, dir: fwd(fieldYaw), maxT: 60) == nil
        step(Mech.blinkTime + 0.05)
        let went = length(float2(m.pos.x - from.x, m.pos.z - from.z))
        check("Jump blinks it 25 m along its aim in a quarter of a second", went > Mech.blinkReach - 0.6 && went < Mech.blinkReach + 0.6 && !m.inRift,
              String(format: "%.1f m", went))
        check("untouchable in the rift", inRift && m.health == health && missed, "")
        let again = m.pos
        step(dt)
        step(dt, cmd { $0.jump = true })
        step(Mech.blinkTime + 0.05)
        check("not again for six seconds", length(m.pos - again) < 1 && m.phasm.blinkCool > Mech.blinkCooldown - 1, "")

        // MARK: climbing

        // A tall building with open ground in front of it, its wall going straight up to the roof.
        let climb = PhasmTest.wallSite(game, near: r.stations.map(\.pos), out: 9, clear: 14, tall: 14...45)
            .map { (stand: $0.stand, yaw: atan2($0.n.x, $0.n.z), wall: $0.wall, n: $0.n, roof: $0.roof) }
        if let c = climb {
            place(c.stand, yaw: c.yaw)
            var up = cmd { $0.yaw = c.yaw; $0.pitch = 0; $0.forward = 1; $0.crouch = true }
            up.yaw = c.yaw
            let onWall = step(until: 4, up) { m.clinging }
            check("low on its limbs, it walks onto a building's wall", m.clinging && abs(dot(m.phasm.normal, c.n) - 1) < 0.01, String(format: "%.1f s", onWall))
            var use = up
            use.use = true
            step(dt, use)
            step(dt, up)
            check("and its pilot can't climb out there", me.mechID == m.id, "")
            // Holding on, a shot doesn't shove it off.
            (m.phasm.ammo, m.phasm.reloadT, m.phasm.fireCool) = (Mech.pistolShots, 0, 0)
            // (Where it is, not climbing on: the wall may step in or out above.)
            var shot = up
            shot.forward = 0
            step(0.3, shot)
            let wallFrom = m.pos
            shot.fire = true
            step(dt, shot)
            step(0.3, up)
            check("holding the wall, a shot doesn't shove it off", m.clinging && abs(dot(m.pos - wallFrom, c.n)) < 0.2 && m.phasm.ammo == Mech.pistolShots - 1,
                  String(format: "%.2f m off the wall's plane", dot(m.pos - wallFrom, c.n)))
            var highest: Float = 0
            let t = step(until: (c.roof - c.stand.y) / Mech.insectSpeed + 6, up) {
                highest = Swift.max(highest, m.pos.y)
                return m.phasm.attached && m.phasm.normal.y > 0.9 && m.pos.y > c.roof - 0.6
            }
            step(0.5, up)
            let onRoof = m.phasm.attached && m.phasm.normal.y > 0.9 && abs(m.pos.y - c.roof) < 0.6
            let inFrom = dot(c.wall - m.pos, c.n)
            check("it climbs it and goes over the edge onto the roof", onRoof && inFrom > 0.5,
                  String(format: "%.1f s up %.0f m, on the roof %.1f m in from the edge (roof at %.1f, it at %.1f)", t, c.roof - c.stand.y, inFrom, c.roof, m.pos.y))
            // From the roof, back over the edge, down the wall, face first.
            var down = cmd { $0.yaw = c.yaw + .pi; $0.pitch = -0.4; $0.forward = 1; $0.crouch = true }
            down.yaw = c.yaw + .pi
            _ = step(until: 4, down) { m.clinging }
            let wentOver = m.clinging
            var lowest = m.pos.y
            _ = step(until: 8, down) {
                lowest = Swift.min(lowest, m.pos.y)
                return !m.clinging
            }
            check("and back over the edge and down the wall", wentOver && lowest < c.roof - 8, String(format: "down to %.1f m under the roof", c.roof - lowest))

            // The blink into the wall: stopped short of it, and with Crouch held, holding onto it.
            place(c.stand + c.n * 6, yaw: c.yaw)
            step(dt, cmd { $0.jump = true })
            step(Mech.blinkTime + 0.1)
            let off = dot(m.pos - c.wall, c.n)
            check("a blink at a wall stops short of it", off > m.spec.radius - 0.3 && off < m.spec.radius + 1.5 && !game.mechBlocked(m.pos, m.spec),
                  String(format: "%.1f m off it", off))
            place(c.stand + c.n * 6, yaw: c.yaw)
            step(dt, cmd { $0.jump = true; $0.crouch = true })
            step(Mech.blinkTime + 0.1, cmd { $0.crouch = true })
            check("with Crouch held, it holds onto the wall it blinked at", m.clinging && m.pos.y > c.stand.y + 3, String(format: "%.1f m up", m.pos.y - c.stand.y))
            step(dt, cmd { $0.crouch = true })
            step(dt, cmd { $0.crouch = true; $0.jump = true })
            let kick = dot(m.vel, c.n)
            check("Jump on the wall while the blink comes back kicks it off, 12 m/s", !m.phasm.attached && abs(kick - Mech.wallKick) < 1.5,
                  String(format: "%.1f m/s off it", kick))
            step(3)

            // Its back to the wall, then its right side (the shoulder its view looks over): its pilot's view stays out of
            // the building, the shoulder in plain sight of the hull and the eye of the shoulder. As it was (the shoulder
            // out where nothing was in the way, the eye pulled in no closer than 1.5 m by the collision), given beside it.
            let shotsWait = Date()
            while world.shots == nil && Date().timeIntervalSince(shotsWait) < 60 { Thread.sleep(forTimeInterval: 0.05) }
            func viewOut(_ mech: Mech, _ yaw: Float) -> (ok: Bool, how: String) {
                let at = c.wall + c.n * (mech.spec.radius + 0.25)
                if mech === m {
                    place(at, yaw: yaw)
                    step(0.3, cmd { $0.yaw = yaw; $0.pitch = 0 })
                } else {
                    mech.pos = float3(at.x, game.mechGround(at + float3(0, 3, 0)), at.z)
                    mech.yaw = yaw
                    mech.legYaw = yaw
                    step(0.3)
                }
                let root = Mech.viewRoot(of: mech)
                let v = Mech.view(of: mech, yaw: mech.yaw, pitch: 0)
                let eye = v.pivot - v.forward * game.mechEyeBack(pivot: v.pivot, forward: v.forward, back: mech.spec.viewBack)
                let wasPivot = root + Mech.viewReach(of: mech, yaw: mech.yaw)
                var wasBack = mech.spec.viewBack
                if let h = world.raycast(origin: wasPivot, dir: -v.forward, maxT: wasBack + 0.3) { wasBack = Swift.max(h.t - 0.3, 1.5) }
                let wasEye = wasPivot - v.forward * wasBack
                // Out of what is drawn, and of the collision (a window's glass isn't drawn for shots: the view mustn't
                // go through it into the room behind).
                let ok = world.lineOfSight(root, v.pivot) && world.lineOfSight(v.pivot, eye) && world.collisionClear(v.pivot, eye)
                let was = world.lineOfSight(root, wasPivot) && world.lineOfSight(wasPivot, wasEye)
                let over = world.shotCast(origin: eye, dir: float3(0, -1, 0), maxT: 300)?.t ?? -1
                return (ok, String(format: "the shoulder %.0f%% of the way out, the eye %.1f m behind it and %.1f m over what is under it (as it was: %@)",
                                   mech.viewRoom * 100, length(eye - v.pivot), over, was ? "out too" : "inside the building"))
            }
            let rightToWall = atan2(c.n.z, -c.n.x)
            let backTo = viewOut(m, c.yaw + .pi)
            check("its back to a building, its pilot's view stays out of it", backTo.ok, backTo.how)
            let sideTo = viewOut(m, rightToWall)
            check("and its right side to it, the shoulder its view looks over", sideTo.ok, sideTo.how)
            place(c.wall + c.n * 14, yaw: c.yaw)
            let cleric = Mech(id: 203, owner: -1, squad: 98, at: c.wall + c.n * 6, yaw: rightToWall, kind: .cleric)
            cleric.dropT = 0
            game.mechs.append(cleric)
            let bigBack = viewOut(cleric, c.yaw + .pi), bigSide = viewOut(cleric, rightToWall)
            game.mechs.removeAll { $0 === cleric }
            check("as does a cleric's, its back or its right side to it", bigBack.ok && bigSide.ok, "back: \(bigBack.how); side: \(bigSide.how)")
        } else {
            check("there is a tall building with open ground in front of it to climb", false, "")
        }

        print(failures == 0 ? "ALL PHASM CHECKS PASSED" : "\(failures) FAILED")
        return failures == 0
    }
}

extension PhasmTest {
    /// A building's wall for PHASM to climb: its foot, the way it faces, a place to stand `out` metres in front of it and
    /// the roof's height.
    struct Site {
        var stand: float3
        var n: float3
        var wall: float3
        var roof: Float
    }

    /// The first such wall round any of `centres`: level open ground for `clear` metres in front of it, the wall going
    /// straight up from the ground, a good width of it, to a flat roof `tall` metres up with nothing over its edge.
    /// Buildings are stacks of parts (`GameCollapse.swift`), so this is found by looking, not from any one box.
    static func wallSite(_ game: Game, near centres: [float3], out: Float, clear: Float, tall: ClosedRange<Float>) -> Site? {
        let world = game.world
        let up = float3(0, 1, 0)
        func groundAt(_ p: float3) -> Float { game.mechGround(float3(p.x, (world.terrain?.height(p.x, p.z) ?? 0) + 2, p.z)) }
        for c in centres {
            for ring in stride(from: Float(16), through: 300, by: 22) {
                for k in 0..<20 {
                    let a = Float(k) / 20 * 2 * .pi
                    let p0 = c + float3(cos(a), 0, sin(a)) * ring
                    let g = groundAt(p0)
                    if world.waterLevel(p0.x, p0.z) != nil { continue }
                    for d in [float3(1, 0, 0), float3(-1, 0, 0), float3(0, 0, 1), float3(0, 0, -1)] {
                        guard let h = game.phasmCast(float3(p0.x, g + 2.5, p0.z), d, 140), dot(h.n, -d) > 0.99 else { continue }
                        let n = h.n
                        let foot = float3(p0.x, g, p0.z) + d * h.t
                        let across = float3(-n.z, 0, n.x)
                        // Level open ground in front of it.
                        var open = abs(groundAt(foot + n * out) - g) < 0.6
                        var s: Float = 3
                        while open && s <= clear {
                            let q = foot + n * s
                            let gq = groundAt(q)
                            if abs(gq - g) > 0.8 || world.waterLevel(q.x, q.z) != nil || (s >= 5 && game.mechBlocked(float3(q.x, gq, q.z), .phasm)) { open = false }
                            s += 3
                        }
                        guard open else { continue }
                        // A flat roof just in from the edge.
                        let high = tall.upperBound + 14
                        guard let top = game.phasmCast(foot - n * 2.5 + up * high, -up, high + 2), top.n.y > 0.9 else { continue }
                        let roof = g + high - top.t
                        guard tall.contains(roof - g), game.phasmRoom(foot - n * 4 + up * (roof - g), up) else { continue }
                        // The wall straight up to it, and wide: from in front, every few metres up and to either side.
                        var straight = true
                        var y: Float = 2.5
                        while straight && y < roof - g - 1 {
                            for side in [Float(0), -3.5, 3.5] where straight {
                                let o = foot + n * out + across * side + up * y
                                if let w = game.phasmCast(o, -n, out + 2), abs(w.t - out) < 0.35, dot(w.n, n) > 0.99 {} else { straight = false }
                            }
                            y += 2.5
                        }
                        // And nothing over its edge.
                        let over = game.phasmCast(foot + n * out + up * (roof - g + 3), -n, out + 6)
                        guard straight, over == nil else { continue }
                        return Site(stand: foot + n * out, n: n, wall: foot, roof: roof)
                    }
                }
            }
        }
        return nil
    }
}
