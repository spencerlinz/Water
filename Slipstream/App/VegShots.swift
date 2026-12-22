import Foundation
import simd

/// `--veg-shots <dir> [--map austin-compact]`: close looks at the vegetation, found in the city by what grows where: a
/// live oak in a yard and the view up into it, lawn at a sidewalk's edge (no grass on the paving), the cedar brakes on
/// the western hills, limestone on Mount Bonnell and in the greenbelt, cypress by the river, a street of trees, the
/// same tree walked away from through every level of detail (for popping), and the neighbourhoods from the air.
enum VegShots {
    static func run(directory: String) {
        guard let (renderer, map) = FrameBench.setUp(), let ws = renderer.worldStream else { return }
        let city = ws.city
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let g = { (x: Float, z: Float) -> Float in map.world.groundHeight(at: float3(x, 500, z)) }
        let frame = RenderFrame()
        frame.time = 3
        var views: [(String, float3, float3)] = []
        func kind(_ t: CityTree) -> TreeSpecies { TreeSpecies(rawValue: t.kind) ?? .liveOak }
        func ground(_ x: Float, _ z: Float) -> GroundType { city.groundType(x, z) }
        func openAround(_ p: float3, _ r: Float) -> Bool {
            for a in stride(from: Float(0), to: 6.28, by: 0.8) {
                let q = p + float3(cos(a) * r, 0, sin(a) * r)
                if map.world.overlaps(AABB(min: float3(q.x - 0.4, g(q.x, q.z) + 0.3, q.z - 0.4), max: float3(q.x + 0.4, g(q.x, q.z) + 3, q.z + 0.4))) { return false }
            }
            return true
        }
        // A live oak in a yard, from across the lawn, and from under it.
        if let t = city.trees.first(where: { kind($0) == .liveOak && ground($0.position.x, $0.position.z) == .grass && $0.scale > 0.72
                                             && abs($0.position.x) < 1500 && openAround($0.position, 16) }) {
            let p = t.position
            let eye = float3(p.x + 15, g(p.x + 15, p.z + 5) + 1.7, p.z + 5)
            views.append(("01_liveoak_yard", eye, p + float3(0, 4, 0)))
            let under = float3(p.x + 2.5, g(p.x + 2.5, p.z + 1) + 1.7, p.z + 1)
            views.append(("02_under_liveoak", under, p + float3(-3, 7, -2)))
        }
        // Lawn meeting a sidewalk or road: low, looking along the edge.
        let n = city.coverSize
        var lawnEdge: float3?
        for j in stride(from: n / 2, to: n - 4, by: 7) where lawnEdge == nil {
            for i in stride(from: n / 2, to: n - 4, by: 5) {
                let k = j * n + i
                guard city.cover[k] == GroundType.grass.rawValue, city.cover[k + 3] == GroundType.sidewalk.rawValue,
                      city.cover[k - 4] == GroundType.grass.rawValue, city.cover[k + n * 4] == GroundType.grass.rawValue else { continue }
                let x = city.coverOrigin.x + Float(i), z = city.coverOrigin.y + Float(j)
                if openAround(float3(x, g(x, z), z), 6) { lawnEdge = float3(x, g(x, z), z); break }
            }
        }
        if let p = lawnEdge {
            views.append(("03_lawn_sidewalk_edge", p + float3(-1, 1.7, 3), p + float3(4, 0, -6)))
            views.append(("04_lawn_low", p + float3(-2, 0.55, 0), p + float3(6, 0.3, -1)))
        }
        // The cedar brakes: forest ground in the west, among junipers.
        if let t = city.trees.first(where: { kind($0) == .juniper && ground($0.position.x, $0.position.z) == .forest && $0.position.x < -900
                                             && abs($0.position.z) < 900 }) {
            let p = t.position + float3(6, 0, 6)
            views.append(("05_cedar_brake", float3(p.x, g(p.x, p.z) + 1.7, p.z), float3(p.x - 40, g(p.x - 40, p.z - 30) + 3, p.z - 30)))
        }
        // Limestone ledges: one on Mount Bonnell, one in the greenbelt.
        let ledgeIndex = city.propModels.firstIndex(of: "ls_ledge_a").map { UInt16($0) }
        let ledgeNames = Set(["ls_ledge_a", "ls_ledge_b", "ls_ledge_c"].compactMap { city.propModels.firstIndex(of: $0).map { UInt16($0) } })
        _ = ledgeIndex
        let ledges = city.props.filter { ledgeNames.contains($0.model) }
        if let bonnell = map.royale?.pois.first(where: { $0.name == "Mount Bonnell" }),
           let l = ledges.min(by: { length($0.position - bonnell.center) < length($1.position - bonnell.center) }) {
            let out = float3(sin(l.yaw), 0, cos(l.yaw))
            let e = l.position + out * 14
            views.append(("06_bonnell_limestone", float3(e.x, g(e.x, e.z) + 1.7, e.z), l.position + float3(0, 1, 0)))
        }
        if let gb = map.royale?.pois.first(where: { $0.name == "Barton Creek Greenbelt" }),
           let l = ledges.min(by: { length($0.position - gb.center) < length($1.position - gb.center) }) {
            let out = float3(sin(l.yaw), 0, cos(l.yaw))
            let e = l.position + out * 22
            views.append(("07_greenbelt_limestone", float3(e.x, g(e.x, e.z) + 1.7, e.z), l.position + float3(0, 2, 0)))
        }
        // Cypress by the river.
        if let t = city.trees.first(where: { kind($0) == .cypress && abs($0.position.x) < 1200 && $0.scale > 0.8 }) {
            let p = t.position
            views.append(("08_riverside_cypress", float3(p.x + 30, g(p.x + 30, p.z + 10) + 1.7, p.z + 10), p + float3(0, 9, 0)))
        }
        // A street of trees, from a little above: every level of detail at once.
        if let t = city.trees.first(where: { (kind($0) == .pecan || kind($0) == .cedarElm) && ground($0.position.x, $0.position.z) == .grass
                                             && abs($0.position.x) < 800 && $0.position.z < -300 }) {
            let p = t.position
            views.append(("09_street_of_trees", float3(p.x + 12, g(p.x + 12, p.z + 12) + 9, p.z + 12), p + float3(-120, -8, -120)))
            // Walking away from one tree: each level, and each change between them.
            for d in [12, 30, 40, 42, 44, 46, 60, 120, 140, 145, 150, 155, 200] as [Float] {
                let e = p + normalize(float3(1, 0, 0.4)) * d
                views.append((String(format: "lod_%03.0fm", d), float3(e.x, g(e.x, e.z) + 10 + d * 0.05, e.z), p + float3(0, 6, 0)))
            }
        }
        // Each kind of tree by itself, one of each model it is drawn with: the most open of the first few hundred.
        for s in TreeSpecies.allCases where s != .bush {
            var seen = Set<String>()
            for t in city.trees where kind(t) == s && abs(t.position.x) < 1900 && abs(t.position.z) < 1900 && openAround(t.position, s.size.radius * t.scale + 7) {
                guard let m = TreeTrunks.model(t), seen.insert(m).inserted else { continue }
                let h = s.size.height * t.scale, p = t.position, d = h * 1.05 + 5
                let e = p + normalize(float3(0.8, 0, 0.6)) * d
                views.append(("sp_\(s.name)_\(seen.count)", float3(e.x, g(e.x, e.z) + 1.7, e.z), p + float3(0, h * 0.46, 0)))
                if seen.count == TreeTrunks.models[Int(s.rawValue)].count { break }
            }
        }
        // Trees in the pavement and in pots.
        for (name, mark) in [("street", CityBox.streetTree), ("pot", CityBox.potTree)] {
            for (k, b) in city.boxes.filter({ $0.tree == mark }).prefix(400).enumerated() where k % 133 == 0 {
                let c = float3(b.center.x, b.min.y, b.center.z), d: Float = mark == CityBox.streetTree ? 7 : 3
                views.append(("sp_\(name)_\(k)", c + float3(d * 0.7, 1.65, d * 0.7), c + float3(0, mark == CityBox.streetTree ? 2.6 : 1, 0)))
            }
        }
        views.append(("10_aerial_neighbourhood", float3(-420, 160, -620), float3(-200, 20, -380)))
        views.append(("11_aerial_hills", float3(-1200, 200, -500), float3(-1500, 60, -800)))
        if let only = CommandLine.arguments.firstIndex(of: "--only").map({ CommandLine.arguments[$0 + 1] }) { views.removeAll { !$0.0.contains(only) } }
        for (name, eye, target) in views {
            let (yaw, pitch) = FrameBench.look(from: eye, at: target)
            frame.eye = eye
            frame.yaw = yaw
            frame.pitch = pitch
            FrameBench.settle(renderer, frame, width: 1920, height: 1080)
            renderer.ui.begin(size: float2(1920, 1080))
            if let cb = renderer.render(frame: frame, width: 1920, height: 1080) {
                cb.commit()
                cb.waitUntilCompleted()
                renderer.savePNG(to: "\(directory)/\(name).png")
            }
            print("\(name): eye \(eye), \(ws.stats.drawCalls) draws, \(ws.stats.triangles / 1000)k triangles")
        }
    }
}
