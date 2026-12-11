import Foundation
import simd

/// `--move-test`: scripted input on the Proving Ground that measures every movement and checks it against what it
/// should be, then the key numbers again at 30, 60 and 144 frames a second. Windowless; exits non-zero on a failure.
enum MoveTest {
    /// One soldier driven by scripted commands at a fixed frame time.
    final class Rig {
        let game: Game
        let s: Soldier
        var dt: Float
        var time: Float = 0

        init(game: Game, dt: Float) {
            self.game = game
            s = game.player
            self.dt = dt
        }

        /// Puts them somewhere, at rest, on the ground if there is ground under them.
        func place(_ p: float3, yaw: Float, pitch: Float = 0, air: Bool = false) {
            s.pos = p
            if !air { s.pos.y = game.world.groundHeight(at: p + float3(0, 0.5, 0)) }
            s.vel = .zero
            s.yaw = yaw
            s.pitch = pitch
            s.crouch = 0
            s.motion = Motion()
            s.motion.state = air ? .air : .ground
            s.onGround = !air
            s.alive = true
            s.health = 100
            time = 0
        }

        /// Runs commands for up to `seconds`, stopping early when `until` says so. The command function gets the
        /// time since the start of this run.
        @discardableResult
        func run(_ seconds: Float, until: () -> Bool = { false }, _ cmd: (Float) -> UserCmd) -> Float {
            var t: Float = 0
            while t < seconds - 1e-5 {
                var c = cmd(t)
                if c.yaw.isNaN { c.yaw = s.yaw }
                s.yaw = c.yaw
                s.pitch = c.pitch
                game.move(s, cmd: c, dt: dt)
                t += dt
                time += dt
                if until() { break }
            }
            return t
        }

        var speed: Float { length(float2(s.vel.x, s.vel.z)) }
    }

    static func command(yaw: Float, pitch: Float = 0, forward: Float = 0, strafe: Float = 0, sprint: Bool = false,
                        crouch: Bool = false, jump: Bool = false, use: Bool = false) -> UserCmd {
        var c = UserCmd(yaw: yaw, pitch: pitch)
        c.forward = forward
        c.strafe = strafe
        c.sprint = sprint
        c.crouch = crouch
        c.jump = jump
        c.use = use
        return c
    }

    static let north: Float = 0
    static let south: Float = .pi
    static let west: Float = .pi / 2
    static let east: Float = -.pi / 2

    // MARK: measurements

    struct Sprint { var jog: Float; var sprint: Float; var timeTo95: Float }
    static func sprint(_ r: Rig) -> Sprint {
        r.place(float3(0, 0, 60), yaw: north)
        r.run(2) { _ in command(yaw: north, forward: 1) }
        let jog = r.speed
        r.place(float3(0, 0, 60), yaw: north)
        var reached: Float = -1
        r.run(2) { t in
            if reached < 0 && r.speed >= Move.sprintSpeed * 0.95 { reached = t }
            return command(yaw: north, forward: 1, sprint: true)
        }
        return Sprint(jog: jog, sprint: r.speed, timeTo95: reached)
    }

    struct Slide { var entry: Float; var peak: Float; var duration: Float; var distance: Float; var endSpeed: Float }
    /// Sprints along `yaw` from `start` until `ready` says go, then holds crouch to the end of the slide.
    static func slide(_ r: Rig, from start: float3, yaw: Float, ready: (Rig) -> Bool = { $0.time > 1.2 }) -> Slide {
        r.place(start, yaw: yaw)
        r.run(6, until: { ready(r) }) { _ in command(yaw: yaw, forward: 1, sprint: true) }
        let entry = r.speed
        let from = r.s.pos
        var peak: Float = 0
        var began = false
        let duration = r.run(8, until: {
            peak = Swift.max(peak, r.speed)
            if r.s.moveState == .slide { began = true }
            return began && r.s.moveState != .slide
        }) { _ in command(yaw: yaw, forward: 1, crouch: true) }
        let d = r.s.pos - from
        return Slide(entry: entry, peak: peak, duration: duration, distance: length(float2(d.x, d.z)), endSpeed: r.speed)
    }

    struct SlideJump { var slideSpeed: Float; var takeoff: Float; var landing: Float; var distance: Float }
    static func slideJump(_ r: Rig) -> SlideJump {
        r.place(float3(0, 0, 60), yaw: north)
        r.run(1) { _ in command(yaw: north, forward: 1, sprint: true) }
        r.run(1 / 6) { _ in command(yaw: north, forward: 1, crouch: true) }
        let slideSpeed = r.speed
        let from = r.s.pos
        r.run(r.dt * 0.5) { _ in command(yaw: north, forward: 1, crouch: true, jump: true) }
        let takeoff = r.speed
        var landing: Float = 0
        r.run(2, until: { r.s.onGround }) { _ in landing = r.speed; return command(yaw: north, forward: 1) }
        let d = r.s.pos - from
        return SlideJump(slideSpeed: slideSpeed, takeoff: takeoff, landing: landing, distance: length(float2(d.x, d.z)))
    }

    struct Chain { var landings: [Float]; var allSlid: Bool; var top: Float }
    /// Sprint, slide, then three slide-jumps landing with crouch held each time.
    static func chain(_ r: Rig) -> Chain {
        r.place(float3(0, 0, 60), yaw: north)
        r.run(1.2) { _ in command(yaw: north, forward: 1, sprint: true) }
        var top: Float = 0
        var landings: [Float] = []
        var allSlid = true
        r.run(0.1) { _ in command(yaw: north, forward: 1, crouch: true) }
        for _ in 0..<3 {
            r.run(r.dt * 1.5) { _ in command(yaw: north, forward: 1, crouch: true, jump: true) }
            r.run(2, until: { top = Swift.max(top, r.speed); return r.s.onGround }) { _ in command(yaw: north, forward: 1, crouch: true) }
            landings.append(r.speed)
            if r.s.moveState != .slide { allSlid = false }
            r.run(0.08) { _ in top = Swift.max(top, r.speed); return command(yaw: north, forward: 1, crouch: true) }
        }
        return Chain(landings: landings, allSlid: allSlid, top: top)
    }

    struct AirStrafe { var turned: Float; var speedChange: Float; var holdOnlyTurn: Float; var brakeLoss: Float }
    static func airStrafe(_ r: Rig) -> AirStrafe {
        func heading() -> Float { atan2(-r.s.vel.x, -r.s.vel.z) }
        // Strafing right while turning right at 100°/s for a second.
        r.place(float3(0, 40, 0), yaw: north, air: true)
        r.s.vel = float3(0, 0, -8)
        let h0 = heading()
        r.run(1) { t in command(yaw: north - t * 100 * .pi / 180, strafe: 1) }
        let turned = abs(wrapAngle(heading() - h0)) * 180 / .pi
        let change = r.speed - 8
        // Strafe held without turning.
        r.place(float3(0, 40, 0), yaw: north, air: true)
        r.s.vel = float3(0, 0, -8)
        r.run(1) { _ in command(yaw: north, strafe: 1) }
        let holdOnly = abs(wrapAngle(heading() - h0)) * 180 / .pi
        // Pulling back.
        r.place(float3(0, 40, 0), yaw: north, air: true)
        r.s.vel = float3(0, 0, -8)
        r.run(1) { _ in command(yaw: north, forward: -1) }
        return AirStrafe(turned: turned, speedChange: change, holdOnlyTurn: holdOnly, brakeLoss: 8 - r.speed)
    }

    struct Kick { var into: Float; var outX: Float; var outSpeed: Float; var rise: Float; var heightGain: Float; var kicks: Int; var refusedAfter: Bool; var sameWallRefused: Bool }
    static func wallKick(_ r: Rig) -> Kick {
        let c = ProvingGround.corridor
        // Sprint north-east toward the east wall of the corridor, jump, and jump again when it is touched.
        let yaw: Float = -.pi / 5
        r.place(float3(c.x1 - 2.2, 0, -18), yaw: yaw)
        r.run(1 / 3) { _ in command(yaw: yaw, forward: 1, sprint: true) }
        r.run(r.dt * 0.5) { _ in command(yaw: yaw, forward: 1, sprint: true, jump: true) }
        var into: Float = 0
        r.run(1.5, until: { r.s.motion.wallT < r.dt && !r.s.onGround }) { _ in into = r.s.vel.x; return command(yaw: yaw, forward: 1) }
        let before = r.s.pos.y
        r.run(r.dt * 0.5) { _ in command(yaw: yaw, forward: 1, jump: true) }
        let outX = r.s.vel.x, outSpeed = r.speed, rise = r.s.vel.y
        var top = r.s.pos.y
        r.run(0.4) { _ in top = Swift.max(top, r.s.pos.y); return command(yaw: yaw) }
        // High in the corridor, bouncing between its walls: three kicks, then no more.
        r.place(float3((c.x0 + c.x1) / 2, c.height - 2, -30), yaw: north, air: true)
        r.s.vel = float3(6, 0, -2)
        var refused = false
        var contacts = 0
        r.run(6, until: { r.s.pos.y < 0.5 || contacts > 4 }) { _ in
            var cmd = command(yaw: north)
            if r.s.motion.wallT < r.dt && r.s.motion.airT > 0.1 {
                contacts += 1
                cmd.jump = true
                if contacts == 4 { refused = true }
            }
            return cmd
        }
        let kicks = r.s.motion.wallKicks
        refused = refused && kicks == 3
        // Kicking the same wall twice running is refused.
        r.place(float3(c.x1 - 0.31, c.height - 2, -30), yaw: north, air: true)
        r.s.motion.airT = 1
        r.s.motion.lastKickNormal = float3(-1, 0, 0)
        r.s.vel = float3(5, 0, 0)
        r.run(r.dt * 1.5) { _ in command(yaw: north) }
        r.run(r.dt * 1.5) { _ in command(yaw: north, jump: true) }
        let sameRefused = r.s.motion.wallKicks == 0
        return Kick(into: into, outX: outX, outSpeed: outSpeed, rise: rise, heightGain: top - before, kicks: kicks, refusedAfter: refused, sameWallRefused: sameRefused)
    }

    struct Mantle { var height: Float; var standingUp: Bool; var standingClimbed: Bool; var runUp: Bool; var runClimbed: Bool; var time: Float }
    static func mantle(_ r: Rig, wall i: Int) -> Mantle {
        let h = ProvingGround.wallHeights[i]
        let x = ProvingGround.wallX(i)
        let face = ProvingGround.wallFace
        func onTop() -> Bool { r.s.onGround && abs(r.s.pos.y - h) < 0.05 }
        // Standing against it, jump with forward held.
        r.place(float3(x, 0, face + Body.halfWidth + 0.05), yaw: north)
        r.run(0.2) { _ in command(yaw: north, forward: 1) }
        var climbed = false
        r.run(3, until: { climbed = climbed || r.s.motion.climbing; return onTop() }) { t in command(yaw: north, forward: 1, jump: t < 0.02) }
        let standingUp = onTop()
        let standingClimbed = climbed
        // Sprinting at it and jumping a metre and a half out.
        r.place(float3(x, 0, face + 7), yaw: north)
        r.run(3, until: { r.s.pos.z - Body.halfWidth - face < 1.5 }) { _ in command(yaw: north, forward: 1, sprint: true) }
        climbed = false
        let t = r.run(3, until: { climbed = climbed || r.s.motion.climbing; return onTop() }) { t in command(yaw: north, forward: 1, sprint: true, jump: t < 0.02) }
        return Mantle(height: h, standingUp: standingUp, standingClimbed: standingClimbed, runUp: onTop(), runClimbed: climbed, time: t)
    }

    struct Fall { var impact: Float; var health: Float; var alive: Bool; var penaltyAfter: Float; var rolled: Bool }
    static func fall(_ r: Rig) -> Fall {
        r.place(float3(0, 60, 20), yaw: north, air: true)
        var impact: Float = 0
        r.run(5, until: { r.s.onGround }) { _ in impact = -r.s.vel.y; return command(yaw: north) }
        let penalty = r.s.motion.landPenalty
        let health = r.s.health, alive = r.s.alive
        r.place(float3(0, 60, 20), yaw: north, air: true)
        r.s.vel = float3(0, 0, -6)
        r.run(5, until: { r.s.onGround }) { _ in command(yaw: north, forward: 1, crouch: true) }
        return Fall(impact: impact, health: health, alive: alive, penaltyAfter: penalty, rolled: r.s.moveState == .slide)
    }

    struct Zip { var grabbedJump: Bool; var grabbedUse: Bool; var rideSpeed: Float; var rideHeightOK: Bool; var dismountSpeed: Float; var dismountUp: Float; var endPopped: Bool; var reverse: Bool }
    static func zipline(_ r: Rig) -> Zip {
        let z = ProvingGround.zipline
        // Jump up under it and press jump again near the top to catch it, looking along it (+z).
        r.place(float3(z.a.x, 0, 50), yaw: south)
        r.run(r.dt * 1.5) { _ in command(yaw: south, jump: true) }
        r.run(0.3) { _ in command(yaw: south) }
        r.run(r.dt * 1.5) { _ in command(yaw: south, jump: true) }
        let grabbedJump = r.s.moveState == .zipline
        r.run(1.2) { _ in command(yaw: south) }
        let speed = length(r.s.vel)
        let heightOK = abs(r.s.pos.y - (z.a.y - Zipline.hang)) < 0.01
        r.run(r.dt * 1.5) { _ in command(yaw: south, jump: true) }
        let dismount = r.speed, up = r.s.vel.y
        // With Use from the ground, looking the other way, and ridden to the end.
        r.place(float3(z.a.x, 0, 60), yaw: north)
        r.run(r.dt * 1.5) { _ in command(yaw: north, use: true) }
        let grabbedUse = r.s.moveState == .zipline
        let reverse = r.s.vel.z < 0
        r.run(5, until: { r.s.moveState != .zipline }) { _ in command(yaw: north) }
        let popped = r.s.moveState == .air && r.s.pos.z < z.a.z + 1
        return Zip(grabbedJump: grabbedJump, grabbedUse: grabbedUse, rideSpeed: speed, rideHeightOK: heightOK, dismountSpeed: dismount, dismountUp: up, endPopped: popped, reverse: reverse)
    }

    struct Tower { var apex: Float; var skydiving: Bool; var landTime: Float; var landedSoft: Bool }
    static func tower(_ r: Rig) -> Tower {
        let t = ProvingGround.tower
        r.place(t.base, yaw: north)
        r.run(r.dt * 1.5) { _ in command(yaw: north, use: true) }
        var apex = r.s.pos.y
        r.run(10, until: { !r.s.motion.launching }) { _ in apex = Swift.max(apex, r.s.pos.y); return command(yaw: north) }
        let sky = r.s.moveState == .skydive
        let time = r.run(60, until: { r.s.onGround }) { _ in command(yaw: north, forward: 1) }
        return Tower(apex: apex - t.base.y, skydiving: sky, landTime: time, landedSoft: r.s.health == 100 && r.s.moveState == .ground)
    }

    struct Sky { var glideDistance: Float; var glideTime: Float; var glideSpeed: Float; var glideSink: Float; var diveTime: Float; var diveSink: Float; var landState: MoveState }
    static func skydive(_ r: Rig) -> Sky {
        r.place(float3(0, 420, 0), yaw: north, air: true)
        r.game.beginSkydive(r.s, velocity: float3(0, 0, -15))
        var hs: Float = 0, vs: Float = 0
        let glideTime = r.run(200, until: { r.s.onGround }) { t in
            if abs(t - 30) < r.dt * 0.5 { hs = r.speed; vs = -r.s.vel.y }
            return command(yaw: north, forward: 1)
        }
        let glide = length(float2(r.s.pos.x, r.s.pos.z))
        let landState = r.s.moveState
        r.place(float3(0, 420, 0), yaw: north, air: true)
        r.game.beginSkydive(r.s, velocity: float3(0, 0, -15))
        var ds: Float = 0
        let diveTime = r.run(200, until: { r.s.onGround }) { _ in ds = Swift.max(ds, -r.s.vel.y); return command(yaw: north, pitch: -1.3, forward: 1) }
        return Sky(glideDistance: glide, glideTime: glideTime, glideSpeed: hs, glideSink: vs, diveTime: diveTime, diveSink: ds, landState: landState)
    }

    struct Swim { var entered: Bool; var speed: Float; var noSlide: Bool; var eyeAbove: Bool; var climbedOut: Bool; var outTime: Float }
    static func swim(_ r: Rig) -> Swim {
        let p = ProvingGround.pool
        r.place(float3(-20, 1.2, 72), yaw: north, air: true)
        r.run(0.5) { _ in command(yaw: east) }
        let entered = r.s.moveState == .swim
        r.run(2) { _ in command(yaw: east, forward: 1, sprint: true) }
        let speed = r.speed
        r.run(0.3) { _ in command(yaw: east, forward: 1, sprint: true, crouch: true) }
        let noSlide = r.s.moveState == .swim && r.speed < Move.swimSpeed + 0.2
        let eyeAbove = r.s.eye.y > p.level + 0.1
        // Swim north to the rim and climb out onto it.
        r.place(float3(-20, 1.2, 66), yaw: north, air: true)
        r.run(0.5) { _ in command(yaw: north) }
        let t = r.run(8, until: { r.s.onGround && r.s.pos.y > p.rim - 0.05 }) { _ in command(yaw: north, forward: 1) }
        return Swim(entered: entered, speed: speed, noSlide: noSlide, eyeAbove: eyeAbove, climbedOut: r.s.onGround && r.s.pos.y > p.rim - 0.05, outTime: t)
    }

    static func stairs(_ r: Rig) -> Float {
        r.place(float3(-20, 0, 87), yaw: north)
        r.run(4, until: { r.s.pos.z < 80.6 }) { _ in command(yaw: north, forward: 1) }
        return r.s.pos.y
    }

    static func jumpApex(_ r: Rig) -> Float {
        r.place(float3(0, 0, 60), yaw: north)
        var top: Float = 0
        r.run(r.dt * 1.5) { _ in command(yaw: north, jump: true) }
        r.run(2, until: { r.s.onGround }) { _ in top = Swift.max(top, r.s.pos.y); return command(yaw: north) }
        return top
    }

    // MARK: the run

    static func run() -> Bool {
        let map = GameMap(id: .proving)
        let game = Game(map: map)
        game.setupTeams(player: CharacterRoster.fallback, name: "Tester")
        for s in game.soldiers where !s.isPlayer {
            s.brain = nil
            s.pos = float3(0, -50, 0)
        }
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name)  \(detail)")
            if !ok { failures += 1 }
        }
        func f(_ v: Float, _ d: Int = 2) -> String { String(format: "%.\(d)f", v) }
        let r = Rig(game: game, dt: 1 / 60)

        print("== Movement on the Proving Ground, 60 frames a second ==")
        let sp = sprint(r)
        check("jog speed", abs(sp.jog - Move.jogSpeed) < 0.1, "\(f(sp.jog)) m/s")
        check("sprint top speed", abs(sp.sprint - Move.sprintSpeed) < 0.1, "\(f(sp.sprint)) m/s, 95% in \(f(sp.timeTo95)) s")
        // Holding the trigger at a sprint drops to a jog; letting go sprints again.
        r.place(float3(0, 0, 60), yaw: north)
        r.run(2) { _ in command(yaw: north, forward: 1, sprint: true) }
        var stillSprinting = false
        r.run(1.5) { t in
            if t > 0.05 && r.s.motion.sprinting { stillSprinting = true }
            var c = command(yaw: north, forward: 1, sprint: true)
            c.fire = true
            return c
        }
        let firing = r.speed
        check("firing at a sprint drops to a jog", !stillSprinting && abs(firing - Move.jogSpeed) < 0.15, "\(f(firing)) m/s")
        r.run(2) { _ in command(yaw: north, forward: 1, sprint: true) }
        check("and letting go sprints again", abs(r.speed - Move.sprintSpeed) < 0.1, "\(f(r.speed)) m/s")
        // A sprint takes a moment to get into, and none at all down the sights or while the gun cycles between shots
        // (held, toggled or automatic: they all come here as the sprint asked for).
        r.place(float3(0, 0, 60), yaw: north)
        var startedAt: Float = -1
        r.run(1) { t in
            if startedAt < 0 && r.s.motion.sprinting { startedAt = t }
            return command(yaw: north, forward: 1, sprint: true)
        }
        check("a sprint takes a moment to get into", startedAt >= Move.sprintWindUp - r.dt * 1.5 && startedAt < Move.sprintWindUp + r.dt * 2, "\(f(startedAt)) s")
        r.s.scoped = true
        r.s.adsT = 1
        var sprintedAiming = false
        r.run(1.5) { t in
            // (Read before each step: from the second on, it is what the steps so far left.)
            if t > 0 && r.s.motion.sprinting { sprintedAiming = true }
            return command(yaw: north, forward: 1, sprint: true)
        }
        check("no sprint down the sights: it drops to the sights' walk", !sprintedAiming && r.speed < Move.jogSpeed, "\(f(r.speed)) m/s")
        r.s.scoped = false
        r.s.adsT = 0
        r.s.cooldown = 1.2
        var sprintedCycling = false
        r.run(1) { t in
            if t > 0 && r.s.motion.sprinting { sprintedCycling = true }
            return command(yaw: north, forward: 1, sprint: true)
        }
        check("nor while the gun cycles between shots (a sniper's bolt)", !sprintedCycling)
        r.s.cooldown = 0
        var resumedAt: Float = -1
        r.run(1) { t in
            if resumedAt < 0 && r.s.motion.sprinting { resumedAt = t }
            return command(yaw: north, forward: 1, sprint: true)
        }
        check("and after it, the wind-up again", resumedAt >= Move.sprintWindUp - r.dt * 1.5, "\(f(resumedAt)) s")

        let flat = slide(r, from: float3(0, 0, 60), yaw: north)
        check("slide boost on flat", flat.peak > 9.4 && flat.peak < 10.3, "entry \(f(flat.entry)), peak \(f(flat.peak)) m/s")
        check("flat slide lasts about a second", flat.duration > 0.9 && flat.duration < 1.4, "\(f(flat.duration)) s, \(f(flat.distance)) m, ends at \(f(flat.endSpeed)) m/s")
        let s20 = slide(r, from: float3(95, 0, -21), yaw: west, ready: { (q: Rig) -> Bool in q.s.pos.x < 80 })
        let s30 = slide(r, from: float3(95, 0, 21), yaw: west, ready: { (q: Rig) -> Bool in q.s.pos.x < 66 })
        check("downhill slide (20°) gains speed", s20.peak > flat.peak + 3 && s20.peak <= Move.slideMaxSpeed + 0.01, "peak \(f(s20.peak)) m/s, \(f(s20.distance)) m in \(f(s20.duration)) s")
        check("downhill slide (30°) gains more, capped", s30.peak > s20.peak - 0.01 && s30.peak <= Move.slideMaxSpeed + 0.01, "peak \(f(s30.peak)) m/s, \(f(s30.distance)) m in \(f(s30.duration)) s")
        let up = slide(r, from: float3(20, 0, -21), yaw: east, ready: { (q: Rig) -> Bool in q.s.pos.x > 39 })
        check("uphill slide bleeds off fast", up.distance < flat.distance * 0.75, "\(f(up.distance)) m in \(f(up.duration)) s vs \(f(flat.distance)) m on flat")
        // A second slide straight after the first gets no boost.
        r.place(float3(0, 0, 60), yaw: north)
        r.run(1.2) { _ in command(yaw: north, forward: 1, sprint: true) }
        r.run(0.3) { _ in command(yaw: north, forward: 1, crouch: true) }
        r.run(0.4) { _ in command(yaw: north, forward: 1, sprint: true) }
        let again = r.speed
        r.run(r.dt * 1.5) { _ in command(yaw: north, forward: 1, crouch: true) }
        check("slide boost has a cooldown", r.speed <= again + 0.05 && r.s.moveState == .slide, "\(f(again)) -> \(f(r.speed)) m/s")

        let sj = slideJump(r)
        check("slide-jump keeps the slide's speed", sj.takeoff >= sj.slideSpeed * 0.98 && sj.landing >= sj.slideSpeed * 0.97, "slide \(f(sj.slideSpeed)), takeoff \(f(sj.takeoff)), landing \(f(sj.landing)) m/s, \(f(sj.distance)) m")
        let ch = chain(r)
        check("bunny-slide chain lands in a slide each time", ch.allSlid, ch.landings.map { f($0) }.joined(separator: ", ") + " m/s at each landing")
        check("bunny-slide chain stays under 11 m/s on flat", ch.top < 11, "top \(f(ch.top)) m/s")

        let air = airStrafe(r)
        check("air strafe curves the path", air.turned > 45, "\(f(air.turned, 0))° in 1 s")
        check("air strafe gains little speed", air.speedChange < 0.3, "\(f(air.speedChange)) m/s")
        check("strafe alone barely turns", air.holdOnlyTurn < 15, "\(f(air.holdOnlyTurn, 1))°")
        check("no hard air braking", air.brakeLoss < 4.5 && air.brakeLoss > 0.5, "\(f(air.brakeLoss)) m/s lost in 1 s")

        let k = wallKick(r)
        check("wall kick reverses away from the wall", k.into > 3 && k.outX < -3, "into \(f(k.into)) m/s, out \(f(k.outX)) m/s (\(f(k.outSpeed)) m/s level)")
        check("wall kick gains height", k.rise >= Move.wallKickUp - Body.gravity * r.dt - 0.01 && k.heightGain > 0.6, "up \(f(k.rise)) m/s, +\(f(k.heightGain)) m")
        check("three kicks a jump, then no more", k.kicks == 3 && k.refusedAfter, "\(k.kicks) kicks")
        check("the same wall can't be kicked twice running", k.sameWallRefused)

        print("   wall    standing jump        sprint jump          time")
        var mantles: [Mantle] = []
        for i in ProvingGround.wallHeights.indices {
            let m = mantle(r, wall: i)
            mantles.append(m)
            func how(_ up: Bool, _ climbed: Bool) -> String { up ? (climbed ? "climb + mantle" : "mantle") : "can't" }
            print(String(format: "   %.1f m   ", m.height) + how(m.standingUp, m.standingClimbed).padding(toLength: 21, withPad: " ", startingAt: 0)
                  + how(m.runUp, m.runClimbed).padding(toLength: 21, withPad: " ", startingAt: 0) + (m.runUp ? String(format: "%.2f s", m.time) : "-"))
        }
        check("1.0, 1.6 and 2.0 m walls mantle from a standing jump, no climb", mantles[0...2].allSatisfy { $0.standingUp && !$0.standingClimbed })
        check("2.6 m needs a wall climb", mantles[3].standingUp && mantles[3].standingClimbed)
        check("3.2 m: wall climb then mantle", mantles[4].runUp && mantles[4].runClimbed)
        check("4.0 m is out of reach", !mantles[5].runUp && !mantles[5].standingUp)

        let fl = fall(r)
        check("no fall damage from 60 m", fl.health == 100 && fl.alive, "hit the ground at \(f(fl.impact)) m/s")
        check("a hard landing slows the feet a moment", fl.penaltyAfter > 0, "\(f(fl.penaltyAfter)) s")
        check("crouch held rolls a hard landing into a slide", fl.rolled)

        let z = zipline(r)
        check("zipline caught with Jump in the air", z.grabbedJump)
        check("zipline rides at speed, hanging under it", abs(z.rideSpeed - Move.zipSpeed) < 0.1 && z.rideHeightOK, "\(f(z.rideSpeed)) m/s")
        check("zipline jump-off keeps momentum and hops", z.dismountSpeed > Move.zipSpeed - 0.2 && z.dismountUp > 3, "\(f(z.dismountSpeed)) m/s level, \(f(z.dismountUp)) m/s up")
        check("zipline caught with Use, rides the way they look, pops off the end", z.grabbedUse && z.reverse && z.endPopped)

        let tw = tower(r)
        check("jump tower apex", abs(tw.apex - ProvingGround.tower.launchHeight) < ProvingGround.tower.launchHeight * 0.03, "\(f(tw.apex, 1)) m")
        check("jump tower: skydive, soft landing", tw.skydiving && tw.landedSoft, "landed after \(f(tw.landTime, 1)) s")

        let sky = skydive(r)
        check("skydive glide from 420 m reaches 1.2 km", sky.glideDistance > 1150, "\(f(sky.glideDistance, 0)) m in \(f(sky.glideTime, 1)) s (\(f(sky.glideSpeed, 1)) m/s level, \(f(sky.glideSink, 1)) m/s down)")
        check("skydive dive is fast", sky.diveTime < 16 && sky.diveSink > 35, "\(f(sky.diveTime, 1)) s to the ground, \(f(sky.diveSink, 1)) m/s down")
        check("skydive lands on its feet", sky.landState == .ground)

        let sw = swim(r)
        check("deep water is swum", sw.entered)
        check("swim speed, no sprint or slide", abs(sw.speed - Move.swimSpeed) < 0.15 && sw.noSlide, "\(f(sw.speed)) m/s")
        check("head above the water", sw.eyeAbove)
        check("climbs out over the pool's rim", sw.climbedOut, "in \(f(sw.outTime)) s")

        let stair = stairs(r)
        check("walks up 0.4 m steps", abs(stair - ProvingGround.pool.rim) < 0.02, "feet at \(f(stair)) m")
        let apex = jumpApex(r)
        check("a jump lifts the feet a metre", abs(apex - Body.jumpHeight) < 0.02, "\(f(apex, 3)) m")

        // MARK: the edge of the map
        print("== The edge of a match map ==")
        // On open ground here, an edge laid ten metres north: run and jump at it, and along it.
        let course = game.world.keepIn
        game.world.keepIn = AABB(min: float3(-30, 0, 50), max: float3(30, 0, 90))
        r.place(float3(0, 0, 60), yaw: north)
        var furthest: Float = 100, mantled = false, kicked = false, touched = false
        // Run up to it, then jump at it again and again, holding forward.
        r.run(4) { t in
            furthest = Swift.min(furthest, r.s.pos.z - Body.halfWidth)
            if r.s.motion.state == .mantle { mantled = true }
            if r.s.motion.wallKicks > 0 { kicked = true }
            if r.s.motion.wallT < 0.2 { touched = true }
            return command(yaw: north, forward: 1, sprint: t < 2, jump: t > 2 && Int(t * 4) % 2 == 0)
        }
        check("the edge stops a soldier running and jumping at it", furthest >= 50 - 0.01 && furthest < 50.05,
              "got to \(f(furthest)) m (edge at 50)")
        check("it is no wall to kick off, climb or pull up over", !mantled && !kicked && !touched)
        let alongStart = r.s.pos.x
        r.run(1) { _ in command(yaw: north, forward: 1, strafe: 1) }
        check("they slide along it", r.s.pos.x - alongStart > 3, "\(f(r.s.pos.x - alongStart)) m")
        game.world.keepIn = course

        // Every match map: everywhere fought over is inside its edge, and the roof by Saltline's east wall leads nowhere.
        for id in MapID.allCases where !id.isRoyale {
            let m = GameMap(id: id)
            guard let edge = m.world.keepIn else {
                check("\(id.title) has an edge", false)
                continue
            }
            var spots: [(String, float3)] = m.attackerSpawns.map { ("attacker spawn", $0) } + m.defenderSpawns.map { ("defender spawn", $0) }
            for h in m.holdA + m.holdB { spots.append(("hold spot", h.position)) }
            for lane in m.lanes { spots += lane.map { ("lane", $0) } }
            for v in m.vantages { spots.append((v.name, v.at)) }
            for a in m.areas { spots.append((a.name, a.box.center)) }
            for (name, b) in [("A site", m.siteA), ("B site", m.siteB), ("attacker buy", m.attackerBuy), ("defender buy", m.defenderBuy)] where b.size.x > 0 {
                spots.append((name, b.center))
            }
            let hw = Body.halfWidth
            let outside = spots.filter { _, p in
                p.x - hw < edge.min.x - 0.01 || p.x + hw > edge.max.x + 0.01 || p.z - hw < edge.min.z - 0.01 || p.z + hw > edge.max.z + 0.01
            }
            check("\(id.title): everywhere fought over is inside its edge", outside.isEmpty,
                  outside.prefix(3).map { "\($0.0) (\(f($0.1.x, 1)), \(f($0.1.z, 1)))" }.joined(separator: ", "))
        }
        do {
            let m = GameMap(id: .saltline)
            let g = Game(map: m)
            g.setupTeams(player: CharacterRoster.fallback, name: "Tester")
            for s in g.soldiers where !s.isPlayer {
                s.brain = nil
                s.pos = float3(0, -50, 0)
            }
            let rr = Rig(game: g, dt: 1 / 60)
            // On the roof of the block against the east wall, which is higher still: run, jump and climb at it.
            rr.place(float3(47, 20, 10), yaw: -.pi / 2)
            let roof = rr.s.pos.y
            var east: Float = -100
            rr.run(5) { t in
                east = Swift.max(east, rr.s.pos.x + Body.halfWidth)
                return command(yaw: -.pi / 2, forward: 1, sprint: true, jump: Int(t * 4) % 2 == 0)
            }
            check("climbing Saltline's east roof leads off nowhere", east <= m.world.keepIn!.max.x + 0.01, "roof at \(f(roof)) m, furthest east \(f(east)) m")
        }

        // MARK: what is heard
        let over = SoundReport.walkingOver()
        func count(_ l: [(Double, GameSound)], _ is_: (GameSound) -> Bool) -> Int { l.filter { is_($0.1) }.count }
        func landing(_ e: GameSound) -> Bool { if case .move = e { return true } else { return false } }
        let on = Set(over.now.compactMap { e -> Footing? in if case let .step(_, on, _) = e.1 { return on } else { return nil } })
        check("walking over low things and stairs is heard as footsteps, on what they are: no landings, no climbs",
              count(over.now, landing) == 0 && count(over.now) { !landing($0) } > 8 && on == Set(Footing.allCases),
              "\(count(over.now) { !landing($0) }) steps, \(count(over.now, landing)) landings and climbs, on \(on.map { "\($0)" }.sorted().joined(separator: ", ")) (it was \(count(over.was) { !landing($0) }) and \(count(over.was, landing)))")

        // MARK: frame rates
        print("== The same at 30, 60 and 144 frames a second ==")
        var rows: [(String, [Float])] = []
        for dt: Float in [1.0 / 30, 1.0 / 60, 1.0 / 144] {
            let q = Rig(game: game, dt: dt)
            let sp = sprint(q)
            let sl = slide(q, from: float3(0, 0, 60), yaw: north)
            let down = slide(q, from: float3(95, 0, -21), yaw: west, ready: { (q: Rig) -> Bool in q.s.pos.x < 80 })
            let sj = slideJump(q), ap = jumpApex(q), kk = wallKick(q), mt = mantle(q, wall: 4), zz = zipline(q), sk = skydive(q)
            let values: [(String, Float)] = [
                ("sprint m/s", sp.sprint), ("slide peak m/s", sl.peak), ("slide time s", sl.duration), ("slide distance m", sl.distance),
                ("20° slide peak m/s", down.peak), ("slide-jump distance m", sj.distance), ("jump apex m", ap),
                ("wall kick out m/s", kk.outSpeed), ("3.2 m climb time s", mt.time), ("zipline m/s", zz.rideSpeed),
                ("glide distance m", sk.glideDistance), ("glide time s", sk.glideTime),
            ]
            for (i, v) in values.enumerated() {
                if rows.count <= i { rows.append((v.0, [])) }
                rows[i].1.append(v.1)
            }
        }
        print("   " + "measure".padding(toLength: 24, withPad: " ", startingAt: 0) + "   1/30     1/60    1/144   spread")
        for (name, v) in rows {
            let mid = v[1]
            let spread = (v.max()! - v.min()!) / Swift.max(abs(mid), 1e-3) * 100
            print("   " + name.padding(toLength: 24, withPad: " ", startingAt: 0) + String(format: "%7.2f  %7.2f  %7.2f   %4.1f%%", v[0], v[1], v[2], spread))
            // Times measured in whole frames can only agree to within a frame at 30 a second.
            let allowed: Float = name.hasSuffix(" s") ? Swift.max(3, 100 / 30 / Swift.max(mid, 0.1) * 1.05) : 3
            check("\(name) agrees across frame rates", spread <= allowed, String(format: "%.1f%%", spread))
        }

        print(failures == 0 ? "ALL MOVEMENT CHECKS PASSED" : "\(failures) MOVEMENT CHECK(S) FAILED")
        return failures == 0
    }
}
