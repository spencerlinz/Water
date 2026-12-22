import Foundation
import Metal
import MetalKit
import QuartzCore
import simd

/// Draws the big map without loading all of it. The city is cut into 128 m chunks. Close chunks are drawn in full
/// (insides, window holes), middle-distance ones as building shells with their windows painted on and trees as
/// simple shapes, and far ones as plain blocks merged into 512 m regions, one draw each. Chunk geometry is built on
/// background threads, uploaded when ready and dropped again, least recently used first, when it passes a memory
/// budget; until a finer level is ready the coarser one is drawn, so the render thread never waits. The ground is a
/// height map drawn as a quadtree of grid patches (finer near the eye, skirts hiding the seams between sizes) in one
/// instanced draw; what covers it (road, grass, rock) comes from a one-metre cover map. Trees and props close by are
/// drawn as their models, instanced. Shadow cascades follow the camera and only nearby chunks are drawn into them.
///
/// The renderer drives it: `prepare` once a frame, then `encodeShadow`, `encodeScene` and `encodeWater` inside its passes.
final class WorldStream {
    struct GPUMesh {
        let vb: MTLBuffer
        let ib: MTLBuffer
        let indexCount: Int
        let treeStart: Int
        let bytes: Int
        /// A region's far mesh: each of its chunks' index range within it, so one chunk can be drawn from it alone.
        var chunkRanges: [Int: Range<Int>] = [:]
        /// Where its towers' faces are (`TowerLook`), in order: drawn by `pTower`.
        var towerRanges: [Range<Int>] = []
    }

    /// Distance to a chunk within which it is drawn in full, and within which it is drawn as shells.
    static let fullRange: Float = 210
    static let shellRange: Float = 1100
    /// Trees within this are drawn as their models, props within that.
    static let treeModelRange: Float = 250
    /// The lamps, pipes and pictures in rooms are drawn as near as this.
    static let dressRange: Float = 35
    static let propRange: Float = 150
    /// Memory for chunk meshes: an eighth of what the GPU may use, between 768 MB and 2 GB. The decorated city needs
    /// about 1 GB around the player at street level; at 768 MB it evicts and rebuilds chunks it is still drawing.
    static let budgetBytes: Int = {
        let gpu = Int(MTLCreateSystemDefaultDevice()?.recommendedMaxWorkingSetSize ?? 0)
        return Swift.min(2048 << 20, Swift.max(768 << 20, gpu / 8))
    }()
    static let regionSize = 4

    struct Stats {
        var chunksResident = 0
        var regionsResident = 0
        var bytes = 0
        var drawCalls = 0
        var triangles = 0
        var fallbacks = 0
        /// Frames on which the render thread had to wait for streaming. It never waits: this stays zero.
        var waits = 0
        var pending = 0
        var instances = 0
        var terrainNodes = 0
        var built = 0
        var evicted = 0
        /// How long `prepare` took on the render thread, milliseconds.
        var prepareMs: Double = 0
    }
    private(set) var stats = Stats()

    let device: MTLDevice
    let city: CityModel
    private let mesher: CityMesher
    /// The light and the finishes of rooms.
    private(set) var interiors: InteriorField?

    private var heightTex: MTLTexture!
    private var coverTex: MTLTexture!
    /// The streets, and what they are drawn with (`Shaders/Gfx/Roads.msl`): a tile of wear, and one of asphalt close to.
    private var roads: RoadPlan!
    private var roadWear: MTLTexture?
    private var albedoArr: MTLTexture!
    /// The wall art (`CityArt`), one picture per layer.
    private var artArr: MTLTexture!
    private var normalArr: MTLTexture!
    private var armArr: MTLTexture!
    /// The natural ground's own textures (`GroundMaterials.swift`).
    private var ground: GroundMaterials?
    /// What walls and roofs are made of (`WallSurfaces`, Shaders/Gfx/Walls.msl).
    private var wallTex: MTLTexture?
    private var uniforms: MTLBuffer!
    /// What the ground is made of and how high it lies, for the sunlight it throws back (LightField.swift).
    var lightGround: (cover: MTLTexture, heights: MTLTexture, uniforms: MTLBuffer, albedo: MTLTexture) { (coverTex, heightTex, uniforms, albedoArr) }
    private var gridVB: MTLBuffer!
    private var gridIB: MTLBuffer!
    private var gridIndexCount = 0
    private var pCity, pCityShadow, pTerrain, pTerrainShadow, pWater, pWaterSheet, pInst, pInstShadow: MTLRenderPipelineState!
    /// For chunks with holes blown in their walls (`CityDamage`): what is in a hole is left out, of the scene and of the
    /// shadows.
    private var pCityHoles, pCityShadowHoles: MTLRenderPipelineState?
    /// The ground at graphics steps 0 to 2, without what only the best steps draw.
    private var pTerrainLow: MTLRenderPipelineState?
    var lowStep = false
    /// The towers' faces (`Shaders/Gfx/Towers.msl`), and with holes in them; and the towers as they are seen in each
    /// other's glass (`TowerLook.reflected`), and how many parts were down when that was last worked out.
    private var pTower, pTowerHoles: MTLRenderPipelineState?
    private var towersSeen: MTLBuffer?
    private var towersSeenDown = -1
    private lazy var towerBlocks = TowerLook.blocks(city, looks: mesher.looks)
    /// The same four for a chunk with street lights in it that aren't standing as they were built (`StreetLightField`).
    private var pCityLights, pCityShadowLights, pCityHolesLights, pCityShadowHolesLights: MTLRenderPipelineState?
    /// How every street light that isn't is drawn, each chunk's together, as last taken from the city's (a few buffers
    /// in turn, so one a frame still being drawn is using isn't written over); and the chunks they are in.
    private var lightBuffers: [MTLBuffer] = []
    private var lightTurn = 0
    private var lightRevision = 0
    private var lightChunks = Set<Int>()
    /// What has been destroyed, as last taken from `city.damage`: every hole's shape for the shaders, which holes each
    /// chunk has, and the holes' broken edges and rubble and the buildings' heaps in one buffer (`rimBuffer`).
    private var damageRevision = -1
    private(set) var holeBuffer: MTLBuffer?
    private(set) var holeBounds: [AABB] = []
    private var chunkHoles: [Int: [UInt32]] = [:]
    /// The holes taken in so far: how many, and the last, so only new ones are taken in next time (holes are only ever
    /// added, or all taken away at once).
    private var holesSeen = 0
    private var lastHoleSeen: WallHole?
    /// The broken edges and rubble of each hole, and each building's heap, drawn in one go from one buffer. Each piece
    /// is written in once and stays where it is while it is the same; a piece made again is written at the end and
    /// its old place zeroed (drawn as nothing) once the frames that might still be drawing it are done. When the
    /// buffer is full, or more of it is gone than kept, what is kept is packed into a new one. (Before, every change
    /// anywhere in the city copied all of it into new buffers: in a long fight, gigabytes a second.)
    private enum RimKey: Hashable {
        case hole(Int)
        case heap(Int32)
    }
    private struct RimPiece {
        /// The vertices as written: held, so that while they are, no other array can have their storage
        /// (`sameStorage`), which is how a piece is known to be unchanged.
        let vertices: [CityVertex]
        let start: Int
    }
    private var rimPieces: [RimKey: RimPiece] = [:]
    private var rimBuffer: MTLBuffer?
    /// How many vertices have been written in it, kept or gone: what is drawn.
    private var rimEnd = 0
    /// How many of those are gone (zeroed, or to be).
    private var rimDead = 0
    /// Places to zero, and the frame after which nothing still being drawn can be using them.
    private var rimToZero: [(start: Int, count: Int, after: Int)] = []
    private var eyeNow = float3.zero
    /// Buildings with parts down (`CityDamage.FallenBuilding`), as last seen: each one's revision and what it reaches.
    /// When one changes, the chunks and regions it reaches are built again (`keyGen`), the old meshes drawn till then.
    private var seenFallen: [Int32: (revision: Int, bounds: AABB)] = [:]
    /// How many times each mesh's key has been made stale (shared with the builders), and what each mesh drawn was
    /// built at.
    private var keyGen: [Int: Int] = [:]
    private var builtGen: [Int: Int] = [:]
    /// Pieces of buildings falling, this frame (`RenderFrame.debris`), and where they went in the ring.
    var debris: [CityVertex] = []
    private var debrisDraw: (buffer: MTLBuffer, offset: Int, count: Int)?
    /// The holes' meshes, and their shapes, in bytes (for the reports).
    var damageBytes: Int { (rimBuffer?.length ?? 0) + (holeBuffer?.length ?? 0) }
    /// The water (`WaterMesh`), where the map has any, and which of its tiles are in view this frame.
    private(set) var water: WaterMesh?
    private var waterRanges: [Range<Int>] = []
    private var sheetInView = false
    /// Whether any water is in view: the renderer then keeps a copy of the scene under it for the water to see through
    /// and reflect.
    var waterInView: Bool { !waterRanges.isEmpty || sheetInView }
    private var treeModels: [Model] = []
    private var propModels: [Model] = []
    /// The buildings' window units, trim and glass (`FacadeStream`), drawn on the chunks drawn in full.
    private(set) var facades: FacadeStream?
    /// The doors in the buildings' doorways (`DoorStream`).
    private(set) var doors: DoorStream?
    private var fullChunks: [Int] = []
    /// The props, drawn by their own renderer (LODs, fades) rather than as the plain instances below.
    private(set) var props: PropField?
    /// Trees, shrubs, grass and limestone (`Vegetation.swift`); without its assets, the simple trees below.
    private(set) var vegetation: Vegetation?
    /// Leaves the trees, bushes and grass out of the scene (their shadows stay): for `--pixel-report`, where what bullets
    /// pass through on purpose would hide the rest.
    var hideVegetation = false
    /// The size of ground patch drawn over each 64 m square this frame, so what stands on the ground stands on the
    /// ground as drawn (`GroundLOD.swift`).
    private(set) var groundLOD: GroundLODMap?

    // Residency, touched only by the render thread.
    private var chunkMeshes: [[GPUMesh?]]
    private var lastUsed: [Int]
    private var regionMeshes: [GPUMesh?]
    private var regionBounds: [AABB]
    private var residentBytes = 0
    private var frameIndex = 0

    // Requests, shared with the builders.
    private let lock = NSLock()
    private var pending: [Int: Float] = [:]
    private var inFlight = Set<Int>()
    private var completed: [(Int, GPUMesh, Int)] = []
    private var workers = 0
    private let maxWorkers = 4
    private let buildQueue = DispatchQueue(label: "world-stream", qos: .userInitiated, attributes: .concurrent)

    // Per-frame data: instances and terrain nodes, three frames of it in flight.
    private var ring: [MTLBuffer] = []
    private var ringOffset = 0
    private let ringSize = 8 << 20

    // Terrain quadtree: min and max height of every node, finest (64 m) first.
    private static let nodeGrid = 32
    private static let finestNode: Float = 64
    private var nodeLevels: [(size: Float, count: Int, minH: [Float], maxH: [Float])] = []
    private var terrainOrigin = float2.zero

    struct Draw {
        let mesh: GPUMesh
        let start: Int
        let count: Int
        /// The chunk and level it draws (-1 for a region's far mesh), for the holes in it.
        var chunk = -1
        var lod = 2
    }
    private var sceneDraws: [Draw] = []
    private var shadowDraws: [[Draw]] = [[], []]
    private var nodes: [TerrainNode] = []
    private var nodeBuffer: (MTLBuffer, Int)?
    private struct InstanceBatch {
        let model: Model
        let buffer: MTLBuffer
        let offset: Int
        let count: Int
    }
    private var sceneInstances: [InstanceBatch] = []
    private var shadowInstances: [[InstanceBatch]] = [[], []]

    init?(device: MTLDevice, queue: MTLCommandQueue, library: MTLLibrary, textures: TextureLibrary, models: ModelLibrary, city: CityModel) {
        self.device = device
        self.city = city
        mesher = CityMesher(city: city)
        let chunkCount = city.chunksPerSide * city.chunksPerSide
        chunkMeshes = [[GPUMesh?]](repeating: [nil, nil], count: chunkCount)
        lastUsed = [Int](repeating: 0, count: chunkCount)
        let rps = city.chunksPerSide / WorldStream.regionSize
        regionMeshes = [GPUMesh?](repeating: nil, count: rps * rps)
        regionBounds = (0..<(rps * rps)).map { r in
            var b = AABB(min: float3(repeating: .greatestFiniteMagnitude), max: float3(repeating: -.greatestFiniteMagnitude))
            let rx = r % rps, rz = r / rps
            for cz in 0..<WorldStream.regionSize {
                for cx in 0..<WorldStream.regionSize {
                    let c = city.chunks[(rz * WorldStream.regionSize + cz) * city.chunksPerSide + rx * WorldStream.regionSize + cx]
                    if c.isEmpty { continue }
                    b.min = simd_min(b.min, c.bounds.min)
                    b.max = simd_max(b.max, c.bounds.max)
                }
            }
            return b
        }
        for _ in 0..<3 { ring.append(device.makeBuffer(length: ringSize, options: .storageModeShared)!) }
        guard buildPipelines(library) else { return nil }
        let t0 = Date()
        uploadGround()
        roads = RoadPlan(device: device, city: city)
        roadWear = RoadPlan.wearTexture(device: device, queue: queue)
        let t1 = Date()
        buildMaterialArrays(queue: queue, library: library)
        ground = GroundMaterials(device: device, queue: queue, library: library)
        wallTex = WallSurfaces.texture(device: device, queue: queue, library: library)
        let t2 = Date()
        buildTerrainGrid()
        buildNodeLevels()
        groundLOD = GroundLODMap(device: device, count: nodeLevels[0].count, origin: terrainOrigin, finest: WorldStream.finestNode,
                                 heightCell: city.heightCell)
        // The limestone is drawn by the vegetation, in place of those props' own models: not by the props as well.
        PropField.drawnElsewhere = Vegetation.rockPropNames()
        props = PropField(device: device, library: library, textures: textures, models: models, city: city)
        // The props are drawn by PropField, so `propModels` stays empty (the plain instances path draws nothing);
        // the vegetation only needs their sizes, to keep grass and shrubs out from under them.
        vegetation = Vegetation(device: device, queue: queue, library: library, textures: textures, city: city,
                                propNames: city.propModels, propBounds: city.propModels.map { models.model($0).bounds })
        if vegetation == nil { treeModels = CityModel.treeModels.map { models.model($0) } }
        CityMesher.simpleTrees = vegetation == nil
        if let field = city.water {
            let tw = Date()
            water = WaterMesh(device: device, queue: queue, field: field, ground: { city.heightAt($0, $1) })
            print(String(format: "water mesh in %.2fs", Date().timeIntervalSince(tw)))
        }
        writeUniforms()
        interiors = InteriorField(device: device, city: city)
        facades = FacadeStream(device: device, queue: queue, library: library, city: city)
        doors = DoorStream(device: device, queue: queue, library: library, city: city)
        print(String(format: "world stream: ground %.2fs, materials %.2fs, rest %.2fs", t1.timeIntervalSince(t0), t2.timeIntervalSince(t1), Date().timeIntervalSince(t2)))
        // Every region's far mesh straight away: they are small, and they are what is drawn until anything better is ready.
        lock.lock()
        for r in regionMeshes.indices where regionBounds[r].min.x < regionBounds[r].max.x {
            pending[regionKey(r)] = -1
        }
        lock.unlock()
        startWorkers()
    }

    // MARK: setup

    private func buildPipelines(_ lib: MTLLibrary) -> Bool {
        func make(_ vs: String, _ fs: String?, blend: Bool = false) -> MTLRenderPipelineState? {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = lib.makeFunction(name: vs)
            if let fs = fs {
                d.fragmentFunction = lib.makeFunction(name: fs)
                d.colorAttachments[0].pixelFormat = .rgba16Float
                if blend {
                    let a = d.colorAttachments[0]!
                    a.isBlendingEnabled = true
                    a.sourceRGBBlendFactor = .one
                    a.sourceAlphaBlendFactor = .one
                    a.destinationRGBBlendFactor = .oneMinusSourceAlpha
                    a.destinationAlphaBlendFactor = .oneMinusSourceAlpha
                }
            }
            d.depthAttachmentPixelFormat = .depth32Float
            do { return try device.makeLitPipeline(d) } catch {
                print("world stream pipeline \(vs)/\(fs ?? "-") failed: \(error)")
                return nil
            }
        }
        pCity = make("city_vs", "city_fs")
        pCityShadow = make("city_shadow_vs", nil)
        pTerrain = make("terrain_vs", "terrain_fs")
        pTerrainLow = make("terrain_vs", "terrain_low_fs")
        pTerrainShadow = make("terrain_shadow_vs", nil)
        pWater = make("water_vs", "water_fs")
        pWaterSheet = make("water_vs", "waterfall_fs", blend: true)
        pInst = make("inst_vs", "scene_fs")
        pInstShadow = make("inst_shadow_vs", nil)
        pCityHoles = make("city_vs", "city_holes_fs")
        pTower = make("city_vs", "tower_fs")
        pTowerHoles = make("city_vs", "tower_holes_fs")
        do {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = lib.makeFunction(name: "city_shadow_holes_vs")
            d.fragmentFunction = lib.makeFunction(name: "hole_shadow_fs")
            d.depthAttachmentPixelFormat = .depth32Float
            pCityShadowHoles = try? device.makeRenderPipelineState(descriptor: d)
        }
        pCityLights = make("city_lights_vs", "city_fs")
        pCityShadowLights = make("city_shadow_lights_vs", nil)
        pCityHolesLights = make("city_lights_vs", "city_holes_fs")
        do {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = lib.makeFunction(name: "city_shadow_holes_lights_vs")
            d.fragmentFunction = lib.makeFunction(name: "hole_shadow_fs")
            d.depthAttachmentPixelFormat = .depth32Float
            pCityShadowHolesLights = try? device.makeRenderPipelineState(descriptor: d)
        }
        if pCityHoles == nil || pCityShadowHoles == nil { print("world stream: no pipelines for holes in walls; they won't be drawn") }
        return pCity != nil && pCityShadow != nil && pTerrain != nil && pTerrainShadow != nil && pWater != nil && pWaterSheet != nil && pInst != nil
            && pInstShadow != nil
    }

    private func uploadGround() {
        let n = city.heightSize
        let hd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r32Float, width: n, height: n, mipmapped: false)
        hd.usage = .shaderRead
        hd.storageMode = .shared
        heightTex = device.makeTexture(descriptor: hd)
        city.heights.withUnsafeBytes { heightTex.replace(region: MTLRegionMake2D(0, 0, n, n), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: n * 4) }
        let c = city.coverSize
        let cd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rg8Unorm, width: c, height: c, mipmapped: false)
        cd.usage = .shaderRead
        cd.storageMode = .shared
        coverTex = device.makeTexture(descriptor: cd)
        let texels = city.coverTexels()
        texels.withUnsafeBytes { coverTex.replace(region: MTLRegionMake2D(0, 0, c, c), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: c * 2) }
    }

    /// Every city material in three texture arrays (colour, normal, AO/roughness/metal), so a chunk is one draw.
    private func buildMaterialArrays(queue: MTLCommandQueue, library: MTLLibrary) {
        let mats = CityMat.allCases
        let dir = AssetPath.root.appendingPathComponent("textures")
        let loader = MTKTextureLoader(device: device)
        var sources = [MTLTexture?](repeating: nil, count: mats.count * 3)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: mats.count * 3) { i in
            let m = mats[i / 3], kind = i % 3
            let suffix = ["diff", "nor", "arm"][kind]
            let opts: [MTKTextureLoader.Option: Any] = [
                .SRGB: kind == 0, .generateMipmaps: true, .allocateMipmaps: true, .origin: MTKTextureLoader.Origin.topLeft,
                .textureUsage: MTLTextureUsage.shaderRead.rawValue, .textureStorageMode: MTLStorageMode.private.rawValue,
            ]
            let t = try? loader.newTexture(URL: dir.appendingPathComponent("\(m.file)_\(suffix).jpg"), options: opts)
            lock.lock()
            sources[i] = t
            lock.unlock()
        }
        func array(_ format: MTLPixelFormat, _ size: Int) -> MTLTexture {
            let d = MTLTextureDescriptor()
            d.textureType = .type2DArray
            d.pixelFormat = format
            d.width = size
            d.height = size
            d.arrayLength = mats.count
            d.mipmapLevelCount = Int(log2(Double(size))) + 1
            d.usage = [.shaderRead, .renderTarget]
            d.storageMode = .private
            return device.makeTexture(descriptor: d)!
        }
        albedoArr = array(.rgba8Unorm_srgb, 1024)
        normalArr = array(.rgba8Unorm, 512)
        armArr = array(.rgba8Unorm, 256)
        func pipeline(_ format: MTLPixelFormat) -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: "fullscreen_vs")
            d.fragmentFunction = library.makeFunction(name: "resample_fs")
            d.colorAttachments[0].pixelFormat = format
            return try! device.makeRenderPipelineState(descriptor: d)
        }
        let pSRGB = pipeline(.rgba8Unorm_srgb), pLinear = pipeline(.rgba8Unorm)
        guard let cb = queue.makeCommandBuffer() else { return }
        for (i, _) in mats.enumerated() {
            for kind in 0..<3 {
                let target = [albedoArr!, normalArr!, armArr!][kind]
                let rp = MTLRenderPassDescriptor()
                rp.colorAttachments[0].texture = target
                rp.colorAttachments[0].slice = i
                rp.colorAttachments[0].loadAction = .clear
                rp.colorAttachments[0].clearColor = kind == 1 ? MTLClearColor(red: 0.5, green: 0.5, blue: 1, alpha: 1) : MTLClearColor(red: 1, green: 1, blue: 1, alpha: 1)
                rp.colorAttachments[0].storeAction = .store
                guard let enc = cb.makeRenderCommandEncoder(descriptor: rp) else { continue }
                if let src = sources[i * 3 + kind] {
                    enc.setRenderPipelineState(kind == 0 ? pSRGB : pLinear)
                    var lod = Float(Swift.max(0, log2(Double(src.width) / Double(target.width))))
                    enc.setFragmentBytes(&lod, length: 4, index: 0)
                    enc.setFragmentTexture(src, index: 0)
                    enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                }
                enc.endEncoding()
            }
        }
        // The wall art: each picture squeezed into a 768 x 384 layer; the panel it's drawn on gives it back its shape.
        let pics = CityArt.all
        let ad = MTLTextureDescriptor()
        ad.textureType = .type2DArray
        ad.pixelFormat = .rgba8Unorm_srgb
        ad.width = 768
        ad.height = 384
        ad.arrayLength = Swift.max(1, pics.count)
        ad.mipmapLevelCount = 10
        ad.usage = [.shaderRead, .renderTarget]
        ad.storageMode = .private
        artArr = device.makeTexture(descriptor: ad)
        let artDir = AssetPath.root.appendingPathComponent("art")
        for (i, p) in pics.enumerated() {
            let opts: [MTKTextureLoader.Option: Any] = [
                .SRGB: true, .generateMipmaps: true, .allocateMipmaps: true, .origin: MTKTextureLoader.Origin.topLeft,
                .textureUsage: MTLTextureUsage.shaderRead.rawValue, .textureStorageMode: MTLStorageMode.private.rawValue,
            ]
            guard let src = try? loader.newTexture(URL: artDir.appendingPathComponent("\(p.id).jpg"), options: opts) else { continue }
            let rp = MTLRenderPassDescriptor()
            rp.colorAttachments[0].texture = artArr
            rp.colorAttachments[0].slice = i
            rp.colorAttachments[0].loadAction = .clear
            rp.colorAttachments[0].clearColor = MTLClearColor(red: 1, green: 0, blue: 1, alpha: 1)
            rp.colorAttachments[0].storeAction = .store
            guard let enc = cb.makeRenderCommandEncoder(descriptor: rp) else { continue }
            enc.setRenderPipelineState(pSRGB)
            var lod = Float(Swift.max(0, log2(Double(src.width) / 768)))
            enc.setFragmentBytes(&lod, length: 4, index: 0)
            enc.setFragmentTexture(src, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            enc.endEncoding()
        }
        if let blit = cb.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: artArr)
            blit.generateMipmaps(for: albedoArr)
            blit.generateMipmaps(for: normalArr)
            blit.generateMipmaps(for: armArr)
            blit.endEncoding()
        }
        cb.commit()
        cb.waitUntilCompleted()
    }

    private func writeUniforms() {
        var u = CityUniforms()
        withUnsafeMutableBytes(of: &u.mat) { raw in
            let p = raw.bindMemory(to: SIMD4<Float>.self)
            for m in CityMat.allCases { p[Int(m.rawValue)] = SIMD4(1 / m.uvScale, m.roughness, 1, m.specular) }
        }
        withUnsafeMutableBytes(of: &u.tint) { raw in
            let p = raw.bindMemory(to: SIMD4<Float>.self)
            for (i, t) in CityTint.palette.enumerated() { p[i] = SIMD4(t, 1) }
        }
        withUnsafeMutableBytes(of: &u.ground) { raw in
            let p = raw.bindMemory(to: SIMD4<Float>.self)
            for i in 0..<16 {
                let g = GroundType(rawValue: UInt8(i)) ?? .grass
                p[i] = SIMD4(Float(g.material.rawValue), Float(g.tint), g.natural ? 1 : 0, 0)
            }
        }
        withUnsafeMutableBytes(of: &u.facadeA) { raw in
            let p = raw.bindMemory(to: SIMD4<Float>.self)
            for (i, s) in FacadeStyle.styles.enumerated() { p[i] = SIMD4(s.fh, s.sp, s.ww, s.sill) }
        }
        withUnsafeMutableBytes(of: &u.facadeB) { raw in
            let p = raw.bindMemory(to: SIMD4<Float>.self)
            for (i, s) in FacadeStyle.styles.enumerated() { p[i] = SIMD4(s.head, s.kind, FacadeStyle.margin, FacadeStyle.top) }
        }
        u.heightOrigin = city.heightOrigin
        u.heightCell = city.heightCell
        u.waterLevel = city.waterLevel
        u.coverOrigin = city.coverOrigin
        u.coverCell = city.coverCell
        u.rockMaterial = Float(CityMat.rock.rawValue)
        u.waterColor = SIMD4(city.waterColor, 1)
        if let w = water { u.waterGrid = SIMD4(w.gridOrigin.x, w.gridOrigin.y, 1 / w.gridCell, 1) }
        uniforms = device.makeBuffer(bytes: &u, length: MemoryLayout<CityUniforms>.stride, options: .storageModeShared)
    }

    /// The country past what is drawn, for the sky's pass (`SkyDome.bind`): its height, its hills', the middle of the map and
    /// how far from it the drawn ground ends.
    private(set) lazy var farLand: (ground: Float, hills: Float, middle: float2, reach: Float) = {
        // The lowest quarter of the ground round the edge.
        let n = city.heightSize
        var edge: [Float] = []
        for i in stride(from: 0, to: n, by: 16) {
            edge += [city.heights[i], city.heights[(n - 1) * n + i], city.heights[i * n], city.heights[i * n + n - 1]]
        }
        edge.sort()
        let extent = Float(n - 1) * city.heightCell * 0.5
        return (edge[edge.count / 4], 95, city.heightOrigin + float2(extent, extent), extent * 1.25)
    }()

    /// One patch of ground: a grid of squares, cut corner to corner as the collision cuts them, with skirts round it.
    private func buildTerrainGrid() {
        let n = WorldStream.nodeGrid
        var verts: [Float] = []
        var idx: [UInt16] = []
        for j in 0...n {
            for i in 0...n { verts += [Float(i), Float(j), 0] }
        }
        func at(_ i: Int, _ j: Int) -> UInt16 { UInt16(j * (n + 1) + i) }
        for j in 0..<n {
            for i in 0..<n {
                let a = at(i, j), b = at(i + 1, j), c = at(i, j + 1), d = at(i + 1, j + 1)
                idx += [a, d, b, a, c, d]
            }
        }
        // Skirts: a copy of each edge hanging down.
        var edge: [(Int, Int)] = []
        for i in 0..<n { edge.append((i, 0)) }
        for j in 0..<n { edge.append((n, j)) }
        for i in stride(from: n, to: 0, by: -1) { edge.append((i, n)) }
        for j in stride(from: n, to: 0, by: -1) { edge.append((0, j)) }
        let skirtBase = UInt16(verts.count / 3)
        for (i, j) in edge { verts += [Float(i), Float(j), 1] }
        for k in 0..<edge.count {
            let k1 = (k + 1) % edge.count
            let top0 = at(edge[k].0, edge[k].1), top1 = at(edge[k1].0, edge[k1].1)
            let bot0 = skirtBase + UInt16(k), bot1 = skirtBase + UInt16(k1)
            idx += [top0, bot0, bot1, top0, bot1, top1]
        }
        gridVB = device.makeBuffer(bytes: verts, length: verts.count * 4, options: .storageModeShared)
        gridIB = device.makeBuffer(bytes: idx, length: idx.count * 2, options: .storageModeShared)
        gridIndexCount = idx.count
    }

    private func buildNodeLevels() {
        let extent = Float(city.heightSize - 1) * city.heightCell
        terrainOrigin = city.heightOrigin
        var size = WorldStream.finestNode
        let n = city.heightSize
        let cellsPerNode = Int(size / city.heightCell)
        var count = Int((extent / size).rounded(.up))
        var mins = [Float](repeating: 0, count: count * count), maxs = [Float](repeating: 0, count: count * count)
        city.heights.withUnsafeBufferPointer { h in
            mins.withUnsafeMutableBufferPointer { mn in
                maxs.withUnsafeMutableBufferPointer { mx in
                    DispatchQueue.concurrentPerform(iterations: count) { tz in
                        for tx in 0..<count {
                            var lo = Float.greatestFiniteMagnitude, hi = -Float.greatestFiniteMagnitude
                            for j in (tz * cellsPerNode)...Swift.min(n - 1, (tz + 1) * cellsPerNode) {
                                for i in (tx * cellsPerNode)...Swift.min(n - 1, (tx + 1) * cellsPerNode) {
                                    let v = h[j * n + i]
                                    lo = Swift.min(lo, v)
                                    hi = Swift.max(hi, v)
                                }
                            }
                            mn[tz * count + tx] = lo
                            mx[tz * count + tx] = hi
                        }
                    }
                }
            }
        }
        nodeLevels = [(size, count, mins, maxs)]
        while count > 3 {
            let c2 = (count + 1) / 2
            var m2 = [Float](repeating: .greatestFiniteMagnitude, count: c2 * c2), x2 = [Float](repeating: -.greatestFiniteMagnitude, count: c2 * c2)
            for z in 0..<count {
                for x in 0..<count {
                    let k = (z / 2) * c2 + x / 2
                    m2[k] = Swift.min(m2[k], mins[z * count + x])
                    x2[k] = Swift.max(x2[k], maxs[z * count + x])
                }
            }
            size *= 2
            count = c2
            mins = m2
            maxs = x2
            nodeLevels.append((size, count, mins, maxs))
        }
    }

    // MARK: building in the background

    private func chunkKey(_ chunk: Int, _ lod: Int) -> Int { chunk * 2 + lod }
    private func regionKey(_ r: Int) -> Int { (1 << 24) + r }

    private func request(_ key: Int, priority: Float) {
        if let p = pending[key], p <= priority { return }
        pending[key] = priority
    }

    private func startWorkers() {
        lock.lock()
        let want = Swift.min(maxWorkers, pending.count) - workers
        if want > 0 { workers += want }
        lock.unlock()
        for _ in 0..<Swift.max(0, want) {
            buildQueue.async { [weak self] in self?.workLoop() }
        }
    }

    private func workLoop() {
        while true {
            lock.lock()
            guard let (key, _) = pending.min(by: { $0.value < $1.value }) else {
                workers -= 1
                lock.unlock()
                return
            }
            pending.removeValue(forKey: key)
            inFlight.insert(key)
            let gen = keyGen[key] ?? 0
            lock.unlock()
            let mesh = build(key)
            lock.lock()
            inFlight.remove(key)
            if let mesh { completed.append((key, mesh, gen)) }
            lock.unlock()
        }
    }

    private func upload(_ data: CityMeshData, ranges: [Int: Range<Int>] = [:]) -> GPUMesh? {
        // A chunk (or region) with nothing of its own to draw, only trees, which `Vegetation` draws: an empty mesh, so it
        // counts as built and isn't asked for again every frame.
        if data.indices.isEmpty, vegetation != nil, let vb = device.makeBuffer(length: 64, options: .storageModeShared),
           let ib = device.makeBuffer(length: 64, options: .storageModeShared) {
            return GPUMesh(vb: vb, ib: ib, indexCount: 0, treeStart: 0, bytes: 128, chunkRanges: ranges)
        }
        guard !data.indices.isEmpty,
              let vb = device.makeBuffer(bytes: data.vertices, length: data.vertices.count * MemoryLayout<CityVertex>.stride, options: .storageModeShared),
              let ib = device.makeBuffer(bytes: data.indices, length: data.indices.count * 4, options: .storageModeShared) else { return nil }
        return GPUMesh(vb: vb, ib: ib, indexCount: data.indices.count, treeStart: data.treeStart, bytes: vb.length + ib.length, chunkRanges: ranges,
                       towerRanges: data.towerRanges)
    }

    private func build(_ key: Int) -> GPUMesh? {
        if key >= 1 << 24 {
            // A region: each chunk's far mesh, one after another.
            let r = key - (1 << 24)
            let rps = city.chunksPerSide / WorldStream.regionSize
            var all = CityMeshData()
            var ranges: [Int: Range<Int>] = [:]
            for cz in 0..<WorldStream.regionSize {
                for cx in 0..<WorldStream.regionSize {
                    let chunk = ((r / rps) * WorldStream.regionSize + cz) * city.chunksPerSide + (r % rps) * WorldStream.regionSize + cx
                    if city.chunks[chunk].isEmpty { continue }
                    let m = mesher.build(chunk: chunk, lod: .far)
                    let base = UInt32(all.vertices.count)
                    let start = all.indices.count
                    all.vertices.append(contentsOf: m.vertices)
                    all.indices.append(contentsOf: m.indices.map { $0 + base })
                    all.towerRanges += m.towerRanges.map { ($0.lowerBound + start)..<($0.upperBound + start) }
                    ranges[chunk] = start..<all.indices.count
                }
            }
            all.treeStart = all.indices.count
            return upload(all, ranges: ranges)
        }
        let chunk = key / 2, lod = key % 2
        return upload(mesher.build(chunk: chunk, lod: lod == 0 ? .full : .shell))
    }

    /// Takes in what the builders have finished.
    private func collect() {
        lock.lock()
        let done = completed
        completed.removeAll()
        lock.unlock()
        for (key, mesh, gen) in done {
            builtGen[key] = gen
            if key >= 1 << 24 {
                regionMeshes[key - (1 << 24)] = mesh
            } else {
                let chunk = key / 2, lod = key % 2
                if let old = chunkMeshes[chunk][lod] { residentBytes -= old.bytes }
                chunkMeshes[chunk][lod] = mesh
                lastUsed[chunk] = frameIndex
                residentBytes += mesh.bytes
                stats.built += 1
            }
        }
    }

    private func evict() {
        guard residentBytes > WorldStream.budgetBytes else { return }
        let candidates = chunkMeshes.indices.filter { lastUsed[$0] < frameIndex && (chunkMeshes[$0][0] != nil || chunkMeshes[$0][1] != nil) }
            .sorted { lastUsed[$0] < lastUsed[$1] }
        for c in candidates {
            // The full detail goes first; the shell, which is small, only if that isn't enough.
            for lod in [0, 1] {
                if let m = chunkMeshes[c][lod] {
                    residentBytes -= m.bytes
                    chunkMeshes[c][lod] = nil
                    stats.evicted += 1
                }
                if residentBytes < WorldStream.budgetBytes * 9 / 10 { return }
            }
        }
    }

    /// Whether everything that would be drawn at full quality from here is ready (for benchmarks and screenshots).
    var isSettled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return pending.isEmpty && inFlight.isEmpty && completed.isEmpty && (facades?.isSettled ?? true) && (vegetation?.isSettled ?? true)
    }

    // MARK: per frame

    struct Frustum {
        var planes: [float4] = []
        init(_ m: float4x4) {
            let r0 = float4(m.columns.0.x, m.columns.1.x, m.columns.2.x, m.columns.3.x)
            let r1 = float4(m.columns.0.y, m.columns.1.y, m.columns.2.y, m.columns.3.y)
            let r2 = float4(m.columns.0.z, m.columns.1.z, m.columns.2.z, m.columns.3.z)
            let r3 = float4(m.columns.0.w, m.columns.1.w, m.columns.2.w, m.columns.3.w)
            // Reversed-Z, infinitely far: left, right, bottom, top and near (z <= w).
            planes = [r3 + r0, r3 - r0, r3 + r1, r3 - r1, r3 - r2]
        }
        func test(_ b: AABB) -> Bool {
            for p in planes {
                let v = float3(p.x >= 0 ? b.max.x : b.min.x, p.y >= 0 ? b.max.y : b.min.y, p.z >= 0 ? b.max.z : b.min.z)
                if p.x * v.x + p.y * v.y + p.z * v.z + p.w < 0 { return false }
            }
            return true
        }
        func test(sphere c: float3, _ r: Float) -> Bool {
            for p in planes {
                let l = length(float3(p.x, p.y, p.z))
                if (p.x * c.x + p.y * c.y + p.z * c.z + p.w) / l < -r { return false }
            }
            return true
        }
    }

    @inline(__always) private func distance(_ p: float3, _ b: AABB) -> Float {
        length(simd_max(simd_max(b.min - p, p - b.max), .zero))
    }

    /// Whether a box lands inside a light's view (seen along the light, any depth).
    private func inLight(_ b: AABB, _ m: float4x4) -> Bool {
        var lo = float2(repeating: .greatestFiniteMagnitude), hi = -lo
        for k in 0..<8 {
            let p = float3(k & 1 == 0 ? b.min.x : b.max.x, k & 2 == 0 ? b.min.y : b.max.y, k & 4 == 0 ? b.min.z : b.max.z)
            let q = m * float4(p, 1)
            lo = simd_min(lo, float2(q.x, q.y))
            hi = simd_max(hi, float2(q.x, q.y))
        }
        return hi.x > -1 && lo.x < 1 && hi.y > -1 && lo.y < 1
    }

    private func alloc(_ bytes: Int) -> (MTLBuffer, Int)? {
        let aligned = (ringOffset + 255) & ~255
        guard aligned + bytes <= ringSize else { return nil }
        ringOffset = aligned + bytes
        return (ring[frameIndex % ring.count], aligned)
    }

    private func upload<T>(_ array: [T]) -> (MTLBuffer, Int)? {
        let n = array.count * MemoryLayout<T>.stride
        guard n > 0, let (b, o) = alloc(n) else { return nil }
        array.withUnsafeBytes { (b.contents() + o).copyMemory(from: $0.baseAddress!, byteCount: n) }
        return (b, o)
    }

    /// Works out what to draw this frame from `eye` with `viewProj`, and into each shadow cascade; asks for what is
    /// missing. Never waits.
    func prepare(eye: float3, viewProj: float4x4, cascades: [float4x4], cascadeReach: [Float], time: Float = 0) {
        let started = CACurrentMediaTime()
        defer { stats.prepareMs = (CACurrentMediaTime() - started) * 1000 }
        frameIndex += 1
        ringOffset = 0
        eyeNow = eye
        collect()
        syncDamage()
        syncLights()
        debrisDraw = debris.isEmpty ? nil : upload(debris).map { ($0.0, $0.1, debris.count) }
        stats.drawCalls = 0
        stats.triangles = 0
        stats.fallbacks = 0
        stats.instances = 0
        sceneDraws.removeAll(keepingCapacity: true)
        shadowDraws = cascades.map { _ in [] }
        fullChunks.removeAll(keepingCapacity: true)
        let frustum = Frustum(viewProj)
        let cps = city.chunksPerSide
        let rps = cps / WorldStream.regionSize

        // Wants are recomputed every frame: whatever wasn't asked for again is dropped.
        var wants: [Int: Float] = [:]
        func want(_ key: Int, _ priority: Float) {
            if let p = wants[key], p <= priority { return }
            wants[key] = priority
        }
        var treeChunks: [Int] = []
        var propChunks: [Int] = []

        for r in 0..<(rps * rps) {
            let rb = regionBounds[r]
            guard rb.min.x <= rb.max.x else { continue }
            let rd = distance(eye, rb)
            if regionMeshes[r] == nil || stale(regionKey(r)) { want(regionKey(r), regionMeshes[r] == nil ? -1 : 50) }
            let rx = r % rps, rz = r / rps
            if rd > WorldStream.shellRange {
                if frustum.test(rb), let m = regionMeshes[r] {
                    sceneDraws.append(Draw(mesh: m, start: 0, count: m.indexCount))
                }
                continue
            }
            for cz in 0..<WorldStream.regionSize {
                for cx in 0..<WorldStream.regionSize {
                    let chunk = (rz * WorldStream.regionSize + cz) * cps + rx * WorldStream.regionSize + cx
                    let c = city.chunks[chunk]
                    if c.isEmpty { continue }
                    let d = distance(eye, c.bounds)
                    let desired = d < WorldStream.fullRange ? 0 : 1
                    // (A street light lying down may reach out over the edge of its chunk.)
                    let visible = frustum.test(lightChunks.contains(chunk) ? AABB(min: c.bounds.min - 8, max: c.bounds.max + 8) : c.bounds)
                    // Ask for what is in view first, then what is round about, for when the camera turns.
                    if visible {
                        want(chunkKey(chunk, desired), d)
                    } else if d < WorldStream.shellRange * 0.6 {
                        want(chunkKey(chunk, desired), d + 1500)
                    }
                    if desired == 0 && (chunkMeshes[chunk][1] == nil || stale(chunkKey(chunk, 1))) { want(chunkKey(chunk, 1), d + 800) }
                    guard visible else { continue }
                    var drawn = -1
                    if let m = chunkMeshes[chunk][desired] {
                        drawn = desired
                        sceneDraws.append(Draw(mesh: m, start: 0, count: (desired == 1 && d < WorldStream.treeModelRange) || (desired == 0 && d > WorldStream.dressRange) ? m.treeStart : m.indexCount,
                                               chunk: chunk, lod: desired))
                    } else if let m = chunkMeshes[chunk][1 - desired] {
                        drawn = 1 - desired
                        stats.fallbacks += 1
                        sceneDraws.append(Draw(mesh: m, start: 0, count: drawn == 1 && d < WorldStream.treeModelRange ? m.treeStart : m.indexCount,
                                               chunk: chunk, lod: drawn))
                    } else if let m = regionMeshes[r], let range = m.chunkRanges[chunk] {
                        stats.fallbacks += 1
                        sceneDraws.append(Draw(mesh: m, start: range.lowerBound, count: range.count))
                    } else {
                        stats.fallbacks += 1
                    }
                    if drawn == 0 { fullChunks.append(chunk) }
                    if drawn >= 0 {
                        lastUsed[chunk] = frameIndex
                        if d < WorldStream.treeModelRange && !c.trees.isEmpty { treeChunks.append(chunk) }
                    }
                }
            }
        }

        // Shadow casters: the chunks whose boxes fall in each cascade.
        var shadowTreeChunks: [[Int]] = cascades.map { _ in [] }
        for (ci, m) in cascades.enumerated() {
            let reach = cascadeReach[ci]
            let fine = ci != 1
            for chunk in 0..<(cps * cps) {
                let c = city.chunks[chunk]
                if c.isEmpty { continue }
                let o = city.chunkOrigin(chunk)
                let hx = Swift.max(0, abs(eye.x - (o.x + 64)) - 64), hz = Swift.max(0, abs(eye.z - (o.y + 64)) - 64)
                if hx > reach || hz > reach { continue }
                guard inLight(c.bounds, m) else { continue }
                let order = fine ? [0, 1] : [1, 0]
                var mesh: GPUMesh?
                var lodUsed = -1
                for l in order where mesh == nil {
                    if let mm = chunkMeshes[chunk][l] {
                        mesh = mm
                        lodUsed = l
                    }
                }
                let d = distance(eye, c.bounds)
                if let mesh {
                    lastUsed[chunk] = frameIndex
                    let withTrees = lodUsed != 0 && !(lodUsed == 1 && d < WorldStream.treeModelRange)
                    shadowDraws[ci].append(Draw(mesh: mesh, start: 0, count: withTrees ? mesh.indexCount : mesh.treeStart, chunk: chunk, lod: lodUsed))
                } else {
                    let r = (chunk / cps / WorldStream.regionSize) * rps + (chunk % cps) / WorldStream.regionSize
                    if let rm = regionMeshes[r], let range = rm.chunkRanges[chunk] {
                        shadowDraws[ci].append(Draw(mesh: rm, start: range.lowerBound, count: range.count))
                    }
                }
                if d < WorldStream.treeModelRange && !c.trees.isEmpty && (mesh == nil || lodUsed == 0 || lodUsed == 1) {
                    shadowTreeChunks[ci].append(chunk)
                }
            }
        }

        // Hand the builders this frame's wants.
        lock.lock()
        pending = wants.filter { k, _ in
            if inFlight.contains(k) { return false }
            if (keyGen[k] ?? 0) != (builtGen[k] ?? 0) { return true }
            if k >= 1 << 24 { return regionMeshes[k - (1 << 24)] == nil }
            return chunkMeshes[k / 2][k % 2] == nil
        }
        stats.pending = pending.count + inFlight.count
        lock.unlock()
        startWorkers()
        evict()

        // Ground patches.
        nodes.removeAll(keepingCapacity: true)
        selectNodes(eye: eye, frustum: frustum)
        nodeBuffer = upload(nodes)
        stats.terrainNodes = nodes.count
        groundLOD?.update(nodes)

        facades?.prepare(eye: eye, viewProj: viewProj, full: fullChunks, shadowReach: cascadeReach.first ?? 60)
        doors?.prepare(eye: eye, viewProj: viewProj, full: fullChunks, shadowReach: cascadeReach.first ?? 60) { upload($0) }

        // The water's tiles in view, runs of them drawn together.
        waterRanges.removeAll(keepingCapacity: true)
        sheetInView = false
        if let w = water {
            for t in w.tiles where frustum.test(t.bounds) {
                if let last = waterRanges.last, last.upperBound == t.start {
                    waterRanges[waterRanges.count - 1] = last.lowerBound..<(t.start + t.count)
                } else {
                    waterRanges.append(t.start..<(t.start + t.count))
                }
            }
            sheetInView = w.sheetCount > 0 && frustum.test(w.sheetBounds)
        }

        // Instances of trees and props.
        sceneInstances = gatherInstances(treeChunks: treeChunks, propChunks: propChunks, eye: eye, frustum: frustum)
        shadowInstances = cascades.indices.map { ci in gatherInstances(treeChunks: shadowTreeChunks[ci], propChunks: ci == 0 ? propChunks : [], eye: eye, frustum: nil) }
        props?.prepare(eye: eye, viewProj: viewProj, full: fullChunks)
        vegetation?.prepare(eye: eye, viewProj: viewProj, planes: frustum.planes, cascadeReach: cascadeReach, time: time)

        stats.chunksResident = chunkMeshes.reduce(0) { $0 + ($1[0] != nil ? 1 : 0) + ($1[1] != nil ? 1 : 0) }
        stats.regionsResident = regionMeshes.reduce(0) { $0 + ($1 != nil ? 1 : 0) }
        stats.bytes = residentBytes + regionMeshes.reduce(0) { $0 + ($1?.bytes ?? 0) }
    }

    private func selectNodes(eye: float3, frustum: Frustum) {
        let top = nodeLevels.count - 1
        let (_, count, _, _) = nodeLevels[top]
        func visit(_ level: Int, _ x: Int, _ z: Int) {
            let lv = nodeLevels[level]
            guard x < lv.count, z < lv.count else { return }
            let i = z * lv.count + x
            let o = terrainOrigin + float2(Float(x), Float(z)) * lv.size
            let box = AABB(min: float3(o.x, lv.minH[i] - 1, o.y), max: float3(o.x + lv.size, lv.maxH[i] + 1, o.y + lv.size))
            guard frustum.test(box) else { return }
            if level > 0 && distance(eye, box) < lv.size * 2.4 {
                for dz in 0..<2 {
                    for dx in 0..<2 { visit(level - 1, x * 2 + dx, z * 2 + dz) }
                }
                return
            }
            let cell = lv.size / Float(WorldStream.nodeGrid)
            nodes.append(TerrainNode(ox: o.x, oz: o.y, size: lv.size, skirt: cell * 1.2 + 0.5))
        }
        for z in 0..<count {
            for x in 0..<count { visit(top, x, z) }
        }
    }

    private func gatherInstances(treeChunks: [Int], propChunks: [Int], eye: float3, frustum: Frustum?) -> [InstanceBatch] {
        var perTree = [[ModelInstance]](repeating: [], count: treeModels.count)
        var perProp = [[ModelInstance]](repeating: [], count: propModels.count)
        func instance(_ m: float4x4, ao: Float) -> ModelInstance {
            ModelInstance(r0: float4(m.columns.0.x, m.columns.1.x, m.columns.2.x, m.columns.3.x),
                          r1: float4(m.columns.0.y, m.columns.1.y, m.columns.2.y, m.columns.3.y),
                          r2: float4(m.columns.0.z, m.columns.1.z, m.columns.2.z, m.columns.3.z),
                          light: float4(0, 0, 0, ao))
        }
        let r2 = WorldStream.treeModelRange * WorldStream.treeModelRange
        for chunk in treeChunks where vegetation == nil {
            for t in city.trees[city.chunks[chunk].trees] {
                let d = t.position - eye
                if dot(d, d) > r2 { continue }
                let h = CityModel.treeHeight(t)
                if let f = frustum, !f.test(sphere: t.position + float3(0, h * 0.5, 0), Swift.max(h, CityModel.treeRadius(t))) { continue }
                perTree[Swift.min(Int(t.kind), treeModels.count - 1) == Int(t.kind) ? Int(t.kind) : (t.kind == TreeSpecies.palm.rawValue ? 3 : 0)].append(instance(CityModel.treeMatrix(t), ao: 0.85))
            }
        }
        let p2 = WorldStream.propRange * WorldStream.propRange
        for chunk in propChunks {
            for p in city.props[city.chunks[chunk].props] {
                let d = p.position - eye
                if dot(d, d) > p2 { continue }
                if let veg = vegetation, veg.propModel[Int(p.model)] != nil { continue }
                let model = propModels[Int(p.model)]
                let small = model.bounds.size.y < 1.2
                if small && dot(d, d) > p2 * 0.25 { continue }
                if let f = frustum, !f.test(sphere: p.position + float3(0, 1, 0), length(model.bounds.size) * p.scale) { continue }
                let m = float4x4(translation: p.position) * float4x4(rotationY: p.yaw) * float4x4(scale: float3(repeating: p.scale))
                perProp[Int(p.model)].append(instance(m, ao: 0.8))
            }
        }
        var out: [InstanceBatch] = []
        for (i, list) in perTree.enumerated() where !list.isEmpty {
            if let (b, o) = upload(list) { out.append(InstanceBatch(model: treeModels[i], buffer: b, offset: o, count: list.count)) }
        }
        for (i, list) in perProp.enumerated() where !list.isEmpty {
            if let (b, o) = upload(list) { out.append(InstanceBatch(model: propModels[i], buffer: b, offset: o, count: list.count)) }
        }
        return out
    }

    // MARK: damage

    /// Takes in what has been destroyed since last time (`CityDamage`): the holes' shapes for the shaders, which chunks
    /// have them, and their broken edges and rubble; the facades and props are told too.
    private func syncDamage() {
        zeroRimPlaces()
        guard let damage = city.damage, damage.revision != damageRevision else { return }
        let st = damage.current
        damageRevision = st.revision
        syncHoles(st)
        interiors?.sync(fallen: st.fallen, structure: city.structure)
        // Buildings that have changed: what they reach is built again.
        var changed: [AABB] = []
        // (A street light down is still in its chunk's mesh, and bent there: `syncLights`.)
        let lights = city.structure?.lights
        for (b, f) in st.fallen where seenFallen[b]?.revision != f.revision {
            if lights?.light(ofBuilding: b) != nil {
                seenFallen[b] = (f.revision, f.bounds)
                continue
            }
            changed.append(f.bounds)
            if let old = seenFallen[b]?.bounds { changed.append(old) }
            seenFallen[b] = (f.revision, f.bounds)
        }
        for (b, seen) in seenFallen where st.fallen[b] == nil {
            if lights?.light(ofBuilding: b) == nil { changed.append(seen.bounds) }
            seenFallen[b] = nil
        }
        if !changed.isEmpty {
            markStale(changed)
            facades?.markStale(changed)
        }
        // The holes' broken edges and rubble, and the heaps buildings have left.
        var now: [RimKey: [CityVertex]] = [:]
        for (k, m) in st.meshes.enumerated() where !m.vertices.isEmpty { now[.hole(k)] = m.vertices }
        for (b, f) in st.fallen where !f.heap.vertices.isEmpty { now[.heap(b)] = f.heap.vertices }
        syncRim(now)
        props?.applyDamage(wrecks: st.wrecks, gone: st.gone)
        props?.applyDown(st.down)
    }

    /// Works out the towers as they are seen in each other's glass, again whenever more of the city has come down.
    private func syncTowersSeen() {
        let down = city.damage?.current.down
        guard towersSeen == nil || towersSeenDown != down?.count ?? 0 else { return }
        towersSeenDown = down?.count ?? 0
        let rows = TowerLook.reflected(towerBlocks.head, towerBlocks.blocks, down: down)
        // (A new buffer: frames still being drawn may be reading the old one.)
        towersSeen = device.makeBuffer(bytes: rows, length: rows.count * MemoryLayout<float4>.stride, options: .storageModeShared)
    }

    /// Takes in how the street lights that aren't as built are drawn, if that has changed.
    private func syncLights() {
        guard pCityLights != nil, pCityShadowLights != nil, let f = city.structure?.lights, let now = f.changes(since: lightRevision) else { return }
        lightRevision = now.revision
        lightChunks = now.chunks
        guard !now.lights.isEmpty else { return }
        let stride = MemoryLayout<StreetLightGPU>.stride
        while lightBuffers.count < 4 {
            guard let b = device.makeBuffer(length: Swift.max(f.places, 1) * stride, options: .storageModeShared) else {
                lightChunks = []
                return
            }
            lightBuffers.append(b)
        }
        lightTurn = (lightTurn + 1) % lightBuffers.count
        let to = lightBuffers[lightTurn].contents()
        memset(to, 0, f.places * stride)
        for l in now.lights { to.storeBytes(of: l.pose, toByteOffset: l.place * stride, as: StreetLightGPU.self) }
    }

    /// Binds a chunk's street lights (`syncLights`) for the shaders that bend them, if any of them isn't as built.
    private func bindLights(_ enc: MTLRenderCommandEncoder, _ d: Draw) -> Bool {
        guard d.chunk >= 0, lightChunks.contains(d.chunk), let start = city.structure?.lights.start(ofChunk: d.chunk) else { return false }
        enc.setVertexBuffer(lightBuffers[lightTurn], offset: start * MemoryLayout<StreetLightGPU>.stride, index: 14)
        return true
    }

    /// The holes' shapes for the shaders and which chunks each reaches: only the new ones looked at, unless they have
    /// all been taken away since.
    private func syncHoles(_ st: CityDamage.State) {
        let count = Swift.min(st.holes.count, st.shapes.count)
        let same = holesSeen <= count && (holesSeen == 0 || st.holes[holesSeen - 1] == lastHoleSeen)
        if same && count == holesSeen { return }
        if !same {
            holesSeen = 0
            holeBounds.removeAll()
            chunkHoles.removeAll()
        }
        for k in holesSeen..<count {
            // Each hole reaches as far as its soot does round it.
            let s = st.shapes[k]
            let r = s.rMax * 0.95 + 0.1
            let b = AABB(min: s.bounds.min - float3(r, r, r), max: s.bounds.max + float3(r, r, r))
            holeBounds.append(b)
            for c in city.chunks.indices where !city.chunks[c].isEmpty && city.chunks[c].bounds.overlaps(b) {
                chunkHoles[c, default: []].append(UInt32(k))
            }
        }
        holesSeen = count
        lastHoleSeen = count > 0 ? st.holes[count - 1] : nil
        let gpu = st.shapes.prefix(count).map(\.gpu)
        holeBuffer = gpu.isEmpty ? nil : gpu.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }
        facades?.setHoles(buffer: holeBuffer, bounds: holeBounds)
    }

    /// Whether two arrays are the very same storage (not just equal): the same piece, unchanged.
    private static func sameStorage(_ a: [CityVertex], _ b: [CityVertex]) -> Bool {
        guard a.count == b.count else { return false }
        return a.withUnsafeBufferPointer { pa in b.withUnsafeBufferPointer { pb in pa.baseAddress == pb.baseAddress } }
    }

    /// Brings the rim buffer up to `now`: unchanged pieces left where they are, the rest written at the end, and what
    /// is gone zeroed later; packed into a new buffer when it must be.
    private func syncRim(_ now: [RimKey: [CityVertex]]) {
        let stride = MemoryLayout<CityVertex>.stride
        var fresh: [(RimKey, [CityVertex])] = []
        for (key, v) in now {
            if let p = rimPieces[key], WorldStream.sameStorage(p.vertices, v) { continue }
            fresh.append((key, v))
        }
        let freshKeys = Set(fresh.map { $0.0 })
        let goneKeys = rimPieces.keys.filter { now[$0] == nil || freshKeys.contains($0) }
        if fresh.isEmpty && goneKeys.isEmpty { return }
        for key in goneKeys {
            guard let p = rimPieces.removeValue(forKey: key) else { continue }
            rimDead += p.vertices.count
            rimToZero.append((p.start, p.vertices.count, frameIndex + 4))
        }
        let adding = fresh.reduce(0) { $0 + $1.1.count }
        let kept = rimEnd - rimDead
        if rimBuffer == nil || rimEnd + adding > (rimBuffer?.length ?? 0) / stride || rimDead > kept + adding {
            // Packed into a new buffer, with room to grow: the old one is let go once the frames drawing it are done.
            let live = kept + adding
            rimToZero.removeAll()
            rimDead = 0
            rimEnd = 0
            guard live > 0, let buf = device.makeBuffer(length: Swift.max(live + live / 2, 3 * 4096) * stride, options: .storageModeShared) else {
                rimBuffer = nil
                rimPieces.removeAll()
                return
            }
            rimBuffer = buf
            let old = rimPieces.sorted { $0.value.start < $1.value.start }
            rimPieces.removeAll()
            for (key, p) in old { writeRim(key, p.vertices, into: buf) }
        }
        guard let buf = rimBuffer else { return }
        for (key, v) in fresh { writeRim(key, v, into: buf) }
    }

    private func writeRim(_ key: RimKey, _ v: [CityVertex], into buf: MTLBuffer) {
        let stride = MemoryLayout<CityVertex>.stride
        v.withUnsafeBytes { src in
            (buf.contents() + rimEnd * stride).copyMemory(from: src.baseAddress!, byteCount: src.count)
        }
        rimPieces[key] = RimPiece(vertices: v, start: rimEnd)
        rimEnd += v.count
    }

    /// Zeroes the places of pieces gone once no frame still being drawn can be using them: all three corners of each
    /// triangle at the same point, which draws nothing.
    private func zeroRimPlaces() {
        guard !rimToZero.isEmpty, let buf = rimBuffer else { return }
        let stride = MemoryLayout<CityVertex>.stride
        rimToZero.removeAll { z in
            guard frameIndex > z.after else { return false }
            memset(buf.contents() + z.start * stride, 0, z.count * stride)
            return true
        }
    }

    @inline(__always) private func stale(_ key: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return (keyGen[key] ?? 0) != (builtGen[key] ?? 0)
    }

    /// The chunks (both detail levels) and regions each box reaches are to be built again: drawn as they are till then.
    private func markStale(_ boxes: [AABB]) {
        let rps = city.chunksPerSide / WorldStream.regionSize
        lock.lock()
        for c in city.chunks.indices where !city.chunks[c].isEmpty {
            let cb = city.chunks[c].bounds
            guard boxes.contains(where: { $0.min.x <= cb.max.x && $0.max.x >= cb.min.x && $0.min.z <= cb.max.z && $0.max.z >= cb.min.z }) else { continue }
            for k in [chunkKey(c, 0), chunkKey(c, 1), regionKey((c / city.chunksPerSide / WorldStream.regionSize) * rps + (c % city.chunksPerSide) / WorldStream.regionSize)] {
                keyGen[k, default: 0] += 1
            }
        }
        lock.unlock()
    }

    /// The list of holes a draw's shader is given (`inWallHole`): a word with their count and how to treat them, then
    /// their indices; the nearest 64 if there are more. Nil for a draw with none.
    private func holeList(_ d: Draw, darken: Bool) -> [UInt32]? {
        guard d.chunk >= 0, var hs = chunkHoles[d.chunk], !hs.isEmpty else { return nil }
        if hs.count > 64 {
            hs.sort { simd_distance(holeBounds[Int($0)].center, eyeNow) < simd_distance(holeBounds[Int($1)].center, eyeNow) }
            hs = Array(hs.prefix(64))
        }
        return [UInt32(hs.count) | (darken ? UInt32(HOLE_DARKEN) : UInt32(HOLE_SLAB))] + hs
    }

    /// The holes whose reach overlaps a box, as a draw's list (`holeList`), for the facades.
    static func holeList(_ bounds: [AABB], overlapping b: AABB, eye: float3) -> [UInt32]? {
        var hs: [UInt32] = []
        for (k, hb) in bounds.enumerated() where hb.overlaps(b) { hs.append(UInt32(k)) }
        guard !hs.isEmpty else { return nil }
        if hs.count > 64 {
            hs.sort { simd_distance(bounds[Int($0)].center, eye) < simd_distance(bounds[Int($1)].center, eye) }
            hs = Array(hs.prefix(64))
        }
        return [UInt32(hs.count)] + hs
    }

    // MARK: encoding

    /// What the instance shaders need to stand things on the ground as drawn: buffer 7, vertex textures 10 and 11.
    /// The ground patches drawn this frame (for `--ground-check`).
    var selectedNodes: [TerrainNode] { nodes }

    func bindGround(_ enc: MTLRenderCommandEncoder) {
        guard let g = groundLOD, let t = g.current else { return }
        var u = g.uniforms
        enc.setVertexBytes(&u, length: MemoryLayout<GroundLODGPU>.stride, index: 7)
        enc.setVertexTexture(t, index: 10)
        enc.setVertexTexture(heightTex, index: 11)
    }

    /// Mech Royale's ruins this frame (`HexRuinUniforms`): what the shadows of the city, its facades, props and models
    /// are brought down by, as they are in the picture.
    var hexRuin = HexRuinUniforms()

    /// The trees round about from straight above, apart from all else (LightField.swift).
    func encodeOverheadTrees(_ enc: MTLRenderCommandEncoder, lightVP: float4x4) {
        bindGround(enc)
        vegetation?.encodeShadow(enc, cascade: 3, lightVP: lightVP)
    }

    func encodeShadow(_ enc: MTLRenderCommandEncoder, cascade: Int, lightVP: float4x4) {
        var vp = lightVP
        var ruin = hexRuin
        enc.setVertexBytes(&ruin, length: MemoryLayout<HexRuinUniforms>.stride, index: 9)
        if let (nb, no) = nodeBuffer, !nodes.isEmpty {
            enc.setRenderPipelineState(pTerrainShadow)
            enc.setVertexBuffer(gridVB, offset: 0, index: 0)
            enc.setVertexBytes(&vp, length: MemoryLayout<float4x4>.stride, index: 1)
            enc.setVertexBuffer(nb, offset: no, index: 2)
            enc.setVertexBuffer(uniforms, offset: 0, index: 3)
            enc.setVertexTexture(heightTex, index: 0)
            enc.drawIndexedPrimitives(type: .triangle, indexCount: gridIndexCount, indexType: .uint16, indexBuffer: gridIB, indexBufferOffset: 0, instanceCount: nodes.count)
            stats.drawCalls += 1
            stats.triangles += gridIndexCount / 3 * nodes.count
        }
        enc.setRenderPipelineState(pCityShadow)
        enc.setVertexBytes(&vp, length: MemoryLayout<float4x4>.stride, index: 1)
        var using: MTLRenderPipelineState = pCityShadow
        func use(_ p: MTLRenderPipelineState) {
            if p !== using { enc.setLitPipeline(p) }
            using = p
        }
        for d in shadowDraws[cascade] where d.count > 0 {
            // A chunk with street lights bent or down.
            let bent = bindLights(enc, d)
            // A chunk drawn in full with holes in its walls: sunlight falls through them.
            if d.lod == 0, let list = holeList(d, darken: false), let p = bent ? pCityShadowHolesLights : pCityShadowHoles, let hb = holeBuffer {
                use(p)
                enc.setFragmentBuffer(hb, offset: 0, index: 12)
                list.withUnsafeBytes { enc.setFragmentBytes($0.baseAddress!, length: $0.count, index: 13) }
            } else {
                use((bent ? pCityShadowLights : nil) ?? pCityShadow)
            }
            enc.setVertexBuffer(d.mesh.vb, offset: 0, index: 0)
            enc.drawIndexedPrimitives(type: .triangle, indexCount: d.count, indexType: .uint32, indexBuffer: d.mesh.ib, indexBufferOffset: d.start * 4)
            stats.drawCalls += 1
            stats.triangles += d.count / 3
        }
        use(pCityShadow)
        // The holes' broken edges and rubble, the heaps, and pieces falling.
        if let rim = rimBuffer, rimEnd > 0 {
            enc.setVertexBuffer(rim, offset: 0, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: rimEnd)
            stats.drawCalls += 1
            stats.triangles += (rimEnd - rimDead) / 3
        }
        if let d = debrisDraw {
            enc.setVertexBuffer(d.buffer, offset: d.offset, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: d.count)
            stats.drawCalls += 1
            stats.triangles += d.count / 3
        }
        facades?.encodeShadow(enc, cascade: cascade, lightVP: lightVP)
        doors?.encodeShadow(enc, cascade: cascade, lightVP: lightVP)
        bindGround(enc)
        if let props, props.casts(into: cascade) {
            enc.setVertexBytes(&vp, length: MemoryLayout<float4x4>.stride, index: 1)
            props.encodeShadow(enc, cascade: cascade)
        }
        enc.setRenderPipelineState(pInstShadow)
        for batch in shadowInstances[cascade] {
            enc.setVertexBuffer(batch.model.vertexBuffer, offset: 0, index: 0)
            enc.setVertexBuffer(batch.buffer, offset: batch.offset, index: 4)
            for sub in batch.model.submeshes {
                enc.drawIndexedPrimitives(type: .triangle, indexCount: sub.indexCount, indexType: .uint32, indexBuffer: batch.model.indexBuffer,
                                          indexBufferOffset: sub.indexStart * 4, instanceCount: batch.count)
                stats.drawCalls += 1
                stats.triangles += sub.indexCount / 3 * batch.count
            }
        }
        if cascade != 3 { vegetation?.encodeShadow(enc, cascade: cascade, lightVP: lightVP) }
    }

    /// Draws the ground, the city and the near trees and props. The frame uniforms (buffer 1), sky (texture 3) and
    /// shadow map (texture 4) are already bound.
    func encodeScene(_ enc: MTLRenderCommandEncoder) {
        enc.setFragmentBuffer(uniforms, offset: 0, index: 3)
        // The water's height, for the wet band on the ground and on what stands in the water.
        enc.setFragmentTexture(water?.levelTexture ?? heightTex, index: 8)
        enc.setFragmentTexture(albedoArr, index: 0)
        enc.setFragmentTexture(normalArr, index: 1)
        enc.setFragmentTexture(armArr, index: 2)
        enc.setFragmentTexture(artArr, index: 7)
        ground?.bind(enc)
        enc.setFragmentTexture(wallTex, index: 24)
        enc.setFragmentBuffer(roads.buffer, offset: 0, index: 17)
        enc.setFragmentTexture(roadWear, index: 16)
        if let (nb, no) = nodeBuffer, !nodes.isEmpty {
            enc.setLitPipeline(lowStep ? pTerrainLow ?? pTerrain : pTerrain)
            enc.setCullMode(.none)
            enc.setVertexBuffer(gridVB, offset: 0, index: 0)
            enc.setVertexBuffer(nb, offset: no, index: 2)
            enc.setVertexBuffer(uniforms, offset: 0, index: 3)
            enc.setVertexTexture(heightTex, index: 0)
            enc.setFragmentTexture(coverTex, index: 6)
            vegetation?.grass?.bindField(enc)
            enc.drawIndexedPrimitives(type: .triangle, indexCount: gridIndexCount, indexType: .uint16, indexBuffer: gridIB, indexBufferOffset: 0, instanceCount: nodes.count)
            stats.drawCalls += 1
            stats.triangles += gridIndexCount / 3 * nodes.count
            enc.setCullMode(.back)
        }
        syncTowersSeen()
        enc.setFragmentBuffer(towersSeen, offset: 0, index: 15)
        enc.setLitPipeline(pCity)
        var using: MTLRenderPipelineState = pCity
        func use(_ p: MTLRenderPipelineState) {
            if p !== using { enc.setLitPipeline(p) }
            using = p
        }
        for d in sceneDraws where d.count > 0 {
            // A chunk with street lights bent or down.
            let bent = bindLights(enc, d)
            // A chunk with holes in its walls: left out of what is drawn in full, blackened on the outsides drawn from afar.
            let holed: Bool
            if let list = holeList(d, darken: d.lod != 0), let p = bent ? pCityHolesLights : pCityHoles, let hb = holeBuffer {
                use(p)
                enc.setFragmentBuffer(hb, offset: 0, index: 12)
                list.withUnsafeBytes { enc.setFragmentBytes($0.baseAddress!, length: $0.count, index: 13) }
                holed = true
            } else {
                use((bent ? pCityLights : nil) ?? pCity)
                holed = false
            }
            enc.setVertexBuffer(d.mesh.vb, offset: 0, index: 0)
            func draw(_ from: Int, _ to: Int) {
                guard to > from else { return }
                enc.drawIndexedPrimitives(type: .triangle, indexCount: to - from, indexType: .uint32, indexBuffer: d.mesh.ib, indexBufferOffset: from * 4)
                stats.drawCalls += 1
                stats.triangles += (to - from) / 3
            }
            // Its towers' faces by their own shader, the rest of it round them.
            var at = d.start
            let end = d.start + d.count, own = using
            if let tower = holed ? pTowerHoles : pTower {
                for r in d.mesh.towerRanges where r.upperBound > at && r.lowerBound < end {
                    draw(at, r.lowerBound)
                    use(tower)
                    draw(Swift.max(at, r.lowerBound), Swift.min(end, r.upperBound))
                    use(own)
                    at = r.upperBound
                }
            }
            draw(at, end)
        }
        use(pCity)
        // The holes' broken edges (seen from either side) and rubble, the heaps, and pieces falling.
        if let rim = rimBuffer, rimEnd > 0 {
            enc.setCullMode(.none)
            enc.setVertexBuffer(rim, offset: 0, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: rimEnd)
            enc.setCullMode(.back)
            stats.drawCalls += 1
            stats.triangles += (rimEnd - rimDead) / 3
        }
        if let d = debrisDraw {
            enc.setCullMode(.none)
            enc.setVertexBuffer(d.buffer, offset: d.offset, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: d.count)
            enc.setCullMode(.back)
            stats.drawCalls += 1
            stats.triangles += d.count / 3
        }
        if let f = facades {
            f.encodeScene(enc)
            stats.drawCalls += f.stats.drawCalls
            stats.triangles += f.stats.triangles
        }
        if let d = doors {
            d.encodeScene(enc)
            stats.drawCalls += d.drawCalls
            stats.triangles += d.triangles
        }
        enc.setLitPipeline(pInst)
        for batch in sceneInstances {
            enc.setVertexBuffer(batch.model.vertexBuffer, offset: 0, index: 0)
            enc.setVertexBuffer(batch.buffer, offset: batch.offset, index: 4)
            stats.instances += batch.count
            for sub in batch.model.submeshes {
                var u = DrawUniforms(model: .identity, tint: .one, baked: .zero, metallic: sub.material.metallic, roughness: sub.material.roughness,
                                     useBaked: 1, normalStrength: sub.material.normalStrength, alphaCut: 0, specular: sub.material.specular,
                                     viewModel: 0, subsurface: 0, rim: .zero, hair: .zero, hairChain: .zero)
                enc.setFragmentBytes(&u, length: MemoryLayout<DrawUniforms>.stride, index: 2)
                enc.setFragmentTexture(sub.material.albedo, index: 0)
                enc.setFragmentTexture(sub.material.normal, index: 1)
                enc.setFragmentTexture(sub.material.arm, index: 2)
                enc.drawIndexedPrimitives(type: .triangle, indexCount: sub.indexCount, indexType: .uint32, indexBuffer: batch.model.indexBuffer,
                                          indexBufferOffset: sub.indexStart * 4, instanceCount: batch.count)
                stats.drawCalls += 1
                stats.triangles += sub.indexCount / 3 * batch.count
            }
        }
        bindGround(enc)
        props?.encodeScene(enc)
        if let veg = vegetation, !hideVegetation {
            veg.encodeScene(enc, cityUniforms: uniforms, heights: heightTex, cover: coverTex)
            stats.drawCalls += veg.stats.drawCalls
            stats.triangles += veg.stats.triangles
        }
    }

    /// The water, over everything opaque. The depth test is the renderer's read-only one; `sceneColor` and `sceneDepth`
    /// are copies of what is under it, which it is seen through and reflects. The frame uniforms (buffer 1), sky
    /// (texture 3) and shadow map (texture 4) are already bound.
    func encodeWater(_ enc: MTLRenderCommandEncoder, sceneColor: MTLTexture?, sceneDepth: MTLTexture?) {
        facades?.encodeGlass(enc, cityUniforms: uniforms)
        doors?.encodeGlass(enc)
        guard let w = water, let color = sceneColor, let depth = sceneDepth, waterInView else { return }
        enc.setCullMode(.none)
        enc.setVertexBuffer(w.vertexBuffer, offset: 0, index: 0)
        enc.setFragmentBuffer(uniforms, offset: 0, index: 3)
        enc.setFragmentTexture(heightTex, index: 0)
        enc.setFragmentTexture(color, index: 5)
        enc.setFragmentTexture(depth, index: 6)
        enc.setFragmentTexture(w.detail, index: 7)
        enc.setLitPipeline(pWater)
        for r in waterRanges {
            enc.drawIndexedPrimitives(type: .triangle, indexCount: r.count, indexType: .uint32, indexBuffer: w.indexBuffer, indexBufferOffset: r.lowerBound * 4)
            stats.drawCalls += 1
            stats.triangles += r.count / 3
        }
        if sheetInView {
            enc.setLitPipeline(pWaterSheet)
            enc.drawIndexedPrimitives(type: .triangle, indexCount: w.sheetCount, indexType: .uint32, indexBuffer: w.indexBuffer, indexBufferOffset: w.sheetStart * 4)
            stats.drawCalls += 1
            stats.triangles += w.sheetCount / 3
        }
        enc.setCullMode(.back)
    }
}
