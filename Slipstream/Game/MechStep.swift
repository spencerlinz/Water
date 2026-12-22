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

    /// Its sole, as its foot is drawn (metres from the ankle, at its full size): how far ahead the toe is, how far behind
    /// the heel, and half its width.
    var sole: (toe: Float, heel: Float, half: Float) {
        switch kind {
        case .standard: return (0.84 * Mech.size, 0.5 * Mech.size, 0.378 * Mech.size)
        case .anvil: return (0.64 * Mech.size, 0.64 * Mech.size, 0.545 * Mech.size)
        case .sylvara: return (0.52 * Mech.size, 0.34 * Mech.size, 0.13 * Mech.size)
        case .cleric: return (0.9 * Mech.size, 0.6 * Mech.size, 0.42 * Mech.size)
        case .seeker: return (0.95 * Mech.size, 0.62 * Mech.size, 0.48 * Mech.size)
        case .raijin: return (0.6 * Mech.size, 0.36 * Mech.size, 0.22 * Mech.size)
        case .phasm: return (0.34 * Mech.size, 0.1 * Mech.size, 0.07 * Mech.size)
        }
    }

    /// The hips' height standing; how much lower its hips go the hardest it lands (`landingDip`), in proportion to its
    /// height (SYLVARA's is `Mech.landDrop`).
    var landDrop: Float { Mech.landDrop * hipHeight / Mech.Spec.sylvara.hipHeight }

    /// The pilot's camera, at each footfall: how far it drops (metres) at a walk.
    var footfallKick: Float {
        switch kind {
        case .standard: return 0.04 * Mech.size
        case .anvil: return 0.05 * Mech.size
        case .sylvara: return 0.025 * Mech.size
        case .cleric: return 0.06 * Mech.size
        case .seeker: return 0.07 * Mech.size
        case .raijin: return 0.03 * Mech.size
        case .phasm: return 0.02 * Mech.size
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
    /// Getting going from standing: how much quicker its stride runs at the start, speeding up its hardest (`strideOn`).
    static let startQuicken: Float = 0.8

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

    /// Whether a foot (0 left, 1 right) bears the weight now, as its stride has it.
    func footDown(_ i: Int) -> Bool {
        let f = footStride - Mech.footfallPhase + (i == 0 ? 0 : .pi)
        return landed && f - 2 * .pi * (f / (2 * .pi)).rounded(.down) <= 2 * .pi * spec.duty(speed)
    }

    // MARK: limping

    /// Below this share of its armour it limps, the worse the less it has left, worst from `limpWorst` down
    /// (`limp`): its bad leg's stance cut short, the hip dipping that side as it takes the weight and the hull rolling
    /// with it, and the bad foot lifted a little less. From its health, so the same on every Mac.
    static let limpBelow: Float = 0.35
    static let limpWorst: Float = 0.05
    /// At its worst: how much earlier the good foot comes down (radians of the stride, at either end: `footStride`), how
    /// far the hips dip as the bad leg takes the weight (of their height), and how far they roll that way (radians).
    static let limpHurry: Float = 0.16
    static let limpDip: Float = 0.03
    static let limpRoll: Float = 0.045

    /// How badly it limps, 0–1.
    var limp: Float {
        guard landed, maxHealth > 0 else { return 0 }
        return saturate((Mech.limpBelow - health / maxHealth) / (Mech.limpBelow - Mech.limpWorst))
    }

    /// The leg it favours, limping (0 left, 1 right): the same one for the same mech, on every Mac.
    var badLeg: Int { id & 1 }

    /// The stride as its feet keep it (`footPath`, the footfalls heard, the bob and sway): the stride itself, but
    /// limping, hurried through the bad leg's stance and lingering on the good one's, so the good foot comes down early
    /// and its footfalls go uneven. Still each foot down at the same multiples of pi.
    var footStride: Float {
        let w = Mech.limpHurry * limp * saturate(speed / spec.walkSpeed)
        guard w > 0 else { return stride }
        return stride + (badLeg == 0 ? w : -w) * (1 - cos(stride - Mech.footfallPhase))
    }

    // MARK: where each foot goes

    /// Where a foot is by its stride alone (`footPath`): its sole's middle on level ground through `base`, how far up
    /// it is lifted in its swing (0–1), how far through the swing it is (0–1; 0 while it is down), whether it is down,
    /// and how far its stride has to run before it comes down again (radians).
    struct FootPlan {
        var at = float3.zero
        var up: Float = 0
        var swing: Float = 0
        var down = true
        var toLand: Float = 0
    }

    func footPlan(_ i: Int, _ g: Gait, base: float3) -> FootPlan {
        let side: Float = i == 0 ? -1 : 1
        let phase = footStride - Mech.footfallPhase + (i == 0 ? 0 : .pi)
        let path = Mech.footPath(phase, duty: g.duty)
        let turn = legYaw + footTurn[i]
        let footRight = float3(cos(turn), 0, -sin(turn))
        var plan = FootPlan()
        plan.at = base + footRight * (side * g.width) + g.dir * (g.reach * path.ahead)
        let f = phase - 2 * .pi * (phase / (2 * .pi)).rounded(.down)
        let down = 2 * .pi * g.duty
        plan.down = f <= down
        plan.swing = plan.down ? 0 : (f - down) / (2 * .pi - down)
        plan.up = path.up
        plan.toLand = 2 * .pi - f
        return plan
    }

    /// How a sole rests on the ground at `c` (its middle, under the ankle) facing `turn`: the height of the ground there
    /// as the sole meets it, and which way the sole faces. Tilted to the lie of the land (pitched and rolled, never past
    /// `soleTilt`), level on anything built (a kerb, a step, a roof), and never into either: on the highest of what is
    /// under it. `soles` gives the land's height and what stands highest under each of up to eight points
    /// (`Game.mechSoles`; the middle and the four corners here).
    func soleRest(_ c: float3, turn: Float, soles: (SIMD8<Float>, SIMD8<Float>) -> (land: SIMD8<Float>, top: SIMD8<Float>)) -> (y: Float, n: float3) {
        let sole = spec.sole
        let t = 0.9 * sole.toe, h = 0.9 * sole.heel, w = 0.9 * sole.half
        let f = float3(-sin(turn), 0, -cos(turn)), r = float3(cos(turn), 0, -sin(turn))
        // Ahead (u) and right (v) of the middle.
        let u: SIMD8<Float> = [0, t, t, -h, -h, 0, 0, 0]
        let v: SIMD8<Float> = [0, -w, w, -w, w, 0, 0, 0]
        let xs = SIMD8<Float>(repeating: c.x) + u * f.x + v * r.x
        let zs = SIMD8<Float>(repeating: c.z) + u * f.z + v * r.z
        let g = soles(xs, zs)
        // The lie of the land under it, as far as anything built isn't under it instead.
        var built: Float = 0
        for k in 0..<5 where g.top[k] > g.land[k] + 0.02 { built += 0.2 }
        let tilt = 1 - built
        let pu = simd_clamp((g.land[1] + g.land[2] - g.land[3] - g.land[4]) / (2 * (t + h)), -Mech.soleTilt, Mech.soleTilt) * tilt
        let pv = simd_clamp((g.land[2] + g.land[4] - g.land[1] - g.land[3]) / (4 * w), -Mech.soleTilt, Mech.soleTilt) * tilt
        var y = -Float.greatestFiniteMagnitude
        for k in 0..<5 { y = Swift.max(y, g.top[k] - pu * u[k] - pv * v[k]) }
        return (y, normalize(float3(0, 1, 0) - f * pu - r * pv))
    }

    /// The steepest a sole tilts to the ground (rise over run, either way): about 30°.
    static let soleTilt: Float = 0.58

    /// On a slope (`grade`, rise over run): how much shorter its steps go the way it rises or falls (1 / (1 + this ×
    /// the slope that way)); how far it leans into the climb (radians for each unit of slope, back going down); how
    /// far its hips roll with a slope across them (of its angle, never past `slopeRollMost`), the hull held upright;
    /// and the furthest its hips go down for the lie of the ground (of their height).
    static let slopeShorten: Float = 1.2
    static let slopeLean: Float = 0.3
    static let slopeRoll: Float = 0.5
    static let slopeRollMost: Float = 0.17
    static let slopeDropMost: Float = 0.22
    /// The steepest slope it reads under it (rise over run, about 37°): anything steeper beside it (a drop off an
    /// edge, a wall) isn't ground it walks on, and doesn't count.
    static let gradeMost: Float = 0.75

    /// How far a foot that is down may be kept from where its stride has it (a share of half a step at a walk): past
    /// that it is drawn along, so a leg never gets left behind.
    var footSlack: Float { 0.6 * spec.strideHalf(spec.walkSpeed) }

    /// Standing, with someone in it: whether each foot it keeps is where its stride has it, within a little; if not,
    /// it steps until they are (`stepsRound`), so it stands square under itself. Each Mac's own (`footAt`).
    var feetSquare: Bool {
        guard pilot != nil else { return true }
        let sp = spec
        let base = shownPos
        let width = sp.hipHalf + sp.footOut * Mech.size
        for i in 0..<2 {
            guard footWasDown[i], let a = footAt[i] else { continue }
            let turn = legYaw + footTurn[i]
            let rest = base + float3(cos(turn), 0, -sin(turn)) * ((i == 0 ? -1 : 1) * width)
            if length(float2(a.x - rest.x, a.z - rest.z)) > 0.2 * sp.strideHalf(sp.walkSpeed) { return false }
        }
        return true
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

    /// Half a step's length now: as its spec has it at this speed, shorter below a walk, crabbing, and up or down a
    /// slope (`grade`; quicker, then, for the same speed).
    var stepHalf: Float {
        let d = stepDir
        let steep = abs(grade.x * d.x + grade.y * d.z)
        return spec.strideHalf(speed) * spec.stepScale(speed) * (1 - 0.35 * crab) / (1 + Mech.slopeShorten * steep)
    }

    /// How fast the stride runs walking (radians a second): by the step's length, so a foot that is down stays put.
    var strideRate: Float { speed * .pi / (2 * Swift.max(stepHalf, 0.05)) }

    /// Standing, turned far enough from its legs: they come round under it a step at a time, until they are nearly
    /// under it and both feet are down. A step begun (turning, or walking as it stopped) is finished at the same pace,
    /// and a foot left out of place as it stopped is brought in under it with another (`feetSquare`).
    var stepsRound: Bool {
        guard speed <= 0.6, landed else { return false }
        let twist = abs(wrapAngle(yaw - legYaw))
        let midStep = abs(stride - (stride / .pi).rounded() * .pi) > 0.02
        return twist > 0.6 || midStep || !feetSquare
    }

    /// How fast its legs come round meanwhile (radians a second, toward where it aims), slowing over the last few degrees.
    var turnRate: Float {
        let twist = wrapAngle(yaw - legYaw)
        return (twist < 0 ? -1 : 1) * Swift.min(Mech.turnLegRate, abs(twist) * 4)
    }

    /// The stride over a step of time: on by the step walking (held, the feet down, through a dash's surge), quicker
    /// as it gets going from standing (`accel`, metres a second each second: the first steps come quick, so the foot it
    /// pushes off from isn't left reaching far behind); round through steps turning where it stands, stopping as a foot
    /// comes down with the legs under it; settling with both feet down standing. In `mechMove` and on a client for
    /// everyone else's (`clientStepMechs`) alike.
    func strideOn(_ dt: Float, accel: Float = 0) {
        if speed > 0.6 {
            let s = surge
            let x = saturate(speed / spec.walkSpeed)
            let quicken = Mech.startQuicken * saturate(accel / spec.accel) * (1 - x * x * (3 - 2 * x))
            stride += strideRate * (1 + quicken) * (1 - s) * dt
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
        let since = rocketLoadTime - rocketCool
        let n = salvoSize
        let gap = anvil ? Mech.anvilSalvoGap : Mech.salvoGap
        guard since < Float(n) * gap + 0.4 else { return (0, 0) }
        var r: Float = 0, l: Float = 0
        for k in 0..<n {
            let a = Mech.kick(since - Float(k) * gap)
            if anvil && k % 2 == 0 { r = Swift.max(r, a) } else { l = Swift.max(l, a) }
        }
        return (r, l)
    }

    /// SYLVARA's rifle's kick (1 at its hardest), from how long since the shot (`rocketCool`): `recoil`.
    var shotKick: Float {
        guard isSylvara, rocketCool > 0 else { return 0 }
        return Mech.recoil(Mech.sniperReload - rocketCool)
    }

    /// A heavy gun's kick over time since the shot (seconds): up to its hardest over `rise`, then back as a stiff,
    /// well-damped spring brings it, a few hundredths past where it was and settled within about a third of a second.
    static func recoil(_ t: Float, rise: Float = 0.035) -> Float {
        guard t >= 0, t < 0.6 else { return 0 }
        if t < rise {
            let x = t / rise
            return x * (2 - x)
        }
        let s = t - rise, tau: Float = 0.07, w: Float = 14
        return exp(-s / tau) * (cos(w * s) + sin(w * s) / (tau * w))
    }

    /// Its pose with what is only to be seen on top (`Game.drawnPose`): the jolt of a hit, rocking the hull back about
    /// its waist, harder for a heavier blow; the cannon's shudder as it fires; each rocket's kick; SYLVARA's rifle
    /// kicking up and the hull rocking back a little with the shot.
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
            // The rifle's kick: taken mostly in the arm, pitching up and back, the hull rocking back only a little.
            let k = shotKick
            if k != 0 {
                rock(0.015 * k, back: 0.12 * k)
                p.armR = p.armR * float4x4(translation: float3(0, 0, 0.03 * Mech.size * k)) * float4x4(rotationX: 0.03 * k)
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
    /// stands (as far as the legs turn while it is down), or with the legs walking. And each foot that is down kept
    /// where it came down (`Mech.footAt`) however its speed changes, never further than `footSlack` from where its
    /// stride has it; one lifted swings from there to where its stride puts it down (`Mech.pose`).
    func turnFeet(_ m: Mech, dt: Float) {
        m.nod += (m.nodWanted - m.nod) * (1 - exp(-Mech.nodRate * dt))
        let turned = m.footTurnYaw.map { wrapAngle(m.legYaw - $0) } ?? 0
        m.footTurnYaw = m.legYaw
        let air = !m.landed || m.shownPos.y > mechGround(m.pos) + 0.6
        let g = m.gait(hang: 0)
        let lead = m.stepsRound ? m.turnRate * .pi * g.duty / Mech.turnStepRate : 0
        let base = m.shownPos
        let surge = m.surge
        // The lie of the ground: how it rises across a step's length either way of it, eased over about a quarter of
        // a second (level in the air).
        var slope = float2.zero
        if !air {
            let l = m.spec.strideHalf(m.spec.walkSpeed), most = Mech.gradeMost * l
            let xs = SIMD8<Float>(base.x, base.x + l, base.x - l, base.x, base.x, base.x, base.x, base.x)
            let zs = SIMD8<Float>(base.z, base.z, base.z, base.z + l, base.z - l, base.z, base.z, base.z)
            let h = mechSoles(xs, zs, top: m.pos.y + Mech.step + 0.1).top
            func rise(_ k: Int) -> Float { abs(h[k] - h[0]) > most ? 0 : h[k] - h[0] }
            slope = float2(rise(1) - rise(2), rise(3) - rise(4)) / (2 * l)
        }
        m.grade += (slope - m.grade) * Swift.min(1, dt * 4)
        for i in 0..<2 {
            if air {
                m.footTurn[i] *= exp(-dt * 8)
                m.footAt[i] = nil
                m.footWasDown[i] = false
                continue
            }
            let plan = m.footPlan(i, g, base: base)
            if !plan.down {
                // Turned as it rises and swings, so none of the turn drags along the ground as it lifts or sets down.
                m.footTurn[i] += (lead - m.footTurn[i]) * Swift.min(1, dt * 16 * plan.up)
                if m.footWasDown[i], let a = m.footAt[i] { m.footOff[i] = float3(a.x - plan.at.x, 0, a.z - plan.at.z) }
                m.footWasDown[i] = false
                continue
            }
            m.footTurn[i] = simd_clamp(m.footTurn[i] - turned, -0.8, 0.8)
            // Gliding through a dash's surge, its feet go with it.
            if surge > 0.5 {
                m.footAt[i] = nil
                m.footWasDown[i] = false
                continue
            }
            let turn = m.legYaw + m.footTurn[i]
            let top = m.pos.y + Mech.step + 0.1
            if !m.footWasDown[i] || m.footAt[i] == nil {
                // Come down where its stride puts it.
                let rest = m.soleRest(plan.at, turn: turn) { mechSoles($0, $1, top: top) }
                m.footAt[i] = float3(plan.at.x, rest.y, plan.at.z)
                m.footNormal[i] = rest.n
                m.footWasDown[i] = true
            } else if let a = m.footAt[i] {
                let off = float2(a.x - plan.at.x, a.z - plan.at.z), l = length(off), slack = m.footSlack
                guard l > slack else { continue }
                // Too far from where its stride has it: drawn along after it (and put there outright if it is far
                // off, the mech put somewhere else).
                let to = l > 4 * slack ? plan.at : plan.at + float3(off.x, 0, off.y) * (slack / l)
                let rest = m.soleRest(to, turn: turn) { mechSoles($0, $1, top: top) }
                m.footAt[i] = float3(to.x, rest.y, to.z)
                m.footNormal[i] = rest.n
            }
        }
    }

    /// On a client, someone else's mech moved by the host's word rather than its own way on: put a little elsewhere
    /// (`shift`), or its stride eased toward the host's from `strideFrom`. Each foot it keeps down goes along, so it
    /// stands where its stride has it as on the host and the corrections don't show as its body sliding over its feet.
    func carryFeet(_ m: Mech, shift: float3 = .zero, strideFrom: Float? = nil) {
        guard m.footAt[0] != nil || m.footAt[1] != nil else { return }
        var move = [float3(shift.x, 0, shift.z), float3(shift.x, 0, shift.z)]
        if let was = strideFrom, was != m.stride {
            let g = m.gait(hang: 0), now = m.stride
            m.stride = was
            let before = [m.footPlan(0, g, base: m.shownPos).at, m.footPlan(1, g, base: m.shownPos).at]
            m.stride = now
            for i in 0..<2 {
                let d = m.footPlan(i, g, base: m.shownPos).at - before[i]
                move[i] += float3(d.x, 0, d.z)
            }
        }
        // A little way, up or down the lie of the ground (`Mech.grade`); further, onto what is there.
        let top = m.pos.y + Mech.step + 0.1
        for i in 0..<2 {
            guard m.footWasDown[i], let a = m.footAt[i] else { continue }
            let d = move[i], l = length(d)
            if l < 1e-4 { continue }
            if l < 0.25 {
                m.footAt[i] = a + float3(d.x, m.grade.x * d.x + m.grade.y * d.z, d.z)
                continue
            }
            let to = a + d
            let rest = m.soleRest(to, turn: m.legYaw + m.footTurn[i]) { mechSoles($0, $1, top: top) }
            m.footAt[i] = float3(to.x, rest.y, to.z)
            m.footNormal[i] = rest.n
        }
    }

    /// The ground under each of up to eight points near one another (a sole's middle and its corners,
    /// `Mech.soleRest`): the land's height under each, and the highest of the land and the tops of what is big enough
    /// to stand on and no higher than `top` (as `mechGround` has it, but right under each point, not round it). One look
    /// into the world for them all: it runs for every foot of every mech, every frame, on every Mac.
    func mechSoles(_ xs: SIMD8<Float>, _ zs: SIMD8<Float>, top: Float) -> (land: SIMD8<Float>, top: SIMD8<Float>) {
        var land = SIMD8<Float>(repeating: 0)
        if let t = world.terrain {
            for k in 0..<5 { land[k] = t.height(xs[k], zs[k]) }
            for k in 5..<8 { land[k] = land[0] }
        }
        var high = land
        let x0 = xs.min(), x1 = xs.max(), z0 = zs.min(), z1 = zs.max()
        world.eachSolidIndex(x0: x0, x1: x1, z0: z0, z1: z1) { i in
            let s = world.solids[i]
            guard s.max.y <= top, s.max.x >= x0, s.min.x <= x1, s.max.z >= z0, s.min.z <= z1,
                  world.solidTags[i] == SolidTag.rubble || Swift.max(s.max.x - s.min.x, s.max.z - s.min.z) >= Mech.trample,
                  world.solidTags[i] != SolidTag.tree, world.solidTags[i] != SolidTag.piece else { return }
            let inside = (xs .>= s.min.x) .& (xs .<= s.max.x) .& (zs .>= s.min.z) .& (zs .<= s.max.z)
            high.replace(with: simd_max(high, SIMD8<Float>(repeating: s.max.y)), where: inside)
        }
        return (land, high)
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
