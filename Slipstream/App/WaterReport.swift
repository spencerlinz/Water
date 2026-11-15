import Foundation
import simd

/// `--water-report [--map id]`: builds a big map and reports its water: the grid, the surface along the river, what
/// is in the water that was dry before (loot, trees, buildings' feet, ring centres would see), and where the old flat
/// water and the new surface disagree. No window.
enum WaterReport {
    static func run() {
        let id = RoyaleSim.arg("--map").flatMap(MapID.init(rawValue:)) ?? .hillCountry
        let t0 = Date()
        let map = GameMap(id: id)
        print(String(format: "built in %.2fs", Date().timeIntervalSince(t0)))
        guard let city = map.city, let t = map.terrain else { return }
        guard let field = city.water else {
            print("no water field")
            return
        }
        print("grid \(field.nx) x \(field.nz) at \(field.cell) m from (\(field.origin.x), \(field.origin.y)); \(field.sheets.count) sheets, "
              + "\(field.sounds.count) sounds, \(field.sprays.count) sprays")
        // The old water: one flat level everywhere the ground is under it, and the pools.
        func oldLevel(_ x: Float, _ z: Float) -> Float? {
            let h = t.height(x, z)
            if id == .hillCountry {
                let L = HillLand.lakeRect
                if x > L.x0 && x < L.x1 && z > L.z0 && z < L.z1 && h < HillLand.lake { return HillLand.lake }
                return h < HillLand.water ? HillLand.water : nil
            }
            let p = AustinLand.pool
            if x > p.x0 && x < p.x1 && z > p.z0 && z < p.z1 && h < p.level { return p.level }
            return h < AustinLand.waterLevel ? AustinLand.waterLevel : nil
        }
        // Wet now and dry before, dry now and wet before, over the playable square at 2 m.
        var newlyWet = 0, newlyDry = 0
        var wetBoxes: [String: Int] = [:]
        let half = city.half
        for z in stride(from: -half, to: half, by: 2) {
            for x in stride(from: -half, to: half, by: 2) {
                let a = oldLevel(x, z) != nil, b = map.world.waterLevel(x, z) != nil
                if b && !a {
                    newlyWet += 1
                    let key = "\(Int((x / 100).rounded(.down)) * 100),\(Int((z / 100).rounded(.down)) * 100)"
                    wetBoxes[key, default: 0] += 1
                }
                if a && !b { newlyDry += 1 }
            }
        }
        print("2 m squares newly wet: \(newlyWet) (\(newlyWet * 4) m2), newly dry: \(newlyDry) (\(newlyDry * 4) m2)")
        for (k, v) in wetBoxes.sorted(by: { $0.value > $1.value }).prefix(12) { print("  newly wet near (\(k)): \(v * 4) m2") }
        // Loot, trees and the royale's spots in water now.
        if let r = map.royale {
            let wet = r.loot.filter { l in map.world.waterLevel(l.position.x, l.position.z).map { $0 > l.position.y - 0.05 } ?? false }
            let wasDry = wet.filter { l in oldLevel(l.position.x, l.position.z) == nil }
            print("loot spots under the surface: \(wet.count) (\(wasDry.count) dry before)")
            for l in wasDry.prefix(10) { print(String(format: "  loot at (%.1f, %.2f, %.1f), surface %.2f", l.position.x, l.position.y, l.position.z, map.world.waterLevel(l.position.x, l.position.z) ?? 0)) }
        }
        let trees = city.trees.filter { tr in (map.world.waterLevel(tr.position.x, tr.position.z) ?? -100) > tr.position.y + 0.3 }
        print("trees standing more than 0.3 m deep: \(trees.count)")
        for tr in trees.prefix(8) { print(String(format: "  tree at (%.1f, %.2f, %.1f), surface %.2f", tr.position.x, tr.position.y, tr.position.z, map.world.waterLevel(tr.position.x, tr.position.z) ?? 0)) }

        if id == .hillCountry {
            let river = HillLand.river
            var run: Float = 0
            print("along the river (along, x, z, surface, current m/s, white, trail, bed at the line):")
            for i in river.indices {
                if i > 0 { run += length(river[i] - river[i - 1]) }
                guard i % 6 == 0 else { continue }
                let p = river[i]
                guard let s = field.surface(p.x, p.y) else { continue }
                let k = Int(((p.y - field.origin.y) / field.cell).rounded()) * field.nx + Int(((p.x - field.origin.x) / field.cell).rounded())
                print(String(format: "  %6.0f  (%5.0f, %5.0f)  %.2f  %.2f  %.2f  %.2f  %.2f", run, p.x, p.y, s, length(field.flow[k]), field.white[k], field.trail[k],
                             city.heightAt(p.x, p.y)))
            }
            print("ground across the crossing (x = 497):")
            for z in stride(from: Float(90), through: 210, by: 6) {
                print(String(format: "  z %4.0f: ground %.2f, surface %@", z, t.height(497, z), map.world.waterLevel(497, z).map { String(format: "%.2f", $0) } ?? "-"))
            }
            print("ground along the river line through the crossing:")
            for x in stride(from: Float(470), through: 530, by: 3) {
                let n = HillLand.nearest(float2(x, 150), river)
                _ = n
                var best = (Float(0), Float.greatestFiniteMagnitude)
                for z in stride(from: Float(100), through: 200, by: 1) where t.height(x, z) < best.1 { best = (z, t.height(x, z)) }
                print(String(format: "  x %4.0f: lowest ground %.2f at z %.0f, surface there %@", x, best.1, best.0,
                             map.world.waterLevel(x, best.0).map { String(format: "%.2f", $0) } ?? "-"))
            }
            // The dam's ends.
            let crest = HillLand.lake + 3.5
            var zn: Float = 4, zs: Float = 4
            while zn > -120 && t.height(HillLand.damX, zn) < crest + 0.3 { zn -= 1 }
            while zs < 120 && t.height(HillLand.damX, zs) < crest + 0.3 { zs += 1 }
            print("dam from z \(zn - 3) to \(zs + 3)")
            for (name, x, z) in [("bridge pier south", Float(205), Float(1.8)), ("bridge pier north", 205, -36.0), ("blue hole", 10, 125), ("dam foot", -236, 4)] as [(String, Float, Float)] {
                print(String(format: "%@: ground %.2f, surface %@", name, t.height(x, z), map.world.waterLevel(x, z).map { String(format: "%.2f", $0) } ?? "-"))
            }
        } else {
            let creek = AustinLand.creek
            var run: Float = 0
            print("along Barton Creek from its mouth (along, x, z, surface, ground):")
            let line = HillLand.smooth(creek, step: 4)
            for i in line.indices {
                if i > 0 { run += length(line[i] - line[i - 1]) }
                guard i % 25 == 0 else { continue }
                let p = line[i]
                print(String(format: "  %6.0f  (%6.0f, %6.0f)  %@  %.2f", run, p.x, p.y, field.surface(p.x, p.y).map { String(format: "%.2f", $0) } ?? "-", t.height(p.x, p.y)))
            }
        }
    }
}
