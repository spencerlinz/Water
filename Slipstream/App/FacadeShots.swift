import Foundation
import simd

/// `--facade-shots <dir> [--map austin-compact]`: the city's buildings from the street, close and from 100 m and more:
/// downtown towers, Sixth Street, a street of houses, East Side warehouses, a brick apartment block, an office block and
/// a stone building on the Capitol's grounds. The views are picked from the buildings as built (their doors, their
/// facades, their sections), the same on any version of the facades, so pictures before and after a change line up.
enum FacadeShots {
    static func run(directory: String) {
        guard let (renderer, map) = FrameBench.setUp() else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let world = map.world
        let ground = { (x: Float, z: Float) -> Float in world.groundHeight(at: float3(x, 600, z)) }
        // The terrain itself, under a tower's roof.
        let terrain = { (x: Float, z: Float) -> Float in map.terrain?.height(x, z) ?? 0 }
        let records = DecorPass.records
        var views: [(String, float3, float3)] = []

        /// A record's main door and the way out of it.
        func front(_ r: BuildingRecord) -> (float3, float3)? {
            guard let d = r.doors.first else { return nil }
            let s = r.spec
            let out: float3 = abs(d.z - s.z0) < 0.05 ? float3(0, 0, -1) : abs(d.z - s.z1) < 0.05 ? float3(0, 0, 1) : abs(d.x - s.x0) < 0.05 ? float3(-1, 0, 0) : float3(1, 0, 0)
            return (d, out)
        }
        /// An eye `dist` out from a building's door and `side` metres to its right, at standing height (or `up` above
        /// the ground), looking at its facade `lookUp` metres over the door.
        func facing(_ r: BuildingRecord, dist: Float, side: Float = 0, up: Float = 1.7, lookUp: Float = 3) -> (float3, float3)? {
            guard let (d, out) = front(r) else { return nil }
            let right = float3(out.z, 0, -out.x)
            var p = d + out * dist + right * side
            p.y = ground(p.x, p.z) + up
            return (p, d + float3(0, lookUp, 0))
        }
        /// A view from about `dist` metres off with a clear line of sight to the building's door, tried from several
        /// sides along the street.
        func far(_ r: BuildingRecord, dist: Float, up: Float) -> (float3, float3)? {
            guard let (d, out) = front(r) else { return nil }
            let right = float3(out.z, 0, -out.x)
            let target = float3(r.center.x, d.y + 4, r.center.y)
            for (o, s) in [(Float(0.35), Float(0.94)), (0.35, -0.94), (0.6, 0.8), (0.6, -0.8), (0.95, 0.3), (0.95, -0.3)] {
                var p = d + out * (dist * o) + right * (dist * s)
                p.y = ground(p.x, p.z) + up
                let to = target - p
                let len = length(to)
                if let hit = world.raycast(origin: p, dir: to / len, maxT: len), hit.t < len - 20 { continue }
                return (p, target)
            }
            return nil
        }
        func pick(_ name: String, _ test: (BuildingRecord) -> Bool) -> BuildingRecord? {
            let r = records.filter(test).sorted { $0.id < $1.id }
            if r.isEmpty { print("\(name): no building found") }
            return r.isEmpty ? nil : r[r.count / 3]
        }
        let sixth = DecorSections.find("Sixth Street") ?? 1, east = DecorSections.find("East Side") ?? 6
        let travis = DecorSections.find("Travis Heights") ?? 11, capitol = DecorSections.find("Capitol") ?? 2
        let downtown = DecorSections.find("Downtown") ?? 0

        if let r = pick("sixth street", { $0.section == sixth && $0.spec.facade == .shop && $0.spec.floors >= 3 }) {
            if let v = facing(r, dist: 13, side: 4, lookUp: 5) { views.append(("02_sixth_street_near", v.0, v.1)) }
            if let v = facing(r, dist: 9, side: -26, lookUp: 6) { views.append(("03_sixth_street_along", v.0, v.1)) }
            if let v = far(r, dist: 110, up: 6) { views.append(("04_sixth_street_110m", v.0, v.1)) }
        }
        if let r = pick("house street", { $0.section == travis && $0.spec.facade == .house && $0.spec.roof == .gable }) {
            if let v = facing(r, dist: 11, side: 3, lookUp: 2.2) { views.append(("05_house_near", v.0, v.1)) }
            if let v = far(r, dist: 100, up: 5) { views.append(("06_house_street_100m", v.0, v.1)) }
        }
        if let r = pick("east side warehouse", { $0.section == east && $0.spec.facade == .warehouse }) {
            if let v = facing(r, dist: 13, side: 5, lookUp: 3.5) { views.append(("07_warehouse_near", v.0, v.1)) }
            if let v = far(r, dist: 110, up: 6) { views.append(("08_warehouses_110m", v.0, v.1)) }
        }
        if let r = pick("brick apartments", { ($0.spec.wallMat == .brick || $0.spec.wallMat == .sootbrick) && $0.spec.facade == .apartment && $0.spec.floors >= 3 }) {
            if let v = facing(r, dist: 14, side: 6, lookUp: 6) { views.append(("09_brick_apartments_near", v.0, v.1)) }
            // From inside, on the first floor, looking out through a window.
            if let (d, out) = front(r), r.floors.count > 1 {
                let right = float3(out.z, 0, -out.x)
                let eye = d - out * 2.6 + right * r.spec.facade.style.sp + float3(0, r.floors[1].y - d.y + 1.6, 0)
                views.append(("14_inside_looking_out", eye, eye + out * 3 + right * 0.6 + float3(0, 0.1, 0)))
            }
        }
        if let r = pick("downtown offices", { $0.section == downtown && $0.spec.facade == .office }) {
            if let v = facing(r, dist: 12, side: -5, lookUp: 7) { views.append(("10_office_near", v.0, v.1)) }
        }
        if let r = pick("capitol stone", { $0.section == capitol && $0.spec.facade == .stone }) {
            if let v = facing(r, dist: 18, side: 4, lookUp: 5) { views.append(("11_stone_near", v.0, v.1)) }
        }
        // Downtown towers: from the foot of one looking up, and the skyline from 150 m off.
        views.append(("01_tower_foot", float3(-20, ground(-20, 112) + 1.7, 112), float3(-46, terrain(-46, 82) + 45, 82)))
        views.append(("12_towers_150m", float3(-10, ground(-10, 245) + 2, 245), float3(-46, terrain(-46, 82) + 60, 82)))
        views.append(("13_tower_glass_near", float3(100, ground(100, 58) + 1.7, 58), float3(122, terrain(122, 85) + 30, 85)))

        let frame = RenderFrame()
        frame.time = 3
        for (name, eye, target) in views.sorted(by: { $0.0 < $1.0 }) {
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
            let s = renderer.worldStream?.stats
            let f = renderer.worldStream?.facades?.stats
            print("\(name): eye \(eye) target \(target), \(s?.drawCalls ?? 0) draws, \((s?.triangles ?? 0) / 1000) k triangles; facades \(f?.drawCalls ?? 0) draws, \((f?.triangles ?? 0) / 1000) k triangles, \(f?.meshes ?? 0) meshes, \((f?.bytes ?? 0) >> 20) MB")
        }
    }
}
