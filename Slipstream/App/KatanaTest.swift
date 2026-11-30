import Foundation
import simd

/// Part of `--suit-test`: the anti-mech suit's katana (`Katana.swift`), on the Proving Ground. Its key and cut cross the
/// network; Q draws it and the guns stop; a click (the trigger down, held as long as a mouse button is) is one cut; the ground combo runs down, across, spin, and starts again after a pause; a
/// press during a cut is kept for when it ends; in the air two cuts and then none until they land, the second driving
/// them down; a cut takes 75 from someone in front, the spin catches someone behind, and one cuts a mech.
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

        // Drawn on Q; the guns stop.
        step(0.05, press { $0.katana = true })
        let drawing = p.katana.drawn && p.katana.drawT > 0
        step(Katana.drawTime)
        check("katana: Q draws it", drawing && p.katana.drawn && p.katana.drawT == 0)
        // The trigger held down, as a mouse button is for a few frames or a long while: one cut, however long it is held.
        let mag = p.suitGuns.uziMag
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
        check("katana: and the uzi doesn't fire while it is out", p.suitGuns.uziMag == mag, "\(mag - p.suitGuns.uziMag) rounds")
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
        step(0.02, fire)
        let first = p.katana.strike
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
        step(2)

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
        g.mechs.removeAll { $0 === mech }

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
    }
}
