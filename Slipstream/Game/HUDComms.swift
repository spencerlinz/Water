import Foundation
import simd

// The HUD's part in squad communication (`Comms.swift`): name tags over friendlies, ping markers in the world, the
// compass across the top, the callouts at the left and the ping wheel.
//
// Under everything else: the name tags, then the markers. Over it: the compass, the callouts, then the wheel.
// - Name tags: every squadmate (royale) or teammate, never an enemy, never the player. Their name in their colour,
//   with a thin shield and health bar, a "down" mark when knocked down, over the machine when in a mech or the suit.
//   Smaller and fainter with distance, and still there, faint and without the bars, through walls.
// - Markers: an icon in the pinger's colour (red for enemies) with the distance under it, popping in, fading out in
//   their last second, and held at the screen's edge with an arrow when off it.
// - Compass: a strip under the ring box (royale) or the score (team modes): ticks every 5 degrees, numbers every 15,
//   letters every 45, the bearing under the middle, and markers sliding along it: pings, squadmates, the next safe
//   circle, your mech and the nearest buy station, with a caret for what is well above or below.

/// The HUD's own state for comms.
final class HUDComms {
    /// The frame being drawn, for where the camera is. Without it the player's eye stands in.
    weak var camera: RenderFrame?
    /// The ping key, for its wheel.
    var pingInput: PingInput?
    /// Whether each friendly could be seen last time it was looked at (by soldier id), and when that was.
    var sight: [Int: (seen: Bool, at: Float)] = [:]
    var clock: Float = 0
}

/// The camera as the HUD needs it: where it is, and where a point in the world lands on the screen.
struct CommsView {
    var eye: float3
    var forward: float3
    var yaw: Float
    var size: float2
    private var viewProj: float4x4

    init(eye: float3, yaw: Float, pitch: Float, roll: Float, fovY: Float, size: float2) {
        self.eye = eye
        self.yaw = yaw
        self.size = size
        let f = viewForward(yaw: yaw, pitch: pitch)
        forward = f
        var up = float3(0, 1, 0)
        if roll != 0 {
            let right = normalize(cross(f, up))
            up = up * cos(roll) + right * sin(roll)
        }
        let view = float4x4.lookAt(eye: eye, target: eye + f, up: up)
        let proj = float4x4.perspective(fovY: fovY, aspect: size.x / Swift.max(size.y, 1), near: 0.05)
        viewProj = proj * view
    }

    /// Where a point lands on the screen (virtual pixels, y down), and whether it is in front of the camera. Behind
    /// it, the point is mirrored through the middle, so the way to it still reads.
    func project(_ p: float3) -> (pos: float2, front: Bool) {
        let c = viewProj * float4(p.x, p.y, p.z, 1)
        let w: Float = abs(c.w) < 1e-4 ? 1e-4 : c.w
        let nx: Float = c.x / w, ny: Float = c.y / w
        var s = float2((nx * 0.5 + 0.5) * size.x, (0.5 - ny * 0.5) * size.y)
        if c.w <= 0 {
            let mid = size * 0.5
            s = mid - (s - mid)
        }
        return (s, c.w > 0)
    }
}

extension HUD {
    // MARK: the camera

    /// The camera being drawn from. Nil when the HUD hasn't been told (pictures that move the camera themselves): then
    /// nothing is placed in the world, since it would land in the wrong place.
    func commsView(_ ui: UIBatch) -> CommsView? {
        guard let f = comms.camera else { return nil }
        return CommsView(eye: f.eye, yaw: f.yaw, pitch: f.pitch, roll: f.roll, fovY: f.fovY, size: ui.size)
    }

    /// Each player's own colour, for their pings and name tag: the royale squad colours, in every mode.
    func commsColor(_ s: Soldier) -> float4 { squadColor(s) }

    // MARK: the compass's numbers

    /// The compass bearing the camera faces, in degrees from north (-z) clockwise through east (+x): 0 to 360.
    static func compassBearing(yaw: Float) -> Float {
        let d = -yaw * 180 / .pi
        let m = d.truncatingRemainder(dividingBy: 360)
        return m < 0 ? m + 360 : m
    }

    /// The bearing from one place to another, the same way.
    static func compassBearing(from a: float3, to b: float3) -> Float {
        let dx = b.x - a.x, dz = b.z - a.z
        let d = atan2(dx, -dz) * 180 / .pi
        return d < 0 ? d + 360 : d
    }

    /// How far round from the middle of the compass a bearing is, -180 to 180 (right positive).
    static func compassOffset(bearing: Float, heading: Float) -> Float {
        var d = (bearing - heading).truncatingRemainder(dividingBy: 360)
        if d >= 180 { d -= 360 }
        if d < -180 { d += 360 }
        return d
    }

    static let compassLetters: [Int: String] = [0: "N", 45: "NE", 90: "E", 135: "SE", 180: "S", 225: "SW", 270: "W", 315: "NW"]
    /// Degrees either side of the middle the strip shows.
    static let compassSpan: Float = 62
    /// The top of the strip: under the ring box in a royale, under the score in the team modes.
    static let compassTopRoyale: Float = 80
    static let compassTopTeams: Float = 76
    /// Downpour: under its taller box of lives (`drawDownpourLives`).
    static let compassTopDownpour: Float = 114
    /// How far the team modes' messages under the score move down to make room for it.
    static let compassBand: Float = 52

    /// Who gets a name tag for this viewer: their squad (royale) or team, alive, never themselves, never an enemy.
    func nameTagSubjects(for viewer: Soldier) -> [Soldier] {
        game.soldiers.filter { s in
            s !== viewer && s.alive && !s.kit.aboard && !s.npc && game.sharesComms(s, viewer)
        }
    }

    // MARK: drawing

    /// Under the rest of the HUD: name tags, then ping markers.
    /// `hijacked`: SYLVARA's feed is on the screen instead of the world (`drawHijackedFeed`): nothing is put on it.
    func drawCommsUnder(_ ui: UIBatch, dt: Float, hijacked: Bool = false) {
        comms.clock += dt
        guard !hijacked, let p = game.player, let v = commsView(ui) else { return }
        drawNameTags(ui, v, viewer: p)
        let seen = game.pings(seenBy: p)
        for ping in seen where ping.kind.hasMarker {
            guard let owner = game.soldier(ping.owner) else { continue }
            drawPingMarker(ui, ping, owner: owner, v)
        }
    }

    /// Over the rest of the HUD: the compass, the callouts, and the ping wheel when it is up. Without the camera the
    /// compass goes by the yaw it is given, from the player.
    /// Hijacked (`drawHijackedFeed`), the compass stays, as the rest of the HUD does, but no callout reaches them.
    func drawCommsOver(_ ui: UIBatch, dt: Float, cameraYaw: Float, hijacked: Bool = false) {
        guard let p = game.player else { return }
        let v = commsView(ui) ?? CommsView(eye: p.viewEye, yaw: cameraYaw, pitch: 0, roll: 0, fovY: 74 * .pi / 180, size: ui.size)
        drawCompass(ui, v, viewer: p, top: game.royale?.downpour != nil ? HUD.compassTopDownpour : game.isRoyale ? HUD.compassTopRoyale : HUD.compassTopTeams)
        guard !hijacked else { return }
        drawCallouts(ui)
        if let input = comms.pingInput, input.wheelOpen, p.alive { drawPingWheel(ui, input, owner: p) }
    }

    // MARK: name tags

    private func drawNameTags(_ ui: UIBatch, _ v: CommsView, viewer: Soldier) {
        let now = comms.clock
        for s in nameTagSubjects(for: viewer) {
            var head = s.headCenter + float3(0, 0.42, 0)
            if let m = game.mech(piloting: s) {
                head = m.shownTop(over: 1.2)
            } else if s.kit.suit {
                head.y += 0.35
            }
            // The one being watched in first person has no tag to read (one in a mech is watched from behind it).
            if spectate.mode == .firstPerson && s === spectate.subject { continue }
            let dist = length(head - v.eye)
            // Nor has anyone at the camera.
            guard dist > 2.2, dist < 900 else { continue }
            let (at, front) = v.project(head)
            guard front, at.x > -60, at.x < ui.size.x + 60, at.y > -30, at.y < ui.size.y + 30 else { continue }
            // Line of sight to their head, looked at again a few times a second.
            var seen = comms.sight[s.id]?.seen ?? true
            let checked = comms.sight[s.id]?.at ?? -1
            if now - checked > 0.12 || now < checked {
                seen = game.world.lineOfSight(v.eye, head - float3(0, 0.3, 0))
                comms.sight[s.id] = (seen, now)
            }
            drawNameTag(ui, s, at: at, dist: dist, seen: seen)
        }
    }

    private func drawNameTag(_ ui: UIBatch, _ s: Soldier, at: float2, dist: Float, seen: Bool) {
        let near: Float = saturate((dist - 12) / 220)
        let k: Float = 1 - 0.38 * near
        var a: Float = dist < 50 ? 1 : Swift.max(0.4, 1 - (dist - 50) / 450)
        if !seen { a *= 0.55 }
        let c = commsColor(s)
        let size: Float = 15 * k
        let name = s.name
        let w: Float = ui.measure(name, size: size)
        let downed = s.kit.downed
        let barW: Float = Swift.max(46 * k, Swift.min(w, 70 * k))
        var y = at.y - (seen ? 16 * k : 8 * k)
        if downed {
            // Down: a red cross in a circle, over the name, blinking unless someone is on it.
            let blink: Float = s.kit.reviver >= 0 ? 1 : 0.65 + 0.35 * sin(comms.clock * 7)
            let r: Float = 9 * k
            let mid = float2(at.x, y - size - r - 2)
            ui.disc(mid, r + 1.5, float4(0, 0, 0, 0.55 * a))
            ui.disc(mid, r, float4(0.92, 0.2, 0.16, a * blink))
            ui.rect(mid.x - r * 0.55, mid.y - r * 0.16, r * 1.1, r * 0.32, float4(1, 1, 1, a))
            ui.rect(mid.x - r * 0.16, mid.y - r * 0.55, r * 0.32, r * 1.1, float4(1, 1, 1, a))
        }
        ui.text(name, at.x, y - size, size: size, color: float4(c.x, c.y, c.z, a), align: .center)
        guard seen else { return }
        // Shield over health, thin; for someone down, how long they have before they bleed out.
        let x0 = at.x - barW * 0.5
        y += 2
        ui.rect(x0 - 1, y - 1, barW + 2, downed ? 5 : 8, float4(0, 0, 0, 0.55 * a))
        if downed {
            ui.rect(x0, y, barW * saturate(s.kit.bleed / 100), 3, float4(1, 0.3, 0.25, a))
            return
        }
        // In a mech: the mech's armour, one thicker bar (the pilot's own shield and health don't move while it's hit).
        if let m = game.mech(piloting: s) {
            let frac = saturate(m.health / Swift.max(m.maxHealth, 1))
            let color: float4 = frac < 0.3 ? float4(1, 0.35, 0.3, a) : float4(0.95, 0.95, 0.95, a)
            ui.rect(x0, y, barW, 6, float4(1, 1, 1, 0.12 * a))
            ui.rect(x0, y, barW * frac, 6, color)
            drawOvershield(ui, m, x: x0, y: y, w: barW, h: 6, alpha: a)
            return
        }
        let shield: Float
        let shieldColor: float4
        if s.kit.suit {
            // The anti-mech suit's own armour, in its cyan.
            shield = s.suitGuns.shield / Suit.shieldMax
            shieldColor = HUD.suitCyan
        } else if game.isRoyale {
            shield = s.kit.shield / 100
            let colors = [float4(0.5, 0.5, 0.5, 1), float4(0.92, 0.92, 0.92, 1), float4(0.35, 0.65, 1, 1), float4(0.75, 0.4, 1, 1)]
            shieldColor = colors[Swift.min(Swift.max(s.kit.plate, 0), 3)]
        } else {
            shield = s.armor / 100
            shieldColor = float4(0.45, 0.7, 1, 1)
        }
        ui.rect(x0, y, barW, 2.5, float4(1, 1, 1, 0.12 * a))
        ui.rect(x0, y, barW * saturate(shield), 2.5, float4(shieldColor.x, shieldColor.y, shieldColor.z, a))
        let hp: Float = saturate(s.health / 100)
        let hpColor: float4 = hp < 0.3 ? float4(1, 0.35, 0.3, a) : float4(0.95, 0.95, 0.95, a)
        ui.rect(x0, y + 3.5, barW, 2.5, float4(1, 1, 1, 0.12 * a))
        ui.rect(x0, y + 3.5, barW * hp, 2.5, hpColor)
    }

    // MARK: markers in the world

    /// A ping where it is on the screen, or held at the edge pointing the way to it.
    private func drawPingMarker(_ ui: UIBatch, _ ping: Ping, owner: Soldier, _ v: CommsView) {
        let dist = length(ping.pos - v.eye)
        // Over the player's own head ("Need ammo"): nothing to see from inside it.
        if dist < 2.5 { return }
        let W = ui.size.x, H = ui.size.y
        let mid = float2(W * 0.5, H * 0.5)
        let (sp, front) = v.project(ping.pos)
        let mx: Float = 70, myTop: Float = 150, myBottom: Float = 110
        let inside = front && sp.x > mx && sp.x < W - mx && sp.y > myTop && sp.y < H - myBottom
        var at = sp
        var out = float2.zero
        if !inside {
            var d = sp - mid
            if length(d) < 1 { d = float2(0, 1) }
            out = normalize(d)
            // Along that line to the inner edge of the screen.
            let halfW: Float = W * 0.5 - mx
            let up: Float = H * 0.5 - myTop, down: Float = H * 0.5 - myBottom
            let tx: Float = abs(out.x) > 1e-4 ? halfW / abs(out.x) : 1e9
            let ty: Float = abs(out.y) > 1e-4 ? (out.y < 0 ? up : down) / abs(out.y) : 1e9
            at = mid + out * Swift.min(tx, ty)
        }
        let fadeOut: Float = saturate(ping.left / 1.0)
        let a: Float = fadeOut * (inside ? 1 : 0.85)
        let pop: Float = 1 + 0.7 * saturate(1 - ping.age / 0.22)
        let r: Float = (ping.kind == .enemyMech ? 15 : 13) * pop
        let color = ping.kind.isEnemy ? float4(1, 0.23, 0.18, 1) : commsColor(owner)
        if !inside, let box = calloutBox(ui), at.x < box.z + r, at.y > box.y - r, at.y < box.w + r {
            // Held at the left edge where the callouts are: just to the right of them instead.
            at.x = box.z + r + 10
        }
        // In view, the icon stands on a short stem over the point, with a dot on the point itself.
        let lift: Float = inside ? r + 10 : 0
        let icon = float2(at.x, at.y - lift)
        if inside {
            ui.line(float2(at.x, icon.y + r * 0.9), at, 3.5, float4(0, 0, 0, 0.45 * a))
            ui.line(float2(at.x, icon.y + r * 0.9), at, 1.5, float4(color.x, color.y, color.z, 0.85 * a))
            ui.disc(at, 3.2, float4(0, 0, 0, 0.55 * a), segments: 10)
            ui.disc(at, 2, float4(color.x, color.y, color.z, a), segments: 10)
        }
        // A ring going out from it as it arrives.
        if ping.age < 0.6 {
            let t: Float = ping.age / 0.6
            let ringR: Float = 14 + 34 * t
            drawRing(ui, icon, ringR, 2.5, float4(color.x, color.y, color.z, (1 - t) * 0.8))
        }
        drawPingIcon(ui, ping.kind, at: icon, r: r, color: color, ring: ping.kind.isEnemy ? commsColor(owner) : nil, alpha: a)
        if !inside {
            // Which way to turn.
            let tip = icon + out * (r + 12)
            let side = float2(-out.y, out.x)
            ui.quad(tip, tip, icon + out * (r + 4) + side * 6, icon + out * (r + 4) - side * 6, color: float4(color.x, color.y, color.z, a))
        }
        let label = "\(Int(dist.rounded())) m"
        let below: Float = inside ? 5 : (out.y > 0.5 ? -r - 20 : r + 4)
        ui.text(label, at.x, at.y + below, size: 13, color: float4(1, 1, 1, 0.92 * a), align: .center)
        // What it is, as it arrives and while the crosshair is near it.
        let nearMiddle = inside && length(sp - mid) < 110
        if inside && (ping.age < 2.5 || nearMiddle) {
            let words = ping.kind == .loot ? ping.label.uppercased() : ping.callout.uppercased()
            let la: Float = a * (nearMiddle ? 1 : saturate((2.5 - ping.age) * 2))
            ui.text(words, icon.x, icon.y - r - 18, size: 12, color: float4(color.x, color.y, color.z, la), align: .center)
        }
    }

    /// The pings this player can see, on a map: each one's icon at its place, small, in the pinger's colour (an enemy
    /// mark red), with a ring going out from it as it arrives. One past the edge of a panel that shows only part of the
    /// map (the minimap) is held at the edge, fainter, so the way to it still shows.
    func drawMapPings(_ ui: UIBatch, at: (float3) -> float2, clip: (Float, Float, Float, Float), r: Float) {
        guard let p = game.player else { return }
        for ping in game.pings(seenBy: p) where ping.kind.hasMarker {
            guard let owner = game.soldier(ping.owner) else { continue }
            let place = ping.kind.followsOwner ? owner.pos : ping.pos
            var q = at(place)
            let pad = r + 3
            let x0 = clip.0 + pad, x1 = clip.0 + clip.2 - pad, y0 = clip.1 + pad, y1 = clip.1 + clip.3 - pad
            let inside = q.x >= x0 && q.x <= x1 && q.y >= y0 && q.y <= y1
            if !inside {
                q.x = simd_clamp(q.x, x0, x1)
                q.y = simd_clamp(q.y, y0, y1)
            }
            let a: Float = saturate(ping.left / 1.0) * (inside ? 1 : 0.7)
            let color = ping.kind.isEnemy ? float4(1, 0.23, 0.18, 1) : commsColor(owner)
            if ping.age < 0.8 {
                let t: Float = ping.age / 0.8
                drawRing(ui, q, r + 3 + r * 1.6 * t, 2, float4(color.x, color.y, color.z, (1 - t) * 0.85 * a))
            }
            drawPingIcon(ui, ping.kind, at: q, r: r, color: color, ring: ping.kind.isEnemy ? commsColor(owner) : nil, alpha: a)
        }
    }

    /// Where the callouts are on the screen (x0, y0, x1, y1), while there are any.
    func calloutBox(_ ui: UIBatch) -> float4? {
        let lines = game.comms.callouts.suffix(4)
        guard !lines.isEmpty else { return nil }
        var widest: Float = 0
        for line in lines {
            let w: Float = 34 + ui.measure(line.name + ": ", size: 16) + ui.measure(line.text, size: 16) + 12
            widest = Swift.max(widest, w)
        }
        let top: Float = calloutBottom(ui) - Float(lines.count) * 26
        return float4(20, top, 20 + widest, top + Float(lines.count) * 26)
    }

    /// Where the callouts end: over the squad's list when that is tall (zombie mode's fifteen).
    func calloutBottom(_ ui: UIBatch) -> Float {
        Swift.min(ui.size.y * 0.62, (squadListTop(ui) ?? ui.size.y) - 10)
    }

    /// A ring, as a band of short lines.
    func drawRing(_ ui: UIBatch, _ c: float2, _ r: Float, _ width: Float, _ color: float4) {
        let n = 28
        for k in 0..<n {
            let a0 = Float(k) / Float(n) * 2 * .pi, a1 = Float(k + 1) / Float(n) * 2 * .pi
            ui.line(c + float2(cos(a0), sin(a0)) * r, c + float2(cos(a1), sin(a1)) * r, width, color)
        }
    }

    private func diamond(_ ui: UIBatch, _ c: float2, _ r: Float, _ color: float4) {
        ui.quad(c + float2(0, -r), c + float2(r, 0), c + float2(0, r), c + float2(-r, 0), color: color)
    }

    /// Each ping's icon, in its colour on a dark edge so it reads against a bright sky. `ring` is the pinger's colour
    /// round an enemy mark.
    func drawPingIcon(_ ui: UIBatch, _ kind: PingKind, at c: float2, r: Float, color: float4, ring: float4? = nil, alpha a: Float) {
        let col = float4(color.x, color.y, color.z, color.w * a)
        let dark = float4(0.03, 0.03, 0.04, 0.7 * a)
        let white = float4(1, 1, 1, a)
        switch kind {
        case .going, .onMyWay:
            // A map pin: a diamond drawn out to a point at the bottom, with a dot in it.
            let top = c + float2(0, -r), right = c + float2(r * 0.8, -r * 0.15), bottom = c + float2(0, r * 1.15), left = c + float2(-r * 0.8, -r * 0.15)
            ui.quad(top + float2(0, -2), right + float2(2, 0), bottom + float2(0, 2.5), left + float2(-2, 0), color: dark)
            ui.quad(top, right, bottom, left, color: col)
            ui.disc(c + float2(0, -r * 0.2), r * 0.3, dark, segments: 12)
        case .looking:
            diamond(ui, c, r + 2, dark)
            diamond(ui, c, r, col)
            diamond(ui, c, r * 0.58, dark)
            ui.disc(c, r * 0.22, col, segments: 10)
        case .enemy, .danger, .enemyHere:
            if let o = ring { diamond(ui, c, r + 3.5, float4(o.x, o.y, o.z, a)) }
            diamond(ui, c, r + 1.5, dark)
            diamond(ui, c, r, col)
            if kind != .enemy { diamond(ui, c, r * 0.62, float4(0.35, 0.02, 0.02, 0.85 * a)) }
            ui.text("!", c.x, c.y - r * 0.62, size: r * 1.15, color: white, align: .center, shadow: false)
        case .enemyMech:
            if let o = ring { ui.disc(c, r + 3.5, float4(o.x, o.y, o.z, a), segments: 6) }
            ui.disc(c, r + 1.5, dark, segments: 6)
            ui.disc(c, r, col, segments: 6)
            ui.text("M", c.x, c.y - r * 0.6, size: r * 1.1, color: white, align: .center, shadow: false)
        case .ourMech:
            ui.disc(c, r + 2, dark, segments: 6)
            ui.disc(c, r, col, segments: 6)
            ui.text("M", c.x, c.y - r * 0.6, size: r * 1.1, color: dark, align: .center, shadow: false)
        case .loot, .looting:
            // A crate: a box with its lid.
            let h = r * 0.8
            ui.rect(c.x - h - 2, c.y - h - 2, h * 2 + 4, h * 2 + 4, dark)
            ui.rect(c.x - h, c.y - h, h * 2, h * 2, col)
            ui.rect(c.x - h, c.y - h * 0.35, h * 2, h * 0.22, dark)
            ui.rect(c.x - h * 0.2, c.y - h * 0.35, h * 0.4, h * 0.6, dark)
        case .station:
            let h = r * 0.8
            ui.rect(c.x - h - 2, c.y - h - 2, h * 2 + 4, h * 2 + 4, dark)
            ui.rect(c.x - h, c.y - h, h * 2, h * 2, float4(0.08, 0.3, 0.12, 0.95 * a))
            ui.frame(c.x - h, c.y - h, h * 2, h * 2, 1.5, float4(0.55, 0.95, 0.55, a))
            ui.text("$", c.x, c.y - h * 0.95, size: h * 1.8, color: float4(0.7, 1, 0.7, a), align: .center, shadow: false)
        case .defending:
            // A shield: square shoulders coming to a point.
            let w = r * 0.85
            ui.quad(c + float2(-w - 2, -r - 2), c + float2(w + 2, -r - 2), c + float2(w + 2, 0), c + float2(-w - 2, 0), color: dark)
            ui.quad(c + float2(-w - 2, -0.5), c + float2(w + 2, -0.5), c + float2(0, r + 3), c + float2(0, r + 3), color: dark)
            ui.quad(c + float2(-w, -r), c + float2(w, -r), c + float2(w, 0), c + float2(-w, 0), color: col)
            ui.quad(c + float2(-w, -0.5), c + float2(w, -0.5), c + float2(0, r), c + float2(0, r), color: col)
            ui.rect(c.x - r * 0.1, c.y - r * 0.75, r * 0.2, r * 1.2, dark)
        case .watching:
            // An eye.
            ui.setTransform(scale: float2(1, 0.58), about: c)
            ui.disc(c, r + 2, dark, segments: 20)
            ui.disc(c, r, col, segments: 20)
            ui.clearTransform()
            ui.disc(c, r * 0.42, dark, segments: 14)
            ui.disc(c, r * 0.2, col, segments: 10)
        case .needAmmo:
            // Three rounds.
            let bw = r * 0.38, bh = r * 1.5
            ui.rect(c.x - bw * 1.5 - 4, c.y - bh * 0.5 - 2, bw * 3 + 8, bh + 4, dark)
            for k in -1...1 {
                let x = c.x + Float(k) * (bw + 1.5) - bw * 0.5
                ui.rect(x, c.y - bh * 0.5 + bw * 0.5, bw, bh - bw * 0.5, col)
                ui.disc(float2(x + bw * 0.5, c.y - bh * 0.5 + bw * 0.5), bw * 0.5, col, segments: 8)
            }
        case .needHealing:
            let t = r * 0.42
            ui.rect(c.x - r - 2, c.y - t - 2, r * 2 + 4, t * 2 + 4, dark)
            ui.rect(c.x - t - 2, c.y - r - 2, t * 2 + 4, r * 2 + 4, dark)
            ui.rect(c.x - r, c.y - t, r * 2, t * 2, col)
            ui.rect(c.x - t, c.y - r, t * 2, r * 2, col)
        case .cancel:
            break
        }
    }

    // MARK: the compass

    private func drawCompass(_ ui: UIBatch, _ v: CommsView, viewer p: Soldier, top y0: Float) {
        let W = ui.size.x
        let w: Float = Swift.min(440, Swift.max(300, W * 0.3))
        let h: Float = 30
        let cx: Float = W * 0.5
        let x0: Float = cx - w * 0.5
        let span = HUD.compassSpan
        let ppd: Float = (w * 0.5 - 10) / span
        let heading = HUD.compassBearing(yaw: v.yaw)
        ui.rect(x0, y0, w, h, float4(0.03, 0.04, 0.05, seeThrough ? 0.22 : 0.62))
        ui.rect(x0, y0 + h - 1, w, 1, float4(1, 1, 1, 0.18))
        for deg in stride(from: 0, to: 360, by: 5) {
            let off = HUD.compassOffset(bearing: Float(deg), heading: heading)
            guard abs(off) <= span else { continue }
            let x: Float = cx + off * ppd
            let a: Float = saturate((span - abs(off)) / 14)
            if let letter = HUD.compassLetters[deg] {
                let cardinal = deg % 90 == 0
                let color: float4 = deg == 0 ? float4(1, 0.62, 0.3, a) : float4(1, 1, 1, (cardinal ? 1 : 0.85) * a)
                ui.text(letter, x, y0 + 12, size: cardinal ? 15 : 13, color: color, align: .center)
            } else if deg % 15 == 0 {
                ui.text("\(deg)", x, y0 + 15, size: 10, color: float4(1, 1, 1, 0.6 * a), align: .center)
                ui.rect(x - 0.75, y0 + h - 5, 1.5, 4, float4(1, 1, 1, 0.6 * a))
            } else {
                ui.rect(x - 0.5, y0 + h - 4, 1, 3, float4(1, 1, 1, 0.4 * a))
            }
        }
        // The middle, and the bearing under it.
        ui.quad(float2(cx, y0 + h - 5), float2(cx, y0 + h - 5), float2(cx + 5, y0 + h + 2), float2(cx - 5, y0 + h + 2), color: float4(1, 1, 1, 0.95))
        let bearing = Int(heading.rounded()) % 360
        let text = String(format: "%03d", bearing)
        ui.rect(cx - 21, y0 + h + 3, 42, 17, float4(0.03, 0.04, 0.05, 0.62))
        ui.text(text, cx, y0 + h + 4, size: 14, color: float4(1, 1, 1, 0.95), align: .center)

        // Markers along it, least important first.
        let laneY: Float = y0 + 7
        func place(_ target: float3, clampToEnds: Bool) -> (x: Float, a: Float)? {
            let b = HUD.compassBearing(from: v.eye, to: target)
            let off = HUD.compassOffset(bearing: b, heading: heading)
            if abs(off) > span {
                guard clampToEnds else { return nil }
                return (cx + (off > 0 ? span : -span) * ppd, 0.55)
            }
            return (cx + off * ppd, 1)
        }
        func caret(_ target: float3, x: Float, color: float4) {
            let dy = target.y - v.eye.y
            let flat = length(float2(target.x - v.eye.x, target.z - v.eye.z))
            guard abs(dy) > 4, abs(dy) > flat * 0.12 else { return }
            let cx2: Float = x + 10, cy: Float = laneY
            if dy > 0 {
                ui.quad(float2(cx2, cy - 4), float2(cx2, cy - 4), float2(cx2 + 4, cy + 2), float2(cx2 - 4, cy + 2), color: color)
            } else {
                ui.quad(float2(cx2 - 4, cy - 2), float2(cx2 + 4, cy - 2), float2(cx2, cy + 4), float2(cx2, cy + 4), color: color)
            }
        }
        if let r = game.royale {
            // The nearest buy station within 600 m.
            let near = r.stations.min { length($0.pos - p.pos) < length($1.pos - p.pos) }
            if let st = near, length(st.pos - p.pos) < 600, let m = place(st.pos, clampToEnds: false) {
                drawPingIcon(ui, .station, at: float2(m.x, laneY), r: 6.5, color: float4(1, 1, 1, 1), alpha: m.a * 0.9)
            }
            // The next safe circle, while outside it: in Mech Royale, the hex's, or in the move the way into the next hex.
            let me2 = float2(p.pos.x, p.pos.z)
            let safe = r.safeCircle(me2)
            let next3 = float3(safe.c.x, v.eye.y, safe.c.y)
            if r.phase != .ended && length(me2 - safe.c) > safe.r, let m = place(next3, clampToEnds: true) {
                let c = float2(m.x, laneY)
                ui.disc(c, 7.5, float4(0, 0, 0, 0.6 * m.a))
                drawRing(ui, c, 5.5, 2.2, float4(0.45, 0.75, 1, m.a))
                ui.disc(c, 1.8, float4(0.45, 0.75, 1, m.a), segments: 8)
            }
        }
        // Your mech, standing, while you aren't in it.
        if let m = game.ownMech(p), m.landed, p.mechID != m.id {
            let at = m.shownPos + float3(0, Mech.hipHeight, 0)
            if let q = place(at, clampToEnds: false) {
                drawPingIcon(ui, .ourMech, at: float2(q.x, laneY), r: 6.5, color: commsColor(p), alpha: q.a)
            }
        }
        // Squadmates: a small mark in their colour, red and blinking when down. A team match's team can be sixteen
        // strong: only the six nearest.
        var mates = nameTagSubjects(for: p)
        if !game.isRoyale && mates.count > 6 {
            mates = Array(mates.sorted { length($0.pos - p.pos) < length($1.pos - p.pos) }.prefix(6))
        }
        for s in mates {
            guard let q = place(s.pos, clampToEnds: false) else { continue }
            let c: float4 = s.kit.downed ? float4(1, 0.3, 0.25, 0.6 + 0.4 * sin(comms.clock * 7)) : commsColor(s)
            let tip = float2(q.x, laneY + 5)
            ui.quad(tip + float2(0, 1.5), tip + float2(0, 1.5), tip + float2(5.5, -8), tip + float2(-5.5, -8), color: float4(0, 0, 0, 0.6 * q.a))
            ui.quad(tip, tip, tip + float2(4, -6.5), tip + float2(-4, -6.5), color: float4(c.x, c.y, c.z, c.w * q.a))
            caret(s.pos + float3(0, 1.2, 0), x: q.x, color: float4(c.x, c.y, c.z, q.a))
        }
        // Pings, in their pinger's colour (red for enemies).
        for ping in game.pings(seenBy: p) where ping.kind.hasMarker {
            // Not one over the player's own head.
            let flat = length(float2(ping.pos.x - v.eye.x, ping.pos.z - v.eye.z))
            guard flat > 2, let owner = game.soldier(ping.owner), let q = place(ping.pos, clampToEnds: true) else { continue }
            let color = ping.kind.isEnemy ? float4(1, 0.23, 0.18, 1) : commsColor(owner)
            let a: Float = q.a * saturate(ping.left / 1.0)
            drawPingIcon(ui, ping.kind, at: float2(q.x, laneY), r: 6.5, color: color, alpha: a)
            caret(ping.pos, x: q.x, color: float4(color.x, color.y, color.z, a))
        }
    }

    // MARK: callouts

    /// "Reyes: Enemy here", at the left, newest at the bottom.
    private func drawCallouts(_ ui: UIBatch) {
        let lines = game.comms.callouts.suffix(4)
        guard !lines.isEmpty else { return }
        var y: Float = calloutBottom(ui) - Float(lines.count) * 26
        for line in lines {
            let a: Float = saturate((PingCallout.showTime + PingCallout.fadeTime - line.age) / PingCallout.fadeTime) * saturate(line.age * 8)
            let owner = game.soldier(line.owner)
            let c = owner.map { commsColor($0) } ?? float4(1, 1, 1, 1)
            let name = line.name + ":"
            let size: Float = 16
            let nameW = ui.measure(name + " ", size: size)
            let textW = ui.measure(line.text, size: size)
            let w: Float = 34 + nameW + textW + 12
            ui.rect(20, y, w, 23, float4(dim.x, dim.y, dim.z, dim.w * a))
            ui.rect(20, y, 3, 23, float4(c.x, c.y, c.z, a))
            let iconColor: float4 = line.enemy ? float4(1, 0.23, 0.18, 1) : c
            drawPingIcon(ui, line.kind, at: float2(36, y + 11.5), r: 7, color: iconColor, alpha: a)
            ui.text(name, 50, y + 2, size: size, color: float4(c.x, c.y, c.z, a))
            let textColor: float4 = line.enemy ? float4(1, 0.55, 0.5, a) : float4(1, 1, 1, a)
            ui.text(line.text, 50 + nameW, y + 2, size: size, color: textColor)
            y += 26
        }
    }

    // MARK: the wheel

    private func drawPingWheel(_ ui: UIBatch, _ input: PingInput, owner p: Soldier) {
        let c = ui.size * 0.5
        let options = PingKind.wheel
        let n = options.count
        let outer: Float = 150, inner: Float = 54
        let step: Float = 2 * .pi / Float(n)
        let chosen = input.selection
        let mine = commsColor(p)
        ui.disc(c, outer + 6, float4(0, 0, 0, 0.28), segments: 48)
        for (i, kind) in options.enumerated() {
            // Clockwise from the top, each a slice of the ring with a little gap.
            let mid: Float = Float(i) * step
            let a0: Float = mid - step * 0.5 + 0.025, a1: Float = mid + step * 0.5 - 0.025
            let on = chosen == i
            let fill: float4 = on ? float4(mine.x * 0.7, mine.y * 0.7, mine.z * 0.7, 0.88) : float4(0.04, 0.05, 0.06, 0.72)
            let parts = 8
            for k in 0..<parts {
                let t0: Float = a0 + (a1 - a0) * Float(k) / Float(parts)
                let t1: Float = a0 + (a1 - a0) * Float(k + 1) / Float(parts)
                let d0 = float2(sin(t0), -cos(t0)), d1 = float2(sin(t1), -cos(t1))
                ui.quad(c + d0 * inner, c + d0 * outer, c + d1 * outer, c + d1 * inner, color: fill)
            }
            let dir = float2(sin(mid), -cos(mid))
            let at = c + dir * ((inner + outer) * 0.5 - 6)
            let color: float4 = kind.isEnemy ? float4(1, 0.23, 0.18, 1) : mine
            drawPingIcon(ui, kind, at: at, r: on ? 15 : 12, color: color, alpha: on ? 1 : 0.85)
            ui.text(kind.wheelTitle, at.x, at.y + 18, size: 11, color: float4(1, 1, 1, on ? 1 : 0.75), align: .center)
        }
        // The middle: what letting go will do.
        ui.disc(c, inner - 6, float4(0.03, 0.04, 0.05, 0.8), segments: 32)
        let pointer = input.wheelVector
        if length(pointer) > 0.05 {
            // A notch on the inside of the ring, the way the mouse has gone.
            let d = normalize(pointer)
            let side = float2(-d.y, d.x)
            let base = c + d * (inner - 12)
            ui.quad(c + d * (inner - 3), c + d * (inner - 3), base + side * 6, base - side * 6, color: float4(mine.x, mine.y, mine.z, 0.95))
        }
        if let i = chosen {
            let kind = options[i]
            drawPingIcon(ui, kind, at: float2(c.x, c.y - 12), r: 11, color: kind.isEnemy ? float4(1, 0.23, 0.18, 1) : mine, alpha: 1)
            ui.text(kind.wheelTitle, c.x, c.y + 6, size: 11, color: float4(1, 1, 1, 1), align: .center)
        } else {
            ui.text("CANCEL", c.x, c.y - 8, size: 13, color: float4(1, 1, 1, 0.5), align: .center)
        }
    }
}
