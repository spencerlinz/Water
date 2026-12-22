import Foundation
import QuartzCore
import simd

/// One point of a fine path, and whether getting to it takes a jump up onto something.
struct LocalStep {
    var pos: float3
    var climb: Bool
    /// Beside a wall or an edge (a doorway, a stair): to be reached properly before turning for the next.
    var tight = false
}

/// A fine map of the few dozen metres round a bot, for the part of any trip near it: through doorways, round
/// furniture, up the steps to a door, up the stairs to an upper floor, onto a window sill. Half-metre squares, each
/// with up to `layers` floors one above another (the ground, a floor, a stair tread, a roof: any top with room to
/// stand on it), linked to the floors of the squares around that can be walked, climbed or dropped to. Built on demand
/// from the solids nearby within a band of heights, and searched with A*, or spread out from the bot whole (to rank
/// loot by how far it really is on foot).
final class LocalNav {
    static let cell: Float = 0.5
    static let size = 96
    static let layers = 6
    /// Half the window's width.
    static var half: Float { Float(size) * cell * 0.5 }
    static let stepUp: Float = 0.47
    static let climbUp: Float = 1.4
    static let headroom: Float = 1.85
    /// Each square through a window with its glass in costs this many metres more.
    static let glass: Float = 9
    /// How much every solid is grown across: a little under a body's half width (0.3), so a 1.6 m doorway keeps two
    /// squares open and a 1.4 m window one or two.
    static let body: Float = 0.24

    private(set) var minX: Float = 0
    private(set) var minZ: Float = 0
    private(set) var builds = 0
    private(set) var searches = 0

    private let n = LocalNav.size * LocalNav.size
    /// How many floors each square has, and their heights (layer-major: node = layer * n + square).
    private let count: UnsafeMutablePointer<UInt8>
    private let height: UnsafeMutablePointer<Float>
    /// Per node: 1 the floor is a solid (only solids can be climbed onto), 2 close to an edge or a wall, 4 in a window
    /// with its glass in.
    private let flag: UnsafeMutablePointer<UInt8>
    private let dist: UnsafeMutablePointer<Float>
    private let from: UnsafeMutablePointer<Int32>
    private let stamp: UnsafeMutablePointer<UInt32>
    private let closed: UnsafeMutablePointer<UInt32>
    private let heapF: UnsafeMutablePointer<Float>
    private let heapI: UnsafeMutablePointer<Int32>
    private let heapCap: Int
    private var search: UInt32 = 0
    private var spreadStamp: UInt32 = 0
    /// Boxes in the window, the squares each covers, and the boxes over each square.
    private var boxes: [AABB] = []
    private let cellStart: UnsafeMutablePointer<Int32>
    private let fill: UnsafeMutablePointer<Int32>
    private let ground: UnsafeMutablePointer<Float>
    private var cellList: UnsafeMutablePointer<Int32>
    private var cellListCap = 1 << 16
    private var seen: UnsafeMutablePointer<UInt32>
    private var seenCap = 0
    private var seenStamp: UInt32 = 0

    init() {
        let total = n * LocalNav.layers
        count = .allocate(capacity: n)
        height = .allocate(capacity: total)
        flag = .allocate(capacity: total)
        dist = .allocate(capacity: total)
        from = .allocate(capacity: total)
        stamp = .allocate(capacity: total)
        closed = .allocate(capacity: total)
        stamp.initialize(repeating: 0, count: total)
        closed.initialize(repeating: 0, count: total)
        count.initialize(repeating: 0, count: n)
        heapCap = total * 4
        heapF = .allocate(capacity: heapCap)
        heapI = .allocate(capacity: heapCap)
        cellStart = .allocate(capacity: n + 1)
        fill = .allocate(capacity: n)
        ground = .allocate(capacity: n)
        cellList = .allocate(capacity: cellListCap)
        seen = .allocate(capacity: 1)
        boxes.reserveCapacity(4096)
    }

    deinit {
        count.deallocate()
        height.deallocate()
        flag.deallocate()
        dist.deallocate()
        from.deallocate()
        stamp.deallocate()
        closed.deallocate()
        heapF.deallocate()
        heapI.deallocate()
        cellStart.deallocate()
        fill.deallocate()
        ground.deallocate()
        cellList.deallocate()
        seen.deallocate()
    }

    /// Whether a point is inside the window, with `margin` metres to spare.
    func contains(_ p: float3, margin: Float = 1) -> Bool {
        let w = Float(LocalNav.size) * LocalNav.cell
        return p.x > minX + margin && p.x < minX + w - margin && p.z > minZ + margin && p.z < minZ + w - margin
    }

    @inline(__always) private func cellOf(_ p: float3) -> (Int, Int) {
        (Int(((p.x - minX) / LocalNav.cell).rounded(.down)), Int(((p.z - minZ) / LocalNav.cell).rounded(.down)))
    }

    @inline(__always) private func point(_ node: Int) -> float3 {
        let s = LocalNav.size, c = node % n
        return float3(minX + (Float(c % s) + 0.5) * LocalNav.cell, height[node], minZ + (Float(c / s) + 0.5) * LocalNav.cell)
    }

    /// Lays the window round `centre`, taking in floors from `low` to `high`.
    private(set) var buildWorst: Double = 0
    private(set) var buildTotal: Double = 0

    /// `closed`: points this bot has found it can't get to although the map says it can (`RoyaleMind.jammed`), each
    /// kept out of as though a post stood there.
    /// `from`: the height whoever asks stands at. Where a square has more floors than fit, the lowest and those nearest
    /// this are kept (the lowest six alone left a tall building's roof off the map of the bot standing on it).
    func build(world: World, centre c: float2, low: Float, high: Float, from: Float, closed: [float3] = []) {
        let t0 = CACurrentMediaTime()
        defer {
            let dt = CACurrentMediaTime() - t0
            buildWorst = Swift.max(buildWorst, dt)
            buildTotal += dt
        }
        builds += 1
        let s = LocalNav.size, cs = LocalNav.cell, n = self.n, L = LocalNav.layers
        // On the world's half-metre lines, so the squares come out the same whichever bot lays the window.
        minX = ((c.x - LocalNav.half) / cs).rounded(.down) * cs
        minZ = ((c.y - LocalNav.half) / cs).rounded(.down) * cs
        let mx = minX, mz = minZ
        let x1 = mx + Float(s) * cs, z1 = mz + Float(s) * cs
        let terrain = world.terrain
        let ground = self.ground
        var tLow = Float.greatestFiniteMagnitude, tHigh = -Float.greatestFiniteMagnitude
        for j in 0..<s {
            for i in 0..<s {
                let h = terrain?.height(mx + (Float(i) + 0.5) * cs, mz + (Float(j) + 0.5) * cs) ?? 0
                ground[j * s + i] = h
                tLow = Swift.min(tLow, h)
                tHigh = Swift.max(tHigh, h)
            }
        }
        let lo = Swift.min(low, tLow) - 0.5, hi = Swift.max(high, Swift.min(tHigh, high + 6)) + 0.5
        // The boxes that matter: any top in the band, or anything in the way of standing on one.
        boxes.removeAll(keepingCapacity: true)
        let solids = world.solids
        if seenCap < solids.count {
            seen.deallocate()
            seenCap = solids.count
            seen = .allocate(capacity: seenCap)
            seen.initialize(repeating: 0, count: seenCap)
        }
        seenStamp &+= 1
        let st = seenStamp, seen = self.seen
        world.eachSolidIndex(x0: mx, x1: x1, z0: mz, z1: z1) { i in
            guard seen[i] != st else { return }
            seen[i] = st
            var b = solids[i]
            if b.min.y > hi + LocalNav.headroom || b.max.y < lo { return }
            // Grown by most of a body's half width, so a square's centre is where a body's middle can be.
            b.min.x -= LocalNav.body
            b.min.z -= LocalNav.body
            b.max.x += LocalNav.body
            b.max.z += LocalNav.body
            if b.max.x <= mx || b.min.x >= x1 || b.max.z <= mz || b.min.z >= z1 { return }
            boxes.append(b)
        }
        let area = AABB(min: float3(mx, lo, mz), max: float3(x1, hi + LocalNav.headroom, z1))
        world.eachPrism(where: { $0.min.x < area.max.x && $0.max.x > area.min.x && $0.min.z < area.max.z && $0.max.z > area.min.z && $0.min.y < area.max.y && $0.max.y > area.min.y }) { i in
            var b = world.prisms[i].bounds
            b.min.x -= LocalNav.body
            b.min.z -= LocalNav.body
            b.max.x += LocalNav.body
            b.max.z += LocalNav.body
            if b.min.x < x1 && b.max.x > mx && b.min.z < z1 && b.max.z > mz { boxes.append(b) }
        }
        // A post at each closed point, grown like the rest: its square and no more, from knee height to over a head.
        for q in closed {
            let r: Float = 0.06 + LocalNav.body
            let b = AABB(min: float3(q.x - r, q.y + 0.25, q.z - r), max: float3(q.x + r, q.y + 1.9, q.z + r))
            if b.min.x < x1 && b.max.x > mx && b.min.z < z1 && b.max.z > mz { boxes.append(b) }
        }
        // The squares a box covers: those whose centres are inside it, or, across a box thinner than a square, all it
        // touches (so a wall is never missed).
        @inline(__always) func span(_ a0: Float, _ a1: Float, _ origin: Float) -> (Int, Int) {
            let a = (a0 - origin) / cs, b = (a1 - origin) / cs
            if a1 - a0 < cs { return (Swift.max(0, Int(a.rounded(.down))), Swift.min(s - 1, Int(b.rounded(.down)))) }
            return (Swift.max(0, Int((a - 0.5).rounded(.up))), Swift.min(s - 1, Int((b - 0.5).rounded(.down))))
        }
        // Bucket the boxes by square: count, then fill.
        let cellStart = self.cellStart, fill = self.fill
        cellStart.initialize(repeating: 0, count: n + 1)
        let nb = boxes.count
        var spans = [SIMD4<Int32>](repeating: .zero, count: nb)
        for bi in 0..<nb {
            let b = boxes[bi]
            let (i0, i1) = span(b.min.x, b.max.x, mx), (j0, j1) = span(b.min.z, b.max.z, mz)
            spans[bi] = SIMD4(Int32(i0), Int32(i1), Int32(j0), Int32(j1))
            guard i0 <= i1 && j0 <= j1 else { continue }
            for j in j0...j1 { for i in i0...i1 { cellStart[j * s + i + 1] += 1 } }
        }
        for k in 0..<n { cellStart[k + 1] += cellStart[k] }
        let total = Int(cellStart[n])
        if cellListCap < total {
            cellList.deallocate()
            cellListCap = total * 2
            cellList = .allocate(capacity: cellListCap)
        }
        let cellList = self.cellList
        fill.update(from: cellStart, count: n)
        for bi in 0..<nb {
            let sp = spans[bi]
            guard sp.x <= sp.y && sp.z <= sp.w else { continue }
            for j in Int(sp.z)...Int(sp.w) {
                for i in Int(sp.x)...Int(sp.y) {
                    let k = j * s + i
                    cellList[Int(fill[k])] = Int32(bi)
                    fill[k] += 1
                }
            }
        }
        // Each square's floors: tops (the ground's among them) with nothing in them and room above.
        boxes.withUnsafeBufferPointer { bx in
            let cap = 192
            let topY = UnsafeMutablePointer<Float>.allocate(capacity: cap)
            let topSolid = UnsafeMutablePointer<Bool>.allocate(capacity: cap)
            let kept = UnsafeMutablePointer<Int>.allocate(capacity: cap)
            defer {
                kept.deallocate()
                topY.deallocate()
                topSolid.deallocate()
            }
            for k in 0..<n {
                let a = Int(cellStart[k]), e = Int(cellStart[k + 1])
                var m = 0
                let g = ground[k]
                // Insertion into a short sorted list.
                @inline(__always) func add(_ y: Float, _ solid: Bool) {
                    guard m < cap else { return }
                    var c = m
                    while c > 0 && topY[c - 1] > y {
                        topY[c] = topY[c - 1]
                        topSolid[c] = topSolid[c - 1]
                        c -= 1
                    }
                    topY[c] = y
                    topSolid[c] = solid
                    m += 1
                }
                if g >= lo && g <= hi { add(g, false) }
                for q in a..<e {
                    let t = bx[Int(cellList[q])].max.y
                    if t >= lo && t <= hi && t > g - 0.05 { add(t, true) }
                }
                var layers = 0
                var last = -Float.greatestFiniteMagnitude
                for o in 0..<m {
                    let y = topY[o]
                    if y - last < 0.05 { continue }
                    var free = true
                    for q in a..<e {
                        let b = bx[Int(cellList[q])]
                        if b.max.y > y + 0.02 && b.min.y < y + LocalNav.headroom {
                            free = false
                            break
                        }
                    }
                    guard free else { continue }
                    last = y
                    kept[layers] = o
                    layers += 1
                }
                // More than fit: leaving out, of all but the lowest, whichever of the two ends is further off.
                var first = 1
                while layers - first > L - 1 {
                    if abs(topY[kept[first]] - from) >= abs(topY[kept[layers - 1]] - from) { first += 1 } else { layers -= 1 }
                }
                if first > 1 {
                    for l in first..<layers { kept[l - first + 1] = kept[l] }
                    layers -= first - 1
                }
                for l in 0..<layers {
                    let node = l * n + k
                    height[node] = topY[kept[l]]
                    flag[node] = topSolid[kept[l]] ? 1 : 0
                }
                count[k] = UInt8(layers)
            }
        }
        // In a window whose glass is whole: a way through, but one to be broken first, so a door is worth a fair walk.
        world.glass?.eachWhole(x0: mx, x1: x1, z0: mz, z1: z1) { b in
            guard b.max.y > lo, b.min.y < hi else { return }
            let (i0, i1) = span(b.min.x - LocalNav.body, b.max.x + LocalNav.body, mx), (j0, j1) = span(b.min.z - LocalNav.body, b.max.z + LocalNav.body, mz)
            guard i0 <= i1 && j0 <= j1 else { return }
            for j in j0...j1 {
                for i in i0...i1 {
                    let k = j * s + i
                    for l in 0..<Int(count[k]) where height[l * n + k] > b.min.y - 0.3 && height[l * n + k] < b.max.y { flag[l * n + k] |= 4 }
                }
            }
        }
        // Close to a wall or an edge: some square beside has no floor level with this one.
        for j in 0..<s {
            for i in 0..<s {
                let k = j * s + i
                for l in 0..<Int(count[k]) {
                    let node = l * n + k
                    let y = height[node]
                    let near = i == 0 || j == 0 || i == s - 1 || j == s - 1 || walkLayer(k + 1, y) < 0 || walkLayer(k - 1, y) < 0 ||
                        walkLayer(k + s, y) < 0 || walkLayer(k - s, y) < 0
                    if near { flag[node] |= 2 }
                }
            }
        }
    }

    /// The floor of square `k` level (within a step) with height `y`, as a node, or -1.
    @inline(__always) private func walkLayer(_ k: Int, _ y: Float) -> Int {
        var best = -1
        var bestD = LocalNav.stepUp
        for l in 0..<Int(count[k]) {
            let d = abs(height[l * n + k] - y)
            if d <= bestD {
                bestD = d
                best = l * n + k
            }
        }
        return best
    }

    /// Where a soldier at height `y` on square `a`'s floor gets to on square `k`, and what it costs on top of the
    /// distance: walking on the level, climbing onto a solid within reach, or dropping down.
    @inline(__always) private func move(from a: Int, _ k: Int, _ y: Float) -> (Int, Float) {
        let w = walkLayer(k, y)
        if w >= 0 {
            // A step down under something low: the head is still at the height of the step it comes from.
            let h = height[w]
            if h < y - 0.05 && !columnFree(k, h + 0.02, y + LocalNav.headroom) { return (-1, 0) }
            return (w, 0)
        }
        var up = -1, down = -1
        for l in 0..<Int(count[k]) {
            let node = l * n + k
            let h = height[node]
            if h > y && h - y <= LocalNav.climbUp && flag[node] & 1 != 0 && up < 0 { up = node }
            // No fall hurts: off a roof is a way down (the highest floor below first).
            if h < y { down = node }
        }
        // Climbing needs room over the climber; dropping, a clear fall from standing height at the top.
        if up >= 0 && columnFree(a, y + 0.02, height[up] + LocalNav.headroom) { return (up, 3) }
        // Dropping is awkward (a body hangs on an edge until well past it): only worth it to save a fair walk.
        // Indoors that's no shortcut down a stairwell (a hole hardly wider than a body, that bots hang on the edge
        // of): only short drops, or off a roof or ledge out in the open.
        if down >= 0 && columnFree(k, height[down] + 0.02, y + LocalNav.headroom) {
            let fall = y - height[down]
            if fall <= 1.2 { return (down, 1.5) }
            // (Or a long way down, from a ledge under an overhang: no stairwell is that deep.)
            if fall > 8 || columnFree(k, y + LocalNav.headroom, y + 60) { return (down, 8) }
        }
        return (-1, 0)
    }

    /// Whether nothing in square `k` lies between two heights.
    @inline(__always) private func columnFree(_ k: Int, _ y0: Float, _ y1: Float) -> Bool {
        let a = Int(cellStart[k]), e = Int(cellStart[k + 1])
        var free = true
        boxes.withUnsafeBufferPointer { bx in
            for q in a..<e {
                let b = bx[Int(cellList[q])]
                if b.max.y > y0 && b.min.y < y1 {
                    free = false
                    break
                }
            }
        }
        return free
    }

    /// The floor near a point: within a metre or so across, and the nearest in height within `tolerance` (or any, the
    /// lowest above the ground, if `anyLevel`).
    private func nodeNear(_ p: float3, tolerance: Float, anyLevel: Bool = false) -> Int? {
        let s = LocalNav.size
        let (ci, cj) = cellOf(p)
        var best: Int?
        var bestD = Float.greatestFiniteMagnitude
        for dj in -2...2 {
            for di in -2...2 {
                let i = ci + di, j = cj + dj
                guard i >= 0 && i < s && j >= 0 && j < s else { continue }
                let k = j * s + i
                for l in 0..<Int(count[k]) {
                    let node = l * n + k
                    let q = point(node)
                    let dy = anyLevel ? Float(l) * 3 : abs(q.y - p.y)
                    guard anyLevel || dy < tolerance else { continue }
                    let d = length(float2(q.x - p.x, q.z - p.z)) + dy + (flag[node] & 2 != 0 ? 0.3 : 0)
                    if d < bestD {
                        bestD = d
                        best = node
                    }
                }
            }
        }
        return best
    }

    private func runSearch(start: Int, goal: Int?) -> Int {
        let s = LocalNav.size, n = self.n
        search &+= 1
        let st = search
        let hf = heapF, hi = heapI, cap = heapCap
        var count0 = 0
        @inline(__always) func push(_ f: Float, _ i: Int32) {
            guard count0 < cap else { return }
            var c = count0
            count0 += 1
            while c > 0 {
                let p = (c - 1) >> 1
                if hf[p] <= f { break }
                hf[c] = hf[p]
                hi[c] = hi[p]
                c = p
            }
            hf[c] = f
            hi[c] = i
        }
        @inline(__always) func pop() -> Int32 {
            let top = hi[0]
            count0 -= 1
            let m = count0
            if m > 0 {
                let lf = hf[m], li = hi[m]
                var c = 0
                while true {
                    let l = 2 * c + 1
                    if l >= m { break }
                    var b = l
                    if l + 1 < m && hf[l + 1] < hf[l] { b = l + 1 }
                    if hf[b] >= lf { break }
                    hf[c] = hf[b]
                    hi[c] = hi[b]
                    c = b
                }
                hf[c] = lf
                hi[c] = li
            }
            return top
        }
        let goalPoint = goal.map { point($0) } ?? .zero
        @inline(__always) func h(_ node: Int) -> Float {
            guard goal != nil else { return 0 }
            let q = point(node)
            let dx = abs(q.x - goalPoint.x), dz = abs(q.z - goalPoint.z)
            return dx + dz + (1.4142 - 2) * Swift.min(dx, dz) + abs(q.y - goalPoint.y) * 0.5
        }
        dist[start] = 0
        from[start] = -1
        stamp[start] = st
        push(h(start), Int32(start))
        var best = start, bestH = h(start)
        let cs = LocalNav.cell, diag = LocalNav.cell * 1.4142
        while count0 > 0 {
            let cur = Int(pop())
            if closed[cur] == st { continue }
            closed[cur] = st
            if cur == goal { return cur }
            let hc = h(cur)
            if hc < bestH {
                bestH = hc
                best = cur
            }
            let k = cur % n
            let ci = k % s, cj = k / s
            let y = height[cur]
            for dj in -1...1 {
                let nj = cj + dj
                guard nj >= 0 && nj < s else { continue }
                for di in -1...1 where di != 0 || dj != 0 {
                    let ni = ci + di
                    guard ni >= 0 && ni < s else { continue }
                    let nk = nj * s + ni
                    var (next, extra) = move(from: cur % n, nk, y)
                    guard next >= 0, closed[next] != st else { continue }
                    if di != 0 && dj != 0 {
                        // No cutting a corner: the diagonal only between two squares level with this one, on the level.
                        if extra != 0 || walkLayer(cj * s + ni, y) < 0 || walkLayer(nj * s + ci, y) < 0 { continue }
                    }
                    if flag[next] & 2 != 0 { extra += 0.6 }
                    if flag[next] & 4 != 0 { extra += LocalNav.glass }
                    let ng = dist[cur] + (di != 0 && dj != 0 ? diag : cs) + extra
                    if stamp[next] != st || ng < dist[next] {
                        stamp[next] = st
                        dist[next] = ng
                        from[next] = Int32(cur)
                        push(ng + h(next), Int32(next))
                    }
                }
            }
        }
        return best
    }

    /// Spreads out from a point over the whole window, so `walkDistance(to:)` can say how far anything is on foot.
    @discardableResult
    func spread(from p: float3) -> Bool {
        guard let start = nodeNear(p, tolerance: 1.2) else { return false }
        searches += 1
        _ = runSearch(start: start, goal: nil)
        spreadStamp = search
        return true
    }

    /// After `spread`: how far a point is on foot, or nil if it can't be reached (or isn't in the window).
    func walkDistance(to p: float3) -> Float? {
        guard contains(p), let k = nodeNear(p, tolerance: 0.6), closed[k] == spreadStamp else { return nil }
        return dist[k]
    }

    /// A path from `a` to `b`, thinned to the points that matter. `reached` is false when it only gets as close as it
    /// can (b out of the window, or no way there). With `anyLevel`, any floor at b will do (for a point on the way
    /// somewhere, whose height isn't known).
    func findPath(from a: float3, to b: float3, anyLevel: Bool) -> (steps: [LocalStep], reached: Bool)? {
        guard let start = nodeNear(a, tolerance: 1.2) else { return nil }
        var goal = contains(b, margin: 0.5) ? nodeNear(b, tolerance: 0.6, anyLevel: anyLevel) : nil
        searches += 1
        let exact = goal != nil
        if goal == nil {
            // Toward the edge of the window nearest b, as far as it can get.
            let w = Float(LocalNav.size) * LocalNav.cell
            let q = float3(simd_clamp(b.x, minX + 0.6, minX + w - 0.6), a.y, simd_clamp(b.z, minZ + 0.6, minZ + w - 0.6))
            goal = nodeNear(q, tolerance: 0, anyLevel: true)
        }
        guard let target = goal else { return nil }
        var end = runSearch(start: start, goal: target)
        if end != target {
            // No way through to it from here (shut in a building whose door is off the window, say): of the floors
            // it can get to, go for the one on open ground, or on the window's edge, that leaves least to go.
            let st = search, s = LocalNav.size
            var best = end
            var bestScore = Float.greatestFiniteMagnitude
            let b2 = float2(b.x, b.z)
            for l in 0..<LocalNav.layers {
                for k in 0..<n where Int(count[k]) > l {
                    let node = l * n + k
                    guard closed[node] == st else { continue }
                    let i = k % s, j = k / s
                    let edge = i == 0 || j == 0 || i == s - 1 || j == s - 1
                    let p = point(node)
                    let score = length(float2(p.x, p.z) - b2) + dist[node] * 0.3
                    guard score < bestScore else { continue }
                    if edge || (p.y - ground[k] < 0.2 && columnFree(k, p.y + 0.02, p.y + 60)) {
                        bestScore = score
                        best = node
                    }
                }
            }
            end = best
        }
        var nodes: [Int] = []
        var k = end
        while k >= 0 {
            nodes.append(k)
            k = Int(from[k])
            if nodes.count > n { break }
        }
        nodes.reverse()
        // Keep the corners, and both ends of every climb or drop.
        var out: [LocalStep] = []
        var anchor = 0
        var i = 1
        while i < nodes.count {
            let rise = height[nodes[i]] - height[nodes[i - 1]]
            if abs(rise) > LocalNav.stepUp {
                if anchor != i - 1 { out.append(LocalStep(pos: point(nodes[i - 1]), climb: false, tight: true)) }
                out.append(LocalStep(pos: point(nodes[i]), climb: rise > 0, tight: true))
                anchor = i
            } else if !straight(nodes[anchor], nodes[i]) {
                anchor = i - 1
                out.append(LocalStep(pos: point(nodes[anchor]), climb: false, tight: flag[nodes[anchor]] & 2 != 0))
            }
            i += 1
        }
        let reached = exact && end == target
        if let last = nodes.last, out.last.map({ length($0.pos - point(last)) > 0.01 }) ?? true {
            let p = point(last)
            out.append(LocalStep(pos: reached && !anyLevel ? float3(b.x, p.y, b.z) : p, climb: false))
        }
        return (out, reached)
    }

    /// The window as text round a point at height y, for `--local-probe`: '.' a floor level with y, '^' one to climb
    /// to, 'v' one below, '#' none; '+' marks near a wall.
    func describe(around p: float3, radius: Int = 16) -> String {
        let s = LocalNav.size
        let (ci, cj) = cellOf(p)
        var out = ""
        for j in (cj - radius)...(cj + radius) {
            var line = ""
            for i in (ci - radius)...(ci + radius) {
                guard i >= 0 && i < s && j >= 0 && j < s else { line += " "; continue }
                let k = j * s + i
                if i == ci && j == cj { line += "@"; continue }
                let w = walkLayer(k, p.y)
                if w >= 0 { line += flag[w] & 2 != 0 ? "+" : "."; continue }
                var c = "#"
                for l in 0..<Int(count[k]) {
                    let h = height[l * n + k]
                    if h > p.y && h - p.y <= LocalNav.climbUp { c = "^" } else if h < p.y && c == "#" { c = "v" }
                }
                line += c
            }
            out += line + "\n"
        }
        let k = cj * s + ci
        out += "floors here: " + (0..<Int(count[k])).map { String(format: "%.2f", height[$0 * n + k]) }.joined(separator: " ")
        return out
    }

    /// Whether the line between two nodes stays on one level, clear of walls and edges.
    private func straight(_ a: Int, _ b: Int) -> Bool {
        let s = LocalNav.size
        let ka = a % n, kb = b % n
        var x0 = ka % s, z0 = ka / s
        let x1 = kb % s, z1 = kb / s
        let dx = abs(x1 - x0), dz = -abs(z1 - z0)
        let sx = x0 < x1 ? 1 : -1, sz = z0 < z1 ? 1 : -1
        var err = dx + dz
        var y = height[a]
        while true {
            let k = z0 * s + x0
            let node = walkLayer(k, y)
            if node < 0 { return false }
            if flag[node] & 2 != 0 && node != a && node != b { return false }
            y = height[node]
            if x0 == x1 && z0 == z1 { return node == b }
            let e2 = 2 * err
            if e2 >= dz { err += dz; x0 += sx }
            if e2 <= dx { err += dx; z0 += sz }
        }
    }
}
