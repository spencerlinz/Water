import Foundation
import Metal
import simd

/// `--seeker-cockpit-shots <dir>`: climbing into THE SEEKER (`MechBoardingSeeker.swift`), rendered with no window, the
/// way `--cockpit-shots` does the first mech. The same boarding twice: through the pilot's eyes (walking up, taken in
/// its talons, lifted to its face as it drops open, set down on the step, ducking in, the face coming up, looking out),
/// and from outside, in front of it and to its right. Then close on its cab: the face shut, opening, open, from the front
/// and the side; and every mark of its upgrades and each of the four ways its vines grow, shut and open. Prints how
/// near its talons bring the pilot to where they're meant to be.
enum SeekerCockpitShots {
    static func run(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let map = GameMap(id: .austin)
        let items = MapBuilder.buildGeometry(map: map, renderer: renderer)
        let game = Game(map: map)
        simRandom.state = 5
        game.setupRoyale(player: CharacterRoster.fallback, players: 30, seed: 5)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: items)
        let hud = HUD(game: game)
        hud.inputName = { InputCode.label(ControlSettings().keyboardCode($0)) }
        let frame = RenderFrame()
        guard let r = game.royale, let me = game.player, let ws = renderer.worldStream else { return }
        let world = map.world
        let waitStart = Date()
        while world.shots == nil && Date().timeIntervalSince(waitStart) < 90 { Thread.sleep(forTimeInterval: 0.05) }
        for s in game.soldiers where s.kit.aboard { game.leaveShip(s, r) }
        r.phase = .live
        for s in game.soldiers where s !== me { s.brain = nil; s.pos = float3(5000, 0, 5000) }
        for s in game.soldiers where s.npc { s.alive = false }
        me.brain = nil
        let only = ProcessInfo.processInfo.environment["SEEKER_SHOTS"] ?? ""
        let W = 1600, H = 900
        var shot = 0
        func render() {
            presenter.buildFrame(frame, dt: 1 / 60)
            renderer.ui.begin(size: float2(Float(W), Float(H)))
            if presenter.directedCamera == nil { hud.draw(renderer.ui, dt: 1 / 60, cameraYaw: frame.yaw) }
            if let cb = renderer.render(frame: frame, width: W, height: H) {
                cb.commit()
                cb.waitUntilCompleted()
            }
        }
        func settle() {
            var calm = 0
            for _ in 0..<900 {
                render()
                if ws.isSettled && ws.stats.fallbacks == 0 { calm += 1 } else { calm = 0 }
                if calm >= 4 { return }
                Thread.sleep(forTimeInterval: 0.002)
            }
        }
        func snap(_ name: String) {
            render()
            shot += 1
            let path = "\(directory)/\(String(format: "%02d", shot))_\(name).png"
            renderer.savePNG(to: path)
            print("saved \(path)")
        }
        let k = Mech.size
        // On open ground by a station: the SEEKER kneeling empty, the player in front of it, looking at it.
        let at = r.stations.first.map { $0.pos + float3(30, 0, 0) } ?? me.pos
        var m = Mech(id: 97, owner: me.id, squad: me.squad, at: at, yaw: 0, kind: .seeker)
        m.dropT = 0
        m.features = .all
        m.health = m.spec.maxHealth
        m.pos.y = game.mechGround(m.pos + float3(0, 3, 0))
        game.mechs.append(m)
        func reset() {
            me.mechID = nil
            m.pilot = nil
            m.embarkT = 0
            m.yaw = 0
            m.legYaw = 0
            m.states.kneel = 1
            me.crouch = 0
            me.onGround = true
        }
        func board(_ outside: Bool, stops: [Float]) {
            reset()
            let start = m.pos + float3(6, 0, -15)
            me.pos = float3(start.x, world.groundHeight(at: start + float3(0, 40, 0), radius: 0.2), start.z)
            me.vel = .zero
            me.onGround = true
            let look = m.pos + float3(0, 8, 0) - me.viewEye
            me.yaw = atan2(-look.x, -look.z)
            me.pitch = asin(normalize(look).y)
            presenter.lastFootEye = me.viewEye
            presenter.boardFrom = nil
            var t = 0
            while t < 40 { game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: me.yaw, pitch: me.pitch)); render(); t += 1 }
            settle()
            game.boardMech(me, m)
            var next = 0
            var u0: Float = 0
            while m.embarkT < 1 || next < stops.count {
                // Looking at its claw as it comes, then at its face, then out ahead.
                let u = m.embarkT
                let p = game.pose(of: m)
                let face = p.torso.transformPoint(float3(0, 2.0, -0.7) * k)
                let claw = p.fore[0].transformPoint(float3(0, -1.6, 0) * k)
                let eye = frame.eye
                let toward = u < 0.62 ? (u < 0.36 ? claw : face) : eye + float3(-sin(m.yaw), -0.05, -cos(m.yaw))
                let d = normalize(toward - eye)
                let yaw = atan2(-d.x, -d.z), pitch = asin(simd_clamp(d.y, -1, 1))
                if outside {
                    // In front of it and out to its right, low: the claw, the face and the pilot in view.
                    let fwd = float3(-sin(m.legYaw), 0, -cos(m.legYaw)), right = float3(cos(m.legYaw), 0, -sin(m.legYaw))
                    presenter.directedCamera = DirectedCamera(eye: m.pos + fwd * 30 + right * 18 + float3(0, 6, 0),
                                                              target: m.pos + fwd * 5 + right * 3 + float3(0, 8, 0), fov: 50)
                }
                game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: yaw, pitch: pitch))
                if next < stops.count, m.embarkT >= stops[next] || (m.embarkT >= 1 && u0 >= 1) {
                    snap((outside ? "out_" : "eye_") + String(format: "%03d", Int(stops[next] * 100)))
                    next += 1
                } else {
                    render()
                }
                u0 = m.embarkT
            }
            presenter.directedCamera = nil
        }
        // Where its talons bring the pilot, against where they're meant to be.
        m.pilot = me.id
        m.states.kneel = 1
        for u: Float in [0.0, 0.1, 0.2, 0.24, 0.3, 0.4, 0.5, 0.56, 0.6, 0.65, 0.7, 0.8, 0.9] {
            m.embarkT = u
            let p = game.pose(of: m)
            let b = game.boardingState(m, game.pose(of: m, boarding: false)).boarding
            let shoulder = p.torso.transformPoint(m.spec.shoulder)
            let ground = world.groundHeight(at: (b.feet ?? m.pos) + float3(0, 4, 0), radius: 0.3)
            let hold = p.fore[0].transformPoint(float3(0, -(Mech.seekerWrist + Mech.seekerGripDepth) * k, 0))
            let step = Game.seekerHatchFrame(p, angle: Mech.seekerHatchOpen).transformPoint(Mech.seekerStep * k)
            let brow = p.torso.transformPoint(float3(0, 2.27, -0.72) * k)
            guard b.feet != nil else {
                print(String(format: "u %.2f: in the seat, hatch %.0f°, latched %.2f", u, b.canopy * 180 / .pi, Game.seekerLatched(m)))
                continue
            }
            print(String(format: "u %.2f: shoulder %.1f m up, feet %.2f m off the ground, chest %.2f m from the talons' hold, feet %.2f m from the step, hatch %.0f°, latched %.2f, crouch %.2f, eye %.2f m under the brow's foot",
                         u, shoulder.y - m.pos.y, (b.feet?.y ?? 0) - ground,
                         b.feet.map { length($0 + float3(0, Mech.chestHeight - 0.45 * b.crouch, 0) - hold) } ?? -1,
                         b.feet.map { length($0 - step) } ?? -1, b.canopy * 180 / .pi, Game.seekerLatched(m), b.crouch,
                         brow.y - (b.eye?.y ?? 0)))
        }
        reset()
        let stops: [Float] = [0.02, 0.12, 0.21, 0.26, 0.34, 0.42, 0.5, 0.56, 0.6, 0.64, 0.68, 0.72, 0.8, 0.88, 0.95, 1.0]
        if only.isEmpty || only.contains("eye") {
            board(false, stops: stops)
            play(me, game, render, seconds: 1)
            snap("eye_seated")
            // Where the camera is in its torso's frame (the parts' units), and how far it looks up in it.
            let tp = game.pose(of: m).torso
            let local = tp.inverse.transformPoint(frame.eye) / k
            let look = normalize(tp.inverse.transformDir(float3(-sin(frame.yaw) * cos(frame.pitch), sin(frame.pitch), -cos(frame.yaw) * cos(frame.pitch))))
            print(String(format: "seated: eye (%.3f, %.3f, %.3f) in the torso, looking %.1f° up in it", local.x, local.y, local.z,
                         asin(simd_clamp(look.y, -1, 1)) * 180 / .pi))
            // Looking down, left and right from the seat.
            for (name, dy, dp): (String, Float, Float) in [("down", 0, -0.6), ("left", 0.9, -0.1), ("right", -0.9, -0.1), ("up", 0, 0.5)] {
                let yaw = m.yaw + dy, pitch = dp
                for _ in 0..<30 { game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: yaw, pitch: pitch)); render() }
                snap("eye_seated_\(name)")
            }
        }
        if only.isEmpty || only.contains("out") { board(true, stops: stops) }
        // Climbing out: Use in the seat, and the way in plays backward. Through the pilot's eyes and from outside.
        func leave(_ outside: Bool, stops: [Float]) {
            reset()
            game.boardMech(me, m)
            m.embarkT = 1
            m.states.kneel = 0
            presenter.boardFrom = nil
            for _ in 0..<60 { game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: m.yaw, pitch: -0.05)); render() }
            settle()
            var use = UserCmd(yaw: m.yaw, pitch: -0.05)
            use.use = true
            game.update(dt: 1 / 60, playerCmd: use)
            var next = 0
            while me.mechID != nil || next < stops.count {
                let u = m.embarkT
                let p = game.pose(of: m)
                let claw = p.fore[0].transformPoint(float3(0, -1.6, 0) * k)
                let eye = frame.eye
                let fwd = float3(-sin(m.yaw), 0, -cos(m.yaw))
                // Out ahead from the seat, down at the step and the ground as they come out, at the talons coming for
                // them, and back at it once down.
                let toward = u > 0.74 ? eye + fwd + float3(0, -0.1, 0) : u > 0.6 ? eye + fwd + float3(0, -0.7, 0)
                    : u > 0.27 ? eye + fwd * 0.6 + float3(0, -0.8, 0) : u > 0.02 ? claw : m.pos + float3(0, 8, 0)
                let d = normalize(toward - eye)
                let yaw = atan2(-d.x, -d.z), pitch = asin(simd_clamp(d.y, -1, 1))
                if outside {
                    let fwd = float3(-sin(m.legYaw), 0, -cos(m.legYaw)), right = float3(cos(m.legYaw), 0, -sin(m.legYaw))
                    presenter.directedCamera = DirectedCamera(eye: m.pos + fwd * 30 + right * 18 + float3(0, 6, 0),
                                                              target: m.pos + fwd * 5 + right * 3 + float3(0, 8, 0), fov: 50)
                }
                game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: yaw, pitch: pitch))
                if next < stops.count, m.embarkT <= stops[next] || me.mechID == nil {
                    snap((outside ? "leave_out_" : "leave_eye_") + String(format: "%03d", Int(stops[next] * 100)))
                    next += 1
                } else {
                    render()
                }
            }
            presenter.directedCamera = nil
            if !outside {
                play(me, game, render, seconds: 0.5)
                snap("leave_eye_down")
            }
            print(String(format: "out: %.1f m from it, %.2f m off the ground", length(float2(me.pos.x - m.pos.x, me.pos.z - m.pos.z)),
                         me.pos.y - world.groundHeight(at: me.pos + float3(0, 3, 0), radius: 0.3)))
        }
        if only.contains("leave") {
            let back: [Float] = [0.97, 0.85, 0.78, 0.72, 0.66, 0.6, 0.55, 0.45, 0.35, 0.27, 0.22, 0.12, 0.0]
            leave(false, stops: back)
            leave(true, stops: back)
        }
        // Close on its cab: shut, opening, open; from in front and from its right side.
        let fwd = float3(-sin(m.legYaw), 0, -cos(m.legYaw)), right = float3(cos(m.legYaw), 0, -sin(m.legYaw))
        func cab(_ name: String, u: Float, side: Bool = false, close: Float = 1, across: Bool = false) {
            reset()
            if u < 1 { m.pilot = me.id; me.mechID = m.id }
            m.embarkT = u
            m.states.kneel = 1
            let p = game.pose(of: m)
            let face = p.torso.transformPoint(float3(0, 2.0, -0.7) * k)
            let eye = across ? face + (right * 10 + fwd * 1.5 + float3(0, 0.5, 0)) * close
                : side ? face + (right * 9 + fwd * 4 + float3(0, 1, 0)) * close : face + (fwd * 11 + right * 2 + float3(0, 1.5, 0)) * close
            presenter.directedCamera = DirectedCamera(eye: eye, target: face, fov: 40)
            settle()
            snap(name)
        }
        if only.isEmpty || only.contains("cab") {
            for (name, u): (String, Float) in [("shut", 1), ("bolts_back", 0.285), ("opening", 0.38), ("open", 0.5), ("set_down", 0.6),
                                               ("ducking", 0.66), ("in", 0.75), ("closing", 0.84)] {
                cab("cab_\(name)", u: u)
                // Its works close, without its eyes' glow.
                Presenter.seekerEyesDark = true
                cab("cab_\(name)_close", u: u, close: 0.55)
                cab("cab_\(name)_side", u: u, side: true, close: 0.6)
                Presenter.seekerEyesDark = false
            }
        }
        // From the seat as the hatch shuts in front of them, held at each moment (`seat`, only when asked for).
        if only.contains("seat") {
            for u: Float in [0.74, 0.78, 0.82, 0.85, 0.88, 0.91, 1.0] {
                reset()
                m.pilot = me.id
                me.mechID = m.id
                m.embarkT = u
                presenter.directedCamera = nil
                me.yaw = m.yaw
                me.pitch = 0
                settle()
                snap("seat_\(Int(u * 100))")
                print(String(format: "seat u %.2f: hatch %.1f°", u, Game.seekerHatchAngle(m) * 180 / .pi))
            }
            reset()
        }
        // The pilot set down on the step and ducking in, square from the side, close.
        if only.isEmpty || only.contains("pilot") {
            Presenter.seekerEyesDark = true
            for u: Float in [0.5, 0.54, 0.58, 0.6, 0.63, 0.66, 0.69, 0.72] {
                cab("pilot_\(Int(u * 100))", u: u, close: 0.45, across: true)
            }
            Presenter.seekerEyesDark = false
        }
        // Every mark of its upgrades (the last on the tide), and each way its vines grow (by its id): shut, and open
        // with the talons reaching, for anything of it in the way of the hatch, its rams or the pilot's view.
        if only.isEmpty || only.contains("marks") {
            // (Without its eyes' glow, to see its works.)
            Presenter.seekerEyesDark = true
            defer { Presenter.seekerEyesDark = false }
            for mark in 0...4 {
                let l = Mech.Loadout.every(.seeker, at: Swift.min(mark, Mech.topMark))
                m.features = l.features
                m.marks = l.marks
                m.tide = mark == 4
                cab("mk\(mark)_shut", u: 1)
                cab("mk\(mark)_open", u: 0.5, close: 0.55)
            }
            presenter.directedCamera = nil
            let first = m
            for want in 0..<4 {
                // An id that grows the torso's `want`th way, as `addSeeker` picks it.
                guard let id = (1...400).first(where: { growth($0, "torso", 4) == want }) else { continue }
                let n = Mech(id: id, owner: me.id, squad: me.squad, at: m.pos, yaw: 0, kind: .seeker)
                n.dropT = 0
                n.features = .all
                n.health = n.spec.maxHealth
                n.pos = m.pos
                game.mechs.removeAll { $0 === m }
                game.mechs.append(n)
                m = n
                cab("v\(want)_shut", u: 1)
                cab("v\(want)_open", u: 0.5, close: 0.55)
                cab("v\(want)_open_side", u: 0.5, side: true)
                me.mechID = nil
                n.pilot = nil
                reset()
                // The view from its seat, this growth.
                game.boardMech(me, n)
                n.embarkT = 1
                n.states.kneel = 0
                presenter.directedCamera = nil
                for _ in 0..<60 { game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: n.yaw, pitch: -0.05)); render() }
                settle()
                snap("v\(want)_seated")
                game.leaveMech(me, n, ejected: false)
            }
            game.mechs.removeAll { $0 === m }
            game.mechs.append(first)
            m = first
        }
        presenter.directedCamera = nil
    }

    /// Which of its `n` growths a SEEKER of this id draws its `part` with (as `Presenter.addSeeker` picks).
    static func growth(_ id: Int, _ part: String, _ n: Int) -> Int {
        Int(UInt32(truncatingIfNeeded: (id &* 2_654_435_761) ^ (part.utf8.reduce(0) { $0 &* 31 &+ Int($1) })) % UInt32(n))
    }

    private static func play(_ me: Soldier, _ game: Game, _ render: () -> Void, seconds: Float) {
        var t: Float = 0
        while t < seconds {
            game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: me.yaw, pitch: me.pitch))
            render()
            t += 1 / 60
        }
    }
}
