import Foundation
import simd

// Things out in the open breaking (`StructurePieces.swift` says what they are): a stack of crates, a barrier, a low
// wall, a dumpster, a container, a wagon, a bench. Each is a building of one part, so everything that hurts a building
// hurts them (`hurtStructure`: rockets, grenades, plasma, a car going up, a mech's punch or sword, SYLVARA's shot, .50
// rounds), and a mech walking into one smashes it. One breaks all at once: it bursts into its boards, panels or lumps,
// which fly, tumble and lie where they land a while; it leaves no heap. Whoever stood on it drops. Nobody is hurt by it
// breaking. The host decides, and tells the others as it does a building (`NetEvent.buildingDown`).

/// What a piece sounds like breaking: splintering boards, steel tearing and banging, concrete cracking apart.
enum PieceSound: UInt8 {
    case wood, metal, stone, glass

    init(_ m: CityMat) {
        switch m {
        case .wood, .linen, .roof: self = .wood
        case .steel, .metal, .iron, .wagon, .white: self = .metal
        default: self = .stone
        }
    }
}

extension Game {
    /// What a piece can take: its material's (`pieceStrength`) times more the more of it there is. A cardboard box or a
    /// trash bag goes to a frag; a stack of crates to a grenade or a rocket; a jersey barrier to a rocket or two; a
    /// container to two or three.
    static func pieceHealth(volume: Float, _ m: CityMat) -> Float {
        let v = Swift.max(0, volume)
        return Swift.min(900, Swift.max(40, pieceStrength(m) * (120 + 95 * pow(v, 2.0 / 3.0))))
    }

    static func pieceStrength(_ m: CityMat) -> Float {
        switch m {
        case .wood, .linen, .roof: return 0.55
        case .steel, .metal, .iron, .wagon, .white: return 1.1
        default: return strength(m)
        }
    }

    /// What part `id` can take before it breaks.
    static func health(of id: UInt32, in s: CityStructure) -> Float {
        let k = s.info(id).kind
        return k == .piece ? pieceHealth(volume: s.volume(id), s.material(id)) : partHealth(k, s.material(id))
    }

    /// Debris from a piece lies this long before it fades.
    static let pieceDebrisLinger: Float = 30

    // MARK: a mech walking into one (host)

    /// On the host, each step a mech is on the ground: whatever piece out in the open it walks into or stands on,
    /// below its hips, it smashes.
    func smashPieces(_ m: Mech) {
        guard role != .client, !buildingsStand, m.landed, m.health > 0, let s = map.city?.structure else { return }
        let r = m.spec.radius + 0.4
        let lo = float3(m.pos.x - r, m.pos.y - 1, m.pos.z - r), hi = float3(m.pos.x + r, m.pos.y + m.spec.hipHeight, m.pos.z + r)
        let down = world.damage.current.down
        var hit: [Int32] = []
        for b in s.buildings(near: AABB(min: lo, max: hi)) {
            let bd = s.buildings[Int(b)]
            // (A street light bends to it first: `GameStreetLights.swift`.)
            guard bd.piece, s.lights.light(ofBuilding: b) == nil else { continue }
            let id = bd.foundation + 1
            guard !down.contains(id), !collapse.doomed.contains(id) else { continue }
            let pb = s.bounds(id)
            guard pb.min.x <= pb.max.x, pb.min.y < hi.y, pb.max.y > lo.y else { continue }
            let dx = Swift.max(pb.min.x - m.pos.x, 0, m.pos.x - pb.max.x), dz = Swift.max(pb.min.z - m.pos.z, 0, m.pos.z - pb.max.z)
            if dx * dx + dz * dz <= r * r { hit.append(b) }
        }
        guard !hit.isEmpty else { return }
        let by = m.pilot ?? m.owner
        for b in hit { bringDown(b, [s.buildings[Int(b)].foundation + 1], by: by) }
    }

    // MARK: seen and heard (every Mac)

    /// A piece breaking: it bursts into pieces of itself, which fly out and tumble and lie where they land
    /// (`pieceDebrisLinger`), with a puff of dust or splinters and the sound of it. What was built of boxes goes into its
    /// boards, sheets or lumps, broken unevenly; a prop (and the props on or in it) into pieces of its own model, or
    /// crushed where it stood. Returns how long until they land.
    func presentPieceBreak(_ s: CityStructure, _ b: Int32, _ fresh: [UInt32]) -> Float {
        guard let city = map.city else { return 0 }
        let boxesOf = s.boxes(of: b, in: city)
        var rng = SplitMix(UInt64(fresh[0]) &* 0x2545_F491_4F6C_DD1D &+ 0x51ED)
        var volume: Float = 0
        var center = float3.zero
        var sound = PieceSound.stone
        for id in fresh {
            let r = s.bounds(id)
            guard r.min.x <= r.max.x else { continue }
            let mat = s.material(id)
            sound = PieceSound(mat)
            volume += s.volume(id)
            center = (r.min + r.max) * 0.5
            let boxes: [(AABB, CityMat, UInt8)] = (boxesOf[id] ?? []).compactMap { i in
                let box = city.boxes[Int(i)]
                return box.part == id ? (box.aabb, box.mat, box.tint) : nil
            }
            let total = Swift.max(7, Swift.min(64, Int(10 + s.volume(id) * 7)))
            let sizes = boxes.map { b -> Float in let q = b.0.max - b.0.min; return pow(Swift.max(q.x * q.y * q.z, 1e-5), 0.6) }
            let all = Swift.max(sizes.reduce(0, +), 1e-4)
            let before = collapse.debris.count
            for (k, (box, bm, tint)) in boxes.enumerated() {
                let size = box.max - box.min
                guard size.x > 0.015, size.y > 0.015, size.z > 0.015, collapse.debris.count - before < 90 else { continue }
                burst(box, bm, tint, into: Swift.max(1, Int((Float(total) * sizes[k] / all).rounded())), from: center, rng: &rng)
            }
            var props = 0
            for p in s.riderProps[id] ?? [] where props < 10 {
                if breakProp(p, from: center, alone: boxes.isEmpty, rng: &rng) { props += 1 }
            }
            // (No model to be had: at least of the right stuff.)
            if boxes.isEmpty && props == 0 { burst(r, mat, 0, into: 8, from: center, rng: &rng) }
            // Crumbs, thick where it stood and thinner further out.
            let core = Game.brokenInside(mat, boxes.first { $0.1 == mat }?.2 ?? 0)
            for _ in 0..<(sound == .metal || mat == .linen ? 0 : Swift.min(26, 8 + Int(s.volume(id) * 5))) {
                let half = 0.012 + 0.05 * rng.float() * rng.float()
                let at = float3(rng.range(r.min.x, r.max.x), rng.range(r.min.y, r.max.y), rng.range(r.min.z, r.max.z))
                var c = piece(at: at, half: float3(half * rng.range(1, sound == .wood ? 5 : 1.6), half * 0.8, half), core, core, outer: 0, from: center, kick: 0.9, rng: &rng)
                c.fine = true
                c.shape = sound == .wood ? .board : .lump
                collapse.debris.append(c)
            }
            // A puff of dust, or of splinters and grit for wood.
            let dust = Game.dustColor(mat)
            let puffs = Swift.min(8, 2 + Int(volume * 1.5))
            for _ in 0..<puffs {
                let at = float3(rng.range(r.min.x, r.max.x), rng.range(r.min.y, Swift.min(r.max.y, r.min.y + 1.2)), rng.range(r.min.z, r.max.z))
                let a = rng.range(0.12, 0.24)
                let life = rng.range(1.5, 3.0)
                effects.add(Effects.Particle(pos: at, vel: float3(rng.range(-1.5, 1.5), rng.range(0.2, 1.4), rng.range(-1.5, 1.5)),
                                             life: life, maxLife: 3, size: rng.range(0.5, 1.0), growth: 1.3,
                                             color: float4(dust.x * a, dust.y * a, dust.z * a, a), gravity: 0.1, drag: 1.6,
                                             floor: world.groundHeight(at: at, radius: 0) + 0.05))
            }
            for _ in 0..<Swift.min(30, 8 + Int(volume * 4)) {
                let at = float3(rng.range(r.min.x, r.max.x), rng.range(r.min.y, r.max.y), rng.range(r.min.z, r.max.z))
                let life = rng.range(0.6, 1.4)
                let shade = rng.range(0.6, 1.0)
                effects.add(Effects.Particle(pos: at, vel: float3(rng.range(-3, 3), rng.range(1, 5), rng.range(-3, 3)),
                                             life: life, maxLife: life * 0.4, size: rng.range(0.02, 0.06), growth: 0,
                                             color: float4(dust.x * 1.7 * shade, dust.y * 1.7 * shade, dust.z * 1.7 * shade, 1), gravity: 9.8, drag: 0.4,
                                             floor: world.groundHeight(at: at, radius: 0) + 0.02, solid: true,
                                             look: sound == .wood ? .splinter : sound == .metal ? .scrap : .rubble))
            }
        }
        if collapse.debris.count > Game.maxDebris {
            collapse.debris.sort { ($0.rest > 0 ? 1 : 0, $0.age) > ($1.rest > 0 ? 1 : 0, $1.age) }
            collapse.debris.removeFirst(collapse.debris.count - Game.maxDebris)
        }
        onSound?(.pieceBreak(center, sound, size: saturate(volume / 6)))
        if let me = player, me.alive { shake = Swift.max(shake, 0.12 * saturate(1 - length(me.pos - center) / 12)) }
        return 1.2
    }

    /// A bit thrown out from `from`, and up: the big ones hardly, the light ones well out.
    private func piece(at c: float3, half: float3, _ info: UInt32, _ core: UInt32, outer: UInt8, from hub: float3, kick: Float, rng: inout SplitMix) -> DebrisChunk {
        var away = float3(c.x - hub.x, 0, c.z - hub.z)
        away = length(away) > 0.05 ? normalize(away) : float3(cos(rng.range(0, 2 * .pi)), 0, sin(rng.range(0, 2 * .pi)))
        let big = pow(half.x * half.y * half.z, 1 / 3)
        let k = kick * simd_clamp(pow(0.09 / Swift.max(big, 0.01), 0.45), 0.45, 1.5)
        let vel = (away * rng.range(0.6, 4.4) + float3(rng.range(-0.9, 0.9), rng.range(0.6, 4.2), rng.range(-0.9, 0.9))) * k
        let spin = float3(rng.range(-7, 7), rng.range(-5, 5), rng.range(-7, 7)) * k
        var out = DebrisChunk(pos: c, half: half, vel: vel, rot: simd_quatf(angle: 0, axis: float3(0, 1, 0)), spin: spin, origin: c, info: info, core: core,
                              outer: outer, floor: world.groundHeight(at: c, radius: 0.05), sampledAt: float2(c.x, c.z), hub: float2(hub.x, hub.z))
        out.linger = Game.pieceDebrisLinger * rng.range(0.8, 1.1)
        out.variant = UInt8(rng.int(BrokenShape.variants))
        out.broke = true
        return out
    }

    /// A box of a piece out in the open, broken into about `count`: a crate or a drum, hollow, into the boards or sheets
    /// of its sides; anything else through and through.
    private func burst(_ box: AABB, _ m: CityMat, _ tint: UInt8, into count: Int, from hub: float3, rng: inout SplitMix) {
        let size = box.max - box.min
        let kind = PieceSound(m)
        let info = UInt32(m.rawValue) | UInt32(tint) << 8, core = Game.brokenInside(m, tint)
        let kick: Float = kind == .wood ? 1.1 : kind == .metal ? 0.75 : 0.7
        func put(_ b: BrokenBox.Bit) {
            var c = piece(at: (b.lo + b.hi) * 0.5, half: (b.hi - b.lo) * 0.5 * 0.99, info, core, outer: b.outer, from: hub, kick: kick, rng: &rng)
            breakUp(&c)
            collapse.debris.append(c)
        }
        guard kind != .stone, size.min() > 0.28 else {
            BrokenBox.split(box.min, box.max, into: count, rng: &rng).forEach(put)
            return
        }
        let thick: Float = kind == .wood ? 0.024 : 0.012
        let area = 2 * (size.x * size.y + size.y * size.z + size.z * size.x)
        for f in 0..<6 {
            let a = f / 2
            var lo = box.min, hi = box.max
            if f % 2 == 0 { hi[a] = lo[a] + thick } else { lo[a] = hi[a] - thick }
            let u = (a + 1) % 3, v = (a + 2) % 3
            let share = Swift.max(1, Int((Float(Swift.max(count, 10)) * 1.5 * size[u] * size[v] / area).rounded()))
            guard kind == .wood, m != .linen else {
                BrokenBox.split(lo, hi, into: share, rng: &rng).forEach(put)
                continue
            }
            // Boards the long way of the side (lying, on an upright one), some snapped.
            let along = a == 1 ? (size[u] > size[v] ? u : v) : (u == 1 ? v : u), across = along == u ? v : u
            let n = Swift.max(1, Swift.min(share, Int((size[across] / 0.15).rounded())))
            for k in 0..<n {
                var bl = lo, bh = hi
                bl[across] = lo[across] + size[across] * Float(k) / Float(n)
                bh[across] = lo[across] + size[across] * (Float(k) + 0.94) / Float(n)
                BrokenBox.split(bl, bh, into: rng.chance(0.45) ? 2 : 1, rng: &rng).forEach { var q = $0; q.outer = 63; put(q) }
            }
        }
    }

    /// A prop gone to pieces of its own model, or crushed (`PropFracture.manner`). False if there is nothing to break: a
    /// plant, a car, no model.
    @discardableResult
    private func breakProp(_ i: Int32, from hub: float3, alone: Bool, rng: inout SplitMix) -> Bool {
        guard let city = map.city, i >= 0, Int(i) < city.props.count else { return false }
        let p = city.props[Int(i)]
        let name = city.propModels[Int(p.model)]
        guard let m = StructureRecorder.propPieceMat(name), !CarIndex.isCar(name), CityModel.scanned[name] == nil, let whole = PropFracture.parts(name, 1).first else { return false }
        let scale = p.stretch * p.scale
        let (count, squash) = PropFracture.manner(name, m, size: length(whole.half * scale) * 2)
        let s = scale * (squash < 1 ? float3(1.08, squash, 1.08) : float3(1, 1, 1))
        let place = float4x4(translation: p.position) * p.turn * float4x4(scale: scale)
        let turn = simd_quatf(p.turn)
        for (k, part) in PropFracture.parts(name, count).enumerated() where length_squared(part.half) > 1e-7 {
            let c = place.transformPoint(part.mid)
            var q = piece(at: c, half: simd_max(part.half * s, float3(repeating: 0.004)), 0, 0, outer: 0, from: hub, kick: count == 1 ? 0.5 : 0.85, rng: &rng)
            q.rot = turn
            q.shape = .prop
            q.prop = i
            q.part = UInt8(k)
            q.parts = UInt8(count)
            q.propMid = part.mid
            q.propScale = s
            if count == 1 {
                q.pos.y = Swift.max(q.floor + q.half.y, c.y - part.half.y * scale.y + q.half.y)
                q.spin *= 0.35
            }
            collapse.debris.append(q)
        }
        return true
    }

    /// A piece coming apart from the box it was cut as: the shape it is from now on, by what it is made of and how thick
    /// and long it is. (The plates, boards and sheets are thin along their own y and long along x: it is turned to suit.)
    func breakUp(_ c: inout DebrisChunk) {
        guard c.shape == .box, !c.slab else { return }
        let h = c.half
        let thin = h.x <= h.y && h.x <= h.z ? 0 : h.y <= h.z ? 1 : 2
        let long = thin == 0 ? (h.y > h.z ? 1 : 2) : thin == 1 ? (h.x >= h.z ? 0 : 2) : (h.x >= h.y ? 0 : 1)
        let mid = 3 - thin - long
        let m = CityMat(rawValue: UInt8(c.info & 0xFF)) ?? .concrete
        let kind = PieceSound(m)
        var bits = c.origin.x.bitPattern ^ c.origin.z.bitPattern &* 0x9E37_79B1 ^ c.origin.y.bitPattern &* 0x85EB_CA6B
        bits ^= bits >> 15
        c.variant = UInt8(bits % UInt32(BrokenShape.variants))
        var shape: BrokenShape.Kind
        switch kind {
        case .stone: shape = h[thin] < 0.55 * h[mid] ? .plate : .lump
        case .glass: shape = .plate
        case .wood: shape = h[mid] > 0.35 * h[long] && h[thin] < 0.4 * h[mid] ? .plate : .board
        case .metal: shape = h[mid] < 0.3 * h[long] && h[mid] < 0.09 ? .board : .sheet
        }
        if m == .linen && shape == .board { shape = .plate }
        c.shape = shape
        guard shape != .lump else { return }
        // Its own axes: x the long way (across the ground, for a flat piece, so a wall's courses still run along it).
        var x = long, z = mid
        if shape == .plate && x == 1 { swap(&x, &z) }
        func axis(_ k: Int, _ sign: Float) -> float3 { var v = float3.zero; v[k] = sign; return v }
        let ax = axis(x, 1), ay = axis(thin, 1)
        let az = cross(ax, ay)
        let flip = az[z] < 0
        func bit(_ k: Int, _ over: Bool) -> UInt8 { c.outer & UInt8(1 << (k * 2 + (over ? 1 : 0))) != 0 ? 1 : 0 }
        c.outer = bit(x, false) | bit(x, true) << 1 | bit(thin, false) << 2 | bit(thin, true) << 3 | bit(z, flip) << 4 | bit(z, !flip) << 5
        c.half = float3(h[x], h[thin], h[z])
        c.rot = simd_normalize(c.rot * simd_quatf(float3x3(ax, ay, az)))
        switch shape {
        case .board:
            // (A post stays a post; a thick block of wood splits down to the size of timber.)
            c.half.y = Swift.min(c.half.y, 0.07)
            c.half.z = Swift.min(c.half.z, 0.12)
        case .sheet:
            // As far as it buckles.
            c.half.y = Swift.max(0.02, Swift.min(c.half.x, c.half.z) * 0.32)
        default: break
        }
    }

    /// A car going up: its panels, torn off and buckled, lying about round it a while.
    func throwPanels(from c: float3) {
        var rng = SplitMix(UInt64(c.x.bitPattern) << 32 ^ UInt64(c.z.bitPattern))
        let info = UInt32(CityMat.steel.rawValue) | UInt32(CityTint.tar) << 8, core = Game.brokenInside(.steel, 0)
        for _ in 0..<9 {
            let l = 0.12 + 0.5 * rng.float() * rng.float()
            var q = piece(at: c + float3(rng.range(-0.9, 0.9), rng.range(0.1, 0.8), rng.range(-0.9, 0.9)), half: float3(l, 0.02, l * rng.range(0.4, 0.8)),
                          rng.chance(0.6) ? info : core, core, outer: 0, from: c, kick: 1.9, rng: &rng)
            q.shape = .sheet
            q.half.y = Swift.max(0.02, q.half.z * 0.3)
            q.outer = 12
            collapse.debris.append(q)
        }
        if collapse.debris.count > Game.maxDebris { collapse.debris.removeFirst(collapse.debris.count - Game.maxDebris) }
    }
}
