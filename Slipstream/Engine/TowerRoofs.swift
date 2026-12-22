import simd

/// What stands on the towers' roofs and at their doors, drawn in place of the map's plain boxes: the parapet in the facade's
/// own stone, plant rooms behind louvres with fans, pipes, a mast and the window cleaners' crane on them, the crown of fins,
/// red lights on whatever sticks up, a canopy over each way in. Looks only: the boxes one bumps into stay the map's
/// (`CityBuilder.tower`). What is added is up out of reach, on a plant room or outside the parapet, so that nothing on a
/// roof hides anybody it didn't before; and it goes when the part it is drawn with does.
extension CityMesher {
    /// A piece of a tower in its facade's stone or metal (`TowerLook.plain`): a box, `height` high as the shader takes it.
    private func piece(_ m: inout CityMeshData, _ look: TowerLook, _ mn: float3, _ mx: float3, flags: Int = TowerLook.plain, height: Float? = nil, bottom: Bool = true) {
        let inf = info(look.mat, look.tint, Facade.curtain.rawValue)
        let h = height ?? (mx.y - mn.y)
        func face(_ n: float3, _ ps: [float3], _ uv: (float3) -> float2, _ half: Float, _ flags: Int) {
            let (fw, fh) = look.coded(halfWidth: half, height: h, flags: flags)
            let q = ps.map { v($0, n, uv($0), ao: 1, info: inf, fw: fw, fh: fh) }
            quad(&m, q[0], q[1], q[2], q[3])
        }
        let c = (mn + mx) * 0.5, w = (mx.x - mn.x) * 0.5, d = (mx.z - mn.z) * 0.5
        func p(_ x: Float, _ y: Float, _ z: Float) -> float3 { float3(x, y, z) }
        face(p(0, 0, -1), [p(mx.x, mn.y, mn.z), p(mn.x, mn.y, mn.z), p(mn.x, mx.y, mn.z), p(mx.x, mx.y, mn.z)], { float2(c.x - $0.x, $0.y - mn.y) }, w, flags)
        face(p(0, 0, 1), [p(mn.x, mn.y, mx.z), p(mx.x, mn.y, mx.z), p(mx.x, mx.y, mx.z), p(mn.x, mx.y, mx.z)], { float2($0.x - c.x, $0.y - mn.y) }, w, flags)
        face(p(-1, 0, 0), [p(mn.x, mn.y, mn.z), p(mn.x, mn.y, mx.z), p(mn.x, mx.y, mx.z), p(mn.x, mx.y, mn.z)], { float2($0.z - c.z, $0.y - mn.y) }, d, flags)
        face(p(1, 0, 0), [p(mx.x, mn.y, mx.z), p(mx.x, mn.y, mn.z), p(mx.x, mx.y, mn.z), p(mx.x, mx.y, mx.z)], { float2(c.z - $0.z, $0.y - mn.y) }, d, flags)
        face(p(0, 1, 0), [p(mn.x, mx.y, mx.z), p(mx.x, mx.y, mx.z), p(mx.x, mx.y, mn.z), p(mn.x, mx.y, mn.z)], { float2($0.x, $0.z) }, w, TowerLook.plain)
        if bottom {
            face(p(0, -1, 0), [p(mn.x, mn.y, mn.z), p(mx.x, mn.y, mn.z), p(mx.x, mn.y, mx.z), p(mn.x, mn.y, mx.z)], { float2($0.x, $0.z) }, w, TowerLook.plain)
        }
    }

    /// A box of one of the city's own materials; `lit`: a lamp's glass.
    private func block(_ m: inout CityMeshData, _ mn: float3, _ mx: float3, _ mat: CityMat, _ tint: UInt8, lit: Bool = false) {
        let first = m.vertices.count
        emit(CityBox(min: mn, max: mx, mat: mat, tint: tint, flags: CityBox.noBottom), into: &m, lod: .full)
        if lit { for k in first..<m.vertices.count { m.vertices[k].fw = -1 } }
    }

    /// A drum of the tower's metal, open at the top.
    private func drum(_ m: inout CityMeshData, _ look: TowerLook, _ c: float3, _ r: Float, _ h: Float, sides n: Int = 12) {
        let side = info(look.mat, look.tint, Facade.curtain.rawValue), (fw, fh) = look.coded(halfWidth: r, height: 3, flags: TowerLook.plain), lid = info(.metal, CityTint.darkConcrete)
        let ring = (0..<n).map { k -> float2 in let a = Float(k) / Float(n) * 2 * .pi; return float2(cos(a), -sin(a)) }
        for k in 0..<n {
            let a = ring[k], b = ring[(k + 1) % n], y1 = c.y + h
            let na = float3(a.x, 0, a.y), nb = float3(b.x, 0, b.y)
            let u0 = Float(k) / Float(n) * 2 * .pi * r, u1 = Float(k + 1) / Float(n) * 2 * .pi * r
            quad(&m, v(float3(c.x + a.x * r, c.y, c.z + a.y * r), na, float2(u0, 0), ao: 0.8, info: side, fw: fw, fh: fh), v(float3(c.x + b.x * r, c.y, c.z + b.y * r), nb, float2(u1, 0), ao: 0.8, info: side, fw: fw, fh: fh),
                 v(float3(c.x + b.x * r, y1, c.z + b.y * r), nb, float2(u1, h), ao: 1, info: side, fw: fw, fh: fh), v(float3(c.x + a.x * r, y1, c.z + a.y * r), na, float2(u0, h), ao: 1, info: side, fw: fw, fh: fh))
            let up = float3(0, 1, 0), mid = v(float3(c.x, y1 - 0.25, c.z), up, float2(c.x, c.z), ao: 0.4, info: lid)
            quad(&m, mid, v(float3(c.x + a.x * r, y1, c.z + a.y * r), up, float2(c.x + a.x * r, c.z + a.y * r), ao: 0.7, info: lid),
                 v(float3(c.x + b.x * r, y1, c.z + b.y * r), up, float2(c.x + b.x * r, c.z + b.y * r), ao: 0.7, info: lid), mid)
        }
    }

    /// A red light for aircraft.
    private func beacon(_ m: inout CityMeshData, _ p: float3) {
        block(&m, p - float3(0.16, 0, 0.16), p + float3(0.16, 0.42, 0.16), .wagon, CityTint.granite, lit: true)
    }

    /// Draws a box standing on a tower's roof, if it is one of those there is something better for.
    func roofPiece(_ b: CityBox, _ building: StructureBuilding, _ look: TowerLook, into m: inout CityMeshData, lod: CityLOD) -> Bool {
        let mn = b.min, mx = b.max, size = mx - mn
        let ours = b.mat == .concrete && b.tint == CityTint.wall(6)
        if ours && abs(size.y - 1) < 0.02 {
            // The parapet.
            piece(&m, look, mn, mx, bottom: false)
            return true
        }
        if ours && abs(size.y - 4.5) < 0.02 {
            piece(&m, look, mn, mx, flags: TowerLook.louvres, bottom: false)
            if lod != .far { plant(on: b, look, into: &m) }
            return true
        }
        if b.mat == .steel && b.tint == CityTint.lightConcrete && b.shape == .box && abs(size.y - 10) < 0.02 && size.x < 0.5 && size.z < 0.5 {
            crownFin(b, building, look, into: &m)
            return true
        }
        if b.mat == .cinder && b.tint == CityTint.tar && size.y < 0.05 {
            // The roof itself: gravel over the tar.
            var g = b
            (g.mat, g.tint, g.part) = (.asphalt, CityTint.darkConcrete, 0)
            emit(g, into: &m, lod: lod)
            return true
        }
        // A mast or a spire, painted grey: a light at its tip.
        if b.mat == .steel && (b.shape == .cylinder || b.shape == .cone) && size.y > 10 {
            beacon(&m, float3((mn.x + mx.x) * 0.5, mx.y - 0.05, (mn.z + mx.z) * 0.5))
            var g = b
            (g.mat, g.tint, g.part) = (.limewash, CityTint.darkConcrete, 0)
            emit(g, into: &m, lod: lod)
            return true
        }
        return false
    }

    /// The crown of fins: slim blades standing out round the roof where the map has its rods, tied by rails. (No wider and no
    /// closer: whoever is on the roof is seen between them as before.)
    private func crownFin(_ b: CityBox, _ t: StructureBuilding, _ look: TowerLook, into m: inout CityMeshData) {
        let mn = b.min, mx = b.max, alongX = mx.z <= t.z0 + 0.01 || mn.z >= t.z1 - 0.01
        let step = (alongX ? t.x1 - t.x0 : t.z1 - t.z0) / 12
        let low = alongX ? mx.z <= t.z0 + 0.01 : mx.x <= t.x0 + 0.01
        let edge = alongX ? (low ? t.z0 : t.z1) : (low ? t.x0 : t.x1), out: Float = low ? -1 : 1
        let at = alongX ? (mn.x + mx.x) * 0.5 : (mn.z + mx.z) * 0.5
        /// `a0`...`a1` along the face, from `o0` in front of it to `o1` (negative: over the parapet).
        func bit(_ a0: Float, _ a1: Float, _ o0: Float, _ o1: Float, _ y0: Float, _ y1: Float) {
            let p = edge + out * o0, q = edge + out * o1, lo = Swift.min(p, q), hi = Swift.max(p, q)
            piece(&m, look, alongX ? float3(a0, y0, lo) : float3(lo, y0, a0), alongX ? float3(a1, y1, hi) : float3(hi, y1, a1), height: 10)
        }
        bit(at - 0.08, at + 0.08, 0.0, 0.42, mn.y - 2.4, mx.y)
        for y in [mn.y + 3.6, mn.y + 6.6, mx.y - 0.3] as [Float] { bit(at, at + step, 0.0, 0.14, y, y + 0.16) }
    }

    /// Fans, ducts, a mast and the cleaners' crane on top of a plant room.
    private func plant(on b: CityBox, _ look: TowerLook, into m: inout CityMeshData) {
        let mn = b.min, mx = b.max, y = mx.y, c = (mn + mx) * 0.5, w = mx.x - mn.x, d = mx.z - mn.z
        // Its own edge, and a deck.
        block(&m, float3(mn.x + 0.25, y, mn.z + 0.25), float3(mx.x - 0.25, y + 0.05, mx.z - 0.25), .asphalt, CityTint.darkConcrete)
        let long = w > d, l = Swift.max(w, d), s = Swift.min(w, d)
        func at(_ a: Float, _ o: Float, _ up: Float) -> float3 { long ? float3(c.x + a, y + up, c.z + o) : float3(c.x + o, y + up, c.z + a) }
        // (`height` 3: painted metal, and none of the lamps of a canopy or a crown.)
        func box(_ a0: Float, _ a1: Float, _ o0: Float, _ o1: Float, _ y0: Float, _ y1: Float) {
            let p = at(a0, o0, y0), q = at(a1, o1, y1)
            piece(&m, look, simd_min(p, q), simd_max(p, q), height: 3)
        }
        // Cooling towers: a casing with a fan's drum on each.
        let r = Swift.min(1.15, s * 0.2), n = Swift.max(1, Swift.min(3, Int((l * 0.5) / (r * 2.6))))
        for k in 0..<n {
            let a = -l * 0.5 + 0.6 + r * 1.2 + Float(k) * r * 2.6
            box(a - r * 1.2, a + r * 1.2, -r * 1.2, r * 1.2, 0, 1.5)
            drum(&m, look, at(a, 0, 1.5), r, 0.55)
        }
        // A duct along the back.
        box(-l * 0.5 + 0.5, l * 0.3, s * 0.5 - 0.95, s * 0.5 - 0.45, 0.3, 0.8)
        let varied = look.seed
        if varied % 3 != 0 {
            // An aerial, its red light.
            let p = at(l * 0.5 - 0.8, -s * 0.5 + 0.8, 0), h = 5 + Float(varied % 5)
            piece(&m, look, p - float3(0.09, 0, 0.09), p + float3(0.09, h, 0.09), height: 3)
            for k in 1...3 { let up = h * (0.35 + 0.18 * Float(k)); piece(&m, look, p + float3(-0.7, up, -0.03), p + float3(0.7, up + 0.06, 0.03), height: 3) }
            beacon(&m, p + float3(0, h, 0))
        }
        if varied % 5 < 3 {
            // The window cleaners' crane: a turntable, a post and an arm parked along the roof.
            let a = l * 0.5 - 2.2
            box(a - 0.8, a + 0.8, -0.8, 0.8, 0, 0.5)
            box(a - 0.28, a + 0.28, -0.28, 0.28, 0.5, 2.6)
            box(a - l * 0.55, a + 1.5, -0.2, 0.2, 2.6, 3.0)
            box(a + 0.9, a + 1.5, -0.4, 0.4, 2.2, 2.6)
        }
    }

    /// Whether a box is a section at the foot of a tower with a lobby.
    func frameIsLobby(_ b: CityBox, _ t: StructureBuilding) -> Bool {
        b.facade & 15 != 0 && !PartID.isRider(b.part) && b.shape == .box && b.min.y < t.base + 0.3 && t.roofTop - t.base > 12
    }

    /// A canopy over the doors in the middle of each face of a tower, drawn with the section it hangs from.
    func canopies(_ b: CityBox, _ t: StructureBuilding, _ look: TowerLook, into m: inout CityMeshData) {
        guard let f = city.structure?.frame(of: PartID.id(b.part)) else { return }
        let mid = (f.min + f.max) * 0.5, y = f.min.y + 3.7, out: Float = 2.3
        func half(_ across: Float) -> Float { across / (2 * floor((across / 8.4).rounded() / 2) + 1) * 0.5 - 0.6 }
        if b.min.x <= mid.x && b.max.x > mid.x {
            let h = half(f.max.x - f.min.x)
            if b.min.z < f.min.z + 0.01 { piece(&m, look, float3(mid.x - h, y, f.min.z - out), float3(mid.x + h, y + 0.32, f.min.z), height: 2) }
            if b.max.z > f.max.z - 0.01 { piece(&m, look, float3(mid.x - h, y, f.max.z), float3(mid.x + h, y + 0.32, f.max.z + out), height: 2) }
        }
        if b.min.z <= mid.z && b.max.z > mid.z {
            let h = half(f.max.z - f.min.z)
            if b.min.x < f.min.x + 0.01 { piece(&m, look, float3(f.min.x - out, y, mid.z - h), float3(f.min.x, y + 0.32, mid.z + h), height: 2) }
            if b.max.x > f.max.x - 0.01 { piece(&m, look, float3(f.max.x, y, mid.z - h), float3(f.max.x + out, y + 0.32, mid.z + h), height: 2) }
        }
    }
}
