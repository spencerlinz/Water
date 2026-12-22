import Foundation
import Metal
import simd

/// The small things that grow and lie on the big map's ground, for `GrassField`: wildflowers in drifts, reeds and sedge on
/// the banks, weeds at the foot of walls and in the paving, leaves, twigs and acorns under the trees, pebbles on bare
/// ground. Decoration only: small, never solid, and the same for everyone, each placed by hashing where it stands.
///
/// Each kind is a little mesh made here, its colours in its vertices (`Shaders/Gfx/Plants.msl`). What stands in each 4 m
/// tile is worked out the first time the eye comes near it, and kept.
final class PlantField {
    enum Kind: Int, CaseIterable {
        case bluebonnet, paintbrush, blanket, daisy, leaves, twig, pebbles, reeds, sedge, straw, weed, tallWeed
        /// How far off it is drawn, metres, and where its lighter mesh takes over.
        var range: Float {
            switch self {
            case .bluebonnet, .paintbrush, .blanket, .daisy: return 48
            case .leaves: return 34
            case .twig, .pebbles: return 26
            case .reeds: return 70
            case .sedge, .straw, .tallWeed: return 60
            case .weed: return 40
            }
        }
        var near: Float { self == .reeds ? 22 : self == .leaves ? 11 : blooms ? 3.5 : 9 }
        /// The flowers have a third mesh, of a few triangles, from here on.
        var mid: Float { blooms ? 20 : .infinity }
        var blooms: Bool { rawValue <= Kind.daisy.rawValue }
        var lies: Bool { self == .leaves || self == .twig || self == .pebbles }
    }

    /// Each kind's distances, by kind. One closure for all three: given one each in a single `let`, the optimised build
    /// used the first one's for them all.
    private static let distances: [(range: Float, near: Float, mid: Float)] = Kind.allCases.map { ($0.range, $0.near, $0.mid) }
    private static let lying: [Bool] = Kind.allCases.map { $0.lies }
    private static let far = distances.reduce(0) { Swift.max($0, $1.range) }

    private struct VertexGPU { var px, py, pz, nx, ny, nz: Float; var color: UInt32; var sway: Float }
    private struct InstanceGPU { var posScale, info: float4 }
    private struct Mesh { let vb: MTLBuffer, ib: MTLBuffer, count: Int }

    private let device: MTLDevice
    private let city: CityModel
    private var pPlant: MTLRenderPipelineState!
    private var meshes: [[Mesh]] = []       // by kind, then level
    private var field: [UInt8] = []
    /// Weeds at the foot of walls and along the paving's edges, by tile: found off the render thread.
    private var wallWeeds: [Int32: [float3]] = [:]
    private var tiles: [Int32: [[InstanceGPU]]] = [:]
    private struct Draw { let kind: Int, level: Int, buffer: MTLBuffer, offset: Int, count: Int }
    private var draws: [Draw] = []
    private(set) var triangles = 0
    private let side: Int

    init?(device: MTLDevice, library: MTLLibrary, city: CityModel) {
        self.device = device
        self.city = city
        side = Int((Float(city.coverSize) / GrassField.tile).rounded(.up))
        guard let p = GrassField.pipeline(device, library, "plant_vs", "blade_fs") else { return nil }
        pPlant = p
        for k in Kind.allCases {
            var levels: [Mesh] = []
            for lod in 0..<(k.blooms ? 3 : 2) {
                var m = Shape(seed: UInt64(k.rawValue) &* 977 &+ 5)
                PlantField.make(k, lod, &m)
                guard !m.idx.isEmpty, let vb = device.makeBuffer(bytes: m.v, length: m.v.count * MemoryLayout<VertexGPU>.stride, options: .storageModeShared),
                      let ib = device.makeBuffer(bytes: m.idx, length: m.idx.count * 2, options: .storageModeShared) else { return nil }
                levels.append(Mesh(vb: vb, ib: ib, count: m.idx.count))
            }
            meshes.append(levels)
        }
    }

    // MARK: the meshes

    private struct Shape {
        var v: [VertexGPU] = []
        var idx: [UInt16] = []
        var r: SplitMix
        init(seed: UInt64) { r = SplitMix(seed) }

        static func pack(_ c: float3, _ a: Float) -> UInt32 {
            func b(_ x: Float) -> UInt32 { UInt32(simd_clamp(x, 0, 1) * 255 + 0.5) }
            return b(c.x.squareRoot()) | b(c.y.squareRoot()) << 8 | b(c.z.squareRoot()) << 16 | b(a) << 24
        }
        @discardableResult
        mutating func vert(_ p: float3, _ n: float3, _ c: float3, through: Float = 0.6, sway: Float = 1) -> UInt16 {
            let m = length(n) > 1e-5 ? normalize(n) : float3(0, 1, 0)
            v.append(VertexGPU(px: p.x, py: p.y, pz: p.z, nx: m.x, ny: m.y, nz: m.z, color: Shape.pack(c, through), sway: sway))
            return UInt16(v.count - 1)
        }
        mutating func tri(_ a: UInt16, _ b: UInt16, _ c: UInt16) { idx += [a, b, c] }

        /// A leaf or petal: from `a`, along `d`, `w` wide at its middle, `drop` bent down (or up) by its end.
        mutating func leaf(_ a: float3, _ d: float3, _ w: Float, bend: float3 = .zero, up: float3 = float3(0, 1, 0), from c0: float3, to c1: float3,
                           through: Float = 0.6, segs: Int = 2, widest: Float = 0.5, sway: Float = 1) {
            let side = normalize(cross(d, abs(normalize(d).y) > 0.95 ? float3(1, 0, 0) : up)) * (w * 0.5)
            var prev: (UInt16, UInt16)?
            for k in 0...segs {
                let t = Float(k) / Float(segs)
                let p = a + d * t + bend * (t * t)
                let tan = d + bend * (2 * t)
                let n = cross(side, tan)
                let wide = t < widest ? 0.35 + 0.65 * sin(t / widest * .pi / 2) : cos((t - widest) / (1 - widest) * .pi / 2)
                let c = c0 + (c1 - c0) * t
                if k == segs {
                    let i = vert(p, n, c, through: through, sway: sway)
                    if let q = prev { tri(q.0, q.1, i) }
                } else {
                    let i = vert(p - side * wide, n + side * 14, c, through: through, sway: sway), j = vert(p + side * wide, n - side * 14, c, through: through, sway: sway)
                    if let q = prev { tri(q.0, q.1, i); tri(q.1, j, i) }
                    prev = (i, j)
                }
            }
        }
        /// A stem or stick: three-sided, from `a` to `b`.
        mutating func stick(_ a: float3, _ b: float3, _ ra: Float, _ rb: Float, _ c: float3, sides: Int = 3, through: Float = 0.1, sway: Float = 1) {
            let d = normalize(b - a)
            let u = normalize(cross(d, abs(d.y) > 0.9 ? float3(1, 0, 0) : float3(0, 1, 0))), w = cross(d, u)
            let base = UInt16(v.count)
            for (p, r) in [(a, ra), (b, rb)] {
                for k in 0..<sides {
                    let t = Float(k) / Float(sides) * 2 * .pi
                    let n = u * cos(t) + w * sin(t)
                    vert(p + n * r, n, c, through: through, sway: sway)
                }
            }
            for k in 0..<UInt16(sides) {
                let m = (k + 1) % UInt16(sides), s = UInt16(sides)
                tri(base + k, base + m, base + s + k)
                tri(base + m, base + s + m, base + s + k)
            }
        }
        /// A pebble, bud or acorn: an eight-sided lump.
        mutating func lump(_ p: float3, _ s: float3, _ c: float3, top: float3? = nil, sway: Float = 0) {
            let base = UInt16(v.count)
            let dirs = [float3(1, 0, 0), float3(0, 0, 1), float3(-1, 0, 0), float3(0, 0, -1), float3(0, 1, 0), float3(0, -1, 0)]
            for d in dirs { vert(p + d * s, d, d.y > 0.5 ? (top ?? c * 1.15) : c * (d.y < -0.5 ? 0.6 : 1), through: 0, sway: sway) }
            for k in 0..<UInt16(4) {
                let m = (k + 1) % 4
                tri(base + k, base + m, base + 4)
                tri(base + m, base + k, base + 5)
            }
        }
    }

    private static let green = float3(0.085, 0.135, 0.035), stemGreen = float3(0.12, 0.155, 0.055)

    private static func make(_ kind: Kind, _ lod: Int, _ m: inout Shape) {
        let full = lod == 0, least = lod == 2
        func ring(_ t: Float) -> float3 { float3(cos(t), 0, sin(t)) }
        switch kind {
        case .bluebonnet:
            // Two or three spikes of blue florets, white at the tip, over hand-shaped leaves.
            for s in 0..<3 {
                let lean = ring(Float(s) * 2.3 + 0.4) * (s == 0 ? 0.015 : 0.075), h: Float = [0.29, 0.235, 0.205][s]
                let foot = lean * 0.25, tip = foot + lean + float3(0, h, 0)
                if least { m.leaf(foot, tip - foot, 0.006, from: stemGreen, to: stemGreen, segs: 1) } else { m.stick(foot, tip, 0.0022, 0.0012, stemGreen) }
                let rings = [12, 7, 4][lod], per = [4, 4, 3][lod]
                for i in 0..<rings {
                    let t = Float(i) / Float(rings - 1)
                    let p = foot + (tip - foot) * (0.53 + 0.47 * t)
                    let size: Float = [0.0165, 0.021, 0.031][lod] * (1 - 0.62 * t * t)
                    // The youngest, at the tip, still white; a fleck of it on the banner of some below.
                    let young = smoothstep(0.84, 1.0, t)
                    for k in 0..<per {
                        let d = ring(Float(k) / Float(per) * 2 * .pi + Float(i) * 2.4)
                        let deep = float3(0.030, 0.042, 0.250), pale = float3(0.078, 0.100, 0.400), white = float3(0.50, 0.51, 0.47)
                        let c1 = deep + (pale - deep) * (k % 2 == 0 ? 0.2 : 0.9)
                        let c0 = full ? deep + (white - deep) * ((i + k) % 4 == 0 ? 0.4 : 0) : (deep + c1) * 0.5
                        m.leaf(p, d * size * (1 - 0.35 * young) + float3(0, size * (0.75 + 0.5 * t), 0), size * (least ? 4.2 : full ? 1.1 : 3.9), bend: d * size * 0.25 + float3(0, -size * (0.85 - 0.5 * t), 0),
                               from: c0 + (white - c0) * young, to: c1 + (white - c1) * young, through: 0.5, segs: full ? 2 : 1, widest: 0.62)
                    }
                }
            }
            for k in 0..<[7, 4, 3][lod] {
                let d = ring(Float(k) * 2.4), a = float3(0, 0.03 + 0.02 * Float(k % 4), 0), hub = a + d * 0.055 + float3(0, 0.03, 0)
                if least { m.leaf(a, d * 0.085 + float3(0, 0.035, 0), 0.05, from: green, to: green * 1.2, segs: 1); continue }
                m.stick(a, hub, 0.0012, 0.0010, stemGreen)
                for q in 0..<(full ? 5 : 3) {
                    let e = ring(Float(k) * 2.4 + (Float(q) - (full ? 2 : 1)) * (full ? 0.75 : 1.2))
                    m.leaf(hub, e * 0.034 + float3(0, 0.008, 0), full ? 0.011 : 0.022, from: green, to: green * 1.25, segs: full ? 2 : 1)
                }
            }
        case .paintbrush:
            for s in 0..<(least ? 2 : 3) {
                let lean = ring(Float(s) * 2.1) * (s == 0 ? 0.01 : 0.06), h: Float = [0.30, 0.25, 0.27][s]
                let tip = lean + float3(0, h, 0)
                if least { m.leaf(lean * 0.2, tip - lean * 0.2, 0.006, from: stemGreen, to: stemGreen, segs: 1) } else { m.stick(lean * 0.2, tip, 0.0022, 0.0016, float3(0.16, 0.12, 0.05)) }
                let bracts = [38, 18, 9][lod]
                for i in 0..<bracts {
                    let t = Float(i) / Float(bracts - 1)
                    let p = lean * (0.6 + 0.4 * t) + float3(0, h * (0.62 + 0.38 * t), 0), d = ring(Float(i) * 2.4)
                    let l: Float = 0.032 * (1 - 0.35 * t)
                    m.leaf(p, d * l * (0.75 - 0.4 * t) + float3(0, l * 0.85, 0), [0.0085, 0.060, 0.115][lod], bend: d * l * 0.18, from: full ? float3(0.17, 0.10, 0.03) : float3(0.46, 0.090, 0.022), to: float3(i % 5 == 0 ? 0.60 : 0.56, i % 5 == 0 ? 0.13 : 0.050, 0.020), through: 0.6, segs: full ? 2 : 1, widest: 0.7)
                }
                for i in 0..<[8, 4, 1][lod] {
                    m.leaf(lean * 0.4 + float3(0, h * (0.1 + 0.06 * Float(i)), 0), ring(Float(i) * 2.4) * 0.03 + float3(0, 0.025, 0), 0.006, from: green, to: green, segs: 1)
                }
            }
        case .blanket, .daisy:
            // Heads of petals round a button, on thin stems from a tuft of leaves.
            let warm = kind == .blanket
            let heads = warm ? (least ? 2 : 3) : [7, 6, 4][lod]
            for s in 0..<heads {
                let a = Float(s) * 2.4 + 0.5
                let h: Float = warm ? 0.27 + 0.05 * Float(s % 3) - 0.03 : 0.13 + 0.03 * Float(s % 3)
                let at = ring(a) * (warm ? 0.05 + 0.03 * Float(s) : 0.035 + 0.014 * Float(s)) + float3(0, h, 0)
                if least { m.leaf(ring(a) * 0.01, at - ring(a) * 0.01, 0.004, from: stemGreen, to: stemGreen, segs: 1) } else { m.stick(ring(a) * 0.01, at, 0.0016, 0.0012, stemGreen) }
                let face = normalize(float3(cos(a) * 0.35, 1, sin(a) * 0.35))
                let u = normalize(cross(face, float3(0, 0, 1))), w = cross(face, u)
                let petals = full ? (warm ? 13 : 9) : least ? 5 : 8, R: Float = warm ? 0.026 : 0.0145
                for k in 0..<petals {
                    let t = Float(k) / Float(petals) * 2 * .pi
                    let d = u * cos(t) + w * sin(t)
                    m.leaf(at + d * R * 0.2, d * R + face * R * 0.12, R * [0.5, 2.5, 4.0][lod], bend: face * (-R * 0.3), up: face,
                           from: warm ? (full ? float3(0.36, 0.022, 0.012) : float3(0.60, 0.20, 0.020)) : float3(0.62, 0.62, 0.58), to: warm ? float3(0.78, 0.42, 0.03) : float3(0.72, 0.72, 0.68), through: 0.5, segs: full ? 2 : 1, widest: 0.72)
                }
                if !least { m.lump(at + face * R * 0.1, float3(R * 0.36, R * 0.28, R * 0.36), warm ? float3(0.13, 0.03, 0.014) : float3(0.55, 0.32, 0.02), sway: 1) }
            }
            for k in 0..<[11, 6, 3][lod] {
                let d = ring(Float(k) * 2.4)
                m.leaf(d * 0.01, d * 0.07 + float3(0, warm ? 0.05 : 0.035, 0), full ? 0.012 : 0.03, bend: float3(0, -0.03, 0), from: green * 0.8, to: green * 1.2, segs: full ? 2 : 1)
            }
        case .leaves:
            // Live oak and elm leaves in a loose drift, curled as they dried; an acorn or two.
            for k in 0..<(full ? 26 : 11) {
                let a = Float(k) * 2.4, r = 0.40 * (Float(k) + 0.4).squareRoot() / (full ? 5.1 : 3.4) * m.r.range(0.7, 1.3)
                let l = m.r.range(0.036, 0.066) * (full ? 1 : 1.25), t = m.r.range(0, 6.283)
                let p = ring(a) * r + float3(0, m.r.range(0.004, 0.016), 0)
                let roll = m.r.float()
                let c = roll < 0.45 ? float3(0.150, 0.093, 0.050) : roll < 0.75 ? float3(0.100, 0.064, 0.038) : roll < 0.92 ? float3(0.225, 0.160, 0.088) : float3(0.150, 0.150, 0.045)
                m.leaf(p, ring(t) * l + float3(0, m.r.range(-0.002, 0.014), 0), l * (full ? 0.42 : 0.7), bend: float3(0, m.r.range(-0.006, 0.014), 0), from: c * 0.8, to: c * 1.15,
                       through: 0.12, segs: full ? 3 : 1, widest: 0.45, sway: 0)
            }
            if full {
                for k in 0..<2 {
                    let p = ring(Float(k) * 2.6 + 1) * 0.17 + float3(0, 0.007, 0)
                    m.lump(p, float3(0.011, 0.007, 0.007), float3(0.12, 0.062, 0.022))
                    m.lump(p + float3(0.008, 0.001, 0), float3(0.005, 0.008, 0.008), float3(0.17, 0.125, 0.075))
                }
            }
        case .twig:
            let c = float3(0.135, 0.108, 0.082)
            var p = float3(-0.17, 0.008, 0)
            for k in 0..<4 {
                let q = p + float3(0.085, m.r.range(-0.002, 0.007), m.r.range(-0.028, 0.028))
                m.stick(p, q, 0.0062 - Float(k) * 0.0012, 0.0050 - Float(k) * 0.0012, c, sides: full ? 5 : 3, through: 0, sway: 0)
                if full && k > 0 { m.stick(q, q + float3(m.r.range(0.03, 0.07), 0.012, m.r.range(-0.075, 0.075)), 0.0028, 0.0014, c * 1.1, through: 0, sway: 0) }
                p = q
            }
        case .pebbles:
            for k in 0..<(full ? 8 : 4) {
                let s = m.r.range(0.010, 0.034) * (k == 0 ? 1.5 : 1)
                let g = m.r.range(0.8, 1.2)
                m.lump(ring(Float(k) * 2.4) * m.r.range(0.03, 0.34) + float3(0, s * 0.2, 0), float3(s * m.r.range(0.9, 1.4), s * 0.6, s), float3(0.34, 0.30, 0.235) * g)
            }
        case .reeds:
            // Cattails and cane at the water's edge.
            for k in 0..<(full ? 22 : 11) {
                let d = ring(Float(k) * 2.4), r = 0.34 * (Float(k) / 22).squareRoot()
                let h = m.r.range(0.75, 1.30), out = m.r.range(0.10, 0.42)
                let c = m.r.float() < 0.25 ? float3(0.27, 0.215, 0.105) : float3(0.090, 0.135, 0.042) * m.r.range(0.8, 1.25)
                m.leaf(d * r - float3(0, 0.2, 0), d * out * 0.35 + float3(0, h + 0.2, 0), full ? 0.018 : 0.034, bend: d * out * 0.65 + float3(0, -h * 0.12 - out * 0.3, 0),
                       up: float3(d.z, 0, -d.x), from: c * 0.8, to: c * 1.2, segs: full ? 5 : 2, widest: 0.35)
            }
            for k in 0..<(full ? 4 : 2) {
                let d = ring(Float(k) * 1.9 + 0.7) * 0.16, h = m.r.range(1.05, 1.35)
                let top = d * 1.5 + float3(0, h, 0)
                m.stick(d - float3(0, 0.2, 0), top, full ? 0.006 : 0.011, full ? 0.005 : 0.009, float3(0.13, 0.155, 0.055))
                m.stick(top, top + float3(0, 0.15, 0), 0.012, 0.011, float3(0.062, 0.032, 0.017), sides: full ? 6 : 3)
                m.stick(top + float3(0, 0.15, 0), top + float3(0, 0.23, 0), 0.0022, 0.001, float3(0.26, 0.20, 0.09))
            }
        case .sedge, .straw:
            let dry = kind == .straw
            for k in 0..<(full ? 34 : 13) {
                let d = ring(Float(k) * 2.4), h = m.r.range(0.24, 0.46) * (dry ? 0.75 : 1), out = m.r.range(0.10, 0.36)
                let c = m.r.float() < (dry ? 0.8 : 0.2) ? float3(0.27, 0.215, 0.115) * m.r.range(0.7, 1.15) : float3(0.075, 0.115, 0.036) * m.r.range(0.8, 1.3)
                m.leaf(d * 0.05 * m.r.float(), d * out * 0.5 + float3(0, h, 0), full ? 0.008 : 0.026, bend: d * out * 0.6 + float3(0, -h * 0.35, 0), up: float3(d.z, 0, -d.x),
                       from: c * 0.7, to: c * 1.2, segs: full ? 4 : 2, widest: 0.3)
            }
        case .weed:
            // A flat rosette: dandelion, dock, plantain.
            for k in 0..<(full ? 13 : 6) {
                let d = ring(Float(k) * 2.4 + m.r.range(-0.2, 0.2)), l = m.r.range(0.07, 0.15)
                let c = float3(0.078, 0.128, 0.034) * m.r.range(0.75, 1.3)
                m.leaf(d * 0.008, d * l * 0.8 + float3(0, l * 0.55, 0), full ? 0.030 : 0.05, bend: float3(0, -l * m.r.range(0.25, 0.5), 0), from: c * 0.8, to: c * 1.2, segs: full ? 4 : 1, widest: 0.65)
            }
            if full {
                for k in 0..<2 {
                    let at = ring(Float(k) * 3 + 1) * 0.04 + float3(0, 0.15 + 0.05 * Float(k), 0)
                    m.stick(.zero, at, 0.0015, 0.0012, stemGreen)
                    for q in 0..<9 { m.leaf(at, ring(Float(q) * 0.698) * 0.014 + float3(0, 0.005, 0), 0.007, from: float3(0.6, 0.34, 0.01), to: float3(0.72, 0.5, 0.02), segs: 1) }
                }
            }
        case .tallWeed:
            // Horseweed and ragweed: leafy stalks gone up where nobody weeds.
            for s in 0..<(full ? 4 : 2) {
                let lean = ring(Float(s) * 1.9 + 0.3) * m.r.range(0.02, 0.12), h = m.r.range(0.32, 0.62)
                m.stick(lean * 0.3, lean + float3(0, h, 0), 0.0032, 0.0018, float3(0.14, 0.15, 0.06))
                let n = full ? 17 : 6
                for i in 0..<n {
                    let t = Float(i) / Float(n - 1), l = 0.085 * (1 - 0.6 * t)
                    let c = float3(0.085, 0.135, 0.040) * m.r.range(0.8, 1.25)
                    m.leaf(lean * (0.3 + 0.7 * t) + float3(0, h * (0.12 + 0.88 * t), 0), ring(Float(i) * 2.4) * l + float3(0, l * 0.55, 0), full ? 0.017 : 0.036, bend: float3(0, -l * 0.5, 0),
                           from: c * 0.85, to: c * 1.15, segs: full ? 3 : 1, widest: 0.4)
                }
            }
        }
    }

    // MARK: what lies where

    /// Weeds along the foot of the walls and in the paving's edges. Off the render thread; hand the result to `take`.
    static func findWeeds(city: CityModel, built: [Bool]) -> [Int32: [float3]] {
        let n = city.coverSize, side = Int32((Float(n) / GrassField.tile).rounded(.up))
        // Under a roof there are none.
        var roofed = [Bool](repeating: false, count: n * n)
        func cell(_ x: Float, _ z: Float) -> Int? { city.coverIndex(x, z) }
        for b in city.boxes where (b.max.x - b.min.x) * (b.max.z - b.min.z) > 6 {
            let c = b.center
            guard b.min.y > city.heightAt(c.x, c.z) + 1.9 else { continue }
            let i0 = Swift.max(0, Int(b.min.x - city.coverOrigin.x)), i1 = Swift.min(n - 1, Int(b.max.x - city.coverOrigin.x))
            let j0 = Swift.max(0, Int(b.min.z - city.coverOrigin.y)), j1 = Swift.min(n - 1, Int(b.max.z - city.coverOrigin.y))
            guard i0 <= i1, j0 <= j1 else { continue }
            for j in j0...j1 { for i in i0...i1 { roofed[j * n + i] = true } }
        }
        var out: [Int32: [float3]] = [:]
        func put(_ x: Float, _ z: Float, _ w: Float) {
            let i = Int32((x - city.coverOrigin.x) / GrassField.tile), j = Int32((z - city.coverOrigin.y) / GrassField.tile)
            guard i >= 0, j >= 0, i < side, j < side else { return }
            out[j * side + i, default: []].append(float3(x, z, w))
        }
        for b in city.boxes where b.shape == .box && b.flags & (CityBox.hidden | CityBox.interior | CityBox.detail) == 0 && b.mat != .lawn {
            let c = b.center, g = city.heightAt(c.x, c.z)
            guard b.min.y < g + 0.15, b.max.y > g + 0.8 else { continue }
            let sx = b.max.x - b.min.x, sz = b.max.z - b.min.z
            guard Swift.max(sx, sz) > 1.2 else { continue }
            for f in 0..<4 {
                let len = f < 2 ? sx : sz
                guard len > 1.2 else { continue }
                var t: Float = 0.3
                while t < len - 0.2 {
                    let x = f < 2 ? b.min.x + t : (f == 2 ? b.min.x : b.max.x), z = f < 2 ? (f == 0 ? b.min.z : b.max.z) : b.min.z + t
                    let out2 = float2(f == 2 ? -1 : f == 3 ? 1 : 0, f == 0 ? -1 : f == 1 ? 1 : 0)
                    let u = PlaceHash.unit(x, z, 501 + UInt64(f))
                    t += 0.35 + u * 1.6
                    // In runs, with bare stretches between.
                    guard Noise.value(x / 5, z / 5, seed: 71) + 0.5 * Noise.value(x / 1.7, z / 1.7, seed: 72) > 0.28 else { continue }
                    guard let k = cell(x + out2.x * 0.8, z + out2.y * 0.8), !roofed[k], !built[k] || PlaceHash.unit(x, z, 509) < 0.3 else { continue }
                    if abs(city.heightAt(x + out2.x * 0.1, z + out2.y * 0.1) - g) > 0.6 { continue }
                    put(x + out2.x * 0.07, z + out2.y * 0.07, u)
                }
            }
        }
        // The reed beds' stalks, thin posts as built: a clump grows round each, as tall (told by its height, below nought).
        for b in city.boxes where b.mat == .lawn && b.shape == .box {
            let e = (b.max - b.min) * 0.5
            if e.x < 0.045, e.z < 0.045, e.y > 0.4, e.y < 1.1 { put(b.center.x, b.center.z, -e.y * 2) }
        }
        // In the joints and gutters: where one paving meets another, and a few out in the old parking lots.
        let paved: Set<UInt8> = [GroundType.asphalt.rawValue, GroundType.sidewalk.rawValue, GroundType.plaza.rawValue, GroundType.parking.rawValue]
        for j in 1..<(n - 1) {
            for i in 1..<(n - 1) {
                let k = j * n + i
                let t = city.cover[k]
                guard paved.contains(t), !built[k], !roofed[k] else { continue }
                let x = city.coverOrigin.x + Float(i), z = city.coverOrigin.y + Float(j)
                let u = PlaceHash.unit(x, z, 521)
                let edgeX = city.cover[k - 1] != t, edgeZ = city.cover[k - n] != t
                if (edgeX || edgeZ) && u < 0.07 {
                    put(x + (edgeX ? 0.02 : PlaceHash.unit(x, z, 522)), z + (edgeZ && !edgeX ? 0.02 : PlaceHash.unit(x, z, 523)), u * 12)
                } else if t == GroundType.parking.rawValue && u > 0.996 {
                    put(x + PlaceHash.unit(x, z, 522), z + PlaceHash.unit(x, z, 523), PlaceHash.unit(x, z, 524) * 0.6)
                }
            }
        }
        return out
    }

    func take(field f: [UInt8], weeds: [Int32: [float3]]) {
        field = f
        wallWeeds = weeds
        tiles.removeAll()
    }

    private func build(_ id: Int32) -> [[InstanceGPU]] {
        var out = [[InstanceGPU]](repeating: [], count: Kind.allCases.count)
        let T = GrassField.tile, ti = Int(id) % side, tj = Int(id) / side
        let ox = city.coverOrigin.x + Float(ti) * T, oz = city.coverOrigin.y + Float(tj) * T
        let m = city.coverSize / 2
        var r = SplitMix(UInt64(truncatingIfNeeded: id) &* 0x9E3779B97F4A7C15 &+ 77)
        func put(_ k: Kind, _ x: Float, _ z: Float, _ scale: Float, sink: Float = 0) {
            // Of the flowers fewer and fewer are drawn further off, each to its own distance; the ground has their colour.
            let far = k.blooms ? k.range * (0.22 + 0.78 * r.float()) : k.range
            out[k.rawValue].append(InstanceGPU(posScale: float4(x, city.heightAt(x, z) - sink, z, scale), info: float4(r.float() * 6.2832, r.float(), far, k.lies ? 1 : 0)))
        }
        func at(_ x: Float, _ z: Float) -> (type: UInt8, wild: Float, bloom: Float, litter: Float, stands: Float)? {
            guard let k = city.coverIndex(x, z) else { return nil }
            let i = Swift.min(m - 1, Int((x - city.coverOrigin.x) * 0.5)), j = Swift.min(m - 1, Int((z - city.coverOrigin.y) * 0.5)), f = (j * m + i) * 4
            return (city.cover[k], Float(field[f + 1]) / 255, (Float(field[f + 2]) - 127.5) / 127.5, Float(field[f + 3]) / 255, Float(field[f]) / 255)
        }
        let grassy: Set<UInt8> = [GroundType.grass.rawValue, GroundType.dryGrass.rawValue]
        let bare: Set<UInt8> = [GroundType.dirt.rawValue, GroundType.forest.rawValue, GroundType.gravel.rawValue, GroundType.sand.rawValue, GroundType.rock.rawValue, GroundType.mud.rawValue]
        // Flowers.
        if let c = at(ox + 2, oz + 2), c.stands > 0 || c.bloom != 0 {
            for _ in 0..<420 {
                let x = ox + r.float() * T, z = oz + r.float() * T, roll = r.float(), pick = r.float(), size = r.range(0.95, 1.45)
                guard let g = at(x, z), g.stands > 0.4, grassy.contains(g.type), abs(g.bloom) > 0.05 else { continue }
                // In knots within the drift.
                let knot = smoothstep(-0.25, 0.45, Noise.value(x / 1.1, z / 1.1, seed: 31) + 0.5 * Noise.value(x / 4, z / 4, seed: 32))
                guard roll < abs(g.bloom) * (0.15 + 0.85 * knot) else { continue }
                put(g.bloom > 0 ? (pick < 0.86 ? .bluebonnet : pick < 0.96 ? .paintbrush : .daisy) : (pick < 0.62 ? .blanket : pick < 0.9 ? .daisy : .paintbrush), x, z, size)
            }
        }
        // Leaves, twigs, stones.
        for _ in 0..<54 {
            let x = ox + r.float() * T, z = oz + r.float() * T, roll = r.float(), size = r.range(0.8, 1.35)
            guard let g = at(x, z) else { continue }
            let paved = !grassy.contains(g.type) && !bare.contains(g.type) && g.type != GroundType.turf.rawValue
            if roll < g.litter * (paved ? 0.28 : 0.85) { put(.leaves, x, z, size) }
        }
        for _ in 0..<5 {
            let x = ox + r.float() * T, z = oz + r.float() * T, roll = r.float(), size = r.range(0.6, 1.6)
            guard let g = at(x, z), Swift.max(city.waterLevel, city.water?.surface(x, z) ?? -1000) < city.heightAt(x, z) else { continue }
            if roll < g.litter * 0.55 { put(.twig, x, z, size) }
            if bare.contains(g.type) && roll > 0.45 { put(.pebbles, x + r.range(-0.4, 0.4), z + r.range(-0.4, 0.4), size) }
        }
        // Tufts on the cedar brakes' floor, in the thinner places.
        for _ in 0..<14 {
            let x = ox + r.float() * T, z = oz + r.float() * T, roll = r.float(), size = r.range(0.5, 1.05)
            guard let g = at(x, z), g.type == GroundType.forest.rawValue, city.heightAt(x, z) > city.waterLevel else { continue }
            let thick = Noise.value(x / 7, z / 7, seed: 51) + 0.6 * Noise.value(x / 1.9, z / 1.9, seed: 52)
            if roll < 0.12 + 0.75 * smoothstep(-0.1, 0.9, thick) { put(r.float() < 0.68 ? .straw : .sedge, x, z, size) }
        }
        // Weeds at the walls' feet.
        if let w = wallWeeds[id] {
            for p in w where p.z < 0 { put(.reeds, p.x, p.y, -p.z / 1.3) }
            for p in w where p.z >= 0 { put(p.z.truncatingRemainder(dividingBy: 1) < 0.62 ? .weed : .tallWeed, p.x, p.y, r.range(0.65, 1.25)) }
        }
        // Reeds and sedge where the water meets the bank.
        if let water = city.water {
            for _ in 0..<16 {
                let x = ox + r.float() * T, z = oz + r.float() * T, roll = r.float(), size = r.range(0.75, 1.1)
                guard let g = at(x, z), grassy.contains(g.type) || bare.contains(g.type) else { continue }
                let h = city.heightAt(x, z)
                var level: Float?
                for (dx, dz) in [(0, 0), (1.6, 0), (-1.6, 0), (0, 1.6), (0, -1.6)] as [(Float, Float)] where level == nil { level = water.surface(x + dx, z + dz) }
                guard let s = level, h > s - 0.28, h < s + 0.55 else { continue }
                let clump = Noise.value(x / 9, z / 9, seed: 41) + 0.5 * Noise.value(x / 2.6, z / 2.6, seed: 42)
                if h < s + 0.12 && clump > 0.42 && roll < 0.75 { put(.reeds, x, z, size) } else if h > s - 0.05 && clump > -0.1 && roll < 0.5 { put(.sedge, x, z, size) }
            }
        }
        for k in Kind.allCases where k.blooms { out[k.rawValue].sort { $0.info.z > $1.info.z } }
        return out
    }

    // MARK: per frame

    func prepare(eye: float3, zoom: Float, step: Int, visible: (float3, Float) -> Bool, buffer: (Int) -> (MTLBuffer, Int)?) {
        draws.removeAll(keepingCapacity: true)
        triangles = 0
        guard !field.isEmpty else { return }
        let T = GrassField.tile, far = PlantField.far, kinds = Kind.allCases.count
        let ei = Int(((eye.x - city.coverOrigin.x) / T).rounded(.down)), ej = Int(((eye.z - city.coverOrigin.y) / T).rounded(.down))
        let reach = Int(far / T), reaches = PlantField.distances, lying = PlantField.lying
        // What was left behind goes when there is a lot of it.
        if tiles.count > 7000 {
            tiles = tiles.filter { abs(Int($0.key) % side - ei) <= reach + 8 && abs(Int($0.key) / side - ej) <= reach + 8 }
        }
        var fresh = 0
        var lists = [[(Int32, Int)]](repeating: [], count: kinds * 3)
        // Lighter meshes sooner on the lower steps.
        let detail: Float = step >= 3 ? 0.5 : 0.2
        // Nearest first, so what is new and close is worked out first.
        for ringAt in 0...reach {
            for dj in -ringAt...ringAt {
                let edge = abs(dj) == ringAt
                for di in stride(from: -ringAt, through: ringAt, by: edge ? 1 : Swift.max(1, ringAt * 2)) {
                    let i = ei + di, j = ej + dj
                    guard i >= 0, j >= 0, i < side, j < side else { continue }
                    let c = float2(city.coverOrigin.x + (Float(i) + 0.5) * T, city.coverOrigin.y + (Float(j) + 0.5) * T)
                    let flat = length(c - float2(eye.x, eye.z))
                    if flat > far + 3 { continue }
                    let mid = float3(c.x, city.heightAt(c.x, c.y) + 0.5, c.y)
                    let d = length(mid - eye)
                    if d > far + 3 || !visible(mid, 3.8) { continue }
                    let id = Int32(j * side + i)
                    if tiles[id] == nil {
                        if fresh >= 48 { continue }
                        fresh += 1
                        tiles[id] = build(id)
                    }
                    guard let t = tiles[id] else { continue }
                    for k in 0..<kinds where !t[k].isEmpty && d - 3 < reaches[k].range * (step < 3 && lying[k] ? 0.5 : 1) {
                        var n = t[k].count
                        if k <= Kind.daisy.rawValue {
                            // Those that are drawn as far as this come first.
                            var lo = 0
                            while lo < n { let m = (lo + n) / 2; if t[k][m].info.z > d - 3 { lo = m + 1 } else { n = m } }
                            if n == 0 { continue }
                        }
                        let seen = (d - 2) * zoom
                        let level = seen < reaches[k].near * detail ? 0 : seen < reaches[k].mid * detail ? 1 : 2
                        lists[k * 3 + Swift.min(level, meshes[k].count - 1)].append((id, n))
                    }
                }
            }
        }
        for (n, list) in lists.enumerated() where !list.isEmpty {
            let count = list.reduce(0) { $0 + $1.1 }, stride = MemoryLayout<InstanceGPU>.stride
            guard let (b, o) = buffer(count * stride) else { continue }
            var p = b.contents() + o
            for (id, c) in list {
                tiles[id]![n / 3].withUnsafeBytes { p.copyMemory(from: $0.baseAddress!, byteCount: c * stride) }
                p += c * stride
            }
            draws.append(Draw(kind: n / 3, level: n % 3, buffer: b, offset: o, count: count))
            triangles += count * meshes[n / 3][n % 3].count / 3
        }
    }

    /// With the grass's frame at vertex buffer 5, the city's uniforms at 3 and its textures bound (`GrassField.encode`).
    func encode(_ enc: MTLRenderCommandEncoder) {
        guard !draws.isEmpty else { return }
        enc.setRenderPipelineState(pPlant)
        enc.setCullMode(.none)
        for d in draws {
            let m = meshes[d.kind][d.level]
            enc.setVertexBuffer(m.vb, offset: 0, index: 0)
            enc.setVertexBuffer(d.buffer, offset: d.offset, index: 4)
            enc.drawIndexedPrimitives(type: .triangle, indexCount: m.count, indexType: .uint16, indexBuffer: m.ib, indexBufferOffset: 0, instanceCount: d.count)
        }
    }
}
