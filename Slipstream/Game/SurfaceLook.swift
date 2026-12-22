import Foundation
import simd

// What a point on the map's surfaces is made of, and its colour, for what a bullet knocks off it (`Effects.strike`) and
// the dust a blast lifts. Looks only: found from the map as built, so every Mac finds the same without being told.

extension Game {
    func findSurfaces() {
        effects.groundAt = { [unowned self] p in
            let g = world.groundHeight(at: p + float3(0, 0.4, 0))
            return world.waterLevel(p.x, p.z).map { Swift.max($0, g) } ?? g
        }
        effects.markable = { [unowned self] p, n in world.shotCast(origin: p + n * 0.15, dir: -n, maxT: 0.3) != nil }
        effects.surfaceAt = { [unowned self] p, n, metal in surface(at: p, normal: n, metal: metal) }
    }

    func surface(at p: float3, normal n: float3, metal: Bool) -> (Effects.Surface, float3) {
        if let w = world.waterLevel(p.x, p.z), p.y <= w + 0.01 { return (.water, float3(0.5, 0.55, 0.55)) }
        if metal { return (.metal, float3(0.34, 0.34, 0.35)) }
        let r: Float = 0.12
        guard let city = map.city else {
            // The small maps: the nearest of their boxes.
            for b in map.boxes where p.x > b.box.min.x - r && p.x < b.box.max.x + r && p.y > b.box.min.y - r && p.y < b.box.max.y + r
                && p.z > b.box.min.z - r && p.z < b.box.max.z + r {
                if b.walk == .window { return (.glass, float3(0.6, 0.66, 0.66)) }
                switch b.mat {
                case .wood: return (.wood, float3(0.42, 0.30, 0.18))
                case .lawn, .forest, .dirt: return (.earth, float3(0.30, 0.23, 0.16))
                case .brick, .sootbrick: return (.stone, float3(0.42, 0.24, 0.18))
                case .ground, .sandstone, .gravel: return (.stone, float3(0.55, 0.46, 0.34))
                case .linen: return (.wood, float3(0.6, 0.55, 0.45))
                default: return (.stone, float3(0.55, 0.52, 0.47))
                }
            }
            return n.y > 0.7 ? (.earth, float3(0.42, 0.34, 0.24)) : (.stone, float3(0.52, 0.48, 0.42))
        }
        if n.y > 0.5, let t = world.terrain, abs(t.height(p.x, p.z) - p.y) < 0.1 {
            switch city.groundType(p.x, p.z) {
            case .grass, .dryGrass, .forest, .dirt, .track, .mud, .turf: return (.earth, float3(0.31, 0.24, 0.17))
            case .sand: return (.sand, float3(0.56, 0.46, 0.32))
            case .asphalt, .parking: return (.stone, float3(0.24, 0.235, 0.23))
            case .rock, .gravel: return (.stone, float3(0.42, 0.38, 0.33))
            default: return (.stone, float3(0.47, 0.45, 0.42))
            }
        }
        // A box of the city: the thinnest there, so that a pane is found before the wall it is in.
        let at = AABB(min: p - r, max: p + r)
        var best: (box: CityBox, thin: Float)?
        for i in boxesTouching(at, in: city) {
            let b = city.boxes[i]
            guard b.flags & CityBox.hidden == 0 else { continue }
            let e = b.max - b.min
            let thin = Swift.min(e.x, Swift.min(e.y, e.z))
            if thin < best?.thin ?? .greatestFiniteMagnitude { best = (b, thin) }
        }
        if let b = best?.box {
            if b.walk == .window || isPane(b, p, n) { return (.glass, float3(0.6, 0.66, 0.66)) }
            return Game.surface(of: b.mat)
        }
        if let st = city.structure {
            for k in st.buildings(near: at, margin: 0.6) { return Game.surface(of: st.buildings[Int(k)].wallMat) }
        }
        return (.stone, float3(0.5, 0.47, 0.42))
    }

    private static func surface(of m: CityMat) -> (Effects.Surface, float3) {
        switch m {
        case .wood: return (.wood, float3(0.42, 0.30, 0.18))
        case .linen: return (.wood, float3(0.6, 0.55, 0.45))
        case .brick, .sootbrick: return (.stone, float3(0.42, 0.24, 0.18))
        case .sandstone, .ashlar, .dressed: return (.stone, float3(0.55, 0.47, 0.36))
        case .plaster, .limewash, .white: return (.stone, float3(0.62, 0.59, 0.54))
        case .roof: return (.stone, float3(0.28, 0.25, 0.23))
        case .turf, .drygrass, .lawn, .forest, .dirt, .caliche: return (.earth, float3(0.31, 0.24, 0.17))
        default: return m.isMetal ? (.metal, float3(0.34, 0.34, 0.35)) : (.stone, float3(0.48, 0.46, 0.43))
        }
    }

    /// Whether `p` is on one of the windows painted on a box (`FacadeStyle`).
    private func isPane(_ b: CityBox, _ p: float3, _ n: float3) -> Bool {
        guard b.facade & 15 != 0, Int(b.facade & 15) < FacadeStyle.styles.count, abs(n.y) < 0.4 else { return false }
        let s = FacadeStyle.styles[Int(b.facade & 15)]
        let alongX = abs(n.z) > abs(n.x)
        let hw = (alongX ? b.max.x - b.min.x : b.max.z - b.min.z) * 0.5
        let a = alongX ? p.x - (b.min.x + b.max.x) * 0.5 : p.z - (b.min.z + b.max.z) * 0.5
        let y = p.y - b.min.y, f = Int(y / s.fh), up = y - Float(f) * s.fh
        guard s.ww > 0, y > 0, up > s.sill, up < s.head, s.floorHasWindows(f, height: (b.facadeTop > 0 ? b.facadeTop : b.max.y) - b.min.y) else { return false }
        let k = (a / s.sp).rounded()
        return abs(a - k * s.sp) < s.ww * 0.5 && abs(k) * s.sp + s.ww * 0.5 <= hw - FacadeStyle.margin
    }

    /// The city's boxes that touch `r`, by the chunks they are filed in.
    private func boxesTouching(_ r: AABB, in city: CityModel) -> [Int] {
        var out: [Int] = [], seen = Set<Int>()
        for dz in [-32, 0, 32] as [Float] {
            for dx in [-32, 0, 32] as [Float] where seen.insert(city.chunkIndex(r.min.x + dx, r.min.z + dz)).inserted {
                for i in city.chunks[city.chunkIndex(r.min.x + dx, r.min.z + dz)].boxes where city.boxes[i].aabb.overlaps(r) { out.append(i) }
            }
        }
        return out
    }
}
