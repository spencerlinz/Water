import Foundation
import simd

/// What a mech last made heard, so each frame's sounds follow on from the last (`MechSounds.swift`): the footfall last
/// heard and the stride then, and the state a client hears switch on (a dash, a roll, venting, a stroke, its pilot).
struct MechHeard {
    var stride: Float = 0
    var step: Int?
    var dashes: Float = -1
    var rollT: Float = 0
    var venting: Float = 0
    var ventAt: Float = -9
    var swingT: Float = 0
    var aloft = false
    var fall: Float = 0
    var mine: Bool?
    /// Its pilot's cockpit (`mechAmbience`): where it faced last frame, and how fast it has been turning (radians a second).
    var yaw: Float?
    var turn: Float = 0
}

/// Every frame, what keeps sounding while it lasts (`AudioSystem.setMechAmbience`): the player's own cockpit, and
/// SYLVARA's jets.
struct MechAmbience {
    /// The mech the player pilots: what it is and where (its hull, for telling a sound on it), how far powered up
    /// (climbing in, 0 to 1), how fast it goes and turns, how far its cannon is spun up, and whether its armour is low.
    struct Cockpit {
        var kind: Mech.Kind
        var pos: float3
        var radius: Float
        var height: Float
        var power: Float
        var speed: Float
        var turn: Float
        var spin: Float
        var low: Bool
    }
    /// A SYLVARA in the air: where, whether it is the player's, how hard its jets push (0 gliding, 1 lifting), its fuel
    /// (0 to 1) and its speed through the air.
    struct Jet {
        var id: Int
        var pos: float3
        var own: Bool
        var thrust: Float
        var fuel: Float
        var airspeed: Float
    }
    var cockpit: Cockpit?
    var jets: [Jet] = []
}

extension Mech {
    /// Where in its stride a foot strikes the ground, past each multiple of π (radians): foot 0 at even multiples, foot
    /// 1 at odd ones. Set to the gait's own.
    static let strikeOffset: Float = footfallPhase
}

extension Game {
    func pilotedByPlayer(_ m: Mech) -> Bool {
        guard let me = player, let p = m.pilot else { return false }
        return p == me.id
    }

    /// A mech's feet coming down: each time its stride passes a foot's strike, that foot is heard (`GameSound.mechStep`),
    /// as hard as it is going. Each frame, on the host (`updateMechs`) and on a client (`clientStepMechs`);
    /// `strideBefore` is its stride as last heard (`MechHeard.stride`). Not while its stride only settles under it
    /// standing, in the air, coming down from the sky, or played on again.
    func mechFootfalls(_ m: Mech, strideBefore: Float) {
        // The stride as its feet keep it (`Mech.footStride`: limping, the good foot comes down early).
        let stride = m.footStride
        m.heard.stride = stride
        let k = Int(((stride - Mech.strikeOffset) / .pi).rounded(.down))
        let was = m.heard.step ?? Int(((strideBefore - Mech.strikeOffset) / .pi).rounded(.down))
        // Each foot once: a stride eased back a little by the host's word and on again isn't heard twice, and one put
        // somewhere else entirely (a new mech, the stride wrapped round) starts afresh.
        guard abs(k - was) <= 3 else {
            m.heard.step = k
            return
        }
        guard k > was else { return }
        m.heard.step = k
        guard !replayingPrediction, m.landed, m.speed > 0.6, !m.aloft, m.pos.y <= mechGround(m.pos) + 0.3 else { return }
        // A RAIJIN in the void walks without a sound, for all but its pilot.
        if m.inVoid && m.pilot != player?.id { return }
        let foot = ((k % 2) + 2) % 2
        let ankle = pose(of: m).ankle[foot]
        let at = float3(ankle.x, mechGround(float3(ankle.x, m.pos.y, ankle.z)), ankle.z)
        // Walking about three quarters as hard as running; a dash harder still.
        let strength = simd_clamp(0.45 + 0.55 * m.speed / m.spec.runSpeed, 0.45, 1.2)
        onSound?(.mechStep(at, kind: m.kind, foot: foot, strength: strength, own: pilotedByPlayer(m)))
        effects.addStep(at: at, size: 0.55 * m.spec.radius / Mech.radius, strength: strength)
    }

    /// Coming down hard onto the ground (off a ledge, out of the sky with its fuel spent), heard as hard as it fell:
    /// from `moveMech`, with how fast it was falling as the step began. SYLVARA's touchdown is heard where its knees
    /// give (`noteLanding`).
    func mechTouchdown(_ m: Mech, fall: Float) {
        guard !replayingPrediction, !m.isSylvara, fall < -6, m.vel.y >= 0, m.pos.y <= mechGround(m.pos) + 0.05 else { return }
        onSound?(.mechLand(m.pos, kind: m.kind, strength: simd_clamp((-fall - 4) / 18, 0.2, 1), own: pilotedByPlayer(m)))
    }

    /// On a client, each frame: what only the host raises, heard here as the state it sends switches on. Another's
    /// dash, SYLVARA lighting its jets, rolling and its jets cutting out spent, and coming down hard; and anyone's ANVIL
    /// venting, a stroke of the sword or a punch starting, and the player climbing in and out (all the host's to raise).
    func mechClientSounds(_ m: Mech, own: Bool) {
        var h = m.heard
        defer { m.heard = h }
        let mine = pilotedByPlayer(m)
        let top = m.shownPos + float3(0, Mech.size * 2, 0)
        if !own && m.landed {
            if !m.isSylvara && h.dashes >= 0 && m.dashes < h.dashes - 0.5 { onSound?(.mechDash(top, own: mine)) }
            if m.isSylvara {
                if (m.aloft && !h.aloft) || (m.rollT > 0 && h.rollT <= 0) { onSound?(.sylvaraJet(top, own: mine, burst: true)) }
                if h.aloft && !m.aloft && m.fuel < 0.02 { onSound?(.vent(m.shownPos + float3(0, m.spec.hipHeight + m.spec.waist, 0))) }
            } else if h.fall < -6 && m.vel.y > -1 {
                onSound?(.mechLand(m.shownPos, kind: m.kind, strength: simd_clamp((-h.fall - 4) / 18, 0.2, 1), own: mine))
            }
        }
        if m.isAnvil && m.venting > 0.3 && h.venting <= 0 && time - h.ventAt > 1.5 {
            onSound?(.vent(m.shownPos + float3(0, m.spec.hipHeight + m.spec.waist, 0)))
            h.ventAt = time
        }
        if m.swingT > 0 && h.swingT <= 0 { onSound?(.mechSwing(m.shownPos + float3(0, m.spec.hipHeight, 0), own: mine)) }
        if let was = h.mine, was != mine, m.landed {
            onSound?(mine ? .mechBoard(m.kind) : .mechLeave(m.kind))
        }
        h.mine = mine
        h.dashes = m.dashes
        h.rollT = m.rollT
        h.aloft = m.aloft
        h.fall = m.vel.y
        h.venting = m.venting
        h.swingT = m.swingT
    }

    /// Each frame, for `AudioSystem.setMechAmbience`: the player's own cockpit (its reactor, servos, cannon and armour
    /// alarm), and every SYLVARA in the air (its jets, and the wind past it gliding).
    func mechAmbience(dt: Float) -> MechAmbience {
        var a = MechAmbience()
        if let me = player, me.alive, let m = mech(piloting: me), m.landed {
            var turn: Float = 0
            if let y = m.heard.yaw, dt > 0 { turn = abs(wrapAngle(m.yaw - y)) / dt }
            m.heard.yaw = m.yaw
            m.heard.turn += (Swift.min(turn, 8) - m.heard.turn) * Swift.min(1, dt * 12)
            a.cockpit = MechAmbience.Cockpit(kind: m.kind, pos: m.shownPos, radius: m.spec.radius, height: m.spec.height,
                                             power: m.embarkT, speed: m.speed, turn: m.heard.turn,
                                             spin: m.isAnvil || m.isSylvara ? 0 : m.spin, low: m.health < m.maxHealth * 0.35)
        }
        for m in mechs where m.isSylvara && m.landed && m.aloft {
            a.jets.append(MechAmbience.Jet(id: m.id, pos: m.shownPos + float3(0, m.spec.hipHeight, 0), own: pilotedByPlayer(m),
                                           thrust: m.thrust ? 1 : 0, fuel: m.fuel, airspeed: length(m.vel)))
        }
        return a
    }
}
