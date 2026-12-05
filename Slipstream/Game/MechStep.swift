import simd

// How a mech's feet step (`Mech.pose`), the same on every Mac from what is synced (where it is and how fast it goes, its
// stride, legYaw, yaw, dashT, swing, health), but for how each foot that is down is turned as the legs turn over it,
// which each Mac keeps for itself (`Game.turnFeet`):
//
// Each foot is planted where it came down for as long as it bears the weight, then lifted and swung forward to come
// down again ahead, at a fixed point in the stride: the left foot (0) as the stride passes each even multiple of pi, the
// right as it passes each odd one (`footfallPhase` from there). The stride runs by the length of a step, so a foot
// that is down stays put; below a walk the steps shorten, so it stays put however slowly it goes (in `mechMove` and
// `clientStepMechs` alike: `strideOn`). The hips sit lower the longer the step, so a leg never reaches its full length,
// and are lowest just after a foot comes down.
//
// The legs turn to the way it moves (or away from it, walking backwards), up to `legClamp` either side of where it aims;
// across that, it crabs, its feet stepping across and wider apart. Standing, they come round under the hull a step at a
// time once it has turned far enough, each foot kept facing the way it was put down. Dashing, its feet stop stepping
// and it glides low on its thrusters, leaning in. Every landing (off a ledge, out of the sky, SYLVARA out of the air)
// buckles its knees (`noteLanding`, `landingDip`).

extension Mech.Spec {
    /// The share of a full step's length it takes at a speed: shorter, quicker steps below a walk, and in proportion to
    /// its speed below a creep.
    func stepScale(_ speed: Float) -> Float {
        let creep: Float = 2
        let at = pow(saturate(Swift.max(speed, creep) / walkSpeed), 0.6)
        return speed < creep ? at * speed / creep : at
    }

    /// The share of the cycle each foot is down: a little over half at a walk, both down a moment as a step lands; half
    /// at a run.
    func duty(_ speed: Float) -> Float {
        0.5 + 0.06 * (1 - saturate((speed - walkSpeed) / Swift.max(runSpeed - walkSpeed, 1)))
    }

    /// The furthest a leg reaches as it walks: hip to ankle with the knee still bent to 150°.
    var walkReach: Float { (thigh * thigh + shin * shin + 2 * thigh * shin * cos(Float.pi / 6)).squareRoot() }

    /// The hips' height standing; how much lower its hips go the hardest it lands (`landingDip`), in proportion to its
    /// height (SYLVARA's is `Mech.landDrop`).
    var landDrop: Float { Mech.landDrop * hipHeight / Mech.Spec.sylvara.hipHeight }

    /// The pilot's camera, at each footfall: how far it drops (metres) at a walk.
    var footfallKick: Float {
        switch kind {
        case .standard: return 0.04 * Mech.size
        case .anvil: return 0.05 * Mech.size
        case .sylvara: return 0.025 * Mech.size
        }
    }
}

extension Mech {
    /// Where each foot comes down: this far past kπ of the stride (radians; the left foot at even k, the right at odd).
    static let footfallPhase: Float = 0
    /// Turning where it stands: the legs' quickest turn (radians a second) and how fast the stride runs meanwhile.
    static let turnLegRate: Float = 1.6
    static let turnStepRate: Float = 2.2 * .pi
    /// How far either side of where it aims its legs turn to the way it moves (radians); across that, it crabs. How fast
    /// they turn at most (radians a second).
    static let legClamp: Float = 0.87
    static let legTurnRate: Float = 3

    /// A foot's way through one cycle of the stride (`phase`, 0 as it comes down): how far ahead of the hips it is
    /// along the way the mech moves (+1 as it comes down, -1 as it lifts, in steps), and how far up (0–1). Down for
    /// `duty` of the cycle, going back as the body goes over it; then up and forward, setting down moving as the ground
    /// does under the body.
    static func footPath(_ phase: Float, duty: Float) -> (ahead: Float, up: Float) {
        let f = phase - 2 * .pi * (phase / (2 * .pi)).rounded(.down)
        let down = 2 * .pi * duty
        if f <= down { return (1 - 2 * f / down, 0) }
        let u = (f - down) / (2 * .pi - down)
        let m = -2 * (2 * .pi - down) / down
        let ahead = -4 * u * u * u + 6 * u * u - 1 + m * (2 * u * u * u - 3 * u * u + u)
        return (ahead, sin(.pi * u))
    }

    /// How far through a thruster dash's surge it is, 0–1, from how fast it goes: its steps give way to a glide.
    var surge: Float {
        guard !isSylvara, spec.dashSpeed > spec.runSpeed + 2 else { return 0 }
        return saturate((speed - spec.runSpeed - 1) / (spec.dashSpeed - spec.runSpeed - 1))
    }

    /// The way it moves over the ground, or the way its legs face where it stands.
    var stepDir: float3 {
        let s = speed
        return s > 0.05 ? float3(vel.x / s, 0, vel.z / s) : float3(-sin(legYaw), 0, -cos(legYaw))
    }

    /// How far across its legs it moves: 0 along them (either way), 1 straight across.
    var crab: Float {
        let d = stepDir
        return abs(cos(legYaw) * d.x - sin(legYaw) * d.z) * saturate((speed - 0.3) / 1.2)
    }

    /// Half a step's length now: as its spec has it at this speed, shorter below a walk and crabbing.
    var stepHalf: Float { spec.strideHalf(speed) * spec.stepScale(speed) * (1 - 0.35 * crab) }

    /// How fast the stride runs walking (radians a second): by the step's length, so a foot that is down stays put.
    var strideRate: Float { speed * .pi / (2 * Swift.max(stepHalf, 0.05)) }

    /// Standing, turned far enough from its legs: they come round under it a step at a time, until they are nearly
    /// under it and both feet are down. A step begun (turning, or walking as it stopped) is finished at the same pace.
    var stepsRound: Bool {
        guard speed <= 0.6, landed else { return false }
        let twist = abs(wrapAngle(yaw - legYaw))
        let midStep = abs(stride - (stride / .pi).rounded() * .pi) > 0.02
        return twist > 0.6 || midStep
    }

    /// How fast its legs come round meanwhile (radians a second, toward where it aims), slowing over the last few degrees.
    var turnRate: Float {
        let twist = wrapAngle(yaw - legYaw)
        return (twist < 0 ? -1 : 1) * Swift.min(Mech.turnLegRate, abs(twist) * 4)
    }

    /// The stride over a step of time: on by the step walking (held, the feet down, through a dash's surge); round
    /// through steps turning where it stands, stopping as a foot comes down with the legs under it; settling with both
    /// feet down standing. In `mechMove` and on a client for everyone else's (`clientStepMechs`) alike.
    func strideOn(_ dt: Float) {
        if speed > 0.6 {
            let s = surge
            stride += strideRate * (1 - s) * dt
            if s > 0 {
                let rest = (stride / .pi).rounded() * .pi
                stride += (rest - stride) * Swift.min(1, dt * 12 * s)
            }
        } else if stepsRound {
            let next = stride + Mech.turnStepRate * dt
            let land = ((stride + 0.02) / .pi).rounded(.down) * .pi + .pi
            stride = next >= land && abs(wrapAngle(yaw - legYaw)) <= 0.1 ? land : next
        } else {
            let rest = (stride / .pi).rounded() * .pi
            stride += (rest - stride) * Swift.min(1, dt * 6)
        }
        if stride > 1000 { stride -= 2 * .pi * 159 }
    }

    /// The legs over a step of time, on the ground: toward the way it moves, or away from it walking backwards (once
    /// it is going more than a little back, and until it is going a little forward again), never further than
    /// `legClamp` from where it aims, and not while it is still coming to a stop against the way it is steered.
    /// Standing, round under it a step at a time (`stepsRound`). On the host and for the player's own on a client.
    func legsOn(wish: float2, dt: Float) {
        guard speed > 0.6 else {
            if stepsRound { legYaw += turnRate * dt }
            return
        }
        // Braking against where it is steered: the legs hold until it is going the new way.
        let v = float2(vel.x, vel.z)
        if length(wish) > 0.1 && dot(v, wish) < 0 { return }
        let moveYaw = atan2(-vel.x, -vel.z)
        let off = cos(wrapAngle(moveYaw - yaw))
        let backNow = cos(wrapAngle(moveYaw - legYaw)) < 0
        let backward = backNow ? off < 0.05 : off < -0.35
        let want = backward ? moveYaw + .pi : moveYaw
        let target = yaw + simd_clamp(wrapAngle(want - yaw), -Mech.legClamp, Mech.legClamp)
        let turn = wrapAngle(target - legYaw) * Swift.min(1, dt * 5)
        legYaw += simd_clamp(turn, -Mech.legTurnRate * dt, Mech.legTurnRate * dt)
    }

    /// The way its feet step now: half a step's travel each way (metres, along `dir`), the duty, how high a foot
    /// lifts, how far out from the middle each is, how low its hips sit to keep the legs bent at the ends of a step, and
    /// how far they bob.
    struct Gait {
        var reach: Float = 0
        var duty: Float = 0.5
        var lift: Float = 0
        var width: Float = 0
        var dir = float3(0, 0, -1)
        var sink: Float = 0
        var bob: Float = 0
    }

    /// Its gait as it moves now, with its legs hanging `hang` (0–1) in the air.
    func gait(hang: Float) -> Gait {
        let sp = spec
        var g = Gait()
        let s = surge
        let v = speed
        let moving = saturate(v / sp.walkSpeed) * (1 - hang)
        g.duty = sp.duty(v)
        g.dir = stepDir
        g.reach = 2 * g.duty * stepHalf * (1 - 0.45 * s) * (1 - hang)
        // Crabbing, the feet go wider apart, so the one stepping across never meets the other.
        let base = sp.hipHalf + sp.footOut * Mech.size
        g.width = Swift.max(base, 0.9 * sp.footR + crab * g.reach)
        g.lift = (sp.liftBase + sp.liftGain * Swift.min(v, 20)) * Mech.size * Swift.max(sp.stepScale(v), 0.6) * (1 - s) * (1 - hang)
            + 0.1 * Mech.size * s
        g.bob = sp.bob * Mech.size * moving * (1 - s)
        // Low enough that a leg reaching to either end of a step (out to the side as well, crabbing) is still bent;
        // standing, as it was built.
        let c = crab
        let along = g.reach * (1 - c * c).squareRoot(), out = g.width - sp.hipHalf + c * g.reach
        let need = sp.ankle + Swift.max(sp.walkReach * sp.walkReach - along * along - out * out, 0).squareRoot()
        g.sink = Swift.max(0, sp.hipHeight - 0.9 * g.bob - need) * saturate(v / 3) * (1 - hang)
        return g
    }

    /// How far the hips are down from the bob at a point in the stride: lowest just after each foot comes down.
    static func bobDrop(_ stride: Float, _ amount: Float) -> Float {
        amount * (0.5 + 0.5 * cos(2 * (stride - footfallPhase - 0.3)))
    }

    /// SYLVARA braced to fire (0–1): settling into it over the charge, holding through the shot, standing up again
    /// half a second after.
    var brace: Float {
        guard isSylvara, landed else { return 0 }
        let charge = chargeT > 0 ? saturate(chargeT / 0.3) : 0
        let after = rocketCool > 0 ? 1 - saturate((Mech.sniperReload - rocketCool) / 0.5) : 0
        return Swift.max(charge, after)
    }

    /// The sword's stroke (the first mech's): how far the hips go into it, 0–1, forward and down with the cut.
    var swingLunge: Float {
        guard swingT > 0, !isAnvil else { return 0 }
        let t = swingT / Mech.swingTime
        func ease(_ x: Float) -> Float { let c = saturate(x); return c * c * (3 - 2 * c) }
        return ease((t - 0.3) / 0.3) * (1 - ease((t - 0.7) / 0.3))
    }

    /// The blade (the first mech's sword), as posed: its hinge's frame (the blade along its -z) and its tip. Folded back
    /// along the forearm (pi), it swings up through pointing straight up to straight out (0), and on a little past it as
    /// the cut lands (`Tools/build_mech_sword.py`, `Assets/models/mech_sword.json`).
    func blade(_ p: Pose) -> (hinge: float4x4, tip: float3) {
        let t = swingT / Mech.swingTime
        let angle = Float.pi * (1 - bladeOut) - 0.3 * saturate((t - 0.45) / 0.1) * (1 - saturate((t - 0.7) / 0.2))
        let hinge = p.armL * float4x4(translation: Mech.swordHinge * Mech.size) * float4x4(rotationX: angle)
        return (hinge, hinge.transformPoint(float3(0, 0, -Mech.swordLength)))
    }

    /// The first mech's cannon flash, on and off fifteen times a second while it fires.
    func cannonFlash(time: Float) -> Bool {
        firing && spin >= 1 && !overheated && (time * 15 - (time * 15).rounded(.down)) < 0.5
    }

    // MARK: what is only to be seen

    /// A shot's kick over time since (seconds): sharp, then gone in about a tenth of a second.
    static func kick(_ t: Float, rise: Float = 0.03) -> Float {
        guard t >= 0, t < rise * 12 else { return 0 }
        let x = t / rise
        return x * exp(1 - x)
    }

    /// Its rockets' kick now (0–1): each rocket of a salvo kicking the arm (the first mech) or the box (the ANVIL,
    /// right then left) it leaves, from how long since the salvo began (`rocketCool`). Right, then left.
    var rocketKick: (right: Float, left: Float) {
        guard rocketCool > 0, !isSylvara else { return (0, 0) }
        let anvil = isAnvil
        let since = (anvil ? Mech.anvilRocketReload : Mech.rocketReload) - rocketCool
        let n = anvil ? Mech.anvilSalvo : Mech.salvo
        let gap = anvil ? Mech.anvilSalvoGap : Mech.salvoGap
        guard since < Float(n) * gap + 0.4 else { return (0, 0) }
        var r: Float = 0, l: Float = 0
        for k in 0..<n {
            let a = Mech.kick(since - Float(k) * gap)
            if anvil && k % 2 == 0 { r = Swift.max(r, a) } else { l = Swift.max(l, a) }
        }
        return (r, l)
    }

    /// SYLVARA's rifle's kick (0–1), from how long since the shot (`rocketCool`).
    var shotKick: Float {
        guard isSylvara, rocketCool > 0 else { return 0 }
        return Mech.kick(Mech.sniperReload - rocketCool, rise: 0.04)
    }

    /// Its pose with what is only to be seen on top (`Game.drawnPose`): the jolt of a hit, rocking the hull back about
    /// its waist, harder for a heavier blow; the cannon's shudder as it fires; each rocket's kick; SYLVARA's rifle
    /// kicking up and the hull rocking back with the shot.
    func addKicks(_ p: inout Pose, time: Float) {
        func upper(_ r: float4x4) {
            p.torso = r * p.torso
            p.armR = r * p.armR
            p.armL = r * p.armL
            for i in 0..<2 {
                p.fore[i] = r * p.fore[i]
                p.pod[i] = r * p.pod[i]
                p.wing[i] = r * p.wing[i]
            }
        }
        func rock(_ angle: Float, back: Float) {
            guard abs(angle) > 1e-5 || abs(back) > 1e-5 else { return }
            let waist = p.torso.transformPoint(.zero)
            let across = normalize(p.torso.transformDir(float3(1, 0, 0)))
            let behind = normalize(p.torso.transformDir(float3(0, 0, 1)))
            upper(float4x4(translation: waist + behind * back) * float4x4(simd_quatf(angle: angle, axis: across)) * float4x4(translation: -waist))
        }
        if hurtFlash > 0 {
            let x = 1 - saturate(hurtFlash)
            rock((0.04 + 0.1 * hurtHard) * sin(.pi * x) * (1 - x), back: 0)
        }
        if isSylvara {
            let k = shotKick
            if k > 0 {
                rock(0.05 * k, back: 0.35 * k)
                p.armR = p.armR * float4x4(translation: float3(0, 0, 0.08 * Mech.size * k)) * float4x4(rotationX: 0.12 * k)
            }
            return
        }
        let rockets = rocketKick
        if isAnvil {
            for i in 0..<2 {
                let k = i == 0 ? rockets.right : rockets.left
                if k > 0 { p.pod[i] = p.pod[i] * float4x4(translation: float3(0, 0, 0.1 * Mech.size * k)) * float4x4(rotationX: 0.06 * k) }
            }
            return
        }
        if firing && spin >= 1 && !overheated {
            let k = 0.5 + 0.5 * sin(time * 15 * 2 * .pi)
            p.armR = p.armR * float4x4(translation: float3(0, 0, 0.04 * Mech.size * k)) * float4x4(rotationX: 0.012 * k)
        }
        if rockets.left > 0 {
            p.armL = p.armL * float4x4(translation: float3(0, 0, 0.1 * Mech.size * rockets.left)) * float4x4(rotationX: 0.05 * rockets.left)
        }
    }

    /// How much the pilot's view shakes at a blow (`Game.shake`): barely for a cannon round, more the heavier it is.
    static func hitShake(_ amount: Float) -> Float { 0.6 * pow(saturate(amount / 3000), 0.7) }

    /// Hit: the hull's glint and jolt, as hard as the blow.
    func noteHit(_ amount: Float) {
        hurtHard = Swift.max(saturate(amount / 3000), hurtHard * saturate(hurtFlash))
        hurtFlash = 1
    }
}

extension Game {
    /// A mech as it is drawn: its pose, with the jolt of a hit and the kick of its guns on top (`Mech.addKicks`).
    func drawnPose(of m: Mech) -> Mech.Pose {
        var p = pose(of: m)
        m.addKicks(&p, time: time)
        return p
    }

    /// Each step, for every mech, on every Mac: each foot that is down kept facing the way it was put down as the legs
    /// turn over it (`Mech.footTurn`); one lifted turned to come down ahead of the turn, stepping round where it
    /// stands (as far as the legs turn while it is down), or with the legs walking.
    func turnFeet(_ m: Mech, dt: Float) {
        let turned = m.footTurnYaw.map { wrapAngle(m.legYaw - $0) } ?? 0
        m.footTurnYaw = m.legYaw
        let air = !m.landed || m.shownPos.y > mechGround(m.pos) + 0.6
        let duty = m.spec.duty(m.speed)
        let lead = m.stepsRound ? m.turnRate * .pi * duty / Mech.turnStepRate : 0
        for i in 0..<2 {
            if air {
                m.footTurn[i] *= exp(-dt * 8)
                continue
            }
            let path = Mech.footPath(m.stride - Mech.footfallPhase + (i == 0 ? 0 : .pi), duty: duty)
            if path.up > 0 {
                // Turned as it rises and swings, so none of the turn drags along the ground as it lifts or sets down.
                m.footTurn[i] += (lead - m.footTurn[i]) * Swift.min(1, dt * 16 * path.up)
            } else {
                m.footTurn[i] = simd_clamp(m.footTurn[i] - turned, -0.8, 0.8)
            }
        }
    }

    /// Each step, for every mech, on every Mac: coming down onto the ground (off something high, out of the sky, SYLVARA
    /// out of the air), its knees give (`landingDip`) as hard as it was coming down, and a little dust rolls out from
    /// under it (none on water). How fast it was coming down is smoothed over about a quarter of a second, so stepping
    /// down off a kerb isn't a landing.
    func noteLanding(_ m: Mech, dt: Float) {
        let g = mechGround(m.pos)
        let y = m.pos.y + m.dropLift
        let up = y - g > 0.15
        if let last = m.lastY, dt > 0 {
            let fall = simd_clamp((last - y) / dt, -30, 30)
            m.sink += (fall - m.sink) * Swift.min(1, dt * 4)
        }
        m.lastY = y
        m.landT = Swift.min(m.landT + dt, 9)
        if m.wasUp && !up && m.sink > Mech.landSink {
            m.landK = 0.3 + 0.7 * saturate((m.sink - 2) / 12)
            m.landT = 0
            // SYLVARA is heard landing here, on every Mac; the others from `mechTouchdown` and `mechClientSounds`.
            if m.isSylvara && !replayingPrediction {
                onSound?(.mechLand(m.shownPos, kind: m.kind, strength: m.landK, own: pilotedByPlayer(m)))
            }
            if world.waterLevel(m.pos.x, m.pos.z).map({ $0 < g - 0.1 }) ?? true {
                // Only to be seen: the random numbers a headless run is seeded with are left as they were, so a landing
                // doesn't reshuffle everything after it there.
                let kept = simRandom
                effects.addLandingDust(at: m.pos, ground: g, radius: m.spec.radius * 0.8, strength: m.landK)
                simRandom = kept
            }
        }
        m.wasUp = up
    }
}
