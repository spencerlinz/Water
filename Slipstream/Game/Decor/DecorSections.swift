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

    /// Where each section's middle is (nil for the river, which goes by distance from the water).
    static let anchors: [float2?] = [
        float2(0, -60), float2(430, -260), float2(0, -790), float2(180, -1220), float2(0, -1800), float2(1400, -1400),
        float2(1300, -300), float2(-1000, -700), float2(-880, 700), nil, float2(0, 1200), float2(650, 900),
        float2(-1650, 900), float2(-900, 1700),
    ]

    static let river = 9

    /// Which section a point is in.
    static func index(_ x: Float, _ z: Float) -> Int {
        let p = float2(x, z)
        let (d, _) = AustinLand.distance(p, AustinLand.river)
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

    /// Each section's bounding rectangle (its ground is the part of that inside the section).
    static let bounds: [WRect] = {
        var lo = [float2](repeating: float2(repeating: .greatestFiniteMagnitude), count: all.count)
        var hi = [float2](repeating: float2(repeating: -.greatestFiniteMagnitude), count: all.count)
        var z: Float = -2044
        while z < 2048 {
            var x: Float = -2044
            while x < 2048 {
                let i = index(x, z)
                lo[i] = simd_min(lo[i], float2(x - 4, z - 4))
                hi[i] = simd_max(hi[i], float2(x + 4, z + 4))
                x += 8
            }
            z += 8
        }
        return (0..<all.count).map { WRect(lo[$0].x, hi[$0].x, lo[$0].y, hi[$0].y) }
    }()

    /// Finds a section by number (1-14) or by name.
    static func find(_ s: String) -> Int? {
        if let n = Int(s), n >= 1, n <= all.count { return n - 1 }
        return all.firstIndex { $0.name.lowercased().replacingOccurrences(of: " ", with: "") == s.lowercased().replacingOccurrences(of: " ", with: "") }
    }
}
