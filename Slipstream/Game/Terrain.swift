import Foundation
import simd

/// Ground that isn't flat: a height for every point of a map, kept as a grid of heights with each square of the grid
/// split into two flat triangles, exactly as it is drawn. Soldiers walk on it, bullets and eyes stop at it, and the
/// navigation grid starts from it. Buildings stand on level pads the map leaves in it.
final class Terrain {
    let minX: Float, minZ: Float
    let cell: Float
    /// How many heights there are each way: one more than the squares.
    let nx: Int, nz: Int
    let heights: [Float]
    let maxHeight: Float
    /// The steepest a slope can be and still be walked up: rise over run. Past it a bank is a wall. The navigation
    /// grid's own limit is a little lower, so bots never try something a soldier can't do.
    static let steepest: Float = 0.97
    /// A bank steeper than this can't be stood on either: the up part of its normal is under this, and a soldier who
    /// lands on it slides off. A little past `steepest`, so nobody slides on a slope they have just walked up.
    static let slideBelow: Float = 0.64
    /// Ground can be walked up onto only where the up part of its normal is at least this, whichever way it is come
    /// at: nobody gets up a rock face by walking along it on a slant.
    static let standable: Float = 0.70

    init(area: AABB, cell: Float = 1, height: (Float, Float) -> Float) {
        minX = area.min.x
        minZ = area.min.z
        self.cell = cell
        nx = Int(((area.max.x - area.min.x) / cell).rounded(.up)) + 1
        nz = Int(((area.max.z - area.min.z) / cell).rounded(.up)) + 1
        var h = [Float](repeating: 0, count: nx * nz)
        for iz in 0..<nz {
            for ix in 0..<nx {
                h[iz * nx + ix] = Swift.max(0, height(area.min.x + Float(ix) * cell, area.min.z + Float(iz) * cell))
            }
        }
        heights = h
        maxHeight = h.max() ?? 0
    }

    /// Heights already worked out (the big map computes them in parallel): `nx` by `nz`, row by row from `minZ`.
    init(precomputed p: (minX: Float, minZ: Float, cell: Float, nx: Int, nz: Int, heights: [Float])) {
        minX = p.minX
        minZ = p.minZ
        cell = p.cell
        nx = p.nx
        nz = p.nz
        heights = p.heights
        maxHeight = p.heights.max() ?? 0
    }

    /// The height at one of the grid's own points.
    @inline(__always) func corner(_ ix: Int, _ iz: Int) -> Float {
        heights[Swift.min(Swift.max(iz, 0), nz - 1) * nx + Swift.min(Swift.max(ix, 0), nx - 1)]
    }

    func cornerPosition(_ ix: Int, _ iz: Int) -> float3 {
        float3(minX + Float(ix) * cell, corner(ix, iz), minZ + Float(iz) * cell)
    }

    /// The ground's height anywhere. Off the edge of the grid it carries on level from the edge.
    @inline(__always) func height(_ x: Float, _ z: Float) -> Float {
        // (A NaN or infinite place would trap turned to an index: the ground at the grid's corner instead.)
        guard x.isFinite && z.isFinite else { return heights.first ?? 0 }
        let fx = Swift.min(Swift.max((x - minX) / cell, 0), Float(nx - 1) - 0.0001)
        let fz = Swift.min(Swift.max((z - minZ) / cell, 0), Float(nz - 1) - 0.0001)
        let ix = Int(fx), iz = Int(fz)
        let tx = fx - Float(ix), tz = fz - Float(iz)
        let i = iz * nx + ix
        let a = heights[i], d = heights[i + nx + 1]
        // Each square is cut from its low corner to its high one (in x and z), as `triangles` cuts it.
        if tx > tz {
            let b = heights[i + 1]
            return a + (b - a) * tx + (d - b) * tz
        }
        let c = heights[i + nx]
        return a + (c - a) * tz + (d - c) * tx
    }

    /// Which way is up from the ground there, smoothed over a square or so.
    func normal(_ x: Float, _ z: Float) -> float3 {
        let e = cell * 0.5
        return normalize(float3(height(x - e, z) - height(x + e, z), 2 * e, height(x, z - e) - height(x, z + e)))
    }

    /// Where a ray first goes under the ground, within `maxT`. One that starts under it has met it already.
    func raycast(origin o: float3, dir d: float3, maxT: Float) -> (t: Float, normal: float3)? {
        guard o.x.isFinite && o.y.isFinite && o.z.isFinite && d.x.isFinite && d.y.isFinite && d.z.isFinite && maxT.isFinite else { return nil }
        var t0: Float = 0, t1 = maxT
        // Nothing is hit above the highest ground: skip to where the ray comes down to that, stop where it climbs past.
        if o.y > maxHeight {
            guard d.y < -1e-6 else { return nil }
            t0 = (maxHeight - o.y) / d.y
        } else if d.y > 1e-6 {
            t1 = Swift.min(t1, (maxHeight - o.y) / d.y + 0.01)
        }
        guard t0 <= t1 else { return nil }
        @inline(__always) func above(_ t: Float) -> Float { o.y + d.y * t - height(o.x + d.x * t, o.z + d.z * t) }
        var before = t0
        if above(before) < 0 { return (before, normal(o.x + d.x * before, o.z + d.z * before)) }
        // Three quarters of a square at a time across the ground; a ray going nearly straight down takes it in one.
        let across = (d.x * d.x + d.z * d.z).squareRoot()
        let stride = across > 1e-4 ? cell * 0.75 / across : t1 - t0 + 1
        while before < t1 {
            let after = Swift.min(before + stride, t1)
            if above(after) < 0 {
                var lo = before, hi = after
                for _ in 0..<10 {
                    let mid = (lo + hi) * 0.5
                    if above(mid) < 0 { hi = mid } else { lo = mid }
                }
                return (hi, normal(o.x + d.x * hi, o.z + d.z * hi))
            }
            before = after
        }
        return nil
    }

    /// Whether a box is sunk into the ground. A box resting on a slope has its uphill edge a little under the surface
    /// without being in it, so only one well into it counts.
    func overlaps(_ box: AABB) -> Bool {
        box.min.y < maxHeight && height((box.min.x + box.max.x) * 0.5, (box.min.z + box.max.z) * 0.5) > box.min.y + 0.35
    }

    /// Can a soldier whose feet are at `from` walk to `to`? Down anything; up only what isn't too steep, measured
    /// both along the step they take and by the ground they would be stepping onto.
    func walkable(from: float3, to: float3) -> Bool {
        let rise = height(to.x, to.z) - Swift.max(from.y, height(from.x, from.z))
        if rise <= 0.0005 { return true }
        let run = length(float2(to.x - from.x, to.z - from.z))
        return rise <= run * Terrain.steepest + 0.0005 && normal(to.x, to.z).y >= Terrain.standable
    }
}
