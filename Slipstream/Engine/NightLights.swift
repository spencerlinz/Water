import Foundation
import Metal
import simd

/// The lights of a night: every street lamp, lit shop window, doorway, signal, parked car's headlights, floodlit crown and
/// red beacon of the city (or the few lamps and fires of a small map's night), and what they light.
///
/// They are found once, when a map is loaded, from what the city was built of: nothing is added to the map, and nothing the
/// simulation goes by is read or changed. Each goes in the squares of a grid (`cell` metres a side) that its light reaches,
/// so a point anywhere, near or far, is lit by just the few lights of its own square (`nightLight`, Shaders/Gfx/Night.msl).
/// Street lamps don't shine through buildings: how far each gets before a wall is worked out here, `NIGHT_WALLS` ways round it.
///
/// Light in the air is drawn after the scene (`encodeAir`): a glare at each lens, near or miles off, and, close by, the cone
/// of haze a lamp lights under it.
final class NightLights {
    enum Kind: Int {
        case lamp = 0, post, tower
        // Everything from here on is lit from a little of the night on (rain, a storm), not only when the street lights are.
        case window, door, headlight, tail, signal, police, beacon, wash, neon, billboard
        // A small map's night: a lamp over a door, a fire.
        case lantern, fire
    }

    /// One light, as built.
    struct Source {
        var gpu: NightLightGPU
        var kind: Kind
        /// What it goes out with: a street light (`StreetLightField.all`), a part of a building, a car.
        var lamp: Int32 = -1
        var part: UInt32 = 0
        var prop: Int32 = -1
        /// Lights the world (else it is only seen).
        var lights = true
        /// Its lens glares and lights the haze.
        var glares = true
        var phase: Float = 0
    }

    static let cell: Float = 8
    static let mostPerCell = 24
    /// The scene's near plane (`Renderer.draw`), which its depth is over.
    static let nearPlane: Float = 0.05

    private let device: MTLDevice
    private var pGlow: MTLRenderPipelineState?
    private var pAir: MTLRenderPipelineState?

    private(set) var sources: [Source] = []
    private var lightBuffer: MTLBuffer?
    private var cellBuffer: MTLBuffer?
    private var indexBuffer: MTLBuffer?
    private var wallBuffer: MTLBuffer?
    private var grid = float4.zero
    private var art = float4.zero
    /// Those that change by themselves from frame to frame, and those that stand on a street light.
    private var lively: [Int] = []
    private var ofLamp: [Int32: [Int]] = [:]
    private var alive: [Bool] = []
    private weak var city: CityModel?
    private var signs = NightSigns()
    private var signBuffer: MTLBuffer?
    private var signSheet: MTLTexture?
    private var pSigns: MTLRenderPipelineState?
    private var seenDamage = -1
    private var seenPoses = -1

    /// This frame's lists for the air, three frames in flight.
    private var ring: [MTLBuffer] = []
    private var ringAt = 0
    private static let mostGlows = 6000, mostHazes = 72
    private var glowCount = 0, hazeCount = 0

    init(device: MTLDevice) { self.device = device }

    func makePipelines(_ lib: MTLLibrary) {
        func make(_ vs: String, _ fs: String) -> MTLRenderPipelineState? {
            guard let v = lib.makeFunction(name: vs), let f = lib.makeFunction(name: fs) else { return nil }
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = v
            d.fragmentFunction = f
            let a = d.colorAttachments[0]!
            a.pixelFormat = .rgba16Float
            a.isBlendingEnabled = true
            a.sourceRGBBlendFactor = .one
            a.destinationRGBBlendFactor = .one
            a.sourceAlphaBlendFactor = .zero
            a.destinationAlphaBlendFactor = .one
            do { return try device.makeRenderPipelineState(descriptor: d) } catch {
                print("night: \(vs) failed: \(error)")
                return nil
            }
        }
        if let v = lib.makeFunction(name: "neon_vs"), let f = lib.makeFunction(name: "neon_fs") {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = v
            d.fragmentFunction = f
            d.colorAttachments[0].pixelFormat = .rgba16Float
            d.depthAttachmentPixelFormat = .depth32Float
            pSigns = try? device.makeRenderPipelineState(descriptor: d)
        }
        pGlow = make("night_glow_vs", "night_glow_fs")
        pAir = make("night_air_vs", "night_air_fs")
    }

    // MARK: - finding them

    /// The lights of `map`: a city's, found from what it is built of, or a small map's own lamps on a night of its own.
    func load(_ map: GameMap, textures: TextureLibrary) {
        clear()
        let t0 = Date()
        if let c = map.city {
            city = c
            findCity(c)
            hangSigns(c)
            if !signs.vertices.isEmpty {
                signSheet = textures.load(AssetPath.root.appendingPathComponent("textures/neon_signs.jpg"), srgb: true)
            }
        } else if map.nightLit {
            for l in map.lamps {
                let fire = l.color.x > l.color.z * 3
                let kind: Kind = fire ? .fire : .lantern
                var s = Source(gpu: NightLights.light(l.position, reach: l.radius * 2, color: l.color * 26, kind: kind, soft: fire ? 2.6 : 1.4, lens: fire ? 0.25 : 0.07), kind: kind)
                s.gpu.look.x = l.position.y - 2.7
                s.phase = l.position.x * 0.37
                sources.append(s)
            }
        }
        guard !sources.isEmpty else { return }
        if let c = map.city { hangOnWalls(c) }
        let walls = map.city.map { NightLights.wallRows($0, &sources) } ?? NightLights.wallRows(map.world, &sources)
        let half = map.city?.half ?? Swift.max(abs(map.playArea.min.x), abs(map.playArea.max.x), abs(map.playArea.min.z), abs(map.playArea.max.z)) + 30
        let (cells, index) = NightLights.gridded(sources, walls: walls, half: half)
        let side = Int((half * 2 / NightLights.cell).rounded(.up))
        grid = float4(-half, -half, 1 / NightLights.cell, Float(side))
        let signs = CityArt.pictures("sign"), boards = CityArt.pictures("billboard")
        art = float4(Float(signs.first ?? 999), Float(signs.last ?? -1), Float(boards.first ?? 999), Float(boards.last ?? -1))
        let gpu = sources.map(\.gpu)
        func buffer<T>(_ a: [T], _ label: String) -> MTLBuffer? {
            let b = a.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: Swift.max($0.count, 16), options: .storageModeShared) }
            b?.label = label
            return b
        }
        lightBuffer = buffer(gpu, "night lights")
        cellBuffer = buffer(cells, "night cells")
        indexBuffer = buffer(index.isEmpty ? [0] : index, "night index")
        wallBuffer = buffer(walls.isEmpty ? [UInt16](repeating: 0, count: Int(NIGHT_WALLS)) : walls, "night walls")
        alive = [Bool](repeating: true, count: sources.count)
        for (k, s) in sources.enumerated() {
            if s.lamp >= 0 { ofLamp[s.lamp, default: []].append(k) }
            switch s.kind {
            case .signal, .police, .beacon: lively.append(k)
            case .fire: lively.append(k)
            case .neon where s.phase > 0: lively.append(k)
            case .tail where s.phase > 0: lively.append(k)
            default: break
            }
        }
        ring = (0..<3).compactMap { _ in
            device.makeBuffer(length: NightLights.mostGlows * 4 + 256 + NightLights.mostHazes * MemoryLayout<NightLightGPU>.stride, options: .storageModeShared)
        }
        var counts: [Kind: Int] = [:]
        for s in sources { counts[s.kind, default: 0] += 1 }
        let filled = cells.reduce(into: (n: 0, sum: 0, most: 0)) { r, c in
            let k = Int(c & 0xFF)
            if k > 0 { r.n += 1; r.sum += k; r.most = Swift.max(r.most, k) }
        }
        let kinds = counts.sorted { $0.key.rawValue < $1.key.rawValue }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")
        let each = Float(filled.sum) / Float(Swift.max(filled.n, 1))
        let bytes = gpu.count * MemoryLayout<NightLightGPU>.stride + cells.count * 4 + index.count * 2 + walls.count * 2
        print(String(format: "night: %d lights (%@), %d squares lit by %.1f each, %d at most, %.1f MB, in %.2f s", sources.count, kinds, filled.n, each, filled.most,
                     Float(bytes) / 1_048_576, Date().timeIntervalSince(t0)))
    }

    func clear() {
        sources = []
        lively = []
        ofLamp = [:]
        signs = NightSigns()
        signBuffer = nil
        lightBuffer = nil
        cellBuffer = nil
        indexBuffer = nil
        wallBuffer = nil
        grid = .zero
        city = nil
        seenDamage = -1
        seenPoses = -1
        glowCount = 0
        hazeCount = 0
    }

    /// A light that shines all round, or one way (`dir`, whole inside `inner`, nothing past `outer`), with `spill` of it
    /// going everywhere else.
    static func light(_ at: float3, reach: Float, color: float3, kind: Kind, dir: float3 = float3(0, -1, 0), outer: Float = -3, inner: Float = -2,
                      spill: Float = 0, soft: Float = 0.6, lens: Float = 0.1, seed: Float = 0) -> NightLightGPU {
        NightLightGPU(pos: float4(at, reach), color: float4(color, 1), dir: float4(dir, outer), shape: float4(inner, spill, -1, soft),
                      look: float4(at.y - 100, Float(kind.rawValue), seed, lens))
    }

    /// A number of a place's own, 0 to 1.
    private static func chance(_ p: float3, _ salt: UInt64) -> Float {
        let x = Int64((p.x * 16).rounded()), z = Int64((p.z * 16).rounded()), y = Int64((p.y * 2).rounded())
        var r = SplitMix(UInt64(bitPattern: x &* 73_856_093 ^ z &* 19_349_663 ^ y &* 83_492_791) &+ salt &* 0x9E37_79B9)
        return r.float()
    }

    // Light by its colour temperature, linear.
    static let sodium = float3(1.0, 0.47, 0.13), warm = float3(1.0, 0.68, 0.36), neutral = float3(1.0, 0.84, 0.66), cool = float3(0.84, 0.93, 1.0)

    /// What a street lamp burns, by where in town it stands: downtown and South Congress have been relit with white LEDs, the
    /// older streets round them still have their orange sodium lamps, and here and there one of the others has got in.
    private static func tone(_ p: float3, old: Bool) -> float3 {
        let c = chance(p, 11)
        let v = 0.9 + 0.2 * chance(p, 12)
        if old { return mix(warm, sodium, t: 0.25 + 0.3 * c) * v }
        // The nearest part of town.
        var part = -1, best = Float.greatestFiniteMagnitude
        if DecorSections.custom == nil {
            for (k, a) in DecorSections.anchors.enumerated() {
                guard let a, length_squared(a - float2(p.x, p.z)) < best else { continue }
                best = length_squared(a - float2(p.x, p.z))
                part = k
            }
        }
        let led: Float, white: Float   // how many are LEDs, and how cold those are
        switch part {
        case 0: (led, white) = (0.88, 0.35)     // downtown
        case 1: (led, white) = (0.05, 0)        // Sixth Street
        case 2, 3: (led, white) = (0.55, 0.15)  // the Capitol, the campus
        case 5: (led, white) = (0.96, 0.75)     // Mueller, all new
        case 10: (led, white) = (0.8, -0.55)    // South Congress: warm ones
        default:
            let patch = Noise.value(p.x / 260, p.z / 260, seed: 77)
            (led, white) = (patch > 0.25 ? 0.85 : 0.08, 0.3)
        }
        if c < led {
            let t = white + 0.25 * chance(p, 13)
            return (t < 0 ? mix(neutral, warm, t: -t) : mix(neutral, cool, t: t)) * v
        }
        return mix(sodium, warm, t: 0.15 * chance(p, 14)) * v * 1.15
    }

    private static func mix(_ a: float3, _ b: float3, t: Float) -> float3 { a + (b - a) * t }

    private func findCity(_ c: CityModel) {
        guard let st = c.structure else { return }
        let field = st.lights

        // The street lights: a light at each lens (a lamp with two arms has two), where the box of its glass is.
        var lenses: [Int32: [float3]] = [:]
        for b in c.boxes where b.part != 0 && b.mat == .limewash && b.tint == 0 {
            if let k = field.light(ofPart: PartID.id(b.part)) { lenses[k, default: []].append(b.center) }
        }
        for (k, l) in field.all.enumerated() {
            let at = lenses[Int32(k)] ?? []
            switch l.kind {
            case .lamp:
                for p in at {
                    let color = NightLights.tone(p, old: false)
                    // Thrown out over the road.
                    let over = float2(p.x - l.foot.x, p.z - l.foot.z), out = length(over) > 0.2 ? over / length(over) : .zero
                    var s = Source(gpu: NightLights.light(p - float3(0, 0.04, 0), reach: 33, color: color * 108, kind: .lamp, dir: normalize(float3(out.x * 0.5, -1, out.y * 0.5)), outer: 0.02,
                                                          inner: 0.42, spill: 0.035, soft: 5, lens: 0.2), kind: .lamp)
                    s.gpu.look.x = l.foot.y
                    s.lamp = Int32(k)
                    sources.append(s)
                }
            case .post:
                guard !at.isEmpty else { continue }
                let p = at.reduce(float3.zero, +) / Float(at.count)
                var s = Source(gpu: NightLights.light(p, reach: 20, color: NightLights.tone(p, old: true) * (at.count > 1 ? 46 : 34), kind: .post, soft: 1.6,
                                                      lens: 0.15), kind: .post)
                s.gpu.look.x = l.foot.y
                s.lamp = Int32(k)
                sources.append(s)
            case .tower:
                // A moonlight tower's crown: its cold light over whole blocks.
                var s = Source(gpu: NightLights.light(l.foot + float3(0, l.height + 0.1, 0), reach: 90, color: float3(0.72, 0.86, 1.0) * 760, kind: .tower,
                                                      dir: float3(0, -1, 0), outer: -0.35, inner: 0.3, spill: 0.1, soft: 4, lens: 0.7), kind: .tower)
                s.gpu.look.x = l.foot.y - 20
                s.lamp = Int32(k)
                sources.append(s)
            case .signal:
                let arm = length(l.arm)
                guard arm > 1 else { continue }
                let way = l.arm / arm
                for out in [arm * 0.45, arm - 0.5] {
                    let p = l.foot + float3(way.x * out, 5, way.y * out)
                    var s = Source(gpu: NightLights.light(p, reach: 13, color: float3(repeating: 5), kind: .signal, soft: 1.2, lens: 0.11), kind: .signal)
                    s.gpu.look.x = l.foot.y
                    s.lamp = Int32(k)
                    // The road it stops: the one its arm reaches across.
                    s.phase = abs(way.x) > abs(way.y) ? 0 : 0.5
                    sources.append(s)
                }
            case .walker: break
            }
        }
        joinSignals()

        // Shop windows: light out over the pavement from each lit stretch of glass on the ground floor.
        if let set = c.facades {
            var taken: [SIMD3<Int32>: Int] = [:]
            for p in set.panes where p.look & FacadeGlassLook.shop != 0 && p.height > 1 {
                let g = c.heightAt(p.origin.x, p.origin.z)
                guard p.origin.y - g < 2.2, p.origin.y - g > -1 else { continue }
                // One light for the panes side by side in one front.
                let along = p.face.out.x != 0 ? p.origin.z : p.origin.x, across = p.face.out.x != 0 ? p.origin.x : p.origin.z
                let key = SIMD3(Int32((along / 4.5).rounded(.down)), Int32((across * 2).rounded()), Int32(p.face.rawValue))
                if let k = taken[key] {
                    if sources[k].gpu.color.x < 60 { sources[k].gpu.color *= float4(1.22, 1.22, 1.22, 1) }
                    continue
                }
                let c0 = NightLights.chance(p.origin, 21), c1 = NightLights.chance(p.origin, 22)
                // Some are shut.
                if c0 < 0.16 { continue }
                var color = c1 < 0.62 ? NightLights.warm : c1 < 0.84 ? NightLights.neutral : c1 < 0.9 ? float3(1.0, 0.22, 0.42) : c1 < 0.95 ? float3(0.25, 0.75, 1.0)
                    : float3(1.0, 0.36, 0.1)
                color *= 15 * (0.75 + 0.5 * c0)
                let at = p.origin + float3(0, p.height * 0.55, 0) + p.face.out * 0.25
                var s = Source(gpu: NightLights.light(at, reach: 12, color: color, kind: .window, dir: normalize(p.face.out + float3(0, -0.25, 0)), outer: -0.1, inner: 0.75,
                                                      soft: 2.2), kind: .window)
                s.gpu.look.x = g
                s.glares = false
                taken[key] = sources.count
                sources.append(s)
            }
            // Doors: a light over most of them.
            for p in set.pieces where p.module == .doorClassic || p.module == .doorSteel {
                let g = c.heightAt(p.origin.x, p.origin.z)
                guard p.origin.y - g < 2.5 else { continue }
                let c0 = NightLights.chance(p.origin, 31)
                if c0 < 0.42 { continue }
                let top = p.module.opening.y * p.scale.y
                let at = p.origin + float3(0, top + 0.3, 0) + p.face.out * 0.34
                let tone = p.module == .doorSteel ? NightLights.mix(NightLights.neutral, NightLights.sodium, t: c0 > 0.8 ? 0.9 : 0.2) : NightLights.mix(NightLights.warm, NightLights.sodium, t: c0 * 0.35)
                var s = Source(gpu: NightLights.light(at, reach: 11, color: tone * (6.5 + 3 * c0), kind: .door, dir: normalize(p.face.out * 0.5 + float3(0, -1, 0)), outer: -0.35,
                                                      inner: 0.5, spill: 0.1, soft: 0.35, lens: 0.05), kind: .door)
                s.gpu.look.x = g
                s.part = p.part
                sources.append(s)
            }
        }

        // Houses: a light left on by the front door of half of them.
        let houses = DecorPass.records.filter { $0.spec.facade == .house && !$0.doors.isEmpty && NightLights.chance($0.doors[0], 35) < 0.55 }
        let walls = NightWalls(c, near: houses.map(\.spec))
        for r in houses {
            let s = r.spec, d = r.doors[0], c0 = NightLights.chance(d, 36)
            let out: float3 = abs(d.z - s.z0) < 0.05 ? float3(0, 0, -1) : abs(d.z - s.z1) < 0.05 ? float3(0, 0, 1) : abs(d.x - s.x0) < 0.05 ? float3(-1, 0, 0) : float3(1, 0, 0)
            let right = float3(out.z, 0, -out.x) * (c0 < 0.5 ? -0.85 : 0.85)
            guard let part = walls.part(at: d + right + float3(0, 2, 0) - out * 0.12) else { continue }
            var g = Source(gpu: NightLights.light(d + right + out * 0.16 + float3(0, 2.05, 0), reach: 12, color: NightLights.mix(NightLights.warm, NightLights.neutral, t: c0 * 0.6) * (7 + 5 * c0), kind: .door,
                                                  soft: 0.5, lens: 0.06), kind: .door)
            g.gpu.look.x = d.y
            g.part = part
            sources.append(g)
        }

        // The towers: their lobbies' light round the foot, a wash up the crown of some, a red beacon on each of the tall.
        for b in st.buildings where b.tower {
            let mid = b.center, h = b.roofTop - b.base
            let c0 = NightLights.chance(mid, 41), c1 = NightLights.chance(mid, 42)
            let lobby = (c0 < 0.55 ? NightLights.neutral : c0 < 0.8 ? NightLights.warm : NightLights.cool) * 26
            func side(_ a: Float, _ z: Float, _ along: float3, _ out: float3, _ n: Int, _ body: (float3, float3) -> Void) {
                for k in 0..<n { body(float3(a, 0, z) + along * ((Float(k) + 0.5) / Float(n)), out) }
            }
            func round(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float, step: Float, _ body: (float3, float3) -> Void) {
                let nx = Swift.max(1, Int(((x1 - x0) / step).rounded())), nz = Swift.max(1, Int(((z1 - z0) / step).rounded()))
                side(x0, z0, float3(x1 - x0, 0, 0), float3(0, 0, -1), nx, body)
                side(x0, z1, float3(x1 - x0, 0, 0), float3(0, 0, 1), nx, body)
                side(x0, z0, float3(0, 0, z1 - z0), float3(-1, 0, 0), nz, body)
                side(x1, z0, float3(0, 0, z1 - z0), float3(1, 0, 0), nz, body)
            }
            round(b.x0, b.x1, b.z0, b.z1, step: 13) { p, out in
                let at = float3(p.x, b.base + 3.1, p.z) + out * 0.5
                var s = Source(gpu: NightLights.light(at, reach: 17, color: lobby, kind: .window, dir: normalize(out + float3(0, -0.55, 0)), outer: -0.15, inner: 0.8, soft: 3), kind: .window)
                s.gpu.look.x = b.base
                s.glares = false
                s.part = b.parts.lowerBound + 1
                sources.append(s)
            }
            let last = b.parts.upperBound - 1
            if h > 45 && c1 < 0.6 {
                // Lamps on the ledge, thrown up the crown (or, on a flat one, down its top floors from the parapet).
                let tones: [float3] = [NightLights.warm, float3(0.95, 0.98, 1.0), float3(1.0, 0.62, 0.25), float3(0.35, 0.55, 1.0), float3(0.75, 0.35, 1.0), NightLights.warm]
                let tone = tones[Int(c1 / 0.6 * 5.99)]
                let top = b.roofTop
                let crowned = b.bounds.max.y > top + 9
                round(b.x0, b.x1, b.z0, b.z1, step: 9) { p, out in
                    let at = crowned ? float3(p.x, top + 0.8, p.z) - out * 0.8 : float3(p.x, top + 0.6, p.z) + out * 1.8
                    let dir = crowned ? normalize(float3(0, 1, 0) - out * 0.35) : normalize(float3(0, -1, 0) - out * 0.25)
                    var s = Source(gpu: NightLights.light(at, reach: crowned ? 34 : 26, color: tone * (crowned ? 120 : 70), kind: .wash, dir: dir, outer: 0.2, inner: 0.8, soft: 5), kind: .wash)
                    s.glares = false
                    s.part = last
                    sources.append(s)
                }
            }
            if h > 60 {
                var s = Source(gpu: NightLights.light(float3(mid.x, b.bounds.max.y + 0.6, mid.z), reach: 10, color: float3(1.0, 0.045, 0.02) * 230, kind: .beacon, soft: 1, lens: 0.3), kind: .beacon)
                s.part = last
                s.phase = c0
                sources.append(s)
            }
        }

        // Billboards: lit from their foot.
        for b in c.boxes where b.facade & 15 == CityArt.style && Int(b.tint) < CityArt.all.count && CityArt.all[Int(b.tint)].kind == "billboard" {
            let face = b.facade >> 4
            for f in [FacadeFace.north, .south, .west, .east] where face & (1 << f.rawValue) != 0 {
                let w = f.out.x != 0 ? b.max.z - b.min.z : b.max.x - b.min.x
                for u in [-w * 0.3, 0, w * 0.3] {
                    let at = float3(b.center.x, b.min.y - 0.3, b.center.z) + f.out * 2 + f.right * u
                    var s = Source(gpu: NightLights.light(at, reach: 11, color: NightLights.neutral * 26, kind: .billboard, dir: normalize(float3(0, 1, 0) - f.out * 0.75), outer: 0.1,
                                                          inner: 0.7, soft: 6), kind: .billboard)
                    s.glares = false
                    s.part = b.part
                    sources.append(s)
                }
            }
        }

        findCars(c)
    }

    /// A building's lights whose pane or door wasn't told which part it is in go out with the wall nearest them: a shop
    /// window's or an entrance's lamp left on shone on in the rubble.
    private func hangOnWalls(_ c: CityModel) {
        guard let st = c.structure else { return }
        var hung = 0, loose = 0
        for k in sources.indices where sources[k].part == 0 && sources[k].lamp < 0 && sources[k].prop < 0 {
            switch sources[k].kind {
            case .window, .door, .wash, .beacon, .billboard, .neon: break
            default: continue
            }
            let g = sources[k].gpu.pos, p = float3(g.x, g.y, g.z)
            var best: UInt32 = 0
            var near: Float = 3
            for b in st.buildings(near: AABB(min: p, max: p), margin: 1.5) {
                for id in st.buildings[Int(b)].parts where st.info(id).kind.isWall {
                    let r = st.bounds(id)
                    let d = length(p - simd_clamp(p, r.min, r.max))
                    if d < near { (near, best) = (d, id) }
                }
            }
            sources[k].part = best
            if best != 0 { hung += 1 } else { loose += 1 }
        }
        print("night lights: \(hung) hung on the wall nearest them, \(loose) on nothing that can come down")
    }

    /// The neon signs, and the light each throws on its wall and the pavement.
    private func hangSigns(_ c: CityModel) {
        signs = NightSigns.find(c, records: DecorPass.records) { NightLights.chance($0, $1) }
        for k in signs.signs.indices {
            let g = signs.signs[k]
            var s = Source(gpu: NightLights.light(g.at, reach: 13, color: NightSigns.colors[g.picture] * 13, kind: .neon, soft: 1.6, lens: 0.3), kind: .neon)
            s.gpu.look.x = c.heightAt(g.at.x, g.at.z)
            s.part = g.part
            s.glares = false
            // Now and then one has a bad tube.
            s.phase = g.chance < 0.12 ? 1 + g.chance * 50 : 0
            let light = UInt32(sources.count)
            for i in g.vertices { signs.vertices[i].info = light | signs.vertices[i].info & 0xFF00_0000 }
            sources.append(s)
        }
        guard !signs.vertices.isEmpty else { return }
        signBuffer = signs.vertices.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }
        signBuffer?.label = "neon signs"
        if CommandLine.arguments.contains("--gfx-shots") { print("night: signs at", signs.signs.map { "\($0.picture)@\(Int($0.at.x)),\(Int($0.at.y)),\(Int($0.at.z))" }.joined(separator: " ")) }
        print("night: \(signs.signs.count) neon signs, \(signs.vertices.count / 3) triangles")
    }

    /// Signals round one crossing change together, those on the crossing road against them.
    private func joinSignals() {
        var middles: [float3] = []
        for k in sources.indices where sources[k].kind == .signal {
            let p = sources[k].gpu.pos.xyz
            let m: Int
            if let near = middles.firstIndex(where: { length(float2($0.x - p.x, $0.z - p.z)) < 48 }) { m = near } else {
                m = middles.count
                middles.append(p)
            }
            sources[k].phase += NightLights.chance(middles[m], 51) * 7 + 0.001
        }
    }

    /// Cars left with their lights on, some with their hazards going, and the police's and ambulances' bars.
    private func findCars(_ c: CityModel) {
        for (i, p) in c.props.enumerated() where p.flags & CityProp.interior == 0 {
            let name = c.propModels[Int(p.model)]
            guard CarIndex.isCar(name), let size = PropCatalog.size(name) else { continue }
            let c0 = NightLights.chance(p.position, 61), c1 = NightLights.chance(p.position, 62)
            let nose = float3(sin(p.yaw), 0, cos(p.yaw)), right = float3(cos(p.yaw), 0, -sin(p.yaw))
            let half = size.z * 0.5 * p.scale * p.stretch.z, w = size.x * 0.5 * p.scale * 0.7, up = Swift.min(size.y * 0.47, 0.82) * p.scale
            let mid = p.position + float3(0, up, 0)
            func add(_ g: NightLightGPU, _ kind: Kind, lights: Bool = true, glares: Bool = true, phase: Float = 0) {
                var s = Source(gpu: g, kind: kind)
                s.prop = Int32(i)
                s.lights = lights
                s.glares = glares
                s.phase = phase
                s.gpu.look.x = p.position.y
                sources.append(s)
            }
            let service = name.hasPrefix("veh_police") || name.hasPrefix("veh_ambulance")
            if c0 < 0.13 || (service && c0 < 0.6) {
                let tone = c1 < 0.55 ? NightLights.cool : NightLights.neutral
                let aim = normalize(nose + float3(0, -0.075, 0))
                // One cone lights the road for the pair of them; each has its own glare.
                add(NightLights.light(mid + nose * (half + 0.05), reach: 34, color: tone * 150, kind: .headlight, dir: aim, outer: 0.86, inner: 0.965, spill: 0.004, soft: 5), .headlight, glares: false)
                for s: Float in [-1, 1] {
                    add(NightLights.light(mid + nose * (half + 0.03) + right * (s * w), reach: 22, color: tone * 60, kind: .headlight, dir: aim, outer: 0.86, inner: 0.97, spill: 0.05, lens: 0.09), .headlight,
                        lights: false)
                    add(NightLights.light(mid - nose * (half + 0.03) + right * (s * w), reach: 5, color: float3(1.0, 0.03, 0.015) * 5, kind: .tail, dir: -nose, outer: -0.1, inner: 0.4, spill: 0.02, lens: 0.09), .tail)
                }
            } else if c0 < 0.18 {
                for e: Float in [-1, 1] {
                    for s: Float in [-1, 1] {
                        add(NightLights.light(mid + nose * (e * (half + 0.03)) + right * (s * w * 1.1), reach: 7, color: float3(1.0, 0.33, 0.02) * 7, kind: .tail, dir: nose * e, outer: -0.2, inner: 0.4, spill: 0.05,
                                              lens: 0.07), .tail, phase: 1 + c1)
                    }
                }
            }
            if service && c0 < 0.75 {
                let top = p.position + float3(0, size.y * p.scale + 0.06, 0) + nose * (name.hasPrefix("veh_police") ? 0.1 : half * 0.45)
                for s: Float in [-1, 1] {
                    add(NightLights.light(top + right * (s * 0.42), reach: 26, color: (s < 0 ? float3(1.0, 0.03, 0.03) : float3(0.05, 0.16, 1.0)) * 85, kind: .police, soft: 1.5, lens: 0.12), .police,
                        phase: c1 + (s < 0 ? 0 : 0.5))
                }
            }
        }
    }

    // MARK: - walls

    /// A wall `t` metres off, the way `d`: half a metre over how far it is, along and across added up. In that measure a flat
    /// wall's is a straight line from one of the ways looked to the next, so what is between them is exact.
    @inline(__always) private static func stored(_ t: Float, _ d: float2) -> UInt16 {
        UInt16(Swift.min(1, 0.5 / Swift.max(t * (abs(d.x) + abs(d.y)), 0.5)) * 65535)
    }

    /// How far round it each lamp of the city gets before a building's wall, a row of `NIGHT_WALLS` for each: 0 for clear, or
    /// the wall's distance (`stored`). Only what is as big as a wall counts, at the height between the ground floor's
    /// windows and the next floor's.
    private static func wallRows(_ c: CityModel, _ sources: inout [Source]) -> [UInt16] {
        struct Wall { var x0: Float, x1: Float, z0: Float, z1: Float, y0: Float, y1: Float }
        var walls: [Wall] = []
        var squares: [SIMD2<Int32>: [Int32]] = [:]
        let size: Float = 16
        for b in c.boxes {
            guard b.flags & (CityBox.interior | CityBox.small) == 0, b.shape == .box, b.max.y - b.min.y > 0.5 else { continue }
            let w = b.max.x - b.min.x, d = b.max.z - b.min.z
            guard Swift.max(w, d) >= 2.2, w * d < 40000, b.facade & 15 != CityArt.style, PartID.id(b.part) < (c.structure?.lights.firstPart ?? .max) else { continue }
            let g = c.heightAt((b.min.x + b.max.x) * 0.5, (b.min.z + b.max.z) * 0.5)
            guard b.min.y < g + 8, b.max.y > g + 2 else { continue }
            let k = Int32(walls.count)
            walls.append(Wall(x0: b.min.x, x1: b.max.x, z0: b.min.z, z1: b.max.z, y0: b.min.y, y1: b.max.y))
            for z in Int32((b.min.z / size).rounded(.down))...Int32((b.max.z / size).rounded(.down)) {
                for x in Int32((b.min.x / size).rounded(.down))...Int32((b.max.x / size).rounded(.down)) { squares[SIMD2(x, z), default: []].append(k) }
            }
        }
        var rows: [Int] = []
        for k in sources.indices {
            switch sources[k].kind {
            case .lamp, .post, .headlight, .police, .tail where sources[k].lights:
                sources[k].gpu.shape.z = Float(rows.count)
                rows.append(k)
            default: break
            }
        }
        let n = Int(NIGHT_WALLS)
        var out = [UInt16](repeating: 0, count: rows.count * n)
        let ways = (0..<n).map { way($0) }
        let src = sources
        out.withUnsafeMutableBufferPointer { buf in
            let base = UncheckedPointer(buf.baseAddress!)
            DispatchQueue.concurrentPerform(iterations: (rows.count + 63) / 64) { batch in
                for r in batch * 64..<Swift.min(rows.count, batch * 64 + 64) {
                    let s = src[rows[r]].gpu
                    let o = float2(s.pos.x, s.pos.z), reach = s.pos.w
                    let y = src[rows[r]].kind == .post || src[rows[r]].kind == .lamp ? s.look.x + 3.35 : s.look.x + 1.6
                    var near: [Wall] = []
                    var seen = Set<Int32>()
                    for z in Int32(((o.y - reach) / size).rounded(.down))...Int32(((o.y + reach) / size).rounded(.down)) {
                        for x in Int32(((o.x - reach) / size).rounded(.down))...Int32(((o.x + reach) / size).rounded(.down)) {
                            for i in squares[SIMD2(x, z)] ?? [] where seen.insert(i).inserted {
                                let w = walls[Int(i)]
                                // (One it stands inside is no wall to it.)
                                if w.y0 > y || w.y1 < y || (o.x > w.x0 && o.x < w.x1 && o.y > w.z0 && o.y < w.z1) { continue }
                                near.append(w)
                            }
                        }
                    }
                    guard !near.isEmpty else { continue }
                    for a in 0..<n {
                        let d = ways[a]
                        let ix = 1 / (abs(d.x) < 1e-6 ? 1e-6 : d.x), iz = 1 / (abs(d.y) < 1e-6 ? 1e-6 : d.y)
                        var best = reach
                        for w in near {
                            let ax = (w.x0 - o.x) * ix, bx = (w.x1 - o.x) * ix, az = (w.z0 - o.y) * iz, bz = (w.z1 - o.y) * iz
                            let t0 = Swift.max(Swift.min(ax, bx), Swift.min(az, bz)), t1 = Swift.min(Swift.max(ax, bx), Swift.max(az, bz))
                            if t0 <= t1 && t0 > 0 && t0 < best { best = t0 }
                        }
                        if best < reach { base.p[r * n + a] = NightLights.stored(best, d) }
                    }
                }
            }
        }
        return out
    }

    private struct UncheckedPointer: @unchecked Sendable {
        let p: UnsafeMutablePointer<UInt16>
        init(_ p: UnsafeMutablePointer<UInt16>) { self.p = p }
    }

    /// The same for a small map's lamps, against its collision.
    private static func wallRows(_ w: World, _ sources: inout [Source]) -> [UInt16] {
        let n = Int(NIGHT_WALLS)
        var out: [UInt16] = []
        for k in sources.indices where sources[k].lights {
            let s = sources[k].gpu
            sources[k].gpu.shape.z = Float(out.count / n)
            let fire = sources[k].kind == .fire
            let o = s.pos.xyz + float3(0, fire ? 0.9 : -0.6, 0)
            for a in 0..<n {
                let d = way(a)
                // (Past its own bracket or stones.)
                let from = o + float3(d.x, 0, d.y) * (fire ? 1.2 : 0.35)
                let t = w.raycast(origin: from, dir: float3(d.x, 0, d.y), maxT: s.pos.w).map { $0.t + (fire ? 1.2 : 0.35) }
                out.append(t.map { NightLights.stored($0, d) } ?? 0)
            }
        }
        return out
    }

    /// The way the `k`th of a row looks: evenly round a diamond, not a circle, which the shader finds without an arctangent.
    private static func way(_ k: Int) -> float2 {
        let p = Float(k) * 4 / Float(NIGHT_WALLS)
        let x = p < 2 ? 1 - p : p - 3
        let z = (1 - abs(x)) * (p < 2 ? 1 : -1)
        return normalize(float2(x, z))
    }

    private static func shaded(_ s: NightLightGPU, _ walls: [UInt16], _ p: float2, slack: Float) -> Bool {
        guard s.shape.z >= 0 else { return false }
        let d = p - float2(s.pos.x, s.pos.z)
        let sum = abs(d.x) + abs(d.y)
        guard sum > 0.5 else { return false }
        let r = d.x / sum
        let q = (d.y >= 0 ? 1 - r : 3 + r) * Float(NIGHT_WALLS) / 4
        let n = Int(NIGHT_WALLS), row = Int(s.shape.z) * n
        let i = Int(q) % n
        let v = Float(Swift.min(walls[row + i], walls[row + (i + 1) % n])) / 65535
        return v > 0 && (sum - slack) * 2 * v > 1
    }

    // MARK: - the grid

    private static func gridded(_ sources: [Source], walls: [UInt16], half: Float) -> ([UInt32], [UInt16]) {
        let side = Int((half * 2 / cell).rounded(.up))
        var lists = [[(w: Float, k: UInt16)]](repeating: [], count: side * side)
        for (k, s) in sources.enumerated() where s.lights && k < 65535 {
            let g = s.gpu, r = g.pos.w
            let x0 = Swift.max(0, Int(((g.pos.x - r + half) / cell).rounded(.down))), x1 = Swift.min(side - 1, Int(((g.pos.x + r + half) / cell).rounded(.down)))
            let z0 = Swift.max(0, Int(((g.pos.z - r + half) / cell).rounded(.down))), z1 = Swift.min(side - 1, Int(((g.pos.z + r + half) / cell).rounded(.down)))
            guard x0 <= x1, z0 <= z1 else { continue }
            let lum = simd_dot(g.color.xyz, float3(0.3, 0.6, 0.1))
            // One that shines level, or nearly, has nothing behind it.
            let level = float2(g.dir.x, g.dir.z)
            let oneWay = g.shape.y < 0.02 && length(level) > 0.7
            for z in z0...z1 {
                for x in x0...x1 {
                    let lo = float2(Float(x) * cell - half, Float(z) * cell - half), hi = lo + cell
                    let o = float2(g.pos.x, g.pos.z)
                    let nearest = simd_clamp(o, lo, hi)
                    let d = length(nearest - o)
                    guard d < r else { continue }
                    if oneWay {
                        var ahead = false
                        for c in [lo, hi, float2(lo.x, hi.y), float2(hi.x, lo.y)] where simd_dot(c - o, level) > (s.kind == .headlight ? length(c - o) * 0.72 : -0.5) { ahead = true }
                        if !ahead && d > 0.5 { continue }
                    }
                    if g.shape.z >= 0 && d > 1 {
                        var seen = false
                        search: for i in 0...3 {
                            for j in 0...3 where !shaded(g, walls, lo + float2(Float(i), Float(j)) * (cell / 3), slack: 2.4) {
                                seen = true
                                break search
                            }
                        }
                        if !seen { continue }
                    }
                    // (Signals first: their own lenses look themselves up here.)
                    lists[z * side + x].append((s.kind == .signal ? 1e6 : lum / (d * d + 9), UInt16(k)))
                }
            }
        }
        var cells = [UInt32](repeating: 0, count: side * side), index: [UInt16] = []
        for i in lists.indices where !lists[i].isEmpty {
            let l = lists[i].count > 1 ? lists[i].sorted { $0.w > $1.w } : lists[i]
            let n = Swift.min(l.count, mostPerCell)
            cells[i] = UInt32(index.count) << 8 | UInt32(n)
            for e in l.prefix(n) { index.append(e.k) }
        }
        return (cells, index)
    }

    // MARK: - each frame

    /// Whether anything of it is on.
    private var on = float2.zero
    private var scatter: Float = 0
    private var rain: Float = 0

    /// The night as it is now: into the frame's uniforms, with what has changed (a lamp down, a car blown up, a signal gone
    /// green) and this frame's lists for the air.
    func update(_ u: inout FrameUniforms, frame f: RenderFrame, environment e: MapEnvironment, forward: float3, cosCone: Float, step: Int) {
        guard let lb = lightBuffer, let cb = cellBuffer, let ib = indexBuffer, let wb = wallBuffer else {
            on = .zero
            glowCount = 0
            hazeCount = 0
            u.nightInfo = float4(0, 0, 0, 0)
            if !f.torches.isEmpty { torchHaze(f, step: step, eye: f.eye) }
            return
        }
        u.nightLights = lb.gpuAddress
        u.nightCells = cb.gpuAddress
        u.nightIndex = ib.gpuAddress
        u.nightWalls = wb.gpuAddress
        u.nightGrid = grid
        u.nightArt = art
        // A small map's night has its lamps on whatever the weather says.
        let k = city == nil ? Float(1) : e.cityLights
        on = float2(smoothstep(0.5, 0.8, k), smoothstep(0.2, 0.5, k) * (0.35 + 0.65 * smoothstep(0.3, 0.8, k)))
        rain = e.rain
        // Clear air scatters a little; a storm's, thick with rain and spray, far more.
        scatter = 0.0045 * (1 + 0.9 * e.rain)
        if city == nil { scatter = 0.008 }
        u.nightInfo = float4(on.x, on.y, scatter, Float(step >= 3 ? NightLights.mostPerCell : 12))
        let lights = lb.contents().bindMemory(to: NightLightGPU.self, capacity: sources.count)
        settle(lights)
        guard on.x > 0 || on.y > 0 else {
            animate(lights, time: f.time, signalsOnly: true)
            glowCount = 0
            hazeCount = 0
            return
        }
        animate(lights, time: f.time, signalsOnly: false)
        list(lights, eye: f.eye, forward: forward, cosCone: cosCone, step: step, frame: f)
    }

    /// What is gone since last looked, and lamps bent over by a mech.
    private func settle(_ lights: UnsafeMutablePointer<NightLightGPU>) {
        guard let c = city else { return }
        if let d = c.damage {
            let r = d.revision
            if r != seenDamage {
                seenDamage = r
                let now = d.current
                for (k, s) in sources.enumerated() where s.part != 0 || s.prop >= 0 {
                    alive[k] = !((s.part != 0 && now.down.has(box: s.part)) || (s.prop >= 0 && (now.wrecks[s.prop] != nil || now.gone.contains(s.prop))))
                    lights[k].color.w = alive[k] ? 1 : 0
                }
            }
        } else if seenDamage != -1 {
            seenDamage = -1
            for k in sources.indices where !alive[k] {
                alive[k] = true
                lights[k].color.w = 1
            }
        }
        guard let field = c.structure?.lights, let now = field.poses(since: seenPoses) else { return }
        seenPoses = now.revision
        for (lamp, list) in ofLamp {
            let pose = now.poses[lamp]
            let l = field.all[Int(lamp)]
            for k in list {
                var g = sources[k].gpu
                if let p = pose {
                    let at = StreetLight.bent(g.pos.xyz - l.joint, p)
                    let down = normalize(StreetLight.bent(g.pos.xyz + float3(0, -0.5, 0) - l.joint, p) - at)
                    // (Its walls were found from where it stood; it has only gone over by its own length.)
                    g.pos = float4(at, g.pos.w)
                    g.dir = float4(down, g.dir.w)
                    alive[k] = p.look.x < 0.5
                } else { alive[k] = true }
                g.color.w = alive[k] ? 1 : 0
                lights[k] = g
            }
        }
    }

    /// Signals change, beacons and hazards blink, the police's bars turn, neon and fires flicker.
    private func animate(_ lights: UnsafeMutablePointer<NightLightGPU>, time t: Float, signalsOnly: Bool) {
        for k in lively where alive[k] {
            let s = sources[k]
            switch s.kind {
            case .signal:
                // Forty seconds round: green, three of yellow, red, with a moment when both roads have red.
                let q = (t / 40 + s.phase).truncatingRemainder(dividingBy: 1)
                let state: Float = q < 0.4 ? 2 : q < 0.475 ? 1 : 0
                lights[k].look.z = state
                lights[k].color = float4((state > 1.5 ? float3(0.03, 1.0, 0.42) : state > 0.5 ? float3(1.0, 0.5, 0.02) : float3(1.0, 0.035, 0.015)) * 7, 1)
            case .beacon where !signalsOnly:
                let q = (t / 2.4 + s.phase * 0.15).truncatingRemainder(dividingBy: 1)
                lights[k].color.w = 0.12 + 0.88 * smoothstep(0, 0.18, q) * (1 - smoothstep(0.4, 0.62, q))
            case .tail where !signalsOnly:
                let q = (t / 0.78 + s.phase).truncatingRemainder(dividingBy: 1)
                lights[k].color.w = smoothstep(0, 0.08, q) * (1 - smoothstep(0.5, 0.62, q))
            case .police where !signalsOnly:
                // Two quick flashes one side, then the other.
                let q = (t / 0.72 + s.phase).truncatingRemainder(dividingBy: 1)
                let a = smoothstep(0, 0.03, q) * (1 - smoothstep(0.13, 0.17, q)), b = smoothstep(0.22, 0.25, q) * (1 - smoothstep(0.36, 0.42, q))
                lights[k].color.w = Swift.max(a, b)
            case .fire:
                lights[k].color.w = 0.78 + 0.1 * sin(t * 11 + s.phase) + 0.07 * sin(t * 23.3 + s.phase * 2.1) + 0.05 * sin(t * 6.1 + s.phase * 3.7)
            case .neon where !signalsOnly:
                // A bad tube: steady for a while, then a stutter.
                let q = t * 0.23 + s.phase, beat = q - q.rounded(.down)
                let n = sin(t * 61 + s.phase * 9) * sin(t * 37.7)
                lights[k].color.w = beat > 0.78 && n > -0.1 ? 0.12 : 1
            default: break
            }
        }
    }

    /// This frame's glares, and the haze near enough to see the shape of.
    private func list(_ lights: UnsafeMutablePointer<NightLightGPU>, eye: float3, forward: float3, cosCone: Float, step: Int, frame f: RenderFrame) {
        ringAt = (ringAt + 1) % ring.count
        let glows = ring[ringAt].contents().bindMemory(to: UInt32.self, capacity: NightLights.mostGlows)
        glowCount = 0
        var near: [(d: Float, k: Int)] = []
        let sinCone = sqrt(1 - cosCone * cosCone)
        for k in 0..<sources.count where sources[k].glares {
            let g = lights[k]
            if g.color.w <= 0.01 || (g.look.y < 2.5 ? on.x : on.y) <= 0 { continue }
            let v = g.pos.xyz - eye
            let ahead = simd_dot(v, forward), d2 = simd_length_squared(v)
            // Not worth a pixel: a porch lamp from half a mile up.
            let bright = Swift.max(g.color.x, g.color.y, g.color.z)
            if bright < d2 * 3e-6 { continue }
            let d = d2.squareRoot()
            if step >= 3 && d < 130 && g.look.y != Float(Kind.beacon.rawValue) && g.look.y != Float(Kind.tail.rawValue) {
                let r = Swift.min(g.pos.w, 15)
                if ahead > -r && (d < r || ahead / d > cosCone - r / d) { near.append((d / (1 + bright * 0.01), k)) }
            }
            // In the picture, or its glare just off the edge of it.
            guard ahead > 0.05, ahead > d * (cosCone - 0.06 * sinCone), glowCount < NightLights.mostGlows else { continue }
            glows[glowCount] = UInt32(k)
            glowCount += 1
        }
        near.sort { $0.d < $1.d }
        let hazes = (ring[ringAt].contents() + NightLights.mostGlows * 4 + 256 - (NightLights.mostGlows * 4) % 256).bindMemory(to: NightLightGPU.self, capacity: NightLights.mostHazes)
        hazeCount = 0
        // The last of them fade, so that none pops in.
        let most = NightLights.mostHazes - 12
        let edge = near.count > most ? near[most].d : 90
        for n in near.prefix(most) {
            var g = lights[n.k]
            let fade = simd_clamp((edge - n.d) / 12, 0, 1)
            if fade <= 0 { continue }
            g.color.w *= fade * (g.look.y < 2.5 ? on.x : on.y)
            g.pos.w = Swift.min(g.pos.w, g.look.y == Float(Kind.headlight.rawValue) ? 22 : g.look.y == Float(Kind.tower.rawValue) ? 30 : 13)
            hazes[hazeCount] = g
            hazeCount += 1
        }
        addTorches(f, into: hazes, eye: eye, step: step)
    }

    private func torchHaze(_ f: RenderFrame, step: Int, eye: float3) {
        guard step >= 3 else { return }
        if ring.isEmpty {
            ring = (0..<3).compactMap { _ in
                device.makeBuffer(length: NightLights.mostGlows * 4 + 256 + NightLights.mostHazes * MemoryLayout<NightLightGPU>.stride, options: .storageModeShared)
            }
        }
        guard ring.count == 3 else { return }
        ringAt = (ringAt + 1) % 3
        rain = 0
        scatter = 0.004
        let hazes = (ring[ringAt].contents() + NightLights.mostGlows * 4 + 256 - (NightLights.mostGlows * 4) % 256).bindMemory(to: NightLightGPU.self, capacity: NightLights.mostHazes)
        addTorches(f, into: hazes, eye: eye, step: step)
    }

    /// The beams of the gun lights, seen in the air.
    private func addTorches(_ f: RenderFrame, into hazes: UnsafeMutablePointer<NightLightGPU>, eye: float3, step: Int) {
        guard step >= 3, !f.torches.isEmpty else { return }
        for t in f.torches.sorted(by: { length($0.position - eye) < length($1.position - eye) }).prefix(12) where hazeCount < NightLights.mostHazes {
            let d = length(t.position - eye)
            guard d < 90 else { break }
            // The eye's own beam, seen from inside it, is only a faint veil.
            // (And in the air the squad's are a hint, not a wall of light somebody could hide behind.)
            let own = (simd_clamp((d - 1) / 1.5, 0, 1) * 0.92 + 0.08) * 0.28
            hazes[hazeCount] = NightLights.light(t.position, reach: Swift.min(t.range, 20), color: t.color * own, kind: .headlight, dir: normalize(t.direction), outer: t.cosOuter, inner: t.cosInner,
                                                 lens: 0.05)
            hazeCount += 1
        }
    }

    /// The buffers the frame's uniforms name, kept where the GPU can reach them for this pass.
    func use(_ enc: MTLRenderCommandEncoder) {
        guard let a = lightBuffer, let b = cellBuffer, let c = indexBuffer, let d = wallBuffer else { return }
        enc.useResources([a, b, c, d], usage: .read, stages: [.vertex, .fragment])
    }

    /// The neon signs, in the scene: night and day.
    func encodeSigns(_ enc: MTLRenderCommandEncoder) {
        guard let p = pSigns, let b = signBuffer, let t = signSheet, let l = lightBuffer else { return }
        enc.setRenderPipelineState(p)
        enc.setCullMode(.none)
        enc.setVertexBuffer(b, offset: 0, index: 0)
        enc.setVertexBuffer(l, offset: 0, index: 3)
        enc.setFragmentTexture(t, index: 0)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: signs.vertices.count)
        enc.setCullMode(.back)
    }

    /// Light in the air, added over the finished scene: the cones and globes of haze near by, then every lens's glare.
    func encodeAir(_ cb: MTLCommandBuffer, into hdr: MTLTexture, depth: MTLTexture, uniforms: FrameUniforms, tanHalf: Float, forward: float3) {
        guard glowCount + hazeCount > 0, let pg = pGlow, let pa = pAir, ring.count == 3 else { return }
        let rp = MTLRenderPassDescriptor()
        rp.colorAttachments[0].texture = hdr
        rp.colorAttachments[0].loadAction = .load
        rp.colorAttachments[0].storeAction = .store
        guard let enc = cb.makeRenderCommandEncoder(descriptor: rp) else { return }
        enc.label = "night air"
        var u = uniforms
        var a = NightAirUniforms()
        a.size = float4(Float(hdr.width), Float(hdr.height), 1 / Float(hdr.width), 1 / Float(hdr.height))
        a.lens = float4(NightLights.nearPlane, Float(hdr.height) * 0.5 / tanHalf, scatter, 1 + 1.1 * rain)
        a.forward = float4(forward, rain)
        enc.setVertexBytes(&u, length: MemoryLayout<FrameUniforms>.stride, index: 1)
        enc.setFragmentBytes(&u, length: MemoryLayout<FrameUniforms>.stride, index: 1)
        enc.setVertexBytes(&a, length: MemoryLayout<NightAirUniforms>.stride, index: 2)
        enc.setFragmentBytes(&a, length: MemoryLayout<NightAirUniforms>.stride, index: 2)
        enc.setVertexTexture(depth, index: 0)
        enc.setFragmentTexture(depth, index: 0)
        use(enc)
        if hazeCount > 0 {
            enc.setRenderPipelineState(pa)
            let at = NightLights.mostGlows * 4 + 256 - (NightLights.mostGlows * 4) % 256
            enc.setVertexBuffer(ring[ringAt], offset: at, index: 0)
            enc.setFragmentBuffer(ring[ringAt], offset: at, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: hazeCount)
        }
        if glowCount > 0, let lb = lightBuffer {
            enc.setRenderPipelineState(pg)
            enc.setVertexBuffer(ring[ringAt], offset: 0, index: 0)
            enc.setVertexBuffer(lb, offset: 0, index: 3)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: glowCount)
        }
        enc.endEncoding()
    }
}

private extension float4 {
    var xyz: float3 { float3(x, y, z) }
}
