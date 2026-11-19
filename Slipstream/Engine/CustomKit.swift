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

    init?(device: MTLDevice, textures: TextureLibrary) {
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
        for lv in file.levels {
            guard let bin = try? Data(contentsOf: dir.appendingPathComponent(lv.file)) else { return nil }
            let vBytes = lv.vertices * MemoryLayout<Vertex>.stride, sBytes = lv.vertices * MemoryLayout<SkinVertex>.stride
            guard bin.count == vBytes + sBytes + lv.indices * 4 else {
                print("custom outfit \(lv.file) has the wrong size")
                return nil
            }
            let made: Level? = bin.withUnsafeBytes { raw -> Level? in
                let p = raw.baseAddress!
                let base = Array(UnsafeBufferPointer(start: p.assumingMemoryBound(to: Float.self), count: lv.vertices * 12))
                guard let sb = device.makeBuffer(bytes: p + vBytes, length: sBytes, options: .storageModeShared),
                      let ib = device.makeBuffer(bytes: p + vBytes + sBytes, length: lv.indices * 4, options: .storageModeShared) else { return nil }
                return Level(base: base, vertexCount: lv.vertices, skinBuffer: sb, indexBuffer: ib, submeshes: lv.submeshes, lodFrom: lv.lodFrom)
            }
            guard let l = made else { return nil }
            levels.append(l)
        }
        self.device = device
        self.textures = textures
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
        return Outfit(id: id, vertexBuffer: vbuf, skinBuffer: lv.skinBuffer, indexBuffer: lv.indexBuffer, parts: parts(lv, look))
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
            var part = OutfitPart(material: mat, tint: tint, start: sub.start, count: sub.count, alphaCut: m.alphaCut,
                                  twoSided: m.twoSided, castsShadow: m.castsShadow)
            part.hair = hair
            part.hairMask = hairMask
            part.beardMask = beardMask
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
