import Foundation
import simd

/// Austin's trees by species, and its limestone.
///
/// The trees are planted where they always were (`forests`, `riversideTrees`, the yards, streets and parks); this
/// decides what each one is, from where it stands, drawing nothing from the builder's random sequence, so the rest
/// of the city comes out exactly as before:
/// - by the river and the creek, bald cypress, with pecan, cedar elm and live oak;
/// - on the wild western hills (the "forest" ground: Mount Bonnell, West Lake Hills, the greenbelt), Ashe juniper
///   with live oak and some cedar elm: the cedar brakes of the Hill Country;
/// - everywhere else, in yards, parks and along streets, the City of Austin's tree inventory: live oak 11,800,
///   cedar elm 8,800, pecan 4,250, crepe myrtle 3,800, Ashe juniper 1,760; the small street trees are crepe myrtles,
///   and now and then a Mexican fan palm.
extension AustinGenerator {
    func assignSpecies() {
        let c = city!
        var counts = [Int](repeating: 0, count: TreeSpecies.allCases.count)
        for i in c.trees.indices {
            var t = c.trees[i]
            let old = t.kind
            let p = float2(t.position.x, t.position.z)
            let u = PlaceHash.unit(p.x, p.y, 1), v = PlaceHash.unit(p.x, p.y, 2)
            let river = AustinLand.distance(p, AustinLand.river).d - AustinLand.riverHalfWidth(p.y)
            let creek = AustinLand.distance(p, AustinLand.creek).d
            let waterside = river < 32 || creek < 30
            let wild = c.groundType(p.x, p.y) == .forest
            let s: TreeSpecies
            switch old {
            case 4:
                s = .bush
            case 2:
                s = .cypress
            case _ where waterside:
                s = TreeSpecies.pick(u, [(.cypress, 0.5), (.pecan, 0.2), (.cedarElm, 0.15), (.liveOak, 0.15)])
            case 1:
                s = wild ? .juniper : TreeSpecies.pick(u, [(.juniper, 0.5), (.liveOak, 0.5)])
            case 3:
                s = TreeSpecies.pick(u, [(.crepeMyrtle, 0.72), (.palm, 0.13), (.cedarElm, 0.15)])
            default:
                if wild {
                    s = TreeSpecies.pick(u, [(.liveOak, 0.62), (.cedarElm, 0.18), (.juniper, 0.2)])
                } else {
                    s = TreeSpecies.pick(u, [(.liveOak, 11800), (.cedarElm, 8800), (.pecan, 4250), (.crepeMyrtle, 2600),
                                             (.juniper, 1760), (.palm, 450)])
                }
            }
            // The same place in its size range as it had in the old kind's, in the new species' range.
            let oldRange: ClosedRange<Float> = old == 1 ? 0.45...1.0 : old == 3 ? 0.65...1.15 : old == 4 ? 0.5...1.2 : 0.6...1.0
            let f = simd_clamp((t.scale - oldRange.lowerBound) / (oldRange.upperBound - oldRange.lowerBound), 0, 1) * 0.7 + v * 0.3
            t.kind = s.rawValue
            t.scale = s.scales.lowerBound + (s.scales.upperBound - s.scales.lowerBound) * f
            // A cypress without room for its foot is a pecan: they grow by the same water.
            if s == .cypress, !b.roomForTree(p.x, p.y, kind: s, scale: t.scale) {
                let q = TreeSpecies.pecan
                t.kind = q.rawValue
                t.scale = q.scales.lowerBound + (q.scales.upperBound - q.scales.lowerBound) * f
            }
            // Its trunk's foot into the ground all round, for its new size.
            t.position.y = b.treeFoot(t.position.x, t.position.z, kind: t.kind, scale: t.scale)
            c.trees[i] = t
            counts[Int(t.kind)] += 1
        }
        print("\(plan.name): trees by species: " + TreeSpecies.allCases.map { "\($0.name) \(counts[Int($0.rawValue)])" }.joined(separator: ", "))
    }

    /// Limestone ledges where the hills are too steep for soil: down Mount Bonnell's flanks and the walls of the
    /// greenbelt's canyon, each turned to face downhill and sunk into the slope, with a solid core. They keep off
    /// anything built, the trees, the loot and the water.
    func limestone() {
        let c = city!
        var r = SplitMix(0x11E5)
        // Loot and trunks nearby, by 8 m square.
        var near = Set<Int64>()
        func key(_ x: Float, _ z: Float) -> Int64 { Int64((x / 8).rounded(.down)) << 32 | Int64(UInt32(bitPattern: Int32((z / 8).rounded(.down)))) }
        for l in b.loot { near.insert(key(l.position.x, l.position.z)) }
        for t in c.trees where t.kind != TreeSpecies.bush.rawValue { near.insert(key(t.position.x, t.position.z)) }
        func clear(_ x: Float, _ z: Float) -> Bool {
            for dz in [-5, 0, 5] as [Float] {
                for dx in [-5, 0, 5] as [Float] where near.contains(key(x + dx, z + dz)) { return false }
            }
            return true
        }
        var areas: [(center: float2, radius: Float)] = [(plan.bonnell, 280)]
        let s0 = plan.canyonFrom
        for i in s0..<(AustinLand.creek.count - 1) {
            let a = AustinLand.creek[i], bb = AustinLand.creek[i + 1]
            let n = Int(length(bb - a) / 60) + 1
            for k in 0...n { areas.append((a + (bb - a) * Float(k) / Float(n), 110)) }
        }
        let names = ["ls_ledge_a", "ls_ledge_b", "ls_ledge_c"]
        var placed = 0
        var taken = Set<Int64>()
        for area in areas {
            let step: Float = 7
            var z = area.center.y - area.radius
            while z < area.center.y + area.radius {
                var x = area.center.x - area.radius
                while x < area.center.x + area.radius {
                    let px = x + r.range(-2.5, 2.5), pz = z + r.range(-2.5, 2.5)
                    let roll = r.float(), pick = r.int(names.count), sc = r.range(1.0, 1.9)
                    x += step
                    guard length(float2(px, pz) - area.center) < area.radius, plan.within(float2(px, pz), 30), roll < 0.4 else { continue }
                    let n = terrain.normal(px, pz)
                    guard n.y > 0.5, n.y < 0.84 else { continue }
                    guard b.occupancy(px, pz) == 0, g(px, pz) > c.waterLevel + 2.5, clear(px, pz) else { continue }
                    let k = key(px * 0.5, pz * 0.5)
                    guard !taken.contains(k) else { continue }
                    taken.insert(k)
                    let yaw = atan2(n.x, n.z)
                    guard b.rockFits(names[pick], px, pz, yaw: yaw, scale: sc) else { continue }
                    b.prop(names[pick], px, pz, y: g(px, pz) - 0.7 * sc, yaw: yaw, scale: sc, solidSize: float3(2.6, 1.9, 2.6))
                    placed += 1
                }
                z += step
            }
        }
        print("\(plan.name): \(placed) limestone ledges")
    }
}
