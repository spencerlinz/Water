import Foundation
import simd

/// Mech Royale on screen (`HexRoyale.swift`): the clock, what to do now, and the board on the maps.
extension HUD {
    /// The clock's line at the top, in place of the ring's, and its colour.
    func hexStageText(_ hx: HexState) -> (String, float4) {
        let left = clock(hx.timeLeft)
        let hot = float4(1, 0.55, 0.35, 1)
        switch hx.phase {
        case .rings:
            let ring = "HEX \(hx.stage + 1)/3  RING \(hx.ring + 1)/3"
            return hx.closing ? ("\(ring) CLOSING  \(left)", hot) : ("\(ring) CLOSES IN  \(left)", white)
        case .move:
            return ("WALLS DOWN  MOVE  \(left)", float4(1, 0.82, 0.3, 1))
        case .final:
            return hx.t < hx.finalHold ? ("FINAL THREE  RING CLOSES IN  \(left)", white) : ("FINAL RING CLOSING  \(left)", hot)
        }
    }

    /// What the player has to do now: get through while the walls are down; or that they are cut off.
    func drawHexPrompt(_ ui: UIBatch, _ hx: HexState, _ p: Soldier) {
        guard p.alive else { return }
        let W = ui.size.x, H = ui.size.y
        let here = hx.board.hex(at: float2(p.pos.x, p.pos.z))
        let a = 0.6 + 0.4 * sin(pulse * 6)
        if let h = here, hx.doomed[h] {
            ui.gradient(0, 0, W, H * 0.16, top: float4(0.9, 0.12, 0.05, 0.4), bottom: float4(0, 0, 0, 0))
            ui.gradient(0, H * 0.84, W, H * 0.16, top: float4(0, 0, 0, 0), bottom: float4(0.9, 0.12, 0.05, 0.4))
            centreBusy = true
            ui.text("CUT OFF", W * 0.5, H * 0.36, size: 42, color: float4(1, 0.32, 0.22, a), align: .center)
            ui.text("The walls are up and the bombers are coming for this hex. Nobody bombed out is bought back.",
                    W * 0.5, H * 0.36 + 50, size: 17, color: float4(1, 1, 1, 0.85), align: .center)
        } else if hx.phase == .move, let h = here, !hx.isMember(h, stage: hx.stage + 1) {
            ui.text("GET INTO THE NEXT HEX  \(clock(hx.timeLeft))", W * 0.5, H * 0.36, size: 32, color: float4(1, 0.82, 0.3, a), align: .center)
            ui.text("Follow the marker. The walls go back up when the clock runs out, and anyone left behind is bombed.",
                    W * 0.5, H * 0.36 + 40, size: 16, color: float4(1, 1, 1, 0.85), align: .center)
        }
    }

    /// The board on a map: the hexes bombed flat as they are now, charred and in rubble (with a flash as each goes),
    /// the ones about to be bombed throbbing red, the walls that stand, the rings in each hex played, and the way each
    /// hex moves on. `fill` also shades the hexes no longer (or not yet) played (the full map).
    func drawHexBoard(_ ui: UIBatch, _ hx: HexState, at: (float2) -> float2, clip: (Float, Float, Float, Float), fill: Bool) {
        let b = hx.board
        func inside(_ q: float2) -> Bool { q.x >= clip.0 && q.x <= clip.0 + clip.2 && q.y >= clip.1 && q.y <= clip.1 + clip.3 }
        /// A line on the ground in pieces, each drawn if it is on the panel; dashed, every other piece.
        func ground(_ a: float2, _ c: float2, _ width: Float, _ color: float4, dashed: Bool = false) {
            let n = 16
            for k in 0..<n where !dashed || k % 2 == 0 {
                let p0 = at(a + (c - a) * Float(k) / Float(n)), p1 = at(a + (c - a) * Float(k + 1) / Float(n))
                if inside(p0) && inside(p1) { ui.line(p0, p1, width, color) }
            }
        }
        func circle(_ c: GroundCircle, _ width: Float, _ color: float4) {
            guard c.r > 0.5 else { return }
            let n = 96
            for k in 0..<n {
                let a0 = Float(k) / Float(n) * 2 * .pi, a1 = Float(k + 1) / Float(n) * 2 * .pi
                let p0 = at(c.c + float2(cos(a0), sin(a0)) * c.r), p1 = at(c.c + float2(cos(a1), sin(a1)) * c.r)
                if inside(p0) && inside(p1) { ui.line(p0, p1, width, color) }
            }
        }
        // The panel on the ground: the maps are drawn north up, so it is a rectangle there too.
        let o = at(.zero), ex = at(float2(1, 0)).x - o.x, ez = at(float2(0, 1)).y - o.y
        let ga = float2((clip.0 - o.x) / ex, (clip.1 - o.y) / ez), gb = float2((clip.0 + clip.2 - o.x) / ex, (clip.1 + clip.3 - o.y) / ez)
        let lo = simd_min(ga, gb), hi = simd_max(ga, gb)
        /// Hex `h` cut to the panel, its corners on the ground (Sutherland-Hodgman, an edge of the panel at a time).
        func shape(_ h: Int) -> [float2] {
            var poly = (0..<6).map { b.corner(h, $0) }
            for (axis, bound, above) in [(0, lo.x, true), (0, hi.x, false), (1, lo.y, true), (1, hi.y, false)] where poly.count >= 3 {
                func keep(_ p: float2) -> Bool { above ? p[axis] >= bound : p[axis] <= bound }
                var out: [float2] = []
                for i in poly.indices {
                    let a = poly[i], c = poly[(i + 1) % poly.count]
                    if keep(a) { out.append(a) }
                    if keep(a) != keep(c) { out.append(a + (c - a) * ((bound - a[axis]) / (c[axis] - a[axis]))) }
                }
                poly = out
            }
            return poly.count >= 3 ? poly : []
        }
        func shade(_ h: Int, _ color: float4) {
            let s = shape(h)
            guard s.count >= 3 else { return }
            for i in 1..<(s.count - 1) { ui.quad(at(s[0]), at(s[0]), at(s[i]), at(s[i + 1]), color: color) }
        }
        // The hexes bombed: the picture of the ground bombed flat, coming through as the flash fades.
        if let ruins = ruinedMapPicture(), let L = game.royale?.layout.playable {
            let span = Swift.max(L.max.x - L.min.x, L.max.z - L.min.z), from = float2(L.min.x, L.min.z)
            for h in 0..<HexBoard.count where hx.flattened[h] {
                let s = shape(h)
                guard s.count >= 3 else { continue }
                let age = hx.struckAt[h] < -100 ? 99 : game.time - hx.struckAt[h]
                var tris: [(at: float2, uv: float2)] = []
                for i in 1..<(s.count - 1) {
                    for q in [s[0], s[i], s[i + 1]] { tris.append((at(q), (q - from) / span)) }
                }
                ui.image(ruins, triangles: tris, tint: float4(1, 1, 1, 0.97 * saturate((age - 0.3) / 1.5)))
            }
        }
        let mine = game.player.flatMap { b.hex(at: float2($0.pos.x, $0.pos.z)) }
        for h in 0..<HexBoard.count {
            var color: float4?
            if hx.flattened[h] {
                // Without the picture, plainly; with it, a red-brown wash over the rubble: out of the match.
                color = ruinedMapPicture() == nil ? float4(0.22, 0.05, 0.03, 0.6) : float4(0.3, 0.06, 0.02, 0.16)
            } else if hx.doomed[h] {
                color = float4(0.85, 0.12, 0.06, 0.3 + 0.12 * sin(pulse * 5))
            } else if fill && !hx.isMember(h) && hx.firstStage(h) <= hx.stage && !(hx.phase == .move && hx.isMember(h, stage: hx.stage + 1)) {
                // Left behind (one played later, with people waiting in it, is not shaded).
                color = float4(0, 0, 0, 0.38)
            } else if fill && h == mine {
                color = float4(1, 0.85, 0.4, 0.08)
            }
            if let col = color { shade(h, col) }
            // The bomb going off: the hex white, fading to orange and out.
            if hx.flattened[h] && hx.struckAt[h] > -100 {
                let age = game.time - hx.struckAt[h]
                if age >= 0 && age < 2.5 {
                    let k = 1 - age / 2.5
                    shade(h, float4(1, 0.5 + 0.45 * k, 0.2 + 0.6 * k, 0.9 * k * k))
                }
            }
        }
        // Every side: a wall that stands bright, one that is down dashed.
        for h in 0..<HexBoard.count {
            for k in 0..<6 {
                let nb = b.neighbors[h][k]
                if nb >= 0 && nb < h { continue }
                let a = b.corner(h, k), c = b.corner(h, k + 1)
                if nb >= 0 && hx.open(h, nb) {
                    ground(a, c, 2, float4(0.55, 1, 0.6, 0.9), dashed: true)
                } else {
                    let played = hx.isMember(h) || hx.ringed(h) || (nb >= 0 && (hx.isMember(nb) || hx.ringed(nb)))
                    ground(a, c, played ? 2.4 : 1.2, float4(0.25, 1, 0.8, played ? 0.9 : 0.4))
                }
            }
        }
        // The rings: now (solid) and next (thin).
        for h in hx.ringedHexes {
            // Not while it is still the circle round the whole hex: the walls are the edge then.
            if let c = hx.circle(h), hx.phase != .final, c.r < b.size * 0.98 { circle(c, 2.2, float4(0.35, 0.65, 1, 0.95)) }
            if let c = hx.nextCircle(h), hx.phase == .rings { circle(c, 1.4, float4(1, 1, 1, 0.8)) }
        }
        if hx.phase == .final {
            circle(hx.finalCircle, 2.5, float4(0.35, 0.65, 1, 0.95))
            if let n = hx.nextCircle(hx.trio[0]) { circle(n, 1.4, float4(1, 1, 1, 0.8)) }
        }
        // Where each hex goes next: an arrow over the side between, bright in the move.
        if hx.phase != .final {
            let col = hx.phase == .move ? float4(1, 0.82, 0.3, 0.95) : float4(1, 0.82, 0.3, 0.4)
            for h in hx.members where hx.next[h] != h && hx.next[h] >= 0 {
                let from = b.centers[h] + (b.centers[hx.next[h]] - b.centers[h]) * 0.3
                let to = b.centers[h] + (b.centers[hx.next[h]] - b.centers[h]) * 0.72
                let p0 = at(from), p1 = at(to)
                guard inside(p0) && inside(p1) else { continue }
                ui.line(p0, p1, 3, col)
                let d = normalize(p1 - p0 + float2(1e-4, 0)), side = float2(-d.y, d.x)
                ui.quad(p1 + d * 4, p1 + d * 4, p1 - d * 8 + side * 7, p1 - d * 8 - side * 7, color: col)
            }
        }
    }
}
