import Foundation
import simd

// SYLVARA: the third mech (`Tools/build_mech_sylvara.py`). Slender and about ten metres tall, a third shorter than the
// other two, in pearl-white armour over grey lit in small blue lights, its shells swept and pointed; two wings of long
// angular blades fanning up and back from behind its shoulders, and a long sniper rifle held at the shoulder.
//
// It is bought whole: $16,000 at a station, everything fitted, nothing more to buy. It is the most fragile machine of
// the three, with half the armour the first mech is dropped with (3,000). What it has instead:
//  - It flies. Jump lifts it on its thrusters, its wings spreading; held, it climbs, let go, it glides slowly down, and
//    Crouch drops it faster. The fuel lasts `flightTime` seconds of being up; when it runs out the thrusters cut and it
//    falls. It fills again on the ground.
//  - Its rifle charges for a second before each shot. While it charges, a laser runs from the rifle to where the
//    shot will land, for everyone to see, with a ring on the ground the size of the blast: whoever is in it and doesn't
//    move is hit. The shot lands where the laser was at the end: a blast five yards across (`sniperBlast`) that kills
//    anyone on foot in it and hurts a mech: less the further off, down to half at a kilometre. Then
//    the rifle needs `sniperReload` seconds before it can charge again.
//  - The sights key zooms its view four times.
// It walks and runs as the first mech does, a little quicker, and stomps people the same.
//
// The host runs it; the others are told its fuel, charge and flight (`MechNet`, as the ANVIL's heat and vent), and
// where each shot went (`NetEvent.sylvaraShot`). Each Mac traces the laser for itself.

extension Mech {
    // Flight: seconds of fuel, full; seconds on the ground to fill it from empty; how much it needs to lift off; how
    // fast it climbs, glides down and drops on Crouch, and how quickly it gets to that; how fast it flies and turns;
    // and how high over the ground under it it can go.
    static let flightTime: Float = 7
    static let flightRefill: Float = 8
    static let takeoffFuel: Float = 0.25
    static let climbSpeed: Float = 11
    static let diveSpeed: Float = 14
    static let climbAccel: Float = 18
    static let flySpeed: Float = 22
    static let flyAccel: Float = 16
    static let ceiling: Float = 60
    // Moves in the air. A barrel roll to either side (swap and Use: Q and E, the bumpers on a controller): it throws it
    // sideways at up to this speed, easing off, over this long (about twenty-nine metres), for this much of a tank of fuel,
    // and then it can't roll again for a moment. Hovering (Jump twice, quickly): it holds its height, drifting no faster
    // than this, for a steady shot; fuel burns as it does flying.
    static let rollTime: Float = 0.85
    static let rollSpeed: Float = 51
    static let rollFuel: Float = 0.1
    static let rollRest: Float = 0.35
    /// Rolling, each ankle tucked in this far below its hip and behind it (of the leg's length), and the toes pointed
    /// (radians).
    static let rollTuck = float3(0, 0.47, 0.15)
    static let rollToe: Float = 0.5
    static let doubleTap: Float = 0.3
    static let hoverDrift: Float = 5
    // Its jets hold it up with a roar no oftener than this (seconds). Coming down onto the ground, a mech's knees give for
    // this long (seconds), dropping SYLVARA's hips up to this far (metres) at the hardest landing (the others' in
    // proportion to their height, `Spec.landDrop`).
    static let jetEvery: Float = 1.1
    static let landTime: Float = 0.8
    static let landDrop: Float = 0.55 * size
    /// Come down, how far its hips tip and its body bows forward over them, and how far its rifle dips with the jolt
    /// (radians, at the hardest landing); how much further its folding wings droop; and how fast it has to be coming
    /// down (metres a second) for its knees to give at all.
    static let landHips: Float = 0.12
    static let landBow: Float = 0.18
    static let landJolt: Float = 0.1
    static let landWings: Float = 0.3
    static let landSink: Float = 1.2
    // The rifle: seconds of charge, seconds before it charges again, how far it reaches, the blast (five yards across),
    // and what it does to soldiers anywhere in it and to a mech.
    static let chargeTime: Float = 1
    static let sniperReload: Float = 1.2
    static let sniperRange: Float = 2000
    static let sniperBlast: Float = 2.3
    static let sniperDamage: Float = 1150
    static let sniperVsMech: Float = 920
    /// What is left of a shot's damage this far from the muzzle: all of it up close, falling to half at `sniperFalls`
    /// and beyond.
    static let sniperFalls: Float = 1333
    static func sniperFalloff(_ distance: Float) -> Float { 1 - 0.5 * Swift.min(Swift.max(distance, 0) / sniperFalls, 1) }
    static let sniperName = "SYLVARA rifle"
    /// It burns through this many walls on its way (a wall, a floor, a car's door), each up to `sniperPierce` thick, and
    /// lands on what is after them; not through the ground, nor anything thicker.
    static let sniperWalls = 3
    static let sniperPierce: Float = 1.6
    /// The view through the rifle's scope (the sights key): this many times closer.
    static let sylvaraZoom: Float = 4

    // Its body (`Assets/models/sylvara_parts.json`, at the parts' size times `size`): the rifle's muzzle and the laser's
    // emitter from the right shoulder; each wing's hinge on the torso (the right's; the left's is its mirror); the right
    // of the two thruster nozzles on its back (the left its mirror), and the jet down each calf, from the knee.
    static let sylvaraMuzzle = float3(-0.2, -0.1, -2.76) * size
    static let sylvaraLaser = float3(-0.2, -0.228, -1.775) * size
    /// Just behind its scope's eyepiece, from the right shoulder: where its pilot looks from through it.
    static let sylvaraScopeEye = float3(-0.2, 0.16, -0.3) * size
    static let sylvaraWingRoot = float3(0.3, 0.84, 0.24) * size
    static let sylvaraNozzle = float3(0.11, 0.4, 0.33) * size
    static let sylvaraCalfJet = float3(0, -0.62, 0.24) * size
    /// The nozzle of the thruster pod under each wing's hub (the right's; the left's its mirror).
    static let sylvaraWingJet = float3(0.08, -0.2301, 0.1561) * size
    /// The wings on the ground, as fractions of a radian: swept back this much, and dropped this much.
    static let wingSweep: Float = 0.35
    static let wingDroop: Float = 0.25
    /// Flying, as the wings spread: each foot (left, then right) out from under its hip, up from the bottom of the body
    /// and ahead of it, at the parts' size (the left leg trailing, the right knee drawn up); the toes pointed down, the
    /// hips tipped forward, and the body leaning on into the flight. The rifle stays where it's aimed.
    static let flyFeet = [float3(0, 0.35, -0.55), float3(0, 0.6, 0.12)]
    static let flyToe: Float = 0.7
    static let flyHips: Float = 0.2
    static let flyLean: Float = 0.15

    /// The wings, as posed: spread as they were built (`wings` 1) and beating slowly while it flies; on the ground (0),
    /// swept back a little and lowered.
    func sylvaraWings(_ p: inout Pose) {
        let fold = 1 - saturate(wings)
        let beat = sin(flap) * 0.08 * saturate(wings)
        for i in 0..<2 {
            let s: Float = i == 0 ? 1 : -1
            p.wing[i] = p.torso * float4x4(translation: Mech.sylvaraWingRoot * float3(s, 1, 1))
                * float4x4(rotationY: -s * Mech.wingSweep * fold) * float4x4(rotationZ: -s * (Mech.wingDroop * fold + Mech.landWings * landingDip - beat))
        }
    }

    /// How far its knees have given (0–1), come down onto the ground: down hard in the first tenth of a second, then
    /// slowly back up, over `landTime`, as deep as it came down hard (`landK`).
    var landingDip: Float {
        guard landT < Mech.landTime else { return 0 }
        let down = 1 - pow(1 - saturate(landT / 0.1), 2)
        let c = saturate((landT - 0.1) / (Mech.landTime - 0.1))
        return landK * down * (1 - c * c * (3 - 2 * c))
    }

    /// A barrel roll, as posed: its knees tucked up under it as it goes over (in over the first fifth of the roll, out
    /// again over the last third), and the whole of it turned once round the way it faces about its hips, easing in and
    /// out, so its legs go round close in rather than sweeping wide.
    func sylvaraRoll(_ p: inout Pose) {
        let t = saturate(rollT / Mech.rollTime)
        let turn = rollDir * 2 * .pi * t * t * (3 - 2 * t)
        let a = saturate(t / 0.2), b = saturate((t - 0.67) / 0.33)
        let tuck = a * a * (3 - 2 * a) * (1 - b * b * (3 - 2 * b))
        if tuck > 0 {
            let sp = spec
            let leg = sp.thigh + sp.shin
            let down = -normalize(p.pelvis.transformDir(float3(0, 1, 0))), behind = normalize(p.pelvis.transformDir(float3(0, 0, 1)))
            let ahead = -behind, across = normalize(p.pelvis.transformDir(float3(1, 0, 0)))
            for i in 0..<2 {
                let hip = p.hip[i]
                let ankle = p.ankle[i] + (hip + down * (Mech.rollTuck.y * leg) + behind * (Mech.rollTuck.z * leg) - p.ankle[i]) * tuck
                let knee = Mech.knee(hip: hip, ankle: ankle, forward: ahead, thigh: sp.thigh, shin: sp.shin)
                p.knee[i] = knee
                p.ankle[i] = ankle
                p.thigh[i] = Mech.bone(from: hip, to: knee, right: across)
                p.shin[i] = Mech.bone(from: knee, to: ankle, right: across)
                var f = p.foot[i]
                f.columns.3 = float4(ankle, 1)
                p.foot[i] = f * float4x4(rotationX: -Mech.rollToe * tuck)
            }
        }
        let c = p.pelvis.transformPoint(.zero)
        let r = float4x4(translation: c) * float4x4(rotationY: yaw) * float4x4(rotationZ: -turn) * float4x4(rotationY: -yaw)
            * float4x4(translation: -c)
        p.pelvis = r * p.pelvis
        p.torso = r * p.torso
        p.armR = r * p.armR
        p.armL = r * p.armL
        for i in 0..<2 {
            p.thigh[i] = r * p.thigh[i]
            p.shin[i] = r * p.shin[i]
            p.foot[i] = r * p.foot[i]
            p.wing[i] = r * p.wing[i]
            p.hip[i] = r.transformPoint(p.hip[i])
            p.knee[i] = r.transformPoint(p.knee[i])
            p.ankle[i] = r.transformPoint(p.ankle[i])
        }
    }

    /// SYLVARA's shape for bullets: capsules round the chest, the head and the hips, each arm and the rifle, each wing's
    /// two longest blades, and each leg and foot. Slimmer all round than the others.
    func sylvaraShapes(_ p: Pose) -> [(a: float3, b: float3, r: Float)] {
        let k = Mech.size
        var out: [(float3, float3, Float)] = [
            (p.torso.transformPoint(float3(-0.24, 0.55, 0.0) * k), p.torso.transformPoint(float3(0.24, 0.55, 0.0) * k), 0.34 * k),
            (p.torso.transformPoint(float3(0, 0.98, -0.02) * k), p.torso.transformPoint(float3(0, 1.22, 0.02) * k), 0.14 * k),
            (p.pelvis.transformPoint(float3(-0.24, 0.0, 0) * k), p.pelvis.transformPoint(float3(0.24, 0.0, 0) * k), 0.22 * k),
            (p.armR.transformPoint(float3(0.06, -0.08, 0) * k), p.armR.transformPoint(float3(0.22, -0.42, -0.24) * k), 0.12 * k),
            (p.armR.transformPoint(float3(0.22, -0.42, -0.24) * k), p.armR.transformPoint(float3(-0.19, -0.25, -0.46) * k), 0.11 * k),
            (p.armR.transformPoint(float3(-0.2, -0.1, -0.3) * k), p.armR.transformPoint(Mech.sylvaraMuzzle), 0.1 * k),
            (p.armL.transformPoint(float3(-0.06, -0.08, 0) * k), p.armL.transformPoint(Mech.sylvaraElbow * k), 0.12 * k),
            (p.armL.transformPoint(Mech.sylvaraElbow * k), p.armL.transformPoint(Mech.sylvaraWrist * k), 0.11 * k),
        ]
        for i in 0..<2 {
            let s: Float = i == 0 ? 1 : -1
            let hub = p.wing[i].transformPoint(float3(s * 0.15, 0.05, 0.03) * k)
            out.append((hub, p.wing[i].transformPoint(float3(s * 0.96, 0.66, 0.66) * k), 0.16 * k))
            out.append((hub, p.wing[i].transformPoint(float3(s * 0.75, 0.14, 0.62) * k), 0.14 * k))
            out.append((p.hip[i], p.knee[i], spec.thighR))
            out.append((p.knee[i], p.ankle[i], spec.shinR))
            let heel = p.foot[i].transformPoint(float3(0, -0.12, 0.06) * k)
            out.append((heel, p.foot[i].transformPoint(float3(0, -0.17, -0.42) * k), 0.12 * k))
        }
        return out
    }
}

extension Mech.Spec {
    /// SYLVARA: the dearest of the three and the frailest (half the first mech's armour as it is dropped, and no more to
    /// buy), a little quicker on its feet, a third shorter and narrow. Its legs are shorter too, so its strides are.
    static let sylvara = Mech.Spec(
        kind: .sylvara, name: "SYLVARA", price: 16000, maxHealth: 3000, baseHealth: 3000,
        radius: 0.85 * Mech.size, height: 3.6 * Mech.size, walkSpeed: 13, runSpeed: 21, dashSpeed: 0, dashTime: 0, dashCharges: 0,
        dashRecharge: 1, accel: 30, reach: 0.85 * Mech.size + 3, embarkTime: 5.0,
        hipHeight: 1.98 * Mech.size, hipHalf: 0.28 * Mech.size, thigh: 0.84 * Mech.size, shin: 0.96 * Mech.size, ankle: 0.22 * Mech.size,
        waist: 0.2 * Mech.size, shoulder: float3(0.46, 0.7, 0.02) * Mech.size, cockpit: float3(0, 0.76, -0.1) * Mech.size,
        thighR: 0.2 * Mech.size, shinR: 0.16 * Mech.size, footR: 0.2 * Mech.size,
        strideBase: 0.307, strideGain: 0.0331, bob: 0.08, lean: 0.07, liftBase: 0.2, liftGain: 0.016, footOut: 0.02,
        sway: 0.03, roll: 0.04, twist: 0.08, toeOut: 0, toeDip: 0, stompRadius: 1.5,
        viewUp: 1.3 * Mech.size, viewSide: 0.95 * Mech.size, viewBack: 6.8 * Mech.size, parts: "sylvara_parts.json", shop: [])
}

extension Game {
    // MARK: flight

    /// Its pilot's input in the air: Jump lifts it off (with fuel enough) and, held, climbs; Crouch dives; with neither
    /// it holds its height (and, going nowhere, hovers); it flies where they steer. Jump twice quickly and it stops
    /// flying, as in a creative mode; swap and Use roll it to the left and the right. Sets its velocity, all three ways. On the host, and on a client
    /// for its own pilot (`mechPredict`), where what is played on again is not heard again.
    func sylvaraFlight(_ s: Soldier, _ m: Mech, cmd: UserCmd, wish: float2, running: Bool, ready: Bool, dt: Float) {
        let sp = m.spec
        let g = mechGround(m.pos)
        let height = m.pos.y - g
        let tap = cmd.jump && !s.motion.jumpHeld && ready
        m.jumpTapT += dt
        if !m.aloft && tap && m.fuel >= Mech.takeoffFuel {
            m.aloft = true
            m.vel.y = Swift.max(m.vel.y, 4)
            if !replayingPrediction {
                onSound?(.sylvaraJet(m.pos + float3(0, Mech.size * 2, 0), own: s === player, burst: true))
                // The roar as they hold it up comes after, not on top of this one.
                m.jetT = Mech.jetEvery
            }
            m.jumpTapT = 0
        } else if m.aloft && tap {
            if m.jumpTapT < Mech.doubleTap {
                // Jump twice quickly, as in a creative mode: flying off. The thrusters cut and she falls; Jump lifts her
                // again, with the fuel for it.
                m.aloft = false
                m.rollT = 0
                if !replayingPrediction { onSound?(.vent(m.pos + float3(0, sp.hipHeight + sp.waist, 0))) }
                m.jumpTapT = 9
            } else {
                m.jumpTapT = 0
            }
        }
        if m.aloft {
            m.fuel -= dt / m.flightTime
            if m.fuel <= 0 {
                // Spent: the thrusters cut and it falls.
                m.fuel = 0
                m.aloft = false
                if !replayingPrediction { onSound?(.vent(m.pos + float3(0, sp.hipHeight + sp.waist, 0))) }
            }
        }
        // Up there with neither Jump nor Crouch held and going nowhere, she hovers: held where she is, for a steady shot.
        m.hover = m.aloft && !cmd.jump && !cmd.crouch && length_squared(wish) < 0.01
        m.thrust = m.aloft && (cmd.jump || m.hover)
        // A barrel roll, in the air, with the fuel for it.
        m.rollWait = Swift.max(0, m.rollWait - dt)
        if m.aloft && cmd.roll != 0 && m.rollT <= 0 && m.rollWait <= 0 && m.fuel > Mech.rollFuel {
            m.rollT = 1e-4
            m.rollDir = cmd.roll < 0 ? -1 : 1
            m.fuel -= Mech.rollFuel
            if !replayingPrediction { onSound?(.sylvaraJet(m.pos + float3(0, Mech.size * 2, 0), own: s === player, burst: true)) }
        }
        // Across: flying, as fast as it flies (hovering, hardly at all); falling with nothing holding it up, it keeps
        // going as it was.
        let onGround = height < 0.05
        var v = float2(m.vel.x, m.vel.z)
        if m.aloft || onGround {
            let fly = m.hover ? Mech.hoverDrift : Mech.flySpeed
            let target = wish * (m.aloft ? fly : running ? sp.runSpeed : sp.walkSpeed) * (ready ? 1 : 0)
            let dv = target - v
            let most = (m.aloft ? Mech.flyAccel : sp.accel) * dt
            v += length(dv) > most ? normalize(dv) * most : dv
        }
        if m.rollT > 0 {
            // Thrown to the side, easing off through the roll.
            let side = float2(cos(m.yaw), -sin(m.yaw)) * m.rollDir
            let f = m.rollT / Mech.rollTime
            v += side * (Mech.rollSpeed * (1 - f * f) - dot(v, side))
            m.rollT += dt
            if m.rollT >= Mech.rollTime {
                m.rollT = 0
                m.rollWait = Mech.rollRest
            }
        }
        m.vel.x = v.x
        m.vel.z = v.y
        guard m.aloft else { return }
        // Up and down: Jump climbs, Crouch dives, and with neither she holds her height.
        var want: Float = cmd.jump ? Mech.climbSpeed : cmd.crouch ? -Mech.diveSpeed : 0
        if height > Mech.ceiling { want = Swift.min(want, 0) }
        let dv = want - m.vel.y
        m.vel.y += simd_clamp(dv, -Mech.climbAccel * dt, Mech.climbAccel * dt)
        // Settled back onto the ground with Jump let go: down, and walking again.
        if onGround && !cmd.jump && m.vel.y <= 0 {
            m.aloft = false
            m.thrust = false
            m.hover = false
            m.rollT = 0
            m.vel.y = 0
        }
    }

    // MARK: the rifle

    /// The fire key starts a charge (when the rifle is ready); when it is full it fires, wherever the laser is then.
    /// On the host.
    func sylvaraWeapons(_ s: Soldier, _ m: Mech, cmd: UserCmd, pose p: Mech.Pose, ready: Bool, dt: Float) {
        // A special round loaded (`SylvaraRounds.swift`); the MK-Ultra round fired on its knee (`MindControl.swift`).
        sylvaraLoad(s, m, cmd: cmd, ready: ready)
        if ultraStep(s, m, cmd: cmd, pose: p, ready: ready, dt: dt) { return }
        if m.chargeT > 0 {
            m.chargeT += dt
            if m.chargeT >= m.chargeTime {
                m.chargeT = 0
                m.rocketCool = Mech.sniperReload
                if m.round == .standard { fireSylvara(s, m, p) } else { fireRound(s, m, p, m.round) }
            }
        } else if m.round == .ultra {
            // Loaded with the MK-Ultra round, in the air: it can't be fired till she's down.
            m.firing = false
            return
        } else if cmd.fire && ready && m.rocketCool <= 0 {
            m.chargeT = dt
            onSound?(.sniperCharge(m.gunMuzzle(p), own: s === player))
        }
        m.firing = m.chargeT > 0
    }

    /// Each step, piloted or not, on the host: the rifle reloads (`updateMechs`), fuel fills on the ground, and what is
    /// only to be seen.
    func sylvaraIdle(_ m: Mech, _ dt: Float) {
        if !m.aloft && m.pos.y <= mechGround(m.pos) + 0.05 { m.fuel = Swift.min(1, m.fuel + dt / m.flightRefill) }
        m.ultraCool = Swift.max(0, m.ultraCool - dt)
        m.mendCool = Swift.max(0, m.mendCool - dt)
        m.surgeCool = Swift.max(0, m.surgeCool - dt)
        sylvaraEffects(m, dt: dt)
    }

    /// On every Mac: the wings spread as it flies and fold as it lands, beating slowly; the jets roar now and then while
    /// they lift it; and where the laser falls while it charges.
    func sylvaraEffects(_ m: Mech, dt: Float) {
        m.wings += ((m.aloft ? 1 : 0) - m.wings) * Swift.min(1, dt * 3.5)
        m.hoverK += ((m.aloft && m.hover ? 1 : 0) - m.hoverK) * Swift.min(1, dt * 4)
        m.flap += dt * (m.thrust ? 6 : 2.2)
        if m.flap > 1000 { m.flap -= 2 * .pi * 159 }
        // The jets' roar while they hold it up is a loop of its own, following its thrust and fuel
        // (`Game.mechAmbience`); only their lighting is heard from here.
        m.jetT = Swift.max(0, m.jetT - dt)
        // Coming down onto the ground, its knees give, as every mech's do (`Game.noteLanding`, `landingDip`); its held
        // jets are a loop the audio follows (`setMechAmbience`), not a sound played here.
        m.laserEnd = m.chargeT > 0 && m.landed ? (m.round == .standard ? sylvaraTrace(m, pose(of: m)).point : roundTrace(m, pose(of: m), m.round).point) : nil
    }

    /// Where a shot from it would land now: from the muzzle toward where its pilot aims (`mechAim`), through up to
    /// `Mech.sniperWalls` walls, to the next wall, enemy on foot or other squad's mech in the way. What the laser shows,
    /// and where the shot goes; `pierced` are where it went into the walls it burnt through (`t` from the muzzle).
    func sylvaraTrace(_ m: Mech, _ p: Mech.Pose) -> (point: float3, dir: float3, wall: RayHit?, pierced: [RayHit], mech: Mech?) {
        let muzzle = m.gunMuzzle(p)
        let shooter = m.pilot.flatMap(soldier)
        let dir = normalize(mechAim(m) - muzzle + float3(0, 1e-4, 0))
        var pierced: [RayHit] = []
        var wall: RayHit?
        var along: Float = 0
        while along < Mech.sniperRange {
            let from = muzzle + dir * along
            guard let h = world.shotCast(origin: from, dir: dir, maxT: Mech.sniperRange - along) else { break }
            let hit = RayHit(t: along + h.t, position: h.position, normal: h.normal, isMetal: h.isMetal, fence: h.fence)
            guard pierced.count < Mech.sniperWalls, !h.fence, let through = sylvaraThrough(at: h.position, dir: dir) else {
                wall = hit
                break
            }
            // A sliver of trim or a sign is burnt through on the way, not counted.
            if through > 0.08 { pierced.append(hit) }
            along = hit.t + through + 0.03
        }
        var best = wall?.t ?? Mech.sniperRange
        var struck = wall
        var hull: Mech?
        for t in soldiers where t.alive && t.mechID == nil && !t.kit.aboard && (shooter.map({ isEnemy(t, $0) }) ?? true) {
            if let (d, _) = hitTest(t, origin: muzzle, dir: dir, maxT: best) {
                best = d
                struck = nil
                hull = nil
            }
        }
        for o in mechs where o !== m && o.landed && o.squad != m.squad {
            if let d = mechHit(o, origin: muzzle, dir: dir, maxT: best) {
                best = d
                struck = nil
                hull = o
            }
        }
        // An enemy cleric's bubble stops it on its face.
        if let b = bubbleWall(muzzle, dir, maxT: best, squad: m.squad) {
            best = b.t
            struck = nil
            hull = nil
        }
        return (muzzle + dir * best, dir, struck, pierced.filter { $0.t < best }, hull)
    }

    /// How far a shot going `dir` goes through what it struck at `p` before it is out the other side: the first point
    /// past it outside everything solid. Nil for the ground, and for anything thicker than it burns through.
    func sylvaraThrough(at p: float3, dir: float3) -> Float? {
        if let g = world.terrain?.raycast(origin: p - dir * 0.15, dir: dir, maxT: 0.3), g.t < 0.25 { return nil }
        let step: Float = 0.04
        var t: Float = step
        while t <= Mech.sniperPierce {
            let q = p + dir * t
            if !world.overlaps(AABB(min: q - 0.012, max: q + 0.012)) {
                // Out of the collision; out of what is drawn too, a little further on if it stands proud of it.
                if let again = world.shotCast(origin: q, dir: dir, maxT: 0.12), again.t < 0.1 {
                    t += again.t + step
                    continue
                }
                return t
            }
            t += step
        }
        return nil
    }

    /// The shot: down the laser to where it falls, burning a hole through each wall on the way, and the blast there.
    /// On the host.
    private func fireSylvara(_ s: Soldier, _ m: Mech, _ p: Mech.Pose) {
        let trace = sylvaraTrace(m, p)
        let muzzle = m.gunMuzzle(p)
        presentSylvaraShot(from: muzzle, to: trace.point, mech: m, own: s === player)
        onNetEvent?(.sylvaraShot(mech: UInt8(truncatingIfNeeded: m.id), from: muzzle, to: trace.point))
        noiseEvents.append((muzzle, s.team, 0))
        glassStruck(from: muzzle, dir: trace.dir, len: length(trace.point - muzzle))
        for h in trace.pierced {
            // A neat hole where it went in (and the part of the building it went through hurt: `GameCollapse`), and
            // the scorch round it.
            blastWall(at: h.position, hit: h, kind: WallHole.laser)
            blastStructure(at: h.position, kind: WallHole.laser, by: s)
            effects.addScorch(at: h.position, normal: h.normal)
            onNetEvent?(.impact(pos: h.position, normal: h.normal, metal: h.isMetal, size: 200))
        }
        // On an enemy cleric's bubble: the bubble takes it whole, and those in it nothing more of it.
        let range = length(trace.point - muzzle)
        if let b = bubbleWall(muzzle, trace.dir, maxT: range + 0.2, squad: m.squad), b.t > range - 0.2 {
            bubbleSheltering = b.cleric
            strikeBubble(b.cleric, Mech.sniperVsMech * m.power(.cannon) * Mech.sniperFalloff(range), at: trace.point)
        }
        // Straight onto a mech's weak spot (`hitZone`): half as much again to it.
        let weak = trace.mech.flatMap { sylvaraWeak($0, point: trace.point, dir: trace.dir, from: muzzle) ? $0 : nil }
        sylvaraBlast(at: trace.point, dir: trace.dir, wall: trace.wall, by: s, range: range, weak: weak)
        bubbleSheltering = nil
    }

    /// The blast where a shot lands: the wall and cars there (as a mech rocket's), everyone on foot of another side in
    /// it and in sight of it killed outright, and other squads' mechs badly hurt. On the host.
    func sylvaraBlast(at p: float3, dir: float3, wall: RayHit?, by owner: Soldier, range: Float, weak: Mech? = nil) {
        blastDestruction(at: p, wall: wall, kind: Projectile.Kind.mechRocket.rawValue, by: owner)
        // The rifle's mark (`MechMarks.swift`).
        let k = (mech(piloting: owner).map { $0.isSylvara ? $0.power(.cannon) : 1 } ?? 1) * Mech.sniperFalloff(range)
        for v in sylvaraCaught(at: p, dir: dir, by: owner) {
            var dmg = Mech.sniperDamage * k
            hurtByMech(v, &dmg, by: owner, weapon: Mech.sniperName, headshot: false)
        }
        if let weak, weak.squad != owner.squad {
            damageMech(weak, Mech.sniperVsMech * k * Mech.sniperWeak, by: owner, at: p, weakSpot: true, parry: true)
        }
        blastMechs(at: p, by: owner, radius: Mech.sniperBlast, damage: Mech.sniperVsMech * k, sparing: weak?.id, parry: true)
    }

    /// Those on foot a blast at `p` takes: its owner's enemies with a part of them in reach and in sight of it, seen from
    /// just off what it struck, so the wall itself doesn't hide those standing at it.
    func sylvaraCaught(at p: float3, dir: float3, by owner: Soldier) -> [Soldier] {
        let from = p - dir * 0.2
        return soldiers.filter { v in
            guard v.alive && v.mechID == nil && !v.kit.aboard && isEnemy(v, owner) else { return false }
            let exposed = [v.chest, v.headCenter, v.pos + float3(0, 0.3, 0)].filter { world.lineOfSight(from, $0) }
            return (exposed.map { length($0 - p) }.min() ?? .greatestFiniteMagnitude) < Mech.sniperBlast
        }
    }

    /// What a shot fired now would do, for its pilot's scope: where it would land, and who on foot and which mechs its
    /// blast would catch, as `sylvaraBlast` takes them.
    func sylvaraWouldHit(_ m: Mech) -> (point: float3, soldiers: [Soldier], mechs: [Mech]) {
        let trace = sylvaraTrace(m, pose(of: m))
        guard let pilot = m.pilot.flatMap(soldier) else { return (trace.point, [], []) }
        let caught = sylvaraCaught(at: trace.point, dir: trace.dir, by: pilot)
        let hulls = mechs.filter { $0 !== m && $0.landed && $0.squad != m.squad && blastDistance($0, trace.point) < Mech.sniperBlast }
        return (trace.point, caught, hulls)
    }

    /// Everything you see and hear of a shot, on the host and on clients alike: the flash at the muzzle, the bolt of
    /// light down to where it lands, the blast there, and the kick of it for anyone near either end.
    func presentSylvaraShot(from a: float3, to b: float3, mech m: Mech?, own: Bool) {
        effects.addBeam(from: a, to: b)
        effects.addGrenadeBlast(at: b)
        effects.addSylvaraFlash(at: a)
        effects.addLight(b + float3(0, 1, 0), color: float3(5, 9, 16), radius: 18, life: 0.4)
        if let ground = world.raycast(origin: b + float3(0, 0.3, 0), dir: float3(0, -1, 0), maxT: 1.2) {
            effects.addScorch(at: ground.position, normal: ground.normal)
        }
        onSound?(.sniperShot(a, own: own))
        onSound?(.explosion(b))
        if let m { m.chargeT = 0; m.laserEnd = nil }
        if let me = player, me.alive {
            let near = Swift.max(saturate(1 - length(me.pos - b) / 30), own ? 0.35 : 0)
            shake = Swift.max(shake, near * 0.8)
        }
    }

    /// On a client: a shot the host fired.
    func clientSylvaraShot(mech id: Int, from a: float3, to b: float3, you: Int) {
        let m = mechs.first { $0.id & 255 == id }
        presentSylvaraShot(from: a, to: b, mech: m, own: m?.pilot == you)
        if let m { m.rocketCool = Mech.sniperReload }
    }

    /// On a client, when the host says a SYLVARA has begun to charge: the whine of it.
    func clientSylvaraCharge(_ m: Mech, you: Int) {
        onSound?(.sniperCharge(m.gunMuzzle(pose(of: m)), own: m.pilot == you))
    }
}
