import Foundation
import simd

// A mech's states beyond walking. Every Mac works them out for itself from what the host says of the mech (its armour,
// its pilot, how far they are through climbing in, and `MechNet.states`), each frame in `mechStates`, and draws them
// over the walking pose in `applyStates` (from `Game.pose(of:)`, so everything that asks where its parts are, bullets
// too, finds them where they are drawn).
//
//  - Wrecked (no armour left, `wreckMech`): its pilot is thrown clear and the one who did it paid, as the blow lands.
//    Its power dies with a falling whine and a groan of its frame, its knees buckle one before the other, and its hull
//    drops and tips away from the killing blow (where that can't be told, to a side of its own) until it hits the
//    ground with a crunch, sparks and dust; `wreckTime` after the blow it goes up as it always has. Meanwhile nobody
//    drives it or climbs in, it takes no more damage, no bot or rocket picks it out, and it stays as solid as it was.
//    The host wrecks it; a client sees it collapse from the moment its armour reads none, which way the host says
//    (`MechNet.states`), and blow up when the host says so (`.mechWrecked`).
//  - Low on armour (under `smokeBelow` of it): thin dark smoke trails off its hull, thicker as it runs out.
//  - Kneeling: standing empty it kneels (hips down and back, knees forward, the hull bowed a little, the cockpit low
//    for its pilot), rises as they climb in (`embarkT`) and kneels again when they climb out, over `kneelTime`, with a
//    hiss of hydraulics. Come down from the sky, it lands standing and kneels `kneelAfterLanding` later.
//  - Breaking free (`breakFree`): a hop on its thrusters, an arc high enough to clear what pens it in, down where
//    `freeSpot` says through the landing every mech has (`noteLanding`: its knees give, dust), as firm as its jets
//    brake it to (`MechHop.landingSink`). The host flies it; a client sees it where the host says it is, and the pilot's
//    own Mac stops steering it until it is down.

/// What a mech's states are doing (`MechStates.swift`). Each Mac keeps its own.
struct MechState {
    /// Seconds since it was wrecked (-1: it hasn't been).
    var wreckT: Float = -1
    /// Which way it falls wrecked, across the ground (x, z).
    var fallDir = float2(1, 0)
    /// Its hips over its feet as it walked when it was wrecked: they go no higher as its legs stop.
    var wreckHips: Float = .greatestFiniteMagnitude
    /// How far it has knelt: 0 standing, 1 knelt (as it goes; eased as it is drawn).
    var kneel: Float = 0
    /// Whether this Mac has seen it before: one first seen standing empty is knelt already.
    var seen = false
    /// The way its kneeling was last heard going: 1 down, -1 up, 0 still.
    var kneelHeard: Int8 = 0
    /// Puffs of smoke owed (they come a few a frame).
    var smoke: Float = 0
    /// How far through its wreck it has been heard and seen: 1 its power dying, 2 its hull hitting the ground.
    var wreckStage = 0
    /// The hop out of a pen (`breakFree`), on the host.
    var hop: MechHop?
    /// On a client: whether the host says it is in a hop, and whether its takeoff has been heard here.
    var hopping = false
    var hopHeard = false
    /// Seconds left in which its landing is braked by its jets (through a hop and a moment after, for a client that
    /// sees it touch down a little after the host says it is down).
    var braked: Float = 0
    /// SYLVARA's rifle: 1 up at its shoulder on its aim, 0 carried low and out of its pilot's view (`SylvaraCarry.swift`).
    var rifleUp: Float = 1
}

/// A hop on a mech's thrusters (`breakFree`): from where it stands to `to`, over the top of an arc `peak` high (in the
/// world) in `time` seconds. Across, it rises on the spot first and comes down nearly straight at the end; up, it
/// climbs hard to the top of the arc and falls from it, braked by its jets, onto the ground.
struct MechHop {
    var from: float3
    var to: float3
    var peak: Float
    var time: Float
    /// The part of the hop the way across is made in: the later it starts, the more it rises on the spot first.
    var across: (start: Float, end: Float) = MechHop.ways[0]
    var t: Float = 0

    /// How far through the hop the top of the arc is, and the ways across it may be made, tried in turn.
    static let apex: Float = 0.4
    static let ways: [(start: Float, end: Float)] = [(0.08, 0.78), (0.18, 0.8), (0.28, 0.82)]
    /// How fast it comes down onto the ground at the end, against an even fall from the top (1; dropped from the top
    /// without its jets, 2): braked to a firm landing, not a crash.
    static let landing: Float = 0.5
    /// As hard as its landing comes (the sink `noteLanding` judges it by, metres a second): the jets brake it.
    static let landingSink: Float = 7

    /// Where it is `u` of the way through (0 to 1), and how fast it is going there (metres a second).
    func at(_ u: Float) -> float3 { place(u).p }
    func velocity(_ u: Float) -> float3 { place(u).v }

    private func place(_ u: Float) -> (p: float3, v: float3) {
        let a = across
        let w = saturate((u - a.start) / (a.end - a.start))
        let s = w * w * (3 - 2 * w)
        let ds = u > a.start && u < a.end ? 6 * w * (1 - w) / (a.end - a.start) : 0
        var y: Float, dy: Float
        if u < MechHop.apex {
            let x = u / MechHop.apex
            y = from.y + (peak - from.y) * (2 * x - x * x)
            dy = (peak - from.y) * (2 - 2 * x) / MechHop.apex
        } else {
            let x = saturate((u - MechHop.apex) / (1 - MechHop.apex))
            let k = MechHop.landing
            y = peak - (peak - to.y) * ((3 - k) * x * x + (k - 2) * x * x * x)
            dy = -(peak - to.y) * (2 * (3 - k) * x + 3 * (k - 2) * x * x) / (1 - MechHop.apex)
        }
        let flat = float2(from.x + (to.x - from.x) * s, from.z + (to.z - from.z) * s)
        let dflat = float2(to.x - from.x, to.z - from.z) * ds
        return (float3(flat.x, y, flat.y), float3(dflat.x, dy, dflat.y) / time)
    }
}

extension Mech {
    /// From the killing blow until it goes up; the hull hits the ground at `wreckCrunch`.
    static let wreckTime: Float = 1.3
    static let wreckCrunch: Float = 0.82
    static let kneelTime: Float = 1.0
    /// Come down from the sky (or off a ledge), it stands this long before it kneels.
    static let kneelAfterLanding: Float = 1.6
    /// Knelt: the hips this far down and back (of their standing height), the pelvis and the hull above it bowed this far
    /// forward, and the arms let down this far (radians).
    static let kneelDrop: Float = 0.42
    static let kneelBack: Float = 0.09
    static let kneelHips: Float = 0.12
    static let kneelBow: Float = 0.14
    static let kneelArms: Float = 0.45
    /// Its armour under this share of it, it smokes.
    static let smokeBelow: Float = 0.35

    /// No armour left: collapsing, and about to go up.
    var wrecked: Bool { health <= 0 }
    /// In a hop out of a pen (`breakFree`): on the host, or as the host says.
    var hopping: Bool { states.hop != nil || states.hopping }

    /// Which of its bullet shapes (`shapes`) are its hull (with the ANVIL's rocket boxes and SYLVARA's wings), and each
    /// arm's (right, then left).
    var hullShapes: [Int] {
        switch kind {
        case .standard: return [0, 1]
        case .anvil: return [0, 1, 4, 7]
        case .sylvara: return [0, 1, 2, 8, 9, 13, 14]
        case .cleric, .seeker: return [0, 1, 2, 3]
        case .phasm: return [0, 1, 2]
        case .raijin: return [0, 1, 2]
        }
    }
    var armShapes: [[Int]] {
        switch kind {
        case .standard: return [[2], [3]]
        case .anvil: return [[2, 3], [5, 6]]
        case .sylvara: return [[3, 4, 5], [6, 7]]
        case .cleric, .seeker: return [[4, 5], [9, 10]]
        case .phasm: return [[16, 17, 3], [14, 15]]
        case .raijin: return [[3, 4], [8, 9]]
        }
    }
    /// On its hull, where smoke comes off it and where its thrusters are (in its torso's frame).
    var smokeVent: float3 {
        switch kind {
        case .standard: return float3(0, 1.75, 0.35) * Mech.size
        case .anvil: return float3(0, 1.35, 0.35) * Mech.size
        case .sylvara: return float3(0, 1.0, 0.15) * Mech.size
        case .cleric: return float3(0, 1.4, 0.5) * Mech.size
        case .seeker: return float3(0, 1.5, 0.6) * Mech.size
        case .raijin: return float3(0, 1.1, 0.3) * Mech.size
        case .phasm: return float3(0, 0.6, 0.12) * Mech.size
        }
    }
    var thrusters: [float3] {
        switch kind {
        case .standard: return [float3(0, 1.0, 1.0) * Mech.size]
        case .anvil: return [float3(0.36, 0.78, 1.2) * Mech.size, float3(-0.36, 0.78, 1.2) * Mech.size]
        case .sylvara: return [Mech.sylvaraNozzle, Mech.sylvaraNozzle * float3(-1, 1, 1)]
        case .cleric: return [float3(0.45, 1.3, 0.62) * Mech.size, float3(-0.45, 1.3, 0.62) * Mech.size]
        case .seeker: return [float3(0.5, 1.3, 0.75) * Mech.size, float3(-0.5, 1.3, 0.75) * Mech.size]
        case .raijin: return [float3(0.3, 1.0, 0.35) * Mech.size, float3(-0.3, 1.0, 0.35) * Mech.size]
        case .phasm: return [float3(0, 0.45, 0.15) * Mech.size]
        }
    }
}

extension Game {
    // MARK: each frame

    /// A mech's states over a step of time, on every Mac (the host's `updateMechs`, a client's `clientStepMechs`): its
    /// wreck, its smoke, kneeling and rising, a hop. True while nothing else should move it this step (wrecked, or in a
    /// hop with nobody aboard).
    @discardableResult
    func mechStates(_ m: Mech, dt: Float) -> Bool {
        let host = role != .client
        // Left standing empty, its legs settle under it (a client runs the stride of every mech but its own already).
        if host && m.landed && m.pilot == nil && m.states.hop == nil {
            if !m.wrecked { m.legsOn(wish: .zero, dt: dt) }
            m.strideOn(dt)
        }
        if m.landed && m.wrecked {
            if m.states.wreckT < 0 {
                // The host wrecks it as the blow lands (`wreckMech`); here, armour gone some other way. A client sees it
                // collapse from when the host says it has none left.
                if host { wreckMech(m, by: nil) } else { beginWreck(m) }
            }
            stepWreck(m, dt: dt, host: host)
            return true
        }
        kneelOn(m, dt: dt)
        if m.isSylvara { sylvaraCarryOn(m, dt: dt) }
        lowArmourSmoke(m, dt: dt)
        // Through a hop its jets brake its fall, so it lands firmly (`noteLanding`), not as if dropped from the top.
        if m.hopping { m.states.braked = 0.5 }
        if m.states.braked > 0 {
            m.states.braked -= dt
            m.sink = Swift.min(m.sink, MechHop.landingSink)
        }
        if host, var hop = m.states.hop {
            hop.t += dt
            let u = Swift.min(1, hop.t / hop.time)
            m.pos = hop.at(u)
            m.vel = hop.velocity(u)
            m.dashT = 0
            m.aloft = false
            m.thrust = false
            thrusterFlames(m)
            if u >= 1 {
                // Down: it lands as any mech does (`noteLanding`, heard from `mechTouchdown`).
                let fall = m.vel.y
                m.states.hop = nil
                m.pos = hop.to
                m.vel = .zero
                mechTouchdown(m, fall: fall)
            } else {
                m.states.hop = hop
            }
            return m.pilot == nil
        }
        if !host {
            if m.states.hopping {
                if !m.states.hopHeard { hopTakeoffHeard(m) }
                thrusterFlames(m)
            }
            m.states.hopHeard = m.states.hopping
        }
        return false
    }

    // MARK: kneeling

    private func kneelOn(_ m: Mech, dt: Float) {
        let was = m.states.kneel, seen = m.states.seen
        if !m.landed {
            m.states.kneel = 0
        } else if m.ultraT > 0 {
            // SYLVARA going down for the MK-Ultra Shot (`MindControl.swift`).
            m.states.kneel = Swift.min(1, m.states.kneel + dt / (Mech.ultraCharge * 0.6))
        } else if m.pilot != nil && m.leaving {
            // Down again as its pilot climbs out, as it rose when they climbed in.
            let down = m.boardsByHand ? 1 - smoothstep(m.boardRiseAt, 1, m.embarkT) : 1 - m.embarkT
            m.states.kneel = Swift.max(m.states.kneel, down)
        } else if m.pilot != nil && m.boardsByHand && m.embarkT < 1 {
            // Down while its hand lifts its pilot in; up as they sit.
            m.states.kneel = m.embarkT < m.boardRiseAt ? Swift.min(1, m.states.kneel + dt / Mech.kneelTime)
                : Swift.min(m.states.kneel, 1 - smoothstep(m.boardRiseAt, 1, m.embarkT))
        } else if m.pilot != nil {
            // Rising as its pilot climbs in (or up again from a shot that missed).
            m.states.kneel = Swift.max(Swift.min(m.states.kneel, 1 - m.embarkT), m.isSylvara ? m.states.kneel - dt / 0.5 : 0)
        } else if !seen {
            m.states.kneel = 1
        } else if !m.hopping && m.landT > Mech.kneelAfterLanding && m.speed < 1.5 && !m.stepsRound && m.pos.y <= mechGround(m.pos) + 0.1 {
            m.states.kneel = Swift.min(1, m.states.kneel + dt / Mech.kneelTime)
        }
        m.states.seen = true
        let now = m.states.kneel
        let way: Int8 = now > was + 1e-5 ? 1 : now < was - 1e-5 ? -1 : 0
        if way != 0 && way != m.states.kneelHeard && seen && (way > 0 ? now < 0.7 : now > 0.3) {
            let at = m.shownPos + float3(0, m.spec.hipHeight * 0.8, 0)
            onSound?(.mechKneel(at, kind: m.kind, rising: way < 0, own: pilotedByPlayer(m)))
        }
        if way != 0 { m.states.kneelHeard = way } else if now <= 0 || now >= 1 { m.states.kneelHeard = 0 }
    }

    // MARK: wrecked

    /// Wrecked, no armour left: its pilot thrown clear and whoever did it paid, as the blow lands; then it collapses,
    /// away from `hit` (where the blow landed) if that can be told, and goes up `Mech.wreckTime` later
    /// (`finishWreck`). `now`: it goes up at once (a hex's bomb). On the host.
    func wreckMech(_ m: Mech, by s: Soldier?, from hit: float3? = nil, now: Bool = false) {
        var s = s
        if m.states.wreckT < 0 {
            m.health = Swift.min(m.health, 0)
            if role != .client {
                // A mind in it, or its pilot's away in another: back where they belong first. Its own side bringing
                // down one that was taken from them is whoever took it's doing.
                if let sylvara = m.mindIn != nil ? m : sylvaraHolding(m) {
                    let mind = sylvara.away.flatMap(soldier)
                    endMindControl(sylvara)
                    if sylvara !== m, let by = s, by.squad == m.squad { s = mind }
                }
                m.contestBy = nil
            }
            let pilot = m.pilot.flatMap(soldier)
            if let pilot { leaveMech(pilot, m, ejected: true) }
            // (Mech Killstreak pays its own way for a wreck with someone in it: `payKillstreakWreck`.)
            let streakWreck = royale?.killstreak != nil && pilot != nil
            if let s, s.squad != m.squad, !streakWreck { pay(s, 1000 * (mechRoyale ? HexRules.wreckScale : 1), .kill) }
            // Mech Killstreak: the pilot goes down with it, and an enemy's wreck counts to their squad's streak and
            // pays the squad.
            if streakWreck, role != .client, let pilot {
                if let s, s.squad != m.squad { creditKillstreak(s.squad) }
                let by = s.flatMap { mech(piloting: $0) }?.spec.name ?? "Mech"
                kill(pilot, by: s, weapon: by, headshot: false)
                if let s, s.squad != m.squad { payKillstreakWreck(s) }
            }
            // Downpour: the other side's mech wrecked counts to the score (`Downpour.swift`).
            if downpourMode, role != .client { downpourWrecked(m, by: s) }
            m.states.fallDir = fallWay(m, hit: hit, by: s)
            beginWreck(m)
        }
        if now { finishWreck(m) }
    }

    /// Which way a wrecked mech goes down: away from where the blow landed, or from whoever struck it; failing both,
    /// a side of its own (by its number) and a little forward.
    private func fallWay(_ m: Mech, hit: float3?, by s: Soldier?) -> float2 {
        let at = float2(m.pos.x, m.pos.z)
        for from in [hit, s?.pos] {
            guard let q = from else { continue }
            let d = at - float2(q.x, q.z)
            if length(d) > 0.3 { return normalize(d) }
        }
        let fwd = float2(-sin(m.legYaw), -cos(m.legYaw)), right = float2(cos(m.legYaw), -sin(m.legYaw))
        return normalize(right * (m.id % 2 == 0 ? 1 : -1) + fwd * 0.5)
    }

    /// The moment it is wrecked, on every Mac: nothing more of what it was doing.
    func beginWreck(_ m: Mech) {
        let walking = m.pose { [unowned self] q in self.mechGround(float3(q.x, m.pos.y, q.z)) }
        m.states.wreckHips = walking.pelvis.translation.y - m.pos.y
        m.states.wreckT = 0
        m.states.wreckStage = 0
        m.states.hop = nil
        // It runs on a little as its legs give, no faster than a walk.
        let v = float2(m.vel.x, m.vel.z), most = Swift.min(m.spec.walkSpeed, 8)
        if length(v) > most { (m.vel.x, m.vel.z) = (v.x * most / length(v), v.y * most / length(v)) }
        m.dashT = 0
        m.firing = false
        m.aloft = false
        m.thrust = false
        m.hover = false
        m.rollT = 0
        m.chargeT = 0
        m.swingT = 0
        m.salvoLeft = 0
    }

    /// It goes up: what was left of it is gone. On the host, `Mech.wreckTime` after the blow (at once for a hex's bomb).
    func finishWreck(_ m: Mech) {
        guard mechs.contains(where: { $0 === m }) else { return }
        let centre = pose(of: m).pelvis.transformPoint(float3(0, 0.6 * Mech.size, 0))
        effects.addExplosion(at: centre)
        onSound?(.explosion(centre))
        if let me = player, me.alive { shake = Swift.max(shake, saturate(1 - length(me.pos - centre) / 40)) }
        onNetEvent?(.mechWrecked(id: UInt8(truncatingIfNeeded: m.id), pos: centre))
        mechs.removeAll { $0 === m }
    }

    private func stepWreck(_ m: Mech, dt: Float, host: Bool) {
        m.states.wreckT += dt
        let t = m.states.wreckT
        if host {
            // It runs on a step or two as its legs give and comes to rest there, as an empty mech does
            // (`updateMechs`); down onto the ground if it was off it (shot down out of the air).
            let keep = exp(-dt * 6)
            m.vel.x *= keep
            m.vel.z *= keep
            let next = float3(m.pos.x + m.vel.x * dt, m.pos.y, m.pos.z + m.vel.z * dt)
            if mechBlocked(next, m.spec) {
                m.vel.x = 0
                m.vel.z = 0
            } else {
                m.pos.x = next.x
                m.pos.z = next.z
            }
            let g = mechGround(m.pos)
            if m.pos.y > g + 0.02 {
                m.vel.y -= Body.gravity * dt
                m.pos.y = Swift.max(g, m.pos.y + m.vel.y * dt)
                if m.pos.y <= g { m.vel.y = 0 }
            } else {
                m.vel.y = 0
            }
        }
        let p = pose(of: m)
        let hull = p.torso.transformPoint(float3(0, 0.5 * Mech.size, 0))
        let ground = mechGround(m.pos)
        let near = player.map { length($0.pos - hull) } ?? 1e9
        if m.states.wreckStage == 0 {
            // Its power dies: a whine falling away, its frame groaning; sparks out of its joints, a puff of smoke.
            m.states.wreckStage = 1
            onSound?(.mechPowerDown(hull, kind: m.kind))
            effects.addLight(hull, color: float3(9, 6, 2.5), radius: 14, life: 0.2)
            sparks(at: hull, count: 26, speed: 7, ground: ground)
            for i in 0..<2 { sparks(at: p.hip[i], count: 8, speed: 5, ground: ground) }
            smokePuffs(m, p, count: 10, thick: 0.55, ground: ground)
        }
        if m.states.wreckStage == 1 && t >= Mech.wreckCrunch {
            // The hull hits the ground: a crunch that shakes it, dust rolling out, sparks where it struck.
            m.states.wreckStage = 2
            let low = lowestHullPoint(m, p)
            onSound?(.mechCollapse(low, kind: m.kind))
            if world.waterLevel(m.pos.x, m.pos.z).map({ $0 < ground - 0.1 }) ?? true {
                // Only to be seen: the random numbers a headless run is seeded with are left as they were.
                let kept = simRandom
                let mid = (float2(low.x, low.z) + float2(m.pos.x, m.pos.z)) * 0.5
                effects.addLandingDust(at: float3(mid.x, ground, mid.y), ground: ground, radius: m.spec.radius * 1.2, strength: 1)
                simRandom = kept
            }
            sparks(at: low, count: 30, speed: 8, ground: ground)
            effects.addLight(low, color: float3(8, 5, 2), radius: 12, life: 0.15)
            if player?.alive == true { shake = Swift.max(shake, saturate(1 - near / 55) * 0.75) }
        }
        // Smoke pouring off it, and now and then a spark, until it goes up.
        m.states.smoke += dt * 16
        let puffs = Int(m.states.smoke)
        m.states.smoke -= Float(puffs)
        if puffs > 0 { smokePuffs(m, p, count: puffs, thick: 0.5, ground: ground) }
        if Float.random(in: 0...1) < dt * 7 { sparks(at: hull + float3(Float.random(in: -1...1), Float.random(in: -1...1), Float.random(in: -1...1)) * Mech.size * 0.6, count: 5, speed: 5, ground: ground) }
        if host && t >= Mech.wreckTime { finishWreck(m) }
    }

    /// The lowest point of its hull as posed, over the ground there.
    private func lowestHullPoint(_ m: Mech, _ p: Mech.Pose) -> float3 {
        let shapes = m.shapes(p)
        var best = p.pelvis.transformPoint(.zero)
        for i in m.hullShapes where i < shapes.count {
            let c = shapes[i]
            let q = c.a.y < c.b.y ? c.a : c.b
            if q.y - c.r < best.y { best = q - float3(0, c.r, 0) }
        }
        return best
    }

    // MARK: smoke, sparks and flames

    /// Low on armour: thin dark smoke off its hull, thicker the less is left.
    private func lowArmourSmoke(_ m: Mech, dt: Float) {
        let share = m.health / Swift.max(m.maxHealth, 1)
        guard m.landed, share < Mech.smokeBelow else {
            m.states.smoke = 0
            return
        }
        let hurt = saturate((Mech.smokeBelow - share) / Mech.smokeBelow)
        m.states.smoke += dt * (3 + 13 * hurt)
        let puffs = Int(m.states.smoke)
        guard puffs > 0 else { return }
        m.states.smoke -= Float(puffs)
        smokePuffs(m, pose(of: m), count: puffs, thick: 0.12 + 0.28 * hurt, ground: mechGround(m.pos))
    }

    /// Puffs of dark smoke off its hull, `thick` (0 to 1) as they are dark. Only to be seen: drawn from the system's
    /// random numbers, not the match's.
    private func smokePuffs(_ m: Mech, _ p: Mech.Pose, count: Int, thick: Float, ground: Float) {
        let scale = m.spec.radius / Mech.radius
        for _ in 0..<count {
            let jitter = float3(Float.random(in: -0.5...0.5), Float.random(in: -0.2...0.2), Float.random(in: -0.4...0.4)) * Mech.size * scale
            let at = p.torso.transformPoint(m.smokeVent + jitter)
            let v = m.vel * 0.4 + float3(Float.random(in: -0.7...0.7), Float.random(in: 2.2...4), Float.random(in: -0.7...0.7))
            let a = thick * Float.random(in: 0.75...1.1)
            let shade = Float.random(in: 0.08...0.13)
            effects.add(Effects.Particle(pos: at, vel: v, life: Float.random(in: 2.2...3.6), maxLife: 3.6,
                                         size: Float.random(in: 0.7...1.1) * (0.8 + 0.9 * thick) * scale, growth: 1.4,
                                         color: float4(shade * a, shade * 0.92 * a, shade * 0.85 * a, a), gravity: -0.35, drag: 0.9, floor: ground + 0.1))
        }
    }

    private func sparks(at q: float3, count: Int, speed: Float, ground: Float) {
        for _ in 0..<count {
            let d = normalize(float3(Float.random(in: -1...1), Float.random(in: -0.2...1.2), Float.random(in: -1...1)))
            effects.add(Effects.Particle(pos: q, vel: d * Float.random(in: 0.4...1) * speed, life: Float.random(in: 0.2...0.6), maxLife: 0.6,
                                         size: Float.random(in: 0.05...0.11), growth: -0.05, color: float4(3.4, 2.2, 0.8, 0), gravity: 9, drag: 1,
                                         floor: ground + 0.03))
        }
    }

    /// Its thrusters burning, through a hop.
    private func thrusterFlames(_ m: Mech) {
        let p = pose(of: m)
        let scale = m.spec.radius / Mech.radius
        let down = normalize(p.torso.transformDir(float3(0, -1, 0.45)))
        for n in m.thrusters {
            let at = p.torso.transformPoint(n)
            for _ in 0..<2 {
                effects.add(Effects.Particle(pos: at + down * Float.random(in: 0...0.6), vel: m.vel + down * Float.random(in: 9...15),
                                             life: Float.random(in: 0.07...0.15), maxLife: 0.15, size: Float.random(in: 0.45...0.75) * scale * Mech.size * 0.5,
                                             growth: 2, color: float4(3, 5, 9, 0), gravity: 0, drag: 3, floor: -1e4))
            }
        }
        effects.addLight(p.torso.transformPoint(m.thrusters[0]) + down * 2, color: float3(3, 5, 9), radius: 20, life: 0.04)
    }

    // MARK: breaking free

    /// Lifts a stuck mech out on its thrusters, over what pens it in, to `to` (`breakFree`): an arc found high enough to
    /// clear everything big on the way. False when none is, up to 60 m over the higher end. On the host.
    func startHop(_ m: Mech, to: float3) -> Bool {
        let from = m.pos
        let d = length(float2(to.x - from.x, to.z - from.z))
        let top = Swift.max(from.y, to.y)
        var rise: Float = 3
        while rise <= 60 {
            let time = simd_clamp(0.75 + 0.012 * d + 0.025 * rise, 0.8, 1.2)
            // As low as it can go: across early if that clears, else up on the spot first and then across.
            for way in MechHop.ways {
                let hop = MechHop(from: from, to: to, peak: top + rise, time: time, across: way)
                guard hopClears(hop, m.spec) else { continue }
                m.states.hop = hop
                m.vel = hop.velocity(0)
                m.states.kneel = 0
                return true
            }
            rise += rise < 12 ? 0.5 : 4
        }
        return false
    }

    /// Whether nothing big is in the way anywhere along a hop. Taking off and coming down it is as low over the ground
    /// as it walks; in between its feet clear everything.
    private func hopClears(_ hop: MechHop, _ sp: Mech.Spec) -> Bool {
        let n = 48
        for k in 1..<n {
            let p = hop.at(Float(k) / Float(n))
            func near(_ q: float3) -> Bool { length(float2(p.x - q.x, p.z - q.z)) < sp.radius && p.y - q.y < Mech.step }
            if hopBlocked(p, sp, lift: near(hop.from) || near(hop.to) ? Mech.step : 0.4) { return false }
        }
        return true
    }

    /// As `mechBlocked`, from `lift` over its feet, and the land too.
    private func hopBlocked(_ p: float3, _ sp: Mech.Spec, lift: Float) -> Bool {
        let r = sp.radius
        if let k = world.keepIn, !(p.x - r >= k.min.x && p.x + r <= k.max.x && p.z - r >= k.min.z && p.z + r <= k.max.z) { return true }
        let box = AABB(min: p + float3(-r, lift, -r), max: p + float3(r, sp.height, r))
        var hit = false
        world.eachSolidIndex(x0: box.min.x, x1: box.max.x, z0: box.min.z, z1: box.max.z) { i in
            let s = world.solids[i]
            guard !hit, world.solidTags[i] != SolidTag.tree, world.solidTags[i] != SolidTag.rubble, world.solidTags[i] != SolidTag.piece, s.overlaps(box),
                  Swift.max(s.max.x - s.min.x, s.max.z - s.min.z) >= Mech.trample else { return }
            hit = true
        }
        if hit { return true }
        if let land = world.terrain {
            for (dx, dz) in [(Float(0), Float(0)), (r, 0), (-r, 0), (0, r), (0, -r)] where land.height(p.x + dx, p.z + dz) > p.y + lift { return true }
        }
        return false
    }

    /// In the middle of a hop, on the host: it goes where the hop takes it (`mechStates`), not where its pilot steers
    /// (`moveMech`), and doesn't dash or fly meanwhile.
    func hopHolds(_ m: Mech) -> Bool {
        guard let hop = m.states.hop else { return false }
        m.vel = hop.velocity(Swift.min(1, hop.t / hop.time))
        m.dashT = 0
        m.aloft = false
        m.thrust = false
        return true
    }

    /// On a client: a hop the host has begun, heard taking off.
    private func hopTakeoffHeard(_ m: Mech) {
        let top = m.shownPos + float3(0, Mech.size * 2, 0)
        let mine = pilotedByPlayer(m)
        onSound?(m.isSylvara ? .sylvaraJet(top, own: mine, burst: true) : .mechDash(top, own: mine))
    }

    // MARK: over the network

    /// `MechNet.states`: 1 in a hop; above that, which way it falls wrecked, in 128ths of a turn.
    func statesByte(_ m: Mech) -> UInt8 {
        let f = m.states.fallDir
        let turn = Int((atan2(f.y, f.x) / (2 * .pi) * 128).rounded()) & 127
        return UInt8(turn << 1) | (m.states.hop != nil ? 1 : 0)
    }

    /// On a client, from the host's word.
    func takeStates(_ m: Mech, _ b: UInt8) {
        m.states.hopping = b & 1 != 0
        let a = Float(b >> 1) / 128 * 2 * .pi
        m.states.fallDir = float2(cos(a), sin(a))
    }

    // MARK: its pose

    /// The pose as its states leave it: knelt, collapsing. From `pose(of:)`, over the walking pose.
    func applyStates(_ m: Mech, _ p: inout Mech.Pose) {
        let st = m.states
        let kneel = st.kneel > 0 ? smoothstep(0, 1, st.kneel) : 0
        let t = st.wreckT
        guard kneel > 0 || t >= 0 else { return }
        let standing = p
        let sp = m.spec
        let h = sp.hipHeight
        let up = float3(0, 1, 0)
        let fwd = float3(-sin(m.legYaw), 0, -cos(m.legYaw)), right = float3(cos(m.legYaw), 0, -sin(m.legYaw))
        // The hull may be turned from the legs: it bows about its own sideways.
        var across = p.torso.transformDir(float3(1, 0, 0))
        across.y = 0
        across = length(across) > 1e-4 ? normalize(across) : right
        func tip(_ angle: Float, toward d: float3) -> simd_quatf {
            let axis = cross(up, d)
            return length(axis) > 1e-5 && abs(angle) > 1e-6 ? simd_quatf(angle: angle, axis: normalize(axis)) : simd_quatf(angle: 0, axis: up)
        }
        // Never through the ground: its knees on it at most, its hull and arms a little over it.
        let kneeR = Swift.max(sp.thighR, sp.shinR)
        let margin = 0.1 * Mech.size
        func ground(_ q: float3) -> Float { mechGround(float3(q.x, m.pos.y, q.z)) }
        func fits(_ q: Mech.Pose) -> Bool {
            for i in 0..<2 where q.knee[i].y - kneeR < ground(q.knee[i]) { return false }
            let shapes = m.shapes(q)
            for i in m.hullShapes where i < shapes.count {
                let c = shapes[i]
                let low = c.a.y < c.b.y ? c.a : c.b
                if low.y - c.r - margin < ground(low) { return false }
            }
            return true
        }
        /// The most of `want` (0 to it) that `ok` allows.
        func most(_ want: Float, _ ok: (Float) -> Bool) -> Float {
            guard want > 0, !ok(want) else { return want }
            var lo: Float = 0, hi = want
            for _ in 0..<7 {
                let mid = (lo + hi) * 0.5
                if ok(mid) { lo = mid } else { hi = mid }
            }
            return lo
        }
        /// Each arm let down as far as `want` and no nearer the ground than `clear` (raised again if it must be).
        func hang(_ want: Float, clear: Float, _ build: ((Float, Float)) -> Mech.Pose) -> (Float, Float) {
            var arms = (want, want)
            for i in 0..<2 {
                var chosen = want
                for k in [Float(1), 0.75, 0.5, 0.25, 0, -0.4] {
                    let d = k > 0 ? want * k : k
                    let shapes = m.shapes(build(i == 0 ? (d, arms.1) : (arms.0, d)))
                    let clear = m.armShapes[i].allSatisfy { j in
                        guard j < shapes.count else { return true }
                        let c = shapes[j]
                        let lowest = c.a.y < c.b.y ? c.a : c.b
                        return lowest.y - c.r - clear >= ground(lowest)
                    }
                    chosen = d
                    if clear { break }
                }
                if i == 0 { arms.0 = chosen } else { arms.1 = chosen }
            }
            return arms
        }

        // Knelt: hips down and back over its heels, bowed forward, its arms let down; less where the ground is in the
        // way (a slope, a step, something it stands on), not into it.
        func knelt(_ k: Float) -> (shift: float3, hips: simd_quatf, hull: simd_quatf) {
            (-fwd * (k * Mech.kneelBack * h) - up * (k * Mech.kneelDrop * h), tip(k * Mech.kneelHips, toward: fwd),
             simd_quatf(angle: -k * Mech.kneelBow, axis: across))
        }
        let k = t >= 0 ? kneel : most(kneel) { let q = knelt($0); return fits(Game.movedPose(p, m, shift: q.shift, hips: q.hips, hull: q.hull, droop: (0, 0))) }
        let (kneelShift, kneelHips, kneelHull) = knelt(k)
        let kneelArms = k * Mech.kneelArms
        guard t >= 0 else {
            let arms = hang(kneelArms, clear: margin) { Game.movedPose(p, m, shift: kneelShift, hips: kneelHips, hull: kneelHull, droop: $0) }
            p = Game.movedPose(p, m, shift: kneelShift, hips: kneelHips, hull: kneelHull, droop: arms)
            Game.clericShieldDown(&p, m, from: standing, ground: ground)
            return
        }

        // Collapsing: how far each part of it has gone, by the time since the blow. Its power dies (a shudder, a sag);
        // its knees give, faster and faster, until the hull hits the ground (`wreckCrunch`) and bounces a little; the
        // hull goes over after its knees, and on a little after it hits.
        let crunch = Mech.wreckCrunch
        let fallU = saturate((t - 0.1) / (crunch - 0.1))
        let bounce = t > crunch && t < crunch + 0.3 ? sin((t - crunch) / 0.3 * .pi) : 0
        let lowK = Swift.max(0.05 * smoothstep(0, 0.18, t), fallU * fallU) - 0.05 * bounce
        let tipU = saturate((t - 0.18) / (crunch + 0.06 - 0.18))
        let tipK = tipU * tipU - 0.04 * bounce
        let shudder = 0.03 * sin(t * 62) * (1 - smoothstep(0, 0.3, t))
        let droop = 1.05 * smoothstep(0.05, 0.6, t) + 0.15 * bounce
        // How far, by the way it falls: forward onto its knees, back onto its haunches, or over to a side.
        let f = float3(st.fallDir.x, 0, st.fallDir.y)
        let cf = dot(f, fwd), cs = dot(f, right)
        let wf = Swift.max(cf, 0) * Swift.max(cf, 0), wb = Swift.max(-cf, 0) * Swift.max(-cf, 0), ws = cs * cs
        func blend(_ a: Float, _ b: Float, _ c: Float) -> Float { wf * a + wb * b + ws * c }
        let drop = blend(0.5, 0.62, 0.46) * h, slide = blend(0.38, 0.24, 0.2) * h
        let hipsOver = blend(0.32, 0.22, 0.3), hullOver = blend(0.42, 0.3, 0.28)
        // Uneven: one knee goes before the other, the hips dropping to that side first.
        let side: Float = abs(cs) > 0.2 ? (cs > 0 ? 1 : -1) : (m.id % 2 == 0 ? 1 : -1)
        let uneven = tip(0.1 * smoothstep(0.05, 0.35, t) * (1 - 0.5 * smoothstep(0.4, 0.8, t)), toward: right * side)
        // Its legs stopping under it would stand it up again: its hips go no higher than they were as it walked.
        let held = -up * Swift.max(0, p.pelvis.translation.y - m.pos.y - st.wreckHips)

        func build(_ low: Float, _ over: Float, droop d: (Float, Float)) -> Mech.Pose {
            Game.movedPose(p, m, shift: held + kneelShift + (f * slide - up * drop) * low,
                           hips: tip(hipsOver * over, toward: f) * uneven * kneelHips,
                           hull: tip(hullOver * over + shudder, toward: f) * kneelHull, droop: d)
        }
        // As far down as its knees and hull go before they meet the ground, then as far over.
        let low = most(lowK) { fits(build($0, 0, droop: (kneelArms, kneelArms))) }
        let over = most(tipK) { fits(build(low, $0, droop: (kneelArms, kneelArms))) }
        let arms = hang(kneelArms + droop, clear: margin * 0.5) { build(low, over, droop: $0) }
        p = build(low, over, droop: arms)
        Game.clericShieldDown(&p, m, from: standing, ground: ground)
    }

    /// `p` with its hips moved (`shift`) and the pelvis turned about them (`hips`), the hull turned again about its
    /// waist (`hull`), each arm let down at the shoulder (`droop`, radians: right, then left); the legs reaching from
    /// the hips to the feet where they were (pulled off the ground where they can't reach), the knees bent the way
    /// they were.
    static func movedPose(_ p: Mech.Pose, _ m: Mech, shift: float3, hips: simd_quatf, hull: simd_quatf, droop: (Float, Float)) -> Mech.Pose {
        var out = p
        let c = p.pelvis.translation
        let a = float4x4(translation: c + shift) * float4x4(hips) * float4x4(translation: -c)
        out.pelvis = a * p.pelvis
        let waist = (a * p.torso).translation
        let u = float4x4(translation: waist) * float4x4(hull) * float4x4(translation: -waist) * a
        out.torso = u * p.torso
        out.armR = u * p.armR
        out.armL = u * p.armL
        for i in 0..<2 {
            out.fore[i] = u * p.fore[i]
            out.pod[i] = u * p.pod[i]
            out.wing[i] = u * p.wing[i]
        }
        // What GABRIEL, the SEEKER and RAIJIN carry: the spear in the right hand and the shield on the left forearm with
        // the hull, the tabard with the hips, the cape with the hull.
        out.spear = u * p.spear
        out.shield = u * p.shield
        out.tabard = a * p.tabard
        out.cape = u * p.cape
        // PHASM's head, arms and pistol go with its hull (not let down: its arms are long enough to hang already).
        if var ph = p.phasm {
            ph.head = u * ph.head
            ph.gun = u * ph.gun
            for i in 0..<4 {
                ph.upper[i] = u * ph.upper[i]
                ph.fore[i] = u * ph.fore[i]
                ph.shoulder[i] = u.transformPoint(ph.shoulder[i])
                ph.elbow[i] = u.transformPoint(ph.elbow[i])
                ph.wrist[i] = u.transformPoint(ph.wrist[i])
            }
            out.phasm = ph
            return Game.movedLegs(out, p, m, a)
        }
        for i in 0..<2 {
            let d = i == 0 ? droop.0 : droop.1
            guard abs(d) > 1e-5 else { continue }
            let arm = i == 0 ? out.armR : out.armL
            let down = arm * float4x4(rotationX: -d)
            let turn = down * arm.rigidInverse
            out.fore[i] = turn * out.fore[i]
            if i == 0 { out.spear = turn * out.spear } else { out.shield = turn * out.shield }
            if i == 0 { out.armR = down } else { out.armL = down }
        }
        // RAIJIN's katana goes with the fist that holds it, its skirts with its hips.
        if m.isRaijin {
            out.spear = out.fore[0] * p.fore[0].inverse * p.spear
            out.tabard = a * p.tabard
            out.cape = a * p.cape
        }
        // THE SEEKER's vines down its front and back go with its hull; its claws and the boulder they hold with its
        // right forearm (`MechSeeker.swift`).
        if m.isSeeker {
            out.tabard = u * p.tabard
            out.cape = u * p.cape
            let hand = out.fore[0] * p.fore[0].inverse
            out.spear = hand * p.spear
            for c in 0..<3 { out.claws[c] = hand * p.claws[c] }
        }
        return Game.movedLegs(out, p, m, a)
    }

    /// The legs of a pose whose hips `a` moved: each from its hip, moved, to its foot, where it was.
    static func movedLegs(_ moved: Mech.Pose, _ p: Mech.Pose, _ m: Mech, _ a: float4x4) -> Mech.Pose {
        var out = moved
        let sp = m.spec
        let reach = sp.thigh + sp.shin - 0.02 * Mech.size
        for i in 0..<2 {
            let hip = a.transformPoint(p.hip[i])
            var ankle = p.ankle[i]
            // The knee bends the way it did: off the line from the hip to the ankle.
            let line = p.ankle[i] - p.hip[i]
            let along = dot(p.knee[i] - p.hip[i], line) / Swift.max(dot(line, line), 1e-6)
            var bend = p.knee[i] - (p.hip[i] + line * along)
            let turn = m.legYaw + m.footTurn[i]
            var side = float3(p.thigh[i].columns.0.x, p.thigh[i].columns.0.y, p.thigh[i].columns.0.z)
            if length(side) < 1e-4 { side = float3(cos(turn), 0, -sin(turn)) }
            side = normalize(side)
            bend = length(bend) > 1e-3 ? normalize(bend) : float3(-sin(turn), 0, -cos(turn))
            if length(ankle - hip) > reach {
                let to = hip + normalize(ankle - hip) * reach
                out.foot[i] = float4x4(translation: to - ankle) * out.foot[i]
                ankle = to
            }
            // The knee goes square to the line from the hip to the ankle, in the leg's own plane, on the side it bent to
            // (up, where the line lies along the way it bent). Not by what is left of the bend off that line: falling
            // forward, the hip goes out ahead of the ankle, nearly along the bend, and what was left was the little of
            // it each Mac has its own (from where it keeps the feet), swinging the knee about by half a metre.
            var square = cross(side, ankle - hip)
            if length(square) > 1e-4 {
                square = normalize(square)
                if dot(square, bend + float3(0, 0.3, 0)) < 0 { square = -square }
                bend = square
            }
            let knee = Mech.knee(hip: hip, ankle: ankle, forward: bend, thigh: sp.thigh, shin: sp.shin)
            out.hip[i] = hip
            out.knee[i] = knee
            out.ankle[i] = ankle
            out.thigh[i] = Mech.bone(from: hip, to: knee, right: side)
            out.shin[i] = Mech.bone(from: knee, to: ankle, right: side)
        }
        return out
    }
}
