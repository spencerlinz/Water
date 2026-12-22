import Foundation
import Metal
import MetalKit
import simd

/// The surfaces the outsides of buildings are drawn with (Shaders/Gfx/Walls.msl): brick, stone, render, boards, sheet
/// metal, block, concrete and roofing, each a height map with its normals and a grey detail at its real size, made by
/// Tools/build_wall_textures.py. Their colours are the shader's, from a box's material and tint.
enum WallSurfaces {
    static let names = ["brick", "ashlar", "dressed", "stucco", "lapsiding", "boardbatten", "corrugated", "rpanel", "seam", "cmu", "concrete",
                        "claytile", "shingle", "gravel", "noise", "signs"]

    /// All of them in one array: normal x and y, height, detail. Half the size on the slider's two fastest steps.
    static func texture(device: MTLDevice, queue: MTLCommandQueue, library: MTLLibrary) -> MTLTexture? {
        let step = GraphicsQuality.forced ?? GraphicsQuality.saved(device: device)
        let size = step <= 1 ? 512 : 1024
        let dir = AssetPath.root.appendingPathComponent("textures/walls")
        let loader = MTKTextureLoader(device: device)
        var sources = [MTLTexture?](repeating: nil, count: names.count * 2)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: names.count * 2) { i in
            let opts: [MTKTextureLoader.Option: Any] = [
                .SRGB: false, .generateMipmaps: true, .allocateMipmaps: true, .origin: MTKTextureLoader.Origin.topLeft,
                .textureUsage: MTLTextureUsage.shaderRead.rawValue, .textureStorageMode: MTLStorageMode.private.rawValue,
            ]
            let file = String(format: "%02d_%@_%@.jpg", i / 2, names[i / 2], i % 2 == 0 ? "nh" : "d")
            let t = try? loader.newTexture(URL: dir.appendingPathComponent(file), options: opts)
            lock.lock()
            sources[i] = t
            lock.unlock()
        }
        let d = MTLTextureDescriptor()
        d.textureType = .type2DArray
        d.pixelFormat = .rgba8Unorm
        d.width = size
        d.height = size
        d.arrayLength = names.count
        d.mipmapLevelCount = Int(log2(Double(size))) + 1
        d.usage = [.shaderRead, .renderTarget]
        d.storageMode = .private
        let pd = MTLRenderPipelineDescriptor()
        pd.vertexFunction = library.makeFunction(name: "fullscreen_vs")
        pd.fragmentFunction = library.makeFunction(name: "wall_pack_fs")
        pd.colorAttachments[0].pixelFormat = .rgba8Unorm
        guard let out = device.makeTexture(descriptor: d), let pipeline = try? device.makeRenderPipelineState(descriptor: pd),
              let cb = queue.makeCommandBuffer() else {
            print("walls: no surfaces")
            return nil
        }
        out.label = "wall surfaces"
        for i in names.indices {
            guard let nh = sources[i * 2], let grey = sources[i * 2 + 1] else {
                print("walls: \(names[i]) is missing")
                continue
            }
            let rp = MTLRenderPassDescriptor()
            rp.colorAttachments[0].texture = out
            rp.colorAttachments[0].slice = i
            rp.colorAttachments[0].loadAction = .dontCare
            rp.colorAttachments[0].storeAction = .store
            guard let enc = cb.makeRenderCommandEncoder(descriptor: rp) else { continue }
            enc.setRenderPipelineState(pipeline)
            var lod = Float(Swift.max(0, log2(Double(nh.width) / Double(size))))
            enc.setFragmentBytes(&lod, length: 4, index: 0)
            enc.setFragmentTexture(nh, index: 0)
            enc.setFragmentTexture(grey, index: 1)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            enc.endEncoding()
        }
        if let blit = cb.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: out)
            blit.endEncoding()
        }
        cb.commit()
        cb.waitUntilCompleted()
        return out
    }
}

/// Tells the walls' shader what a building's faces are, as a chunk is meshed: in a vertex's `fw` and `fh`, which only a
/// face with a window pattern uses otherwise. It changes nothing but how things are drawn, and only from the city as built,
/// so every look is the same on every Mac.
struct WallMarks {
    /// The inside of an outer wall (its room's own look), `fh` the roof over it: above that it is a parapet, out of doors.
    static let inside: Float = 0.25
    /// A building's roof, foundation or plant, or something else built: `fh` a number from 0 to 1 that is the building's own.
    static let part: Float = 0.5
    /// A piece of a building come loose.
    static let loose: Float = 0.6
    /// Where a piece broke, and the bed of grit a heap of rubble lies in (`Shaders/Gfx/Debris.msl`).
    static let broken: Float = 0.7
    static let bed: Float = 0.8
    // An outer wall: how high it is, metres (1 or more), and `fh` the height of its top.

    /// How each building with insides is finished: its walls, and what is on its roof.
    private struct Finish {
        var wall: UInt32
        var roof: UInt32
        var flat: Bool
        var roofY: Float
        var top: Float
    }
    private let city: CityModel
    private let finishes: [Int32: Finish]

    init(_ city: CityModel) {
        self.city = city
        var f: [Int32: Finish] = [:]
        if let s = city.structure {
            for b in city.boxes where b.flags & CityBox.shell != 0 && b.part != 0 {
                let id = PartID.id(b.part)
                guard Int(id) <= s.count else { continue }
                let bi = s.building(of: id), bd = s.buildings[Int(bi)]
                var flat = true
                var roof = CityMat.cinder
                for p in bd.parts where Int(p) <= s.count {
                    let k = s.info(p)
                    if k.kind == .roof { flat = false }
                    if k.kind == .slab && Int(k.storey) == bd.storeys - 1 { roof = s.material(p) }
                }
                f[bi] = Finish(wall: UInt32(b.mat.rawValue) | UInt32(b.tint) << 8,
                               roof: UInt32(roof.rawValue) | UInt32(roof == .cinder ? CityTint.tar : b.tint) << 8,
                               flat: flat, roofY: bd.base + Float(bd.storeys) * bd.fh, top: b.max.y)
            }
        }
        finishes = f
    }

    /// Whether what is drawn with a material (a vertex's `info`) is drawn as a building's (Walls.msl `wallTakes`), when it is
    /// a piece of one.
    static func building(_ info: UInt32) -> Bool {
        guard info >> 16 & 15 == 0, let m = CityMat(rawValue: UInt8(info & 0xFF)) else { return false }
        switch m {
        case .concrete, .ashlar, .dressed, .plaster, .linen, .wood, .brick, .sootbrick, .roof, .cinder, .steel, .metal, .wagon, .sandstone, .limewash: return true
        default: return false
        }
    }

    /// A number from 0 to 1 that is a building's own.
    static func seed(_ i: Int32) -> Float {
        var h = UInt32(bitPattern: i) &* 0x9E37_79B9
        h ^= h >> 15
        h = h &* 0x2C1B_3C6D
        h ^= h >> 13
        return Float(h & 0xFFFF) / 65535
    }

    func mark(_ b: CityBox, from first: Int, in m: inout CityMeshData, lod: CityLOD) {
        let last = m.vertices.count
        guard last > first else { return }
        // (Every box's sides come with how wide they are, which only window patterns read: here it would pass for a mark.)
        for i in first..<last where m.vertices[i].info >> 16 & 15 == 0 && m.vertices[i].fw > 0 { m.vertices[i].fw = 0; m.vertices[i].fh = 0 }
        guard b.flags & CityBox.interior == 0 else { return }
        guard b.part != 0, !PartID.isRider(b.part), !PartID.isLight(b.part), let s = city.structure, Int(PartID.id(b.part)) <= s.count else {
            // Out in the open: a retaining wall, a ramp, a block of something.
            let d = b.max - b.min
            let middle = d.x + d.y + d.z - Swift.max(d.x, d.y, d.z) - Swift.min(d.x, d.y, d.z)
            if Swift.max(d.x, d.y, d.z) > 5 && WallMarks.stone(b.mat) || middle > 1.9 && WallMarks.sheet(b.mat)
                || middle > 0.8 && b.mat == .wood && b.facade & 15 == 0 && outdoors(b) {
                // (Where its sides have a pattern of their own, only its top wants saying.)
                for i in first..<last where b.facade & 15 == 0 || abs(m.vertices[i].ny) > 0.9 { m.vertices[i].fw = WallMarks.part; m.vertices[i].fh = 0.37 }
            }
            return
        }
        let id = PartID.id(b.part)
        let info = s.info(id), bd = s.buildings[Int(info.building)]
        let seed = WallMarks.seed(info.building)
        let fin = finishes[info.building]
        func put(_ i: Int, _ fw: Float, _ fh: Float) { m.vertices[i].fw = fw; m.vertices[i].fh = fh }

        if b.flags & CityBox.shell != 0 {
            if let fin { shell(b, fin, seed, from: first, to: last, in: &m, lod: lod) }
            sign(b, in: &m, lod: lod)
            return
        }
        guard b.facade & 15 == 0 else {
            // A tower's top, where nothing is on it.
            for i in first..<last where m.vertices[i].ny > 0.9 { put(i, WallMarks.part, seed) }
            return
        }
        switch info.kind {
        case .pier, .spandrel:
            guard let fin, info.side < 4 else { return }
            for i in first..<last {
                let v = m.vertices[i]
                let out: Bool
                switch info.side {
                case 0: out = v.nz < -0.5
                case 1: out = v.nz > 0.5
                case 2: out = v.nx < -0.5
                default: out = v.nx > 0.5
                }
                // The ends of a north or south wall are the building's corners.
                let corner = info.side < 2 && ((v.nx < -0.5 && v.px < bd.x0 + 0.01) || (v.nx > 0.5 && v.px > bd.x1 - 0.01))
                if out || corner { put(i, Swift.max(1, fin.top - bd.base), fin.top) }
                else if abs(v.ny) > 0.5 { put(i, WallMarks.part, seed) }
                else { put(i, WallMarks.inside, fin.roofY) }
            }
        case .roof:
            guard let fin else { return }
            for i in first..<last {
                let v = m.vertices[i]
                if v.ny > 0.1 {
                    put(i, WallMarks.part, seed)
                } else if v.ny < -0.5 {
                    // (The top floor's ceiling too: left as it is. The eaves are boarded over below.)
                    continue
                } else {
                    // The gable's end is the wall going on up.
                    m.vertices[i].info = fin.wall
                    m.vertices[i].u = abs(v.nx) > 0.5 ? (v.nx > 0 ? -v.pz : v.pz) : (v.nz > 0 ? v.px : -v.px)
                    m.vertices[i].v = v.py
                    put(i, Swift.max(1, b.max.y - bd.base), b.max.y + 3)
                }
            }
            if lod == .full { eaves(b, float2(bd.x0, bd.z0), float2(bd.x1, bd.z1), seed, in: &m) }
        case .foundation, .slab, .roofUnit, .block, .column, .deck, .piece:
            if info.kind == .slab && (Int(info.storey) != bd.storeys - 1) { return }
            if info.kind == .slab {
                for i in first..<last where m.vertices[i].ny > 0.5 { put(i, WallMarks.part, seed) }
                return
            }
            if info.kind == .piece {
                let d = b.max - b.min
                let middle = d.x + d.y + d.z - Swift.max(d.x, d.y, d.z) - Swift.min(d.x, d.y, d.z)
                guard WallMarks.stone(b.mat) && Swift.max(d.x, d.y, d.z) > 5 || middle > 1.9 && WallMarks.sheet(b.mat) || middle > 0.8 && b.mat == .wood else { return }
            }
            // (Thin small things are cloth, boards and trays, whatever they are drawn with: an awning's stripes.)
            let d = b.max - b.min
            if Swift.min(d.x, d.y, d.z) < 0.15 && Swift.max(d.x, d.y, d.z) < 3 { return }
            for i in first..<last { put(i, WallMarks.part, seed) }
        default:
            return
        }
    }

    /// Whether a box that rides on a building, or on nothing, is out in the weather: outside its walls or over its roof.
    private func outdoors(_ b: CityBox) -> Bool {
        guard b.part != 0, let s = city.structure, Int(PartID.id(b.part)) <= s.count else { return true }
        let bi = s.building(of: PartID.id(b.part)), bd = s.buildings[Int(bi)], c = (b.min + b.max) * 0.5
        guard let fin = finishes[bi] else { return false }
        return c.x < bd.x0 || c.x > bd.x1 || c.z < bd.z0 || c.z > bd.z1 || b.min.y > fin.roofY - 0.05
    }

    /// Painted boards under a pitched roof's eaves, outside the walls from `lo` to `hi` (x, z).
    private func eaves(_ b: CityBox, _ lo: float2, _ hi: float2, _ seed: Float, in m: inout CityMeshData) {
        let y = b.min.y - 0.004, info = UInt32(CityMat.white.rawValue)
        for (xa, xb, za, zb) in [(b.min.x, b.max.x, b.min.z, lo.y), (b.min.x, b.max.x, hi.y, b.max.z), (b.min.x, lo.x, lo.y, hi.y), (hi.x, b.max.x, lo.y, hi.y)]
        where xb - xa > 0.02 && zb - za > 0.02 {
            let base = UInt32(m.vertices.count)
            for (x, z) in [(xa, za), (xb, za), (xb, zb), (xa, zb)] {
                m.vertices.append(CityVertex(px: x, py: y, pz: z, nx: 0, ny: -1, nz: 0, u: x, v: z, ao: 0.6, info: info, fw: WallMarks.part, fh: seed))
            }
            m.indices.append(contentsOf: [base, base + 1, base + 2, base, base + 2, base + 3])
        }
    }

    private static func sheet(_ m: CityMat) -> Bool { m == .wagon || m == .steel || m == .metal }

    private static func stone(_ m: CityMat) -> Bool {
        switch m {
        case .concrete, .ashlar, .dressed, .plaster, .brick, .sootbrick, .cinder, .sandstone, .limewash: return true
        default: return false
        }
    }

    /// A building's outside from further off is one box, whose top is level with its parapet. Its roof is put back where it
    /// is, a metre down inside the parapet, in what it is laid with (far off, only the last).
    private func shell(_ b: CityBox, _ f: Finish, _ seed: Float, from first: Int, to last: Int, in m: inout CityMeshData, lod: CityLOD) {
        guard f.flat else { return }
        let sunk = lod != .far && b.max.y - f.roofY > 0.3
        let t = CityBuilder.wall
        let x0 = b.min.x + t, x1 = b.max.x - t, z0 = b.min.z + t, z1 = b.max.z - t
        for i in first..<last where m.vertices[i].ny > 0.9 {
            m.vertices[i].info = f.roof
            m.vertices[i].fw = WallMarks.part
            m.vertices[i].fh = seed
            if sunk {
                let x = simd_clamp(m.vertices[i].px, x0, x1), z = simd_clamp(m.vertices[i].pz, z0, z1)
                m.vertices[i].px = x
                m.vertices[i].pz = z
                m.vertices[i].py = f.roofY
                m.vertices[i].u = x
                m.vertices[i].v = z
                m.vertices[i].ao = 0.85
            }
        }
        guard sunk else { return }
        let y0 = f.roofY, y1 = b.max.y
        func quad(_ p: [float3], _ n: float3, _ uv: (float3) -> float2, info: UInt32, fw: Float, fh: Float) {
            let base = UInt32(m.vertices.count)
            for q in p {
                let c = uv(q)
                m.vertices.append(CityVertex(px: q.x, py: q.y, pz: q.z, nx: n.x, ny: n.y, nz: n.z, u: c.x, v: c.y, ao: q.y > y0 + 0.1 ? 1 : 0.7,
                                             info: info, fw: fw, fh: fh))
            }
            m.indices.append(contentsOf: [base, base + 1, base + 2, base, base + 2, base + 3])
        }
        // The parapet's inside faces, then its top.
        quad([float3(x0, y0, z0), float3(x1, y0, z0), float3(x1, y1, z0), float3(x0, y1, z0)], float3(0, 0, 1), { float2($0.x, $0.y) },
             info: f.wall, fw: WallMarks.part, fh: seed)
        quad([float3(x1, y0, z1), float3(x0, y0, z1), float3(x0, y1, z1), float3(x1, y1, z1)], float3(0, 0, -1), { float2(-$0.x, $0.y) },
             info: f.wall, fw: WallMarks.part, fh: seed)
        quad([float3(x0, y0, z1), float3(x0, y0, z0), float3(x0, y1, z0), float3(x0, y1, z1)], float3(1, 0, 0), { float2(-$0.z, $0.y) },
             info: f.wall, fw: WallMarks.part, fh: seed)
        quad([float3(x1, y0, z0), float3(x1, y0, z1), float3(x1, y1, z1), float3(x1, y1, z0)], float3(-1, 0, 0), { float2($0.z, $0.y) },
             info: f.wall, fw: WallMarks.part, fh: seed)
        let up = float3(0, 1, 0), cap = UInt32(CityMat.dressed.rawValue) | UInt32(CityTint.lightConcrete) << 8
        for (xa, xb, za, zb) in [(b.min.x, b.max.x, b.min.z, z0), (b.min.x, b.max.x, z1, b.max.z), (b.min.x, x0, z0, z1), (x1, b.max.x, z0, z1)] {
            quad([float3(xa, y1, zb), float3(xb, y1, zb), float3(xb, y1, za), float3(xa, y1, za)], up, { float2($0.x, $0.z) }, info: cap, fw: 0.3, fh: -1e6)
        }
    }

    // MARK: old adverts

    /// The adverts painted on old brick walls before the war, up under the cornice where nobody ever painted them out: a
    /// few buildings' of brick, on the sides without a front door. A sheet a hair off the wall, which the shader draws as the
    /// wall it is on with what is left of the paint. `b` is the building's outside as seen from far off.
    func sign(_ b: CityBox, in m: inout CityMeshData, lod: CityLOD) {
        guard lod != .far, b.mat == .brick || b.mat == .sootbrick || b.mat == .limewash, let s = city.structure, b.part != 0 else { return }
        let id = PartID.id(b.part)
        guard Int(id) <= s.count else { return }
        let bi = s.building(of: id), bd = s.buildings[Int(bi)]
        guard let fin = finishes[bi], fin.flat, let facade = Facade(rawValue: b.facade & 15), facade != .warehouse else { return }
        var h = UInt32(bitPattern: bi) &* 0x85EB_CA6B ^ 0x1234_5677
        h = (h ^ (h >> 14)) &* 0x2C1B_3C6D
        h ^= h >> 12
        guard h % 100 < 55 else { return }
        let st = facade.style
        // Between the top windows' lintels and the cornice.
        let y0 = bd.base + Float(bd.storeys - 1) * bd.fh + st.head + 0.24, y1 = b.max.y - (facade == .office ? 0.42 : 0.84)
        let tall = Swift.min(y1 - y0, 1.3)
        guard tall > 0.6 else { return }
        let out: Float = lod == .full ? 0.004 : 0.03
        let which = Float((h >> 8) % 8 + 1) * 1000 + Swift.max(1, fin.top - bd.base)
        // On one side, or on the two across from each other.
        let first = Int((h >> 16) % 4)
        for side in (h >> 20) % 3 == 0 ? [first, first ^ 1] : [first] {
            let alongX = side < 2
            let len = alongX ? b.max.x - b.min.x : b.max.z - b.min.z
            let wide = Swift.min(tall * 8.4, len - 1.6)
            guard wide > tall * 5 else { continue }
            let mid = alongX ? (b.min.x + b.max.x) * 0.5 : (b.min.z + b.max.z) * 0.5
            let n: float3, right: float3, plane: Float
            switch side {
            case 0: (n, right, plane) = (float3(0, 0, -1), float3(-1, 0, 0), b.min.z - out)
            case 1: (n, right, plane) = (float3(0, 0, 1), float3(1, 0, 0), b.max.z + out)
            case 2: (n, right, plane) = (float3(-1, 0, 0), float3(0, 0, 1), b.min.x - out)
            default: (n, right, plane) = (float3(1, 0, 0), float3(0, 0, -1), b.max.x + out)
            }
            let c = alongX ? float3(mid, 0, plane) : float3(plane, 0, mid)
            let base = UInt32(m.vertices.count)
            for (u, v) in [(Float(0), Float(1)), (1, 1), (1, 0), (0, 0)] {
                let p = c + right * ((u - 0.5) * wide) + float3(0, y1 - v * tall, 0)
                m.vertices.append(CityVertex(px: p.x, py: p.y, pz: p.z, nx: n.x, ny: n.y, nz: n.z, u: u, v: v, ao: 0.97, info: fin.wall, fw: which, fh: fin.top))
            }
            m.indices.append(contentsOf: [base, base + 1, base + 2, base, base + 2, base + 3])
        }
    }
}

/// What a building's cornice, plinth, coping and gutters are painted (`FacadePaint`), from its own number: a street's are not
/// all the one dark iron.
enum WallTrimPaint {
    private static func pick(_ r: BuildingRecord, _ salt: Int32, _ from: [UInt8]) -> UInt8 {
        from[min(from.count - 1, Int(WallMarks.seed(Int32(truncatingIfNeeded: r.id) &* 31 &+ salt) * Float(from.count)))]
    }
    private static func stone(_ r: BuildingRecord) -> Bool { r.spec.facade == .stone }

    static func crown(_ r: BuildingRecord) -> UInt8 {
        if stone(r) { return FacadePaint.stone }
        return pick(r, 1, [FacadePaint.cream, FacadePaint.stone, FacadePaint.white, FacadePaint.green, FacadePaint.bronze, FacadePaint.grey, FacadePaint.oxblood, FacadePaint.cream])
    }
    static func plinth(_ r: BuildingRecord) -> UInt8 {
        if stone(r) { return FacadePaint.stone }
        return pick(r, 2, [FacadePaint.stone, FacadePaint.grey, FacadePaint.stone, FacadePaint.bronze])
    }
    static func coping(_ r: BuildingRecord) -> UInt8 { pick(r, 3, [FacadePaint.grey, FacadePaint.stone, FacadePaint.white, FacadePaint.bronze]) }
    static func gutter(_ r: BuildingRecord) -> UInt8 { pick(r, 4, [FacadePaint.white, FacadePaint.white, FacadePaint.grey, FacadePaint.bronze]) }
}
