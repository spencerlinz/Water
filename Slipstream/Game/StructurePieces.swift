import Foundation
import simd

// What stands out in the open on its own: a stack of crates, a jersey barrier, a low wall, a dumpster, a shipping
// container, a wagon on a siding, a bench, a trash can. Each is a building of its own (`StructureBuilding.piece`) with one
// part on the ground (`PartKind.piece`), so it takes blows and breaks as a building's parts do (`GameCollapse.swift`):
// gone from the collision, from what bullets meet and from what is drawn, the same on every Mac, in pieces where it stood.
//
// Worked out once the city is built (`StructureRecorder.addPieces`), from where things are and nothing else, so every Mac
// finds the same pieces. Each group of boxes that touch one another, out of any building and standing on the ground (or
// on what is under it out in the open), is one piece; what is on it or in it goes with it (a container's model, a rod
// across its doors, a sign on it). A small prop standing on its own outdoors is a piece by itself. Left whole: anything
// against a building, or up off the ground by one with nothing under it reaching the ground (an awning, a fire escape, a
// porch roof, a sign: those go with the building, `attachByContact`), a building's own boxes, paving and kerbs, poles
// that hold up wires, the map's fixtures (`CityBuilder.fixture`: a zipline's pole and steps, a jump tower), and what is
// mostly earth, rock or growing (a garden bed, a boulder, a hedge). Anything bigger than a wagon is left alone.

extension StructureRecorder {
    /// The most a piece reaches across, and up.
    static let pieceSpan: Float = 20
    static let pieceHeight: Float = 10
    /// Most a prop standing on its own may be, across and up, to be a piece.
    static let propPieceSize: Float = 3.2

    /// For `--pieces-test`: why each candidate box or prop was left whole, counted, and the props made pieces by model.
    static var keepPieceStats = false
    static var pieceStats: [String: Int] = [:]
    /// For `--pieces-test`: why each box with its middle in `traceRegion` was left out of a piece (or what it was held by).
    static var traceRegion: AABB?
    static var trace: [String] = []

    /// Makes the pieces (see above): their buildings and parts, each box's and beam's part set, and the props that go
    /// with each (`pieceRiders`) or are one (`pieceProps`, with their bounds). Once, before the structure is made.
    mutating func addPieces(_ city: CityModel) {
        let t0 = Date()
        var stats: [String: Int] = [:]
        func count(_ why: String, _ boxes: [Int] = []) {
            guard StructureRecorder.keepPieceStats else { return }
            stats[why, default: 0] += 1
            guard let region = StructureRecorder.traceRegion else { return }
            for i in boxes where region.contains(city.boxes[i].center, margin: 0) {
                let b = city.boxes[i]
                StructureRecorder.trace.append(String(format: "box %d (%.2f..%.2f, %.2f..%.2f, %.2f..%.2f, ground %.2f): %@", i, b.min.x, b.max.x, b.min.y, b.max.y,
                                                      b.min.z, b.max.z, city.heightAt(b.center.x, b.center.z), why))
            }
        }
        // The buildings by 16 m squares, and the fixtures left whole by 4 m ones.
        let cell: Float = 16
        func key16(_ x: Float, _ z: Float) -> SIMD2<Int32> { SIMD2(Int32((x / cell).rounded(.down)), Int32((z / cell).rounded(.down))) }
        var near: [SIMD2<Int32>: [Int]] = [:]
        for (i, b) in buildings.enumerated() {
            // (Twelve metres round each: what is by a building, `upByBuilding`.)
            let a = key16(b.x0 - 12, b.z0 - 12), c = key16(b.x1 + 12, b.z1 + 12)
            for z in a.y...c.y { for x in a.x...c.x { near[SIMD2(x, z), default: []].append(i) } }
        }
        let fine: Float = 4
        func key4(_ x: Float, _ z: Float) -> SIMD2<Int32> { SIMD2(Int32((x / fine).rounded(.down)), Int32((z / fine).rounded(.down))) }
        func cells4(_ r: AABB, grow: Float, _ body: (SIMD2<Int32>) -> Void) {
            let a = key4(r.min.x - grow, r.min.z - grow), c = key4(r.max.x + grow, r.max.z + grow)
            for z in a.y...c.y { for x in a.x...c.x { body(SIMD2(x, z)) } }
        }
        var keepGrid: [SIMD2<Int32>: [Int]] = [:]
        for (k, r) in keep.enumerated() { cells4(r, grow: 0) { keepGrid[$0, default: []].append(k) } }
        func kept(_ r: AABB) -> Bool {
            let c = (r.min + r.max) * 0.5
            for k in keepGrid[key4(c.x, c.z)] ?? [] where keep[k].overlaps(AABB(min: r.min + 0.01, max: r.max - 0.01)) { return true }
            return false
        }
        /// In a building (its footprint grown by `margin`, a bridge's not), or up off the ground hard by one, where it
        /// may well be fixed to it (an awning, a balcony, a fire escape, a sign: within 3.5 m of it, or 3 m of a bridge).
        func byBuilding(_ r: AABB, margin: Float) -> (inside: Bool, up: Bool) {
            let c = (r.min + r.max) * 0.5
            let ground = city.heightAt(c.x, c.z)
            var inside = false, up = false
            for i in near[key16(c.x, c.z)] ?? [] {
                let b = buildings[i]
                if b.bridge {
                    if c.x >= b.x0 - 3, c.x <= b.x1 + 3, c.z >= b.z0 - 3, c.z <= b.z1 + 3, r.min.y > ground + 0.4 { up = true }
                    continue
                }
                if r.max.x > b.x0 - margin, r.min.x < b.x1 + margin, r.max.z > b.z0 - margin, r.min.z < b.z1 + margin { inside = true }
                if r.max.x > b.x0 - 3.5, r.min.x < b.x1 + 3.5, r.max.z > b.z0 - 3.5, r.min.z < b.z1 + 3.5, r.min.y > Swift.min(b.base, ground) + 0.4 { up = true }
            }
            return (inside, up)
        }

        // The street lights: each is one by itself, whatever it stands by (`StreetLights.swift`).
        let foundLights = findLights(city) { byBuilding($0, margin: 0).inside }

        // The boxes that may be in a piece; and those left whole that are up off the ground, which a piece must not be
        // holding up (a pole on its base, a crate against a wall on top of others, a fixture's step).
        var cand: [Int] = []
        var attach: [Int] = []
        var held: [Int] = []
        // (Up off the ground by a building: in a piece only if the piece stands on the ground, a wagon on a siding by a
        // warehouse; otherwise it is hung from the building.)
        var upBy = Set<Int>()
        var walkCand: [Int] = []
        var poleCand: [Int] = []
        // (A floor or a post inside a piece goes with it: a container's floor, a scaffold's poles.)
        var inner: [Int] = []
        for i in city.boxes.indices {
            let b = city.boxes[i]
            guard b.part == 0 else { continue }
            let size = b.max - b.min
            guard size.x > 0.001, size.z > 0.001 else { continue }
            let c = b.center
            let ground = city.heightAt(c.x, c.z)
            let r = b.aabb
            let up = b.min.y > ground + 0.3
            if size.x > StructureRecorder.pieceSpan || size.z > StructureRecorder.pieceSpan || size.y > 12 {
                count("box: too big", [i])
                if up { held.append(i) }
                continue
            }
            let by = byBuilding(r, margin: 0.12)
            if by.inside || kept(r) {
                count(by.inside ? "box: in or against a building" : "box: a fixture", [i])
                if up { held.append(i) }
                continue
            }
            // Paint and posters, and the like: they go with what they are on, if that is a piece.
            // (Up off the ground, or standing up from it, it joins what it touches as a rod does: foliage in a planter
            // with flowers on it, a sign's face between its posts.)
            if b.walk != nil {
                if b.min.y > ground + 0.1 || b.max.y - ground >= 0.25 { walkCand.append(i) } else { attach.append(i) }
                continue
            }
            if b.max.y - ground < 0.25 && size.x * size.z > 2.5 {
                count("box: paving", [i])
                inner.append(i)
                continue
            }
            if size.y > 3.5 && Swift.max(size.x, size.z) < 0.5 {
                count("box: a pole", [i])
                // (Standing on the ground, it goes with what it holds up or is fixed to, if that is a piece: a sign's post.)
                if up { held.append(i) } else { poleCand.append(i) }
                continue
            }
            if by.up { upBy.insert(i) }
            cand.append(i)
        }

        // Rods and frames that join them (an umbrella's pole between its table and its canopy, a fence's rails between
        // its posts, a lamp's arm): they hold what they join together, so it goes as one.
        var beamCand: [Int] = []
        var upByBeam = Set<Int>()
        for (j, bm) in city.beams.enumerated() where bm.part == 0 && bm.walk != .cable {
            let r = AABB(min: simd_min(bm.a, bm.b) - bm.radius, max: simd_max(bm.a, bm.b) + bm.radius)
            let size = r.max - r.min
            guard size.x <= StructureRecorder.pieceSpan, size.z <= StructureRecorder.pieceSpan, size.y <= 12 else { continue }
            let by = byBuilding(r, margin: 0.12)
            guard !by.inside, !kept(r) else { continue }
            if by.up { upByBeam.insert(j) }
            beamCand.append(j)
        }
        let rodEnd = cand.count + beamCand.count, walkEnd = rodEnd + walkCand.count, nodes = walkEnd + poleCand.count
        func nodeBox(_ n: Int) -> AABB {
            if n < cand.count { return city.boxes[cand[n]].aabb }
            if n >= walkEnd { return city.boxes[poleCand[n - walkEnd]].aabb }
            if n >= rodEnd { return city.boxes[walkCand[n - rodEnd]].aabb }
            let bm = city.beams[beamCand[n - cand.count]]
            return AABB(min: simd_min(bm.a, bm.b) - bm.radius, max: simd_max(bm.a, bm.b) + bm.radius)
        }

        let tFound = Date()
        // Those that touch, together.
        var parent = Array(0..<nodes)
        func find(_ k: Int) -> Int {
            var k = k
            while parent[k] != k {
                parent[k] = parent[parent[k]]
                k = parent[k]
            }
            return k
        }
        // (As near as `--float-test` takes two things to touch: what touches is held up by what it touches.)
        let touch: Float = 0.1
        var grid: [SIMD2<Int32>: [Int32]] = [:]
        let boxOf = (0..<nodes).map(nodeBox)
        for k in 0..<nodes { cells4(boxOf[k], grow: touch) { grid[$0, default: []].append(Int32(k)) } }
        for k in 0..<nodes {
            let a = boxOf[k]
            cells4(a, grow: touch) { g in
                for j in grid[g] ?? [] where Int(j) > k {
                    let b = boxOf[Int(j)]
                    guard a.min.x <= b.max.x + touch, b.min.x <= a.max.x + touch, a.min.y <= b.max.y + touch, b.min.y <= a.max.y + touch,
                          a.min.z <= b.max.z + touch, b.min.z <= a.max.z + touch else { continue }
                    let ra = find(k), rb = find(Int(j))
                    if ra != rb { parent[Swift.max(ra, rb)] = Swift.min(ra, rb) }
                }
            }
        }
        var groups: [Int: [Int]] = [:]
        var groupBeams: [Int: [Int]] = [:]
        for k in cand.indices { groups[find(k), default: []].append(cand[k]) }
        // (Rods that join no box make no piece.)
        var groupWalk: [Int: [Int]] = [:]
        for n in cand.count..<rodEnd where groups[find(n)] != nil { groupBeams[find(n), default: []].append(beamCand[n - cand.count]) }
        for n in rodEnd..<walkEnd {
            if groups[find(n)] != nil { groupWalk[find(n), default: []].append(walkCand[n - rodEnd]) } else { attach.append(walkCand[n - rodEnd]) }
        }
        var groupPoles: [Int: [Int]] = [:]
        for n in walkEnd..<nodes {
            if groups[find(n)] != nil { groupPoles[find(n), default: []].append(poleCand[n - walkEnd]) } else { inner.append(poleCand[n - walkEnd]) }
        }
        func beamBox(_ j: Int) -> AABB {
            let bm = city.beams[j]
            return AABB(min: simd_min(bm.a, bm.b) - bm.radius, max: simd_max(bm.a, bm.b) + bm.radius)
        }

        // Each group small enough, holding up nothing left whole, and with no tree planted in it, a piece.
        var heldGrid: [SIMD2<Int32>: [Int32]] = [:]
        for i in held { cells4(city.boxes[i].aabb, grow: touch) { heldGrid[$0, default: []].append(Int32(i)) } }
        var treeGrid: [SIMD2<Int32>: [Int32]] = [:]
        for (i, t) in city.trees.enumerated() { treeGrid[key4(t.position.x, t.position.z), default: []].append(Int32(i)) }
        struct Piece {
            var boxes: [Int]
            var beams: [Int]
            var walk: [Int]
            var bounds: AABB
            var mat: CityMat
        }
        var pieces: [Piece] = []
        groups: for root in groups.keys.sorted() {
            let list = groups[root]!
            var r = city.boxes[list[0]].aabb
            var biggest: (v: Float, mat: CityMat) = (-1, .concrete)
            for i in list {
                let b = city.boxes[i]
                r.min = simd_min(r.min, b.min)
                r.max = simd_max(r.max, b.max)
                let s = b.max - b.min
                if s.x * s.y * s.z > biggest.v { biggest = (s.x * s.y * s.z, b.mat) }
            }
            let rodList = groupBeams[root] ?? []
            let walkList = groupWalk[root] ?? []
            let poleList = groupPoles[root] ?? []
            for q in rodList.map(beamBox) + (walkList + poleList).map({ city.boxes[$0].aabb }) {
                r.min = simd_min(r.min, q.min)
                r.max = simd_max(r.max, q.max)
            }
            let s = r.max - r.min
            if s.x > StructureRecorder.pieceSpan || s.z > StructureRecorder.pieceSpan || s.y > StructureRecorder.pieceHeight {
                count("group: too big", list)
                continue
            }
            if StructureRecorder.earthy(biggest.mat) {
                count("group: earth, rock or growing", list)
                continue
            }
            if (list.contains(where: { upBy.contains($0) }) || rodList.contains(where: { upByBeam.contains($0) })) && !list.contains(where: { i in
                let b = city.boxes[i]
                return b.min.y <= city.heightAt(b.center.x, b.center.z) + 0.3
            }) && !rodList.contains(where: { j in
                let q = beamBox(j)
                return q.min.y <= city.heightAt((q.min.x + q.max.x) * 0.5, (q.min.z + q.max.z) * 0.5) + 0.3
            }) {
                // (Up by a building with nothing of it on the ground: an awning, a sign, a balcony. Left whole, and it
                // goes with what it hangs from, `attachByContact`.)
                count("group: up by a building, off the ground", list)
                continue
            }
            for a in rodList.map(beamBox) + (list + walkList + poleList).map({ city.boxes[$0].aabb }) {
                var holds = false, heldBy = -1
                cells4(a, grow: touch) { g in
                    for j in heldGrid[g] ?? [] where !holds {
                        let b = city.boxes[Int(j)]
                        if a.min.x <= b.max.x + touch, b.min.x <= a.max.x + touch, a.min.y <= b.max.y + touch, b.min.y <= a.max.y + touch,
                           a.min.z <= b.max.z + touch, b.min.z <= a.max.z + touch {
                            holds = true
                            heldBy = Int(j)
                        }
                    }
                }
                if holds {
                    count("group: holds up something left whole", list)
                    count("(held: what it holds up)", [heldBy])
                    continue groups
                }
            }
            var planted = false
            cells4(r, grow: 0) { g in
                for t in treeGrid[g] ?? [] where !planted {
                    let q = city.trees[Int(t)].position
                    if q.x >= r.min.x, q.x <= r.max.x, q.z >= r.min.z, q.z <= r.max.z, q.y >= r.min.y - 0.1, q.y <= r.max.y + 0.1 { planted = true }
                }
            }
            if planted {
                count("group: a tree is planted in it", list)
                continue
            }
            pieces.append(Piece(boxes: list + poleList, beams: rodList, walk: walkList, bounds: r, mat: biggest.mat))
        }

        let tGrouped = Date()
        // A floor or a post that lies inside a piece, within its edges and no higher, is part of it.
        var innerGrid: [SIMD2<Int32>: [Int32]] = [:]
        for (k, p) in pieces.enumerated() { cells4(p.bounds, grow: 0.2) { innerGrid[$0, default: []].append(Int32(k)) } }
        var joined = 0
        for i in inner {
            let b = city.boxes[i]
            let c = b.center
            for k in innerGrid[key4(c.x, c.z)] ?? [] {
                let r = pieces[Int(k)].bounds
                guard b.min.x >= r.min.x - 0.2, b.max.x <= r.max.x + 0.2, b.min.z >= r.min.z - 0.2, b.max.z <= r.max.z + 0.2,
                      b.min.y >= r.min.y - 0.75, b.max.y <= r.max.y + 0.3 else { continue }
                pieces[Int(k)].boxes.append(i)
                pieces[Int(k)].bounds.min = simd_min(r.min, b.min)
                pieces[Int(k)].bounds.max = simd_max(r.max, b.max)
                joined += 1
                break
            }
        }
        if StructureRecorder.keepPieceStats { stats["box: a floor or post in a piece"] = joined }

        // What is on a piece or in it goes with it: by the middle of it.
        var pieceGrid: [SIMD2<Int32>: [Int32]] = [:]
        for (k, p) in pieces.enumerated() { cells4(p.bounds, grow: 0.3) { pieceGrid[$0, default: []].append(Int32(k)) } }
        func pieceAt(_ r: AABB) -> Int? {
            let c = (r.min + r.max) * 0.5
            var best: (k: Int, d: Float)?
            for k in pieceGrid[key4(c.x, c.z)] ?? [] {
                let b = pieces[Int(k)].bounds
                guard c.x >= b.min.x - 0.2, c.x <= b.max.x + 0.2, c.z >= b.min.z - 0.2, c.z <= b.max.z + 0.2,
                      r.min.y >= b.min.y - 0.3, r.min.y <= b.max.y + 0.3 else { continue }
                let d = length(c - simd_clamp(c, b.min, b.max))
                if best == nil || d < best!.d || (d == best!.d && Int(k) < best!.k) { best = (Int(k), d) }
            }
            return best?.k
        }

        let tProps = Date()
        // The props: on a piece, or a piece of their own.
        let names = Array(Set(city.props.map { city.propModels[Int($0.model)] })).sorted()
        DispatchQueue.concurrentPerform(iterations: names.count) { k in _ = CityModel.localShape(names[k]) }
        var riders: [Int: [Int32]] = [:]
        var alone: [(prop: Int32, bounds: AABB, mat: CityMat)] = []
        for i in city.props.indices {
            let p = city.props[i]
            guard p.flags & CityProp.interior == 0 else { continue }
            let name = city.propModels[Int(p.model)]
            if CarIndex.isCar(name) || name == "covered_car" { continue }
            guard let d = city.drawnProp(i) else { continue }
            let r = d.bounds
            if let k = pieceAt(r) {
                riders[k, default: []].append(Int32(i))
                continue
            }
            guard p.walk == nil, let mat = StructureRecorder.propPieceMat(name) else { count("prop: not a kind that breaks"); continue }
            let s = r.max - r.min
            guard s.x <= StructureRecorder.propPieceSize, s.z <= StructureRecorder.propPieceSize, s.y <= 3 else { count("prop: too big"); continue }
            let ground = city.heightAt((r.min.x + r.max.x) * 0.5, (r.min.z + r.max.z) * 0.5)
            guard r.min.y <= ground + 0.3 else { count("prop: up off the ground"); continue }
            let by = byBuilding(r, margin: 0.3)
            if by.inside || by.up { count("prop: in or by a building"); continue }
            if kept(r) { count("prop: a fixture"); continue }
            alone.append((Int32(i), r, mat))
            if StructureRecorder.keepPieceStats { stats["prop piece: " + name, default: 0] += 1 }
        }

        // Made: each a building of its foundation (the ground) and its one part.
        var pieceOf: [Int: UInt32] = [:]
        for (k, p) in pieces.enumerated() {
            let b = p.bounds
            let bi = beginBuilding(x0: b.min.x, x1: b.max.x, z0: b.min.z, z1: b.max.z, base: city.heightAt((b.min.x + b.max.x) * 0.5, (b.min.z + b.max.z) * 0.5),
                                   fh: Swift.max(1, b.max.y - b.min.y), storeys: 1, alongX: b.max.x - b.min.x >= b.max.z - b.min.z, wallMat: p.mat, piece: true)
            _ = add(PartInfo(building: bi, kind: .foundation, storey: 0, side: 255))
            let id = add(PartInfo(building: bi, kind: .piece, storey: 0, side: 255))
            for i in p.boxes { city.boxes[i].part = id }
            for j in p.beams { city.beams[j].part = id | PartID.rider }
            for i in p.walk { city.boxes[i].part = id | PartID.rider }
            if let list = riders[k] { pieceRiders[id] = list }
            endBuilding(roofTop: b.max.y)
            pieceOf[k] = id
        }
        var aloneIds: [UInt32] = []
        for q in alone {
            let b = q.bounds
            let bi = beginBuilding(x0: b.min.x, x1: b.max.x, z0: b.min.z, z1: b.max.z, base: city.heightAt((b.min.x + b.max.x) * 0.5, (b.min.z + b.max.z) * 0.5),
                                   fh: Swift.max(0.5, b.max.y - b.min.y), storeys: 1, alongX: b.max.x - b.min.x >= b.max.z - b.min.z, wallMat: q.mat, piece: true)
            _ = add(PartInfo(building: bi, kind: .foundation, storey: 0, side: 255))
            let id = add(PartInfo(building: bi, kind: .piece, storey: 0, side: 255))
            pieceRiders[id] = [q.prop]
            pieceProps[id] = (q.bounds, q.mat)
            aloneIds.append(id)
            endBuilding(roofTop: b.max.y)
        }
        addLights(city, foundLights)
        // Paint on a piece, and rods across one (a container's locking bars), go with it.
        var painted = 0, rods = 0
        for i in attach {
            let r = city.boxes[i].aabb
            if let k = pieceAt(r), let id = pieceOf[k] {
                city.boxes[i].part = id | PartID.rider
                painted += 1
            }
        }
        for i in city.beams.indices where city.beams[i].part == 0 && city.beams[i].walk != .cable {
            let bm = city.beams[i]
            let r = AABB(min: simd_min(bm.a, bm.b) - bm.radius, max: simd_max(bm.a, bm.b) + bm.radius)
            guard let k = pieceAt(r), let id = pieceOf[k] else { continue }
            let pb = pieces[k].bounds
            guard pb.contains(bm.a, margin: 0.15), pb.contains(bm.b, margin: 0.15) else { continue }
            city.beams[i].part = id | PartID.rider
            rods += 1
        }
        // (A prop that is a piece of its own is one too: a shelf laid across two crates goes with the one under it.)
        var allRiders = riders
        for (n, q) in alone.enumerated() { allRiders[pieces.count + n] = [q.prop] }
        let tChain = Date()
        // (And what hangs on a street light goes with that.)
        let lit = lights.indices.filter { lights[$0].building >= 0 }
        let chained = addLooseRiders(city, pieces: pieces.map(\.bounds) + alone.map(\.bounds) + lit.map { foundLights[$0].bounds },
                                     ids: pieces.indices.map { pieceOf[$0]! } + aloneIds + lit.map { lights[$0].part }, riders: allRiders)
        if StructureRecorder.keepPieceStats { stats["loose things resting on a piece, through others"] = chained }
        let ridden = riders.values.reduce(0) { $0 + $1.count }
        let tEnd = Date()
        print(String(format: "structure: %d pieces out in the open (%d boxes, %d props on them, %d painted, %d rods, %d resting on them) and %d props on their own, in %.2f s (found %.2f, grouped %.2f, made %.2f, props %.2f, resting %.2f)",
                     pieces.count, pieces.reduce(0) { $0 + $1.boxes.count }, ridden, painted, rods + pieces.reduce(0) { $0 + $1.beams.count }, chained, alone.count,
                     tEnd.timeIntervalSince(t0), tFound.timeIntervalSince(t0), tGrouped.timeIntervalSince(tFound), tProps.timeIntervalSince(tGrouped),
                     tChain.timeIntervalSince(tProps), tEnd.timeIntervalSince(tChain)))
        if StructureRecorder.keepPieceStats { StructureRecorder.pieceStats = stats }
        // How each kind of prop on them breaks, worked out ahead so the first to break doesn't wait on it.
        let breaking = Set((riders.values.joined() + alone.map(\.prop)).map { city.propModels[Int(city.props[Int($0)].model)] })
        DispatchQueue.global(qos: .utility).async { breaking.sorted().forEach(PropFracture.warm) }
    }

    /// The loose things (boxes and beams of no part) that rest on a piece only through other loose things, or hang only
    /// from it: they go with it. As `--float-test` has it, a loose thing is held up by what it stood on, or, standing on
    /// nothing, by whatever it touches; so one whose every support is the piece's, or goes with it, goes with it (a
    /// shrub's crown on its stem in a planter, the rails of a fence on its posts, an awning's ribs on its frame). One
    /// on the ground, or resting on anything else, stays. Returns how many.
    private func addLooseRiders(_ city: CityModel, pieces: [AABB], ids: [UInt32], riders: [Int: [Int32]]) -> Int {
        let touch: Float = 0.1, reach: Float = 5
        let cell: Float = 4
        func key(_ x: Float, _ z: Float) -> SIMD2<Int32> { SIMD2(Int32((x / cell).rounded(.down)), Int32((z / cell).rounded(.down))) }
        func cells(_ r: AABB, grow: Float, _ body: (SIMD2<Int32>) -> Void) {
            let a = key(r.min.x - grow, r.min.z - grow), c = key(r.max.x + grow, r.max.z + grow)
            guard (c.x - a.x + 1) * (c.y - a.y + 1) <= 400 else { return }
            for z in a.y...c.y { for x in a.x...c.x { body(SIMD2(x, z)) } }
        }
        // Round each piece, out to `reach`.
        var zoneBuild: [SIMD2<Int32>: [Int32]] = [:]
        for (k, r) in pieces.enumerated() { cells(r, grow: reach) { zoneBuild[$0, default: []].append(Int32(k)) } }
        let zone = zoneBuild
        func nearPiece(_ r: AABB, within e: Float) -> Bool {
            var hit = false
            cells(r, grow: 0) { g in
                for k in zone[g] ?? [] where !hit {
                    let p = pieces[Int(k)]
                    if r.min.x <= p.max.x + e, p.min.x <= r.max.x + e, r.min.z <= p.max.z + e, p.min.z <= r.max.z + e, r.min.y <= p.max.y + e, p.min.y <= r.max.y + e { hit = true }
                }
            }
            return hit
        }
        var pieceIndex: [UInt32: Int32] = [:]
        for (k, id) in ids.enumerated() { pieceIndex[id] = Int32(k) }
        // Everything round them: (bounds, kind 0 box / 1 beam / 2 prop, index, the piece it is of or -1, loose, on the ground).
        struct Thing {
            var box: AABB
            var kind: UInt8
            var index: Int32
            var owner: Int32
            var loose: Bool
            var grounded: Bool
        }
        var things: [Thing] = []
        func grounded(_ r: AABB) -> Bool { r.min.y <= city.heightAt((r.min.x + r.max.x) * 0.5, (r.min.z + r.max.z) * 0.5) + 0.4 }
        // (Which of the city's boxes are round a piece at all, across the cores: most aren't.)
        let boxes = city.boxes
        var round = [Bool](repeating: false, count: boxes.count)
        round.withUnsafeMutableBufferPointer { out in
            DispatchQueue.concurrentPerform(iterations: (boxes.count + 4095) / 4096) { c in
                for i in (c * 4096)..<Swift.min(boxes.count, (c + 1) * 4096) where boxes[i].flags & CityBox.shell == 0 {
                    out[i] = nearPiece(boxes[i].aabb, within: reach)
                }
            }
        }
        for (i, b) in boxes.enumerated() where round[i] {
            let r = b.aabb
            let id = b.part & ~PartID.rider
            let owner = b.part == 0 ? -1 : (pieceIndex[id] ?? -1)
            let loose = b.part == 0 && nearPiece(r, within: reach - 0.5)
            things.append(Thing(box: r, kind: 0, index: Int32(i), owner: owner, loose: loose, grounded: grounded(r)))
        }
        for (i, bm) in city.beams.enumerated() where bm.walk != .cable {
            let r = AABB(min: simd_min(bm.a, bm.b) - bm.radius, max: simd_max(bm.a, bm.b) + bm.radius)
            guard nearPiece(r, within: reach) else { continue }
            let owner = bm.part == 0 ? -1 : (pieceIndex[bm.part & ~PartID.rider] ?? -1)
            things.append(Thing(box: r, kind: 1, index: Int32(i), owner: owner, loose: bm.part == 0 && nearPiece(r, within: reach - 0.5), grounded: grounded(r)))
        }
        var riderOf: [Int32: Int32] = [:]
        for (k, list) in riders { for p in list { riderOf[p] = Int32(k) } }
        for i in city.props.indices {
            // (Its bounds as `--float-test` takes them.)
            var box: AABB?
            if let u = city.uprightProp(i), let f = u.first {
                box = u.dropFirst().reduce(f.bounds) { AABB(min: simd_min($0.min, $1.bounds.min), max: simd_max($0.max, $1.bounds.max)) }
            } else if let d = city.drawnProp(i) {
                box = d.bounds
            }
            guard let r = box, nearPiece(r, within: reach) else { continue }
            things.append(Thing(box: r, kind: 2, index: Int32(i), owner: riderOf[Int32(i)] ?? -1, loose: false, grounded: grounded(r)))
        }
        var grid: [SIMD2<Int32>: [Int32]] = [:]
        for (t, th) in things.enumerated() { cells(th.box, grow: touch) { grid[$0, default: []].append(Int32(t)) } }
        // Each loose thing up off the ground: what of what it touches it stands on; and the loose things touching each
        // thing.
        var rests: [Int32: [Int32]] = [:]
        var touchedBy: [Int32: [Int32]] = [:]
        for (t, th) in things.enumerated() where th.loose && !th.grounded && th.owner < 0 {
            let a = th.box
            var seen = Set<Int32>()
            var touching: [Int32] = [], under: [Int32] = []
            cells(a, grow: touch) { g in
                for j in grid[g] ?? [] where Int(j) != t && seen.insert(j).inserted {
                    let b = things[Int(j)].box
                    guard a.min.x <= b.max.x + touch, b.min.x <= a.max.x + touch, a.min.y <= b.max.y + touch, b.min.y <= a.max.y + touch,
                          a.min.z <= b.max.z + touch, b.min.z <= a.max.z + touch else { continue }
                    touching.append(j)
                    if abs(b.max.y - a.min.y) <= touch * 1.5, a.min.x < b.max.x - 0.02, b.min.x < a.max.x - 0.02, a.min.z < b.max.z - 0.02, b.min.z < a.max.z - 0.02 {
                        under.append(j)
                    }
                }
            }
            if !under.isEmpty { rests[Int32(t)] = under }
            for j in touching { touchedBy[j, default: []].append(Int32(t)) }
        }
        // As `--float-test` holds things up: one loose thing is held by another thing it touches if it stood on nothing,
        // or stood on that. First all that is held up with no piece (by the ground, a building, anything else); then,
        // of the rest, each goes with the piece it is held up by, through the others.
        enum Held { case open, fixed, piece(Int32) }
        var held = [Held](repeating: .open, count: things.count)
        var queue: [Int32] = []
        for (t, th) in things.enumerated() {
            if th.owner >= 0 { held[t] = .piece(th.owner) } else if !(th.loose && !th.grounded) {
                held[t] = .fixed
                queue.append(Int32(t))
            }
        }
        func spread(_ from: [Int32]) {
            var queue = from
            var head = 0
            while head < queue.count {
                let k = queue[head]
                head += 1
                for j in touchedBy[k] ?? [] {
                    guard case .open = held[Int(j)] else { continue }
                    if let r = rests[j], !r.contains(k) { continue }
                    held[Int(j)] = held[Int(k)]
                    queue.append(j)
                }
            }
        }
        spread(queue)
        spread(things.indices.filter { things[$0].owner >= 0 }.map { Int32($0) })
        var count = 0
        for t in things.indices {
            if case let .piece(k) = held[t], things[t].owner < 0 {
                things[t].owner = k
                count += 1
            }
        }
        for th in things where th.loose && th.owner >= 0 {
            let id = ids[Int(th.owner)] | PartID.rider
            if th.kind == 0 { city.boxes[Int(th.index)].part = id } else if th.kind == 1 { city.beams[Int(th.index)].part = id }
        }
        return count
    }

    /// Earth, rock and growing things, and the ground's own surfaces: a group mostly of these (a garden bed, a boulder, a
    /// hedge, a kerb's grass) doesn't break.
    static func earthy(_ m: CityMat) -> Bool {
        switch m {
        case .lawn, .dirt, .forest, .rock, .asphalt, .pavers, .flagstone, .turf, .drygrass, .caliche, .sidewalk, .road: return true
        default: return false
        }
    }

    /// What a prop standing on its own outdoors is made of, if it is a kind that breaks: crates, boxes, pallets, bins,
    /// drums, cans, cones, benches, chairs and tables, mailboxes, signs, tyres, bags. Not plants, rocks, cars, or a red
    /// barrel (which goes off, on the team maps).
    static func propPieceMat(_ name: String) -> CityMat? {
        let n = name.lowercased()
        for flora in ["bush", "shrub", "grass", "fern", "flower", "tree", "weed", "cactus", "yucca", "agave", "palm", "hedge", "ivy",
                      "reed", "lily", "moss", "leaf", "leaves", "vine", "rock", "boulder", "ledge", "stump", "log_"] where n.contains(flora) { return nil }
        if n.hasPrefix("ls_") || n.hasPrefix("fr_") || n == "barrel_01" { return nil }
        if n.contains("plant") && !n.contains("planter") { return nil }
        for wood in ["crate", "pallet", "wood", "plank", "lumber", "bench", "table", "chair", "stool", "cardboard", "box", "shelf", "cabinet", "door"]
            where n.contains(wood) { return .wood }
        for soft in ["bag", "tarp", "cushion", "mattress", "sofa", "couch"] where n.contains(soft) { return .linen }
        for stone in ["planter", "pot", "statue", "fountain", "urn", "brick", "block", "cinder"] where n.contains(stone) { return .concrete }
        return .metal
    }
}

extension AABB {
    @inline(__always) func contains(_ p: float3, margin m: Float) -> Bool {
        p.x >= min.x - m && p.x <= max.x + m && p.y >= min.y - m && p.y <= max.y + m && p.z >= min.z - m && p.z <= max.z + m
    }
}
