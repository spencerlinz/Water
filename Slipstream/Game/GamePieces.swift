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

    /// A piece breaking: it bursts into its boards, panels or lumps, which fly out and tumble and lie where they land
    /// (`pieceDebrisLinger`), with a puff of dust or splinters and the sound of it. Returns how long until they land.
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
            let hub = float2(center.x, center.z)
            // Its own boxes, or for a prop that is a piece by itself, what is round it.
            var boxes: [(AABB, CityMat, UInt8)] = (boxesOf[id] ?? []).compactMap { i in
                let box = city.boxes[Int(i)]
                return box.part == id ? (box.aabb, box.mat, box.tint) : nil
            }
            if boxes.isEmpty { boxes = [(r, mat, 0)] }
            // How big what it breaks into is: boards, panels, lumps.
            let piece: Float = sound == .wood ? 0.45 : sound == .metal ? 0.9 : 0.5
            let total = Swift.max(6, Swift.min(60, Int(8 + volume * 6)))
            let biggest = boxes.map { b -> Float in let q = b.0.max - b.0.min; return q.x * q.y * q.z }.reduce(0, +)
            for (box, bm, tint) in boxes {
                let size = box.max - box.min
                guard size.x > 0.02, size.y > 0.02, size.z > 0.02 else { continue }
                // Its share of the pieces, by how much of it it is.
                let share = Swift.max(1, Int((Float(total) * size.x * size.y * size.z / Swift.max(biggest, 1e-3)).rounded()))
                var n = SIMD3<Int>(Swift.max(1, Int((size.x / piece).rounded(.up))), Swift.max(1, Int((size.y / piece).rounded(.up))),
                                   Swift.max(1, Int((size.z / piece).rounded(.up))))
                while n.x * n.y * n.z > share && (n.x > 1 || n.y > 1 || n.z > 1) {
                    if n.x >= n.y && n.x >= n.z { n.x -= 1 } else if n.y >= n.z { n.y -= 1 } else { n.z -= 1 }
                }
                let info = UInt32(bm.rawValue) | UInt32(tint) << 8
                let core = Game.rubbleCore(bm)
                let cell = size / float3(Float(n.x), Float(n.y), Float(n.z))
                for k in 0..<n.z {
                    for j in 0..<n.y {
                        for i in 0..<n.x {
                            let c = box.min + cell * (float3(Float(i), Float(j), Float(k)) + 0.5)
                            // A board is long and thin, a panel wide and thin; a lump about as it was cut.
                            var half = cell * 0.5 * float3(rng.range(0.85, 0.98), rng.range(0.85, 0.98), rng.range(0.85, 0.98))
                            switch sound {
                            case .wood:
                                let along = rng.int(3)
                                for a in 0..<3 where a != along { half[a] = Swift.min(half[a], rng.range(0.03, 0.09)) }
                                half[along] = Swift.max(half[along], rng.range(0.18, 0.4))
                            case .metal:
                                let thin = rng.int(3)
                                half[thin] = Swift.min(half[thin], rng.range(0.02, 0.05))
                            case .stone, .glass:
                                break
                            }
                            var outer: UInt8 = 0
                            if i == 0 { outer |= 1 }
                            if i == n.x - 1 { outer |= 2 }
                            if j == 0 { outer |= 4 }
                            if j == n.y - 1 { outer |= 8 }
                            if k == 0 { outer |= 16 }
                            if k == n.z - 1 { outer |= 32 }
                            // Out from its middle, and up: harder for the light things.
                            var away = float3(c.x - center.x, 0, c.z - center.z)
                            away = length(away) > 0.05 ? normalize(away) : float3(cos(rng.range(0, 2 * .pi)), 0, sin(rng.range(0, 2 * .pi)))
                            let kick: Float = sound == .wood ? 1.25 : sound == .metal ? 0.8 : 0.9
                            let vel = (away * rng.range(1.2, 4.2) + float3(rng.range(-0.8, 0.8), rng.range(1.5, 4.5), rng.range(-0.8, 0.8))) * kick
                            let spin = float3(rng.range(-7, 7), rng.range(-5, 5), rng.range(-7, 7)) * (sound == .stone ? 0.6 : 1)
                            let rot = simd_quatf(angle: rng.range(0, 0.3), axis: normalize(float3(rng.range(-1, 1), 1, rng.range(-1, 1))))
                            var chunk = DebrisChunk(pos: c, half: half, vel: vel, rot: rot, spin: spin, origin: c, info: info, core: core, outer: outer,
                                                    floor: world.groundHeight(at: c, radius: 0.2), sampledAt: float2(c.x, c.z), hub: hub)
                            chunk.linger = Game.pieceDebrisLinger
                            collapse.debris.append(chunk)
                        }
                    }
                }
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
                                             floor: world.groundHeight(at: at, radius: 0) + 0.02, solid: true))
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
}
