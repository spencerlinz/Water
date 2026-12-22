import Foundation
import Metal
import simd

/// `--glass-shots <dir>`: windows of a house, a shop and an apartment block whole, just shot and broken, from the street
/// and from the room; and PHASM on its way up the walls of houses, over their windows.
enum GlassShots {
    static func run(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let map = GameMap(id: .austin)
        let items = MapBuilder.buildGeometry(map: map, renderer: renderer)
        let game = Game(map: map)
        simRandom.state = 5
        game.setupRoyale(player: CharacterRoster.fallback, players: 30, seed: 5)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: items)
        let frame = RenderFrame()
        guard let r = game.royale, let me = game.player, let ws = renderer.worldStream, let f = map.world.glass, let set = map.city?.facades,
              let st = map.city?.structure else { return }
        while map.world.shots == nil { Thread.sleep(forTimeInterval: 0.05) }
        for s in game.soldiers where s.kit.aboard { game.leaveShip(s, r) }
        r.phase = .live
        for s in game.soldiers where s !== me { s.brain = nil; s.pos = float3(5000, 0, 5000); if s.npc { s.alive = false } }
        me.brain = nil
        me.pos = float3(5000, 0, 5000)
        func render() {
            presenter.buildFrame(frame, dt: 1 / 60)
            renderer.ui.begin(size: float2(1600, 900))
            if let cb = renderer.render(frame: frame, width: 1600, height: 900) { cb.commit(); cb.waitUntilCompleted() }
        }
        func settle() {
            var calm = 0
            for _ in 0..<900 {
                render()
                if ws.isSettled && ws.stats.fallbacks == 0 { calm += 1 } else { calm = 0 }
                if calm >= 4 { return }
                Thread.sleep(forTimeInterval: 0.002)
            }
        }
        func save(_ n: String) { renderer.savePNG(to: "\(directory)/\(n).png"); print("saved \(n)") }
        func tick(_ n: Int, _ c: UserCmd? = nil) {
            for _ in 0..<n {
                r.radius = 1e5
                r.time = Swift.min(r.time, 60)
                game.update(dt: 1 / 60, playerCmd: c ?? UserCmd(yaw: me.yaw, pitch: me.pitch))
            }
        }
        let ks = set.pieces.filter { $0.module.windowUnit != nil }
        func find(_ mods: [FacadeModule]) -> Int? {
            ks.indices.first { k in
                let p = f.panes[k]
                guard mods.contains(ks[k].module), p.origin.y - map.world.groundHeight(at: p.origin + p.face.out + float3(0, 0.3, 0)) < 1.5 else { return false }
                return map.world.shotCast(origin: p.middle + p.face.out * 0.3, dir: p.face.out, maxT: 9) == nil
                    && map.world.shotCast(origin: p.middle, dir: -p.face.out, maxT: 2.6) == nil
            }
        }
        for (name, mods) in [("house", [FacadeModule.house66, .house31, .houseSlide]), ("apartment", [.apt22, .apt66, .apt11]), ("shop", [.shopTimber, .shopTimber3, .shopSlim]),
                             ("office", [.officeSlide, .officeHopper, .officeSteel])] {
            guard let k = find(mods) else { print("no \(name)"); continue }
            let p = f.panes[k]
            game.resetGlass()
            me.pos = p.origin + p.face.out * 6 + p.face.right * 5
            let back = Swift.max(2.6, p.width * 1.5)
            let street = DirectedCamera(eye: p.middle + p.face.out * back + p.face.right * 0.8 + float3(0, 0.1, 0), target: p.middle, fov: 60)
            presenter.directedCamera = street
            settle()
            save("\(name)_1_whole")
            game.glassStruck(from: p.middle + p.face.out * 3, dir: -p.face.out, len: 5)
            for i in 0..<3 {
                tick(i == 0 ? 2 : 6)
                for _ in 0..<2 { render() }
                save("\(name)_\(2 + i)_shot")
            }
            tick(150)
            settle()
            save("\(name)_5_broken")
            presenter.directedCamera = DirectedCamera(eye: p.middle - p.face.out * 2.3 + float3(0, 0.15, 0), target: p.middle, fov: 65)
            settle()
            save("\(name)_6_from_room")
        }
        // PHASM over the windows of three houses.
        game.resetGlass()
        let m = Mech(id: 77, owner: me.id, squad: me.squad, at: .zero, yaw: 0, kind: .phasm)
        m.dropT = 0
        m.features = .all
        m.health = m.spec.maxHealth
        game.mechs = [m]
        me.alive = true
        me.mechID = m.id
        m.pilot = me.id
        m.embarkT = 1
        var done = 0
        var tried = Set<Int32>()
        for k in ks.indices where done < 4 {
            let p = f.panes[k]
            guard [.house66, .house31, .houseSlide, .apt22, .apt66].contains(ks[k].module), let b = st.building(at: p.middle, margin: 0.5), tried.insert(b).inserted else { continue }
            let bd = st.buildings[Int(b)]
            let stand = p.origin + p.face.out * 6, g = game.mechGround(stand + float3(0, 1, 0))
            // (In the open: no trees between it and who is looking.)
            var trees = false
            let mid = p.middle + (p.face.out + p.face.right * 0.6) * 6
            map.world.eachSolidIndex(x0: mid.x - 11, x1: mid.x + 11, z0: mid.z - 11, z1: mid.z + 11) { if map.world.solidTags[$0] == SolidTag.tree { trees = true } }
            guard !trees, p.origin.y - bd.base < 1.3, bd.roofTop - bd.base > 5.5, !game.mechBlocked(float3(stand.x, g, stand.z), m.spec),
                  map.world.shotCast(origin: p.middle + p.face.out * 0.3, dir: normalize(p.face.out + p.face.right * 0.6 + float3(0, 0.25, 0)), maxT: 16) == nil else { continue }
            m.pos = float3(stand.x, g, stand.z)
            m.vel = .zero
            m.phasm = PhasmState()
            m.yaw = atan2(p.face.out.x, p.face.out.z)
            var c = UserCmd(yaw: m.yaw, pitch: 0)
            c.crouch = true
            c.forward = 1
            tick(20, c)
            for i in 0..<240 where m.pos.y - bd.base < 2.6 { _ = i; tick(1, c) }
            guard m.clinging else { continue }
            done += 1
            presenter.directedCamera = DirectedCamera(eye: p.middle + (p.face.out + p.face.right * 0.6) * 12 + float3(0, 4, 0), target: m.pos + p.face.out, fov: 50)
            settle()
            tick(1, c)
            render()
            save("phasm_\(done)_low")
            tick(18, c)
            render()
            save("phasm_\(done)_higher")
        }
    }
}
