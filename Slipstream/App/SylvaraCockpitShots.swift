import Foundation
import Metal
import simd

/// `--sylvara-cockpit-shots <dir>`: climbing into SYLVARA (`MechBoardingSylvara.swift`), rendered with no window. The
/// same boarding twice: once through the pilot's eyes (walking up, onto its palm, lifted to its chest, across its deck
/// and in, the beak shutting, looking out), once from outside, in front of it and to its left. Then seated, through
/// its scope from the seat, from beside it at the moments that matter, and every mark of its upgrades shut and open.
/// Climbing out too, the way in played backward: through the pilot's eyes and from outside.
/// Prints how near its hand comes to where it is meant to be, for checking the reach.
enum SylvaraCockpitShots {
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
        // On open ground by a station, the flattest and clearest near one: SYLVARA kneeling empty, the player in front
        // of it and to its left.
        var at = me.pos
        var best = Float.greatestFiniteMagnitude
        for st in r.stations.prefix(8) {
            for off in [float3(30, 0, 0), float3(-30, 0, 0), float3(0, 0, 30), float3(0, 0, -30), float3(35, 0, 35), float3(-35, 0, -35)] {
                let c = st.pos + off
                let g0 = world.groundHeight(at: c + float3(0, 40, 0), radius: 0.3)
                var score: Float = 0
                for i in 0..<12 {
                    let a = Float(i) / 12 * 2 * .pi
                    for d: Float in [5, 10, 16] {
                        let q = c + float3(cos(a) * d, 0, sin(a) * d)
                        score = Swift.max(score, abs(world.groundHeight(at: q + float3(0, 40, 0), radius: 0.3) - g0))
                    }
                    let far = c + float3(cos(a) * 20, 0, sin(a) * 20)
                    if !world.lineOfSight(float3(c.x, g0 + 2, c.z), float3(far.x, g0 + 2, far.z)) { score += 1 }
                }
                if score < best { best = score; at = float3(c.x, g0, c.z) }
            }
        }
        print(String(format: "shots at %.0f, %.0f (unevenness and blocked ways %.2f)", at.x, at.z, best))
        let m = Mech(id: 97, owner: me.id, squad: me.squad, at: at, yaw: 0, kind: .sylvara)
        m.dropT = 0
        m.health = m.spec.maxHealth
        m.pos.y = game.mechGround(m.pos + float3(0, 3, 0))
        game.mechs.append(m)
        let fwd = float3(0, 0, -1), right = float3(1, 0, 0)
        func reset() {
            me.mechID = nil
            m.pilot = nil
            m.embarkT = 0
            m.yaw = 0
            m.legYaw = 0
            m.states.kneel = 1
        }

        // Where its hand comes down and goes up, against where it's meant to be.
        m.pilot = me.id
        m.states.kneel = 1
        for u: Float in [0.0, 0.2, 0.25, 0.4, 0.6, 0.66, 0.8] {
            m.embarkT = u
            let p0 = game.pose(of: m, boarding: false)
            let s = game.sylvaraBoardingState(m, p0, from: nil)
            let p = s.pose
            let ground = world.groundHeight(at: s.arm.hand.translation + float3(0, 4, 0), radius: 0.3)
            let palm = s.arm.hand.transformPoint(Mech.sylvaraStand * k)
            let wristFromElbow = length(s.arm.hand.translation - s.arm.fore.transformPoint((Mech.sylvaraWrist - Mech.sylvaraElbow) * k))
            let elbowGap = length(s.arm.fore.translation - p.armL.transformPoint(Mech.sylvaraElbow * k))
            let muzzle = p.armR.transformPoint(Mech.sylvaraMuzzle)
            let muzzleGround = world.groundHeight(at: muzzle + float3(0, 4, 0), radius: 0.3)
            let tread = Game.sylvaraDeckFrame(p, angle: Mech.sylvaraDeckOpen).transformPoint(Mech.sylvaraTread * k)
            print(String(format: "u %.2f: shoulder L %.2f m up, palm %.2f m off the ground (%.2f below the open tread), wrist %.3f m off its forearm, elbow %.3f m off its upper arm, muzzle %.2f m up, seat %.2f m up, feet %@",
                         u, p.armL.translation.y - m.pos.y, palm.y - ground, tread.y - palm.y, wristFromElbow, elbowGap, muzzle.y - muzzleGround,
                         p.torso.transformPoint(m.spec.cockpit).y - m.pos.y, s.boarding.feet.map { String(format: "%.2f m up", $0.y - m.pos.y) } ?? "-"))
        }
        reset()

        /// The camera for a pass from outside, from the way its hull faces once it has turned to the pilot (forward and
        /// right) and where its hand comes down.
        typealias Camera = (_ fwd: float3, _ right: float3, _ hand: float3) -> DirectedCamera
        func board(_ camera: Camera?, tag: String, stops: [Float]) {
            reset()
            let start = m.pos + fwd * 13 - right * 6
            me.pos = float3(start.x, world.groundHeight(at: start + float3(0, 40, 0), radius: 0.2), start.z)
            me.vel = .zero
            me.onGround = true
            let look = m.pos + float3(0, 4, 0) - me.viewEye
            me.yaw = atan2(-look.x, -look.z)
            me.pitch = asin(normalize(look).y)
            presenter.lastFootEye = me.viewEye
            presenter.boardFrom = nil
            var t = 0
            while t < 40 { game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: me.yaw, pitch: me.pitch)); render(); t += 1 }
            settle()
            game.boardMech(me, m)
            let hullFwd = float3(-sin(m.yaw), 0, -cos(m.yaw)), hullRight = float3(cos(m.yaw), 0, -sin(m.yaw))
            m.embarkT = 0.22
            let handSpot = game.sylvaraBoardingState(m, game.pose(of: m, boarding: false), from: nil).arm.hand.translation
            m.embarkT = 0
            let outside = camera?(hullFwd, hullRight, handSpot)
            var next = 0
            var done = false
            while !done {
                // Looking at its hand as it comes down, at their feet on the palm, up at the cab, then out ahead.
                let u = m.embarkT
                let p = game.pose(of: m)
                let s = game.sylvaraBoardingState(m, game.pose(of: m, boarding: false), from: nil)
                let eye = frame.eye
                let toward: float3
                if u < 0.3 { toward = s.arm.hand.translation + float3(0, 0.6, 0) }
                else if u < 0.45 { toward = p.torso.transformPoint(float3(0, 0.75, -0.3) * k) }
                else if u < 0.6 { toward = p.torso.transformPoint(float3(0, 0.5, -0.4) * k) }
                else if u < 0.72 { toward = p.torso.transformPoint(float3(0, 0.75, 0) * k) }
                else { toward = eye + float3(-sin(m.yaw), -0.05, -cos(m.yaw)) }
                let d = normalize(toward - eye)
                let yaw = atan2(-d.x, -d.z), pitch = asin(simd_clamp(d.y, -1, 1))
                presenter.directedCamera = outside
                game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: yaw, pitch: pitch))
                if next < stops.count, m.embarkT >= stops[next] {
                    snap(tag + String(format: "%03d", Int(stops[next] * 100)))
                    next += 1
                } else {
                    render()
                }
                done = m.embarkT >= 1 && next >= stops.count
            }
            presenter.directedCamera = nil
        }
        /// Climbing out from the seat (`Game.startLeaving`): Use, and the way in played backward, snapped as `embarkT` runs
        /// down past each stop, then once they stand; through their eyes (looking down at the deck, the palm, the ground
        /// they come down to, then back up at it) or from `camera`.
        func leave(_ camera: DirectedCamera?, tag: String, stops: [Float]) {
            var use = UserCmd(yaw: me.yaw, pitch: 0)
            use.use = true
            game.update(dt: 1 / 60, playerCmd: use)
            var next = 0
            var t = 0
            while me.mechID != nil && t < 600 {
                let u = m.embarkT
                let p = game.pose(of: m)
                let s = game.sylvaraBoardingState(m, game.pose(of: m, boarding: false), from: nil)
                let eye = frame.eye
                let toward: float3
                if u > 0.72 { toward = p.torso.transformPoint(float3(-0.2, 0.3, -0.7) * k) }
                else if u > 0.3 { toward = s.arm.hand.translation + float3(0, -0.5, 0) }
                else { toward = (s.boarding.feet ?? eye) + float3(-sin(m.yaw), 0, -cos(m.yaw)) * 4 }
                let d = normalize(toward - eye)
                presenter.directedCamera = camera
                game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: atan2(-d.x, -d.z), pitch: asin(simd_clamp(d.y, -1, 1))))
                if next < stops.count, m.embarkT <= stops[next] {
                    snap(tag + String(format: "%03d", Int(stops[next] * 100)))
                    next += 1
                } else {
                    render()
                }
                t += 1
            }
            let back = normalize(m.pos + float3(0, 6, 0) - me.viewEye)
            play(me, game, render, seconds: 0.4, cmd: UserCmd(yaw: atan2(-back.x, -back.z), pitch: asin(simd_clamp(back.y, -1, 1))))
            snap(tag + "stood")
            presenter.directedCamera = nil
            print(String(format: "\(tag)stood %.2f m from it, %.2f m off the ground", length(float2(me.pos.x - m.pos.x, me.pos.z - m.pos.z)),
                         me.pos.y - world.groundHeight(at: me.pos + float3(0, 3, 0), radius: 0.3)))
        }
        let outStops: [Float] = [0.92, 0.84, 0.76, 0.7, 0.64, 0.56, 0.44, 0.32, 0.24, 0.2, 0.1, 0.02]
        let stops: [Float] = [0.02, 0.1, 0.18, 0.23, 0.28, 0.36, 0.44, 0.52, 0.58, 0.63, 0.7, 0.75, 0.82, 0.9, 1.0]
        board(nil, tag: "eye_", stops: stops)
        play(me, game, render, seconds: 1, cmd: UserCmd(yaw: 0, pitch: 0))
        snap("eye_seated")
        play(me, game, render, seconds: 0.5, cmd: UserCmd(yaw: 0, pitch: -0.25))
        snap("eye_seated_glance")
        play(me, game, render, seconds: 0.5, cmd: UserCmd(yaw: 0, pitch: -0.5))
        snap("eye_seated_down")
        play(me, game, render, seconds: 0.5, cmd: UserCmd(yaw: 0.9, pitch: 0))
        snap("eye_seated_left")
        play(me, game, render, seconds: 0.5, cmd: UserCmd(yaw: -0.9, pitch: 0))
        snap("eye_seated_right")
        // Its scope, from the seat: four times closer, from its eyepiece.
        var scope = UserCmd(yaw: 0, pitch: -0.05)
        scope.scopeToggle = true
        play(me, game, render, seconds: 1 / 60, cmd: scope)
        play(me, game, render, seconds: 1, cmd: UserCmd(yaw: 0, pitch: -0.05))
        snap("eye_scoped")
        play(me, game, render, seconds: 1 / 60, cmd: scope)
        play(me, game, render, seconds: 0.5, cmd: UserCmd(yaw: 0, pitch: 0))
        snap("eye_unscoped")
        leave(nil, tag: "eyeout_", stops: outStops)
        // From outside: in front and to its left, where its hand comes down; then from its left side.
        let up = float3(0, 1, 0)
        board({ f, r, _ in DirectedCamera(eye: m.pos + f * 13 - r * 9 + up * 3.5, target: m.pos + f * 3 - r * 2 + up * 3.8, fov: 55) },
              tag: "out_", stops: stops)
        do {
            let f = float3(-sin(m.yaw), 0, -cos(m.yaw)), r = float3(cos(m.yaw), 0, -sin(m.yaw))
            leave(DirectedCamera(eye: m.pos + f * 13 - r * 9 + up * 3.5, target: m.pos + f * 3 - r * 2 + up * 3.8, fov: 55), tag: "leave_", stops: outStops)
        }
        board({ f, r, _ in DirectedCamera(eye: m.pos - r * 15 + f * 3 + up * 4, target: m.pos + f * 2 + up * 4, fov: 55) },
              tag: "side_", stops: [0.1, 0.18, 0.23, 0.3, 0.44, 0.58, 0.63, 0.7, 0.8, 0.9])
        // Close on its hand as it takes the pilot on, from the side.
        board({ f, r, h in DirectedCamera(eye: h + r * 4.5 + f * 3 + up * 2.2, target: h + up * 0.8, fov: 55) },
              tag: "hand_", stops: [0.1, 0.16, 0.2, 0.23, 0.26, 0.3, 0.34])
        // Close on the cab: the beak open, the pilot stepping across.
        board({ f, r, _ in DirectedCamera(eye: m.pos + f * 8 - r * 3.5 + up * 6.5, target: m.pos + f * 1.2 + up * 4.6, fov: 45) },
              tag: "cab_", stops: [0.36, 0.44, 0.52, 0.58, 0.62, 0.65, 0.7, 0.76, 0.82, 0.86, 0.9, 0.95])
        // Every mark of its upgrades (the last on the tide): shut, and open with its hand up at the deck. For anything an
        // upgrade hangs on it running into the leaves, their rams or the hand.
        for mark in 0...4 {
            let l = Mech.Loadout.every(.sylvara, at: Swift.min(mark, Mech.topMark))
            m.features = l.features
            m.marks = l.marks
            m.tide = mark == 4
            m.states.kneel = 1
            let f = float3(-sin(m.yaw), 0, -cos(m.yaw)), r = float3(cos(m.yaw), 0, -sin(m.yaw))
            let chest = game.pose(of: m, boarding: false).torso.transformPoint(float3(0, 0.6, -0.3) * k)
            for (name, u): (String, Float) in [("shut", 1), ("open", 0.62), ("closing", 0.86)] {
                if u < 1 {
                    m.pilot = me.id; me.mechID = m.id
                } else {
                    // Out of the way, well in front of it.
                    m.pilot = nil; me.mechID = nil
                    me.pos = m.pos + f * 30
                }
                m.embarkT = u
                presenter.directedCamera = DirectedCamera(eye: chest + f * 6.5 - r * 2.5 + up * 1.2, target: chest, fov: 45)
                settle()
                snap("mk\(mark)_\(name)")
            }
            m.embarkT = 0.62
            presenter.directedCamera = DirectedCamera(eye: chest - r * 7 + f * 2.5 + up * 1.2, target: chest, fov: 45)
            settle()
            snap("mk\(mark)_open_side")
            presenter.directedCamera = DirectedCamera(eye: chest + f * 5 + r * 0.5 + up * 3, target: chest - up * 0.5, fov: 45)
            settle()
            snap("mk\(mark)_open_above")
            // From its seat, with this mark's plates on the canopy round the glass.
            presenter.directedCamera = nil
            m.pilot = me.id
            me.mechID = m.id
            m.embarkT = 1
            play(me, game, render, seconds: 0.5, cmd: UserCmd(yaw: m.yaw, pitch: 0.1))
            settle()
            snap("mk\(mark)_seat")
        }
        presenter.directedCamera = nil
        // Its rifle carried low with a pilot aboard (`SylvaraCarry.swift`), from in front and to its left; brought up for
        // a charge, from there and from the seat.
        m.features = Mech.Loadout.every(.sylvara, at: 0).features
        m.marks = Mech.Loadout.every(.sylvara, at: 0).marks
        m.tide = false
        m.pilot = me.id
        me.mechID = m.id
        m.embarkT = 1
        m.states.kneel = 0
        play(me, game, render, seconds: 1.2, cmd: UserCmd(yaw: m.yaw, pitch: 0))
        do {
            let f = float3(-sin(m.yaw), 0, -cos(m.yaw)), r = float3(cos(m.yaw), 0, -sin(m.yaw))
            let outside = DirectedCamera(eye: m.pos + f * 16 - r * 10 + up * 5, target: m.pos + f * 2 + up * 5, fov: 55)
            presenter.directedCamera = outside
            settle()
            snap("carry_low")
            presenter.directedCamera = nil
            snap("carry_low_seat")
            var fire = UserCmd(yaw: m.yaw, pitch: 0)
            fire.fire = true
            fire.firePressed = true
            play(me, game, render, seconds: 1 / 60, cmd: fire)
            fire.firePressed = false
            play(me, game, render, seconds: 0.5, cmd: fire)
            snap("carry_charging_seat")
            presenter.directedCamera = outside
            render()
            snap("carry_charging")
            presenter.directedCamera = nil
            play(me, game, render, seconds: 2.5, cmd: UserCmd(yaw: m.yaw, pitch: 0))
            snap("carry_after_shot_seat")
        }
        // Left empty, it kneels; wrecked from in front, it comes down (`MechStates.applyStates`): from its left side and
        // from in front and to its left, as it falls and as it lies.
        game.leaveMech(me, m, ejected: true, at: m.pos + float3(cos(m.yaw), 0, -sin(m.yaw)) * 14)
        play(me, game, render, seconds: Mech.kneelTime + 0.8, cmd: UserCmd(yaw: m.yaw, pitch: 0))
        do {
            let f = float3(-sin(m.legYaw), 0, -cos(m.legYaw)), r = float3(cos(m.legYaw), 0, -sin(m.legYaw))
            let views = [("side", DirectedCamera(eye: m.pos - r * 18 + up * 4, target: m.pos + up * 3, fov: 55)),
                         ("front", DirectedCamera(eye: m.pos + f * 16 - r * 9 + up * 5, target: m.pos + up * 3, fov: 55))]
            for (name, cam) in views { presenter.directedCamera = cam; settle(); snap("wreck_knelt_" + name) }
            game.damageMech(m, m.health + 1, by: nil, at: m.pos + f * m.spec.radius + float3(0, m.spec.hipHeight, 0))
            var t: Float = 0
            for stop in [Float(0.5), 1.17] {
                while m.states.wreckT >= 0 && m.states.wreckT < stop && t < 3 { play(me, game, render, seconds: 1 / 60, cmd: UserCmd(yaw: m.legYaw, pitch: 0)); t += 1 / 60 }
                for (name, cam) in views { presenter.directedCamera = cam; render(); snap(String(format: "wreck_%03d_", Int(stop * 100)) + name) }
            }
        }
        presenter.directedCamera = nil
    }

    private static func play(_ me: Soldier, _ game: Game, _ render: () -> Void, seconds: Float, cmd: UserCmd) {
        var t: Float = 0
        while t < seconds - 1e-4 {
            game.update(dt: 1 / 60, playerCmd: cmd)
            render()
            t += 1 / 60
        }
    }
}
