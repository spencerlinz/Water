import Foundation
import simd

/// Downpour's screen (`Downpour.swift`): the score and the clock at the top, each side's way to the goal under it, the
/// cloudburst over the weapon, the wait to come back with the mech picker, the river's clock and the way to the lake,
/// and the result. Its colours are the house palette's: Shallows for the storm, Dust Amber for MIDLAND (the dry west),
/// Water for BRAZOS (the wet east), Gold for a full meter.
extension HUD {
    static let downpourShallows = float4(0.55, 0.82, 1, 1)
    static let downpourGold = float4(1, 0.88, 0.29, 1)
    static let downpourSides = [float4(0.94, 0.68, 0.32, 1), float4(0.2, 0.56, 0.84, 1)]

    static func downpourSide(_ s: Int) -> float4 { s >= 0 && s < 2 ? downpourSides[s] : float4(1, 1, 1, 1) }

    /// The line at the top: the score, or in the river its clock.
    func downpourStageText(_ d: DownpourState, _ p: Soldier) -> (String, float4) {
        switch d.phase {
        case .fight:
            let colour = d.leader.map { HUD.downpourSide($0) } ?? white
            return ("\(Downpour.side(0))  \(d.score[0])   -   \(d.score[1])  \(Downpour.side(1))", colour)
        case .river:
            let t = clock(d.riverLeft)
            return p.squad == d.winner ? ("STOP THEM AT THE RIVER  \(t)", HUD.downpourShallows) : ("MAKE THE RIVER  \(t)", HUD.downpourGold)
        case .over:
            return ("\(Downpour.side(0))  \(d.score[0])   -   \(d.score[1])  \(Downpour.side(1))", white)
        }
    }

    /// The line under it: the time left and the goal, or how the river is going.
    func downpourStanding(_ d: DownpourState, _ p: Soldier) -> String {
        if d.phase == .river {
            let running = game.soldiers.filter { !$0.npc && $0.alive && $0.squad == d.loser }.count
            return "\(running) RUNNING    \(d.escaped.count) AWAY    \(d.caught.count) CAUGHT"
        }
        return "\(clock(Swift.max(0, Downpour.timeLimit - d.clock)))    FIRST TO \(Downpour.goal)    KILLS \(p.kills)"
    }

    /// Everything else of Downpour's on the screen, as the match goes.
    func drawDownpour(_ ui: UIBatch, _ d: DownpourState, _ p: Soldier) {
        let W = ui.size.x, H = ui.size.y
        guard d.phase != .over, !game.matchOver else { return }
        // Each side's way to the goal, under the score.
        if d.phase == .fight {
            let w: Float = 220, y: Float = 76
            for side in 0..<2 {
                let x = side == 0 ? W * 0.5 - 6 - w : W * 0.5 + 6
                ui.rect(x, y, w, 6, dim)
                let f = saturate(Float(d.score[side]) / Float(Downpour.goal))
                ui.rect(side == 0 ? x + w * (1 - f) : x, y, w * f, 6, HUD.downpourSide(side))
            }
            ui.text(p.squad == 0 ? "YOU" : "", W * 0.5 - 6 - w, y + 9, size: 11, color: HUD.downpourSide(0))
            ui.text(p.squad == 1 ? "YOU" : "", W * 0.5 + 6 + w, y + 9, size: 11, color: HUD.downpourSide(1), align: .right)
        }
        if !p.alive {
            centreBusy = true
            if d.escaped.contains(p.id) {
                ui.text("YOU MADE THE RIVER", W * 0.5, H * 0.3, size: 34, color: HUD.downpourShallows, align: .center)
                ui.text("Away downriver. Watch the rest of your side run for it.", W * 0.5, H * 0.3 + 42, size: 16, color: float4(1, 1, 1, 0.85), align: .center)
            } else if d.phase == .river {
                ui.text(p.squad == d.winner ? "DOWN FOR GOOD" : "CAUGHT SHORT OF THE RIVER", W * 0.5, H * 0.3, size: 34, color: HUD.downpourGold, align: .center)
                ui.text("Nobody comes back once the storm is won.", W * 0.5, H * 0.3 + 42, size: 16, color: float4(1, 1, 1, 0.85), align: .center)
            } else if let left = d.back[p.id] {
                ui.text("BACK IN \(Int(left.rounded(.up)))", W * 0.5, H * 0.3, size: 34, color: HUD.downpourShallows, align: .center)
                ui.text("At your own end, on foot, armed. Your cloudburst keeps what it had.", W * 0.5, H * 0.3 + 42, size: 16,
                        color: float4(1, 1, 1, 0.85), align: .center)
            }
            if game.downpourChoosing(p) {
                drawMechPicker(ui, picked: d.pick(of: p, isPlayer: true), when: "the next time you call one down", y: H * 0.62)
            }
            return
        }
        // The way to the lake, for those running for it.
        if d.phase == .river && p.squad == d.loser {
            let at = game.mech(piloting: p)?.pos ?? p.pos
            let lake = Downpour.lakePoint(from: at)
            let to = lake - float2(at.x, at.z)
            let way = abs(to.x) > abs(to.y) ? (to.x > 0 ? "EAST" : "WEST") : (to.y > 0 ? "SOUTH" : "NORTH")
            let text = "LADY BIRD LAKE  \(Int(length(to))) M \(way)"
            let w = ui.measure(text, size: 20) + 34, y = H * 0.2
            ui.rect(W * 0.5 - w * 0.5, y, w, 34, dim)
            ui.rect(W * 0.5 - w * 0.5, y, 4, 34, HUD.downpourGold)
            ui.text(text, W * 0.5, y + 6, size: 20, color: HUD.downpourGold, align: .center)
        }
        // The cloudburst, on foot: over the weapon's panel.
        guard d.phase == .fight, game.mech(piloting: p) == nil else { return }
        let w: Float = 360, x = W * 0.5 - w * 0.5, y = H - 150
        if let m = game.ownMech(p) {
            let text = m.landed ? "YOUR \(m.spec.name) STANDS  -  \(inputName(.use)) BESIDE IT TO CLIMB IN" : "\(m.spec.name) COMING DOWN"
            ui.text(text, W * 0.5, y + 2, size: 14, color: HUD.downpourShallows, align: .center)
            return
        }
        let f = d.meter(of: p.id)
        let full = f >= 1
        ui.rect(x, y + 20, w, 10, dim)
        let colour = full ? HUD.downpourGold * float4(1, 1, 1, 0.75 + 0.25 * sin(pulse * 6)) : HUD.downpourShallows
        ui.rect(x, y + 20, w * f, 10, colour)
        let label = full ? "CLOUDBURST  -  \(inputName(.inventory)) CALLS YOUR \(d.pick(of: p, isPlayer: true).spec.name) DOWN WHERE YOU AIM"
            : "CLOUDBURST  \(Int((f * 100).rounded(.down)))%"
        ui.text(label, W * 0.5, y, size: full ? 16 : 14, color: full ? HUD.downpourGold : float4(1, 1, 1, 0.75), align: .center)
    }

    /// The match over: both sides' scores and how they came, the river's count, and the player's side's kills and
    /// deaths.
    func drawDownpourResults(_ ui: UIBatch, _ d: DownpourState, _ p: Soldier) {
        let W = ui.size.x, H = ui.size.y
        let mates = game.soldiers.filter { $0.squad == p.squad && !$0.npc }.sorted { $0.kills > $1.kills }
        let w: Float = 640, x = (W - w) * 0.5, y = H * 0.56
        ui.rect(x, y, w, 44 + 2 * 26 + 34 + Float(mates.count) * 24, float4(0.03, 0.04, 0.05, 0.85))
        for (head, hx) in [("HIRED GUNS", x + w - 330), ("PILOTS", x + w - 230), ("MECHS", x + w - 130), ("SCORE", x + w - 24)] {
            ui.text(head, hx, y + 14, size: 13, color: float4(1, 1, 1, 0.55), align: .right)
        }
        var ly = y + 40
        for side in [d.winner ?? 0, 1 - (d.winner ?? 0)] {
            let colour = HUD.downpourSide(side)
            ui.text("\(Downpour.side(side))\(side == p.squad ? "  (YOU)" : "")\(side == d.winner ? "  HAS THE STORM" : "")", x + 24, ly, size: 17, color: colour)
            for (i, hx) in [x + w - 330, x + w - 230, x + w - 130].enumerated() {
                ui.text("\(d.tally[side][i])", hx, ly, size: 17, color: float4(1, 1, 1, 0.8), align: .right)
            }
            ui.text("\(d.score[side])", x + w - 24, ly, size: 17, color: colour, align: .right)
            ly += 26
        }
        if let lost = d.loser {
            let runners = game.soldiers.filter { !$0.npc && $0.squad == lost }.count
            ui.text("\(d.escaped.count) of \(runners) of \(Downpour.side(lost)) made the river", x + 24, ly + 6, size: 15, color: HUD.downpourShallows)
        }
        ly += 34
        for s in mates {
            // How a runner's river went: away, caught, or still short of it when it ended.
            let mark = d.escaped.contains(s.id) ? "   MADE THE RIVER" : d.caught.contains(s.id) ? "   CAUGHT"
                : s.squad == d.loser ? "   STRANDED" : ""
            ui.text(s.name, x + 24, ly, size: 16, color: s === p ? HUD.downpourSide(p.squad) : float4(1, 1, 1, 0.85))
            ui.text("\(s.kills) \(s.kills == 1 ? "kill" : "kills")   \(s.deaths) \(s.deaths == 1 ? "death" : "deaths")\(mark)", x + w - 24, ly, size: 16, color: float4(1, 1, 1, 0.75), align: .right)
            ly += 24
        }
    }
}
