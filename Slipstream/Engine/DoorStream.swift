import CoreGraphics
import Foundation
import ImageIO
import Metal
import simd

// Draws the city's doors (Game/Doors.swift) with Shaders/Gfx/Doors.msl: each style's model once, its instances' places,
// colours, signs and the angles their leaves stand at read each frame. Three models of each: every screw within a dozen
// metres, plain mouldings as far as they can be made out, a few blocks past that. The same leaves and the same holes in
// them at every distance and on every graphics step: a door hides what is behind it as well from afar as from near.

/// `DoorInstance` in Doors.msl.
struct DoorInstanceGPU {
    var place: SIMD4<Float>     // origin; which way it faces
    var pose: SIMD4<Float>      // leaves' angles; which are gone (1 A, 2 B); its own noise
    var look: SIMD4<UInt32>     // leaf colour and metal; trim colour, wear and paint; signs and lamps; number
    var fall = SIMD4<Float>(0, 0, 0, 0)  // how far over each leaf has come that is off its hinges
}

/// `DoorStyleGPU` in Doors.msl.
struct DoorStyleGPU {
    var hang: SIMD4<Float>      // the posts: how far out, how deep; where the leaves meet; inside
    var lampA: SIMD4<Float>
    var lampB: SIMD4<Float>
}

final class DoorStream {
    private struct Lod {
        let solid: Range<Int>
        let glass: Range<Int>
        let base: Int
    }
    private struct Model {
        let lods: [Lod]
        var gpu: DoorStyleGPU
    }
    private struct Batch {
        let style: Int
        let lod: Int
        let buffer: MTLBuffer
        let offset: Int
        let count: Int
    }

    let city: CityModel
    let field: DoorField
    private let vb: MTLBuffer
    private let ib: MTLBuffer
    private var models: [Model] = []
    private let detail: MTLTexture
    private let slopes: MTLTexture
    private let signs: MTLTexture
    private let pOpaque: MTLRenderPipelineState
    private let pShadow: MTLRenderPipelineState
    private let pGlass: MTLRenderPipelineState
    private var draws: [Batch] = []
    private var shadows: [Batch] = []
    private(set) var drawCalls = 0
    private(set) var triangles = 0
    private(set) var shown = 0

    /// How far off (as it looks with the ordinary lens) the full model, the plain one and the blocks are drawn.
    static let near: Float = 12, far: Float = 42
    /// For pictures: every door standing open, or every one kicked in (a leaf down, or both).
    static let ajar = ProcessInfo.processInfo.environment["SLIPSTREAM_DOORS_OPEN"] != nil
    static let kicked = ProcessInfo.processInfo.environment["SLIPSTREAM_DOORS_DOWN"] != nil
    static let off = ProcessInfo.processInfo.environment["SLIPSTREAM_NO_DOORS"] != nil

    init?(device: MTLDevice, queue: MTLCommandQueue, library: MTLLibrary, city: CityModel) {
        guard !DoorStream.off, let field = city.doors, !field.doors.isEmpty else { return nil }
        self.city = city
        self.field = field
        let dir = AssetPath.root.appendingPathComponent("models/doors")
        guard let raw = try? Data(contentsOf: dir.appendingPathComponent("doors.bin")),
              let text = try? Data(contentsOf: dir.appendingPathComponent("doors.json")),
              let json = (try? JSONSerialization.jsonObject(with: text)) as? [String: Any],
              let list = json["styles"] as? [[String: Any]], list.count == DoorStyle.allCases.count,
              let vertices = json["vertices"] as? Int, let indices = json["indices"] as? Int, raw.count == vertices * 28 + indices * 4,
              let vb = raw.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: vertices * 28, options: .storageModeShared) }),
              let ib = raw.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress! + vertices * 28, length: indices * 4, options: .storageModeShared) }) else {
            print("doors: models missing")
            return nil
        }
        self.vb = vb
        self.ib = ib
        for s in list {
            func num(_ k: String) -> Float { ((s[k] as? NSNumber)?.floatValue) ?? 0 }
            func lod(_ k: String) -> Lod? {
                guard let l = s[k] as? [String: Any], let a = l["solid"] as? [Int], let g = l["glass"] as? [Int], let b = l["baseVertex"] as? Int else { return nil }
                return Lod(solid: a[0]..<(a[0] + a[1]), glass: g[0]..<(g[0] + g[1]), base: b)
            }
            guard let a = lod("near"), let b = lod("far"), let c = lod("block") else { return nil }
            let lamps = (s["lamps"] as? [[Double]] ?? []).map { SIMD4<Float>(Float($0[0]), Float($0[1]), Float($0[2]), Float($0[3])) }
            models.append(Model(lods: [a, b, c], gpu: DoorStyleGPU(hang: SIMD4(num("hx"), num("hz"), -num("hx") + num("widthA"), num("inner")),
                                                                  lampA: lamps.first ?? .zero, lampB: lamps.count > 1 ? lamps[1] : .zero)))
        }
        let art = AssetPath.root.appendingPathComponent("textures/doors")
        guard let d = DoorStream.texture(art.appendingPathComponent("detail.png"), device, queue, srgb: false),
              let n = DoorStream.texture(art.appendingPathComponent("normal.png"), device, queue, srgb: false),
              let g = DoorStream.texture(art.appendingPathComponent("signs.png"), device, queue, srgb: true) else {
            print("doors: textures missing")
            return nil
        }
        detail = d
        slopes = n
        signs = g
        func make(_ vs: String, _ fs: String?, blend: Bool) -> MTLRenderPipelineState? {
            let d = MTLRenderPipelineDescriptor()
            guard let v = library.makeFunction(name: vs) else { return nil }
            d.vertexFunction = v
            if let fs {
                guard let f = library.makeFunction(name: fs) else { return nil }
                d.fragmentFunction = f
                let a = d.colorAttachments[0]!
                a.pixelFormat = .rgba16Float
                if blend {
                    a.isBlendingEnabled = true
                    a.sourceRGBBlendFactor = .one
                    a.sourceAlphaBlendFactor = .one
                    a.destinationRGBBlendFactor = .oneMinusSourceAlpha
                    a.destinationAlphaBlendFactor = .oneMinusSourceAlpha
                }
            }
            d.depthAttachmentPixelFormat = .depth32Float
            do { return try device.makeRenderPipelineState(descriptor: d) } catch {
                print("door pipeline \(vs)/\(fs ?? "-") failed: \(error)")
                return nil
            }
        }
        guard let a = make("door_vs", "door_fs", blend: false), let b = make("door_shadow_vs", nil, blend: false), let c = make("door_vs", "door_glass_fs", blend: true) else { return nil }
        pOpaque = a
        pShadow = b
        pGlass = c
    }

    /// A picture's bytes just as they are (four channels, not multiplied by the last), with mips.
    private static func texture(_ url: URL, _ device: MTLDevice, _ queue: MTLCommandQueue, srgb: Bool) -> MTLTexture? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil), let cg = CGImageSourceCreateImageAtIndex(src, 0, nil),
              cg.bitsPerPixel == 32, let data = cg.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { return nil }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: srgb ? .rgba8Unorm_srgb : .rgba8Unorm, width: cg.width, height: cg.height, mipmapped: true)
        d.usage = .shaderRead
        d.storageMode = .private
        guard let t = device.makeTexture(descriptor: d), let b = device.makeBuffer(bytes: bytes, length: cg.bytesPerRow * cg.height, options: .storageModeShared),
              let cmd = queue.makeCommandBuffer(), let blit = cmd.makeBlitCommandEncoder() else { return nil }
        blit.copy(from: b, sourceOffset: 0, sourceBytesPerRow: cg.bytesPerRow, sourceBytesPerImage: cg.bytesPerRow * cg.height,
                  sourceSize: MTLSize(width: cg.width, height: cg.height, depth: 1), to: t, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin())
        blit.generateMipmaps(for: t)
        blit.endEncoding()
        cmd.commit()
        cmd.waitUntilCompleted()
        return t
    }

    private static func rgb(_ c: SIMD3<UInt8>) -> UInt32 { UInt32(c.x) | UInt32(c.y) << 8 | UInt32(c.z) << 16 }

    private func instance(_ d: CityDoor, _ stand: DoorPose) -> DoorInstanceGPU {
        let s = d.signs
        let marks = UInt32(s.0 & 31) | UInt32(s.1 & 31) << 5 | UInt32(s.2 & 31) << 10 | UInt32(s.3 & 31) << 15 | UInt32(s.4 & 31) << 20 | (d.lit ? 1 << 25 : 0)
        return DoorInstanceGPU(place: SIMD4(d.origin, Float(d.face.rawValue)), pose: SIMD4(stand.angles.x, stand.angles.y, Float(stand.gone >> 2 & 3), d.seed),
                               look: SIMD4(DoorStream.rgb(d.leaf) | UInt32(d.metal) << 24, DoorStream.rgb(d.trim) | UInt32(d.wear) << 24 | (d.painted ? 1 << 28 : 0), marks, UInt32(d.number)), fall: SIMD4(stand.gone & 1 != 0 ? stand.fall.x : 0, stand.gone & 2 != 0 ? stand.fall.y : 0, 0, 0))
    }

    /// Works out this frame's doors: those of the chunks drawn in full that are in view, and those near enough to throw a
    /// shadow. `upload` puts them where the GPU reads this frame.
    func prepare(eye: float3, viewProj m: float4x4, full: [Int], shadowReach: Float, upload: ([DoorInstanceGPU]) -> (MTLBuffer, Int)?) {
        draws.removeAll(keepingCapacity: true)
        shadows.removeAll(keepingCapacity: true)
        shown = 0
        let r0 = float4(m.columns.0.x, m.columns.1.x, m.columns.2.x, m.columns.3.x)
        let r1 = float4(m.columns.0.y, m.columns.1.y, m.columns.2.y, m.columns.3.y)
        let r2 = float4(m.columns.0.z, m.columns.1.z, m.columns.2.z, m.columns.3.z)
        let r3 = float4(m.columns.0.w, m.columns.1.w, m.columns.2.w, m.columns.3.w)
        let planes = [r3 + r0, r3 - r0, r3 + r1, r3 - r1, r3 - r2].map { p -> float4 in p / Swift.max(length(float3(p.x, p.y, p.z)), 1e-6) }
        // Through a scope everything is so much nearer.
        let lens = Swift.min(1, 1.6 / Swift.max(length(float3(r1.x, r1.y, r1.z)), 0.1))
        let down = city.damage?.current.down
        let poses = DoorStream.ajar ? [:] : field.poses
        var lists = [[DoorInstanceGPU]](repeating: [], count: models.count * 3)
        var cast = [[DoorInstanceGPU]](repeating: [], count: models.count * 3)
        for c in full {
            for k in field.ranges[c] {
                let d = field.doors[k]
                let p = d.origin + float3(0, 1.3, 0)
                let dist = length(p - eye), eff = dist * lens
                let seen = !planes.contains { $0.x * p.x + $0.y * p.y + $0.z * p.z + $0.w < -2.4 }
                let casts = dist < shadowReach
                guard seen || casts else { continue }
                if d.part != 0, let down, down.contains(d.part) { continue }
                var stand = poses[Int32(k)] ?? DoorPose()
                if DoorStream.ajar { stand.angles = d.angles }
                if DoorStream.kicked { stand = DoorPose(angles: simd_abs(d.angles) * SIMD2(0, 0.7), gone: k % 2 == 0 ? 1 : 3, fall: SIMD2(1, 1)) }
                let g = instance(d, stand)
                let lod = eff < DoorStream.near ? 0 : eff < DoorStream.far ? 1 : 2
                if seen {
                    lists[Int(d.style.rawValue) * 3 + lod].append(g)
                    shown += 1
                }
                if casts { cast[Int(d.style.rawValue) * 3 + (dist < 16 ? 1 : 2)].append(g) }
            }
        }
        for (i, l) in lists.enumerated() where !l.isEmpty {
            if let (b, o) = upload(l) { draws.append(Batch(style: i / 3, lod: i % 3, buffer: b, offset: o, count: l.count)) }
        }
        for (i, l) in cast.enumerated() where !l.isEmpty {
            if let (b, o) = upload(l) { shadows.append(Batch(style: i / 3, lod: i % 3, buffer: b, offset: o, count: l.count)) }
        }
    }

    private func draw(_ enc: MTLRenderCommandEncoder, _ b: Batch, glass: Bool) {
        let m = models[b.style], l = m.lods[b.lod], r = glass ? l.glass : l.solid
        guard !r.isEmpty else { return }
        var gpu = m.gpu
        enc.setVertexBytes(&gpu, length: MemoryLayout<DoorStyleGPU>.stride, index: 4)
        enc.setVertexBuffer(b.buffer, offset: b.offset, index: 2)
        enc.drawIndexedPrimitives(type: .triangle, indexCount: r.count, indexType: .uint32, indexBuffer: ib, indexBufferOffset: r.lowerBound * 4,
                                  instanceCount: b.count, baseVertex: l.base, baseInstance: 0)
        drawCalls += 1
        triangles += r.count / 3 * b.count
    }

    /// (The ruins' uniforms, buffer 9, are bound already.)
    func encodeShadow(_ enc: MTLRenderCommandEncoder, cascade: Int, lightVP: float4x4) {
        guard cascade == 0, !shadows.isEmpty else { return }
        var vp = lightVP
        enc.setRenderPipelineState(pShadow)
        enc.setVertexBytes(&vp, length: MemoryLayout<float4x4>.stride, index: 1)
        enc.setVertexBuffer(vb, offset: 0, index: 0)
        for b in shadows { draw(enc, b, glass: false) }
    }

    func encodeScene(_ enc: MTLRenderCommandEncoder) {
        drawCalls = 0
        triangles = 0
        guard !draws.isEmpty else { return }
        enc.setRenderPipelineState(pOpaque)
        enc.setCullMode(.back)
        bind(enc)
        for b in draws { draw(enc, b, glass: false) }
    }

    /// Panes, and the signs, numbers and lamplight on what is behind them, blended over what is drawn.
    func encodeGlass(_ enc: MTLRenderCommandEncoder) {
        guard !draws.isEmpty else { return }
        enc.setRenderPipelineState(pGlass)
        enc.setCullMode(.none)
        bind(enc)
        for b in draws { draw(enc, b, glass: true) }
    }

    private func bind(_ enc: MTLRenderCommandEncoder) {
        enc.setVertexBuffer(vb, offset: 0, index: 0)
        enc.setFragmentTexture(detail, index: 8)
        enc.setFragmentTexture(slopes, index: 9)
        enc.setFragmentTexture(signs, index: 10)
    }
}
