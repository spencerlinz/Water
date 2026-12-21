import Foundation
import simd

/// Downpour's screen (`Downpour.swift`): each side's lives large at the top with the clock between them, the wait to come
/// back, the river's clock and the way to the lake, and the result. Its colours are the house palette's: Shallows for
/// the storm, Dust Amber for MIDLAND (the dry west), Water for BRAZOS (the wet east), Gold for the river's runners.
extension HUD {
    static let downpourShallows = float4(0.55, 0.82, 1, 1)
    static let downpourGold = float4(1, 0.88, 0.29, 1)
    static let downpourSides = [float4(0.94, 0.68, 0.32, 1), float4(0.2, 0.56, 0.84, 1)]
    static let downpourLow = float4(1, 0.42, 0.36, 1)

    static func downpourSide(_ s: Int) -> float4 { s >= 0 && s < 2 ? downpourSides[s] : float4(1, 1, 1, 1) }

    /// The top of the screen: both sides' lives, large, each in its own colour with a bar of what it has left, the
    /// player's side marked; the clock between them, or in the river its clock and how the running goes. A count that
    /// has just lost a life flashes and swells; one running low pulses red.
    func drawDownpourLives(_ ui: UIBatch, _ d: DownpourState, _ p: Soldier) {
        let W = ui.size.x
        let w: Float = 620, h: Float = 96, x = W * 0.5 - w * 0.5, y: Float = 10
        ui.rect(x, y, w, h, dim)
        for side in 0..<2 {
            let colour = HUD.downpourSide(side)
            let left = side == 0
            let edge = left ? x + 22 : x + w - 22
            let align: UIBatch.Align = left ? .left : .right
            // The side's name, YOU by the player's.
            let name = Downpour.side(side) + (side == p.squad ? (left ? "  (YOU)" : "") : "")
            ui.text(side == p.squad && !left ? "(YOU)  " + Downpour.side(side) : name, edge, y + 8, size: 14, color: colour, align: align)
            // The count.
            let since = d.clock - d.lostAt[side]
            let flash = since >= 0 && since < 0.7 ? 1 - since / 0.7 : 0
            let low = d.phase == .fight && d.lives[side] <= Downpour.livesLow
            var ink = low ? HUD.downpourLow * float4(1, 1, 1, 0.7 + 0.3 * sin(pulse * 7)) : colour
            ink = ink + (float4(1, 1, 1, 1) - ink) * flash
            ui.text("\(d.lives[side])", edge, y + 22 - flash * 4, size: 50 + flash * 8, color: ink, align: align)
            // What it has left of what it started with.
            let bw: Float = 200
            let f = d.livesStart[side] > 0 ? saturate(Float(d.lives[side]) / Float(d.livesStart[side])) : 0
            let bx = left ? x + 22 : x + w - 22 - bw
            ui.rect(bx, y + h - 14, bw, 6, float4(1, 1, 1, 0.12))
            ui.rect(left ? bx : bx + bw * (1 - f), y + h - 14, bw * f, 6, low ? HUD.downpourLow : colour)
        }
        // Between them: LIVES and the clock; in the river, its clock and the running.
        switch d.phase {
        case .fight, .over:
            ui.text("LIVES", W * 0.5, y + 12, size: 14, color: float4(1, 1, 1, 0.55), align: .center)
            let t = Swift.max(0, Downpour.timeLimit - d.clock)
            ui.text(clock(t), W * 0.5, y + 32, size: 30, color: t < 60 ? HUD.downpourLow : white, align: .center)
            ui.text("KILLS \(p.kills)", W * 0.5, y + 70, size: 13, color: float4(1, 1, 1, 0.6), align: .center)
        case .river:
            let mine = p.squad == d.winner
            ui.text(mine ? "STOP THEM" : "MAKE THE RIVER", W * 0.5, y + 12, size: 14, color: mine ? HUD.downpourShallows : HUD.downpourGold, align: .center)
            ui.text(clock(d.riverLeft), W * 0.5, y + 32, size: 30, color: mine ? HUD.downpourShallows : HUD.downpourGold, align: .center)
            let running = game.soldiers.filter { !$0.npc && $0.alive && $0.squad == d.loser }.count
            ui.text("\(running) RUNNING  \(d.escaped.count) AWAY  \(d.caught.count) CAUGHT", W * 0.5, y + 70, size: 12,
                    color: float4(1, 1, 1, 0.7), align: .center)
        }
    }

    /// Everything else of Downpour's on the screen, as the match goes.
    func drawDownpour(_ ui: UIBatch, _ d: DownpourState, _ p: Soldier) {
        let W = ui.size.x, H = ui.size.y
        guard d.phase != .over, !game.matchOver else { return }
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
                ui.text("At your side's station nearest the fight, with everything you've bought.", W * 0.5, H * 0.3 + 42, size: 16,
                        color: float4(1, 1, 1, 0.85), align: .center)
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
        // On foot: their mech, coming or standing; else, once they can pay for the one in their garage, so.
        guard d.phase == .fight, game.mech(piloting: p) == nil else { return }
        let y = H - 150
        if let m = game.ownMech(p) {
            let text = m.landed ? "YOUR \(m.spec.name) STANDS  -  \(inputName(.use)) BESIDE IT TO CLIMB IN" : "YOUR \(m.spec.name) IS COMING DOWN"
            ui.text(text, W * 0.5, y + 2, size: 14, color: HUD.downpourShallows, align: .center)
        } else {
            let kind = game.downpourPick(p)
            if p.money >= kind.spec.price {
                ui.text("YOUR \(kind.spec.name) IS PAID FOR  -  CALL IT DOWN AT A STATION", W * 0.5, y + 2, size: 14,
                        color: HUD.downpourGold * float4(1, 1, 1, 0.75 + 0.25 * sin(pulse * 4)), align: .center)
            }
        }
    }

    /// The match over: both sides' lives left and what they did to each other, the river's count, and the player's side's kills and
    /// deaths.
    func drawDownpourResults(_ ui: UIBatch, _ d: DownpourState, _ p: Soldier) {
        let W = ui.size.x, H = ui.size.y
        let mates = game.soldiers.filter { $0.squad == p.squad && !$0.npc }.sorted { $0.kills > $1.kills }
        let w: Float = 640, x = (W - w) * 0.5, y = H * 0.56
        ui.rect(x, y, w, 44 + 2 * 26 + 34 + Float(mates.count) * 24, float4(0.03, 0.04, 0.05, 0.85))
        for (head, hx) in [("HIRED GUNS", x + w - 330), ("PILOTS", x + w - 230), ("MECHS", x + w - 130), ("LIVES LEFT", x + w - 24)] {
            ui.text(head, hx, y + 14, size: 13, color: float4(1, 1, 1, 0.55), align: .right)
        }
        var ly = y + 40
        for side in [d.winner ?? 0, 1 - (d.winner ?? 0)] {
            let colour = HUD.downpourSide(side)
            ui.text("\(Downpour.side(side))\(side == p.squad ? "  (YOU)" : "")\(side == d.winner ? "  HAS THE STORM" : "")", x + 24, ly, size: 17, color: colour)
            for (i, hx) in [x + w - 330, x + w - 230, x + w - 130].enumerated() {
                ui.text("\(d.tally[side][i])", hx, ly, size: 17, color: float4(1, 1, 1, 0.8), align: .right)
            }
            ui.text("\(d.lives[side])", x + w - 24, ly, size: 17, color: colour, align: .right)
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
