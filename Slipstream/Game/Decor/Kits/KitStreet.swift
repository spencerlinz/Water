import Foundation
import simd

/// Kit: street. Streets and sidewalks: bus shelters, benches, bollards, planters, street lamps, traffic lights, newspaper boxes, hydrants, bike racks, signs, kiosks.
/// Catalog page: `Docs/decor/kit-street.md`.
///
/// Every piece reserves its own footprint and builds only if it fits. Back at v = 0, facing +v, centred on u = 0 unless
/// the catalog says otherwise. Outdoor flags (solid | small). Thin things (posters, lenses, wires, road paint) aren't solid.
/// The arrangements at the bottom place the pieces along sidewalks, at bus stops, corners, plazas and so on, through
/// the placers of the context they are given.
enum KitStreet: DecorKit {
    static let name = "street"
}

// MARK: - palette and helpers

fileprivate extension KitStreet {
    /// A material and tint: paint on the light `limewash` texture gives clean colours.
    struct Paint {
        let mat: CityMat
        let tint: UInt8
        init(_ m: CityMat, _ t: UInt8) { mat = m; tint = t }
        static let charcoal = Paint(.white, 52)
        static let graphite = Paint(.white, 55)
        static let silver = Paint(.concrete, 51)
        static let white = Paint(.limewash, 0)
        static let cream = Paint(.limewash, 16)
        static let red = Paint(.wagon, 5)
        static let green = Paint(.linen, 9)
        static let teal = Paint(.linen, 53)
        static let blue = Paint(.linen, 48)
        static let yellow = Paint(.linen, 33)
        static let orange = Paint(.linen, 42)
        static let slat = Paint(.floor, 12)
        static let wood = Paint(.wood, 0)
        static let concrete = Paint(.concrete, 7)
        static let darkConcrete = Paint(.concrete, 6)
        static let soil = Paint(.dirt, 0)
        static let leaf = Paint(.lawn, 8)
        static let terracotta = Paint(.roof, 0)
        static let dark = Paint(.metal, 11)
    }

    /// Colours for ads, banners, awnings and the like (tints on limewash).
    static let accents: [UInt8] = [36, 42, 33, 49, 48, 43, 35, 24]
}

fileprivate extension Placer {
    @discardableResult
    func stBox(_ u0: Float, _ u1: Float, _ v0: Float, _ v1: Float, _ y0: Float, _ y1: Float, _ c: KitStreet.Paint,
               solid: Bool = true, shape: CityShape = .box) -> Int {
        box(u0, u1, v0, v1, y0, y1, c.mat, tint: c.tint, solid: solid, shape: shape)
    }

    /// A vertical cylinder (collides as its bounding box). `hidden`: collision only, for a model standing there.
    func stCyl(_ u: Float, _ v: Float, _ r: Float, _ y0: Float, _ y1: Float, _ c: KitStreet.Paint, solid: Bool = true, hidden: Bool = false) {
        box(u - r, u + r, v - r, v + r, y0, y1, c.mat, tint: c.tint, solid: solid, flags: hidden ? CityBox.solid | CityBox.hidden : nil,
            shape: .cylinder)
    }

    /// A rod between two local points given as (u, y, v).
    func stRod(_ u0: Float, _ y0: Float, _ v0: Float, _ u1: Float, _ y1: Float, _ v1: Float, _ r: Float, _ c: KitStreet.Paint, walk: WalkThrough? = nil) {
        beam(float3(u0, y0, v0), float3(u1, y1, v1), radius: r, c.mat, tint: c.tint, walk: walk)
    }

    /// The same spot without the free-space check, for sub-pieces of something that has reserved its whole footprint.
    var stFree: Placer {
        var q = self
        q.area = nil
        return q
    }

    /// A number from where the placer stands, so repeated pieces differ without any random generator.
    var stSeed: Int { Int(abs(origin.x * 3.7 + origin.z * 5.3) * 10) }
}

// MARK: - seating

extension KitStreet {
    /// A slatted park bench with cast-iron ends. `tint` colours the slats (on the wood floor texture).
    @discardableResult
    static func bench(_ p: Placer, length l: Float = 1.8, tint: UInt8 = 12) -> Bool {
        let h = l * 0.5
        guard p.reserve(-h, h, 0, 0.62) else { return false }
        // The scanned steel-and-timber bench, fitted to the length.
        if p.model("street_bench", -h, h, 0, 0.62, height: 0.87, stretch: true, collideTop: 0.46) { return true }
        let wood = Paint(.floor, tint)
        for s: Float in [-1, 1] {
            let u = s * (h - 0.1)
            p.stBox(u - 0.03, u + 0.03, 0.06, 0.56, 0, 0.42, .charcoal)
            p.stBox(u - 0.03, u + 0.03, 0.05, 0.1, 0.42, 0.9, .charcoal)
        }
        p.stBox(-h, h, 0.14, 0.34, 0.42, 0.46, wood)
        p.stBox(-h, h, 0.37, 0.57, 0.42, 0.46, wood)
        p.stBox(-h + 0.03, h - 0.03, 0.1, 0.13, 0.56, 0.66, wood)
        p.stBox(-h + 0.03, h - 0.03, 0.1, 0.13, 0.72, 0.82, wood)
        return true
    }

    /// A backless slab bench on two plinths; `timber` lays three planks on the slab.
    @discardableResult
    static func concreteBench(_ p: Placer, length l: Float = 2.0, timber: Bool = true) -> Bool {
        let h = l * 0.5
        guard p.reserve(-h, h, 0, 0.56) else { return false }
        p.stBox(-h + 0.15, -h + 0.5, 0.05, 0.5, 0, 0.34, .darkConcrete)
        p.stBox(h - 0.5, h - 0.15, 0.05, 0.5, 0, 0.34, .darkConcrete)
        p.stBox(-h, h, 0, 0.55, 0.34, timber ? 0.42 : 0.46, .concrete)
        if timber {
            for i in 0..<3 {
                let v0 = 0.04 + Float(i) * 0.17
                p.stBox(-h + 0.04, h - 0.04, v0, v0 + 0.15, 0.42, 0.46, .slat)
            }
        }
        return true
    }

    /// A shelter at a bus stop: roof, back wall with a poster, rails at the ends and a bench. The back is closed
    /// (cover from behind), the front and ends are open. The roof is 2.5 m up: people can climb onto it.
    /// `ad` tints the posters, `accent` the fascia.
    @discardableResult
    static func busShelter(_ p: Placer, width w: Float = 3.2, accent: UInt8 = 48, ad: UInt8 = 36, bench: Bool = true) -> Bool {
        let h = w * 0.5
        guard p.reserve(-h - 0.15, h + 0.15, 0, 1.7) else { return false }
        for s: Float in [-1, 1] {
            let u = s * (h - 0.05)
            p.stBox(u - 0.04, u + 0.04, 0.03, 0.11, 0, 2.4, .charcoal)
            p.stBox(u - 0.04, u + 0.04, 1.4, 1.48, 0, 2.4, .charcoal)
            // Rail along the end.
            p.stRod(u, 1.0, 0.07, u, 1.0, 1.44, 0.02, .silver)
        }
        p.stBox(-h - 0.12, h + 0.12, -0.05, 1.62, 2.4, 2.52, .charcoal)
        p.stBox(-h - 0.12, h + 0.12, 1.62, 1.7, 2.24, 2.52, Paint(.linen, accent))
        // The back: kick panel, then the lit poster frame.
        p.stBox(-h + 0.09, h - 0.09, 0.03, 0.12, 0.1, 0.9, .charcoal)
        p.stBox(-h + 0.09, h - 0.09, 0.03, 0.24, 0.9, 2.3, .graphite)
        p.stBox(-h + 0.16, h - 0.16, 0.24, 0.255, 0.97, 2.23, Paint(.linen, ad), solid: false)
        p.stBox(-h + 0.16, h - 0.16, 0.0, 0.03, 0.97, 2.23, Paint(.linen, ad), solid: false)
        if bench {
            let b = h - 0.55
            p.stBox(-b, b, 0.3, 0.62, 0.43, 0.47, .slat)
            p.stBox(-b + 0.1, -b + 0.16, 0.35, 0.57, 0, 0.43, .charcoal)
            p.stBox(b - 0.16, b - 0.1, 0.35, 0.57, 0, 0.43, .charcoal)
        }
        return true
    }

    /// A cafe table with chairs (2 or 4) and an optional umbrella over it. Footprint is the chairs; the umbrella is above heads.
    @discardableResult
    static func cafeTable(_ p: Placer, seats: Int = 4, umbrella: Bool = true, tint: UInt8 = 42) -> Bool {
        guard p.reserve(-0.95, 0.95, 0, 1.9) else { return false }
        let c: Float = 0.95
        p.stCyl(0, c, 0.2, 0, 0.04, .charcoal)
        p.stCyl(0, c, 0.03, 0.04, 0.7, .charcoal)
        p.stCyl(0, c, 0.36, 0.7, 0.745, Paint(.linen, tint))
        // Chairs: on the front and back for two, all four for four.
        let spots: [(Float, Float, Int)] = seats >= 4 ? [(0, c - 0.62, 0), (0, c + 0.62, 2), (-0.62, c, 1), (0.62, c, 3)]
                                                      : [(0, c - 0.62, 0), (0, c + 0.62, 2)]
        for (u, v, face) in spots {
            p.stBox(u - 0.2, u + 0.2, v - 0.2, v + 0.2, 0.43, 0.47, .slat)
            p.stCyl(u, v, 0.03, 0, 0.43, .charcoal)
            // The chair's back is on the side away from the table.
            let du: Float = face == 1 ? -0.2 : (face == 3 ? 0.2 : 0)
            let dv: Float = face == 0 ? -0.2 : (face == 2 ? 0.2 : 0)
            if du == 0 {
                p.stBox(u - 0.2, u + 0.2, v + dv - 0.02, v + dv + 0.02, 0.47, 0.88, Paint.charcoal)
            } else {
                p.stBox(u + du - 0.02, u + du + 0.02, v - 0.2, v + 0.2, 0.47, 0.88, .charcoal)
            }
        }
        if umbrella {
            p.stCyl(0, c, 0.025, 0.745, 2.3, .silver, solid: false)
            p.stBox(-1.1, 1.1, c - 1.1, c + 1.1, 2.1, 2.55, Paint(.linen, tint), solid: false, shape: .pyramid)
        }
        return true
    }

    // MARK: - bollards, planters, trees

    /// One or more bollards in a row along u, `spacing` apart (1.3 m leaves a gap people can pass but cars can't).
    /// `heavy` makes squat concrete anti-vehicle posts 0.4 m across.
    @discardableResult
    static func bollard(_ p: Placer, count: Int = 1, spacing: Float = 1.3, heavy: Bool = false) -> Bool {
        let n = max(1, count)
        let r: Float = heavy ? 0.2 : 0.09
        let h: Float = heavy ? 0.85 : 0.95
        let half = Float(n - 1) * spacing * 0.5
        guard p.reserve(-half - r, half + r, 0, r * 2) else { return false }
        for i in 0..<n {
            let u = -half + Float(i) * spacing
            p.dressed(Dressing(heavy ? "dr_bollard_heavy" : "dr_bollard", u, r, paint: DressPaint.black)) {
                if heavy {
                    p.stCyl(u, r, r, 0, h, .concrete)
                    p.stCyl(u, r, r + 0.008, 0.55, 0.68, .yellow, solid: false)
                } else {
                    p.stCyl(u, r, r, 0, h, .charcoal)
                    p.stCyl(u, r, r + 0.008, h - 0.22, h - 0.14, .white, solid: false)
                    p.stBox(u - r, u + r, r - r, r + r, h, h + 0.05, .graphite, solid: false, shape: .dome)
                }
            }
        }
        return true
    }

    enum PlanterPlants { case shrubs, flowers, grass }

    /// A concrete trough planter, 0.7 m high (waist-high cover) with soil and plants (soft, not solid).
    @discardableResult
    static func planterBox(_ p: Placer, length l: Float = 2.4, depth d: Float = 0.9, height ht: Float = 0.7,
                           plants: PlanterPlants = .shrubs, tint: UInt8 = 7) -> Bool {
        let h = l * 0.5
        guard p.reserve(-h, h, 0, d) else { return false }
        p.dressed(Dressing("dr_planter", scale: float3(l / 2.4, ht / 0.7, d / 0.9))) {
            p.stBox(-h, h, 0, d, 0, ht, Paint(.concrete, tint))
            p.stBox(-h + 0.1, h - 0.1, 0.1, d - 0.1, ht, ht + 0.03, .soil, solid: false)
        }
        let n = max(1, Int(l / 0.85))
        let step = (l - 0.2) / Float(n)
        let cols: [UInt8] = [36, 33, 42, 43]
        for i in 0..<n {
            let u = -h + 0.1 + step * (Float(i) + 0.5)
            let vc = d * 0.5
            switch plants {
            case .shrubs:
                p.stBox(u - 0.4, u + 0.4, vc - 0.38, vc + 0.38, ht, ht + 0.6, .leaf, solid: false, shape: .dome)
            case .flowers:
                p.stBox(u - 0.36, u + 0.36, vc - 0.3, vc + 0.3, ht, ht + 0.26, .leaf, solid: false, shape: .dome)
                for k in 0..<4 {
                    let c = cols[(p.stSeed + i + k) % cols.count]
                    let du: Float = (k % 2 == 0 ? -0.2 : 0.2), dv: Float = (k < 2 ? -0.14 : 0.14)
                    p.stBox(u + du - 0.1, u + du + 0.1, vc + dv - 0.1, vc + dv + 0.1, ht + 0.2, ht + 0.4 + Float(k % 3) * 0.04, Paint(.linen, c), solid: false)
                }
            case .grass:
                p.stBox(u - 0.35, u + 0.35, vc - 0.32, vc + 0.32, ht, ht + 0.7, Paint(.lawn, 3), solid: false, shape: .dome)
            }
        }
        return true
    }

    /// A trough with a clipped hedge: 1.3 m tall in all, solid chest-high cover that blocks sight lines.
    @discardableResult
    static func hedgePlanter(_ p: Placer, length l: Float = 2.4) -> Bool {
        let h = l * 0.5
        guard p.reserve(-h, h, 0, 0.85) else { return false }
        p.stBox(-h, h, 0, 0.85, 0, 0.5, .darkConcrete)
        p.stBox(-h + 0.06, h - 0.06, 0.1, 0.75, 0.5, 1.28, .leaf)
        p.stBox(-h + 0.2, h - 0.2, 0.2, 0.65, 1.28, 1.4, .leaf, solid: false, shape: .dome)
        return true
    }

    /// A terracotta pot with a shrub; `large` is a 0.9 m pot with a small tree-sized plant (waist-high).
    @discardableResult
    static func flowerPot(_ p: Placer, large: Bool = false) -> Bool {
        let r: Float = large ? 0.45 : 0.28
        guard p.reserve(-r, r, 0, r * 2) else { return false }
        let ph: Float = large ? 0.8 : 0.5
        p.stCyl(0, r, r, 0, ph, .terracotta)
        p.stCyl(0, r, r + 0.03, ph - 0.1, ph, .terracotta)
        p.stCyl(0, r, r - 0.04, ph, ph + 0.02, .soil, solid: false)
        let big: Float = large ? 1.5 : 0.8
        p.stBox(-r * 1.3, r * 1.3, r - r * 1.3, r + r * 1.3, ph, ph + big, .leaf, solid: false, shape: .dome)
        return true
    }

    /// A street tree in a grate: solid trunk, canopy from 2.6 m up (not solid, you walk under it). `height` is the top.
    @discardableResult
    static func streetTree(_ p: Placer, height ht: Float = 5.2) -> Bool {
        guard p.reserve(-0.6, 0.6, 0, 1.2) else { return false }
        let c: Float = 0.6
        p.stBox(-0.55, 0.55, c - 0.55, c + 0.55, 0, 0.03, .graphite, solid: false)
        p.stCyl(0, c, 0.36, 0.03, 0.045, .soil, solid: false)
        let first = p.b.city.boxes.count
        p.stCyl(0, c, 0.15, 0, ht - 2.2, .wood)
        // A lumpy crown of overlapping domes, two greens.
        let k = ht - 2.6
        let light = Paint(.lawn, 2)
        p.stBox(-1.7, 1.7, c - 1.6, c + 1.6, 2.6, 2.6 + k * 0.62, .leaf, solid: false, shape: .dome)
        p.stBox(0.0, 1.9, c - 0.9, c + 1.3, 2.6 + k * 0.3, 2.6 + k * 0.92, light, solid: false, shape: .dome)
        p.stBox(-1.9, -0.1, c - 1.2, c + 0.9, 2.6 + k * 0.25, 2.6 + k * 0.85, .leaf, solid: false, shape: .dome)
        p.stBox(-0.8, 0.9, c - 0.7, c + 0.8, 2.6 + k * 0.5, 2.6 + k, light, solid: false, shape: .dome)
        p.tree(CityBox.streetTree, since: first)
        return true
    }

    // MARK: - lighting and signals

    /// A modern street light: round pole, mast arm over the road side (+v) and a cobra-head lamp. `double` adds a
    /// second arm behind. `banner` hangs a banner (a tint) on the pole. Pole 6.5 m; the arm and lamp are above heads.
    @discardableResult
    static func streetLamp(_ p: Placer, height h: Float = 6.5, arm: Float = 1.5, double: Bool = false, banner: UInt8? = nil) -> Bool {
        guard p.reserve(-0.25, 0.25, 0, 0.5) else { return false }
        let c: Float = 0.22
        p.streetLight(.lamp, v: c, hinge: 0.5, height: h, arm: float2(0, arm)) {
            p.stCyl(0, c, 0.17, 0, 0.5, .graphite)
            p.stCyl(0, c, 0.065, 0.5, h, .charcoal)
            var arms: [Float] = [1]
            if double { arms.append(-1) }
            for s in arms {
                let end = c + s * arm
                p.stRod(0, h - 0.9, c, 0, h - 0.12, c + s * arm * 0.55, 0.022, .charcoal)
                p.stBox(-0.035, 0.035, min(c, end), max(c, end), h - 0.17, h - 0.1, .charcoal, solid: false)
                let v0 = s > 0 ? end - 0.55 : end - 0.15
                p.stBox(-0.17, 0.17, v0, v0 + 0.7, h - 0.3, h - 0.17, .silver, solid: false)
                p.stBox(-0.13, 0.13, v0 + 0.08, v0 + 0.62, h - 0.32, h - 0.3, .white, solid: false)
            }
            if let b = banner {
                p.stRod(0, h - 1.9, c, 0, h - 1.9, c + 0.7, 0.012, .charcoal)
                p.stBox(-0.012, 0.012, c + 0.1, c + 0.64, h - 3.4, h - 1.9, Paint(.linen, b), solid: false)
            }
        }
        return true
    }

    /// An old-fashioned cast-iron lamp post, 3.8 m, with a globe lantern; `branches` 3 adds side globes.
    @discardableResult
    static func lampPost(_ p: Placer, height h: Float = 3.8, branches: Int = 1) -> Bool {
        guard p.reserve(-0.3, 0.3, 0, 0.6) else { return false }
        let c: Float = 0.3
        p.streetLight(.post, v: c, hinge: 0.85, height: h, arm: branches >= 3 ? float2(0.5, 0) : .zero) {
            p.stCyl(0, c, 0.2, 0, 0.3, .charcoal)
            p.stCyl(0, c, 0.13, 0.3, 0.85, .charcoal)
            p.stCyl(0, c, 0.055, 0.85, h - 0.5, .charcoal)
            p.stCyl(0, c, 0.09, h - 0.55, h - 0.45, .charcoal, solid: false)
            p.stCyl(0, c, 0.15, h - 0.45, h - 0.12, .white, solid: false)
            p.stCyl(0, c, 0.19, h - 0.12, h - 0.06, .charcoal, solid: false)
            p.stBox(-0.12, 0.12, c - 0.12, c + 0.12, h - 0.06, h + 0.2, .charcoal, solid: false, shape: .cone)
            if branches >= 3 {
                p.stRod(-0.5, h - 0.85, c, 0.5, h - 0.85, c, 0.02, .charcoal)
                for s: Float in [-1, 1] {
                    p.stCyl(s * 0.5, c, 0.1, h - 0.82, h - 0.55, .white, solid: false)
                    p.stBox(s * 0.5 - 0.12, s * 0.5 + 0.12, c - 0.12, c + 0.12, h - 0.55, h - 0.4, .charcoal, solid: false, shape: .cone)
                }
            }
        }
        return true
    }

    /// An Austin moonlight tower: a lattice mast with a ring of lamps on top (default 16 m; the real ones are 50 m).
    /// Footprint 2.8 m square; four solid footings, the lattice is see-through and not solid. Costs about 50 elements.
    @discardableResult
    static func moonlightTower(_ p: Placer, height ht: Float = 16) -> Bool {
        let c: Float = 1.4
        guard p.reserve(-1.4, 1.4, 0, 2.8) else { return false }
        p.streetLight(.tower, v: c, hinge: 0.8, height: ht) {
            let hb: Float = 1.1, htop: Float = 0.35
            let steel = Paint.graphite
            let corners: [(Float, Float)] = [(-1, -1), (1, -1), (1, 1), (-1, 1)]
            for (sx, sz) in corners {
                p.stBox(sx * hb - 0.2, sx * hb + 0.2, c + sz * hb - 0.2, c + sz * hb + 0.2, 0, 0.8, .darkConcrete)
                p.stRod(sx * hb, 0.8, c + sz * hb, sx * htop, ht, c + sz * htop, 0.05, steel)
            }
            let levels = 4
            for i in 1...levels {
                let f = Float(i) / Float(levels)
                let y = ht * f, hf = hb + (htop - hb) * f
                let yp = ht * (f - 1 / Float(levels)), hp = hb + (htop - hb) * (f - 1 / Float(levels))
                for k in 0..<4 {
                    let (ax, az) = corners[k], (bx, bz) = corners[(k + 1) % 4]
                    p.stRod(ax * hf, y, c + az * hf, bx * hf, y, c + bz * hf, 0.025, steel)
                    // A diagonal brace on each face of the section.
                    if k % 2 == 0 {
                        p.stRod(ax * hp, yp, c + az * hp, bx * hf, y, c + bz * hf, 0.02, steel)
                    } else {
                        p.stRod(bx * hp, yp, c + bz * hp, ax * hf, y, c + az * hf, 0.02, steel)
                    }
                }
            }
            p.stRod(0, ht - 0.5, c, 0, ht + 2.4, c, 0.04, steel)
            p.stCyl(0, c, 0.75, ht - 0.2, ht - 0.12, .charcoal, solid: false)
            for k in 0..<6 {
                let a = Float(k) * Float.pi / 3
                let u = cos(a) * 0.6, v = c + sin(a) * 0.6
                p.stBox(u - 0.14, u + 0.14, v - 0.14, v + 0.14, ht - 0.12, ht + 0.3, .white, solid: false)
            }
            p.stCyl(0, c, 0.35, ht + 0.3, ht + 0.4, .charcoal, solid: false)
        }
        return true
    }

    /// A traffic signal on a pole with a mast arm reaching `arm` m toward +v over the road (above 4.5 m, so the
    /// footprint is just the pole), two signal heads on the arm and a pedestrian signal with its button on the pole.
    @discardableResult
    static func trafficLight(_ p: Placer, arm: Float = 5.0) -> Bool {
        guard p.reserve(-0.3, 0.3, 0, 0.6) else { return false }
        let c: Float = 0.26
        p.streetLight(.signal, v: c, hinge: 0.4, height: 6, arm: float2(0, arm)) {
            p.stCyl(0, c, 0.2, 0, 0.4, .graphite)
            p.stCyl(0, c, 0.09, 0.4, 6.0, .charcoal)
            p.stCyl(0, c, 0.12, 6.0, 6.08, .graphite, solid: false)
            p.stBox(-0.05, 0.05, c, c + arm, 5.5, 5.62, .charcoal, solid: false)
            p.stRod(0, 4.9, c, 0, 5.55, c + arm * 0.4, 0.03, .charcoal)
            let heads: [Float] = [c + arm * 0.45, c + arm - 0.5]
            for v in heads {
                p.stBox(-0.17, 0.17, v - 0.16, v + 0.16, 4.5, 5.5, .charcoal, solid: false)
                p.stBox(-0.185, 0.185, v - 0.1, v + 0.1, 5.2, 5.4, .red, solid: false)
                p.stBox(-0.185, 0.185, v - 0.1, v + 0.1, 4.95, 5.12, Paint(.linen, 33), solid: false)
                p.stBox(-0.185, 0.185, v - 0.1, v + 0.1, 4.62, 4.84, Paint(.linen, 35), solid: false)
            }
            // Pedestrian signal and button on the street side of the pole.
            p.stBox(-0.17, 0.17, c + 0.1, c + 0.2, 2.5, 2.9, .charcoal, solid: false)
            p.stBox(-0.11, 0.11, c + 0.2, c + 0.21, 2.58, 2.82, .orange, solid: false)
            p.stBox(-0.04, 0.04, c + 0.09, c + 0.14, 1.05, 1.2, .silver, solid: false)
        }
        return true
    }

    /// A small pedestrian signal pole (3 m) with a signal head on both faces and a button. For crossings mid-block.
    @discardableResult
    static func pedSignal(_ p: Placer) -> Bool {
        guard p.reserve(-0.25, 0.25, 0, 0.5) else { return false }
        let c: Float = 0.2
        p.streetLight(.walker, v: c, hinge: 0.15, height: 3) {
            p.stCyl(0, c, 0.1, 0, 0.15, .graphite)
            p.stCyl(0, c, 0.055, 0.15, 3.0, .charcoal)
            p.stBox(-0.17, 0.17, c - 0.1, c + 0.1, 2.4, 2.85, .charcoal, solid: false)
            p.stBox(-0.11, 0.11, c - 0.115, c + 0.115, 2.5, 2.74, .orange, solid: false)
            p.stBox(-0.04, 0.04, c + 0.05, c + 0.1, 1.05, 1.2, .silver, solid: false)
        }
        return true
    }

    /// A tall wooden utility pole (9.5 m) with two crossarms, three insulators and a transformer can. `toward` is the
    /// local (u, v) offset of the next pole (same facing): three wires are strung to it, with a sag.
    @discardableResult
    static func utilityPole(_ p: Placer, toward: float2? = nil) -> Bool {
        guard p.reserve(-0.35, 0.35, 0, 0.7) else { return false }
        let c: Float = 0.35
        // A scanned pole (three fittings: transformer, fuses, plain), its crossarm across the line like the box one's.
        let kinds = ["power_pole_b", "power_pole_a", "power_pole_c"]
        if p.placeModel(kinds[p.modelSeed % 3], 0, c, turn: 1) {
            p.stCyl(0, c, 0.14, 0, 9.5, .wood, solid: true, hidden: true)
            if let t = toward { poleWires(p, toward: t) }
            return true
        }
        p.stCyl(0, c, 0.14, 0, 9.5, .wood)
        p.stBox(-0.06, 0.06, c - 0.9, c + 0.9, 8.8, 8.93, .wood, solid: false)
        p.stBox(-0.06, 0.06, c - 0.6, c + 0.6, 8.15, 8.27, .wood, solid: false)
        for dv: Float in [-0.8, 0, 0.8] {
            p.stCyl(0, c + dv, 0.04, 8.93, 9.1, .silver, solid: false)
        }
        p.stCyl(0.3, c, 0.2, 7.5, 8.35, .silver, solid: false)
        p.stCyl(0.3, c, 0.05, 8.35, 8.45, .graphite, solid: false)
        p.stBox(-0.03, 0.03, c - 0.14, c + 0.14, 5.6, 5.9, .charcoal, solid: false)
        if let t = toward { poleWires(p, toward: t) }
        return true
    }

    /// Three wires from a pole's insulators to the next pole at local offset `toward` (u, v).
    fileprivate static func poleWires(_ p: Placer, toward t: float2) {
        let c: Float = 0.35
        let sag = min(0.9, length(t) * 0.035)
        for dv: Float in [-0.8, 0, 0.8] {
            p.stRod(0, 9.1, c + dv, t.x * 0.5, 9.1 - sag, c + dv + t.y * 0.5, 0.012, .charcoal, walk: .cable)
            p.stRod(t.x * 0.5, 9.1 - sag, c + dv + t.y * 0.5, t.x, 9.1, c + dv + t.y, 0.012, .charcoal, walk: .cable)
        }
    }

    /// A post clock: iron post with a two-faced clock 3 m up. A landmark for plazas and main streets.
    @discardableResult
    static func postClock(_ p: Placer) -> Bool {
        guard p.reserve(-0.5, 0.5, 0, 0.9) else { return false }
        let c: Float = 0.3
        p.stCyl(0, c, 0.22, 0, 0.35, .graphite)
        p.stCyl(0, c, 0.1, 0.35, 3.0, .charcoal)
        p.stBox(-0.42, 0.42, c - 0.18, c + 0.18, 3.0, 3.85, .charcoal, solid: false)
        for s: Float in [-1, 1] {
            let v = c + s * 0.18
            let v0 = s > 0 ? v : v - 0.012, v1 = s > 0 ? v + 0.012 : v
            p.stBox(-0.33, 0.33, v0, v1, 3.1, 3.75, .cream, solid: false)
            // Hands as rods a little proud of the face.
            let vh = v + s * 0.025
            p.stRod(0, 3.425, vh, 0.0, 3.68, vh, 0.012, .charcoal)
            p.stRod(0, 3.425, vh, 0.2, 3.35, vh, 0.012, .charcoal)
        }
        p.stBox(-0.3, 0.3, c - 0.14, c + 0.14, 3.85, 4.15, .charcoal, solid: false, shape: .pyramid)
        return true
    }

    // MARK: - street furniture

    /// One to three coin-op newspaper boxes side by side (blue, red, yellow...), 1 m high: waist-high cover.
    @discardableResult
    static func newspaperBox(_ p: Placer, count: Int = 1) -> Bool {
        let n = max(1, min(count, 5))
        let w: Float = 0.56
        let total = w * Float(n)
        guard p.reserve(-total * 0.5, total * 0.5, 0, 0.5) else { return false }
        let paints: [Paint] = [.blue, .red, .yellow, .green, .silver]
        for i in 0..<n {
            let u = -total * 0.5 + w * (Float(i) + 0.5)
            let col = paints[(i + p.stSeed) % paints.count]
            p.dressed(Dressing("dr_newsbox", u, paint: DressPaint.news[(i + p.stSeed) % DressPaint.news.count])) {
                p.stBox(u - 0.11, u + 0.11, 0.1, 0.36, 0, 0.2, .charcoal)
                p.stBox(u - 0.26, u + 0.26, 0, 0.44, 0.2, 1.0, col)
                p.stBox(u - 0.27, u + 0.27, -0.01, 0.45, 1.0, 1.04, .charcoal)
                p.stBox(u - 0.19, u + 0.19, 0.44, 0.455, 0.52, 0.9, .charcoal, solid: false)
                p.stBox(u - 0.15, u + 0.15, 0.455, 0.46, 0.6, 0.84, .white, solid: false)
                p.stBox(u - 0.09, u + 0.09, 0.44, 0.465, 0.34, 0.42, .silver, solid: false)
            }
        }
        return true
    }

    /// A fire hydrant, 0.8 m, red with a yellow cap.
    @discardableResult
    static func hydrant(_ p: Placer) -> Bool {
        guard p.reserve(-0.3, 0.3, 0, 0.6) else { return false }
        let c: Float = 0.25
        if p.fitModel([("fire_hydrant", 0), ("fire_hydrant_aged", 0)], -0.3, 0.3, c - 0.2, c + 0.2, grow: 1.0, centred: true,
                      seed: p.modelSeed) != nil { return true }
        p.stCyl(0, c, 0.15, 0, 0.14, .red)
        p.stCyl(0, c, 0.11, 0.14, 0.62, .red)
        p.stBox(-0.12, 0.12, c - 0.12, c + 0.12, 0.62, 0.74, .red, solid: false, shape: .dome)
        p.stCyl(0, c, 0.04, 0.74, 0.8, .yellow, solid: false)
        p.stBox(-0.26, 0.26, c - 0.05, c + 0.05, 0.38, 0.48, .red, solid: false)
        p.stCyl(-0.26, c, 0.05, 0.38, 0.48, .yellow, solid: false)
        p.stCyl(0.26, c, 0.05, 0.38, 0.48, .yellow, solid: false)
        p.stCyl(0, c + 0.14, 0.07, 0.34, 0.5, .red, solid: false)
        return true
    }

    /// A bike rack of `loops` inverted-U staples, `bikes` of them with a parked bicycle (stylised wheels, rod frames).
    /// Footprint grows from 0.8 to 1.9 m deep when there are bikes. Bikes aren't solid.
    @discardableResult
    static func bikeRack(_ p: Placer, loops: Int = 4, bikes: Int = 0) -> Bool {
        let n = max(1, loops)
        let sp: Float = 0.8
        let half = Float(n) * sp * 0.5
        let withBikes = bikes > 0
        guard p.reserve(-half, half, 0, withBikes ? 1.9 : 0.8) else { return false }
        let sh: Float = withBikes ? 0.55 : 0.1
        for i in 0..<n {
            let u = -half + sp * (Float(i) + 0.5)
            p.stBox(u - 0.025, u + 0.025, sh - 0.025, sh + 0.025, 0, 0.9, .silver)
            p.stBox(u - 0.025, u + 0.025, sh + 0.575, sh + 0.625, 0, 0.9, .silver)
            p.stBox(u - 0.025, u + 0.025, sh - 0.025, sh + 0.625, 0.85, 0.9, .silver)
            if i < bikes {
                bikeBody(p, u: u + 0.22, v0: 0.0, tint: Self.accents[(p.stSeed + i) % Self.accents.count])
            }
        }
        return true
    }

    /// A bicycle standing along v from `v0`, 1.76 m long, 1 m tall. Wheels are thin plates, the frame rods.
    fileprivate static func bikeBody(_ p: Placer, u: Float, v0: Float, tint: UInt8) {
        let frame = Paint(.linen, tint)
        // Wheels: hexagons of rod, with a hub.
        for vc in [v0 + 0.33, v0 + 1.43] {
            for k in 0..<6 {
                let a0 = Float(k) * Float.pi / 3, a1 = Float(k + 1) * Float.pi / 3
                p.stRod(u, 0.33 + sin(a0) * 0.33, vc + cos(a0) * 0.33, u, 0.33 + sin(a1) * 0.33, vc + cos(a1) * 0.33, 0.02, .charcoal)
            }
        }
        p.stRod(u, 0.33, v0 + 0.33, u, 0.3, v0 + 0.78, 0.015, frame)
        p.stRod(u, 0.3, v0 + 0.78, u, 0.95, v0 + 0.6, 0.015, frame)
        p.stRod(u, 0.33, v0 + 0.33, u, 0.95, v0 + 0.6, 0.015, frame)
        p.stRod(u, 0.95, v0 + 0.6, u, 0.92, v0 + 1.3, 0.015, frame)
        p.stRod(u, 0.3, v0 + 0.78, u, 0.92, v0 + 1.3, 0.015, frame)
        p.stRod(u, 0.92, v0 + 1.3, u, 0.33, v0 + 1.43, 0.015, frame)
        p.stRod(u - 0.2, 1.0, v0 + 1.3, u + 0.2, 1.0, v0 + 1.3, 0.012, .charcoal)
        p.stBox(u - 0.04, u + 0.04, v0 + 0.5, v0 + 0.72, 0.95, 0.98, .charcoal, solid: false)
    }

    enum SignKind { case stop, speedLimit, noParking, oneWay, busStop, streetName }

    /// A signpost, 2.5 m: stop, speed limit, no parking, one way, bus stop, or a green street-name blade (two blades
    /// crossed). The sign faces +v. Thin: only the pole is solid.
    @discardableResult
    static func signPost(_ p: Placer, kind: SignKind = .stop) -> Bool {
        guard p.reserve(-0.3, 0.3, 0, 0.3) else { return false }
        if kind == .stop, p.model("st_stop_sign", -0.4, 0.4, 0, 0.3, height: 2.5, grow: 1.1, minScale: 0.7, centred: true, solid: false) {
            p.box(-0.035, 0.035, 0.03, 0.1, 0, 2.5, .steel, flags: CityBox.solid | CityBox.hidden)
            return true
        }
        p.stBox(-0.035, 0.035, 0.03, 0.1, 0, 2.5, .silver)
        let f0: Float = 0.105, f1: Float = 0.135
        switch kind {
        case .stop:
            p.stBox(-0.4, 0.4, f0, f1, 1.7, 2.5, .white, solid: false)
            p.stBox(-0.36, 0.36, f1, f1 + 0.01, 1.74, 2.46, .red, solid: false)
            p.stBox(-0.26, 0.26, f1 + 0.01, f1 + 0.02, 2.05, 2.15, .white, solid: false)
        case .speedLimit:
            p.stBox(-0.3, 0.3, f0, f1, 1.7, 2.5, .white, solid: false)
            p.stBox(-0.25, 0.25, f1, f1 + 0.01, 1.76, 2.44, .cream, solid: false)
            p.stBox(-0.12, 0.12, f1 + 0.01, f1 + 0.02, 1.9, 2.3, .charcoal, solid: false)
        case .noParking:
            p.stBox(-0.22, 0.22, f0, f1, 1.6, 2.5, .white, solid: false)
            p.stBox(-0.22, 0.22, f1, f1 + 0.01, 2.3, 2.5, .red, solid: false)
            p.stBox(-0.14, 0.14, f1, f1 + 0.01, 1.7, 2.2, .cream, solid: false)
            p.stBox(-0.1, 0.1, f1 + 0.01, f1 + 0.02, 1.85, 2.05, .charcoal, solid: false)
        case .oneWay:
            p.stBox(-0.45, 0.45, f0, f1, 2.1, 2.5, .charcoal, solid: false)
            p.stBox(-0.38, 0.38, f1, f1 + 0.01, 2.26, 2.34, .white, solid: false)
            p.stBox(0.2, 0.38, f1, f1 + 0.01, 2.2, 2.4, .white, solid: false, shape: .wedgePX)
        case .busStop:
            p.stBox(-0.25, 0.25, f0, f1, 1.7, 2.5, .blue, solid: false)
            p.stBox(-0.17, 0.17, f1, f1 + 0.01, 2.12, 2.38, .white, solid: false)
            p.stBox(-0.17, 0.17, f1, f1 + 0.01, 1.78, 2.0, .white, solid: false)
        case .streetName:
            p.stBox(-0.5, 0.5, 0.09, 0.12, 2.28, 2.52, .green, solid: false)
            p.stBox(-0.46, 0.46, 0.12, 0.125, 2.4, 2.44, .white, solid: false)
            p.stBox(0.12, 0.15, -0.35, 0.65, 2.52, 2.76, .green, solid: false)
            p.stBox(0.15, 0.155, -0.31, 0.61, 2.62, 2.66, .white, solid: false)
        }
        return true
    }

    enum BinKind { case litter, recycling }

    /// A litter bin or (blue) recycling bin, 1 m, round with a lid and a front slot.
    @discardableResult
    static func trashBin(_ p: Placer, kind: BinKind = .litter) -> Bool {
        guard p.reserve(-0.3, 0.3, 0, 0.6) else { return false }
        p.dressed(Dressing("dr_bin_round", paint: kind == .recycling ? DressPaint.blue : DressPaint.darkGreen)) {
            let c: Float = 0.3, r: Float = 0.25
            let body: Paint = kind == .recycling ? .blue : .green
            p.stCyl(0, c, r - 0.03, 0, 0.06, .charcoal)
            p.stCyl(0, c, r, 0.06, 0.86, body)
            p.stCyl(0, c, r + 0.012, 0.5, 0.58, .white, solid: false)
            p.stCyl(0, c, r + 0.02, 0.86, 0.92, .silver, solid: false)
            p.stBox(-r, r, c - r, c + r, 0.92, 1.02, .silver, solid: false, shape: .dome)
            p.stBox(-0.1, 0.1, c + r, c + r + 0.012, 0.66, 0.8, .charcoal, solid: false)
        }
        return true
    }

    /// A parking meter, 1.3 m, with its solar head. Put a row of them along the curb.
    @discardableResult
    static func parkingMeter(_ p: Placer) -> Bool {
        guard p.reserve(-0.2, 0.2, 0, 0.3) else { return false }
        p.dressed(Dressing("dr_meter", paint: DressPaint.graphite)) {
            p.stBox(-0.025, 0.025, 0.07, 0.12, 0, 1.1, .silver)
            p.stBox(-0.09, 0.09, 0.0, 0.19, 1.05, 1.32, .graphite, solid: false)
            p.stBox(-0.065, 0.065, 0.19, 0.2, 1.12, 1.26, .white, solid: false)
            p.stBox(-0.09, 0.09, -0.01, 0.2, 1.32, 1.35, .charcoal, solid: false)
        }
        return true
    }

    /// A pay station for a block of parking: a blue kiosk with a screen and a solar roof, 1.5 m.
    @discardableResult
    static func payStation(_ p: Placer) -> Bool {
        guard p.reserve(-0.3, 0.3, 0, 0.45) else { return false }
        p.stBox(-0.19, 0.19, 0.03, 0.3, 0, 1.45, .blue)
        p.stBox(-0.22, 0.22, -0.02, 0.34, 1.45, 1.58, .charcoal, solid: false, shape: .wedgeNZ)
        p.stBox(-0.12, 0.12, 0.3, 0.31, 1.1, 1.32, .white, solid: false)
        p.stBox(-0.12, 0.12, 0.3, 0.315, 0.9, 1.04, .silver, solid: false)
        p.stBox(-0.17, 0.17, 0.3, 0.315, 0.2, 0.28, .charcoal, solid: false)
        return true
    }

    /// A traffic-signal or utility cabinet, 1.4 m: a grey locker with a plinth, vents and a door seam. Solid, shoulder-high
    /// cover that blocks sight lines when lowered behind.
    @discardableResult
    static func utilityCabinet(_ p: Placer, width w: Float = 1.2, height ht: Float = 1.4, tint: UInt8 = 51) -> Bool {
        let h = w * 0.5
        guard p.reserve(-h, h, 0, 0.7) else { return false }
        p.dressed(Dressing("dr_cabinet", scale: float3(w / 1.2, ht / 1.4, 1), paint: p.pick(DressPaint.cabinets))) {
            let body = Paint(.concrete, tint)
            p.stBox(-h - 0.03, h + 0.03, 0, 0.7, 0, 0.1, .darkConcrete)
            p.stBox(-h, h, 0.02, 0.66, 0.1, ht, body)
            p.stBox(-h - 0.02, h + 0.02, 0, 0.68, ht, ht + 0.05, .graphite, solid: false)
            p.stBox(-0.012, 0.012, 0.66, 0.67, 0.14, ht - 0.05, .charcoal, solid: false)
            for s: Float in [-1, 1] {
                let u = s * h * 0.5
                for i in 0..<3 {
                    let y = 0.25 + Float(i) * 0.08
                    p.stBox(u - 0.2, u + 0.2, 0.66, 0.67, y, y + 0.03, .charcoal, solid: false)
                }
                p.stBox(s * 0.06 - 0.025, s * 0.06 + 0.025, 0.66, 0.68, 0.75, 0.9, .silver, solid: false)
            }
            p.stBox(h - 0.3, h - 0.1, 0.66, 0.665, ht - 0.35, ht - 0.15, .yellow, solid: false)
        }
        return true
    }

    /// A blue mail collection box with an arched top and a drop-down chute, 1.25 m.
    @discardableResult
    static func postBox(_ p: Placer) -> Bool {
        guard p.reserve(-0.35, 0.35, 0, 0.7) else { return false }
        p.dressed(Dressing("dr_postbox", paint: DressPaint.postal)) {
            p.stBox(-0.27, 0.27, 0.07, 0.63, 0, 0.12, .charcoal)
            p.stBox(-0.31, 0.31, 0.03, 0.67, 0.12, 0.98, .blue)
            p.stBox(-0.31, 0.31, 0.03, 0.67, 0.98, 1.25, .blue, shape: .dome)
            p.stBox(-0.2, 0.2, 0.67, 0.7, 0.68, 0.94, .silver, solid: false)
            p.stBox(-0.14, 0.14, 0.7, 0.705, 0.86, 0.9, .charcoal, solid: false)
            p.stBox(-0.2, 0.2, 0.67, 0.675, 0.3, 0.5, .white, solid: false)
        }
        return true
    }

    /// A standing crowd barrier (bike-rack type), 1.1 m high, see-through but it stops people: top rail at 1.05 m.
    @discardableResult
    static func crowdBarrier(_ p: Placer, length l: Float = 2.3) -> Bool {
        let h = l * 0.5
        guard p.reserve(-h, h, 0, 0.45) else { return false }
        if PropCatalog.has("st_crowd_barrier") {
            // Scanned steel barriers, end to end; they collide as the box one did (posts and rails, not the bars).
            let n = Swift.max(1, Int((l / 2.2).rounded()))
            let sl = l / Float(n)
            for i in 0..<n {
                let a = -h + Float(i) * sl
                p.model("st_crowd_barrier", a + 0.01, a + sl - 0.01, 0, 0.45, height: 1.1, stretch: true, solid: false)
            }
            let hide = CityBox.solid | CityBox.hidden
            for s: Float in [-1, 1] { p.box(s * (h - 0.04) - 0.025, s * (h - 0.04) + 0.025, 0.2, 0.25, 0, 1.1, .steel, flags: hide) }
            p.box(-h, h, 0.19, 0.26, 1.04, 1.1, .steel, flags: hide)
            p.box(-h, h, 0.2, 0.25, 0.12, 0.16, .steel, flags: hide)
            return true
        }
        for s: Float in [-1, 1] {
            let u = s * (h - 0.04)
            p.stBox(u - 0.025, u + 0.025, 0.2, 0.25, 0, 1.1, .silver)
            p.stBox(u - 0.04, u + 0.04, 0.0, 0.45, 0, 0.04, .silver)
        }
        p.stBox(-h, h, 0.19, 0.26, 1.04, 1.1, .silver)
        p.stBox(-h, h, 0.2, 0.25, 0.12, 0.16, .silver)
        let n = max(2, Int(l / 0.24))
        for i in 1..<n {
            let u = -h + l * Float(i) / Float(n)
            p.stBox(u - 0.012, u + 0.012, 0.21, 0.24, 0.16, 1.04, .silver, solid: false)
        }
        return true
    }

    // MARK: - stands and stalls

    /// A news or coffee kiosk, `width` x `depth` (2.8 x 2.2 m) with a serving window, striped awning, signboard and an
    /// open side door (on the right when `door` is 1, left when -1): a small room to fight from. 2.5 m tall.
    /// The awning projects 0.9 m beyond the front and is above heads; the footprint includes the customer space.
    @discardableResult
    static func kiosk(_ p: Placer, width w: Float = 2.8, depth d: Float = 2.2, tint: UInt8 = 33, door: Int = 1) -> Bool {
        let h = w * 0.5
        guard p.reserve(-h - 0.15, h + 0.15, 0, d + 1.0) else { return false }
        let wall = Paint(.linen, tint)
        let t: Float = 0.12
        p.stBox(-h, h, 0, t, 0, 2.5, wall)
        // Side walls: the solid side, and the door side with a 0.95 m gap under a lintel.
        let ds: Float = door >= 0 ? 1 : -1
        let sa = ds > 0 ? -h : h - t, sb = ds > 0 ? -h + t : h
        p.stBox(sa, sb, t, d - t, 0, 2.5, wall)
        let u0 = ds > 0 ? h - t : -h, u1 = ds > 0 ? h : -h + t
        p.stBox(u0, u1, t, 0.25, 0, 2.5, wall)
        p.stBox(u0, u1, 1.2, d - t, 0, 2.5, wall)
        p.stBox(u0, u1, 0.25, 1.2, 2.05, 2.5, wall)
        // Front: counter, window piers, header.
        p.stBox(-h, h, d - t, d, 0, 1.0, .darkConcrete)
        p.stBox(-h - 0.05, h + 0.05, d - t, d + 0.25, 1.0, 1.06, .slat)
        p.stBox(-h, -h + 0.45, d - t, d, 1.0, 2.1, wall)
        p.stBox(h - 0.45, h, d - t, d, 1.0, 2.1, wall)
        p.stBox(-h, h, d - t, d, 2.1, 2.5, wall)
        // Roof and signboard.
        p.stBox(-h - 0.15, h + 0.15, -0.1, d + 0.2, 2.5, 2.62, .charcoal)
        p.stBox(-h + 0.2, h - 0.2, d - 0.25, d - 0.15, 2.62, 3.1, .orange)
        p.stBox(-h + 0.35, h - 0.35, d - 0.15, d - 0.14, 2.75, 2.95, .white, solid: false)
        // Awning stripes.
        let stripes = 6
        let sw = (w - 0.1) / Float(stripes)
        for i in 0..<stripes {
            let u = -h + 0.05 + sw * Float(i)
            p.stBox(u, u + sw, d + 0.03, d + 0.95, 2.1, 2.36, i % 2 == 0 ? .red : .white, solid: false, shape: .wedgeNZ)
        }
        // Shelves along the back wall inside.
        p.stBox(-h + t + 0.1, h - t - 0.5, t, t + 0.3, 0, 1.7, .wood)
        return true
    }

    /// An advertising column (Morris column): a 1.1 m square pillar, 3.5 m tall, with four posters and a pyramid cap. Full solid
    /// cover that blocks sight lines. `tint` colours the posters.
    @discardableResult
    static func adColumn(_ p: Placer, tint: UInt8 = 36) -> Bool {
        guard p.reserve(-0.75, 0.75, 0, 1.5) else { return false }
        let c: Float = 0.75
        p.stBox(-0.7, 0.7, c - 0.7, c + 0.7, 0, 0.35, .graphite)
        p.stBox(-0.55, 0.55, c - 0.55, c + 0.55, 0.35, 2.85, .green)
        let colors: [UInt8] = [tint, 33, 48, 42]
        // A poster on each face.
        p.stBox(-0.45, 0.45, c + 0.55, c + 0.57, 0.6, 2.6, Paint(.linen, colors[0]), solid: false)
        p.stBox(-0.45, 0.45, c - 0.57, c - 0.55, 0.6, 2.6, Paint(.linen, colors[1]), solid: false)
        p.stBox(0.55, 0.57, c - 0.45, c + 0.45, 0.6, 2.6, Paint(.linen, colors[2]), solid: false)
        p.stBox(-0.57, -0.55, c - 0.45, c + 0.45, 0.6, 2.6, Paint(.linen, colors[3]), solid: false)
        p.stBox(-0.68, 0.68, c - 0.68, c + 0.68, 2.85, 2.97, .charcoal, solid: false)
        p.stBox(-0.6, 0.6, c - 0.6, c + 0.6, 2.97, 3.35, .green, solid: false, shape: .pyramid)
        p.stCyl(0, c, 0.05, 3.35, 3.6, .charcoal, solid: false)
        return true
    }

    /// A food cart on two wheels with an umbrella and a menu board, counter at 1.05 m (cover). Customers queue on the
    /// +v side. `tint` paints the cart.
    @discardableResult
    static func foodCart(_ p: Placer, tint: UInt8 = 36) -> Bool {
        guard p.reserve(-1.1, 1.1, 0, 2.0) else { return false }
        p.dressed(Dressing("dr_food_cart", scale: float3(1.05, 1.08, 1), paint: p.pick(DressPaint.carts))) {
            let cart = Paint(.linen, tint)
            p.stBox(-0.85, 0.85, 0.15, 0.95, 0.3, 1.05, cart)
            p.stBox(-0.9, 0.9, 0.1, 1.0, 1.05, 1.1, .silver)
            p.stBox(-0.7, 0.7, 0.18, 0.92, 0.2, 0.3, .charcoal)
            for s: Float in [-1, 1] {
                p.stBox(s * 0.9 - 0.025, s * 0.9 + 0.025, 0.23, 0.87, 0, 0.62, .charcoal, solid: false)
            }
            p.stBox(-0.5, 0.5, 0.12, 0.17, 1.15, 1.75, .charcoal, solid: false)
            p.stBox(-0.4, 0.4, 0.17, 0.175, 1.3, 1.6, .white, solid: false)
            p.stCyl(0.45, 0.55, 0.025, 1.1, 2.4, .silver, solid: false)
            p.stBox(-0.7, 1.6, -0.55, 1.65, 2.2, 2.65, .red, solid: false, shape: .pyramid)
            p.stRod(-0.85, 0.85, 0.55, -1.4, 0.8, 0.55, 0.02, .charcoal)
        }
        return true
    }

    /// A bike-share station: a payment kiosk and `docks` docks (two bikes in every three docks). Bikes aren't solid.
    @discardableResult
    static func bikeShare(_ p: Placer, docks: Int = 4) -> Bool {
        let n = max(2, docks)
        let sp: Float = 0.62
        let total = sp * Float(n) + 0.9
        let half = total * 0.5
        guard p.reserve(-half, half, 0, 2.0) else { return false }
        let ku = -half + 0.4
        p.stBox(ku - 0.28, ku + 0.28, 0.05, 0.45, 0, 1.7, .teal)
        p.stBox(ku - 0.22, ku + 0.22, 0.45, 0.46, 1.15, 1.45, .white, solid: false)
        p.stBox(ku - 0.3, ku + 0.3, 0.03, 0.5, 1.7, 1.85, .charcoal, solid: false, shape: .wedgeNZ)
        for i in 0..<n {
            let u = -half + 0.9 + sp * (Float(i) + 0.5)
            p.stBox(u - 0.06, u + 0.06, 0.04, 0.16, 0, 0.9, .graphite)
            if i % 3 != 2 { bikeBody(p, u: u, v0: 0.14, tint: i % 3 == 0 ? 49 : 48) }
        }
        return true
    }

    /// Zebra stripes across a road, `width` wide (along u) and `length` long (along v): flat paint, nothing solid.
    /// Roads are refused unless the section has set `ctx.space.allowRoad`. Takes no walking gap.
    @discardableResult
    static func crosswalk(_ p: Placer, width w: Float = 3.2, length l: Float = 6.0) -> Bool {
        let h = w * 0.5
        guard p.reserve(-h, h, 0, l, gap: 0) else { return false }
        let n = max(1, Int(w / 0.9))
        let step = w / Float(n)
        for i in 0..<n {
            let u = -h + step * (Float(i) + 0.5)
            p.stBox(u - 0.24, u + 0.24, 0, l, 0.0, 0.03, .white, solid: false)
        }
        return true
    }
}

// MARK: - arrangements

/// The map's occupancy grid counts sidewalks as road, so `DecorSpace` refuses them unless `allowRoad` is set. This area
/// lets pieces stand on sidewalks, plazas and the like (everything the space would accept with roads allowed) but never on
/// asphalt.
fileprivate final class StreetArea: DecorArea {
    let space: DecorSpace
    init(_ space: DecorSpace) { self.space = space }

    func isClear(_ r: WRect, y: Float) -> Bool {
        let nx = max(2, Int((r.x1 - r.x0) / 0.75) + 2), nz = max(2, Int((r.z1 - r.z0) / 0.75) + 2)
        for j in 0..<nz {
            let z = r.z0 + (r.z1 - r.z0) * Float(j) / Float(nz - 1)
            for i in 0..<nx {
                let x = r.x0 + (r.x1 - r.x0) * Float(i) / Float(nx - 1)
                if space.cover(x, z) == .asphalt { return false }
            }
        }
        let old = space.allowRoad
        space.allowRoad = true
        defer { space.allowRoad = old }
        return space.isClear(r, y: y)
    }

    func claim(_ r: WRect, y: Float) { space.claim(r, y: y) }
}

/// Where an arrangement works: a section's ground (through its context) or a stage in the gallery.
fileprivate final class StreetGround {
    var rng: SplitMix
    let spot: (Float, Float, Int) -> Placer
    let isRoad: (Float, Float) -> Bool

    init(rng: SplitMix, spot: @escaping (Float, Float, Int) -> Placer, isRoad: @escaping (Float, Float) -> Bool) {
        self.rng = rng
        self.spot = spot
        self.isRoad = isRoad
    }

    convenience init(_ ctx: DecorContext) {
        let area = StreetArea(ctx.space)
        let b = ctx.b
        self.init(rng: ctx.rng,
                  spot: { x, z, turn in Placer(b, origin: float3(x, b.terrain.height(x, z), z), facing: turn, area: area, interior: false, ctx: ctx) },
                  isRoad: { ctx.space.cover($0, $1) == .asphalt })
    }

    func at(_ c: float2, _ turn: Int) -> Placer { spot(c.x, c.y, turn) }
    func roll(_ p: Float) -> Bool { rng.chance(p) }
    func pick<T>(_ a: [T]) -> T { a[rng.int(a.count)] }
}

fileprivate extension KitStreet {
    /// The quarter turn whose right is nearest direction `d`.
    static func turnAlong(_ d: float2) -> Int {
        let rights: [float2] = [float2(1, 0), float2(0, 1), float2(-1, 0), float2(0, -1)]
        var best = 0
        var bd: Float = -2
        for (i, r) in rights.enumerated() {
            let s = dot(r, d)
            if s > bd { bd = s; best = i }
        }
        return best
    }

    /// Which side of the line a-b the road is on, as a unit vector (the left normal when neither side is road).
    static func streetSide(_ g: StreetGround, _ a: float2, _ b: float2) -> float2 {
        let L = max(length(b - a), 0.01)
        let d = (b - a) / L
        let n = float2(-d.y, d.x)
        var score: Float = 0
        let steps = max(2, Int(L / 6))
        let probes: [(Float, Float)] = [(1.5, 3), (3, 2), (5, 1), (8, 0.5)]
        for i in 0...steps {
            let c = a + d * (L * Float(i) / Float(steps))
            for (k, w) in probes {
                if g.isRoad(c.x + n.x * k, c.y + n.y * k) { score += w }
                if g.isRoad(c.x - n.x * k, c.y - n.y * k) { score -= w }
            }
        }
        return score >= 0 ? n : -n
    }

    /// Tries `build` at c, then moved toward the street by each offset, until one fits.
    static func attempt(_ g: StreetGround, at c: float2, street st: float2, turn: Int, offsets: [Float], _ build: (Placer) -> Bool) -> Bool {
        for o in offsets {
            let q = c + st * o
            if build(g.at(q, turn)) { return true }
        }
        return false
    }

    struct Rule {
        var every: Float
        var offsets: [Float]
        var needsRoad = false
        var build: (StreetGround, Placer) -> Bool
    }

    static func sidewalkRules() -> [Rule] {
        let bannerTints: [UInt8] = [36, 42, 43, 33, 49, 35]
        var r: [Rule] = []
        r.append(Rule(every: 22, offsets: [0.6, 0.2, 1.0, 0]) { g, p in
            streetLamp(p, banner: g.roll(0.3) ? g.pick(bannerTints) : nil)
        })
        r.append(Rule(every: 70, offsets: [0.4, 0, 0.9]) { g, p in
            g.roll(0.5) ? utilityCabinet(p) : utilityCabinet(p, width: 0.8, height: 1.2)
        })
        r.append(Rule(every: 26, offsets: [0, -0.4, 0.5, 1.0]) { g, p in
            g.roll(0.65) ? bench(p) : concreteBench(p, timber: g.roll(0.5))
        })
        r.append(Rule(every: 19, offsets: [0, 0.5, -0.5]) { g, p in
            let k = g.rng.int(10)
            if k < 4 { return hedgePlanter(p, length: g.roll(0.5) ? 2.4 : 1.6) }
            if k < 8 { return planterBox(p, length: g.roll(0.5) ? 2.4 : 1.6, plants: g.pick([.shrubs, .flowers, .grass])) }
            return flowerPot(p, large: g.roll(0.5))
        })
        r.append(Rule(every: 30, offsets: [0.2, 0.7, -0.3]) { g, p in
            trashBin(p, kind: g.roll(0.35) ? .recycling : .litter)
        })
        r.append(Rule(every: 45, offsets: [1.0, 0.5, 1.5, 0]) { _, p in hydrant(p) })
        r.append(Rule(every: 46, offsets: [0.3, 0, 0.8]) { g, p in newspaperBox(p, count: 1 + g.rng.int(3)) })
        r.append(Rule(every: 55, offsets: [0.2, 0.8]) { g, p in bikeRack(p, loops: 2 + g.rng.int(3), bikes: g.roll(0.6) ? 1 + g.rng.int(2) : 0) })
        r.append(Rule(every: 36, offsets: [1.2, 0.8, 1.6]) { g, p in bollard(p, count: 2 + g.rng.int(3), heavy: g.roll(0.3)) })
        r.append(Rule(every: 17, offsets: [0.7, 1.1, 0.3]) { _, p in streetTree(p) })
        r.append(Rule(every: 40, offsets: [1.0, 0.6, 1.4]) { g, p in
            signPost(p, kind: g.pick([.noParking, .speedLimit, .oneWay, .streetName, .stop]))
        })
        r.append(Rule(every: 11, offsets: [1.3, 1.0], needsRoad: true) { g, p in g.roll(0.8) ? parkingMeter(p) : payStation(p) })
        r.append(Rule(every: 95, offsets: [0.3, 0, 0.8]) { g, p in g.roll(0.5) ? adColumn(p, tint: g.pick(accents)) : postBox(p) })
        r.append(Rule(every: 150, offsets: [0.2, 0.8]) { _, p in postClock(p) })
        return r
    }

    static func sidewalk(_ g: StreetGround, _ a: float2, _ b: float2, density: Float, skip: Set<Int> = []) -> Int {
        let L = length(b - a)
        guard L > 1 else { return 0 }
        let d = (b - a) / L
        let st = streetSide(g, a, b)
        let turn = Placer.turn(facing: st)
        var placed = 0
        for (i, rule) in sidewalkRules().enumerated() where !skip.contains(i) {
            let every = rule.every / min(max(density, 0.1), 4)
            var t = g.rng.range(0, every) * 0.8
            while t < L {
                let c = a + d * t
                var ok = true
                if rule.needsRoad {
                    ok = [1.5, 2.5, 4.0].contains { g.isRoad(c.x + st.x * $0, c.y + st.y * $0) }
                }
                if ok && attempt(g, at: c, street: st, turn: turn, offsets: rule.offsets, { rule.build(g, $0) }) { placed += 1 }
                t += every * g.rng.range(0.75, 1.25)
            }
        }
        return placed
    }

    // MARK: bus stop

    static func busStopAt(_ g: StreetGround, at c: float2, toward: float2) -> Bool {
        let turn = Placer.turn(facing: toward)
        let probe = g.at(c, turn)
        let r = probe.right, f = probe.forward
        let acc: [UInt8] = [48, 49, 53, 9]
        let widths: [Float] = [3.2, 2.4]
        var shelter: Placer?
        var width: Float = 0
        search: for w in widths {
            for fo: Float in [0, -0.8, 0.8, -1.6, 1.6] {
                for lo: Float in [0, 1.0, -1.0, 2.0, -2.0, 3.0, -3.0] {
                    let q = g.at(c + r * lo + f * fo, turn)
                    if busShelter(q, width: w, accent: g.pick(acc), ad: g.pick(accents)) {
                        shelter = q
                        width = w
                        break search
                    }
                }
            }
        }
        var any = false
        if let s = shelter {
            any = true
            let h = width * 0.5
            // Sign pole at the up-street end, a bin at the other, and sometimes a rack or a second bench.
            for off: Float in [h + 1.0, h + 1.6, h + 2.4] where signPost(s.moved(off, 0.2), kind: .busStop) { break }
            for off: Float in [-h - 1.0, -h - 1.6] where trashBin(s.moved(off, 0.2), kind: g.roll(0.4) ? .recycling : .litter) { break }
            if g.roll(0.6) { _ = bikeRack(s.moved(-h - 2.8, 0.3), loops: 3, bikes: g.roll(0.5) ? 1 : 0) }
            if g.roll(0.4) { _ = concreteBench(s.moved(h + 2.8, 0.2)) }
        } else {
            // No room for a shelter: a sign pole and a bench.
            for lo: Float in [0, 1.5, -1.5, 3, -3] {
                let q = g.at(c + r * lo, turn)
                if signPost(q, kind: .busStop) {
                    any = true
                    _ = bench(q.moved(1.5, 0.1))
                    break
                }
            }
        }
        return any
    }

    // MARK: corners

    static func cornerAt(_ g: StreetGround, at c: float2, toward: float2) -> Int {
        let sx: Float = toward.x >= 0 ? 1 : -1, sz: Float = toward.y >= 0 ? 1 : -1
        // Candidate spots, nearest the corner first: steps of 1.5 m back along each pavement.
        var spots: [float2] = []
        for i in 0..<5 {
            for j in 0..<5 {
                spots.append(float2(c.x - sx * Float(i) * 1.5, c.y - sz * Float(j) * 1.5))
            }
        }
        spots.sort { length($0 - c) < length($1 - c) }
        let towardX = abs(toward.x) >= abs(toward.y)
        let turnX = sx > 0 ? 3 : 1
        let turnZ = sz > 0 ? 0 : 2
        var placed = 0
        func put(_ turn: Int, _ build: (Placer) -> Bool) {
            for s in spots {
                for dv in [float2(0, 0), float2(0.4 * sx, 0.4 * sz)] {
                    if build(g.at(s + dv, turn)) {
                        placed += 1
                        return
                    }
                }
            }
        }
        put(towardX ? turnX : turnZ) { trafficLight($0, arm: g.roll(0.5) ? 5.0 : 6.0) }
        put(towardX ? turnZ : turnX) { pedSignal($0) }
        put(towardX ? turnX : turnZ) { pedSignal($0) }
        put(turnX) { hydrant($0) }
        put(turnZ) { postBox($0) }
        put(towardX ? turnX : turnZ) { newspaperBox($0, count: 2 + g.rng.int(2)) }
        put(turnZ) { bollard($0, count: 3, heavy: g.roll(0.4)) }
        put(turnX) { trashBin($0, kind: g.roll(0.4) ? .recycling : .litter) }
        if g.roll(0.7) { put(turnX) { utilityCabinet($0) } }
        if g.roll(0.5) { put(turnZ) { signPost($0, kind: .streetName) } }
        if g.roll(0.3) { put(turnZ) { streetLamp($0, double: true) } }
        return placed
    }

    // MARK: plazas

    static func plazaIn(_ g: StreetGround, _ r: WRect) -> Int {
        let w = r.x1 - r.x0, h = r.z1 - r.z0
        guard w > 3, h > 3 else { return 0 }
        var placed = 0
        let cx = (r.x0 + r.x1) * 0.5, cz = (r.z0 + r.z1) * 0.5
        let area = w * h
        // 1. A central feature in a plaza big enough, ringed with benches.
        if min(w, h) >= 14 {
            let c = float2(cx, cz)
            let pick = g.rng.int(3)
            let centre: Bool
            switch pick {
            case 0: centre = postClock(g.at(c, 0))
            case 1: centre = adColumn(g.at(c, 0), tint: g.pick(accents))
            default: centre = moonlightTower(g.at(c, 0), height: 14)
            }
            if centre {
                placed += 1
                for k in 0..<4 {
                    let dir = [float2(0, -1), float2(1, 0), float2(0, 1), float2(-1, 0)][k]
                    let q = c + dir * 4.6
                    if concreteBench(g.at(q, Placer.turn(facing: -dir)), length: 2.2) { placed += 1 }
                }
            }
        }
        // 2. Lamps and bench nooks round the edge, facing in.
        let edges: [(float2, float2, float2)] = [
            (float2(r.x0 + 1.0, r.z0 + 1.0), float2(r.x1 - 1.0, r.z0 + 1.0), float2(0, 1)),
            (float2(r.x0 + 1.0, r.z1 - 1.0), float2(r.x1 - 1.0, r.z1 - 1.0), float2(0, -1)),
            (float2(r.x0 + 1.0, r.z0 + 1.0), float2(r.x0 + 1.0, r.z1 - 1.0), float2(1, 0)),
            (float2(r.x1 - 1.0, r.z0 + 1.0), float2(r.x1 - 1.0, r.z1 - 1.0), float2(-1, 0)),
        ]
        for (a, b, inward) in edges {
            let L = length(b - a)
            guard L > 2 else { continue }
            let d = (b - a) / L
            let turn = Placer.turn(facing: inward)
            var t = g.rng.range(1, 6)
            while t < L {
                let c = a + d * t
                if lampPost(g.at(c, turn), height: 3.8, branches: g.roll(0.3) ? 3 : 1) || streetLamp(g.at(c, turn)) { placed += 1 }
                t += g.rng.range(11, 16)
            }
            t = g.rng.range(4, 9)
            while t < L {
                let c = a + d * t
                // Nook: hedge behind (v 0..0.85), bench in front, both facing in.
                let p = g.at(c, turn)
                if p.reserve(-1.4, 1.4, 0, 1.75) {
                    let q = p.stFree
                    if g.roll(0.5) { hedgePlanter(q, length: 2.6) } else { planterBox(q, length: 2.6, plants: g.pick([.shrubs, .flowers])) }
                    bench(q.moved(0, 0.95), length: 2.0)
                    placed += 2
                }
                t += g.rng.range(14, 22)
            }
        }
        // 3. Trees on a jittered grid, 9 m apart, with the ring of the middle left open.
        var z = r.z0 + 4
        while z < r.z1 - 3 {
            var x = r.x0 + 4
            while x < r.x1 - 3 {
                let q = float2(x + g.rng.range(-1.5, 1.5), z + g.rng.range(-1.5, 1.5))
                if g.roll(0.8) && streetTree(g.at(q, 0), height: g.range(4.6, 6.0)) { placed += 1 }
                x += 9
            }
            z += 9
        }
        // 4. Stalls near the edges, cover scattered through the middle.
        let stalls = min(4, Int(area / 500))
        for _ in 0..<stalls {
            for _ in 0..<12 {
                let q = float2(g.rng.range(r.x0 + 3, r.x1 - 3), g.rng.range(r.z0 + 3, r.z1 - 3))
                let turn = g.rng.int(4)
                let ok = g.roll(0.5) ? foodCart(g.at(q, turn), tint: g.pick(accents)) : kiosk(g.at(q, turn), tint: g.pick([33, 35, 36, 43]), door: g.roll(0.5) ? 1 : -1)
                if ok { placed += 1; break }
            }
        }
        let cover = max(2, min(10, Int(area / 250)))
        for _ in 0..<cover {
            for _ in 0..<10 {
                let q = float2(g.rng.range(r.x0 + 2, r.x1 - 2), g.rng.range(r.z0 + 2, r.z1 - 2))
                let turn = g.rng.int(4)
                let k = g.rng.int(9)
                let ok: Bool
                switch k {
                case 0, 1, 2: ok = hedgePlanter(g.at(q, turn), length: g.roll(0.5) ? 3.2 : 2.4)
                case 3, 4: ok = planterBox(g.at(q, turn), length: 3.0, plants: g.pick([.shrubs, .flowers, .grass]))
                case 5: ok = bollard(g.at(q, turn), count: 4, heavy: g.roll(0.5))
                case 6: ok = cafeTable(g.at(q, turn), seats: 4)
                case 7: ok = utilityCabinet(g.at(q, turn))
                default: ok = adColumn(g.at(q, turn), tint: g.pick(accents))
                }
                if ok { placed += 1; break }
            }
        }
        return placed
    }
}

extension KitStreet {
    /// A placer for putting a single piece on a sidewalk (or plaza, or any free ground) of the section: like
    /// `ctx.outdoors(x, z, turn:)`, but it accepts the sidewalk cells the map's grid calls road, and still refuses
    /// asphalt, buildings, water, other sections' ground and anything already placed.
    static func sidewalkSpot(_ ctx: DecorContext, _ x: Float, _ z: Float, turn: Int) -> Placer {
        StreetGround(ctx).at(float2(x, z), turn)
    }

    /// Dresses a sidewalk along the line `from` to `to` (world x, z): the line is where furniture stands, backs to it,
    /// facing the roadside (found by looking for road either side; the left side if there is none). Lamps about every
    /// 22 m, benches, planters and hedges, bins, hydrants, news boxes, bike racks, bollards, street trees, signs,
    /// utility cabinets, parking meters beside parking, now and then an ad column, post box or clock. Pieces are
    /// spaced so people can walk between them; hedges, planters, columns and cabinets give chest-high cover.
    /// `density` 1 is normal, 0.5 half as much, 2 twice. Returns how many pieces were placed.
    @discardableResult
    static func dressSidewalk(_ ctx: DecorContext, from: float2, to: float2, density: Float = 1) -> Int {
        let g = StreetGround(ctx)
        defer { ctx.rng = g.rng }
        return sidewalk(g, from, to, density: density)
    }

    /// A bus stop at `at`, the shelter's back away from `toward` (a direction toward the roadway): a shelter (3.2 m,
    /// else 2.4 m, trying small shifts to find room), a bus-stop sign, a bin, sometimes a bike rack and a bench.
    /// If no shelter fits it places just a sign and a bench. Returns whether anything was placed.
    @discardableResult
    static func busStop(_ ctx: DecorContext, at: float2, toward: float2) -> Bool {
        let g = StreetGround(ctx)
        defer { ctx.rng = g.rng }
        return busStopAt(g, at: at, toward: toward)
    }

    /// The pedestrian corner of a street crossing at `at`, with `toward` the diagonal direction to the middle of the
    /// intersection (like float2(1, 1)): a mast-arm traffic light, pedestrian signals, a hydrant, post box, news
    /// boxes, bollards, a bin, maybe a cabinet, a street-name sign and a lamp, on the free ground within 6 m. Mostly
    /// low things so the corner stays open. Returns the number of pieces.
    @discardableResult
    static func streetCorner(_ ctx: DecorContext, at: float2, toward: float2) -> Int {
        let g = StreetGround(ctx)
        defer { ctx.rng = g.rng }
        return cornerAt(g, at: at, toward: toward)
    }

    /// Dresses an open paved or grassed area (any size above 3 m): a clock, ad column or moonlight tower with a ring
    /// of benches in the middle of big plazas, lamps and hedge-and-bench nooks round the edge facing in, street trees
    /// on a loose grid, a few food carts or kiosks, and hedges, planters, ad columns, bollard runs and cafe tables
    /// scattered as cover (about one per 250 m2). The rect is world x/z. Returns the number of pieces.
    @discardableResult
    static func plaza(_ ctx: DecorContext, rect: WRect) -> Int {
        let g = StreetGround(ctx)
        defer { ctx.rng = g.rng }
        return plazaIn(g, rect)
    }

    /// Outdoor cafe seating along a frontage from `from` to `to`: tables with chairs and umbrellas every 3.3 m, `rows`
    /// deep toward the street, a hedge or planter at the end of each row and crowd barriers at the street edge now and
    /// then. Returns the number of pieces.
    @discardableResult
    static func cafeTerrace(_ ctx: DecorContext, from: float2, to: float2, rows: Int = 1) -> Int {
        let g = StreetGround(ctx)
        defer { ctx.rng = g.rng }
        return terraceIn(g, from, to, rows)
    }

    /// A small street scene on whatever ground is free within `radius` of `at`: one of five themes (newsstand corner,
    /// market, rest stop, utility yard, transit stop), chosen by the context's random numbers unless `theme` 0...4 is
    /// given. Pieces face the middle. A good job for a lot or an empty corner. Returns the number of pieces.
    @discardableResult
    static func cluster(_ ctx: DecorContext, at: float2, radius: Float, theme: Int? = nil) -> Int {
        let g = StreetGround(ctx)
        defer { ctx.rng = g.rng }
        return clusterIn(g, at, radius, theme)
    }

    /// Utility poles along the line `from` to `to`, `spacing` apart (default 34 m), crossarms across the line, with
    /// three wires sagging from pole to pole. A pole that can't be placed breaks the wires there. Returns the pole count.
    @discardableResult
    static func utilityLine(_ ctx: DecorContext, from: float2, to: float2, spacing: Float = 34) -> Int {
        let g = StreetGround(ctx)
        defer { ctx.rng = g.rng }
        return poles(g, from, to, spacing)
    }

    /// A line of bollards along `from` to `to`: runs of `run` posts (default 4, 1.3 m apart) with 3 m openings between
    /// runs so people can get through. Returns the number of runs placed.
    @discardableResult
    static func bollardLine(_ ctx: DecorContext, from: float2, to: float2, run: Int = 4, heavy: Bool = false) -> Int {
        let g = StreetGround(ctx)
        defer { ctx.rng = g.rng }
        return bollards(g, from, to, run, heavy)
    }

    /// Street trees along `from` to `to`, `spacing` apart (default 9 m), with a little jitter. Returns the tree count.
    @discardableResult
    static func treeLine(_ ctx: DecorContext, from: float2, to: float2, spacing: Float = 9) -> Int {
        let g = StreetGround(ctx)
        defer { ctx.rng = g.rng }
        return trees(g, from, to, spacing)
    }
}

fileprivate extension KitStreet {
    static func terraceIn(_ g: StreetGround, _ a: float2, _ b: float2, _ rows: Int) -> Int {
        let L = length(b - a)
        guard L > 2 else { return 0 }
        let d = (b - a) / L
        let st = streetSide(g, a, b)
        let turn = Placer.turn(facing: st)
        var placed = 0
        let tints: [UInt8] = [42, 36, 33, 49, 48]
        let tint = g.pick(tints)
        for row in 0..<max(1, rows) {
            var t: Float = 1.2
            while t < L - 1 {
                let c = a + d * t + st * (Float(row) * 3.0)
                let seats = g.roll(0.7) ? 4 : 2, shade = g.roll(0.8)
                if attempt(g, at: c, street: st, turn: turn, offsets: [0.15, -0.4, 0.6, -0.9, 1.1], { cafeTable($0, seats: seats, umbrella: shade, tint: tint) }) { placed += 1 }
                t += 3.3
            }
        }
        // A planter or crowd barrier line at the street edge of the terrace, with gaps.
        var t: Float = 2
        let edge = 0.1 + Float(max(1, rows)) * 3.0
        while t < L - 1 {
            let c = a + d * t + st * edge
            let tr = Placer.turn(facing: st)
            if g.roll(0.5) {
                if planterBox(g.at(c, tr), length: 1.8, depth: 0.7, height: 0.6, plants: g.pick([.shrubs, .flowers])) { placed += 1 }
            } else if crowdBarrier(g.at(c, tr), length: 2.3) {
                placed += 1
            }
            t += g.rng.range(7, 11)
        }
        return placed
    }

    static func clusterIn(_ g: StreetGround, _ c: float2, _ radius: Float, _ theme: Int?) -> Int {
        let th = theme ?? g.rng.int(5)
        var placed = 0
        func scatter(_ tries: Int, minR: Float, maxR: Float, _ build: (Placer) -> Bool) {
            for _ in 0..<tries {
                let ang = g.rng.range(0, 2 * Float.pi)
                let rr = g.rng.range(minR, maxR)
                let q = c + float2(cos(ang), sin(ang)) * rr
                let turn = Placer.turn(facing: c - q)
                if build(g.at(q, turn)) { placed += 1; return }
            }
        }
        let R = max(radius, 3)
        switch th {
        case 0:
            scatter(10, minR: 0, maxR: R * 0.3) { kiosk($0, tint: g.pick([33, 35, 36, 43]), door: g.roll(0.5) ? 1 : -1) }
            scatter(8, minR: R * 0.3, maxR: R) { newspaperBox($0, count: 3) }
            scatter(8, minR: R * 0.4, maxR: R) { bench($0) }
            scatter(8, minR: R * 0.4, maxR: R) { trashBin($0) }
            scatter(8, minR: R * 0.5, maxR: R) { streetLamp($0) }
            scatter(8, minR: R * 0.4, maxR: R) { hedgePlanter($0) }
        case 1:
            for _ in 0..<3 { scatter(10, minR: R * 0.2, maxR: R * 0.8) { foodCart($0, tint: g.pick(accents)) } }
            for _ in 0..<2 { scatter(10, minR: 0, maxR: R * 0.5) { cafeTable($0, seats: 4) } }
            scatter(8, minR: R * 0.5, maxR: R) { trashBin($0, kind: .recycling) }
            scatter(8, minR: R * 0.5, maxR: R) { trashBin($0) }
            scatter(8, minR: R * 0.3, maxR: R) { lampPost($0) }
        case 2:
            for _ in 0..<2 { scatter(10, minR: R * 0.3, maxR: R) { bench($0, length: 2.0) } }
            for _ in 0..<2 { scatter(10, minR: R * 0.2, maxR: R) { streetTree($0) } }
            scatter(8, minR: R * 0.3, maxR: R) { planterBox($0, plants: .flowers) }
            scatter(8, minR: R * 0.4, maxR: R) { hedgePlanter($0) }
            scatter(8, minR: R * 0.5, maxR: R) { trashBin($0) }
            scatter(8, minR: 0, maxR: R * 0.3) { concreteBench($0) }
        case 3:
            for _ in 0..<2 { scatter(10, minR: 0, maxR: R * 0.6) { utilityCabinet($0, width: g.roll(0.5) ? 1.2 : 0.9) } }
            scatter(10, minR: R * 0.3, maxR: R) { utilityPole($0) }
            scatter(8, minR: R * 0.3, maxR: R) { bollard($0, count: 3, heavy: true) }
            scatter(8, minR: R * 0.3, maxR: R) { signPost($0, kind: .oneWay) }
            scatter(8, minR: R * 0.4, maxR: R) { crowdBarrier($0) }
        default:
            scatter(12, minR: 0, maxR: R * 0.4) { busShelter($0, width: 3.2, accent: g.pick([48, 49, 53]), ad: g.pick(accents)) }
            scatter(8, minR: R * 0.3, maxR: R) { signPost($0, kind: .busStop) }
            scatter(8, minR: R * 0.3, maxR: R) { bikeShare($0, docks: 4) }
            scatter(8, minR: R * 0.3, maxR: R) { trashBin($0, kind: .recycling) }
            scatter(8, minR: R * 0.4, maxR: R) { streetLamp($0) }
        }
        return placed
    }

    static func poles(_ g: StreetGround, _ a: float2, _ b: float2, _ spacingIn: Float) -> Int {
        let spacing = max(spacingIn, 6)
        let L = length(b - a)
        guard L > 1 else { return 0 }
        let d = (b - a) / L
        let n = float2(-d.y, d.x)
        let turn = turnAlong(d)
        var placed: [Placer?] = []
        var t: Float = 0
        while t <= L {
            let c = a + d * t
            var got: Placer?
            for o: Float in [0, 0.8, -0.8] {
                let q = c + n * o
                let p = g.at(q, turn)
                if utilityPole(p) { got = p; break }
            }
            placed.append(got)
            t += spacing
        }
        var count = 0
        for i in 0..<placed.count {
            guard let p = placed[i] else { continue }
            count += 1
            if i + 1 < placed.count, let q = placed[i + 1] {
                let delta = float2(q.origin.x - p.origin.x, q.origin.z - p.origin.z)
                poleWires(p.stFree, toward: float2(dot(delta, p.right), dot(delta, p.forward)))
            }
        }
        return count
    }

    static func bollards(_ g: StreetGround, _ a: float2, _ b: float2, _ run: Int, _ heavy: Bool) -> Int {
        let L = length(b - a)
        guard L > 1 else { return 0 }
        let d = (b - a) / L
        let turn = turnAlong(d)
        let sp: Float = heavy ? 1.5 : 1.3
        let runLen = Float(max(1, run) - 1) * sp + 0.5
        var t: Float = runLen * 0.5 + 0.3
        var placed = 0
        while t + runLen * 0.5 < L {
            let c = a + d * t
            if bollard(g.at(c, turn), count: run, spacing: sp, heavy: heavy) { placed += 1 }
            t += runLen + 3.0
        }
        return placed
    }

    static func trees(_ g: StreetGround, _ a: float2, _ b: float2, _ spacingIn: Float) -> Int {
        let spacing = max(spacingIn, 3)
        let L = length(b - a)
        guard L > 1 else { return 0 }
        let d = (b - a) / L
        let n = float2(-d.y, d.x)
        var t = spacing * 0.5
        var placed = 0
        while t < L {
            let c = a + d * t
            for o: Float in [0, 0.7, -0.7] {
                let q = c + n * o
                if streetTree(g.at(q, 0), height: g.rng.range(4.6, 6.0)) { placed += 1; break }
            }
            t += spacing * g.rng.range(0.9, 1.15)
        }
        return placed
    }
}

fileprivate extension StreetGround {
    func range(_ a: Float, _ b: Float) -> Float { rng.range(a, b) }
}

// MARK: - showcase

extension KitStreet {
    /// A stage for an arrangement in the gallery: a slot with a raised sidewalk, an optional building wall at the back
    /// and roads along the front and the right-hand side. Behaves like the map for `reserve`: walls and roads refuse pieces.
    fileprivate static func stage(_ g: DecorGallery, _ name: String, w: Float, d: Float, wall: Bool = false, roadFront rf: Float = 0,
                                  roadRight rr: Float = 0, seed: UInt64) -> (StreetGround, WRect, Placer) {
        let p = g.slot(name, width: w, depth: d)
        let y = p.origin.y
        let x0 = p.origin.x - w * 0.5, x1 = p.origin.x + w * 0.5, z0 = p.origin.z, z1 = p.origin.z + d
        let area = p.area as? RoomArea
        let b = g.b
        let paved = wall || rf > 0 || rr > 0
        let walk: Float = paved ? 0.12 : 0
        if paved {
            b.box(x0, x1 - rr, z0, z1 - rf, y, y + walk, .concrete, tint: CityTint.lightConcrete, flags: CityBox.solid)
        }
        if rf > 0 {
            b.box(x0, x1, z1 - rf, z1, y, y + 0.03, .asphalt, tint: CityTint.asphalt, flags: CityBox.solid)
            area?.keep.append(WRect(x0, x1, z1 - rf, z1))
        }
        if rr > 0 {
            b.box(x1 - rr, x1, z0, z1 - rf, y, y + 0.03, .asphalt, tint: CityTint.asphalt, flags: CityBox.solid)
            area?.keep.append(WRect(x1 - rr, x1, z0, z1))
        }
        if wall {
            b.box(x0, x1, z0, z0 + 0.8, y, y + 3.6, .plaster, tint: CityTint.wall(0), flags: CityBox.solid)
            area?.keep.append(WRect(x0, x1, z0, z0 + 0.8))
        }
        let g2 = StreetGround(rng: SplitMix(seed),
                              spot: { x, z, turn in Placer(b, origin: float3(x, y + walk, z), facing: turn, area: area, interior: false, ctx: nil) },
                              isRoad: { x, z in (rf > 0 && z > z1 - rf) || (rr > 0 && x > x1 - rr) })
        return (g2, WRect(x0, x1, z0, z1), p)
    }

    static func showcase(_ g: DecorGallery) {
        func slot(_ n: String, _ w: Float, _ d: Float) -> Placer { g.slot(n, width: w, depth: d) }

        // Seating and shelter.
        bench(slot("bench", 3, 2))
        concreteBench(slot("concrete_bench", 3.4, 2))
        busShelter(slot("bus_shelter", 5, 3))
        do {
            let p = slot("cafe_table", 6, 3)
            cafeTable(p.moved(-1.6, 0), seats: 4)
            cafeTable(p.moved(1.6, 0), seats: 2, umbrella: false, tint: 36)
        }
        // Bollards, planters, trees.
        do {
            let p = slot("bollards", 9, 2)
            bollard(p.moved(-3.2, 0), count: 1)
            bollard(p.moved(0.5, 0), count: 4)
            bollard(p.moved(3.8, 0), count: 2, heavy: true)
        }
        do {
            let p = slot("planters", 11, 3)
            planterBox(p.moved(-4, 0), plants: .shrubs)
            planterBox(p.moved(0, 0), plants: .flowers)
            planterBox(p.moved(4, 0), plants: .grass)
        }
        hedgePlanter(slot("hedge_planter", 4, 2))
        do {
            let p = slot("flower_pots", 4, 2)
            flowerPot(p.moved(-0.9, 0))
            flowerPot(p.moved(1.0, 0), large: true)
        }
        streetTree(slot("street_tree", 5, 3))
        // Lighting and signals.
        do {
            let p = slot("street_lamps", 8, 4)
            streetLamp(p.moved(-2, 0))
            streetLamp(p.moved(2, 0), double: true, banner: 36)
        }
        do {
            let p = slot("lamp_posts", 5, 2)
            lampPost(p.moved(-1.2, 0))
            lampPost(p.moved(1.4, 0), branches: 3)
        }
        moonlightTower(slot("moonlight_tower", 6, 4))
        trafficLight(slot("traffic_light", 8, 6))
        pedSignal(slot("ped_signal", 3, 2))
        do {
            let p = slot("utility_poles", 18, 3)
            let a = p.moved(-7, 0), b = p.moved(7, 0)
            utilityPole(a, toward: float2(14, 0))
            utilityPole(b)
        }
        postClock(slot("post_clock", 3, 2))
        // Street furniture.
        do {
            let p = slot("newspaper_boxes", 6, 2)
            newspaperBox(p.moved(-1.8, 0), count: 1)
            newspaperBox(p.moved(1.2, 0), count: 3)
        }
        hydrant(slot("hydrant", 3, 2))
        do {
            let p = slot("bike_racks", 11, 4)
            bikeRack(p.moved(-3.6, 0), loops: 3)
            bikeRack(p.moved(2.6, 0), loops: 4, bikes: 3)
        }
        do {
            let p = slot("signposts", 10, 2)
            let kinds: [SignKind] = [.stop, .speedLimit, .noParking, .oneWay, .busStop, .streetName]
            for (i, k) in kinds.enumerated() { signPost(p.moved(-4.2 + Float(i) * 1.7, 0), kind: k) }
        }
        do {
            let p = slot("bins", 4, 2)
            trashBin(p.moved(-0.8, 0))
            trashBin(p.moved(0.8, 0), kind: .recycling)
        }
        do {
            let p = slot("parking", 4, 2)
            parkingMeter(p.moved(-1, 0))
            payStation(p.moved(1, 0))
        }
        do {
            let p = slot("utility_cabinets", 6, 2)
            utilityCabinet(p.moved(-1.5, 0))
            utilityCabinet(p.moved(1.5, 0), width: 0.8, height: 1.2)
        }
        postBox(slot("post_box", 3, 2))
        crowdBarrier(slot("crowd_barrier", 3.4, 2))
        // Stands and stalls.
        do {
            let p = slot("kiosks", 12, 5)
            kiosk(p.moved(-3, 0))
            kiosk(p.moved(3.5, 0), tint: 35, door: -1)
        }
        adColumn(slot("ad_column", 3, 3))
        foodCart(slot("food_cart", 4, 3))
        bikeShare(slot("bike_share", 6, 3))
        do {
            let p = slot("crosswalk", 9, 7)
            let o = p.origin
            g.b.box(o.x - 4.5, o.x + 4.5, o.z, o.z + 7, o.y, o.y + 0.02, .asphalt, tint: CityTint.asphalt, flags: CityBox.solid)
            crosswalk(p, width: 3.2, length: 6)
        }

        // Arrangements.
        do {
            let (st, r, _) = stage(g, "dressSidewalk", w: 48, d: 9.2, wall: true, roadFront: 3, seed: 11)
            _ = sidewalk(st, float2(r.x0 + 2, r.z0 + 3.4), float2(r.x1 - 2, r.z0 + 3.4), density: 1)
        }
        do {
            let (st, r, _) = stage(g, "busStop", w: 16, d: 9.2, wall: true, roadFront: 3, seed: 5)
            _ = busStopAt(st, at: float2((r.x0 + r.x1) * 0.5, r.z0 + 3.6), toward: float2(0, 1))
        }
        do {
            let (st, r, _) = stage(g, "cafeTerrace", w: 28, d: 12, wall: true, roadFront: 3, seed: 9)
            _ = terraceIn(st, float2(r.x0 + 2, r.z0 + 1.4), float2(r.x1 - 2, r.z0 + 1.4), 2)
        }
        do {
            let (st, r, _) = stage(g, "utilityLine", w: 44, d: 8, seed: 13)
            _ = poles(st, float2(r.x0 + 3, r.z0 + 3), float2(r.x1 - 3, r.z0 + 3), 16)
        }
        do {
            let (st, r, _) = stage(g, "bollardLine", w: 30, d: 6, seed: 17)
            _ = bollards(st, float2(r.x0 + 1, r.z0 + 3), float2(r.x1 - 1, r.z0 + 3), 4, false)
        }
        do {
            let (st, r, _) = stage(g, "treeLine", w: 32, d: 8, seed: 19)
            _ = trees(st, float2(r.x0 + 1, r.z0 + 3), float2(r.x1 - 1, r.z0 + 3), 9)
        }
        do {
            let (st, r, _) = stage(g, "streetCorner", w: 18, d: 18, wall: true, roadFront: 4, roadRight: 4, seed: 7)
            _ = cornerAt(st, at: float2(r.x1 - 4.4, r.z1 - 4.4), toward: float2(1, 1))
        }
        do {
            let (st, r, _) = stage(g, "plaza", w: 40, d: 30, seed: 3)
            _ = plazaIn(st, r.inset(1))
        }
        for th in 0..<5 {
            let (st, r, _) = stage(g, "cluster\(th)", w: 20, d: 20, seed: 20 + UInt64(th))
            _ = clusterIn(st, r.center, 8, th)
        }
    }
}
