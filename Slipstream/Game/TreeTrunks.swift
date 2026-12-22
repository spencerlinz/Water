import Foundation
import simd

/// The trunks of the big maps' trees as they are drawn, read from the very models the vegetation draws for them, so that
/// what people bump into and what bullets strike is the bark that is there: not a square post round where the trunk
/// ought to be (a live oak's corners stood a hand's width out in the air; a bald cypress's trunk, two metres across and
/// to one side of its middle, was walked and shot straight through).
///
/// Each model is cut across every 10 cm of its height. Where the cut crosses wood (bark; in a model that marks none,
/// anything) the pieces that join up are one cross-section, and its outline is the shape wrapped round them. A
/// trunk is the cross-sections, slice over slice, that stand on one another from near the ground up, near the tree's
/// middle: a stem. Twigs, leaves, roots spread round its foot and the limbs once they have left the middle are not.
///
/// - People bump into each stem as the outline wrapped round its cross-sections over the height of a body
///   (`boxes(_:)`), its sides as rows of boxes (`World.boxes(of:)`).
/// - Bullets strike the drawn triangles of the stems (`mesh(_:)`), as high as the species' trunk goes and at least
///   `shotAbove`. Leaves, the limbs once they have spread out from the middle, and the crown above are shot through.
enum TreeTrunks {
    /// One cross-section of a stem, in the model's own frame (before the tree's turn and size).
    struct Ring {
        var y: Float
        /// Convex, counter-clockwise.
        var outline: [float2]
        var center: float2
        var area: Float
        /// How far the outline reaches from `center`.
        var reach: Float
    }

    /// One drawn model's trunk.
    struct Shape {
        var name: String
        /// Each stem's cross-sections from the bottom up.
        var stems: [[Ring]]
        /// Whether each stem forked from another (a limb, or one of a vase's stems), or stood on its own from low down (a
        /// trunk, though it may only be found some way up, over roots or the tufts round a palm's foot).
        var forked: [Bool]
        /// The drawn triangles of the stems, in the model's frame: what a bullet strikes.
        var wood: [ShapeReader.Tri]
    }

    /// The models are cut this far apart.
    static let step: Float = 0.1
    /// A cross-section of bark smaller than this (a circle about 9 cm across, in the model's units) is a twig: no
    /// trunk, and a bullet goes through it. In a model that marks no wood, a little more (`minLooseArea`): the tufts and
    /// cards at a tree's foot are smaller than that.
    static let minArea: Float = 0.006
    static let minLooseArea: Float = 0.012
    /// A stem's middle is no further than this from the tree's own (in the model's units), or its outline wraps or
    /// comes near the middle: a limb that has spread out from it no longer counts as trunk.
    static let gate: Float = 1.0
    /// A stem starts this low on its model or lower, or forks from one that did.
    static let startBelow: Float = 2.6
    /// The models are cut this high and no higher (in their units): bodies meet a trunk up to 1.9 m on the smallest
    /// tree (half size: 3.8 of the model's metres), bullets up to the species' trunk height (5 at most).
    static let cutTop: Float = 6
    /// A bald cypress's, higher: sunk to the lowest ground round its wide foot, on a river's bank it is walked up to five
    /// metres above that on the uphill side.
    static let cutTopCypress: Float = 8
    /// What people bump into: the stems over the height of a body (above the root flare at the foot, which only the
    /// feet would touch): each that stands on its own, and those that fork from one at knee height or lower (a crepe
    /// myrtle's vase). A limb forking higher is passed under or through, like the leaves: a live oak's, spreading over a
    /// car parked under it, was a wall over the car's roof.
    static let bodyLow: Float = 0.3
    static let bodyHigh: Float = Body.standHeight + 0.1
    /// Bullets meet a trunk at least this high above its foot (in metres), over a body's head.
    static let shotAbove: Float = 2.4
    static let forkBelow: Float = 0.5

    // MARK: the models the vegetation draws

    /// Each species' models, as the vegetation lists them (`Vegetation.loadModels`): `trees.json` with the species
    /// fetched from elsewhere (`scans.json`) in their place, and a species with none drawn as another.
    static let models: [[String]] = {
        let trees = VegetationLoader.manifest("trees.json")?["species"] as? [String: Any] ?? [:]
        let scans = VegetationLoader.manifest("scans.json") ?? [:]
        var species = trees
        for (k, v) in scans["species"] as? [String: Any] ?? [:] { species[k] = v }
        var out = [[String]](repeating: [], count: TreeSpecies.allCases.count)
        for s in TreeSpecies.allCases {
            guard let e = species[s.name] as? [String: Any], let variants = e["variants"] as? [[String: Any]] else { continue }
            for v in variants {
                guard let l0 = v["lod0"] as? String, v["lod1"] is String else { continue }
                // What it is to bump into is kept apart from how it looks (`Tools/freeze_trunks.py`).
                out[Int(s.rawValue)].append(v["collision"] as? String ?? l0)
            }
        }
        let fallback: [TreeSpecies: [TreeSpecies]] = [.palm: [.crepeMyrtle, .liveOak], .cypress: [.pecan, .liveOak], .cedarElm: [.liveOak],
                                                      .pecan: [.cedarElm, .liveOak], .crepeMyrtle: [.liveOak], .juniper: [.liveOak],
                                                      .bush: [.crepeMyrtle], .liveOak: [.cedarElm, .pecan]]
        for s in TreeSpecies.allCases where out[Int(s.rawValue)].isEmpty {
            for f in fallback[s] ?? [] where !out[Int(f.rawValue)].isEmpty {
                out[Int(s.rawValue)] = out[Int(f.rawValue)]
                break
            }
        }
        return out
    }()

    /// The model a tree is drawn as, picked from its place as the vegetation picks it (`Vegetation.modelIndex`).
    static func model(_ t: CityTree) -> String? {
        let list = models[Int(Swift.min(t.kind, UInt8(models.count - 1)))]
        guard !list.isEmpty else { return nil }
        return list[Swift.min(list.count - 1, Int(PlaceHash.unit(t.position.x, t.position.z, 7) * Float(list.count)))]
    }

    private static var cache: [String: Shape] = [:]
    private static let lock = NSLock()

    /// A model's trunk, fitted the first time it is asked for. Safe from several threads.
    static func shape(_ relative: String) -> Shape {
        lock.lock()
        if let s = cache[relative] {
            lock.unlock()
            return s
        }
        lock.unlock()
        let (wood, all) = read(relative)
        // A model that marks no wood (a scan, all of it leaf cards to the shader) is cut whole.
        let s = wood.isEmpty ? fit(relative, all, least: minLooseArea) : fit(relative, wood, least: minArea)
        lock.lock()
        cache[relative] = s
        lock.unlock()
        return s
    }

    /// The trunk of the model a tree is drawn as.
    static func shape(_ t: CityTree) -> Shape? {
        guard TreeSpecies(rawValue: t.kind)?.trunk != nil, let m = model(t) else { return nil }
        let s = shape(m)
        return s.stems.isEmpty ? nil : s
    }

    // MARK: where a tree's trunk is

    /// What people bump into, in the world: each stem that leaves the ground or forks below the waist, as the outline
    /// wrapped round its cross-sections over the height of a body (`bodyLow` to `bodyHigh` above the tree's foot), and
    /// how high above the foot it starts. Stems closer together than a body is wide (`Body.halfWidth * 2`), which
    /// nobody could pass between, are one: the outline wrapped round them all.
    static func footprint(_ t: CityTree, ground: ((Float, Float) -> Float)? = nil) -> [(outline: [float2], from: Float)] {
        guard let shape = shape(t) else { return [] }
        // A cypress, wide at the foot and narrowing all the way up: the bark that is at the height of a body standing on the
        // ground there, which on a bank is low on one side of the trunk and high on the other.
        if t.kind == TreeSpecies.cypress.rawValue, let ground {
            let m = CityModel.treeMatrix(t)
            var stems: [(outline: [float2], from: Float)] = []
            for (k, stem) in shape.stems.enumerated() where !shape.forked[k] {
                var pts: [float2] = []
                for r in stem {
                    for p in r.outline {
                        let w = m.transformPoint(float3(p.x, r.y, p.y)), up = w.y - ground(w.x, w.z)
                        if up > 0.1 && up < bodyHigh { pts.append(float2(w.x, w.z)) }
                    }
                }
                let h = hull(pts)
                if h.count >= 3 { stems.append((h, 0)) }
            }
            if !stems.isEmpty { return stems }
        }
        return footprint(shape, at: CityModel.treeMatrix(t), scale: t.scale)
    }

    /// The same for any trunk placed by `m` (its size `scale`): a city tree's, or a prop tree's on a team map.
    static func footprint(_ shape: Shape, at m: float4x4, scale: Float) -> [(outline: [float2], from: Float)] {
        var stems: [(outline: [float2], from: Float)] = []
        for (k, stem) in shape.stems.enumerated() {
            guard let first = stem.first, !shape.forked[k] || first.y * scale <= forkBelow else { continue }
            var pts: [float2] = []
            for r in stem {
                let y = r.y * scale
                guard y >= bodyLow && y <= bodyHigh else { continue }
                for p in r.outline {
                    let w = m.transformPoint(float3(p.x, 0, p.y))
                    pts.append(float2(w.x, w.z))
                }
            }
            let h = hull(pts)
            if h.count >= 3 { stems.append((h, Swift.max(0, (first.y - step * 0.5) * scale))) }
        }
        // Join those too close to pass between, until no two are.
        var joined = true
        while joined {
            joined = false
            search: for i in stems.indices {
                for j in stems.indices where j > i && apart(stems[i].outline, stems[j].outline) < Body.halfWidth * 2 {
                    stems[i] = (hull(stems[i].outline + stems[j].outline), Swift.min(stems[i].from, stems[j].from))
                    stems.remove(at: j)
                    joined = true
                    break search
                }
            }
        }
        return stems
    }

    /// How far apart two convex outlines are, along the direction they are furthest apart in among their sides' (less
    /// than nothing when they overlap).
    static func apart(_ a: [float2], _ b: [float2]) -> Float {
        var best = -Float.greatestFiniteMagnitude
        for poly in [a, b] {
            for i in poly.indices {
                let e = poly[(i + 1) % poly.count] - poly[i]
                let l = length(e)
                guard l > 1e-6 else { continue }
                let n = float2(-e.y, e.x) / l
                var a0 = Float.greatestFiniteMagnitude, a1 = -Float.greatestFiniteMagnitude
                var b0 = Float.greatestFiniteMagnitude, b1 = -Float.greatestFiniteMagnitude
                for p in a {
                    a0 = Swift.min(a0, dot(p, n))
                    a1 = Swift.max(a1, dot(p, n))
                }
                for p in b {
                    b0 = Swift.min(b0, dot(p, n))
                    b1 = Swift.max(b1, dot(p, n))
                }
                best = Swift.max(best, Swift.max(b0 - a1, a0 - b1))
            }
        }
        return best
    }

    /// The boxes a tree's trunk collides as: each stem's footprint (`footprint`), standing from just under the ground
    /// (one that forks from another above it as well: nothing to stoop under, or for a bot's map to see a way under)
    /// to the trunk's height, as rows of boxes. Nil for a tree whose drawn trunk can't be found: its old post stands.
    static func boxes(_ t: CityTree, ground: ((Float, Float) -> Float)? = nil) -> [AABB]? {
        guard let kind = TreeSpecies(rawValue: t.kind), let trunk = kind.trunk else { return nil }
        let stems = footprint(t, ground: ground)
        guard !stems.isEmpty else { return nil }
        // (A cypress's goes on over the head of anyone who could stand on the bank above it.)
        let top = t.position.y + Swift.max(trunk.height * t.scale, bodyHigh) + (kind == .cypress ? 3 : 0)
        return World.boxes(of: stems.map { Prism(points: $0.outline, y0: t.position.y - 0.3, y1: top) })
    }

    /// The drawn wood a tree's bullets meet, as a model of its own (`ShotScene` places a copy with the tree's matrix).
    static func mesh(_ t: CityTree) -> (key: String, triangles: [ShapeReader.Tri])? {
        guard let m = model(t), TreeSpecies(rawValue: t.kind)?.trunk != nil else { return nil }
        let s = shape(m)
        return s.wood.isEmpty ? nil : ("trunk:" + m, s.wood)
    }

    // MARK: fitting

    /// Cuts a model's triangles across every `step` of its height and follows its stems up (see the type's comment),
    /// counting cross-sections of `least` area or more.
    static func fit(_ name: String, _ tris: [ShapeReader.Tri], least: Float) -> Shape {
        guard !tris.isEmpty else { return Shape(name: name, stems: [], forked: [], wood: []) }
        var top: Float = 0
        for t in tris { top = Swift.max(top, t.0.y, t.1.y, t.2.y) }
        let count = Swift.max(1, Int((Swift.min(top, name.contains("cypress") ? cutTopCypress : cutTop) / step).rounded(.up)))
        // Which triangles each cut crosses.
        var crossing = [[Int32]](repeating: [], count: count)
        for (i, t) in tris.enumerated() {
            let lo = Swift.min(t.0.y, t.1.y, t.2.y), hi = Swift.max(t.0.y, t.1.y, t.2.y)
            let k0 = Swift.max(0, Int((lo / step - 0.5).rounded(.up))), k1 = Swift.min(count - 1, Int((hi / step - 0.5).rounded(.down)))
            if k0 <= k1 { for k in k0...k1 { crossing[k].append(Int32(i)) } }
        }
        var stems: [[Ring]] = []
        var forked: [Bool] = []
        var growing: [Int] = []
        var isWood = [Bool](repeating: false, count: tris.count)
        // Each cut's stem cross-sections.
        var stemRings = [[Ring]](repeating: [], count: count)
        for k in 0..<count {
            let y = (Float(k) + 0.5) * step
            let sections = cut(tris, crossing[k], at: y)
            var rings: [(ring: Ring, tris: [Int32])] = []
            for group in sections {
                let h = hull(group.points)
                let (area, center) = areaAndCenter(h)
                guard area >= least else { continue }
                var reach: Float = 0
                for p in h { reach = Swift.max(reach, length(p - center)) }
                rings.append((Ring(y: y, outline: simplify(h), center: center, area: area, reach: reach), group.tris))
            }
            // Biggest first, so a trunk keeps its stem where it forks.
            rings.sort { (a: (ring: Ring, tris: [Int32]), b: (ring: Ring, tris: [Int32])) -> Bool in
                if a.ring.area != b.ring.area { return a.ring.area > b.ring.area }
                if a.ring.center.x != b.ring.center.x { return a.ring.center.x < b.ring.center.x }
                return a.ring.center.y < b.ring.center.y
            }
            var next: [Int] = []
            for (ring, crossed) in rings {
                var stem = false
                if nearMiddle(ring) {
                    let under = growing.filter { touches(stems[$0].last!, ring) }
                    if let s = under.first(where: { !next.contains($0) }) {
                        stems[s].append(ring)
                        next.append(s)
                        stem = true
                    } else if !under.isEmpty || y <= startBelow {
                        stems.append([ring])
                        forked.append(!under.isEmpty)
                        next.append(stems.count - 1)
                        stem = true
                    }
                }
                if stem { stemRings[k].append(ring) }
                if stem { for i in crossed { isWood[Int(i)] = true } }
            }
            growing = next
        }
        // A stem of one or two cross-sections is a knot or a stray piece, not a trunk.
        let kept = stems.indices.filter { stems[$0].count >= 3 }
        forked = kept.map { forked[$0] }
        stems = kept.map { stems[$0] }
        // What bullets meet: the triangles that made up a stem, and those lying wholly between two cuts beside one (a
        // short triangle no cut crosses).
        var wood: [ShapeReader.Tri] = []
        for (i, t) in tris.enumerated() {
            if isWood[i] {
                wood.append(t)
                continue
            }
            let c = (t.0 + t.1 + t.2) / 3
            let k = Int((c.y / step).rounded(.down))
            guard k >= 0 && k < count else { continue }
            var near = false
            for j in Swift.max(0, k - 1)...Swift.min(count - 1, k + 1) where !near {
                near = stemRings[j].contains { PropCollider.distance(float2(c.x, c.z), to: $0.outline) <= 0.03 }
            }
            if near { wood.append(t) }
        }
        return Shape(name: name, stems: stems, forked: forked, wood: wood)
    }

    /// Near enough the tree's middle to be its trunk: its middle within `gate`, or its outline round or near the middle.
    private static func nearMiddle(_ r: Ring) -> Bool {
        if length(r.center) <= gate { return true }
        return PropCollider.distance(.zero, to: r.outline) <= 0.3
    }

    /// Whether a cross-section stands on another (their circles meet, give or take a few centimetres).
    private static func touches(_ a: Ring, _ b: Ring) -> Bool {
        length(a.center - b.center) <= a.reach + b.reach + 0.05
    }

    /// Where a cut at height `y` crosses the triangles listed: the pieces that join up, each its points and triangles.
    static func cut(_ tris: [ShapeReader.Tri], _ list: [Int32], at y: Float) -> [(points: [float2], tris: [Int32])] {
        var ends: [(float2, float2)] = []
        var owner: [Int32] = []
        for i in list {
            let t = tris[Int(i)]
            var got: [float2] = []
            for (p, q) in [(t.0, t.1), (t.1, t.2), (t.2, t.0)] where (p.y - y) * (q.y - y) < 0 {
                let f = (y - p.y) / (q.y - p.y)
                let r = p + (q - p) * f
                got.append(float2(r.x, r.z))
            }
            if got.count == 2 {
                ends.append((got[0], got[1]))
                owner.append(i)
            }
        }
        guard !ends.isEmpty else { return [] }
        // Pieces sharing an end (within 2 mm) join.
        var parent = Array(0..<ends.count)
        func find(_ i: Int) -> Int {
            var i = i
            while parent[i] != i {
                parent[i] = parent[parent[i]]
                i = parent[i]
            }
            return i
        }
        let tol: Float = 0.002
        var at: [Int64: Int] = [:]
        at.reserveCapacity(ends.count * 2)
        func key(_ x: Int64, _ z: Int64) -> Int64 { x << 32 | (z & 0xFFFF_FFFF) }
        for (i, e) in ends.enumerated() {
            for p in [e.0, e.1] {
                let kx = Int64((p.x / tol).rounded()), kz = Int64((p.y / tol).rounded())
                for dx in Int64(-1)...Int64(1) {
                    for dz in Int64(-1)...Int64(1) {
                        guard let j = at[key(kx + dx, kz + dz)] else { continue }
                        let a = find(i), b = find(j)
                        if a != b { parent[a] = b }
                    }
                }
                at[key(kx, kz)] = i
            }
        }
        // In the order of each piece's first segment, the same on every Mac.
        var index: [Int: Int] = [:]
        var out: [(points: [float2], tris: [Int32])] = []
        for i in ends.indices {
            let r = find(i)
            if let g = index[r] {
                out[g].points += [ends[i].0, ends[i].1]
                out[g].tris.append(owner[i])
            } else {
                index[r] = out.count
                out.append(([ends[i].0, ends[i].1], [owner[i]]))
            }
        }
        return out
    }

    /// The convex outline round points, counter-clockwise.
    static func hull(_ points: [float2]) -> [float2] {
        let p = points.sorted { $0.x != $1.x ? $0.x < $1.x : $0.y < $1.y }
        guard p.count > 2 else { return p }
        func turn(_ o: float2, _ a: float2, _ b: float2) -> Float { (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x) }
        var lower: [float2] = [], upper: [float2] = []
        for q in p {
            while lower.count >= 2 && turn(lower[lower.count - 2], lower[lower.count - 1], q) <= 0 { lower.removeLast() }
            lower.append(q)
        }
        for q in p.reversed() {
            while upper.count >= 2 && turn(upper[upper.count - 2], upper[upper.count - 1], q) <= 0 { upper.removeLast() }
            upper.append(q)
        }
        return Array(lower.dropLast()) + Array(upper.dropLast())
    }

    /// An outline's area and the middle of it.
    static func areaAndCenter(_ h: [float2]) -> (Float, float2) {
        guard h.count >= 3 else { return (0, h.isEmpty ? .zero : h.reduce(float2.zero, +) / Float(h.count)) }
        var a: Float = 0
        var c = float2.zero
        for i in h.indices {
            let p = h[i], q = h[(i + 1) % h.count]
            let w = p.x * q.y - q.x * p.y
            a += w
            c += (p + q) * w
        }
        guard abs(a) > 1e-9 else { return (0, h.reduce(float2.zero, +) / Float(h.count)) }
        return (abs(a) * 0.5, c / (3 * a))
    }

    /// An outline with no more than 16 corners: the corners furthest from the line their neighbours make are kept.
    static func simplify(_ h: [float2]) -> [float2] {
        var out = h
        while out.count > 16 {
            var worst = 0
            var least = Float.greatestFiniteMagnitude
            for i in out.indices {
                let a = out[(i + out.count - 1) % out.count], p = out[i], b = out[(i + 1) % out.count]
                let ab = b - a
                let l = length(ab)
                let d = l > 1e-6 ? abs(ab.x * (p.y - a.y) - ab.y * (p.x - a.x)) / l : 0
                if d < least {
                    least = d
                    worst = i
                }
            }
            // The corner nearest the line between its neighbours goes: the thinnest sliver of the outline is lost.
            out.remove(at: worst)
        }
        return out
    }

    // MARK: reading a model

    /// A vegetation model's triangles (`vegetation/<relative>`), all of them and those that are wood: what isn't a leaf
    /// card (`kind` in the material's extras, as the vegetation shader reads it).
    static func read(_ relative: String) -> (wood: [ShapeReader.Tri], all: [ShapeReader.Tri]) {
        let file = VegetationLoader.root.appendingPathComponent(relative)
        guard let data = try? Data(contentsOf: file),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let uri = (json["buffers"] as? [[String: Any]])?.first?["uri"] as? String,
              let blob = try? Data(contentsOf: file.deletingLastPathComponent().appendingPathComponent(uri)),
              let prims = ((json["meshes"] as? [[String: Any]])?.first)?["primitives"] as? [[String: Any]] else { return ([], []) }
        let views = json["bufferViews"] as? [[String: Any]] ?? []
        let accessors = json["accessors"] as? [[String: Any]] ?? []
        let mats = json["materials"] as? [[String: Any]] ?? []
        func place(_ i: Int) -> (offset: Int, count: Int, stride: Int, type: Int)? {
            guard i >= 0, i < accessors.count, let v = accessors[i]["bufferView"] as? Int, v >= 0, v < views.count,
                  let n = accessors[i]["count"] as? Int else { return nil }
            let offset = (views[v]["byteOffset"] as? Int ?? 0) + (accessors[i]["byteOffset"] as? Int ?? 0)
            return (offset, n, views[v]["byteStride"] as? Int ?? 0, accessors[i]["componentType"] as? Int ?? 5126)
        }
        var wood: [ShapeReader.Tri] = [], all: [ShapeReader.Tri] = []
        blob.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            for p in prims {
                guard let pa = (p["attributes"] as? [String: Int])?["POSITION"], let ia = p["indices"] as? Int,
                      let pp = place(pa), let ip = place(ia) else { continue }
                let stride = pp.stride > 0 ? pp.stride : 12
                guard pp.count > 0, pp.offset + (pp.count - 1) * stride + 12 <= raw.count else { continue }
                var points: [float3] = []
                points.reserveCapacity(pp.count)
                for k in 0..<pp.count {
                    let o = pp.offset + k * stride
                    let x = raw.loadUnaligned(fromByteOffset: o, as: Float.self)
                    let y = raw.loadUnaligned(fromByteOffset: o + 4, as: Float.self)
                    let z = raw.loadUnaligned(fromByteOffset: o + 8, as: Float.self)
                    points.append(float3(x, y, z))
                }
                let size = ip.type == 5125 ? 4 : ip.type == 5123 ? 2 : 1
                guard ip.offset + ip.count * size <= raw.count else { continue }
                var idx: [Int] = []
                idx.reserveCapacity(ip.count)
                for k in 0..<ip.count {
                    switch size {
                    case 4: idx.append(Int(raw.loadUnaligned(fromByteOffset: ip.offset + k * 4, as: UInt32.self)))
                    case 2: idx.append(Int(raw.loadUnaligned(fromByteOffset: ip.offset + k * 2, as: UInt16.self)))
                    default: idx.append(Int(raw.loadUnaligned(fromByteOffset: ip.offset + k, as: UInt8.self)))
                    }
                }
                var material: [String: Any] = [:]
                if let m = p["material"] as? Int, m >= 0, m < mats.count { material = mats[m] }
                let kind = (material["extras"] as? [String: Any])?["kind"] as? String ?? "bark"
                var k = 0
                while k + 2 < idx.count {
                    let a = idx[k], b = idx[k + 1], c = idx[k + 2]
                    k += 3
                    guard a < points.count, b < points.count, c < points.count else { continue }
                    let t: ShapeReader.Tri = (points[a], points[b], points[c])
                    all.append(t)
                    if kind != "leaf" { wood.append(t) }
                }
            }
        }
        return (wood, all)
    }
}

// MARK: the team maps' trees

extension TreeTrunks {
    /// A tree placed as a prop on a team map (an olive, a cypress, a pine: `WalkThrough.foliage`), fitted from its model
    /// as a city tree's is, the first time it is asked for. Nil when it has no trunk to find.
    static func shape(prop name: String) -> Shape? {
        let key = "model:" + name
        lock.lock()
        if let s = cache[key] {
            lock.unlock()
            return s.stems.isEmpty ? nil : s
        }
        lock.unlock()
        let s = fit(key, ShapeReader.model(name), least: minLooseArea)
        lock.lock()
        cache[key] = s
        lock.unlock()
        return s.stems.isEmpty ? nil : s
    }

    /// Where its trunk stands on its own to (in the model's units): the highest cross-section of a stem that rose from
    /// low down rather than forking from another.
    static func trunkTop(_ s: Shape) -> Float {
        s.stems.indices.filter { !s.forked[$0] }.compactMap { s.stems[$0].last?.y }.max() ?? 0
    }

    static func matrix(_ p: PropPlacement) -> float4x4 {
        float4x4(translation: p.position) * float4x4(rotationY: p.yaw) * float4x4(scale: float3(repeating: p.scale))
    }

    /// What people bump into for a prop tree, as for a city tree (`boxes(_:)`): its stems' outline over a body's height,
    /// standing to the trunk's own height. Nil when its trunk can't be found.
    static func boxes(prop p: PropPlacement) -> [AABB]? {
        guard let s = shape(prop: p.name) else { return nil }
        let stems = footprint(s, at: matrix(p), scale: p.scale)
        guard !stems.isEmpty else { return nil }
        let top = p.position.y + Swift.max(trunkTop(s) * p.scale, bodyHigh)
        return World.boxes(of: stems.map { Prism(points: $0.outline, y0: p.position.y - 0.3, y1: top) })
    }

    /// The drawn wood a prop tree's bullets meet, and where it is cut off (in the model's units): its trunk's height, or
    /// `shotAbove` at least.
    static func mesh(prop p: PropPlacement) -> (key: String, triangles: [ShapeReader.Tri], clipTop: Float)? {
        guard let s = shape(prop: p.name), !s.wood.isEmpty else { return nil }
        return ("trunk:model:" + p.name, s.wood, Swift.max(trunkTop(s), shotAbove / Swift.max(p.scale, 0.1)))
    }
}
