import AVFoundation
import Foundation
import Metal
import QuartzCore
import simd

/// The gameplay trailer, rendered without a window, cut to the drop-ship music.
///
/// `--trailer <dir> [--fps 60] [--only a,b]`: the whole trailer, 1920x1080, into `<dir>/slipstream_trailer.mp4`
/// (H.264, AAC). The video goes into the encoder a frame at a time; the game's own sounds are rendered offline as it
/// plays (`AudioSystem(offline:)`) and mixed under the music. `<dir>/video.mov` and `<dir>/sfx.wav` are kept so
/// `--trailer-mux <dir>` can mix and mux the sound again without rendering anything.
/// `--trailer-stills <dir> [--only a,b]`: one still per shot of the edit, to review it fast.
///
/// The edit (`TrailerEdit`) is a list of cuts on the music's hits, each naming a scene (`TrailerScenes`): what is set up,
/// who does what, where the camera is and how fast the game runs through it. A new shot is a new scene and a line in
/// the edit.
enum Trailer {
    static let width = 1920
    static let height = 1080
    /// The UI is laid out in this many logical pixels, as in the game.
    static let ui = float2(1600, 900)
    /// `TRAILER_DEBUG=1`: where the first of the cast is, frame by frame, to set shots up by.
    static let debug = ProcessInfo.processInfo.environment["TRAILER_DEBUG"] != nil

    /// What is being made: the trailer, or another film made the same way (`KillstreakFilm`).
    static var program = TrailerProgram.trailer

    static func run(directory: String, stills: Bool) {
        let program = Trailer.program
        let fps = RoyaleSim.arg("--fps").flatMap(Int.init) ?? 60
        let only = RoyaleSim.arg("--only").map { Set($0.split(separator: ",").map(String.init)) }
        let out = URL(fileURLWithPath: directory)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        guard let stage = TrailerStage(program.map) else {
            print("trailer: no Metal device")
            return
        }
        let scenes = Dictionary(uniqueKeysWithValues: program.scenes.map { ($0.name, $0) })
        let edit = program.cuts
        for c in edit where scenes[c.scene] == nil { print("trailer: no scene called \(c.scene)") }
        let start = program.start, end = program.end
        func frameAt(_ music: Double) -> Int { Int(((music - start) * Double(fps)).rounded()) }
        let total = frameAt(end)
        print(String(format: "trailer: %d cuts, %.1f s of the music from %.2f s, %d frames at %d fps%@", edit.count, end - start, start, total, fps,
                     stills ? ", stills only" : ""))

        var movie: TrailerMovie?
        if !stills {
            movie = TrailerMovie(url: out.appendingPathComponent("video.mov"), width: width, height: height, fps: fps)
            if movie == nil { print("trailer: couldn't start the video"); return }
        }
        let audio = AudioSystem(offline: true)
        var sfxL: [Float] = [], sfxR: [Float] = []
        let samplesPerFrame = Int((AudioSystem.sampleRate / Double(fps)).rounded())
        let began = CACurrentMediaTime()
        var rendered = 0
        if !stills, edit.contains(where: { c in scenes[c.scene]?.wipe != nil && (only == nil || only!.contains(c.scene)) }) {
            program.before?(stage, out, fps)
        }

        for (ci, cut) in edit.enumerated() {
            guard let scene = scenes[cut.scene] else { continue }
            let f0 = frameAt(cut.at), f1 = ci + 1 < edit.count ? frameAt(edit[ci + 1].at) : total
            let frames = f1 - f0
            guard frames > 0 else { continue }
            let wanted = only == nil || only!.contains(cut.scene) || only!.contains(String(ci + 1))
            if !wanted {
                // Skipped in a partial render: silence and black, so the rest stays in time.
                if let movie {
                    for k in 0..<frames {
                        stage.blank()
                        movie.append(stage.renderer, frame: f0 + k)
                    }
                }
                sfxL += [Float](repeating: 0, count: frames * samplesPerFrame)
                sfxR += [Float](repeating: 0, count: frames * samplesPerFrame)
                continue
            }
            let length = Float(frames) / Float(fps)
            // Game time at each frame of the shot: slow motion is the game stepped in smaller steps.
            var clock = [Float](repeating: 0, count: frames + 1)
            for k in 0..<frames {
                clock[k + 1] = clock[k] + scene.speed(Float(k) / Float(frames)) / Float(fps)
            }
            let hits = TrailerMusic.hits.filter { $0.strength >= 0.9 }.compactMap { program.filmTime(ofMusic: $0.time) }
                .filter { $0 >= cut.at && $0 < cut.at + Double(length) }.map { Float($0 - cut.at) }
            stage.shot = ShotInfo(name: scene.name, length: length, clock: clock, fps: Float(fps), hits: hits)
            stage.take = cut.take
            let t0 = CACurrentMediaTime()
            stage.clear(keepingEffects: scene.carriesOn)
            scene.setup(stage)
            // Played ahead of the first frame, silently.
            stage.game.onSound = nil
            stage.listening = false
            var t: Float = -scene.preroll
            while t < -1e-4 {
                let dt = Swift.min(1 / 60, -t)
                scene.direct(stage, t)
                stage.step(dt)
                stage.presenter.buildFrame(stage.frame, dt: dt)
                t += dt
            }
            let hud = scene.hud
            stage.listening = !stills
            stage.game.onSound = { e in
                if let e = Trailer.heard(e, hud: hud) { audio.handle(e) }
            }
            let stillAt = Swift.min(frames - 1, Int(Float(frames) * scene.still))
            // Over part of the picture, frames filmed before (`TrailerProgram.before`).
            let under = stills ? nil : scene.wipe.flatMap { MovieFrames(url: out.appendingPathComponent("before_\($0.before).mov")) }
            var gameT: Float = 0
            for k in 0..<frames {
                stage.now = Double(f0 + k) / Double(fps)
                let u = Float(k) / Float(frames)
                let time = ShotTime(t: gameT, u: u, tau: Float(k) / Float(fps), length: length)
                let fdt = scene.speed(u) / Float(fps)
                let capture = !stills || k == stillAt
                if capture {
                    stage.draw(scene, cut: cut, time: time, frameDt: fdt, firstOfShot: k == 0 || stills)
                    if let movie {
                        if let under, let wipe = scene.wipe { movie.patch = under.next().map { b in { p in MovieFrames.lay(b, over: p, to: wipe.edge(time)) } } }
                        movie.append(stage.renderer, frame: f0 + k)
                        movie.patch = nil
                    } else {
                        let name = String(format: "%02d_%@.jpg", ci + 1, cut.scene)
                        stage.renderer.savePNG(to: out.appendingPathComponent(name).path)
                        print("  saved \(name)")
                    }
                    rendered += 1
                } else {
                    stage.presenter.buildFrame(stage.frame, dt: fdt)
                }
                if stills && k >= stillAt { break }
                // The game, on to the next frame.
                var left = fdt
                while left > 1e-6 {
                    let dt = Swift.min(left, 1 / 60)
                    scene.direct(stage, gameT)
                    stage.step(dt)
                    gameT += dt
                    left -= dt
                }
                stage.settleEffects(screenDt: 1 / Float(fps))
                if Trailer.debug && k % 6 == 0 {
                    let p = stage.cast(0)
                    print(String(format: "    t %.2f  pos (%.1f %.1f %.1f) vel (%.1f %.1f %.1f) ground %d hook %@ cam (%.1f %.1f %.1f)", gameT, p.pos.x, p.pos.y, p.pos.z,
                                 p.vel.x, p.vel.y, p.vel.z, p.onGround ? 1 : 0, "\(p.motion.hook)", stage.frame.eye.x, stage.frame.eye.y, stage.frame.eye.z))
                }
                if !stills {
                    let eye = stage.frame.eye
                    audio.setListener(position: eye, forward: viewForward(yaw: stage.frame.yaw, pitch: stage.frame.pitch), dt: 1 / Float(fps))
                    let amb = scene.ambience(stage, time)
                    audio.setMovementLoops(wind: amb.wind, zip: 0, slide: 0, dt: 1 / Float(fps))
                    audio.setDropship(aboard: false, ship: amb.ship, dt: 1 / Float(fps))
                    // The mechs' held loops (a SYLVARA's jets holding it up; in a HUD shot from a cockpit, its hum), as
                    // in the game (`GameView`).
                    let mech = stage.game.mechAmbience(dt: fdt)
                    audio.setMechAmbience(hud ? mech : mech.outside, dt: 1 / Float(fps))
                    let s = audio.renderStereo(seconds: 1 / Double(fps))
                    let gain = scene.sound
                    var l = s.left, r = s.right
                    if l.count != samplesPerFrame {
                        l = Array((l + [Float](repeating: 0, count: samplesPerFrame)).prefix(samplesPerFrame))
                        r = Array((r + [Float](repeating: 0, count: samplesPerFrame)).prefix(samplesPerFrame))
                    }
                    sfxL += l.map { $0 * gain }
                    sfxR += r.map { $0 * gain }
                }
            }
            print(String(format: "  %2d %-22@ %5.2f s  %4d frames  (%.1f s to render)", ci + 1, cut.scene as NSString, length, frames, CACurrentMediaTime() - t0))
        }
        stage.presenter.directedCamera = nil
        guard let movie else {
            print(String(format: "trailer: %d stills in %.0f s", rendered, CACurrentMediaTime() - began))
            return
        }
        movie.finish()
        let cues = stage.cues.map { String(format: "%.4f %@ %.3f", $0.time, $0.kind, $0.strength) }.joined(separator: "\n")
        try? cues.write(to: out.appendingPathComponent("cues.txt"), atomically: true, encoding: .utf8)
        AudioSystemWAV.write(left: sfxL, right: sfxR, rate: AudioSystem.sampleRate, float: true, to: out.appendingPathComponent("sfx.wav"))
        print(String(format: "trailer: %d frames rendered in %.0f s", rendered, CACurrentMediaTime() - began))
        mux(directory: directory, fps: fps)
    }

    /// Mixes the music, the game's sounds and the trailer's own hits, and puts them with the video.
    static func mux(directory: String, fps: Int? = nil) {
        let out = URL(fileURLWithPath: directory)
        let video = out.appendingPathComponent("video.mov")
        let mixed = out.appendingPathComponent("mix.wav")
        let final = out.appendingPathComponent("\(program.file).mp4")
        guard TrailerSound.mix(sfx: out.appendingPathComponent("sfx.wav"), cues: out.appendingPathComponent("cues.txt"), to: mixed) else {
            print("trailer: couldn't mix the sound")
            return
        }
        if TrailerMovie.mux(video: video, audio: mixed, to: final) {
            print("trailer: \(final.path)")
        } else {
            print("trailer: couldn't put the sound with the video")
        }
    }

    /// What of the game's sounds a shot keeps. Away from the HUD nobody is "you": everything heard in the world (shots,
    /// steps, the mechs' feet, guns, jets and blades) is placed where it happens (`GameSound.outside`), and the HUD's
    /// own beeps and the cockpit's alarms go.
    static func heard(_ e: GameSound, hud: Bool) -> GameSound? {
        if hud { return e }
        return e.position == nil ? nil : e.outside
    }
}

extension GameSound {
    /// The same sound heard by a camera that is nobody's (a film's): placed where it happens, none of it the
    /// listener's own. Sounds with no place in the world are left as they are.
    var outside: GameSound {
        switch self {
        case let .shot(k, p, _): return .shot(k, p, own: false)
        case let .step(p, on, _): return .step(p, on: on, own: false)
        case let .move(m, p, _): return .move(m, p, own: false)
        case let .plasma(p, _): return .plasma(p, own: false)
        case let .katana(k, p, _): return .katana(k, p, own: false)
        case let .knife(k, p, _): return .knife(k, p, own: false)
        case let .mechDash(p, _): return .mechDash(p, own: false)
        case let .sylvaraJet(p, _, burst): return .sylvaraJet(p, own: false, burst: burst)
        case let .mechCannon(p, _): return .mechCannon(p, own: false)
        case let .sniperCharge(p, _): return .sniperCharge(p, own: false)
        case let .sniperShot(p, _): return .sniperShot(p, own: false)
        case let .mechStep(p, kind, foot, strength, _): return .mechStep(p, kind: kind, foot: foot, strength: strength, own: false)
        case let .mechLand(p, kind, strength, _): return .mechLand(p, kind: kind, strength: strength, own: false)
        case let .mechRocket(p, _): return .mechRocket(p, own: false)
        case let .mechSwing(p, _): return .mechSwing(p, own: false)
        case let .mechStrike(p, punch, _): return .mechStrike(p, punch: punch, own: false)
        case let .mechKneel(p, kind, rising, _): return .mechKneel(p, kind: kind, rising: rising, own: false)
        default: return self
        }
    }
}

extension MechAmbience {
    /// The held loops as a camera that is nobody's hears them: no cockpit, and no SYLVARA's jets the listener's own.
    var outside: MechAmbience {
        MechAmbience(cockpit: nil, jets: jets.map { j in
            var j = j
            j.own = false
            return j
        })
    }
}

/// Where in a shot a frame is: `t` seconds of game time since its first frame, `u` from 0 to 1 through it on screen,
/// `tau` seconds of it on screen, and how long it is on screen.
struct ShotTime {
    var t: Float
    var u: Float
    var tau: Float
    var length: Float
}

/// The shot being rendered: how long it is on screen, the game time at each of its frames, and where the music's
/// strong hits fall in it (screen seconds from its start).
struct ShotInfo {
    var name = ""
    var length: Float = 1
    var clock: [Float] = [0]
    var fps: Float = 60
    var hits: [Float] = []

    /// Game seconds into the shot at `tau` screen seconds into it.
    func gameTime(at tau: Float) -> Float {
        let x = simd_clamp(tau * fps, 0, Float(clock.count - 1))
        let i = Swift.min(Int(x), clock.count - 2)
        guard i >= 0 else { return 0 }
        return clock[i] + (clock[i + 1] - clock[i]) * (x - Float(i))
    }
    /// Game seconds the whole shot lasts.
    var gameLength: Float { clock.last ?? 0 }
}

/// One scene the edit can cut to. `setup` places everything; `direct` is called before each step of the game with the
/// game time into the shot (negative during `preroll`); `camera` places the camera each frame (nil: the game's own
/// view, with the HUD when `hud`); `speed` is game seconds per screen second through the shot (slow motion under 1).
struct TrailerScene {
    var name: String
    var setup: (TrailerStage) -> Void
    var direct: (TrailerStage, Float) -> Void = { _, _ in }
    var camera: ((TrailerStage, ShotTime) -> DirectedCamera)?
    var hud = false
    var speed: (Float) -> Float = { _ in 1 }
    /// How loud its game sounds are in the mix.
    var sound: Float = 1
    /// The wind's loop, 0 to 1, and where the drop ship's engines are heard from.
    var ambience: (TrailerStage, ShotTime) -> (wind: Float, ship: float3?) = { _, _ in (0, nil) }
    /// Game seconds played before the first frame, so it opens on something already moving.
    var preroll: Float = 0
    /// Where in the shot the still for review is taken, 0 to 1.
    var still: Float = 0.5
    /// Letterboxed, as a cinematic shot is; the gameplay shots with the HUD are full frame.
    var letterbox = true
    /// What was smoking, burning and falling in the shot before goes on in this one.
    var carriesOn = false
    /// Left of `edge` (a share of the picture's width), the same view as it was before: frames filmed at the start into
    /// `before_<before>.mov`.
    var wipe: (before: String, edge: (ShotTime) -> Float)?
}

/// A film made by the trailer's means: the map it is on, its cuts and scenes, and the music under it.
struct TrailerProgram {
    /// The finished film's name, without its extension.
    var file: String
    var map: MapID
    /// When it starts and ends, on the clock its cuts are on.
    var start: Double, end: Double
    var cuts: [TrailerCut]
    var scenes: [TrailerScene]
    /// The music: stretches of the recording (from, for how long), each at its time on the cuts' clock.
    var music: [(at: Double, from: Double, length: Double)]
    /// Deep hits under the titles and the end card: when, and how hard.
    var booms: [(Double, Float)]
    /// Buildings heard coming down: when, for how long, and how loud.
    var rumbles: [(at: Double, length: Double, level: Float)] = []
    /// How loud the music and the game's sounds are in the mix; `driven`, the game's are pushed up until their loudest
    /// are rounded off, so the quiet ones are heard over the music.
    var musicLevel = TrailerEdit.musicLevel, sfxLevel = TrailerEdit.sfxLevel, driven = false
    /// Drawn over every picture: the frame's cut, and where in it.
    var overlay: ((UIBatch, TrailerStage, TrailerScene, TrailerCut, ShotTime) -> Void)?
    /// How thick the haze is, if not the map's own; and whether the ziplines' cables are in the picture.
    var haze: Float? = nil
    var cables = true
    /// Filmed before the first cut, while the city is whole.
    var before: ((TrailerStage, URL, Int) -> Void)?

    /// When something in the recording is heard in the film, if it is.
    func filmTime(ofMusic t: Double) -> Double? {
        music.first { t >= $0.from && t < $0.from + $0.length }.map { $0.at + t - $0.from }
    }

    static let trailer = TrailerProgram(file: "slipstream_trailer", map: .austin, start: TrailerEdit.musicStart, end: TrailerEdit.musicEnd,
                                        cuts: TrailerEdit.cuts, scenes: TrailerScenes.all,
                                        music: [(TrailerEdit.musicStart, TrailerEdit.musicStart, TrailerEdit.musicEnd - TrailerEdit.musicStart)],
                                        booms: TrailerEdit.booms)
}

/// Everything the scenes play with: one royale on Big Austin, kept for the whole trailer, its people put where each
/// shot wants them.
final class TrailerStage {
    let renderer: Renderer
    let map: GameMap
    let game: Game
    let presenter: Presenter
    let hud: HUD
    let frame = RenderFrame()
    /// The buy station's menu, for the shots at one.
    let buyCenter: BuyCenter
    /// The menu's row the pointer is on (its shop code), and a click on it this frame.
    var buyPointing: Int?
    var buyClick = false
    /// Or the part of the menu it is on, by its name there.
    var buyArea: String?
    var shot = ShotInfo()
    /// Each soldier's input for this step, by id: those not in it are left to themselves.
    var commands: [Int: UserCmd] = [:]
    /// The camera's shake (0 to about 1) and a white flash over the picture, both dying away on screen.
    var shake: Float = 0
    var flash: Float = 0
    /// Anything a scene wants to keep between its setup and its frames.
    var marks: [String: float3] = [:]
    var values: [String: Float] = [:]
    var mechIDs: [String: Int] = [:]
    var soldierIDs: [String: Int] = [:]
    /// Which take of its scene the shot is (`TrailerCut.take`).
    var take = 0
    /// Rockets and grenades going off are made bigger than the game makes them, unless a scene says not.
    var boostBlasts = true
    /// Seconds into the trailer of the frame being made, and the sounds the game has none of that the mix adds there:
    /// a mech's feet, a rocket leaving, the thrusters, a hit (`TrailerSound`).
    var now: Double = 0
    var cues: [(time: Double, kind: String, strength: Float)] = []
    /// Off while a shot is played ahead of its first frame: nothing then is heard.
    var listening = false
    private var dashing: [Int: Bool] = [:]

    var world: World { game.world }
    var r: RoyaleState { game.royale! }
    var me: Soldier { game.player! }

    init?(_ id: MapID = .austin) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return nil }
        self.renderer = renderer
        map = GameMap(id: id)
        if let haze = Trailer.program.haze { map.environment.fogDensity = haze }
        if !Trailer.program.cables, let city = map.city {
            // (Put out of sight, rather than taken out: what they are strung from knows them by their numbers.)
            for i in city.beams.indices where city.beams[i].walk == .cable {
                city.beams[i].a = float3(0, -300, 0)
                city.beams[i].b = float3(0, -300.1, 0)
                city.beams[i].radius = 0.001
            }
        }
        let items = MapBuilder.buildGeometry(map: map, renderer: renderer)
        // What bullets meet is made in the background; destruction needs it.
        let waited = Date()
        while map.world.shots == nil && Date().timeIntervalSince(waited) < 90 { Thread.sleep(forTimeInterval: 0.05) }
        game = Game(map: map)
        simRandom.state = 11
        game.setupRoyale(player: CharacterRoster.fallback, squads: 8, size: 3, seed: 11, pace: 1)
        presenter = Presenter(game: game, renderer: renderer, staticItems: items)
        hud = HUD(game: game)
        hud.inputName = { InputCode.label(ControlSettings().keyboardCode($0)) }
        let picture = MapPicture.make(device: renderer.device, game: game)
        hud.mapPicture = { picture }
        buyCenter = BuyCenter(game: game, hud: hud, presenter: presenter, renderer: renderer)
        game.directedCommand = { [unowned self] s in self.commands[s.id] }
        // The car and the wall the destruction shots use, picked before any shot has touched the city.
        if id == .austin {
            _ = carPlan()
            _ = wallPlan()
        }
    }

    // MARK: setting the stage

    /// Before every shot: nobody on the map, nothing flying or burning, the ring out of the way, the ship gone.
    func clear(keepingEffects: Bool = false) {
        simRandom.state = 11 &+ UInt64(shot.name.utf8.reduce(0) { $0 &* 31 &+ Int($1) } & 0xffff)
        commands.removeAll()
        boostBlasts = true
        marks.removeAll()
        values.removeAll()
        mechIDs.removeAll()
        soldierIDs.removeAll()
        shake = 0
        flash = 0
        game.mechs.removeAll()
        game.projectiles.removeAll()
        if !keepingEffects { game.effects.clear() }
        game.thrownGrenades.removeAll()
        game.killFeed.removeAll()
        game.moneyToasts.removeAll()
        game.royaleNotice = nil
        game.shake = 0
        game.hitMarker = 0
        r.phase = .live
        r.shipT = 1
        // The ring: nowhere near, and held where the HUD says it closes in a minute and a half.
        r.pace = 1
        r.stage = 0
        r.shrinking = false
        if let first = r.stages.first {
            r.stageT = first.wait - 92
            r.radius = 8000
            r.nextRadius = 8000
        }
        if let k = r.killstreak {
            k.opening = 0
            k.back.removeAll()
            k.regrouping.removeAll()
            k.winner = nil
            r.phase = .live
            r.winnerSquad = nil
            game.matchOver = false
            game.phase = .live
            game.banner = ""
        }
        presenter.ringGlow = 1
        for s in game.soldiers { offstage(s) }
        presenter.directedCamera = nil
        hud.showBuy = false
        hud.showScoreboard = false
        buyPointing = nil
        buyClick = false
        buyArea = nil
        buyCenter.sync(open: false, dt: 0)
        buyCenter.mouse = float2(-1, -1)
        presenter.showcases = []
        presenter.modelShowcases = []
        presenter.mechShowcases = []
        presenter.suitShowcases = []
    }

    /// Out of the picture: aboard a ship nobody sees, far off, where nothing finds them.
    func offstage(_ s: Soldier) {
        s.kit = RoyaleKit()
        s.kit.aboard = true
        s.alive = true
        s.health = 100
        s.brain = nil
        s.mechID = nil
        s.pos = float3(6000, -400, 6000 + Float(s.id) * 3)
        s.vel = .zero
        s.lockMech = nil
        s.lockT = 0
    }

    /// On the ground at `p` (its height found), facing `yaw`, with a gun in hand and plenty to fire.
    @discardableResult
    func onstage(_ s: Soldier, at p: float3, yaw: Float, gun: WeaponKind? = .rifle) -> Soldier {
        s.kit = RoyaleKit()
        s.kit.aboard = false
        for i in s.kit.ammo.indices { s.kit.ammo[i] = 900 }
        s.kit.plate = 2
        s.kit.shield = 50
        s.alive = true
        s.health = 100
        s.brain = nil
        s.mechID = nil
        s.pos = float3(p.x, ground(p), p.z)
        s.vel = .zero
        s.onGround = true
        s.motion = Motion()
        s.yaw = yaw
        s.pitch = 0
        s.crouch = 0
        s.hurtFlash = 0
        s.lastHitFrom = nil
        s.blind = 0
        s.deaf = 0
        s.grenadeInHand = 0
        s.throwT = 0
        s.lockMech = nil
        s.lockT = 0
        s.anim.reset()
        if let g = gun {
            s.equip(g, mag: WeaponDef.def(g).magazine, reserve: 900)
            s.drawT = 0
        }
        return s
    }

    /// The height of the ground (or what stands on it) under a point, from a little above it.
    func ground(_ p: float3) -> Float {
        let base = world.terrain?.height(p.x, p.z) ?? 0
        return world.groundHeight(at: float3(p.x, Swift.max(p.y, base) + 2, p.z), radius: 0.2)
    }

    func at(_ x: Float, _ z: Float, up: Float = 0) -> float3 {
        let base = world.terrain?.height(x, z) ?? 0
        return float3(x, world.groundHeight(at: float3(x, base + 2, z), radius: 0.2) + up, z)
    }

    /// The soldiers a shot can cast: the player's squad first, then the others', never the map's own people.
    func cast(_ i: Int) -> Soldier { game.soldiers.filter { !$0.npc }[i] }
    func local(_ i: Int) -> Soldier { game.soldiers.filter { $0.npc }[i] }

    /// A mech standing at `p` (or falling to it), facing `yaw`, everything bought.
    @discardableResult
    func mech(at p: float3, yaw: Float, squad: Int, owner: Int, features: Mech.Features = .all, dropping: Bool = false, kind: Mech.Kind = .standard) -> Mech {
        game.mechSerial += 1
        let m = Mech(id: game.mechSerial, owner: owner, squad: squad, at: p, yaw: yaw, kind: kind)
        m.features = features
        m.health = m.maxHealth
        m.pos.y = game.mechGround(float3(p.x, ground(p) + 1, p.z))
        if !dropping { m.dropT = 0 }
        game.mechs.append(m)
        return m
    }

    /// `s` climbs into `m`, ready at once.
    func pilot(_ s: Soldier, _ m: Mech) {
        s.kit.aboard = false
        s.alive = true
        s.brain = nil
        // Climbing in turns the mech to where the pilot looks: they look where it faces.
        s.yaw = m.yaw
        s.pitch = 0
        game.boardMech(s, m)
        m.embarkT = 1
        m.useHeld = false
    }

    /// The yaw and pitch from a soldier's eye to a point.
    func aim(_ s: Soldier, at p: float3) -> (yaw: Float, pitch: Float) {
        let d = p - s.eye
        return (atan2(-d.x, -d.z), asin(simd_clamp(d.y / Swift.max(length(d), 1e-3), -1, 1)))
    }

    func command(_ s: Soldier, _ build: (inout UserCmd) -> Void) {
        var c = commands[s.id] ?? UserCmd(yaw: s.yaw, pitch: s.pitch)
        build(&c)
        commands[s.id] = c
    }

    /// One step of the game. Whatever flying went off in it goes off bigger, and shakes the camera by how near it was.
    func step(_ dt: Float) {
        let before = game.projectiles
        if let first = r.stages.first { r.stageT = first.wait - 92 }
        r.shrinking = false
        game.update(dt: dt, playerCmd: nil)
        // Sounds the game doesn't make: rockets leaving, thrusters firing.
        for p in game.projectiles where !before.contains(where: { $0.kind == p.kind && $0.shooter == p.shooter && length($0.pos + $0.vel * dt - p.pos) < 3 }) {
            cue("whoosh", (p.kind == .grenade ? 0.4 : 0.8) * nearness(p.pos, 90))
        }
        for m in game.mechs {
            let on = m.dashT > 0
            if on && dashing[m.id] != true { cue("whoosh", nearness(m.pos, 80)) }
            dashing[m.id] = on
        }
        guard boostBlasts, !before.isEmpty else { return }
        var left = game.projectiles
        for p in before {
            let next = p.pos + p.vel * dt
            if let i = left.firstIndex(where: { $0.kind == p.kind && $0.shooter == p.shooter && length($0.pos - next) < 3 }) {
                left.remove(at: i)
                continue
            }
            let at = p.pos + p.vel * dt * 0.5
            TrailerFX.fireball(self, at: at, radius: p.kind == .grenade ? 1.4 : 2.2)
            let near = saturate(1 - length(at - frame.eye) / 70)
            kick(0.25 + 0.75 * near, flash: near > 0.6 ? 0.2 : 0)
            cue("thud", 0.3 + 0.7 * near)
        }
    }

    /// A sound for the mix to add now.
    func cue(_ kind: String, _ strength: Float) {
        guard listening, strength > 0.02 else { return }
        cues.append((now, kind, strength))
    }
    /// 1 at the camera, 0 at `range` metres and beyond.
    func nearness(_ p: float3, _ range: Float) -> Float { saturate(1 - length(p - frame.eye) / range) }

    /// A kick to the camera: it shakes, and with `flash` the picture goes white for a moment.
    func kick(_ amount: Float, flash f: Float = 0) {
        shake = Swift.max(shake, amount)
        flash = Swift.max(flash, f)
    }

    func settleEffects(screenDt dt: Float) {
        shake = Swift.max(0, shake - dt * 2.2)
        flash = Swift.max(0, flash - dt * 4)
    }

    // MARK: drawing

    /// The frame: the camera, the world, the HUD or the letterbox, the title cards; the streaming world is waited for,
    /// so nothing pops in.
    func draw(_ scene: TrailerScene, cut: TrailerCut, time: ShotTime, frameDt: Float, firstOfShot: Bool) {
        if let cam = scene.camera {
            var c = cam(self, time)
            if shake > 0 {
                // Turned a little this way and that, quickly, and pushed about.
                let k = shake * shake
                let tt = game.time * 1.0 + time.tau
                let n = float3(sin(tt * 37.1) + 0.6 * sin(tt * 71.3 + 1.7), sin(tt * 43.7 + 0.4) + 0.6 * sin(tt * 67.9 + 2.9), sin(tt * 29.3 + 2.1))
                let fwd = normalize(c.target - c.eye), side = normalize(cross(fwd, float3(0, 1, 0))), up = cross(side, fwd)
                let dist = length(c.target - c.eye)
                c.target += (side * n.x + up * n.y) * dist * 0.022 * k
                c.eye += (side * n.y + up * n.x) * 0.25 * k
                c.roll += n.z * 0.03 * k
            }
            c.flash = float4(1, 0.97, 0.92, Swift.min(1, flash))
            // The shots' heights were set on flat ground: never under a hill.
            c.eye.y = Swift.max(c.eye.y, ground(c.eye) + 0.6)
            presenter.directedCamera = c
        } else {
            presenter.directedCamera = nil
        }
        if hud.showBuy {
            buyCenter.sync(open: true, dt: 1 / shot.fps)
            if let area = buyArea ?? buyPointing.map({ "supply \($0)" }), let r = buyCenter.rects[area] { buyCenter.mouse = float2(r.x + r.z * 0.6, r.y + r.w * 0.55) }
            buyCenter.clicked = buyClick
            buyClick = false
            presenter.showcases = buyCenter.showcases()
            presenter.modelShowcases = buyCenter.modelShowcases()
            presenter.mechShowcases = buyCenter.mechShowcases()
            presenter.suitShowcases = buyCenter.suitShowcases()
        }
        presenter.buildFrame(frame, dt: frameDt)
        if scene.camera == nil && flash > 0 { frame.flash = float4(1, 0.97, 0.92, Swift.min(1, flash)) }
        let ui = renderer.ui
        ui.begin(size: Trailer.ui)
        if scene.hud { hud.draw(ui, dt: frameDt, cameraYaw: frame.yaw) }
        if hud.showBuy { buyCenter.draw(ui) }
        if scene.letterbox { TrailerTitles.letterbox(ui) }
        Trailer.program.overlay?(ui, self, scene, cut, time)
        TrailerTitles.draw(ui, cut: cut, tau: time.tau, length: time.length)
        TrailerTitles.fades(ui, music: cut.at + Double(time.tau))
        renderWaitingForStream(settle: firstOfShot)
    }

    /// A black frame, for the shots left out of a partial render.
    func blank() {
        renderer.ui.begin(size: Trailer.ui)
        renderer.ui.rect(0, 0, Trailer.ui.x, Trailer.ui.y, float4(0, 0, 0, 1))
        if let cb = renderer.render(frame: frame, width: Trailer.width, height: Trailer.height) {
            cb.commit()
            cb.waitUntilCompleted()
        }
    }

    func renderWaitingForStream(settle: Bool) {
        // On a cut the city round the new camera has to come in: a few seconds at most. Mid-shot, whatever the
        // camera has moved on to, before the frame is kept.
        let limit = settle ? 900 : 120
        var calm = 0
        for i in 0..<limit {
            if let cb = renderer.render(frame: frame, width: Trailer.width, height: Trailer.height) {
                cb.commit()
                cb.waitUntilCompleted()
            }
            guard let ws = renderer.worldStream else { return }
            if ws.isSettled && ws.stats.fallbacks == 0 { calm += 1 } else { calm = 0 }
            if calm >= (settle ? 3 : 1) { return }
            if i > 0 { Thread.sleep(forTimeInterval: 0.002) }
        }
    }
}
