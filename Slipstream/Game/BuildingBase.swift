import Foundation
import simd

// What a building stands on where the ground slopes: a plinth of its own stone with a coping under the walls and, where
// it stands tall enough over the street below, garage doors in it; and the steps from its doors down to the street,
// which turn along the wall rather than run out across the pavement.
extension CityBuilder {
    /// How much the ground may fall under a building before the place is no good for it: a house's lot less than a
    /// block of flats', whose lowest storey can be all plinth on the downhill side.
    func steepestLot(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float) -> Float {
        let across = Swift.min(x1 - x0, z1 - z0)
        return !onSlopes ? 3.5 : across > 15 ? 8 : across > 12 ? 6.2 : 4.6
    }

    /// The foundation, from under the lowest ground up to the ground floor.
    func plinth(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float, low glo: Float, top base: Float, wall mat: CityMat, tint: UInt8) {
        guard onSlopes, base - glo > 1.5 else {
            box(x0, x1, z0, z1, glo - 0.6, base, .concrete, tint: CityTint.darkConcrete, flags: CityBox.solid | CityBox.noBottom)
            return
        }
        let stone: (CityMat, UInt8)
        switch mat {
        case .brick, .sootbrick, .ashlar, .wood, .limewash: stone = (.ashlar, CityTint.limestone)
        case .plaster, .dressed: stone = (.dressed, mat == .dressed ? tint : CityTint.limestone)
        default: stone = (.dressed, CityTint.wall(6))
        }
        box(x0, x1, z0, z1, glo - 0.6, base, stone.0, tint: stone.1, flags: CityBox.solid | CityBox.noBottom)
        box(x0 - 0.05, x1 + 0.05, z0 - 0.05, z1 + 0.05, base - 0.34, base - 0.04, .dressed, tint: CityTint.lightConcrete, flags: CityBox.small)
        guard base - glo > 3.2, Swift.min(x1 - x0, z1 - z0) > 15 else { return }
        // Garage doors at the street's level, a bay apart, wherever there is height for one.
        for side in Side.allCases {
            let along = side == .north || side == .south
            let lo = along ? x0 : z0, hi = along ? x1 : z1
            let face = side == .north ? z0 : side == .south ? z1 : side == .west ? x0 : x1, out: Float = side == .north || side == .west ? -1 : 1
            func street(_ a: Float) -> Float { along ? ground(a, face + out * 0.5) : ground(face + out * 0.5, a) }
            func panel(_ a0: Float, _ a1: Float, _ d: Float, _ y0: Float, _ y1: Float, _ m: CityMat, _ t: UInt8) {
                let w0 = Swift.min(face, face + out * d), w1 = Swift.max(face, face + out * d)
                if along { box(a0, a1, w0, w1, y0, y1, m, tint: t, flags: CityBox.small) } else { box(w0, w1, a0, a1, y0, y1, m, tint: t, flags: CityBox.small) }
            }
            let bays = Int((hi - lo - 2) / 6.4)
            guard bays > 0 else { continue }
            for k in 0..<bays {
                let mid = (lo + hi) * 0.5 + (Float(k) - Float(bays - 1) * 0.5) * 6.4
                let foot = Swift.max(street(mid - 1.7), street(mid), street(mid + 1.7)), low = Swift.min(street(mid - 1.7), street(mid + 1.7))
                guard base - foot > 2.95, foot - low < 0.8 else { continue }
                panel(mid - 1.85, mid + 1.85, 0.05, low - 0.2, foot + 2.5, .concrete, CityTint.lightConcrete)
                panel(mid - 1.6, mid + 1.6, 0.08, low - 0.2, foot + 2.3, .metal, CityTint.wall(6))
            }
        }
    }

    /// Steps from a door down to the ground outside. The door is at `at` along its wall, which runs from `lo` to `hi` at
    /// `wall`; `base` is its threshold, `bottom` somewhere under the ground.
    func doorSteps(_ side: Side, at: Float, wall: Float, lo: Float, hi: Float, base: Float, bottom: Float) {
        let along = side == .north || side == .south
        let out: Float = side == .north || side == .west ? -1 : 1
        func ground(_ a: Float, _ o: Float) -> Float { along ? self.ground(a, wall + out * o) : self.ground(wall + out * o, a) }
        func put(_ a0: Float, _ a1: Float, _ o0: Float, _ o1: Float, _ top: Float) {
            let w0 = Swift.min(wall + out * o0, wall + out * o1), w1 = Swift.max(wall + out * o0, wall + out * o1)
            let flags = CityBox.solid | CityBox.small | CityBox.noBottom
            if along { box(a0, a1, w0, w1, bottom, top, .concrete, tint: CityTint.lightConcrete, flags: flags) }
            else { box(w0, w1, a0, a1, bottom, top, .concrete, tint: CityTint.lightConcrete, flags: flags) }
        }
        let drop = base - ground(at, 0.8)
        guard drop > 0.28 else { return }
        if drop < 1.3 || !onSlopes {
            let count = Int((drop / 0.24).rounded(.up))
            for k in 0..<count {
                // (On a hill they go down on all three sides, so that nobody running along the wall comes up against them.)
                let wide: Float = onSlopes ? 1 + Float(k) * 0.32 : 1
                put(Swift.max(at - wide, Swift.min(lo, at - 1)), Swift.min(at + wide, Swift.max(hi, at + 1)), onSlopes ? 0 : Float(k) * 0.32, Float(k + 1) * 0.32,
                    base - Float(k + 1) * drop / Float(count + 1))
            }
            return
        }
        // A landing, and a flight down along the wall, whichever way meets the ground in fewer steps (and fits).
        let deep: Float = 1.4, rise: Float = 0.2, tread: Float = 0.3
        func flight(_ way: Float) -> (steps: Int, over: Float) {
            var k = 0
            while k < 45, base - Float(k + 1) * rise > ground(at + way * (1 + (Float(k) + 0.5) * tread), deep * 0.5) + 0.04 { k += 1 }
            let end = at + way * (1 + Float(k) * tread)
            return (k, Swift.max(lo - end, end - hi, 0))
        }
        let a = flight(-1), b = flight(1)
        let way: Float = Float(a.steps) + a.over * 40 < Float(b.steps) + b.over * 40 ? -1 : 1
        let steps = way < 0 ? a.steps : b.steps
        put(at - 1.0, at + 1.0, 0, deep, base - 0.02)
        for k in 0..<steps {
            let p = at + way * (1 + Float(k) * tread), q = at + way * (1 + Float(k + 1) * tread)
            put(Swift.min(p, q), Swift.max(p, q), 0, deep, base - Float(k + 1) * rise)
        }
        // And one down the other way where there is room, so that nobody running along the wall comes up against the
        // landing's blank end.
        let other = way < 0 ? b : a
        let both = other.steps > 0 && other.steps <= 12 && other.over == 0
        if both {
            for k in 0..<other.steps {
                let p = at - way * (1 + Float(k) * tread), q = at - way * (1 + Float(k + 1) * tread)
                put(Swift.min(p, q), Swift.max(p, q), 0, deep, base - Float(k + 1) * rise)
            }
        }
        // A rail round the landing and down the flight.
        func at3(_ a: Float, _ o: Float, _ y: Float) -> float3 { along ? float3(a, y, wall + out * o) : float3(wall + out * o, y, a) }
        let o = deep - 0.06, back = at - way * 0.95, turn = at + way * 0.95
        let foot = at + way * (1 + Float(steps) * tread), footY = base - Float(steps) * rise
        if both {
            beam(at3(back, o, base + 0.95), at3(at - way * (1 + Float(other.steps) * tread), o, base - Float(other.steps) * rise + 0.95), radius: 0.03, .iron)
            beam(at3(at - way * (1 + Float(other.steps) * tread), o, base - Float(other.steps) * rise - 0.3),
                 at3(at - way * (1 + Float(other.steps) * tread), o, base - Float(other.steps) * rise + 0.95), radius: 0.025, .iron)
        } else {
            beam(at3(back, 0.02, base + 0.95), at3(back, o, base + 0.95), radius: 0.03, .iron)
        }
        beam(at3(back, o, base + 0.95), at3(turn, o, base + 0.95), radius: 0.03, .iron)
        beam(at3(turn, o, base + 0.95), at3(foot, o, footY + 0.95), radius: 0.03, .iron)
        let posts = Swift.max(1, Int((Float(steps) * tread / 1.6).rounded()))
        beam(at3(back, o, base - 0.1), at3(back, o, base + 0.95), radius: 0.025, .iron)
        for k in 0...posts {
            let f = Float(k) / Float(posts), p = turn + (foot - turn) * f, y = base + (footY - base) * f
            beam(at3(p, o, y - 0.3), at3(p, o, y + 0.95), radius: 0.025, .iron)
        }
    }
}
