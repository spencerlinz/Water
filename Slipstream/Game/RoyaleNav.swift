import Foundation
import QuartzCore
import simd

/// A coarse map of where a soldier can go on a big map, for bots crossing it: 2 m squares, each with a cost to cross
/// (0 for no way through). Walls and buildings block; low things that can be mantled, deep water and steep ground cost
/// more. Built once from the collision world, in well under a second, and searched with A*.
///
/// Made `forMechs`, it is the map a bot pilots a mech by instead: 3 m squares, blocked only by what stops a mech (big
/// things standing in the way at its height, `Game.mechBlocked`), and then a square further round each of those, as a
/// mech is nearly 8 m across. Cars, posts, trees and kiosks it walks over or through; water it wades.
final class RoyaleNav {
    let cell: Float
    let minX: Float, minZ: Float
    let nx: Int, nz: Int
    /// 0 blocked, otherwise the cost to step into the square (10 is plain ground).
    let cost: UnsafeMutablePointer<UInt8>

    private let g: UnsafeMutablePointer<Float>
    private let from: UnsafeMutablePointer<Int32>
    private let stamp: UnsafeMutablePointer<UInt32>
    private let closed: UnsafeMutablePointer<UInt32>
    private var search: UInt32 = 0
    /// The open list, a binary heap, kept outside Swift arrays so pushing and popping costs no access checks.
    private let heapF: UnsafeMutablePointer<Float>
    private let heapI: UnsafeMutablePointer<Int32>
    private let heapCap = 1 << 19
    private(set) var searches = 0
    private(set) var expanded = 0
    /// Mech Royale's walls (`HexRoyale.swift`): each square's hex (`HexBoard.count` off the board), and whether a path
    /// may step from one hex into another, for each pair. Nil off Mech Royale.
    private var hexOf: UnsafeMutablePointer<UInt8>?
    private var hexBoardKey = float3.zero
    private let pass: UnsafeMutablePointer<Bool> = {
        let p = UnsafeMutablePointer<Bool>.allocate(capacity: RoyaleNav.hexSlots * RoyaleNav.hexSlots)
        p.initialize(repeating: true, count: RoyaleNav.hexSlots * RoyaleNav.hexSlots)
        return p
    }()
    private static let hexSlots = HexBoard.count + 1
    /// The walls' state last told (`HexState.wallRevision`), -1 for none.
    private(set) var fenceRevision = -1

    /// Whether it is the mechs' map (`forMechs`).
    let forMechs: Bool

    init(world: World, area: AABB, forMechs: Bool = false) {
        let tStart = Date()
        cell = forMechs ? 3 : 2
        self.forMechs = forMechs
        minX = area.min.x
        minZ = area.min.z
        nx = Int(((area.max.x - area.min.x) / cell).rounded(.up))
        nz = Int(((area.max.z - area.min.z) / cell).rounded(.up))
        let n = nx * nz
        let c = RoyaleNav.costs(world: world, forMechs: forMechs, cell: cell, minX: minX, minZ: minZ, nx: nx, nz: nz, i0: 0, j0: 0, w: nx, h: nz,
                                solids: nil)
        cost = .allocate(capacity: n)
        cost.initialize(from: c, count: n)
        print(String(format: "royale nav%@: %.2f s", forMechs ? " (mechs)" : "", Date().timeIntervalSince(tStart)))
        g = .allocate(capacity: n)
        from = .allocate(capacity: n)
        self.stamp = .allocate(capacity: n)
        closed = .allocate(capacity: n)
        self.stamp.initialize(repeating: 0, count: n)
        closed.initialize(repeating: 0, count: n)
        heapF = .allocate(capacity: heapCap)
        heapI = .allocate(capacity: heapCap)
    }

    /// The cost of each square in a window of the map, `w` by `h` from square (`i0`, `j0`), from the world as it is:
    /// the ground, water, and what stands on it (`solids`, the world's solids that may touch the window; all of them
    /// when nil). The same for any square however big the window round it.
    private static func costs(world: World, forMechs: Bool, cell cellL: Float, minX mx: Float, minZ mz: Float, nx nxL: Int, nz nzL: Int,
                              i0 wi0: Int, j0 wj0: Int, w: Int, h: Int, solids: [Int]?) -> [UInt8] {
        var c = [UInt8](repeating: 10, count: w * h)
        // The ground under each square of the window and the squares round it.
        let gw = w + 2
        var ground = [Float](repeating: 0, count: gw * (h + 2))
        // One thread: shared objects touched from many threads at once cost more in reference counting than the work
        // itself.
        let terrain = world.terrain
        let waters = world.water
        @inline(__always) func height(_ i: Int, _ j: Int) -> Float {
            terrain?.height(mx + (Float(i) + 0.5) * cellL, mz + (Float(j) + 0.5) * cellL) ?? 0
        }
        for j in -1...h {
            for i in -1...w { ground[(j + 1) * gw + i + 1] = height(wi0 + i, wj0 + j) }
        }
        /// The ground under square (i, j) of the map.
        @inline(__always) func groundAt(_ i: Int, _ j: Int) -> Float {
            let li = i - wi0, lj = j - wj0
            if li >= -1 && li <= w && lj >= -1 && lj <= h { return ground[(lj + 1) * gw + li + 1] }
            return height(i, j)
        }
        // Steepness from the heights either side; standable needs an up-normal of at least `Terrain.standable`.
        let maxRise = cellL * 2 * (1 / (Terrain.standable * Terrain.standable) - 1).squareRoot()
        for lj in 0..<h {
            for li in 0..<w {
                let i = wi0 + li, j = wj0 + lj
                guard i >= 1, i < nxL - 1, j >= 1, j < nzL - 1 else { continue }
                let dx = groundAt(i + 1, j) - groundAt(i - 1, j), dz = groundAt(i, j + 1) - groundAt(i, j - 1)
                if (dx * dx + dz * dz).squareRoot() > maxRise { c[lj * w + li] = 0 }
            }
        }
        if !waters.isEmpty {
            for lj in 0..<h {
                for li in 0..<w {
                    let x = mx + (Float(wi0 + li) + 0.5) * cellL, z = mz + (Float(wj0 + lj) + 0.5) * cellL
                    let k = lj * w + li
                    if let wt = waters.first(where: { $0.contains(x, z) }), wt.level - groundAt(wi0 + li, wj0 + lj) > 1.1 { c[k] = forMechs ? 14 : 40 }
                }
            }
        }
        let wi1 = wi0 + w - 1, wj1 = wj0 + h - 1
        // Solids standing in the way at body height block; low ones can be climbed over at a price.
        func block(_ b: AABB) {
            let i0 = Swift.max(0, Int((b.min.x - mx) / cellL)), i1 = Swift.min(nxL - 1, Int((b.max.x - mx) / cellL))
            let j0 = Swift.max(0, Int((b.min.z - mz) / cellL)), j1 = Swift.min(nzL - 1, Int((b.max.z - mz) / cellL))
            guard i0 <= i1 && j0 <= j1 else { return }
            // Most boxes are upper floors and roofs, well above anyone's head wherever they stand: skip them whole.
            var lo = Float.greatestFiniteMagnitude, hi = -lo
            for (a, b2) in [(i0, j0), (i1, j0), (i0, j1), (i1, j1), ((i0 + i1) / 2, (j0 + j1) / 2)] {
                let hh = groundAt(a, b2)
                lo = Swift.min(lo, hh)
                hi = Swift.max(hi, hh)
            }
            if b.min.y >= hi + 1.9 || b.max.y <= lo + 0.46 { return }
            let ci0 = Swift.max(i0, wi0), ci1 = Swift.min(i1, wi1), cj0 = Swift.max(j0, wj0), cj1 = Swift.min(j1, wj1)
            guard ci0 <= ci1 && cj0 <= cj1 else { return }
            // A square is blocked only by a box that runs most of the way across it: a doorway (1.5 m or more) always
            // leaves one square along a wall open, and the fine grid round a bot (LocalNav) finds the way through.
            let thin = Swift.min(b.max.x - b.min.x, b.max.z - b.min.z) < 0.3
            for j in cj0...cj1 {
                let oz = Swift.min(b.max.z, mz + Float(j + 1) * cellL) - Swift.max(b.min.z, mz + Float(j) * cellL)
                for i in ci0...ci1 {
                    let ox = Swift.min(b.max.x, mx + Float(i + 1) * cellL) - Swift.max(b.min.x, mx + Float(i) * cellL)
                    if Swift.max(ox, oz) < cellL * 0.68 && ox * oz < cellL * cellL * 0.4 { continue }
                    let k = (j - wj0) * w + (i - wi0)
                    let hh = groundAt(i, j)
                    if b.max.y <= hh + 0.46 || b.min.y >= hh + 1.9 { continue }
                    // Low enough to climb, unless it's too thin to stand on (a fence, a rail): then only a jump
                    // (about 1 m) gets over it.
                    if b.max.y <= hh + (thin ? 1.0 : 1.45) {
                        c[k] = c[k] == 0 ? 0 : Swift.max(c[k], 25)
                    } else {
                        c[k] = 0
                    }
                }
            }
        }
        // What stops a mech: anything at least `Mech.trample` across that stands between its step and its top.
        func blockMech(_ b: AABB) {
            guard Swift.max(b.max.x - b.min.x, b.max.z - b.min.z) >= Mech.trample else { return }
            let i0 = Swift.max(wi0, Int((b.min.x - mx) / cellL)), i1 = Swift.min(wi1, Int((b.max.x - mx) / cellL))
            let j0 = Swift.max(wj0, Int((b.min.z - mz) / cellL)), j1 = Swift.min(wj1, Int((b.max.z - mz) / cellL))
            guard i0 <= i1 && j0 <= j1 else { return }
            for j in j0...j1 {
                for i in i0...i1 {
                    let k = (j - wj0) * w + (i - wi0)
                    let hh = groundAt(i, j)
                    if b.max.y <= hh + Mech.step || b.min.y >= hh + Mech.height { continue }
                    c[k] = 0
                }
            }
        }
        // A heap of rubble (`CollapseHeap`) is walked over: the fine grid round a bot finds the way up it.
        let all = solids ?? Array(world.solids.indices)
        if forMechs {
            // A tree it walks through, however thick its trunk (`Mech.mechBlocked`); and the arm of a traffic signal, which
            // gives way to it (`GameStreetLights.swift`).
            for i in all where world.solidTags[i] != SolidTag.tree && world.solidTags[i] != SolidTag.rubble {
                let b = world.solids[i]
                if world.solidTags[i] == SolidTag.piece && Swift.min(b.max.x - b.min.x, b.max.z - b.min.z) < 0.2 && b.max.y - b.min.y < 0.2 { continue }
                blockMech(b)
            }
            for p in world.prisms { blockMech(p.bounds) }
            // A square further round everything that blocks: the middle of an open square is then at least 4.5 m from
            // anything in the way, more than a mech's half-width.
            let was = c
            for j in 0..<h {
                for i in 0..<w where was[j * w + i] == 0 {
                    for dj in -1...1 {
                        for di in -1...1 {
                            let a = i + di, b = j + dj
                            if a >= 0 && a < w && b >= 0 && b < h { c[b * w + a] = 0 }
                        }
                    }
                }
            }
        } else {
            for i in all where world.solidTags[i] != SolidTag.rubble { block(world.solids[i]) }
            for p in world.prisms where p.bounds.size.x > 0.3 || p.bounds.size.z > 0.3 { block(p.bounds) }
        }
        return c
    }

    /// The squares in `region` worked out again from the world as it is now: where a building has come down (its walls
    /// gone, its rubble to cross), or been put back for a new match.
    func refresh(world: World, region r: AABB) {
        // The mechs' map: a square further round, as everything blocking is grown by one.
        let pad = forMechs ? 2 : 1
        let i0 = Swift.max(0, Int(((r.min.x - minX) / cell).rounded(.down)) - pad), i1 = Swift.min(nx - 1, Int(((r.max.x - minX) / cell).rounded(.down)) + pad)
        let j0 = Swift.max(0, Int(((r.min.z - minZ) / cell).rounded(.down)) - pad), j1 = Swift.min(nz - 1, Int(((r.max.z - minZ) / cell).rounded(.down)) + pad)
        guard i0 <= i1, j0 <= j1 else { return }
        let w = i1 - i0 + 1, h = j1 - j0 + 1
        var near: [Int] = []
        var seen = Set<Int>()
        world.eachSolidIndex(x0: minX + Float(i0) * cell - 1, x1: minX + Float(i1 + 1) * cell + 1, z0: minZ + Float(j0) * cell - 1,
                             z1: minZ + Float(j1 + 1) * cell + 1) { i in
            if seen.insert(i).inserted { near.append(i) }
        }
        near.sort()
        let c = RoyaleNav.costs(world: world, forMechs: forMechs, cell: cell, minX: minX, minZ: minZ, nx: nx, nz: nz, i0: i0, j0: j0, w: w, h: h, solids: near)
        // The edge of the window is only as good as what was seen round it: on the mechs' map, keep its outer ring.
        let keep = forMechs ? 1 : 0
        for j in (j0 + (j0 > 0 ? keep : 0))...(j1 - (j1 < nz - 1 ? keep : 0)) {
            for i in (i0 + (i0 > 0 ? keep : 0))...(i1 - (i1 < nx - 1 ? keep : 0)) {
                cost[j * nx + i] = c[(j - j0) * w + (i - i0)]
            }
        }
    }

    deinit {
        hexOf?.deallocate()
        pass.deallocate()
        g.deallocate()
        from.deallocate()
        stamp.deallocate()
        closed.deallocate()
        heapF.deallocate()
        heapI.deallocate()
        cost.deallocate()
    }

    /// Tells the map which hex walls stand, or with nil that there are none. Each square's hex is worked out once for a
    /// board.
    func fence(_ hx: HexState?) {
        guard let hx else {
            hexOf?.deallocate()
            hexOf = nil
            fenceRevision = -1
            return
        }
        let b = hx.board
        let key = float3(b.centers[0].x, b.centers[0].y, b.size)
        if hexOf == nil || key != hexBoardKey {
            let t0 = Date()
            let map = hexOf ?? .allocate(capacity: nx * nz)
            for j in 0..<nz {
                for i in 0..<nx {
                    let c = center(i, j)
                    map[j * nx + i] = UInt8(b.hex(at: float2(c.x, c.z)) ?? HexBoard.count)
                }
            }
            hexOf = map
            hexBoardKey = key
            print(String(format: "royale nav: hexes marked in %.2f s", Date().timeIntervalSince(t0)))
        }
        let n = RoyaleNav.hexSlots
        for a in 0..<n {
            for c in 0..<n { pass[a * n + c] = a == c || (a < HexBoard.count && c < HexBoard.count && hx.open(a, c)) }
        }
        fenceRevision = hx.wallRevision
    }

    @inline(__always) func index(_ p: float3) -> (Int, Int) {
        (Swift.min(Swift.max(Int((p.x - minX) / cell), 0), nx - 1), Swift.min(Swift.max(Int((p.z - minZ) / cell), 0), nz - 1))
    }

    @inline(__always) func center(_ i: Int, _ j: Int) -> float3 {
        float3(minX + (Float(i) + 0.5) * cell, 0, minZ + (Float(j) + 0.5) * cell)
    }

    func passable(_ p: float3) -> Bool {
        let (i, j) = index(p)
        return cost[j * nx + i] != 0
    }

    /// The nearest open square to a point, searching outward a few squares.
    private func open(near i: Int, _ j: Int) -> Int? {
        if cost[j * nx + i] != 0 { return j * nx + i }
        for r in 1...6 {
            for dj in -r...r {
                for di in -r...r where abs(di) == r || abs(dj) == r {
                    let a = i + di, b = j + dj
                    if a >= 0 && a < nx && b >= 0 && b < nz && cost[b * nx + a] != 0 { return b * nx + a }
                }
            }
        }
        return nil
    }

    /// A path of points from `a` toward `b`. When `b` can't be reached within the search budget, the path goes to the
    /// square that got closest. Points are thinned to the corners that matter.
    private(set) var searchWorst: Double = 0
    private(set) var searchTotal: Double = 0

    func findPath(from a: float3, to b: float3, budget: Int = 40000) -> [float3]? {
        let t0 = CACurrentMediaTime()
        defer {
            let dt = CACurrentMediaTime() - t0
            searchWorst = Swift.max(searchWorst, dt)
            searchTotal += dt
        }
        let (ai, aj) = index(a), (bi, bj) = index(b)
        guard let start = open(near: ai, aj), let goal = open(near: bi, bj) else { return nil }
        searches += 1
        search &+= 1
        let s = search
        let cost = self.cost, g = self.g, from = self.from, stamp = self.stamp, closed = self.closed, nx = self.nx, nz = self.nz
        let hexOf = self.hexOf, pass = self.pass, slots = RoyaleNav.hexSlots
        let gi = goal % nx, gj = goal / nx
        @inline(__always) func h(_ k: Int) -> Float {
            let dx = Float(abs(k % nx - gi)), dz = Float(abs(k / nx - gj))
            return (dx + dz + (1.4142 - 2) * Swift.min(dx, dz)) * 10
        }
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
            let n = count0
            if n > 0 {
                let lf = hf[n], li = hi[n]
                var c = 0
                while true {
                    let l = 2 * c + 1
                    if l >= n { break }
                    var m = l
                    if l + 1 < n && hf[l + 1] < hf[l] { m = l + 1 }
                    if hf[m] >= lf { break }
                    hf[c] = hf[m]
                    hi[c] = hi[m]
                    c = m
                }
                hf[c] = lf
                hi[c] = li
            }
            return top
        }
        g[start] = 0
        from[start] = -1
        stamp[start] = s
        push(h(start), Int32(start))
        var best = start, bestH = h(start)
        var count = 0
        let dirs: [(Int, Int, Float)] = [(1, 0, 1), (-1, 0, 1), (0, 1, 1), (0, -1, 1), (1, 1, 1.4142), (1, -1, 1.4142), (-1, 1, 1.4142), (-1, -1, 1.4142)]
        while count0 > 0 && count < budget {
            let cur = Int(pop())
            if closed[cur] == s { continue }
            closed[cur] = s
            count += 1
            if cur == goal {
                best = goal
                break
            }
            let hc = h(cur)
            if hc < bestH {
                bestH = hc
                best = cur
            }
            let ci = cur % nx, cj = cur / nx
            for (di, dj, len) in dirs {
                let ni = ci + di, nj = cj + dj
                guard ni >= 0 && ni < nx && nj >= 0 && nj < nz else { continue }
                let k = nj * nx + ni
                let c = cost[k]
                guard c != 0, closed[k] != s else { continue }
                // No stepping through a hex wall that stands.
                if let hm = hexOf {
                    let ha = Int(hm[cur]), hb = Int(hm[k])
                    if ha != hb && !pass[ha * slots + hb] { continue }
                }
                // No cutting a corner between two blocked squares.
                if di != 0 && dj != 0 && (cost[cj * nx + ni] == 0 || cost[nj * nx + ci] == 0) { continue }
                let ng = g[cur] + Float(c) * len
                if stamp[k] != s || ng < g[k] {
                    stamp[k] = s
                    g[k] = ng
                    from[k] = Int32(cur)
                    push(ng + h(k), Int32(k))
                }
            }
        }
        expanded += count
        var cells: [Int] = []
        var k = best
        while k >= 0 {
            cells.append(k)
            k = Int(from[k])
            if cells.count > 100000 { break }
        }
        cells.reverse()
        // Keep only the squares where a straight line from the last kept one would stop being clear.
        var out: [float3] = []
        var anchor = 0
        var i = 1
        while i < cells.count {
            if !straight(cells[anchor], cells[i]) {
                anchor = i - 1
                out.append(center(cells[anchor] % nx, cells[anchor] / nx))
            }
            i += 1
        }
        if let last = cells.last { out.append(best == goal ? b : center(last % nx, last / nx)) }
        return out
    }

    /// Whether every square on the line between two is open and no dearer than plain ground.
    private func straight(_ a: Int, _ b: Int) -> Bool {
        var x0 = a % nx, z0 = a / nx
        let x1 = b % nx, z1 = b / nx
        let dx = abs(x1 - x0), dz = -abs(z1 - z0)
        let sx = x0 < x1 ? 1 : -1, sz = z0 < z1 ? 1 : -1
        var err = dx + dz
        var lastHex = hexOf.map { Int($0[z0 * nx + x0]) } ?? 0
        while true {
            let c = cost[z0 * nx + x0]
            if c == 0 || c > 10 { return false }
            if let hm = hexOf {
                let h = Int(hm[z0 * nx + x0])
                if h != lastHex && !pass[lastHex * RoyaleNav.hexSlots + h] { return false }
                lastHex = h
            }
            if x0 == x1 && z0 == z1 { return true }
            let e2 = 2 * err
            if e2 >= dz { err += dz; x0 += sx }
            if e2 <= dx { err += dx; z0 += sz }
        }
    }
}
