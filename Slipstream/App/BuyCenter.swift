import AppKit
import Carbon.HIToolbox
import simd

/// The buy center: what a buy station, the buy zone or (in a territory match) the class list opens. Two pages: the
/// supplies (guns, armour, grenades, heals; in a territory match the classes), and the gunsmith, where the gun is
/// shown large with its parts marked on it, and each part is chosen and worked on. It is played with the mouse (the
/// pointer is freed while it is open), the number keys, or a controller's d-pad, A, B and bumpers.
struct BuyCenterState {
    enum Tab { case supplies, gunsmith }
    var tab = Tab.supplies
    /// The gun being worked on: 0 the main gun, 1 the sidearm.
    var slot = 0
    var part = GunPart.sight
    var time: Float = 0
    var open = false
    /// The option the pointer or the focus is on, shown on the gun and in its numbers before it is bought.
    var hover: (part: GunPart, value: Int)?
    /// The supplies' gun pictures, drawn once each time the center opens.
    var picturesDrawn = false
    /// A refusal to show for a moment: why something couldn't be had.
    var notice = ""
    var noticeAge: Float = 9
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
    /// The controller's focus: an index into the clickable areas drawn last frame.
    var focus = 0
    private var items: [float4] = []
    private var previousItems: [float4] = []
    /// Where each clickable area was last drawn, by name, for tests to click on.
    private(set) var rects: [String: float4] = [:]

    init(game: Game, hud: HUD, presenter: Presenter, renderer: Renderer) {
        self.game = game
        self.hud = hud
        self.presenter = presenter
        self.renderer = renderer
    }

    var isOpen: Bool { state.open }

    // MARK: what's on offer

    func buyRows() -> [BuyRow] {
        let p = game.player!
        switch game.mode {
        case .charge:
            let rifle = WeaponDef.teamRifle(p.team)
            func gun(_ code: Int, _ k: WeaponKind, _ note: String) -> BuyRow {
                let d = WeaponDef.def(k)
                let owned = d.isHandgun ? p.sidearm == k : p.primary == k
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
                gun(6, .machineGun, "100-round belt. Slow to walk with and to reload."),
                BuyRow(code: 7, title: "FRAG GRENADE", note: "Carry \(Game.maxGrenades). \(hud.inputName(.fragSlot)), then fire to throw.",
                       price: Game.grenadePrice, status: p.grenades >= Game.maxGrenades ? "FULL" : nil,
                       enabled: p.grenades < Game.maxGrenades && p.money >= Game.grenadePrice, gun: .frag),
                BuyRow(code: 8, title: "FLASHBANG", note: "Carry 1. Blinds all who see it go off.", price: Game.flashPrice,
                       status: p.flashbangs >= Game.maxFlashbangs ? "FULL" : nil, enabled: p.flashbangs < Game.maxFlashbangs && p.money >= Game.flashPrice),
                gun(9, .fal, "7.62 battle rifle: two body shots. 20 rounds. Takes a 6x scope at the gunsmith."),
            ]
        case .royale:
            return game.royaleShop(for: p).map {
                BuyRow(code: $0.code, title: $0.name, note: $0.note, price: $0.available ? $0.price : nil,
                       status: $0.available ? nil : "-", enabled: $0.available && p.money >= $0.price)
            }
        case .territory:
            var rows: [BuyRow] = []
            for c in SoldierClass.allCases {
                let level = p.classLevel[c.rawValue]
                let has = game.hasClass(p, c)
                let status: String, bright: Bool
                if has { status = p.wantedClass == c ? "CHOSEN" : "YOURS"; bright = true }
                else if game.canUnlock(p, c) { status = p.classUnlocked == 0 ? "FREE" : "UNLOCK"; bright = true }
                else { status = c == .machineGunner && !p.classLevel.contains(where: { $0 > 0 }) ? "NEEDS AN UPGRADE" : "LOCKED"; bright = false }
                let extras = level > 0 ? "  +  " + SoldierClass.upgrades.prefix(level).joined(separator: ", ").lowercased() : ""
                rows.append(BuyRow(code: c.rawValue + 1, title: c.title, note: c.note(for: p.team) + extras, price: nil, status: status,
                                   enabled: bright, gun: c.primary(for: p.team)))
            }
            let level = game.hasClass(p, p.wantedClass) ? p.classLevel[p.wantedClass.rawValue] : 0
            if level < SoldierClass.upgrades.count {
                let more = Game.magazine(of: p.wantedClass, team: p.team, level: level + 1) - Game.magazine(of: p.wantedClass, team: p.team, level: level)
                rows.append(BuyRow(code: 5, title: "UPGRADE \(p.wantedClass.title)",
                                   note: "Adds \(SoldierClass.upgrades[level].lowercased()) and \(more) more round\(more == 1 ? "" : "s") a magazine.",
                                   price: nil, status: game.canUpgrade(p) ? "UPGRADE" : "NEEDS AN ADVANCE", enabled: game.canUpgrade(p)))
            } else {
                rows.append(BuyRow(code: 5, title: "\(p.wantedClass.title) IS FULLY UPGRADED", note: "Spend advances on another class.", price: nil, status: "", enabled: false))
            }
            return rows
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
            state.hover = nil
            state.noticeAge = 9
            if open {
                state.time = 0
                // The gun in hand is the one to work on, unless there is none.
                let p = game.player!
                state.slot = game.mode == .territory ? 0 : (p.slot == 1 || !p.hasPrimary ? 1 : 0)
                if game.mode == .territory && !game.hasClass(p, p.wantedClass) { state.tab = .supplies }
                focus = 0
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
            guard !state.picturesDrawn else { return [] }
            state.picturesDrawn = true
            return buyRows().compactMap { row in
                row.gun.map { ("buy \($0.rawValue)", $0, p.weaponSkins[$0.rawValue], 0.32, GunMods()) }
            }
        case .gunsmith:
            state.picturesDrawn = false
            guard let t = game.gunsmithTarget(p, slot: state.slot) else { return [] }
            return [("gunsmith", t.kind, p.weaponSkins[t.kind.rawValue], gunsmithTurn, previewMods(t.mods))]
        }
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

    /// A key while it is open. Numbers buy from the supplies, Tab turns the page.
    func key(_ code: Int) {
        if code == kVK_Tab {
            switchBuyTab()
            return
        }
        let numbers = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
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

    private func switchBuyTab() {
        state.tab = state.tab == .supplies ? .gunsmith : .supplies
        state.hover = nil
        focus = 0
    }

    private func buySupply(_ row: BuyRow) {
        let chosen = game.buy(row.code)
        // Choosing a class closes the list; an upgrade leaves it open to see what it did.
        if game.mode == .territory && chosen && row.code <= SoldierClass.allCases.count { hud.showBuy = false }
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
        let focused = usingController && items.count == focus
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
        ui.rect(0, 0, W, H, float4(0.015, 0.02, 0.028, 0.82))
        ui.gradient(0, 0, W, 120, top: float4(0, 0, 0, 0.5), bottom: float4(0, 0, 0, 0))

        let title = game.mode == .royale ? "BUY STATION" : game.mode == .territory ? "LOADOUT" : "ARMORY"
        ui.text(title, 48, 30, size: 34)
        ui.text("$\(p.money)", W - 48, 32, size: 32, color: money, align: .right)
        if game.mode == .territory {
            let cost = Game.advanceCost(taken: p.advancesTaken)
            ui.text(game.canAdvance(p) ? "ADVANCE READY" : "\(p.xp) / \(cost) to the next advance", W - 48, 70, size: 15,
                    color: game.canAdvance(p) ? gold : float4(1, 1, 1, 0.6), align: .right)
        }
        // The two pages.
        let tabs: [(BuyCenterState.Tab, String)] = [(.supplies, game.mode == .territory ? "CLASSES" : "SUPPLIES"), (.gunsmith, "GUNSMITH")]
        let tw: Float = 210, th: Float = 46
        var tx = W * 0.5 - tw - 6
        for (tab, label) in tabs {
            let h = hit(tx, 26, tw, th, name: "tab " + label)
            let on = state.tab == tab
            ui.rect(tx, 26, tw, th, on ? float4(0.9, 0.6, 0.18, 0.95) : h.hover ? float4(1, 1, 1, 0.2) : float4(1, 1, 1, 0.08))
            if h.focused { ui.frame(tx - 2, 24, tw + 4, th + 4, 2.5, float4(1, 1, 1, 0.95)) }
            ui.text(label, tx + tw * 0.5, 37, size: 21, align: .center)
            if h.chosen && !on { switchBuyTab() }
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
        let keys = usingController ? "D-pad to move, A to choose, bumpers to turn the page, B to close"
            : "Click to choose.  1-\(buyRows().count) buy supplies.  Tab turns the page.  \(hud.inputName(.buy)) or Esc closes."
        ui.text(keys, W * 0.5, H - 40, size: 14, color: float4(1, 1, 1, 0.5), align: .center)
    }

    private func drawSupplies(_ ui: UIBatch, _ p: Soldier) {
        let W = ui.size.x, H = ui.size.y
        let rows = buyRows()
        let cols = rows.count > 6 ? 4 : 3
        let gap: Float = 16
        let cw = Swift.min(330, (W - 96 - gap * Float(cols - 1)) / Float(cols))
        let hasGuns = rows.contains { $0.gun != nil }
        let ch: Float = hasGuns ? 236 : 150
        let lines = (rows.count + cols - 1) / cols
        let x0 = (W - (cw * Float(cols) + gap * Float(cols - 1))) * 0.5
        let y0: Float = Swift.max(116, (H - 120 - (ch * Float(lines) + gap * Float(lines - 1))) * 0.5 + 40)
        for (i, row) in rows.enumerated() {
            let x = x0 + Float(i % cols) * (cw + gap), y = y0 + Float(i / cols) * (ch + gap)
            let h = hit(x, y, cw, ch, name: "supply \(row.code)")
            let a: Float = row.enabled ? 1 : 0.45
            let chosenClass = row.status == "CHOSEN"
            ui.rect(x, y, cw, ch, float4(1, 1, 1, h.hover && row.enabled ? 0.16 : chosenClass ? 0.13 : 0.06))
            ui.rect(x, y, 4, ch, row.enabled ? gold : float4(1, 1, 1, 0.2))
            if h.focused { ui.frame(x - 2, y - 2, cw + 4, ch + 4, 2.5, float4(1, 1, 1, 0.95)) }
            ui.text("\(i + 1)", x + 18, y + 12, size: 26, color: float4(1, 0.8, 0.35, a))
            ui.text(row.title, x + 48, y + 15, size: 20, color: float4(1, 1, 1, a))
            let pictureH = Swift.min((cw - 40) * 0.5, 120)
            let noteY = hasGuns ? y + 44 + pictureH + 6 : y + 50
            if let g = row.gun {
                ui.image(renderer.showcaseTexture("buy \(g.rawValue)"), x + (cw - pictureH * 2) * 0.5, y + 44, pictureH * 2, pictureH,
                         tint: float4(1, 1, 1, row.enabled || row.status != nil ? 1 : 0.55))
            }
            for (k, line) in wrap(row.note, width: cw - 36, size: 14).prefix(2).enumerated() {
                ui.text(line, x + 18, noteY + Float(k) * 18, size: 14, color: float4(1, 1, 1, 0.65 * a))
            }
            if let status = row.status, !status.isEmpty, status != "-" {
                let good = ["OWNED", "CHOSEN", "YOURS", "FULL", "FREE", "UNLOCK", "UPGRADE"].contains(status)
                ui.text(status, x + cw - 16, y + ch - 32, size: 18, color: good ? float4(0.6, 1, 0.6, 0.95) : float4(1, 1, 1, 0.5), align: .right)
            } else if let price = row.price {
                ui.text("$\(price)", x + cw - 16, y + ch - 34, size: 22, color: p.money >= price ? money : float4(1, 0.45, 0.4, 0.9), align: .right)
            }
            if h.chosen {
                if row.enabled { buySupply(row) } else if let price = row.price, p.money < price { refuse("Not enough money.") }
            }
        }
        if game.mode == .territory {
            let how = "Kills earn \(Game.killPoints), taking an area \(Game.capturePoints): an advance opens a class or upgrades yours. Kills and areas taken pay money for the gunsmith."
            ui.text(how, W * 0.5, H - 70, size: 14, color: float4(1, 1, 1, 0.6), align: .center)
        } else if game.mode == .royale {
            ui.text("Kills, knockdowns and squad wipes pay. The gunsmith works on the gun itself: dropped, the work goes with it.",
                    W * 0.5, H - 70, size: 14, color: float4(1, 1, 1, 0.6), align: .center)
        }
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
        let base = game.mode == .territory ? Game.magazine(of: p.wantedClass, team: p.team, level: p.classLevel[p.wantedClass.rawValue]) : w.magazine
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
                ("DAMAGE", w.damage * GunMods.damageScales[m.barrel], String(format: "%.0f", w.damage * GunMods.damageScales[m.barrel])),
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
        ui.text(game.mode == .territory ? "it's kept for the class." : "it goes with it.", 48, ly + 27, size: 13, color: float4(1, 1, 1, 0.45))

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
            case .sight: status = t.mods.sight.title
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
        case .sight: partNote = w.isHandgun ? "A small red dot fits on the slide."
            : w.kind == .fal ? "No rail: its own scope clamps to the side of the receiver."
            : "Fitted on the rail; one at a time, and changing it is paid again."
        case .magazine: partNote = "More rounds in each magazine, and as many magazines."
        case .barrel: partNote = "A better barrel: more damage at every range."
        case .stock: partNote = "A recoil kit: less kick from the hip. Aimed, the pattern stays the one you learned."
        }
        ui.text(partNote, px + ui.measure(part.title(on: w), size: 20) + 16, oy + 4, size: 14, color: float4(1, 1, 1, 0.6))
        var options: [(value: Int, title: String, note: String)] = []
        if part == .sight {
            for s in Sight.allCases where s.fits(w) { options.append((Int(s.rawValue), s.title, s.note)) }
        } else {
            for level in 1...GunMods.maxLevel { options.append((level, part.levelTitle(level), part.effect(level, on: w))) }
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
            ui.text(o.title, x + 14, cy + 14, size: 18, color: float4(1, 1, 1, a))
            for (k, line) in wrap(o.note, width: cw - 28, size: 13).prefix(3).enumerated() {
                ui.text(line, x + 14, cy + 42 + Float(k) * 17, size: 13, color: float4(1, 1, 1, 0.65 * a))
            }
            let foot: String, footColor: float4
            if fitted {
                foot = "FITTED"; footColor = float4(0.6, 1, 0.6, 0.95)
            } else if let why = offer.refusal, why != "Not enough money." {
                foot = why.hasPrefix("Fit level") ? "LOCKED" : why.uppercased(); footColor = float4(1, 1, 1, 0.45)
            } else {
                foot = offer.price == 0 ? "FREE" : "$\(offer.price)"; footColor = canBuy ? money : float4(1, 0.45, 0.4, 0.9)
            }
            ui.text(foot, x + cw - 14, cy + ch - 30, size: 20, color: footColor, align: .right)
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
