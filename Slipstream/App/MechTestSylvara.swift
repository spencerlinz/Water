import Foundation
import simd

/// `--mech-test`, SYLVARA (`MechSylvara.swift`): its state and its shot cross the network and a client takes them in;
/// its parts file agrees with the game's numbers; a station sells it beside the other two for $16,000, whole, with
/// nothing more to buy; it has half the armour the first mech is dropped with; it walks; it flies on Jump, climbing
/// while it is held, its wings out and its legs hanging, and can't be climbed out of up there; its fuel runs out after
/// `flightTime` seconds and it drops to the ground, where the fuel fills again; its rifle charges for two seconds with
/// the laser on where the shot will land, then fires there; the blast (five yards across) kills those on foot in it,
/// not those outside it, and someone who moves out of the laser's way while it charges lives; it reloads; it hurts a
/// mech badly; its sights key zooms; and wrecked, it throws its pilot clear.
extension MechTest {
    static func sylvaraChecks(game: Game, map: GameMap, me: Soldier, fighters: [Soldier], station: BuyStation, check: (String, Bool, String) -> Void) {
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
            n.id = 11; n.kind = Mech.Kind.sylvara.rawValue; n.vent = 60; n.flags = 1 | 8 | 16; n.heat = 100; n.rocketCool = 30
            n.features = Mech.Features([.cannon, .boost]).rawValue
            var w = ByteWriter(kind: .snapshot)
            n.encode(&w)
            var r = ByteReader(w.data)
            _ = (r.u32(), r.u8(), r.u8())
            check("SYLVARA's kind, charge, fuel and flight cross the network in a mech's state", MechNet(&r) == n && r.ok && NetProtocol.version >= 53, "")
            let e = NetEvent.sylvaraShot(mech: 11, from: float3(1, 20, 3), to: float3(-40, 2, -300))
            var ew = ByteWriter(kind: .snapshot)
            let head = ew.count
            e.encode(&ew)
            let tag = ew.data[ew.data.startIndex + head]
            var er = ByteReader(ew.data)
            _ = (er.u32(), er.u8(), er.u8())
            check("and its shot, as event 74", NetEvent(&er) == e && er.remaining == 0 && tag == 74, "tag \(tag)")
            // Its special rounds (`SylvaraRounds.swift`): the one loaded, the waits, a surge's time left, and its armour with
            // a mend shield over GABRIEL's tide armour, all of it.
            var rn = MechNet()
            rn.id = 11; rn.kind = Mech.Kind.sylvara.rawValue; rn.round = Mech.Round.surge.rawValue; rn.mendCool = 90; rn.surgeCool = 140; rn.surge = 61
            rn.health = UInt16(clamping: Int(72000 / 2))
            var rw = ByteWriter(kind: .snapshot)
            rn.encode(&rw)
            var rr = ByteReader(rw.data)
            _ = (rr.u32(), rr.u8(), rr.u8())
            check("its loaded round, the waits and a surge cross the network, and 72,000 of armour fits", MechNet(&rr) == rn && rr.ok, "")
            let re = NetEvent.sylvaraRound(mech: 11, round: Mech.Round.mend.rawValue, from: float3(1, 20, 3), to: float3(-40, 2, -300), target: 7, soldier: 255)
            var rew = ByteWriter(kind: .snapshot)
            let rhead = rew.count
            re.encode(&rew)
            let rtag = rew.data[rew.data.startIndex + rhead]
            var rer = ByteReader(rew.data)
            _ = (rer.u32(), rer.u8(), rer.u8())
            check("and a mend or surge round fired, as event 82", NetEvent(&rer) == re && rer.remaining == 0 && rtag == 82, "tag \(rtag)")
            func sent(_ roll: Int) -> Int {
                var c = UserCmd()
                c.roll = roll
                var cw = ByteWriter(kind: .input)
                NetCommand(c, dt: dt, seq: 3).encode(&cw)
                var cr = ByteReader(cw.data)
                _ = (cr.u32(), cr.u8(), cr.u8())
                return UserCmd(NetCommand(&cr)).roll
            }
            check("and its barrel rolls, either way, in its pilot's input", sent(-1) == -1 && sent(1) == 1 && sent(0) == 0, "")
        }

        // MARK: its parts

        if let parts = MechLook.manifest(.sylvara) {
            let s = Mech.Spec.sylvara
            func near(_ a: float3?, _ b: float3) -> Bool { a.map { length($0 - b / k) < 1e-3 } ?? false }
            let have = MechLook.needed(.sylvara).allSatisfy { parts[$0] != nil }
            let joints = near(parts["pelvis"]?.points["hipR"], float3(s.hipHalf, 0, 0)) && near(parts["pelvis"]?.points["waist"], float3(0, s.waist, 0))
                && near(parts["torso"]?.points["shoulderR"], s.shoulder) && near(parts["torso"]?.points["seat"], s.cockpit)
                && near(parts["torso"]?.points["eye"], Mech.sylvaraWeakSpot)
                && near(parts["torso"]?.points["wingR"], Mech.sylvaraWingRoot) && near(parts["thigh"]?.points["knee"], float3(0, -s.thigh, 0))
                && near(parts["shin"]?.points["ankle"], float3(0, -s.shin, 0)) && near(parts["foot"]?.points["sole"], float3(0, -s.ankle, 0))
                && near(parts["arm_rifle"]?.points["muzzle"], Mech.sylvaraMuzzle) && near(parts["arm_rifle"]?.points["laser"], Mech.sylvaraLaser)
            let jets = near(parts["torso"]?.points["nozzleR"], Mech.sylvaraNozzle) && near(parts["shin"]?.points["jet"], Mech.sylvaraCalfJet)
                && near(parts["wing_r"]?.points["jet"], Mech.sylvaraWingJet)
                && near(parts["wing_l"]?.points["jet"], Mech.sylvaraWingJet * float3(-1, 1, 1))
            check("SYLVARA's parts are all made, and their joints, muzzle and laser are where the game poses them", have && joints, "\(parts.count) parts")
            // Its cab and its left arm (`MechBoardingSylvara.swift`): the leaves' hinges, the arm's elbow and wrist, the
            // palm and the fingers' knuckles, where the game turns them.
            let arm = near(parts["arm_left"]?.points["elbow"], Mech.sylvaraElbow * k) && near(parts["arm_left"]?.points["wrist"], Mech.sylvaraWrist * k)
                && near(parts["fore_left"]?.points["wrist"], (Mech.sylvaraWrist - Mech.sylvaraElbow) * k)
                && near(parts["hand_left"]?.points["stand"], Mech.sylvaraStand * k)
                && (0..<3).allSatisfy { near(parts["hand_left"]?.points["finger\($0)"], Mech.sylvaraFingers[$0] * k) }
            let cab = near(parts["torso"]?.points["canopyHinge"], Mech.sylvaraCanopyHinge * k) && near(parts["torso"]?.points["deckHinge"], Mech.sylvaraDeckHinge * k)
                && near(parts["deck"]?.points["tread"], Mech.sylvaraTread * k)
            check("its cab's hinges and its left arm's joints are where the game turns them", arm && cab, "")
            check("and its thrusters' nozzles are where the game lights them", jets, "")
        } else {
            check("SYLVARA's parts file is there", false, "")
        }

        // MARK: buying

        guard let r = game.royale else { return }
        game.mechs.removeAll()
        game.projectiles.removeAll()
        for s in game.soldiers where s.npc { s.alive = false }
        revive(me)
        me.mechID = nil
        put(me, station.pos + float3(sin(station.yaw), 0, cos(station.yaw)) * 1.5)
        me.money = 0
        let rows = game.royaleShop(for: me)
        check("a station sells SYLVARA beside the other two, for $16,000", rows.contains { $0.item == .mech } && rows.contains { $0.item == .anvil }
              && rows.contains { $0.item == .sylvara && $0.price == 16000 && $0.code == 70 },
              rows.filter { $0.item.mechKind != nil }.map { "\($0.name) $\($0.price)" }.joined(separator: ", "))
        me.money = 15999
        check("not to someone without the money", !game.royaleBuy(RoyaleShopItem.sylvara.rawValue, me) && game.mechs.isEmpty, "")
        me.money = 16500
        guard game.royaleBuy(RoyaleShopItem.sylvara.rawValue, me), let m = game.mechs.first, m.isSylvara else {
            check("with the money, a SYLVARA is sold at a station", false, "")
            return
        }
        check("with the money, a SYLVARA is sold at a station, and comes down where it was called", me.money == 500 && m.owner == me.id && m.dropT > 0, "")
        me.money = 50000
        let owned = game.royaleShop(for: me)
        check("it comes whole: while it stands, the station sells its special rounds and its next marks for it, and another mech of any kind",
              owned.filter { $0.item.mechFeature != nil }.map(\.name) == ["SPECIAL ROUNDS", "SYLVARA RIFLE MK II", "SYLVARA WINGS MK II", "SYLVARA ARMOR MK II"] && [RoyaleShopItem.mech, .anvil, .sylvara].allSatisfy { k in owned.first { $0.item == k }?.available == true }
                && !game.royaleBuy(RoyaleShopItem.mechArmor.rawValue, me),
              owned.filter { $0.item.mechKind != nil || $0.item.mechFeature != nil }.map(\.name).joined(separator: ", "))
        step(game.dropWait + 0.3)

        // MARK: climbing in

        put(me, m.pos + float3(cos(m.yaw), 0, -sin(m.yaw)) * (m.spec.radius + 1.5))
        var use = UserCmd(yaw: me.yaw, pitch: 0)
        use.use = true
        step(0.1, cmd: use)
        step(0.1)
        check("Use beside it climbs in", me.mechID == m.id && m.pilot == me.id, "")
        // Its free left hand lifts them in (`MechBoardingSylvara.swift`): down flat on the ground in front of it, them
        // onto its palm, up level with its chest's deck as the canopy swings up and the deck drops, and in to the seat.
        var palmLow: Float = .infinity, onPalm = false, atDeck = false, opened = false
        while m.embarkT < 1 {
            let u = m.embarkT
            let st = game.sylvaraBoardingState(m, game.pose(of: m, boarding: false), from: nil)
            let palm = st.arm.hand.transformPoint(Mech.sylvaraStand * k)
            if u > 0.19 && u < 0.21 { palmLow = palm.y - game.world.groundHeight(at: palm + float3(0, 4, 0), radius: 0.3) }
            if u > 0.29 && u < 0.31, let feet = st.boarding.feet { onPalm = length(feet - palm) < 0.3 }
            if u > 0.59 && u < 0.6 {
                let leaves = Game.sylvaraLeaves(m)
                let tread = Game.sylvaraDeckFrame(st.pose, angle: leaves.deck).transformPoint(Mech.sylvaraTread * k)
                atDeck = abs(palm.y - tread.y) < 0.1 && length(palm - tread) < 1.5 && st.boarding.feet.map { length($0 - palm) < 0.3 } == true
                opened = leaves.canopy > Mech.sylvaraCanopyOpen * 0.95 && leaves.deck > Mech.sylvaraDeckOpen * 0.95
            }
            step(dt)
        }
        check("its left hand comes down flat on the ground for them, and they step onto its palm", palmLow < 1 && onPalm,
              String(format: "palm %.2f m off the ground", palmLow))
        check("it lifts them level with its deck, the canopy up and the deck down flat", atDeck && opened, "")
        check("and they sit in its chest, the cab shut, looking out from its seat", length(me.eye - game.cockpit(of: m, game.pose(of: m))) < 0.3
              && Game.sylvaraLeaves(m).canopy == 0 && Game.sylvaraLeaves(m).deck == 0, "")
        check("it has half the armor the first mech is dropped with (3,000), and its rifle and wings", m.health == Mech.baseHealth / 2
              && m.maxHealth == 3000 && m.features == [.cannon, .boost, .armor], "health \(Int(m.health)) of \(Int(m.maxHealth))")

        // MARK: climbing out

        // Use in the seat: the way in played backward (`Game.startLeaving`): the cab opens, they step out onto the deck
        // and across onto its palm, it lowers them to the ground and they step off the palm's side; they stand where
        // that left them, still in its reach; and Use climbs straight back in.
        do {
            step(0.2)
            step(0.1, cmd: use)
            check("Use in the seat begins climbing out: still its pilot while it lets them down", m.leaving && m.pilot == me.id && me.mechID == m.id, "")
            var outDeck = false, outPalm = false, outLow: Float = .infinity, knelt: Float = 1, lastFeet: float3?, leap: Float = 0
            var t: Float = 0
            while m.leaving && t < m.spec.embarkTime {
                let u = m.embarkT
                let st = game.sylvaraBoardingState(m, game.pose(of: m, boarding: false), from: nil)
                let palm = st.arm.hand.transformPoint(Mech.sylvaraStand * k)
                if u > 0.59 && u < 0.61 {
                    let leaves = Game.sylvaraLeaves(m)
                    let tread = Game.sylvaraDeckFrame(st.pose, angle: leaves.deck).transformPoint(Mech.sylvaraTread * k)
                    outDeck = leaves.canopy > Mech.sylvaraCanopyOpen * 0.95 && leaves.deck > Mech.sylvaraDeckOpen * 0.95
                        && abs(palm.y - tread.y) < 0.1 && st.boarding.feet.map { length($0 - palm) < 0.3 } == true
                }
                if u > 0.29 && u < 0.31, let feet = st.boarding.feet { outPalm = length(feet - palm) < 0.3 }
                if u > 0.19 && u < 0.21 { outLow = palm.y - game.world.groundHeight(at: palm + float3(0, 4, 0), radius: 0.3) }
                // Down on its knees from before the cab opens till they are out (as it rose only once they sat).
                if u < m.boardRiseAt { knelt = Swift.min(knelt, m.states.kneel) }
                // Their feet never jump: the way out is one walk, the same in every frame. (Its palm lifting them moves
                // them up to about 0.3 m a frame at its quickest; a jump would be metres.)
                if let f = st.boarding.feet {
                    if let l = lastFeet { leap = Swift.max(leap, length(f - l)) }
                    lastFeet = f
                } else {
                    lastFeet = nil
                }
                step(dt)
                t += dt
            }
            step(0.2)
            let ground = game.world.groundHeight(at: me.pos + float3(0, 3, 0), radius: 0.3)
            let apart = length(float2(me.pos.x - m.pos.x, me.pos.z - m.pos.z))
            check("on the way out the cab opens, they step out onto the deck and its palm, level with it",
                  outDeck && outPalm, "")
            check("it kneels through it, and lays them down on the ground, never a jump", knelt > 0.95 && outLow < 1 && leap < 0.45,
                  String(format: "kneel %.2f, palm %.2f m off the ground, %.2f m in a frame", knelt, outLow, leap))
            check("they stand on the ground off its palm, where the way out left them, out, the cab shut again",
                  me.mechID == nil && m.pilot == nil && !m.leaving && me.alive && abs(me.pos.y - ground) < 0.3
                  && lastFeet.map { length(float2($0.x - me.pos.x, $0.z - me.pos.z)) < 0.3 } == true
                  && apart > m.spec.radius && Game.sylvaraLeaves(m).canopy == 0 && Game.sylvaraLeaves(m).deck == 0,
                  String(format: "%.1f m from it, %.2f m off the ground", apart, me.pos.y - ground))
            check("still in its reach, to climb back in", apart < m.spec.reach, String(format: "%.1f m of %.1f", apart, m.spec.reach))
            step(0.2)
            step(0.1, cmd: use)
            var back: Float = 0
            while m.embarkT < 1 && back < m.spec.embarkTime + 1 {
                step(dt)
                back += dt
            }
            step(0.2)
            check("and Use climbs straight back in", me.mechID == m.id && m.pilot == me.id && m.embarkT >= 1 && !m.leaving,
                  String(format: "after %.1f s", back))
        }

        // Open ground in front of it, to walk, fly and shoot over.
        let ground0 = game.mechGround(m.pos)
        var walk = UserCmd(yaw: m.yaw, pitch: 0)
        walk.forward = 1
        step(2, cmd: walk)
        check("it walks, a little quicker than the first mech", m.speed > Mech.walkSpeed && m.speed <= m.spec.walkSpeed + 0.5,
              String(format: "%.1f m/s", m.speed))
        step(1)

        // MARK: flight

        let startY = m.pos.y
        var climb = UserCmd(yaw: m.yaw, pitch: 0)
        climb.jump = true
        let liftedAt = game.time
        step(3, cmd: climb)
        let p = game.pose(of: m)
        let footUp = Swift.min(p.ankle[0].y, p.ankle[1].y) - game.mechGround(m.pos)
        check("Jump lifts it off, and held, it climbs, its wings spread and its legs hanging",
              m.aloft && m.pos.y - startY > 18 && m.wings > 0.8 && footUp > 15 && m.fuel < 1 - 2.5 / Mech.flightTime,
              String(format: "%.0f m up, wings %.2f, feet %.0f m off the ground, fuel %.2f", m.pos.y - startY, m.wings, footUp, m.fuel))
        step(0.1, cmd: use)
        step(0.1, cmd: climb)
        check("it can't be climbed out of in the air", me.mechID == m.id, "")
        // Let go: it stops climbing and holds its height, as in a creative mode.
        step(1)
        let glideFrom = m.pos.y
        step(1)
        check("let go, it holds its height", m.aloft && abs(glideFrom - m.pos.y) < 0.3, String(format: "%.1f m down in a second", glideFrom - m.pos.y))
        // Held up till the fuel is gone: then it falls.
        var cut = false
        while game.time - liftedAt < 12 && !cut {
            game.update(dt: dt, playerCmd: climb)
            cut = !m.aloft
        }
        let flewFor = game.time - liftedAt
        check("its fuel runs out after \(Int(Mech.flightTime)) seconds up, and its thrusters cut", cut && abs(flewFor - Mech.flightTime) < 0.1 && m.fuel == 0,
              String(format: "after %.2f s", flewFor))
        var fastest: Float = 0, fell: Float = 0
        while fell < 12 && m.pos.y > game.mechGround(m.pos) + 0.05 {
            game.update(dt: dt, playerCmd: climb)
            fell += dt
            fastest = Swift.min(fastest, m.vel.y)
        }
        check("and it drops to the ground, Jump or not", m.pos.y <= game.mechGround(m.pos) + 0.05 && fastest < -15 && !m.aloft && me.alive,
              String(format: "%.1f s falling, %.0f m/s at the fastest", fell, -fastest))
        step(0.1)
        step(0.4, cmd: climb)
        check("on the ground with no fuel, it can't lift off", !m.aloft, String(format: "fuel %.2f", m.fuel))
        step(Mech.flightRefill * 0.5)
        check("the fuel fills again on the ground", m.fuel > 0.45 && m.fuel < 0.65, String(format: "%.2f after %.0f s", m.fuel, Mech.flightRefill * 0.5))
        step(0.1, cmd: climb)
        check("and with enough, it lifts off again", m.aloft, "")
        var dive = UserCmd(yaw: m.yaw, pitch: 0)
        dive.crouch = true
        step(3, cmd: dive)
        check("Crouch brings it down, and it lands and walks again", !m.aloft && m.pos.y <= game.mechGround(m.pos) + 0.05, "")
        m.fuel = 1
        // Up, and down again hard: its feet reach down for the ground as it comes in, and leave it as it lifts, with no
        // jump from hanging to standing; its knees give and its hips drop as hard as it came down, the feet staying put;
        // a little dust rolls out from under it; and it stands up again.
        func ankles() -> [float3] {
            let q = game.pose(of: m)
            return [q.ankle[0] - m.shownPos, q.ankle[1] - m.shownPos]
        }
        func dust() -> Int { game.effects.particles.filter { $0.drag == 1.8 && $0.gravity == -0.15 }.count }
        var footJump: Float = 0
        var lastAnkles = ankles()
        func watch(_ seconds: Float, _ cmd: UserCmd, _ each: () -> Void = {}) {
            for _ in 0..<Int((seconds / dt).rounded()) {
                game.update(dt: dt, playerCmd: cmd)
                let now = ankles()
                footJump = Swift.max(footJump, length(now[0] - lastAnkles[0]), length(now[1] - lastAnkles[1]))
                lastAnkles = now
                each()
            }
        }
        watch(2, climb)
        let liftJump = footJump
        footJump = 0
        let dustBefore = dust()
        var hardest: Float = 0, deepest: Float = 0, footOff: Float = 0, dustAfter = 0
        watch(4, dive) {
            if m.landT == 0 {
                hardest = m.landK
                dustAfter = dust()
            }
            let q = game.pose(of: m)
            deepest = Swift.max(deepest, m.spec.hipHeight - (q.pelvis.columns.3.y - m.shownPos.y))
            if m.landT < Mech.landTime {
                footOff = Swift.max(footOff, abs(Swift.min(q.ankle[0].y, q.ankle[1].y) - game.mechGround(m.pos) - m.spec.ankle))
            }
        }
        let standsAgain = m.spec.hipHeight - (game.pose(of: m).pelvis.columns.3.y - m.shownPos.y)
        check("its feet reach down for the ground and leave it, never jumping between hanging and standing",
              footJump < 0.6 && liftJump < 0.6, String(format: "at most %.2f m a step coming down, %.2f m lifting off", footJump, liftJump))
        check("come down hard, its knees give and its hips drop, the feet staying put, and it stands up again",
              hardest > 0.8 && deepest > 0.7 * Mech.landDrop && footOff < 0.3 && abs(standsAgain) < 0.05 && !m.aloft,
              String(format: "%.2f hard, hips down %.2f m, feet %.2f m off, %.2f m down after", hardest, deepest, footOff, standsAgain))
        check("and a little dust rolls out from under it", dustAfter - dustBefore >= 14, "\(dustAfter - dustBefore) puffs")
        m.fuel = 1

        // MARK: moves in the air

        var rollRight = UserCmd(yaw: m.yaw, pitch: 0)
        rollRight.roll = 1
        var rollLeft = rollRight
        rollLeft.roll = -1
        step(dt, cmd: rollRight)
        step(0.2)
        check("on the ground, the roll keys do nothing", m.rollT == 0 && !m.aloft && m.fuel == 1, "")
        // Up, then a roll to the right: thrown about twenty-nine metres sideways and turned right over, for a tenth of a tank.
        step(1.2, cmd: climb)
        step(0.4)
        let sideways = float3(cos(m.yaw), 0, -sin(m.yaw))
        var from = m.pos
        let fuelBefore = m.fuel
        let t0 = game.time
        var upright: Float = 1
        var turned = 0
        step(dt, cmd: rollRight)
        while m.rollT > 0 && game.time - t0 < 2 {
            game.update(dt: dt, playerCmd: UserCmd(yaw: m.yaw, pitch: 0))
            upright = Swift.min(upright, game.pose(of: m).torso.transformDir(float3(0, 1, 0)).y)
            turned += 1
        }
        var moved = dot(m.pos - from, sideways)
        let spent = fuelBefore - m.fuel - (game.time - t0) / Mech.flightTime
        check("in the air, a roll throws it sideways and turns it right over, for a tenth of its fuel",
              m.aloft && moved > 24 && moved < 34 && upright < -0.8 && abs(spent - Mech.rollFuel) < 0.01 && abs(Float(turned) * dt - Mech.rollTime) < 0.05,
              String(format: "%.1f m to the right in %.2f s, upright down to %.2f, %.2f of a tank", moved, Float(turned) * dt, upright, spent))
        step(dt, cmd: rollLeft)
        check("not again straight away", m.rollT == 0, "")
        step(Mech.rollRest)
        from = m.pos
        step(dt, cmd: rollLeft)
        step(Mech.rollTime)
        moved = dot(m.pos - from, sideways)
        check("then to the left", moved < -24 && moved > -34, String(format: "%.1f m", moved))
        // Let go of everything up there: it hovers, holding its height and hardly drifting, for a steady shot.
        m.fuel = 1
        var tap = UserCmd(yaw: m.yaw, pitch: 0)
        tap.jump = true
        step(0.4, cmd: tap)
        step(1)
        let hoverY = m.pos.y
        step(1)
        check("with nothing held up there it hovers: it holds its height", m.aloft && m.hover && m.thrust && abs(m.pos.y - hoverY) < 0.5,
              String(format: "%.2f m off its height", m.pos.y - hoverY))
        var drift = UserCmd(yaw: m.yaw, pitch: 0)
        drift.forward = 1
        step(1.5, cmd: drift)
        check("and flying forward it keeps its height too, at full speed", m.aloft && !m.hover && abs(m.pos.y - hoverY) < 0.5 && m.speed > Mech.hoverDrift + 1,
              String(format: "%.2f m off its height, %.1f m/s", m.pos.y - hoverY, m.speed))
        step(0.6, cmd: tap)
        check("Jump held climbs", m.aloft && m.vel.y > 3, String(format: "%.1f m/s up", m.vel.y))
        // Jump twice quickly, as in a creative mode: flying off, and it falls.
        step(0.2)
        step(0.05, cmd: tap)
        step(0.1)
        step(0.05, cmd: tap)
        let off = !m.aloft
        step(1)
        check("Jump twice quickly stops it flying: it falls", off && !m.aloft && m.vel.y < -3, String(format: "%@, %.1f m/s", off ? "off" : "still flying", m.vel.y))
        step(0.05, cmd: tap)
        check("and Jump lifts it again", m.aloft, "")
        var down = UserCmd(yaw: m.yaw, pitch: 0)
        down.crouch = true
        step(0.8, cmd: down)
        check("Crouch takes it down, out of any hover", m.aloft && !m.hover && m.vel.y < -3, String(format: "%.1f m/s", m.vel.y))
        step(3, cmd: down)
        m.fuel = 1
        _ = ground0

        // MARK: the rifle

        func aimAt(_ point: float3) -> UserCmd {
            let a = Mech.aim(at: point, from: m, yaw: m.yaw)
            return UserCmd(yaw: a.yaw, pitch: a.pitch)
        }
        // Open, level ground 60 m in front.
        let ahead = viewForward(yaw: m.yaw, pitch: 0)
        let across = float3(cos(m.yaw), 0, -sin(m.yaw))
        var spot: float3?
        for d: Float in [60, 50, 70, 40, 80, 35] where spot == nil {
            for turn: Float in [0, 0.3, -0.3, 0.6, -0.6, 1, -1, 1.5, -1.5, 2.2, -2.2, 3] {
                let dir = normalize(ahead * cos(turn) + across * sin(turn))
                let q = m.pos + dir * d
                let g = map.world.groundHeight(at: q + float3(0, 3, 0), radius: 0.3)
                let flat = [float3(1, 0, 0), float3(-1, 0, 0), float3(0, 0, 1), float3(0, 0, -1)].allSatisfy { o in
                    abs(map.world.groundHeight(at: q + o * 6 + float3(0, 3, 0), radius: 0.3) - g) < 0.6
                }
                let pivot = Mech.viewPivot(of: m, yaw: atan2(-dir.x, -dir.z))
                if flat && abs(g - m.pos.y) < 4 && map.world.lineOfSight(pivot, float3(q.x, g + 0.2, q.z))
                    && map.world.lineOfSight(m.gunMuzzle(game.pose(of: m)), float3(q.x, g + 0.2, q.z)) {
                    spot = float3(q.x, g, q.z)
                    break
                }
            }
        }
        guard let at = spot else {
            check("open ground in front of SYLVARA to shoot at", false, "")
            return
        }
        let foes = fighters.filter { $0 !== me && $0.squad != me.squad }
        guard foes.count >= 3 else { check("three enemies to shoot at", false, ""); return }
        let (inside, outside, mover) = (foes[0], foes[1], foes[2])
        for v in [inside, outside, mover] { revive(v); v.brain = nil; v.kit.plate = 3; v.kit.shield = 75 }
        // Turn to face it first, then the charge. Where its laser falls (on whatever the middle of the view meets there:
        // the ground as it is drawn, a kerb) is the mark.
        step(1, cmd: aimAt(at))
        let mark = game.sylvaraTrace(m, game.pose(of: m)).point
        check("aimed at a spot, its laser falls on it", length(mark - at) < 4, String(format: "%.2f m off", length(mark - at)))
        let side = normalize(cross(float3(0, 1, 0), normalize(at - m.pos)))
        put(inside, mark + side * 1.4)
        put(outside, mark + side * 4.2)
        put(mover, float3(0, -60, 0))
        mover.alive = false
        // The scope's word on it: who a shot now would catch, as the blast takes them.
        let foresee = game.sylvaraWouldHit(m)
        check("its scope foresees who the shot would catch: the one by the mark, not the one out of reach",
              foresee.soldiers.contains { $0 === inside } && !foresee.soldiers.contains { $0 === outside } && length(foresee.point - mark) < 0.01, "")
        var fire = aimAt(at)
        fire.fire = true
        game.update(dt: dt, playerCmd: fire)
        let started = m.chargeT > 0
        var laserOn = 0, firedAt: Float = -1
        var lastLaser: float3?, landed: float3?
        var t: Float = dt
        let reloadBefore = m.rocketCool
        while t < Mech.chargeTime + 0.6 {
            game.update(dt: dt, playerCmd: aimAt(at))
            t += dt
            if m.chargeT > 0, let e = m.laserEnd {
                laserOn += 1
                lastLaser = e
            }
            if firedAt < 0 && m.rocketCool > reloadBefore {
                firedAt = t
                landed = game.effects.beams.last?.b
            }
        }
        let laserToShot = lastLaser.flatMap { a in landed.map { length(a - $0) } } ?? 99
        check("Fire starts a charge, its laser on where the shot lands", started && laserOn > Int(Mech.chargeTime * 0.9 / dt) && laserToShot < 0.3
              && length((landed ?? .zero) - mark) < 0.5, String(format: "laser on %d frames; the shot landed %.2f m from where the laser last was",
                                                                laserOn, laserToShot))
        check("and it fires at the end of the charge, not before", abs(firedAt - Mech.chargeTime) < 0.05, String(format: "after %.2f s", firedAt))
        check("the blast kills whoever is in it, shield and all", !inside.alive || inside.kit.downed, String(format: "health %.0f", inside.health))
        check("and no one outside it: it is five yards across", outside.alive && !outside.kit.downed && outside.health == 100 && outside.kit.shield == 75,
              String(format: "health %.0f, shield %.0f", outside.health, outside.kit.shield))
        // Right after, the trigger held: not until it has reloaded.
        var hold = aimAt(at)
        hold.fire = true
        game.update(dt: dt, playerCmd: hold)
        let early = m.chargeT > 0
        var waited: Float = dt
        while m.chargeT <= 0 && waited < 5 {
            game.update(dt: dt, playerCmd: hold)
            waited += dt
        }
        let sinceShot = waited + (t - firedAt)
        check("it reloads before it can charge again", !early && abs(sinceShot - Mech.sniperReload) < 0.1,
              String(format: "charging again %.2f s after the shot", sinceShot))
        // Someone standing where the laser falls who moves away while it charges lives.
        revive(mover)
        put(mover, mark)
        while m.chargeT > 0 && m.chargeT < Mech.chargeTime * 0.5 { game.update(dt: dt, playerCmd: aimAt(at)) }
        put(mover, mark + side * 7)
        while m.chargeT > 0 { game.update(dt: dt, playerCmd: aimAt(at)) }
        step(0.2, cmd: aimAt(at))
        check("someone who moves out of the laser's way while it charges lives", mover.alive && !mover.kit.downed && mover.health == 100,
              String(format: "health %.0f", mover.health))
        for v in [inside, outside, mover] { v.alive = false; v.kit = RoyaleKit() }
        // Anyone left down so far (by its blasts, or in the other mechs' checks before these) is brought round now,
        // before they can bleed out and end the match.
        for s in game.soldiers where s.alive && s.kit.downed { revive(s) }
        step(Mech.sniperReload)

        // MARK: at a mech

        let rival = foes.count > 3 ? foes[3] : foes[0]
        revive(rival)
        let theirs = Mech(id: 89, owner: rival.id, squad: rival.squad, at: at, yaw: m.yaw + .pi)
        theirs.dropT = 0
        theirs.pos.y = game.mechGround(theirs.pos + float3(0, 3, 0))
        game.mechs.append(theirs)
        put(rival, theirs.pos)
        game.boardMech(rival, theirs)
        theirs.embarkT = 1
        let hull = theirs.health
        let chest = theirs.pos + float3(0, Mech.hipHeight + Mech.waist + 0.9 * k, 0)
        var shoot = aimAt(chest)
        shoot.fire = true
        game.update(dt: dt, playerCmd: shoot)
        step(Mech.chargeTime + 0.1, cmd: aimAt(chest))
        check("a shot into another mech hurts it badly", hull - theirs.health > Mech.sniperVsMech * 0.8, String(format: "hull %.0f to %.0f", hull, theirs.health))
        // Less the further off: half at a kilometre, and no less past it.
        var took: [Float] = []
        for range: Float in [0, Mech.sniperFalls / 2, Mech.sniperFalls, Mech.sniperFalls + 400] {
            theirs.health = hull
            game.sylvaraBlast(at: chest, dir: float3(0, 0, -1), wall: nil, by: me, range: range)
            took.append(hull - theirs.health)
        }
        check("and less from further off, a third further than it was: three quarters at 667 m, half at 1,333 and on", took[0] > 0 && abs(took[1] / took[0] - 0.75) < 0.01
              && abs(took[2] / took[0] - 0.5) < 0.01 && abs(took[3] / took[0] - 0.5) < 0.01, "\(took.map { Int($0) })")
        check("quicker shots, but less done in a minute of them than the old rifle's", Mech.chargeTime + Mech.sniperReload < 4.5 / 2 + 0.01
              && Mech.sniperVsMech / (Mech.chargeTime + Mech.sniperReload) < 2200 / 4.5, "")
        check("15% harder than it was, and it reaches 2,000 m", Mech.sniperVsMech == 920 && Mech.sniperDamage == 1150 && Mech.sniperRange == 2000, "")

        // A weak spot (its cockpit): half as much again as its chest.
        step(Mech.sniperReload)
        func shot(at point: float3, from start: Float? = nil) -> Float {
            theirs.health = start ?? hull
            var c = aimAt(point)
            c.fire = true
            game.update(dt: dt, playerCmd: c)
            step(Mech.chargeTime + 0.1, cmd: aimAt(point))
            let lost = hull - theirs.health
            step(Mech.sniperReload)
            return lost
        }
        // (At its hips, well clear of its cockpit.)
        let plain = shot(at: theirs.pos + float3(0, theirs.spec.hipHeight * 0.9, 0))
        let head = theirs.cockpit(game.pose(of: theirs))
        game.update(dt: dt, playerCmd: aimAt(head))
        let seen = game.sylvaraTrace(m, game.pose(of: m))
        let why = "trace \(seen.mech?.id ?? -1), \(String(format: "%.2f", length(seen.point - head))) m from the cockpit, \(seen.mech.map { game.hitZone($0, at: seen.point, from: m.gunMuzzle(game.pose(of: m))) } .map { "\($0)" } ?? "-")"
        let weak = shot(at: head)
        check("struck on a weak spot, a mech takes half as much again", plain > 0 && abs(weak / plain - Mech.sniperWeak) < 0.06, "\(Int(plain)) then \(Int(weak)); \(why)")

        // MARK: special rounds

        // (Its pilot out of it, so it stands still and shoots nobody while the rounds play out.)
        game.leaveMech(rival, theirs, ejected: false)
        // All three bought (`Mech.Features.ultra` at its third mark), the MK-Ultra waiting: the load key (the grenade's)
        // puts the next ready round in, the mend.
        m.features.insert(.ultra)
        m.marks.set(.ultra, 3)
        m.ultraCool = 999
        func load() {
            var c = aimAt(chest)
            c.grenade = true
            game.update(dt: dt, playerCmd: c)
            game.update(dt: dt, playerCmd: aimAt(chest))
        }
        load()
        check("the load key puts the mend round in (the MK-Ultra waiting)", m.round == .mend, m.round.name)
        // The weapon's key (Q) takes it back out, still ready; the load key puts it back.
        var unload = aimAt(chest)
        unload.selectSlot = 1
        game.update(dt: dt, playerCmd: unload)
        game.update(dt: dt, playerCmd: aimAt(chest))
        check("the weapon's key takes a loaded round back out, still ready", m.round == .standard && m.mendCool <= 0, m.round.name)
        load()
        let low = theirs.maxHealth - 2000
        _ = shot(at: chest, from: low)
        check("a mend round heals the mech it strikes by 10,000, even an enemy's, past its armour into a shield",
              abs(theirs.health - Swift.min(low + Mech.mendHeal, theirs.maxHealth * 2)) < 1 && theirs.overshield > 0 && m.round == .standard && m.mendCool > Mech.mendRest - 3,
              String(format: "%.0f to %.0f, shield %.0f", low, theirs.health, theirs.overshield))
        theirs.health = theirs.maxHealth * 1.9
        game.mend(theirs)
        check("its shield is never more than its armour again", theirs.health == theirs.maxHealth * 2, String(format: "%.0f", theirs.health))
        let shielded = theirs.health
        game.damageMech(theirs, 500, by: me, at: chest)
        check("hit, the shield goes first", theirs.health == shielded - 500 && theirs.overshield > 0, "")
        load()
        check("not again till it is ready: the next press puts the surge in", m.round == .surge, m.round.name)
        theirs.health = theirs.maxHealth
        var c = aimAt(chest)
        c.fire = true
        game.update(dt: dt, playerCmd: c)
        step(Mech.chargeTime + 0.05, cmd: aimAt(chest))
        let surged = theirs.surgeT > 0
        step(2.6, cmd: aimAt(chest))
        let soFar = theirs.maxHealth - theirs.health
        step(3, cmd: aimAt(chest))
        let all = theirs.maxHealth - theirs.health
        check("a surge round puts half a mech's armour through it, a tenth a second for five seconds",
              surged && abs(soFar - theirs.maxHealth * 0.2) < 2 && abs(all - theirs.maxHealth * Mech.surgeShare) < 2 && theirs.surgeT == 0,
              String(format: "%.0f after 2.6 s, %.0f in all, of %.0f", soFar, all, theirs.maxHealth))
        load()
        check("with all three waiting, the load key leaves the standard round in", m.round == .standard, m.round.name)
        m.ultraCool = 0
        game.mechs.removeAll { $0 === theirs }
        rival.mechID = nil
        rival.alive = false
        for s in game.soldiers where s.alive && s.kit.downed { revive(s) }

        step(Mech.sniperReload)

        // MARK: the scope

        var scope = UserCmd(yaw: m.yaw, pitch: 0)
        scope.scopeToggle = true
        game.update(dt: dt, playerCmd: scope)
        let zoomed = me.scoped
        game.update(dt: dt, playerCmd: UserCmd(yaw: m.yaw, pitch: 0))
        game.update(dt: dt, playerCmd: scope)
        check("its sights key zooms the view in, and out again", zoomed && !me.scoped, "")

        // MARK: the client's view of it

        do {
            var up = UserCmd(yaw: m.yaw, pitch: 0)
            up.jump = true
            step(1, cmd: up)
            var charge = up
            charge.fire = true
            game.update(dt: dt, playerCmd: charge)
            step(0.5, cmd: up)
            let saved = game.role
            // Someone else's, as a client sees it (their own, a client steers itself: `--net-mech`).
            let net = (game.royaleNet()?.mechs ?? []).map { n -> MechNet in
                var x = n
                x.pilot = 254
                return x
            }
            let hostMech = m
            game.mechs.removeAll()
            game.role = .client
            game.applyMechNet(net)
            let c = game.mechs.first
            check("a client takes it in as SYLVARA, flying and charging as the host has it", c?.isSylvara == true && c?.aloft == true
                  && c?.thrust == true && abs((c?.fuel ?? 0) - hostMech.fuel) < 0.01 && abs((c?.chargeT ?? 0) - hostMech.chargeT) < 0.03,
                  String(format: "charge %.2f / %.2f", c?.chargeT ?? -1, hostMech.chargeT))
            game.clientStepMechs(dt: 0.2)
            let runsOn = (c?.chargeT ?? 0) > hostMech.chargeT + 0.15 && c?.laserEnd != nil
            if let c { game.applyNetEvent(.sylvaraShot(mech: UInt8(c.id & 255), from: c.pos + float3(0, 12, 0), to: at), you: -1) }
            check("and its charge runs on there, the laser drawn, until the host says it fired", runsOn && c?.chargeT == 0 && (c?.rocketCool ?? 0) > 0, "")
            // A roll and a hover, as the host has them: the roll plays through once there, the hover is seen.
            var rolling = net
            if !rolling.isEmpty { rolling[0].flags |= 32 | 128 }
            game.applyMechNet(rolling)
            let began = (c?.rollT ?? 0) > 0 && c?.rollDir == -1 && c?.hover == true
            game.clientStepMechs(dt: Mech.rollTime + 0.05)
            game.applyMechNet(rolling)
            check("and a roll the host has it doing plays through there once, its hovering is seen", began && c?.rollT == 0, "")
            game.mechs = [hostMech]
            game.role = saved
            me.mechID = hostMech.id
            step(Mech.chargeTime)
        }

        // MARK: wrecked

        // Those its shots above left down are brought round, so none of them bleeding out ends the match first.
        for s in game.soldiers where s.alive && s.kit.downed { revive(s) }
        var land = UserCmd(yaw: m.yaw, pitch: 0)
        land.crouch = true
        step(3, cmd: land)
        game.damageMech(m, m.health + 1, by: nil, at: m.pos + float3(0, 3, 0))
        check("wrecked, it throws its pilot clear and collapses", game.mechs.contains { $0 === m } && m.wrecked && me.mechID == nil && me.alive, "")
        step(Mech.wreckTime + 0.1)
        check("and goes up a moment later", game.mechs.isEmpty, "")
        step(4)
        check("and they may buy another", game.canBuyMech(me) && r.phase == .live, "\(r.phase), \(r.squadsLeft) squads left")
    }
}
