import Foundation
import simd

// A mech bought at a station comes down out of the clouds to hang over the city, higher than its tallest tower, for
// everyone to see coming. It hangs in a bubble like GABRIEL's, hidden until something strikes it, that takes
// `skyShieldHealth` before it breaks. Then it is let go, with no bubble now, and falls freely all the way down. A real
// fall from that high would not reach 200 mph, so its drop rockets drive it down harder than gravity does, and it
// meets the street at `skyFallSpeed`, about 200 mph, in a crash of fire, dust and smoke that crushes whatever is under
// it (`skyCrashHarm`).
//
// Everyone near enough to see it, and in Downpour everyone, is told what is coming: "SYLVARA ENTERS THE BATTLEFIELD"
// on the screen and from the announcer (`noteSkyArrivals`).
//
// The host runs the drop. A client is told how high it hangs and what is left of its bubble (`MechNet.skyH`), and
// keeps its fall going between snapshots on the same clock (`dropT`).

extension Mech {
    /// Seconds coming down out of the clouds to where it hangs, from this far above it.
    static let skyArrive: Float = 2.2
    static let skyArriveFrom: Float = 280
    /// Seconds hanging there, in its bubble, before it is let go.
    static let skyHold: Float = 5
    /// How fast it is going as it hits the street: 200 mph.
    static let skyFallSpeed: Float = 89.4
    /// What its hidden bubble takes before it breaks, and it falls at once.
    static let skyShieldHealth: Float = 100_000
    /// How far over the tallest building it hangs.
    static let skyClearance: Float = 45

    /// Seconds it falls, from letting go to the street: a steady push all the way, so it hits at `skyFallSpeed`.
    var skyFallTime: Float { 2 * skyH / Mech.skyFallSpeed }
    /// From appearing in the clouds to the street.
    var skyTotal: Float { Mech.skyArrive + Mech.skyHold + skyFallTime }
    /// Coming down out of the clouds or hanging, in its bubble (whole or not, while there is any of it).
    var skyHeld: Bool { skyH > 0 && dropT > skyFallTime && skyShield > 0 }
    /// Let go and falling.
    var skyFalling: Bool { skyH > 0 && dropT > 0 && dropT <= skyFallTime }
    /// How fast it is falling now (metres a second, down).
    var skyFallSpeedNow: Float {
        guard skyFalling else { return 0 }
        return Mech.skyFallSpeed * (1 - dropT / skyFallTime)
    }

    /// How far over the ground it is: down out of the clouds, slowing to a stop where it hangs; there, bobbing a little on
    /// its rockets; let go, falling faster and faster to the street.
    var skyLift: Float {
        let fall = skyFallTime
        if dropT <= fall {
            let s = fall - dropT
            let a = Mech.skyFallSpeed * Mech.skyFallSpeed / (2 * skyH)
            return Swift.max(0, skyH - 0.5 * a * s * s)
        }
        if dropT <= fall + Mech.skyHold { return skyH + 0.6 * sin(dropT * 1.7) }
        let k = saturate((dropT - fall - Mech.skyHold) / Mech.skyArrive)
        return skyH + Mech.skyArriveFrom * k * k
    }
}

/// A mech coming down out of the sky that the player is told of (`Game.skyCallouts`).
struct SkyCallout {
    var mech: Int
    var kind: Mech.Kind
    var squad: Int
    var owner: Int
    /// The match's time as it was told.
    var at: Float
    /// Whose side it is on, as the player sees it.
    var enemy: Bool
}

extension Game {
    /// How long the screen's callout stays up.
    static let skyCalloutTime: Float = 6
    /// Outside Downpour, how near (across the ground) a mech must be coming down for the player to be told of it, unless
    /// it is their squad's.
    static let skyCalloutRange: Float = 420

    /// How high over the ground at `p` a bought mech hangs: clear of the tallest building on the map.
    func skyDropHeight(over p: float3) -> Float {
        if world.skyline == nil { world.skyline = world.tallest() }
        return Swift.max(80, (world.skyline ?? 120) + Mech.skyClearance - p.y)
    }

    /// A mech just bought: it starts in the clouds over where it will land, its bubble whole. On the host.
    func skyDrop(_ m: Mech) {
        m.skyH = skyDropHeight(over: m.pos)
        m.skyShield = Mech.skyShieldHealth
        m.dropT = m.skyTotal
    }

    /// How long till every mech on its way down is down (out of the sky or the old drop): what a test waits after a buy.
    var dropWait: Float { mechs.filter { !$0.landed }.map(\.dropT).max() ?? 0 }

    /// The middle of the bubble a mech hangs in, and how big it is: round all of it.
    func skyBubbleCenter(_ m: Mech) -> float3 { m.shownPos + float3(0, m.spec.height * 0.5, 0) }
    func skyBubbleRadius(_ m: Mech) -> Float { Swift.max(m.spec.height, m.spec.radius * 2) * 0.7 + 2.5 }

    /// Its hidden bubble takes a blow: it lights up where it was struck, and broken, it lets the mech go at once. What
    /// gets past it is nothing: a mech in the sky can't be hurt. On the host.
    @discardableResult
    func strikeSkyBubble(_ m: Mech, _ amount: Float, at p: float3) -> Float {
        m.skyShield = Swift.max(0, m.skyShield - amount)
        bubbleStruck(m, at: p)
        if m.skyShield <= 0 {
            let c = skyBubbleCenter(m)
            effects.addLight(c, color: float3(10, 6, 3), radius: 60, life: 0.7)
            onSound?(.clericBubble(c, up: false))
            // Let go now.
            m.dropT = Swift.min(m.dropT, m.skyFallTime)
        }
        return 0
    }

    /// Each step, on every Mac: smoke and fire off a mech falling, and the roar as it is let go.
    func skyStep(_ m: Mech, dt: Float) {
        guard m.skyH > 0, !m.landed else { return }
        let falling = m.skyFalling
        // Just let go: the roar of it coming down.
        if falling && !m.skyWasFalling { onSound?(.jetPass(m.shownPos)) }
        m.skyWasFalling = falling
        guard falling else { return }
        // A streak of smoke behind it as it falls, thicker the faster it goes; its drop rockets burning on its back.
        let speed = m.skyFallSpeedNow
        let top = m.shownPos + float3(0, m.spec.height, 0)
        let puffs = Int(2 + speed / 18)
        for _ in 0..<puffs {
            let at = top + float3(randf(-1, 1) * m.spec.radius, randf(0, 6), randf(-1, 1) * m.spec.radius)
            let grey = randf(0.08, 0.14)
            effects.add(Effects.Particle(pos: at, vel: float3(randf(-1, 1), -speed * 0.15, randf(-1, 1)), life: randf(2.5, 4.5), maxLife: 4.5,
                                 size: randf(1.5, 3) * Mech.size, growth: 1.6, color: float4(grey, grey * 0.94, grey * 0.88, 0.45),
                                 gravity: -0.2, drag: 1.2))
        }
        effects.add(Effects.Particle(pos: top, vel: float3(0, 6, 0), life: 0.2, maxLife: 0.2, size: 1.8 * Mech.size, growth: 1,
                             color: float4(6, 3, 0.9, 0), gravity: 0, drag: 2))
    }

    /// The crash as it hits the street, on every Mac: a fireball, a ring of dust thrown out across the ground, a column of
    /// smoke climbing off it, a boom and a shake felt a long way off.
    func skyCrashEffects(_ m: Mech, at p: float3) {
        let ground = p.y
        effects.addExplosion(at: p + float3(0, 0.5, 0), clears: 0.4)
        effects.addRocketBlast(at: p + float3(0, 1, 0), ground: ground)
        effects.addLandingDust(at: p, ground: ground, radius: m.spec.radius * 2.5, strength: 3)
        effects.addSkyCrashSmoke(at: p, ground: ground, radius: m.spec.radius)
        effects.addScorch(at: p + float3(0, 0.05, 0), normal: float3(0, 1, 0), size: m.spec.radius * 2.2)
        effects.addLight(p + float3(0, 4, 0), color: float3(60, 34, 12), radius: 70, life: 0.8)
        onSound?(.explosion(p))
        onSound?(.mechLand(p, kind: m.kind, strength: 1, own: false))
        onSound?(.buildingCollapse(p, size: 0.6))
        if let me = player, me.alive { shake = Swift.max(shake, saturate(1.4 - length(me.pos - p) / 90)) }
    }

    /// What its crash does, on the host: whoever is under it is crushed (in Downpour, not its own side); the blast throws
    /// down and hurts those of the other side near it.
    func skyCrashHarm(_ m: Mech) {
        guard role != .client else { return }
        let by = soldier(m.owner)
        let reach: Float = m.spec.radius + 8
        for s in soldiers where s.alive && !s.kit.aboard && s.mechID == nil {
            guard s !== by, by.map({ isEnemy($0, s) }) ?? true else { continue }
            let d = length(float2(s.pos.x - m.pos.x, s.pos.z - m.pos.z))
            guard d < reach, d >= m.spec.radius + 0.6, abs(s.pos.y - m.pos.y) < 6 else { continue }
            let harm = 90 * (1 - (d - m.spec.radius) / (reach - m.spec.radius))
            if let by {
                var dmg = harm
                hurtByMech(s, &dmg, by: by, weapon: "Mech drop", headshot: false, field: true)
            }
        }
    }

    /// Each step, on every Mac: every mech that has just appeared in the sky is told of, to the player, if it is near
    /// enough for them to see it come (in Downpour, any; elsewhere, any of their squad's, else within
    /// `skyCalloutRange`): on the screen, and by the announcer (`AnnouncerWatch`).
    func noteSkyArrivals() {
        for m in mechs where m.skyH > 0 && !m.landed && !skySeen.contains(m.id) {
            skySeen.insert(m.id)
            // Only one seen arriving: one already near the street when the player first heard of it (a client joining) is
            // no news.
            guard m.dropT > m.skyFallTime * 0.5, let me = player else { continue }
            let mine = m.squad == me.squad
            let near = length(float2(m.pos.x - me.pos.x, m.pos.z - me.pos.z)) < Game.skyCalloutRange
            guard downpourMode || mine || near else { continue }
            skyCallouts.append(SkyCallout(mech: m.id, kind: m.kind, squad: m.squad, owner: m.owner, at: time, enemy: !mine))
            if skyCallouts.count > 8 { skyCallouts.removeFirst(skyCallouts.count - 8) }
        }
    }

    /// The callout on the screen now, if one is up.
    var skyCalloutShowing: SkyCallout? {
        guard let c = skyCallouts.last, time - c.at < Game.skyCalloutTime else { return nil }
        return c
    }
}

extension World {
    /// The top of the tallest thing built on the map.
    func tallest() -> Float {
        var top: Float = 0
        for b in solids { top = Swift.max(top, b.max.y) }
        for p in props { top = Swift.max(top, p.box.max.y) }
        return top
    }
}

extension Effects {
    /// A mech's crash from the sky: a column of dark smoke rising off it and spreading, that hangs there for a while.
    func addSkyCrashSmoke(at p: float3, ground: Float, radius r: Float) {
        for k in 0..<36 {
            let h = Float(k) / 36
            let a = randf(0, 2 * .pi)
            let out = float3(cos(a), 0, sin(a))
            let grey = randf(0.06, 0.11)
            add(Particle(pos: float3(p.x, ground + 1 + h * 6, p.z) + out * randf(0, r * 1.5),
                         vel: out * randf(0.5, 3) + float3(0, randf(2.5, 7) * (0.4 + h), 0),
                         life: randf(7, 12), maxLife: 12, size: randf(2.5, 5), growth: 1.3,
                         color: float4(grey, grey * 0.93, grey * 0.86, 0.55), gravity: -0.15, drag: 0.6, floor: ground))
        }
        // Low dust rolling out along the street.
        for k in 0..<40 {
            let a = Float(k) / 40 * 2 * .pi + randf(-0.05, 0.05)
            let out = float3(cos(a), 0, sin(a))
            let tone = randf(0.13, 0.18)
            add(Particle(pos: float3(p.x, ground + 0.6, p.z) + out * r, vel: out * randf(9, 18) + float3(0, randf(0.5, 2), 0),
                         life: randf(3, 5.5), maxLife: 5.5, size: randf(1.8, 3.2), growth: 1.6,
                         color: float4(tone, tone * 0.9, tone * 0.78, 0.4), gravity: 0, drag: 1.4, floor: ground))
        }
    }
}
