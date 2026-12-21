import Foundation
import simd

/// `--suit-test`: the anti-mech suit, headless. Sold for $15,000, and only on a map with mechs; half as fast again on the
/// ground, three times the jump, a double jump; the grapple bites, hauls, keeps their speed when let go, reaches only
/// so far and waits out its cooldown, and bites a mech; their own guns stay theirs, sights and all, with the rocket pistol
/// beside the sidearm and the katana for the knife; the sidearm hurts people and the rocket pistol drifts onto
/// a dashing mech and hurts it badly. Its state crosses the network, and a client predicting a grapple ends up where
/// the host has them.
enum SuitTest {
    static func run() -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name)  \(detail)")
            if !ok { failures += 1 }
        }
        func f(_ v: Float, _ d: Int = 2) -> String { String(format: "%.\(d)f", v) }
        let dt: Float = 1 / 60

        // MARK: the network, which needs no map
        print("== On the wire ==")
        do {
            var st = SoldierState()
            st.name = "Suit"; st.outfit = "rook"; st.pos = float3(1, 2, 3); st.reviver = 7
            st.suit = SoldierState.suitWorn | SoldierState.suitHookHolding | SoldierState.suitAirJumped | SoldierState.suitBoosting
            st.hook = float3(10, 20, -30); st.hookMech = 9; st.grappleCool = 37; st.suitRockets = 2
            st.rocketReload = 90; st.suitShield = 63; st.suitBattery = 201
            st.tags = [3, 117]
            var plain = SoldierState()
            plain.name = "Plain"; plain.outfit = "kade"; plain.pos = float3(-4, 0, 9)
            var ok = true
            for full in [true, false] {
                var w = ByteWriter(kind: .snapshot)
                st.encode(&w, full: full)
                plain.encode(&w, full: full)
                let sizes = st.encodedSize(full: full) + plain.encodedSize(full: full)
                var r = ByteReader(w.data)
                _ = (r.u32(), r.u8(), r.u8())
                let a = SoldierState(&r, full: full, previous: st), b = SoldierState(&r, full: full, previous: plain)
                if a != st || b != plain || !r.ok || w.count - 6 != sizes { ok = false; print("   full \(full): sizes \(w.count - 6) vs \(sizes)") }
            }
            check("a suit's state crosses the network whole, and a plain soldier's still does", ok)
            var m = Motion()
            m.airJumps = 1; m.boostT = 0.2; m.hook = .holding; m.hookT = 1.25; m.hookAt = float3(3, 4, 5); m.hookDir = float3(0, 0.6, -0.8)
            m.hookMech = 12; m.hookRide = 0.5; m.grappleCool = 2.5; m.state = .air
            var w = ByteWriter(kind: .snapshot)
            m.encode(&w)
            var r = ByteReader(w.data)
            _ = (r.u32(), r.u8(), r.u8())
            check("the grapple and double jump cross the network in the player's own movement", Motion(&r) == m && r.ok)
            var ew = ByteWriter(kind: .snapshot)
            NetEvent.suitShot(soldier: 140, rocket: true).encode(&ew)
            var er = ByteReader(ew.data)
            _ = (er.u32(), er.u8(), er.u8())
            check("the rocket pistol's shot event crosses the network (tag 45)", NetEvent(&er) == .suitShot(soldier: 140, rocket: true) && ew.data[6] == 45)
            var cmd = UserCmd()
            cmd.grapple = true
            var cw = ByteWriter(kind: .input)
            NetCommand(cmd, dt: dt, seq: 5).encode(&cw)
            var cr = ByteReader(cw.data)
            _ = (cr.u32(), cr.u8(), cr.u8())
            check("the grapple key crosses the network", UserCmd(NetCommand(&cr)).grapple && !UserCmd(NetCommand(UserCmd(), dt: dt, seq: 6)).grapple)
            var rn = RoyaleNet()
            var standing = SuitNet()
            standing.id = 513; standing.pos = float3(12, 3, -40); standing.yaw = 1.25; standing.battery = 77; standing.shield = 40
            standing.rockets = 1
            rn.suits = [standing, SuitNet()]
            var rw = ByteWriter(kind: .snapshot)
            rn.encode(&rw)
            var rr = ByteReader(rw.data)
            _ = (rr.u32(), rr.u8(), rr.u8())
            check("suits standing empty cross the network with the battle royale", RoyaleNet(&rr) == rn && rr.ok && rr.remaining == 0)
            check("the rocket keeps its old raw values and the suit's rocket is 3", Projectile.Kind.mechRocket.rawValue == 0 && Projectile.Kind.rocket.rawValue == 1
                  && Projectile.Kind.grenade.rawValue == 2 && Projectile.Kind.suitRocket.rawValue == 3)
        }

        // MARK: moving, on the Proving Ground
        print("== Moving in the suit, on the Proving Ground ==")
        let proving = GameMap(id: .proving)
        let game = Game(map: proving)
        game.setupTeams(player: CharacterRoster.fallback, name: "Tester")
        for s in game.soldiers where !s.isPlayer {
            s.brain = nil
            s.pos = float3(0, -50, 0)
        }
        let rig = MoveTest.Rig(game: game, dt: dt)
        let me = rig.s
        typealias C = MoveTest
        let north = MoveTest.north, west = MoveTest.west
        func suit(_ on: Bool) { me.kit.suit = on; me.kit.downed = false }
        func measureSpeeds() -> (jog: Float, sprint: Float, crouch: Float) {
            rig.place(float3(0, 0, 60), yaw: north)
            rig.run(2) { _ in C.command(yaw: north, forward: 1) }
            let jog = rig.speed
            rig.place(float3(0, 0, 60), yaw: north)
            rig.run(2) { _ in C.command(yaw: north, forward: 1, sprint: true) }
            let sprint = rig.speed
            rig.place(float3(0, 0, 60), yaw: north)
            rig.run(2) { _ in C.command(yaw: north, forward: 1, crouch: true) }
            return (jog, sprint, rig.speed)
        }
        suit(false)
        let plain = measureSpeeds()
        let plainApex = C.jumpApex(rig)
        suit(true)
        let fast = measureSpeeds()
        let k = Suit.speedScale
        check("half as fast again: jog, sprint and crouch", abs(fast.jog / plain.jog - k) < 0.03 && abs(fast.sprint / plain.sprint - k) < 0.03 && abs(fast.crouch / plain.crouch - k) < 0.05,
              "\(f(fast.jog)) / \(f(fast.sprint)) / \(f(fast.crouch)) m/s against \(f(plain.jog)) / \(f(plain.sprint)) / \(f(plain.crouch))")
        rig.place(float3(0, 0, 60), yaw: north)
        var reached: Float = -1
        rig.run(1.5) { t in
            if reached < 0 && rig.speed >= fast.sprint * 0.95 { reached = t }
            return C.command(yaw: north, forward: 1, sprint: true)
        }
        // (After the sprint's wind-up, as on foot.)
        check("and up to it as quickly", reached > 0 && reached < 0.35 + Move.sprintWindUp, "95% of a sprint in \(f(reached)) s")
        rig.place(float3(0, 0, 60), yaw: north)
        rig.run(1.5) { _ in
            var c = C.command(yaw: north, forward: 1, sprint: true)
            c.fire = true
            return c
        }
        check("it sprints with the trigger held", abs(rig.speed - fast.sprint) < 0.2, "\(f(rig.speed)) m/s")
        let apex = C.jumpApex(rig)
        check("a jump three times as high", abs(apex / plainApex - 3) < 0.05, "\(f(apex)) m against \(f(plainApex)) m")

        // The double jump: at the top of the first, the thrusters lift them again; a third press does nothing.
        rig.place(float3(0, 0, 60), yaw: north)
        rig.run(dt * 1.5) { _ in C.command(yaw: north, jump: true) }
        rig.run(1, until: { rig.s.vel.y <= 0 }) { _ in C.command(yaw: north) }
        let firstTop = rig.s.pos.y
        rig.run(dt * 1.5) { _ in C.command(yaw: north, forward: 1, jump: true) }
        let boosted = rig.s.motion.airJumps == 1 && rig.s.motion.boostT < 0.05
        var top = rig.s.pos.y
        rig.run(0.25) { _ in top = Swift.max(top, rig.s.pos.y); return C.command(yaw: north, forward: 1) }
        let vyBefore = rig.s.vel.y
        rig.run(dt * 1.5) { _ in C.command(yaw: north, forward: 1, jump: true) }
        let third = rig.s.vel.y > vyBefore + 1 || rig.s.motion.airJumps > 1
        rig.run(3, until: { rig.s.onGround }) { _ in top = Swift.max(top, rig.s.pos.y); return C.command(yaw: north, forward: 1) }
        check("a double jump from the top of a jump", boosted && top - firstTop > 2, "\(f(firstTop)) m, then up to \(f(top)) m")
        check("one double jump in the air, back on landing", !third && rig.s.motion.airJumps == 0, "landed \(rig.s.onGround)")
        // A landing from high up doesn't slow the suit's legs.
        rig.place(float3(0, 30, 60), yaw: north, air: true)
        rig.run(5, until: { rig.s.onGround }) { _ in C.command(yaw: north) }
        check("no stumble landing from 30 m, and no harm", rig.s.motion.landPenalty == 0 && rig.s.health == 100 && rig.s.alive, "landed at \(f(rig.s.motion.landSpeed)) m/s")
        // Mantling, sliding and swimming.
        let sl = C.slide(rig, from: float3(0, 0, 60), yaw: north)
        check("it slides, faster", sl.peak > 15 && sl.peak <= Suit.slideMaxSpeed + 0.01 && sl.duration > 0.5, "peak \(f(sl.peak)) m/s for \(f(sl.duration)) s")
        let tall = C.mantle(rig, wall: 5)
        check("from a standing jump it mantles the 4 m wall nobody else can", tall.standingUp, "\(f(tall.height)) m")
        let sw = C.swim(rig)
        check("it swims, and climbs out", sw.entered && sw.climbedOut && sw.speed > Move.swimSpeed * 1.3, "\(f(sw.speed)) m/s")

        // MARK: the grapple
        print("== The grapple ==")
        let c = ProvingGround.corridor
        // East of the corridor's 8 m east wall, looking at its face high up.
        func lookAt(_ p: float3, from at: float3, yaw: Float) -> (Float, Float) {
            me.pos = at
            me.yaw = yaw
            var pitch: Float = 0
            for _ in 0..<4 {
                me.pitch = pitch
                let o = game.suitPivot(me)
                let to = p - o
                pitch = asin(to.y / length(to))
                me.yaw = atan2(-to.x, -to.z)
            }
            return (me.yaw, pitch)
        }
        let start = float3(c.x1 + 1 + 20, 0, (c.z0 + c.z1) / 2)
        rig.place(start, yaw: west)
        var (gy, gp) = lookAt(float3(c.x1 + 1, c.height - 1, (c.z0 + c.z1) / 2), from: start, yaw: west)
        rig.place(start, yaw: gy, pitch: gp)
        func grapple(_ yaw: Float, _ pitch: Float) -> UserCmd {
            var c = C.command(yaw: yaw, pitch: pitch)
            c.grapple = true
            return c
        }
        rig.run(dt) { _ in grapple(gy, gp) }
        let flying = me.motion.hook == .flying
        var bitAt: Float = -1, peak: Float = 0, topY: Float = 0, mantled = false
        rig.run(4, until: { me.onGround && me.pos.y > c.height - 0.1 }) { t in
            if bitAt < 0 && me.motion.hook == .holding { bitAt = t }
            peak = Swift.max(peak, length(me.vel))
            topY = Swift.max(topY, me.pos.y)
            if me.moveState == .mantle { mantled = true }
            return C.command(yaw: gy, pitch: gp, forward: 0.4)
        }
        check("the hook flies out, not there at once", flying && bitAt > 0.05 && bitAt < 0.3, "bit after \(f(bitAt)) s at 20 m")
        check("it hauls them in hard", peak > 20 && peak <= Suit.grappleTopSpeed + 0.01, "\(f(peak)) m/s at most")
        check("up the 8 m wall and over its top", me.onGround && abs(me.pos.y - c.height) < 0.05 && mantled, "on top at \(f(me.pos.y)) m")

        // Let go part way: the speed is kept.
        let far = float3(c.x1 + 1 + 38, 0, (c.z0 + c.z1) / 2)
        rig.place(far, yaw: west)
        (gy, gp) = lookAt(float3(c.x1 + 1, c.height - 0.5, (c.z0 + c.z1) / 2), from: far, yaw: west)
        rig.place(far, yaw: gy, pitch: gp)
        rig.run(dt) { _ in grapple(gy, gp) }
        rig.run(2, until: { me.motion.hook == .holding && me.motion.hookT > 0.45 }) { _ in C.command(yaw: gy, pitch: gp) }
        let heldFor = me.motion.hookT
        rig.run(dt) { _ in grapple(gy, gp) }
        let released = me.motion.hook == .none
        let atRelease = rig.speed
        rig.run(0.3) { _ in C.command(yaw: gy, pitch: gp) }
        check("let go, they keep their momentum", released && atRelease > 15 && rig.speed > atRelease * 0.95 && !me.onGround,
              "\(f(atRelease)) m/s level at release after \(f(heldFor)) s, \(f(rig.speed)) m/s 0.3 s on")
        check("and the cooldown starts, the double jump theirs again", abs(me.motion.grappleCool - (Suit.grappleCooldown - 0.3)) < 0.05 && me.motion.airJumps == 0,
              "\(f(me.motion.grappleCool)) s left")
        // Pressed again before it's ready: nothing.
        rig.run(dt) { _ in grapple(gy, gp) }
        check("it can't be fired again until the cooldown is over", me.motion.hook == .none)
        rig.run(4, until: { me.motion.grappleCool <= 0 }) { _ in C.command(yaw: gy, pitch: gp) }
        rig.run(dt) { _ in grapple(gy, gp) }
        check("and then it can", me.motion.hook == .flying)

        // Out of range: it goes out its 45 m and comes back having missed.
        let tooFar = float3(c.x1 + 1 + 60, 0, (c.z0 + c.z1) / 2)
        rig.place(tooFar, yaw: west)
        (gy, gp) = lookAt(float3(c.x1 + 1, c.height - 1, (c.z0 + c.z1) / 2), from: tooFar, yaw: west)
        rig.place(tooFar, yaw: gy, pitch: gp)
        rig.run(dt) { _ in grapple(gy, gp) }
        var furthest: Float = 0, bit = false
        rig.run(1) { _ in
            if me.motion.hook == .flying { furthest = Swift.max(furthest, length(me.motion.hookAt - (me.pos + float3(0, Suit.ropeHeight, 0)))) }
            if me.motion.hook == .holding { bit = true }
            return C.command(yaw: gy, pitch: gp)
        }
        check("past its range it misses and comes back", !bit && me.motion.hook == .none && furthest <= Suit.grappleRange + 3 && furthest > Suit.grappleRange - 3,
              "went out \(f(furthest)) m, \(f(me.motion.grappleCool)) s to wait")
        // Turned right round, it lets go.
        rig.place(start, yaw: west)
        (gy, gp) = lookAt(float3(c.x1 + 1, c.height - 1, (c.z0 + c.z1) / 2), from: start, yaw: west)
        rig.place(start, yaw: gy, pitch: gp)
        rig.run(dt) { _ in grapple(gy, gp) }
        rig.run(1, until: { me.motion.hook == .holding }) { _ in C.command(yaw: gy, pitch: gp) }
        rig.run(dt * 2) { _ in C.command(yaw: gy + .pi, pitch: gp) }
        check("turned away from, the rope lets go", me.motion.hook == .none)

        // MARK: the network: a client predicting a grapple
        print("== Predicting it on a client ==")
        do {
            let client = Game(map: proving)
            client.setupTeams(player: CharacterRoster.fallback, name: "Tester")
            for s in client.soldiers where !s.isPlayer { s.brain = nil; s.pos = float3(0, -50, 0) }
            client.role = .client
            let you = client.player!
            you.kit.suit = true
            // What the host sends: the soldier's state and the whole of how they move, through the real encoding.
            func send(_ s: Soldier, to t: Soldier) {
                var w = ByteWriter(kind: .snapshot)
                s.netState(outfit: "rook").encode(&w, full: true)
                s.motion.encode(&w)
                var r = ByteReader(w.data)
                _ = (r.u32(), r.u8(), r.u8())
                let st = SoldierState(&r, full: true, previous: nil)
                let motion = Motion(&r)
                t.applyNetState(st, isYou: true, keepWeaponState: false, firstOfRound: false)
                t.pos = st.pos
                t.vel = st.vel
                t.yaw = st.yaw
                t.pitch = st.pitch
                t.crouch = st.crouch
                t.onGround = st.flags & SoldierState.flagOnGround != 0
                t.motion = motion
            }
            rig.place(far, yaw: west)
            (gy, gp) = lookAt(float3(c.x1 + 1, c.height - 2, (c.z0 + c.z1) / 2 - 6), from: far, yaw: west)
            rig.place(far, yaw: gy, pitch: gp)
            // Running in, the grapple out, swinging across, let go, a double jump, and down.
            var cmds: [UserCmd] = []
            for k in 0..<200 {
                var cmd = C.command(yaw: gy + (k > 60 ? Float(k - 60) * 0.004 : 0), pitch: gp, forward: 1, strafe: k > 40 && k < 90 ? 1 : 0, sprint: k < 15)
                cmd.grapple = k == 12 || k == 95
                cmd.jump = k == 120 || k == 121
                cmds.append(cmd)
            }
            send(me, to: you)
            var hostPos: [float3] = []
            var hostStates: [(SoldierState, Motion)] = []
            var heldSome = false
            for cmd in cmds {
                hostStates.append((me.netState(outfit: "rook"), me.motion))
                game.move(me, cmd: cmd, dt: dt)
                hostPos.append(me.pos)
                if me.motion.hook == .holding { heldSome = true }
            }
            for cmd in cmds { client.move(you, cmd: cmd, dt: dt) }
            let whole = length(you.pos - hostPos.last!)
            // Corrected part way, while holding on: the host's state, then the commands it hadn't seen.
            let mid = 60
            rig.place(far, yaw: gy, pitch: gp)
            for (k, cmd) in cmds.enumerated() where k < mid { game.move(me, cmd: cmd, dt: dt) }
            let holdingAtMid = me.motion.hook == .holding
            send(me, to: you)
            client.replayingPrediction = true
            for cmd in cmds[mid...] { client.move(you, cmd: cmd, dt: dt) }
            client.replayingPrediction = false
            let replayed = length(you.pos - hostPos.last!)
            check("a grapple swung through and let go is predicted where the host has it", heldSome && whole < 1e-3, "\(f(whole, 5)) m apart after 200 frames")
            check("corrected mid-swing, the client's replay lands where the host is", holdingAtMid && replayed < 1e-3, "\(f(replayed, 5)) m apart")
            _ = hostStates
        }

        // MARK: Big Austin: buying, the guns, and mechs
        // MARK: the battery
        print("== The battery ==")
        do {
            suit(true)
            me.suitGuns = SuitGuns()
            rig.place(float3(0, 0, 60), yaw: north)
            rig.run(9) { _ in C.command(yaw: north, forward: 1, sprint: true) }
            let sprinted = 1 - me.suitGuns.battery
            check("sprinting runs the battery down: a full one lasts fifteen minutes", sprinted > 8 * Suit.sprintDrain && sprinted < 9.2 * Suit.sprintDrain,
                  "\(f(sprinted * 100))% in 9 s")
            me.suitGuns.battery = 1
            _ = C.jumpApex(rig)
            let jumped = 1 - me.suitGuns.battery
            check("a jump takes a little of it", abs(jumped - Suit.jumpDrain) < 0.0002, "\(f(jumped * 100))%")
            me.suitGuns.battery = 0
            let flat = measureSpeeds()
            let flatApex = C.jumpApex(rig)
            rig.place(float3(0, 0, 60), yaw: north)
            rig.run(0.5) { t in
                var c = C.command(yaw: north)
                c.grapple = t < 0.02
                return c
            }
            check("flat, the suit is dead weight: half anyone's speed, no sprint, no jump, no grapple",
                  abs(flat.jog / plain.jog - Suit.flatSpeed) < 0.03 && abs(flat.sprint - flat.jog) < 0.1 && flatApex < 0.05 && me.motion.hook == .none,
                  "\(f(flat.jog)) / \(f(flat.sprint)) m/s against \(f(plain.jog)), up \(f(flatApex)) m")
            me.suitGuns.battery = 1
        }

        print("== On Big Austin ==")
        let t0 = Date()
        let austin = GameMap(id: .austin)
        let royale = Game(map: austin)
        simRandom.state = 99
        royale.setupRoyale(player: CharacterRoster.fallback, players: 30, seed: 11)
        print(String(format: "Austin ready in %.1f s", Date().timeIntervalSince(t0)))
        guard let r = royale.royale, let p = royale.player else {
            check("Austin has a battle royale", false)
            return false
        }
        for s in royale.soldiers where s.kit.aboard { royale.leaveShip(s, r) }
        r.phase = .live
        p.brain = nil
        for s in royale.soldiers where s !== p { s.brain = nil; s.pos = float3(5000, 0, 5000); if s.npc { s.alive = false } }
        func put(_ s: Soldier, _ q: float3) {
            s.pos = float3(q.x, austin.world.groundHeight(at: q + float3(0, 2, 0), radius: 0.2), q.z)
            s.vel = .zero
            s.kit.aboard = false
            s.onGround = true
            s.motion = Motion()
            s.alive = true
        }
        func step(_ seconds: Float, _ cmd: @autoclosure () -> UserCmd) {
            for _ in 0..<Int((seconds / dt).rounded()) { royale.update(dt: dt, playerCmd: cmd()) }
        }
        let station = r.stations.max { a, b in
            func room(_ st: BuyStation) -> Float {
                let d = float3(sin(st.yaw), 0, cos(st.yaw))
                return austin.world.raycast(origin: st.pos + float3(0, 2, 0) + d * 2, dir: d, maxT: 60)?.t ?? 60
            }
            return room(a) < room(b)
        }!
        let face = float3(sin(station.yaw), 0, cos(station.yaw))
        put(p, station.pos + face * 1.5)
        p.health = 100
        p.equip(.pistol, mag: 12, reserve: 0)
        p.equip(.rocketLauncher, mag: 1, reserve: 0)
        p.equip(.rifle, mag: 30, reserve: 0)
        p.kit.bag.add(.lightAmmo, 80)
        p.money = Suit.price - 1
        let code = RoyaleShopItem.antiMechSuit.rawValue
        check("the station sells the anti-mech suit for $15,000", royale.royaleShop(for: p).contains { $0.item == .antiMechSuit && $0.price == 15000 })
        check("not to someone without the money", !royale.royaleBuy(code, p) && !p.kit.suit)
        p.money = Suit.price + 250
        let lootBefore = r.loot.count
        check("with it, it is put on", royale.royaleBuy(code, p) && p.kit.suit && p.money == 250)
        check("their guns stay theirs, the pair in hand", p.primary == .rifle && p.launcher == .rocketLauncher && p.sidearm == .pistol && p.mag == [30, 12, 1]
              && p.suitPair && !r.loot[lootBefore...].contains { $0.type == .gun })
        check("one suit at a time", !royale.royaleShop(for: p).first { $0.item == .antiMechSuit }!.available && !royale.royaleBuy(code, p))
        check("in it, rounds for the gun in hand are sold", royale.royaleShop(for: p).first { $0.item == .ammo }?.available == true)
        do {
            let compact = Game(map: GameMap(id: .austinCompact))
            compact.setupRoyale(player: CharacterRoster.fallback, players: 12, seed: 3)
            let q = compact.player!
            q.money = 99999
            q.kit.aboard = false
            if let st = compact.royale?.stations.first { q.pos = st.pos + float3(sin(st.yaw), 0, cos(st.yaw)) * 1.5 }
            check("a map without mechs doesn't sell it", !compact.royaleShop(for: q).contains { $0.item == .antiMechSuit } && !compact.royaleBuy(code, q) && !q.kit.suit)
        }

        // The pair has no sights: the sights key fires the rocket pistol instead.
        var sights = UserCmd(yaw: p.yaw, pitch: 0)
        sights.scopeToggle = true
        royale.update(dt: dt, playerCmd: sights)
        check("no aiming down the sidearm's sights: that key fires a rocket", !p.scoped && p.adsT == 0 && p.suitGuns.rockets == Suit.rocketShots - 1,
              "\(p.suitGuns.rockets) rockets left")
        step(0.5, UserCmd(yaw: p.yaw, pitch: 0))
        royale.projectiles.removeAll()

        // The main gun and the launcher, as they are out of the suit: swapped to, aimed, fired.
        func press(_ set: (inout UserCmd) -> Void) {
            var c = UserCmd(yaw: p.yaw, pitch: 0.3)
            set(&c)
            royale.update(dt: dt, playerCmd: c)
        }
        func wait(_ t: Float) { step(t, UserCmd(yaw: p.yaw, pitch: 0.3)) }
        do {
            let rockets = p.suitGuns.rockets
            press { $0.selectSlot = p.switchTarget }
            wait(1.5)
            let swapped = p.slot == 0 && !p.suitPair && p.weapon.kind == .rifle
            press { $0.scopeToggle = true }
            wait(0.6)
            let aimed = p.scoped && p.adsT >= 1
            press { $0.fire = true }
            check("the main gun comes to hand and aims down its sights, no rocket with it", swapped && aimed && p.mag[0] == 29 && p.suitGuns.rockets == rockets,
                  "slot \(p.slot), aimed \(aimed), \(p.mag[0]) rounds, \(p.suitGuns.rockets) rockets")
            wait(0.5)
            press { $0.selectSlot = 5 }
            wait(1.5)
            let launcher = p.slot == 2 && p.weapon.kind == .rocketLauncher
            press { $0.fire = true }
            check("and the rocket launcher from its own slot", launcher && p.mag[2] == 0 && royale.projectiles.contains { $0.kind == .rocket && $0.shooter == p.id },
                  "slot \(p.slot), \(p.mag[2]) loaded")
            royale.projectiles.removeAll()
            press { $0.selectSlot = 4 }
            wait(Katana.drawTime + 0.05)
            let blade = p.katana.drawn && p.katanaOut && !p.knifeInHand
            press { $0.selectSlot = 1 }
            wait(1.5)
            check("the knife's key draws the katana, and the sidearm's puts it away for the pair", blade && !p.katanaOut && p.suitPair, "slot \(p.slot)")
        }

        // The sidearm at someone in front, once the launcher fired above lets go of the trigger (any gun waits it out).
        wait(WeaponDef.rocketLauncher.interval)
        let open = (0..<16).map { Float($0) * .pi / 8 }.max { a, b in
            func room(_ yaw: Float) -> Float { austin.world.raycast(origin: p.pos + float3(0, 1.5, 0), dir: viewForward(yaw: yaw, pitch: 0), maxT: 80)?.t ?? 80 }
            return room(a) < room(b)
        }!
        let enemy = royale.soldiers.first { !$0.npc && $0.squad != p.squad }!
        put(enemy, p.pos + viewForward(yaw: open, pitch: 0) * 14)
        enemy.health = 100
        enemy.kit = RoyaleKit()
        func aim(at q: float3) -> UserCmd {
            var yaw = open, pitch: Float = 0
            for _ in 0..<4 {
                p.yaw = yaw
                p.pitch = pitch
                let to = q - royale.suitPivot(p)
                yaw = atan2(-to.x, -to.z)
                pitch = asin(to.y / length(to))
            }
            return UserCmd(yaw: yaw, pitch: pitch)
        }
        let magBefore = p.mag[1]
        var clicks = 0
        func shoot(_ seconds: Float) {
            for _ in 0..<Int(seconds / dt) {
                var c = aim(at: enemy.chest)
                clicks += 1
                c.fire = clicks % 2 == 0
                royale.update(dt: dt, playerCmd: c)
            }
        }
        shoot(0.8)
        let hurt = 100 - enemy.health
        check("the sidearm hurts someone in front", hurt > 20 || !enemy.alive || enemy.kit.downed, "\(f(hurt, 0)) health off, \(magBefore - p.mag[1]) rounds")
        var emptied: Float = 0
        while p.reloadT <= 0 && emptied < 6 {
            shoot(dt * 2)
            emptied += dt * 2
        }
        let reloading = p.reloadT > 0 && p.mag[1] == 0
        step(p.reloadTime + 0.1, UserCmd(yaw: p.yaw, pitch: p.pitch))
        check("its rounds run out into a reload out of the bag, then it's full again", reloading && p.mag[1] == p.magazineSize(of: 1),
              "\(p.mag[1]) in it, \(p.kit.bag.count(.lightAmmo)) carried")

        // A mech of another squad down the street, its pilot ready to dash.
        enemy.alive = true
        enemy.health = 100
        enemy.kit = RoyaleKit()
        let mech = Mech(id: 41, owner: enemy.id, squad: enemy.squad, at: p.pos + viewForward(yaw: open, pitch: 0) * 55, yaw: open + .pi)
        mech.dropT = 0
        mech.pos.y = royale.mechGround(mech.pos + float3(0, 3, 0))
        royale.mechs.append(mech)
        royale.boardMech(enemy, mech)
        mech.embarkT = 1
        // Its pilot keeps it where it is (a bot would walk it at whoever it sees), and it has everything bought for it.
        enemy.brain = nil
        mech.features = .all
        mech.health = Mech.maxHealth
        let centre = mech.pos + float3(0, Mech.hipHeight + Mech.waist, 0)
        let atMech = aim(at: centre)
        check("a mech near the crosshair is the rocket's to drift onto", { p.yaw = atMech.yaw; p.pitch = atMech.pitch; return royale.suitRocketTarget(p) == mech.id }())
        // Fire, then the mech dashes aside as the rocket comes.
        p.suitGuns = SuitGuns()
        var fire = atMech
        fire.scopeToggle = true
        let hullBefore = mech.health
        royale.update(dt: dt, playerCmd: fire)
        let rocket = royale.projectiles.last
        var dash = UserCmd(yaw: mech.yaw, pitch: 0)
        dash.strafe = 1
        dash.jump = true
        enemy.motion.jumpHeld = false
        royale.mechSimulate(enemy, mech, cmd: dash, dt: dt)
        let dashFrom = mech.pos
        var flew: Float = 0
        for _ in 0..<Int(2 / dt) {
            royale.update(dt: dt, playerCmd: atMech)
            flew += dt
            if mech.health < hullBefore { break }
        }
        let moved = length(float2(mech.pos.x - dashFrom.x, mech.pos.z - dashFrom.z))
        let dealt = hullBefore - mech.health
        check("the rocket drifts onto the mech as it dashes, and hits it hard", rocket?.kind == .suitRocket && rocket?.target == mech.id && dealt >= Suit.rocketVsMech * 0.85,
              "\(f(dealt, 0)) off its hull after \(f(flew)) s, the mech \(f(moved, 1)) m aside")
        // The same rocket with nothing to drift onto goes straight past.
        do {
            var straight = Projectile(kind: .suitRocket, pos: royale.suitMuzzle(p, right: true), vel: viewForward(yaw: atMech.yaw, pitch: atMech.pitch) * Suit.rocketSpeed, shooter: p.id, mech: -1, life: 3)
            var homing = straight
            homing.target = mech.id
            let aside = mech.pos + float3(cos(mech.yaw), 0, -sin(mech.yaw)) * 18
            mech.pos = aside
            for _ in 0..<60 {
                royale.steer(&straight, dt: dt)
                royale.steer(&homing, dt: dt)
            }
            let a = normalize(straight.vel), b = normalize(homing.vel)
            check("without the mech to drift onto it flies straight (the drift is gentle)", acos(simd_clamp(dot(a, b), -1, 1)) > 0.2 && acos(simd_clamp(dot(a, b), -1, 1)) <= Suit.rocketTurn + 0.01,
                  "turned \(f(acos(simd_clamp(dot(a, b), -1, 1)), 2)) rad in 1 s")
            mech.pos = dashFrom
        }
        // Four rockets, then a reload.
        p.suitGuns = SuitGuns()
        royale.projectiles.removeAll()
        var shots = 0
        for k in 0..<Int(3 / dt) {
            var cmd = UserCmd(yaw: open + 0.6, pitch: 0.3)
            cmd.scopeToggle = k % 5 == 0
            let before = p.suitGuns.rockets
            royale.update(dt: dt, playerCmd: cmd)
            if p.suitGuns.rockets < before { shots += 1 }
            if shots == 4 && k % 5 == 0 { break }
        }
        check("four rockets, then a short reload", shots == 4 && p.suitGuns.rockets == 0 && p.suitGuns.rocketReload > 0, "\(shots) fired")
        step(Suit.rocketReload + 0.1, UserCmd(yaw: p.yaw, pitch: p.pitch))
        check("and it's loaded again", p.suitGuns.rockets == Suit.rocketShots)
        royale.projectiles.removeAll()

        // The grapple bites a mech and reels them right up to its hull.
        mech.vel = .zero
        mech.dashT = 0
        put(p, mech.pos - viewForward(yaw: open, pitch: 0) * 28)
        p.suitGuns = SuitGuns()
        p.motion.grappleCool = 0
        let toward = mech.pos + float3(0, Mech.hipHeight + Mech.waist + 1.5, 0)
        var hookCmd = aim(at: toward)
        let looking = hookCmd
        hookCmd.grapple = true
        royale.update(dt: dt, playerCmd: hookCmd)
        var bitMech = false, rode = false, closest: Float = 1e9
        for _ in 0..<Int(4 / dt) {
            royale.update(dt: dt, playerCmd: looking)
            if p.motion.hookMech >= 0 && p.motion.hook == .holding { bitMech = true }
            if p.motion.hookRide > 0 { rode = true }
            if let h = royale.hookPoint(p), p.motion.hook == .holding { closest = Swift.min(closest, length(h - royale.ropeAnchor(p))) }
            if rode && p.motion.hookRide > 0.5 { break }
        }
        check("the grapple bites a mech", bitMech)
        check("and reels them right up to its hull, where they hang on", rode && closest < Suit.mechRideReach + 0.3, "\(f(closest)) m from where it bit")
        // Jumping off it.
        var off = looking
        off.jump = true
        royale.update(dt: dt, playerCmd: off)
        royale.update(dt: dt, playerCmd: looking)
        check("jumping off lets go, thrown clear", p.motion.hook == .none && p.vel.y > 3, "\(f(p.vel.y)) m/s up")

        // MARK: the battery, at a station, and stepping out
        print("== The battery, stepping out and climbing in ==")
        put(p, station.pos + face * 1.5)
        p.motion = Motion()
        p.suitGuns = SuitGuns()
        p.suitGuns.battery = 0
        let magFull = p.mag[1], rocketsFull = p.suitGuns.rockets
        var trigger = UserCmd(yaw: p.yaw, pitch: 0)
        trigger.fire = true
        step(0.4, trigger)
        var rocketKey = UserCmd(yaw: p.yaw, pitch: 0)
        rocketKey.scopeToggle = true
        royale.update(dt: dt, playerCmd: rocketKey)
        check("flat, the rocket pistol doesn't fire; their own sidearm does", p.mag[1] < magFull && p.suitGuns.rockets == rocketsFull, "\(p.mag[1]) rounds, \(p.suitGuns.rockets) rockets")
        step(0.2, UserCmd(yaw: p.yaw, pitch: 0))
        p.suitGuns.battery = 0.3
        p.money = 7000 - 1
        let charge = RoyaleShopItem.suitCharge.rawValue
        let row = royale.royaleShop(for: p).first { $0.item == .suitCharge }
        check("a station charges the suit's battery for what it has used: 70% for $7,000 ($10,000 from flat)", row?.price == 7000 && row?.available == true
              && !royale.royaleBuy(charge, p) && p.suitGuns.battery == 0.3, "\(row.map { "$\($0.price)" } ?? "none")")
        p.money = 7000 + 40
        check("full again, with the money", royale.royaleBuy(charge, p) && p.suitGuns.battery == 1 && p.money == 40
              && royale.royaleShop(for: p).first { $0.item == .suitCharge }?.available == false, "")
        p.suitGuns.battery = 0.9
        check("a tenth used costs $1,000", royale.royaleShop(for: p).first { $0.item == .suitCharge }?.price == 1000)
        p.suitGuns.battery = 1
        // In the suit its own armor takes blows, and the shield plate is set aside till it's off.
        do {
            p.kit.plate = 3
            p.kit.shield = 75
            p.suitGuns.shield = Suit.shieldMax
            let enemy = royale.soldiers.first { $0.squad != p.squad }!
            royale.applyDamage(p, from: enemy, weapon: WeaponDef.def(.pistol), zone: 1, distance: 5, dir: float3(0, 0, 1))
            check("in the suit a bullet takes its armor, and the plate is set aside", p.suitGuns.shield < Suit.shieldMax && p.kit.shield == 75 && p.health == 100,
                  String(format: "suit %.0f, plate %.0f, health %.0f", p.suitGuns.shield, p.kit.shield, p.health))
            p.suitGuns.shield = 0
            royale.applyDamage(p, from: enemy, weapon: WeaponDef.def(.pistol), zone: 1, distance: 5, dir: float3(0, 0, 1))
            check("its armor gone, health takes it, not the plate", p.kit.shield == 75 && p.health < 100, String(format: "plate %.0f, health %.0f", p.kit.shield, p.health))
            p.health = 100
            p.suitGuns.shield = Suit.shieldMax
            p.suitGuns.shieldWait = 0
        }
        // Off with it: the drop key, and it stands there with what it had; Use beside it, and back in.
        p.suitGuns.battery = 0.6
        p.suitGuns.rockets = 2
        var stepOut = UserCmd(yaw: p.yaw, pitch: 0)
        stepOut.drop = true
        royale.update(dt: dt, playerCmd: stepOut)
        step(0.2, UserCmd(yaw: p.yaw, pitch: 0))
        let left = royale.emptySuits.first
        check("the drop key steps out of the suit, and it stays standing there with what it had", !p.kit.suit && royale.emptySuits.count == 1
              && left.map { length($0.pos - p.pos) < 0.5 && $0.guns.battery == 0.6 && $0.guns.rockets == 2 } == true && p.alive && p.primary == .rifle, "")
        var useKey = UserCmd(yaw: p.yaw, pitch: 0)
        useKey.use = true
        royale.update(dt: dt, playerCmd: useKey)
        step(0.2, UserCmd(yaw: p.yaw, pitch: 0))
        check("Use beside it, and they're back in it, with what it had", p.kit.suit && royale.emptySuits.isEmpty && p.suitGuns.battery == 0.6
              && p.suitGuns.rockets == 2 && p.primary == .rifle, "")
        // Anyone's: left standing, someone else climbs into it.
        royale.update(dt: dt, playerCmd: stepOut)
        step(0.2, UserCmd(yaw: p.yaw, pitch: 0))
        let taker = royale.soldiers.first { !$0.npc && $0 !== p && $0.squad == p.squad } ?? enemy
        put(taker, p.pos + float3(1, 0, 0))
        taker.kit = RoyaleKit()
        taker.health = 100
        check("anyone may climb into a suit left standing, and has what it had", royale.royaleUse(taker) && taker.kit.suit && taker.suitGuns.battery == 0.6
              && royale.emptySuits.isEmpty, "")
        // Its wearer falls: it stays standing where they fell.
        royale.kill(taker, by: enemy, weapon: "test", headshot: false)
        check("one whose wearer falls stays standing where they fell", !taker.alive && !taker.kit.suit
              && royale.emptySuits.first.map { length($0.pos - taker.pos) < 0.5 && $0.guns.battery == 0.6 } == true, "")
        royale.emptySuits.removeAll()
        put(p, station.pos + face * 1.5)
        p.motion = Motion()
        royale.wearSuit(p)

        // The player's own suit as they die: left standing too, and their own guns to loot, as anyone's.
        let lootAtDeath = r.loot.count
        royale.kill(p, by: enemy, weapon: "test", headshot: false)
        check("it stays standing where its wearer died, their main gun left to loot", !p.alive && r.loot[lootAtDeath...].contains { $0.type == .gun && $0.gun == .rifle }
              && !royale.suitMoving(p) && royale.emptySuits.count == 1)

        // The katana (`KatanaTest.swift`).
        print("== The katana ==")
        KatanaTest.run(check)

        print(failures == 0 ? "ALL SUIT CHECKS PASSED" : "\(failures) SUIT CHECK(S) FAILED")
        return failures == 0
    }
}
