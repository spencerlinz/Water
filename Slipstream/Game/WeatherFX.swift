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
            for i in roofKeys.indices { roofKeys[i] = SIMD2(Int32.max, 0) }
            roofWorld = world
            roofsLeft = true
        }
        roofCity = city
        sheltered = findRoof(roofCell(eye.x, eye.z), eye: eye) > eye.y + 0.5
        if e.lightning {
            stepLightning(f, e, eye: eye, dt: dt)
        } else {
            strike = nil
        }
        if e.rain > 0 {
            addRain(f, e, eye: eye)
        }
        if e.cityLights >= 0.5, let lights = city?.structure?.lights {
            addLamps(f, lights.all, eye: eye, strength: e.cityLights, lampLit: lampLit)
        }
    }

    // MARK: the rain

    /// The highest thing over each half metre round the eye (the ground, a roof, the water): rain stops there. Found as
    /// it is wanted, a few hundred squares a frame, nearest the eye first, and kept while the eye stays near.
    private var roofs = [Float](repeating: -1e9, count: RainField.cells * RainField.cells)
    private var roofKeys = [SIMD2<Int32>](repeating: SIMD2(Int32.max, 0), count: RainField.cells * RainField.cells)
    private weak var roofWorld: World?
    private weak var roofCity: CityModel?
    private var roofCentre = SIMD2<Int32>(Int32.max, 0)
    private var roofsLeft = true
    /// The squares round the eye's own, nearest first.
    private static let roofOrder: [SIMD2<Int32>] = {
        let h = Int32(RainField.cells / 2)
        var all: [SIMD2<Int32>] = []
        for j in -h..<h { for i in -h..<h { all.append(SIMD2(i, j)) } }
        return all.sorted { ($0.x * $0.x + $0.y * $0.y) < ($1.x * $1.x + $1.y * $1.y) }
    }()

    private func roofCell(_ x: Float, _ z: Float) -> SIMD2<Int32> {
        SIMD2(Int32(floor(x / RainField.cell)), Int32(floor(z / RainField.cell)))
    }

    private func roofIndex(_ k: SIMD2<Int32>) -> Int {
        let m = Int32(RainField.cells - 1)
        return Int(k.y & m) * RainField.cells + Int(k.x & m)
    }

    private func findRoof(_ k: SIMD2<Int32>, eye: float3) -> Float {
        let i = roofIndex(k)
        if roofKeys[i] == k { return roofs[i] }
        guard let w = roofWorld else { return -1e9 }
        let x = (Float(k.x) + 0.5) * RainField.cell, z = (Float(k.y) + 0.5) * RainField.cell
        var h = w.groundHeight(at: float3(x, Swift.max(eye.y + 80, 400), z))
        if let s = roofCity?.water?.surface(x, z) { h = Swift.max(h, s) }
        roofs[i] = h
        roofKeys[i] = k
        return h
    }

    private func findRoofs(eye: float3) {
        let c = roofCell(eye.x, eye.z)
        guard roofsLeft || c != roofCentre else { return }
        roofCentre = c
        roofsLeft = false
        var budget = 500
        for o in WeatherFX.roofOrder {
            let k = c &+ o
            let i = roofIndex(k)
            if roofKeys[i] == k { continue }
            if budget == 0 {
                // What was here before is far off now: not known until its turn comes.
                roofs[i] = -1e9
                roofKeys[i] = SIMD2(Int32.max, 0)
                roofsLeft = true
                continue
            }
            budget -= 1
            _ = findRoof(k, eye: eye)
        }
    }

    /// The rain round the eye, for the renderer to draw (`RainPass`).
    private func addRain(_ f: RenderFrame, _ e: MapEnvironment, eye: float3) {
        findRoofs(eye: eye)
        let flash = f.lightning.w
        // The drops catch the sky's light: grey, a little blue; brighter in a flash.
        let lit = (e.fogColor * 1.9 + float3(0.10, 0.11, 0.13)) * e.ambient * (1 + flash * 2.5)
        f.rain = RainField(amount: e.rain, clock: clock, wind: e.lightning ? float3(2.6, 0, 1.2) : float3(0.9, 0, 0.4), light: lit,
                           roofs: roofs, eyeCell: roofCell(eye.x, eye.z))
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
