import Foundation
import simd

/// `--trunk-test [--map <id>]`: walks a body in at the big trees of a map from twelve sides, up and down whatever bank they
/// stand on, as far as the collision lets it (stepping up what a soldier steps up and jumping what they jump), and says how
/// far inside the drawn bark it got. Windowless; fails if a body gets further in than its own width.
enum TrunkTest {
    static func run() -> Bool {
        let args = CommandLine.arguments
        let id = args.firstIndex(of: "--map").flatMap { $0 + 1 < args.count ? MapID(rawValue: args[$0 + 1]) : nil } ?? .austin
        let map = GameMap(id: id)
        guard let city = map.city, let terrain = map.world.terrain else { print("FAIL  no big map"); return false }
        var ok = true
        for species in TreeSpecies.allCases where species.trunk != nil {
            let all = city.trees.filter { $0.kind == species.rawValue }
            // The steepest banks first: that is where a trunk and its collision part ways.
            func slope(_ t: CityTree) -> Float {
                let r = species.footRadius * t.scale
                let h = (0..<8).map { k in terrain.height(t.position.x + cos(Float(k) * .pi / 4) * r, t.position.z + sin(Float(k) * .pi / 4) * r) }
                return h.max()! - h.min()!
            }
            let picked = all.map { ($0, slope($0)) }.sorted { $0.1 > $1.1 }.enumerated().filter { $0.offset < 40 || $0.offset % 37 == 0 }.prefix(80).map(\.element)
            guard !picked.isEmpty else { continue }
            var results = [(deep: Float, up: Float, where: String)](repeating: (0, 0, ""), count: picked.count)
            _ = map.world.overlaps(AABB(min: .zero, max: .zero))
            for t in picked { if let m = TreeTrunks.model(t.0) { _ = drawn(m) } }
            results.withUnsafeMutableBufferPointer { out in
                DispatchQueue.concurrentPerform(iterations: picked.count) { i in
                    let (t, bank) = picked[i]
                    guard let m = TreeTrunks.model(t) else { return }
                    let inverse = CityModel.treeMatrix(t).inverse, rings = drawn(m)
                    var worst: (Float, Float, String) = (0, 0, "")
                    for a in 0..<12 {
                        let d = float2(cos(Float(a) * .pi / 6 + 0.1), sin(Float(a) * .pi / 6 + 0.1)), far: Float = 9 * t.scale + 2
                        var p = float3(t.position.x + d.x * far, 0, t.position.z + d.y * far)
                        p.y = terrain.height(p.x, p.z)
                        var gone: Float = 0
                        while gone < far {
                            var n = p - float3(d.x, 0, d.y) * 0.1
                            let g = terrain.height(n.x, n.z)
                            let low = AABB(min: float3(n.x - Body.halfWidth, Swift.max(g, p.y - 0.3) + 0.05, n.z - Body.halfWidth), max: float3(n.x + Body.halfWidth, Swift.max(g, p.y - 0.3) + Body.standHeight, n.z + Body.halfWidth))
                            var y: Float?
                            for lift: Float in [0, 0.45, 1.0] {
                                let b = AABB(min: low.min + float3(0, lift, 0), max: low.max + float3(0, lift, 0))
                                var hit = false
                                map.world.eachSolid(x0: b.min.x, x1: b.max.x, z0: b.min.z, z1: b.max.z) { if $0.overlaps(b) { hit = true } }
                                if !hit { y = b.min.y - 0.05; break }
                            }
                            guard let at = y else { break }
                            n.y = Swift.max(g, at == p.y ? at - 0.3 : at)
                            p = n
                            gone += 0.1
                            // How far inside the bark its middle is, at the knee, waist and eye.
                            for h: Float in [0.5, 1.0, 1.6] {
                                let q = inverse.transformPoint(p + float3(0, h, 0))
                                let k = Int(q.y / 0.1)
                                guard k >= 0, k < rings.count else { continue }
                                for o in rings[k] {
                                    let deep = inside(o, float2(q.x, q.z)) * t.scale
                                    if deep > worst.0 { worst = (deep, p.y - t.position.y, String(format: "(%.1f %.1f %.1f) side %d, bank %.1f m, size %.2f %@", t.position.x, t.position.y, t.position.z, a, bank, t.scale, m)) }
                                }
                            }
                        }
                    }
                    out[i] = (worst.0, worst.1, worst.2)
                }
            }
            let bad = results.filter { $0.deep > Body.halfWidth }
            let good = bad.isEmpty
            ok = ok && good
            print("\(good ? "PASS" : "FAIL")  \(id.rawValue), \(species.name): \(bad.count) of \(picked.count) (of \(all.count)) can be walked into, " + String(format: "%.2f m at the worst", results.map(\.deep).max() ?? 0))
            for r in bad.sorted(by: { $0.deep > $1.deep }).prefix(4) { print(String(format: "        %.2f m in, standing %.1f m over the tree's foot: %@", r.deep, r.up, r.where)) }
        }
        // Things standing inside a trunk.
        var buried: [String] = []
        for t in city.trees where t.kind == TreeSpecies.cypress.rawValue {
            guard let m = TreeTrunks.model(t) else { continue }
            let inverse = CityModel.treeMatrix(t).inverse, rings = drawn(m)
            for p in city.props where abs(p.position.x - t.position.x) < 7 && abs(p.position.z - t.position.z) < 7 {
                let name = city.propModels[Int(p.model)]
                if name.hasPrefix("fr_rock") || name.hasPrefix("ls_") || name.contains("rock") || name.contains("log") { continue }
                let q = inverse.transformPoint(p.position + float3(0, 0.6, 0)), k = Int(q.y / 0.1)
                if k >= 0, k < rings.count, rings[k].contains(where: { inside($0, float2(q.x, q.z)) > 0.1 }) { buried.append(String(format: "%@ at (%.0f %.0f)", name, p.position.x, p.position.z)) }
            }
        }
        print("\(buried.isEmpty ? "PASS" : "FAIL")  \(id.rawValue): \(buried.count) things buried in cypress trunks \(buried.prefix(8).joined(separator: ", "))")
        return ok && buried.isEmpty
    }

    private static var cache: [String: [[[float2]]]] = [:]
    private static let lock = NSLock()

    /// The model's cross-sections that stand near its middle, slice by slice, wherever the fit put its stems.
    private static func drawn(_ model: String) -> [[[float2]]] {
        lock.lock()
        defer { lock.unlock() }
        if let c = cache[model] { return c }
        let s = TreeTrunks.shape(model)
        var out = [[[float2]]](repeating: [], count: 80)
        for (k, stem) in s.stems.enumerated() where !s.forked[k] { for r in stem { let i = Int(r.y / 0.1); if i < 80 { out[i].append(r.outline) } } }
        cache[model] = out
        return out
    }

    /// How far inside a convex, counter-clockwise outline a point is; less than nothing outside.
    private static func inside(_ o: [float2], _ p: float2) -> Float {
        var least = Float.greatestFiniteMagnitude
        for i in o.indices {
            let a = o[i], e = o[(i + 1) % o.count] - a, l = length(e)
            if l > 1e-5 { least = Swift.min(least, (e.x * (p.y - a.y) - e.y * (p.x - a.x)) / l) }
        }
        return least
    }
}
