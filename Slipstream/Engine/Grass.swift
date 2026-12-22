import Foundation
import Metal
import simd

/// The grass, blade by blade (`Shaders/Gfx/Grass.msl`), for `Vegetation`.
///
/// The ground is cut into 4 m tiles; those round the eye that have grass on them and are in view are handed to the GPU
/// as blocks of 64 blades, as many as the distance calls for. The shader places every blade from its tile and number
/// alone, so it stands in the same spot for everyone. Fewer and wider blades are drawn further off, and on the graphics
/// slider's lower steps: they cover as much ground, stand as tall and reach as far on every step, so they hide the same.
///
/// `field` says what grows and lies where, a texel two metres (r how much stands there, g how wild it is, b wildflowers,
/// a the litter of the trees over it): the blades, the plants among them and the ground under them all read it.
final class GrassField {
    static let tile: Float = 4
    static let blockBlades = 64
    /// The grass sinks into the ground between these distances, metres: the same on every step.
    static let reachNear: Float = 26, reachFar: Float = 50

    struct FrameGPU {
        var density = float4.zero
        var reach = float4.zero
        var wind = float4.zero
    }

    let device: MTLDevice
    let city: CityModel
    private var pBlade: MTLRenderPipelineState!
    private var depthState: MTLDepthStencilState!
    /// Index buffers for a block of blades of 7, 4, 2 and 1 segments.
    private var lodIndices: [(buffer: MTLBuffer, count: Int, verts: Int)] = []
    private(set) var mask: MTLTexture?
    private(set) var field: MTLTexture?
    private let noField: MTLTexture
    /// Whether anything grows in each tile, and the ground's middle height there.
    private var tileGrows: [UInt8] = []
    private let tilesPerSide: Int

    private struct Draw { let lod: Int, buffer: MTLBuffer, offset: Int, count: Int }
    private var draws: [Draw] = []
    private var frame = FrameGPU()

    // The hedges, bushes and potted plants the city builds of boxes and domes: real leaves stand on them.
    private struct BodyGPU { var middle, half, look: float4 }
    private var pLeaf: MTLRenderPipelineState!
    private var leafIndices: MTLBuffer!
    private var bodies: [BodyGPU] = []
    private var bodyBuffer: MTLBuffer?
    private var bodyCells: [Int64: [Int32]] = [:]
    private static let bodyCell: Float = 32
    static let leafNear: Float = 26, leafFar: Float = 42
    private var leafDraw: (buffer: MTLBuffer, offset: Int, count: Int)?
    private var leafFrame = FrameGPU()
    private(set) var blades = 0
    private(set) var triangles = 0
    /// Wildflowers, reeds, weeds, fallen leaves and the rest of what is small (Plants.swift).
    private(set) var plants: PlantField?

    init?(device: MTLDevice, library: MTLLibrary, city: CityModel) {
        self.device = device
        self.city = city
        tilesPerSide = Int((Float(city.coverSize) / GrassField.tile).rounded(.up))
        let nd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
        nd.usage = .shaderRead
        nd.storageMode = .shared
        guard let none = device.makeTexture(descriptor: nd) else { return nil }
        noField = none
        var zero: UInt32 = 0
        none.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &zero, bytesPerRow: 4)
        guard let p = GrassField.pipeline(device, library, "blade_vs", "blade_fs") else { return nil }
        pBlade = p
        let dd = MTLDepthStencilDescriptor()
        dd.depthCompareFunction = .lessEqual
        dd.isDepthWriteEnabled = true
        depthState = device.makeDepthStencilState(descriptor: dd)
        for seg in [7, 4, 2, 1] {
            let v = seg * 2 + 1
            var idx: [UInt16] = []
            for b in 0..<GrassField.blockBlades {
                let o = UInt16(b * v)
                for s in 0..<seg {
                    let a = o + UInt16(s * 2)
                    if s == seg - 1 { idx += [a, a + 1, a + 2] } else { idx += [a, a + 1, a + 2, a + 1, a + 3, a + 2] }
                }
            }
            guard let ib = device.makeBuffer(bytes: idx, length: idx.count * 2, options: .storageModeShared) else { return nil }
            lodIndices.append((ib, idx.count, v))
        }
        guard let pl = GrassField.pipeline(device, library, "leaf_vs", "blade_fs") else { return nil }
        pLeaf = pl
        var idx: [UInt16] = []
        for b in 0..<UInt16(GrassField.blockBlades) { idx += [b * 4, b * 4 + 1, b * 4 + 2, b * 4 + 1, b * 4 + 3, b * 4 + 2] }
        leafIndices = device.makeBuffer(bytes: idx, length: idx.count * 2, options: .storageModeShared)
        collectBodies()
        plants = PlantField(device: device, library: library, city: city)
    }

    /// The city's clipped hedges, round bushes and pot plants: everything it builds of leaves (`CityMat.lawn`; the ground
    /// has its own), but not crowns over head height, which are the trees'.
    private func collectBodies() {
        for b in city.boxes where b.mat == .lawn && b.flags & CityBox.hidden == 0 {
            guard b.shape == .box || b.shape == .dome || b.shape == .cylinder else { continue }
            let e = (b.max - b.min) * 0.5, c = b.center
            guard e.y > 0.03, Swift.max(e.x, e.z) > 0.09, Swift.max(e.x, e.y, e.z) < 12 else { continue }
            if e.x > 0.75, e.z > 0.75, b.min.y - city.heightAt(c.x, c.z) > 1.9, b.min.y - city.heightAt(c.x, c.z) < 5 { continue }
            let dome = b.shape == .dome
            let half = dome ? float3(e.x, e.y * 2, e.z) : e
            let area = dome ? 2 * .pi * pow((pow(half.x * half.y, 1.6) + pow(half.x * half.z, 1.6) + pow(half.y * half.z, 1.6)) / 3, 1 / 1.6)
                : 4 * (e.x * e.y * 2 + e.z * e.y * 2 + e.x * e.z)
            let seed = PlaceHash.unit(c.x, c.z, 401)
            let blooms: Float = dome && e.x > 0.2 && PlaceHash.unit(c.x, c.z, 402) < 0.22 ? 0.05 + 0.07 * PlaceHash.unit(c.x, c.z, 403) : 0
            let i = Int32(bodies.count)
            bodies.append(BodyGPU(middle: float4(c.x, dome ? b.min.y : c.y, c.z, dome ? 1 : 0), half: float4(half, Float(b.tint)),
                                  look: float4(seed, blooms, b.flags & CityBox.interior != 0 ? 0.35 : 0.9, area)))
            bodyCells[cellKey(c.x, c.z), default: []].append(i)
        }
        if !bodies.isEmpty {
            bodyBuffer = device.makeBuffer(bytes: bodies, length: bodies.count * MemoryLayout<BodyGPU>.stride, options: .storageModeShared)
        }
        print("grass: \(bodies.count) hedges, bushes and pot plants to leaf")
    }

    private func cellKey(_ x: Float, _ z: Float) -> Int64 {
        Int64((x / GrassField.bodyCell).rounded(.down)) << 32 | Int64(UInt32(bitPattern: Int32((z / GrassField.bodyCell).rounded(.down))))
    }

    /// Where in a mask's byte a quarter of its metre is.
    @inline(__always) static func bit(_ i: Int, _ j: Int) -> UInt8 { UInt8((j * 2 + i) * 2) }

    static func pipeline(_ device: MTLDevice, _ lib: MTLLibrary, _ vs: String, _ fs: String?) -> MTLRenderPipelineState? {
        let d = MTLRenderPipelineDescriptor()
        guard let v = lib.makeFunction(name: vs) else {
            print("grass: no shader \(vs)")
            return nil
        }
        d.vertexFunction = v
        if let fs {
            d.fragmentFunction = lib.makeFunction(name: fs)
            d.colorAttachments[0].pixelFormat = .rgba16Float
        }
        d.depthAttachmentPixelFormat = .depth32Float
        do { return try device.makeRenderPipelineState(descriptor: d) } catch {
            print("grass pipeline \(vs) failed: \(error)")
            return nil
        }
    }

    var resources: [MTLResource?] { [mask, field] + lodIndices.map { $0.buffer } }

    // MARK: what grows where

    /// What the ground is like for plants, a cell two metres, from the cover map, what is built and the trees: see `field`.
    static func buildField(city: CityModel, mask: [UInt8], built: [Bool]) -> [UInt8] {
        let n = city.coverSize, m = n / 2
        let paved: Set<UInt8> = [GroundType.asphalt.rawValue, GroundType.sidewalk.rawValue, GroundType.plaza.rawValue, GroundType.parking.rawValue,
                                 GroundType.runway.rawValue, GroundType.flagstone.rawValue]
        let isPaved = (0..<256).map { paved.contains(UInt8($0)) }
        var stand = [Float](repeating: 0, count: m * m)
        var urban = [Float](repeating: 0, count: m * m)
        stand.withUnsafeMutableBufferPointer { sb in
            urban.withUnsafeMutableBufferPointer { ub in
                let s = sb.baseAddress!, u = ub.baseAddress!
                DispatchQueue.concurrentPerform(iterations: m) { j in
                    for i in 0..<m {
                        var a: Float = 0, b: Float = 0
                        for dj in 0..<2 {
                            for di in 0..<2 {
                                let k = (j * 2 + dj) * n + i * 2 + di
                                if mask[k] > 0 { a += 0.25 }
                                if built[k] || isPaved[Int(city.cover[k])] { b += 0.25 }
                            }
                        }
                        s[j * m + i] = a
                        u[j * m + i] = b
                    }
                }
            }
        }
        // How much of the town is near: the paved and the built, spread twenty metres.
        blur(&urban, m, 9)
        blur(&urban, m, 9)
        // Leaves lie under the trees.
        var litter = [Float](repeating: 0, count: m * m)
        for t in city.trees {
            let s = TreeSpecies(rawValue: t.kind) ?? .liveOak
            let strength: Float
            switch s {
            case .liveOak: strength = 1
            case .pecan, .cypress: strength = 0.95
            case .cedarElm, .juniper: strength = 0.85
            case .crepeMyrtle: strength = 0.5
            case .palm, .bush: strength = 0.15
            }
            let r = CityModel.treeRadius(t) * 1.1
            let cx = (t.position.x - city.coverOrigin.x) * 0.5 - 0.5, cz = (t.position.z - city.coverOrigin.y) * 0.5 - 0.5, cr = r * 0.5
            let i0 = Swift.max(0, Int(cx - cr)), i1 = Swift.min(m - 1, Int(cx + cr) + 1)
            let j0 = Swift.max(0, Int(cz - cr)), j1 = Swift.min(m - 1, Int(cz + cr) + 1)
            guard i0 <= i1, j0 <= j1 else { continue }
            for j in j0...j1 {
                for i in i0...i1 {
                    let d2 = ((Float(i) - cx) * (Float(i) - cx) + (Float(j) - cz) * (Float(j) - cz)) / Swift.max(cr * cr, 0.3)
                    if d2 >= 1 { continue }
                    let k = j * m + i
                    litter[k] = Swift.max(litter[k], strength * (1 - d2).squareRoot())
                }
            }
        }
        var out = [UInt8](repeating: 0, count: m * m * 4)
        out.withUnsafeMutableBufferPointer { buf in
            let p = buf.baseAddress!
            DispatchQueue.concurrentPerform(iterations: m) { j in
                for i in 0..<m {
                    let k = j * m + i
                    var lies = litter[k]
                    let x = city.coverOrigin.x + Float(i) * 2 + 1, z = city.coverOrigin.y + Float(j) * 2 + 1
                    let wild = 1 - smoothstep(0.015, 0.16, urban[k])
                    // Bluebonnets and the rest come up in drifts, out in the open, away from the mower.
                    // Signed about a half: bluebonnets (and paintbrush) above it, warm ones (Indian blanket, daisies) below.
                    var flowers: Float = 0
                    if stand[k] > 0 && wild > 0.2 && city.cover[(j * 2) * n + i * 2] != GroundType.turf.rawValue {
                        let big = Noise.fbm(x / 58, z / 58, octaves: 3, seed: 909), small = Noise.fbm(x / 11, z / 11, octaves: 2, seed: 911)
                        flowers = smoothstep(0.02, 0.30, big + small * 0.35) * smoothstep(0.2, 0.7, wild) * (1 - smoothstep(0.1, 0.6, litter[k]))
                        let kind = Noise.fbm(x / 130, z / 130, octaves: 2, seed: 917) + 0.08
                        flowers *= smoothstep(0, 0.06, abs(kind)) * (kind > 0 ? 1 : -0.8)
                    }
                    // The cedar brakes' floor is needles and leaves everywhere, deeper in the hollows.
                    if city.cover[(j * 2) * n + i * 2] == GroundType.forest.rawValue {
                        lies = Swift.max(lies, 0.42 + 0.35 * Noise.fbm(x / 6, z / 6, octaves: 2, seed: 921))
                    }
                    p[k * 4] = UInt8(stand[k] * 255)
                    p[k * 4 + 1] = UInt8(wild * 255)
                    p[k * 4 + 2] = UInt8(127.5 + flowers * 127)
                    p[k * 4 + 3] = UInt8(simd_clamp(lies, 0, 1) * 255)
                }
            }
        }
        return out
    }

    /// A box blur of a square of floats, `r` cells each way.
    private static func blur(_ a: inout [Float], _ m: Int, _ r: Int) {
        for pass in 0..<2 {
            let src = a
            let step = pass == 0 ? 1 : m, line = pass == 0 ? m : 1
            let w = 1 / Float(r * 2 + 1)
            a.withUnsafeMutableBufferPointer { buf in
                let p = buf.baseAddress!
                src.withUnsafeBufferPointer { s in
                    DispatchQueue.concurrentPerform(iterations: m) { j in
                        let base = j * line
                        var sum: Float = 0
                        for i in -r...r { sum += s[base + Swift.min(Swift.max(i, 0), m - 1) * step] }
                        for i in 0..<m {
                            p[base + i * step] = sum * w
                            sum += s[base + Swift.min(i + r + 1, m - 1) * step] - s[base + Swift.max(i - r, 0) * step]
                        }
                    }
                }
            }
        }
    }

    /// Takes in what was worked out off the render thread.
    func upload(mask m: [UInt8], field f: [UInt8], weeds: [Int32: [float3]]) {
        plants?.take(field: f, weeds: weeds)
        let n = city.coverSize
        let md = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: n, height: n, mipmapped: false)
        md.usage = .shaderRead
        md.storageMode = .shared
        let fd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: n / 2, height: n / 2, mipmapped: false)
        fd.usage = .shaderRead
        fd.storageMode = .shared
        guard let mt = device.makeTexture(descriptor: md), let ft = device.makeTexture(descriptor: fd) else { return }
        m.withUnsafeBytes { mt.replace(region: MTLRegionMake2D(0, 0, n, n), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: n) }
        f.withUnsafeBytes { ft.replace(region: MTLRegionMake2D(0, 0, n / 2, n / 2), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: n * 2) }
        mask = mt
        field = ft
        let t = tilesPerSide, cells = Int(GrassField.tile)
        tileGrows = [UInt8](repeating: 0, count: t * t)
        for j in 0..<n {
            for i in 0..<n where m[j * n + i] > 0 { tileGrows[(j / cells) * t + i / cells] = 1 }
        }
    }

    // MARK: per frame

    /// Blades a square metre close up on each step, and how much wider each is so that they cover the same.
    private static let perStep: [Float] = [0.26, 0.34, 0.45, 0.8, 1]

    func prepare(eye: float3, zoom: Float, time: Float, step: Int, pixel: Float, visible: (float3, Float) -> Bool, upload: ([SIMD2<UInt32>]) -> (MTLBuffer, Int)?) {
        draws.removeAll(keepingCapacity: true)
        blades = 0
        triangles = 0
        guard mask != nil else { return }
        let share = GrassField.perStep[Swift.min(Swift.max(step, 0), 4)]
        let full: Float = 1050 * share, near: Float = 4.2
        let far = GrassField.reachFar
        frame.density = float4(full, near, 1 / share, pixel)
        frame.reach = float4(GrassField.reachNear, far, zoom, 0)
        frame.wind = float4(0.8, 0.6, 1, time)
        let T = GrassField.tile, o = city.coverOrigin
        let i0 = Swift.max(0, Int(((eye.x - far - o.x) / T).rounded(.down))), i1 = Swift.min(tilesPerSide - 1, Int(((eye.x + far - o.x) / T).rounded(.down)))
        let j0 = Swift.max(0, Int(((eye.z - far - o.y) / T).rounded(.down))), j1 = Swift.min(tilesPerSide - 1, Int(((eye.z + far - o.y) / T).rounded(.down)))
        guard i0 <= i1, j0 <= j1 else { return }
        var blocks: [[SIMD2<UInt32>]] = [[], [], [], []]
        for j in j0...j1 {
            for i in i0...i1 where tileGrows[j * tilesPerSide + i] != 0 {
                let c = float2(o.x + (Float(i) + 0.5) * T, o.y + (Float(j) + 0.5) * T)
                let flat = length(c - float2(eye.x, eye.z))
                if flat - 2.9 > far { continue }
                let y = city.heightAt(c.x, c.y)
                let mid = float3(c.x, y + 0.3, c.y)
                let d = Swift.max(0, length(mid - eye) - 3.1)
                if d > far { continue }
                if !visible(mid, 3.6) { continue }
                let seen = d * zoom
                let thin = Swift.min(1, pow(near / Swift.max(seen, 0.01), 1.5))
                let far01 = simd_clamp((seen - 5) / 9, 0, 1), fewer: Float = step < 3 ? 1 - 0.35 * far01 * far01 * (3 - 2 * far01) : 1   // as in `blade_vs`
                let count = Int((full * T * T * thin * fewer / Float(GrassField.blockBlades)).rounded(.up))
                let lod = step >= 3 ? (seen < 1.5 ? 0 : seen < 8 ? 1 : seen < 22 ? 2 : 3) : (seen < 2 ? 1 : seen < 9 ? 2 : 3)
                let id = UInt32(i) | UInt32(j) << 16
                for b in 0..<count { blocks[lod].append(SIMD2(id, UInt32(b))) }
            }
        }
        for (lod, list) in blocks.enumerated() where !list.isEmpty {
            guard let (b, off) = upload(list) else { continue }
            draws.append(Draw(lod: lod, buffer: b, offset: off, count: list.count))
            blades += list.count * GrassField.blockBlades
            triangles += list.count * lodIndices[lod].count / 3
        }
    }

    /// The leaves on the hedges and bushes near the eye, as blocks of 64 the same way.
    func prepareLeaves(eye: float3, zoom: Float, time: Float, step: Int, pixel: Float, visible: (float3, Float) -> Bool, upload: ([SIMD2<UInt32>]) -> (MTLBuffer, Int)?) {
        leafDraw = nil
        guard bodyBuffer != nil else { return }
        let share = GrassField.perStep[Swift.min(Swift.max(step, 0), 4)]
        // The plant under them is solid and painted with leaves of its own, so on the lower steps they stop sooner.
        let full: Float = 2700 * share, near: Float = 3.6, short: Float = step >= 3 ? 1 : 0.5, far = GrassField.leafFar * short
        leafFrame.density = float4(full, near, 1 / share, pixel)
        leafFrame.reach = float4(GrassField.leafNear * short, far, zoom, 4)
        leafFrame.wind = float4(0.8, 0.6, 1, time)
        var blocks: [SIMD2<UInt32>] = []
        let r = Int((far / GrassField.bodyCell).rounded(.up))
        for dz in -r...r {
            for dx in -r...r {
                guard let list = bodyCells[cellKey(eye.x + Float(dx) * GrassField.bodyCell, eye.z + Float(dz) * GrassField.bodyCell)] else { continue }
                for i in list {
                    let b = bodies[Int(i)]
                    let half = float3(b.half.x, b.half.y, b.half.z), mid = float3(b.middle.x, b.middle.y, b.middle.z)
                    let away = simd_max(abs(eye - mid) - half, .zero)
                    let d = length(away)
                    if d > far || !visible(mid, length(half) + 0.1) { continue }
                    let thin = Swift.min(1, pow(near / Swift.max(d * zoom, 0.01), 1.6))
                    let n = Int((full * b.look.w * thin / Float(GrassField.blockBlades)).rounded(.up))
                    for k in 0..<n where blocks.count < 6000 { blocks.append(SIMD2(UInt32(i), UInt32(k))) }
                }
            }
        }
        guard !blocks.isEmpty, let (b, o) = upload(blocks) else { return }
        leafDraw = (b, o, blocks.count)
        triangles += blocks.count * GrassField.blockBlades * 2
    }

    /// The field, for the ground's shader (texture 14), before the ground is drawn.
    func bindField(_ enc: MTLRenderCommandEncoder) {
        enc.setFragmentTexture(field ?? noField, index: 14)
    }

    /// The scene pass: frame uniforms at buffer 1, sky at texture 3 and shadow map at texture 4 are bound for fragments.
    func encode(_ enc: MTLRenderCommandEncoder, cityUniforms: MTLBuffer, heights: MTLTexture, cover: MTLTexture, sky: MTLTexture?, shadowMap: MTLTexture?) {
        guard let sky, let shadowMap else { return }
        if let l = leafDraw, let bodyBuffer {
            enc.setRenderPipelineState(pLeaf)
            enc.setCullMode(.none)
            enc.setVertexTexture(sky, index: 3)
            enc.setVertexTexture(shadowMap, index: 4)
            enc.setVertexBytes(&leafFrame, length: MemoryLayout<FrameGPU>.stride, index: 5)
            enc.setVertexBuffer(l.buffer, offset: l.offset, index: 4)
            enc.setVertexBuffer(bodyBuffer, offset: 0, index: 6)
            enc.drawIndexedPrimitives(type: .triangle, indexCount: GrassField.blockBlades * 6, indexType: .uint16, indexBuffer: leafIndices, indexBufferOffset: 0,
                                      instanceCount: l.count)
        }
        guard let mask, let field else { return }
        enc.setVertexBuffer(cityUniforms, offset: 0, index: 3)
        enc.setVertexTexture(heights, index: 0)
        enc.setVertexTexture(sky, index: 3)
        enc.setVertexTexture(shadowMap, index: 4)
        enc.setVertexTexture(cover, index: 6)
        enc.setVertexBytes(&frame, length: MemoryLayout<FrameGPU>.stride, index: 5)
        plants?.encode(enc)
        enc.setRenderPipelineState(pBlade)
        enc.setCullMode(.none)
        enc.setVertexTexture(mask, index: 8)
        enc.setVertexTexture(field, index: 14)
        for d in draws {
            let l = lodIndices[d.lod]
            var f = frame
            f.reach.w = Float(l.verts)
            enc.setVertexBytes(&f, length: MemoryLayout<FrameGPU>.stride, index: 5)
            enc.setVertexBuffer(d.buffer, offset: d.offset, index: 4)
            enc.drawIndexedPrimitives(type: .triangle, indexCount: l.count, indexType: .uint16, indexBuffer: l.buffer, indexBufferOffset: 0, instanceCount: d.count)
        }
    }
}
