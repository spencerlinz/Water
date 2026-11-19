import Foundation
import simd

/// The Proving Ground: a test course for movement, not a map to play a match on. Everything is laid out so the
/// headless movement checks (`--move-test`, `--move-shots`) can find it by these numbers.
///
/// - Flat ground round the origin, and a long flat lane south of it for sprints and slides.
/// - East: two hills rising along +X from x = 40 to a plateau 14 m up: 20° in the band z -30...-12, 30° in z 12...30.
/// - North: a row of walls 4 m wide and 2 m deep, their south faces on z = -60, heights 1.0 to 4.0 m.
/// - North-west: a corridor of two 8 m walls 4 m apart (x -45...-41), z -45...-15, for wall kicks.
/// - South: a level zipline along z at x = 10, 3.8 m up, from z = 40 to z = 100.
/// - South-east: a jump tower pad at (40, 0, 45).
/// - South-west: a pool, x -30...-10, z 60...80, its water 1.7 m deep inside a 2 m rim, with 0.4 m steps up to it.
enum ProvingGround {
    static let plateau: Float = 14
    static let slope20 = (z0: Float(-30), z1: Float(-12))
    static let slope30 = (z0: Float(12), z1: Float(30))
    static let hillFoot: Float = 40
    static let wallHeights: [Float] = [1.0, 1.6, 2.0, 2.6, 3.2, 4.0]
    static let wallFace: Float = -60
    static func wallX(_ i: Int) -> Float { -30 + Float(i) * 8 }
    static let corridor = (x0: Float(-45), x1: Float(-41), z0: Float(-45), z1: Float(-15), height: Float(8))
    static let zipline = Zipline(a: float3(10, 3.8, 40), b: float3(10, 3.8, 100))
    static let tower = JumpTower(base: float3(40, 0.05, 45), launchHeight: 140)
    static let pool = (x0: Float(-30), x1: Float(-10), z0: Float(60), z1: Float(80), level: Float(1.7), rim: Float(2.0))

    static func height(_ x: Float, _ z: Float) -> Float {
        func ramp(_ degrees: Float) -> Float { Swift.min(plateau, Swift.max(0, (x - hillFoot) * tan(degrees * .pi / 180))) }
        if z >= slope20.z0 && z <= slope20.z1 { return ramp(20) }
        if z >= slope30.z0 && z <= slope30.z1 { return ramp(30) }
        return 0
    }
}

extension GameMap {
    func buildProving() {
        playArea = AABB(min: float3(-70, 0, -90), max: float3(120, 0, 120))
        navCeiling = 4
        environment.fogDensity = 0.0012
        let g = ProvingGround.self
        // Wide, so there is ground under a skydive off the tower; coarse, since its slopes are planes.
        let hills = Terrain(area: AABB(min: float3(-300, 0, -300), max: float3(300, 0, 300)), cell: 2) { g.height($0, $1) }
        terrain = hills
        // Paving near the course; outside it a 20 m checker of grass and earth, to judge speed and height by from the air.
        groundCover = { x, z in
            if hills.normal(x, z).y < 0.99 { return .dirt }
            if abs(x - 20) < 90 && abs(z - 10) < 110 { return .pavers }
            return (Int((x + 1000) / 20) + Int((z + 1000) / 20)) % 2 == 0 ? .lawn : .dirt
        }

        siteA = AABB(min: float3(-6, -1, -26), max: float3(6, 4, -14))
        siteB = AABB(min: float3(-6, -1, 24), max: float3(6, 4, 36))
        attackerBuy = AABB(min: float3(-8, -1, 2), max: float3(8, 4, 10))
        defenderBuy = AABB(min: float3(-8, -1, -10), max: float3(8, 4, -2))
        attackerSpawns = [float3(-4, 0, 6), float3(-2, 0, 6), float3(0, 0, 6), float3(2, 0, 6), float3(4, 0, 6)]
        defenderSpawns = [float3(-4, 0, -6), float3(-2, 0, -6), float3(0, 0, -6), float3(2, 0, -6), float3(4, 0, -6)]
        attackerFacing = 0
        defenderFacing = .pi
        lanes = [[float3(0, 0, 0)]]
        lineUpOrigin = float3(0, 0, 14)
        menuCenter = float3(0, 0, 0)
        menuRadius = 60
        menuHeight = 25

        // Lines on the flat every 5 m, to judge distance by in the pictures.
        for i in -8...8 { b(-60, 60, Float(i) * 5 - 0.06, Float(i) * 5 + 0.06, 0, 0.012, .white, solid: false) }

        // The wall row, each marked with its height.
        for (i, h) in g.wallHeights.enumerated() {
            let x = g.wallX(i)
            b(x - 2, x + 2, g.wallFace - 2, g.wallFace, 0, h, .concrete)
            paint(String(format: "%.1f", h), float3(x, Swift.min(h * 0.5, 1.2), g.wallFace + 0.01), normal: float3(0, 0, 1), height: 0.45)
        }
        // The corridor.
        let c = g.corridor
        b(c.x0 - 1, c.x0, c.z0, c.z1, 0, c.height, .plaster)
        b(c.x1, c.x1 + 1, c.z0, c.z1, 0, c.height, .plaster)

        // The zipline: a post at each end and the cable between.
        let z = g.zipline
        for end in [z.a, z.b] {
            b(end.x - 0.15, end.x + 0.15, end.z - 0.15, end.z + 0.15, 0, end.y + 0.4, .steel)
        }
        boxes.append(MapBox(box: AABB(min: float3(z.a.x - 0.012, z.a.y - 0.012, z.a.z), max: float3(z.a.x + 0.012, z.a.y + 0.012, z.b.z)),
                            mat: .metal, solid: false, skipBottom: false, walk: .cable))
        world.ziplines = [z]

        // The jump tower: a pad on the ground.
        let t = g.tower
        b(t.base.x - JumpTower.padRadius, t.base.x + JumpTower.padRadius, t.base.z - JumpTower.padRadius, t.base.z + JumpTower.padRadius, 0, t.base.y, .metal)
        world.jumpTowers = [t]

        // The pool: a rim a metre wide round water 1.7 m deep, and four 0.4 m steps up its south side.
        let p = g.pool
        b(p.x0 - 1, p.x1 + 1, p.z0 - 1, p.z0, 0, p.rim, .concrete)
        b(p.x0 - 1, p.x1 + 1, p.z1, p.z1 + 1, 0, p.rim, .concrete)
        b(p.x0 - 1, p.x0, p.z0, p.z1, 0, p.rim, .concrete)
        b(p.x1, p.x1 + 1, p.z0, p.z1, 0, p.rim, .concrete)
        stairs(x0: -22, x1: -18, z0: p.z1 + 1, z1: p.z1 + 5, top: p.rim, count: 4, axis: "z", ascending: false, .concrete)
        b(p.x0, p.x1, p.z0, p.z1, p.level - 0.02, p.level, .shade, walk: .water)
        world.water = [WaterBody(level: p.level, contains: { x, zz in x > p.x0 && x < p.x1 && zz > p.z0 && zz < p.z1 })]
    }
}
