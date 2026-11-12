import Foundation
import simd

/// Height-field navigation grid built automatically from the collision world.
final class NavGrid {
    let cell: Float = 0.5
    let originX: Float
    let originZ: Float
    let width: Int
    let depth: Int
    private let heights: [Float]
    private let walk: [Bool]
    /// Which connected walkable area each cell is in (-1 if it isn't walkable). Soldiers can't step between two
    /// areas, so there's never a path between them: the top of a crate and the floor around it, for example.
    private let walkArea: [Int32]
    /// The biggest walkable area: the map proper, as opposed to the crate tops and ledges.
    private let mainArea: Int32
    private let stepHeight: Float = 0.42
    let walkableCount: Int

    // Reused search state, kept out of Swift arrays because this is the hottest loop in the game.
    private let gScore: UnsafeMutablePointer<Float>
    private let cameFrom: UnsafeMutablePointer<Int32>
    private let stamp: UnsafeMutablePointer<UInt32>
    private let closed: UnsafeMutablePointer<UInt32>
    private let heap: UnsafeMutablePointer<HeapEntry>
    private var searchId: UInt32 = 0
    private struct HeapEntry {
        var f: Float
        var i: Int32
    }

    // For `--bench-fight`.
    private(set) var statSearches = 0
    private(set) var statExpanded = 0

    /// Nothing higher than `ceiling` is walked on: on most maps that keeps bots off roofs they could reach by a crate.
    init(world: World, area: AABB, ceiling: Float = 3) {
        originX = area.min.x
        originZ = area.min.z
        width = Int((area.max.x - area.min.x) / cell)
        depth = Int((area.max.z - area.min.z) / cell)
        let n = width * depth
        gScore = .allocate(capacity: n)
        cameFrom = .allocate(capacity: n)
        stamp = .allocate(capacity: n)
        closed = .allocate(capacity: n)
        stamp.initialize(repeating: 0, count: n)
        closed.initialize(repeating: 0, count: n)
        // Every cell is closed at most once and relaxes eight neighbours, which caps the pushes in one search.
        heap = .allocate(capacity: 8 * n + 1)

        let radius: Float = 0.42
        let clearance: Float = 1.75
        let w = width, d = depth, cellSize = cell, ox = originX, oz = originZ
        let prisms = world.prisms, props = world.props, terrain = world.terrain
        var hOut = [Float](repeating: 0, count: n)
        var wOut = [Bool](repeating: false, count: n)
        hOut.withUnsafeMutableBufferPointer { hp in
            wOut.withUnsafeMutableBufferPointer { wp in
                let hb = hp.baseAddress!, wb = wp.baseAddress!
                DispatchQueue.concurrentPerform(iterations: d) { z in
                    // The solids near each cell, found once and gone through several times.
                    var solids: [AABB] = []
                    for x in 0..<w {
                        let cx = ox + (Float(x) + 0.5) * cellSize
                        let cz = oz + (Float(z) + 0.5) * cellSize
                        solids.removeAll(keepingCapacity: true)
                        world.eachSolid(x0: cx - radius, x1: cx + radius, z0: cz - radius, z1: cz + radius) { solids.append($0) }
                        // Standable height: the highest top under head-bumping range from the ground, which on a
                        // hill is wherever the hill is.
                        let ground = terrain?.height(cx, cz) ?? 0
                        var h = ground
                        var changed = true
                        // Stack upward so a crate on a dock is resolved correctly.
                        var passes = 0
                        while changed && passes < 6 {
                            changed = false
                            passes += 1
                            for s in solids {
                                if cx > s.min.x && cx < s.max.x && cz > s.min.z && cz < s.max.z
                                    && s.min.y <= h + 0.01 && s.max.y > h + 0.001 && s.max.y <= h + 2.2 {
                                    h = s.max.y
                                    changed = true
                                }
                            }
                            for g in props where cx > g.box.min.x && cx < g.box.max.x && cz > g.box.min.z && cz < g.box.max.z {
                                for i in g.range {
                                    let s = prisms[i]
                                    if s.y0 <= h + 0.01 && s.y1 > h + 0.001 && s.y1 <= h + 2.2 && s.footprintOverlaps(x0: cx, x1: cx, z0: cz, z1: cz) {
                                        h = s.y1
                                        changed = true
                                    }
                                }
                            }
                        }
                        // Clear of anything within the agent's radius between feet + step and head.
                        var ok = h - ground < ceiling
                        // Bare ground too steep to walk up is nowhere to send anyone, even along it.
                        if ok, h == ground, let terrain, terrain.normal(cx, cz).y < Terrain.standable + 0.04 { ok = false }
                        if ok {
                            let box = AABB(min: float3(cx - radius, h + 0.45, cz - radius),
                                           max: float3(cx + radius, h + clearance, cz + radius))
                            for s in solids where s.overlaps(box) {
                                ok = false
                                break
                            }
                            if ok, props.contains(where: { g in g.box.overlaps(box) && g.range.contains { prisms[$0].overlaps(box) } }) { ok = false }
                        }
                        hb[z * w + x] = h
                        wb[z * w + x] = ok
                    }
                }
            }
        }
        heights = hOut
        walk = wOut
        walkableCount = wOut.reduce(0) { $0 + ($1 ? 1 : 0) }

        var labels = [Int32](repeating: -1, count: n)
        var biggest: Int32 = -1
        var biggestSize = 0
        var nextLabel: Int32 = 0
        var stack: [Int] = []
        let step = stepHeight
        for first in 0..<n where wOut[first] && labels[first] < 0 {
            labels[first] = nextLabel
            stack.append(first)
            var size = 0
            while let cur = stack.popLast() {
                size += 1
                let cx = cur % w, cz = cur / w
                for (dx, dz) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                    let nx = cx + dx, nz = cz + dz
                    guard nx >= 0, nz >= 0, nx < w, nz < d else { continue }
                    let other = nz * w + nx
                    if wOut[other] && labels[other] < 0 && abs(hOut[other] - hOut[cur]) <= step {
                        labels[other] = nextLabel
                        stack.append(other)
                    }
                }
            }
            if size > biggestSize {
                biggestSize = size
                biggest = nextLabel
            }
            nextLabel += 1
        }
        walkArea = labels
        mainArea = biggest
    }

    deinit {
        gScore.deallocate()
        cameFrom.deallocate()
        stamp.deallocate()
        closed.deallocate()
        heap.deallocate()
    }

    @inline(__always) private func index(_ x: Int, _ z: Int) -> Int { z * width + x }

    func cellIndex(of p: float3) -> Int? {
        let x = Int((p.x - originX) / cell), z = Int((p.z - originZ) / cell)
        guard x >= 0, z >= 0, x < width, z < depth else { return nil }
        return index(x, z)
    }

    func center(of i: Int) -> float3 {
        let x = i % width, z = i / width
        return float3(originX + (Float(x) + 0.5) * cell, heights[i], originZ + (Float(z) + 0.5) * cell)
    }

    /// Closest walkable cell to `p`, spiralling outward, optionally only in one walkable area.
    func nearestWalkable(_ p: float3, inArea wanted: Int32? = nil) -> Int? {
        guard let c = cellIndex(of: float3(simd_clamp(p.x, originX + 0.1, originX + Float(width) * cell - 0.1), p.y,
                                           simd_clamp(p.z, originZ + 0.1, originZ + Float(depth) * cell - 0.1))) else { return nil }
        if walk[c] && abs(heights[c] - p.y) < 1.2 && (wanted == nil || walkArea[c] == wanted) { return c }
        let cx = c % width, cz = c / width
        var best: Int?
        var bestD = Float.greatestFiniteMagnitude
        for r in 1...40 {
            for dz in -r...r {
                for dx in -r...r where abs(dx) == r || abs(dz) == r {
                    let x = cx + dx, z = cz + dz
                    guard x >= 0, z >= 0, x < width, z < depth else { continue }
                    let i = index(x, z)
                    if walk[i] && (wanted == nil || walkArea[i] == wanted) {
                        let d = length_squared(center(of: i) - p)
                        if d < bestD {
                            bestD = d
                            best = i
                        }
                    }
                }
            }
            if best != nil { return best }
        }
        return nil
    }

    /// Places to stand on the map proper around `centre`, nearest first and `spacing` apart. `clear` gets each place and
    /// the middle of the area, and can turn it down: for example if a wall separates them.
    func standingPlaces(around centre: float3, radius: Float, spacing: Float, clear: (float3, float3) -> Bool) -> [float3] {
        guard let c = nearestWalkable(centre, inArea: mainArea) else { return [] }
        let middle = center(of: c)
        var out: [float3] = []
        var dz = -radius
        while dz <= radius {
            var dx = -radius
            while dx <= radius {
                if dx * dx + dz * dz <= radius * radius, let i = cellIndex(of: middle + float3(dx, 0, dz)),
                   walk[i], walkArea[i] == mainArea, abs(heights[i] - middle.y) < 1.5 {
                    let place = center(of: i)
                    if clear(place, middle) { out.append(place) }
                }
                dx += spacing
            }
            dz += spacing
        }
        return out.sorted { length_squared($0 - middle) < length_squared($1 - middle) }
    }

    /// Whether a soldier walking around the map proper can get to `p`, rather than it being on top of a crate.
    func isOnMainArea(_ p: float3) -> Bool {
        guard let c = nearestWalkable(p) else { return false }
        return walkArea[c] == mainArea
    }

    func isWalkable(_ p: float3) -> Bool {
        guard let c = cellIndex(of: p) else { return false }
        return walk[c]
    }

    /// Every cell a soldier can walk to from `start`.
    func reachable(from start: float3) -> [Bool] {
        var seen = [Bool](repeating: false, count: width * depth)
        guard let first = nearestWalkable(start) else { return seen }
        var stack = [first]
        seen[first] = true
        while let cur = stack.popLast() {
            let cx = cur % width, cz = cur / width
            for (dx, dz) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                let nx = cx + dx, nz = cz + dz
                guard nx >= 0, nz >= 0, nx < width, nz < depth else { continue }
                let n = index(nx, nz)
                if walk[n] && !seen[n] && abs(heights[n] - heights[cur]) <= stepHeight {
                    seen[n] = true
                    stack.append(n)
                }
            }
        }
        return seen
    }

    /// Standing positions inside `zone`, at least `spacing` apart, that `allowed` cells can reach.
    func positions(in zone: AABB, spacing: Float, allowed: [Bool]) -> [float3] {
        var out: [float3] = []
        var z = zone.min.z + spacing * 0.5
        while z < zone.max.z {
            var x = zone.min.x + spacing * 0.5
            while x < zone.max.x {
                if let c = cellIndex(of: float3(x, 0, z)), c < allowed.count, allowed[c], walk[c], heights[c] <= zone.max.y {
                    out.append(center(of: c))
                }
                x += spacing
            }
            z += spacing
        }
        return out
    }

    // MARK: A*

    func findPath(from a: float3, to b: float3) -> [float3]? {
        statSearches += 1
        guard var start = nearestWalkable(a), var goal = nearestWalkable(b) else { return nil }
        if walkArea[start] != walkArea[goal] {
            // No path exists, and a search would flood everywhere the soldier can walk before finding that out. A goal
            // on a crate means walking up to the crate; a soldier standing on a crate has to step down off it first.
            guard let s = nearestWalkable(a, inArea: mainArea), let g = nearestWalkable(b, inArea: mainArea) else { return nil }
            start = s
            goal = g
        }
        if start == goal { return [center(of: goal)] }
        searchId &+= 1
        let id = searchId
        let goalC = center(of: goal)
        let goalX = goal % width, goalZ = goal / width
        let width = self.width, depth = self.depth, cell = self.cell, stepHeight = self.stepHeight
        let gScore = self.gScore, cameFrom = self.cameFrom, stamp = self.stamp, closed = self.closed, heap = self.heap
        var heapCount = 0

        // Slightly over-estimated: a bot doesn't need the very shortest route, and this reaches the goal much sooner.
        @inline(__always) func h(_ x: Int, _ z: Int) -> Float {
            let dx = Float(abs(x - goalX)), dz = Float(abs(z - goalZ))
            return (Swift.max(dx, dz) + 0.414 * Swift.min(dx, dz)) * cell * 1.25
        }
        @inline(__always) func push(_ f: Float, _ i: Int32) {
            var c = heapCount
            heapCount += 1
            while c > 0 {
                let p = (c - 1) / 2
                if heap[p].f <= f { break }
                heap[c] = heap[p]
                c = p
            }
            heap[c] = HeapEntry(f: f, i: i)
        }
        @inline(__always) func pop() -> Int32 {
            let top = heap[0].i
            heapCount -= 1
            let last = heap[heapCount]
            var c = 0
            while true {
                var child = 2 * c + 1
                if child >= heapCount { break }
                if child + 1 < heapCount && heap[child + 1].f < heap[child].f { child += 1 }
                if heap[child].f >= last.f { break }
                heap[c] = heap[child]
                c = child
            }
            heap[c] = last
            return top
        }

        gScore[start] = 0
        stamp[start] = id
        cameFrom[start] = -1
        push(h(start % width, start / width), Int32(start))
        var found = false
        var expanded = 0
        heights.withUnsafeBufferPointer { heights in
            walk.withUnsafeBufferPointer { walk in
                while heapCount > 0 {
                    let cur = Int(pop())
                    if closed[cur] == id { continue }
                    closed[cur] = id
                    expanded += 1
                    if cur == goal {
                        found = true
                        break
                    }
                    let cx = cur % width, cz = cur / width
                    let curH = heights[cur], curG = gScore[cur]
                    for dz in -1...1 {
                        let nz = cz + dz
                        if nz < 0 || nz >= depth { continue }
                        for dx in -1...1 where dx != 0 || dz != 0 {
                            let nx = cx + dx
                            if nx < 0 || nx >= width { continue }
                            let n = nz * width + nx
                            if !walk[n] || closed[n] == id || abs(heights[n] - curH) > stepHeight { continue }
                            let diagonal = dx != 0 && dz != 0
                            if diagonal {
                                // No cutting corners past blocked cells.
                                let a1 = cz * width + nx, a2 = nz * width + cx
                                if !walk[a1] || !walk[a2] || abs(heights[a1] - curH) > stepHeight || abs(heights[a2] - curH) > stepHeight { continue }
                            }
                            let tentative = curG + (diagonal ? 1.414 : 1) * cell
                            if stamp[n] != id || tentative < gScore[n] {
                                stamp[n] = id
                                gScore[n] = tentative
                                cameFrom[n] = Int32(cur)
                                push(tentative + h(nx, nz), Int32(n))
                            }
                        }
                    }
                }
            }
        }
        statExpanded += expanded
        guard found else { return nil }
        var cells: [Int] = []
        var c = goal
        while c >= 0 {
            cells.append(c)
            c = Int(cameFrom[c])
        }
        cells.reverse()
        // String pull: skip waypoints whenever the straight line stays walkable and level enough.
        var out: [float3] = []
        var i = 0
        while i < cells.count - 1 {
            var j = cells.count - 1
            while j > i + 1 {
                if straightWalkable(cells[i], cells[j]) { break }
                j -= 1
            }
            out.append(center(of: cells[j]))
            i = j
        }
        if out.isEmpty { out.append(goalC) }
        return out
    }

    private func straightWalkable(_ a: Int, _ b: Int) -> Bool {
        let pa = center(of: a), pb = center(of: b)
        let dist = length(float2(pb.x - pa.x, pb.z - pa.z))
        let steps = Swift.max(Int(dist / (cell * 0.5)), 1)
        var lastH = pa.y
        for s in 1...steps {
            let t = Float(s) / Float(steps)
            let p = pa + (pb - pa) * t
            guard let c = cellIndex(of: p), walk[c] else { return false }
            if abs(heights[c] - lastH) > stepHeight { return false }
            lastH = heights[c]
        }
        return true
    }
}

@inline(__always) func simd_clamp(_ x: Float, _ a: Float, _ b: Float) -> Float { Swift.min(Swift.max(x, a), b) }
