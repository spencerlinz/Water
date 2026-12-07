import Carbon.HIToolbox
import Foundation
import simd

/// A team match's inventory (Charge, Territory): what the player carries, in a row of cards, each taken in hand by
/// choosing it. Charge mode's charge rides here until it's wanted, and is planted from the hands with the trigger
/// (`ChargeInHand.swift`). The inventory's own button opens it whenever the buy menu isn't to hand (`GameView`); the
/// battle royale's twelve-space inventory is `InventoryScreen`.
final class TeamInventory {
    private let game: Game
    var mouse = float2(-1, -1)
    var clicked = false
    var usingController = false
    var activate = false
    /// The controller's pointer, moved by the left stick (`GameView.padCursor`): the card under it has the focus, and A
    /// takes it. Nil while the d-pad steps along the row.
    var pointer: float2?
    /// Takes something in hand, by `Soldier.holding`'s numbering.
    var take: (Int) -> Void = { _ in }

    private(set) var isOpen = false
    private var focus = 0
    private var cards: [Card] = []
    /// Where each card was drawn last, by name, for tests to click on.
    private(set) var rects: [String: float4] = [:]

    struct Card {
        var slot: Int
        var title: String
        var name: String
        var icon: String?
        var count: Int?
        var color: float4
    }

    init(game: Game) {
        self.game = game
    }

    /// Opens it, the focus on the charge if they carry it, else on what is in their hands.
    func open() {
        guard let p = game.player else { return }
        isOpen = true
        cards = TeamInventory.cards(for: p)
        focus = cards.firstIndex { $0.slot == 7 } ?? cards.firstIndex { $0.slot == p.holding } ?? 0
    }

    func close() {
        isOpen = false
    }

    /// Whether it has anything to offer this soldier now: in a team match, alive and on foot.
    func canOpen(_ p: Soldier) -> Bool {
        !game.hasInventory && p.alive && !p.kit.downed && !p.kit.suit && game.mech(piloting: p) == nil && !game.matchOver
    }

    /// Once a frame: closes when it can no longer be used.
    func update() {
        guard isOpen else { return }
        guard let p = game.player, canOpen(p) else {
            close()
            return
        }
        cards = TeamInventory.cards(for: p)
        if focus >= cards.count { focus = Swift.max(0, cards.count - 1) }
    }

    /// What they carry, as cards in the order the number keys go.
    static func cards(for p: Soldier) -> [Card] {
        var c: [Card] = []
        let gunColor = float4(0.92, 0.92, 0.92, 1)
        if let k = p.primary { c.append(Card(slot: 0, title: "MAIN GUN", name: WeaponDef.def(k).name, icon: k.icon, count: nil, color: gunColor)) }
        if p.hasSidearm { c.append(Card(slot: 1, title: "SIDEARM", name: WeaponDef.def(p.sidearm).name, icon: p.sidearm.icon, count: nil, color: gunColor)) }
        c.append(Card(slot: 4, title: "KNIFE", name: Knife.name, icon: "knife", count: nil, color: gunColor))
        if let l = p.launcher { c.append(Card(slot: 5, title: "LAUNCHER", name: WeaponDef.def(l).name, icon: l.icon, count: nil, color: gunColor)) }
        if p.grenades > 0 { c.append(Card(slot: 2, title: "GRENADE", name: Explosive.frag.name, icon: Explosive.frag.icon, count: p.grenades, color: Explosive.frag.color)) }
        if p.flashbangs > 0 { c.append(Card(slot: 3, title: "GRENADE", name: Explosive.flash.name, icon: Explosive.flash.icon, count: p.flashbangs, color: Explosive.flash.color)) }
        if p.smokes > 0 { c.append(Card(slot: 6, title: "GRENADE", name: Explosive.smoke.name, icon: Explosive.smoke.icon, count: p.smokes, color: Explosive.smoke.color)) }
        if p.hasBomb { c.append(Card(slot: 7, title: "OBJECTIVE", name: "THE CHARGE", icon: nil, count: nil, color: float4(1, 0.8, 0.35, 1))) }
        return c
    }

    // MARK: input

    /// A key while it is open (Esc is the caller's): the inventory's key closes it, a number takes that card, and the
    /// arrows and the movement keys go along the row.
    func key(_ code: Int, action: GameAction?) {
        if action == .inventory {
            close()
            return
        }
        let numbers = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
        if let n = numbers.firstIndex(of: code), n < cards.count {
            choose(cards[n].slot)
            return
        }
        if code == kVK_LeftArrow || action == .left { step(-1) }
        if code == kVK_RightArrow || action == .right { step(1) }
        if code == kVK_Return || code == kVK_Space { activate = true }
    }

    /// A controller button while it is open: the d-pad along the row (the left stick moves the pointer), A takes, B or
    /// the inventory's own button closes.
    func pad(_ b: PadButton, action: GameAction?) {
        if action == .inventory {
            close()
            return
        }
        switch b {
        case .a: activate = true
        case .b: close()
        case .dpadLeft, .leftBumper: step(-1)
        case .dpadRight, .rightBumper: step(1)
        default: break
        }
    }

    private func step(_ d: Int) {
        guard !cards.isEmpty else { return }
        focus = (focus + d + cards.count) % cards.count
    }

    private func choose(_ slot: Int) {
        take(slot)
        close()
    }

    // MARK: drawing

    /// Draws it over the match, and does what was clicked or chosen. The input for the frame is set first.
    func draw(_ ui: UIBatch) {
        defer {
            clicked = false
            activate = false
        }
        rects.removeAll(keepingCapacity: true)
        guard isOpen, let p = game.player, !cards.isEmpty else { return }
        let W = ui.size.x, H = ui.size.y
        let n = Float(cards.count)
        let gap: Float = 12
        let cw = Swift.min(170, (W - 120 - gap * (n - 1)) / n), ch: Float = 150
        let rowW = cw * n + gap * (n - 1)
        let x0 = (W - rowW) * 0.5, y0 = H * 0.5 - ch * 0.5
        ui.rect(0, y0 - 92, W, ch + 170, float4(0.015, 0.02, 0.028, 0.86))
        ui.text("INVENTORY", W * 0.5, y0 - 70, size: 30, align: .center)
        let hint = usingController ? "LEFT STICK  POINT     \(InputCode.padName(.a))  TAKE IN HAND     \(InputCode.padName(.b))  CLOSE" : "CLICK OR 1-\(cards.count) TO TAKE IN HAND     ESC  CLOSE"
        ui.text(hint, W * 0.5, y0 - 30, size: 14, color: float4(1, 1, 1, 0.55), align: .center)
        var chosen: Int?
        // The card under the controller's pointer, if it is out: over none, none is lit and A takes nothing.
        let pointed = pointer.flatMap { m in
            cards.indices.first { i in
                let x = x0 + Float(i) * (cw + gap)
                return m.x >= x && m.x <= x + cw && m.y >= y0 && m.y <= y0 + ch
            }
        }
        if let i = pointed { focus = i }
        let focusShown = pointer == nil || pointed != nil
        for (i, c) in cards.enumerated() {
            let x = x0 + Float(i) * (cw + gap)
            rects["slot\(c.slot)"] = float4(x, y0, cw, ch)
            let hover = !usingController && mouse.x >= x && mouse.x <= x + cw && mouse.y >= y0 && mouse.y <= y0 + ch
            if hover { focus = i }
            let lit = i == focus && (!usingController || focusShown)
            let inHand = p.holding == c.slot
            ui.rect(x, y0, cw, ch, lit ? float4(c.color.x * 0.3, c.color.y * 0.3, c.color.z * 0.3, 0.95) : float4(0.05, 0.06, 0.07, 0.9))
            ui.rect(x, y0, cw, 3, float4(c.color.x, c.color.y, c.color.z, lit ? 1 : 0.5))
            if lit {
                let e: Float = 2
                ui.rect(x - e, y0 - e, cw + 2 * e, e, float4(1, 0.8, 0.35, 1))
                ui.rect(x - e, y0 + ch, cw + 2 * e, e, float4(1, 0.8, 0.35, 1))
                ui.rect(x - e, y0, e, ch, float4(1, 0.8, 0.35, 1))
                ui.rect(x + cw, y0, e, ch, float4(1, 0.8, 0.35, 1))
            }
            ui.text(c.title, x + 10, y0 + 12, size: 11, color: float4(1, 1, 1, 0.5))
            let pictured = c.icon.map { ui.icon($0, x + 12, y0 + 34, cw - 24, 56, color: c.color, alpha: lit ? 1 : 0.85) } ?? false
            if !pictured && c.slot == 7 {
                // No icon made for it: the charge drawn as a block with its light.
                let bx = x + cw * 0.5 - 34, by = y0 + 44
                ui.rect(bx, by, 68, 38, float4(0.28, 0.24, 0.16, 1))
                ui.rect(bx + 6, by + 6, 56, 10, float4(0.12, 0.1, 0.07, 1))
                ui.disc(float2(bx + 54, by + 28), 4, float4(1, 0.25, 0.15, 1))
            }
            ui.text(c.name.uppercased(), x + cw * 0.5, y0 + 104, size: 14, color: float4(1, 1, 1, lit ? 1 : 0.8), align: .center)
            if let k = c.count { ui.text("x\(k)", x + cw - 10, y0 + 12, size: 13, color: float4(1, 1, 1, 0.8), align: .right) }
            if inHand { ui.text("IN HAND", x + cw * 0.5, y0 + 126, size: 10, color: float4(1, 0.8, 0.35, 0.9), align: .center) }
            if hover && clicked { chosen = c.slot }
        }
        if activate, focusShown, cards.indices.contains(focus) { chosen = cards[focus].slot }
        if let s = chosen { choose(s) }
    }
}
