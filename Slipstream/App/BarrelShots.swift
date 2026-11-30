import Foundation
import Metal
import simd

/// `--barrel-shots <dir>`: a plain barrel on Saltline close up, shot with real bullets: standing; dented by a few AK
/// rounds, with their holes; tipping over from a FAL round high on it, and lying on its side; rolled by a round
/// across it; and a red barrel dented by two rounds. Each from a camera a couple of metres off, without the HUD.
enum BarrelShots {
    static func run(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let map = GameMap(id: .saltline)
        let items = MapBuilder.buildGeometry(map: map, renderer: renderer)
        let game = Game(map: map)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: items)
        let frame = RenderFrame()
        game.setupTeams(player: CharacterRoster.fallback, name: "You")
        game.startMatch()
        game.phase = .live
        game.timeLeft = Game.roundTime
        let me = game.player!
        for s in game.soldiers where s !== me {
            s.brain = nil
            s.pos = float3(0, -60, 0)
        }
        let dt: Float = 1 / 60
        func ground(_ p: float3) -> float3 { float3(p.x, game.world.groundHeight(at: p + float3(0, 2, 0)), p.z) }

        // A plain barrel with open ground beyond it, seen from a few metres the other way.
        var pick: (k: Int, d: float3, eye: float3)?
        for k in game.barrels.indices where pick == nil && !game.barrels[k].explosive {
            let b = game.barrels[k].box
            for a in 0..<16 {
                let ang = Float(a) / 16 * 2 * .pi
                let d = float3(cos(ang), 0, sin(ang))
                // (From past its own footprint: its own collision is there.)
                let clear = (3...7).allSatisfy { step in
                    let o = d * (Float(step) * 0.3)
                    return !game.world.overlaps(AABB(min: b.min + o + float3(0.02, 0.12, 0.02), max: b.max + o - float3(0.02, 0.02, 0.02)))
                }
                guard clear else { continue }
                let stand = ground(b.center - d * 2.6)
                let eye = stand + float3(0, 1.45, 0)
                guard abs(stand.y - b.min.y) < 0.4, game.world.lineOfSight(eye, b.center - d * 0.4) else { continue }
                pick = (k, d, eye)
                break
            }
        }
        guard let (k, d, eye) = pick else {
            print("no plain barrel with room round it")
            return
        }
        me.pos = eye - float3(0, Body.standEye, 0)

        func look(from: float3, at target: float3) {
            let to = normalize(target - from)
            frame.eye = from
            frame.yaw = atan2(-to.x, -to.z)
            frame.pitch = asin(to.y)
            frame.fovY = 0.75
        }
        func render(_ name: String, from: float3? = nil, at target: float3? = nil) {
            presenter.buildFrame(frame, dt: dt)
            frame.vmItems.removeAll()
            frame.vmSkins.removeAll()
            look(from: from ?? eye, at: target ?? game.barrels[k].center)
            renderer.ui.begin(size: float2(1280, 800))
            if let cb = renderer.render(frame: frame, width: 1280, height: 800) {
                cb.commit()
                cb.waitUntilCompleted()
            }
            renderer.savePNG(to: "\(directory)/\(name).png")
            print("saved \(name)")
        }
        func step(_ frames: Int) {
            for _ in 0..<frames {
                game.update(dt: dt, playerCmd: UserCmd(yaw: me.yaw, pitch: me.pitch))
                presenter.buildFrame(frame, dt: dt)
            }
        }
        /// A real round from `weapon`, fired from the eye at a point on the barrel.
        func fire(_ weapon: WeaponKind, at point: float3) {
            me.pos = eye - float3(0, Body.standEye, 0)
            game.spawnBullet(me, WeaponDef.def(weapon), origin: eye, dir: normalize(point - eye), muzzle: eye, visual: false)
            step(4)
        }
        let b0 = game.barrels[k]
        let h = b0.box.max.y - b0.box.min.y
        let across = normalize(cross(d, float3(0, 1, 0)))
        func spot(_ height: Float, _ side: Float) -> float3 {
            let b = game.barrels[k]
            return float3(b.center.x, b.box.min.y + height, b.center.z) + across * side
        }
        step(10)
        render("1_standing")
        // A few AK rounds low and in the middle: dents and holes, and it slides a little.
        fire(.rifle, at: spot(h * 0.35, -0.1))
        fire(.rifle, at: spot(h * 0.5, 0.08))
        fire(.carbine, at: spot(h * 0.3, 0.12))
        fire(.heavyPistol, at: spot(h * 0.55, -0.12))
        step(60)
        let near = game.barrels[k].center - d * 1.1 + float3(0, 0.25, 0)
        render("2_dented_close", from: near)
        print(String(format: "dents: %@", game.barrels[k].dents.map { String(format: "%.1f cm", $0.depth * 100) }.joined(separator: ", ")))
        // A FAL round high on it: over it goes.
        fire(.fal, at: spot(h * 0.93, 0))
        step(10)
        render("3_tipping")
        step(80)
        print(String(format: "tipped %.0f degrees, lying %@", game.barrels[k].tilt * 180 / .pi, game.barrels[k].lying ? "yes" : "no"))
        render("4_on_its_side")
        let side = game.barrels[k].center - across * 2.2 + float3(0, 0.9, 0)
        render("5_on_its_side_from_the_side", from: side)
        // Rolled by a round across it.
        let start = game.barrels[k].center
        // From whichever side it can be seen from.
        let way = game.world.lineOfSight(start - across * 2.5 + float3(0, 0.25, 0), start - across * 0.5) ? across : -across
        let from = start - way * 2.5 + float3(0, 0.25, 0)
        me.pos = from - float3(0, Body.standEye, 0)
        game.spawnBullet(me, WeaponDef.def(.rifle), origin: from, dir: normalize(start - from), muzzle: from, visual: false)
        step(150)
        print(String(format: "rolled %.2f m", length(game.barrels[k].center - start)))
        render("6_rolled", from: game.barrels[k].center - d * 2.2 + float3(0, 1.1, 0))

        // A red barrel with two rounds in it.
        if let r = game.barrels.indices.first(where: { game.barrels[$0].explosive }) {
            let c = game.barrels[r].center
            for a in 0..<16 {
                let ang = Float(a) / 16 * 2 * .pi
                let q = c + float3(cos(ang), 0, sin(ang)) * 1.6 + float3(0, 0.4, 0)
                guard game.world.lineOfSight(q, c + normalize(q - c) * 0.5) else { continue }
                me.pos = q - float3(0, Body.standEye, 0)
                game.spawnBullet(me, WeaponDef.def(.rifle), origin: q, dir: normalize(c + float3(0, 0.1, 0) - q), muzzle: q, visual: false)
                step(4)
                let sideways = normalize(cross(normalize(c - q), float3(0, 1, 0))) * 0.12
                game.spawnBullet(me, WeaponDef.def(.fal), origin: q, dir: normalize(c - float3(0, 0.12, 0) + sideways - q), muzzle: q, visual: false)
                step(30)
                render("7_red_barrel_two_rounds", from: c + (q - c) * 0.7 + float3(0, 0.1, 0), at: c)
                print("red barrel: \(game.barrels[r].hits) hits, \(game.barrels[r].dents.count) dents, \(game.barrels[r].blown ? "gone up" : "standing")")
                break
            }
        }
    }
}
