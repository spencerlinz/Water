import Foundation
import simd

/// The anti-mech suit on screen: its two guns, its grapple and its thrusters at the bottom right, in the suit's cyan,
/// and at the crosshair whether the grapple would reach what it is on and whether a rocket would drift onto a mech.
extension HUD {
    static let suitCyan = float4(0.3, 0.95, 1, 1)

    func drawSuit(_ ui: UIBatch, _ p: Soldier) {
        let W = ui.size.x, H = ui.size.y
        let g = p.suitGuns, m = p.motion
        let cyan = HUD.suitCyan
        let faint = float4(1, 1, 1, 0.45)
        let x = W - 344, w: Float = 320, top = H - 196
        ui.rect(x, top, w, 178, dim)
        ui.rect(x, top, 4, 178, cyan)
        ui.text("ANTI-MECH SUIT", x + 16, top + 8, size: 14, color: cyan)
        // Its armour: four bars, filled as far as it holds.
        let shield = g.shield / Suit.shieldMax * Float(Suit.shieldBars)
        for i in 0..<Suit.shieldBars {
            let bx = x + w - 14 - Float(Suit.shieldBars - i) * 34 + 4
            let fill = saturate(shield - Float(i))
            ui.rect(bx, top + 11, 30, 8, float4(1, 1, 1, 0.12))
            if fill > 0 { ui.rect(bx, top + 11, 30 * fill, 8, cyan) }
        }

        // The katana out: what the trigger does, where the combo has got to, and the guard, in place of the guns.
        var y = top + 30
        if p.katana.drawn || p.katana.drawT > 0 {
            ui.text("\(inputName(.fire))  KATANA", x + 16, y + 6, size: 14, color: faint)
            let k = p.katana
            let names = p.katanaFooting ? ["DOWN", "ACROSS", "SPIN"] : ["SWEEP", "CLEAVE"]
            let next = p.katanaFooting ? (k.comboT > 0 || k.strike != nil ? k.comboStep % 3 : 0) : k.airStrikes
            for (i, n) in names.enumerated() {
                let on = i < next || (k.strike != nil && i == next - 1)
                ui.text(n, x + 140 + Float(i) * 58, y + 7, size: 12, color: on ? cyan : (i == next ? white : faint))
            }
            // Right click held: on guard, bullets glancing off the blade.
            y += 21
            ui.text("\(inputName(.scope))  GUARD", x + 16, y + 6, size: 14, color: faint)
            ui.text(k.guarding ? "ON GUARD" : "TURNS \(Int((Katana.deflectShare * 100).rounded()))%", x + w - 14, y + 6, size: 12,
                    color: k.guarding ? cyan : faint, align: .right)
            y += 21
            ui.text("\(inputName(.swap))  GUNS", x + 16, y + 6, size: 14, color: faint)
            ui.text("PUT AWAY", x + w - 14, y + 6, size: 12, color: faint, align: .right)
        } else {
        // The uzi: rounds, or its reload filling.
        ui.text("\(inputName(.fire))  UZI", x + 16, y + 6, size: 14, color: faint)
        if g.uziReload > 0 {
            let f = 1 - saturate(g.uziReload / Suit.uzi.reloadTime)
            ui.rect(x + 140, y + 10, 120, 8, float4(1, 1, 1, 0.15))
            ui.rect(x + 140, y + 10, 120 * f, 8, cyan)
            ui.text("RELOADING", x + w - 14, y + 6, size: 12, color: faint, align: .right)
        } else {
            let low = g.uziMag <= Suit.uzi.magazine / 4
            ui.text("\(g.uziMag)", x + w - 54, y - 2, size: 28, color: low ? float4(1, 0.45, 0.35, 1) : white, align: .right)
            ui.text("/ \(Suit.uzi.magazine)", x + w - 50, y + 8, size: 14, color: faint)
        }

        // The rocket pistol: a pip a rocket.
        y += 32
        ui.text("\(inputName(.scope))  ROCKETS", x + 16, y + 6, size: 14, color: faint)
        if g.rocketReload > 0 {
            let f = 1 - saturate(g.rocketReload / Suit.rocketReload)
            ui.rect(x + 140, y + 10, 120, 8, float4(1, 1, 1, 0.15))
            ui.rect(x + 140, y + 10, 120 * f, 8, float4(1, 0.7, 0.3, 1))
            ui.text("RELOADING", x + w - 14, y + 6, size: 12, color: faint, align: .right)
        } else {
            for k in 0..<Suit.rocketShots {
                let px = x + w - 16 - Float(Suit.rocketShots - k) * 26
                ui.rect(px, y + 6, 20, 14, float4(1, 1, 1, 0.12))
                if k < g.rockets { ui.rect(px + 2, y + 8, 16, 10, float4(1, 0.72, 0.3, 1)) }
            }
        }
        }

        // The grapple: ready, out, holding, or coming back round.
        y += 30
        ui.text("\(inputName(.melee))  GRAPPLE", x + 16, y + 6, size: 14, color: faint)
        let state: String, color: float4
        switch m.hook {
        case .flying: (state, color) = ("FIRING", cyan)
        case .holding: (state, color) = (m.hookRide > 0 ? "ON THE HULL" : "HOOKED", cyan)
        case .none where m.grappleCool > 0: (state, color) = (String(format: "%.1f", m.grappleCool), faint)
        case .none: (state, color) = ("READY", cyan)
        }
        if m.hook == .none && m.grappleCool > 0 {
            let f = 1 - saturate(m.grappleCool / Suit.grappleCooldown)
            ui.rect(x + 140, y + 10, 120, 8, float4(1, 1, 1, 0.15))
            ui.rect(x + 140, y + 10, 120 * f, 8, float4(0.3, 0.95, 1, 0.55))
        }
        ui.text(state, x + w - 14, y + 6, size: 14, color: color, align: .right)

        // The thrusters' double jump: there, or used until they touch down.
        y += 28
        ui.text("\(inputName(.jump)) x2  THRUSTERS", x + 16, y + 6, size: 14, color: faint)
        let ready = m.airJumps < Suit.airJumps
        ui.text(ready ? "READY" : "SPENT", x + w - 14, y + 6, size: 14, color: ready ? cyan : faint, align: .right)

        // The battery: what's left, red once it's low and flashing once it's flat; and the key to step out.
        y += 28
        let b = g.battery
        let flat = b <= 0
        let low = b < 0.2
        let barColor = flat ? float4(1, 0.3, 0.25, 0.6 + 0.4 * sin(pulse * 8)) : low ? float4(1, 0.4, 0.3, 1) : cyan
        ui.text("BATTERY", x + 16, y + 6, size: 14, color: flat || low ? barColor : faint)
        ui.rect(x + 100, y + 10, 140, 8, float4(1, 1, 1, 0.15))
        ui.rect(x + 100, y + 10, 140 * saturate(b), 8, barColor)
        ui.text(flat ? "FLAT" : "\(Int((b * 100).rounded()))%", x + w - 14, y + 6, size: 14, color: flat || low ? barColor : white, align: .right)
        if flat {
            // Over the panel: in the middle it would be under the buy station's prompt, where it's charged.
            ui.text("BATTERY FLAT  -  RECHARGE AT A STATION ($\(Suit.chargePrice / 1000),000)", x + w - 14, top - 40, size: 16, color: barColor,
                    align: .right)
        }
        ui.text("\(inputName(.drop))  STEP OUT", x + w - 14, top - 18, size: 12, color: faint, align: .right)

        drawSuitAim(ui, p)
    }

    /// At the crosshair: a ring when the grapple would bite what it is on, brackets when a rocket would drift onto a mech.
    private func drawSuitAim(_ ui: UIBatch, _ p: Soldier) {
        let c = float2(ui.size.x * 0.5, ui.size.y * 0.5)
        let at = game.suitAim(p, range: Suit.grappleRange + 15, soldiers: false, solid: true)
        let reach = length(at - (p.pos + float3(0, Suit.ropeHeight, 0)))
        if reach <= Suit.grappleRange && p.motion.hook == .none {
            let a: Float = p.motion.grappleCool > 0 ? 0.3 : 0.9
            for k in 0..<12 {
                let t0 = Float(k) / 12 * 2 * .pi, t1 = (Float(k) + 0.55) / 12 * 2 * .pi
                ui.line(c + float2(cos(t0), sin(t0)) * 19, c + float2(cos(t1), sin(t1)) * 19, 1.6, float4(0.3, 0.95, 1, a))
            }
        }
        if game.suitRocketTarget(p) != nil {
            let col = float4(1, 0.72, 0.3, 0.95)
            for (sx, sy) in [(Float(-1), Float(-1)), (1, -1), (1, 1), (-1, 1)] {
                let x = c.x + sx * 34, y = c.y + sy * 34
                ui.rect(sx < 0 ? x : x - 10, y - 1, 10, 2, col)
                ui.rect(x - 1, sy < 0 ? y : y - 10, 2, 10, col)
            }
            ui.text("MECH", c.x, c.y + 40, size: 12, color: col, align: .center)
        }
    }
}
