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
        /// Each foot: whether it bears the weight (its stride says it is down), and how far its sole is over the ground
        /// under it, at its lowest and highest point (below 0: into the ground).
        var down = [false, false]
        var gapLo: [Float] = [0, 0]
        var gapHi: [Float] = [0, 0]
        /// The rifle's (the main gun's) muzzle in the world, and where it would be without the kicks drawn on top
        /// (`Mech.addKicks`); which way the right arm points; how much armour is left.
        var muzzleW = float3.zero
        var muzzleBare = float3.zero
        /// How far the hips roll, the right one up (degrees).
        var hipRoll: Float = 0
        var armFwd = float3.zero
        var health: Float = 1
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
        // Ground that isn't level, clear of the course: the side of a hill rising east at 20° to a top 14 m up, wide
        // enough to walk up, down and across; a flight of steps up onto a platform and down off it; and a kerb.
        let slope = (x0: Float(-160), z0: Float(120), z1: Float(240), degrees: Float(20), top: Float(14))
        let slopeEnd = slope.x0 + slope.top / tan(slope.degrees * .pi / 180)
        let hills = Terrain(area: AABB(min: float3(-300, 0, -300), max: float3(300, 0, 300)), cell: 2) { x, z in
            var h = ProvingGround.height(x, z)
            if z >= slope.z0 && z <= slope.z1 { h = Swift.max(h, Swift.min(slope.top, Swift.max(0, (x - slope.x0) * tan(slope.degrees * .pi / 180)))) }
            return h
        }
        let cover = map.groundCover
        map.terrain = hills
        map.groundCover = { x, z in hills.normal(x, z).y < 0.99 ? .dirt : (cover?(x, z) ?? .lawn) }
        let stairs = (x0: Float(-20), x1: Float(20), z: Float(-105), rise: Float(0.5), tread: Float(4), count: 5, top: Float(12))
        for i in 0..<stairs.count {
            map.b(stairs.x0, stairs.x1, stairs.z - stairs.tread * Float(i + 1), stairs.z - stairs.tread * Float(i), 0, stairs.rise * Float(i + 1), .concrete)
        }
        let landing = stairs.z - stairs.tread * Float(stairs.count)
        map.b(stairs.x0, stairs.x1, landing - stairs.top, landing, 0, stairs.rise * Float(stairs.count), .concrete)
        for i in 0..<(stairs.count - 1) {
            let z1 = landing - stairs.top - stairs.tread * Float(i)
            map.b(stairs.x0, stairs.x1, z1 - stairs.tread, z1, 0, stairs.rise * Float(stairs.count - 1 - i), .concrete)
        }
        let stairsEnd = landing - stairs.top - stairs.tread * Float(stairs.count - 1)
        let kerb = (x0: Float(45), x1: Float(75), z0: Float(-140), z1: Float(-110), h: Float(0.35))
        map.b(kerb.x0, kerb.x1, kerb.z0, kerb.z1, 0, kerb.h, .concrete)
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
        /// The ground right under a point, as a mech stands on it: the land, or the top of something big no higher than
        /// it steps (`Game.mechGround` without its reach round the point).
        func floorAt(_ x: Float, _ z: Float, top: Float) -> Float {
            var y = game.world.terrain?.height(x, z) ?? 0
            game.world.eachSolidIndex(x0: x, x1: x, z0: z, z1: z) { i in
                let s = game.world.solids[i]
                guard s.max.y <= top, s.max.y > y, x >= s.min.x, x <= s.max.x, z >= s.min.z, z <= s.max.z,
                      Swift.max(s.max.x - s.min.x, s.max.z - s.min.z) >= Mech.trample, game.world.solidTags[i] != SolidTag.tree,
                      game.world.solidTags[i] != SolidTag.piece else { return }
                y = s.max.y
            }
            return y
        }
        /// Whether a foot bears the weight now, as its stride has it.
        func isDown(_ m: Mech, _ i: Int) -> Bool { m.footDown(i) }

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
                // Each sole at its middle and four corners, against the ground right under each point.
                let sole = sp.sole, top = m.pos.y + Mech.step + 0.1
                let corners: [float2] = [.zero, float2(-0.9 * sole.half, -0.9 * sole.toe), float2(0.9 * sole.half, -0.9 * sole.toe),
                                         float2(-0.9 * sole.half, 0.9 * sole.heel), float2(0.9 * sole.half, 0.9 * sole.heel)]
                for i in 0..<2 {
                    var lo = Float.greatestFiniteMagnitude, hi = -Float.greatestFiniteMagnitude
                    for c in corners {
                        let q = pose.foot[i].transformPoint(float3(c.x, -sp.ankle, c.y))
                        let gap = q.y - floorAt(q.x, q.z, top: top)
                        lo = Swift.min(lo, gap)
                        hi = Swift.max(hi, gap)
                    }
                    s.gapLo[i] = lo
                    s.gapHi[i] = hi
                    s.down[i] = isDown(m, i)
                }
                s.muzzleW = m.gunMuzzle(look)
                s.muzzleBare = m.gunMuzzle(pose)
                let across = pose.hip[1] - pose.hip[0]
                s.hipRoll = atan2(across.y, length(float2(across.x, across.z))) * 180 / .pi
                s.armFwd = look.armR.transformDir(float3(0, 0, -1))
                s.health = m.health / m.maxHealth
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

        /// Feet on uneven ground, while they bear the weight (as the stride has it): how fast they slide, how far into the
        /// ground a sole goes at its deepest, and how far its lowest point is over the ground (floating); and the least a
        /// swinging sole clears the ground by (below 0: through it).
        func soles(_ s: [Sample]) -> (slide: Float, worst: Float, into: Float, float: Float, floatMean: Float, clear: Float) {
            var speeds: [Float] = [], worst: Float = 0, into: Float = 0, up: Float = 0, ups: [Float] = []
            var clear = Float.greatestFiniteMagnitude
            for k in s.indices {
                for i in 0..<2 {
                    guard s[k].down[i] else {
                        clear = Swift.min(clear, s[k].gapLo[i])
                        continue
                    }
                    into = Swift.max(into, -s[k].gapLo[i])
                    up = Swift.max(up, s[k].gapLo[i])
                    ups.append(Swift.max(0, s[k].gapLo[i]))
                    guard k > 0, s[k - 1].down[i] else { continue }
                    let d = length(float2(s[k].sole[i].x - s[k - 1].sole[i].x, s[k].sole[i].z - s[k - 1].sole[i].z)) / dt
                    speeds.append(d)
                    worst = Swift.max(worst, d)
                }
            }
            func mean(_ v: [Float]) -> Float { v.isEmpty ? 0 : v.reduce(0, +) / Float(v.count) }
            return (mean(speeds), worst, into, up, mean(ups), clear == .greatestFiniteMagnitude ? 0 : clear)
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
                let a2 = soles(window(s, 0, 1.2)), b2 = soles(window(s, 1.6, 4))
                say("  start/stop  feet skate \(fmt(a.skate)) m starting (worst \(fmt(a.worst, 1)) m/s), \(fmt(b.skate)) m stopping (worst \(fmt(b.worst, 1)) m/s)")
                // The first foot up, the steps it takes once told to stop, when its feet are last moving, and how it
                // stands at the end: its feet apart along its legs and across them.
                let firstUp = s.first(where: { !$0.down[0] || !$0.down[1] })?.t ?? 0
                let stops = touches(window(s, 1.6, 4)).count
                var still: Float = 1.6
                for k in 1..<s.count where s[k].t > 1.6 {
                    if (0..<2).contains(where: { length(s[k].sole[$0] - s[k - 1].sole[$0]) > 0.004 }) { still = s[k].t }
                }
                let end = s[s.count - 1]
                let fwd = float3(-sin(end.legYaw), 0, -cos(end.legYaw))
                let apart = end.sole[0] - end.sole[1]
                var a3 = "             planted feet slide \(fmt(a2.slide)) m/s on average starting (worst \(fmt(a2.worst, 1))), \(fmt(b2.slide)) stopping (worst \(fmt(b2.worst, 1)))  "
                a3 += "first foot up at \(fmt(firstUp)) s; \(stops) steps after letting go, still by \(fmt(still)) s; "
                a3 += "stands with its feet \(fmt(abs(dot(apart, fwd)))) m apart along its legs, \(fmt(abs(dot(apart, end.right)))) m across  "
                a3 += "knees \(fmt(a.knee.lo, 0))-\(fmt(a.knee.hi, 0))° / \(fmt(b.knee.lo, 0))-\(fmt(b.knee.hi, 0))°  full reach \(fmt(a.reach * 100, 0))% / \(fmt(b.reach * 100, 0))%"
                say(a3)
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
                if kind == .sylvara, let pre = s.last(where: { $0.t < shotAt - 0.05 }), let stand = s.first {
                    // The shot's kick in the world: how far the hull's chest and the muzzle go from where they were
                    // braced, how far the rifle pitches up, and when they are back; and the brace over the charge.
                    let w = window(s, shotAt - 0.05, shotAt + 1.2)
                    let chest = float3(0, 0.6 * Mech.size, 0)
                    let hullBack = w.map { length($0.torso.transformPoint(chest) - pre.torso.transformPoint(chest)) }.max() ?? 0
                    let muzzle = w.map { length($0.muzzleW - pre.muzzleW) }
                    let most = muzzle.max() ?? 0
                    let rise = w.map { deg(asin(simd_clamp($0.armFwd.y, -1, 1)) - asin(simd_clamp(pre.armFwd.y, -1, 1))) }.max() ?? 0
                    let peak = muzzle.indices.max(by: { muzzle[$0] < muzzle[$1] }) ?? 0
                    // Back: the kick alone (what is drawn on top of the pose) within a tenth of its most, while the
                    // brace eases off under it.
                    let kick = w.map { length($0.muzzleW - $0.muzzleBare) }
                    let kickMost = kick.max() ?? 0
                    let back = w.indices.first(where: { $0 > peak && kick[$0] < 0.1 * kickMost }).map { w[$0].t } ?? (w.last?.t ?? shotAt)
                    let braced = window(s, 0.6, shotAt - 0.1)
                    let hipsDown = stand.hipY - (braced.map(\.hipY).min() ?? stand.hipY)
                    let bow = hull(braced).lean.hi - hull([stand]).lean.hi
                    var k = "  kick       hull's chest moves \(fmt(hullBack * 100, 0)) cm, the muzzle \(fmt(most * 100, 0)) cm, the rifle up \(fmt(rise, 1))°; "
                    k += "furthest at \(fmt(w[peak].t - shotAt)) s, back within a tenth by \(fmt(back - shotAt)) s; "
                    k += "braced over the charge: hips down \(fmt(hipsDown)) m, bowed \(fmt(bow, 1))° further"
                    say(k)
                }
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

            // Uneven ground: up and down the side of the hill, across it, up and down the steps, and over the kerb.
            do {
                let pace = Swift.max(sp.walkSpeed, 1)
                func walk(_ yaw: Float) -> (Float, Mech) -> UserCmd? {
                    { _, _ in
                        var c = UserCmd(yaw: yaw, pitch: 0)
                        c.forward = 1
                        return c
                    }
                }
                let mid = (slope.z0 + slope.z1) / 2
                let onSlope: (float3) -> Bool = { $0.x > slope.x0 + 6 && $0.x < slopeEnd - 6 && $0.z > slope.z0 + 8 && $0.z < slope.z1 - 8 }
                let onStairs: (float3) -> Bool = { $0.z < stairs.z + 2 && $0.z > stairsEnd - 2 }
                let onKerb: (float3) -> Bool = { $0.z < kerb.z1 + 6 && $0.z > kerb.z0 - 6 }
                let across = slope.x0 + (slopeEnd - slope.x0) / 2
                let walks: [(String, float3, Float, Float, (float3) -> Bool, View)] = [
                    ("up 20°", float3(slope.x0 - 12, 0, mid), -.pi / 2, (slopeEnd - slope.x0 + 18) / pace, onSlope, .side),
                    ("down 20°", float3(slopeEnd + 10, slope.top, mid), .pi / 2, (slopeEnd - slope.x0 + 18) / pace, onSlope, .side),
                    ("across", float3(across, 0, slope.z1 - 10), 0, 70 / pace, onSlope, .behind),
                    ("steps", float3(0, 0, stairs.z + 8), 0, (stairs.z + 14 - stairsEnd) / pace, onStairs, .side),
                    ("kerb", float3((kerb.x0 + kerb.x1) / 2, 0, kerb.z1 + 10), 0, (kerb.z1 - kerb.z0 + 22) / pace, onKerb, .side),
                ]
                for (name, at, yaw, secs, on, view) in walks {
                    let s = play(kind, at: at, yaw: yaw, seconds: secs, cmd: walk(yaw))
                    let w = s.filter { on($0.base) && $0.t > 0.8 }
                    guard w.count > 20 else { say("  \(name.padding(toLength: 10, withPad: " ", startingAt: 0)) never got onto it"); continue }
                    let f = feet(w), o = soles(w), b = hull(w), h = spread(w.map(\.hipY))
                    var line = "  " + name.padding(toLength: 10, withPad: " ", startingAt: 0)
                    line += " slide \(fmt(o.slide)) m/s (worst \(fmt(o.worst, 1)))  soles down: into the ground ≤\(fmt(o.into)) m, lowest point up ≤\(fmt(o.float)) m "
                    line += "(mean \(fmt(o.floatMean))); swinging, clear of it by ≥\(fmt(o.clear)) m  knees \(fmt(f.knee.lo, 0))-\(fmt(f.knee.hi, 0))°  "
                    line += "full reach \(fmt(f.reach * 100, 0))%  hips \(fmt(h.lo))-\(fmt(h.hi)) m over the ground under it  lean \(fmt(b.lean.lo, 1))-\(fmt(b.lean.hi, 1))°  "
                    line += "roll ±\(fmt(b.roll, 1))°"
                    // The knees of feet that are down, and of feet swinging; how far the hips roll (the right one up).
                    var downK: [Float] = [], upK: [Float] = []
                    for x in w { for i in 0..<2 { if x.down[i] { downK.append(x.knee[i]) } else { upK.append(x.knee[i]) } } }
                    let r = spread(w.map(\.hipRoll))
                    line += "  knees down \(fmt(downK.min() ?? 0, 0))-\(fmt(downK.max() ?? 0, 0))°, swinging ≥\(fmt(upK.min() ?? 0, 0))°  hips rolled \(fmt(r.lo, 1))-\(fmt(r.hi, 1))°"
                    say(line)
                    let a = w[0].t, z = w[w.count - 1].t
                    let c = (a + z) / 2
                    let tag2 = name.split(separator: " ").first.map(String.init) ?? name
                    film(kind, at: at, yaw: yaw, seconds: c + 0.65, cmd: walk(yaw),
                         strips: [makeStrip("\(tag)_\(tag2)_\(view.rawValue)", times: evenly(c - 0.6, c + 0.6, 12), camera: camera(view, s, c - 0.6, c + 0.6, height: tall))],
                         pins: pins(window(s, c - 1.2, c + 1.2)))
                }
            }

            // Limping, its armour low: walking at a quarter of it, and at a tenth.
            for share: Float in [0.25, 0.1] {
                let s = play(kind, at: lane, yaw: 0, seconds: 6.5, camera: true, prepare: { $0.health = $0.maxHealth * share }, cmd: walkCmd(1))
                let ww = window(s, 2, 6.5)
                gaitLine("limp \(fmt(share * 100, 0))%", ww)
                // Time alone and the roll over whole strides only, from a left foot down to a left foot down.
                let lefts = touches(ww).filter { $0.foot == 0 }
                let from = lefts.first?.t ?? 2, to = lefts.count >= 2 ? lefts[lefts.count - 1].t - dt * 0.5 : 6.5
                // Each foot: how long it is down at a time, and alone; the hips' lowest while it is down; the hull's
                // roll then (to the right, +).
                var downFor: [[Float]] = [[], []], alone: [Float] = [0, 0], lowest: [Float] = [9e9, 9e9], rollAt: [[Float]] = [[], []]
                // A stance counts once it is seen from its start to its end.
                var run: [Float?] = [nil, nil]
                for x in ww {
                    let r = x.torso.transformDir(float3(1, 0, 0))
                    let whole = x.t >= from && x.t <= to
                    for i in 0..<2 {
                        if x.down[i] {
                            if let d = run[i] { run[i] = d + dt }
                            lowest[i] = Swift.min(lowest[i], x.hipY)
                            if whole {
                                rollAt[i].append(deg(asin(simd_clamp(-r.y, -1, 1))))
                                if !x.down[1 - i] { alone[i] += dt }
                            }
                        } else {
                            if let d = run[i], d > 0 { downFor[i].append(d) }
                            run[i] = 0
                        }
                    }
                }
                func mean(_ v: [Float]) -> Float { v.isEmpty ? 0 : v.reduce(0, +) / Float(v.count) }
                var l = "             left foot down \(fmt(mean(downFor[0]))) s at a time, right \(fmt(mean(downFor[1]))) s; "
                l += "each alone \(fmt(alone[0])) / \(fmt(alone[1])) s over \(Swift.max(lefts.count - 1, 0)) strides; hips lowest \(fmt(lowest[0])) / \(fmt(lowest[1])) m; "
                l += "hull rolled \(fmt(mean(rollAt[0]), 1))° / \(fmt(mean(rollAt[1]), 1))° on average (right +)"
                say(l)
                if share < 0.2, let ab = cycle(s, after: 2) {
                    let (a, b) = ab
                    film(kind, at: lane, yaw: 0, seconds: b + 0.05, prepare: { $0.health = $0.maxHealth * share }, cmd: walkCmd(1),
                         strips: [makeStrip("\(tag)_limp_behind", times: evenly(a, b, 12), camera: camera(.behind, s, a, b, height: tall)),
                                  makeStrip("\(tag)_limp_side", times: evenly(a, b, 12), camera: camera(.side, s, a, b, height: tall))], pins: pins(s))
                }
            }

            // SYLVARA's barrel roll, high over the ground: how far its feet swing out through it from where they hang
            // with the body, how far they go round, and how close its legs come to its arms, rifle and wings.
            if kind == .sylvara {
                let rollAt: Float = 2.2
                let fly: (Float, Mech) -> UserCmd? = { t, _ in
                    var c = UserCmd(yaw: 0, pitch: 0)
                    c.jump = t < 1.6
                    c.roll = abs(t - rollAt) < dt * 0.5 ? 1 : 0
                    return c
                }
                var hang: [float3] = [.zero, .zero], swing: Float = 0, round: Float = 0, last: [float3]?
                var nearArms = Float.greatestFiniteMagnitude, nearWings = Float.greatestFiniteMagnitude
                var nearArms0 = Float.greatestFiniteMagnitude, nearWings0 = Float.greatestFiniteMagnitude
                var height: Float = 0
                func segments(_ a0: float3, _ a1: float3, _ b0: float3, _ b1: float3) -> Float {
                    // The closest two points of two segments, sampled finely enough for capsules this size.
                    var best = Float.greatestFiniteMagnitude
                    for u in 0...16 {
                        let p = a0 + (a1 - a0) * (Float(u) / 16)
                        let ab = b1 - b0
                        let v = simd_clamp(dot(p - b0, ab) / Swift.max(dot(ab, ab), 1e-6), 0, 1)
                        best = Swift.min(best, length(p - (b0 + ab * v)))
                    }
                    return best
                }
                let s = play(kind, at: float3(0, 0, -10), yaw: 0, seconds: rollAt + Mech.rollTime + 0.3, cmd: fly) { t, m in
                    let p = drawn(m)
                    let yaw = m.yaw
                    let r = float3(cos(yaw), 0, -sin(yaw)), f = float3(-sin(yaw), 0, -cos(yaw))
                    func local(_ q: float3) -> float3 { let d = q - m.shownPos; return float3(dot(d, r), d.y, dot(d, f)) }
                    let feet = [local(p.ankle[0]), local(p.ankle[1])]
                    let shapes = m.shapes(p)
                    let legs = [10, 11, 12, 15, 16, 17], arms = [3, 4, 5, 6, 7], wings = [8, 9, 13, 14]
                    func near(_ group: [Int]) -> Float {
                        var best = Float.greatestFiniteMagnitude
                        for a in legs { for b in group { best = Swift.min(best, segments(shapes[a].a, shapes[a].b, shapes[b].a, shapes[b].b) - shapes[a].r - shapes[b].r) } }
                        return best
                    }
                    if t < rollAt - dt {
                        hang = feet
                        nearArms0 = near(arms)
                        nearWings0 = near(wings)
                        height = m.shownPos.y - game.mechGround(m.shownPos)
                    } else if m.rollT > 0 {
                        for i in 0..<2 { swing = Swift.max(swing, length(feet[i] - hang[i])) }
                        if let l = last { round += Swift.max(length(feet[0] - l[0]), length(feet[1] - l[1])) }
                        last = feet
                        nearArms = Swift.min(nearArms, near(arms))
                        nearWings = Swift.min(nearWings, near(wings))
                    }
                }
                var a = "  roll       \(fmt(height, 1)) m up: its feet swing up to \(fmt(swing, 1)) m from where they hang and go \(fmt(round, 1)) m round; "
                a += "its legs come within \(fmt(nearArms)) m of its arms and rifle (\(fmt(nearArms0)) hanging) and \(fmt(nearWings)) m of its wings (\(fmt(nearWings0)))"
                say(a)
                film(kind, at: float3(0, 0, -10), yaw: 0, seconds: rollAt + Mech.rollTime + 0.1, cmd: fly,
                     strips: [makeStrip("\(tag)_roll_behind", times: evenly(rollAt - 0.05, rollAt + Mech.rollTime, 12), camera: camera(.behind, s, rollAt - 0.1, rollAt + Mech.rollTime, height: tall)),
                              makeStrip("\(tag)_roll_side", times: evenly(rollAt - 0.05, rollAt + Mech.rollTime, 12), camera: camera(.side, s, rollAt - 0.1, rollAt + Mech.rollTime, height: tall))],
                     pins: [])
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
