import Foundation
import Metal
import simd

/// `--mech-look-shots <dir>`: every mech's pilot looking ahead and down at the street, with the hull bowing after the look
/// (`Mech.nod`) and without, from the seat and from beside it. Checks that the eye stays inside the hull's own radius (so
/// it never leans into a wall), that the guns stay on the aim, and that it stands up straight again.
enum MechLookShots {
    static func run(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let map = GameMap(id: .austin)
        let items = MapBuilder.buildGeometry(map: map, renderer: renderer)
        let game = Game(map: map)
        simRandom.state = 5
        game.setupRoyale(player: CharacterRoster.fallback, players: 30, seed: 5)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: items)
        let frame = RenderFrame()
        guard let r = game.royale, let me = game.player, let ws = renderer.worldStream else { return }
        let waitStart = Date()
        while map.world.shots == nil && Date().timeIntervalSince(waitStart) < 90 { Thread.sleep(forTimeInterval: 0.05) }
        for s in game.soldiers where s.kit.aboard { game.leaveShip(s, r) }
        r.phase = .live
        for s in game.soldiers where s !== me { s.brain = nil; s.pos = float3(5000, 0, 5000) }
        for s in game.soldiers where s.npc { s.alive = false }
        me.brain = nil
        func render() {
            presenter.buildFrame(frame, dt: 1 / 60)
            renderer.ui.begin(size: float2(1600, 900))
            if let cb = renderer.render(frame: frame, width: 1600, height: 900) { cb.commit(); cb.waitUntilCompleted() }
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
        let share = Mech.nodShare
        let at = r.stations.first.map { $0.pos + float3(30, 0, 0) } ?? me.pos
        var ok = true
        func check(_ good: Bool, _ what: String) {
            print("\(good ? "PASS" : "FAIL")  \(what)")
            if !good { ok = false }
        }
        for (n, kind) in Mech.Kind.allCases.enumerated() {
            game.mechs.removeAll()
            let m = Mech(id: 200 + n, owner: me.id, squad: me.squad, at: at, yaw: 0, kind: kind)
            m.dropT = 0
            m.features = .all
            m.health = m.spec.maxHealth
            m.pos.y = game.mechGround(m.pos + float3(0, 3, 0))
            game.mechs.append(m)
            me.alive = true
            me.pos = m.pos
            m.pilot = me.id
            me.mechID = m.id
            m.embarkT = 1
            func hold(_ pitch: Float, _ ticks: Int) {
                for _ in 0..<ticks { game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: 0, pitch: pitch)) }
            }
            /// Which way its right arm (or what it aims with) points, up or down.
            func arm() -> Float {
                let p = game.pose(of: m)
                return asin(simd_clamp(-p.armR.transformDir(float3(0, 0, 1)).y, -1, 1))
            }
            var arms: [Bool: Float] = [:]
            for bowed in [false, true] {
                Mech.nodShare = bowed ? share : 0
                for pitch: Float in [0, -0.35, -0.65, -0.95] {
                    hold(pitch, 90)
                    let p = game.pose(of: m), eye = m.pilotEye(p)
                    let out = length(float2(eye.x - m.shownPos.x, eye.z - m.shownPos.z))
                    if bowed {
                        check(out < m.spec.radius, String(format: "%@ looking %.0f degrees down bows %.0f, its eye %.2f m out of %.2f",
                                                         m.spec.name, -pitch * 57.3, m.nod * 57.3, out, m.spec.radius))
                    }
                    if pitch == -0.65 { arms[bowed] = arm() }
                    if pitch == 0 || pitch == -0.65 || (bowed && pitch == -0.95) {
                        let name = "\(m.spec.name)_\(Int(-pitch * 100))_\(bowed ? "bows" : "before")"
                        if pitch == 0 { settle() } else { for _ in 0..<12 { render() } }
                        renderer.savePNG(to: "\(directory)/\(name).png")
                        if pitch == -0.65 && bowed {
                            presenter.directedCamera = DirectedCamera(eye: m.pos + float3(19, 7, -9), target: m.pos + float3(0, 7, 0), fov: 55)
                            settle()
                            renderer.savePNG(to: "\(directory)/\(name)_outside.png")
                            presenter.directedCamera = nil
                        }
                    }
                }
            }
            if [.standard, .anvil, .sylvara].contains(kind), let a = arms[false], let b = arms[true] {
                check(abs(a - b) < 0.03, String(format: "%@'s guns stay on the aim: %.1f degrees, %.1f as it bows", m.spec.name, a * 57.3, b * 57.3))
            }
            hold(0, 90)
            check(m.nod < 0.01, "\(m.spec.name) stands up straight again")
            me.mechID = nil
            m.pilot = nil
        }
        Mech.nodShare = share
        print(ok ? "MECH LOOK OK" : "MECH LOOK FAILED")
    }
}
