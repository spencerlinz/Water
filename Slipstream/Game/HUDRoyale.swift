import Foundation
import simd

/// The royale screen: ring and squad counts at the top, a minimap, your squad and your own health and shield at the
/// bottom left, guns and heals at the bottom right, and the full map on demand.
extension HUD {
    func drawRoyale(_ ui: UIBatch, dt: Float, cameraYaw: Float, showMap: Bool) {
        // A squad on show after the match: nothing else on screen.
        if game.matchOver, let sc = showcase {
            drawShowcase(ui, sc.shown, xs: sc.xs)
            return
        }
        guard let r = game.royale, let p = game.player else { return }
        let W = ui.size.x, H = ui.size.y
        watchMechHits(p, dt: dt)
        // Their mech SYLVARA's, their headset shows her feed, not the world: nothing is drawn onto the world over it.
        let hijacked = self.hijacked
        if hijacked { drawHijackedFeed(ui) }

        drawCommsUnder(ui, dt: dt, hijacked: hijacked)
        if !hijacked { drawMechBars(ui, dt: dt) }
        // Through SYLVARA's scope, the scope is the crosshair (`drawSylvaraScope`).
        let sylvaraScope = p.scoped && game.mech(piloting: p)?.isSylvara == true
        if p.alive, sylvaraScope, let m = game.mech(piloting: p) {
            // Through it the scope is all there is on screen, with the ring's warning.
            noteDeaths(r, p)
            drawSylvaraScope(ui, m)
            // Under fire through the scope: marks on its rim toward each hit, the armour left, and what is coming.
            let R = H * 0.44
            drawMechHits(ui, m, centre: float2(W * 0.5, H * 0.5), radius: R, cameraYaw: cameraYaw)
            drawScopeArmor(ui, m, centre: float2(W * 0.5, H * 0.5), radius: R)
            drawMechAlerts(ui, m, y: H * 0.5 - R * 0.66)
            drawStuckPrompt(ui, m, y: H * 0.5 + R * 0.45)
            if r.outside(p.pos) {
                let a = 0.55 + 0.45 * sin(pulse * 6)
                ui.text("OUTSIDE THE RING  -\(Int(r.damage)) HP/s", W * 0.5, H * 0.12, size: 22, color: float4(0.5, 0.75, 1, a), align: .center)
            }
            return
        }
        if p.alive && !p.kit.aboard && !p.kit.downed {
            // PHASM's reticle is the revolver's six rounds (`drawPhasmReticle`, drawn with its panel).
            if game.mech(piloting: p)?.isPhasm != true { drawAim(ui, for: p) }
        } else if !p.alive {
            // Through the eyes of someone scoped in on SYLVARA: its scope, as they see it.
            if spectate.mode == .firstPerson, let s = spectate.subject, s.alive, s.scoped, let m = game.mech(piloting: s), m.isSylvara {
                drawSylvaraScope(ui, m)
            }
            drawSpectating(ui, dt: dt)
        }

        // Top: the ring's clock and how many are left.
        var stageText: String
        var stageColor = r.shrinking ? float4(1, 0.55, 0.35, 1) : white
        if let z = r.zombies {
            // Zombie mode's wave (`HUDZombies.swift`).
            (stageText, stageColor) = zombieStageText(z)
        } else if let k = r.killstreak {
            // Mech Killstreak's streak (`HUDKillstreak.swift`).
            (stageText, stageColor) = killstreakStageText(k, p)
        } else if let d = r.downpour {
            // Downpour's score, or the river (`HUDDownpour.swift`).
            (stageText, stageColor) = downpourStageText(d, p)
        } else if let hx = r.hexes {
            // Mech Royale's clock (`HUDHex.swift`).
            (stageText, stageColor) = hexStageText(hx)
        } else if r.stage >= r.stages.count {
            stageText = "FINAL RING"
        } else if r.shrinking {
            stageText = "RING \(r.stage + 1) CLOSING  \(clock(r.timeToNextEvent()))"
        } else {
            stageText = "RING \(r.stage + 1) CLOSES IN  \(clock(r.timeToNextEvent()))"
        }
        let alive = game.soldiers.filter { $0.alive && !$0.npc }.count
        ui.rect(W * 0.5 - 230, 14, 460, 58, dim)
        ui.text(stageText, W * 0.5, 20, size: 22, color: stageColor, align: .center)
        let standing = r.zombies.map { zombieStanding($0, p) } ?? r.killstreak.map { killstreakStanding($0, p) } ?? r.downpour.map { downpourStanding($0, p) }
            ?? (r.solo ? "ALIVE \(alive)    KILLS \(p.kills)" : "SQUADS \(r.squadsLeft)    ALIVE \(alive)    KILLS \(p.kills)")
        ui.text(standing, W * 0.5, 47, size: 16, color: float4(1, 1, 1, 0.75), align: .center)

        if p.alive && r.outside(p.pos) && !p.kit.aboard {
            let a = 0.55 + 0.45 * sin(pulse * 6)
            // (Downpour's ground is the storm's: outside it is dry country.)
            ui.text("\(r.downpour != nil ? "OUT OF THE STORM" : "OUTSIDE THE RING")  -\(Int(r.damage)) HP/s", W * 0.5, H * 0.3, size: 26, color: float4(0.5, 0.75, 1, a), align: .center)
            ui.gradient(0, 0, W, H * 0.12, top: float4(0.1, 0.3, 0.9, 0.35), bottom: float4(0, 0, 0, 0))
            ui.gradient(0, H * 0.88, W, H * 0.12, top: float4(0, 0, 0, 0), bottom: float4(0.1, 0.3, 0.9, 0.35))
        }
        if let hx = r.hexes { drawHexPrompt(ui, hx, p) }
        if let z = r.zombies { drawZombiePrompt(ui, z, p) }
        if let k = r.killstreak {
            drawKillstreakPrompt(ui, k, p)
            drawKillstreakBoard(ui, k, p)
        }
        if let d = r.downpour { drawDownpour(ui, d, p) }

        // Someone in the squad bought back.
        if var n = game.royaleNotice {
            n.age += dt
            game.royaleNotice = n.age < Royale.noticeTime ? n : nil
            centreBusy = true
            // Under the match's own banner (the night over, the match won) it isn't said: it would be drawn in its place.
            let a = game.banner.isEmpty ? saturate((Royale.noticeTime - n.age) * 2) * saturate(n.age * 6) : 0
            ui.text(n.title, W * 0.5, H * 0.24, size: 32, color: float4(0.55, 1, 0.6, a), align: .center)
            ui.text(n.sub, W * 0.5, H * 0.24 + 38, size: 16, color: float4(1, 1, 1, 0.85 * a), align: .center)
        }
        // Out, with the squad still in it: they can bring you back.
        if !p.alive && !r.solo && game.buyBackOpen && game.soldiers.contains(where: { $0.squad == p.squad && $0.alive }) && !spectate.falling {
            let carried = game.soldiers.contains { $0.squad == p.squad && $0.alive && game.holdsTag($0, of: p) }
            ui.text(carried ? "A squadmate has your dog tag: they can buy you back at a buy station for $\(Royale.buyBackPrice)."
                    : "Your dog tag is where you fell. A squadmate who picks it up can buy you back for $\(Royale.buyBackPrice).", W * 0.5, H - 122, size: 16,
                    color: float4(0.6, 1, 0.65, 0.9), align: .center)
        }

        if p.kit.aboard {
            ui.rect(W * 0.5 - 260, H * 0.72, 520, 64, dim)
            ui.text("\(inputName(.jump))  JUMP", W * 0.5, H * 0.72 + 6, size: 30, color: float4(1, 0.85, 0.35, 1), align: .center)
            let left = (1 - r.shipT) * r.shipLength / r.shipSpeed
            ui.text("The ship leaves the map in \(clock(left)). Look down to dive, level to glide.", W * 0.5, H * 0.72 + 40, size: 15, color: float4(1, 1, 1, 0.8), align: .center)
        }

        noteDeaths(r, p)
        if p.alive && !p.kit.aboard && !hijacked { drawMechParking(ui, r, p) }
        drawRoyaleMinimap(ui, r, p)
        drawKillFeedBelowMap(ui)
        if p.alive && !p.kit.aboard {
            drawSquadAndVitals(ui, r, p, cameraYaw: cameraYaw)
            if p.kit.downed {
                drawDowned(ui, p)
            } else if let m = game.mech(piloting: p) {
                drawMech(ui, m)
                drawMechHits(ui, m, centre: float2(W * 0.5, H * 0.5), radius: 210, cameraYaw: cameraYaw)
                // Under the MK-Ultra block while flying another's mech with it (`MindControl.swift`).
                drawMechAlerts(ui, m, y: m.trance > 0 && m.pilot == p.id ? H * 0.15 + 96 : H * 0.2)
                if !hijacked {
                    drawStuckPrompt(ui, m, y: H * 0.6)
                    drawMindControl(ui, m)
                    drawContest(ui, m)
                }
            } else {
                // On a hull in the suit, or on foot by a mech to fight for (`Commandeer.swift`).
                let fight = game.canCommandeer(p) ?? game.hatchToFight(p)
                if let m = fight { drawContest(ui, m) }
                drawInventoryKit(ui, p, dt: dt)
                if !inventoryOpen && fight == nil && !drawRevivePrompt(ui, p) && !drawMechPrompt(ui, p) { drawLootPrompt(ui, r, p) }
            }
        }
        if p.alive && !p.kit.aboard {
            if !hijacked {
                drawSylvaraWarning(ui, p)
                drawAimedMate(ui, p)
            }
            // Downpour has no money (`Downpour.swift`).
            if r.downpour == nil { drawMoney(ui, p) }
            // (Not while a mech parked by it is to be fought for: that prompt is there.)
            if game.royaleCanBuy(p) && !showBuy && !inventoryOpen && (game.mech(piloting: p) != nil || (game.canCommandeer(p) ?? game.hatchToFight(p)) == nil) {
                // Use opens it (Reload's input).
                let text = "\(inputName(.use))  BUY STATION"
                let w = ui.measure(text, size: 18) + 40
                let cx = ui.size.x * 0.5, y = ui.size.y * 0.64
                ui.rect(cx - w * 0.5, y, w, 32, dim)
                ui.rect(cx - w * 0.5, y, 4, 32, float4(0.55, 0.95, 0.55, 1))
                ui.text(text, cx, y + 6, size: 18, align: .center)
            } else if p.kit.mobileStation && p.explosive == .station && !showBuy && !inventoryOpen && !p.kit.downed && game.mech(piloting: p) == nil {
                // A mobile station in the explosive slot: where it would go now, or that there's no room for it here.
                let ok = game.plantSpot(for: p) != nil
                let key = inputName(.grenade)
                let text = ok ? "\(key)  PLANT MOBILE STATION" : "MOBILE STATION  -  FIND LEVEL OPEN GROUND TO PLANT IT"
                let w = ui.measure(text, size: ok ? 18 : 15) + 40
                let cx = ui.size.x * 0.5, y = ui.size.y * 0.64
                ui.rect(cx - w * 0.5, y, w, 32, dim)
                ui.rect(cx - w * 0.5, y, 4, 32, float4(0.55, 0.95, 0.55, ok ? 1 : 0.4))
                ui.text(text, cx, y + (ok ? 6 : 8), size: ok ? 18 : 15, color: float4(1, 1, 1, ok ? 1 : 0.6), align: .center)
            }
        }
        drawCommsOver(ui, dt: dt, cameraYaw: cameraYaw, hijacked: hijacked)
        if p.alive {
            drawExplosiveWheel(ui, p)
            drawHealWheel(ui, p)
        }
        drawBanner(ui)
        if game.hitMarker > 0 { drawHitMarker(ui) }
        // A pilot has the marks round the crosshair instead (`drawMechHits`).
        if let from = p.lastHitFrom, p.hurtFlash > 0.02, p.alive, game.mech(piloting: p) == nil { drawDamageArrow(ui, from: from, yaw: cameraYaw) }
        // At the end of a zombie night the night itself stays behind the results, not the map.
        if showMap || p.kit.aboard || (r.phase == .ended && r.zombies == nil && r.killstreak == nil && r.downpour == nil) { drawFullMap(ui, r, p, small: p.kit.aboard && !showMap) }
        if game.matchOver {
            if let z = r.zombies { drawZombieResults(ui, z, p) } else if let k = r.killstreak { drawKillstreakResults(ui, k, p) }
            else if let d = r.downpour { drawDownpourResults(ui, d, p) } else { drawResults(ui, r, p) }
        }
        drawGameChat(ui, dt: dt)
        drawVoice(ui)
    }

    private func drawKillFeedBelowMap(_ ui: UIBatch) {
        // The feed sits under the minimap on the right, and under the money and what was just paid when they show
        // (`drawMoney`), which are in the same column.
        let p = game.player!
        let money: Float = p.alive && !p.kit.aboard ? 44 + 27 * Float(game.moneyToasts.count) : 0
        ui.setTransform(scale: float2(1, 1), about: .zero, offset: float2(0, 250 + money))
        drawKillFeed(ui)
        ui.clearTransform()
    }

    // MARK: where a mech is upgraded

    /// With a mech of your own: round each buy station near, a ring on the ground as wide as the reach a mech must stand
    /// in for the station to serve its pilot (`Royale.mechStationReach`), green while yours is inside it, and over the
    /// nearest, what it is for.
    private func drawMechParking(_ ui: UIBatch, _ r: RoyaleState, _ p: Soldier) {
        guard let mine = game.mech(piloting: p) ?? game.ownMech(p), let v = commsView(ui) else { return }
        let reach = Royale.mechStationReach
        let nearest = r.stations.min { length($0.pos - v.eye) < length($1.pos - v.eye) }
        for st in r.stations {
            let far = length(float2(st.pos.x - v.eye.x, st.pos.z - v.eye.z))
            guard far < 180 else { continue }
            let inside = length(float2(mine.pos.x - st.pos.x, mine.pos.z - st.pos.z)) < reach && abs(mine.pos.y - st.pos.y) < 4
            let fade: Float = saturate((180 - far) / 60)
            let col = inside ? float4(0.45, 1, 0.5, 0.95 * fade) : float4(0.7, 1, 0.75, 0.6 * fade)
            let n = 64
            var last: (float2, Bool)?
            for k in 0...n {
                let a = Float(k) / Float(n) * 2 * .pi
                var q = st.pos + float3(cos(a), 0, sin(a)) * reach
                q.y = game.world.groundHeight(at: float3(q.x, st.pos.y + 3, q.z), radius: 0.2) + 0.08
                let s = v.project(q)
                if let l = last, l.1 && s.front {
                    ui.line(l.0, s.pos, 4, float4(0, 0, 0, 0.35 * fade))
                    ui.line(l.0, s.pos, 2, col)
                }
                last = (s.pos, s.front)
            }
            if let n = nearest, n.pos == st.pos, far < 90 {
                let label = v.project(st.pos + float3(0, 3.4, 0))
                if label.front {
                    ui.text(inside ? "\(inputName(.reload))  SHOP FROM YOUR MECH" : "PARK YOUR MECH IN THE RING TO UPGRADE", label.pos.x, label.pos.y,
                            size: 14, color: col, align: .center)
                }
            }
        }
    }

    // MARK: minimap

    private func drawRoyaleMinimap(_ ui: UIBatch, _ r: RoyaleState, _ p: Soldier) {
        let size: Float = 230, span: Float = 700
        let ox = ui.size.x - size - 20, oy: Float = 20
        let center = p.kit.aboard ? r.shipPos : p.pos
        let scale = size / span
        func at(_ q: float2) -> float2 { float2(ox + size * 0.5 + (q.x - center.x) * scale, oy + size * 0.5 + (q.y - center.z) * scale) }
        ui.rect(ox, oy, size, size, float4(0.05, 0.07, 0.09, seeThrough ? 0.25 : 0.72))
        if let pic = mapPicture() {
            // The 700 m round the player, cut from the map picture.
            let L = r.layout.playable
            let mapSpan = Swift.max(L.max.x - L.min.x, L.max.z - L.min.z)
            let u0 = float2((center.x - span * 0.5 - L.min.x) / mapSpan, (center.z - span * 0.5 - L.min.z) / mapSpan)
            let u1 = u0 + float2(repeating: span / mapSpan)
            ui.image(pic, ox, oy, size, size, tint: float4(1, 1, 1, seeThrough ? 0.5 : 0.92), uv0: u0, uv1: u1)
        }
        ui.frame(ox, oy, size, size, 1.5, float4(1, 1, 1, 0.25))
        drawRings(ui, r, at: at, scale: scale, clip: (ox, oy, size, size))
        for poi in r.layout.pois {
            let q = at(float2(poi.center.x, poi.center.z))
            guard q.x > ox + 10 && q.x < ox + size - 10 && q.y > oy + 8 && q.y < oy + size - 16 else { continue }
            ui.text(poi.name.uppercased(), q.x, q.y - 19, size: 11, color: float4(1, 1, 1, 0.6), align: .center)
        }
        for st in r.stations {
            let q = at(float2(st.pos.x, st.pos.z))
            guard q.x > ox + 6 && q.x < ox + size - 6 && q.y > oy + 6 && q.y < oy + size - 6 else { continue }
            stationIcon(ui, q, small: true)
        }
        drawDeathMarks(ui, r, at: at, clip: (ox, oy, size, size), labels: false)
        drawSquadTags(ui, r, p, at: at, clip: (ox, oy, size, size), r: 5)
        for s in game.soldiers where s.squad == p.squad && s.alive && s !== p && !s.kit.aboard {
            let q = at(float2(s.pos.x, s.pos.z))
            guard q.x > ox && q.x < ox + size && q.y > oy && q.y < oy + size else { continue }
            ui.disc(q, 4, squadColor(s))
        }
        drawMapPings(ui, at: { at(float2($0.x, $0.z)) }, clip: (ox, oy, size, size), r: 7)
        let q = at(float2(center.x, center.z))
        let d = float2(-sin(p.yaw), -cos(p.yaw))
        let rr = float2(-d.y, d.x)
        ui.quad(q + d * 9, q + d * 9, q - d * 5 + rr * 5, q - d * 5 - rr * 5, color: white)
    }

    /// The current ring (solid) and the next one (thin), as polylines clipped to a panel.
    private func drawRings(_ ui: UIBatch, _ r: RoyaleState, at: (float2) -> float2, scale: Float, clip: (Float, Float, Float, Float), fill: Bool = false) {
        // Mech Royale: the board, its walls and each hex's ring (`HUDHex.swift`).
        if let hx = r.hexes {
            drawHexBoard(ui, hx, at: at, clip: clip, fill: fill)
            return
        }
        func circle(_ c: float2, _ radius: Float, _ width: Float, _ color: float4) {
            let n = 96
            for k in 0..<n {
                let a0 = Float(k) / Float(n) * 2 * .pi, a1 = Float(k + 1) / Float(n) * 2 * .pi
                let p0 = at(c + float2(cos(a0), sin(a0)) * radius), p1 = at(c + float2(cos(a1), sin(a1)) * radius)
                let inside = { (q: float2) in q.x >= clip.0 && q.x <= clip.0 + clip.2 && q.y >= clip.1 && q.y <= clip.1 + clip.3 }
                if inside(p0) && inside(p1) { ui.line(p0, p1, width, color) }
            }
        }
        circle(r.center, r.radius, 2.5, float4(0.35, 0.65, 1, 0.95))
        if r.stage < r.stages.count { circle(r.nextCenter, r.nextRadius, 1.5, float4(1, 1, 1, 0.85)) }
    }

    /// Fallen squadmates' dog tags lying where they fell, as gold diamonds: someone has to fetch one to buy them back.
    private func drawSquadTags(_ ui: UIBatch, _ r: RoyaleState, _ p: Soldier, at: (float2) -> float2, clip: (Float, Float, Float, Float), r size: Float) {
        guard !r.tagLoot.isEmpty else { return }
        let gold = float4(1, 0.82, 0.35, 0.6 + 0.4 * sin(pulse * 5))
        for i in r.tagLoot where i < r.loot.count && !r.loot[i].taken {
            let item = r.loot[i]
            guard let owner = game.soldier(item.count), owner.squad == p.squad, !owner.alive else { continue }
            let q = at(float2(item.pos.x, item.pos.z))
            guard q.x > clip.0 && q.x < clip.0 + clip.2 && q.y > clip.1 && q.y < clip.1 + clip.3 else { continue }
            ui.quad(q + float2(0, -size), q + float2(size, 0), q + float2(0, size), q + float2(-size, 0), color: float4(0, 0, 0, 0.6))
            let k = size * 0.7
            ui.quad(q + float2(0, -k), q + float2(k, 0), q + float2(0, k), q + float2(-k, 0), color: gold)
        }
    }

    func squadColor(_ s: Soldier) -> float4 {
        [float4(1, 0.82, 0.3, 1), float4(0.45, 0.85, 1, 1), float4(0.6, 1, 0.55, 1), float4(1, 0.55, 0.8, 1)][s.id % 4]
    }

    // MARK: full map

    private func drawFullMap(_ ui: UIBatch, _ r: RoyaleState, _ p: Soldier, small: Bool) {
        let L = r.layout.playable
        let side = small ? Swift.min(ui.size.y * 0.42, 420) : Swift.min(ui.size.y * 0.8, ui.size.x * 0.6)
        let ox = small ? 20 : (ui.size.x - side) * 0.5, oy = small ? 20 : (ui.size.y - side) * 0.5
        let span = Swift.max(L.max.x - L.min.x, L.max.z - L.min.z)
        let scale = side / span
        func at(_ q: float2) -> float2 { float2(ox + (q.x - L.min.x) * scale, oy + (q.y - L.min.z) * scale) }
        ui.rect(ox, oy, side, side, float4(0.06, 0.08, 0.1, 0.86))
        if let pic = mapPicture() {
            ui.image(pic, ox, oy, side, side)
        } else {
            drawCoarseGround(ui, L, ox: ox, oy: oy, side: side, span: span, small: small)
        }
        ui.frame(ox, oy, side, side, 2, float4(1, 1, 1, 0.3))
        // The ship's line.
        if r.shipT < 1 {
            ui.line(at(float2(r.shipStart.x, r.shipStart.z)), at(float2(r.shipEnd.x, r.shipEnd.z)), 2, float4(1, 0.85, 0.35, 0.7))
            ui.disc(at(float2(r.shipPos.x, r.shipPos.z)), 5, float4(1, 0.85, 0.35, 1))
        }
        drawRings(ui, r, at: at, scale: scale, clip: (ox, oy, side, side), fill: true)
        for poi in r.layout.pois {
            let q = at(float2(poi.center.x, poi.center.z))
            // A name by the map's edge is kept inside it.
            let name = poi.name.uppercased(), size: Float = small ? 11 : 15
            let half = ui.measure(name, size: size) * 0.5
            let nx = Swift.min(Swift.max(q.x, ox + half + 3), ox + side - half - 3)
            ui.text(name, nx, q.y - (small ? 19 : 26), size: size, color: poi.tier >= 2 ? float4(1, 0.8, 0.45, 0.95) : float4(1, 1, 1, 0.8), align: .center)
        }
        for st in r.stations { stationIcon(ui, at(float2(st.pos.x, st.pos.z)), small: small) }
        drawDeathMarks(ui, r, at: at, clip: (ox, oy, side, side), labels: !small)
        drawSquadTags(ui, r, p, at: at, clip: (ox, oy, side, side), r: small ? 5 : 7)
        for s in game.soldiers where s.squad == p.squad && s.alive && !s.kit.aboard {
            ui.disc(at(float2(s.pos.x, s.pos.z)), s === p ? 6 : 4.5, squadColor(s))
        }
        drawMapPings(ui, at: { at(float2($0.x, $0.z)) }, clip: (ox, oy, side, side), r: small ? 7 : 9)
        if !small { ui.text("MAP", ox + side * 0.5, oy - 30, size: 22, align: .center) }
    }

    /// Without the picture: the ground coarsely, water blue and high ground lighter.
    private func drawCoarseGround(_ ui: UIBatch, _ L: AABB, ox: Float, oy: Float, side: Float, span: Float, small: Bool) {
        let n = small ? 40 : 64
        let cell = side / Float(n)
        for j in 0..<n {
            for i in 0..<n {
                let x = L.min.x + (Float(i) + 0.5) / Float(n) * span, z = L.min.z + (Float(j) + 0.5) / Float(n) * span
                if game.world.waterLevel(x, z) != nil {
                    ui.rect(ox + Float(i) * cell, oy + Float(j) * cell, cell + 0.5, cell + 0.5, float4(0.12, 0.3, 0.45, 0.9))
                } else if let t = game.world.terrain {
                    let h = saturate(t.height(x, z) / Swift.max(t.maxHeight, 1))
                    ui.rect(ox + Float(i) * cell, oy + Float(j) * cell, cell + 0.5, cell + 0.5, float4(0.2 + h * 0.25, 0.24 + h * 0.22, 0.18 + h * 0.15, 0.85))
                }
            }
        }
    }

    // MARK: squad and vitals

    /// In a royale, the top of the squad's list down the left (`drawSquadAndVitals`, `drawSquadRows`), for what goes over it.
    func squadListTop(_ ui: UIBatch) -> Float? {
        guard game.isRoyale, let p = game.player, p.alive, !p.kit.aboard else { return nil }
        let mates = game.soldiers.filter { $0.squad == p.squad && $0 !== p && !$0.npc }.count
        if mates > 6 { return ui.size.y - 121 - Float(mates - 1) * 21 }
        let rows = game.soldiers.filter { $0.squad == p.squad && $0 !== p }.count
        return rows > 0 ? ui.size.y - 150 - Float(rows - 1) * 34 : nil
    }

    private func drawSquadAndVitals(_ ui: UIBatch, _ r: RoyaleState, _ p: Soldier, cameraYaw: Float) {
        let H = ui.size.y
        var y = H - 150
        // A big squad (zombie mode's fifteen) in slimmer rows.
        let mates = game.soldiers.filter { $0.squad == p.squad && $0 !== p && !$0.npc }
        if mates.count > 6 {
            drawSquadRows(ui, mates, p, cameraYaw: cameraYaw)
        }
        for s in mates where mates.count <= 6 {
            ui.rect(24, y, 250, 30, dim)
            ui.disc(float2(36, y + 15), 5, s.alive ? squadColor(s) : float4(0.5, 0.5, 0.5, 1))
            ui.text(s.name, 48, y + 2, size: 14, color: s.alive ? white : float4(1, 1, 1, 0.4))
            if s.alive && s.kit.downed {
                // Down: what's left of their bleed, a revive under way, and which way and how far they are.
                let reviving = s.kit.reviver >= 0
                let blink: Float = 0.6 + 0.4 * sin(pulse * 7)
                let a: Float = reviving ? 1 : blink
                ui.text(reviving ? "REVIVING" : "DOWN", 48, y + 16, size: 11, color: float4(1, 0.35, 0.3, a))
                bar(ui, 150, y + 7, 110, 6, s.kit.bleed / 100, float4(1, 0.3, 0.25, 1), 1)
                if reviving { ui.rect(150, y + 16, 110 * saturate(s.kit.reviveT / Royale.reviveTime), 6, float4(0.45, 1, 0.5, 1)) }
                let d = s.pos - p.pos
                let dist = length(float2(d.x, d.z))
                let ang = wrapAngle(atan2(-d.x, -d.z) - cameraYaw)
                let arrows = ["^", "^>", ">", "v>", "v", "<v", "<", "<^"]
                let eighth: Float = -ang / (Float.pi / 4)
                let k: Int = (Int(eighth.rounded()) % 8 + 8) % 8
                ui.text("\(arrows[k]) \(Int(dist)) m", 282, y + 7, size: 14, color: float4(1, 0.45, 0.4, 1))
            } else if s.alive, let m = game.mech(piloting: s) {
                // In a mech: the mech's armour, the one bar that moves when it's hit, with its kind beside the name.
                let frac = saturate(m.health / Swift.max(m.maxHealth, 1))
                // (Under the name: beside it, a long name ran into it.)
                ui.text(m.spec.name, 48, y + 19, size: 10, color: float4(1, 1, 1, 0.55))
                bar(ui, 150, y + 7, 110, 15, frac, frac < 0.3 ? float4(1, 0.35, 0.3, 1) : float4(0.92, 0.92, 0.92, 1), 1)
                drawOvershield(ui, m, x: 150, y: y + 7, w: 110, h: 15)
            } else if s.alive {
                if s.kit.suit {
                    bar(ui, 150, y + 7, 110, 6, s.suitGuns.shield / Suit.shieldMax, HUD.suitCyan, 1)
                } else {
                    bar(ui, 150, y + 7, 110, 6, s.kit.shield / 100, shieldColor(s.kit.plate), s.kit.maxShield / 100)
                }
                bar(ui, 150, y + 16, 110, 6, s.health / 100, float4(0.92, 0.92, 0.92, 1), 1)
            } else if game.buyBackOpen {
                // Out: with their dog tag, a station can bring them back.
                let mine = game.holdsTag(p, of: s), held = mine || game.soldiers.contains { $0.squad == p.squad && $0.alive && game.holdsTag($0, of: s) }
                // Short, to stay in the row.
                let out = mine ? "OUT - TAG: BUY BACK $\(Royale.buyBackPrice)" : held ? "OUT - A MATE HAS THE TAG" : "OUT - PICK UP THE TAG"
                ui.text(out, 150, y + 8, size: Swift.min(11, 11 * 120 / Swift.max(ui.measure(out, size: 11), 1)), color: mine ? float4(1, 0.82, 0.35, 0.95) : float4(0.6, 1, 0.65, 0.75))
            }
            y -= 34
        }
        let by = H - 74
        ui.rect(24, by, 330, 54, dim)
        ui.text(p.name, 36, by + 4, size: 15, color: float4(1, 1, 1, 0.8))
        if p.kit.suit {
            // In the anti-mech suit, its own four bars of armour, in the suit's cyan: the plate is set aside till it's off.
            ui.text("SUIT ARMOR", 340, by + 4, size: 13, color: HUD.suitCyan, align: .right)
            bar(ui, 36, by + 24, 306, 9, p.suitGuns.shield / Suit.shieldMax, HUD.suitCyan, 1)
        } else {
            ui.text(p.kit.plate > 0 ? "PLATE \(["I", "II", "III"][p.kit.plate - 1])" : "NO PLATE", 340, by + 4, size: 13, color: shieldColor(p.kit.plate), align: .right)
            bar(ui, 36, by + 24, 306, 9, p.kit.shield / 100, shieldColor(p.kit.plate), p.kit.maxShield / 100)
        }
        if p.kit.downed {
            bar(ui, 36, by + 37, 306, 9, p.kit.bleed / 100, float4(1, 0.3, 0.25, 1), 1)
        } else {
            let hpColor = p.health < 30 ? float4(1, 0.35, 0.3, 1) : float4(0.95, 0.95, 0.95, 1)
            bar(ui, 36, by + 37, 306, 9, p.health / 100, hpColor, 1)
        }
    }

    /// Knocked down: the screen edges red, how long is left, and whether help is coming.
    private func drawDowned(_ ui: UIBatch, _ p: Soldier) {
        let W = ui.size.x, H = ui.size.y
        let edge = float4(0.6, 0, 0, 0.5)
        ui.gradient(0, 0, W, H * 0.2, top: edge, bottom: float4(0, 0, 0, 0))
        ui.gradient(0, H * 0.8, W, H * 0.2, top: float4(0, 0, 0, 0), bottom: edge)
        let cx = W * 0.5, y = H * 0.6
        ui.rect(cx - 220, y - 8, 440, 88, dim)
        ui.text("KNOCKED DOWN", cx, y, size: 30, color: float4(1, 0.4, 0.35, 1), align: .center)
        if p.kit.reviver >= 0, let m = game.soldier(p.kit.reviver) {
            ui.text("\(m.name.uppercased()) IS GETTING YOU UP", cx, y + 38, size: 16, color: float4(0.6, 1, 0.65, 1), align: .center)
            ui.rect(cx - 160, y + 60, 320, 10, float4(1, 1, 1, 0.15))
            ui.rect(cx - 160, y + 60, 320 * saturate(p.kit.reviveT / Royale.reviveTime), 10, float4(0.45, 1, 0.5, 1))
        } else {
            let left = p.kit.bleed / 100 * Royale.bleedTime
            ui.text("Crawl to your squad. Bleeding out in \(clock(left))", cx, y + 38, size: 16, color: float4(1, 1, 1, 0.85), align: .center)
            ui.rect(cx - 160, y + 60, 320, 10, float4(1, 1, 1, 0.15))
            ui.rect(cx - 160, y + 60, 320 * saturate(p.kit.bleed / 100), 10, float4(1, 0.3, 0.25, 1))
        }
    }

    /// Over a downed squadmate: hold Use to get them up, and how far it has got. Returns whether it showed.
    /// Watches for soldiers dying: a squadmate's death is marked for the rest of the match, and an enemy the squad
    /// killed is marked where their kit lies for two minutes.
    private func noteDeaths(_ r: RoyaleState, _ p: Soldier) {
        if r.time < lastRoyaleTime || wasAlive.count != game.soldiers.count {
            deathMarks.removeAll()
            wasAlive = game.soldiers.map(\.alive)
        }
        lastRoyaleTime = r.time
        var squadNames: Set<String>?
        for (i, s) in game.soldiers.enumerated() {
            defer { wasAlive[i] = s.alive }
            guard wasAlive[i], !s.alive else { continue }
            let mate = s.squad == p.squad && s !== p
            if squadNames == nil { squadNames = Set(game.soldiers.filter { $0.squad == p.squad }.map(\.name)) }
            let byUs = !mate && game.killFeed.contains { !$0.knock && $0.victim == s.name && squadNames!.contains($0.killer) }
            if mate || byUs { deathMarks[i] = DeathMark(pos: s.pos, time: r.time, mate: mate, name: s.name) }
        }
    }

    /// Death marks on a map: a grey cross for a fallen squadmate (with their name on the big map), an orange box for
    /// an enemy's kit, fading out after two minutes.
    private func drawDeathMarks(_ ui: UIBatch, _ r: RoyaleState, at: (float2) -> float2, clip: (Float, Float, Float, Float), labels: Bool) {
        for m in deathMarks.values {
            let age = r.time - m.time
            if !m.mate && age > DeathMark.enemyLife { continue }
            let q = at(float2(m.pos.x, m.pos.z))
            guard q.x > clip.0 + 5 && q.x < clip.0 + clip.2 - 5 && q.y > clip.1 + 5 && q.y < clip.1 + clip.3 - 5 else { continue }
            if m.mate {
                let k: Float = 5.5
                for (a, b) in [(float2(-k, -k), float2(k, k)), (float2(-k, k), float2(k, -k))] {
                    ui.line(q + a, q + b, 4, float4(0, 0, 0, 0.7))
                    ui.line(q + a, q + b, 2, float4(0.85, 0.85, 0.85, 1))
                }
                if labels { ui.text(m.name, q.x, q.y + 8, size: 12, color: float4(0.9, 0.9, 0.9, 0.9), align: .center) }
            } else {
                let a = saturate((DeathMark.enemyLife - age) / 20)
                ui.rect(q.x - 4.5, q.y - 4.5, 9, 9, float4(0, 0, 0, 0.7 * a))
                ui.rect(q.x - 3.5, q.y - 3.5, 7, 7, float4(1, 0.55, 0.15, a))
            }
        }
    }

    /// A buy station on a map: a green square with a dollar sign.
    private func stationIcon(_ ui: UIBatch, _ q: float2, small: Bool) {
        let h: Float = small ? 6 : 8
        ui.rect(q.x - h, q.y - h, h * 2, h * 2, float4(0.08, 0.3, 0.12, 0.9))
        ui.frame(q.x - h, q.y - h, h * 2, h * 2, 1, float4(0.55, 0.95, 0.55, 0.9))
        ui.text("$", q.x, q.y - h + 1, size: h * 1.7, color: float4(0.7, 1, 0.7, 1), align: .center)
    }

    /// Your money, under the minimap, and what you were just paid for below it.
    private func drawMoney(_ ui: UIBatch, _ p: Soldier) {
        let W = ui.size.x, y: Float = 260
        let green = float3(0.55, 0.95, 0.55)
        ui.text("$\(p.money)", W - 26, y, size: 26, color: float4(green, 1), align: .right)
        var ty = y + 34
        for t in game.moneyToasts.reversed() {
            let a = saturate((Game.moneyToastTime - t.age) * 3) * saturate(t.age * 10)
            let label = "+$\(t.amount)  \(t.reason.text)"
            let w = ui.measure(label, size: 15) + 20
            ui.rect(W - 24 - w, ty - 3, w, 24, float4(dim.x, dim.y, dim.z, dim.w * a))
            ui.text(label, W - 34, ty, size: 15, color: float4(green, a), align: .right)
            ty += 27
        }
    }

    /// The buy station's menu: what's for sale, the price, and a number key for each.
    /// A squadmate under the crosshair: their name, and how far, just above it.
    private func drawAimedMate(_ ui: UIBatch, _ p: Soldier) {
        let eye = p.eye, fwd = p.forward
        var best: (s: Soldier, d: Float, off: Float)?
        for s in game.soldiers where s !== p && s.alive && s.squad == p.squad && !s.kit.aboard {
            let chest = s.pos + float3(0, s.kit.downed ? 0.45 : 1.15, 0)
            let to = chest - eye
            let d = length(to)
            guard d > 1, d < 300 else { continue }
            // Within the body's width of the line of sight, or a degree and a half when far off.
            let off = acos(simd_clamp(dot(to / d, fwd), -1, 1))
            let reach = Swift.max(atan(0.55 / d), 0.026)
            guard off < reach, best.map({ off < $0.off }) ?? true else { continue }
            guard game.world.lineOfSight(eye, chest) else { continue }
            best = (s, d, off)
        }
        guard let m = best else { return }
        let cx = ui.size.x * 0.5, cy = ui.size.y * 0.5
        let teal = float4(0.45, 0.95, 0.9, 1)
        let label = m.s.name.uppercased()
        let w = ui.measure(label, size: 17) + 22
        ui.rect(cx - w * 0.5, cy - 66, w, 26, float4(0, 0, 0, 0.45))
        ui.text(label, cx, cy - 62, size: 17, color: teal, align: .center)
        let note = m.s.kit.downed ? "DOWN  \(Int(m.d)) M" : "\(Int(m.d)) M"
        ui.text(note, cx, cy - 38, size: 12, color: float4(1, 1, 1, 0.75), align: .center)
    }

    private func drawRevivePrompt(_ ui: UIBatch, _ p: Soldier) -> Bool {
        guard let t = game.reviveTarget(p) else { return false }
        let cx = ui.size.x * 0.5, y = ui.size.y * 0.58
        let busy = t.kit.reviver >= 0 && t.kit.reviver != p.id
        let mine = t.kit.reviver == p.id
        let text = mine ? "REVIVING \(t.name.uppercased())" : busy ? "\(t.name.uppercased()) IS BEING REVIVED" : "HOLD \(inputName(.use))  REVIVE \(t.name.uppercased())"
        let w: Float = Swift.max(ui.measure(text, size: 18) + 30, 280)
        let h: Float = mine ? 44 : 32
        ui.rect(cx - w * 0.5, y, w, h, dim)
        ui.rect(cx - w * 0.5, y, 4, h, float4(0.45, 1, 0.5, 1))
        ui.text(text, cx, y + 6, size: 18, align: .center)
        if mine {
            ui.rect(cx - w * 0.5 + 14, y + 32, w - 28, 6, float4(1, 1, 1, 0.15))
            ui.rect(cx - w * 0.5 + 14, y + 32, (w - 28) * saturate(t.kit.reviveT / Royale.reviveTime), 6, float4(0.45, 1, 0.5, 1))
        }
        return true
    }

    // MARK: mechs

    /// A rocket launcher up to the eye: brackets that close in on the crosshair as it locks onto a mech.
    func drawLock(_ ui: UIBatch, _ p: Soldier) {
        guard p.scoped, p.adsT >= 0.9 else { return }
        let cx = ui.size.x * 0.5, cy = ui.size.y * 0.5
        guard let id = p.lockMech, let m = game.mech(id) else {
            ui.text("NO LOCK", cx, cy + 70, size: 14, color: float4(1, 1, 1, 0.5), align: .center)
            return
        }
        let f = saturate(p.lockT / Launchers.lockTime)
        let locked = f >= 1
        let color = locked ? float4(1, 0.3, 0.25, 1) : float4(1, 0.85, 0.35, 0.9)
        let r = 90 - 50 * f
        for (sx, sy) in [(Float(-1), Float(-1)), (1, -1), (1, 1), (-1, 1)] {
            let x = cx + sx * r, y = cy + sy * r
            ui.rect(sx < 0 ? x : x - 18, y - 1.5, 18, 3, color)
            ui.rect(x - 1.5, sy < 0 ? y : y - 18, 3, 18, color)
        }
        let d = Int(length(m.pos - p.pos))
        ui.text(locked ? "LOCKED  \(d) M" : "LOCKING", cx, cy + r + 14, size: 16, color: color, align: .center)
    }

    /// Use rides on Reload's input (Apex's way). In a mech, then, holding it climbs out (drop's hold, there being
    /// nothing to drop), and the sword is on the knife's quick strike.
    private var climbOutKey: String { inputName(.drop) }
    /// What Reload's tap does from the cockpit: by a buy station, it opens the shop; else this.
    private func cockpitReload(_ what: String) -> String { game.player.map { game.canBuy($0) } == true ? "SHOP" : what }
    /// The climb-out hint in a mech's line of keys, with its gap before it; none in Mech Killstreak, where nobody gets out.
    private var climbOut: String { game.royale?.killstreak != nil ? "" : "    \(climbOutKey) CLIMB OUT" }
    private var swordKey: String { inputName(.melee) }

    /// Beside a mech that is theirs to take: how to get in. Or theirs on its way down.
    private func drawMechPrompt(_ ui: UIBatch, _ p: Soldier) -> Bool {
        let cx = ui.size.x * 0.5, y = ui.size.y * 0.58
        let text: String
        if let id = p.vinedBy, game.mech(id) != nil {
            // Held in a SEEKER's vines (`MechSeeker.swift`): how near they are to tearing free.
            text = "HELD BY VINES  -  MASH \(inputName(.jump)) TO TEAR FREE  \(Int((saturate(p.vineFree) * 100).rounded()))%"
            let w = ui.measure(text, size: 20) + 34
            ui.rect(cx - w * 0.5, y, w, 34, dim)
            ui.rect(cx - w * 0.5, y, 4, 34, float4(0.9, 0.15, 0.12, 1))
            ui.rect(cx - w * 0.5, y + 31, w * saturate(p.vineFree), 3, float4(0.9, 0.15, 0.12, 1))
            ui.text(text, cx, y + 6, size: 20, color: float4(1, 0.8, 0.75, 1), align: .center)
            return true
        } else if p.boardCool > 0, p.mechID == nil, p.boarding == nil, let m = game.mechs.first(where: {
            $0.landed && !$0.wrecked && length(float2($0.pos.x - p.pos.x, $0.pos.z - p.pos.z)) < $0.spec.reach + 1 }) {
            // Just thrown out (or off): how long before they can climb in or fight for it again.
            text = "\(m.spec.name)  -  WAIT \(Int(p.boardCool.rounded(.up))) s TO CLIMB IN"
        } else if let m = game.mechToBoard(p) {
            text = "\(inputName(.use))  PILOT \(m.spec.name)"
        } else if let suit = game.suitToEnter(p) {
            text = "\(inputName(.use))  CLIMB INTO THE SUIT  -  BATTERY \(Int((suit.guns.battery * 100).rounded()))%"
        } else if let m = game.ownMech(p), !m.landed {
            text = "\(m.spec.name) INBOUND  \(String(format: "%.0f", m.dropT.rounded(.up)))"
        } else {
            return false
        }
        let w = ui.measure(text, size: 20) + 34
        ui.rect(cx - w * 0.5, y, w, 34, dim)
        ui.rect(cx - w * 0.5, y, 4, 34, float4(1, 0.7, 0.25, 1))
        ui.text(text, cx, y + 6, size: 20, align: .center)
        return true
    }

    /// In a mech: its armour, and what it has been bought (dash, cannon, rockets, sword), each with its key and state;
    /// what hasn't been bought is shown locked, to be bought at a station.
    private func drawMech(_ ui: UIBatch, _ m: Mech) {
        let W = ui.size.x, H = ui.size.y
        let x = W * 0.5 - 300, y = H - 100
        // Its own look, matched to its cab (`HUDMechStyle.swift`).
        let look = mechStyle(m)
        ui.rect(x, y, 600, 82, float4(look.panel.x, look.panel.y, look.panel.z, seeThrough ? Swift.min(look.panel.w, 0.25) : look.panel.w))
        drawMechTrim(ui, look, x: x, y: y, w: 600, h: 82)
        let frac = saturate(m.health / m.maxHealth)
        let hull = frac > 0.35 ? look.hull : float4(1, 0.35, 0.25, 0.75 + 0.25 * sin(pulse * 8))
        // SYLVARA comes with all the armour it will ever have.
        let armored = m.has(.armor) || m.spec.shop.isEmpty
        let named = m.spec.name + (armored ? "" : "  -  HALF ARMOR") + (m.tide ? "  -  ON THE TIDE" : "")
        ui.text(named, x + 14, y + 8, size: 16, color: m.tide ? HUD.tideBlue : look.name)
        // SYLVARA's special round, when one is in, beside her name (`roundStatus`).
        if m.isSylvara, let loaded = roundStatus(m) {
            ui.text(loaded, x + 24 + ui.measure(named, size: 16), y + 10, size: 13, color: m.round == .standard ? float4(0.8, 0.45, 1, 1) : m.round.color)
        }
        let armour = "\(Int(Swift.min(m.health, m.maxHealth).rounded(.up)))"
        ui.text(armour, x + 586, y + 4, size: 22, color: hull, align: .right)
        // A mend shield over it (`SylvaraRounds.swift`): its own number, in mint, before the armour's.
        if m.overshield > 0 {
            ui.text("+\(Int(m.overshield.rounded(.up))) SHIELD", x + 586 - ui.measure(armour, size: 22) - 10, y + 9, size: 14,
                    color: HUD.shieldMint, align: .right)
        }
        // The bar is the whole of what it could have: without the armour bought, half of it is hollow.
        let full: Float = 572
        let have = full * m.maxHealth / Swift.max(m.spec.maxHealth, m.maxHealth)
        ui.rect(x + 14, y + 30, full, 12, float4(1, 1, 1, 0.06))
        ui.rect(x + 14, y + 30, have, 12, float4(1, 1, 1, 0.12))
        ui.rect(x + 14, y + 30, have * frac, 12, hull)
        drawOvershield(ui, m, x: x + 14, y: y + 30, w: have, h: 12)
        // Four slots: each feature, its key, and how ready it is.
        let slotW: Float = 143
        func slot(_ k: Int, _ f: Mech.Features, _ key: String, _ name: String, _ fill: Float, _ hot: Bool) {
            let sx = x + 14 + Float(k) * slotW
            let owned = m.has(f)
            // Its mark, from the second on (`MechMarks.swift`).
            let mk = m.mark(f)
            let said = mk > 1 && name.count < 15 ? "\(name)  \(Mech.markNames[mk].dropFirst(3))" : name
            // A long one (a mouse button's name, a long weapon) is drawn smaller to stay in its slot.
            let label = owned ? "\(key)  \(said)" : said
            let ls = Swift.min(13, 13 * (slotW - 10) / Swift.max(ui.measure(label, size: 13), 1))
            ui.text(label, sx, y + 50 + (13 - ls) * 0.5, size: ls, color: owned ? (hot ? float4(1, 0.4, 0.3, 1) : look.label) : float4(1, 1, 1, 0.3))
            if owned {
                ui.rect(sx, y + 68, slotW - 14, 6, float4(1, 1, 1, 0.15))
                ui.rect(sx, y + 68, (slotW - 14) * saturate(fill), 6, hot ? float4(1, 0.35, 0.25, 1) : fill >= 1 ? look.ready : look.filling)
            } else if game.royale?.downpour == nil {
                ui.text("BUY AT A STATION", sx, y + 66, size: 9, color: float4(1, 1, 1, 0.3))
            }
        }
        if m.isSylvara {
            // Flight's fuel (red while too little to lift off), the rifle (charging, reloading, ready), the scope.
            let low = !m.aloft && m.fuel < Mech.takeoffFuel
            slot(0, .boost, inputName(.jump), m.aloft ? (m.fuel < 0.2 ? "FLY  -  LOW" : "FLYING") : "FLY", m.fuel, low || (m.aloft && m.fuel < 0.2))
            let rifle = m.chargeT > 0 ? "CHARGING" : m.rocketCool > 0 ? "RELOADING" : "SNIPER"
            let fill = m.chargeT > 0 ? m.chargeT / m.chargeTime : 1 - m.rocketCool / Mech.sniperReload
            slot(1, .cannon, inputName(.fire), rifle, fill, false)
            // Its special rounds (`SylvaraRounds.swift`): MK-Ultra (on the ground), mend and surge.
            drawRoundSlot(ui, m, x: x + 14 + 2 * slotW, y: y, w: slotW - 14, key: look.label)
            let scoped = game.player?.scoped == true
            ui.text("\(inputName(.scope))  \(scoped ? "ZOOM 4x" : "ZOOM")", x + 14 + 3 * slotW, y + 50, size: 13, color: look.label)
            drawSylvaraTrim(ui, look, x: x, y: y, w: 600, zoom: x + 14 + 3 * slotW, slotW: slotW - 14, scoped: scoped)
            if m.aloft {
                // In the air: the rolls (on a controller, the bumpers), hovering, and down.
                let left = inputName(usingController() ? .grenade : .swap)
                let right = inputName(usingController() ? .ping : .use)
                let jump = inputName(.jump)
                let hover = "\(m.hover ? "HOVERING    " : "")\(jump) HOLD TO CLIMB    \(jump) TWICE STOP FLYING"
                ui.text("\(left) / \(right) ROLL    \(hover)    \(inputName(.crouch)) DIVE",
                        W * 0.5, y - 20, size: 13, color: look.hint, align: .center)
            } else {
                ui.text("\(inputName(.jump)) LIFT OFF, HOLD TO CLIMB    \(inputName(.crouch)) DIVE    \(inputName(.sprint)) RUN\(climbOut)\(game.royale?.killstreak != nil ? "" : " (ON THE GROUND)")",
                        W * 0.5, y - 20, size: 13, color: look.hint, align: .center)
            }
            drawSylvaraCharge(ui, m)
            if m.embarkT < 1 {
                ui.text(m.leaving ? "CLIMBING OUT" : "CLIMBING IN", W * 0.5, H * 0.6, size: 20, color: float4(1, 0.85, 0.35, 1), align: .center)
            }
            return
        }
        if m.isPhasm {
            // PHASM (`MechPhasm.swift`): the blink (on a wall while it comes back, the kick off it), the revolver's rounds
            // or its reload (and which load: the pistol or the shotgun, the swap key the other), the cluster grenades and the next one coming, and the cloak.
            let st = m.phasm
            let jump = st.blinkCool > 0 && m.clinging ? "WALL KICK" : "BLINK"
            slot(0, .boost, inputName(.jump), jump, 1 - st.blinkCool / m.blinkRest, false)
            let reloading = st.reloadT > 0
            // The rounds in it, of all it holds; the bar a piece for each, the one going in filling.
            let rounds = m.pistolRounds
            let going = reloading ? 0.999 * saturate(1 - st.reloadT / m.pistolRoundTime) : 0
            drawPhasmRevolver(ui, m, look, x: x + 14 + slotW, y: y, w: slotW - 14, rounds: rounds, fill: (Float(st.ammo) + going) / Float(rounds))
            slot(2, .cluster, inputName(.grenade), m.has(.cluster) ? "CLUSTER  \(st.clusters)" : "CLUSTER",
                 st.clusters >= m.clusterCarry ? 1 : st.clusterT / m.clusterEvery, st.grenadeOut)
            if st.grenadeOut {
                ui.text(st.grenadeAim ? "LET GO TO THROW    \(inputName(.scope)) CANCEL"
                            : "CLUSTER IN HAND    HOLD \(inputName(.fire)) TO AIM, LET GO TO THROW    \(inputName(.grenade)) PUT AWAY",
                        W * 0.5, y - 68, size: 15, color: float4(1, 0.75, 0.35, 1), align: .center)
            }
            let cloaks = m.has(.cloak)
            if cloaks {
                let cloak = st.cloak >= 1 ? "CLOAKED" : st.cloak > 0 ? "CLOAKING" : st.cloakWait > 0 ? "SEEN" : "CLOAK"
                let sx = x + 14 + 3 * slotW
                // (Cloaked, lit white-blue, as its cloak's lamp in the cab.)
                ui.text(cloak, sx, y + 50, size: 13, color: st.cloak > 0 ? float4(0.85, 0.97, 1, 1) : look.label)
                ui.rect(sx, y + 68, slotW - 14, 6, float4(1, 1, 1, 0.15))
                let still = st.cloak > 0 ? st.cloak : st.cloakWait > 0 ? 0 : saturate(st.stillT / m.cloakStill)
                ui.rect(sx, y + 68, (slotW - 14) * still, 6, st.cloak > 0 ? float4(0.85, 0.97, 1, 1) : look.filling)
            } else {
                slot(3, .cloak, "", "CLOAK", 0, false)
            }
            // Cloaked, its next shot is a sneak attack.
            if m.cloaked && st.stillT >= m.cloakStill {
                ui.text("SNEAK ATTACK: FIRST SHOT x\(Int(m.sneakTimes))", W * 0.5, y - 44, size: 15, color: float4(0.85, 0.97, 1, 0.95), align: .center)
            }
            let scoped = game.player?.scoped == true
            ui.text("\(inputName(.crouch)) CRAWL / CLIMB    \(inputName(.sprint)) + \(inputName(.crouch)) SLIDE    \(inputName(.reload)) \(cockpitReload("RELOAD"))    "
                    + "\(inputName(.scope)) \(scoped ? "AIMED: TIGHTER" : "AIM DOWN SIGHTS")\(cloaks ? "    HOLD STILL TO CLOAK, CRAWL TO STAY HIDDEN" : "")\(climbOut)",
                    W * 0.5, y - 20, size: 13, color: look.hint, align: .center)
            drawPhasmReticle(ui, m, look)
            if m.embarkT < 1 {
                ui.text(m.leaving ? "CLIMBING OUT" : "CLIMBING IN", W * 0.5, H * 0.6, size: 20, color: float4(1, 0.85, 0.35, 1), align: .center)
            }
            return
        }
        if m.isRaijin {
            // RAIJIN (`MechRaijin.swift`, `HUDRaijin.swift`): the combo, the heal, the core, the void.
            drawRaijinSlots(ui, m, x: x, y: y, slotW: slotW, swordKey: swordKey, climbOut: climbOut)
            if m.embarkT < 1 {
                ui.text(m.leaving ? "CLIMBING OUT" : "CLIMBING IN", W * 0.5, H * 0.6, size: 20, color: float4(1, 0.85, 0.35, 1), align: .center)
            }
            return
        }
        if m.isSeeker {
            // THE SEEKER (`MechSeeker.swift`): its claw (pick up a piece of debris in reach, or throw the one it holds),
            // its fist (or the debris swung), the shove, the grasp. No debris in reach: the claw says so, and to punch
            // something for some.
            let st = m.seeker
            let lumps = game.lumpsInReach(m)
            let heap = lumps == 0 && st.rock == 0 && st.tearT <= 0 && game.rubbleInReach(m) != nil
            let claw = st.tearT > 0 ? "PICKING UP..." : st.throwT > 0 ? "THROWING" : st.rock != 0 ? "THROW DEBRIS"
                : lumps > 0 ? "PICK UP DEBRIS  \(lumps)" : heap ? "PICK UP RUBBLE" : "NO DEBRIS"
            slot(0, .cannon, inputName(.fire), claw, st.tearT > 0 ? st.tearT / Mech.tearTime : st.rock != 0 || lumps > 0 || heap ? 1 : 0, false)
            if st.rock == 0 && st.tearT <= 0 && lumps == 0 && !heap {
                ui.text("NO DEBRIS IN REACH - PUNCH OR SHOVE A BUILDING FOR SOME", W * 0.5, y - 40, size: 13,
                        color: look.hull * float4(1, 1, 1, 0.85), align: .center)
            }
            let fist = st.rock != 0 ? "SWING  \(st.swings)" : "FIST"
            let hitting = st.punchT > 0 || st.swingT > 0
            slot(1, .sword, swordKey, fist, hitting ? 0 : 1 - st.punchCool / Mech.punchRest, false)
            let shove = st.shoveCool > 0 ? String(format: "SHOVE  %.0f", st.shoveCool.rounded(.up)) : "SHOVE"
            ui.text("\(inputName(.scope))  \(shove)", x + 14 + 2 * slotW, y + 50, size: 13, color: look.label)
            ui.rect(x + 14 + 2 * slotW, y + 68, slotW - 14, 6, float4(1, 1, 1, 0.15))
            let shoved = st.shoveT > 0 ? 0 : 1 - st.shoveCool / Mech.shoveCooldown
            ui.rect(x + 14 + 2 * slotW, y + 68, (slotW - 14) * shoved, 6, shoved >= 1 ? look.ready : look.filling)
            let held = st.held.count + st.heldMechs.count
            let grasp = st.graspT > 0 ? String(format: "HOLDING %d  %.0f", held, st.graspT.rounded(.up))
                : st.graspCool > 0 ? String(format: "GRASP  -  %.0f", st.graspCool.rounded(.up)) : "GRASP"
            slot(3, .grasp, inputName(.grenade), grasp, st.graspT > 0 ? st.graspT / m.graspLasts : 1 - st.graspCool / m.graspRest, false)
            let inTrail = game.soldiers.contains { v in v.alive && v.mechID == nil && m.pilot.flatMap(game.soldier).map { game.isEnemy(v, $0) } == true && game.inTrail(m, v.pos) }
            ui.text("\(inputName(.sprint)) RUN    YOUR TRAIL POISONS ENEMIES ON FOOT\(inTrail ? " (SOMEONE'S IN IT)" : "")\(climbOut)", W * 0.5, y - 20, size: 13,
                    color: look.hint, align: .center)
            if m.embarkT < 1 {
                ui.text(m.leaving ? "CLIMBING OUT" : "CLIMBING IN", W * 0.5, H * 0.6, size: 20, color: look.label, align: .center)
            }
            return
        }
        if m.isCleric {
            // The spear (in hand and ready, out to be called back, coming back, or waiting), the shield, the bubble.
            let spear: String, spearFill: Float
            switch m.spear.phase {
            case .hand where m.spearCool > 0: spear = String(format: "SPEAR  %.0f", m.spearCool.rounded(.up)); spearFill = 1 - m.spearCool / m.spearRest
            case .hand: spear = "THROW SPEAR"; spearFill = 1
            case .out, .stuck: spear = "RECALL SPEAR"; spearFill = 1 - m.spear.t / Mech.spearAutoBack
            case .back: spear = "RETURNING"; spearFill = 0
            }
            slot(0, .cannon, inputName(.fire), spear, spearFill, false)
            let moves = m.comboMoves
            let combo = moves > 1 ? (m.jabT > 0 ? "COMBO  \(m.jabStep + 1)/\(moves)" : "COMBO x\(moves)") : "JAB"
            slot(1, .sword, swordKey, combo, m.jabT > 0 ? Float(m.jabStep + 1) / Float(moves) : 1 - m.jabCool / Mech.jabRest, false)
            let shield = !m.shieldWhole ? "SHIELD  -  BUBBLE" : m.guardUp ? "SHIELD UP" : "SHIELD (HOLD)"
            ui.text("\(inputName(.scope))  \(shield)", x + 14 + 2 * slotW, y + 50, size: 13, color: m.shieldWhole ? look.label : float4(1, 1, 1, 0.35))
            ui.rect(x + 14 + 2 * slotW, y + 68, slotW - 14, 6, float4(1, 1, 1, 0.15))
            ui.rect(x + 14 + 2 * slotW, y + 68, (slotW - 14) * m.guardEase, 6,
                    float4(look.ready.x, look.ready.y, look.ready.z, 0.5 + 0.5 * m.guardEase))
            // Up: what it can still take of what's fired into it (the bar; red near breaking) and its seconds left.
            let hp = m.bubbleHP >= 1000 ? String(format: "%.1fK", (m.bubbleHP / 100).rounded(.up) / 10) : String(format: "%.0f", m.bubbleHP.rounded(.up))
            let bubble = m.bubbleT > 0 ? String(format: "BUBBLE %@  %.0f", hp, m.bubbleT.rounded(.up))
                : m.bubbleCool > 0 ? String(format: "BUBBLE  -  %.0f", m.bubbleCool.rounded(.up)) : "BUBBLE"
            slot(3, .bubble, inputName(.grenade), bubble, m.bubbleT > 0 ? m.bubbleHP / m.bubbleHold : 1 - m.bubbleCool / m.bubbleRest,
                 m.bubbleT > 0 && m.bubbleHP < m.bubbleHold * 0.25)
            ui.text("\(inputName(.fire)) AGAIN TO CALL THE SPEAR BACK    \(inputName(.sprint)) RUN\(climbOut)", W * 0.5, y - 20, size: 13,
                    color: look.hint, align: .center)
            if m.embarkT < 1 {
                ui.text(m.leaving ? "CLIMBING OUT" : "CLIMBING IN", W * 0.5, H * 0.6, size: 20, color: float4(1, 0.85, 0.35, 1), align: .center)
            }
            return
        }
        slot(0, .boost, inputName(.jump), "DASH", m.dashes / Swift.max(m.dashCharges, 1), false)
        if m.isAnvil {
            // The plasma cannons' bar is how cool they are; venting, how far through it.
            let venting = m.venting > 0
            slot(1, .cannon, inputName(.fire), venting ? "VENTING" : "PLASMA", venting ? 1 - m.venting / Mech.ventTime : 1 - m.heat, venting || m.heat > 0.8)
            slot(2, .rockets, inputName(.grenade), "ROCKETS", 1 - m.rocketCool / m.rocketLoadTime, false)
            slot(3, .sword, swordKey, "SMASH", m.swingT > 0 ? 0 : 1 - m.swingCool / Mech.smashRest, false)
            ui.text("\(inputName(.sprint)) RUN    \(inputName(.reload)) \(cockpitReload("VENT"))\(climbOut)    WALK ON PEOPLE TO CRUSH THEM", W * 0.5, y - 20, size: 13,
                    color: look.hint, align: .center)
            drawAnvilGauges(ui, m, look)
        } else {
            slot(1, .cannon, inputName(.fire), "CANNON", m.overheated ? m.heat : 1 - m.heat, m.overheated)
            slot(2, .rockets, inputName(.grenade), "ROCKETS", 1 - m.rocketCool / m.rocketLoadTime, false)
            slot(3, .sword, swordKey, "SWORD", m.swingT > 0 ? 0 : 1 - m.swingCool / Mech.swingCooldown, false)
            ui.text("\(inputName(.sprint)) RUN\(climbOut)    WALK ON PEOPLE TO CRUSH THEM", W * 0.5, y - 20, size: 13, color: look.hint, align: .center)
        }
        if m.embarkT < 1 {
            ui.text(m.leaving ? "CLIMBING OUT" : "CLIMBING IN", W * 0.5, H * 0.6, size: 20, color: float4(1, 0.85, 0.35, 1), align: .center)
        }
    }

    /// PHASM's reticle from the hip is the revolver's cylinder and nothing else: a chamber for each of its rounds (six,
    /// then seven and eight as the gun gets bigger),
    /// in a ring round the middle of the screen, and the middle of the ring is where the shot goes. (Whenever it can
    /// fire, the middle of the view is exactly where it aims.) Its pellets spread `Mech.pelletSpread` round that from
    /// the hip, and the chambers sit just outside where they can land. The next round is at the top; a shot turns the cylinder
    /// on one as the gun's own does (`PresenterPhasm.swift`), and its chamber goes dark. Reloading, the chambers fill
    /// again one by one, the next one growing as it goes in, and the bright ones are there to be fired meanwhile; empty, it says how to reload. Down the sights it goes: the revolver's own sights are the aim
    /// there, and the panel's count says what is left.
    func drawPhasmReticle(_ ui: UIBatch, _ m: Mech, _ look: MechHUDStyle = .phasm) {
        let st = m.phasm
        let show = 1 - smoothstep(0.25, 0.75, saturate(st.ads))
        guard show > 0.01 else { return }
        func faded(_ c: float4) -> float4 { float4(c.x, c.y, c.z, c.w * show) }
        let c = float2(ui.size.x * 0.5, ui.size.y * 0.5)
        let r = HUD.phasmChamber
        let R = HUD.phasmRing(fovY: comms.camera?.fovY ?? 74 * .pi / 180, height: ui.size.y)
        let reloading = st.reloadT > 0
        let rounds = m.pistolRounds
        // Drawn as its cab's screens draw: each chamber ringed in its blue on blue-black, the rounds in it brass.
        let brass = float4(1, 0.85, 0.5, 0.95)
        let ink = look.ready
        let spin = Swift.min(st.kick, 1)
        for k in 0..<rounds {
            let ang = (Float(k) + spin) / Float(rounds) * 2 * .pi - .pi / 2
            let q = c + float2(cos(ang), sin(ang)) * R
            ui.disc(q, r + 2.2, faded(float4(ink.x, ink.y, ink.z, 0.75)), segments: 18)
            ui.disc(q, r + 1.0, faded(float4(look.panel.x, look.panel.y, look.panel.z, 0.85)), segments: 18)
            if k < st.ammo {
                ui.disc(q, r, faded(brass), segments: 16)
                ui.disc(q, r * 0.38, faded(float4(0.55, 0.4, 0.2, brass.w)), segments: 10)
            } else {
                // A spent chamber: dark, a dim ring of its blue.
                ui.disc(q, r, faded(float4(ink.x, ink.y, ink.z, 0.3)), segments: 16)
                ui.disc(q, r - 1.3, faded(float4(look.panel.x, look.panel.y, look.panel.z, 0.85)), segments: 16)
                // The round going in.
                if reloading && k == st.ammo {
                    ui.disc(q, (r - 1.3) * saturate(1 - st.reloadT / m.pistolRoundTime), faded(float4(1, 0.85, 0.5, 0.6)), segments: 16)
                }
            }
        }
        if reloading {
            ui.text(st.ammo == 0 ? "RELOADING" : "\(st.ammo) READY", c.x, c.y + R + 12, size: 12, color: faded(look.label), align: .center)
        } else if st.ammo == 0 {
            ui.text("\(inputName(.reload))  \(cockpitReload("RELOAD"))", c.x, c.y + R + 12, size: 13,
                    color: faded(float4(1, 0.45, 0.3, 0.7 + 0.3 * sin(pulse * 8))), align: .center)
        }
    }

    /// How big each chamber of PHASM's reticle is, in the HUD's pixels.
    static let phasmChamber: Float = 4.6

    /// How far out from the middle of PHASM's reticle its chambers sit, in the HUD's pixels, for a view `fovY` high
    /// drawn `height` pixels high: the edge of the spread of its pellets from the hip (`phasmShotDir`) just inside them.
    static func phasmRing(fovY: Float, height: Float) -> Float {
        let perRadian = height * 0.5 / tan(fovY * 0.5)
        return Swift.max(13, Mech.pelletSpread * perRadian + phasmChamber)
    }

    /// Under the crosshair, in a SYLVARA: the rifle's charge filling, and the time to the shot; and red brackets round
    /// the crosshair when a shot now would catch someone.
    private func drawSylvaraCharge(_ ui: UIBatch, _ m: Mech) {
        let cx = ui.size.x * 0.5, cy = ui.size.y * 0.5
        let hit = game.sylvaraWouldHit(m)
        if !hit.soldiers.isEmpty || !hit.mechs.isEmpty {
            let red = float4(1, 0.25, 0.2, 0.75 + 0.25 * sin(pulse * 10))
            for (sx, sy) in [(Float(-1), Float(-1)), (1, -1), (1, 1), (-1, 1)] {
                let x = cx + sx * 22, y = cy + sy * 22
                ui.rect(sx < 0 ? x : x - 8, y - 1, 8, 2, red)
                ui.rect(x - 1, sy < 0 ? y : y - 8, 2, 8, red)
            }
            ui.text("HIT", cx, cy - 40, size: 13, color: red, align: .center)
        }
        guard m.chargeT > 0 else {
            if m.rocketCool > 0 {
                ui.rect(cx - 40, cy + 34, 80, 4, float4(1, 1, 1, 0.12))
                ui.rect(cx - 40, cy + 34, 80 * saturate(1 - m.rocketCool / Mech.sniperReload), 4, mechStyle(m).ready * float4(1, 1, 1, 0.7))
            }
            return
        }
        let t = saturate(m.chargeT / m.chargeTime)
        ui.rect(cx - 61, cy + 33, 122, 8, float4(0, 0, 0, 0.45))
        ui.rect(cx - 60, cy + 34, 120 * t, 6, float4(1, 0.3 + 0.5 * (1 - t), 0.25, 0.95))
        ui.text(String(format: "%.1f", Swift.max(0, m.chargeTime - m.chargeT)), cx, cy + 46, size: 14, color: float4(1, 0.5, 0.4, 0.9), align: .center)
    }

    /// Through SYLVARA's scope (the sights key, 4x): a round lens in a dark housing, scan lines over it, a fine reticle
    /// with its marks, and what the shot would do read out round it: the range to where it would land, the charge, and
    /// that it flies dead straight (no drop). When a shot now would catch someone, the reticle goes red, the blast's
    /// reach is drawn where it would land, and each one it would catch is bracketed with what it would do to them.
    private func drawSylvaraScope(_ ui: UIBatch, _ m: Mech) {
        let W = ui.size.x, H = ui.size.y
        let c = float2(W * 0.5, H * 0.5)
        let R = H * 0.44
        let hit = game.sylvaraWouldHit(m)
        // A mend or surge round loaded (`SylvaraRounds.swift`): what it would strike, in its colour, in place of the blast.
        let special = m.round == .mend || m.round == .surge
        let struck = special ? game.roundTrace(m, game.pose(of: m), m.round) : nil
        let on = struck.map { $0.mech != nil || $0.soldier != nil } ?? (!hit.soldiers.isEmpty || !hit.mechs.isEmpty)
        let beat = 0.75 + 0.25 * sin(pulse * 10)
        let cyan = float4(0.35, 0.9, 1, 0.9)
        let red = special ? m.round.color * float4(1, 1, 1, 0.95 * beat) : float4(1, 0.25, 0.2, 0.95 * beat)
        let ink = on ? red : cyan
        func at(_ r: Float, _ a: Float) -> float2 { c + float2(cos(a), sin(a)) * r }
        // The housing round the lens.
        let housing = float4(0.01, 0.02, 0.03, 1)
        ui.rect(0, 0, c.x - R, H, housing)
        ui.rect(c.x + R, 0, W - c.x - R, H, housing)
        let n = 96
        for i in 0..<n {
            let a0 = Float(i) / Float(n) * 2 * .pi, a1 = Float(i + 1) / Float(n) * 2 * .pi
            ui.quad(at(R, a0), at(R, a1), at(R * 1.7, a1), at(R * 1.7, a0), color: housing)
        }
        // Scan lines, and one brighter line sweeping down through the lens.
        var y = c.y - R
        while y < c.y + R {
            let dy = y - c.y
            let half = (R * R - dy * dy).squareRoot()
            ui.rect(c.x - half, y, half * 2, 1, float4(0.4, 0.9, 1, 0.03))
            y += 5
        }
        let sweepY = c.y - R + (pulse * 0.4).truncatingRemainder(dividingBy: 1) * 2 * R
        let sweepHalf = (R * R - (sweepY - c.y) * (sweepY - c.y)).squareRoot()
        ui.rect(c.x - sweepHalf, sweepY, sweepHalf * 2, 2, float4(0.4, 0.95, 1, 0.08))
        // The rim: two rings, and a tick every ten degrees, longer every thirty.
        for i in 0..<n {
            let a0 = Float(i) / Float(n) * 2 * .pi, a1 = Float(i + 1) / Float(n) * 2 * .pi
            ui.line(at(R - 1, a0), at(R - 1, a1), 2, ink * float4(1, 1, 1, 0.9))
            ui.line(at(R - 12, a0), at(R - 12, a1), 1, ink * float4(1, 1, 1, 0.35))
        }
        for d in stride(from: 0, to: 360, by: 10) {
            let a = Float(d) * .pi / 180
            ui.line(at(R - 12, a), at(R - 12 - (d % 30 == 0 ? 14 : 6), a), d % 30 == 0 ? 2 : 1, ink * float4(1, 1, 1, 0.6))
        }
        // The reticle: heavy posts from the rim, thin lines in to a gap, marks along them, and a diamond in the middle.
        let gap: Float = 16
        for (dx, dy) in [(Float(1), Float(0)), (-1, 0), (0, 1), (0, -1)] {
            let dir = float2(dx, dy)
            ui.line(c + dir * (R - 14), c + dir * (R * 0.55), 4, ink)
            ui.line(c + dir * (R * 0.55), c + dir * gap, 1, ink)
            for k in 1..<5 {
                let q = c + dir * (gap + Float(k) * (R * 0.55 - gap) / 5)
                let across = float2(-dy, dx) * (k % 2 == 0 ? 7 : 4)
                ui.line(q - across, q + across, 1, ink * float4(1, 1, 1, 0.7))
            }
        }
        let d: Float = on ? 9 * (0.9 + 0.2 * beat) : 6
        ui.line(c + float2(0, -d), c + float2(d, 0), 1.5, ink)
        ui.line(c + float2(d, 0), c + float2(0, d), 1.5, ink)
        ui.line(c + float2(0, d), c + float2(-d, 0), 1.5, ink)
        ui.line(c + float2(-d, 0), c + float2(0, -d), 1.5, ink)
        ui.disc(c, 1.5, ink)
        // What it would do, read out inside the rim.
        let muzzle = m.gunMuzzle(game.pose(of: m))
        let range = Int(length((struck?.point ?? hit.point) - muzzle).rounded())
        let left = c.x - R * 0.62, right = c.x + R * 0.62, top = c.y - R * 0.62, low = c.y + R * 0.55
        ui.text("SYLVARA  SV-01", left, top, size: 13, color: cyan)
        ui.text("ZOOM \(String(format: "%.1f", Mech.sylvaraZoom))x", left, top + 18, size: 13, color: cyan * float4(1, 1, 1, 0.7))
        ui.text("RNG  \(range) M", right, top, size: 15, color: ink, align: .right)
        ui.text("DAMAGE  \(Int((Mech.sniperFalloff(Float(range)) * 100).rounded()))%", right, top + 20, size: 12, color: cyan * float4(1, 1, 1, 0.7), align: .right)
        ui.text("BLAST  \(String(format: "%.1f", Mech.sniperBlast * 2)) M", right, top + 36, size: 12, color: cyan * float4(1, 1, 1, 0.7), align: .right)
        // The round in the chamber, and the key for the next.
        ui.text("ROUND  \(m.round.name)", right, top + 56, size: 14, color: m.round == .standard ? cyan : m.round.color, align: .right)
        ui.text("\(inputName(.grenade))  NEXT ROUND", right, top + 74, size: 11, color: cyan * float4(1, 1, 1, 0.6), align: .right)
        // Square on a weak spot with the standard round: half as much again.
        if m.round == .standard {
            let tr = game.sylvaraTrace(m, game.pose(of: m))
            if let o = tr.mech, game.sylvaraWeak(o, point: tr.point, dir: tr.dir, from: muzzle) {
                ui.text("WEAK SPOT  x\(String(format: "%.1f", Mech.sniperWeak))", c.x, c.y + 62, size: 15,
                        color: float4(1, 0.6, 0.2, 0.95 * beat), align: .center)
            }
        }
        if m.chargeT > 0 {
            let t = saturate(m.chargeT / m.chargeTime)
            ui.text("CHARGING  \(String(format: "%.1f", Swift.max(0, m.chargeTime - m.chargeT)))", left, low, size: 14, color: red)
            ui.rect(left, low + 20, 140, 5, float4(1, 1, 1, 0.12))
            ui.rect(left, low + 20, 140 * t, 5, red)
        } else if m.rocketCool > 0 {
            ui.text("RELOADING", left, low, size: 14, color: cyan * float4(1, 1, 1, 0.6))
            ui.rect(left, low + 20, 140, 5, float4(1, 1, 1, 0.12))
            ui.rect(left, low + 20, 140 * saturate(1 - m.rocketCool / Mech.sniperReload), 5, cyan)
        } else {
            ui.text("READY  -  \(inputName(.fire)) CHARGE", left, low, size: 14, color: cyan)
        }
        if on {
            let what = special ? (struck?.mech != nil ? "MECH" : "TARGET")
                : hit.mechs.isEmpty ? (hit.soldiers.count > 1 ? "\(hit.soldiers.count) TARGETS" : "TARGET") : "MECH"
            ui.text(what, c.x, c.y + 40, size: 16, color: red, align: .center)
            ui.text("ON THE SHOT", right, low, size: 14, color: red, align: .right)
        }
        guard let view = commsView(ui) else { return }
        drawWeakSpots(ui, m, view: view)
        if let struck {
            // A mend or surge round: brackets round what it would strike, and what it would do.
            func box(_ a3: float3, _ b3: float3, _ label: String) {
                let a = view.project(a3), b = view.project(b3)
                guard a.front && b.front else { return }
                let h = Swift.max(abs(a.pos.y - b.pos.y), 18), w = h * 0.55
                let mid = (a.pos + b.pos) * 0.5, arm = Swift.min(w, h) * 0.3
                for (sx, sy) in [(Float(-1), Float(-1)), (1, -1), (1, 1), (-1, 1)] {
                    let x = mid.x + sx * w * 0.5, y = mid.y + sy * h * 0.5
                    ui.rect(sx < 0 ? x : x - arm, y - 1, arm, 2, red)
                    ui.rect(x - 1, sy < 0 ? y : y - arm, 2, arm, red)
                }
                ui.text(label, mid.x, mid.y - h * 0.5 - 16, size: 11, color: red, align: .center)
            }
            if let o = struck.mech {
                let label = m.round == .mend ? "+\(Int(Mech.mendHeal))" : "-\(Int(o.maxHealth * Mech.surgeShare)) IN \(Int(Mech.surgeTime)) S"
                box(o.shownPos, o.shownPos + float3(0, o.spec.height, 0), label)
            }
            if let s = struck.soldier { box(s.pos, s.headCenter + float3(0, 0.2, 0), m.round == .mend ? "HEAL" : "SURGE") }
            return
        }
        // Where it would land: the blast's reach on the ground there, and brackets round each one it would catch.
        var ring: [float2] = []
        for i in 0...32 {
            let a = Float(i) / 32 * 2 * .pi
            let q = view.project(hit.point + float3(cos(a), 0, sin(a)) * Mech.sniperBlast + float3(0, 0.1, 0))
            if q.front { ring.append(q.pos) }
        }
        if ring.count > 30 {
            for i in 0..<(ring.count - 1) { ui.line(ring[i], ring[i + 1], 1.5, ink * float4(1, 1, 1, on ? 0.9 : 0.4)) }
        }
        func bracket(_ lowPoint: float3, _ highPoint: float3, _ label: String) {
            let a = view.project(lowPoint), b = view.project(highPoint)
            guard a.front && b.front else { return }
            let h = Swift.max(abs(a.pos.y - b.pos.y), 18)
            let w = h * 0.55
            let mid = float2((a.pos.x + b.pos.x) * 0.5, (a.pos.y + b.pos.y) * 0.5)
            let arm = Swift.min(w, h) * 0.3
            for (sx, sy) in [(Float(-1), Float(-1)), (1, -1), (1, 1), (-1, 1)] {
                let x = mid.x + sx * w * 0.5, y = mid.y + sy * h * 0.5
                ui.rect(sx < 0 ? x : x - arm, y - 1, arm, 2, red)
                ui.rect(x - 1, sy < 0 ? y : y - arm, 2, arm, red)
            }
            ui.text(label, mid.x, mid.y - h * 0.5 - 16, size: 11, color: red, align: .center)
        }
        for s in hit.soldiers { bracket(s.pos, s.headCenter + float3(0, 0.2, 0), "KILL") }
        let square = game.sylvaraTrace(m, game.pose(of: m))
        for o in hit.mechs {
            let weak = square.mech === o && game.sylvaraWeak(o, point: square.point, dir: square.dir, from: muzzle)
            let dmg = Mech.sniperVsMech * m.power(.cannon) * Mech.sniperFalloff(Float(range)) * (weak ? Mech.sniperWeak : 1)
            bracket(o.shownPos, o.shownPos + float3(0, o.spec.height, 0), "-\(Int(dmg))")
        }
    }

    // MARK: a mech under fire

    /// Each frame: the hits on the pilot's mech, from its armour dropping (the same on a host and a client), each kept a
    /// few seconds by where it came from (hits from much the same way are one mark, renewed); a blow on the hull heard
    /// in the cockpit, as hard as it struck; the lock tone while a rocket locks on, faster as it closes, steady once
    /// locked; and a short tone now and then while an enemy SYLVARA's laser is on it.
    private func watchMechHits(_ p: Soldier, dt: Float) {
        for i in mechHits.indices { mechHits[i].age += dt }
        mechHits.removeAll { $0.age > HUD.mechHitLife }
        mechHitToneT -= dt
        lockToneT -= dt
        targetedToneT -= dt
        guard p.alive, let m = game.mech(piloting: p) else {
            mechHitWatch = nil
            return
        }
        defer { mechHitWatch = (m.id, m.health) }
        if let w = mechHitWatch, w.id == m.id, m.health < w.health - 0.5 {
            let from = p.lastHitFrom ?? m.pos + viewForward(yaw: p.yaw, pitch: 0) * 40
            func bearing(_ q: float3) -> Float { atan2(-(q.x - m.pos.x), -(q.z - m.pos.z)) }
            if let k = mechHits.firstIndex(where: { abs(wrapAngle(bearing($0.from) - bearing(from))) < 0.3 }) {
                mechHits[k] = (from, 0)
            } else {
                mechHits.append((from, 0))
                if mechHits.count > 6 { mechHits.removeFirst() }
            }
            // A heavy blow is heard even straight after a lighter one.
            let damage = w.health - m.health
            if mechHitToneT <= 0 || damage >= 300 {
                game.onSound?(.mechHit(damage: damage, low: m.health < m.maxHealth * 0.35))
                mechHitToneT = 0.22
            }
        }
        if sylvaraLaser(on: m) != nil {
            if targetedToneT <= 0 {
                game.onSound?(.mechTargeted)
                targetedToneT = 0.9
            }
        } else {
            targetedToneT = 0
        }
        if let lock = rocketLock(on: m), lockToneT <= 0 {
            game.onSound?(.lockTone(locked: lock.locked))
            lockToneT = lock.locked ? 0.13 : 0.5 - 0.32 * lock.progress
        }
    }

    /// How long a hit's mark stays, fading.
    static let mechHitLife: Float = 2.6

    /// The surest rocket lock on a mech, from someone set against its pilot: how far along (0 to 1), whether locked,
    /// and where it comes from. Worked out where the shooter is simulated: offline and on the host.
    func rocketLock(on m: Mech) -> (progress: Float, locked: Bool, from: float3)? {
        guard let pilot = m.pilot.flatMap({ game.soldier($0) }) else { return nil }
        var best: (progress: Float, locked: Bool, from: float3)?
        for s in game.soldiers where s.alive && s.lockMech == m.id && s.lockT > 0 && game.isEnemy(s, pilot) {
            let f = saturate(s.lockT / Launchers.lockTime)
            if best == nil || f > best!.progress { best = (f, f >= 1, s.pos) }
        }
        return best
    }

    /// An enemy SYLVARA's laser on a mech, where its shot would hit it: its charge (0 to 1) and where it is.
    func sylvaraLaser(on m: Mech) -> (charge: Float, from: float3)? {
        guard let pilot = m.pilot.flatMap({ game.soldier($0) }) else { return nil }
        for o in game.mechs where o.isSylvara && o !== m && o.chargeT > 0 {
            guard let shooter = o.pilot.flatMap({ game.soldier($0) }), game.isEnemy(shooter, pilot), let end = o.laserEnd,
                  game.blastDistance(m, end) < Mech.sniperBlast + 1 else { continue }
            return (saturate(o.chargeT / o.chargeTime), o.pos)
        }
        return nil
    }

    /// Marks for what is coming at the pilot's mech, round a circle (the scope's rim, or round the crosshair), each
    /// toward where it comes from: red for each hit, brightest when new; a pulsing red one for a SYLVARA's laser on it,
    /// amber for a rocket locking on (red once locked). The whole circle flashes as a hit lands.
    private func drawMechHits(_ ui: UIBatch, _ m: Mech, centre c: float2, radius R: Float, cameraYaw: Float) {
        func at(_ r: Float, _ a: Float) -> float2 { c + float2(cos(a), sin(a)) * r }
        func screenAngle(_ from: float3) -> Float {
            let to = from - m.pos
            return -wrapAngle(atan2(-to.x, -to.z) - cameraYaw) - .pi / 2
        }
        func mark(_ ang: Float, _ col: float4, span: Float = 0.22) {
            let n = 12
            for j in 0..<n {
                let a0 = ang - span + 2 * span * Float(j) / Float(n), a1 = ang - span + 2 * span * Float(j + 1) / Float(n)
                ui.quad(at(R - 3, a0), at(R - 3, a1), at(R - 15, a1), at(R - 15, a0), color: col)
            }
            // A chevron inside it, pointing out toward where it comes from.
            let tip = at(R - 20, ang), dir = float2(cos(ang), sin(ang)), side = float2(-dir.y, dir.x)
            ui.quad(tip, tip - dir * 14 + side * 13, tip - dir * 9, tip - dir * 14 - side * 13, color: col)
        }
        if let newest = mechHits.map(\.age).min(), newest < 0.3 {
            let k = 1 - newest / 0.3
            let n = 96
            for i in 0..<n {
                let a0 = Float(i) / Float(n) * 2 * .pi, a1 = Float(i + 1) / Float(n) * 2 * .pi
                ui.quad(at(R, a0), at(R, a1), at(R - 26, a1), at(R - 26, a0), color: float4(1, 0.12, 0.06, 0.3 * k))
            }
        }
        for h in mechHits {
            let k = 1 - h.age / HUD.mechHitLife
            mark(screenAngle(h.from), float4(1, 0.18, 0.12, 0.95 * (h.age < 0.15 ? 1 : 0.35 + 0.65 * k * k)))
        }
        let blink = 0.55 + 0.45 * sin(pulse * 12)
        if let laser = sylvaraLaser(on: m) {
            mark(screenAngle(laser.from), float4(1, 0.15, 0.1, blink), span: 0.12 + 0.2 * laser.charge)
        }
        if let lock = rocketLock(on: m) {
            mark(screenAngle(lock.from), lock.locked ? float4(1, 0.2, 0.15, blink) : float4(1, 0.75, 0.25, 0.5 + 0.5 * lock.progress), span: 0.14)
        }
    }

    /// The pilot's warnings, one under another: a SYLVARA's laser on them, a rocket locking on, and a hit just taken
    /// with the armour left.
    private func drawMechAlerts(_ ui: UIBatch, _ m: Mech, y: Float) {
        let cx = ui.size.x * 0.5
        let blink = 0.6 + 0.4 * sin(pulse * 14)
        var lines: [(String, float4)] = []
        if sylvaraLaser(on: m) != nil { lines.append(("TARGETED  -  MOVE!", float4(1, 0.3, 0.25, blink))) }
        if let lock = rocketLock(on: m) {
            lines.append(lock.locked ? ("ROCKET LOCKED ON", float4(1, 0.3, 0.25, blink)) : ("ROCKET LOCKING", float4(1, 0.78, 0.3, 0.9)))
        }
        if let newest = mechHits.map(\.age).min(), newest < 1.4 {
            lines.append(("HULL HIT  -  ARMOR \(Int(m.health.rounded(.up)))", float4(1, 0.4, 0.3, 1 - 0.5 * newest / 1.4)))
        }
        for (k, line) in lines.enumerated() {
            let w = ui.measure(line.0, size: 20) + 40, top = y + Float(k) * 38
            ui.rect(cx - w * 0.5, top, w, 32, float4(0.3, 0, 0, 0.55 * line.1.w))
            ui.rect(cx - w * 0.5, top, w, 3, line.1)
            ui.text(line.0, cx, top + 6, size: 20, color: line.1, align: .center)
        }
    }

    /// A mech its pilot has pushed a while without it getting anywhere (`MechStuck.swift`): how to break it free, and
    /// the hold filling under it.
    private func drawStuckPrompt(_ ui: UIBatch, _ m: Mech, y: Float) {
        guard m.stuckT >= Mech.stuckShow else { return }
        let cx = ui.size.x * 0.5
        let text = "STUCK?  HOLD \(inputName(.crouch))  TO BREAK FREE"
        let col = float4(1, 0.78, 0.3, 0.95)
        let w = ui.measure(text, size: 20) + 48
        ui.rect(cx - w * 0.5, y, w, 42, float4(0.12, 0.08, 0, 0.6))
        ui.rect(cx - w * 0.5, y, w, 3, col)
        ui.text(text, cx, y + 7, size: 20, color: col, align: .center)
        ui.rect(cx - w * 0.5 + 14, y + 33, w - 28, 4, float4(1, 1, 1, 0.15))
        ui.rect(cx - w * 0.5 + 14, y + 33, (w - 28) * saturate(m.freeT / Mech.freeTime), 4, col)
    }

    /// Through SYLVARA's scope: the armour left, low in the lens, flashing as a hit lands.
    private func drawScopeArmor(_ ui: UIBatch, _ m: Mech, centre c: float2, radius R: Float) {
        let frac = saturate(m.health / m.maxHealth)
        let w: Float = 200, x = c.x - w * 0.5, y = c.y + R * 0.8
        let hit = (mechHits.map(\.age).min() ?? 9) < 0.2
        let col: float4 = hit ? float4(1, 1, 1, 1) : frac > 0.35 ? float4(1, 0.78, 0.3, 0.9) : float4(1, 0.35, 0.25, 0.75 + 0.25 * sin(pulse * 8))
        let shield = m.overshield > 0 ? "  +\(Int(m.overshield.rounded(.up)))" : ""
        ui.text("ARMOR  \(Int(Swift.min(m.health, m.maxHealth).rounded(.up)))\(shield)", c.x, y - 22, size: 15, color: col, align: .center)
        ui.rect(x, y, w, 6, float4(1, 1, 1, 0.15))
        ui.rect(x, y, w * frac, 6, col)
        drawOvershield(ui, m, x: x, y: y, w: w, h: 6)
    }

    /// On foot, with a SYLVARA's laser on you (where its shot will land is in reach of you): move!
    private func drawSylvaraWarning(_ ui: UIBatch, _ p: Soldier) {
        guard p.mechID == nil else { return }
        for m in game.mechs where m.isSylvara && m.chargeT > 0 {
            // Its pilot's enemies (as the laser and the shot go: `sylvaraTrace`).
            guard let pilot = m.pilot.flatMap({ game.soldier($0) }), game.isEnemy(p, pilot), let end = m.laserEnd, length(end - (p.pos + float3(0, 0.9, 0))) < Mech.sniperBlast + 2.5 else { continue }
            let t = saturate(m.chargeT / m.chargeTime)
            let blink = 0.6 + 0.4 * sin(pulse * (8 + 20 * t))
            // Under "OUTSIDE THE RING" when that is said too.
            let ring = game.royale.map { $0.outside(p.pos) && !p.kit.aboard } ?? false
            let cx = ui.size.x * 0.5, y = ui.size.y * 0.3 + (ring ? 40 : 0)
            let text = "TARGETED  -  MOVE!"
            let w = ui.measure(text, size: 26) + 48
            ui.rect(cx - w * 0.5, y, w, 44, float4(0.35, 0, 0, 0.55 * blink))
            ui.rect(cx - w * 0.5, y, w, 3, float4(1, 0.2, 0.15, blink))
            ui.text(text, cx, y + 8, size: 26, color: float4(1, 0.35, 0.3, blink), align: .center)
            return
        }
    }

    /// Beside the crosshair, in an ANVIL: the plasma cannons' heat on the left, filling from blue through orange to red,
    /// and the shoulder rockets on the right, a pip a rocket, with the reload under them. In its panel's style (`look`):
    /// cool plasma in its emitters' blue, the rockets in its amber.
    private func drawAnvilGauges(_ ui: UIBatch, _ m: Mech, _ look: MechHUDStyle) {
        let cx = ui.size.x * 0.5, cy = ui.size.y * 0.5
        let barH: Float = 86, barW: Float = 7
        if m.has(.cannon) {
            let x = cx - 74, top = cy - barH * 0.5
            let heat = saturate(m.heat)
            let venting = m.venting > 0
            let warm: float4 = heat < 0.55 ? float4(look.ready.x, look.ready.y, look.ready.z, 0.9) : heat < 0.8 ? float4(look.hull.x, look.hull.y, look.hull.z, 0.95)
                : float4(1, 0.32, 0.25, 1)
            ui.rect(x - 1, top - 1, barW + 2, barH + 2, float4(0, 0, 0, 0.45))
            ui.rect(x, top, barW, barH, float4(1, 1, 1, 0.12))
            ui.rect(x, top + barH * (1 - heat), barW, barH * heat, venting ? float4(1, 0.35, 0.25, 0.55 + 0.45 * sin(pulse * 10)) : warm)
            ui.text("HEAT", x + barW * 0.5, top + barH + 6, size: 11, color: float4(look.label.x, look.label.y, look.label.z, 0.6), align: .center)
            if venting {
                ui.text(m.overheated ? "OVERHEATED  -  VENTING" : "VENTING", cx, cy + 58, size: 16,
                        color: float4(1, 0.45, 0.3, 0.7 + 0.3 * sin(pulse * 10)), align: .center)
            } else if heat > 0.8 {
                ui.text("\(inputName(.reload))  \(cockpitReload("VENT"))", cx, cy + 58, size: 14, color: float4(1, 0.7, 0.35, 0.85), align: .center)
            }
        }
        if m.has(.rockets) {
            let x = cx + 66, pip: Float = 10, gap: Float = 4
            let loaded = m.rocketCool <= 0 ? m.salvoSize : m.salvoLeft
            let rows = (m.salvoSize + 1) / 2
            let top = cy - (Float(rows) * (pip + gap)) * 0.5
            for k in 0..<m.salvoSize {
                let px = x + Float(k % 2) * (pip + gap), py = top + Float(k / 2) * (pip + gap)
                ui.rect(px - 1, py - 1, pip + 2, pip + 2, float4(0, 0, 0, 0.45))
                ui.rect(px, py, pip, pip, k < loaded ? float4(look.name.x, look.name.y, look.name.z, 0.95) : float4(1, 1, 1, 0.12))
            }
            let below = top + Float(rows) * (pip + gap) + 2
            if m.rocketCool > 0 {
                let w = pip * 2 + gap
                ui.rect(x, below, w, 4, float4(1, 1, 1, 0.12))
                ui.rect(x, below, w * saturate(1 - m.rocketCool / Mech.anvilRocketReload), 4, float4(look.ready.x, look.ready.y, look.ready.z, 0.8))
            }
            ui.text("RKT", x + pip + gap * 0.5, below + 8, size: 11, color: float4(look.label.x, look.label.y, look.label.z, 0.6), align: .center)
        }
    }

    private func shieldColor(_ plate: Int) -> float4 {
        [float4(0.5, 0.5, 0.5, 1), float4(0.92, 0.92, 0.92, 1), float4(0.35, 0.65, 1, 1), float4(0.75, 0.4, 1, 1)][Swift.min(Swift.max(plate, 0), 3)]
    }

    /// A bar in segments of 25, with `cap` of it available (the rest shown hollow).
    private func bar(_ ui: UIBatch, _ x: Float, _ y: Float, _ w: Float, _ h: Float, _ frac: Float, _ color: float4, _ cap: Float) {
        ui.rect(x, y, w * saturate(cap), h, float4(1, 1, 1, 0.12))
        ui.rect(x, y, w * saturate(frac), h, color)
        for k in 1..<4 { ui.rect(x + w * Float(k) / 4 - 1, y, 2, h, float4(0, 0, 0, 0.5)) }
    }

    // MARK: guns and heals

    private func drawLootPrompt(_ ui: UIBatch, _ r: RoyaleState, _ p: Soldier) {
        guard let i = game.royaleUseTarget(p) else { return }
        let item = r.loot[i]
        // A death box to open, or a stack to swap for one carried (`HUDInventory.swift`).
        // Its icon, if it's made, on the left of the words.
        let pic: Float = ui.hasIcon(item.icon) ? (item.type == .gun ? 66 : 40) : 0
        if let (text, sub) = inventoryPrompt(item, p) {
            let y = ui.size.y * 0.58
            let w = Swift.max(ui.measure(text, size: 18), sub.map { ui.measure($0, size: 13) } ?? 0) + 30 + pic
            let h: Float = sub == nil ? 32 : 50
            let x0 = ui.size.x * 0.5 - w * 0.5, cx = x0 + pic + (w - pic) * 0.5
            ui.rect(x0, y, w, h, dim)
            ui.rect(x0, y, 4, h, item.type == .box ? float4(1, 0.8, 0.35, 1) : item.type.color)
            if pic > 0 { ui.icon(item.icon, x0 + 12, y + 4, pic - 8, h - 8, color: item.type.color) }
            ui.text(text, cx, y + 6, size: 18, align: .center)
            if let sub { ui.text(sub, cx, y + 30, size: 13, color: float4(1, 0.65, 0.5, 0.95), align: .center) }
            return
        }
        let name = item.type == .gun ? WeaponDef.def(item.gun).name + (item.mods.sight == .digitalScope ? " + DIGITAL SCOPE" : item.mods.sight.isScope ? " + SCOPE" : item.mods.isPlain ? "" : " +")
            : item.plateLevel > 0 ? item.type.name + (item.count >= 2 ? " \(Int(item.plateCharge))/\(item.plateLevel * 25)" : "")
            : item.type == .cash ? "$\(item.count)"
            : item.type.name + (item.count > 1 ? " x\(item.count)" : "")
        let y = ui.size.y * 0.58
        let text = "\(inputName(.use))  PICK UP  \(name.uppercased())"
        let w = ui.measure(text, size: 18) + 30 + pic
        let x0 = ui.size.x * 0.5 - w * 0.5
        ui.rect(x0, y, w, 32, dim)
        ui.rect(x0, y, 4, 32, item.type.color)
        if pic > 0 { ui.icon(item.icon, x0 + 12, y + 4, pic - 8, 24, color: item.type.color) }
        ui.text(text, x0 + pic + (w - pic) * 0.5, y + 6, size: 18, align: .center)
    }

    // MARK: results

    /// A squad on show: the title over them, and each one's name, kills and damage under where they stand.
    private func drawShowcase(_ ui: UIBatch, _ shown: RoyaleShowcase.Shown, xs: [Float]) {
        let W = ui.size.x, H = ui.size.y
        let gold = float4(1, 0.82, 0.35, 1)
        // Darken the top and bottom, like a stage.
        ui.rect(0, 0, W, 130, float4(0, 0, 0, 0.45))
        ui.rect(0, H - 190, W, 190, float4(0, 0, 0, 0.55))
        ui.text(shown.title, W * 0.5, 26, size: 54, color: shown.champions ? gold : float4(1, 1, 1, 1), align: .center)
        ui.text(shown.subtitle, W * 0.5, 88, size: 20, color: float4(1, 1, 1, 0.8), align: .center)
        let members = RoyaleShowcase.members(game, squad: shown.squad)
        for (i, s) in members.prefix(3).enumerated() where i < xs.count {
            let x = xs[i] * W, y = H - 170
            ui.text(s.name.uppercased(), x, y, size: 24, color: shown.champions ? gold : float4(1, 1, 1, 1), align: .center)
            ui.text("\(s.kills) KILLS", x, y + 36, size: 17, align: .center)
            ui.text("\(Int(s.matchDamage)) DAMAGE", x, y + 60, size: 15, color: float4(1, 1, 1, 0.7), align: .center)
            if let k = game.royale?.killstreak {
                // The mech standing over it.
                if let m = k.last[s.id] { ui.text(m.kind.spec.name, x, y + 84, size: 15, color: HUD.killstreakOrange, align: .center) }
            } else if !s.alive { ui.text("FELL", x, y + 84, size: 13, color: float4(1, 1, 1, 0.45), align: .center) }
        }
    }

    private func drawResults(_ ui: UIBatch, _ r: RoyaleState, _ p: Soldier) {
        let W = ui.size.x, H = ui.size.y
        let w: Float = 520, x = (W - w) * 0.5, y = H * 0.58
        ui.rect(x, y, w, 150, float4(0.03, 0.04, 0.05, 0.85))
        ui.text("PLACED #\(Swift.max(p.kit.placement, 1)) OF \(r.squadCount)", W * 0.5, y + 12, size: 26, color: float4(1, 0.85, 0.4, 1), align: .center)
        var ly = y + 52
        for s in game.soldiers where s.squad == p.squad {
            ui.text(s.name, x + 30, ly, size: 17)
            ui.text("\(s.kills) kills   \(Int(s.matchDamage)) damage", x + w - 30, ly, size: 17, color: float4(1, 1, 1, 0.75), align: .right)
            ly += 28
        }
    }
}

/// A death marked on the royale maps.
struct DeathMark {
    static let enemyLife: Float = 120
    var pos: float3
    var time: Float
    var mate: Bool
    var name: String
}

/// What the HUD keeps between frames for one enemy mech's armour bar: the armour the bar shows (it drains down to the
/// real figure, so a hit's size can be seen), whether the mech could be seen, and when that was looked at.
struct MechBar {
    var shown: Float
    var seen: Bool
    var checked: Float
}

// Enemy mechs' armour: a bar over each other squad's mech in sight and fairly near (`mechBarRange`), its kind over it ("EMPTY" with no one in it), red
// on dark, marked every thousand, with what it has just lost draining away in white. Smaller and fainter with
// distance, never through walls, and none over the mech being looked out of.
extension HUD {
    /// Bars only on mechs this near; they fade out over the last `mechBarFade` of it.
    static let mechBarRange: Float = 150
    static let mechBarFade: Float = 40

    /// The mechs that get a bar for this viewer: every other squad's that has landed, piloted or standing empty.
    func mechBarSubjects(for viewer: Soldier) -> [Mech] {
        // From a RAIJIN's void, nobody's there.
        if viewer.mechID.flatMap(game.mech)?.inVoid == true { return [] }
        return game.mechs.filter { $0.landed && $0.squad != viewer.squad && $0.health > 0 && !$0.cloaked && !$0.inRift }
    }

    func drawMechBars(_ ui: UIBatch, dt: Float) {
        guard let p = game.player, let v = commsView(ui) else { return }
        let subjects = mechBarSubjects(for: p)
        guard !subjects.isEmpty else {
            mechBars.removeAll()
            return
        }
        let now = comms.clock
        // Watching its pilot in first person, the camera is in it.
        let inside = !p.alive && spectate.mode == .firstPerson ? spectate.subject.flatMap { game.mech(piloting: $0) } : nil
        var kept: [Int: MechBar] = [:]
        for m in subjects where m !== inside {
            let top = m.shownTop(over: 1.0)
            let dist = length(top - v.eye)
            guard dist > 4, dist < HUD.mechBarRange else { continue }
            let (at, front) = v.project(top)
            guard front, at.x > -90, at.x < ui.size.x + 90, at.y > -40, at.y < ui.size.y + 40 else { continue }
            var bar = mechBars[m.id] ?? MechBar(shown: m.health, seen: false, checked: -1)
            // In sight: its body or its top, looked at again a few times a second.
            if now - bar.checked > 0.15 || now < bar.checked {
                bar.seen = game.world.lineOfSight(v.eye, m.shownPos + float3(0, m.spec.height * 0.55, 0))
                    || game.world.lineOfSight(v.eye, m.shownPos + float3(0, m.spec.height * 0.95, 0))
                bar.checked = now
            }
            // What it has just lost drains away, the quicker the more there is.
            if m.health >= bar.shown {
                bar.shown = m.health
            } else {
                bar.shown = Swift.max(m.health, bar.shown - (m.maxHealth * 0.12 + (bar.shown - m.health) * 2.5) * dt)
            }
            kept[m.id] = bar
            if bar.seen { drawMechBar(ui, m, at: at, dist: dist, shown: bar.shown) }
        }
        mechBars = kept
    }

    private func drawMechBar(_ ui: UIBatch, _ m: Mech, at: float2, dist: Float, shown: Float) {
        let k: Float = 1 - 0.3 * saturate((dist - 25) / 125)
        let a: Float = 1 - saturate((dist - HUD.mechBarRange + HUD.mechBarFade) / HUD.mechBarFade)
        let full = Swift.max(m.maxHealth, 1)
        let w: Float = 132 * k
        let h: Float = Swift.max(4, 8 * k)
        let x0 = at.x - w * 0.5
        let y = at.y
        let red = float4(0.93, 0.2, 0.15, a)
        let size: Float = 13 * k
        let named = m.away != nil ? "\(m.spec.name)  IN A TRANCE" : m.contestBy != nil ? "\(m.spec.name)  BEING COMMANDEERED"
            : m.trance > 0 ? "\(m.spec.name)  MIND-CONTROLLED" : m.pilot == nil ? "\(m.spec.name)  EMPTY" : m.spec.name
        ui.text(named, at.x, y - size - 4, size: size,
                color: float4(1, 0.45, 0.38, a), align: .center)
        ui.rect(x0 - 1.5, y - 1.5, w + 3, h + 3, float4(0, 0, 0, 0.6 * a))
        ui.rect(x0, y, w, h, float4(0.22, 0.05, 0.04, 0.6 * a))
        ui.rect(x0, y, w * saturate(shown / full), h, float4(1, 0.95, 0.9, 0.85 * a))
        ui.rect(x0, y, w * saturate(m.health / full), h, red)
        drawOvershield(ui, m, x: x0, y: y, w: w, h: h, alpha: a)
        // A mark every thousand (two thousand on the heaviest), where they don't crowd.
        let step: Float = full > 24000 ? 2000 : 1000
        if w * step / full >= 5 {
            var t = step
            while t < full - 1 {
                ui.rect(x0 + w * t / full - 0.5, y, 1, h, float4(0, 0, 0, 0.5 * a))
                t += step
            }
        }
    }
}

extension HUD {
    /// PHASM's revolver slot: a switcher of its two loads, the shotgun's shell and the pistol's bullet
    /// (`Assets/icons/phasm_shell`, `phasm_bullet`), the one in it lit and the other dim, the swap key's name under them;
    /// beside them which it is and its rounds, the bar a piece for each, the one going in filling.
    func drawPhasmRevolver(_ ui: UIBatch, _ m: Mech, _ look: MechHUDStyle = .phasm, x sx: Float, y: Float, w: Float, rounds: Int, fill: Float) {
        let st = m.phasm
        let side: Float = 22, gap: Float = 3
        // In its panel's blue (`MechHUDStyle.phasm`).
        let blue = look.ready
        for (i, load) in [(pistol: false, icon: "phasm_shell", short: "SG"), (pistol: true, icon: "phasm_bullet", short: "P")].enumerated() {
            let bx = sx + Float(i) * (side + gap), by = y + 46
            let on = st.pistol == load.pistol
            ui.rect(bx, by, side, side, on ? float4(blue.x * 0.4, blue.y * 0.4, blue.z * 0.55, 0.6) : float4(look.panel.x, look.panel.y, look.panel.z, 0.6))
            if on {
                // A frame round the one loaded.
                for (fx, fy, fw, fh) in [(bx, by, side, 1), (bx, by + side - 1, side, 1), (bx, by, 1, side), (bx + side - 1, by, 1, side)] as [(Float, Float, Float, Float)] {
                    ui.rect(fx, fy, fw, fh, blue)
                }
            }
            if let ic = Icons.shared?.icon(load.icon) {
                let inner = side - 4
                var iw = inner, ih = inner / ic.aspect
                if ih > inner { ih = inner; iw = inner * ic.aspect }
                ui.icon(ic.texture, bx + (side - iw) * 0.5, by + (side - ih) * 0.5, iw, ih,
                        tint: on ? float4(1, 1, 1, 1) : float4(0.4, 0.4, 0.4, 0.55))
            } else {
                ui.text(load.short, bx + side * 0.5, by + 6, size: 10, color: on ? float4(1, 1, 1, 0.9) : float4(1, 1, 1, 0.35), align: .center)
            }
        }
        let both = 2 * side + gap
        ui.text("\(inputName(.swap)) SWITCH", sx + both * 0.5, y + 70, size: 8, color: look.hint, align: .center)
        // Which load, and its rounds.
        let lx = sx + both + 6, lw = w - both - 6
        let label = "\(st.reloadT > 0 ? "LOADING" : st.pistol ? "PISTOL" : "SHOTGUN")  \(st.ammo)/\(rounds)"
        let ls = Swift.min(12, 12 * lw / Swift.max(ui.measure(label, size: 12), 1))
        let empty = st.ammo == 0
        ui.text(label, lx, y + 50 + (12 - ls) * 0.5, size: ls, color: empty ? float4(1, 0.4, 0.3, 1) : look.label)
        ui.rect(lx, y + 68, lw, 6, float4(1, 1, 1, 0.15))
        ui.rect(lx, y + 68, lw * saturate(fill), 6, empty ? float4(1, 0.35, 0.25, 1) : fill >= 1 ? blue : look.filling)
        for k in 1..<rounds {
            ui.rect(lx + lw * Float(k) / Float(rounds) - 1, y + 68, 2, 6, float4(0, 0, 0, 0.8))
        }
    }
}
