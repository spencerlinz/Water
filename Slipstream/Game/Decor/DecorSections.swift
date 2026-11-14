import Foundation
import simd

/// One part of the map to decorate. Each lives in its own file in `Decor/Sections/`, so the people (or agents)
/// decorating different parts never touch the same file.
protocol DecorSectionPlan {
    var name: String { get }
    /// Furnish this section's buildings (`ctx.buildings`) and decorate its ground. Mark each building furnished
    /// (`record.furnished = true`) when done with it; any left unfurnished get their old plain blocks afterwards.
    func decorate(_ ctx: DecorContext)
}

/// The map split in fourteen: by nearest anchor, except the river and its banks, which are a section of their own.
enum DecorSections {
    static let all: [DecorSectionPlan] = [
        S01Downtown(), S02SixthStreet(), S03Capitol(), S04Campus(), S05HydePark(), S06Mueller(), S07EastSide(),
        S08Tarrytown(), S09Zilker(), S10LadyBirdLake(), S11SouthCongress(), S12TravisHeights(), S13WestLakeHills(),
        S14Greenbelt(),
    ]

    /// Where each section's middle is (nil for the river, which goes by distance from the water), on the map being
    /// built: Austin's (see `AustinPlan.full`) or Austin Compact's.
    static var anchors: [float2?] { AustinPlan.current.sectionAnchors }

    /// How far a section's place was moved from where Austin has it (zero on Austin): sections add it to Austin's
    /// coordinates.
    static func shift(_ section: Int) -> float2 { AustinPlan.current.sectionShift[section] }

    static let river = 9

    /// Which section a point is in.
    static func index(_ x: Float, _ z: Float) -> Int {
        index(x, z, AustinLand.river, anchors)
    }

    static func index(_ x: Float, _ z: Float, _ riverLine: [float2], _ anchors: [float2?]) -> Int {
        let p = float2(x, z)
        let (d, _) = AustinLand.distance(p, riverLine)
        if d < AustinLand.riverHalfWidth(z) + 60 { return river }
        var best = 0
        var bestD = Float.greatestFiniteMagnitude
        for (i, a) in anchors.enumerated() {
            guard let a = a else { continue }
            let dd = length_squared(p - a)
            if dd < bestD {
                bestD = dd
                best = i
            }
        }
        return best
    }

    /// Each section's bounding rectangle (its ground is the part of that inside the section), on the map being built.
    static var bounds: [WRect] {
        let plan = AustinPlan.current
        if let b = boundsByMap[plan.name] { return b }
        let b = makeBounds(plan)
        boundsByMap[plan.name] = b
        return b
    }
    private static var boundsByMap: [String: [WRect]] = [:]

    private static func makeBounds(_ plan: AustinPlan) -> [WRect] {
        let riverLine = plan.river, anchors = plan.sectionAnchors
        var lo = [float2](repeating: float2(repeating: .greatestFiniteMagnitude), count: all.count)
        var hi = [float2](repeating: float2(repeating: -.greatestFiniteMagnitude), count: all.count)
        let half = plan.half
        var z: Float = -half + 4
        while z < half {
            var x: Float = -half + 4
            while x < half {
                let i = index(x, z, riverLine, anchors)
                lo[i] = simd_min(lo[i], float2(x - 4, z - 4))
                hi[i] = simd_max(hi[i], float2(x + 4, z + 4))
                x += 8
            }
            z += 8
        }
        return (0..<all.count).map { WRect(lo[$0].x, hi[$0].x, lo[$0].y, hi[$0].y) }
    }

    /// Finds a section by number (1-14) or by name.
    static func find(_ s: String) -> Int? {
        if let n = Int(s), n >= 1, n <= all.count { return n - 1 }
        return all.firstIndex { $0.name.lowercased().replacingOccurrences(of: " ", with: "") == s.lowercased().replacingOccurrences(of: " ", with: "") }
    }
}
