import Foundation
import Metal
import simd

/// `--raijin-cockpit-shots <dir>`: climbing into RAIJIN (`MechBoardingRaijin.swift`), rendered with no window. The same
/// boarding three times: through the pilot's eyes (walking up, its left hand closing round them, lifted up before its
/// face as its helmet opens, carried in and set in the seat, the helmet shutting, looking out), from outside in front of
/// it and to its left, and close on its head from its left. Then every mark of its armour (the last on the tide): shut,
/// open with the pilot in its hand over the seat, and from the seat. Prints how near its hand comes to where it is meant
/// to be, for checking the reach.
enum RaijinCockpitShots {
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
        // On open ground by a station: RAIJIN kneeling empty, the player in front of it and to its left, looking at it.
        let at = r.stations.first.map { $0.pos + float3(30, 0, 0) } ?? me.pos
        let m = Mech(id: 97, owner: me.id, squad: me.squad, at: at, yaw: 0, kind: .raijin)
        m.dropT = 0
        m.features = .all
        m.health = m.spec.maxHealth
        m.pos.y = game.mechGround(m.pos + float3(0, 3, 0))
        game.mechs.append(m)
        let k = Mech.size
        /// The way its hull faces, flat, and its right.
        func axes(_ p: Mech.Pose) -> (float3, float3) {
            var f = p.torso.transformDir(float3(0, 0, -1))
            f.y = 0
            f = normalize(f)
            return (f, cross(f, float3(0, 1, 0)))
        }
        func board(_ view: String, stops: [Float]) {
            me.mechID = nil
            m.pilot = nil
            m.embarkT = 0
            m.yaw = 0
            m.legYaw = 0
            m.states.kneel = 1
            let start = m.pos + float3(-5, 0, -12)
            me.pos = float3(start.x, world.groundHeight(at: start + float3(0, 40, 0), radius: 0.2), start.z)
            me.vel = .zero
            me.onGround = true
            let look = m.pos + float3(0, 6, 0) - me.viewEye
            me.yaw = atan2(-look.x, -look.z)
            me.pitch = asin(normalize(look).y)
            presenter.lastFootEye = me.viewEye
            presenter.boardFrom = nil
            var t = 0
            while t < 40 { game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: me.yaw, pitch: me.pitch)); render(); t += 1 }
            settle()
            game.boardMech(me, m)
            var next = 0
            while m.embarkT < 1 || next < stops.count {
                game.update(dt: 1 / 60, playerCmd: aim(view))
                if next < stops.count, m.embarkT >= stops[next] || m.embarkT >= 1 {
                    snap(view + "_" + String(format: "%03d", Int(stops[next] * 100)))
                    next += 1
                } else {
                    render()
                }
            }
            presenter.directedCamera = nil
        }
        /// Use in the seat: the way in played backward, to the ground and clear of it, shot at `stops` (going down).
        func leave(_ view: String, stops: [Float]) {
            var use = UserCmd(yaw: me.yaw, pitch: me.pitch)
            use.use = true
            game.update(dt: 1 / 60, playerCmd: use)
            var next = 0, t = 0
            while (me.mechID != nil || next < stops.count) && t < 900 {
                t += 1
                game.update(dt: 1 / 60, playerCmd: aim(view))
                if next < stops.count, m.embarkT <= stops[next] || me.mechID == nil {
                    snap(view + "_leave_" + String(format: "%03d", Int(stops[next] * 100)))
                    next += 1
                } else {
                    render()
                }
            }
            play(me, game, render, seconds: 0.6)
            snap(view + "_leave_done")
            presenter.directedCamera = nil
        }
        /// Where the eye looks (and, for the outside views, where the camera is) at this moment of the way in or out:
        /// at its face as it comes, at its hand, up at the cab, then out ahead.
        func aim(_ view: String) -> UserCmd {
            let u = m.embarkT
            let p = game.pose(of: m)
            let head = p.torso.transformPoint(float3(0, 1.5, -0.3) * k)
            let eye = frame.eye
            let toward = u < 0.6 ? (u < 0.27 ? p.fore[1].transformPoint(float3(0, -0.6, 0) * k) : head)
                : eye + float3(-sin(m.yaw), -0.08, -cos(m.yaw))
            let d = normalize(toward - eye)
            let yaw = atan2(-d.x, -d.z), pitch = asin(simd_clamp(d.y, -1, 1))
            let (tf, tr) = axes(p)
            if view == "out" {
                // In front of it and out to its left, low: the left arm, its hand, the katana and the cab in view.
                presenter.directedCamera = DirectedCamera(eye: m.pos + tf * 17 - tr * 11 + float3(0, 3, 0),
                                                          target: m.pos + tf * 3 - tr * 2 + float3(0, 5.5, 0), fov: 60)
            } else if view == "head" {
                // Close on its head from its left and a little in front, a little over it.
                let h = p.torso.transformPoint(float3(0, 1.6, -0.2) * k)
                presenter.directedCamera = DirectedCamera(eye: h + tf * 3.5 - tr * 6.5 + float3(0, 1.5, 0), target: h, fov: 55)
            }
            return UserCmd(yaw: yaw, pitch: pitch)
        }
        // Where the hand comes down and goes, against where it's meant to be.
        m.pilot = me.id
        m.states.kneel = 1
        for u: Float in [0.19, 0.22, 0.3, 0.45, 0.55, 0.6, 0.66] {
            m.embarkT = u
            let p = game.pose(of: m)
            let b = game.boardingState(m, game.pose(of: m, boarding: false)).boarding
            let shoulder = p.torso.transformPoint(m.spec.shoulder * float3(-1, 1, 1))
            let hand = b.hand?.translation ?? .zero
            let ground = world.groundHeight(at: hand + float3(0, 4, 0), radius: 0.3)
            let inTorso = p.torso.inverse.transformPoint(hand) / k
            let up = b.hand.map { normalize($0.transformDir(float3(0, 0, 1))) } ?? .zero
            print(String(format: "u %.2f: shoulder %.2f m up, hand %.2f m from it (reach %.2f), %.2f m off the ground, at (%.2f, %.2f, %.2f) in the torso; hand's Z up %.3f",
                         u, shoulder.y - m.pos.y, length(hand - shoulder), (Mech.raijinUpperArm + Mech.raijinForearm) * k, hand.y - ground,
                         inTorso.x, inTorso.y, inTorso.z, up.y))
        }
        m.pilot = nil
        m.embarkT = 0
        let stops: [Float] = [0.02, 0.1, 0.18, 0.23, 0.3, 0.38, 0.45, 0.52, 0.58, 0.63, 0.68, 0.74, 0.8, 0.88, 0.95, 1.0]
        board("eye", stops: stops)
        play(me, game, render, seconds: 1)
        snap("eye_seated")
        let down: [Float] = [0.95, 0.85, 0.75, 0.68, 0.6, 0.52, 0.45, 0.35, 0.25, 0.19, 0.12, 0.05]
        leave("eye", stops: down)
        board("out", stops: stops)
        leave("out", stops: down)
        board("head", stops: [0.3, 0.38, 0.45, 0.52, 0.58, 0.63, 0.68, 0.74, 0.8, 0.88, 0.95])
        // Every mark of its armour (the last on the tide): shut, open with its pilot in hand over the seat, and from the
        // seat. For anything an upgrade hangs on it running into the bowl, the face, the rams or the hand, or in the view.
        for mark in 0...4 {
            let l = Mech.Loadout.every(.raijin, at: Swift.min(mark, Mech.topMark))
            m.features = l.features
            m.marks = l.marks
            m.tide = mark == 4
            m.states.kneel = 1
            for (name, u): (String, Float) in [("shut", 1), ("open", 0.62)] {
                if u < 1 { m.pilot = me.id; me.mechID = m.id } else { m.pilot = nil; me.mechID = nil }
                m.embarkT = u
                let p = game.pose(of: m)
                let (tf, tr) = axes(p)
                let h = p.torso.transformPoint(float3(0, 1.6, -0.2) * k)
                presenter.directedCamera = DirectedCamera(eye: h + tf * 6 - tr * 6 + float3(0, 2.5, 0), target: h, fov: 50)
                settle()
                snap("mk\(mark)_\(name)")
            }
            presenter.directedCamera = nil
            m.pilot = me.id
            me.mechID = m.id
            m.embarkT = 1
            m.yaw = 0
            me.yaw = 0
            me.pitch = 0
            play(me, game, render, seconds: 0.5)
            settle()
            snap("mk\(mark)_seat")
        }
        presenter.directedCamera = nil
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
