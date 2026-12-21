import Foundation
import simd

// SYLVARA's MK-Ultra Shot, bought at a station (`Mech.Features.ultra`): one of her special rounds (`SylvaraRounds.swift`),
// loaded with the grenade's input. Fired on the ground, it puts her down on one knee for `ultraCharge`, then fires her
// pilot's mind along their aim. If it meets an enemy mech, they have it:
// they pilot it as their own (its guns, its armour, everything bought for it), on their own squad's side, so it is their
// squad's friend and its own squad's enemy for as long as it lasts. Its pilot rides along in it with nothing to do but
// watch, none the wiser: their headset shows them water instead (`HijackFeed`). Meanwhile SYLVARA kneels where she was left, empty and helpless; anyone can shoot her, and
// wrecking her ends it (and throws her pilot out). It ends as well when the time is up, when they let it go (Use), or
// when the mech it holds is wrecked: then they are back in her. Each mark holds longer and comes back sooner.

extension Mech {
    /// How long she kneels before it goes, how far it reaches, and the wait after one that met nothing.
    static let ultraCharge: Float = 1.2
    static let ultraRange: Float = 320
    static let ultraMiss: Float = 8
    /// How near a mech it has to pass to take it.
    static let ultraNear: Float = 1.6
    static let ultraName = "MK-ULTRA"
}

extension Game {
    // MARK: the shot

    /// Her pilot's grenade input, and the charge it starts. True while it runs. On the host.
    func ultraStep(_ s: Soldier, _ m: Mech, cmd: UserCmd, pose p: Mech.Pose, ready: Bool, dt: Float) -> Bool {
        if m.ultraT > 0 {
            m.ultraT += dt
            m.firing = false
            if m.ultraT >= Mech.ultraCharge {
                m.ultraT = 0
                fireUltra(s, m, p)
            }
            return true
        }
        // Loaded as a special round (`SylvaraRounds.swift`), and fired; not from a mech that is itself held by one.
        guard cmd.fire, m.round == .ultra, ready, m.has(.ultra), m.ultraCool <= 0, m.trance <= 0, m.chargeT <= 0, m.rocketCool <= 0, !m.aloft,
              m.pos.y <= mechGround(m.pos) + 0.3 else { return false }
        m.round = .standard
        m.ultraT = dt
        onSound?(.sniperCharge(m.gunMuzzle(p), own: s === player))
        return true
    }

    /// Where it would go: the mech it would take, and where it ends.
    func ultraTrace(_ m: Mech, _ p: Mech.Pose) -> (end: float3, hit: Mech?) {
        let from = m.gunMuzzle(p)
        let dir = normalize(mechAim(m) - from)
        var t = world.shotCast(origin: from, dir: dir, maxT: Mech.ultraRange)?.t ?? Mech.ultraRange
        // A cleric's bubble stops it.
        if let b = bubbleWall(from, dir, maxT: t, squad: m.squad) { t = b.t }
        var hit: Mech?
        if let (o, at) = mechInWay(from, dir, maxT: t, squad: m.squad) {
            (t, hit) = (at, o)
        } else {
            // Or one it all but touches.
            for o in mechs where o.landed && !o.wrecked && o.squad != m.squad {
                let c = o.shownPos + float3(0, o.spec.hipHeight, 0)
                let along = dot(c - from, dir)
                guard along > 4, along < t + 3 else { continue }
                let q = from + dir * Swift.min(along, t)
                guard blastDistance(o, q) < Mech.ultraNear, world.lineOfSight(from, c) else { continue }
                (t, hit) = (Swift.min(along, t), o)
                break
            }
        }
        // Not one already held, nor a SYLVARA whose own mind is away, nor one in a rift.
        if let o = hit, o.trance > 0 || o.inRift { hit = nil }
        return (from + dir * t, hit)
    }

    private func fireUltra(_ s: Soldier, _ m: Mech, _ p: Mech.Pose) {
        let from = m.gunMuzzle(p)
        let (end, hit) = ultraTrace(m, p)
        presentUltraShot(from: from, to: end, hit: hit != nil, own: s === player)
        onNetEvent?(.ultraShot(mech: UInt8(truncatingIfNeeded: m.id), from: from, to: end, took: hit.map { UInt8(truncatingIfNeeded: $0.id) } ?? 255))
        noiseEvents.append((from, s.team, 0))
        if let hit { beginMindControl(s, m, hit) } else { m.ultraCool = Mech.ultraMiss }
    }

    /// What it is seen and heard as, on every Mac.
    func presentUltraShot(from a: float3, to b: float3, hit: Bool, own: Bool) {
        effects.addMindBeam(from: a, to: b, hit: hit)
        onSound?(.sniperShot(a, own: own))
        if hit { onSound?(.vent(b)) }
        if own { shake = Swift.max(shake, 0.4) }
    }

    // MARK: holding a mech

    /// The SYLVARA whose pilot's mind is in this mech.
    func sylvaraHolding(_ m: Mech) -> Mech? { mechs.first { $0.mindIn == m.id } }

    /// Her pilot's mind goes into a mech. On the host.
    func beginMindControl(_ s: Soldier, _ sylvara: Mech, _ m: Mech) {
        m.contestBy = nil
        let theirs = m.pilot.flatMap(soldier)
        sylvara.pilot = nil
        sylvara.away = s.id
        sylvara.mindIn = m.id
        sylvara.firing = false
        sylvara.states.kneel = 1
        sylvara.trance = sylvara.ultraTime
        m.trance = sylvara.ultraTime
        m.ownSquad = m.squad
        m.squad = s.squad
        m.captive = theirs?.id
        theirs?.captive = true
        theirs?.scoped = false
        m.pilot = s.id
        m.embarkT = Swift.max(0, 1 - 0.35 / m.spec.embarkTime)
        m.useHeld = true
        quiet(m)
        s.mechID = m.id
        s.scoped = false
        if let theirs {
            killFeed.append(KillEntry(killer: s.name, killerTeam: s.team, victim: theirs.name, victimTeam: theirs.team, weapon: Mech.ultraName, headshot: false))
        }
    }

    /// Whatever it was in the middle of doing for one pilot, it doesn't go on doing for another.
    private func quiet(_ m: Mech) {
        m.firing = false
        m.chargeT = 0
        m.ultraT = 0
        m.salvoLeft = 0
        m.guardUp = false
        m.jabNext = false
        m.phasm.aiming = false
    }

    /// The mind comes back: the mech it held goes to its own side and pilot, and SYLVARA's pilot is back in her, getting
    /// up. On the host.
    func endMindControl(_ sylvara: Mech) {
        let mind = sylvara.away.flatMap(soldier)
        let held = mech(sylvara.mindIn)
        sylvara.mindIn = nil
        sylvara.away = nil
        sylvara.trance = 0
        sylvara.ultraCool = sylvara.ultraRest
        if let held { letMechGo(held) }
        if let mind {
            mind.mechID = nil
            if mind.alive {
                let yaw = sylvara.yaw
                boardMech(mind, sylvara)
                sylvara.yaw = yaw
                mind.pos = cockpit(of: sylvara, pose(of: sylvara)) - float3(0, Body.standEye, 0)
                mind.vel = .zero
                // Up off her knee quicker than climbing in would take: straight back in the seat, her cab shutting.
                sylvara.embarkT = sylvara.boardsByHand ? 1 - 0.55 / sylvara.spec.embarkTime : 0.4
            }
        }
    }

    /// A mech that was held is its own again.
    private func letMechGo(_ m: Mech) {
        m.trance = 0
        m.squad = m.ownSquad ?? m.squad
        m.ownSquad = nil
        if let p = m.pilot.flatMap(soldier), p.mechID == m.id { p.mechID = nil }
        m.pilot = nil
        quiet(m)
        m.contestBy = nil
        if let c = m.captive.flatMap(soldier) {
            c.captive = false
            if c.alive && c.mechID == m.id {
                m.pilot = c.id
                m.useHeld = true
            }
        }
        m.captive = nil
    }

    /// Each step, on the host: the time running out, and whatever else ends it.
    func updateMindControl(dt: Float) {
        for m in mechs where m.mindIn != nil {
            m.trance -= dt
            let held = mech(m.mindIn), mind = m.away.flatMap(soldier)
            guard m.trance > 0, let held, !held.wrecked, let mind, mind.alive, mind.mechID == held.id, held.pilot == mind.id else {
                endMindControl(m)
                continue
            }
            held.trance = m.trance
        }
        for m in mechs where m.trance > 0 && m.pilot != nil && m.ownSquad != nil {
            // The SYLVARA gone some other way (the end of a round, a hex's bomb).
            if sylvaraHolding(m) == nil { letMechGo(m) }
            if let c = m.captive.flatMap(soldier), !c.alive || c.mechID != m.id {
                c.captive = false
                m.captive = nil
            }
        }
    }

    /// The one whose mech it is, while someone else's mind has it: they ride in it, helpless, none the wiser. Their
    /// headset shows them water (`HUD.drawHijackedFeed`), and nothing they press does anything, not even getting out:
    /// it is over when SYLVARA's time is up, when she lets go, or when one of the two is wrecked. On the host.
    func captiveRide(_ s: Soldier, _ m: Mech, cmd: UserCmd) {
        let p = pose(of: m)
        s.pos = cockpit(of: m, p) - float3(0, Body.standEye, 0)
        s.vel = m.vel
        s.onGround = true
        s.scoped = false
        // Held through it, Use doesn't climb out the moment it ends.
        s.useWasHeld = cmd.use
    }

    /// An enemy's SYLVARA left kneeling, in a mech's sight, for a bot with nobody else to shoot.
    func entranced(near m: Mech, against s: Soldier) -> Mech? {
        mechs.first { o in
            o.away != nil && o.squad != s.squad && !o.wrecked && length(o.pos - m.pos) < 220
                && world.lineOfSight(cockpit(of: m, pose(of: m)), o.shownPos + float3(0, o.spec.hipHeight * 0.8, 0))
        }
    }
}

extension Effects {
    static let mindColor = float4(5, 1.2, 8, 0)

    /// The MK-Ultra Shot: a violet beam, coils of light winding along it, and where it took a mech, a burst of it.
    func addMindBeam(from a: float3, to b: float3, hit: Bool) {
        addBeam(from: a, to: b, mind: true)
        addLight(a, color: float3(10, 3, 16), radius: 20, life: 0.3)
        addLight(b, color: float3(12, 3, 20), radius: hit ? 26 : 10, life: hit ? 0.7 : 0.25)
        let d = b - a, l = Swift.max(length(d), 0.1)
        let dir = d / l
        let u = normalize(cross(dir, abs(dir.y) > 0.9 ? float3(1, 0, 0) : float3(0, 1, 0))), w = cross(dir, u)
        let n = Int(Swift.min(160, l * 2))
        for k in 0..<n {
            let f = Float(k) / Float(Swift.max(n, 1))
            for side in [Float(0), Float.pi] {
                let turn = f * l * 0.9 + side
                let out = u * cos(turn) + w * sin(turn)
                add(Particle(pos: a + d * f + out * 0.5, vel: out * 0.8, life: 0.35 + 0.4 * f, maxLife: 0.8,
                             size: 0.11, growth: 0.1, color: Effects.mindColor * 0.6, gravity: 0, drag: 1))
            }
        }
        guard hit else { return }
        for _ in 0..<90 {
            let v = normalize(float3(randf(-1, 1), randf(-1, 1), randf(-1, 1)) + float3(0, 0.01, 0))
            add(Particle(pos: b + v * randf(0, 1), vel: v * randf(2, 12), life: randf(0.4, 1.2), maxLife: 1.2,
                         size: randf(0.08, 0.22), growth: 0.1, color: Effects.mindColor * randf(0.4, 1), gravity: -1, drag: 2))
        }
    }
}

extension Presenter {
    /// What shows a mind at work: the mech it holds wrapped in slow violet rings with a crown of them over its head, the
    /// SYLVARA it left wreathed the same, dimmer; and one about to, gathering it.
    func addMindGlow(_ f: RenderFrame, _ m: Mech, right: float3, up: float3) {
        let charge = m.ultraT > 0 ? saturate(m.ultraT / Mech.ultraCharge) : 0
        guard m.trance > 0 || charge > 0 else { return }
        let t = f.time
        let top = m.shownPos + float3(0, m.spec.height * (m.away != nil ? 0.72 : 1), 0)
        let middle = m.shownPos + float3(0, m.spec.height * 0.5, 0)
        func spark(_ p: float3, _ size: Float, _ k: Float) {
            addFlash(to: &f.particles, at: p, size: size, right: right, up: up, color: Effects.mindColor * k)
        }
        if charge > 0 {
            // Drawn in from all round to the muzzle.
            let at = m.gunMuzzle(game.pose(of: m))
            for k in 0..<26 {
                let a = Float(k) * 2.4 + t * 2, r = (1 - fmod(Float(k) * 0.137 + t * 1.3, 1)) * 5 * (1.2 - charge)
                spark(at + float3(cos(a), sin(a * 1.7) * 0.8, sin(a)) * r, 0.16, 0.3 + 0.5 * charge)
            }
            spark(at, 0.3 + charge * 0.8, 0.6 + charge)
            f.lights.append(DynamicLight(position: at, radius: 12, color: float3(5, 1.2, 8) * charge))
            return
        }
        let held = m.pilot != nil
        let dim: Float = held ? 1 : 0.6
        let r = m.spec.radius * 0.9
        for ring in 0..<3 {
            let h = fmod(Float(ring) / 3 + t * 0.12, 1)
            let fade = sin(h * .pi) * dim
            for k in 0..<20 {
                let a = Float(k) / 20 * 2 * .pi + t * (ring % 2 == 0 ? 1.1 : -1.1)
                let p = m.shownPos + float3(cos(a) * r, h * m.spec.height, sin(a) * r)
                spark(p, 0.16, 0.45 * fade)
            }
        }
        for k in 0..<12 {
            let a = Float(k) / 12 * 2 * .pi - t * 2.4
            spark(top + float3(cos(a) * 1.5, 0.8 + sin(t * 3 + Float(k)) * 0.2, sin(a) * 1.5), 0.2, 0.8 * dim)
        }
        f.lights.append(DynamicLight(position: held ? top : middle, radius: 16, color: float3(4, 1, 7) * dim))
    }
}

extension HUD {
    /// SYLVARA's mind has this player's mech, and with it their headset: what they see is her feed (`HijackFeed`), not
    /// the mech's. They are told nothing; the HUD carries on as ever over it, and they can do nothing, say nothing to
    /// their squad and hear none of it (`GameView.hijacked`, `NetHost.relayVoice`, `Game.addPing`, `Game.addChat`).
    var hijacked: Bool {
        guard let p = game.player, p.alive, p.captive, let m = game.mech(piloting: p) else { return false }
        return m.captive == p.id
    }

    /// The feed, over the whole screen and under everything else on it: cut to fill it, never stretched. Black until
    /// its first frame.
    func drawHijackedFeed(_ ui: UIBatch) {
        let W = ui.size.x, H = ui.size.y
        ui.rect(0, 0, W, H, float4(0, 0, 0, 1))
        guard let t = feed else { return }
        let picture = Float(t.width) / Float(Swift.max(t.height, 1)), screen = W / H
        // The part of the picture shown: all of its height on a wider picture, all of its width on a taller one.
        var u = float2(0, 1), v = float2(0, 1)
        if picture > screen {
            let keep = screen / picture
            u = float2(0.5 - keep * 0.5, 0.5 + keep * 0.5)
        } else {
            let keep = picture / screen
            v = float2(0.5 - keep * 0.5, 0.5 + keep * 0.5)
        }
        let a = (at: float2(0, 0), uv: float2(u.x, v.x)), b = (at: float2(W, 0), uv: float2(u.y, v.x))
        let c = (at: float2(W, H), uv: float2(u.y, v.y)), d = (at: float2(0, H), uv: float2(u.x, v.y))
        ui.image(t, triangles: [a, b, c, a, c, d], displayColours: true)
    }

    /// In a mech that is someone else's mind's: how long is left, and how their own is doing. Its own pilot is shown
    /// nothing of it (`drawHijackedFeed`).
    func drawMindControl(_ ui: UIBatch, _ m: Mech) {
        guard m.trance > 0, let me = game.player, m.captive != me.id else { return }
        let W = ui.size.x, H = ui.size.y
        let violet = float4(0.8, 0.45, 1, 1)
        // The edges of the view, violet.
        let pulse = 0.5 + 0.5 * sin(self.pulse * 4)
        for k in 0..<5 {
            let w: Float = 14, a = (0.16 - 0.03 * Float(k)) * (0.7 + 0.3 * pulse), o = Float(k) * w
            let c = float4(0.45, 0.1, 0.75, a)
            ui.rect(o, 0, w, H, c)
            ui.rect(W - o - w, 0, w, H, c)
            ui.rect(0, o, W, w, c)
            ui.rect(0, H - o - w, W, w, c)
        }
        // Clear of the compass's bearing over it.
        let cx = W * 0.5, y: Float = H * 0.15
        let left = String(format: "%.1f", m.trance)
        guard m.pilot == me.id else { return }
        ui.text("MK-ULTRA:  CONTROLLING \(m.spec.name)   \(left) s", cx, y, size: 26, color: violet, align: .center)
        // What is left of SYLVARA, kneeling where they left her.
        if let mine = game.mechs.first(where: { $0.away == me.id }) {
            let w: Float = 260, f = saturate(mine.health / Swift.max(mine.maxHealth, 1))
            let low = f < 0.5
            ui.text("SYLVARA", cx - w * 0.5, y + 34, size: 13, color: float4(1, 1, 1, 0.8))
            ui.text("\(Int(mine.health.rounded(.up)))", cx + w * 0.5, y + 34, size: 13, color: low ? float4(1, 0.4, 0.3, 1) : float4(1, 1, 1, 0.8), align: .right)
            ui.rect(cx - w * 0.5, y + 54, w, 8, float4(1, 1, 1, 0.15))
            ui.rect(cx - w * 0.5, y + 54, w * f, 8, low ? float4(1, 0.35, 0.25, 1) : violet)
            ui.text("\(inputName(.drop)) LET GO", cx, y + 68, size: 13, color: float4(1, 1, 1, 0.55), align: .center)
        }
    }
}
