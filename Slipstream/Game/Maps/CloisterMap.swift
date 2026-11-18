import Foundation
import simd

// Cloister: an original stone hill monastery and the small town below it, on a misty morning. The ground climbs
// from west to east, so attackers start low in the town's Porta square and defenders high in the monks' garden.
// Three routes run east, joined by cross-links. Site A is the open cloister (north-east), arcades around a garth
// with a fountain. Site B is the roofed chapel (south-east), a pillared hall lit by lanterns. Between them lies
// the Almoner's Yard with the bell tower, which the middle route climbs into up the Long Steps.
//
// Floor levels, in metres. Navigation can't walk above 3 m.
private let L1: Float = 0.9
private let L2: Float = 1.8
private let L3: Float = 2.7

/// Gives decorative top faces slightly different heights, so overlapping ones never share a plane.
private var clSerial = 0
private var clHedgeSerial = 0
private func clJitter() -> Float {
    clSerial += 1
    return Float(clSerial % 29) * 0.0011
}

extension GameMap {
    func buildCloister() {
        clSerial = 0
        environment = MapEnvironment(
            skyFile: "sky_cloister.jpg",
            // Located from the brightest part of the image; low in the north-north-west, so nobody starts staring at it.
            sunDirection: normalize(float3(-0.1684, 0.475, -0.8637)),
            sunColor: float3(1.0, 0.89, 0.74) * 2.3,
            ambient: 1.85,
            fogColor: float3(0.69, 0.71, 0.74),
            fogDensity: 0.0026,
            exposure: 1.0)
        playArea = AABB(min: float3(-60, 0, -48), max: float3(60, 0, 48))

        siteA = AABB(min: float3(2, 1, -39), max: float3(28, 6, -13))
        siteB = AABB(min: float3(3, 1, 16), max: float3(29, 6, 38))
        attackerBuy = AABB(min: float3(-58, -1, -15.5), max: float3(-40, 4, 15.5))
        defenderBuy = AABB(min: float3(45, 1.5, -22), max: float3(59.5, 7, 22))
        attackerSpawns = [float3(-52, 0, 0), float3(-52, 0, -5), float3(-52, 0, 5), float3(-48, 0, -3), float3(-48, 0, 3)]
        defenderSpawns = [float3(54, L3, 0), float3(54, L3, -5), float3(54, L3, 5), float3(57, L3, -3), float3(57, L3, 3)]
        attackerFacing = -.pi / 2
        defenderFacing = .pi / 2
        holdA = [
            HoldSpot(position: float3(26.5, L2, -37.5), look: float3(2, 3, -30)),
            HoldSpot(position: float3(3.3, L2, -14.3), look: float3(15, 3, -14)),
            HoldSpot(position: float3(20, L2, -21), look: float3(3, 3, -30)),
            HoldSpot(position: float3(10, L2, -21), look: float3(15, 3, -13)),
            HoldSpot(position: float3(26.5, L2, -14.3), look: float3(15, 3, -14)),
            HoldSpot(position: float3(-0.5, L2, -19), look: float3(-9, 1.5, -14)),
            HoldSpot(position: float3(-9, L2, -26), look: float3(-9, 1.5, -14)),
            HoldSpot(position: float3(8, L2, -9), look: float3(-4, 2, 0)),
        ]
        holdB = [
            HoldSpot(position: float3(25.5, L2 + 0.6, 27), look: float3(3, 3, 27)),
            HoldSpot(position: float3(5, L2, 18), look: float3(13.7, 3, 16)),
            HoldSpot(position: float3(5, L2, 36), look: float3(15.7, 3, 38)),
            HoldSpot(position: float3(23, L2, 36), look: float3(3, 3, 27)),
            HoldSpot(position: float3(23, L2, 18), look: float3(13.7, 3, 16)),
            HoldSpot(position: float3(-10, L2, 41), look: float3(-15, 2, 33)),
            HoldSpot(position: float3(0, L2, 5.2), look: float3(-8, 1.5, 1)),
            HoldSpot(position: float3(30, L2, 6), look: float3(19, 3, 10)),
        ]
        // Index 0 north, 1 middle, 2 south, 3 the dyers' stair.
        lanes = [
            [float3(-36, 0, -24), float3(-31, 0, -39.5), float3(-12, L2, -40)],
            [float3(-24, 0, -8), float3(-9, 0, -2)],
            [float3(-28, 0, 16), float3(-20, L1, 33), float3(-9, L2, 32)],
            [float3(-26, 0, 8), float3(-11, 0, 6), float3(-9, L2, 19)],
        ]
        preferredLane = [0, 2]
        lineUpOrigin = float3(9.2, L2, 6.6)
        menuCenter = float3(6, 2, 0)
        menuRadius = 44
        menuHeight = 21

        clGround()
        clTown()
        clTerrace()
        clYard()
        clCloister()
        clChapel()
        clBackCourts()
        clGarden()
        clBackdrop()
        clTownProps()
        clWayfinding()
    }
}

// MARK: - building blocks

private extension GameMap {
    /// A paving surface just above `y`. Don't overlap two of these.
    func clCap(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float, _ y: Float, _ mat: Mat) {
        b(x0, x1, z0, z1, y, y + 0.02, mat, solid: false)
    }

    /// A raised floor: a solid mass up to `y`. Navigation only stacks 2.2 m at a time, so tall ones are two boxes.
    func clBlock(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float, _ y: Float, _ side: Mat = .sandstone, top: Mat? = nil) {
        if y <= 2.1 {
            b(x0, x1, z0, z1, 0, y, side)
        } else {
            b(x0, x1, z0, z1, 0, 1.8, side)
            b(x0, x1, z0, z1, 1.8, y, side)
        }
        if let t = top { clCap(x0, x1, z0, z1, y, t) }
    }

    /// Steps between two levels at 0.3 m a rise. The treads stand on whatever solid is at `from`.
    func clFlight(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float, from: Float, to: Float, axis: Character, ascending: Bool, _ mat: Mat = .dressed) {
        let rises = Int(((to - from) / 0.3).rounded())
        let treads = rises - 1
        for i in 0..<treads {
            let h = from + 0.3 * Float(i + 1)
            let f0 = Float(i) / Float(treads), f1 = Float(i + 1) / Float(treads)
            if axis == "x" {
                let span = x1 - x0
                let (a0, a1) = ascending ? (x0 + span * f0, x0 + span * f1) : (x1 - span * f1, x1 - span * f0)
                b(a0, a1, z0, z1, from, h, mat)
            } else {
                let span = z1 - z0
                let (a0, a1) = ascending ? (z0 + span * f0, z0 + span * f1) : (z1 - span * f1, z1 - span * f0)
                b(x0, x1, a0, a1, from, h, mat)
            }
        }
    }

    /// A free-standing wall with a stone coping. Low ones float a hair above the floor (their foot is drawn) so bots
    /// don't plan to stand on top of them.
    func clWall(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float, _ y0: Float, _ y1: Float, _ mat: Mat = .sandstone) {
        if y1 - y0 < 2.2 {
            b(x0, x1, z0, z1, y0 + 0.05, y1, mat)
            b(x0, x1, z0, z1, y0, y0 + 0.06, mat, solid: false)
        } else {
            b(x0, x1, z0, z1, y0, y1, mat)
        }
        b(x0 - 0.05, x1 + 0.05, z0 - 0.05, z1 + 0.05, y1, y1 + 0.1 + clJitter(), .dressed, solid: false)
    }

    /// Low cover navigation won't try to stand on: it floats a hair above the floor, hidden by what's drawn around it.
    func clLow(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float, _ floor: Float, _ h: Float, _ mat: Mat) {
        b(x0, x1, z0, z1, floor + 0.05, floor + h, mat)
        b(x0, x1, z0, z1, floor, floor + 0.05, .sandstone, solid: false)
    }

    /// A hipped clay roof over a footprint, from the nearest generated proportion.
    func clRoof(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float, y: Float, eave: Float = 0.38) {
        let dx = x1 - x0 + 2 * eave, dz = z1 - z0 + 2 * eave
        let w = Swift.min(dx, dz), l = Swift.max(dx, dz)
        let choices: [Int] = [100, 125, 150, 175, 200, 225, 250, 275, 300, 350, 400]
        let best = choices.min { abs(Float($0) / 100 - l / w) < abs(Float($1) / 100 - l / w) }!
        let r = Float(best) / 100
        let s = (w / 10 + l / (10 * r)) * 0.5
        prop("cl_hip_\(best)", (x0 + x1) * 0.5, (z0 + z1) * 0.5, y: y, yaw: dx >= dz ? 0 : 90, scale: s, solid: false)
    }

    /// One decorative box on a wall. `a` runs along the wall, `out` away from it.
    func clOnWall(_ face: Character, _ wall: Float, _ a0: Float, _ a1: Float, _ y0: Float, _ y1: Float, _ out0: Float, _ out1: Float, _ mat: Mat) {
        switch face {
        case "N": b(a0, a1, wall - out1, wall - out0, y0, y1, mat, solid: false)
        case "S": b(a0, a1, wall + out0, wall + out1, y0, y1, mat, solid: false)
        case "E": b(wall + out0, wall + out1, a0, a1, y0, y1, mat, solid: false)
        default: b(wall - out1, wall - out0, a0, a1, y0, y1, mat, solid: false)
        }
    }

    /// A window with a stone surround: open shutters folded back over a dark pane, or closed shutters.
    func clWindow(_ face: Character, _ wall: Float, _ a: Float, _ y: Float, closed: Bool, w: Float = 0.5, h: Float = 1.45) {
        clOnWall(face, wall, a - w - 0.09, a + w + 0.09, y - 0.1, y + h + 0.1, 0, 0.05, .dressed)
        clOnWall(face, wall, a - w - 0.16, a + w + 0.16, y - 0.16, y - 0.06, 0, 0.14, .dressed)
        if closed {
            clOnWall(face, wall, a - w, a + w, y, y + h, 0, 0.075, .wood)
        } else {
            clOnWall(face, wall, a - w, a + w, y, y + h, 0, 0.07, .shade)
            clOnWall(face, wall, a - w - 0.56, a - w - 0.09, y, y + h, 0, 0.09, .wood)
            clOnWall(face, wall, a + w + 0.09, a + w + 0.56, y, y + h, 0, 0.09, .wood)
        }
    }

    /// A plank door with a stone frame, standing on `floor`.
    func clDoor(_ face: Character, _ wall: Float, _ a: Float, floor: Float, w: Float = 0.62) {
        let s = w / 0.62
        let out = 0.055 * s
        switch face {
        case "N": prop("cl_door", a, wall - out, y: floor, yaw: 180, scale: s, solid: false)
        case "S": prop("cl_door", a, wall + out, y: floor, yaw: 0, scale: s, solid: false)
        case "E": prop("cl_door", wall + out, a, y: floor, yaw: 90, scale: s, solid: false)
        default: prop("cl_door", wall - out, a, y: floor, yaw: -90, scale: s, solid: false)
        }
    }

    /// A town house: plaster or stone over a stone plinth, shuttered windows on the faces that see a street, and a tiled roof.
    func clHouse(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float, h: Float, _ mat: Mat, base: Float = 0, faces: String = "", roof: Bool = true, skipWest: Float = 0) {
        b(x0, x1, z0, z1, 0, h, mat)
        if mat != .sandstone && mat != .ashlar {
            b(x0 - 0.04, x1 + 0.04, z0 - 0.04, z1 + 0.04, 0, base + 0.42 + clJitter(), .sandstone, solid: false)
        }
        b(x0 - 0.1, x1 + 0.1, z0 - 0.1, z1 + 0.1, h - 0.22, h + 0.02 + clJitter(), .dressed, solid: false)
        if roof { clRoof(x0, x1, z0, z1, y: h + 0.03) }
        // Rows of windows, offset from house to house so facades don't line up.
        let seed = Int(abs(x0 * 7 + z0 * 13 + h * 3))
        for face in faces {
            let horizontal = face == "N" || face == "S"
            let (a0, a1) = horizontal ? (x0 + skipWest, x1) : (z0, z1)
            let wall: Float = face == "N" ? z0 : face == "S" ? z1 : face == "E" ? x1 : x0
            let span = a1 - a0
            let count = Swift.max(Int((span - 1.4) / 3.0), 1)
            let step = span / Float(count)
            for i in 0..<count {
                let a = a0 + step * (Float(i) + 0.5)
                var y = base + 3.3
                var row = 0
                while y + 1.8 < h {
                    clWindow(face, wall, a, y, closed: (seed + i * 5 + row * 3) % 5 < 2)
                    y += 3.0
                    row += 1
                }
            }
        }
    }

    /// A lantern on a wall with its light, a little out from `wall`.
    func clLantern(_ face: Character, _ wall: Float, _ a: Float, _ y: Float, lit: Bool = false, power: Float = 1.5, radius: Float = 9) {
        let out: Float = 0.16
        let pos: float3
        switch face {
        case "N": pos = float3(a, y, wall - out)
        case "S": pos = float3(a, y, wall + out)
        case "E": pos = float3(wall + out, y, a)
        default: pos = float3(wall - out, y, a)
        }
        prop("wooden_lantern_01", pos.x, pos.z, y: y, yaw: 0, scale: 0.95, solid: false)
        clOnWall(face, wall, a - 0.02, a + 0.02, y + 0.42, y + 0.46, 0, out + 0.02, .iron)
        // Lit ones carry a glow, so they're only for places out of the daylight.
        if lit { lamps.append(Lamp(position: pos + float3(0, 0.2, 0), color: float3(1.0, 0.76, 0.46) * power, radius: radius)) }
    }

    /// A clipped hedge between two points along one axis, over a hidden collider.
    func clHedge(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float, floor: Float) {
        let alongX = x1 - x0 >= z1 - z0
        let length = Swift.max(x1 - x0, z1 - z0)
        let s = length / 5
        clHedgeSerial += 1
        prop(clHedgeSerial % 2 == 0 ? "cl_hedge" : "cl_hedge_b", (x0 + x1) * 0.5, (z0 + z1) * 0.5, y: floor, yaw: alongX ? 0 : 90, scale: s, solid: false)
        let hw = Swift.min(x1 - x0, z1 - z0) * 0.3
        let cx = (x0 + x1) * 0.5, cz = (z0 + z1) * 0.5
        let top = floor + 1.05 * s * 0.82
        if alongX {
            b(x0 + 0.25, x1 - 0.25, cz - hw, cz + hw, floor + 0.05, top, .wood)
        } else {
            b(cx - hw, cx + hw, z0 + 0.25, z1 - 0.25, floor + 0.05, top, .wood)
        }
    }

    /// A chimney poking through a roof; `y` is well inside the roof, so only its top shows.
    func clChimney(_ x: Float, _ z: Float, y: Float, top: Float, _ mat: Mat = .limewash) {
        b(x - 0.32, x + 0.32, z - 0.32, z + 0.32, y, top, mat, solid: false)
        b(x - 0.4, x + 0.4, z - 0.4, z + 0.4, top, top + 0.1 + clJitter(), .dressed, solid: false)
        b(x - 0.14, x + 0.14, z - 0.14, z + 0.14, top + 0.1, top + 0.42 + clJitter(), .brick, solid: false)
    }

    /// A timber balcony on brackets, above head height and only for looks.
    func clBalcony(_ face: Character, _ wall: Float, _ a: Float, _ y: Float, w: Float = 1.4, depth: Float = 0.85, pots: Bool = true) {
        clOnWall(face, wall, a - w, a + w, y, y + 0.08, 0, depth, .wood)
        clOnWall(face, wall, a - w, a + w, y + 0.95, y + 1.0, depth - 0.05, depth, .wood)
        clOnWall(face, wall, a - w, a - w + 0.05, y + 0.95, y + 1.0, 0, depth - 0.05, .wood)
        clOnWall(face, wall, a + w - 0.05, a + w, y + 0.95, y + 1.0, 0, depth - 0.05, .wood)
        var x = a - w + 0.1
        while x < a + w - 0.1 {
            clOnWall(face, wall, x, x + 0.04, y + 0.08, y + 0.95, depth - 0.04, depth, .wood)
            x += 0.28
        }
        for side: Float in [-1, 1] {
            let c = a + side * (w - 0.3)
            clOnWall(face, wall, c - 0.06, c + 0.06, y - 0.4, y, 0, 0.55, .wood)
        }
        guard pots else { return }
        let out: Float = 0.16
        for side: Float in [-0.62, 0.62] {
            let c = a + side * w
            switch face {
            case "N": prop("planter_pot_clay", c, wall - out, y: y + 0.08, scale: 1.3, solid: false)
            case "S": prop("planter_pot_clay", c, wall + out, y: y + 0.08, scale: 1.3, solid: false)
            case "E": prop("planter_pot_clay", wall + out, c, y: y + 0.08, scale: 1.3, solid: false)
            default: prop("planter_pot_clay", wall - out, c, y: y + 0.08, scale: 1.3, solid: false)
            }
        }
    }

    /// Washing on a line strung across an alley running north-south, from x0 to x1 at height y.
    func clLaundry(_ x0: Float, _ x1: Float, _ z: Float, _ y: Float) {
        b(x0, x1, z - 0.012, z + 0.012, y, y + 0.024, .iron, solid: false)
        var x = x0 + 0.5
        var i = 0
        while x + 0.7 < x1 - 0.3 {
            let w: Float = i % 2 == 0 ? 0.85 : 0.55, h: Float = i % 3 == 0 ? 1.1 : 0.7
            b(x, x + w, z - 0.015, z + 0.015, y - h, y - 0.002, .linen, solid: false)
            x += w + 0.35
            i += 1
        }
    }

    /// A cypress with a small collider at its foot.
    func clCypress(_ x: Float, _ z: Float, floor: Float, tall: Bool = true, scale: Float = 1) {
        prop(tall ? "cl_cypress_a" : "cl_cypress_b", x, z, y: floor, yaw: x * 37, scale: scale, solid: false)
        b(x - 0.09, x + 0.09, z - 0.09, z + 0.09, floor + 0.05, floor + 3, .wood)
        // A column of dense leaves from near the ground to the top, for sight.
        let h = (tall ? 10.5 : 8.5) * scale
        world.foliage.add(Foliage.Crown(center: float3(x, floor + h * 0.52, z), radius: (tall ? 1.8 : 1.6) * scale * 0.7, halfHeight: h * 0.46, density: 1.3))
    }

    func clOlive(_ x: Float, _ z: Float, floor: Float, a: Bool = true, scale: Float = 1) {
        prop(a ? "cl_olive_a" : "cl_olive_b", x, z, y: floor, yaw: z * 53, scale: scale, solid: false)
        b(x - 0.09, x + 0.09, z - 0.09, z + 0.09, floor + 0.05, floor + 1.15, .wood)
        let h = 3.4 * scale
        world.foliage.add(Foliage.Crown(center: float3(x, floor + h * 0.62, z), radius: (a ? 3.75 : 3.15) * scale * 0.75, halfHeight: h * 0.36, density: 0.8))
    }
}

// MARK: - the ground and the lower town

private extension GameMap {
    func clGround() {
        b(-92, 92, -72, 72, -1, 0, .ground)
        // Streets and squares at the lowest level.
        let cobbles: [(Float, Float, Float, Float)] = [
            (-58, -38, -16, 16),      // Porta square
            (-38, -33.5, -42, -12),   // north lane, going north
            (-33.5, -27.6, -42, -37), // north lane, turning east
            (-30, -26, -37, -14),     // coopers' passage
            (-33.5, -31, -14, -12),   // link from the north lane to the market
            (-31, -22, -14, -6),      // market court
            (-38, -22, -6, 6),        // market street
            (-31, -22, 6, 10),
            (-22, -16, -14, -6),      // north fork
            (-22, -13, 5.5, 10),      // south fork
            (-16, -2, -24, -6),       // coopers' yard
            (-13, -2, -6, 10),        // well square
            (-38, -26, 10, 15),       // tanners' alley
            (-30, -26, 15, 22),
        ]
        for c in cobbles { clCap(c.0, c.1, c.2, c.3, 0, .cobble) }
    }

    func clTown() {
        // The town wall behind Porta square, with its gate shut.
        b(-60, -58, -16, -3.2, 0, 9, .sandstone)
        b(-60, -58, 3.2, 16, 0, 9, .sandstone)
        b(-60, -58, -3.2, 3.2, 6.7, 9, .sandstone)
        b(-60, -59.3, -3.2, 3.2, 0, 6.7, .wood)
        prop("cl_gate_leaf", -59.22, 0, y: 0, yaw: 90, solid: false)
        b(-60.3, -57.9, -16, 16, 8.7, 9.25, .dressed, solid: false)
        prop("cl_gate_4", -58.45, 0, y: 3.5, yaw: 90, scale: 1.6, solid: false)
        clWall(-57.9, -56.9, -5.2, -3.6, 0, 5)
        clWall(-57.9, -56.9, 3.6, 5.2, 0, 5)
        for z: Float in [-13, -9.5, 9.5, 13] { clLantern("E", -58, z, 3.4) }

        // North-west blocks
        clHouse(-60, -48, -48, -30, h: 10, .limewash)
        clHouse(-48, -38, -48, -30, h: 8.5, .limewash, faces: "E")
        clHouse(-60, -50, -30, -16, h: 8, .sandstone, faces: "S", skipWest: 2.2)
        clHouse(-50, -38, -30, -16, h: 11, .limewash, faces: "SE")
        // South-west blocks
        clHouse(-60, -48, 16, 32, h: 9.2, .plaster, faces: "N", skipWest: 2.2)
        clHouse(-48, -38, 16, 30, h: 10.6, .limewash, faces: "N")
        clHouse(-38, -30, 15, 30, h: 8.4, .sandstone, faces: "NE")
        clHouse(-60, -48, 32, 48, h: 8, .plaster)
        clHouse(-48, -30, 30, 48, h: 7.6, .sandstone, faces: "E")

        // Between the square and the market: two small houses that turn the lanes.
        clHouse(-38, -31, -12, -6, h: 6.6, .limewash, faces: "NSW")
        clHouse(-38, -31, 6, 10, h: 6.4, .plaster, faces: "NSW")

        // The row between the north lane and the market, cut by the coopers' passage.
        clHouse(-38, -26, -48, -42, h: 8, .limewash, faces: "S")
        clHouse(-26, -18, -48, -42, h: 9.6, .limewash, faces: "S")
        clHouse(-33.5, -30, -37, -25.5, h: 8, .limewash, faces: "WE")
        clHouse(-33.5, -30, -25.5, -14, h: 7, .limewash, faces: "WE")
        clHouse(-26, -16, -37, -24, h: 8.6, .plaster, faces: "NWE", roof: true)
        clHouse(-26, -16, -24, -14, h: 7, .limewash, faces: "WSE")
        // A room bridging the coopers' passage.
        b(-30, -26, -29, -25, 4, 7.6, .limewash)
        b(-30.05, -25.95, -29.05, -24.95, 3.75, 4, .wood, solid: false)
        clRoof(-30, -26, -29, -25, y: 7.62, eave: 0.2)
        // Clear of the open shutter beside it, which it used to sit on.
        clLantern("W", -26, -27.5, 3.1, lit: true, power: 1.1, radius: 7)

        // The north lane climbs at its east end.
        clFlight(-27.6, -26, -42, -37, from: 0, to: L1, axis: "x", ascending: true)
        clBlock(-26, -21.4, -42, -37, L1)
        clCap(-26, -23, -42, -37, L1, .cobble)
        clFlight(-23, -21.4, -42, -37, from: L1, to: L2, axis: "x", ascending: true)
        clBlock(-21.4, -18, -42, -37, L2, top: .cobble)
        clLantern("S", -42, -31, 3.2)

        // The well house splits the middle route, and hides the square from anyone up in the yard.
        clHouse(-22, -13, -6, 5.5, h: 8, .sandstone, faces: "NSWE")
        clDoor("W", -22, -2, floor: 0)
        clDoor("E", -13, 1, floor: 0)
        clLantern("S", 5.5, -19, 3.1)
        clLantern("N", -6, -19, 3.1)
        // Sheds that put a kink in both forks, so nothing sees straight from the square up to the yard.
        clHouse(-16.5, -13, 5.5, 7.6, h: 4.2, .limewash, faces: "")
        clHouse(-22, -18.5, 8.4, 10, h: 4, .plaster, faces: "")
        clHouse(-22, -18, -14, -10, h: 4.6, .limewash, faces: "")
        clHouse(-17, -13, -8, -6, h: 4.2, .plaster, faces: "")

        // South of the market
        clHouse(-26, -14, 10, 22, h: 9.1, .limewash, faces: "NWE")
        clHouse(-26, -14, 22, 30, h: 7.6, .plaster, faces: "WSE")
        clHouse(-30, -14, 36, 48, h: 8.6, .limewash, faces: "NE")
        // A bridge over the tanners' alley.
        b(-30, -26, 16.5, 19.5, 3.9, 7.2, .plaster)
        b(-30.05, -25.95, 16.45, 19.55, 3.65, 3.9, .wood, solid: false)
        clRoof(-30, -26, 16.5, 19.5, y: 7.22, eave: 0.2)
        clLantern("W", -26, 18, 3.0, lit: true, power: 1.1, radius: 7)

        // The tanners' alley climbs, turns east and steps up into the chapel forecourt.
        clFlight(-30, -26, 22, 23.6, from: 0, to: L1, axis: "z", ascending: true)
        clBlock(-30, -26, 23.6, 36, L1, top: .cobble)
        clBlock(-26, -14, 30, 36, L1)
        clCap(-26, -15.6, 30, 36, L1, .cobble)
        clFlight(-15.6, -14, 30, 36, from: L1, to: L2, axis: "x", ascending: true)

        // The dyers' house spans a covered stair from well square to the forecourt.
        b(-14, -13, 10, 15, 0, 9.4, .limewash)
        b(-9, -2, 10, 15, 0, 9.4, .limewash)
        b(-13, -9, 10.8, 14.2, 5.3, 9.4, .limewash)
        b(-12.9, -9.1, 10.05, 10.75, 5.25, 9.35, .ashlar)
        b(-12.9, -9.1, 14.25, 14.95, 5.25, 9.35, .ashlar)
        b(-14.1, -1.9, 9.9, 15.1, 9.15, 9.42, .dressed, solid: false)
        b(-14.04, -1.96, 9.96, 15.04, 0, 0.42, .sandstone, solid: false)
        clRoof(-14, -2, 10, 15, y: 9.43)
        prop("cl_gate_4t", -11, 10.4, y: 3.2, yaw: 0, solid: false)
        prop("cl_gate_4t", -11, 14.6, y: 3.2 + L2 * 0.5, yaw: 0, scale: 1, solid: false)
        clFlight(-13, -9, 10, 15, from: 0, to: L2, axis: "z", ascending: true)
        for x: Float in [-7, -4] { clWindow("N", 10, x, 3.3, closed: false); clWindow("N", 10, x, 6.3, closed: x < -5) }
        for x: Float in [-7, -4] { clWindow("S", 15, x, L2 + 2.4, closed: true) }
        clLantern("N", 10, -8, 3.2)
        clLantern("S", 15, -8, L2 + 2.2)
        lamps.append(Lamp(position: float3(-11, 4.4, 12.5), color: float3(1.0, 0.76, 0.46) * 1.3, radius: 8))
        b(-11.015, -10.985, 12.485, 12.515, 4.6, 5.3, .iron)
        prop("wooden_lantern_01", -11, 12.5, y: 4.1, scale: 1.1, solid: false)
    }
}

// MARK: - the upper terrace, the yard and its bell tower

private extension GameMap {
    func clTerrace() {
        // The olive terrace overlooks the coopers' yard from the north.
        clBlock(-18, 1, -46, -24, L2)
        clCap(-18, 1, -46, -37, L2, .lawn)
        clCap(-16, 1, -37, -24, L2, .lawn)
        b(-16, 1, -33.5, -30, L2 + 0.02, L2 + 0.03, .ground, solid: false)
        b(-3.2, 0.2, -30, -24, L2 + 0.02, L2 + 0.031, .ground, solid: false)
        b(-18, 1, -48, -46, 0, 7.6, .sandstone)
        b(-18.1, 1, -46.1, -45.9, 7.4, 7.7, .dressed, solid: false)
        // Parapet to shoot down from, then a high wall so nothing sees from the yard or forecourt through to here.
        clWall(-13, -8, -24.4, -24, L2, L2 + 1.0)
        clWall(-8, -2, -24.4, -24, L2, L2 + 3.2, .ashlar)
        // Down to the yard
        clFlight(-16, -13, -24, -20, from: 0, to: L2, axis: "z", ascending: false)
        // The cooperage stands in the yard and stops the view from the forecourt through to the terrace.
        clHouse(-11.5, -5.5, -20, -14.5, h: 5.2, .limewash, faces: "NSEW")
        clDoor("W", -11.5, -17, floor: 0)
        b(-13, -12.6, -24, -22, 0, L2 + 0.7, .sandstone)
        b(-13, -12.6, -22, -20, 0, 1.1, .sandstone)
        // The passage along the cloister wall joins the terrace to the yard.
        clBlock(-2, 1, -24, -12, L2, top: .dressed)
        clWall(-2, -1.6, -24, -12, L2, L2 + 1.0)
        // Stone planter walls and olives give the terrace cover without closing it.
        clWall(-12, -7, -41.5, -40.8, L2, L2 + 0.95)
        clWall(-5, -0.2, -36.5, -35.8, L2, L2 + 0.95)
        clWall(-14.5, -9.5, -31.8, -31.1, L2, L2 + 0.95)
        clWall(-3.5, 0.2, -27.5, -26.8, L2, L2 + 0.95)
        clOlive(-9.5, -43.5, floor: L2)
        clOlive(-3, -43, floor: L2, a: false, scale: 1.1)
        clOlive(-13.5, -36, floor: L2, a: false)
        clOlive(-7, -33.2, floor: L2)
        clOlive(-1.5, -31.5, floor: L2, a: false, scale: 0.9)
        clOlive(-12.5, -27, floor: L2)
        clOlive(-16, -44, floor: L2, a: false, scale: 0.9)
        prop("wine_barrel_01", -0.9, -44.8, y: L2, yaw: 10, scale: 1.05)
        prop("wooden_crate_02", -4.6, -44.9, y: L2, yaw: 90, scale: 1.6)
    }

    func clYard() {
        // The great shelf of the monastery, all at one level.
        clBlock(-2, 39, -12, 15, L2)
        clBlock(1, 39, -40, -12, L2)
        clBlock(-14, 39, 15, 46, L2)
        clCap(-2, 39, -12, 15, L2, .cobble)
        // The long steps climb from well square. Their cheeks step up with them.
        clFlight(-6, -2, -4, 4, from: 0, to: L2, axis: "x", ascending: true)
        for z in [(Float(-4.5), Float(-4)), (Float(4), Float(4.5))] {
            b(-6, -4, z.0, z.1, 0, 1.0, .sandstone)
            b(-4, -2, z.0, z.1, 0, 2.1, .sandstone)
            b(-6.05, -4, z.0 - 0.05, z.1 + 0.05, 1.0, 1.08 + clJitter(), .dressed, solid: false)
            b(-4, -2, z.0 - 0.05, z.1 + 0.05, 2.1, 2.18 + clJitter(), .dressed, solid: false)
        }
        clWall(-2, -1.6, -12, -4.5, L2, L2 + 1.0)
        clWall(-2, -1.6, 4.5, 10, L2, L2 + 1.0)

        // Bell tower
        let t0: Float = 11.5, t1: Float = 18.5, tz0: Float = -2, tz1: Float = 5
        b(t0, t1, tz0, tz1, 0, 21, .ashlar)
        b(t0 - 0.12, t1 + 0.12, tz0 - 0.12, tz1 + 0.12, 0, L2 + 0.7, .dressed, solid: false)
        for y: Float in [9.5, 15.5] {
            b(t0 - 0.08, t1 + 0.08, tz0 - 0.08, tz1 + 0.08, y, y + 0.28, .dressed, solid: false)
        }
        b(t0 - 0.16, t1 + 0.16, tz0 - 0.16, tz1 + 0.16, 20.7, 21.1, .dressed, solid: false)
        clDoor("W", t0, 1.5, floor: L2, w: 0.9)
        for y: Float in [5.2, 11.5, 17] {
            clOnWall("W", t0, 1.15, 1.85, y, y + 1.9, 0, 0.05, .shade)
            clOnWall("E", t1, 1.15, 1.85, y, y + 1.9, 0, 0.05, .shade)
            clOnWall("N", tz0, 14.65, 15.35, y, y + 1.9, 0, 0.05, .shade)
            clOnWall("S", tz1, 14.65, 15.35, y, y + 1.9, 0, 0.05, .shade)
        }
        // Belfry: four piers and an arch on each side, the bell inside.
        let by: Float = 21.1, spring: Float = 23.6
        for (x, z) in [(t0, tz0), (t1 - 2, tz0), (t0, tz1 - 2), (t1 - 2, tz1 - 2)] {
            b(x, x + 2, z, z + 2, by, spring + 2.25, .ashlar)
        }
        prop("cl_belfry", (t0 + t1) * 0.5, tz0 + 0.35, y: spring, yaw: 0, solid: false)
        prop("cl_belfry", (t0 + t1) * 0.5, tz1 - 0.35, y: spring, yaw: 0, solid: false)
        prop("cl_belfry", t0 + 0.35, (tz0 + tz1) * 0.5, y: spring, yaw: 90, solid: false)
        prop("cl_belfry", t1 - 0.35, (tz0 + tz1) * 0.5, y: spring, yaw: 90, solid: false)
        b(t0 - 0.14, t1 + 0.14, tz0 - 0.14, tz1 + 0.14, spring + 2.1, spring + 2.42, .dressed, solid: false)
        prop("cl_spire", (t0 + t1) * 0.5, (tz0 + tz1) * 0.5, y: spring + 2.4, yaw: 0, solid: false)
        prop("cl_bell", 15, 1.5, y: 22.2, yaw: 0, scale: 1.1, solid: false)
        b(t0 + 1.8, t1 - 1.8, 1.42, 1.58, 23.3, 23.45, .wood, solid: true)

        // A stone store in the east of the yard cuts the long line down the back of the cloister and chapel.
        clHouse(30, 35, 1, 5, h: 5.6, .ashlar, base: L2, faces: "NSW")
        clDoor("W", 30, 3, floor: L2)
        // Cover: a stone wellhead, low walls and stacked goods.
        prop("cl_well", 6, -7, y: L2, solid: false)
        clLow(5.32, 6.68, -7.68, -6.32, L2, 0.9, .dressed)
        clWall(4, 9, -11, -10.3, L2, L2 + 1.05)
        clWall(3, 3.7, -3, 2.2, L2, L2 + 1.05)
        clCypress(30.5, -5, floor: L2)
        clCypress(14.2, 13.4, floor: L2, tall: false, scale: 0.9)
        prop("wooden_crate_02", 26, 2, y: L2, yaw: 12, scale: 1.7)
        prop("wooden_crate_02", 26.2, 2.2, y: L2 + 0.78, yaw: 80, scale: 1.5)
        prop("wine_barrel_01", 24.4, 0.2, y: L2, scale: 1.1)
        prop("wine_barrel_01", 23.6, 1, y: L2, scale: 1.1)
        prop("wooden_crate_01", 6.6, 3.6, y: L2, yaw: 35, scale: 2)
        prop("wooden_crate_01", 8, 2, y: L2, yaw: 80, scale: 2)
        prop("wine_barrel_01", 20, 13.8, y: L2, scale: 1.1)

        // Almonry, against the cloister's south wall.
        clHouse(22, 28, -12, -3, h: 7.8, .ashlar, base: L2, faces: "SWE")
        clDoor("W", 22, -7, floor: L2)
        // Chapter house, against the chapel's north wall.
        clHouse(21, 26, 7, 15, h: 7.6, .ashlar, base: L2, faces: "NEW")
        clDoor("W", 21, 11, floor: L2)
        // Gatehouse wall between the yard and the forecourt.
        // The porter's lodge stops anyone at the gate seeing the length of the map through the passage to the north.
        clHouse(-1.6, 4, 6.5, 10.5, h: 6.8, .ashlar, base: L2, faces: "NE")
        clDoor("E", 4, 8.5, floor: L2)
        b(-2, -1.5, 14, 15, 0, 6.6, .ashlar)
        b(1.5, 2, 14, 15, 0, 6.6, .ashlar)
        b(-1.4, 1.4, 14.2, 14.8, 5.6, 6.5, .ashlar)
        b(-2.05, 2, 13.95, 15.05, 6.45, 6.72, .dressed, solid: false)
        prop("cl_gate_3", 0, 14.5, y: 4.1, yaw: 0, solid: false)
        clYardLanterns()
    }

    func clYardLanterns() {
        clLantern("W", 22, -8.8, L2 + 2.5)
        clLantern("N", 15, 23.5, L2 + 2.8)
        clLantern("E", 4, 7.2, L2 + 2.4)
    }
}

// MARK: - site A, the cloister

private extension GameMap {
    func clCloister() {
        let f = L2, top: Float = 8
        // Outer walls with three openings: west gate, south gate, east door.
        b(1, 1.8, -40, -32, 0, top, .ashlar)
        b(1, 1.8, -28, -12, 0, top, .ashlar)
        b(28.2, 29, -40, -29.5, 0, top, .ashlar)
        b(28.2, 29, -26.5, -12, 0, top, .ashlar)
        b(1.8, 13, -12.8, -12, 0, top, .ashlar)
        b(17, 28.2, -12.8, -12, 0, top, .ashlar)
        b(1.8, 28.2, -40, -39.2, 0, top, .ashlar)
        // Gate arches. The boxes above them stop bullets and sit inside the arch models.
        prop("cl_gate_4", 1.4, -30, y: 4.4, yaw: 90, solid: false)
        b(1.1, 1.7, -32, -28, 6.4, 7.95, .ashlar)
        prop("cl_gate_4", 15, -12.4, y: 4.4, yaw: 0, solid: false)
        b(13, 17, -12.7, -12.1, 6.4, 7.95, .ashlar)
        prop("cl_gate_3a", 28.6, -28, y: 4.2, yaw: 90, solid: false)
        b(28.3, 28.9, -29.5, -26.5, 5.7, 7.95, .ashlar)
        // Cornice, split so its corners don't overlap at one height.
        b(0.9, 29.1, -40.1, -39.1, 7.82, 8.14, .dressed, solid: false)
        b(0.9, 29.1, -12.9, -11.9, 7.82, 8.15, .dressed, solid: false)
        b(0.9, 1.9, -39.1, -12.9, 7.82, 8.16, .dressed, solid: false)
        b(28.1, 29.1, -39.1, -12.9, 7.82, 8.17, .dressed, solid: false)
        b(0.95, 29.05, -12.05, -11.95, f, f + 0.5, .sandstone, solid: false)

        // Walkway floors
        clCap(1.8, 28.2, -39.2, -35.75, f, .flagstone)
        clCap(1.8, 28.2, -16.25, -12.8, f, .flagstone)
        clCap(1.8, 5.25, -35.75, -16.25, f, .flagstone)
        clCap(24.75, 28.2, -35.75, -16.25, f, .flagstone)
        clCap(1, 1.8, -32, -28, f, .dressed)
        clCap(13, 17, -12.8, -12, f, .dressed)
        clCap(28.2, 29, -29.5, -26.5, f, .dressed)

        // Arcades, columns and the lintels over them. The short arcades stand 3 mm higher, so where the string courses
        // cross at the corners their tops and undersides don't share a plane (they flickered).
        prop("cl_arcade_long", 15, -36, y: f, yaw: 0, solid: false)
        prop("cl_arcade_long", 15, -16, y: f, yaw: 0, solid: false)
        prop("cl_arcade_short", 5, -26, y: f + 0.003, yaw: 90, solid: false)
        prop("cl_arcade_short", 25, -26, y: f + 0.003, yaw: 90, solid: false)
        let colliderTop = f + 4.33
        for z: Float in [-36, -16] {
            b(4.8, 25.2, z - 0.2, z + 0.2, colliderTop, f + 4.55, .ashlar)
            for i in 0...5 {
                let x = 5 + Float(i) * 4
                b(x - 0.125, x + 0.125, z - 0.125, z + 0.125, f + 0.05, colliderTop, .dressed)
            }
        }
        for x: Float in [5, 25] {
            b(x - 0.2, x + 0.2, -35.8, -16.2, colliderTop, f + 4.55, .ashlar)
            for i in 1...4 {
                let z = -36 + Float(i) * 4
                b(x - 0.125, x + 0.125, z - 0.125, z + 0.125, f + 0.05, colliderTop, .dressed)
            }
        }
        // Walkway ceilings, solid so the light bake darkens the walks beneath.
        b(1.8, 28.2, -39.2, -36.25, f + 4.6, f + 4.72, .wood)
        b(1.8, 28.2, -15.75, -12.8, f + 4.61, f + 4.73, .wood)
        b(1.8, 4.75, -36.25, -15.75, f + 4.62, f + 4.74, .wood)
        b(25.25, 28.2, -36.25, -15.75, f + 4.63, f + 4.75, .wood)
        // The roof's underside rests 6 mm above the string courses' undersides instead of exactly on them.
        prop("cl_cloister_roof", 15, -26, y: f + 4.406, yaw: 0, solid: false)

        // Low walls between some columns: waist-high cover around the garth.
        for run in [(Float(9.28), Float(12.72)), (Float(17.28), Float(20.72))] {
            for z: Float in [-36, -16] {
                clLow(run.0, run.1, z - 0.22, z + 0.22, f, 0.78, .dressed)
                b(run.0, run.1, z - 0.27, z + 0.27, f + 0.78, f + 0.86 + clJitter(), .dressed, solid: false)
            }
        }
        for run in [(Float(-31.72), Float(-28.28)), (Float(-23.72), Float(-20.28))] {
            for x: Float in [5, 25] {
                clLow(x - 0.22, x + 0.22, run.0, run.1, f, 0.78, .dressed)
                b(x - 0.27, x + 0.27, run.0, run.1, f + 0.78, f + 0.86 + clJitter(), .dressed, solid: false)
            }
        }

        // The garth: lawn, a stone cross of paths and clipped box hedges.
        let g0: Float = 5.25, g1: Float = 24.75, gz0: Float = -35.75, gz1: Float = -16.25
        clCap(g0, g1, -27.5, -24.5, f, .dressed)
        clCap(13.5, 16.5, gz0, -27.5, f, .dressed)
        clCap(13.5, 16.5, -24.5, gz1, f, .dressed)
        clCap(g0, 13.5, gz0, -27.5, f, .lawn)
        clCap(16.5, g1, gz0, -27.5, f, .lawn)
        clCap(g0, 13.5, -24.5, gz1, f, .lawn)
        clCap(16.5, g1, -24.5, gz1, f, .lawn)
        clHedge(7.4, 12.2, -29.3, -28.5, floor: f)
        clHedge(11.4, 12.2, -34.1, -29.3, floor: f)
        clHedge(17.8, 22.6, -29.3, -28.5, floor: f)
        clHedge(17.8, 18.6, -34.1, -29.3, floor: f)
        clHedge(7.4, 12.2, -23.5, -22.7, floor: f)
        clHedge(11.4, 12.2, -22.7, -17.9, floor: f)
        clHedge(17.8, 22.6, -23.5, -22.7, floor: f)
        clHedge(17.8, 18.6, -22.7, -17.9, floor: f)
        clOlive(8.6, -32.5, floor: f, a: true, scale: 0.85)
        clOlive(21.6, -19.5, floor: f, a: false, scale: 0.95)
        clCypress(21.8, -33, floor: f, tall: false, scale: 0.8)
        clCypress(8.2, -19, floor: f, tall: false, scale: 0.8)

        // Fountain, with a saint on top. Rim collider floats so bots don't plan to stand on it.
        prop("cl_fountain", 15, -26, y: f, solid: false)
        // Stone hidden under the water and inside the pedestal, roughly filling the octagon.
        b(13.3, 16.7, -27.7, -24.3, f + 0.05, f + 0.56, .dressed)
        b(12.7, 17.3, -27, -25, f + 0.05, f + 0.565, .dressed)
        b(14, 16, -28.3, -23.7, f + 0.05, f + 0.57, .dressed)
        b(14.8, 15.2, -26.2, -25.8, f + 0.57, f + 2.34, .dressed)
        prop("gothic_statue", 15, -26, y: f + 2.42, yaw: 200, scale: 0.85, solid: false)

        // Lanterns under the arcades.
        clLantern("S", -39.2, 9, f + 3.1, lit: true, power: 1.3, radius: 9)
        clLantern("S", -39.2, 21, f + 3.1, lit: true, power: 1.3, radius: 9)
        clLantern("N", -12.8, 8, f + 3.1, lit: true, power: 1.3, radius: 9)
        clLantern("N", -12.8, 22, f + 3.1, lit: true, power: 1.3, radius: 9)
        clLantern("E", 1.8, -20, f + 3.1, lit: true, power: 1.3, radius: 9)
        clLantern("W", 28.2, -22, f + 3.1, lit: true, power: 1.3, radius: 9)
        // Things left out in the walks.
        prop("wine_barrel_01", 27, -38, y: f, scale: 1.05)
        prop("wooden_crate_02", 3, -38, y: f, yaw: 90, scale: 1.6)
        prop("wooden_crate_02", 3, -37.8, y: f + 0.74, yaw: 84, scale: 1.4)
        // Pots stand on the paving: sunk into it, the soil inside sat a hair above the flagstones and flickered.
        prop("planter_pot_clay", 27.2, -15, y: f + 0.02, scale: 2.4)
        prop("planter_pot_clay", 2.8, -13.8, y: f + 0.02, scale: 2.2)

        // The dormitory closes the north side, above the terrace.
        b(1, 29, -48, -40, 0, 10, .ashlar)
        b(0.9, 29.1, -46.1, -39.9, 9.8, 10.05, .dressed, solid: false)
        prop("cl_gable_dorm", 15, -43, y: 10.06, yaw: 0, solid: false)
        for x: Float in [4, 8, 12, 16, 20, 24] { clWindow("S", -40, x, 8.4, closed: true) }
    }
}

// MARK: - site B, the chapel

private extension GameMap {
    func clChapel() {
        let f = L2, top: Float = 9
        let m: Mat = .ashlar
        // Great west door
        b(2, 2.9, 15, 24.75, 0, top, m)
        b(2, 2.9, 29.25, 39, 0, top, m)
        prop("cl_portal", 2.45, 27, y: 4.55, yaw: 90, solid: false)
        b(2.1, 2.8, 24.75, 29.25, 6.8, 8.95, m)
        // East door
        b(29.1, 30, 15, 18.5, 0, top, m)
        b(29.1, 30, 22, 39, 0, top, m)
        prop("cl_gate_35", 29.55, 20.25, y: 4.3, yaw: 90, solid: false)
        b(29.2, 29.9, 18.5, 22, 6.05, 8.95, m)
        // The long walls, with a run of high windows that let the sun in across the hall.
        let northWindows: [(Float, Float)] = [(4.9, 6.1), (8.9, 10.1), (17.4, 18.6), (21.4, 22.6), (25.4, 26.6)]
        clChapelLongWall(z0: 15, z1: 15.9, doorA: 12, doorB: 15.5, windows: northWindows)
        let southWindows: [(Float, Float)] = [(4.9, 6.1), (8.9, 10.1), (20.4, 21.6), (24.9, 26.1)]
        clChapelLongWall(z0: 38.1, z1: 39, doorA: 14, doorB: 17.5, windows: southWindows)
        // Interior ceiling, solid so the bake knows it's dark in here, and the roof over it.
        b(2.9, 29.1, 16.9, 37.1, 8.7, 10.2, .wood)
        b(2.9, 29.1, 15.9, 16.9, 8.7, 8.95, .wood)
        b(2.9, 29.1, 37.1, 38.1, 8.7, 8.96, .wood)
        prop("cl_gable_chapel", 16, 27, y: top + 0.02, yaw: 0, solid: false)
        b(1.9, 30.1, 14.9, 15.95, 8.78, 9.05, .dressed, solid: false)
        b(1.9, 30.1, 38.05, 39.1, 8.78, 9.06, .dressed, solid: false)
        b(1.9, 2.95, 15.95, 38.05, 8.78, 9.07, .dressed, solid: false)
        b(29.05, 30.1, 15.95, 38.05, 8.78, 9.08, .dressed, solid: false)
        prop("cl_rose", 1.9, 27, y: top - 0.01, yaw: -90, solid: false)
        // Buttresses
        for x: Float in [7, 21, 25.5] {
            clLow(x - 0.5, x + 0.5, 14.1, 15, f, 3.4, .ashlar)
            b(x - 0.5, x + 0.5, 14.3, 15, f + 3.4, f + 5.2, .ashlar, solid: false)
        }
        for x: Float in [7, 11, 21, 25.5] {
            clLow(x - 0.5, x + 0.5, 39, 39.9, f, 3.4, .ashlar)
            b(x - 0.5, x + 0.5, 39, 39.7, f + 3.4, f + 5.2, .ashlar, solid: false)
        }

        // Floors
        clCap(2.9, 29.1, 15.9, 38.1, f, .flagstone)
        clCap(12, 15.5, 15, 15.9, f, .dressed)
        clCap(14, 17.5, 38.1, 39, f, .dressed)
        clCap(2, 2.9, 24.75, 29.25, f, .dressed)
        clCap(29.1, 30, 18.5, 22, f, .dressed)

        // Pillars, two rows down the hall.
        for x: Float in [7.5, 12.5, 17.5, 22.5] {
            for z: Float in [20.5, 33.5] {
                prop("cl_column", x, z, y: f, yaw: 0, solid: false)
                b(x - 0.24, x + 0.24, z - 0.24, z + 0.24, f + 0.05, f + 5.5, .dressed)
                b(x - 0.48, x + 0.48, z - 0.48, z + 0.48, f + 0.05, f + 0.2, .dressed)
            }
        }
        // Timber: tie beams on each pair of pillars and long purlins along them.
        for x: Float in [7.5, 12.5, 17.5, 22.5] {
            b(x - 0.2, x + 0.2, 15.9, 38.1, f + 5.92, f + 6.24, .wood, solid: false)
            b(x - 0.12, x + 0.12, 26.9, 27.1, f + 6.24, f + 6.9, .wood, solid: false)
        }
        for z: Float in [20.5, 33.5] {
            b(2.9, 29.1, z - 0.16, z + 0.16, f + 6.26, f + 6.5 + clJitter(), .wood, solid: false)
        }
        // Pews either side of the nave: rows of low cover.
        for x: Float in [8.6, 11, 13.4, 15.8, 18.2, 20.6] {
            for run in [(Float(21.6), Float(25)), (Float(29), Float(32.4))] {
                clPew(x, run.0, run.1)
            }
        }
        // Altar on a raised dais
        b(24, 29.1, 23, 31, f, f + 0.6, .sandstone)
        clCap(24, 29.1, 23, 31, f + 0.6, .dressed)
        clFlight(23.2, 24, 23, 31, from: f, to: f + 0.6, axis: "x", ascending: true)
        clLow(26.3, 27.7, 24.8, 29.2, f + 0.6, 1.05, .dressed)
        b(26.2, 27.8, 24.7, 29.3, f + 1.65, f + 1.73, .dressed, solid: false)
        paint("+", float3(29.08, 5.6, 27), normal: float3(-1, 0, 0), height: 3.2, color: float4(0.62, 0.42, 0.12, 0.85))

        // Hanging lanterns on chains
        for (x, z) in [(Float(10), Float(23.5)), (10, 30.5), (20, 23.5), (20, 30.5), (26, 27)] as [(Float, Float)] {
            clHangingLamp(x, z, y: f + 3.9, power: 2.6, radius: 15)
        }
        for (x, z) in [(Float(5), Float(18)), (5, 36), (15, 18), (15, 36), (26, 18), (26, 36)] as [(Float, Float)] {
            clHangingLamp(x, z, y: f + 3.6, power: 1.5, radius: 10)
        }
        // A screen inside the great door: no shooting across the hall from the forecourt, and two ways round it.
        b(5.5, 5.9, 23, 31, f + 0.05, f + 2.7, .wood)
        b(5.45, 5.95, 22.95, 31.05, f, f + 0.3, .dressed, solid: false)
        b(5.42, 5.98, 22.92, 31.08, f + 2.62, f + 2.78, .dressed, solid: false)
        // Stored repairs and a confessional along the walls.
        b(7.2, 9.6, 36.2, 38.1, f + 0.05, f + 2.4, .wood)
        b(7.1, 9.7, 36.1, 38.1, f + 2.4, f + 2.52, .dressed, solid: false)
        prop("wooden_crate_02", 26.5, 36.6, y: f, yaw: 90, scale: 1.7)
        prop("wooden_crate_02", 26.3, 36.8, y: f + 0.8, yaw: 84, scale: 1.5)
        prop("wine_barrel_01", 28, 35, y: f, scale: 1.05)
        prop("wooden_crate_01", 4.3, 37, y: f, yaw: 6, scale: 2)
        prop("wooden_crate_01", 27.4, 16.9, y: f, yaw: -8, scale: 2)
        prop("cement_bag", 24.6, 37, y: f, yaw: 80, scale: 1.3, solid: false)
        prop("planter_pot_clay", 3.6, 16.6, y: f + 0.02, scale: 2.4)
        // Portal cypresses and paving outside
        clCypress(0.2, 22.8, floor: f)
        clCypress(0.2, 31.2, floor: f)
    }

    func clChapelLongWall(z0: Float, z1: Float, doorA: Float, doorB: Float, windows: [(Float, Float)]) {
        let m: Mat = .ashlar
        let sill: Float = 6.2, head: Float = 8.0, top: Float = 9
        b(2.9, doorA, z0, z1, 0, sill, m)
        b(doorB, 29.1, z0, z1, 0, sill, m)
        // Window band, broken at each window.
        var x: Float = 2.9
        for w in windows + [(Float(29.1), Float(29.1))] {
            if w.0 > x {
                if x < doorB && w.0 > doorA {
                    if doorA > x { b(x, doorA, z0, z1, sill, head, m) }
                    if w.0 > doorB { b(doorB, w.0, z0, z1, sill, head, m) }
                } else {
                    b(x, w.0, z0, z1, sill, head, m)
                }
            }
            x = w.1
        }
        b(2.9, doorA, z0, z1, head, top, m)
        b(doorB, 29.1, z0, z1, head, top, m)
        let mid = (z0 + z1) * 0.5
        prop("cl_gate_35", (doorA + doorB) * 0.5, mid, y: 4.3, yaw: 0, solid: false)
        b(doorA, doorB, z0 + 0.1, z1 - 0.1, 6.05, 8.95, m)
        // Stone surrounds on the windows, inside and out.
        for w in windows {
            for wall in [z0, z1] {
                let face: Character = wall == z0 ? "N" : "S"
                clOnWall(face, wall, w.0 - 0.14, w.1 + 0.14, head, head + 0.14, 0, 0.05, .dressed)
                clOnWall(face, wall, w.0 - 0.14, w.1 + 0.14, sill - 0.14, sill, 0, 0.07, .dressed)
                clOnWall(face, wall, w.0 - 0.14, w.0, sill, head, 0, 0.05, .dressed)
                clOnWall(face, wall, w.1, w.1 + 0.14, sill, head, 0, 0.05, .dressed)
            }
        }
    }

    func clPew(_ x: Float, _ z0: Float, _ z1: Float) {
        let f = L2
        b(x, x + 0.46, z0, z1, f + 0.05, f + 0.46, .wood)
        b(x + 0.4, x + 0.52, z0, z1, f + 0.05, f + 0.94, .wood)
        b(x - 0.04, x + 0.56, z0 - 0.06, z0, f, f + 1.0, .wood, solid: false)
        b(x - 0.04, x + 0.56, z1, z1 + 0.06, f, f + 1.01, .wood, solid: false)
    }

    /// A lantern hanging from the ceiling on a solid little chain, which is what stops it counting as floating.
    func clHangingLamp(_ x: Float, _ z: Float, y: Float, power: Float, radius: Float) {
        prop("wooden_lantern_01", x, z, y: y, yaw: 0, scale: 1.5, solid: false)
        b(x - 0.015, x + 0.015, z - 0.015, z + 0.015, y + 0.5, 8.7, .iron)
        lamps.append(Lamp(position: float3(x, y + 0.25, z), color: float3(1.0, 0.72, 0.42) * power, radius: radius))
    }
}

// MARK: - the defenders' side

private extension GameMap {
    func clBackCourts() {
        // Forecourt, graveyard and the courts behind the chapel and cloister.
        clCap(-14, 2, 15, 46, L2, .dressed)
        clCap(2, 39, 39, 46, L2, .lawn)
        clCap(30, 39, 15, 39, L2, .cobble)
        clCap(29, 39, -30, -12, L2, .cobble)
        clWall(-14, 39, 46, 48, 0, 9, .sandstone)

        // The forecourt's stone cross and low walls
        clLow(-8.4, -5.6, 37.6, 40.4, L2, 0.5, .dressed)
        b(-7.4, -6.6, 38.6, 39.4, L2 + 0.5, L2 + 3.6, .dressed)
        b(-8.1, -5.9, 38.85, 39.15, L2 + 2.6, L2 + 2.95, .dressed, solid: false)
        // A screen wall at the head of the dyers' stair: no view through the arch and down the length of the map.
        clWall(-13.6, -7.6, 18, 18.6, L2, L2 + 2.8, .ashlar)
        clWall(-4, -1.4, 33.5, 39, L2, L2 + 1.0)
        clWall(-12.5, -8.5, 44, 44.7, L2, L2 + 1.0)
        clCypress(-12.4, 41.6, floor: L2)
        clCypress(-1, 43.8, floor: L2, tall: false)
        clOlive(-5.5, 44, floor: L2, a: false, scale: 0.9)

        // Graveyard: low headstones, cover for a flank along the chapel's south wall.
        var i = 0
        for x: Float in [5, 8.5, 12, 19.5, 23, 26.5, 31, 35] {
            for z: Float in [41.2, 44.2] {
                let scale: Float = 0.92 + Float((i * 7) % 4) * 0.1
                let cx = x + 0.45 + (i % 2 == 0 ? 0 : 0.5)
                prop("cl_headstone", cx, z + 0.13, y: L2, yaw: Float((i * 13) % 11) - 5, scale: scale, solid: false)
                b(cx - 0.3 * scale, cx + 0.3 * scale, z + 0.06, z + 0.2, L2 + 0.05, L2 + 0.8 * scale, .dressed)
                i += 1
            }
        }
        clCypress(14.5, 45, floor: L2, tall: true)
        clCypress(29, 44.8, floor: L2, tall: false)
        clCypress(37.4, 41, floor: L2, tall: true, scale: 0.95)

        // The sacristy leans on the chapel; a gap past it leads from the yard to the court behind.
        clHouse(30, 34, 9, 18.5, h: 7, .ashlar, base: L2, faces: "ENS")
        clDoor("E", 34, 13, floor: L2)
        clLantern("N", 9, 32, L2 + 2.6)
        clWall(33, 34, 31, 36, L2, L2 + 1.1)
        prop("wooden_crate_02", 37.2, 19.8, y: L2, yaw: 10, scale: 1.7)
        prop("wine_barrel_01", 31.2, 37.6, y: L2, scale: 1.1)
        prop("wine_barrel_01", 32.2, 38, y: L2, scale: 1.1)

        // North end: a block that narrows the way to the kitchen yard, and the bakehouse in its corner.
        clHouse(33, 39, -14, -8, h: 8, .ashlar, base: L2, faces: "WSN")
        clHouse(34, 39, -30, -24, h: 6.8, .limewash, base: L2, faces: "WS")
        clDoor("W", 34, -27, floor: L2)
        clLantern("S", -24, 36.5, L2 + 2.5)
        clWall(30, 31, -20, -13.5, L2, L2 + 1.0)
        prop("wooden_crate_02", 37, -21.6, y: L2, yaw: 90, scale: 1.7)
        prop("wooden_crate_02", 37.2, -23.2, y: L2, yaw: 92, scale: 1.7)
        prop("wooden_crate_01", 37.1, -22.4, y: L2 + 0.75, yaw: 15, scale: 2)
        prop("wine_barrel_01", 33.4, -21, y: L2, scale: 1.1)
        prop("wine_barrel_01", 34.3, -21.8, y: L2, scale: 1.1)
        prop("wine_barrel_01", 33.5, -22.2, y: L2, scale: 1.1)

        // Refectory and infirmary: the big monastery buildings at the corners.
        b(29, 60, -48, -30, 0, 10.5, .ashlar)
        b(28.9, 60.1, -48.1, -29.9, 10.3, 10.56, .dressed, solid: false)
        prop("cl_gable_refectory", 44.5, -39, y: 10.57, yaw: 0, solid: false)
        for x: Float in [32, 36, 42, 47, 52, 57] {
            clWindow("S", -30, x, 5.8, closed: x > 40 && x < 50, w: 0.6, h: 2.4)
        }
        b(39, 60, 30, 48, 0, 10, .ashlar)
        b(38.9, 60.1, 29.9, 48.1, 9.8, 10.05, .dressed, solid: false)
        prop("cl_gable_infirmary", 49.5, 39, y: 10.06, yaw: 0, solid: false)
        for x: Float in [43, 47, 51, 55] { clWindow("N", 30, x, 6.2, closed: x == 47, w: 0.6, h: 2.0) }
        for z: Float in [33, 37, 41, 44] { clWindow("W", 39, z, 5.6, closed: z == 37, w: 0.6, h: 2.0) }
    }

    func clGarden() {
        // The monks' garden, the highest ground on the map and the defenders' start.
        clBlock(39, 60, -30, 30, L3)
        clCap(39, 45, -30, 30, L3, .ground)
        // The lawns stop 5 mm short of the east wall. Flush with its corners, they left the walk beside them no
        // inflation clear of every neighbour (MapBuilder.inflations), and its edge flickered against the terrace.
        clCap(45, 59.995, -30, -11, L3, .lawn)
        clCap(45, 59.995, 11, 30, L3, .lawn)
        clCap(45, 60, -11, 11, L3, .ground)
        b(60, 62, -30, 30, 0, 10, .ashlar)
        b(59.9, 62, -30, 30, 9.8, 10.1, .dressed, solid: false)
        for z: Float in [-20, -8, 8, 20] {
            b(59.1, 60, z - 0.5, z + 0.5, L3 + 0.05, L3 + 3.4, .ashlar)
        }

        // Three ways down, with a parapet between them.
        clFlight(37.4, 39, -3.5, 3.5, from: L2, to: L3, axis: "x", ascending: true)
        clFlight(37.4, 39, -19, -15, from: L2, to: L3, axis: "x", ascending: true)
        clFlight(37.4, 39, 24, 28, from: L2, to: L3, axis: "x", ascending: true)
        clWall(39, 39.4, -30, -19, L3, L3 + 1.3)
        clWall(39, 39.4, -15, -3.5, L3, L3 + 1.3)
        clWall(39, 39.4, 3.5, 24, L3, L3 + 1.3)
        clWall(39, 39.4, 28, 30, L3, L3 + 1.3)

        // The garden chapel blocks the view from the great stair to the start.
        b(44, 49, -3, 3, 0, 8, .ashlar)
        b(43.9, 49.1, -3.1, 3.1, 7.8, 8.05, .dressed, solid: false)
        b(43.92, 49.08, -3.08, 3.08, 0, L3 + 0.5, .dressed, solid: false)
        clRoof(44, 49, -3, 3, y: 8.06)
        clDoor("E", 49, 0, floor: L3, w: 0.8)
        clOnWall("W", 44, -0.6, 0.6, L3 + 1.4, L3 + 3.6, 0, 0.05, .shade)
        clOnWall("W", 44, -0.72, 0.72, L3 + 1.28, L3 + 3.72, 0, 0.03, .dressed)
        clLantern("E", 49, 2, L3 + 2.4)

        // Low garden walls, with wide gaps, separate the beds from the walk along the parapet.
        clWall(44, 44.5, -27, -9, L3, L3 + 1.15)
        clWall(44, 44.5, 9, 27, L3, L3 + 1.15)
        clWall(48, 56, -10.7, -10.2, L3, L3 + 1.05)
        clWall(48, 56, 10.2, 10.7, L3, L3 + 1.05)

        // Beds, hedges and fruit trees.
        for (x, z) in [(Float(49.5), Float(-27.5)), (56.5, -27.5), (49.5, -24), (56.5, -24), (49.5, 27.5), (56.5, 27.5), (49.5, 24), (56.5, 24)] as [(Float, Float)] {
            clHedge(x - 2.5, x + 2.5, z - 0.5, z + 0.5, floor: L3)
        }
        clHedge(47.2, 52.2, -17, -16.2, floor: L3)
        clHedge(53.5, 58.5, -17, -16.2, floor: L3)
        clHedge(47.2, 52.2, 16.2, 17, floor: L3)
        clHedge(53.5, 58.5, 16.2, 17, floor: L3)
        clOlive(50, -13.5, floor: L3, a: false, scale: 0.85)
        clOlive(57, -19.5, floor: L3)
        clOlive(50, 13.5, floor: L3, a: false, scale: 0.85)
        clOlive(57, 19.5, floor: L3)
        clOlive(41.5, -24, floor: L3, a: false, scale: 0.9)
        clOlive(41.8, 19, floor: L3, a: false, scale: 0.9)
        for z: Float in [-26, -14, 14, 26] { clCypress(59, z, floor: L3, tall: Int(z) % 4 == 0) }
        prop("cl_well", 41.8, -9, y: L3, solid: false)
        clLow(41.12, 42.48, -9.68, -8.32, L3, 0.9, .dressed)
        prop("wine_barrel_01", 41.6, 8, y: L3, scale: 1.05)
        prop("wooden_crate_01", 42, 10, y: L3, yaw: 40, scale: 2)
    }

    /// The hill behind the east wall and the rooftops of the rest of the town. Visual only: nobody gets out here.
    func clBackdrop() {
        // Terraced hillside rising beyond the garden.
        b(62, 72, -72, 72, 0, 8.5, .sandstone)
        b(72, 82, -72, 72, 0, 13, .sandstone)
        b(82, 92, -72, 72, 0, 18, .sandstone)
        clCap(62, 72, -72, 72, 8.5, .lawn)
        clCap(72, 82, -72, 72, 13, .lawn)
        clCap(82, 92, -72, 72, 18, .lawn)
        var k: Float = 0
        for z: Float in [-66, -52, -38, -24, -10, 6, 20, 34, 50, 64] {
            prop(Int(k) % 2 == 0 ? "cl_cypress_a" : "cl_cypress_b", 64 + k.truncatingRemainder(dividingBy: 3) * 2.6, z, y: 8.5, yaw: k * 40, scale: 1.1, solid: false)
            prop(Int(k) % 2 == 0 ? "cl_olive_a" : "cl_olive_b", 74 + k.truncatingRemainder(dividingBy: 4) * 2, z + 4, y: 13, yaw: k * 70, scale: 1.3, solid: false)
            prop(Int(k) % 2 == 1 ? "cl_cypress_a" : "cl_olive_b", 84 + k.truncatingRemainder(dividingBy: 3) * 2.5, z - 3, y: 18, yaw: k * 25, scale: 1.3, solid: false)
            k += 1
        }
        // An abbey keep on the skyline, and a pair of hill farms.
        b(84, 92, -14, 12, 18, 29, .ashlar)
        b(83.9, 92.1, -14.1, 12.1, 28.8, 29.2, .dressed, solid: false)
        clRoof(84, 92, -14, 12, y: 29.12)
        b(74, 81, -44, -34, 13, 19.5, .plaster)
        clRoof(74, 81, -44, -34, y: 19.52)
        b(74, 81, 30, 42, 13, 20, .limewash)
        clRoof(74, 81, 30, 42, y: 20.02)
        // Rooftops beyond the north, south and west edges.
        let houses: [(Float, Float, Float, Float, Float, Mat)] = [
            (-82, -70, -30, -14, 7, .limewash), (-82, -68, -8, 8, 8.5, .plaster), (-80, -68, 14, 30, 7.5, .limewash),
            (-78, -66, -58, -44, 8, .plaster), (-60, -44, -68, -54, 8.5, .limewash), (-42, -28, -66, -54, 7, .plaster),
            (-24, -8, -68, -56, 9, .limewash), (-4, 12, -66, -54, 7.5, .plaster), (18, 34, -68, -54, 9, .limewash), (40, 56, -66, -54, 8, .plaster),
            (-78, -64, 42, 56, 7.5, .plaster), (-58, -44, 56, 68, 8.5, .limewash), (-38, -24, 54, 66, 7, .plaster),
            (-18, -2, 54, 68, 9, .limewash), (4, 20, 56, 68, 7.5, .plaster), (26, 40, 54, 66, 9, .limewash), (46, 60, 56, 68, 8, .plaster),
        ]
        for h in houses {
            b(h.0, h.1, h.2, h.3, 0, h.4, h.5)
            clRoof(h.0, h.1, h.2, h.3, y: h.4 + 0.01)
        }
    }
}

// MARK: - dressing the town

private extension GameMap {
    /// A market stall: a solid counter under a plank awning on four posts.
    func clStall(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float) {
        clLow(x0 + 0.1, x1 - 0.1, z0 + 0.1, z1 - 0.1, 0, 0.92, .wood)
        for (x, z) in [(x0, z0), (x1 - 0.1, z0), (x0, z1 - 0.1), (x1 - 0.1, z1 - 0.1)] {
            b(x, x + 0.1, z, z + 0.1, 0, 2.45, .wood, solid: false)
        }
        b(x0 - 0.3, x1 + 0.3, z0 - 0.3, z1 + 0.3, 2.45, 2.5 + clJitter(), .linen, solid: false)
    }

    func clTownProps() {
        // Porta square: a stepped market cross, and stalls.
        clLow(-44, -40, -2, 2, 0, 0.3, .dressed)
        clLow(-43.4, -40.6, -1.4, 1.4, 0.3, 0.3, .dressed)
        prop("cl_column", -42, 0, y: 0.6, yaw: 0, scale: 0.62, solid: false)
        b(-42.17, -41.83, -0.17, 0.17, 0.65, 4.2, .dressed)
        b(-42.1, -41.9, -0.1, 0.1, 4.2, 5.4, .dressed)
        b(-42.1, -41.9, -0.55, 0.55, 4.62, 4.84, .dressed, solid: false)
        clStall(-55.5, -52, -14, -11.5)
        clStall(-55.5, -52, 11.5, 14)
        prop("wooden_crate_02", -44, -13.6, yaw: 90, scale: 1.7)
        prop("wooden_crate_02", -44, -13.6, y: 0.78, yaw: 96, scale: 1.5)
        prop("wine_barrel_01", -47.5, -14.8, scale: 1.1)
        prop("wine_barrel_01", -46.6, -14.2, scale: 1.1)
        prop("wine_barrel_01", -42, 14.4, scale: 1.1)
        prop("wine_barrel_01", -43.1, 14.7, scale: 1.1)
        prop("wooden_crate_01", -39.2, -7.5, yaw: 15, scale: 2)
        prop("planter_pot_clay", -38.7, 5.2, y: 0.02, scale: 2.4)

        // Market street
        clStall(-36, -32.5, -5.2, -2.7)
        clHouse(-30.5, -25.5, -3, 3, h: 5.2, .limewash, faces: "NSEW")
        clDoor("E", -25.5, 0, floor: 0)
        clStall(-24.6, -22.3, -5.8, -3.4)
        prop("wooden_crate_02", -35.2, 4.9, yaw: 90, scale: 1.7)
        prop("wine_barrel_01", -33.2, 5.1, scale: 1.1)
        prop("wooden_crate_01", -23.2, -9, yaw: 25, scale: 2.1)
        prop("wooden_crate_01", -24.6, -12.3, yaw: 70, scale: 2.1)
        prop("wine_barrel_01", -23, -12.8, scale: 1.1)
        prop("wine_barrel_01", -30, 9.3, scale: 1.1)
        prop("wooden_crate_02", -23.3, 9, yaw: 0, scale: 1.6)

        // North lane
        prop("wooden_crate_01", -37, -24, yaw: 85, scale: 2.0)
        prop("wine_barrel_01", -37.3, -22.6, scale: 1.1)
        prop("wine_barrel_01", -34.6, -34, scale: 1.1)
        prop("planter_pot_clay", -34, -41.2, y: 0.02, scale: 2.2)
        prop("wooden_crate_02", -32, -41, yaw: 90, scale: 1.6)

        // Coopers' passage and yard: barrels everywhere, as you'd hope.
        prop("wine_barrel_01", -29.1, -33, scale: 1.1)
        prop("wine_barrel_01", -26.9, -19, scale: 1.1)
        prop("wine_barrel_01", -14, -13.2, scale: 1.15)
        prop("wine_barrel_01", -13, -12.4, scale: 1.15)
        prop("wine_barrel_01", -14.1, -11.8, scale: 1.15)
        prop("wine_barrel_01", -13.7, -12.5, y: 1.01, yaw: 30, scale: 1.05)
        prop("wooden_crate_02", -5.4, -21.8, yaw: 90, scale: 1.8)
        prop("wooden_crate_02", -5, -21.6, y: 0.82, yaw: 84, scale: 1.6)
        clStall(-6.5, -3, -13, -10.5)
        prop("wine_barrel_01", -14.8, -8, scale: 1.1)

        // Well square
        prop("cl_well", -8, 1, solid: false)
        clLow(-8.68, -7.32, 0.32, 1.68, 0, 0.9, .dressed)
        b(-9.1, -8.95, 0.92, 1.08, 0.9, 3, .wood, solid: false)
        b(-7.05, -6.9, 0.92, 1.08, 0.9, 3, .wood, solid: false)
        b(-9.2, -6.8, 0.85, 1.15, 3, 3.12, .wood, solid: false)
        prop("wooden_crate_01", -11.7, 8.6, yaw: 0, scale: 2)
        prop("wine_barrel_01", -3.4, 8.8, scale: 1.1)
        prop("wooden_crate_02", -3.4, -5.4, yaw: 90, scale: 1.6)

        // South fork and tanners' alley
        prop("wine_barrel_01", -20, 6.4, scale: 1.05)
        prop("wooden_crate_01", -33, 13.8, yaw: 90, scale: 2)
        prop("wine_barrel_01", -29.4, 21, scale: 1.1)
        prop("wooden_crate_02", -26.8, 26, y: L1, yaw: 0, scale: 1.6)
        prop("wine_barrel_01", -29.3, 34.8, y: L1, scale: 1.1)
        prop("wooden_crate_01", -21, 35, y: L1, yaw: 0, scale: 2)
        prop("planter_pot_clay", -25.5, 30.8, y: L1 + 0.02, scale: 2.2)
        prop("wine_barrel_01", -18, 30.8, y: L1, scale: 1.1)

        // Balconies, washing and chimneys: the town is lived in.
        clChimney(-44, -23, y: 11, top: 14.2)
        clChimney(-55, -24, y: 8, top: 11)
        clChimney(-43, 21, y: 10.6, top: 13.8)
        clChimney(-34, 24, y: 8.4, top: 11)
        clChimney(-21, -30, y: 8.6, top: 11.2)
        clChimney(-30.2, -20, y: 7, top: 9.1, .plaster)
        clChimney(-18, 0, y: 8, top: 10.4, .sandstone)
        clChimney(-20, 16, y: 9.1, top: 11.8)
        clChimney(-20, 26, y: 7.6, top: 9.8)
        clChimney(-22, 42, y: 8.6, top: 11.2)
        clChimney(36.5, -27, y: 6.8, top: 9.4)
        clChimney(-34.5, -9, y: 6.6, top: 8.8)
        clBalcony("S", -16, -44, 3.1)
        clBalcony("N", 16, -43, 3.1)
        clBalcony("E", -38, -21, 2.9, pots: false)
        clBalcony("N", 6, -34.5, 2.8, w: 1.1, pots: false)
        clBalcony("N", 10, -24, 3.3)
        clBalcony("W", -26, 13.5, 2.9, w: 1.2)
        clBalcony("E", -13, -3, 2.9, w: 1.2)
        clLaundry(-38, -33.5, -28, 4.3)
        clLaundry(-30, -26, 25, 4.6)
        clLaundry(-30, -26, -19, 4.2)
        clLaundry(-26, -16, 33, 4.9)

        // Timber beams braced across the alleys.
        b(-38, -33.5, -20.2, -19.8, 4.6, 4.9, .wood, solid: false)
        b(-38, -33.5, -33.2, -32.8, 5.4, 5.7, .wood, solid: false)
        b(-30, -26, -35.2, -34.8, 5.2, 5.5, .wood, solid: false)
        b(-30, -26, 27.8, 28.2, 5.6, 5.9, .wood, solid: false)
        b(-22, -16, -8.2, -7.8, 4.9, 5.2, .wood, solid: false)
    }

    func clWayfinding() {
        let green = float4(0.20, 0.62, 0.30, 0.8)
        let amber = float4(0.85, 0.62, 0.12, 0.8)
        // Site letters on the floors and walls.
        paint("A", float3(15, L2 + 0.03, -21), normal: float3(0, 1, 0), height: 2.6, up: float3(0, 0, -1), color: amber)
        paint("A", float3(1.82, L2 + 2.4, -22), normal: float3(1, 0, 0), height: 2.4, color: amber)
        paint("A", float3(15, L2 + 2.4, -39.18), normal: float3(0, 0, 1), height: 2.4, color: amber)
        paint("B", float3(16, L2 + 0.03, 27), normal: float3(0, 1, 0), height: 3, up: float3(0, 0, -1), color: green)
        paint("B", float3(3, L2 + 2.9, 19), normal: float3(1, 0, 0), height: 2.6, color: green)
        paint("B", float3(22, L2 + 2.9, 37.97), normal: float3(0, 0, -1), height: 2.6, color: green)
        // Route signs where the lanes divide. ">" reads to the viewer's right: east on a south-facing wall, west on a
        // north-facing one, north on an east-facing one, south on a west-facing one.
        paint("A >", float3(-37.98, 3.0, -24), normal: float3(1, 0, 0), height: 1.2, color: amber)
        paint("A >", float3(-24, 2.9, -13.98), normal: float3(0, 0, 1), height: 1.2, color: amber)
        paint("< B", float3(-33.5, 2.9, 14.98), normal: float3(0, 0, -1), height: 1.2, color: green)
        paint("< B", float3(-16.5, 2.8, 9.98), normal: float3(0, 0, -1), height: 1.0, color: green)
        paint("B >", float3(-6.5, 2.2, 9.98), normal: float3(0, 0, -1), height: 1.0, color: green)
        paint("< A", float3(-10, 1.0, -23.98), normal: float3(0, 0, 1), height: 0.9, color: amber)
        paint("A", float3(-1.98, 1.1, -6.5), normal: float3(-1, 0, 0), height: 0.9, color: amber)
        paint("B", float3(-1.98, 1.1, 6.5), normal: float3(-1, 0, 0), height: 0.9, color: green)
        paint("A >", float3(6, L2 + 2.2, -11.98), normal: float3(0, 0, 1), height: 1.1, color: amber)
        paint("< B", float3(9.5, L2 + 2.2, 14.98), normal: float3(0, 0, -1), height: 1.1, color: green)
        paint("B", float3(-9.5, L2 + 1.6, 18.62), normal: float3(0, 0, 1), height: 1.1, color: green)
    }
}
