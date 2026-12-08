import Foundation
import simd

/// `--float-test`: nothing of a building is left hanging in the air once what held it up has come down. Every thing
/// the city is made of (its boxes and beams, the props, the facades' pieces, trim, glass and weathering, the ziplines,
/// the landmarks' prisms) is taken as it is once parts are down, by the same rules the game uses to leave things out
/// (`GameCollapse.applyBuildingDown`, `CityMesh`, `FacadeStream`, `World.ziplineUp`); then whatever is left that
/// touches nothing standing on the ground, even through other things, is floating. Three ways of bringing the city
/// down are tried: none of it, every part of every building but its foundation, and a third of each building's parts
/// broken at random with all they held up. What floats then that didn't with the city whole is listed, by what it is.
enum FloatTest {
    struct Item {
        var box: AABB
        var kind: Kind
        var index: Int32
        /// `CityBox.part` and the like (rider bit and all), or 0.
        var part: UInt32
    }

    enum Kind: UInt8, CaseIterable {
        case box, beam, prop, piece, trim, pane, decal, zipline, landmark
        var name: String {
            switch self {
            case .box: return "box"
            case .beam: return "beam"
            case .prop: return "prop"
            case .piece: return "facade piece"
            case .trim: return "facade trim"
            case .pane: return "pane of glass"
            case .decal: return "weathering"
            case .zipline: return "zipline's top"
            case .landmark: return "landmark prism"
            }
        }
    }

    /// Two things this close touch.
    static let touch: Float = 0.1
    /// Something whose foot is this near the ground stands on it.
    static let onGround: Float = 0.4

    static func run(maps: [MapID] = [.austin, .hillCountry]) -> Bool {
        var failures = 0
        for id in maps {
            let t0 = Date()
            let map = GameMap(id: id)
            guard let city = map.city, let s = city.structure else {
                print("FAIL  \(id.rawValue) has a city made of parts")
                failures += 1
                continue
            }
            print(String(format: "%@ ready in %.1f s", id.rawValue, Date().timeIntervalSince(t0)))
            if !check(map, city, s) { failures += 1 }
        }
        print(failures == 0 ? "NOTHING LEFT FLOATING" : "\(failures) MAPS WITH THINGS LEFT FLOATING")
        return failures == 0
    }

    // MARK: what is there

    static func items(_ map: GameMap, _ city: CityModel) -> [Item] {
        var out: [Item] = []
        for (i, b) in city.boxes.enumerated() {
            out.append(Item(box: b.aabb, kind: .box, index: Int32(i), part: b.part))
        }
        for (i, bm) in city.beams.enumerated() {
            out.append(Item(box: AABB(min: simd_min(bm.a, bm.b) - bm.radius, max: simd_max(bm.a, bm.b) + bm.radius), kind: .beam, index: Int32(i), part: bm.part))
        }
        for i in city.props.indices {
            var box: AABB?
            if let u = city.uprightProp(i), let f = u.first {
                box = u.dropFirst().reduce(f.bounds) { AABB(min: simd_min($0.min, $1.bounds.min), max: simd_max($0.max, $1.bounds.max)) }
            } else if let d = city.drawnProp(i) {
                box = d.bounds
            }
            let p = city.props[i].position
            out.append(Item(box: box ?? AABB(min: p - float3(0.2, 0, 0.2), max: p + float3(0.2, 0.4, 0.2)), kind: .prop, index: Int32(i), part: 0))
        }
        if let set = city.facades {
            for (i, piece) in set.pieces.enumerated() {
                let box = FacadeShapes.placed(piece) ?? AABB(min: piece.origin - 0.05, max: piece.origin + 0.05)
                out.append(Item(box: box, kind: .piece, index: Int32(i), part: piece.part))
            }
            for (i, b) in set.boxes.enumerated() { out.append(Item(box: AABB(min: b.min, max: b.max), kind: .trim, index: Int32(i), part: b.part)) }
            for (i, p) in set.panes.enumerated() {
                let a = p.origin - p.face.right * (p.width * 0.5) - p.face.out * p.depth
                let c = p.origin + p.face.right * (p.width * 0.5) + float3(0, p.height, 0)
                out.append(Item(box: AABB(min: simd_min(a, c), max: simd_max(a, c)), kind: .pane, index: Int32(i), part: 0))
            }
            for (i, d) in set.decals.enumerated() {
                let a = d.origin, c = d.origin + d.face.right * d.width + float3(0, d.height, 0)
                out.append(Item(box: AABB(min: simd_min(a, c), max: simd_max(a, c)), kind: .decal, index: Int32(i), part: 0))
            }
        }
        for (i, z) in map.world.ziplines.enumerated() {
            let top = z.a.y >= z.b.y ? z.a : z.b
            out.append(Item(box: AABB(min: top - 0.1, max: top + 0.1), kind: .zipline, index: Int32(i), part: z.part))
        }
        for (i, p) in map.world.props.enumerated() { out.append(Item(box: p.box, kind: .landmark, index: Int32(i), part: 0)) }
        return out
    }

    /// What touches what (where one of the two isn't on the ground: two on the ground hold each other up already).
    static func contacts(_ items: [Item], grounded: [Bool]) -> [[Int32]] {
        let cell: Float = 4
        var grid: [SIMD2<Int32>: [Int32]] = [:]
        func cells(_ b: AABB) -> (ClosedRange<Int32>, ClosedRange<Int32>) {
            (Int32(((b.min.x - touch) / cell).rounded(.down))...Int32(((b.max.x + touch) / cell).rounded(.down)),
             Int32(((b.min.z - touch) / cell).rounded(.down))...Int32(((b.max.z + touch) / cell).rounded(.down)))
        }
        for (k, it) in items.enumerated() {
            let (xs, zs) = cells(it.box)
            // (A road or a yard a hundred metres across is on the ground; all that touches it is too.)
            if grounded[k] && xs.count * zs.count > 400 { continue }
            for z in zs { for x in xs { grid[SIMD2(x, z), default: []].append(Int32(k)) } }
        }
        var out = [[Int32]](repeating: [], count: items.count)
        let keys = Array(items.indices.filter { !grounded[$0] })
        var lists = [[Int32]](repeating: [], count: keys.count)
        lists.withUnsafeMutableBufferPointer { dst in
            DispatchQueue.concurrentPerform(iterations: (keys.count + 1023) / 1024) { c in
                for n in (c * 1024)..<Swift.min(keys.count, (c + 1) * 1024) {
                    let k = keys[n]
                    let a = items[k].box
                    let (xs, zs) = cells(a)
                    var seen = Set<Int32>()
                    for z in zs {
                        for x in xs {
                            for j in grid[SIMD2(x, z)] ?? [] where Int(j) != k && seen.insert(j).inserted {
                                let b = items[Int(j)].box
                                if a.min.x <= b.max.x + touch && b.min.x <= a.max.x + touch && a.min.y <= b.max.y + touch && b.min.y <= a.max.y + touch
                                    && a.min.z <= b.max.z + touch && b.min.z <= a.max.z + touch { dst[n].append(j) }
                            }
                        }
                    }
                }
            }
        }
        for (n, k) in keys.enumerated() {
            for j in lists[n] {
                out[k].append(j)
                if grounded[Int(j)] { out[Int(j)].append(Int32(k)) }
            }
        }
        return out
    }

    // MARK: what is gone

    /// Whether each thing is still there with `down` parts down, by the game's own rules.
    static func present(_ items: [Item], _ city: CityModel, _ s: CityStructure, down: PartBits) -> [Bool] {
        var goneProps = Set<Int32>()
        var goneShapes = Set<Int>()
        var zones: [AABB] = []
        for b in s.buildings.indices {
            for id in s.buildings[b].parts where down.contains(id) {
                for p in s.riderProps[id] ?? [] where Int(p) < city.props.count && !CarIndex.isCar(city.propModels[Int(city.props[Int(p)].model)]) { goneProps.insert(p) }
                if let z = s.dressingZone(id) { zones.append(z) }
                goneShapes.formUnion(s.riderShapes[id] ?? [])
            }
        }
        var zoneGrid: [SIMD2<Int32>: [Int32]] = [:]
        for (k, z) in zones.enumerated() {
            for gz in Int32((z.min.z / 8).rounded(.down))...Int32((z.max.z / 8).rounded(.down)) {
                for gx in Int32((z.min.x / 8).rounded(.down))...Int32((z.max.x / 8).rounded(.down)) { zoneGrid[SIMD2(gx, gz), default: []].append(Int32(k)) }
            }
        }
        func inZone(_ p: float3) -> Bool {
            (zoneGrid[SIMD2(Int32((p.x / 8).rounded(.down)), Int32((p.z / 8).rounded(.down)))] ?? []).contains { zones[Int($0)].contains(p) }
        }
        let set = city.facades
        return items.map { it in
            switch it.kind {
            case .box, .beam, .piece, .trim, .zipline: return !down.has(box: it.part)
            case .prop: return !goneProps.contains(it.index)
            case .pane:
                guard let p = set?.panes[Int(it.index)] else { return true }
                return !inZone(p.origin + float3(0, p.height * 0.5, 0))
            case .decal:
                guard let d = set?.decals[Int(it.index)] else { return true }
                return !inZone(d.origin + d.face.right * (d.width * 0.5) + float3(0, d.height * 0.5, 0))
            case .landmark: return !goneShapes.contains(Int(it.index))
            }
        }
    }

    /// Those there that nothing on the ground holds up, through what they touch.
    static func floating(_ items: [Item], _ there: [Bool], _ grounded: [Bool], _ touching: [[Int32]]) -> [Int] {
        var held = [Bool](repeating: false, count: items.count)
        var queue: [Int] = []
        for k in items.indices where there[k] && grounded[k] {
            held[k] = true
            queue.append(k)
        }
        var head = 0
        while head < queue.count {
            let k = queue[head]
            head += 1
            for j in touching[k] where there[Int(j)] && !held[Int(j)] {
                held[Int(j)] = true
                queue.append(Int(j))
            }
        }
        return items.indices.filter { there[$0] && !held[$0] }
    }

    // MARK: the check

    static func check(_ map: GameMap, _ city: CityModel, _ s: CityStructure) -> Bool {
        let t0 = Date()
        let items = items(map, city)
        let grounded = items.map { $0.box.min.y <= city.heightAt(($0.box.min.x + $0.box.max.x) * 0.5, ($0.box.min.z + $0.box.max.z) * 0.5) + onGround }
        let touching = contacts(items, grounded: grounded)
        var byKind = [Int](repeating: 0, count: Kind.allCases.count)
        for it in items { byKind[Int(it.kind.rawValue)] += 1 }
        print(String(format: "%d things (%@), what touches what in %.1f s", items.count,
                     Kind.allCases.map { "\(byKind[Int($0.rawValue)]) \($0.name)" }.joined(separator: ", "), Date().timeIntervalSince(t0)))
        let whole = Set(floating(items, present(items, city, s, down: PartBits()), grounded, touching))
        print("with the city whole, \(whole.count) things float already (left out below)")

        var all = PartBits()
        for b in s.buildings { for id in b.parts where id != b.foundation { all.insert(id) } }
        var rng = SplitMix(seed: 7)
        var some = PartBits()
        for (bi, b) in s.buildings.enumerated() where b.bounds.min.x <= b.bounds.max.x {
            var broken = Set<UInt32>()
            for id in b.parts where id != b.foundation && rng.next() % 3 == 0 { broken.insert(id) }
            guard !broken.isEmpty else { continue }
            for id in broken { some.insert(id) }
            for id in s.graph(Int32(bi)).unsupported(down: { broken.contains($0) }) { some.insert(id) }
        }
        var ok = true
        for (name, down) in [("every building down to its foundation", all), ("a third of each building's parts broken, and all they held up", some)] {
            let there = present(items, city, s, down: down)
            let left = floating(items, there, grounded, touching).filter { !whole.contains($0) }
            print("\(left.isEmpty ? "PASS" : "FAIL")  \(name): \(left.count) things left floating")
            if !left.isEmpty { ok = false }
            report(left, items, city, s)
        }
        return ok
    }

    /// What floats, by what it is, the most first, with where a few of them are.
    static func report(_ left: [Int], _ items: [Item], _ city: CityModel, _ s: CityStructure) {
        var groups: [String: [Int]] = [:]
        for k in left {
            let it = items[k]
            var what = it.kind.name
            switch it.kind {
            case .box:
                let b = city.boxes[Int(it.index)]
                what += " of \(b.mat) \(b.shape)" + (b.flags & CityBox.hidden != 0 ? " (not drawn)" : "")
            case .beam:
                let b = city.beams[Int(it.index)]
                what += " of \(b.mat)" + (b.walk.map { " (\($0))" } ?? "")
            case .prop: what += " " + city.propModels[Int(city.props[Int(it.index)].model)]
            case .piece: what += " \(city.facades!.pieces[Int(it.index)].module)"
            case .trim: what += " of \(city.facades!.boxes[Int(it.index)].mat)"
            default: break
            }
            if it.part != 0 {
                let p = s.info(PartID.id(it.part))
                what += PartID.isRider(it.part) ? ", riding on a \(p.kind.name)" : ", a \(p.kind.name)"
            } else {
                let c = (it.box.min + it.box.max) * 0.5
                what += s.building(at: c, margin: 2).map { s.buildings[Int($0)].tower ? ", on no part (by a tower)" : ", on no part (by a building)" } ?? ", on no part"
            }
            groups[what, default: []].append(k)
        }
        for (what, ks) in groups.sorted(by: { $0.value.count > $1.value.count }).prefix(40) {
            let at = ks.prefix(3).map { k -> String in
                let b = items[k].box
                let c = (b.min + b.max) * 0.5
                return String(format: "(%.1f, %.1f, %.1f) %.1fx%.1fx%.1f, %.1f m up", c.x, c.y, c.z, b.max.x - b.min.x, b.max.y - b.min.y, b.max.z - b.min.z,
                              b.min.y - city.heightAt(c.x, c.z))
            }.joined(separator: "; ")
            print("    \(ks.count) \(what): \(at)")
        }
    }

    /// The same numbers on every run.
    struct SplitMix {
        var state: UInt64
        init(seed: UInt64) { state = seed }
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }
}
