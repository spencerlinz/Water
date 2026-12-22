import Foundation
import Metal
import simd

/// Draws the in-game overlay. Coordinates are virtual pixels, 900 high.
final class HUD {
    /// What follows the final scoreboard: the lobby, or under the game master the next match.
    var afterMatch = "Back to the lobby"

    let game: Game
    var showBuy = false
    /// Zombie mode: the night just over is the best on this Mac (`GameView.noteZombieNight`), said under the banner.
    var bestNight = false
    /// Voice chat: who is talking, whether this player's microphone is open, and why it isn't if it can't be.
    var talkers: [String] = []
    var talking = false
    var micNote = ""
    var showScoreboard = false
    /// The name of the input for an action on the device being used, for on-screen prompts.
    var inputName: (GameAction) -> String = { _ in "?" }
    /// Whether a controller is what's being played with (for prompts that use different inputs on one).
    var usingController: () -> Bool = { false }
    /// The explosive slot's wheel, drawn while it is held open (`ExplosiveInput`, `HUDInventory.swift`).
    weak var explosiveInput: ExplosiveInput?
    /// The heal button's wheel (`HealInput`).
    weak var healInput: HealInput?
    /// The inventory screen is open over the match: the prompts in the world are left off under it.
    var inventoryOpen = false
    /// A short line over the inventory's slots, for a moment (`notice`).
    var slotNotice: (text: String, age: Float)?
    /// Highlights a row in the buy menu when it is being driven by a controller; nil with a keyboard.
    var spectate = SpectateStatus()
    /// The picture of a character's portrait, for the cards between rounds.
    var portrait: (String) -> MTLTexture? = { _ in nil }
    /// Downpour's station picker (`drawDownpourPicker`): the pointer over it, the choice a controller is on (-1, nearest
    /// the fight), and where each choice was drawn, for a click.
    var pickerMouse = float2(-1, -1)
    var pickerFocus: Int?
    var pickerRects: [(k: Int, rect: float4)] = []
    /// The royale map from above (`MapPicture`), for the minimap and the full map.
    var mapPicture: () -> MTLTexture? = { nil }
    /// Mech Royale: the same ground bombed flat (`MapPicture.makeRuined`), shown in each hex bombed.
    var ruinedMapPicture: () -> MTLTexture? = { nil }
    /// Royale: where squadmates died, and where enemies the squad killed spilled their kit, by soldier.
    var deathMarks: [Int: DeathMark] = [:]
    /// After a royale: the squad on show and where each member stands on screen (fractions of the width).
    var showcase: (shown: RoyaleShowcase.Shown, xs: [Float])?
    /// The pilot's mech under fire (`HUDRoyale.watchMechHits`): where each recent hit came from and how long ago, the
    /// mech's armour last frame, and when the cockpit's hit and lock tones may sound again.
    var mechHits: [(from: float3, age: Float)] = []
    var mechHitWatch: (id: Int, health: Float)?
    var mechHitToneT: Float = 0
    var lockToneT: Float = 0
    var targetedToneT: Float = 0
    /// Enemy mechs' armour bars, by mech (`HUDRoyale.drawMechBars`).
    var mechBars: [Int: MechBar] = [:]
    var wasAlive: [Bool] = []
    var lastRoyaleTime: Float = 0
    /// There's a chat to show: playing online, with it switched on.
    var chatShown = false
    /// The frame of SYLVARA's feed on show, while the player's mech is hers (`drawHijackedFeed`).
    var feed: MTLTexture?
    /// What the player is typing, while they are.
    var chatDraft: String?
    private var chatRaise: Float = 0
    private var cueSubject: Soldier?
    private var cueTime: Float = 0
    private var dropMessage: (text: String, time: Float) = ("", 0)
    let white = float4(1, 1, 1, 1)
    /// Panels' backing: fainter from a mech's seat or the anti-mech suit, where what is through the glass matters most.
    var dim: float4 { float4(0.04, 0.05, 0.06, seeThrough ? 0.22 : 0.55) }
    /// Whether the player looks out of a mech's cab or the suit's visor: the panels round the edges let the view through.
    var seeThrough: Bool {
        guard let p = game.player, p.alive else { return false }
        return p.mechID != nil || p.kit.suit
    }
    var pulse: Float = 0
    /// Seconds the player has been dead, counted here so that it is the same on a host and on a client.
    private var deadFor: Float = 0
    /// The sad trombone has played for the worst card on the screen.
    private var worstSounded = false
    /// Name tags, ping markers, the compass and the ping wheel (`HUDComms.swift`).
    var comms = HUDComms()
    /// The top of what is drawn up the bottom right this frame (the guns carried, the inventory's slots, the suit's
    /// panel): experience just earned goes above it (`drawCareer`).
    var rightStackTop: Float = 0
    /// The match has something to say across the middle this frame (a round's banner, a notice, the mech picker): a
    /// level reached and a badge wait for it to go, up to `careerWaitMax` seconds of it.
    var centreBusy = false
    private var careerWait: Float = 0
    static let careerWaitMax: Float = 12

    init(game: Game) {
        self.game = game
    }

    func clock(_ t: Float) -> String {
        let s = Swift.max(Int(ceil(t)), 0)
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    // MARK: career

    /// Experience just earned, newest last, and the word for a level just reached.
    private var careerLines: [(text: String, age: Float)] = []
    private var careerBanner: (title: String, sub: String, age: Float)?

    func showCareer(_ reason: CareerReason) {
        careerLines.append(("+\(reason.points) XP   \(reason.text)", 0))
        if careerLines.count > 5 { careerLines.removeFirst() }
    }

    func showLevel(_ level: Int, note: String) {
        careerBanner = ("LEVEL \(level)", note, 0)
    }

    /// Badges earned, shown one at a time, each for `badgeTime`.
    private var badgeQueue: [Badge] = []
    private var badgeAge: Float = 0
    static let badgeTime: Float = 4.5
    func showBadge(_ b: Badge) {
        if badgeQueue.isEmpty { badgeAge = 0 }
        badgeQueue.append(b)
    }
    /// The badge on screen now, if any: for tests.
    var badgeShowing: Badge? { badgeQueue.first }

    private func drawBadge(_ ui: UIBatch, dt: Float) {
        guard let b = badgeQueue.first else { return }
        badgeAge += dt
        if badgeAge > HUD.badgeTime {
            badgeQueue.removeFirst()
            badgeAge = 0
            return
        }
        let W = ui.size.x, H = ui.size.y
        let a = saturate((HUD.badgeTime - badgeAge) * 2.5) * saturate(badgeAge * 6)
        let c = b.tier.color
        if squadOnShow {
            drawUnderSquad(ui, over: "\(b.tier.title) BADGE  \(b.mode.title)", title: b.name, note: b.how, color: float3(c.x, c.y, c.z), a)
            return
        }
        let y = H * 0.33
        let wide = Swift.max(520, ui.measure(b.name, size: 54) + 80, ui.measure(b.how, size: 18) + 60)
        ui.rect(W * 0.5 - wide / 2, y - 12, wide, 126, float4(0.02, 0.02, 0.03, 0.78 * a))
        ui.rect(W * 0.5 - wide / 2, y - 12, wide, 4, float4(c.x, c.y, c.z, a))
        ui.text("\(b.tier.title) BADGE  \(b.mode.title)", W * 0.5, y, size: 17, color: float4(c.x, c.y, c.z, a), align: .center)
        ui.text(b.name, W * 0.5, y + 22, size: 54, color: float4(c.x, c.y, c.z, a), align: .center)
        ui.text(b.how, W * 0.5, y + 84, size: 18, color: float4(1, 1, 1, 0.9 * a), align: .center)
    }

    /// The squad is on show at a royale's end: nothing is drawn over them.
    private var squadOnShow: Bool { game.matchOver && showcase != nil }

    /// What was just earned while the squad is on show: one strip along the very bottom, under their names.
    private func drawUnderSquad(_ ui: UIBatch, over: String, title: String, note: String, color: float3, _ a: Float) {
        let W = ui.size.x, y = ui.size.y - 64
        let big = ui.measure(title, size: 30), small = ui.measure(note, size: 16), gap: Float = note.isEmpty ? 0 : 18
        let wide = Swift.max(big + gap + small, ui.measure(over, size: 13)) + 56
        ui.rect((W - wide) * 0.5, y, wide, 58, float4(0.02, 0.02, 0.03, 0.8 * a))
        ui.rect((W - wide) * 0.5, y, wide, 3, float4(color, a))
        ui.text(over, W * 0.5, y + 7, size: 13, color: float4(color, a), align: .center)
        let x = (W - big - gap - small) * 0.5
        ui.text(title, x, y + 22, size: 30, color: float4(color, a))
        ui.text(note, x + big + gap, y + 32, size: 16, color: float4(1, 1, 1, 0.9 * a))
    }

    /// Someone else in the match reached level 100.
    func showTopReached(name: String) {
        careerBanner = ("\(name.uppercased()) REACHED LEVEL 100", "A red bandana is theirs to give a character, and a star by their name.", 0)
    }

    /// This player reached level 100: the whole screen says so.
    private var top: (age: Float, stars: Int)?
    static let topTime: Float = 10
    func showTop(stars: Int) {
        top = (0, stars)
        careerBanner = nil
    }

    private func drawTop(_ ui: UIBatch, dt: Float) {
        guard var t = top else { return }
        t.age += dt
        top = t.age > HUD.topTime ? nil : t
        let W = ui.size.x, H = ui.size.y
        let a = saturate(t.age * 4) * saturate((HUD.topTime - t.age) * 1.2)
        let gold = float3(1, 0.8, 0.4)
        // A flash of gold as it lands, then a dark band for the words to stand on.
        ui.rect(0, 0, W, H, float4(gold, 0.55 * saturate(1 - t.age * 1.6)))
        ui.rect(0, H * 0.16, W, H * 0.5, float4(0.02, 0.02, 0.03, 0.72 * a))
        ui.rect(0, H * 0.16, W, 4, float4(gold, a))
        ui.rect(0, H * 0.66 - 4, W, 4, float4(gold, a))
        // Gold, red and white paper coming down over all of it.
        for k in 0..<140 {
            let h = Float((k &* 2654435761) % 1000) / 1000, g = Float((k &* 40503 &+ 17) % 1000) / 1000
            let speed = 150 + 260 * g, sway = sin(t.age * (1.5 + 2 * h) + Float(k)) * 26
            let y = (t.age * speed + h * H * 1.4).truncatingRemainder(dividingBy: H * 1.2) - H * 0.1
            let x = g * W + sway
            let size: Float = 5 + 7 * h
            let turn = abs(sin(t.age * (3 + 4 * g) + Float(k)))
            let colour = k % 5 == 0 ? float3(0.85, 0.08, 0.08) : k % 5 == 1 ? float3(1, 1, 1) : gold
            ui.rect(x, y, size * (0.3 + 0.7 * turn), size * 1.5, float4(colour, 0.9 * a))
        }
        // The number, landing big and settling.
        let pop = 1 + 0.5 * saturate(1 - t.age * 3)
        ui.text("LEVEL 100", W * 0.5, H * 0.2 - 90 * (pop - 1), size: 190 * pop, color: float4(gold, a), align: .center)
        let stars = String(repeating: FontAtlas.starText, count: Swift.min(Swift.max(t.stars, 1), 5))
        ui.text(stars, W * 0.5, H * 0.2 + 196, size: 54, color: float4(1, 1, 1, a), align: .center)
        let b = saturate((t.age - 0.9) * 2) * a
        ui.text("GOLD PACK    -    RED BANDANA    -    FASTER RELOADS", W * 0.5, H * 0.2 + 268, size: 30, color: float4(1, 1, 1, b), align: .center)
        let c = saturate((t.age - 1.8) * 2) * a
        ui.text("Choose which character wears the bandana in CHARACTER. You start again from level 1; levels take twice as long now.", W * 0.5, H * 0.2 + 314, size: 18, color: float4(1, 1, 1, 0.8 * c), align: .center)
    }

    /// How many flashbangs the player had last frame: one more, in a territory match, is one just earned.
    private var flashbangsHeld = 0

    /// What was just earned, up the right-hand side, and a reached level across the top. Over everything else.
    func drawCareer(_ ui: UIBatch, dt: Float) {
        let W = ui.size.x, H = ui.size.y
        let gold = float3(1, 0.8, 0.45)
        for i in careerLines.indices { careerLines[i].age += dt }
        careerLines.removeAll { $0.age > 2.6 }
        var y = Swift.min(H - 132, rightStackTop - 30)
        for line in careerLines.reversed() {
            let a = saturate((2.6 - line.age) * 3) * saturate(line.age * 10)
            ui.text(line.text, W - 26, y, size: 16, color: float4(gold, a), align: .right)
            y -= 22
        }
        drawTop(ui, dt: dt)
        // How long the middle has been taken, without a break, while they wait.
        let waiting = careerBanner != nil || !badgeQueue.isEmpty
        careerWait = waiting && centreBusy ? careerWait + dt : 0
        if centreBusy && careerWait < HUD.careerWaitMax { return }
        drawBadge(ui, dt: dt)
        // (While the squad is on show there is one strip under them, a badge's first.)
        guard var banner = careerBanner, !(squadOnShow && !badgeQueue.isEmpty) else { return }
        banner.age += dt
        careerBanner = banner.age > 5.5 ? nil : banner
        let a = saturate((5.5 - banner.age) * 2) * saturate(banner.age * 6)
        if squadOnShow {
            drawUnderSquad(ui, over: "", title: banner.title, note: banner.sub, color: gold, a)
            return
        }
        // A long line, someone's name in it, is drawn smaller to fit.
        let size = Swift.min(60, 60 * 900 / Swift.max(ui.measure(banner.title, size: 60), 1))
        let wide = Swift.max(620, ui.measure(banner.title, size: size) + 60)
        ui.rect(W * 0.5 - wide / 2, H * 0.2 - 10, wide, banner.sub.isEmpty ? 84 : 116, float4(dim.x, dim.y, dim.z, dim.w * a))
        ui.text(banner.title, W * 0.5, H * 0.2 + (60 - size) * 0.5, size: size, color: float4(gold, a), align: .center)
        ui.text(banner.sub, W * 0.5, H * 0.2 + 72, size: 19, color: float4(1, 1, 1, 0.9 * a), align: .center)
    }

    func draw(_ ui: UIBatch, dt: Float, cameraYaw: Float) {
        defer { drawCareer(ui, dt: dt) }
        rightStackTop = ui.size.y - 110
        centreBusy = false
        pulse += dt
        game.ageMoneyToasts(dt: dt)
        let p = game.player!
        if game.mode == .territory && p.flashbangs > flashbangsHeld {
            careerBanner = ("FLASHBANG EARNED", "\(Game.streakForFlash) kills without dying. Hold \(inputName(.grenade)) to choose it; tap to take it in hand.", 0)
        }
        flashbangsHeld = p.flashbangs
        deadFor = p.alive ? 0 : deadFor + dt
        if game.worstAge == nil { worstSounded = false }

        if let age = game.highlightAge {
            drawHighlights(ui, age: age)
            if showScoreboard { drawScoreboard(ui) }
            drawGameChat(ui, dt: dt)
            drawVoice(ui)
            return
        }

        if game.isRoyale {
            drawRoyale(ui, dt: dt, cameraYaw: cameraYaw, showMap: showScoreboard)
            return
        }
        drawCommsUnder(ui, dt: dt)
        if p.alive {
            cueSubject = nil
            drawAim(ui, for: p)
            drawVitals(ui)
            drawAmmo(ui)
            drawInteraction(ui)
        } else {
            drawSpectating(ui, dt: dt)
        }

        drawTopBar(ui)
        drawCommsOver(ui, dt: dt, cameraYaw: cameraYaw)
        if p.alive { drawExplosiveWheel(ui, p) }
        drawRadar(ui)
        drawKillFeed(ui)
        drawBanner(ui)
        drawMoneyToasts(ui)
        if game.hitMarker > 0 { drawHitMarker(ui) }
        if let from = p.lastHitFrom, p.hurtFlash > 0.02, p.alive { drawDamageArrow(ui, from: from, yaw: cameraYaw) }
        if showScoreboard || game.matchResultsShowing { drawScoreboard(ui) }
        drawGameChat(ui, dt: dt)
        drawVoice(ui)
    }

    // MARK: voice

    /// Under the radar: a green dot and a name for everyone talking, this player first.
    func drawVoice(_ ui: UIBatch) {
        let area = game.map.playArea
        let span = area.max - area.min
        let scale: Float = 212 / Swift.max(span.x + 4, span.z + 4)
        var y = 20 + (span.z + 4) * scale + 12
        let green = float4(0.45, 1, 0.5, 1)
        func row(_ name: String, _ color: float4) {
            ui.rect(20, y, 190, 24, float4(0.03, 0.04, 0.05, 0.6))
            ui.disc(float2(33, y + 12), 5, color * float4(1, 1, 1, 0.7 + 0.3 * sin(pulse * 9)))
            ui.text(name, 46, y + 3, size: 15, color: white)
            y += 27
        }
        if talking { row("YOU", float4(1, 0.5, 0.4, 1)) }
        for name in talkers.prefix(6) { row(name, green) }
        if !micNote.isEmpty { ui.text(micNote, 20, y + 2, size: 13, color: float4(1, 0.6, 0.4, 1)) }
    }

    // MARK: chat

    /// Bottom left, just above your money and whatever you've just earned.
    func drawGameChat(_ ui: UIBatch, dt: Float) {
        guard chatShown else { return }
        // The scoreboard, the full map and the round's highlight cards take the middle, over where the chat runs: it
        // waits for them unless the player is typing.
        if chatDraft == nil && (showScoreboard || game.highlightAge != nil) { return }
        // (A royale's money and what was just paid are top right, under the minimap: nothing to rise over here.)
        chatRaise += ((game.isRoyale ? 0 : Float(game.moneyToasts.count) * 31) - chatRaise) * saturate(dt * 10)
        let w = Swift.min(480, ui.size.x * 0.4)
        var y = ui.size.y - 112 - chatRaise
        // In a royale the squad's list is down there: above it. Above the mech picker, and the callouts, too.
        if let top = squadListTop(ui) { y = Swift.min(y, top - 10) }
        if let p = game.player, let k = game.royale?.killstreak, k.winner == nil, !game.matchOver, game.killstreakChoosing(p) {
            y = Swift.min(y, ui.size.y * 0.62 - 10)
        }
        if let box = calloutBox(ui), box.y < y { y = Swift.min(y, box.y - 6) }
        if let draft = chatDraft {
            y -= 30
            drawChatInput(ui, draft, x: 24, y: y, w: w, h: 28)
            y -= 4
        }
        // As many rows as fit under the voices' list at the top left.
        let room = Swift.max(2, Int((y - 250) / 20))
        drawChatLines(ui, x: 24, bottom: y, width: w, maxRows: Swift.min(chatDraft == nil ? 6 : 10, room), everything: chatDraft != nil, backing: true)
    }

    func drawChatInput(_ ui: UIBatch, _ draft: String, x: Float, y: Float, w: Float, h: Float) {
        ui.rect(x, y, w, h, float4(0.04, 0.05, 0.06, 0.88))
        ui.frame(x, y, w, h, 1.5, float4(1, 0.8, 0.45, 0.9))
        let size: Float = 16
        let label = "SAY:"
        ui.text(label, x + 8, y + (h - size * 1.15) * 0.5, size: size, color: float4(1, 0.8, 0.45, 1))
        let textX = x + 16 + ui.measure(label, size: size)
        // The end of a long message is the part being typed.
        var shown = Substring(draft)
        while !shown.isEmpty && ui.measure(String(shown) + "|", size: size) > x + w - 8 - textX { shown = shown.dropFirst() }
        let cursor = Int(pulse * 2) % 2 == 0 ? "|" : ""
        ui.text(String(shown) + cursor, textX, y + (h - size * 1.15) * 0.5, size: size)
    }

    /// The newest lines, upward from `bottom`. During a match they fade unless the player is typing (`everything`).
    func drawChatLines(_ ui: UIBatch, x: Float, bottom: Float, width: Float, maxRows: Int, everything: Bool, backing: Bool) {
        let size: Float = 15, rowH: Float = 20
        var y = bottom
        var rows = 0
        for line in game.chatLines.reversed() where !line.unheard {
            let a = everything ? 1 : saturate((ChatLine.showTime + ChatLine.fadeTime - line.age) / ChatLine.fadeTime)
            if a <= 0 { break }
            let name = line.name + ": "
            let indent = ui.measure(name, size: size)
            let inner = width - (backing ? 12 : 0)
            let parts = ChatLine.wrap(line.text, indent: indent, width: inner) { ui.measure($0, size: size) }
            for (i, part) in parts.enumerated().reversed() {
                if rows == maxRows { return }
                y -= rowH
                rows += 1
                if backing { ui.rect(x, y, width, rowH, float4(dim.x, dim.y, dim.z, dim.w * a)) }
                let left = x + (backing ? 6 : 0)
                let c = line.team.color
                if i == 0 {
                    ui.text(name, left, y + 1, size: size, color: float4(c.x, c.y, c.z, a))
                    ui.text(part, left + indent, y + 1, size: size, color: float4(1, 1, 1, a))
                } else {
                    ui.text(part, left, y + 1, size: size, color: float4(1, 1, 1, a))
                }
            }
        }
    }

    // MARK: spectating

    func drawSpectating(_ ui: UIBatch, dt: Float) {
        let W = ui.size.x, H = ui.size.y
        // Through the eyes of someone scoped in on SYLVARA, its scope is the crosshair (`drawRoyale`).
        if spectate.mode == .firstPerson, let s = spectate.subject, !(s.scoped && game.mech(piloting: s)?.isSylvara == true) {
            drawAim(ui, for: s)
        }
        // The knife's quick strike changes the view, dead.
        let viewKey = inputName(.melee)
        let change = "\(viewKey): \(spectate.next.title.lowercased())"
        // Through someone's eyes, a neighbour's view can look much the same: say clearly that it changed.
        if spectate.subject !== cueSubject {
            cueSubject = spectate.subject
            cueTime = cueSubject == nil ? 0 : 1.6
        }
        cueTime = Swift.max(0, cueTime - dt)
        // (Not over Downpour's result, which has the middle of the screen.)
        // (Nor over Downpour's station picker.)
        let picking = game.player.map { game.downpourWaiting($0) } ?? false
        if cueTime > 0, let s = cueSubject, spectate.mode != .free, game.royale?.downpour?.phase != .over, !picking {
            let a = saturate(cueTime * 2.5)
            let c = s.team.color
            ui.text(game.isEnemy(s, game.player) ? "NOW WATCHING AN ENEMY" : "NOW WATCHING", W * 0.5, H * 0.17, size: 18, color: float4(1, 1, 1, 0.85 * a), align: .center)
            ui.text(s.name.uppercased(), W * 0.5, H * 0.17 + 22, size: 44, color: float4(c.x, c.y, c.z, a), align: .center)
        }
        var title = "YOU DIED"
        var titleColor = float4(0.95, 0.35, 0.3, 1)
        var help = spectate.canSwitch ? "\(inputName(.fire)): watch someone    \(change)" : change
        if spectate.mode == .free {
            title = "FREE CAMERA"
            titleColor = white
            // Controllers have no button for moving, just the stick.
            let fly = inputName(.forward) == "-" ? "Left stick"
                : "\(inputName(.forward))/\(inputName(.left))/\(inputName(.back))/\(inputName(.right))"
            help = "\(fly): fly    \(inputName(.jump)): up    \(inputName(.crouch)): down    \(inputName(.sprint)): faster    \(change)"
        } else if let s = spectate.subject {
            // In a mech, the mech's hull is what is left of them.
            if let m = game.mech(piloting: s) {
                title = "WATCHING \(s.name.uppercased())  -  \(m.spec.name) \(Int(m.health.rounded(.up))) HP"
            } else {
                title = "WATCHING \(s.name.uppercased())  -  \(Int(ceil(s.health))) HP"
            }
            let c = s.team.color
            titleColor = float4(c.x, c.y, c.z, 1)
            let alone = game.isEnemy(s, game.player) ? (game.mode == .royale ? "No one else in their squad alive" : "No one else alive") : "No other teammates alive"
            help = spectate.canSwitch ? "\(inputName(.fire)): next    \(inputName(.scope)): previous    \(change)" : "\(alone)    \(change)"
        }
        // Falling, there is nothing to press yet.
        if spectate.falling {
            // Away down the river in Downpour: not dead (`Downpour.swift`).
            if let d = game.royale?.downpour, let me = game.player, d.escaped.contains(me.id) {
                ui.text("AWAY DOWNRIVER", W * 0.5, H - 90, size: 22, color: HUD.downpourShallows, align: .center)
                return
            }
            // Not in yet at the start of Downpour: nobody died.
            if let d = game.royale?.downpour, let me = game.player, d.starting.contains(me.id) { return }
            ui.text("YOU DIED", W * 0.5, H - 90, size: 22, color: float4(0.95, 0.35, 0.3, 1), align: .center)
            return
        }
        ui.rect(W * 0.5 - 360, H - 92, 720, 54, dim)
        ui.text(title, W * 0.5, H - 90, size: 22, color: titleColor, align: .center)
        ui.text(help, W * 0.5, H - 64, size: 16, color: float4(1, 1, 1, 0.75), align: .center)
    }

    // MARK: round highlights

    private func easeOut(_ t: Float) -> Float {
        let u = 1 - saturate(t)
        return 1 - u * u * u
    }

    /// A slanted band, cut off at the card's sides.
    private func band(_ ui: UIBatch, from x0: Float, width: Float, slant: Float, cardX: Float, cardW: Float, y: Float, h: Float, _ color: float4) {
        func c(_ v: Float) -> Float { simd_clamp(v, cardX, cardX + cardW) }
        ui.quad(float2(c(x0 + slant), y), float2(c(x0 + slant + width), y), float2(c(x0 + width), y + h), float2(c(x0), y + h), color: color)
    }

    private func accent(_ kind: RoundHighlight.Kind) -> float4 {
        switch kind {
        case .kills: return float4(1, 0.36, 0.28, 1)
        case .damage: return float4(1, 0.74, 0.22, 1)
        case .headshots: return float4(0.36, 0.92, 0.82, 1)
        case .worstKD: return gloom
        }
    }

    /// The cards, then at the end of a match the worst card on its own (`drawWorst`).
    private func drawHighlights(_ ui: UIBatch, age: Float) {
        let W = ui.size.x, H = ui.size.y
        let fade = saturate(age / 0.35) * saturate((game.cardsTime - age) / 0.3)
        ui.rect(0, 0, W, H, float4(0.012, 0.016, 0.024, 0.74 * fade))
        ui.gradient(0, H * 0.6, W, H * 0.4, top: float4(0, 0, 0, 0), bottom: float4(0, 0, 0, 0.6 * fade))
        if let worst = game.worstCard, let worstAge = game.worstAge {
            drawWorst(ui, worst, age: worstAge, fade: fade)
            return
        }
        drawTopBar(ui)

        let left = Game.highlightTime - age
        ui.opacity = saturate(age / 0.35) * saturate(left / 0.3)
        let c = game.bannerColor
        ui.text(game.matchOver ? "MATCH HIGHLIGHTS" : "ROUND \(game.roundNumber) HIGHLIGHTS", W * 0.5, 84, size: 40, align: .center)
        ui.text(game.banner, W * 0.5, 132, size: 20, color: float4(c.x, c.y, c.z, 1), align: .center)
        ui.opacity = 1

        let cards = game.bestCards
        let cardW: Float = 340, cardH: Float = 620, gap: Float = 34
        let count = Float(cards.count)
        let total = count * cardW + (count - 1) * gap
        let fit = Swift.min(1, (W - 48) / total)
        let y: Float = 172
        for (i, h) in cards.enumerated() {
            let x = W * 0.5 + (Float(i) - (count - 1) * 0.5) * (cardW + gap) * fit - cardW * 0.5
            drawCard(ui, h, x: x, y: y, w: cardW, h: cardH, fit: fit, screenH: H, time: age - 0.2 - Float(i) * 0.36, left: left)
        }
        ui.opacity = 1
        ui.clearTransform()
    }

    /// It rises face down, flips over, lands with a little weight and counts up its number. `time` starts when it sets off.
    private func drawCard(_ ui: UIBatch, _ card: RoundHighlight, x: Float, y: Float, w: Float, h: Float, fit: Float, screenH: Float, time a: Float, left: Float) {
        guard a > 0, Int(card.soldier) < game.soldiers.count else { return }
        let riseTime: Float = 0.3, flipTime: Float = 0.3, landed = riseTime + flipTime
        let rise = easeOut(a / riseTime)
        let flip = saturate((a - riseTime) / flipTime)
        let settle = saturate((a - landed) / 0.22)
        let punch = settle > 0 ? 1 + 0.07 * (1 - settle) * (1 - settle) : 1
        let leaving = saturate(1 - left / 0.3)
        let centre = float2(x + w * 0.5, y + h * 0.5)
        let offset = float2(0, (1 - rise) * (screenH - y) + leaving * leaving * 46)
        ui.setTransform(scale: float2(abs(cos(flip * .pi)) * punch * fit, punch * fit), about: centre, offset: offset)
        ui.opacity = saturate(a / 0.08) * (1 - leaving)
        if flip < 0.5 {
            drawCardBack(ui, card, x: x, y: y, w: w, h: h)
        } else {
            drawCardFront(ui, card, x: x, y: y, w: w, h: h, counted: easeOut((a - landed) / 0.75))
            // A glint runs over it as it lands.
            let glint = (a - landed) / 0.55
            if glint > 0 && glint < 1 {
                band(ui, from: x - 170 + (w + 260) * glint, width: 86, slant: 80, cardX: x, cardW: w, y: y, h: h, float4(1, 1, 1, 0.17))
            }
        }
    }

    private func drawCardBack(_ ui: UIBatch, _ card: RoundHighlight, x: Float, y: Float, w: Float, h: Float) {
        let s = game.soldiers[Int(card.soldier)]
        let t = s.team.color
        let tone = accent(card.kind)
        ui.gradient(x, y, w, h, top: float4(t.x * 0.34, t.y * 0.34, t.z * 0.34, 1), bottom: float4(0.03, 0.035, 0.05, 1))
        for i in 0..<5 {
            band(ui, from: x - 140 + Float(i) * 96, width: 44, slant: 150, cardX: x, cardW: w, y: y, h: h, float4(t.x, t.y, t.z, 0.1))
        }
        ui.text("MOST", x + w * 0.5, y + h * 0.5 - 62, size: 30, color: float4(1, 1, 1, 0.85), align: .center)
        ui.text(card.kind.word, x + w * 0.5, y + h * 0.5 - 28, size: fitted(ui, card.kind.word, size: 66, width: w - 40), color: tone, align: .center)
        ui.frame(x, y, w, h, 2, t)
    }

    private func fitted(_ ui: UIBatch, _ text: String, size: Float, width: Float) -> Float {
        let measured = ui.measure(text, size: size)
        return measured > width ? size * width / measured : size
    }

    private func drawCardFront(_ ui: UIBatch, _ card: RoundHighlight, x: Float, y: Float, w: Float, h: Float, counted: Float) {
        let s = game.soldiers[Int(card.soldier)]
        let t = s.team.color
        let tone = accent(card.kind)
        let mine = s === game.player
        let portraitSize = w, portraitY = y + 22

        ui.gradient(x, y, w, h * 0.66, top: float4(t.x * 0.42, t.y * 0.42, t.z * 0.42, 1), bottom: float4(0.035, 0.04, 0.055, 1))
        ui.rect(x, y + h * 0.66, w, h * 0.34, float4(0.035, 0.04, 0.055, 1))
        // Slashes of the team's colour behind the figure
        band(ui, from: x + 14, width: 92, slant: 170, cardX: x, cardW: w, y: y, h: 360, float4(t.x, t.y, t.z, 0.2))
        band(ui, from: x + 128, width: 34, slant: 170, cardX: x, cardW: w, y: y, h: 360, float4(t.x, t.y, t.z, 0.32))
        band(ui, from: x - 110, width: 20, slant: 170, cardX: x, cardW: w, y: y, h: 360, float4(t.x, t.y, t.z, 0.26))

        if let image = portrait(game.portraitID(of: card)) {
            ui.image(image, x, portraitY, portraitSize, portraitSize)
        }
        // The figure fades into the card where the name begins.
        ui.gradient(x, y + 268, w, 98, top: float4(0.035, 0.04, 0.055, 0), bottom: float4(0.035, 0.04, 0.055, 1))

        // Heading
        let heading = "MOST \(card.kind.word)"
        let headingW = ui.measure(heading, size: 24) + 46
        ui.quad(float2(x, y), float2(x + headingW + 14, y), float2(x + headingW, y + 38), float2(x, y + 38), color: tone)
        ui.text(heading, x + 16, y + 5, size: 24, color: float4(0.03, 0.035, 0.05, 1), shadow: false)
        if mine {
            ui.rect(x + w - 62, y + 9, 52, 24, float4(1, 0.86, 0.35, 1))
            ui.text("YOU", x + w - 36, y + 11, size: 19, color: float4(0.03, 0.035, 0.05, 1), align: .center, shadow: false)
        }

        // Who
        let name = s.name.uppercased()
        ui.text(name, x + w * 0.5, y + 340, size: fitted(ui, name, size: 44, width: w - 28), align: .center)
        ui.text(s.team.name, x + w * 0.5, y + 392, size: 16, color: t, align: .center)

        // The number
        let shown = Int((Float(card.value) * counted).rounded())
        ui.text("\(shown)", x + w * 0.5, y + 408, size: 92, color: tone, align: .center)
        ui.text(card.kind.word, x + w * 0.5, y + 510, size: 20, color: float4(1, 1, 1, 0.8), align: .center)

        // The rest of their round
        let rowY = y + 548
        ui.rect(x + 18, rowY - 8, w - 36, 1.5, float4(1, 1, 1, 0.16))
        let columns: [(RoundHighlight.Kind, String, Int)] = [(.kills, "KILLS", Int(card.kills)), (.damage, "DAMAGE", Int(card.damage)), (.headshots, "HEADSHOTS", Int(card.headshots))]
        for (i, column) in columns.enumerated() {
            let cx = x + w * (Float(i) * 2 + 1) / 6
            let lit = column.0 == card.kind
            ui.text("\(column.2)", cx, rowY, size: 28, color: lit ? tone : float4(1, 1, 1, 0.92), align: .center)
            ui.text(column.1, cx, rowY + 34, size: 13, color: float4(1, 1, 1, lit ? 0.9 : 0.55), align: .center)
        }

        ui.frame(x, y, w, h, mine ? 3 : 2, mine ? float4(1, 0.86, 0.35, 1) : t)
    }

    // MARK: the worst card

    private let gloom = float4(0.62, 0.7, 0.82, 1)
    private let ink = float4(0.03, 0.035, 0.05, 1)

    /// The end of a match, after its best: the worst kills-to-deaths ratio on its own, as sorry for itself as it can
    /// be. The screen goes cold and it rains. The card drifts down, swings on the pin it hangs from and is left
    /// crooked, under a little cloud of its own, while its number counts down. At the end it drops off the pin.
    private func drawWorst(_ ui: UIBatch, _ card: RoundHighlight, age a: Float, fade: Float) {
        guard Int(card.soldier) < game.soldiers.count else { return }
        let W = ui.size.x, H = ui.size.y
        let left = Game.worstTime - a
        let cold = saturate(a / 0.6) * fade
        ui.gradient(0, 0, W, H, top: float4(0.06, 0.09, 0.15, 0.55 * cold), bottom: float4(0.02, 0.03, 0.05, 0.45 * cold))
        drawRain(ui, count: 120, x: 0, y: 0, w: W, h: H, slant: 0.2, alpha: 0.22 * cold, time: a)
        if !worstSounded {
            worstSounded = true
            game.onSound?(.worstCard)
        }

        ui.opacity = saturate(a / 0.5) * saturate(left / 0.3)
        ui.text("WORST K/D RATIO", W * 0.5, 30, size: 40, color: gloom, align: .center)
        let captions = ["THERE'S ALWAYS NEXT MATCH", "IT HAPPENS TO THE BEST OF US", "TOMORROW IS ANOTHER DAY"]
        ui.text(captions[Int(card.soldier) % captions.count], W * 0.5, H - 58, size: 18, color: float4(1, 1, 1, 0.5), align: .center)
        ui.opacity = 1

        // It hangs from a pin at the middle of its top edge.
        let w: Float = 340, h: Float = 620, fit: Float = 0.94
        let x = W * 0.5 - w * 0.5, y: Float = 236
        let pin = float2(W * 0.5, y)
        let t = a - 0.3
        guard t > 0 else { return }
        let fallTime: Float = 1.15
        let fallen = saturate(t / fallTime)
        let drop = float2(0, -(y + h * fit + 40) * (1 - fallen * fallen * (3 - 2 * fallen)))
        let hang: Float = -0.06
        var angle: Float
        if t < fallTime {
            angle = sin(t * 4.2) * 0.08 * (1 - fallen) + hang * fallen
        } else {
            let since = t - fallTime
            angle = hang - 0.1 * exp(-2.6 * since) * sin(6.5 * since)
        }
        let leaving = saturate(1 - left / 0.5)
        angle += leaving * 0.3
        ui.setTransform(scale: float2(fit, fit), about: pin, offset: drop + float2(0, leaving * leaving * 280), angle: angle)
        ui.opacity = saturate(t / 0.1) * (1 - leaving)
        drawWorstFront(ui, card, x: x, y: y, w: w, h: h, counted: easeOut((t - fallTime - 0.1) / 1.3), time: a)
        ui.clearTransform()
        ui.opacity = saturate(t / 0.1) * saturate(left / 0.3)
        ui.disc(pin + drop, 6, float4(0.5, 0.54, 0.6, 1), segments: 12)
        ui.disc(pin + drop + float2(-1.5, -1.5), 2.5, float4(0.85, 0.88, 0.92, 1), segments: 8)

        // Its own little cloud, raining on it.
        let puff = easeOut((t - fallTime + 0.25) / 0.45)
        if puff > 0 {
            let cloud = pin + drop + float2(0, -50 + sin(a * 1.4) * 3)
            drawRain(ui, count: 18, x: cloud.x - 46, y: cloud.y + 8, w: 92, h: 330, slant: 0, alpha: 0.4 * puff * (1 - leaving), time: a, seed: 7)
            drawCloud(ui, center: cloud, width: 124 * puff)
        }
        ui.opacity = 1
    }

    private func drawWorstFront(_ ui: UIBatch, _ card: RoundHighlight, x: Float, y: Float, w: Float, h: Float, counted: Float, time: Float) {
        let s = game.soldiers[Int(card.soldier)]
        let mine = s === game.player
        let base = float4(0.045, 0.05, 0.065, 1)
        ui.gradient(x, y, w, h * 0.66, top: float4(0.2, 0.23, 0.28, 1), bottom: base)
        ui.rect(x, y + h * 0.66, w, h * 0.34, base)
        if let image = portrait(game.portraitID(of: card)) {
            ui.image(image, x, y + 22, w, w, tint: float4(0.74, 0.8, 0.9, 1))
        }
        ui.gradient(x, y + 268, w, 98, top: float4(base.x, base.y, base.z, 0), bottom: base)

        let heading = "WORST K/D"
        let headingW = ui.measure(heading, size: 24) + 46
        ui.quad(float2(x, y), float2(x + headingW + 14, y), float2(x + headingW, y + 38), float2(x, y + 38), color: gloom)
        ui.text(heading, x + 16, y + 5, size: 24, color: ink, shadow: false)
        drawSadFace(ui, center: float2(x + w - 34, y + 32), radius: 21, time: time)
        if mine {
            ui.rect(x + w - 124, y + 20, 52, 24, gloom)
            ui.text("YOU", x + w - 98, y + 22, size: 19, color: ink, align: .center, shadow: false)
        }

        let name = s.name.uppercased()
        ui.text(name, x + w * 0.5, y + 340, size: fitted(ui, name, size: 44, width: w - 28), color: float4(0.86, 0.89, 0.93, 1), align: .center)
        ui.text(s.team.name, x + w * 0.5, y + 392, size: 16, color: float4(0.55, 0.6, 0.68, 1), align: .center)

        // The number counts down to it: from 1.00, or up from nothing for a ratio that's somehow at least one.
        let r = card.ratio
        let shown = r < 1 ? 1 - (1 - r) * counted : r * counted
        ui.text(String(format: "%.2f", shown), x + w * 0.5, y + 408, size: 92, color: gloom, align: .center)
        ui.text(card.kind.word, x + w * 0.5, y + 510, size: 20, color: float4(1, 1, 1, 0.7), align: .center)

        // Their match
        let rowY = y + 548
        ui.rect(x + 18, rowY - 8, w - 36, 1.5, float4(1, 1, 1, 0.12))
        let columns: [(String, Int, float4)] = [
            ("KILLS", Int(card.kills), float4(1, 1, 1, 0.85)),
            ("DEATHS", Int(card.deaths), float4(0.92, 0.5, 0.48, 1)),
            ("DAMAGE", Int(card.damage), float4(1, 1, 1, 0.85)),
        ]
        for (i, column) in columns.enumerated() {
            let cx = x + w * (Float(i) * 2 + 1) / 6
            ui.text("\(column.1)", cx, rowY, size: 28, color: column.2, align: .center)
            ui.text(column.0, cx, rowY + 34, size: 13, color: float4(1, 1, 1, 0.5), align: .center)
        }
        ui.frame(x, y, w, h, 2, float4(0.42, 0.47, 0.55, 1))
    }

    /// Eyebrows up in the middle, the mouth turned down and a tear that keeps running from one eye.
    private func drawSadFace(_ ui: UIBatch, center c: float2, radius r: Float, time: Float) {
        ui.disc(c, r + 1.5, ink)
        ui.disc(c, r, gloom)
        for side in [Float(-1), 1] {
            ui.disc(c + float2(side * 0.36, -0.1) * r, 0.11 * r, ink, segments: 10)
            ui.line(c + float2(side * 0.58, -0.34) * r, c + float2(side * 0.16, -0.5) * r, 0.11 * r, ink)
        }
        var last: float2?
        for i in 0...8 {
            let u = Float(i) / 4 - 1
            let p = c + float2(u * 0.42, 0.56 - 0.22 * (1 - u * u)) * r
            if let l = last { ui.line(l, p, 0.12 * r, ink) }
            last = p
        }
        let k = (time * 0.55).truncatingRemainder(dividingBy: 1)
        let tear = saturate(k / 0.15) * saturate((1 - k) / 0.2)
        ui.disc(c + float2(0.36, 0.06 + k * 0.85) * r, (0.07 + 0.04 * k) * r, float4(0.55, 0.8, 1, 0.95 * tear), segments: 10)
    }

    /// Thin streaks falling through a box at a slant, each at its own speed, thinning out toward the bottom.
    private func drawRain(_ ui: UIBatch, count: Int, x: Float, y: Float, w: Float, h: Float, slant: Float, alpha: Float, time: Float, seed: Int = 0) {
        guard alpha > 0.002 else { return }
        for i in 0..<count {
            func hash(_ k: Int) -> Float {
                let v = sin(Float(i * 127 + k * 311 + seed * 997) * 12.9898) * 43758.5453
                return v - floor(v)
            }
            let speed = 650 + hash(1) * 450, length = 16 + hash(2) * 26
            let fall = (hash(3) * (h + length) + time * speed).truncatingRemainder(dividingBy: h + length)
            let top = y - length + fall
            let px = x + hash(4) * w - (fall - h * 0.5) * slant
            let a = alpha * (0.45 + 0.55 * hash(5)) * saturate((y + h - top) / (h * 0.25))
            ui.line(float2(px, top), float2(px - length * slant, top + length), 1.5, float4(0.7, 0.8, 0.95, a))
        }
    }

    /// A small grey rain cloud with a paler top.
    private func drawCloud(_ ui: UIBatch, center c: float2, width w: Float) {
        guard w > 1 else { return }
        let puffs: [float3] = [float3(-0.34, 0.06, 0.2), float3(-0.13, -0.08, 0.26), float3(0.12, -0.12, 0.29), float3(0.33, 0.04, 0.21), float3(0, 0.07, 0.24)]
        for p in puffs { ui.disc(c + float2(p.x, p.y) * w, p.z * w, float4(0.2, 0.22, 0.27, 1)) }
        for p in puffs { ui.disc(c + float2(p.x - 0.02, p.y - 0.05) * w, p.z * w * 0.78, float4(0.31, 0.34, 0.4, 1)) }
    }

    // MARK: crosshair

    /// The scope's view through the marksman rifle; otherwise the crosshair, fading as open sights come up to the eye.
    func drawAim(_ ui: UIBatch, for p: Soldier) {
        if p.throughScope {
            if p.sight == .digitalScope {
                drawDigitalScope(ui, for: p)
            } else if p.sight.isScope && !p.weapon.hasScope {
                drawSniperScope(ui, for: p)
            } else {
                drawScope(ui)
            }
        } else {
            drawCrosshair(ui, for: p)
            drawReticle(ui, for: p)
        }
    }

    /// The reticle of a sight fitted to the gun: lit once the sight is at the eye, in the middle of its window.
    func drawReticle(_ ui: UIBatch, for p: Soldier) {
        // The grenade launcher's own reflex sight.
        let sight = p.weapon.kind == .grenadeLauncher ? Sight.holo : p.sight
        guard sight != .iron, p.grenadeInHand == 0, p.throwT <= 0 else { return }
        let a = smoothstep(0.72, 0.98, p.adsT)
        guard a > 0.01 else { return }
        let c = float2(ui.size.x * 0.5, ui.size.y * 0.5)
        let k = ui.size.y / 900
        // Crisp dots: only a thin soft edge, no bloom round them.
        let red = float4(1, 0.13, 0.08, a), edge = float4(1, 0.2, 0.1, 0.18 * a), hot = float4(1, 0.72, 0.6, a)
        switch sight {
        case .iron:
            break
        case .holo:
            // A single bright dot, as the projected reticle is.
            ui.disc(c, 3.5 * k, edge)
            ui.disc(c, 3 * k, red)
            ui.disc(c, 1.6 * k, hot)
        case .redDot, .redDot2x, .redDot3x:
            // A big round dot, its middle burning nearly white: the same in every red dot.
            ui.disc(c, 4.8 * k, edge)
            ui.disc(c, 4.2 * k, red)
            ui.disc(c, 2.4 * k, hot)
        case .sniper, .digitalScope:
            // Its reticle is in its own picture (`drawSniperScope`, `drawDigitalScope`).
            break
        case .digital:
            // Drawn on its screen: a small square dot in four corner brackets, cool white against the orange it lights
            // people in, each line with a dark edge so it reads over a bright sky.
            let ink = float4(0.72, 1, 0.94, a), shade = float4(0, 0.05, 0.05, 0.55 * a)
            let gap = 9 * k, arm = 5 * k, t = 1.5 * k
            for (col, grow) in [(shade, 1 * k), (ink, 0)] {
                ui.rect(c.x - 1.5 * k - grow, c.y - 1.5 * k - grow, 3 * k + grow * 2, 3 * k + grow * 2, col)
                for sx in [Float(-1), 1] {
                    for sy in [Float(-1), 1] {
                        let cx = c.x + sx * gap, cy = c.y + sy * gap
                        // Each bracket's two arms run in from its corner, toward the middle.
                        let hx = sx < 0 ? cx : cx - arm
                        let vy = sy < 0 ? cy : cy - arm
                        ui.rect(hx - grow, cy - t * 0.5 - grow, arm + grow * 2, t + grow * 2, col)
                        ui.rect(cx - t * 0.5 - grow, vy - grow, t + grow * 2, arm + grow * 2, col)
                    }
                }
            }
        }
    }

    func drawCrosshair(_ ui: UIBatch, for p: Soldier) {
        // Down the sights the sights are the crosshair.
        let fade = p.scoped && p.grenadeInHand == 0 ? 1 - smoothstep(0.25, 0.75, p.adsT) : 1
        guard fade > 0.01 else { return }
        let cx = ui.size.x * 0.5, cy = ui.size.y * 0.5
        if p.chargeInHand {
            ui.disc(float2(cx, cy), 2.2, float4(1, 1, 1, 0.6), segments: 12)
            return
        }
        if p.knifeInHand {
            // The knife has no spread: a dot, ringed, where the cut goes.
            ui.disc(float2(cx, cy), 3.4, float4(0, 0, 0, 0.55), segments: 12)
            ui.disc(float2(cx, cy), 2.2, float4(0.45, 1.0, 0.55, 0.95), segments: 12)
            return
        }
        let spread = game.currentSpread(p)
        // In a mech with someone in reach of its blade, its fists or its spear: hot, with a ring round it.
        let strike = game.mech(piloting: p).map { game.meleeInReach($0) } ?? false
        let gap = 4 + spread * 620 + (strike ? 3 : 0)
        let len: Float = strike ? 11 : 8
        let t: Float = strike ? 3 : 2
        let col = strike ? float4(1, 0.32, 0.12, fade) : float4(0.45, 1.0, 0.55, 0.95 * fade)
        if strike {
            let n = 40, ring = gap + len + 9
            for i in 0..<n where i % 10 < 8 {
                let a0 = Float(i) / Float(n) * 2 * .pi + .pi / 4 + 0.16, a1 = a0 + 2 * .pi / Float(n)
                let u0 = float2(cos(a0), sin(a0)), u1 = float2(cos(a1), sin(a1)), c = float2(cx, cy)
                ui.quad(c + u0 * ring, c + u1 * ring, c + u1 * (ring + 2.5), c + u0 * (ring + 2.5), color: float4(1, 0.32, 0.12, 0.85 * fade))
            }
            ui.text("STRIKE", cx, cy + ring + 8, size: 13, color: float4(1, 0.45, 0.2, 0.95 * fade), align: .center)
        }
        let sh = float4(0, 0, 0, 0.55 * fade)
        for (a, c) in [(1 as Float, sh), (0, col)] {
            let o = a
            let tt = t + a * 1.5
            ui.rect(cx - tt * 0.5, cy - gap - len - o, tt, len + o * 2, c)
            ui.rect(cx - tt * 0.5, cy + gap - o, tt, len + o * 2, c)
            ui.rect(cx - gap - len - o, cy - tt * 0.5, len + o * 2, tt, c)
            ui.rect(cx + gap - o, cy - tt * 0.5, len + o * 2, tt, c)
        }
    }

    func drawScope(_ ui: UIBatch) {
        let W = ui.size.x, H = ui.size.y
        let cx = W * 0.5, cy = H * 0.5
        let r = H * 0.47
        let black = float4(0, 0, 0, 1)
        // Side and top masks, then a ring of wedge quads for the round lens edge.
        ui.rect(0, 0, cx - r, H, black)
        ui.rect(cx + r, 0, cx - r, H, black)
        let n = 72
        for i in 0..<n {
            let a0 = Float(i) / Float(n) * 2 * .pi, a1 = Float(i + 1) / Float(n) * 2 * .pi
            let p0 = float2(cx + cos(a0) * r, cy + sin(a0) * r)
            let p1 = float2(cx + cos(a1) * r, cy + sin(a1) * r)
            let q0 = float2(cx + cos(a0) * r * 1.5, cy + sin(a0) * r * 1.5)
            let q1 = float2(cx + cos(a1) * r * 1.5, cy + sin(a1) * r * 1.5)
            ui.quad(p0, p1, q1, q0, color: black)
        }
        ui.rect(cx - r, cy - 0.75, r * 2, 1.5, float4(0, 0, 0, 0.9))
        ui.rect(cx - 0.75, cy - r, 1.5, r * 2, float4(0, 0, 0, 0.9))
    }

    /// Looking through the digital scope: its eyepiece is a round screen, the world in it already greyed and the people
    /// picked out by the renderer (`Renderer.drawSightMarks`). A black surround and a thin dark bezel with only a narrow
    /// falloff inside it (a screen, not a lens's deep vignette); on the screen, in the digital sight's cool white, a square
    /// dot in four corner brackets, fine lines out toward the edge with holdover ticks below the middle, and its readouts:
    /// the zoom at the upper left and the battery at the upper right. The reticle marks the true middle; on the move the
    /// screen drifts a little off it, less than the sniper scope's glass.
    func drawDigitalScope(_ ui: UIBatch, for p: Soldier) {
        let W = ui.size.x, H = ui.size.y
        let k = H / 900
        let speed: Float = length(float2(p.vel.x, p.vel.z))
        var wobble: Float = saturate(speed / 5) * 0.012 * H
        if !p.onGround { wobble += 0.01 * H }
        let t: Float = pulse
        let c = float2(W * 0.5, H * 0.5)
        let field = c + float2(sin(t * 6.1) * wobble, abs(cos(t * 6.1)) * wobble * 0.8)
        let r = H * 0.47
        let black = float4(0, 0, 0, 1)
        ui.rect(0, 0, Swift.max(0, field.x - r), H, black)
        ui.rect(field.x + r, 0, Swift.max(0, W - field.x - r), H, black)
        let n = 96
        func rim(_ i: Int, _ radius: Float) -> float2 {
            let a = Float(i) / Float(n) * 2 * .pi
            return field + float2(cos(a), sin(a)) * radius
        }
        for i in 0..<n {
            ui.quad(rim(i, r), rim(i + 1, r), rim(i + 1, r * 2.2), rim(i, r * 2.2), color: black)
            ui.quad(rim(i, r * 0.985), rim(i + 1, r * 0.985), rim(i + 1, r), rim(i, r), color: float4(0.02, 0.03, 0.03, 1))
            ui.quad(rim(i, r * 0.94), rim(i + 1, r * 0.94), rim(i + 1, r * 0.985), rim(i, r * 0.985), color: float4(0, 0, 0, 0.3))
        }
        // The reticle, each line over a dark edge so it reads against a bright sky.
        let ink = float4(0.72, 1, 0.94, 0.95), shade = float4(0, 0.05, 0.05, 0.5)
        let lw = Swift.max(1.2, 1.5 * k)
        let gap = r * 0.05, arm = r * 0.03, dot = 2.2 * k
        for (col, grow) in [(shade, 1.2 * k), (ink, Float(0))] {
            let tw = lw + grow * 2
            ui.rect(c.x - dot - grow, c.y - dot - grow, dot * 2 + grow * 2, dot * 2 + grow * 2, col)
            for sx in [Float(-1), 1] {
                for sy in [Float(-1), 1] {
                    let cx = c.x + sx * gap, cy = c.y + sy * gap
                    // Each bracket's two arms run in from its corner, toward the middle.
                    let hx = sx < 0 ? cx : cx - arm
                    let vy = sy < 0 ? cy : cy - arm
                    ui.rect(hx - grow, cy - tw * 0.5, arm + grow * 2, tw, col)
                    ui.rect(cx - tw * 0.5, vy - grow, tw, arm + grow * 2, col)
                }
            }
            // Fine lines from past the brackets toward the edge: out either side and down; up, a short one.
            ui.rect(c.x - r * 0.86 - grow, c.y - tw * 0.5, r * 0.74 + grow * 2, tw, col)
            ui.rect(c.x + r * 0.12 - grow, c.y - tw * 0.5, r * 0.74 + grow * 2, tw, col)
            ui.rect(c.x - tw * 0.5, c.y + r * 0.12 - grow, tw, r * 0.74 + grow * 2, col)
            ui.rect(c.x - tw * 0.5, c.y - r * 0.3 - grow, tw, r * 0.18 + grow * 2, col)
            // Holdover ticks under the middle, each shorter than the one above.
            for j in 1...4 {
                let y = c.y + r * (0.12 + 0.07 * Float(j))
                let half = r * (0.05 - 0.008 * Float(j))
                ui.rect(c.x - half - grow, y - tw * 0.5, half * 2 + grow * 2, tw, col)
            }
            // The battery at the upper right: an outline with its nub, three bars in it.
            let bx = c.x + r * 0.46, by = c.y - r * 0.64, bw = 26 * k, bh = 12 * k
            ui.rect(bx - grow, by - grow, bw + grow * 2, tw, col)
            ui.rect(bx - grow, by + bh - tw + grow, bw + grow * 2, tw, col)
            ui.rect(bx - grow, by - grow, tw, bh + grow * 2, col)
            ui.rect(bx + bw - tw + grow, by - grow, tw, bh + grow * 2, col)
            ui.rect(bx + bw + grow, by + bh * 0.3 - grow, 3 * k, bh * 0.4 + grow * 2, col)
            for j in 0..<3 {
                ui.rect(bx + 3 * k + Float(j) * 7 * k - grow * 0.5, by + 3 * k - grow * 0.5, 5 * k + grow, bh - 6 * k + grow, col)
            }
        }
        ui.text(String(format: "%.1fX", p.sight.magnification), c.x - r * 0.52, c.y - r * 0.66, size: 16 * k, color: ink, align: .center, shadow: true)
    }

    /// Looking through the FAL's 6x scope: a round field of view in black, its edge falling off into a dark vignette,
    /// and a PSO-style reticle in the glass: the aiming chevron, three smaller holdover chevrons under it and a short
    /// post, the windage scale out either side, and the rangefinder's curve at lower left, numbered in hundreds of metres
    /// for a man's height. The reticle stays in the middle of the tube; the breathing moves the view behind it
    /// (`GameView.scopeSway`). On the move the eye can't hold the line through the scope exactly: the field's circle
    /// drifts off the middle a little and a crescent of shadow comes in from one side.
    func drawSniperScope(_ ui: UIBatch, for p: Soldier) {
        let W = ui.size.x, H = ui.size.y
        let k = H / 900
        let speed: Float = length(float2(p.vel.x, p.vel.z))
        var wobble: Float = saturate(speed / 5) * 0.022 * H
        if !p.onGround { wobble += 0.015 * H }
        let t: Float = pulse
        let c = float2(W * 0.5, H * 0.5)
        let wx: Float = sin(t * 6.1) * wobble
        let wy: Float = abs(cos(t * 6.1)) * wobble * 0.8
        let field = c + float2(wx, wy)
        let r = H * 0.47
        let black = float4(0, 0, 0, 1)
        // Everything outside the field, then a ring of wedges round its edge out past the screen's corners.
        ui.rect(0, 0, Swift.max(0, field.x - r), H, black)
        ui.rect(field.x + r, 0, Swift.max(0, W - field.x - r), H, black)
        let n = 96
        func rim(_ i: Int, _ radius: Float) -> float2 {
            let a = Float(i) / Float(n) * 2 * .pi
            return field + float2(cos(a), sin(a)) * radius
        }
        for i in 0..<n { ui.quad(rim(i, r), rim(i + 1, r), rim(i + 1, r * 2.2), rim(i, r * 2.2), color: black) }
        // The vignette: the glass darkening toward its edge, in bands.
        let bands = 20
        for b in 0..<bands {
            let f0 = Float(b) / Float(bands), f1 = Float(b + 1) / Float(bands)
            let r0 = r * (0.8 + 0.2 * f0), r1 = r * (0.8 + 0.2 * f1)
            let a = 0.08 + 0.75 * f1 * f1
            for i in 0..<n { ui.quad(rim(i, r0), rim(i + 1, r0), rim(i + 1, r1), rim(i, r1), color: float4(0, 0, 0, a)) }
        }
        // Off the line through the scope, a crescent of shadow on the far side of the field.
        if wobble > 0.5 {
            let toward = normalize(field - c + float2(0.001, 0))
            let shade = saturate(wobble / (0.03 * H))
            for i in 0..<n {
                let a = Float(i) / Float(n) * 2 * .pi
                let facing = dot(float2(cos(a), sin(a)), -toward)
                guard facing > 0 else { continue }
                ui.quad(rim(i, r * 0.72), rim(i + 1, r * 0.72), rim(i + 1, r), rim(i, r), color: float4(0, 0, 0, 0.55 * shade * facing))
            }
        }
        // The reticle, at the middle of the tube (not of the drifting field): thin black lines, crisp.
        let ink = float4(0.02, 0.02, 0.02, 0.95)
        let w = Swift.max(1.2, 1.6 * k)
        let u = r * 0.03                     // a step of the scales
        func chevron(_ tip: float2, _ size: Float, _ width: Float) {
            ui.line(tip, tip + float2(-size, size * 1.25), width, ink)
            ui.line(tip, tip + float2(size, size * 1.25), width, ink)
        }
        chevron(c, u * 1.7, w * 1.3)
        for j in 1...3 { chevron(c + float2(0, u * (2.8 + 1.9 * Float(j - 1))), u * 0.95, w) }
        ui.line(c + float2(0, u * 8.3), c + float2(0, u * 12.5), w, ink)
        // The windage scale: a tick every step out to ten either side, longer at five and ten.
        ui.line(c + float2(-u * 10, 0), c + float2(-u * 2.2, 0), w, ink)
        ui.line(c + float2(u * 2.2, 0), c + float2(u * 10, 0), w, ink)
        for j in 1...10 {
            let h = j == 10 ? u * 1.1 : j == 5 ? u * 0.75 : u * 0.42
            for side: Float in [-1, 1] {
                let x = c.x + side * u * Float(j)
                ui.line(float2(x, c.y - h), float2(x, c.y), w, ink)
            }
        }
        ui.text("10", c.x - u * 10, c.y - u * 2.3, size: 11 * k, color: ink, align: .center, shadow: false)
        ui.text("10", c.x + u * 10, c.y - u * 2.3, size: 11 * k, color: ink, align: .center, shadow: false)
        // The rangefinder: a baseline, and over it a curve falling toward the right, numbered 2 to 10.
        let base = c + float2(-u * 13.5, u * 7.5)
        let span = u * 10
        ui.line(base, base + float2(span, 0), w, ink)
        var last = base + float2(0, -u * 4.2)
        for j in 1...20 {
            let f = Float(j) / 20
            let next = base + float2(span * f, -u * 4.2 / (1 + f * 4))
            ui.line(last, next, w, ink)
            last = next
        }
        for (j, label) in ["2", "4", "6", "8", "10"].enumerated() {
            let f = Float(j) / 4
            let x = base.x + span * f
            ui.line(float2(x, base.y), float2(x, base.y + u * 0.5), w, ink)
            ui.text(label, x, base.y + u * 0.7, size: 10 * k, color: ink, align: .center, shadow: false)
        }
    }

    func drawHitMarker(_ ui: UIBatch) {
        let cx = ui.size.x * 0.5, cy = ui.size.y * 0.5
        let a = saturate(game.hitMarker / 0.22)
        let col = game.hitMarkerHead ? float4(1, 0.25, 0.2, a) : float4(1, 1, 1, a)
        let o: Float = 7, l: Float = 14
        for (sx, sy) in [(Float(1), Float(1)), (1, -1), (-1, 1), (-1, -1)] {
            ui.line(float2(cx + sx * o, cy + sy * o), float2(cx + sx * l, cy + sy * l), 2.2, col)
        }
    }

    func drawDamageArrow(_ ui: UIBatch, from: float3, yaw: Float) {
        let p = game.player!
        let to = from - p.pos
        let world = atan2(-to.x, -to.z)
        let rel = wrapAngle(world - yaw)
        // Positive yaw turns left, so screen angle is measured the other way.
        let cx = ui.size.x * 0.5, cy = ui.size.y * 0.5
        let ang = -rel - .pi / 2
        let dir = float2(cos(ang), sin(ang))
        let perp = float2(-dir.y, dir.x)
        let c = float2(cx, cy) + dir * 150
        let col = float4(0.95, 0.15, 0.1, p.hurtFlash * 0.85)
        ui.quad(c + dir * 26, c + perp * 20, c - dir * 2, c - perp * 20, color: col)
    }

    // MARK: vitals

    private func drawVitals(_ ui: UIBatch) {
        let p = game.player!
        let y = ui.size.y - 72
        ui.rect(24, y, 300, 52, dim)
        ui.text("+", 38, y + 6, size: 34, color: float4(1, 1, 1, 0.8))
        let hp = Int(ceil(p.health))
        let hpColor = p.health < 30 ? float4(1, 0.3, 0.25, 1) : white
        ui.text("\(hp)", 66, y + 4, size: 40, color: hpColor)
        ui.rect(130, y + 16, 80, 6, float4(1, 1, 1, 0.15))
        ui.rect(130, y + 16, 80 * saturate(p.health / 100), 6, hpColor)
        ui.text("ARMOR", 222, y + 6, size: 14, color: float4(1, 1, 1, 0.6))
        ui.text("\(Int(ceil(p.armor)))", 222, y + 20, size: 26)
        ui.rect(130, y + 30, 80, 6, float4(1, 1, 1, 0.15))
        ui.rect(130, y + 30, 80 * saturate(p.armor / 100), 6, float4(0.5, 0.75, 1, 1))
        if game.mode == .territory {
            // From what they carry: on another Mac's game that is all this one is told.
            let carried = p.primary.flatMap { SoldierClass(gun: $0) } ?? p.soldierClass
            ui.text(carried.title, 24, y - 30, size: 20, color: float4(1, 0.8, 0.35, 0.95))
        } else {
            ui.text("$\(p.money)", 24, y - 34, size: 28, color: float4(0.55, 0.95, 0.55, 1))
        }
    }

    /// What you just earned, stacked above your money with the newest nearest it.
    private func drawMoneyToasts(_ ui: UIBatch) {
        guard !game.moneyToasts.isEmpty else { return }
        let p = game.player!
        let green = float3(0.55, 0.95, 0.55)
        let moneyY = ui.size.y - 106
        // Your money isn't otherwise on screen while you're dead.
        if !p.alive { ui.text("$\(p.money)", 24, moneyY, size: 28, color: float4(green, 1)) }
        var y = moneyY - 30
        for t in game.moneyToasts.reversed() {
            let a = saturate((Game.moneyToastTime - t.age) * 3) * saturate(t.age * 10)
            let slide = 12 * (1 - easeOut(saturate(t.age * 7)))
            ui.rect(20, y - 3, 250, 28, float4(dim.x, dim.y, dim.z, dim.w * a))
            ui.text("+$\(t.amount)", 28 - slide, y, size: 22, color: float4(green, a))
            ui.text(t.reason.text, 110 - slide, y + 5, size: 14, color: float4(1, 1, 1, 0.85 * a))
            y -= 31
        }
    }

    /// The gun in hand's attachments, in a line: the underbarrel launcher and what it has to fire, the light on or off,
    /// with the input that works them. Nil with none, or nothing gun-like in hand.
    func attachmentLine(_ p: Soldier) -> String? {
        guard p.slot < 2, !p.knifeInHand, p.grenadeInHand == 0, !p.chargeInHand, !p.katanaOut else { return nil }
        let w = p.weapon, m = p.mods[p.slot]
        var parts: [String] = []
        if m.hasLauncher(on: w) { parts.append("40MM  x\(p.grenades)" + (p.underbarrelCool > 0 ? "  ..." : "")) }
        if m.hasLight(on: w) { parts.append(m.lightOn ? "LIGHT ON" : "LIGHT OFF") }
        if m.hasLaser(on: w) { parts.append("LASER") }
        guard !parts.isEmpty else { return nil }
        let key = inputName(.attachment)
        return (key == "-" ? "" : key + "  ") + parts.joined(separator: "   ")
    }

    private func drawAmmo(_ ui: UIBatch) {
        let p = game.player!
        let W = ui.size.x, y = ui.size.y - 72
        ui.rect(W - 304, y, 280, 52, dim)
        let w = p.weapon
        if p.grenadeInHand != 0 {
            // A grenade in hand: how many of them, and that the trigger throws it.
            let kind = GrenadeKind(rawValue: p.grenadeInHand) ?? .frag
            ui.text(kind.title, W - 292, y + 15, size: 18, color: float4(1, 1, 1, 0.75))
            ui.text("x\(p.carried(kind))", W - 40, y + 3, size: 42, align: .right)
            ui.text(p.throwAim ? "Let go to throw    \(inputName(.scope)) to cancel" : "Hold \(inputName(.fire)) to aim, let go to throw",
                    W - 292, y - 22, size: 14, color: float4(1, 1, 1, 0.7))
        } else if p.chargeInHand {
            // The charge in hand (`ChargeInHand.swift`): the trigger plants it, in a site.
            ui.text("THE CHARGE", W - 292, y + 15, size: 18, color: float4(1, 0.8, 0.35, 1))
            ui.text("\(inputName(.fire)) to plant, in a site", W - 292, y - 22, size: 14, color: float4(1, 1, 1, 0.7))
        } else if p.knifeInHand {
            drawKnifeOnly(ui, x: W - 304, y: y, w: 280)
        } else {
            // A gun the gunsmith has worked on says so, and how much.
            let m = game.mods(of: p, firing: w)
            let work = m.magazine + m.barrel + m.stock + m.underbarrel + m.light + (m.sight == .iron ? 0 : 1)
            ui.text(w.name + (work > 0 ? "  +\(work)" : ""), W - 292, y + 15, size: 18, color: work > 0 ? float4(1, 0.8, 0.45, 1) : float4(1, 1, 1, 0.75))
            // Its attachments, and the key that works them (`Attachments.swift`).
            // (Over the box, where the mag count can't cover it.)
            if let line = attachmentLine(p) { ui.text(line, W - 28, y - 22, size: 13, color: float4(1, 1, 1, 0.7), align: .right) }
            let mag = p.mag[p.slot]
            let low = mag <= p.magazineSize / 4
            ui.text("\(mag)", W - 96, y + 3, size: 42, color: low ? float4(1, 0.4, 0.3, 1) : white, align: .right)
            // A pistol in a territory match never runs out.
            let endless = game.mode == .territory && p.slot == 1
            ui.text(endless ? "/ \u{7F}" : "/ \(p.reserve[p.slot])", W - 88, y + 18, size: 22, color: float4(1, 1, 1, 0.65))
        }
        if game.grenadeThreat(to: p) != nil {
            ui.text("GRENADE!", ui.size.x * 0.5, ui.size.y * 0.4, size: 26, color: float4(1, 0.55, 0.2, 1), align: .center)
        }
        // What they carry, the one in hand brightest: the gun not in hand with the weapon's input, the knife and the
        // launcher with its double tap and hold, and the grenade the grenade's input throws with that.
        let other = inputName(.swap)
        let thrown = p.explosive
        var carried: [(key: String, name: String, held: Int)] = [(inputName(.knife), Knife.name, 4)]
        if let prim = p.primary { carried.append((p.holding == 0 ? "-" : other, WeaponDef.def(prim).name, 0)) }
        if p.hasSidearm { carried.append((p.holding == 1 ? "-" : other, WeaponDef.def(p.sidearm).name, 1)) }
        if p.grenades > 0 { carried.append((thrown == .frag ? inputName(.grenade) : "-", "FRAG x\(p.grenades)", 2)) }
        if p.flashbangs > 0 { carried.append((thrown == .flash ? inputName(.grenade) : "-", "FLASH x\(p.flashbangs)", 3)) }
        if p.smokes > 0 { carried.append((thrown == .smoke ? inputName(.grenade) : "-", "SMOKE x\(p.smokes)", 6)) }
        if let l = p.launcher { carried.append((launcherKey, WeaponDef.def(l).name, 5)) }
        // Under the knife's line saying how to get a gun, when that is all there is.
        // Over the line the knife, a grenade, the charge or the attachments put above the box.
        let lineOver = p.knifeInHand || p.grenadeInHand != 0 || p.chargeInHand || attachmentLine(p) != nil
        var iy = y - 28 - (lineOver ? 24 : 0)
        for item in carried.reversed() {
            let key = item.key
            ui.text("\(key == "-" ? "" : key + "  ")\(item.name)", W - 28, iy, size: 15, color: float4(1, 1, 1, item.held == p.holding ? 0.95 : 0.45), align: .right)
            iy -= 22
        }
        if p.hasBomb {
            // In the inventory until it's wanted: the inventory's input.
            let key = inputName(.inventory)
            ui.text("\(key)  THE CHARGE", W - 28, iy, size: 16, color: float4(1, 0.7, 0.2, p.chargeInHand ? 1 : 0.85), align: .right)
            iy -= 22
        }
        rightStackTop = Swift.min(rightStackTop, iy + 22)
    }

    /// Only the knife: its name and picture where the gun's rounds would be, and how to get a gun.
    /// The launcher's input: the weapon's, held.
    var launcherKey: String { inputName(.launcher) }

    func drawKnifeOnly(_ ui: UIBatch, x: Float, y: Float, w: Float) {
        ui.text(Knife.name, x + 12, y + 15, size: 18, color: float4(1, 1, 1, 0.75))
        ui.setTransform(scale: float2(1.6, 1.6), about: float2(x + w - 24, y + 26))
        drawKnifeIcon(ui, x: x + w - 24 - HUD.knifeIconWidth, y: y + 26 - 7.5, color: white)
        ui.clearTransform()
        let how: String
        let p = game.player!
        if !p.knifeOnly {
            how = "\(inputName(.fire)) to cut.  \(inputName(.swap)) for a gun"
        } else {
            switch game.mode {
            case .charge: how = "\(inputName(.fire)) to cut.  Buy a pistol with \(inputName(.buy))"
            case .royale: how = "\(inputName(.fire)) to cut.  Find a gun"
            case .territory: how = "\(inputName(.fire)) to cut"
            }
        }
        ui.text(how, x + 12, y - 22, size: 14, color: float4(1, 1, 1, 0.7))
    }

    private func progressBar(_ ui: UIBatch, label: String, frac: Float) {
        let cx = ui.size.x * 0.5, y = ui.size.y * 0.64
        ui.text(label, cx, y - 28, size: 22, align: .center)
        ui.rect(cx - 150, y, 300, 12, dim)
        ui.rect(cx - 148, y + 2, 296 * saturate(frac), 8, float4(1, 0.72, 0.2, 1))
    }

    private func drawInteraction(_ ui: UIBatch) {
        let p = game.player!
        let cx = ui.size.x * 0.5, y = ui.size.y * 0.64
        if p.plantT > 0 {
            progressBar(ui, label: "PLANTING THE CHARGE", frac: p.plantT / Game.plantDuration)
        } else if p.defuseT > 0 {
            progressBar(ui, label: "DEFUSING", frac: p.defuseT / Game.defuseDuration)
        } else if p.chargeInHand && game.phase == .live && game.map.isInSite(p.pos) != nil {
            ui.text("Hold \(inputName(.fire)) to plant the charge", cx, y, size: 20, color: float4(1, 0.8, 0.35, 1), align: .center)
        } else if p.hasBomb && game.phase == .live && game.map.isInSite(p.pos) != nil {
            // Planted from the inventory: taken in hand there first (`ChargeInHand.swift`).
            ui.text("Take the charge in hand from the inventory (\(inputName(.inventory)))", cx, y, size: 20, color: float4(1, 0.8, 0.35, 1), align: .center)
        } else if p.hasBomb && game.phase == .live {
            ui.text("Carry the charge to site A or B", cx, ui.size.y - 118, size: 16, color: float4(1, 0.8, 0.35, 0.8), align: .center)
        } else if p.team == .defenders && game.bombPlanted && length(p.pos - game.bombPos) < 1.8 {
            ui.text("Hold \(inputName(.use)) to defuse", cx, y, size: 20, color: float4(1, 0.8, 0.35, 1), align: .center)
        } else if let w = game.lookingAtWeapon(p) {
            let def = WeaponDef.def(w.kind)
            let held = p.gun(in: Soldier.slot(for: w.kind)).map { WeaponDef.def($0).name }
            let swap = held.map { " (drops your \($0))" } ?? ""
            ui.text("Press \(inputName(.use)) to pick up \(def.name)\(w.mods.isPlain ? "" : " (worked on)")\(swap)", cx, y, size: 20, color: float4(0.9, 0.95, 1, 1), align: .center)
        } else if game.mode == .territory {
            if game.canUpgrade(p) && !showBuy {
                ui.text("ADVANCE READY: \(inputName(.buy)) to upgrade your class", cx, ui.size.y - 118, size: 17, color: float4(1, 0.8, 0.35, 0.6 + 0.4 * sin(pulse * 5)), align: .center)
            } else if game.phase == .freeze && !showBuy {
                ui.text("Press \(inputName(.buy)) to choose a class", cx, ui.size.y - 118, size: 17, color: float4(0.6, 1, 0.6, 0.9), align: .center)
            }
        } else if game.canBuy && !showBuy {
            ui.text("Press \(inputName(.buy)) to buy", cx, ui.size.y - 118, size: 17, color: float4(0.6, 1, 0.6, 0.9), align: .center)
        }
        if p.reloadT > 0 && p.weapon.kind.loadsSingly && p.mag[p.slot] > 0 {
            // The .50 and the pump load a round at a time: firing stops it (`Shotguns.swift`).
            ui.text("LOADING  -  \(inputName(.fire)) TO STOP", cx, ui.size.y * 0.56, size: 17, color: float4(1, 1, 1, 0.75), align: .center)
        } else if p.reloadT > 0 {
            ui.text("RELOADING", cx, ui.size.y * 0.56, size: 17, color: float4(1, 1, 1, 0.75), align: .center)
        } else if p.mag[p.slot] == 0 && p.reserve[p.slot] > 0 {
            ui.text("Press \(inputName(.reload)) to reload", cx, ui.size.y * 0.56, size: 17, color: float4(1, 0.5, 0.35, 0.95), align: .center)
        }
    }

    // MARK: top bar

    private func drawTopBar(_ ui: UIBatch) {
        let cx = ui.size.x * 0.5
        ui.rect(cx - 150, 14, 300, 56, dim)
        let territory = game.mode == .territory
        let shown = territory ? game.tickets.map { Int($0.rounded(.up)) } : game.scores
        ui.text("\(shown[0])", cx - 104, territory ? 22 : 18, size: territory ? 36 : 42, color: Team.attackers.color, align: .center)
        ui.text("\(shown[1])", cx + 104, territory ? 22 : 18, size: territory ? 36 : 42, color: Team.defenders.color, align: .center)
        var timeText: String
        var timeColor = white
        switch game.phase {
        case .freeze:
            timeText = clock(game.phaseTime)
            timeColor = float4(0.6, 1, 0.6, 1)
        case .live:
            timeText = clock(game.timeLeft)
            if game.timeLeft < 15 { timeColor = float4(1, 0.4, 0.3, 1) }
        case .planted:
            timeText = "CHARGE"
            timeColor = float4(1, 0.3, 0.2, 0.6 + 0.4 * sin(pulse * 8))
        case .ended:
            timeText = clock(game.timeLeft)
        }
        if territory && game.phase != .freeze {
            // No clock: the points are the clock. How many areas each side holds; only all of them drains the other's.
            let held = [0, 1].map { t in game.areaOwner.filter { $0 == t }.count }
            timeText = "\(held[0]) : \(held[1])"
            timeColor = float4(1, 1, 1, 0.75)
        }
        ui.text(timeText, cx, territory && game.phase != .freeze ? 26 : 22, size: territory && game.phase != .freeze ? 26 : 36, color: timeColor, align: .center)
        // Team pips show who is still up. Big teams get a count instead: 32 pips won't fit.
        for team in [Team.attackers, .defenders] {
            let members = game.soldiers.filter { $0.team == team }
            let side: Float = team == .attackers ? -1 : 1
            if members.count > 8 {
                let alive = members.filter(\.alive).count
                let x = cx + side * 150 + (team == .attackers ? -74 : 8)
                ui.rect(x, 24, 66, 36, team.color * float4(1, 1, 1, 0.9))
                ui.text("\(alive)", x + 33, 25, size: 30, color: float4(0.05, 0.05, 0.05, 1), align: .center, shadow: false)
                continue
            }
            for (i, s) in members.enumerated() {
                let c = s.alive ? team.color : float4(0.3, 0.3, 0.3, 0.6)
                let x = team == .attackers ? cx - 150 - 26 * Float(i + 1) : cx + 150 + 26 * Float(i) + 6
                ui.rect(x, 28, 20, 28, c)
            }
        }
        if game.mode == .territory {
            drawAreas(ui)
        } else if game.phase == .freeze {
            let msg = game.player.team == .attackers ? "Plant the charge at A or B, or eliminate the defenders" : "Protect sites A and B"
            ui.text(msg, cx, 80 + HUD.compassBand, size: 19, color: float4(1, 1, 1, 0.85), align: .center)
        }
        // The underdog bonus, said as the round begins and for a few seconds into it.
        if let team = game.underdogTeam, game.mode == .charge, game.phase == .freeze || (game.phase == .live && game.timeLeft > Game.roundTime - 8) {
            let mine = team == game.player.team
            ui.text(mine ? "UNDERDOG BONUS: three rounds lost in a row. Your whole team has $\(Game.maxMoney) to spend this round."
                         : "The other team has the underdog bonus: $\(Game.maxMoney) each to spend this round.",
                    cx, 106 + HUD.compassBand, size: 17, color: mine ? float4(1, 0.8, 0.45, 1) : float4(1, 1, 1, 0.8), align: .center)
        }
        if game.phase == .planted {
            ui.text("CHARGE PLANTED AT SITE \(game.bombSite == 0 ? "A" : "B")", cx, 76 + HUD.compassBand, size: 20, color: float4(1, 0.45, 0.3, 1), align: .center)
        }
    }

    /// Territory: the areas in a row under the clock, each in its holder's colour and filling with the colour of
    /// whoever is taking it; then what the area you are standing in is doing, or how long until you are back.
    private func drawAreas(_ ui: UIBatch) {
        let cx = ui.size.x * 0.5
        let n = game.map.areas.count
        let w: Float = 46, gap: Float = 8
        let x0 = cx - (Float(n) * w + Float(n - 1) * gap) / 2
        let p = game.player!
        let here = game.areaAround(p)
        let grey = float4(0.45, 0.45, 0.45, 0.85)
        for i in 0..<n where i < game.areaOwner.count {
            let x = x0 + Float(i) * (w + gap), y: Float = 78 + HUD.compassBand
            let owner = game.team(owning: i)
            ui.rect(x, y, w, 30, (owner?.color ?? grey) * float4(1, 1, 1, 0.85))
            if let taker = Team(rawValue: game.areaCapturer[i]), game.areaProgress[i] > 0 {
                ui.rect(x, y + 30 - 30 * saturate(game.areaProgress[i]), w, 30 * saturate(game.areaProgress[i]), taker.color)
                ui.frame(x - 2, y - 2, w + 4, 34, 2, float4(1, 1, 1, 0.5 + 0.5 * sin(pulse * 8)))
            }
            if here == i { ui.frame(x - 2, y - 2, w + 4, 34, 2, white) }
            ui.text("\(i + 1)", x + w / 2, y + 2, size: 24, color: float4(0.05, 0.05, 0.05, 1), align: .center, shadow: false)
        }
        if game.phase == .freeze {
            ui.text("Take ground by standing on it. Each area you hold drains the enemy's points; at none, they lose.", cx, 118 + HUD.compassBand, size: 17, color: float4(1, 1, 1, 0.85), align: .center)
        } else if !p.alive && game.phase == .live {
            // Not at once: first they watch themselves fall.
            if !showBuy && deadFor >= Game.deathWatch { drawSpawnMap(ui) }
        } else if let i = here, game.phase == .live {
            let area = game.map.areas[i]
            let mine = game.team(owning: i) == p.team
            let taker = Team(rawValue: game.areaCapturer[i])
            let text: String
            if taker == p.team { text = "TAKING \(area.name)" }
            else if taker != nil { text = "LOSING \(area.name)" }
            else if mine { text = "\(area.name): HELD" }
            else { text = "\(area.name): CLEAR THE ENEMY OUT TO TAKE IT" }
            ui.text(text, cx, 118 + HUD.compassBand, size: 19, color: taker.map { $0.color } ?? white, align: .center)
            if taker != nil {
                ui.rect(cx - 120, 144 + HUD.compassBand, 240, 8, float4(1, 1, 1, 0.18))
                ui.rect(cx - 120, 144 + HUD.compassBand, 240 * saturate(game.areaProgress[i]), 8, taker!.color)
            }
        }
    }

    // MARK: radar

    /// Whether a box is something to show on a map: solid, and crossing head height above the ground it stands on,
    /// which on a map with hills is not at zero.
    private func standsAsWall(_ b: MapBox) -> Bool {
        guard b.solid else { return false }
        let head = game.map.ground((b.box.min.x + b.box.max.x) / 2, (b.box.min.z + b.box.max.z) / 2) + 2.5
        return b.box.max.y > head && b.box.min.y < head
    }

    /// A map's tracks and streams, as rows of dots.
    private func drawMapLines(_ ui: UIBatch, scale: Float, at: (float3) -> float2) {
        for line in game.map.mapLines {
            let size = Swift.max(line.width * scale, 2)
            for i in 0..<(line.points.count - 1) {
                let a = line.points[i], b = line.points[i + 1]
                let n = Swift.max(Int((length(b - a) * scale / size).rounded()), 1)
                for k in 0..<n {
                    let q = a + (b - a) * (Float(k) / Float(n))
                    let s = at(float3(q.x, 0, q.y))
                    ui.rect(s.x - size / 2, s.y - size / 2, size, size, line.color)
                }
            }
        }
    }

    private func drawRadar(_ ui: UIBatch) {
        let area = game.map.playArea
        let span = area.max - area.min
        // The longer side gets the full panel; the map keeps its proportions.
        let scale: Float = 212 / Swift.max(span.x + 4, span.z + 4)
        let panelW = (span.x + 4) * scale, panelH = (span.z + 4) * scale
        let ox: Float = 20, oy: Float = 20
        ui.rect(ox, oy, panelW, panelH, float4(0.03, 0.04, 0.05, 0.62))
        func map(_ p: float3) -> float2 {
            float2(ox + (p.x - area.min.x + 2) * scale, oy + (p.z - area.min.z + 2) * scale)
        }
        drawMapLines(ui, scale: scale, at: map)
        for b in game.map.boxes where standsAsWall(b) {
            let a = map(b.box.min), c = map(b.box.max)
            ui.rect(a.x, a.y, c.x - a.x, c.y - a.y, float4(0.75, 0.75, 0.72, 0.32))
        }
        for (i, area) in game.map.areas.enumerated() where i < game.areaOwner.count {
            let a = map(area.box.min), c = map(area.box.max)
            let col = game.team(owning: i)?.color ?? float4(0.7, 0.7, 0.7, 1)
            ui.rect(a.x, a.y, c.x - a.x, c.y - a.y, float4(col.x, col.y, col.z, 0.3))
            ui.text("\(i + 1)", (a.x + c.x) * 0.5, (a.y + c.y) * 0.5 - 8, size: 15, color: white, align: .center)
        }
        for (site, letter, col) in game.mode == .territory ? [] : [(game.map.siteA, "A", float4(0.95, 0.7, 0.2, 1)), (game.map.siteB, "B", float4(0.3, 0.85, 0.45, 1))] {
            let a = map(site.min), c = map(site.max)
            ui.rect(a.x, a.y, c.x - a.x, c.y - a.y, float4(col.x, col.y, col.z, 0.16))
            ui.text(letter, (a.x + c.x) * 0.5, (a.y + c.y) * 0.5 - 11, size: 22, color: col, align: .center)
        }
        let me = game.player!
        for s in game.soldiers where s.team == me.team && s.alive && s !== me {
            let q = map(s.pos)
            ui.rect(q.x - 3, q.y - 3, 6, 6, s.team.color)
        }
        if game.bombPlanted || (game.bombDropped && me.team == .attackers) {
            let q = map(game.bombPos)
            let c = float4(1, 0.2, 0.15, 0.6 + 0.4 * sin(pulse * 7))
            ui.rect(q.x - 4, q.y - 4, 8, 8, c)
        }
        drawMapPings(ui, at: map, clip: (ox, oy, panelW, panelH), r: 6)
        if me.alive {
            let q = map(me.pos)
            let d = float2(-sin(me.yaw), -cos(me.yaw))
            let r = float2(-d.y, d.x)
            ui.quad(q + d * 9, q + d * 9, q - d * 5 + r * 5, q - d * 5 - r * 5, color: float4(1, 1, 1, 1))
        }
    }

    // MARK: feed + banner

    func drawKillFeed(_ ui: UIBatch) {
        var y: Float = 20
        let right = ui.size.x - 20
        let hijacked = self.hijacked
        for e in game.killFeed {
            // Whose mech it took is the one player not told.
            if hijacked && e.weapon == Mech.ultraName && e.victim == game.player?.name { continue }
            let a = saturate((7 - e.age) * 2)
            let tag = e.knock ? (e.headshot ? "  ^HS^ DOWN  " : "  DOWN  ") : e.headshot ? "  ^HS^ " : "  > "
            // A knife is drawn, not named.
            let knife = e.weapon == Knife.name
            let named = knife ? "" : e.weapon
            let weapon = e.killer.isEmpty ? "\(named)  > " : "\(named)\(tag)"
            let icon: Float = knife ? HUD.knifeIconWidth : 0
            let totalW = ui.measure(e.killer + " ", size: 18) + icon + ui.measure(weapon, size: 15) + ui.measure(e.victim, size: 18)
            let x = right - totalW
            ui.rect(x - 10, y - 2, totalW + 20, 26, float4(0, 0, 0, 0.5 * a))
            var pen = x
            if !e.killer.isEmpty {
                ui.text(e.killer, pen, y, size: 18, color: e.killerTeam.color * float4(1, 1, 1, a))
                pen += ui.measure(e.killer + " ", size: 18)
            }
            if knife {
                drawKnifeIcon(ui, x: pen, y: y + 4, color: float4(1, 1, 1, 0.9 * a))
                pen += icon
            }
            ui.text(weapon, pen, y + 3, size: 15, color: float4(1, 1, 1, 0.75 * a))
            pen += ui.measure(weapon, size: 15)
            ui.text(e.victim, pen, y, size: 18, color: e.victimTeam.color * float4(1, 1, 1, a))
            y += 30
        }
    }

    func drawBanner(_ ui: UIBatch) {
        guard !game.banner.isEmpty else { return }
        centreBusy = true
        let cx = ui.size.x * 0.5, y = ui.size.y * 0.24
        ui.rect(0, y - 8, ui.size.x, 84, float4(0, 0, 0, 0.45))
        ui.text(game.banner, cx, y, size: 46, color: game.bannerColor, align: .center)
        ui.text(game.bannerSub, cx, y + 50, size: 20, color: float4(1, 1, 1, 0.85), align: .center)
        if bestNight && game.zombieMode {
            ui.rect(0, y + 80, ui.size.x, 36, float4(0, 0, 0, 0.45))
            ui.text("A NEW BEST NIGHT  -  it's on the main menu", cx, y + 86, size: 20, color: float4(1, 0.8, 0.45, 1), align: .center)
        }
    }

    // MARK: buy + score

    /// Territory, while dead: the map, with the areas your team holds numbered to pick where to come back.
    private func drawSpawnMap(_ ui: UIBatch) {
        let p = game.player!
        let area = game.map.playArea
        let span = area.max - area.min
        let scale = Swift.min(ui.size.x * 0.56 / span.x, ui.size.y * 0.5 / span.z)
        let w = span.x * scale, h = span.z * scale
        let ox = (ui.size.x - w) / 2, oy = ui.size.y * 0.52 - h / 2
        func at(_ q: float3) -> float2 { float2(ox + (q.x - area.min.x) * scale, oy + (q.z - area.min.z) * scale) }
        ui.rect(ox - 14, oy - 62, w + 28, h + 118, float4(0.03, 0.04, 0.05, 0.86))
        ui.frame(ox - 14, oy - 62, w + 28, h + 118, 2, float4(1, 1, 1, 0.18))
        ui.text("BACK IN \(Int(ceil(game.backIn(p.team, deadFor: deadFor))))", ui.size.x / 2, oy - 54, size: 34, color: white, align: .center)
        drawMapLines(ui, scale: scale, at: at)
        for b in game.map.boxes where standsAsWall(b) {
            let a = at(b.box.min), c = at(b.box.max)
            ui.rect(a.x, a.y, c.x - a.x, c.y - a.y, float4(0.75, 0.75, 0.72, 0.3))
        }
        let going = game.chosenSpawn(for: p)
        for (i, a) in game.map.areas.enumerated() where i < game.areaOwner.count {
            let lo = at(a.box.min), hi = at(a.box.max)
            let owner = game.team(owning: i)
            let mine = owner == p.team
            let col = owner?.color ?? float4(0.6, 0.6, 0.6, 1)
            ui.rect(lo.x, lo.y, hi.x - lo.x, hi.y - lo.y, float4(col.x, col.y, col.z, mine ? 0.55 : 0.28))
            if going == i { ui.frame(lo.x - 3, lo.y - 3, hi.x - lo.x + 6, hi.y - lo.y + 6, 3, float4(1, 1, 1, 0.6 + 0.4 * sin(pulse * 6))) }
            let cx = (lo.x + hi.x) / 2, cy = (lo.y + hi.y) / 2
            ui.text("\(i + 1)", cx, cy - 20, size: 30, color: float4(1, 1, 1, mine ? 1 : 0.35), align: .center)
            ui.text(a.name, cx, hi.y + 3, size: 13, color: float4(1, 1, 1, mine ? 0.9 : 0.4), align: .center)
        }
        for s in game.soldiers where s.team == p.team && s.alive {
            let q = at(s.pos)
            ui.rect(q.x - 3, q.y - 3, 6, 6, s.team.color)
        }
        let where_ = going.map { game.map.areas[$0].name } ?? "NOWHERE: YOUR TEAM HOLDS NOTHING"
        ui.text("Coming back at \(where_) as \(p.wantedClass.title) with the \(WeaponDef.def(p.classGun).name)", ui.size.x / 2, oy + h + 22, size: 18, color: white, align: .center)
        ui.text("Press an area's number to come back there   -   \(inputName(.buy)) to change class", ui.size.x / 2, oy + h + 44, size: 15, color: float4(1, 1, 1, 0.65), align: .center)
    }

    func drawScoreboard(_ ui: UIBatch) {
        let cx = ui.size.x * 0.5
        // Side by side, and rows shrink so the biggest teams still fit on screen.
        let most = Swift.max(game.soldiers.filter { $0.team == .attackers }.count, game.soldiers.filter { $0.team == .defenders }.count, 5)
        let row = Swift.min(26, 720 / Float(most))
        let fontSize = Swift.min(19, row * 0.78)
        let w: Float = 1000, h = 110 + row * Float(most)
        let x = cx - w / 2, y = (ui.size.y - h) / 2
        ui.rect(x, y, w, h, float4(0.03, 0.04, 0.05, 0.88))
        ui.frame(x, y, w, h, 2, float4(1, 1, 1, 0.18))
        let aim = game.mode == .territory ? "\(Int(game.startTickets)) POINTS EACH" : "ROUND \(game.roundNumber)  -  FIRST TO \(game.pointsToWin)"
        ui.text("\(game.map.id.title.uppercased())  -  \(aim)", cx, y + 12, size: 22, align: .center)
        for team in [Team.attackers, .defenders] {
            let px = x + (team == .attackers ? 12 : w / 2 + 6)
            let pw = w / 2 - 18
            var iy = y + 44
            ui.text("\(team.name)   \(game.scores[team.rawValue])", px + 10, iy, size: 21, color: team.color)
            ui.text("K", px + pw - 150, iy + 3, size: 15, color: float4(1, 1, 1, 0.6), align: .center)
            ui.text("D", px + pw - 106, iy + 3, size: 15, color: float4(1, 1, 1, 0.6), align: .center)
            ui.text("$", px + pw - 42, iy + 3, size: 15, color: float4(1, 1, 1, 0.6), align: .center)
            iy += 30
            for s in game.soldiers.filter({ $0.team == team }).sorted(by: { $0.kills > $1.kills }) {
                let a: Float = s.alive ? 1 : 0.42
                if s === game.player { ui.rect(px, iy - 1, pw, row, float4(1, 1, 1, 0.1)) }
                ui.text(s.name, px + 10, iy, size: fontSize, color: float4(1, 1, 1, a))
                ui.text("\(s.kills)", px + pw - 150, iy, size: fontSize, color: float4(1, 1, 1, a), align: .center)
                ui.text("\(s.deaths)", px + pw - 106, iy, size: fontSize, color: float4(1, 1, 1, a), align: .center)
                if s.team == game.player.team {
                    ui.text("\(s.money)", px + pw - 42, iy, size: fontSize * 0.9, color: float4(0.55, 0.95, 0.55, a), align: .center)
                }
                iy += row
            }
        }
        if game.matchOver {
            let seconds = Int(ceil(Swift.max(Game.resultsHoldTime - game.resultsTime, 0)))
            let skip = game.role == .client ? "" : "   -   press Enter to go now"
            ui.text("\(afterMatch) in \(seconds)\(skip)", cx, y + h + 8, size: 18, color: float4(1, 0.85, 0.4, 1), align: .center)
        }
    }
}
