import Foundation
import simd

// How the anti-mech suit moves, on top of Movement.swift: its double jump and its grapple. Deterministic like the rest,
// since a client predicts its own soldier with it and replays it after every correction from the host.
//
// The grapple is Pathfinder's. Pressed, the hook flies out along the middle of the view, fast but not at once, up to
// `Suit.grappleRange`. If it bites (anything solid, or a mech), it hauls them toward the point hard, up to
// `Suit.grappleSpeed` along the rope, while gravity still pulls and the stick still steers, so a rope to a roof's edge
// swings them up and over it. It lets go when pressed again, when they reach the point (with a pop over the top if it
// was above them), when it is pulled past its length, after a few seconds, or when they turn away from it; and they
// keep every bit of the speed it gave them. A mech's hull holds them where the hook bit for a moment, riding it,
// until they jump off. Then it needs a few seconds before it fires again.

extension Game {
    /// Moving in the suit: worn and on their feet. Knocked down they crawl like anyone.
    func suitMoving(_ s: Soldier) -> Bool { s.kit.suit && !s.kit.downed && s.alive }

    // MARK: the double jump

    /// The thrusters: up again in the air, the speed turned the way the stick points.
    func airJump(_ s: Soldier, horizontal: inout float3, wishDir: float3, wishLen: Float) {
        s.motion.jumpBuffer = 0
        s.motion.airJumps += 1
        drainSuit(s, Suit.airJumpDrain)
        s.motion.boostT = 0
        s.vel.y = Swift.max(s.vel.y, Suit.airJumpSpeed)
        if wishLen > 0.1 {
            let speed = length(horizontal)
            let want = wishDir * Swift.max(speed, Suit.airJumpPush * wishLen)
            horizontal += (want - horizontal) * Suit.airJumpSteer
        }
        s.motion.climbing = false
        s.motion.climbUsed = false
        s.motion.climbT = 0
        moveSound(s, .boost)
    }

    // MARK: the grapple

    /// Where the rope is tied on them.
    func ropeAnchor(_ s: Soldier) -> float3 { s.pos + float3(0, Suit.ropeHeight - 0.35 * s.crouch, 0) }

    /// The mech the hook is in, if it is in one that is still there.
    func hookedMech(_ s: Soldier) -> Mech? {
        guard s.motion.hookMech >= 0 else { return nil }
        let id = s.motion.hookMech & 255
        return mechs.first { $0.id & 255 == id }
    }

    /// The point the hook holds: where it bit in the world, or carried on the mech it bit. Nil if that mech is gone.
    func hookPoint(_ s: Soldier) -> float3? {
        guard s.motion.hookMech >= 0 else { return s.motion.hookAt }
        guard let m = hookedMech(s) else { return nil }
        return m.shownPos + simd_quatf(angle: m.yaw, axis: float3(0, 1, 0)).act(s.motion.hookAt)
    }

    /// The swap key in the suit: out it goes, if it is ready and they are free to; flying, it is reeled back;
    /// holding on, they let go.
    func pressGrapple(_ s: Soldier) {
        switch s.motion.hook {
        case .flying:
            s.motion.hook = .none
            s.motion.grappleCool = Suit.grappleMissCooldown
        case .holding:
            letGo(s)
        case .none:
            let state = s.motion.state
            guard s.motion.grappleCool <= 0, state != .mantle, state != .zipline, state != .skydive else { return }
            // From the chest, toward what the middle of the view meets: it goes where the crosshair is.
            let from = s.pos + float3(0, Suit.ropeHeight, 0)
            let aim = suitAim(s, range: Suit.grappleRange + 15, soldiers: false, solid: true)
            let toward = aim - from
            s.motion.hook = .flying
            s.motion.hookT = 0
            s.motion.hookAt = from
            s.motion.hookDir = length(toward) > 0.5 ? normalize(toward) : viewForward(yaw: s.yaw, pitch: s.pitch)
            s.motion.hookMech = -1
            s.motion.hookRide = 0
            moveSound(s, .hookOut)
        }
    }

    /// The hook on its way out: it bites the first solid thing or mech in its path, or comes back having missed.
    func flyHook(_ s: Soldier, dt: Float) {
        let from = s.motion.hookAt, dir = s.motion.hookDir
        var reach = Suit.hookSpeed * dt
        var bitten: Mech?
        var hit = false
        if let h = world.raycast(origin: from, dir: dir, maxT: reach) {
            reach = h.t
            hit = true
        }
        for m in mechs where m.landed && m.id != s.mechID {
            if let t = mechHit(m, origin: from, dir: dir, maxT: reach) {
                reach = t
                bitten = m
                hit = true
            }
        }
        s.motion.hookAt = from + dir * reach
        s.motion.hookT += dt
        if hit {
            s.motion.hook = .holding
            s.motion.hookT = 0
            s.motion.hookRide = 0
            if let m = bitten {
                // Carried on the mech from here: kept in its own frame.
                s.motion.hookMech = m.id & 255
                s.motion.hookAt = simd_quatf(angle: -m.yaw, axis: float3(0, 1, 0)).act(s.motion.hookAt - m.shownPos)
            }
            moveSound(s, .hookIn)
        } else if s.motion.hookT * Suit.hookSpeed > Suit.grappleRange {
            s.motion.hook = .none
            s.motion.grappleCool = Suit.grappleMissCooldown
        }
    }

    /// Lets go, keeping whatever speed they have; the cooldown starts, and the double jump is theirs again.
    func letGo(_ s: Soldier) {
        s.motion.hook = .none
        s.motion.hookMech = -1
        s.motion.hookRide = 0
        s.motion.hookT = 0
        s.motion.grappleCool = Suit.grappleCooldown
        s.motion.airJumps = 0
    }

    /// Knocked down or out of the suit: the hook lets go.
    func dropHook(_ s: Soldier) {
        if s.motion.hook == .holding { letGo(s) } else { s.motion.hook = .none }
    }

    /// One slice on the rope, in place of their feet's own movement.
    func grappleSlice(_ s: Soldier, cmd: UserCmd, dt: Float) {
        func free() {
            letGo(s)
            walkSlice(s, cmd: cmd, dt: dt, crouchPressed: false)
        }
        guard let hook = hookPoint(s) else { return free() }
        s.motion.hookT += dt
        let anchor = ropeAnchor(s)
        let to = hook - anchor
        let dist = length(to)
        let d = dist > 1e-3 ? to / dist : float3(0, 1, 0)
        let look = float3(-sin(s.yaw), 0, -cos(s.yaw))
        let flat = float3(d.x, 0, d.z)
        let flatLength = length(flat)
        let mech = hookedMech(s)
        let turnedAway = flatLength > 0.35 && dot(flat / flatLength, look) < Suit.grappleBreakCos

        // Up close to a mech's hull: held there where the hook bit, carried with it, until they jump off or it lets go.
        // Reeled in fast with nothing in the way (between its legs, say), they can fly on past close under that point;
        // they catch hold then too, rather than the line behind them letting go.
        let flungPast = turnedAway && dist < Suit.mechRideReach * 1.5
        if let m = mech, dist < Suit.mechRideReach || s.motion.hookRide > 0 || flungPast {
            s.motion.hookRide += dt
            let kickOff = s.motion.jumpBuffer > 0
            // (Not while they are taking it: `Commandeer.swift`.)
            if kickOff || s.motion.hookRide > Suit.mechRideTime && m.contestBy != s.id {
                let away = flatLength > 0.1 ? -flat / flatLength : -look
                letGo(s)
                if kickOff {
                    s.motion.jumpBuffer = 0
                    s.vel = m.vel + away * 7 + float3(0, Suit.jumpSpeed * 0.85, 0)
                    moveSound(s, .boost)
                }
                s.onGround = false
                setState(s, .air)
                return
            }
            let hang = hook - d * (Suit.mechRideReach * 0.55)
            let rise = s.vel.y
            s.vel = m.vel + (hang - anchor) * 10
            s.onGround = false
            if s.motion.state != .air { setState(s, .air) }
            travel(s, rise: rise, dt: dt, stepUp: false)
            s.motion.landSpeed = 0
            return
        }

        // It lets go: held too long, stretched too far (a mech walking off with it), or turned away from.
        if s.motion.hookT > Suit.grappleMaxTime || dist > Suit.grappleBreakLength || turnedAway { return free() }
        // Reached the point: let go with what they have, and over the top if it was above them.
        if mech == nil && dist < Suit.grappleArrive {
            if hook.y > anchor.y - 0.4 { s.vel.y = Swift.max(s.vel.y, Suit.grapplePop) }
            return free()
        }
        // Jump lets go too, with a hop off the rope (and the double jump still to come).
        if s.motion.jumpBuffer > 0 {
            s.motion.jumpBuffer = 0
            s.vel.y = Swift.max(s.vel.y + 3.5, 3.5)
            moveSound(s, .jump)
            return free()
        }

        // The pull: hard along the rope up to its speed. What goes across the rope swings them about the point, a
        // little of it lost each moment so they come in rather than circle; gravity pulls as ever; the stick steers.
        var v = s.vel
        let along = dot(v, d)
        if along < Suit.grappleSpeed { v += d * Swift.min(Suit.grapplePull * dt, Suit.grappleSpeed - along) }
        let across = v - d * dot(v, d)
        v -= across * Swift.min(1, Suit.grappleSwingLoss * dt)
        v.y -= Body.gravity * dt
        let yawF = look, yawR = float3(cos(s.yaw), 0, -sin(s.yaw))
        var wish = yawF * cmd.forward + yawR * cmd.strafe
        if length(wish) > 1 { wish = normalize(wish) }
        let wishLen = length(wish)
        var horizontal = float3(v.x, 0, v.z)
        if wishLen > 1e-3 {
            accelerate(&horizontal, dir: wish / wishLen, wishSpeed: wishLen * Suit.grappleSteerSpeed, accel: Suit.grappleSteer * dt)
        }
        v.x = horizontal.x
        v.z = horizontal.z
        let speed = length(v)
        if speed > Suit.grappleTopSpeed { v *= Suit.grappleTopSpeed / speed }
        // Hooked from the ground, or dragged along it toward something no lower: up off it.
        if s.onGround && d.y > -0.3 { v.y = Swift.max(v.y, Suit.grappleHop) }

        let rise = s.vel.y
        s.vel = v
        let wasGround = s.onGround
        if s.motion.state != .air {
            setState(s, .air)
            s.motion.airT = 0
            s.motion.jumped = true
            s.motion.wallKicks = 0
            s.motion.lastKickNormal = .zero
        }
        s.motion.airT += dt
        s.motion.climbing = false
        travel(s, rise: rise, dt: dt, stepUp: wasGround)
        if !s.onGround { s.motion.landSpeed = Swift.max(0, -s.vel.y) } else { s.motion.landSpeed = 0 }

        // Pulled into a wall with its top in reach and the hook up there: up and over, as from any climb.
        if s.motion.wallT <= 0, hook.y > s.pos.y + 0.3, let ledge = findLedge(s, reach: Suit.grappleLedgeReach), hook.y > ledge.y - 1.5 {
            letGo(s)
            beginMantle(s, to: ledge, forward: true)
        }
    }
}
