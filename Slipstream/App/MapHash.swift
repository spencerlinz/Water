import Foundation
import simd

/// `--map-hash [--map <id>]`: builds a big map and prints counts and a hash of everything in its city (boxes, beams,
/// trees, props), its loot spots and its battle royale layout, so a change can be checked to leave a map exactly as
/// it was. No window.
enum MapHash {
    struct FNV {
        var h: UInt64 = 0xCBF2_9CE4_8422_2325
        mutating func add(_ v: UInt64) {
            var x = v
            for _ in 0..<8 {
                h ^= x & 0xFF
                h = h &* 0x100_0000_01B3
                x >>= 8
            }
        }
        mutating func add(_ f: Float) { add(UInt64(f.bitPattern)) }
        mutating func add(_ v: float3) { add(v.x); add(v.y); add(v.z) }
        mutating func add(_ s: String) { for b in s.utf8 { add(UInt64(b)) } }
    }

    static func run() {
        let id = RoyaleSim.arg("--map").flatMap(MapID.init(rawValue:)) ?? .austin
        let map = GameMap(id: id)
        guard let city = map.city else {
            print("\(id.rawValue): no city")
            return
        }
        var boxes = FNV()
        for b in city.boxes {
            boxes.add(b.min); boxes.add(b.max)
            boxes.add(UInt64(b.mat.rawValue) | UInt64(b.tint) << 8 | UInt64(b.facade) << 16 | UInt64(b.flags) << 24)
            boxes.add(UInt64(b.shape.rawValue)); boxes.add(b.facadeTop)
        }
        for b in city.beams { boxes.add(b.a); boxes.add(b.b); boxes.add(b.radius); boxes.add(UInt64(b.mat.rawValue) | UInt64(b.tint) << 8) }
        var plants = FNV()
        for t in city.trees { plants.add(t.position); plants.add(UInt64(t.kind)); plants.add(t.scale); plants.add(t.yaw) }
        for p in city.props { plants.add(UInt64(p.model)); plants.add(p.position); plants.add(p.yaw); plants.add(p.scale) }
        var ground = FNV()
        for h in city.heights { ground.add(h) }
        for c in city.cover { ground.add(UInt64(c)) }
        var royale = FNV()
        let L = map.royale
        for l in L?.loot ?? [] { royale.add(l.position); royale.add(UInt64(l.tier)) }
        for p in L?.pois ?? [] { royale.add(p.name); royale.add(p.center); royale.add(p.radius); royale.add(UInt64(p.tier)) }
        for z in L?.ziplines ?? [] { royale.add(z.a); royale.add(z.b) }
        for j in L?.jumpTowers ?? [] { royale.add(j.base) }
        print("\(id.rawValue): \(city.boxes.count) boxes, \(city.trees.count) trees, \(city.props.count) props, \(L?.loot.count ?? 0) loot spots, "
              + "\(L?.pois.count ?? 0) POIs, \(L?.ziplines.count ?? 0) ziplines, \(L?.jumpTowers.count ?? 0) jump towers, \(DecorPass.records.count) buildings")
        if CommandLine.arguments.contains("--verbose") {
            for z in L?.ziplines ?? [] { print(String(format: "zipline (%.0f, %.0f, %.0f) to (%.0f, %.0f, %.0f)", z.a.x, z.a.y, z.a.z, z.b.x, z.b.y, z.b.z)) }
            for j in L?.jumpTowers ?? [] { print(String(format: "jump tower (%.0f, %.0f, %.0f)", j.base.x, j.base.y, j.base.z)) }
            for p in L?.pois ?? [] { print(String(format: "POI %@ (%.0f, %.0f) radius %.0f tier %d", p.name, p.center.x, p.center.z, p.radius, p.tier)) }
        }
        print(String(format: "hash: boxes %016llx, plants %016llx, ground %016llx, royale %016llx", boxes.h, plants.h, ground.h, royale.h))
    }
}
