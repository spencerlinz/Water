import Foundation
import Metal
import simd

/// `--gabriel-shield-shots <dir>`: GABRIEL's shield held up (the sights key), seen from its seat, every frame: held
/// still, turning, walking, and shot at by two riflemen ahead, so hits on the shield show. Each frame is
/// `<n>_<part>.png`; a line per frame prints where the shield is against the pilot's eye, to see it jump.
enum ShieldShotsGabriel {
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
        r.squadsLeft = r.squadCount + 1000
        for s in game.soldiers where s !== me { s.brain = nil; s.pos = float3(5000, 0, 5000) }
        for s in game.soldiers where s.npc { s.alive = false }
        me.brain = nil
        let W = 1280, H = 720
        let outside = ProcessInfo.processInfo.environment["SHIELD_OUTSIDE"] == "1"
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
        let at = r.stations.first.map { $0.pos + float3(30, 0, 0) } ?? me.pos
        let m = Mech(id: 97, owner: me.id, squad: me.squad, at: at, yaw: 0, kind: .cleric)
        m.dropT = 0
        m.features = .all
        m.health = m.spec.maxHealth
        m.pos.y = game.mechGround(m.pos + float3(0, 3, 0))
        game.mechs.append(m)
        me.pos = m.pos + float3(3, 0, 0)
        game.boardMech(me, m)
        m.embarkT = 1
        m.states.kneel = 0
        for _ in 0..<120 { game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: m.yaw, pitch: 0)); m.states.kneel = 0 }
        settle()
        var n = 0
        var lastShield: float3?
        func step(_ part: String, _ cmd: UserCmd) {
            var c = cmd
            c.katanaGuard = ProcessInfo.processInfo.environment["SHIELD_DOWN"] != "1"
            m.health = m.spec.maxHealth
            game.update(dt: 1 / 60, playerCmd: c)
            if m.health < m.spec.maxHealth { print(String(format: "  hit: %.0f taken", m.spec.maxHealth - m.health)) }
            if outside {
                let f = float3(-sin(m.yaw), 0, -cos(m.yaw)), rt = float3(cos(m.yaw), 0, -sin(m.yaw))
                let h = m.pos + float3(0, 14, 0)
                presenter.directedCamera = DirectedCamera(eye: h + f * 30 - rt * 14 + float3(0, 2, 0), target: h, fov: 50)
            }
            render()
            n += 1
            renderer.savePNG(to: "\(directory)/\(String(format: "%03d", n))_\(part).png")
            let p = game.pose(of: m)
            let eye = frame.eye
            // The shield's middle and its face, in the eye's own frame (x right, y up, z back).
            let f = normalize(float3(-sin(frame.yaw) * cos(frame.pitch), sin(frame.pitch), -cos(frame.yaw) * cos(frame.pitch)))
            let rgt = normalize(cross(f, float3(0, 1, 0))), upv = cross(rgt, f)
            let c0 = p.shield.transformPoint(float3(0, 0.5 * Mech.size, 0)) - eye
            let local = float3(dot(c0, rgt), dot(c0, upv), -dot(c0, f))
            let jump = lastShield.map { length(local - $0) } ?? 0
            lastShield = local
            let inv = Game.gabrielSeatTorso(p, m, eye: frame.eye).inverse
            let le = inv.transformPoint(eye) / Mech.size, lf = normalize(inv.transformDir(f))
            print(String(format: "    torso-local eye %.3f,%.3f,%.3f  view yaw %.1f° pitch %.1f° (in the helm)", le.x, le.y, le.z,
                         atan2(lf.x, -lf.z) * 180 / .pi, asin(lf.y) * 180 / .pi))
            print(String(format: "%03d %@ guard %.2f eye %.2f,%.2f,%.2f shield-in-eye %.2f,%.2f,%.2f moved %.3f", n, part, m.guardK,
                         eye.x - m.pos.x, eye.y - m.pos.y, eye.z - m.pos.z, local.x, local.y, local.z, jump))
        }
        let y0 = m.yaw
        // Raising it, then held still.
        for _ in 0..<50 { step("still", UserCmd(yaw: y0, pitch: 0)) }
        // Turning left and back right.
        for i in 0..<70 { let t = Float(i) / 69; step("turn", UserCmd(yaw: y0 + 0.9 * sin(t * .pi * 2), pitch: 0)) }
        // Walking ahead.
        for _ in 0..<80 { var c = UserCmd(yaw: y0, pitch: 0); c.forward = 1; step("walk", c) }
        // Shot at: two riflemen of another squad ahead, firing at it.
        let ahead = float3(-sin(y0), 0, -cos(y0)), side = float3(cos(y0), 0, -sin(y0))
        let foes = game.soldiers.filter { $0 !== me && !$0.npc && $0.squad != me.squad }.prefix(2)
        for (i, s) in foes.enumerated() {
            var q = m.pos + ahead * 45 + side * (i == 0 ? -8 : 9)
            q.y = world.groundHeight(at: q + float3(0, 40, 0), radius: 0.3)
            s.pos = q
            s.vel = .zero
            s.alive = true
            s.health = 1e6
            s.brain = BotBrain(soldier: s)
        }
        for i in 0..<240 {
            for s in foes { s.health = 1e6 }
            // And their rounds, a burst at a time, at the shield's face (as their brains may not fire at a mech).
            if i % 4 == 0 && (i / 30) % 2 == 0 {
                let p = game.pose(of: m)
                for (j, s) in foes.enumerated() {
                    let muzzle = s.pos + float3(0, 1.5, 0)
                    let at = p.shield.transformPoint(float3(Float(j) - 0.5 + 0.3 * sin(Float(i)), Float(i % 3) * 0.6, -0.8) * Mech.size)
                    game.spawnBullet(s, WeaponDef.def(.rifle), origin: muzzle, dir: normalize(at - muzzle), muzzle: muzzle, visual: false)
                }
            }
            step("shot", UserCmd(yaw: y0, pitch: 0))
        }
        print("done: \(n) frames")
    }
}
