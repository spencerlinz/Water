import Foundation
import simd

/// `--mech-zones-test`: frags against mechs, and where on a mech a hit lands, headless on Austin. The grenade setting
/// (`ControlSettings.grenadeImpact`) and its bit in a player's commands; a frag set to go off on contact that strikes a
/// mech square does `Mech.fragDirect` to it, and one on the ground goes off where it lands; a timed one bounces off a
/// mech's hull. A mech's weak, plain and tough parts (`Game.hitZone`), and GABRIEL's shield, up or down.
enum MechZonesTest {
    static func run() -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { failures += 1 }
        }
        func f(_ x: Float, _ n: Int = 0) -> String { String(format: "%.\(n)f", x) }
        let dt: Float = 1 / 60

        // MARK: the setting, and the network

        do {
            let old = try? JSONDecoder().decode(ControlSettings.self, from: Data("{\"keyboard\":{},\"pad\":{},\"padSensitivity\":1,\"aimAssistLevel\":2,\"invertY\":false}".utf8))
            check("settings saved before it load, with grenades on a timer", old != nil && old?.grenadeImpact == false)
            var c = ControlSettings()
            c.grenadeImpactOn = true
            let back = try? JSONDecoder().decode(ControlSettings.self, from: JSONEncoder().encode(c))
            check("ON CONTACT is kept", back?.grenadeImpact == true)
            var cmd = UserCmd()
            cmd.impactFuse = true
            cmd.grenade = true
            var w = ByteWriter(kind: .input)
            NetCommand(cmd, dt: dt, seq: 4).encode(&w)
            var r = ByteReader(w.data)
            _ = (r.u32(), r.u8(), r.u8())
            let got = UserCmd(NetCommand(&r))
            check("a player's setting goes with their commands to the host", got.impactFuse && got.grenade && !UserCmd(NetCommand(UserCmd(), dt: dt, seq: 5)).impactFuse)
        }

        // MARK: Austin

        let map = GameMap(id: .austin)
        let game = Game(map: map)
        let world = map.world
        simRandom.state = 7
        game.setupRoyale(player: CharacterRoster.fallback, players: 30, seed: 11)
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
        for (i, s) in fighters.enumerated() where s !== me { put(s, r.stations[0].pos + float3(Float(i % 8) * 3, 0, 500 + Float(i / 8) * 3)) }
        var field: (at: float3, yaw: Float)?
        for st in r.stations where field == nil {
            for ring in [Float(25), 45, 70, 100] where field == nil {
                for k in 0..<12 where field == nil {
                    let a = Float(k) * .pi / 6
                    let p = st.pos + float3(cos(a), 0, sin(a)) * ring
                    for j in 0..<8 where field == nil {
                        let yaw = Float(j) * .pi / 4
                        var ok = true
                        var d: Float = -6
                        while ok && d <= 40 {
                            let q = p + viewForward(yaw: yaw, pitch: 0) * d
                            ok = abs(game.mechGround(q + float3(0, 3, 0)) - game.mechGround(p + float3(0, 3, 0))) < 1 && !game.mechBlocked(q, .cleric)
                                && world.lineOfSight(p + float3(0, 1.6, 0), q + float3(0, 6, 0))
                            d += 3
                        }
                        if ok { field = (p, yaw) }
                    }
                }
            }
        }
        guard let field else {
            check("somewhere open", false)
            return false
        }
        let ahead = viewForward(yaw: field.yaw, pitch: 0)
        guard let foe = fighters.first(where: { $0.squad != me.squad }) else { return false }
        func ground(_ p: float3) -> float3 { float3(p.x, game.mechGround(float3(p.x, p.y + 3, p.z)), p.z) }
        func mech(_ kind: Mech.Kind, at p: float3, yaw: Float) -> Mech {
            game.mechs.removeAll()
            game.thrownGrenades.removeAll()
            game.mechSerial += 1
            let m = Mech(id: game.mechSerial, owner: foe.id, squad: foe.squad, at: ground(p), yaw: yaw, kind: kind)
            m.dropT = 0
            m.health = 90000
            game.mechs.append(m)
            foe.mechID = nil
            put(foe, field.at + ahead * 300)
            return m
        }
        func step(_ seconds: Float, _ cmd: UserCmd? = nil) {
            for _ in 0..<Swift.max(1, Int((seconds / dt).rounded())) { game.update(dt: dt, playerCmd: cmd ?? UserCmd(yaw: me.yaw, pitch: me.pitch)) }
        }
        /// The player throws a frag at `q`, on contact or on time: how much the mech lost, how long until it went off, and
        /// the nearest it came to the mech's middle.
        func throwFrag(at q: float3, impact: Bool, _ m: Mech?) -> (lost: Float, time: Float, last: float3) {
            put(me, field.at)
            me.yaw = field.yaw
            me.pitch = 0
            me.grenades = 2
            me.throwT = 0
            let before = m?.health ?? 0
            me.grenadeTarget = q
            var c = UserCmd(yaw: field.yaw, pitch: 0)
            c.grenade = true
            c.impactFuse = impact
            game.update(dt: dt, playerCmd: c)
            var t: Float = 0, thrown = false, last = float3()
            while t < 8 {
                var d = UserCmd(yaw: field.yaw, pitch: 0)
                d.impactFuse = impact
                game.update(dt: dt, playerCmd: d)
                t += dt
                if let g = game.thrownGrenades.first { thrown = true; last = g.pos }
                if thrown && game.thrownGrenades.isEmpty { break }
            }
            return ((before - (m?.health ?? 0)), t, last)
        }

        // MARK: frags against a mech

        do {
            let m = mech(.standard, at: field.at + ahead * 16, yaw: field.yaw + .pi)
            let chest = m.pos + float3(0, m.spec.hipHeight + m.spec.waist + 1, 0)
            let hit = throwFrag(at: chest, impact: true, m)
            check("a frag set to go off on contact, thrown square at a mech, does \(Int(Mech.fragDirect)) to it", abs(hit.lost - Mech.fragDirect) < 1 && hit.time < 2, "\(f(hit.lost)) in \(f(hit.time, 2)) s")
            let timed = throwFrag(at: chest, impact: false, m)
            check("a timed one bounces off its hull, back on the thrower's side, and goes off on its fuse, a blast's worth",
                  timed.lost > 0 && timed.lost <= Mech.fragVsMech + 1 && abs(timed.time - Game.throwTime - Game.grenadeFuse) < 0.1 && dot(timed.last - m.pos, ahead) < 0,
                  "\(f(timed.lost)) in \(f(timed.time, 2)) s, \(f(-dot(timed.last - m.pos, ahead), 1)) m short of it")
            let far = throwFrag(at: ground(field.at + ahead * 9 + float3(cos(field.yaw), 0, -sin(field.yaw)) * 6), impact: true, nil)
            check("on contact, thrown at the ground, it goes off where it lands, well before a fuse would", far.time < 1.5, "\(f(far.time, 2)) s")
        }

        // MARK: where a hit lands

        do {
            let m = mech(.standard, at: field.at + ahead * 30, yaw: field.yaw + .pi)
            let p = game.pose(of: m)
            let fwd = float3(-sin(m.yaw), 0, -cos(m.yaw))
            let torso = m.pos + float3(0, m.spec.hipHeight + m.spec.waist + 0.5 * Mech.size, 0)
            func took(at q: float3, from: float3) -> Float {
                let before = m.health
                game.damageMech(m, 100, by: me, at: q, from: from, zoned: true)
                return before - m.health
            }
            let cockpit = took(at: m.cockpit(p), from: m.cockpit(p) + fwd * 10)
            let front = took(at: torso + fwd * m.spec.radius, from: torso + fwd * 20)
            let back = took(at: torso - fwd * m.spec.radius, from: torso - fwd * 20)
            let shin = took(at: (p.knee[0] + p.ankle[0]) * 0.5, from: (p.knee[0] + p.ankle[0]) * 0.5 + fwd * 20)
            let blast = { () -> Float in
                let before = m.health
                game.damageMech(m, 100, by: me, at: (p.knee[0] + p.ankle[0]) * 0.5)
                return before - m.health
            }()
            check("its cockpit is weak", abs(cockpit - 150) < 0.5, f(cockpit))
            check("its back is weak", abs(back - 150) < 0.5, f(back))
            check("the front of its body is plain armour", abs(front - 100) < 0.5, f(front))
            check("its legs are tough", abs(shin - 50) < 0.5, f(shin))
            check("a blast isn't by where it was", abs(blast - 100) < 0.5, f(blast))
        }

        // MARK: GABRIEL's shield

        do {
            let m = mech(.cleric, at: field.at + ahead * 30, yaw: field.yaw + .pi)
            let fwd = float3(-sin(m.yaw), 0, -cos(m.yaw))
            for up in [true, false] {
                m.guardUp = up
                m.guardK = up ? 1 : 0
                let p = game.pose(of: m)
                let b = Mech.shieldBoxes[0]
                let on = p.shield.transformPoint((b.lo + b.hi) * 0.5 * Mech.size)
                let before = m.health
                game.damageMech(m, 100, by: me, at: on, from: on + fwd * 20, zoned: true)
                let lost = before - m.health
                check("GABRIEL's shield \(up ? "up" : "down") takes 90% off what strikes it", abs(lost - 10) < 0.5, f(lost, 1))
            }
        }

        print(failures == 0 ? "All mech zone checks passed" : "\(failures) mech zone check(s) FAILED")
        return failures == 0
    }
}
