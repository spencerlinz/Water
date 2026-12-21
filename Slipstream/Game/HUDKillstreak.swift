import Foundation
import simd

/// Mech Killstreak's screen (`MechKillstreak.swift`): the squad's streak and the leader's at the top, every squad's
/// streak in the top-left corner, the opening's clock, the wait to come back in and the mech picker while it can be
/// changed.
extension HUD {
    static let killstreakOrange = float4(1, 0.62, 0.2, 1)
    /// The tide's (`Mech.tide`): a squad back from a streak that reached the tidemark.
    static let tideBlue = float4(0.36, 0.82, 1, 1)

    /// The line at the top: the opening's clock, then the squad's streak out of the goal.
    func killstreakStageText(_ k: KillstreakState, _ p: Soldier) -> (String, float4) {
        if k.opening > 0 { return ("MECH KILLSTREAK  STARTS IN \(Int(k.opening.rounded(.up)))", HUD.killstreakOrange) }
        let mine = k.streak(of: p.squad)
        let who = (game.royale?.solo == true ? "YOUR STREAK" : "SQUAD STREAK")
        // On the tide (`Mech.tide`), it says so.
        if k.riding.contains(p.squad) { return ("ON THE TIDE    \(who)  \(mine) / \(Killstreak.goal)", HUD.tideBlue) }
        return ("\(who)  \(mine) / \(Killstreak.goal)", mine >= Killstreak.goal - 3 ? HUD.killstreakOrange : white)
    }

    /// The line under it: who leads (if not the player's squad), the squads' best, the player's own kills.
    func killstreakStanding(_ k: KillstreakState, _ p: Soldier) -> String {
        let kills = "KILLS \(p.kills)"
        guard let lead = k.leader, lead.streak > 0 else { return "FIRST TO \(Killstreak.goal) WINS    \(kills)" }
        if lead.squad == p.squad || k.streak(of: p.squad) == lead.streak { return "YOU LEAD    \(kills)" }
        return "LEADER  \(killstreakSquadName(lead.squad)) AT \(lead.streak)    \(kills)"
    }

    /// A squad as the screen names it: its one member's name when everyone is on their own.
    func killstreakSquadName(_ squad: Int) -> String {
        if game.royale?.solo == true, let s = game.soldiers.first(where: { $0.squad == squad && !$0.npc }) { return s.name.uppercased() }
        return "SQUAD \(squad + 1)"
    }

    /// The squads' streaks, always in the top-left corner: the longest first, each with a dot for everyone in it (lit
    /// while they stand), its way to the goal and its best. The player's squad is lit, and put at the foot when it isn't
    /// among the first few.
    func drawKillstreakBoard(_ ui: UIBatch, _ k: KillstreakState, _ p: Soldier) {
        guard k.winner == nil, !game.matchOver, !showBuy else { return }
        let people = game.soldiers.filter { !$0.npc }
        let squads = k.streak.indices.filter { sq in people.contains { $0.squad == sq } }
        guard !squads.isEmpty else { return }
        let ranked = squads.sorted { (k.streak[$0], k.best[$0], -$0) > (k.streak[$1], k.best[$1], -$1) }
        var rows = Array(ranked.prefix(5))
        if !rows.contains(p.squad), ranked.contains(p.squad) { rows.append(p.squad) }
        let x: Float = 24, w: Float = 290, rowH: Float = 26
        var y: Float = 20
        ui.rect(x, y, w, 24, dim)
        ui.text(game.royale?.solo == true ? "STREAKS" : "SQUAD STREAKS", x + 12, y + 4, size: 14, color: HUD.killstreakOrange)
        ui.text("FIRST TO \(Killstreak.goal)", x + w - 12, y + 6, size: 11, color: float4(1, 1, 1, 0.55), align: .right)
        y += 26
        for sq in rows {
            let place = (ranked.firstIndex(of: sq) ?? 0) + 1
            let mine = sq == p.squad
            let streak = k.streak[sq]
            ui.rect(x, y, w, rowH - 2, mine ? float4(0.3, 0.19, 0.06, 0.8) : dim)
            if mine { ui.rect(x, y, 3, rowH - 2, HUD.killstreakOrange) }
            ui.text("\(place)", x + 12, y + 5, size: 12, color: float4(1, 1, 1, 0.5))
            let name = String(killstreakSquadName(sq).prefix(14)) + (mine ? "  (YOU)" : "")
            ui.text(name, x + 32, y + 4, size: 13, color: mine ? HUD.killstreakOrange : white)
            for (i, s) in people.filter({ $0.squad == sq }).prefix(5).enumerated() {
                ui.disc(float2(x + 156 + Float(i) * 9, y + 11), 3, s.alive ? float4(0.6, 1, 0.62, 0.95) : float4(1, 1, 1, 0.2))
            }
            if k.riding.contains(sq) {
                ui.text("ON THE TIDE", x + w - 46, y + 6, size: 10, color: HUD.tideBlue, align: .right)
            } else if k.best[sq] > streak {
                ui.text("BEST \(k.best[sq])", x + w - 46, y + 6, size: 10, color: float4(1, 1, 1, 0.45), align: .right)
            }
            let near = streak >= Killstreak.goal - 3
            ui.text("\(streak)", x + w - 12, y + 2, size: 17, color: near ? HUD.killstreakOrange : white, align: .right)
            // Its way to the goal, along the foot of the row.
            ui.rect(x + 3, y + rowH - 4, (w - 6) * Float(Swift.min(streak, Killstreak.goal)) / Float(Killstreak.goal), 2,
                    mine || near ? HUD.killstreakOrange : float4(1, 1, 1, 0.45))
            // The tidemark on it, lit once they've reached it.
            let at = x + 3 + (w - 6) * Float(Killstreak.tidemark) / Float(Killstreak.goal)
            ui.rect(at - 1, y + rowH - 7, 2, 5, k.marked.contains(sq) ? HUD.tideBlue : float4(1, 1, 1, 0.35))
            y += rowH
        }
    }

    /// The opening and the time out: who still stands, how long once the squad is down, and the mech picker.
    func drawKillstreakPrompt(_ ui: UIBatch, _ k: KillstreakState, _ p: Soldier) {
        let W = ui.size.x, H = ui.size.y
        guard k.winner == nil, !game.matchOver, !showBuy else { return }
        if k.opening > 0 || !p.alive { centreBusy = true }
        if k.opening > 0 {
            ui.text("PICK YOUR MECH", W * 0.5, H * 0.3, size: 34, color: HUD.killstreakOrange, align: .center)
            // Two lines, narrow enough to stay clear of the kill feed on the right.
            ui.text("Wreck \(Killstreak.goal) enemy mechs before your whole squad goes down.",
                    W * 0.5, H * 0.3 + 42, size: 16, color: float4(1, 1, 1, 0.85), align: .center)
            ui.text("Buy the fallen back at a station; lose everyone and the streak goes back to 0.",
                    W * 0.5, H * 0.3 + 64, size: 16, color: float4(1, 1, 1, 0.85), align: .center)
            ui.text("Reach a streak of \(Killstreak.tidemark) and it isn't all lost: your next life is on the tide, every upgrade a mark higher.",
                    W * 0.5, H * 0.3 + 90, size: 16, color: HUD.tideBlue, align: .center)
        } else if !p.alive {
            let left = k.back[p.id] ?? 0
            // Out for as long as a squadmate stands; the clock starts only when the last of them is down.
            let standing = game.soldiers.filter { $0.squad == p.squad && $0.alive && !$0.npc && $0 !== p }.count
            if spectate.falling == false || left > 0 {
                let title = left > 0 ? "BACK IN \(Int(left.rounded(.up)))" : standing > 0 ? "OUT TILL YOU'RE BOUGHT BACK" : "BACK IN A MOMENT"
                ui.text(title, W * 0.5, H * 0.3, size: 34, color: HUD.killstreakOrange, align: .center)
                let line: String
                if standing > 0 && left <= 0 {
                    let who = standing == 1 ? "1 squadmate still stands" : "\(standing) of your squad still stand"
                    line = "\(who): the streak goes on. One can buy you back at a station for $\(Killstreak.buyBackPrice). All down, you all come back at 0."
                } else {
                    line = game.royale?.solo == true ? "Wrecked: the streak is back to 0." : "Your squad was wiped out: the streak is back to 0. All of you come in together."
                }
                ui.text(line, W * 0.5, H * 0.3 + 42, size: 16, color: float4(1, 1, 1, 0.85), align: .center)
                if k.tideNext(p.squad) {
                    ui.text("You reached \(Killstreak.tidemark): you come back ON THE TIDE, every upgrade a mark higher.", W * 0.5, H * 0.3 + 66, size: 16,
                            color: HUD.tideBlue, align: .center)
                }
            }
            // The upgrades can be bought from here (`Game.killstreakGarage`).
            if let m = game.killstreakGarage(p) {
                let text = "\(inputName(.buy))  BUY UPGRADES FOR YOUR \(m.spec.name)    $\(p.money)"
                let w = ui.measure(text, size: 18) + 40, y = H * 0.62 - 50
                ui.rect(W * 0.5 - w * 0.5, y, w, 32, dim)
                ui.rect(W * 0.5 - w * 0.5, y, 4, 32, float4(0.55, 0.95, 0.55, 1))
                ui.text(text, W * 0.5, y + 6, size: 18, align: .center)
            }
        }
        if game.killstreakChoosing(p) {
            drawMechPicker(ui, picked: k.pick(of: p, isPlayer: true), when: k.opening > 0 ? "now" : "when you come back in", y: H * 0.62)
        }
    }

    /// The mechs in a row, the one picked lit, with the key for each. (Downpour's picker too: `HUDDownpour.swift`.)
    func drawMechPicker(_ ui: UIBatch, picked: Mech.Kind, when: String, y: Float) {
        let W = ui.size.x
        let n = Float(Killstreak.kinds.count)
        let w: Float = 176, gap: Float = 10
        var x = W * 0.5 - (n * w + (n - 1) * gap) * 0.5
        let notes: [Mech.Kind: String] = [
            .standard: "Rotary cannon, rockets, sword",
            .anvil: "Heavy. Plasma fists, smash",
            .sylvara: "Flies. Charged sniper",
            .cleric: "20,000 armor. Spear, shield",
            .phasm: "Fastest. Cloak, pistol, climbs",
            .seeker: "20,000. Punches, throws, vines",
            .raijin: "Quick. Katana combo, stab, beam",
        ]
        for (i, kind) in Killstreak.kinds.enumerated() {
            let on = kind == picked
            ui.rect(x, y, w, 74, on ? float4(0.32, 0.2, 0.06, 0.9) : dim)
            if on { ui.frame(x, y, w, 74, 2.5, HUD.killstreakOrange) }
            ui.text("\(i + 1)", x + 10, y + 8, size: 15, color: float4(1, 1, 1, 0.55))
            ui.text(kind.spec.name, x + w * 0.5, y + 10, size: 22, color: on ? HUD.killstreakOrange : white, align: .center)
            let note = notes[kind] ?? ""
            ui.text(note, x + w * 0.5, y + 44, size: Swift.min(12, 12 * (w - 12) / Swift.max(ui.measure(note, size: 12), 1)), color: float4(1, 1, 1, on ? 0.9 : 0.6), align: .center)
            x += w + gap
        }
        ui.text("1 - \(Killstreak.kinds.count) or \(inputName(.swap)) to change. You'll be in it \(when).", W * 0.5, y + 84, size: 14, color: float4(1, 1, 1, 0.7),
                align: .center)
    }

    /// The match won: every squad by its streak at the end, with its best and its wipes, the player's own lit, and the
    /// player's squad's kills, deaths and damage.
    func drawKillstreakResults(_ ui: UIBatch, _ k: KillstreakState, _ p: Soldier) {
        let W = ui.size.x, H = ui.size.y
        let squads = k.streak.indices.sorted { a, b in (a == k.winner ? 1 : 0, k.streak[a], k.best[a]) > (b == k.winner ? 1 : 0, k.streak[b], k.best[b]) }
        let shown = squads.prefix(8)
        let mates = game.soldiers.filter { $0.squad == p.squad && !$0.npc }
        let w: Float = 600, x = (W - w) * 0.5, y = H * 0.56
        ui.rect(x, y, w, 64 + Float(shown.count) * 24 + 18 + Float(mates.count) * 24, float4(0.03, 0.04, 0.05, 0.85))
        // Each heading over its own column.
        for (head, hx) in [("STREAK AT THE END", x + w - 330), ("BEST", x + w - 150), ("WIPED OUT", x + w - 24)] {
            ui.text(head, hx, y + 16, size: 13, color: float4(1, 1, 1, 0.55), align: .right)
        }
        var ly = y + 44
        for (place, sq) in shown.enumerated() {
            let mine = sq == p.squad
            let colour = mine ? HUD.killstreakOrange : white
            ui.text("#\(place + 1)  \(killstreakSquadName(sq))\(mine ? "  (YOU)" : "")", x + 24, ly, size: 17, color: colour)
            ui.text("\(k.streak[sq])", x + w - 330, ly, size: 17, color: colour, align: .right)
            ui.text("\(k.best[sq])", x + w - 150, ly, size: 17, color: colour, align: .right)
            ui.text("\(k.wipes[sq])", x + w - 24, ly, size: 17, color: colour, align: .right)
            ly += 24
        }
        ly += 18
        for s in mates {
            ui.text(s.name, x + 24, ly, size: 16, color: s === p ? HUD.killstreakOrange : float4(1, 1, 1, 0.85))
            ui.text("\(s.kills) kills   \(s.deaths) deaths   \(Int(s.matchDamage)) damage", x + w - 24, ly, size: 16, color: float4(1, 1, 1, 0.75), align: .right)
            ly += 24
        }
    }
}
