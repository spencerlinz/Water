import Foundation
import simd

// The combat knife: everyone's own weapon, and all they have until they find or buy a gun. A soldier starts with nothing
// else (in a team match each round they start dead or new, in a royale from the drop), and the P9 is bought ($200) or
// found like any other gun; a territory class still comes with its guns. With no gun the knife is held ready in the off
// hand, the other up on guard, and the trigger cuts (held, it keeps cutting).
//
// With a gun, it is a quick melee on its own key (V), from whatever is in hand. The off hand lets go of the gun, takes
// the knife and cuts across in front; a second press cuts back the other way; then the knife goes away and the hand
// goes back to the gun. The gun stays in the right hand, dipped out of the way, and a reload under way waits for it
// (it carries on where it was). Sights that were up come back up afterwards.
//
// What it does, and why:
// - A slash from the front takes 20 in a team match and 30 in a battle royale (a third of the 60 and 90 it once did,
//   which made it too strong), through armour and shields by the same rules as a bullet: in a team match 85% of it
//   gets through Kevlar (a rifle round's is 55-60%: a blade is meant to be up close and personal), in a royale the
//   shield soaks it first. Against full health and armour that is six slashes in a team match (6 x 17 = 102) and six in
//   a royale (6 x 30 = 180 against 100 health and a 75 shield), a cut about every quarter of a second.
// - From behind (within 60 degrees of straight behind them), twice that: 40 in a team match, 60 in a royale.
// - Someone knocked down (royale) is finished by one cut, whatever they have left.
// - A mech, or anyone in the anti-mech suit, it can't cut: the blade glances off with a clang and sparks.
// - Reach is 2 m from the eye to the body, over a sweep of about 70 degrees across and a little up and down. Someone in
//   a narrow cone (15 degrees) up to 3.2 m away, on the ground, is lunged at: a dash of a tenth of a second, up to 1.4 m,
//   that closes to about arm's length as the blade comes through.
// - It can't cut through walls: the sweep stops at whatever it meets first, and scrapes it.
// - A knife kill pays $1500 in a team match (a pistol or rifle kill pays $300); in a royale or a territory match the
//   same as any other kill.
//
// Not while piloting a mech (its own sword is on the same key), skydiving, on a zipline, mantling, climbing, swimming,
// knocked down, mid-throw, or in the anti-mech suit: both of the suit's hands are full with its two guns, and its
// weapon code (`Suit.swift`) runs in place of the hands' altogether, so there is no free hand to bring a knife into.
// The suit's own answer up close is its katana.

enum Knife {
    /// What the kill feed and the cards call it. The HUD draws a knife there instead of the word.
    static let name = "KNIFE"
    static let model = "combat_knife"
    static let slashDamage: Float = 20
    static let royaleSlashDamage: Float = 30
    /// From behind, this many times a slash.
    static let backstabScale: Float = 2
    static let armorPen: Float = 0.85
    static let killReward = 1500
    /// From the eye to the body.
    static let reach: Float = 2.0
    static let lungeRange: Float = 3.2
    static let lungeCos: Float = cos(15 * Float.pi / 180)
    /// The dash toward someone lunged at: this long, no faster than this, to stop this far short of them; and what is
    /// left of it after.
    static let lungeTime: Float = 0.1
    static let lungeSpeed: Float = 14
    static let lungeStop: Float = 1.2
    static let lungeCarry: Float = 2.5
    /// Behind someone: within 60 degrees of straight behind them.
    static let backCos: Float = 0.5
    /// The sweep's rays: across the view, and up and down a little.
    static let fanYaw: [Float] = [0, -0.15, 0.15, -0.3, 0.3, -0.45, 0.45, -0.6, 0.6]
    static let fanPitch: [Float] = [0, -0.28, 0.2]

    // The slash, in seconds. Fresh, the hand leaves the gun and comes up with the knife (`drawTime`); chained on from the
    // slash before, it goes straight into the next wind-up (`chainedWind`). Then the sweep, the blade meeting whatever it
    // meets `strikeU` of the way through it; the follow-through held a moment, which is when a second press carries on
    // into the next slash; then the knife goes away and the hand back to the gun.
    static let drawTime: Float = 0.08
    /// How long the knife takes to come up from the hip into the hand, taken in hand from a gun (or at the start).
    static let drawShown: Float = 0.32
    static let chainedWind: Float = 0.04
    static let sweepTime: Float = 0.12
    static let strikeU: Float = 0.42
    static let holdTime: Float = 0.07
    static let stowTime: Float = 0.22

    /// How far a bot with only the knife will run at someone with a gun.
    static let botRushRange: Float = 16
}

/// One slash: where it has got to, and what comes after it.
struct MeleeState: Equatable {
    /// Seconds into the slash under way; 0 for none.
    var t: Float = 0
    /// Cutting back the other way: the second of a pair.
    var backhand = false
    /// Carried on from the slash before, the knife already in hand.
    var chained = false
    /// Whether this slash's blade has come through yet.
    var struck = false
    /// A press during this slash: the next follows on.
    var queued = false
    /// The sights were up when the knife came out: they go back up when it has gone.
    var rescope = false
    /// The game's clock when it was last moved on. A slash nothing has moved on for a while is dropped.
    var stepped: Float = 0
    /// The lunge: which way, how fast, and for how much longer.
    var lungeDir = float3.zero
    var lungeSpeed: Float = 0
    var lungeLeft: Float = 0
    /// How much the lunge changed their speed since the client's prediction last took it, for it to replay
    /// (`UserCmd.lunge`).
    var lunge: float3?

    var active: Bool { t > 0 }
    var sweepStart: Float { chained ? Knife.chainedWind : Knife.drawTime }
    var strikeTime: Float { sweepStart + Knife.sweepTime * Knife.strikeU }
    var sweepEnd: Float { sweepStart + Knife.sweepTime }
    var chainTime: Float { sweepEnd + Knife.holdTime }
    var duration: Float { chainTime + Knife.stowTime }

    /// For the network: bit 0 backhand, bit 1 chained.
    var code: UInt8 { (backhand ? 1 : 0) | (chained ? 2 : 0) }
    init() {}
    init(code: UInt8) {
        backhand = code & 1 != 0
        chained = code & 2 != 0
    }
}

/// The knife's sounds: the cut through the air, and what it meets.
enum KnifeSound: UInt8 {
    case swing, flesh, metal, wall
}

extension Soldier {
    /// The knife is out: the off hand is busy with it.
    var knifeOut: Bool { melee.t > 0 }
    /// No gun of any kind: the knife is all they have.
    var knifeOnly: Bool { !hasPrimary && !hasSidearm && !hasLauncher }
    /// The knife is what is in their hand: taken in hand (1) or all there is, with nothing to throw in it, not in the suit.
    var knifeInHand: Bool { (knifeOnly || holdingKnife) && grenadeInHand == 0 && throwT <= 0 && !kit.suit && !chargeInHand }
}

extension Game {
    /// Whether the soldier can bring the knife out now.
    func canKnife(_ s: Soldier) -> Bool {
        guard s.alive, !s.kit.downed, !s.kit.aboard, !s.kit.suit, s.mechID == nil, s.throwT <= 0 else { return false }
        switch s.moveState {
        case .ground, .air, .slide: return !s.motion.climbing
        default: return false
        }
    }

    /// Runs the knife for one soldier. Returns true while their hands are busy with it. On a client this is the
    /// player's own prediction: how it looks and the push toward someone; the host decides what it cut.
    func meleeLogic(_ s: Soldier, cmd: UserCmd, dt: Float) -> Bool {
        // One that nothing has moved on for a second (they were reviving, healing, in a mech) is over.
        if s.melee.active && (!canKnife(s) || time - s.melee.stepped > 1) { endSlash(s) }
        if !s.melee.active {
            guard cmd.melee, canKnife(s) else { return false }
            startSlash(s, backhand: false, chained: false, rescope: s.scoped)
        } else if cmd.melee {
            s.melee.queued = true
        }
        // Asked for while the knife is out, the sights come up after it.
        if cmd.scopeToggle { s.melee.rescope.toggle() }
        stepSlash(s, dt: dt)
        return true
    }

    private func startSlash(_ s: Soldier, backhand: Bool, chained: Bool, rescope: Bool) {
        var m = MeleeState()
        m.backhand = backhand
        m.chained = chained
        m.rescope = rescope
        m.t = 1e-4
        m.stepped = time
        s.melee = m
        s.scoped = false
        s.triggerHeld = false
        if let (dir, speed, left) = lunge(s) {
            s.melee.lungeDir = dir
            s.melee.lungeSpeed = speed
            s.melee.lungeLeft = left
        }
        if !replayingPrediction { onSound?(.knife(.swing, s.eye - float3(0, 0.3, 0), own: s === player)) }
        onNetEvent?(.melee(soldier: UInt8(clamping: s.id), swing: m.code))
    }

    private func endSlash(_ s: Soldier) {
        if s.melee.rescope && s.alive { s.scoped = true }
        s.melee = MeleeState()
    }

    private func stepSlash(_ s: Soldier, dt: Float) {
        let before = s.melee.t
        s.melee.t += dt
        s.melee.stepped = time
        if s.melee.lungeLeft > 0 {
            // The lunge: their feet carry them at its speed until it runs out, then on at a walk.
            let was = s.vel
            s.melee.lungeLeft -= dt
            let speed = s.melee.lungeLeft > 0 ? s.melee.lungeSpeed : Swift.min(s.melee.lungeSpeed, Knife.lungeCarry)
            s.vel.x = s.melee.lungeDir.x * speed
            s.vel.z = s.melee.lungeDir.z * speed
            s.melee.lunge = (s.melee.lunge ?? .zero) + (s.vel - was)
        }
        let m = s.melee
        if !m.struck && m.t >= m.strikeTime {
            s.melee.struck = true
            if role != .client { strike(s) }
        }
        if m.queued && before < m.chainTime && m.t >= m.chainTime {
            startSlash(s, backhand: !m.backhand, chained: true, rescope: m.rescope)
            return
        }
        if m.t >= m.duration {
            let again = m.queued
            let rescope = m.rescope
            endSlash(s)
            // Pressed while the knife was going away: a fresh slash straight after.
            if again && canKnife(s) { startSlash(s, backhand: false, chained: false, rescope: rescope) }
        }
    }

    /// Clients move everyone else's slash on between the host's word of it, for how it looks.
    func stepOthersMelee(dt: Float) {
        for s in soldiers where s !== player && s.melee.active {
            s.melee.t += dt
            s.melee.stepped = time
            if !s.alive || s.melee.t >= s.melee.duration + 0.05 { s.melee = MeleeState() }
        }
    }

    /// Someone else's slash, as the host tells it.
    func showSlash(_ s: Soldier, code: UInt8) {
        var m = MeleeState(code: code)
        m.t = 1e-4
        m.stepped = time
        s.melee = m
        onSound?(.knife(.swing, s.eye - float3(0, 0.3, 0), own: false))
    }

    // MARK: the lunge

    /// The dash toward an enemy close in front, if there is one, on the ground: which way, how fast and for how long, to
    /// close to about arm's length as the blade comes through.
    private func lunge(_ s: Soldier) -> (float3, Float, Float)? {
        guard s.onGround || s.moveState == .slide else { return nil }
        let fwd = float2(-sin(s.yaw), -cos(s.yaw))
        var best: Soldier?
        var bestD = Knife.lungeRange
        for t in soldiers where t !== s && t.alive && isEnemy(t, s) && !t.kit.aboard && t.mechID == nil {
            let to = t.pos - s.pos
            let flat = float2(to.x, to.z)
            let d = length(flat)
            guard d < bestD, d > Knife.lungeStop + 0.05, abs(to.y) < 1.3, dot(flat / d, fwd) > Knife.lungeCos else { continue }
            guard world.lineOfSight(s.eye, t.chest) else { continue }
            best = t
            bestD = d
        }
        guard let t = best else { return nil }
        let to = t.pos - s.pos
        let dir = normalize(float3(to.x, 0, to.z))
        // Already coming at them faster (a sprint), they keep it.
        let along = Swift.max(0, dot(s.vel, dir))
        let speed = Swift.min(Knife.lungeSpeed, Swift.max((bestD - Knife.lungeStop) / Knife.lungeTime, along))
        return (dir, speed, Knife.lungeTime)
    }

    // MARK: the cut

    enum KnifeTarget {
        case soldier(Soldier, float3)
        case armour(float3, float3)
        case wall(float3, float3)
        case nothing
    }

    /// What the sweep meets first, ray by ray across it, nearest the middle first.
    func knifeTarget(_ s: Soldier) -> KnifeTarget {
        let origin = s.eye
        var bestSoldier: (Soldier, float3, Float)?
        var bestArmour: (float3, float3, Float)?
        var bestWall: (float3, float3, Float)?
        let near = soldiers.filter { t in
            t !== s && t.alive && isEnemy(t, s) && !t.kit.aboard && t.mechID == nil && length(t.pos - s.pos) < Knife.reach + 1.2
        }
        let nearMechs = mechs.filter { m in m.landed && m.squad != s.squad && length(m.pos - s.pos) < Knife.reach + 4 * Mech.size }
        for dp in Knife.fanPitch {
            for dy in Knife.fanYaw {
                let dir = viewForward(yaw: s.yaw + dy, pitch: simd_clamp(s.pitch + dp, -1.45, 1.45))
                let wall = world.shotCast(origin: origin, dir: dir, maxT: Knife.reach)
                var reach = wall?.t ?? Knife.reach
                let off: Float = abs(dy) * 0.6 + abs(dp) * 0.3
                var hitMech: Float?
                for m in nearMechs {
                    if let d = mechHit(m, origin: origin, dir: dir, maxT: reach) {
                        reach = d
                        hitMech = d
                    }
                }
                var hitSoldier: (Soldier, Float)?
                for t in near {
                    if let (d, _) = hitTest(t, origin: origin, dir: dir, maxT: reach) {
                        reach = d
                        hitSoldier = (t, d)
                    }
                }
                if let (t, d) = hitSoldier {
                    let score = d + off
                    if score < (bestSoldier?.2 ?? .greatestFiniteMagnitude) { bestSoldier = (t, origin + dir * d, score) }
                } else if let d = hitMech {
                    let score = d + off
                    if score < (bestArmour?.2 ?? .greatestFiniteMagnitude) { bestArmour = (origin + dir * d, -dir, score) }
                } else if let w = wall {
                    let score = w.t + off
                    if score < (bestWall?.2 ?? .greatestFiniteMagnitude) { bestWall = (w.position, w.normal, score) }
                }
            }
        }
        if let (t, p, _) = bestSoldier {
            // The suit is metal all over: the blade glances off it.
            if t.kit.suit { return .armour(p, normalize(s.eye - p)) }
            return .soldier(t, p)
        }
        if let (p, n, _) = bestArmour { return .armour(p, n) }
        if let (p, n, _) = bestWall { return .wall(p, n) }
        return .nothing
    }

    /// Whether `s` is behind `v`: within 60 degrees of straight behind them.
    func isBehind(_ s: Soldier, _ v: Soldier) -> Bool {
        let away = float2(s.pos.x - v.pos.x, s.pos.z - v.pos.z)
        let d = length(away)
        guard d > 0.05 else { return false }
        let facing = float2(-sin(v.yaw), -cos(v.yaw))
        return dot(away / d, facing) < -Knife.backCos
    }

    /// The blade comes through: on the host, what it cuts.
    private func strike(_ s: Soldier) {
        let way = viewForward(yaw: s.yaw, pitch: s.pitch)
        glassStruck(from: s.eye, dir: way, len: world.shotCast(origin: s.eye, dir: way, maxT: Knife.reach)?.t ?? Knife.reach)
        switch knifeTarget(s) {
        case let .soldier(v, p):
            knifeDamage(v, from: s, at: p)
        case let .armour(p, n):
            knifeEffect(at: p, dir: n, kind: .metal)
        case let .wall(p, n):
            knifeEffect(at: p, dir: n, kind: .wall)
        case .nothing:
            break
        }
    }

    /// Where the knife struck something, here and on everyone's screen.
    func knifeEffect(at p: float3, dir: float3, kind: KnifeSound) {
        if kind == .wall { bladeOnDoor(at: p, dir) }
        presentKnifeHit(at: p, dir: dir, kind: kind)
        onNetEvent?(.knifeHit(pos: p, dir: dir, kind: kind.rawValue))
    }

    /// Sparks, a puff, a scrape: what a knife strike looks and sounds like where it lands.
    func presentKnifeHit(at p: float3, dir: float3, kind: KnifeSound) {
        switch kind {
        case .flesh:
            effects.addHitSmoke(at: p, dir: dir, headshot: false)
            effects.addMeleeSparks(at: p, dir: dir, size: 0.16)
        case .metal, .wall:
            if kind == .metal { effects.addMeleeSparks(at: p, dir: dir, size: 0.35) }
            let n = length(dir) > 0.01 ? normalize(dir) : float3(0, 1, 0)
            for _ in 0..<(kind == .metal ? 12 : 5) {
                let v = n * randf(0.8, 3) + float3(randf(-2, 2), randf(-0.5, 2.5), randf(-2, 2))
                effects.add(Effects.Particle(pos: p + n * 0.02, vel: v, life: randf(0.08, 0.3), maxLife: 0.3, size: 0.014, growth: -0.02,
                                             color: float4(3.4, 2.3, 0.9, 0), gravity: 9, drag: 1.2))
            }
        case .swing:
            break
        }
        onSound?(.knife(kind, p, own: false))
    }

    /// A cut that reaches someone: the same rules as a bullet's for armour, shields, who is credited and who is told.
    func knifeDamage(_ v: Soldier, from s: Soldier, at p: float3) {
        let back = isBehind(s, v)
        let toward = normalize(p - s.eye)
        var dmg = (mode == .royale ? Knife.royaleSlashDamage : Knife.slashDamage) * (back ? Knife.backstabScale : 1)
        knifeEffect(at: p, dir: -toward, kind: .flesh)
        v.lastHitFrom = s.pos
        v.hurtFlash = 1
        onNetEvent?(.hurt(victim: UInt8(v.id), from: s.pos))
        onNetEvent?(.hitConfirm(shooter: UInt8(s.id), headshot: false))
        v.brain?.notifyHit(by: s)
        if s === player {
            hitMarker = 0.22
            hitMarkerHead = false
            onSound?(.hitConfirm(headshot: false))
        }
        if mode == .royale && v.kit.downed {
            // Finished: one cut, whatever they had left.
            hurtDowned(v, Swift.max(dmg, v.kit.bleed + 1), by: s, weapon: Knife.name, headshot: false, reward: Knife.killReward)
            return
        }
        var soaked: Float = 0
        do {
            let before = dmg
            dmg = suitAbsorb(v, dmg)
            soaked = before - dmg
        }
        if mode == .royale {
            let before = dmg
            dmg = royaleAbsorb(v, dmg)
            soaked += before - dmg
        } else if v.armor > 0 {
            let reduced = dmg * Knife.armorPen
            v.armor = Swift.max(0, v.armor - (dmg - reduced) * 0.5)
            dmg = reduced
        }
        if isEnemy(v, s) { s.credit(damage: soaked + Swift.min(dmg, Swift.max(v.health, 0))) }
        v.health -= dmg
        if v.health <= 0 { fall(v, by: s, weapon: Knife.name, headshot: false, reward: Knife.killReward) }
    }
}

// MARK: bots

extension BotBrain {
    /// Only the knife in hand: face them, run at them (flat out until close), and cut once in reach.
    func knifeRush(_ g: Game, _ t: Soldier, cmd: inout UserCmd, desiredMove: inout float2, dt: Float) {
        let to = t.chest - me.eye
        let d = Swift.max(length(to), 0.01)
        turn(toYaw: atan2(-to.x, -to.z), toPitch: asin(simd_clamp(to.y / d, -1, 1)), dt: dt, rate: aim.turnRate)
        let gap = float2(t.pos.x - me.pos.x, t.pos.z - me.pos.z)
        let flat = length(gap)
        // In sight and close: straight at them. Otherwise the way round.
        if flat <= Knife.lungeStop {
            desiredMove = .zero
        } else if hasLOS && flat < 12 {
            desiredMove = gap / flat
        } else {
            desiredMove = followPath(to: t.pos, game: g, dt: dt)
        }
        cmd.sprint = flat > 4
        cmd.fire = false
        cmd.firePressed = false
        _ = knifeChoice(g, t, cmd: &cmd, desiredMove: &desiredMove)
    }

    /// Up close, the knife when it is the better choice: someone within reach who is knocked down (one cut finishes
    /// them), the gun empty or being reloaded, a grenade in hand, or someone's back turned. Someone right in front gets
    /// the gun: at a third of what it once did the knife is no quicker than a loaded gun there. Sets the press and says
    /// whether it did.
    func knifeChoice(_ g: Game, _ t: Soldier, cmd: inout UserCmd, desiredMove: inout float2) -> Bool {
        guard g.canKnife(me), t.alive, t.mechID == nil, !t.kit.suit, !t.kit.aboard, reaction <= 0 else { return false }
        let to = t.pos - me.pos
        let flat = length(float2(to.x, to.z))
        guard abs(to.y) < 1.4 else { return false }
        let empty = me.mag[me.slot] == 0 || me.reloadT > 0
        let finish = t.kit.downed
        let behind = g.isBehind(me, t)
        guard finish || empty || behind || me.grenadeInHand != 0 else { return false }
        // Only within reach: further off the gun is quicker, and a bot that walked up to everyone it had knocked down
        // would change how a whole royale plays out.
        guard flat < Knife.reach + 0.2 else { return false }
        // Facing them: it aims at their chest already.
        let facing = dot(float2(-sin(me.yaw), -cos(me.yaw)), float2(to.x, to.z) / Swift.max(flat, 0.01))
        guard facing > 0.8 else { return false }
        // Pressed again while a slash is under way, the next follows it.
        cmd.melee = !me.knifeOut || me.melee.t > me.melee.strikeTime
        cmd.fire = false
        cmd.firePressed = false
        cmd.reload = false
        if finish { desiredMove = .zero }
        return true
    }
}
