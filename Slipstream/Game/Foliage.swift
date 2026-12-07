import Foundation
import simd

/// The leaves of the trees and bushes, as far as seeing goes: bullets go through leaves, but nobody sees through a
/// crown, so a bot doesn't spot (or keep shooting at) someone hidden in or behind one. Each crown is an upright
/// ellipsoid, made a little smaller than it is drawn, since the edge of a crown is thin; a big tree may have two.
/// Seeing through a crown's edge, or the far side of one bush, is allowed: a line is blocked once it has passed
/// through enough leaves (`Foliage.cover`), each kind of tree counting its own density.
struct Foliage {
    struct Crown {
        var center: float3
        var radius: Float
        var halfHeight: Float
        /// How many metres of this crown's leaves count as one metre of cover.
        var density: Float
    }

    /// Metres of leaves (by density) that stop sight.
    static let cover: Float = 1.6
    private static let cell: Float = 16

    private(set) var crowns: [Crown] = []
    private var cells: [Int64: [Int32]] = [:]

    var isEmpty: Bool { crowns.isEmpty }

    private static func key(_ i: Int, _ j: Int) -> Int64 { Int64(i) << 32 | Int64(UInt32(bitPattern: Int32(j))) }

    mutating func add(_ c: Crown) {
        let index = Int32(crowns.count)
        crowns.append(c)
        let i0 = Int(((c.center.x - c.radius) / Foliage.cell).rounded(.down)), i1 = Int(((c.center.x + c.radius) / Foliage.cell).rounded(.down))
        let j0 = Int(((c.center.z - c.radius) / Foliage.cell).rounded(.down)), j1 = Int(((c.center.z + c.radius) / Foliage.cell).rounded(.down))
        for i in i0...i1 {
            for j in j0...j1 { cells[Foliage.key(i, j), default: []].append(index) }
        }
    }

    /// A tree's crown (or crowns) for its kind, where it stands, at its size.
    mutating func addTree(_ kind: TreeSpecies, at p: float3, scale: Float) {
        let h = kind.size.height * scale, r = kind.size.radius * scale
        // Where the leaves start and stop up the tree, as fractions of its height, how far they spread as a fraction
        // of the drawn crown, and how thick they are.
        let (bottom, top, spread, density): (Float, Float, Float, Float)
        switch kind {
        case .liveOak: (bottom, top, spread, density) = (0.22, 1.0, 0.8, 1.0)
        case .juniper: (bottom, top, spread, density) = (0.04, 1.0, 0.82, 1.25)
        case .cypress: (bottom, top, spread, density) = (0.22, 1.0, 0.7, 0.9)
        case .crepeMyrtle: (bottom, top, spread, density) = (0.28, 1.0, 0.8, 0.75)
        case .bush: (bottom, top, spread, density) = (0.0, 1.0, 0.9, 1.3)
        case .cedarElm: (bottom, top, spread, density) = (0.25, 1.0, 0.8, 0.85)
        case .pecan: (bottom, top, spread, density) = (0.25, 1.0, 0.75, 0.75)
        case .palm: (bottom, top, spread, density) = (0.82, 1.0, 0.9, 0.55)
        }
        let y0 = p.y + h * bottom, y1 = p.y + h * top
        add(Crown(center: float3(p.x, (y0 + y1) * 0.5, p.z), radius: r * spread, halfHeight: Swift.max((y1 - y0) * 0.5, 0.3), density: density))
    }

    /// A conifer: wide at the bottom and narrowing to the top, as two crowns one over the other.
    mutating func addConifer(at p: float3, height h: Float, reach r: Float, from bottom: Float, density: Float) {
        let y0 = p.y + bottom, span = h - bottom
        add(Crown(center: float3(p.x, y0 + span * 0.25, p.z), radius: r * 0.9, halfHeight: span * 0.28, density: density))
        add(Crown(center: float3(p.x, y0 + span * 0.65, p.z), radius: r * 0.55, halfHeight: span * 0.3, density: density))
    }

    /// How much cover the leaves between two points give: metres of leaves passed through, each weighted by its
    /// crown's density.
    func cover(_ a: float3, _ b: float3, stopAt limit: Float = .greatestFiniteMagnitude) -> Float {
        guard !crowns.isEmpty else { return 0 }
        let d = b - a
        let flat = float2(d.x, d.z)
        let flatLength = length(flat)
        let total = length(d)
        guard total > 1e-4 else { return 0 }
        // Walk the squares the line crosses on the ground, as a grid walk does.
        var i = Int((a.x / Foliage.cell).rounded(.down)), j = Int((a.z / Foliage.cell).rounded(.down))
        let iEnd = Int((b.x / Foliage.cell).rounded(.down)), jEnd = Int((b.z / Foliage.cell).rounded(.down))
        let stepI = d.x > 0 ? 1 : -1, stepJ = d.z > 0 ? 1 : -1
        let dir = flatLength > 1e-5 ? flat / flatLength : float2(1, 0)
        func boundary(_ v: Float, _ k: Int, _ step: Int) -> Float { Float(step > 0 ? k + 1 : k) * Foliage.cell - v }
        var tMaxI = abs(dir.x) > 1e-6 ? boundary(a.x, i, stepI) / dir.x : .greatestFiniteMagnitude
        var tMaxJ = abs(dir.y) > 1e-6 ? boundary(a.z, j, stepJ) / dir.y : .greatestFiniteMagnitude
        let tDeltaI = abs(dir.x) > 1e-6 ? Foliage.cell / abs(dir.x) : .greatestFiniteMagnitude
        let tDeltaJ = abs(dir.y) > 1e-6 ? Foliage.cell / abs(dir.y) : .greatestFiniteMagnitude
        // A crown can be listed in several squares the line crosses: count each once. There are only ever a few.
        var seen: [Int32] = []
        seen.reserveCapacity(32)
        var sum: Float = 0
        for _ in 0..<512 {
            if let list = cells[Foliage.key(i, j)] {
                for c in list where !seen.contains(c) {
                    seen.append(c)
                    sum += chord(crowns[Int(c)], a, d) * total * crowns[Int(c)].density
                    if sum >= limit { return sum }
                }
            }
            if i == iEnd && j == jEnd { break }
            if tMaxI < tMaxJ {
                if tMaxI > flatLength { break }
                i += stepI
                tMaxI += tDeltaI
            } else {
                if tMaxJ > flatLength { break }
                j += stepJ
                tMaxJ += tDeltaJ
            }
        }
        return sum
    }

    /// The fraction of the segment from `a` along `d` that lies inside a crown.
    private func chord(_ c: Crown, _ a: float3, _ d: float3) -> Float {
        // Squash the ellipsoid to a sphere of its radius.
        let squash = c.radius / c.halfHeight
        let p = float3(a.x - c.center.x, (a.y - c.center.y) * squash, a.z - c.center.z)
        let q = float3(d.x, d.y * squash, d.z)
        let A = dot(q, q), B = 2 * dot(p, q), C = dot(p, p) - c.radius * c.radius
        let disc = B * B - 4 * A * C
        guard disc > 0, A > 1e-9 else { return 0 }
        let s = sqrt(disc)
        let t0 = Swift.max((-B - s) / (2 * A), 0), t1 = Swift.min((-B + s) / (2 * A), 1)
        return Swift.max(t1 - t0, 0)
    }
}

extension World {
    /// Whether one point can be seen from another: nothing drawn in the way (`lineOfSight`), not too many leaves, and
    /// not too much smoke (`Smoke.swift`).
    func canSee(_ a: float3, _ b: float3) -> Bool {
        if !foliage.isEmpty && foliage.cover(a, b, stopAt: Foliage.cover) >= Foliage.cover { return false }
        if !smoke.isEmpty && smoke.blocks(a, b) { return false }
        return lineOfSight(a, b)
    }
}
