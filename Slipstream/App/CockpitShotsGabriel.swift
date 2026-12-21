import Foundation
import Metal
import simd

/// `--gabriel-cockpit-shots <dir>`: climbing into GABRIEL (`MechBoardingCleric.swift`), rendered with no window. The same
/// boarding twice: once through the pilot's eyes (walking up, its spear planted beside them, gripped round the waist,
/// lifted to its face, the visor lying open, stepping onto it and ducking in, the visor shutting, looking out), once from
/// outside, in front of it and off to its right. Then every mark of its upgrades, shut and open, close on its helm; and
/// the seat looking out. Prints where its hand and the pilot are against where they are meant to be.
enum CockpitShotsGabriel {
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
        // On open ground by a station: GABRIEL kneeling empty, the player in front of it and off to its left, looking at it.
        let at = r.stations.first.map { $0.pos + float3(34, 0, 0) } ?? me.pos
        let m = Mech(id: 98, owner: me.id, squad: me.squad, at: at, yaw: 0, kind: .cleric)
        m.dropT = 0
        m.features = .all
        m.health = m.spec.maxHealth
        m.pos.y = game.mechGround(m.pos + float3(0, 3, 0))
        game.mechs.append(m)
        let fwd = float3(-sin(m.legYaw), 0, -cos(m.legYaw)), right = float3(cos(m.legYaw), 0, -sin(m.legYaw))
        func helm(_ p: Mech.Pose) -> float3 { p.torso.transformPoint(float3(0, 2.2, -0.4) * k) }
        func board(_ outside: Bool, stops: [Float]) {
            me.mechID = nil
            m.pilot = nil
            m.embarkT = 0
            m.yaw = 0
            m.legYaw = 0
            m.states.kneel = 1
            m.spear = ClericSpear()
            let start = m.pos + fwd * 15 - right * 3
            me.pos = float3(start.x, world.groundHeight(at: start + float3(0, 40, 0), radius: 0.2), start.z)
            me.vel = .zero
            me.onGround = true
            let look = helm(game.pose(of: m)) - me.viewEye
            me.yaw = atan2(-look.x, -look.z)
            me.pitch = asin(normalize(look).y)
            presenter.lastFootEye = me.viewEye
            presenter.boardFrom = nil
            var t = 0
            while t < 40 { game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: me.yaw, pitch: me.pitch)); render(); t += 1 }
            settle()
            game.boardMech(me, m)
            var next = 0
            var last: Float = 0
            while next < stops.count {
                // Looking at its hand as it comes down, then up at its face, then out ahead.
                let u = m.embarkT
                let p = game.pose(of: m)
                let eye = frame.eye
                let hand = p.fore[0].transformPoint(float3(0, -Mech.clericForearm * k, 0))
                let toward = u < 0.29 ? hand : u < 0.79 ? helm(p) : eye + float3(-sin(m.yaw), -0.05, -cos(m.yaw))
                let d = length(toward - eye) > 0.3 ? normalize(toward - eye) : float3(-sin(m.yaw), 0, -cos(m.yaw))
                let yaw = atan2(-d.x, -d.z), pitch = asin(simd_clamp(d.y, -1, 1))
                if outside {
                    // Off to its right and ahead, low: the spear, its hand and the pilot as it picks them up; then close on its
                    // helm as they go in.
                    let h = helm(p)
                    let hf = Game.gabrielFlatForward(p), hr = cross(hf, float3(0, 1, 0))
                    presenter.directedCamera = u < 0.42
                        ? DirectedCamera(eye: m.pos + fwd * 16 + right * 26 + float3(0, 6, 0), target: m.pos + fwd * 6 + float3(0, 6, 0), fov: 50)
                        : DirectedCamera(eye: h + hf * 12 - hr * 3 + float3(0, 7, 0), target: h + hf * 2 - float3(0, 0.5, 0), fov: 50)
                }
                game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: yaw, pitch: pitch))
                if m.embarkT >= stops[next] || (last >= 1 && stops[next] >= 1) {
                    snap((outside ? "out_" : "eye_") + String(format: "%03d", Int(stops[next] * 100)))
                    next += 1
                } else {
                    render()
                }
                last = m.embarkT
            }
            presenter.directedCamera = nil
        }
        // Climbing out from the seat (Use): the way in played backward (`MechBoarding.swift`, `startLeaving`), looked at
        // the same way, filmed at `stops` as `embarkT` comes down past each; the last once they stand outside.
        func leave(_ outside: Bool, stops: [Float]) {
            var cmd = UserCmd(yaw: me.yaw, pitch: me.pitch)
            cmd.use = true
            for _ in 0..<6 { game.update(dt: 1 / 60, playerCmd: cmd); render() }
            var next = 0
            var frames = 0
            while next < stops.count && frames < 60 * 12 {
                frames += 1
                let u = m.embarkT
                let p = game.pose(of: m)
                let eye = frame.eye
                let hand = p.fore[0].transformPoint(float3(0, -Mech.clericForearm * k, 0))
                let toward = u < 0.29 ? hand : u < 0.79 ? helm(p) : eye + float3(-sin(m.yaw), -0.05, -cos(m.yaw))
                let d = length(toward - eye) > 0.3 ? normalize(toward - eye) : float3(-sin(m.yaw), 0, -cos(m.yaw))
                let yaw = atan2(-d.x, -d.z), pitch = asin(simd_clamp(d.y, -1, 1))
                if outside {
                    let h = helm(p)
                    let hf = Game.gabrielFlatForward(p), hr = cross(hf, float3(0, 1, 0))
                    presenter.directedCamera = u < 0.42
                        ? DirectedCamera(eye: m.pos + fwd * 16 + right * 26 + float3(0, 6, 0), target: m.pos + fwd * 6 + float3(0, 6, 0), fov: 50)
                        : DirectedCamera(eye: h + hf * 12 - hr * 3 + float3(0, 7, 0), target: h + hf * 2 - float3(0, 0.5, 0), fov: 50)
                }
                game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: yaw, pitch: pitch))
                let out = me.mechID == nil
                if (out && stops[next] <= 0) || (!out && m.embarkT <= stops[next] && stops[next] > 0) {
                    if out { for _ in 0..<20 { game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: yaw, pitch: pitch)); render() } }
                    snap((outside ? "outleave_" : "eyeleave_") + String(format: "%03d", Int(stops[next] * 100)))
                    next += 1
                } else {
                    render()
                }
            }
            print(String(format: "  climbed out: %@, %.1f m from it, %.2f m off the ground", me.mechID == nil ? "yes" : "no",
                         length(float2(me.pos.x - m.pos.x, me.pos.z - m.pos.z)),
                         me.pos.y - world.groundHeight(at: me.pos + float3(0, 3, 0), radius: 0.3)))
            presenter.directedCamera = nil
        }
        let leaveStops: [Float] = [0.9, 0.82, 0.76, 0.7, 0.66, 0.62, 0.52, 0.42, 0.33, 0.27, 0.18, 0.08, 0]
        // Where its hand and the pilot are, against where they're meant to be.
        m.pilot = me.id
        m.states.kneel = 1
        for u: Float in [0.12, 0.25, 0.31, 0.45, 0.6, 0.7, 0.86] {
            m.embarkT = u
            let p = game.pose(of: m)
            let b = game.boardingState(m, game.pose(of: m, boarding: false)).boarding
            let ground = world.groundHeight(at: (b.feet ?? m.pos) + float3(0, 4, 0), radius: 0.3)
            let fist = b.hand?.translation ?? .zero
            let setDown = p.torso.transformPoint(Mech.gabrielSetDown * k)
            let butt = p.spear.transformPoint(float3(0, 0, Mech.spearButt * k))
            let buttGround = world.groundHeight(at: butt + float3(0, 4, 0), radius: 0.3)
            let brow = p.torso.transformPoint(float3(0, 2.34, -0.46) * k)
            let shoulder = p.torso.transformPoint(m.spec.shoulder)
            let pf = Game.gabrielFlatForward(game.pose(of: m, boarding: false))
            print(String(format: "  knees %.2f, %.2f m ahead, %.2f, %.2f m right; feet %.2f m ahead, %.2f right", dot(p.knee[0] - m.pos, pf), dot(p.knee[1] - m.pos, pf),
                         dot(p.knee[0] - m.pos, cross(pf, float3(0, 1, 0))), dot(p.knee[1] - m.pos, cross(pf, float3(0, 1, 0))),
                         dot((b.feet ?? m.pos) - m.pos, pf), dot((b.feet ?? m.pos) - m.pos, cross(pf, float3(0, 1, 0)))))
            print(String(format: "u %.2f: shoulder %.2f m up, %.2f m ahead; fist %.2f m up, feet %@, %.2f m from the set-down point; spear butt %.2f m off the ground; fist %.2f m from the brow; visor %.0f°",
                         u, shoulder.y - m.pos.y, dot(shoulder - m.pos, pf), fist.y - m.pos.y, b.feet.map { String(format: "%.2f m off the ground", $0.y - ground) } ?? "in",
                         length((b.feet ?? setDown) - setDown), butt.y - buttGround, length(fist - brow), b.canopy * 180 / .pi))
        }
        m.pilot = nil
        m.embarkT = 0
        let stops: [Float] = [0.02, 0.08, 0.14, 0.2, 0.26, 0.31, 0.36, 0.44, 0.52, 0.6, 0.64, 0.68, 0.72, 0.76, 0.82, 0.9, 1.0]
        board(false, stops: stops)
        play(me, game, render, seconds: 1)
        snap("eye_seated")
        // Looking round from the seat: left, right, down at the bridge, up.
        let yaw0 = m.yaw
        for (name, dy, pitch): (String, Float, Float) in [("left", 0.9, 0), ("right", -0.9, 0), ("down", 0, -0.7), ("up", 0, 0.6)] {
            for _ in 0..<30 { game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: yaw0 + dy, pitch: pitch)); render() }
            snap("eye_seated_" + name)
        }
        for _ in 0..<30 { game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: yaw0, pitch: 0)); render() }
        leave(false, stops: leaveStops)
        board(true, stops: stops)
        play(me, game, render, seconds: 1)
        leave(true, stops: leaveStops)
        board(true, stops: [1.0])
        // Every mark of its upgrades (the last on the tide): shut, and the visor open with the hand out lifting, close on
        // its helm from its front right. For anything an upgrade hangs on it running into the visor, its rams or its hand.
        for mark in 0...4 {
            let l = Mech.Loadout.every(.cleric, at: Swift.min(mark, Mech.topMark))
            m.features = l.features
            m.marks = l.marks
            m.tide = mark == 4
            m.states.kneel = 1
            m.spear = ClericSpear()
            for (name, u): (String, Float) in [("shut", 1), ("open", 0.58), ("in", 0.7)] {
                if u < 1 { m.pilot = me.id; me.mechID = m.id } else { m.pilot = nil; me.mechID = nil }
                m.embarkT = u
                let p = game.pose(of: m)
                let h = helm(p)
                let hf = Game.gabrielFlatForward(p), hr = cross(hf, float3(0, 1, 0))
                // From above its front and a little to its left (over its shield), and from its left side.
                presenter.directedCamera = DirectedCamera(eye: h + hf * 10 - hr * 2.5 + float3(0, 6, 0), target: h + hf * 1.5, fov: 45)
                settle()
                snap("mk\(mark)_\(name)")
                if mark == 0 || mark == 4 {
                    presenter.directedCamera = DirectedCamera(eye: h + hf * 3 - hr * 10 + float3(0, 4, 0), target: h + hf * 1.5, fov: 45)
                    settle()
                    snap("mk\(mark)_\(name)_side")
                }
            }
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
