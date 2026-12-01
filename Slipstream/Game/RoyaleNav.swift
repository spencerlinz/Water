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

    init(world: World, area: AABB, forMechs: Bool = false) {
        let tStart = Date()
        cell = forMechs ? 3 : 2
        minX = area.min.x
        minZ = area.min.z
        nx = Int(((area.max.x - area.min.x) / cell).rounded(.up))
        nz = Int(((area.max.z - area.min.z) / cell).rounded(.up))
        let n = nx * nz
        var c = [UInt8](repeating: 10, count: n)
        var ground = [Float](repeating: 0, count: n)
        let nxL = nx, nzL = nz, cellL = cell, mx = minX, mz = minZ
        // The ground: its height, how steep it is, and water. One thread: shared objects touched from many threads
        // at once cost more in reference counting than the work itself.
        let terrain = world.terrain
        let waters = world.water
        for j in 0..<nzL {
            for i in 0..<nxL {
                let x = mx + (Float(i) + 0.5) * cellL, z = mz + (Float(j) + 0.5) * cellL
                ground[j * nxL + i] = terrain?.height(x, z) ?? 0
            }
        }
        // Steepness from the heights either side; standable needs an up-normal of at least `Terrain.standable`.
        let maxRise = cellL * 2 * (1 / (Terrain.standable * Terrain.standable) - 1).squareRoot()
        for j in 1..<(nzL - 1) {
            for i in 1..<(nxL - 1) {
                let k = j * nxL + i
                let dx = ground[k + 1] - ground[k - 1], dz = ground[k + nxL] - ground[k - nxL]
                if (dx * dx + dz * dz).squareRoot() > maxRise { c[k] = 0 }
            }
        }
        if !waters.isEmpty {
            for j in 0..<nzL {
                for i in 0..<nxL {
                    let x = mx + (Float(i) + 0.5) * cellL, z = mz + (Float(j) + 0.5) * cellL
                    let k = j * nxL + i
                    if let w = waters.first(where: { $0.contains(x, z) }), w.level - ground[k] > 1.1 { c[k] = forMechs ? 14 : 40 }
                }
            }
        }
        let tGround = Date()
        // Solids standing in the way at body height block; low ones can be climbed over at a price.
        func block(_ b: AABB) {
            let i0 = Swift.max(0, Int((b.min.x - mx) / cellL)), i1 = Swift.min(nxL - 1, Int((b.max.x - mx) / cellL))
            let j0 = Swift.max(0, Int((b.min.z - mz) / cellL)), j1 = Swift.min(nzL - 1, Int((b.max.z - mz) / cellL))
            guard i0 <= i1 && j0 <= j1 else { return }
            // Most boxes are upper floors and roofs, well above anyone's head wherever they stand: skip them whole.
            var lo = Float.greatestFiniteMagnitude, hi = -lo
            for (a, b2) in [(i0, j0), (i1, j0), (i0, j1), (i1, j1), ((i0 + i1) / 2, (j0 + j1) / 2)] {
                let h = ground[b2 * nxL + a]
                lo = Swift.min(lo, h)
                hi = Swift.max(hi, h)
            }
            if b.min.y >= hi + 1.9 || b.max.y <= lo + 0.46 { return }
            // A square is blocked only by a box that runs most of the way across it: a doorway (1.5 m or more) always
            // leaves one square along a wall open, and the fine grid round a bot (LocalNav) finds the way through.
            let thin = Swift.min(b.max.x - b.min.x, b.max.z - b.min.z) < 0.3
            for j in j0...j1 {
                let oz = Swift.min(b.max.z, mz + Float(j + 1) * cellL) - Swift.max(b.min.z, mz + Float(j) * cellL)
                for i in i0...i1 {
                    let ox = Swift.min(b.max.x, mx + Float(i + 1) * cellL) - Swift.max(b.min.x, mx + Float(i) * cellL)
                    if Swift.max(ox, oz) < cellL * 0.68 && ox * oz < cellL * cellL * 0.4 { continue }
                    let k = j * nxL + i
                    let h = ground[k]
                    if b.max.y <= h + 0.46 || b.min.y >= h + 1.9 { continue }
                    // Low enough to climb, unless it's too thin to stand on (a fence, a rail): then only a jump
                    // (about 1 m) gets over it.
                    if b.max.y <= h + (thin ? 1.0 : 1.45) {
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
            let i0 = Swift.max(0, Int((b.min.x - mx) / cellL)), i1 = Swift.min(nxL - 1, Int((b.max.x - mx) / cellL))
            let j0 = Swift.max(0, Int((b.min.z - mz) / cellL)), j1 = Swift.min(nzL - 1, Int((b.max.z - mz) / cellL))
            guard i0 <= i1 && j0 <= j1 else { return }
            for j in j0...j1 {
                for i in i0...i1 {
                    let k = j * nxL + i
                    let h = ground[k]
                    if b.max.y <= h + Mech.step || b.min.y >= h + Mech.height { continue }
                    c[k] = 0
                }
            }
        }
        if forMechs {
            // A tree it walks through, however thick its trunk (`Mech.mechBlocked`).
            for (i, s) in world.solids.enumerated() where world.solidTags[i] != SolidTag.tree { blockMech(s) }
            for p in world.prisms { blockMech(p.bounds) }
            // A square further round everything that blocks: the middle of an open square is then at least 4.5 m from
            // anything in the way, more than a mech's half-width.
            let was = c
            for j in 0..<nzL {
                for i in 0..<nxL where was[j * nxL + i] == 0 {
                    for dj in -1...1 {
                        for di in -1...1 {
                            let a = i + di, b = j + dj
                            if a >= 0 && a < nxL && b >= 0 && b < nzL { c[b * nxL + a] = 0 }
                        }
                    }
                }
            }
        } else {
            for s in world.solids { block(s) }
            for p in world.prisms where p.bounds.size.x > 0.3 || p.bounds.size.z > 0.3 { block(p.bounds) }
        }
        cost = .allocate(capacity: n)
        cost.initialize(from: c, count: n)
        print(String(format: "royale nav%@: ground %.2f s, solids %.2f s", forMechs ? " (mechs)" : "", tGround.timeIntervalSince(tStart), Date().timeIntervalSince(tGround)))
        g = .allocate(capacity: n)
        from = .allocate(capacity: n)
        self.stamp = .allocate(capacity: n)
        closed = .allocate(capacity: n)
        self.stamp.initialize(repeating: 0, count: n)
        closed.initialize(repeating: 0, count: n)
        heapF = .allocate(capacity: heapCap)
        heapI = .allocate(capacity: heapCap)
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
