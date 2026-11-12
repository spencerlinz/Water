import Foundation
import simd

/// Saltline: an original dockside compound. Attackers start in the south yard, defenders in the north yard.
/// Three lanes run north; a cross street links them. Site A is an open courtyard to the east and site B a roofed
/// warehouse to the west.
extension GameMap {
    // MARK: layout

    func buildSaltline() {
        siteA = AABB(min: float3(25, -1, -27), max: float3(46, 4, -11))
        siteB = AABB(min: float3(-37, -1, -27), max: float3(-20, 4, -10))
        attackerBuy = AABB(min: float3(-22, -1, 30), max: float3(22, 4, 44))
        defenderBuy = AABB(min: float3(-22, -1, -44), max: float3(22, 4, -30))
        attackerSpawns = [float3(-8, 0, 39), float3(-4, 0, 41), float3(0, 0, 38), float3(4, 0, 41), float3(8, 0, 39)]
        defenderSpawns = [float3(-8, 0, -40), float3(-4, 0, -38), float3(0, 0, -41), float3(4, 0, -38), float3(8, 0, -40)]
        holdA = [
            HoldSpot(position: float3(40, 1.2, -20), look: float3(34, 1.5, -7)),
            HoldSpot(position: float3(30, 0, -25), look: float3(34, 1.5, -8)),
            HoldSpot(position: float3(27, 0, -18), look: float3(12, 1.5, -14)),
            HoldSpot(position: float3(44, 0, -12), look: float3(30, 1.5, -14)),
        ]
        holdB = [
            HoldSpot(position: float3(-42, 1.5, -24), look: float3(-35, 1.5, -8)),
            HoldSpot(position: float3(-22, 0, -24), look: float3(-16, 1.5, -14)),
            HoldSpot(position: float3(-30, 0, -11), look: float3(-27, 1.5, -28)),
            HoldSpot(position: float3(-24, 0, -11), look: float3(-36, 1.5, -8)),
        ]
        // Index 0 west, 1 mid, 2 east.
        lanes = [
            [float3(-35, 0, 20), float3(-35, 0, 0)],
            [float3(0, 0, 20), float3(0, 0, -2)],
            [float3(33, 0, 18), float3(33, 0, 2)],
        ]
        preferredLane = [2, 0]
        lineUpOrigin = float3(0, 0, 22)
        menuCenter = float3(-2, 0, -6)

        // Ground and perimeter
        b(-60, 60, -56, 56, -1, 0, .ground)
        b(-54, -50, -44, 44, 0, 11, .sandstone)
        b(50, 54, -44, 44, 0, 11, .sandstone)
        b(-54, 54, -48, -44, 0, 11, .sandstone)
        b(-54, 54, 44, 48, 0, 11, .sandstone)

        // Southern blocks separating the three lanes
        building(-50, -42, -8, 30, h: 8, .plaster)
        building(-28, -8, 8, 30, h: 8, .white)
        building(8, 24, 8, 30, h: 7, .plaster)
        building(42, 50, -6, 30, h: 9, .brick)

        // Blocks flanking the north half of mid, each pierced by a covered passage
        building(8, 20, -28, -16, h: 7, .brick, windows: false)
        building(8, 20, -12, -6, h: 7, .brick, windows: false)
        b(8, 20, -16, -12, 3.2, 7, .brick)
        building(-18, -8, -28, -16, h: 7, .white, windows: false)
        building(-18, -8, -12, -6, h: 7, .white, windows: false)
        b(-18, -8, -16, -12, 3.2, 7, .white)
        slab(8, 20, -16, -12, .floor)
        slab(-18, -8, -16, -12, .floor)

        // Warehouse (site B)
        let wh: Float = 6.5
        b(-46, -38, -8.5, -8, 0, wh, .concrete)
        b(-33, -18, -8.5, -8, 0, wh, .concrete)
        b(-38, -33, -8.5, -8, 3.1, wh, .concrete)
        b(-46, -30, -28.5, -28, 0, wh, .concrete)
        b(-25, -18.5, -28.5, -28, 0, wh, .concrete)
        b(-30, -25, -28.5, -28, 3.1, wh, .concrete)
        b(-46.5, -46, -28.5, -8, 0, wh, .concrete)
        b(-50, -46.5, -28.5, -8, 0, wh + 1, .plaster)
        b(-18.5, -18, -28.5, -16, 0, wh, .concrete)
        b(-18.5, -18, -12, -8.5, 0, wh, .concrete)
        b(-18.5, -18, -16, -12, 3.2, wh, .concrete)
        b(-46.5, -18, -28.5, -8, wh, wh + 0.4, .iron)
        slab(-46, -18, -28, -8, .floor)
        // Raised loading dock with steps, and two structural pillars
        b(-46, -37, -28, -21, 0, 1.5, .concrete)
        stairs(x0: -37, x1: -34.2, z0: -27.5, z1: -23.5, top: 1.5, count: 4, axis: "x", ascending: false, .concrete)
        b(-31, -30.2, -22, -21.2, 0, wh, .brick)
        b(-25, -24.2, -16, -15.2, 0, wh, .brick)
        lamps.append(Lamp(position: float3(-35, 5.6, -14), color: float3(1.0, 0.82, 0.58) * 2.6, radius: 14))
        lamps.append(Lamp(position: float3(-25, 5.6, -22), color: float3(1.0, 0.82, 0.58) * 2.6, radius: 14))
        lamps.append(Lamp(position: float3(-41, 5.6, -24), color: float3(1.0, 0.82, 0.58) * 2.0, radius: 12))
        lamps.append(Lamp(position: float3(14, 2.9, -14), color: float3(1.0, 0.85, 0.65) * 1.8, radius: 9))
        lamps.append(Lamp(position: float3(-13, 2.9, -14), color: float3(1.0, 0.85, 0.65) * 1.8, radius: 9))

        // Lamp housings
        for l in lamps {
            let p = l.position
            b(p.x - 0.5, p.x + 0.5, p.z - 0.12, p.z + 0.12, p.y + 0.02, p.y + 0.14, .metal, solid: false)
        }

        // Courtyard (site A)
        b(20, 30, -10, -6, 0, 5, .sandstone)
        b(38, 50, -10, -6, 0, 5, .sandstone)
        b(28, 50, -29, -28, 0, 5, .sandstone)
        building(46, 50, -28, -10, h: 8, .brick)
        b(32, 44, -24, -16, 0, 1.2, .concrete)
        stairs(x0: 29.4, x1: 32, z0: -22, z1: -18, top: 1.2, count: 3, axis: "x", ascending: true, .concrete)
        stairs(x0: 36, x1: 40, z0: -16, z1: -13.6, top: 1.2, count: 3, axis: "z", ascending: false, .concrete)
        slab(20, 46, -28, -10, .pavers)

        // Northern yard
        building(-50, -36, -44, -28.5, h: 8, .plaster)
        building(38, 50, -44, -29, h: 8, .brick)
        b(-8, -3, -29, -28, 0, 4, .sandstone)
        b(3, 8, -29, -28, 0, 4, .sandstone)
        slab(-36, 38, -44, -29, .pavers)

        // Mid and the cross street
        slab(-8, 8, -28, -6, .pavers)
        slab(-8, 8, 8, 30, .pavers)
        slab(-42, 24, -6, 8, .pavers)
        b(-8, -3, 17, 18, 0, 3.4, .sandstone)
        b(3, 8, 17, 18, 0, 3.4, .sandstone)
        // A kiosk at the crossroads breaks the long north-south sightline down mid.
        b(-3, 3, -2, 3, 0, 3.6, .brick)
        b(-3.25, 3.25, -2.25, 3.25, 3.6, 3.95, .concrete)
        b(-3.08, 3.08, -2.08, 3.08, 0, 0.5, .concrete, solid: false)
        b(-28, -24, -2, -1.2, 0, 1.3, .sandstone)
        b(14, 18, 2, 2.8, 0, 1.3, .sandstone)

        // Southern yard
        slab(-42, 42, 30, 44, .pavers)

        addProps()
        addPaint()
    }

    func addProps() {
        // South yard
        prop("covered_car", -16, 36, yaw: 90)
        prop("wooden_military_crate", 16, 34, yaw: 20, scale: 1.8)
        prop("wooden_military_crate", 16.5, 36.2, yaw: 70, scale: 1.8)
        prop("Barrel_01", 19.5, 33, scale: 1.1)
        prop("Barrel_01", 20.6, 33.8, scale: 1.1)
        prop("old_tyre", -11, 33.5, yaw: 40, scale: 1.2, solid: false)
        prop("utility_box_01", -26, 30.7, yaw: 0)
        prop("concrete_road_barrier", -33, 31, yaw: 0, scale: 1.2)
        prop("concrete_road_barrier", 30, 31, yaw: 0, scale: 1.2)
        prop("trashbag", 25, 30.7, scale: 1.1, solid: false)
        prop("trashbag", 26, 30.5, yaw: 90, scale: 1.0, solid: false)

        // West lane
        prop("wooden_crate_02", -38, 22, yaw: 10, scale: 1.6)
        prop("wooden_crate_02", -38.4, 19.6, yaw: 95, scale: 1.6)
        prop("Barrel_01", -30, 15, scale: 1.1)
        prop("barrel_03", -29, 13.8, yaw: 40)
        prop("cement_bag", -30, 25, scale: 1.3, solid: false)
        prop("metal_trash_can", -41, 10, solid: true)
        prop("concrete_road_barrier", -36, 3, yaw: 0, scale: 1.2)

        // Mid lane
        prop("wooden_military_crate", -5, 25, yaw: 90, scale: 1.8)
        prop("wooden_military_crate", -5, 25, y: 0.84, yaw: 80, scale: 1.8)
        prop("Barrel_01", 6, 22, scale: 1.1)
        prop("propane_tank", 6.9, 20.8, scale: 1.2)
        prop("covered_car", 5.5, 11.5, yaw: 8)
        prop("wooden_crate_02", -6, 11, yaw: 15, scale: 1.6)

        // Cross street
        prop("concrete_road_barrier", -14, 5, yaw: 90, scale: 1.2)
        prop("metal_trash_can", -20, 7, solid: true)
        prop("wooden_military_crate", 20, -3, yaw: 30, scale: 1.8)
        prop("exterior_aircon_unit", 7.83, 13.5, y: 2.2, yaw: -90, solid: false)
        prop("metal_jerrycan_green", 21.5, -1.6, yaw: 40, scale: 1.2)

        // North mid
        prop("wooden_military_crate", 5, -22, yaw: 90, scale: 1.8)
        prop("Barrel_01", -6, -20, scale: 1.1)
        prop("barrel_03", -5, -21.2, yaw: 80)
        prop("wooden_crate_02", -6, -9, yaw: 90, scale: 1.6)

        // East lane
        prop("concrete_road_barrier", 30, 22, yaw: 90, scale: 1.2)
        prop("concrete_road_barrier", 37, 12, yaw: 0, scale: 1.2)
        prop("covered_car", 27, 8, yaw: 3)
        prop("wooden_military_crate", 39.5, 25, yaw: 10, scale: 1.8)
        prop("Barrel_01", 40.5, 2, scale: 1.1)
        prop("Barrel_01", 39.6, 3, scale: 1.1)

        // Site A
        prop("wooden_military_crate", 28, -14, yaw: 12, scale: 1.8)
        prop("wooden_military_crate", 28, -14, y: 0.84, yaw: 0, scale: 1.8)
        prop("wooden_crate_02", 37, -20, y: 1.2, yaw: 90, scale: 1.6)
        prop("wooden_crate_02", 41, -18, y: 1.2, yaw: 0, scale: 1.6)
        prop("concrete_road_barrier", 25, -22, yaw: 90, scale: 1.2)
        prop("propane_tank", 45, -26, scale: 1.3)
        prop("propane_tank", 44.2, -26.5, scale: 1.3)
        prop("Barrel_01", 44.5, -13, scale: 1.1)

        // Site B
        prop("wooden_military_crate", -28, -14, yaw: 90, scale: 1.8)
        prop("wooden_military_crate", -28, -14, y: 0.84, yaw: 90, scale: 1.8)
        prop("wooden_crate_02", -33, -18, yaw: 25, scale: 1.6)
        prop("wooden_crate_02", -22, -19, yaw: 0, scale: 1.6)
        prop("plastic_crate_01", -44, -10, scale: 1.4)
        prop("plastic_crate_01", -43, -10.3, yaw: 20, scale: 1.4)
        prop("cardboard_box_01", -42, -9.6, scale: 1.3, solid: false)
        prop("metal_jerrycan_green", -19.4, -26.6, yaw: 90, scale: 1.2)
        prop("Barrel_01", -44, -22.4, y: 1.5, scale: 1.1)

        // North yard
        prop("covered_car", 14, -38, yaw: 100)
        prop("wooden_military_crate", -18, -36, yaw: 15, scale: 1.8)
        prop("concrete_road_barrier", -2, -33, yaw: 0, scale: 1.2)
        prop("Barrel_01", 24, -34, scale: 1.1)
        prop("Barrel_01", 25, -33, scale: 1.1)
    }

    func addPaint() {
        let green = float4(0.20, 0.62, 0.30, 0.8)
        let amber = float4(0.85, 0.62, 0.12, 0.8)
        // Site letters on the floor and walls
        paint("A", float3(37, 1.215, -20), normal: float3(0, 1, 0), height: 6, up: float3(0, 0, -1), color: amber)
        paint("A", float3(38, 3, -27.98), normal: float3(0, 0, 1), height: 3.4, color: amber)
        paint("B", float3(-29, 0.03, -19), normal: float3(0, 1, 0), height: 6, up: float3(0, 0, -1), color: green)
        paint("B", float3(-21, 3, -27.98), normal: float3(0, 0, 1), height: 3.4, color: green)
        // Way-finding at the crossroads
        paint("< A", float3(16, 3.1, 7.98), normal: float3(0, 0, -1), height: 1.6, color: amber)
        paint("B >", float3(-16, 3.1, 7.98), normal: float3(0, 0, -1), height: 1.6, color: green)
        paint("< A", float3(7.98, 3, 24), normal: float3(-1, 0, 0), height: 1.2, color: amber)
        paint("B >", float3(-7.98, 3, 24), normal: float3(1, 0, 0), height: 1.2, color: green)
        paint("< B", float3(-28.02, 3, 16), normal: float3(-1, 0, 0), height: 1.4, color: green)
        paint("A >", float3(24.02, 3, 16), normal: float3(1, 0, 0), height: 1.4, color: amber)
        paint("< A", float3(7.98, 2.2, -8.5), normal: float3(-1, 0, 0), height: 1.1, color: amber)
        paint("B >", float3(-7.98, 2.2, -8.5), normal: float3(1, 0, 0), height: 1.1, color: green)
    }
}
