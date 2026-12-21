import simd

// What a side can buy for one of its own buy stations in Downpour (sold at the station itself, `DownpourShop.swift`), and
// for the rest of the match:
//
// - A shield (`Downpour.shieldPrice`): a dome over the station that never comes down. Nothing harms across it, either
//   way: no shot, blast or blow from outside reaches anyone in it, and nobody in it can fight from it (`bubbleTakes`,
//   `hurtByMech`). No enemy gets in: anyone of the other side, on foot or in a mech, is pushed back out of it. A side's
//   shielded station is always clear to come back in at (`downpourSpawnStation`). A safe place.
// - Hired guns (`Downpour.spawnerPrice`): the station sends out `gruntsPerSpawner` of the side's hired guns, one every
//   `spawnerEvery` seconds, each back there `gruntRespawn` after it falls, to walk the nearest street at the enemy. No
//   hired guns come otherwise: each side's dozen wait off the map until a station of its own is paying them.
//
// Which stations are shielded and hiring goes to clients with every snapshot (`DownpourNet`), by their place in the
// royale's list of stations (the map's own, then the planted ones in the order they were planted, on every Mac).

extension Downpour {
    /// The shield: its price and how far its dome reaches from the station's foot.
    static let shieldPrice = 6000
    static let shieldRadius: Float = 9
    /// Hired guns: the price, how many one station keeps out at once, and how soon it sends the next while it has fewer.
    static let spawnerPrice = 3000
    static let gruntsPerSpawner = 4
    static let spawnerEvery: Float = 2.5
    /// How many of a side's stations can hire at once: as many as its hired guns go round.
    static var spawnersPerSide: Int { gruntsPerSide / gruntsPerSpawner }
    /// Where the hired guns not yet hired wait: well under the map, out of sight and reach.
    static let benchDepth: Float = -400
}

extension Game {
    /// The place in the royale's list of the station `s` is at, if any (one of their side's, in Downpour).
    func stationIndex(near s: Soldier) -> Int? {
        guard let r = royale, let st = buyStation(near: s) else { return nil }
        return r.stations.firstIndex { $0.pos == st.pos && $0.yaw == st.yaw }
    }

    /// The shielded station whose dome holds `q`, if any.
    func stationShield(at q: float3) -> Int? {
        guard let r = royale, let d = r.downpour, !d.shields.isEmpty else { return nil }
        for i in d.shields.sorted() where i < r.stations.count && length(q - r.stations[i].pos) < Downpour.shieldRadius { return i }
        return nil
    }

    /// Whether a station's shield stands between a blow from `origin` and what it would strike at `q`: one is in a dome
    /// the other isn't in. The dome lights up where it was struck. On the host.
    func shieldBlocks(_ q: float3, from origin: float3) -> Bool {
        guard let r = royale, let d = r.downpour, !d.shields.isEmpty else { return false }
        let a = stationShield(at: q), b = stationShield(at: origin)
        guard a != b, let i = a ?? b, i < r.stations.count else { return false }
        let c = r.stations[i].pos
        // Where it meets the dome: coming in from outside, or going out from inside.
        let inside = a != nil ? q : origin, outside = a != nil ? origin : q
        let to = inside - outside, len = length(to)
        let dir = len > 1e-3 ? to / len : float3(0, 1, 0)
        let face = raySphere(origin: outside, dir: dir, center: c, r: Downpour.shieldRadius).map { outside + dir * $0 } ?? inside
        shieldStruck(d, i, at: face)
        return true
    }

    /// A station's dome struck at `p`: a ring of light spreading from there, and a ping.
    func shieldStruck(_ d: DownpourState, _ i: Int, at p: float3) {
        guard let r = royale, i < r.stations.count else { return }
        let off = p - r.stations[i].pos
        let dir = length(off) > 0.1 ? normalize(off) : float3(0, 1, 0)
        d.shieldPings.removeAll { time - $0.born > Mech.bubblePingTime }
        if d.shieldPings.contains(where: { $0.station == i && time - $0.born < 0.07 && dot($0.dir, dir) > 0.998 }) { return }
        if d.shieldPings.count < 48 { d.shieldPings.append((i, dir, time)) }
        onSound?(.wallPing(p))
    }

    /// Each step: the other side kept out of every shielded station's dome, on foot and in mechs. On the host for all, and
    /// on a client for its own player (and their mech), so they aren't drawn in and snapped back out.
    func keepOutOfShields(_ r: RoyaleState, _ d: DownpourState) {
        guard !d.shields.isEmpty else { return }
        for i in d.shields.sorted() where i < r.stations.count {
            let st = r.stations[i]
            let side = stationSide(st)
            let c = float2(st.pos.x, st.pos.z)
            // Pushed out across the ground, to just outside; nothing more of their way in.
            func out(_ p: inout float3, _ v: inout float3, reach: Float) {
                guard abs(p.y - st.pos.y) < Downpour.shieldRadius + 2 else { return }
                let off = float2(p.x, p.z) - c, dist = length(off)
                guard dist < reach else { return }
                let away = dist > 0.01 ? off / dist : float2(side == 0 ? 1 : -1, 0)
                let edge = c + away * reach
                p.x = edge.x
                p.z = edge.y
                let inward = dot(float2(v.x, v.z), away)
                if inward < 0 {
                    v.x -= away.x * inward
                    v.z -= away.y * inward
                }
            }
            for s in soldiers where s.alive && s.squad != side && s.mechID == nil && !s.kit.aboard {
                guard role != .client || s === player else { continue }
                out(&s.pos, &s.vel, reach: Downpour.shieldRadius + 0.4)
            }
            for m in mechs where m.landed && !m.wrecked && m.squad != side {
                guard role != .client || (player.map { m.pilot == $0.id } ?? false) else { continue }
                out(&m.pos, &m.vel, reach: Downpour.shieldRadius + m.spec.radius)
            }
        }
    }

    // MARK: hired guns

    /// A hired gun not hired yet: off the map, down and out of sight, until a station sends it out.
    func benchGrunt(_ s: Soldier) {
        s.alive = false
        s.health = 0
        s.deadFor = 1000
        s.pos = float3(0, Downpour.benchDepth, 0)
        s.vel = .zero
    }

    /// Whether a soldier is a hired gun waiting off the map (not drawn).
    func gruntBenched(_ s: Soldier) -> Bool { s.npc && !s.alive && downpourMode && s.pos.y < Downpour.benchDepth * 0.5 }

    /// Each step of the fight: every hiring station sends out the next of its side's hired guns not yet out, while it has
    /// fewer than `gruntsPerSpawner`. On the host.
    func fillSpawners(_ r: RoyaleState, _ d: DownpourState, dt: Float) {
        guard !d.spawners.isEmpty else { return }
        for i in d.spawners.sorted() where i < r.stations.count {
            let t = d.spawnerT[i, default: 0] - dt
            d.spawnerT[i] = Swift.max(t, 0)
            guard t <= 0 else { continue }
            guard d.gruntHome.values.filter({ $0 == i }).count < Downpour.gruntsPerSpawner else { continue }
            let side = stationSide(r.stations[i])
            guard let g = soldiers.first(where: { $0.npc && $0.squad == side && !$0.alive && d.gruntHome[$0.id] == nil && d.gruntBack[$0.id] == nil })
            else { continue }
            d.gruntHome[g.id] = i
            downpourGruntIn(g, d)
            onNetEvent?(.respawn(soldier: UInt8(clamping: g.id)))
            d.spawnerT[i] = Downpour.spawnerEvery
        }
    }

    /// How many of a side's stations are hiring.
    func spawnerCount(_ d: DownpourState, side: Int) -> Int {
        guard let r = royale else { return 0 }
        return d.spawners.filter { $0 < r.stations.count && stationSide(r.stations[$0]) == side }.count
    }

    // MARK: buying

    /// The shop's rows for the station they are at: its shield and its hired guns.
    func downpourStationRows(_ s: Soldier) -> [RoyaleShopRow] {
        guard let d = royale?.downpour, let i = stationIndex(near: s) else { return [] }
        var rows: [RoyaleShopRow] = []
        let shielded = d.shields.contains(i)
        rows.append(RoyaleShopRow(item: .stationShield, name: "STATION SHIELD", price: Downpour.shieldPrice,
                                  note: shielded ? "This station is shielded for the rest of the match."
                                      : "A dome over this station that never comes down: nothing gets through it either way, and no enemy gets in. A safe place to come back in.",
                                  available: !shielded, code: RoyaleShopItem.stationShield.rawValue))
        let hiring = d.spawners.contains(i)
        let full = spawnerCount(d, side: s.squad) >= Downpour.spawnersPerSide
        rows.append(RoyaleShopRow(item: .gruntSpawner, name: "HIRED GUNS", price: Downpour.spawnerPrice,
                                  note: hiring ? "Hired guns come out of this station, \(Downpour.gruntsPerSpawner) at a time."
                                      : full ? "Your side is paying all the hired guns it has, at \(Downpour.spawnersPerSide) stations."
                                      : "\(Downpour.gruntsPerSpawner) hired guns come out of this station for the rest of the match, back \(Int(Downpour.gruntRespawn)) s after they fall, and walk at the enemy. None come otherwise.",
                                  available: !hiring && !full, code: RoyaleShopItem.gruntSpawner.rawValue))
        return rows
    }

    /// Buys a shield or hired guns for the station they are at. On the host.
    func buyForStation(_ item: RoyaleShopItem, _ s: Soldier) -> Bool {
        guard let r = royale, let d = r.downpour, d.phase == .fight, let i = stationIndex(near: s) else { return false }
        switch item {
        case .stationShield:
            guard !d.shields.contains(i) else { return false }
            d.shields.insert(i)
            let c = r.stations[i].pos
            effects.addLight(c + float3(0, 3, 0), color: HUD.downpourSide(s.squad).rgb3 * 8, radius: Downpour.shieldRadius * 3, life: 0.8)
            d.log.append(String(format: "%.0fs: %@ shields a station at %.0f, %.0f", d.clock, s.name, c.x, c.z))
            return true
        case .gruntSpawner:
            guard !d.spawners.contains(i), spawnerCount(d, side: s.squad) < Downpour.spawnersPerSide else { return false }
            d.spawners.insert(i)
            d.spawnerT[i] = 0
            d.log.append(String(format: "%.0fs: %@ hires guns at the station at %.0f, %.0f", d.clock, s.name, r.stations[i].pos.x, r.stations[i].pos.z))
            return true
        default:
            return false
        }
    }

    /// For a bot: a station of its side within `reach` to buy hired guns at, or a shield for, that hasn't them yet.
    func stationToUpgrade(_ s: Soldier, _ item: RoyaleShopItem, within reach: Float) -> BuyStation? {
        guard let r = royale, let d = r.downpour, d.phase == .fight else { return nil }
        if item == .gruntSpawner && spawnerCount(d, side: s.squad) >= Downpour.spawnersPerSide { return nil }
        let have = item == .stationShield ? d.shields : d.spawners
        return r.stations.indices
            .filter { !have.contains($0) && stationSide(r.stations[$0]) == s.squad
                && length(float2(r.stations[$0].pos.x - s.pos.x, r.stations[$0].pos.z - s.pos.z)) < reach }
            .min { length(r.stations[$0].pos - s.pos) < length(r.stations[$1].pos - s.pos) }
            .map { r.stations[$0] }
    }
}

extension Presenter {
    /// Each shielded station's dome: a faint lattice of its side's colour, always there, and a ring of light spreading
    /// from each blow it stops.
    func addStationShields(_ f: RenderFrame, _ r: RoyaleState, eye: float3) {
        guard let d = r.downpour, !d.shields.isEmpty else { return }
        let R = Downpour.shieldRadius
        for i in d.shields.sorted() where i < r.stations.count {
            let st = r.stations[i]
            guard length(st.pos - eye) < 400 else { continue }
            let side = game.stationSide(st)
            let tint = HUD.downpourSide(side)
            let c = st.pos
            let breathe = 0.8 + 0.2 * sin(f.time * 1.7 + Float(i))
            let line = float4(tint.x, tint.y, tint.z, 0) * 0.55 * breathe
            func at(_ around: Float, _ rise: Float) -> float3 { c + float3(cos(around) * cos(rise), sin(rise), sin(around) * cos(rise)) * R }
            let spin = f.time * 0.05
            for rise: Float in [0.02, 0.35, 0.7, 1.05, 1.35] {
                let n = 36
                for j in 0..<n {
                    let a0 = Float(j) / Float(n) * 2 * .pi + spin, a1 = Float(j + 1) / Float(n) * 2 * .pi + spin
                    addBeamQuad(f, from: at(a0, rise), to: at(a1, rise), width: 0.07, color: line)
                }
            }
            for j in 0..<12 {
                let a = Float(j) / 12 * 2 * .pi + spin
                var prev = at(a, 0.02)
                for s in 1...8 {
                    let q = at(a, 0.02 + Float(s) / 8 * (.pi / 2 - 0.02))
                    addBeamQuad(f, from: prev, to: q, width: 0.07, color: line)
                    prev = q
                }
            }
            f.lights.append(DynamicLight(position: c + float3(0, R * 0.6, 0), radius: R * 1.6, color: tint.rgb3 * 0.6 * breathe))
            // Each blow it stopped: a ring over it from the spot.
            for ping in d.shieldPings where ping.station == i {
                let t = game.time - ping.born
                guard t >= 0, t < Mech.bubblePingTime else { continue }
                let n = ping.dir
                let t1 = normalize(cross(abs(n.y) < 0.95 ? float3(0, 1, 0) : float3(1, 0, 0), n)), t2 = cross(n, t1)
                func on(_ a: Float, _ reach: Float) -> float3 {
                    let th = reach / R
                    return c + (n * cos(th) + (t1 * cos(a) + t2 * sin(a)) * sin(th)) * (R + 0.05)
                }
                let k = (1 - t / Mech.bubblePingTime) * (1 - t / Mech.bubblePingTime)
                let radius = Swift.min(0.5 + t * Mech.bubblePingSpeed * 0.5, R * 1.4), inner = Swift.max(0, radius - 0.6)
                let ring = tint.rgb3 * 2.4 * k
                let sides = 28
                for j in 0..<sides {
                    let a0 = Float(j) / Float(sides) * 2 * .pi, a1 = Float(j + 1) / Float(sides) * 2 * .pi
                    func pv(_ q: float3, _ b: Float) -> ParticleVertex {
                        ParticleVertex(px: q.x, py: q.y, pz: q.z, u: 0.5, v: 0.5, mode: 3, r: ring.x * b, g: ring.y * b, b: ring.z * b, a: 0)
                    }
                    let v0 = pv(on(a0, inner), 0.25), v1 = pv(on(a0, radius), 1), v2 = pv(on(a1, radius), 1), v3 = pv(on(a1, inner), 0.25)
                    f.particles.append(contentsOf: [v0, v1, v2, v0, v2, v3])
                }
            }
        }
    }
}

extension SIMD4 where Scalar == Float {
    /// Its colour, without its alpha.
    var rgb3: float3 { float3(x, y, z) }
}
