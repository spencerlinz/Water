import CoreGraphics
import Foundation
import ImageIO
import Metal
import simd

/// `--mech-gait <dir>`: each kind of mech's moves, measured from the game's own `Mech.pose` and `mechMove` on the
/// Proving Ground (flat, lines across it every 5 m, and a platform 8 m up added to walk off): a steady walk and run, half
/// speed, starting and stopping, a 90° turn in place, strafing, a swap from strafing right to left, a dash, a walk off the
/// platform, a drop from the sky, the sword (the ANVIL's punch), firing, and being hit.
///
/// For each it prints how fast the feet slide while they bear the weight, how long a leg is at full reach, the knees'
/// range, the hips' height and bob (and how long after a foot comes down they are lowest), steps a second and the
/// stride phase each foot comes down at, the hull's twist, roll and lean, how far the hips and cockpit sway, how fast the
/// legs turn and how far the hull is twisted over them, and the pilot's camera: how far it moves and how far the middle
/// of the view is from where the guns aim. `<dir>/gait.txt` has the same.
///
/// And it writes frame strips (`<dir>/<kind>_<move>_<view>.png`) from cameras fixed to the ground, with a post where
/// each foot came down: red the left foot, blue the right; yellow where the sword's flash goes.
enum MechGait {
    static let dt: Float = 1 / 60
    static let W = 480, H = 360

    struct Sample {
        var t: Float = 0
        var stride: Float = 0
        var speed: Float = 0
        var yaw: Float = 0
        var legYaw: Float = 0
        var base = float3.zero
        var hipY: Float = 0
        var pelvis = float3.zero
        var sole = [float3](repeating: .zero, count: 2)
        var lift: [Float] = [0, 0]
        var clamped = [false, false]
        var knee: [Float] = [180, 180]
        var torso = float4x4.identity
        var cockpit = float3.zero
        var right = float3.zero
        var muzzle = float3.zero
        var swingT: Float = 0
        var dropT: Float = 0
        var shake: Float = 0
        var flash = false
        var blade: (hinge: float3, tip: float3)?
        var flashAt: float3?
        var camEye: float3?
        var camAimErr: Float = 0
        var camForward = float3.zero
    }

    struct Touch {
        var t: Float
        var stride: Float
        var foot: Int
        var at: float3
    }

    static func run(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        if MechGaitStates.run(directory: directory, renderer: renderer) { return }
        let map = GameMap(id: .proving)
        // A platform to walk off, 8 m up, clear of the course.
        let ledge: (x0: Float, x1: Float, z0: Float, z1: Float, h: Float) = (-40, -20, 18, 60, 8)
        map.b(ledge.x0, ledge.x1, ledge.z0, ledge.z1, 0, ledge.h, .concrete)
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
        var report = ""
        func say(_ s: String) {
            print(s)
            report += s + "\n"
        }

        // MARK: the game, as it has it

        /// What the presenter draws (recoil and the jolt of a hit are drawn, not posed).
        func drawn(_ m: Mech) -> Mech.Pose { game.drawnPose(of: m) }
        /// The blade, as the presenter draws it, and where the cut's flash goes (`swordStrike`: its tip, kept off the ground).
        func blade(_ m: Mech, _ p: Mech.Pose) -> (hinge: float3, tip: float3)? {
            guard m.kind == .standard, m.features.contains(.sword), m.swingT > 0 else { return nil }
            let b = m.blade(p)
            return (b.hinge.transformPoint(.zero), b.tip)
        }
        func flashPoint(_ m: Mech, _ p: Mech.Pose) -> float3 {
            var tip = m.blade(game.pose(of: m)).tip
            tip.y = Swift.max(tip.y, game.mechGround(tip) + 1)
            return tip
        }
        func cannonFlash(_ m: Mech) -> Bool { m.cannonFlash(time: game.time) }

        // MARK: running a move

        func newMech(_ kind: Mech.Kind, at p: float3, yaw: Float, falling: Bool = false) -> Mech {
            game.mechs.removeAll()
            game.projectiles.removeAll()
            game.effects.clear()
            me.mechID = nil
            me.alive = true
            let m = Mech(id: 1, owner: me.id, squad: me.squad, at: p, yaw: yaw, kind: kind)
            m.pos.y = game.mechGround(p + float3(0, 3, 0))
            if kind != .sylvara { m.features = .all }
            m.health = m.maxHealth
            game.mechs.append(m)
            game.shake = 0
            game.time = 0
            if falling { return m }
            m.dropT = 0
            game.boardMech(me, m)
            m.embarkT = 1
            m.useHeld = false
            return m
        }

        /// Plays a move: `cmd` at each moment (nil leaves it empty, unpiloted), sampling the pose each step; with
        /// `camera`, building the pilot's view each step too. `capture` renders a frame when it gives a camera.
        func play(_ kind: Mech.Kind, at p: float3, yaw: Float, seconds: Float, falling: Bool = false, camera: Bool = false,
                  prepare: (Mech) -> Void = { _ in }, cmd: (Float, Mech) -> UserCmd?,
                  capture: ((Float, Mech) -> Void)? = nil) -> [Sample] {
            let m = newMech(kind, at: p, yaw: yaw, falling: falling)
            prepare(m)
            var out: [Sample] = []
            var t: Float = 0
            let sp = m.spec
            let reach = sp.thigh + sp.shin - 0.02 * Mech.size
            while t < seconds {
                if let c = cmd(t, m), m.pilot != nil {
                    game.mechSimulate(me, m, cmd: c, dt: dt)
                } else if m.pilot != nil {
                    game.mechSimulate(me, m, cmd: UserCmd(yaw: m.yaw, pitch: m.pitch), dt: dt)
                }
                game.updateMechs(dt: dt)
                game.effects.update(dt: dt)
                game.time += dt
                t += dt
                guard game.mechs.contains(where: { $0 === m }) else { break }
                let pose = game.pose(of: m)
                let look = drawn(m)
                var s = Sample()
                s.t = t
                s.stride = m.stride
                s.speed = m.speed
                s.yaw = m.yaw
                s.legYaw = m.legYaw
                s.base = m.shownPos
                s.pelvis = pose.pelvis.transformPoint(.zero)
                s.hipY = s.pelvis.y - s.base.y
                s.right = float3(cos(m.legYaw), 0, -sin(m.legYaw))
                for i in 0..<2 {
                    let sole = pose.ankle[i] - float3(0, sp.ankle, 0)
                    s.sole[i] = sole
                    s.lift[i] = sole.y - game.mechGround(float3(sole.x, m.pos.y, sole.z))
                    s.clamped[i] = length(pose.ankle[i] - pose.hip[i]) >= reach - 1e-3
                    let a = normalize(pose.hip[i] - pose.knee[i]), b = normalize(pose.ankle[i] - pose.knee[i])
                    s.knee[i] = acos(simd_clamp(dot(a, b), -1, 1)) * 180 / .pi
                }
                s.torso = look.torso
                s.cockpit = m.cockpit(look)
                s.muzzle = look.torso.inverse.transformPoint(m.gunMuzzle(look))
                s.swingT = m.swingT
                s.dropT = m.dropT
                s.shake = game.shake
                s.flash = cannonFlash(m)
                if let b = blade(m, look) {
                    s.blade = b
                    s.flashAt = flashPoint(m, look)
                }
                if camera {
                    game.shake = 0
                    presenter.directedCamera = nil
                    presenter.buildFrame(frame, dt: dt)
                    game.shake = s.shake
                    let f = viewForward(yaw: frame.yaw, pitch: frame.pitch)
                    s.camEye = frame.eye
                    s.camForward = f
                    let aim = game.mechAim(m)
                    s.camAimErr = acos(simd_clamp(dot(f, normalize(aim - frame.eye)), -1, 1)) * 180 / .pi
                }
                out.append(s)
                capture?(t, m)
            }
            return out
        }

        // MARK: what it measures

        func touches(_ s: [Sample]) -> [Touch] {
            var out: [Touch] = []
            for k in 1..<Swift.max(1, s.count) {
                for i in 0..<2 where s[k - 1].lift[i] >= 0.05 && s[k].lift[i] < 0.05 {
                    out.append(Touch(t: s[k].t, stride: s[k].stride, foot: i, at: s[k].sole[i]))
                }
            }
            return out
        }
        func window(_ s: [Sample], _ a: Float, _ b: Float) -> [Sample] { s.filter { $0.t >= a && $0.t <= b } }
        func deg(_ r: Float) -> Float { r * 180 / .pi }
        func spread(_ v: [Float]) -> (lo: Float, hi: Float) { (v.min() ?? 0, v.max() ?? 0) }
        func fmt(_ x: Float, _ d: Int = 2) -> String { String(format: "%.\(d)f", x) }

        /// Feet: slide while planted (mean, and the worst step), total skate, full reach, knees.
        func feet(_ s: [Sample]) -> (slide: Float, worst: Float, skate: Float, reach: Float, knee: (lo: Float, hi: Float), float: Float) {
            var speeds: [Float] = [], skate: Float = 0, worst: Float = 0, clamp = 0, frames = 0, floatUp: Float = 0
            var knees: [Float] = []
            for k in s.indices {
                for i in 0..<2 {
                    frames += 1
                    if s[k].clamped[i] { clamp += 1 }
                    knees.append(s[k].knee[i])
                    guard k > 0, s[k].lift[i] < 0.05, s[k - 1].lift[i] < 0.05 else { continue }
                    let d = length(float2(s[k].sole[i].x - s[k - 1].sole[i].x, s[k].sole[i].z - s[k - 1].sole[i].z))
                    speeds.append(d / dt)
                    skate += d
                    worst = Swift.max(worst, d / dt)
                }
                // A leg at full reach that should be down: the foot held off the ground.
                for i in 0..<2 where s[k].clamped[i] { floatUp = Swift.max(floatUp, s[k].lift[i]) }
            }
            let mean = speeds.isEmpty ? 0 : speeds.reduce(0, +) / Float(speeds.count)
            return (mean, worst, skate, Float(clamp) / Float(Swift.max(frames, 1)), spread(knees), floatUp)
        }

        /// The hips: their height, the bob, how long after a foot comes down they are lowest (degrees of stride), a
        /// sparkline over one stride, steps a second, and the phase each foot lands at.
        func hips(_ s: [Sample]) -> (lo: Float, hi: Float, low: Float, line: String, cadence: Float, strike: [Float]) {
            let h = spread(s.map(\.hipY))
            let tt = touches(s)
            var lows: [Float] = []
            for td in tt {
                let near = s.filter { $0.stride >= td.stride - .pi / 2 && $0.stride <= td.stride + .pi / 2 }
                if let lo = near.min(by: { $0.hipY < $1.hipY }), near.count > 4 { lows.append(deg(lo.stride - td.stride)) }
            }
            var line = ""
            if let first = tt.first(where: { $0.foot == 0 }) {
                let marks = Array("▁▂▃▄▅▆▇█")
                let one = s.filter { $0.stride >= first.stride && $0.stride < first.stride + 2 * .pi }
                if h.hi - h.lo > 0.005 && one.count > 8 {
                    for b in 0..<24 {
                        let lo = first.stride + Float(b) / 24 * 2 * .pi, hi = lo + 2 * .pi / 24
                        let v = one.filter { $0.stride >= lo && $0.stride < hi }.map(\.hipY)
                        guard !v.isEmpty else { line.append(" "); continue }
                        let x = (v.reduce(0, +) / Float(v.count) - h.lo) / (h.hi - h.lo)
                        line.append(marks[Swift.min(7, Int(x * 7.99))])
                    }
                }
            }
            let span = (s.last?.t ?? 0) - (s.first?.t ?? 0)
            var strike: [Float] = []
            for td in tt {
                var ph = (td.stride + (td.foot == 0 ? 0 : .pi)).truncatingRemainder(dividingBy: 2 * .pi)
                if ph > .pi { ph -= 2 * .pi }
                if ph < -.pi { ph += 2 * .pi }
                strike.append(deg(ph))
            }
            let low = lows.isEmpty ? 0 : lows.reduce(0, +) / Float(lows.count)
            // Steps a second from how far the stride runs (two steps to each 2π).
            let ran = ((s.last?.stride ?? 0) - (s.first?.stride ?? 0)) / .pi
            return (h.lo, h.hi, low, line, ran / Swift.max(span, 0.01), strike)
        }

        /// The hull: its twist about its aim (half the swing), roll and lean, and how far the hips and cockpit sway.
        func hull(_ s: [Sample]) -> (twist: Float, roll: Float, lean: (lo: Float, hi: Float), sway: Float, head: Float, headUp: Float) {
            var twist: [Float] = [], roll: [Float] = [], lean: [Float] = [], sway: [Float] = [], head: [Float] = [], up: [Float] = []
            for x in s {
                let f = x.torso.transformDir(float3(0, 0, -1)), r = x.torso.transformDir(float3(1, 0, 0))
                twist.append(deg(wrapAngle(atan2(-f.x, -f.z) - x.yaw)))
                roll.append(deg(asin(simd_clamp(r.y, -1, 1))))
                lean.append(deg(-asin(simd_clamp(f.y, -1, 1))))
                sway.append(dot(x.pelvis - x.base, x.right) * 100)
                head.append(dot(x.cockpit - x.base, x.right) * 100)
                up.append((x.cockpit.y - x.base.y) * 100)
            }
            func half(_ v: [Float]) -> Float { let r = spread(v); return (r.hi - r.lo) / 2 }
            return (half(twist), half(roll), spread(lean), half(sway), half(head), half(up) * 2)
        }

        /// The legs: the fastest they turn (degrees a second), the most the hull is twisted over them, and at the end.
        func legs(_ s: [Sample]) -> (rate: Float, most: Float, end: Float) {
            var rate: Float = 0, most: Float = 0
            for k in 1..<Swift.max(1, s.count) {
                rate = Swift.max(rate, abs(deg(wrapAngle(s[k].legYaw - s[k - 1].legYaw))) / dt)
                most = Swift.max(most, abs(deg(wrapAngle(s[k].yaw - s[k].legYaw))))
            }
            return (rate, most, abs(deg(wrapAngle((s.last?.yaw ?? 0) - (s.last?.legYaw ?? 0)))))
        }

        /// The pilot's camera: how far the eye goes up and down and fore and aft over the hull, and the most the middle of
        /// the view is off where the guns aim (degrees).
        func cam(_ s: [Sample]) -> (up: Float, fore: Float, err: Float) {
            let c = s.filter { $0.camEye != nil }
            guard !c.isEmpty else { return (0, 0, 0) }
            let up = spread(c.map { ($0.camEye!.y - $0.base.y) * 100 })
            let fore = spread(c.map { dot($0.camEye! - $0.base, normalize(float3($0.camForward.x, 0, $0.camForward.z))) * 100 })
            return (up.hi - up.lo, fore.hi - fore.lo, c.map(\.camAimErr).max() ?? 0)
        }

        func gaitLine(_ name: String, _ s: [Sample]) {
            guard !s.isEmpty else { say("  \(name): nothing"); return }
            let f = feet(s), h = hips(s), b = hull(s), l = legs(s), c = cam(s)
            let speed = s.map(\.speed).reduce(0, +) / Float(s.count)
            let strikes = h.strike.isEmpty ? "-" : "\(fmt(h.strike.map { abs($0) }.max() ?? 0, 0))° worst"
            var a = "  " + name.padding(toLength: 10, withPad: " ", startingAt: 0)
            a += " \(fmt(speed, 1)) m/s  slide \(fmt(f.slide)) m/s (worst \(fmt(f.worst, 1)))  "
            a += "full reach \(fmt(f.reach * 100, 0))% (foot up \(fmt(f.float)) m)  knees \(fmt(f.knee.lo, 0))-\(fmt(f.knee.hi, 0))°  "
            a += "hips \(fmt(h.lo))-\(fmt(h.hi)) m, lowest \(fmt(h.low, 0))° after a strike [\(h.line)]  "
            a += "\(fmt(h.cadence)) steps/s, lands \(strikes) off kπ"
            say(a)
            var b2 = "             hull twist ±\(fmt(b.twist, 1))° roll ±\(fmt(b.roll, 1))° lean \(fmt(b.lean.lo, 1))-\(fmt(b.lean.hi, 1))°  "
            b2 += "hips sway ±\(fmt(b.sway, 0)) cm  cockpit sway ±\(fmt(b.head, 0)) cm, up-down \(fmt(b.headUp, 0)) cm  "
            b2 += "legs ≤\(fmt(l.rate, 0))°/s, twist ≤\(fmt(l.most, 0))° (end \(fmt(l.end, 0))°)"
            if s.contains(where: { $0.camEye != nil }) { b2 += "  camera up-down \(fmt(c.up, 0)) cm, fore-aft \(fmt(c.fore, 0)) cm, off aim ≤\(fmt(c.err, 2))°" }
            say(b2)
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
            let cols = times.count > 12 ? 4 : times.count > 6 ? 4 : times.count
            let rows = (times.count + cols - 1) / cols
            return Strip(name: name, cols: cols, rows: rows, times: times, camera: camera,
                         pixels: [UInt8](repeating: 0, count: cols * W * rows * H * 4))
        }
        func post(_ p: float3, height: Float = 3) -> float4x4 {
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

        /// Cameras fixed to the ground round where the mech is over a stretch of a move.
        enum View: String { case side, left, behind, front, high }
        func camera(_ view: View, _ s: [Sample], _ a: Float, _ b: Float, height: Float) -> DirectedCamera {
            let w = window(s, a, b)
            let mid = w.isEmpty ? (s.last?.base ?? .zero) : w.map(\.base).reduce(float3.zero, +) / Float(w.count)
            let yaw = w.first?.yaw ?? s.first?.yaw ?? 0
            let fwd = viewForward(yaw: yaw, pitch: 0), right = float3(cos(yaw), 0, -sin(yaw))
            let span = length(float2((w.last?.base.x ?? 0) - (w.first?.base.x ?? 0), (w.last?.base.z ?? 0) - (w.first?.base.z ?? 0)))
            let d = Swift.max(46, span * 1.6 + 30)
            let target = float3(mid.x, mid.y + height * 0.5, mid.z)
            switch view {
            case .side: return DirectedCamera(eye: target + right * d + float3(0, 6, 0), target: target, fov: 32)
            case .left: return DirectedCamera(eye: target - right * d + float3(0, 6, 0), target: target, fov: 32)
            case .behind: return DirectedCamera(eye: target - fwd * d * 0.85 + float3(0, 9, 0), target: target, fov: 34)
            case .front: return DirectedCamera(eye: target + fwd * d * 0.85 + float3(0, 6, 0), target: target, fov: 34)
            case .high: return DirectedCamera(eye: target + (right * 0.6 + fwd * 0.8) * d * 0.75 + float3(0, d * 0.3, 0), target: target, fov: 34)
            }
        }

        /// Plays a move again, rendering its strips with the posts from the first time through.
        func film(_ kind: Mech.Kind, at p: float3, yaw: Float, seconds: Float, falling: Bool = false, prepare: (Mech) -> Void = { _ in },
                  cmd: (Float, Mech) -> UserCmd?, strips: [Strip], pins: [(float3, float4, Float)]) {
            var strips = strips
            var due: [(t: Float, strip: Int, tile: Int)] = []
            for (k, st) in strips.enumerated() { for (j, t) in st.times.enumerated() { due.append((t, k, j)) } }
            due.sort { $0.t < $1.t }
            var next = 0
            _ = play(kind, at: p, yaw: yaw, seconds: seconds, falling: falling, prepare: prepare, cmd: cmd) { t, m in
                while next < due.count && due[next].t <= t + 1e-4 {
                    let d = due[next]
                    shoot(&strips[d.strip], tile: d.tile, label: String(format: "%.2f s  stride %.0f°", t, (m.stride * 180 / .pi).truncatingRemainder(dividingBy: 360)), pins: pins)
                    next += 1
                }
            }
            for st in strips { save(st) }
        }
        func pins(_ s: [Sample]) -> [(float3, float4, Float)] {
            touches(s).map { ($0.at, $0.foot == 0 ? float4(1, 0.15, 0.1, 1) : float4(0.15, 0.35, 1, 1), 3) }
        }
        func evenly(_ a: Float, _ b: Float, _ n: Int) -> [Float] { (0..<n).map { a + (b - a) * Float($0) / Float(n) } }
        /// One whole stride (two steps) from the first left foot down after `after`.
        func cycle(_ s: [Sample], after: Float) -> (Float, Float)? {
            let left = touches(s).filter { $0.foot == 0 && $0.t >= after }
            guard left.count >= 2 else { return nil }
            return (left[0].t, left[1].t)
        }

        // MARK: the moves

        var strikePhases: [String: [Float]] = [:]
        for kind in Mech.Kind.allCases {
            let sp = kind.spec
            let tag = sp.name.lowercased()
            let tall = sp.hipHeight + sp.waist + 2.5 * Mech.size
            var head = "\n\(sp.name): walks \(fmt(sp.walkSpeed, 0)), runs \(fmt(sp.runSpeed, 0)), dashes \(fmt(sp.dashSpeed, 0)) m/s; "
            head += "hips \(fmt(sp.hipHeight)) m standing, legs \(fmt(sp.thigh + sp.shin)) m"
            say(head)
            let lane = float3(0, 0, 45)
            func walkCmd(_ fwd: Float, sprint: Bool = false) -> (Float, Mech) -> UserCmd? {
                { _, _ in
                    var c = UserCmd(yaw: 0, pitch: 0)
                    c.forward = fwd
                    c.sprint = sprint
                    return c
                }
            }

            // Steady walks and runs.
            let moves: [(String, Float, Bool, Float)] = [("walk", 1, false, 4.5), ("run", 1, true, 4.5), ("half", 0.5, false, 5)]
            for (name, fwd, sprint, secs) in moves {
                let s = play(kind, at: lane, yaw: 0, seconds: secs, camera: true, cmd: walkCmd(fwd, sprint: sprint))
                let steady = window(s, 2, secs)
                gaitLine(name, steady)
                strikePhases[tag, default: []] += hips(steady).strike
                if let ab = cycle(s, after: 2) {
                    let (a, b) = ab
                    let n = name == "half" ? 12 : 16
                    var list = [makeStrip("\(tag)_\(name)_side", times: evenly(a, b, n), camera: camera(.side, s, a, b, height: tall))]
                    if name != "half" { list.append(makeStrip("\(tag)_\(name)_behind", times: evenly(a, b, n), camera: camera(.behind, s, a, b, height: tall))) }
                    film(kind, at: lane, yaw: 0, seconds: b + 0.05, cmd: walkCmd(fwd, sprint: sprint), strips: list, pins: pins(s))
                }
            }

            // Starting and stopping.
            do {
                let go: (Float, Mech) -> UserCmd? = { t, _ in
                    var c = UserCmd(yaw: 0, pitch: 0)
                    c.forward = t < 1.6 ? 1 : 0
                    return c
                }
                let s = play(kind, at: lane, yaw: 0, seconds: 4, cmd: go)
                let a = feet(window(s, 0, 1.2)), b = feet(window(s, 1.6, 4))
                say("  start/stop  feet skate \(fmt(a.skate)) m starting (worst \(fmt(a.worst, 1)) m/s), \(fmt(b.skate)) m stopping (worst \(fmt(b.worst, 1)) m/s)")
                film(kind, at: lane, yaw: 0, seconds: 3.6, cmd: go,
                     strips: [makeStrip("\(tag)_startstop_side", times: evenly(0.1, 3.5, 16), camera: camera(.side, s, 0, 3.5, height: tall))], pins: pins(s))
            }

            // A quarter turn in place.
            do {
                let turn: (Float, Mech) -> UserCmd? = { t, _ in UserCmd(yaw: Float.pi / 2 * saturate(t / 0.4), pitch: 0) }
                let s = play(kind, at: float3(0, 0, 0), yaw: 0, seconds: 4, cmd: turn)
                let f = feet(s), l = legs(s), steps = touches(s).count
                let settle = s.last(where: { abs(wrapAngle($0.yaw - $0.legYaw)) > 0.15 })?.t ?? 0
                var a = "  turn 90°   legs ≤\(fmt(l.rate, 0))°/s, hull twisted ≤\(fmt(l.most, 0))°, \(fmt(l.end, 0))° at the end (within 9° by \(fmt(settle, 1)) s)  "
                a += "\(steps) steps, feet skate \(fmt(f.skate)) m (worst \(fmt(f.worst, 1)) m/s)"
                say(a)
                film(kind, at: float3(0, 0, 0), yaw: 0, seconds: 3.2, cmd: turn,
                     strips: [makeStrip("\(tag)_turn_high", times: evenly(0.1, 3.1, 12), camera: camera(.high, s, 0, 3, height: tall))], pins: pins(s))
            }

            // Strafing right, and a swap from right to left.
            do {
                let start = float3(0, 0, 35)
                let strafe: (Float, Mech) -> UserCmd? = { _, _ in
                    var c = UserCmd(yaw: 0, pitch: 0)
                    c.strafe = 1
                    return c
                }
                let s = play(kind, at: start, yaw: 0, seconds: 4, cmd: strafe)
                gaitLine("strafe", window(s, 1.5, 4))
                if let ab = cycle(s, after: 1.5) {
                    let (a, b) = ab
                    film(kind, at: start, yaw: 0, seconds: b + 0.05, cmd: strafe,
                         strips: [makeStrip("\(tag)_strafe_behind", times: evenly(a, b, 12), camera: camera(.behind, s, a, b, height: tall))], pins: pins(s))
                }
                let swap: (Float, Mech) -> UserCmd? = { t, _ in
                    var c = UserCmd(yaw: 0, pitch: 0)
                    c.strafe = t < 1.8 ? 1 : -1
                    return c
                }
                let w = play(kind, at: start, yaw: 0, seconds: 4.2, cmd: swap)
                let after = window(w, 1.8, 4.2)
                let f = feet(after), l = legs(after)
                say("  swap D→A   legs ≤\(fmt(l.rate, 0))°/s, hull twisted ≤\(fmt(l.most, 0))° over them, feet skate \(fmt(f.skate)) m (worst \(fmt(f.worst, 1)) m/s)")
                film(kind, at: start, yaw: 0, seconds: 3.4, cmd: swap,
                     strips: [makeStrip("\(tag)_swap_behind", times: evenly(1.7, 3.3, 12), camera: camera(.behind, w, 1.4, 3.3, height: tall))], pins: pins(w))
            }

            // A dash out of a run (SYLVARA flies instead).
            if kind != .sylvara {
                let dashAt: Float = 1.6
                let dash: (Float, Mech) -> UserCmd? = { t, _ in
                    var c = UserCmd(yaw: 0, pitch: 0)
                    c.forward = 1
                    c.sprint = true
                    c.jump = t >= dashAt && t < dashAt + dt * 1.5
                    return c
                }
                let s = play(kind, at: lane, yaw: 0, seconds: 3.4, camera: true, cmd: dash)
                let surge = window(s, dashAt, dashAt + 1.0)
                let f = feet(surge), b = hull(surge), c = cam(surge)
                let strideRate = ((surge.last?.stride ?? 0) - (surge.first?.stride ?? 0)) / .pi / Swift.max(0.01, (surge.last?.t ?? 1) - (surge.first?.t ?? 0))
                let crouch = sp.hipHeight - (surge.map(\.hipY).min() ?? sp.hipHeight)
                var a = "  dash       top \(fmt(surge.map(\.speed).max() ?? 0, 1)) m/s  \(fmt(strideRate, 1)) steps/s through it  "
                a += "lean \(fmt(b.lean.lo, 1))-\(fmt(b.lean.hi, 1))°  hips down \(fmt(crouch)) m  feet slide \(fmt(f.slide, 1)) m/s  "
                a += "camera fore-aft \(fmt(c.fore, 0)) cm, off aim ≤\(fmt(c.err, 2))°"
                say(a)
                film(kind, at: lane, yaw: 0, seconds: dashAt + 1.1, cmd: dash,
                     strips: [makeStrip("\(tag)_dash_side", times: evenly(dashAt - 0.1, dashAt + 1.0, 12), camera: camera(.left, s, dashAt - 0.1, dashAt + 1.0, height: tall))],
                     pins: pins(s))
            }

            // Off the platform, and down from the sky.
            do {
                let top = float3((ledge.x0 + ledge.x1) / 2, ledge.h, ledge.z1 - 6)
                let walk = walkCmd(1)
                let s = play(kind, at: top, yaw: 0, seconds: 6.5, camera: true, cmd: walk)
                var landAt: Float?, fall: Float = 0, up = false
                for k in 1..<s.count where landAt == nil {
                    let g1 = s[k].base.y - game.mechGround(s[k].base)
                    if g1 > 0.5 { up = true }
                    if up && g1 < 0.05 { landAt = s[k].t; fall = (s[Swift.max(k - 2, 0)].base.y - s[k - 1].base.y) / dt }
                }
                if let td = landAt {
                    let w = window(s, td, td + 1.5)
                    let before = window(s, td - 2.6, td - 1.6).map(\.hipY)
                    let walking = before.isEmpty ? sp.hipHeight : before.reduce(0, +) / Float(before.count)
                    let low = w.map(\.hipY).min() ?? walking
                    let back = w.first(where: { $0.t > td + 0.15 && abs($0.hipY - walking) < 0.1 })?.t ?? (td + 1.5)
                    let c = cam(window(s, td - 0.2, td + 1.0))
                    var a = "  ledge 8 m  lands at \(fmt(fall, 1)) m/s: hips \(fmt(walking - low)) m below walking, back by \(fmt(back - td)) s, "
                    a += "knees down to \(fmt(feet(w).knee.lo, 0))°  camera up-down \(fmt(c.up, 0)) cm, off aim ≤\(fmt(c.err, 2))°"
                    say(a)
                    film(kind, at: top, yaw: 0, seconds: td + 1.0, cmd: walk,
                         strips: [makeStrip("\(tag)_ledge_side", times: evenly(td - 0.35, td + 0.95, 12), camera: camera(.side, s, td - 0.6, td + 0.9, height: tall))],
                         pins: pins(window(s, td - 0.1, td + 2)))
                } else {
                    say("  ledge 8 m  never came down")
                }
                let none: (Float, Mech) -> UserCmd? = { _, _ in nil }
                let d = play(kind, at: float3(0, 0, -10), yaw: 0, seconds: Mech.dropTime + 1.6, falling: true, cmd: none)
                if let k = d.firstIndex(where: { $0.dropT <= 0 }), k > 0 {
                    let td = d[k].t
                    let speed = (d[Swift.max(k - 2, 0)].base.y - d[k - 1].base.y) / dt
                    let w = window(d, td, td + 1.5)
                    let low = w.map(\.hipY).min() ?? sp.hipHeight
                    say("  sky drop   lands at \(fmt(speed, 1)) m/s: hips down \(fmt(sp.hipHeight - low)) m, knees down to \(fmt(feet(w).knee.lo, 0))°")
                    film(kind, at: float3(0, 0, -10), yaw: 0, seconds: td + 1.0, falling: true, cmd: none,
                         strips: [makeStrip("\(tag)_drop_side", times: evenly(td - 0.3, td + 0.95, 12), camera: camera(.side, d, td, td + 1, height: tall))], pins: [])
                }
            }

            // The sword (the ANVIL's punch).
            if kind != .sylvara {
                let cut: (Float, Mech) -> UserCmd? = { t, _ in
                    var c = UserCmd(yaw: 0, pitch: 0)
                    c.drop = t < dt * 1.5
                    return c
                }
                let s = play(kind, at: float3(0, 0, 0), yaw: 0, seconds: 0.9, cmd: cut)
                var marks: [(float3, float4, Float)] = []
                if kind == .standard {
                    // Against each leg as posed: the blade a few hands thick.
                    var clear: [Float] = [.greatestFiniteMagnitude, .greatestFiniteMagnitude]
                    var clearAt: Float = 0
                    let rerun = newMech(kind, at: float3(0, 0, 0), yaw: 0)
                    var t: Float = 0
                    while t < 0.9 {
                        var c = UserCmd(yaw: 0, pitch: 0)
                        c.drop = t < dt * 0.5
                        game.mechSimulate(me, rerun, cmd: c, dt: dt)
                        game.updateMechs(dt: dt)
                        t += dt
                        let p = game.pose(of: rerun)
                        guard let b = blade(rerun, drawn(rerun)) else { continue }
                        for i in 0..<2 {
                            let parts: [(float3, float3, Float)] = [(p.hip[i], p.knee[i], sp.thighR), (p.knee[i], p.ankle[i], sp.shinR)]
                            for (a0, a1, r) in parts {
                                for q in 0...24 {
                                    let x = b.hinge + (b.tip - b.hinge) * (Float(q) / 24)
                                    let ab = a1 - a0
                                    let u = simd_clamp(dot(x - a0, ab) / Swift.max(dot(ab, ab), 1e-4), 0, 1)
                                    let d = length(x - (a0 + ab * u)) - r - 0.35
                                    if d < clear[i] {
                                        clear[i] = d
                                        if i == 1 { clearAt = t }
                                    }
                                }
                            }
                        }
                    }
                    if let st = s.first(where: { $0.swingT >= Mech.swingStrike }), let b = st.blade, let fl = st.flashAt {
                        let fwd = viewForward(yaw: st.yaw, pitch: 0), right = float3(cos(st.yaw), 0, -sin(st.yaw))
                        let rel = b.tip - st.base
                        var a = "  sword      blade tip at the strike \(fmt(dot(rel, fwd), 1)) m ahead, \(fmt(dot(rel, right), 1)) m right, \(fmt(rel.y, 1)) m up; "
                        a += "the flash \(fmt(length(fl - b.tip), 1)) m from it; blade clears the right leg by \(fmt(clear[1])) m (closest at \(fmt(clearAt)) s), "
                        a += "the left by \(fmt(clear[0])) m"
                        say(a)
                        marks = [(fl, float4(1, 0.85, 0.1, 1), 4), (b.tip, float4(0.2, 1, 0.3, 1), 2)]
                    }
                } else {
                    if let st = s.first(where: { $0.swingT >= Mech.swingStrike }) {
                        say("  punch      hips down \(fmt(sp.hipHeight - (s.map(\.hipY).min() ?? sp.hipHeight))) m; hull twist up to \(fmt(hull(s).twist * 2, 0))° across; strike at \(fmt(st.t)) s")
                    }
                }
                film(kind, at: float3(0, 0, 0), yaw: 0, seconds: 0.85, cmd: cut,
                     strips: [makeStrip("\(tag)_\(kind == .standard ? "sword" : "punch")_left", times: evenly(0.05, 0.8, 12), camera: camera(.left, s, 0, 0.8, height: tall)),
                              makeStrip("\(tag)_\(kind == .standard ? "sword" : "punch")_front", times: evenly(0.05, 0.8, 12), camera: camera(.front, s, 0, 0.8, height: tall))],
                     pins: marks)
            }

            // Firing: the main gun held, then the rockets (SYLVARA: its rifle's charge and the shot).
            do {
                let shotAt: Float = kind == .sylvara ? Mech.chargeTime : 1.3
                let fire: (Float, Mech) -> UserCmd? = { t, _ in
                    var c = UserCmd(yaw: 0, pitch: -0.05)
                    if kind == .sylvara { c.fire = t < 0.1 } else {
                        c.fire = t < 1.2
                        c.grenade = t >= 1.3 && t < 1.3 + dt * 1.5
                    }
                    return c
                }
                let s = play(kind, at: float3(0, 0, 0), yaw: 0, seconds: shotAt + 1.3, camera: true, cmd: fire)
                let gun = window(s, 0.2, 1.2), after = window(s, shotAt, shotAt + 1)
                func range(_ w: [Sample]) -> Float {
                    guard let a = w.first else { return 0 }
                    return (w.map { length($0.muzzle - a.muzzle) }.max() ?? 0) * 100
                }
                let flashes = gun.filter(\.flash).count
                let c1 = cam(gun), c2 = cam(after)
                let gunName = kind == .sylvara ? "rifle" : "main gun"
                var a = "  firing     \(gunName) muzzle moves \(fmt(range(kind == .sylvara ? after : gun), 0)) cm"
                if kind == .standard { a += ", flash on \(flashes) of \(gun.count) frames" }
                let after2 = hull(after)
                a += "  \(kind == .sylvara ? "shot" : "rockets"): muzzle \(fmt(range(after), 0)) cm, hull lean \(fmt(after2.lean.lo, 1))-\(fmt(after2.lean.hi, 1))°  "
                a += "camera fore-aft \(fmt(c1.fore, 0))/\(fmt(c2.fore, 0)) cm, off aim ≤\(fmt(Swift.max(c1.err, c2.err), 2))°"
                say(a)
                film(kind, at: float3(0, 0, 0), yaw: 0, seconds: shotAt + 0.9, cmd: fire,
                     strips: [makeStrip("\(tag)_fire_side", times: evenly(shotAt - 0.1, shotAt + 0.8, 12), camera: camera(.side, s, 0, shotAt + 0.8, height: tall))], pins: [])
            }

            // Hit: a cannon round's worth, then a punch's.
            do {
                let hit: (Float, Mech) -> UserCmd? = { t, m in
                    if abs(t - 0.5) < dt * 0.5 { game.damageMech(m, 60, by: nil, at: m.pos + float3(0, m.spec.hipHeight, 0)) }
                    if abs(t - 1.5) < dt * 0.5 { game.damageMech(m, 3000, by: nil, at: m.pos + float3(0, m.spec.hipHeight, 0)) }
                    return UserCmd(yaw: 0, pitch: 0)
                }
                let s = play(kind, at: float3(0, 0, 0), yaw: 0, seconds: 2.6, camera: true, cmd: hit)
                func jolt(_ w: [Sample]) -> Float {
                    guard let a = w.first else { return 0 }
                    return (w.map { length($0.torso.transformPoint(float3(0, 2 * Mech.size, 0)) - a.torso.transformPoint(float3(0, 2 * Mech.size, 0))) }.max() ?? 0) * 100
                }
                let small = window(s, 0.45, 1.4), big = window(s, 1.45, 2.6)
                var a = "  hit        60: hull top moves \(fmt(jolt(small), 0)) cm, shake \(fmt(small.map(\.shake).max() ?? 0)); "
                a += "3000: \(fmt(jolt(big), 0)) cm, shake \(fmt(big.map(\.shake).max() ?? 0))"
                say(a)
            }
        }

        say("\nWhere each foot comes down, off kπ of the stride (walks and runs):")
        for (k, v) in strikePhases.sorted(by: { $0.key < $1.key }) {
            let mean = v.isEmpty ? 0 : v.reduce(0, +) / Float(v.count)
            say("  \(k): mean \(fmt(mean, 1))°, from \(fmt(v.min() ?? 0, 1))° to \(fmt(v.max() ?? 0, 1))° over \(v.count) footfalls")
        }
        try? report.write(toFile: "\(directory)/gait.txt", atomically: true, encoding: .utf8)
    }
}
