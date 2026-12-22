import CoreGraphics
import Foundation
import ImageIO
import Metal
import simd

/// What of the effects there is to draw in a frame (`Effects.build`, and the presenter's own flashes and jets).
struct EffectFrame {
    /// Smoke, dust, fire: sorted and drawn at half size, softly.
    var soft: [EffectSprite] = []
    /// Sparks, tracers, flashes, jets: light alone.
    var sharp: [EffectSprite] = []
    /// Solid bits by their shape (`EffectsRenderer.Shape`).
    var chips: [[EffectChip]] = Array(repeating: [], count: EffectsRenderer.Shape.allCases.count)
    var marks: [EffectMark] = []

    mutating func removeAll() {
        soft.removeAll(keepingCapacity: true)
        sharp.removeAll(keepingCapacity: true)
        for k in chips.indices { chips[k].removeAll(keepingCapacity: true) }
        marks.removeAll(keepingCapacity: true)
    }
}

/// Draws the effects (`Shaders/Gfx/Effects.msl`): the marks and the solid bits with the scene, the smoke and fire in a pass
/// of their own at half size that reads the scene's depth, then the sparks and flashes over them.
final class EffectsRenderer {
    enum Shape: Int, CaseIterable { case rubbleA, rubbleB, rubbleC, splinter, shard, casing, scrap }

    private let device: MTLDevice
    private var pSoft, pApply, pSharp, pChip, pMark: MTLRenderPipelineState?
    private var books: [MTLTexture] = []
    private var shapeBuffer: MTLBuffer?
    private var shapeRange: [(start: Int, count: Int)] = []

    init(device: MTLDevice, library lib: MTLLibrary) {
        self.device = device
        func make(_ vs: String, _ fs: String, formats: [MTLPixelFormat], depth: Bool, blend: Bool) -> MTLRenderPipelineState? {
            guard let v = lib.makeFunction(name: vs), let f = lib.makeFunction(name: fs) else {
                print("Effects shader missing: \(vs) or \(fs)")
                return nil
            }
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = v
            d.fragmentFunction = f
            for (i, format) in formats.enumerated() {
                let a = d.colorAttachments[i]!
                a.pixelFormat = format
                guard blend else { continue }
                a.isBlendingEnabled = true
                a.sourceRGBBlendFactor = .one
                a.sourceAlphaBlendFactor = .one
                a.destinationRGBBlendFactor = .oneMinusSourceAlpha
                a.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            if depth { d.depthAttachmentPixelFormat = .depth32Float }
            do { return try device.makeRenderPipelineState(descriptor: d) } catch {
                print("Effects pipeline \(vs)/\(fs) failed: \(error)")
                return nil
            }
        }
        pSoft = make("fx_soft_vs", "fx_soft_fs", formats: [.rgba16Float, .r8Unorm], depth: false, blend: true)
        pApply = make("fullscreen_vs", "fx_apply_fs", formats: [.rgba16Float], depth: true, blend: true)
        pSharp = make("fx_sharp_vs", "fx_sharp_fs", formats: [.rgba16Float], depth: true, blend: true)
        pChip = make("fx_chip_vs", "fx_chip_fs", formats: [.rgba16Float], depth: true, blend: false)
        pMark = make("fx_mark_vs", "fx_mark_fs", formats: [.rgba16Float], depth: true, blend: true)
        makeShapes()
        loadBooks()
    }

    // MARK: the picture books

    /// The books (`Tools/gfx/fx_pack.py`), each two pictures: lit from the right, above, behind and how thick; from the
    /// left, below, before and how hot. The flame's is one: how hot, how thick its soot.
    private func loadBooks() {
        let dir = AssetPath.root.appendingPathComponent("fx")
        var made = [MTLTexture?](repeating: nil, count: 5)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: 5) { k in
            let t: MTLTexture?
            switch k {
            case 0: t = book(dir, "fireball_a", alpha: "fireball_c", channel: 0)
            case 1: t = book(dir, "fireball_b", alpha: "fireball_c", channel: 1)
            case 2: t = book(dir, "puff_a", alpha: "puff_c", channel: 0)
            case 3: t = book(dir, "puff_b", alpha: "puff_c", channel: 1)
            default: t = book(dir, "flame", alpha: nil, channel: 0)
            }
            lock.lock()
            made[k] = t
            lock.unlock()
        }
        let clear = TextureLibrary.solid(device, [0, 0, 0, 0], "no effects book")
        books = made.map { $0 ?? clear }
    }

    private func pixels(_ url: URL) -> (w: Int, h: Int, bytes: [UInt8])? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            print("effects book missing: \(url.lastPathComponent)")
            return nil
        }
        let w = image.width, h = image.height
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        // (In the picture's own colour space: the numbers as they are.)
        let space = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        let ok = bytes.withUnsafeMutableBytes { p -> Bool in
            guard let c = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            c.setBlendMode(.copy)
            c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return ok ? (w, h, bytes) : nil
    }

    /// `name`'s red, green and blue with a channel of another picture as its alpha, and its smaller copies.
    private func book(_ dir: URL, _ name: String, alpha: String?, channel: Int) -> MTLTexture? {
        guard var a = pixels(dir.appendingPathComponent(name + ".jpg")) else { return nil }
        if let alpha {
            guard let b = pixels(dir.appendingPathComponent(alpha + ".jpg")), b.w == a.w, b.h == a.h else { return nil }
            for i in stride(from: 0, to: a.bytes.count, by: 4) { a.bytes[i + 3] = b.bytes[i + channel] }
        }
        let levels = 4
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: a.w, height: a.h, mipmapped: true)
        d.mipmapLevelCount = levels
        d.usage = .shaderRead
        guard let t = device.makeTexture(descriptor: d) else { return nil }
        t.label = "effects " + name
        var w = a.w, h = a.h, px = a.bytes
        for level in 0..<levels {
            t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: level, withBytes: px, bytesPerRow: w * 4)
            guard level + 1 < levels else { break }
            let nw = w / 2, nh = h / 2
            var next = [UInt8](repeating: 0, count: nw * nh * 4)
            px.withUnsafeBufferPointer { s in
                next.withUnsafeMutableBufferPointer { o in
                    for y in 0..<nh {
                        for x in 0..<nw {
                            let i = (y * 2 * w + x * 2) * 4, j = (y * nw + x) * 4
                            for c in 0..<4 {
                                o[j + c] = UInt8((Int(s[i + c]) + Int(s[i + 4 + c]) + Int(s[i + w * 4 + c]) + Int(s[i + w * 4 + 4 + c]) + 2) >> 2)
                            }
                        }
                    }
                }
            }
            (w, h, px) = (nw, nh, next)
        }
        return t
    }

    // MARK: the solid bits' shapes

    /// Each a list of triangles, a corner and the way its face looks for each vertex, about a metre across each way.
    private func makeShapes() {
        var out: [Float] = []
        func tri(_ a: float3, _ b: float3, _ c: float3) {
            var n = cross(b - a, c - a)
            let l = length(n)
            n = l > 1e-9 ? n / l : float3(0, 1, 0)
            for p in [a, b, c] { out += [p.x, p.y, p.z, n.x, n.y, n.z] }
        }
        func hull(_ k: UInt64) -> (float3) -> float3 {
            // A lump: each corner of a ball pushed in or out its own way, some of its sides cut flat.
            var rng = SplitMix(77 &+ k &* 911)
            var cuts: [(float3, Float)] = []
            for _ in 0..<7 {
                let d = normalize(float3(rng.range(-1, 1), rng.range(-1, 1), rng.range(-1, 1)) + float3(0.01, 0, 0))
                cuts.append((d, rng.range(0.45, 0.85)))
            }
            return { p in
                var q = p
                for (d, at) in cuts {
                    let over = dot(q, d) - at
                    if over > 0 { q -= d * over }
                }
                return q
            }
        }
        // A ball of twenty faces, each cut in four.
        let t = Float((1 + 5.0.squareRoot()) / 2)
        let v: [float3] = [[-1, t, 0], [1, t, 0], [-1, -t, 0], [1, -t, 0], [0, -1, t], [0, 1, t], [0, -1, -t], [0, 1, -t], [t, 0, -1], [t, 0, 1], [-t, 0, -1], [-t, 0, 1]]
            .map { normalize($0) }
        let faces = [[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11], [1, 5, 9], [5, 11, 4], [11, 10, 2], [10, 7, 6], [7, 1, 8],
                     [3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9], [4, 9, 5], [2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1]]
        func begin() -> Int { out.count / 6 }
        func end(_ start: Int) { shapeRange.append((start, out.count / 6 - start)) }
        for k in 0..<3 {
            let s = begin(), lump = hull(UInt64(k))
            for f in faces {
                let a = v[f[0]], b = v[f[1]], c = v[f[2]]
                let ab = normalize(a + b), bc = normalize(b + c), ca = normalize(c + a)
                for (x, y, z) in [(a, ab, ca), (ab, b, bc), (ca, bc, c), (ab, bc, ca)] { tri(lump(x), lump(y), lump(z)) }
            }
            end(s)
        }
        /// A prism about y from outline points, narrowed at its top.
        func prism(_ pts: [float2], top: Float, lean: float2 = .zero) {
            let n = pts.count
            for i in 0..<n {
                let a = pts[i], b = pts[(i + 1) % n]
                let a0 = float3(a.x, -1, a.y), b0 = float3(b.x, -1, b.y)
                let a1 = float3(a.x * top + lean.x, 1, a.y * top + lean.y), b1 = float3(b.x * top + lean.x, 1, b.y * top + lean.y)
                tri(a0, a1, b1)
                tri(a0, b1, b0)
                tri(float3(0, -1, 0), a0, b0)
                tri(float3(lean.x, 1, lean.y), b1, a1)
            }
        }
        // A splinter: long, thin, broken to a point; a shard of glass: flat with sharp corners; a case: a tube; scrap: a
        // bent plate.
        var s = begin()
        prism([[1, 0.6], [-0.7, 1], [-1, -0.5], [0.4, -1]], top: 0.18, lean: [0.3, 0.2])
        end(s)
        s = begin()
        prism([[1, 0.1], [-0.2, 0.9], [-0.9, -0.2], [0.1, -1]], top: 0.96)
        end(s)
        s = begin()
        prism((0..<8).map { float2(cos(Float($0) / 8 * 2 * .pi), sin(Float($0) / 8 * 2 * .pi)) }, top: 0.86)
        end(s)
        s = begin()
        do {
            let p: [float3] = [[-1, 0.0, -0.8], [0.1, 0.35, -1], [1, -0.2, -0.5], [0.9, -0.35, 0.7], [0.0, 0.3, 1], [-0.8, 0.1, 0.6]]
            let down = float3(0, -0.12, 0)
            for i in 1..<(p.count - 1) {
                tri(p[0], p[i + 1], p[i])
                tri(p[0] + down, p[i] + down, p[i + 1] + down)
            }
            for i in 0..<p.count {
                let a = p[i], b = p[(i + 1) % p.count]
                tri(a, b, b + down)
                tri(a, b + down, a + down)
            }
        }
        end(s)
        shapeBuffer = device.makeBuffer(bytes: out, length: out.count * 4, options: .storageModeShared)
    }

    // MARK: drawing

    /// With the scene, before anything soft: the marks on surfaces and the solid bits. The encoder has the frame's uniforms,
    /// sky and shadows bound for its fragments. True if it drew anything.
    func encodeSolid(_ enc: MTLRenderCommandEncoder, _ frames: [EffectFrame], noise: MTLTexture?, sky: MTLTexture, shadow: MTLTexture,
                     read: MTLDepthStencilState, write: MTLDepthStencilState, upload: (UnsafeRawBufferPointer) -> (MTLBuffer, Int)) {
        let marks = frames.flatMap { $0.marks }
        if !marks.isEmpty, let p = pMark, let noise {
            enc.setRenderPipelineState(p)
            enc.setDepthStencilState(read)
            enc.setCullMode(.none)
            enc.setVertexTexture(sky, index: 3)
            enc.setVertexTexture(shadow, index: 4)
            enc.setFragmentTexture(noise, index: 6)
            let (b, o) = marks.withUnsafeBytes { upload($0) }
            enc.setVertexBuffer(b, offset: o, index: 2)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: marks.count)
        }
        guard let p = pChip, let shapes = shapeBuffer else { return }
        var first = true
        for (k, range) in shapeRange.enumerated() {
            let chips = frames.flatMap { $0.chips[k] }
            guard !chips.isEmpty else { continue }
            if first {
                enc.setRenderPipelineState(p)
                enc.setDepthStencilState(write)
                enc.setCullMode(.none)
                enc.setVertexTexture(sky, index: 3)
                enc.setVertexTexture(shadow, index: 4)
                enc.setVertexBuffer(shapes, offset: 0, index: 0)
                first = false
            }
            let (b, o) = chips.withUnsafeBytes { upload($0) }
            enc.setVertexBuffer(b, offset: o, index: 2)
            enc.drawPrimitives(type: .triangle, vertexStart: range.start, vertexCount: range.count, instanceCount: chips.count)
        }
    }

    /// The smoke, dust and fire in view, farthest first; nothing if there is none.
    func sorted(_ frames: [EffectFrame], eye: float3, seen: (float3, Float) -> Bool) -> [EffectSprite] {
        guard pSoft != nil, pApply != nil, frames.contains(where: { !$0.soft.isEmpty }) else { return [] }
        var list: [(Float, EffectSprite)] = []
        for f in frames {
            for s in f.soft where abs(s.color.w) > 0.004 || s.look.z > 0.01 {
                let at = float3(s.pos.x, s.pos.y, s.pos.z)
                guard seen(at, s.pos.w * 2.3) else { continue }
                list.append((length_squared(at - eye), s))
            }
        }
        list.sort { $0.0 > $1.0 }
        return list.map { $0.1 }
    }

    /// Into the half-size pictures: their colour, and how much of each pixel they hide.
    func encodeSoft(_ cb: MTLCommandBuffer, _ list: [EffectSprite], uniforms: inout FrameUniforms, color: MTLTexture, cover: MTLTexture,
                    depth: MTLTexture, noise: MTLTexture, sky: MTLTexture, shadow: MTLTexture,
                    upload: (UnsafeRawBufferPointer) -> (MTLBuffer, Int)) {
        guard let p = pSoft else { return }
        let rp = MTLRenderPassDescriptor()
        for (i, t) in [color, cover].enumerated() {
            rp.colorAttachments[i].texture = t
            rp.colorAttachments[i].loadAction = .clear
            rp.colorAttachments[i].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            rp.colorAttachments[i].storeAction = .store
        }
        guard let e = cb.makeRenderCommandEncoder(descriptor: rp) else { return }
        e.label = "effects"
        e.setRenderPipelineState(p)
        e.setCullMode(.none)
        e.setVertexBytes(&uniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)
        e.setFragmentBytes(&uniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)
        let (b, o) = list.withUnsafeBytes { upload($0) }
        e.setVertexBuffer(b, offset: o, index: 2)
        e.setVertexTexture(sky, index: 3)
        e.setVertexTexture(shadow, index: 4)
        e.setFragmentTexture(depth, index: 5)
        e.setFragmentTexture(noise, index: 6)
        for (i, t) in books.enumerated() { e.setFragmentTexture(t, index: 10 + i) }
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: list.count)
        e.endEncoding()
    }

    /// That laid over the scene.
    func apply(_ enc: MTLRenderCommandEncoder, _ soft: MTLTexture, always: MTLDepthStencilState) {
        guard let p = pApply else { return }
        enc.setRenderPipelineState(p)
        enc.setDepthStencilState(always)
        enc.setCullMode(.none)
        enc.setFragmentTexture(soft, index: 0)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    }

    /// Sparks, tracers, flashes and jets. `pixel` is how wide a pixel is a metre from the eye.
    func encodeSharp(_ enc: MTLRenderCommandEncoder, _ lists: [[EffectSprite]], pixel: Float, noise: MTLTexture?, read: MTLDepthStencilState,
                     upload: (UnsafeRawBufferPointer) -> (MTLBuffer, Int)) {
        let list = lists.flatMap { $0 }
        guard !list.isEmpty, let p = pSharp, let noise else { return }
        enc.setRenderPipelineState(p)
        enc.setDepthStencilState(read)
        enc.setCullMode(.none)
        let (b, o) = list.withUnsafeBytes { upload($0) }
        enc.setVertexBuffer(b, offset: o, index: 2)
        var view = float4(pixel, 0, 0, 0)
        enc.setVertexBytes(&view, length: 16, index: 3)
        enc.setFragmentTexture(noise, index: 6)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: list.count)
    }
}
