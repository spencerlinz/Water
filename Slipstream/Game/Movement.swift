import Foundation
import simd

// Slipstream's movement: running, sprinting, sliding, jumping, air strafing, wall kicks, mantling and wall climbing,
// ziplines, jump towers, skydiving and swimming. Everything here is deterministic given the soldier's state, the command
// and the time step (no randomness), because a client replays its own commands after every correction from the host.
// Each call is cut into fixed slices of at most `Move.maxStep`, so 30, 60 and 144 frames a second all move a soldier the
// same way. `--move-test` measures all of it on the Proving Ground; `--move-shots` films it.

/// What a soldier's body is doing, which decides what their input does.
/// Sounds movement makes, for the audio and the network (raw values go on the wire).
enum MoveSound: UInt8 {
    case jump, land, hardLand, slide, kick, mantle, zip, launch, splash
    /// The anti-mech suit: a double jump's thrusters, the grapple's hook going out, and it biting.
    case boost, hookOut, hookIn
}

enum MoveState: UInt8 {
    /// Feet on something: running, sprinting, crouch walking.
    case ground
    /// Jumping or falling.
    case air
    /// Crouched and sliding on the momentum they had, picking up speed downhill.
    case slide
    /// Pulling themselves up onto a ledge: the movement is scripted until they stand on it.
    case mantle
    /// Hanging from a zipline cable and riding it.
    case zipline
    /// Falling from a great height in control: out of the dropship or off a jump tower.
    case skydive
    /// In water too deep to stand in.
    case swim
}

/// Every number the movement uses, in metres and seconds.
enum Move {
    // Running
    static let jogSpeed: Float = 4.6
    static let sprintSpeed: Float = 7.2
    /// How long the sprint takes to get into: everything it needs has to hold this long first (`Motion.sprintWind`).
    static let sprintWindUp: Float = 0.3
    static let crouchSpeed: Float = 2.2
    /// How fast the feet bring them up to speed, in m/s² at full stick, and how hard they stop.
    static let groundAccel: Float = 60
    static let groundFriction: Float = 8
    static let stopSpeed: Float = 2.5

    // Sliding
    /// The speed a crouch must come at to start a slide, from the ground and when landing.
    static let slideMinSpeed: Float = 6.0
    static let slideLandMinSpeed: Float = 5.0
    /// A fresh slide is pushed to at least this, once per `slideCooldown`.
    static let slideBoostSpeed: Float = 9.8
    static let slideCooldown: Float = 2.0
    /// Below this a slide is over and they are crouch walking.
    static let slideEndSpeed: Float = 3.0
    /// Slide friction: a constant part and one in proportion to the speed, less of the second going downhill so a
    /// hill is worth sliding down.
    static let slideDrag: Float = 1.45
    static let slideFrictionFlat: Float = 0.8
    static let slideFrictionDownhill: Float = 0.2
    static let slideMaxSpeed: Float = 17
    /// How much a slide can be steered: a little, like air control.
    static let slideSteerAccel: Float = 6
    static let slideSteerCap: Float = 1.0

    // Air
    static let airAccel: Float = 14
    /// Air control only adds speed up to this along the way the stick points, so it turns them but doesn't speed them up.
    static let airWishCap: Float = 1.2
    /// Pulling back in the air slows them only this much of the full air acceleration.
    static let airBrake: Float = 0.3
    static let maxHorizontal: Float = 20
    /// A jump pressed this long before landing still happens; one pressed this long after walking off an edge too.
    static let jumpBuffer: Float = 0.12
    static let coyoteTime: Float = 0.1

    // Wall kicks
    /// The jump has to come within this long of touching the wall.
    static let wallKickWindow: Float = 0.2
    static let wallKickUp: Float = 5.2
    /// Of the speed along the wall, kept; and the least they are thrown out from it.
    static let wallKickKeep: Float = 0.92
    static let wallKickOut: Float = 4.0
    static let wallKicksPerAir: Int = 3

    // Mantling and wall climbing
    /// The highest a ledge can be above the feet to be pulled up onto, in the air and in water.
    static let mantleReach: Float = 1.5
    static let swimMantleReach: Float = 2.1
    static let climbSpeed: Float = 2.5
    static let climbTime: Float = 0.42
    static let mantleExitSpeed: Float = 3.2
    /// The dead climbing like spiders (`spiderSlice`): how fast, up a wall and over its top; how far out from the wall
    /// they go round an overhang (a roof's eave); and the most they go up in one climb.
    static let spiderSpeed: Float = 2.4
    static let spiderOut: Float = 1.4
    static let spiderRise: Float = 16

    // Landing
    /// Coming down faster than this is a hard landing: a moment of slow feet, unless they roll it into a slide.
    static let hardLanding: Float = 12
    static let landPenaltyTime: Float = 0.35
    static let landPenaltyScale: Float = 0.55

    // Ziplines
    static let zipSpeed: Float = 11
    static let zipAccel: Float = 18
    /// How close the hands have to be to the cable to catch it with Jump in the air, and with Use.
    static let zipGrab: Float = 1.4
    static let zipUseGrab: Float = 2.4
    static let zipHop: Float = 4.0

    // Skydiving
    static let glideSpeed: Float = 24
    static let glideSink: Float = 8.2
    static let freefallSink: Float = 16
    static let diveSink: Float = 40
    static let diveForward: Float = 14
    static let skyStrafe: Float = 10

    // Swimming
    static let swimSpeed: Float = 3.5
    /// Water deeper than this is swum in.
    static let swimDepth: Float = 1.1
    /// Where the feet float below the surface.
    static let swimFloat: Float = 1.3

    static let stepHeight: Float = 0.46
    /// Come down no faster than this, having walked off something and not jumped, is a step down (0.6 m).
    static let stepDown: Float = 4.6
    /// No faster than this, crouched or down the sights, feet make no sound.
    static let quietSpeed: Float = 3.2
    /// The shortest time (s) between one footfall heard and the next.
    static let footGap: Float = 0.2
    /// A body stopped by something it only clips, by no more than this across (a corner, a sill, a pipe, a plinth, a
    /// tree's trunk, the jamb of a door it is a little off), glances off it as a round one would: it is pushed aside
    /// round the edge, as far as it was held back (at 45 degrees), and goes on with the speed it had. Half its width:
    /// as round as it is wide.
    static let glance: Float = Body.halfWidth
    /// The longest slice of time moved at once.
    static let maxStep: Float = 1 / 120
}

/// Movement state kept per soldier (`Soldier.motion`).
struct Motion: Equatable {
    var state = MoveState.ground
    var sprinting = false
    /// How long everything a sprint needs has held, up to `Move.sprintWindUp`, when it starts. Back to 0 the moment
    /// any of it stops.
    var sprintWind: Float = 0
    /// Buttons as they were last command, to see presses.
    var jumpHeld = false
    var crouchHeld = false
    var useHeld = false
    /// A jump press waiting to be used.
    var jumpBuffer: Float = 0
    /// Time since the feet were last on something, and whether they left it by jumping.
    var airT: Float = 0
    var jumped = false
    var slideT: Float = 0
    var slideCooldown: Float = 0
    /// The last wall touched: its normal (level, pointing out of it), how long ago, and how they were moving then.
    var wallNormal = float3.zero
    var wallT: Float = 10
    var wallApproach = float3.zero
    var wallKicks = 0
    var lastKickNormal = float3.zero
    /// Since the last wall kick, and which way it threw them (+1 to their right): for the camera.
    var kickT: Float = 10
    var kickSide: Float = 0
    var climbT: Float = 0
    var climbing = false
    var climbUsed = false
    var mantleFrom = float3.zero
    var mantleTo = float3.zero
    var mantleT: Float = 0
    var mantleTime: Float = 0
    var mantleExit = float3.zero
    /// One of the dead going up a wall like a spider (`spiderSlice`): the way out of the wall it is on, how far it has
    /// come out from it round an overhang, the height it started from, the highest it has been, the height it last
    /// stepped out from the wall at, and how long it has got no higher and no further out.
    var spider = false
    var spiderNormal = float3.zero
    var spiderOut: Float = 0
    var spiderFrom: Float = 0
    var spiderTop: Float = 0
    var spiderOutY: Float = 0
    var spiderStuck: Float = 0
    /// The zipline ridden (an index into `World.ziplines`), how far along it from `a`, which way and how fast.
    var zip = -1
    var zipAlong: Float = 0
    var zipDir: Float = 1
    var zipSpeed: Float = 0
    var zipCooldown: Float = 0
    /// Going up off a jump tower, before the skydive proper.
    var launching = false
    var landPenalty: Float = 0
    /// How fast they were coming down just before they landed, and how long since they did.
    var landSpeed: Float = 0
    var landT: Float = 10
    /// The eye's drop below its crouch height while sliding, eased in and out.
    var eyeDrop: Float = 0
    var stateT: Float = 0

    // The anti-mech suit (`SuitMovement.swift`).
    /// Double jumps used since the feet last left something, and the time since the last one (its thrusters).
    var airJumps = 0
    var boostT: Float = 10
    /// The grapple: `Hook` (none, flying out, holding on), and how long it has been doing that.
    var hook = Hook.none
    var hookT: Float = 0
    /// Flying, where the hook is and which way it goes. Holding on, the point it bit: in the world, or, on a mech,
    /// from the mech's feet in its own frame (`hookMech`, the mech's id, or -1).
    var hookAt = float3.zero
    var hookDir = float3.zero
    var hookMech = -1
    /// Reeled right up to a mech's hull: how long they have hung on there.
    var hookRide: Float = 0
    /// Seconds until the grapple can be fired again.
    var grappleCool: Float = 0

    enum Hook: UInt8 { case none, flying, holding }
}

extension Soldier {
    var moveState: MoveState { motion.state }
    /// On the ground with their feet working: what bots and the weapons treat as "standing on something".
    var isSliding: Bool { motion.state == .slide }
}

extension Game {
    // MARK: entry points

    /// Starts a soldier falling in a skydive: out of the dropship, or anything else that throws them into the sky.
    func beginSkydive(_ s: Soldier, velocity: float3) {
        s.vel = velocity
        s.onGround = false
        s.crouch = 0
        setState(s, .skydive)
        s.motion.launching = false
    }

    /// Moves one soldier by one command.
    func move(_ s: Soldier, cmd: UserCmd, dt: Float) {
        guard dt > 0 else { return }
        var cmd = cmd
        if cmd.jump && !s.motion.jumpHeld { s.motion.jumpBuffer = Move.jumpBuffer }
        let crouchPressed = cmd.crouch && !s.motion.crouchHeld
        let usePressed = cmd.use && !s.motion.useHeld
        let grapplePressed = cmd.grapple
        s.motion.jumpHeld = cmd.jump
        s.motion.crouchHeld = cmd.crouch
        s.motion.useHeld = cmd.use
        s.wantsCrouch = cmd.crouch
        // Bots duck through a window they have broken, where it is too low to walk through, and step round its middle post.
        if s !== player, s.brain != nil || s.zombie != nil, cmd.forward != 0 || cmd.strafe != 0, role != .client {
            let f = float3(-sin(s.yaw), 0, -cos(s.yaw)), r = float3(cos(s.yaw), 0, -sin(s.yaw))
            if let way = throughGlass(s, wish: f * cmd.forward + r * cmd.strafe) {
                if way.duck {
                    cmd.crouch = true
                    s.wantsCrouch = true
                } else {
                    (cmd.forward, cmd.strafe) = (dot(way.aside, f), dot(way.aside, r))
                }
            }
        }

        let slices = Swift.max(1, Int((dt / Move.maxStep).rounded(.up)))
        let h = dt / Float(slices)
        let from = s.pos.y, walking = s.onGround && s.motion.state == .ground
        for i in 0..<slices {
            moveSlice(s, cmd: cmd, dt: h, crouchPressed: i == 0 && crouchPressed, usePressed: i == 0 && usePressed,
                      grapplePressed: i == 0 && grapplePressed)
        }
        // A bot or one of the dead with a window in its way puts it through (`GameGlass.swift`).
        if s !== player, s.brain != nil || s.zombie != nil, cmd.forward != 0 || cmd.strafe != 0 {
            leanOnGlass(s, wish: float3(-sin(s.yaw), 0, -cos(s.yaw)) * cmd.forward + float3(cos(s.yaw), 0, -sin(s.yaw)) * cmd.strafe, dt: dt)
        }
        // Mech Royale's walls hold everyone in their hex (`HexGame.swift`).
        if let hx = royale?.hexes { hexKeep(s, hx) }

        // Footsteps
        let speed = length(float2(s.vel.x, s.vel.z))
        if !replayingPrediction { s.sinceFoot += dt }
        if s.onGround && s.motion.state == .ground && speed > Move.quietSpeed && !replayingPrediction {
            // Up onto something (a curb, a stair, a crate; not up a slope): the foot that takes them up is heard on it.
            if walking && s.pos.y - from > 0.12 && s.pos.y > (world.terrain?.height(s.pos.x, s.pos.z) ?? 0) + 0.06 { footfall(s) }
            s.moveStepAccum += speed * dt
            if s.moveStepAccum > 2.3 {
                s.moveStepAccum = 0
                footfall(s)
                noiseEvents.append((s.pos, s.team, 2.2))
            }
        }
    }

    func setState(_ s: Soldier, _ state: MoveState) {
        let was = s.motion.state
        if was != state { s.motion.stateT = 0 }
        s.motion.state = state
        guard was != state else { return }
        // Feet on something, a cable or water again: the suit's double jump is there for the next time in the air.
        if state == .ground || state == .zipline || state == .swim || state == .mantle { s.motion.airJumps = 0 }
        switch state {
        case .slide: moveSound(s, .slide)
        case .mantle:
            // Up over something low is a step up, not a climb: feet coming down off one thing onto the next catch on it.
            if s.motion.mantleTo.y - s.motion.mantleFrom.y > 0.6 { moveSound(s, .mantle) } else { footfall(s) }
        case .zipline: moveSound(s, .zip)
        case .swim: moveSound(s, .splash)
        case .ground where was == .air || was == .skydive:
            let fall = s.motion.landSpeed
            if was == .skydive || fall > Move.hardLanding {
                moveSound(s, .hardLand)
            } else if !s.motion.jumped && fall < Move.stepDown {
                // Walked off something low: a step down onto whatever is there. (It used to be a jump's landing, a thud off
                // anything higher than about 18 cm that the ground didn't catch them on.)
                if length(float2(s.vel.x, s.vel.z)) > Move.quietSpeed { footfall(s) }
            } else if fall > 2.5 {
                moveSound(s, .land)
            }
        default: break
        }
    }

    /// A movement sound: heard here, and by everyone else through the host.
    func moveSound(_ s: Soldier, _ k: MoveSound) {
        guard !replayingPrediction else { return }
        onSound?(.move(k, s.pos, own: s === player))
        onNetEvent?(.moveSound(soldier: UInt8(clamping: s.id), kind: k.rawValue))
    }

    // MARK: one slice

    private func moveSlice(_ s: Soldier, cmd: UserCmd, dt: Float, crouchPressed: Bool, usePressed: Bool, grapplePressed: Bool) {
        var m = s.motion
        m.jumpBuffer = Swift.max(0, m.jumpBuffer - dt)
        m.slideCooldown = Swift.max(0, m.slideCooldown - dt)
        m.wallT += dt
        m.kickT += dt
        m.landT += dt
        m.landPenalty = Swift.max(0, m.landPenalty - dt)
        m.zipCooldown = Swift.max(0, m.zipCooldown - dt)
        m.stateT += dt
        m.eyeDrop = damp(m.eyeDrop, m.state == .slide ? 0.2 : 0, 10, dt)
        m.boostT += dt
        m.grappleCool = Swift.max(0, m.grappleCool - dt)
        s.motion = m

        // The suit's grapple: fired or let go, the hook flying out, and holding on, which pulls them in its place.
        if suitMoving(s) {
            // A flat battery fires no hook.
            if grapplePressed && (suitPowered(s) || s.motion.hook != .none) { pressGrapple(s) }
            if s.motion.hook == .flying { flyHook(s, dt: dt) }
            if s.motion.hook == .holding, s.motion.state != .mantle && s.motion.state != .zipline && s.motion.state != .skydive {
                grappleSlice(s, cmd: cmd, dt: dt)
                return
            }
        } else if s.motion.hook != .none {
            dropHook(s)
        }

        // One of the dead climbing like a spider: up the wall and over the top, along its face.
        if s.motion.spider {
            spiderSlice(s, cmd: cmd, dt: dt)
            return
        }
        switch s.motion.state {
        case .mantle:
            mantleSlice(s, cmd: cmd, dt: dt)
            return
        case .zipline:
            ziplineSlice(s, cmd: cmd, dt: dt, crouchPressed: crouchPressed)
            return
        case .skydive:
            skydiveSlice(s, cmd: cmd, dt: dt)
            return
        default:
            break
        }

        // Things to grab and pads to stand on.
        if grabZipline(s, cmd: cmd, usePressed: usePressed) { return }
        if usePressed, let tower = towerUnderfoot(s) {
            s.pos.y += 0.02
            s.vel = float3(s.vel.x * 0.2, (2 * Body.gravity * tower.launchHeight).squareRoot(), s.vel.z * 0.2)
            s.onGround = false
            s.crouch = 0
            setState(s, .skydive)
            s.motion.launching = true
            moveSound(s, .launch)
            return
        }

        if s.motion.state != .swim, enteringWater(s) {
            setState(s, .swim)
            s.vel.y *= 0.3
            s.onGround = false
            s.motion.climbing = false
        }
        if s.motion.state == .swim {
            swimSlice(s, cmd: cmd, dt: dt)
            return
        }
        walkSlice(s, cmd: cmd, dt: dt, crouchPressed: crouchPressed)
    }

    // MARK: ground, slide and air

    func walkSlice(_ s: Soldier, cmd: UserCmd, dt: Float, crouchPressed: Bool) {
        let yawF = float3(-sin(s.yaw), 0, -cos(s.yaw))
        let yawR = float3(cos(s.yaw), 0, -sin(s.yaw))
        var wish = yawF * cmd.forward + yawR * cmd.strafe
        if length(wish) > 1 { wish = normalize(wish) }
        let wishLen = length(wish)
        let wishDir = wishLen > 1e-4 ? wish / wishLen : float3.zero

        // Feet that have nothing under them are in the air, however they got there.
        if !s.onGround && (s.motion.state == .ground || s.motion.state == .slide) {
            setState(s, .air)
            s.motion.airT = 0
            s.motion.jumped = false
        }
        // Stance: a slide is always crouched; standing up needs headroom.
        let crouchTarget: Float = s.motion.state == .slide || cmd.crouch ? 1 : 0
        updateCrouch(s, toward: crouchTarget, rate: s.motion.state == .slide ? 11 : 7, dt: dt)

        // A sprint takes a moment to get into (`Move.sprintWindUp`), and none of it while aiming down the sights (or
        // with the sights still coming down), with the trigger held, or while the gun cycles between shots: nobody
        // shoots at a sprint, and a sniper's bolt between shots, the scope off the eye, isn't the moment to break into
        // one. Held, toggled or automatic, it is the same. In the suit the legs are the suit's and the guns are
        // steadied for it: it runs and shoots, and only the sights stop it.
        let suit = suitMoving(s)
        // A flat suit is dead weight: half anyone's speed, and no sprint, no jump (`Suit.swift`).
        let powered = suitPowered(s)
        // Downpour's quick legs (`Downpour.swift`): a quarter faster everywhere on the ground.
        let scale: Float = suit ? (powered ? Suit.speedScale : Suit.flatSpeed) : downpourLegs(s) ? Downpour.legSpeed : 1
        let aiming = s.scoped || s.adsT > 0 || (!suit && (cmd.fire || s.cooldown > 0))
        let canSprint = cmd.sprint && cmd.forward > 0.2 && !cmd.crouch && !aiming && s.motion.state != .slide && powered
        s.motion.sprintWind = canSprint ? Swift.min(s.motion.sprintWind + dt, Move.sprintWindUp) : 0
        s.motion.sprinting = canSprint && s.motion.sprintWind >= Move.sprintWindUp
        if suit && s.motion.sprinting { drainSuit(s, Suit.sprintDrain * dt) }
        if suit && !powered { s.motion.jumpBuffer = 0 }
        var horizontal = float3(s.vel.x, 0, s.vel.z)
        var speed = length(horizontal)

        switch s.motion.state {
        case .ground:
            if crouchPressed && speed >= Move.slideMinSpeed {
                startSlide(s, horizontal: &horizontal)
            } else if s.motion.jumpBuffer > 0, let top = rubbleClimb(s) {
                // In or against a heap of rubble: up onto it.
                beginMantle(s, to: top, forward: false)
                return
            } else if s.motion.jumpBuffer > 0 {
                jump(s)
            } else {
                var maxSpeed = s.motion.sprinting ? Move.sprintSpeed : Move.jogSpeed
                // Down the sights it's a steady walk, slower the heavier the gun.
                if s.adsT > 0 { maxSpeed = lerp(maxSpeed, Move.jogSpeed * s.aim.walk, s.adsT) }
                if s.crouch > 0.5 || cmd.crouch { maxSpeed = Move.crouchSpeed }
                if s.motion.landPenalty > 0 { maxSpeed *= Move.landPenaltyScale }
                maxSpeed *= scale
                // One of the dead goes at its own pace (`Zombies.swift`).
                if let z = s.zombie { maxSpeed = z.speed }
                // Friction, then the feet push toward the wanted speed.
                if speed > 1e-3 {
                    let drop = Swift.max(speed, Move.stopSpeed) * Move.groundFriction * dt
                    horizontal *= Swift.max(speed - drop, 0) / speed
                }
                accelerate(&horizontal, dir: wishDir, wishSpeed: wishLen * maxSpeed, accel: Move.groundAccel * (suit && powered ? Suit.accelScale : downpourLegs(s) ? Downpour.legSpeed : 1) * dt)
            }
        case .slide:
            s.motion.slideT += dt
            if !cmd.crouch || speed < Move.slideEndSpeed {
                // Let go of crouch, or ran out of speed: back on their feet (or crouch walking).
                setState(s, .ground)
            } else if s.motion.jumpBuffer > 0 {
                jump(s)
            } else {
                slideFriction(s, horizontal: &horizontal, dt: dt)
                accelerate(&horizontal, dir: wishDir, wishSpeed: wishLen * Move.slideSteerCap * scale, accel: Move.slideSteerAccel * scale * dt)
                speed = length(horizontal)
                let most = suit ? Suit.slideMaxSpeed : Move.slideMaxSpeed
                if speed > most { horizontal *= most / speed }
            }
        default:
            // Air
            s.motion.airT += dt
            let facing = dot(yawF, -s.motion.wallNormal)
            let touching = s.motion.wallT < 0.12
            if s.motion.jumpBuffer > 0 && s.motion.airT < Move.coyoteTime && !s.motion.jumped {
                // Walked off an edge a moment ago: the jump still counts.
                jump(s)
            } else if s.motion.jumpBuffer > 0 && wallKick(s, horizontal: &horizontal) {
                // Kicked off a wall.
            } else if s.motion.jumpBuffer > 0 && suit && s.motion.airJumps < Suit.airJumps {
                // The suit's thrusters: a second jump in the air, the way the stick points.
                airJump(s, horizontal: &horizontal, wishDir: wishDir, wishLen: wishLen)
            } else if s.motion.jumpBuffer > 0 && downpourLegs(s) && s.motion.airJumps < Downpour.airJumps {
                // Downpour's legs: one more off nothing, the way the stick points.
                downpourAirJump(s, horizontal: &horizontal, wishDir: wishDir, wishLen: wishLen)
            } else if cmd.forward > 0.3 && touching && facing > 0.5, let ledge = findLedge(s, reach: Move.mantleReach) {
                beginMantle(s, to: ledge, forward: cmd.forward > 0.3)
                return
            } else if s.zombie != nil && cmd.forward > 0.3 && touching && facing > 0.5 && s.zombieMind.climbTo > s.pos.y + 0.6 {
                // One of the dead after someone above it: up the wall like a spider, however high.
                beginSpider(s)
                return
            } else {
                // Climbing a wall they ran or jumped into, holding forward: once the jump has slowed to climbing speed
                // the hands and feet keep them going up at that for `climbTime`. Letting go of the wall ends it.
                let canClimb = cmd.forward > 0.3 && touching && facing > 0.7 && !s.motion.climbUsed && s.vel.y > -3
                if canClimb {
                    s.motion.climbing = s.vel.y - Body.gravity * dt < Move.climbSpeed
                    if s.motion.climbing { s.motion.climbT += dt }
                    if s.motion.climbT >= Move.climbTime * (s.zombie != nil ? Body.zombieClimbScale : 1) {
                        s.motion.climbUsed = true
                        s.motion.climbing = false
                    }
                } else if s.motion.climbing {
                    s.motion.climbing = false
                    s.motion.climbUsed = true
                }
                airAccelerate(&horizontal, dir: wishDir, wishLen: wishLen, dt: dt)
            }
        }

        // Nobody goes faster than this outside a skydive or a zipline. The suit carries what a grapple gave it further.
        speed = length(horizontal)
        let cap = suit ? Suit.maxHorizontal : Move.maxHorizontal
        if speed > cap { horizontal *= cap / speed }
        s.vel.x = horizontal.x
        s.vel.z = horizontal.z

        let rise = s.vel.y
        if !s.onGround {
            s.vel.y -= Body.gravity * dt
            if s.motion.climbing { s.vel.y = Swift.max(s.vel.y, Move.climbSpeed) }
        } else {
            s.vel.y = Swift.max(s.vel.y, 0)
        }

        let wasGround = s.onGround
        travel(s, rise: rise, dt: dt, stepUp: s.onGround)

        // What touching down or leaving the ground does.
        if s.onGround && !wasGround {
            land(s, cmd: cmd)
        } else if !s.onGround && wasGround && s.motion.state != .air {
            setState(s, .air)
            s.motion.airT = 0
            s.motion.jumped = s.vel.y > 1
            s.motion.wallKicks = 0
            s.motion.climbUsed = false
            s.motion.climbT = 0
            s.motion.lastKickNormal = .zero
        } else if s.onGround && s.motion.state == .air {
            land(s, cmd: cmd)
        }
        if !s.onGround { s.motion.landSpeed = Swift.max(0, -s.vel.y) }
    }

    /// Quake-style: add speed along `dir` up to `wishSpeed` in that direction, at most `accel` at a time.
    func accelerate(_ v: inout float3, dir: float3, wishSpeed: Float, accel: Float) {
        guard wishSpeed > 0 else { return }
        let add = wishSpeed - dot(v, dir)
        if add > 0 { v += dir * Swift.min(add, accel * wishSpeed / Swift.max(wishSpeed, 1)) }
    }

    /// Air control: low, so momentum carries them; turning with the stick held to the side curves the path without
    /// making it any faster, and pulling back slows them only a little.
    func airAccelerate(_ v: inout float3, dir: float3, wishLen: Float, dt: Float) {
        guard wishLen > 1e-3 else { return }
        let before = length(v)
        let along = before > 1e-3 ? dot(dir, v / before) : 1
        let accel = Move.airAccel * (along < -0.3 ? Move.airBrake : 1)
        let add = Move.airWishCap * wishLen - dot(v, dir)
        if add > 0 { v += dir * Swift.min(add, accel * dt) }
        // Turning keeps the speed it had; only from nearly still can the stick build any up.
        let after = length(v)
        let limit = Swift.max(before, Move.airWishCap * wishLen)
        if after > limit && after > 1e-4 { v *= limit / after }
    }

    private func updateCrouch(_ s: Soldier, toward target: Float, rate: Float, dt: Float) {
        if target < s.crouch {
            let test = AABB(min: s.pos - float3(Body.halfWidth - 0.01, -0.1, Body.halfWidth - 0.01),
                            max: s.pos + float3(Body.halfWidth - 0.01, Body.standHeight, Body.halfWidth - 0.01))
            if !world.overlaps(test) { s.crouch = Swift.max(target, s.crouch - dt * rate) }
        } else if target > s.crouch {
            s.crouch = Swift.min(target, s.crouch + dt * rate)
        }
    }

    private func jump(_ s: Soldier) {
        s.motion.jumpBuffer = 0
        // The suit's legs throw them three times as high, on its battery.
        s.vel.y = suitMoving(s) ? Suit.jumpSpeed : s.zombie != nil ? Body.zombieJumpSpeed : downpourLegs(s) ? Downpour.jumpSpeed : Body.jumpSpeed
        if suitMoving(s) { drainSuit(s, Suit.jumpDrain) }
        s.motion.airJumps = 0
        s.onGround = false
        s.motion.jumped = true
        s.motion.airT = 0
        s.motion.wallKicks = 0
        s.motion.climbUsed = false
        s.motion.climbT = 0
        s.motion.climbing = false
        s.motion.lastKickNormal = .zero
        setState(s, .air)
        moveSound(s, .jump)
    }

    private func startSlide(_ s: Soldier, horizontal: inout float3) {
        let speed = length(horizontal)
        if s.motion.slideCooldown <= 0 && speed > 1e-3 {
            horizontal *= Swift.max(speed, suitMoving(s) ? Suit.slideBoostSpeed : downpourLegs(s) ? Downpour.slideBoostSpeed : Move.slideBoostSpeed) / speed
            s.motion.slideCooldown = Move.slideCooldown
        }
        s.motion.slideT = 0
        s.motion.sprinting = false
        s.motion.sprintWind = 0
        setState(s, .slide)
    }

    /// The slope's pull along the ground and the slide's friction.
    private func slideFriction(_ s: Soldier, horizontal: inout float3, dt: Float) {
        var pull = float3.zero
        if let terrain = world.terrain, s.pos.y < terrain.height(s.pos.x, s.pos.z) + 0.05 {
            // The part of gravity along the slope, as it shows level: g sinθ cosθ toward downhill.
            let n = terrain.normal(s.pos.x, s.pos.z)
            pull = float3(n.x, 0, n.z) * n.y * Body.gravity
        }
        let speed = length(horizontal)
        let dir = speed > 1e-3 ? horizontal / speed : float3.zero
        let downhill = dot(pull, dir)
        let k = lerp(Move.slideFrictionFlat, Move.slideFrictionDownhill, saturate(downhill / 2.5))
        horizontal += pull * dt
        let s2 = length(horizontal)
        if s2 > 1e-3 {
            let drop = (Move.slideDrag + k * s2) * dt
            horizontal *= Swift.max(s2 - drop, 0) / s2
        }
    }

    /// Touching down: from a jump into a slide if crouch is held and there's speed (no frame of friction in between),
    /// a hard landing slows the feet a moment, or they just land.
    private func land(_ s: Soldier, cmd: UserCmd) {
        let fall = s.motion.landSpeed
        s.motion.landT = 0
        s.motion.climbing = false
        s.motion.climbUsed = false
        s.motion.climbT = 0
        s.motion.wallKicks = 0
        s.motion.lastKickNormal = .zero
        var horizontal = float3(s.vel.x, 0, s.vel.z)
        let speed = length(horizontal)
        if cmd.crouch && (speed >= Move.slideLandMinSpeed || (fall > Move.hardLanding && speed > 2)) {
            startSlide(s, horizontal: &horizontal)
            s.vel.x = horizontal.x
            s.vel.z = horizontal.z
            return
        }
        // The suit's legs take any landing: no stumble.
        if fall > Move.hardLanding && !suitMoving(s) { s.motion.landPenalty = Move.landPenaltyTime }
        // A jump pressed just before landing goes on the next slice, from the ground.
        setState(s, .ground)
    }

    // MARK: walls

    /// A jump just after touching a wall in the air throws them back off it: the speed into the wall turned round,
    /// most of that along it kept, and an upward kick. A few a jump, and never the same wall twice running.
    private func wallKick(_ s: Soldier, horizontal: inout float3) -> Bool {
        let m = s.motion
        guard m.wallT < Move.wallKickWindow, m.airT > 0.06, m.wallKicks < Move.wallKicksPerAir,
              dot(m.lastKickNormal, m.wallNormal) < 0.9 else { return false }
        let n = m.wallNormal
        let into = -dot(m.wallApproach, n)
        guard into > 1 else { return false }
        let along = m.wallApproach + n * into
        let out = Swift.max(into * 0.85, Move.wallKickOut)
        var v = along * Move.wallKickKeep + n * out
        // Never faster than they hit it, unless that was slow.
        let cap = Swift.max(length(m.wallApproach), 6)
        if length(v) > cap { v *= cap / length(v) }
        horizontal = v
        s.vel.y = Swift.max(s.vel.y, Move.wallKickUp)
        s.motion.jumpBuffer = 0
        s.motion.wallKicks += 1
        if suitMoving(s) { drainSuit(s, Suit.jumpDrain) }
        moveSound(s, .kick)
        s.motion.lastKickNormal = n
        s.motion.kickT = 0
        s.motion.climbing = false
        s.motion.climbUsed = true
        let right = float3(cos(s.yaw), 0, -sin(s.yaw))
        s.motion.kickSide = dot(n, right) > 0 ? 1 : -1
        return true
    }

    /// Where they would stand on top of the ledge in front of the wall they are touching, if there's one within
    /// `reach` above the feet with room to stand (or crouch) on it and nothing over their head on the way up.
    func findLedge(_ s: Soldier, reach: Float) -> float3? {
        let n = s.motion.wallNormal
        guard length_squared(n) > 0.5 else { return nil }
        let into = -n
        let feet = s.pos.y
        let hw = Body.halfWidth
        for d: Float in [0.38, 0.65] {
            let spot = s.pos + into * (hw + d)
            // The top of whatever is there, no higher than the hands reach.
            let top = world.groundHeight(at: float3(spot.x, feet + reach, spot.z), radius: 0.12)
            let rise = top - feet
            guard rise > 0.05, rise <= reach + 0.01 else { continue }
            if let t = world.terrain, abs(t.height(spot.x, spot.z) - top) < 0.02, t.normal(spot.x, spot.z).y < Terrain.standable { continue }
            let dest = float3(spot.x, top + 0.002, spot.z)
            let room = AABB(min: dest + float3(-hw + 0.02, 0.02, -hw + 0.02), max: dest + float3(hw - 0.02, Body.crouchHeight, hw - 0.02))
            guard !world.overlaps(room), world.withinEdge(room) else { continue }
            // Nothing above them on the way up.
            let column = AABB(min: float3(s.pos.x - hw + 0.03, feet + 0.2, s.pos.z - hw + 0.03),
                              max: float3(s.pos.x + hw - 0.03, top + Body.crouchHeight, s.pos.z + hw - 0.03))
            guard !world.overlaps(column) else { continue }
            // Nor across the top, from over where they are to where they'll stand.
            let across = AABB(min: simd_min(s.pos, dest) + float3(-hw + 0.03, 0, -hw + 0.03), max: simd_max(s.pos, dest) + float3(hw - 0.03, 0, hw - 0.03))
            guard !world.overlaps(AABB(min: float3(across.min.x, top + 0.03, across.min.z), max: float3(across.max.x, top + Body.crouchHeight, across.max.z))) else { continue }
            return dest
        }
        return nil
    }

    /// Jumping in or against a heap of rubble (`CollapseHeap`): the top of the rubble on the floor they are on, where
    /// they stand or just ahead, if that is more than a step up and there is room to stand on it. Sets the way they
    /// face as the wall they climb.
    func rubbleClimb(_ s: Soldier) -> float3? {
        let st = world.damage.current
        guard !st.fallen.isEmpty else { return nil }
        let fwd = float3(-sin(s.yaw), 0, -cos(s.yaw))
        let feet = s.pos.y
        let hw = Body.halfWidth
        var best: float3?
        for b in st.fallen.keys.sorted() {
            guard let f = st.fallen[b]?.field, !f.isEmpty, Game.near(f.bounds, s.pos, 2.5) else { continue }
            for d: Float in [0, 0.6, 1.2, 2.0] {
                let p = s.pos + fwd * d
                // (The rubble on their own floor: not on the one over them.)
                guard let t = Game.rubbleTop(f, at: p, below: feet + 0.5), t > feet + 0.45 else { continue }
                // On the highest of it under their feet there: on a slope the rubble just beyond is higher.
                let stand = world.groundHeight(at: float3(p.x, t + 0.6, p.z), radius: hw - 0.02)
                guard stand > feet + 0.45, stand < t + 0.55, stand + 0.02 > (best?.y ?? -.greatestFiniteMagnitude) else { continue }
                let dest = float3(p.x, stand + 0.02, p.z)
                let room = AABB(min: dest + float3(-hw + 0.02, 0.02, -hw + 0.02), max: dest + float3(hw - 0.02, Body.crouchHeight, hw - 0.02))
                guard !world.overlaps(room), world.withinEdge(room) else { continue }
                // Nothing in the way over the rubble, from over where they are to where they'll stand.
                let lo = simd_min(s.pos, dest), hi = simd_max(s.pos, dest)
                guard !world.overlaps(AABB(min: float3(lo.x - hw + 0.03, stand + 0.05, lo.z - hw + 0.03),
                                           max: float3(hi.x + hw - 0.03, stand + Body.crouchHeight, hi.z + hw - 0.03))) else { continue }
                best = dest
            }
        }
        if best != nil { s.motion.wallNormal = -fwd }
        return best
    }

    func beginMantle(_ s: Soldier, to dest: float3, forward: Bool) {
        let rise = dest.y - s.pos.y
        s.motion.mantleFrom = s.pos
        s.motion.mantleTo = dest
        s.motion.mantleT = 0
        s.motion.mantleTime = 0.22 + 0.14 * Swift.max(rise, 0)
        s.motion.mantleExit = -s.motion.wallNormal * (forward ? Move.mantleExitSpeed : 1)
        s.motion.climbing = false
        s.motion.jumpBuffer = 0
        s.onGround = false
        setState(s, .mantle)
    }

    /// One of the dead taking to the wall it is touching like a spider, to get at someone above it.
    func beginSpider(_ s: Soldier) {
        let n = float3(s.motion.wallNormal.x, 0, s.motion.wallNormal.z)
        guard length_squared(n) > 0.25 else { return }
        s.motion.spider = true
        s.motion.spiderNormal = normalize(n)
        s.motion.spiderOut = 0
        s.motion.spiderFrom = s.pos.y
        s.motion.spiderTop = s.pos.y
        s.motion.spiderOutY = s.pos.y
        s.motion.spiderStuck = 0
        s.motion.climbing = true
        s.motion.jumpBuffer = 0
        s.vel = .zero
        s.onGround = false
    }

    /// Up a wall like a spider, and round whatever overhangs it, to someone above: in over the top wherever the wall has
    /// ended and nothing is over it for a way up (so never in at a window or a door, which have wall over them); else
    /// pressed back onto the face if it has come off it (not under an overhang it has just stepped out round, until it
    /// is up past it); else up the face while it can; else, under an overhang, out from the wall until it can go up
    /// again. On something above where it started, it is done and walks on; let go of, too high, or getting no higher
    /// and no further out for a moment, it drops. Only the host moves the dead: a client
    /// sees where they are, and that they are climbing.
    private func spiderSlice(_ s: Soldier, cmd: UserCmd, dt: Float) {
        let n = s.motion.spiderNormal
        let step = Move.spiderSpeed * dt
        let hw = Body.halfWidth - 0.02, h = Body.standHeight
        func clear(_ p: float3) -> Bool { !world.overlaps(AABB(min: p + float3(-hw, 0.01, -hw), max: p + float3(hw, h, hw))) }
        func open(_ p: float3) -> Bool { !world.overlaps(AABB(min: p + float3(-hw, h, -hw), max: p + float3(hw, h + 1.2, hw))) }
        let before = s.pos
        let risen = s.pos.y - s.motion.spiderFrom
        var moved = false, cameIn = false, wentOut = false
        if cmd.forward > 0.3 && risen < Move.spiderRise {
            let inward = s.pos - n * step, deep = s.pos - n * 0.3
            let wallThere = !clear(deep)
            let mayPress = s.motion.spiderOut <= 0 || s.pos.y > s.motion.spiderOutY + 0.15
            if risen > 0.3 && !wallThere && open(deep) {
                // Past the top of the wall, with sky over it: in.
                s.pos = inward
                s.motion.spiderOut = Swift.max(0, s.motion.spiderOut - step)
                moved = true
                cameIn = true
            } else if wallThere && mayPress && clear(inward) {
                // Pressed back onto the face where it leans away or there is a gap.
                s.pos = inward
                s.motion.spiderOut = Swift.max(0, s.motion.spiderOut - step)
                moved = true
            } else if clear(s.pos + float3(0, step, 0)) {
                s.pos.y += step
                moved = true
            } else if s.motion.spiderOut < Move.spiderOut && clear(s.pos + n * step) {
                s.pos += n * step
                s.motion.spiderOut += step
                s.motion.spiderOutY = s.pos.y
                moved = true
                wentOut = true
            }
        }
        // Stuck: no higher and no further out (pressing back onto the face alone is no headway).
        if s.pos.y > s.motion.spiderTop + 0.005 || wentOut {
            s.motion.spiderTop = Swift.max(s.motion.spiderTop, s.pos.y)
            s.motion.spiderStuck = 0
        } else {
            s.motion.spiderStuck += dt
        }
        s.vel = (s.pos - before) / dt
        s.motion.wallNormal = n
        s.motion.wallT = 0
        // Over the top: with something under its feet (a pitched roof's slope a little below them) it is on it; with a
        // drop under it, it lets go onto whatever is there.
        if cameIn {
            let under = world.groundHeight(at: s.pos + float3(0, 0.3, 0), radius: hw)
            if s.pos.y - under < 0.25 {
                s.pos.y = under + 0.002
                endSpider(s, standing: true)
            } else if s.pos.y - under > 0.6 || s.motion.spiderStuck >= 0.4 {
                endSpider(s, standing: false)
            }
            return
        }
        if (!moved && (cmd.forward <= 0.3 || risen >= Move.spiderRise)) || s.motion.spiderStuck >= 0.4 { endSpider(s, standing: false) }
    }

    private func endSpider(_ s: Soldier, standing: Bool) {
        let n = s.motion.spiderNormal
        s.motion.spider = false
        s.motion.climbing = false
        s.motion.climbUsed = true
        if standing {
            s.onGround = true
            s.vel = -n * 1.2
            s.motion.landSpeed = 0
            s.motion.landT = 0
            setState(s, .ground)
        } else {
            s.onGround = false
            s.vel = n * 0.6
            setState(s, .air)
            s.motion.airT = 0
        }
    }

    /// Up the face, then over the lip: scripted, through space `findLedge` has already found clear.
    private func mantleSlice(_ s: Soldier, cmd: UserCmd, dt: Float) {
        let m = s.motion
        let t = Swift.min(m.mantleT + dt, m.mantleTime)
        s.motion.mantleT = t
        let u = t / m.mantleTime
        let up = 1 - pow(1 - saturate(u / 0.62), 2)
        let over = smoothstep(0.62, 1, u)
        let from = m.mantleFrom, to = m.mantleTo
        let before = s.pos
        s.pos = float3(from.x + (to.x - from.x) * over, from.y + (to.y - from.y) * up, from.z + (to.z - from.z) * over)
        s.vel = (s.pos - before) / dt
        // Crouched over the lip if there's no room to stand on top.
        updateCrouch(s, toward: u > 0.5 ? (cmd.crouch ? 1 : 0) : s.crouch, rate: 7, dt: dt)
        if t >= m.mantleTime {
            s.pos = to
            s.vel = m.mantleExit
            s.onGround = true
            s.motion.landSpeed = 0
            s.motion.landT = 0
            setState(s, .ground)
            let standing = AABB(min: to + float3(-Body.halfWidth + 0.01, 0.1, -Body.halfWidth + 0.01), max: to + float3(Body.halfWidth - 0.01, Body.standHeight, Body.halfWidth - 0.01))
            if world.overlaps(standing) { s.crouch = 1 }
        }
    }

    // MARK: moving through the world

    private func sweep(_ s: Soldier, axis: Int, amount: Float) -> (moved: Float, hit: Bool) {
        guard amount != 0 else { return (0, false) }
        let skin: Float = 0.001
        let box = s.box
        let a1 = (axis + 1) % 3, a2 = (axis + 2) % 3
        var allowed = amount
        var hit = false
        /// Something in the way from `lo` to `hi` along the axis.
        func block(_ lo: Float, _ hi: Float) {
            if amount > 0 {
                let gap = lo - box.max[axis]
                if gap >= -0.002 && gap - skin < allowed {
                    allowed = Swift.max(gap - skin, 0)
                    hit = true
                }
            } else {
                let gap = hi - box.min[axis]
                if gap <= 0.002 && gap + skin > allowed {
                    allowed = Swift.min(gap + skin, 0)
                    hit = true
                }
            }
        }
        // Only what lies along the way: the box, stretched by how far it is going.
        var x0 = box.min.x, x1 = box.max.x, z0 = box.min.z, z1 = box.max.z
        if axis == 0 {
            x0 += Swift.min(amount, 0) - 0.01
            x1 += Swift.max(amount, 0) + 0.01
        } else if axis == 2 {
            z0 += Swift.min(amount, 0) - 0.01
            z1 += Swift.max(amount, 0) + 0.01
        }
        world.eachSolid(x0: x0, x1: x1, z0: z0, z1: z1) { o in
            if o.max[a1] <= box.min[a1] || o.min[a1] >= box.max[a1] { return }
            if o.max[a2] <= box.min[a2] || o.min[a2] >= box.max[a2] { return }
            block(o.min[axis], o.max[axis])
        }
        // A prop's prism is in the way where its outline crosses the band the soldier moves through.
        func across(_ o: AABB) -> Bool {
            !(o.max[a1] <= box.min[a1] || o.min[a1] >= box.max[a1] || o.max[a2] <= box.min[a2] || o.min[a2] >= box.max[a2])
        }
        world.eachPrism(where: across) { i in
            let p = world.prisms[i]
            guard across(p.bounds) else { return }
            if axis == 1 {
                if p.footprintOverlaps(x0: box.min.x, x1: box.max.x, z0: box.min.z, z1: box.max.z) { block(p.y0, p.y1) }
            } else {
                let other = axis == 0 ? 2 : 0
                if let (lo, hi) = p.extent(along: axis, from: box.min[other], to: box.max[other]) { block(lo, hi) }
            }
        }
        // The map's edge, from the ground to the sky.
        if axis != 1, let k = world.keepIn {
            block(k.max[axis], .greatestFiniteMagnitude)
            block(-.greatestFiniteMagnitude, k.min[axis])
        }
        s.pos[axis] += allowed
        return (allowed, hit)
    }

    /// Whether a soldier is up against the map's edge on the side they were moving toward (`sign` +1 or -1 along x or
    /// z): stopped there, but not by a wall to kick off or climb.
    private func atEdge(_ s: Soldier, axis: Int, sign: Float) -> Bool {
        guard let k = world.keepIn else { return false }
        let b = s.box
        return sign > 0 ? b.max[axis] >= k.max[axis] - 0.01 : b.min[axis] <= k.min[axis] + 0.01
    }

    /// Across, x then z. Stopped short on one of them by something the body only clips, it glances off (`glance`):
    /// `glanced` says on which, and how far aside it was pushed isn't in what is returned.
    private func moveHorizontal(_ s: Soldier, delta: float3, glanced: inout (x: Bool, z: Bool)) -> float3 {
        var moved = float3.zero
        for axis in [0, 2] {
            let r = sweep(s, axis: axis, amount: delta[axis])
            moved[axis] = r.moved
            guard r.hit, abs(r.moved) < abs(delta[axis]) - 1e-5 else { continue }
            if let on = glance(s, axis: axis, amount: delta[axis] - r.moved, lateral: delta[2 - axis]) {
                moved[axis] += on
                if axis == 0 { glanced.x = true } else { glanced.z = true }
            }
        }
        return moved
    }

    /// A body held back along `axis` (by `amount` still to go) by something it only clips: pushed aside round its edge,
    /// toward whichever side is nearer (by no more than `Move.glance`) and clear, by as much as it was held back, then on
    /// along the axis with what is left. How far on it got, or nil (and nowhere moved) when it doesn't glance.
    /// `lateral` is its move across this step: pressing back the other way (into the wall a sill stands out from) is
    /// made up for, so that it still gets round, as a rounded body pressed into the wall would.
    private func glance(_ s: Soldier, axis: Int, amount: Float, lateral: Float) -> Float? {
        let other = 2 - axis
        let box = s.box
        let forward: Float = amount > 0 ? 1 : -1
        // What stands in the way along the next stretch: how far it reaches across, either way.
        let front = forward > 0 ? box.max[axis] : box.min[axis]
        let near = front - forward * 0.002, far = front + amount + forward * 0.01
        let lo = Swift.min(near, far), hi = Swift.max(near, far)
        var reachLow = Float.greatestFiniteMagnitude, reachHigh = -Float.greatestFiniteMagnitude
        var found = false
        func ahead(_ o0: Float, _ o1: Float) -> Bool { o1 > lo && o0 < hi }
        var x0 = box.min.x, x1 = box.max.x, z0 = box.min.z, z1 = box.max.z
        if axis == 0 { x0 = Swift.min(x0, lo); x1 = Swift.max(x1, hi) } else { z0 = Swift.min(z0, lo); z1 = Swift.max(z1, hi) }
        world.eachSolid(x0: x0, x1: x1, z0: z0, z1: z1) { o in
            guard o.max.y > box.min.y, o.min.y < box.max.y, o.max[other] > box.min[other], o.min[other] < box.max[other],
                  ahead(o.min[axis], o.max[axis]) else { return }
            reachLow = Swift.min(reachLow, o.min[other])
            reachHigh = Swift.max(reachHigh, o.max[other])
            found = true
        }
        let strip = AABB(min: float3(x0, box.min.y, z0), max: float3(x1, box.max.y, z1))
        world.eachPrism(where: { $0.overlaps(strip) }) { i in
            let p = world.prisms[i]
            guard p.y1 > box.min.y, p.y0 < box.max.y, let (a, b) = p.extent(along: other, from: lo, to: hi),
                  b > box.min[other], a < box.max[other] else { return }
            reachLow = Swift.min(reachLow, a)
            reachHigh = Swift.max(reachHigh, b)
            found = true
        }
        guard found else { return nil }
        // Past its high side, or its low side: the nearer, if it is near enough.
        let up = reachHigh - box.min[other], down = box.max[other] - reachLow
        let side: Float
        let need: Float
        if up <= down {
            side = 1
            need = up
        } else {
            side = -1
            need = down
        }
        guard need > 0, need <= Move.glance else { return nil }
        let before = s.pos
        let push = Swift.min(need + 0.002, abs(amount) + Swift.max(0, -side * lateral))
        let aside = sweep(s, axis: other, amount: side * push)
        guard abs(aside.moved) > 1e-5 else {
            s.pos = before
            return nil
        }
        let left = amount - forward * abs(aside.moved)
        return abs(left) > 1e-6 ? sweep(s, axis: axis, amount: left).moved : 0
    }

    /// Moves a soldier by their velocity through the world: across, with a step up onto anything low when on their feet
    /// and the hills' rules for slopes, then up or down. A wall that stops them is remembered for kicks and mantles.
    func travel(_ s: Soldier, rise: Float, dt: Float, stepUp: Bool) {
        let delta = float3(s.vel.x, 0, s.vel.z) * dt
        let start = s.pos
        var glanced = (x: false, z: false)
        var moved = moveHorizontal(s, delta: delta, glanced: &glanced)
        // Step up: retry the move from a raised position and keep whichever got further.
        if stepUp && length_squared(moved) + 1e-7 < length_squared(delta) {
            let flat = s.pos
            s.pos = start
            let up = sweep(s, axis: 1, amount: Move.stepHeight)
            var raisedGlanced = (x: false, z: false)
            let raisedMoved = moveHorizontal(s, delta: delta, glanced: &raisedGlanced)
            if length_squared(raisedMoved) > length_squared(moved) + 1e-6 {
                _ = sweep(s, axis: 1, amount: -up.moved)
                moved = raisedMoved
                glanced = raisedGlanced
            } else {
                s.pos = flat
            }
        }
        // Hills: a slope is walked up and a bank too steep for that is a wall, which they slide along if either
        // way along it can be walked.
        if let terrain = world.terrain, s.pos.y < terrain.height(s.pos.x, s.pos.z) {
            let wanted = s.pos
            // Up onto the ground where they have got to, unless something solid overhangs the slope there: a boulder
            // is wider at its waist than at its foot.
            func climb() -> Bool {
                let rise = terrain.height(s.pos.x, s.pos.z) - s.pos.y
                return rise <= 0 || !sweep(s, axis: 1, amount: rise).hit
            }
            if !terrain.walkable(from: start, to: wanted) || !climb() {
                s.pos = start
                moved = .zero
                glanced = (x: false, z: false)
                for axis in abs(wanted.x - start.x) > abs(wanted.z - start.z) ? [0, 2] : [2, 0] {
                    var along = start
                    along[axis] = wanted[axis]
                    guard along[axis] != start[axis], terrain.walkable(from: start, to: along) else { continue }
                    var step = float3.zero
                    step[axis] = along[axis] - start[axis]
                    var aside = (x: false, z: false)
                    let got = moveHorizontal(s, delta: step, glanced: &aside)
                    if climb() {
                        moved = got
                        glanced = aside
                        break
                    }
                    s.pos = start
                }
            }
        }
        var blocked = float3.zero
        for axis in [0, 2] where delta[axis] != 0 && abs(moved[axis]) < abs(delta[axis]) * 0.5 {
            // Stopped by the map's edge: no wall there.
            if atEdge(s, axis: axis, sign: delta[axis] > 0 ? 1 : -1) {
                s.vel[axis] = 0
                continue
            }
            // Going round an edge it only clipped: not stopped, and no wall to kick off.
            if axis == 0 ? glanced.x : glanced.z { continue }
            blocked[axis] = delta[axis] > 0 ? -1 : 1
        }
        if blocked != .zero {
            // The wall most in the way, as a level normal pointing out of it.
            let n = abs(delta.x) * abs(blocked.x) >= abs(delta.z) * abs(blocked.z) ? float3(blocked.x, 0, 0) : float3(0, 0, blocked.z)
            let approach = float3(s.vel.x, 0, s.vel.z)
            if s.motion.wallT > 0.05 || dot(approach, n) < dot(s.motion.wallApproach, n) || dot(n, s.motion.wallNormal) < 0.9 {
                s.motion.wallApproach = approach
            }
            s.motion.wallNormal = n
            s.motion.wallT = 0
            if blocked.x != 0 { s.vel.x = 0 }
            if blocked.z != 0 { s.vel.z = 0 }
        }

        // Vertical. The distance is the mean of the speeds at the start and end of the step, which is exact under
        // constant gravity: a jump peaks at the same height at any frame rate.
        let wasGround = s.onGround
        let dy = (rise + s.vel.y) * 0.5 * dt
        if s.vel.y > 0 || dy > 0 {
            let r = sweep(s, axis: 1, amount: dy)
            if r.hit {
                s.vel.y = 0
                s.motion.climbing = false
            }
            s.onGround = false
        } else {
            // On their feet, a little further down is felt for, to stay on the ground over small bumps.
            let probe = wasGround ? dy - 0.03 : dy
            let r = sweep(s, axis: 1, amount: probe)
            if r.hit {
                s.onGround = true
                s.vel.y = 0
            } else {
                if wasGround { _ = sweep(s, axis: 1, amount: dy - probe) }
                // Walking off small drops stays glued; bigger ones become falls.
                s.onGround = false
                if wasGround { s.vel.y = -0.5 }
            }
            // On a hill: down onto the ground, or walking down a slope, which falls away a little under every step.
            if let terrain = world.terrain {
                let ground = terrain.height(s.pos.x, s.pos.z)
                // Down a slope goes through the same sweep as any fall, so a low wall at the foot of one is landed on.
                let followed = wasGround && !r.hit && s.pos.y - ground < 0.35 && s.pos.y > ground + 0.001
                if followed && sweep(s, axis: 1, amount: ground - s.pos.y).hit {
                    s.onGround = true
                    s.vel.y = 0
                } else if s.pos.y <= ground + 0.001 || followed {
                    s.pos.y = ground
                    let n = terrain.normal(s.pos.x, s.pos.z)
                    if n.y < Terrain.slideBelow {
                        // Too steep to stand on: no footing to jump from, and down it they go, along its face with
                        // gravity's pull down the slope. Jumping at a bank gets nobody up it.
                        s.onGround = false
                        // (Gravity has already been added this step: what of it isn't into the face is along it.)
                        s.vel -= n * Swift.min(dot(s.vel, n), 0)
                    } else {
                        s.vel.y = 0
                        s.onGround = true
                    }
                }
            }
        }
        // Stay in the playable bounds no matter what: the floor of a map with no hills is at zero.
        let floor = world.terrain?.height(s.pos.x, s.pos.z) ?? 0
        if s.pos.y <= floor {
            s.pos.y = floor
            if s.vel.y <= 0 && world.terrain == nil {
                s.vel.y = 0
                s.onGround = true
            }
        }
    }

    // MARK: ziplines and jump towers

    /// The point of a cable nearest `p`, and how far along it that is from `a`.
    private func nearest(on z: Zipline, to p: float3) -> (point: float3, along: Float, length: Float) {
        let d = z.b - z.a
        let len = length(d)
        guard len > 1e-3 else { return (z.a, 0, 0) }
        let t = simd_clamp(dot(p - z.a, d / len), 0, len)
        return (z.a + d / len * t, t, len)
    }

    /// Catches a zipline within reach: with Use, or with Jump while in the air.
    private func grabZipline(_ s: Soldier, cmd: UserCmd, usePressed: Bool) -> Bool {
        let lines = world.ziplines
        guard !lines.isEmpty, s.motion.zipCooldown <= 0 else { return false }
        let airborneJump = !s.onGround && s.motion.jumpBuffer > 0
        guard usePressed || airborneJump else { return false }
        let hands = s.pos + float3(0, Zipline.hang, 0)
        let reach = usePressed ? Move.zipUseGrab : Move.zipGrab
        var best: (index: Int, along: Float, distance: Float)?
        for (i, z) in lines.enumerated() where world.ziplineUp(z) {
            let c = nearest(on: z, to: hands)
            guard c.length > 2, c.along > 0.6, c.along < c.length - 0.6 else { continue }
            let d = length(c.point - hands)
            if d <= reach && d < (best?.distance ?? .greatestFiniteMagnitude) { best = (i, c.along, d) }
        }
        guard let b = best else { return false }
        let z = lines[b.index]
        let dir = normalize(z.b - z.a)
        let look = float3(-sin(s.yaw), 0, -cos(s.yaw))
        let sign: Float = dot(float3(dir.x, 0, dir.z), look) >= 0 ? 1 : -1
        s.motion.zip = b.index
        s.motion.zipAlong = b.along
        s.motion.zipDir = sign
        s.motion.zipSpeed = simd_clamp(dot(s.vel, dir * sign), 3, Move.zipSpeed)
        s.motion.jumpBuffer = 0
        s.motion.climbing = false
        s.onGround = false
        s.crouch = 0
        setState(s, .zipline)
        s.pos = z.a + dir * b.along - float3(0, Zipline.hang, 0)
        s.vel = dir * sign * s.motion.zipSpeed
        return true
    }

    private func ziplineSlice(_ s: Soldier, cmd: UserCmd, dt: Float, crouchPressed: Bool) {
        guard s.motion.zip >= 0, s.motion.zip < world.ziplines.count else {
            setState(s, .air)
            return
        }
        let z = world.ziplines[s.motion.zip]
        // Its roof come down under it: nothing left to hang on to.
        guard world.ziplineUp(z) else {
            setState(s, .air)
            return
        }
        let d = z.b - z.a
        let len = length(d)
        let dir = d / len * s.motion.zipDir
        s.motion.zipSpeed = Swift.min(Move.zipSpeed, s.motion.zipSpeed + Move.zipAccel * dt)
        s.motion.zipAlong += s.motion.zipSpeed * s.motion.zipDir * dt
        let along = simd_clamp(s.motion.zipAlong, 0, len)
        s.pos = z.a + d / len * along - float3(0, Zipline.hang, 0)
        s.vel = dir * s.motion.zipSpeed
        updateCrouch(s, toward: 0, rate: 7, dt: dt)

        func letGo(hop: Float) {
            s.vel.y += hop
            s.motion.zip = -1
            s.motion.zipCooldown = 0.35
            s.motion.airT = 0
            s.motion.jumped = true
            s.motion.wallKicks = 0
            s.motion.climbUsed = false
            s.motion.lastKickNormal = .zero
            setState(s, .air)
        }
        let atEnd = s.motion.zipDir > 0 ? along >= len - 0.6 : along <= 0.6
        // Feet come down on something (a cable anchored low): standing on it.
        let ground = world.groundHeight(at: s.pos + float3(0, 0.4, 0))
        if ground > s.pos.y - 0.02 && s.vel.y <= 0.5 {
            s.pos.y = ground
            s.onGround = true
            s.vel.y = 0
            s.motion.zip = -1
            s.motion.zipCooldown = 0.35
            setState(s, .ground)
        } else if s.motion.jumpBuffer > 0 {
            s.motion.jumpBuffer = 0
            letGo(hop: Move.zipHop)
        } else if crouchPressed {
            letGo(hop: 0)
        } else if atEnd {
            letGo(hop: 3)
        }
    }

    func towerUnderfoot(_ s: Soldier) -> JumpTower? {
        guard s.onGround else { return nil }
        return world.jumpTowers.first { t in
            length(float2(s.pos.x - t.base.x, s.pos.z - t.base.z)) <= JumpTower.padRadius && abs(s.pos.y - t.base.y) < 0.8
        }
    }

    // MARK: skydiving

    private func skydiveSlice(_ s: Soldier, cmd: UserCmd, dt: Float) {
        let yawF = float3(-sin(s.yaw), 0, -cos(s.yaw))
        let yawR = float3(cos(s.yaw), 0, -sin(s.yaw))
        var horizontal = float3(s.vel.x, 0, s.vel.z)
        let rise = s.vel.y
        updateCrouch(s, toward: 0, rate: 7, dt: dt)
        if s.motion.launching {
            // Going up off a tower: thrown, with a little steering.
            s.vel.y -= Body.gravity * dt
            let target = (yawF * cmd.forward + yawR * cmd.strafe) * 4
            horizontal += (target - horizontal) * (1 - exp(-0.8 * dt))
            if s.vel.y <= 0 { s.motion.launching = false }
        } else {
            // Looking down dives, looking level glides; forward carries them, the sides steer, back brakes.
            let dive = saturate((-s.pitch - 0.3) / 0.75)
            let ahead = Swift.max(cmd.forward, 0), back = Swift.max(-cmd.forward, 0)
            let forwardSpeed = ahead * lerp(Move.glideSpeed, Move.diveForward, dive)
            let target = yawF * (forwardSpeed - back * 2) + yawR * cmd.strafe * Move.skyStrafe
            var sink = lerp(Move.freefallSink, Move.glideSink, ahead)
            sink = lerp(sink, Move.diveSink, dive)
            horizontal += (target - horizontal) * (1 - exp(-1.2 * dt))
            s.vel.y += (-sink - s.vel.y) * (1 - exp(-1.5 * dt))
        }
        s.vel.x = horizontal.x
        s.vel.z = horizontal.z
        s.onGround = false
        travel(s, rise: rise, dt: dt, stepUp: false)
        if let level = world.waterLevel(s.pos.x, s.pos.z), s.pos.y < level - 0.4 {
            setState(s, .swim)
            s.vel *= 0.25
            s.onGround = false
            return
        }
        if s.onGround {
            // A soft landing whatever the speed: no damage, no stumble, running on.
            let h = float3(s.vel.x, 0, s.vel.z)
            let speed = length(h)
            if speed > Move.sprintSpeed { s.vel = h * (Move.sprintSpeed / speed) }
            s.motion.launching = false
            s.motion.landSpeed = 0
            s.motion.landT = 0
            setState(s, .ground)
        }
    }

    // MARK: swimming

    private func waterDepth(_ s: Soldier) -> (level: Float, depth: Float)? {
        guard let level = world.waterLevel(s.pos.x, s.pos.z) else { return nil }
        let bed = world.groundHeight(at: float3(s.pos.x, Swift.min(s.pos.y, level) + 0.3, s.pos.z))
        return (level, level - bed)
    }

    private func enteringWater(_ s: Soldier) -> Bool {
        guard let w = waterDepth(s) else { return false }
        return w.depth > Move.swimDepth && s.pos.y < w.level - Move.swimFloat + 0.25
    }

    private func swimSlice(_ s: Soldier, cmd: UserCmd, dt: Float) {
        guard let w = waterDepth(s), w.depth > Move.swimDepth - 0.05 else {
            // Out of the deep: on their feet again.
            setState(s, s.onGround ? .ground : .air)
            walkSlice(s, cmd: cmd, dt: dt, crouchPressed: false)
            return
        }
        updateCrouch(s, toward: 0, rate: 7, dt: dt)
        s.motion.sprinting = false
        s.motion.sprintWind = 0
        let yawF = float3(-sin(s.yaw), 0, -cos(s.yaw))
        let yawR = float3(cos(s.yaw), 0, -sin(s.yaw))
        var wish = yawF * cmd.forward + yawR * cmd.strafe
        if length(wish) > 1 { wish = normalize(wish) }
        let wishLen = length(wish)
        let wishDir = wishLen > 1e-4 ? wish / wishLen : float3.zero

        // Climbing out: a bank or edge in front, within reach from the water.
        let facing = dot(yawF, -s.motion.wallNormal)
        if cmd.forward > 0.3 && s.motion.wallT < 0.12 && facing > 0.5, let ledge = findLedge(s, reach: Move.swimMantleReach) {
            beginMantle(s, to: ledge, forward: true)
            return
        }
        var horizontal = float3(s.vel.x, 0, s.vel.z)
        let speed = length(horizontal)
        if speed > 1e-3 {
            let drop = Swift.max(speed, 1) * 3.5 * dt
            horizontal *= Swift.max(speed - drop, 0) / speed
        }
        let stroke: Float = suitMoving(s) ? Suit.swimScale : 1
        accelerate(&horizontal, dir: wishDir, wishSpeed: wishLen * Move.swimSpeed * stroke, accel: 14 * stroke * dt)
        s.vel.x = horizontal.x
        s.vel.z = horizontal.z
        // Floating at the surface: a damped spring toward it.
        let target = w.level - Move.swimFloat
        let rise = s.vel.y
        s.vel.y += ((target - s.pos.y) * 14 - s.vel.y * 7) * dt
        s.onGround = false
        s.motion.jumpBuffer = 0
        travel(s, rise: rise, dt: dt, stepUp: true)
        s.onGround = false
    }
}
