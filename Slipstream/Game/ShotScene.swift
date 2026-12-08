import Foundation
import simd

/// What bullets meet: the static world as it is drawn, not the collision people bump into. Collision is made to walk
/// against (a prop wrapped in convex prisms, a car's footprint, a trunk as the outline round it over a body's height), so
/// it stands proud of what is drawn in places, and a shot at what looks like open air struck it: an invisible wall. Grenades
/// bounce off this, and bots see and blasts reach by it too (`World.lineOfSight`). Here every prop and
/// facade piece is its own drawn triangles, every city shape the triangles it is drawn with, and every box the box it is
/// drawn as. What is walked through is shot through too (leaves, water, glass, curtains, cables, paint).
///
/// One bounding volume hierarchy holds it all: boxes, round posts, prisms (a tree's trunk on the small maps),
/// triangles placed in the world, and instances of a model (each model's triangles in their own hierarchy, shared by every
/// copy). `cast` finds the nearest. It is read-only once built, so any thread may cast at once.
final class ShotScene {
    // MARK: what it holds

    /// A triangle as a corner and its two edges from there, packed (nine floats, not three padded vectors).
    struct Tri {
        var ax, ay, az, e1x, e1y, e1z, e2x, e2y, e2z: Float
        init(a: float3, e1: float3, e2: float3) {
            (ax, ay, az, e1x, e1y, e1z, e2x, e2y, e2z) = (a.x, a.y, a.z, e1.x, e1.y, e1.z, e2.x, e2.y, e2.z)
        }
        @inline(__always) var a: float3 { float3(ax, ay, az) }
        @inline(__always) var e1: float3 { float3(e1x, e1y, e1z) }
        @inline(__always) var e2: float3 { float3(e2x, e2y, e2z) }
    }

    /// A node of a hierarchy, packed to 32 bytes.
    struct Node {
        var lx, ly, lz, hx, hy, hz: Float
        /// A leaf's first primitive (into the ordered list), or an inner node's second child (the first is next).
        var index: Int32
        /// Primitives in a leaf, zero for an inner node.
        var count: Int32
        init(lo: float3, hi: float3, index: Int32, count: Int32) {
            (lx, ly, lz, hx, hy, hz) = (lo.x, lo.y, lo.z, hi.x, hi.y, hi.z)
            self.index = index
            self.count = count
        }
        @inline(__always) var lo: float3 {
            get { float3(lx, ly, lz) }
            set { (lx, ly, lz) = (newValue.x, newValue.y, newValue.z) }
        }
        @inline(__always) var hi: float3 {
            get { float3(hx, hy, hz) }
            set { (hx, hy, hz) = (newValue.x, newValue.y, newValue.z) }
        }
    }

    /// One model's triangles in its own frame, in their own hierarchy.
    struct Mesh {
        var tris: [Tri]
        var nodes: [Node]
    }

    struct Instance {
        var mesh: Int32
        /// From the world into the model's frame.
        var inv: float4x4
        /// What is above this (in the model's frame) isn't drawn: a shutter rolled up.
        var clipTop: Float
        var metal: Bool
        /// The city prop it draws (`CityModel.props`), or -1: a car blown up is met as its wreck.
        var prop: Int32 = -1
    }

    enum Kind: UInt8 { case box, capsule, prism, tri, instance }

    struct Prim {
        var kind: Kind
        var metal: Bool
        var index: Int32
        /// `ShotScene.cut`, `ShotScene.slab`: what a hole blown in a wall takes away.
        var flags: UInt8 = 0
        /// The part of a building it is or goes with (`CityBox.part`), or 0: gone once that part is down.
        var part: UInt32 = 0
    }

    /// Part of a building, which a hole blown through its wall takes away where it is in the hole (`HoleShape.cuts`).
    static let cut: UInt8 = 1
    /// Drawn as the city's boxes are: what faces out toward a wall from inside it stays (the edge of a floor).
    static let slab: UInt8 = 2
    /// Fixed to a building's outside (`FacadeSet`): sills, frames, trim.
    static let facade: UInt8 = 4

    private(set) var boxes: [AABB] = []
    private(set) var capsules: [(a: float3, b: float3, r: Float)] = []
    private(set) var prisms: [Prism] = []
    private(set) var tris: [Tri] = []
    private(set) var meshes: [Mesh] = []
    private(set) var instances: [Instance] = []
    private var prims: [Prim] = []
    private var bounds: [AABB] = []
    private var nodes: [Node] = []
    private var meshIndex: [String: Int32] = [:]

    var primitiveCount: Int { prims.count }
    var meshTriangleCount: Int { meshes.reduce(0) { $0 + $1.tris.count } }
    /// Roughly what it takes in memory, in bytes.
    var bytes: Int {
        let t = MemoryLayout<Tri>.stride, n = MemoryLayout<Node>.stride
        return tris.count * t + meshes.reduce(0) { $0 + $1.tris.count * t + $1.nodes.count * n } + nodes.count * n
            + prims.count * MemoryLayout<Prim>.stride + instances.count * MemoryLayout<Instance>.stride
            + boxes.count * MemoryLayout<AABB>.stride + prisms.count * 160
    }

    // MARK: building

    func add(box b: AABB, metal: Bool = false, flags: UInt8 = 0, part: UInt32 = 0) {
        guard b.max.x > b.min.x || b.max.y > b.min.y || b.max.z > b.min.z else { return }
        prims.append(Prim(kind: .box, metal: metal, index: Int32(boxes.count), flags: flags, part: part))
        bounds.append(b)
        boxes.append(b)
    }

    func add(capsule a: float3, _ b: float3, radius r: Float, metal: Bool = false) {
        prims.append(Prim(kind: .capsule, metal: metal, index: Int32(capsules.count)))
        bounds.append(AABB(min: simd_min(a, b) - r, max: simd_max(a, b) + r))
        capsules.append((a, b, r))
    }

    func add(prism p: Prism, metal: Bool = false) {
        prims.append(Prim(kind: .prism, metal: metal, index: Int32(prisms.count)))
        bounds.append(p.bounds)
        prisms.append(p)
    }

    func add(triangle a: float3, _ b: float3, _ c: float3, metal: Bool = false) {
        let e1 = b - a, e2 = c - a
        guard length_squared(cross(e1, e2)) > 1e-14 else { return }
        prims.append(Prim(kind: .tri, metal: metal, index: Int32(tris.count)))
        bounds.append(AABB(min: simd_min(a, simd_min(b, c)), max: simd_max(a, simd_max(b, c))))
        tris.append(Tri(a: a, e1: e1, e2: e2))
    }

    /// The model called `key`, its triangles made by `make` the first time it is asked for. Nil when it has none.
    func mesh(_ key: String, _ make: () -> [ShapeReader.Tri]) -> Int32? {
        if let i = meshIndex[key] { return i >= 0 ? i : nil }
        let source = make()
        var list: [Tri] = []
        var b: [AABB] = []
        list.reserveCapacity(source.count)
        for (p, q, r) in source {
            let e1 = q - p, e2 = r - p
            guard length_squared(cross(e1, e2)) > 1e-14 else { continue }
            list.append(Tri(a: p, e1: e1, e2: e2))
            b.append(AABB(min: simd_min(p, simd_min(q, r)), max: simd_max(p, simd_max(q, r))))
        }
        guard !list.isEmpty else {
            meshIndex[key] = -1
            return nil
        }
        let (order, built) = ShotScene.hierarchy(b, leaf: 4)
        meshes.append(Mesh(tris: order.map { list[Int($0)] }, nodes: built))
        let i = Int32(meshes.count - 1)
        meshIndex[key] = i
        return i
    }

    /// A copy of a model, placed by `m` (from the model's frame into the world).
    func add(instance mesh: Int32, at m: float4x4, clipTop: Float = .greatestFiniteMagnitude, metal: Bool = false, flags: UInt8 = 0, prop: Int32 = -1,
             part: UInt32 = 0) {
        let local = meshes[Int(mesh)].nodes[0]
        var lo = float3(repeating: .greatestFiniteMagnitude), hi = -lo
        let top = Swift.min(local.hi.y, clipTop)
        guard top > local.lo.y else { return }
        for k in 0..<8 {
            let c = float3(k & 1 == 0 ? local.lo.x : local.hi.x, k & 2 == 0 ? local.lo.y : top, k & 4 == 0 ? local.lo.z : local.hi.z)
            let w = m.transformPoint(c)
            lo = simd_min(lo, w)
            hi = simd_max(hi, w)
        }
        prims.append(Prim(kind: .instance, metal: metal, index: Int32(instances.count), flags: flags, part: part))
        bounds.append(AABB(min: lo, max: hi))
        instances.append(Instance(mesh: mesh, inv: m.inverse, clipTop: clipTop, metal: metal, prop: prop))
    }

    /// Puts what was added in order: no `cast` before this.
    func finish() {
        let (order, built) = ShotScene.hierarchy(bounds, leaf: 2)
        prims = order.map { prims[Int($0)] }
        bounds = []
        nodes = built
    }

    /// A bounding volume hierarchy over boxes (binned by surface area, `leaf` or fewer to a leaf): the order to keep
    /// them in and the nodes. The root is node 0.
    static func hierarchy(_ boxes: [AABB], leaf: Int) -> (order: [Int32], nodes: [Node]) {
        var order = (0..<boxes.count).map { Int32($0) }
        var nodes: [Node] = []
        guard !boxes.isEmpty else {
            return (order, [Node(lo: .zero, hi: .zero, index: 0, count: 0)])
        }
        nodes.reserveCapacity(boxes.count * 2 / leaf + 1)
        let centres = boxes.map { ($0.min + $0.max) * 0.5 }
        // (node, first, count): each node is made, then filled in.
        var work: [(Int, Int, Int)] = [(0, 0, boxes.count)]
        nodes.append(Node(lo: .zero, hi: .zero, index: 0, count: 0))
        // Each inner node's first child, while they are being made.
        var leftChild = [Int](repeating: -1, count: 1)
        let bins = 12
        func area(_ lo: float3, _ hi: float3) -> Float {
            let d = simd_max(hi - lo, .zero)
            return d.x * d.y + d.y * d.z + d.z * d.x
        }
        while let (n, first, count) = work.popLast() {
            var lo = float3(repeating: .greatestFiniteMagnitude), hi = -lo
            var clo = lo, chi = hi
            for k in first..<(first + count) {
                let i = Int(order[k])
                lo = simd_min(lo, boxes[i].min)
                hi = simd_max(hi, boxes[i].max)
                clo = simd_min(clo, centres[i])
                chi = simd_max(chi, centres[i])
            }
            nodes[n].lo = lo
            nodes[n].hi = hi
            if count <= leaf {
                nodes[n].index = Int32(first)
                nodes[n].count = Int32(count)
                continue
            }
            // The split that leaves the least surface area, over a dozen bins along each axis.
            var bestCost = Float.greatestFiniteMagnitude, bestAxis = -1, bestBin = 0
            let extent = chi - clo
            for axis in 0..<3 where extent[axis] > 1e-6 {
                var bc = [Int](repeating: 0, count: bins)
                var blo = [float3](repeating: float3(repeating: .greatestFiniteMagnitude), count: bins)
                var bhi = [float3](repeating: float3(repeating: -.greatestFiniteMagnitude), count: bins)
                let scale = Float(bins) / extent[axis]
                for k in first..<(first + count) {
                    let i = Int(order[k])
                    let b = Swift.min(bins - 1, Int((centres[i][axis] - clo[axis]) * scale))
                    bc[b] += 1
                    blo[b] = simd_min(blo[b], boxes[i].min)
                    bhi[b] = simd_max(bhi[b], boxes[i].max)
                }
                // Areas and counts from the left, then the right.
                var leftArea = [Float](repeating: 0, count: bins), leftCount = [Int](repeating: 0, count: bins)
                var l = float3(repeating: .greatestFiniteMagnitude), h = -l, c = 0
                for b in 0..<bins {
                    c += bc[b]
                    if bc[b] > 0 { l = simd_min(l, blo[b]); h = simd_max(h, bhi[b]) }
                    leftArea[b] = c > 0 ? area(l, h) : 0
                    leftCount[b] = c
                }
                l = float3(repeating: .greatestFiniteMagnitude); h = -l; c = 0
                for b in stride(from: bins - 1, to: 0, by: -1) {
                    c += bc[b]
                    if bc[b] > 0 { l = simd_min(l, blo[b]); h = simd_max(h, bhi[b]) }
                    let left = leftCount[b - 1]
                    guard left > 0 && c > 0 else { continue }
                    let cost = leftArea[b - 1] * Float(left) + area(l, h) * Float(c)
                    if cost < bestCost {
                        bestCost = cost
                        bestAxis = axis
                        bestBin = b
                    }
                }
            }
            var mid = first + count / 2
            if bestAxis >= 0 {
                let scale = Float(bins) / extent[bestAxis]
                var i = first, j = first + count - 1
                while i <= j {
                    let c = centres[Int(order[i])][bestAxis]
                    if Swift.min(bins - 1, Int((c - clo[bestAxis]) * scale)) < bestBin { i += 1 } else {
                        order.swapAt(i, j)
                        j -= 1
                    }
                }
                mid = i
            }
            if mid == first || mid == first + count {
                // Everything in one place: halve the list along the longest axis.
                let axis = extent.x >= extent.y && extent.x >= extent.z ? 0 : extent.y >= extent.z ? 1 : 2
                let slice = order[first..<(first + count)].sorted { centres[Int($0)][axis] < centres[Int($1)][axis] }
                order.replaceSubrange(first..<(first + count), with: slice)
                mid = first + count / 2
            }
            let left = nodes.count, right = nodes.count + 1
            nodes.append(Node(lo: .zero, hi: .zero, index: 0, count: 0))
            nodes.append(Node(lo: .zero, hi: .zero, index: 0, count: 0))
            leftChild += [-1, -1]
            nodes[n].index = Int32(right)
            nodes[n].count = 0
            leftChild[n] = left
            work.append((right, mid, first + count - mid))
            work.append((left, first, mid - first))
        }
        // Rewrite so that an inner node's first child is the one after it: depth first, left before right.
        var out: [Node] = []
        out.reserveCapacity(nodes.count)
        func place(_ n: Int) -> Int {
            let at = out.count
            out.append(nodes[n])
            if nodes[n].count == 0 {
                let l = leftChild[n], r = Int(nodes[n].index)
                _ = place(l)
                let ri = place(r)
                out[at].index = Int32(ri)
            }
            return at
        }
        _ = place(0)
        return (order, out)
    }

    // MARK: casting

    struct Hit {
        var t: Float
        var normal: float3
        var metal: Bool
    }

    @inline(__always) private static func slab(_ lo: float3, _ hi: float3, _ o: float3, _ inv: float3, _ maxT: Float) -> Float? {
        let t0 = (lo - o) * inv, t1 = (hi - o) * inv
        let tmin = simd_reduce_max(simd_min(t0, t1)), tmax = simd_reduce_min(simd_max(t0, t1))
        if tmax < 0 || tmin > tmax || tmin > maxT { return nil }
        return Swift.max(tmin, 0)
    }

    @inline(__always) private static func inverse(_ d: float3) -> float3 {
        float3(1 / (abs(d.x) < 1e-12 ? 1e-12 : d.x), 1 / (abs(d.y) < 1e-12 ? 1e-12 : d.y), 1 / (abs(d.z) < 1e-12 ? 1e-12 : d.z))
    }

    /// Ray and triangle (Möller and Trumbore, both faces). A hair of slack at the edges so that a ray along the seam
    /// between two triangles meets one of them.
    @inline(__always) private static func hit(_ tr: Tri, _ o: float3, _ d: float3, _ maxT: Float) -> Float? {
        let p = cross(d, tr.e2)
        let det = dot(tr.e1, p)
        if abs(det) < 1e-12 { return nil }
        let f = 1 / det
        let s = o - tr.a
        let u = f * dot(s, p)
        if u < -1e-5 || u > 1 + 1e-5 { return nil }
        let q = cross(s, tr.e1)
        let v = f * dot(d, q)
        if v < -1e-5 || u + v > 1 + 1e-5 { return nil }
        let t = f * dot(tr.e2, q)
        return t >= 0 && t < maxT ? t : nil
    }

    /// The nearest triangle of a model a ray (in the model's frame, `d` not normalised: `t` is the world's) meets.
    private static func cast(_ m: Mesh, _ o: float3, _ d: float3, _ maxT: Float, clipTop: Float, accept: ((Float) -> Bool)? = nil) -> (t: Float, tri: Int)? {
        let inv = inverse(d)
        var best = maxT, bestTri = -1
        var stack = [Int32](repeating: 0, count: 64)
        var sp = 0
        var n = 0
        let nodes = m.nodes
        while true {
            let node = nodes[n]
            if node.count > 0 {
                for k in Int(node.index)..<Int(node.index + node.count) {
                    if let t = hit(m.tris[k], o, d, best) {
                        if clipTop < .greatestFiniteMagnitude && (o.y + d.y * t) > clipTop { continue }
                        if let accept, !accept(t) { continue }
                        best = t
                        bestTri = k
                    }
                }
            } else {
                let a = n + 1, b = Int(node.index)
                let ta = slab(nodes[a].lo, nodes[a].hi, o, inv, best), tb = slab(nodes[b].lo, nodes[b].hi, o, inv, best)
                if let x = ta, let y = tb {
                    let (near, far) = x <= y ? (a, b) : (b, a)
                    if sp < 64 { stack[sp] = Int32(far); sp += 1 }
                    n = near
                    continue
                } else if ta != nil {
                    n = a
                    continue
                } else if tb != nil {
                    n = b
                    continue
                }
            }
            // Next from the stack, skipping what is now further than the best.
            var next = -1
            while sp > 0 {
                sp -= 1
                let c = Int(stack[sp])
                if slab(nodes[c].lo, nodes[c].hi, o, inv, best) != nil {
                    next = c
                    break
                }
            }
            if next < 0 { break }
            n = next
        }
        return bestTri >= 0 ? (best, bestTri) : nil
    }

    /// Where a ray (`dir` of length one) first meets anything, within `maxT`. With `damage`, what has been blown out
    /// of walls is passed, a hole's broken edge and rubble are met, and a wrecked car is met as its wreck. With `only`,
    /// only what has all those flags is looked at (`cut`: buildings).
    func cast(origin o: float3, dir d: float3, maxT: Float, damage: CityDamage.State? = nil, only: UInt8 = 0) -> Hit? {
        let buildingOnly = only != 0
        guard !prims.isEmpty else { return nil }
        let inv = ShotScene.inverse(d)
        var best = maxT
        var hit: Hit?
        let dmg: CityDamage.State? = damage.flatMap { $0.isEmpty ? nil : $0 }
        let holes = !(dmg?.shapes.isEmpty ?? true)
        let fallen = !(dmg?.down.isEmpty ?? true)
        var stack = [Int32](repeating: 0, count: 64)
        var sp = 0
        var n = 0
        let reached = ShotScene.slab(nodes[0].lo, nodes[0].hi, o, inv, best) != nil
        while reached {
            let node = nodes[n]
            if node.count > 0 {
                for k in Int(node.index)..<Int(node.index + node.count) {
                    let p = prims[k]
                    if buildingOnly && p.flags & only != only { continue }
                    // A part of a building that has come down, and all that went with it.
                    if fallen && p.part != 0 && dmg!.down.has(box: p.part) { continue }
                    let i = Int(p.index)
                    switch p.kind {
                    case .box:
                        let b = boxes[i]
                        if let t = ShotScene.slab(b.min, b.max, o, inv, best), t < best {
                            let at = o + d * t
                            let nrm = ShotScene.boxNormal(b, at)
                            if holes && p.flags & ShotScene.cut != 0 && dmg!.cuts(at, normal: nrm, slab: p.flags & ShotScene.slab != 0) { break }
                            best = t
                            hit = Hit(t: t, normal: nrm, metal: p.metal)
                        }
                    case .capsule:
                        let c = capsules[i]
                        if let t = rayCapsule(origin: o, dir: d, a: c.a, b: c.b, r: c.r), t < best {
                            best = t
                            let at = o + d * t, ab = c.b - c.a
                            let s = simd_clamp(dot(at - c.a, ab) / Swift.max(dot(ab, ab), 1e-9), 0, 1)
                            hit = Hit(t: t, normal: normalize(at - (c.a + ab * s)), metal: p.metal)
                        }
                    case .prism:
                        if let h = prisms[i].raycast(origin: o, dir: d, maxT: best), h.t < best {
                            best = h.t
                            hit = Hit(t: h.t, normal: h.normal, metal: p.metal)
                        }
                    case .tri:
                        let tr = tris[i]
                        if let t = ShotScene.hit(tr, o, d, best) {
                            if holes && p.flags & ShotScene.cut != 0 && dmg!.cuts(o + d * t) { break }
                            best = t
                            var nrm = normalize(cross(tr.e1, tr.e2))
                            if dot(nrm, d) > 0 { nrm = -nrm }
                            hit = Hit(t: t, normal: nrm, metal: p.metal)
                        }
                    case .instance:
                        var inst = instances[i]
                        // A car blown up: its wreck, flattened inside where it stood (so within these bounds). A prop
                        // blown off a wall: nothing.
                        if inst.prop >= 0, let dm = dmg {
                            if let w = dm.wrecks[inst.prop] { inst.inv = w.inverse } else if dm.gone.contains(inst.prop) { break }
                        }
                        let lo = inst.inv.transformPoint(o)
                        let m3 = float3x3(columns: (float3(inst.inv.columns.0.x, inst.inv.columns.0.y, inst.inv.columns.0.z),
                                                    float3(inst.inv.columns.1.x, inst.inv.columns.1.y, inst.inv.columns.1.z),
                                                    float3(inst.inv.columns.2.x, inst.inv.columns.2.y, inst.inv.columns.2.z)))
                        let ld = m3 * d
                        let mesh = meshes[Int(inst.mesh)]
                        let accept: ((Float) -> Bool)? = holes && p.flags & ShotScene.cut != 0 ? { t in !dmg!.cuts(o + d * t) } : nil
                        if let h = ShotScene.cast(mesh, lo, ld, best, clipTop: inst.clipTop, accept: accept) {
                            best = h.t
                            let tr = mesh.tris[h.tri]
                            var nrm = normalize(m3.transpose * cross(tr.e1, tr.e2))
                            if dot(nrm, d) > 0 { nrm = -nrm }
                            hit = Hit(t: h.t, normal: nrm, metal: p.metal)
                        }
                    }
                }
            } else {
                let a = n + 1, b = Int(node.index)
                let ta = ShotScene.slab(nodes[a].lo, nodes[a].hi, o, inv, best), tb = ShotScene.slab(nodes[b].lo, nodes[b].hi, o, inv, best)
                if let x = ta, let y = tb {
                    let (near, far) = x <= y ? (a, b) : (b, a)
                    if sp < 64 { stack[sp] = Int32(far); sp += 1 }
                    n = near
                    continue
                } else if ta != nil {
                    n = a
                    continue
                } else if tb != nil {
                    n = b
                    continue
                }
            }
            var next = -1
            while sp > 0 {
                sp -= 1
                let c = Int(stack[sp])
                if ShotScene.slab(nodes[c].lo, nodes[c].hi, o, inv, best) != nil {
                    next = c
                    break
                }
            }
            if next < 0 { break }
            n = next
        }
        // What lines the holes and lies under them, and the heaps the buildings that came down left.
        if let dm = dmg, !buildingOnly {
            func meet(_ m: HoleMesh) {
                guard m.bounds.raycast(origin: o, invDir: inv, maxT: best) != nil else { return }
                for tr in m.tris {
                    if let t = ShotScene.hit(tr, o, d, best) {
                        best = t
                        var nrm = normalize(cross(tr.e1, tr.e2))
                        if dot(nrm, d) > 0 { nrm = -nrm }
                        hit = Hit(t: t, normal: nrm, metal: false)
                    }
                }
            }
            for m in dm.meshes { meet(m) }
            for f in dm.fallen.values where !f.field.isEmpty {
                if let h = f.field.raycast(origin: o, dir: d, maxT: best) {
                    best = h.t
                    hit = Hit(t: h.t, normal: h.normal, metal: false)
                }
            }
        }
        return hit
    }

    @inline(__always) private static func boxNormal(_ b: AABB, _ p: float3) -> float3 {
        let d0 = abs(p - b.min), d1 = abs(p - b.max)
        var normal = float3(0, 1, 0)
        var m: Float = .greatestFiniteMagnitude
        for axis in 0..<3 {
            if d0[axis] < m { m = d0[axis]; normal = .zero; normal[axis] = -1 }
            if d1[axis] < m { m = d1[axis]; normal = .zero; normal[axis] = 1 }
        }
        return normal
    }
}

// MARK: what a map draws

extension ShotScene {
    /// The scene for a map, from what it draws close up. Call once its collision is registered (walk-through decals are
    /// settled then).
    static func build(_ map: GameMap) -> ShotScene {
        let s = ShotScene()
        if let city = map.city {
            s.addCity(city)
        } else {
            for mb in map.boxes where mb.walk == nil { s.add(box: mb.box, metal: mb.mat.isMetal) }
            for (i, p) in map.props.enumerated() {
                let m = float4x4(translation: p.position) * float4x4(rotationY: p.yaw) * float4x4(scale: float3(repeating: p.scale))
                switch p.walk {
                case nil:
                    // Tagged with its place in the props, so that one blown up (a red barrel) is shot through after.
                    if let mesh = s.mesh("model:" + p.name, { ShapeReader.model(p.name) }) { s.add(instance: mesh, at: m, prop: Int32(i)) }
                case .foliage?:
                    // A tree: only its trunk, as drawn (`TreeTrunks`), as high as it stands on its own; the limbs once
                    // they spread, the leaves and the crown are shot through. A slice round its foot where no trunk can
                    // be found; nothing for a hedge.
                    let local = PropCollider.fit(key: p.name, triangles: ShapeReader.model(p.name))
                    let placed = local.map { pr in
                        Prism(points: pr.points.map { let w = m.transformPoint(float3($0.x, 0, $0.y)); return float2(w.x, w.z) },
                              y0: m.transformPoint(float3(0, pr.y0, 0)).y, y1: m.transformPoint(float3(0, pr.y1, 0)).y)
                    }
                    let foot = PropCollider.trunk(placed)
                    if !foot.isEmpty, let wood = TreeTrunks.mesh(prop: p), let mesh = s.mesh(wood.key, { wood.triangles }) {
                        s.add(instance: mesh, at: m, clipTop: wood.clipTop)
                    } else {
                        for pr in foot { s.add(prism: pr) }
                    }
                default: break
                }
            }
        }
        s.finish()
        return s
    }

    private func addCity(_ city: CityModel) {
        let mesher = CityMesher(city: city)
        let building = ShotScene.cut | ShotScene.slab
        for b in city.boxes where CityModel.drawnClose(b) && b.walk == nil {
            if b.shape == .box {
                add(box: b.aabb, metal: b.mat.isMetal, flags: building, part: b.part)
                continue
            }
            // A round or peaked shape: drawn the same in any box, so one copy of it scaled into each.
            let size = b.max - b.min
            guard size.x > 1e-4 && size.y > 1e-4 && size.z > 1e-4 else { continue }
            let open = b.flags & CityBox.noBottom != 0
            var unit = b
            unit.min = .zero
            unit.max = float3(1, 1, 1)
            guard let mesh = self.mesh("shape:\(b.shape.rawValue):\(open)", { mesher.triangles(box: unit) }) else { continue }
            add(instance: mesh, at: float4x4(translation: b.min) * float4x4(scale: size), metal: b.mat.isMetal, flags: building, part: b.part)
        }
        // A beam is drawn as four sides round its length, square to it.
        let beamMesh = self.mesh("beam") {
            let c = [float2(1, 1), float2(-1, 1), float2(-1, -1), float2(1, -1)]
            return (0..<4).flatMap { k -> [ShapeReader.Tri] in
                let p = c[k], q = c[(k + 1) % 4]
                let a = float3(p.x, p.y, 0), b = float3(p.x, p.y, 1), cc = float3(q.x, q.y, 1), d = float3(q.x, q.y, 0)
                return [(a, b, cc), (a, cc, d)]
            }
        }
        for bm in city.beams where bm.walk == nil {
            let d = bm.b - bm.a
            let len = length(d)
            guard len > 0.01, let beamMesh else { continue }
            let dir = d / len
            let up = abs(dir.y) > 0.9 ? float3(1, 0, 0) : float3(0, 1, 0)
            let sv = normalize(cross(dir, up)) * bm.radius, tv = normalize(cross(sv, dir)) * bm.radius
            add(instance: beamMesh, at: float4x4(columns: (float4(sv, 0), float4(tv, 0), float4(d, 0), float4(bm.a, 1))), metal: bm.mat.isMetal, flags: building,
                part: bm.part)
        }
        // A tree is its drawn trunk (`TreeTrunks`), as high as the species' trunk goes and never lower than a body
        // standing by it reaches: above that a crown is shot through, leaves and all, at a soldier's height or a mech's
        // (which walks through trees, and would otherwise fire into the trunk it stands in).
        for t in city.trees {
            guard let trunk = (TreeSpecies(rawValue: t.kind) ?? .liveOak).trunk else { continue }
            if let wood = TreeTrunks.mesh(t), let mesh = self.mesh(wood.key, { wood.triangles }) {
                add(instance: mesh, at: CityModel.treeMatrix(t), clipTop: Swift.max(trunk.height, TreeTrunks.shotAbove / Swift.max(t.scale, 0.1)))
                continue
            }
            let r = trunk.radius * t.scale, h = trunk.height * t.scale
            add(capsule: t.position + float3(0, r - 0.3, 0), t.position + float3(0, h - r, 0), radius: r)
        }
        for i in city.props.indices where city.props[i].walk == nil {
            let p = city.props[i]
            let name = city.propModels[Int(p.model)]
            let m: float4x4
            let key: String
            let make: () -> [ShapeReader.Tri]
            if let scan = CityModel.scanned[name] {
                let pitch = RockSeat.tilt(name, p.position.x, p.position.z, yaw: p.yaw, scale: p.scale) { city.groundAt($0, $1) }
                m = float4x4(translation: p.position) * float4x4(rotationY: p.yaw) * float4x4(rotationX: pitch) * float4x4(scale: float3(repeating: p.scale))
                key = "scan:" + scan
                make = { ShapeReader.scan(scan) }
            } else {
                m = float4x4(translation: p.position) * float4x4(rotationY: p.yaw) * float4x4(scale: p.stretch * p.scale)
                key = "model:" + name
                make = { ShapeReader.model(name) }
            }
            if let mesh = self.mesh(key, make) { add(instance: mesh, at: m, prop: Int32(i)) }
        }
        guard let set = city.facades else { return }
        let kit = FacadeTriangles.shared
        for piece in set.pieces where FacadeShapes.opening(piece.module) == nil {
            guard let local = kit[piece.module], !local.isEmpty else { continue }
            let mitre = piece.flags & (FacadePiece.mitreStart | FacadePiece.mitreEnd)
            let key: String
            let make: () -> [ShapeReader.Tri]
            if mitre != 0 {
                // Its ends cut on the slant to meet the next wall, as much as its depth is to its width.
                let shear = (piece.scale.z / piece.scale.x * 1000).rounded() / 1000
                key = "facade:\(piece.module.node):\(mitre):\(shear)"
                make = { local.map { (FacadeTriangles.mitred($0.0, mitre, shear), FacadeTriangles.mitred($0.1, mitre, shear), FacadeTriangles.mitred($0.2, mitre, shear)) } }
            } else {
                key = "facade:" + piece.module.node
                make = { local }
            }
            guard let mesh = self.mesh(key, make) else { continue }
            let f = piece.face
            let m = float4x4(columns: (float4(f.right * piece.scale.x, 0), float4(0, piece.scale.y, 0, 0), float4(f.out * piece.scale.z, 0),
                                       float4(piece.origin, 1)))
            add(instance: mesh, at: m, clipTop: piece.clipTop, metal: true, flags: ShotScene.cut | ShotScene.facade, part: piece.part)
        }
        for fb in set.boxes { add(box: AABB(min: fb.min, max: fb.max), metal: fb.mat.isMetal, flags: ShotScene.cut | ShotScene.facade, part: fb.part) }
    }
}

/// The facade kit's pieces as triangles in their own frames, the solid parts only (not the glass), read from the kit's
/// file without a device.
enum FacadeTriangles {
    static let shared: [FacadeModule: [ShapeReader.Tri]] = {
        let dir = AssetPath.root.appendingPathComponent("models/facade_kit")
        guard let data = try? Data(contentsOf: dir.appendingPathComponent("facade_kit.gltf")),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let bin = try? Data(contentsOf: dir.appendingPathComponent("facade_kit.bin")) else { return [:] }
        let layers = ((json["extras"] as? [String: Any])?["layers"] as? [String]) ?? FacadeLayers.names
        let views = json["bufferViews"] as? [[String: Any]] ?? []
        let accessors = json["accessors"] as? [[String: Any]] ?? []
        let meshes = json["meshes"] as? [[String: Any]] ?? []
        var byName: [String: Int] = [:]
        for n in json["nodes"] as? [[String: Any]] ?? [] { if let name = n["name"] as? String, let mesh = n["mesh"] as? Int { byName[name] = mesh } }
        func offset(_ i: Int) -> (Int, Int) {
            let a = accessors[i], v = views[a["bufferView"] as! Int]
            return ((v["byteOffset"] as? Int ?? 0) + (a["byteOffset"] as? Int ?? 0), a["count"] as! Int)
        }
        var out: [FacadeModule: [ShapeReader.Tri]] = [:]
        for m in FacadeModule.allCases {
            guard let mesh = byName[m.node] else { continue }
            var tris: [ShapeReader.Tri] = []
            for prim in meshes[mesh]["primitives"] as? [[String: Any]] ?? [] {
                guard let pa = (prim["attributes"] as? [String: Int])?["POSITION"], let ia = prim["indices"] as? Int,
                      (prim["material"] as? Int ?? 0) < layers.count else { continue }
                let (po, pc) = offset(pa), (io, ic) = offset(ia)
                bin.withUnsafeBytes { raw in
                    func p(_ k: UInt32) -> float3 {
                        let o = po + Int(k) * 12
                        return float3(raw.loadUnaligned(fromByteOffset: o, as: Float.self), raw.loadUnaligned(fromByteOffset: o + 4, as: Float.self),
                                      raw.loadUnaligned(fromByteOffset: o + 8, as: Float.self))
                    }
                    for t in stride(from: 0, to: ic - 2, by: 3) {
                        let a = raw.loadUnaligned(fromByteOffset: io + t * 4, as: UInt32.self)
                        let b = raw.loadUnaligned(fromByteOffset: io + t * 4 + 4, as: UInt32.self)
                        let c = raw.loadUnaligned(fromByteOffset: io + t * 4 + 8, as: UInt32.self)
                        guard Int(a) < pc && Int(b) < pc && Int(c) < pc else { continue }
                        tris.append((p(a), p(b), p(c)))
                    }
                }
            }
            out[m] = tris
        }
        return out
    }()

    /// A point of a piece's own frame with its ends cut on the slant, as `FacadeMesher` draws a mitred piece: `mitre`
    /// says which ends, `shear` is the piece's depth scale over its width scale.
    static func mitred(_ q: float3, _ mitre: UInt8, _ shear: Float) -> float3 {
        var p = q
        let unit: Float = 3.0
        if mitre & FacadePiece.mitreStart != 0 && p.x < 0.012 { p.x -= p.z * shear }
        if mitre & FacadePiece.mitreEnd != 0 && p.x > unit - 0.012 { p.x += p.z * shear }
        return p
    }
}
