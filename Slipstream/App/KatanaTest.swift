import Foundation
import simd

/// Part of `--suit-test`: the anti-mech suit's katana (`Katana.swift`), on the Proving Ground. Its key and cut cross the
/// network; Q draws it and the guns stop; a click (the trigger down, held as long as a mouse button is) is one cut; the ground combo runs down, across, spin, and starts again after a pause; a
/// press during a cut is kept for when it ends; in the air two cuts and then none until they land, the second driving
/// them down; a cut takes 75 from someone in front, the spin catches someone behind, and one cuts a mech; on guard
/// (right click held) most bullets glance off.
enum KatanaTest {
    static func run(_ report: (String, Bool, String) -> Void) {
        func check(_ name: String, _ ok: Bool, _ detail: String = "") { report(name, ok, detail) }
        let dt: Float = 1 / 60

        // On the wire.
        do {
            var w = ByteWriter(kind: .snapshot)
            NetEvent.katana(soldier: 9, strike: Katana.Strike.spin.rawValue).encode(&w)
            var r = ByteReader(w.data)
            _ = (r.u32(), r.u8(), r.u8())
            check("katana: a cut crosses the network (tag 73)", NetEvent(&r) == .katana(soldier: 9, strike: 2) && w.data[6] == 73)
            var cmd = UserCmd()
            cmd.katana = true
            var cw = ByteWriter(kind: .input)
            NetCommand(cmd, dt: dt, seq: 5).encode(&cw)
            var cr = ByteReader(cw.data)
            _ = (cr.u32(), cr.u8(), cr.u8())
            check("katana: its key crosses the network", UserCmd(NetCommand(&cr)).katana && !UserCmd(NetCommand(UserCmd(), dt: dt, seq: 6)).katana)
        }

        let map = GameMap(id: .proving)
        let g = Game(map: map)
        g.setupTeams(player: CharacterRoster.fallback, name: "Blade")
        g.phase = .live
        g.timeLeft = Game.roundTime
        let p = g.player!
        guard let enemy = g.soldiers.first(where: { $0.team != p.team }) else {
            check("katana: someone to cut", false)
            return
        }
        for s in g.soldiers where s !== p {
            s.brain = nil
            s.pos = float3(0, -60, 0)
        }
        func ground(_ q: float3) -> float3 { float3(q.x, map.world.groundHeight(at: q + float3(0, 4, 0)), q.z) }
        let spot = ground(float3(0, 0, 60))
        func reset() {
            p.pos = spot
            p.vel = .zero
            p.yaw = 0
            p.pitch = 0
            p.onGround = true
            p.alive = true
            p.health = 100
        }
        reset()
        p.give(.pistol)
        p.drawT = 0
        p.kit.suit = true
        p.suitGuns = SuitGuns()
        p.katana = KatanaState()
        func step(_ seconds: Float, _ make: (Int) -> UserCmd = { _ in UserCmd() }) {
            for k in 0..<Int((seconds / dt).rounded()) {
                var c = make(k)
                c.yaw = p.yaw
                c.pitch = p.pitch
                g.update(dt: dt, playerCmd: c)
            }
        }
        func press(_ key: @escaping (inout UserCmd) -> Void) -> (Int) -> UserCmd {
            { k in
                var c = UserCmd()
                if k == 0 { key(&c) }
                return c
            }
        }
        // A click as the game makes one from the mouse: the trigger down, with nothing else to say it was just pressed.
        let fire = press { $0.fire = true }

        // Drawn on the knife's key; the guns stop.
        step(0.05, press { $0.selectSlot = 4 })
        let drawing = p.katana.drawn && p.katana.drawT > 0
        step(Katana.drawTime)
        check("katana: the knife's key draws it", drawing && p.katana.drawn && p.katana.drawT == 0)
        // The trigger held down, as a mouse button is for a few frames or a long while: one cut, however long it is held.
        let mag = p.mag[1]
        var started = 0, cutting = p.katana.strike != nil
        for _ in 0..<Int((0.9 / dt).rounded()) {
            var c = UserCmd()
            c.fire = true
            c.yaw = p.yaw
            c.pitch = p.pitch
            g.update(dt: dt, playerCmd: c)
            if p.katana.strike != nil && !cutting { started += 1 }
            cutting = p.katana.strike != nil
        }
        check("katana: a click from the mouse cuts, once however long it is held", started == 1, "\(started) cuts")
        check("katana: and the sidearm doesn't fire while it is out", p.mag[1] == mag, "\(mag - p.mag[1]) rounds")
        step(1)

        // The ground combo: down, across, spin; then after a pause, down again.
        var seen: [Katana.Strike] = []
        for _ in 0..<3 {
            step(0.02, fire)
            if let s = p.katana.strike { seen.append(s) }
            step(p.katana.strike?.duration ?? 0.4)
        }
        check("katana: on the ground the combo runs down, across, spin", seen == [.down, .diagonal, .spin], "\(seen)")
        step(Katana.comboWindow + 0.2)
        step(0.02, fire)
        check("katana: after a pause it starts again at the first cut", p.katana.strike == .down, "\(String(describing: p.katana.strike))")
        // A press during a cut: kept, and run as it ends. (Let go first: a second click is the trigger going down again.)
        step(0.05)
        step(0.05, fire)
        step(Katana.Strike.down.duration)
        check("katana: a press during a cut follows on as it ends", p.katana.strike == .diagonal, "\(String(describing: p.katana.strike))")
        step(1.5)

        // In the air: two cuts, the second driving them down, then none until they land.
        reset()
        p.pos.y += 6
        p.onGround = false
        p.vel = float3(0, 3, 0)
        let marksBefore = g.effects.decals.count
        step(0.02, fire)
        let first = p.katana.strike
        let launch = length(float2(p.vel.x, p.vel.z))
        step(Katana.Strike.airSweep.duration)
        step(0.02, fire)
        let second = p.katana.strike, dive = p.vel.y
        step(Katana.Strike.airCleave.duration)
        let third: Katana.Strike?
        if !p.onGround {
            step(0.02, fire)
            third = p.katana.strike
        } else {
            third = nil
        }
        check("katana: in the air, a sweep then a cleave that drives them down", first == .airSweep && second == .airCleave && dive <= -Katana.cleaveDrop + 0.5,
              "\(String(describing: first)), \(String(describing: second)), \(String(format: "%.1f", dive)) m/s")
        check("katana: and no third until they land", third == nil, "\(String(describing: third))")
        check("katana: the air's first cut throws them forward", launch >= Katana.airLaunch - 0.5, String(format: "%.1f m/s", launch))
        step(2)
        check("katana: and the cleave cracks the ground where they land", p.onGround && g.effects.decals.count >= marksBefore + 8,
              "\(g.effects.decals.count - marksBefore) marks")

        // Someone in front: a cut takes 75.
        reset()
        step(1)
        enemy.alive = true
        enemy.health = 100
        enemy.armor = 0
        enemy.pos = ground(spot + float3(0, 0, -2))
        enemy.vel = .zero
        p.katana.comboT = 0
        step(0.02, fire)
        step(0.5)
        check("katana: a cut takes 75 from someone in front", abs(100 - enemy.health - Katana.damage) < 0.5, String(format: "%.0f off", 100 - enemy.health))
        // The spin catches someone behind.
        enemy.health = 100
        enemy.pos = ground(spot + float3(0, 0, 2))
        p.pos = spot
        p.katana.comboT = Katana.comboWindow
        p.katana.comboStep = 2
        step(0.02, fire)
        let spinning = p.katana.strike == .spin
        step(Katana.Strike.spin.duration + 0.1)
        check("katana: the spin cuts someone behind, once", spinning && abs(100 - enemy.health - Katana.spinDamage) < 0.5, String(format: "%.0f off", 100 - enemy.health))
        enemy.pos = float3(0, -60, 0)

        // A mech in reach.
        reset()
        step(1)
        let mech = Mech(id: 61, owner: enemy.id, squad: p.squad + 50, at: spot + float3(0, 0, -2.6), yaw: .pi)
        mech.dropT = 0
        mech.pos.y = g.mechGround(mech.pos + float3(0, 3, 0))
        g.mechs.append(mech)
        let before = mech.health
        p.katana.comboT = 0
        // At a leg, as anyone would: between them there is nothing to cut.
        let knee = g.pose(of: mech).knee[0]
        let toKnee = knee - p.eye
        p.yaw = atan2(-toKnee.x, -toKnee.z)
        p.pitch = asin(toKnee.y / length(toKnee))
        step(0.02, fire)
        step(0.5)
        check("katana: it cuts a mech", mech.health < before - 300, String(format: "%.0f off", before - mech.health))
        // On its hull, held there by the hook: cut after cut, the ground's combo, for as long as they keep cutting.
        do {
            // Out on the street, the grapple fired at its hull, reeled in until they ride it.
            let hull = BotBrain.hullPoint(mech, g)
            var side = spot - mech.pos
            side.y = 0
            side = length(side) > 0.1 ? normalize(side) : float3(0, 0, 1)
            p.pos = ground(mech.pos + side * (mech.spec.radius + 9))
            p.vel = .zero
            p.onGround = true
            p.motion.grappleCool = 0
            p.katana.comboT = 0
            func aimAtHull() {
                let to = hull - p.eye
                p.yaw = atan2(-to.x, -to.z)
                p.pitch = asin(simd_clamp(to.y / length(to), -1, 1))
            }
            aimAtHull()
            step(0.02, press { $0.grapple = true })
            var reel: Float = 0
            while p.motion.hookRide <= 0 && reel < 4 {
                aimAtHull()
                step(0.05)
                reel += 0.05
            }
            let riding = p.motion.hookRide > 0
            // Hull enough for ten cuts (one with less is wrecked under them, and they drop with it).
            mech.health = 40_000
            let hullBefore = mech.health
            var cuts = 0
            var ride: [String] = []
            for _ in 0..<10 {
                aimAtHull()
                step(0.02, fire)
                if p.katana.strike != nil { cuts += 1 }
                step(0.6)
                ride.append(String(format: "%@ %.2f %@", p.motion.hook == .holding ? "on" : p.motion.hook == .flying ? "fly" : "off", p.motion.hookRide,
                                   p.onGround ? "ground" : "air"))
            }
            check("katana: on a mech's hull, held by the hook, it cuts again and again, and they stay on",
                  riding && cuts == 10 && p.motion.hook == .holding && p.motion.hookRide > 0 && mech.health < hullBefore - 3000,
                  String(format: "%@ after %.1f s, %d cuts, %@, %.0f off", riding ? "on the hull" : "never got on", reel, cuts,
                         p.motion.hook == .holding ? "still on" : "fell off", hullBefore - mech.health) + "; " + ride.joined(separator: ", "))
            if p.motion.hook != .none { g.letGo(p) }
            step(1)
        }
        g.mechs.removeAll { $0 === mech }

        // On guard, right click held: most bullets glance off the blade, from wherever they come; off guard none do; a
        // cut drops the guard till it ends; and right click with the katana out fires no rocket.
        do {
            var held = UserCmd()
            held.katanaGuard = true
            var cw = ByteWriter(kind: .input)
            NetCommand(held, dt: dt, seq: 9).encode(&cw)
            var cr = ByteReader(cw.data)
            _ = (cr.u32(), cr.u8(), cr.u8())
            check("katana: the guard crosses the network", UserCmd(NetCommand(&cr)).katanaGuard)
        }
        reset()
        step(0.5)
        let onGuard: (Int) -> UserCmd = { k in
            var c = UserCmd()
            c.katanaGuard = true
            c.scopeToggle = k == 0
            return c
        }
        let rockets = p.suitGuns.rockets
        step(0.3, onGuard)
        check("katana: right click with it out is the guard, and fires no rocket", p.katana.guarding && p.suitGuns.rockets == rockets,
              "\(rockets - p.suitGuns.rockets) rockets")
        var glanced = 0
        for k in 0..<1000 {
            let from = float3(sin(Float(k)), 0.1, cos(Float(k)))
            if g.katanaGlance(p, hit: p.chest, dir: -from) != nil { glanced += 1 }
        }
        check("katana: on guard, about 70 in 100 bullets glance off, from any side", glanced >= 640 && glanced <= 760, "\(glanced) of 1000")
        enemy.alive = true
        enemy.health = 100
        enemy.pos = ground(spot + float3(0, 0, -8))
        let pistol = WeaponDef.def(.pistol)
        func volley(_ shots: Int, guarded: Bool) -> Int {
            var hits = 0
            for _ in 0..<shots {
                p.health = 100
                p.armor = 0
                let o = enemy.eye
                g.spawnBullet(enemy, pistol, origin: o, dir: normalize(p.chest - o), muzzle: o, visual: false)
                step(0.1) { _ in
                    var c = UserCmd()
                    c.katanaGuard = guarded
                    return c
                }
                if p.health < 100 { hits += 1 }
            }
            return hits
        }
        let throughGuard = volley(40, guarded: true)
        check("katana: and so do real bullets from someone shooting at them", throughGuard >= 2 && throughGuard <= 22, "\(throughGuard) of 40 hit")
        step(0.1)
        let offGuard = volley(10, guarded: false)
        check("katana: off guard every one hits", offGuard == 10, "\(offGuard) of 10")
        p.health = 100
        enemy.pos = float3(0, -60, 0)
        step(0.02) { _ in
            var c = UserCmd()
            c.katanaGuard = true
            c.fire = true
            return c
        }
        check("katana: a cut drops the guard till it ends", p.katana.strike != nil && !p.katana.guarding)
        step(1)

        // Put away on Q.
        step(0.02, press { $0.katana = true })
        step(Katana.drawTime + 0.05)
        check("katana: Q again puts it away", !p.katana.drawn && p.katana.drawT == 0)
        // A click while it is still coming out isn't lost: it cuts as soon as it is out.
        step(0.02, press { $0.katana = true })
        step(0.1)
        step(0.02, fire)
        let early = p.katana.strike
        step(Katana.drawTime - 0.1)
        check("katana: a click as it comes out cuts as soon as it is out", early == nil && p.katana.strike == .down,
              "\(String(describing: early)), then \(String(describing: p.katana.strike))")
        step(1)
        step(0.02, press { $0.katana = true })
        step(Katana.drawTime + 0.05)

        // The suit's own shield: four bars, full; a blow takes shield before health; once it is gone health takes it;
        // nothing comes back for 10 s unhurt, then the armor fills by itself, a bar a second, and health doesn't.
        reset()
        p.armor = 0
        p.suitGuns = SuitGuns()
        let full = p.suitGuns.shield == Suit.shieldMax && Suit.shieldBars == 4
        let sidearm = WeaponDef.def(.pistol)
        g.applyDamage(p, from: enemy, weapon: sidearm, zone: 1, distance: 5, dir: float3(0, 0, 1))
        check("suit shield: four bars, full, and a bullet takes shield, not health", full && p.health == 100 && p.suitGuns.shield < Suit.shieldMax,
              String(format: "health %.0f, shield %.0f", p.health, p.suitGuns.shield))
        var blows = 0
        while p.suitGuns.shield > 0 && blows < 20 {
            g.applyDamage(p, from: enemy, weapon: sidearm, zone: 1, distance: 5, dir: float3(0, 0, 1))
            blows += 1
        }
        g.applyDamage(p, from: enemy, weapon: sidearm, zone: 1, distance: 5, dir: float3(0, 0, 1))
        let hurt = p.health
        check("suit shield: once it is gone, health takes it", p.suitGuns.shield == 0 && hurt < 100 && p.alive, String(format: "health %.0f", hurt))
        step(9)
        check("suit armor: nothing comes back for 10 s", p.suitGuns.shield == 0 && p.health == hurt, String(format: "shield %.0f", p.suitGuns.shield))
        let charged = p.suitGuns.battery
        step(2.6)
        let half = p.suitGuns.shield
        step(2.6)   // (four bars take 4 s; a little over, so a frame either way doesn't matter)
        check("suit armor: then its four bars come back by themselves, a bar a second, and health doesn't", half > 25 && half < 75
              && p.suitGuns.shield == Suit.shieldMax && p.health == hurt, String(format: "%.0f after 1.6 s, then %.0f; health %.0f", half, p.suitGuns.shield, p.health))
        check("suit armor: coming back runs the battery down", abs((charged - p.suitGuns.battery) - Suit.shieldBatteryCost) < 0.001,
              String(format: "%.3f of it", charged - p.suitGuns.battery))
        p.suitGuns.shield = 30
        p.suitGuns.battery = 0
        p.suitGuns.shieldWait = 0
        step(2)
        check("suit armor: flat, it doesn't come back", p.suitGuns.shield == 30, String(format: "shield %.0f", p.suitGuns.shield))
        p.suitGuns.battery = 1
        p.health = 100
    }
}
