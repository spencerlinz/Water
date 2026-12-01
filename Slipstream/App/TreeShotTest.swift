import Foundation
import simd

/// Part of `--feature-test`: a team map's trees (Cloister's olives and cypresses, placed as props) are met as they are
/// drawn (`TreeTrunks`), as a city's are. Each has its trunk found; a shot at chest height at the trunk stops on its
/// bark; one just past the drawn trunk goes on by (no wall of air round it, as the slices round its foot had); and a
/// body still bumps into the trunk.
enum TreeShotTest {
    static func run(_ report: (String, Bool, String) -> Void, renderer: Renderer) {
        func check(_ name: String, _ ok: Bool, _ detail: String = "") { report(name, ok, detail) }
        let map = GameMap(id: .cloister)
        // Its props' collision, as a match has it once the map is drawn.
        _ = MapBuilder.buildGeometry(map: map, renderer: renderer)
        let waitStart = Date()
        while map.world.shots == nil && Date().timeIntervalSince(waitStart) < 60 { Thread.sleep(forTimeInterval: 0.05) }
        let trees = map.props.filter { p in
            guard case .foliage? = p.walk else { return false }
            return p.name.contains("olive") || p.name.contains("cypress")
        }
        let found = trees.filter { TreeTrunks.boxes(prop: $0) != nil }
        check("Cloister's trees: every olive and cypress has its drawn trunk found", !trees.isEmpty && found.count == trees.count,
              "\(found.count) of \(trees.count)")
        var hitTrunk = 0, passed = 0, walls: [String] = [], tried = 0
        for p in found.prefix(24) {
            guard let s = TreeTrunks.shape(prop: p.name), let boxes = TreeTrunks.boxes(prop: p) else { continue }
            // The trunk at chest height: where its boxes are, round the tree's foot.
            let chest = p.position.y + 1.3
            let low = boxes.filter { $0.min.y <= chest && $0.max.y >= chest }
            guard !low.isEmpty else { continue }
            var lo = float3(repeating: .greatestFiniteMagnitude), hi = -lo
            for b in low {
                lo = simd_min(lo, b.min)
                hi = simd_max(hi, b.max)
            }
            let middle = float3((lo.x + hi.x) * 0.5, chest, (lo.z + hi.z) * 0.5)
            let halfWidth = Swift.max(hi.x - lo.x, hi.z - lo.z) * 0.5
            _ = s
            // From each of four ways, 4 m out: at the middle, and 0.35 m clear of the trunk's widest.
            for k in 0..<4 {
                let a = Float(k) * .pi / 2 + 0.3
                let out = float3(cos(a), 0, sin(a))
                let from = middle + out * 4
                // Nothing else in the way of this one (a wall, another tree): only count clear lines.
                guard map.world.raycast(origin: from, dir: -out, maxT: 3.2) == nil else { continue }
                tried += 1
                if let h = map.world.shotCast(origin: from, dir: -out, maxT: 4.6), h.t > 4 - halfWidth - 0.2 { hitTrunk += 1 }
                let side = cross(out, float3(0, 1, 0))
                let pastFrom = middle + out * 4 + side * (halfWidth + 0.5)
                guard map.world.raycast(origin: pastFrom, dir: -out, maxT: 8) == nil else { continue }
                if let h = map.world.shotCast(origin: pastFrom, dir: -out, maxT: 8), h.t < 5 {
                    walls.append(String(format: "%@ at (%.0f, %.0f): %.2f m", p.name, p.position.x, p.position.z, h.t))
                } else {
                    passed += 1
                }
            }
        }
        check("Cloister's trees: a shot at a trunk stops on its bark", tried > 8 && hitTrunk * 10 >= tried * 9, "\(hitTrunk) of \(tried)")
        check("Cloister's trees: a shot just past the drawn trunk goes on by", tried > 8 && walls.isEmpty,
              walls.isEmpty ? "\(passed) of \(tried)" : walls.prefix(3).joined(separator: "; "))
        // Bodies: the trunk is solid at a body's height, where it is drawn.
        if let p = found.first, let boxes = TreeTrunks.boxes(prop: p) {
            let chest = p.position.y + 1.2
            let at = boxes.filter { $0.min.y <= chest && $0.max.y >= chest }
            let middle = at.first.map { float3(($0.min.x + $0.max.x) * 0.5, chest, ($0.min.z + $0.max.z) * 0.5) }
            check("Cloister's trees: and bodies bump into the trunk", middle.map { map.world.overlaps(AABB(min: $0 - 0.02, max: $0 + 0.02)) } ?? false)
        }
    }
}
