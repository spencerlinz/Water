import Foundation
import simd

// Taking an enemy's mech from them with the anti-mech suit. Grappled onto its hull (`SuitMovement.swift`), Use starts
// it: a fight, both sides hitting Use as fast as they can. Each press of the suit's pulls the bar their way, each of
// the pilot's throws it back, and it starts where the size of the mech puts it: PHASM or SYLVARA all but theirs
// already, the ANVIL or GABRIEL a long way off. Won, the pilot is thrown out and the mech is whoever took it's, to keep.
// Lost (or out of time short of the middle), they are flung off. Nobody can do anything else meanwhile: the mech's
// guns are locked and it only staggers about, and the suit has both hands full. A mech standing empty fights nobody.
//
// Anyone on foot can do it too, without the suit. A mech standing empty, from anywhere on it (beside a leg will do): Use
// starts it, and alone it is theirs in a second of hitting Use; but someone else on foot, from another squad, can press
// against them, and whoever hits it faster has it. A mech with an enemy in it, only from its upper body, above its hips:
// off a roof, or jumping onto it from one. Meanwhile they are up on top of it at its hatch, and can do nothing else
// until they are in or thrown off.

extension Mech {
    /// Seconds it can go on for, and the least time between two presses that count.
    static let contestTime: Float = 10
    static let mashGap: Float = 0.07
    /// The wait for the grapple after being shaken off.
    static let contestThrown: Float = 7
    /// A pilot thrown out of their mech by someone taking it waits this long before they can climb into one, or try to
    /// take it back.
    static let kickedOutWait: Float = 5

    /// Where a fight for it starts (1 won), and what each press is worth to the suit and to the pilot.
    var contestOdds: (start: Float, attack: Float, defend: Float) {
        switch kind {
        case .phasm, .sylvara, .raijin: return (0.6, 0.06, 0.022)
        case .standard: return (0.45, 0.045, 0.042)
        case .anvil: return (0.35, 0.04, 0.048)
        case .cleric, .seeker: return (0.35, 0.038, 0.05)
        }
    }
    /// How hard that is, said to whoever is about to try.
    var contestSaid: String {
        switch kind {
        case .phasm, .sylvara, .raijin: return "EASY"
        case .standard: return "EVEN"
        case .anvil, .cleric, .seeker: return "HARD"
        }
    }
}

extension Game {
    /// The enemy mech whose hull they hang on in the suit, that they could take or are taking.
    func canCommandeer(_ s: Soldier) -> Mech? {
        guard s.kit.suit, s.alive, !s.kit.downed, s.mechID == nil, s.motion.hook == .holding, s.motion.hookRide > 0,
              let m = hookedMech(s), m.landed, !m.wrecked, !m.inRift, m.squad != s.squad, m.contestBy == nil || m.contestBy == s.id else { return nil }
        return m
    }

    /// How close to a manned mech's hull, above its hips, someone on foot has to be to fight for it: past the radius of
    /// its legs, which its body overhangs.
    static let hullReach: Float = 2.5

    /// Whether a mech can be fought for at all now: standing, whole, here, its pilot's mind at home.
    func boardable(_ m: Mech) -> Bool {
        m.landed && !m.wrecked && !m.inRift && m.away == nil && !m.hopping && royale?.killstreak == nil
    }

    /// On foot, the mech they could fight for from where they are, or are fighting for: one standing empty, from anywhere
    /// on it; one with an enemy in it, from above its hips against its hull; one someone else is already taking while it
    /// stands empty, to fight them for it.
    func hatchInReach(_ s: Soldier) -> Mech? {
        guard mode == .royale, s.alive, !s.kit.downed, !s.kit.aboard, s.mechID == nil, !s.captive else { return nil }
        if let id = s.boarding { return mech(id) }
        // (In the suit on a hull, it is `canCommandeer`'s.)
        guard s.motion.hook == .none, s.boardCool <= 0 else { return nil }
        var best: Mech?, bestD = Float.greatestFiniteMagnitude
        for m in mechs where boardable(m) {
            let flat = length(float2(m.pos.x - s.pos.x, m.pos.z - s.pos.z))
            guard flat < m.spec.reach + 1, s.pos.y > m.pos.y - 2.5, s.pos.y < m.pos.y + m.spec.height + 2 else { continue }
            if let by = m.contestBy {
                guard m.pilot == nil, m.contestRival == nil, by != s.id, soldier(by)?.squad != s.squad else { continue }
            } else if m.pilot != nil {
                // (In Downpour a jump at its hull is enough, with the legs it gives: `Downpour.swift`.)
                let leapt = downpourLegs(s) && !s.onGround && s.pos.y > m.pos.y + Downpour.leapOn
                guard m.squad != s.squad, s.eye.y >= m.pos.y + m.spec.hipHeight || leapt, flat < m.spec.radius + Game.hullReach else { continue }
            }
            if flat < bestD {
                best = m
                bestD = flat
            }
        }
        return best
    }

    /// What Use is for on foot beside a mech, if it is a fight for it: not one of their own squad's standing empty and
    /// free, which they simply climb into (`mechToBoard`).
    func hatchToFight(_ s: Soldier) -> Mech? {
        guard let m = hatchInReach(s) else { return nil }
        return s.boarding != nil || mechToBoard(s) == nil ? m : nil
    }

    /// Whether Use, for them now, is for this: taking a mech, or fighting someone off theirs.
    func mashes(_ s: Soldier) -> Bool {
        if s.kit.suit && s.motion.hook != .none { return canCommandeer(s) != nil }
        if let m = mech(piloting: s) { return m.contestBy != nil && m.pilot == s.id }
        return hatchToFight(s) != nil
    }

    /// Each command of someone not in a mech: the suit on a hull (`commandeerStep`), or on foot by one, Use starting a
    /// fight for it, joining one, or pressing in one, with their hands full meanwhile and holding on where they are. On
    /// the host, and on a client, where the host's word of it only keeps their guns and feet still.
    func boardStep(_ s: Soldier, _ cmd: inout UserCmd) {
        if s.kit.suit && s.motion.hook != .none {
            commandeerStep(s, &cmd)
            return
        }
        let pressed = cmd.use && !s.mashHeld
        s.mashHeld = cmd.use
        guard let m = hatchToFight(s) else { return }
        // (A client's own copy is what is sent to the host: the press stays in it.)
        if role != .client { cmd.use = false }
        if role != .client && pressed {
            if m.contestBy == nil {
                beginContest(s, m)
            } else if m.contestBy != s.id && m.contestRival != s.id {
                joinContest(s, m)
            } else if isHuman(s) {
                // (A bot's presses in it are its own: `updateContests`.)
                mash(m, attacker: m.contestBy == s.id)
            }
        }
        guard s.boarding != nil else { return }
        cmd.fire = false
        cmd.firePressed = false
        cmd.scopeToggle = false
        cmd.katana = false
        cmd.katanaGuard = false
        cmd.reload = false
        cmd.grapple = false
        cmd.forward = 0
        cmd.strafe = 0
        cmd.jump = false
        cmd.crouch = false
        cmd.sprint = false
        cmd.grenade = false
    }

    /// The suit's side of it, each command: Use starts it, then each press pulls; their hands are full. On the host, and on
    /// a client, where the host's word of it (`Mech.contestBy`) only keeps their guns quiet.
    func commandeerStep(_ s: Soldier, _ cmd: inout UserCmd) {
        guard let m = canCommandeer(s) else {
            s.mashHeld = cmd.use
            return
        }
        let pressed = cmd.use && !s.mashHeld
        s.mashHeld = cmd.use
        // (A client's own copy is what is sent to the host: the press stays in it.)
        if role != .client { cmd.use = false }
        if role != .client && pressed {
            if m.contestBy == nil { beginContest(s, m) } else { mash(m, attacker: true) }
        }
        guard m.contestBy == s.id else { return }
        cmd.fire = false
        cmd.firePressed = false
        cmd.scopeToggle = false
        cmd.katana = false
        cmd.katanaGuard = false
        cmd.reload = false
        cmd.grapple = false
    }

    private func beginContest(_ s: Soldier, _ m: Mech) {
        // A SYLVARA whose pilot's mind is away: it comes back, to fight for her.
        if m.mindIn != nil { endMindControl(m) }
        m.contestBy = s.id
        m.contestRival = nil
        m.contest = m.pilot == nil ? 0.5 : m.contestOdds.start
        m.contestLeft = Mech.contestTime
        m.mashT = (0.2, 0.4)
        if s.motion.hook == .none { holdOn(s, m) }
        quietForContest(m)
        onSound?(.mechKneel(m.shownPos + float3(0, m.spec.hipHeight, 0), kind: m.kind, rising: false, own: m.pilot == player?.id))
    }

    /// Someone else on foot, fighting whoever is taking it for one standing empty: as its pilot would, but to win it. On
    /// the host.
    private func joinContest(_ s: Soldier, _ m: Mech) {
        m.contestRival = s.id
        m.mashT.defend = 0.2
        // Time enough for the two of them to have it out.
        m.contestLeft = Swift.max(m.contestLeft, 5)
        holdOn(s, m)
        onSound?(.mechKneel(m.shownPos + float3(0, m.spec.hipHeight, 0), kind: m.kind, rising: false, own: s === player))
    }

    /// Up on top of it, over the hatch, while they fight for it: whoever is taking it on the left of it, whoever fights
    /// them for it on the right, and stuck there until they are in it or thrown off. (They are simply put there: one day,
    /// a climb.) On the host, and on a client for itself, where the same place comes out.
    func holdOn(_ s: Soldier, _ m: Mech) {
        let right = float3(cos(m.yaw), 0, -sin(m.yaw)), fwd = float3(-sin(m.yaw), 0, -cos(m.yaw))
        let hatch = cockpit(of: m, pose(of: m)) - m.pos
        let side: Float = m.contestRival == s.id ? 0.8 : -0.8
        s.boarding = m.id
        let x = dot(hatch, right) + side, z = dot(hatch, fwd) - 0.4
        // Standing on its hull as drawn there: straight down onto its shape from above it.
        let above = m.pos + right * x + fwd * z + float3(0, m.spec.height + 4, 0)
        let top = mechHit(m, origin: above, dir: float3(0, -1, 0), maxT: m.spec.height + 4).map { above.y - $0 - m.pos.y } ?? m.spec.height
        s.boardAt = float3(x, top + 0.02, z)
        keepHoldingOn(s)
    }

    /// Each step, after they have moved: kept where they hold on, going wherever it goes.
    func keepHoldingOn(_ s: Soldier) {
        guard let id = s.boarding else { return }
        guard let m = mech(id), s.alive else {
            s.boarding = nil
            return
        }
        let right = float3(cos(m.yaw), 0, -sin(m.yaw)), fwd = float3(-sin(m.yaw), 0, -cos(m.yaw))
        s.pos = m.pos + right * s.boardAt.x + fwd * s.boardAt.z + float3(0, s.boardAt.y, 0)
        s.vel = .zero
        s.onGround = true
    }

    private func quietForContest(_ m: Mech) {
        m.firing = false
        m.chargeT = 0
        m.ultraT = 0
        m.round = .standard
        m.salvoLeft = 0
        m.guardUp = false
        m.swingT = 0
    }

    /// One press, if it isn't too soon after the last. On the host. Against whoever is taking it: its pilot, or for one
    /// standing empty, whoever else is fighting for it, their presses worth as much as the other's.
    func mash(_ m: Mech, attacker: Bool) {
        guard m.contestBy != nil else { return }
        let odds = m.contestOdds
        let empty = m.pilot == nil
        if attacker {
            guard m.mashT.attack <= 0 else { return }
            m.mashT.attack = Mech.mashGap
            m.contest += empty ? 0.07 : odds.attack
        } else {
            guard m.mashT.defend <= 0 else { return }
            m.mashT.defend = Mech.mashGap
            m.contest -= empty ? 0.07 : odds.defend
            // It bucks.
            if !empty { m.noteHit(900) }
        }
    }

    /// Whether they are still at it: in the suit, on its hull; on foot, holding on to it.
    private func fighting(_ s: Soldier, _ m: Mech) -> Bool {
        guard boardable(m) else { return false }
        if s.boarding == nil { return canCommandeer(s) === m }
        return s.boarding == m.id && s.alive && !s.kit.downed && s.mechID == nil
    }

    /// Each step, on the host: the fights going on, bots hitting Use in them, and bots starting them.
    func updateContests(dt: Float) {
        for m in mechs where m.contestBy != nil {
            var rival = m.contestRival.flatMap(soldier)
            if let o = rival, !fighting(o, m) {
                letGoOf(o)
                m.contestRival = nil
                rival = nil
            }
            guard let s = m.contestBy.flatMap(soldier), fighting(s, m) else {
                if let s = m.contestBy.flatMap(soldier) { letGoOf(s) }
                m.contestBy = nil
                // Gone, or given up: whoever was fighting them for it has it.
                if let rival {
                    m.contestBy = rival.id
                    m.contestRival = nil
                    commandeer(rival, m)
                }
                continue
            }
            m.contestLeft -= dt
            m.mashT.attack -= dt
            m.mashT.defend -= dt
            if !isHuman(s), m.mashT.attack <= -0.1 {
                mash(m, attacker: true)
                m.mashT.attack = randf(0.06, 0.16)
            }
            if let p = m.pilot.flatMap(soldier) ?? rival, !isHuman(p), m.mashT.defend <= -0.1 {
                mash(m, attacker: false)
                m.mashT.defend = randf(0.04, 0.14)
            }
            m.contestSpark -= dt
            if m.contestSpark <= 0, let at = hookPoint(s) ?? (s.boarding != nil ? s.pos + float3(0, 1.3, 0) : nil) {
                m.contestSpark = 0.16
                meleeSparks(at: at, dir: normalize(s.pos - m.pos + float3(0, 1, 0)), size: 0.5)
                if let o = rival { meleeSparks(at: o.pos + float3(0, 1.3, 0), dir: normalize(o.pos - m.pos + float3(0, 1, 0)), size: 0.5) }
            }
            if m.contest >= 1 || m.contestLeft <= 0 && m.contest >= 0.5 {
                commandeer(s, m)
            } else if m.contest <= 0 || m.contestLeft <= 0 {
                if let rival { commandeer(rival, m) } else { shakeOff(s, m) }
            }
        }
        // Anyone holding on to one they are no longer fighting for lets go; and the wait after being thrown off.
        for s in soldiers where s.boarding != nil || s.boardCool > 0 {
            s.boardCool = Swift.max(0, s.boardCool - dt)
            if let id = s.boarding, let m = mech(id), m.contestBy == s.id || m.contestRival == s.id { continue }
            s.boarding = nil
        }
        for s in soldiers where s.alive && s.mechID == nil && !isHuman(s) {
            // In the suit, on an enemy's hull.
            if s.kit.suit && s.motion.hookRide > 0.3 {
                if let m = canCommandeer(s), m.contestBy == nil { beginContest(s, m) }
                continue
            }
            // On foot, by an enemy's mech: taking it, or fighting whoever is.
            guard s.boarding == nil, let m = hatchToFight(s) else { continue }
            if m.contestBy != nil {
                joinContest(s, m)
            } else if m.squad != s.squad {
                beginContest(s, m)
            }
        }
    }

    /// Lets go of whatever they held on to: the grapple, or their hands.
    private func letGoOf(_ s: Soldier) {
        if s.motion.hook != .none { letGo(s) }
        s.boarding = nil
    }

    /// Won: the pilot out, and the mech theirs (whoever else fought for it off it). On the host.
    private func commandeer(_ s: Soldier, _ m: Mech) {
        let other = (m.contestBy == s.id ? m.contestRival : m.contestBy).flatMap(soldier)
        m.contestBy = nil
        m.contestRival = nil
        let back = m.squad == s.squad && sylvaraHolding(m) == nil
        onNetEvent?(.commandeered(mech: UInt8(truncatingIfNeeded: m.id), by: UInt8(clamping: s.id), won: true, back: back))
        presentCommandeer(m, by: s, won: true, back: back)
        if let o = other, o !== s { throwOff(o, m) }
        // A mind in it is thrown out first: if it was one of their own squad's, taken from them, that is all there is to do.
        if let sylvara = sylvaraHolding(m) {
            endMindControl(sylvara)
            if m.squad == s.squad {
                letGoOf(s)
                return
            }
        }
        if let p = m.pilot.flatMap(soldier) {
            leaveMech(p, m, ejected: true)
            p.boardCool = Swift.max(p.boardCool, Mech.kickedOutWait)
        }
        letGoOf(s)
        // One of their own squad's, won back: still its owner's.
        let enemy = m.squad != s.squad
        if enemy {
            m.owner = s.id
            m.squad = s.squad
        }
        boardMech(s, m)
        // Already up on it: straight down into the seat (no hand to lift them), the visor shutting over them.
        m.embarkT = m.boardsByHand ? m.boardHijackAt : 0.4
        if enemy { pay(s, 1000 * (mechRoyale ? HexRules.wreckScale : 1), .kill) }
    }

    /// Lost: flung off it. On the host.
    private func shakeOff(_ s: Soldier, _ m: Mech) {
        m.contestBy = nil
        m.contestRival = nil
        onNetEvent?(.commandeered(mech: UInt8(truncatingIfNeeded: m.id), by: UInt8(clamping: s.id), won: false))
        presentCommandeer(m, by: s, won: false)
        throwOff(s, m)
    }

    /// Off it, the way it threw them: the suit far, with the grapple to wait for; on foot, pushed away, with a wait
    /// before they can try again.
    private func throwOff(_ s: Soldier, _ m: Mech) {
        var away = float3(s.pos.x - m.pos.x, 0, s.pos.z - m.pos.z)
        away = length(away) > 0.1 ? normalize(away) : float3(sin(m.yaw), 0, cos(m.yaw))
        let suit = s.motion.hook != .none
        letGoOf(s)
        s.boardCool = Mech.contestThrown
        if suit {
            s.motion.grappleCool = Mech.contestThrown
            s.vel = m.vel + away * 15 + float3(0, 8, 0)
        } else {
            s.vel = m.vel + away * 6 + float3(0, 4, 0)
        }
        s.onGround = false
    }

    /// How one ends, seen, heard and said, on every Mac.
    func presentCommandeer(_ m: Mech, by s: Soldier?, won: Bool, back: Bool = false) {
        let at = m.shownPos + float3(0, m.spec.hipHeight + m.spec.waist, 0)
        effects.addMeleeSparks(at: at, dir: float3(0, 1, 0), size: won ? 1.5 : 0.8)
        onSound?(.mechKneel(at, kind: m.kind, rising: won, own: false))
        // (Won back by its own squad, it has changed no hands.)
        guard won, !back, let s else { return }
        let theirs = m.pilot.flatMap(soldier).flatMap { $0 === s ? nil : $0 }
        killFeed.append(KillEntry(killer: s.name, killerTeam: s.team, victim: theirs.map { "\($0.name)'S \(m.spec.name)" } ?? "A \(m.spec.name)",
                                  victimTeam: theirs?.team ?? (s.team == .attackers ? .defenders : .attackers), weapon: "commandeered", headshot: false))
    }
}

extension HUD {
    /// Taking a mech, or having one taken: the bar between the two sides, and what to hit. By one they could fight for,
    /// how to start, or to fight whoever is taking it.
    func drawContest(_ ui: UIBatch, _ m: Mech) {
        guard let me = game.player else { return }
        let cx = ui.size.x * 0.5, y = ui.size.y * 0.62
        let orange = float4(1, 0.6, 0.2, 1), blue = float4(0.35, 0.75, 1, 1)
        let key = inputName(.use)
        let name = m.spec.name
        func who(_ id: Int?) -> String { id.flatMap(game.soldier)?.name.uppercased() ?? "SOMEONE" }
        let taking = m.contestBy == me.id, rival = m.contestRival == me.id, losing = m.pilot == me.id
        guard m.contestBy != nil && (taking || rival || losing) else {
            guard me.mechID == nil else { return }
            let text: String
            if let by = m.contestBy {
                text = "\(key)  FIGHT \(who(by)) FOR THE \(name)"
            } else if m.pilot == nil {
                text = m.squad == me.squad ? "\(key)  CLIMB INTO \(name)" : "\(key)  TAKE THE EMPTY \(name)"
            } else {
                text = "\(key)  COMMANDEER \(name)    \(m.contestSaid)"
            }
            let w = ui.measure(text, size: 22) + 44
            ui.rect(cx - w * 0.5, y, w, 40, dim)
            ui.rect(cx - w * 0.5, y, 4, 40, orange)
            ui.text(text, cx, y + 8, size: 22, color: orange, align: .center)
            return
        }
        let w: Float = 460
        ui.rect(cx - w * 0.5 - 18, y - 40, w + 36, 122, float4(0, 0, 0, 0.62))
        let title: String
        if losing {
            title = "THEY'RE TAKING YOUR \(name)"
        } else if rival {
            title = "FIGHTING \(who(m.contestBy)) FOR THE \(name)"
        } else if let other = m.contestRival {
            title = "\(who(other)) IS FIGHTING YOU FOR THE \(name)"
        } else {
            title = m.pilot == nil ? "CLIMBING INTO \(name)" : "COMMANDEERING \(name)"
        }
        ui.text(title, cx, y - 32, size: 20, color: losing ? float4(1, 0.4, 0.3, 1) : orange, align: .center)
        // Theirs from the left, what is coming for them from the right.
        let mine = saturate(taking ? m.contest : 1 - m.contest)
        ui.rect(cx - w * 0.5, y, w, 20, float4(1, 0.28, 0.2, 0.9))
        ui.rect(cx - w * 0.5, y, w * mine, 20, losing ? blue : orange)
        ui.rect(cx - w * 0.5 + w * mine - 2, y - 5, 4, 30, float4(1, 1, 1, 1))
        ui.rect(cx - 1, y, 2, 20, float4(0, 0, 0, 0.6))
        let beat = 0.5 + 0.5 * sin(pulse * 22)
        ui.text(losing ? "HIT \(key) TO SHAKE THEM OFF" : "HIT \(key) AS FAST AS YOU CAN", cx, y + 32, size: 24 + 3 * beat,
                color: float4(1, 1, 1, 0.6 + 0.4 * beat), align: .center)
    }
}

