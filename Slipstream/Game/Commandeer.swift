import Foundation
import simd

// Taking an enemy's mech from them with the anti-mech suit. Grappled onto its hull (`SuitMovement.swift`), Use starts
// it: a fight, both sides hitting Use as fast as they can. Each press of the suit's pulls the bar their way, each of
// the pilot's throws it back, and it starts where the size of the mech puts it: PHASM or SYLVARA all but theirs
// already, the ANVIL or GABRIEL a long way off. Won, the pilot is thrown out and the mech is whoever took it's, to keep.
// Lost (or out of time short of the middle), they are flung off. Nobody can do anything else meanwhile: the mech's
// guns are locked and it only staggers about, and the suit has both hands full. A mech standing empty fights nobody.

extension Mech {
    /// Seconds it can go on for, and the least time between two presses that count.
    static let contestTime: Float = 10
    static let mashGap: Float = 0.07
    /// The wait for the grapple after being shaken off.
    static let contestThrown: Float = 7

    /// Where a fight for it starts (1 won), and what each press is worth to the suit and to the pilot.
    var contestOdds: (start: Float, attack: Float, defend: Float) {
        switch kind {
        case .phasm, .sylvara: return (0.6, 0.06, 0.022)
        case .standard: return (0.45, 0.045, 0.042)
        case .anvil: return (0.35, 0.04, 0.048)
        case .cleric: return (0.35, 0.038, 0.05)
        }
    }
    /// How hard that is, said to whoever is about to try.
    var contestSaid: String {
        switch kind {
        case .phasm, .sylvara: return "EASY"
        case .standard: return "EVEN"
        case .anvil, .cleric: return "HARD"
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

    /// Whether Use, for them now, is for this: taking a mech, or fighting someone off theirs.
    func mashes(_ s: Soldier) -> Bool {
        if s.kit.suit { return canCommandeer(s) != nil }
        guard let m = mech(piloting: s) else { return false }
        return m.contestBy != nil && m.pilot == s.id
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
        m.contest = m.pilot == nil ? 0.5 : m.contestOdds.start
        m.contestLeft = Mech.contestTime
        m.mashT = (0.2, 0.4)
        quietForContest(m)
        onSound?(.mechKneel(m.shownPos + float3(0, m.spec.hipHeight, 0), kind: m.kind, rising: false, own: m.pilot == player?.id))
    }

    private func quietForContest(_ m: Mech) {
        m.firing = false
        m.chargeT = 0
        m.ultraT = 0
        m.salvoLeft = 0
        m.guardUp = false
        m.swingT = 0
    }

    /// One press, if it isn't too soon after the last. On the host.
    func mash(_ m: Mech, attacker: Bool) {
        guard m.contestBy != nil else { return }
        let odds = m.contestOdds
        if attacker {
            guard m.mashT.attack <= 0 else { return }
            m.mashT.attack = Mech.mashGap
            m.contest += m.pilot == nil ? 0.07 : odds.attack
        } else {
            guard m.mashT.defend <= 0 else { return }
            m.mashT.defend = Mech.mashGap
            m.contest -= odds.defend
            // It bucks.
            m.noteHit(900)
        }
    }

    /// Each step, on the host: the fights going on, bots hitting Use in them, and bots in the suit starting them.
    func updateContests(dt: Float) {
        for m in mechs where m.contestBy != nil {
            guard let s = m.contestBy.flatMap(soldier), canCommandeer(s) === m else {
                m.contestBy = nil
                continue
            }
            m.contestLeft -= dt
            m.mashT.attack -= dt
            m.mashT.defend -= dt
            if !isHuman(s), m.mashT.attack <= -0.1 {
                mash(m, attacker: true)
                m.mashT.attack = randf(0.06, 0.16)
            }
            if let p = m.pilot.flatMap(soldier), !isHuman(p), m.mashT.defend <= -0.1 {
                mash(m, attacker: false)
                m.mashT.defend = randf(0.04, 0.14)
            }
            m.contestSpark -= dt
            if m.contestSpark <= 0, let at = hookPoint(s) {
                m.contestSpark = 0.16
                meleeSparks(at: at, dir: normalize(s.pos - m.pos + float3(0, 1, 0)), size: 0.5)
            }
            if m.contest >= 1 || m.contestLeft <= 0 && m.contest >= 0.5 {
                commandeer(s, m)
            } else if m.contest <= 0 || m.contestLeft <= 0 {
                shakeOff(s, m)
            }
        }
        for s in soldiers where s.kit.suit && s.alive && !isHuman(s) && s.motion.hookRide > 0.3 {
            if let m = canCommandeer(s), m.contestBy == nil { beginContest(s, m) }
        }
    }

    /// Won: the pilot out, and the mech theirs. On the host.
    private func commandeer(_ s: Soldier, _ m: Mech) {
        m.contestBy = nil
        onNetEvent?(.commandeered(mech: UInt8(truncatingIfNeeded: m.id), by: UInt8(clamping: s.id), won: true))
        presentCommandeer(m, by: s, won: true)
        // A mind in it is thrown out first: if it was one of their own squad's, taken from them, that is all there is to do.
        if let sylvara = sylvaraHolding(m) {
            endMindControl(sylvara)
            if m.squad == s.squad {
                letGo(s)
                return
            }
        }
        if let p = m.pilot.flatMap(soldier) { leaveMech(p, m, ejected: true) }
        letGo(s)
        m.owner = s.id
        m.squad = s.squad
        boardMech(s, m)
        m.embarkT = 0.4
        pay(s, 1000 * (mechRoyale ? HexRules.wreckScale : 1), .kill)
    }

    /// Lost: flung off it. On the host.
    private func shakeOff(_ s: Soldier, _ m: Mech) {
        m.contestBy = nil
        onNetEvent?(.commandeered(mech: UInt8(truncatingIfNeeded: m.id), by: UInt8(clamping: s.id), won: false))
        presentCommandeer(m, by: s, won: false)
        var away = float3(s.pos.x - m.pos.x, 0, s.pos.z - m.pos.z)
        away = length(away) > 0.1 ? normalize(away) : float3(sin(m.yaw), 0, cos(m.yaw))
        letGo(s)
        s.motion.grappleCool = Mech.contestThrown
        s.vel = m.vel + away * 15 + float3(0, 8, 0)
        s.onGround = false
    }

    /// How one ends, seen, heard and said, on every Mac.
    func presentCommandeer(_ m: Mech, by s: Soldier?, won: Bool) {
        let at = m.shownPos + float3(0, m.spec.hipHeight + m.spec.waist, 0)
        effects.addMeleeSparks(at: at, dir: float3(0, 1, 0), size: won ? 1.5 : 0.8)
        onSound?(.mechKneel(at, kind: m.kind, rising: won, own: false))
        guard won, let s else { return }
        let theirs = m.pilot.flatMap(soldier).flatMap { $0 === s ? nil : $0 }
        killFeed.append(KillEntry(killer: s.name, killerTeam: s.team, victim: theirs.map { "\($0.name)'S \(m.spec.name)" } ?? "A \(m.spec.name)",
                                  victimTeam: theirs?.team ?? (s.team == .attackers ? .defenders : .attackers), weapon: "commandeered", headshot: false))
    }
}

extension HUD {
    /// Taking a mech, or having one taken: the bar between the two sides, and what to hit. Hanging on one they could
    /// take, how to start.
    func drawContest(_ ui: UIBatch, _ m: Mech) {
        guard let me = game.player else { return }
        let cx = ui.size.x * 0.5, y = ui.size.y * 0.62
        let orange = float4(1, 0.6, 0.2, 1), blue = float4(0.35, 0.75, 1, 1)
        let key = inputName(.use)
        guard m.contestBy != nil else {
            guard me.mechID == nil else { return }
            let text = "\(key)  COMMANDEER \(m.spec.name)    \(m.pilot == nil ? "EMPTY" : m.contestSaid)"
            let w = ui.measure(text, size: 22) + 44
            ui.rect(cx - w * 0.5, y, w, 40, dim)
            ui.rect(cx - w * 0.5, y, 4, 40, orange)
            ui.text(text, cx, y + 8, size: 22, color: orange, align: .center)
            return
        }
        let taking = m.contestBy == me.id, losing = m.pilot == me.id
        guard taking || losing else { return }
        let w: Float = 460
        ui.rect(cx - w * 0.5 - 18, y - 40, w + 36, 122, float4(0, 0, 0, 0.62))
        ui.text(taking ? "COMMANDEERING \(m.spec.name)" : "THEY'RE TAKING YOUR \(m.spec.name)", cx, y - 32, size: 20,
                color: taking ? orange : float4(1, 0.4, 0.3, 1), align: .center)
        // Theirs from the left, what is coming for them from the right.
        let mine = saturate(taking ? m.contest : 1 - m.contest)
        ui.rect(cx - w * 0.5, y, w, 20, float4(1, 0.28, 0.2, 0.9))
        ui.rect(cx - w * 0.5, y, w * mine, 20, taking ? orange : blue)
        ui.rect(cx - w * 0.5 + w * mine - 2, y - 5, 4, 30, float4(1, 1, 1, 1))
        ui.rect(cx - 1, y, 2, 20, float4(0, 0, 0, 0.6))
        let beat = 0.5 + 0.5 * sin(pulse * 22)
        ui.text(taking ? "HIT \(key) AS FAST AS YOU CAN" : "HIT \(key) TO SHAKE THEM OFF", cx, y + 32, size: 24 + 3 * beat,
                color: float4(1, 1, 1, 0.6 + 0.4 * beat), align: .center)
    }
}
