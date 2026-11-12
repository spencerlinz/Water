import Foundation
import simd

/// Foundry: an original steelworks at dusk. Attackers start in the east at the ore dock, defenders in the west at
/// the mill yard. Three routes run west from the dock: the rail cut along the north wall, the gate into the casting
/// yard in the middle, and the scrap alley and service tunnel in the south. Site A is the furnace hall (south-west),
/// a roofed hall with a raised charging deck. Site B is the rail yard (north-west), open ground full of freight
/// wagons. The rolling mill between them has a dog-leg passage east to west and a cross aisle joining the two sites.
extension GameMap {
    // MARK: layout

    func buildFoundry() {
        // The sun position comes from the sky image: low in the north-north-east.
        environment = MapEnvironment(
            skyFile: "sky_foundry.jpg",
            sunDirection: normalize(float3(0.541, 0.250, -0.803)),
            sunColor: float3(1.0, 0.58, 0.32) * 3.8,
            ambient: 0.92,
            fogColor: float3(0.25, 0.19, 0.23),
            fogDensity: 0.0024,
            exposure: 1.0)
        playArea = AABB(min: float3(-60, 0, -48), max: float3(60, 0, 48))

        siteA = AABB(min: float3(-30, -1, 15), max: float3(-8, 4, 39.5))
        siteB = AABB(min: float3(-38, -1, -46), max: float3(-8, 4, -11))
        attackerBuy = AABB(min: float3(41, -1, -17), max: float3(59.5, 4, 15))
        defenderBuy = AABB(min: float3(-59.5, -1, -16.5), max: float3(-41, 4, 16.5))
        attackerSpawns = [float3(55, 0, 0), float3(53, 0, -6), float3(53, 0, 6), float3(45, 0, -3), float3(45, 0, 5)]
        defenderSpawns = [float3(-56, 0, 4), float3(-53, 0, -2), float3(-53, 0, 8), float3(-49, 0, 1), float3(-49, 0, 6)]
        attackerFacing = .pi / 2
        defenderFacing = -.pi / 2

        // Each hold looks at a door the attackers come through: a soldier only notices what is in front of them.
        holdA = [
            HoldSpot(position: float3(-40, 2.1, 37), look: float3(-7, 1.5, 35.5)),
            HoldSpot(position: float3(-14.5, 2.1, 41.5), look: float3(-11, 1.5, 16)),
            HoldSpot(position: float3(-30, 2.1, 41), look: float3(-19, 1.5, 22)),
            HoldSpot(position: float3(-17.5, 0, 31), look: float3(-7, 1.5, 33.5)),
            HoldSpot(position: float3(-19, 0, 23), look: float3(-11, 1.5, 14)),
            HoldSpot(position: float3(-31, 0, 18), look: float3(-27, 1.5, 13)),
            HoldSpot(position: float3(-21, 0, 24.5), look: float3(-7, 1.5, 30)),
            HoldSpot(position: float3(-11, 0, 18.5), look: float3(-11, 1.5, 8)),
        ]
        holdB = [
            HoldSpot(position: float3(-23.2, 1.2, -16.5), look: float3(-10, 1.5, -12)),
            HoldSpot(position: float3(-18, 0, -27), look: float3(-6, 1.5, -33)),
            HoldSpot(position: float3(-16, 0, -36), look: float3(-5, 1.5, -35.5)),
            HoldSpot(position: float3(-13, 0, -17), look: float3(-10, 1.5, -11)),
            HoldSpot(position: float3(-32, 0, -26), look: float3(-16, 1.5, -29)),
            HoldSpot(position: float3(-23, 0, -13), look: float3(-27, 1.5, -9)),
            HoldSpot(position: float3(-22.5, 0, -25.5), look: float3(-7, 1.5, -33)),
            HoldSpot(position: float3(-24, 0, -36), look: float3(-16, 1.5, -31)),
        ]
        // Index 0 north (rail cut), 1 mid (casting yard), 2 south (scrap alley and tunnel).
        lanes = [
            [float3(42, 0, -29), float3(26, 0, -35), float3(13, 0, -30)],
            [float3(34, 0, 0), float3(17, 0, 3)],
            [float3(44, 0, 22), float3(29, 0, 27)],
        ]
        preferredLane = [2, 0]
        lineUpOrigin = float3(50, 0, -23.5)
        menuCenter = float3(-8, 0, -4)
        menuRadius = 30
        menuHeight = 17

        foundryShell()
        foundryMillShed()
        foundryHall()
        foundryRailYard()
        foundryRailCut()
        foundryCastingYard()
        foundryTunnel()
        foundryOreDock()
        foundryMillYard()
        foundrySkyline()
        foundryDressing()
        foundryPaint()
    }


    // MARK: ground, perimeter and filler blocks

    private func foundryShell() {
        b(-100, 100, -100, 70, -1, 0, .cinder)

        // The north wall is low so the evening sun reaches the rail yard over it.
        foundryBlock(-61.5, 61.5, -49.5, -48, h: 3.6, .sootbrick, roof: .steel)
        foundryBlock(-61.5, -60, -48, 48, h: 9, .sootbrick, roof: .steel)
        foundryBlock(-61.5, 61.5, 48, 49.5, h: 8.6, .sootbrick, roof: .steel)
        foundryBlock(60, 61.5, -48, 48, h: 5.5, .sootbrick, roof: .steel)
        pilastersAlongX(-40, 60, z: -48, depth: 0.3, every: 6, h: 3.4)
        pilastersAlongZ(-48, 36, x: 60, depth: -0.3, every: 7, h: 5.1)
        pilastersAlongZ(-17, 18, x: -60, depth: 0.3, every: 6, h: 8.6)

        // South-east sheds behind the scrap alley and the tunnel.
        foundryBlock(-6, 24, 38, 48, h: 6.2, .sootbrick, roof: .iron)
        foundryBlock(24, 60, 36, 48, h: 5.2, .iron, roof: .roof)
        pilastersAlongX(26, 60, z: 36, depth: -0.25, every: 5, h: 5)
    }

    // MARK: rolling mill (between the sites)

    private func foundryMillShed() {
        let roofBase: Float = 4.6, top: Float = 6
        // Solid masses around the cross-shaped passage. Their tops meet the passage roof at one height.
        b(-22, -14, -9, 3, 0, top, .sootbrick)
        b(-22, -14, 9, 13, 0, top, .sootbrick)
        b(-40, -32, -9, -6, 0, top, .sootbrick)
        b(-40, -32, 0, 13, 0, top, .sootbrick)
        // North and south walls of the cross aisle, with doors in line.
        b(-32, -29, -9, -8, 0, top, .sootbrick)
        b(-25, -22, -9, -8, 0, top, .sootbrick)
        b(-32, -29, 12, 13, 0, top, .sootbrick)
        b(-25, -22, 12, 13, 0, top, .sootbrick)
        // Roof over the passages.
        b(-32, -22, -8, 12, roofBase, top, .sootbrick)
        b(-22, -14, 3, 9, roofBase, top, .sootbrick)
        b(-40, -32, -6, 0, roofBase, top, .sootbrick)
        b(-32, -22, -8, 12, roofBase - 0.03, roofBase, .concrete, solid: false)
        b(-22, -15, 3, 9, roofBase - 0.03, roofBase, .concrete, solid: false)
        b(-39, -32, -6, 0, roofBase - 0.03, roofBase, .concrete, solid: false)
        // Lintels over the four doors, down to door height.
        b(-29, -25, -9, -8, 3.5, top, .sootbrick)
        b(-29, -25, 12, 13, 3.5, top, .sootbrick)
        b(-15, -14, 3, 9, 3.7, roofBase, .sootbrick)
        b(-40, -39, -6, 0, 3.7, roofBase, .sootbrick)
        // Outer roof and trim.
        b(-40.2, -13.8, -9.2, 13, top, top + 0.1, .iron, solid: false)
        b(-40.3, -13.7, -9.3, -9, top - 0.3, top + 0.05, .steel, solid: false)
        b(-13.95, -13.7, -9.3, 13, top - 0.3, top + 0.03, .steel, solid: false)
        b(-40.3, -40.0, -9, 13, top - 0.3, top + 0.04, .steel, solid: false)
        slab(-40, -14, -9, 13, .floor)
        pilastersAlongX(-22, -14, z: -9, depth: -0.25, every: 4, h: 5.7)
        pilastersAlongZ(-9, 3, x: -14, depth: 0.25, every: 4, h: 5.7)
        pilastersAlongZ(0, 13, x: -40, depth: -0.25, every: 4, h: 5.7)

        // The roller stand in the middle of the cross aisle blocks any sightline from one site to the other.
        b(-29, -25, 0, 4, 0, 2.7, .steel)
        b(-28.4, -25.6, 0.6, 3.4, 2.7, 3.2, .metal, solid: false)
        b(-29.15, -24.85, 0.5, 1.0, 0, 3.0, .iron, solid: false)
        b(-29.2, -24.8, 3.0, 3.5, 0, 3.05, .iron, solid: false)
        ingots(-31.2, -29.8, -6.5, -3.8, h: 1.3)
        ingots(-24.2, -22.8, 7.4, 10.4, h: 1.5)

        wallLamp(-22.05, 3.7, -3, normal: float3(-1, 0, 0), strength: 2.4, radius: 11)
        wallLamp(-31.95, 3.7, 7, normal: float3(1, 0, 0), strength: 2.4, radius: 11)
        wallLamp(-19, 3.7, 8.95, normal: float3(0, 0, -1), strength: 2.0, radius: 8)
        wallLamp(-36, 3.7, -5.95, normal: float3(0, 0, 1), strength: 2.0, radius: 8)
        pipeZ(x: -23, -8, 12, y: 4.2, r: 0.14)
        pipeZ(x: -31, -8, 12, y: 4.2, r: 0.14)

        prop("utility_box_01", -37, -0.35, yaw: 180)
        prop("Barrel_01", -20.5, 3.6, scale: 1.1)
        prop("Barrel_01", -21.3, 4.3, scale: 1.1)
        prop("wooden_crate_02", -31, 10.4, yaw: 8, scale: 1.5)
    }

    // MARK: furnace hall (site A)

    private func foundryHall() {
        let wallTop: Float = 12, sill: Float = 8, head: Float = 10.5
        // North wall: doors from the casting yard and from the mill's cross aisle.
        b(-43, -29, 13, 14, 0, sill, .sootbrick)
        b(-25, -14, 13, 14, 0, sill, .sootbrick)
        b(-8, -6, 13, 14, 0, sill, .sootbrick)
        b(-29, -25, 13, 14, 3.5, sill, .sootbrick)
        b(-14, -8, 13, 14, 4.2, sill, .sootbrick)
        // East wall: the tunnel door.
        b(-7, -6, 14, 33, 0, sill, .sootbrick)
        b(-7, -6, 38, 47, 0, sill, .sootbrick)
        b(-7, -6, 33, 38, 3.5, sill, .sootbrick)
        // Clerestory piers above: open slots let the low sun stream in.
        for (a, c) in [(-43, -41), (-37, -35), (-31, -29), (-25, -23), (-19, -17), (-13, -11), (-7, -6)] as [(Float, Float)] {
            b(a, c, 13, 14, sill, head, .sootbrick)
        }
        for (a, c) in [(14, 16), (20, 22), (26, 28), (32, 34), (38, 40), (44, 47)] as [(Float, Float)] {
            b(-7, -6, a, c, sill, head, .sootbrick)
        }
        for x in stride(from: Float(-39), through: -9, by: 6) {
            b(x - 0.05, x + 0.05, 13.4, 13.6, sill, head, .steel, solid: false)
        }
        for z in stride(from: Float(18), through: 42, by: 6) {
            b(-6.6, -6.4, z - 0.05, z + 0.05, sill, head, .steel, solid: false)
        }
        b(-43, -6, 13, 14, head, wallTop, .sootbrick)
        b(-7, -6, 14, 47, head, wallTop, .sootbrick)
        // West wall: a ground door and an upper door onto the deck.
        b(-43, -42, 18.5, 28, 0, wallTop, .sootbrick)
        b(-43, -42, 33, 47, 0, wallTop, .sootbrick)
        b(-43, -42, 14, 18.5, 3.8, wallTop, .sootbrick)
        b(-43, -42, 28, 33, 0, 2.1, .sootbrick)
        b(-43, -42, 28, 33, 5.4, wallTop, .sootbrick)
        // South wall and roof.
        b(-43, -6, 47, 48, 0, wallTop, .sootbrick)
        b(-43.3, -5.7, 12.7, 48.2, wallTop, wallTop + 0.4, .wood)
        b(-43.35, -5.65, 12.65, 48.25, wallTop + 0.4, wallTop + 0.46, .iron, solid: false)
        b(-40, -11, 22, 40, wallTop + 0.46, wallTop + 2.0, .sootbrick, solid: false)
        b(-40.3, -10.7, 21.7, 40.3, wallTop + 2.0, wallTop + 2.25, .iron, solid: false)
        pilastersAlongX(-43, -6, z: 13, depth: -0.3, every: 6, h: 11.6)
        pilastersAlongZ(14, 47, x: -6, depth: 0.3, every: 6, h: 11.6)
        pilastersAlongZ(14, 36, x: -43, depth: -0.3, every: 6, h: 11.6)
        // The floor is black foundry sand (the bare ground), with a paved aisle along the north wall.
        slab(-42, -7, 14, 18, .floor)
        slab(-30, -24, 18, 21, .floor)

        // Roof trusses. The lamps hang from them.
        for x in [-36, -29, -22, -14] as [Float] {
            b(x - 0.18, x + 0.18, 14, 47, 10, 10.5, .steel)
            for z in stride(from: Float(16), through: 46, by: 5) {
                b(x - 0.08, x + 0.08, z - 0.08, z + 0.08, 10.5, wallTop, .steel, solid: false)
            }
        }
        for (x, z, s) in [(-36, 18, 2.2), (-36, 36, 2.0), (-29, 18, 2.0), (-29, 37, 1.9), (-22, 18, 2.2), (-22, 30, 2.3), (-14, 20, 2.2), (-14, 33, 2.3)] as [(Float, Float, Float)] {
            prop("hanging_industrial_lamp", x, z, y: 8.64, solid: false)
            lamps.append(Lamp(position: float3(x, 8.5, z), color: float3(1.0, 0.72, 0.44) * s, radius: 21))
        }

        foundryFurnace()
        foundryDecks()
        foundryCrane()

        // Door frames with shutters rolled most of the way up.
        b(-14.2, -14, 12.86, 14.14, 0, 4.2, .steel, solid: false)
        b(-8, -7.8, 12.86, 14.14, 0, 4.2, .steel, solid: false)
        b(-14, -8, 12.9, 13.0, 3.5, 4.21, .iron, solid: false)
        b(-29.2, -29, 12.86, 14.14, 0, 3.5, .steel, solid: false)
        b(-25, -24.8, 12.86, 14.14, 0, 3.5, .steel, solid: false)
        b(-7.14, -5.86, 32.8, 33, 0, 3.5, .steel, solid: false)
        b(-7.14, -5.86, 38, 38.2, 0, 3.5, .steel, solid: false)
        b(-43.14, -41.86, 18.5, 18.7, 0, 3.8, .steel, solid: false)
        b(-43.1, -43, 14, 18.5, 3.3, 3.81, .iron, solid: false)

        // Cover on the floor.
        ingots(-23, -13, 19, 21.5, h: 1.25)   // casting bed
        for x in stride(from: Float(-22), through: -14, by: 2.0) {
            b(x, x + 1.4, 19.4, 21.1, 1.25, 1.45, .sootbrick, solid: false)
        }
        ingots(-12, -9, 24, 27, h: 1.8)
        ingots(-24.5, -21.5, 31, 34, h: 1.9)
        ingots(-36, -33, 16, 19, h: 1.5)
        // A ladle on its stand, near the tunnel door.
        b(-17, -12, 33, 37, 0, 1.0, .sootbrick)
        b(-16.5, -12.5, 33.5, 36.5, 1.0, 3.2, .steel)
        b(-16.7, -12.3, 33.3, 36.7, 3.2, 3.45, .sootbrick, solid: false)
        // Columns carrying the crane runway.
        steelColumn(-19.6, 18, h: 9.6)
        steelColumn(-19.6, 39, h: 9.6)
        steelColumn(-19.6, 31.5, h: 9.6)

        crateStack(-15, 29, yaw: 78)
        prop("wooden_crate_02", -28, 37, yaw: 12, scale: 1.7)
        prop("wooden_crate_02", -26, 38, yaw: 80, scale: 1.5)
        prop("wooden_crate_02", -29, 16.2, yaw: 40, scale: 1.6)
        prop("Barrel_01", -8.6, 31.4, scale: 1.1)
        prop("barrel_03", -8.2, 30.2, yaw: 30)
        prop("propane_tank", -9, 16, scale: 1.3)
        prop("propane_tank", -9.8, 15.5, scale: 1.3)
        prop("utility_box_01", -41.5, 20, yaw: 90)
        prop("cement_bag", -32, 38.5, yaw: 20, scale: 1.3, solid: false)
        prop("ammo_box", -12.5, 22.5, yaw: 40, scale: 2.0, solid: false)
    }

    private func foundryFurnace() {
        let x0: Float = -34, x1: Float = -25, z0: Float = 22, z1: Float = 33
        b(x0, x1, z0, z1, 0, 4.5, .sootbrick)
        b(x0 + 0.8, x1 - 0.8, z0 + 0.8, z1 - 0.8, 4.5, 10.8, .steel)
        b(x0 + 2, x1 - 2, z0 + 2.5, z1 - 2.5, 10.8, 27, .steel)
        // Bands and hoops.
        for (y, inset) in [(1.2, -0.06), (2.8, -0.07), (4.5, -0.1)] as [(Float, Float)] {
            b(x0 + inset, x1 - inset, z0 + inset, z1 - inset, y - 0.18, y + 0.08, .iron, solid: false)
        }
        for y in [6.0, 7.6, 9.2, 10.8] as [Float] {
            b(x0 + 0.72, x1 - 0.72, z0 + 0.72, z1 - 0.72, y - 0.12, y + 0.06, .iron, solid: false)
        }
        for y in [13.0, 16.0, 19.0, 22.0, 25.0, 27.0] as [Float] {
            b(x0 + 1.92, x1 - 1.92, z0 + 2.42, z1 - 2.42, y - 0.15, y + 0.1, .iron, solid: false)
        }
        // The tap hole faces the site; a channel of molten metal runs from it.
        b(x1, x1 + 0.05, 26.4, 29.6, 0.5, 3.0, .iron, solid: false)
        b(x1 + 0.03, x1 + 0.08, 26.9, 29.1, 0.8, 2.6, .brick, solid: false)
        b(x1, x1 + 3.5, 27, 29, 0, 0.55, .sootbrick)
        b(x1 + 0.05, x1 + 3.3, 27.5, 28.5, 0.55, 0.58, .white, solid: false)
        lamps.append(Lamp(position: float3(x1 + 0.5, 1.5, 28), color: float3(1.0, 0.34, 0.07) * 5.5, radius: 16))
        lamps.append(Lamp(position: float3(x1 + 0.5, 1.5, 28), color: float3(1.0, 0.36, 0.06) * 10, radius: 2.8))
        // A second, smaller mouth faces the mill door.
        b(-31, -28, z0 - 0.05, z0, 0.5, 2.8, .iron, solid: false)
        b(-30.5, -28.5, z0 - 0.08, z0 - 0.03, 0.8, 2.4, .brick, solid: false)
        lamps.append(Lamp(position: float3(-29.5, 1.5, z0 - 0.5), color: float3(1.0, 0.34, 0.07) * 4.0, radius: 13))
        lamps.append(Lamp(position: float3(-29.5, 1.5, z0 - 0.5), color: float3(1.0, 0.36, 0.06) * 9, radius: 2.4))
        // Pipes climbing the shell.
        pipeY(-24.75, 25, 0, 12, r: 0.2)
        pipeY(-24.75, 31, 0, 12, r: 0.16)
    }

    private func foundryDecks() {
        let y: Float = 2.1
        // A charging deck along the south and west walls. Solid underneath, so bots can use it.
        b(-42, -7, 40, 47, 0, y, .sootbrick)
        b(-42, -38, 22, 40, 0, y, .sootbrick)
        b(-41.95, -7.05, 40.05, 46.95, y, y + 0.015, .metal, solid: false)
        b(-41.95, -38.05, 22.05, 39.95, y, y + 0.012, .metal, solid: false)
        // Stairs up: rising 0.3 m a step.
        stairs(x0: -42, x1: -38, z0: 18.7, z1: 22, top: y, count: 6, axis: "z", ascending: true, .metal)
        stairs(x0: -38, x1: -34.7, z0: 34.5, z1: 38.5, top: y, count: 6, axis: "x", ascending: false, .metal)
        stairs(x0: -24, x1: -20, z0: 36.7, z1: 40, top: y, count: 6, axis: "z", ascending: true, .metal)
        stairs(x0: -12, x1: -8, z0: 36.7, z1: 40, top: y, count: 6, axis: "z", ascending: true, .metal)
        stairs(x0: -47, x1: -43, z0: 28, z1: 33, top: y, count: 6, axis: "x", ascending: true, .metal)
        // Handrails with gaps at the stairs and two places to drop down.
        railingZ(x: -38, 22, 28, y: y)
        railingZ(x: -38, 30, 34.5, y: y)
        railingZ(x: -38, 38.5, 40, y: y)
        railingX(-37.9, -31, z: 40, y: y)
        railingX(-29, -24, z: 40, y: y)
        railingX(-20, -12, z: 40, y: y)
        railingX(-8, -7, z: 40, y: y)
        // Cover up on the deck.
        crateStack(-33, 43.5, y: y, yaw: 85)
        // A charging machine parked on its rails.
        for z in [42.6, 45.2] as [Float] {
            b(-41.5, -7.5, z - 0.05, z + 0.05, y, y + 0.1, .steel, solid: false)
        }
        b(-28, -24, 41.8, 46, y, y + 2.4, .steel)
        b(-28.3, -23.7, 41.5, 46.3, y + 2.4, y + 2.6, .iron, solid: false)
        b(-29.5, -28, 43.2, 44.6, y + 0.8, y + 1.4, .steel, solid: false)
        pipeX(-42, -7, z: 14.35, y: 6.9, r: 0.22)
        pipeX(-42, -7, z: 14.9, y: 6.7, r: 0.14)
        pipeZ(x: -41.65, 14, 47, y: 7.2, r: 0.2)
        pipeZ(x: -7.35, 14, 47, y: 6.4, r: 0.16)
        pipeX(-42, -7, z: 46.65, y: 6.9, r: 0.2)
        prop("wooden_crate_02", -20.8, 45.6, y: y, yaw: 15, scale: 1.7)
        prop("Barrel_01", -14, 45.5, y: y, scale: 1.1)
        prop("Barrel_01", -13, 46, y: y, scale: 1.1)
        prop("wooden_crate_02", -40.2, 30, y: y, yaw: 5, scale: 1.4)
        ingotsAt(y, -19, -16, 42, 44, h: 1.2)
        wallLamp(-30, 5.4, 46.95, normal: float3(0, 0, -1), strength: 2.6, radius: 13)
        wallLamp(-12, 5.4, 46.95, normal: float3(0, 0, -1), strength: 2.6, radius: 13)
        wallLamp(-41.95, 5.4, 25, normal: float3(1, 0, 0), strength: 2.4, radius: 12)
    }

    private func foundryCrane() {
        // Runways along the hall's length, one on columns and one on the east wall.
        b(-20.05, -19.15, 14, 47, 9.6, 10.0, .steel)
        b(-7.7, -7, 14, 47, 9.6, 10.0, .steel)
        prop("overhead_crane", -13.4, 27, y: 5.4, solid: false)
    }

    // MARK: rail yard (site B)

    private func foundryRailYard() {
        // West end: the engine shed, tracks running into its doors.
        foundryBlock(-60, -42, -48, -17, h: 6.4, .sootbrick, roof: .iron)
        foundryBlock(-6, -4, -48, -38.5, h: 4.4, .sootbrick, roof: .steel)
        foundryBlock(-6, -4, -32.4, -14, h: 4.5, .sootbrick, roof: .steel)
        for z in [-40, -31, -22] as [Float] {
            shutter(x: -42, z, width: 5, h: 4.4)
        }

        // The tracks stop at buffers either side of the wall.
        track(-42, -7, z: -40)
        track(-42, -7, z: -31)
        track(-42, -7.2, z: -22)
        track(-3, 53, z: -40)
        track(-3, 53, z: -31)
        for z in [-40, -31] as [Float] {
            bufferStop(-8, -7, z: z)
            bufferStop(-3, -2, z: z)
        }
        b(-7.2, -6, -23.5, -20.5, 0, 2.4, .sootbrick)

        foundryWagon(-38, -26, z: -40, .box, number: "F 2217")
        foundryWagon(-23, -11, z: -40, .gondola, number: "F 0834")
        foundryWagon(-33, -21, z: -31, .gondola, number: "F 1190")
        foundryWagon(-19.5, -7.3, z: -22, .box, number: "F 3306")
        foundryWagon(-38, -27, z: -22, .hopper, number: "F 5071")

        // Loading platform on the south side, stairs at both ends.
        b(-38, -22, -18, -12, 0, 1.2, .sootbrick)
        b(-37.95, -22.05, -17.95, -12.05, 1.2, 1.215, .floor, solid: false)
        stairs(x0: -22, x1: -19.8, z0: -17, z1: -13, top: 1.2, count: 3, axis: "x", ascending: false, .floor)
        stairs(x0: -40.2, x1: -38, z0: -17, z1: -13, top: 1.2, count: 3, axis: "x", ascending: true, .floor)
        // The dock office on the platform blocks the long diagonal from the gate into the defenders' yard.
        b(-31, -27, -18, -14, 1.2, 3.8, .sootbrick)
        b(-31.15, -26.85, -18.15, -13.85, 3.8, 3.95, .steel, solid: false)
        windowsX(-31, -27, z: -14, side: 1, y0: 2.2, y1: 3.2, every: 4, w: 2.4)
        windowsZ(-18, -14, x: -27, side: 1, y0: 2.2, y1: 3.2, every: 4, w: 2.4)
        prop("wooden_crate_02", -35, -15.5, y: 1.2, yaw: 10, scale: 1.7)
        prop("wooden_crate_02", -33, -14, y: 1.2, yaw: 85, scale: 1.4)
        prop("wooden_military_crate", -25.4, -14, y: 1.2, yaw: 90, scale: 1.6)
        prop("Barrel_01", -23, -13.2, y: 1.2, scale: 1.1)

        // A switchman's hut and stacked timber break up the long lanes between the wagons.
        foundryBlock(-15, -12, -28, -25, h: 3.1, .sootbrick, roof: .roof)
        windowsX(-15, -12, z: -25, side: 1, y0: 1.4, y1: 2.5, every: 3, w: 1.8)
        windowsZ(-28, -25, x: -15, side: -1, y0: 1.4, y1: 2.5, every: 3, w: 1.6)
        prop("wooden_crate_02", -30, -26.5, yaw: 0, scale: 1.8)
        prop("wooden_crate_02", -30.3, -24.8, yaw: 90, scale: 1.5)
        b(-19.5, -17.5, -37.2, -32.2, 0, 2.2, .wood)
        b(-19.3, -17.7, -36.8, -32.6, 2.2, 2.32, .steel, solid: false)
        prop("concrete_road_barrier", -10, -11.4, yaw: 0, scale: 1.3)
        prop("concrete_road_barrier", -41, -8.5, yaw: 90, scale: 1.2)
        prop("concrete_road_barrier", -38.5, -19.6, yaw: 0, scale: 1.2)

        // A gantry crane straddles the tracks. Its legs are solid; the top is out of reach.
        steelColumn(-17, -37.6, h: 8)
        steelColumn(-17, -18.6, h: 8)
        b(-17.3, -16.7, -39, -17.4, 8, 8.6, .steel, solid: false)
        b(-17.15, -16.85, -29, -28.2, 5.0, 8, .metal, solid: false)
        b(-18.2, -15.8, -29.8, -27.4, 3.9, 5.0, .steel, solid: false)

        // A water crane beside track 3.
        b(-24.9, -24.5, -25.1, -24.7, 0, 3.6, .steel)
        b(-24.95, -24.45, -23.4, -24.7, 3.3, 3.5, .steel, solid: false)
        b(-25.05, -24.35, -23.6, -23.3, 2.9, 3.35, .iron, solid: false)

        // Clutter along the north wall.
        prop("Barrel_01", -36, -47, scale: 1.1)
        prop("Barrel_01", -35, -46.6, scale: 1.1)
        prop("barrel_03", -35.6, -45.9, yaw: 50)
        prop("old_tyre", -21, -46.8, scale: 1.2, solid: false)
        prop("old_tyre", -20.2, -46.2, yaw: 50, scale: 1.2, solid: false)
        prop("wooden_military_crate", -13, -46, yaw: 8, scale: 1.8)
        prop("cement_bag", -30, -46.8, yaw: 30, scale: 1.3, solid: false)

        streetLamp(-28, -47.3, strength: 2.0, radius: 12)
        streetLamp(-10, -47.3, strength: 2.0, radius: 12)
        wallLamp(-42.05, 5.2, -26.5, normal: float3(1, 0, 0), color: float3(1.0, 0.62, 0.3), strength: 2.4, radius: 13)
        wallLamp(-27, 3.9, -9.05, normal: float3(0, 0, -1), color: float3(1.0, 0.62, 0.3), strength: 2.4, radius: 13)
    }

    // MARK: rail cut (north route)

    private func foundryRailCut() {
        // The tipple: a wall across the cut with two offset openings over the tracks.
        let top: Float = 5.4
        b(7, 10, -48, -42.5, 0, top, .sootbrick)
        b(7, 10, -37.5, -32, 0, top, .sootbrick)
        b(7, 10, -27.5, -24, 0, top, .sootbrick)
        b(7, 10, -42.5, -37.5, 3.7, top, .sootbrick)
        b(7, 10, -32, -27.5, 3.7, top, .sootbrick)
        b(6.86, 10.14, -48, -24, top, top + 0.12, .steel, solid: false)
        b(6.9, 10.1, -42.3, -37.7, 3.55, 3.72, .steel, solid: false)
        b(6.9, 10.1, -31.8, -27.7, 3.55, 3.71, .steel, solid: false)

        foundryWagon(14, 26, z: -40, .box, number: "F 4418")
        foundryWagon(18, 30, z: -31, .gondola, number: "F 2650")
        foundryWagon(33, 45, z: -40, .gondola, number: "F 1742")

        // A weigh hut closes the northern lane, and the sheds to the south carry the wall.
        foundryBlock(28, 31, -47.9, -42, h: 3.3, .sootbrick, roof: .roof)
        // A signal cabin stands in the middle lane, so nobody sees the length of the cut from the dock.
        foundryBlock(36, 39, -29.6, -24, h: 3.2, .sootbrick, roof: .roof)
        windowsZ(-29.6, -24, x: 39, side: 1, y0: 1.5, y1: 2.6, every: 5.6, w: 1.8)
        foundryBlock(31, 35, -38.6, -33, h: 3.7, .sootbrick, roof: .roof)
        windowsX(31, 35, z: -33, side: 1, y0: 1.5, y1: 2.9, every: 4, w: 2.6)
        windowsZ(-38.6, -33, x: 35, side: 1, y0: 1.5, y1: 2.9, every: 5.6, w: 2.6)
        foundryBlock(-4, 13.5, -24, -14, h: 3.8, .iron, roof: .steel)
        foundryBlock(19.5, 24, -24, -14, h: 4.1, .iron, roof: .steel)
        foundryBlock(24, 40, -24, -6, h: 5, .sootbrick, roof: .iron)
        pilastersAlongX(-4, 13.5, z: -24, depth: -0.2, every: 3, h: 3.5)
        pilastersAlongX(22, 38, z: -24, depth: -0.25, every: 4, h: 4.3)

        crateStack(16, -26, yaw: 10)
        prop("concrete_road_barrier", 3, -26, yaw: 90, scale: 1.3)
        prop("concrete_road_barrier", 3, -44, yaw: 90, scale: 1.3)
        prop("Barrel_01", 33.4, -24.9, scale: 1.1)
        prop("barrel_03", 34.5, -25, yaw: 12)
        prop("wooden_crate_02", 20, -44, yaw: 30, scale: 1.7)
        prop("old_tyre", 25, -46.5, yaw: 12, scale: 1.2, solid: false)
        prop("metal_trash_can", 11.5, -24.8, yaw: 0)
        streetLamp(38, -47.3, strength: 2.0, radius: 12)
        wallLamp(5, 3.1, -24.05, normal: float3(0, 0, -1), color: float3(1.0, 0.62, 0.3), strength: 2.2, radius: 11)
    }

    // MARK: casting yard (the middle)

    private func foundryCastingYard() {
        slab(-14, 24, -14, 14, .floor)

        // The gate from the attackers' side: the choke point of the map.
        foundryBlock(24, 26, -6, -3.5, h: 6.2, .sootbrick, roof: .steel)
        foundryBlock(24, 26, 2.5, 6, h: 6.3, .sootbrick, roof: .steel)
        b(24.6, 25.4, -3.5, 2.5, 5.6, 6.0, .steel, solid: false)
        // Gate lane walls.
        foundryBlock(24, 40, 6, 18, h: 5.6, .sootbrick, roof: .iron)
        pilastersAlongZ(-14, -6, x: 24, depth: -0.25, every: 4, h: 4.7)
        pilastersAlongZ(6, 14, x: 24, depth: -0.25, every: 4, h: 5.3)
        pilastersAlongX(24.25, 40, z: 6, depth: -0.25, every: 3.5, h: 5.3)
        pilastersAlongX(24.25, 40, z: -6, depth: 0.25, every: 3.5, h: 4.7)
        slab(26, 40, -6, 6, .pavers)
        wallLamp(26.05, 4.4, -4.8, normal: float3(1, 0, 0), color: float3(1.0, 0.62, 0.3), strength: 2.0, radius: 10)
        wallLamp(23.95, 4.4, 4.2, normal: float3(-1, 0, 0), color: float3(1.0, 0.62, 0.3), strength: 2.0, radius: 10)

        // The pump house in the centre stops anyone seeing from the gate to the mill door.
        foundryBlock(2, 10, -5, 6, h: 4.5, .sootbrick, roof: .iron)
        // The gatehouse straight behind the gate: no sightline passes the gate and carries on across the map.
        foundryBlock(19.5, 22, -5, 4, h: 3.6, .sootbrick, roof: .roof)
        windowsZ(-5, 4, x: 22, side: 1, y0: 1.5, y1: 2.8, every: 3, w: 1.6)
        windowsZ(-5, 4, x: 19.5, side: -1, y0: 1.5, y1: 2.8, every: 4.5, w: 1.6)
        prop("exterior_aircon_unit", 6, 6.2, y: 1.6, yaw: 0, solid: false)
        prop("utility_box_01", 10.25, -2, yaw: 90)
        pipeX(-14, 2, z: -3, y: 4.3, r: 0.16)
        pipeX(-14, 2, z: 4.5, y: 3.9, r: 0.12)
        pipeZ(x: 6, 6, 14, y: 4.0, r: 0.14)
        wallLamp(10.05, 3.2, 3.2, normal: float3(1, 0, 0), color: float3(1.0, 0.62, 0.3), strength: 2.2, radius: 12)
        wallLamp(1.95, 3.2, -2, normal: float3(-1, 0, 0), color: float3(1.0, 0.62, 0.3), strength: 2.2, radius: 12)

        // Stock waiting to be shipped, and a buggy on a short track through the gate.
        ingots(14, 19, -11.5, -8, h: 1.9)
        ingots(-5, -1, -14, -6.5, h: 1.9)
        ingots(-8, -5, 8, 11, h: 1.8)
        ingots(15, 19, 9, 12, h: 1.4)
        track(-14, 18.9, z: -0.5)
        foundryWagon(11.5, 17, z: -0.5, .buggy, number: "12")
        crateStack(-9.5, -5, yaw: 5)
        prop("concrete_road_barrier", 14, 5.6, yaw: 10, scale: 1.3)
        prop("concrete_road_barrier", -12, -10.8, yaw: 0, scale: 1.2)
        prop("Barrel_01", 22.5, -11, scale: 1.1)
        prop("Barrel_01", 21.6, -12, scale: 1.1)
        prop("wooden_crate_02", 11.8, 12.2, yaw: 5, scale: 1.5)
        prop("metal_jerrycan_green", -3, 13, yaw: 30, scale: 1.2, solid: false)

        // Gate lane cover.
        prop("concrete_road_barrier", 32, -3.4, yaw: 0, scale: 1.3)
        prop("concrete_road_barrier", 36, 3.6, yaw: 0, scale: 1.3)
        prop("wooden_crate_02", 29.5, 4.4, yaw: 5, scale: 1.6)
        prop("old_tyre", 38, -4.6, scale: 1.2, solid: false)

        // The north link to the rail cut.
        prop("wooden_crate_02", 18.6, -22.6, yaw: 12, scale: 1.6)
        prop("Barrel_01", 14.4, -15.4, scale: 1.1)
    }

    // MARK: service tunnel and scrap alley (south route)

    private func foundryTunnel() {
        let roofBase: Float = 3.4, roofTop: Float = 4.6
        foundryBlock(-6, 11, 14, 25, h: 5, .sootbrick, roof: .iron)
        foundryBlock(16, 24, 14, 25, h: 5.5, .sootbrick, roof: .iron)
        foundryBlock(-6, 5, 25, 33, h: 5.2, .sootbrick, roof: .iron)
        foundryBlock(10, 24, 30, 38, h: 5.4, .sootbrick, roof: .iron)
        foundryBlock(24, 25, 30, 36, h: 5.6, .sootbrick, roof: .steel)
        foundryBlock(24, 25, 18, 25, h: 5.7, .sootbrick, roof: .steel)
        pilastersAlongX(-8.1, 11, z: 14, depth: -0.25, every: 4.2, h: 4.6)
        pilastersAlongX(14, 23, z: 14, depth: -0.25, every: 4, h: 5.1)

        // Roof sections: east arm, jog and west arm, split so their tops don't overlap.
        b(10, 25, 25, 30, roofBase, roofTop, .sootbrick)
        b(5, 10, 25, 38, roofBase, roofTop, .sootbrick)
        b(-6, 5, 33, 38, roofBase, roofTop, .sootbrick)
        b(10, 25, 25, 30, roofBase - 0.03, roofBase, .concrete, solid: false)
        b(5, 10, 25, 38, roofBase - 0.03, roofBase, .concrete, solid: false)
        b(-6, 5, 33, 38, roofBase - 0.03, roofBase, .concrete, solid: false)
        b(25, 25.1, 24.8, 30.2, roofBase - 0.2, roofTop, .steel, solid: false)
        slab(10, 25, 25, 30, .floor)
        slab(5, 10, 25, 38, .floor)
        slab(-6, 5, 33, 38, .floor)
        slab(11, 16, 14, 25, .floor)

        wallLamp(20, 3.0, 25.05, normal: float3(0, 0, 1), strength: 2.6, radius: 10)
        wallLamp(7.5, 3.0, 37.95, normal: float3(0, 0, -1), strength: 2.6, radius: 10)
        wallLamp(-1, 3.0, 33.05, normal: float3(0, 0, 1), strength: 2.6, radius: 10)
        wallLamp(12, 3.0, 29.95, normal: float3(0, 0, -1), strength: 2.0, radius: 8)
        pipeX(10, 25, z: 29.6, y: 3.1, r: 0.09)
        pipeX(10, 25, z: 29.2, y: 3.15, r: 0.07)
        pipeX(-6, 5, z: 37.6, y: 3.1, r: 0.09)
        pipeZ(x: 9.6, 30, 38, y: 3.1, r: 0.09)

        prop("metal_trash_can", 2, 37, yaw: 0)
        prop("utility_box_01", 21, 25.25, yaw: 0)
        prop("wooden_crate_02", 6.2, 36.9, yaw: 10, scale: 1.3)

        // The scrap alley outside the portal.
        slab(25, 40, 18, 36, .pavers)
        foundryWagon(33.5, 39.5, z: 27.5, .scrap, number: "")
        prop("covered_car", 44, 32, yaw: 90)
        prop("wooden_military_crate", 28, 22, yaw: 20, scale: 1.8)
        prop("concrete_road_barrier", 29, 33, yaw: 0, scale: 1.3)
        prop("Barrel_01", 37.5, 19.5, scale: 1.1)
        prop("barrel_03", 38.6, 19.2, yaw: 40)
        prop("old_tyre", 31, 35, scale: 1.2, solid: false)
        prop("old_tyre", 32.2, 34.7, yaw: 70, scale: 1.2, solid: false)
        prop("trashbag", 25.8, 34.4, scale: 1.1, solid: false)
        wallLamp(25.05, 3.3, 22, normal: float3(1, 0, 0), color: float3(1.0, 0.62, 0.3), strength: 2.0, radius: 10)
        wallLamp(26, 3.0, 35.95, normal: float3(0, 0, -1), color: float3(1.0, 0.62, 0.3), strength: 2.0, radius: 10)
    }

    // MARK: ore dock (attackers' spawn)

    private func foundryOreDock() {
        slab(40, 60, -17, 15, .pavers)
        // Ore bins along the north wall, a heap in each.
        b(44, 60, -48, -41, 0, 2.4, .sootbrick)
        b(43.9, 60, -41.1, -40.95, 0, 2.5, .steel, solid: false)
        for (a, c) in [(45, 49), (50, 54), (55, 59)] as [(Float, Float)] {
            b(a, c, -47.5, -41.5, 2.4, 2.65, .cinder, solid: false)
            b(a + 0.6, c - 0.6, -47, -42.2, 2.65, 3.05, .cinder, solid: false)
            b(a + 1.2, c - 1.2, -46.2, -43, 3.05, 3.3, .cinder, solid: false)
        }
        // Buffer stops where the tracks end.
        for z in [-40, -31] as [Float] {
            bufferStop(53, 54, z: z)
        }
        foundryWagon(41.5, 52, z: -31, .box, number: "F 5072")
        // Two big lamps light the line-up.
        for x in [44.5, 55.5] as [Float] {
            streetLamp(x, -15.6, color: float3(1.0, 0.72, 0.46), strength: 3.4, radius: 17)
        }

        // Low sheds at the south end keep the dock from being one long field of view.
        foundryBlock(53, 60, 15, 18.5, h: 3.6, .iron, roof: .steel)
        foundryBlock(40, 45.5, 15, 18.5, h: 3.4, .iron, roof: .steel)
        foundryBlock(46.5, 51.5, -11, -6, h: 3.4, .sootbrick, roof: .roof)
        windowsZ(-11, -6, x: 46.5, side: -1, y0: 1.5, y1: 2.6, every: 2.5, w: 1.8)
        windowsX(46.5, 51.5, z: -6, side: 1, y0: 1.5, y1: 2.6, every: 5, w: 2.6)
        ingots(41.5, 45, -14, -11, h: 1.8)
        ingots(53, 56.5, -10, -7, h: 1.4)
        ingots(44, 47.5, 9.5, 12.5, h: 1.6)
        ingots(53.5, 57, 8, 11, h: 1.8)
        crateStack(42, -1, yaw: 80)
        prop("concrete_road_barrier", 42, 12.4, yaw: 0, scale: 1.3)
        prop("concrete_road_barrier", 42, -19, yaw: 90, scale: 1.3)
        prop("Barrel_01", 58.5, -14, scale: 1.1)
        prop("Barrel_01", 58.8, -13, scale: 1.1)
        prop("barrel_03", 57.8, -13.2, yaw: 40)
        prop("old_tyre", 58.5, 13, scale: 1.2, solid: false)
        prop("metal_trash_can", 52.2, 13.8, yaw: 0)
        prop("wooden_crate_02", 58, 30, yaw: 15, scale: 1.7)
        prop("wooden_crate_02", 57.6, 32.2, yaw: 80, scale: 1.5)
        streetLamp(59.3, -3, strength: 2.0, radius: 13)
        streetLamp(59.3, 22, strength: 2.0, radius: 13)
    }

    // MARK: mill yard (defenders' spawn)

    private func foundryMillYard() {
        slab(-60, -40, -17, 13, .pavers)
        // The boiler house and the alley beside the hall.
        foundryBlock(-60, -50, 18, 48, h: 7.6, .sootbrick, roof: .iron)
        foundryBlock(-50, -43, 36, 48, h: 7, .sootbrick, roof: .iron)
        pilastersAlongZ(18, 36, x: -50, depth: 0.25, every: 5, h: 7.2)
        pilastersAlongX(-60, -50, z: 18, depth: -0.25, every: 4, h: 7.2)
        pilastersAlongX(-62.25, -42, z: -17, depth: 0.25, every: 4.5, h: 6)

        // A tall sand tower: a landmark, and it stops the look down the length of the yard from the rail yard's far end.
        foundryBlock(-44.5, -41.8, 5, 8, h: 9, .sootbrick, roof: .iron)
        b(-44.9, -41.4, 4.6, 8.4, 6.4, 9.4, .iron, solid: false)
        ingots(-46, -42.5, -13.5, -10.5, h: 1.8)
        ingots(-58, -54.5, -13, -10, h: 1.5)
        ingots(-58, -54.5, 11.5, 14.5, h: 1.8)
        ingots(-45.5, -42, 8, 11, h: 1.4)
        prop("covered_car", -56, -5, yaw: 8)
        crateStack(-44, -3, yaw: 80)
        prop("concrete_road_barrier", -47, 16.2, yaw: 0, scale: 1.3)
        prop("Barrel_01", -58.6, 2.5, scale: 1.1)
        prop("barrel_03", -58.5, 1.4, yaw: 20)
        prop("wooden_crate_02", -44.5, 24, yaw: 12, scale: 1.6)
        prop("wooden_crate_02", -44.4, 34.9, yaw: 10, scale: 1.7)
        prop("Barrel_01", -46.2, 35.2, scale: 1.1)
        prop("utility_box_01", -49.75, 26, yaw: 90)
        wallLamp(-59.95, 4.6, 8, normal: float3(1, 0, 0), color: float3(1.0, 0.62, 0.3), strength: 2.4, radius: 13)
        wallLamp(-59.95, 4.6, -8, normal: float3(1, 0, 0), color: float3(1.0, 0.62, 0.3), strength: 2.4, radius: 13)
        wallLamp(-49.95, 3.8, 24, normal: float3(1, 0, 0), color: float3(1.0, 0.62, 0.3), strength: 2.2, radius: 11)
        wallLamp(-40.05, 3.8, 6, normal: float3(-1, 0, 0), color: float3(1.0, 0.62, 0.3), strength: 2.2, radius: 11)
    }

    // MARK: windows, pipework and roofs

    private func foundryDressing() {
        // Windows on the long blocks: y0 and y1 above the plinth, some lit.
        windowsX(24, 40, z: -24, side: -1, y0: 1.7, y1: 3.8, every: 4, lit: [2])
        windowsX(26, 40, z: -6, side: 1, y0: 1.7, y1: 3.8, every: 3.5)
        windowsX(26, 40, z: 6, side: -1, y0: 2.0, y1: 4.2, every: 3.5, lit: [1])
        windowsX(26, 40, z: 18, side: 1, y0: 2.0, y1: 4.2, every: 3.5, lit: [3])
        windowsX(-6, 11, z: 14, side: -1, y0: 2.0, y1: 3.9, every: 4.2, lit: [2])
        windowsX(16, 24, z: 14, side: -1, y0: 2.1, y1: 4.2, every: 4)
        windowsZ(-5, 6, x: 10, side: 1, y0: 1.8, y1: 3.1, every: 5)
        windowsX(2, 10, z: 6, side: 1, y0: 2.4, y1: 3.6, every: 3.6)
        windowsX(-60, -42, z: -17, side: 1, y0: 2.0, y1: 4.8, every: 4.5, lit: [1])
        windowsX(-58, -50, z: 18, side: -1, y0: 2.4, y1: 5.6, every: 4)
        windowsZ(20.5, 36, x: -50, side: 1, y0: 2.4, y1: 5.6, every: 5)
        windowsX(28.5, 60, z: 36, side: -1, y0: 2.0, y1: 4.0, every: 5, lit: [4])
        windowsX(10, 24, z: 30, side: -1, y0: 3.7, y1: 4.9, every: 4.6)

        // Pipes bridging the lanes, well above head height.
        pipeBridgeZ(x: 33, -6, 6, y: 4.6)
        pipeBridgeZ(x: 30, 18, 36, y: 4.5)
        pipeBridgeX(13.5, 19.5, z: -19, y: 3.4)
        pipeBridgeX(11, 16, z: 19, y: 4.4)
        // Coal conveyor over the rail cut, carried on two columns against the walls.
        steelColumn(0.6, -24.6, h: 6.2)
        steelColumn(0.6, -47.4, h: 6.2)
        b(0, 1.2, -47.8, -24.2, 6.2, 6.5, .steel, solid: false)
        b(0, 0.12, -47.8, -24.2, 7.3, 7.45, .steel, solid: false)
        b(1.08, 1.2, -47.8, -24.2, 7.3, 7.46, .steel, solid: false)
        for z in stride(from: Float(-47), through: -25, by: 2.2) {
            b(0, 0.1, z, z + 0.1, 6.5, 7.3, .steel, solid: false)
            b(1.1, 1.2, z, z + 0.1, 6.5, 7.3, .steel, solid: false)
        }
        b(0.1, 1.1, -47.8, -24.2, 6.5, 6.75, .iron, solid: false)

        // Things on the roofs.
        for (x, z, y, w, h) in [(30, -15, 5.1, 1.4, 2.2), (36, -12, 5.1, 0.9, 3.4), (34, 12, 5.7, 1.2, 1.8), (28, 10, 5.7, 0.8, 3.0),
                                (2, 19, 5.1, 1.1, 2.0), (-3, 21, 5.1, 0.7, 2.8), (20, 20, 5.6, 1.0, 1.6), (6, -1, 4.6, 0.9, 1.4),
                                (-52, -30, 6.5, 1.6, 3.0), (-48, -38, 6.5, 1.0, 4.0), (-55, 30, 7.7, 1.4, 2.4), (45, 42, 5.3, 1.3, 2.0),
                                (10, 43, 6.3, 1.6, 2.2), (-27, 2, 6.1, 1.5, 2.4), (-18, -3, 6.1, 0.9, 3.2)] as [(Float, Float, Float, Float, Float)] {
            roofVent(x, z, y: y, w: w, h: h)
        }
    }

    // MARK: the works beyond the walls

    private func foundrySkyline() {
        // Blast furnaces and hot-blast stoves to the north-west, out of the sun's line so their shadows miss the map.
        b(-46, -32, -86, -74, 0, 16, .sootbrick, solid: false)
        b(-44, -34, -84, -76, 16, 30, .sootbrick, solid: false)
        b(-41, -37, -82, -78, 30, 40, .sootbrick, solid: false)
        b(-40.4, -37.6, -81.4, -78.6, 40, 44, .sootbrick, solid: false)
        // The skip bridge climbing to the furnace top: a run of small steps reads as a slope at this distance.
        for i in 0..<34 {
            let t = Float(i) / 34
            let x = -8 - t * 29, y = 2 + t * 28
            b(x - 0.9, x + 0.9, -81, -79, y - 0.5, y + 0.5, .sootbrick, solid: false)
        }
        for x in [-28, -22, -16] as [Float] {
            b(x - 2, x + 2, -84, -80, 0, 26, .sootbrick, solid: false)
            b(x - 2.4, x + 2.4, -83.4, -80.6, 6, 22, .sootbrick, solid: false)
            b(x - 1.4, x + 1.4, -83.4, -80.6, 26, 28, .sootbrick, solid: false)
            b(x - 0.7, x + 0.7, -82.7, -81.3, 28, 29, .sootbrick, solid: false)
        }
        b(-46, -14, -83, -81, 18, 19.5, .iron, solid: false)
        // Sheds right behind the north wall, low enough to leave the sun alone.
        b(-20, 8, -66, -56, 0, 5, .iron, solid: false)
        b(-20.2, 8.2, -66.2, -55.8, 5, 5.3, .steel, solid: false)
        b(14, 40, -72, -60, 0, 6.5, .sootbrick, solid: false)
        b(13.8, 40.2, -72.2, -59.8, 6.5, 6.8, .iron, solid: false)
        // Slim chimneys in the sunset: thin stripes of shadow fall across the map.
        for (x, z, w, h) in [(30, -86, 3.0, 40), (40, -90, 3.2, 44), (50, -84, 2.6, 34), (58, -70, 2.4, 26)] as [(Float, Float, Float, Float)] {
            b(x - w / 2, x + w / 2, z - w / 2, z + w / 2, 0, h, .sootbrick, solid: false)
            b(x - w / 2 - 0.2, x + w / 2 + 0.2, z - w / 2 - 0.2, z + w / 2 + 0.2, h - 1.2, h + 0.2, .concrete, solid: false)
        }
        // A ring of far sheds hides the edge of the ground from the high menu camera.
        var ringX = Float(-100)
        var ringH = Float(9)
        while ringX < 100 {
            let w = Float(14 + Int(abs(ringX)) % 11)
            let x1 = Swift.min(ringX + w, 100)
            b(ringX, x1, -100, -92, 0, ringH, .sootbrick, solid: false)
            b(ringX, x1, 62, 70, 0, ringH + 1.5, .sootbrick, solid: false)
            ringH = 7 + Float(Int(ringX + 100) * 7 % 9)
            ringX = x1
        }
        var ringZ = Float(-92)
        ringH = 11
        while ringZ < 62 {
            let w = Float(13 + Int(abs(ringZ)) % 9)
            let z1 = Swift.min(ringZ + w, 62)
            b(-100, -92, ringZ, z1, 0, ringH, .sootbrick, solid: false)
            b(92, 100, ringZ, z1, 0, ringH + 1.2, .sootbrick, solid: false)
            ringH = 7 + Float(Int(ringZ + 92) * 5 % 8)
            ringZ = z1
        }

        // West and south: cooling towers and stacks above the taller walls.
        b(-90, -74, -6, 10, 0, 18, .sootbrick, solid: false)
        b(-88, -76, -4, 8, 18, 22, .sootbrick, solid: false)
        b(-84, -80.5, 26, 29.5, 0, 34, .sootbrick, solid: false)
        b(10, 26, 58, 66, 0, 16, .sootbrick, solid: false)
        b(-22, -18, 58, 62, 0, 30, .sootbrick, solid: false)
        b(76, 92, 8, 24, 0, 16, .sootbrick, solid: false)
        b(78, 90, 10, 22, 16, 19, .sootbrick, solid: false)
    }

    // MARK: signs

    private func foundryPaint() {
        let green = float4(0.25, 0.70, 0.35, 0.8)
        let amber = float4(0.92, 0.66, 0.14, 0.85)
        let white = float4(0.80, 0.78, 0.72, 0.6)
        // Site letters.
        paint("A", float3(-19, 0.03, 27), normal: float3(0, 1, 0), height: 6, up: float3(0, 0, -1), color: amber)
        paint("A", float3(-20, 6.5, 46.96), normal: float3(0, 0, -1), height: 4.6, color: amber)
        paint("A", float3(-14.5, 5.6, 14.02), normal: float3(0, 0, 1), height: 2.6, color: amber)
        paint("B", float3(-23, 0.05, -28), normal: float3(0, 1, 0), height: 5, up: float3(0, 0, -1), color: green)
        paint("B", float3(-27, 2.0, -29.55), normal: float3(0, 0, 1), height: 1.2, color: green)
        paint("B", float3(-14, 2.5, -20.55), normal: float3(0, 0, 1), height: 1.7, color: green)
        // Way-finding.
        paint("A >", float3(13, 3.0, 14 - 0.02 - 0.25), normal: float3(0, 0, -1), height: 1.3, color: amber)
        paint("< B", float3(4, 3.3, -14 + 0.02 + 0.25), normal: float3(0, 0, 1), height: 1.3, color: green)
        paint("B >", float3(28, 3.2, -24.02), normal: float3(0, 0, -1), height: 1.3, color: green)
        paint("< A", float3(32, 3.5, 18.02 + 0.0), normal: float3(0, 0, 1), height: 1.5, color: amber)
        paint("A >", float3(13.5, 2.3, 30 - 0.02), normal: float3(0, 0, -1), height: 1.1, color: amber)
        paint("B >", float3(-14.02, 2.6, -4), normal: float3(1, 0, 0), height: 1.2, color: green)
        paint("A", float3(-11, 5.7, 12.98), normal: float3(0, 0, -1), height: 2.4, color: amber)
        paint("A >", float3(-22.02, 2.2, -5), normal: float3(-1, 0, 0), height: 0.8, color: amber)
        paint("< B", float3(-22.02, 2.2, -1.5), normal: float3(-1, 0, 0), height: 0.8, color: green)
        paint("B >", float3(-31.98, 2.2, 2.5), normal: float3(1, 0, 0), height: 0.8, color: green)
        paint("< A", float3(-31.98, 2.2, 8), normal: float3(1, 0, 0), height: 0.8, color: amber)
        paint("< B", float3(-40.02, 2.6, -7.5), normal: float3(-1, 0, 0), height: 1.0, color: green)
        paint("A >", float3(-40.02, 2.6, 10), normal: float3(-1, 0, 0), height: 1.0, color: amber)
        // Names.
        paint("FOUNDRY NO. 2", float3(-24, 8.6, 12.98), normal: float3(0, 0, -1), height: 1.4, color: white)
        paint("SERVICE TUNNEL", float3(25.02, 4.0, 27.5), normal: float3(1, 0, 0), height: 0.5, color: white)
        paint("ROLLING MILL", float3(-13.72, 4.8, -3), normal: float3(1, 0, 0), height: 0.7, color: white)
        paint("ENGINE SHED", float3(-41.98, 5.45, -26.5), normal: float3(1, 0, 0), height: 0.8, color: white)
        paint("PUMP 3", float3(6, 3.1, -5.02), normal: float3(0, 0, -1), height: 0.7, color: white)
    }
}

// MARK: - building kit

private enum FoundryWagon { case box, gondola, hopper, buggy, scrap }

private extension GameMap {
    /// A solid block with a plinth, a coping and a roof skin. No two trims share a height, so nothing flickers.
    func foundryBlock(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float, h: Float, _ mat: Mat, roof: Mat) {
        b(x0, x1, z0, z1, 0, h, mat)
        let j = Float(boxes.count % 37) * 0.0023
        b(x0 - 0.05, x1 + 0.05, z0 - 0.05, z1 + 0.05, 0, 0.42 + j, .cinder, solid: false)
        b(x0 - 0.12, x1 + 0.12, z0 - 0.12, z1 + 0.12, h - 0.22, h + 0.06 + j, .steel, solid: false)
        b(x0 + 0.1, x1 - 0.1, z0 + 0.1, z1 - 0.1, h + 0.06 + j, h + 0.09 + j, roof, solid: false)
    }

    func pilastersAlongX(_ x0: Float, _ x1: Float, z: Float, depth: Float, every: Float, h: Float) {
        var x = x0 + every * 0.5
        while x < x1 - 0.5 {
            b(x - 0.3, x + 0.3, min(z, z + depth), max(z, z + depth), 0, h, .sootbrick, solid: false)
            x += every
        }
    }

    func pilastersAlongZ(_ z0: Float, _ z1: Float, x: Float, depth: Float, every: Float, h: Float) {
        var z = z0 + every * 0.5
        while z < z1 - 0.5 {
            b(min(x, x + depth), max(x, x + depth), z - 0.3, z + 0.3, 0, h, .sootbrick, solid: false)
            z += every
        }
    }

    /// A strapped timber case with a crate on top. A prop's light is sampled from just above its centre, so a crate
    /// directly under another crate bakes black; the case underneath is lit per vertex and doesn't care.
    func crateStack(_ x: Float, _ z: Float, y: Float = 0, yaw: Float) {
        b(x - 1.1, x + 1.1, z - 0.55, z + 0.55, y, y + 0.84, .wood)
        for dx in [-0.7, 0.7] as [Float] {
            b(x + dx - 0.04, x + dx + 0.04, z - 0.57, z + 0.57, y, y + 0.86, .steel, solid: false)
        }
        prop("wooden_military_crate", x, z, y: y + 0.84, yaw: yaw, scale: 1.7)
    }

    /// A stack of steel: one collider with strapping drawn round it.
    func ingots(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float, h: Float, _ mat: Mat = .steel) {
        ingotsAt(0, x0, x1, z0, z1, h: h, mat)
    }

    func ingotsAt(_ y: Float, _ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float, h: Float, _ mat: Mat = .steel) {
        b(x0, x1, z0, z1, y, y + h, mat)
        let j = Float(boxes.count % 31) * 0.0017
        var layer = y + 0.4
        while layer < y + h - 0.1 {
            b(x0 - 0.02, x1 + 0.02, z0 - 0.02, z1 + 0.02, layer + j, layer + j + 0.035, .cinder, solid: false)
            layer += 0.42
        }
        let wide = x1 - x0 > z1 - z0
        let (a0, a1) = wide ? (x0, x1) : (z0, z1)
        for f in [0.2, 0.8] as [Float] {
            let c = a0 + (a1 - a0) * f
            if wide {
                b(c - 0.05, c + 0.05, z0 - 0.04, z1 + 0.04, y, y + h + 0.02 + j, .metal, solid: false)
            } else {
                b(x0 - 0.04, x1 + 0.04, c - 0.05, c + 0.05, y, y + h + 0.022 + j, .metal, solid: false)
            }
        }
    }

    func steelColumn(_ x: Float, _ z: Float, h: Float) {
        b(x - 0.3, x + 0.3, z - 0.3, z + 0.3, 0, h, .steel)
        b(x - 0.45, x + 0.45, z - 0.45, z + 0.45, 0, 0.5, .sootbrick, solid: false)
    }

    /// A handrail you can see through. The top rail is solid, so nobody walks off the edge by accident.
    func railingX(_ x0: Float, _ x1: Float, z: Float, y: Float) {
        b(x0, x1, z - 0.04, z + 0.04, y + 0.98, y + 1.04, .steel)
        b(x0, x1, z - 0.025, z + 0.025, y + 0.5, y + 0.54, .steel, solid: false)
        var x = x0
        while x <= x1 + 0.01 {
            b(x - 0.03, x + 0.03, z - 0.03, z + 0.03, y, y + 0.98, .steel, solid: false)
            x += 1.5
        }
    }

    func railingZ(x: Float, _ z0: Float, _ z1: Float, y: Float) {
        b(x - 0.04, x + 0.04, z0, z1, y + 0.98, y + 1.04, .steel)
        b(x - 0.025, x + 0.025, z0, z1, y + 0.5, y + 0.54, .steel, solid: false)
        var z = z0
        while z <= z1 + 0.01 {
            b(x - 0.03, x + 0.03, z - 0.03, z + 0.03, y, y + 0.98, .steel, solid: false)
            z += 1.5
        }
    }

    func pipeX(_ x0: Float, _ x1: Float, z: Float, y: Float, r: Float) {
        b(x0, x1, z - r, z + r, y - r, y + r, .steel, solid: false)
    }

    func pipeZ(x: Float, _ z0: Float, _ z1: Float, y: Float, r: Float) {
        b(x - r, x + r, z0, z1, y - r, y + r, .steel, solid: false)
    }

    func pipeY(_ x: Float, _ z: Float, _ y0: Float, _ y1: Float, r: Float) {
        b(x - r, x + r, z - r, z + r, y0, y1, .steel, solid: false)
    }

    /// A lit fitting on a wall: a bracket and a glass the lamp itself makes glow.
    func wallLamp(_ x: Float, _ y: Float, _ z: Float, normal n: float3, color: float3 = float3(1.0, 0.74, 0.46),
                  strength: Float, radius: Float) {
        let p = float3(x, y, z)
        lamps.append(Lamp(position: p + n * 0.42 - float3(0, 0.12, 0), color: color * strength, radius: radius))
        let t = abs(n.x) > 0.5 ? float3(0, 0, 1) : float3(1, 0, 0)
        func box(_ c: float3, _ half: float3, _ mat: Mat) {
            let mn = c - half, mx = c + half
            b(mn.x, mx.x, mn.z, mx.z, mn.y, mx.y, mat, solid: false)
        }
        let absN = float3(abs(n.x), 0, abs(n.z))
        box(p + n * 0.12, t * 0.08 + float3(0, 0.08, 0) + absN * 0.12, .metal)
        box(p + n * 0.28, t * 0.24 + float3(0, 0.05, 0) + absN * 0.1, .metal)
        box(p + n * 0.28 - float3(0, 0.09, 0), t * 0.2 + float3(0, 0.04, 0) + absN * 0.07, .sandstone)
    }

    /// Tall factory windows on a wall that faces along z. `side` +1 faces +z. Steel panes pick up the evening sky;
    /// the ones listed in `lit` glow as if someone is still at work inside.
    func windowsX(_ x0: Float, _ x1: Float, z: Float, side: Float, y0: Float, y1: Float, every: Float, w: Float = 1.8, lit: [Int] = []) {
        var i = 0
        var x = x0 + every / 2
        while x + w / 2 <= x1 {
            let frame = side > 0 ? (z, z + 0.05) : (z - 0.05, z)
            let pane = side > 0 ? (z, z + 0.08) : (z - 0.08, z)
            let bar = side > 0 ? (z, z + 0.11) : (z - 0.11, z)
            b(x - w / 2 - 0.1, x + w / 2 + 0.1, frame.0, frame.1, y0 - 0.14, y1 + 0.1, .sootbrick, solid: false)
            b(x - w / 2, x + w / 2, pane.0, pane.1, y0, y1, lit.contains(i) ? .sandstone : .steel, solid: false)
            b(x - 0.03, x + 0.03, bar.0, bar.1, y0, y1 - 0.014, .cinder, solid: false)
            b(x - w / 2, x + w / 2, bar.0, bar.1, (y0 + y1) / 2 - 0.03, (y0 + y1) / 2 + 0.03, .cinder, solid: false)
            if lit.contains(i) {
                lamps.append(Lamp(position: float3(x, (y0 + y1) / 2 + 0.25, z + side * 0.3), color: float3(1.0, 0.72, 0.4) * 4, radius: 2.2))
            }
            x += every
            i += 1
        }
    }

    /// The same on a wall that faces along x. `side` +1 faces +x.
    func windowsZ(_ z0: Float, _ z1: Float, x: Float, side: Float, y0: Float, y1: Float, every: Float, w: Float = 1.8, lit: [Int] = []) {
        var i = 0
        var z = z0 + every / 2
        while z + w / 2 <= z1 {
            let frame = side > 0 ? (x, x + 0.05) : (x - 0.05, x)
            let pane = side > 0 ? (x, x + 0.08) : (x - 0.08, x)
            let bar = side > 0 ? (x, x + 0.11) : (x - 0.11, x)
            b(frame.0, frame.1, z - w / 2 - 0.1, z + w / 2 + 0.1, y0 - 0.14, y1 + 0.1, .sootbrick, solid: false)
            b(pane.0, pane.1, z - w / 2, z + w / 2, y0, y1, lit.contains(i) ? .sandstone : .steel, solid: false)
            b(bar.0, bar.1, z - 0.03, z + 0.03, y0, y1 - 0.014, .cinder, solid: false)
            b(bar.0, bar.1, z - w / 2, z + w / 2, (y0 + y1) / 2 - 0.03, (y0 + y1) / 2 + 0.03, .cinder, solid: false)
            if lit.contains(i) {
                lamps.append(Lamp(position: float3(x + side * 0.3, (y0 + y1) / 2 + 0.25, z), color: float3(1.0, 0.72, 0.4) * 4, radius: 2.2))
            }
            z += every
            i += 1
        }
    }

    /// A roof vent or small stack, seen above the walls.
    func roofVent(_ x: Float, _ z: Float, y: Float, w: Float, h: Float, _ mat: Mat = .steel) {
        b(x - w / 2, x + w / 2, z - w / 2, z + w / 2, y, y + h, mat, solid: false)
        b(x - w / 2 - 0.08, x + w / 2 + 0.08, z - w / 2 - 0.08, z + w / 2 + 0.08, y + h, y + h + 0.1, .sootbrick, solid: false)
    }

    /// Two pipes across a lane between walls, with brackets at the ends.
    func pipeBridgeZ(x: Float, _ z0: Float, _ z1: Float, y: Float) {
        pipeZ(x: x, z0, z1, y: y, r: 0.17)
        pipeZ(x: x + 0.55, z0, z1, y: y - 0.08, r: 0.11)
        b(x - 0.3, x + 0.8, z0, z0 + 0.14, y - 0.32, y + 0.22, .steel, solid: false)
        b(x - 0.3, x + 0.8, z1 - 0.14, z1, y - 0.32, y + 0.21, .steel, solid: false)
    }

    func pipeBridgeX(_ x0: Float, _ x1: Float, z: Float, y: Float) {
        pipeX(x0, x1, z: z, y: y, r: 0.17)
        pipeX(x0, x1, z: z + 0.55, y: y - 0.08, r: 0.11)
        b(x0, x0 + 0.14, z - 0.3, z + 0.8, y - 0.32, y + 0.22, .steel, solid: false)
        b(x1 - 0.14, x1, z - 0.3, z + 0.8, y - 0.32, y + 0.21, .steel, solid: false)
    }

    /// A lamp post. Its light sits in the lantern at the top of the model.
    func streetLamp(_ x: Float, _ z: Float, color: float3 = float3(1.0, 0.62, 0.3), strength: Float, radius: Float) {
        prop("street_lamp_01", x, z, solid: false)
        lamps.append(Lamp(position: float3(x, 3.45, z), color: color * strength, radius: radius))
    }

    /// A big corrugated door shut on an east-facing wall.
    func shutter(x: Float, _ z: Float, width: Float, h: Float) {
        b(x, x + 0.08, z - width / 2, z + width / 2, 0, h, .iron, solid: false)
        b(x, x + 0.14, z - width / 2 - 0.2, z - width / 2, 0, h + 0.2, .steel, solid: false)
        b(x, x + 0.14, z + width / 2, z + width / 2 + 0.2, 0, h + 0.2, .steel, solid: false)
        b(x, x + 0.14, z - width / 2 - 0.2, z + width / 2 + 0.2, h, h + 0.21, .steel, solid: false)
    }

    func bufferStop(_ x0: Float, _ x1: Float, z: Float) {
        b(x0, x1, z - 1.5, z + 1.5, 0, 1.3, .steel)
        b(x0 - 0.1, x1 + 0.1, z - 0.95, z - 0.65, 0.75, 1.1, .iron, solid: false)
        b(x0 - 0.1, x1 + 0.1, z + 0.65, z + 0.95, 0.75, 1.12, .iron, solid: false)
    }

    /// Ballast, sleepers and two rails.
    func track(_ x0: Float, _ x1: Float, z: Float) {
        b(x0, x1, z - 1.9, z + 1.9, 0, 0.03, .floor, solid: false)
        var x = x0 + 0.3
        while x < x1 - 0.2 {
            b(x, x + 0.26, z - 1.25, z + 1.25, 0, 0.07, .wood, solid: false)
            x += 0.85
        }
        for dz in [-0.72, 0.72] as [Float] {
            b(x0, x1, z + dz - 0.04, z + dz + 0.04, 0, 0.13, .steel, solid: false)
        }
    }

    /// A freight wagon along x. There is open space under it between the bogies: you can see and shoot legs.
    func foundryWagon(_ x0: Float, _ x1: Float, z: Float, _ kind: FoundryWagon, number: String) {
        let hw: Float = 1.4
        let cx = (x0 + x1) / 2
        if kind == .scrap {
            // A dead wagon heaped with scrap, off its rails in the alley.
            b(x0, x1, z - hw, z + hw, 0, 1.5, .wagon)
            b(x0 + 0.3, x1 - 0.3, z - hw + 0.2, z + hw - 0.2, 1.5, 2.1, .iron)
            b(x0 + 1, x1 - 1.6, z - 0.7, z + 0.7, 2.1, 2.6, .metal, solid: false)
            return
        }
        for xb in (kind == .buggy ? [x0 + 0.3, x1 - 2.7] : [x0 + 1, x1 - 3.4]) as [Float] {
            // A bogie frame on two axles. The wheels stand on the rails.
            b(xb, xb + 2.4, z - 0.95, z + 0.95, 0.42, 0.95, .steel)
            for wx in [xb + 0.15, xb + 1.45] as [Float] {
                b(wx, wx + 0.8, z - 0.78, z - 0.66, 0.13, 0.9, .steel, solid: false)
                b(wx, wx + 0.8, z + 0.66, z + 0.78, 0.13, 0.9, .steel, solid: false)
                b(wx + 0.3, wx + 0.5, z - 0.8, z + 0.8, 0.4, 0.6, .steel, solid: false)
            }
        }
        b(x0, x1, z - hw, z + hw, 0.95, 1.2, .steel)
        // Ribs along both sides and a ladder at one corner.
        let ribTop: Float = kind == .box ? 3.75 : (kind == .gondola ? 2.68 : 2.3)
        if kind == .box || kind == .gondola {
            var rx = x0 + 0.4
            while rx < x1 - 0.2 {
                b(rx - 0.05, rx + 0.05, z - hw - 0.04, z - hw + 0.04, 1.15, ribTop, .steel, solid: false)
                b(rx - 0.05, rx + 0.05, z + hw - 0.04, z + hw + 0.04, 1.15, ribTop, .steel, solid: false)
                rx += 1.7
            }
        }
        b(x0 - 0.5, x0, z - 0.15, z + 0.15, 0.8, 1.05, .metal, solid: false)
        b(x1, x1 + 0.5, z - 0.15, z + 0.15, 0.8, 1.05, .metal, solid: false)
        switch kind {
        case .box:
            b(x0 + 0.03, x1 - 0.03, z - hw + 0.03, z + hw - 0.03, 1.2, 3.8, .wagon)
            b(x0 - 0.1, x1 + 0.1, z - hw - 0.1, z + hw + 0.1, 3.8, 3.95, .steel, solid: false)
            // A sliding door on each side.
            for (a, c) in [(z - hw - 0.02, z - hw + 0.04), (z + hw - 0.04, z + hw + 0.02)] as [(Float, Float)] {
                b(cx - 1.3, cx + 1.3, a, c, 1.25, 3.6, .iron, solid: false)
            }
            b(cx - 3, cx + 3, z - hw - 0.06, z - hw - 0.02, 3.55, 3.62, .metal, solid: false)
            b(cx - 3, cx + 3, z + hw + 0.02, z + hw + 0.06, 3.55, 3.63, .metal, solid: false)
        case .gondola:
            b(x0 + 0.03, x1 - 0.03, z - hw + 0.03, z + hw - 0.03, 1.2, 2.7, .wagon)
            b(x0 + 0.15, x1 - 0.15, z - hw + 0.15, z + hw - 0.15, 2.7, 2.78, .cinder, solid: false)
            b(x0 + 1, x1 - 1, z - 0.9, z + 0.9, 2.78, 3.1, .cinder, solid: false)
            b(x0 + 2.4, x1 - 2.4, z - 0.5, z + 0.5, 3.1, 3.3, .cinder, solid: false)
        case .hopper:
            b(x0 + 0.03, x1 - 0.03, z - hw + 0.03, z + hw - 0.03, 1.2, 3.4, .steel)
            b(x0 - 0.05, x1 + 0.05, z - hw - 0.05, z + hw + 0.05, 3.1, 3.48, .metal, solid: false)
            b(x0 + 0.4, x1 - 0.4, z - hw + 0.4, z + hw - 0.4, 3.48, 3.62, .cinder, solid: false)
        case .buggy:
            b(x0 + 0.3, x1 - 0.3, z - 1.0, z + 1.0, 1.2, 2.3, .steel)
            b(x0 + 0.5, x1 - 0.5, z - 0.8, z + 0.8, 2.3, 2.42, .cinder, solid: false)
        case .scrap:
            break
        }
        if !number.isEmpty {
            let y: Float = kind == .gondola ? 2.0 : (kind == .buggy ? 1.8 : 2.4)
            paint(number, float3(x0 + 2.2, y, z + hw + 0.05), normal: float3(0, 0, 1), height: 0.42, color: float4(0.85, 0.83, 0.76, 0.75))
            paint(number, float3(x1 - 2.2, y, z - hw - 0.05), normal: float3(0, 0, -1), height: 0.42, color: float4(0.85, 0.83, 0.76, 0.75))
        }
    }
}
