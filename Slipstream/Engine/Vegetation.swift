import Foundation
import Metal
import QuartzCore
import simd

/// Draws the big map's trees, shrubs, weeds, grass and limestone (`WorldStream` owns one and calls it each frame).
///
/// - **Trees** come in three levels: the full mesh (bark and alpha-cut leaf cards) close up, a lighter mesh (the limbs
///   and a third of the cards, bigger) further out, and an impostor past that: a card facing the eye showing the tree
///   as seen from that direction, blended from three of 64 views baked from the tree itself at launch. Levels
///   cross-fade by dithering over a few metres, each pixel drawn by one level or the other, so nothing pops. Every
///   tree on the map has its impostor in one instanced draw; the GPU drops the ones closer than the impostor range.
/// - **Shrubs, weeds and flowers** are scattered from the cover map (by hashing where they stand, the same on every
///   Mac): yard shrubs along house foundations, wild shrubs at park edges, roadsides and under trees, weeds and
///   dandelions in the grass.
/// - **Grass** is drawn blade by blade round the camera (`GrassField`, Grass.swift), only where the ground is grass, dry
///   grass or turf and nothing stands on it (a mask built from the city's boxes), sinking into the ground by 50 m.
/// - **Limestone**: the Hill Country boulders and ledges, drawn in place of their props out to a kilometre.
/// Wind sways it all in the vertex shaders.
final class Vegetation {
    struct Model {
        let lod0: VegMesh
        let lod1: VegMesh
        var impostorLayer: Int = -1
    }
    struct Stats {
        var meshInstances = 0
        var impostors = 0
        var grassBlades = 0
        var scatter = 0
        var drawCalls = 0
        var triangles = 0
        var prepareMs: Double = 0
    }
    private(set) var stats = Stats()

    let device: MTLDevice
    let city: CityModel
    private var models: [Model] = []
    /// For each `TreeSpecies`, the models it may be drawn with (a missing species falls back to another).
    private var speciesModels: [[Int]] = []
    private var yardShrubs: [Int] = [], wildShrubs: [Int] = [], smallPlants: [Int] = []
    /// The bush props' names, and the shrubs drawn in their place, as large.
    private var brush: [String: Int] = [:]
    /// Prop model index (the city's) to vegetation model, for the limestone drawn in place of props.
    private(set) var propModel: [Int: Int] = [:]

    private var pVeg, pVegShadow, pImp, pImpShadow: MTLRenderPipelineState!
    private var dsWrite: MTLDepthStencilState!

    // Impostors.
    static let frames = 8
    static let frameSize = 64
    private var impAlbedo: MTLTexture?
    private var impNormal: MTLTexture?
    private var impLayers: MTLBuffer?
    private var impInstances: MTLBuffer?
    private var impCount = 0

    /// The grass (Grass.swift), and what the renderer tells it each frame.
    private(set) var grass: GrassField?
    private var grassStep = GraphicsQuality.top
    private var grassPicture: Float = 1080
    private var skyTexture: MTLTexture?, shadowTexture: MTLTexture?
    func setGrass(step: Int, sky: MTLTexture?, shadowMap: MTLTexture?, pictureHeight: Float) {
        grassStep = step
        skyTexture = sky
        shadowTexture = shadowMap
        grassPicture = pictureHeight
    }

    // Scattered plants, by chunk (built in the background).
    struct Scatter {
        var position: float3
        var yaw: Float
        var scale: Float
        var model: Int32
        var range: Float
    }
    private var scatter: [[Scatter]] = []
    /// The limestone: each rock's transform (rows), where it stands, its model and how far it is drawn.
    private struct Rock {
        var r0, r1, r2: float4
        var position: float3
        var scale: Float
        var model: Int32
        var range: Float
    }
    private var rocks: [Rock] = []
    private var ready = false
    private let lock = NSLock()
    private var pendingMask: [UInt8]?
    private var pendingField: [UInt8]?
    private var pendingWeeds: [Int32: [float3]] = [:]
    private var pendingScatter: [[Scatter]]?

    // Per frame.
    private var ring: [MTLBuffer] = []
    private var ringOffset = 0
    private var frameIndex = 0
    private let ringSize = 6 << 20
    private struct Batch {
        let mesh: VegMesh
        let buffer: MTLBuffer
        let offset: Int
        let count: Int
    }
    private var sceneBatches: [Batch] = []
    private var shadowBatches: [[Batch]] = [[], []]
    private var frame = VegFrameGPU()
    /// For measuring what each part costs: SLIPSTREAM_VEG_OFF=grass,impostors,meshes,shadows leaves those out.
    private static let off: Set<String> = Set((ProcessInfo.processInfo.environment["SLIPSTREAM_VEG_OFF"] ?? "").split(separator: ",").map(String.init))

    struct VegFrameGPU {
        var eyeTime = float4.zero
        var wind = float4(0.8, 0.6, 1, 1)
        var lightDir = float4.zero
        var imp = float4(140, 160, Float(Vegetation.frames), 1)
        var grass = float4.zero
        var grassOrigin = float4.zero
    }
    struct VegInstanceGPU {
        var r0, r1, r2: float4
        var p: float4
    }
    struct ImpInstanceGPU {
        var posScale: float4
        var info: float4
    }

    // Distances, metres (for a tree of 12 m; bigger ones switch further out).
    static let lod1From: Float = 38, lod1Band: Float = 8
    static let impFrom: Float = 135, impBand: Float = 20
    /// In the wide shadow cascade impostors take over much sooner: a tree's shade far off needs no leaves.
    static let shadowImpFrom: Float = 50
    /// The graphics slider's (`GraphicsQuality.treeDetail`): all three distances above times this.
    var treeDetail: Float = 1
    private var shadowImpNear: Float = Vegetation.shadowImpFrom

    init?(device: MTLDevice, queue: MTLCommandQueue, library: MTLLibrary, textures: TextureLibrary, city: CityModel,
          propNames: [String], propBounds: [AABB]) {
        self.device = device
        self.city = city
        let t0 = Date()
        bakeLibrary = library
        guard buildPipelines(library) else { return nil }
        loadModels(textures: textures, propNames: propNames)
        guard !models.isEmpty else {
            print("vegetation: no models (run Tools/build_austin_trees.py)")
            return nil
        }
        for _ in 0..<3 { ring.append(device.makeBuffer(length: ringSize, options: .storageModeShared)!) }
        bakeImpostors(queue: queue)
        buildImpostorInstances()
        grass = GrassField(device: device, library: library, city: city)
        collectRocks()
        scatter = [[Scatter]](repeating: [], count: city.chunksPerSide * city.chunksPerSide)
        let t1 = Date()
        // The grass mask and the scattered plants take a moment: built off the render thread.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let started = Date()
            let (mask, built) = self.buildGrassMask(propBounds: propBounds)
            let sc = self.buildScatter(mask: mask, built: built)
            let field = GrassField.buildField(city: city, mask: mask, built: built)
            let weeds = PlantField.findWeeds(city: city, built: built)
            self.lock.lock()
            self.pendingMask = mask
            self.pendingField = field
            self.pendingWeeds = weeds
            self.pendingScatter = sc
            self.lock.unlock()
            print(String(format: "vegetation: grass mask and %d plants in %.2fs (mask %.0f MB)", sc.reduce(0) { $0 + $1.count },
                         Date().timeIntervalSince(started), Double(mask.count) / 1e6))
        }
        print(String(format: "vegetation: %d models, %d impostor views, %d trees, ready in %.2fs; %.0f MB", models.count,
                     (impAlbedo?.arrayLength ?? 0) * Vegetation.frames * Vegetation.frames, impCount, t1.timeIntervalSince(t0),
                     Double(memoryBytes) / 1e6))
    }

    /// GPU memory the vegetation holds: meshes, every texture its materials use, the impostors, the grass, the
    /// instance rings.
    var memoryBytes: Int {
        var seen = Set<ObjectIdentifier>()
        var total = 0
        func add(_ r: MTLResource?) {
            guard let r, seen.insert(ObjectIdentifier(r)).inserted else { return }
            total += r.allocatedSize
        }
        for m in models {
            for mesh in [m.lod0, m.lod1] {
                add(mesh.vertexBuffer)
                add(mesh.indexBuffer)
                for p in mesh.parts {
                    add(p.albedo)
                    add(p.normal)
                }
            }
        }
        [impAlbedo, impNormal].forEach { add($0) }
        grass?.resources.forEach { add($0) }
        [impLayers, impInstances].forEach { add($0) }
        ring.forEach { add($0) }
        return total
    }

    /// Whether the grass and scattered plants are in (for screenshots and benchmarks).
    var isSettled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return ready || pendingMask != nil
    }

    // MARK: setup

    private func buildPipelines(_ lib: MTLLibrary) -> Bool {
        func make(_ vs: String, _ fs: String?, color: Bool, attachments: Int = 1) -> MTLRenderPipelineState? {
            let d = MTLRenderPipelineDescriptor()
            guard let v = lib.makeFunction(name: vs) else {
                print("vegetation: no shader \(vs)")
                return nil
            }
            d.vertexFunction = v
            if let fs { d.fragmentFunction = lib.makeFunction(name: fs) }
            if color {
                for k in 0..<attachments { d.colorAttachments[k].pixelFormat = attachments == 1 ? .rgba16Float : .rgba8Unorm }
            }
            d.depthAttachmentPixelFormat = .depth32Float
            do { return try device.makeRenderPipelineState(descriptor: d) } catch {
                print("vegetation pipeline \(vs) failed: \(error)")
                return nil
            }
        }
        pVeg = make("veg_vs", "veg_fs", color: true)
        pVegShadow = make("veg_shadow_vs", "veg_shadow_fs", color: false)
        pImp = make("imp_vs", "imp_fs", color: true)
        pImpShadow = make("imp_shadow_vs", "imp_shadow_fs", color: false)
        let dd = MTLDepthStencilDescriptor()
        dd.depthCompareFunction = .lessEqual
        dd.isDepthWriteEnabled = true
        dsWrite = device.makeDepthStencilState(descriptor: dd)
        return pVeg != nil && pVegShadow != nil && pImp != nil && pImpShadow != nil
    }

    private func loadModels(textures: TextureLibrary, propNames: [String]) {
        let trees = VegetationLoader.manifest("trees.json")?["species"] as? [String: Any] ?? [:]
        let scans = VegetationLoader.manifest("scans.json") ?? [:]
        // A species fetched from Sketchfab (scans.json) takes the place of the generated one.
        var species = trees
        for (k, v) in scans["species"] as? [String: Any] ?? [:] { species[k] = v }
        func add(_ entry: [String: Any], wind: Float) -> Int? {
            guard let l0 = entry["lod0"] as? String, let l1 = entry["lod1"] as? String,
                  let m0 = VegetationLoader.load(l0, device: device, textures: textures, windAmp: wind),
                  let m1 = VegetationLoader.load(l1, device: device, textures: textures, windAmp: wind) else { return nil }
            models.append(Model(lod0: m0, lod1: m1))
            return models.count - 1
        }
        speciesModels = [[Int]](repeating: [], count: TreeSpecies.allCases.count)
        for s in TreeSpecies.allCases {
            guard let e = species[s.name] as? [String: Any], let variants = e["variants"] as? [[String: Any]] else { continue }
            let wind: Float = s == .bush ? 0.05 : s == .palm ? 0.5 : s == .cypress || s == .pecan ? 0.4 : 0.3
            for v in variants {
                guard let i = add(v, wind: wind) else { continue }
                // Sketchfab trees are scaled to the species' height; generated ones are made at it.
                speciesModels[Int(s.rawValue)].append(i)
            }
        }
        // What stands in for a species that isn't there: palms are crepe myrtles until the Sketchfab palm is fetched.
        let fallback: [TreeSpecies: [TreeSpecies]] = [.palm: [.crepeMyrtle, .liveOak], .cypress: [.pecan, .liveOak], .cedarElm: [.liveOak],
                                                      .pecan: [.cedarElm, .liveOak], .crepeMyrtle: [.liveOak], .juniper: [.liveOak],
                                                      .bush: [.crepeMyrtle], .liveOak: [.cedarElm, .pecan]]
        for s in TreeSpecies.allCases where speciesModels[Int(s.rawValue)].isEmpty {
            for f in fallback[s] ?? [] where !speciesModels[Int(f.rawValue)].isEmpty {
                speciesModels[Int(s.rawValue)] = speciesModels[Int(f.rawValue)]
                print("vegetation: no \(s.name) models, drawn as \(f.name)")
                break
            }
        }
        // Yaupon, sage, rosemary, lantana, agaves (Tools/build_yard_shrubs.py).
        for e in scans["yard"] as? [[String: Any]] ?? [] { if let i = add(e, wind: 0.05) { yardShrubs.append(i) } }
        if yardShrubs.isEmpty { yardShrubs = speciesModels[Int(TreeSpecies.bush.rawValue)] }
        for (name, e) in scans["brush"] as? [String: Any] ?? [:] { if let e = e as? [String: Any], let i = add(e, wind: 0.05) { brush[name] = i } }
        for e in scans["shrubs"] as? [[String: Any]] ?? [] { if let i = add(e, wind: 0.08) { wildShrubs.append(i) } }
        for e in scans["small"] as? [[String: Any]] ?? [] { if let i = add(e, wind: 0.04) { smallPlants.append(i) } }
        // Limestone in place of the boulder props (same sizes, so their collision still fits) and the new ledges.
        let rockEntries = scans["rocks"] as? [String: Any] ?? [:]
        let replace = ["fr_rock_a": "ls_rock_a", "fr_rock_b": "ls_rock_b", "fr_rock_c": "ls_rock_c"]
        var rockModel: [String: Int] = [:]
        for (name, e) in rockEntries {
            if let e = e as? [String: Any], let i = add(e, wind: 0) { rockModel[name] = i }
        }
        for (pi, name) in propNames.enumerated() {
            if let m = rockModel[replace[name] ?? name] { propModel[pi] = m }
        }
    }

    /// Bakes each tree's impostor: 8 x 8 views over the upper half of a sphere round it (hemi-octahedral: the views
    /// spread evenly from level to straight down), its colour, coverage, normal and sky light in each.
    private func bakeImpostors(queue: MTLCommandQueue) {
        var treeModels: [Int] = []
        for s in TreeSpecies.allCases where s != .bush {
            for m in speciesModels[Int(s.rawValue)] where !treeModels.contains(m) { treeModels.append(m) }
        }
        bakeWith(treeModels, queue: queue)
    }

    private var bakeLibrary: MTLLibrary?

    private func bakeWith(_ treeModels: [Int], queue: MTLCommandQueue) {
        guard !treeModels.isEmpty, let lib = bakeLibrary else { return }
        let N = Vegetation.frames, F = Vegetation.frameSize, S = N * F
        func array(_ format: MTLPixelFormat) -> MTLTexture {
            let d = MTLTextureDescriptor()
            d.textureType = .type2DArray
            d.pixelFormat = format
            d.width = S
            d.height = S
            d.arrayLength = treeModels.count
            d.mipmapLevelCount = Int(log2(Double(S))) + 1
            d.usage = [.shaderRead, .renderTarget]
            d.storageMode = .private
            return device.makeTexture(descriptor: d)!
        }
        impAlbedo = array(.rgba8Unorm)
        impNormal = array(.rgba8Unorm)
        let dd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: S, height: S, mipmapped: false)
        dd.usage = .renderTarget
        dd.storageMode = .private
        let depth = device.makeTexture(descriptor: dd)!
        let pd = MTLRenderPipelineDescriptor()
        pd.vertexFunction = lib.makeFunction(name: "veg_bake_vs")
        pd.fragmentFunction = lib.makeFunction(name: "veg_bake_fs")
        pd.colorAttachments[0].pixelFormat = .rgba8Unorm
        pd.colorAttachments[1].pixelFormat = .rgba8Unorm
        pd.depthAttachmentPixelFormat = .depth32Float
        guard let pBake = try? device.makeRenderPipelineState(descriptor: pd), let cb = queue.makeCommandBuffer() else { return }
        var layers: [float4] = []
        for (layer, mi) in treeModels.enumerated() {
            let mesh = models[mi].lod0
            let mid = (mesh.boundsMin.y + mesh.boundsMax.y) * 0.5
            let R = mesh.viewRadius * 1.02
            layers.append(float4(mid, R, 0, 0))
            models[mi].impostorLayer = layer
            let rp = MTLRenderPassDescriptor()
            rp.colorAttachments[0].texture = impAlbedo
            rp.colorAttachments[0].slice = layer
            rp.colorAttachments[1].texture = impNormal
            rp.colorAttachments[1].slice = layer
            for k in 0..<2 {
                rp.colorAttachments[k].loadAction = .clear
                rp.colorAttachments[k].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
                rp.colorAttachments[k].storeAction = .store
            }
            rp.depthAttachment.texture = depth
            rp.depthAttachment.loadAction = .clear
            rp.depthAttachment.clearDepth = 1
            rp.depthAttachment.storeAction = .dontCare
            guard let enc = cb.makeRenderCommandEncoder(descriptor: rp) else { continue }
            enc.setRenderPipelineState(pBake)
            enc.setDepthStencilState(dsWrite)
            enc.setCullMode(.none)
            enc.setVertexBuffer(mesh.vertexBuffer, offset: 0, index: 0)
            let C = float3(0, mid, 0)
            for j in 0..<N {
                for i in 0..<N {
                    let a = Float(i) / Float(N - 1) * 2 - 1, b = Float(j) / Float(N - 1) * 2 - 1
                    let px = (a + b) * 0.5, pz = (a - b) * 0.5
                    let D = normalize(float3(px, Swift.max(0, 1 - abs(px) - abs(pz)), pz))
                    let view = float4x4.lookAt(eye: C + D * R * 2, target: C, up: float3(0, 1, 0))
                    var vp = float4x4.ortho(left: -R, right: R, bottom: -R, top: R, near: 0.01, far: R * 4) * view
                    enc.setViewport(MTLViewport(originX: Double(i * F), originY: Double(j * F), width: Double(F), height: Double(F), znear: 0, zfar: 1))
                    enc.setScissorRect(MTLScissorRect(x: i * F, y: j * F, width: F, height: F))
                    enc.setVertexBytes(&vp, length: MemoryLayout<float4x4>.stride, index: 1)
                    for part in mesh.parts {
                        var m = part.material
                        enc.setFragmentBytes(&m, length: MemoryLayout<VegMaterialGPU>.stride, index: 2)
                        enc.setFragmentTexture(part.albedo, index: 0)
                        enc.drawIndexedPrimitives(type: .triangle, indexCount: part.count, indexType: .uint32, indexBuffer: mesh.indexBuffer,
                                                  indexBufferOffset: part.start * 4)
                    }
                }
            }
            enc.endEncoding()
        }
        if let blit = cb.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: impAlbedo!)
            blit.generateMipmaps(for: impNormal!)
            blit.endEncoding()
        }
        cb.commit()
        cb.waitUntilCompleted()
        impLayers = device.makeBuffer(bytes: layers, length: layers.count * MemoryLayout<float4>.stride, options: .storageModeShared)
    }

    /// Which of its species' models a tree is drawn with: picked by where it stands.
    @inline(__always) private func modelIndex(_ t: CityTree) -> Int? {
        let list = speciesModels[Int(Swift.min(t.kind, UInt8(speciesModels.count - 1)))]
        guard !list.isEmpty else { return nil }
        return list[Swift.min(list.count - 1, Int(PlaceHash.unit(t.position.x, t.position.z, 7) * Float(list.count)))]
    }

    /// How much further out a tree changes level than a 12 m one would.
    @inline(__always) private func sizeFactor(_ m: Model, _ scale: Float) -> Float {
        simd_clamp(m.lod0.height * scale / 12, 0.75, 1.7)
    }

    private func buildImpostorInstances() {
        var list: [ImpInstanceGPU] = []
        list.reserveCapacity(city.trees.count)
        for t in city.trees {
            guard let mi = modelIndex(t), models[mi].impostorLayer >= 0 else { continue }
            let m = models[mi]
            list.append(ImpInstanceGPU(posScale: float4(t.position, t.scale),
                                       info: float4(Float(m.impostorLayer), t.yaw, 1, 1 / sizeFactor(m, t.scale))))
        }
        impCount = list.count
        if !list.isEmpty {
            impInstances = device.makeBuffer(bytes: list, length: list.count * MemoryLayout<ImpInstanceGPU>.stride, options: .storageModeShared)
        }
    }

    /// The limestone as drawn: each rock's mesh and transform, and which prop it stands in for (for `--ground-check`).
    var rockPlacements: [(mesh: VegMesh, matrix: float4x4, prop: Int)] {
        var out: [(VegMesh, float4x4, Int)] = []
        for (i, p) in city.props.enumerated() {
            guard let m = propModel[Int(p.model)] else { continue }
            out.append((models[m].lod0, rockMatrix(p), i))
        }
        return out
    }

    /// A rock's transform: placed, turned, and (a ledge) leaned down the slope it faces, as `RockSeat` seated it.
    func rockMatrix(_ p: CityProp) -> float4x4 {
        let name = city.propModels[Int(p.model)]
        let pitch = RockSeat.tilt(name, p.position.x, p.position.z, yaw: p.yaw, scale: p.scale) { self.city.groundAt($0, $1) }
        return float4x4(translation: p.position) * float4x4(rotationY: p.yaw) * float4x4(rotationX: pitch) * float4x4(scale: float3(repeating: p.scale))
    }

    /// The far mesh of the rock drawn for a prop (for `--ground-check`).
    func rockFarMesh(prop: Int) -> VegMesh? {
        guard let m = propModel[Int(city.props[prop].model)] else { return nil }
        return models[m].lod1
    }

    /// Prop models the vegetation draws as limestone, in place of the props' own (so the props don't draw them too).
    static func rockPropNames() -> Set<String> {
        guard let rocks = VegetationLoader.manifest("scans.json")?["rocks"] as? [String: Any] else { return [] }
        var names = Set(rocks.keys)
        names.formUnion((VegetationLoader.manifest("scans.json")?["brush"] as? [String: Any] ?? [:]).keys)
        for (old, new) in ["fr_rock_a": "ls_rock_a", "fr_rock_b": "ls_rock_b", "fr_rock_c": "ls_rock_c"] where names.contains(new) { names.insert(old) }
        return names
    }

    private func collectRocks() {
        for p in city.props {
            guard let m = propModel[Int(p.model)] else { continue }
            let mt = rockMatrix(p)
            rocks.append(Rock(r0: float4(mt.columns.0.x, mt.columns.1.x, mt.columns.2.x, mt.columns.3.x),
                              r1: float4(mt.columns.0.y, mt.columns.1.y, mt.columns.2.y, mt.columns.3.y),
                              r2: float4(mt.columns.0.z, mt.columns.1.z, mt.columns.2.z, mt.columns.3.z),
                              position: p.position, scale: p.scale, model: Int32(m), range: 1000))
        }
    }

    // MARK: the grass mask and scattered plants

    /// Where grass may grow, a byte a metre: 0 nowhere (paving, water, under anything built), otherwise two bits for each
    /// quarter of the metre, how tall it stands there, 0 to 3 (`GrassField.bit`; shorter along paths and beds, where feet
    /// and mowers keep it down). Also where something is built, for the shrubs along foundations.
    private func buildGrassMask(propBounds: [AABB]) -> ([UInt8], [Bool]) {
        let n = city.coverSize
        var mask = [UInt8](repeating: 0, count: n * n)
        var built = [Bool](repeating: false, count: n * n)
        let water = city.waterLevel + 0.4
        let c = city
        let grassy: Set<UInt8> = [GroundType.grass.rawValue, GroundType.dryGrass.rawValue, GroundType.turf.rawValue]
        mask.withUnsafeMutableBufferPointer { buf in
            let p = buf.baseAddress!
            DispatchQueue.concurrentPerform(iterations: n) { j in
                for i in 0..<n {
                    let k = j * n + i
                    guard grassy.contains(c.cover[k]) else { continue }
                    let x = c.coverOrigin.x + Float(i) + 0.5, z = c.coverOrigin.y + Float(j) + 0.5
                    let h = c.heightAt(x, z)
                    if h < water { continue }
                    // Nor under the river or the creek where they run above the lake.
                    if let s = c.water?.surface(x, z), h < s + 0.15 { continue }
                    // Not where the ground is steep enough to be drawn as bare rock.
                    let dx = c.heightAt(x + 1, z) - c.heightAt(x - 1, z), dz = c.heightAt(x, z + 1) - c.heightAt(x, z - 1)
                    if 2 / (dx * dx + dz * dz + 4).squareRoot() < 0.8 { continue }
                    p[k] = 255
                }
            }
        }
        func clear(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float, mark: Bool) {
            let i0 = Swift.max(0, Int((x0 - city.coverOrigin.x).rounded(.down))), i1 = Swift.min(n - 1, Int((x1 - city.coverOrigin.x).rounded(.down)))
            let j0 = Swift.max(0, Int((z0 - city.coverOrigin.y).rounded(.down))), j1 = Swift.min(n - 1, Int((z1 - city.coverOrigin.y).rounded(.down)))
            guard i0 <= i1, j0 <= j1 else { return }
            for j in j0...j1 {
                for i in i0...i1 {
                    if mark { built[j * n + i] = true }
                    // Each quarter whose middle it covers.
                    var m = mask[j * n + i]
                    if m == 0 { continue }
                    for q in 0..<4 {
                        let x = city.coverOrigin.x + Float(i) + (q & 1 == 0 ? 0.25 : 0.75), z = city.coverOrigin.y + Float(j) + (q < 2 ? 0.25 : 0.75)
                        if x > x0 && x < x1 && z > z0 && z < z1 { m &= ~(UInt8(3) << UInt8(q * 2)) }
                    }
                    mask[j * n + i] = m
                }
            }
        }
        // Anything standing on the ground or lying just above it: walls, floors, steps, furniture, collision boxes.
        for b in city.boxes {
            let c = b.center
            let g = city.heightAt(c.x, c.z)
            guard b.min.y < g + 0.9, b.max.y > g - 0.25 else { continue }
            clear(b.min.x - 0.1, b.max.x + 0.1, b.min.z - 0.1, b.max.z + 0.1, mark: b.max.y > g + 1.2 && (b.max.x - b.min.x) * (b.max.z - b.min.z) > 4)
        }
        for p in city.props {
            guard Int(p.model) < propBounds.count else { continue }
            let bb = propBounds[Int(p.model)]
            let r = Swift.max(bb.max.x - bb.min.x, bb.max.z - bb.min.z) * 0.5 * p.scale * 0.85
            if r < 0.15 { continue }
            clear(p.position.x - r, p.position.x + r, p.position.z - r, p.position.z + r, mark: false)
        }
        // Shorter along the edges of paths and beds; at a wall's foot, where no mower reaches, as tall as anywhere.
        var out = mask
        let w = n * 2
        out.withUnsafeMutableBufferPointer { buf in
            let p = buf.baseAddress!
            func at(_ i: Int, _ j: Int) -> UInt8 { (mask[(j >> 1) * n + (i >> 1)] >> GrassField.bit(i & 1, j & 1)) & 3 }
            func wall(_ i: Int, _ j: Int) -> Bool { built[(j >> 1) * n + (i >> 1)] }
            DispatchQueue.concurrentPerform(iterations: n - 2) { row in
                for jj in 0..<2 {
                    let j = (row + 1) * 2 + jj
                    for i in 2..<(w - 2) where mask[(j >> 1) * n + (i >> 1)] != 0 && at(i, j) != 0 {
                        let edge = (at(i - 1, j) == 0 && !wall(i - 1, j)) || (at(i + 1, j) == 0 && !wall(i + 1, j))
                            || (at(i, j - 1) == 0 && !wall(i, j - 1)) || (at(i, j + 1) == 0 && !wall(i, j + 1))
                        let near = !edge && (at(i - 2, j) == 0 || at(i + 2, j) == 0 || at(i, j - 2) == 0 || at(i, j + 2) == 0)
                        if edge || near {
                            let b = GrassField.bit(i & 1, j & 1), k = (j >> 1) * n + (i >> 1)
                            p[k] = (p[k] & ~(3 << b)) | ((edge ? 1 : 2) << b)
                        }
                    }
                }
            }
        }
        return (out, built)
    }

    private func buildScatter(mask: [UInt8], built: [Bool]) -> [[Scatter]] {
        let n = city.coverSize
        var out = [[Scatter]](repeating: [], count: city.chunksPerSide * city.chunksPerSide)
        func put(_ x: Float, _ z: Float, _ list: [Int], _ salt: UInt64, scale: ClosedRange<Float>, range: Float) {
            guard !list.isEmpty else { return }
            var u = PlaceHash.unit(x, z, salt)
            let v = PlaceHash.unit(x, z, salt &+ 1), w = PlaceHash.unit(x, z, salt &+ 2)
            // Somebody planted a yard: mostly one kind along a house, another next door.
            if u < 0.75, list.count > 4 { u = PlaceHash.unit((x / 11).rounded(.down), (z / 11).rounded(.down), 47) }
            let m = list[Swift.min(list.count - 1, Int(u * Float(list.count)))]
            // Down to the lowest ground under it, so on a slope it doesn't stand clear of the downhill side.
            let y = city.lowestGround(x, z, radius: 0.5) - 0.06
            out[city.chunkIndex(x, z)].append(Scatter(position: float3(x, y, z), yaw: v * 6.2832,
                                                      scale: scale.lowerBound + (scale.upperBound - scale.lowerBound) * w, model: Int32(m), range: range))
        }
        func type(_ k: Int) -> UInt8 { city.cover[k] }
        let paved: Set<UInt8> = [GroundType.asphalt.rawValue, GroundType.sidewalk.rawValue, GroundType.plaza.rawValue, GroundType.parking.rawValue,
                                 GroundType.dirt.rawValue, GroundType.track.rawValue]
        for j in 2..<(n - 2) {
            for i in 2..<(n - 2) {
                let k = j * n + i
                let x = city.coverOrigin.x + Float(i) + 0.5, z = city.coverOrigin.y + Float(j) + 0.5
                let roll = PlaceHash.unit(x, z, 31)
                if mask[k] > 0 {
                    // Beside a building: a foundation planting.
                    if roll < 0.09 && (built[k - 1] || built[k + 1] || built[k - n] || built[k + n]) {
                        put(x + PlaceHash.unit(x, z, 41) - 0.5, z + PlaceHash.unit(x, z, 42) - 0.5, yardShrubs, 50, scale: 0.4...0.75, range: 220)
                        continue
                    }
                    // A park's edge or a roadside: wild shrubs, a few.
                    let edge = paved.contains(type(k - 2)) || paved.contains(type(k + 2)) || paved.contains(type(k - 2 * n)) || paved.contains(type(k + 2 * n))
                    if edge && roll < 0.012 {
                        let dry = type(k) == GroundType.dryGrass.rawValue
                        put(x, z, dry || roll < 0.006 ? wildShrubs : yardShrubs, 60, scale: dry ? 0.8...1.3 : 0.45...0.7, range: 200)
                        continue
                    }
                    // Weeds and dandelions in the grass.
                    if roll > 0.993 && type(k) != GroundType.turf.rawValue {
                        put(x, z, smallPlants, 70, scale: 0.8...1.5, range: 45)
                    }
                } else if type(k) == GroundType.forest.rawValue && roll > 0.996 {
                    // The cedar brakes' floor: forbs and sprigs, and a wild shrub now and then.
                    put(x, z, roll > 0.9993 ? wildShrubs : smallPlants, 80, scale: 0.9...1.6, range: roll > 0.9993 ? 200 : 45)
                }
            }
        }
        for p in city.props {
            guard let m = brush[city.propModels[Int(p.model)]] else { continue }
            out[city.chunkIndex(p.position.x, p.position.z)].append(Scatter(position: p.position, yaw: p.yaw, scale: p.scale, model: Int32(m), range: 200))
        }
        // Under trees in the city: a shrub or two in their shade.
        for t in city.trees where t.kind != TreeSpecies.bush.rawValue {
            let r = CityModel.treeRadius(t)
            for s in 0..<2 {
                let u = PlaceHash.unit(t.position.x, t.position.z, 90 + UInt64(s))
                guard u < 0.3 else { continue }
                let a = PlaceHash.unit(t.position.x, t.position.z, 95 + UInt64(s)) * 6.2832
                let d = r * (0.35 + 0.35 * PlaceHash.unit(t.position.x, t.position.z, 97 + UInt64(s)))
                let x = t.position.x + cos(a) * d, z = t.position.z + sin(a) * d
                guard let k = city.coverIndex(x, z) else { continue }
                let ty = city.cover[k]
                if mask[k] > 0 {
                    put(x, z, ty == GroundType.dryGrass.rawValue ? wildShrubs : yardShrubs, 100 + UInt64(s), scale: 0.45...0.8, range: 200)
                } else if ty == GroundType.forest.rawValue {
                    put(x, z, wildShrubs, 110 + UInt64(s), scale: 0.8...1.4, range: 200)
                }
            }
        }
        return out
    }

    // MARK: per frame

    private func alloc(_ bytes: Int) -> (MTLBuffer, Int)? {
        let aligned = (ringOffset + 255) & ~255
        guard aligned + bytes <= ringSize else { return nil }
        ringOffset = aligned + bytes
        return (ring[frameIndex % ring.count], aligned)
    }

    private func upload<T>(_ a: [T]) -> (MTLBuffer, Int)? {
        let n = a.count * MemoryLayout<T>.stride
        guard n > 0, let (b, o) = alloc(n) else { return nil }
        a.withUnsafeBytes { (b.contents() + o).copyMemory(from: $0.baseAddress!, byteCount: n) }
        return (b, o)
    }

    /// Works out what to draw from `eye`: which trees at which level, the shrubs, rocks and grass, and what goes into
    /// each shadow cascade. `planes` are the view frustum's.
    func prepare(eye: float3, viewProj: float4x4, planes: [float4], cascadeReach: [Float], time: Float) {
        let started = CACurrentMediaTime()
        defer { stats.prepareMs = (CACurrentMediaTime() - started) * 1000 }
        frameIndex += 1
        ringOffset = 0
        lock.lock()
        if let m = pendingMask, let sc = pendingScatter, let f = pendingField {
            pendingMask = nil
            pendingField = nil
            let weeds = pendingWeeds
            pendingWeeds = [:]
            pendingScatter = nil
            lock.unlock()
            scatter = sc
            grass?.upload(mask: m, field: f, weeds: weeds)
            ready = true
        } else {
            lock.unlock()
        }
        // Zoomed in (a scope), things change level further out: by how much narrower the view is than usual.
        let f = length(float3(viewProj.columns.0.y, viewProj.columns.1.y, viewProj.columns.2.y))
        let zoom = simd_clamp(1.0 / (f * tan(Float(74.0 * .pi / 180) * 0.5)), 0.15, 1.0)
        frame.eyeTime = float4(eye, time)
        let lod1From = Vegetation.lod1From * treeDetail, impFrom = Vegetation.impFrom * treeDetail
        shadowImpNear = Vegetation.shadowImpFrom * treeDetail
        frame.imp = float4(impFrom, impFrom + Vegetation.impBand, Float(Vegetation.frames), zoom)
        func visible(_ c: float3, _ r: Float) -> Bool {
            for p in planes {
                let l = length(float3(p.x, p.y, p.z))
                if (p.x * c.x + p.y * c.y + p.z * c.z + p.w) / l < -r { return false }
            }
            return true
        }
        let count = models.count
        var scene = [[VegInstanceGPU]](repeating: [], count: count * 2)
        var shadow0 = [[VegInstanceGPU]](repeating: [], count: count * 2)
        var shadow1 = [[VegInstanceGPU]](repeating: [], count: count * 2)
        func inst(_ p: float3, _ yaw: Float, _ s: Float, _ lo: Float, _ hi: Float, _ sky: Float, _ phase: Float) -> VegInstanceGPU {
            let c = cos(yaw) * s, sn = sin(yaw) * s
            // rotationY: x' = c x + s z, z' = -s x + c z.
            return VegInstanceGPU(r0: float4(c, 0, sn, p.x), r1: float4(0, s, 0, p.y), r2: float4(-sn, 0, c, p.z), p: float4(lo, hi, sky, phase))
        }
        let reach0 = cascadeReach.first ?? 60
        let reach1 = cascadeReach.count > 1 ? cascadeReach[1] : 400
        // Trees.
        let maxRange = (impFrom + Vegetation.impBand) * 1.7 / zoom
        let cps = city.chunksPerSide
        let cx0 = Swift.max(0, Int(((eye.x - maxRange + city.half) / CityModel.chunkSize).rounded(.down)))
        let cx1 = Swift.min(cps - 1, Int(((eye.x + maxRange + city.half) / CityModel.chunkSize).rounded(.down)))
        let cz0 = Swift.max(0, Int(((eye.z - maxRange + city.half) / CityModel.chunkSize).rounded(.down)))
        let cz1 = Swift.min(cps - 1, Int(((eye.z + maxRange + city.half) / CityModel.chunkSize).rounded(.down)))
        var meshCount = 0
        if cx0 <= cx1 && cz0 <= cz1 {
            for cz in cz0...cz1 {
                for cx in cx0...cx1 {
                    let ci = cz * cps + cx
                    let chunk = city.chunks[ci]
                    for t in city.trees[chunk.trees] {
                        guard let mi = modelIndex(t) else { continue }
                        let m = models[mi]
                        let sf = sizeFactor(m, t.scale)
                        let d = length(t.position - eye) * zoom / sf
                        let isBush = m.impostorLayer < 0
                        let f01 = smoothstep(lod1From, lod1From + Vegetation.lod1Band, d)
                        let far = isBush ? smoothstep(150, 170, d) : smoothstep(impFrom, impFrom + Vegetation.impBand, d)
                        if far >= 1 { continue }
                        let h = m.lod0.height * t.scale
                        let r = Swift.max(h * 0.6, m.lod0.viewRadius * t.scale)
                        let phase = PlaceHash.unit(t.position.x, t.position.z, 3) * 6.28
                        let dist = length(t.position - eye)
                        let inView = visible(t.position + float3(0, h * 0.5, 0), r)
                        if f01 < 1 {
                            let i = inst(t.position, t.yaw, t.scale, f01, 2, 1, phase)
                            if inView { scene[mi * 2].append(i); meshCount += 1 }
                        }
                        if f01 > 0 {
                            let i = inst(t.position, t.yaw, t.scale, far, f01, 1, phase)
                            if inView { scene[mi * 2 + 1].append(i); meshCount += 1 }
                        }
                        // Shadows from the light mesh: its leaves throw nearly the same shade as the full one's. In the
                        // wide cascade, only close by: past that the impostors throw it.
                        let sFar = isBush ? far : smoothstep(shadowImpNear, shadowImpNear + 10, d)
                        if dist < reach0 + r { shadow0[mi * 2 + 1].append(inst(t.position, t.yaw, t.scale, isBush ? far : 0, 2, 1, phase)) }
                        if dist < reach1 + r && sFar < 1 { shadow1[mi * 2 + 1].append(inst(t.position, t.yaw, t.scale, sFar, 2, 1, phase)) }
                    }
                    if ready {
                        for s in scatter[ci] {
                            let m = models[Int(s.model)]
                            let d = length(s.position - eye) * zoom
                            if d > s.range { continue }
                            let near: Float = s.range < 60 ? 18 : 30
                            let f01 = smoothstep(near, near + 6, d)
                            let far = smoothstep(s.range * 0.85, s.range, d)
                            let r = m.lod0.viewRadius * s.scale
                            let inView = visible(s.position + float3(0, r * 0.5, 0), r)
                            let phase = PlaceHash.unit(s.position.x, s.position.z, 5) * 6.28
                            let big = s.range > 60
                            if f01 < 1 {
                                let i = inst(s.position, s.yaw, s.scale, f01, 2, 1, phase)
                                if inView { scene[Int(s.model) * 2].append(i); meshCount += 1 }
                                if big && d < reach0 { shadow0[Int(s.model) * 2].append(i) }
                            }
                            if f01 > 0 {
                                let i = inst(s.position, s.yaw, s.scale, far, f01, 1, phase)
                                if inView { scene[Int(s.model) * 2 + 1].append(i); meshCount += 1 }
                                if big && d < reach0 { shadow0[Int(s.model) * 2 + 1].append(i) }
                            }
                        }
                    }
                }
            }
        }
        // Limestone.
        for s in rocks {
            let m = models[Int(s.model)]
            let d = length(s.position - eye) * zoom
            if d > s.range { continue }
            let f01 = smoothstep(70, 80, d), far = smoothstep(s.range * 0.9, s.range, d)
            let r = m.lod0.viewRadius * s.scale
            func rinst(_ lo: Float, _ hi: Float) -> VegInstanceGPU { VegInstanceGPU(r0: s.r0, r1: s.r1, r2: s.r2, p: float4(lo, hi, 1, 0)) }
            let i0 = rinst(f01, 2), i1 = rinst(far, f01)
            if visible(s.position + float3(0, r * 0.4, 0), r) {
                if f01 < 1 { scene[Int(s.model) * 2].append(i0) }
                if f01 > 0 { scene[Int(s.model) * 2 + 1].append(i1) }
                meshCount += 1
            }
            if d < reach0 + r { shadow0[Int(s.model) * 2 + (f01 < 0.5 ? 0 : 1)].append(rinst(0, 2)) }
            if d < reach1 + r { shadow1[Int(s.model) * 2 + 1].append(rinst(0, 2)) }
        }
        func batches(_ lists: [[VegInstanceGPU]]) -> [Batch] {
            var out: [Batch] = []
            for (k, list) in lists.enumerated() where !list.isEmpty {
                let m = models[k / 2]
                if let (b, o) = upload(list) { out.append(Batch(mesh: k % 2 == 0 ? m.lod0 : m.lod1, buffer: b, offset: o, count: list.count)) }
            }
            return out
        }
        sceneBatches = batches(scene)
        shadowBatches = [batches(shadow0), batches(shadow1)]
        stats.meshInstances = meshCount
        grass?.prepare(eye: eye, zoom: zoom, time: time, step: grassStep, pixel: 2 / (f * grassPicture), visible: visible, upload: { self.upload($0) })
        grass?.prepareLeaves(eye: eye, zoom: zoom, time: time, step: grassStep, pixel: 2 / (f * grassPicture), visible: visible, upload: { self.upload($0) })
        grass?.plants?.prepare(eye: eye, zoom: zoom, step: grassStep, visible: visible, buffer: { self.alloc($0) })
        stats.grassBlades = grass?.blades ?? 0
        stats.impostors = impCount
    }

    // MARK: encoding

    private func drawBatches(_ enc: MTLRenderCommandEncoder, _ list: [Batch], shadow: Bool) {
        for b in list {
            enc.setVertexBuffer(b.mesh.vertexBuffer, offset: 0, index: 0)
            enc.setVertexBuffer(b.buffer, offset: b.offset, index: 4)
            for part in b.mesh.parts {
                var m = part.material
                enc.setVertexBytes(&m, length: MemoryLayout<VegMaterialGPU>.stride, index: 2)
                enc.setFragmentBytes(&m, length: MemoryLayout<VegMaterialGPU>.stride, index: 2)
                enc.setFragmentTexture(part.albedo, index: 0)
                if !shadow {
                    enc.setFragmentTexture(part.normal, index: 1)
                    if let t = part.tile { enc.setFragmentTexture(t, index: 12) }
                }
                enc.setCullMode(part.isLeaf || part.material.twoSided > 0.5 ? .none : .back)
                enc.drawIndexedPrimitives(type: .triangle, indexCount: part.count, indexType: .uint32, indexBuffer: b.mesh.indexBuffer,
                                          indexBufferOffset: part.start * 4, instanceCount: b.count)
                stats.drawCalls += 1
                stats.triangles += part.count / 3 * b.count
            }
        }
    }

    func encodeShadow(_ enc: MTLRenderCommandEncoder, cascade: Int, lightVP: float4x4) {
        if cascade == 0 { stats.drawCalls = 0; stats.triangles = 0 }
        var vp = lightVP
        // Toward the sun: against the direction the light's depth grows.
        let row2 = float3(lightVP.columns.0.z, lightVP.columns.1.z, lightVP.columns.2.z)
        var vf = frame
        vf.lightDir = float4(-normalize(row2), 1)
        vf.imp.x = shadowImpNear
        vf.imp.y = shadowImpNear + 10
        enc.setRenderPipelineState(pVegShadow)
        enc.setVertexBytes(&vp, length: MemoryLayout<float4x4>.stride, index: 1)
        enc.setVertexBytes(&vf, length: MemoryLayout<VegFrameGPU>.stride, index: 5)
        if Vegetation.off.contains("shadows") { return }
        if cascade < shadowBatches.count { drawBatches(enc, shadowBatches[cascade], shadow: true) }
        if cascade == 1, let ib = impInstances, let layers = impLayers, let alb = impAlbedo {
            enc.setRenderPipelineState(pImpShadow)
            enc.setCullMode(.none)
            enc.setVertexBuffer(ib, offset: 0, index: 4)
            enc.setVertexBuffer(layers, offset: 0, index: 6)
            enc.setFragmentBytes(&vf, length: MemoryLayout<VegFrameGPU>.stride, index: 5)
            enc.setFragmentTexture(alb, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: impCount)
            stats.drawCalls += 1
        }
        enc.setCullMode(.none)
    }

    /// The trees, shrubs, rocks and grass, into the scene pass (frame uniforms at buffer 1, sky and shadow map bound).
    func encodeScene(_ enc: MTLRenderCommandEncoder, cityUniforms: MTLBuffer, heights: MTLTexture, cover: MTLTexture) {
        var vf = frame
        enc.setVertexBytes(&vf, length: MemoryLayout<VegFrameGPU>.stride, index: 5)
        enc.setFragmentBytes(&vf, length: MemoryLayout<VegFrameGPU>.stride, index: 5)
        enc.setRenderPipelineState(pVeg)
        if !Vegetation.off.contains("meshes") { drawBatches(enc, sceneBatches, shadow: false) }
        if !Vegetation.off.contains("impostors"), let ib = impInstances, let layers = impLayers, let alb = impAlbedo, let nrm = impNormal {
            enc.setRenderPipelineState(pImp)
            enc.setCullMode(.none)
            enc.setVertexBuffer(ib, offset: 0, index: 4)
            enc.setVertexBuffer(layers, offset: 0, index: 6)
            enc.setFragmentTexture(alb, index: 0)
            enc.setFragmentTexture(nrm, index: 1)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: impCount)
            stats.drawCalls += 1
            stats.triangles += impCount * 2
        }
        if let grass, !Vegetation.off.contains("grass") {
            grass.encode(enc, cityUniforms: cityUniforms, heights: heights, cover: cover, sky: skyTexture, shadowMap: shadowTexture)
            stats.drawCalls += 3
            stats.triangles += grass.triangles + (grass.plants?.triangles ?? 0)
        }
        enc.setCullMode(.back)
    }
}
