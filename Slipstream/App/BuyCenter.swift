import AppKit
import Carbon.HIToolbox
import simd

/// The buy center: what a buy station, the buy zone or (in a territory match) the class list opens. Two pages: the
/// supplies (guns, armour, grenades, heals; in a territory match the classes), and the gunsmith, where the gun is
/// shown large with its parts marked on it, and each part is chosen and worked on. At a royale station, the player's
/// own mech is upgraded the same way, in the panel beside the supplies: it opens on it, large with each upgrade marked
/// where it goes on it (`drawMechDetail`), and pointing at its kind shows it again. It is played with the mouse (the
/// pointer is freed while it is open), the number keys, or a controller's d-pad, A, B and bumpers.
struct BuyCenterState {
    enum Tab { case supplies, gunsmith }
    var tab = Tab.supplies
    /// Downpour's supplies come in pages: the weapons, the gear, the mech (`Game.downpourPage`).
    var page = 0
    /// The gun being worked on: 0 the main gun, 1 the sidearm.
    var slot = 0
    var part = GunPart.sight
    var time: Float = 0
    var open = false
    /// The option the pointer or the focus is on, shown on the gun and in its numbers before it is bought.
    var hover: (part: GunPart, value: Int)?
    /// The supplies' gun pictures, drawn once each time the center opens.
    var picturesDrawn = false
    /// The supplies' pictures drawn since it opened, by id.
    var drawn = Set<String>()
    /// What each mech's picture was last drawn with, by its id (`BuyCenter.mechShowcases`).
    var mechDrawn: [String: String] = [:]
    /// The supply last pointed at, by code: what the detail panel shows.
    var detail: Int?
    /// A refusal to show for a moment: why something couldn't be had.
    var notice = ""
    var noticeAge: Float = 9
    /// The supply the pointer is on, and since when: the panel leaves the player's own mech only once the pointer has
    /// rested on another, so that crossing tiles on the way to its parts doesn't take it away.
    var pointedCode: Int?
    var pointedSince: Float = 0
    /// A second mech asked for once already, and when: it is bought on asking again soon after.
    var confirmCode: Int?
    var confirmAt: Float = -9
    /// The mark of an upgrade last asked for (its code, which mark, and when), so as not to ask for the next by mistake
    /// before the host has answered.
    var askedCode: Int?
    var askedMark = 0
    var askedAt: Float = -9
    /// Where the pointer was as it opened, and whether it has moved since: until it does, what it happens to rest on
    /// doesn't take the panel (which opens on the player's own mech).
    var openMouse: float2?
    var mouseMoved = false
}

/// A line on the supplies page.
struct BuyRow {
    var code: Int
    var title: String
    var note: String
    /// Nil where nothing is paid (a class).
    var price: Int?
    /// Said in place of the price: OWNED, CHOSEN, LOCKED and so on.
    var status: String?
    var enabled: Bool
    var gun: WeaponKind?
    /// At a royale station, what it is.
    var royaleItem: RoyaleShopItem? = nil
}

/// What a supply shows of itself: a picture of the real thing (a gun, or another model by name), or a drawn icon where
/// there is no one model (a mech, the suit, a squadmate).
enum BuyPicture: Equatable {
    case gun(WeaponKind)
    case model(String)
    case icon(BuyIcon)
    /// A mech of this kind standing, from its own parts (`Presenter.mechShowcaseItems`).
    case mech(Mech.Kind)
    /// The anti-mech suit, worn by the player's own character (`Presenter.suitShowcase`).
    case suit
}

enum BuyIcon {
    case suit, buyBack, armor, upgrade, station, battery
}

/// One of a supply's numbers: its name, how much of the most there is (0 to 1, for its bar), and how it reads.
struct BuyStat {
    var name: String
    var value: Float
    var text: String
}

final class BuyCenter {
    let game: Game
    let hud: HUD
    let presenter: Presenter
    let renderer: Renderer
    var state = BuyCenterState()

    // What the pointer and the controller did this frame, given before drawing.
    var mouse = float2(-1, -1)
    var clicked = false
    var usingController = false
    var activate = false
    /// The controller's pointer, moved by the left stick (`GameView.padCursor`): what it is over has the focus, and A
    /// chooses it. Nil while the d-pad steps between choices.
    var pointer: float2?
    /// The controller's focus: an index into the clickable areas drawn last frame.
    var focus = 0
    private var items: [float4] = []
    private var previousItems: [float4] = []
    /// The upgrade pointed at in the mech panel last frame, lit both on the mech and in its list.
    private var mechHot: Mech.Features?
    /// Where each clickable area was last drawn, by name, for tests to click on.
    private(set) var rects: [String: float4] = [:]

    init(game: Game, hud: HUD, presenter: Presenter, renderer: Renderer) {
        self.game = game
        self.hud = hud
        self.presenter = presenter
        self.renderer = renderer
    }

    var isOpen: Bool { state.open }

    /// Whether the panel shows the player's own mech to upgrade.
    var showsMechUpgrades: Bool {
        guard state.open, state.tab == .supplies, let d = state.detail, let row = buyRows().first(where: { $0.code == d }) else { return false }
        return upgradable(for: row) != nil
    }

    // MARK: what's on offer

    func buyRows() -> [BuyRow] {
        let p = game.player!
        switch game.mode {
        case .charge:
            let rifle = WeaponDef.teamRifle(p.team)
            func gun(_ code: Int, _ k: WeaponKind, _ note: String) -> BuyRow {
                let d = WeaponDef.def(k)
                let owned = d.isHandgun ? p.hasSidearm && p.sidearm == k : p.primary == k
                return BuyRow(code: code, title: d.name, note: note, price: d.price, status: owned ? "OWNED" : nil, enabled: !owned && p.money >= d.price, gun: k)
            }
            let rifleNote = rifle == .rifle ? "Attackers only. Hits hard, kicks hard." : "Defenders only. Accurate with light recoil."
            return [
                gun(1, rifle, rifleNote),
                gun(2, .smg, "Cheap and fast. Fades at range. $600 a kill."),
                gun(3, .marksman, "One-shot body kill. \(hud.inputName(.scope)) to scope."),
                gun(4, .heavyPistol, "Sidearm. Huge damage, 7 rounds, big kick."),
                BuyRow(code: 5, title: "KEVLAR + HELMET", note: "Takes roughly half the damage.", price: Game.armorPrice,
                       status: p.armor >= 100 ? "OWNED" : nil, enabled: p.armor < 100 && p.money >= Game.armorPrice),
                gun(6, .machineGun, "50-round belt. Slow to walk with and to reload."),
                BuyRow(code: 7, title: "FRAG GRENADE", note: "Carry \(Game.maxGrenades). \(hud.inputName(.grenade)) throws one; hold it to choose.",
                       price: Game.grenadePrice, status: p.grenades >= Game.maxGrenades ? "FULL" : nil,
                       enabled: p.grenades < Game.maxGrenades && p.money >= Game.grenadePrice, gun: .frag),
                BuyRow(code: 8, title: "FLASHBANG", note: "Carry 1. Blinds all who see it go off.", price: Game.flashPrice,
                       status: p.flashbangs >= Game.maxFlashbangs ? "FULL" : nil, enabled: p.flashbangs < Game.maxFlashbangs && p.money >= Game.flashPrice),
                gun(9, .fal, "7.62 battle rifle: two body shots. 20 rounds. Takes a 6x scope at the gunsmith."),
                // Last, on 0, so that the keys people know stay where they were.
                gun(10, .pistol, "Sidearm. 12 rounds, quick and steady. Without a gun you have only the knife."),
                gun(11, .fifty, "One hit kills. 12 rounds, all it will ever have: none sold. Loads one at a time."),
                BuyRow(code: Game.smokeBuyCode, title: "SMOKE GRENADE", note: "Carry \(Game.maxSmokes). A cloud nobody sees through, but a digital sight does. Hold \(hud.inputName(.grenade)) to choose it.",
                       price: Game.smokePrice, status: p.smokes >= Game.maxSmokes ? "FULL" : nil,
                       enabled: p.smokes < Game.maxSmokes && p.money >= Game.smokePrice),
                gun(13, .pistolShotgun, "Sidearm. A double-barrelled 12-gauge pistol: two shells, a step or two away."),
                gun(14, .pumpShotgun, "12-gauge pump: 540 if every pellet lands. Loads a shell at a time."),
                gun(15, .autoShotgun, "Automatic 12-gauge from an 8-round box. 60% of the pump a shot, four a second."),
            ]
        case .royale:
            if game.downpourMode { return downpourRows(p) }
            // A mech's upgrades are bought on the mech itself, in the panel (`drawMechDetail`), not from the grid.
            var rows = game.royaleShop(for: p).filter { $0.item.mechFeature == nil }.map {
                BuyRow(code: $0.code, title: $0.name, note: $0.note, price: $0.available ? $0.price : nil,
                       status: $0.available ? nil : "-", enabled: $0.available && p.money >= $0.price, royaleItem: $0.item)
            }
            // Mech Killstreak sells no mechs: the one they pilot has a tile of its own, first, whose panel is its upgrades.
            let mechItems: [RoyaleShopItem] = [.mech, .anvil, .sylvara, .cleric, .phasm, .seeker, .raijin]
            // Out, waiting to come back: the five mechs to come back in, the one picked showing its upgrades.
            if let m = game.killstreakGarage(p) {
                for (i, kind) in Killstreak.kinds.enumerated() {
                    rows.append(BuyRow(code: Killstreak.pickCode + i, title: kind.spec.name,
                                       note: "Pick it to come back in it, and to buy its upgrades.", price: nil,
                                       status: kind == m.kind ? "CHOSEN" : "PICK", enabled: true, royaleItem: mechItems.first { $0.mechKind == kind }))
                }
            } else if game.killstreakMode, let m = game.upgradeMech(p), let item = mechItems.first(where: { $0.mechKind == m.kind }) {
                rows.insert(BuyRow(code: item.rawValue, title: "YOUR \(m.spec.name)", note: "Its upgrades: yours again each time you come back in one.",
                                   price: nil, status: "YOURS", enabled: true, royaleItem: item), at: 0)
            }
            return rows
        case .territory:
            // Every class, any of them, with each gun it can be taken with: the rifleman twice, the sniper three times.
            var rows: [BuyRow] = []
            for (i, gun) in SoldierClass.choices.enumerated() {
                let level = SoldierClass(gun: gun).map { p.classLevel[$0.rawValue] } ?? 0
                let extras = level > 0 ? "  +  " + SoldierClass.upgrades.prefix(level).joined(separator: ", ").lowercased() : ""
                rows.append(BuyRow(code: i + 1, title: SoldierClass.title(for: gun), note: SoldierClass.note(for: gun) + extras, price: nil,
                                   status: p.classGun == gun ? "CHOSEN" : "", enabled: true, gun: gun))
            }
            let c = p.wantedClass, gun = p.classGun
            let level = p.classLevel[c.rawValue]
            if level < SoldierClass.upgrades.count {
                let more = Game.magazine(of: gun, level: level + 1) - Game.magazine(of: gun, level: level)
                let belt = gun == .machineGun
                let damage = Game.classDamage(of: gun, level: level + 1) > Game.classDamage(of: gun, level: level) ? ", and full damage" : ""
                // (The .50's magazine never grows: `FiftyCal.swift`.)
                let rounds = more > 0 ? ", \(more) more round\(more == 1 ? "" : "s") \(belt ? "on the belt" : "a magazine")" : ""
                rows.append(BuyRow(code: Game.upgradeChoice, title: "UPGRADE \(c.title)",
                                   note: "Adds \(SoldierClass.upgrades[level].lowercased())\(rounds)\(damage).",
                                   price: nil, status: game.canUpgrade(p) ? "UPGRADE" : "NEEDS AN ADVANCE", enabled: game.canUpgrade(p)))
            } else {
                rows.append(BuyRow(code: Game.upgradeChoice, title: "\(c.title) IS FULLY UPGRADED", note: "Spend advances on another class.", price: nil, status: "", enabled: false))
            }
            return rows
        }
    }

    /// Downpour's page of supplies (`DownpourShop.swift`): the guns sold whole, the gear, or the garage's kinds (the
    /// one picked shows its upgrades in the panel) and calling it down.
    private func downpourRows(_ p: Soldier) -> [BuyRow] {
        let pick = game.downpourPick(p)
        let picks = Killstreak.pickCode..<(Killstreak.pickCode + Killstreak.kinds.count)
        return game.royaleShop(for: p).filter { $0.item.mechFeature == nil && Game.downpourPage($0.item) == state.page }.map { r in
            if picks.contains(r.code) {
                let kind = Killstreak.pick(r.code - Killstreak.pickCode)
                return BuyRow(code: r.code, title: r.name, note: r.note, price: nil, status: kind == pick ? "IN GARAGE" : "PICK", enabled: true,
                              royaleItem: r.item)
            }
            let gun = r.item == .gun ? WeaponKind(rawValue: r.code - Downpour.gunCode) : nil
            let owned = gun.map { g in p.primary == g || (p.hasSidearm && p.sidearm == g) } ?? false
            return BuyRow(code: r.code, title: r.name, note: r.note, price: r.available ? r.price : nil,
                          status: owned ? "OWNED" : r.available ? nil : "-", enabled: r.available && p.money >= r.price, gun: gun, royaleItem: r.item)
        }
    }

    // MARK: opening and closing

    /// Follows the menu opening and closing. Says when it has just opened or closed, for the pointer to be freed to use it
    /// and taken back after.
    @discardableResult
    func sync(open: Bool, dt: Float) -> Bool? {
        var changed: Bool?
        if open != state.open {
            changed = open
            state.open = open
            state.picturesDrawn = false
            state.drawn.removeAll()
            state.mechDrawn.removeAll()
            state.hover = nil
            state.noticeAge = 9
            if open {
                state.time = 0
                // The gun in hand is the one to work on, unless there is none.
                let p = game.player!
                state.slot = game.mode == .territory ? 0 : (p.slot == 1 || !p.hasPrimary ? 1 : 0)
                // The start of a territory match is for choosing a class.
                if game.mode == .territory && game.phase == .freeze || game.killstreakMode { state.tab = .supplies }
                // Downpour: straight to what they'd most want, with no clicks on the way: in a mech, the garage's
                // upgrades; with a main gun, the gunsmith on it; else the guns.
                if game.downpourMode {
                    if game.mech(piloting: p) != nil {
                        state.tab = .supplies
                        state.page = 2
                    } else if p.primary != nil && !p.kit.suit {
                        state.tab = .gunsmith
                        state.slot = 0
                    } else {
                        state.tab = .supplies
                        state.page = p.kit.suit ? 2 : 0
                    }
                    state.detail = nil
                }
                focus = 0
                // On their own mech, where they have one: its upgrades to click on at once, with no tile to point at first.
                state.openMouse = nil
                state.mouseMoved = false
                if let own = buyRows().first(where: { upgradable(for: $0) != nil }) { state.detail = own.code }
            }
        }
        if open {
            state.time += dt
            state.noticeAge += dt
        }
        return changed
    }

    /// The guns to draw for the menu this frame.
    func showcases() -> [(id: String, kind: WeaponKind, skin: UInt8, turn: Float, mods: GunMods)] {
        guard state.open, let p = game.player else { return [] }
        switch state.tab {
        case .supplies:
            // Each picture once while the center is open, and any new one as soon as a row asks for it (the next plate up,
            // once one is bought).
            var out: [(id: String, kind: WeaponKind, skin: UInt8, turn: Float, mods: GunMods)] = []
            for row in buyRows() {
                guard case let .gun(k)? = picture(for: row) else { continue }
                let id = "buy \(k.rawValue)"
                guard !state.drawn.contains(id) else { continue }
                state.drawn.insert(id)
                out.append((id, k, p.weaponSkins[k.rawValue], 0.32, GunMods()))
            }
            return out
        case .gunsmith:
            state.picturesDrawn = false
            guard let t = game.gunsmithTarget(p, slot: state.slot) else { return [] }
            return [("gunsmith", t.kind, p.weaponSkins[t.kind.rawValue], gunsmithTurn, previewMods(t.mods))]
        }
    }

    /// The supplies that aren't guns, pictured from their own models (`Presenter.modelShowcases`): those not drawn yet.
    func modelShowcases() -> [(id: String, model: String, turn: Float)] {
        guard state.open, state.tab == .supplies else { return [] }
        var out: [(id: String, model: String, turn: Float)] = []
        for row in buyRows() {
            guard case let .model(name)? = picture(for: row) else { continue }
            let id = "buy model \(name)"
            guard !state.drawn.contains(id) else { continue }
            state.drawn.insert(id)
            out.append((id, name, 0.5))
        }
        return out
    }

    /// How the mechs on sale are turned in their pictures.
    static let mechTurn: Float = .pi + 0.55

    /// The mechs on sale, pictured from their own parts (`Presenter.mechShowcases`): those not drawn yet. The player's
    /// own, large in its panel, with what it has been bought on it, and the upgrade pointed at as its next mark would
    /// be: drawn again as that changes.
    func mechShowcases() -> [Presenter.MechShowcase] {
        guard state.open, state.tab == .supplies else { return [] }
        var out: [Presenter.MechShowcase] = []
        func want(_ id: String, _ kind: Mech.Kind, _ loadout: Mech.Loadout?, tide: Bool) {
            let drawn = "\(id) \(kind.rawValue) \(loadout?.features.rawValue ?? 0) \(loadout?.marks.raw ?? 0) \(tide)"
            guard state.mechDrawn[id] != drawn else { return }
            state.mechDrawn[id] = drawn
            out.append(Presenter.MechShowcase(id: id, kind: kind, turn: BuyCenter.mechTurn, loadout: loadout, tide: tide))
        }
        let own = game.shopMech(game.player)
        for row in buyRows() {
            guard case let .mech(kind)? = picture(for: row) else { continue }
            // Its tile: theirs as they have it, or in Mech Killstreak as that kind would come for them.
            if let own, own.kind == kind {
                want("buy mech \(kind.rawValue)", kind, Mech.Loadout(features: own.features, marks: own.marks), tide: own.tide)
            } else {
                var l = Mech.Loadout(features: Mech.startingFeatures(kind))
                if let b = game.royale?.killstreak?.bought[game.player.id]?[kind] ?? game.royale?.downpour?.bought[game.player.id]?[kind] { l = Mech.Loadout(features: l.features.union(b.features), marks: b.marks) }
                want("buy mech \(kind.rawValue)", kind, l, tide: own?.tide ?? false && game.killstreakGarage(game.player) != nil)
            }
        }
        if let own {
            var l = Mech.Loadout(features: own.features, marks: own.marks)
            if let f = mechHot, game.nextMark(own, f) != nil { l.fitNext(f) }
            want("buy mech own", own.kind, l, tide: own.tide)
        }
        return out
    }

    /// How the anti-mech suit is turned in its picture, from facing the camera.
    static let suitTurn: Float = 0.5

    /// The anti-mech suit, worn, pictured (`Presenter.suitShowcase`): if it is on sale and not drawn yet.
    func suitShowcases() -> [(id: String, turn: Float)] {
        guard state.open, state.tab == .supplies, buyRows().contains(where: { picture(for: $0) == .suit }), !state.drawn.contains("buy suit") else { return [] }
        state.drawn.insert("buy suit")
        return [("buy suit", BuyCenter.suitTurn)]
    }

    /// The gun turns a little, slowly, so it reads as a thing and not a picture.
    private var gunsmithTurn: Float { 0.18 + sin(state.time * 0.45) * 0.07 }

    /// What the gun would be with the option under the pointer: a sight is shown on it before it is bought.
    private func previewMods(_ m: GunMods) -> GunMods {
        guard let h = state.hover else { return m }
        var v = m
        if h.part == .sight || h.value > m.level(h.part) { v.set(h.part, h.value) }
        return v
    }

    // MARK: input

    /// A key while it is open. Numbers buy from the supplies; the weapon's key turns the page, as Y does on a controller.
    func key(_ code: Int, action: GameAction?) {
        if action == .swap {
            switchBuyTab()
            return
        }
        let numbers = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9, kVK_ANSI_0]
        guard let n = numbers.firstIndex(of: code) else { return }
        let rows = buyRows()
        guard n < rows.count else { return }
        buySupply(rows[n])
    }

    /// A controller button while it is open.
    func pad(_ b: PadButton) {
        switch b {
        case .a: activate = true
        case .b: hud.showBuy = false
        case .dpadUp: moveFocus(dx: 0, dy: -1)
        case .dpadDown: moveFocus(dx: 0, dy: 1)
        case .dpadLeft: moveFocus(dx: -1, dy: 0)
        case .dpadRight: moveFocus(dx: 1, dy: 0)
        case .leftBumper, .rightBumper, .y: switchBuyTab()
        default: break
        }
    }

    /// Downpour's pages, in the order shown.
    private static let downpourTabs: [(tab: BuyCenterState.Tab, page: Int, label: String)] =
        [(.gunsmith, 0, "GUNSMITH"), (.supplies, 0, "WEAPONS"), (.supplies, 1, "GEAR"), (.supplies, 2, "MECH")]

    private func downpourTabOn(_ t: (tab: BuyCenterState.Tab, page: Int, label: String)) -> Bool {
        state.tab == t.tab && (t.tab == .gunsmith || state.page == t.page)
    }

    private func showDownpourTab(_ i: Int) {
        let t = BuyCenter.downpourTabs[i]
        state.tab = t.tab
        state.page = t.page
        state.hover = nil
        state.detail = nil
        focus = 0
    }

    private func switchBuyTab() {
        guard !game.killstreakMode else { return }
        if game.downpourMode {
            let i = BuyCenter.downpourTabs.firstIndex { downpourTabOn($0) } ?? 0
            showDownpourTab((i + 1) % BuyCenter.downpourTabs.count)
            return
        }
        state.tab = state.tab == .supplies ? .gunsmith : .supplies
        state.hover = nil
        focus = 0
    }

    private func buySupply(_ row: BuyRow) {
        // Mech Killstreak's tile for the mech they pilot: nothing to buy, only its upgrades to show.
        if game.killstreakMode, upgradable(for: row) != nil {
            state.detail = row.code
            return
        }
        // Downpour's garage: a kind picked shows its upgrades.
        if game.downpourMode, row.status == "PICK" || row.status == "IN GARAGE" {
            if game.buy(row.code) { state.detail = row.code }
            return
        }
        // Out in Mech Killstreak, its tiles pick the mech to come back in, whose upgrades then show.
        if game.killstreakGarage(game.player) != nil {
            if game.buy(row.code) { state.detail = row.code }
            return
        }
        // A mech while one of theirs still stands: only on asking twice, so that going to its upgrades doesn't buy one.
        if !game.downpourMode, let item = row.royaleItem, [RoyaleShopItem.mech, .anvil, .sylvara, .cleric, .phasm, .seeker, .raijin].contains(item), game.ownMech(game.player) != nil {
            if state.confirmCode != row.code || state.time - state.confirmAt > 3 {
                state.confirmCode = row.code
                state.confirmAt = state.time
                refuse("You have a mech standing. Buy again to drop another here: yours stays where it is.")
                return
            }
            state.confirmCode = nil
        }
        let chosen = game.buy(row.code)
        // Choosing a class closes the list; an upgrade leaves it open to see what it did.
        if game.mode == .territory && chosen && row.code < Game.upgradeChoice { hud.showBuy = false }
        if !chosen { refuse(row.price.map { game.player.money < $0 ? "Not enough money." : "" } ?? "") }
    }

    private func refuse(_ why: String) {
        guard !why.isEmpty else { return }
        state.notice = why
        state.noticeAge = 0
    }

    /// A clickable area: whether the pointer is over it, whether the controller's focus is on it, and whether it was
    /// chosen this frame. Every one takes a turn in the controller's focus, in the order drawn.
    private func hit(_ x: Float, _ y: Float, _ w: Float, _ h: Float, name: String) -> (hover: Bool, focused: Bool, chosen: Bool) {
        let m = mouse
        let hover = !usingController && m.x >= x && m.x <= x + w && m.y >= y && m.y <= y + h
        rects[name] = float4(x, y, w, h)
        let pointed = pointer.map { $0.x >= x && $0.x <= x + w && $0.y >= y && $0.y <= y + h } ?? false
        if pointed { focus = items.count }
        let focused = usingController && items.count == focus && (pointer == nil || pointed)
        items.append(float4(x, y, w, h))
        return (hover, focused, (hover && clicked) || (focused && activate))
    }

    /// Moves the controller's focus to the nearest area in a direction.
    private func moveFocus(dx: Float, dy: Float) {
        let list = previousItems
        guard focus < list.count else {
            focus = 0
            return
        }
        let cur = list[focus]
        let from = float2(cur.x + cur.z * 0.5, cur.y + cur.w * 0.5)
        let dir = float2(dx, dy)
        var best = -1
        var bestScore = Float.greatestFiniteMagnitude
        for (i, r) in list.enumerated() where i != focus {
            let to = float2(r.x + r.z * 0.5, r.y + r.w * 0.5) - from
            let along = dot(to, dir)
            guard along > 1 else { continue }
            let score = along + length(to - dir * along) * 2.5
            if score < bestScore {
                bestScore = score
                best = i
            }
        }
        if best >= 0 { focus = best }
    }

    // MARK: drawing

    private var gold: float4 { float4(1, 0.8, 0.35, 1) }
    private var money: float4 { float4(0.55, 0.95, 0.55, 1) }

    /// Draws it, and does what was clicked or chosen. The input for the frame is set first.
    func draw(_ ui: UIBatch) {
        previousItems = items
        items.removeAll(keepingCapacity: true)
        defer {
            clicked = false
            activate = false
        }
        guard state.open, let p = game.player else { return }
        let W = ui.size.x, H = ui.size.y
        ui.rect(0, 0, W, H, float4(0.015, 0.02, 0.028, 0.9))
        ui.gradient(0, 0, W, 120, top: float4(0, 0, 0, 0.5), bottom: float4(0, 0, 0, 0))

        let title = game.killstreakGarage(p) != nil ? "GARAGE" : game.downpourMode ? "\(Downpour.side(p.squad)) STATION"
            : game.mode == .royale ? "BUY STATION" : game.mode == .territory ? "LOADOUT" : "ARMORY"
        ui.text(title, 48, 30, size: 34)
        ui.text("$\(p.money)", W - 48, 32, size: 32, color: money, align: .right)
        if game.mode == .territory {
            let cost = Game.advanceCost(taken: p.advancesTaken)
            ui.text(game.canAdvance(p) ? "ADVANCE READY" : "\(p.xp) / \(cost) to the next advance", W - 48, 70, size: 15,
                    color: game.canAdvance(p) ? gold : float4(1, 1, 1, 0.6), align: .right)
        }
        // The two pages.
        // Mech Killstreak: everyone is in a mech, with no gun to work on.
        // Downpour: four, the gunsmith first.
        let tabs: [(tab: BuyCenterState.Tab, page: Int, label: String)] = game.killstreakMode ? [(.supplies, 0, "MECH")]
            : game.downpourMode ? BuyCenter.downpourTabs
            : [(.supplies, 0, game.mode == .territory ? "CLASSES" : "SUPPLIES"), (.gunsmith, 0, "GUNSMITH")]
        let tw: Float = game.downpourMode ? 168 : 210, th: Float = 46
        // Centred, however many there are (one in Mech Killstreak).
        var tx = W * 0.5 - (Float(tabs.count) * tw + Float(tabs.count - 1) * 12) * 0.5
        for (i, t) in tabs.enumerated() {
            let h = hit(tx, 26, tw, th, name: "tab " + t.label)
            let on = game.downpourMode ? downpourTabOn(t) : state.tab == t.tab
            ui.rect(tx, 26, tw, th, on ? float4(0.9, 0.6, 0.18, 0.95) : h.hover ? float4(1, 1, 1, 0.2) : float4(1, 1, 1, 0.08))
            if h.focused { ui.frame(tx - 2, 24, tw + 4, th + 4, 2.5, float4(1, 1, 1, 0.95)) }
            ui.text(t.label, tx + tw * 0.5, 37, size: 21, align: .center)
            if h.chosen && !on {
                if game.downpourMode { showDownpourTab(i) } else { switchBuyTab() }
            }
            tx += tw + 12
        }
        ui.rect(48, 90, W - 96, 1.5, float4(1, 1, 1, 0.14))

        switch state.tab {
        case .supplies: drawSupplies(ui, p)
        case .gunsmith: drawGunsmith(ui, p)
        }

        if state.noticeAge < 2.2 {
            let a = saturate((2.2 - state.noticeAge) * 2)
            ui.text(state.notice, W * 0.5, H - 92, size: 19, color: float4(1, 0.5, 0.42, a), align: .center)
        }
        let keys = usingController
            ? "Left stick to point, d-pad to step, \(InputCode.padName(.a)) to choose, \(InputCode.padName(.leftBumper)) and \(InputCode.padName(.rightBumper)) turn the page, \(InputCode.padName(.b)) to close"
            : "Click to choose.  \(buyRows().count > 9 ? "1-9 and 0" : "1-\(buyRows().count)") \(game.killstreakGarage(p) != nil ? "pick the mech" : "buy supplies").  \(game.killstreakMode ? "" : "\(hud.inputName(.swap)) turns the page.  ")\(game.player.flatMap { game.mech(piloting: $0) } != nil ? "\(hud.inputName(.reload)), " : "")\(hud.inputName(.buy)) or Esc closes."
        ui.text(keys, W * 0.5, H - 40, size: 14, color: float4(1, 1, 1, 0.5), align: .center)
    }

    /// The number key that buys the supply at this place in the list: 1 to 9, then 0; none past ten.
    static func keyLabel(_ i: Int) -> String { i < 9 ? "\(i + 1)" : i == 9 ? "0" : "" }

    /// The supplies: a grid of tiles on the left, each the thing itself pictured, its name and price, and on the right
    /// the one pointed at (or last pointed at) large, with what it is and its numbers.
    private func drawSupplies(_ ui: UIBatch, _ p: Soldier) {
        let W = ui.size.x, H = ui.size.y
        let rows = buyRows()
        guard !rows.isEmpty else { return }
        let top: Float = 112, bottom: Float = H - 112
        let panelW = Swift.min(520, W * 0.34)
        let gridW = W - 96 - panelW - 28
        let cols = rows.count > 9 ? 4 : 3
        let gap: Float = 12
        let cw = (gridW - gap * Float(cols - 1)) / Float(cols)
        let lines = (rows.count + cols - 1) / cols
        let ch = Swift.min(176, (bottom - top - gap * Float(lines - 1)) / Float(lines))
        var pointed: Int?
        if state.openMouse == nil { state.openMouse = mouse }
        if let o = state.openMouse, length(mouse - o) > 4 { state.mouseMoved = true }
        for (i, row) in rows.enumerated() {
            let x = 48 + Float(i % cols) * (cw + gap), y = top + Float(i / cols) * (ch + gap)
            let h = hit(x, y, cw, ch, name: "supply \(row.code)")
            if (h.hover && state.mouseMoved) || h.focused { pointed = row.code }
            let a: Float = row.enabled ? 1 : 0.45
            let shown = state.detail == row.code
            let chosenClass = row.status == "CHOSEN"
            ui.rect(x, y, cw, ch, float4(1, 1, 1, h.hover && row.enabled ? 0.15 : shown ? 0.11 : chosenClass ? 0.12 : 0.055))
            ui.rect(x, y, 4, ch, row.enabled ? gold : float4(1, 1, 1, 0.2))
            if h.focused || shown { ui.frame(x - 1.5, y - 1.5, cw + 3, ch + 3, 1.5, float4(1, 1, 1, h.focused ? 0.95 : 0.35)) }
            let key = BuyCenter.keyLabel(i)
            if !key.isEmpty { ui.text(key, x + 14, y + 8, size: 20, color: float4(1, 0.8, 0.35, a)) }
            // A long title (a class fully upgraded, a buy back with a long name) is drawn smaller to stay in the tile.
            let titleX = key.isEmpty ? x + 16 : x + 38
            let ts = ui.fit(row.title, size: 15, width: x + cw - 10 - titleX)
            ui.text(row.title, titleX, y + 10 + (15 - ts) * 0.5, size: ts, color: float4(1, 1, 1, a))
            // The thing itself, as large as the tile lets it be, over a soft floor.
            let picH = Swift.max(30, ch - 70)
            let picW = Swift.min(cw - 24, picH * 2)
            drawPicture(ui, picture(for: row), x + (cw - picW) * 0.5, y + 34, picW, picW * 0.5, alpha: row.enabled || row.status != nil ? 1 : 0.8)
            if let status = row.status, !status.isEmpty, status != "-" {
                let good = ["OWNED", "CHOSEN", "YOURS", "FULL", "FREE", "UNLOCK", "UPGRADE"].contains(status)
                ui.text(status, x + cw - 12, y + ch - 26, size: 15, color: good ? float4(0.6, 1, 0.6, 0.95) : float4(1, 1, 1, 0.5), align: .right)
            } else if let price = row.price {
                ui.text("$\(price)", x + cw - 12, y + ch - 28, size: 19, color: p.money >= price ? money : float4(1, 0.45, 0.4, 0.9), align: .right)
            }
            if h.chosen {
                if row.enabled { buySupply(row) } else if let price = row.price, p.money < price { refuse("Not enough money.") }
            }
        }
        // The detail panel: what is pointed at, else what was last, else the first that can be had. Showing the player's
        // own mech to upgrade, it stays until the pointer rests on another.
        if pointed != state.pointedCode {
            state.pointedCode = pointed
            state.pointedSince = state.time
        }
        if let c = pointed, c != state.detail {
            let sticky = state.detail.flatMap { d in rows.first { $0.code == d } }.map { upgradable(for: $0) != nil } ?? false
            if !sticky || usingController || state.time - state.pointedSince > 0.35 { state.detail = c }
        }
        if state.detail == nil || !rows.contains(where: { $0.code == state.detail }) {
            state.detail = (rows.first { upgradable(for: $0) != nil } ?? rows.first { $0.enabled } ?? rows[0]).code
        }
        if let i = rows.firstIndex(where: { $0.code == state.detail }) {
            // As tall as the grid, or as what it says needs.
            let gridH = Float(lines) * ch + Float(lines - 1) * gap
            drawDetail(ui, rows[i], key: BuyCenter.keyLabel(i), p, x: W - 48 - panelW, y: top, w: panelW, minH: gridH, maxH: bottom - top)
        }
        if game.mode == .territory {
            let how = "Any class, any time: it is yours the next time you come back. Kills earn \(Game.killPoints), taking an area \(Game.capturePoints): an advance upgrades your class. Kills and areas taken pay money for the gunsmith."
            ui.text(how, W * 0.5, H - 70, size: 14, color: float4(1, 1, 1, 0.6), align: .center)
        } else if game.killstreakGarage(p) != nil {
            ui.text("What you buy goes on the mech you come back in, and stays yours for that kind. Reach a streak of \(Killstreak.tidemark) and your squad's next life has every upgrade a mark higher.",
                    W * 0.5, H - 70, size: 14, color: float4(1, 1, 1, 0.6), align: .center)
        } else if game.killstreakMode {
            ui.text("Every enemy mech your squad wrecks pays each of you $1000, and the one who wrecked it $1000 more, $100 more again for each since they last died. What you buy for a mech comes back with that kind.",
                    W * 0.5, H - 70, size: 14, color: float4(1, 1, 1, 0.6), align: .center)
        } else if game.downpourMode {
            ui.text("What you buy is yours each time you come back in: your guns and the gunsmith's work, your plate, grenades, the suit, your garage.",
                    W * 0.5, H - 70, size: 14, color: float4(1, 1, 1, 0.6), align: .center)
        } else if game.mode == .royale {
            ui.text("Kills, knockdowns and squad wipes pay. The gunsmith works on the gun itself: dropped, the work goes with it.",
                    W * 0.5, H - 70, size: 14, color: float4(1, 1, 1, 0.6), align: .center)
        }
    }

    /// The player's own mech a supply's panel shows to upgrade: theirs (the one they pilot, else the last bought), when
    /// the supply is a mech of its kind and it has upgrades.
    func upgradable(for row: BuyRow) -> Mech? {
        guard game.mode == .royale, let item = row.royaleItem, [RoyaleShopItem.mech, .anvil, .sylvara, .cleric, .phasm, .seeker, .raijin].contains(item),
              let m = game.shopMech(game.player), m.kind == item.mechKind else { return nil }
        return m
    }

    /// Where each upgrade goes on a mech, for its mark: the armour on its body, the guns on the arms (the ANVIL's in
    /// its fists, its rockets on its shoulders), the thrusters on its back, the blade (the ANVIL's punch) on the left.
    func mechPartPoint(_ f: Mech.Features, kind: Mech.Kind) -> (Mech.Pose) -> float3 {
        let k = Mech.size
        switch (kind, f) {
        case (.sylvara, .armor): return { $0.torso.transformPoint(float3(0, 0.6, -0.3) * k) }
        case (.sylvara, .cannon): return { $0.armR.transformPoint(float3(-0.2, -0.1, -1.4) * k) }
        case (.sylvara, .boost): return { $0.torso.transformPoint(float3(0.5, 0.95, 0.3) * k) }
        case (.sylvara, .ultra): return { $0.torso.transformPoint(float3(0, 1.2, -0.1) * k) }
        case (.cleric, .armor): return { $0.torso.transformPoint(float3(0, -0.55, -0.5) * k) }
        case (.cleric, .cannon): return { $0.spear.transformPoint(float3(0, 0, -1.5) * k) }
        case (.phasm, .armor): return { $0.pelvis.transformPoint(float3(0, 0, -0.1) * k) }
        case (.phasm, .cannon): return { p in p.phasm?.gun.transformPoint(float3(0, 0.4, -0.7) * k) ?? p.armR.transformPoint(float3(0, -0.4, -0.3) * k) }
        case (.phasm, .cluster): return { $0.thigh[0].transformPoint(float3(0, -0.25, 0) * k) }
        case (.phasm, .boost): return { $0.torso.transformPoint(float3(0, 1.0, -0.05) * k) }
        case (.phasm, .cloak): return { $0.torso.transformPoint(float3(0.1, 0.65, 0.05) * k) }
        case (.seeker, .armor): return { $0.torso.transformPoint(float3(0, 0.9, -0.7) * k) }
        case (.seeker, .cannon): return { $0.spear.transformPoint(.zero) }
        case (.seeker, .sword): return { $0.fore[1].transformPoint(float3(0, -1.6, 0) * k) }
        case (.seeker, .grasp): return { $0.torso.transformPoint(float3(0, 1.8, 0.6) * k) }
        case (.raijin, .armor): return { $0.torso.transformPoint(float3(0, 1.2, -0.2) * k) }
        case (.raijin, .cannon): return { $0.torso.transformPoint(Mech.raijinCore * k) }
        case (.raijin, .combo): return { $0.fore[1].transformPoint(float3(0, -0.8, 0) * k) }
        case (.raijin, .sword): return { $0.spear.transformPoint(float3(0, 0, -1.6) * k) }
        default: break
        }
        if kind == .anvil {
            switch f {
            case .armor: return { $0.torso.transformPoint(float3(0, 1.1, -0.55) * k) }
            case .cannon: return { $0.fore[0].transformPoint(float3(0, -0.15, -0.75) * k) }
            case .rockets: return { $0.pod[0].transformPoint(float3(0, 0.2, 0) * k) }
            case .boost: return { $0.torso.transformPoint(float3(0, 1.2, 0.8) * k) }
            default: return { $0.fore[1].transformPoint(float3(0, -0.15, -0.75) * k) }
            }
        }
        switch f {
        case .armor: return { $0.torso.transformPoint(float3(0, 0.7, -0.9) * k) }
        case .cannon: return { [presenter] p in presenter.mechPartMiddle("arm_gun", on: p.armR) ?? p.armR.transformPoint(float3(0, -0.35, -1.9) * k) }
        case .rockets: return { [presenter] p in presenter.mechPartMiddle("arm_rockets", on: p.armL) ?? p.armL.transformPoint(float3(0, -0.45, -1.0) * k) }
        case .boost: return { $0.torso.transformPoint(float3(0, 1.9, 0.7) * k) }
        default: return { $0.armL.transformPoint(Mech.swordHinge * k + float3(0, -0.2, -0.6) * k) }
        }
    }

    /// The player's own mech in the panel (out in Mech Killstreak, the one they'll come back in): pictured large with
    /// each upgrade marked on it where it goes, with its next mark's price or that it is all bought, and the same as a
    /// list under it with how far each has gone (`MechMarks.swift`). Pointing at a mark or a line says what the next mark
    /// does; clicking it buys it.
    private func drawMechDetail(_ ui: UIBatch, _ row: BuyRow, mech m: Mech, key: String, _ p: Soldier, x: Float, y: Float, w: Float, minH: Float, maxH: Float) {
        let sp = m.spec
        let h = maxH
        ui.rect(x, y, w, h, float4(0.03, 0.035, 0.04, 0.85))
        ui.rect(x, y, w, 3, gold)
        // The mech large at the top: its picture (twice as wide as tall, the mech in the middle of it, about a third of
        // its width tall) drawn so the mech fills the space, the empty sides of it past the panel.
        let list = Mech.tracks(m.kind)
        let garage = game.killstreakGarage(p) != nil
        let downpour = game.downpourMode
        // Two lines of what each does, where there is the height for it.
        let noteLines = h > 640 ? 2 : 1
        let rowH: Float = noteLines == 2 ? 54 : 40
        let areaH = simd_clamp(h - 150 - Float(list.count) * rowH - 60, 130, (w - 40) * 0.62)
        let iw = areaH * 3.05, ih = iw * 0.5
        let ix = x + w * 0.5 - iw * 0.5, iy = y + 10 + areaH * 0.5 - ih * 0.5
        ui.gradient(x + 1, y + 3, w - 2, areaH + 20, top: float4(1, 1, 1, 0.07), bottom: float4(1, 1, 1, 0))
        ui.image(renderer.showcaseTexture("buy mech own"), ix, iy, iw, ih)

        // Which upgrade is pointed at, on the mech or in the list, and which was clicked.
        var hot: Mech.Features?
        var chosen: Mech.Features?
        let cx = x + w * 0.5
        // Each mark where its part is, and its label out in a column on that side, in the order the marks come down,
        // none on top of another.
        let lh: Float = 22
        var marks: [(f: Mech.Track, at: float2, label: String, lw: Float, left: Bool, ly: Float)] = []
        for f in list {
            let uv = presenter.mechShowcasePoint(m.kind, turn: BuyCenter.mechTurn, mechPartPoint(f.feature, kind: m.kind))
            let at = float2(ix + uv.x * iw, iy + uv.y * ih)
            let short = f.name.split(separator: " ").dropFirst().joined(separator: " ")
            let label = game.markOffer(m, f).map { $0.mark == 1 ? "\(short)  $\($0.price)" : "\(short) \(Mech.markNames[$0.mark])  $\($0.price)" } ?? "\(short)  MK III"
            marks.append((f, at, label, ui.measure(label, size: 13) + 16, at.x < cx, at.y - lh * 0.5))
        }
        for left in [true, false] {
            var next = y + 12
            for i in marks.indices.filter({ marks[$0].left == left }).sorted(by: { marks[$0].at.y < marks[$1].at.y }) {
                marks[i].ly = simd_clamp(Swift.max(marks[i].ly, next), y + 12, y + 10 + areaH - lh)
                next = marks[i].ly + lh + 6
            }
        }
        for mk in marks {
            let f = mk.f, at = mk.at, lw = mk.lw, ly = mk.ly
            let fitted = game.markOffer(m, f) == nil
            let lx = mk.left ? x + 10 : x + w - 10 - lw
            let hl = hit(lx, ly, lw, lh, name: "mech label \(f.feature.rawValue)")
            let hm = hit(at.x - 16, at.y - 16, 32, 32, name: "mech part \(f.feature.rawValue)")
            let on = hl.hover || hm.hover || hl.focused || hm.focused || mechHot == f.feature
            if hl.hover || hm.hover || hl.focused || hm.focused { hot = f.feature }
            if hl.chosen || hm.chosen { chosen = f.feature }
            let ink = fitted ? float4(0.6, 1, 0.6, 0.95) : on ? float4(1, 1, 1, 1) : gold
            ui.line(at, float2(mk.left ? lx + lw : lx, ly + lh * 0.5), 1.5, ink * float4(1, 1, 1, 0.7))
            ui.disc(at, on ? 10 : 8, float4(0, 0, 0, 0.6))
            ui.disc(at, on ? 6.5 : 5, ink)
            ui.rect(lx, ly, lw, lh, float4(0.02, 0.03, 0.04, on ? 0.95 : 0.8))
            ui.frame(lx, ly, lw, lh, 1.5, on ? float4(1, 1, 1, 0.8) : ink * float4(1, 1, 1, 0.5))
            if hl.focused || hm.focused { ui.frame(lx - 3, ly - 3, lw + 6, lh + 6, 2.5, float4(1, 1, 1, 0.95)) }
            ui.text(mk.label, lx + 8, ly + 3, size: 13, color: fitted ? float4(0.6, 1, 0.6, 0.95) : float4(1, 1, 1, 0.95))
        }

        // Its armour as it is.
        var ty = y + 24 + areaH
        ui.text(downpour ? "IN YOUR GARAGE: \(sp.name)" : garage ? "COMING BACK IN: \(sp.name)" : "YOUR \(sp.name)", x + 20, ty, size: 24)
        if m.tide { ui.text("ON THE TIDE: +1 MARK", x + w - 20, ty + 8, size: 14, color: HUD.tideBlue, align: .right) }
        ty += 34
        ui.text("ARMOR", x + 20, ty, size: 13, color: float4(1, 1, 1, 0.6))
        let bx = x + 150, bw = w - 150 - 120
        ui.rect(bx, ty + 5, bw, 7, float4(1, 1, 1, 0.1))
        ui.rect(bx, ty + 5, bw * saturate(m.health / Swift.max(sp.maxHealth, m.maxHealth)), 7, float4(0.95, 0.68, 0.25, 0.95))
        ui.text("\(Int(m.health.rounded())) / \(Int(m.maxHealth))", x + w - 20, ty, size: 13, color: float4(1, 1, 1, 0.85), align: .right)
        ty += 28
        ui.text("UPGRADES  -  CLICK ONE ON THE MECH OR HERE", x + 20, ty, size: 12, color: float4(1, 1, 1, 0.5))
        ty += 20

        // The list: each upgrade, how far it has gone (a pip a mark; one more on the tide), what its next mark does and
        // what that costs.
        for f in list {
            let offer = game.markOffer(m, f)
            let fitted = offer == nil
            let hr = hit(x + 12, ty, w - 24, rowH - 4, name: "mech row \(f.feature.rawValue)")
            let on = hr.hover || hr.focused || hot == f.feature
            if hr.hover || hr.focused { hot = f.feature }
            if hr.chosen { chosen = f.feature }
            let price = offer?.price ?? 0
            let canAfford = p.money >= price
            ui.rect(x + 12, ty, w - 24, rowH - 4, fitted ? float4(0.35, 0.8, 0.4, 0.12) : float4(1, 1, 1, on ? 0.15 : 0.05))
            ui.rect(x + 12, ty, 3, rowH - 4, fitted ? float4(0.5, 1, 0.55, 0.9) : canAfford ? gold : float4(1, 1, 1, 0.25))
            if hr.focused { ui.frame(x + 10, ty - 2, w - 20, rowH, 2.5, float4(1, 1, 1, 0.95)) }
            ui.text(f.name, x + 24, ty + 4, size: 15, color: float4(1, 1, 1, fitted ? 0.8 : 1))
            let bought = m.features.contains(f.feature) ? m.marks.of(f.feature) : 0
            let px = x + 34 + ui.measure(f.name, size: 15)
            for k in 1...(m.tide ? Mech.tideMark : Mech.topMark) {
                let lit = k <= bought, lent = !lit && k <= m.mark(f.feature)
                ui.rect(px + Float(k - 1) * 13, ty + 8, 10, 7, lit ? float4(0.6, 1, 0.6, 0.95) : lent ? HUD.tideBlue : float4(1, 1, 1, 0.16))
            }
            let says = offer.map { $0.mark == 1 ? $0.note : "\(Mech.markNames[$0.mark]): \($0.note)" }
                ?? (m.tide ? "\(Mech.markNames[Mech.tideMark]) on the tide: \(f.tideNote)" : f.steps[Mech.topMark - 1].note)
            for (i, line) in wrap(says, width: w - 130, size: 12).prefix(noteLines).enumerated() {
                ui.text(line, x + 24, ty + 21 + Float(i) * 14, size: 12, color: float4(1, 1, 1, 0.6))
            }
            if fitted {
                ui.text("MK III", x + w - 24, ty + 12, size: 15, color: float4(0.6, 1, 0.6, 0.95), align: .right)
            } else {
                ui.text("$\(price)", x + w - 24, ty + 10, size: 18, color: canAfford ? money : float4(1, 0.45, 0.4, 0.9), align: .right)
            }
            ty += rowH
        }
        mechHot = hot
        if let f = chosen, let t = list.first(where: { $0.feature == f }), let offer = game.markOffer(m, t) {
            let code = RoyaleShopItem.item(for: f, kind: m.kind).rawValue
            let price = offer.price
            // On a client the mark shown is the host's: a second click before its answer would buy the one after.
            let asked = game.role == .client && state.askedCode == code && state.askedMark == offer.mark && state.time - state.askedAt < 1.5
            if asked {
                // Asked for already.
            } else if p.money < price {
                refuse("Not enough money.")
            } else if !m.landed {
                refuse("Not till it has landed.")
            } else if game.buy(code) {
                state.confirmCode = nil
                state.askedCode = code
                state.askedMark = offer.mark
                state.askedAt = state.time
            }
        }

        // Another of the kind, as the tile buys it. Downpour: the garage's mech called down, from here.
        let by = y + h - 50
        if downpour {
            let price = sp.price
            let bw = w - 40
            let hb = hit(x + 20, by - 4, bw, 40, name: "call down")
            let can = p.money >= price
            ui.rect(x + 20, by - 4, bw, 40, can ? float4(0.9, 0.6, 0.18, hb.hover || hb.focused ? 1 : 0.85) : float4(1, 1, 1, 0.08))
            if hb.focused { ui.frame(x + 18, by - 6, bw + 4, 44, 2.5, float4(1, 1, 1, 0.95)) }
            ui.text("CALL IT DOWN  $\(price)", x + w * 0.5, by + 5, size: 20, color: can ? float4(1, 1, 1, 1) : float4(1, 0.45, 0.4, 0.95), align: .center)
            if hb.chosen {
                if !can {
                    refuse("Not enough money.")
                } else if game.buy(RoyaleShopItem.callMech.rawValue) {
                    // Off to watch it fall.
                    hud.showBuy = false
                } else {
                    refuse("No open sky in front of this station to drop it.")
                }
            }
        } else if let price = row.price {
            ui.text("ANOTHER  $\(price)", x + 20, by + 4, size: 20, color: p.money >= price ? money : float4(1, 0.45, 0.4, 0.95))
            let how = usingController ? "\(InputCode.padName(.a)) ON ITS TILE, TWICE" : key.isEmpty ? "CLICK ITS TILE TWICE" : "PRESS \(key) TWICE"
            ui.text(how, x + w - 20, by + 10, size: 13, color: float4(1, 1, 1, 0.6), align: .right)
        }
    }

    /// One supply large: its picture, name, what it is, its numbers as bars, and its price.
    private func drawDetail(_ ui: UIBatch, _ row: BuyRow, key: String, _ p: Soldier, x: Float, y: Float, w: Float, minH: Float, maxH: Float) {
        if let m = upgradable(for: row) {
            drawMechDetail(ui, row, mech: m, key: key, p, x: x, y: y, w: w, minH: minH, maxH: maxH)
            return
        }
        let picW = w - 40
        let note = Array(wrap(row.note, width: w - 40, size: 15).prefix(4))
        let numbers = stats(for: row)
        let needed = 28 + picW * 0.5 + 36 + Float(note.count) * 20 + 12 + Float(numbers.count) * 24 + 24 + 56
        let h = Swift.min(maxH, Swift.max(minH, needed))
        ui.rect(x, y, w, h, float4(0.03, 0.035, 0.04, 0.85))
        ui.rect(x, y, w, 3, row.enabled ? gold : float4(1, 1, 1, 0.25))
        // A floor of light under it.
        ui.gradient(x + 1, y + 3, w - 2, picW * 0.5 + 26, top: float4(1, 1, 1, 0.07), bottom: float4(1, 1, 1, 0))
        drawPicture(ui, picture(for: row), x + 20, y + 16, picW, picW * 0.5, alpha: 1)
        var ty = y + 28 + picW * 0.5
        ui.text(row.title, x + 20, ty, size: 26)
        ty += 36
        for line in note {
            ui.text(line, x + 20, ty, size: 15, color: float4(1, 1, 1, 0.72))
            ty += 20
        }
        ty += 12
        for stat in numbers {
            ui.text(stat.name, x + 20, ty, size: 13, color: float4(1, 1, 1, 0.6))
            // A long figure (a mech's weapons in words) takes room from its bar, never runs over it.
            let ss = ui.fit(stat.text, size: 13, width: w - 150 - 20 - 16 - 40)
            let bx = x + 150, bw = Swift.min(w - 150 - 120, w - 150 - 20 - 16 - ui.measure(stat.text, size: ss))
            ui.rect(bx, ty + 5, bw, 7, float4(1, 1, 1, 0.1))
            ui.rect(bx, ty + 5, bw * saturate(stat.value), 7, float4(0.95, 0.68, 0.25, 0.95))
            ui.text(stat.text, x + w - 20, ty + (13 - ss) * 0.5, size: ss, color: float4(1, 1, 1, 0.85), align: .right)
            ty += 24
        }
        // The price, and how to have it.
        let by = y + h - 56
        if let status = row.status, !status.isEmpty, status != "-" {
            ui.text(status, x + 20, by, size: 24, color: float4(0.6, 1, 0.6, 0.95))
        } else if let price = row.price {
            ui.text("$\(price)", x + 20, by, size: 30, color: p.money >= price ? money : float4(1, 0.45, 0.4, 0.95))
            let how = !row.enabled ? (p.money < price ? "NOT ENOUGH MONEY" : "") : usingController ? "\(InputCode.padName(.a)) TO BUY"
                : key.isEmpty ? "CLICK TO BUY" : "PRESS \(key) OR CLICK TO BUY"
            ui.text(how, x + w - 20, by + 10, size: 14, color: float4(1, 1, 1, row.enabled ? 0.75 : 0.5), align: .right)
        } else if row.status == "-" {
            ui.text("NOT NOW", x + 20, by + 4, size: 20, color: float4(1, 1, 1, 0.45))
        }
    }

    /// A supply's picture in a box twice as wide as tall: its showcase, or its icon.
    private func drawPicture(_ ui: UIBatch, _ pic: BuyPicture?, _ x: Float, _ y: Float, _ w: Float, _ h: Float, alpha: Float) {
        guard let pic else { return }
        switch pic {
        case let .gun(k):
            ui.image(renderer.showcaseTexture("buy \(k.rawValue)"), x, y, w, h, tint: float4(1, 1, 1, alpha))
        case let .model(name):
            ui.image(renderer.showcaseTexture("buy model \(name)"), x, y, w, h, tint: float4(1, 1, 1, alpha))
        case let .icon(icon):
            drawIcon(ui, icon, center: float2(x + w * 0.5, y + h * 0.5), size: h * 0.8, alpha: alpha)
        case let .mech(kind):
            // Tall in a wide picture: drawn a quarter larger about its middle, the empty sides of it past the box.
            let k: Float = 1.25
            ui.image(renderer.showcaseTexture("buy mech \(kind.rawValue)"), x - w * (k - 1) * 0.5, y - h * (k - 1) * 0.5, w * k, h * k,
                     tint: float4(1, 1, 1, alpha))
        case .suit:
            let k: Float = 1.25
            ui.image(renderer.showcaseTexture("buy suit"), x - w * (k - 1) * 0.5, y - h * (k - 1) * 0.5, w * k, h * k, tint: float4(1, 1, 1, alpha))
        }
    }

    /// What has no one model, drawn: flat shapes in the gold of the page, on a dark edge.
    private func drawIcon(_ ui: UIBatch, _ icon: BuyIcon, center c: float2, size s: Float, alpha a: Float) {
        let col = float4(0.95, 0.72, 0.32, 0.95 * a), dark = float4(0, 0, 0, 0.5 * a), light = float4(1, 1, 1, 0.9 * a)
        func box(_ x: Float, _ y: Float, _ w: Float, _ h: Float, _ color: float4) {
            ui.rect(c.x + x * s - 1.5, c.y + y * s - 1.5, w * s + 3, h * s + 3, dark)
            ui.rect(c.x + x * s, c.y + y * s, w * s, h * s, color)
        }
        switch icon {
        case .suit:
            ui.disc(float2(c.x, c.y - 0.32 * s), 0.1 * s, col)
            box(-0.03, -0.34, 0.06, 0.03, light)
            box(-0.13, -0.2, 0.26, 0.3, col)
            box(-0.22, -0.18, 0.07, 0.24, col)
            box(0.15, -0.18, 0.07, 0.24, col)
            box(-0.12, 0.1, 0.09, 0.32, col)
            box(0.03, 0.1, 0.09, 0.32, col)
            box(0.2, -0.04, 0.2, 0.05, light)                                       // the rocket pistol
        case .buyBack:
            ui.disc(float2(c.x - 0.1 * s, c.y - 0.22 * s), 0.1 * s, col)
            box(-0.22, -0.08, 0.24, 0.42, col)
            box(0.16, -0.12, 0.06, 0.4, light)                                      // an arrow up: back in
            ui.quad(float2(c.x + 0.07 * s, c.y - 0.1 * s), float2(c.x + 0.19 * s, c.y - 0.34 * s), float2(c.x + 0.31 * s, c.y - 0.1 * s),
                    float2(c.x + 0.19 * s, c.y - 0.1 * s), color: light)
        case .armor:
            box(-0.2, -0.3, 0.4, 0.55, col)
            box(-0.08, -0.36, 0.16, 0.1, dark)
            box(-0.14, -0.18, 0.28, 0.04, dark)
            box(-0.14, -0.04, 0.28, 0.04, dark)
            ui.disc(float2(c.x, c.y - 0.42 * s), 0.12 * s, col)
        case .station:
            box(-0.16, -0.36, 0.32, 0.7, col)                                       // the cabinet
            box(-0.11, -0.28, 0.22, 0.16, light)                                    // its screen
            box(-0.03, -0.46, 0.03, 0.1, col)                                       // the mast
            box(-0.24, 0.34, 0.48, 0.05, col)                                       // the skid
        case .battery:
            box(-0.14, -0.3, 0.28, 0.6, col)
            box(-0.06, -0.36, 0.12, 0.06, col)
            ui.quad(float2(c.x + 0.04 * s, c.y - 0.22 * s), float2(c.x - 0.08 * s, c.y + 0.02 * s), float2(c.x + 0.0 * s, c.y + 0.02 * s),
                    float2(c.x + 0.02 * s, c.y - 0.04 * s), color: dark)
            ui.quad(float2(c.x - 0.02 * s, c.y + 0.22 * s), float2(c.x + 0.08 * s, c.y - 0.02 * s), float2(c.x + 0.0 * s, c.y - 0.02 * s),
                    float2(c.x - 0.02 * s, c.y + 0.04 * s), color: dark)
        case .upgrade:
            for k in 0..<3 {
                let yy = c.y + (0.18 - Float(k) * 0.2) * s
                ui.quad(float2(c.x - 0.3 * s, yy), float2(c.x, yy - 0.22 * s), float2(c.x + 0.3 * s, yy), float2(c.x, yy - 0.08 * s), color: col)
            }
        }
    }

    /// The picture for a supply.
    func picture(for row: BuyRow) -> BuyPicture? {
        let p = game.player!
        if let item = row.royaleItem {
            switch item {
            case .betterPlate: return .model("loot_plate\(Swift.min(p.kit.plate + 1, 3))")
            case .rechargeShield: return .model("loot_cell")
            case .medpack: return .model("loot_medpack")
            case .battery: return .model("loot_battery")
            case .frag: return .gun(.frag)
            case .flash: return .model("flashbang")
            case .smoke: return .model("smoke_grenade")
            case .ammo:
                switch p.ammoGun.map(AmmoType.of) {
                case .heavy?: return .model("loot_ammo_heavy")
                case .marksman?: return .model("loot_ammo_marksman")
                default: return .model("loot_ammo_light")
                }
            case .falScope: return .model("optic_sniper")
            case .rocketLauncher: return .gun(.rocketLauncher)
            case .grenadeLauncher: return .gun(.grenadeLauncher)
            case .rockets: return .model("rocket_projectile")
            case .buyBack: return .icon(.buyBack)
            case .antiMechSuit: return .suit
            case .mechBattery: return .model("mech_battery")
            case .suitCharge: return .icon(.battery)
            case .mobileStation, .plantStation: return BuyStation.drawn ? .model("buy_station") : .icon(.station)
            case .anvil, .anvilArmor, .anvilPlasma, .anvilRockets, .anvilBoost, .anvilSmash: return .mech(.anvil)
            case .sylvara, .sylvaraRifle, .sylvaraWings, .sylvaraArmor, .sylvaraUltra: return .mech(.sylvara)
            case .cleric, .clericBubble, .clericSpear, .clericArmor: return .mech(.cleric)
            case .phasm, .phasmCloak, .phasmCluster, .phasmPistol, .phasmBlink, .phasmArmor: return .mech(.phasm)
            case .seeker, .seekerGrasp, .seekerClaw, .seekerFist, .seekerArmor: return .mech(.seeker)
            case .raijin, .raijinCore, .raijinCombo, .raijinBlade, .raijinArmor: return .mech(.raijin)
            case .mech, .mechArmor, .mechCannon, .mechRockets, .mechBoost, .mechSword: return .mech(.standard)
            case .gun: return row.gun.map { .gun($0) }
            case .callMech: return .mech(game.downpourPick(p))
            case .stationShield: return .icon(.armor)
            case .gruntSpawner: return .icon(.buyBack)
            }
        }
        if let g = row.gun { return .gun(g) }
        switch game.mode {
        case .charge:
            if row.code == 5 { return .icon(.armor) }
            if row.code == 8 { return .model("flashbang") }
            if row.code == Game.smokeBuyCode { return .model("smoke_grenade") }
        case .territory:
            if row.code == Game.upgradeChoice { return .icon(.upgrade) }
        case .royale:
            break
        }
        return nil
    }

    /// A supply's numbers.
    func stats(for row: BuyRow) -> [BuyStat] {
        let royale = game.mode == .royale
        let pic = picture(for: row)
        if case let .gun(k)? = pic, k != .frag, !k.isLauncher {
            let w = WeaponDef.def(k)
            var dmg = royale ? w.royale.damage : w.damage
            var magazine = w.magazine
            // A class gun as the player's class has it: the machine gunner's starts light.
            if game.mode == .territory, let c = SoldierClass(gun: k) {
                let level = game.player.classLevel[c.rawValue]
                dmg *= Game.classDamage(of: k, level: level)
                magazine = Game.magazine(of: k, level: level)
            }
            let rpm = 60 / w.interval
            let kick = w.kick * w.aim.kick
            return [
                BuyStat(name: "DAMAGE", value: dmg / 120, text: "\(Int(dmg.rounded())) a hit"),
                BuyStat(name: "FIRE RATE", value: rpm / 1000, text: "\(Int(rpm.rounded())) rpm\(w.automatic ? "" : ", semi")"),
                BuyStat(name: "MAGAZINE", value: Float(magazine) / 60, text: "\(magazine)"),
                BuyStat(name: "BULLET SPEED", value: w.muzzleVelocity / 850, text: "\(Int(w.muzzleVelocity)) m/s"),
                BuyStat(name: "RECOIL", value: kick / 0.024, text: kick < 0.006 ? "LOW" : kick < 0.013 ? "MEDIUM" : "HIGH"),
                BuyStat(name: "HANDLING", value: 1 - (w.aim.time - 0.1) / 0.4, text: String(format: "%.2f s to aim", w.aim.time)),
            ]
        }
        if case .gun(.frag)? = pic {
            return [BuyStat(name: "DAMAGE", value: Game.blastDamage / 175, text: "\(Int(Game.blastDamage)) at the middle"),
                    BuyStat(name: "RADIUS", value: Game.blastRadius / 14, text: "\(Int(Game.blastRadius)) m")]
        }
        if case .model("smoke_grenade")? = pic {
            return [BuyStat(name: "CLOUD", value: SmokeCloud.radius * 2 / 12, text: String(format: "%.0f m across", SmokeCloud.radius * 2)),
                    BuyStat(name: "LASTS", value: SmokeCloud.thinning / 20, text: String(format: "%.0f s, then thins", SmokeCloud.thinning))]
        }
        func use(_ c: Consumable) -> BuyStat { BuyStat(name: "USE TIME", value: c.useTime / 8, text: String(format: "%.0f s", c.useTime)) }
        if let item = row.royaleItem {
            let p = game.player!
            let mech = item.mechKind?.spec
            switch item {
            case .betterPlate:
                let n = Swift.min(p.kit.plate + 1, 3)
                return [BuyStat(name: "SHIELD", value: Float(n) / 3, text: "\(n * 25)")]
            case .rechargeShield: return [BuyStat(name: "SHIELD", value: 1, text: "fills the plate")]
            case .medpack: return [BuyStat(name: "HEALS", value: 1, text: "\(Int(Consumable.medpack.heals))"), use(.medpack)]
            case .battery: return [BuyStat(name: "SHIELD", value: 1, text: "\(Int(Consumable.battery.shields))"), use(.battery)]
            case .ammo:
                let a = p.ammoGun.map(AmmoType.of) ?? .light
                return [BuyStat(name: "ROUNDS", value: Float(a.perBox) / 40, text: "\(a.perBox)")]
            case .falScope: return [BuyStat(name: "ZOOM", value: 1, text: "6x")]
            case .mech, .anvil:
                guard let sp = mech else { return [] }
                return [BuyStat(name: "ARMOR", value: sp.baseHealth / Mech.mostArmor, text: "\(Int(sp.baseHealth)) / \(Int(sp.maxHealth))"),
                        BuyStat(name: "SPEED", value: sp.runSpeed / 20, text: String(format: "%.0f / %.0f m/s", sp.walkSpeed, sp.runSpeed)),
                        BuyStat(name: "GUN", value: 1, text: item == .anvil ? "plasma fists" : "rotary cannon")]
            case .sylvara:
                let sp = Mech.Spec.sylvara
                return [BuyStat(name: "ARMOR", value: sp.maxHealth / Mech.mostArmor, text: "\(Int(sp.maxHealth))"),
                        BuyStat(name: "SPEED", value: sp.runSpeed / 20, text: String(format: "%.0f / %.0f m/s", sp.walkSpeed, sp.runSpeed)),
                        BuyStat(name: "FLIGHT", value: Mech.flightTime / 10, text: String(format: "%.0f s, then it drops", Mech.flightTime)),
                        BuyStat(name: "GUN", value: 1, text: "charged sniper: 2 s, 5-yard blast")]
            case .cleric:
                let sp = Mech.Spec.cleric
                return [BuyStat(name: "ARMOR", value: sp.maxHealth / Mech.mostArmor, text: "\(Int(sp.maxHealth)), the most of any"),
                        BuyStat(name: "SPEED", value: sp.runSpeed / 20, text: String(format: "%.0f / %.0f m/s, the slowest", sp.walkSpeed, sp.runSpeed)),
                        BuyStat(name: "SPEAR", value: Mech.spearVsMech / 2500, text: "thrown through buildings, called back"),
                        BuyStat(name: "SHIELD", value: Mech.shieldBlock, text: "feet to head: 90% blocked")]
            case .clericBubble:
                return [BuyStat(name: "BUBBLE", value: 1, text: String(format: "%.0f s, %.0f m across", Mech.bubbleTime, Mech.bubbleRadius * 2)),
                        BuyStat(name: "HEALS", value: Mech.bubbleHeal / 250, text: "\(Int(Mech.bubbleHeal)) a second, you and your squad"),
                        BuyStat(name: "HURTS", value: Mech.bubbleHurt / 250, text: "\(Int(Mech.bubbleHurt)) a second, enemies in it"),
                        BuyStat(name: "HOLDS", value: 1, text: "\(Int(Mech.bubbleHealth).formatted()) of what's fired in")]
            case .phasm:
                let sp = Mech.Spec.phasm
                return [BuyStat(name: "ARMOR", value: sp.maxHealth / Mech.mostArmor, text: "\(Int(sp.maxHealth))"),
                        BuyStat(name: "SPEED", value: sp.runSpeed / 20, text: String(format: "%.0f / %.0f m/s, the fastest", sp.walkSpeed, sp.runSpeed)),
                        BuyStat(name: "GUN", value: 1, text: "six-shot revolver, like a shotgun"),
                        BuyStat(name: "AFTER", value: 0.5, text: "cloak $2,000, cluster grenades $5,000")]
            case .seeker:
                let sp = Mech.Spec.seeker
                return [BuyStat(name: "ARMOR", value: sp.maxHealth / Mech.mostArmor, text: "\(Int(sp.maxHealth)), its vines grow back"),
                        BuyStat(name: "SPEED", value: sp.runSpeed / 20, text: String(format: "%.1f / %.0f m/s, slower than GABRIEL", sp.walkSpeed, sp.runSpeed)),
                        BuyStat(name: "BOULDER", value: Mech.rockBlast.mech / 2500, text: "debris picked up, thrown: \(Int(Mech.rockBlast.mech)) to a mech"),
                        BuyStat(name: "FIST", value: Mech.punchVsMech / 2500, text: "breaks buildings; shove brings small ones down"),
                        BuyStat(name: "TRAIL", value: 0.5, text: "vines that poison enemies on foot")]
            case .raijin:
                let sp = Mech.Spec.raijin
                return [BuyStat(name: "ARMOR", value: sp.maxHealth / Mech.mostArmor, text: "\(Int(sp.maxHealth)), more samurai with each mark"),
                        BuyStat(name: "SPEED", value: sp.runSpeed / 20, text: String(format: "%.0f / %.0f m/s; jumps, and goes into the void", sp.walkSpeed, sp.runSpeed)),
                        BuyStat(name: "COMBO", value: 0.6, text: "3 moves to start, 5 at Mk III: the last a homing leap"),
                        BuyStat(name: "GUARD", value: Mech.guardBlock, text: "sights key: half of bullets, blades and bolts turned"),
                        BuyStat(name: "CORE", value: 1, text: "charged by damage to mechs: heals it whole; a beam from CORE Mk II")]
            case .seekerGrasp:
                return [BuyStat(name: "GRASP", value: 1, text: String(format: "every enemy within %.0f m held %.0f s", Mech.graspRadius, Mech.graspTime)),
                        BuyStat(name: "ON FOOT", value: 1, text: "can't move; poisoned; mash Jump to tear free"),
                        BuyStat(name: "MECHS", value: Mech.graspSlow, text: "slowed to a crawl, no dash or flight"),
                        BuyStat(name: "AGAIN", value: 0.5, text: String(format: "grows back in %.0f s", Mech.graspCooldown))]
            case .sylvaraUltra:
                return [BuyStat(name: "CONTROL", value: 0.5, text: "12 s of an enemy mech, all its weapons"),
                        BuyStat(name: "AGAIN", value: 0.5, text: "in 60 s"),
                        BuyStat(name: "RISK", value: 1, text: "SYLVARA kneels helpless meanwhile")]
            case .phasmCloak:
                return [BuyStat(name: "CLOAK", value: 1, text: String(format: "%.0f s still, all but gone", Mech.phasmStill)),
                        BuyStat(name: "SNEAK", value: 1, text: "first shot out of it: \(Int(Mech.sneakAttack))x damage")]
            case .phasmCluster:
                return [BuyStat(name: "BOMBLETS", value: 1, text: "\(Mech.bomblets), blanketing \(Int(Mech.bombletSpread * 2)) m across"),
                        BuyStat(name: "BLAST", value: 1, text: "each bigger than a mech rocket's, \(Int(Mech.bombletRadius)) m round"),
                        BuyStat(name: "CARRIED", value: Float(Mech.clusterCarry) / 3, text: "\(Mech.clusterCarry), one back every \(Int(Mech.clusterEvery)) s")]
            case .mechArmor, .anvilArmor:
                guard let sp = mech else { return [] }
                return [BuyStat(name: "ARMOR", value: sp.maxHealth / Mech.mostArmor, text: "+\(Int(sp.maxHealth - sp.baseHealth))")]
            case .antiMechSuit:
                return [BuyStat(name: "SPEED", value: 0.75, text: "1.5x"), BuyStat(name: "JUMP", value: 1, text: "3x, double"),
                        BuyStat(name: "GUNS", value: 1, text: "uzi, rocket pistol"), BuyStat(name: "BLADE", value: 1, text: "laser katana (Q)")]
            case .suitCharge:
                let b = game.player?.suitGuns.battery ?? 1
                return [BuyStat(name: "BATTERY", value: b, text: "\(Int((b * 100).rounded()))% to 100%")]
            case .mechBattery:
                guard let m = game.batteryMech(p) else { return [] }
                return [BuyStat(name: "ARMOR", value: m.health / Swift.max(m.maxHealth, 1), text: "\(Int(m.health.rounded())) to \(Int(m.maxHealth))")]
            case .mobileStation:
                return [BuyStat(name: "CARRY", value: 1, text: "one at a time"), BuyStat(name: "USED BY", value: 1, text: "anyone")]
            case .rockets: return [BuyStat(name: "ROCKETS", value: 0.5, text: "2")]
            default: return []
            }
        }
        if game.mode == .charge && row.code == 5 { return [BuyStat(name: "ARMOR", value: 1, text: "100, and a helmet")] }
        return []
    }

    // MARK: the gunsmith

    private func drawGunsmith(_ ui: UIBatch, _ p: Soldier) {
        let W = ui.size.x, H = ui.size.y
        let leftW: Float = 280
        var ly: Float = 112

        // Which gun: the main gun or the sidearm, or in a territory match the class's gun.
        ui.text("WORK ON", 48, ly, size: 14, color: float4(1, 1, 1, 0.55))
        ly += 22
        let slots = game.mode == .territory ? [0] : [0, 1]
        for slot in slots {
            let t = game.gunsmithTarget(p, slot: slot)
            let label = game.mode == .territory ? "\(p.wantedClass.title)'S GUN" : slot == 0 ? "MAIN GUN" : "SIDEARM"
            let h = hit(48, ly, leftW, 60, name: "slot \(slot)")
            let on = state.slot == slot
            ui.rect(48, ly, leftW, 60, on ? float4(0.9, 0.6, 0.18, 0.9) : h.hover ? float4(1, 1, 1, 0.18) : float4(1, 1, 1, 0.07))
            if h.focused { ui.frame(46, ly - 2, leftW + 4, 64, 2.5, float4(1, 1, 1, 0.95)) }
            ui.text(label, 62, ly + 8, size: 13, color: float4(1, 1, 1, 0.7))
            ui.text(t.map { WeaponDef.def($0.kind).name } ?? "NONE", 62, ly + 27, size: 21, color: float4(1, 1, 1, t == nil ? 0.4 : 1))
            if h.chosen && t != nil && !on {
                state.slot = slot
                state.hover = nil
            }
            ly += 70
        }

        guard let t = game.gunsmithTarget(p, slot: state.slot) else {
            ui.text(game.mode == .territory ? "Choose a class first." : "Nothing in that slot to work on.", W * 0.5 + leftW * 0.5, H * 0.45, size: 24,
                    color: float4(1, 1, 1, 0.6), align: .center)
            return
        }
        let w = WeaponDef.def(t.kind)
        if state.part == .sight && !Sight.allCases.contains(where: { $0 != .iron && $0.fits(w) }) { state.part = .magazine }
        let shown = previewMods(t.mods)

        // The numbers: as they are, and as they would be with the option under the pointer.
        ly += 14
        ui.text("THE GUN", 48, ly, size: 14, color: float4(1, 1, 1, 0.55))
        ly += 24
        let base = game.mode == .territory ? Game.magazine(of: t.kind, level: p.classLevel[p.wantedClass.rawValue]) : w.magazine
        let classDamage = game.mode == .territory ? Game.classDamage(of: t.kind, level: p.classLevel[p.wantedClass.rawValue]) : 1
        func stats(_ m: GunMods) -> [(String, Float, String)] {
            let a = w.aim(with: m.sight)
            let mag = Game.moddedMagazine(base, level: m.magazine)
            var zoom: Float = 1 / a.zoom
            var zoomText = String(format: "%.1fx", zoom)
            if w.hasScope {
                zoom = 4
                zoomText = "SCOPE"
            } else if m.sight.isScope {
                zoom = m.sight.magnification
                zoomText = String(format: "%.0fx SCOPE", zoom)
            }
            return [
                ("DAMAGE", w.damage * classDamage * GunMods.damageScales[m.barrel], String(format: "%.0f", w.damage * classDamage * GunMods.damageScales[m.barrel])),
                ("MAGAZINE", Float(mag), "\(mag)"),
                ("HIP RECOIL", GunMods.hipKick[m.stock] * 100, "\(Int(GunMods.hipKick[m.stock] * 100 + 0.5))%"),
                ("AIMED ZOOM", zoom, zoomText),
                ("AIMED SPREAD", -a.spread, "\(Int(a.spread * 100 + 0.5))%"),
                ("TIME TO AIM", -a.time, String(format: "%.2f s", a.time)),
            ]
        }
        let now = stats(t.mods), then = stats(shown)
        for (i, row) in now.enumerated() {
            ui.rect(48, ly - 4, leftW, 30, float4(1, 1, 1, i % 2 == 0 ? 0.04 : 0.0))
            ui.text(row.0, 58, ly + 2, size: 15, color: float4(1, 1, 1, 0.7))
            let next = then[i]
            if abs(next.1 - row.1) > 1e-4 {
                let better = (next.1 > row.1) == (row.0 != "HIP RECOIL")
                ui.text(next.2, 48 + leftW - 10, ly, size: 19, color: better ? float4(0.55, 1, 0.55, 1) : float4(1, 0.5, 0.42, 1), align: .right)
                ui.text(row.2 + "  >", 48 + leftW - 18 - ui.measure(next.2, size: 19), ly + 2, size: 15, color: float4(1, 1, 1, 0.45), align: .right)
            } else {
                ui.text(row.2, 48 + leftW - 10, ly, size: 19, align: .right)
            }
            ly += 32
        }
        ui.text("Work stays on the gun. Dropped,", 48, ly + 10, size: 13, color: float4(1, 1, 1, 0.45))
        ui.text(game.mode == .territory ? "it's kept for the class's gun." : "it goes with it.", 48, ly + 27, size: 13, color: float4(1, 1, 1, 0.45))

        // The gun, large.
        let areaX = 48 + leftW + 32, areaW = W - areaX - 48
        let pw = Swift.min(areaW, 880), ph = pw * 0.5
        let px = areaX + (areaW - pw) * 0.5, py: Float = 104
        ui.gradient(px, py, pw, ph, top: float4(1, 1, 1, 0.035), bottom: float4(1, 1, 1, 0.0))
        ui.image(renderer.showcaseTexture("gunsmith"), px, py, pw, ph)
        ui.text(w.name, px + 14, py + 10, size: 24, color: float4(1, 1, 1, 0.85))

        // Its parts, marked where they are on it.
        let parts = GunPart.allCases.filter { $0 != .sight || Sight.allCases.contains { $0 != .iron && $0.fits(w) } }
        for part in parts {
            let uv = presenter.showcasePoint(t.kind, turn: gunsmithTurn, presenter.gunsmithPoint(part, kind: t.kind, mods: shown))
            let at = float2(px + uv.x * pw, py + uv.y * ph)
            let label = part.title(on: w)
            let status: String
            switch part {
            case .sight: status = t.mods.sight.title(on: w)
            default: status = t.mods.level(part) == 0 ? "STANDARD" : part.levelTitle(t.mods.level(part))
            }
            // The label sits off the gun: above for what's on top, below for what hangs under.
            let above = part == .sight || part == .barrel
            let lw = Swift.max(ui.measure(label, size: 16), ui.measure(status, size: 13)) + 28 + (part == .sight ? 0 : 40)
            let lh: Float = 46
            var lx = at.x - lw * 0.5
            var lyy = above ? Swift.max(py + 8, at.y - 92) : Swift.min(py + ph - lh - 4, at.y + 52)
            if part == .barrel { lx = at.x - lw * 0.3 }
            if part == .stock { lx = at.x - lw * 0.7 }
            if part == .magazine { lx = at.x - lw * 0.3 }
            // A handgun's grip and magazine are one above the other: the grip's label goes off to the side.
            if part == .stock && w.isHandgun {
                lx = at.x - lw - 70
                lyy = at.y - lh * 0.5
            }
            lx = simd_clamp(lx, px, px + pw - lw)
            let h = hit(lx, lyy, lw, lh, name: "part \(part.title)")
            let hm = hit(at.x - 16, at.y - 16, 32, 32, name: "marker \(part.title)")
            let selected = state.part == part
            let hot = h.hover || hm.hover || h.focused || hm.focused
            let ink = selected ? gold : hot ? float4(1, 1, 1, 1) : float4(1, 1, 1, 0.75)
            let side = part == .stock && w.isHandgun
            let end = side ? float2(lx + lw, lyy + lh * 0.5) : float2(simd_clamp(at.x, lx + 8, lx + lw - 8), above ? lyy + lh : lyy)
            ui.line(at, end, 1.5, ink * float4(1, 1, 1, 0.7))
            ui.disc(at, selected ? 9 : 7, float4(0, 0, 0, 0.55))
            ui.disc(at, selected ? 6 : 4.5, ink)
            ui.rect(lx, lyy, lw, lh, selected ? float4(0.9, 0.6, 0.18, 0.9) : float4(0.02, 0.03, 0.04, hot ? 0.9 : 0.75))
            ui.frame(lx, lyy, lw, lh, 1.5, selected ? gold : float4(1, 1, 1, hot ? 0.6 : 0.2))
            if h.focused || hm.focused { ui.frame(lx - 3, lyy - 3, lw + 6, lh + 6, 2.5, float4(1, 1, 1, 0.95)) }
            ui.text(label, lx + 14, lyy + 6, size: 16)
            ui.text(status, lx + 14, lyy + 26, size: 13, color: float4(1, 1, 1, 0.75))
            if part != .sight {
                for k in 0..<GunMods.maxLevel {
                    let filled = k < t.mods.level(part)
                    ui.rect(lx + lw - 46 + Float(k) * 12, lyy + 18, 9, 9, filled ? float4(1, 1, 1, 0.95) : float4(1, 1, 1, 0.22))
                }
            }
            if (h.chosen || hm.chosen) && !selected {
                state.part = part
                state.hover = nil
            }
            // On a controller, moving onto a part chooses it.
            if (h.focused || hm.focused) && !selected {
                state.part = part
                state.hover = nil
            }
        }

        // What can be done to the chosen part.
        let oy = py + ph + 18
        let part = state.part
        ui.text(part.title(on: w), px, oy, size: 20, color: gold)
        let partNote: String
        switch part {
        case .sight: partNote = w.isHandgun ? "A small red dot or a small digital sight fits on the slide."
            : w.kind == .fal ? "No rail: its own scope clamps to the side of the receiver."
            : w.hasScope ? "Its own scope comes off for the digital one, on a rail of its own."
            : "Fitted on the rail; one at a time, and changing it is paid again."
        case .magazine: partNote = "More rounds in each magazine, and as many magazines."
        case .barrel: partNote = "A better barrel: more damage at every range."
        case .stock: partNote = Attachments.takesLaser(w) ? "A recoil kit: less kick from the hip. The third level adds a laser."
            : "A recoil kit: less kick from the hip. Aimed, the pattern stays the one you learned."
        case .underbarrel: partNote = "A 40 mm launcher under the barrel. It fires the frags you carry."
        case .light: partNote = "A weapon light on the side rail. Hold the attachment key to switch it."
        }
        ui.text(partNote, px + ui.measure(part.title(on: w), size: 20) + 16, oy + 4, size: 14, color: float4(1, 1, 1, 0.6))
        var options: [(value: Int, title: String, note: String)] = []
        if part == .sight {
            for s in Sight.allCases where s.fits(w) { options.append((Int(s.rawValue), s.title(on: w), s.note(on: w))) }
        } else {
            for level in 1...part.maxLevel { options.append((level, part.levelTitle(level, on: w), part.effect(level, on: w))) }
        }
        let n = Float(options.count)
        let gap: Float = 12
        let cw = Swift.min(250, (pw - gap * (n - 1)) / n)
        let cy = oy + 36
        let ch = Swift.max(110, Swift.min(150, H - 110 - cy))
        let cx0 = px + (pw - (cw * n + gap * (n - 1))) * 0.5
        var hovering: (part: GunPart, value: Int)?
        for (i, o) in options.enumerated() {
            let x = cx0 + Float(i) * (cw + gap)
            let offer = game.gunsmithOffer(p, slot: state.slot, part: part, value: o.value)
            let fitted = offer.refusal == "Fitted."
            let canBuy = offer.refusal == nil
            let h = hit(x, cy, cw, ch, name: "option \(part.title) \(o.value)")
            if h.hover || h.focused { hovering = (part, o.value) }
            let a: Float = canBuy || fitted ? 1 : 0.5
            ui.rect(x, cy, cw, ch, fitted ? float4(0.35, 0.8, 0.4, 0.16) : float4(1, 1, 1, h.hover && canBuy ? 0.16 : 0.06))
            ui.rect(x, cy, cw, 3, fitted ? float4(0.5, 1, 0.55, 0.9) : canBuy ? gold : float4(1, 1, 1, 0.2))
            if h.focused { ui.frame(x - 2, cy - 2, cw + 4, ch + 4, 2.5, float4(1, 1, 1, 0.95)) }
            ui.text(o.title, x + 14, cy + 14, size: ui.fit(o.title, size: 18, width: cw - 28), color: float4(1, 1, 1, a))
            // The note in the lines there are over the price, smaller if it needs more of them.
            let room = Swift.max(1, Int((ch - 87) / 17) + 1)
            var ns: Float = 13
            var noteLines = wrap(o.note, width: cw - 28, size: ns)
            while noteLines.count > room && ns > 11 {
                ns -= 1
                noteLines = wrap(o.note, width: cw - 28, size: ns)
            }
            for (k, line) in noteLines.prefix(room).enumerated() {
                ui.text(line, x + 14, cy + 42 + Float(k) * 17, size: ns, color: float4(1, 1, 1, 0.65 * a))
            }
            let foot: String, footColor: float4
            if fitted {
                foot = "FITTED"; footColor = float4(0.6, 1, 0.6, 0.95)
            } else if let why = offer.refusal, why != "Not enough money." {
                foot = why.hasPrefix("Fit level") ? "LOCKED" : why.uppercased(); footColor = float4(1, 1, 1, 0.45)
            } else {
                foot = offer.price == 0 ? "FREE" : "$\(offer.price)"; footColor = canBuy ? money : float4(1, 0.45, 0.4, 0.9)
            }
            let fs = ui.fit(foot, size: 20, width: cw - 28)
            ui.text(foot, x + cw - 14, cy + ch - 30 + (20 - fs) * 0.5, size: fs, color: footColor, align: .right)
            if h.chosen {
                if canBuy {
                    game.buy(Game.modCode(slot: state.slot, part: part, value: o.value))
                } else if let why = offer.refusal, !fitted {
                    refuse(why)
                }
            }
        }
        state.hover = hovering
    }

    /// Breaks text into lines that fit a width.
    private func wrap(_ s: String, width: Float, size: Float) -> [String] {
        let ui = renderer.ui
        var lines: [String] = []
        var line = ""
        for word in s.split(separator: " ") {
            let next = line.isEmpty ? String(word) : line + " " + word
            if ui.measure(next, size: size) > width && !line.isEmpty {
                lines.append(line)
                line = String(word)
            } else {
                line = next
            }
        }
        if !line.isEmpty { lines.append(line) }
        return lines
    }
}
