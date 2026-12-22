import Foundation
import simd

/// The glass in the windows a city's walls really have (`FacadePlanner`): one to each window unit and shop front. Whole, it
/// is as solid to a body as the wall round it (`World.eachSolid`), while shots, sight and blasts go through it as they
/// always have; shot, it is gone for the rest of the match (`GameGlass.swift`). It is not in `World.solids`, so nothing
/// that asks what is drawn, what a mech meets or what holds a building up is any different for it.
///
/// Each window, and each outside door, is also a stretch of wall to PHASM (`MechPhasm.swift`), glass or no glass: it
/// climbs over them and never into them.
final class GlassField {
    struct Pane {
        let face: FacadeFace
        /// On the wall's outer face, the middle of the opening's foot.
        let origin: float3
        let width: Float
        let height: Float
        /// The part of the building it goes with, or 0.
        let part: UInt32
        var middle: float3 { origin + float3(0, height * 0.5, 0) - face.out * (CityBuilder.wall * 0.5) }
    }

    /// The windows, then the outside doors (`count` on), which are never glass: only PHASM's wall.
    let panes: [Pane]
    /// How many are windows.
    let count: Int
    /// What of the opening each fills, the wall's thickness through.
    let boxes: [AABB]
    /// The same, with the strips of wall under and over it that are too small for PHASM's grip (`Mech.phasmGrip`).
    let plates: [AABB]
    /// By the window's place in `FacadeSet.pieces`, or -1.
    private let ofPiece: [Int32]

    /// Per pane: 1 the glass is gone, 2 the wall is.
    private let state: UnsafeMutablePointer<UInt8>
    private static let broken: UInt8 = 1, fallen: UInt8 = 2

    private static let cell: Float = 4
    private var low = float2.zero
    private var across = 0, deep = 0
    private var starts: [Int32] = [0]
    private var cells: [Int32] = []

    private let lock = NSLock()
    private var changed: [Int32] = []
    private var seen = 0
    private var seenHoles = 0

    init?(_ city: CityModel, world: World) {
        guard let set = city.facades else { return nil }
        var list: [Pane] = []
        var at = [Int32](repeating: -1, count: set.pieces.count)
        for (i, p) in set.pieces.enumerated() where p.module.windowUnit != nil {
            guard let u = WindowKit.unit(p.module) else { continue }
            at[i] = Int32(list.count)
            list.append(Pane(face: p.face, origin: p.origin, width: u.size.x * abs(p.scale.x), height: u.size.y * abs(p.scale.y), part: p.part))
        }
        guard !list.isEmpty else { return nil }
        count = list.count
        ofPiece = at
        for d in city.doors?.doors ?? [] where !d.style.inner {
            list.append(Pane(face: d.face, origin: d.origin, width: 1.6, height: 2.2, part: d.part))
        }
        panes = list
        let boxes = list.map { p -> AABB in
            let r = p.face.right * (p.width * 0.5)
            let a = p.origin - r, b = p.origin + r - p.face.out * CityBuilder.wall + float3(0, p.height, 0)
            return AABB(min: simd_min(a, b), max: simd_max(a, b))
        }
        self.boxes = boxes
        plates = zip(list, boxes).map { GlassField.plate($0, $1, world) }
        state = .allocate(capacity: list.count)
        state.initialize(repeating: 0, count: list.count)
        index()
    }

    deinit { state.deallocate() }

    /// `box` with the strips of the same wall right over and under it.
    private static func plate(_ p: Pane, _ box: AABB, _ world: World) -> AABB {
        let through = p.face.out.x != 0 ? 0 : 2, along = 2 - through
        let front = p.face.out[through] > 0 ? box.max[through] : box.min[through]
        var out = box
        for _ in 0..<3 {
            var grew = false
            world.eachSolidIndex(x0: box.min.x, x1: box.max.x, z0: box.min.z, z1: box.max.z) { i in
                guard world.solidTags[i] == SolidTag.box else { return }
                let s = world.solids[i]
                guard abs((p.face.out[through] > 0 ? s.max[through] : s.min[through]) - front) < 0.03,
                      s.min[along] < box.min[along] + 0.05, s.max[along] > box.max[along] - 0.05 else { return }
                if s.max.y > out.max.y + 0.01, s.min.y < out.max.y + 0.4, s.min.y > box.min.y { out.max.y = s.max.y; grew = true }
                if s.min.y < out.min.y - 0.01, s.max.y > out.min.y - 0.1, s.max.y < box.max.y { out.min.y = s.min.y; grew = true }
            }
            if !grew { break }
        }
        return out
    }

    private func index() {
        var lo = float2(repeating: .greatestFiniteMagnitude), hi = -lo
        for b in boxes {
            lo = simd_min(lo, float2(b.min.x, b.min.z))
            hi = simd_max(hi, float2(b.max.x, b.max.z))
        }
        low = lo
        across = Int((hi.x - lo.x) / GlassField.cell) + 1
        deep = Int((hi.y - lo.y) / GlassField.cell) + 1
        var by = [[Int32]](repeating: [], count: across * deep)
        for (k, b) in boxes.enumerated() {
            for z in row(b.min.z)...row(b.max.z) { for x in column(b.min.x)...column(b.max.x) { by[z * across + x].append(Int32(k)) } }
        }
        starts.reserveCapacity(by.count + 1)
        for l in by {
            cells += l
            starts.append(Int32(cells.count))
        }
    }

    @inline(__always) private func column(_ x: Float) -> Int { Swift.max(0, Swift.min(across - 1, Int((x - low.x) / GlassField.cell))) }
    @inline(__always) private func row(_ z: Float) -> Int { Swift.max(0, Swift.min(deep - 1, Int((z - low.y) / GlassField.cell))) }

    /// Every pane that may touch a rectangle of the map; one lying across two squares may come up twice.
    @inline(__always) private func each(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float, _ body: (Int) -> Void) {
        let s = GlassField.cell
        guard x1 >= low.x, z1 >= low.y, x0 <= low.x + Float(across) * s, z0 <= low.y + Float(deep) * s else { return }
        for z in row(z0)...row(z1) {
            for x in column(x0)...column(x1) {
                let c = z * across + x
                for i in Int(starts[c])..<Int(starts[c + 1]) { body(Int(cells[i])) }
            }
        }
    }

    // MARK: asked of it

    /// Whether window `k`'s glass is in its frame.
    func whole(_ k: Int) -> Bool { k >= 0 && k < count && state[k] == 0 }

    /// Whether the glass of the window that is piece `i` of the facades has been broken.
    func broken(piece i: Int) -> Bool {
        let k = i < ofPiece.count ? Int(ofPiece[i]) : -1
        return k >= 0 && state[k] & GlassField.broken != 0
    }

    /// The glass that may be in the way over a rectangle of the map.
    @inline(__always) func eachWhole(x0: Float, x1: Float, z0: Float, z1: Float, _ body: (AABB) -> Void) {
        each(x0, x1, z0, z1) { k in if k < count && state[k] == 0 { body(boxes[k]) } }
    }

    /// The openings PHASM climbs over, over a rectangle of the map: where the wall still stands.
    @inline(__always) func eachPlate(x0: Float, x1: Float, z0: Float, z1: Float, _ body: (AABB) -> Void) {
        each(x0, x1, z0, z1) { k in if state[k] & GlassField.fallen == 0 { body(plates[k]) } }
    }

    /// The windows whole within a box, in order.
    func touching(_ b: AABB) -> [Int32] {
        var out: [Int32] = []
        each(b.min.x, b.max.x, b.min.z, b.max.z) { k in
            if k < count && state[k] == 0 && boxes[k].overlaps(b) && !out.contains(Int32(k)) { out.append(Int32(k)) }
        }
        return out.sorted()
    }

    /// A window already broken that is in this box.
    func opening(_ b: AABB) -> Int? {
        var found: Int?
        each(b.min.x, b.max.x, b.min.z, b.max.z) { k in
            if k < count && state[k] != 0 && boxes[k].overlaps(b) && k < found ?? Int.max { found = k }
        }
        return found
    }

    /// The windows whole that a ray goes through, in order.
    func crossed(_ o: float3, _ d: float3, _ maxT: Float) -> [Int32] {
        let e = o + d * maxT
        let inv = float3(1 / (abs(d.x) < 1e-7 ? 1e-7 : d.x), 1 / (abs(d.y) < 1e-7 ? 1e-7 : d.y), 1 / (abs(d.z) < 1e-7 ? 1e-7 : d.z))
        var out: [Int32] = []
        each(Swift.min(o.x, e.x), Swift.max(o.x, e.x), Swift.min(o.z, e.z), Swift.max(o.z, e.z)) { k in
            if k < count && state[k] == 0 && boxes[k].raycast(origin: o, invDir: inv, maxT: maxT) != nil && !out.contains(Int32(k)) { out.append(Int32(k)) }
        }
        return out.sorted()
    }

    // MARK: as it changes

    /// Takes out the glass of a window. False if it was gone already.
    func smash(_ k: Int32) -> Bool {
        guard whole(Int(k)) else { return false }
        state[Int(k)] |= GlassField.broken
        lock.lock()
        changed.append(k)
        lock.unlock()
        return true
    }

    /// The windows broken so far.
    var smashed: [UInt32] { (0..<count).filter { state[$0] & GlassField.broken != 0 }.map(UInt32.init) }

    /// A new match, or a new round: every pane in its frame.
    func mend() {
        lock.lock()
        for k in 0..<panes.count {
            if state[k] & GlassField.broken != 0 { changed.append(Int32(k)) }
            state[k] = 0
        }
        seen = -1
        lock.unlock()
    }

    /// Glass goes with the wall it is in: looked at again whenever anything has come down or been blown through.
    func settle(_ damage: CityDamage) {
        let r = damage.revision
        guard r != seen else { return }
        seen = r
        let now = damage.current
        if now.isEmpty && seenHoles == 0 {
            for k in 0..<panes.count { state[k] &= ~GlassField.fallen }
            return
        }
        seenHoles = now.shapes.count
        for k in 0..<panes.count {
            let p = panes[k]
            let gone = now.down.has(box: p.part) || (!now.shapes.isEmpty && now.cuts(p.middle))
            if gone { state[k] |= GlassField.fallen } else { state[k] &= ~GlassField.fallen }
        }
    }

    /// For the renderer: round every window that has changed since it last asked.
    func takeChanged() -> [AABB] {
        lock.lock()
        defer { lock.unlock() }
        guard !changed.isEmpty else { return [] }
        let out = changed.map { boxes[Int($0)] }
        changed.removeAll()
        return out
    }
}
