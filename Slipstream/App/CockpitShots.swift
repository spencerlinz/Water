import Foundation
import Metal
import simd

/// `--cockpit-shots <dir>`: climbing into the first mech (`MechBoarding.swift`), rendered with no window. The same
/// boarding twice: once through the pilot's eyes (walking up, gripped by its hand, lifted to the cab, stepping in, the
/// visor shutting, looking out), once from outside, beside it. Prints how near its hand comes to where it is meant to
/// be, for checking the reach.
enum CockpitShots {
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
        // With `--try-cockpit` too: only check its mech is put down in front of them once they stand on the ground.
        if Game.tryCockpitAsked {
            let before = game.mechs.count
            let at = r.stations.first.map { $0.pos + float3(30, 0, 0) } ?? me.pos
            me.pos = float3(at.x, world.groundHeight(at: at + float3(0, 40, 0), radius: 0.2), at.z)
            me.vel = .zero
            for _ in 0..<120 { game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: me.yaw, pitch: me.pitch)) }
            print("try-cockpit check: \(game.mechs.count - before) mech(s) put down, \(game.mechs.last.map { length($0.pos - me.pos) } ?? -1) m from the player")
            return
        }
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
        // On open ground by a station: the mech kneeling empty, the player ten metres in front of it, looking at it.
        let at = r.stations.first.map { $0.pos + float3(30, 0, 0) } ?? me.pos
        let m = Mech(id: 97, owner: me.id, squad: me.squad, at: at, yaw: 0, kind: .standard)
        m.dropT = 0
        m.features = .all
        m.health = m.spec.maxHealth
        m.pos.y = game.mechGround(m.pos + float3(0, 3, 0))
        game.mechs.append(m)
        var u0: Float = 0
        func board(_ outside: Bool, stops: [Float]) {
            me.mechID = nil
            m.pilot = nil
            m.embarkT = 0
            m.yaw = 0
            m.legYaw = 0
            m.states.kneel = 1
            let start = m.pos + float3(2.5, 0, -11)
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
                // Looking at the hull as it comes, then up at the cab, then out ahead.
                let u = m.embarkT
                let p = game.pose(of: m)
                let cab = p.torso.transformPoint(float3(0, 1.5, -0.5) * Mech.size)
                let eye = frame.eye
                let toward = u < 0.6 ? (u < 0.28 ? p.torso.transformPoint(float3(0, 0.6, -0.8) * Mech.size) : cab) : eye + float3(-sin(m.yaw), -0.05, -cos(m.yaw))
                let d = normalize(toward - eye)
                let yaw = atan2(-d.x, -d.z), pitch = asin(simd_clamp(d.y, -1, 1))
                if outside {
                    // In front of it and out to its right, low: the gun arm, its hand and the cab all in view.
                    let fwd = float3(-sin(m.legYaw), 0, -cos(m.legYaw)), right = float3(cos(m.legYaw), 0, -sin(m.legYaw))
                    presenter.directedCamera = DirectedCamera(eye: m.pos + fwd * 20 + right * 15 + float3(0, 3, 0),
                                                              target: m.pos + fwd * 4 + right * 2 + float3(0, 4.5, 0), fov: 55)
                }
                game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: yaw, pitch: pitch))
                if next < stops.count, m.embarkT >= stops[next] || (m.embarkT >= 1 && u0 >= 1) {
                    snap((outside ? "out_" : "eye_") + String(format: "%03d", Int(stops[next] * 100)))
                    next += 1
                } else {
                    render()
                }
                u0 = m.embarkT
                if m.embarkT >= 1 && next < stops.count && stops[next] >= 1 { u0 = 1 }
            }
            presenter.directedCamera = nil
        }
        // Where the hand comes down and goes up, against where it's meant to be.
        m.pilot = me.id
        m.states.kneel = 1
        for u: Float in [0.2, 0.25, 0.4, 0.56] {
            m.embarkT = u
            let p = game.pose(of: m)
            let b = game.boardingState(m, game.pose(of: m, boarding: false)).boarding
            let shoulder = p.torso.transformPoint(m.spec.shoulder)
            let ground = world.groundHeight(at: (b.feet ?? m.pos) + float3(0, 4, 0), radius: 0.3)
            let held = p.torso.transformPoint(Mech.heldAtSill * Mech.size)
            print(String(format: "u %.2f: shoulder %.2f m up, feet %.2f m off the ground, cable %.2f m, cab sill %.2f m up, feet %.2f m from where they're set down",
                         u, shoulder.y - m.pos.y, (b.feet?.y ?? 0) - ground, length((b.pulley ?? .zero) - (b.hand?.translation ?? .zero)),
                         p.torso.transformPoint(Mech.sillFront * Mech.size).y - m.pos.y, length((b.feet ?? .zero) - held)))
        }
        m.pilot = nil
        m.embarkT = 0
        board(false, stops: [0.02, 0.12, 0.21, 0.26, 0.34, 0.42, 0.5, 0.58, 0.65, 0.7, 0.8, 0.9, 1.0])
        play(me, game, render, seconds: 1)
        snap("eye_seated")
        board(true, stops: [0.02, 0.12, 0.21, 0.26, 0.34, 0.42, 0.5, 0.58, 0.65, 0.7, 0.8, 0.9, 1.0])
        // Every mark of its upgrades (the last on the tide): shut and folded away, and the visor up with the hand out
        // lifting, close on the cab. For anything an upgrade hangs on it running into the visor, its rams, hand or cable.
        let fwd = float3(-sin(m.legYaw), 0, -cos(m.legYaw)), right = float3(cos(m.legYaw), 0, -sin(m.legYaw))
        for mark in 0...4 {
            let l = Mech.Loadout.every(.standard, at: Swift.min(mark, Mech.topMark))
            m.features = l.features
            m.marks = l.marks
            m.tide = mark == 4
            m.states.kneel = 1
            for (name, u): (String, Float) in [("shut", 1), ("open", 0.45)] {
                if u < 1 { m.pilot = me.id; me.mechID = m.id } else { m.pilot = nil; me.mechID = nil }
                m.embarkT = u
                presenter.directedCamera = DirectedCamera(eye: m.pos + fwd * 13 + right * 9 + float3(0, 7, 0),
                                                          target: m.pos + fwd * 2 + right * 1.5 + float3(0, 5.5, 0), fov: 50)
                settle()
                snap("mk\(mark)_\(name)")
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
