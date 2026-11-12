import Foundation
import Metal
import simd

/// `--zfight-report --map <id>`: lists surfaces drawn on top of each other, which flicker ("z-fight") as the camera
/// moves. It checks what is actually drawn: every triangle of the static map buffer, every static prop's triangles
/// placed in the world, and the painted stencils. Two triangles fight when they face the same way (within a degree),
/// lie within 1.5 mm of each other and overlap. Overlaps are summed per pair of surfaces (two boxes, a box and a
/// prop, two props, or two separate parts of one model), and a pair is reported once it covers more than 2 cm².
/// Overlaps buried inside a box can't be seen and are left out.
///
/// Separate parts of one model are only reported where they coincide (under 0.05 mm apart): model authors lift
/// latches, labels and grilles a fraction of a millimetre on purpose, and the depth buffer resolves that (it tells
/// about 0.01 mm apart at 100 m). `--strict` holds them to 1.5 mm as well. Folds within one connected part of a
/// model (a cloth cover, a clump of foliage) aren't separate surfaces and aren't compared.
extension Headless {
    @discardableResult
    static func zFightReport() -> Int {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else {
            print("no Metal device")
            return -1
        }
        let map = GameMap(id: mapArgument)
        var uploaded: MapBuilder.Uploaded?
        let items = MapBuilder.buildGeometry(map: map, renderer: renderer) { uploaded = $0 }
        guard let mapBuffer = uploaded else { return -1 }
        let found = ZFight.find(map: map, mapBuffer: mapBuffer, props: items, stencils: renderer.stencils,
                                strict: CommandLine.arguments.contains("--strict"))
        for c in found.conflicts { print(c) }
        if !found.summary.isEmpty { print("by kind: \(found.summary)") }
        print("z-fighting surface pairs on \(map.id.rawValue): \(found.conflicts.count)")
        return found.conflicts.count
    }
}

enum ZFight {
    /// Surfaces closer than this along their normal fight.
    static let tolerance: Float = 0.0015
    /// Separate parts of one model only fight closer than this (unless strict).
    static let modelTolerance: Float = 0.00005
    /// Only surfaces facing the same way within a degree fight; steeper ones just intersect along a line.
    static let minCosine: Float = cos(1 * .pi / 180)
    /// A pair of surfaces is reported once its overlap passes 2 cm².
    static let minArea: Float = 0.0002

    private struct Triangle {
        var p0, p1, p2: SIMD3<Float>
        var n: SIMD3<Float>
        var lo, hi: SIMD3<Float>
        var surface: Int32
    }

    /// A box, one connected part of a placed prop, or a stencil. Triangles of one surface aren't compared.
    private struct Surface {
        var label: String
        var box: Int?
        /// The prop this is a part of, if any.
        var prop: Int?
    }

    private struct PairKey: Hashable {
        var a: Int32, b: Int32
        /// The facing, rounded, so a pair that fights on two faces is listed once for each.
        var facing: SIMD3<Int8>
    }

    private struct Overlap {
        var area: Double = 0
        var centroid = SIMD3<Double>(repeating: 0)
        var gapMin: Float = .greatestFiniteMagnitude
        var gapMax: Float = -.greatestFiniteMagnitude
        var normal = SIMD3<Float>(repeating: 0)
    }

    /// One line per pair of fighting surfaces (and face direction), largest overlap first, and a count by kind.
    static func find(map: GameMap, mapBuffer: MapBuilder.Uploaded, props: [DrawItem], stencils: [StencilDecal],
                     strict: Bool = false) -> (conflicts: [String], summary: String) {
        var surfaces: [Surface] = []
        var tris: [Triangle] = []
        func add(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, surface: Int, facing: SIMD3<Float>? = nil) {
            var (p1, p2) = (b, c)
            let cr = cross(b - a, c - a)
            let len = length(cr)
            guard len > 1e-9 else { return }
            var n = cr / len
            if let f = facing, dot(n, f) < 0 {
                swap(&p1, &p2)
                n = -n
            }
            tris.append(Triangle(p0: a, p1: p1, p2: p2, n: n, lo: simd_min(a, simd_min(b, c)), hi: simd_max(a, simd_max(b, c)),
                                 surface: Int32(surface)))
        }

        // The static map buffer, one surface per box.
        var boxSurface = [Int](repeating: -1, count: map.boxes.count)
        var drawnLo = [SIMD3<Float>](repeating: SIMD3(repeating: .greatestFiniteMagnitude), count: map.boxes.count)
        var drawnHi = [SIMD3<Float>](repeating: SIMD3(repeating: -.greatestFiniteMagnitude), count: map.boxes.count)
        let v = mapBuffer.vertices
        for t in 0..<mapBuffer.indices.count / 3 {
            let owner = Int(mapBuffer.owners[t])
            // The ground of a map with hills belongs to no box.
            guard owner >= 0 else { continue }
            if boxSurface[owner] < 0 {
                boxSurface[owner] = surfaces.count
                surfaces.append(Surface(label: describe(box: owner, map: map), box: owner))
            }
            let p = (0..<3).map { k -> SIMD3<Float> in
                let w = v[Int(mapBuffer.indices[t * 3 + k])]
                return SIMD3(w.px, w.py, w.pz)
            }
            drawnLo[owner] = simd_min(drawnLo[owner], simd_min(p[0], simd_min(p[1], p[2])))
            drawnHi[owner] = simd_max(drawnHi[owner], simd_max(p[0], simd_max(p[1], p[2])))
            add(p[0], p[1], p[2], surface: boxSurface[owner])
        }

        // Static props in the world, one surface per connected part of each model.
        var partsCache: [String: (ids: [Int32], count: Int)] = [:]
        for (k, item) in props.enumerated() {
            let model = item.model
            let vcount = model.vertexBuffer.length / MemoryLayout<Vertex>.stride
            let icount = model.indexBuffer.length / 4
            let mv = model.vertexBuffer.contents().bindMemory(to: Vertex.self, capacity: vcount)
            let mi = model.indexBuffer.contents().bindMemory(to: UInt32.self, capacity: icount)
            let parts = partsCache[model.name] ?? modelParts(vertices: mv, vertexCount: vcount, indices: mi, indexCount: icount)
            partsCache[model.name] = parts
            let placement = k < map.props.count ? map.props[k] : nil
            var partSurface: [Int32: Int] = [:]
            let world = (0..<vcount).map { i -> SIMD3<Float> in item.matrix.transformPoint(SIMD3(mv[i].px, mv[i].py, mv[i].pz)) }
            for t in 0..<icount / 3 {
                let part = parts.ids[t]
                let s: Int
                if let known = partSurface[part] {
                    s = known
                } else {
                    s = surfaces.count
                    partSurface[part] = s
                    var label = placement.map { describe(prop: $0, index: k) } ?? "prop #\(k) \(model.name)"
                    if parts.count > 1 { label += " part \(part + 1)/\(parts.count)" }
                    surfaces.append(Surface(label: label, box: nil, prop: k))
                }
                add(world[Int(mi[t * 3])], world[Int(mi[t * 3 + 1])], world[Int(mi[t * 3 + 2])], surface: s)
            }
        }

        // Painted stencils face along their placement's normal (they are drawn without culling).
        let shown = map.stencils.filter { $0.height > 0.1 }
        for decal in stencils {
            var q = 0
            while q + 5 < decal.vertices.count {
                let c = (0..<6).map { SIMD3<Float>(decal.vertices[q + $0].px, decal.vertices[q + $0].py, decal.vertices[q + $0].pz) }
                let mid = (c[0] + c[1] + c[2] + c[5]) * 0.25
                let nearest = shown.indices.min { length(shown[$0].center - mid) < length(shown[$1].center - mid) }
                let normal = nearest.map { shown[$0].normal } ?? cross(c[1] - c[0], c[2] - c[0])
                let s = surfaces.count
                surfaces.append(Surface(label: nearest.map { "stencil \"\(shown[$0].text)\" at \(fmt(shown[$0].center))" } ?? "stencil", box: nil))
                add(c[0], c[1], c[2], surface: s, facing: normal)
                add(c[3], c[4], c[5], surface: s, facing: normal)
                q += 6
            }
        }

        // Spatial hash keyed by normal direction and position. Each triangle goes into every cell it could meet a
        // partner in (normals within the angle limit, positions within the tolerance) and looks only in its own.
        let cell: Float = 0.5, normalCell: Float = 0.125, normalSlack: Float = 0.02
        func normalIndex(_ x: Float) -> Int { Swift.min(Swift.max(Int(floor((x + 1) / normalCell)), 0), 16) }
        func cellIndex(_ x: Float) -> Int { Int(floor(x / cell)) + 4096 }
        func key(_ nx: Int, _ ny: Int, _ nz: Int, _ gx: Int, _ gy: Int, _ gz: Int) -> UInt64 {
            UInt64(nx) | UInt64(ny) << 5 | UInt64(nz) << 10 | UInt64(gx) << 15 | UInt64(gy) << 28 | UInt64(gz) << 41
        }
        var grid: [UInt64: [Int32]] = [:]
        let tol = tolerance
        for (i, t) in tris.enumerated() {
            let n0 = t.n - normalSlack, n1 = t.n + normalSlack
            let g0 = t.lo - tol, g1 = t.hi + tol
            for nx in normalIndex(n0.x)...normalIndex(n1.x) {
                for ny in normalIndex(n0.y)...normalIndex(n1.y) {
                    for nz in normalIndex(n0.z)...normalIndex(n1.z) {
                        for gx in cellIndex(g0.x)...cellIndex(g1.x) {
                            for gy in cellIndex(g0.y)...cellIndex(g1.y) {
                                for gz in cellIndex(g0.z)...cellIndex(g1.z) {
                                    grid[key(nx, ny, nz, gx, gy, gz), default: []].append(Int32(i))
                                }
                            }
                        }
                    }
                }
            }
        }

        let boxLo = drawnLo, boxHi = drawnHi
        func buried(_ p: SIMD3<Float>) -> Bool {
            for i in boxLo.indices where boxLo[i].x <= boxHi[i].x {
                if all(p .> boxLo[i] + 0.0001) && all(p .< boxHi[i] - 0.0001) { return true }
            }
            return false
        }

        var pairs: [PairKey: Overlap] = [:]
        var stamp = [Int32](repeating: -1, count: tris.count)
        let bufA = UnsafeMutablePointer<SIMD2<Float>>.allocate(capacity: 32)
        let bufB = UnsafeMutablePointer<SIMD2<Float>>.allocate(capacity: 32)
        defer { bufA.deallocate(); bufB.deallocate() }
        for (ai, a) in tris.enumerated() {
            let nx = normalIndex(a.n.x), ny = normalIndex(a.n.y), nz = normalIndex(a.n.z)
            for gx in cellIndex(a.lo.x)...cellIndex(a.hi.x) {
                for gy in cellIndex(a.lo.y)...cellIndex(a.hi.y) {
                    for gz in cellIndex(a.lo.z)...cellIndex(a.hi.z) {
                        guard let list = grid[key(nx, ny, nz, gx, gy, gz)] else { continue }
                        for bi32 in list where Int(bi32) > ai && stamp[Int(bi32)] != Int32(ai) {
                            let bi = Int(bi32)
                            stamp[bi] = Int32(ai)
                            let b = tris[bi]
                            if a.surface == b.surface { continue }
                            let sameModel = !strict && surfaces[Int(a.surface)].prop != nil && surfaces[Int(a.surface)].prop == surfaces[Int(b.surface)].prop
                            guard let piece = overlap(a, b, bufA, bufB, tol: sameModel ? modelTolerance : tolerance) else { continue }
                            // Seen from just in front of whichever surface is nearer the viewer.
                            let lift = a.n * (Swift.max(piece.gapMax, 0) + 0.001)
                            let samples = [piece.centroid] + piece.corners.map { $0 + (piece.centroid - $0) * 0.15 }
                            if samples.allSatisfy({ buried($0 + lift) }) { continue }
                            let q = (a.n * Float(3)).rounded(.toNearestOrAwayFromZero)
                            let k = PairKey(a: Swift.min(a.surface, b.surface), b: Swift.max(a.surface, b.surface),
                                            facing: SIMD3<Int8>(Int8(q.x), Int8(q.y), Int8(q.z)))
                            var o = pairs[k] ?? Overlap()
                            o.area += Double(piece.area)
                            let c = piece.centroid
                            o.centroid += SIMD3<Double>(Double(c.x), Double(c.y), Double(c.z)) * Double(piece.area)
                            o.gapMin = Swift.min(o.gapMin, piece.gapMin)
                            o.gapMax = Swift.max(o.gapMax, piece.gapMax)
                            o.normal = a.n
                            pairs[k] = o
                        }
                    }
                }
            }
        }

        var lines: [(Double, String)] = []
        var kinds: [String: Int] = [:]
        for (k, o) in pairs where o.area > Double(minArea) {
            let s0 = Int(k.a), s1 = Int(k.b)
            let (p0, p1) = (surfaces[s0], surfaces[s1])
            let kind = p0.prop != nil && p0.prop == p1.prop ? "within one model"
                : p0.box != nil && p1.box != nil ? "box/box"
                : p0.box != nil || p1.box != nil ? (p0.prop != nil || p1.prop != nil ? "box/prop" : "box/stencil")
                : p0.prop != nil && p1.prop != nil ? "prop/prop" : "stencil"
            kinds[kind, default: 0] += 1
            if o.gapMin <= 0.00005 && o.gapMax >= -0.00005 { kinds["(exactly coplanar)", default: 0] += 1 }
            let mid = o.centroid / o.area
            let at = SIMD3<Float>(Float(mid.x), Float(mid.y), Float(mid.z))
            let gap = String(format: "%.1f-%.1f mm", abs(o.gapMin) < abs(o.gapMax) ? abs(o.gapMin) * 1000 : abs(o.gapMax) * 1000,
                             Swift.max(abs(o.gapMin), abs(o.gapMax)) * 1000)
            lines.append((o.area, String(format: "zfight at %@ facing %@, %.1f cm², gap %@: %@  vs  %@", fmt(at), facing(o.normal),
                                         o.area * 10000, gap, p0.label, p1.label)))
        }
        let summary = kinds.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")
        return (lines.sorted { $0.0 > $1.0 }.map(\.1), summary)
    }

    private struct Piece {
        var area: Float
        var centroid: SIMD3<Float>
        var corners: [SIMD3<Float>]
        var gapMin, gapMax: Float
    }

    /// The part of `b` that lies over `a` within `tol`, measured in `a`'s plane.
    private static func overlap(_ a: Triangle, _ b: Triangle, _ bufA: UnsafeMutablePointer<SIMD2<Float>>,
                                _ bufB: UnsafeMutablePointer<SIMD2<Float>>, tol: Float) -> Piece? {
        let d = dot(a.n, b.n)
        guard d >= minCosine else { return nil }
        guard all(a.lo - tol .<= b.hi), all(b.lo - tol .<= a.hi) else { return nil }
        let h0 = dot(a.n, b.p0 - a.p0), h1 = dot(a.n, b.p1 - a.p0), h2 = dot(a.n, b.p2 - a.p0)
        if Swift.min(h0, Swift.min(h1, h2)) > tol || Swift.max(h0, Swift.max(h1, h2)) < -tol { return nil }
        let u = normalize(a.p1 - a.p0), w = cross(a.n, u)
        func flat(_ p: SIMD3<Float>) -> SIMD2<Float> { SIMD2(dot(p - a.p0, u), dot(p - a.p0, w)) }
        let a0 = SIMD2<Float>(0, 0), a1 = flat(a.p1), a2 = flat(a.p2)
        let b0 = flat(b.p0), b1 = flat(b.p1), b2 = flat(b.p2)
        // Separating axes first: triangles that only touch along an edge (neighbours in one mesh) stop here.
        func separated(_ p: SIMD2<Float>, _ q: SIMD2<Float>) -> Bool {
            let axis = SIMD2<Float>(q.y - p.y, p.x - q.x)
            let len = length(axis)
            guard len > 1e-9 else { return false }
            let m = axis / len
            let pa0 = dot(a0, m), pa1 = dot(a1, m), pa2 = dot(a2, m)
            let pb0 = dot(b0, m), pb1 = dot(b1, m), pb2 = dot(b2, m)
            let aMin = Swift.min(pa0, Swift.min(pa1, pa2)), aMax = Swift.max(pa0, Swift.max(pa1, pa2))
            let bMin = Swift.min(pb0, Swift.min(pb1, pb2)), bMax = Swift.max(pb0, Swift.max(pb1, pb2))
            return aMax <= bMin + 1e-5 || bMax <= aMin + 1e-5
        }
        if separated(a0, a1) || separated(a1, a2) || separated(a2, a0) || separated(b0, b1) || separated(b1, b2) || separated(b2, b0) {
            return nil
        }
        let ta = (a0, a1, a2)
        var n = 3
        bufA[0] = b0
        bufA[1] = b1
        bufA[2] = b2
        var src = bufA, dst = bufB
        func clip(_ ca: Float, _ cb: Float, _ cc: Float) {
            // Keeps the part where ca x + cb y + cc <= 0.
            var m = 0
            for i in 0..<n {
                let p = src[i], q = src[(i + 1) % n]
                let fp = ca * p.x + cb * p.y + cc, fq = ca * q.x + cb * q.y + cc
                if fp <= 0 { dst[m] = p; m += 1 }
                if (fp < 0 && fq > 0) || (fp > 0 && fq < 0) {
                    dst[m] = p + (q - p) * (fp / (fp - fq))
                    m += 1
                }
            }
            n = m
            swap(&src, &dst)
        }
        for (p, q) in [(ta.0, ta.1), (ta.1, ta.2), (ta.2, ta.0)] where n > 0 {
            let dv = q - p
            clip(dv.y, -dv.x, dv.x * p.y - dv.y * p.x)
        }
        // Height of b over a's plane, along a's normal, as a function of the point in a's plane.
        let t0 = dot(b.n, b.p0 - a.p0) / d, tu = -dot(b.n, u) / d, tw = -dot(b.n, w) / d
        if n > 0 { clip(tu, tw, t0 - tol) }
        if n > 0 { clip(-tu, -tw, -t0 - tol) }
        guard n >= 3 else { return nil }
        var area: Float = 0
        var c = SIMD2<Float>(0, 0)
        for i in 0..<n {
            let p = src[i], q = src[(i + 1) % n]
            let cr = p.x * q.y - q.x * p.y
            area += cr
            c += (p + q) * cr
        }
        area *= 0.5
        guard area > 1e-8 else { return nil }
        c /= 6 * area
        var gapMin = Float.greatestFiniteMagnitude, gapMax = -Float.greatestFiniteMagnitude
        var corners: [SIMD3<Float>] = []
        for i in 0..<n {
            let p = src[i]
            let g = t0 + tu * p.x + tw * p.y
            gapMin = Swift.min(gapMin, g)
            gapMax = Swift.max(gapMax, g)
            corners.append(a.p0 + u * p.x + w * p.y)
        }
        return Piece(area: area, centroid: a.p0 + u * c.x + w * c.y, corners: corners, gapMin: gapMin, gapMax: gapMax)
    }

    /// Splits a model into connected parts (triangles joined through shared vertex positions); returns the part of
    /// each triangle and the number of parts.
    private static func modelParts(vertices: UnsafePointer<Vertex>, vertexCount: Int, indices: UnsafePointer<UInt32>,
                                   indexCount: Int) -> (ids: [Int32], count: Int) {
        var weld: [SIMD3<Int32>: Int] = [:]
        var rep = [Int](repeating: 0, count: vertexCount)
        for i in 0..<vertexCount {
            let v = vertices[i]
            let k = SIMD3<Int32>(Int32((v.px * 10000).rounded()), Int32((v.py * 10000).rounded()), Int32((v.pz * 10000).rounded()))
            if let r = weld[k] { rep[i] = r } else { weld[k] = i; rep[i] = i }
        }
        var parent = Array(0..<vertexCount)
        func root(_ x: Int) -> Int {
            var x = x
            while parent[x] != x {
                parent[x] = parent[parent[x]]
                x = parent[x]
            }
            return x
        }
        for t in 0..<indexCount / 3 {
            let r0 = root(rep[Int(indices[t * 3])])
            for k in 1..<3 {
                let r = root(rep[Int(indices[t * 3 + k])])
                if r != r0 { parent[r] = r0 }
            }
        }
        var number: [Int: Int32] = [:]
        var ids: [Int32] = []
        for t in 0..<indexCount / 3 {
            let r = root(rep[Int(indices[t * 3])])
            if number[r] == nil { number[r] = Int32(number.count) }
            ids.append(number[r]!)
        }
        return (ids, number.count)
    }

    private static func describe(box i: Int, map: GameMap) -> String {
        let mb = map.boxes[i], b = mb.box
        return "box #\(i) \(mb.mat)\(mb.solid ? "" : " decor") x \(num(b.min.x))..\(num(b.max.x)) y \(num(b.min.y))..\(num(b.max.y)) z \(num(b.min.z))..\(num(b.max.z))"
    }

    private static func describe(prop p: PropPlacement, index k: Int) -> String {
        var s = "prop #\(k) \(p.name) at \(fmt(p.position))"
        if p.yaw != 0 { s += " yaw \(num(p.yaw * 180 / .pi))" }
        if p.scale != 1 { s += " scale \(num(p.scale))" }
        return s
    }

    private static func num(_ x: Float) -> String {
        var s = String(format: "%.4f", x)
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s == "-0" ? "0" : s
    }

    private static func fmt(_ p: SIMD3<Float>) -> String { "(\(num(p.x)), \(num(p.y)), \(num(p.z)))" }

    private static func facing(_ n: SIMD3<Float>) -> String {
        for (axis, name) in [(SIMD3<Float>(1, 0, 0), "x"), (SIMD3(0, 1, 0), "y"), (SIMD3(0, 0, 1), "z")] {
            let c = dot(n, axis)
            if abs(c) > 0.9998 { return (c > 0 ? "+" : "-") + name }
        }
        return String(format: "(%.3f, %.3f, %.3f)", n.x, n.y, n.z)
    }
}
