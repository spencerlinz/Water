import Foundation
import simd

/// The inventory on the HUD (a battle royale's, Mech Royale's and zombie mode's): along the bottom right, the four slots
/// (primary, secondary, explosive, healing), each with what is in it and the button that reaches it, the gun in hand's
/// rounds over them, and the inventory's own button with how many of the twelve spaces are used. The explosive slot's
/// wheel while its button is held (`ExplosiveInput`).
extension HUD {
    /// A line over the slots for a moment: why the explosive couldn't be used, say.
    func notice(_ text: String) {
        slotNotice = (text, 0)
    }

    private static let slotW: Float = 162
    private static let slotH: Float = 70
    private static let slotGap: Float = 8

    /// The slots along the bottom right, and the gun in hand over them.
    func drawInventoryKit(_ ui: UIBatch, _ p: Soldier, dt: Float) {
        let W = ui.size.x, H = ui.size.y
        let w = HUD.slotW, h = HUD.slotH, gap = HUD.slotGap
        let y = H - 22 - h
        let suit = p.kit.suit
        let x0 = W - 24 - 4 * w - 3 * gap
        if suit {
            drawSuit(ui, p)
        } else {
            drawGunSlot(ui, p, slot: 0, x: x0, y: y)
            drawGunSlot(ui, p, slot: 1, x: x0 + (w + gap), y: y)
        }
        // In the suit its panel takes the right-hand end: the explosive and healing slots move into the guns' places.
        let ex = suit ? x0 : x0 + 2 * (w + gap)
        drawExplosiveSlot(ui, p, x: ex, y: y)
        drawHealSlot(ui, p, x: ex + w + gap, y: y)
        rightStackTop = Swift.min(rightStackTop, suit ? H - 240 : y - 96)

        // Over the slots: the gun in hand's rounds, large, on the right; on the left the knife and the inventory's keys.
        let top = y - 10
        if !suit {
            if p.knifeInHand {
                ui.text(Knife.name, W - 28, top - 34, size: 20, color: float4(1, 1, 1, 0.8), align: .right)
            } else {
                let wpn = p.weapon
                let mag = wpn.kind == .grenadeLauncher ? p.grenades : p.mag[p.slot]
                let low = wpn.kind.isLauncher ? mag == 0 : mag <= p.magazineSize / 4
                // (The .50's rounds to load are its own: `FiftyCal.swift`.)
                let spare = wpn.kind == .grenadeLauncher ? "FRAGS" : wpn.kind.ownRounds ? "/ \(p.reserve[p.slot])" : "/ \(p.kit.bag.count(AmmoType.of(wpn.kind).item))"
                let sw = ui.measure(spare, size: 20)
                ui.text(spare, W - 28, top - 26, size: 20, color: float4(1, 1, 1, 0.65), align: .right)
                ui.text("\(mag)", W - 36 - sw, top - 42, size: 40, color: low ? float4(1, 0.45, 0.35, 1) : white, align: .right)
                ui.text(wpn.name, W - 44 - sw - ui.measure("\(mag)", size: 40), top - 26, size: 17, color: float4(1, 1, 1, 0.8), align: .right)
                if wpn.kind == .rocketLauncher { drawLock(ui, p) }
                if let line = attachmentLine(p) { ui.text(line, W - 28, top - 64, size: 15, color: float4(1, 1, 1, 0.75), align: .right) }
            }
        }
        let bag = p.kit.bag
        let invKey = inputName(.inventory)
        let knifeKey = inputName(.knife)
        var tags: [(String, String, float4)] = []
        if invKey != "-" { tags.append((invKey, "INVENTORY  \(bag.used)/\(Bag.spaces)", bag.free == 0 ? float4(1, 0.6, 0.45, 1) : float4(1, 1, 1, 0.85))) }
        if !suit && knifeKey != "-" { tags.append((knifeKey, Knife.name.uppercased(), float4(1, 1, 1, p.knifeInHand ? 0.95 : 0.6))) }
        var tx = x0
        for (key, label, col) in tags {
            tx += drawKeyTag(ui, key, label, x: tx, y: top - 22, color: col) + 14
        }
        if var n = slotNotice {
            n.age += dt
            slotNotice = n.age < 2.4 ? n : nil
            let a = saturate((2.4 - n.age) * 2)
            // Over the slots, or in the suit over the two it has (its panel is on the right).
            let nx = suit ? ex + w + gap * 0.5 : x0 + (W - 24 - x0) * 0.5
            ui.text(n.text, nx, suit ? y - 30 : top - 84, size: 15, color: float4(1, 0.6, 0.45, a), align: .center)
        }
        // A heal being used: how far along.
        if let c = p.kit.using {
            // Under the prompts at H * 0.58 to 0.64 (loot, revive, a mech to fight for, the buy station).
            let cx = W * 0.5, by = H * 0.74
            ui.text("USING \(c.name.uppercased())", cx, by - 26, size: 18, align: .center)
            ui.rect(cx - 130, by, 260, 10, dim)
            ui.rect(cx - 128, by + 2, 256 * saturate(p.kit.useT / c.useTime), 6, c.heals > 0 ? float4(0.45, 1, 0.5, 1) : float4(0.4, 0.7, 1, 1))
        }
    }

    /// A button's name in a small box, then what it does. How wide it all is.
    @discardableResult
    func drawKeyTag(_ ui: UIBatch, _ key: String, _ label: String, x: Float, y: Float, color: float4 = float4(1, 1, 1, 0.85)) -> Float {
        let kw = ui.measure(key, size: 12) + 12
        ui.rect(x, y, kw, 18, float4(1, 1, 1, 0.16))
        ui.frame(x, y, kw, 18, 1, float4(1, 1, 1, 0.35))
        ui.text(key, x + kw * 0.5, y + 2, size: 12, color: float4(1, 1, 1, 0.95), align: .center)
        ui.text(label, x + kw + 6, y + 2, size: 12, color: color)
        return kw + 6 + ui.measure(label, size: 12)
    }

    /// One slot's card: its name and button at the top, the stripe in its colour, brighter while it's in hand.
    private func slotCard(_ ui: UIBatch, x: Float, y: Float, title: String, key: String, color: float4, inHand: Bool, empty: Bool) {
        let w = HUD.slotW, h = HUD.slotH
        ui.rect(x, y, w, h, inHand ? float4(0.1, 0.11, 0.12, 0.78) : dim)
        ui.rect(x, y, 3, h, empty ? float4(1, 1, 1, 0.18) : float4(color.x, color.y, color.z, inHand ? 1 : 0.7))
        if inHand { ui.frame(x, y, w, h, 1.5, float4(1, 1, 1, 0.55)) }
        ui.text(title, x + 10, y + 6, size: 10, color: float4(1, 0.8, 0.35, inHand ? 1 : 0.75))
        if key != "-" && !key.isEmpty {
            let kw = ui.measure(key, size: 11) + 10
            ui.rect(x + w - kw - 6, y + 5, kw, 16, float4(1, 1, 1, 0.16))
            ui.frame(x + w - kw - 6, y + 5, kw, 16, 1, float4(1, 1, 1, 0.35))
            ui.text(key, x + w - kw * 0.5 - 6, y + 6, size: 11, align: .center)
        }
    }

    private func drawGunSlot(_ ui: UIBatch, _ p: Soldier, slot: Int, x: Float, y: Float) {
        let kind = slot == 0 ? p.primary : (p.hasSidearm ? p.sidearm : nil)
        let inHand = !p.knifeInHand && p.grenadeInHand == 0 && p.slot == slot
        let color = kind.map { AmmoType.of($0).loot.color } ?? float4(1, 1, 1, 1)
        // The weapon's input switches between the guns.
        slotCard(ui, x: x, y: y, title: slot == 0 ? "PRIMARY" : "SECONDARY", key: inputName(.swap),
                 color: color, inHand: inHand, empty: kind == nil)
        guard let k = kind else {
            ui.text("EMPTY", x + 10, y + 30, size: 15, color: float4(1, 1, 1, 0.3))
            return
        }
        // The gun's icon, if made, low on the right beside its rounds: the name keeps the width.
        ui.icon(k.icon, x + HUD.slotW - 84, y + 44, 76, 22, color: float4(0.92, 0.92, 0.92, 1), alpha: inHand ? 1 : 0.8)
        ui.text(fit(ui, WeaponDef.def(k).name, size: 15, width: HUD.slotW - 20), x + 10, y + 25, size: 15, color: float4(1, 1, 1, inHand ? 1 : 0.8))
        let reserve = k.ownRounds ? p.reserve[slot] : p.kit.bag.count(AmmoType.of(k).item)
        ui.text("\(p.mag[slot])", x + 10, y + 46, size: 15, color: float4(1, 1, 1, 0.9))
        ui.text("/ \(reserve)", x + 14 + ui.measure("\(p.mag[slot])", size: 15), y + 48, size: 12, color: float4(1, 1, 1, 0.55))
    }

    private func drawExplosiveSlot(_ ui: UIBatch, _ p: Soldier, x: Float, y: Float) {
        let e = p.explosive
        let inHand = p.grenadeInHand != 0 || p.holding == 5
        slotCard(ui, x: x, y: y, title: "EXPLOSIVE", key: inputName(.grenade), color: e?.color ?? float4(1, 1, 1, 1), inHand: inHand, empty: e == nil)
        guard let e else {
            ui.text("NONE", x + 10, y + 30, size: 15, color: float4(1, 1, 1, 0.3))
            return
        }
        let pic = slotIcon(ui, e.icon, color: e.color, x: x, y: y, wide: e == .rocketLauncher || e == .grenadeLauncher, alpha: inHand ? 1 : 0.85)
        ui.text(fit(ui, e.name, size: 15, width: HUD.slotW - 20 - pic), x + 10, y + 25, size: 15, color: float4(1, 1, 1, inHand ? 1 : 0.85))
        let count: String
        switch e {
        case .rocketLauncher: count = "\(p.mag[2]) + \(p.kit.bag.count(.rockets)) ROCKETS"
        case .grenadeLauncher: count = "\(p.grenades) FRAGS"
        default: count = "x\(e.item.map { p.kit.bag.count($0) } ?? 0)"
        }
        ui.text(count, x + 10, y + 47, size: 12, color: float4(1, 1, 1, 0.75))
        // How many more there are to choose from, and that holding the button shows them.
        let others = p.explosives.count - 1
        if others > 0 { ui.text("HOLD: \(others) MORE", x + HUD.slotW - 8, y + 49, size: 10, color: float4(1, 1, 1, 0.55), align: .right) }
    }

    private func drawHealSlot(_ ui: UIBatch, _ p: Soldier, x: Float, y: Float) {
        let c = p.heal
        let n = p.kit.bag.count(c.item)
        let col = c.heals > 0 ? float4(0.45, 1, 0.5, 1) : float4(0.4, 0.7, 1, 1)
        slotCard(ui, x: x, y: y, title: "HEALING", key: inputName(.healUse), color: col, inHand: p.kit.using != nil, empty: n == 0)
        let pic = slotIcon(ui, c.item.icon, color: col, x: x, y: y, wide: false, alpha: n > 0 ? 1 : 0.35)
        ui.text(fit(ui, c.name.uppercased(), size: 15, width: HUD.slotW - 20 - pic), x + 10, y + 25, size: 15,
                color: n > 0 ? float4(col.x, col.y, col.z, 1) : float4(1, 1, 1, 0.35))
        ui.text("x\(n)", x + 10, y + 47, size: 12, color: float4(1, 1, 1, n > 0 ? 0.8 : 0.35))
        if p.nextHeal != c { ui.text("HOLD: CHOOSE", x + HUD.slotW - 8, y + 49, size: 10, color: float4(1, 1, 1, 0.55), align: .right) }
    }

    /// A slot's icon, on the right under its button, if it's made: how much narrower that leaves the name (0 without).
    private func slotIcon(_ ui: UIBatch, _ name: String, color: float4, x: Float, y: Float, wide: Bool, alpha: Float) -> Float {
        let w: Float = wide ? 74 : 48
        guard ui.icon(name, x + HUD.slotW - 8 - w, y + 24, w, 24, color: color, alpha: alpha) else { return 0 }
        return w + 6
    }

    /// Text cut short with an ellipsis to fit a width.
    private func fit(_ ui: UIBatch, _ s: String, size: Float, width: Float) -> String {
        if ui.measure(s, size: size) <= width { return s }
        var t = s
        while t.count > 1 && ui.measure(t + "...", size: size) > width { t.removeLast() }
        return t + "..."
    }

    // MARK: the wheel

    /// The explosive slot's wheel, while its button is held: six slices clockwise from the top, the ones not carried
    /// dim, the one pointed at lit, and in the middle what letting go will do.
    func drawExplosiveWheel(_ ui: UIBatch, _ p: Soldier) {
        guard let input = explosiveInput, input.wheelOpen else { return }
        let c = ui.size * 0.5
        let options = ExplosiveInput.wheel
        let n = options.count
        let outer: Float = 160, inner: Float = 58
        let step: Float = 2 * .pi / Float(n)
        let chosen = input.selection
        ui.disc(c, outer + 6, float4(0, 0, 0, 0.3), segments: 48)
        for (i, e) in options.enumerated() {
            let mid: Float = Float(i) * step
            let a0: Float = mid - step * 0.5 + 0.025, a1: Float = mid + step * 0.5 - 0.025
            let have = p.carries(e)
            let on = chosen == e
            let fill: float4 = on && have ? float4(e.color.x * 0.55, e.color.y * 0.55, e.color.z * 0.55, 0.9)
                : on ? float4(0.2, 0.2, 0.22, 0.85) : float4(0.04, 0.05, 0.06, have ? 0.75 : 0.5)
            let parts = 8
            for k in 0..<parts {
                let t0: Float = a0 + (a1 - a0) * Float(k) / Float(parts)
                let t1: Float = a0 + (a1 - a0) * Float(k + 1) / Float(parts)
                let d0 = float2(sin(t0), -cos(t0)), d1 = float2(sin(t1), -cos(t1))
                ui.quad(c + d0 * inner, c + d0 * outer, c + d1 * outer, c + d1 * inner, color: fill)
            }
            let dir = float2(sin(mid), -cos(mid))
            let at = c + dir * ((inner + outer) * 0.5)
            let a: Float = have ? (on ? 1 : 0.85) : 0.3
            let count = e.item.map { "\(p.kit.bag.count($0))" } ?? (have ? "" : "-")
            // With its icon: the picture over the name and the count.
            if ui.icon(e.icon, at.x - 26, at.y - 36, 52, 26, color: e.color, alpha: a) {
                ui.text(wheelName(e), at.x, at.y - 6, size: 11, color: float4(1, 1, 1, a), align: .center)
                if !count.isEmpty { ui.text(count, at.x, at.y + 9, size: 14, color: float4(1, 1, 1, a), align: .center) }
                if p.explosive == e { ui.text("SELECTED", at.x, at.y + 27, size: 9, color: float4(1, 0.8, 0.35, 0.9), align: .center) }
            } else {
                ui.text(wheelName(e), at.x, at.y - 14, size: 12, color: float4(1, 1, 1, a), align: .center)
                if !count.isEmpty { ui.text(count, at.x, at.y + 2, size: 16, color: float4(1, 1, 1, a), align: .center) }
                if p.explosive == e { ui.text("SELECTED", at.x, at.y + 22, size: 9, color: float4(1, 0.8, 0.35, 0.9), align: .center) }
            }
        }
        ui.disc(c, inner - 6, float4(0.03, 0.04, 0.05, 0.82), segments: 32)
        let pointer = input.wheelVector
        if length(pointer) > 0.05 {
            let d = normalize(pointer)
            let side = float2(-d.y, d.x)
            let base = c + d * (inner - 12)
            ui.quad(c + d * (inner - 3), c + d * (inner - 3), base + side * 6, base - side * 6, color: float4(1, 0.8, 0.35, 0.95))
        }
        if let e = chosen {
            ui.text(p.carries(e) ? "TAKE" : "NONE", c.x, c.y - 16, size: 11, color: float4(1, 1, 1, 0.6), align: .center)
            ui.text(wheelName(e), c.x, c.y, size: 12, color: float4(1, 1, 1, p.carries(e) ? 1 : 0.4), align: .center)
        } else {
            ui.text("CANCEL", c.x, c.y - 8, size: 13, color: float4(1, 1, 1, 0.5), align: .center)
        }
    }

    private func wheelName(_ e: Explosive) -> String {
        switch e {
        case .rocketLauncher: return "ROCKET L."
        case .grenadeLauncher: return "GRENADE L."
        case .station: return "STATION"
        default: return e.name
        }
    }

    // MARK: prompts

    /// What Use does with what's in front of the player, when the inventory has a say: a death box to open, or a stack
    /// that doesn't fit to swap for one carried.
    func inventoryPrompt(_ item: LootItem, _ p: Soldier) -> (text: String, sub: String?)? {
        if item.type == .box {
            let owner = game.soldiers.first { $0.id == item.count }
            return ("\(inputName(.use))  OPEN \((owner?.name ?? "A").uppercased())'S BOX", nil)
        }
        guard let it = BagItem(item.type) else { return nil }
        let bag = p.kit.bag
        let room = bag.room(for: it)
        if room > 0 {
            // Rounds picked up with Use: when only some fit, say how many.
            guard room < item.count else { return nil }
            return ("\(inputName(.use))  PICK UP  \(item.type.name.uppercased()) x\(item.count)", "ROOM FOR \(room)")
        }
        guard let k = game.swapPlan(for: it, p) else { return nil }
        let old = bag.stacks[k]
        return ("\(inputName(.use))  SWAP FOR \(item.type.name.uppercased())\(item.count > 1 ? " x\(item.count)" : "")",
                "INVENTORY FULL  -  DROPS YOUR \(old.item.name) (\(old.count))")
    }
}

// MARK: icons

/// Each thing's icon in `Assets/icons` (`Icons`), named as in `art/inventory-icons/BRIEF.md`.
extension BagItem {
    var icon: String {
        ["ammo_light", "ammo_heavy", "ammo_marksman", "rockets", "patch_kit", "med_pack", "shield_cell", "shield_pack", "frag", "flashbang",
         "smoke", "mobile_station", "ammo_shells"][rawValue]
    }
}

extension WeaponKind {
    var icon: String {
        switch self {
        case .pistol: return "gun_pistol"
        case .rifle: return "gun_rifle"
        case .marksman: return "gun_marksman"
        case .carbine: return "gun_carbine"
        case .smg: return "gun_smg"
        case .heavyPistol: return "gun_heavy_pistol"
        case .machineGun: return "gun_machine_gun"
        case .frag: return "frag"
        case .rocketLauncher: return "gun_rocket_launcher"
        case .grenadeLauncher: return "gun_grenade_launcher"
        case .fal: return "gun_fal"
        case .fifty: return "gun_fifty"
        case .pistolShotgun: return "gun_pistol_shotgun"
        case .pumpShotgun: return "gun_pump_shotgun"
        case .autoShotgun: return "gun_auto_shotgun"
        }
    }
}

extension Explosive {
    var icon: String {
        switch self {
        case .rocketLauncher: return WeaponKind.rocketLauncher.icon
        case .grenadeLauncher: return WeaponKind.grenadeLauncher.icon
        default: return item!.icon
        }
    }
}

extension LootItem {
    var icon: String {
        switch type {
        case .gun: return gun.icon
        case .plate1: return "plate_1"
        case .plate2: return "plate_2"
        case .plate3: return "plate_3"
        case .cash: return "cash"
        case .tag: return "dog_tag"
        case .box: return "death_box"
        default: return BagItem(type).map(\.icon) ?? ""
        }
    }
}
