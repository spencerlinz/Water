import Foundation
import simd

// Timberfall at night, for zombie mode (`Zombies.swift`): the same forest of hills, cabins and creek, under a low moon
// with the lodge's porch lamps and a few fires burning. The squad holds out from the lodge's yard; the dead come out of
// the trees from every side.

extension GameMap {
    /// Where the squad starts and holds: the lodge's yard, by the fire.
    static let zombieCamp = float2(-104, -19)
    /// The camp's fire, in the yard in front of the lodge.
    static let zombieFire = float2(-108.5, -21)

    func buildTimberfallNight() {
        buildTimberfall()
        lift = 0
        // Nothing to take and hold: the whole forest is the dead's.
        areas.removeAll()

        // A low moon in the north-west, cold and dim; the sky's own light (the ambient) is the moon's too, so the
        // night stays dark blue rather than grey. The moon in the sky image is where `sunDirection` points.
        environment.skyFile = "sky_night.jpg"
        environment.sunDirection = normalize(float3(-0.42, 0.5, -0.76))
        environment.sunColor = float3(0.5, 0.62, 0.95) * 0.95
        environment.ambient = 2.2
        environment.fogColor = float3(0.028, 0.036, 0.058)
        environment.fogDensity = 0.0105
        environment.exposure = 1.25

        // The lodge's porch lamps and the bunkhouse door, warm against the blue.
        let porch = float3(1.0, 0.78, 0.5)
        lamps.append(Lamp(position: onGround(-112.5, -28.3) + float3(0, 2.7, 0), color: porch * 2.6, radius: 13))
        lamps.append(Lamp(position: onGround(-104.5, -28.3) + float3(0, 2.7, 0), color: porch * 2.6, radius: 13))
        lamps.append(Lamp(position: onGround(-94.5, -30.4) + float3(0, 2.4, 0), color: porch * 2.0, radius: 10))
        // The camp's fire, and the old fire rings round the forest, banked up again.
        let fire = float3(1.0, 0.5, 0.2)
        tbNightFire(GameMap.zombieFire.x, GameMap.zombieFire.y)
        lamps.append(Lamp(position: onGround(GameMap.zombieFire.x, GameMap.zombieFire.y) + float3(0, 0.7, 0), color: fire * 3.4, radius: 14))
        lamps.append(Lamp(position: onGround(-34.5, 49.5) + float3(0, 0.7, 0), color: fire * 3.0, radius: 12))
        lamps.append(Lamp(position: onGround(0.6, -2.6) + float3(0, 0.7, 0), color: fire * 3.0, radius: 12))
        // A lamp left on over the sawmill's doors, at the ranger station and at the farm: something to steer by.
        lamps.append(Lamp(position: onGround(-54, -49.6) + float3(0, 3.2, 0), color: porch * 2.0, radius: 12))
        lamps.append(Lamp(position: onGround(55, 31.2) + float3(0, 2.8, 0), color: porch * 2.0, radius: 11))
        lamps.append(Lamp(position: onGround(107.5, -13.2) + float3(0, 2.8, 0), color: porch * 2.0, radius: 11))

        royale = timberfallNightLayout()
    }

    /// A ring of stones round a fire, with a log to sit on: the camp's.
    private func tbNightFire(_ x: Float, _ z: Float) {
        for k in 0..<7 {
            let a = Float(k) / 7 * 2 * .pi
            prop("fr_rock_c", x + cos(a) * 1.0, z + sin(a) * 1.0, y: ground(x, z) - 0.12, yaw: Float(k) * 67, scale: 0.5)
        }
        prop("fr_log", x + 0.2, z + 2.6, y: ground(x, z + 2.6), yaw: 6, scale: 0.8)
    }

    /// The match's loot and the one named place, the camp, which has the buy station. Loot lies round every cabin
    /// and camp in the forest, the most and best of it furthest from the lodge, so going for it is a risk.
    private func timberfallNightLayout() -> RoyaleLayout {
        var L = RoyaleLayout()
        L.playable = playArea
        L.dropHeight = 140
        L.pois = [PointOfInterest(name: "THE LODGE", center: onGround(GameMap.zombieCamp.x, GameMap.zombieCamp.y), radius: 20, tier: 1)]
        // Places, each with how many spots and how good: the lodge has a little, the far places more.
        let places: [(x: Float, z: Float, r: Float, n: Int, tier: Int)] = [
            (-104, -21, 10, 6, 0), (-49, -46, 12, 8, 1), (-34, 51, 11, 8, 1), (12, -50, 9, 6, 2), (0, -5, 8, 6, 1), (2, 24.5, 6, 4, 1),
            (63, 40, 11, 8, 2), (103, -7, 14, 9, 2), (-72.5, 18.5, 6, 4, 1), (30.5, -4, 6, 4, 1), (63.5, -41.5, 7, 5, 2), (-0.5, 48.5, 6, 4, 1),
            (-17.5, -77.5, 6, 4, 2), (102, 61.5, 6, 4, 2), (-104, 56.5, 6, 4, 1), (84.5, -70.5, 7, 4, 2),
        ]
        var rng = SeededRandom(seed: 0x2B_0F1E)
        for p in places {
            var placed = 0, tries = 0
            while placed < p.n && tries < p.n * 12 {
                tries += 1
                let a = rng.range(0, 2 * .pi), d = p.r * sqrt(rng.float())
                let x = p.x + cos(a) * d, z = p.z + sin(a) * d
                let y = ground(x, z)
                // On open ground: not in a wall or under a roof's edge, and not in the creek.
                let room = AABB(min: float3(x - 0.45, y + 0.1, z - 0.45), max: float3(x + 0.45, y + 1.8, z + 0.45))
                guard !world.overlaps(room), abs(z - (6 + 13 * sin(0.024 * x) + 4 * sin(0.061 * x + 1))) > 4 else { continue }
                L.loot.append(LootSpot(position: float3(x, y, z), tier: p.tier))
                placed += 1
            }
        }
        return L
    }
}
