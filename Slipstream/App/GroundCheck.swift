import Foundation
import simd

/// `--ground-check [--map id]`: whether what stands on the ground meets it.
/// - Trees: the gap between each trunk's foot and the ground round it (positive: air under one side of the trunk).
/// - Rocks: the gap under the bottom of each limestone rock as drawn (positive: air under it), and how many show air.
/// - Far off: how far the ground as drawn (coarser patches far from the eye) is from the exact ground, at the feet of
///   the trees, by distance from the eye, from a few places: what a tree would float or sink by if it stood on the
///   exact ground, and what is left once it is moved onto the ground as drawn (`GroundLOD.swift`).
///
/// `--ground-shots <dir> [--map id]`: pictures of the same: trees on the steepest slopes, rocks from four sides,
/// far hillsides, and (on Hill Country) the ranch and the Lime Kiln draw.
enum GroundCheck {
    static func percentile(_ a: [Float], _ p: Float) -> Float {
        guard !a.isEmpty else { return 0 }
        let s = a.sorted()
        return s[Swift.min(s.count - 1, Int(Float(s.count - 1) * p))]
    }

    static func run() {
        guard let (renderer, map) = FrameBench.setUp(), let ws = renderer.worldStream else { return }
        let city = ws.city
        print("== ground check: \(map.id.rawValue)")
        // Trees.
        var gaps: [Float] = []
        var worst: (Float, float3) = (-.greatestFiniteMagnitude, .zero)
        for t in city.trees {
            guard let trunk = (TreeSpecies(rawValue: t.kind) ?? .liveOak).trunk else { continue }
            let r = trunk.radius * t.scale
            var g: Float = -.greatestFiniteMagnitude
            for k in 0..<12 {
                let a = Float(k) * .pi / 6
                g = Swift.max(g, t.position.y - city.groundAt(t.position.x + cos(a) * r, t.position.z + sin(a) * r))
            }
            gaps.append(g)
            if g > worst.0 { worst = (g, t.position) }
        }
        let air = gaps.filter { $0 > 0.02 }.count
        let t99: Float = percentile(gaps, 0.99), t50: Float = percentile(gaps, 0.5)
        print(String(format: "trees: %d; gap between trunk foot and ground round it: worst %.2f m, 99th percentile %.2f m, median %.2f m; %d with air under them (worst at %.0f, %.0f)",
                     gaps.count, worst.0, t99, t50, air, worst.1.x, worst.1.z))
        // Rocks: under a grid of points over each one's footprint (inner four fifths, as drawn, turned and scaled), the
        // lowest point of the rock straight above, against the ground there. Positive: air under the rock there.
        if let veg = ws.vegetation {
            var rockGaps: [Float] = []
            var worstRock: (Float, float3, String) = (-.greatestFiniteMagnitude, .zero, "")
            for (_, m, prop) in veg.rockPlacements {
                guard let mesh = veg.rockFarMesh(prop: prop) else { continue }
                let n = mesh.vertexBuffer.length / MemoryLayout<VegVertex>.stride
                let v = mesh.vertexBuffer.contents().bindMemory(to: VegVertex.self, capacity: n)
                let ni = mesh.indexBuffer.length / 4
                let idx = mesh.indexBuffer.contents().bindMemory(to: UInt32.self, capacity: ni)
                var tris: [(float3, float3, float3)] = []
                tris.reserveCapacity(ni / 3)
                for t in 0..<(ni / 3) {
                    func w(_ k: Int) -> float3 { let q = v[Int(idx[t * 3 + k])]; return m.transformPoint(float3(q.px, q.py, q.pz)) }
                    tris.append((w(0), w(1), w(2)))
                }
                let lo = mesh.boundsMin, hi = mesh.boundsMax
                let inv = m.inverse
                var g: Float = -.greatestFiniteMagnitude
                for j in 0...6 {
                    for i in 0...6 {
                        let u: Float = lo.x + (hi.x - lo.x) * (0.1 + 0.8 * Float(i) / 6), w: Float = lo.z + (hi.z - lo.z) * (0.1 + 0.8 * Float(j) / 6)
                        let p = m.transformPoint(float3(u, 0, w))
                        // The lowest crossing of the rock's surface on the vertical line through p.
                        var bottom = Float.greatestFiniteMagnitude
                        for (a, b, c) in tris {
                            let d0 = float2(b.x - a.x, b.z - a.z), d1 = float2(c.x - a.x, c.z - a.z), d2 = float2(p.x - a.x, p.z - a.z)
                            let den = d0.x * d1.y - d1.x * d0.y
                            if abs(den) < 1e-9 { continue }
                            let s = (d2.x * d1.y - d1.x * d2.y) / den, t = (d0.x * d2.y - d2.x * d0.y) / den
                            if s < 0 || t < 0 || s + t > 1 { continue }
                            bottom = Swift.min(bottom, a.y + (b.y - a.y) * s + (c.y - a.y) * t)
                        }
                        // Only under its base: where its underside is in the lowest three tenths of it (not under the
                        // curve of its side, which on a rounded rock rises from the ground however it is set).
                        let local = inv * float4(p.x, bottom, p.z, 1)
                        if bottom < .greatestFiniteMagnitude && local.y - lo.y <= 0.3 * (hi.y - lo.y) {
                            g = Swift.max(g, bottom - city.groundAt(p.x, p.z))
                        }
                    }
                }
                if g == -.greatestFiniteMagnitude { continue }
                rockGaps.append(g)
                if g > worstRock.0 { worstRock = (g, m.translation, city.propModels[Int(city.props[prop].model)]) }
            }
            let r99: Float = percentile(rockGaps, 0.99), r50: Float = percentile(rockGaps, 0.5)
            let showing: Int = rockGaps.filter { $0 > 0.05 }.count
            print(String(format: "rocks: %d; air under the base: worst %.2f m (%@ at %.0f, %.0f), 99th percentile %.2f m, median %.2f m; %d show air (> 5 cm)",
                         rockGaps.count, worstRock.0, worstRock.2 as NSString, worstRock.1.x, worstRock.1.z, r99, r50, showing))
        }
        // Far off: the ground drawn under the trees' feet from a few places.
        guard let lod = ws.groundLOD else { return }
        var eyes: [(String, float3)] = []
        let pois = map.royale?.pois ?? []
        for p in pois.prefix(4) { eyes.append(("on the ground at \(p.name)", float3(p.center.x, city.groundAt(p.center.x, p.center.z) + 1.7, p.center.z))) }
        if let p = pois.first { eyes.append(("120 m over \(p.name)", float3(p.center.x, city.groundAt(p.center.x, p.center.z) + 120, p.center.z))) }
        let bands: [(Float, Float)] = [(0, 150), (150, 300), (300, 600), (600, 1200), (1200, 99999)]
        var before = [[Float]](repeating: [], count: bands.count), after = [[Float]](repeating: [], count: bands.count)
        let frame = RenderFrame()
        for (_, eye) in eyes {
            for yaw in stride(from: Float(0), to: 6.28, by: 1.57) {
                frame.eye = eye
                frame.yaw = yaw
                frame.pitch = -0.1
                renderer.ui.begin(size: float2(640, 360))
                if let cb = renderer.render(frame: frame, width: 640, height: 360) {
                    cb.commit()
                    cb.waitUntilCompleted()
                }
                let nodes = ws.selectedNodes
                for t in city.trees {
                    let d = length(float2(t.position.x - eye.x, t.position.z - eye.z))
                    guard let b = bands.firstIndex(where: { d >= $0.0 && d < $0.1 }) else { continue }
                    // The patch drawn over the foot, found from the patches themselves (not from the map of them).
                    let px: Float = t.position.x, pz: Float = t.position.z
                    guard let node = nodes.first(where: { (n: TerrainNode) -> Bool in
                        px >= n.ox && px < n.ox + n.size && pz >= n.oz && pz < n.oz + n.size
                    }) else { continue }
                    let drawn = city.drawnHeight(t.position.x, t.position.z, cell: node.size / 32)
                    let exact = city.groundAt(t.position.x, t.position.z)
                    before[b].append(abs(drawn - exact))
                    after[b].append(abs(drawn - (exact + lod.shift(city, t.position.x, t.position.z))))
                }
            }
        }
        print("ground drawn against exact ground at the trees' feet, by distance from the eye (\(eyes.count) places, 4 ways each):")
        print("  distance       samples   before: median / 99% / worst      after: median / 99% / worst")
        for (i, b) in bands.enumerated() {
            let bw: Float = before[i].max() ?? 0, aw: Float = after[i].max() ?? 0
            let top: Float = Swift.min(b.1, 9999)
            let b50: Float = percentile(before[i], 0.5), b99: Float = percentile(before[i], 0.99)
            let a50: Float = percentile(after[i], 0.5), a99: Float = percentile(after[i], 0.99)
            let n: Int = before[i].count
            print(String(format: "  %4.0f-%-6.0f m  %8d      %.2f / %.2f / %.2f m            %.3f / %.3f / %.3f m", b.0, top, n, b50, b99, bw, a50, a99, aw))
        }
    }

    // MARK: pictures

    static func shots(directory: String) {
        guard let (renderer, map) = FrameBench.setUp(), let ws = renderer.worldStream else { return }
        let city = ws.city
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let g = { (x: Float, z: Float) -> Float in city.groundAt(x, z) }
        var views: [(String, float3, float3)] = []
        let frame = RenderFrame()
        frame.time = 3
        // A tree on the steepest slope (35 degrees or more), from downhill and from the side.
        func slope(_ p: float3) -> Float {
            let e: Float = 1.5
            let dx: Float = g(p.x + e, p.z) - g(p.x - e, p.z)
            let dz: Float = g(p.x, p.z + e) - g(p.x, p.z - e)
            return length(float2(dx, dz)) / (2 * e)
        }
        let steep: [CityTree] = city.trees.filter { $0.kind != TreeSpecies.bush.rawValue && slope($0.position) > 0.7 }
        if let t = steep.max(by: { $0.scale < $1.scale }) {
            let p = t.position
            let e: Float = 1.5
            let down = -normalize(float2(g(p.x + e, p.z) - g(p.x - e, p.z), g(p.x, p.z + e) - g(p.x, p.z - e)))
            for (k, dir) in [down, float2(-down.y, down.x)].enumerated() {
                let q = float2(p.x, p.z) + dir * 9
                views.append(("tree_on_slope_\(k)", float3(q.x, g(q.x, q.y) + 1.6, q.y), p + float3(0, 1.2, 0)))
            }
            print("steepest-slope tree: \(steep.count) trees on slopes over 35 degrees; pictured at \(p)")
        }
        // Rocks from four sides: a ledge and a boulder near each named place asked for, or the first ones.
        let rockNames = Set(["ls_ledge_a", "ls_ledge_b", "ls_ledge_c", "fr_rock_a", "fr_rock_b", "fr_rock_c"])
        let rocks = city.props.enumerated().filter { rockNames.contains(city.propModels[Int($0.element.model)]) }
        func rocksNear(_ name: String, _ label: String, ledge: Bool) {
            guard let poi = map.royale?.pois.first(where: { $0.name == name }) else { return }
            let pool = rocks.filter { city.propModels[Int($0.element.model)].hasPrefix("ls_ledge") == ledge && $0.element.scale >= (ledge ? 1.2 : 0.9) }
                .sorted { length($0.element.position - poi.center) < length($1.element.position - poi.center) }
            let angles: [Float] = [0, 1.57, 3.14, 4.71]
            // The nearest whose four views are all open: the eye not in anything, and the rock in sight from it.
            for (_, r) in pool.prefix(400) {
                let size = RockSeat.models[city.propModels[Int(r.model)]] ?? (SIMD2<Float>(2, 2), 2)
                let reach: Float = 3 + 2.4 * Swift.max(size.half.x, size.half.y) * r.scale
                let target = float3(r.position.x, g(r.position.x, r.position.z) + 0.3 * size.height * r.scale, r.position.z)
                let eyes: [float3] = angles.map { a in
                    let q = float2(r.position.x + cos(a) * reach, r.position.z + sin(a) * reach)
                    return float3(q.x, g(q.x, q.y) + 1.5, q.y)
                }
                // ...and no crown between: no tree whose leaves reach over the eye or the rock.
                func underTree(_ p: float3) -> Bool {
                    city.trees.contains { t in
                        t.kind != TreeSpecies.bush.rawValue && length(float2(t.position.x - p.x, t.position.z - p.z)) < CityModel.treeRadius(t) * 0.9 + 1.5
                    }
                }
                if underTree(r.position) || eyes.contains(where: underTree) { continue }
                let open = eyes.allSatisfy { e in
                    !map.world.overlaps(AABB(min: e - float3(0.4, 1.6, 0.4), max: e + float3(0.4, 0.3, 0.4))) && map.world.lineOfSight(e, float3(r.position.x, r.position.y + (RockSeat.models[city.propModels[Int(r.model)]]?.height ?? 2) * r.scale + 0.4, r.position.z))
                }
                guard open else { continue }
                for (k, e) in eyes.enumerated() { views.append(("rock_\(label)_\(ledge ? "ledge" : "boulder")_\(k)", e, target)) }
                return
            }
        }
        if map.id == .hillCountry {
            rocksNear("Hackberry Ranch", "ranch", ledge: false)
            rocksNear("Lime Kiln", "limekiln", ledge: false)
            rocksNear("Lime Kiln", "limekiln", ledge: true)
            rocksNear("Cut Rock Quarry", "quarry", ledge: true)
            for (name, label) in [("Hackberry Ranch", "ranch"), ("Lime Kiln", "limekiln_draw")] {
                if let p = map.royale?.pois.first(where: { $0.name == name })?.center {
                    views.append(("overview_\(label)", float3(p.x + 45, g(p.x + 45, p.z + 45) + 25, p.z + 45), float3(p.x, g(p.x, p.z), p.z)))
                }
            }
            // Far hills, 300-800 m off, from the ground and from a little above.
            if let c = map.royale?.pois.first(where: { $0.name == "Blue Hole" })?.center {
                for (k, target) in [float2(-455, -455), float2(450, -430), float2(-430, 330)].enumerated() {
                    views.append(("far_hills_\(k)", float3(c.x, g(c.x, c.z) + 1.8, c.z), float3(target.x, g(target.x, target.y) + 10, target.y)))
                    views.append(("far_hills_\(k)_raised", float3(c.x, g(c.x, c.z) + 45, c.z), float3(target.x, g(target.x, target.y), target.y)))
                }
            }
        } else {
            rocksNear("Mount Bonnell", "bonnell", ledge: true)
            rocksNear("Mount Bonnell", "bonnell", ledge: false)
            rocksNear("Barton Creek Greenbelt", "greenbelt", ledge: true)
            rocksNear("Barton Creek Greenbelt", "greenbelt", ledge: false)
            if let p = map.royale?.pois.first(where: { $0.name == "Mount Bonnell" })?.center {
                views.append(("far_hills_from_bonnell", float3(p.x + 9, g(p.x + 9, p.z + 7) + 1.8, p.z + 7), float3(p.x - 600, g(p.x - 600, p.z + 300), p.z + 300)))
                views.append(("far_bonnell_from_east", float3(p.x + 650, g(p.x + 650, p.z + 100) + 45, p.z + 100), float3(p.x, g(p.x, p.z) - 20, p.z)))
            }
        }
        for (name, eye, target) in views {
            let (yaw, pitch) = FrameBench.look(from: eye, at: target)
            frame.eye = eye
            frame.yaw = yaw
            frame.pitch = pitch
            FrameBench.settle(renderer, frame, width: 1600, height: 900)
            renderer.ui.begin(size: float2(1600, 900))
            if let cb = renderer.render(frame: frame, width: 1600, height: 900) {
                cb.commit()
                cb.waitUntilCompleted()
                renderer.savePNG(to: "\(directory)/\(name).png")
            }
            print("\(name): eye \(eye)")
        }
    }
}
