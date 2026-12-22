import Foundation
import Metal
import simd

/// `--street-light-shots <dir>`: street lights giving way to a mech (`GameStreetLights.swift`), on Mech Killstreak's Austin,
/// rendered with no window. A mech walks into a street light, a two-armed one, an old lamp post, a traffic signal's pole
/// and its arm, and runs into a street light: each as it bows, as it bends, as it falls and lying down, from the pilot's
/// own view (`NN_name_pilot_*.png`) and from the ground to one side (`NN_name_ground_*.png`); one only brushed, left bent;
/// and a strip of one going over, a frame at a time (`strip_*.png`).
enum StreetLightShots {
    static func run(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let map = GameMap(id: .austinKillstreak)
        if let w = Weather.forced { map.setWeather(w) }   // (`--weather night`: a lamp goes out as it falls.)
        let items = MapBuilder.buildGeometry(map: map, renderer: renderer)
        let game = Game(map: map)
        simRandom.state = 8
        game.settings.killstreakMech = Killstreak.index(of: .anvil)
        game.setupRoyale(player: CharacterRoster.fallback, size: 3, players: 12, seed: 31, skill: 0.7)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: items)
        let frame = RenderFrame()
        guard let k = game.royale?.killstreak, let me = game.player, let city = map.city, let field = city.structure?.lights, let ws = renderer.worldStream else { return }
        let waitStart = Date()
        while map.world.shots == nil && Date().timeIntervalSince(waitStart) < 90 { Thread.sleep(forTimeInterval: 0.05) }
        let dt: Float = 1 / 60
        for v in game.soldiers where v !== me { v.brain = nil }
        me.brain = nil
        while k.opening > 0 { game.update(dt: dt, playerCmd: UserCmd(yaw: me.yaw, pitch: 0)) }
        guard let mech = game.mech(piloting: me) else { return }
        for m in game.mechs where m !== mech { m.pos = float3(2000, 0, 2000) }
        let W = 1280, H = 720
        var shot = 0

        /// Draws what there is, from `camera`, or with none from where the pilot sees it.
        func render(_ camera: (eye: float3, at: float3)?, dt: Float) {
            presenter.buildFrame(frame, dt: dt)
            if let camera {
                frame.vmItems.removeAll()
                frame.vmSkins.removeAll()
                frame.vmParticles.removeAll()
                frame.eye = camera.eye
                (frame.yaw, frame.pitch) = FrameBench.look(from: camera.eye, at: camera.at)
                frame.roll = 0
                let view = float4x4.lookAt(eye: camera.eye, target: camera.eye + viewForward(yaw: frame.yaw, pitch: frame.pitch), up: float3(0, 1, 0))
                frame.particles.removeAll()
                frame.lights.removeAll()
                game.effects.build(into: frame, eye: camera.eye, right: float3(view.columns.0.x, view.columns.1.x, view.columns.2.x),
                                   up: float3(view.columns.0.y, view.columns.1.y, view.columns.2.y))
            }
            frame.debris = game.collapseDebrisVertices()
            renderer.ui.begin(size: float2(Float(W), Float(H)))
            guard let cb = renderer.render(frame: frame, width: W, height: H) else { return }
            cb.commit()
            cb.waitUntilCompleted()
        }
        func settle(_ camera: (eye: float3, at: float3)?) {
            var calm = 0
            for _ in 0..<900 {
                render(camera, dt: 0)
                if ws.isSettled && ws.stats.fallbacks == 0 { calm += 1 } else { calm = 0 }
                if calm >= 4 { return }
                Thread.sleep(forTimeInterval: 0.002)
            }
        }
        func save(_ name: String) {
            let path = "\(directory)/\(name).png"
            renderer.savePNG(to: path)
            print("saved \(path)")
        }
        func tick(_ cmd: UserCmd) {
            mech.health = mech.spec.maxHealth
            game.update(dt: dt, playerCmd: cmd)
        }

        func arms(_ l: StreetLight) -> Int {
            let across = simd_length(l.arm) > 0.1 ? simd_normalize(l.arm) : float2(1, 0)
            var n = Set<Int>()
            for b in city.boxes where PartID.id(b.part) == l.part && PartID.isRider(b.part) && b.min.y > l.foot.y + l.height * 0.6 {
                let a = simd_dot(float2(b.center.x - l.foot.x, b.center.z - l.foot.z), across)
                if a > 0.4 { n.insert(1) }
                if a < -0.4 { n.insert(-1) }
            }
            return n.count
        }

        /// One light walked into: `out` along its arm, `aside` of it.
        func scene(_ name: String, pick: (StreetLight) -> Bool, out: Float = 0, aside: Float = 0, run: Bool = false, strip: Bool = false, skip: Int = 0) {
            var left = skip
            for l in field.all where pick(l) && !map.world.damage.current.down.contains(l.part) {
                let target = float2(l.foot.x, l.foot.z) + l.arm * out
                guard let (from, way) = StreetLightTest.approach(game, l, at: target, aside: aside, spec: mech.spec, before: 22, past: 20,
                                                                 along: out > 0 ? { abs(simd_dot($0, simd_normalize(l.arm))) < 0.1 } : nil) else { continue }
                let mid = float3(l.foot.x, city.heightAt(l.foot.x, l.foot.z), l.foot.z)
                // From the ground to one side of it, where all of it can be seen from, standing and lying, with nothing
                // parked or stacked in between.
                let side = float3(-way.y, 0, way.x), on = float3(way.x, 0, way.y)
                var ground: (eye: float3, at: float3)?
                for (s, f) in [(Float(11), Float(4)), (-11, 4), (12, 1), (-12, 1), (9, 8), (-9, 8), (14, 5), (-14, 5)] where ground == nil {
                    var e = mid + side * s + on * f
                    e.y = city.heightAt(e.x, e.z) + 1.7
                    let toward = simd_normalize(float3(e.x - mid.x, 0, e.z - mid.z))
                    if [(0, 0.5), (0, 2), (0, 5), (2, 0.5), (4, 0.4), (6, 0.4), (-4, 2), (-8, 4)].allSatisfy({ (a: Float, y: Float) in
                        var q = mid + on * a + toward * 0.7
                        q.y = city.heightAt(q.x, q.z) + y
                        return map.world.lineOfSight(e, q)
                    }) { ground = (e, mid + on * 2 + float3(0, 2.6, 0)) }
                }
                guard let ground else { continue }
                if left > 0 {
                    left -= 1
                    continue
                }
                mech.pos = from
                mech.vel = .zero
                mech.yaw = atan2(-way.x, -way.y)
                mech.legYaw = mech.yaw
                me.yaw = mech.yaw
                me.pitch = -0.15
                var cmd = UserCmd(yaw: mech.yaw, pitch: -0.15)
                for _ in 0..<20 { tick(cmd) }
                mech.pos = from
                settle(ground)
                settle(nil)
                shot += 1
                let id = String(format: "%02d_%@", shot, name)
                func both(_ what: String) {
                    render(ground, dt: 0)
                    save("\(id)_ground_\(what)")
                    render(nil, dt: 0)
                    save("\(id)_pilot_\(what)")
                }
                print("\(id): a \(l.kind) at (\(l.foot.x), \(l.foot.y), \(l.foot.z)), walked at from \(from) along \(way)")
                cmd.forward = 1
                cmd.sprint = run
                var seen = Set<String>()
                func once(_ what: String) { if seen.insert(what).inserted { both(what) } }
                let key = field.light(ofPart: l.part)!
                var after = 0, stripN = 0
                for _ in 0..<360 {
                    tick(cmd)
                    let b = game.streetLights.bent[key]
                    if strip, b != nil, stripN < 54 {
                        render(ground, dt: 0)
                        if stripN % 3 == 0 { renderer.savePNG(to: "\(directory)/strip_\(name)_\(String(format: "%02d", stripN)).png") }
                        stripN += 1
                    }
                    render(nil, dt: dt)
                    if let b {
                        let lean = simd_length(b.lean)
                        switch b.phase {
                        case .standing:
                            if lean > 0.1 { once("1_bows") }
                            if lean > 0.5 { once("2_bends") }
                        case .falling:
                            if b.tilt > 1.15 && !b.landed { once("3_falls") }
                        case .down:
                            after += 1
                            if after == 6 { once("4_lands") }
                            if after == 45 { once("5_down") }
                        }
                    }
                    let at = float2(mech.pos.x, mech.pos.z)
                    if simd_dot(at - float2(l.foot.x, l.foot.z), way) > 17 { cmd.forward = 0 }
                    if simd_dot(at - float2(from.x, from.z), way) > 41 || after > 60 { break }
                }
                cmd.forward = 0
                for _ in 0..<60 { tick(cmd) }
                both("6_after")
                if let b = game.streetLights.bent[key] {
                    print("    \(b.phase), \(b.phase == .standing ? simd_length(b.lean) : b.tilt) radians over, \(b.snapped ? "snapped" : "folded")")
                } else { print("    stands") }
                return
            }
            print("no \(name) with room to walk at it")
        }
        scene("lamp", pick: { $0.kind == .lamp && arms($0) == 1 }, strip: true)
        scene("double_lamp", pick: { $0.kind == .lamp && arms($0) == 2 })
        scene("post", pick: { $0.kind == .post })
        scene("signal", pick: { $0.kind == .signal }, strip: true)
        scene("signal_arm", pick: { $0.kind == .signal }, out: 0.75)
        scene("lamp_aside", pick: { $0.kind == .lamp && arms($0) == 1 }, aside: 2.5, skip: 1)
        scene("lamp_running", pick: { $0.kind == .lamp && arms($0) == 1 }, run: true, skip: 2)
        scene("lamp_brushed", pick: { $0.kind == .lamp && arms($0) == 1 }, aside: 3.45, skip: 3)
    }
}
