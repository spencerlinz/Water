import Accelerate
import CoreGraphics
import Foundation
import ImageIO
import Metal
import simd

/// The made character: one soldier in the full kit (Tools/blender/build_custom.py), reshaped and recoloured to each
/// player's `CharacterLook`. Builds an outfit for a look in a few milliseconds: the base mesh, every slider's morph
/// targets added in, the parts the look wears, and its skin, eyes, hair and kit colours.
final class CustomKit {
    private struct File: Decodable {
        struct Sub: Decodable {
            let group: String
            let kind: String
            let start: Int
            let count: Int
        }
        struct Level: Decodable {
            let file: String
            let vertices: Int
            let indices: Int
            let submeshes: [Sub]
            let lodFrom: Float
        }
        struct Mat: Decodable {
            let albedo: String?
            let normal: String?
            let arm: String?
            let color: [Float]
            let roughness: Float
            let metallic: Float
            let specular: Float?
            let subsurface: Float?
            let alphaCut: Float
            let twoSided: Bool
            let castsShadow: Bool
        }
        struct Team: Decodable {
            let uniform: String
            let gear: String
        }
        struct Choice: Decodable {
            let id: String
            let name: String
            let albedo: String?
            let mask: String?
            let group: String?
            let mean: Float?
        }
        struct SkinChoice: Decodable {
            let id: String
            let name: String
            let albedo: String
            let mean: [Float]?
        }
        struct Slider: Decodable {
            let id: String
            let name: String
            let section: String
            let neg: Int
            let pos: Int
        }
        struct TargetLevel: Decodable {
            let offset: Int
            let count: Int
        }
        struct Target: Decodable {
            let name: String
            let levels: [TargetLevel]
        }
        let levels: [Level]
        let materials: [String: Mat]
        let teams: [String: Team]
        let skins: [SkinChoice]
        let eyes: [Choice]
        let hair: [Choice]
        let beards: [Choice]
        let hairCards: [Choice]
        let sliders: [Slider]
        let targets: [Target]
        let morphs: String
    }

    struct Slider {
        let id: String
        let name: String
        let section: String
        let neg: Int
        let pos: Int
    }

    private struct Level {
        let base: [Float]          // Vertex, twelve floats each
        let vertexCount: Int
        let skinBuffer: MTLBuffer
        let indexBuffer: MTLBuffer
        let submeshes: [File.Sub]
        let lodFrom: Float
    }

    private let device: MTLDevice
    private let textures: TextureLibrary
    private let file: File
    private let levels: [Level]
    private let morphs: Data
    private let dir: URL
    private let queue: MTLCommandQueue?
    private var masks: [String: MTLTexture] = [:]
    /// How each longer hairstyle swings, by its group.
    private let chains: [String: HairChain]
    private let lock = NSLock()
    /// The sliders by their ids, with what each one moves.
    let sliders: [Slider]
    /// The names of what can be chosen, in custom.json's order.
    let eyeNames: [String]
    let hairNames: [String]
    let beardNames: [String]
    let hairCutNames: [String]
    /// Each painted skin's average colour, linear: what a swatch for it shows.
    let skinMeans: [float3]

    init?(device: MTLDevice, textures: TextureLibrary, head: float3, headJoint: Int) {
        let dir = AssetPath.root.appendingPathComponent("human")
        guard let data = try? Data(contentsOf: dir.appendingPathComponent("custom.json")) else { return nil }
        let file: File
        do {
            file = try JSONDecoder().decode(File.self, from: data)
        } catch {
            print("custom.json failed to decode: \(error)")
            return nil
        }
        guard let morphs = try? Data(contentsOf: dir.appendingPathComponent(file.morphs), options: .alwaysMapped) else {
            print("custom morphs missing")
            return nil
        }
        var levels: [Level] = []
        var chains: [String: HairChain] = [:]
        var back: BackSurface?
        for lv in file.levels {
            guard let bin = try? Data(contentsOf: dir.appendingPathComponent(lv.file)) else { return nil }
            let vBytes = lv.vertices * MemoryLayout<Vertex>.stride, sBytes = lv.vertices * MemoryLayout<SkinVertex>.stride
            guard bin.count == vBytes + sBytes + lv.indices * 4 else {
                print("custom outfit \(lv.file) has the wrong size")
                return nil
            }
            let made: Level? = bin.withUnsafeBytes { raw -> Level? in
                let p = raw.baseAddress!
                var base = Array(UnsafeBufferPointer(start: p.assumingMemoryBound(to: Float.self), count: lv.vertices * 12))
                let indices = UnsafeBufferPointer(start: (p + vBytes + sBytes).assumingMemoryBound(to: UInt32.self), count: lv.indices)
                let skin = UnsafeBufferPointer(start: (p + vBytes).assumingMemoryBound(to: Float.self), count: lv.vertices * 8)
                if back == nil { back = CustomKit.backSurface(base, indices: indices, skin: skin, submeshes: lv.submeshes) }
                for sub in lv.submeshes {
                    guard let style = CustomKit.swingStyles[sub.group] else { continue }
                    let used = Set(indices[sub.start..<(sub.start + sub.count)].map { Int($0) })
                    if let below = style.shortenBelow {
                        CustomKit.shorten(&base, vertices: used, below: head.y + below, keep: style.keep, thin: style.thin, behindX: head.x + style.behind)
                    }
                    let chain = CustomKit.chain(&base, vertices: used, skin: skin, style: style, head: head, headJoint: headJoint)
                    if chains[sub.group] == nil, var chain { chain.back = back; chains[sub.group] = chain }
                }
                guard let sb = device.makeBuffer(bytes: p + vBytes, length: sBytes, options: .storageModeShared),
                      let ib = device.makeBuffer(bytes: p + vBytes + sBytes, length: lv.indices * 4, options: .storageModeShared) else { return nil }
                return Level(base: base, vertexCount: lv.vertices, skinBuffer: sb, indexBuffer: ib, submeshes: lv.submeshes, lodFrom: lv.lodFrom)
            }
            guard let l = made else { return nil }
            levels.append(l)
        }
        self.device = device
        self.textures = textures
        self.chains = chains
        self.file = file
        self.levels = levels
        self.morphs = morphs
        self.dir = dir
        queue = device.makeCommandQueue()
        sliders = file.sliders.map { Slider(id: $0.id, name: $0.name, section: $0.section, neg: $0.neg, pos: $0.pos) }
        eyeNames = file.eyes.map(\.name)
        hairNames = file.hair.map(\.name)
        beardNames = file.beards.map(\.name)
        hairCutNames = file.hairCards.map(\.name)
        skinMeans = file.skins.map { s in s.mean.map { float3($0[0], $0[1], $0[2]) } ?? float3(0.5, 0.3, 0.2) }
    }

    // MARK: building

    /// The look's outfit: the full one first, then the lighter ones with the distance each takes over at.
    func outfits(for look: CharacterLook, id: String) -> [(from: Float, outfit: Outfit)] {
        levels.indices.map { (levels[$0].lodFrom, outfit(for: look, level: $0, id: id)) }
    }

    func outfit(for look: CharacterLook, level: Int, id: String) -> Outfit {
        let lv = levels[level]
        var v = lv.base
        let values = sliderValues(look)
        var scratch: [Float] = []
        morphs.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            for (slider, value) in values {
                let t = value > 0 ? slider.pos : slider.neg
                guard t >= 0, t < file.targets.count, level < file.targets[t].levels.count else { continue }
                let w = abs(value)
                let tl = file.targets[t].levels[level]
                let n = tl.count
                guard n > 0 else { continue }
                let idx = (base + tl.offset).assumingMemoryBound(to: UInt32.self)
                // The moves are stored as half floats: positions, then normals.
                if scratch.count < n * 6 { scratch = [Float](repeating: 0, count: n * 6) }
                scratch.withUnsafeMutableBufferPointer { out in
                    var src = vImage_Buffer(data: UnsafeMutableRawPointer(mutating: base + tl.offset + n * 4), height: 1,
                                            width: vImagePixelCount(n * 6), rowBytes: n * 12)
                    var dst = vImage_Buffer(data: out.baseAddress!, height: 1, width: vImagePixelCount(n * 6), rowBytes: n * 24)
                    vImageConvert_Planar16FtoPlanarF(&src, &dst, 0)
                }
                v.withUnsafeMutableBufferPointer { vb in
                    scratch.withUnsafeBufferPointer { d in
                        for k in 0..<n {
                            let o = Int(idx[k]) * 12
                            let p = k * 3, q = n * 3 + k * 3
                            vb[o] += w * d[p]
                            vb[o + 1] += w * d[p + 1]
                            vb[o + 2] += w * d[p + 2]
                            vb[o + 3] += w * d[q]
                            vb[o + 4] += w * d[q + 1]
                            vb[o + 5] += w * d[q + 2]
                        }
                    }
                }
            }
        }
        // The normals the face's targets turned, unit length again.
        v.withUnsafeMutableBufferPointer { vb in
            for i in 0..<lv.vertexCount {
                let o = i * 12
                let n = float3(vb[o + 3], vb[o + 4], vb[o + 5])
                let len = simd_length(n)
                if len > 1e-6 && abs(len - 1) > 1e-4 {
                    vb[o + 3] = n.x / len; vb[o + 4] = n.y / len; vb[o + 5] = n.z / len
                }
            }
        }
        let vbuf = v.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared)! }
        let outfit = Outfit(id: id, vertexBuffer: vbuf, skinBuffer: lv.skinBuffer, indexBuffer: lv.indexBuffer, parts: parts(lv, look))
        outfit.hairChain = lv.submeshes.first { wears($0.group, look) && chains[$0.group] != nil }.flatMap { chains[$0.group] }
        return outfit
    }

    // MARK: swinging hair

    struct SwingStyle {
        /// Where the chain is held, from the head joint (the skeleton's +x is forward).
        let held: float3
        /// Only hair further back than this from the head joint swings, all of it once `behindFade` metres further: the
        /// strands by the face stay put rather than swing back through the shoulders.
        let behind: Float
        let behindFade: Float
        let springRoot: Float
        let springEnd: Float
        let damping: Float
        let airPush: Float
        /// Hair this far below the head joint and lower is drawn up to `keep` of its length, ends and all.
        var shortenBelow: Float? = nil
        var keep: Float = 1
        /// How much of its thickness front to back the shortened hair keeps.
        var thin: Float = 1
    }

    /// Shortens hair below `below` to `keep` of its length there, ends and all, and to `thin` of its thickness. The hair behind the head is drawn up along
    /// its own middle, so what lay further back down the back stays as far from that middle as it was rather than
    /// bunching; strands in front, by the face, are drawn straight up.
    static func shorten(_ v: inout [Float], vertices: Set<Int>, below: Float, keep: Float, thin: Float, behindX: Float) {
        let step: Float = 0.02
        var sums: [Int: (Float, Float, Float)] = [:]
        for i in vertices {
            let o = i * 12
            guard v[o] < behindX else { continue }
            let b = Int(((below + 0.1 - v[o + 1]) / step).rounded(.down))
            let s = sums[b] ?? (0, 0, 0)
            sums[b] = (s.0 + v[o], s.1 + v[o + 2], s.2 + 1)
        }
        func middle(_ y: Float) -> SIMD2<Float>? {
            let f = (below + 0.1 - y) / step - 0.5
            let b0 = Int(f.rounded(.down))
            func at(_ b: Int) -> SIMD2<Float>? {
                // The nearest band with hair in it.
                for d in 0..<6 {
                    for c in [b - d, b + d] { if let s = sums[c], s.2 > 0 { return SIMD2(s.0 / s.2, s.1 / s.2) } }
                }
                return nil
            }
            guard let m0 = at(b0), let m1 = at(b0 + 1) else { return nil }
            let t = Swift.max(0, Swift.min(1, f - Float(b0)))
            return m0 + (m1 - m0) * t
        }
        var moved: [(Int, Float, SIMD2<Float>?)] = []
        for i in vertices {
            let o = i * 12
            guard v[o + 1] < below else { continue }
            let y = below - (below - v[o + 1]) * keep
            var xz: SIMD2<Float>?
            if v[o] < behindX, let from = middle(v[o + 1]), let to = middle(y) {
                // Its layers drawn closer together front to back, so it lies flatter on the back.
                let squeeze = 1 + (thin - 1) * Swift.min(1, (below - v[o + 1]) / 0.08)
                xz = SIMD2((v[o] - from.x) * squeeze + to.x, v[o + 2] - from.y + to.y)
            }
            moved.append((i, y, xz))
        }
        for (i, y, xz) in moved {
            let o = i * 12
            v[o + 1] = y
            if let xz { v[o] = xz.x; v[o + 2] = xz.y }
        }
    }

    /// The styles that swing: a ponytail freely, long hair (which lies on the back) less. A bob hangs beside the face
    /// and would swing through it, so it stays as styled.
    static let swingStyles: [String: SwingStyle] = [
        "hair_ponytail01": SwingStyle(held: float3(-0.10, 0.11, 0), behind: -0.039, behindFade: 0.031,
                                      springRoot: 0.12, springEnd: 0.012, damping: 0.035, airPush: 0.042),
        "hair_long01": SwingStyle(held: float3(-0.03, 0.08, 0), behind: -0.02, behindFade: 0.04,
                                  springRoot: 0.05, springEnd: 0.006, damping: 0.09, airPush: 0.035,
                                  shortenBelow: -0.10, keep: 0.5, thin: 0.55),
    ]

    /// The back of the body and its kit, which hair lies over: everything the soldier always wears below the head.
    private static func backSurface(_ v: [Float], indices: UnsafeBufferPointer<UInt32>, skin: UnsafeBufferPointer<Float>,
                            submeshes: [File.Sub]) -> BackSurface? {
        let y0: Float = 0.9, z0: Float = -0.3, step: Float = 0.02
        let rows = 40, columns = 31
        var raw = [Float](repeating: .infinity, count: rows * columns)
        var votes: [Int: Float] = [:]
        for sub in submeshes where sub.group == "base" && ["uniform", "soft", "hard", "skin"].contains(sub.kind) {
            for i in Set(indices[sub.start..<(sub.start + sub.count)].map { Int($0) }) {
                let x = v[i * 12], y = v[i * 12 + 1], z = v[i * 12 + 2]
                let r = Int(((y - y0) / step).rounded()), c = Int(((z - z0) / step).rounded())
                guard r >= 0, r < rows, c >= 0, c < columns else { continue }
                raw[r * columns + c] = Swift.min(raw[r * columns + c], x)
                // What the back of the kit moves with.
                if x < -0.12 {
                    for j in 0..<4 where skin[i * 8 + 4 + j] > 0 { votes[Int(skin[i * 8 + j]), default: 0] += skin[i * 8 + 4 + j] }
                }
            }
        }
        guard let joint = votes.max(by: { $0.value < $1.value })?.key else { return nil }
        // Each point takes the furthest back of its neighbours either side too, so no gap between vertices lets a strand
        // through. Not those above and below, which would raise the top of the pack up the neck.
        var x = raw
        for r in 0..<rows {
            for c in 0..<columns {
                var m = Float.infinity
                for dc in -1...1 {
                    let cc = c + dc
                    if cc >= 0, cc < columns { m = Swift.min(m, raw[r * columns + cc]) }
                }
                x[r * columns + c] = m
            }
        }
        return BackSurface(joint: joint, y0: y0, z0: z0, step: step, rows: rows, columns: columns, x: x)
    }

    /// Writes where on the chain each of the hair's vertices is into its `lr` (0 where it's held, 1 at the ends) and how
    /// much it follows the chain into `lg`, and returns the chain: the middle of the hair at each step down it, and the
    /// joint most of the hair there moves with.
    static func chain(_ v: inout [Float], vertices: Set<Int>, skin: UnsafeBufferPointer<Float>, style: SwingStyle,
                      head: float3, headJoint: Int) -> HairChain? {
        let held = head + style.held
        var lowest = held.y
        for i in vertices { lowest = Swift.min(lowest, v[i * 12 + 1]) }
        let span = held.y - lowest
        guard span > 0.02 else { return nil }
        let n = Int(HAIR_SEGMENTS)
        var sums = [float3](repeating: .zero, count: n + 1), counts = [Float](repeating: 0, count: n + 1)
        var votes = [[Int: Float]](repeating: [:], count: n + 1)
        for i in vertices {
            let o = i * 12
            let p = float3(v[o], v[o + 1], v[o + 2])
            let along = Swift.max(0, Swift.min(1, (held.y - p.y) / span))
            let back = Swift.max(0, Swift.min(1, (head.x + style.behind - p.x) / style.behindFade))
            let follow = back * back * (3 - 2 * back)
            v[o + 8] = along
            v[o + 9] = follow
            guard follow > 0.5 else { continue }
            let k = Int((along * Float(n)).rounded())
            guard k > 0 else { continue }
            sums[k] += p
            counts[k] += 1
            for j in 0..<4 where skin[i * 8 + 4 + j] > 0 {
                votes[k][Int(skin[i * 8 + j]), default: 0] += skin[i * 8 + 4 + j]
            }
        }
        var points = [held], joints = [headJoint]
        for k in 1...n {
            guard counts[k] > 0 else { return nil }
            points.append(sums[k] / counts[k])
            joints.append(votes[k].max { $0.value < $1.value }?.key ?? headJoint)
        }
        return HairChain(points: points, joints: joints, springRoot: style.springRoot, springEnd: style.springEnd,
                         damping: style.damping, airPush: style.airPush)
    }

    private func sliderValues(_ look: CharacterLook) -> [(Slider, Float)] {
        var out: [(Slider, Float)] = []
        for s in sliders {
            let v = look[s.id]
            if abs(v) > 0.004 { out.append((s, v)) }
        }
        return out
    }

    private func wears(_ group: String, _ look: CharacterLook) -> Bool {
        switch group {
        case "base": return true
        case "helmet": return look.headgear != .bare
        case "headset": return look.headgear == .helmetAndHeadset
        default:
            guard group.hasPrefix("hair_"), look.headgear == .bare, look.hairCut >= 0, look.hairCut < file.hairCards.count else { return false }
            return file.hairCards[look.hairCut].group == group
        }
    }

    private func parts(_ lv: Level, _ look: CharacterLook) -> [OutfitPart] {
        let texDir = dir.appendingPathComponent("textures")
        func tex(_ name: String?, srgb: Bool, or fallback: MTLTexture) -> MTLTexture {
            guard let name else { return fallback }
            return textures.load(texDir.appendingPathComponent(name), srgb: srgb)
        }
        let team = file.teams[look.team == .attackers ? "attackers" : "defenders"] ?? file.teams["attackers"]!
        let tone = look.tone
        let hairRGB = look.hairRGB
        var out: [OutfitPart] = []
        for sub in lv.submeshes where wears(sub.group, look) {
            guard let m = file.materials[sub.kind] else { continue }
            var albedoName = m.albedo
            var tint = float4(m.color.count > 2 ? m.color[0] : 1, m.color.count > 2 ? m.color[1] : 1, m.color.count > 2 ? m.color[2] : 1, 1)
            var hair = float4.zero
            var hairMask: MTLTexture?
            var beardMask: MTLTexture?
            switch sub.kind {
            case "skin":
                albedoName = file.skins[Swift.min(tone.base, file.skins.count - 1)].albedo
                tint = float4(tone.tint, 1)
                hair = float4(hairRGB, 1)
                let h = file.hair[Swift.min(Swift.max(look.hair, 0), file.hair.count - 1)]
                let b = file.beards[Swift.min(Swift.max(look.beard, 0), file.beards.count - 1)]
                hairMask = mask(h.mask)
                beardMask = mask(b.mask)
            case "eyes":
                albedoName = file.eyes[Swift.min(Swift.max(look.eyes, 0), file.eyes.count - 1)].albedo
            case "uniform", "boots":
                albedoName = team.uniform
            case "soft", "hard":
                albedoName = team.gear
            default:
                if sub.kind.hasPrefix("hair_"), let card = file.hairCards.first(where: { $0.group == sub.kind }) {
                    tint = float4(hairRGB / Swift.max((card.mean ?? 0.26) * 1.45, 0.05), 1)
                }
            }
            let mat = Material(albedo: tex(albedoName, srgb: true, or: textures.white),
                               normal: tex(m.normal, srgb: false, or: textures.flatNormal),
                               arm: tex(m.arm, srgb: false, or: textures.defaultARM))
            mat.metallic = m.metallic
            mat.roughness = m.roughness
            mat.normalStrength = m.normal == nil ? 0 : 1
            mat.specular = m.specular ?? 1
            mat.subsurface = m.subsurface ?? 0
            mat.people = PeopleMaterial.of(sub.kind)
            var part = OutfitPart(material: mat, tint: tint, start: sub.start, count: sub.count, alphaCut: m.alphaCut,
                                  twoSided: m.twoSided, castsShadow: m.castsShadow)
            part.hair = hair
            part.hairMask = hairMask
            part.beardMask = beardMask
            part.sways = chains[sub.group] != nil
            part.name = sub.group
            part.kind = sub.kind
            out.append(part)
        }
        return out
    }

    // MARK: hair masks

    private lazy var noMask: MTLTexture = {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: 1, height: 1, mipmapped: false)
        d.usage = .shaderRead
        let t = device.makeTexture(descriptor: d)!
        t.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: [UInt8(0)], bytesPerRow: 1)
        return t
    }()

    /// A mask as one channel with its smaller levels: a quarter of what the loader would make of it.
    private func mask(_ name: String?) -> MTLTexture {
        guard let name else { return noMask }
        lock.lock()
        if let t = masks[name] { lock.unlock(); return t }
        lock.unlock()
        let url = dir.appendingPathComponent("textures").appendingPathComponent(name)
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil), let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            print("hair mask missing: \(name)")
            return noMask
        }
        let w = img.width, h = img.height
        var bytes = [UInt8](repeating: 0, count: w * h)
        let ok = bytes.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return noMask }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: w, height: h, mipmapped: true)
        d.usage = .shaderRead
        d.storageMode = .shared
        guard let t = device.makeTexture(descriptor: d) else { return noMask }
        t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: bytes, bytesPerRow: w)
        if let cb = queue?.makeCommandBuffer(), let blit = cb.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: t)
            blit.endEncoding()
            cb.commit()
            cb.waitUntilCompleted()
        }
        t.label = name
        lock.lock()
        masks[name] = t
        lock.unlock()
        return t
    }
}
