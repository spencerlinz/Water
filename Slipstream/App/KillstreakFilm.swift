import Foundation
import Metal
import QuartzCore
import simd

/// The Mech Killstreak film, made as the trailer is (`Trailer`, whose options it takes), 1920x1080 at 60 frames a second:
///
/// `--killstreak-film <dir> [--only a,b]`: all of it, into `<dir>/water_killstreak.mp4`.
/// `--killstreak-film-stills <dir> [--only a,b]`: a still a shot.
/// `--killstreak-film-mux <dir>`: its sound again, over pictures already made.
/// `--killstreak-match <dir> [--minutes n] [--squads n]`: no film: a whole match played by bots, what of downtown is
/// down minute by minute, and the same few views of it every two minutes.
///
/// Its thread is the streak, counted along the top from 0 to 15 (the tidemark), back to 0 and on to 20; and the city
/// it is fought in, seen again and again from the same two places as it goes from whole to rubble.
enum KillstreakFilm {
    // The music: from its quiet start to its biggest early hit, and from there, a beat's worth of a join, its last stretch.
    static let joinAt = 27.436, joinFrom = 143.551, musicEnd = 215.6
    /// When in the film something in the music's last stretch is heard.
    static func m(_ t: Double) -> Double { t - joinFrom + joinAt }

    static let cuts: [TrailerCut] = [
        // The city, whole.
        TrailerCut("city", 0, title: .tag("AUSTIN", sub: "NOT A SCRATCH ON IT", from: 1.2)),
        TrailerCut("street", 3.616),
        TrailerCut("look_up", 6.626),
        TrailerCut("overpass", 8.651),
        // They come down.
        TrailerCut("arrive", 11.026, title: .slam("KILLSTREAK", sub: "FIRST SQUAD TO WRECK 20 IN A ROW", height: 0.2)),
        TrailerCut("march", 14.111),
        TrailerCut("who_mech", 17.116, title: .slam("MECH", sub: "ROCKETS, CANNON, BLADE", height: 0.79)),
        TrailerCut("who_anvil", 19.781, title: .slam("ANVIL", sub: "PLASMA FISTS", height: 0.79)),
        TrailerCut("who_sylvara", 21.496, title: .slam("SYLVARA", sub: "A SNIPER WITH WINGS", height: 0.79)),
        TrailerCut("who_gabriel", 23.486, title: .slam("GABRIEL", sub: "SPEAR AND SHIELD", height: 0.79)),
        TrailerCut("who_phasm", 25.676, title: .slam("PHASM", sub: "YOU WON'T SEE IT", height: 0.79)),
        // The fight.
        TrailerCut("volley", m(143.551)),
        TrailerCut("sword_first", m(146.306)),
        TrailerCut("wreck_first", m(147.446)),
        TrailerCut("tower_fall", m(148.896), title: .slam("EVERYTHING BREAKS", height: 0.82)),
        TrailerCut("city_fall", m(151.861)),
        TrailerCut("rampage", m(153.741)),
        TrailerCut("snipe_charge", m(156.706)),
        TrailerCut("snipe_shot", m(158.101)),
        TrailerCut("sneak", m(160.246)),
        TrailerCut("overpass_fall", m(162.146)),
        TrailerCut("street_ruin", m(165.521), title: .tag("THE SAME STREET", sub: "A STREAK OF 8")),
        // What it buys.
        TrailerCut("shop", m(167.886)),
        TrailerCut("mk_mech", m(169.051), title: .slam("GET STRONGER", height: 0.2)),
        TrailerCut("mk_anvil", m(170.966)),
        TrailerCut("mk_sylvara", m(172.616)),
        TrailerCut("mk_gabriel", m(173.9)),
        TrailerCut("mk_phasm", m(175.291)),
        TrailerCut("dome_out", m(176.846), title: .slam("HOLD THE LINE", height: 0.82)),
        TrailerCut("dome_in", m(178.876)),
        TrailerCut("buy_back_mech", m(180.711), title: .slam("BUY THEM BACK", from: 1.4, height: 0.18)),
        // The tide.
        TrailerCut("wiped", m(183.616), title: .slam("15", sub: "THE TIDEMARK", height: 0.3)),
        TrailerCut("tide", m(185.346), title: .slam("COME BACK STRONGER", height: 0.82)),
        // Nothing left standing.
        TrailerCut("tower_big", m(188.261), title: .slam("NOTHING LEFT STANDING", from: 0.0, height: 0.82)),
        TrailerCut("city_cascade", m(191.646)),
        TrailerCut("ruin_run", m(195.106)),
        TrailerCut("hud_fight", m(196.756)),
        TrailerCut("last", m(198.936), title: .slam("20", from: 1.655, height: 0.3)),
        TrailerCut("city_wipe", m(202.461)),
        TrailerCut("street_wipe", m(206.611)),
        TrailerCut("hero", m(210.516), title: .end("KILLSTREAK", sub: "WATER", from: 0.0)),
    ]

    /// The streak as it goes: at each of these times, this many.
    static let streaks: [(Double, Int)] = [
        (0, 0), (m(146.9), 1), (m(147.5), 2), (m(154.796), 3), (m(158.351), 4), (m(161.131), 5), (m(164.556), 6), (m(165.796), 7), (m(166.711), 8),
        (m(177.406), 9), (m(177.991), 10), (m(179.4), 11), (m(180.351), 12), (m(181.3), 13), (m(182.366), 14), (m(183.616), 15), (m(184.586), 0),
        (m(188.261), 3), (m(189.961), 6), (m(191.646), 9), (m(192.901), 11), (m(193.951), 13), (m(195.106), 15), (m(196.171), 17), (m(197.451), 18), (m(198.936), 19),
        (m(200.591), 20),
    ]

    static let program = TrailerProgram(
        file: "water_killstreak", map: .austinKillstreak, start: 0, end: m(musicEnd), cuts: cuts, scenes: KillstreakScenes.all,
        music: [(0, 0, joinAt), (joinAt, joinFrom, musicEnd - joinFrom)],
        booms: [(11.026, 0.6), (joinAt, 0.6), (m(148.896), 0.6), (m(169.051), 0.4), (m(183.616), 0.6), (m(188.261), 0.8), (m(200.591), 0.8), (m(202.461), 0.5), (m(210.516), 0.9)],
        rumbles: [(m(148.896), 2.9, 0.5), (m(151.861), 1.8, 0.4), (m(162.146), 3.2, 0.5), (m(188.261), 3.3, 0.6), (m(191.646), 3.6, 0.55)],
        musicLevel: 0.74, sfxLevel: 2.7, driven: true, overlay: overlay, haze: 0.00013, cables: false, before: before)

    // MARK: over the picture

    static func overlay(_ ui: UIBatch, _ st: TrailerStage, _ scene: TrailerScene, _ cut: TrailerCut, _ time: ShotTime) {
        let now = cut.at + Double(time.tau)
        if scene.letterbox && scene.name != "hero" { pips(ui, at: filmingBefore ? 0 : now) }
        if let mk = st.values["mk"], let mech = st.game.mech(st.mechIDs["m"]) {
            // Which mark it is at.
            let W = Trailer.ui.x, y = Trailer.ui.y * 0.79
            let k = Int(mk)
            TrailerTitles.spaced(ui, mech.spec.name, x: W * 0.5, y: y, size: 58, tracking: 0.14, color: float4(1, 1, 1, 1))
            for i in 1...3 {
                let x = W * 0.5 + (Float(i) - 2) * 120
                let on = i <= k
                ui.rect(x - 52, y + 72, 104, 6, on ? TrailerTitles.gold : float4(1, 1, 1, 0.25))
                ui.text(Mech.markNames[i], x, y + 82, size: 19, color: on ? TrailerTitles.gold : float4(1, 1, 1, 0.4), align: .center)
            }
        }
        if scene.wipe != nil || filmingBefore {
            let W = Trailer.ui.x, y = Trailer.ui.y - TrailerTitles.barHeight - 70
            if filmingBefore {
                ui.rect(40, y, 5, 44, TrailerTitles.gold)
                ui.text("BEFORE", 58, y + 2, size: 38, color: float4(1, 1, 1, 1))
            } else {
                ui.text("AFTER", W - 58, y + 2, size: 38, color: float4(1, 1, 1, 1), align: .right)
                ui.rect(W - 45, y, 5, 44, TrailerTitles.gold)
            }
        }
    }

    /// The streak, in the bar along the top: a mark for each of the twenty.
    private static func pips(_ ui: UIBatch, at now: Double) {
        var n = 0, since: Float = 9
        for (t, v) in streaks where now >= t {
            n = v
            since = Float(now - t)
        }
        guard now >= 11.026 || filmingBefore else { return }
        let w: Float = 24, gap: Float = 6, h: Float = 13
        let total = w * 20 + gap * 19
        let x0 = (Trailer.ui.x - total) / 2, y = TrailerTitles.barHeight * 0.5 - h * 0.5 + 4
        // Back from the tide, it is blue.
        let tide = now >= m(184.586)
        let on = tide ? HUD.tideBlue : HUD.killstreakOrange
        for i in 0..<20 {
            let x = x0 + Float(i) * (w + gap)
            let lit = i < n
            let fresh = lit && i == n - 1 ? saturate(1 - since / 0.35) : 0
            let g = 3 * fresh
            ui.rect(x - g, y - g, w + 2 * g, h + 2 * g, lit ? mix(on, float4(1, 1, 1, 1), t: fresh) : float4(1, 1, 1, 0.16))
        }
        // The tidemark.
        let tx = x0 + 15 * (w + gap) - gap / 2
        ui.rect(tx - 1, y - 8, 2, h + 16, HUD.tideBlue)
        ui.text("STREAK", x0 - 18, y - 4, size: 18, color: float4(1, 1, 1, 0.7), align: .right)
        let pop = saturate(1 - since / 0.3)
        ui.text("\(n)", x0 + total + 18, y - 9 - 4 * pop, size: 28 + 8 * pop, color: n == 0 ? float4(1, 1, 1, 0.6) : on)
    }
    private static func mix(_ a: float4, _ b: float4, t: Float) -> float4 { a + (b - a) * t }

    // MARK: as it was

    private static var filmingBefore = false

    /// The two views as they are with the city whole, as long as the shots that end on them, each frame from the same place.
    static func before(_ st: TrailerStage, _ out: URL, _ fps: Int) {
        filmingBefore = true
        defer { filmingBefore = false }
        for (name, scene) in [("city", "city_wipe"), ("street", "street_wipe")] {
            guard let i = cuts.firstIndex(where: { $0.scene == scene }) else { continue }
            let end = i + 1 < cuts.count ? cuts[i + 1].at : program.end
            let length = Float(end - cuts[i].at), frames = Int((length * Float(fps)).rounded()) + 1
            guard let movie = TrailerMovie(url: out.appendingPathComponent("before_\(name).mov"), width: Trailer.width, height: Trailer.height, fps: fps) else { return }
            let began = CACurrentMediaTime()
            st.shot = ShotInfo(name: scene, length: length, clock: [0], fps: Float(fps), hits: [])
            st.clear()
            let view = TrailerScene(name: scene, setup: { _ in }, camera: { st, time in name == "city" ? KillstreakScenes.cityCam(time.u) : KillstreakScenes.streetCam(st, time.u) })
            for k in 0..<frames {
                let time = ShotTime(t: 0, u: Float(k) / (length * Float(fps)), tau: Float(k) / Float(fps), length: length)
                st.draw(view, cut: TrailerCut(scene, cuts[i].at), time: time, frameDt: 1 / Float(fps), firstOfShot: k == 0)
                movie.append(st.renderer, frame: k)
            }
            movie.finish()
            print(String(format: "  before: %@, %d frames (%.0f s)", name, frames, CACurrentMediaTime() - began))
        }
        st.presenter.directedCamera = nil
    }

    // MARK: a real match

    static func match(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let minutes = RoyaleSim.arg("--minutes").flatMap(Int.init) ?? 10
        let squads = RoyaleSim.arg("--squads").flatMap(Int.init) ?? 6
        let map = GameMap(id: .austinKillstreak)
        let items = MapBuilder.buildGeometry(map: map, renderer: renderer)
        let game = Game(map: map)
        simRandom.state = 8
        game.playerAutopilot = true
        game.setupRoyale(player: CharacterRoster.fallback, size: 3, players: squads * 3, seed: 31, skill: 0.8)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: items)
        let frame = RenderFrame()
        guard let r = game.royale, let k = r.killstreak, let s = map.city?.structure, let ws = renderer.worldStream else { return }
        let waitStart = Date()
        while map.world.shots == nil && Date().timeIntervalSince(waitStart) < 90 { Thread.sleep(forTimeInterval: 0.05) }
        let towers = s.buildings.indices.filter { s.buildings[$0].tower }
        let houses = s.buildings.indices.filter { !s.buildings[$0].tower && !s.buildings[$0].piece && !s.buildings[$0].bridge }
        let views: [(String, float3, float3, Float)] = [
            ("south", float3(-60, 210, 620), float3(0, 60, -100), 45),
            ("east", float3(620, 190, 60), float3(0, 50, -120), 45),
            ("northwest", float3(-420, 170, -620), float3(0, 50, -120), 45),
            ("top", float3(0, 620, 120), float3(0, 0, -120), 55),
        ]
        func snap(_ tag: String) {
            for (name, eye, at, fov) in views {
                presenter.directedCamera = DirectedCamera(eye: eye, target: at, fov: fov)
                var calm = 0
                for _ in 0..<900 {
                    presenter.buildFrame(frame, dt: 0)
                    renderer.ui.begin(size: float2(1600, 900))
                    guard let cb = renderer.render(frame: frame, width: 1280, height: 720) else { return }
                    cb.commit()
                    cb.waitUntilCompleted()
                    if ws.isSettled && ws.stats.fallbacks == 0 { calm += 1 } else { calm = 0 }
                    if calm >= 4 { break }
                    Thread.sleep(forTimeInterval: 0.002)
                }
                renderer.savePNG(to: "\(directory)/\(name)_\(tag).png")
            }
        }
        snap("00")
        for minute in 1...minutes {
            for _ in 0..<3600 where k.winner == nil { game.update(dt: 1 / 60, playerCmd: nil) }
            let down = map.world.damage.current.down
            func gone(_ b: Int) -> Float {
                let p = s.buildings[b].parts.dropFirst()
                return p.isEmpty ? 0 : Float(p.filter { down.contains($0) }.count) / Float(p.count)
            }
            let tg = towers.map(gone), hg = houses.map(gone)
            print(String(format: "minute %d: streaks %@ best %@; towers %d hurt, %d half down; buildings %d hurt, %d half down; %d parts; %d cars", minute,
                         "\(k.streak)", "\(k.best)", tg.filter { $0 > 0 }.count, tg.filter { $0 > 0.5 }.count, hg.filter { $0 > 0 }.count,
                         hg.filter { $0 > 0.5 }.count, down.count, map.world.damage.current.wrecks.count))
            if minute % 2 == 0 || k.winner != nil { snap(String(format: "%02d", minute)) }
            if let w = k.winner { print("squad \(w) wins"); break }
        }
    }
}
