import Foundation
import simd

/// The heal button's wheel, while it is held (`HealInput`): the four heals, the ones not carried dim, the one pointed at
/// lit, and in the middle what letting go will do. Drawn as the explosive's wheel is.
extension HUD {
    func drawHealWheel(_ ui: UIBatch, _ p: Soldier) {
        guard let input = healInput, input.wheelOpen else { return }
        let c = ui.size * 0.5
        let options = HealInput.wheel
        let n = options.count
        let outer: Float = 150, inner: Float = 56
        let step: Float = 2 * .pi / Float(n)
        let chosen = input.selection
        ui.disc(c, outer + 6, float4(0, 0, 0, 0.3), segments: 48)
        for (i, h) in options.enumerated() {
            let mid: Float = Float(i) * step
            let a0: Float = mid - step * 0.5 + 0.025, a1: Float = mid + step * 0.5 - 0.025
            let count = p.kit.bag.count(h.item)
            let have = count > 0
            let on = chosen == h
            let col = h.item.color
            let fill: float4 = on && have ? float4(col.x * 0.55, col.y * 0.55, col.z * 0.55, 0.9)
                : on ? float4(0.2, 0.2, 0.22, 0.85) : float4(0.04, 0.05, 0.06, have ? 0.75 : 0.5)
            let parts = 10
            for k in 0..<parts {
                let t0: Float = a0 + (a1 - a0) * Float(k) / Float(parts)
                let t1: Float = a0 + (a1 - a0) * Float(k + 1) / Float(parts)
                let d0 = float2(sin(t0), -cos(t0)), d1 = float2(sin(t1), -cos(t1))
                ui.quad(c + d0 * inner, c + d0 * outer, c + d1 * outer, c + d1 * inner, color: fill)
            }
            let dir = float2(sin(mid), -cos(mid))
            let at = c + dir * ((inner + outer) * 0.5)
            let a: Float = have ? (on ? 1 : 0.85) : 0.3
            let name = h.name.uppercased()
            if ui.icon(h.item.icon, at.x - 24, at.y - 36, 48, 26, color: col, alpha: a) {
                ui.text(name, at.x, at.y - 6, size: 11, color: float4(1, 1, 1, a), align: .center)
                ui.text("\(count)", at.x, at.y + 9, size: 14, color: float4(1, 1, 1, a), align: .center)
                if p.heal == h && have { ui.text("SELECTED", at.x, at.y + 27, size: 9, color: float4(1, 0.8, 0.35, 0.9), align: .center) }
            } else {
                ui.text(name, at.x, at.y - 14, size: 12, color: float4(1, 1, 1, a), align: .center)
                ui.text("\(count)", at.x, at.y + 2, size: 16, color: float4(1, 1, 1, a), align: .center)
                if p.heal == h && have { ui.text("SELECTED", at.x, at.y + 22, size: 9, color: float4(1, 0.8, 0.35, 0.9), align: .center) }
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
        if let h = chosen {
            let have = p.kit.bag.count(h.item) > 0
            ui.text(have ? "USE" : "NONE", c.x, c.y - 16, size: 11, color: float4(1, 1, 1, 0.6), align: .center)
            ui.text(h.name.uppercased(), c.x, c.y, size: 11, color: float4(1, 1, 1, have ? 1 : 0.4), align: .center)
        } else {
            ui.text("CANCEL", c.x, c.y - 8, size: 13, color: float4(1, 1, 1, 0.5), align: .center)
        }
    }
}
