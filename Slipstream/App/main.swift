import AppKit
import Metal

// Each line of a test's report goes out as it is printed, so a test that stops early still says how far it got.
setlinebuf(stdout)

let arguments = CommandLine.arguments

// `--weather <name>` (`Weather.key`: morning, midday, golden, night, overcast, rain, storm; or `own` for the map's own
// light): every match is played in it, whatever the lobby says. For testing.
if let i = arguments.firstIndex(of: "--weather"), i + 1 < arguments.count {
    let name = arguments[i + 1]
    if name == "own" {
        Weather.forced = .some(nil)
    } else if let w = Weather(key: name) {
        Weather.forced = .some(w)
    }
}

// Headless modes are used for automated checks: they need no window and exit when done.
if arguments.contains("--sign-build") {
    // Run by build.sh on the build it has just made: signs it with this Mac's update key.
    do {
        let signed = try UpdateStore.sign(Bundle.main.bundleURL, build: BuildInfo.number)
        guard signed.isValid(publicKey: BuildInfo.publicKey) else {
            print("The key on this Mac is not the one this game trusts: delete Strike/Net/UpdatePublicKey.swift and build again to start over with it.")
            exit(1)
        }
        print("Signed build \(signed.build), listing \(signed.digest.prefix(6).map { String(format: "%02x", $0) }.joined())")
        exit(0)
    } catch {
        print("Couldn't sign the build: \(error.localizedDescription)")
        exit(1)
    }
}
if let i = arguments.firstIndex(of: "--royale-shots"), i + 1 < arguments.count {
    RoyaleShots.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--zombie-shots"), i + 1 < arguments.count {
    ZombieShots.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--zombie-sound"), i + 1 < arguments.count {
    ZombieSound.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--dropship-shots"), i + 1 < arguments.count {
    DropshipShots.run(directory: arguments[i + 1])
    exit(0)
}
if arguments.contains("--map-hash") {
    MapHash.run()
    exit(0)
}
if arguments.contains("--nav-probe") {
    NavProbe.run()
    exit(0)
}
if arguments.contains("--match-bench") {
    MatchBench.run()
    exit(0)
}
if let i = arguments.firstIndex(of: "--trailer"), i + 1 < arguments.count {
    Trailer.run(directory: arguments[i + 1], stills: false)
    exit(0)
}
for (flag, stills) in [("--killstreak-film", false), ("--killstreak-film-stills", true)] {
    if let i = arguments.firstIndex(of: flag), i + 1 < arguments.count {
        Trailer.program = KillstreakFilm.program
        Trailer.run(directory: arguments[i + 1], stills: stills)
        exit(0)
    }
}
if let i = arguments.firstIndex(of: "--killstreak-film-mux"), i + 1 < arguments.count {
    Trailer.program = KillstreakFilm.program
    Trailer.mux(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--killstreak-match"), i + 1 < arguments.count {
    KillstreakFilm.match(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--trailer-stills"), i + 1 < arguments.count {
    Trailer.run(directory: arguments[i + 1], stills: true)
    exit(0)
}
if let i = arguments.firstIndex(of: "--logo-shots"), i + 1 < arguments.count {
    LogoShots.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--logo-pose"), i + 1 < arguments.count {
    exit(LogoShots.pose(to: arguments[i + 1]) ? 0 : 1)
}
if let i = arguments.firstIndex(of: "--trailer-mux"), i + 1 < arguments.count {
    Trailer.mux(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--mech-shots"), i + 1 < arguments.count {
    MechShots.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--mech-marks"), i + 1 < arguments.count {
    MarkShots.run(directory: arguments[i + 1], only: Array(arguments[(i + 2)...]))
    exit(0)
}
if let i = arguments.firstIndex(of: "--mech-gait"), i + 1 < arguments.count {
    MechGait.run(directory: arguments[i + 1])
    exit(0)
}
if arguments.contains("--street-light-test") {
    exit(StreetLightTest.run() ? 0 : 1)
}
if arguments.contains("--glass-test") {
    exit(GlassTest.run() ? 0 : 1)
}
if let i = arguments.firstIndex(of: "--glass-shots") {
    // (Without a folder it would go on to open the game.)
    guard i + 1 < arguments.count else {
        print("--glass-shots needs a folder")
        exit(64)
    }
    GlassShots.run(directory: arguments[i + 1])
    exit(0)
}
if arguments.contains("--door-test") {
    exit(DoorTest.run() ? 0 : 1)
}
if let i = arguments.firstIndex(of: "--street-light-shots") {
    // (Without a folder it would go on to open the game.)
    guard i + 1 < arguments.count else {
        print("usage: --street-light-shots <dir>")
        exit(1)
    }
    StreetLightShots.run(directory: arguments[i + 1])
    exit(0)
}
if arguments.contains("--comms-test") {
    exit(CommsTest.run() ? 0 : 1)
}
// The always-on server (`DedicatedServer`): no window, hosts until stopped. Started by the login agent
// (`Tools/water-server`), which looks for this flag in the game before running it, so an older game is never opened by it.
if arguments.contains("--dedicated-server") {
    DedicatedServer.run()
}
if arguments.contains("--server-test") {
    exit(DedicatedServerTest.run() ? 0 : 1)
}
if arguments.contains("--diagnostics-test") {
    exit(DiagnosticsTest.run() ? 0 : 1)
}
if let i = arguments.firstIndex(of: "--day-shots"), i + 1 < arguments.count {
    DayShots.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--pixel-report"), i + 1 < arguments.count {
    PixelReport.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--sight-shots"), i + 1 < arguments.count {
    SightShots.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--laser-shots"), i + 1 < arguments.count {
    LaserShots.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--reload-shots"), i + 1 < arguments.count {
    ReloadShots.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--katana-shots"), i + 1 < arguments.count {
    KatanaShots.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--barrel-shots"), i + 1 < arguments.count {
    BarrelShots.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--comms-shots"), i + 1 < arguments.count {
    CommsShots.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--digital-shots"), i + 1 < arguments.count {
    DigitalShots.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--smoke-shots"), i + 1 < arguments.count {
    SmokeShots.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--fal-shots"), i + 1 < arguments.count {
    FalShots.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--sylvara-cockpit-shots"), i + 1 < arguments.count {
    SylvaraCockpitShots.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--raijin-cockpit-shots"), i + 1 < arguments.count {
    RaijinCockpitShots.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--seeker-cockpit-shots"), i + 1 < arguments.count {
    SeekerCockpitShots.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--anvil-cockpit-shots"), i + 1 < arguments.count {
    AnvilCockpitShots.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--seat-views"), i + 1 < arguments.count {
    SeatViews.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--mech-look-shots"), i + 1 < arguments.count {
    MechLookShots.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--cockpit-shots"), i + 1 < arguments.count {
    CockpitShots.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--phasm-cockpit-shots"), i + 1 < arguments.count {
    PhasmCockpitShots.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--gabriel-cockpit-shots"), i + 1 < arguments.count {
    CockpitShotsGabriel.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--gabriel-shield-shots"), i + 1 < arguments.count {
    ShieldShotsGabriel.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--phasm-hud-shots"), i + 1 < arguments.count {
    PhasmHudShots.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--anvil-shots"), i + 1 < arguments.count {
    AnvilShots.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--takeover-shots"), i + 1 < arguments.count {
    TakeoverShots.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--sylvara-shots"), i + 1 < arguments.count {
    SylvaraShots.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--mech-sound-report"), i + 1 < arguments.count {
    MechSoundReport.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--sound-report"), i + 1 < arguments.count {
    SoundReport.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--sound-export"), i + 1 < arguments.count {
    SoundExport.run(directory: arguments[i + 1])
    exit(0)
}
if arguments.contains("--sound-tweak-test") {
    exit(SoundTweakTest.run() ? 0 : 1)
}
if let i = arguments.firstIndex(of: "--sylvara-video"), i + 1 < arguments.count {
    SylvaraVideo.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--cleric-video"), i + 1 < arguments.count {
    ClericVideo.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--seeker-video"), i + 1 < arguments.count {
    SeekerVideo.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--phasm-video"), i + 1 < arguments.count {
    PhasmVideo.run(directory: arguments[i + 1])
    exit(0)
}
if arguments.contains("--melee-test") {
    exit(MeleeTest.run() ? 0 : 1)
}
if let i = arguments.firstIndex(of: "--melee-shots"), i + 1 < arguments.count {
    MeleeShots.run(directory: arguments[i + 1])
    exit(0)
}
if arguments.contains("--roof-test") {
    RoofTest.run()
    exit(0)
}
if let i = arguments.firstIndex(of: "--end-shots"), i + 1 < arguments.count {
    EndShots.run(directory: arguments[i + 1])
    exit(0)
}
if arguments.contains("--mech-test") {
    exit(MechTest.run() ? 0 : 1)
}
if arguments.contains("--mech-zones-test") {
    exit(MechZonesTest.run() ? 0 : 1)
}
if arguments.contains("--takeover-test") {
    exit(TakeoverTest.run() ? 0 : 1)
}
if arguments.contains("--phasm-test") {
    exit(PhasmTest.run() ? 0 : 1)
}
if arguments.contains("--bot-mech-test") {
    exit(BotMechTest.run() ? 0 : 1)
}
if arguments.contains("--suit-test") {
    exit(SuitTest.run() ? 0 : 1)
}
if arguments.contains("--hex-test") {
    exit(HexTest.run() ? 0 : 1)
}
if let i = arguments.firstIndex(of: "--hex-video"), i + 1 < arguments.count {
    HexVideo.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--hex-maps"), i + 1 < arguments.count {
    HexMaps.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--hex-shots"), i + 1 < arguments.count {
    HexShots.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--suit-shots"), i + 1 < arguments.count {
    SuitShots.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--view-shots"), i + 1 < arguments.count {
    exit(ViewShots.run(directory: arguments[i + 1]) ? 0 : 1)
}
if arguments.contains("--destruction-test") {
    exit(DestructionTest.run() ? 0 : 1)
}
if let i = arguments.firstIndex(of: "--destruction-shots"), i + 1 < arguments.count {
    DestructionShots.run(directory: arguments[i + 1])
    exit(0)
}
if arguments.contains("--collapse-test") {
    exit(CollapseTest.run() ? 0 : 1)
}
if arguments.contains("--pieces-test") {
    exit(PiecesTest.run() ? 0 : 1)
}
if arguments.contains("--float-test") {
    exit(FloatTest.run() ? 0 : 1)
}
if let i = arguments.firstIndex(of: "--collapse-shots"), i + 1 < arguments.count {
    CollapseShots.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--house-shots"), i + 1 < arguments.count {
    HouseShots.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--pieces-shots"), i + 1 < arguments.count {
    PiecesShots.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--debris-shots"), i + 1 < arguments.count {
    DebrisShots.run(directory: arguments[i + 1], only: i + 2 < arguments.count ? arguments[i + 2] : nil)
    exit(0)
}
if let i = arguments.firstIndex(of: "--overpass-shots"), i + 1 < arguments.count {
    CollapseShots.run(directory: arguments[i + 1], overpass: true)
    exit(0)
}
// Mech Killstreak's keys, offscreen: pictures go into the folder given; without one it says so and stops (it never opens
// the game).
if let i = arguments.firstIndex(of: "--killstreak-keys") {
    guard i + 1 < arguments.count, !arguments[i + 1].hasPrefix("-"), let device = MTLCreateSystemDefaultDevice() else {
        print("--killstreak-keys needs a folder for its pictures, e.g. --killstreak-keys /tmp/killstreak")
        exit(1)
    }
    let view = GameView(frame: NSRect(x: 0, y: 0, width: 1600, height: 900), device: device)
    exit(view.killstreakKeysTest(directory: arguments[i + 1]) ? 0 : 1)
}
// Downpour's keys, offscreen: pictures go into the folder given; without one it says so and stops (it never opens the game).
if let i = arguments.firstIndex(of: "--downpour-keys") {
    guard i + 1 < arguments.count, !arguments[i + 1].hasPrefix("-"), let device = MTLCreateSystemDefaultDevice() else {
        print("--downpour-keys needs a folder for its pictures, e.g. --downpour-keys /tmp/downpour")
        exit(1)
    }
    let view = GameView(frame: NSRect(x: 0, y: 0, width: 1600, height: 900), device: device)
    exit(view.downpourKeysTest(directory: arguments[i + 1]) ? 0 : 1)
}
if let i = arguments.firstIndex(of: "--killstreak-soak") {
    let minutes = i + 1 < arguments.count ? Float(arguments[i + 1]) ?? 10 : 10
    KillstreakTest.soak(minutes: minutes)
    exit(0)
}
if let i = arguments.firstIndex(of: "--killstreak-end"), i + 1 < arguments.count, !arguments[i + 1].hasPrefix("-") {
    KillstreakEndShots.run(directory: arguments[i + 1])
    exit(0)
}
if arguments.contains("--killstreak-test") {
    exit(KillstreakTest.run() ? 0 : 1)
}
if arguments.contains("--downpour-test") {
    exit(DownpourTest.run() ? 0 : 1)
}
if arguments.contains("--zombie-test") {
    exit(ZombieTest.run() ? 0 : 1)
}
if arguments.contains("--revive-test") {
    exit(ReviveTest.run() ? 0 : 1)
}
if arguments.contains("--inventory-test") {
    exit(InventoryTest.run() ? 0 : 1)
}
if arguments.contains("--royale-sim") {
    exit(RoyaleSim.run() ? 0 : 1)
}
if arguments.contains("--update-test") {
    exit(UpdateTest.run() ? 0 : 1)
}
if let i = arguments.firstIndex(of: "--sim") {
    let rounds = i + 1 < arguments.count ? Int(arguments[i + 1]) ?? 10 : 10
    let side = arguments.firstIndex(of: "--as").flatMap { $0 + 1 < arguments.count ? CharacterRoster.character(id: arguments[$0 + 1]) : nil }
    Headless.simulate(rounds: rounds, as: side ?? CharacterRoster.fallback)
    exit(0)
}
if let i = arguments.firstIndex(of: "--anim-shots"), i + 1 < arguments.count {
    Headless.animShots(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--hand-shots"), i + 1 < arguments.count {
    HandCheck.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--pose-shots"), i + 1 < arguments.count {
    PoseShots.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--skin-shots"), i + 1 < arguments.count {
    Headless.skinShots(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--lobby-shots"), i + 1 < arguments.count, let device = MTLCreateSystemDefaultDevice() {
    let view = GameView(frame: NSRect(x: 0, y: 0, width: 1600, height: 900), device: device)
    view.lobbyShots(directory: arguments[i + 1])
    exit(0)
}
// The controller and input-choice checks, offscreen: the lobby's input choice, a controller match and a keyboard one,
// and the settings for each. Pictures go into the folder given; without one it says so and stops (it never opens the
// game).
if let i = arguments.firstIndex(of: "--controls-test") {
    guard i + 1 < arguments.count, !arguments[i + 1].hasPrefix("-"), let device = MTLCreateSystemDefaultDevice() else {
        print("--controls-test needs a folder for its pictures, e.g. --controls-test /tmp/controls")
        exit(1)
    }
    let view = GameView(frame: NSRect(x: 0, y: 0, width: 1600, height: 900), device: device)
    exit(view.controlsTest(directory: arguments[i + 1]) ? 0 : 1)
}
// The grenade's input piloting each mech, through the real keyboard and controller handlers, offscreen. Needs a folder,
// as the controls test does; without one it says so and stops.
if let i = arguments.firstIndex(of: "--mech-input-test") {
    guard i + 1 < arguments.count, !arguments[i + 1].hasPrefix("-"), let device = MTLCreateSystemDefaultDevice() else {
        print("--mech-input-test needs a folder, e.g. --mech-input-test /tmp/mech-input")
        exit(1)
    }
    let view = GameView(frame: NSRect(x: 0, y: 0, width: 1600, height: 900), device: device)
    exit(view.mechInputTest(directory: arguments[i + 1]) ? 0 : 1)
}
// Every menu and each kind of match's HUD, offscreen, to look for UI drawn over other UI (`GameView.uiTour`); with
// `--shot-size WxH` and `--overlap-report` (`UIAudit`). Needs a folder; without one it says so and stops.
if let i = arguments.firstIndex(of: "--ui-tour") {
    guard i + 1 < arguments.count, !arguments[i + 1].hasPrefix("-"), let device = MTLCreateSystemDefaultDevice() else {
        print("--ui-tour needs a folder for its pictures, e.g. --ui-tour /tmp/ui-tour")
        exit(1)
    }
    let view = GameView(frame: NSRect(x: 0, y: 0, width: 1600, height: 900), device: device)
    view.uiTour(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--creator-shots"), i + 1 < arguments.count, let device = MTLCreateSystemDefaultDevice() {
    let view = GameView(frame: NSRect(x: 0, y: 0, width: 1600, height: 900), device: device)
    view.creatorShots(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--showcase"), i + 1 < arguments.count, let device = MTLCreateSystemDefaultDevice() {
    let view = GameView(frame: NSRect(x: 0, y: 0, width: 1600, height: 900), device: device)
    view.showcaseShots(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--hair-run"), i + 1 < arguments.count, let device = MTLCreateSystemDefaultDevice() {
    let view = GameView(frame: NSRect(x: 0, y: 0, width: 1600, height: 900), device: device)
    view.hairRunShots(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--inventory-shots"), i + 1 < arguments.count {
    // `--icons <dir>`: a set of icons from elsewhere (a test set kept out of the game's assets).
    let icons = arguments.firstIndex(of: "--icons").flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil }
    InventoryShots.run(directory: arguments[i + 1], icons: icons)
    exit(0)
}
if let i = arguments.firstIndex(of: "--buy-shots"), i + 1 < arguments.count {
    BuyShots.run(directory: arguments[i + 1], only: i + 2 < arguments.count ? arguments[i + 2] : nil)
    exit(0)
}
if let i = arguments.firstIndex(of: "--fp-shots"), i + 1 < arguments.count {
    Headless.fpShots(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--views"), i + 1 < arguments.count {
    Headless.views(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--capture"), i + 1 < arguments.count {
    Headless.capture(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--character-shots"), i + 1 < arguments.count {
    Headless.characterShots(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--face-shots"), i + 1 < arguments.count {
    Headless.faceShots(directory: arguments[i + 1])
    exit(0)
}

if let i = arguments.firstIndex(of: "--map-report"), i + 1 < arguments.count {
    Headless.mapReport(directory: arguments[i + 1])
    exit(0)
}
if arguments.contains("--move-test") {
    exit(MoveTest.run() ? 0 : 1)
}
if arguments.contains("--edge-test") {
    exit(EdgeTest.run() ? 0 : 1)
}
if let i = arguments.firstIndex(of: "--edge-shots"), i + 1 < arguments.count {
    EdgeShots.run(directory: arguments[i + 1])
    exit(0)
}
if arguments.contains("--edge-shots") {
    // Without a folder it would fall through to opening the game.
    print("--edge-shots needs a folder to put the pictures in")
    exit(1)
}
if let i = arguments.firstIndex(of: "--move-shots"), i + 1 < arguments.count {
    exit(MoveShots.run(directory: arguments[i + 1]) ? 0 : 1)
}
if arguments.contains("--aim-test") {
    exit(AimTest.run() ? 0 : 1)
}
if arguments.contains("--shotgun-test") {
    exit(ShotgunTest.standalone() ? 0 : 1)
}
if arguments.contains("--feature-test") {
    exit(FeatureTest.run() ? 0 : 1)
}
if arguments.contains("--smoke-test") {
    exit(SmokeTest.run() ? 0 : 1)
}
if arguments.contains("--decor-gallery") {
    DecorTools.gallery()
    exit(0)
}
if arguments.contains("--section-shots") {
    DecorTools.sectionShots()
    exit(0)
}
if arguments.contains("--prop-shots") {
    PropTools.shots()
    exit(0)
}
if arguments.contains("--art-shots") {
    DecorTools.artShots()
    exit(0)
}
if arguments.contains("--decor-check") {
    DecorTools.check()
    exit(0)
}
if arguments.contains("--net-killstreak") {
    exit(NetKillstreakTest.run() ? 0 : 1)
}
if arguments.contains("--net-downpour") {
    exit(NetDownpourTest.run() ? 0 : 1)
}
if arguments.contains("--net-zombies") {
    exit(NetZombieTest.run() ? 0 : 1)
}
if arguments.contains("--net-royale") {
    exit(NetRoyaleTest.run() ? 0 : 1)
}
if arguments.contains("--net-hex") {
    exit(NetHexTest.run() ? 0 : 1)
}
if arguments.contains("--net-lag") {
    exit(NetLagTest.run() ? 0 : 1)
}
if arguments.contains("--net-takeover") {
    exit(NetTakeoverTest.run() ? 0 : 1)
}
if arguments.contains("--net-mech") {
    exit(NetMechTest.run() ? 0 : 1)
}
if arguments.contains("--net-match") {
    exit(NetMatchTest.run() ? 0 : 1)
}
if arguments.contains("--net-test") {
    exit(NetSelfTest.run() ? 0 : 1)
}
if arguments.contains("--check-map") {
    Headless.checkMap()
    exit(0)
}
if arguments.contains("--zfight-report") {
    exit(Headless.zFightReport() == 0 ? 0 : 1)
}
if let i = arguments.firstIndex(of: "--flicker"), i + 1 < arguments.count {
    Headless.flicker(directory: arguments[i + 1])
    exit(0)
}
if arguments.contains("--gunfire-test") {
    let wav = arguments.firstIndex(of: "--wav").flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil }
    exit(GunfireTest.run(wavDirectory: wav) ? 0 : 1)
}
if arguments.contains("--audio-report") {
    Headless.audioReport()
    exit(0)
}
if arguments.contains("--duel-report") {
    Headless.duelReport()
    exit(0)
}
if arguments.contains("--spread-report") {
    Headless.spreadReport()
    exit(0)
}
if arguments.contains("--leak-report") || arguments.contains("--leak-check") {
    let clean = LeakReport.run()
    exit(arguments.contains("--leak-check") && !clean ? 1 : 0)
}
if arguments.contains("--shot-report") {
    ShotReport.run()
    exit(0)
}
if arguments.contains("--collision-report") {
    Headless.collisionReport()
    exit(0)
}
if let i = arguments.firstIndex(of: "--highlight-shots"), i + 1 < arguments.count {
    Headless.highlightShots(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--spectate-shots"), i + 1 < arguments.count {
    Headless.spectateShots(directory: arguments[i + 1])
    exit(0)
}
if arguments.contains("--charge-test") {
    exit(ChargeTest.run() ? 0 : 1)
}
if arguments.contains("--territory-test") {
    exit(TerritoryTest.run() ? 0 : 1)
}
if arguments.contains("--trunk-test") {
    exit(TrunkTest.run() ? 0 : 1)
}
if arguments.contains("--bench-fight") {
    Headless.fightBench()
    exit(0)
}
if arguments.contains("--frame-bench") {
    FrameBench.run()
    exit(0)
}
if arguments.contains("--quality-bench") {
    FrameBench.qualityRun()
    exit(0)
}
if let i = arguments.firstIndex(of: "--facade-shots"), i + 1 < arguments.count {
    FacadeShots.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--motion-shots"), i + 1 < arguments.count {
    MotionShots.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--weather-shots"), i + 1 < arguments.count {
    WeatherShots.run(directory: arguments[i + 1])
    exit(0)
}
if arguments.contains("--weather-test") {
    exit(WeatherShots.test() ? 0 : 1)
}
if let i = arguments.firstIndex(of: "--austin-shots"), i + 1 < arguments.count {
    FrameBench.shots(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--mech-gfx") {
    guard i + 1 < arguments.count else {
        print("usage: --mech-gfx <dir>")
        exit(1)
    }
    MechGfxShots.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--fx-shots") {
    guard i + 1 < arguments.count else {
        print("usage: --fx-shots <dir>")
        exit(1)
    }
    EffectShots.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--blast-shots") {
    guard i + 1 < arguments.count else {
        print("usage: --blast-shots <dir>")
        exit(1)
    }
    BlastShots.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--gfx-shots") {
    // (Without a folder it would go on to open the game.)
    guard i + 1 < arguments.count else {
        print("usage: --gfx-shots <dir> --spec Tools/gfx/views.txt")
        exit(1)
    }
    GfxShots.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--gfx-film") {
    // (Without a folder it would go on to open the game.)
    guard i + 1 < arguments.count else {
        print("usage: --gfx-film <dir> --spec Tools/gfx/views.txt")
        exit(1)
    }
    GfxShots.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--room-shots") {
    guard i + 1 < arguments.count else {
        print("usage: --room-shots <dir> [gpu]")
        exit(1)
    }
    RoomShots.run(directory: arguments[i + 1], timing: arguments.contains("gpu"))
    exit(0)
}
if let i = arguments.firstIndex(of: "--hill-shots"), i + 1 < arguments.count {
    FrameBench.hillShots(directory: arguments[i + 1])
    exit(0)
}
if arguments.contains("--water-report") {
    WaterReport.run()
    exit(0)
}
if let i = arguments.firstIndex(of: "--river-shots"), i + 1 < arguments.count {
    RiverShots.run(directory: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--veg-shots"), i + 1 < arguments.count {
    VegShots.run(directory: arguments[i + 1])
    exit(0)
}
if arguments.contains("--ground-check") {
    GroundCheck.run()
    exit(0)
}
if let i = arguments.firstIndex(of: "--ground-shots"), i + 1 < arguments.count {
    GroundCheck.shots(directory: arguments[i + 1])
    exit(0)
}
if arguments.contains("--austin-check") {
    FrameBench.check()
    exit(0)
}
if arguments.contains("--bench") {
    Headless.benchmark()
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
if arguments.contains("--fullscreen-test") {
    delegate.fullScreenTest = true
} else if let i = arguments.firstIndex(of: "--ui-test"), i + 1 < arguments.count {
    delegate.uiTest = true
    delegate.selfTestDirectory = arguments[i + 1]
} else if let i = arguments.firstIndex(of: "--net-window"), i + 2 < arguments.count {
    delegate.netWindowRole = arguments[i + 1]
    delegate.selfTestDirectory = arguments[i + 2]
} else if let i = arguments.firstIndex(of: "--selftest"), i + 1 < arguments.count {
    delegate.selfTestDirectory = arguments[i + 1]
}
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
