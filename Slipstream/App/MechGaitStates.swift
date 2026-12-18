import CoreGraphics
import Foundation
import ImageIO
import Metal
import simd

/// `--mech-gait <dir>`, its states (`Game/MechStates.swift`): each kind of mech wrecked out of a walk, standing empty and
/// boarded and left again, called down from the sky and left empty, and breaking free of a pit, measured from the game's
/// own `Mech.pose`, `updateMechs` and `breakFree` on the Proving Ground (with a pen of walls 7 m high and 4 m thick added
/// for the pit). With `MECH_GAIT_ONLY=states` in the environment, only these.
///
/// For each it prints over time the hips' and cockpit's heights over the ground, the hull's lean forward, its roll and
/// which way it tips, how far each planted foot slides, whether a knee bends backwards (how far ahead of the line from
/// hip to ankle it is), how close the knees, the hull and the arms come to the ground (below 0: through it), and how close
/// the cockpit comes to the legs. A wreck says when the pilot was thrown clear and paid for, when the hull came to rest
/// and when it went up; the pit, the hop's peak, its time in the air and whether it ever passed through a wall.
/// `<dir>/states.txt` has the same.
///
/// And it writes frame strips (`<dir>/<kind>_<state>_<view>.png`) from cameras fixed to the ground; over the pit, posts
/// where the mech's feet were every tenth of a second, red, and where it started and came down.
enum MechGaitStates {
    static let dt: Float = 1 / 60
    static let W = 480, H = 360

    struct Sample {
        var t: Float = 0
        var base = float3.zero
        var hipY: Float = 0
        var cockpitY: Float = 0
        /// The hull's lean forward over its legs and its roll (degrees), how far its top is tipped from upright, and
        /// the way it tips (in the world, across the ground).
        var lean: Float = 0
        var roll: Float = 0
        var tilt: Float = 0
        var tipDir = float2.zero
        var sole = [float3](repeating: .zero, count: 2)
        var soleLift: [Float] = [0, 0]
        /// How far each knee is ahead of the line from its hip to its ankle (metres; below 0 it bends backwards).
        var kneeAhead: [Float] = [0, 0]
        var kneeAngle: [Float] = [180, 180]
        /// The lowest of the knees, of the hull and arms, over the ground under each (metres; below 0 through it).
        var kneeLow: Float = 0
        var hullLow: Float = 0
        /// How close the cockpit comes to the surface of a leg (metres; below 0 inside it).
        var cockpitToLegs: Float = 0
        var piloted = false
        var health: Float = 0
        var stuckT: Float = 0
        var freeT: Float = 0
        var landK: Float = 0
        var landT: Float = 9
        var blocked = false
    }

    static func run(directory: String, renderer: Renderer) -> Bool {
        let only = ProcessInfo.processInfo.environment["MECH_GAIT_ONLY"] == "states"
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let map = GameMap(id: .proving)
        // A pit: a pen of walls round open ground, too high to step over and wide enough for the biggest mech to stand
        // in, clear of the course.
        let pit = float3(25, 0, 0)
        let inner = Mech.Kind.allCases.map(\.spec.radius).max()! + 1.5
        let wall: (thick: Float, high: Float) = (4, 7)
        let outer = inner + wall.thick
        map.b(pit.x - outer, pit.x + outer, pit.z - outer, pit.z - inner, 0, wall.high, .concrete)
        map.b(pit.x - outer, pit.x + outer, pit.z + inner, pit.z + outer, 0, wall.high, .concrete)
        map.b(pit.x - outer, pit.x - inner, pit.z - inner, pit.z + inner, 0, wall.high, .concrete)
        map.b(pit.x + inner, pit.x + outer, pit.z - inner, pit.z + inner, 0, wall.high, .concrete)
        let game = Game(map: map)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: MapBuilder.buildGeometry(map: map, renderer: renderer))
        let frame = RenderFrame()
        game.setupTeams(player: CharacterRoster.fallback, name: "Tester")
        game.startMatch()
        game.phase = .live
        game.playerAutopilot = false
        guard let me = game.player else { return only }
        for s in game.soldiers {
            s.brain = nil
            if s !== me { s.pos = float3(0, -60, 0) }
        }
        let shooter = game.soldiers.first { $0.squad != me.squad } ?? game.soldiers.first { $0 !== me } ?? me
        var report = ""
        func say(_ s: String) {
            print(s)
            report += s + "\n"
        }
        func fmt(_ x: Float, _ d: Int = 2) -> String { String(format: "%.\(d)f", x) }
        func deg(_ r: Float) -> Float { r * 180 / .pi }

        // MARK: running a scene

        func newMech(_ kind: Mech.Kind, at p: float3, yaw: Float, piloted: Bool, falling: Bool = false) -> Mech {
            for m in game.mechs where m.pilot != nil { m.pilot = nil }
            game.mechs.removeAll()
            game.projectiles.removeAll()
            game.effects.clear()
            me.mechID = nil
            me.alive = true
            me.health = 100
            me.pos = p + float3(12, 0, 0)
            me.vel = .zero
            let m = Mech(id: 1 + Int(kind.rawValue), owner: me.id, squad: me.squad, at: p, yaw: yaw, kind: kind)
            m.pos.y = game.mechGround(p + float3(0, 3, 0))
            if kind != .sylvara { m.features = .all }
            m.health = m.maxHealth
            game.mechs.append(m)
            game.shake = 0
            game.time = 0
            if falling { return m }
            m.dropT = 0
            if piloted {
                game.boardMech(me, m)
                m.embarkT = 1
                m.useHeld = false
            }
            return m
        }

        /// Shapes of the hull and arms (everything but the legs), from `Mech.shapes`.
        func upper(_ m: Mech, _ shapes: [(a: float3, b: float3, r: Float)]) -> [(a: float3, b: float3, r: Float)] {
            switch m.kind {
            case .standard: return Array(shapes.prefix(4))
            case .anvil: return Array(shapes.prefix(8))
            case .cleric, .seeker: return Array(shapes.prefix(4)) + [shapes[4], shapes[5], shapes[9], shapes[10]]
            case .raijin: return Array(shapes.prefix(5)) + [shapes[8], shapes[9]]
            case .sylvara:
                var out = Array(shapes.prefix(8))
                for i in 0..<2 where shapes.count >= 8 + 5 * (i + 1) { out += [shapes[8 + 5 * i], shapes[9 + 5 * i]] }
                return out
            case .phasm: return Array(shapes.prefix(4)) + Array(shapes.dropFirst(10))
            }
        }
        func measure(_ m: Mech, t: Float) -> Sample {
            let sp = m.spec
            let pose = game.pose(of: m)
            let look = game.drawnPose(of: m)
            func ground(_ q: float3) -> Float { game.mechGround(float3(q.x, m.pos.y, q.z)) }
            var s = Sample()
            s.t = t
            s.base = m.shownPos
            let pelvis = pose.pelvis.transformPoint(.zero)
            s.hipY = pelvis.y - ground(pelvis)
            let seat = m.cockpit(look)
            s.cockpitY = seat.y - ground(seat)
            let f = look.torso.transformDir(float3(0, 0, -1)), r = look.torso.transformDir(float3(1, 0, 0)), u = look.torso.transformDir(float3(0, 1, 0))
            s.lean = deg(-asin(simd_clamp(f.y, -1, 1)))
            s.roll = deg(asin(simd_clamp(r.y, -1, 1)))
            s.tilt = deg(acos(simd_clamp(normalize(u).y, -1, 1)))
            s.tipDir = length(float2(u.x, u.z)) > 1e-4 ? normalize(float2(u.x, u.z)) : .zero
            var kneeLow = Float.greatestFiniteMagnitude
            for i in 0..<2 {
                let sole = pose.ankle[i] - float3(0, sp.ankle, 0)
                s.sole[i] = sole
                s.soleLift[i] = sole.y - ground(sole)
                let turn = m.legYaw + m.footTurn[i]
                let footFwd = float3(-sin(turn), 0, -cos(turn))
                let line = pose.ankle[i] - pose.hip[i]
                let along = simd_clamp(dot(pose.knee[i] - pose.hip[i], line) / Swift.max(dot(line, line), 1e-6), 0, 1)
                let off = pose.knee[i] - (pose.hip[i] + line * along)
                s.kneeAhead[i] = dot(off, footFwd)
                let a = normalize(pose.hip[i] - pose.knee[i]), b = normalize(pose.ankle[i] - pose.knee[i])
                s.kneeAngle[i] = deg(acos(simd_clamp(dot(a, b), -1, 1)))
                kneeLow = Swift.min(kneeLow, pose.knee[i].y - Swift.max(sp.thighR, sp.shinR) - ground(pose.knee[i]))
            }
            s.kneeLow = kneeLow
            let shapes = m.shapes(pose)
            s.hullLow = upper(m, shapes).map { c -> Float in
                let low = c.a.y < c.b.y ? c.a : c.b
                return low.y - c.r - ground(low)
            }.min() ?? 0
            var near = Float.greatestFiniteMagnitude
            for i in 0..<2 {
                for (a, b, rad) in [(pose.hip[i], pose.knee[i], sp.thighR), (pose.knee[i], pose.ankle[i], sp.shinR)] {
                    let ab = b - a
                    let x = simd_clamp(dot(seat - a, ab) / Swift.max(dot(ab, ab), 1e-6), 0, 1)
                    near = Swift.min(near, length(seat - (a + ab * x)) - rad)
                }
            }
            s.cockpitToLegs = near
            s.piloted = m.pilot != nil
            s.health = m.health
            s.stuckT = m.stuckT
            s.freeT = m.freeT
            s.landK = m.landK
            s.landT = m.landT
            s.blocked = game.mechBlocked(m.pos, m.spec)
            return s
        }

        /// Plays a scene: before each step `event` (boarding, leaving, the killing blow), the pilot's input `cmd` if
        /// it is piloted by the tester, then the mechs' own step; sampled after each step while the mech is there.
        func play(_ m: Mech, seconds: Float, event: (Float, Mech) -> Void = { _, _ in }, cmd: (Float, Mech) -> UserCmd = { _, m in UserCmd(yaw: m.yaw, pitch: m.pitch) },
                  capture: ((Float, Mech) -> Void)? = nil) -> [Sample] {
            var out: [Sample] = []
            var t: Float = 0
            while t < seconds {
                event(t, m)
                if m.pilot == me.id && me.mechID == m.id { game.mechSimulate(me, m, cmd: cmd(t, m), dt: dt) }
                game.updateMechs(dt: dt)
                game.effects.update(dt: dt)
                game.time += dt
                t += dt
                guard game.mechs.contains(where: { $0 === m }) else { break }
                out.append(measure(m, t: t))
                capture?(t, m)
            }
            return out
        }

        // MARK: frame strips

        struct Strip {
            var name: String
            var cols: Int
            var rows: Int
            var times: [Float]
            var camera: DirectedCamera
            var pixels: [UInt8]
        }
        func makeStrip(_ name: String, times: [Float], camera: DirectedCamera) -> Strip {
            let cols = times.count > 6 ? 4 : times.count
            let rows = (times.count + cols - 1) / cols
            return Strip(name: name, cols: cols, rows: rows, times: times, camera: camera, pixels: [UInt8](repeating: 0, count: cols * W * rows * H * 4))
        }
        func post(_ p: float3, height: Float) -> float4x4 {
            float4x4(columns: (float4(0.35, 0, 0, 0), float4(0, 0, -0.35, 0), float4(0, height, 0, 0), float4(p, 1)))
        }
        func shoot(_ strip: inout Strip, tile: Int, label: String, pins: [(float3, float4, Float)]) {
            presenter.directedCamera = strip.camera
            let keep = game.shake
            game.shake = 0
            presenter.buildFrame(frame, dt: 1e-4)
            game.shake = keep
            for (p, c, h) in pins {
                frame.items.append(DrawItem(model: presenter.unitCube, matrix: post(p, height: h), baked: float4(0.25, 0.25, 0.25, 1), tint: c, castsShadow: false))
            }
            renderer.ui.begin(size: float2(Float(W), Float(H)))
            renderer.ui.text(label, 8, 6, size: 15)
            if let cb = renderer.render(frame: frame, width: W, height: H) {
                cb.commit()
                cb.waitUntilCompleted()
            }
            presenter.directedCamera = nil
            guard let tex = renderer.final else { return }
            var px = [UInt8](repeating: 0, count: W * H * 4)
            tex.getBytes(&px, bytesPerRow: W * 4, from: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0)
            let cx = tile % strip.cols, cy = tile / strip.cols
            let rowBytes = strip.cols * W * 4
            for y in 0..<H {
                let dst = (cy * H + y) * rowBytes + cx * W * 4
                strip.pixels.replaceSubrange(dst..<(dst + W * 4), with: px[(y * W * 4)..<((y + 1) * W * 4)])
            }
        }
        func save(_ strip: Strip) {
            let w = strip.cols * W, h = strip.rows * H
            var px = strip.pixels
            let path = "\(directory)/\(strip.name).png"
            px.withUnsafeMutableBytes { raw in
                guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                      let img = ctx.makeImage(),
                      let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, "public.png" as CFString, 1, nil) else { return }
                CGImageDestinationAddImage(dest, img, nil)
                CGImageDestinationFinalize(dest)
            }
            print("saved \(path)")
        }
        enum View { case side, left, front, high }
        /// A camera fixed to the ground looking at `mid`, `facing` the way the mech faces (side: from its right; left:
        /// from its left).
        func camera(_ view: View, at mid: float3, facing yaw: Float, height: Float, distance: Float = 46) -> DirectedCamera {
            let fwd = viewForward(yaw: yaw, pitch: 0), right = float3(cos(yaw), 0, -sin(yaw))
            let target = float3(mid.x, mid.y + height * 0.5, mid.z)
            switch view {
            case .side: return DirectedCamera(eye: target + right * distance + float3(0, 5, 0), target: target, fov: 32)
            case .left: return DirectedCamera(eye: target - right * distance + float3(0, 5, 0), target: target, fov: 32)
            case .front: return DirectedCamera(eye: target + fwd * distance * 0.85 + float3(0, 5, 0), target: target, fov: 34)
            case .high: return DirectedCamera(eye: target + (right * 0.6 + fwd * 0.8) * distance * 0.8 + float3(0, distance * 0.45, 0), target: target, fov: 36)
            }
        }
        /// Plays a scene again from `setup`, rendering its strips.
        func film(_ setup: () -> Mech, seconds: Float, event: (Float, Mech) -> Void = { _, _ in },
                  cmd: (Float, Mech) -> UserCmd = { _, m in UserCmd(yaw: m.yaw, pitch: m.pitch) },
                  strips: [Strip], pins: [(float3, float4, Float)] = []) {
            var strips = strips
            var due: [(t: Float, strip: Int, tile: Int)] = []
            for (k, st) in strips.enumerated() { for (j, t) in st.times.enumerated() { due.append((t, k, j)) } }
            due.sort { $0.t < $1.t }
            var next = 0
            let m = setup()
            _ = play(m, seconds: seconds, event: event, cmd: cmd) { t, _ in
                while next < due.count && due[next].t <= t + 1e-4 {
                    let d = due[next]
                    shoot(&strips[d.strip], tile: d.tile, label: String(format: "%.2f s", t), pins: pins)
                    next += 1
                }
            }
            for st in strips { save(st) }
        }
        func evenly(_ a: Float, _ b: Float, _ n: Int) -> [Float] { (0..<n).map { a + (b - a) * Float($0) / Float(n - 1) } }
        func window(_ s: [Sample], _ a: Float, _ b: Float) -> [Sample] { s.filter { $0.t >= a - 1e-4 && $0.t <= b + 1e-4 } }
        func at(_ s: [Sample], _ t: Float) -> Sample? { s.min { abs($0.t - t) < abs($1.t - t) } }
        /// Something over time, every `step` seconds (by default the hips' and cockpit's heights, in metres).
        func timeline(_ s: [Sample], from a: Float, to b: Float, step: Float,
                      _ show: (Sample) -> String = { x in "\(String(format: "%.1f", x.hipY))/\(String(format: "%.1f", x.cockpitY))" }) -> String {
            var out: [String] = []
            var t = a
            while t <= b + 1e-4 {
                if let x = at(s, t), abs(x.t - t) < 0.05 { out.append("\(fmt(t, 1)):" + show(x)) }
                t += step
            }
            return out.joined(separator: " ")
        }
        /// The worst of the body over a stretch: knees, ground, cockpit, the most a planted foot slid from where it was
        /// at the start of it.
        func body(_ s: [Sample]) -> String {
            guard let first = s.first else { return "nothing" }
            var slide: Float = 0
            for x in s {
                for i in 0..<2 where x.soleLift[i] < 0.1 && first.soleLift[i] < 0.1 {
                    slide = Swift.max(slide, length(float2(x.sole[i].x - first.sole[i].x, x.sole[i].z - first.sole[i].z)))
                }
            }
            // And the most a foot slid while down, from where it came down (each time it is lifted it may land elsewhere).
            var planted: Float = 0
            var down: [float3?] = [nil, nil]
            for x in s {
                for i in 0..<2 {
                    guard x.soleLift[i] < 0.1 else { down[i] = nil; continue }
                    if let d = down[i] { planted = Swift.max(planted, length(float2(x.sole[i].x - d.x, x.sole[i].z - d.z))) } else { down[i] = x.sole[i] }
                }
            }
            let ahead = s.flatMap(\.kneeAhead).min() ?? 0
            let angles = s.flatMap(\.kneeAngle)
            let lift = s.flatMap(\.soleLift)
            var a = "feet slide ≤\(fmt(slide)) m (≤\(fmt(planted)) m while down), soles \(fmt(lift.min() ?? 0))..\(fmt(lift.max() ?? 0)) m off the ground; "
            a += "knees \(fmt(angles.min() ?? 0, 0))-\(fmt(angles.max() ?? 0, 0))°, ahead of hip-ankle ≥\(fmt(ahead)) m\(ahead < -0.01 ? " (BACKWARDS)" : ""); "
            a += "lowest knee \(fmt(s.map(\.kneeLow).min() ?? 0)) m, hull/arms \(fmt(s.map(\.hullLow).min() ?? 0)) m over the ground; "
            a += "cockpit ≥\(fmt(s.map(\.cockpitToLegs).min() ?? 0)) m from the legs"
            return a
        }
        func hull(_ s: [Sample]) -> String {
            let lean = s.map(\.lean), roll = s.map(\.roll)
            return "hull lean \(fmt(lean.min() ?? 0, 0))..\(fmt(lean.max() ?? 0, 0))°, roll \(fmt(roll.min() ?? 0, 0))..\(fmt(roll.max() ?? 0, 0))°, tipped ≤\(fmt(s.map(\.tilt).max() ?? 0, 0))°"
        }

        // MARK: the scenes

        for kind in Mech.Kind.allCases {
            let sp = kind.spec
            let tag = sp.name.lowercased()
            let tall = sp.hipHeight + sp.waist + 2.5 * Mech.size
            say("\n\(sp.name) states: hips \(fmt(sp.hipHeight)) m standing, cockpit \(fmt(sp.hipHeight + sp.waist + sp.cockpit.y)) m")

            // Wrecked out of a walk: struck from one side (the first mech from ahead and to its left, the ANVIL from
            // behind, SYLVARA from its right), it should come down away from the blow.
            do {
                let lane = float3(0, 0, 40)
                let hitAt: Float = 1.6
                let from: Float = kind == .standard ? Float.pi / 4 : kind == .anvil ? Float.pi : -Float.pi / 2
                var paidBefore = 0, paidAfter = 0, thrown: Float = 0, ejectedAt: Float = -1
                var hitPoint = float3.zero
                let walk: (Float, Mech) -> UserCmd = { t, _ in
                    var c = UserCmd(yaw: 0, pitch: 0)
                    c.forward = t < hitAt ? 1 : 0
                    return c
                }
                let strike: (Float, Mech) -> Void = { t, m in
                    guard abs(t - hitAt) < dt * 0.5 else { return }
                    let toward = viewForward(yaw: m.legYaw + from, pitch: 0)
                    hitPoint = m.pos + float3(0, sp.hipHeight + sp.waist, 0) + toward * sp.radius
                    shooter.bank = nil
                    shooter.money = 0
                    paidBefore = shooter.money
                    game.damageMech(m, m.health + 1, by: shooter, at: hitPoint)
                    paidAfter = shooter.money
                    thrown = me.vel.y
                    if me.mechID == nil { ejectedAt = t }
                }
                let s = play(newMech(kind, at: lane, yaw: 0, piloted: true), seconds: hitAt + 3, event: strike, cmd: walk)
                let after = window(s, hitAt, hitAt + 3)
                let gone = (s.last?.t ?? 0) + dt
                let standing = window(s, hitAt - 0.5, hitAt).last
                var a = "  wreck      blow at \(fmt(hitAt)) s: pilot thrown clear \(ejectedAt >= 0 ? "at \(fmt(ejectedAt)) s" : "never") (up at \(fmt(thrown, 1)) m/s), "
                a += "paid \(paidAfter - paidBefore); gone at \(fmt(gone)) s (\(fmt(gone - hitAt)) s after the blow)"
                say(a)
                if !after.isEmpty, let st = standing {
                    // When it came to rest: the hips no lower 0.1 s on.
                    let rest = after.first { x in after.filter { $0.t > x.t && $0.t < x.t + 0.15 }.allSatisfy { abs($0.hipY - x.hipY) < 0.02 } && x.hipY < st.hipY - 0.5 }
                    let away = normalize(float2(st.base.x - hitPoint.x, st.base.z - hitPoint.z))
                    let last = after.last!
                    let off = last.tilt > 3 ? deg(acos(simd_clamp(dot(last.tipDir, away), -1, 1))) : -1
                    say("             hips/cockpit (m) over time: \(timeline(s, from: hitAt - 0.1, to: last.t, step: 0.1))")
                    say("             at rest by \(rest.map { fmt($0.t - hitAt) } ?? "-") s after the blow: hips \(fmt(last.hipY)) m (from \(fmt(st.hipY))), cockpit \(fmt(last.cockpitY)) m (from \(fmt(st.cockpitY))); \(hull(after)); tips \(off >= 0 ? "\(fmt(off, 0))° off straight away from the blow" : "nowhere")")
                    say("             \(body(after))")
                } else {
                    say("             nothing to see after the blow: it was gone that frame")
                }
                let mid = (s.first(where: { $0.t >= hitAt })?.base ?? lane)
                film({ newMech(kind, at: lane, yaw: 0, piloted: true) }, seconds: hitAt + 1.6, event: strike, cmd: walk,
                     strips: [makeStrip("\(tag)_wreck_side", times: evenly(hitAt - 0.1, hitAt + 1.5, 12), camera: camera(.side, at: mid, facing: 0, height: tall)),
                              makeStrip("\(tag)_wreck_front", times: evenly(hitAt - 0.1, hitAt + 1.5, 12), camera: camera(.front, at: mid, facing: 0, height: tall))])
            }

            // Standing empty, boarded, and left again: kneeling empty, rising as the pilot climbs in, kneeling again
            // after they climb out.
            do {
                let spot = float3(0, 0, 10)
                let boardAt: Float = 2.4, leaveAt: Float = 5.2, end: Float = 7.6
                let steps: (Float, Mech) -> Void = { t, m in
                    if abs(t - boardAt) < dt * 0.5 {
                        me.pos = m.pos + float3(cos(m.yaw), 0, -sin(m.yaw)) * (sp.radius + 1.5)
                        game.boardMech(me, m)
                    }
                    if abs(t - leaveAt) < dt * 0.5, me.mechID == m.id { game.leaveMech(me, m, ejected: false) }
                }
                let s = play(newMech(kind, at: spot, yaw: 0, piloted: false), seconds: end, event: steps)
                let empty = window(s, boardAt - 0.4, boardAt), up = window(s, boardAt + sp.embarkTime + 0.2, leaveAt), again = window(s, end - 0.4, end)
                func mean(_ w: [Sample], _ f: (Sample) -> Float) -> Float { w.isEmpty ? 0 : w.map(f).reduce(0, +) / Float(w.count) }
                var a = "  kneel      empty: hips \(fmt(mean(empty, \.hipY))) m, cockpit \(fmt(mean(empty, \.cockpitY))) m, lean \(fmt(mean(empty, \.lean), 0))°; "
                a += "boarded at \(fmt(boardAt)) s: hips \(fmt(mean(up, \.hipY))) m, cockpit \(fmt(mean(up, \.cockpitY))) m; "
                a += "left at \(fmt(leaveAt)) s: hips \(fmt(mean(again, \.hipY))) m, cockpit \(fmt(mean(again, \.cockpitY))) m"
                say(a)
                // How long each change takes: from the event until the hips are within 5 cm of where they settle.
                func settle(_ from: Float, _ until: Float, _ target: Float) -> Float {
                    let w = window(s, from, until)
                    return (w.last { abs($0.hipY - target) > 0.05 }?.t ?? from) - from
                }
                say("             kneels in \(fmt(settle(0, boardAt, mean(empty, \.hipY)))) s, rises in \(fmt(settle(boardAt, leaveAt, mean(up, \.hipY)))) s, kneels again in \(fmt(settle(leaveAt, end, mean(again, \.hipY)))) s")
                say("             hips/cockpit (m) over time: \(timeline(s, from: 0.2, to: end, step: 0.4))")
                say("             \(hull(s)); \(body(s))")
                film({ newMech(kind, at: spot, yaw: 0, piloted: false) }, seconds: end, event: steps,
                     strips: [makeStrip("\(tag)_kneel_side", times: evenly(0.1, end - 0.05, 16), camera: camera(.left, at: spot, facing: 0, height: tall)),
                              makeStrip("\(tag)_kneel_front", times: evenly(0.1, end - 0.05, 16), camera: camera(.front, at: spot, facing: 0, height: tall))])
            }

            // Called down from the sky and left standing empty: it lands standing, then kneels.
            do {
                let spot = float3(0, 0, -10)
                let secs = Mech.dropTime + 3.2
                let s = play(newMech(kind, at: spot, yaw: 0, piloted: false, falling: true), seconds: secs)
                let down = s.first { $0.base.y - spot.y < 0.05 }?.t ?? Mech.dropTime
                let after = window(s, down, secs)
                let lowest = after.min { $0.hipY < $1.hipY }
                let landed = window(s, down, down + 0.6)
                var a = "  sky drop   lands at \(fmt(down)) s: hips \(fmt(landed.map(\.hipY).min() ?? 0)) m lowest in the landing, "
                a += "then \(fmt(after.last?.hipY ?? 0)) m at the end (lowest \(fmt(lowest?.hipY ?? 0)) m at \(fmt((lowest?.t ?? down) - down)) s after); "
                a += "hips/cockpit: \(timeline(s, from: down, to: secs, step: 0.4))"
                say(a)
                say("             \(body(after))")
                film({ newMech(kind, at: spot, yaw: 0, piloted: false, falling: true) }, seconds: down + 3.0,
                     strips: [makeStrip("\(tag)_dropkneel_side", times: evenly(down - 0.2, down + 2.9, 12), camera: camera(.left, at: spot, facing: 0, height: tall))])
            }

            // Breaking free of the pit: pushed against its walls until it is stuck, Crouch held to break free.
            do {
                let pushFor = Mech.stuckShow + 0.4
                let holdFor = Mech.freeTime + 0.1
                let end = pushFor + holdFor + 2.4
                let drive: (Float, Mech) -> UserCmd = { t, _ in
                    var c = UserCmd(yaw: 0, pitch: 0)
                    c.forward = t < pushFor + holdFor ? 1 : 0
                    c.crouch = t >= pushFor && t < pushFor + holdFor
                    return c
                }
                let s = play(newMech(kind, at: pit, yaw: 0, piloted: true), seconds: end, cmd: drive)
                // The moment it broke free: stuck, held, and then not stuck at all.
                guard let k = s.indices.dropFirst().first(where: { s[$0 - 1].stuckT >= Mech.stuckShow && s[$0].stuckT < 0.01 && s[$0 - 1].freeT > 0 }) else {
                    say("  pit        never broke free (stuck for \(fmt(s.map(\.stuckT).max() ?? 0)) s, held \(fmt(s.map(\.freeT).max() ?? 0)) s)")
                    continue
                }
                let broke = s[k - 1].t
                let start = s[k - 1].base
                let flight = Array(s[k...])
                let ground0 = start.y
                let down = flight.first { $0.t > broke + 0.05 && $0.base.y - game.mechGround($0.base) < 0.03 }
                let peak = flight.prefix(while: { down == nil || $0.t <= down!.t }).max { $0.base.y < $1.base.y }
                let air = flight.filter { down == nil || $0.t < down!.t }
                let inWall = air.filter(\.blocked).count
                let end3 = s.last!.base
                let across = length(float2(end3.x - start.x, end3.z - start.z))
                var a = "  pit        broke free at \(fmt(broke)) s: \(fmt(across, 1)) m across to (\(fmt(end3.x - pit.x, 1)), \(fmt(end3.z - pit.z, 1))) from the middle; "
                a += "peak \(fmt((peak?.base.y ?? ground0) - ground0)) m up at \(fmt((peak?.t ?? broke) - broke)) s; down at \(down.map { fmt($0.t - broke) } ?? "-") s; "
                a += "\(inWall) frames in a wall on the way; walls \(fmt(wall.high, 0)) m high, \(fmt(wall.thick, 0)) m thick"
                say(a)
                if let d = down {
                    let land = window(s, d.t, d.t + 1)
                    let standing = s.last?.hipY ?? sp.hipHeight
                    // The landing is noted the step after it touches down.
                    let noted = window(s, d.t, d.t + 0.15).filter { $0.landT < 0.2 }.max { $0.landK < $1.landK }
                    say("             coming down: landing \(fmt(noted?.landK ?? 0)) hard (\(noted != nil ? "the shared landing" : "no landing")), hips \(fmt(standing - (land.map(\.hipY).min() ?? standing))) m down; \(body(land))")
                }
                say("             feet over where it started (m) over time: " + timeline(s, from: broke, to: Swift.min(end, broke + 1.6), step: 0.1) { fmt($0.base.y - ground0, 1) })
                let path = s.filter { $0.t >= broke && $0.t <= (down?.t ?? end) && Int(($0.t - broke) / 0.1 + 0.5) != Int(($0.t - broke - dt) / 0.1 + 0.5) }
                var pins: [(float3, float4, Float)] = path.map { ($0.base, float4(1, 0.2, 0.1, 1), 0.5) }
                pins.append((start, float4(0.2, 1, 0.3, 1), 2))
                if let d = down { pins.append((d.base, float4(0.2, 0.4, 1, 1), 2)) }
                let mid = (start + (down?.base ?? end3)) * 0.5
                let way = atan2(-(end3.x - start.x), -(end3.z - start.z))
                let toEnd = (down?.t ?? (broke + 1.2)) + 0.5
                // From whichever side has open ground to stand on (not up a hill), framing the top of the hop too.
                let cams = [View.side, .left].map { camera($0, at: mid, facing: way, height: tall + 6, distance: 64) }
                let flat = cams.min { game.mechGround($0.eye) < game.mechGround($1.eye) }!
                film({ newMech(kind, at: pit, yaw: 0, piloted: true) }, seconds: toEnd + 0.05, cmd: drive,
                     strips: [makeStrip("\(tag)_pit_side", times: evenly(broke - 0.1, toEnd, 12), camera: flat),
                              makeStrip("\(tag)_pit_high", times: evenly(broke - 0.1, toEnd, 12), camera: camera(.high, at: mid, facing: way, height: tall, distance: 60))],
                     pins: pins)
            }
        }
        try? report.write(toFile: "\(directory)/states.txt", atomically: true, encoding: .utf8)
        return only
    }
}
