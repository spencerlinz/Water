import Foundation
import simd

// The rubble a building leaves where parts of it came down (`GameCollapse.swift`). It is worked out from which parts are
// down and nothing else, in whatever order they came down, so every Mac makes the same heap and someone joining later
// makes it too from the list of what is down.
//
// Each part that is down drops what it was made of, bulked up as rubble is, straight down onto the first thing still
// standing under it: a floor still up, or the ground floor, or the ground round the building. A wall topples out more
// than in, further the higher it stood; a floor lands where it was. On each floor the rubble slumps until no step in it
// is taller than a soldier walks up (`maxStep`), and it never piles so high under a floor still standing that there is
// no room to stand. What is left is a field of heights on a half-metre grid for each floor it lies on: collided with as
// boxes, met by bullets as the surface (`HeapField.raycast`), and drawn as that surface with lumps, slabs and pieces of
// wall lying on it.

/// The rubble's surface, on each floor it lies on: what bullets meet.
struct HeapField {
    static let cell: Float = 0.5
    /// Most a step in the rubble rises from one cell to the next: well under what a soldier walks up (0.46 m).
    static let maxStep: Float = 0.28

    struct Layer {
        /// What it lies on and its top, at each cell (row by row in z); `nan` floor where this layer has no floor.
        var floor: [Float]
        var top: [Float]
        var bounds: AABB
    }

    var x0: Float = 0
    var z0: Float = 0
    var nx = 0
    var nz = 0
    var layers: [Layer] = []
    var bounds = AABB(min: float3(repeating: .greatestFiniteMagnitude), max: float3(repeating: -.greatestFiniteMagnitude))

    var isEmpty: Bool { layers.isEmpty }

    @inline(__always) func index(_ x: Float, _ z: Float) -> Int? {
        let i = Int(((x - x0) / HeapField.cell).rounded(.down)), k = Int(((z - z0) / HeapField.cell).rounded(.down))
        guard i >= 0, k >= 0, i < nx, k < nz else { return nil }
        return k * nx + i
    }

    /// The rubble's top at a point on a layer, smoothed between cells as it is drawn, or nil where there is none.
    func height(_ l: Layer, _ x: Float, _ z: Float) -> Float? {
        guard let c = index(x, z), l.top[c] > l.floor[c] + 0.02 else { return nil }
        let fx = (x - x0) / HeapField.cell - 0.5, fz = (z - z0) / HeapField.cell - 0.5
        let i = Int(fx.rounded(.down)), k = Int(fz.rounded(.down))
        let tx = fx - Float(i), tz = fz - Float(k)
        func at(_ a: Int, _ b: Int) -> Float {
            let ia = Swift.min(Swift.max(a, 0), nx - 1), kb = Swift.min(Swift.max(b, 0), nz - 1)
            let j = kb * nx + ia
            return l.floor[j].isNaN ? l.top[c] : l.top[j]
        }
        let h0 = at(i, k) + (at(i + 1, k) - at(i, k)) * tx, h1 = at(i, k + 1) + (at(i + 1, k + 1) - at(i, k + 1)) * tx
        return h0 + (h1 - h0) * tz
    }

    /// Where a ray (`dir` of length one) first meets the rubble within `maxT`, marching across it a step at a time.
    func raycast(origin o: float3, dir d: float3, maxT: Float) -> (t: Float, normal: float3)? {
        guard !layers.isEmpty else { return nil }
        let inv = float3(1 / (abs(d.x) > 1e-8 ? d.x : 1e-8), 1 / (abs(d.y) > 1e-8 ? d.y : 1e-8), 1 / (abs(d.z) > 1e-8 ? d.z : 1e-8))
        var best: (t: Float, normal: float3)?
        for l in layers {
            guard let enter = l.bounds.raycast(origin: o, invDir: inv, maxT: best?.t ?? maxT) else { continue }
            // Where it leaves the layer's box.
            let t0 = (l.bounds.min - o) * inv, t1 = (l.bounds.max - o) * inv
            let leave = Swift.min(simd_reduce_min(simd_max(t0, t1)), best?.t ?? maxT)
            let step: Float = 0.2
            var prev = enter
            var t = enter
            while t <= leave {
                let p = o + d * t
                if let h = height(l, p.x, p.z), p.y <= h, let c = index(p.x, p.z), p.y >= l.floor[c] - 0.05 {
                    // Between the last step above it and this one.
                    var lo = prev, hi = t
                    for _ in 0..<5 {
                        let m = (lo + hi) * 0.5
                        let q = o + d * m
                        if let hm = height(l, q.x, q.z), q.y <= hm { hi = m } else { lo = m }
                    }
                    let q = o + d * hi
                    let e = HeapField.cell
                    let hx0 = height(l, q.x - e, q.z) ?? q.y, hx1 = height(l, q.x + e, q.z) ?? q.y
                    let hz0 = height(l, q.x, q.z - e) ?? q.y, hz1 = height(l, q.x, q.z + e) ?? q.y
                    var n = normalize(float3(-(hx1 - hx0) / (2 * e), 1, -(hz1 - hz0) / (2 * e)))
                    if dot(n, d) > 0 { n = -n }
                    if hi < (best?.t ?? .greatestFiniteMagnitude) { best = (hi, n) }
                    break
                }
                prev = t
                t += step
            }
        }
        return best
    }
}

/// A heap, made: its surface, its collision, and what is drawn.
struct CollapseHeap {
    var field = HeapField()
    var boxes: [AABB] = []
    var mesh = HoleMesh()

    /// How much more room rubble takes than the wall or floor it was.
    static let bulking: Float = 1.45
    /// How far round a building its rubble can land: further from a taller one, whose walls fall further out and whose
    /// heap spreads wider.
    static func margin(_ b: StructureBuilding) -> Float {
        // A bridge's spans come down flat, its columns round their feet; a piece out in the open leaves no heap, but its
        // boards and panels fly a little way.
        if b.bridge { return 6 }
        if b.piece { return 1.5 }
        // A tower's comes down from so high that it lands wide: a third of its height out, up to 45 m.
        if b.tower { return Swift.min(45, Swift.max(15, (b.roofTop - b.base) * 0.3)) }
        return Swift.min(12, Swift.max(4.5, Float(b.storeys) * 1.1))
    }

    /// The heap of building `bi` with the parts in `down` down. `ground` is the ground's height outside it.
    static func make(_ s: CityStructure, building bi: Int32, down: PartBits, city: CityModel) -> CollapseHeap {
        var out = CollapseHeap()
        let b = s.buildings[Int(bi)]
        guard !b.piece else { return out }
        let cell = HeapField.cell
        let margin = CollapseHeap.margin(b)
        var lo = float2(b.x0 - margin, b.z0 - margin), hi = float2(b.x1 + margin, b.z1 + margin)
        if b.bridge {
            // A bridge is long: its heap is only round what of it is down.
            var a = float2(repeating: .greatestFiniteMagnitude), z = -a
            for id in b.parts where id != b.foundation && down.contains(id) {
                let r = s.bounds(id)
                guard r.min.x <= r.max.x else { continue }
                a = simd_min(a, float2(r.min.x, r.min.z))
                z = simd_max(z, float2(r.max.x, r.max.z))
            }
            guard a.x <= z.x else { return out }
            lo = simd_max(lo, a - margin)
            hi = simd_min(hi, z + margin)
        }
        let x0 = lo.x, z0 = lo.y
        let nx = Int(((hi.x - x0) / cell).rounded(.up)), nz = Int(((hi.y - z0) / cell).rounded(.up))
        guard nx > 0, nz > 0, nx * nz < 400_000 else { return out }
        let n = nx * nz
        @inline(__always) func center(_ c: Int) -> float2 { float2(x0 + (Float(c % nx) + 0.5) * cell, z0 + (Float(c / nx) + 0.5) * cell) }
        let ids = Array(b.parts)
        let isDown: (UInt32) -> Bool = { $0 != b.foundation && down.contains($0) }
        guard ids.contains(where: isDown) else { return out }
        let boxesOf = s.boxes(of: bi, in: city)
        func ownBoxes(_ id: UInt32) -> [AABB] {
            (boxesOf[id] ?? []).compactMap { i -> AABB? in
                let box = city.boxes[Int(i)]
                return box.part == id ? AABB(min: box.min, max: box.max) : nil
            }
        }
        func cells(_ r: AABB, _ body: (Int) -> Void) {
            let i0 = Swift.max(0, Int(((r.min.x - x0) / cell).rounded(.down))), i1 = Swift.min(nx - 1, Int(((r.max.x - x0) / cell).rounded(.down)))
            let k0 = Swift.max(0, Int(((r.min.z - z0) / cell).rounded(.down))), k1 = Swift.min(nz - 1, Int(((r.max.z - z0) / cell).rounded(.down)))
            guard i0 <= i1, k0 <= k1 else { return }
            for k in k0...k1 {
                for i in i0...i1 {
                    let c = k * nx + i
                    let p = center(c)
                    if p.x >= r.min.x && p.x <= r.max.x && p.y >= r.min.z && p.y <= r.max.z { body(c) }
                }
            }
        }

        // The floors rubble can lie on: the ground (the ground floor inside, the ground outside), then each storey's floor
        // where it still stands.
        // (A tower's sections have no floors in them for rubble to lie on: only the ground.)
        let storeys = b.tower ? 0 : b.storeys
        var floors = [[Float]](repeating: [Float](repeating: .nan, count: n), count: storeys + 1)
        for c in 0..<n {
            let p = center(c)
            if !b.bridge && p.x > b.x0 && p.x < b.x1 && p.y > b.z0 && p.y < b.z1 {
                floors[0][c] = b.base + 0.02
            } else if let other = s.building(at: float3(p.x, city.heightAt(p.x, p.y) + 0.5, p.y)), other != bi {
                continue
            } else {
                floors[0][c] = city.heightAt(p.x, p.y)
            }
        }
        for id in ids where !isDown(id) {
            let pi = s.info(id)
            guard pi.kind == .slab, Int(pi.storey) + 1 <= storeys else { continue }
            let l = Int(pi.storey) + 1
            for r in ownBoxes(id) {
                cells(r) { c in floors[l][c] = floors[l][c].isNaN ? r.max.y : Swift.max(floors[l][c], r.max.y) }
            }
        }
        // What still stands in the way on each floor: the walls on it.
        var blocked = [[Bool]](repeating: [Bool](repeating: false, count: n), count: storeys + 1)
        for id in ids where !isDown(id) {
            let pi = s.info(id)
            guard pi.kind.isWall || pi.kind == .stair || pi.kind == .roofUnit || pi.kind == .block || pi.kind == .column else { continue }
            for r in ownBoxes(id) where r.max.y - r.min.y > 0.5 {
                cells(r) { c in
                    for l in 0...storeys where !floors[l][c].isNaN {
                        let f = floors[l][c]
                        if r.min.y < f + 1.0 && r.max.y > f + 0.4 { blocked[l][c] = true }
                    }
                }
            }
        }
        // The lowest floor still standing over each cell of each layer: rubble under it leaves room to stand.
        var ceiling = [[Float]](repeating: [Float](repeating: .greatestFiniteMagnitude, count: n), count: storeys + 1)
        for l in 0..<storeys {
            for c in 0..<n where !floors[l][c].isNaN {
                for u in (l + 1)...storeys where !floors[u][c].isNaN {
                    ceiling[l][c] = floors[u][c] - 0.3
                    break
                }
            }
        }

        // A tower's sections still standing over where others have gone (held up by those either side), and a bridge's
        // spans still standing: room under them.
        if b.tower || b.bridge {
            for id in ids where !isDown(id) && (s.info(id).kind == .block || s.info(id).kind == .deck) {
                for r in ownBoxes(id) where r.min.y > b.base + 0.5 {
                    cells(r) { c in
                        if !floors[0][c].isNaN { ceiling[0][c] = Swift.min(ceiling[0][c], r.min.y - 0.3) }
                    }
                }
            }
        }

        // Each part that is down, dropped.
        var depth = [[Float]](repeating: [Float](repeating: 0, count: n), count: storeys + 1)
        let area = cell * cell
        for id in ids where isDown(id) {
            let pi = s.info(id)
            let src = s.bounds(id)
            guard src.min.x <= src.max.x else { continue }
            let volume = s.volume[Int(id) - 1] * bulking
            guard volume > 0.01 else { continue }
            let h = src.max.y - src.min.y
            var foot = src
            foot.min.y = -.greatestFiniteMagnitude
            foot.max.y = .greatestFiniteMagnitude
            if pi.kind.isWall && pi.side < 4 {
                // Out from the building most, further the higher it stood; along the wall a little.
                let out = 0.45 * h + 0.3 * Swift.max(0, src.min.y - b.base), inward = 0.25 * h
                switch pi.side {
                case 0: foot.min.z -= out; foot.max.z += inward; foot.min.x -= 0.3; foot.max.x += 0.3
                case 1: foot.max.z += out; foot.min.z -= inward; foot.min.x -= 0.3; foot.max.x += 0.3
                case 2: foot.min.x -= out; foot.max.x += inward; foot.min.z -= 0.3; foot.max.z += 0.3
                default: foot.max.x += out; foot.min.x -= inward; foot.min.z -= 0.3; foot.max.z += 0.3
                }
            } else if pi.kind == .block {
                // A tower's section scatters as it comes down, the further the higher it was.
                let spread = Swift.min(margin * 0.9, 0.4 + 0.22 * Swift.max(0, src.min.y - b.base))
                foot.min.x -= spread; foot.max.x += spread; foot.min.z -= spread; foot.max.z += spread
            } else if pi.kind == .deck {
                // A span of deck comes down flat, barely past its edges.
                foot.min.x -= 1; foot.max.x += 1; foot.min.z -= 1; foot.max.z += 1
            } else if pi.kind == .column {
                // A column crumbles round its foot, the further the taller it was.
                let spread = Swift.min(margin * 0.9, 1 + 0.12 * h)
                foot.min.x -= spread; foot.max.x += spread; foot.min.z -= spread; foot.max.z += spread
            } else if pi.kind == .divider {
                let across = 0.35 * h
                if b.alongX { foot.min.z -= across; foot.max.z += across } else { foot.min.x -= across; foot.max.x += across }
            } else {
                foot.min.x -= 0.4; foot.max.x += 0.4; foot.min.z -= 0.4; foot.max.z += 0.4
            }
            // More of it close under where it was.
            var spots: [(c: Int, w: Float)] = []
            var total: Float = 0
            cells(foot) { c in
                let p = center(c)
                let dx = Swift.max(src.min.x - p.x, p.x - src.max.x, 0), dz = Swift.max(src.min.z - p.y, p.y - src.max.z, 0)
                let w = pi.kind == .block ? Swift.max(0.02, 1 - (dx + dz) / (foot.max.x - src.max.x + 0.5))
                    : Swift.max(0.2, 1 - (dx + dz) * 0.3)
                spots.append((c, w))
                total += w
            }
            guard total > 0 else { continue }
            for (c, w) in spots {
                // Onto the highest floor still standing under it, if it isn't in the way there.
                var landed = -1
                for l in stride(from: storeys, through: 0, by: -1) where !floors[l][c].isNaN && floors[l][c] <= src.min.y + 0.05 {
                    if !blocked[l][c] { landed = l }
                    break
                }
                guard landed >= 0 else { continue }
                depth[landed][c] += volume * w / total / area
            }
        }

        // Each floor's rubble slumps until no step is too tall, and leaves room to stand under a floor over it.
        for l in 0...storeys {
            var any = false
            for c in 0..<n where depth[l][c] > 0 { any = true; break }
            guard any else { continue }
            let fl = floors[l], bl = blocked[l]
            var d = depth[l]
            for _ in 0..<64 {
                var delta = [Float](repeating: 0, count: n)
                var moved = false
                for c in 0..<n where d[c] > 0 && !fl[c].isNaN {
                    let i = c % nx, k = c / nx
                    let h = fl[c] + d[c]
                    for side in 0..<4 {
                        let a = i + (side == 0 ? 1 : side == 1 ? -1 : 0), e = k + (side == 2 ? 1 : side == 3 ? -1 : 0)
                        guard a >= 0, e >= 0, a < nx, e < nz else { continue }
                        let m = e * nx + a
                        guard !fl[m].isNaN, !bl[m] else { continue }
                        let hm = fl[m] + d[m]
                        let excess = h - hm - HeapField.maxStep
                        guard excess > 0.001 else { continue }
                        let give = Swift.min(excess * 0.2, d[c] * 0.25)
                        delta[c] -= give
                        delta[m] += give
                        moved = true
                    }
                }
                for c in 0..<n { d[c] = Swift.max(0, d[c] + delta[c]) }
                if !moved { break }
            }
            for c in 0..<n {
                if !fl[c].isNaN { d[c] = Swift.min(d[c], Swift.max(0, ceiling[l][c] - fl[c] - 2.0)) }
                if d[c] < 0.04 { d[c] = 0 }
            }
            // Then nothing left steeper than that: where it hasn't settled all the way, or the room left under a floor
            // cut it back, the top is trimmed to a step over what is beside it (bare floor, or rubble even against a
            // wall still standing), sweeping each way in turn until none is.
            for pass in 0..<64 {
                var trimmed = false
                for q in 0..<n {
                    let c = pass % 2 == 0 ? q : n - 1 - q
                    guard d[c] > 0, !fl[c].isNaN else { continue }
                    let i = c % nx, k = c / nx
                    var cap = Float.greatestFiniteMagnitude
                    for side in 0..<4 {
                        let a = i + (side == 0 ? 1 : side == 1 ? -1 : 0), e = k + (side == 2 ? 1 : side == 3 ? -1 : 0)
                        // (Past the edge of what it can reach, bare ground: no cliff where the heap ends.)
                        guard a >= 0, e >= 0, a < nx, e < nz else {
                            cap = Swift.min(cap, fl[c] + HeapField.maxStep)
                            continue
                        }
                        let m = e * nx + a
                        guard !fl[m].isNaN, !bl[m] || d[m] > 0 else { continue }
                        cap = Swift.min(cap, fl[m] + d[m] + HeapField.maxStep)
                    }
                    guard fl[c] + d[c] > cap + 0.0005 else { continue }
                    d[c] = cap - fl[c]
                    if d[c] < 0.04 { d[c] = 0 }
                    trimmed = true
                }
                if !trimmed { break }
            }
            depth[l] = d
        }

        // The field, layer by layer.
        var field = HeapField()
        field.x0 = x0
        field.z0 = z0
        field.nx = nx
        field.nz = nz
        let empty = AABB(min: float3(repeating: .greatestFiniteMagnitude), max: float3(repeating: -.greatestFiniteMagnitude))
        for l in 0...storeys {
            guard depth[l].contains(where: { $0 > 0 }) else { continue }
            var layer = HeapField.Layer(floor: floors[l], top: [Float](repeating: 0, count: n), bounds: empty)
            for c in 0..<n {
                let f = floors[l][c]
                layer.top[c] = f.isNaN ? .nan : f + depth[l][c]
                guard depth[l][c] > 0 else { continue }
                let p = center(c)
                layer.bounds.min = simd_min(layer.bounds.min, float3(p.x - cell * 0.5, f - 0.05, p.y - cell * 0.5))
                layer.bounds.max = simd_max(layer.bounds.max, float3(p.x + cell * 0.5, f + depth[l][c] + 0.05, p.y + cell * 0.5))
            }
            field.layers.append(layer)
            field.bounds.min = simd_min(field.bounds.min, layer.bounds.min)
            field.bounds.max = simd_max(field.bounds.max, layer.bounds.max)
        }
        out.field = field
        out.boxes = collision(field)
        out.mesh = drawn(field, s, building: bi, down: ids.filter(isDown), ownBoxes: ownBoxes, boxesOf: boxesOf, city: city)
        return out
    }

    /// The rubble as boxes to stand on and bump into: each cell up to its top (to the nearest 5 cm), runs of the same
    /// height in a row joined, and the same runs in the next rows.
    private static func collision(_ f: HeapField) -> [AABB] {
        var out: [AABB] = []
        let cell = HeapField.cell
        for l in f.layers {
            var open: [SIMD3<Int32>: Int] = [:]  // (i0, i1, top in cm) -> box
            for k in 0..<f.nz {
                var next: [SIMD3<Int32>: Int] = [:]
                var i = 0
                while i < f.nx {
                    let c = k * f.nx + i
                    let fl = l.floor[c], d = fl.isNaN ? 0 : l.top[c] - fl
                    guard d >= 0.06 else { i += 1; continue }
                    let q = Int32((l.top[c] * 20).rounded())
                    var j = i + 1
                    var low = fl
                    while j < f.nx {
                        let cj = k * f.nx + j
                        let fj = l.floor[cj]
                        guard !fj.isNaN, l.top[cj] - fj >= 0.06, Int32((l.top[cj] * 20).rounded()) == q else { break }
                        low = Swift.min(low, fj)
                        j += 1
                    }
                    let key = SIMD3<Int32>(Int32(i), Int32(j), q)
                    let top = Float(q) / 20
                    let zlo = f.z0 + Float(k) * cell, zhi = zlo + cell
                    if let b = open[key], abs(out[b].min.y - (low - 0.05)) < 0.3 {
                        out[b].max.z = zhi
                        out[b].min.y = Swift.min(out[b].min.y, low - 0.05)
                        next[key] = b
                    } else {
                        out.append(AABB(min: float3(f.x0 + Float(i) * cell, low - 0.05, zlo), max: float3(f.x0 + Float(j) * cell, top, zhi)))
                        next[key] = out.count - 1
                    }
                    i = j
                }
                open = next
            }
        }
        return out
    }

    /// What is drawn: the rubble's surface, and on it lumps of what fell, slabs of the floors, and pieces of the walls
    /// with their faces still on. Each lump is placed by its cell and each slab by its part, so they stay put as the heap
    /// grows round them.
    private static func drawn(_ f: HeapField, _ s: CityStructure, building bi: Int32, down: [UInt32], ownBoxes: (UInt32) -> [AABB],
                              boxesOf: [UInt32: [Int32]], city: CityModel) -> HoleMesh {
        var mesh = HoleMesh()
        let b = s.buildings[Int(bi)]
        let cell = HeapField.cell
        // Broken walls (`Game.rubbleCore`), broken floors, and the grey grit between.
        // (Of the colour its walls were.)
        var tint: UInt8 = 0
        find: for id in down where s.info(id).kind.isWall {
            for i in boxesOf[id] ?? [] where city.boxes[Int(i)].mat == b.wallMat { tint = city.boxes[Int(i)].tint; break find }
        }
        let wallCore = Game.brokenInside(b.wallMat, tint), wallFace = UInt32(b.wallMat.rawValue) | UInt32(tint) << 8
        let slabCore = UInt32(CityMat.concrete.rawValue)
        let timber = UInt32(CityMat.wood.rawValue), board = UInt32(CityMat.plaster.rawValue) | UInt32(CityTint.lightConcrete) << 8
        let framed = b.wallMat == .wood, brick = Game.isBrick(b.wallMat)
        // A tower's heap, tens of thousands of cells: fewer lumps and bigger, so it isn't millions of triangles.
        var cells = 0
        for l in f.layers { for c in 0..<(f.nx * f.nz) where !l.floor[c].isNaN && l.top[c] - l.floor[c] > 0.02 { cells += 1 } }
        let thin = Swift.min(1, 12_000 / Swift.max(Float(cells), 1))
        let grow = Swift.min(2, 1 / thin.squareRoot())
        for (li, l) in f.layers.enumerated() {
            func corner(_ i: Int, _ k: Int) -> Float {
                // The average of the cells round a corner that have rubble; a little under the floor where none do.
                var sum: Float = 0, cnt: Float = 0, floorMin: Float = .greatestFiniteMagnitude
                for (a, e) in [(i - 1, k - 1), (i, k - 1), (i - 1, k), (i, k)] where a >= 0 && e >= 0 && a < f.nx && e < f.nz {
                    let c = e * f.nx + a
                    guard !l.floor[c].isNaN else { continue }
                    floorMin = Swift.min(floorMin, l.floor[c])
                    if l.top[c] - l.floor[c] > 0.02 {
                        sum += l.top[c]
                        cnt += 1
                    }
                }
                return cnt > 0 ? sum / cnt * (cnt / 4) + (floorMin - 0.04) * (1 - cnt / 4) : floorMin - 0.04
            }
            var heights = [Float](repeating: 0, count: (f.nx + 1) * (f.nz + 1))
            for k in 0...f.nz { for i in 0...f.nx { heights[k * (f.nx + 1) + i] = corner(i, k) } }
            @inline(__always) func hv(_ i: Int, _ k: Int) -> Float { heights[Swift.min(k, f.nz) * (f.nx + 1) + Swift.min(i, f.nx)] }
            for k in 0..<f.nz {
                for i in 0..<f.nx {
                    let c = k * f.nx + i
                    guard !l.floor[c].isNaN, l.top[c] - l.floor[c] > 0.02 else { continue }
                    let xa = f.x0 + Float(i) * cell, za = f.z0 + Float(k) * cell
                    let p00 = float3(xa, hv(i, k), za), p10 = float3(xa + cell, hv(i + 1, k), za)
                    let p01 = float3(xa, hv(i, k + 1), za + cell), p11 = float3(xa + cell, hv(i + 1, k + 1), za + cell)
                    func nrm(_ a: Int, _ e: Int) -> float3 {
                        normalize(float3(-(hv(a + 1, e) - hv(Swift.max(a - 1, 0), e)) / (2 * cell), 1, -(hv(a, e + 1) - hv(a, Swift.max(e - 1, 0))) / (2 * cell)))
                    }
                    var h = UInt32(truncatingIfNeeded: i &* 73_856_093 ^ k &* 19_349_663 ^ li &* 83_492_791 ^ Int(bi) &* 2_654_435_761)
                    h = (h ^ (h >> 13)) &* 1_274_126_177
                    let depthHere = l.top[c] - l.floor[c]
                    let ao = 0.5 + 0.35 * Swift.min(1, depthHere / 1.2)
                    func v(_ p: float3, _ n: float3) -> CityVertex {
                        CityVertex(px: p.x, py: p.y, pz: p.z, nx: n.x, ny: n.y, nz: n.z, u: p.x * 0.7, v: p.z * 0.7, ao: ao, info: wallCore, fw: WallMarks.bed, fh: 0)
                    }
                    let n00 = nrm(i, k), n10 = nrm(i + 1, k), n01 = nrm(i, k + 1), n11 = nrm(i + 1, k + 1)
                    mesh.add(v(p00, n00), v(p01, n01), v(p11, n11))
                    mesh.add(v(p00, n00), v(p11, n11), v(p10, n10))
                    // Lumps, more where it is deep.
                    var rng = SplitMix(UInt64(h) &* 0x9E37_79B9 &+ UInt64(li))
                    var lumps = depthHere > 0.25 ? (rng.chance(Swift.min(0.92, depthHere * 0.9)) ? 1 + rng.int(depthHere > 0.8 ? 4 : 3) : 0) : (rng.chance(0.4) ? 1 : 0)
                    if thin < 1 && !rng.chance(thin) { lumps = 0 }
                    for _ in 0..<lumps {
                        let at = float2(xa + rng.range(0.05, 0.45), za + rng.range(0.05, 0.45))
                        guard let y = f.height(l, at.x, at.y) else { continue }
                        // A few big, most small; and what it is by what the building was: lumps of its walls, bricks,
                        // timbers and wallboard, the concrete of its floors.
                        let u = rng.float(), kind = rng.float()
                        let most = 0.07 + (rng.chance(0.12) ? 0.65 : 0.42) * u * u.squareRoot()
                        var size = float3(most, most * rng.range(0.45, 0.85), most * rng.range(0.55, 1)) * grow
                        var shape = BrokenShape.Kind.lump, face = wallFace, core = wallCore
                        if framed ? kind < 0.5 : kind < 0.10 {
                            shape = .board
                            (face, core) = (timber, timber)
                            size = float3(rng.range(0.25, framed ? 1.1 : 0.8), rng.range(0.018, 0.04), rng.range(0.035, 0.09)) * grow
                        } else if framed ? kind < 0.75 : kind < 0.17 {
                            shape = .plate
                            (face, core) = (board, board)
                            size = float3(most * 1.1, 0.012, most * 0.8) * grow
                        } else if brick && kind < 0.42 {
                            // A brick, or most of one.
                            size = float3(rng.range(0.05, 0.105), 0.032, 0.049) * Swift.max(1, grow * 0.8)
                        } else if kind > 0.8 {
                            (face, core) = (slabCore, slabCore)
                        } else if most > 0.2 {
                            shape = .plate
                            size.y = Swift.min(size.y, 0.13)
                        }
                        let tip: Float = shape == .lump ? 1.2 : 0.4
                        let m = float4x4(translation: float3(at.x, y + size.y * 0.3, at.y)) * float4x4(rotationY: rng.range(0, 2 * .pi))
                            * float4x4(rotationX: rng.range(-tip, tip)) * float4x4(rotationZ: rng.range(-0.35, 0.35))
                        BrokenShape.add(shape, rng.int(BrokenShape.variants), to: &mesh, m, size, face: face, core: core, ao: 0.7, rich: false)
                    }
                }
            }
        }
        // Slabs of the floors and roofs that came down, broken in a few and lying tilted on the heap; pieces of the
        // walls, faces and all.
        for id in down {
            let pi = s.info(id)
            let r = s.bounds(id)
            var rng = SplitMix(UInt64(id) &* 0xA24B_AED4_963E_E407 &+ 0x5851_F42D)
            let mat = s.material[Int(id) - 1]
            let own = (boxesOf[id] ?? []).lazy.map { city.boxes[Int($0)] }.first { $0.mat == mat }?.tint ?? 0
            let face = UInt32(mat.rawValue) | UInt32(own) << 8, inside = Game.brokenInside(mat, own)
            let boxes = ownBoxes(id)
            switch pi.kind {
            case .roof:
                // A pitched roof's slopes, down in big slabs either side of where its ridge was, tiles up, lying nearly
                // flat on the heap: the roof as it fell (`Game.roofSlabs`), not a scatter of tiles.
                guard let box = (boxesOf[id] ?? []).lazy.map({ city.boxes[Int($0)] }).first(where: { $0.part == id }) else { continue }
                let alongX = box.shape == .gableX
                let a0 = alongX ? r.min.x : r.min.z, a1 = alongX ? r.max.x : r.max.z
                let midB = alongX ? (r.min.z + r.max.z) * 0.5 : (r.min.x + r.max.x) * 0.5
                let across = (alongX ? box.max.z - box.min.z : box.max.x - box.min.x) * 0.5
                let tiles = UInt32(box.mat.rawValue) | UInt32(box.tint) << 8
                let along = Swift.max(1, Int(((a1 - a0) / 2.8).rounded()))
                for side in [Float(-1), 1] {
                    for i in 0..<along {
                        let ac = a0 + (a1 - a0) * (Float(i) + 0.5) / Float(along) + rng.range(-0.3, 0.3)
                        let bc = midB + side * across * rng.range(0.4, 0.6)
                        let at = alongX ? float2(ac, bc) : float2(bc, ac)
                        guard let y = surface(f, at) else { continue }
                        let hA = (a1 - a0) / Float(along) * 0.5 * rng.range(0.8, 0.95), hB = across * 0.5 * rng.range(0.75, 0.95)
                        let size = alongX ? float3(hA, 0.11, hB) : float3(hB, 0.11, hA)
                        let m = float4x4(translation: float3(at.x, y + 0.06 + (side > 0 ? 0.12 : 0), at.y)) * float4x4(rotationY: rng.range(-0.15, 0.15))
                            * float4x4(rotationX: rng.range(-0.14, 0.14)) * float4x4(rotationZ: rng.range(-0.14, 0.14))
                        plate(&mesh, m, size, top: tiles, core: UInt32(CityMat.wood.rawValue))
                    }
                }
            case .slab:
                let count = Swift.min(4, 1 + Int((r.max.x - r.min.x) * (r.max.z - r.min.z) / 18))
                for _ in 0..<count {
                    let at = float2(rng.range(r.min.x, r.max.x), rng.range(r.min.z, r.max.z))
                    guard let y = surface(f, at) else { continue }
                    let size = float3(rng.range(0.7, 1.6), pi.kind == .roof ? 0.12 : 0.15, rng.range(0.6, 1.3))
                    let m = float4x4(translation: float3(at.x, y + 0.05, at.y)) * float4x4(rotationY: rng.range(0, 2 * .pi))
                        * float4x4(rotationX: rng.range(-0.45, 0.45)) * float4x4(rotationZ: rng.range(-0.35, 0.35))
                    let top = pi.kind == .roof ? UInt32(CityMat.roof.rawValue) : UInt32(CityMat.floor.rawValue)
                    let v = rng.int(BrokenShape.variants)
                    BrokenShape.add(.plate, v, to: &mesh, m, size, face: top, core: slabCore, rich: false)
                    // Its bars, torn out of the broken edge.
                    let edge = rng.chance(0.5) ? Float(1) : -1
                    for k in 0..<(1 + rng.int(3)) {
                        let from = m.transformPoint(float3(edge * size.x * 0.72, 0, size.z * (Float(k) * 0.36 - 0.36 + rng.range(-0.08, 0.08))))
                        BrokenShape.bar(to: &mesh, from: from, along: normalize(m.transformDir(float3(edge, 0, rng.range(-0.2, 0.2)))), length: size.x * 0.3 + rng.range(0.12, 0.55),
                                        bend: float3(rng.range(-0.8, 0.8), rng.range(-0.5, 0.9), rng.range(-0.8, 0.8)))
                    }
                }
            case .pier, .spandrel, .divider:
                guard let box = boxes.first else { continue }
                let out = CityStructure.zone(box, side: pi.side, reach: 1.8)
                let count = 1 + rng.int(2)
                for _ in 0..<count {
                    let at = float2(rng.range(out.min.x, out.max.x), rng.range(out.min.z, out.max.z))
                    guard let y = surface(f, at) else { continue }
                    // Lying over on its face, or nearly, on the heap.
                    let size = float3(rng.range(0.3, 0.95), (pi.kind == .divider ? 0.05 : CityBuilder.wall * 0.5), rng.range(0.25, 0.6))
                    let m = float4x4(translation: float3(at.x, y + size.y * 0.5, at.y)) * float4x4(rotationY: rng.range(0, 2 * .pi))
                        * float4x4(rotationX: rng.range(-0.55, 0.55)) * float4x4(rotationZ: rng.range(-0.4, 0.4))
                    BrokenShape.add(.plate, rng.int(BrokenShape.variants), to: &mesh, m, size, face: face, core: inside, rich: false)
                }
            case .deck:
                // Slabs of the deck, the road still on some, broken across and lying tilted on the heap.
                let count = Swift.min(12, 2 + Int((r.max.x - r.min.x) * (r.max.z - r.min.z) / 160))
                let road = UInt32(CityMat.asphalt.rawValue) | UInt32(CityTint.asphalt) << 8
                let under = UInt32(CityMat.concrete.rawValue) | UInt32(CityTint.lightConcrete) << 8
                for _ in 0..<count {
                    let at = float2(rng.range(r.min.x + 1, r.max.x - 1), rng.range(r.min.z + 1, r.max.z - 1))
                    guard let y = surface(f, at) else { continue }
                    let size = float3(rng.range(1.6, 3.2), rng.range(0.3, 0.45), rng.range(1.2, 2.6))
                    let m = float4x4(translation: float3(at.x, y + 0.1, at.y)) * float4x4(rotationY: rng.range(0, 2 * .pi))
                        * float4x4(rotationX: rng.range(-0.4, 0.4)) * float4x4(rotationZ: rng.range(-0.3, 0.3))
                    BrokenShape.add(.plate, rng.int(BrokenShape.variants), to: &mesh, m, size, face: rng.chance(0.7) ? road : under, core: slabCore, rich: false)
                }
            case .column:
                // Lengths of the column lying where it fell.
                let foot = float2((r.min.x + r.max.x) * 0.5, (r.min.z + r.max.z) * 0.5)
                let concrete = UInt32(CityMat.concrete.rawValue) | UInt32(CityTint.wall(6)) << 8
                for _ in 0..<(2 + rng.int(2)) {
                    let at = foot + float2(rng.range(-2.5, 2.5), rng.range(-2.5, 2.5))
                    guard let y = surface(f, at) else { continue }
                    let size = float3(rng.range(0.7, 0.95), rng.range(0.7, 0.95), rng.range(1.2, 2.4))
                    let m = float4x4(translation: float3(at.x, y + 0.2, at.y)) * float4x4(rotationY: rng.range(0, 2 * .pi))
                        * float4x4(rotationX: rng.range(-0.3, 0.3)) * float4x4(rotationZ: rng.range(-0.25, 0.25))
                    BrokenShape.add(.lump, rng.int(BrokenShape.variants), to: &mesh, m, size, face: concrete, core: slabCore)
                }
            default:
                break
            }
        }
        return mesh
    }

    /// The top of the rubble at a point, on the highest layer that has any there.
    private static func surface(_ f: HeapField, _ p: float2) -> Float? {
        var best: Float?
        for l in f.layers { if let h = f.height(l, p.x, p.y) { best = Swift.max(best ?? -.greatestFiniteMagnitude, h) } }
        return best
    }

    /// A flat piece (a slab, a bit of wall): its two big faces `top`, its broken edges `core`.
    static func plate(_ mesh: inout HoleMesh, _ m: float4x4, _ half: float3, top: UInt32, core: UInt32) {
        var corner: [float3] = []
        for c in 0..<8 {
            let sgn = float3(c & 1 == 0 ? -1 : 1, c & 2 == 0 ? -1 : 1, c & 4 == 0 ? -1 : 1)
            corner.append(m.transformPoint(sgn * half))
        }
        // Faces: -y, +y, -z, +z, -x, +x. A slab's big faces are its top and bottom; a piece of wall's, its front and back.
        let wallish = half.z < half.y
        box(&mesh, corner, faces: wallish ? [core, core, top, top, core, core] : [top, top, core, core, core, core], ao: 0.72)
    }

    /// Six faces of eight corners (`c & 1` x, `c & 2` y, `c & 4` z), each turned out.
    static func box(_ mesh: inout HoleMesh, _ corner: [float3], faces info: [UInt32], ao: Float) {
        let faces: [(Int, Int, Int, Int)] = [(0, 4, 5, 1), (2, 3, 7, 6), (0, 1, 3, 2), (4, 6, 7, 5), (0, 2, 6, 4), (1, 5, 7, 3)]
        let mid = corner.reduce(float3.zero, +) / 8
        for (f, (a, b, c, d)) in faces.enumerated() {
            var nrm = normalize(cross(corner[b] - corner[a], corner[c] - corner[a]))
            if dot(nrm, (corner[a] + corner[c]) * 0.5 - mid) < 0 { nrm = -nrm }
            func v(_ i: Int) -> CityVertex {
                let q = corner[i]
                let uv = abs(nrm.y) > 0.6 ? float2(q.x, q.z) : abs(nrm.x) > abs(nrm.z) ? float2(q.z, q.y) : float2(q.x, q.y)
                return CityVertex(px: q.x, py: q.y, pz: q.z, nx: nrm.x, ny: nrm.y, nz: nrm.z, u: uv.x, v: uv.y, ao: ao, info: info[f], fw: WallMarks.building(info[f]) ? WallMarks.loose : 0, fh: 0)
            }
            mesh.add(v(a), v(b), v(c))
            mesh.add(v(a), v(c), v(d))
        }
    }
}
