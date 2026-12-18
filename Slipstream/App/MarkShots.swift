import CoreGraphics
import Foundation
import ImageIO
import Metal
import simd

/// `--mech-marks <dir> [kind ...]` (a kind by its number or its name in the shop: `standard`, `anvil`, `sylvara`,
/// `cleric`, `phasm`; all of them without one): what each kind's upgrades put on it (`MechMarkLooks.swift`), on the
/// Proving Ground with no window. For each:
///  - `<kind>_marks.png`: as it comes, every upgrade at Mk I, II and III, and on the tide (Mk IV): across; from in front,
///    behind and the side: down.
///  - `<kind>_lines.png`: each of its upgrades alone at Mk III, from in front and behind.
///  - `<kind>_run.png`: running at Mk IV, two strides of it from the side and behind, for plates through plates.
///  - `<kind>_big_3.png`, `_big_4.png`: Mk III and Mk IV large. `<kind>_dash.png`: at Mk IV, dashing or flying.
///  - `<kind>_pilot.png`: what its pilot sees past it, as it comes and at Mk IV.
/// With `MARK_SHOTS=quick` in the environment, only the first. Made quickly, with `SLIPSTREAM_ASSETS` pointing at a
/// project's `Assets`, without a build.
enum MarkShots {
    static func run(directory: String, only: [String]) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let quick = ProcessInfo.processInfo.environment["MARK_SHOTS"] == "quick"
        let dt: Float = 1 / 60
        let map = GameMap(id: .proving)
        let game = Game(map: map)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: MapBuilder.buildGeometry(map: map, renderer: renderer))
        let frame = RenderFrame()
        game.setupTeams(player: CharacterRoster.fallback, name: "Tester")
        game.startMatch()
        game.phase = .live
        game.playerAutopilot = false
        guard let me = game.player else { return }
        for s in game.soldiers {
            s.brain = nil
            if s !== me { s.pos = float3(0, -60, 0) }
        }
        let names: [Mech.Kind: String] = [.standard: "standard", .anvil: "anvil", .sylvara: "sylvara", .cleric: "cleric", .phasm: "phasm", .seeker: "seeker", .raijin: "raijin"]
        let kinds = Mech.Kind.allCases.filter { k in only.isEmpty || only.contains { $0 == names[k] || $0 == "\(k.rawValue)" } }
        guard !kinds.isEmpty else { print("--mech-marks: no such kind: \(only.joined(separator: " "))"); return }

        func newMech(_ kind: Mech.Kind, _ loadout: Mech.Loadout, tide: Bool, yaw: Float = 0) -> Mech {
            for m in game.mechs where m.pilot != nil { m.pilot = nil }
            game.mechs.removeAll()
            game.projectiles.removeAll()
            game.effects.clear()
            me.mechID = nil
            me.alive = true
            me.health = 100
            let p = float3(0, 0, 40)
            let m = Mech(id: 1, owner: me.id, squad: me.squad, at: p, yaw: yaw, kind: kind)
            m.pos.y = game.mechGround(p + float3(0, 3, 0))
            m.features = loadout.features
            m.marks = loadout.marks
            m.tide = tide
            m.health = m.maxHealth
            game.mechs.append(m)
            game.shake = 0
            m.dropT = 0
            game.boardMech(me, m)
            m.embarkT = 1
            m.useHeld = false
            return m
        }
        func step(_ seconds: Float, _ cmd: UserCmd) {
            guard let m = game.mechs.first else { return }
            for _ in 0..<Swift.max(1, Int(seconds / dt)) {
                game.mechSimulate(me, m, cmd: cmd, dt: dt)
                game.updateMechs(dt: dt)
                game.effects.update(dt: dt)
                game.time += dt
            }
        }
        /// The mech as it stands, from `turn` round from in front of it, `rise` up, in a picture this big.
        func shoot(_ m: Mech, turn: Float, rise: Float = 0.12, width: Int, height: Int, close: Float = 1, pilot: Bool = false, label: String) -> [UInt8] {
            let h = m.spec.height * 1.12
            let yaw = m.yaw + turn
            let d = viewForward(yaw: yaw, pitch: 0)
            let target = m.shownPos + float3(0, h * 0.5, 0)
            let dist = h * 2.05 * close
            presenter.directedCamera = pilot ? nil : DirectedCamera(eye: target + float3(d.x, rise, d.z) * dist, target: target, fov: 34)
            let keep = game.shake
            game.shake = 0
            presenter.buildFrame(frame, dt: 1e-4)
            game.shake = keep
            renderer.ui.begin(size: float2(Float(width), Float(height)))
            renderer.ui.text(label, 10, 8, size: 18)
            if let cb = renderer.render(frame: frame, width: width, height: height) {
                cb.commit()
                cb.waitUntilCompleted()
            }
            presenter.directedCamera = nil
            var px = [UInt8](repeating: 0, count: width * height * 4)
            renderer.final?.getBytes(&px, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
            return px
        }
        func save(_ tiles: [[UInt8]], cols: Int, width: Int, height: Int, name: String) {
            let rows = (tiles.count + cols - 1) / cols
            let W = cols * width, H = rows * height
            var out = [UInt8](repeating: 0, count: W * H * 4)
            for (i, t) in tiles.enumerated() {
                let cx = i % cols, cy = i / cols
                for y in 0..<height {
                    let dst = ((cy * height + y) * W + cx * width) * 4
                    out.replaceSubrange(dst..<(dst + width * 4), with: t[(y * width * 4)..<((y + 1) * width * 4)])
                }
            }
            let path = "\(directory)/\(name).png"
            out.withUnsafeMutableBytes { raw in
                guard let ctx = CGContext(data: raw.baseAddress, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                      let img = ctx.makeImage(),
                      let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, "public.png" as CFString, 1, nil) else { return }
                CGImageDestinationAddImage(dest, img, nil)
                CGImageDestinationFinalize(dest)
            }
            print("saved \(path)")
        }

        /// RAIJIN (`MechRaijin.swift`) through its moves at Mk III, from in front and to its right: standing, the whole
        /// combo (Fire pressed again as each cuts), the stab, and the core's beam. `raijin_moves.png`, a frame a tile.
        func raijinMoves() {
            let m = newMech(.raijin, .every(.raijin, at: 3), tide: false)
            var tiles: [[UInt8]] = []
            func frameStep(_ c: UserCmd) {
                game.mechSimulate(me, m, cmd: c, dt: dt)
                game.updateMechs(dt: dt)
                game.effects.update(dt: dt)
                game.time += dt
            }
            func tile(_ label: String) { tiles.append(shoot(m, turn: 0.6, width: 420, height: 500, close: 1.05, label: label)) }
            step(0.8, UserCmd(yaw: 0, pitch: 0))
            tile("standing")
            // On its feet: a walk, a run (the katana in one hand), into the void out of the run (Crouch), a tile every 0.12 s;
            // then, out of it, on guard.
            func moving(_ label: String, _ seconds: Float, _ set: (inout UserCmd) -> Void) {
                var c = UserCmd(yaw: 0, pitch: 0)
                set(&c)
                var t: Float = 0, n = 0
                while t < seconds {
                    frameStep(c)
                    t += dt
                    if Int(t / 0.12) > n { n += 1; if t > seconds - 0.5 { tile(n == Int(seconds / 0.12) - 3 ? label : "") } }
                }
            }
            moving("walk", 1.5) { $0.forward = 1 }
            moving("run", 1.5) { $0.forward = 1; $0.sprint = true }
            // The run from its side and from behind, the katana dragging.
            var running = UserCmd(yaw: 0, pitch: 0)
            running.forward = 1; running.sprint = true
            frameStep(running)
            tiles.append(shoot(m, turn: .pi / 2, width: 420, height: 500, close: 1.05, label: "run, side"))
            frameStep(running)
            tiles.append(shoot(m, turn: .pi * 0.8, width: 420, height: 500, close: 1.05, label: "run, behind"))
            moving("void", 0.9) { $0.forward = 1; $0.sprint = true; $0.crouch = true }
            // And as its pilot sees it from in there.
            // (A frame's worth of time first, for the look to come on as it would.)
            presenter.buildFrame(frame, dt: 1)
            tiles.append(shoot(m, turn: 0, width: 420, height: 500, pilot: true, label: "void, its pilot's view"))
            presenter.voidLook = 0
            step(Mech.raijinVoidTime + 0.5, UserCmd(yaw: 0, pitch: 0))
            moving("guard", 0.6) { $0.katanaGuard = true }
            step(0.4, UserCmd(yaw: 0, pitch: 0))
            // Something to cut, in front: a combo goes on only while it strikes someone.
            let foe = Mech(id: 900, owner: -1, squad: me.squad + 7, at: m.pos + float3(0, 0, -14), yaw: .pi, kind: .standard)
            foe.dropT = 0
            foe.pos.y = game.mechGround(foe.pos)
            foe.health = 1e7
            game.mechs.append(foe)
            // The combo: Fire again each time a move is cutting; a tile every 0.15 s.
            var t: Float = 0, n = 0
            while t < 4.2 {
                var c = UserCmd(yaw: 0, pitch: 0)
                c.fire = !m.raijin.fireHeld && (m.raijin.moveT <= 0 || m.raijin.moveT > 0.1) && n < 40
                frameStep(c)
                t += dt
                if Int(t / 0.15) > n {
                    n += 1
                    tile(m.raijin.moveT > 0 ? "combo \(m.raijin.step + 1)" : "")
                }
                if n > 5 && m.raijin.moveT <= 0 && m.raijin.step == 0 && t > 3 { break }
            }
            game.mechs.removeAll { $0 === foe }
            step(0.6, UserCmd(yaw: 0, pitch: 0))
            // Healing: the charge spent on itself.
            m.raijin.charge = 1
            var heal = UserCmd(yaw: 0, pitch: 0)
            heal.melee = true
            frameStep(heal)
            for i in 0..<4 { step(0.3, UserCmd(yaw: 0, pitch: 0)); tile(i == 0 ? "heal" : "") }
            step(0.5, UserCmd(yaw: 0, pitch: 0))
            // The beam.
            m.raijin.charge = 1
            var fire = UserCmd(yaw: 0, pitch: 0)
            fire.grenade = true
            frameStep(fire)
            for i in 0..<3 { step(0.3, UserCmd(yaw: 0, pitch: 0)); tile(i == 0 ? "beam" : "") }
            save(tiles, cols: 8, width: 420, height: 500, name: "raijin_moves")
        }

        let still = UserCmd(yaw: 0, pitch: 0)
        /// Its back to the sun, for pictures of its back.
        let turned = UserCmd(yaw: .pi, pitch: 0)
        // (The first few frames, while the light and the models come in.)
        _ = { let m = newMech(kinds[0], .every(kinds[0], at: 0), tide: false); for _ in 0..<6 { step(0.02, still); _ = shoot(m, turn: 0, width: 64, height: 64, label: "") } }()
        for kind in kinds {
            let name = names[kind] ?? "\(kind.rawValue)"
            let levels: [(String, Int, Bool)] = [("as it comes", 0, false), ("MK I", 1, false), ("MK II", 2, false), ("MK III", 3, false), ("MK IV, on the tide", 3, true)]
            do {
                var rows: [[[UInt8]]] = [[], [], []]
                for (label, mark, tide) in levels {
                    for (r, turn) in [Float(0.5), Float.pi - 0.55, -Float.pi / 2].enumerated() {
                        let m = newMech(kind, .every(kind, at: mark), tide: tide, yaw: r == 1 ? .pi : 0)
                        step(0.6, r == 1 ? turned : still)
                        rows[r].append(shoot(m, turn: turn, width: 560, height: 620, label: r == 0 ? "\(name): \(label)" : ""))
                    }
                }
                save(rows.flatMap { $0 }, cols: levels.count, width: 560, height: 620, name: "\(name)_marks")
            }
            if kind == .raijin { raijinMoves() }
            if quick { continue }
            do {
                let tracks = Mech.tracks(kind)
                var front: [[UInt8]] = [], back: [[UInt8]] = []
                for t in tracks {
                    var l = Mech.Loadout.every(kind, at: 0)
                    l.features.insert(t.feature)
                    l.marks.set(t.feature, Mech.topMark)
                    let m = newMech(kind, l, tide: false)
                    step(0.6, still)
                    front.append(shoot(m, turn: 0.5, width: 560, height: 620, label: "\(t.name) MK III alone"))
                    let b = newMech(kind, l, tide: false, yaw: .pi)
                    step(0.6, turned)
                    back.append(shoot(b, turn: .pi - 0.55, width: 560, height: 620, label: ""))
                }
                save(front + back, cols: tracks.count, width: 560, height: 620, name: "\(name)_lines")
            }
            for (mark, tide) in [(3, false), (3, true)] {
                let m = newMech(kind, .every(kind, at: mark), tide: tide)
                step(0.6, still)
                save([shoot(m, turn: 0.45, width: 1100, height: 1300, close: 0.95, label: "")], cols: 1, width: 1100, height: 1300, name: "\(name)_big_\(tide ? 4 : 3)")
            }
            do {
                // What its pilot sees past it.
                var tiles: [[UInt8]] = []
                for (mark, tide) in [(0, false), (3, true)] {
                    let m = newMech(kind, .every(kind, at: mark), tide: tide, yaw: .pi)
                    step(0.6, turned)
                    for _ in 0..<40 { presenter.buildFrame(frame, dt: dt) }
                    tiles.append(shoot(m, turn: 0, width: 960, height: 540, pilot: true, label: "\(name): the pilot's view, \(tide ? "Mk IV" : "as it comes")"))
                }
                save(tiles, cols: 2, width: 960, height: 540, name: "\(name)_pilot")
            }
            do {
                let m = newMech(kind, .every(kind, at: 3), tide: true)
                var run = UserCmd(yaw: 0, pitch: 0)
                run.forward = 1
                run.sprint = true
                step(1.2, run)
                var side: [[UInt8]] = [], back: [[UInt8]] = []
                for _ in 0..<8 {
                    step(0.15, run)
                    side.append(shoot(m, turn: -.pi / 2, width: 440, height: 520, label: ""))
                    back.append(shoot(m, turn: .pi - 0.5, width: 440, height: 520, label: ""))
                }
                save(side + back, cols: 8, width: 440, height: 520, name: "\(name)_run")
            }
            do {
                let m = newMech(kind, .every(kind, at: 3), tide: true, yaw: .pi)
                step(0.6, turned)
                var dash = UserCmd(yaw: .pi, pitch: 0)
                dash.forward = 1
                var tiles: [[UInt8]] = []
                for i in 0..<4 {
                    // (Tapped, or held: PHASM and the thrusters go on the press.)
                    dash.jump = false
                    if i == 0 { step(dt, dash) }
                    dash.jump = true
                    step(i == 0 ? 0.05 : 0.1, dash)
                    tiles.append(shoot(m, turn: .pi - 0.6, width: 560, height: 620, label: i == 0 ? "\(name): Space (dash, fly or blink), Mk IV" : ""))
                }
                save(tiles, cols: 4, width: 560, height: 620, name: "\(name)_dash")
            }
        }
    }
}
