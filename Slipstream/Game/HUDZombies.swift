import Foundation
import simd

/// Zombie mode's screen (`Zombies.swift`): the wave and how many of the dead are left at the top, the breather's clock,
/// the squad in slim rows, what happens to the fallen, and the night's end.
extension HUD {
    static let zombieGreen = float4(0.7, 0.95, 0.32, 1)

    /// The line at the top: the wave on, or the breather's clock before the next.
    func zombieStageText(_ z: ZombieState) -> (String, float4) {
        switch z.phase {
        case .breather:
            return (z.wave == 0 ? "THE DEAD COME IN  \(clock(z.timer))" : "WAVE \(z.wave + 1) IN  \(clock(z.timer))", white)
        case .wave:
            return ("WAVE \(z.wave)", float4(1, 0.5, 0.38, 1))
        case .over:
            return ("WAVE \(z.wave)", float4(0.75, 0.75, 0.75, 1))
        }
    }

    /// The line under it: the dead left this wave, the squad still up, the player's own count.
    func zombieStanding(_ z: ZombieState, _ p: Soldier) -> String {
        let squad = game.soldiers.filter { !$0.npc }
        let up = squad.filter { $0.alive && !$0.kit.downed }.count
        let left = z.phase == .wave ? "ZOMBIES LEFT \(z.left)    " : z.wave > 0 ? "PUT DOWN \(z.killed)    " : ""
        return "\(left)SQUAD \(up)/\(squad.count)    KILLS \(p.kills)"
    }

    /// Out: back at the lodge when the wave is over, if the squad lasts it.
    func drawZombiePrompt(_ ui: UIBatch, _ z: ZombieState, _ p: Soldier) {
        guard !p.alive, z.phase != .over else { return }
        let text = z.phase == .wave ? "You're out. You'll be back at the lodge when this wave is over, if your squad lasts it."
            : "Back at the lodge in a moment."
        ui.text(text, ui.size.x * 0.5, ui.size.y - 122, size: 16, color: float4(0.75, 1, 0.55, 0.9), align: .center)
    }

    /// The squad when it is big: a name, a dot and two thin bars to a row, down the left side.
    func drawSquadRows(_ ui: UIBatch, _ mates: [Soldier], _ p: Soldier, cameraYaw: Float) {
        let H = ui.size.y
        let rowH: Float = 21
        var y = H - 100 - rowH
        for s in mates {
            ui.rect(24, y, 250, rowH - 2, dim)
            ui.disc(float2(33, y + (rowH - 2) * 0.5), 3.5, s.alive ? squadColor(s) : float4(0.5, 0.5, 0.5, 1))
            ui.text(s.name, 42, y + 2, size: 12, color: s.alive ? white : float4(1, 1, 1, 0.4))
            if s.alive && s.kit.downed {
                let reviving = s.kit.reviver >= 0
                let a: Float = reviving ? 1 : 0.6 + 0.4 * sin(pulse * 7)
                ui.text(reviving ? "REVIVING" : "DOWN", 128, y + 3, size: 10, color: float4(1, 0.35, 0.3, a))
                ui.rect(186, y + 7, 80 * saturate(s.kit.bleed / 100), 5, float4(1, 0.3, 0.25, 1))
                let d = s.pos - p.pos
                let ang = wrapAngle(atan2(-d.x, -d.z) - cameraYaw)
                let arrows = ["^", "^>", ">", "v>", "v", "<v", "<", "<^"]
                let k = (Int((-ang / (Float.pi / 4)).rounded()) % 8 + 8) % 8
                ui.text("\(arrows[k]) \(Int(length(float2(d.x, d.z)))) m", 282, y + 2, size: 12, color: float4(1, 0.45, 0.4, 1))
            } else if s.alive {
                ui.rect(150, y + 4, 116, 4, float4(1, 1, 1, 0.12))
                ui.rect(150, y + 4, 116 * saturate(s.kit.shield / 100), 4, float4(0.4, 0.75, 1, 1))
                ui.rect(150, y + 11, 116, 4, float4(1, 1, 1, 0.12))
                ui.rect(150, y + 11, 116 * saturate(s.health / 100), 4, float4(0.92, 0.92, 0.92, 1))
            } else {
                ui.text("OUT TILL THE WAVE ENDS", 150, y + 4, size: 10, color: float4(0.75, 1, 0.55, 0.6))
            }
            y -= rowH
        }
    }

    /// The night over: how far the squad got, and who put down the most.
    func drawZombieResults(_ ui: UIBatch, _ z: ZombieState, _ p: Soldier) {
        let W = ui.size.x, H = ui.size.y
        let squad = game.soldiers.filter { !$0.npc }.sorted { $0.kills > $1.kills }
        let shown = squad.prefix(8)
        let w: Float = 560, x = (W - w) * 0.5, y = H * 0.56
        ui.rect(x, y, w, 64 + Float(shown.count) * 26, float4(0.03, 0.04, 0.05, 0.85))
        let lived = Swift.max(0, z.wave - 1)
        ui.text("\(lived) WAVE\(lived == 1 ? "" : "S") SURVIVED  -  \(z.killed) PUT DOWN", W * 0.5, y + 12, size: 24, color: HUD.zombieGreen, align: .center)
        var ly = y + 50
        for s in shown {
            ui.text(s.name, x + 30, ly, size: 16, color: s === p ? HUD.zombieGreen : white)
            ui.text("\(s.kills) put down   \(Int(s.matchDamage)) damage", x + w - 30, ly, size: 16, color: float4(1, 1, 1, 0.75), align: .right)
            ly += 26
        }
    }
}
