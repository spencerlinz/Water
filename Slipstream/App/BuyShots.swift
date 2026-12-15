import Foundation
import Metal
import simd

/// `--buy-shots <dir>`: the buy center without a window, in a charge match, a battle royale (on Austin, with mechs) and a territory match:
/// the supplies, and the gunsmith with each part chosen and a sight under the pointer; and Mech Killstreak's: the marks of
/// a mech's upgrades at a station, and while out (`--buy-shots <dir> killstreak` for those alone).
enum BuyShots {
    static func run(directory: String, only: String? = nil) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        killstreak(directory, device, renderer)
        guard only != "killstreak" else { return }
        // (Austin for the battle royale: the map with mechs, so they are on sale.)
        for id in [MapID.saltline, .zarichne, .austin] {
            let map = GameMap(id: id)
            let royale = id == .austin
            if royale && map.royale == nil { map.royale = RoyaleSim.makeTestLayout(map) }
            let items = MapBuilder.buildGeometry(map: map, renderer: renderer)
            let game = Game(map: map)
            if royale {
                game.setupRoyale(player: CharacterRoster.fallback, squads: 4, size: 3, seed: 3, pace: 0.6)
            } else {
                game.settings.setBotCount(2, team: .attackers)
                game.settings.setBotCount(2, team: .defenders)
                game.setupTeams(player: CharacterRoster.fallback, name: "Tester")
                game.startMatch()
            }
            let presenter = Presenter(game: game, renderer: renderer, staticItems: items)
            let hud = HUD(game: game)
            hud.inputName = { InputCode.label(ControlSettings().keyboardCode($0)) }
            let center = BuyCenter(game: game, hud: hud, presenter: presenter, renderer: renderer)
            let p = game.player!
            let frame = RenderFrame()
            let name = royale ? "royale" : game.mode == .territory ? "territory" : "charge"
            if royale {
                p.kit.aboard = false
                p.pos = float3(0, game.world.groundHeight(at: float3(0, 60, 0)), 0)
                p.equip(.carbine, mag: 30, reserve: 90)
                p.equip(.pistol, mag: 12, reserve: 24)
                p.slot = 0
                p.money = 5000
            } else if game.mode == .territory {
                game.buy(1)
                game.equip(p)
                p.money = 1650
            } else {
                p.money = 6400
                game.phase = .freeze
                game.buy(1)
            }
            func snap(_ shot: String, pointing area: String? = nil) {
                for k in 0..<3 {
                    // The areas are where the last frame drew them: point once they have been drawn.
                    if k == 1, let area = area, let r = center.rects[area] { center.mouse = float2(r.x + r.z * 0.5, r.y + r.w * 0.5) }
                    center.sync(open: true, dt: 1 / 60)
                    presenter.showcases = center.showcases()
                    presenter.modelShowcases = center.modelShowcases()
                    presenter.mechShowcases = center.mechShowcases()
                    presenter.suitShowcases = center.suitShowcases()
                    presenter.buildFrame(frame, dt: 1 / 60)
                    renderer.ui.begin(size: UIAudit.ui(1600, 900))
                    hud.draw(renderer.ui, dt: 1 / 60, cameraYaw: frame.yaw)
                    center.draw(renderer.ui)
                    if let cb = renderer.render(frame: frame, width: UIAudit.pixels(1600, 900).w, height: UIAudit.pixels(1600, 900).h) {
                        cb.commit()
                        cb.waitUntilCompleted()
                    }
                }
                let path = "\(directory)/buy_\(name)_\(shot).png"
                renderer.savePNG(to: path)
                print("saved \(path)")
            }
            hud.showBuy = true
            center.state.tab = .supplies
            snap("supplies", pointing: "supply 2")
            if royale {
                // A plate, a heal and the mech, each large in the detail panel.
                snap("supplies_plate", pointing: "supply \(RoyaleShopItem.betterPlate.rawValue)")
                snap("supplies_medpack", pointing: "supply \(RoyaleShopItem.medpack.rawValue)")
                snap("supplies_mech", pointing: "supply \(RoyaleShopItem.mech.rawValue)")
                snap("supplies_suit", pointing: "supply \(RoyaleShopItem.antiMechSuit.rawValue)")
                snap("supplies_launcher", pointing: "supply \(RoyaleShopItem.rocketLauncher.rawValue)")
                snap("supplies_station", pointing: "supply \(RoyaleShopItem.mobileStation.rawValue)")
                // Their own mech standing: pointing at its kind shows it large with its upgrades marked on it, and a mark
                // pointed at lights its line.
                for kind in [Mech.Kind.standard, .anvil] {
                    let own = Mech(id: 900 + Int(kind.rawValue), owner: p.id, squad: p.squad, at: p.pos + float3(30, 0, 0), yaw: 0, kind: kind)
                    own.dropT = 0
                    own.features.insert(.boost)
                    own.health = own.maxHealth * 0.7
                    game.mechs.append(own)
                    let code = kind == .anvil ? RoyaleShopItem.anvil.rawValue : RoyaleShopItem.mech.rawValue
                    let tag = kind == .anvil ? "anvil" : "mech"
                    center.mouse = float2(-1, -1)
                    snap("supplies_\(tag)_owned", pointing: "supply \(code)")
                    snap("supplies_\(tag)_owned_rockets", pointing: "mech part \(Mech.Features.rockets.rawValue)")
                    game.mechs.removeAll()
                }
            }
            center.state.tab = .gunsmith
            center.state.part = .sight
            center.mouse = float2(-1, -1)
            snap("gunsmith")
            snap("gunsmith_hover_2x", pointing: "option SIGHT \(Sight.redDot2x.rawValue)")
            snap("gunsmith_hover_digital", pointing: "option SIGHT \(Sight.digital.rawValue)")
            game.buy(Game.modCode(slot: 0, part: .sight, value: Int(Sight.holo.rawValue)))
            game.buy(Game.modCode(slot: 0, part: .magazine, value: 1))
            center.state.part = .barrel
            snap("gunsmith_barrel", pointing: "option BARREL 1")
            if !royale && game.mode != .territory {
                // A P9 to work on, if they came without one: its sights, the digital among them.
                if !p.hasSidearm { p.give(.pistol, draw: false) }
                center.state.slot = 1
                center.state.part = .sight
                snap("gunsmith_sidearm", pointing: "option SIGHT \(Sight.redDot.rawValue)")
                snap("gunsmith_sidearm_digital", pointing: "option SIGHT \(Sight.digital.rawValue)")
                // A FAL and then the marksman rifle in hand: the digital scope among their sights.
                for (kind, label) in [(WeaponKind.fal, "fal"), (.marksman, "marksman")] {
                    p.give(kind, draw: true)
                    p.mods[0] = GunMods()
                    center.state.slot = 0
                    center.state.part = .sight
                    center.mouse = float2(-1, -1)
                    snap("gunsmith_\(label)_digitalScope", pointing: "option SIGHT \(Sight.digitalScope.rawValue)")
                }
            }
        }
    }

    /// Mech Killstreak: at a station from the cockpit, a squadmate to buy back; on the tide; and out, watching, the
    /// prompt to buy and then the upgrades.
    private static func killstreak(_ directory: String, _ device: MTLDevice, _ renderer: Renderer) {
        let map = GameMap(id: .austinKillstreak)
        let items = MapBuilder.buildGeometry(map: map, renderer: renderer)
        let game = Game(map: map)
        game.settings.killstreakMech = Killstreak.index(of: .cleric)
        game.setupRoyale(player: CharacterRoster.fallback, size: 3, players: 12, seed: 31, skill: 0.7)
        guard let r = game.royale, let k = r.killstreak, let p = game.player, let st = r.stations.first, let m = game.mech(piloting: p) else { return }
        let presenter = Presenter(game: game, renderer: renderer, staticItems: items)
        let hud = HUD(game: game)
        hud.inputName = { InputCode.label(ControlSettings().keyboardCode($0)) }
        let center = BuyCenter(game: game, hud: hud, presenter: presenter, renderer: renderer)
        let frame = RenderFrame()
        func snap(_ shot: String, shop: Bool = true, pointing area: String? = nil) {
            hud.showBuy = shop
            center.mouse = float2(-1, -1)
            for i in 0..<4 {
                if i == 1, let area, let at = center.rects[area] { center.mouse = float2(at.x + at.z * 0.5, at.y + at.w * 0.5) }
                center.sync(open: shop, dt: 1 / 60)
                presenter.showcases = shop ? center.showcases() : []
                presenter.modelShowcases = shop ? center.modelShowcases() : []
                presenter.mechShowcases = shop ? center.mechShowcases() : []
                presenter.suitShowcases = shop ? center.suitShowcases() : []
                presenter.buildFrame(frame, dt: 1 / 60)
                renderer.ui.begin(size: UIAudit.ui(1600, 900))
                hud.draw(renderer.ui, dt: 1 / 60, cameraYaw: frame.yaw)
                if shop { center.draw(renderer.ui) }
                if let cb = renderer.render(frame: frame, width: UIAudit.pixels(1600, 900).w, height: UIAudit.pixels(1600, 900).h) {
                    cb.commit()
                    cb.waitUntilCompleted()
                }
            }
            let path = "\(directory)/killstreak_\(shot).png"
            renderer.savePNG(to: path)
            print("saved \(path)")
        }
        func step(_ seconds: Float) {
            var t: Float = 0
            while t < seconds {
                game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: p.yaw, pitch: 0))
                presenter.buildFrame(frame, dt: 1 / 60)
                t += 1 / 60
            }
        }
        snap("opening", shop: false)
        k.opening = 0
        // At a station, a squadmate down, some of it bought.
        let at = float3(st.pos.x + 10, game.mechGround(float3(st.pos.x + 10, st.pos.y + 3, st.pos.z)), st.pos.z)
        m.pos = at
        p.pos = at
        p.money = 14_000
        for (f, times) in [(Mech.Features.bubble, 1), (.cannon, 2), (.armor, 1)] { for _ in 0..<times { game.fitNextMark(m, f) } }
        game.noteKillstreakUpgrade(p, m)
        if let mate = game.soldiers.first(where: { $0.squad == p.squad && $0 !== p }), let mm = game.mech(piloting: mate) { game.wreckMech(mm, by: nil) }
        snap("station", pointing: "supply \(RoyaleShopItem.cleric.rawValue)")
        snap("station_spear", pointing: "mech row \(Mech.Features.armor.rawValue)")
        for (kind, label) in [(Mech.Kind.standard, "mech"), (.anvil, "anvil"), (.sylvara, "sylvara"), (.phasm, "phasm")] {
            // The same for each other kind, stood in its place.
            let mine = game.mech(piloting: p)
            game.mechs.removeAll { $0 === mine }
            p.mechID = nil
            let other = Mech(id: 800 + Int(kind.rawValue), owner: p.id, squad: p.squad, at: at, yaw: 0, kind: kind)
            other.dropT = 0
            other.health = other.maxHealth
            game.mechs.append(other)
            game.boardMech(p, other)
            other.embarkT = 1
            other.tide = kind == .anvil
            snap("station_\(label)")
        }
        // Out, with the squad standing, its streak past the tidemark.
        k.picks[p.id] = .cleric
        k.streak = [16, 3, 11, 7]
        k.best = [16, 5, 11, 12]
        k.marked = [p.squad]
        k.riding = [2]
        if let mine = game.mech(piloting: p) { game.wreckMech(mine, by: game.soldiers.first { $0.squad == 1 && $0.alive }) }
        step(3)
        snap("out", shop: false)
        snap("out_garage")
        for s in game.soldiers where s.squad == p.squad { if let mm = game.mech(piloting: s) { game.wreckMech(mm, by: game.soldiers.first { $0.squad == 1 && $0.alive }) } }
        step(1)
        snap("wiped", shop: false)
        step(Killstreak.wipeRespawnTime - 0.8)
        snap("back_on_the_tide", shop: false)
    }
}
