import Foundation
import Metal
import simd

/// The water's mesh and textures for the GPU, from the map's `WaterField`: its surface as one mesh (flat stretches in
/// big squares, rivers in the grid's own squares, so the surface steps down as it does in play), the falling sheets,
/// a map of the surface's height for the ground's wet band, and a small tiling texture the shader drags along the
/// current: ripples, foam and the caustics' network.
final class WaterMesh {
    let vertexBuffer: MTLBuffer
    let indexBuffer: MTLBuffer
    /// The surface's indices in tiles, each with its bounds, so only tiles in view are drawn.
    struct Tile {
        var start: Int
        var count: Int
        var bounds: AABB
    }
    private(set) var tiles: [Tile] = []
    /// The falling sheets' indices, after the surface's.
    let sheetStart: Int
    let sheetCount: Int
    let sheetBounds: AABB
    /// The surface's height over the grid (no water: far below), and the grid's corner and spacing.
    let levelTexture: MTLTexture
    let gridOrigin: float2
    let gridCell: Float
    /// Ripples (rg: slope), foam (b) and caustics (a), tiling.
    let detail: MTLTexture
    let field: WaterField
    let triangles: Int

    init?(device: MTLDevice, queue: MTLCommandQueue, field: WaterField, ground: (Float, Float) -> Float) {
        self.field = field
        let nx = field.nx, nz = field.nz
        var verts: [WaterVertex] = []
        var index = [Int32](repeating: -1, count: nx * nz)
        func vertex(_ i: Int, _ j: Int) -> UInt32 {
            let k = j * nx + i
            if index[k] >= 0 { return UInt32(index[k]) }
            let p = field.point(i, j)
            let f = field.flow[k]
            verts.append(WaterVertex(px: p.x, py: field.level[k], pz: p.y, fx: f.x, fz: f.y, white: field.white[k], trail: field.trail[k],
                                     clarity: field.clarity[k], kind: 0, along: 0))
            index[k] = Int32(verts.count - 1)
            return UInt32(verts.count - 1)
        }
        // Tiles of 64 m, each in blocks of 8 squares: a block that is flat throughout is one square.
        let block = 8
        let tileBlocks = Swift.max(1, Int((64 / field.cell).rounded()) / block)
        var indices: [UInt32] = []
        var tileList: [Tile] = []
        let bx = (nx - 1 + block - 1) / block, bz = (nz - 1 + block - 1) / block
        for tz in stride(from: 0, to: bz, by: tileBlocks) {
            for tx in stride(from: 0, to: bx, by: tileBlocks) {
                let start = indices.count
                var lo = float3(repeating: .greatestFiniteMagnitude), hi = float3(repeating: -.greatestFiniteMagnitude)
                for bj in tz..<Swift.min(tz + tileBlocks, bz) {
                    for bi in tx..<Swift.min(tx + tileBlocks, bx) {
                        let i0 = bi * block, j0 = bj * block
                        let i1 = Swift.min(i0 + block, nx - 1), j1 = Swift.min(j0 + block, nz - 1)
                        // Flat and whole and the same throughout: every point the same height, current, foam and clarity.
                        var flat = true
                        let k0 = j0 * nx + i0
                        let h0 = field.level[k0]
                        var minGround = Float.greatestFiniteMagnitude
                        for j in j0...j1 {
                            for i in i0...i1 {
                                let k = j * nx + i
                                let h = field.level[k]
                                if h.isNaN || h != h0 || length(field.flow[k] - field.flow[k0]) > 0.04 || abs(field.white[k] - field.white[k0]) > 0.03
                                    || abs(field.trail[k] - field.trail[k0]) > 0.03 || abs(field.clarity[k] - field.clarity[k0]) > 0.03 { flat = false }
                                let p = field.point(i, j)
                                minGround = Swift.min(minGround, ground(p.x, p.y))
                            }
                        }
                        func emit(_ a: UInt32, _ b: UInt32, _ c: UInt32, _ d: UInt32) {
                            indices += [a, d, b, a, c, d]
                        }
                        func grow(_ i: Int, _ j: Int) {
                            let p = field.point(i, j)
                            let h = field.level[j * nx + i]
                            lo = simd_min(lo, float3(p.x, h - 0.1, p.y))
                            hi = simd_max(hi, float3(p.x, h + 0.1, p.y))
                        }
                        if flat && !h0.isNaN {
                            guard minGround < h0 + 0.05 else { continue }
                            emit(vertex(i0, j0), vertex(i1, j0), vertex(i0, j1), vertex(i1, j1))
                            grow(i0, j0); grow(i1, j1)
                            continue
                        }
                        for j in j0..<j1 {
                            for i in i0..<i1 {
                                let ks = [j * nx + i, j * nx + i + 1, (j + 1) * nx + i, (j + 1) * nx + i + 1]
                                let hs = ks.map { field.level[$0] }
                                guard !hs.contains(where: { $0.isNaN }) else { continue }
                                let top = hs.max()!, bottom = hs.min()!
                                // Not across a dam: between a lake and the river below it.
                                guard top - bottom < 1.5 else { continue }
                                let p = field.point(i, j)
                                let g = Swift.min(ground(p.x, p.y), ground(p.x + field.cell, p.y), ground(p.x, p.y + field.cell),
                                                  ground(p.x + field.cell, p.y + field.cell), ground(p.x + field.cell * 0.5, p.y + field.cell * 0.5))
                                guard g < top + 0.05 else { continue }
                                emit(vertex(i, j), vertex(i + 1, j), vertex(i, j + 1), vertex(i + 1, j + 1))
                                grow(i, j); grow(i + 1, j + 1)
                            }
                        }
                    }
                }
                if indices.count > start {
                    tileList.append(Tile(start: start, count: indices.count - start, bounds: AABB(min: lo, max: hi)))
                }
            }
        }
        // The falling sheets: rows across, top to bottom; how long the water has been falling at each row.
        sheetStart = indices.count
        var sLo = float3(repeating: .greatestFiniteMagnitude), sHi = float3(repeating: -.greatestFiniteMagnitude)
        for s in field.sheets {
            guard let first = s.rows.first else { continue }
            let topY = first[0].y
            var travel: Float = 0
            var rowStart: [UInt32] = []
            for (r, row) in s.rows.enumerated() {
                if r > 0 {
                    let ds = s.along[r] - s.along[r - 1]
                    let v0 = WaterMesh.sheetSpeed(drop: topY - s.rows[r - 1][0].y, top: s.speed)
                    let v1 = WaterMesh.sheetSpeed(drop: topY - row[0].y, top: s.speed)
                    travel += ds / ((v0 + v1) * 0.5)
                }
                rowStart.append(UInt32(verts.count))
                let drop = topY - row[0].y
                let whiteness = smoothstep(0.6, 6, drop)
                for p in row {
                    verts.append(WaterVertex(px: p.x, py: p.y, pz: p.z, fx: p.z, fz: s.along[r], white: whiteness, trail: 0, clarity: 0.85,
                                             kind: 1, along: travel))
                    sLo = simd_min(sLo, p)
                    sHi = simd_max(sHi, p)
                }
            }
            for r in 0..<(s.rows.count - 1) {
                let cols = s.rows[r].count
                for c in 0..<(cols - 1) {
                    let a = rowStart[r] + UInt32(c), b = a + 1, d = rowStart[r + 1] + UInt32(c), e = d + 1
                    indices += [a, d, b, b, d, e]
                }
            }
        }
        tiles = tileList
        sheetCount = indices.count - sheetStart
        sheetBounds = AABB(min: sLo, max: sHi)
        triangles = indices.count / 3
        guard !verts.isEmpty, !indices.isEmpty,
              let vb = device.makeBuffer(bytes: verts, length: verts.count * MemoryLayout<WaterVertex>.stride, options: .storageModeShared),
              let ib = device.makeBuffer(bytes: indices, length: indices.count * 4, options: .storageModeShared) else { return nil }
        vertexBuffer = vb
        indexBuffer = ib

        // The surface's height, for the ground's wet band.
        let ld = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r16Float, width: nx, height: nz, mipmapped: false)
        ld.usage = .shaderRead
        guard let lt = device.makeTexture(descriptor: ld) else { return nil }
        var halfs = [Float16](repeating: -100, count: nx * nz)
        for k in halfs.indices where !field.level[k].isNaN { halfs[k] = Float16(field.level[k]) }
        halfs.withUnsafeBytes { lt.replace(region: MTLRegionMake2D(0, 0, nx, nz), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: nx * 2) }
        levelTexture = lt
        gridOrigin = field.origin
        gridCell = field.cell

        guard let d = WaterMesh.makeDetail(device: device, queue: queue) else { return nil }
        detail = d
        print(String(format: "water: %d vertices, %d triangles in %d tiles, %d sheet triangles; grid %dx%d at %.0f m",
                     verts.count, sheetStart / 3, tileList.count, sheetCount / 3, nx, nz, field.cell))
    }

    /// How fast water skims down a stepped face, having dropped this far: steps hold it back from free fall.
    static func sheetSpeed(drop: Float, top: Float) -> Float {
        Swift.min(1.2 + 2.0 * Swift.max(drop, 0).squareRoot(), top)
    }

    // MARK: the detail texture

    /// 256 x 256, tiling: a sum of waves for the ripples' slopes, foam (soft clouds of it full of bubbles), and the
    /// bright network of caustics from cells' edges.
    static func makeDetail(device: MTLDevice, queue: MTLCommandQueue) -> MTLTexture? {
        let n = 256
        var rng = SplitMix(0x57A7E2)
        // Waves with whole numbers of crests across the tile, so it tiles.
        var waves: [(k: SIMD2<Float>, a: Float, ph: Float)] = []
        while waves.count < 56 {
            let kx = Float(rng.int(25) - 12), ky = Float(rng.int(25) - 12)
            let len = (kx * kx + ky * ky).squareRoot()
            guard len >= 2 else { continue }
            waves.append((SIMD2(kx, ky), pow(len, -1.6) * rng.range(0.6, 1.0), rng.range(0, 2 * .pi)))
        }
        // Points for cells: one in each of g x g squares, wrapping.
        func cells(_ g: Int, _ seed: UInt64) -> [SIMD2<Float>] {
            var r = SplitMix(seed)
            return (0..<(g * g)).map { k in SIMD2(Float(k % g) + r.range(0.1, 0.9), Float(k / g) + r.range(0.1, 0.9)) }
        }
        func worley(_ p: SIMD2<Float>, _ g: Int, _ pts: [SIMD2<Float>]) -> (Float, Float) {
            let q = p * Float(g)
            let ci = Int(q.x.rounded(.down)), cj = Int(q.y.rounded(.down))
            var f1: Float = 9, f2: Float = 9
            for dj in -1...1 {
                for di in -1...1 {
                    let i = ci + di, j = cj + dj
                    let wi = ((i % g) + g) % g, wj = ((j % g) + g) % g
                    let c = pts[wj * g + wi] + SIMD2(Float(i - wi), Float(j - wj))
                    let d = length(q - c)
                    if d < f1 { f2 = f1; f1 = d } else if d < f2 { f2 = d }
                }
            }
            return (f1, f2)
        }
        /// Smooth noise on a lattice of `g` x `g` that wraps, so it tiles.
        func value(_ p: SIMD2<Float>, _ g: Int, _ seed: UInt64) -> Float {
            let q = p * Float(g)
            let i = Int(q.x.rounded(.down)), j = Int(q.y.rounded(.down))
            var t = q - SIMD2(Float(i), Float(j))
            t = t * t * (3 - 2 * t)
            func h(_ a: Int, _ b: Int) -> Float {
                var r = SplitMix(seed &+ UInt64((((a % g) + g) % g) * 7919 + (((b % g) + g) % g) * 104729))
                return r.float()
            }
            let a = h(i, j), b = h(i + 1, j), c = h(i, j + 1), d = h(i + 1, j + 1)
            return (a + (b - a) * t.x) + ((c + (d - c) * t.x) - (a + (b - a) * t.x)) * t.y
        }
        let lace = cells(14, 0xF0A3), bubbles = cells(26, 0xB10B), caustic = cells(9, 0xCA05)
        var slopeMax: Float = 0
        var foamLo: Float = 9, foamHi: Float = -9
        var data = [Float](repeating: 0, count: n * n * 4)
        for j in 0..<n {
            for i in 0..<n {
                let p = SIMD2(Float(i) + 0.5, Float(j) + 0.5) / Float(n)
                var s = SIMD2<Float>.zero
                for w in waves {
                    let c = cos(2 * .pi * dot(w.k, p) + w.ph)
                    s += w.k * (w.a * c)
                }
                slopeMax = Swift.max(slopeMax, abs(s.x), abs(s.y))
                // Foam: soft clouds of it, full of round bubbles, a faint lace between them.
                let cloud = value(p, 4, 11) * 0.5 + value(p, 8, 12) * 0.27 + value(p, 16, 13) * 0.15 + value(p, 32, 14) * 0.08
                let (b1, _) = worley(p, 26, bubbles)
                let (l1, l2) = worley(p, 14, lace)
                let bubble = 1 - smoothstep(0.08, 0.5, b1)
                let edge = 1 - smoothstep(0, 0.12, l2 - l1)
                let foam = cloud + (bubble - 0.35) * 0.22 + edge * 0.08
                foamLo = Swift.min(foamLo, foam)
                foamHi = Swift.max(foamHi, foam)
                let (c1, c2) = worley(p, 9, caustic)
                let net = pow(1 - smoothstep(0, 0.22, c2 - c1), 2.2)
                let k = (j * n + i) * 4
                data[k] = s.x
                data[k + 1] = s.y
                data[k + 2] = foam
                data[k + 3] = net
            }
        }
        var halfs = [Float16](repeating: 0, count: n * n * 4)
        for k in 0..<(n * n) {
            halfs[k * 4] = Float16(data[k * 4] / slopeMax)
            halfs[k * 4 + 1] = Float16(data[k * 4 + 1] / slopeMax)
            halfs[k * 4 + 2] = Float16((data[k * 4 + 2] - foamLo) / (foamHi - foamLo))
            halfs[k * 4 + 3] = Float16(data[k * 4 + 3])
        }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: n, height: n, mipmapped: true)
        d.usage = .shaderRead
        guard let t = device.makeTexture(descriptor: d) else { return nil }
        halfs.withUnsafeBytes { t.replace(region: MTLRegionMake2D(0, 0, n, n), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: n * 8) }
        if let cb = queue.makeCommandBuffer(), let blit = cb.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: t)
            blit.endEncoding()
            cb.commit()
            cb.waitUntilCompleted()
        }
        return t
    }

    // MARK: spray

    /// Spray over white water near the eye, as billboards: each drop rises, drifts and fades on its own clock, so
    /// nothing has to be kept from one frame to the next.
    func spray(eye: float3, right: float3, up: float3, time: Float, light: float3) -> [ParticleVertex] {
        var out: [ParticleVertex] = []
        for (n, s) in field.sprays.enumerated() {
            let d = length(s.center - eye)
            guard d < 220 else { continue }
            let count = Int((s.amount * Float(s.half.x + s.half.y) * (s.rise > 2 ? 2.4 : 1.4)).rounded(.up)) + 3
            let fade = 1 - smoothstep(140, 220, d)
            for k in 0..<count {
                var r = SplitMix(UInt64(n * 7919 + k * 104729 + 1))
                let life = r.range(1.6, 3.2)
                let age = (time / life + r.float()).truncatingRemainder(dividingBy: 1)
                let base = s.center + float3(r.range(-1, 1) * s.half.x, 0, r.range(-1, 1) * s.half.y)
                let rise = s.rise * r.range(0.5, 1.2)
                let drift = s.drift * (age * life) + SIMD2(r.range(-0.4, 0.4), r.range(-0.4, 0.4)) * age * life
                let p = base + float3(drift.x, rise * (1 - (1 - age) * (1 - age)), drift.y)
                let size = r.range(0.8, 2.1) * (0.5 + 1.7 * age) * (0.6 + 0.4 * s.amount) * (0.8 + 0.15 * s.rise)
                // Thin mist, and none right in front of the eye.
                let near = smoothstep(1.5, 6, length(p - eye))
                let a = sin(age.squareRoot() * .pi) * 0.11 * s.amount * fade * near
                let c = light * a
                let rr = right * size, uu = up * size
                func v(_ q: float3, _ u: Float, _ vv: Float) -> ParticleVertex {
                    ParticleVertex(px: q.x, py: q.y, pz: q.z, u: u, v: vv, mode: 0, r: c.x, g: c.y, b: c.z, a: a)
                }
                let va = v(p - rr + uu, 0, 0), vb = v(p + rr + uu, 1, 0), vc = v(p + rr - uu, 1, 1), vd = v(p - rr - uu, 0, 1)
                out += [va, vb, vc, va, vc, vd]
            }
        }
        return out
    }
}
