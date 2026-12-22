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
        case .cypress: return (0.55, 8)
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

// MARK: standing in the ground

extension TreeSpecies {
    /// How far round its centre a trunk's foot (with its root flare) spreads, at scale 1: a bald cypress's buttress roots
    /// reach well out.
    var footRadius: Float { self == .cypress ? 3.0 : (trunk?.radius ?? 0.35) * 1.35 }

    /// How far round its centre nothing else may stand, at scale 1: a bald cypress's roots reach five metres and more.
    var room: Float { self == .cypress ? 5.4 : 0 }
}

/// Where rocks sit: low enough that the ground meets them all round, never with air under one side.
///
/// Each rock model's footprint (half its width and depth, at scale 1, as `Tools/build_veg_scans.py` makes them) and
/// height. A rock is let down until its foot is under the lowest ground across its footprint (and a little more, so the
/// rounded underside goes in too); one that would have to go most of the way under to do that, on a slope too steep for
/// it, isn't placed.
enum RockSeat {
    static let models: [String: (half: SIMD2<Float>, height: Float)] = [
        "ls_ledge_a": (SIMD2(2.61, 0.92), 2.19), "ls_ledge_b": (SIMD2(1.84, 0.71), 1.55), "ls_ledge_c": (SIMD2(1.55, 0.47), 1.30),
        "fr_rock_a": (SIMD2(2.10, 2.10), 1.83), "fr_rock_b": (SIMD2(3.35, 3.35), 2.56), "fr_rock_c": (SIMD2(1.12, 1.12), 0.89),
        "ls_rock_a": (SIMD2(2.10, 2.10), 1.83), "ls_rock_b": (SIMD2(3.35, 3.35), 2.56), "ls_rock_c": (SIMD2(1.12, 1.12), 0.89),
    ]

    struct Seat {
        /// Where the rock's foot goes, and how tall it stands from there.
        var y: Float
        var height: Float
        /// How much of it shows above the highest ground under it, as a share of its height.
        var showing: Float
    }

    /// For measuring how it was (`--ground-check`): SLIPSTREAM_NO_SEAT=1 places rocks and trees as they were placed before.
    static let off = ProcessInfo.processInfo.environment["SLIPSTREAM_NO_SEAT"] == "1"

    /// How far a ledge leans forward, down the slope it faces (radians, about its own x axis): most of the way to lying
    /// along the hill, as a bed of rock does. Boulders don't lean.
    static func tilt(_ name: String, _ x: Float, _ z: Float, yaw: Float, scale: Float, ground: (Float, Float) -> Float) -> Float {
        guard !off, name.hasPrefix("ls_ledge"), let m = models[name] else { return 0 }
        // Down the slope along the ledge's own +z (its face), across its depth.
        let d = Swift.max(1, m.half.y * scale * 2)
        let fx = sin(yaw), fz = cos(yaw)
        let drop = ground(x - fx * d * 0.5, z - fz * d * 0.5) - ground(x + fx * d * 0.5, z + fz * d * 0.5)
        return simd_clamp(atan2(drop, d) * 0.85, 0, 0.8)
    }

    static func seat(_ name: String, _ x: Float, _ z: Float, yaw: Float, scale: Float, ground: (Float, Float) -> Float) -> Seat? {
        guard !off, let m = models[name] else { return nil }
        let pitch = tilt(name, x, z, yaw: yaw, scale: scale, ground: ground)
        let c = cos(yaw), s = sin(yaw), cp = cos(pitch), sp = sin(pitch)
        // Over its base, turned by its yaw and leaned by its tilt: where each point of the base would be with the rock's foot at 0, and the ground under it.
        var lo = Float.greatestFiniteMagnitude, hi = -Float.greatestFiniteMagnitude
        for j in 0...6 {
            for i in 0...6 {
                let u = (Float(i) / 3 - 1) * m.half.x * scale, v = (Float(j) / 3 - 1) * m.half.y * scale
                let lz = v * cp, ly = -v * sp
                let h = ground(x + c * u + s * lz, z - s * u + c * lz) - ly
                lo = Swift.min(lo, h)
                hi = Swift.max(hi, h)
            }
        }
        let height = m.height * scale
        // Down past the lowest ground by three tenths of its height, so its rounded underside goes in too.
        let y = lo - (0.3 * height + 0.12)
        return Seat(y: y, height: height, showing: (y + height * cp - hi) / height)
    }

    /// Whether a rock can sit there with enough of it showing (the rest is in the ground).
    static func fits(_ name: String, _ x: Float, _ z: Float, yaw: Float, scale: Float, ground: (Float, Float) -> Float) -> Bool {
        guard let s = seat(name, x, z, yaw: yaw, scale: scale, ground: ground) else { return true }
        // A ledge (leaned along the hill) may stand only a little out of the slope above it, a bed of rock coming out of the
        // hill; a boulder must stand out of the ground by a good part of itself.
        return s.showing > (name.hasPrefix("ls_ledge") ? 0.1 : 0.25)
    }
}
