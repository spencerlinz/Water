import Foundation
import Metal
import simd

/// `--fx-shots <dir> [--only <text>] [--weather own,night] [--map <id>] [--size 960x540] [--quality 0-4]`: each effect (`Effects.swift`)
/// by itself on Big Austin over the length of its life, a picture at each of its moments, by day and by night, with no window:
/// `<effect>_<weather>_<moment>.png`. For judging their shape, light and timing, and what they cost: it prints how many
/// sprites there are at each, and the median time on the GPU of ten more frames held there.
enum EffectShots {
    struct Shot {
        var name: String
        var eye: float3
        var target: float3
        var fov: Float
        var times: [Float]
        var make: (Effects, inout Bool) -> Void
    }

    static func run(directory: String) {
        guard let (renderer, map) = FrameBench.setUp() else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        var w = 960, h = 540
        if let parts = GfxShots.value("--size")?.split(separator: "x").compactMap({ Int($0) }), parts.count == 2 { (w, h) = (parts[0], parts[1]) }
        let weathers = (GfxShots.value("--weather") ?? "own,night").split(separator: ",").map(String.init)
        let only = GfxShots.value("--only")
        let game = Game(map: map)
        let world = map.world
        func ground(_ x: Float, _ z: Float) -> float3 { float3(x, world.groundHeight(at: float3(x, 60, z)), z) }
        func over(_ p: float3, _ h: Float) -> float3 { p + float3(0, h, 0) }

        // Down Congress Avenue, and beside a brick wall.
        let street = ground(3, 40), ahead = normalize(float3(-0.06, 0, -1))
        func away(_ d: Float, _ side: Float = 0) -> float3 { ground(street.x + ahead.x * d - ahead.z * side, street.z + ahead.z * d + ahead.x * side) }
        func shot(_ name: String, _ d: Float, lift: Float = 1, fov: Float = 60, _ times: [Float], _ make: @escaping (Effects, float3) -> Void) -> Shot {
            let p = away(d)
            return Shot(name: name, eye: over(street, 1.7), target: over(p, lift), fov: fov, times: times) { e, _ in make(e, p) }
        }
        let blast: [Float] = [0.017, 0.05, 0.12, 0.25, 0.45, 0.8, 1.4, 2.4, 4]
        var list: [Shot] = [
            shot("grenade", 9, blast) { e, p in
                e.addGrenadeBlast(at: over(p, 0.05))
                e.addScorch(at: p, normal: float3(0, 1, 0))
            },
            shot("rocket", 15, lift: 2.5, blast) { e, p in
                e.addGrenadeBlast(at: over(p, 0.3))
                e.addScorch(at: p, normal: float3(0, 1, 0))
                e.addRocketBlast(at: over(p, 0.3), ground: p.y)
            },
            shot("explosion", 20, lift: 4, blast) { e, p in
                e.addExplosion(at: over(p, 0.5))
                e.addCarWreckage(at: over(p, 0.5))
                e.addFire(at: over(p, 0.5), size: 1, life: 26)
            },
            shot("far", 160, lift: 6, fov: 40, [0.05, 0.25, 0.6, 1.2, 2.5, 4]) { e, p in e.addExplosion(at: over(p, 0.5)) },
            shot("fire", 7, lift: 1.4, [2, 2.07, 2.13, 2.2, 5, 12]) { e, p in e.addFire(at: over(p, 0.3), size: 1, life: 26) },
            shot("bomblets", 34, lift: 6, [0.05, 0.2, 0.5, 1, 2, 4, 7]) { e, p in
                for k in 0..<24 {
                    let a = Float(k) * 2.4, r = (Float(k) / 24).squareRoot() * 11
                    let q = ground(p.x + cos(a) * r, p.z + sin(a) * r)
                    e.addBombletBlast(at: over(q, 0.2), ground: q.y)
                }
            },
            shot("plasma", 7, [0.017, 0.05, 0.12, 0.3, 0.8]) { e, p in e.addPlasmaHit(at: over(p, 0.02), normal: float3(0, 1, 0)) },
            shot("landing", 18, lift: 2, [0.1, 0.4, 1, 2]) { e, p in e.addLandingDust(at: p, ground: p.y, radius: 3, strength: 1) },
            shot("smash", 24, lift: 3, [0.05, 0.15, 0.4, 0.9, 1.8]) { e, p in e.addSmash(at: over(p, 0.2), radius: 14) { ground($0.x, $0.z).y } },
            shot("melee", 10, lift: 2, [0.017, 0.05, 0.15, 0.35]) { e, p in e.addMeleeSparks(at: over(p, 2.5), dir: float3(0.8, 0.3, 0), size: 1) },
            shot("smoke", 9, lift: 1.4, [0.1, 0.5, 1]) { e, p in for _ in 0..<3 { e.addHitSmoke(at: over(p, 1.3), dir: float3(0.5, 0, 0.8), headshot: false) } },
            shot("rifle", 4, lift: 1.4, [0.017, 0.06, 0.15, 0.4]) { e, p in
                e.addMuzzleSmoke(at: over(p, 1.4), dir: float3(1, 0, 0), size: 0.1)
                e.addCasing(at: over(p, 1.4), vel: float3(0, 1.7, 2.4), length: 0.042, floor: p.y)
                e.addTracer(from: over(p, 1.4), to: over(p, 1.6) + float3(40, 0, -60))
            },
        ]
        // Strikes, close up, on a wall across from the eye, and on the ground.
        let mid = float3(-222.5, 0, -298), at = over(ground(mid.x, mid.z), 1.7)
        if let hit = world.raycast(origin: at, dir: normalize(float3(-228.5, at.y, -312) - at), maxT: 60) {
            let side = normalize(cross(hit.normal, float3(0, 1, 0)))
            let eye = hit.position + hit.normal * 1.7 + side * 1.1 + float3(0, 0.1, 0)
            for (name, s, tint) in [("stone", Effects.Surface.stone, float3(0.42, 0.24, 0.18)), ("metal", .metal, float3(0.34, 0.34, 0.35)), ("wood", .wood, float3(0.42, 0.30, 0.18)),
                                    ("glass", .glass, float3(0.6, 0.66, 0.66)), ("stone50", .stone, float3(0.62, 0.59, 0.54))] {
                list.append(Shot(name: "hit_" + name, eye: eye, target: hit.position, fov: 50, times: [0.017, 0.05, 0.1, 0.2, 0.4, 0.9]) { e, _ in
                    e.surfaceAt = { _, _, _ in (s, tint) }
                    for k in 0..<3 {
                        e.addImpact(at: hit.position + side * (Float(k) * 0.28 - 0.28) + float3(0, Float(k % 2) * 0.12, 0), normal: hit.normal, metal: s == .metal, size: name == "stone50" ? 0.12 : 0.055)
                    }
                })
            }
        }
        for (name, s, tint) in [("earth", Effects.Surface.earth, float3(0.31, 0.24, 0.17)), ("water", .water, float3(0.5, 0.55, 0.55)), ("road", .stone, float3(0.24, 0.235, 0.23))] {
            list.append(shot("hit_" + name, 5, lift: 0.4, fov: 40, [0.017, 0.05, 0.1, 0.2, 0.4, 0.9]) { e, p in
                e.surfaceAt = { _, _, _ in (s, tint) }
                e.addImpact(at: p, normal: float3(0, 1, 0), metal: false)
                e.addImpact(at: p + float3(0.7, 0, 0.4), normal: float3(0, 1, 0), metal: false, size: 0.12)
            })
        }

        for key in weathers {
            map.setWeather(Weather(key: key))
            renderer.apply(environment: map.environment, area: map.playArea)
            for s in list where only == nil || only!.split(separator: ",").contains(where: { s.name.contains($0) }) {
                let sky = WeatherFX()
                simRandom.state = 5
                let effects = Effects()
                effects.seenFrom = s.eye
                game.findBarrels()
                effects.surfaceAt = game.effects.surfaceAt
                effects.groundAt = game.effects.groundAt
                let (yaw, pitch) = FrameBench.look(from: s.eye, at: s.target)
                let right = float3(view: yaw, axis: 0, pitch: pitch), up = float3(view: yaw, axis: 1, pitch: pitch)
                let frame = RenderFrame()
                func build(_ dt: Float, _ time: Float) {
                    frame.reset()
                    frame.eye = s.eye
                    frame.yaw = yaw
                    frame.pitch = pitch
                    frame.fovY = s.fov * .pi / 180
                    frame.time = time
                    frame.exposure = map.environment.exposure
                    sky.build(into: frame, environment: map.environment, world: world, city: map.city, eye: s.eye, dt: dt)
                    effects.build(into: frame, eye: s.eye, right: right, up: up)
                }
                for k in 0..<6 { build(1 / 60, 3 + Float(k) / 60) }
                FrameBench.settle(renderer, frame, width: w, height: h, maxFrames: 400)
                func draw() -> Double {
                    renderer.ui.begin(size: float2(Float(w), Float(h)))
                    guard let cb = renderer.render(frame: frame, width: w, height: h) else { return 0 }
                    cb.commit()
                    cb.waitUntilCompleted()
                    if let e = cb.error { print("\(s.name): \(e.localizedDescription)") }
                    return (cb.gpuEndTime - cb.gpuStartTime) * 1000
                }
                let bare = (0..<10).map { _ in draw() }.sorted()[5]
                var unused = false
                s.make(effects, &unused)
                var t: Float = 0
                for (k, moment) in s.times.enumerated() {
                    while t < moment - 0.001 {
                        effects.update(dt: 1 / 60)
                        t += 1 / 60
                        build(1 / 60, 3.1 + t)
                        if moment - t < 0.1 { _ = draw() }
                    }
                    // (With the effects and without, turn about: what else the GPU is doing falls on both alike.)
                    let effectsNow = frame.fx
                    var gpu: [Double] = [], more: [Double] = []
                    for _ in 0..<16 {
                        frame.fx = EffectFrame()
                        let without = draw()
                        frame.fx = effectsNow
                        gpu.append(draw())
                        more.append(gpu.last! - without)
                    }
                    gpu.sort()
                    more.sort()
                    renderer.savePNG(to: "\(directory)/\(s.name)_\(key)_\(k).png")
                    print(String(format: "%@ %@ %.2f s  GPU %.2f ms (effects %.2f; the bare street %.2f)  %d soft %d sharp %d chips %d marks", s.name.padding(toLength: 12, withPad: " ", startingAt: 0), key, moment, gpu[8], more[8], bare,
                                 frame.fx.soft.count, frame.fx.sharp.count, frame.fx.chips.reduce(0) { $0 + $1.count }, frame.fx.marks.count))
                }
            }
        }
    }
}
