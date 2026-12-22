import Foundation
import simd

// How the dead are drawn and posed (`ZombieLook`, `Zombies.swift`): over the made character each was built from, its own
// look in the shaders (`ZombieDraw`), its size, and its own way of moving on top of the walk and run: the leg it drags,
// how far it is bent over, its head lolling and jerking, its arms reaching, hanging, flailing or clutching a wound, and
// the swipe it takes at whoever it is after. None of it uses the game's random numbers: what the drawing varies by is
// a hash of the soldier and the time, so drawing or not never changes the match.

extension Presenter {
    /// One of the dead's look for the renderer, its lost joints worked out on this rig.
    func zombieDraw(_ s: Soldier) -> ZombieDraw? {
        guard let look = s.zombieLook else { return nil }
        var d = look.draw
        d.cut = look.cut(names: rig.names, parents: rig.parents)
        return d
    }

    /// How big one of the dead stands (a brute bigger), drawn and shot at.
    func zombieScale(_ s: Soldier) -> Float { s.zombieLook?.scale ?? 1 }

    /// The dead's pieces that bullets hit, as big as it stands.
    func zombieScaled(_ shapes: [HitCapsule], _ s: Soldier) -> [HitCapsule] {
        let k = zombieScale(s)
        guard k != 1 else { return shapes }
        return shapes.map { HitCapsule(a: $0.a * k, b: $0.b * k, radius: $0.radius * k, zone: $0.zone) }
    }

    /// Long down, or still in the pool under the ground: not drawn or posed at all.
    func zombieHidden(_ s: Soldier) -> Bool {
        guard s.zombie != nil, !s.alive else { return false }
        return s.anim.deathT > 12 || s.anim.pose == nil && s.health <= 0 && s.zombieMind.deadT >= Zombies.corpseTime
    }

    /// A number from 0 to 1 for a soldier and a moment, the same each time it is asked.
    private func zombieHash(_ s: Soldier, _ salt: Float) -> Float {
        let x = sin(Float(s.id) * 12.9898 + salt * 78.233) * 43758.5453
        return x - floor(x)
    }

    /// Before the legs are solved: every one of them lifts its feet less than the living, the further gone the less;
    /// the leg it drags hardly lifts at all and is set out wide, and the body dips onto it as it takes the weight.
    /// Returns how far the hips drop.
    func zombieFeet(_ s: Soldier, _ look: ZombieLook, footL: inout float3, footR: inout float3) -> Float {
        let ankle = (rig.bindGlobal[rig.lFoot].translation.y + rig.bindGlobal[rig.rFoot].translation.y) * 0.5
        let shuffle: Float = look.arms == .flail ? 0 : 0.4 * look.decay
        footL.y = ankle + (footL.y - ankle) * (1 - shuffle)
        footR.y = ankle + (footR.y - ankle) * (1 - shuffle)
        // A wider stance the further gone.
        footL.z -= 0.035 * look.decay
        footR.z += 0.035 * look.decay
        // Up a wall: the feet on it, each knee coming up in turn and pushing down, the leg opposite the hand that
        // reaches (`zombieBody`'s claw), as a spider's go.
        let climbW = smoothstep(0, 1, s.zombieMind.climbShown)
        if climbW > 0.01 {
            let mine = Float(s.id) * 1.37 + look.seed
            for (side, foot) in [(Float(-1), 0), (Float(1), 1)] {
                // The left foot with the right hand, the right with the left.
                let push = sin(Float(game.time) * 9 + mine + (side > 0 ? 0 : .pi))
                let lift = 0.5 + 0.5 * push
                // Against the face (it is a body's half width ahead), knees out.
                let onWall = float3(0.26 + 0.04 * lift, ankle + 0.22 + 0.45 * lift, side * 0.17)
                if foot == 0 { footL = simd_mix(footL, onWall, float3(repeating: climbW)) } else { footR = simd_mix(footR, onWall, float3(repeating: climbW)) }
            }
            return 0
        }
        guard look.limp != 0 else { return 0 }
        let bad = abs(look.limp)
        let lifted: Float
        if look.limp < 0 {
            lifted = footL.y - ankle
            footL.y = ankle + lifted * (1 - 0.85 * bad)
            footL.z -= 0.05 * bad
        } else {
            lifted = footR.y - ankle
            footR.y = ankle + lifted * (1 - 0.85 * bad)
            footR.z += 0.05 * bad
        }
        return bad * 0.055 * (1 - simd_clamp(lifted / 0.12, 0, 1))
    }

    /// The rest of the body, in place of holding a gun: bent over, the head lolling to one side and jerking now and then,
    /// leaning onto the leg it drags, the arms as it holds them, and a swipe when it takes one.
    /// (`speed` and `phase` are the soldier's `anim`'s, passed in: its joints are being written as this runs.)
    func zombieBody(_ s: Soldier, _ look: ZombieLook, speed: Float, phase: Float, dt: Float, pose: inout Pose, globals g: inout [float4x4]) {
        let a = rig
        var m = s.zombieMind
        defer { s.zombieMind = m }
        let t = game.time
        let up = float3(0, 1, 0), fwd = float3(1, 0, 0), right = float3(0, 0, 1)
        let mine = Float(s.id) * 1.37 + look.seed
        func turn(_ j: Int, _ angle: Float, _ axis: float3) {
            guard abs(angle) > 1e-5 else { return }
            let parent = simd_quatf(g[a.parents[j]])
            pose.q[j] = simd_normalize(parent.inverse * simd_quatf(angle: angle, axis: axis) * parent * pose.q[j])
            a.globals(from: pose, into: &g)
        }

        // A jerk now and then, sooner the twitchier: a shudder through the trunk and the head that dies away fast.
        m.jerkT -= dt
        if m.jerkT <= 0 {
            let k = zombieHash(s, t)
            m.jerkT = (6.5 - 5.8 * look.twitch) * (0.4 + 1.2 * k)
            let size = 0.12 + 0.3 * look.twitch
            m.jerk = float3(zombieHash(s, t + 1) - 0.5, zombieHash(s, t + 2) - 0.5, zombieHash(s, t + 3) - 0.5) * 2 * size
        }
        m.jerk *= exp(-dt * 8)

        // The swipe it shows: begun as the game says one is under way (on a client, as the snapshot does).
        let brute = s.zombie?.kind == .brute
        if m.swinging && !m.wasSwinging {
            m.swipeShown = 0
            // With the arm it still has: the right unless that one is gone, now and then the left.
            let canLeft = look.missing != .leftArm && look.missing != .leftForearm
            let canRight = look.missing != .rightArm && look.missing != .rightForearm
            m.swipeSide = !canRight ? -1 : !canLeft ? 1 : zombieHash(s, t + 5) < 0.3 ? -1 : 1
        }
        m.wasSwinging = m.swinging
        m.swipeShown = Swift.min(1, m.swipeShown + dt / (brute ? 0.75 : 0.5))
        let u = m.swipeShown
        // Up and back, then through fast, then back to how it holds it.
        let windUp = smoothstep(0, 0.35, u) * (1 - smoothstep(0.35, 0.5, u))
        let strike = smoothstep(0.35, 0.55, u) * (1 - smoothstep(0.7, 1, u))
        let swipeW = u < 1 ? Swift.max(windUp, strike) : 0

        let moving = simd_clamp(speed / 1.2, 0, 1)
        let step = phase * 2 * .pi

        // Bent over: through the three joints of the spine, more as it runs.
        let hunch = look.hunch + (look.arms == .flail ? 0.12 * moving : 0)
        let sway = sin(t * 0.8 + mine) * 0.05 * (1 - moving) * (0.3 + look.decay)
        turn(a.spine, -hunch * 0.3 + m.jerk.x * 0.3, right)
        turn(a.spine1, -hunch * 0.35 + strike * 0.12, right)
        turn(a.spine1, look.limp * 0.07 + sway, fwd)
        turn(a.spine2, -hunch * 0.35, right)
        // Into the swipe: the chest turns with the arm.
        turn(a.spine2, (windUp * 0.35 - strike * 0.45) * m.swipeSide + m.jerk.y * 0.4, up)
        // The head comes up to see ahead, less the further gone (theirs hangs), lolls to one side and rolls a little.
        let lift = hunch * (0.85 - 0.6 * look.decay)
        let roll = sin(t * 0.9 + mine * 2) * 0.07 * look.decay
        turn(a.neck, lift * 0.6 + m.jerk.x * 0.5, right)
        turn(a.head, lift * 0.4, right)
        turn(a.head, look.tilt + roll + m.jerk.z * 0.8, fwd)
        turn(a.head, m.jerk.y * 0.6, up)

        // Up a wall: both hands up it, clawing turn about, as it climbs (and leaps at it); on the ledge as it pulls itself
        // over. A client knows the climb and the pull-up from the snapshots.
        let mantling = s.motion.state == .mantle
        let climbing = s.motion.climbing || mantling || (s.motion.state == .air && s.vel.y > 1.5 && s.motion.wallT < 0.2)
        m.climbShown = simd_clamp(m.climbShown + (climbing ? dt * 9 : -dt * 5), 0, 1)
        let climbW = smoothstep(0, 1, m.climbShown)

        // The arms: each to where its way of holding them puts its hand, then the swipe over that.
        let hips = g[a.hips].translation
        let reachOut = look.arms == .reach || look.arms == .clutch || look.arms == .one
        for (upper, lower, hand, side) in [(a.lArm, a.lFore, a.lHand, Float(-1)), (a.rArm, a.rFore, a.rHand, Float(1))] {
            let shoulder = g[upper].translation
            // Which way this arm is held.
            var style = look.arms
            if look.arms == .clutch { style = side < 0 ? .clutch : .reach }
            if look.arms == .one {
                // The one that reaches: its stronger side, never one that has lost its forearm.
                let lead: Float = look.missing.side == 0 ? (look.seed.truncatingRemainder(dividingBy: 2) < 1 ? 1 : -1) : -look.missing.side
                style = side == lead ? .reach : .hang
            }
            let swingPhase = step + (side > 0 ? .pi : 0)
            let wobble = float3(sin(t * 2.3 + mine + side), sin(t * 1.9 + mine * 1.3), sin(t * 2.7 + side * 2)) * 0.03
            var target: float3
            var pole: float3
            switch style {
            case .reach:
                // Out ahead at chest height, grasping, lower when it stands; the hands open and close on nothing.
                let lower: Float = 0.05 + 0.12 * (1 - moving) + 0.08 * look.decay
                target = shoulder + fwd * (0.5 - 0.05 * look.decay) + right * (side * 0.1) - up * lower + wobble * 1.5
                target += fwd * (sin(swingPhase) * 0.04 * moving)
                pole = float3(-0.2, -1, side * 0.7)
            case .hang:
                // Hanging from the shoulder, swinging loose with its steps.
                let swing = sin(swingPhase) * (0.08 + 0.12 * moving)
                target = shoulder - up * 0.56 + fwd * (0.04 + swing) + right * (side * 0.1) + wobble
                pole = float3(-1, -0.2, side * 0.3)
            case .flail:
                // Pumping and thrown about as it runs, too high and too wide; hanging, twitching, when it stops.
                let pump = sin(swingPhase)
                let running = shoulder + fwd * (0.12 + 0.32 * pump) - up * (0.28 - 0.18 * abs(pump))
                    + right * (side * (0.22 + 0.1 * abs(cos(swingPhase)))) + wobble * 2.5
                let still = shoulder - up * 0.54 + fwd * 0.06 + right * (side * 0.12) + wobble * 1.5
                target = simd_mix(still, running, float3(repeating: moving))
                pole = simd_mix(float3(-1, -0.2, side * 0.3), float3(-0.6, -0.6, side), float3(repeating: moving))
            case .clutch:
                // A hand pressed to its stomach, where it was bitten.
                target = float3(hips.x + 0.2, hips.y + 0.18, side * 0.03) + wobble * 0.3
                pole = float3(-0.3, -1, side * 0.9)
            case .one:
                target = shoulder - up * 0.56
                pole = float3(-1, 0, side * 0.3)
            }
            // Standing still, reaching ones let their arms sink a little, swaying.
            if reachOut && style == .reach && moving < 0.2 { target.y -= 0.05 }
            // The swipe: up and back behind the shoulder, then through ahead and across, down.
            if swipeW > 0 && side == m.swipeSide {
                let back = shoulder + up * 0.3 + right * (side * 0.32) - fwd * 0.12
                let through = shoulder + fwd * (brute ? 0.72 : 0.62) - up * 0.28 - right * (side * 0.18)
                let swipe = u < 0.45 ? back : through
                target = simd_mix(target, swipe, float3(repeating: swipeW))
                pole = simd_mix(pole, float3(-0.4, -0.3, side), float3(repeating: swipeW))
            }
            if climbW > 0 {
                let claw = sin(t * 9 + mine + (side > 0 ? .pi : 0))
                let upWall = shoulder + up * (0.42 + 0.1 * claw) + fwd * (0.3 - 0.04 * claw) + right * (side * 0.17)
                let onLedge = shoulder + fwd * 0.38 - up * 0.14 + right * (side * 0.2)
                target = simd_mix(target, mantling ? onLedge : upWall, float3(repeating: climbW))
                pole = simd_mix(pole, float3(-0.2, -1, side * 0.9), float3(repeating: climbW))
            }
            a.solveTwoBone(upper: upper, lower: lower, end: hand, target: target, pole: pole, pose: &pose, globals: &g)
        }
    }

    /// At night (zombie mode): a torch in each of the squad's hands near the camera, and the lodge's fire, flickering.
    func addZombieLights(_ f: RenderFrame) {
        guard game.zombieMode else { return }
        let t = game.time
        let fire = GameMap.zombieFire
        let fy = game.world.groundHeight(at: float3(fire.x, 60, fire.y))
        let flicker = 0.8 + 0.12 * sin(t * 13) + 0.08 * sin(t * 29 + 1.3) + 0.06 * sin(t * 7.3)
        f.lights.append(DynamicLight(position: float3(fire.x, fy + 0.9, fire.y), radius: 13, color: float3(5.5, 2.4, 0.8) * flicker))
        for s in game.soldiers where !s.npc && s.alive && !s.kit.aboard {
            // What their torch throws back off everything: a warm, white pool round them, from over their head, so that a
            // log or a crate they lean on isn't burnt out.
            let ahead = float3(-sin(s.yaw), 0, -cos(s.yaw))
            let at = s.pos + float3(0, s.kit.downed ? 1.2 : 2.2, 0) + ahead * 0.5
            f.lights.append(DynamicLight(position: at, radius: 15, color: float3(2.5, 2.3, 2.0)))
            // The torch itself, on the chest (a gun with its own light on has that instead).
            let w = s.heldWeapon
            if game.mods(of: s, firing: w).lightShining(on: w) { continue }
            let aim = s.forward
            f.torches.append(SpotLight(position: s.pos + float3(0, s.kit.downed ? 0.5 : 1.35, 0) + ahead * 0.35, direction: normalize(aim + float3(0, -0.05, 0)), range: 34,
                                       color: float3(96, 90, 78), cosOuter: cos(0.42), cosInner: cos(0.1)))
        }
    }
}
