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
                drawDownpourPicker(ui, d, p, left: left)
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

    /// Where to come in (`DownpourPick.swift`), while down or not in yet at the start: downtown from above with the side's
    /// stations numbered on it, and beside it the same as a list with what each has (a shield, hired guns, an enemy
    /// close), "nearest the fight" first. A click or a number picks; at the start that brings them in.
    func drawDownpourPicker(_ ui: UIBatch, _ d: DownpourState, _ p: Soldier, left: Float) {
        guard let r = game.royale else { return }
        let W = ui.size.x, H = ui.size.y
        let side = Swift.min(Swift.max(p.squad, 0), 1)
        let colour = HUD.downpourSide(side)
        let starting = d.starting.contains(p.id)
        let picked = game.downpourPicked(p)
        let mine = game.downpourPickable(side: side)
        let nearest = game.downpourSpawnStation(for: p).flatMap { a in r.stations.firstIndex { $0.pos == a.pos } }
        let auto = picked < 0 ? nearest : nil
        // (What the pointer is over goes by last frame's places.)
        let hoverK = pickerRects.first { inside(pickerMouse, $0.rect) }?.k
        pickerRects.removeAll()

        // The world dimmed behind it, and the title: in at the start, or back. (Under the lives and the compass.)
        ui.rect(0, 0, W, H, float4(0, 0, 0, 0.35))
        let listW: Float = 400, gap: Float = 22
        let y0: Float = 276
        let mapSide = Swift.max(240, Swift.min(H - y0 - 120, W - listW - gap - 80))
        let x0 = (W - mapSide - gap - listW) * 0.5
        let secs = Int(left.rounded(.up))
        ui.text(starting ? "PICK WHERE YOU COME IN" : "BACK IN \(secs)", W * 0.5, y0 - 72, size: 32, color: HUD.downpourShallows, align: .center)
        ui.text(starting ? "Click one of your stations or press its number to come in now. Left to itself, nearest the fight in \(secs)."
                         : "Click one of your stations or press its number. Your pick holds till you change it.",
                W * 0.5, y0 - 32, size: 15, color: float4(1, 1, 1, 0.85), align: .center)

        // Downtown from above: the storm's ground, a little wider than the two ends.
        let lo = float2(-310, -300), span: Float = 620
        func at(_ q: float2) -> float2 { float2(x0 + (q.x - lo.x) / span * mapSide, y0 + (q.y - lo.y) / span * mapSide) }
        ui.rect(x0 - 4, y0 - 4, mapSide + 8, mapSide + 8, dim)
        ui.rect(x0, y0, mapSide, mapSide, float4(0.06, 0.08, 0.1, 1))
        if let pic = mapPicture() {
            let L = r.layout.playable
            let full = Swift.max(L.max.x - L.min.x, L.max.z - L.min.z)
            let uv0 = float2((lo.x - L.min.x) / full, (lo.y - L.min.z) / full)
            ui.image(pic, x0, y0, mapSide, mapSide, tint: float4(0.8, 0.8, 0.8, 1), uv0: uv0, uv1: uv0 + float2(span, span) / full)
        }
        ui.frame(x0, y0, mapSide, mapSide, 2, float4(1, 1, 1, 0.3))
        // Each side's half, faintly in its colour, and the line between.
        ui.rect(x0, y0, mapSide * 0.5, mapSide, HUD.downpourSide(0) * float4(1, 1, 1, 0.06))
        ui.rect(x0 + mapSide * 0.5, y0, mapSide * 0.5, mapSide, HUD.downpourSide(1) * float4(1, 1, 1, 0.06))
        ui.rect(at(float2(0, 0)).x - 1, y0, 2, mapSide, float4(1, 1, 1, 0.18))
        ui.text(Downpour.side(0), x0 + 10, y0 + 8, size: 13, color: HUD.downpourSide(0), align: .left)
        ui.text(Downpour.side(1), x0 + mapSide - 10, y0 + 8, size: 13, color: HUD.downpourSide(1), align: .right)
        // The side's own, standing.
        for s in game.soldiers where s.alive && s.squad == side && !s.npc {
            let q = game.mech(piloting: s)?.pos ?? s.pos
            ui.disc(at(float2(q.x, q.z)), game.mech(piloting: s) != nil ? 5 : 3.5, colour * float4(1, 1, 1, 0.9))
        }
        // The other side's stations, small and grey; the side's own, numbered, the one picked large.
        for (k, st) in r.stations.enumerated() where game.stationSide(st) != side {
            let q = at(float2(st.pos.x, st.pos.z))
            ui.rect(q.x - 4, q.y - 4, 8, 8, float4(0.5, 0.5, 0.5, 0.7))
            if d.shields.contains(k) { ui.frame(q.x - 8, q.y - 8, 16, 16, 1, float4(0.6, 0.6, 0.6, 0.6)) }
        }
        for (n, k) in mine.enumerated() {
            let st = r.stations[k]
            let q = at(float2(st.pos.x, st.pos.z))
            let on = k == picked, isAuto = k == auto
            let note = game.downpourStationNote(k, side: side)
            let rad: Float = on ? 17 : 13
            if on || k == hoverK || k == pickerFocus { ui.disc(q, rad + 6 + 2 * sin(pulse * 5), float4(1, 1, 1, on ? 0.35 : 0.2)) }
            if isAuto { ui.disc(q, rad + 5, colour * float4(1, 1, 1, 0.35)) }
            if note.near != nil { ui.disc(q, rad + 3, HUD.downpourLow) }
            if d.shields.contains(k) { ui.disc(q, rad + 2, HUD.downpourShallows) }
            ui.disc(q, rad, on ? float4(1, 1, 1, 1) : colour)
            ui.disc(q, rad - 2.5, on ? colour : float4(0.05, 0.06, 0.08, 0.95))
            if n < 9 { ui.text("\(n + 1)", q.x, q.y - rad * 0.62, size: rad * 1.1, color: on ? float4(0.05, 0.06, 0.08, 1) : white, align: .center) }
            pickerRects.append((k, float4(q.x - rad - 4, q.y - rad - 4, (rad + 4) * 2, (rad + 4) * 2)))
        }

        // The list: nearest the fight, then each station.
        let lx = x0 + mapSide + gap
        var y = y0
        let rowH: Float = 50
        func row(_ k: Int, key: String, title: String, sub: String, tags: [(String, float4)]) {
            let on = k == picked
            let focus = pickerFocus == k
            let hover = k == hoverK || inside(pickerMouse, float4(lx, y, listW, rowH - 6))
            ui.rect(lx, y, listW, rowH - 6, on ? float4(0.1, 0.08, 0.05, 0.9) : (hover || focus ? float4(1, 1, 1, 0.12) : dim))
            if on {
                ui.frame(lx, y, listW, rowH - 6, 2, colour)
                ui.rect(lx, y, 6, rowH - 6, colour)
            }
            if focus { ui.frame(lx, y, listW, rowH - 6, 2, white) }
            ui.text(key, lx + 22, y + 9, size: 20, color: on ? white : colour, align: .center)
            ui.text(title, lx + 44, y + 4, size: 16, color: white)
            ui.text(sub, lx + 44, y + 24, size: 12, color: float4(1, 1, 1, 0.6))
            var tx = lx + listW - 10
            for (t, c) in tags.reversed() {
                let w = ui.measure(t, size: 11) + 10
                tx -= w
                ui.rect(tx, y + 6, w, 18, c * float4(1, 1, 1, 0.25))
                ui.text(t, tx + w * 0.5, y + 8, size: 11, color: c, align: .center)
                tx -= 5
            }
            pickerRects.append((k, float4(lx, y, listW, rowH - 6)))
            y += rowH
        }
        let autoName = nearest.flatMap { a in mine.firstIndex(of: a) }.map { "now station \($0 + 1)" } ?? "the host's pick"
        row(-1, key: "0", title: "NEAREST THE FIGHT", sub: "The station closest to the enemy that none is near: \(autoName)", tags: [])
        for (n, k) in mine.enumerated() where y + rowH < H - 20 {
            let note = game.downpourStationNote(k, side: side)
            var tags: [(String, float4)] = []
            if d.shields.contains(k) { tags.append(("SHIELD", HUD.downpourShallows)) }
            if d.spawners.contains(k) { tags.append(("HIRING", HUD.downpourGold)) }
            if let near = note.near { tags.append(("ENEMY \(Int(near)) M", HUD.downpourLow)) }
            let st = r.stations[k]
            let from = length(float2(st.pos.x, st.pos.z) - float2(p.pos.x, p.pos.z))
            row(k, key: n < 9 ? "\(n + 1)" : "", title: "STATION \(n + 1)  -  \(note.place)",
                sub: starting ? "Comes in with everything you start with" : "\(Int(from)) m from where you went down", tags: tags)
        }
        if pickerFocus != nil {
            ui.text("D-PAD TO CHOOSE   A TO PICK", lx + listW * 0.5, y + 4, size: 12, color: float4(1, 1, 1, 0.6), align: .center)
        }
    }

    private func inside(_ m: float2, _ r: float4) -> Bool { m.x >= r.x && m.x <= r.x + r.z && m.y >= r.y && m.y <= r.y + r.w }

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
