import Foundation
import simd

/// Zarichne: an invented Ukrainian village, fought over as territory. It runs west to east along one main street with
/// a lane either side of it: the grain depot where the attackers start, a stretch of farmsteads, the crossroads with
/// its church and shop, the school, and the apartment blocks where the defenders start. Each of the five is an area
/// to take; whoever holds one can come back to life there.
extension GameMap {
    func buildZarichne() {
        playArea = AABB(min: float3(-84, 0, -66), max: float3(84, 0, 66))
        navCeiling = 9
        // Not a line: the street runs through four of them, and the mill and the water tower stand out in the fields
        // either side, so there is always somewhere else to go for.
        areas = [
            CaptureArea(name: "GRAIN DEPOT", box: AABB(min: float3(-80, -1, -10), max: float3(-58, 4, 10)), home: .attackers),
            CaptureArea(name: "FARMSTEADS", box: AABB(min: float3(-47, -1, -6), max: float3(-25, 4, 6)), home: nil),
            CaptureArea(name: "MILL", box: AABB(min: float3(-36, -1, -62), max: float3(-8, 4, -38)), home: nil),
            CaptureArea(name: "CROSSROADS", box: AABB(min: float3(-11, -1, -9), max: float3(11, 4, 9)), home: nil),
            CaptureArea(name: "WATER TOWER", box: AABB(min: float3(8, -1, 38), max: float3(36, 4, 62)), home: nil),
            CaptureArea(name: "SCHOOL", box: AABB(min: float3(25, -1, -7), max: float3(47, 4, 7)), home: nil),
            CaptureArea(name: "APARTMENTS", box: AABB(min: float3(58, -1, -10), max: float3(80, 4, 10)), home: .defenders),
        ]
        attackerBuy = AABB(min: float3(-82, -1, -11), max: float3(-58, 4, 11))
        defenderBuy = AABB(min: float3(58, -1, -11), max: float3(82, 4, 11))
        attackerSpawns = [float3(-74, 0, -4), float3(-72, 0, 0), float3(-74, 0, 4), float3(-70, 0, -2), float3(-70, 0, 2)]
        defenderSpawns = [float3(74, 0, -4), float3(72, 0, 0), float3(74, 0, 4), float3(70, 0, -2), float3(70, 0, 2)]
        attackerFacing = -.pi / 2
        defenderFacing = .pi / 2
        lineUpOrigin = float3(0, 0, 1)
        menuCenter = float3(0, 0, 0)
        menuRadius = 46
        menuHeight = 18

        // Ground: grass, with the tarmac street down the middle and a dirt lane either side.
        b(-96, 96, -78, 78, -1, 0, .lawn)
        slab(-84, 84, -3.6, 3.6, .cinder)
        slab(-84, 84, -23, -17, .ground)
        slab(-84, 84, 17, 23, .ground)
        // Paths between them, a hair lower so that no two surfaces share a height where they cross.
        for x: Float in [-57, -39, -18, 18, 39, 57] { b(x - 2.2, x + 2.2, -23, 23, 0, 0.009, .ground, solid: false) }
        // The edge of the map: a concrete panel fence, as round any depot or estate there.
        b(-86, -84, -68, 68, 0, 5.06, .concrete)
        b(84, 86, -68, 68, 0, 5.06, .concrete)
        b(-86, 86, -68, -66, 0, 5, .concrete)
        b(-86, 86, 66, 68, 0, 5, .concrete)

        // MARK: the grain depot (attackers)
        building(-82, -66, -31, -13, h: 9, .concrete, windows: false)
        building(-82, -66, 13, 31, h: 9, .concrete, windows: false)
        b(-64, -60, -33.5, -29.5, 0, 14, .steel)
        b(-64, -60, -28.5, -24.5, 0, 14, .steel)
        // A loading dock along the south shed, with steps up: somewhere to shoot down the yard from.
        zaDeck(-80, -68, 11, 13, top: 1.4, .concrete)
        zaSteps(x0: -68, x1: -65.6, z0: 11, z1: 13, top: 1.4, count: 4, axis: "x", ascending: false, .concrete)
        b(-64, -60, 26, 30, 0, 12, .steel)
        b(-82, -56, -11, 11, 0, 0.021, .concrete, solid: false)
        zaWall(x: -55.5, gaps: [(-54, -46), (-23, -17), (-4.5, 4.5), (17, 23), (46, 54)])
        b(-52.6, -52, -2.6, 2.6, 0, 2.4, .concrete)
        prop("covered_car", -76, -7, yaw: 80)
        prop("wooden_military_crate", -62, 7, yaw: 15, scale: 1.8)
        prop("wooden_military_crate", -62, 7, y: 0.84, yaw: 40, scale: 1.8)
        prop("wooden_military_crate", -64.4, 8, yaw: 80, scale: 1.8)
        prop("Barrel_01", -60, -8, scale: 1.1)
        prop("Barrel_01", -61, -8.8, scale: 1.1)
        prop("old_tyre", -66, -9, yaw: 30, scale: 1.2, solid: false)
        prop("cement_bag", -68, 9.5, scale: 1.3, solid: false)
        prop("concrete_road_barrier", -59, -1.5, yaw: 90, scale: 1.2)
        prop("concrete_road_barrier", -59, 2.2, yaw: 90, scale: 1.2)

        // MARK: the farmsteads
        zaHouse(-51, -43, 6.5, 13.5, .white)
        // Two houses stand open: a door to the yard and windows on the street.
        zaRoom(-36, -27, 7, 14.5, h: 3.1, .limewash, north: [zaWindow(-33.5), zaWindow(-29.5)], south: [zaDoor(-31.5)], west: [zaWindow(10.8)], east: [zaDoor(10.8)])
        zaRoof(-36, -27, 7, 14.5, y: 3.3)
        zaRoom(-51, -42, -14.5, -7, h: 3.1, .limewash, north: [zaDoor(-46.5)], south: [zaWindow(-48.5), zaWindow(-44.5)], west: [zaDoor(-10.8)], east: [zaWindow(-10.8)])
        zaRoof(-51, -42, -14.5, -7, y: 3.3)
        // The barn: its lower floor is bricked up, and outside steps climb to a hayloft that looks down the street
        // both ways and across the yards.
        zaDeck(-35, -27, -14, -8, top: 2.8, .brick)
        zaSteps(x0: -36.4, x1: -35, z0: -14, z1: -7.2, top: 2.8, count: 10, axis: "z", ascending: false, .wood)
        vantages.append(("hayloft", float3(-30, 2.8, -11)))
        vantages.append(("classroom", float3(39, 2.8, -12.3)))
        vantages.append(("apartment walkway", float3(70, 2.8, 14)))
        zaRoom(-33.6, -27, -14, -8, y0: 2.8, h: 2.5, .wood, north: [zaWindow(-30.3)], south: [zaWindow(-31.8), zaWindow(-28.8)], west: [zaDoor(-11)], east: [zaWindow(-11)])
        zaRoof(-35, -27, -14, -8, y: 5.5)
        zaHouse(-50, -42, 25, 32, .white)
        zaHouse(-34, -26, -32, -25, .white)
        zaShed(-30, -25, 26, 31)
        zaShed(-49, -44, -31, -26)
        // Garden fences, each with a gate.
        zaFence(-53, -24, z: 5, gates: [-47, -39, -31])
        zaFence(-53, -24, z: -5, gates: [-46, -39, -30])
        zaFence(-53, -40.5, z: 16, gates: [-47])
        zaFence(-37.5, -24, z: 16, gates: [-30])
        zaFence(-53, -40.5, z: -16, gates: [-46])
        zaFence(-37.5, -24, z: -16, gates: [-31])
        prop("cl_well", -39, 10, solid: true)
        prop("covered_car", -38, -1.6, yaw: 6)
        prop("wooden_crate_02", -29, 2.4, yaw: 20, scale: 1.6)
        prop("wooden_crate_02", -44.5, 2.6, yaw: 70, scale: 1.6)
        prop("wine_barrel_01", -43, -9.5, scale: 1.2)
        prop("Barrel_01", -27.6, -2.6, scale: 1.1)
        prop("concrete_road_barrier", -33, 1.8, yaw: 0, scale: 1.2)
        prop("concrete_road_barrier", -45, -2, yaw: 0, scale: 1.2)
        prop("metal_trash_can", -26, 4.2)
        prop("old_tyre", -31, -3, yaw: 60, scale: 1.2, solid: false)
        // A kiosk breaks the long view down the street.
        b(-23, -20, -3.6, 0.6, 0, 3, .brick)
        b(-23.2, -19.8, -3.8, 0.8, 3, 3.2, .roof, solid: false)

        // MARK: the crossroads
        // The church on the north side: a nave, a bell tower over its door, a low wall round its yard.
        // The north lane runs straight through its nave, in at one end and out at the other.
        zaRoom(-10, 10, -25, -15.5, h: 7, .white, north: [zaWindow(-5), zaWindow(5)], south: [zaDoor(-6), zaDoor(6)], west: [zaDoor(-20, wide: 2.2)], east: [zaDoor(-20, wide: 2.2)])
        zaRoof(-10, 10, -25, -15.5, y: 7.2)
        for x: Float in [-6, -2, 2, 6] { b(x - 0.9, x + 0.9, -24, -22.6, 0, 0.9, .wood) }
        b(-2.6, 2.6, -15.5, -11.5, 0, 13, .white)
        b(-3, 3, -15.9, -11.1, 13, 13.4, .roof, solid: false)
        b(-1.6, 1.6, -14.5, -12.5, 13.4, 16.5, .roof, solid: false)
        zaFence(-14, -4, z: -10.2, gates: [])
        zaFence(4, 11, z: -10.2, gates: [])
        // The fire-watch tower on the square: three floors up outside stairs, the whole village under it.
        zaTower(16, -13.5, .brick)
        // The shop on the south side, with a covered front.
        // You can go in at the front and shoot from its windows on every side. One door: a way through it only
        // jammed with people going both ways.
        zaRoom(-13, 13, 11.5, 16.4, h: 3.6, .brick, north: [zaWindow(-8.5), zaDoor(0, wide: 2.4), zaWindow(8.5)], south: [zaWindow(9), zaWindow(-6)], west: [zaWindow(14)], east: [zaWindow(14)])
        b(-11.5, -5, 14.6, 15.4, 0, 1.05, .wood)
        b(-13, 13, 9.8, 11.5, 3.3, 3.45, .roof, solid: false)
        for x: Float in [-12.6, -4.2, 4.2, 12.6] { b(x - 0.1, x + 0.1, 9.9, 10.1, 0, 3.3, .iron) }
        // The memorial in the middle of the square, and a bus shelter.
        b(-1.7, 1.7, -7.6, -5.2, 0, 1.1, .concrete)
        b(-0.8, 0.8, -7, -5.8, 1.1, 3.4, .concrete)
        b(13.5, 17.5, -6.2, -6, 0, 2.5, .metal)
        b(13.5, 13.7, -6, -4.4, 0, 2.5, .metal)
        b(17.3, 17.5, -6, -4.4, 0, 2.5, .metal)
        b(13.3, 17.7, -6.4, -4.2, 2.5, 2.62, .roof, solid: false)
        b(-16, 16, -10, 10, 0, 0.021, .pavers, solid: false)
        prop("covered_car", -8.5, 6.6, yaw: 95)
        prop("covered_car", 9.5, -1.8, yaw: 172)
        prop("wooden_military_crate", 6.5, 7.5, yaw: 12, scale: 1.8)
        prop("wooden_military_crate", -6, -3.2, yaw: 70, scale: 1.8)
        prop("concrete_road_barrier", -12, 1.6, yaw: 90, scale: 1.2)
        prop("concrete_road_barrier", 12.2, -1.2, yaw: 90, scale: 1.2)
        prop("metal_trash_can", 15.5, 9.4)
        prop("planter_pot_clay", -3.4, 11.2, scale: 1.4, solid: false)
        prop("planter_pot_clay", 3.4, 11.2, scale: 1.4, solid: false)
        prop("street_lamp_01", -14.5, -4.4, solid: false)
        prop("street_lamp_01", 14.5, 4.4, yaw: 180, solid: false)
        b(20, 23, -0.6, 3.6, 0, 3, .brick)
        b(19.8, 23.2, -0.8, 3.8, 3, 3.2, .roof, solid: false)

        // MARK: the school
        building(27, 49, -33.5, -24.5, h: 8, .brick)
        // Its old wing stands on the street: shut below, with a classroom above reached by outside steps, its
        // windows over the street.
        zaDeck(34, 42, -15, -9.6, top: 2.8, .brick)
        zaSteps(x0: 32.6, x1: 34, z0: -15, z1: -9.6, top: 2.8, count: 9, axis: "z", ascending: false, .concrete)
        zaRoom(35.5, 42, -15, -9.6, y0: 2.8, h: 2.6, .brick, north: [zaWindow(39)], south: [zaWindow(37.4), zaWindow(40.4)], west: [zaDoor(-12.3)], east: [zaWindow(-12.3)])
        zaFence(24, 52, z: -8.6, gates: [30, 38, 46])
        // Garages across the street.
        // One row, wall to wall: gaps between them only trapped people.
        for x: Float in [26, 31.6, 37.2, 42.8] {
            b(x, x + 5.6, 9.5, 15.5, 0, 2.9, .metal)
        }
        b(25.85, 48.55, 9.35, 15.65, 2.9, 3.05, .iron, solid: false)
        zaHouse(28, 37, 25, 32, .limewash)
        zaShed(44, 49, 26, 31)
        prop("covered_car", 36, 1.9, yaw: -4)
        prop("covered_car", 29.5, -4.8, yaw: 84)
        prop("wooden_military_crate", 44, -2.4, yaw: 30, scale: 1.8)
        prop("wooden_military_crate", 44, -2.4, y: 0.84, yaw: 10, scale: 1.8)
        prop("concrete_road_barrier", 41, 3, yaw: 0, scale: 1.2)
        prop("concrete_road_barrier", 27, 2.4, yaw: 0, scale: 1.2)
        prop("Barrel_01", 46.2, 5.4, scale: 1.1)
        prop("barrel_03", 45.2, 6.2, yaw: 40)
        prop("plastic_crate_01", 31.6, 8.4, scale: 1.4)
        prop("old_tyre", 39, 8.6, yaw: 10, scale: 1.2, solid: false)
        prop("metal_trash_can", 51, -9.6)

        // MARK: the apartment blocks (defenders)
        zaWall(x: 55.5, gaps: [(-54, -46), (-23, -17), (-4.5, 4.5), (17, 23), (46, 54)])
        b(52, 52.6, -2.6, 2.6, 0, 2.4, .concrete)
        building(62, 82, -31, -15, h: 15, .concrete)
        building(62, 82, 15, 31, h: 15, .plaster)
        // A first-floor walkway along the south block, with steps up: it covers the yard and the gate.
        zaDeck(64, 78, 13, 15, top: 2.8, .concrete)
        zaSteps(x0: 78, x1: 82, z0: 13, z1: 15, top: 2.8, count: 8, axis: "x", ascending: false, .concrete)
        b(64, 78, 12.9, 13.05, 2.8, 3.75, .iron)
        b(63.9, 64.05, 13.05, 15, 2.8, 3.7, .iron)
        b(57, 82, -11, 11, 0, 0.021, .pavers, solid: false)
        prop("covered_car", 76, 7, yaw: -100)
        prop("covered_car", 68, -8, yaw: 88)
        prop("wooden_military_crate", 62, -7, yaw: 15, scale: 1.8)
        prop("wooden_military_crate", 62, -7, y: 0.84, yaw: 50, scale: 1.8)
        prop("wooden_military_crate", 64.4, 8, yaw: 80, scale: 1.8)
        prop("Barrel_01", 60, 8, scale: 1.1)
        prop("propane_tank", 61, 8.8, scale: 1.2)
        prop("concrete_road_barrier", 59, -1.5, yaw: 90, scale: 1.2)
        prop("concrete_road_barrier", 59, 2.2, yaw: 90, scale: 1.2)
        prop("trashbag", 79, -10, scale: 1.1, solid: false)
        prop("metal_trash_can", 80, -9)
        prop("street_lamp_01", 66, 10.5, yaw: 180, solid: false)

        // MARK: the north field and the mill
        zaTower(-21, -52, .white)
        zaRoom(-35, -27, -46, -39, h: 3.4, .wood, north: [zaWindow(-31)], south: [zaDoor(-31, wide: 2.4)], west: [zaWindow(-42.5)], east: [zaDoor(-42.5)])
        b(-14, -8, -44.2, -43.8, 0, 1.1, .sandstone)
        b(-12, -8.4, -58.2, -57.8, 0, 1.1, .sandstone)
        prop("covered_car", -12, -51, yaw: 20)
        prop("wine_barrel_01", -29, -48.5, scale: 1.2)
        prop("wine_barrel_01", -30.2, -49.3, scale: 1.2)
        prop("wooden_military_crate", -15, -40.5, yaw: 25, scale: 1.8)
        prop("wooden_military_crate", -33, -56, yaw: 60, scale: 1.8)
        // Broken walls and a hut, so the field can be crossed.
        zaWallRun(alongX: true, at: -50, 18, 30, y0: 0, y1: 2.3, .brick, [zaDoor(24, wide: 2.6)])
        zaWallRun(alongX: false, at: 30, -56, -50.15, y0: 0, y1: 2.26, .brick, [])
        zaRoom(42, 49, -57, -50, h: 3, .limewash, north: [zaWindow(45.5)], south: [zaDoor(45.5)], west: [zaWindow(-53.5)], east: [zaWindow(-53.5)])
        zaRoom(-70, -63, -56, -49, h: 3, .limewash, south: [zaDoor(-66.5)], west: [zaWindow(-52.5)], east: [zaWindow(-52.5)])
        zaRoof(42, 49, -57, -50, y: 3.2)
        zaRoof(-70, -63, -56, -49, y: 3.2)
        for (x, z, yaw) in [(-48, -42, 10), (-2, -52, 70), (8, -40, 30), (36, -42, 100), (60, -44, 20), (-60, -40, 50), (66, -58, 0), (0, -62, 40)] as [(Float, Float, Float)] {
            prop("wooden_military_crate", x, z, yaw: yaw, scale: 1.8)
        }
        for (x, z) in [(-44, -58), (10, -56), (34, -60), (52, -46), (-56, -60), (70, -40)] as [(Float, Float)] { prop("concrete_road_barrier", x, z, yaw: x * 7, scale: 1.2) }

        // MARK: the south field and the water tower
        zaTower(21, 52, .concrete)
        zaRoom(27, 35, 40, 47, h: 3.2, .brick, north: [zaDoor(31)], south: [zaWindow(31)], west: [zaDoor(43.5)], east: [zaWindow(43.5)])
        b(8, 14, 43.8, 44.2, 0, 1.1, .sandstone)
        b(8.4, 12, 57.8, 58.2, 0, 1.1, .sandstone)
        prop("covered_car", 12, 51, yaw: 200)
        prop("Barrel_01", 29, 49, scale: 1.1)
        prop("propane_tank", 30, 49.8, scale: 1.2)
        prop("wooden_military_crate", 15, 40.5, yaw: 25, scale: 1.8)
        prop("wooden_military_crate", 33, 56, yaw: 60, scale: 1.8)
        zaWallRun(alongX: true, at: 50, -30, -18, y0: 0, y1: 2.3, .brick, [zaDoor(-24, wide: 2.6)])
        zaWallRun(alongX: false, at: -30, 50.15, 56, y0: 0, y1: 2.26, .brick, [])
        zaRoom(-49, -42, 50, 57, h: 3, .limewash, north: [zaDoor(-45.5)], south: [zaWindow(-45.5)], west: [zaWindow(53.5)], east: [zaWindow(53.5)])
        zaRoom(63, 70, 49, 56, h: 3, .limewash, north: [zaDoor(66.5)], west: [zaWindow(52.5)], east: [zaWindow(52.5)])
        zaRoof(-49, -42, 50, 57, y: 3.2)
        zaRoof(63, 70, 49, 56, y: 3.2)
        for (x, z, yaw) in [(48, 42, 10), (2, 52, 70), (-8, 40, 30), (-36, 42, 100), (-60, 44, 20), (60, 40, 50), (-66, 58, 0), (0, 62, 40)] as [(Float, Float, Float)] {
            prop("wooden_military_crate", x, z, yaw: yaw, scale: 1.8)
        }
        for (x, z) in [(44, 58), (-10, 56), (-34, 60), (-52, 46), (56, 60), (-70, 40)] as [(Float, Float)] { prop("concrete_road_barrier", x, z, yaw: x * 7, scale: 1.2) }
        // Tree lines where the gardens end and the fields begin, and along the far edges.
        for x in stride(from: Float(-78), through: 78, by: 9) {
            prop(Int(x) % 2 == 0 ? "cl_cypress_a" : "cl_cypress_b", x, -63.5, yaw: x * 13, scale: 1.3, solid: false)
            prop(Int(x) % 2 == 0 ? "cl_cypress_b" : "cl_cypress_a", x + 4, 63.5, yaw: x * 19, scale: 1.3, solid: false)
        }
        for x in stride(from: Float(-50), through: 50, by: 14) where abs(x) > 9 {
            prop("cl_olive_a", x, -35.5, yaw: x * 11, scale: 1.3, solid: false)
            prop("cl_olive_b", x + 6, 35.5, yaw: x * 29, scale: 1.3, solid: false)
        }

        // MARK: the lanes: cover along them, so the flanks are worth taking
        for (x, z, yaw) in [(-45, 20, 10), (-22, -20, 80), (-8, 20, 30), (18, -20, 100), (38, 20.5, 60), (52, -20, 20)] as [(Float, Float, Float)] {
            prop("wooden_crate_02", x, z, yaw: yaw, scale: 1.6)
        }
        for (x, z) in [(-33, -20.6), (-14, 21), (10, -21), (24, 20), (46, -19.6), (-50, -19.5)] as [(Float, Float)] {
            prop("Barrel_01", x, z, scale: 1.1)
        }
        prop("covered_car", -20, 19, yaw: 4)
        prop("covered_car", 21, -19.4, yaw: 176)
        prop("concrete_road_barrier", -2, -19, yaw: 90, scale: 1.2)
        prop("concrete_road_barrier", 3, 19, yaw: 90, scale: 1.2)
        // Poplars along the street and down the lanes; orchards behind the houses.
        for x in stride(from: Float(-50), through: 50, by: 12.5) where abs(x) > 16 {
            prop("cl_cypress_a", x, 15.9 + (x > 0 ? 8.2 : 0), yaw: x * 31, scale: 1.25, solid: false)
            prop("cl_cypress_b", x + 5, -24.6, yaw: x * 17, scale: 1.1, solid: false)
        }
        for (x, z) in [(-44, 29), (-38, 27), (-41, -29), (-21, 28), (-17, 30), (16, 28), (20, -29), (40, 29), (53, 29), (-56, 28), (-58, -29), (55, -29), (17, -27)] as [(Float, Float)] {
            prop(Int(x) % 2 == 0 ? "cl_olive_a" : "cl_olive_b", x, z, yaw: x * 23, scale: 1.2, solid: false)
        }

        // Each area's name on the road in it, in its own colour on the radar's side of things.
        let white = float4(0.85, 0.85, 0.8, 0.75)
        for (i, a) in areas.enumerated() {
            let c = a.box.center
            paint("\(i + 1)", float3(c.x, 0.03, c.z), normal: float3(0, 1, 0), height: 4.5, up: float3(0, 0, -1), color: white)
        }
        paint("ЗАРІЧНЕ", float3(0, 3.0, 11.48), normal: float3(0, 0, -1), height: 0.8, color: white)
        paint("ШКОЛА", float3(38, 6.4, -24.48), normal: float3(0, 0, 1), height: 1.0, color: white)
    }

    /// A single-storey village house under a hipped roof.
    func zaHouse(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float, _ mat: Mat) {
        b(x0, x1, z0, z1, 0, 3.1, mat)
        b(x0 - 0.05, x1 + 0.05, z0 - 0.05, z1 + 0.05, 0, 0.5, .concrete, solid: false)
        zaRoof(x0, x1, z0, z1, y: 3.1)
        // A door and a window on each long side, as painted frames.
        let cx = (x0 + x1) / 2
        for (z, d) in [(z0, Float(-0.06)), (z1, Float(0.06))] {
            b(cx - 2.6, cx - 1.4, Swift.min(z, z + d), Swift.max(z, z + d), 1.1, 2.2, .wood, solid: false)
            b(cx + 1.2, cx + 2.1, Swift.min(z, z + d), Swift.max(z, z + d), 0, 2.1, .wood, solid: false)
        }
    }

    /// A hipped clay roof over a footprint, from the nearest of the generated proportions.
    func zaRoof(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float, y: Float, eave: Float = 0.38) {
        let dx = x1 - x0 + 2 * eave, dz = z1 - z0 + 2 * eave
        let w = Swift.min(dx, dz), l = Swift.max(dx, dz)
        let choices: [Int] = [100, 125, 150, 175, 200, 225, 250, 275, 300, 350, 400]
        let best = choices.min { abs(Float($0) / 100 - l / w) < abs(Float($1) / 100 - l / w) }!
        let r = Float(best) / 100
        let s = (w / 10 + l / (10 * r)) * 0.5
        prop("cl_hip_\(best)", (x0 + x1) * 0.5, (z0 + z1) * 0.5, y: y, yaw: dx >= dz ? 0 : 90, scale: s, solid: false)
    }

    /// An opening in a wall: where its middle is along the wall, how wide, and from what height to what.
    typealias ZaOpening = (at: Float, wide: Float, sill: Float, head: Float)
    func zaDoor(_ at: Float, wide: Float = 1.8) -> ZaOpening { (at, wide, 0, 2.2) }
    func zaWindow(_ at: Float, wide: Float = 1.6) -> ZaOpening { (at, wide, 1.0, 2.1) }

    /// A wall from `a` to `c` along x (at the given z) or along z (at the given x), with openings left in it.
    func zaWallRun(alongX: Bool, at: Float, _ a: Float, _ c: Float, y0: Float, y1: Float, _ mat: Mat, _ openings: [ZaOpening]) {
        let t: Float = 0.15
        func piece(_ u0: Float, _ u1: Float, _ v0: Float, _ v1: Float) {
            guard u1 - u0 > 0.02, v1 - v0 > 0.02 else { return }
            if alongX { b(u0, u1, at - t, at + t, v0, v1, mat) } else { b(at - t, at + t, u0, u1, v0, v1, mat) }
        }
        var from = a
        for o in openings.sorted(by: { $0.at < $1.at }) {
            let lo = o.at - o.wide / 2, hi = o.at + o.wide / 2
            piece(from, lo, y0, y1)
            piece(lo, hi, y0, y0 + o.sill)
            piece(lo, hi, y0 + o.head, y1)
            from = hi
        }
        piece(from, c, y0, y1)
    }

    /// A room you can go into: four walls with doors and windows, a floor and a ceiling, and a lamp. `y0` is its
    /// floor, for one built on a deck.
    func zaRoom(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float, y0: Float = 0, h: Float, _ mat: Mat,
                north: [ZaOpening] = [], south: [ZaOpening] = [], west: [ZaOpening] = [], east: [ZaOpening] = []) {
        zaWallRun(alongX: true, at: z0 + 0.15, x0, x1, y0: y0, y1: y0 + h, mat, north)
        zaWallRun(alongX: true, at: z1 - 0.15, x0, x1, y0: y0, y1: y0 + h, mat, south)
        zaWallRun(alongX: false, at: x0 + 0.15, z0 + 0.3, z1 - 0.3, y0: y0, y1: y0 + h, mat, west)
        zaWallRun(alongX: false, at: x1 - 0.15, z0 + 0.3, z1 - 0.3, y0: y0, y1: y0 + h, mat, east)
        b(x0, x1, z0, z1, y0 + h, y0 + h + 0.2, .roof)
        b(x0 + 0.3, x1 - 0.3, z0 + 0.3, z1 - 0.3, y0, y0 + 0.027, .floor, solid: false)
        lamps.append(Lamp(position: float3((x0 + x1) / 2, y0 + lift + h - 0.5, (z0 + z1) / 2), color: float3(1.0, 0.86, 0.66) * 1.6, radius: Swift.max(x1 - x0, z1 - z0) * 0.8))
    }

    /// A raised floor, solid underneath. Built in layers, which is how the navigation climbs anything over two metres.
    func zaDeck(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float, top: Float, _ mat: Mat) {
        var y: Float = 0
        while y < top - 0.001 {
            let next = Swift.min(y + 1.4, top)
            b(x0, x1, z0, z1, y, next, mat)
            y = next
        }
    }

    /// Steps up to `top`, each tread layered like a deck.
    func zaSteps(x0: Float, x1: Float, z0: Float, z1: Float, from: Float = 0, top: Float, count: Int, axis: Character, ascending: Bool, _ mat: Mat) {
        for i in 0..<count {
            let h = from + (top - from) * Float(i + 1) / Float(count + 1)
            let f0 = Float(i) / Float(count), f1 = Float(i + 1) / Float(count)
            if axis == "x" {
                let span = x1 - x0
                let (a0, a1) = ascending ? (x0 + span * f0, x0 + span * f1) : (x1 - span * f1, x1 - span * f0)
                zaDeck(a0, a1, z0, z1, top: h, mat)
            } else {
                let span = z1 - z0
                let (a0, a1) = ascending ? (z0 + span * f0, z0 + span * f1) : (z1 - span * f1, z1 - span * f0)
                zaDeck(x0, x1, a0, a1, top: h, mat)
            }
        }
    }

    /// A tower with three floors to shoot from, nine metres square. Stairs wind round a solid core inside its outer
    /// wall: in at the south-west corner, up the south side to a balcony on the south-east corner, up the east side to
    /// one on the north-east, and up the north side to a roofed platform along the west. Each looks a different way.
    func zaTower(_ cx: Float, _ cz: Float, _ mat: Mat, steps: Mat = .concrete) {
        let l: Float = 2.6
        vantages.append(("tower first floor", float3(cx + 3.2, lift + l, cz + 3.2)))
        vantages.append(("tower second floor", float3(cx + 3.2, lift + 2 * l, cz - 3.2)))
        vantages.append(("tower top", float3(cx - 3.2, lift + 3 * l, cz - 1)))
        b(cx - 2, cx + 2, cz - 2, cz + 2, 0, 3 * l + 2.6, mat)
        zaSteps(x0: cx - 2, x1: cx + 2, z0: cz + 2, z1: cz + 4.5, top: l, count: 8, axis: "x", ascending: true, steps)
        zaDeck(cx + 2, cx + 4.5, cz + 2, cz + 4.5, top: l, steps)
        zaSteps(x0: cx + 2, x1: cx + 4.5, z0: cz - 2, z1: cz + 2, from: l, top: 2 * l, count: 8, axis: "z", ascending: false, steps)
        zaDeck(cx + 2, cx + 4.5, cz - 4.5, cz - 2, top: 2 * l, steps)
        zaSteps(x0: cx - 2, x1: cx + 2, z0: cz - 4.5, z1: cz - 2, from: 2 * l, top: 3 * l, count: 8, axis: "x", ascending: false, steps)
        zaDeck(cx - 4.5, cx - 2, cz - 4.5, cz + 2, top: 3 * l, steps)
        // The outer wall, a metre higher than the floor beside it all the way up.
        let t: Float = 0.2
        b(cx - 2, cx + 4.5 + t, cz + 4.5, cz + 4.5 + t, 0, l + 1, mat)
        b(cx + 4.5, cx + 4.5 + t, cz + 2, cz + 4.5, 0, l + 1.02, mat)
        b(cx + 4.5, cx + 4.5 + t, cz - 4.5 - t, cz + 2, 0, 2 * l + 1, mat)
        b(cx + 2, cx + 4.5, cz - 4.5 - t, cz - 4.5, 0, 2 * l + 1.02, mat)
        b(cx - 4.5 - t, cx + 2, cz - 4.5 - t, cz - 4.5, 0, 3 * l + 1, mat)
        b(cx - 4.5 - t, cx - 4.5, cz - 4.5, cz + 2 + t, 0, 3 * l + 1.02, mat)
        b(cx - 4.5, cx - 2, cz + 2, cz + 2 + t, 0.0 + 2.3, 3 * l + 1, mat)
        // A roof over the top floor, on the core and two posts.
        for z in [cz - 4.4, cz + 2.05] { b(cx - 4.45, cx - 4.3, z, z + 0.15, 3 * l + 1.02, 3 * l + 2.5, .iron) }
        b(cx - 4.9, cx - 1.8, cz - 4.9, cz + 2.4, 3 * l + 2.5, 3 * l + 2.7, .roof)
    }

    func zaShed(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float) {
        b(x0, x1, z0, z1, 0, 2.4, .wood)
        b(x0 - 0.2, x1 + 0.2, z0 - 0.2, z1 + 0.2, 2.4, 2.55, .iron, solid: false)
    }

    /// A plank fence along x at `z`, open for 2.4 m at each gate.
    func zaFence(_ x0: Float, _ x1: Float, z: Float, gates: [Float]) {
        var from = x0
        for g in gates.sorted() + [x1 + 1.2] {
            let to = Swift.min(g - 1.2, x1)
            if to - from > 0.3 { b(from, to, z - 0.07, z + 0.07, 0, 1.5, .wood) }
            from = g + 1.2
        }
    }

    /// A concrete panel wall along z at `x`, from one side of the map to the other, open at the gaps.
    func zaWall(x: Float, gaps: [(Float, Float)]) {
        var from: Float = -66
        for (a, c) in gaps + [(66, 66)] {
            if a - from > 0.3 { b(x - 0.25, x + 0.25, from, a, 0, 3.2, .concrete) }
            from = c
        }
    }
}
