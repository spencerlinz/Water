import Carbon.HIToolbox
import Foundation
import simd

/// The inventory (a battle royale's, Mech Royale's and zombie mode's), over the match while it goes on: the four slots
/// on the left (primary, secondary, explosive, healing) with the plate worn, the twelve spaces of the pack in the middle,
/// and a death box being looked through on the right. With the mouse: click a space, then drop it, drop some or split
/// it, or drag it off the pack to drop it (`dragFrame`); click what's in a box to take it; click an explosive or a heal to put it in its slot. With a controller: the
/// d-pad or the left stick moves, A chooses, X drops the stack, Y drops some, RB splits, B closes.
///
/// Nothing here changes the pack itself: what is done is sent to the host (`InvAction`, done by `Game.inventoryAction`),
/// and the pack comes back with the next snapshot. Offline the host is this Mac, and it's done the next frame.
final class InventoryScreen {
    private let game: Game
    private let hud: HUD
    var mouse = float2(-1, -1)
    var clicked = false
    /// Whether the mouse's button is down, for dragging a stack off the pack to drop it.
    var mouseHeld = false
    var usingController = false
    var activate = false
    /// The controller's pointer, moved by the left stick (`GameView.padCursor`): what it is over has the focus, and A
    /// chooses it. Nil while the d-pad steps between choices.
    var pointer: float2?
    /// What the screen asks of the match.
    var send: (InvAction) -> Void = { _ in }
    var useHeal: (Consumable) -> Void = { _ in }
    /// The heal or explosive picked for its slot (sent to the host by the caller, with the soldier's picks set here).
    var picked: () -> Void = {}

    private(set) var isOpen = false
    /// The death box open beside the pack, by loot index.
    private(set) var box: Int?
    /// The space chosen, for the mouse's buttons.
    private(set) var selected: Int?
    private var focus = 0
    private var items: [float4] = []
    private var previousItems: [float4] = []
    /// What the controller's focus was on last frame, for X, Y and RB.
    private var focusedSpace: Int?
    private var focusedLoot: Int?
    /// Where each area was drawn last, by name, for pictures that point at one (`InventoryShots`).
    private(set) var rects: [String: float4] = [:]
    private var notice = ""
    private var noticeAge: Float = 9
    private var time: Float = 0

    /// A space of the pack pressed with the mouse: a click if let go where it was, a drag once moved. A drag let go off
    /// the pack (anywhere but the pack and the slots beside it) drops the whole stack, as DROP ALL does: at the player's
    /// feet, or into the death box open.
    private struct Drag {
        var space: Int
        var item: BagItem
        var from: float2
        var moving = false
        /// Chosen already when pressed: a click lets it go.
        var wasSelected: Bool
    }
    private var drag: Drag?
    /// How far the mouse goes, held, before a press is a drag.
    static let dragStart: Float = 8
    /// What is being dragged, once it moves (for tests and pictures).
    var dragging: BagItem? { drag?.moving == true ? drag?.item : nil }

    init(game: Game, hud: HUD) {
        self.game = game
        self.hud = hud
    }

    /// Opens it, with a death box beside the pack or not.
    func open(box: Int? = nil) {
        isOpen = true
        self.box = box
        selected = nil
        drag = nil
        focus = 0
        noticeAge = 9
        time = 0
    }

    /// For pictures: the controller's focus on the nth area drawn, a space chosen.
    func show(focus: Int? = nil, selected: Int? = nil) {
        if let f = focus { self.focus = f }
        if let s = selected { self.selected = s }
    }

    func close() {
        isOpen = false
        box = nil
        selected = nil
        drag = nil
    }

    /// Once a frame before drawing: closes it when the player can no longer use it, and the box when it's out of reach
    /// or empty.
    func update(dt: Float) {
        guard isOpen else { return }
        time += dt
        noticeAge += dt
        guard let p = game.player, game.hasInventory, p.alive, !p.kit.downed, !p.kit.aboard, game.mech(piloting: p) == nil, !game.matchOver else {
            close()
            return
        }
        if let b = box, !game.canReach(box: b, p) || game.boxContents(b).isEmpty { box = nil }
        if let s = selected, s >= p.kit.bag.stacks.count { selected = nil }
    }

    // MARK: input

    /// A key while it is open (Esc is the caller's).
    func key(_ code: Int, action: GameAction?) {
        guard let p = game.player else { return }
        switch action {
        case .inventory?: close()
        case .drop?:
            if let k = selected { drop(k, p, all: true) }
        case .healUse?: useHeal(p.heal)
        default: break
        }
    }

    /// A controller button while it is open. The inventory's own button and B close it.
    func pad(_ b: PadButton, action: GameAction?) {
        guard let p = game.player else { return }
        if action == .inventory {
            close()
            return
        }
        switch b {
        case .a: activate = true
        case .b: close()
        case .dpadUp: moveFocus(dx: 0, dy: -1)
        case .dpadDown: moveFocus(dx: 0, dy: 1)
        case .dpadLeft: moveFocus(dx: -1, dy: 0)
        case .dpadRight: moveFocus(dx: 1, dy: 0)
        case .x: if let k = focusedSpace { drop(k, p, all: true) }
        case .y: if let k = focusedSpace { drop(k, p, all: false) }
        case .rightBumper: if let k = focusedSpace { split(k, p) }
        default: break
        }
    }

    private func drop(_ k: Int, _ p: Soldier, all: Bool) {
        guard k < p.kit.bag.stacks.count else { return }
        let st = p.kit.bag.stacks[k]
        send(all ? .dropStack(space: k, item: st.item, box: box) : .dropSome(space: k, item: st.item, box: box))
        if all || st.count <= st.item.dropStep { selected = nil }
    }

    private func split(_ k: Int, _ p: Soldier) {
        guard k < p.kit.bag.stacks.count else { return }
        let st = p.kit.bag.stacks[k]
        if st.count < 2 { return refuse("There's only one of it.") }
        if p.kit.bag.free == 0 { return refuse("No free space to split it into.") }
        send(.split(space: k, item: st.item))
    }

    private func refuse(_ why: String) {
        notice = why
        noticeAge = 0
    }

    private func hit(_ x: Float, _ y: Float, _ w: Float, _ h: Float, name: String = "") -> (hover: Bool, focused: Bool, chosen: Bool) {
        let m = mouse
        if !name.isEmpty { rects[name] = float4(x, y, w, h) }
        let hover = !usingController && m.x >= x && m.x <= x + w && m.y >= y && m.y <= y + h
        let pointed = pointer.map { $0.x >= x && $0.x <= x + w && $0.y >= y && $0.y <= y + h } ?? false
        if pointed { focus = items.count }
        let focused = usingController && items.count == focus && (pointer == nil || pointed)
        items.append(float4(x, y, w, h))
        return (hover, focused, (hover && clicked) || (focused && activate))
    }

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

    private let gold = float4(1, 0.8, 0.35, 1)
    private let panel = float4(1, 1, 1, 0.055)
    private func faint(_ a: Float) -> float4 { float4(1, 1, 1, a) }

    /// Draws it, and does what was clicked or chosen. The input for the frame is set first.
    func draw(_ ui: UIBatch) {
        previousItems = items
        items.removeAll(keepingCapacity: true)
        focusedSpace = nil
        focusedLoot = nil
        defer {
            clicked = false
            activate = false
        }
        guard isOpen, let p = game.player else { return }
        let W = ui.size.x, H = ui.size.y
        ui.rect(0, 0, W, H, float4(0.015, 0.02, 0.028, 0.93))
        ui.gradient(0, 0, W, 120, top: float4(0, 0, 0, 0.5), bottom: float4(0, 0, 0, 0))
        ui.text("INVENTORY", 48, 30, size: 34)
        ui.text("$\(p.money)", W - 48, 32, size: 32, color: float4(0.55, 0.95, 0.55, 1), align: .right)
        ui.rect(48, 90, W - 96, 1.5, faint(0.14))

        let top: Float = 112
        let leftW = Swift.min(440, W * 0.28)
        let cell: Float = Swift.min(124, (W - 96 - leftW - 56) * 0.5 / 4)
        let gap: Float = 10
        let packX = 48 + leftW + 28
        let packW = cell * 4 + gap * 3
        let boxX = packX + packW + 28
        let boxW = W - 48 - boxX
        drawSlots(ui, p, x: 48, y: top, w: leftW)
        drawPack(ui, p, x: packX, y: top, cell: cell, gap: gap)
        drawBox(ui, p, x: boxX, y: top, w: boxW, bottom: H - 80)

        if noticeAge < 2.2 {
            let a = saturate((2.2 - noticeAge) * 2)
            ui.text(notice, W * 0.5, H - 78, size: 19, color: float4(1, 0.5, 0.42, a), align: .center)
        }
        let keys = usingController
            ? "Left stick to point   D-pad to step   \(InputCode.padName(.a)) choose   \(InputCode.padName(.x)) drop the stack   \(InputCode.padName(.y)) drop some   "
                + "\(InputCode.padName(.rightBumper)) split   \(InputCode.padName(.b)) close"
            : "Click a space, then drop or split it, or drag it off the backpack to drop it.  Click what's in a box to take it.  \(hud.inputName(.drop)) drops the space chosen.  \(hud.inputName(.inventory)) or Esc closes."
        ui.text(keys, W * 0.5, H - 40, size: 14, color: faint(0.5), align: .center)
        dragFrame(ui, p, slots: float4(48, top, leftW, H - top))
    }

    // MARK: the four slots

    private func header(_ ui: UIBatch, _ title: String, _ key: String, x: Float, y: Float, w: Float) {
        ui.text(title, x + 14, y + 8, size: 13, color: gold)
        if !key.isEmpty { ui.text(key, x + w - 12, y + 8, size: 12, color: faint(0.55), align: .right) }
    }

    private func drawSlots(_ ui: UIBatch, _ p: Soldier, x: Float, y: Float, w: Float) {
        var y = y
        // The guns, each with the button that takes it in hand.
        // The weapon's input goes between them (`GameAction.swap`).
        for (title, kind, slot, key) in [("PRIMARY", p.primary, 0, "-"), ("SECONDARY", p.hasSidearm ? p.sidearm : nil, 1, "-")] {
            let h: Float = 92
            ui.rect(x, y, w, h, panel)
            ui.rect(x, y, 4, h, kind == nil ? faint(0.2) : gold)
            header(ui, title, key == "-" ? "" : key, x: x, y: y, w: w)
            if let k = kind {
                // Its icon, if made, to the left of the rounds.
                ui.icon(k.icon, x + w - 222, y + 28, 96, 30, color: float4(0.92, 0.92, 0.92, 1))
                ui.text(WeaponDef.def(k).name, x + 14, y + 30, size: 22)
                let mods = p.mods[slot]
                let sight = mods.sight == .iron ? "" : mods.sight.title
                let parts = [sight] + GunPart.allCases.dropFirst().compactMap { mods.level($0) > 0 ? "\($0.title) \(mods.level($0))" : nil }
                // A gun with everything on it is drawn smaller to stay in its card.
                let worked = parts.filter { !$0.isEmpty }.joined(separator: "   ")
                ui.text(worked, x + 14, y + 62, size: ui.fit(worked, size: 12, width: w - 28), color: faint(0.55))
                let rounds = AmmoType.of(k)
                ui.text("\(p.mag[slot])", x + w - 74, y + 30, size: 26, align: .right)
                ui.text("/ \(k.ownRounds ? p.reserve[slot] : p.kit.bag.count(rounds.item))", x + w - 68, y + 38, size: 15, color: faint(0.65))
            } else {
                ui.text("EMPTY", x + 14, y + 34, size: 18, color: faint(0.35))
            }
            y += h + 10
        }
        // The explosive slot: the one in it, and all six to choose from.
        let eh: Float = 124
        ui.rect(x, y, w, eh, panel)
        ui.rect(x, y, 4, eh, p.explosive?.color ?? faint(0.2))
        let ek = hud.inputName(.grenade)
        header(ui, "EXPLOSIVE", ek == "-" ? "" : "\(ek)  tap: throw   hold: choose", x: x, y: y, w: w)
        if let e = p.explosive {
            ui.text(e.name, x + 14, y + 28, size: 20, color: e.color)
            if let it = e.item { ui.text("x\(p.kit.bag.count(it))", x + w - 14, y + 30, size: 18, color: faint(0.8), align: .right) }
        } else {
            ui.text("NOTHING TO THROW", x + 14, y + 30, size: 16, color: faint(0.35))
        }
        let chipW = (w - 28 - 5 * 6) / 6
        for (i, e) in Explosive.allCases.enumerated() {
            let cx = x + 14 + Float(i) * (chipW + 6), cy = y + 62
            let have = p.carries(e)
            let h = hit(cx, cy, chipW, 50, name: "explosive \(e.rawValue)")
            let on = p.explosive == e
            ui.rect(cx, cy, chipW, 50, on ? float4(e.color.x * 0.5, e.color.y * 0.5, e.color.z * 0.5, 0.9) : faint(h.hover && have ? 0.16 : 0.06))
            if h.focused { ui.frame(cx - 1.5, cy - 1.5, chipW + 3, 53, 1.5, faint(0.95)) }
            let n = e.item.map { "\(p.kit.bag.count($0))" } ?? (have ? "1" : "-")
            if ui.icon(e.icon, cx + 5, cy + 4, chipW - 10, 26, color: e.color, alpha: have ? 1 : 0.3) {
                ui.text(shortName(e), cx + 4, cy + 34, size: 10, color: faint(have ? 0.85 : 0.3))
                ui.text(n, cx + chipW - 4, cy + 32, size: 13, color: faint(have ? 1 : 0.3), align: .right)
            } else {
                ui.text(shortName(e), cx + chipW * 0.5, cy + 8, size: 11, color: faint(have ? 0.95 : 0.3), align: .center)
                ui.text(n, cx + chipW * 0.5, cy + 24, size: 17, color: faint(have ? 1 : 0.3), align: .center)
            }
            if h.chosen {
                if have {
                    p.explosivePick = e
                    picked()
                } else {
                    refuse("You don't have a \(e.name.lowercased()).")
                }
            }
        }
        y += eh + 10
        // The healing slot: the heal in it, and the four to choose from.
        let hh: Float = 124
        ui.rect(x, y, w, hh, panel)
        let heal = p.heal
        let healCol: (Consumable) -> float4 = { $0.heals > 0 ? float4(0.45, 1, 0.5, 1) : float4(0.4, 0.7, 1, 1) }
        ui.rect(x, y, 4, hh, healCol(heal))
        let hu = hud.inputName(.healUse)
        header(ui, "HEALING", hu == "-" ? "" : "\(hu)  tap: use   hold: choose", x: x, y: y, w: w)
        ui.text(heal.name.uppercased(), x + 14, y + 28, size: 20, color: healCol(heal))
        ui.text("x\(p.kit.bag.count(heal.item))", x + w - 14, y + 30, size: 18, color: faint(0.8), align: .right)
        let hw = (w - 28 - 3 * 6) / 4
        for (i, c) in Consumable.allCases.enumerated() {
            let cx = x + 14 + Float(i) * (hw + 6), cy = y + 62
            let n = p.kit.bag.count(c.item)
            let h = hit(cx, cy, hw, 50, name: "heal \(c.rawValue)")
            let on = heal == c
            let col = healCol(c)
            ui.rect(cx, cy, hw, 50, on ? float4(col.x * 0.4, col.y * 0.4, col.z * 0.4, 0.9) : faint(h.hover && n > 0 ? 0.16 : 0.06))
            if h.focused { ui.frame(cx - 1.5, cy - 1.5, hw + 3, 53, 1.5, faint(0.95)) }
            if ui.icon(c.item.icon, cx + 6, cy + 4, hw - 12, 26, color: col, alpha: n > 0 ? 1 : 0.3) {
                ui.text(c.name.uppercased(), cx + 5, cy + 34, size: 10, color: faint(n > 0 ? 0.85 : 0.3))
                ui.text("\(n)", cx + hw - 5, cy + 32, size: 13, color: faint(n > 0 ? 1 : 0.3), align: .right)
            } else {
                ui.text(c.name.uppercased(), cx + hw * 0.5, cy + 8, size: 11, color: faint(n > 0 ? 0.95 : 0.3), align: .center)
                ui.text("\(n)", cx + hw * 0.5, cy + 24, size: 17, color: faint(n > 0 ? 1 : 0.3), align: .center)
            }
            if h.chosen {
                if n == 0 {
                    refuse("You have no \(c.name.lowercased())s.")
                } else if on && usingController {
                    // On a controller, A on the heal already in the slot uses it.
                    useHeal(c)
                } else {
                    p.healPick = c
                    picked()
                }
            }
        }
        y += hh + 10
        // Worn: the plate (and the anti-mech suit), which take no space.
        let wh: Float = 64
        ui.rect(x, y, w, wh, panel)
        ui.rect(x, y, 4, wh, float4(0.4, 0.7, 1, p.kit.plate > 0 ? 1 : 0.25))
        header(ui, "WORN", "", x: x, y: y, w: w)
        if p.kit.suit {
            ui.text("ANTI-MECH SUIT", x + 14, y + 30, size: 18)
        } else if p.kit.plate > 0 {
            let plate = [LootType.plate1, .plate2, .plate3][p.kit.plate - 1]
            let iw: Float = ui.icon("plate_\(p.kit.plate)", x + 14, y + 26, 30, 30, color: plate.color) ? 38 : 0
            ui.text("SHIELD PLATE  LEVEL \(p.kit.plate)", x + 14 + iw, y + 30, size: 18)
            let bw: Float = 120
            ui.rect(x + w - 14 - bw, y + 34, bw, 10, faint(0.12))
            ui.rect(x + w - 14 - bw, y + 34, bw * saturate(p.kit.shield / Swift.max(p.kit.maxShield, 1)), 10, float4(0.4, 0.7, 1, 1))
        } else {
            ui.text("NO PLATE", x + 14, y + 30, size: 18, color: faint(0.35))
        }
    }

    private func shortName(_ e: Explosive) -> String {
        switch e {
        case .frag: return "FRAG"
        case .flash: return "FLASH"
        case .smoke: return "SMOKE"
        case .rocketLauncher: return "ROCKETS"
        case .grenadeLauncher: return "GREN. L."
        case .station: return "STATION"
        }
    }

    // MARK: the pack

    private func drawPack(_ ui: UIBatch, _ p: Soldier, x: Float, y: Float, cell: Float, gap: Float) {
        let bag = p.kit.bag
        ui.text("BACKPACK", x, y + 4, size: 15, color: gold)
        ui.text("\(bag.used) / \(Bag.spaces) SPACES", x + cell * 4 + gap * 3, y + 4, size: 15, color: bag.free == 0 ? float4(1, 0.55, 0.45, 1) : faint(0.75), align: .right)
        let gy = y + 30
        let ch: Float = cell * 0.86
        for k in 0..<Bag.spaces {
            let cx = x + Float(k % 4) * (cell + gap), cy = gy + Float(k / 4) * (ch + gap)
            let st = k < bag.stacks.count ? bag.stacks[k] : nil
            let h = hit(cx, cy, cell, ch, name: "space \(k)")
            if h.focused { focusedSpace = st == nil ? nil : k }
            let chosen = selected == k
            ui.rect(cx, cy, cell, ch, st == nil ? faint(0.03) : faint(h.hover ? 0.15 : chosen ? 0.13 : 0.07))
            if let st {
                let full = st.count >= st.item.perSpace
                ui.rect(cx, cy, 4, ch, st.item.color)
                // Its icon, if made, filling the right of the space over the count.
                ui.icon(st.item.icon, cx + cell * 0.42, cy + 24, cell * 0.58 - 10, ch - 58, color: st.item.color)
                ui.text(st.item.name, cx + 12, cy + 8, size: 11, color: faint(0.85))
                ui.text("\(st.count)", cx + 12, cy + ch - 46, size: 30, color: full ? faint(1) : faint(0.9))
                ui.text("/ \(st.item.perSpace)", cx + cell - 10, cy + ch - 26, size: 13, color: faint(0.5), align: .right)
                // How full the space is.
                ui.rect(cx + 12, cy + ch - 8, cell - 22, 3, faint(0.1))
                ui.rect(cx + 12, cy + ch - 8, (cell - 22) * Float(st.count) / Float(st.item.perSpace), 3, st.item.color)
            } else {
                ui.frame(cx, cy, cell, ch, 1, faint(0.08))
            }
            if h.focused || chosen { ui.frame(cx - 1.5, cy - 1.5, cell + 3, ch + 3, 1.5, faint(h.focused ? 0.95 : 0.6)) }
            if h.chosen, let st {
                if usingController {
                    // A on a heal uses it; on an explosive, puts it in the slot.
                    if let c = st.item.consumable {
                        useHeal(c)
                    } else if let e = Explosive.allCases.first(where: { $0.item == st.item }) {
                        p.explosivePick = e
                        picked()
                    } else {
                        selected = k
                    }
                } else {
                    // Chosen as it's pressed; let go where it was, a second click lets it go; moved, it's dragged.
                    drag = Drag(space: k, item: st.item, from: mouse, wasSelected: selected == k)
                    selected = k
                }
            }
        }
        // The mouse's buttons, for the space chosen.
        let by = gy + 3 * (ch + gap) + 8
        guard !usingController else {
            if let k = focusedSpace, k < bag.stacks.count { drawSpaceNote(ui, bag.stacks[k], x: x, y: by, w: cell * 4 + gap * 3) }
            return
        }
        let bw = (cell * 4 + gap * 3 - 2 * gap) / 3
        let st = selected.flatMap { $0 < bag.stacks.count ? bag.stacks[$0] : nil }
        let labels = ["DROP ALL", st.map { "DROP \(Swift.min($0.item.dropStep, $0.count))" } ?? "DROP SOME", "SPLIT"]
        for (i, label) in labels.enumerated() {
            let bx = x + Float(i) * (bw + gap)
            let enabled = st != nil && (i < 2 || (st!.count >= 2 && bag.free > 0))
            let h = hit(bx, by, bw, 40, name: "button \(i)")
            ui.rect(bx, by, bw, 40, enabled ? (h.hover ? float4(0.9, 0.6, 0.18, 0.95) : faint(0.12)) : faint(0.04))
            ui.text(label, bx + bw * 0.5, by + 11, size: 15, color: faint(enabled ? 1 : 0.3), align: .center)
            if h.chosen, let k = selected {
                switch i {
                case 0: drop(k, p, all: true)
                case 1: drop(k, p, all: false)
                default: split(k, p)
                }
            }
        }
        if let st { drawSpaceNote(ui, st, x: x, y: by + 52, w: cell * 4 + gap * 3) }
    }

    /// Under the pack: what the stack chosen is for.
    private func drawSpaceNote(_ ui: UIBatch, _ st: BagStack, x: Float, y: Float, w: Float) {
        let p = game.player!
        let note: String
        switch st.item {
        case .lightAmmo, .heavyAmmo, .marksmanAmmo, .rockets, .shells:
            note = p.usesRounds(st.item) ? "Rounds for a gun you carry." : "No gun you carry fires these."
        case .patch, .medpack, .cell, .battery:
            note = "\(hud.inputName(.healUse)) uses the heal in the healing slot."
        case .frag:
            note = p.usesRounds(.frag) ? "Thrown, or fired by your underbarrel launcher." : "Thrown from the explosive slot."
        case .flash, .smoke:
            note = "Thrown from the explosive slot."
        case .station:
            note = "Planted from the explosive slot, on level open ground."
        }
        ui.text(note, x, y, size: 13, color: faint(0.55))
    }

    // MARK: a death box

    private func drawBox(_ ui: UIBatch, _ p: Soldier, x: Float, y: Float, w: Float, bottom: Float) {
        guard w > 160 else { return }
        guard let b = box, let r = game.royale, b < r.loot.count else {
            ui.text("ON YOU", x, y + 4, size: 15, color: gold)
            ui.text("What you drop goes at your feet.", x, y + 34, size: 14, color: faint(0.5))
            ui.text("Open a death box (\(hud.inputName(.use))) to take from it,", x, y + 56, size: 14, color: faint(0.5))
            ui.text("or put things into it.", x, y + 76, size: 14, color: faint(0.5))
            return
        }
        let owner = game.soldiers.first { $0.id == r.loot[b].count }
        ui.text("\((owner?.name ?? "A").uppercased())'S BOX", x, y + 4, size: 15, color: gold)
        ui.text("What you drop goes in it", x + w, y + 6, size: 12, color: faint(0.5), align: .right)
        // Every row in the room there is, thinner for a full box, so nothing in it is out of sight.
        let contents = game.boxContents(b)
        let rowH = Swift.max(24, Swift.min(46, (bottom - y - 30) / Float(Swift.max(contents.count, 1)) - 6))
        let short = rowH < 38
        var ry = y + 30
        for i in contents {
            guard ry + rowH < bottom + 1 else { break }
            let item = r.loot[i]
            let h = hit(x, ry, w, rowH, name: "box \(i)")
            if h.focused { focusedLoot = i }
            ui.rect(x, ry, w, rowH, faint(h.hover ? 0.15 : 0.06))
            ui.rect(x, ry, 4, rowH, item.type.color)
            if h.focused { ui.frame(x - 1.5, ry - 1.5, w + 3, rowH + 3, 1.5, faint(0.95)) }
            let iw: Float = item.type == .gun ? 76 : 44
            let tx = ui.icon(item.icon, x + 12, ry + 6, iw, rowH - 12, color: item.type.color) ? x + 20 + iw : x + 14
            let (note, ok) = takeNote(item, p)
            if short {
                // A thin row: the name alone (the note is said on a click that can't take it).
                ui.text(name(of: item), tx, ry + (rowH - 16 * 1.15) * 0.5, size: 16)
            } else {
                ui.text(name(of: item), tx, ry + 7, size: 16)
                ui.text(note, tx, ry + 27, size: 11, color: ok ? faint(0.5) : float4(1, 0.6, 0.45, 0.85))
            }
            if item.count > 1 && item.type.walkOver { ui.text("x\(item.count)", x + w - 12, ry + (rowH - 18 * 1.15) * 0.5, size: 18, color: faint(0.85), align: .right) }
            if h.chosen {
                if ok { send(.take(loot: i)) } else { refuse(note) }
            }
            ry += rowH + 6
        }
    }

    private func name(of item: LootItem) -> String {
        switch item.type {
        case .gun:
            return WeaponDef.def(item.gun).name + (item.mods.sight == .iron ? "" : "  " + item.mods.sight.title)
        case .plate1, .plate2, .plate3:
            return item.type.name.uppercased() + (item.count >= 2 ? "  \(Int(item.plateCharge))/\(item.plateLevel * 25)" : "")
        default:
            return item.type.name.uppercased()
        }
    }

    /// What taking it would do, and whether it can be taken at all.
    private func takeNote(_ item: LootItem, _ p: Soldier) -> (String, Bool) {
        if let it = BagItem(item.type) {
            if p.kit.bag.room(for: it) >= 1 {
                return (p.kit.bag.room(for: it) >= item.count ? "Fits" : "Part of it fits", true)
            }
            if let k = game.swapPlan(for: it, p) {
                return ("Swaps for your \(p.kit.bag.stacks[k].item.name.lowercased()) (\(p.kit.bag.stacks[k].count))", true)
            }
            return (it == .station ? "One mobile station at a time" : "No room: drop something first", false)
        }
        switch item.type {
        case .gun:
            let def = WeaponDef.def(item.gun)
            if item.gun.isLauncher { return (p.launcher.map { "Swaps for your \(WeaponDef.def($0).name)" } ?? "Goes in the explosive slot", true) }
            if def.isHandgun { return (p.hasSidearm ? "Swaps for your \(WeaponDef.def(p.sidearm).name)" : "Secondary", true) }
            return (p.primary.map { "Swaps for your \(WeaponDef.def($0).name)" } ?? "Primary", true)
        case .plate1, .plate2, .plate3:
            return (p.kit.plate > 0 ? "Swaps for your level \(p.kit.plate) plate" : "Worn", true)
        default:
            return ("", true)
        }
    }

    // MARK: dragging a stack off the pack

    /// Once a frame, after the rest is drawn: follows a stack being dragged and draws it under the pointer. When the
    /// button is let go, drops the stack if it's off the pack and the slots (`InvAction.dropStack`, as DROP ALL, so online
    /// it goes to the host the same way), or, for a press let go where it began, lets a space chosen already go.
    private func dragFrame(_ ui: UIBatch, _ p: Soldier, slots: float4) {
        guard var d = drag else { return }
        let stacks = p.kit.bag.stacks
        // The stack now: in the space it was in, or wherever it is if the pack moved round meanwhile.
        let at = d.space < stacks.count && stacks[d.space].item == d.item ? d.space : stacks.firstIndex { $0.item == d.item }
        guard !usingController, let k = at else {
            drag = nil
            return
        }
        d.space = k
        if !d.moving && length(mouse - d.from) >= InventoryScreen.dragStart { d.moving = true }
        let off = d.moving && offPack(mouse, slots: slots)
        if mouseHeld {
            drag = d
            if d.moving { drawDragged(ui, stacks[k], from: k, off: off) }
            return
        }
        drag = nil
        if !d.moving {
            if d.wasSelected { selected = nil }
        } else if off {
            send(.dropStack(space: k, item: d.item, box: box))
            selected = nil
        }
    }

    /// Whether a point is off the pack: not over its spaces (or just round them), nor over the slots.
    private func offPack(_ m: float2, slots: float4) -> Bool {
        func inside(_ r: float4, pad: Float = 0) -> Bool {
            m.x >= r.x - pad && m.x <= r.x + r.z + pad && m.y >= r.y - pad && m.y <= r.y + r.w + pad
        }
        if inside(slots) { return false }
        guard let a = rects["space 0"], let b = rects["space \(Bag.spaces - 1)"] else { return true }
        return !inside(float4(a.x, a.y, b.x + b.z - a.x, b.y + b.w - a.y), pad: 12)
    }

    /// The stack under the pointer, its space left faint, and what letting go there does.
    private func drawDragged(_ ui: UIBatch, _ st: BagStack, from k: Int, off: Bool) {
        if let r = rects["space \(k)"] { ui.rect(r.x, r.y, r.z, r.w, float4(0.015, 0.02, 0.028, 0.6)) }
        let w: Float = 156, h: Float = 58
        let x = Swift.min(mouse.x + 14, ui.size.x - w - 4), y = Swift.min(mouse.y + 12, ui.size.y - h - 26)
        ui.rect(x, y, w, h, float4(0.07, 0.08, 0.1, 0.94))
        ui.rect(x, y, 4, h, st.item.color)
        ui.icon(st.item.icon, x + w * 0.45, y + 6, w * 0.55 - 8, h - 12, color: st.item.color)
        ui.text(st.item.name, x + 12, y + 7, size: 11, color: faint(0.85))
        ui.text("\(st.count)", x + 12, y + 22, size: 26)
        if off {
            let orange = float4(0.9, 0.6, 0.18, 1)
            ui.frame(x - 1.5, y - 1.5, w + 3, h + 3, 1.5, orange)
            ui.text(box == nil ? "LET GO TO DROP" : "LET GO TO PUT IN THE BOX", x, y + h + 6, size: 12, color: orange)
        }
    }
}
