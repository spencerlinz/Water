import Foundation
import simd

/// How much of a chunk is drawn.
enum CityLOD: Int {
    /// Everything: insides, furniture, window holes. Trees are drawn as their models by `WorldStream`, not here.
    case full = 0
    /// The outsides of buildings with their windows drawn on, things on roofs, and trees as simple shapes.
    case shell = 1
    /// Only the big shapes, for far off.
    case far = 2
}

/// Geometry for one chunk at one level of detail, on the CPU.
struct CityMeshData {
    var vertices: [CityVertex] = []
    var indices: [UInt32] = []
    /// Indices before this are buildings; from here on, the simple trees (left out when the real trees are drawn), or
    /// close up the dressing of rooms (lamps, pipes, pictures: left out of shadows, and from `WorldStream.dressRange` on).
    var treeStart = 0
    /// The towers' faces (`TowerLook`), kept apart as they come and then put together, just before the trees, so that they
    /// can be drawn by their own pipeline: where they are in `indices`.
    var towers: [UInt32] = []
    var towerRanges: [Range<Int>] = []
}

extension CityModel {
    /// The ground's height anywhere, from the render heights (the same values the collision has).
    func heightAt(_ x: Float, _ z: Float) -> Float {
        let fx = simd_clamp((x - heightOrigin.x) / heightCell, 0, Float(heightSize - 1) - 0.001)
        let fz = simd_clamp((z - heightOrigin.y) / heightCell, 0, Float(heightSize - 1) - 0.001)
        let ix = Int(fx), iz = Int(fz)
        let tx = fx - Float(ix), tz = fz - Float(iz)
        let i = iz * heightSize + ix
        let a = heights[i], b = heights[i + 1], c = heights[i + heightSize], d = heights[i + heightSize + 1]
        return (a + (b - a) * tx) * (1 - tz) + (c + (d - c) * tx) * tz
    }
}

/// Turns a chunk of the city into triangles.
struct CityMesher {
    let city: CityModel
    /// How each tower is faced, by its building.
    let looks: [Int32: TowerLook]
    /// Says which faces are buildings' outer walls and roofs, for their materials (`WallSurfaces.swift`).
    let walls: WallMarks
    init(city: CityModel) {
        self.city = city
        looks = TowerLook.all(city)
        walls = WallMarks(city)
    }
    /// Whether chunks carry their trees as simple shapes (only when the vegetation's models are missing).
    static var simpleTrees = true

    func build(chunk: Int, lod: CityLOD) -> CityMeshData {
        var m = CityMeshData()
        let c = city.chunks[chunk]
        m.vertices.reserveCapacity(c.boxes.count * (lod == .full ? 24 : 12))
        // Parts of buildings that have come down are left out (`GameCollapse.swift`). A building with any part down is
        // drawn from further off as what of its outside still stands, not as the one box with its windows drawn on.
        let damage = city.damage?.current
        let down = damage?.down ?? PartBits()
        let fallen = damage?.fallen ?? [:]
        let structure = city.structure
        // The street lights bend and lie down where they stand, in the shaders (`StreetLights.swift`): each vertex of one
        // says which of the chunk's it is. (Far off, one that is down is left out like anything else.)
        var lights: [UInt32: UInt32] = [:]
        if lod != .far, let f = structure?.lights {
            for (n, k) in f.inChunk(chunk).enumerated() { lights[f.all[Int(k)].part] = UInt32(n + 1) }
        }
        func ruined(_ part: UInt32) -> Bool {
            guard !fallen.isEmpty, part != 0, let s = structure else { return false }
            let id = PartID.id(part)
            return Int(id) <= s.count && fallen[s.building(of: id)] != nil
        }
        for i in c.boxes {
            let b = city.boxes[i]
            let light = lights.isEmpty || b.part == 0 ? nil : lights[PartID.id(b.part)]
            if b.flags & CityBox.hidden != 0 || (down.has(box: b.part) && light == nil) { continue }
            if b.tree != 0 && !CityMesher.simpleTrees { continue }
            switch lod {
            case .full:
                // (What a modelled thing stands for, a crate or a wreck, is drawn as that: `DecorDress.swift`.)
                if b.dress != 0 { continue }
                if b.flags & CityBox.shell != 0 {
                    if !ruined(b.part) { walls.sign(b, in: &m, lod: lod) }
                    continue
                }
            case .shell, .far:
                if b.flags & CityBox.shell != 0 && ruined(b.part) { continue }
                let standing = b.flags & CityBox.detail != 0 && b.flags & CityBox.interior == 0 && !PartID.isRider(b.part) && ruined(b.part)
                if standing { break }
                if lod == .shell {
                    if b.flags & CityBox.detail != 0 { continue }
                } else {
                    if b.flags & (CityBox.detail | CityBox.small) != 0 { continue }
                    let s = b.max - b.min
                    if Swift.max(s.x, s.y, s.z) < 2.5 { continue }
                }
            }
            if let light, let l = structure?.lights.light(ofPart: PartID.id(b.part)).map({ structure!.lights.all[Int($0)] }) {
                emitLight(b, l, light, into: &m, lod: lod)
            } else if b.mat == .rock && (b.shape == .dome || b.shape == .pyramid) {
                emitRock(b, into: &m, lod: lod)
            } else if lod == .full, !InteriorField.off, b.flags & CityBox.interior != 0, let kind = city.interiors?.blocks[Interiors.key(b.min)] {
                // A plain block of furniture, as something that suits the room (`InteriorDressing.swift`).
                var d = InteriorDressing(x0: 0, z0: 0, x1: 0, z1: 0)
                swap(&d.m, &m)
                d.furniture(b.min, b.max, metal: b.mat == .metal, kind)
                swap(&d.m, &m)
            } else {
                let first = m.vertices.count
                emit(b, into: &m, lod: lod)
                // (In this order: the first clears what the second writes.)
                walls.mark(b, from: first, in: &m, lod: lod)
                if lod == .full, !InteriorField.off, b.flags & CityBox.interior != 0, b.facade == 0 { stampThing(b, from: first, &m) }
            }
        }
        if lod != .far {
            for i in c.beams {
                let bm = city.beams[i]
                let light = lights.isEmpty || bm.part == 0 ? nil : lights[PartID.id(bm.part)]
                if down.has(box: bm.part) && light == nil { continue }
                if lod == .full && bm.dress != 0 { continue }
                let first = m.vertices.count
                emitBeam(bm, into: &m)
                if let light { for k in first..<m.vertices.count { m.vertices[k].info |= light << 24 } }
            }
        }
        if !m.towers.isEmpty {
            m.towerRanges = [m.indices.count..<(m.indices.count + m.towers.count)]
            m.indices += m.towers
            m.towers = []
        }
        m.treeStart = m.indices.count
        if lod == .full { dressRooms(chunk: chunk, down: down, fallen: !fallen.isEmpty, into: &m) }
        if lod != .full && CityMesher.simpleTrees {
            for i in c.trees {
                let t = city.trees[i]
                if lod == .far && t.kind == 4 { continue }
                emitTree(t, into: &m, lod: lod)
            }
        }
        return m
    }

    // MARK: primitives

    @inline(__always) func info(_ mat: CityMat, _ tint: UInt8, _ facade: UInt8 = 0) -> UInt32 {
        UInt32(mat.rawValue) | UInt32(tint) << 8 | UInt32(facade) << 16
    }

    @inline(__always) func v(_ p: float3, _ n: float3, _ uv: float2, ao: Float, info: UInt32, fw: Float = 0, fh: Float = 0) -> CityVertex {
        CityVertex(px: p.x, py: p.y, pz: p.z, nx: n.x, ny: n.y, nz: n.z, u: uv.x, v: uv.y, ao: ao, info: info, fw: fw, fh: fh)
    }

    func quad(_ m: inout CityMeshData, _ a: CityVertex, _ b: CityVertex, _ c: CityVertex, _ d: CityVertex) {
        let base = UInt32(m.vertices.count)
        m.vertices.append(contentsOf: [a, b, c, d])
        if a.fh >= TowerLook.mark { m.towers.append(contentsOf: [base, base + 1, base + 2, base, base + 2, base + 3]); return }
        m.indices.append(contentsOf: [base, base + 1, base + 2, base, base + 2, base + 3])
    }

    private func tri(_ m: inout CityMeshData, _ a: CityVertex, _ b: CityVertex, _ c: CityVertex) {
        let base = UInt32(m.vertices.count)
        m.vertices.append(contentsOf: [a, b, c])
        if a.fh >= TowerLook.mark { m.towers.append(contentsOf: [base, base + 1, base + 2]); return }
        m.indices.append(contentsOf: [base, base + 1, base + 2])
    }

    /// A planar polygon's normal from its first three corners (counter-clockwise seen from outside).
    @inline(__always) private func normal(_ a: float3, _ b: float3, _ c: float3) -> float3 { normalize(cross(b - a, c - a)) }

    /// The tower a box is of (a section of it, or what stands on its roof), and how that is faced.
    private func tower(of b: CityBox) -> (StructureBuilding, TowerLook)? {
        guard b.part != 0, !looks.isEmpty, let s = city.structure, Int(PartID.id(b.part)) <= s.count else { return nil }
        let bi = s.building(of: PartID.id(b.part))
        guard s.buildings[Int(bi)].tower else { return nil }
        return looks[bi].map { (s.buildings[Int(bi)], $0) }
    }

    func emit(_ box: CityBox, into m: inout CityMeshData, lod: CityLOD) {
        var b = box
        let tower = tower(of: b)
        if let t = tower {
            // Its walls are of what its facade is, not of what the map says; what stands on its roof is drawn on its own.
            if b.facade & 15 != 0 { (b.mat, b.tint) = (t.1.mat, t.1.tint) } else if roofPiece(b, t.0, t.1, into: &m, lod: lod) { return }
            if frameIsLobby(b, t.0) { canopies(b, t.0, t.1, into: &m) }
        }
        let mn = b.min, mx = b.max
        let interior = b.flags & CityBox.interior != 0
        let groundY = city.heightAt((mn.x + mx.x) * 0.5, (mn.z + mx.z) * 0.5)
        let onGround = mn.y < groundY + 0.8
        let aoTop: Float = interior ? 0.42 : 1
        let aoBottom: Float = interior ? 0.3 : (onGround ? 0.62 : 0.85)
        let fac = b.facade
        let infoAll = info(b.mat, b.tint, fac)
        let H = b.facadeTop > 0 ? b.facadeTop : mx.y - mn.y
        // A tower's section: the face it was cut from, which its windows are drawn against (`CityStructure.frame`).
        let frame = fac & 15 != 0 && b.part != 0 && !PartID.isRider(b.part) ? city.structure?.frame(of: PartID.id(b.part)) : nil
        /// The tower's facade over a slope of width `w` and length `l`: a crown (`TowerLook.crown`).
        func crown(_ w: Float, _ l: Float) -> (Float, Float) { tower.map { $0.1.coded(halfWidth: w * 0.5, height: l, flags: TowerLook.crown) } ?? (0, 0) }

        switch b.shape {
        case .box:
            let skipTop = b.flags & CityBox.noTop != 0
            let skipBottom = b.flags & CityBox.noBottom != 0 || (onGround && mn.y < groundY - 0.05)
            // (A tower's own sections: gravel on what they show of their tops, bare concrete under them.)
            let own = tower != nil && fac & 15 != 0
            if !skipTop {
                let n = float3(0, 1, 0), infoAll = own ? info(.asphalt, CityTint.darkConcrete) : infoAll
                quad(&m, v(float3(mn.x, mx.y, mx.z), n, float2(mn.x, mx.z), ao: aoTop, info: infoAll),
                     v(float3(mx.x, mx.y, mx.z), n, float2(mx.x, mx.z), ao: aoTop, info: infoAll),
                     v(float3(mx.x, mx.y, mn.z), n, float2(mx.x, mn.z), ao: aoTop, info: infoAll),
                     v(float3(mn.x, mx.y, mn.z), n, float2(mn.x, mn.z), ao: aoTop, info: infoAll))
            }
            if !skipBottom {
                let n = float3(0, -1, 0), infoAll = own ? info(.concrete, CityTint.lightConcrete) : infoAll
                quad(&m, v(float3(mn.x, mn.y, mn.z), n, float2(mn.x, mn.z), ao: aoBottom, info: infoAll),
                     v(float3(mx.x, mn.y, mn.z), n, float2(mx.x, mn.z), ao: aoBottom, info: infoAll),
                     v(float3(mx.x, mn.y, mx.z), n, float2(mx.x, mx.z), ao: aoBottom, info: infoAll),
                     v(float3(mn.x, mn.y, mx.z), n, float2(mn.x, mx.z), ao: aoBottom, info: infoAll))
            }
            sides(b, &m, heights: (mx.y, mx.y, mx.y, mx.y), aoTop: aoTop, aoBottom: aoBottom, info: infoAll, facadeHeight: H, frame: frame, tower: tower)
        case .wedgePX, .wedgeNX, .wedgePZ, .wedgeNZ:
            // Heights at the corners (x0z0, x1z0, x1z1, x0z1).
            let low = mn.y + (mx.y - mn.y) * 0.12
            let hs: (Float, Float, Float, Float)
            switch b.shape {
            case .wedgePX: hs = (low, mx.y, mx.y, low)
            case .wedgeNX: hs = (mx.y, low, low, mx.y)
            case .wedgePZ: hs = (low, low, mx.y, mx.y)
            default: hs = (mx.y, mx.y, low, low)
            }
            let p0 = float3(mn.x, hs.0, mn.z), p1 = float3(mx.x, hs.1, mn.z), p2 = float3(mx.x, hs.2, mx.z), p3 = float3(mn.x, hs.3, mx.z)
            let n = normal(p3, p2, p1)
            if tower != nil && frame != nil {
                // Its glass carried on over the slope: metres across it and up it from its foot.
                let right = normalize(cross(float3(0, 1, 0), n)), up = cross(n, right)
                let ps = [p3, p2, p1, p0]
                let c = (p0 + p1 + p2 + p3) * 0.25
                let foot = ps.map { dot($0 - c, up) }.min()!, head = ps.map { dot($0 - c, up) }.max()!, half = ps.map { dot($0 - c, right) }.max()!
                let (fw, fh) = crown(half * 2, head - foot)
                let q = ps.map { v($0, n, float2(dot($0 - c, right), dot($0 - c, up) - foot), ao: 1, info: infoAll, fw: fw, fh: fh) }
                quad(&m, q[0], q[1], q[2], q[3])
            } else {
                quad(&m, v(p3, n, float2(p3.x, p3.z), ao: 1, info: info(.steel, 6)), v(p2, n, float2(p2.x, p2.z), ao: 1, info: info(.steel, 6)),
                     v(p1, n, float2(p1.x, p1.z), ao: 1, info: info(.steel, 6)), v(p0, n, float2(p0.x, p0.z), ao: 1, info: info(.steel, 6)))
            }
            sides(b, &m, heights: hs, aoTop: 1, aoBottom: aoBottom, info: infoAll, facadeHeight: H, frame: frame, tower: tower)
        case .gableX, .gableZ:
            let wallInfo = fac > 0 ? info(CityMat(rawValue: fac - 1) ?? b.mat, UInt8(b.facadeTop)) : info(b.mat, b.tint)
            let roofInfo = info(b.mat, b.tint)
            let alongX = b.shape == .gableX
            if alongX {
                let zm = (mn.z + mx.z) * 0.5
                let a = float3(mn.x, mn.y, mn.z), bb = float3(mx.x, mn.y, mn.z), c = float3(mx.x, mx.y, zm), d = float3(mn.x, mx.y, zm)
                let n1 = normal(a, d, c)
                quad(&m, v(a, n1, float2(a.x, a.z), ao: 0.9, info: roofInfo), v(d, n1, float2(d.x, d.z), ao: 1, info: roofInfo),
                     v(c, n1, float2(c.x, c.z), ao: 1, info: roofInfo), v(bb, n1, float2(bb.x, bb.z), ao: 0.9, info: roofInfo))
                let e = float3(mn.x, mn.y, mx.z), f = float3(mx.x, mn.y, mx.z)
                let n2 = normal(e, f, c)
                quad(&m, v(e, n2, float2(e.x, e.z), ao: 0.9, info: roofInfo), v(f, n2, float2(f.x, f.z), ao: 0.9, info: roofInfo),
                     v(c, n2, float2(c.x, c.z), ao: 1, info: roofInfo), v(d, n2, float2(d.x, d.z), ao: 1, info: roofInfo))
                // Gable ends, in the walls' material.
                let nw = float3(-1, 0, 0), ne = float3(1, 0, 0)
                tri(&m, v(a, nw, float2(a.z, 0), ao: 0.9, info: wallInfo), v(e, nw, float2(e.z, 0), ao: 0.9, info: wallInfo),
                    v(d, nw, float2(d.z, mx.y - mn.y), ao: 1, info: wallInfo))
                tri(&m, v(f, ne, float2(f.z, 0), ao: 0.9, info: wallInfo), v(bb, ne, float2(bb.z, 0), ao: 0.9, info: wallInfo),
                    v(c, ne, float2(c.z, mx.y - mn.y), ao: 1, info: wallInfo))
            } else {
                let xm = (mn.x + mx.x) * 0.5
                let a = float3(mn.x, mn.y, mx.z), bb = float3(mn.x, mn.y, mn.z), c = float3(xm, mx.y, mn.z), d = float3(xm, mx.y, mx.z)
                let n1 = normal(a, d, c)
                quad(&m, v(a, n1, float2(a.x, a.z), ao: 0.9, info: roofInfo), v(d, n1, float2(d.x, d.z), ao: 1, info: roofInfo),
                     v(c, n1, float2(c.x, c.z), ao: 1, info: roofInfo), v(bb, n1, float2(bb.x, bb.z), ao: 0.9, info: roofInfo))
                let e = float3(mx.x, mn.y, mn.z), f = float3(mx.x, mn.y, mx.z)
                let n2 = normal(e, c, d)
                quad(&m, v(e, n2, float2(e.x, e.z), ao: 0.9, info: roofInfo), v(c, n2, float2(c.x, c.z), ao: 1, info: roofInfo),
                     v(d, n2, float2(d.x, d.z), ao: 1, info: roofInfo), v(f, n2, float2(f.x, f.z), ao: 0.9, info: roofInfo))
                let nn = float3(0, 0, -1), ns = float3(0, 0, 1)
                tri(&m, v(e, nn, float2(e.x, 0), ao: 0.9, info: wallInfo), v(bb, nn, float2(bb.x, 0), ao: 0.9, info: wallInfo),
                    v(c, nn, float2(c.x, mx.y - mn.y), ao: 1, info: wallInfo))
                tri(&m, v(a, ns, float2(a.x, 0), ao: 0.9, info: wallInfo), v(f, ns, float2(f.x, 0), ao: 0.9, info: wallInfo),
                    v(d, ns, float2(d.x, mx.y - mn.y), ao: 1, info: wallInfo))
            }
            if b.flags & CityBox.noBottom == 0 {
                let n = float3(0, -1, 0)
                quad(&m, v(float3(mn.x, mn.y, mn.z), n, float2(mn.x, mn.z), ao: 0.5, info: wallInfo),
                     v(float3(mx.x, mn.y, mn.z), n, float2(mx.x, mn.z), ao: 0.5, info: wallInfo),
                     v(float3(mx.x, mn.y, mx.z), n, float2(mx.x, mx.z), ao: 0.5, info: wallInfo),
                     v(float3(mn.x, mn.y, mx.z), n, float2(mn.x, mx.z), ao: 0.5, info: wallInfo))
            }
        case .pyramid, .cone:
            let apex = float3((mn.x + mx.x) * 0.5, mx.y, (mn.z + mx.z) * 0.5)
            let segs = b.shape == .pyramid ? 4 : (lod == .far ? 6 : 12)
            let ring = ringPoints(b, segs: segs, y: mn.y, square: b.shape == .pyramid)
            for k in 0..<segs {
                let p = ring[k], q = ring[(k + 1) % segs]
                let n = normal(p, q, apex)
                if b.shape == .pyramid, tower != nil, !PartID.isRider(b.part) {
                    let foot = (p + q) * 0.5, l = length(apex - foot), half = length(q - p) * 0.5
                    let (fw, fh) = crown(half * 2, l)
                    let inf = info(b.mat, b.tint, Facade.curtain.rawValue)
                    tri(&m, v(p, n, float2(-half, 0), ao: 1, info: inf, fw: fw, fh: fh), v(q, n, float2(half, 0), ao: 1, info: inf, fw: fw, fh: fh),
                        v(apex, n, float2(0, l), ao: 1, info: inf, fw: fw, fh: fh))
                    continue
                }
                tri(&m, v(p, n, float2(p.x + p.z, 0), ao: 0.9, info: infoAll), v(q, n, float2(q.x + q.z, 0), ao: 0.9, info: infoAll),
                    v(apex, n, float2(apex.x + apex.z, mx.y - mn.y), ao: 1, info: infoAll))
            }
        case .cylinder:
            let segs = lod == .far ? 8 : 16
            let lo = ringPoints(b, segs: segs, y: mn.y, square: false)
            let hi = ringPoints(b, segs: segs, y: mx.y, square: false)
            let c = float3((mn.x + mx.x) * 0.5, 0, (mn.z + mx.z) * 0.5)
            let circ = Float.pi * (mx.x - mn.x)
            for k in 0..<segs {
                let k1 = (k + 1) % segs
                let n0 = normalize(float3(lo[k].x - c.x, 0, lo[k].z - c.z)), n1 = normalize(float3(lo[k1].x - c.x, 0, lo[k1].z - c.z))
                let u0 = circ * Float(k) / Float(segs), u1 = circ * Float(k + 1) / Float(segs)
                quad(&m, v(lo[k], n0, float2(u0, 0), ao: aoBottom, info: infoAll), v(lo[k1], n1, float2(u1, 0), ao: aoBottom, info: infoAll),
                     v(hi[k1], n1, float2(u1, mx.y - mn.y), ao: aoTop, info: infoAll), v(hi[k], n0, float2(u0, mx.y - mn.y), ao: aoTop, info: infoAll))
            }
            let top = float3(c.x, mx.y, c.z)
            for k in 0..<segs {
                let n = float3(0, 1, 0)
                tri(&m, v(top, n, float2(top.x, top.z), ao: 1, info: infoAll), v(hi[k], n, float2(hi[k].x, hi[k].z), ao: 1, info: infoAll),
                    v(hi[(k + 1) % segs], n, float2(hi[(k + 1) % segs].x, hi[(k + 1) % segs].z), ao: 1, info: infoAll))
            }
        case .dome:
            let segs = lod == .far ? 8 : 20, rings = lod == .far ? 3 : 8
            let c = float3((mn.x + mx.x) * 0.5, mn.y, (mn.z + mx.z) * 0.5)
            let r = float3((mx.x - mn.x) * 0.5, mx.y - mn.y, (mx.z - mn.z) * 0.5)
            func point(_ ring: Int, _ seg: Int) -> (float3, float3) {
                let phi = Float(ring) / Float(rings) * .pi * 0.5
                let th = Float(seg) / Float(segs) * 2 * .pi
                let dir = float3(cos(phi) * cos(th), sin(phi), cos(phi) * sin(th))
                return (c + dir * r, normalize(dir / (r * r)))
            }
            for ri in 0..<rings {
                for k in 0..<segs {
                    let (a, na) = point(ri, k), (bb, nb) = point(ri, k + 1), (cc, nc) = point(ri + 1, k + 1), (d, nd) = point(ri + 1, k)
                    quad(&m, v(a, na, float2(Float(k) * 2, Float(ri) * 2), ao: 1, info: infoAll), v(d, nd, float2(Float(k) * 2, Float(ri + 1) * 2), ao: 1, info: infoAll),
                         v(cc, nc, float2(Float(k + 1) * 2, Float(ri + 1) * 2), ao: 1, info: infoAll), v(bb, nb, float2(Float(k + 1) * 2, Float(ri) * 2), ao: 1, info: infoAll))
                }
            }
        }
    }

    /// A dome or a pyramid of rock, drawn as a boulder: split along flat faces and uneven between them, its foot carried
    /// into the ground. Nowhere more than a few centimetres off the plain shape, which it still collides as and is shot at
    /// as (`triangles(box:)`, `World.inside`).
    private func emitRock(_ b: CityBox, into m: inout CityMeshData, lod: CityLOD) {
        let segs = lod == .full ? 24 : (lod == .shell ? 14 : 8), rings = lod == .full ? 9 : (lod == .shell ? 5 : 3)
        let c = float3((b.min.x + b.max.x) * 0.5, b.min.y, (b.min.z + b.max.z) * 0.5)
        let r = simd_max((b.max - b.min) * float3(0.5, 1, 0.5), float3(repeating: 0.02))
        let slack = Swift.min(0.075, 0.13 * Swift.min(r.x, r.y, r.z))
        // Its own numbers, from where it stands.
        var seed = UInt64(bitPattern: Int64(c.x * 64)) &* 0x9E37_79B9_7F4A_7C15 ^ UInt64(bitPattern: Int64(c.z * 64)) &* 0xC2B2_AE3D_27D4_EB4F
            ^ UInt64(bitPattern: Int64(c.y * 64)) &* 0x1656_67B1_9E37_79F9
        func next() -> Float {
            seed = seed &+ 0x9E37_79B9_7F4A_7C15
            var z = seed
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return Float((z ^ (z >> 31)) >> 40) / Float(1 << 24)
        }
        // How far the plain shape reaches along `n`, and the faces split off it a little inside that.
        func reach(_ n: float3) -> Float {
            b.shape == .dome ? length(n * float3(r.x, Swift.max(n.y, 0) > 0 ? r.y : 0, r.z)) : Swift.max(abs(n.x) * r.x + abs(n.z) * r.z, n.y * r.y)
        }
        let faces: [(n: float3, d: Float)] = (0..<15).map { _ in
            let a = next() * 2 * .pi, y = next() * 1.1 - 0.12
            let n = normalize(float3(cos(a) * r.z, y * Swift.max(r.x, r.z), sin(a) * r.x))
            return (n, reach(n) - slack * (0.5 + next() * (b.shape == .dome ? 1.0 : 2.0)))
        }
        let wave = (0..<5).map { _ in (k: float3(next() - 0.5, next() - 0.5, next() - 0.5) * 11 / Swift.max(Swift.min(r.x, r.z), 0.25), p: next() * 6.28) }
        func point(_ ring: Int, _ seg: Int) -> float3 {
            let th = Float(seg % segs) / Float(segs) * 2 * .pi
            let phi = Float(Swift.max(ring, 0)) / Float(rings) * .pi * 0.5
            let dir = normalize(float3(cos(phi) * cos(th) * r.x, sin(phi) * r.y, cos(phi) * sin(th) * r.z))
            var t: Float = b.shape == .dome ? 1 / length(dir / r) : 1 / (Swift.max(abs(dir.x) / r.x, abs(dir.z) / r.z) + dir.y / r.y)
            for f in faces {
                let across = dot(f.n, dir)
                if across > 1e-3 { t = Swift.min(t, Swift.max(f.d, 0) / across) }
            }
            var p = c + dir * t
            var bump: Float = 0
            for w in wave { bump += sin(dot(p, w.k) + w.p) }
            p += dir * bump * slack * 0.16
            // The foot goes on down, so it stands in the ground on a slope and not on it.
            if ring < 0 { p.y = b.min.y - Swift.min(0.3, r.y * 0.4) }
            return p
        }
        let grid = (-1...rings).map { ring in (0..<segs).map { point(ring, $0) } }
        func at(_ i: Int, _ k: Int) -> float3 { grid[i][(k + segs) % segs] }
        // Smooth across a face and hard at its edges: half the lie of the ground round a corner, half that of the face.
        func smooth(_ i: Int, _ k: Int) -> float3 {
            if i == rings + 1 { return float3(0, 1, 0) }
            let up = at(Swift.min(i + 1, rings + 1), k) - at(Swift.max(i - 1, 0), k), along = at(i, k + 1) - at(i, k - 1)
            let n = cross(up, along)
            return length_squared(n) > 1e-12 ? normalize(n) : float3(0, 1, 0)
        }
        let inf = info(b.mat, b.tint, b.facade)
        for i in 0...rings {
            for k in 0..<segs {
                let p = [at(i, k), at(i + 1, k), at(i + 1, k + 1), at(i, k + 1)]
                let cr = cross(p[2] - p[0], p[3] - p[1])
                guard length_squared(cr) > 1e-12 else { continue }
                var flat = normalize(cr)
                if dot(flat, (p[0] + p[2]) * 0.5 - c) < 0 { flat = -flat }
                let s = [smooth(i, k), smooth(i + 1, k), smooth(i + 1, k + 1), smooth(i, k + 1)]
                let vs = (0..<4).map { q -> CityVertex in
                    let n = dot(s[q], flat) > 0 ? normalize(s[q] * 0.45 + flat * 0.55) : flat
                    return v(p[q], n, float2(p[q].x + p[q].z, p[q].y), ao: 0.55 + 0.45 * simd_clamp((p[q].y - b.min.y) / 0.45, 0, 1), info: inf)
                }
                quad(&m, vs[0], vs[1], vs[2], vs[3])
            }
        }
    }

    private func ringPoints(_ b: CityBox, segs: Int, y: Float, square: Bool) -> [float3] {
        if square {
            return [float3(b.min.x, y, b.min.z), float3(b.min.x, y, b.max.z), float3(b.max.x, y, b.max.z), float3(b.max.x, y, b.min.z)]
        }
        let c = float2((b.min.x + b.max.x) * 0.5, (b.min.z + b.max.z) * 0.5)
        let r = float2((b.max.x - b.min.x) * 0.5, (b.max.z - b.min.z) * 0.5)
        // Clockwise seen from above in x/z, which with -Z north is counter-clockwise seen from outside the sides.
        return (0..<segs).map { k in
            let a = -Float(k) / Float(segs) * 2 * .pi
            return float3(c.x + cos(a) * r.x, y, c.y + sin(a) * r.y)
        }
    }

    /// The four side faces of a box (or of a wedge, whose top corners are at the given heights). A section of a tower
    /// (`frame`, the face it was cut from) has its windows where the whole face has them, and is bare concrete on a
    /// face inside the tower, seen once the section beside it has gone.
    private func sides(_ b: CityBox, _ m: inout CityMeshData, heights h: (Float, Float, Float, Float), aoTop: Float, aoBottom: Float,
                       info inf: UInt32, facadeHeight H: Float, frame: AABB? = nil, tower: (StructureBuilding, TowerLook)? = nil) {
        let mn = b.min, mx = b.max
        // A picture panel (`CityArt`): each face runs 0 to 1 across, left to right as seen from outside, top to bottom.
        let art = b.facade & 15 == CityArt.style
        let facade = b.facade & 15 != 0 && !art
        let y0 = mn.y
        let w = Swift.max(mx.x - mn.x, 1e-4), d = Swift.max(mx.z - mn.z, 1e-4), hgt = Swift.max(mx.y - mn.y, 1e-4)
        func artUV(_ along: Float, _ y: Float) -> float2 { float2(along, (mx.y - y) / hgt) }
        let f = frame ?? AABB(min: mn, max: mx)
        let fy0 = frame?.min.y ?? y0, fH = frame.map { $0.max.y - $0.min.y } ?? H
        let bare = info(.concrete, CityTint.lightConcrete)
        /// Half the face's width and its height, marked with how the tower is faced (`TowerLook`).
        func size(_ hw: Float, _ inside: Bool) -> (Float, Float) {
            guard let (building, look) = tower, let frame, !inside else { return (hw, fH) }
            var flags = 0
            if frame.min.y < building.base + 0.3 { flags |= TowerLook.base }
            if b.shape == .box && frame.max.y > building.roofTop - 0.3 { flags |= TowerLook.cap }
            if b.shape != .box { flags |= TowerLook.crown }
            return look.coded(halfWidth: hw, height: fH, flags: flags)
        }
        // North (-Z): from x1 to x0 seen from outside.
        do {
            let n = float3(0, 0, -1)
            let inside = frame != nil && mn.z > f.min.z + 0.01
            let fac = facade && !inside, fi = inside ? bare : inf
            let hw = (f.max.x - f.min.x) * 0.5, cx = (f.min.x + f.max.x) * 0.5
            let (fw, fh) = size(hw, inside)
            func uv(_ x: Float, _ y: Float) -> float2 { art ? artUV((mx.x - x) / w, y) : fac ? float2(cx - x, y - fy0) : float2(-x, y) }
            quad(&m, v(float3(mx.x, y0, mn.z), n, uv(mx.x, y0), ao: aoBottom, info: fi, fw: fw, fh: fh),
                 v(float3(mn.x, y0, mn.z), n, uv(mn.x, y0), ao: aoBottom, info: fi, fw: fw, fh: fh),
                 v(float3(mn.x, h.0, mn.z), n, uv(mn.x, h.0), ao: aoTop, info: fi, fw: fw, fh: fh),
                 v(float3(mx.x, h.1, mn.z), n, uv(mx.x, h.1), ao: aoTop, info: fi, fw: fw, fh: fh))
        }
        // South (+Z)
        do {
            let n = float3(0, 0, 1)
            let inside = frame != nil && mx.z < f.max.z - 0.01
            let fac = facade && !inside, fi = inside ? bare : inf
            let hw = (f.max.x - f.min.x) * 0.5, cx = (f.min.x + f.max.x) * 0.5
            let (fw, fh) = size(hw, inside)
            func uv(_ x: Float, _ y: Float) -> float2 { art ? artUV((x - mn.x) / w, y) : fac ? float2(x - cx, y - fy0) : float2(x, y) }
            quad(&m, v(float3(mn.x, y0, mx.z), n, uv(mn.x, y0), ao: aoBottom, info: fi, fw: fw, fh: fh),
                 v(float3(mx.x, y0, mx.z), n, uv(mx.x, y0), ao: aoBottom, info: fi, fw: fw, fh: fh),
                 v(float3(mx.x, h.2, mx.z), n, uv(mx.x, h.2), ao: aoTop, info: fi, fw: fw, fh: fh),
                 v(float3(mn.x, h.3, mx.z), n, uv(mn.x, h.3), ao: aoTop, info: fi, fw: fw, fh: fh))
        }
        // West (-X)
        do {
            let n = float3(-1, 0, 0)
            let inside = frame != nil && mn.x > f.min.x + 0.01
            let fac = facade && !inside, fi = inside ? bare : inf
            let hw = (f.max.z - f.min.z) * 0.5, cz = (f.min.z + f.max.z) * 0.5
            let (fw, fh) = size(hw, inside)
            func uv(_ z: Float, _ y: Float) -> float2 { art ? artUV((z - mn.z) / d, y) : fac ? float2(z - cz, y - fy0) : float2(z, y) }
            quad(&m, v(float3(mn.x, y0, mn.z), n, uv(mn.z, y0), ao: aoBottom, info: fi, fw: fw, fh: fh),
                 v(float3(mn.x, y0, mx.z), n, uv(mx.z, y0), ao: aoBottom, info: fi, fw: fw, fh: fh),
                 v(float3(mn.x, h.3, mx.z), n, uv(mx.z, h.3), ao: aoTop, info: fi, fw: fw, fh: fh),
                 v(float3(mn.x, h.0, mn.z), n, uv(mn.z, h.0), ao: aoTop, info: fi, fw: fw, fh: fh))
        }
        // East (+X)
        do {
            let n = float3(1, 0, 0)
            let inside = frame != nil && mx.x < f.max.x - 0.01
            let fac = facade && !inside, fi = inside ? bare : inf
            let hw = (f.max.z - f.min.z) * 0.5, cz = (f.min.z + f.max.z) * 0.5
            let (fw, fh) = size(hw, inside)
            func uv(_ z: Float, _ y: Float) -> float2 { art ? artUV((mx.z - z) / d, y) : fac ? float2(cz - z, y - fy0) : float2(-z, y) }
            quad(&m, v(float3(mx.x, y0, mx.z), n, uv(mx.z, y0), ao: aoBottom, info: fi, fw: fw, fh: fh),
                 v(float3(mx.x, y0, mn.z), n, uv(mn.z, y0), ao: aoBottom, info: fi, fw: fw, fh: fh),
                 v(float3(mx.x, h.1, mn.z), n, uv(mn.z, h.1), ao: aoTop, info: fi, fw: fw, fh: fh),
                 v(float3(mx.x, h.2, mx.z), n, uv(mx.z, h.2), ao: aoTop, info: fi, fw: fw, fh: fh))
        }
    }

    /// A box of a street light, the `light`th of its chunk's: what is over its joint is marked as that light's (its base
    /// stays where it is), and its lamps' glass as glass, which goes dark.
    private func emitLight(_ b: CityBox, _ l: StreetLight, _ light: UInt32, into m: inout CityMeshData, lod: CityLOD) {
        let joint = l.joint.y - 0.02
        let first = m.vertices.count
        guard b.max.y > l.joint.y + 0.02 else {
            emit(b, into: &m, lod: lod)
            return
        }
        // Its pole, in lengths short enough to bend, and closed at its foot, where it may break off.
        if b.shape == .cylinder && b.min.y < joint + 0.04 && b.max.y - b.min.y > 1.5 { emitPole(b, into: &m, lod: lod) } else { emit(b, into: &m, lod: lod) }
        let lens = (b.mat == .limewash && b.tint == 0) || (l.kind == .signal || l.kind == .walker) && (b.mat == .wagon || b.mat == .linen)
        for k in first..<m.vertices.count {
            m.vertices[k].info |= light << 24
            if lens { m.vertices[k].fw = -1 }
        }
    }

    /// A pole standing on end: as any cylinder, but in rings, close together at its foot, that share their corners (there
    /// are well over a thousand of them).
    private func emitPole(_ b: CityBox, into m: inout CityMeshData, lod: CityLOD) {
        let mn = b.min, mx = b.max
        let segs = 12
        let inf = info(b.mat, b.tint)
        let c = float3((mn.x + mx.x) * 0.5, 0, (mn.z + mx.z) * 0.5)
        let circ = Float.pi * (mx.x - mn.x)
        var ys: [Float] = lod == .full ? [0, 0.12, 0.24, 0.36, 0.48, 0.6, 0.7, 0.8, 1.2, 2, 3.2, 4.6] : [0, 0.4, 0.8, 1.6]
        ys = ys.map { $0 + mn.y }.filter { $0 < mx.y - 0.1 } + [mx.y]
        let first = UInt32(m.vertices.count), across = UInt32(segs + 1)
        for y in ys {
            let ring = ringPoints(b, segs: segs, y: y, square: false)
            for k in 0...segs {
                let p = ring[k % segs]
                m.vertices.append(v(p, normalize(float3(p.x - c.x, 0, p.z - c.z)), float2(circ * Float(k) / Float(segs), y - mn.y),
                                    ao: y > mn.y ? 1 : 0.95, info: inf))
            }
        }
        for r in 0..<UInt32(ys.count - 1) {
            for k in 0..<UInt32(segs) {
                let a = first + r * across + k, d = a + across
                m.indices.append(contentsOf: [a, a + 1, d + 1, a, d + 1, d])
            }
        }
        // Its ends.
        for (y, up) in [(mn.y, Float(-1)), (mx.y, 1)] {
            let base = UInt32(m.vertices.count)
            for p in ringPoints(b, segs: segs, y: y, square: false) {
                m.vertices.append(v(p, float3(0, up, 0), float2(p.x - mn.x, p.z - mn.z), ao: 1, info: inf))
            }
            for k in 1..<UInt32(segs - 1) {
                m.indices.append(contentsOf: up > 0 ? [base, base + k, base + k + 1] : [base, base + k + 1, base + k])
            }
        }
    }

    private func emitBeam(_ bm: CityBeam, into m: inout CityMeshData) {
        let d = bm.b - bm.a
        let len = length(d)
        guard len > 0.01 else { return }
        let dir = d / len
        let up = abs(dir.y) > 0.9 ? float3(1, 0, 0) : float3(0, 1, 0)
        let s = normalize(cross(dir, up)) * bm.radius, t = normalize(cross(s, dir)) * bm.radius
        let corners = [s + t, -s + t, -s - t, s - t]
        let inf = info(bm.mat, bm.tint)
        for k in 0..<4 {
            let p = corners[k], q = corners[(k + 1) % 4]
            let n = normalize(p + q)
            quad(&m, v(bm.a + p, n, float2(0, 0), ao: 0.9, info: inf), v(bm.b + p, n, float2(len, 0), ao: 0.9, info: inf),
                 v(bm.b + q, n, float2(len, 0.3), ao: 0.9, info: inf), v(bm.a + q, n, float2(0, 0.3), ao: 0.9, info: inf))
        }
    }

    // MARK: simple trees

    private static let ico: ([float3], [Int]) = {
        let t: Float = (1 + Float(5).squareRoot()) / 2
        var p: [float3] = [float3(-1, t, 0), float3(1, t, 0), float3(-1, -t, 0), float3(1, -t, 0), float3(0, -1, t), float3(0, 1, t),
                           float3(0, -1, -t), float3(0, 1, -t), float3(t, 0, -1), float3(t, 0, 1), float3(-t, 0, -1), float3(-t, 0, 1)]
        p = p.map { normalize($0) }
        let f = [0, 11, 5, 0, 5, 1, 0, 1, 7, 0, 7, 10, 0, 10, 11, 1, 5, 9, 5, 11, 4, 11, 10, 2, 10, 7, 6, 7, 1, 8,
                 3, 9, 4, 3, 4, 2, 3, 2, 6, 3, 6, 8, 3, 8, 9, 4, 9, 5, 2, 4, 11, 6, 2, 10, 8, 6, 7, 9, 8, 1]
        return (p, f)
    }()

    private func blob(_ m: inout CityMeshData, center: float3, radius r: float3, info inf: UInt32, seed: Float) {
        let (pts, faces) = CityMesher.ico
        let base = UInt32(m.vertices.count)
        for (i, p) in pts.enumerated() {
            // A little lumpy, the same each time.
            let wob = 1 + 0.16 * sin(seed * 12.9 + Float(i) * 2.1)
            let q = center + p * r * wob
            m.vertices.append(v(q, normalize(p + float3(0, 0.25, 0)), float2(q.x + q.y, q.z + q.y), ao: 0.55 + 0.45 * (p.y * 0.5 + 0.5), info: inf))
        }
        for k in stride(from: 0, to: faces.count, by: 3) {
            m.indices.append(contentsOf: [base + UInt32(faces[k]), base + UInt32(faces[k + 1]), base + UInt32(faces[k + 2])])
        }
    }

    private func emitTree(_ t: CityTree, into m: inout CityMeshData, lod: CityLOD) {
        let h = CityModel.treeHeight(t), r = CityModel.treeRadius(t)
        let p = t.position
        let leafTint: UInt8 = t.kind == 1 || t.kind == 2 ? CityTint.cedar : CityTint.oak
        let leaf = info(.lawn, leafTint)
        let seed = p.x * 0.37 + p.z * 0.11
        switch t.kind {
        case 1, 2:
            // A cone of a cedar, or a tall thin cypress.
            let ring = 6
            let y0 = p.y + h * 0.15
            let rr = t.kind == 2 ? r * 1.1 : r * 0.95
            let apex = float3(p.x, p.y + h, p.z)
            var pts: [float3] = []
            for k in 0..<ring {
                let a = -Float(k) / Float(ring) * 2 * .pi + seed
                pts.append(float3(p.x + cos(a) * rr, y0, p.z + sin(a) * rr))
            }
            for k in 0..<ring {
                let a = pts[k], b = pts[(k + 1) % ring]
                let n = normal(a, b, apex)
                tri(&m, v(a, n, float2(a.x, a.z), ao: 0.6, info: leaf), v(b, n, float2(b.x, b.z), ao: 0.6, info: leaf), v(apex, n, float2(apex.x, apex.z + 3), ao: 1, info: leaf))
            }
        default:
            let crownY = p.y + h * (t.kind == 4 ? 0.5 : 0.62)
            let rad = t.kind == 4 ? float3(r * 0.8, h * 0.5, r * 0.8) : float3(r * 0.95, h * 0.38, r * 0.95)
            blob(&m, center: float3(p.x, crownY, p.z), radius: rad, info: leaf, seed: seed)
        }
        if lod == .shell && t.kind < 4 {
            // A trunk under it.
            let w = Swift.max(0.15, r * 0.06)
            let tb = CityBox(min: float3(p.x - w, p.y, p.z - w), max: float3(p.x + w, p.y + h * 0.4, p.z + w), mat: .wood, tint: 6, flags: CityBox.noBottom)
            sides(tb, &m, heights: (tb.max.y, tb.max.y, tb.max.y, tb.max.y), aoTop: 0.6, aoBottom: 0.5, info: info(.wood, 6), facadeHeight: 0)
        }
    }
}

extension CityMesher {
    /// What a box is drawn as close up, as triangles (`ShotScene`).
    func triangles(box b: CityBox) -> [ShapeReader.Tri] {
        var m = CityMeshData()
        emit(b, into: &m, lod: .full)
        return CityMesher.triangles(m)
    }

    /// What a beam is drawn as, as triangles.
    func triangles(beam: CityBeam) -> [ShapeReader.Tri] {
        var m = CityMeshData()
        emitBeam(beam, into: &m)
        return CityMesher.triangles(m)
    }

    private static func triangles(_ m: CityMeshData) -> [ShapeReader.Tri] {
        func p(_ i: UInt32) -> float3 { let v = m.vertices[Int(i)]; return float3(v.px, v.py, v.pz) }
        return stride(from: 0, to: m.indices.count - 2, by: 3).map { (p(m.indices[$0]), p(m.indices[$0 + 1]), p(m.indices[$0 + 2])) }
    }
}
