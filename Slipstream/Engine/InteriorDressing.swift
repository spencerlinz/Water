import Foundation
import simd

/// What hangs, runs and stands in rooms besides the map's own boxes: lamps, beams, ducts, pipes, handrails, pictures, exit
/// signs, and a better look for the plain blocks some floors have for furniture. Drawing only, close up only: none of it
/// is in the map, nothing meets it, and all of it is overhead, flat on a wall or as thin as a rail, so that it hides
/// nobody. (A plain block is drawn as furniture of exactly its size.)
///
/// Its vertices say what they are of in the two numbers facades use: `fw` -2, and `fh` the finish (`Finish`), with the
/// paint (`Paint`) where the tint goes. `roomPiece` (Shaders/Gfx/Interiors.msl) reads them.
struct InteriorDressing {
    enum Finish {
        // Under 16, a layer of `RoomPictures`.
        static let planks: Float = 1, carton: Float = 4, veneer: Float = 9, bead: Float = 15, oak: Float = 0
        static let paint: Float = 16, steel: Float = 17, lamp: Float = 19, exit: Float = 20
    }
    /// The places in `roomPaints`, Interiors.msl.
    enum Paint {
        static let white: UInt32 = 0, black: UInt32 = 1, grey: UInt32 = 2, cream: UInt32 = 3, brass: UInt32 = 4, red: UInt32 = 5
        static let green: UInt32 = 6, bronze: UInt32 = 7, zinc: UInt32 = 8, navy: UInt32 = 9, putty: UInt32 = 10, charcoal: UInt32 = 11
        static let sage: UInt32 = 12, orange: UInt32 = 13, plain: UInt32 = 14, dark: UInt32 = 15
    }

    var m = CityMeshData()
    let x0: Float, z0: Float, x1: Float, z1: Float

    @inline(__always) func here(_ p: float3) -> Bool { p.x >= x0 && p.x < x1 && p.z >= z0 && p.z < z1 }

    // MARK: shapes

    @inline(__always) private func v(_ p: float3, _ n: float3, _ uv: float2, _ f: Float, _ paint: UInt32) -> CityVertex {
        CityVertex(px: p.x, py: p.y, pz: p.z, nx: n.x, ny: n.y, nz: n.z, u: uv.x, v: uv.y, ao: 0.42,
                   info: UInt32(CityMat.plaster.rawValue) | paint << 8, fw: -2, fh: f)
    }

    private mutating func quad(_ a: CityVertex, _ b: CityVertex, _ c: CityVertex, _ d: CityVertex) {
        let base = UInt32(m.vertices.count)
        m.vertices.append(contentsOf: [a, b, c, d])
        m.indices.append(contentsOf: [base, base + 1, base + 2, base, base + 2, base + 3])
    }

    /// A box. `grain`: which way the finish runs up: 0 up the box, 1 along x, 2 along z.
    mutating func box(_ mn: float3, _ mx: float3, _ f: Float, _ paint: UInt32, grain: Int = 0, bottom: Bool = true, top: Bool = true) {
        let c = [float3(mn.x, mn.y, mn.z), float3(mx.x, mn.y, mn.z), float3(mx.x, mn.y, mx.z), float3(mn.x, mn.y, mx.z),
                 float3(mn.x, mx.y, mn.z), float3(mx.x, mx.y, mn.z), float3(mx.x, mx.y, mx.z), float3(mn.x, mx.y, mx.z)]
        // Metres across the face and along the grain.
        func uv(_ p: float3, _ axis: Int) -> float2 {
            let q = p - mn
            switch (axis, grain) {
            case (0, 0): return float2(q.z, -q.y)
            case (0, 1), (0, 2): return float2(q.y, q.z)
            case (1, 1): return float2(q.z, q.x)
            case (1, _): return float2(q.x, q.z)
            case (_, 0): return float2(q.x, -q.y)
            default: return float2(q.y, q.x)
            }
        }
        func face(_ i: [Int], _ n: float3, _ axis: Int) {
            quad(v(c[i[0]], n, uv(c[i[0]], axis), f, paint), v(c[i[1]], n, uv(c[i[1]], axis), f, paint),
                 v(c[i[2]], n, uv(c[i[2]], axis), f, paint), v(c[i[3]], n, uv(c[i[3]], axis), f, paint))
        }
        face([1, 0, 4, 5], float3(0, 0, -1), 2)
        face([3, 2, 6, 7], float3(0, 0, 1), 2)
        face([0, 3, 7, 4], float3(-1, 0, 0), 0)
        face([2, 1, 5, 6], float3(1, 0, 0), 0)
        if top { face([7, 6, 5, 4], float3(0, 1, 0), 1) }
        if bottom { face([0, 1, 2, 3], float3(0, -1, 0), 1) }
    }

    /// A round bar from one point to another, tapering if its ends differ; `ends` closes them.
    mutating func tube(_ a: float3, _ b: float3, _ ra: Float, _ rb: Float, segs: Int, _ f: Float, _ paint: UInt32, ends: Bool = false, endFinish: Float? = nil,
                       endPaint: UInt32? = nil) {
        let d = b - a, len = simd_length(d)
        guard len > 1e-4 else { return }
        let dir = d / len
        let s = simd_normalize(simd_cross(dir, abs(dir.y) > 0.9 ? float3(1, 0, 0) : float3(0, 1, 0))), t = simd_cross(s, dir)
        let base = UInt32(m.vertices.count)
        let slope = (ra - rb) / len
        for k in 0...segs {
            let an = Float(k) / Float(segs) * 2 * .pi
            let r = s * cos(an) + t * sin(an)
            let n = simd_normalize(r + dir * slope)
            let u = an * Swift.max(ra, rb)
            m.vertices.append(v(a + r * ra, n, float2(u, 0), f, paint))
            m.vertices.append(v(b + r * rb, n, float2(u, len), f, paint))
        }
        for k in 0..<UInt32(segs) {
            let i = base + k * 2
            m.indices.append(contentsOf: [i, i + 1, i + 3, i, i + 3, i + 2])
        }
        guard ends else { return }
        for (c, r, n) in [(a, ra, -dir), (b, rb, dir)] where r > 1e-4 {
            let e = UInt32(m.vertices.count)
            for k in 0..<segs {
                let an = Float(k) / Float(segs) * 2 * .pi
                let q = (s * cos(an) + t * sin(an)) * r
                m.vertices.append(v(c + q, n, float2(simd_dot(q, s), simd_dot(q, t)), endFinish ?? f, endPaint ?? paint))
            }
            for k in 1..<UInt32(segs - 1) {
                m.indices.append(contentsOf: simd_dot(n, dir) > 0 ? [e, e + k + 1, e + k] : [e, e + k, e + k + 1])
            }
        }
    }

    /// A picture (`CityArt`) on a wall: its middle, the way it faces and its size.
    mutating func picture(_ c: float3, facing n: float3, w: Float, h: Float, art: Int, frame: (Float, UInt32)) {
        let r = float3(n.z, 0, -n.x)   // to the right, seen from in front
        let up = float3(0, 1, 0)
        func bar(_ u0: Float, _ u1: Float, _ v0: Float, _ v1: Float, _ d: Float, _ f: Float, _ p: UInt32, _ grain: Int) {
            let a = c + r * u0 + up * v0, b = c + r * u1 + up * v1 + n * d
            box(simd_min(a, b), simd_max(a, b), f, p, grain: grain)
        }
        let e: Float = 0.035, along = abs(n.x) > 0.5 ? 2 : 1
        bar(-w / 2 - e, w / 2 + e, h / 2, h / 2 + e, 0.028, frame.0, frame.1, along)
        bar(-w / 2 - e, w / 2 + e, -h / 2 - e, -h / 2, 0.028, frame.0, frame.1, along)
        bar(-w / 2 - e, -w / 2, -h / 2, h / 2, 0.028, frame.0, frame.1, 0)
        bar(w / 2, w / 2 + e, -h / 2, h / 2, 0.028, frame.0, frame.1, 0)
        let info = UInt32(CityMat.plaster.rawValue) | UInt32(art) << 8 | UInt32(CityArt.style) << 16
        func corner(_ u: Float, _ y: Float, _ uv: float2) -> CityVertex {
            let p = c + r * u + up * y + n * 0.012
            return CityVertex(px: p.x, py: p.y, pz: p.z, nx: n.x, ny: n.y, nz: n.z, u: uv.x, v: uv.y, ao: 0.42, info: info, fw: 0, fh: 0)
        }
        quad(corner(-w / 2, -h / 2, float2(0, 1)), corner(w / 2, -h / 2, float2(1, 1)), corner(w / 2, h / 2, float2(1, 0)), corner(-w / 2, h / 2, float2(0, 0)))
    }

    // MARK: rooms

    /// Everything of one building in this chunk. `busy`: what stands in it already, which nothing may go through;
    /// `gone`: parts of it that have come down; `left`, then, the parts still up, one of which has to hold a thing.
    mutating func dress(_ b: InteriorBuilding, busy: [AABB], gone: [AABB], left: [AABB] = []) {
        func clear(_ mn: float3, _ mx: float3, _ list: [AABB]) -> Bool {
            !list.contains { $0.min.x < mx.x && $0.max.x > mn.x && $0.min.y < mx.y && $0.max.y > mn.y && $0.min.z < mx.z && $0.max.z > mn.z }
        }
        let (cx0, cz0, cx1, cz1) = (x0, z0, x1, z1)
        /// Something by a point, `r` round it, that hangs from or leans on what may have come down.
        func stands(_ p: float3, _ r: Float) -> Bool {
            guard p.x >= cx0 && p.x < cx1 && p.z >= cz0 && p.z < cz1 else { return false }
            if gone.isEmpty { return true }
            // (What hangs, a duct or a pipe, hangs from up to `hung` over it.)
            let hung = float3(0, 0.45, 0)
            return clear(p - r, p + r + hung, gone) && !clear(p - r, p + r + hung, left)
        }
        let L = b.length, D = b.depth, a0 = b.a0, b0 = b.b0, a1 = a0 + L, b1 = b0 + D
        func overStairs(_ a: Float, _ c: Float, _ m: Float = 0.3) -> Bool {
            guard let s = b.stairs else { return false }
            return a > s.a0 - m && a < s.a1 + m && c > s.b0 - m && c < s.b1 + m
        }
        /// A straight run at local (a, c) height y, in lengths, leaving out the stairwell: `piece(from, to)`.
        func run(alongA: Bool, at c: Float, from s: Float, to e: Float, step: Float, _ y: Float, _ piece: (float3, float3) -> Void) {
            let n = Swift.max(1, Int(((e - s) / step).rounded(.up)))
            for k in 0..<n {
                let u0 = s + (e - s) * Float(k) / Float(n), u1 = s + (e - s) * Float(k + 1) / Float(n), um = (u0 + u1) * 0.5
                if alongA ? overStairs(um, c, step * 0.5) : overStairs(c, um, step * 0.5) { continue }
                let p = alongA ? b.world(u0, c, y) : b.world(c, u0, y), q = alongA ? b.world(u1, c, y) : b.world(c, u1, y)
                if stands((p + q) * 0.5, 0.5) { piece(p, q) }
            }
        }
        for (f, fl) in b.floors.enumerated() {
            let y = b.floorY(f), top = b.ceilingY(f), H = top - y
            let fs = b.seed &+ UInt32(f) &* 977
            let bare = fl.kind == .shop && b.seed >> 4 & 1 == 0   // (`roomBare`, Interiors.msl)
            // Lamps.
            for j in 0..<fl.lampsB {
                for i in 0..<fl.lampsA {
                    let q = b.lamp(fl, i, j)
                    if overStairs(q.x, q.y, 0.2) { continue }
                    let p = b.world(q.x, q.y, top)
                    guard stands(p, 0.4) else { continue }
                    lamp(fl.kind, bare: bare, p, H: H, alongX: b.alongX)
                }
            }
            switch fl.kind {
            case .warehouse:
                // Steel beams across at the piers, and a red water main with its heads along the middle of each bay.
                let gap: Float = 6, n = Swift.max(1, Int((L / gap).rounded()))
                for k in 1..<Swift.max(n, 1) {
                    let a = a0 + L * Float(k) / Float(n)
                    run(alongA: false, at: a, from: b0, to: b1, step: 8, top) { p, q in
                        let s = b.alongX ? float3(1, 0, 0) : float3(0, 0, 1)
                        for (w, y0, y1) in [(Float(0.10), Float(-0.018), Float(0)), (0.012, -0.32, -0.018), (0.10, -0.338, -0.32)] {
                            self.box(simd_min(p, q) - s * w + float3(0, y0, 0), simd_max(p, q) + s * w + float3(0, y1, 0), Finish.paint, Paint.zinc)
                        }
                    }
                }
                pipe(b, run, at: b0 + D * 0.27, a0, a1, top - 0.42, 0.04)
                if D > 9 { duct(b, run, at: b0 + D * 0.73, a0 + 0.8, a1 - 0.8, top - 0.68, 0.3) }
            case .rustic:
                let n = Swift.max(1, Int((L / 2.4).rounded()))
                for k in 0...n {
                    let a = a0 + 0.1 + (L - 0.2) * Float(k) / Float(n)
                    run(alongA: false, at: a, from: b0, to: b1, step: 8, top) { p, q in
                        let s = b.alongX ? float3(0.09, 0, 0) : float3(0, 0, 0.09)
                        self.box(simd_min(p, q) - s - float3(0, 0.24, 0), simd_max(p, q) + s, Finish.planks, Paint.dark, grain: b.alongX ? 2 : 1, top: false)
                    }
                }
            case .shop where bare, .bar where H > 3.2 && b.seed >> 7 & 1 == 0:
                duct(b, run, at: b0 + D * (b.stairAtB1 ? 0.24 : 0.76), a0 + 0.5, a1 - 0.5, top - 0.34, 0.2)
                pipe(b, run, at: b0 + D * (b.stairAtB1 ? 0.4 : 0.6), a0, a1, top - 0.09, 0.025)
            case .office, .lobby, .shop, .hall, .civic, .kitchen:
                // Sprinkler heads and smoke detectors.
                let na = Swift.max(1, Int(L / 4.2)), nb = Swift.max(1, Int(D / 4.2))
                for j in 0..<nb {
                    for i in 0..<na {
                        let a = a0 + (Float(i) + 0.31) * L / Float(na), c = b0 + (Float(j) + 0.23) * D / Float(nb)
                        let p = b.world(a, c, top)
                        if overStairs(a, c) || !stands(p, 0.2) { continue }
                        if (i + j * 3) % 5 == 0 {
                            tube(p, p - float3(0, 0.035, 0), 0.062, 0.05, segs: 9, Finish.paint, Paint.white, ends: true)
                        } else {
                            tube(p, p - float3(0, 0.006, 0), 0.036, 0.036, segs: 6, Finish.steel, Paint.grey, ends: true)
                            tube(p, p - float3(0, 0.045, 0), 0.008, 0.012, segs: 4, Finish.steel, Paint.grey)
                        }
                    }
                }
            default: break
            }
            exits(b, fl, f, y, stands)
            if fl.kind != .warehouse && fl.kind != .kitchen { pictures(b, fl, f, fs, y) { p, mn, mx in stands(p, 0.3) && clear(mn, mx, busy) } }
        }
        rails(b, stands)
    }

    private mutating func lamp(_ k: RoomKind, bare: Bool, _ p: float3, H: Float, alongX: Bool) {
        let down = float3(0, -1, 0)
        switch k {
        case .shop where bare:
            // A batten on two rods.
            let l = alongX ? float3(0.62, 0, 0) : float3(0, 0, 0.62), w = alongX ? float3(0, 0, 0.075) : float3(0.075, 0, 0)
            let c = p + down * 0.42
            for s: Float in [-0.8, 0.8] { tube(p + l * s, c + l * s, 0.005, 0.005, segs: 4, Finish.steel, Paint.grey) }
            box(simd_min(c - l - w, c + l + w), simd_max(c - l - w, c + l + w) + float3(0, 0.05, 0), Finish.paint, Paint.white, bottom: false)
            let e = c + down * 0.028
            box(simd_min(e - l * 0.98 - w * 0.8, e + l * 0.98 + w * 0.8), simd_max(c - l * 0.98 - w * 0.8, c + l * 0.98 + w * 0.8), Finish.lamp, Paint.white, top: false)
        case .home:
            tube(p, p + down * 0.03, 0.155, 0.15, segs: 20, Finish.paint, Paint.bronze, ends: true)
            tube(p + down * 0.03, p + down * 0.075, 0.14, 0.125, segs: 20, Finish.lamp, Paint.white)
            tube(p + down * 0.075, p + down * 0.105, 0.125, 0.07, segs: 20, Finish.lamp, Paint.white, ends: true)
        case .hall, .civic:
            tube(p, p + down * 0.02, 0.27, 0.27, segs: 20, Finish.steel, Paint.grey, ends: true)
            tube(p + down * 0.02, p + down * 0.115, 0.255, 0.255, segs: 20, Finish.lamp, Paint.white, ends: true)
        case .bar, .rustic:
            // A shade on a cord, well over anyone's head.
            let drop = Swift.min(1.0, Swift.max(H - 2.35, 0.3))
            let c = p + down * drop, up = float3(0, 1, 0)
            tube(p, p + down * 0.025, 0.05, 0.05, segs: 12, Finish.paint, Paint.black, ends: true)
            tube(p, c + up * 0.2, 0.004, 0.004, segs: 4, Finish.paint, Paint.black)
            tube(c + up * 0.21, c + up * 0.14, 0.025, 0.04, segs: 14, Finish.steel, Paint.brass, ends: true)
            tube(c + up * 0.15, c, 0.045, 0.19, segs: 22, Finish.paint, k == .bar ? Paint.green : Paint.black)
            tube(c, c + up * 0.14, 0.186, 0.042, segs: 22, Finish.paint, Paint.cream)
            tube(c + up * 0.09, c + up * 0.015, 0.02, 0.042, segs: 12, Finish.lamp, Paint.white, ends: true)
        case .warehouse:
            let c = p + down * Swift.min(1.0, Swift.max(H - 3, 0.35)), up = float3(0, 1, 0)
            tube(p, c + up * 0.34, 0.008, 0.008, segs: 5, Finish.steel, Paint.grey)
            tube(c + up * 0.36, c + up * 0.2, 0.075, 0.09, segs: 14, Finish.paint, Paint.charcoal, ends: true)
            tube(c + up * 0.21, c, 0.1, 0.235, segs: 24, Finish.steel, Paint.zinc)
            tube(c + up * 0.03, c + up * 0.032, 0.218, 0.218, segs: 24, Finish.lamp, Paint.white, ends: true)
        default: break   // Set in the ceiling: drawn on it.
        }
    }

    private typealias Run = (Bool, Float, Float, Float, Float, Float, (float3, float3) -> Void) -> Void

    private mutating func duct(_ b: InteriorBuilding, _ run: Run, at c: Float, _ s: Float, _ e: Float, _ y: Float, _ r: Float) {
        guard e - s > 3 else { return }
        var made: [(float3, float3)] = []
        run(true, c, s, e, 3.0, y) { made.append(($0, $1)) }
        for (p, q) in made {
            let d = simd_normalize(q - p)
            tube(p, q, r, r, segs: 18, Finish.steel, Paint.zinc, ends: true)
            tube(p - d * 0.02, p + d * 0.02, r + 0.012, r + 0.012, segs: 18, Finish.steel, Paint.zinc, ends: true)
            // Hung on a strap, and a grille under it.
            let m = (p + q) * 0.5
            let w = b.alongX ? float3(0, 0, r) : float3(r, 0, 0)
            for k: Float in [-1, 1] { tube(m + w * k, m + w * k + float3(0, r + 0.14, 0), 0.006, 0.006, segs: 4, Finish.steel, Paint.grey) }
            let g = b.alongX ? float3(0.22, 0, 0.07) : float3(0.07, 0, 0.22)
            box(m - g - float3(0, r + 0.02, 0), m + g - float3(0, r - 0.05, 0), Finish.paint, Paint.charcoal, top: false)
        }
    }

    private mutating func pipe(_ b: InteriorBuilding, _ run: Run, at c: Float, _ s: Float, _ e: Float, _ y: Float, _ r: Float) {
        var made: [(float3, float3)] = []
        run(true, c, s, e, 3.0, y) { made.append(($0, $1)) }
        for (p, q) in made {
            tube(p, q, r, r, segs: 10, Finish.paint, Paint.red)
            let m = (p + q) * 0.5, d = simd_normalize(q - p)
            tube(m - d * 0.045, m + d * 0.045, r + 0.012, r + 0.012, segs: 10, Finish.paint, Paint.red, ends: true)
            tube(m, m - float3(0, r + 0.05, 0), 0.01, 0.014, segs: 6, Finish.steel, Paint.brass, ends: true)
        }
    }

    /// Lit signs over the doors out and the doorways between the halves of a floor (not in homes).
    private mutating func exits(_ b: InteriorBuilding, _ fl: InteriorBuilding.Floor, _ f: Int, _ y: Float, _ stands: (float3, Float) -> Bool) {
        guard fl.kind != .home, fl.kind != .rustic else { return }
        func sign(_ p: float3, _ n: float3) {
            guard stands(p, 0.2) else { return }
            let r = float3(abs(n.z), 0, abs(n.x))
            let a = p - r * 0.16 - float3(0, 0.095, 0), c = p + r * 0.16 + float3(0, 0.095, 0) + n * 0.045
            box(simd_min(a, c), simd_max(a, c), Finish.paint, Paint.white)
            let s = float3(n.z, 0, -n.x), q = p + n * 0.0465
            func corner(_ u: Float, _ h: Float) -> CityVertex { v(q + s * u * 0.15 + float3(0, h * 0.085, 0), n, float2(u, h), Finish.exit, Paint.green) }
            quad(corner(-1, -1), corner(1, -1), corner(1, 1), corner(-1, 1))
        }
        if f == 0 {
            let h = y + Swift.min(2.5, b.fh - 0.4) + 0.2
            if b.doors[0] > -1e5 { sign(float3(b.doors[0], h, b.z0), float3(0, 0, 1)) }
            if b.doors[1] > -1e5 { sign(float3(b.doors[1], h, b.z1), float3(0, 0, -1)) }
            if b.doors[2] > -1e5 { sign(float3(b.x0, h, b.doors[2]), float3(1, 0, 0)) }
            if b.doors[3] > -1e5 { sign(float3(b.x1, h, b.doors[3]), float3(-1, 0, 0)) }
        }
        if let d = b.divider, b.fh > 3 {
            let to = b.alongX ? float3(0, 0, 1) : float3(1, 0, 0)
            for a in d.doorways {
                sign(b.world(a, d.b + 0.08, y + 2.42), to)
                sign(b.world(a, d.b - 0.08, y + 2.42), -to)
            }
        }
    }

    /// Pictures between the windows and on the dividing wall.
    private mutating func pictures(_ b: InteriorBuilding, _ fl: InteriorBuilding.Floor, _ f: Int, _ seed: UInt32, _ y: Float,
                                   _ fits: (float3, float3, float3) -> Bool) {
        let posters = CityArt.pictures("poster"), wide = CityArt.pictures("mural")
        guard !posters.isEmpty, !wide.isEmpty else { return }
        let share: Float
        switch fl.kind {
        case .bar: share = 0.7
        case .home: share = 0.5
        case .office, .shop: share = 0.34
        case .lobby, .civic, .hall: share = 0.45
        default: share = 0.25
        }
        var k: UInt32 = 0
        func hang(_ p: float3, _ n: float3, room: Float) {
            k &+= 1
            let d = seed &* 31 &+ k &* 131
            guard here(p), InteriorBuilding.dice(d) < share else { return }
            let tall = fl.kind == .bar || fl.kind == .shop ? InteriorBuilding.dice(d &+ 1) < 0.8 : InteriorBuilding.dice(d &+ 1) < 0.3
            var w: Float = tall ? 0.6 : 1.0, h: Float = tall ? 0.8 : 0.5625
            let scale = Swift.min(1.25, (room - 0.3) / w) * (0.8 + 0.2 * InteriorBuilding.dice(d &+ 2))
            if scale < 0.6 { return }
            w *= scale
            h *= scale
            let c = p + float3(0, 1.62, 0)
            let r = float3(abs(n.z), 0, abs(n.x)) * (w * 0.5 + 0.06) + float3(0, h * 0.5 + 0.06, 0)
            let near = c + n * 0.01, far = c + n * 0.16
            guard fits(c, simd_min(near, far) - r, simd_max(near, far) + r) else { return }
            let list = tall ? posters : wide
            let frames: [(Float, UInt32)] = [(Finish.paint, Paint.black), (Finish.veneer, Paint.plain), (Finish.oak, Paint.plain), (Finish.steel, Paint.brass)]
            picture(c, facing: n, w: w, h: h, art: list[Int(InteriorBuilding.hash(d &+ 3)) % list.count], frame: frames[Int(InteriorBuilding.hash(seed) % 4)])
        }
        let st = b.style
        for side in 0..<4 {
            let xWall = side < 2
            let mid = xWall ? (b.x0 + b.x1) * 0.5 : (b.z0 + b.z1) * 0.5, half = xWall ? (b.x1 - b.x0) * 0.5 : (b.z1 - b.z0) * 0.5
            let n = [float3(0, 0, 1), float3(0, 0, -1), float3(1, 0, 0), float3(-1, 0, 0)][side]
            func at(_ s: Float) -> float3 { xWall ? float3(s, y, side == 0 ? b.z0 : b.z1) : float3(side == 2 ? b.x0 : b.x1, y, s) }
            let rows = Int(xWall ? b.rows.x : b.rows.y)
            let door = f == 0 && b.doors[side] > -1e5 ? b.doors[side] : nil
            func hangAt(_ s: Float, _ room: Float) {
                if let d = door, abs(s - d) < 1.5 { return }
                let p = at(s), q = b.alongX ? float2(p.x, p.z) : float2(p.z, p.x)
                if let z = b.stairs, q.x > z.a0 - 0.5, q.x < z.a1 + 0.5, q.y > z.b0 - 0.5, q.y < z.b1 + 0.5 { return }
                hang(p, n, room: room)
            }
            if st.ww > 0, f < b.windowFloors, rows >= 0 {
                let pier = st.sp - st.ww
                if rows > 0 { for i in -rows..<rows { hangAt(mid + (Float(i) + 0.5) * st.sp, pier) } }
                let end = half - Float(rows) * st.sp - st.ww * 0.5
                if end > 0.9 { for s: Float in [-1, 1] { hangAt(mid + s * (half - end * 0.5), end) } }
            } else {
                let n = Swift.max(1, Int(half * 2 / 2.6))
                for i in 0..<n { hangAt(mid - half + (Float(i) + 0.5) * half * 2 / Float(n), 2) }
            }
        }
        if let d = b.divider {
            let to = b.alongX ? float3(0, 0, 1) : float3(1, 0, 0)
            let n = Swift.max(1, Int((d.end - d.start) / 2.2))
            for i in 0..<n {
                let a = d.start + (Float(i) + 0.5) * (d.end - d.start) / Float(n)
                if d.doorways.contains(where: { abs($0 - a) < 1.5 }) { continue }
                hang(b.world(a, d.b + 0.08, y), to, room: 1.8)
                hang(b.world(a, d.b - 0.08, y), -to, room: 1.8)
            }
        }
    }

    /// A handrail up each flight, on thin balusters where the flight is open and on brackets where it is against the wall.
    private mutating func rails(_ b: InteriorBuilding, _ stands: (float3, Float) -> Bool) {
        guard let s = b.stairs, b.flights > 0 else { return }
        let wall = b.stairAtB1 ? s.b1 : s.b0, into: Float = b.stairAtB1 ? -1 : 1
        let run = Float(b.steps) * b.tread
        for j in 0..<b.flights {
            let kind = b.floors[Swift.min(j, b.storeys - 1)].kind
            let wood = kind == .home || kind == .bar || kind == .rustic || kind == .hall
            let even = j % 2 == 0
            let y = b.base + Float(j) * b.fh
            let lane = even ? wall : wall + into * 1.2   // its side nearer the wall
            /// Height of the nosings at `u` metres along from its foot.
            func rise(_ u: Float) -> Float { b.rise + u / b.tread * b.rise }
            func point(_ u: Float, _ c: Float, _ up: Float) -> float3 {
                b.world(even ? b.flightStart + u : b.flightStart + run - u, c, y + Swift.min(rise(u), b.fh) + up)
            }
            for open in [false, true] {
                let c = open ? lane + into * 1.16 : lane + into * (even ? 0.07 : 0.04)
                let mid = point(run * 0.5, c, 0.5)
                if !stands(mid, 0.6) { continue }
                let bracketed = !open && even
                let r0 = point(bracketed ? 0 : 0.06, c, 0.9), r1 = point(run - 0.3, c, 0.9)
                tube(r0, r1, 0.024, 0.024, segs: 10, wood ? Finish.veneer : Finish.steel, wood ? Paint.plain : Paint.grey, ends: true)
                if bracketed {
                    for k in 0..<4 {
                        let u = 0.3 + (run - 0.9) * Float(k) / 3
                        let p = point(u, c, 0.88)
                        tube(p, b.world(even ? b.flightStart + u : b.flightStart + run - u, lane, p.y - 0.06), 0.007, 0.007, segs: 5, Finish.steel, Paint.grey)
                    }
                } else {
                    tube(point(0.06, c, -b.rise * 1.2), r0 + float3(0, 0.03, 0), 0.026, 0.026, segs: 10, wood ? Finish.veneer : Finish.steel, wood ? Paint.plain : Paint.black, ends: true)
                    tube(point(run - 0.3, c, -0.05), r1 + float3(0, 0.03, 0), 0.026, 0.026, segs: 10, wood ? Finish.veneer : Finish.steel, wood ? Paint.plain : Paint.black, ends: true)
                    for k in stride(from: 1, to: b.steps - 1, by: 1) {
                        let u = (Float(k) + 0.5) * b.tread
                        let foot = b.world(even ? b.flightStart + u : b.flightStart + run - u, c, y + Float(k + 1) * b.rise - 0.01)
                        tube(foot, float3(foot.x, point(u, c, 0.9).y, foot.z), 0.0065, 0.0065, segs: 4, Finish.paint, Paint.black)
                    }
                }
            }
        }
    }

    // MARK: the plain blocks, as furniture

    /// A plain block of furniture as a piece that suits the room: the same size to the centimetre.
    mutating func furniture(_ mn: float3, _ mx: float3, metal: Bool, _ kind: RoomKind) {
        let d = InteriorBuilding.hash(UInt32(truncatingIfNeeded: Int(mn.x * 50)) &* 73 &+ UInt32(truncatingIfNeeded: Int(mn.z * 50)) &* 179)
        switch kind {
        case .warehouse, .rustic:
            if metal { cabinet(mn, mx, body: (Finish.paint, [Paint.red, Paint.navy, Paint.charcoal, Paint.orange][Int(d % 4)]), front: nil, top: (Finish.steel, Paint.grey), rows: 5, cell: 0.75, pull: 2) }
            else { crate(mn, mx) }
        case .kitchen:
            cabinet(mn, mx, body: (Finish.steel, Paint.grey), front: nil, top: (Finish.steel, Paint.zinc), rows: 1, cell: 0.6, pull: 1)
        case .shop, .bar:
            if metal { cabinet(mn, mx, body: (Finish.paint, [Paint.charcoal, Paint.sage, Paint.navy][Int(d % 3)]), front: nil, top: (Finish.veneer, Paint.plain), rows: 1, cell: 0.6, pull: 1) }
            else { cabinet(mn, mx, body: (Finish.bead, [Paint.cream, Paint.sage, Paint.navy][Int(d % 3)]), front: nil, top: (Finish.oak, Paint.plain), rows: 0, cell: 1, pull: 0) }
        case .home, .hall:
            if metal { cabinet(mn, mx, body: (Finish.paint, [Paint.cream, Paint.sage, Paint.navy, Paint.white][Int(d % 4)]), front: nil, top: (Finish.oak, Paint.plain), rows: 1, cell: 0.5, pull: 3) }
            else { cabinet(mn, mx, body: (Finish.veneer, Paint.plain), front: nil, top: (Finish.veneer, Paint.plain), rows: 4, cell: 0.85, pull: 3) }
        case .office, .lobby, .civic:
            if metal { cabinet(mn, mx, body: (Finish.paint, [Paint.putty, Paint.charcoal, Paint.white, Paint.grey][Int(d % 4)]), front: nil, top: nil, rows: Swift.max(2, Int(((mx.y - mn.y) / 0.36).rounded())), cell: 0.9, pull: 2) }
            else { cabinet(mn, mx, body: (Finish.oak, Paint.plain), front: (Finish.paint, Paint.white), top: (Finish.oak, Paint.plain), rows: 1, cell: 0.5, pull: 1) }
        }
    }

    /// Drawers or doors on its long sides, a top, and a plinth set back a little. `pull`: 0 none, 1 a bar, 2 a long lip,
    /// 3 a knob.
    private mutating func cabinet(_ mn: float3, _ mx: float3, body: (Float, UInt32), front: (Float, UInt32)?, top: (Float, UInt32)?, rows: Int, cell: Float, pull: Int) {
        let s = mx - mn
        let alongX = s.x >= s.z
        let lift: Float = 0.07, lid: Float = top == nil ? 0 : 0.032, skin: Float = rows > 0 ? 0.018 : 0.012
        let ex = alongX ? float3(0.004, 0, skin) : float3(skin, 0, 0.004)
        box(mn + float3(0.03, 0, 0.03), float3(mx.x - 0.03, mn.y + lift, mx.z - 0.03), Finish.paint, Paint.black, bottom: false, top: false)
        box(mn + ex + float3(0, lift, 0), mx - ex - float3(0, lid, 0), body.0, body.1, top: top == nil)
        if let t = top { box(float3(mn.x, mx.y - lid, mn.z), mx, t.0, t.1, grain: alongX ? 1 : 2) }
        guard rows > 0 else { return }
        let long = (alongX ? s.x : s.z) - 0.008, cols = Swift.max(1, Int((long / cell).rounded()))
        let y0 = mn.y + lift + 0.004, y1 = mx.y - lid - 0.006, g: Float = 0.003
        let f = front ?? body
        for side in 0..<2 {
            for c in 0..<cols {
                for r in 0..<rows {
                    let u0 = 0.004 + long * Float(c) / Float(cols) + g, u1 = 0.004 + long * Float(c + 1) / Float(cols) - g
                    let v0 = y0 + (y1 - y0) * Float(r) / Float(rows) + g, v1 = y0 + (y1 - y0) * Float(r + 1) / Float(rows) - g
                    // From the wall of the body out to the block's own face.
                    func put(_ a0: Float, _ a1: Float, _ h0: Float, _ h1: Float, _ d0: Float, _ d1: Float, _ fin: Float, _ p: UInt32, _ grain: Int) {
                        let lo = side == 0 ? d0 : (alongX ? s.z : s.x) - d1, hi = side == 0 ? d1 : (alongX ? s.z : s.x) - d0
                        let a = alongX ? float3(mn.x + a0, h0, mn.z + lo) : float3(mn.x + lo, h0, mn.z + a0)
                        let b = alongX ? float3(mn.x + a1, h1, mn.z + hi) : float3(mn.x + hi, h1, mn.z + a1)
                        box(a, b, fin, p, grain: grain)
                    }
                    put(u0, u1, v0, v1, 0.005, skin + 0.002, f.0, f.1, rows > 1 ? (alongX ? 1 : 2) : 0)
                    let um = (u0 + u1) * 0.5, vm = (v0 + v1) * 0.5
                    switch pull {
                    case 1:
                        let at = c % 2 == 0 ? u1 - 0.05 : u0 + 0.05
                        put(at - 0.006, at + 0.006, v1 - 0.26, v1 - 0.08, 0, 0.006, Finish.steel, Paint.grey, 0)
                    case 2: put(um - (u1 - u0) * 0.22, um + (u1 - u0) * 0.22, v1 - 0.045, v1 - 0.03, 0, 0.006, Finish.steel, Paint.grey, 0)
                    case 3:
                        let edge: Float = rows == 1 ? (c % 2 == 0 ? 0.42 : -0.42) : 0
                        let knobs: [Float] = u1 - u0 > 0.6 ? [-0.25, 0.25] : [edge]
                        for k in knobs {
                            put(um + k * (u1 - u0) - 0.013, um + k * (u1 - u0) + 0.013, vm - 0.013, vm + 0.013, 0, 0.006, Finish.steel, Paint.brass, 0)
                        }
                    default: break
                    }
                }
            }
        }
    }

    /// A crate: planks inside a frame of battens, one across the corner.
    private mutating func crate(_ mn: float3, _ mx: float3) {
        let t: Float = 0.022, w: Float = 0.09
        box(mn + float3(t, 0, t), mx - float3(t, t, t), Finish.planks, Paint.plain, bottom: false)
        let s = mx - mn
        for xFace in [true, false] {
            let long = xFace ? s.x : s.z, deep = xFace ? s.z : s.x
            for d: Float in [0, deep - t] {
                func bat(_ a0: Float, _ a1: Float, _ y0: Float, _ y1: Float, _ grain: Int) {
                    let a = xFace ? float3(mn.x + a0, mn.y + y0, mn.z + d) : float3(mn.x + d, mn.y + y0, mn.z + a0)
                    let b = xFace ? float3(mn.x + a1, mn.y + y1, mn.z + d + t) : float3(mn.x + d + t, mn.y + y1, mn.z + a1)
                    box(a, b, Finish.planks, Paint.plain, grain: grain)
                }
                let e = xFace ? 0 : t   // the long faces' posts cover the corners
                bat(e, e + w, 0, s.y, 0)
                bat(long - w - e, long - e, 0, s.y, 0)
                bat(w + e, long - w - e, 0, w, xFace ? 1 : 2)
                bat(w + e, long - w - e, s.y - w, s.y, xFace ? 1 : 2)
                if long > 1.5 { bat(long * 0.5 - w * 0.5, long * 0.5 + w * 0.5, w, s.y - w, 0) }
            }
        }
        for k in 0..<2 {
            let z0 = mn.z + (k == 0 ? 0 : s.z - w)
            box(float3(mn.x, mx.y - t, z0), float3(mx.x, mx.y, z0 + w), Finish.planks, Paint.plain, grain: 1)
        }
    }
}

extension CityMesher {
    /// The rooms' dressing in one chunk, added to its mesh.
    func dressRooms(chunk: Int, down: PartBits, fallen: Bool, into m: inout CityMeshData) {
        guard !InteriorField.off, let all = city.interiors else { return }
        let list = all.inChunk(chunk)
        guard !list.isEmpty else { return }
        let c = city.chunks[chunk]
        let x0 = Float(chunk % city.chunksPerSide) * CityModel.chunkSize - city.half, z0 = Float(chunk / city.chunksPerSide) * CityModel.chunkSize - city.half
        var d = InteriorDressing(x0: x0, z0: z0, x1: x0 + CityModel.chunkSize, z1: z0 + CityModel.chunkSize)
        swap(&d.m, &m)
        for k in list {
            let b = all.buildings[Int(k)]
            var busy: [AABB] = [], gone: [AABB] = [], left: [AABB] = []
            for i in c.boxes {
                let q = city.boxes[i]
                guard q.min.x < b.x1, q.max.x > b.x0, q.min.z < b.z1, q.max.z > b.z0, q.flags & CityBox.shell == 0 else { continue }
                if fallen, down.has(box: q.part) { continue }
                busy.append(AABB(min: q.min, max: q.max))
            }
            // What has come down of it, and what hasn't: all of it, not only what is listed in this chunk (a box is listed
            // where its middle is, and a ceiling reaches over into the next).
            if fallen, let s = city.structure, let bi = s.building(at: float3((b.x0 + b.x1) * 0.5, b.base + 1, (b.z0 + b.z1) * 0.5), margin: 0.5),
               s.buildings[Int(bi)].parts.contains(where: { down.contains($0) }) {
                for (id, boxes) in s.boxes(of: bi, in: city) {
                    let isDown = down.contains(id)
                    for i in boxes {
                        let q = city.boxes[Int(i)]
                        if PartID.isRider(q.part) || q.flags & CityBox.shell != 0 { continue }
                        if isDown { gone.append(AABB(min: q.min - 0.02, max: q.max + 0.02)) } else { left.append(AABB(min: q.min, max: q.max)) }
                    }
                }
            }
            for i in c.props {
                let p = city.props[i].position
                if p.x > b.x0, p.x < b.x1, p.z > b.z0, p.z < b.z1 { busy.append(AABB(min: p - float3(0.55, 0.1, 0.55), max: p + float3(0.55, 2.2, 0.55))) }
            }
            d.dress(b, busy: busy, gone: gone, left: left)
        }
        swap(&d.m, &m)
    }
}

extension CityMesher {
    /// Tells the shader about a box that stands in a room (`roomThing`, Interiors.msl): in the two numbers facades use,
    /// where each of its faces starts and how far it goes, across and up; and over its facade's style, what it is (1 a
    /// thing, 2 a row of goods, 3 a row of books) and a number from 0 to 3 to tell it from the next.
    func stampThing(_ b: CityBox, from first: Int, _ m: inout CityMeshData) {
        let k = Interiors.key(b.min)
        let what = 1 + UInt32(city.interiors?.goods[k] ?? 0) + (InteriorBuilding.hash(UInt32(truncatingIfNeeded: k.x &* 31 &+ k.y &* 101 &+ k.z)) & 3) << 2
        for i in first..<m.vertices.count { m.vertices[i].info |= what << 20 }
        guard b.shape == .box, simd_reduce_max(b.max - b.min) < 7.9 else { return }
        /// Both ends in 512ths of a metre: the start, eight metres round, and over it the length. A float holds it exactly.
        func pack(_ a: Float, _ b: Float) -> Float {
            let lo = Int((Swift.min(a, b) * 512).rounded()), hi = Int((Swift.max(a, b) * 512).rounded())
            return Float((lo & 4095) | Swift.max(hi - lo, 1) << 12)
        }
        for q in stride(from: first, to: m.vertices.count - 3, by: 4) {   // (a box is all quads)
            let p = m.vertices[q], r = m.vertices[q + 2]
            let w = pack(p.u, r.u), h = pack(p.v, r.v)
            for i in q..<(q + 4) {
                m.vertices[i].fw = w
                m.vertices[i].fh = h
            }
        }
    }
}
