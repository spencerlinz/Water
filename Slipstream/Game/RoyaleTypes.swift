import Foundation
import simd

// Shared types for Slipstream's battle royale. The movement code (Movement.swift), the Austin map
// (Maps/AustinMap.swift) and the match rules (Royale.swift) all meet here, so keep these small and stable.

/// A cable strung between two anchors. Riders hang under it: their feet are `Zipline.hang` below the cable.
struct Zipline {
    var a: float3
    var b: float3
    /// The bay of the roof its top end is fixed to (`CityStructure.roofBay`), or 0: gone once that has come down.
    var part: UInt32 = 0
    static let hang: Float = 2.0
}

/// A launch pad: standing on it and pressing Use (or Jump) throws the soldier straight up into a skydive.
struct JumpTower {
    /// Centre of the pad, on its top surface.
    var base: float3
    /// How high the launch carries them above the pad, in metres.
    var launchHeight: Float = 140
    static let padRadius: Float = 1.6
}

/// A place loot is put at the start of a match. Higher tiers roll better gear.
struct LootSpot {
    var position: float3
    var tier: Int
    /// The building it's in (numbered as the city is built), or -1 outdoors; and which floor (the roof is the floor
    /// above the top one).
    var building: Int32 = -1
    var floor: Int16 = 0
}

/// A named area of the map: shown on the map screen and used by bots to choose where to drop.
struct PointOfInterest {
    var name: String
    var center: float3
    var radius: Float
    /// 0 quiet, 1 normal, 2 hot drop (more and better loot).
    var tier: Int = 1
}

/// What a map has to offer a battle royale match. Only the big map has one.
struct RoyaleLayout {
    var pois: [PointOfInterest] = []
    var loot: [LootSpot] = []
    var ziplines: [Zipline] = []
    var jumpTowers: [JumpTower] = []
    /// The square the ring may close anywhere inside; the outer edge of the first ring circumscribes it.
    var playable = AABB(min: float3(-2000, 0, -2000), max: float3(2000, 0, 2000))
    /// The height the dropship flies at.
    var dropHeight: Float = 420
}

/// Open water (a lake or river) on a map: its surface height, and where it is.
struct WaterBody {
    var level: Float
    /// Whether a point in x/z is over this water (the bed is the terrain under it).
    var contains: (Float, Float) -> Bool
    /// Where the surface isn't flat (a river stepping down its course): its height at a point, in place of `level`.
    var surface: ((Float, Float) -> Float)? = nil
}
