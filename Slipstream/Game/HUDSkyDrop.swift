import Foundation
import simd

/// A mech coming down out of the sky (`SkyDrop.swift`), on the screen: "SYLVARA ENTERS THE BATTLEFIELD" across the top,
/// red for the enemy's and in the side's own colour for the player's own side's, and a mark on each one hanging or
/// falling, its name over it, wherever it is in view.
extension HUD {
    func drawSkyCallout(_ ui: UIBatch, _ p: Soldier) {
        let W = ui.size.x, H = ui.size.y
        let downpour = game.royale?.downpour != nil
        func ink(_ squad: Int, enemy: Bool) -> float4 {
            enemy ? float4(1, 0.36, 0.3, 1) : downpour ? HUD.downpourSide(squad) : float4(0.55, 0.82, 1, 1)
        }
        // Each one in the sky: a mark on it, and its name.
        if let v = commsView(ui) {
            for m in game.mechs where m.skyH > 0 && !m.landed && !m.wrecked {
                let enemy = m.squad != p.squad
                let top = m.pos + float3(0, m.dropLift + m.spec.height + 4, 0)
                let (at, front) = v.project(top)
                guard front, at.x > -40, at.x < W + 40, at.y > -40, at.y < H + 40 else { continue }
                let c = ink(m.squad, enemy: enemy)
                let a: Float = m.skyFalling ? 1 : 0.7 + 0.3 * sin(pulse * 5)
                // A down-pointing wedge over it.
                ui.rect(at.x - 9, at.y - 4, 18, 3, c * float4(1, 1, 1, a))
                ui.rect(at.x - 5, at.y, 10, 3, c * float4(1, 1, 1, a))
                ui.rect(at.x - 1.5, at.y + 4, 3, 4, c * float4(1, 1, 1, a))
                let what = m.skyFalling ? "\(m.spec.name)  INCOMING" : m.spec.name
                ui.text(what, at.x, at.y - 24, size: 14, color: c * float4(1, 1, 1, a), align: .center)
            }
        }
        // The latest arrival, told across the top.
        guard let c = game.skyCalloutShowing else { return }
        let age = game.time - c.at
        let a = saturate(age * 6) * saturate((Game.skyCalloutTime - age) * 2)
        let colour = ink(c.squad, enemy: c.enemy)
        let title = "\(c.kind.spec.name) ENTERS THE BATTLEFIELD"
        let who = game.soldier(c.owner).map { c.owner == p.id ? "YOURS" : (c.enemy ? "ENEMY" : "FRIENDLY") + "  -  " + $0.name.uppercased() }
            ?? (c.enemy ? "ENEMY" : "FRIENDLY")
        let y: Float = downpour ? 196 : 92
        let size: Float = 30 + 6 * saturate(1 - age * 3)
        let w = ui.measure(title, size: size) + 60
        ui.rect(W * 0.5 - w * 0.5, y, w, 66, float4(0, 0, 0, 0.55 * a))
        ui.rect(W * 0.5 - w * 0.5, y, w, 3, colour * float4(1, 1, 1, a))
        ui.text(title, W * 0.5, y + 8, size: size, color: colour * float4(1, 1, 1, a), align: .center)
        ui.text(who, W * 0.5, y + 44, size: 14, color: float4(1, 1, 1, 0.8 * a), align: .center)
    }
}
