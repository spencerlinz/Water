import Foundation
import simd

// The ANVIL: the second mech, drawn from a sketch the game's players sent (`Tools/build_mech_anvil.py`). A squat,
// heavily armoured brawler: a boxy hull with a ribbed dome canopy and two round eyes, rocket boxes up on its shoulders,
// segmented arms hanging from them down to hexagonal fists with a plasma cannon in each, and short legs on round knees
// and splayed claw feet.
//
// It is bought and used as the first mech is (`Mech.swift`): dropped from the sky with half its armour, the rest bought a
// feature at a time, boarded, walked and run, stomping whoever and whatever is underfoot. Where it differs:
//  - It is heavier and slower: more armour, a shorter, rolling stride, its weight swaying from foot to foot.
//  - Its plasma cannons fire bolts of light, a fist at a time, that fly (and can be dodged) and burst where they strike,
//    scorching what they hit, setting cars alight and, a few to one spot, melting through a wall. They need no
//    ammunition but heat up; too hot, they lock and vent it all (Reload vents it sooner, at a time of the pilot's
//    choosing).
//  - Its shoulder boxes fire a salvo of six of the mech rockets, three from each.
//  - In place of the sword it smashes the ground: both fists up over its head and down, and everything round it for
//    twenty-odd metres goes: people, cars, lamp posts, walls, and the mechs of every other squad badly hurt.

extension Mech {
    // The plasma cannons: a bolt every so often, from one fist and then the other; how fast and how far a bolt goes;
    // the heat each adds, how fast it cools while they rest, and how long it takes to vent from too hot.
    static let plasmaInterval: Float = 0.17
    static let plasmaSpeed: Float = 130
    static let plasmaLife: Float = 3
    static let plasmaHeat: Float = 0.045
    static let plasmaCooling: Float = 0.3
    static let ventTime: Float = 2.4
    static let plasmaSpread: Float = 0.004
    /// What a bolt does where it bursts: to soldiers within the splash (a direct hit in full, the splash's edge a third),
    /// and to a mech.
    static let plasmaSplash: Float = 2.6
    static let plasmaDamage: Float = 43.2
    static let plasmaVsMech: Float = 144
    /// How close to a car a bolt sets it alight; how many to one spot of a wall, within how long, melt a hole through it
    /// (`WallHole.radius`).
    static let plasmaCarReach: Float = 1.2
    static let plasmaMeltHits = 3
    static let plasmaMeltTime: Float = 5
    static let plasmaHole: Float = 0.8
    // The shoulder rockets: a salvo of the mech rockets, from the right box and the left in turn.
    static let anvilSalvo = 6
    static let anvilSalvoGap: Float = 0.11
    static let anvilRocketReload: Float = 9
    /// Its rockets' damage, against the first mech's.
    static let anvilRocketPower: Float = 0.9
    // The ground smash: how long it takes, when in it the fists come down, and how long till it can again; how far round
    // the mech it reaches (and up, off the ground); and what it does at the middle (`smashEdge` of that at its edge) to
    // whoever is on foot, to mechs and to buildings, and how hard it shoves mechs away.
    static let smashTime: Float = 1.2
    static let smashStrike: Float = 0.6
    static let smashRest: Float = 6
    static let smashRadius: Float = 22
    static let smashUp: Float = 9
    static let smashEdge: Float = 0.4
    static let smashDamage: Float = 700
    static let smashVsMech: Float = 3500
    static let smashVsStructure: Float = 560
    static let smashShove: Float = 16
    /// How fast the shock runs out over the ground (the cars it sets off go in turn).
    static let smashSpeed: Float = 60
    // The ANVIL's arms and boxes (`Assets/models/anvil_parts.json`, at the parts' size times `size`): from the shoulder to
    // the elbow (the upper arm is drawn hanging and turned out this far), from the elbow to the fist's muzzle, where each
    // box is mounted on the hull, and the middle of a box's face of tubes, a tube apart.
    static let anvilElbow = float3(0, -0.85, 0) * size
    static let anvilMuzzle = float3(0, 0, -1.3) * size
    static let armSplay: Float = 0.3
    static let anvilPod = float3(1.18, 1.52, 0.1) * size
    static let anvilTube = float3(0, 0.5, -0.5) * size
    static let anvilTubeStep: Float = 0.22 * size
    /// The tubes each salvo fires from, in each box (numbered from the top left, seen from in front).
    static let salvoTubes = [4, 0, 8]

    /// A fist's muzzle (0 the right, 1 the left), as posed.
    func fistMuzzle(_ p: Pose, _ side: Int) -> float3 { p.fore[side].transformPoint(Mech.anvilMuzzle) }

    /// A tube's mouth in one of the rocket boxes (0 the right, 1 the left), as posed.
    func podTube(_ p: Pose, _ side: Int, _ tube: Int) -> float3 {
        let col = Float(tube % 3 - 1), row = Float(1 - tube / 3)
        return p.pod[side].transformPoint(Mech.anvilTube + float3(col, row, 0) * Mech.anvilTubeStep)
    }

    /// How far round it its smash reaches: further with each mark.
    var smashRadius: Float { Mech.smashRadius + bladeReach }
    /// A blow's length (the sword's stroke, the ANVIL's smash), when in it the blow lands, and the rest after it.
    var swingLength: Float { isAnvil ? Mech.smashTime : Mech.swingTime }
    var swingLands: Float { isAnvil ? Mech.smashStrike : Mech.swingStrike }
    var swingRest: Float { isAnvil ? Mech.smashRest : Mech.swingCooldown }
    /// Where its fists come down.
    func smashPoint(_ p: Pose) -> float3 { (fistMuzzle(p, 0) + fistMuzzle(p, 1)) * 0.5 }

    /// How far through a ground smash it is (nil outside one): the hull's bow, how far its hips drop, and the arms'
    /// raise at the shoulder and bend at the elbow. Up on its toes and back, both fists over its head; then down, hull
    /// and all, the fists into the ground in front of it; held there as the shock goes out; and up again.
    struct Blow {
        var bow: Float = 0
        var crouch: Float = 0
        var raise: Float = 0
        var elbow: Float = 0
        /// How far its arms have left off aiming for it, 0–1.
        var given: Float = 0
    }

    var smashPose: Blow? {
        guard swingT > 0 else { return nil }
        let t = swingT / Mech.smashTime
        func ease(_ x: Float) -> Float { let c = saturate(x); return c * c * (3 - 2 * c) }
        let wind = ease(t / 0.36)
        // Down hard, quicker and quicker, all the way as it lands.
        let d = saturate((t - 0.41) / (Mech.smashStrike / Mech.smashTime - 0.41))
        let hit = d * d
        let up = 1 - ease((t - 0.68) / 0.32)
        func mix(_ a: Float, _ b: Float) -> Float { (a * wind + (b - a * wind) * hit) * up }
        return Blow(bow: mix(-0.24, 0.62), crouch: mix(-0.04, 0.98) * Mech.size, raise: mix(2.75, 1.0), elbow: mix(-1.15, -1.62), given: wind * up)
    }

    /// The hull, arms and rocket boxes, over hips already posed. The hull turns to where it aims, twisting a little with
    /// each step (`twist`), bowing into a smash, leaning into a walk (`lean`) and a dash or over a landing (`bend`); the arms
    /// hang from the shoulders, turned out, their forearms raised level to point the fists' cannons where it aims,
    /// taking back the lean and all but the jolt of a landing (`settle`); the boxes tip up a little with the aim. Upright
    /// over hips rolled with a slope (`upright`, their roll).
    func anvilUpperBody(_ p: inout Pose, lean: Float, bend: Float, settle: Float, twist walkTwist: Float, upright: Float = 0) {
        let sp = spec
        let blow = smashPose ?? Blow()
        p.torso = p.pelvis * float4x4(translation: float3(0, sp.waist, 0)) * float4x4(rotationZ: -upright)
            * float4x4(rotationY: yaw - legYaw + walkTwist)
            * float4x4(rotationX: -lean - bend - blow.bow)
        let aimPitch = simd_clamp(pitch + lean, -0.95, 0.7) * (1 - blow.given) + bend + settle
        for i in 0..<2 {
            let side: Float = i == 0 ? 1 : -1
            let arm = p.torso * float4x4(translation: sp.shoulder * float3(side, 1, 1)) * float4x4(rotationX: aimPitch + blow.raise)
                * float4x4(rotationZ: side * Mech.armSplay)
            p.fore[i] = arm * float4x4(translation: Mech.anvilElbow) * float4x4(rotationZ: -side * Mech.armSplay) * float4x4(rotationX: blow.elbow)
            if i == 0 { p.armR = arm } else { p.armL = arm }
            p.pod[i] = p.torso * float4x4(translation: Mech.anvilPod * float3(side, 1, 1)) * float4x4(rotationX: aimPitch * 0.35)
        }
    }

    /// The ANVIL's shape for bullets: capsules round the hull and dome, the hips, each upper arm, fist and rocket box,
    /// and each leg.
    func anvilShapes(_ p: Pose) -> [(a: float3, b: float3, r: Float)] {
        let k = Mech.size
        var out: [(float3, float3, Float)] = [
            (p.torso.transformPoint(float3(-0.62, 0.8, 0.0) * k), p.torso.transformPoint(float3(0.62, 0.8, 0.0) * k), 0.82 * k),
            (p.pelvis.transformPoint(float3(-0.6, 0.2, 0) * k), p.pelvis.transformPoint(float3(0.6, 0.2, 0) * k), 0.42 * k),
        ]
        for i in 0..<2 {
            let arm = i == 0 ? p.armR : p.armL
            out.append((arm.transformPoint(.zero), arm.transformPoint(Mech.anvilElbow), 0.3 * k))
            out.append((p.fore[i].transformPoint(float3(0, 0, -0.45) * k), p.fore[i].transformPoint(float3(0, 0, -1.2) * k), 0.42 * k))
            out.append((p.pod[i].transformPoint(float3(0, 0.5, 0.35) * k), p.pod[i].transformPoint(float3(0, 0.5, -0.4) * k), 0.42 * k))
        }
        let fwd = float3(-sin(legYaw), 0, -cos(legYaw))
        for i in 0..<2 {
            out.append((p.hip[i], p.knee[i], spec.thighR))
            out.append((p.knee[i], p.ankle[i], spec.shinR))
            let heel = p.ankle[i] + float3(0, -0.15, 0) * k
            out.append((heel, heel + fwd * 0.45 * k, 0.3 * k))
        }
        return out
    }
}

extension Mech.Spec {
    /// The ANVIL: a fifth dearer than the first mech and a third tougher (twice the armour bought), three quarters as
    /// fast, slower to get going, its stance wide and its walk rolling.
    static let anvil = Mech.Spec(
        kind: .anvil, name: "ANVIL", price: 12000, maxHealth: 16000, baseHealth: 8000,
        radius: 1.4 * Mech.size, height: 5.0 * Mech.size, walkSpeed: 9, runSpeed: 15, dashSpeed: 34, dashTime: 0.45, dashCharges: 2,
        dashRecharge: 5, accel: 20, reach: 1.4 * Mech.size + 3, embarkTime: Mech.embarkTime,
        hipHeight: 2.12 * Mech.size, hipHalf: 0.88 * Mech.size, thigh: 1.0 * Mech.size, shin: 0.95 * Mech.size, ankle: 0.32 * Mech.size,
        waist: 0.5 * Mech.size, shoulder: float3(1.12, 1.0, 0) * Mech.size, cockpit: float3(0, 1.44, -0.3) * Mech.size,
        thighR: 0.4 * Mech.size, shinR: 0.36 * Mech.size, footR: 0.55 * Mech.size,
        strideBase: 0.5, strideGain: 0.03, bob: 0.12, lean: 0.04, liftBase: 0.2, liftGain: 0.015, footOut: 0.08,
        sway: 0.09, roll: 0.05, twist: 0.06, toeOut: 0.14, toeDip: 0.35, stompRadius: 2.1,
        viewUp: 2.25 * Mech.size, viewSide: 0, viewBack: 8.5 * Mech.size, parts: "anvil_parts.json",
        shop: [
            (.armor, 6000, "ANVIL ARMOR", "The other half of its armor: 16,000 in all."),
            (.cannon, 3500, "ANVIL PLASMA", "A plasma cannon in each fist. Heat, no ammo; Reload vents."),
            (.rockets, 3500, "ANVIL ROCKETS", "Shoulder boxes: a salvo of six rockets."),
            (.boost, 2000, "ANVIL BOOST", "Thrusters: Jump dashes, two charges."),
            (.sword, 2000, "ANVIL SMASH", "Both fists into the ground: everything round it goes."),
        ])
}

extension Game {
    // MARK: the ANVIL's weapons

    /// A pilot's plasma cannons and shoulder rockets: on the fire key the fists fire in turn while they're cool enough;
    /// Reload vents their heat early; a salvo of rockets on the grenade key or the sights key. On the host.
    func anvilWeapons(_ s: Soldier, _ m: Mech, cmd: UserCmd, pose p: Mech.Pose, ready: Bool, dt: Float) {
        let plasma = m.has(.cannon)
        m.firing = cmd.fire && ready && plasma && m.venting <= 0 && m.swingT <= 0
        if cmd.reload && ready && plasma && m.venting <= 0 && m.heat > 0.2 {
            startVent(m, full: false)
        } else if m.firing {
            while m.plasmaCool <= 0 && m.venting <= 0 {
                m.plasmaCool += Mech.plasmaInterval
                firePlasma(s, m, p, side: m.plasmaSide)
                m.plasmaSide = 1 - m.plasmaSide
                m.heat = Swift.min(1, m.heat + Mech.plasmaHeat * m.heatScale)
                if m.heat >= 1 { startVent(m, full: true) }
            }
        }
        // A salvo, a rocket at a time from each box in turn.
        if (cmd.grenade || cmd.scopeToggle) && ready && m.has(.rockets) && m.rocketCool <= 0 && m.salvoLeft == 0 {
            m.salvoLeft = m.salvoSize
            m.salvoT = 0
            m.rocketCool = m.rocketLoadTime
        }
        if m.salvoLeft > 0 {
            m.salvoT -= dt
            if m.salvoT <= 0 {
                m.salvoT = Mech.anvilSalvoGap
                m.salvoLeft -= 1
                let k = m.salvoSize - 1 - m.salvoLeft
                let tube = Mech.salvoTubes[(k / 2) % Mech.salvoTubes.count]
                let mouth = m.podTube(p, k % 2, tube)
                fireRocket(s, m, p, from: mouth)
                effects.addRocketLaunch(at: mouth, dir: p.pod[k % 2].transformDir(float3(0, 0, -1)))
            }
        }
    }

    /// Too hot (`full`), or on the pilot's word: the cannons lock while the heat goes out of the vents.
    private func startVent(_ m: Mech, full: Bool) {
        m.venting = full ? Mech.ventTime : Swift.max(0.6, Mech.ventTime * m.heat)
        m.overheated = full
        m.firing = false
        onSound?(.vent(m.pos + float3(0, m.spec.hipHeight + m.spec.waist, 0)))
    }

    /// Each step, piloted or not: the cannons cool while they rest, venting runs its course, and the fists settle back
    /// after a shot. On the host.
    func anvilIdle(_ m: Mech, _ dt: Float) {
        m.plasmaCool = Swift.max(0, m.plasmaCool - dt)
        if m.venting > 0 {
            m.venting = Swift.max(0, m.venting - dt)
            m.heat = Swift.max(0, m.heat - dt / Mech.ventTime)
            m.firing = false
            if m.venting <= 0 {
                m.heat = 0
                m.overheated = false
            }
        } else if !m.firing {
            m.heat = Swift.max(0, m.heat - Mech.plasmaCooling * dt)
        }
        anvilEffects(m, dt: dt)
    }

    /// What is only to be seen, on every Mac: the fists settling after a shot, and steam out of the vents while it vents.
    func anvilEffects(_ m: Mech, dt: Float) {
        for i in 0..<2 { m.fistKick[i] = Swift.max(0, m.fistKick[i] - dt * 6) }
        guard m.venting > 0, m.landed else { return }
        let p = pose(of: m)
        for name in [float3(-0.6, 1.25, 0.78), float3(0.6, 1.25, 0.78)] {
            let at = p.torso.transformPoint(name * Mech.size)
            let up = normalize(p.torso.transformDir(float3(0, 1, 0.45)))
            effects.addVentSteam(at: at, dir: up, amount: dt * 75, hot: m.overheated)
        }
        // And off the fists, glowing as they cool.
        for i in 0..<2 { effects.addVentSteam(at: m.fistMuzzle(p, i), dir: float3(0, 1, 0), amount: dt * 18, hot: true) }
    }

    /// A bolt from one fist toward where the pilot aims. On the host.
    func firePlasma(_ s: Soldier, _ m: Mech, _ p: Mech.Pose, side: Int) {
        let muzzle = m.fistMuzzle(p, side)
        let aim = mechAim(m)
        var dir = normalize(aim - muzzle)
        // A little scatter, more as it heats.
        let spread = Mech.plasmaSpread * (1 + 1.5 * m.heat)
        let across = normalize(cross(dir, float3(0, 1, 0)))
        let up = cross(across, dir)
        dir = normalize(dir + across * randf(-spread, spread) + up * randf(-spread, spread))
        let vel = dir * Mech.plasmaSpeed
        projectiles.append(Projectile(kind: .plasma, pos: muzzle, vel: vel, shooter: s.id, mech: m.id, life: Mech.plasmaLife, power: m.power(.cannon)))
        m.fistKick[side] = 1
        onSound?(.plasma(muzzle, own: s === player))
        noiseEvents.append((muzzle, s.team, 0))
        onNetEvent?(.plasmaShot(mech: UInt8(truncatingIfNeeded: m.id), side: UInt8(side), pos: muzzle, vel: vel))
    }

    /// On a client: a bolt the host fired, to be seen flying (the host says where it strikes).
    func clientPlasmaShot(mech id: Int, side: Int, pos: float3, vel: float3, own: Bool) {
        let m = mechs.first { $0.id & 255 == id }
        projectiles.append(Projectile(kind: .plasma, pos: pos, vel: vel, shooter: -1, mech: m?.id ?? -1, life: Mech.plasmaLife))
        if let m, side >= 0, side < 2 { m.fistKick[side] = 1 }
        onSound?(.plasma(pos, own: own))
    }

    /// A bolt bursts where it struck (`wall`, the surface, if it was one): it scorches it, hurts whoever is in its splash,
    /// sets a car by it alight, and a few to one spot of a wall melt through it. On the host.
    func plasmaImpact(_ r: Projectile, at p: float3, dir: float3, wall: RayHit?) {
        let normal = wall?.normal ?? .zero
        presentPlasmaHit(at: p, normal: normal)
        onNetEvent?(.plasmaHit(pos: p, normal: normal))
        let owner = soldier(r.shooter)
        plasmaDestruction(at: p, wall: wall, by: owner)
        guard let owner else { return }
        var (R, soldierDamage, mechDamage) = r.kind.blast
        soldierDamage *= r.power
        mechDamage *= r.power
        for v in soldiers where v.alive && v.mechID == nil && !v.kit.aboard && isEnemy(v, owner) {
            let exposed = [v.chest, v.headCenter, v.pos + float3(0, 0.3, 0)].filter { world.lineOfSight(p, $0) }
            guard let d = exposed.map({ length($0 - p) }).min(), d < R else { continue }
            var dmg = soldierDamage * (0.35 + 0.65 * (1 - d / R))
            hurtByMech(v, &dmg, by: owner, weapon: r.kind.weaponName, headshot: false)
        }
        blastMechs(at: p, by: owner, radius: R, damage: mechDamage)
    }

    /// What a bolt destroys: a car close by catches and goes up a moment later; a wall struck by enough of them in one
    /// place has a hole melted through it. On the host.
    private func plasmaDestruction(at p: float3, wall: RayHit?, by owner: Soldier?) {
        guard role != .client, let cars = map.city?.cars else { return }
        // Each bolt eats into the building it strikes (`GameCollapse.swift`).
        blastStructure(at: p, kind: Projectile.Kind.plasma.rawValue, by: owner)
        let state = world.damage.current
        cars.near(p, radius: Mech.plasmaCarReach + 3) { c in
            let d = simd_max(simd_max(c.bounds.min - p, p - c.bounds.max), .zero)
            guard length(d) <= Mech.plasmaCarReach, state.wrecks[c.prop] == nil, !pendingCarBlasts.contains(where: { $0.prop == c.prop }) else { return }
            pendingCarBlasts.append(PendingCarBlast(prop: c.prop, t: randf(0.45, 0.9), by: owner?.id ?? -1))
            effects.addFire(at: c.bounds.center + float3(0, 0.3, 0), size: 0.55, life: 1.4)
        }
        guard let w = wall, abs(w.normal.y) < 0.5 else { return }
        plasmaMarks.removeAll { time - $0.t > Mech.plasmaMeltTime }
        if let i = plasmaMarks.firstIndex(where: { length($0.pos - w.position) < 1.5 }) {
            plasmaMarks[i].hits += 1
            plasmaMarks[i].t = time
            if plasmaMarks[i].hits >= Mech.plasmaMeltHits {
                plasmaMarks.remove(at: i)
                blastWall(at: p, hit: w, kind: Projectile.Kind.plasma.rawValue)
            }
        } else {
            plasmaMarks.append((w.position, 1, time))
        }
    }

    /// Everything you see and hear of a bolt bursting, on the host and on clients alike.
    func presentPlasmaHit(at p: float3, normal: float3) {
        effects.addPlasmaHit(at: p, normal: normal)
        onSound?(.plasmaHit(p))
    }

    /// The smash lands: the shock goes out all round it, over the ground. Everyone on foot it isn't on the side of and
    /// every other squad's mech, as far out as it goes, is hurt, worst by the middle, and the mechs are shoved away; cars
    /// go up one after another as it reaches them; and walls, lamp posts and whatever else stands in the street come
    /// down. On the host.
    func smashStrike(_ s: Soldier, _ m: Mech) {
        let p = pose(of: m)
        var at = m.smashPoint(p)
        at.y = mechGround(float3(at.x, m.pos.y, at.z)) + 0.2
        let R = m.smashRadius, k = m.power(.sword)
        presentSmash(at: at, mech: m)
        onNetEvent?(.mechSmash(mech: UInt8(truncatingIfNeeded: m.id), pos: at))
        noiseEvents.append((at, s.team, 0))
        let mid = float2(m.pos.x, m.pos.z)
        func share(_ d: Float) -> Float { 1 - (1 - Mech.smashEdge) * saturate((d - R * 0.3) / (R * 0.7)) }
        for v in soldiers where v.alive && v.mechID == nil && !v.kit.aboard && isEnemy(v, s) {
            let off = float2(v.pos.x, v.pos.z) - mid, d = length(off)
            guard d < R, v.pos.y < m.pos.y + Mech.smashUp, v.pos.y > m.pos.y - 5 else { continue }
            var dmg = Mech.smashDamage * k * share(d)
            let dir = float3(off.x / Swift.max(d, 0.1), 0.8, off.y / Swift.max(d, 0.1))
            hurtByMech(v, &dmg, by: s, weapon: "Mech smash", headshot: false)
            effects.addHitSmoke(at: v.chest, dir: dir, headshot: false)
            onNetEvent?(.hitSmoke(pos: v.chest, dir: dir, headshot: false))
        }
        for o in mechs where o !== m && o.landed && !o.wrecked && o.squad != m.squad {
            let off = float2(o.pos.x, o.pos.z) - mid, l = length(off), d = Swift.max(0, l - o.spec.radius)
            // (One in the air is over it.)
            guard d < R, o.pos.y < m.pos.y + Mech.smashUp, o.pos.y > m.pos.y - Mech.smashUp else { continue }
            let hip = float3(0, o.spec.hipHeight, 0)
            let way = off / Swift.max(l, 0.1)
            meleeSparks(at: o.pos + hip * 0.5 - float3(way.x, 0, way.y) * o.spec.radius, dir: float3(way.x, 0.7, way.y), size: 1)
            let w = Mech.smashShove * share(d)
            o.vel.x += way.x * w
            o.vel.z += way.y * w
            damageMech(o, Mech.smashVsMech * k * share(d), by: s, at: o.pos + hip, from: m.pos + hip)
        }
        guard role != .client else { return }
        // The cars, each as the shock gets to it.
        if let cars = map.city?.cars {
            let state = world.damage.current
            cars.near(m.pos, radius: R) { c in
                let off = simd_max(simd_max(c.bounds.min - m.pos, m.pos - c.bounds.max), .zero)
                let d = length(float2(off.x, off.z))
                guard d < R, off.y < 5, state.wrecks[c.prop] == nil, !pendingCarBlasts.contains(where: { $0.prop == c.prop }) else { return }
                pendingCarBlasts.append(PendingCarBlast(prop: c.prop, t: d / Mech.smashSpeed + 0.02, by: s.id))
            }
        }
        // What is built: the street's furniture, and the walls round it.
        if !barrels.isEmpty { blastBarrels(at: at, by: s) }
        hurtStructure(at: m.pos + float3(0, 2, 0), damage: Mech.smashVsStructure * k, reach: R, by: s)
    }

    /// Everything you see and hear of a smash landing, on the host and on clients alike.
    func presentSmash(at p: float3, mech m: Mech?) {
        effects.addSmash(at: p, radius: m?.smashRadius ?? Mech.smashRadius) { [unowned self] q in self.mechGround(float3(q.x, p.y + 2, q.z)) }
        let own = m.map { $0.pilot != nil && $0.pilot == player?.id } ?? false
        onSound?(.explosion(p))
        onSound?(.mechStrike(p, punch: true, own: own))
        if let me = player, me.alive { shake = Swift.max(shake, saturate(1.15 - length(me.pos - p) / 70)) }
    }
}
