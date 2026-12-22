import Foundation
import Metal
import QuartzCore
import simd

/// The city's model props (`CityModel.props`): furniture, street furniture, cover, vehicles... drawn instanced, each at
/// one of up to three levels of detail by distance and size, faded out at the end of its range and cross-faded between
/// levels with an ordered dither, so nothing pops. Props near the eye cast shadows into the close cascade.
///
/// Models built by `Tools/blender/build_props.py` carry their levels as meshes 0, 1 and 2 of one glTF; any other model
/// is drawn as it is, at one level. `WorldStream` owns one and calls it from `prepare` and its encoders.
final class PropField {
    /// One model and its levels.
    final class Kind {
        let name: String
        var lods: [Model]
        /// Whether each level's submeshes take the paint, and their alpha cut.
        var paint: [[Bool]]
        var alphaCut: [[Float]]
        /// Radius of the model's bounding sphere (at scale 1) and its centre's height.
        var radius: Float
        var centerY: Float
        /// Distances (at scale 1) where level 0 gives way to 1, and 1 to 2.
        var switches: [Float]
        /// What each level's submeshes are made of, as the shader shades them (`propShade`).
        var surfaces: [[Surface]]
        /// Whether its vertices carry their own colour and wear (`PropGLTF`).
        var packed: Bool
        /// A vehicle's cabin in its own metres, for what is seen through its glass: its corners, `lo.w` the height of the
        /// window sills and `hi.w` how many rows of seats.
        var cabinLo = float4(), cabinHi = float4()
        init(name: String, lods: [Model], paint: [[Bool]], alphaCut: [[Float]], surfaces: [[Surface]]? = nil, packed: Bool = false) {
            self.name = name
            self.lods = lods
            self.paint = paint
            self.alphaCut = alphaCut
            self.surfaces = surfaces ?? lods.map { $0.submeshes.map { _ in .plain } }
            self.packed = packed
            let b = lods[0].bounds
            radius = Swift.max(0.05, length(b.size) * 0.5)
            centerY = b.center.y
            switches = [radius * 9 + 4, radius * 30 + 10]
        }
    }

    /// How a material is shaded over the common light (`kind` in Shaders/Gfx/Props.msl).
    enum Surface: Float { case plain = 0, bodywork, glass, lamp, wheel }

    struct Instance {
        var r0: float4, r1: float4, r2: float4
        var extra: float4
    }

    struct Draw {
        var metallic: Float, roughness: Float, normalStrength: Float, alphaCut: Float
        var specular: Float, paint: Float, kind: Float = 0, weather: Float = 1
        var cabinLo = float4(), cabinHi = float4()
    }

    struct Stats {
        var instances = 0
        var shadowInstances = 0
        var drawCalls = 0
        var triangles = 0
        var ms: Double = 0
    }
    private(set) var stats = Stats()

    let device: MTLDevice
    let city: CityModel
    private(set) var kinds: [Kind] = []
    private var pScene, pFade: MTLRenderPipelineState!
    private var pShadow, pShadowCut: MTLRenderPipelineState!

    // A grid of cells over the city with the props in each, for culling whole cells at a time.
    private static let cellSize: Float = 32
    private let cellsPerSide: Int
    private var cellStart: [Int32] = []
    private var order: [Int32] = []
    private var cellBounds: [AABB] = []
    private var cellReach: [Float] = []
    /// Per prop: its draw range, centre, kind, sky light and paint, worked out once.
    private struct Placed {
        var matrix: (float4, float4, float4)
        var center: float3
        var reach: Float
        var scale: Float
        var kind: Int32
        var skyVis: Float
        var paintBits: Float
        var interior: Bool
        /// Standing on the ground outdoors: moved onto the ground as it is drawn far off (`GroundLOD.swift`).
        var onGround: Bool
        /// A car blown up: drawn burnt out (`CityDamage.Wreck` gives its flattened transform).
        var burnt = false
        /// Blown off a wall with a hole: not drawn.
        var gone = false
        /// Drawn in place of boxes (`CityDress`): the chunk they are in, whose full mesh leaves them out, or -1.
        var dressOf: Int32 = -1
    }
    private var placed: [Placed] = []
    /// For each model drawn in place of boxes, its place in `placed` and the part of a building the boxes are.
    private var dressParts: [(placed: Int32, part: UInt32)] = []
    /// The graphics slider's step: how far off the finer levels are kept, and whether big props cast the wide shadow.
    var step = GraphicsQuality.top
    private var rich: Bool { step >= 3 && !PropField.plain }
    /// `SLIPSTREAM_PLAIN_PROPS=1`: as they were before the clear coat and the dressed pieces, for measuring and comparing.
    static let plain = ProcessInfo.processInfo.environment["SLIPSTREAM_PLAIN_PROPS"] != nil
    /// The props that cast into each shadow cascade: 0 the close one, 1 the wide, 2 the middle.
    private func cast(into cascade: Int) -> [Batch] { cascade == 0 ? shadowBatches : cascade == 1 ? wideBatches : cascade == 2 ? middleBatches : [] }
    func casts(into cascade: Int) -> Bool { !cast(into: cascade).isEmpty }
    private var middle: [[[Instance]]] = []
    private var middleBatches: [Batch] = []
    private var wide: [[[Instance]]] = []
    private var wideBatches: [Batch] = []
    /// How far off props cast into the middle cascade (drawn at the top two steps), and into the wide one past it.
    static let middleShadow: ClosedRange<Float> = 24...115
    static let wideShadow: ClosedRange<Float> = 92...190
    /// The props now drawn as wrecks, as they were before.
    private var wrecked: [Int32: Placed] = [:]

    // Per frame: instances per kind and level, solid and fading, scene and shadow.
    private var solid: [[[Instance]]] = []
    private var fading: [[[Instance]]] = []
    private var shadow: [[[Instance]]] = []
    private struct Batch {
        let kind: Int
        let lod: Int
        let buffer: MTLBuffer
        let offset: Int
        let count: Int
        let fade: Bool
    }
    private var sceneBatches: [Batch] = []
    private var shadowBatches: [Batch] = []
    private var ring: [MTLBuffer] = []
    private var ringOffset = 0
    private var frame = 0
    private let ringSize = 6 << 20

    /// Models drawn by another renderer in place of their props (set before the props are indexed).
    static var drawnElsewhere: Set<String> = []

    /// The longest any prop is drawn, and how far out props cast shadows (outdoors, indoors).
    static let maxReach: Float = 320
    /// A model in place of boxes is drawn as far off as their chunk is drawn in full.
    static let dressReach: Float = 400
    static let shadowReach: Float = 45
    static let shadowReachIndoors: Float = 16

    init?(device: MTLDevice, library: MTLLibrary, textures: TextureLibrary, models: ModelLibrary, city: CityModel) {
        self.device = device
        self.city = city
        cellsPerSide = Int((city.half * 2 / PropField.cellSize).rounded(.up))
        guard buildPipelines(library) else { return nil }
        let t0 = Date()
        kinds = (city.propModels + city.dressModels).map { PropField.loadKind($0, device: device, textures: textures, models: models) }
        for _ in 0..<3 { ring.append(device.makeBuffer(length: ringSize, options: .storageModeShared)!) }
        index()
        solid = kinds.map { k in k.lods.map { _ in [] } }
        fading = solid
        shadow = solid
        middle = solid
        wide = solid
        let tris = kinds.reduce(0) { $0 + $1.lods.reduce(0) { $0 + $1.submeshes.reduce(0) { $0 + $1.indexCount / 3 } } }
        print(String(format: "props: %d placed, %d models (%d triangles in all levels), loaded in %.2f s",
                     city.props.count, kinds.count, tris, Date().timeIntervalSince(t0)))
    }

    private func buildPipelines(_ lib: MTLLibrary) -> Bool {
        func make(_ vs: String, _ fs: String?, color: Bool) -> MTLRenderPipelineState? {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = lib.makeFunction(name: vs)
            if let fs { d.fragmentFunction = lib.makeFunction(name: fs) }
            if color { d.colorAttachments[0].pixelFormat = .rgba16Float }
            d.depthAttachmentPixelFormat = .depth32Float
            do { return try device.makeLitPipeline(d) } catch {
                print("prop pipeline \(vs)/\(fs ?? "-") failed: \(error)")
                return nil
            }
        }
        pScene = make("prop_vs", "prop_fs", color: true)
        pFade = make("prop_vs", "prop_fade_fs", color: true)
        pShadow = make("prop_shadow_vs", nil, color: false)
        pShadowCut = make("prop_shadow_vs", "prop_shadow_cut_fs", color: false)
        return pScene != nil && pFade != nil && pShadow != nil && pShadowCut != nil
    }

    // MARK: loading

    /// A model's levels: the meshes of a prop built by `build_props.py`, or the model as it is.
    static func loadKind(_ name: String, device: MTLDevice, textures: TextureLibrary, models: ModelLibrary) -> Kind {
        let file = AssetPath.root.appendingPathComponent("models/\(name)/\(name).gltf")
        if let lods = PropGLTF.load(file, name: name, device: device, textures: textures), !lods.isEmpty {
            let k = Kind(name: name, lods: lods.map { $0.model }, paint: lods.map { $0.paint }, alphaCut: lods.map { $0.alphaCut },
                         surfaces: lods.map { $0.surfaces }, packed: true)
            if let g = lods[0].glass {
                // The cabin behind the glass: down to the floor, up to the roof's lining, and in from the doors.
                k.cabinLo = float4(g.min.x + 0.03, g.min.y - 0.62, g.min.z + 0.02, g.min.y + 0.03)
                k.cabinHi = float4(g.max.x - 0.03, g.max.y + 0.03, g.max.z - 0.02, Swift.max(1, ((g.max.z - g.min.z - 1.45) / 0.86).rounded(.down) + 1))
            }
            return k
        }
        let m = models.model(name)
        return Kind(name: name, lods: [m], paint: [m.submeshes.map { _ in false }], alphaCut: [m.submeshes.map { _ in 0 }])
    }

    /// Sorts the props into cells and works out each one's transform and range.
    private func index() {
        let n = cellsPerSide * cellsPerSide
        let half = city.half
        var cellOf = [Int32](repeating: 0, count: city.props.count)
        var counts = [Int32](repeating: 0, count: n + 1)
        placed.reserveCapacity(city.props.count)
        for (i, p) in city.props.enumerated() {
            let k = kinds[Int(p.model)]
            // Drawn by someone else (the vegetation draws the limestone): kept out of every cell.
            let elsewhere = PropField.drawnElsewhere.contains(k.name)
            let stretch = p.stretch
            let s3 = stretch * p.scale
            let m = float4x4(translation: p.position) * p.turn * float4x4(scale: s3)
            let smax = Swift.max(s3.x, Swift.max(s3.y, s3.z))
            let interior = p.flags & CityProp.interior != 0
            let r = k.radius * smax
            let reach = interior ? simd_clamp(r * 60, 16, 90) : simd_clamp(r * 120, 60, PropField.maxReach)
            var bits: UInt32 = 0
            if p.paint > 0 {
                if k.name.hasPrefix("veh_"), p.paint <= 12 {
                    bits = PropField.carPaint(at: p.position)
                } else {
                    bits = PropField.paintBits(CityProp.paints[(Int(p.paint) - 1) % CityProp.paints.count], metallic: 0)
                }
            }
            let center = m.transformPoint(float3(0, k.centerY, 0))
            placed.append(Placed(matrix: (float4(m.columns.0.x, m.columns.1.x, m.columns.2.x, m.columns.3.x),
                                          float4(m.columns.0.y, m.columns.1.y, m.columns.2.y, m.columns.3.y),
                                          float4(m.columns.0.z, m.columns.1.z, m.columns.2.z, m.columns.3.z)),
                                 center: center, reach: reach, scale: smax, kind: Int32(p.model),
                                 skyVis: interior ? 0.38 : 0.85, paintBits: Float(bitPattern: bits), interior: interior,
                                 onGround: !interior && abs(p.position.y - city.groundAt(p.position.x, p.position.z)) < 0.8))
            let cx = Swift.min(cellsPerSide - 1, Swift.max(0, Int((p.position.x + half) / PropField.cellSize)))
            let cz = Swift.min(cellsPerSide - 1, Swift.max(0, Int((p.position.z + half) / PropField.cellSize)))
            cellOf[i] = elsewhere ? -1 : Int32(cz * cellsPerSide + cx)
            if !elsewhere { counts[Int(cellOf[i]) + 1] += 1 }
        }
        // The models drawn in place of boxes: each with its boxes' chunk, and the part of a building they are.
        if !city.dress.isEmpty {
            var chunkOf = [Int32](repeating: -1, count: Int(city.dressGroups) + 1)
            var partOf = [UInt32](repeating: 0, count: Int(city.dressGroups) + 1)
            for (ci, c) in city.chunks.enumerated() {
                for i in c.boxes where city.boxes[i].dress != 0 {
                    let g = Int(city.boxes[i].dress)
                    chunkOf[g] = Int32(ci)
                    if city.boxes[i].part != 0 { partOf[g] = city.boxes[i].part }
                }
            }
            for d in city.dress where chunkOf[Int(d.group)] >= 0 {
                let ki = city.propModels.count + Int(d.model)
                let k = kinds[ki]
                let m = d.matrix
                let scale = Swift.max(length(m.columns.0), Swift.max(length(m.columns.1), length(m.columns.2)))
                let center = m.transformPoint(float3(0, k.centerY, 0))
                if partOf[Int(d.group)] != 0 { dressParts.append((Int32(placed.count), partOf[Int(d.group)])) }
                placed.append(Placed(matrix: (float4(m.columns.0.x, m.columns.1.x, m.columns.2.x, m.columns.3.x),
                                              float4(m.columns.0.y, m.columns.1.y, m.columns.2.y, m.columns.3.y),
                                              float4(m.columns.0.z, m.columns.1.z, m.columns.2.z, m.columns.3.z)),
                                     center: center, reach: d.interior ? simd_clamp(k.radius * scale * 80, 28, 100) : PropField.dressReach, scale: scale, kind: Int32(ki),
                                     skyVis: d.interior ? 0.38 : 0.85, paintBits: Float(bitPattern: d.paint.map { PropField.paintBits($0, metallic: 0) } ?? 0),
                                     interior: d.interior, onGround: false, burnt: d.burnt, dressOf: chunkOf[Int(d.group)]))
                let cx = Swift.min(cellsPerSide - 1, Swift.max(0, Int((center.x + half) / PropField.cellSize)))
                let cz = Swift.min(cellsPerSide - 1, Swift.max(0, Int((center.z + half) / PropField.cellSize)))
                cellOf.append(Int32(cz * cellsPerSide + cx))
                counts[cz * cellsPerSide + cx + 1] += 1
            }
        }
        for c in 0..<n { counts[c + 1] += counts[c] }
        cellStart = counts
        var fill = counts
        order = [Int32](repeating: 0, count: Int(counts[n]))
        for i in cellOf.indices where cellOf[i] >= 0 {
            let c = Int(cellOf[i])
            order[Int(fill[c])] = Int32(i)
            fill[c] += 1
        }
        cellBounds = [AABB](repeating: AABB(min: float3(repeating: .greatestFiniteMagnitude), max: float3(repeating: -.greatestFiniteMagnitude)), count: n)
        cellReach = [Float](repeating: 0, count: n)
        for c in 0..<n {
            for j in Int(cellStart[c])..<Int(cellStart[c + 1]) {
                let p = placed[Int(order[j])]
                let r = kinds[Int(p.kind)].radius * p.scale
                cellBounds[c].min = simd_min(cellBounds[c].min, p.center - r)
                cellBounds[c].max = simd_max(cellBounds[c].max, p.center + r)
                cellReach[c] = Swift.max(cellReach[c], p.reach)
            }
        }
    }

    /// A paint as an instance carries it: sRGB in 8 bits each, and how metallic in the top 8 (1 flat to 255).
    static func paintBits(_ c: float3, metallic: Float) -> UInt32 {
        let s = simd_clamp(simd_float3(pow(c.x, 1 / 2.2), pow(c.y, 1 / 2.2), pow(c.z, 1 / 2.2)), .zero, .one) * 255
        return UInt32(s.x) | UInt32(s.y) << 8 | UInt32(s.z) << 16 | UInt32(1 + simd_clamp(metallic, 0, 1) * 254) << 24
    }

    /// The colours cars are really bought in, in about the shares they are: mostly white, black, grey and silver, some
    /// blue and red, and the odd one of anything else. (Linear RGB, how metallic, how many in a hundred.)
    private static let carPaints: [(float3, Float, Float)] = [
        (float3(0.72, 0.72, 0.70), 0.0, 19), (float3(0.66, 0.65, 0.61), 0.5, 6), (float3(0.012, 0.012, 0.014), 0.35, 17),
        (float3(0.085, 0.090, 0.098), 0.9, 11), (float3(0.19, 0.195, 0.20), 0.9, 8), (float3(0.40, 0.41, 0.42), 1.0, 11),
        (float3(0.012, 0.028, 0.095), 0.8, 5), (float3(0.035, 0.12, 0.30), 0.8, 4), (float3(0.30, 0.012, 0.012), 0.2, 5),
        (float3(0.115, 0.010, 0.016), 0.8, 4), (float3(0.022, 0.055, 0.035), 0.7, 3), (float3(0.22, 0.17, 0.115), 0.9, 3),
        (float3(0.055, 0.035, 0.022), 0.9, 2), (float3(0.50, 0.12, 0.012), 0.6, 1), (float3(0.62, 0.40, 0.03), 0.0, 1),
    ]

    static func carPaint(at p: float3) -> UInt32 {
        let v = sin(p.x * 91.17 + p.z * 47.93) * 24634.6345
        var roll = (v - v.rounded(.down)) * carPaints.reduce(0) { $0 + $1.2 }
        for c in carPaints {
            roll -= c.2
            if roll <= 0 { return paintBits(c.0, metallic: c.1) }
        }
        return paintBits(carPaints[0].0, metallic: 0)
    }

    // MARK: per frame

    private var chunkFull: [Bool] = []

    private func alloc(_ bytes: Int) -> (MTLBuffer, Int)? {
        let aligned = (ringOffset + 255) & ~255
        guard aligned + bytes <= ringSize else { return nil }
        ringOffset = aligned + bytes
        return (ring[frame % ring.count], aligned)
    }

    private func upload(_ a: [Instance]) -> (MTLBuffer, Int)? {
        let n = a.count * MemoryLayout<Instance>.stride
        guard n > 0, let (b, o) = alloc(n) else { return nil }
        a.withUnsafeBytes { (b.contents() + o).copyMemory(from: $0.baseAddress!, byteCount: n) }
        return (b, o)
    }

    /// Picks what to draw from `eye`: the visible props within their ranges at their levels, and the casters near it.
    /// `full`: the chunks drawn in full, whose boxes that have models in their place are left to be drawn here.
    func prepare(eye: float3, viewProj: float4x4, full: [Int] = []) {
        let t0 = CACurrentMediaTime()
        if chunkFull.count != city.chunks.count { chunkFull = [Bool](repeating: false, count: city.chunks.count) }
        for c in full { chunkFull[c] = true }
        defer { for c in full { chunkFull[c] = false } }
        frame += 1
        ringOffset = 0
        for k in kinds.indices {
            for l in solid[k].indices {
                solid[k][l].removeAll(keepingCapacity: true)
                fading[k][l].removeAll(keepingCapacity: true)
                shadow[k][l].removeAll(keepingCapacity: true)
                middle[k][l].removeAll(keepingCapacity: true)
                wide[k][l].removeAll(keepingCapacity: true)
            }
        }
        let planes = PropField.planes(viewProj)
        func visible(_ c: float3, _ r: Float) -> Bool {
            for p in planes where p.x * c.x + p.y * c.y + p.z * c.z + p.w < -r { return false }
            return true
        }
        func visible(_ b: AABB) -> Bool {
            for p in planes {
                let v = float3(p.x >= 0 ? b.max.x : b.min.x, p.y >= 0 ? b.max.y : b.min.y, p.z >= 0 ? b.max.z : b.min.z)
                if p.x * v.x + p.y * v.y + p.z * v.z + p.w < 0 { return false }
            }
            return true
        }
        let half = city.half
        let reach = city.dress.isEmpty ? PropField.maxReach : PropField.dressReach
        // The finer levels are kept further off at the top steps.
        let finer: Float = rich ? 1.6 : 1
        let wideFar: Float = rich ? PropField.wideShadow.upperBound : 0
        let castFar = Swift.max(PropField.shadowReach, step >= 3 ? PropField.middleShadow.upperBound : 0, wideFar)
        let c0x = Swift.max(0, Int((eye.x - reach + half) / PropField.cellSize)), c1x = Swift.min(cellsPerSide - 1, Int((eye.x + reach + half) / PropField.cellSize))
        let c0z = Swift.max(0, Int((eye.z - reach + half) / PropField.cellSize)), c1z = Swift.min(cellsPerSide - 1, Int((eye.z + reach + half) / PropField.cellSize))
        var count = 0, shadows = 0
        if c0x <= c1x && c0z <= c1z {
            for cz in c0z...c1z {
                for cx in c0x...c1x {
                    let c = cz * cellsPerSide + cx
                    let s = Int(cellStart[c]), e = Int(cellStart[c + 1])
                    if s == e { continue }
                    let b = cellBounds[c]
                    let dc = length(simd_max(simd_max(b.min - eye, eye - b.max), .zero))
                    if dc > cellReach[c] { continue }
                    let inView = visible(b)
                    if !inView && dc > castFar { continue }
                    for j in s..<e {
                        let p = placed[Int(order[j])]
                        if p.gone { continue }
                        let d = simd_distance(p.center, eye)
                        if d > p.reach { continue }
                        let kind = kinds[Int(p.kind)]
                        let r = kind.radius * p.scale
                        let shadowNear = d < (p.interior ? PropField.shadowReachIndoors : PropField.shadowReach)
                        let seen = inView && visible(p.center, r) && (p.dressOf < 0 || chunkFull[Int(p.dressOf)])
                        // Bigger ones cast into the middle cascade, and the biggest into the wide one past where that ends,
                        // or a car past thirty metres hangs in the light. (The wide one draws the chunks' lighter meshes,
                        // which still have the boxes that models stand in for.)
                        let shadowMiddle = step >= 3 && !p.interior && r > 0.5 && d > PropField.middleShadow.lowerBound && d < PropField.middleShadow.upperBound
                        let shadowWide = d < wideFar && d > PropField.wideShadow.lowerBound && r > 0.85 && !p.interior && p.dressOf < 0
                        if !seen && !shadowNear && !shadowMiddle && !shadowWide { continue }
                        // Level, and how far into a cross-fade band.
                        let lodCount = kind.lods.count
                        var lod = 0, blend: Float = 0
                        let sw = kind.switches
                        let dd = d / (Swift.max(p.scale, 0.05) * finer)
                        for (i, at) in sw.enumerated() where i < lodCount - 1 {
                            let band = at * 0.12
                            if dd >= at + band * 0.5 { lod = i + 1 } else if dd > at - band * 0.5 {
                                lod = i
                                blend = (dd - (at - band * 0.5)) / band
                                break
                            } else { break }
                        }
                        // Fading out at the end of the range.
                        let out0 = p.reach * 0.85
                        let keep: Float = d > out0 && (p.dressOf < 0 || p.interior) ? Swift.max(0.02, 1 - (d - out0) / (p.reach - out0)) : 1
                        func inst(_ fade: Float) -> Instance {
                            Instance(r0: p.matrix.0, r1: p.matrix.1, r2: p.matrix.2, extra: float4(fade, p.skyVis, p.paintBits, (p.onGround ? 1 : 0) + (p.burnt ? 2 : 0) + (kind.packed ? 4 : 0)))
                        }
                        let k = Int(p.kind)
                        if seen {
                            if blend > 0 && lod + 1 < lodCount {
                                fading[k][lod].append(inst((1 - blend) * keep))
                                fading[k][lod + 1].append(inst(-blend * keep))
                                count += 2
                            } else if keep < 1 {
                                fading[k][lod].append(inst(keep))
                                count += 1
                            } else {
                                solid[k][lod].append(inst(1))
                                count += 1
                            }
                        }
                        if shadowNear {
                            let sl = Swift.min(lodCount - 1, d > 12 ? Swift.max(lod, 1) : lod)
                            shadow[k][sl].append(inst(1))
                            shadows += 1
                        }
                        if shadowMiddle {
                            middle[k][Swift.min(lodCount - 1, Swift.max(lod, 1))].append(inst(1))
                            shadows += 1
                        }
                        if shadowWide {
                            wide[k][Swift.min(lodCount - 1, 2)].append(inst(1))
                            shadows += 1
                        }
                    }
                }
            }
        }
        sceneBatches.removeAll(keepingCapacity: true)
        shadowBatches.removeAll(keepingCapacity: true)
        middleBatches.removeAll(keepingCapacity: true)
        wideBatches.removeAll(keepingCapacity: true)
        for k in kinds.indices {
            for l in solid[k].indices {
                if let (b, o) = upload(solid[k][l]) { sceneBatches.append(Batch(kind: k, lod: l, buffer: b, offset: o, count: solid[k][l].count, fade: false)) }
                if let (b, o) = upload(fading[k][l]) { sceneBatches.append(Batch(kind: k, lod: l, buffer: b, offset: o, count: fading[k][l].count, fade: true)) }
                if let (b, o) = upload(middle[k][l]) { middleBatches.append(Batch(kind: k, lod: l, buffer: b, offset: o, count: middle[k][l].count, fade: false)) }
                if let (b, o) = upload(shadow[k][l]) { shadowBatches.append(Batch(kind: k, lod: l, buffer: b, offset: o, count: shadow[k][l].count, fade: false)) }
                if let (b, o) = upload(wide[k][l]) { wideBatches.append(Batch(kind: k, lod: l, buffer: b, offset: o, count: wide[k][l].count, fade: false)) }
            }
        }
        prepareLoose(eye: eye)
        stats.instances = count
        stats.shadowInstances = shadows
        stats.ms = (CACurrentMediaTime() - t0) * 1000
    }

    /// Props blown off walls (`CityDamage.gone`), not drawn until a new match.
    private var hidden = Set<Int32>()

    /// Cars blown up (`CityDamage.wrecks`) are drawn as their wrecks, flattened and burnt, and props blown off walls
    /// not at all; any no longer in the lists (a new match) as they were.
    func applyDamage(wrecks: [Int32: CityDamage.Wreck], gone: Set<Int32>) {
        for i in hidden where !gone.contains(i) && Int(i) < placed.count { placed[Int(i)].gone = false }
        for i in gone where Int(i) >= 0 && Int(i) < placed.count { placed[Int(i)].gone = true }
        hidden = gone
        for (i, was) in wrecked where wrecks[i] == nil {
            placed[Int(i)] = was
            wrecked[i] = nil
        }
        for (i, w) in wrecks where wrecked[i] == nil && Int(i) >= 0 && Int(i) < placed.count {
            wrecked[i] = placed[Int(i)]
            var p = placed[Int(i)]
            let m = w.model
            p.matrix = (float4(m.columns.0.x, m.columns.1.x, m.columns.2.x, m.columns.3.x),
                        float4(m.columns.0.y, m.columns.1.y, m.columns.2.y, m.columns.3.y),
                        float4(m.columns.0.z, m.columns.1.z, m.columns.2.z, m.columns.3.z))
            p.center = w.center
            p.burnt = true
            placed[Int(i)] = p
        }
    }

    /// Models in place of boxes go with them when what they are part of comes down (`CityDamage.State.down`).
    func applyDown(_ down: PartBits) {
        for d in dressParts { placed[Int(d.placed)].gone = down.has(box: d.part) }
    }

    private static func planes(_ m: float4x4) -> [float4] {
        let r0 = float4(m.columns.0.x, m.columns.1.x, m.columns.2.x, m.columns.3.x)
        let r1 = float4(m.columns.0.y, m.columns.1.y, m.columns.2.y, m.columns.3.y)
        let r2 = float4(m.columns.0.z, m.columns.1.z, m.columns.2.z, m.columns.3.z)
        let r3 = float4(m.columns.0.w, m.columns.1.w, m.columns.2.w, m.columns.3.w)
        // Reversed-Z, infinitely far: left, right, bottom, top and near; normalised for sphere tests.
        return [r3 + r0, r3 - r0, r3 + r1, r3 - r1, r3 - r2].map { p in p / Swift.max(length(float3(p.x, p.y, p.z)), 1e-6) }
    }

    // MARK: pieces of props, broken (`PropFracture`)

    /// The pieces of props lying loose this frame (`Game.looseProps`): drawn as the props they are of, cut the same way.
    var loose: [LooseProp] = []
    /// A model's triangles sorted by the piece they go with: each piece's run of each submesh in `indices`.
    private struct Cut {
        let model: Model
        let lod: Int
        let indices: MTLBuffer
        let runs: [[(start: Int, count: Int)]]
    }
    private var cuts: [Int: Cut] = [:]
    private var looseBatch: (buffer: MTLBuffer, offset: Int, list: [(kind: Int, part: Int, cut: Cut, near: Bool)])?

    private func cut(_ kind: Int, _ parts: Int) -> Cut? {
        let key = kind << 8 | parts
        if let c = cuts[key] { return c }
        let k = kinds[kind]
        let lod = k.lods.firstIndex { $0.submeshes.reduce(0) { $0 + $1.indexCount } < 45_000 } ?? k.lods.count - 1
        let m = k.lods[lod]
        let v = m.vertexBuffer.contents().bindMemory(to: Vertex.self, capacity: m.vertexBuffer.length / MemoryLayout<Vertex>.stride)
        let idx = m.indexBuffer.contents().bindMemory(to: UInt32.self, capacity: m.indexBuffer.length / 4)
        let seeds = PropFracture.seeds(k.name, k.lods[0].bounds, parts)
        var out: [UInt32] = []
        var runs = [[(start: Int, count: Int)]](repeating: [], count: seeds.count)
        for s in m.submeshes {
            var by = [[UInt32]](repeating: [], count: seeds.count)
            for i in stride(from: s.indexStart, to: s.indexStart + s.indexCount - 2, by: 3) {
                let a = v[Int(idx[i])], b = v[Int(idx[i + 1])], c = v[Int(idx[i + 2])]
                let mid = float3(a.px + b.px + c.px, a.py + b.py + c.py, a.pz + b.pz + c.pz) / 3
                by[PropFracture.nearest(mid, seeds)] += [idx[i], idx[i + 1], idx[i + 2]]
            }
            for p in by.indices {
                runs[p].append((out.count, by[p].count))
                out += by[p]
            }
        }
        guard !out.isEmpty, let buffer = device.makeBuffer(bytes: out, length: out.count * 4, options: .storageModeShared) else { return nil }
        let c = Cut(model: m, lod: lod, indices: buffer, runs: runs)
        cuts[key] = c
        return c
    }

    private func prepareLoose(eye: float3) {
        looseBatch = nil
        guard !loose.isEmpty else { return }
        var inst: [Instance] = []
        var list: [(kind: Int, part: Int, cut: Cut, near: Bool)] = []
        for l in loose where Int(l.prop) < city.props.count {
            let p = placed[Int(l.prop)]
            let m = l.matrix
            let at = float3(m.columns.3.x, m.columns.3.y, m.columns.3.z)
            let d = length(at - eye)
            guard d < p.reach, let c = cut(Int(p.kind), Int(l.parts)), Int(l.part) < c.runs.count else { continue }
            inst.append(Instance(r0: float4(m.columns.0.x, m.columns.1.x, m.columns.2.x, m.columns.3.x),
                                 r1: float4(m.columns.0.y, m.columns.1.y, m.columns.2.y, m.columns.3.y),
                                 r2: float4(m.columns.0.z, m.columns.1.z, m.columns.2.z, m.columns.3.z),
                                 extra: float4(1, p.skyVis, p.paintBits, kinds[Int(p.kind)].packed ? 4 : 0)))
            list.append((Int(p.kind), Int(l.part), c, d < PropField.shadowReach))
        }
        if let (b, o) = upload(inst) { looseBatch = (b, o, list) }
    }

    private func encodeLoose(_ enc: MTLRenderCommandEncoder, shadow: Bool) {
        guard let batch = looseBatch else { return }
        var bound: MTLBuffer?
        for (i, l) in batch.list.enumerated() where !shadow || l.near {
            let kind = kinds[l.kind]
            if bound !== l.cut.model.vertexBuffer {
                bound = l.cut.model.vertexBuffer
                enc.setVertexBuffer(bound, offset: 0, index: 0)
            }
            enc.setVertexBuffer(batch.buffer, offset: batch.offset + i * MemoryLayout<Instance>.stride, index: 4)
            for (si, sub) in l.cut.model.submeshes.enumerated() {
                let run = l.cut.runs[l.part][si]
                guard run.count > 0 else { continue }
                let clip = kind.alphaCut[l.cut.lod][si]
                if shadow { enc.setRenderPipelineState(clip > 0 ? pShadowCut : pShadow) } else { enc.setLitPipeline(clip > 0 ? pFade : pScene) }
                if !shadow || clip > 0 {
                    var u = draw(for: sub, paint: !shadow && kind.paint[l.cut.lod][si], cut: clip, kind: shadow ? nil : kind, surface: shadow ? .plain : kind.surfaces[l.cut.lod][si])
                    enc.setFragmentBytes(&u, length: MemoryLayout<Draw>.stride, index: 2)
                    enc.setFragmentTexture(sub.material.albedo, index: 0)
                }
                if !shadow {
                    enc.setFragmentTexture(sub.material.normal, index: 1)
                    enc.setFragmentTexture(sub.material.arm, index: 2)
                }
                enc.drawIndexedPrimitives(type: .triangle, indexCount: run.count, indexType: .uint32, indexBuffer: l.cut.indices, indexBufferOffset: run.start * 4)
                stats.drawCalls += 1
                stats.triangles += run.count / 3
            }
        }
    }

    // MARK: encoding

    private func draw(for sub: Submesh, paint: Bool, cut: Float, kind: Kind? = nil, surface: Surface = .plain) -> Draw {
        Draw(metallic: sub.material.metallic, roughness: sub.material.roughness, normalStrength: sub.material.normalStrength,
             alphaCut: cut, specular: sub.material.specular, paint: paint ? 1 : 0, kind: surface.rawValue, weather: PropField.plain ? -1 : 1,
             cabinLo: kind?.cabinLo ?? float4(), cabinHi: kind?.cabinHi ?? float4())
    }

    /// Into a shadow cascade (the light's matrix is bound at buffer 1).
    func encodeShadow(_ enc: MTLRenderCommandEncoder, cascade: Int) {
        if cascade == 0 {
            stats.drawCalls = 0
            stats.triangles = 0
        }
        if cascade == 0 { encodeLoose(enc, shadow: true) }
        for batch in cast(into: cascade) {
            let kind = kinds[batch.kind]
            let model = kind.lods[batch.lod]
            enc.setVertexBuffer(model.vertexBuffer, offset: 0, index: 0)
            enc.setVertexBuffer(batch.buffer, offset: batch.offset, index: 4)
            for (si, sub) in model.submeshes.enumerated() {
                let cut = kind.alphaCut[batch.lod][si]
                if cut > 0 {
                    enc.setRenderPipelineState(pShadowCut)
                    var u = draw(for: sub, paint: false, cut: cut)
                    enc.setFragmentBytes(&u, length: MemoryLayout<Draw>.stride, index: 2)
                    enc.setFragmentTexture(sub.material.albedo, index: 0)
                } else {
                    enc.setRenderPipelineState(pShadow)
                }
                enc.drawIndexedPrimitives(type: .triangle, indexCount: sub.indexCount, indexType: .uint32, indexBuffer: model.indexBuffer,
                                          indexBufferOffset: sub.indexStart * 4, instanceCount: batch.count)
                stats.drawCalls += 1
                stats.triangles += sub.indexCount / 3 * batch.count
            }
        }
    }

    /// Into the scene (frame uniforms at buffer 1, the sky at texture 3 and the shadow map at texture 4 are bound).
    func encodeScene(_ enc: MTLRenderCommandEncoder) {
        enc.setCullMode(.none)
        var current: MTLRenderPipelineState?
        for batch in sceneBatches {
            let kind = kinds[batch.kind]
            let model = kind.lods[batch.lod]
            enc.setVertexBuffer(model.vertexBuffer, offset: 0, index: 0)
            enc.setVertexBuffer(batch.buffer, offset: batch.offset, index: 4)
            for (si, sub) in model.submeshes.enumerated() {
                let cut = kind.alphaCut[batch.lod][si]
                let p: MTLRenderPipelineState = batch.fade || cut > 0 ? pFade : pScene
                if p !== current {
                    enc.setLitPipeline(p)
                    current = p
                }
                var u = draw(for: sub, paint: kind.paint[batch.lod][si], cut: cut, kind: kind, surface: kind.surfaces[batch.lod][si])
                enc.setFragmentBytes(&u, length: MemoryLayout<Draw>.stride, index: 2)
                enc.setFragmentTexture(sub.material.albedo, index: 0)
                enc.setFragmentTexture(sub.material.normal, index: 1)
                enc.setFragmentTexture(sub.material.arm, index: 2)
                enc.drawIndexedPrimitives(type: .triangle, indexCount: sub.indexCount, indexType: .uint32, indexBuffer: model.indexBuffer,
                                          indexBufferOffset: sub.indexStart * 4, instanceCount: batch.count)
                stats.drawCalls += 1
                stats.triangles += sub.indexCount / 3 * batch.count
            }
        }
        encodeLoose(enc, shadow: false)
        enc.setCullMode(.back)
    }
}

/// Reads the props `build_props.py` writes: one glTF whose meshes are the levels of detail, one material per primitive,
/// pictures shared by every level. Returns nil for any other glTF (the caller falls back to the general loader).
enum PropGLTF {
    struct Level {
        let model: Model
        let paint: [Bool]
        let alphaCut: [Float]
        let surfaces: [PropField.Surface]
        /// A vehicle's windows, all together.
        let glass: AABB?
    }

    /// What part of a vehicle a material is, by its picture's name (`build_props.py` names them after the source's).
    private static func surface(_ file: String, tall: Bool) -> PropField.Surface {
        let f = file.lowercased()
        if f.contains("glass") || f.hasPrefix("flat_") { return tall ? .glass : .lamp }
        if f.contains("optics") { return .lamp }
        if f.contains("wheel") || f.contains("wheek") { return .wheel }
        return .bodywork
    }

    /// The same for a modelled van (`build_street_props.py`), by its material's name.
    private static func vanSurface(_ material: String) -> PropField.Surface {
        if material.hasSuffix("_pane") { return .glass }
        if material.hasSuffix("_glass") { return .lamp }
        return material.hasSuffix("_paint") ? .bodywork : .plain
    }

    static func load(_ file: URL, name: String, device: MTLDevice, textures: TextureLibrary) -> [Level]? {
        guard let data = try? Data(contentsOf: file),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let asset = json["asset"] as? [String: Any], (asset["generator"] as? String)?.hasPrefix("Slipstream build_props") == true,
              let meshes = json["meshes"] as? [[String: Any]], let buffersJson = json["buffers"] as? [[String: Any]],
              let uri = buffersJson.first?["uri"] as? String,
              let bin = try? Data(contentsOf: file.deletingLastPathComponent().appendingPathComponent(uri)) else { return nil }
        let dir = file.deletingLastPathComponent()
        let views = json["bufferViews"] as? [[String: Any]] ?? []
        let accessors = json["accessors"] as? [[String: Any]] ?? []
        let materialsJson = json["materials"] as? [[String: Any]] ?? []
        let texturesJson = json["textures"] as? [[String: Any]] ?? []
        let imagesJson = json["images"] as? [[String: Any]] ?? []

        func imageURL(_ t: Int?) -> URL? {
            guard let t, t < texturesJson.count, let s = texturesJson[t]["source"] as? Int, s < imagesJson.count,
                  let u = imagesJson[s]["uri"] as? String else { return nil }
            // Pictures are shared between props (`../prop_textures/`): one path for each, so each loads once.
            return dir.appendingPathComponent(u).standardizedFileURL
        }
        var materials: [(Material, Bool, Float)] = []
        for m in materialsJson {
            let pbr = m["pbrMetallicRoughness"] as? [String: Any] ?? [:]
            let a = imageURL((pbr["baseColorTexture"] as? [String: Any])?["index"] as? Int)
            let n = imageURL((m["normalTexture"] as? [String: Any])?["index"] as? Int)
            let r = imageURL((pbr["metallicRoughnessTexture"] as? [String: Any])?["index"] as? Int)
            let mat = Material(albedo: a.map { textures.load($0, srgb: true) } ?? textures.white,
                               normal: n.map { textures.load($0, srgb: false) } ?? textures.flatNormal,
                               arm: r.map { textures.load($0, srgb: false) } ?? textures.defaultARM)
            mat.metallic = 1
            mat.roughness = 1
            mat.normalStrength = n == nil ? 0 : 1
            mat.albedoFile = a
            mat.armFile = r
            let paint = (a?.lastPathComponent.contains("_paint") ?? false) && (m["extras"] as? [String: Any])?["paint"] as? Bool != false
            let cut: Float = (m["alphaMode"] as? String) == "MASK" ? Float((m["alphaCutoff"] as? NSNumber)?.floatValue ?? 0.5) : 0
            materials.append((mat, paint, cut))
        }
        guard !materials.isEmpty else { return nil }
        let vehicle = name.hasPrefix("veh_"), van = name.hasPrefix("dr_food_truck")

        func floats(_ i: Int, _ comps: Int) -> [Float] {
            let acc = accessors[i], view = views[acc["bufferView"] as! Int]
            let count = acc["count"] as! Int
            let off = (view["byteOffset"] as? Int ?? 0) + (acc["byteOffset"] as? Int ?? 0)
            var out = [Float](repeating: 0, count: count * comps)
            _ = out.withUnsafeMutableBytes { bin.copyBytes(to: $0, from: off..<(off + count * comps * 4)) }
            return out
        }
        func indices(_ i: Int) -> [UInt32] {
            let acc = accessors[i], view = views[acc["bufferView"] as! Int]
            let count = acc["count"] as! Int
            let off = (view["byteOffset"] as? Int ?? 0) + (acc["byteOffset"] as? Int ?? 0)
            var out = [UInt32](repeating: 0, count: count)
            _ = out.withUnsafeMutableBytes { bin.copyBytes(to: $0, from: off..<(off + count * 4)) }
            return out
        }

        var levels: [Level] = []
        for (li, mesh) in meshes.enumerated() {
            var verts: [Vertex] = []
            var idx: [UInt32] = []
            var subs: [Submesh] = []
            var paint: [Bool] = []
            var cuts: [Float] = []
            var surfaces: [PropField.Surface] = []
            var glass: AABB?
            for prim in mesh["primitives"] as? [[String: Any]] ?? [] {
                guard let attrs = prim["attributes"] as? [String: Int], let pa = attrs["POSITION"], let ia = prim["indices"] as? Int else { continue }
                let p = floats(pa, 3)
                let n = attrs["NORMAL"].map { floats($0, 3) } ?? [Float](repeating: 0, count: p.count)
                let t = attrs["TEXCOORD_0"].map { floats($0, 2) } ?? [Float](repeating: 0, count: p.count / 3 * 2)
                // Its own colour, and in the alpha how open to the sky (the fraction) and how much of an edge it is (over 63).
                let c = attrs["COLOR_0"].map { floats($0, 4) }
                let base = UInt32(verts.count)
                var lo = float3(repeating: .greatestFiniteMagnitude), hi = -lo
                for i in 0..<(p.count / 3) {
                    verts.append(Vertex(px: p[i * 3], py: p[i * 3 + 1], pz: p[i * 3 + 2], nx: n[i * 3], ny: n[i * 3 + 1], nz: n[i * 3 + 2],
                                        u: t[i * 2], v: t[i * 2 + 1], lr: c?[i * 4] ?? 1, lg: c?[i * 4 + 1] ?? 1, lb: c?[i * 4 + 2] ?? 1,
                                        ao: c?[i * 4 + 3] ?? 0.999))
                    lo = simd_min(lo, float3(p[i * 3], p[i * 3 + 1], p[i * 3 + 2]))
                    hi = simd_max(hi, float3(p[i * 3], p[i * 3 + 1], p[i * 3 + 2]))
                }
                let start = idx.count
                idx.append(contentsOf: indices(ia).map { $0 + base })
                let mi = Swift.min(prim["material"] as? Int ?? 0, materials.count - 1)
                subs.append(Submesh(indexStart: start, indexCount: idx.count - start, material: materials[mi].0))
                paint.append(materials[mi].1)
                cuts.append(materials[mi].2)
                let s = vehicle ? surface(materials[mi].0.albedoFile?.lastPathComponent ?? "", tall: hi.z - lo.z > 0.8)
                    : van && mi < materialsJson.count ? vanSurface(materialsJson[mi]["name"] as? String ?? "") : .plain
                surfaces.append(s)
                if s == .glass { glass = AABB(min: simd_min(glass?.min ?? lo, lo), max: simd_max(glass?.max ?? hi, hi)) }
            }
            guard !verts.isEmpty, !idx.isEmpty else { continue }
            var mn = float3(repeating: .greatestFiniteMagnitude), mx = -mn
            for v in verts {
                mn = simd_min(mn, float3(v.px, v.py, v.pz))
                mx = simd_max(mx, float3(v.px, v.py, v.pz))
            }
            let vb = device.makeBuffer(bytes: verts, length: verts.count * MemoryLayout<Vertex>.stride, options: .storageModeShared)!
            let ib = device.makeBuffer(bytes: idx, length: idx.count * 4, options: .storageModeShared)!
            vb.label = "\(name) lod\(li)"
            levels.append(Level(model: Model(name: name, vertexBuffer: vb, indexBuffer: ib, submeshes: subs, bounds: AABB(min: mn, max: mx)),
                                paint: paint, alphaCut: cuts, surfaces: surfaces, glass: glass))
        }
        return levels
    }
}
