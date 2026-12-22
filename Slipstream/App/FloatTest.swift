import Foundation
import simd

/// `--float-test`: nothing of a building is left hanging in the air once what held it up has come down. Every thing
/// the city is made of (its boxes and beams, the props, the facades' pieces, trim, glass and weathering, the ziplines,
/// the landmarks' prisms; not a building's outside as seen from afar) is taken as it is once parts are down, by the same rules the game uses to leave things out
/// (`GameCollapse.applyBuildingDown`, `CityMesh`, `FacadeStream`, `World.ziplineUp`); then whatever is left that
/// touches nothing standing on the ground, even through other things, is floating. Loose things (boxes on no part of
/// their own, beams, props) go by their weight: one is held up only by what it stood on with the city whole, unless it
/// stood on nothing then (fixed to a wall, hung from a ceiling). Four ways of bringing the city down are tried: none of
/// it, every part of every building but its foundation, a third of each building's parts broken at random with all they
/// held up, and the ground floor's walls of every building three storeys or more broken, with all they held up. What
/// floats then that didn't with the city whole is listed, by what it is; and parts left standing in a building that
/// has otherwise come down.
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
        CityStructure.keepAttachReasons = true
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
        // (Not the outside of a building as seen from afar: it takes in all of the building and holds nothing up.)
        for (i, b) in city.boxes.enumerated() where b.flags & CityBox.shell == 0 {
            out.append(Item(box: b.aabb, kind: .box, index: Int32(i), part: b.part))
        }
        // A zipline is held by what its top end is fixed to, up to seven metres under it (a deck, a roof under a dome);
        // its cable by the same.
        func hung(_ z: Zipline) -> AABB {
            let top = z.a.y >= z.b.y ? z.a : z.b
            return AABB(min: top - float3(0.1, 7, 0.1), max: top + 0.1)
        }
        for (i, bm) in city.beams.enumerated() {
            var box = AABB(min: simd_min(bm.a, bm.b) - bm.radius, max: simd_max(bm.a, bm.b) + bm.radius)
            if bm.walk == .cable, let z = map.world.ziplines.first(where: { ($0.a == bm.a && $0.b == bm.b) || ($0.a == bm.b && $0.b == bm.a) }) { box = hung(z) }
            out.append(Item(box: box, kind: .beam, index: Int32(i), part: bm.part))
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
        for (i, z) in map.world.ziplines.enumerated() { out.append(Item(box: hung(z), kind: .zipline, index: Int32(i), part: z.part)) }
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
                for p in s.riderProps[id] ?? [] where Int(p) < city.props.count
                    && (!CarIndex.isCar(city.propModels[Int(city.props[Int(p)].model)]) || !s.info(id).kind.isWall) { goneProps.insert(p) }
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

    /// Those there that nothing on the ground holds up, through what they touch; a loose thing that stood on something
    /// (`rests`) only through what it stood on.
    static func floating(_ items: [Item], _ there: [Bool], _ grounded: [Bool], _ touching: [[Int32]], _ rests: [[Int32]]) -> [Int] {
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
            for j in touching[k] where there[Int(j)] && !held[Int(j)] && (rests[Int(j)].isEmpty || rests[Int(j)].contains(Int32(k))) {
                held[Int(j)] = true
                queue.append(Int(j))
            }
        }
        return items.indices.filter { there[$0] && !held[$0] }
    }

    /// What each loose thing stands on with the city whole: what it touches whose top its foot is on, across from it.
    static func rests(_ items: [Item], _ grounded: [Bool], _ touching: [[Int32]]) -> [[Int32]] {
        items.indices.map { k in
            let it = items[k]
            let loose = it.kind == .prop || it.kind == .beam || (it.kind == .box && (it.part == 0 || PartID.isRider(it.part)))
            guard loose, !grounded[k] else { return [] }
            let a = it.box
            return touching[k].filter { j in
                let b = items[Int(j)].box
                return abs(b.max.y - a.min.y) <= touch * 1.5 && a.min.x < b.max.x - 0.02 && b.min.x < a.max.x - 0.02
                    && a.min.z < b.max.z - 0.02 && b.min.z < a.max.z - 0.02
            }
        }
    }

    // MARK: the check

    static func check(_ map: GameMap, _ city: CityModel, _ s: CityStructure) -> Bool {
        let t0 = Date()
        let items = items(map, city)
        let grounded = items.map { $0.box.min.y <= city.heightAt(($0.box.min.x + $0.box.max.x) * 0.5, ($0.box.min.z + $0.box.max.z) * 0.5) + onGround }
        let touching = contacts(items, grounded: grounded)
        let rests = rests(items, grounded, touching)
        var byKind = [Int](repeating: 0, count: Kind.allCases.count)
        for it in items { byKind[Int(it.kind.rawValue)] += 1 }
        print(String(format: "%d things (%@), what touches what in %.1f s", items.count,
                     Kind.allCases.map { "\(byKind[Int($0.rawValue)]) \($0.name)" }.joined(separator: ", "), Date().timeIntervalSince(t0)))
        let whole = Set(floating(items, present(items, city, s, down: PartBits()), grounded, touching, rests))
        print("with the city whole, \(whole.count) things float already (left out below)")

        var all = PartBits()
        for b in s.buildings { for id in b.parts where id != b.foundation { all.insert(id) } }
        // The rooms' dressing (lamps, pictures, ducts: `InteriorDressing.swift`) and the doors aren't in the map: with every
        // building down there is none left.
        var ok = true
        let mesher = CityMesher(city: city)
        func dressing(_ down: PartBits) -> (Int, float3?) {
            var n = 0
            var first: float3?
            for c in city.chunks.indices {
                var m = CityMeshData()
                mesher.dressRooms(chunk: c, down: down, fallen: true, into: &m)
                n += m.vertices.count
                if first == nil, let v = m.vertices.first { first = float3(v.px, v.py, v.pz) }
            }
            return (n, first)
        }
        let (dressed, _) = dressing(PartBits()), (hanging, at) = dressing(all)
        print("\(hanging == 0 && dressed > 0 ? "PASS" : "FAIL")  the rooms' lamps, pictures and ducts come down with them: \(hanging) of \(dressed) corners left \(at.map { "\($0)" } ?? "")")
        if hanging != 0 || dressed == 0 { ok = false }
        if let doors = city.doors?.doors {
            let left = doors.filter { !all.contains($0.part) }
            print("\(left.isEmpty ? "PASS" : "FAIL")  the doors come down with their walls: \(left.count) of \(doors.count) left \(left.first.map { "\($0.style) \($0.origin)" } ?? "")")
            if !left.isEmpty { ok = false }
        }
        var rng = SplitMix(seed: 7)
        var some = PartBits()
        for (bi, b) in s.buildings.enumerated() where b.bounds.min.x <= b.bounds.max.x {
            var broken = Set<UInt32>()
            for id in b.parts where id != b.foundation && rng.next() % 3 == 0 { broken.insert(id) }
            guard !broken.isEmpty else { continue }
            for id in broken { some.insert(id) }
            for id in s.graph(Int32(bi)).unsupported(down: { broken.contains($0) }) { some.insert(id) }
        }
        // Rockets at its foot: the walls of the ground floor (a tower's sections at its foot) of every building three
        // storeys or more.
        var feet = PartBits()
        for (bi, b) in s.buildings.enumerated() where b.bounds.min.x <= b.bounds.max.x && (b.tower || b.storeys >= 3) {
            let broken = Set(b.parts.filter { id in
                let p = s.info(id)
                return id != b.foundation && p.storey == 0 && (p.kind.isWall || p.kind == .block)
            })
            guard !broken.isEmpty else { continue }
            for id in broken { feet.insert(id) }
            for id in s.graph(Int32(bi)).unsupported(down: { broken.contains($0) }) { feet.insert(id) }
        }
        for (name, down) in [("every building down to its foundation", all), ("a third of each building's parts broken, and all they held up", some),
                             ("the ground floor's walls of every building three storeys or more broken, and all they held up", feet)] {
            let there = present(items, city, s, down: down)
            let left = floating(items, there, grounded, touching, rests).filter { !whole.contains($0) }
            print("\(left.isEmpty ? "PASS" : "FAIL")  \(name): \(left.count) things left floating")
            if !left.isEmpty { ok = false }
            report(left, items, city, s, touching: touching, rests: rests, there: there, grounded: grounded, down: down)
            standing(down, s)
        }
        return ok
    }

    /// The parts left standing in buildings that have otherwise come down (three quarters of their parts or more), by
    /// what they are.
    static func standing(_ down: PartBits, _ s: CityStructure) {
        var kinds: [String: Int] = [:]
        var examples: [String] = []
        var buildings = 0
        for b in s.buildings where b.bounds.min.x <= b.bounds.max.x {
            let parts = b.parts.filter { $0 != b.foundation }
            let gone = parts.filter { down.contains($0) }.count
            guard !parts.isEmpty, gone < parts.count, gone * 4 >= parts.count * 3 else { continue }
            buildings += 1
            for id in parts where !down.contains(id) {
                let p = s.info(id)
                kinds[p.kind.name, default: 0] += 1
                if examples.count < 6 {
                    let r = s.bounds(id)
                    examples.append(String(format: "a %@ of storey %d at (%.0f, %.0f, %.0f), %d of the building's %d down", p.kind.name, Int(p.storey),
                                           (r.min.x + r.max.x) * 0.5, r.min.y, (r.min.z + r.max.z) * 0.5, gone, parts.count))
                }
            }
        }
        guard buildings > 0 else { return }
        print("    parts left standing in \(buildings) buildings otherwise down: " + kinds.sorted { $0.value > $1.value }.map { "\($0.value) \($0.key)" }.joined(separator: ", "))
        for e in examples { print("      " + e) }
    }

    /// What floats, by what it is, the most first, with where a few of them are.
    static func report(_ left: [Int], _ items: [Item], _ city: CityModel, _ s: CityStructure, touching: [[Int32]] = [], rests: [[Int32]] = [],
                       there: [Bool] = [], grounded: [Bool] = [], down: PartBits = PartBits()) {
        // How the game gave it what it goes with (`CityStructure.attachReasons`).
        func reason(_ it: Item) -> String? {
            let kind: Int64
            switch it.kind {
            case .box: kind = 0
            case .beam: kind = 1
            case .piece: kind = 2
            case .trim: kind = 3
            case .prop: kind = 4
            default: return nil
            }
            guard let r = s.attachReasons[kind << 32 | Int64(it.index)] else { return nil }
            let how = ["-", "own wall", "stood on a part", "stood on the ground", "hung on a part", "with what it stood on or hung from", "fallback", "with a fallback"]
            return "\(how[Int(r & 0xff) < how.count ? Int(r & 0xff) : 0]) (on \(r >> 8) loose)"
        }
        var groups: [String: [Int]] = [:]
        var propPart: [Int32: UInt32] = [:]
        if left.contains(where: { items[$0].kind == .prop }) { for (id, ps) in s.riderProps { for p in ps { propPart[p] = id } } }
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
            case .prop:
                what += " " + city.propModels[Int(city.props[Int(it.index)].model)]
                if let on = propPart[it.index] { what += ", riding on a \(s.info(on).kind.name)" }
            case .piece: what += " \(city.facades!.pieces[Int(it.index)].module)"
            case .trim: what += " of \(city.facades!.boxes[Int(it.index)].mat)"
            default: break
            }
            if it.part != 0 {
                let p = s.info(PartID.id(it.part))
                what += PartID.isRider(it.part) ? ", riding on a \(p.kind.name)" : ", a \(p.kind.name)"
            } else {
                let c = (it.box.min + it.box.max) * 0.5
                what += s.building(at: c, margin: 2).map { s.buildings[Int($0)].tower ? ", on no part (by a tower)" : ", on no part (by a building)" }
                    ?? [4, 6, 10, 20].first { s.building(at: c, margin: $0) != nil }.map { ", on no part (\(Int($0)) m from a building)" } ?? ", on no part"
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
            // What the first of them touches with the city whole, and whether that is still there.
            if let k = ks.first, k < touching.count {
                let what = touching[k].prefix(6).map { j -> String in
                    let o = items[Int(j)]
                    var t = o.kind.name
                    if o.kind == .box { t += " of \(city.boxes[Int(o.index)].mat)" + (city.boxes[Int(o.index)].flags & CityBox.shell != 0 ? " (shell)" : "") }
                    if o.part != 0 { t += (PartID.isRider(o.part) ? " riding on a " : " a ") + s.info(PartID.id(o.part)).kind.name + (down.has(box: o.part) ? " (down)" : "") }
                    if rests[k].contains(j) { t += ", stood on" }
                    if Int(j) < grounded.count && grounded[Int(j)] { t += ", on the ground" }
                    if Int(j) < there.count && !there[Int(j)] { t += ", gone" }
                    if s.upByBuilding(o.box, city: city) == false { t += ", on the ground by a building" }
                    if let r = reason(o) { t += ", attached \(r)" }
                    return t
                }
                // How far it is from the nearest building, across.
                let c = (items[k].box.min + items[k].box.max) * 0.5
                let far = s.buildings.filter { $0.bounds.min.x <= $0.bounds.max.x }.map { b in
                    simd_length(simd_max(simd_max(float2(b.x0 - c.x, b.z0 - c.z), float2(c.x - b.x1, c.z - b.z1)), .zero))
                }.min() ?? -1
                let up = s.upByBuilding(items[k].box, city: city).map { $0 ? "up" : "on the ground" } ?? "by no building"
                print(String(format: "      the first is %@, attached %@, %.1f m from the nearest building; it touches %d: ", up, reason(items[k]) ?? "never", far,
                             touching[k].count) + what.joined(separator: "; "))
            }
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
