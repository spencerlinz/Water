import Foundation
import Metal
import simd

/// `--buy-shots <dir>`: the buy center without a window, in a charge match, a battle royale (on Austin, with mechs) and a territory match:
/// the supplies, and the gunsmith with each part chosen and a sight under the pointer.
enum BuyShots {
    static func run(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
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
                    renderer.ui.begin(size: float2(1600, 900))
                    hud.draw(renderer.ui, dt: 1 / 60, cameraYaw: frame.yaw)
                    center.draw(renderer.ui)
                    if let cb = renderer.render(frame: frame, width: 1600, height: 900) {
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
}
