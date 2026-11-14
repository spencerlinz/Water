import Foundation
import simd

/// The trees of the big maps (`CityTree.kind`). The first five keep the meaning the kinds had before (a "cedar" was
/// always Ashe juniper, as Texans call it); the rest are new. How each looks is `Assets/vegetation/trees.json`
/// (built by `Tools/build_austin_trees.py`); what is here is what the game itself needs to know of them, the same on
/// every Mac whatever models it has: how big they are and how thick their trunks.
enum TreeSpecies: UInt8, CaseIterable {
    case liveOak = 0, juniper, cypress, crepeMyrtle, bush, cedarElm, pecan, palm

    /// The name its models are listed under.
    var name: String {
        switch self {
        case .liveOak: return "liveoak"
        case .juniper: return "juniper"
        case .cypress: return "cypress"
        case .crepeMyrtle: return "crepemyrtle"
        case .bush: return "bush"
        case .cedarElm: return "cedarelm"
        case .pecan: return "pecan"
        case .palm: return "palm"
        }
    }

    /// Height and crown radius at scale 1, metres (what the generator makes; models from elsewhere are scaled to it).
    var size: (height: Float, radius: Float) {
        switch self {
        case .liveOak: return (12, 11)
        case .juniper: return (10, 5.6)
        case .cypress: return (23, 6.8)
        case .crepeMyrtle: return (7.4, 4)
        case .bush: return (2.2, 1.8)
        case .cedarElm: return (14.2, 7.5)
        case .pecan: return (20.6, 9.5)
        case .palm: return (15, 3)
        }
    }

    /// The trunk people bump into: radius and height at scale 1, or nil if it can be walked through.
    var trunk: (radius: Float, height: Float)? {
        switch self {
        case .liveOak: return (0.55, 3.0)
        case .juniper: return (0.3, 1.6)
        case .cypress: return (0.55, 5)
        case .crepeMyrtle: return (0.25, 1.8)
        case .bush: return nil
        case .cedarElm: return (0.33, 3.5)
        case .pecan: return (0.4, 5)
        case .palm: return (0.3, 5)
        }
    }

    /// The sizes it is planted at.
    var scales: ClosedRange<Float> {
        switch self {
        case .liveOak: return 0.55...0.82
        case .juniper: return 0.5...0.82
        case .cypress: return 0.6...1.0
        case .crepeMyrtle: return 0.7...1.05
        case .bush: return 0.5...0.9
        case .cedarElm: return 0.6...0.9
        case .pecan: return 0.6...0.95
        case .palm: return 0.8...1.1
        }
    }
}

/// Deterministic numbers from a place: the same on every Mac, and drawing none from anyone's random sequence.
enum PlaceHash {
    @inline(__always) static func mix(_ a: UInt64) -> UInt64 {
        var z = a &+ 0x9E3779B97F4A7C15
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }

    /// 0..<1 from a position and a salt.
    @inline(__always) static func unit(_ x: Float, _ z: Float, _ salt: UInt64) -> Float {
        let h = mix(UInt64(x.bitPattern) << 32 ^ UInt64(z.bitPattern) ^ salt &* 0x632BE59BD9B4E019)
        return Float(h >> 40) / Float(1 << 24)
    }
}

extension TreeSpecies {
    /// Picks from weights with a number in 0..<1.
    static func pick(_ u: Float, _ weights: [(TreeSpecies, Float)]) -> TreeSpecies {
        let total = weights.reduce(0) { $0 + $1.1 }
        var acc: Float = 0
        for (s, w) in weights {
            acc += w / total
            if u < acc { return s }
        }
        return weights.last!.0
    }
}
