import Foundation
import simd

/// Timberfall: an invented forest valley, fought over as territory. It is twice the ground of Zarichne and none of it
/// is level. A dry creek winds through the middle from west to east; a lookout hill with a fire tower stands north of
/// it, a ridge with two cabins south-west and a knoll with the ranger station south-east. The attackers start at the
/// lodge in the west, the defenders at the farm in the east, and dirt tracks through the trees join the seven areas.
/// Everything built stands on a level pad left in the hills; rock steps and the valley's rim are too steep to climb.
extension GameMap {
    func buildTimberfall() {
        playArea = AABB(min: float3(-125, 0, -88), max: float3(125, 0, 88))
        navCeiling = 9
        environment.sunDirection = normalize(float3(0.52, 0.64, -0.56))
        environment.sunColor = float3(1.0, 0.94, 0.80) * 3.5
        environment.fogColor = float3(0.66, 0.72, 0.70)
        environment.fogDensity = 0.0044
        environment.ambient = 1.05

        let land = TimberLand()
        let hills = Terrain(area: AABB(min: float3(-TimberLand.edgeX, 0, -TimberLand.edgeZ), max: float3(TimberLand.edgeX, 0, TimberLand.edgeZ)), cell: 1) { land.height($0, $1) }
        terrain = hills
        // Earth and leaves where it can be walked, bare rock where it is too steep to.
        groundCover = { x, z in hills.normal(x, z).y < 0.72 ? .floor : .forest }

        func area(_ name: String, _ pad: String, grow: Float = 1.5, home: Team? = nil) -> CaptureArea {
            let p = land.pad(pad)
            return CaptureArea(name: name, box: AABB(min: float3(p.x0 - grow, -1, p.z0 - grow), max: float3(p.x1 + grow, p.height + 4, p.z1 + grow)), home: home)
        }
        // Not a line: the sawmill is the attackers' near one and the ranger station the defenders', and the ridge,
        // the ford and the tower lie between, north and south of the creek.
        areas = [
            area("LODGE", "lodge", grow: 1, home: .attackers),
            area("SAWMILL", "sawmill"),
            area("RIDGE CABINS", "ridge"),
            CaptureArea(name: "THE FORD", box: AABB(min: float3(-16, -1, -12), max: float3(16, 9, 29)), home: nil),
            area("FIRE TOWER", "tower", grow: 3),
            area("RANGER STATION", "ranger"),
            area("FARM", "farm", grow: 1, home: .defenders),
        ]
        attackerBuy = areas[0].box
        defenderBuy = areas[6].box
        attackerSpawns = ([(-106, -19), (-103, -17), (-100, -19), (-105, -15), (-101, -14)] as [(Float, Float)]).map { onGround($0.0, $0.1) }
        defenderSpawns = ([(100, -9), (98, -6), (100, -3), (96, -8), (96, -4)] as [(Float, Float)]).map { onGround($0.0, $0.1) }
        attackerFacing = -.pi / 2
        defenderFacing = .pi / 2
        lineUpOrigin = onGround(-104.5, -22)
        menuCenter = float3(0, 6, -8)
        menuRadius = 72
        menuHeight = 36

        // MARK: tracks and yards
        // Dirt tracks: the north one by the sawmill and under the tower, the south one over the ridge and by the
        // ranger station, and one down the middle over the ford.
        let tracks: [[float2]] = [
            [float2(-92, -24), float2(-78, -38), float2(-58, -44)],
            [float2(-36, -42), float2(-22, -36), float2(-6, -30), float2(10, -28), float2(30, -25), float2(52, -22), float2(72, -14), float2(90, -8)],
            [float2(10, -28), float2(11, -40)],
            [float2(-104, -9), float2(-98, -1), float2(-90, 7), float2(-80, 11), float2(-68, 11), float2(-58, 22), float2(-56, 34), float2(-53, 45), float2(-49, 50)],
            [float2(-18, 51), float2(0, 40), float2(20, 42), float2(40, 40), float2(51, 41)],
            [float2(75, 37), float2(86, 27), float2(94, 17), float2(95.5, 9)],
            [float2(-44, -35), float2(-30, -17), float2(-16, -9), float2(-9, -2), float2(-3, 3), float2(0, 9), float2(8, 16), float2(17, 22), float2(22, 32), float2(20, 42)],
            [float2(30, -25), float2(30, -10)],
            [float2(30, -10), float2(23, -10), float2(15, -4), float2(10, -2)],
        ]
        for t in tracks { road(t, width: 3.4, .dirt) }
        mapLines = tracks.map { ($0, 3.4, float4(0.66, 0.56, 0.4, 0.5)) }
        // The creek's bed of stones, from one end of the valley to the other.
        let creek = stride(from: Float(-140), through: 140, by: 7).map { float2($0, TimberLand.creekZ($0)) }
        road(creek, width: 4.6, .gravel, lift: 0.07)
        mapLines.append((creek.filter { abs($0.x) <= 126 }, 4.6, float4(0.62, 0.68, 0.74, 0.5)))
        // Trodden earth round everything built, and grass where the trees open out.
        var open: [(x: Float, z: Float, r: Float)] = [
            (-104, -23, 15), (-49, -46, 15), (-34, 51, 13), (12, -50, 11), (0, -5.5, 9.5), (2, 24.5, 7), (63, 40, 13), (103, -7, 17),
            (-72.5, 18.5, 7), (30.5, -4, 7), (63.5, -41.5, 8.5), (-0.5, 48.5, 7), (-17.5, -77.5, 7), (102, 61.5, 7), (-104, 56.5, 7), (84.5, -70.5, 8),
        ]
        for o in open { clearing(o.x, o.z, radius: o.r, .dirt, lift: 0.06) }
        let glades: [(x: Float, z: Float, r: Float)] = [(-84, -58, 10), (-16, 26, 11), (38, 64, 11), (80, -40, 10), (-66, 64, 9), (30, -72, 9), (-98, 28, 8), (112, 34, 8), (46, 4, 8)]
        for g in glades { clearing(g.x, g.z, radius: g.r, .lawn, lift: 0.045) }
        open += glades

        // MARK: the lodge (attackers)
        lift = land.pad("lodge").height
        // One long room with a porch on the yard, and a bunkhouse beside it.
        zaRoom(-117, -101, -38, -29, h: 3.4, .wood, north: [zaWindow(-113), zaWindow(-105)], south: [zaDoor(-113), zaWindow(-108.5), zaDoor(-104)], west: [zaWindow(-33.5)], east: [zaDoor(-33.5)])
        zaRoof(-117, -101, -38, -29, y: 3.6)
        b(-117.2, -100.8, -29, -27.1, 3.02, 3.14, .roof, solid: false)
        for x: Float in [-116.8, -108.5, -101.2] { b(x - 0.09, x + 0.09, -27.5, -27.32, 0, 3.02, .wood) }
        zaRoom(-98, -91, -38, -31, h: 3.0, .wood, north: [zaWindow(-94.5)], south: [zaDoor(-94.5)], west: [zaWindow(-34.5)], east: [zaWindow(-34.5)])
        zaRoof(-98, -91, -38, -31, y: 3.2)
        zaShed(-117.5, -113.5, -16, -11.5)
        prop("fr_logpile", -114.5, -22.5, yaw: 90)
        prop("covered_car", -93, -14, yaw: 100)
        prop("wooden_military_crate", -96.5, -26.5, yaw: 15, scale: 1.8)
        prop("wooden_military_crate", -96.5, -26.5, y: 0.84, yaw: 40, scale: 1.8)
        prop("wooden_military_crate", -94, -27.5, yaw: 80, scale: 1.8)
        prop("Barrel_01", -99.6, -27.8, scale: 1.1)
        prop("wine_barrel_01", -111.5, -27.9, scale: 1.2)
        prop("fr_stump", -110.5, -12.5)

        // MARK: the sawmill
        lift = land.pad("sawmill").height
        // The saw shed: long, with two wide doorways on the yard and the bench down the middle of it.
        zaRoom(-62, -46, -58.5, -50.5, h: 3.8, .wood, north: [zaWindow(-58), zaWindow(-50)], south: [zaDoor(-58, wide: 3.2), zaDoor(-50, wide: 3.2)], west: [zaDoor(-54.5)], east: [zaWindow(-54.5)])
        b(-62.4, -45.6, -58.9, -50.1, 4.0, 4.12, .iron, solid: false)
        b(-57, -51, -55.5, -54.5, 0, 0.9, .wood)
        b(-54.6, -53.4, -55.06, -54.94, 0.9, 1.5, .iron, solid: false)
        // The drying loft: shut below, a room above up outside steps, its windows on the yard and the track.
        zaDeck(-42, -35, -59, -53, top: 2.8, .wood)
        zaSteps(x0: -43.4, x1: -42, z0: -59, z1: -52.2, top: 2.8, count: 10, axis: "z", ascending: false, .wood)
        zaRoom(-40.6, -35, -59, -53, y0: 2.8, h: 2.5, .wood, north: [zaWindow(-37.8)], south: [zaWindow(-39), zaWindow(-36.6, wide: 1.4)], west: [zaDoor(-56)], east: [zaWindow(-56)])
        zaRoof(-42, -35, -59, -53, y: 5.5)
        vantages.append(("sawmill loft", float3(-38, lift + 2.8, -56)))
        // Trunks waiting for the saw and planks stacked after it.
        prop("fr_logpile", -52, -44.5, yaw: 8)
        prop("fr_logpile", -45, -40, yaw: 96)
        prop("fr_logpile", -60, -39.5, yaw: 170)
        b(-39.6, -36.2, -47.6, -46.2, 0, 1.15, .wood)
        b(-39.4, -36.4, -45.6, -44.4, 0, 0.7, .wood)
        b(-48.6, -47.2, -49.6, -46.4, 0, 1.0, .wood)
        prop("covered_car", -56.5, -47, yaw: 84)
        prop("Barrel_01", -45.4, -36.4, scale: 1.1)
        prop("barrel_03", -46.4, -35.8, yaw: 40)
        prop("old_tyre", -41, -50.6, yaw: 30, scale: 1.2, solid: false)
        prop("fr_stump", -37, -37)
        prop("fr_stump", -55.5, -36)

        // MARK: the ridge cabins
        lift = land.pad("ridge").height
        zaRoom(-48, -40, 46, 53, h: 3.1, .wood, north: [zaWindow(-46), zaWindow(-42)], south: [zaDoor(-44)], west: [zaWindow(49.5)], east: [zaDoor(49.5)])
        zaRoof(-48, -40, 46, 53, y: 3.3)
        zaRoom(-29, -21, 47, 54, h: 3.1, .wood, north: [zaDoor(-25)], south: [zaWindow(-25)], west: [zaDoor(50.5)], east: [zaWindow(50.5)])
        zaRoof(-29, -21, 47, 54, y: 3.3)
        zaShed(-37, -34.4, 56.4, 59)
        // A fire ring between them, with logs to sit on.
        tbFireRing(-34.5, 49.5)
        prop("fr_log", -34.5, 46.6, yaw: 4)
        prop("fr_log", -31.4, 50.4, yaw: 82, scale: 0.8)
        prop("fr_logpile", -43.5, 43.6, yaw: 2)
        prop("wooden_crate_02", -38.4, 54.4, yaw: 20, scale: 1.6)
        prop("wine_barrel_01", -20.2, 46, scale: 1.2)
        prop("fr_rock_b", -19.8, 57.6, yaw: 40)

        // MARK: the fire tower, on top of the lookout hill
        lift = land.pad("tower").height
        zaTower(12, -50, .wood, steps: .wood)
        prop("fr_rock_b", 4.6, -43, yaw: 20, scale: 1.1)
        prop("fr_rock_a", 19.6, -42.6, yaw: 70, scale: 1.2)
        prop("fr_rock_b", 19.4, -57.4, yaw: 130)
        prop("fr_rock_a", 4.4, -57, yaw: 200, scale: 1.3)
        prop("wooden_military_crate", 17.6, -45.4, yaw: 25, scale: 1.8)

        // MARK: the ford
        // A camp on the north bank: two lean-tos open to the fire. On the south bank, a cabin.
        lift = land.pad("ford").height
        tbLeanTo(-7.5, -2, -9, -5.6)
        tbLeanTo(3, 8.5, -9, -5.6)
        tbFireRing(0.6, -2.6)
        prop("fr_log", 0.6, -0.6, yaw: 0, scale: 0.7)
        prop("wooden_military_crate", -4.6, -2.4, yaw: 20, scale: 1.8)
        lift = land.pad("fordcabin").height
        // One door, on the track's side: with two, the way from the ridge to the ford ran through it.
        zaRoom(-2, 6, 21, 28, h: 3.0, .wood, north: [zaWindow(2)], south: [zaWindow(2)], west: [zaWindow(24.5)], east: [zaDoor(24.5)])
        zaRoof(-2, 6, 21, 28, y: 3.2)
        prop("wine_barrel_01", 6.8, 28.6, scale: 1.2)
        lift = 0
        // Boulders in the creek bed itself, to cross behind.
        for (x, side, turn, size) in [(-17, 1.2, 60, 1.0), (-12.5, 1.3, 30, 1.2), (-7.5, -1.2, 110, 0.9), (10, -1.4, 200, 1.25), (15.5, -1.2, 300, 1.15)] as [(Float, Float, Float, Float)] {
            let z = TimberLand.creekZ(x) + side
            prop(size > 1.1 ? "fr_rock_b" : "fr_rock_a", x, z, y: ground(x, z) - 0.2, yaw: turn, scale: size)
        }

        // MARK: the ranger station, on the knoll
        lift = land.pad("ranger").height
        zaRoom(52, 64, 32, 40, h: 3.3, .limewash, north: [zaWindow(55), zaWindow(61)], south: [zaDoor(55), zaWindow(60)], west: [zaWindow(36)], east: [zaDoor(36)])
        zaRoof(52, 64, 32, 40, y: 3.5)
        b(51.95, 64.05, 31.95, 40.05, 0, 0.5, .ashlar, solid: false)
        // A lookout deck off its corner, over the track from the farm.
        zaDeck(68, 74.5, 42, 48, top: 1.4, .wood)
        zaSteps(x0: 65.6, x1: 68, z0: 42, z1: 44.4, top: 1.4, count: 4, axis: "x", ascending: true, .wood)
        b(68, 74.5, 47.85, 48, 1.4, 2.35, .wood)
        b(74.35, 74.5, 42, 47.85, 1.4, 2.37, .wood)
        vantages.append(("ranger lookout", float3(71.5, lift + 1.4, 45)))
        // The radio mast.
        b(72.3, 72.6, 33, 33.3, 0, 15, .iron)
        b(71.3, 73.6, 33.08, 33.22, 12, 12.14, .iron, solid: false)
        b(72.38, 72.52, 32, 34.3, 13.2, 13.34, .iron, solid: false)
        prop("covered_car", 58, 46, yaw: 82)
        prop("propane_tank", 65.2, 32.8, scale: 1.2)
        prop("metal_trash_can", 51.2, 41.4)
        prop("wooden_military_crate", 66.6, 37.6, yaw: 12, scale: 1.8)
        prop("concrete_road_barrier", 53, 47.8, yaw: 0, scale: 1.2)
        prop("fr_rock_b", 74.6, 31.4, yaw: 250, scale: 1.1)

        // MARK: the farm (defenders)
        lift = land.pad("farm").height
        zaRoom(104, 117, -22.5, -14, h: 3.3, .white, north: [zaWindow(107.5), zaWindow(113.5)], south: [zaDoor(107.5), zaWindow(113)], west: [zaDoor(-18.2)], east: [zaWindow(-18.2)])
        zaRoof(104, 117, -22.5, -14, y: 3.5)
        b(103.95, 117.05, -22.55, -13.95, 0, 0.5, .ashlar, solid: false)
        // The barn: shut below, and a hayloft above up outside steps that looks down the yard and the track in.
        zaDeck(108, 116, 0, 6, top: 2.8, .wood)
        zaSteps(x0: 106.6, x1: 108, z0: 0, z1: 6.8, top: 2.8, count: 10, axis: "z", ascending: false, .wood)
        zaRoom(109.4, 116, 0, 6, y0: 2.8, h: 2.5, .wood, north: [zaWindow(112.7)], south: [zaWindow(111.2), zaWindow(114.2)], west: [zaDoor(3)], east: [zaWindow(3)])
        zaRoof(108, 116, 0, 6, y: 5.5)
        vantages.append(("barn loft", float3(112.5, lift + 2.8, 3)))
        zaShed(90, 94.5, -22, -17.5)
        zaFence(89, 104, z: 8.8, gates: [95.5])
        prop("cl_well", 100.5, -18.5)
        prop("covered_car", 92.5, 3.5, yaw: 8)
        prop("wooden_military_crate", 103.4, -10.6, yaw: 15, scale: 1.8)
        prop("wooden_military_crate", 103.4, -10.6, y: 0.84, yaw: 50, scale: 1.8)
        prop("wooden_military_crate", 105.8, -11.6, yaw: 80, scale: 1.8)
        prop("Barrel_01", 104.4, 1, scale: 1.1)
        prop("cement_bag", 96, -19, scale: 1.3, solid: false)
        prop("old_tyre", 97.4, 6.6, yaw: 60, scale: 1.2, solid: false)
        prop("fr_logpile", 117, -8, yaw: 90)

        // MARK: houses in the trees between
        // The woodcutter's hut by the south track.
        lift = land.pad("woodcutter").height
        zaRoom(-77, -70, 15, 22, h: 3, .wood, north: [zaDoor(-73.5)], south: [zaWindow(-73.5)], west: [zaWindow(18.5)], east: [zaDoor(18.5)])
        zaRoof(-77, -70, 15, 22, y: 3.2)
        prop("fr_logpile", -67.4, 21.4, yaw: 90)
        prop("fr_stump", -68, 14.6)
        // The trapper's cabin between the tower and the ford.
        lift = land.pad("trapper").height
        // One door: the straight way from the tower to the ford ran through it, and jammed.
        zaRoom(26.5, 34.5, -8, -1, h: 3, .wood, north: [zaDoor(30.5)], south: [zaWindow(30.5)], west: [zaWindow(-4.5)], east: [zaWindow(-4.5)])
        zaRoof(26.5, 34.5, -8, -1, y: 3.2)
        prop("wine_barrel_01", 35.4, -8.6, scale: 1.2)
        prop("wooden_crate_02", 25.4, -0.2, yaw: 30, scale: 1.6)
        // An old stone barn with its roof gone: walls to fight round.
        lift = land.pad("ruin").height
        zaWallRun(alongX: true, at: -46, 58, 69, y0: 0, y1: 2.6, .ashlar, [zaDoor(63.5, wide: 2.4)])
        zaWallRun(alongX: true, at: -37, 58, 66, y0: 0, y1: 2.2, .ashlar, [zaWindow(61)])
        zaWallRun(alongX: false, at: 58, -45.85, -37.15, y0: 0, y1: 2.4, .ashlar, [zaWindow(-41.5)])
        zaWallRun(alongX: false, at: 69, -45.85, -41, y0: 0, y1: 1.5, .ashlar, [])
        prop("fr_rock_a", 67.4, -38.4, y: -0.1, yaw: 40, scale: 0.9)
        prop("fr_rock_c", 68.6, -39.8, y: -0.06, yaw: 10, solid: false)
        prop("fr_log", 62.5, -42, yaw: 30, scale: 0.8)
        // A log blockhouse south of the ford: a platform up outside steps, over the south track.
        lift = land.pad("stand").height
        zaDeck(-2, 2, 46, 50, top: 2.8, .wood)
        zaSteps(x0: -3.4, x1: -2, z0: 46, z1: 52.8, top: 2.8, count: 10, axis: "z", ascending: false, .wood)
        b(-2, 2, 49.85, 50, 2.8, 3.75, .wood)
        b(1.85, 2, 46, 49.85, 2.8, 3.77, .wood)
        vantages.append(("blockhouse", float3(0, lift + 2.8, 48)))
        // Cabins out toward three corners, and the forester's shut-up house in the fourth.
        lift = land.pad("north").height
        zaRoom(-21.5, -13.5, -81, -74, h: 3, .wood, north: [zaWindow(-17.5)], south: [zaDoor(-17.5)], west: [zaWindow(-77.5)], east: [zaDoor(-77.5)])
        zaRoof(-21.5, -13.5, -81, -74, y: 3.2)
        lift = land.pad("southeast").height
        zaRoom(98, 106, 58, 65, h: 3, .wood, north: [zaDoor(102)], south: [zaWindow(102)], west: [zaDoor(61.5)], east: [zaWindow(61.5)])
        zaRoof(98, 106, 58, 65, y: 3.2)
        prop("fr_logpile", 96.4, 66, yaw: 90)
        lift = land.pad("southwest").height
        zaRoom(-108, -100, 53, 60, h: 3, .wood, north: [zaDoor(-104)], south: [zaWindow(-104)], west: [zaWindow(56.5)], east: [zaDoor(56.5)])
        zaRoof(-108, -100, 53, 60, y: 3.2)
        prop("wine_barrel_01", -99.2, 52.4, scale: 1.2)
        lift = land.pad("forester").height
        zaHouse(80, 89, -74, -67, .limewash)
        zaShed(90, 92.6, -69.6, -67)
        prop("covered_car", 83, -64.6, yaw: 94)
        lift = 0

        // MARK: the trees
        // One to a square of a grid, each moved about in its square, and none where something is built, on a
        // track, in a clearing, in the creek or on a rock face. Spruce on the hills, birch along the creek.
        var rng = SeededGenerator(seed: 20261109)
        func rnd() -> Float { Float(rng.next() >> 40) / Float(1 << 24) }
        func nearTrack(_ x: Float, _ z: Float) -> Float {
            var best = Float.greatestFiniteMagnitude
            let p = float2(x, z)
            for t in tracks {
                for i in 0..<(t.count - 1) {
                    let a = t[i], ab = t[i + 1] - t[i]
                    let f = saturate(dot(p - a, ab) / length_squared(ab))
                    best = Swift.min(best, length(p - (a + ab * f)))
                }
            }
            return best
        }
        func inOpen(_ x: Float, _ z: Float, by: Float) -> Bool {
            open.contains { length(float2(x - $0.x, z - $0.z)) < $0.r + by }
        }
        // name, trunk half-width, how much of its height the trunk stops things for, how far its leaves reach, and
        // for sight how tall it is and how high its lowest branches are
        let kinds: [String: (trunk: Float, stem: Float, reach: Float, height: Float, branches: Float)] = [
            "fr_spruce_a": (0.21, 5.5, 2.7, 15, 0.8), "fr_spruce_b": (0.19, 4.5, 2.2, 12, 0.7), "fr_spruce_c": (0.23, 6.5, 3.0, 17, 1.0),
            "fr_pine_a": (0.22, 9, 3.4, 19, 7), "fr_pine_b": (0.21, 8, 2.9, 17, 6),
            "fr_birch_a": (0.13, 4.5, 2.6, 13, 3.5), "fr_birch_b": (0.12, 3.8, 2.2, 11, 3), "fr_oak_a": (0.36, 3.2, 4.6, 12, 2.6),
        ]
        var trees: [(x: Float, z: Float, r: Float)] = []
        let spacing: Float = 6.3
        for gz in stride(from: -TimberLand.edgeZ + 2.5, to: TimberLand.edgeZ - 2, by: spacing) {
            for gx in stride(from: -TimberLand.edgeX + 2.5, to: TimberLand.edgeX - 2, by: spacing) {
                // The same four numbers for every square, used or not, so moving a house moves no tree but its own.
                let x = gx + (rnd() - 0.5) * 4.6, z = gz + (rnd() - 0.5) * 4.6
                let pick = rnd(), size = 0.85 + rnd() * 0.4, turn = rnd() * 360
                let outside = Swift.max(abs(x) - 125, abs(z) - 88)
                // Nothing on the bank itself; a wall of them along the top of it.
                if outside > -5.5 && outside < 4 { continue }
                let y = ground(x, z)
                let name: String
                if outside < 0 {
                    // Well clear of anything built: a trunk a step from a corner is a place to get wedged.
                    if land.onPad(x, z, by: 2.4) || inOpen(x, z, by: 0.6) || nearTrack(x, z) < 3.3 { continue }
                    let creek = abs(z - TimberLand.creekZ(x))
                    if creek < 4.4 || hills.normal(x, z).y < 0.8 { continue }
                    // Gaps here and there that nothing was cleared for.
                    if sin(0.061 * x + 1.3) * sin(0.073 * z + 0.4) + 0.5 * sin(0.117 * x - 0.091 * z + 2.1) > 1.02 { continue }
                    if creek < 13 {
                        name = pick < 0.27 ? "fr_birch_a" : pick < 0.5 ? "fr_birch_b" : pick < 0.72 ? "fr_spruce_b" : pick < 0.9 ? "fr_pine_b" : "fr_oak_a"
                    } else if y - TimberLand.base > 3.5 {
                        name = pick < 0.4 ? "fr_spruce_a" : pick < 0.62 ? "fr_spruce_c" : pick < 0.78 ? "fr_spruce_b" : "fr_pine_a"
                    } else {
                        name = pick < 0.28 ? "fr_spruce_a" : pick < 0.44 ? "fr_spruce_b" : pick < 0.58 ? "fr_spruce_c" : pick < 0.72 ? "fr_pine_a"
                            : pick < 0.82 ? "fr_pine_b" : pick < 0.9 ? "fr_birch_a" : pick < 0.95 ? "fr_birch_b" : "fr_oak_a"
                    }
                } else {
                    name = pick < 0.45 ? "fr_spruce_c" : pick < 0.8 ? "fr_spruce_a" : "fr_pine_a"
                }
                let kind = kinds[name]!
                prop(name, x, z, y: y - 0.12, yaw: turn, scale: size, solid: false)
                trees.append((x, z, kind.reach * size))
                if name.hasPrefix("fr_spruce") {
                    world.foliage.addConifer(at: float3(x, y, z), height: kind.height * size, reach: kind.reach * size, from: kind.branches * size, density: 1.2)
                } else {
                    let low = y + kind.branches * size, high = y + kind.height * size
                    world.foliage.add(Foliage.Crown(center: float3(x, (low + high) * 0.5, z), radius: kind.reach * size * 0.85,
                                                    halfHeight: (high - low) * 0.5, density: name.hasPrefix("fr_pine") ? 0.8 : 0.9))
                }
                if outside < 0 {
                    // Only the trunk stops anyone, or anything: leaves are shot and seen through.
                    let w = kind.trunk * size
                    world.addSolid(AABB(min: float3(x - w, y - 0.6, z - w), max: float3(x + w, y + kind.stem * size, z + w)))
                }
            }
        }
        groundShade = TimberLand.shade(under: trees)

        // MARK: rocks, logs, stumps and bushes among them
        var strewn: [float2] = []
        func scatter(_ count: Int, slope: Float, clear: Float, inCreek: Bool = false, _ place: (Float, Float, Float) -> Void) {
            var placed = 0, tries = 0
            while placed < count && tries < count * 40 {
                tries += 1
                let x = (rnd() - 0.5) * 236, z = (rnd() - 0.5) * 162
                if land.onPad(x, z, by: 1) || nearTrack(x, z) < 2.8 || hills.normal(x, z).y < slope { continue }
                if !inCreek && abs(z - TimberLand.creekZ(x)) < 3.4 { continue }
                if trees.contains(where: { abs($0.x - x) < clear && abs($0.z - z) < clear }) { continue }
                if open.prefix(16).contains(where: { length(float2(x - $0.x, z - $0.z)) < $0.r - 1 }) { continue }
                // And not on top of one another.
                if strewn.contains(where: { length($0 - float2(x, z)) < 2.2 }) { continue }
                strewn.append(float2(x, z))
                place(x, z, ground(x, z))
                placed += 1
            }
        }
        // Boulders big enough to stand behind, and ones to crouch behind.
        scatter(64, slope: 0.86, clear: 1.6, inCreek: true) { x, z, y in
            let s = 0.85 + self.tbHash(x, z) * 0.55
            self.prop("fr_rock_b", x, z, y: y - 0.22 * s, yaw: self.tbHash(z, x) * 360, scale: s)
        }
        scatter(70, slope: 0.86, clear: 1.3, inCreek: true) { x, z, y in
            let s = 0.9 + self.tbHash(x, z) * 0.5
            self.prop("fr_rock_a", x, z, y: y - 0.16 * s, yaw: self.tbHash(z, x) * 360, scale: s)
        }
        scatter(60, slope: 0.8, clear: 0.8, inCreek: true) { x, z, y in
            self.prop("fr_rock_c", x, z, y: y - 0.1, yaw: self.tbHash(z, x) * 360, scale: 0.6 + self.tbHash(x, z) * 0.6, solid: false)
        }
        // Fallen trunks lie only where the ground is near enough level to lie on.
        scatter(46, slope: 0.992, clear: 2.4) { x, z, y in
            let turn = self.tbHash(z, x) * 180
            self.prop("fr_log", x, z, y: y - 0.06, yaw: turn, scale: 0.8 + self.tbHash(x, z) * 0.3)
            // Nothing strewn after it lands along its length either, whichever way it lies.
            for d: Float in [-2.4, -1.2, 1.2, 2.4] {
                for side: Float in [-1, 1] { strewn.append(float2(x + cos(turn * .pi / 180) * d, z + side * sin(turn * .pi / 180) * d)) }
            }
        }
        scatter(12, slope: 0.992, clear: 2.4) { x, z, y in
            self.prop("fr_logpile", x, z, y: y - 0.05, yaw: self.tbHash(z, x) * 180)
        }
        scatter(30, slope: 0.9, clear: 1.2) { x, z, y in
            self.prop("fr_stump", x, z, y: y - 0.05, yaw: self.tbHash(z, x) * 360, scale: 0.9 + self.tbHash(x, z) * 0.5)
        }
        scatter(150, slope: 0.8, clear: 0.9) { x, z, y in
            self.prop(self.tbHash(x, z) < 0.5 ? "fr_bush_a" : "fr_bush_b", x, z, y: y - 0.1, yaw: self.tbHash(z, x) * 360, scale: 0.7 + self.tbHash(x + 3, z) * 0.45, solid: false)
        }

        // Each area's number on the trodden earth of its yard.
        let white = float4(0.85, 0.85, 0.8, 0.7)
        for (i, at) in ([(-96, -18), (-50, -41.5), (-34.5, 44), (5.6, -2.4), (12, -43.2), (61, 45), (98.5, 1.5)] as [(Float, Float)]).enumerated() {
            paint("\(i + 1)", float3(at.0, ground(at.0, at.1) + 0.09, at.1), normal: float3(0, 1, 0), height: i == 3 || i == 4 ? 2.6 : 4, up: float3(0, 0, -1), color: white)
        }
    }

    /// A number from 0 to 1 that depends only on where: for turning and sizing things the same on every run.
    fileprivate func tbHash(_ a: Float, _ b: Float) -> Float {
        let v = sin(a * 12.9898 + b * 78.233) * 43758.5453
        return v - v.rounded(.down)
    }

    /// A shelter of three log walls under a roof, open on its south side.
    fileprivate func tbLeanTo(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float) {
        b(x0, x1, z0, z0 + 0.2, 0, 2.3, .wood)
        b(x0, x0 + 0.2, z0 + 0.2, z1, 0, 2.31, .wood)
        b(x1 - 0.2, x1, z0 + 0.2, z1, 0, 2.32, .wood)
        // Seen, not solid: the bots' map of where they can walk takes a low roof for a floor.
        b(x0 - 0.3, x1 + 0.3, z0 - 0.3, z1 + 0.6, 2.34, 2.46, .roof, solid: false)
    }

    /// A ring of stones round the ashes of a fire.
    fileprivate func tbFireRing(_ x: Float, _ z: Float) {
        for k in 0..<7 {
            let a = Float(k) / 7 * 2 * .pi
            prop("fr_rock_c", x + cos(a) * 1.0, z + sin(a) * 1.0, y: -0.12, yaw: Float(k) * 67, scale: 0.5, solid: false)
        }
        b(x - 0.7, x + 0.7, z - 0.7, z + 0.7, 0, 0.075, .cinder, solid: false)
    }
}

/// A level place left in the hills for something to stand on.
private struct TimberPad {
    let name: String
    let x0: Float, x1: Float, z0: Float, z1: Float
    /// How far out from its edge the hills take to come back to their own height.
    var margin: Float = 9
    var height: Float = 0

    init(_ name: String, _ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float, margin: Float = 9) {
        self.name = name
        self.x0 = x0
        self.x1 = x1
        self.z0 = z0
        self.z1 = z1
        self.margin = margin
    }

    /// 1 on the pad, falling to 0 `margin` away from it.
    func weight(_ x: Float, _ z: Float) -> Float {
        let dx = Swift.max(x0 - x, 0, x - x1), dz = Swift.max(z0 - z, 0, z - z1)
        return 1 - smoothstep(0, margin, (dx * dx + dz * dz).squareRoot())
    }
}

/// The shape of Timberfall's ground: its hills, creek, rock steps, rim and the pads left level in them.
private struct TimberLand {
    /// How far the ground goes each way: past the play area, for the bank round it and the trees along the top.
    static let edgeX: Float = 147, edgeZ: Float = 110
    static let base: Float = 3

    /// Where the creek runs: its z for each x.
    static func creekZ(_ x: Float) -> Float { 6 + 13 * sin(0.024 * x) + 4 * sin(0.061 * x + 1) }

    /// Round hills: where, how far they spread each way, how high.
    static let hills: [(x: Float, z: Float, sx: Float, sz: Float, h: Float)] = [
        (12, -50, 22, 19, 10), (-30, 52, 25, 15, 7), (62, 40, 18, 16, 6),
        (-84, 32, 13, 13, 3), (46, -46, 14, 14, 3.5), (-78, -70, 16, 16, 4), (100, -60, 17, 17, 4.5),
        (-100, 64, 16, 16, 4), (104, 56, 15, 15, 3.5), (10, 68, 15, 15, 3.5), (-20, -74, 12, 12, 2.5),
    ]

    /// Steps of rock: a line, with the ground a storey higher on the right of it going from `a` to `b` (north being
    /// up). Each tapers out at its ends, which is the way round it.
    static let bluffs: [(a: float2, b: float2, rise: Float)] = [
        (float2(31, -64), float2(31, -38), 3.2),      // the lookout hill's east face
        (float2(-52, 33), float2(-21, 33), 3),        // the ridge's north face
        (float2(78, 55), float2(48, 55), 3),          // the knoll's south face
        (float2(-36, -13), float2(-64, -13), 2.8),    // the creek's north bank, west
        (float2(44, 21), float2(70, 21), 2.8),        // the creek's south bank, east
    ]

    var pads: [TimberPad] = [
        TimberPad("lodge", -119, -89, -40, -8),
        TimberPad("sawmill", -64, -34, -60, -34),
        TimberPad("ridge", -50, -18, 42, 60),
        TimberPad("tower", 3, 21, -59, -41, margin: 10),
        TimberPad("ford", -9.5, 10, -11.5, 0.5, margin: 5),
        TimberPad("fordcabin", -4.5, 8, 19, 30, margin: 6),
        TimberPad("ranger", 50, 76, 30, 50),
        TimberPad("farm", 88, 119, -24, 10),
        TimberPad("woodcutter", -79, -66, 13, 24, margin: 7),
        TimberPad("trapper", 24, 37, -10, 2, margin: 7),
        TimberPad("ruin", 56, 71, -48, -35, margin: 7),
        TimberPad("stand", -6, 5, 43.5, 55, margin: 7),
        TimberPad("north", -24, -11, -83.5, -71.5, margin: 7),
        TimberPad("southeast", 94.5, 108.5, 55.5, 68, margin: 7),
        TimberPad("southwest", -110.5, -97.5, 50.5, 62.5, margin: 7),
        TimberPad("forester", 77.5, 94.5, -76.5, -62.5, margin: 7),
    ]

    init() {
        // Each pad lies at the height of the hills round its edge, so the ground has least to do to meet it.
        for i in pads.indices {
            let p = pads[i]
            var sum: Float = 0, count: Float = 0
            for k in 0..<24 {
                let f = Float(k) / 24
                for (x, z) in [(lerp(p.x0, p.x1, f), p.z0), (lerp(p.x0, p.x1, f), p.z1), (p.x0, lerp(p.z0, p.z1, f)), (p.x1, lerp(p.z0, p.z1, f))] {
                    sum += TimberLand.wild(x, z)
                    count += 1
                }
            }
            pads[i].height = (sum / count * 20).rounded() / 20
        }
    }

    func pad(_ name: String) -> TimberPad { pads.first { $0.name == name }! }

    func onPad(_ x: Float, _ z: Float, by: Float) -> Bool {
        pads.contains { x > $0.x0 - by && x < $0.x1 + by && z > $0.z0 - by && z < $0.z1 + by }
    }

    /// The hills as they would be with nothing built: swells, hills, rock steps and the creek cut through.
    static func wild(_ x: Float, _ z: Float) -> Float {
        var h = base + 0.7 * sin(0.045 * x + 0.3) * cos(0.052 * z - 0.8) + 0.4 * sin(0.11 * x + 0.07 * z + 1.7) + 0.25 * sin(0.13 * z - 0.09 * x)
        for hill in hills {
            let dx = (x - hill.x) / hill.sx, dz = (z - hill.z) / hill.sz
            h += hill.h * exp(-(dx * dx + dz * dz))
        }
        for bluff in bluffs {
            let along = bluff.b - bluff.a
            let l = length(along), d = along / l
            let p = float2(x, z) - bluff.a
            let t = dot(p, d), s = dot(p, float2(-d.y, d.x))
            guard t > 0, t < l, s > -1.4 else { continue }
            // Up in under three metres, level for a few, then back down gently behind; and out to nothing at the ends.
            let ends = smoothstep(0, 8, t) * (1 - smoothstep(l - 8, l, t))
            h += bluff.rise * smoothstep(-1.3, 1.3, s) * (1 - smoothstep(7, 21, s)) * ends
        }
        let c = z - creekZ(x)
        h -= 1.8 * exp(-(c * c) / (4.2 * 4.2))
        return h
    }

    /// The ground as it is: the wild hills, levelled for each pad, inside a bank no one climbs.
    func height(_ x: Float, _ z: Float) -> Float {
        var h = TimberLand.wild(x, z)
        for p in pads {
            let w = p.weight(x, z)
            if w > 0 { h = lerp(h, p.height, w) }
        }
        return h + 13 * smoothstep(0, 7, Swift.max(abs(x) - 121, abs(z) - 84))
    }

    /// How much light gets down through the trees to each point of the ground: darker under each one's leaves.
    static func shade(under trees: [(x: Float, z: Float, r: Float)]) -> (Float, Float) -> Float {
        let cell: Float = 2
        let nx = Int(edgeX * 2 / cell) + 1, nz = Int(edgeZ * 2 / cell) + 1
        var cover = [Float](repeating: 0, count: nx * nz)
        for t in trees {
            let reach = t.r * 1.3
            let x0 = Swift.max(Int((t.x - reach + edgeX) / cell), 0), x1 = Swift.min(Int((t.x + reach + edgeX) / cell) + 1, nx - 1)
            let z0 = Swift.max(Int((t.z - reach + edgeZ) / cell), 0), z1 = Swift.min(Int((t.z + reach + edgeZ) / cell) + 1, nz - 1)
            guard x0 <= x1, z0 <= z1 else { continue }
            for iz in z0...z1 {
                for ix in x0...x1 {
                    let d = length(float2(Float(ix) * cell - edgeX - t.x, Float(iz) * cell - edgeZ - t.z))
                    cover[iz * nx + ix] = Swift.max(cover[iz * nx + ix], 1 - smoothstep(t.r * 0.4, reach, d))
                }
            }
        }
        return { x, z in
            let fx = Swift.min(Swift.max((x + edgeX) / cell, 0), Float(nx - 1) - 0.001), fz = Swift.min(Swift.max((z + edgeZ) / cell, 0), Float(nz - 1) - 0.001)
            let ix = Int(fx), iz = Int(fz)
            let tx = fx - Float(ix), tz = fz - Float(iz)
            let i = iz * nx + ix
            let near = lerp(cover[i], cover[i + 1], tx), far = lerp(cover[i + nx], cover[i + nx + 1], tx)
            return 1 - 0.5 * lerp(near, far, tz)
        }
    }
}
