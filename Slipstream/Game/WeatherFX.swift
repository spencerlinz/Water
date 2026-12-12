import Foundation
import simd

/// What the weather draws besides its light (`Weather.swift`): rain round the eye, splashes where it lands, lightning
/// (its flash lights the scene as the sun does while it lasts, and close strikes show their bolt), and, at night, which
/// of the city's street lights are near enough to light what is drawn. Only for the picture and the sound: it keeps its
/// own random numbers and touches nothing the simulation goes by.
final class WeatherFX {
    private var rng = WeatherRandom(state: UInt64(truncatingIfNeeded: Int64(Date().timeIntervalSince1970 * 1000)))
    /// Its own clock: the rain falls and the lightning comes by it.
    private(set) var clock: Float = 0

    /// Lightning strikes whose thunder is on its way, by how far off they were: taken by whoever plays the sound.
    var thunder: [Float] = []
    /// Whether the eye is under a roof (the rain heard muffled).
    private(set) var sheltered = false

    // MARK: per frame

    /// Adds this frame's weather to `f`. `lampLit` says whether the street light of that index is standing and lit.
    func build(into f: RenderFrame, environment e: MapEnvironment, world: World, city: CityModel?, eye: float3, dt: Float,
               lampLit: (Int) -> Bool = { _ in true }) {
        clock += dt
        if world !== roofWorld {
            roofs.removeAll(keepingCapacity: true)
            roofWorld = world
        }
        roofBudget = 500
        sheltered = roofTop(eye.x, eye.z, eye: eye) > eye.y + 0.5
        if e.lightning {
            stepLightning(f, e, eye: eye, dt: dt)
        } else {
            strike = nil
        }
        if e.rain > 0 {
            addRain(f, e, world: world, eye: eye)
        }
        if e.cityLights >= 0.5, let lights = city?.structure?.lights {
            addLamps(f, lights.all, eye: eye, strength: e.cityLights, lampLit: lampLit)
        }
    }

    // MARK: the rain

    /// The highest thing over each square metre near the eye: rain stops there. Found as it is wanted, a few hundred a
    /// frame, and kept while the map is.
    private var roofs: [SIMD2<Int32>: Float] = [:]
    private weak var roofWorld: World?
    private var roofBudget = 0

    private func roofTop(_ x: Float, _ z: Float, eye: float3) -> Float {
        let key = SIMD2<Int32>(Int32(floor(x)), Int32(floor(z)))
        if let h = roofs[key] { return h }
        guard roofBudget > 0, let w = roofWorld else { return -.infinity }
        roofBudget -= 1
        let h = w.groundHeight(at: float3(Float(key.x) + 0.5, Swift.max(eye.y + 80, 400), Float(key.y) + 0.5))
        roofs[key] = h
        if roofs.count > 60000 { roofs.removeAll(keepingCapacity: true) }
        return h
    }

    private static let rainReach: Float = 18
    private static let rainAbove: Float = 14, rainBelow: Float = 9

    private func addRain(_ f: RenderFrame, _ e: MapEnvironment, world: World, eye: float3) {
        let R = WeatherFX.rainReach, span = WeatherFX.rainAbove + WeatherFX.rainBelow
        let count = Int(5600 * e.rain)
        let wind = e.lightning ? float3(2.6, 0, 1.2) : float3(0.9, 0, 0.4)
        let flash = f.lightning.w
        // The drops catch the sky's light: grey, a little blue; brighter in a flash.
        let lit = (e.fogColor * 1.6 + float3(0.12, 0.13, 0.15)) * e.ambient * (1 + flash * 2.5)
        let forward = viewForward(f)
        var p = WeatherRandom(state: 0x5EED_0F_4A1)
        for _ in 0..<count {
            let hx = p.float(), hz = p.float(), hy = p.float(), hv = p.float()
            let speed = 8.2 + 2.2 * hv
            let vel = float3(wind.x, -speed, wind.z)
            // Each drop keeps its place in a grid that wraps round the eye, falling through its column over and over.
            let fall = (clock * speed + hy * span).truncatingRemainder(dividingBy: span)
            let y = eye.y + WeatherFX.rainAbove - fall
            let drift = wind * (fall / speed)
            var x = hx * 2 * R + drift.x, z = hz * 2 * R + drift.z
            x = eye.x + wrap(x - eye.x, 2 * R)
            z = eye.z + wrap(z - eye.z, 2 * R)
            let head = float3(x, y, z)
            let toward = head - eye
            let d = length(toward)
            // Behind the eye or right on it: not seen.
            if d < 0.35 || dot(toward, forward) < -0.2 * d { continue }
            if y < roofTop(x, z, eye: eye) { continue }
            let tail = head - vel * 0.05
            // A streak a pixel or so wide however far: wider and fainter further off, fading out at the edge.
            let width = Swift.max(0.007, d * 0.0011)
            let fade = (1 - smoothstep(R * 0.55, R, d)) * Swift.min(1, d / 1.2)
            let a = 0.24 * fade * (0.007 / width).squareRoot() * (0.55 + 0.45 * hv)
            if a < 0.004 { continue }
            streak(f, tail, head, eye: eye, width: width, color: float4(lit * a, a))
        }
        // Splashes where it lands: a little burst of spray, a frame each, all round near the eye.
        let splashes = Int(260 * e.rain)
        for _ in 0..<splashes {
            let ang = rng.range(0, 2 * .pi), r = 11 * rng.float().squareRoot()
            let x = eye.x + cos(ang) * r, z = eye.z + sin(ang) * r
            let top = roofTop(x, z, eye: eye)
            guard top.isFinite, top < eye.y + 1 else { continue }
            let at = float3(x, top + 0.02, z)
            let toEye = eye - at
            if dot(-toEye, forward) < 0 { continue }
            let s = rng.range(0.025, 0.06)
            let a = 0.13 * (1 - r / 11)
            let c = lit * 1.2
            // A little crown of spray out and up from where it hit.
            let out = rng.range(0, 2 * .pi)
            for k in 0..<3 {
                let o = out + Float(k) * 2.1
                let tip = at + float3(cos(o) * s * 0.8, s, sin(o) * s * 0.8)
                streak(f, at, tip, eye: eye, width: 0.005, color: float4(c * a, a))
            }
        }
    }

    private func wrap(_ v: Float, _ m: Float) -> Float { v - m * (v / m).rounded() }

    private func viewForward(_ f: RenderFrame) -> float3 { Slipstream.viewForward(yaw: f.yaw, pitch: f.pitch) }

    /// A streak from `a` to `b` facing the eye (`Effects.build`'s tracers' way): the particle shader's streak mask.
    private func streak(_ f: RenderFrame, _ a: float3, _ b: float3, eye: float3, width: Float, color: float4) {
        let dir = b - a
        let len = length(dir)
        guard len > 1e-4 else { return }
        var side = cross(dir / len, eye - a)
        let sl = length(side)
        guard sl > 1e-5 else { return }
        side = side / sl * width
        let p0 = a + side, p1 = b + side, p2 = b - side, p3 = a - side
        func v(_ p: float3, _ u: Float, _ w: Float) -> ParticleVertex {
            ParticleVertex(px: p.x, py: p.y, pz: p.z, u: u, v: w, mode: 1, r: color.x, g: color.y, b: color.z, a: color.w)
        }
        f.particles.append(contentsOf: [v(p0, 0, 0), v(p1, 1, 0), v(p2, 1, 1), v(p0, 0, 0), v(p2, 1, 1), v(p3, 0, 1)])
    }

    // MARK: lightning

    struct Strike {
        /// Seconds since it began.
        var age: Float = 0
        /// Each return stroke: when, how bright, how fast it dies.
        var pulses: [(at: Float, amp: Float, decay: Float)] = []
        /// Where it comes down, and how far that is from the eye.
        var ground = float3.zero
        var distance: Float = 1000
        /// How bright it is here, 0 to 1 and a little over for one close by.
        var strength: Float = 1
        /// Its bolt (nil for a flash inside the cloud): the main channel and its branches, each a run of points.
        var bolt: [[float3]]?

        func brightness() -> Float {
            var w: Float = 0
            for p in pulses where age >= p.at { w += p.amp * exp(-(age - p.at) / p.decay) }
            return w * strength
        }
        var over: Bool { age > (pulses.last?.at ?? 0) + 0.7 }
    }

    private(set) var strike: Strike?
    private var nextStrike: Float = -1

    private func stepLightning(_ f: RenderFrame, _ e: MapEnvironment, eye: float3, dt: Float) {
        if nextStrike < 0 { nextStrike = clock + rng.range(3, 8) }
        if clock >= nextStrike, strike == nil {
            let a = rng.range(0, 2 * .pi)
            // Most far off, now and then close.
            let distance = 250 * pow(16, rng.float())
            let ground = eye + float3(cos(a) * distance, 0, sin(a) * distance)
            begin(at: float3(ground.x, eye.y - 1.5, ground.z), distance: distance, bolt: rng.float() < 0.6, eye: eye)
            nextStrike = clock + rng.range(6, 22)
        }
        guard var s = strike else { return }
        s.age += dt
        strike = s.over ? nil : s
        if strike == nil { return }
        show(s, f, e, eye: eye)
    }

    /// A strike `distance` metres off at `ground`, now: its flash, its bolt if `bolt`, and its thunder.
    func begin(at ground: float3, distance: Float, bolt: Bool, eye: float3) {
        var s = Strike()
        s.ground = ground
        s.distance = distance
        s.strength = Swift.min(1.3, 0.25 + 1.1 * (700 / Swift.max(distance, 200)).squareRoot() * 0.55) * (bolt ? 1 : 0.6)
        var t: Float = 0
        s.pulses.append((0, 1, 0.05))
        for _ in 0..<Int(rng.range(1, 4.99)) {
            t += rng.range(0.05, 0.22)
            s.pulses.append((t, rng.range(0.45, 1.0), rng.range(0.03, 0.08)))
        }
        if bolt { s.bolt = makeBolt(ground: ground, eye: eye) }
        strike = s
        thunder.append(distance)
    }

    /// Holds the strike at `age` seconds in (for pictures).
    func hold(age: Float) {
        strike?.age = age
    }

    private func makeBolt(ground: float3, eye: float3) -> [[float3]] {
        let top = float3(ground.x + rng.range(-150, 150), eye.y + rng.range(550, 800), ground.z + rng.range(-150, 150))
        func channel(_ a: float3, _ b: float3, depth: Int, rough: Float) -> [float3] {
            var pts = [a, b]
            for _ in 0..<depth {
                var next: [float3] = [pts[0]]
                for i in 0..<(pts.count - 1) {
                    let p = pts[i], q = pts[i + 1]
                    let len = length(q - p)
                    let mid = (p + q) * 0.5 + float3(rng.range(-1, 1), rng.range(-0.3, 0.3), rng.range(-1, 1)) * len * rough
                    next.append(mid)
                    next.append(q)
                }
                pts = next
            }
            return pts
        }
        let main = channel(top, ground, depth: 8, rough: 0.28)
        var all = [main]
        for _ in 0..<Int(rng.range(3, 7)) {
            let from = main[Int(rng.range(0.05, 0.6) * Float(main.count))]
            let drop = rng.range(60, 260)
            let away = float3(rng.range(-1, 1), 0, rng.range(-1, 1)) * drop * 0.8
            all.append(channel(from, from + away + float3(0, -drop, 0), depth: 6, rough: 0.32))
        }
        return all
    }

    private func show(_ s: Strike, _ f: RenderFrame, _ e: MapEnvironment, eye: float3) {
        let w = s.brightness()
        guard w > 0.002 else { return }
        // Lit from high over where it came down: the cloud over it glows, so the light comes from well up the sky.
        let flat = float3(s.ground.x - eye.x, 0, s.ground.z - eye.z)
        let h = length(flat) > 1 ? normalize(flat) : float3(1, 0, 0)
        f.lightning = float4(normalize(h + float3(0, 1.1, 0)), Swift.min(w, 1.4))
        guard let bolt = s.bolt else { return }
        // The bolt: as bright as anything in the picture, seen through as much of the rain's haze as lies between.
        let haze = exp(-s.distance * e.fogDensity * 0.45)
        let width = simd_clamp(s.distance * 0.0016, 0.8, 7)
        for (k, line) in bolt.enumerated() {
            let c = float3(0.8, 0.86, 1.0) * (k == 0 ? 60 : 22) * w * haze
            for i in 0..<(line.count - 1) {
                streakSolid(f, line[i], line[i + 1], eye: eye, width: k == 0 ? width : width * 0.55, color: float4(c, 0))
                // A soft glow round the channel.
                streakSolid(f, line[i], line[i + 1], eye: eye, width: width * 9, color: float4(c * 0.05, 0))
            }
        }
    }

    /// As `streak`, without the streak mask's fade at its start: each piece of a bolt joins the next.
    private func streakSolid(_ f: RenderFrame, _ a: float3, _ b: float3, eye: float3, width: Float, color: float4) {
        let dir = b - a
        let len = length(dir)
        guard len > 1e-4 else { return }
        var side = cross(dir / len, eye - a)
        let sl = length(side)
        guard sl > 1e-5 else { return }
        side = side / sl * width
        let ext = dir / len * width * 0.5
        let p0 = a - ext + side, p1 = b + ext + side, p2 = b + ext - side, p3 = a - ext - side
        // The streak mask fades in over its first sixth along: start it there so the piece is whole.
        func v(_ p: float3, _ u: Float, _ w: Float) -> ParticleVertex {
            ParticleVertex(px: p.x, py: p.y, pz: p.z, u: u, v: w, mode: 1, r: color.x, g: color.y, b: color.z, a: color.w)
        }
        f.particles.append(contentsOf: [v(p0, 0.2, 0), v(p1, 1, 0), v(p2, 1, 1), v(p0, 0.2, 0), v(p2, 1, 1), v(p3, 0.2, 1)])
    }

    // MARK: street lights

    /// The street lights near the eye, lit: the `CITY_LAMPS` nearest, the furthest of them faded so that one coming
    /// into the set or leaving it never pops.
    private func addLamps(_ f: RenderFrame, _ all: [StreetLight], eye: float3, strength: Float, lampLit: (Int) -> Bool) {
        var near: [(d: Float, k: Int)] = []
        near.reserveCapacity(64)
        let reach: Float = 140
        for (k, l) in all.enumerated() where l.kind == .lamp || l.kind == .post || l.kind == .tower {
            let dx = l.foot.x - eye.x, dz = l.foot.z - eye.z
            let d2 = dx * dx + dz * dz
            let r = l.kind == .tower ? reach + 60 : reach
            if d2 < r * r { near.append((d2.squareRoot() - (l.kind == .tower ? 50 : 0), k)) }
        }
        near.sort { $0.d < $1.d }
        let n = Int(CITY_LAMPS)
        let cut = near.count > n ? near[n].d : reach
        let on = smoothstep(0.5, 0.8, strength)
        for item in near.prefix(n) where lampLit(item.k) {
            let l = all[item.k]
            let fade = simd_clamp((cut - item.d) / 14, 0, 1) * on
            if fade <= 0 { continue }
            var at: float3, radius: Float, color: float3
            // Old sodium lamps orange, newer ones a warm white, by which pole it is.
            let sodium = (item.k * 2_654_435_761 & 0xFFFF) % 5 < 2
            let tone = sodium ? float3(1.0, 0.6, 0.26) : float3(1.0, 0.86, 0.68)
            switch l.kind {
            case .tower:
                // A moonlight tower: a crown of lamps fifty metres up, its cold light over whole blocks.
                at = l.foot + float3(0, l.height - 1, 0)
                radius = 95
                color = float3(0.78, 0.86, 1.0) * 900
            case .post:
                at = l.foot + float3(0, l.height - 0.55, 0)
                radius = 17
                color = tone * 32
            default:
                at = l.foot + float3(l.arm.x * 0.85, l.height - 0.6, l.arm.y * 0.85)
                radius = 32
                color = tone * 110
            }
            f.cityLamps.append((at, radius, color * fade))
        }
    }
}
