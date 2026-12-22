import AppKit
import Carbon.HIToolbox
import MetalKit
import simd

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: NSWindow!
    private var view: GameView!
    var selfTestDirectory: String?
    var netWindowRole: String?
    var uiTest = false
    var fullScreenTest = false

    /// An invitation opened before the window was up.
    private var pendingInvite: String?

    /// A `slipstream://join/address:port` link, or an invitation file holding one: straight into that game.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first else { return }
        let text = url.isFileURL ? ((try? String(contentsOf: url, encoding: .utf8)) ?? "") : url.absoluteString
        guard let address = AppDelegate.inviteAddress(in: text) else { return }
        if view != nil { view.openInvite(address) } else { pendingInvite = address }
    }

    /// The host and port in an invitation, if that is what the text is. Only what an address can be made of gets through.
    static func inviteAddress(in text: String) -> String? {
        guard let range = text.range(of: "slipstream://join/") else { return nil }
        let rest = text[range.upperBound...].prefix { $0.isASCII && ($0.isNumber || $0.isLetter || $0 == "." || $0 == ":" || $0 == "-") }
        return rest.isEmpty || rest.count > 48 ? nil : String(rest)
    }

    func applicationDidFinishLaunching(_ note: Notification) {
        guard let device = MTLCreateSystemDefaultDevice() else {
            fatalError("Metal is not available on this Mac")
        }
        let rect = NSRect(x: 0, y: 0, width: 1600, height: 900)
        window = NSWindow(contentRect: rect, styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Water"
        window.collectionBehavior = [.fullScreenPrimary]
        window.delegate = self
        view = GameView(frame: rect, device: device)
        window.contentView = view
        window.center()
        if selfTestDirectory == nil { window.makeKeyAndOrderFront(nil) }
        window.makeFirstResponder(view)
        buildMenu()
        if let dir = selfTestDirectory {
            // A self test must not take focus away from whatever the person at the Mac is doing.
            window.orderBack(nil)
            if let role = netWindowRole {
                view.runNetWindowTest(role: role, directory: dir)
            } else if uiTest {
                view.runUITest(directory: dir)
            } else {
                view.runSelfTest(directory: dir)
            }
        } else {
            view.useSavedGraphics()
            NSApp.activate(ignoringOtherApps: true)
            // The game fills the screen unless the player has chosen to have it in a window.
            if fullScreenTest { view.startFightForMeasuring() }
            // Started again after updating from a host: straight back to that game.
            if let i = CommandLine.arguments.firstIndex(of: "--join-after-update"), i + 1 < CommandLine.arguments.count {
                pendingInvite = AppDelegate.inviteAddress(in: "slipstream://join/" + CommandLine.arguments[i + 1]) ?? pendingInvite
            }
            if let address = pendingInvite { view.openInvite(address) }
            if fullScreenTest || UserDefaults.standard.object(forKey: AppDelegate.fullScreenKey) as? Bool ?? true {
                DispatchQueue.main.async { [self] in window.toggleFullScreen(nil) }
            }
            if fullScreenTest {
                DispatchQueue.main.asyncAfter(deadline: .now() + 30) {
                    print("FAIL  never reached full screen")
                    exit(1)
                }
            }
        }
    }

    private static let fullScreenKey = "fullScreen"

    func windowDidEnterFullScreen(_ notification: Notification) {
        guard fullScreenTest else {
            UserDefaults.standard.set(true, forKey: AppDelegate.fullScreenKey)
            return
        }
        // Once the animation has settled: ten seconds of a real fight, on the real display, in the real window.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [self] in
            view.frameTimes.removeAll()
            view.recordFrameTimes = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [self] in
                let times = view.frameTimes.sorted()
                let total = times.reduce(0, +)
                let fps = Float(times.count) / Swift.max(total, 0.001)
                let p99 = times.isEmpty ? 0 : times[times.count * 99 / 100] * 1000
                let worst = (times.last ?? 0) * 1000
                let slow = times.filter { $0 > 0.0334 }.count
                let ok = window.styleMask.contains(.fullScreen) && fps >= 50
                print("\(ok ? "PASS" : "FAIL")  full screen: window \(window.frame.size), drawable \(view.drawableSize)")
                print(String(format: "%d frames: %.0f FPS, p99 %.1f ms, worst %.1f ms, %d over 33 ms", times.count, fps, p99, worst, slow))
                exit(ok ? 0 : 1)
            }
        }
    }

    func windowDidExitFullScreen(_ notification: Notification) {
        if !fullScreenTest { UserDefaults.standard.set(false, forKey: AppDelegate.fullScreenKey) }
    }

    private func buildMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit Water", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        let viewItem = NSMenuItem()
        main.addItem(viewItem)
        let viewMenu = NSMenu(title: "View")
        viewMenu.addItem(withTitle: "Toggle Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        viewItem.submenu = viewMenu
        NSApp.mainMenu = main
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// A copy still called Slipstream on disk is called Water from here on (`UpdateClient.takeNewName`).
    func applicationWillTerminate(_ notification: Notification) {
        let here = Bundle.main.bundleURL.standardizedFileURL, me = NSRunningApplication.current
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            .contains { $0 != me && $0.bundleURL?.standardizedFileURL == here }
        _ = UpdateClient.takeNewName(here, build: BuildInfo.number, othersRunning: others)
    }

    func windowDidResignKey(_ notification: Notification) {
        view?.windowLostFocus()
    }

    func windowDidBecomeKey(_ notification: Notification) {
        view?.windowGotFocus()
    }
}

/// Owns the window's Metal view, the mouse capture and the frame loop.
final class GameView: MTKView, MTKViewDelegate {
    private enum Screen { case menu, soldiers, playing, paused, multiplayer, lobby, bots, settings, locker, creator }

    private let renderer: Renderer
    private let game: Game
    private let presenter: Presenter
    private let hud: HUD
    private let audio = AudioSystem()
    /// Voice chat with whoever else is in the game. It opens the microphone only while the talk key is held.
    private lazy var voice = VoiceChat(audio: audio)
    /// Who is talking, by their place in the lobby's list.
    private var talking: [Int] = []
    private let renderFrameData = RenderFrame()

    private var screen = Screen.menu {
        didSet {
            if screen != oldValue { focus = 0 }
            // A message being typed carries on from the lobby into the match, but not into any other menu.
            if screen != .lobby && screen != .playing { chatInput = nil }
        }
    }
    /// What the player is typing to everyone, while they are.
    private var chatInput: String?
    /// The key that opened chat, whose key repeats mustn't type anything.
    private var chatOpenKey: Int?
    private static let chatKey = "chatVisible"
    /// Diagnostics (`Diagnostics.swift`): every match written down for going over afterwards.
    private static let diagnosticsKey = "diagnostics"
    /// On unless turned off: a match that goes wrong is written down without anyone having had to ask first.
    private var diagnosticsOn = UserDefaults.standard.object(forKey: GameView.diagnosticsKey) as? Bool ?? true
    private let recorder = MatchRecorder()
    /// The player's command this frame, for the recorder to see what they were trying to do.
    private var lastPlayerCmd: UserCmd?
    private var chatVisible = UserDefaults.standard.object(forKey: GameView.chatKey) as? Bool ?? true
    /// Every input being held right now, as InputCode numbers.
    private var held = Set<Int>()
    private var controls = ControlSettings.load()
    private var settings = MatchSettings.load()
    private let controller = ControllerInput()
    private let aimAssist = AimAssist()
    /// What the last frame's aim assist took as its target, for tests.
    private(set) var aimAssistTarget: Int?
    private var usingController = false
    /// The controller was unplugged in a match played on it: the match waits (alone, paused; online, standing still)
    /// until it is back, rather than handing the soldier to the mouse.
    private(set) var padLost = false
    /// It was, since the menu last let them back in: the menu says it's back.
    private var padWasLost = false
    /// Controller buttons with a hold binding as well (`InputCode.padHold`): how long each has been down, and whether
    /// the hold has fired. Its tap fires on letting go before `ControllerHolds.time`.
    private var padHeldFor: [PadButton: Float] = [:]
    private var padHoldFired = Set<PadButton>()
    /// Choosing a controller binding: the button, and how long it has been held (a long hold binds the hold) or, once
    /// let go, how long since (pressed again in time, it binds the double tap).
    private var capturePad: (button: PadButton, time: Float, released: Bool)?
    /// Seconds of controller input, and when each button's tap last fired: pressed again within
    /// `ControllerHolds.doubleTap`, its double tap fires instead (`InputCode.padDouble`).
    private var padClock: Float = 0
    private var padLastTap: [PadButton: Float] = [:]
    /// The same for keys and mouse buttons whose row does something else held or tapped twice (`GameAction.whenHeld`,
    /// `whenTwice`): how long each has been down, whether its hold has fired, and when its tap last fired.
    private var keyClock: Float = 0
    private var keyHeldFor: [Int: Float] = [:]
    private var keyHoldFired = Set<Int>()
    private var keyLastTap: [Int: Float] = [:]
    /// For rumble: the player's health last frame, and how long since the last shot's buzz.
    private var rumbleHealth: Float?
    private var padState = PadState()
    private var padMove = float2.zero
    private var padLook = float2.zero
    private var lookBoost: Float = 0
    /// The FAL's scope at the eye: how far each breath has moved the view (yaw, pitch), and the time it keeps.
    private var scopeSway = float2.zero
    private var scopeSwayT: Float = 0
    private var navCooldown: Float = 0
    private var padActivate = false
    /// The controller's pointer in the buy menu and the inventories, as Apex's: the left stick moves it, and A chooses
    /// what it's over. Nil until the stick is pushed with one open; the d-pad puts it away and steps between choices.
    private var padCursor: float2?
    /// The buy center: supplies and the gunsmith (`BuyCenter.swift`).
    private lazy var buyCenter = BuyCenter(game: game, hud: hud, presenter: presenter, renderer: renderer)
    /// The class list opens by itself when a territory match starts, once.
    private var classMenuOffered = false
    private var menuItems: [float4] = []
    private var previousMenuItems: [float4] = []
    private var focus = 0
    private var dropPressed = false
    private var grenadePressed = false
    /// Fire was down last frame, with a cluster grenade in PHASM's hand (`stepPhasmGrenade`).
    private var clusterFireWas = false
    private var flashPressed = false
    private var smokePressed = false
    /// What the player has in hand and what they had before it, for the quick swap: 0 the main gun, 1 the sidearm,
    /// 2 a frag, 3 a flashbang, 4 the knife, 5 the launcher.
    private var heldNow = 1
    private var heldBefore = 0

    /// Follows what is in the player's hands, however it changed.
    private func noteHeld() {
        let held = game.player.holding
        if held != heldNow {
            heldBefore = heldNow
            heldNow = held
        }
    }

    private var usePressed = false
    private var editingName = false
    /// The name a soldier had before naming began, to keep if nothing is typed.
    private var namingBefore: String?
    private var capturing: GameAction?
    private var capturingPad = false
    private static let nameKey = "playerName"
    /// The name the player goes by: their soldier's.
    private var savedName: String {
        get { profiles.active.name }
        set { profiles.active.name = newValue }
    }
    private var mouseDelta = float2.zero
    private var scopePressed = false
    private var reloadPressed = false
    private var lastTime = CACurrentMediaTime()
    private var captured = false
    /// Out of the match and watching it, with another window in front (`stepAway`).
    private var watchingFromAway = false
    private var awayActivity: NSObjectProtocol?
    private static let sensitivityKey = "mouseSensitivity"
    /// Shown a thousand times larger: 0.1 to 6.
    private static let sensitivityRange: ClosedRange<Float> = 0.0001...0.006
    private var sensitivity: Float = {
        let saved = UserDefaults.standard.float(forKey: GameView.sensitivityKey)
        return saved > 0 ? saved : 0.0021
    }()
    /// The mouse's turn when aimed: the player's own, or the hip's.
    private var mouseAdsSensitivity: Float { controls.mouseAdsSensitivityValue ?? sensitivity }
    private var mouseHeld = false
    private var draggingSlider = false
    private var sliderTrack = (x: Float(0), y: Float(0), w: Float(0))
    private var sensitivityToast: Float = 0
    private var slotRequest: Int?
    /// PHASM's load last asked for on a client, and when (`keyClock`): the host's word of the change is a round trip
    /// away, and a press again before it comes must still ask for the other load (`phasmSwapSlot`).
    private var phasmAsked: (mech: Int, pistol: Bool, at: Float)?
    /// Royale: a heal asked for with 5-8, sent with the next command.
    private var healRequest: Int?
    /// In the anti-mech suit: the swap key, which fires the grapple or lets it go, for the next command.
    private var grapplePressed = false
    /// The ping key's taps, double taps and the wheel (`PingInput.swift`).
    private let pingInput = PingInput()
    /// The explosive slot's button: a tap uses the one selected, held a wheel to choose from (`ExplosiveInput.swift`).
    private let explosiveInput = ExplosiveInput()
    /// The inventory, over the match (`InventoryScreen.swift`), and whether it was open last frame.
    private lazy var inventoryScreen = InventoryScreen(game: game, hud: hud)
    private var inventoryWasOpen = false
    /// A team match's inventory: what they carry, to take in hand (Charge mode's charge rides there).
    private lazy var teamInventory: TeamInventory = {
        let t = TeamInventory(game: game)
        t.take = { [unowned self] slot in self.slotRequest = slot }
        return t
    }()
    /// The heal button: a tap heals, held its wheel (`HealInput`).
    private let healInput = HealInput()
    /// The input that started a Use on Reload's (`GameAction.use`), while it stays down.
    private var useVia: Int?
    /// Sprint pressed while aimed: the sights came down for it, and toggled sprint stays on through that.
    private var sprintDropsAim = false
    /// What was done in the inventory, waiting to go out with the commands, one each (`InvAction`).
    private var invQueue: [InvAction] = []
    /// The buy menu or the inventory is over the match: the pointer is free and the view holds still.
    private var overlayOpen: Bool { hud.showBuy || inventoryScreen.isOpen || teamInventory.isOpen }
    /// SYLVARA's mind has the player's mech (`MindControl.swift`), and her feed is in their headset: they watch it, and
    /// nothing they press does anything (but the pause menu). No chat, no voice, no inventory, no map, no pings.
    private var hijacked: Bool { inMatch && hud.hijacked }
    /// What they watch meanwhile (`HijackFeed`).
    private lazy var hijackFeed = HijackFeed(device: renderer.device)
    /// The knife key, for the next command.
    private var meleePressed = false
    /// The attachment's input tapped (the underbarrel launcher, or with none the light) and held (the light).
    private var attachmentPressed = false
    private var lightPressed = false
    private var katanaPressed = false
    /// Flying SYLVARA's barrel roll, for the next command: -1 left, 1 right.
    private var rollRequest = 0
    private var mouseUI = float2.zero
    private var clicked = false
    /// Downpour's station picker was up last frame (the pointer is freed while it is).
    private var pickerWasUp = false
    private var fpsAccum: Float = 0
    private var fpsCount = 0
    private var fps: Float = 0
    private static let characterKey = "playerCharacter"
    private var character = CharacterRoster.fallback
    private var characterButton = (x: Float(0), y: Float(0), w: Float(0), h: Float(0))
    private static let lookKey = "playerLook"
    /// The look made for the soldier being played, kept whether or not they are wearing it.
    private var madeLook: CharacterLook? {
        get { profiles.active.look.flatMap { CharacterLook(id: $0) } }
        set { profiles.active.look = newValue?.id }
    }
    /// The creator: the soldier as it is being made, and what is being changed.
    private var creatorLook = CharacterLook()
    private var creatorTab = 0
    private var creatorSection = 0
    private var creatorSlider: String?
    private var creatorTurning = false
    private var creatorLastMouse = float2.zero
    private var backButton = (x: Float(0), y: Float(0), w: Float(0), h: Float(0))
    private var mainMenuButton = (x: Float(0), y: Float(0), w: Float(0), h: Float(0))

    // Multiplayer
    private var netHost: NetHost?
    private var netClient: NetGameClient?
    private var browser: NetBrowser?
    private var typedAddress = ""
    /// The address of the game being joined, when it was typed or came in an invitation: where to go back to after
    /// updating from its host.
    private var joinedAddress: String?
    /// This Mac's address as the internet sees it, once the host has asked for it: what a friend elsewhere types.
    private var internetAddress = ""
    /// While hosting: asks the router to let friends in from the internet, and learns the address they use.
    private let portMapper = PortMapper()
    /// The port the router passes on, when it has opened one (it may not be the game's own).
    private var mappedPort: UInt16?
    private var internetAddressNote = ""
    private var netMessage = ""
    private var returnTo = Screen.menu
    private var lanAddresses: [String] = []
    private var lastSimulation = CACurrentMediaTime()
    private var networkClock: Timer?
    private var isOnline: Bool { netHost != nil || netClient != nil }
    /// What the player picked in the lobby to play with, and so what plays the match (`InputDevice`). Before they have
    /// ever picked, a controller if one is connected. Tests that don't pick play on the keyboard and mouse.
    private var chosenInput: InputDevice {
        controls.playWith ?? (selfTesting || !controller.connected ? .keyboardMouse : .controller)
    }
    /// The match underway is played on the controller (or, outside a match, the controller was the last thing used).
    private var padPlays: Bool { inMatch ? chosenInput == .controller : usingController }

    /// Picks what to play with, in the lobby. Kept for next time.
    private func pickInput(_ device: InputDevice) {
        controls.playWithValue = device.rawValue
        saveControls()
        netHost?.hostInput = UInt8(device.rawValue)
        netClient?.input = UInt8(device.rawValue)
    }

    /// A match is starting (or being returned to): only the chosen hands play it from here.
    private func enterPlay() {
        if controls.playWithValue == nil { pickInput(chosenInput) }
        // Downpour: the sidearm chosen in the lobby, told once a match (`DownpourShop.swift`).
        if game.downpourMode, let d = game.royale?.downpour, downpourSidearmSent !== d {
            downpourSidearmSent = d
            _ = game.buy(Downpour.sidearmCode + settings.downpourSidearm)
        }
        let pad = chosenInput == .controller
        usingController = pad
        held = held.filter { InputCode.isPad($0) == pad }
        padHeldFor.removeAll()
        padHoldFired.removeAll()
        padLastTap.removeAll()
        keyHeldFor.removeAll()
        keyHoldFired.removeAll()
        keyLastTap.removeAll()
        mouseDelta = .zero
        padLost = pad && !controller.connected
        if padLost {
            padWasLost = true
            screen = .paused
            setCapture(false)
        }
    }

    /// Whether a key does anything during play: everything on the keyboard and mouse, but playing on a controller,
    /// only Esc (the menu), Return and the chat and talk keys.
    private func keyboardPlays(_ code: Int) -> Bool {
        if chosenInput != .controller { return true }
        if code == kVK_Escape || code == kVK_Return { return true }
        let action = controls.action(for: code)
        return action == .chat || action == .talk
    }
    /// The Downpour match the lobby's sidearm has been told to (`enterPlay`).
    private weak var downpourSidearmSent: DownpourState?
    /// How the last match in this lobby ended, for the host or someone playing alone. Clients hear it from the host.
    private var lastResult: (text: String, winner: Team?) = ("", nil)
    /// Seconds since a royale ended, and the squad on show then.
    private var royaleEndAge: Float = 0
    /// The game master: what it has made up next, the match of its now being played, and how long the player has
    /// been out of a royale that goes on without them.
    private var gameMaster = GameMaster()
    private var gameMasterNext: GameMaster.Plan?
    private var gameMasterPlaying: GameMaster.Plan?
    private var gameMasterOutTime: Float = 0
    /// The match being played was started by the game master as it made it up (`beginPlaying`): it earns badges.
    private var gameMasterMatch = false
    /// The battle royale squad this player asked for in the lobby, from 1, or 0 for any. Kept between matches.
    private var royaleSquad: UInt8 = 0
    /// The game master's next match getting ready behind the loading screen: its map built off the main thread (when
    /// it is another map), then started once the screen has been up a moment.
    private struct Loading {
        var plan: GameMaster.Plan
        var needsMap: Bool
        var map: GameMap?
        /// How the match before went, in a line, if there was one.
        var last: String?
        var age: Float = 0
        /// The concept art behind it (`Backdrops`), if there is any.
        var art: Backdrops.Picture? = nil
    }
    private var loading: Loading?
    /// The picture behind a joined player's loading screen, picked when it comes up.
    private var joinedArt: Backdrops.Picture?
    /// The loading screen stays up at least this long, so a match on the same map doesn't flash it.
    private static let loadingShortest: Float = 1.5
    /// Seconds after the player's royale squad is out before the game master moves on.
    private static let gameMasterOutWait: Float = 10
    private var showcasedSquad: Int?
    /// Why the player isn't on the team they asked for.
    private var lobbyNotice = ""
    /// Everyone who plays on this Mac, each a soldier with their own name, look, level, finishes, record and badges,
    /// and which of them is playing. The first time, the one career and look from before become the first soldier.
    private var profiles = Profiles.load(legacyLook: UserDefaults.standard.string(forKey: GameView.lookKey),
                                         legacyWearing: UserDefaults.standard.string(forKey: GameView.characterKey),
                                         legacyName: GameView.legacyName)
    private static var legacyName: String {
        if let n = UserDefaults.standard.string(forKey: GameView.nameKey), !n.isEmpty { return n }
        return NSFullUserName().split(separator: " ").first.map { String($0.filter { $0.isASCII }) } ?? ""
    }
    /// What the soldier being played has earned across every match.
    private var career: Career {
        get { profiles.active.career }
        set { profiles.active.career = newValue }
    }
    /// Watches the player through a match for their soldier's record and badges.
    private var ledger = MatchLedger()
    /// Zombie mode: the best night on this Mac (`ZombieRecord`), for the main menu; and tonight's, as it goes: the night
    /// being watched, the people seen in its squad (never its bots), and whether it is on the record yet.
    private var zombieBest = ZombieRecord.load()
    private var nightWatched: ObjectIdentifier?
    private var nightPeople: [String] = []
    private var nightNoted = false
    /// The locker: the gun being looked at, the finish shown on it, how long it has been open, and a finish just
    /// out of a pack, while it is being shown off.
    private var lockerGun = WeaponKind.rifle
    private var lockerSkin: UInt8 = 0
    private var lockerTime: Float = 0
    private var packReveal: (skin: WeaponSkin, age: Float)?
    /// Updating from a host: the player said not now; the swap has begun; why it didn't work.
    private var updateDeclined = false
    private var updateStarted = false
    private var updateTrouble = ""
    /// A full room to look at in automated screenshots.
    private var lobbyPreview: [LobbyPacket.Player]?
    private var playerName: String {
        if let i = CommandLine.arguments.firstIndex(of: "--name"), i + 1 < CommandLine.arguments.count { return CommandLine.arguments[i + 1] }
        if !savedName.isEmpty { return savedName }
        // The on-screen font only has plain ASCII.
        let full = NSFullUserName().split(separator: " ").first.map { String($0.filter { $0.isASCII }) } ?? ""
        return full.isEmpty ? "Player" : full
    }

    init(frame: NSRect, device: MTLDevice) {
        guard let r = Renderer(device: device) else { fatalError("Renderer failed to initialize") }
        renderer = r
        // Offscreen tests and benchmarks draw at the top step unless told otherwise; the game itself at the player's
        // (`useSavedGraphics`).
        r.quality = .preset(GraphicsQuality.forced ?? GraphicsQuality.top)
        settings = MatchSettings.load()
        let map = GameMap(id: settings.map)
        // Geometry first: it registers the prop colliders that the nav grid must know about.
        let staticItems = MapBuilder.buildGeometry(map: map, renderer: r)
        game = Game(map: map)
        game.settings = settings
        character = CharacterRoster.character(id: profiles.active.wearing) ?? CharacterRoster.fallback
        game.setupTeams(player: character, name: "You")
        presenter = Presenter(game: game, renderer: r, staticItems: staticItems)
        hud = HUD(game: game)
        super.init(frame: frame, device: device)
        hud.portrait = { [unowned self] id in self.renderer.portraitTexture(id) }
        hud.mapPicture = { [unowned self] in self.royaleMapPicture() }
        hud.ruinedMapPicture = { [unowned self] in self.ruinedMapPicture() }
        hud.inputName = { [unowned self] action in
            let pad = self.padPlays
            func code(_ a: GameAction) -> Int { pad ? self.controls.padCode(a) : self.controls.keyboardCode(a) }
            // Use rides on Reload's input, Buy on the inventory's, and so on (`GameAction.fold`).
            return InputCode.label(code(action))
        }
        hud.usingController = { [unowned self] in self.padPlays }
        // Where the camera is, for markers and name tags in the world, and the ping wheel (`HUDComms.swift`).
        hud.comms.camera = renderFrameData
        hud.comms.pingInput = pingInput
        hud.explosiveInput = explosiveInput
        hud.healInput = healInput
        inventoryScreen.send = { [unowned self] a in self.invQueue.append(a) }
        inventoryScreen.useHeal = { [unowned self] c in self.healRequest = c.rawValue }
        inventoryScreen.picked = { [unowned self] in self.sendPicks() }
        colorPixelFormat = .bgra8Unorm
        framebufferOnly = false
        depthStencilPixelFormat = .invalid
        preferredFramesPerSecond = 120
        isPaused = false
        delegate = self
        presenter.showMenuCamera = true
        presenter.spectateMode = SpectateMode(rawValue: UserDefaults.standard.integer(forKey: GameView.spectateKey)) ?? .firstPerson
        let savedFov = UserDefaults.standard.float(forKey: GameView.fieldOfViewKey)
        if Presenter.fieldOfViewRange.contains(savedFov) { presenter.fieldOfView = savedFov }
        presenter.lineUpSelected = CharacterRoster.all.firstIndex { $0.id == character.id } ?? -1
        idleMatch()
        game.onSound = { [weak self] s in
            guard let self else { return }
            // In Mech Royale only your hex and the ones touching it are heard.
            if self.game.royale?.hexes != nil && !self.game.hearable(s, from: self.audio.listener) { return }
            self.audio.handle(s)
            self.rumble(for: s)
        }
        game.onCareer = { [weak self] reason in self?.earned(reason) }
        game.onTopReached = { [weak self] s in
            guard let self, s !== self.game.player else { return }
            self.hud.showTopReached(name: s.name)
            self.audio.handle(.fanfare)
        }
        applyCareer()
        window?.acceptsMouseMovedEvents = true
    }

    required init(coder: NSCoder) { fatalError("unused") }

    override var acceptsFirstResponder: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.acceptsMouseMovedEvents = true
        updateTrackingAreas()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }

    // MARK: input events

    /// During a self test only the test's own synthetic events count.
    private var ignoringRealInput: Bool { selfTesting && !injecting }
    private var injecting = false

    override func keyDown(with e: NSEvent) {
        if ignoringRealInput { return }
        // Nothing to press behind the loading screen.
        if loading != nil { return }
        if screen != .playing { usingController = false }
        let code = Int(e.keyCode)
        if editingName {
            typeName(e)
            return
        }
        if chatInput != nil {
            typeChat(e)
            return
        }
        if e.isARepeat { return }
        if capturing != nil {
            if code == kVK_Escape {
                capturing = nil
            } else if !capturingPad {
                finishCapture(code)
            }
            return
        }
        // Playing on a controller, the keyboard only opens the menu, chats and talks.
        if screen == .playing && !keyboardPlays(code) { return }
        held.insert(code)
        if code == kVK_Escape {
            handleEscape()
            return
        }
        if screen == .multiplayer {
            typeAddress(e)
            return
        }
        guard screen == .playing else {
            if code == kVK_Return && (screen == .menu || (screen == .soldiers && returnTo == .menu && !soldierRecordOpen)) { openSoloLobby() }
            if screen == .soldiers && code == kVK_LeftArrow { soldierPage -= 1 }
            if screen == .soldiers && code == kVK_RightArrow { soldierPage += 1 }
            if screen == .lobby {
                if !isOnline {
                    if code == kVK_Return { startFromLobby() }
                } else if code == kVK_Return || controls.action(for: code) == .chat {
                    openChat(key: code)
                }
            }
            return
        }
        if game.matchOver && code == kVK_Return {
            // In an online match only the host can send everyone back.
            if game.role != .client && game.matchResultsShowing { returnToLobby() }
            return
        }
        if code == kVK_Return && gameMasterOut {
            returnToLobby()
            return
        }
        if code == kVK_Return && chatPossible {
            openChat(key: code)
            return
        }
        if code == kVK_ANSI_LeftBracket && controls.action(for: code) == nil {
            // Finer steps down low, where a step is a bigger share of it.
            setSensitivity(sensitivity - (sensitivity <= 0.001 + 1e-6 ? 0.0001 : 0.0002))
        } else if code == kVK_ANSI_RightBracket && controls.action(for: code) == nil {
            setSensitivity(sensitivity + (sensitivity < 0.001 - 1e-6 ? 0.0001 : 0.0002))
        } else {
            keyPressed(code)
        }
    }

    /// Controller rumble, in a match played on the controller, as strong as the player set it: their own shots (the
    /// heavier the round the harder), blasts near them, being knocked down.
    private func rumble(for s: GameSound) {
        guard screen == .playing, chosenInput == .controller, controls.vibrationLevel > 0 else { return }
        let k = controls.vibrationStrength
        let near: (float3) -> Float = { [unowned self] p in 1 - saturate(length(p - self.audio.listener) / 30) }
        switch s {
        case .shot(let w, _, let own) where own:
            let kick: Float = w.isLauncher ? 0.9 : Swift.min(Swift.max(WeaponDef.def(w).damage / 120, 0.15), 0.85)
            controller.rumble(kick * k, sharpness: 0.75, seconds: 0.05 + 0.08 * kick)
        case .explosion(let p), .grenadeBlast(let p):
            let n = near(p)
            if n > 0 { controller.rumble(n * k, sharpness: 0.15, seconds: 0.25 + 0.25 * n) }
        case .buildingCollapse(let p, let size):
            let n = 1 - saturate(length(p - audio.listener) / 50)
            if n > 0 { controller.rumble(n * (0.4 + 0.6 * size) * k, sharpness: 0.05, seconds: 0.8 + 1.2 * size) }
        case .knockedDown:
            controller.rumble(0.8 * k, sharpness: 0.2, seconds: 0.45)
        case .mechCannon(_, let own) where own:
            controller.rumble(0.85 * k, sharpness: 0.3, seconds: 0.18)
        default:
            break
        }
    }

    /// Rumble for the player's health going down this frame, in proportion to the hurt.
    private func rumbleForHurt() {
        guard let p = game.player else { return }
        defer { rumbleHealth = p.alive ? p.health : nil }
        guard screen == .playing, chosenInput == .controller, controls.vibrationLevel > 0, let before = rumbleHealth, p.health < before - 0.5 else { return }
        let hurt = saturate((before - p.health) / 60)
        controller.rumble((0.25 + 0.6 * hurt) * controls.vibrationStrength, sharpness: 0.35, seconds: 0.1 + 0.15 * hurt)
    }

    /// Back into the match from the menu: not while the controller it is played on is unplugged.
    private func resume() {
        guard !padLost else { return }
        padWasLost = false
        screen = .playing
        setCapture(true)
        enterPlay()
    }

    /// Watches the controller a match is played on: unplugged, the match waits in the menu (alone, paused; online,
    /// the soldier standing still) rather than going to the mouse; back, they resume when they're ready.
    private func watchController() {
        guard inMatch, chosenInput == .controller else {
            padLost = false
            return
        }
        if !controller.connected {
            guard !padLost else { return }
            padLost = true
            padWasLost = true
            held = held.filter { !InputCode.isPad($0) }
            padHeldFor.removeAll()
            padLastTap.removeAll()
            if screen == .playing {
                if hud.showBuy { hud.showBuy = false }
                screen = .paused
                setCapture(false)
                pingInput.reset()
            }
        } else if padLost {
            padLost = false
        }
    }

    /// Back out of whatever is open. Esc on a keyboard; Menu on a controller.
    private func handleEscape() {
        switch screen {
        case .playing:
            if inventoryScreen.isOpen {
                inventoryScreen.close()
            } else if teamInventory.isOpen {
                teamInventory.close()
            } else if hud.showBuy {
                hud.showBuy = false
            } else {
                screen = .paused
                setCapture(false)
                pingInput.reset()
                explosiveInput.reset()
                healInput.reset()
            }
        case .paused:
            resume()
        case .creator:
            closeCreator(wear: false)
        case .soldiers:
            if soldierRecordOpen {
                soldierRecordOpen = false
            } else {
                if editingName { finishNaming() }
                soldierDeleteAsked = nil
                screen = returnTo
            }
        case .bots, .settings, .locker:
            packReveal = nil
            editingName = false
            capturing = nil
            screen = returnTo
        case .multiplayer:
            leaveMultiplayerMenu()
        case .lobby:
            leaveLobby()
        case .menu:
            break
        }
    }

    /// The mech the player is alive in and piloting, if any: its inputs come before anything worn on foot (the anti-mech
    /// suit stays on in a cockpit).
    private var pilotedMech: Mech? {
        guard let p = game.player, p.alive else { return nil }
        return game.mech(piloting: p)
    }

    /// PHASM's swap: the slot for the load it isn't in, 1 the pistol, 0 the shotgun. On a client the host's word of the
    /// last press may not be back yet, so the one asked for then counts for half a second.
    private func phasmSwapSlot(_ m: Mech) -> Int {
        var pistol = m.phasm.pistol
        if netClient != nil, let a = phasmAsked, a.mech == m.id, keyClock - a.at < 0.5, a.pistol != pistol { pistol = a.pistol }
        phasmAsked = netClient != nil ? (m.id, !pistol, keyClock) : nil
        return pistol ? 0 : 1
    }

    /// An input went down during play. Inputs that act once per press are handled here; held ones in playerCmd.
    private func inputPressed(_ code: Int) {
        if chatInput != nil || hijacked { return }
        let action = controls.action(for: code)
        if action == .chat {
            openChat(key: code)
            return
        }
        // The inventory: its screen in a battle royale; in a team match, what Buy does.
        if action == .inventory && game.hasInventory {
            if inventoryScreen.isOpen {
                inventoryScreen.close()
            } else if let p = game.player, p.alive, !p.kit.downed, !p.kit.aboard, game.mech(piloting: p) == nil, !game.matchOver {
                hud.showBuy = false
                explosiveInput.reset()
                inventoryScreen.open()
            } else if let p = game.player, game.mech(piloting: p) != nil || game.killstreakGarage(p) != nil, !game.matchOver {
                // Piloting there is no inventory to open; at a buy station, the key opens and closes its shop, from the
                // cockpit, as Reload's tap does there. Out in Mech Killstreak, it opens the upgrades for the mech they'll
                // come back in, wherever they're watching from.
                if hud.showBuy { hud.showBuy = false } else if game.canBuy(p) { openShop() }
            }
            return
        }
        if inventoryScreen.isOpen {
            inventoryScreen.key(Int(code), action: action)
            return
        }
        if teamInventory.isOpen {
            teamInventory.key(Int(code), action: action)
            return
        }
        // A team match: Buy while there is buying to do (or it's open), else the inventory, to take something in hand from
        // (the charge, say).
        if action == .inventory {
            if !game.canBuy && !hud.showBuy, let p = game.player, teamInventory.canOpen(p) {
                explosiveInput.reset()
                healInput.reset()
                teamInventory.open()
                return
            }
            hud.showBuy = game.canBuy ? !hud.showBuy : false
            return
        }
        // Downpour, down or not in yet: the station picker is up, and a number picks where to come in (0, nearest the
        // fight).
        if downpourPicking, let p = game.player,
           let n = [kVK_ANSI_0, kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9].firstIndex(of: Int(code)) {
            let mine = game.downpourPickable(side: p.squad)
            if n == 0 { pickDownpourStation(-1) } else if n - 1 < mine.count { pickDownpourStation(mine[n - 1]) }
            return
        }
        // Territory, dead: the map is up, and a number picks where to come back.
        if game.mode == .territory, !hud.showBuy, game.player?.alive == false, game.phase == .live,
           let n = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9].firstIndex(of: Int(code)) {
            game.buy(11 + n)
            return
        }
        if hud.showBuy {
            // Piloting, Reload's tap shuts the shop it opened.
            if action == .reload, let p = game.player, game.mech(piloting: p) != nil {
                hud.showBuy = false
                return
            }
            buyCenter.key(Int(code), action: action)
            return
        }
        // Mech Killstreak, at the start or while out: the number keys pick the mech (1 to 6, one for each in
        // `Killstreak.kinds`), the weapon key the next one along.
        if let p = game.player, game.killstreakChoosing(p) {
            if let n = GameView.killstreakPickKeys.firstIndex(of: Int(code)) {
                pickKillstreakMech(n)
                return
            }
            if action == .swap {
                let now = Killstreak.index(of: game.mechPick(of: p))
                pickKillstreakMech((now + 1) % Killstreak.kinds.count)
                return
            }
        }
        if game.isRoyale, let n = [kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8].firstIndex(of: Int(code)) {
            healRequest = n
            // It goes in the healing slot as well.
            if let c = Consumable(rawValue: n), let p = game.player, p.kit.bag.count(c.item) > 0, p.healPick != c {
                p.healPick = c
                sendPicks()
            }
            return
        }
        // Flying SYLVARA: the weapon and the knife roll it to the left, Reload's input (Use's) to the right. Up there
        // there is nothing to swap, cut or climb out of. On a controller the bumpers roll: the grenade's (LB) left, the
        // ping's (RB) right.
        if game.player.alive, let m = game.mech(piloting: game.player), m.isSylvara, m.aloft {
            switch action {
            case .swap, .melee: rollRequest = -1; return
            case .reload: rollRequest = 1; return
            case .grenade where InputCode.isPad(code): rollRequest = -1; return
            case .ping where InputCode.isPad(code): rollRequest = 1; return
            default: break
            }
        }
        // Piloting a mech there is nothing to throw and no wheel to choose from (`stepExplosive` is off): the grenade's
        // input is the mech's own, on the press: GABRIEL's bubble, PHASM's cluster grenade, the rockets.
        if action == .grenade, game.player.alive, let m = game.mech(piloting: game.player) {
            if m.isPhasm { takeCluster(m) } else { grenadePressed = true }
            return
        }
        // The heal's, the grenade's and the ping's inputs are read each frame, for their wheels (`stepHeal`,
        // `stepExplosive`, `stepPing`).
        if action == .healUse || action == .grenade { return }
        switch action {
        // Reload's input uses what's in front of them instead, when there is something (decided on the press, before its
        // hold: `useOrWait`).
        case .reload:
            // Piloting by a buy station, in any battle royale: the tap opens its shop (and shuts it), as it does on foot.
            // Held, it is the mech's as ever (climbing out, where anyone may).
            if let p = game.player, p.alive, game.mech(piloting: p) != nil, game.canBuy(p), !game.matchOver {
                if hud.showBuy { hud.showBuy = false } else { openShop() }
            } else {
                reloadPressed = true
            }
        // The knife and the launcher come with the weapon's input, tapped twice and held. In PHASM, which has neither,
        // that input held or tapped twice still changes the revolver's load, as its tap does.
        case .launcher, .knife:
            if let m = pilotedMech, m.isPhasm {
                slotRequest = phasmSwapSlot(m)
            } else {
                slotRequest = action == .launcher ? 5 : 4
            }
        // Piloting, the key is the mech's (even in the anti-mech suit, which can climb in): in PHASM it picks the
        // revolver's other load, the pistol (1) or the shotgun (0); in the others it strikes. In the suit with
        // the katana out, the key puts it away for the gun last held (the knife's key draws it: `suitHands`).
        case .swap:
            if let m = pilotedMech, m.isPhasm {
                slotRequest = phasmSwapSlot(m)
            } else if pilotedMech != nil {
                slotRequest = game.player.switchTarget
            } else if game.player.kit.suit, game.player.katana.drawn {
                katanaPressed = true
            } else {
                slotRequest = game.player.switchTarget
            }
        case .scope:
            sprintDropsAim = false
            if game.player.alive {
                // Aim on hold: a press only ever raises the sights, and letting go brings them down (`aimReleased`).
                if !(controls.holdAim && game.player.scoped) { scopePressed = true }
            } else if !presenter.falling {
                presenter.spectateNext(-1)
            }
        // Reload's input held. In a mech (where nothing is dropped) that climbs out: a tap vents.
        case .drop:
            if game.player.alive, game.mech(piloting: game.player) != nil {
                usePressed = true
            } else {
                dropPressed = true
            }
        case .use: useNow()
        case .attachment: if game.player.alive { attachmentPressed = true }
        case .lightSwitch: if game.player.alive { lightPressed = true }
        // Not while they are still falling: whoever dies shooting is still clicking.
        case .fire: if !game.player.alive && !presenter.falling { presenter.spectateNext() }
        // The knife (in the anti-mech suit, which has none, the grapple; piloting, even in the suit, the mech's strike);
        // dead, the spectate view, as V always did.
        case .melee:
            if game.player.alive && game.player.kit.suit && pilotedMech == nil {
                grapplePressed = true
            } else if game.player.alive {
                meleePressed = true
            } else if !presenter.falling {
                presenter.cycleSpectateMode()
                saveSpectateMode()
            }
        default: break
        }
    }

    /// Use pressed: a death box opened in the inventory, a buy station's shop, or the press sent on to the match (to pick
    /// up, revive, defuse, climb in, grab a zipline).
    private func useNow() {
        if hijacked { return }
        if let p = game.player, game.mashes(p) {
            usePressed = true
            return
        }
        // A death box: opened in the inventory, to take from.
        if game.hasInventory, let p = game.player, p.alive, !p.kit.downed, let i = game.royaleUseTarget(p), game.royale?.loot[i].type == .box {
            hud.showBuy = false
            explosiveInput.reset()
            healInput.reset()
            inventoryScreen.open(box: i)
            return
        }
        // At a buy station with nothing else to use: its shop (a controller has no Buy button of its own).
        if game.hasInventory, let p = game.player, p.alive, !p.kit.downed, game.canBuy, game.royaleUseTarget(p) == nil,
           game.reviveTarget(p) == nil, game.mechToBoard(p) == nil, !game.mashes(p) {
            hud.showBuy = true
            return
        }
        usePressed = true
    }

    /// Mech Killstreak: the mech to come in next (`Killstreak.kinds`), kept for the next match too.
    /// The keys that pick in Mech Killstreak's picker: one number key for each mech in `Killstreak.kinds`, in order.
    static let killstreakPickKeys = Array([kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8,
                                           kVK_ANSI_9].prefix(Killstreak.kinds.count))

    private func pickKillstreakMech(_ i: Int) {
        settings.killstreakMech = i
        saveSettings()
        game.buy(Killstreak.pickCode + i)
    }

    /// The match whose mech pick this Mac has told the host of, online (`sendKillstreakPick`).
    private var killstreakPickSent: ObjectIdentifier?

    /// Online, in Mech Killstreak: the host told of the mech this player picked last time as the match starts, and of
    /// a pick again until it has it (two picks in one tick, only the last goes).
    private func sendKillstreakPick() {
        guard game.role == .client, let p = game.player, game.pendingBuy == 0 else { return }
        guard let k = game.royale?.killstreak, k.winner == nil else { return }
        if killstreakPickSent != ObjectIdentifier(k) {
            killstreakPickSent = ObjectIdentifier(k)
            game.buy(Killstreak.pickCode + settings.killstreakMech)
        } else if let want = k.pendingPick, k.picks[p.id] != want, game.time - k.pendingSentAt > 0.6 {
            game.buy(Killstreak.pickCode + Killstreak.index(of: want))
        }
    }

    /// Downpour: down or not in yet, with nothing else open over the match: the station picker is up
    /// (`HUD.drawDownpourPicker`).
    private var downpourPicking: Bool {
        guard screen == .playing, let p = game.player, game.downpourWaiting(p) else { return false }
        return !overlayOpen && chatInput == nil
    }

    /// Downpour: where to come in picked (-1, nearest the fight), from the picker.
    private func pickDownpourStation(_ k: Int) {
        if game.buy(Game.downpourPickCode(k)) { game.onSound?(.buy) }
    }

    /// Downpour's picker on a controller: the d-pad steps through nearest the fight and the side's stations, A picks.
    private func downpourPickerPad(_ b: PadButton) {
        guard let p = game.player else { return }
        let options = [-1] + game.downpourPickable(side: p.squad)
        let at = options.firstIndex(of: hud.pickerFocus ?? game.downpourPicked(p)) ?? 0
        switch b {
        case .dpadUp, .dpadLeft: hud.pickerFocus = options[(at + options.count - 1) % options.count]
        case .dpadDown, .dpadRight: hud.pickerFocus = options[(at + 1) % options.count]
        case .a: pickDownpourStation(options[at])
        default: break
        }
    }

    /// Online, in Downpour: the station picked asked for again until the host has it.
    private func sendDownpourPick() {
        guard game.role == .client, let p = game.player, game.pendingBuy == 0, let d = game.royale?.downpour else { return }
        if let want = d.pendingSpawn, (d.spawnAt[p.id] ?? -1) != want, game.time - d.pendingSpawnSentAt > 0.6 {
            game.buy(Game.downpourPickCode(want))
        }
    }

    /// A buy station's shop on screen, with the explosive and heal wheels put away.
    private func openShop() {
        inventoryScreen.close()
        explosiveInput.reset()
        healInput.reset()
        hud.showBuy = true
    }

    private func finishCapture(_ code: Int) {
        guard let action = capturing else { return }
        controls.bind(action, to: code)
        capturing = nil
        saveControls()
    }

    private func saveControls() {
        if !selfTesting { controls.save() }
    }

    /// Naming a soldier on the soldiers screen starts from nothing; left empty, it keeps the name it had.
    private func startNaming() {
        namingBefore = savedName
        savedName = ""
        editingName = true
    }

    private func finishNaming() {
        editingName = false
        if let before = namingBefore, savedName.trimmingCharacters(in: .whitespaces).isEmpty { savedName = before }
        namingBefore = nil
        saveProfiles()
    }

    private func typeName(_ e: NSEvent) {
        let code = Int(e.keyCode)
        if code == kVK_Return || code == kVK_Escape {
            finishNaming()
        } else if code == kVK_Delete {
            if !savedName.isEmpty { savedName.removeLast() }
        } else if let c = e.characters, savedName.count < 16 {
            // The on-screen font only has plain ASCII.
            savedName += c.filter { $0.isASCII && !$0.isNewline && $0.asciiValue.map { $0 >= 32 && $0 < 127 } == true }
        }
        saveProfiles()
        netHost?.hostName = playerName
        netClient?.name = playerName
    }

    // MARK: chat

    /// There's someone to talk to, and the player wants to see it.
    /// Somewhere chat goes: online, or offline during a match for the cheats (`Cheats.swift`).
    private var chatPossible: Bool { (isOnline || screen == .playing) && netClient?.state != .connecting }

    /// The chat key or Return: the box opens, and hidden chat shows again (pressing it is asking for chat).
    private func openChat(key: Int) {
        guard chatPossible, chatInput == nil, !hijacked else { return }
        if !chatVisible { setChatVisible(true) }
        chatInput = ""
        chatOpenKey = key
        // Whatever was held would otherwise carry on with no way of noticing its release.
        held.removeAll()
    }

    private func typeChat(_ e: NSEvent) {
        let code = Int(e.keyCode)
        if e.isARepeat && code == chatOpenKey { return }
        if !e.isARepeat { chatOpenKey = nil }
        switch code {
        case kVK_Escape:
            chatInput = nil
        case kVK_Return, kVK_ANSI_KeypadEnter:
            guard !e.isARepeat else { return }
            if let text = chatInput {
                if let cheat = Cheat.parse(text), screen == .playing {
                    useCheat(cheat)
                } else if isOnline {
                    netHost?.say(text)
                    netClient?.say(text)
                } else if let clean = ChatLine.clean(text) {
                    game.addChat(name: playerName, team: game.player?.team ?? .attackers, text: clean)
                }
            }
            chatInput = nil
        case kVK_Delete:
            if chatInput?.isEmpty == false { chatInput?.removeLast() }
        default:
            guard !e.modifierFlags.contains(.command), !e.modifierFlags.contains(.control), let c = e.characters else { return }
            let printable = c.filter { $0.asciiValue.map { $0 >= 32 && $0 < 127 } == true }
            chatInput = String(((chatInput ?? "") + printable).prefix(ChatLine.maxLength))
        }
    }

    /// A cheat typed in chat: run here offline or when hosting, and said in chat so that everyone in the match knows.
    /// Someone else's match is theirs: a client is told so.
    private func useCheat(_ c: Cheat) {
        guard let p = game.player else { return }
        if netClient != nil {
            game.addChat(name: "CHEATS", team: p.team, text: "only in a match you host or play offline")
            return
        }
        let said = "used \(c.rawValue): " + game.runCheat(c, for: p)
        if let host = netHost {
            host.say(said)
        } else {
            game.addChat(name: playerName, team: p.team, text: said)
        }
    }

    private func setChatVisible(_ on: Bool) {
        chatVisible = on
        if !on { chatInput = nil }
        if !selfTesting { UserDefaults.standard.set(on, forKey: GameView.chatKey) }
    }

    override func keyUp(with e: NSEvent) {
        if ignoringRealInput { return }
        keyReleased(Int(e.keyCode))
    }

    /// A key or mouse button pressed in a match. Reload's, with something in front of them to use, uses it (and held,
    /// keeps using it); one whose row does something else tapped twice or held waits to see which, as a controller
    /// button does (`padPressed`).
    private func keyPressed(_ code: Int) {
        if hijacked { return }
        let action = controls.action(for: code)
        if action == .reload, !overlayOpen, chatInput == nil, let p = game.player, game.hasUseTarget(p) {
            useVia = code
            keyLastTap[code] = nil
            useNow()
            return
        }
        if action?.whenTwice != nil, let last = keyLastTap[code], keyClock - last <= ControllerHolds.doubleTap {
            held.remove(code)
            keyLastTap[code] = nil
            inputPressed(InputCode.keyDouble(code))
            return
        }
        if action?.whenHeld != nil {
            held.remove(code)
            keyHeldFor[code] = 0
            return
        }
        inputPressed(code)
        keyLastTap[code] = keyClock
    }

    private func keyReleased(_ code: Int) {
        held.remove(code)
        held.remove(InputCode.keyHold(code))
        let wasHolding = keyHoldFired.remove(code) != nil
        if keyHeldFor.removeValue(forKey: code) != nil, !wasHolding, screen == .playing {
            inputPressed(code)
            keyLastTap[code] = keyClock
        }
    }

    /// Once a frame: a key held long enough fires its hold, once.
    private func stepKeyHolds(dt: Float) {
        keyClock += dt
        for (code, t) in keyHeldFor {
            let now = t + dt
            keyHeldFor[code] = now
            if now >= ControllerHolds.time && !keyHoldFired.contains(code) {
                keyHoldFired.insert(code)
                guard screen == .playing else { continue }
                held.insert(InputCode.keyHold(code))
                inputPressed(InputCode.keyHold(code))
            }
        }
    }

    override func flagsChanged(with e: NSEvent) {
        if ignoringRealInput { return }
        let code = Int(e.keyCode)
        let flags = e.modifierFlags
        func set(_ on: Bool) {
            if on {
                if capturing != nil && !capturingPad {
                    finishCapture(code)
                    return
                }
                if screen == .playing && !keyboardPlays(code) { return }
                if screen != .playing { usingController = false }
                held.insert(code)
                if screen == .playing { keyPressed(code) }
            } else {
                keyReleased(code)
            }
        }
        switch code {
        case kVK_Shift, kVK_RightShift: set(flags.contains(.shift))
        case kVK_Control, kVK_RightControl: set(flags.contains(.control))
        case kVK_Option, kVK_RightOption: set(flags.contains(.option))
        case kVK_CapsLock: set(flags.contains(.capsLock))
        default: break
        }
    }

    private static let fieldOfViewKey = "fieldOfView"

    /// The camera's field of view, top to bottom, in steps of two degrees.
    private func setFieldOfView(_ value: Float) {
        let r = Presenter.fieldOfViewRange
        presenter.fieldOfView = Swift.min(Swift.max((value / 2).rounded() * 2, r.lowerBound), r.upperBound)
        if !selfTesting { UserDefaults.standard.set(presenter.fieldOfView, forKey: GameView.fieldOfViewKey) }
    }

    /// The graphics slider's step, 0 (FASTER) to `GraphicsQuality.top` (BETTER QUALITY, the game as it always looked).
    private var graphicsStep: Int { renderer.quality.step }

    /// The game in its window: the step the player chose, or this Mac's own until they do (`GraphicsQuality.saved`).
    func useSavedGraphics() {
        guard let d = device else { return }
        renderer.quality = .preset(GraphicsQuality.forced ?? GraphicsQuality.saved(device: d))
    }

    /// Takes effect on the next frame; kept unless a self test set it.
    private func setGraphicsStep(_ step: Int) {
        let s = Swift.min(Swift.max(step, 0), GraphicsQuality.top)
        guard s != graphicsStep else { return }
        renderer.quality = .preset(s)
        if !selfTesting { GraphicsQuality.save(s) }
    }

    private func setSensitivity(_ value: Float) {
        let r = GameView.sensitivityRange
        sensitivity = Swift.min(Swift.max(value, r.lowerBound), r.upperBound)
        sensitivityToast = 1.6
        // The self test must not overwrite the player's saved setting.
        if !selfTesting { UserDefaults.standard.set(sensitivity, forKey: GameView.sensitivityKey) }
    }

    private func addMouse(_ e: NSEvent) {
        if ignoringRealInput { return }
        if captured {
            // A match played on a controller: the mouse doesn't aim it.
            if screen == .playing && chosenInput == .controller { return }
            mouseDelta += float2(Float(e.deltaX), Float(e.deltaY))
            if abs(e.deltaX) + abs(e.deltaY) > 1 { usingController = false }
        } else {
            let p = convert(e.locationInWindow, from: nil)
            mouseUI = float2(Float(p.x / bounds.width), Float(1 - p.y / bounds.height))
            usingController = false
        }
    }

    override func mouseMoved(with e: NSEvent) { addMouse(e) }
    override func mouseDragged(with e: NSEvent) { addMouse(e) }
    override func rightMouseDragged(with e: NSEvent) { addMouse(e) }
    override func otherMouseDragged(with e: NSEvent) { addMouse(e) }

    /// A mouse button during play, or being assigned on the controls screen.
    private func mouseButton(_ button: Int) -> Bool {
        let code = InputCode.mouse(button)
        if capturing != nil && !capturingPad {
            finishCapture(code)
            return true
        }
        guard captured else { return false }
        // Swallowed, in a match played on a controller.
        if screen == .playing && chosenInput == .controller { return true }
        usingController = false
        held.insert(code)
        keyPressed(code)
        return true
    }

    override func mouseDown(with e: NSEvent) {
        if ignoringRealInput { return }
        addMouse(e)
        if !mouseButton(0) {
            clicked = true
            mouseHeld = true
        }
    }

    override func mouseUp(with e: NSEvent) {
        if ignoringRealInput { return }
        addMouse(e)
        keyReleased(InputCode.mouse(0))
        mouseHeld = false
        draggingSlider = false
        draggingAdsSlider = false
        draggingGraphics = false
    }

    override func rightMouseDown(with e: NSEvent) {
        if ignoringRealInput { return }
        _ = mouseButton(1)
    }

    override func rightMouseUp(with e: NSEvent) {
        if ignoringRealInput { return }
        keyReleased(InputCode.mouse(1))
    }

    override func otherMouseDown(with e: NSEvent) {
        if ignoringRealInput { return }
        _ = mouseButton(e.buttonNumber)
    }

    override func otherMouseUp(with e: NSEvent) {
        if ignoringRealInput { return }
        keyReleased(InputCode.mouse(e.buttonNumber))
    }

    // MARK: controller

    /// Reads the controller once a frame and turns changes into the same presses a keyboard makes.
    private func pollController(dt: Float) {
        // A PlayStation controller's buttons are named and drawn as its own (`InputCode.padName`). Unplugged, the last
        // one's names stay.
        if controller.connected { InputCode.padStyle = controller.style }
        var state = controller.read()
        // A PlayStation controller's touchpad pressed down does what Create does (the inventory, held the scoreboard),
        // unless the player gave it a row of its own, or is giving it one now.
        if state.pressed.contains(.touchpad), !(capturing != nil && capturingPad), controls.action(for: InputCode.pad(.touchpad)) == nil {
            state.pressed.remove(.touchpad)
            state.pressed.insert(.view)
        }
        padClock += dt
        padMove = applyDeadZone(state.move, controls.moveDeadZone)
        padLook = applyDeadZone(state.look, controls.lookDeadZone)
        var pressedNow = state.pressed.subtracting(padState.pressed)
        let releasedNow = padState.pressed.subtracting(state.pressed)
        padState = state
        if screen == .playing && chosenInput == .keyboardMouse {
            // A match played on the keyboard and mouse: the controller only opens the menu.
            padMove = .zero
            padLook = .zero
            held = held.filter { !InputCode.isPad($0) }
            padHeldFor.removeAll()
            if pressedNow.contains(.menu) { padPressed(.menu) }
            return
        }
        let stickInput = length(padMove) > 0 || length(padLook) > 0
        if !pressedNow.isEmpty || stickInput { usingController = true }
        // Choosing a controller binding: the button pressed binds it (its hold and double tap, where the row has them,
        // come with it). Nothing pressed as it's bound does anything else.
        if let c = capturePad, capturing != nil, capturingPad {
            finishCapture(InputCode.pad(c.button))
            capturePad = nil
            pressedNow.removeAll()
        } else {
            capturePad = nil
        }
        for b in releasedNow {
            held.remove(InputCode.pad(b))
            held.remove(InputCode.padHold(b))
            let wasHolding = padHoldFired.remove(b) != nil
            if padHeldFor.removeValue(forKey: b) != nil, !wasHolding, screen == .playing { padTapped(b) }
        }
        for b in pressedNow { padPressed(b) }
        // A button held long enough: its hold, once.
        for (b, t) in padHeldFor {
            let now = t + dt
            padHeldFor[b] = now
            if now >= ControllerHolds.time && !padHoldFired.contains(b) {
                padHoldFired.insert(b)
                guard screen == .playing else { continue }
                let code = InputCode.padHold(b)
                held.insert(code)
                inputPressed(code)
            }
        }

        // The left stick also moves around menus, repeating while held.
        navCooldown = Swift.max(0, navCooldown - dt)
        if screen != .playing && navCooldown == 0 && length(state.move) > 0.6 {
            navCooldown = 0.22
            if abs(state.move.x) > abs(state.move.y) {
                moveFocus(dx: state.move.x > 0 ? 1 : -1, dy: 0)
            } else {
                moveFocus(dx: 0, dy: state.move.y > 0 ? -1 : 1)
            }
        }
        // In the buy menu and the inventories the left stick moves the pointer, not the soldier: slow near the middle of
        // the stick for small buttons, across the screen in under a second at full push.
        if screen == .playing && overlayOpen {
            let m = Swift.min(length(padMove), 1)
            if m > 0 {
                let size = renderer.ui.size
                let c = (padCursor ?? size * 0.5) + normalize(float2(padMove.x, -padMove.y)) * (m * m * size.y * 1.5 * dt)
                padCursor = simd_clamp(c, .zero, size)
            }
            padMove = .zero
        } else {
            padCursor = nil
        }
    }

    private func padPressed(_ b: PadButton) {
        let code = InputCode.pad(b)
        if capturing != nil {
            if b == .menu || (!capturingPad && b == .b) {
                capturing = nil
            } else if capturingPad {
                capturePad = (b, 0, false)
            }
            return
        }
        if b == .menu {
            handleEscape()
            return
        }
        guard screen == .playing else {
            switch b {
            case .a: padActivate = true
            case .b: handleEscape()
            case .dpadUp: moveFocus(dx: 0, dy: -1)
            case .dpadDown: moveFocus(dx: 0, dy: 1)
            case .dpadLeft: moveFocus(dx: -1, dy: 0)
            case .dpadRight: moveFocus(dx: 1, dy: 0)
            default: break
            }
            return
        }
        held.insert(code)
        if game.matchOver && b == .a {
            if game.role != .client && game.matchResultsShowing { returnToLobby() }
            return
        }
        if b == .a && gameMasterOut {
            returnToLobby()
            return
        }
        // The d-pad steps between choices again, the pointer put away.
        if overlayOpen && [.dpadUp, .dpadDown, .dpadLeft, .dpadRight].contains(b) { padCursor = nil }
        if hud.showBuy {
            held.remove(code)
            // Piloting, Reload's button shuts the shop it opened.
            if controls.action(for: code) == .reload, let p = game.player, game.mech(piloting: p) != nil {
                hud.showBuy = false
                return
            }
            buyCenter.pad(b)
            return
        }
        if inventoryScreen.isOpen {
            held.remove(code)
            inventoryScreen.pad(b, action: controls.action(for: code))
            return
        }
        if teamInventory.isOpen {
            held.remove(code)
            teamInventory.pad(b, action: controls.action(for: code))
            return
        }
        // Downpour's station picker: the d-pad and A choose where to come in.
        if downpourPicking && [.dpadUp, .dpadDown, .dpadLeft, .dpadRight, .a].contains(b) {
            held.remove(code)
            downpourPickerPad(b)
            return
        }
        // Reload and Use on one button, Apex's way: with something in front of them to use (`Game.hasUseTarget`), the press
        // uses it, and held keeps using it (a revive, a defuse); otherwise it reloads, or held drops, as ever.
        if controls.action(for: code) == .reload, let p = game.player, game.hasUseTarget(p) {
            useVia = code
            padLastTap[b] = nil
            useNow()
            return
        }
        // Tapped again soon after a tap: its double tap, if it has one, in place of a second tap or a hold.
        if controls.action(for: InputCode.padDouble(b)) != nil, let last = padLastTap[b], padClock - last <= ControllerHolds.doubleTap {
            held.remove(code)
            padLastTap[b] = nil
            inputPressed(InputCode.padDouble(b))
            return
        }
        // A button that does something else held: wait to see which (`padTapped` on letting go, or the hold).
        if controls.action(for: InputCode.padHold(b)) != nil {
            held.remove(code)
            padHeldFor[b] = 0
            return
        }
        inputPressed(code)
        padLastTap[b] = padClock
        if b == .a && !game.player.alive && !presenter.falling { presenter.spectateNext() }
    }

    /// A button with a hold binding let go before the hold: its tap.
    private func padTapped(_ b: PadButton) {
        guard !hud.showBuy, !inventoryScreen.isOpen, !teamInventory.isOpen, chatInput == nil else { return }
        inputPressed(InputCode.pad(b))
        padLastTap[b] = padClock
        if b == .a && !game.player.alive && !presenter.falling { presenter.spectateNext() }
    }

    /// Moves to the nearest menu item in a direction.
    private func moveFocus(dx: Float, dy: Float) {
        let items = previousMenuItems
        guard focus < items.count else {
            focus = 0
            return
        }
        let cur = items[focus]
        let from = float2(cur.x + cur.z * 0.5, cur.y + cur.w * 0.5)
        let dir = float2(dx, dy)
        var best = -1
        var bestScore = Float.greatestFiniteMagnitude
        for (i, r) in items.enumerated() where i != focus {
            let to = float2(r.x + r.z * 0.5, r.y + r.w * 0.5) - from
            let along = dot(to, dir)
            guard along > 1 else { continue }
            let across = length(to - dir * along)
            let score = along + across * 2.5
            if score < bestScore {
                bestScore = score
                best = i
            }
        }
        if best >= 0 { focus = best }
    }

    func windowLostFocus() {
        if selfTesting { return }
        stepAway()
    }

    func windowGotFocus() {
        if selfTesting { return }
        comeBack()
    }

    /// The player has gone to another window. Alive, the match waits for them in the menu; out of it and only
    /// watching, it goes on without them, until they are in play again (`pauseIfBackInPlay`).
    private func stepAway() {
        held.removeAll()
        guard screen == .playing else { return }
        setCapture(false)
        if let p = game.player, !p.alive {
            watchingFromAway = true
            // Nor may macOS put the game to sleep while its window is covered.
            awayActivity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "A match being watched")
            startNetworkClock()
        } else {
            screen = .paused
        }
    }

    private func comeBack() {
        guard watchingFromAway else { return }
        stopWatchingFromAway()
        if screen == .playing && !overlayOpen && !downpourPicking { setCapture(true) }
    }

    private func stopWatchingFromAway() {
        watchingFromAway = false
        if let a = awayActivity { ProcessInfo.processInfo.endActivity(a) }
        awayActivity = nil
    }

    /// In play again (the next round, or got back up) with the window still not in front: now it waits for them.
    private func pauseIfBackInPlay() {
        guard watchingFromAway else { return }
        if screen != .playing {
            stopWatchingFromAway()
        } else if game.player?.alive ?? true {
            stopWatchingFromAway()
            screen = .paused
        }
    }

    private func setCapture(_ on: Bool) {
        guard on != captured, !(on && watchingFromAway) else { return }
        captured = on
        if selfTesting {
            // Synthetic events only: the real cursor belongs to whoever is at the Mac.
        } else if on {
            // Park the frozen cursor over the window so clicks always land on the game.
            if let w = window, let screen = NSScreen.screens.first {
                let f = w.frame
                CGWarpMouseCursorPosition(CGPoint(x: f.midX, y: screen.frame.height - f.midY))
            }
            NSCursor.hide()
            CGAssociateMouseAndMouseCursorPosition(0)
        } else {
            NSCursor.unhide()
            CGAssociateMouseAndMouseCursorPosition(1)
            held.remove(InputCode.mouse(0))
        }
        mouseDelta = .zero
    }

    /// A quiet match standing still behind the menus.
    private func idleMatch() {
        let sound = game.onSound
        game.onSound = nil
        game.startMatch()
        game.phase = .freeze
        game.phaseTime = 9999
        game.onSound = sound
    }

    /// Puts the player on this character's team, and remembers the choice.
    private func choose(_ c: PlayableCharacter) {
        character = c
        presenter.lineUpSelected = CharacterRoster.all.firstIndex { $0.id == c.id } ?? -1
        netHost?.hostCharacter = c.id
        netClient?.characterId = c.id
        lobbyNotice = ""
        // The stock teams keep the player's side a soldier short, so 5v5 stays 5v5 whichever side they pick.
        let counts = settings.bots.map(\.count)
        if counts == [4, 5] && c.team == .defenders || counts == [5, 4] && c.team == .attackers {
            settings.setBotCount(counts[1], team: .attackers)
            settings.setBotCount(counts[0], team: .defenders)
            saveSettings()
        }
        game.setupTeams(player: c, name: playerName)
        idleMatch()
        // The self test must not overwrite the player's saved setting.
        if !selfTesting { UserDefaults.standard.set(c.id, forKey: GameView.characterKey) }
        profiles.active.wearing = c.id
        saveProfiles()
    }

    private func saveSettings() {
        game.settings = settings
        if !selfTesting { settings.save() }
    }

    /// The weather the last match was played in, so chance makes the next one different.
    private var lastWeather: Weather?

    /// Puts the map, and the picture, under `weather` (nil: the map's own light).
    private func applyWeather(_ weather: Weather?) {
        game.map.setWeather(weather)
        renderer.apply(environment: game.map.environment, area: game.map.playArea)
    }

    /// The weather for a match about to start, as the host picked it (`--weather` overrides it, for testing). The pick
    /// is for this match only: the next one is left to chance again unless the host picks once more.
    private func rollWeather(_ s: MatchSettings) {
        defer { settings.weatherPick = .random; game.settings.weatherPick = .random }
        var weather: Weather?
        if let forced = Weather.forced {
            weather = forced
        } else {
            switch s.weatherPick {
            case .mapOwn: weather = nil
            case .weather(let w): weather = w
            case .random:
                var rng = WeatherRandom(state: UInt64(truncatingIfNeeded: Int64(Date().timeIntervalSince1970 * 1000)))
                weather = Weather.roll(avoiding: lastWeather, using: &rng)
            }
        }
        if Weather.applies(to: game.map.id) { lastWeather = weather }
        applyWeather(weather)
    }

    /// Switches the whole game to another map.
    private func loadMap(_ id: MapID) {
        guard id != game.map.id else { return }
        install(GameMap(id: id))
    }

    /// Puts a built map in place: its geometry uploaded and the game moved onto it.
    private func install(_ map: GameMap) {
        presenter.staticItems = MapBuilder.buildGeometry(map: map, renderer: renderer)
        game.load(map: map)
    }

    /// The royale map from above, made the first time it's wanted on each map.
    private var mapPictures: [MapID: MTLTexture] = [:]
    /// What the announcer has seen of the match so far.
    private var announcer = AnnouncerWatch()
    /// Mech Royale's picture of the same ground bombed flat, made the first time it's wanted.
    private var ruinedMapPictures: [MapID: MTLTexture] = [:]
    /// After a royale: the player's squad on show, then the champions, then the results.
    private func updateRoyaleShowcase(dt: Float) {
        // The player's soldiers stand on the same stage, three at a time.
        if screen == .soldiers && loading == nil {
            let places = soldierPlaces()
            let key = places.map { $0.map { "\($0.character)/\($0.bandanas)" } ?? "-" }.joined(separator: ",")
            if key != soldiersShown || presenter.squadShowcase == nil {
                soldiersShown = key
                presenter.showSoldiers(places)
            }
            showcasedSquad = nil
            hud.showcase = nil
            return
        }
        if soldiersShown != nil {
            soldiersShown = nil
            presenter.showSquad(nil)
        }
        var shown: RoyaleShowcase.Shown?
        if screen == .playing, game.isRoyale, game.matchOver, let r = game.royale {
            royaleEndAge += dt
            shown = RoyaleShowcase.shown(game, r, t: royaleEndAge)
        } else {
            royaleEndAge = 0
        }
        if shown?.squad != showcasedSquad || (shown == nil) != (presenter.squadShowcase == nil) {
            showcasedSquad = shown?.squad
            presenter.showEnd(of: shown?.squad)
        }
        let xs = (0..<3).map { presenter.showcaseScreenX($0) }
        hud.showcase = shown.map { (shown: $0, xs: xs) }
    }

    private func royaleMapPicture() -> MTLTexture? {
        guard game.royale != nil else { return nil }
        if let t = mapPictures[game.map.id] { return t }
        let t = MapPicture.make(device: renderer.device, game: game)
        mapPictures[game.map.id] = t
        return t
    }

    private func ruinedMapPicture() -> MTLTexture? {
        guard game.royale?.hexes != nil else { return nil }
        if let t = ruinedMapPictures[game.map.id] { return t }
        let t = MapPicture.makeRuined(device: renderer.device, game: game)
        ruinedMapPictures[game.map.id] = t
        return t
    }

    /// Starts the match the lobby (or the game master) has set up: for everyone in it when hosting.
    private func beginPlaying() {
        var s = gameMasterPlaying.map { apply($0, to: settings) } ?? settings
        let skill = gameMasterPlaying?.royaleSkill ?? 0.6
        gameMasterMatch = gameMasterPlaying != nil
        // With friends, each side stays the size the game master made it: they take bots' places, rather than making
        // their side bigger.
        if let plan = gameMasterPlaying, netHost != nil, !plan.kind.isRoyale {
            let people = LobbyPacket.people(lobbyPlayers)
            for t in [Team.attackers, .defenders] {
                let side = plan.bots[t.rawValue].count + (t == character.team ? 1 : 0)
                s.bots[t.rawValue] = Array(plan.bots[t.rawValue].prefix(Swift.max(side - people[t.rawValue], 0)))
            }
        }
        if netHost != nil {
            startOnlineMatch(with: s, skill: skill)
        } else {
            beginPlaying(with: s, skill: skill)
        }
    }

    private func beginPlaying(with settings: MatchSettings, skill: Float) {
        game.settings = settings
        rollWeather(settings)
        gameMasterOutTime = 0
        if game.map.royale != nil {
            // The big maps are always a battle royale: the player and the bots chosen in the lobby, in squads of the
            // size chosen there (the last one or two short), the player leading the first; or solo.
            // Big Austin is Mech Royale (`HexRoyale.swift`), always with the most players a match holds.
            game.royaleHexes = game.map.id == .austin
            let seed = UInt64(Date().timeIntervalSince1970)
            if game.zombieMode {
                // Zombie mode: one squad, the player and bots for the rest (`Zombies.swift`).
                let n = Swift.min(Swift.max(settings.zombieSquad, 1), MatchSettings.zombieSquadMax)
                game.setupRoyale(player: character, name: playerName, size: n, players: n, seed: seed, skill: Swift.max(skill, 0.65))
            } else if game.killstreakMode {
                // Mech Killstreak: the squads chosen, the player leading the first (`MechKillstreak.swift`).
                let size = settings.royaleSquadSize
                game.setupRoyale(player: character, name: playerName, size: size, players: settings.killstreakSquads * size, seed: seed, skill: skill)
            } else if game.downpourMode {
                // Downpour: two sides of the size chosen, the player on the first (`Downpour.swift`).
                let side = settings.downpourSide
                game.setupRoyale(player: character, name: playerName, size: side, players: side * 2, seed: seed, skill: skill)
            } else {
                game.setupRoyale(player: character, name: playerName, size: settings.royaleSquadSize,
                                 players: game.royaleHexes ? HexRules.players : 1 + settings.royaleBots,
                                 seed: game.royaleHexes ? game.freshHexSeed(seed) : seed, skill: skill)
            }
            aimAssist.reset()
            presenter.showMenuCamera = false
            screen = .playing
            setCapture(true)
            enterPlay()
            return
        }
        game.royale = nil
        game.setupTeams(player: character, name: playerName)
        aimAssist.reset()
        presenter.showMenuCamera = false
        game.startMatch()
        screen = .playing
        setCapture(true)
        enterPlay()
    }

    // MARK: frame loop

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    private func isHeld(_ action: GameAction) -> Bool {
        held.contains(controls.keyboardCode(action)) || held.contains(controls.padCode(action))
    }

    /// Aim on hold: the aim input let go this frame with the sights still up, so they come down.
    private var aimWasHeld = false
    private func aimReleased() -> Bool {
        let down = isHeld(.scope)
        defer { aimWasHeld = down }
        guard controls.holdAim, aimWasHeld, !down, let p = game.player, p.alive else { return false }
        return p.scoped
    }

    /// Sprint on toggle: a press turns it on and it stays on until they stop going forward, crouch, aim down the sights,
    /// shoot or press it again.
    private var sprintToggled = false
    private var sprintWasHeld = false
    private func sprintHeld() -> Bool {
        let down = isHeld(.sprint)
        defer { sprintWasHeld = down }
        let me = game.player
        // Sprint pressed while aimed brings the sights down (Apex's way), and the sprint follows as they come down. Not
        // in a mech, where aiming's press fires rockets; not on auto sprint, where the key only jogs.
        if down && !sprintWasHeld && !controls.autoSprint, let p = me, p.alive, p.scoped, game.mech(piloting: p) == nil {
            scopePressed = true
            sprintDropsAim = true
        }
        if sprintDropsAim && me?.scoped != true && (me?.adsT ?? 0) <= 0 { sprintDropsAim = false }
        // Auto: always sprinting (movement only sprints going forward, standing and unscoped); the key holds them to a jog.
        if controls.autoSprint {
            sprintToggled = false
            return !down
        }
        guard controls.toggleSprint else { return down }
        if down && !sprintWasHeld { sprintToggled.toggle() }
        let forward = isHeld(.forward) || padMove.y > 0.3
        let p = game.player
        let aimed = !sprintDropsAim && (p?.scoped == true || (p?.adsT ?? 0) > 0)
        if !forward || isHeld(.crouch) || isHeld(.fire) || aimed { sprintToggled = false }
        return sprintToggled
    }

    /// The ping key this frame: the middle mouse button pings too while nothing else has it. While the wheel is up it
    /// takes the mouse and the stick, and the view holds still.
    private func stepPing(dt: Float) -> PingIntent? {
        let middle = InputCode.mouse(2)
        let middleFree = held.contains(middle) && controls.action(for: middle) == nil
        // (Flying SYLVARA on a controller: RB rolls instead.)
        let rolling = padPlays && game.player.alive && game.mech(piloting: game.player).map { $0.isSylvara && $0.aloft } == true
        let down = !overlayOpen && !hijacked && game.player.alive && !rolling && (isHeld(.ping) || middleFree)
        let stick = float2(padLook.x, -padLook.y) * (900 * dt)
        let intent = pingInput.step(down: down, look: mouseDelta + stick, dt: dt)
        if pingInput.wheelOpen {
            mouseDelta = .zero
            padLook = .zero
        }
        return intent
    }

    /// PHASM's grenade input: a cluster grenade taken in hand, or put away again.
    private func takeCluster(_ m: Mech) {
        if m.phasm.grenadeOut {
            m.phasm.grenadeOut = false
            m.phasm.grenadeAim = false
        } else if !m.has(.cluster) {
            hud.notice("BUY CLUSTER GRENADES AT A STATION")
        } else if m.phasm.clusters <= 0 {
            hud.notice("NEXT CLUSTER IN \(Int((m.clusterEvery - m.phasm.clusterT).rounded(.up))) s")
        } else {
            m.phasm.grenadeOut = true
            clusterFireWas = isHeld(.fire)
        }
    }

    /// A cluster grenade in PHASM's hand this frame: Fire held winds it up and shows its path (`Game.throwPath`), and let
    /// go throws it; the sights' input calls that off. The pistol doesn't fire meanwhile.
    private func stepPhasmGrenade(_ cmd: inout UserCmd, dt: Float) {
        let p = game.player!
        let mine = p.alive ? game.mech(piloting: p) : nil
        for m in game.mechs where m.isPhasm {
            if m !== mine || m.phasm.clusters <= 0 || overlayOpen || m.inRift {
                m.phasm.grenadeOut = false
                m.phasm.grenadeAim = false
            }
            if m === mine, m.phasm.grenadeOut {
                if cmd.fire {
                    if !clusterFireWas && m.phasm.throwCool <= 0 && m.phasm.throwT <= 0 {
                        m.phasm.grenadeAim = true
                        game.onSound?(.grenadePin)
                    }
                    if cmd.scopeToggle && m.phasm.grenadeAim {
                        m.phasm.grenadeAim = false
                        cmd.scopeToggle = false
                    }
                } else if m.phasm.grenadeAim {
                    m.phasm.grenadeAim = false
                    m.phasm.grenadeOut = false
                    cmd.grenade = true
                }
                clusterFireWas = cmd.fire
                cmd.fire = false
            }
            let raised: Float = m.phasm.grenadeAim ? 1 : m.phasm.grenadeOut ? 0.45 : 0
            m.phasm.grenadeRaise += (raised - m.phasm.grenadeRaise) * Swift.min(1, dt * 14)
            if m.phasm.grenadeRaise < 0.01 { m.phasm.grenadeRaise = 0 }
        }
    }

    /// The grenade's input this frame: a tap takes the one selected in hand, or puts it away (Fire held then shows its
    /// path, and let go throws it: `Game.weaponLogic`); a launcher or the mobile station is used;
    /// held, the wheel, while up, takes the mouse and the stick as the ping wheel does, and letting go on one selects it
    /// and takes it in hand.
    private func stepExplosive(dt: Float) {
        let p = game.player!
        let down = !overlayOpen && !hijacked && p.alive && !p.kit.downed && !p.kit.aboard && game.mech(piloting: p) == nil && isHeld(.grenade)
        let stick = float2(padLook.x, -padLook.y) * (900 * dt)
        let intent = explosiveInput.step(down: down, look: mouseDelta + stick, dt: dt)
        if explosiveInput.wheelOpen {
            mouseDelta = .zero
            padLook = .zero
        }
        switch intent {
        case .use?:
            switch p.explosive {
            case let e?: useExplosive(e)
            case nil: hud.notice("NOTHING TO THROW")
            }
        case let .pick(e)?:
            guard p.carries(e) else { return }
            if p.explosivePick != e {
                p.explosivePick = e
                sendPicks()
            }
            useExplosive(e)
        case nil:
            break
        }
    }

    /// The heal button this frame: a tap uses the heal in the slot; held, its wheel takes the mouse and the stick as the
    /// explosive's does, and letting go on one puts it in the slot and uses it.
    private func stepHeal(dt: Float) {
        let p = game.player!
        let down = game.hasInventory && !overlayOpen && !hijacked && p.alive && !p.kit.downed && !p.kit.aboard && game.mech(piloting: p) == nil && isHeld(.healUse)
        let stick = float2(padLook.x, -padLook.y) * (900 * dt)
        let intent = healInput.step(down: down, look: mouseDelta + stick, dt: dt)
        if healInput.wheelOpen {
            mouseDelta = .zero
            padLook = .zero
        }
        switch intent {
        case .use?:
            if p.kit.bag.count(p.heal.item) > 0 { healRequest = p.heal.rawValue } else { hud.notice("NO HEALS") }
        case let .pick(c)?:
            guard p.kit.bag.count(c.item) > 0 else { return }
            if p.healPick != c {
                p.healPick = c
                sendPicks()
            }
            healRequest = c.rawValue
        case nil:
            break
        }
    }

    /// The explosive slot used: a grenade or a launcher taken in hand (or, already in hand, put away), the mobile station
    /// planted.
    private func useExplosive(_ e: Explosive) {
        let p = game.player!
        let back = p.swapTarget(before: heldBefore)
        switch e {
        case .frag: slotRequest = p.grenadeInHand == 1 ? back : 2
        case .flash: slotRequest = p.grenadeInHand == 2 ? back : 3
        // A smoke in hand (`Smoke.swift`).
        case .smoke: slotRequest = p.grenadeInHand == 3 ? back : 6
        case .rocketLauncher: slotRequest = p.holding == 5 ? back : 5
        // The underbarrel launcher fires straight from the gun in hand, as its attachment input does.
        case .grenadeLauncher: attachmentPressed = true
        case .station:
            if !game.plantFromBuyKey() { hud.notice("FIND LEVEL OPEN GROUND TO PLANT THE MOBILE STATION") }
        }
    }

    /// The heal and explosive picked go to the host, for its bots and for whoever watches (`InvAction.pick`).
    private func sendPicks() {
        guard let p = game.player else { return }
        invQueue.removeAll { if case .pick = $0 { return true } else { return false } }
        invQueue.append(.pick(heal: p.healPick.rawValue, explosive: p.explosivePick.rawValue))
    }

    private func playerCmd(dt: Float) -> UserCmd {
        let p = game.player!
        let pingIntent = stepPing(dt: dt)
        stepExplosive(dt: dt)
        stepHeal(dt: dt)
        var cmd = UserCmd()
        // Aimed, through any sight or scope, the ADS sensitivity takes over from the hip's; and the turn is slowed by
        // just as much as the view is brought in, so the picture moves at the same speed through a 6x scope as at the
        // hip (`Presenter.viewZoom`).
        let throughSniper = p.throughScope && p.sight.isScope && !p.weapon.hasScope
        let aimed = Swift.max(presenter.adsPose, p.throughScope ? 1 : 0)
        let zoom = presenter.viewZoom
        let scale = lerp(sensitivity, mouseAdsSensitivity, aimed) * zoom
        var yaw = p.yaw
        var pitch = p.pitch
        let firing = isHeld(.fire) && !overlayOpen
        if !overlayOpen {
            yaw = wrapAngle(yaw - mouseDelta.x * scale)
            pitch = pitch - mouseDelta.y * scale

            // Right stick: the base speed over nearly all of its travel, with only a gentle curve near the centre for
            // fine aim, so it answers at once; and the boost on top when it is held right over, there almost
            // immediately rather than after a wind-up.
            let magnitude = length(padLook)
            var look = lookResponse(padLook, curve: controls.stickCurve)
            lookBoost = magnitude > 0.9 ? Swift.min(1, lookBoost + dt / 0.1) : Swift.max(0, lookBoost - dt * 8)
            // The boost at full stick, but not through a scope's picture.
            let boost: Float = p.throughScope ? 1 : 1 + controls.fullStickBoost * lookBoost
            let rate = 3.6 * lerp(controls.padSensitivity, controls.padAdsSensitivity, aimed) * zoom * boost
            // Aim assist only ever for a match played on the controller.
            if padPlays {
                let assist = aimAssist.update(game: game, me: p, strength: controls.aimAssistStrength, stickActive: magnitude > 0,
                                              moving: length(padMove) > 0.1, firing: firing, dt: dt)
                look *= assist.lookScale
                yaw = wrapAngle(yaw + assist.yaw)
                pitch += assist.pitch
                aimAssistTarget = assist.target
            } else {
                aimAssist.reset()
                aimAssistTarget = nil
            }
            yaw = wrapAngle(yaw - look.x * rate * dt)
            pitch += (controls.invertY ? -look.y : look.y) * rate * dt
            pitch = Swift.min(Swift.max(pitch, -1.5), 1.5)
        }
        mouseDelta = .zero
        // Breathing, through the FAL's scope: the view drifts in a slow figure of eight, more standing than crouched,
        // more after running about. Applied as the change since last frame, so the player's own aim is kept; it
        // settles back once the scope comes down.
        scopeSwayT += dt
        var swayAmount: Float = 0
        if throughSniper {
            let still: Float = p.crouch > 0.5 ? 0.0011 : 0.0019
            let moving: Float = saturate(length(float2(p.vel.x, p.vel.z)) / 4)
            swayAmount = still * (1 + moving)
        }
        let st: Float = scopeSwayT
        let swayX: Float = sin(st * 1.05) * 0.8 + sin(st * 0.37) * 0.35
        let swayY: Float = sin(st * 2.1) * 0.45 + cos(st * 0.83) * 0.55
        let swayTarget = float2(swayX, swayY) * swayAmount
        let swayGoal = throughSniper ? swayTarget : float2.zero
        let swayNext = scopeSway + (swayGoal - scopeSway) * Swift.min(1, dt * 5)
        yaw = wrapAngle(yaw + swayNext.x - scopeSway.x)
        pitch = Swift.min(Swift.max(pitch + swayNext.y - scopeSway.y, -1.5), 1.5)
        scopeSway = swayNext
        cmd.yaw = yaw
        cmd.pitch = pitch
        if isHeld(.forward) { cmd.forward += 1 }
        if isHeld(.back) { cmd.forward -= 1 }
        if isHeld(.right) { cmd.strafe += 1 }
        if isHeld(.left) { cmd.strafe -= 1 }
        cmd.forward = Swift.min(Swift.max(cmd.forward + padMove.y, -1), 1)
        cmd.strafe = Swift.min(Swift.max(cmd.strafe + padMove.x, -1), 1)
        cmd.jump = isHeld(.jump)
        // C has always crouched too, unless it's been given another job.
        cmd.crouch = isHeld(.crouch) || (held.contains(kVK_ANSI_C) && controls.action(for: kVK_ANSI_C) == nil)
        cmd.sprint = sprintHeld()
        cmd.fire = firing
        // Reload's button held for a Use it started (`useVia`) uses, and doesn't reload.
        let usingVia = useVia.map { held.contains($0) } ?? false
        if !usingVia { useVia = nil }
        cmd.reload = reloadPressed || (isHeld(.reload) && !usingVia)
        reloadPressed = false
        cmd.use = usePressed || usingVia
        usePressed = false
        if aimReleased() { scopePressed = true }
        cmd.scopeToggle = scopePressed
        // Right click held in the suit: the katana on guard (it does nothing else while the katana is out). Held piloting the
        // cleric: its shield up (`MechCleric.swift`).
        cmd.katanaGuard = (game.player.kit.suit || game.mech(piloting: game.player).map { $0.isCleric || $0.isRaijin } == true) && isHeld(.scope)
        scopePressed = false
        noteHeld()
        cmd.selectSlot = slotRequest
        slotRequest = nil
        cmd.drop = dropPressed
        dropPressed = false
        cmd.grenade = grenadePressed
        cmd.impactFuse = controls.grenadeImpact
        cmd.shoulderView = controls.mechThirdPerson
        grenadePressed = false
        cmd.flash = flashPressed
        flashPressed = false
        cmd.smoke = smokePressed
        smokePressed = false
        cmd.heal = healRequest
        healRequest = nil
        cmd.inv = invQueue.isEmpty ? nil : invQueue.removeFirst()
        cmd.grapple = grapplePressed
        grapplePressed = false
        // What the crosshair is on, seen from where the camera is (over the shoulder, in the suit).
        if let intent = pingIntent {
            let f = renderFrameData
            cmd.ping = game.resolvePing(intent, by: p, eye: f.eye, dir: viewForward(yaw: f.yaw, pitch: f.pitch))
        }
        cmd.melee = meleePressed
        meleePressed = false
        cmd.attachment = attachmentPressed
        cmd.lightSwitch = lightPressed
        attachmentPressed = false
        lightPressed = false
        cmd.katana = katanaPressed
        katanaPressed = false
        cmd.roll = rollRequest
        rollRequest = 0
        // A menu opened over a throw being aimed calls it off.
        if overlayOpen && p.throwAim { cmd.scopeToggle = true }
        stepPhasmGrenade(&cmd, dt: dt)
        lastPlayerCmd = cmd
        return cmd
    }

    private var drawCount = 0
    var recordFrameTimes = false
    var frameTimes: [Float] = []

    /// `--fullscreen-test`: a muted 32v32 fight already under way, playing itself. Saves nothing and ignores the keyboard.
    func startFightForMeasuring() {
        selfTesting = true
        audio.muted = true
        settings = MatchSettings()
        settings.map = .foundry
        settings.setBotCount(32, team: .attackers)
        settings.setBotCount(32, team: .defenders)
        loadMap(settings.map)
        game.settings = settings
        game.playerAutopilot = true
        game.setupTeams(player: character, name: playerName)
        game.startMatch()
        game.phaseTime = 0
        for _ in 0..<(60 * 15) { game.update(dt: 1 / 60, playerCmd: nil) }
        presenter.showMenuCamera = false
        screen = .playing
    }

    /// Advances the game by one step. Online, this keeps running when the window is hidden or the menu is open,
    /// because other people are still playing.
    private func simulate(dt: Float) {
        lastSimulation = CACurrentMediaTime()
        pauseIfBackInPlay()
        // Nothing moves behind the loading screen: the match before is over and the next isn't there yet.
        if loading != nil {
            mouseDelta = .zero
            // Anyone who joined is kept in touch while the next match gets ready.
            if let h = netHost {
                h.gameMaster = true
                h.pump()
                h.flush(dt: dt)
            }
            return
        }
        // Whether the match being played (or, in the lobby, the next) counts for badges, for anyone who joined.
        netHost?.gameMaster = inMatch ? gameMasterMatch : settings.gameMaster
        pollController(dt: dt)
        stepKeyHolds(dt: dt)
        watchController()
        switch screen {
        case .playing:
            flyFreeCamera(dt: dt)
            var cmd = playerCmd(dt: dt)
            // The player stands still with their last aim while the cards are up, like everyone else.
            // Likewise while they're typing.
            if game.highlightAge != nil || chatInput != nil { cmd = UserCmd(yaw: cmd.yaw, pitch: cmd.pitch) }
            // Hijacked, nothing gets through but where they look, and whatever was open closes as SYLVARA takes it.
            if hijacked { cmd = UserCmd(yaw: cmd.yaw, pitch: cmd.pitch) }
            stepGame(dt: dt, cmd: cmd)
            if hijacked { closeForHijack() }
            rumbleForHurt()
            hud.showScoreboard = isHeld(.scores) && !hijacked
            if !game.canBuy { hud.showBuy = false }
            // Joining a territory match starts with choosing a class.
            if game.mode == .territory && game.phase == .freeze {
                if !classMenuOffered {
                    classMenuOffered = true
                    hud.showBuy = true
                }
            } else if game.phase != .freeze || game.mode != .territory {
                classMenuOffered = false
            }
        case .paused:
            mouseDelta = .zero
            if isOnline {
                // The soldier stands still with their last aim while this player is in the menu.
                let p = game.player!
                stepGame(dt: dt, cmd: UserCmd(yaw: p.yaw, pitch: p.pitch))
            }
        case .lobby, .soldiers, .multiplayer, .menu, .bots, .settings, .locker, .creator:
            mouseDelta = .zero
            if isOnline { stepGame(dt: dt, cmd: nil) }
        }
        stepVoice()
        checkOnlineState()
        // The host decides when it's over. A client follows when the host says so.
        if netClient == nil && inMatch && game.resultsTime >= Game.resultsHoldTime { returnToLobby() }
        // Under the game master, a royale the player is out of moves on to the next match after a little while.
        if gameMasterOut && screen == .playing {
            gameMasterOutTime += dt
            if gameMasterOutTime >= GameView.gameMasterOutWait { returnToLobby() }
        } else {
            gameMasterOutTime = 0
        }
    }

    /// Voice: the microphone is open only while the talk key is held in a game with other people in it. What it hears
    /// goes to the host, who passes it to the speaker's team (or to everyone, in the lobby).
    private func stepVoice() {
        let now = CACurrentMediaTime()
        guard isOnline else {
            if voice.mic != .idle || !talking.isEmpty { voice.stop() }
            talking = []
            hud.talkers = []
            hud.micNote = ""
            hud.talking = false
            return
        }
        voice.enabled = controls.voiceOn
        let wants = controls.voiceOn && isHeld(.talk) && chatInput == nil && !editingName && capturing == nil && !hijacked
        voice.setTalking(wants, now: now)
        for p in voice.takeOutgoing() {
            netHost?.sendVoice(p)
            netClient?.sendVoice(p)
        }
        voice.update(now: now)
        talking = hijacked ? [] : voice.talkers(now: now).map { Int($0) }
        let players = lobbyPlayers
        hud.talkers = talking.map { $0 < players.count ? players[$0].name : "Someone" }
        hud.talking = voice.mic == .live
        switch voice.mic {
        case .blocked: hud.micNote = "Water isn't allowed the microphone: System Settings > Privacy & Security > Microphone"
        case .missing: hud.micNote = "No microphone found"
        default: hud.micNote = ""
        }
    }

    /// Someone's voice from the host: not in a headset SYLVARA has (the host doesn't send it, but one already on its way
    /// as she took it is dropped too).
    private func hearVoice(_ p: VoicePacket) {
        guard !hijacked else { return }
        voice.receive(p, now: CACurrentMediaTime())
    }

    /// SYLVARA takes the player's headset: chat, the inventory, the shop and any wheel close, and stay closed.
    private func closeForHijack() {
        chatInput = nil
        if inventoryScreen.isOpen { inventoryScreen.close() }
        if teamInventory.isOpen { teamInventory.close() }
        hud.showBuy = false
        explosiveInput.reset()
        healInput.reset()
        pingInput.reset()
    }

    /// Hijacked, her feed plays on (its sound in their ears instead of the squad's); otherwise it is put away.
    private func stepHijackFeed(dt: Float) {
        if hijacked {
            if hijackFeed.onClip == nil { hijackFeed.onClip = { [weak self] url, seconds in self?.audio.playFeed(url, seconds: seconds) } }
            hijackFeed.step(dt: dt)
            hud.feed = hijackFeed.texture
        } else if hijackFeed.playing || hud.feed != nil {
            hijackFeed.stop()
            audio.playFeed(nil, seconds: 0)
            hud.feed = nil
        }
    }

    /// The match is going on, whatever menus are open over it.
    private var inMatch: Bool {
        screen == .playing || screen == .paused || (screen == .settings && returnTo == .paused)
    }

    /// While the player is dead, the free camera takes the same inputs that would have moved and aimed them. There is
    /// none in a royale (`Presenter.spectateView`).
    private func flyFreeCamera(dt: Float) {
        guard !game.player.alive, presenter.spectateView == .free else { return }
        var move = float3(padMove.x, 0, padMove.y)
        if isHeld(.forward) { move.z += 1 }
        if isHeld(.back) { move.z -= 1 }
        if isHeld(.right) { move.x += 1 }
        if isHeld(.left) { move.x -= 1 }
        if isHeld(.jump) { move.y += 1 }
        if isHeld(.crouch) { move.y -= 1 }
        let stick = lookResponse(padLook, curve: controls.stickCurve) * 3.6 * controls.padSensitivity * dt
        let look = float2(-mouseDelta.x * sensitivity - stick.x, -mouseDelta.y * sensitivity + (controls.invertY ? -stick.y : stick.y))
        presenter.flyFreeCamera(look: look, move: simd_clamp(move, float3(repeating: -1), float3(repeating: 1)), fast: isHeld(.sprint), dt: dt)
    }

    private static let spectateKey = "spectateMode"

    private func saveSpectateMode() {
        if !selfTesting { UserDefaults.standard.set(presenter.spectateMode.rawValue, forKey: GameView.spectateKey) }
    }

    private func stepGame(dt: Float, cmd: UserCmd?) {
        if let host = netHost {
            host.pump()
            if host.started { game.update(dt: dt, playerCmd: cmd) }
            host.flush(dt: dt)
        } else if let client = netClient {
            client.tick(dt: dt, cmd: cmd)
        } else if cmd != nil {
            game.update(dt: dt, playerCmd: cmd)
        }
    }

    private func checkOnlineState() {
        guard let client = netClient else { return }
        switch client.state {
        case .disconnected(let why):
            leaveOnlineGame(message: why)
        case .playing:
            // The host started: everyone in the lobby goes in together.
            if screen == .lobby || ([.soldiers, .bots, .settings].contains(screen) && returnTo == .lobby) {
                presenter.showMenuCamera = false
                screen = .playing
                setCapture(true)
                enterPlay()
            }
        case .lobby:
            if inMatch { enterLobbyScreen() }
            // The host put this player somewhere other than where they asked to be.
            if client.characterId != character.id, let c = CharacterRoster.character(id: client.characterId) {
                lobbyNotice = "\(character.team.name) was full, so you're playing for the \(c.team.name)."
                character = c
                presenter.lineUpSelected = CharacterRoster.all.firstIndex { $0.id == c.id } ?? -1
            }
        case .connecting:
            break
        }
    }

    /// The display link stops for hidden windows. A match with other people in it can't stop with it, nor one the player
    /// is out of and has left running.
    private func startNetworkClock() {
        guard networkClock == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            guard let self = self, self.isOnline || self.watchingFromAway else { return }
            let now = CACurrentMediaTime()
            let idle = now - self.lastSimulation
            if idle > 0.1 {
                self.lastTime = now
                // All the time that has gone by, or a hidden match would run slow.
                var left = Swift.min(Float(idle), 0.25)
                while left > 0.001 {
                    self.simulate(dt: Swift.min(left, 0.05))
                    left -= 0.05
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        networkClock = timer
    }

    func draw(in view: MTKView) {
        drawCount += 1
        let now = CACurrentMediaTime()
        let raw = Float(now - lastTime)
        lastTime = now
        let dt = fixedFrameTime ?? Swift.min(raw, 0.05)
        if recordFrameTimes { frameTimes.append(raw) }

        fpsAccum += raw
        fpsCount += 1
        if fpsAccum > 0.5 {
            fps = Float(fpsCount) / fpsAccum
            fpsAccum = 0
            fpsCount = 0
        }

        simulate(dt: dt)
        stepLoading(dt: dt)
        recordMatch()
        sendKillstreakPick()
        sendDownpourPick()
        watchZombieNight()
        announceMatch()
        if diagnosticsOn && !selfTesting {
            recorder.frame(game: game, playing: screen == .playing, cmd: lastPlayerCmd, rawDt: raw,
                           online: netHost != nil ? "host" : netClient != nil ? "client" : "offline", network: nil)
        } else {
            recorder.close(game: game, reason: "diagnostics turned off")
        }

        game.ageChat(dt: dt)
        hud.chatShown = (isOnline || screen == .playing) && chatVisible
        hud.chatDraft = chatInput
        presenter.showLineUp = false
        presenter.creatorLook = screen == .creator ? creatorLook.id : nil
        updateRoyaleShowcase(dt: dt)
        let sizePx = offscreenSize ?? view.drawableSize
        if sizePx.height > 0 { presenter.lineUpAspect = Float(sizePx.width / sizePx.height) }

        // The buy center and the inventory free the pointer to be used while one is open.
        inventoryScreen.update(dt: dt)
        teamInventory.update()
        let inventoryOpen = screen == .playing && (inventoryScreen.isOpen || teamInventory.isOpen)
        hud.inventoryOpen = inventoryOpen
        if inventoryOpen != inventoryWasOpen {
            inventoryWasOpen = inventoryOpen
            if inventoryOpen { setCapture(false) } else if screen == .playing && !hud.showBuy && !downpourPicking { setCapture(true) }
        }
        if let opened = buyCenter.sync(open: screen == .playing && hud.showBuy, dt: dt) {
            if opened { setCapture(false) } else if screen == .playing && !inventoryScreen.isOpen && !teamInventory.isOpen && !downpourPicking { setCapture(true) }
        }
        // Downpour's station picker frees the pointer too, to click a station with.
        let picking = downpourPicking
        if picking != pickerWasUp {
            pickerWasUp = picking
            if picking { setCapture(false) } else if screen == .playing && !overlayOpen { setCapture(true) }
        }
        // The locker's gun, drawn by itself: the one being looked at, or the one just out of a pack.
        if screen == .locker {
            let shown = packReveal.map { ($0.skin.kind, $0.skin.id) } ?? (lockerGun, lockerSkin)
            let turn = 0.3 + sin(lockerTime * 0.7) * 0.45
            if shown.0 == WeaponSkin.knifeKind {
                // The knife: its own model, in its finish.
                presenter.showcases = []
                presenter.modelShowcases = [("locker", Knife.model + (WeaponSkin.skin(shown.1).map { "@" + $0.folder } ?? ""), turn)]
            } else {
                presenter.showcases = [("locker", shown.0, shown.1, turn, GunMods())]
                presenter.modelShowcases = []
            }
        } else {
            presenter.showcases = buyCenter.showcases()
            presenter.modelShowcases = buyCenter.modelShowcases()
            presenter.mechShowcases = buyCenter.mechShowcases()
            presenter.suitShowcases = buyCenter.suitShowcases()
        }
        let f = renderFrameData
        presenter.mechThirdPerson = controls.mechThirdPerson
        presenter.suitThirdPerson = controls.suitThirdPerson
        presenter.buildFrame(f, dt: screen == .paused ? 0 : dt)
        hud.spectate = presenter.spectateStatus
        // A flashbang close by leaves the player all but deaf for a few seconds.
        audio.deafness = screen == .playing && game.player.alive ? saturate(game.player.deaf / 2.5) : 0
        audio.setListener(position: f.eye, forward: viewForward(yaw: f.yaw, pitch: f.pitch), dt: dt)
        // Wind, cable and grit under the player's own movement.
        if (screen == .playing || screen == .paused), let p = game.player, p.alive, !p.kit.aboard {
            let speed = length(p.vel)
            let state = p.moveState
            audio.setMovementLoops(wind: state == .skydive ? saturate((speed - 8) / 45) : (state == .air ? saturate((speed - 16) / 30) : 0),
                                   zip: state == .zipline ? saturate(speed / 11) : 0,
                                   slide: state == .slide ? saturate((speed - 2) / 10) : 0, dt: dt)
        } else {
            audio.setMovementLoops(wind: 0, zip: 0, slide: 0, dt: dt)
        }
        // The dropship: its engines and its music while the player is aboard, then the ship flying off.
        let inRoyale = (screen == .playing || screen == .paused) && game.isRoyale
        let aboard = inRoyale && game.player?.kit.aboard == true
        var ship: float3?
        if inRoyale, let r = game.royale, r.phase != .ended, r.shipT < 1 { ship = r.shipPos }
        audio.setDropship(aboard: aboard, ship: ship, dt: dt)
        // The player's own mech humming, whining and turning under them, and SYLVARA's jets (`MechSounds.swift`).
        audio.setMechAmbience(screen == .playing || screen == .paused ? game.mechAmbience(dt: dt) : MechAmbience(), dt: dt)
        // The menus and the lobby have music of their own.
        audio.setLobby(screen != .playing && screen != .paused)
        // Running water near the eye: riffles babbling, the spillway roaring.
        if screen == .playing || screen == .paused, let water = game.map.city?.water {
            audio.setWater(babble: water.loudest(from: f.eye, roar: false), roar: water.loudest(from: f.eye, roar: true), dt: dt)
        } else {
            audio.setWater(babble: nil, roar: nil, dt: dt)
        }
        // Smoke grenades' canisters hissing (`Smoke.swift`): the loudest near the eye.
        if screen == .playing || screen == .paused {
            audio.setSmokeHiss(game.smokes.filter { $0.hiss > 0.01 }.max { $0.hiss / (1 + length($0.origin - f.eye)) < $1.hiss / (1 + length($1.origin - f.eye)) }
                .map { ($0.origin + float3(0, 0.1, 0), $0.hiss) }, dt: dt)
        } else {
            audio.setSmokeHiss(nil, dt: dt)
        }
        // The weather: the rain all round (muffled under a roof), a storm's wind, and thunder after each flash.
        let outdoors = screen == .playing || screen == .paused
        let sky = game.map.environment
        audio.setWeather(rain: outdoors ? sky.rain : 0, wind: outdoors && sky.lightning ? 1 : 0, sheltered: presenter.weather.sheltered, dt: dt)
        if outdoors { presenter.weather.thunder.forEach { audio.thunder(distance: $0) } }
        presenter.weather.thunder.removeAll()
        // A zombie night: the wind and crickets, the lodge's fire, the drone while a wave is on (`ZombieAudio.swift`).
        let zombieNight = (screen == .playing || screen == .paused) && game.zombieMode && game.royale?.zombies != nil
        audio.setZombieNight(on: zombieNight, fire: zombieNight ? game.zombieFirePosition : nil,
                             wave: game.royale?.zombies?.phase == .wave, dt: dt)

        stepHijackFeed(dt: dt)

        let w = Int(sizePx.width), h = Int(sizePx.height)
        guard w > 0, h > 0 else { return }
        let ui = renderer.ui
        let virtualH: Float = 900
        let virtual = float2(virtualH * Float(w) / Float(h), virtualH)
        ui.begin(size: virtual)
        previousMenuItems = menuItems
        menuItems.removeAll(keepingCapacity: true)
        if let l = loading { drawLoading(ui, l) } else if let c = netClient, c.lobby.loading, !c.lobby.started, screen == .lobby {
            if joinedArt == nil { joinedArt = Backdrops.nextLoading() }
            drawJoinedLoading(ui, c.lobby)
        } else {
        joinedArt = nil
        switch screen {
        case .menu:
            drawMainMenu(ui)
        case .soldiers:
            drawSoldiers(ui)
        case .creator:
            if !hideCreatorControls { drawCreator(ui) }
        case .multiplayer:
            drawMultiplayerMenu(ui)
        case .lobby:
            drawLobby(ui)
        case .bots:
            drawBotsMenu(ui)
        case .settings:
            drawSettings(ui)
        case .locker:
            drawLocker(ui, dt: dt)
        case .playing:
            hud.afterMatch = gameMasterPlaying != nil ? "Next match" : "Back to the lobby"
            let picking = downpourPicking
            hud.pickerMouse = picking && !usingController ? mouseUI * ui.size : float2(-1, -1)
            if !usingController || !picking { hud.pickerFocus = nil }
            hud.draw(ui, dt: dt, cameraYaw: f.yaw)
            // A station clicked in Downpour's picker.
            if picking && clicked && !usingController, let hit = hud.pickerRects.first(where: {
                let m = mouseUI * ui.size
                return m.x >= $0.rect.x && m.x <= $0.rect.x + $0.rect.z && m.y >= $0.rect.y && m.y <= $0.rect.y + $0.rect.w
            }) {
                pickDownpourStation(hit.k)
            }
            if gameMasterOut {
                let left = Int(ceil(Swift.max(GameView.gameMasterOutWait - gameMasterOutTime, 0)))
                let who = game.royale?.solo == true ? "YOU'RE OUT" : "YOUR SQUAD IS OUT"
                let note = "\(who), #\(game.player.kit.placement).  NEXT MATCH IN \(left)  -  press Enter to go now"
                // Over the spectating box at the foot of the screen (`HUD.drawSpectating`).
                ui.rect(0, ui.size.y - 140, ui.size.x, 40, float4(0, 0, 0, 0.55))
                ui.text(note, ui.size.x * 0.5, ui.size.y - 132, size: 20, color: float4(1, 0.82, 0.35, 1), align: .center)
            }
            let pointer = usingController ? padCursor : nil
            buyCenter.mouse = mouseUI * ui.size
            buyCenter.clicked = clicked
            buyCenter.usingController = usingController
            buyCenter.pointer = pointer
            buyCenter.activate = buyCenter.activate || padActivate
            buyCenter.draw(ui)
            inventoryScreen.mouse = mouseUI * ui.size
            inventoryScreen.clicked = clicked
            inventoryScreen.mouseHeld = mouseHeld
            inventoryScreen.usingController = usingController
            inventoryScreen.pointer = pointer
            inventoryScreen.draw(ui)
            teamInventory.mouse = mouseUI * ui.size
            teamInventory.clicked = clicked
            teamInventory.usingController = usingController
            teamInventory.pointer = pointer
            teamInventory.draw(ui)
            if let c = pointer, overlayOpen { drawPadCursor(ui, c) }
            if sensitivityToast > 0 {
                sensitivityToast -= dt
                ui.text(String(format: "Mouse sensitivity %.1f", sensitivity * 1000), ui.size.x * 0.5, ui.size.y * 0.72, size: 22,
                        color: float4(1, 1, 1, saturate(sensitivityToast * 2)), align: .center)
            }
        case .paused:
            hud.draw(ui, dt: 0, cameraYaw: f.yaw)
            drawPauseMenu(ui)
        }
        }
        clicked = false
        padActivate = false

        guard let cb = renderer.render(frame: f, width: w, height: h) else { return }
        if offscreenSize == nil, let d = currentDrawable {
            renderer.present(cb, to: d)
        }
        cb.commit()
        if offscreenSize != nil { cb.waitUntilCompleted() }
    }

    /// The controller's pointer: a white ring with a dark edge and an amber middle, plain over any background.
    private func drawPadCursor(_ ui: UIBatch, _ c: float2) {
        ui.disc(c + float2(1, 2), 15, float4(0, 0, 0, 0.35))
        ui.disc(c, 14, float4(0.05, 0.05, 0.06, 0.9))
        ui.disc(c, 12, float4(1, 1, 1, 0.95))
        ui.disc(c, 8.5, float4(0.05, 0.05, 0.06, 0.9))
        ui.disc(c, 4, float4(1, 0.72, 0.25, 1))
    }

    /// Set to draw frames without a window, for pictures of the menus.
    private var offscreenSize: CGSize?
    /// Every frame the same length, for a film taken offscreen (`--showcase`).
    private var fixedFrameTime: Float?
    private var hideCreatorControls = false

    /// `--lobby-shots <dir>`: the new-game screen for each kind of match and for the game master, drawn offscreen.
    /// Nothing is saved: it plays as the self-test does.
    func lobbyShots(directory: String) {
        selfTesting = true
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        offscreenSize = CGSize(width: UIAudit.pixels(1920, 1080).w, height: UIAudit.pixels(1920, 1080).h)
        screen = .lobby
        presenter.showMenuCamera = true
        let shots: [(String, () -> Void)] = [
            ("lobby_charge", { self.pickKind(.charge); self.pickMap(.map(.saltline)) }),
            ("lobby_territory", { self.pickKind(.territory) }),
            ("lobby_royale", { self.pickKind(.royale) }),
            ("lobby_royale_random", { self.pickMap(.random) }),
            ("lobby_mech_royale", { self.pickKind(.mechRoyale) }),
            ("lobby_royale_squads", {
                // Hosting, with friends who have picked squads: on a port of its own, never the game's.
                self.pickMap(.map(.austinCompact))
                self.settings.royaleSquadSize = 3
                self.settings.royaleBots = 59
                self.game.settings = self.settings
                let h = NetHost(game: self.game, hostName: "Gavin", hostCharacter: self.character.id)
                h.start(port: 0, advertise: false)
                self.netHost = h
                self.lobbyPreview = [.init(name: "Gavin", characterId: "rook", isHost: true, level: 12, squad: 2),
                                     .init(name: "Spencer", characterId: "hale", isHost: false, level: 30, squad: 2),
                                     .init(name: "Alex", characterId: "kade", isHost: false, level: 4),
                                     .init(name: "Sam", characterId: "mina", isHost: false, level: 9, squad: 4)]
            }),
            ("lobby_gamemaster", {
                self.netHost?.stop()
                self.netHost = nil
                self.lobbyPreview = nil
                self.settings.gameMaster = true
                self.gameMasterNext = self.gameMaster.next(playerTeam: self.character.team)
            }),
        ]
        for (name, set) in shots {
            set()
            for _ in 0..<3 { draw(in: self) }
            renderer.savePNG(to: "\(directory)/\(name).png")
            print("\(name): \(game.map.id.rawValue)")
        }
        // The main menu, and the loading screen with three of its pictures (`Backdrops`).
        netHost?.stop()
        netHost = nil
        lobbyPreview = nil
        screen = .menu
        for _ in 0..<3 { draw(in: self) }
        renderer.savePNG(to: "\(directory)/menu.png")
        for other in ["rain_01_rain_arrives.jpg", "makes_02_workhorse_hard_rain.jpg"] {
            Backdrops.menuInstead = other
            for _ in 0..<3 { draw(in: self) }
            renderer.savePNG(to: "\(directory)/menu_\(other.prefix(7)).png")
        }
        Backdrops.menuInstead = nil
        let arts = Backdrops.loading
        for (k, i) in [0, arts.count / 2, arts.count - 1].enumerated() where i >= 0 && i < arts.count {
            let plan = gameMaster.next(playerTeam: character.team)
            loading = Loading(plan: plan, needsMap: true, last: k == 1 ? "LAST MATCH: #3 OF 24" : nil, art: arts[i])
            for _ in 0..<3 { draw(in: self) }
            renderer.savePNG(to: "\(directory)/loading_\(k + 1).png")
            print("loading_\(k + 1): \(arts[i].file)")
        }
        loading = nil
        screen = .lobby
        // The game master's next few picks, to see the mix.
        var master = GameMaster()
        for i in 0..<12 {
            let plan = master.next(playerTeam: character.team)
            master.begin(plan)
            master.record(plan, won: i % 3 != 2, place: plan.kind.isRoyale ? Float(i % 4) / 4 : nil)
            print(String(format: "game master %2d: %@  -  %@  (challenge %.2f)", i + 1, plan.title, plan.detail(playerTeam: character.team), master.challenge))
        }
    }

    /// `--creator-shots DIR`: the creator offscreen, with each face to start from and the far ends of what it can do.
    func creatorShots(directory: String) {
        selfTesting = true
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        offscreenSize = CGSize(width: UIAudit.pixels(1920, 1080).w, height: UIAudit.pixels(1920, 1080).h)
        returnTo = .menu
        screen = .soldiers
        openCreator()
        func shot(_ name: String, tab: Int, turn: Float = 0, _ set: (inout CharacterLook) -> Void) {
            set(&creatorLook)
            creatorTab = tab
            presenter.creatorTurn = turn
            for _ in 0..<2 { draw(in: self) }
            presenter.snapCreator()
            for _ in 0..<2 { draw(in: self) }
            renderer.savePNG(to: "\(directory)/\(name).png")
            print("\(name): \(creatorLook.id.count) characters of id")
        }
        for (name, look) in CharacterLook.presets {
            shot("preset_\(name.lowercased())", tab: 1) { $0 = look }
        }
        shot("start", tab: 0) { $0 = CharacterLook.presets[0].1 }
        shot("body_feminine", tab: 2) { l in l = CharacterLook.presets[2].1 }
        shot("body_heavy", tab: 2) { l in l = CharacterLook(); l["weight"] = 1; l["build"] = 1 }
        shot("body_slight", tab: 2) { l in l = CharacterLook(); l["weight"] = -1; l["build"] = -1; l["feminine"] = 0.5 }
        shot("hair_ponytail", tab: 3) { l in l = CharacterLook.presets[2].1; l.hairColor = 5; l.hairCut = 2 }
        shot("hair_long_side", tab: 3, turn: 1.3) { l in l.hairCut = 3; l.hairColor = 7 }
        shot("hair_afro", tab: 3) { l in l.hairCut = 4; l.hairColor = 0 }
        shot("beard_full_crew", tab: 3) { l in l = CharacterLook(); l.headgear = .bare; l.hair = 3; l.beard = 3; l.hairColor = 6 }
        shot("beard_goatee_receding", tab: 3) { l in l.hair = 4; l.beard = 4; l.hairColor = 8 }
        shot("skin_dark", tab: 4) { l in l.skin = 11; l.eyes = 0 }
        shot("skin_bronze", tab: 4) { l in l.skin = 7; l.eyes = 1 }
        shot("skin_porcelain", tab: 4) { l in l.skin = 0; l.eyes = 4 }
        shot("kit_defenders", tab: 5) { l in l.team = .defenders; l.headgear = .helmetAndHeadset }
        shot("face_all_up", tab: 1) { l in l = CharacterLook(); l.headgear = .helmet; for id in CharacterLook.sliderIDs.prefix(30) { l[id] = 1 } }
        shot("face_all_down", tab: 1) { l in for id in CharacterLook.sliderIDs.prefix(30) { l[id] = -1 } }
        shot("face_profile", tab: 1, turn: 1.45) { l in l = CharacterLook.presets[0].1 }
        shot("face_three_quarter", tab: 1, turn: 0.7) { l in l = CharacterLook.presets[4].1 }
        closeCreator(wear: true)
        for _ in 0..<3 { draw(in: self) }
        renderer.savePNG(to: "\(directory)/characters_wearing_own.png")
    }

    /// `--showcase DIR`: made soldiers by themselves, each as a whole-body picture and a portrait, and the frames of a
    /// film of each turning round once (DIR/frames, 30 a second).
    func showcaseShots(directory: String) {
        selfTesting = true
        let frames = directory + "/frames"
        try? FileManager.default.createDirectory(atPath: frames, withIntermediateDirectories: true)
        offscreenSize = CGSize(width: UIAudit.pixels(1920, 1080).w, height: UIAudit.pixels(1920, 1080).h)
        fixedFrameTime = 1.0 / 30
        hideCreatorControls = true
        presenter.creatorCentered = true
        returnTo = .menu
        screen = .soldiers
        openCreator()
        var looks: [(String, CharacterLook)] = []
        func look(_ name: String, _ base: CharacterLook = CharacterLook(), _ set: (inout CharacterLook) -> Void) {
            var l = base
            set(&l)
            looks.append((name, l))
        }
        let preset = Dictionary(uniqueKeysWithValues: CharacterLook.presets)
        look("veteran", preset["Veteran"]!) { _ in }
        look("scout", preset["Scout"]!) { _ in }
        look("bearded", preset["Point"]!) { l in
            l.team = .defenders; l.headgear = .bare; l.skin = 11; l.eyes = 0; l.hair = 3; l.beard = 3; l.hairColor = 0
            l["build"] = 0.7; l["weight"] = 0.3; l["african"] = 0.8
        }
        look("afro") { l in
            l.team = .defenders; l.headgear = .bare; l.skin = 7; l.eyes = 1; l.hair = 2; l.hairCut = 4; l.hairColor = 1; l.beard = 0
            l["feminine"] = 0.9; l["african"] = 0.5; l["cheekbones"] = 0.5; l["lips"] = 0.4; l["weight"] = -0.2
        }
        look("redhead") { l in
            l.team = .attackers; l.headgear = .bare; l.skin = 0; l.eyes = 2; l.hair = 2; l.hairCut = 3; l.hairColor = 7; l.beard = 0
            l["feminine"] = 1; l["european"] = 0.8; l["nose_width"] = -0.3; l["chin_width"] = -0.3; l["build"] = -0.2
        }
        look("elder") { l in
            l.team = .defenders; l.headgear = .bare; l.skin = 1; l.eyes = 4; l.hair = 3; l.hairColor = 8; l.beard = 2
            l["age"] = 0.95; l["european"] = 0.7; l["weight"] = 0.2; l["brow_ridge"] = 0.5; l["nose_length"] = 0.4; l["eye_bags"] = 0.8
        }
        look("sapper", preset["Sapper"]!) { l in l.headgear = .helmet }
        look("medic", preset["Medic"]!) { l in l.headgear = .bare; l.hairCut = 0; l.hairColor = 0 }
        // DIR/looks.txt, if there, replaces them: a name and a look id on each line.
        if let text = try? String(contentsOfFile: directory + "/looks.txt", encoding: .utf8) {
            looks = text.split(separator: "\n").compactMap { line in
                let parts = line.split(separator: " ")
                guard parts.count == 2, let l = CharacterLook(id: String(parts[1])) else { return nil }
                return (String(parts[0]), l)
            }
        }
        for (name, l) in looks { print("look \(name) \(l.id)") }
        func frame(turn: Float, zoom: Float) {
            presenter.creatorTurn = turn
            presenter.creatorZoom = zoom
            presenter.snapCreator()
            draw(in: self)
        }
        var n = 0
        for (name, l) in looks {
            creatorLook = l
            for _ in 0..<3 { frame(turn: 0.45, zoom: 0.12) }   // built, and settled into their stance
            renderer.savePNG(to: "\(directory)/\(name)_body.png")
            frame(turn: 0.4, zoom: 1)
            renderer.savePNG(to: "\(directory)/\(name)_face.png")
            frame(turn: 0, zoom: 0.15)
            let steps = 150
            for i in 0..<steps {
                frame(turn: 2 * .pi * Float(i) / Float(steps), zoom: 0.15)
                renderer.savePNG(to: String(format: "%@/f%05d.jpg", frames, n))
                n += 1
            }
            print("\(name): \(steps) frames")
        }
        print("showcase: \(looks.count) soldiers, \(n) frames")
    }

    /// `--hair-run DIR`: made soldiers with longer hair (and a bob, which stays as styled), side on, the camera following as they stand, run, stop
    /// short, turn and run back: the frames of a film (DIR/frames, 30 a second) of how their hair swings.
    func hairRunShots(directory: String) {
        selfTesting = true
        let frames = directory + "/frames"
        try? FileManager.default.createDirectory(atPath: frames, withIntermediateDirectories: true)
        offscreenSize = CGSize(width: UIAudit.pixels(1920, 1080).w, height: UIAudit.pixels(1920, 1080).h)
        let dt: Float = 1.0 / 30
        fixedFrameTime = dt
        hideCreatorControls = true
        presenter.creatorCentered = true
        returnTo = .menu
        screen = .soldiers
        openCreator()
        let preset = Dictionary(uniqueKeysWithValues: CharacterLook.presets)
        var ponytail = preset["Scout"]!
        ponytail.hairColor = 5
        var long = CharacterLook()
        long.team = .attackers; long.headgear = .bare; long.skin = 0; long.eyes = 2; long.hairCut = 3; long.hairColor = 7; long.beard = 0
        long["feminine"] = 1; long["european"] = 0.8
        var bob = preset["Medic"]!
        bob.headgear = .bare; bob.hairCut = 1; bob.hairColor = 2
        var n = 0
        for (name, look) in [("ponytail", ponytail), ("long", long), ("bob", bob)] {
            creatorLook = look
            var x: Float = -5, speed: Float = 0, turn: Float = .pi / 2
            presenter.creatorStroll = (float3(x, 0, 0), .zero)
            presenter.creatorZoom = 0.3
            // Standing, a run up to speed, a hard stop, a quick turn about, a run back and a stop.
            let plan: [(seconds: Float, speed: Float, turn: Float)] = [
                (1.0, 0, .pi / 2), (2.6, 5.2, .pi / 2), (1.6, 0, .pi / 2), (0.4, 0, -.pi / 2), (1.8, 5.2, -.pi / 2), (1.6, 0, -.pi / 2),
            ]
            for (seconds, want, face) in plan {
                for _ in 0..<Int(seconds / dt) {
                    // Up to speed in a third of a second, stopped in a quarter.
                    speed += Swift.max(-dt * 22, Swift.min(dt * 16, want - speed))
                    turn += Swift.max(-dt * 9, Swift.min(dt * 9, face - turn))
                    let dir: Float = turn > 0 ? 1 : -1
                    x += speed * dir * dt
                    presenter.creatorStroll = (float3(x, 0, 0), float3(speed * dir, 0, 0))
                    presenter.creatorTurn = turn
                    presenter.snapCreator()
                    draw(in: self)
                    renderer.savePNG(to: String(format: "%@/f%05d.jpg", frames, n))
                    n += 1
                }
            }
            print("\(name): to frame \(n)")
        }
        presenter.creatorStroll = nil
    }

    // MARK: self test

    /// Tests play with a career of their own, started from nothing, and never save it.
    private var selfTesting = false {
        didSet {
            guard selfTesting, !oldValue else { return }
            profiles = Profiles(soldiers: [SoldierProfile(name: "Player")], current: "")
            profiles.current = profiles.soldiers[0].id
            applyCareer()
        }
    }
    /// Tests host here, never on the real port: a copy on that port may be someone's real game, and a test client
    /// connecting to this Mac would walk straight into it.
    private var testPort: UInt16?

    /// Drives the real input handlers with synthetic events and reports what the game did.
    func runSelfTest(directory: String) {
        selfTesting = true
        controls = ControlSettings()
        settings = MatchSettings()
        loadMap(settings.map)
        game.settings = settings
        sensitivity = 0.0021   // a known start, whatever the player has saved
        // Report whether macOS is driving this window, then decide how to run frames.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [self] in
            let visible = window?.occlusionState.contains(.visible) ?? false
            print("after 1 s: \(drawCount) display-link frames, window visible: \(visible), key: \(window?.isKeyWindow ?? false), on screen: \(window?.isOnActiveSpace ?? false)")
            if drawCount == 0 {
                print("display link idle: driving frames with a timer")
                isPaused = true
                enableSetNeedsDisplay = false
                Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.draw() }
            }
        }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { failures += 1 }
        }
        func key(_ code: Int, down: Bool) {
            guard let e = NSEvent.keyEvent(with: down ? .keyDown : .keyUp, location: .zero, modifierFlags: [], timestamp: 0,
                                           windowNumber: window?.windowNumber ?? 0, context: nil, characters: "", charactersIgnoringModifiers: "",
                                           isARepeat: false, keyCode: UInt16(code)) else { return }
            self.injecting = true
            if down { keyDown(with: e) } else { keyUp(with: e) }
            self.injecting = false
        }
        func mouse(_ type: NSEvent.EventType, at p: NSPoint) {
            guard let e = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: 0, windowNumber: window?.windowNumber ?? 0,
                                             context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return }
            self.injecting = true
            if type == .leftMouseDown { mouseDown(with: e) } else if type == .leftMouseUp { mouseUp(with: e) } else { mouseMoved(with: e) }
            self.injecting = false
        }
        func shot(_ name: String) {
            // Wait out frames still in flight so the read-back can't catch a half-written texture.
            if let cb = renderer.queue.makeCommandBuffer() {
                cb.commit()
                cb.waitUntilCompleted()
            }
            renderer.savePNG(to: "\(directory)/\(name).png")
        }
        // Steps run in time order, each waiting its gap after the previous one finishes. PNG saves block this
        // thread, and steps on a fixed clock would then fire together with no frames drawn between them.
        var steps: [(t: TimeInterval, run: () -> Void)] = []
        func at(_ t: TimeInterval, _ f: @escaping () -> Void) { steps.append((t, f)) }
        /// Clicks a point given in the UI's own coordinates.
        func clickUI(_ x: Float, _ y: Float) {
            let ui = self.renderer.ui.size
            let p = self.convert(NSPoint(x: CGFloat(x / ui.x) * self.bounds.width, y: CGFloat(1 - y / ui.y) * self.bounds.height), to: nil)
            mouse(.mouseMoved, at: p)
            mouse(.leftMouseDown, at: p)
            mouse(.leftMouseUp, at: p)
        }
        func outfitOf(_ s: Soldier) -> String { self.game.characterIDs[s.id] }

        // The picker takes 0.6 s a character from 3 s in; the match that follows is timed from `playStart`.
        let playStart = 1.9 + Double(CharacterRoster.all.count) * 0.6
        // The character picker first, driven with the mouse. Every choice must put the player on the right
        // team in the right outfit, with the bots wearing the rest.
        let savedChoice = UserDefaults.standard.string(forKey: GameView.characterKey)
        at(2) {
            check("menu is showing", self.screen == .menu)
            self.choose(CharacterRoster.fallback)   // a known start, whatever the player has saved
            shot("selftest_menu")
            let b = self.characterButton
            clickUI(b.x + b.w * 0.5, b.y + b.h * 0.5)
        }
        func clickLabel(_ label: String) {
            guard let r = self.buttonRects[label] else { return check("there is a \(label) button", false) }
            clickUI(r.x + r.z * 0.5, r.y + r.w * 0.5)
        }
        /// Brings a roster character into view, then clicks its card.
        func showStock(_ id: String) {
            guard let k = self.stockEntryIndex(id) else { return check("\(id) is in the row", false) }
            self.soldierPage = k - 1
            self.clampSoldierPage()
        }
        func clickStock(_ id: String) {
            guard let k = self.stockEntryIndex(id), k - self.soldierPage >= 0, k - self.soldierPage < self.soldierCards.count else {
                return check("\(id)'s card is in view", false)
            }
            let card = self.soldierCards[k - self.soldierPage]
            clickUI(card.x + card.w * 0.5, card.y + card.h * 0.5)
        }
        at(2.3) {
            check("CHARACTER opens the picker", self.screen == .soldiers)
            check("the row has the player's soldier, a new one and everyone else", self.characterEntries.count == 2 + CharacterRoster.all.count && self.soldierCards.count == 3)
        }
        for i in CharacterRoster.all.indices {
            let t = 3.0 + Double(i) * 0.6
            let wantID = CharacterRoster.all[(i + 1) % CharacterRoster.all.count].id
            // Starting on the first character, click the others; then return to it at the end.
            at(t) { showStock(wantID) }
            at(t + 0.2) { clickStock(wantID) }
            at(t + 0.45) {
                let want = CharacterRoster.all[(i + 1) % CharacterRoster.all.count]
                let p = self.game.player!
                let mine = self.game.soldiers.filter { $0.team == want.team }
                let theirs = self.game.soldiers.filter { $0.team != want.team }
                let bots = mine.filter { !$0.isPlayer }.map(outfitOf)
                let friendlyLooks = Set(CharacterRoster.all.filter { $0.team == want.team && $0.id != want.id }.map(\.id))
                check("clicking \(want.name) chooses them", self.character.id == want.id && self.presenter.lineUpSelected == (i + 1) % CharacterRoster.all.count)
                check("\(want.name) is on team \(want.team.name)", p.team == want.team && p.isPlayer && p.name == self.playerName && self.game.soldiers.filter(\.isPlayer).count == 1)
                check("\(want.name)'s outfit is worn", outfitOf(p) == want.id)
                check("\(want.name)'s team bots wear the other looks", Set(bots) == friendlyLooks && bots.count == 4)
                check("the enemy team shows all its looks", Set(theirs.map(outfitOf)).count == CharacterRoster.all.filter { $0.team != want.team }.count && theirs.count == 5)
                check("every outfit has a mesh", self.game.soldiers.allSatisfy { self.renderer.rig.outfit(id: outfitOf($0)) != nil })
                if (i + 1) % CharacterRoster.all.count == CharacterRoster.all.count - 1 { shot("selftest_characters") }
            }
        }
        at(playStart + 1.3) {
            check("self test leaves the saved choice alone", UserDefaults.standard.string(forKey: GameView.characterKey) == savedChoice)
            clickLabel("BACK")
        }
        at(playStart + 1.7) {
            check("BACK returns to the menu", self.screen == .menu)
            check("back on the first character", self.character.id == CharacterRoster.fallback.id && self.game.player.team == .attackers)
        }
        // The rest of the test plays a match, so it starts after the picker.
        func after(_ t: TimeInterval, _ f: @escaping () -> Void) { at(t + playStart, f) }
        var start = float3.zero
        var yaw0: Float = 0
        var mag0 = 0
        after(2) {
            check("still on the menu", self.screen == .menu)
            // Click the PLAY button where the menu draws it (centre of the window, 44% down).
            let b = self.bounds
            let p = NSPoint(x: b.midX, y: b.height * (1 - 0.47))
            mouse(.mouseMoved, at: self.convert(p, to: nil))
            mouse(.leftMouseDown, at: self.convert(p, to: nil))
            mouse(.leftMouseUp, at: self.convert(p, to: nil))
        }
        after(2.3) {
            check("PLAY opens the lobby", self.screen == .lobby)
            self.startFromLobby()
        }
        after(2.6) {
            check("START MATCH starts the match", self.screen == .playing)
            shot("selftest_freeze")
            key(kVK_ANSI_B, down: true); key(kVK_ANSI_B, down: false)
            check("B opens buy menu", self.hud.showBuy)
        }
        after(3.0) {
            shot("selftest_buy")
            let p = self.game.player!
            p.money = 3500
            key(kVK_ANSI_1, down: true); key(kVK_ANSI_1, down: false)
            check("1 buys the rifle", p.primary == .rifle && p.money == 800, "money \(p.money)")
            key(kVK_ANSI_B, down: true); key(kVK_ANSI_B, down: false)
            self.game.phaseTime = 0.05
        }
        after(3.6) {
            let p = self.game.player!
            start = p.pos
            yaw0 = p.yaw
            key(kVK_ANSI_W, down: true)
            self.mouseDelta += float2(120, 0)
        }
        after(3.7) {
            key(kVK_ANSI_Q, down: true); key(kVK_ANSI_Q, down: false)
        }
        after(4.0) {
            check("Q swaps to the sidearm", self.game.player.slot == 1)
            key(kVK_ANSI_Q, down: true); key(kVK_ANSI_Q, down: false)
        }
        after(4.4) {
            check("Q swaps back to the rifle", self.game.player.slot == 0)
            self.game.player.drawT = 0
        }
        after(4.6) {
            let p = self.game.player!
            key(kVK_ANSI_W, down: false)
            let moved = length(p.pos - start)
            check("W walks forward", moved > 2, String(format: "moved %.2f m", moved))
            check("mouse turns the view", abs(wrapAngle(p.yaw - yaw0)) > 0.1, String(format: "yaw change %.3f", wrapAngle(p.yaw - yaw0)))
            mag0 = p.mag[p.slot]
            self.held.insert(InputCode.mouse(0))
        }
        after(5.2) {
            let p = self.game.player!
            self.held.remove(InputCode.mouse(0))
            shot("selftest_firing")
            check("holding fire shoots", p.mag[p.slot] < mag0 - 2, "magazine \(mag0) -> \(p.mag[p.slot])")
            key(kVK_ANSI_R, down: true); key(kVK_ANSI_R, down: false)
        }
        // Well after the PNG save above, which blocks this thread: frames must run in between.
        after(6.4) {
            let p = self.game.player!
            check("R starts a reload", p.reloadT > 0 || !p.alive, "reload timer \(p.reloadT)")
            key(kVK_Escape, down: true); key(kVK_Escape, down: false)
            check("Esc pauses", self.screen == .paused)
        }
        var sens0: Float = 0
        after(6.8) {
            shot("selftest_pause")
            sens0 = self.sensitivity
            // Press on the slider's right end and drag: the value should follow the pointer.
            let t = self.sliderTrack
            let ui = self.renderer.ui.size
            let px = (t.x + t.w * 0.9) / ui.x * Float(self.bounds.width)
            let py = (1 - (t.y + 4) / ui.y) * Float(self.bounds.height)
            let p = self.convert(NSPoint(x: CGFloat(px), y: CGFloat(py)), to: nil)
            mouse(.mouseMoved, at: p)
            mouse(.leftMouseDown, at: p)
        }
        after(7.3) {
            mouse(.leftMouseUp, at: self.convert(NSPoint(x: 10, y: 10), to: nil))
            let expect: Float = 0.0005 + 0.9 * 0.0055
            check("slider sets sensitivity", abs(self.sensitivity - expect) < 0.0002, String(format: "%.2f -> %.2f", sens0 * 1000, self.sensitivity * 1000))
            // Back to the menu to play the other side.
            let b = self.mainMenuButton
            clickUI(b.x + b.w * 0.5, b.y + b.h * 0.5)
        }
        after(9.0) {
            check("MAIN MENU leaves the match", self.screen == .menu, "button \(self.mainMenuButton)")
            let b = self.characterButton
            clickUI(b.x + b.w * 0.5, b.y + b.h * 0.5)
        }
        after(9.4) { showStock("hale") }
        after(9.6) { clickStock("hale") }
        after(10.2) {
            check("picked a defender", self.character.id == "hale" && self.game.player.team == .defenders)
            let b = self.backButton
            clickUI(b.x + b.w * 0.5, b.y + b.h * 0.5)
        }
        after(10.8) {
            let b = self.bounds
            let p = self.convert(NSPoint(x: b.midX, y: b.height * (1 - 0.47)), to: nil)
            mouse(.mouseMoved, at: p)
            mouse(.leftMouseDown, at: p)
            mouse(.leftMouseUp, at: p)
        }
        after(11.2) { self.startFromLobby() }
        after(11.6) {
            let p = self.game.player!
            check("PLAY starts as a defender", self.screen == .playing && p.team == .defenders && p.isPlayer)
            check("defender spawns in the defenders' buy zone", self.game.canBuy && self.game.map.defenderBuy.contains(p.pos))
            check("defender does not carry the charge", !p.hasBomb)
            check("an attacker bot carries the charge", self.game.soldiers.contains { $0.team == .attackers && $0.hasBomb && !$0.isPlayer })
            shot("selftest_defender")
            // Stage a planted charge at the player's feet and hold E for the whole defuse, from nothing. Only
            // the plant is staged. The attackers are across the map, and this checks the defuse, not the fight.
            p.health = 100000
            for s in self.game.soldiers where s.team == .attackers { s.hasBomb = false }
            self.game.phase = .planted
            self.game.bombPlanted = true
            self.game.bombPos = p.pos
            self.game.bombTimer = Game.bombTime
            p.defuseT = 0
            key(kVK_ANSI_E, down: true)
        }
        after(13.0) {
            check("holding E makes defuse progress", self.game.player.defuseT > 0.5 && self.game.phase == .planted, "defuse timer \(self.game.player.defuseT)")
            shot("selftest_defusing")
        }
        after(19.6) {
            key(kVK_ANSI_E, down: false)
            check("a defending player can defuse", self.game.phase == .ended && !self.game.bombPlanted && self.game.scores[Team.defenders.rawValue] == 1,
                  "phase \(self.game.phase), scores \(self.game.scores)")
            shot("selftest_defused")
            print(String(format: "frame rate: %.0f FPS at %.0fx%.0f", self.fps, self.drawableSize.width, self.drawableSize.height))
            print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
            exit(failures == 0 ? 0 : 1)
        }
        let ordered = steps.enumerated().sorted { ($0.element.t, $0.offset) < ($1.element.t, $1.offset) }.map(\.element)
        // Each step also waits for frames, because input only takes effect when one is drawn.
        func whenFramesDrawn(after frame: Int, _ f: @escaping () -> Void) {
            if self.drawCount >= frame + 3 {
                f()
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) { whenFramesDrawn(after: frame, f) }
            }
        }
        func runStep(_ i: Int) {
            ordered[i].run()
            guard i + 1 < ordered.count else { return }
            let frame = self.drawCount
            DispatchQueue.main.asyncAfter(deadline: .now() + ordered[i + 1].t - ordered[i].t) {
                whenFramesDrawn(after: frame) { runStep(i + 1) }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + ordered[0].t) { runStep(0) }
    }

    // MARK: menus

    private func button(_ ui: UIBatch, _ label: String, x: Float, y: Float, w: Float, h: Float, selected: Bool = false, size: Float = 26) -> Bool {
        let m = mouseUI * ui.size
        let hover = m.x >= x && m.x <= x + w && m.y >= y && m.y <= y + h
        if selfTesting { buttonRects[label] = float4(x, y, w, h) }
        let focused = usingController && menuItems.count == focus
        menuItems.append(float4(x, y, w, h))
        let lit = hover && !usingController
        // The menus' palette (`MenuPalette`): slate, water blue when picked, a blue edge under the pointer.
        ui.rect(x, y, w, h, selected ? MenuPalette.water : lit ? MenuPalette.slateHover : MenuPalette.slate)
        if selected {
            ui.rect(x, y, w, 2, MenuPalette.waterEdge)
            if lit { ui.rect(x, y, w, h, float4(1, 1, 1, 0.1)) }
        } else if lit {
            ui.rect(x, y, 3, h, MenuPalette.waterEdge)
        }
        if focused { ui.frame(x - 2, y - 2, w + 4, h + 4, 2.5, MenuPalette.waterEdge) }
        ui.text(label, x + w * 0.5, y + (h - size * 1.15) * 0.5, size: size, color: MenuPalette.ice, align: .center)
        return (hover && clicked) || (focused && padActivate)
    }

    /// Label, draggable track and value for mouse sensitivity.
    private func sensitivitySlider(_ ui: UIBatch, x: Float, y: Float, w: Float) {
        let r = GameView.sensitivityRange
        let m = mouseUI * ui.size
        let trackY = y + 34, h: Float = 8
        sliderTrack = (x, trackY, w)
        let over = m.x >= x - 8 && m.x <= x + w + 8 && m.y >= trackY - 14 && m.y <= trackY + h + 14
        if clicked && over { draggingSlider = true }
        if draggingSlider && mouseHeld {
            let t = saturate((m.x - x) / w)
            setSensitivity(r.lowerBound + (r.upperBound - r.lowerBound) * t)
        }
        let t = (sensitivity - r.lowerBound) / (r.upperBound - r.lowerBound)
        ui.text("LOOK SENSITIVITY", x, y, size: 16, color: float4(1, 1, 1, 0.7))
        ui.text(String(format: "%.1f", sensitivity * 1000), x + w, y - 2, size: 19, align: .right)
        ui.rect(x, trackY, w, h, float4(1, 1, 1, 0.16))
        ui.rect(x, trackY, w * t, h, MenuPalette.water)
        let knob = x + w * t
        ui.rect(knob - 7, trackY - 7, 14, h + 14, draggingSlider || over ? float4(1, 1, 1, 1) : float4(0.88, 0.88, 0.88, 1))
    }

    private func openSubmenu(_ s: Screen, from: Screen) {
        returnTo = from
        screen = s
    }

    private func drawMainMenu(_ ui: UIBatch) {
        let W = ui.size.x, H = ui.size.y
        if let file = Backdrops.menu, let tex = Backdrops.texture(file, device: renderer.device) {
            // The morning sky over calm water behind it (`Backdrops`), a touch darker for the buttons and the panels,
            // and shaded deeper in the top left, where the logo's white name stands on it.
            ui.cover(tex)
            ui.rect(0, 0, W, H, float4(0, 0, 0, 0.1))
            ui.gradient(0, 0, W, H * 0.5, top: float4(0.01, 0.03, 0.07, 0.38), bottom: float4(0.01, 0.03, 0.07, 0))
        } else {
            ui.rect(0, 0, W, H, float4(0.02, 0.03, 0.04, 0.42))
        }
        let bw: Float = 360, x = W * 0.5 - bw * 0.5
        var y = H * 0.44
        var logoFoot: Float = 26
        if let logo = Icons.logo {
            // The name with the water SYLVARA beside it, in the top left corner.
            let lw = Swift.min(620, W * 0.36), lh = lw / logo.aspect
            ui.icon(logo.texture, 18, 12, lw, lh)
            logoFoot = 12 + lh + 6
        } else {
            ui.text("WATER", W * 0.5, H * 0.14, size: 130, color: float4(1, 0.96, 0.9, 1), align: .center)
            ui.text("BATTLE ROYALE", W * 0.5, H * 0.14 + 138, size: 20, color: float4(1, 0.78, 0.35, 1), align: .center)
        }
        if button(ui, "PLAY", x: x, y: y, w: bw, h: 62, selected: true, size: 34) { openSoloLobby() }
        y += 70
        if button(ui, "MULTIPLAYER", x: x, y: y, w: bw, h: 44, size: 20) { openMultiplayerMenu() }
        y += 52
        characterButton = (x, y, bw, 44)
        if button(ui, "SOLDIER: \(playerName.uppercased())", x: x, y: y, w: bw, h: 44, size: 20) { openSoldiers(from: .menu) }
        ui.text("\(character.role) - plays for the \(character.team.name.lowercased())", W * 0.5, y + 46, size: 14, color: character.team.color, align: .center, shadow: true)
        y += 72
        let packs = career.packsWaiting
        if button(ui, packs > 0 ? "LOCKER: \(packs) PACK\(packs == 1 ? "" : "S") TO OPEN" : "LOCKER", x: x, y: y, w: bw, h: 44, selected: packs > 0, size: 20) { openLocker() }
        y += 52
        drawLevel(ui, x: W - 330, y: 26, w: 300)
        drawZombieBest(ui, x: 30, y: logoFoot + 10, w: 300)
        if button(ui, "SETTINGS AND CONTROLS", x: x, y: y, w: bw, h: 44, size: 20) { openSubmenu(.settings, from: .menu) }
        y += 52
        if button(ui, "QUIT GAME", x: x, y: y, w: bw, h: 40, size: 18) { NSApp.terminate(nil) }
    }

    // MARK: career

    /// Experience from the match: counted toward the level, shown, and kept.
    private func earned(_ reason: CareerReason) {
        let got = career.add(reason.points)
        hud.showCareer(reason)
        countInRecord(reason)
        if got.top {
            reachedTop()
        } else if let level = got.reached.last {
            let note: String
            if got.golds > 0 {
                note = "GOLD PACK EARNED, AND A COMMON ONE. OPEN THEM IN THE LOCKER."
            } else if got.packs > 0 {
                note = "COMMON PACK EARNED. OPEN IT IN THE LOCKER."
            } else {
                note = career.nextGoldLevel.map { "Next gold pack at level \($0)" } ?? ""
            }
            hud.showLevel(level, note: note)
            audio.handle(.buy)
        }
        saveCareer()
        applyCareer()
    }

    /// Plants, defuses and areas taken go on the soldier's record, each a badge every time.
    private func countInRecord(_ reason: CareerReason) {
        let mode: RecordMode, badge: String
        var r: ModeRecord
        switch reason {
        case .plant:
            mode = .charge; badge = "ch_plant"
            r = profiles.active.record(mode); r.plants += 1
        case .defuse:
            mode = .charge; badge = "ch_defuse"
            r = profiles.active.record(mode); r.defuses += 1
        case .capture:
            mode = .territory; badge = "tr_take"
            r = profiles.active.record(mode); r.captures += 1
            ledger.captures += 1
        default:
            return
        }
        profiles.active.records[mode] = r
        guard badgesCount else { return }
        var each = Set<String>()
        for b in profiles.active.earn([badge], this: &each) { hud.showBadge(b) }
    }

    /// Badges come only from the game master's matches, played as it made them up: never from a match set up by hand,
    /// where the bots, the map and the length are whatever anyone likes. Someone who joined one hears it from its host.
    private var badgesCount: Bool {
        if let client = netClient { return client.lobby.gameMaster }
        return gameMasterMatch
    }

    /// The player's soldier's record, kept as the match goes: kills and deaths as they happen, rounds and matches as
    /// they end, badges the moment they are earned.
    /// The announcer, in every kind of match (`AnnouncerWatch`; Mech Royale's own moments come through `onSound`).
    private func announceMatch() {
        guard screen == .playing || screen == .paused, loading == nil, game.player != nil, !game.playerAutopilot else { return }
        for line in announcer.observe(game) { audio.handle(.announce(line)) }
    }

    private func recordMatch() {
        // Zombie mode keeps no record: a night's hundreds of the dead would swamp a soldier's battle royale numbers. Nor
        // does Mech Killstreak, where everyone dies and comes back over and over.
        guard screen == .playing || screen == .paused, loading == nil, !game.playerAutopilot, game.player != nil, !game.zombieMode, !game.killstreakMode, !game.downpourMode,
              let step = ledger.observe(game) else { return }
        let counted = step.kills > 0 || step.deaths > 0 || step.roundWon != nil || step.matchEnded
        // A badge already earned this match is offered again every frame it still holds: only new ones count.
        guard counted || step.damage > 0 || (badgesCount && step.badges.contains(where: { !ledger.awarded.contains($0) })) else { return }
        let got = profiles.active.apply(step, mode: ledger.mode, this: &ledger.awarded, badges: badgesCount)
        for b in got {
            hud.showBadge(b)
            if b.tier >= .epic { audio.handle(.fanfare) }
        }
        if counted || !got.isEmpty { saveProfiles() }
    }

    /// Zombie mode, each frame: who of the squad are people, and the night on the record when it ends.
    private func watchZombieNight() {
        guard game.zombieMode, let z = game.royale?.zombies, screen == .playing || screen == .paused, loading == nil,
              !game.playerAutopilot, !selfTesting, game.player != nil else { return }
        if nightWatched != ObjectIdentifier(z) {
            nightWatched = ObjectIdentifier(z)
            nightPeople = []
            nightNoted = false
            hud.bestNight = false
        }
        for n in game.zombiePeople(lobby: Set(lobbyPlayers.map(\.name))) where !nightPeople.contains(n) { nightPeople.append(n) }
        if z.phase == .over { noteZombieNight() }
    }

    /// Tonight on the record, once: as it ends, or as the player leaves it (the waves lived through so far), if it is
    /// the best night yet.
    private func noteZombieNight() {
        guard game.zombieMode, let z = game.royale?.zombies, nightWatched == ObjectIdentifier(z), !nightNoted,
              !game.playerAutopilot, !selfTesting else { return }
        nightNoted = true
        guard let night = ZombieRecord(z, people: nightPeople), night.beats(zombieBest) else { return }
        zombieBest = night
        night.save()
        hud.bestNight = z.phase == .over
    }

    /// The main menu's best zombie night: how far, how many of the dead, and who.
    private func drawZombieBest(_ ui: UIBatch, x: Float, y: Float, w: Float) {
        let green = float4(0.75, 0.95, 0.6, 1), dim = float4(1, 1, 1, 0.6)
        guard let b = zombieBest else {
            ui.rect(x - 14, y - 10, w + 28, 62, MenuPalette.slate)
            ui.text("BEST ZOMBIE NIGHT", x, y, size: 15, color: green)
            ui.text("None yet: ZOMBIES, on Timberfall at night", x, y + 22, size: 14, color: dim)
            return
        }
        // The names, as many lines as they need (three at most, then how many more).
        var lines: [String] = []
        var line = ""
        var shown = 0
        for n in b.names {
            let next = line.isEmpty ? n : line + ", " + n
            if ui.measure(next, size: 15) <= w || line.isEmpty {
                line = next
            } else {
                if lines.count == 2 { break }
                lines.append(line + ",")
                line = n
            }
            shown += 1
        }
        if shown < b.names.count {
            let more = "  +\(b.names.count - shown) more"
            // The names were fitted to the width: the last of them gives way to how many more there are.
            while !line.isEmpty && ui.measure(line + more, size: 15) > w, let cut = line.lastIndex(of: " ") { line = String(line[..<cut]) }
            line += more
        }
        lines.append(line)
        ui.rect(x - 14, y - 10, w + 28, 88 + Float(lines.count) * 20, float4(0.03, 0.04, 0.05, 0.6))
        ui.text("BEST ZOMBIE NIGHT", x, y, size: 15, color: green)
        ui.text("\(b.killed) of the dead", x + w, y, size: 15, color: dim, align: .right)
        ui.text(b.waves == 1 ? "1 WAVE" : "\(b.waves) WAVES", x, y + 20, size: 30, color: float4(1, 0.8, 0.45, 1))
        ui.text("lived through", x + ui.measure(b.waves == 1 ? "1 WAVE" : "\(b.waves) WAVES", size: 30) + 10, y + 32, size: 15, color: dim)
        for (k, l) in lines.enumerated() { ui.text(l, x, y + 58 + Float(k) * 20, size: 15, color: float4(1, 1, 1, 0.9)) }
        let when = DateFormatter.localizedString(from: b.date, dateStyle: .medium, timeStyle: .none)
        ui.text("Squad of \(b.squad)  -  \(when)", x, y + 60 + Float(lines.count) * 20, size: 13, color: float4(1, 1, 1, 0.45))
    }

    /// Level 100. The whole screen says so, everyone in the match is told, and the bandana goes on at once.
    private func reachedTop() {
        hud.showTop(stars: career.stars)
        audio.handle(.fanfare)
        game.playerStars = career.stars
        // The host, or someone playing alone, says so themselves. Anyone else's host hears it with their level.
        if netClient == nil, let p = game.player { game.reachedTop(p, stars: career.stars) }
    }

    private func saveCareer() { saveProfiles() }

    private func saveProfiles() {
        if !selfTesting { profiles.save() }
    }

    /// Passes the player's level and the finishes on their guns to everything that shows them.
    private func applyCareer() {
        game.playerSkins = career.equipped
        game.playerStars = career.stars
        game.playerBandanas = career.bandanaMask
        // The row of characters to choose from wears what this player has given them.
        for s in presenter.lineUpSoldiers { s.bandanas = career.bandanaMask }
        // Their own soldier changes at once, when no host has the say over it.
        if netClient == nil, let p = game.player {
            p.weaponSkins = Game.cleanSkins(career.equipped)
            p.stars = career.stars
            p.bandanas = career.bandanaMask
        }
        netClient?.bandanas = career.bandanaMask
        netClient?.level = career.rank
        netClient?.skins = career.equipped
        netHost?.hostLevel = career.rank
    }

    /// What there is to open, in words.
    private var packsNote: String? {
        let golds = career.packsWaiting(.gold), commons = career.packsWaiting(.common)
        var parts: [String] = []
        if golds > 0 { parts.append("\(golds) gold pack\(golds == 1 ? "" : "s")") }
        if commons > 0 { parts.append("\(commons) common pack\(commons == 1 ? "" : "s")") }
        return parts.isEmpty ? nil : parts.joined(separator: " and ") + " to open"
    }

    /// The player's level and how far through it they are.
    private func drawLevel(_ ui: UIBatch, x: Float, y: Float, w: Float) {
        let gold = float4(1, 0.8, 0.45, 1)
        let p = career.progress
        ui.rect(x - 14, y - 10, w + 28, career.veteran ? 112 : 92, MenuPalette.slate)
        let stars = career.stars > 0 ? "  " + String(repeating: FontAtlas.starText, count: Swift.min(career.stars, 5)) : ""
        let head = "LEVEL \(career.level)" + stars
        // The stars can make it long: it gives way to the experience on its right.
        let xp = "\(p.into) / \(p.of) XP"
        ui.text(head, x, y, size: ui.fit(head, size: 30, width: w - ui.measure(xp, size: 15) - 16), color: gold)
        ui.text(xp, x + w, y + 10, size: 15, color: float4(1, 1, 1, 0.75), align: .right)
        ui.rect(x, y + 40, w, 8, float4(1, 1, 1, 0.14))
        ui.rect(x, y + 40, w * Float(p.into) / Float(Swift.max(p.of, 1)), 8, gold)
        let note = packsNote ?? career.nextGoldLevel.map { "A pack every level. Next gold pack at level \($0)" } ?? "A pack every level, while there are finishes left"
        ui.text(note, x, y + 56, size: 14, color: packsNote != nil ? gold : float4(1, 1, 1, 0.6))
        if career.veteran {
            let give = career.bandanasToGive
            let line = give > 0 ? "A red bandana to give: choose who in CHARACTER" : "Reached level 100: faster reloads, \(career.bandanas.count) red bandana\(career.bandanas.count == 1 ? "" : "s") given"
            ui.text(line, x, y + 76, size: ui.fit(line, size: 14, width: w), color: float4(1, 0.35, 0.3, 0.95))
        }
    }

    private func openLocker() {
        lockerTime = 0
        lockerSkin = career.equipped[lockerGun.rawValue]
        packReveal = nil
        openSubmenu(.locker, from: .menu)
    }

    /// The locker: every gun with its finishes, to look at and put on, and packs to open.
    private func drawLocker(_ ui: UIBatch, dt: Float) {
        let W = ui.size.x, H = ui.size.y
        let gold = float4(1, 0.8, 0.45, 1), label = float4(1, 1, 1, 0.7)
        lockerTime += dt
        ui.rect(0, 0, W, H, float4(0.02, 0.03, 0.04, 0.86))
        let picture = renderer.showcaseTexture("locker")

        // A finish just out of a pack has the screen to itself.
        if var reveal = packReveal {
            reveal.age += dt
            packReveal = reveal
            let a = saturate(reveal.age * 1.6)
            ui.text("\(reveal.skin.rarity.title) PACK", W * 0.5, 70, size: 30, color: float4(gold.x, gold.y, gold.z, a), align: .center)
            ui.text(reveal.skin.title, W * 0.5, 108, size: 64, color: float4(1, 1, 1, a), align: .center)
            let w = Swift.min(W - 200, 1100), h = w / 2
            ui.image(picture, W * 0.5 - w / 2, 190, w, h, tint: float4(1, 1, 1, a))
            guard reveal.age > 0.8 else { return }
            if button(ui, "PUT IT ON", x: W * 0.5 - 330, y: H - 120, w: 320, h: 56, selected: true, size: 24) {
                career.equip(reveal.skin.id, on: reveal.skin.kind)
                saveCareer()
                applyCareer()
                lockerGun = reveal.skin.kind
                lockerSkin = reveal.skin.id
                packReveal = nil
            }
            if button(ui, "KEEP IT FOR LATER", x: W * 0.5 + 10, y: H - 120, w: 320, h: 56, size: 20) {
                lockerGun = reveal.skin.kind
                lockerSkin = reveal.skin.id
                packReveal = nil
            }
            return
        }

        ui.text("LOCKER", 60, 26, size: 46)
        drawLevel(ui, x: W - 330, y: 26, w: 300)

        // The guns and the knife, down the left.
        var y: Float = 130
        for kind in WeaponSkin.lockerList {
            let on = career.equipped[kind.rawValue]
            let finish = WeaponSkin.skin(on)?.name ?? "Standard"
            // Nine to a column (the guns and the knife), in the room eight had.
            if button(ui, WeaponSkin.lockerName(kind), x: 60, y: y, w: 330, h: 42, selected: kind == lockerGun, size: 20) {
                lockerGun = kind
                lockerSkin = on
            }
            ui.text(finish, 60 + 330 + 14, y + 12, size: 15, color: on == 0 ? label : gold)
            y += 48
        }
        var packY = y + 16
        for rarity in [Rarity.gold, .common] {
            let packs = career.packsWaiting(rarity)
            guard packs > 0 else { continue }
            if button(ui, "OPEN A \(rarity.title) PACK  (\(packs))", x: 60, y: packY, w: 330, h: 52, selected: true, size: 20) {
                if let got = career.openPack(rarity) {
                    saveCareer()
                    packReveal = (got, 0)
                    lockerGun = got.kind
                    lockerSkin = got.id
                    audio.handle(rarity == .gold ? .roundWin : .buy)
                }
            }
            packY += 60
        }
        if career.packsWaiting == 0 {
            let next = career.commonsLeft ? "A common pack comes with every level." : "You have every common finish."
            ui.text(next + (career.nextGoldLevel.map { " A gold one at level \($0)." } ?? ""), 60, y + 30, size: 15, color: label)
        }

        // The gun being looked at, and its finishes under it.
        let left: Float = 560
        let w = Swift.min(W - left - 40, 1000), h = w / 2
        let shown = WeaponSkin.skin(lockerSkin)
        ui.text(shown?.title ?? WeaponSkin.lockerName(lockerGun), left + w / 2, 122, size: 38, align: .center)
        ui.image(picture, left, 170, w, h)
        // Standard and the eight finishes, in two rows of five and four.
        let by = 170 + h + 16
        let bw = (w - 4 * 10) / 5
        if button(ui, "STANDARD", x: left, y: by, w: bw, h: 42, selected: lockerSkin == 0, size: 16) {
            lockerSkin = 0
            career.equip(0, on: lockerGun)
            saveCareer()
            applyCareer()
        }
        for (k, skin) in WeaponSkin.skins(for: lockerGun).enumerated() {
            let place = k + 1
            let bx = left + Float(place % 5) * (bw + 10), rowY = by + Float(place / 5) * 50
            let has = career.owned.contains(skin.id)
            if button(ui, skin.name.uppercased() + (has ? "" : " (LOCKED)"), x: bx, y: rowY, w: bw, h: 42, selected: lockerSkin == skin.id, size: has ? 16 : 13) {
                lockerSkin = skin.id
                if has {
                    career.equip(skin.id, on: lockerGun)
                    saveCareer()
                    applyCareer()
                }
            }
        }
        let wearing = career.equipped[lockerGun.rawValue]
        let note: String
        if let shown, !career.owned.contains(shown.id) {
            note = shown.rarity == .gold
                ? "You don't have this one yet. Gold comes in a gold pack: at levels \(Career.goldLevels.map(String.init).joined(separator: ", "))."
                : "You don't have this one yet. It comes in a common pack: there is one for every level you reach."
        } else if lockerSkin == wearing {
            note = "This is what you carry, and what everyone you play with sees."
        } else {
            note = ""
        }
        ui.text(note, left, by + 108, size: 15, color: label)
        if button(ui, "BACK", x: 60, y: H - 64, w: 330, h: 44, size: 19) { handleEscape() }
    }

    private func drawBotsMenu(_ ui: UIBatch) {
        let W = ui.size.x, H = ui.size.y
        ui.rect(0, 0, W, H, float4(0.02, 0.03, 0.04, 0.72))
        ui.text("BOTS", W * 0.5, 14, size: 40, align: .center)
        let readOnly = netClient != nil
        ui.text("Up to \(MatchSettings.maxBotsPerTeam) on each team, in addition to the human players. Click a bot to change its difficulty.", W * 0.5, 54, size: 15, color: float4(1, 1, 1, 0.7), align: .center)
        // What the tiers mean (`BotSkills`).
        ui.text("Each bot moves, aims and plays at 1 to 3: a NEWB's add up to 3, a NORMAL bot's 4 to 7, a HARD one's 8, an EVIL one's 9.",
                W * 0.5, 72, size: 13, color: float4(1, 1, 1, 0.5), align: .center)
        let panelW: Float = 460
        for team in [Team.attackers, .defenders] {
            let px = team == .attackers ? W * 0.5 - panelW - 16 : W * 0.5 + 16
            var y: Float = 90
            let count = settings.bots[team.rawValue].count
            ui.text(team.name, px, y, size: 22, color: team.color)
            ui.text("\(count)", px + 180, y - 2, size: 28, align: .center)
            for (i, step) in [-5, -1, 1, 5].enumerated() {
                let label = "\(team == .attackers ? "" : " ")\(step > 0 ? "+" : "")\(step)"
                if button(ui, label, x: px + 220 + Float(i) * 60, y: y - 2, w: 54, h: 30, size: 16), !readOnly {
                    settings.setBotCount(count + step, team: team)
                    saveSettings()
                }
            }
            y += 34
            ui.text("ALL:", px, y + 4, size: 15, color: float4(1, 1, 1, 0.7))
            for (i, d) in BotDifficulty.allCases.enumerated() {
                let label = team == .attackers ? d.label : " \(d.label) "
                if button(ui, label, x: px + 40 + Float(i) * 104, y: y, w: 96, h: 26, size: 14), !readOnly {
                    settings.bots[team.rawValue] = settings.bots[team.rawValue].map { _ in d }
                    saveSettings()
                }
            }
            y += 32
            // Two columns of up to sixteen, so a full team fits without scrolling.
            let names = team == .attackers ? BotNames.attackers : BotNames.defenders
            let rowH: Float = 39, colW = (panelW - 8) / 2
            for (i, d) in settings.bots[team.rawValue].enumerated() {
                let cx = px + Float(i % 2) * (colW + 8)
                let cy = y + Float(i / 2) * rowH * 0.8
                let label = "\(names[i % names.count])  -  \(d.label)"
                if button(ui, label, x: cx, y: cy, w: colW, h: rowH * 0.74, size: 14), !readOnly {
                    settings.bots[team.rawValue][i] = d.next
                    saveSettings()
                }
            }
        }
        if button(ui, "BACK", x: W * 0.5 - 150, y: H - 44, w: 300, h: 36, size: 19) { handleEscape() }
    }

    /// The settings screen's device: whose settings and bindings are shown. In a match only the one it is played on.
    private var settingsDevice: InputDevice?
    private var shownSettingsDevice: InputDevice { inMatch ? chosenInput : settingsDevice ?? chosenInput }
    /// Dragging the mouse's ADS slider.
    private var draggingAdsSlider = false

    private func drawSettings(_ ui: UIBatch) {
        let W = ui.size.x, H = ui.size.y
        ui.rect(0, 0, W, H, float4(0.02, 0.03, 0.04, 0.72))
        ui.text("SETTINGS AND CONTROLS", W * 0.5, 14, size: 40, align: .center)
        let label = float4(1, 1, 1, 0.7), faint = float4(1, 1, 1, 0.5)
        let leftW: Float = 400, midW: Float = 330, actionW: Float = 230, codeW: Float = 180
        let total = leftW + 40 + midW + 40 + actionW + codeW
        let leftX = W * 0.5 - total * 0.5
        let midX = leftX + leftW + 40
        let tableX = midX + midW + 40
        let device = shownSettingsDevice
        var y: Float = 78

        // Whose controls: both to choose from between matches, only the match's own during one.
        if inMatch {
            ui.text("THIS MATCH IS PLAYED WITH", leftX, y, size: 15, color: label)
            ui.text(device.title, leftX, y + 20, size: 24, color: float4(1, 0.8, 0.45, 1))
        } else {
            ui.text("CONTROLS FOR", leftX, y, size: 15, color: label)
            let half = (leftW - 8) / 2
            for (i, d) in [InputDevice.controller, .keyboardMouse].enumerated() {
                if button(ui, d.title, x: leftX + Float(i) * (half + 8), y: y + 20, w: half, h: 34, selected: device == d, size: 16) { settingsDevice = d }
            }
        }
        y += 72

        /// A setting with a value and two buttons under it.
        func stepper(_ title: String, _ value: String, less: String, more: String, note: String? = nil, _ change: (Float) -> Void) {
            ui.text(title, leftX, y, size: 15, color: label)
            ui.text(value, leftX + leftW, y - 2, size: 18, align: .right)
            let half = (leftW - 8) / 2
            if button(ui, less, x: leftX, y: y + 21, w: half, h: 30, size: 15) { change(-1) }
            if button(ui, more, x: leftX + half + 8, y: y + 21, w: half, h: 30, size: 15) { change(1) }
            if let note { ui.text(note, leftX, y + 54, size: 12, color: faint) }
            y += note == nil ? 60 : 74
        }
        /// A setting with a few named choices side by side.
        func choices(_ title: String, _ names: [String], selected: Int, note: String? = nil, _ pick: (Int) -> Void) {
            ui.text(title, leftX, y, size: 15, color: label)
            let n = Float(names.count)
            let bw = (leftW - 8 * (n - 1)) / n
            for (i, name) in names.enumerated() {
                if button(ui, name, x: leftX + Float(i) * (bw + 8), y: y + 21, w: bw, h: 30, selected: selected == i, size: 14) { pick(i) }
            }
            if let note { ui.text(note, leftX, y + 54, size: 12, color: faint) }
            y += note == nil ? 60 : 74
        }

        if device == .controller {
            let r = ControlSettings.padSensitivityRange
            stepper("LOOK SENSITIVITY", String(format: "%.1f", controls.padSensitivity), less: "SLOWER", more: "FASTER") { d in
                controls.padSensitivity = Swift.min(Swift.max((controls.padSensitivity + d * 0.1) * 10, r.lowerBound * 10), r.upperBound * 10).rounded() / 10
                saveControls()
            }
            stepper("ADS SENSITIVITY", String(format: "%.1f", controls.padAdsSensitivity), less: "SLOWER AIMED", more: "FASTER AIMED",
                    note: "Aimed, through any sight or scope. Also slowed as much as the view zooms.") { d in
                controls.padAdsSensitivityValue = Swift.min(Swift.max((controls.padAdsSensitivity + d * 0.1) * 10, r.lowerBound * 10), r.upperBound * 10).rounded() / 10
                saveControls()
            }
            stepper("TURN BOOST AT FULL STICK", String(format: "+%.0f%%", controls.fullStickBoost * 100), less: "LESS BOOST", more: "MORE BOOST") { d in
                controls.padBoost = Swift.min(Swift.max(controls.fullStickBoost + d * 0.1, 0), 2)
                saveControls()
            }
            choices("RESPONSE CURVE", StickCurve.allCases.map(\.title), selected: controls.stickCurve.rawValue,
                    note: controls.stickCurve == .precise ? "Slow over most of the stick, fast at the edge." :
                        controls.stickCurve == .linear ? "Turn in straight proportion to the push." : "Fine aim near the middle, full speed before the edge.") { i in
                controls.stickCurveValue = i
                saveControls()
            }
            let dz = ControlSettings.deadZoneRange
            stepper("LOOK STICK DEAD ZONE", String(format: "%.0f%%", controls.lookDeadZone * 100), less: "SMALLER", more: "BIGGER") { d in
                controls.lookDeadZoneValue = Swift.min(Swift.max(((controls.lookDeadZone + d * 0.01) * 100).rounded() / 100, dz.lowerBound), dz.upperBound)
                saveControls()
            }
            stepper("MOVE STICK DEAD ZONE", String(format: "%.0f%%", controls.moveDeadZone * 100), less: "SMALLER ", more: "BIGGER ") { d in
                controls.moveDeadZoneValue = Swift.min(Swift.max(((controls.moveDeadZone + d * 0.01) * 100).rounded() / 100, dz.lowerBound), dz.upperBound)
                saveControls()
            }
            // Vibration first, so the aim assist's buttons of the same names are the ones the self test finds.
            let vibrationY = y
            y += 60
            choices("AIM ASSIST", ["OFF", "LOW", "NORMAL", "STRONG"], selected: controls.aimAssistLevel,
                    note: "Enemies only, never through walls or smoke, weaker with distance.") { i in
                controls.aimAssistLevel = i
                saveControls()
            }
            let after = y
            y = vibrationY
            choices("VIBRATION", ["OFF ", "LOW ", "NORMAL ", "STRONG "], selected: controls.vibrationLevel) { i in
                controls.vibrationLevelValue = i
                saveControls()
                controller.rumble(controls.vibrationStrength * 0.8, sharpness: 0.4, seconds: 0.25)
            }
            y = after
            let halfRow = (leftW - 8) / 2
            if button(ui, "INVERT LOOK: \(controls.invertY ? "ON" : "OFF")", x: leftX, y: y, w: halfRow, h: 32, size: 15) {
                controls.invertY.toggle()
                saveControls()
            }
            let padName = controller.connectedName
            ui.text(padName.map { "Connected: \($0)" } ?? "No controller connected", leftX + halfRow + 8, y + 8, size: 14,
                    color: padName == nil ? faint : float4(0.55, 0.95, 0.55, 1))
        } else {
            sensitivitySlider(ui, x: leftX, y: y, w: leftW)
            y += 66
            adsSensitivitySlider(ui, x: leftX, y: y, w: leftW)
            ui.text("Aimed, through any sight or scope. Also slowed as much as the view zooms.", leftX, y + 52, size: 12, color: faint)
            y += 80
            ui.text("[ and ] change the look sensitivity while playing.", leftX, y, size: 13, color: faint)
        }

        // Everything that isn't a device's: in the middle.
        var my: Float = 78
        ui.text("YOUR NAME", midX, my, size: 15, color: label)
        my += 20
        let shown = editingName ? savedName + (Int(CACurrentMediaTime() * 2) % 2 == 0 ? "|" : " ") : playerName
        if button(ui, shown, x: midX, y: my, w: midW, h: 40, selected: editingName, size: 20) { editingName.toggle() }
        ui.text(editingName ? "Type a name, then press Return" : "Click to change", midX, my + 43, size: 12, color: faint)
        my += 70
        let fov = presenter.fieldOfView
        ui.text(String(format: "FIELD OF VIEW  %.0f", fov), midX, my, size: 15, color: label)
        ui.text(String(format: "%.0f across a widescreen", Presenter.wideFieldOfView(fov)), midX + midW, my + 1, size: 13, color: faint, align: .right)
        my += 21
        let halfMid = (midW - 8) / 2
        if button(ui, "NARROWER", x: midX, y: my, w: halfMid, h: 32, size: 16) { setFieldOfView(fov - 2) }
        if button(ui, "WIDER", x: midX + halfMid + 8, y: my, w: halfMid, h: 32, size: 16) { setFieldOfView(fov + 2) }
        my += 48
        graphicsSlider(ui, x: midX, y: my, w: midW)
        my += 70
        // Hold, toggle or auto, in turn.
        let sprintMode = controls.autoSprint ? "AUTO" : controls.toggleSprint ? "TOGGLE" : "HOLD"
        if button(ui, "SPRINT: \(sprintMode)", x: midX, y: my, w: midW, h: 32, size: 15) {
            if controls.autoSprint {
                controls.autoSprintOn = false
                controls.toggleSprintOn = false
            } else if controls.toggleSprint {
                controls.toggleSprintOn = false
                controls.autoSprintOn = true
            } else {
                controls.toggleSprintOn = true
            }
            saveControls()
        }
        if controls.autoSprint {
            ui.text("Sprints whenever you move forward. Hold sprint to jog.", midX, my + 35, size: 12, color: faint)
            my += 14
        }
        my += 40
        // Aiming down the sights: a press up and a press down, or up only while it's held.
        if button(ui, "AIM: \(controls.holdAim ? "HOLD" : "TOGGLE")", x: midX, y: my, w: midW, h: 32, size: 15) {
            controls.holdAimOn = controls.holdAim ? nil : true
            saveControls()
        }
        my += 40
        // Frags on a timer, or going off on what they hit: better against mechs.
        if button(ui, "GRENADES: \(controls.grenadeImpact ? "ON CONTACT" : "TIMED")", x: midX, y: my, w: midW, h: 32, size: 15) {
            controls.grenadeImpactOn = controls.grenadeImpact ? nil : true
            saveControls()
        }
        my += 40
        let isFullScreen = window?.styleMask.contains(.fullScreen) ?? false
        if button(ui, "FULL SCREEN: \(isFullScreen ? "ON" : "OFF")", x: midX, y: my, w: midW, h: 32, size: 15) {
            window?.toggleFullScreen(nil)
        }
        my += 40
        // The view chosen for every mode, the free camera too, though a royale shows that as third person.
        if button(ui, "SPECTATE VIEW: \(presenter.spectateMode.title.uppercased())", x: midX, y: my, w: midW, h: 32, size: 15) {
            presenter.spectateMode = presenter.spectateMode.next
            saveSpectateMode()
        }
        my += 40
        // How they see their own mech or anti-mech suit: through their own eyes, or from over the shoulder.
        if button(ui, "MECH VIEW: \(controls.mechThirdPerson ? "3RD" : "1ST")", x: midX, y: my, w: halfMid, h: 32, size: 15) {
            controls.mechThirdPersonOn = controls.mechThirdPerson ? nil : true
            saveControls()
        }
        if button(ui, "SUIT VIEW: \(controls.suitThirdPerson ? "3RD" : "1ST")", x: midX + halfMid + 8, y: my, w: halfMid, h: 32, size: 15) {
            controls.suitThirdPersonOn = controls.suitThirdPerson ? nil : true
            saveControls()
        }
        my += 40
        if button(ui, "CHAT: \(chatVisible ? "ON" : "OFF")", x: midX, y: my, w: halfMid, h: 32, size: 15) { setChatVisible(!chatVisible) }
        if button(ui, "VOICE: \(controls.voiceOn ? "ON" : "OFF")", x: midX + halfMid + 8, y: my, w: halfMid, h: 32, size: 15) {
            controls.voiceOff = controls.voiceOn
            saveControls()
        }
        my += 40
        if button(ui, "DIAGNOSTICS: \(diagnosticsOn ? "ON" : "OFF")", x: midX, y: my, w: midW, h: 32, size: 15) {
            diagnosticsOn.toggle()
            if !selfTesting { UserDefaults.standard.set(diagnosticsOn, forKey: GameView.diagnosticsKey) }
        }
        my += 36
        if diagnosticsOn {
            ui.text("Every match is saved in Application Support/Slipstream/Diagnostics.", midX, my, size: 12, color: float4(0.6, 1, 0.65, 0.7))
        } else {
            ui.text("Typed chat at the bottom left; voice while you hold the talk key.", midX, my, size: 12, color: faint)
        }
        my += 30
        // Only the bindings on show: a controller's, or the keyboard and mouse's.
        if button(ui, "RESET \(device == .controller ? "CONTROLLER" : "KEYBOARD") BUTTONS", x: midX, y: my, w: midW, h: 32, size: 15) {
            if device == .controller {
                controls.pad = ControlSettings.defaultPad
            } else {
                controls.keyboard = ControlSettings.defaultKeyboard
            }
            capturing = nil
            saveControls()
        }
        // The self test's name for it.
        if selfTesting { buttonRects["RESET CONTROLS"] = buttonRects["RESET \(device == .controller ? "CONTROLLER" : "KEYBOARD") BUTTONS"] }
        my += 44
        ui.text(device == .controller ? "Sticks always move and aim." : "Numbers 1-9 always buy in the armory.", midX, my, size: 12, color: faint)
        // Which key this copy takes updates from: the same on every copy from the same maker.
        ui.text("Build \(BuildInfo.number).", midX, my + 18, size: 12, color: faint)
        ui.text("Updates only if signed with key \(BuildInfo.keyFingerprint).", midX, my + 34, size: 12, color: faint)

        // The bindings: the device's own column only.
        var ty: Float = 78
        ui.text("ACTION", tableX, ty, size: 15, color: float4(1, 1, 1, 0.6))
        ui.text(device == .controller ? "CONTROLLER" : "KEYBOARD / MOUSE", tableX + actionW, ty, size: 15, color: float4(1, 1, 1, 0.6))
        ty += 20
        ui.text(device == .controller ? "Click, then press a button. Each does all its row says." : "Click, then press a key or mouse button. Each does all its row says.",
                tableX, ty, size: 12, color: faint)
        ty += 20
        // One row an input: what it does held or tapped twice, or by what's in front of you, under its title.
        let actions = GameAction.rows.filter { device == .keyboardMouse || $0.onController }
        // As many as there are, in the room there is above BACK.
        let row: Float = Swift.min(40, (H - 56 - ty) / Float(actions.count))
        let textSize = Swift.min(16, row * 0.45)
        for action in actions {
            if let more = action.more {
                ui.text(action.title, tableX, ty + row * 0.5 - 2 - textSize * 1.1, size: textSize)
                // Kept left of its key's button.
                ui.text(more, tableX, ty + row * 0.5 - 1, size: ui.fit(more, size: Swift.min(12, textSize * 0.78), width: actionW - 8), color: faint)
            } else {
                ui.text(action.title, tableX, ty + (row - 3 - textSize * 1.15) * 0.5, size: textSize)
            }
            if device == .keyboardMouse {
                let waitingKey = capturing == action && !capturingPad
                let keyLabel = waitingKey ? "Press a key..." : InputCode.label(controls.keyboardCode(action))
                if button(ui, keyLabel, x: tableX + actionW, y: ty, w: codeW, h: row - 3, selected: waitingKey, size: textSize - 1) {
                    capturing = action
                    capturingPad = false
                }
            } else {
                let waitingPad = capturing == action && capturingPad
                let padLabel = waitingPad ? "Press..." : InputCode.label(controls.padCode(action))
                if button(ui, "\(padLabel) ", x: tableX + actionW, y: ty, w: codeW, h: row - 3, selected: waitingPad, size: textSize - 1) {
                    capturing = action
                    capturingPad = true
                    capturePad = nil
                }
            }
            ty += row
        }
        if button(ui, "BACK", x: W * 0.5 - 150, y: H - 44, w: 300, h: 36, size: 19) { handleEscape() }
    }

    /// Dragging along the graphics slider.
    private var draggingGraphics = false

    /// GRAPHICS: five steps from FASTER to BETTER QUALITY, lit up to the one chosen. Clicked or dragged along with the
    /// mouse; with a controller, moved along and a step picked. It changes the picture from the next frame.
    private func graphicsSlider(_ ui: UIBatch, x: Float, y: Float, w: Float) {
        let n = GraphicsQuality.steps
        let gap: Float = 6, h: Float = 24, trackY = y + 21
        let bw = (w - gap * Float(n - 1)) / Float(n)
        let m = mouseUI * ui.size
        let faint = float4(1, 1, 1, 0.5)
        ui.text("GRAPHICS", x, y, size: 15, color: float4(1, 1, 1, 0.7))
        let overTrack = m.x >= x - 4 && m.x <= x + w + 4 && m.y >= trackY - 8 && m.y <= trackY + h + 8
        if clicked && overTrack && !usingController { draggingGraphics = true }
        if draggingGraphics && mouseHeld {
            setGraphicsStep(Int(((m.x - x + gap * 0.5) / (bw + gap)).rounded(.down)))
        }
        for i in 0..<n {
            let bx = x + Float(i) * (bw + gap)
            if selfTesting { buttonRects["GRAPHICS \(i + 1)"] = float4(bx, trackY, bw, h) }
            let focused = usingController && menuItems.count == focus
            menuItems.append(float4(bx, trackY, bw, h))
            let hover = !usingController && m.x >= bx && m.x <= bx + bw && m.y >= trackY && m.y <= trackY + h
            if (hover && clicked) || (focused && padActivate) { setGraphicsStep(i) }
            let on = i <= graphicsStep
            ui.rect(bx, trackY, bw, h, on ? MenuPalette.water : hover ? MenuPalette.slateHover : MenuPalette.slate)
            if i == graphicsStep { ui.rect(bx, trackY, bw, 2, MenuPalette.waterEdge) }
            if hover && on { ui.rect(bx, trackY, bw, h, float4(1, 1, 1, 0.1)) }
            if hover && !on { ui.rect(bx, trackY, 3, h, MenuPalette.waterEdge) }
            if focused { ui.frame(bx - 2, trackY - 2, bw + 4, h + 4, 2.5, MenuPalette.waterEdge) }
        }
        ui.text("FASTER", x, trackY + h + 5, size: 12, color: faint)
        ui.text("BETTER QUALITY", x + w, trackY + h + 5, size: 12, color: faint, align: .right)
    }

    /// The mouse's turn when aimed, on the same scale as the look sensitivity's.
    private func adsSensitivitySlider(_ ui: UIBatch, x: Float, y: Float, w: Float) {
        let r = GameView.sensitivityRange
        let m = mouseUI * ui.size
        let trackY = y + 34, h: Float = 8
        let over = m.x >= x - 8 && m.x <= x + w + 8 && m.y >= trackY - 14 && m.y <= trackY + h + 14
        if clicked && over { draggingAdsSlider = true }
        if draggingAdsSlider && mouseHeld {
            let t = saturate((m.x - x) / w)
            controls.mouseAdsSensitivityValue = r.lowerBound + (r.upperBound - r.lowerBound) * t
            saveControls()
        }
        let value = mouseAdsSensitivity
        let t = (value - r.lowerBound) / (r.upperBound - r.lowerBound)
        ui.text("ADS SENSITIVITY", x, y, size: 16, color: float4(1, 1, 1, 0.7))
        ui.text(String(format: "%.1f", value * 1000), x + w, y - 2, size: 19, align: .right)
        ui.rect(x, trackY, w, h, float4(1, 1, 1, 0.16))
        ui.rect(x, trackY, w * t, h, MenuPalette.water)
        let knob = x + w * t
        ui.rect(knob - 7, trackY - 7, 14, h + 14, draggingAdsSlider || over ? float4(1, 1, 1, 1) : float4(0.88, 0.88, 0.88, 1))
    }

    /// The soldiers screen: the first of the three in view, what was last put on the stage, the record open over it, a
    /// soldier the player has been asked to confirm deleting, and the cards' places for tests.
    private var soldierPage = 0
    private var soldiersShown: String?
    private var soldierRecordOpen = false
    private var soldierDeleteAsked: String?
    private var soldierCards: [(x: Float, y: Float, w: Float, h: Float)] = []
    /// The creator is making a new soldier rather than changing this one's look; and where it goes back to.
    private var creatingSoldier = false
    private var creatorReturn = Screen.soldiers

    /// The character the player has been asked to confirm giving a bandana to.
    private var bandanaAsked: String?

    // MARK: two-window network test

    private var buttonRects: [String: float4] = [:]

    /// `--net-window host|join DIR`: this real app clicks through the real menus and plays, against a second copy
    /// of itself. Steps wait for conditions and frames rather than for clock times, so a busy machine can't fake a
    /// failure. The window stays in the background and real input is ignored.
    func runNetWindowTest(role: String, directory: String) {
        testPort = 27799
        let testAddress = "127.0.0.1:27799"
        selfTesting = true
        chatVisible = true
        controls = ControlSettings()
        settings = MatchSettings()
        // `--map` is the host's choice. The joining copy must discover it, not be told it here.
        if role == "host" { settings.map = Headless.mapArgument }
        loadMap(settings.map)
        game.settings = settings
        sensitivity = 0.0021   // a known start, whatever the player has saved
        isPaused = true
        enableSetNeedsDisplay = false
        Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.draw() }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        if let i = CommandLine.arguments.firstIndex(of: "--character"), i + 1 < CommandLine.arguments.count,
           let c = CharacterRoster.character(id: CommandLine.arguments[i + 1]) {
            choose(c)
        }
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("[\(role)] \(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { failures += 1 }
        }
        func inject(_ body: () -> Void) {
            injecting = true
            body()
            injecting = false
        }
        func key(_ code: Int, down: Bool, characters: String = "") {
            guard let e = NSEvent.keyEvent(with: down ? .keyDown : .keyUp, location: .zero, modifierFlags: [], timestamp: 0,
                                           windowNumber: window?.windowNumber ?? 0, context: nil, characters: characters,
                                           charactersIgnoringModifiers: characters, isARepeat: false, keyCode: UInt16(code)) else { return }
            inject { if down { keyDown(with: e) } else { keyUp(with: e) } }
        }
        func press(_ code: Int) {
            key(code, down: true)
            key(code, down: false)
        }
        func click(_ label: String) -> Bool {
            guard let r = buttonRects[label] else { return false }
            let ui = renderer.ui.size
            let px = (r.x + r.z * 0.5) / ui.x * Float(bounds.width)
            let py = (1 - (r.y + r.w * 0.5) / ui.y) * Float(bounds.height)
            let p = convert(NSPoint(x: CGFloat(px), y: CGFloat(py)), to: nil)
            for (type, handler) in [(NSEvent.EventType.mouseMoved, mouseMoved), (.leftMouseDown, mouseDown), (.leftMouseUp, mouseUp)] as [(NSEvent.EventType, (NSEvent) -> Void)] {
                guard let e = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: 0, windowNumber: window?.windowNumber ?? 0,
                                                 context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { continue }
                inject { handler(e) }
            }
            return true
        }
        func shot(_ name: String) {
            if let cb = renderer.queue.makeCommandBuffer() {
                cb.commit()
                cb.waitUntilCompleted()
            }
            renderer.savePNG(to: "\(directory)/\(role)_\(name).png")
        }

        struct Step {
            var name: String
            var timeout: Double
            var ready: () -> Bool
            var action: () -> Void
        }
        var steps: [Step] = []
        func step(_ name: String, timeout: Double = 30, ready: @escaping () -> Bool = { true }, _ action: @escaping () -> Void = {}) {
            steps.append(Step(name: name, timeout: timeout, ready: ready, action: action))
        }
        var startPos = float3.zero
        var startMag = 0
        var startYaw: Float = 0
        var moneyBefore = 0

        step("the menu has a MULTIPLAYER button", ready: { self.buttonRects["MULTIPLAYER"] != nil }) { _ = click("MULTIPLAYER") }
        step("the multiplayer screen opens", ready: { self.screen == .multiplayer }) {}
        if role == "host" {
            step("HOST A GAME is offered", ready: { self.buttonRects["HOST A GAME"] != nil }) { _ = click("HOST A GAME") }
            step("the lobby opens", ready: { self.screen == .lobby && self.netHost != nil }) { shot("lobby_empty") }
            step("the other player arrives in the lobby", timeout: 60, ready: { (self.netHost?.playerCount ?? 0) >= 2 }) { print("[host] players: \(self.netHost?.lobbyPlayers.map(\.name) ?? [])") }
            step("frames settle", ready: { self.buttonRects["START MATCH"] != nil }) {
                shot("lobby_full")
                var crowd = (0..<5).map { LobbyPacket.Player(name: "Attacker \($0)", characterId: "rook", isHost: $0 == 0, nomination: $0 == 1 ? MapPick.map(.cloister).code : 0) }
                crowd += (0..<15).map { LobbyPacket.Player(name: "Defender \($0)", characterId: $0 % 2 == 0 ? "hale" : "osei", isHost: false, nomination: $0 < 5 ? MapPick.random.code : 0) }
                self.lobbyPreview = crowd
            }
            step("a lopsided room shows its problem", ready: { !self.teamsFit }) {
                self.settings.teamAllowance = 10
                self.game.settings = self.settings
            }
            step("lopsided teams can be shown", ready: { self.teamsFit }) {
                shot("lobby_5v15")
                self.settings.teamAllowance = 2
                self.game.settings = self.settings
                self.lobbyPreview = nil
            }
            step("START MATCH begins the game", ready: { self.buttonRects["START MATCH"] != nil }) { _ = click("START MATCH") }
        } else {
            if CommandLine.arguments.contains("--discover") {
                step("the host appears in the games list", timeout: 40, ready: { self.buttonRects["JOIN  AliceHost"] != nil }) {
                    print("[join] found: \(self.browser?.games.map(\.name) ?? [])")
                    shot("games_list")
                    _ = click("JOIN  AliceHost")
                }
            } else {
            step("the address box appears", ready: { self.buttonRects["JOIN"] != nil }) {
                for c in testAddress {
                    let s = String(c)
                    key(c == "." ? kVK_ANSI_Period : kVK_ANSI_1, down: true, characters: s)
                    key(c == "." ? kVK_ANSI_Period : kVK_ANSI_1, down: false, characters: s)
                }
            }
            step("the typed address is what was typed", ready: { self.typedAddress == testAddress }) { _ = click("JOIN") }
            }
            // Still loading the host's map when they press Start, this goes straight past the lobby. That's right too.
            step("the lobby opens and finds the host", timeout: 60, ready: { self.screen == .playing || (self.screen == .lobby && (self.netClient?.lobby.players.count ?? 0) >= 2) }) {
                print("[join] players: \(self.netClient?.lobby.players.map(\.name) ?? [])")
                shot("lobby")
            }
        }
        step("the match starts on this machine", timeout: 90, ready: { self.screen == .playing && self.game.role != .offline }) { shot("freeze") }
        step("this machine is on the host's map", ready: { self.game.map.id == Headless.mapArgument }) { print("[\(role)] map \(self.game.map.id.rawValue)") }
        step("the buy menu opens", ready: { self.game.canBuy && self.game.player.money >= 650 }) {
            moneyBefore = self.game.player.money
            press(kVK_ANSI_B)
            press(kVK_ANSI_5)   // armor
            press(kVK_ANSI_B)
        }
        step("the purchase comes back from the game", timeout: 10, ready: { self.game.player.armor >= 100 }) {
            check("buying armor costs money", self.game.player.money == moneyBefore - Game.armorPrice, "\(moneyBefore) -> \(self.game.player.money)")
        }
        step("the round goes live", timeout: 20, ready: { self.game.phase == .live }) {
            startPos = self.game.player.pos
            startYaw = self.game.player.yaw
            key(kVK_ANSI_W, down: true)
            self.mouseDelta += float2(240, 0)
        }
        step("W moves the soldier", timeout: 8, ready: { length(self.game.player.pos - startPos) > 3 }) {
            key(kVK_ANSI_W, down: false)
            check("mouse turns the view", abs(wrapAngle(self.game.player.yaw - startYaw)) > 0.2)
            startMag = self.game.player.mag[self.game.player.slot]
            self.held.insert(InputCode.mouse(0))
        }
        step("firing uses ammunition, as counted by the host", timeout: 6, ready: { !self.game.player.alive || self.game.player.mag[self.game.player.slot] < startMag }) {
            self.held.remove(InputCode.mouse(0))
            shot("firing")
            print("[\(role)] magazine \(startMag) -> \(self.game.player.mag[self.game.player.slot]), alive \(self.game.player.alive)")
        }
        step("the two games keep running a while", timeout: 25, ready: { self.game.roundNumber >= 2 || self.game.timeLeft < 95 }) {
            shot("later")
            let g = self.game
            print("[\(role)] \(g.player.name) \(g.player.team.name) round \(g.roundNumber) score \(g.scores) role \(g.role) roster \(g.soldiers.map(\.name))")
            let humans = g.soldiers.filter { $0.name == "AliceHost" || $0.name == "BobJoin" }
            check("both people are in the game", humans.count == 2, "\(humans.map(\.name))")
            if let c = self.netClient {
                print(String(format: "[join] snapshots %d, mean prediction correction %.3f m, largest %.3f m", c.snapshotsReceived, c.averageCorrection, c.largestCorrection))
            }
        }
        // Played to the end, everyone goes back to the lobby and on to another match.
        var nominated = MapPick.random
        func type(_ s: String) {
            for c in s {
                key(kVK_ANSI_A, down: true, characters: String(c))
                key(kVK_ANSI_A, down: false, characters: String(c))
            }
        }
        func heard(_ text: String) -> Bool { self.game.chatLines.contains { $0.text == text } }
        if role == "host" {
            step("the host's match can end", ready: { self.netHost?.started == true }) {
                self.game.scores = [0, self.game.pointsToWin - 1]
                self.game.endRound(.timeUp)
            }
        }
        step("everyone is back in the lobby", timeout: 120, ready: { self.screen == .lobby }) {
            shot("lobby_after_match")
            if role == "join" {
                let other = MapID.allCases.first { $0 != self.game.map.id } ?? .foundry
                nominated = .map(other)
                _ = click(other.title.uppercased())
            }
        }
        if role == "host" {
            var nominatedAt = 0.0
            step("a nomination reaches the host", timeout: 30, ready: { self.netHost?.lobbyPlayers.contains { $0.nomination != 0 } == true }) {
                shot("lobby_nomination")
                check("a nomination doesn't change the map", self.game.map.id == Headless.mapArgument && self.settings.map == Headless.mapArgument)
                nominatedAt = CACurrentMediaTime()
            }
            step("the other player's chat arrives in the lobby", timeout: 30, ready: { heard("hello from bob") }) { press(kVK_Return) }
            step("Return opens chat", ready: { self.chatInput != nil }) {
                type("hi bob")
                shot("chat_typing")
                press(kVK_Return)
            }
            step("the host hears itself", ready: { heard("hi bob") }) {
                check("sending closes the box", self.chatInput == nil)
                nominatedAt = CACurrentMediaTime()
            }
            // Long enough for the other side to look at its own lobby.
            step("the host takes a moment over it", ready: { CACurrentMediaTime() - nominatedAt > 6 }) { _ = click("START MATCH") }
        } else {
            step("the host sees it come back", timeout: 30, ready: { self.netClient?.lobby.players.contains { $0.nomination == nominated.code } == true }) {
                shot("lobby_nominated")
                press(kVK_ANSI_Y)
            }
            step("the chat key opens chat in the lobby", ready: { self.chatInput != nil }) {
                check("the key that opened it isn't typed", self.chatInput == "", self.chatInput ?? "")
                type("hello from bob")
                press(kVK_Return)
            }
            step("a message comes back from the host", ready: { heard("hello from bob") }) {}
            step("the host's reply arrives", timeout: 30, ready: { heard("hi bob") }) {
                shot("chat_lobby")
                _ = click("HIDE CHAT")
            }
            step("chat can be hidden in the lobby", ready: { !self.chatVisible }) {
                shot("chat_hidden")
                press(kVK_ANSI_Y)
            }
            step("the chat key shows hidden chat again and opens the box", ready: { self.chatVisible && self.chatInput != nil }) {
                press(kVK_Escape)
            }
            step("and Esc closes it", ready: { self.chatInput == nil }) {}
        }
        step("the next match starts on this machine", timeout: 60, ready: { self.screen == .playing && !self.game.matchOver && self.game.scores == [0, 0] && self.game.soldiers.contains { $0.name == "BobJoin" } && self.game.soldiers.contains { $0.name == "AliceHost" } }) {
            shot("second_match")
            print("[\(role)] second match, roster \(self.game.soldiers.map(\.name))")
        }
        if role == "join" {
            step("the chat key works in a match", ready: { self.screen == .playing }) { press(kVK_ANSI_Y) }
            step("chat opens in a match", ready: { self.chatInput != nil }) {
                key(kVK_ANSI_W, down: true, characters: "w")
                check("typing doesn't move you", self.chatInput == "w" && !self.held.contains(kVK_ANSI_W), self.chatInput ?? "")
                key(kVK_ANSI_W, down: false, characters: "w")
                press(kVK_Delete)
                check("delete takes a letter back", self.chatInput == "")
                press(kVK_Escape)
            }
            step("Esc closes chat", ready: { self.chatInput == nil }) {
                check("without opening the pause menu", self.screen == .playing)
                press(kVK_ANSI_Y)
            }
            step("chat opens again", ready: { self.chatInput != nil }) {
                type("gg wp")
                shot("chat_typing_match")
                press(kVK_Return)
            }
            step("a message comes back in a match", ready: { heard("gg wp") }) {}
            step("the host's answer arrives in the match", timeout: 30, ready: { heard("nice") }) { shot("chat_match") }
        } else {
            step("the other player's chat arrives in the match", timeout: 60, ready: { heard("gg wp") }) { press(kVK_Return) }
            step("Return opens chat in a match", ready: { self.chatInput != nil }) {
                type("nice")
                press(kVK_Return)
            }
            step("the host's answer is sent", ready: { heard("nice") }) { shot("chat_match") }
        }
        if role == "host" {
            // Stay up until the other side is finished and gone, so its checks all run against a live host.
            step("the other player leaves and a bot takes over", timeout: 60, ready: { self.game.soldiers.contains { $0.name == "BobJoin (bot)" } }) {}
        }

        var index = 0
        var frameMark = drawCount
        var started = CACurrentMediaTime()
        Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] timer in
            guard let self = self else { return }
            guard index < steps.count else {
                timer.invalidate()
                print("[\(role)] \(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")")
                self.leaveOnlineGame(message: "")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { exit(failures == 0 ? 0 : 1) }
                return
            }
            let s = steps[index]
            // A few frames between steps: menus only learn of a click, or draw a button, inside a frame.
            guard self.drawCount - frameMark >= 3 else { return }
            if s.ready() {
                check(s.name, true)
                s.action()
                index += 1
                frameMark = self.drawCount
                started = CACurrentMediaTime()
            } else if CACurrentMediaTime() - started > s.timeout {
                check(s.name, false, "timed out on screen \(self.screen)")
                print("[\(role)] \(failures) FAILED")
                exit(1)
            }
        }
    }

    // MARK: menu, controls and controller test

    /// `--ui-test DIR`: drives the real menus and input handlers: name, rebinding, bots, maps, weapons on the
    /// ground, and a simulated controller. Steps wait for frames, never for clock times. Nothing it changes is saved.
    func runUITest(directory: String) {
        selfTesting = true
        controls = ControlSettings()
        settings = MatchSettings()
        savedName = ""
        character = CharacterRoster.fallback
        sensitivity = 0.0021
        loadMap(.saltline)
        game.settings = settings
        game.setupTeams(player: character, name: playerName)
        isPaused = true
        enableSetNeedsDisplay = false
        Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.draw() }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { failures += 1 }
        }
        func inject(_ body: () -> Void) {
            injecting = true
            body()
            injecting = false
        }
        func key(_ code: Int, down: Bool, characters: String = "") {
            guard let e = NSEvent.keyEvent(with: down ? .keyDown : .keyUp, location: .zero, modifierFlags: [], timestamp: 0,
                                           windowNumber: window?.windowNumber ?? 0, context: nil, characters: characters,
                                           charactersIgnoringModifiers: characters, isARepeat: false, keyCode: UInt16(code)) else { return }
            inject { if down { keyDown(with: e) } else { keyUp(with: e) } }
        }
        func press(_ code: Int, characters: String = "") {
            key(code, down: true, characters: characters)
            key(code, down: false, characters: characters)
        }
        func click(_ label: String) {
            guard let r = buttonRects[label] else {
                check("button exists: \(label)", false, "have \(buttonRects.keys.sorted().prefix(12))")
                return
            }
            let ui = renderer.ui.size
            let px = (r.x + r.z * 0.5) / ui.x * Float(bounds.width)
            let py = (1 - (r.y + r.w * 0.5) / ui.y) * Float(bounds.height)
            let p = convert(NSPoint(x: CGFloat(px), y: CGFloat(py)), to: nil)
            for (type, handler) in [(NSEvent.EventType.mouseMoved, mouseMoved), (.leftMouseDown, mouseDown), (.leftMouseUp, mouseUp)] as [(NSEvent.EventType, (NSEvent) -> Void)] {
                guard let e = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: 0, windowNumber: window?.windowNumber ?? 0,
                                                 context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { continue }
                inject { handler(e) }
            }
        }
        func leftClick() {
            for (type, handler) in [(NSEvent.EventType.leftMouseDown, mouseDown), (.leftMouseUp, mouseUp)] as [(NSEvent.EventType, (NSEvent) -> Void)] {
                guard let e = NSEvent.mouseEvent(with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window?.windowNumber ?? 0,
                                                 context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { continue }
                inject { handler(e) }
            }
        }
        func mouseFire(down: Bool) {
            guard let e = NSEvent.mouseEvent(with: down ? .leftMouseDown : .leftMouseUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window?.windowNumber ?? 0,
                                             context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return }
            inject { if down { mouseDown(with: e) } else { mouseUp(with: e) } }
        }
        func shot(_ name: String) {
            if let cb = renderer.queue.makeCommandBuffer() {
                cb.commit()
                cb.waitUntilCompleted()
            }
            renderer.savePNG(to: "\(directory)/ui_\(name).png")
        }
        func padDown(_ b: PadButton) {
            var s = controller.simulated ?? PadState()
            s.pressed.insert(b)
            controller.simulated = s
        }
        func padUp(_ b: PadButton) {
            var s = controller.simulated ?? PadState()
            s.pressed.remove(b)
            controller.simulated = s
        }

        // One closure per frame-separated step; each sees the result of the last.
        var steps: [() -> Void] = []
        func step(_ body: @escaping () -> Void) { steps.append(body) }
        // The game master's loading screens, each pictured once while it is up.
        var loadingShot: GameMaster.Plan?
        var loadingShots = 0

        // The locker ---------------------------------------------------------------------------------
        step {
            check("a new player starts at level 1 with nothing to open", self.career.level == 1 && self.career.packsWaiting == 0 && self.buttonRects["LOCKER"] != nil)
            shot("menu")
            // Enough for level 10: a common pack for each of nine levels, and the first gold one.
            self.career.xp = Career.experience(for: 10)
            self.applyCareer()
        }
        step {}
        step {
            check("at level 10 the menu says there are packs to open", self.career.level == 10 && self.career.packsWaiting == 10 && self.buttonRects["LOCKER: 10 PACKS TO OPEN"] != nil, "level \(self.career.level)")
            click("LOCKER: 10 PACKS TO OPEN")
        }
        for _ in 0..<4 { step {} }
        step {
            check("the locker opens", self.screen == .locker)
            shot("locker")
            click("OPEN A GOLD PACK  (1)")
        }
        // The finish comes up over most of a second, and the buttons after it.
        for _ in 0..<80 { step {} }
        step {
            check("a pack has a finish in it", self.packReveal != nil && self.career.owned.count == 1 && self.career.ownedCount(.gold) == 1 && self.career.packsWaiting == 9)
            shot("pack")
            click("PUT IT ON")
        }
        for _ in 0..<4 { step {} }
        step {
            let got = self.career.owned.first.flatMap(WeaponSkin.skin)
            check("putting it on puts it on that gun, for the player's own soldier too",
                  got.map { self.career.equipped[$0.kind.rawValue] == $0.id && self.game.player.weaponSkins[$0.kind.rawValue] == $0.id } ?? false && self.packReveal == nil)
            shot("locker_wearing")
            click("STANDARD")
        }
        step {
            check("STANDARD takes it off again", self.career.equipped.allSatisfy { $0 == 0 } && self.game.player.weaponSkins.allSatisfy { $0 == 0 })
            click("BACK")
        }
        step { check("and BACK goes back to the main menu", self.screen == .menu) }

        // Soldiers ---------------------------------------------------------------------------------
        func clickCard(_ i: Int) {
            guard i < soldierCards.count else { return check("soldier card \(i) is shown", false, "\(soldierCards.count) cards") }
            let r = soldierCards[i]
            let ui = renderer.ui.size
            let px = (r.x + r.w * 0.5) / ui.x * Float(bounds.width)
            let py = (1 - (r.y + r.h * 0.5) / ui.y) * Float(bounds.height)
            let p = convert(NSPoint(x: CGFloat(px), y: CGFloat(py)), to: nil)
            for (type, handler) in [(NSEvent.EventType.mouseMoved, mouseMoved), (.leftMouseDown, mouseDown), (.leftMouseUp, mouseUp)] as [(NSEvent.EventType, (NSEvent) -> Void)] {
                guard let e = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: 0, windowNumber: window?.windowNumber ?? 0,
                                                 context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { continue }
                inject { handler(e) }
            }
        }
        var firstSoldier = ""
        var firstLevel = 0
        step { click("SOLDIER: \(self.playerName.uppercased())") }
        step {
            check("SOLDIER opens the player's soldiers", self.screen == .soldiers && self.profiles.soldiers.count == 1)
            check("one soldier, a card to make another, then the roster", self.soldierCards.count == 3 && self.characterEntries.count == 2 + CharacterRoster.all.count)
            firstSoldier = self.profiles.current
            firstLevel = self.career.level
            clickCard(1)
        }
        step {
            check("NEW SOLDIER opens the creator for a new one", self.screen == .creator && self.creatingSoldier)
            self.closeCreator(wear: true)
        }
        step {
            check("wearing the made soldier adds a soldier and plays as them", self.screen == .soldiers && self.profiles.soldiers.count == 2
                  && self.profiles.current != firstSoldier && self.character.isMade)
            check("a new soldier starts from level 1 with no finishes", self.career.level == 1 && self.career.owned.isEmpty && firstLevel > 1,
                  "first was level \(firstLevel)")
            check("and is named straight away", self.editingName)
            for c in "Bravo" { press(kVK_ANSI_A, characters: String(c)) }
            press(kVK_Return)
        }
        step {
            check("typing names the new soldier", self.profiles.active.name == "Bravo" && !self.editingName, self.profiles.active.name)
            // Three more, with records and badges, so the row has to scroll.
            let looks = CharacterLook.presets.map(\.1)
            for (k, name) in ["Kilo", "Zulu", "Echo"].enumerated() {
                var p = SoldierProfile(name: name, look: looks[(k + 1) % looks.count].id)
                p.career.xp = Career.experience(for: 12 + k * 20)
                p.badges = ["br_20_bomb": 1, "br_4k": 1, "br_win": 2, "ch_ace": 1, "ch_plant": 6, "tr_take": 3].filter { _ in k != 2 }
                var r = ModeRecord()
                r.kills = 40 + k * 10; r.deaths = 30; r.matches = 6; r.wins = 4; r.roundsWon = 30; r.rounds = 50
                p.records[.charge] = r
                var b = ModeRecord()
                b.matches = 9; b.wins = 2 + k; b.kills = 61; b.bestKills = 16 + k * 2; b.bestDamage = 3810; b.topTen = 7
                p.records[.royale] = b
                self.profiles.soldiers.insert(p, at: 0)
            }
            self.soldierPage = 0
        }
        for _ in 0..<12 { step {} }
        step {
            check("three soldiers and no more are in view", self.soldierCards.count == 3 && self.profiles.soldiers.count == 5)
            check("they stand on the stage", self.presenter.squadShowcase?.count == 3)
            shot("soldiers")
            click(">")
        }
        step {
            check("> scrolls one along", self.soldierPage == 1)
            press(kVK_RightArrow)
        }
        step {
            check("so does the right arrow key", self.soldierPage == 2)
            press(kVK_LeftArrow)
            press(kVK_LeftArrow)
        }
        step {
            check("left goes back to the start", self.soldierPage == 0)
            clickCard(1)
        }
        step {
            check("clicking a card plays as that soldier", self.profiles.active.name == "Zulu" && self.career.level == 32 && self.playerName == "Zulu",
                  "\(self.profiles.active.name) level \(self.career.level)")
            check("their own look goes on", self.character.id == self.profiles.active.look)
            self.soldierPage = (self.stockEntryIndex("hale") ?? 0) - 1
        }
        for _ in 0..<6 { step {} }
        step {
            check("the roster follows the soldiers in the same row", self.soldierPage == 5 + 1 + 4 - 1, "page \(self.soldierPage)")
            shot("characters_roster")
            clickCard(1)
        }
        step {
            check("a roster character goes on the soldier being played", self.character.id == "hale" && self.profiles.active.wearing == "hale"
                  && self.profiles.active.name == "Zulu" && self.game.player.team == .defenders)
            self.soldierPage = 0
        }
        step { clickCard(1) }
        step {
            check("clicking the soldier being played puts their own look back on", self.character.id == self.profiles.active.look && self.profiles.active.name == "Zulu")
            click("RECORD AND BADGES")
        }
        for _ in 0..<4 { step {} }
        step {
            check("the record opens", self.soldierRecordOpen)
            shot("soldier_record")
            click("CLOSE")
        }
        step {
            check("and closes", !self.soldierRecordOpen)
            click("DELETE")
        }
        step { click("SURE? DELETE ZULU") }
        step {
            check("a soldier can be deleted, after asking", self.profiles.soldiers.count == 4 && !self.profiles.soldiers.contains { $0.name == "Zulu" })
            // The rest of the test plays as the first soldier again.
            self.switchSoldier(to: firstSoldier)
            check("back to the first soldier and their career", self.profiles.current == firstSoldier && self.career.level == firstLevel)
            click("BACK")
        }
        step { check("BACK leaves the soldiers for the menu", self.screen == .menu) }

        // Name -------------------------------------------------------------------------------------
        step { click("SETTINGS AND CONTROLS") }
        step {
            check("settings open from the main menu", self.screen == .settings)
            shot("settings")
            click(self.playerName)
        }
        step {
            check("clicking the name starts editing", self.editingName)
            for c in "Alex 9" { press(kVK_ANSI_A, characters: String(c)) }
            press(kVK_ANSI_A, characters: "\u{00E9}")
            press(kVK_Delete)
            press(kVK_Return)
        }
        step {
            check("typing changes the name, without unsupported letters", self.savedName == "Alex " && !self.editingName, "'\(self.savedName)'")
            click(self.playerName)
        }
        step {
            press(kVK_ANSI_Z, characters: "Z")
            press(kVK_Return)
        }
        // Rebinding -----------------------------------------------------------------------------------
        step {
            check("the scope shows F", InputCode.label(self.controls.keyboardCode(.scope)) == "F")
            click("F")
        }
        step {
            check("clicking a binding waits for input", self.capturing == .scope && !self.capturingPad)
            shot("capturing")
            press(kVK_ANSI_T, characters: "t")
        }
        step {
            check("a key can be assigned", self.controls.keyboardCode(.scope) == kVK_ANSI_T && self.capturing == nil)
            click("T")
        }
        step {
            guard let e = NSEvent.mouseEvent(with: .rightMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: self.window?.windowNumber ?? 0,
                                             context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return }
            inject { self.rightMouseDown(with: e) }
        }
        step {
            check("a mouse button can be assigned", self.controls.keyboardCode(.scope) == InputCode.mouse(1))
            click("Right click")
        }
        step { press(kVK_Escape) }
        step {
            check("Esc cancels without changing it", self.controls.keyboardCode(.scope) == InputCode.mouse(1) && self.capturing == nil && self.screen == .settings)
            click("RESET CONTROLS")
        }
        step {
            check("reset restores F", self.controls.keyboardCode(.scope) == kVK_ANSI_F)
            // The controller's own settings are on its tab.
            self.settingsDevice = .controller
        }
        step {
            check("the controller tab shows the controller's settings", self.buttonRects["SLOWER AIMED"] != nil && self.buttonRects["T"] == nil)
            click("STRONG")
        }
        step {
            check("aim assist level changes", self.controls.aimAssistLevel == 3)
            click("NORMAL")
        }
        step { click("FASTER") }
        step {
            check("controller aim speed changes", self.controls.padSensitivity > 1)
            self.settingsDevice = .keyboardMouse
            self.presenter.fieldOfView = Presenter.defaultFieldOfView   // a known start, whatever the player has saved
        }
        step { click("WIDER") }
        step {
            check("WIDER widens the field of view", self.presenter.fieldOfView == Presenter.defaultFieldOfView + 2,
                  String(format: "%.0f", self.presenter.fieldOfView))
            shot("settings_fov")
            click("NARROWER")
        }
        step { click("NARROWER") }
        step {
            check("NARROWER narrows it", self.presenter.fieldOfView == Presenter.defaultFieldOfView - 2, String(format: "%.0f", self.presenter.fieldOfView))
            self.presenter.fieldOfView = Presenter.fieldOfViewRange.upperBound
        }
        step { click("WIDER") }
        step {
            check("it stops at the widest", self.presenter.fieldOfView == Presenter.fieldOfViewRange.upperBound)
            check("the test didn't save it", UserDefaults.standard.object(forKey: GameView.fieldOfViewKey) == nil
                  || UserDefaults.standard.float(forKey: GameView.fieldOfViewKey) != Presenter.fieldOfViewRange.upperBound)
            self.presenter.fieldOfView = Presenter.defaultFieldOfView
            self.chatVisible = true   // a known start, whatever the player has saved
        }
        step { click("CHAT: ON") }
        step {
            check("chat can be turned off in settings", !self.chatVisible)
            shot("settings_chat_off")
            click("CHAT: OFF")
        }
        step {
            check("and on again", self.chatVisible)
            click("BACK")
        }
        // Bots ----------------------------------------------------------------------------------------
        step {
            check("back returns to the main menu", self.screen == .menu)
            shot("menu")
            click("PLAY")
        }
        step {
            check("PLAY opens the lobby", self.screen == .lobby && !self.isOnline)
            shot("lobby_solo")
            click("BOTS: 4 + 5")
        }
        step {
            check("the bots screen opens", self.screen == .bots)
            click("+5")
        }
        step {
            check("attackers go up", self.settings.bots[0].count == 9)
            click(" +5")
        }
        step {
            check("defenders go up", self.settings.bots[1].count == 10)
            click("Marlow  -  NORMAL")
        }
        step {
            check("clicking a bot changes its difficulty", self.settings.bots[0][0] == .hard && self.settings.bots[0][1] == .normal)
            click(" EASY ")
        }
        step {
            check("a whole team can be set at once", self.settings.bots[1].allSatisfy { $0 == .newb })
            self.settings.setBotCount(32, team: .attackers)
            self.settings.setBotCount(32, team: .defenders)
        }
        step { shot("bots_full") }
        step {
            for _ in 0..<8 { click("+5") }
        }
        step {
            check("attackers stop at 32", self.settings.bots[0].count == 32)
            self.settings.setBotCount(9, team: .attackers)
            self.settings.setBotCount(10, team: .defenders)
        }
        step { click("BACK") }
        // Maps -----------------------------------------------------------------------------------------
        step {
            check("back to the lobby from the bots", self.screen == .lobby)
            click("FOUNDRY")
        }
        step {
            check("choosing a map loads it", self.game.map.id == .foundry && self.settings.map == .foundry)
            click("CLOISTER")
        }
        step {
            check("and another", self.game.map.id == .cloister)
            click("SALTLINE")
        }
        step {
            check("and back", self.game.map.id == .saltline)
            click("+")
        }
        step {
            check("more points to win", self.settings.pointsToWin == 9, "\(self.settings.pointsToWin)")
            self.settings.pointsToWin = MatchSettings.pointsRange.upperBound
            click("+")
        }
        step {
            check("points stop at the top", self.settings.pointsToWin == MatchSettings.pointsRange.upperBound, "\(self.settings.pointsToWin)")
            self.settings.pointsToWin = 2
            click("-")
        }
        step {
            check("fewer points to win", self.settings.pointsToWin == 1)
            click("-")
        }
        step {
            check("points stop at one", self.settings.pointsToWin == 1)
            self.settings.pointsToWin = 3
            check("there's no allowance on your own", self.buttonRects[" + "] == nil)
            click("SOLDIER: \(self.playerName.uppercased()) - \(self.character.team.name)")
        }
        step {
            check("the lobby offers the soldiers", self.screen == .soldiers && self.returnTo == .lobby)
            click("DONE")
        }
        step {
            check("and it comes back to the lobby", self.screen == .lobby)
            click("SURPRISE ME")
        }
        step {
            check("random can be picked", self.settings.randomMap && self.settings.mapPick == .random)
            click("START MATCH")
        }
        step {
            check("random plays another map of the same kind", self.screen == .playing && self.game.map.id != .saltline && self.game.map.id.kind == .charge, self.game.map.id.rawValue)
            // Random may land on a territory map, which is one long round whatever the lobby said.
            check("the points reach the match", self.game.pointsToWin == (self.game.mode == .territory ? Game.territoryRoundsToWin : 3), "\(self.game.pointsToWin) on \(self.game.map.id.rawValue)")
            self.game.scores = [2, 0]
            self.game.endRound(.bombExploded)
            self.game.highlights.removeAll()
            self.game.phaseTime = 0
            check("the chosen number of points ends it", self.game.matchOver)
        }
        step {
            shot("final_scoreboard")
            check("the final scoreboard shows", self.game.matchResultsShowing && self.screen == .playing)
            press(kVK_Return)
        }
        step {
            check("Enter goes back to the lobby", self.screen == .lobby && !self.game.matchOver)
            check("the lobby says how it went", self.lastResult.text == "ATTACKERS WON 3 - 0", self.lastResult.text)
            shot("lobby_after_match")
            click("SALTLINE")
        }
        step {
            check("a map can be picked again", self.game.map.id == .saltline && !self.settings.randomMap)
            self.settings.pointsToWin = 8
            click("START MATCH")
        }
        step {
            self.game.scores = [0, 7]
            self.game.endRound(.timeUp)
            self.game.highlights.removeAll()
            self.game.phaseTime = 0
            self.game.resultsTime = Game.resultsHoldTime - 0.05
        }
        step {}
        step {}
        step {
            check("left alone, the scoreboard goes back to the lobby", self.screen == .lobby, "\(self.screen)")
            check("whoever won", self.lastResult.text == "DEFENDERS WON 0 - 8", self.lastResult.text)
            click("START MATCH")
        }
        step {
            press(kVK_Escape)
        }
        var soldiersBeforeInvite = 0
        step {
            check("the pause menu is up", self.screen == .paused)
            // Friends can be let into a match already going on. Never on the game's own port in a test.
            self.testPort = 0
            soldiersBeforeInvite = self.game.soldiers.count
            click("INVITE A FRIEND")
        }
        step {
            let h = self.netHost
            check("INVITE A FRIEND opens the match going on to friends, as it is",
                  h?.started == true && self.game.role == .host && self.game.soldiers.count == soldiersBeforeInvite && self.screen == .paused
                  && (h?.server.boundPort ?? 0) != NetConfig.defaultPort && self.buttonRects["INVITE BY MESSAGE"] != nil,
                  "port \(h?.server.boundPort ?? 0)")
            shot("pause_invite")
            click("BACK TO THE LOBBY")
        }
        step {
            check("a match can be called off", self.screen == .lobby && self.lastResult.text.isEmpty, self.lastResult.text)
            // Back to playing alone for the rest of the test.
            self.leaveOnlineGame(message: "")
            self.testPort = nil
            self.openSoloLobby()
        }
        step {
            check("leaving closes the game to others again", self.netHost == nil && self.game.role == .offline && self.screen == .lobby)
            click("TERRITORY")
        }
        // Only the buttons drawn from here on, to see which maps the kind shows.
        step { self.buttonRects.removeAll() }
        // The kinds of match and the game master -----------------------------------------------------------
        step {
            check("a kind shows only its maps", self.settings.map.kind == .territory && self.buttonRects["SALTLINE"] == nil && self.buttonRects["ZARICHNE"] != nil,
                  "\(self.settings.map.rawValue): \(self.buttonRects.keys.sorted())")
            click("GAME MASTER")
        }
        step {
            check("the game master can be chosen", self.settings.gameMaster && self.gameMasterNext != nil)
            shot("lobby_game_master")
            // A short match it might have made up, so the test knows what to expect.
            self.gameMasterNext = GameMaster.Plan(map: .foundry, pointsToWin: 2, bots: [[.normal, .normal], [.normal, .normal, .normal]],
                                                  royaleBots: 0, squadSize: 3, royaleSkill: 0.6)
            click("START PLAYING")
        }
        step {
            check("it starts the match it showed", self.screen == .playing && self.gameMasterPlaying?.map == .foundry && self.game.map.id == .foundry, self.game.map.id.rawValue)
            check("with its own numbers", self.game.soldiers.count == 6 && self.game.pointsToWin == 2, "\(self.game.soldiers.count) soldiers, \(self.game.pointsToWin) points")
            check("and the player's own settings stay as they were", self.settings.pointsToWin == 8 && self.settings.bots[0].count == 9)
            // The next one on another map, for the loading screen, and a charge so the pause menu comes straight up.
            self.gameMasterNext = GameMaster.Plan(map: .cloister, pointsToWin: 2, bots: [[.normal, .normal], [.normal, .normal, .normal]],
                                                  royaleBots: 0, squadSize: 3, royaleSkill: 0.6)
            self.game.scores = [2, 0]
            self.game.endRound(.bombExploded)
            self.game.highlights.removeAll()
            self.game.phaseTime = 0
            self.game.resultsTime = Game.resultsHoldTime - 0.05
        }
        step {}
        step {}
        step {
            check("when it ends the next one starts by itself, behind a loading screen", self.screen == .playing && !self.game.matchOver && self.gameMaster.games == 1
                  && self.gameMasterPlaying?.map == .cloister && self.game.map.id == .cloister && loadingShots == 2,
                  "\(self.screen) played \(self.gameMaster.games)")
            print("the game master's next match: \(self.gameMasterPlaying?.title ?? "none")")
            press(kVK_Escape)
        }
        step {
            check("the pause menu offers the next match", self.buttonRects["NEXT MATCH"] != nil)
            click("BACK TO THE LOBBY")
        }
        step {
            check("leaving stops the run", self.screen == .lobby && self.gameMasterPlaying == nil)
            click("CHARGE")
        }
        step {
            check("a kind turns the game master off", !self.settings.gameMaster && self.settings.map.kind == .charge)
            click("SALTLINE")
        }
        step { check("back on the first map", self.game.map.id == .saltline) }
        // Playing ----------------------------------------------------------------------------------------
        step { press(kVK_ANSI_Y, characters: "y") }
        step {
            check("no chat in a lobby on your own", self.chatInput == nil && self.screen == .lobby)
            click("START MATCH")
        }
        step { press(kVK_ANSI_Y, characters: "y") }
        step {
            check("chat opens in a game on your own, for the cheats", self.chatInput == "" && self.screen == .playing, self.chatInput ?? "closed")
            press(kVK_Escape)
        }
        step { check("and Esc closes it", self.chatInput == nil) }
        step {
            check("the match starts with the chosen numbers", self.game.soldiers.count == 20, "\(self.game.soldiers.count) soldiers")
            check("the player has their name", self.game.player.name == "Alex Z", self.game.player.name)
            check("difficulty reaches the bots", self.game.soldiers.first { !$0.isPlayer && $0.team == .attackers }?.skill == BotDifficulty.hard.skill)
            // A quiet range: only the player moves.
            for s in self.game.soldiers where !s.isPlayer {
                s.brain = nil
                s.pos = float3(s.team == .attackers ? -40 : 40, 0, 35)
            }
            self.game.phaseTime = 0.01
            let p = self.game.player!
            p.give(.marksman)
            p.drawT = 0
        }
        step {
            check("the round is live", self.game.phase == .live)
            press(kVK_ANSI_F, characters: "f")
        }
        step {
            check("F scopes in", self.game.player.scoped)
            shot("scoped")
            press(kVK_ANSI_F, characters: "f")
        }
        step { check("F scopes out", !self.game.player.scoped) }
        step {
            guard let e = NSEvent.mouseEvent(with: .rightMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: self.window?.windowNumber ?? 0,
                                             context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return }
            inject { self.rightMouseDown(with: e) }
        }
        step {
            check("right click no longer scopes", !self.game.player.scoped)
            self.held.remove(InputCode.mouse(1))
            press(kVK_ANSI_G, characters: "g")
        }
        step {
            // Only the player's own: the bots stood aside may have dropped theirs.
            let mine = self.game.worldWeapons.filter { $0.droppedBy == self.game.player.id }
            check("G drops the gun", !self.game.player.hasPrimary && mine.count == 1 && self.game.player.slot == 1,
                  "primary \(self.game.player.hasPrimary), \(mine.count) of \(self.game.worldWeapons.count) on the ground the player's, slot \(self.game.player.slot), bots alive \(self.game.soldiers.filter { !$0.isPlayer && $0.alive }.count)")
            shot("dropped")
        }
        step {
            // Standing over it, for the on-screen prompt and the pick-up key.
            let p = self.game.player!
            if let w = self.game.worldWeapons.first(where: { $0.droppedBy == p.id }) { p.pos = w.pos + float3(0, 0, 0.8) }
        }
        // A gun you just threw down can't be grabbed for a moment, so let that pass.
        for _ in 0..<25 { step {} }
        step {
            shot("pickup_prompt")
            press(kVK_ANSI_E, characters: "e")
        }
        step {
            check("a quick tap of E picks it back up", self.game.player.primary == .marksman && !self.game.worldWeapons.contains { $0.droppedBy == self.game.player.id })
        }
        // The controller --------------------------------------------------------------------------------
        var startPos = float3.zero, startYaw: Float = 0, startMag = 0
        step {
            // A match is played with what was picked in the lobby: this one goes over to the controller.
            self.controller.simulated = PadState()
            self.pickInput(.controller)
            self.enterPlay()
            let p = self.game.player!
            p.give(.rifle)
            p.drawT = 0
            p.pos = float3(0, 0, 28)
            p.yaw = 0
            p.pitch = 0
            startPos = p.pos
            self.controller.simulated = PadState(pressed: [], move: float2(0, 1), look: float2(0.7, 0))
        }
        for _ in 0..<12 { step {} }
        step {
            let p = self.game.player!
            check("the game notices the controller", self.usingController)
            check("the left stick walks", length(p.pos - startPos) > 0.2, String(format: "%.2f m", length(p.pos - startPos)))
            check("the right stick turns", abs(wrapAngle(p.yaw)) > 0.01, "\(p.yaw)")
            check("prompts name controller buttons", self.hud.inputName(.reload) == "X")
            self.controller.simulated = PadState()
            startMag = p.mag[p.slot]
            startYaw = p.yaw
            _ = startYaw
            padDown(.rightTrigger)
        }
        for _ in 0..<10 { step {} }
        step {
            padUp(.rightTrigger)
            check("the right trigger fires", self.game.player.mag[self.game.player.slot] < startMag, "\(startMag) -> \(self.game.player.mag[self.game.player.slot])")
            padDown(.y)
        }
        step { padUp(.y) }
        // Apart, so the second is another swap rather than a double tap (the knife).
        for _ in 0..<Int(ControllerHolds.doubleTap * 60) + 6 { step {} }
        step {
            check("Y swaps weapon", self.game.player.slot == 1)
            padDown(.y)
        }
        step { padUp(.y) }
        step {
            self.game.player.give(.marksman)
            self.game.player.drawT = 0
            padDown(.leftTrigger)
        }
        step { padUp(.leftTrigger) }
        step {
            check("the left trigger scopes", self.game.player.scoped)
            padDown(.leftTrigger)
        }
        step { padUp(.leftTrigger) }
        step {
            // Aim assist through the real path: the same stick turns less with an enemy under the crosshair.
            let p = self.game.player!
            p.pos = float3(0, 0, 28)
            let enemy = self.game.soldiers.first { self.game.isEnemy(p, $0) }!
            enemy.pos = float3(0, 0, 16)
            let to = enemy.chest - p.eye
            p.yaw = atan2(-to.x, -to.z)
            p.pitch = asin(to.y / length(to))
            startYaw = p.yaw
            self.controls.aimAssistLevel = 0
            self.controller.simulated = PadState(pressed: [], move: .zero, look: float2(0.3, 0))
        }
        var withoutAssist: Float = 0
        for _ in 0..<6 { step {} }
        step {
            let p = self.game.player!
            withoutAssist = abs(wrapAngle(p.yaw - startYaw))
            let enemy = self.game.soldiers.first { self.game.isEnemy(p, $0) }!
            let to = enemy.chest - p.eye
            p.yaw = atan2(-to.x, -to.z)
            startYaw = p.yaw
            self.controls.aimAssistLevel = 2
        }
        for _ in 0..<6 { step {} }
        step {
            let p = self.game.player!
            let withAssist = abs(wrapAngle(p.yaw - startYaw))
            check("aim assist holds the view on an enemy", withAssist < withoutAssist * 0.8, "\(withAssist) vs \(withoutAssist) radians")
            self.controller.simulated = PadState()
            self.mouseDelta = .zero
        }
        // The mouse does nothing in a controller match.
        step {
            startYaw = self.game.player.yaw
            guard let cg = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: .zero, mouseButton: .left) else { return }
            cg.setDoubleValueField(.mouseEventDeltaX, value: 20)
            guard let e = NSEvent(cgEvent: cg) else { return }
            inject { self.mouseMoved(with: e) }
        }
        step {
            check("the mouse doesn't take over a controller match", self.usingController && self.hud.inputName(.reload) == "X"
                  && abs(wrapAngle(self.game.player.yaw - startYaw)) < 1e-5)
            padDown(.menu)
        }
        // Menus on the controller ---------------------------------------------------------------------------
        step { padUp(.menu) }
        step {
            check("the Menu button pauses", self.screen == .paused)
            shot("pause_pad")
            padDown(.a)
        }
        step { padUp(.a) }
        step {
            check("A presses the focused button (Resume)", self.screen == .playing)
            padDown(.menu)
        }
        step { padUp(.menu) }
        step { padDown(.dpadDown) }
        step { padUp(.dpadDown) }
        step {
            check("the d-pad moves through a menu", self.focus == 1, "focus \(self.focus)")
            padDown(.b)
        }
        step { padUp(.b) }
        step {
            check("B backs out", self.screen == .playing)
            self.controller.simulated = nil
            // Back to the keyboard and mouse for the rest.
            self.pickInput(.keyboardMouse)
            self.enterPlay()
            // Spectating, through the real keys --------------------------------------------------------
            self.game.player.alive = false
            self.presenter.spectateMode = .firstPerson
            self.presenter.endFall()
            press(kVK_ANSI_V)
        }
        step {
            check("V changes the spectate view", self.presenter.spectateMode == .thirdPerson)
            press(kVK_ANSI_V)
        }
        var flyStart = float3.zero
        step {
            check("V again gives the free camera", self.presenter.spectateMode == .free)
            flyStart = self.renderFrameData.eye
            key(kVK_ANSI_W, down: true)
        }
        for _ in 0..<6 { step {} }
        step {
            check("W flies the free camera", length(self.renderFrameData.eye - flyStart) > 0.3, "\(length(self.renderFrameData.eye - flyStart)) m")
            key(kVK_ANSI_W, down: false)
            shot("spectate_free")
            press(kVK_ANSI_V)
        }
        step {
            check("V comes back round to first person", self.presenter.spectateMode == .firstPerson)
            press(kVK_ANSI_F)
        }
        var watched: Soldier?
        step {
            watched = self.presenter.spectateStatus.subject
            check("F picks someone to watch", watched != nil)
            shot("spectate_first")
            press(kVK_ANSI_F)
        }
        step {
            check("F again moves to someone else", self.presenter.spectateStatus.subject !== watched)
            watched = self.presenter.spectateStatus.subject
            leftClick()
        }
        step {
            check("a left click moves to someone else in first person", self.presenter.spectateStatus.subject !== watched,
                  "\(watched?.name ?? "nobody") -> \(self.presenter.spectateStatus.subject?.name ?? "nobody")")
            self.presenter.spectateMode = .thirdPerson
        }
        step {
            watched = self.presenter.spectateStatus.subject
            leftClick()
        }
        step {
            check("a left click moves to someone else in third person", self.presenter.spectateStatus.subject !== watched,
                  "\(watched?.name ?? "nobody") -> \(self.presenter.spectateStatus.subject?.name ?? "nobody")")
            self.presenter.spectateMode = .firstPerson
            // Leaving the window: only someone in play has the match wait for them.
            self.stepAway()
            let before = self.game.time
            self.simulate(dt: 1 / 60)
            check("leaving while spectating doesn't pause", self.screen == .playing && self.watchingFromAway && self.game.time > before)
            self.comeBack()
            check("and coming back goes on watching", self.screen == .playing && !self.watchingFromAway && self.captured)
            self.stepAway()
            self.game.player.alive = true
            self.simulate(dt: 1 / 60)
            check("back in play while away, it pauses", self.screen == .paused && !self.watchingFromAway)
            self.resume()
            self.stepAway()
            check("leaving in play pauses", self.screen == .paused)
            self.resume()
            // The cards between rounds, in the real window ---------------------------------------------------
            let p = self.game.player!
            p.alive = true
            p.health = 100
            p.roundKills = 3
            p.roundDamage = 250
            p.roundHeadshots = 2
            self.game.phase = .live
            self.game.endRound(.timeUp)
            self.game.phaseTime = Game.highlightTime - 3
        }
        var ammoBehindCards = 0
        step {
            check("the cards come up after the round", self.game.highlightAge != nil && !self.game.highlights.isEmpty, "\(self.game.highlights.count) cards")
            ammoBehindCards = self.game.player.mag[self.game.player.slot]
            mouseFire(down: true)
        }
        for _ in 0..<4 { step {} }
        step {
            check("firing does nothing behind the cards", self.game.player.mag[self.game.player.slot] == ammoBehindCards)
            mouseFire(down: false)
            shot("highlights")
            self.game.phaseTime = 0.02
        }
        for _ in 0..<3 { step {} }
        step {
            check("the next round's buy time follows the cards", self.game.phase == .freeze && self.game.highlightAge == nil)
            self.leaveTest()
        }

        var index = 0
        var frameMark = drawCount
        Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] timer in
            guard let self = self else { return }
            guard index < steps.count else {
                timer.invalidate()
                print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
                exit(failures == 0 ? 0 : 1)
            }
            // Input is read and menus are drawn inside a frame, so each step waits for a few to pass, and for any
            // loading screen to go.
            guard self.drawCount - frameMark >= 2 else { return }
            if let l = self.loading {
                if loadingShot != l.plan && l.age > 0.6 {
                    loadingShot = l.plan
                    loadingShots += 1
                    shot("game_master_loading_\(loadingShots)")
                }
                return
            }
            steps[index]()
            index += 1
            frameMark = self.drawCount
        }
    }

    private func leaveTest() {
        screen = .menu
        setCapture(false)
    }

    // MARK: multiplayer menus

    private func openMultiplayerMenu() {
        netMessage = ""
        browser = NetBrowser()
        browser?.start()
        screen = .multiplayer
    }

    private func leaveMultiplayerMenu() {
        browser?.stop()
        browser = nil
        screen = .menu
    }

    private func typeAddress(_ e: NSEvent) {
        let code = Int(e.keyCode)
        if code == kVK_Delete {
            if !typedAddress.isEmpty { typedAddress.removeLast() }
        } else if code == kVK_Return {
            joinTyped()
        } else if let c = e.characters, c.count == 1, c.allSatisfy({ $0.isASCII && ($0.isNumber || $0.isLetter || $0 == "." || $0 == ":" || $0 == "-") }), typedAddress.count < 48 {
            typedAddress += c
        }
    }

    /// Asks a public service what address this Mac's connection shows the world. Only when the host presses the
    /// button: nothing is sent but the request itself.
    private func findInternetAddress() {
        guard let url = URL(string: "https://api.ipify.org") else { return }
        internetAddressNote = "Asking..."
        var request = URLRequest(url: url, timeoutInterval: 6)
        request.setValue("Slipstream", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request) { [weak self] data, _, _ in
            let text = data.flatMap { String(data: $0, encoding: .utf8) }?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let ok = !text.isEmpty && text.count < 46 && text.allSatisfy { $0.isHexDigit || $0 == "." || $0 == ":" }
            DispatchQueue.main.async {
                self?.internetAddress = ok ? text : ""
                self?.internetAddressNote = ok ? "" : "Couldn't find it: search the web for \"what is my IP\" instead"
            }
        }.resume()
    }

    /// Someone opened an invitation. From the menus it joins at once; in the middle of a game it waits to be asked.
    func openInvite(_ address: String) {
        typedAddress = address
        // Opening an invitation means they want to go: whatever they are playing gives way to it. Only a game of their
        // own with friends in it waits to be left first, so nobody is dropped by surprise.
        if let h = netHost, h.playerCount > 1 {
            lobbyNotice = "Invitation to \(address): your friends are in your game. Leave it, then JOIN from the multiplayer menu"
            return
        }
        if netHost != nil || netClient != nil || !(screen == .menu || screen == .multiplayer) || loading != nil {
            leaveOnlineGame(message: "")
        }
        joinTyped()
    }

    /// Where a friend gets the game. Empty until there is a shared download of Slipstream (Strike's link was here, which
    /// sent friends to the wrong game); set one without a rebuild with
    /// `defaults write com.spencerlinz.Slipstream downloadLink <url>`.
    static let downloadLink = ""

    /// What an invitation says: how to join for someone who has the game, what to do if theirs is out of date, and
    /// how to get it for someone who hasn't. Short enough to read in a message, in the order it is needed.
    static func inviteText(link: String) -> String {
        """
        Come play Water with me.

        Already have Water (it used to be called Slipstream)? Open the invitation attached to this message. It starts the game and puts you in my match.
        - If it says my game is newer than yours, press UPDATE FROM HOST. It fetches what has changed from me, restarts and rejoins. It takes a minute and you don't download anything yourself.
        - If it can't reach my game at all, your copy is from before that worked: get it again from the link below, once.

        New to it?
        1. \(link.isEmpty ? "Ask me for the game: I'll send it to you." : "Download it here: \(link)")
        2. Unzip it if your Mac hasn't already, and drag Water into your Applications folder. It has to be in Applications, or it can't update itself later.
        3. Open it. The first time, your Mac will refuse: go to System Settings > Privacy & Security, scroll down and click Open Anyway.
        4. Then open the invitation attached to this message.
        """
    }

    /// Opens a message with an invitation attached: a small file that opens Water on the friend's Mac and joins
    /// this game. It carries the internet address if the host has looked it up, and the local one otherwise.
    private func inviteByMessage() {
        let port = mappedPort ?? netHost?.server.boundPort ?? NetConfig.defaultPort
        guard let host = internetAddress.isEmpty ? lanAddresses.first : internetAddress else {
            internetAddressNote = "No address to invite anyone to"
            return
        }
        let address = host.contains(":") ? host : host + (port == NetConfig.defaultPort ? "" : ":\(port)")
        let safeName = playerName.filter { $0.isLetter || $0.isNumber || $0 == " " }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("Join \(safeName.isEmpty ? "my" : safeName + "'s") Water game.slipinvite")
        try? "slipstream://join/\(address)\n".write(to: file, atomically: true, encoding: .utf8)
        // The download link can be changed without a rebuild: `defaults write com.spencerlinz.Slipstream downloadLink <url>`.
        let text = GameView.inviteText(link: UserDefaults.standard.string(forKey: "downloadLink") ?? GameView.downloadLink)
        if let service = NSSharingService(named: .composeMessage), service.canPerform(withItems: [text, file]) {
            if window?.styleMask.contains(.fullScreen) == true { window?.toggleFullScreen(nil) }
            service.perform(withItems: [text, file])
        } else {
            NSWorkspace.shared.activateFileViewerSelecting([file])
        }
    }

    /// Multiplayer's JOIN WATER SERVER: on the same network as it, the server as Bonjour finds it; anywhere else, at its
    /// address on the internet (remembered, so a game that updates from it comes back to it).
    private func joinWaterServer() {
        if let near = browser?.games.first(where: { $0.name == NetConfig.serverName }) {
            join(NetClient(endpoint: near.endpoint))
            return
        }
        guard let c = NetClient(host: NetConfig.serverAddress, port: NetConfig.defaultPort) else { return }
        join(c)
        joinedAddress = NetConfig.serverAddress
    }

    private func joinTyped() {
        let parts = typedAddress.split(separator: ":")
        guard let host = parts.first.map(String.init), !host.isEmpty else { return }
        let port = parts.count > 1 ? UInt16(parts[1]) ?? NetConfig.defaultPort : NetConfig.defaultPort
        guard let c = NetClient(host: host, port: port) else { return }
        join(c)
        joinedAddress = typedAddress
    }

    private func join(_ connection: NetClient) {
        browser?.stop()
        browser = nil
        netMessage = ""
        let c = NetGameClient(client: connection, game: game, name: playerName, characterId: character.id)
        c.squad = royaleSquad
        c.input = UInt8(chosenInput.rawValue)
        c.level = career.rank
        c.skins = career.equipped
        updateDeclined = false
        updateTrouble = ""
        joinedAddress = nil
        c.onMapChange = { [weak self] id in self?.loadMap(id) }
        c.onWeatherChange = { [weak self] w in self?.applyWeather(w) }
        c.onVoice = { [weak self] p in self?.hearVoice(p) }
        aimAssist.reset()
        c.start()
        netClient = c
        lobbyNotice = ""
        game.chatLines.removeAll()
        screen = .lobby
        startNetworkClock()
    }

    private func hostGame() {
        browser?.stop()
        browser = nil
        netMessage = ""
        let h = NetHost(game: game, hostName: playerName, hostCharacter: character.id)
        h.hostSquad = royaleSquad
        h.hostInput = UInt8(chosenInput.rawValue)
        h.hostLevel = career.rank
        // `--no-advertise` keeps automated runs off Bonjour.
        h.start(port: testPort ?? NetConfig.defaultPort, advertise: !CommandLine.arguments.contains("--no-advertise"))
        h.onVoice = { [weak self] p in self?.hearVoice(p) }
        netHost = h
        game.settings = settings
        lastResult = ("", nil)
        lobbyNotice = ""
        game.chatLines.removeAll()
        lanAddresses = localIPv4Addresses()
        screen = .lobby
        startNetworkClock()
        openRouterPort()
    }

    /// Asks the router to pass the game's port on to this Mac, so friends elsewhere can join without any setting up.
    /// Not in automated runs, which never open anything to the internet.
    private func openRouterPort() {
        guard let h = netHost, !selfTesting, !CommandLine.arguments.contains("--no-advertise") else { return }
        mappedPort = nil
        portMapper.onChange = { [weak self] in
            guard let self, let ext = self.portMapper.external else {
                self?.mappedPort = nil
                return
            }
            self.internetAddress = ext.address
            self.mappedPort = ext.port
            self.internetAddressNote = ""
        }
        mapWhenOpen(h, tries: 50)
    }

    /// The port is known only once it is open, a moment after the host starts. Asked before then, the router would be
    /// asked for port 0, which only tells the address and lets nobody in.
    private func mapWhenOpen(_ h: NetHost, tries: Int) {
        guard netHost === h else { return }
        let port = h.server.boundPort
        if port != 0 {
            portMapper.start(port: port)
            return
        }
        guard tries > 0 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in self?.mapWhenOpen(h, tries: tries - 1) }
    }

    /// Opens what is being played to friends: the lobby becomes this Mac's game, or a match already going on carries on
    /// as it is with them coming in in place of bots.
    private func openToFriends() {
        guard netHost == nil, netClient == nil else { return }
        if !inMatch {
            hostGame()
            return
        }
        let h = NetHost(game: game, hostName: playerName, hostCharacter: character.id)
        h.hostSquad = royaleSquad
        h.hostInput = UInt8(chosenInput.rawValue)
        h.hostLevel = career.rank
        h.start(port: testPort ?? NetConfig.defaultPort, advertise: !CommandLine.arguments.contains("--no-advertise"))
        h.onVoice = { [weak self] p in self?.hearVoice(p) }
        netHost = h
        h.gameMaster = gameMasterMatch
        h.adoptMatch()
        lastResult = ("", nil)
        lanAddresses = localIPv4Addresses()
        startNetworkClock()
        openRouterPort()
    }

    /// A match too big to send to anyone: a royale with more in it than a hosted one can hold.
    private var tooBigToShare: Bool { game.soldiers.count > MatchSettings.royaleOnlineMax }

    /// Where friends join: the address and the button that sends them an invitation. In the lobby and the pause menu.
    private func drawInvitePanel(_ ui: UIBatch, x: Float, y: Float, w: Float) {
        let gold = float4(1, 0.82, 0.35, 1), label = float4(1, 1, 1, 0.55)
        let port = netHost?.server.boundPort ?? 0
        let shown = port == NetConfig.defaultPort ? "" : ":\(port)"
        let addr = lanAddresses.prefix(2).map { $0 + shown }.joined(separator: "  or  ")
        if button(ui, "INVITE BY MESSAGE", x: x + w - 190, y: y - 4, w: 186, h: 24, size: 13) { inviteByMessage() }
        // Left of the button.
        let near = "On your network, friends can find this game in their list, or type \(addr.isEmpty ? "(no network found)" : addr)"
        ui.text(near, x, y, size: ui.fit(near, size: 14, width: w - 200), color: gold)
        if let mapped = mappedPort, !internetAddress.isEmpty {
            ui.text("Anywhere else they type \(internetAddress)\(mapped == NetConfig.defaultPort ? "" : ":\(mapped)"): your router has opened the way in", x, y + 24, size: 14, color: gold)
        } else if internetAddress.isEmpty {
            if button(ui, "SHOW MY INTERNET ADDRESS", x: x, y: y + 20, w: 230, h: 24, size: 13) { findInternetAddress() }
            ui.text(internetAddressNote.isEmpty ? "for a friend somewhere else" : internetAddressNote, x + 240, y + 24, size: 13, color: label)
        } else {
            ui.text("Over the internet they type \(internetAddress)\(shown), once your router forwards UDP port \(port) to this Mac", x, y + 24, size: 14, color: gold)
        }
    }

    private func startOnlineMatch() {
        gameMasterMatch = false
        startOnlineMatch(with: settings, skill: 0.6)
    }

    private func startOnlineMatch(with s: MatchSettings, skill: Float) {
        guard let h = netHost else { return }
        game.settings = s
        rollWeather(s)
        gameMasterOutTime = 0
        aimAssist.reset()
        h.hostName = playerName
        h.gameMaster = gameMasterMatch
        // Big Austin is Mech Royale (`HexRoyale.swift`).
        game.royaleHexes = game.map.id == .austin
        h.beginMatch(skill: skill)
        presenter.showMenuCamera = false
        screen = .playing
        setCapture(true)
        enterPlay()
    }

    // MARK: the game master

    /// A plan's match settings over the player's own (which it never saves over).
    private func apply(_ plan: GameMaster.Plan, to base: MatchSettings) -> MatchSettings {
        var s = base
        s.map = plan.map
        s.randomMap = false
        s.pointsToWin = plan.pointsToWin
        s.bots = plan.bots
        s.royaleBots = plan.royaleBots
        s.royaleSquadSize = plan.squadSize
        s.underdogBonus = false
        return s
    }

    /// Starts a match the game master made up, behind the loading screen: another map is built off the main thread
    /// while it is up, and the match starts once it is ready (`stepLoading`).
    private func playGameMaster(_ plan: GameMaster.Plan, last: String? = nil) {
        gameMaster.begin(plan)
        gameMasterPlaying = plan
        gameMasterNext = nil
        lastResult = ("", nil)
        hud.showBuy = false
        hud.showScoreboard = false
        let needsMap = game.map.id != plan.map
        loading = Loading(plan: plan, needsMap: needsMap, last: last, art: Backdrops.nextLoading())
        guard needsMap else { return }
        let id = plan.map
        DispatchQueue.global(qos: .userInitiated).async {
            let map = GameMap(id: id)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.loading?.plan == plan, self.loading?.map == nil else { return }
                self.loading?.map = map
            }
        }
    }

    /// The loading screen's clock: once the map is built and the screen has been up a moment, the map goes in and the
    /// match starts.
    private func stepLoading(dt: Float) {
        guard var l = loading else { return }
        l.age += dt
        loading = l
        guard l.age >= GameView.loadingShortest, !l.needsMap || l.map != nil else { return }
        loading = nil
        if let map = l.map { install(map) }
        beginPlaying()
    }

    /// How the match just played went, in a line for the loading screen.
    private func gameMasterResult(_ plan: GameMaster.Plan) -> String? {
        guard let p = game.player else { return nil }
        if plan.kind.isRoyale, let r = game.royale {
            let place: Int = p.kit.placement > 0 ? p.kit.placement : r.winnerSquad == p.squad ? 1 : Swift.max(r.squadsLeft, 1)
            if place == 1 { return r.solo ? "LAST MATCH: YOU WON IT" : "LAST MATCH: YOUR SQUAD WON IT" }
            return "LAST MATCH: #\(place) OF \(r.squadCount)"
        }
        guard game.matchOver else { return nil }
        let mine = game.scores[p.team.rawValue], theirs = game.scores[p.team.other.rawValue]
        return "LAST MATCH: \(mine > theirs ? "WON" : "LOST") \(mine) - \(theirs)"
    }

    /// The loading screen between the game master's matches: what is next, how the last went, and a bar that keeps
    /// moving while the map is built.
    private func drawLoading(_ ui: UIBatch, _ l: Loading) {
        let W = ui.size.x, H = ui.size.y
        let c = kindColor(l.plan.kind)
        ui.rect(0, 0, W, H, float4(0.035, 0.04, 0.05, 1))
        ui.rect(0, 0, W, H, float4(c.x * 0.06, c.y * 0.06, c.z * 0.06, 1))
        drawLoadingArt(ui, l.art)
        let x = W * 0.5
        ui.text("MATCH \(gameMaster.games + 1)", x, H * 0.27, size: 18, color: float4(1, 1, 1, 0.55), align: .center)
        ui.text(l.plan.title, x, H * 0.31, size: 58, color: c, align: .center)
        ui.text(l.plan.detail(playerTeam: character.team), x, H * 0.31 + 76, size: 22, color: float4(1, 1, 1, 0.85), align: .center)
        ui.text(l.plan.map.shortBlurb, x, H * 0.31 + 112, size: 18, color: float4(1, 1, 1, 0.55), align: .center)
        if let last = l.last {
            ui.text(last, x, H * 0.31 + 170, size: 18, color: float4(1, 0.82, 0.35, 0.9), align: .center)
        }
        // A bar that sweeps while the map is built, and fills once it is ready.
        let bw: Float = Swift.min(520, W - 80), bx = x - bw * 0.5, by = H * 0.78
        ui.rect(bx, by, bw, 6, float4(1, 1, 1, 0.12))
        if !l.needsMap || l.map != nil {
            let fill = saturate(l.age / GameView.loadingShortest)
            ui.rect(bx, by, bw * Swift.max(fill, 0.25), 6, c)
        } else {
            let seg = bw * 0.25
            let t = (l.age * 0.6).truncatingRemainder(dividingBy: 1)
            let s0 = bx + (bw + seg) * t - seg
            let a = Swift.max(s0, bx), b = Swift.min(s0 + seg, bx + bw)
            if b > a { ui.rect(a, by, b - a, 6, c) }
        }
        let dots = String(repeating: ".", count: Int(l.age * 2.5) % 4)
        ui.text("LOADING \(l.plan.map.title.uppercased())" + dots, bx, by - 30, size: 16, color: float4(1, 1, 1, 0.7))
        if gameMaster.games > 0 {
            ui.text("THIS RUN: \(gameMaster.games) PLAYED, \(gameMaster.wins) WON", x, by + 26, size: 15, color: float4(1, 1, 1, 0.5), align: .center)
        }
    }

    /// A loading screen's picture (`Backdrops`): over the whole screen, darkened in the middle where the match is written
    /// and along the bottom, where its title and caption from the backstory go (`Backdrops.showCaptions`).
    private func drawLoadingArt(_ ui: UIBatch, _ art: Backdrops.Picture?) {
        guard let art, let tex = Backdrops.texture(art.file, device: renderer.device) else { return }
        let W = ui.size.x, H = ui.size.y
        ui.cover(tex)
        ui.rect(0, 0, W, H, float4(0, 0, 0, 0.3))
        ui.gradient(0, H * 0.14, W, H * 0.2, top: float4(0, 0, 0, 0), bottom: float4(0, 0, 0, 0.45))
        ui.rect(0, H * 0.34, W, H * 0.24, float4(0, 0, 0, 0.45))
        ui.gradient(0, H * 0.58, W, H * 0.12, top: float4(0, 0, 0, 0.45), bottom: float4(0, 0, 0, 0.2))
        ui.gradient(0, H * 0.7, W, H * 0.3, top: float4(0, 0, 0, 0.2), bottom: float4(0, 0, 0, 0.8))
        guard Backdrops.showCaptions else { return }
        ui.text(art.title.uppercased(), 40, H - 74, size: 16, color: float4(1, 0.86, 0.55, 0.95))
        ui.text(art.caption, 40, H - 50, size: 17, color: float4(1, 1, 1, 0.82))
    }

    /// Joined someone whose game master is getting the next match ready: the same screen, from what the host says.
    private func drawJoinedLoading(_ ui: UIBatch, _ l: LobbyPacket) {
        let W = ui.size.x, H = ui.size.y
        let c = float4(1, 0.82, 0.35, 1)
        ui.rect(0, 0, W, H, float4(0.035, 0.04, 0.05, 1))
        drawLoadingArt(ui, joinedArt)
        let x = W * 0.5
        ui.text("\(l.hostName.uppercased())'S GAME MASTER", x, H * 0.27, size: 18, color: float4(1, 1, 1, 0.55), align: .center)
        ui.text(l.nextTitle, x, H * 0.31, size: 58, color: c, align: .center)
        ui.text(l.nextDetail, x, H * 0.31 + 76, size: 22, color: float4(1, 1, 1, 0.85), align: .center)
        let bw: Float = Swift.min(520, W - 80), bx = x - bw * 0.5, by = H * 0.78
        let t = Float(CACurrentMediaTime())
        ui.rect(bx, by, bw, 6, float4(1, 1, 1, 0.12))
        let seg = bw * 0.25, s0 = bx + (bw + seg) * (t * 0.6).truncatingRemainder(dividingBy: 1) - seg
        let a = Swift.max(s0, bx), b = Swift.min(s0 + seg, bx + bw)
        if b > a { ui.rect(a, by, b - a, 6, c) }
        ui.text("LOADING" + String(repeating: ".", count: Int(t * 2.5) % 4), bx, by - 30, size: 16, color: float4(1, 1, 1, 0.7))
    }

    /// How the game master's match went, for the next one: won or lost, or for a royale the place.
    private func recordGameMaster(_ plan: GameMaster.Plan) {
        guard let p = game.player else { return }
        if plan.kind.isRoyale, let r = game.royale {
            let place: Int = p.kit.placement > 0 ? p.kit.placement : r.winnerSquad == p.squad ? 1 : Swift.max(r.squadsLeft, 1)
            let share = Float(place - 1) / Float(Swift.max(r.squadCount - 1, 1))
            gameMaster.record(plan, won: place == 1, place: share)
        } else if game.matchOver {
            let mine = game.scores[p.team.rawValue], theirs = game.scores[p.team.other.rawValue]
            gameMaster.record(plan, won: mine > theirs)
        }
    }

    private func stopGameMaster() {
        gameMasterPlaying = nil
        gameMasterOutTime = 0
        gameMasterMatch = false
        loading = nil
        netHost?.loadingNext = nil
    }

    /// The player's squad is out of a royale the game master picked, and the match goes on without them.
    private var gameMasterOut: Bool {
        guard gameMasterPlaying != nil, netClient == nil, game.isRoyale, !game.matchOver, let p = game.player else { return false }
        // Everyone playing is out: the host and anyone who joined. Until then the host watches.
        return game.soldiers.filter { $0 === p || $0.remoteControlled }.allSatisfy { $0.kit.placement > 0 }
    }

    // MARK: the lobby

    /// Playing alone goes through the same lobby as playing with others, with one person in it.
    private func openSoloLobby() {
        game.settings = settings
        lobbyNotice = ""
        screen = .lobby
    }

    private func leaveLobby() {
        lastResult = ("", nil)
        if isOnline {
            leaveOnlineGame(message: "")
        } else {
            screen = .menu
        }
    }

    /// The team is open to this player, as far as they can tell. Only a person's own team can't fill up on them.
    private func teamOpen(_ team: Team) -> Bool {
        if team == character.team { return true }
        if let h = netHost { return h.canChoose(team) }
        if let c = netClient { return c.canChoose(team) }
        return true
    }

    /// Everyone in the lobby.
    private var lobbyPlayers: [LobbyPacket.Player] {
        lobbyPreview ?? netHost?.lobbyPlayers ?? netClient?.lobby.players
            ?? [LobbyPacket.Player(name: playerName, characterId: character.id, isHost: true, level: career.rank, input: UInt8(chosenInput.rawValue))]
    }

    /// Everyone's teams are within the allowance.
    private var teamsFit: Bool {
        guard netHost != nil else { return true }
        return settings.teamsFit(people: LobbyPacket.people(lobbyPlayers))
    }

    private func startFromLobby() {
        guard teamsFit else { return }
        guard inputReady else {
            lobbyNotice = "Connect your controller, or choose the keyboard and mouse."
            return
        }
        // The game master, alone or for everyone here when hosting.
        if settings.gameMaster && netClient == nil {
            let plan = gameMasterNext ?? gameMaster.next(playerTeam: character.team)
            netHost?.loadingNext = (plan.title, plan.detail(playerTeam: character.team))
            playGameMaster(plan)
            return
        }
        // Random never repeats the map on show, so it's always a change: another map of the same kind.
        if settings.randomMap, let id = settings.map.kind.maps.filter({ $0 != game.map.id }).randomElement() { loadMap(id) }
        if netHost != nil {
            startOnlineMatch()
        } else {
            beginPlaying()
        }
    }

    /// The match is over or called off: the host sends everyone back and goes back too. Under the game master, the
    /// next match starts instead.
    private func returnToLobby() {
        if let plan = gameMasterPlaying, netClient == nil {
            let last = gameMasterResult(plan)
            recordGameMaster(plan)
            let next = gameMasterNext ?? gameMaster.next(playerTeam: character.team)
            if let h = netHost {
                // Everyone who joined goes to the same loading screen, and into the next match with the host.
                h.loadingNext = (next.title, next.detail(playerTeam: character.team))
                h.endMatch(result: last ?? "")
            }
            playGameMaster(next, last: last)
            return
        }
        lastResult = ("", nil)
        if game.matchOver {
            let winner: Team = game.scores[0] > game.scores[1] ? .attackers : .defenders
            lastResult = ("\(winner.name) WON \(game.scores[0]) - \(game.scores[1])", winner)
        }
        netHost?.endMatch(result: lastResult.text, winner: lastResult.winner)
        enterLobbyScreen()
    }

    private func enterLobbyScreen() {
        hud.showBuy = false
        hud.showScoreboard = false
        setCapture(false)
        presenter.showMenuCamera = true
        game.settings.bots = settings.bots
        game.setupTeams(player: character, name: playerName)
        idleMatch()
        screen = .lobby
    }

    private func pickMap(_ pick: MapPick) {
        switch pick {
        case .random:
            settings.randomMap = true
            saveSettings()
        case .map(let id):
            settings.randomMap = false
            settings.map = id
            saveSettings()
            loadMap(id)
            if netHost == nil {
                game.setupTeams(player: character, name: playerName)
                idleMatch()
            }
        }
    }

    private func leaveOnlineGame(message: String) {
        netHost?.stop()
        netHost = nil
        portMapper.stop()
        mappedPort = nil
        stopGameMaster()
        netClient?.stop()
        netClient = nil
        voice.stop()
        networkClock?.invalidate()
        networkClock = nil
        game.role = .offline
        game.onNetEvent = nil
        game.chatLines.removeAll()
        chatInput = nil
        game.pendingBuy = 0
        game.settings = settings
        loadMap(settings.map)
        game.setupTeams(player: character, name: playerName)
        idleMatch()
        hud.showBuy = false
        setCapture(false)
        presenter.showMenuCamera = true
        netMessage = message
        screen = message.isEmpty ? .menu : .multiplayer
        if !message.isEmpty {
            browser = NetBrowser()
            browser?.start()
        }
    }

    private func drawMultiplayerMenu(_ ui: UIBatch) {
        let W = ui.size.x, H = ui.size.y
        ui.rect(0, 0, W, H, float4(0.02, 0.03, 0.04, 0.55))
        ui.text("MULTIPLAYER", W * 0.5, H * 0.09, size: 62, align: .center)
        let bw: Float = 460, x = W * 0.5 - bw * 0.5
        var y = H * 0.21
        if !netMessage.isEmpty {
            ui.text(netMessage, W * 0.5, y - 26, size: 18, color: float4(1, 0.55, 0.4, 1), align: .center)
        }
        // The always-on server first: where everyone plays, and where an older game is offered the update.
        if button(ui, "JOIN WATER SERVER", x: x, y: y, w: bw, h: 58, selected: true, size: 28) { joinWaterServer() }
        y += 66
        if button(ui, "HOST A GAME", x: x, y: y, w: bw, h: 46, size: 22) { hostGame() }
        y += 66
        ui.text("GAMES ON YOUR NETWORK", x, y, size: 16, color: float4(1, 1, 1, 0.7))
        y += 26
        let games = (browser?.games ?? []).filter { $0.name != NetConfig.serverName }
        if games.isEmpty {
            ui.rect(x, y, bw, 46, float4(1, 1, 1, 0.05))
            let blocked = browser?.trouble != nil
            let onlyServer = browser?.games.isEmpty == false
            ui.text(blocked ? "Can't search: allow Water in System Settings > Privacy > Local Network" : onlyServer ? "No other games" : "Looking for games...",
                    W * 0.5, y + 12, size: blocked ? 15 : 18, color: blocked ? float4(1, 0.6, 0.4, 1) : float4(1, 1, 1, 0.55), align: .center)
            y += 54
        }
        for g in games.prefix(4) {
            if button(ui, "JOIN  \(g.name)", x: x, y: y, w: bw, h: 46, size: 21) {
                join(NetClient(endpoint: g.endpoint))
            }
            y += 54
        }
        y += 20
        let typeIt = "OR TYPE THE HOST'S ADDRESS: THIS WORKS OVER THE INTERNET TOO"
        ui.text(typeIt, x, y, size: ui.fit(typeIt, size: 16, width: bw), color: float4(1, 1, 1, 0.7))
        y += 26
        ui.rect(x, y, bw - 110, 46, float4(1, 1, 1, 0.1))
        let cursor = Int(CACurrentMediaTime() * 2) % 2 == 0 ? "|" : ""
        ui.text(typedAddress.isEmpty && cursor.isEmpty ? "" : typedAddress + cursor, x + 12, y + 11, size: 21)
        if button(ui, "JOIN", x: x + bw - 100, y: y, w: 100, h: 46, size: 20) { joinTyped() }
        y += 70
        let half = (bw - 8) / 2
        // A long name is drawn smaller to stay in its half.
        let soldierLabel = "SOLDIER: \(playerName.uppercased())", nameLabel = "NAME: \(playerName.uppercased())"
        if button(ui, soldierLabel, x: x, y: y, w: half, h: 44, size: ui.fit(soldierLabel, size: 17, width: half - 20)) { openSoldiers(from: .multiplayer) }
        if button(ui, nameLabel, x: x + half + 8, y: y, w: half, h: 44, size: ui.fit(nameLabel, size: 17, width: half - 20)) { openSubmenu(.settings, from: .multiplayer) }
        y += 56
        if button(ui, "BACK", x: x, y: y, w: bw, h: 44, size: 19) { leaveMultiplayerMenu() }
    }

    /// The host is on a newer build: asks whether to take it, shows it arriving, and starts the game again with it.
    /// True while it has the screen.
    private func drawUpdate(_ ui: UIBatch, _ client: NetGameClient) -> Bool {
        let W = ui.size.x, H = ui.size.y
        let label = float4(1, 1, 1, 0.75)
        let x = W * 0.5 - 170, y = H * 0.3
        func megabytes(_ n: UInt64) -> String { String(format: "%.1f MB", Double(n) / 1_000_000) }
        switch client.update.state {
        case .none:
            return false
        case let .offered(_, needed):
            if !needed && updateDeclined { return false }
            ui.text(needed ? "UPDATE NEEDED" : "UPDATE AVAILABLE", W * 0.5, y, size: 54, align: .center)
            ui.text(needed ? "The host's game is newer than yours, and the two can't play together as they are."
                           : "The host's game is newer than yours. You can play as you are, but things may not match.", W * 0.5, y + 70, size: 19, color: label, align: .center)
            ui.text("Updating fetches what has changed from the host, checks it is signed with the maker's key (\(BuildInfo.keyFingerprint)), and starts the game again.", W * 0.5, y + 98, size: 16, color: label, align: .center)
            if button(ui, "UPDATE FROM HOST", x: x, y: y + 146, w: 340, h: 56, selected: true, size: 24) { client.update.accept() }
            if button(ui, needed ? "LEAVE" : "NOT NOW", x: x, y: y + 212, w: 340, h: 44, size: 19) {
                if needed { leaveLobby() } else { updateDeclined = true }
            }
        case let .working(what, done, of):
            ui.text("UPDATING", W * 0.5, y, size: 54, align: .center)
            ui.text(of > 0 ? "\(what): \(megabytes(done)) of \(megabytes(of))" : what, W * 0.5, y + 70, size: 19, color: label, align: .center)
            ui.rect(W * 0.5 - 260, y + 110, 520, 14, float4(1, 1, 1, 0.12))
            if of > 0 { ui.rect(W * 0.5 - 260, y + 110, 520 * Float(Double(done) / Double(of)), 14, float4(1, 0.8, 0.45, 1)) }
            if button(ui, "CANCEL", x: x, y: y + 150, w: 340, h: 44, size: 19) { leaveLobby() }
        case .ready:
            ui.text("STARTING AGAIN", W * 0.5, y, size: 54, align: .center)
            ui.text(updateTrouble.isEmpty ? "The update is in. Water is restarting." : updateTrouble, W * 0.5, y + 70, size: 19, color: label, align: .center)
            if updateTrouble.isEmpty { finishUpdate(client) } else if button(ui, "LEAVE", x: x, y: y + 120, w: 340, h: 44, size: 19) { leaveLobby() }
        case let .refused(why), let .failed(why):
            // Said only while there is no game to be in: someone who is in the lobby can carry on.
            guard client.state == .connecting || client.update.state != .refused(why) else { return false }
            ui.text("CAN'T UPDATE", W * 0.5, y, size: 54, align: .center)
            ui.text(why, W * 0.5, y + 70, size: 18, color: label, align: .center)
            if button(ui, "LEAVE", x: x, y: y + 120, w: 340, h: 44, size: 19) { leaveLobby() }
        }
        return true
    }

    /// Swaps the checked update in for this app and starts it, rejoining the host if its address is known.
    private func finishUpdate(_ client: NetGameClient) {
        guard !updateStarted else { return }
        updateStarted = true
        let app = Bundle.main.bundleURL
        do {
            try UpdateClient.install(staged: client.update.staged, over: app, keeping: UpdateStore.directory.appendingPathComponent("Previous/\(app.lastPathComponent)"))
        } catch {
            updateTrouble = "The update couldn't be put in place: \(error.localizedDescription)"
            return
        }
        UpdateClient.relaunch(app, joining: joinedAddress)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { NSApp.terminate(nil) }
    }

    private func drawLobby(_ ui: UIBatch) {
        let W = ui.size.x, H = ui.size.y
        ui.rect(0, 0, W, H, float4(0.02, 0.03, 0.04, 0.72))
        let client = netClient
        let label = float4(1, 1, 1, 0.7)
        let faint = float4(1, 1, 1, 0.5)
        let gold = float4(1, 0.8, 0.45, 1)
        if let client, drawUpdate(ui, client) { return }
        if client?.state == .connecting {
            ui.text("CONNECTING...", W * 0.5, H * 0.3, size: 54, align: .center)
            ui.text("Waiting for an answer from the host", W * 0.5, H * 0.3 + 66, size: 19, color: label, align: .center)
            if button(ui, "LEAVE", x: W * 0.5 - 150, y: H * 0.3 + 120, w: 300, h: 44, size: 19) { leaveLobby() }
            return
        }
        // The host decides everything here, as does someone playing alone. Anyone else can only suggest.
        let decides = client == nil
        let l = client?.lobby
        let players = lobbyPlayers
        let you = client == nil ? 0 : Int(l?.yourIndex ?? 0)
        let bots = decides ? settings.bots.map(\.count) : [Int(l?.botsAttackers ?? 0), Int(l?.botsDefenders ?? 0)]
        let people = LobbyPacket.people(players)
        // The game master plays alone: online, the host picks each match.
        let mastering = decides ? settings.gameMaster : l?.gameMaster == true
        let kind: GameKind = decides ? settings.map.kind : game.map.id.kind

        let title = !isOnline ? "NEW GAME" : decides ? "YOUR GAME" : "\(l?.hostName ?? "")'S GAME"
        ui.text(title.uppercased(), W * 0.5, 14, size: 42, align: .center)
        if netHost?.updates.isSending(now: CACurrentMediaTime()) == true {
            // Top right, clear of the last game's result and the tiles.
            ui.text("Sending this build to someone who is joining with an older one", W - 24, 22, size: 15, color: gold, align: .right)
        }
        let result = decides ? lastResult.text : l?.lastResult ?? ""
        if !result.isEmpty {
            let winner = decides ? lastResult.winner : l.flatMap { Team(rawValue: Int($0.lastWinner)) }
            ui.text("LAST GAME: \(result)", W * 0.5, 62, size: 18, color: winner?.color ?? float4(1, 1, 1, 1), align: .center)
        }

        let contentW = Swift.min(W - 48, 1280), left = (W - contentW) * 0.5

        // The kinds of match, side by side, and the game master that picks them for you.
        let tileTop: Float = 96, tileH: Float = 92, gap: Float = 12
        let tileCount = Float(GameKind.allCases.count + 1)
        let tileW: Float = (contentW - gap * (tileCount - 1)) / tileCount
        for (i, k) in GameKind.allCases.enumerated() {
            let x: Float = left + Float(i) * (tileW + gap)
            let picked = !mastering && k == kind
            if kindTile(ui, k.title, k.pitch, x: x, y: tileTop, w: tileW, h: tileH, color: kindColor(k), selected: picked, enabled: decides) {
                pickKind(k)
            }
        }
        do {
            let x: Float = left + Float(GameKind.allCases.count) * (tileW + gap)
            if kindTile(ui, "GAME MASTER", "Match after match, picked for you. The only matches that earn badges.", x: x, y: tileTop, w: tileW, h: tileH,
                        color: float4(1, 0.82, 0.35, 1), selected: mastering, enabled: decides) {
                settings.gameMaster = true
                saveSettings()
                if gameMasterNext == nil { gameMasterNext = gameMaster.next(playerTeam: character.team) }
            }
        }

        let rightW = Swift.min(470, contentW * 0.4), rightX = left + contentW - rightW
        let leftW = contentW - rightW - 32, colW = (leftW - 16) * 0.5
        let top: Float = tileTop + tileH + 26

        // Who is playing: two teams side by side for the team kinds, one list for a battle royale.
        let chatH: Float = 196, chatBottom = H - 24
        let chatTop = !isOnline ? chatBottom : chatVisible ? chatBottom - chatH : chatBottom - 34
        let listTop = top + 54, listBottom = chatTop - (netHost != nil || !isOnline ? 56 : 8)
        if mastering {
            drawGameMasterPanel(ui, x: left, y: top, w: isOnline ? leftW : contentW, hostPicks: !decides)
        } else if kind == .zombies {
            // One squad: everyone here, and bots for the rest of it.
            ui.rect(left, top, leftW, 4, kindColor(kind))
            ui.text("SQUAD", left, top + 10, size: 22, color: kindColor(kind))
            let size: Int = decides ? settings.zombieSquad : Int(l?.squadSize ?? 8)
            let botCount = Swift.max(size - players.count, 0)
            ui.text("\(players.count) \(players.count == 1 ? "person" : "people") + \(botCount) bots, one squad against the dead", left, top + 36, size: 14, color: label)
            let rowH: Float = Swift.min(40, (listBottom - listTop) / Float(Swift.max(players.count, 1)))
            var y = listTop
            for (i, p) in players.enumerated() {
                ui.rect(left, y, leftW, rowH - 2, i == you ? float4(0.2, 0.32, 0.18, 0.9) : float4(1, 1, 1, 0.08))
                ui.text(p.name + (p.isHost && isOnline ? "  (host)" : ""), left + 10, y + (rowH - 2 - 20 * 1.15) * 0.5, size: 20)
                ui.text(Career.label(p.level), left + leftW * 0.6, y + (rowH - 2 - 18) * 0.5, size: 15, color: gold)
                inputTag(ui, p, right: left + leftW - 10, y: y + (rowH - 2 - 18) * 0.5)
                if talking.contains(i) || (i == you && hud.talking) {
                    ui.disc(float2(left - 9, y + (rowH - 2) * 0.5), 5, float4(0.45, 1, 0.5, 1))
                }
                y += rowH
            }
        } else if kind.isRoyale {
            ui.rect(left, top, leftW, 4, kindColor(kind))
            ui.text("PLAYERS", left, top + 10, size: 22, color: kindColor(kind))
            // Mech Royale always has the most a match holds: bots make up the rest. Mech Killstreak, its squads.
            let size: Int = decides ? settings.royaleSquadSize : Int(l?.squadSize ?? 3)
            let killstreakSquads: Int = decides ? settings.killstreakSquads : Int(l?.botsAttackers ?? UInt8(Killstreak.defaultSquads))
            let downpourSide: Int = decides ? settings.downpourSide : Int(l?.botsAttackers ?? UInt8(Downpour.defaultSide))
            let botCount: Int = kind == .mechRoyale ? Swift.max(HexRules.players - players.count, 0)
                : kind == .mechKillstreak ? Swift.max(killstreakSquads * size - players.count, 0)
                : kind == .downpour ? Swift.max(downpourSide * 2 - players.count, 0)
                : decides ? settings.royaleBots : Int(l?.botsAttackers ?? 0)
            let squads: String = kind == .downpour ? "on two sides of \(downpourSide)"
                : size == 1 ? "everyone for themselves" : size == 2 ? "in squads of two" : "in squads of three"
            ui.text("\(players.count) \(players.count == 1 ? "person" : "people") + \(botCount) bots, \(squads)", left, top + 36, size: 14, color: label)
            if isOnline && size > 1 {
                drawSquads(ui, players: players, you: you, bots: botCount, size: size, x: left, y: listTop, w: leftW, bottom: listBottom)
            } else {
            let rowH: Float = Swift.min(40, (listBottom - listTop) / Float(Swift.max(players.count, 1)))
            var y = listTop
            for (i, p) in players.enumerated() {
                ui.rect(left, y, leftW, rowH - 2, i == you ? float4(0.2, 0.3, 0.45, 0.9) : float4(1, 1, 1, 0.08))
                ui.text(p.name + (p.isHost && isOnline ? "  (host)" : ""), left + 10, y + (rowH - 2 - 20 * 1.15) * 0.5, size: 20)
                ui.text(Career.label(p.level), left + leftW * 0.6, y + (rowH - 2 - 18) * 0.5, size: 15, color: gold)
                inputTag(ui, p, right: left + leftW - 10, y: y + (rowH - 2 - 18) * 0.5)
                if talking.contains(i) || (i == you && hud.talking) {
                    ui.disc(float2(left - 9, y + (rowH - 2) * 0.5), 5, float4(0.45, 1, 0.5, 1))
                }
                y += rowH
            }
            }
        } else {
            let rowH = Swift.min(40, (listBottom - listTop) / Float(Swift.max(people.max() ?? 1, 1)))
            let textSize = Swift.min(20, rowH * 0.62)
            for team in [Team.attackers, .defenders] {
                let x = left + Float(team.rawValue) * (colW + 16)
                let c = team.color
                ui.rect(x, top, colW, 4, float4(c.x, c.y, c.z, 1))
                ui.text(team.name, x, top + 10, size: 22, color: float4(c.x, c.y, c.z, 1))
                let count = people[team.rawValue], botCount = bots[team.rawValue]
                ui.text("\(count) \(count == 1 ? "person" : "people") + \(botCount) \(botCount == 1 ? "bot" : "bots")", x, top + 36, size: 14, color: label)
                var y = listTop
                for (i, p) in players.enumerated() where (CharacterRoster.character(id: p.characterId)?.team ?? .attackers) == team {
                    ui.rect(x, y, colW, rowH - 2, i == you ? float4(c.x * 0.4, c.y * 0.4, c.z * 0.4, 0.9) : float4(1, 1, 1, 0.08))
                    // The name, to the level; the level, clear of the input tag and the look on the right.
                    let shownName = p.name + (p.isHost && isOnline ? "  (host)" : "")
                    let ns = ui.fit(shownName, size: textSize, width: colW * 0.44 - 18)
                    ui.text(shownName, x + 10, y + (rowH - 2 - ns * 1.15) * 0.5, size: ns)
                    ui.text(Career.label(p.level), x + colW * 0.44, y + (rowH - 2 - textSize * 0.9) * 0.5, size: textSize * 0.76, color: float4(1, 0.8, 0.45, 0.9))
                    // A green dot beside whoever is talking.
                    if talking.contains(i) || (i == you && hud.talking) {
                        ui.disc(float2(x - 9, y + (rowH - 2) * 0.5), 5, float4(0.45, 1, 0.5, 1))
                    }
                    let look = CharacterRoster.character(id: p.characterId)?.name ?? ""
                    ui.text(look, x + colW - 10, y + (rowH - 2 - textSize * 0.9) * 0.5, size: textSize * 0.76, color: float4(c.x, c.y, c.z, 1), align: .right)
                    inputTag(ui, p, right: x + colW - 22 - ui.measure(look, size: textSize * 0.76), y: y + (rowH - 2 - textSize * 0.9) * 0.5,
                             size: Swift.min(12, textSize * 0.6))
                    y += rowH
                }
            }
        }

        // Under the teams
        if netHost != nil {
            drawInvitePanel(ui, x: left, y: chatTop - 48, w: leftW)
        } else if !isOnline {
            // Playing alone: one click opens this game to friends, game master and all.
            if button(ui, "INVITE A FRIEND", x: left, y: chatTop - 52, w: 200, h: 34, size: 16) { openToFriends() }
            ui.text("Opens your game so friends can join, now or at any time while you play", left + 212, chatTop - 44, size: 14, color: label)
        }
        if isOnline {
            if chatVisible {
                ui.rect(left, chatTop, leftW, chatH, float4(0.04, 0.05, 0.06, 0.72))
                ui.text("CHAT", left + 10, chatTop + 7, size: 15, color: label)
                if controls.voiceOn {
                    ui.text(hud.micNote.isEmpty ? "Hold \(InputCode.label(controls.keyboardCode(.talk))) to talk" : hud.micNote, left + 64, chatTop + 8, size: 13,
                            color: hud.micNote.isEmpty ? float4(0.6, 1, 0.65, 0.8) : float4(1, 0.6, 0.4, 1))
                }
                if button(ui, "HIDE CHAT", x: left + leftW - 100, y: chatTop + 4, w: 96, h: 24, size: 13) { setChatVisible(false) }
                let inputY = chatBottom - 36
                hud.drawChatLines(ui, x: left + 10, bottom: inputY - 4, width: leftW - 20, maxRows: 6, everything: true, backing: false)
                if let draft = chatInput {
                    hud.drawChatInput(ui, draft, x: left + 4, y: inputY, w: leftW - 8, h: 32)
                } else {
                    let key = InputCode.label(controls.keyboardCode(.chat))
                    if button(ui, "Press \(key == "-" ? "Return" : key) to chat", x: left + 4, y: inputY, w: leftW - 8, h: 32, size: 15) { openChat(key: -1) }
                }
            } else if button(ui, "SHOW CHAT", x: left, y: chatTop, w: 130, h: 34, size: 14) {
                setChatVisible(true)
            }
        }

        // Choosing a character, leaving, what to play with and starting: always at the foot of the right side.
        let startY = H - 94
        let footTop = startY - 104
        if !lobbyNotice.isEmpty { ui.text(lobbyNotice, rightX + rightW, footTop - 24, size: 14, color: gold, align: .right) }
        if decides && !teamsFit {
            ui.text("Teams are \(people[0]) v \(people[1]): raise the allowance to \(abs(people[0] - people[1])), or someone must switch.",
                    rightX + rightW, footTop - 24, size: 14, color: float4(1, 0.55, 0.4, 1), align: .right)
        }
        let leaveW: Float = 110
        let soldier = "SOLDIER: \(playerName.uppercased()) - \(character.team.name)"
        var soldierSize: Float = 19
        while soldierSize > 13 && ui.measure(soldier, size: soldierSize) > rightW - leaveW - 28 { soldierSize -= 1 }
        if button(ui, soldier, x: rightX, y: footTop, w: rightW - leaveW - 8, h: 46, size: soldierSize) {
            openSoldiers(from: .lobby)
        }
        if button(ui, isOnline ? "LEAVE" : "BACK", x: rightX + rightW - leaveW, y: footTop, w: leaveW, h: 46, size: 19) { leaveLobby() }
        drawInputChoice(ui, x: rightX, y: startY - 52, w: rightW)
        if decides {
            let start = mastering ? "START PLAYING" : "START MATCH"
            if button(ui, start, x: rightX, y: startY, w: rightW, h: 68, selected: teamsFit && inputReady, size: 30) { startFromLobby() }
        } else {
            ui.text("Waiting for the host to start the match", rightX + rightW * 0.5, startY + 24, size: 19, color: float4(1, 1, 1, 0.75), align: .center)
        }
        if decides && !mastering {
            ui.text("Matches set up by hand don't earn badges: the game master's do.", rightX + rightW * 0.5, startY + 72, size: 13, color: label, align: .center)
        }
        if mastering && isOnline {
            // Who is here, beside the game master's panel.
            ui.rect(rightX, top, rightW, 4, gold)
            ui.text("PLAYERS", rightX, top + 10, size: 22, color: gold)
            var py = top + 44
            for (i, p) in players.enumerated() where py < footTop - 30 {
                ui.rect(rightX, py, rightW, 30, i == you ? float4(0.2, 0.3, 0.45, 0.9) : float4(1, 1, 1, 0.08))
                ui.text(p.name + (p.isHost ? "  (host)" : ""), rightX + 10, py + 5, size: 17)
                ui.text(Career.label(p.level), rightX + rightW - 10, py + 7, size: 14, color: gold, align: .right)
                inputTag(ui, p, right: rightX + rightW - 22 - ui.measure(Career.label(p.level), size: 14), y: py + 7)
                py += 34
            }
        }
        if mastering { return }

        // The maps of this kind, then its rules.
        var ry = top
        ui.rect(rightX, ry, rightW, 4, kindColor(kind))
        ui.text("MAP", rightX, ry + 10, size: 22, color: kindColor(kind))
        let hint = !isOnline ? "" : decides ? "Nominations help you decide." : "Click to nominate. The host decides."
        ui.text(hint, rightX + rightW, ry + 16, size: 13, color: label, align: .right)
        ry += 44
        let shownPick: MapPick
        if decides {
            shownPick = settings.mapPick
        } else if l?.randomMap == true {
            shownPick = .random
        } else {
            shownPick = .map(game.map.id)
        }
        // A kind with one map (Mech Royale) has nothing to be surprised by.
        let picks: [MapPick] = kind.maps.map { .map($0) } + (kind.maps.count > 1 ? [.random] : [])
        for pick in picks {
            var name = "SURPRISE ME", blurb = "Another \(kind.title.lowercased()) map, chosen when the match starts"
            if case .map(let id) = pick {
                name = id.title.uppercased()
                blurb = id.shortBlurb
            }
            let rowY = ry
            if button(ui, name, x: rightX, y: rowY, w: rightW, h: 36, selected: pick == shownPick, size: 19) {
                if decides {
                    pickMap(pick)
                } else if let c = client {
                    c.nomination = c.nomination == pick.code ? 0 : pick.code
                }
            }
            let mine = client?.nomination == pick.code
            if mine { ui.frame(rightX, rowY, rightW, 36, 2.5, gold) }
            if !decides && pick == shownPick {
                ui.text("HOST'S PICK", rightX + rightW - 10, rowY + 11, size: 13, align: .right)
            } else if mine {
                ui.text("YOUR NOMINATION", rightX + rightW - 10, rowY + 11, size: 13, color: gold, align: .right)
            }
            let names = players.filter { $0.nomination == pick.code }.map(\.name)
            if names.isEmpty {
                ui.text(blurb, rightX + 2, rowY + 38, size: 13, color: faint)
            } else {
                let few = names.prefix(3).joined(separator: ", ") + (names.count > 3 ? " and \(names.count - 3) more" : "")
                ui.text("Nominated by \(few)", rightX + 2, rowY + 38, size: 13, color: gold)
            }
            ry += 58
        }

        // The rules: only those this kind of match has. (No heading: with Charge's four maps and the weather, the rules
        // must fit over the soldier's button at the foot.)
        ry += 6
        // The weather and time of day: the host's to pick, or to leave to chance (`Weather.swift`).
        if Weather.applies(to: game.map.id) {
            let all = WeatherPick.all
            let pick = decides ? settings.weatherPick : WeatherPick(code: l?.weatherPick ?? WeatherPick.random.code)
            let k = all.firstIndex(of: pick) ?? 0
            let right = rightX + rightW
            ui.text("WEATHER", rightX, ry + 8, size: 15, color: label)
            ui.text(pick.title, decides ? right - 120 : right, ry + 8, size: 17, align: decides ? .center : .right)
            if decides {
                if button(ui, "<", x: right - 240, y: ry, w: 34, h: 34, size: 20) {
                    settings.weatherPick = all[(k + all.count - 1) % all.count]
                }
                if button(ui, ">", x: right - 34, y: ry, w: 34, h: 34, size: 20) {
                    settings.weatherPick = all[(k + 1) % all.count]
                }
            }
            ry += 38
            let line: String
            switch pick {
            case .weather(let w): line = w.blurb + (decides ? ". This match only" : "")
            case .mapOwn: line = "The light the map was made in" + (decides ? ". This match only" : "")
            case .random:
                let last = game.map.weather.map { ". Last: \($0.title.capitalized)" } ?? ""
                line = (decides ? "Random every match, unless you pick one" : "Random every match, unless the host picks one") + last
            }
            ui.text(line, rightX + 2, ry, size: 13, color: faint)
            ry += 22
        }
        func stepper(_ title: String, value: Int, shown: String? = nil, minus: String, plus: String, set: (Int) -> Void) {
            ui.text(title, rightX, ry + 8, size: 15, color: label)
            let right = rightX + rightW
            ui.text(shown ?? "\(value)", decides ? right - 65 : right, ry + 2, size: 26, align: decides ? .center : .right)
            if decides {
                if button(ui, minus, x: right - 130, y: ry, w: 34, h: 34, size: 20) { set(value - 1) }
                if button(ui, plus, x: right - 34, y: ry, w: 34, h: 34, size: 20) { set(value + 1) }
            }
            ry += 40
        }
        let points = decides ? settings.pointsToWin : Int(l?.pointsToWin ?? 8)
        switch kind {
        case .charge, .territory:
            let pointsTitle = kind == .territory ? "TICKETS EACH TEAM STARTS WITH" : "ROUNDS TO WIN"
            let pointsShown: String? = kind == .territory ? "\(points * Game.ticketsPerPoint)" : nil
            stepper(pointsTitle, value: points, shown: pointsShown, minus: "-", plus: "+") { v in
                settings.pointsToWin = Swift.min(Swift.max(v, MatchSettings.pointsRange.lowerBound), MatchSettings.pointsRange.upperBound)
                saveSettings()
            }
            // Charge's underdog bonus shares the bots' row: half each.
            let half = kind == .charge ? rightW * 0.5 - 4 : rightW
            if decides {
                if button(ui, "BOTS: \(bots[0]) + \(bots[1])", x: rightX, y: ry, w: half, h: 36, size: 17) { openSubmenu(.bots, from: .lobby) }
            } else {
                ui.text("BOTS", rightX, ry + 8, size: 15, color: label)
                ui.text("\(bots[0]) + \(bots[1])", rightX + half, ry + 4, size: 20, align: .right)
            }
            if kind == .charge {
                // The underdog bonus: the host's to turn on.
                let underdog = decides ? settings.underdogBonus : l?.underdog ?? false
                let ux = rightX + rightW - half
                if decides {
                    if button(ui, "UNDERDOG BONUS: \(underdog ? "ON" : "OFF")", x: ux, y: ry, w: half, h: 36, selected: underdog, size: 15) {
                        settings.underdogBonus.toggle()
                        saveSettings()
                    }
                } else {
                    ui.text("UNDERDOG BONUS: \(underdog ? "ON" : "OFF")", rightX + rightW, ry + 8, size: 15, color: underdog ? gold : label, align: .right)
                }
                ui.text("Lose 3 in a row: $\(Game.maxMoney) for a round.", rightX + rightW, ry + 39, size: 12, color: faint, align: .right)
                ry += 16
            }
            ry += 42
            if isOnline {
                stepper("UNEVEN TEAMS ALLOWED", value: decides ? settings.teamAllowance : Int(l?.teamAllowance ?? 2), minus: " - ", plus: " + ") { v in
                    settings.teamAllowance = Swift.min(Swift.max(v, MatchSettings.allowanceRange.lowerBound), MatchSettings.allowanceRange.upperBound)
                    saveSettings()
                }
            }
        case .downpour:
            // How many on each side, people and bots together; the mech to call down; the rules in a few lines.
            let side: Int = decides ? settings.downpourSide : Int(l?.botsAttackers ?? UInt8(Downpour.defaultSide))
            ui.text("ON EACH SIDE", rightX, ry + 8, size: 15, color: label)
            ui.text("\(side)", decides ? rightX + rightW - 65 : rightX + rightW, ry + 2, size: 26, align: decides ? .center : .right)
            if decides {
                for (i, step) in [-1, 1].enumerated() {
                    if button(ui, step > 0 ? "+" : "-", x: rightX + rightW - 130 + Float(i) * 96, y: ry, w: 34, h: 34, size: 20) {
                        settings.downpourSide = Swift.min(Swift.max(side + step, Downpour.sideRange.lowerBound), Downpour.sideRange.upperBound)
                        saveSettings()
                    }
                }
            }
            ry += 42
            // Each one's own: the sidearm they start with.
            ui.text("START WITH", rightX, ry + 8, size: 15, color: label)
            for (i, gun) in Downpour.sidearms.enumerated() {
                let on = settings.downpourSidearm == i
                let name = gun == .pistol ? "P9" : "HOWDAH"
                if button(ui, name, x: rightX + rightW - 220 + Float(i) * 112, y: ry, w: 104, h: 34, selected: on, size: 16) {
                    settings.downpourSidearm = i
                    saveSettings()
                    if game.downpourMode, game.royale?.downpour != nil { _ = game.buy(Downpour.sidearmCode + i) }
                }
            }
            ry += 42
            ui.text("\(Downpour.side(0)) from the west, \(Downpour.side(1)) from the east. Hired guns only from stations paying them.", rightX, ry, size: 13, color: faint)
            ry += 18
            ui.text("Each side has \(Downpour.livesPerPlayer) lives a player. Out of lives, or fewer at \(Int(Downpour.timeLimit / 60)) minutes, and the storm is lost.", rightX, ry, size: 13, color: faint)
            ry += 18
            ui.text("Kills pay. Buy guns, gear and your mech at your side's stations, and keep them when you fall.", rightX, ry, size: 13, color: faint)
            ry += 18
            ui.text("Your mech drops out of the sky. You come back at the station nearest the fight.", rightX, ry, size: 13, color: faint)
            ry += 18
            ui.text("Jump at an enemy mech and Use to fight for it. The losers run for the river.", rightX, ry, size: 13, color: faint)
        case .royale, .mechRoyale, .mechKillstreak:
            // How many bots, in steps; Mech Royale always has the most a match holds; Mech Killstreak, how many squads.
            if kind == .mechKillstreak {
                let count: Int = decides ? settings.killstreakSquads : Int(l?.botsAttackers ?? UInt8(Killstreak.defaultSquads))
                ui.text("SQUADS IN THE MATCH", rightX, ry + 8, size: 15, color: label)
                ui.text("\(count)", decides ? rightX + rightW - 65 : rightX + rightW, ry + 2, size: 26, align: decides ? .center : .right)
                if decides {
                    for (i, step) in [-1, 1].enumerated() {
                        if button(ui, step > 0 ? "+" : "-", x: rightX + rightW - 130 + Float(i) * 96, y: ry, w: 34, h: 34, size: 20) {
                            settings.killstreakSquads = Swift.min(Swift.max(count + step, Killstreak.squadsRange.lowerBound), Killstreak.squadsRange.upperBound)
                            saveSettings()
                        }
                    }
                }
            } else if kind == .mechRoyale {
                ui.text("PLAYERS", rightX, ry + 8, size: 15, color: label)
                ui.text("\(HexRules.players)", rightX + rightW, ry + 2, size: 26, align: .right)
            } else {
                let most = isOnline ? MatchSettings.royaleOnlineMax - people.reduce(0, +) : MatchSettings.royaleBotsRange.upperBound
                let count = decides ? Swift.min(settings.royaleBots, most) : Int(l?.botsAttackers ?? 0)
                ui.text("BOTS", rightX, ry + 8, size: 15, color: label)
                ui.text("\(count)", decides ? rightX + rightW - 150 : rightX + rightW, ry + 2, size: 26, align: decides ? .center : .right)
                if decides {
                    for (i, step) in [-25, -5, 5, 25].enumerated() {
                        let bx: Float = rightX + rightW - 300 + Float(i < 2 ? i : i + 2) * 50
                        if button(ui, step > 0 ? "+\(step)" : "\(step)", x: bx, y: ry, w: 46, h: 34, size: 15) {
                            settings.royaleBots = Swift.min(Swift.max(count + step, MatchSettings.royaleBotsRange.lowerBound), most)
                            saveSettings()
                        }
                    }
                }
            }
            ry += 42
            // Solo, duos or trios.
            ui.text("SQUADS", rightX, ry + 8, size: 15, color: label)
            let size: Int = decides ? settings.royaleSquadSize : Int(l?.squadSize ?? 3)
            let names: [Int: String] = [1: "SOLO", 2: "DUOS", 3: "TRIOS"]
            if decides {
                let sizes = MatchSettings.royaleSquadSizes
                let bw: Float = 96
                for (i, n) in sizes.enumerated() {
                    let fromRight = Float(sizes.count - i) * (bw + 6)
                    let bx: Float = rightX + rightW - fromRight + 6
                    let title: String = names[n] ?? String(n)
                    if button(ui, title, x: bx, y: ry, w: bw, h: 34, selected: n == size, size: 15) {
                        settings.royaleSquadSize = n
                        saveSettings()
                    }
                }
            } else {
                let title: String = names[size] ?? String(size)
                ui.text(title, rightX + rightW, ry + 4, size: 20, align: .right)
            }
            ry += 42
            if kind == .mechKillstreak {
                // Everyone's own: the mech they start in (changed in the match with 1 to 6 while they wait).
                ui.text("YOUR MECH", rightX, ry + 8, size: 15, color: label)
                let bw: Float = (rightW - 100) / Float(Killstreak.kinds.count) - 4
                for (i, k) in Killstreak.kinds.enumerated() {
                    if button(ui, k.spec.name, x: rightX + 100 + Float(i) * (bw + 4), y: ry, w: bw, h: 34, selected: settings.killstreakMech == i, size: 12) {
                        settings.killstreakMech = i
                        saveSettings()
                    }
                }
                ry += 42
                ui.text("First to wreck \(Killstreak.goal) mechs in a row wins.", rightX, ry, size: 13, color: faint)
                ry += 18
                ui.text("Down, a squadmate can buy you back; all down, all back at 0.", rightX, ry, size: 13, color: faint)
                ry += 18
                ui.text("No ring, no hexes, all of Austin. Buy stations work from the cockpit.", rightX, ry, size: 13, color: faint)
                ry += 18
                ui.text("A kill pays your squad $\(Killstreak.squadPay) each, you $\(Killstreak.wreckPay) more, +$\(Killstreak.streakStep) a kill while you live.", rightX, ry, size: 13, color: faint)
            } else {
                let note: String = kind == .mechRoyale ? "Always \(HexRules.players): the hexes are made for a full city. Bots fill the places nobody takes."
                    : isOnline ? "Online matches hold up to \(MatchSettings.royaleOnlineMax) players." : "Up to \(MatchSettings.royaleBotsRange.upperBound) bots."
                ui.text(note, rightX, ry, size: 13, color: faint)
            }
        case .zombies:
            // How many in the squad, people and bots together: the waves grow with it.
            let size: Int = decides ? settings.zombieSquad : Int(l?.squadSize ?? 8)
            stepper("IN THE SQUAD, PEOPLE AND BOTS", value: size, minus: "-", plus: "+") { v in
                settings.zombieSquad = Swift.min(Swift.max(v, MatchSettings.zombieSquadRange.lowerBound), MatchSettings.zombieSquadMax)
                saveSettings()
            }
            ui.text("Up to \(MatchSettings.zombieSquadMax). The bigger the squad, the bigger every wave.", rightX, ry, size: 13, color: faint)
            ry += 22
            ui.text("Waves until the squad falls: each faster, tougher and cleverer.", rightX, ry, size: 13, color: faint)
        }
    }

    /// Each kind of match's colour on the new-game screen.
    private func kindColor(_ k: GameKind) -> float4 {
        switch k {
        case .charge: return float4(0.95, 0.55, 0.2, 1)
        case .territory: return float4(0.45, 0.85, 0.45, 1)
        case .royale: return float4(0.45, 0.65, 1, 1)
        case .mechRoyale: return float4(1, 0.4, 0.38, 1)
        case .zombies: return float4(0.7, 0.95, 0.32, 1)
        case .mechKillstreak: return float4(1, 0.62, 0.2, 1)
        // Shallows, the storm's (`HUDDownpour.swift`).
        case .downpour: return HUD.downpourShallows
        }
    }

    /// A big tile for a kind of match: its colour along the top, its name and a line on it. A button, for the
    /// self-test and the controller, under its name.
    private func kindTile(_ ui: UIBatch, _ name: String, _ line: String, x: Float, y: Float, w: Float, h: Float, color: float4,
                          selected: Bool, enabled: Bool) -> Bool {
        let m = mouseUI * ui.size
        let hover = enabled && m.x >= x && m.x <= x + w && m.y >= y && m.y <= y + h
        if selfTesting { buttonRects[name] = float4(x, y, w, h) }
        let focused = enabled && usingController && menuItems.count == focus
        if enabled { menuItems.append(float4(x, y, w, h)) }
        let base: Float = selected ? 0.32 : hover && !usingController ? 0.2 : 0.1
        ui.rect(x, y, w, h, float4(color.x * base, color.y * base, color.z * base, 0.92))
        ui.rect(x, y, w, selected ? 6 : 3, float4(color.x, color.y, color.z, selected ? 1 : 0.6))
        if selected { ui.frame(x, y, w, h, 2, float4(color.x, color.y, color.z, 1)) }
        if focused { ui.frame(x - 2, y - 2, w + 4, h + 4, 2.5, float4(1, 1, 1, 0.95)) }
        let ink: float4 = selected ? float4(1, 1, 1, 1) : float4(1, 1, 1, enabled ? 0.8 : 0.45)
        // A long name (MECH KILLSTREAK) is drawn smaller to fit.
        let ns = Swift.min(22, 22 * (w - 28) / Swift.max(ui.measure(name, size: 22), 1))
        ui.text(name, x + 14, y + 16 + (22 - ns) * 0.5, size: ns, color: ink)
        // The line, wrapped to the tile: three lines fit in it, smaller if it needs more at the tiles' width.
        func wrapped(_ size: Float) -> [String] {
            var lines: [String] = []
            var current = ""
            for word in line.split(separator: " ") {
                let tryLine = current.isEmpty ? String(word) : current + " " + word
                if ui.measure(tryLine, size: size) > w - 28 && !current.isEmpty {
                    lines.append(current)
                    current = String(word)
                } else {
                    current = tryLine
                }
            }
            if !current.isEmpty { lines.append(current) }
            return lines
        }
        var size: Float = 13
        var lines = wrapped(size)
        while lines.count > 3 && size > 11 {
            size -= 1
            lines = wrapped(size)
        }
        for (i, text) in lines.enumerated() {
            ui.text(text, x + 14, y + 42 + Float(i) * (size + 3), size: size, color: float4(1, 1, 1, selected ? 0.8 : 0.55))
        }
        return (hover && clicked) || (focused && padActivate)
    }

    /// Choosing a kind of match on the new-game screen: its first map, unless one of its maps is already picked.
    private func pickKind(_ k: GameKind) {
        settings.gameMaster = false
        saveSettings()
        guard settings.map.kind != k, let first = k.maps.first else { return }
        pickMap(.map(first))
    }

    /// What this player plays the match with, chosen before each match: a controller, or the keyboard and mouse. In the
    /// match only that plays (`keyboardPlays`, `pollController`); the menus take both.
    /// The lobby's choice of what to play the match with, one row: "PLAY WITH", then the two. Picked and not plugged in,
    /// the controller's says so.
    private func drawInputChoice(_ ui: UIBatch, x: Float, y: Float, w: Float) {
        netHost?.hostInput = UInt8(chosenInput.rawValue)
        netClient?.input = UInt8(chosenInput.rawValue)
        ui.text("PLAY", x, y + 4, size: 14, color: float4(1, 1, 1, 0.7))
        ui.text("WITH", x, y + 22, size: 14, color: float4(1, 1, 1, 0.7))
        let left = x + 50
        let half = (x + w - left - 8) / 2
        for (i, d) in [InputDevice.controller, .keyboardMouse].enumerated() {
            let missing = d == .controller && chosenInput == .controller && !controller.connected
            let bx = left + Float(i) * (half + 8)
            if button(ui, missing ? "CONNECT A CONTROLLER" : d.title, x: bx, y: y, w: half, h: 44, selected: chosenInput == d, size: missing ? 15 : 17) {
                pickInput(d)
            }
        }
    }

    /// Ready to start, as far as the input goes: a controller connected if that's what they'll play with.
    private var inputReady: Bool { chosenInput == .keyboardMouse || controller.connected }

    /// What someone in the lobby plays with, as a small tag ending at `right`.
    private func inputTag(_ ui: UIBatch, _ p: LobbyPacket.Player, right: Float, y: Float, size: Float = 12) {
        let d = InputDevice(rawValue: Int(p.input)) ?? .keyboardMouse
        let w = ui.measure(d.tag, size: size) + 10
        let pad = d == .controller
        ui.rect(right - w, y - 1, w, size * 1.15 + 4, pad ? float4(0.25, 0.45, 0.7, 0.55) : float4(1, 1, 1, 0.12))
        ui.text(d.tag, right - w + 5, y + 1, size: size, color: pad ? float4(0.75, 0.9, 1, 1) : float4(1, 1, 1, 0.8))
    }

    /// A battle royale's squads, with a place for each in them: the people here where they will go (where they asked,
    /// while there's room, and the rest filling the first places), the rest bots. Clicking a squad asks to be in it.
    private func drawSquads(_ ui: UIBatch, players: [LobbyPacket.Player], you: Int, bots: Int, size: Int, x: Float, y top: Float, w: Float, bottom: Float) {
        let gold = float4(1, 0.8, 0.45, 1)
        let total = Swift.min(MatchSettings.royaleOnlineMax, Swift.max(players.count + bots, players.count))
        let room = Game.squadRoom(players: total, size: size)
        let placed = Game.placeInSquads(choices: players.map { Int($0.squad) }, room: room)
        let rowH: Float = 44
        // The squads people are in, and one empty one after them to move to; as many as there's room for.
        let wanted = (placed.max() ?? 0) + 2
        // (Room under them for the line saying how to move.)
        let shown = Swift.min(room.count, Swift.max(wanted, 2), Swift.max(Int((bottom - top - 20) / rowH), 1))
        let mine = you < placed.count ? placed[you] : -1
        let m = mouseUI * ui.size
        let slotX = x + 118, slotW = (w - 118) / Float(size)
        for sq in 0..<shown {
            let y = top + Float(sq) * rowH
            let members = placed.indices.filter { placed[$0] == sq }
            let full = members.count >= room[sq] && sq != mine
            let over = m.x >= x && m.x <= x + w && m.y >= y && m.y <= y + rowH - 4
            if selfTesting { buttonRects["SQUAD \(sq + 1)"] = float4(x, y, w, rowH - 4) }
            ui.rect(x, y, w, rowH - 4, sq == mine ? float4(0.2, 0.3, 0.45, 0.9) : over && !full ? float4(1, 1, 1, 0.16) : float4(1, 1, 1, 0.06))
            ui.text("SQUAD \(sq + 1)", x + 10, y + 11, size: 17, color: sq == mine ? gold : float4(1, 1, 1, 0.75))
            for slot in 0..<size {
                let sx = slotX + Float(slot) * slotW
                if slot >= room[sq] {
                    continue
                } else if slot < members.count {
                    let p = players[members[slot]]
                    ui.rect(sx + 3, y + 5, slotW - 6, rowH - 14, members[slot] == you ? MenuPalette.water : float4(1, 1, 1, 0.14))
                    let shownName = p.name + (p.isHost ? " (host)" : "")
                    ui.text(shownName, sx + 10, y + 11, size: ui.fit(shownName, size: 16, width: Swift.max(slotW - 96, 40)))
                    inputTag(ui, p, right: sx + slotW - 26, y: y + 12, size: 10)
                    if talking.contains(members[slot]) || (members[slot] == you && hud.talking) {
                        ui.disc(float2(sx + slotW - 14, y + (rowH - 4) * 0.5), 5, float4(0.45, 1, 0.5, 1))
                    }
                } else {
                    ui.frame(sx + 3, y + 5, slotW - 6, rowH - 14, 1, float4(1, 1, 1, 0.18))
                    ui.text("bot", sx + 10, y + 12, size: 14, color: float4(1, 1, 1, 0.4))
                }
            }
            if over && clicked && !full && sq != mine { chooseSquad(sq + 1) }
        }
        ui.text("Click a squad to play in it. Places nobody takes go to bots.", x, top + Float(shown) * rowH + 4, size: 13, color: float4(1, 1, 1, 0.55))
    }

    /// Asks to be in royale squad `n` (from 1): the host decides at once for themselves, and hears it from anyone else.
    private func chooseSquad(_ n: Int) {
        let v = UInt8(clamping: n)
        netHost?.hostSquad = v
        netClient?.squad = v
        royaleSquad = v
    }

    /// The game master's side of the new-game screen: what it will start with, and how the run has gone.
    private func drawGameMasterPanel(_ ui: UIBatch, x: Float, y: Float, w: Float, hostPicks: Bool = false) {
        let gold = float4(1, 0.82, 0.35, 1)
        ui.rect(x, y, w, 4, gold)
        ui.text("GAME MASTER", x, y + 10, size: 22, color: gold)
        let about = "Each match is made up for you: the kind, the map, how many play and how well the bots play. "
            + "When one ends the next one starts by itself. Win and they get harder; lose and they ease off."
        var ty: Float = y + 44
        var current = ""
        for word in about.split(separator: " ") {
            let tryLine = current.isEmpty ? String(word) : current + " " + word
            if ui.measure(tryLine, size: 16) > w && !current.isEmpty {
                ui.text(current, x, ty, size: 16, color: float4(1, 1, 1, 0.75))
                ty += 22
                current = String(word)
            } else {
                current = tryLine
            }
        }
        if !current.isEmpty { ui.text(current, x, ty, size: 16, color: float4(1, 1, 1, 0.75)) }
        ty += 44
        if hostPicks {
            ui.text("The host's game master picks each match. Its matches earn badges.", x, ty, size: 18, color: gold)
            return
        }
        if gameMasterNext == nil { gameMasterNext = gameMaster.next(playerTeam: character.team) }
        guard let plan = gameMasterNext else { return }
        let c = kindColor(plan.kind)
        ui.rect(x, ty, w, 116, float4(c.x * 0.16, c.y * 0.16, c.z * 0.16, 0.92))
        ui.rect(x, ty, 6, 116, c)
        ui.text(gameMaster.games == 0 ? "FIRST UP" : "NEXT UP", x + 20, ty + 12, size: 14, color: float4(1, 1, 1, 0.6))
        ui.text(plan.title, x + 20, ty + 32, size: 30, color: c)
        ui.text(plan.detail(playerTeam: character.team), x + 20, ty + 76, size: 16, color: float4(1, 1, 1, 0.8))
        if button(ui, "SOMETHING ELSE", x: x + w - 190, y: ty + 12, w: 176, h: 30, size: 14) {
            gameMasterNext = gameMaster.next(playerTeam: character.team)
        }
        ty += 136
        if gameMaster.games > 0 {
            ui.text("THIS RUN: \(gameMaster.games) PLAYED, \(gameMaster.wins) WON", x, ty, size: 16, color: float4(1, 1, 1, 0.7))
        }
    }

    private func drawPauseMenu(_ ui: UIBatch) {
        let W = ui.size.x, H = ui.size.y
        // As dark as the settings' sheet: the HUD under it (its banners, the mech picker) is only the background.
        ui.rect(0, 0, W, H, float4(0, 0, 0, 0.72))
        ui.text("PAUSED", W * 0.5, H * 0.28, size: 70, align: .center)
        let bw: Float = 320, x = W * 0.5 - bw * 0.5
        let padNote = padLost || (inMatch && chosenInput == .controller && controller.connected && padWasLost)
        var y = H * (game.role == .client ? 0.45 : 0.4) + (padNote ? 64 : 0)
        // The whole stack (the buttons, then the sensitivity and the frame rate under them) ends over the invite panel
        // when hosting, and on the screen.
        let host = game.role != .client
        let stack: Float = 66 + (netClient == nil && netHost == nil ? 56 : 0) + (host ? 112 + (gameMasterPlaying != nil ? 56 : 0) : 0) + 56 + 62 + 96
        y = Swift.min(y, (netHost != nil ? H - 104 : H - 8) - stack)
        if padLost {
            // The controller this match is played on was unplugged: it waits for it.
            ui.text("CONTROLLER DISCONNECTED", W * 0.5, H * 0.28 + 84, size: 26, color: float4(1, 0.6, 0.35, 1), align: .center)
            ui.text(isOnline ? "Your soldier stands still until it is back. Connect it to carry on."
                    : "The match waits for it. Connect it to carry on.", W * 0.5, H * 0.28 + 118, size: 17,
                    color: float4(1, 1, 1, 0.75), align: .center)
        } else if inMatch && chosenInput == .controller && controller.connected && padWasLost {
            ui.text("CONTROLLER BACK", W * 0.5, H * 0.28 + 84, size: 26, color: float4(0.55, 0.95, 0.55, 1), align: .center)
            ui.text("Resume when you're ready.", W * 0.5, H * 0.28 + 118, size: 17, color: float4(1, 1, 1, 0.75), align: .center)
        }
        if button(ui, padLost ? "WAITING FOR THE CONTROLLER" : "RESUME", x: x, y: y, w: bw, h: 54, selected: !padLost, size: padLost ? 19 : 26) {
            resume()
        }
        y += 66
        // Friends can come into the match going on, at any time: they take a bot's place.
        if netClient == nil && netHost == nil {
            if tooBigToShare {
                ui.text("This match is too big to share: invite friends from the lobby", W * 0.5, y + 12, size: 15, color: float4(1, 1, 1, 0.6), align: .center)
            } else if button(ui, "INVITE A FRIEND", x: x, y: y, w: bw, h: 44, size: 20) {
                openToFriends()
            }
            y += 56
        }
        if netHost != nil {
            let pw = Swift.min(W - 80, 980)
            ui.rect(W * 0.5 - pw * 0.5 - 16, H - 96, pw + 32, 76, float4(0.03, 0.04, 0.05, 0.8))
            drawInvitePanel(ui, x: W * 0.5 - pw * 0.5, y: H - 84, w: pw)
        }
        if game.role != .client {
            if button(ui, "RESTART MATCH", x: x, y: y, w: bw, h: 44, size: 20) {
                // A fresh match of the same kind: on Austin a new royale (dropship, loot, ring), never the team
                // mode's start, which put everyone at one spawn in a frozen round.
                beginPlaying()
            }
            y += 56
            if gameMasterPlaying != nil {
                if button(ui, "NEXT MATCH", x: x, y: y, w: bw, h: 44, size: 20) { returnToLobby() }
                y += 56
            }
            if button(ui, "BACK TO THE LOBBY", x: x, y: y, w: bw, h: 44, size: 20) {
                noteZombieNight()
                stopGameMaster()
                returnToLobby()
            }
            y += 56
        }
        mainMenuButton = (x, y, bw, 44)
        if button(ui, "MAIN MENU", x: x, y: y, w: bw, h: 44, size: 20) {
            noteZombieNight()
            stopGameMaster()
            hud.showBuy = false
            if isOnline {
                leaveOnlineGame(message: "")
            } else {
                idleMatch()
                presenter.showMenuCamera = true
                screen = .menu
            }
        }
        y += 56
        if button(ui, "SETTINGS AND CONTROLS", x: x, y: y, w: bw, h: 44, size: 20) { openSubmenu(.settings, from: .paused) }
        y += 62
        if chosenInput == .controller {
            // Played on the controller: its look sensitivity, not the mouse's.
            let r = ControlSettings.padSensitivityRange
            ui.text("LOOK SENSITIVITY", x, y, size: 16, color: float4(1, 1, 1, 0.7))
            ui.text(String(format: "%.1f", controls.padSensitivity), x + bw, y - 2, size: 19, align: .right)
            let half = (bw - 8) / 2
            for (i, name) in ["SLOWER", "FASTER"].enumerated() where button(ui, name, x: x + Float(i) * (half + 8), y: y + 22, w: half, h: 30, size: 15) {
                controls.padSensitivity = Swift.min(Swift.max(((controls.padSensitivity + (i == 0 ? -0.1 : 0.1)) * 10).rounded() / 10, r.lowerBound), r.upperBound)
                saveControls()
            }
            ui.text("ADS and the rest in Settings and Controls", W * 0.5, y + 58, size: 14, color: float4(1, 1, 1, 0.5), align: .center)
        } else {
            sensitivitySlider(ui, x: x, y: y, w: bw)
            ui.text("Also [ and ] while playing", W * 0.5, y + 56, size: 14, color: float4(1, 1, 1, 0.5), align: .center)
        }
        ui.text(String(format: "%.0f FPS", fps), W * 0.5, y + 78, size: 14, color: float4(1, 1, 1, 0.45), align: .center)
    }
}

// MARK: the creator

extension GameView {
    private static let creatorTabs = ["START", "FACE", "BODY", "HAIR", "SKIN", "KIT"]
    private static let faceSections = ["Brows", "Eyes", "Nose", "Cheeks", "Mouth", "Jaw", "Head"]
    /// How close the camera comes on each tab: the face for the face, skin and eyes; all of them for the body and kit.
    private static let creatorZoom: [Float] = [0.25, 1, 0, 0.8, 0.95, 0]

    /// Opens the creator on the soldier made before, or on the first face to start from. `newSoldier` makes another
    /// soldier altogether, with a career of their own, once it is worn.
    private func openCreator(newSoldier: Bool = false) {
        creatingSoldier = newSoldier
        creatorReturn = screen
        if !newSoldier, let made = character.isMade ? CharacterLook(id: character.id) : madeLook {
            creatorLook = made
            creatorTab = 1
        } else {
            creatorLook = CharacterLook.presets[0].1
            creatorLook.team = character.team
            creatorTab = 0
        }
        creatorSection = 0
        creatorSlider = nil
        presenter.creatorTurn = 0
        screen = .creator
    }

    /// Back to the characters: wearing what was made, or leaving it as it was.
    private func closeCreator(wear: Bool) {
        if wear {
            let made = CharacterRoster.made(creatorLook)
            if creatingSoldier {
                let p = SoldierProfile(name: profiles.freshName(), look: creatorLook.id)
                profiles.soldiers.append(p)
                profiles.current = p.id
                applyCareer()
                soldierPage = profiles.soldiers.count - 2
                // Straight on to naming them.
                startNaming()
                choose(teamOpen(made.team) ? made : character)
            } else {
                madeLook = creatorLook
                if teamOpen(made.team) { choose(made) }
            }
            saveProfiles()
            netHost?.hostName = playerName
            netClient?.name = playerName
        }
        creatingSoldier = false
        creatorSlider = nil
        creatorTurning = false
        screen = creatorReturn
    }

    private func drawCreator(_ ui: UIBatch) {
        let W = ui.size.x, H = ui.size.y
        let m = mouseUI * ui.size
        let px: Float = 34, pw: Float = Swift.min(560, W * 0.4)
        let top: Float = 26
        ui.rect(px - 18, top - 12, pw + 36, H - top - 4, float4(0.015, 0.02, 0.025, 0.8))
        ui.rect(px - 18, top - 12, pw + 36, 4, creatorLook.team.color)
        ui.text("MAKE YOUR SOLDIER", px, top, size: 34)
        guard let kit = presenter.customKit else {
            ui.text("The made soldier's files are missing from this build.", px, top + 70, size: 18, color: float4(1, 0.6, 0.5, 1))
            if button(ui, "BACK", x: px, y: H - 72, w: 160, h: 48, size: 20) { closeCreator(wear: false) }
            return
        }
        let tabs = GameView.creatorTabs
        let tabW = (pw + 6) / Float(tabs.count)
        for (i, t) in tabs.enumerated() where button(ui, t, x: px + Float(i) * tabW, y: top + 54, w: tabW - 6, h: 40, selected: i == creatorTab, size: 16) {
            creatorTab = i
        }
        var y = top + 116
        switch creatorTab {
        case 0: creatorStart(ui, x: px, y: &y, w: pw)
        case 1: creatorFace(ui, kit, x: px, y: &y, w: pw)
        case 2: creatorBody(ui, kit, x: px, y: &y, w: pw)
        case 3: creatorHair(ui, kit, x: px, y: &y, w: pw)
        case 4: creatorSkin(ui, kit, x: px, y: &y, w: pw)
        default: creatorKit(ui, x: px, y: &y, w: pw)
        }
        presenter.creatorZoom = GameView.creatorZoom[creatorTab]

        let by = H - 70
        if button(ui, "RANDOM", x: px, y: by, w: 136, h: 48, size: 18) {
            var g = SystemRandomNumberGenerator()
            creatorLook = CharacterLook.random(team: creatorLook.team, using: &g)
        }
        if button(ui, "BACK", x: px + 146, y: by, w: 136, h: 48, size: 18) { closeCreator(wear: false) }
        if button(ui, "WEAR IT", x: px + pw - 200, y: by, w: 200, h: 48, selected: true, size: 22) { closeCreator(wear: true) }
        if !teamOpen(creatorLook.team) {
            ui.text("Your side is full in this lobby: you'll keep your soldier for later.", px, by - 26, size: 14, color: float4(1, 0.55, 0.45, 1))
        }

        // Dragging anywhere off the panel turns them round.
        if clicked && m.x > px + pw + 24 && creatorSlider == nil { creatorTurning = true; creatorLastMouse = m }
        if creatorTurning {
            if mouseHeld {
                presenter.creatorTurn += (m.x - creatorLastMouse.x) * 0.012
                creatorLastMouse = m
            } else {
                creatorTurning = false
            }
        }
        let mid = (px + pw + W) * 0.5
        if button(ui, "<", x: mid - 150, y: H - 64, w: 44, h: 40, size: 22) { presenter.creatorTurn -= 0.5 }
        if button(ui, ">", x: mid + 106, y: H - 64, w: 44, h: 40, size: 22) { presenter.creatorTurn += 0.5 }
        ui.text("Drag to turn them round", mid, H - 54, size: 15, color: float4(1, 1, 1, 0.55), align: .center, shadow: true)
    }

    private func creatorHeading(_ ui: UIBatch, _ text: String, x: Float, y: inout Float) {
        ui.text(text.uppercased(), x, y, size: 15, color: float4(1, 1, 1, 0.55))
        y += 24
    }

    private func creatorStart(_ ui: UIBatch, x: Float, y: inout Float, w: Float) {
        creatorHeading(ui, "Start from a face", x: x, y: &y)
        let presets = CharacterLook.presets
        let cw = (w - 8) / 2
        for (i, p) in presets.enumerated() {
            let bx = x + Float(i % 2) * (cw + 8), by = y + Float(i / 2) * 50
            if button(ui, p.0.uppercased(), x: bx, y: by, w: cw, h: 42, size: 18) {
                let team = creatorLook.team
                creatorLook = p.1
                creatorLook.team = team
            }
        }
        y += Float((presets.count + 1) / 2) * 50 + 18
        let lines = [
            "Pick a face to start from, or RANDOM for someone new.",
            "Then shape the face and body, choose hair, skin and eyes,",
            "and in KIT the side you fight for and what's on your head.",
            "Everyone in a match sees your soldier as you made them.",
        ]
        for l in lines {
            ui.text(l, x, y, size: 16, color: float4(1, 1, 1, 0.75))
            y += 24
        }
    }

    private func creatorFace(_ ui: UIBatch, _ kit: CustomKit, x: Float, y: inout Float, w: Float) {
        let sections = GameView.faceSections
        let sw = (w + 6) / Float(sections.count)
        for (i, name) in sections.enumerated() where button(ui, name.uppercased(), x: x + Float(i) * sw, y: y, w: sw - 6, h: 34,
                                                             selected: i == creatorSection, size: 13) {
            creatorSection = i
        }
        y += 54
        let section = sections[Swift.min(creatorSection, sections.count - 1)]
        for s in kit.sliders where s.section == section {
            lookSlider(ui, s.id, s.name, x: x, y: y, w: w)
            y += 46
        }
        y += 8
        if button(ui, "RESET \(section.uppercased())", x: x, y: y, w: 220, h: 36, size: 15) {
            for s in kit.sliders where s.section == section { creatorLook[s.id] = 0 }
        }
    }

    private func creatorBody(_ ui: UIBatch, _ kit: CustomKit, x: Float, y: inout Float, w: Float) {
        for section in ["Body", "Heritage"] {
            creatorHeading(ui, section, x: x, y: &y)
            for s in kit.sliders where s.section == section {
                lookSlider(ui, s.id, s.name, x: x, y: y, w: w)
                y += 46
            }
            y += 10
        }
        ui.text("Every soldier is as easy to hit as any other:", x, y, size: 15, color: float4(1, 1, 1, 0.6))
        ui.text("shape changes how you look, never where a shot lands.", x, y + 21, size: 15, color: float4(1, 1, 1, 0.6))
    }

    private func creatorHair(_ ui: UIBatch, _ kit: CustomKit, x: Float, y: inout Float, w: Float) {
        if let i = choiceRow(ui, "Hair", kit.hairNames, selected: creatorLook.hair, x: x, y: &y, w: w, columns: 3) { creatorLook.hair = i }
        let bare = creatorLook.headgear == .bare
        if let i = choiceRow(ui, bare ? "Longer hair" : "Longer hair (bareheaded only: see KIT)", ["None"] + kit.hairCutNames,
                             selected: creatorLook.hairCut + 1, x: x, y: &y, w: w, columns: 3) {
            creatorLook.hairCut = i - 1
            if i > 0 { creatorLook.headgear = .bare }
        }
        if let i = choiceRow(ui, "Beard", kit.beardNames, selected: creatorLook.beard, x: x, y: &y, w: w, columns: 3) { creatorLook.beard = i }
        let colors = CharacterLook.hairColors
        if let i = swatches(ui, "Colour", colors.map { display($0.color * 3.2) }, names: colors.map(\.name), selected: creatorLook.hairColor,
                            x: x, y: &y, w: w, columns: 10) {
            creatorLook.hairColor = i
        }
    }

    private func creatorSkin(_ ui: UIBatch, _ kit: CustomKit, x: Float, y: inout Float, w: Float) {
        let tones = CharacterLook.tones
        let shown = tones.map { t in display(kit.skinMeans[Swift.min(t.base, kit.skinMeans.count - 1)] * t.tint * 1.1) }
        if let i = swatches(ui, "Skin", shown, names: tones.map(\.name), selected: creatorLook.skin, x: x, y: &y, w: w, columns: 6) {
            creatorLook.skin = i
        }
        y += 6
        if let i = choiceRow(ui, "Eyes", kit.eyeNames, selected: creatorLook.eyes, x: x, y: &y, w: w, columns: 4) { creatorLook.eyes = i }
    }

    private func creatorKit(_ ui: UIBatch, x: Float, y: inout Float, w: Float) {
        creatorHeading(ui, "Your side", x: x, y: &y)
        let cw = (w - 8) / 2
        for (i, team) in [Team.attackers, .defenders].enumerated() {
            let bx = x + Float(i) * (cw + 8)
            if button(ui, team.name, x: bx, y: y, w: cw, h: 46, selected: creatorLook.team == team, size: 19) { creatorLook.team = team }
            ui.rect(bx, y + 42, cw, 4, team.color)
        }
        y += 60
        ui.text("You fight for the side you choose, in its colours.", x, y, size: 15, color: float4(1, 1, 1, 0.6))
        y += 34
        let gear = CharacterLook.Headgear.allCases
        if let i = choiceRow(ui, "On your head", gear.map(\.name), selected: creatorLook.headgear.rawValue, x: x, y: &y, w: w, columns: 1) {
            creatorLook.headgear = gear[i]
            if gear[i] != .bare { creatorLook.hairCut = -1 }
        }
    }

    /// A slider for one of the look's sliders: drag the track, or step it with the buttons beside it.
    private func lookSlider(_ ui: UIBatch, _ id: String, _ label: String, x: Float, y: Float, w: Float) {
        let oneWay = CharacterLook.oneWay.contains(id)
        let lo: Float = oneWay ? 0 : -1
        let m = mouseUI * ui.size
        ui.text(label, x, y, size: 17, color: float4(1, 1, 1, 0.88))
        let tx = x + 150, tw = w - 150 - 76, ty = y + 9, th: Float = 6
        let over = m.x >= tx - 10 && m.x <= tx + tw + 10 && m.y >= ty - 14 && m.y <= ty + th + 14
        if clicked && over { creatorSlider = id }
        if creatorSlider == id {
            if mouseHeld {
                creatorLook[id] = lo + (1 - lo) * saturate((m.x - tx) / tw)
            } else {
                creatorSlider = nil
            }
        }
        let v = creatorLook[id]
        let t = (v - lo) / (1 - lo)
        ui.rect(tx, ty, tw, th, float4(1, 1, 1, 0.14))
        if !oneWay { ui.rect(tx + tw * 0.5 - 1, ty - 5, 2, th + 10, float4(1, 1, 1, 0.4)) }
        let from = oneWay ? tx : tx + tw * 0.5, to = tx + tw * t
        ui.rect(Swift.min(from, to), ty, abs(to - from), th, MenuPalette.water)
        ui.rect(to - 6, ty - 7, 12, th + 14, creatorSlider == id || over ? float4(1, 1, 1, 1) : float4(0.85, 0.85, 0.85, 1))
        if button(ui, "-", x: tx + tw + 16, y: y - 3, w: 28, h: 28, size: 18) { creatorLook[id] = v - 0.1 }
        if button(ui, "+", x: tx + tw + 48, y: y - 3, w: 28, h: 28, size: 18) { creatorLook[id] = v + 0.1 }
    }

    /// A row of named choices; returns the one picked this frame.
    private func choiceRow(_ ui: UIBatch, _ title: String, _ names: [String], selected: Int, x: Float, y: inout Float, w: Float,
                           columns: Int) -> Int? {
        creatorHeading(ui, title, x: x, y: &y)
        var picked: Int?
        let cw = (w - Float(columns - 1) * 6) / Float(columns)
        for (i, n) in names.enumerated() {
            let bx = x + Float(i % columns) * (cw + 6), by = y + Float(i / columns) * 42
            if button(ui, n.uppercased(), x: bx, y: by, w: cw, h: 36, selected: i == selected, size: 15) { picked = i }
        }
        y += Float((names.count + columns - 1) / columns) * 42 + 14
        return picked
    }

    /// A row of colours to pick from, the one under the pointer or chosen named below.
    private func swatches(_ ui: UIBatch, _ title: String, _ colors: [float4], names: [String], selected: Int, x: Float, y: inout Float,
                          w: Float, columns: Int) -> Int? {
        creatorHeading(ui, title, x: x, y: &y)
        let m = mouseUI * ui.size
        let gap: Float = 8
        let size = Swift.min(54, (w - Float(columns - 1) * gap) / Float(columns))
        var picked: Int?
        var named = names.indices.contains(selected) ? names[selected] : ""
        for (i, c) in colors.enumerated() {
            let bx = x + Float(i % columns) * (size + gap), by = y + Float(i / columns) * (size + gap)
            let hover = m.x >= bx && m.x <= bx + size && m.y >= by && m.y <= by + size
            let focused = usingController && menuItems.count == focus
            menuItems.append(float4(bx, by, size, size))
            if hover || focused { named = names[i] }
            ui.rect(bx, by, size, size, c)
            if i == selected { ui.frame(bx - 3, by - 3, size + 6, size + 6, 3, float4(0.95, 0.65, 0.2, 1)) }
            if focused || (hover && !usingController) { ui.frame(bx - 1, by - 1, size + 2, size + 2, 2, float4(1, 1, 1, 0.9)) }
            if (hover && clicked) || (focused && padActivate) { picked = i }
        }
        y += Float((colors.count + columns - 1) / columns) * (size + gap) + 4
        ui.text(named, x, y, size: 16, color: float4(1, 1, 1, 0.8))
        y += 30
        return picked
    }

    /// A linear colour as the screen shows it.
    private func display(_ c: float3) -> float4 {
        func srgb(_ v: Float) -> Float { v <= 0.0031308 ? v * 12.92 : 1.055 * pow(Swift.min(v, 1), 1 / 2.4) - 0.055 }
        return float4(srgb(c.x), srgb(c.y), srgb(c.z), 1)
    }
}

// MARK: the character screen

extension GameView {
    /// One place in the row of characters.
    private enum CharacterEntry {
        /// A soldier made on this Mac: picking one plays as them.
        case soldier(SoldierProfile)
        /// A place to make another.
        case newSoldier
        /// One of the roster: picking one puts it on the soldier being played.
        case stock(PlayableCharacter)
    }

    /// The player's soldiers, then a place to make a new one, then the roster.
    private var characterEntries: [CharacterEntry] {
        profiles.soldiers.map { .soldier($0) } + [.newSoldier] + CharacterRoster.all.map { .stock($0) }
    }

    /// Where a roster character is in the row.
    private func stockEntryIndex(_ id: String) -> Int? {
        CharacterRoster.all.firstIndex { $0.id == id }.map { profiles.soldiers.count + 1 + $0 }
    }

    private func clampSoldierPage() {
        soldierPage = Swift.min(Swift.max(soldierPage, 0), Swift.max(0, characterEntries.count - 3))
    }

    /// What stands in each of the three places: the characters in view, nothing over the new soldier's place.
    private func soldierPlaces() -> [(character: String, bandanas: UInt8)?] {
        clampSoldierPage()
        let entries = characterEntries
        return (0..<3).map { j in
            let k = soldierPage + j
            guard k < entries.count else { return nil }
            switch entries[k] {
            case .soldier(let p): return (p.wearing, p.career.bandanaMask)
            case .newSoldier: return nil
            case .stock(let c): return (c.id, career.bandanaMask)
            }
        }
    }

    private func openSoldiers(from: Screen) {
        returnTo = from
        // The row starts with the soldier being played in the middle where it can.
        soldierPage = profiles.index - 1
        clampSoldierPage()
        soldierRecordOpen = false
        soldierDeleteAsked = nil
        bandanaAsked = nil
        screen = .soldiers
    }

    /// Plays as another soldier: their career, finishes and name from now, in what they last wore.
    private func switchSoldier(to id: String) {
        guard id != profiles.current, profiles.soldiers.contains(where: { $0.id == id }) else { return }
        if editingName { finishNaming() }
        soldierDeleteAsked = nil
        bandanaAsked = nil
        profiles.current = id
        applyCareer()
        let wear = CharacterRoster.character(id: profiles.active.wearing) ?? CharacterRoster.fallback
        choose(teamOpen(wear.team) ? wear : character)
        saveProfiles()
        netHost?.hostName = playerName
        netClient?.name = playerName
        audio.handle(.pickup)
    }

    private func deleteSoldier(_ id: String) {
        guard profiles.soldiers.count > 1, let i = profiles.soldiers.firstIndex(where: { $0.id == id }) else { return }
        let wasPlaying = id == profiles.current
        profiles.soldiers.remove(at: i)
        if wasPlaying {
            let next = profiles.soldiers[Swift.min(i, profiles.soldiers.count - 1)].id
            profiles.current = ""
            switchSoldier(to: next)
        }
        saveProfiles()
        clampSoldierPage()
    }

    private static let gold = float4(1, 0.8, 0.45, 1)

    private func drawSoldiers(_ ui: UIBatch) {
        let W = ui.size.x, H = ui.size.y
        let m = mouseUI * ui.size
        clampSoldierPage()
        ui.text("CHOOSE YOUR CHARACTER", W * 0.5, H * 0.035, size: 44, align: .center, shadow: true)
        ui.text("Your soldiers keep their own level, gun finishes, record and badges. Any character can be worn by the one you play as.",
                W * 0.5, H * 0.035 + 56, size: 17, color: float4(1, 1, 1, 0.8), align: .center, shadow: true)
        let entries = characterEntries
        // No wider than the figures are apart (fixed in the scene), so the cards never overlap on a wide screen.
        let cardW = Swift.min(W * 0.165, H * 0.29), cardH: Float = 204
        let by = H - 66, rowY = by - 58
        let top = Swift.min(H * 0.64, rowY - 36 - cardH)
        soldierCards.removeAll()
        for j in 0..<3 {
            let k = soldierPage + j
            guard k < entries.count else { continue }
            let cx = presenter.showcaseScreenX(j) * W, x = cx - cardW * 0.5
            soldierCards.append((x, top, cardW, cardH))
            // The figure above a card is part of the target, as in the line-up.
            let over = !soldierRecordOpen && m.x >= x && m.x <= x + cardW && m.y >= H * 0.14 && m.y <= top + cardH
            switch entries[k] {
            case .soldier(let p):
                drawSoldierCard(ui, p, x: x, y: top, w: cardW, h: cardH, over: over)
                if over && clicked {
                    if p.id != profiles.current {
                        switchSoldier(to: p.id)
                    } else if let look = madeLook, character.id != look.id, teamOpen(look.team) {
                        // The soldier being played, in something else: back into their own look.
                        choose(CharacterRoster.made(look))
                    }
                }
            case .newSoldier:
                ui.rect(x, top, cardW, cardH, over ? float4(0.16, 0.17, 0.19, 0.92) : float4(0.04, 0.05, 0.06, 0.7))
                ui.frame(x, top, cardW, cardH, 2, float4(1, 1, 1, over ? 0.7 : 0.35))
                ui.text("+", cx, top + 22, size: 64, color: GameView.gold, align: .center)
                ui.text("NEW SOLDIER", cx, top + 104, size: 26, align: .center)
                ui.text("Their own level, finishes,", cx, top + 142, size: 15, color: float4(1, 1, 1, 0.7), align: .center)
                ui.text("record and badges", cx, top + 162, size: 15, color: float4(1, 1, 1, 0.7), align: .center)
                if over && clicked { openCreator(newSoldier: true) }
            case .stock(let c):
                let open = teamOpen(c.team)
                drawStockCard(ui, c, x: x, y: top, w: cardW, h: cardH, over: over, open: open)
                if over && clicked && open && c.id != character.id {
                    if editingName { finishNaming() }
                    choose(c)
                }
            }
        }
        // Scrolling, a character at a time.
        let leftX = presenter.showcaseScreenX(0) * W - cardW * 0.5, rightX = presenter.showcaseScreenX(2) * W + cardW * 0.5
        if soldierPage > 0, !soldierRecordOpen, button(ui, "<", x: leftX - 72, y: top + 62, w: 58, h: 80, size: 40) { soldierPage -= 1 }
        if soldierPage + 3 < entries.count, !soldierRecordOpen, button(ui, ">", x: rightX + 14, y: top + 62, w: 58, h: 80, size: 40) { soldierPage += 1 }
        let count = profiles.soldiers.count
        ui.text("\(count) SOLDIER\(count == 1 ? "" : "S") OF YOURS, \(CharacterRoster.all.count) TO WEAR   \(soldierPage + 1)-\(Swift.min(soldierPage + 3, entries.count)) OF \(entries.count)   < > TO SCROLL",
                W * 0.5, top + cardH + 8, size: 15, color: float4(1, 1, 1, 0.7), align: .center, shadow: true)

        if soldierRecordOpen {
            drawSoldierRecord(ui, profiles.active)
            return
        }
        // What can be done with the soldier being played.
        let p = profiles.active
        let asking = soldierDeleteAsked == p.id
        var actions: [(label: String, w: Float, selected: Bool, run: () -> Void)] = [
            (p.look == nil ? "MAKE A LOOK" : "EDIT LOOK", 180, false, { [unowned self] in self.openCreator() }),
            (editingName ? "DONE NAMING" : "RENAME", 170, false, { [unowned self] in
                if self.editingName { self.finishNaming() } else { self.startNaming() }
            }),
            ("RECORD AND BADGES", 240, false, { [unowned self] in
                if self.editingName { self.finishNaming() }
                self.soldierRecordOpen = true
            }),
        ]
        if count > 1 {
            actions.append((asking ? "SURE? DELETE \(p.name.uppercased())" : "DELETE", asking ? 330 : 140, false, { [unowned self] in
                if asking { self.deleteSoldier(p.id) } else { self.soldierDeleteAsked = p.id }
            }))
        }
        if !asking { soldierDeleteAsked = nil }
        // A red bandana to give, for each time at level 100: to the roster character being worn, for good. Asked twice.
        if career.bandanasToGive > 0, !character.isMade {
            let has = career.bandanas.contains(character.id)
            let giving = bandanaAsked == character.id
            if !giving { bandanaAsked = nil }
            let name = character.name.uppercased()
            actions.append((has ? "\(name) HAS A BANDANA" : giving ? "SURE? IT STAYS WITH \(name)" : "GIVE \(name) THE RED BANDANA", 340, !has, { [unowned self] in
                guard !has else { return }
                if giving {
                    self.career.giveBandana(to: self.character.id)
                    self.bandanaAsked = nil
                    self.saveCareer()
                    self.applyCareer()
                    self.audio.handle(.roundWin)
                } else {
                    self.bandanaAsked = self.character.id
                }
            }))
        }
        let gap: Float = 10
        var x = W * 0.5 - (actions.map(\.w).reduce(0, +) + gap * Float(actions.count - 1)) * 0.5
        for a in actions {
            if button(ui, a.label, x: x, y: rowY, w: a.w, h: 44, selected: a.selected, size: 17) { a.run() }
            x += a.w + gap
        }
        let bw: Float = 190
        backButton = (W * 0.5 - bw - 8, by, bw, 48)
        if character.isMade {
            ui.text("WEARING \(savedName.isEmpty ? "YOUR" : savedName.uppercased() + "'S") OWN LOOK", 36, by + 14, size: 16, color: character.team.color, shadow: true)
        } else {
            ui.text("WEARING \(character.name.uppercased()), \(character.team.name)", 36, by + 14, size: 16, color: character.team.color, shadow: true)
        }
        if returnTo == .menu {
            if button(ui, "BACK", x: W * 0.5 - bw - 8, y: by, w: bw, h: 48, size: 22) { handleEscape() }
            if button(ui, "PLAY", x: W * 0.5 + 8, y: by, w: bw, h: 48, selected: true, size: 24) {
                if editingName { finishNaming() }
                openSoloLobby()
            }
        } else {
            if button(ui, "DONE", x: W * 0.5 - bw * 0.5, y: by, w: bw, h: 48, selected: true, size: 24) { handleEscape() }
        }
    }

    /// A roster character's card: name, role and side, highlighted while the soldier being played wears it.
    private func drawStockCard(_ ui: UIBatch, _ c: PlayableCharacter, x: Float, y top: Float, w: Float, h: Float, over: Bool, open: Bool) {
        let cx = x + w * 0.5
        let worn = c.id == character.id
        let tc = c.team.color
        ui.rect(x, top, w, h, worn ? float4(tc.x * 0.3, tc.y * 0.3, tc.z * 0.3, 0.92) : over ? float4(0.16, 0.17, 0.19, 0.92) : float4(0.04, 0.05, 0.06, 0.82))
        if worn { ui.frame(x, top, w, h, 3, tc) }
        ui.rect(x, top, w, 5, tc)
        ui.text(c.name.uppercased(), cx, top + 12, size: 30, align: .center)
        ui.text(c.role, cx, top + 50, size: 18, color: tc, align: .center)
        ui.text(c.team.name, cx, top + 78, size: 14, color: float4(tc.x, tc.y, tc.z, 0.8), align: .center)
        ui.text(c.blurb, cx, top + 106, size: Swift.min(15, w / 15), color: float4(1, 1, 1, 0.78), align: .center)
        if career.bandanas.contains(c.id) {
            ui.text("RED BANDANA", cx, top + 136, size: 15, color: float4(1, 0.3, 0.25, 1), align: .center)
        }
        let tag = !open ? "TEAM FULL" : worn ? "\(savedName.isEmpty ? "YOU ARE" : savedName.uppercased() + " IS") WEARING THIS" : "CLICK TO WEAR"
        let tagSize = Swift.min(14, 14 * (w - 16) / Swift.max(ui.measure(tag, size: 14), 1))
        ui.text(tag, cx, top + 172, size: tagSize, color: !open ? float4(1, 0.5, 0.4, 1) : worn ? tc : float4(1, 1, 1, 0.5), align: .center)
    }

    /// A soldier's card: name, level, side, best badges and a few numbers.
    private func drawSoldierCard(_ ui: UIBatch, _ p: SoldierProfile, x: Float, y top: Float, w: Float, h: Float, over: Bool) {
        let cx = x + w * 0.5
        let active = p.id == profiles.current
        let team = CharacterRoster.character(id: p.wearing)?.team ?? .attackers
        let tc = team.color
        ui.rect(x, top, w, h, active ? float4(tc.x * 0.42, tc.y * 0.42, tc.z * 0.42, 0.95) : over ? float4(0.16, 0.17, 0.19, 0.92) : float4(0.04, 0.05, 0.06, 0.85))
        if active { ui.frame(x, top, w, h, 3, tc) }
        ui.rect(x, top, w, 5, tc)
        let typing = active && editingName
        let name = typing ? p.name + (Int(CACurrentMediaTime() * 2) % 2 == 0 ? "|" : " ") : (p.name.isEmpty ? "PLAYER" : p.name.uppercased())
        let size = Swift.min(30, 30 * (w - 24) / Swift.max(ui.measure(name, size: 30), 1))
        ui.text(name, cx, top + 12 + (30 - size) * 0.5, size: size, align: .center)
        ui.text("\(Career.label(p.career.rank))   \(team.name)", cx, top + 50, size: 16, color: GameView.gold, align: .center)
        // The hardest badges earned, as chips in their tier's colour.
        let earned = p.earnedBadges
        let chipSize: Float = 13
        var chips = Array(earned.prefix(3))
        func width(_ b: Badge) -> Float { ui.measure(b.name, size: chipSize) + 14 }
        while chips.count > 1 && chips.map(width).reduce(0, +) + Float(chips.count) * 6 + 30 > w - 12 { chips.removeLast() }
        let more = earned.count - chips.count
        if chips.isEmpty {
            ui.text("NO BADGES YET", cx, top + 82, size: 14, color: float4(1, 1, 1, 0.45), align: .center)
        } else {
            let moreText = more > 0 ? "+\(more)" : ""
            let total = chips.map(width).reduce(0, +) + Float(chips.count - 1) * 6 + (more > 0 ? ui.measure(moreText, size: 14) + 8 : 0)
            var bx = cx - total * 0.5
            for b in chips {
                let c = b.tier.color
                ui.rect(bx, top + 78, width(b), 24, float4(c.x, c.y, c.z, 0.92))
                ui.text(b.name, bx + width(b) * 0.5, top + 82, size: chipSize, color: float4(0.04, 0.04, 0.05, 1), align: .center)
                bx += width(b) + 6
            }
            if more > 0 { ui.text(moreText, bx + 2, top + 81, size: 14, color: float4(1, 1, 1, 0.75)) }
        }
        let charge = p.record(.charge), royale = p.record(.royale)
        ui.text("CHARGE K/D \(ModeRecord.kdText(charge.kd))", cx, top + 114, size: 16, align: .center)
        ui.text("ROYALE WINS \(royale.wins)   BEST \(royale.bestKills) KILLS", cx, top + 138, size: 14, color: float4(1, 1, 1, 0.7), align: .center)
        let tag = typing ? "TYPE A NAME, THEN RETURN" : active ? "PLAYING" : "CLICK TO PLAY AS"
        ui.text(tag, cx, top + 172, size: 14, color: active ? tc : float4(1, 1, 1, 0.5), align: .center)
    }

    /// Everything a soldier has done in each game type, and every badge there is, the ones not yet earned dimmed.
    private func drawSoldierRecord(_ ui: UIBatch, _ p: SoldierProfile) {
        let W = ui.size.x, H = ui.size.y
        let px = W * 0.06, py = H * 0.1, pw = W * 0.88, ph = H * 0.8
        ui.rect(0, 0, W, H, float4(0, 0, 0, 0.45))
        ui.rect(px, py, pw, ph, float4(0.03, 0.035, 0.045, 0.96))
        ui.rect(px, py, pw, 4, GameView.gold)
        ui.text("\(p.name.isEmpty ? "PLAYER" : p.name.uppercased())   \(Career.label(p.career.rank))", px + 28, py + 18, size: 34)
        ui.text("\(p.earnedBadges.count) OF \(Badge.all.count) BADGES", px + pw - 28, py + 26, size: 18, color: GameView.gold, align: .right)
        let colW = (pw - 56) / 3
        for (c, mode) in RecordMode.allCases.enumerated() {
            let x = px + 28 + Float(c) * colW
            var y = py + 76
            let r = p.record(mode)
            ui.text(mode.title, x, y, size: 22, color: GameView.gold)
            y += 34
            var lines: [(String, String)]
            switch mode {
            case .royale:
                lines = [("WINS", "\(r.wins) OF \(r.matches)"), ("TOP TEN", "\(r.topTen)"), ("KILLS", "\(r.kills)"),
                         ("K/D", ModeRecord.kdText(r.kd)), ("MOST KILLS", "\(r.bestKills)"), ("MOST DAMAGE", "\(Int(r.bestDamage))")]
            case .charge:
                lines = [("K/D", ModeRecord.kdText(r.kd)), ("KILLS / DEATHS", "\(r.kills) / \(r.deaths)"), ("HEADSHOTS", "\(r.headshots)"),
                         ("ROUNDS WON", "\(r.roundsWon) OF \(r.rounds)"), ("MATCHES WON", "\(r.wins) OF \(r.matches)"),
                         ("PLANTS / DEFUSES", "\(r.plants) / \(r.defuses)")]
            case .territory:
                lines = [("K/D", ModeRecord.kdText(r.kd)), ("KILLS / DEATHS", "\(r.kills) / \(r.deaths)"), ("MATCHES WON", "\(r.wins) OF \(r.matches)"),
                         ("AREAS TAKEN", "\(r.captures)"), ("MOST KILLS", "\(r.bestKills)"), ("HEADSHOTS", "\(r.headshots)")]
            }
            for (label, value) in lines {
                ui.text(label, x, y, size: 16, color: float4(1, 1, 1, 0.65))
                ui.text(value, x + colW - 36, y, size: 16, align: .right)
                y += 24
            }
            y += 14
            let rowH = Swift.min(46, (py + ph - 70 - y) / 8)
            for b in Badge.badges(mode) {
                let n = p.badges[b.id, default: 0]
                let c = b.tier.color
                let a: Float = n > 0 ? 1 : 0.3
                ui.rect(x, y + 2, 6, rowH - 8, float4(c.x, c.y, c.z, a))
                ui.text(b.name, x + 14, y, size: 17, color: float4(c.x, c.y, c.z, a))
                ui.text(b.tier.title, x + 14 + ui.measure(b.name, size: 17) + 10, y + 3, size: 12, color: float4(c.x, c.y, c.z, 0.7 * a))
                if n > 1 { ui.text("x\(n)", x + colW - 36, y, size: 17, align: .right) }
                ui.text(b.how, x + 14, y + 20, size: 13, color: float4(1, 1, 1, 0.65 * a + 0.1))
                y += rowH
            }
        }
        if button(ui, "CLOSE", x: W * 0.5 - 95, y: py + ph - 60, w: 190, h: 44, selected: true, size: 20) { soldierRecordOpen = false }
    }
}

// MARK: the controls test

extension GameView {
    /// `--controls-test DIR`: the controls without a window. A simulated controller stands in for any real one (which
    /// is never read or shaken), and nothing is saved: the player's own settings are checked untouched at the end.
    /// Choosing the input in the lobby; only it playing the match; the controller's held buttons; the match waiting for an
    /// unplugged controller; aim assist only on the controller; aimed turning matched to the zoom; vibration; binding a
    /// hold; and pictures of the lobby, the settings and the pause menu.
    func controlsTest(directory: String) -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { failures += 1 }
        }
        let defaults = UserDefaults.standard
        let savedControls = defaults.data(forKey: "controlSettings")
        let savedMouse = defaults.object(forKey: GameView.sensitivityKey) as? Float
        selfTesting = true
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        offscreenSize = CGSize(width: UIAudit.pixels(1920, 1080).w, height: UIAudit.pixels(1920, 1080).h)
        fixedFrameTime = 1 / 60
        controls = ControlSettings()
        sensitivity = 0.0021
        controller.simulated = PadState()
        // An attacker, to carry the charge (not saved: the soldier they wear is the profile's).
        character = CharacterRoster.all.first { $0.team == .attackers } ?? character
        settings = MatchSettings()
        settings.map = .saltline
        loadMap(.saltline)
        game.settings = settings
        audio.muted = true

        func frame(_ n: Int = 1) { for _ in 0..<n { draw(in: self) } }
        func shot(_ name: String) {
            buttonRects.removeAll()
            frame(2)
            renderer.savePNG(to: "\(directory)/\(name).png")
            print("picture: \(name).png")
        }
        func key(_ code: Int, down: Bool) {
            guard let e = NSEvent.keyEvent(with: down ? .keyDown : .keyUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                                           characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: UInt16(code)) else { return }
            injecting = true
            if down { keyDown(with: e) } else { keyUp(with: e) }
            injecting = false
        }
        func mouseMove(_ dx: Double) {
            guard let cg = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: .zero, mouseButton: .left) else { return }
            cg.setDoubleValueField(.mouseEventDeltaX, value: dx)
            guard let e = NSEvent(cgEvent: cg) else { return }
            injecting = true
            mouseMoved(with: e)
            injecting = false
        }
        func pad(_ pressed: Set<PadButton> = [], move: float2 = .zero, look: float2 = .zero) {
            controller.simulated = PadState(pressed: pressed, move: move, look: look)
        }
        /// A quiet live round, the bots parked well away, the player with a rifle in the open.
        func quietRound() -> Soldier {
            game.phase = .live
            game.phaseTime = 0
            for s in game.soldiers where !s.isPlayer {
                s.brain = nil
                s.pos = float3(s.team == .attackers ? -40 : 40, 0, 35)
                s.vel = .zero
            }
            let p = game.player!
            p.alive = true
            p.health = 100
            p.pos = float3(0, 0, 28)
            p.vel = .zero
            p.yaw = 0
            p.pitch = 0
            p.give(.rifle)
            p.drawT = 0
            p.reloadT = 0
            p.scoped = false
            p.adsT = 0
            return p
        }
        func start(_ device: InputDevice) -> Soldier {
            screen = .lobby
            pickInput(device)
            startFromLobby()
            frame(2)
            return quietRound()
        }

        // The lobby --------------------------------------------------------------------------------------
        openSoloLobby()
        frame(2)
        check("before anything is picked, a test plays on the keyboard and mouse", chosenInput == .keyboardMouse)
        pickInput(.controller)
        check("the lobby offers the controller and the keyboard and mouse", buttonRects["CONTROLLER"] != nil && buttonRects["KEYBOARD & MOUSE"] != nil)
        shot("lobby_input_controller")
        controller.simulatedUnplugged = true
        startFromLobby()
        check("with the controller picked and none connected, the match doesn't start", screen == .lobby && !lobbyNotice.isEmpty, lobbyNotice)
        shot("lobby_input_unplugged")
        controller.simulatedUnplugged = false
        lobbyNotice = ""
        // Online, everyone's input on the list (a room to look at).
        let h = NetHost(game: game, hostName: "Gavin", hostCharacter: character.id)
        h.start(port: 0, advertise: false)
        netHost = h
        lobbyPreview = [.init(name: "Gavin", characterId: "rook", isHost: true, level: 12, squad: 1, input: 1),
                        .init(name: "Spencer", characterId: "hale", isHost: false, level: 30, squad: 1, input: 1),
                        .init(name: "Alex", characterId: "kade", isHost: false, level: 4, input: 0),
                        .init(name: "Sam", characterId: "mina", isHost: false, level: 9, squad: 2, input: 0)]
        shot("lobby_online_inputs_charge")
        pickKind(.royale)
        settings.royaleSquadSize = 3
        shot("lobby_online_inputs_royale")
        check("the host's own input goes out to the others", h.hostInput == 1 && h.lobbyPlayers.first?.input == 1)
        h.stop()
        netHost = nil
        lobbyPreview = nil
        pickKind(.charge)
        pickMap(.map(.saltline))
        frame(2)

        // A match on the controller ------------------------------------------------------------------------
        var p = start(.controller)
        check("the match starts, played on the controller", screen == .playing && padPlays && usingController)
        check("and what it was played with is kept for next time", controls.playWith == .controller)
        var yaw0 = p.yaw
        mouseMove(40)
        frame(2)
        check("the mouse doesn't turn a controller match", abs(wrapAngle(p.yaw - yaw0)) < 1e-5 && mouseDelta == .zero, "\(p.yaw - yaw0)")
        let pos0 = p.pos
        key(kVK_ANSI_W, down: true)
        frame(20)
        key(kVK_ANSI_W, down: false)
        check("nor does the keyboard move them", length(p.pos - pos0) < 0.05 && !held.contains(kVK_ANSI_W), String(format: "%.2f m", length(p.pos - pos0)))
        pad(look: float2(0.6, 0))
        frame(6)
        pad()
        check("the right stick turns them", abs(wrapAngle(p.yaw - yaw0)) > 0.01, "\(p.yaw - yaw0)")
        check("prompts name controller buttons", hud.inputName(.reload) == "X" && hud.inputName(.drop) == "Hold X")
        check("Use has no button of its own: its prompts name X, which it shares with Reload", controls.pad["use"] == nil && controls.padCode(.use) == InputCode.pad(.x) && hud.inputName(.use) == "X")
        // X: a tap reloads, a hold drops the gun.
        p.mag[p.slot] = 3
        pad([.x])
        frame(4)
        pad()
        frame(2)
        check("X tapped reloads", p.reloadT > 0 && p.hasPrimary, "reload \(p.reloadT)")
        p.reloadT = 0
        p.mag[p.slot] = 30
        let guns = game.worldWeapons.count
        pad([.x])
        frame(Int(ControllerHolds.time * 60) + 4)
        pad()
        frame(3)
        check("X held drops the gun instead", game.worldWeapons.count == guns + 1 && !p.hasPrimary, "\(guns) -> \(game.worldWeapons.count)")
        // X again, the gun on the ground in front of them: it picks it up rather than reloading (Apex's way).
        frame(40)
        let facing = game.lookingAtWeapon(p) != nil
        pad([.x])
        frame(4)
        pad()
        frame(3)
        check("X with a gun in front picks it up instead of reloading", facing && p.hasPrimary && game.worldWeapons.count == guns && p.reloadT <= 0,
              "looking at it \(facing), \(game.worldWeapons.count) on the ground")
        // Y: tapped, the other gun; tapped twice quickly, the knife.
        // (A pistol as well, the sidearm last in hand before the rifle: the swap's way back.)
        p = quietRound()
        p.hasSidearm = true
        slotRequest = 1
        frame(15)
        slotRequest = 0
        frame(20)
        let before = (slot: p.slot, knife: p.holdingKnife)
        pad([.y])
        frame(3)
        pad()
        frame(Int(ControllerHolds.doubleTap * 60) + 10)
        check("Y tapped swaps to the other gun", p.slot == 1 && before.slot == 0 && !p.holdingKnife, "slot \(before.slot) -> \(p.slot)")
        check("prompts say the knife is a double tap of Y", hud.inputName(.knife) == "Double-tap Y", hud.inputName(.knife))
        let swapped = p.slot
        pad([.y])
        frame(3)
        pad()
        frame(3)
        pad([.y])
        frame(3)
        pad()
        frame(20)
        check("Y tapped twice takes out the knife", p.holdingKnife, "slot \(swapped) -> \(p.slot), knife \(p.holdingKnife)")
        pad([.y])
        frame(3)
        pad()
        frame(Int(ControllerHolds.doubleTap * 60) + 10)
        check("and a tap from the knife goes back to a gun", !p.holdingKnife)
        p = quietRound()
        // View held: the scoreboard (tapped, the inventory).
        pad([.view])
        frame(Int(ControllerHolds.time * 60) + 4)
        check("View held shows the scoreboard", hud.showScoreboard && !hud.showBuy)
        pad()
        frame(2)
        check("and letting go hides it, without opening the inventory as a tap would", !hud.showScoreboard && !hud.showBuy)
        // RB pings, as in Apex.
        let pings = game.comms.pings.count
        pad([.rightBumper])
        frame(2)
        pad()
        frame(30)
        check("RB pings", game.comms.pings.count > pings, "\(pings) -> \(game.comms.pings.count)")
        // A PlayStation controller's touchpad pressed down: what Create (View) does, unless it has a row of its own.
        p = quietRound()
        controller.simulatedStyle = .dualSense
        pad([.touchpad])
        frame(2)
        pad()
        frame(3)
        check("the touchpad pressed down opens the inventory, as Create does", teamInventory.isOpen || hud.showBuy)
        check("and is named for what it is", InputCode.label(InputCode.pad(.touchpad)) == "Touchpad")
        teamInventory.close()
        hud.showBuy = false
        controller.simulatedStyle = .xbox
        frame(2)

        // Sprint pressed while aimed brings the sights down, and the sprint follows.
        p = quietRound()
        p.scoped = true
        p.adsT = 1
        pad([.leftStick], move: float2(0, 1))
        frame(3)
        check("sprint pressed while aimed drops the aim", !p.scoped, "scoped \(p.scoped)")
        frame(40)
        check("and they break into a sprint as the sights come down", p.motion.sprinting && p.adsT == 0, "ads \(p.adsT)")
        pad()
        frame(10)
        controls.toggleSprintOn = true
        p.scoped = true
        p.adsT = 1
        pad([.leftStick], move: float2(0, 1))
        frame(3)
        pad(move: float2(0, 1))
        frame(40)
        check("on toggle sprint, one press while aimed: the sights come down and the sprint stays on", !p.scoped && p.motion.sprinting)
        pad()
        frame(10)
        controls.toggleSprintOn = nil

        // Aim on toggle (the default): a press up, a press down. On hold: up while held, down when let go.
        p = quietRound()
        pad([.leftTrigger])
        frame(3)
        pad()
        frame(3)
        check("aim on toggle: a press raises the sights and they stay up", p.scoped)
        pad([.leftTrigger])
        frame(3)
        pad()
        frame(3)
        check("and the next press brings them down", !p.scoped)
        controls.holdAimOn = true
        pad([.leftTrigger])
        frame(3)
        check("aim on hold: holding the aim raises the sights", p.scoped)
        frame(40)
        check("and they stay up while it's held", p.scoped && p.adsT >= 1, "ads \(p.adsT)")
        pad()
        frame(3)
        check("and come down when it's let go", !p.scoped)
        pad([.leftTrigger])
        frame(3)
        pad([.leftTrigger, .leftStick], move: float2(0, 1))
        frame(3)
        check("on hold, sprint pressed with the aim held brings the sights down", !p.scoped)
        pad(move: float2(0, 1))
        frame(3)
        check("and letting go of the aim then doesn't raise them", !p.scoped)
        pad()
        frame(10)
        controls.holdAimOn = nil

        // The buy menu on the controller: the left stick moves a pointer over it, not the soldier, and A buys what it's
        // over; the d-pad puts the pointer away and steps between choices again.
        p = quietRound()
        game.phase = .freeze
        let buyZone = p.team == .attackers ? game.map.attackerBuy : game.map.defenderBuy
        p.pos = float3(buyZone.center.x, 0, buyZone.center.z)
        p.pos.y = game.world.groundHeight(at: p.pos + float3(0, 3, 0))
        p.money = 6400
        p.armor = 0
        hud.showBuy = true
        frame(3)
        check("the buy menu is open to buy in", hud.showBuy && game.canBuy)
        let buyingAt = p.pos
        pad(move: float2(1, 0.4))
        frame(12)
        pad()
        frame(1)
        check("in the buy menu the left stick moves a pointer, not the soldier", padCursor != nil && length(p.pos - buyingAt) < 0.05,
              "pointer \(String(describing: padCursor)), moved \(length(p.pos - buyingAt))")
        if let r = buyCenter.rects["supply 5"] { padCursor = float2(r.x + r.z * 0.6, r.y + r.w * 0.6) }
        frame(2)
        shot("buy_menu_pointer")
        pad([.a])
        frame(2)
        pad()
        frame(2)
        check("A buys what the pointer is over", p.armor >= 100, "armor \(p.armor)")
        pad([.dpadDown])
        frame(2)
        pad()
        frame(2)
        check("the d-pad puts the pointer away", padCursor == nil && hud.showBuy)
        hud.showBuy = false
        game.phase = .live
        frame(2)

        // Charge mode: the charge rides in the inventory, comes out of it into the hands, and the trigger plants it.
        p = quietRound()
        check("the tester is an attacker, to carry the charge", p.team == .attackers)
        p.hasBomb = true
        let site = game.map.siteA
        let spot = float3(site.center.x, site.max.y - 0.2, site.center.z)
        p.pos = float3(spot.x, game.world.groundHeight(at: spot), spot.z)
        p.onGround = true
        frame(5)
        let inSite = game.map.isInSite(p.pos) != nil
        p.mag[p.slot] = 3
        pad([.x])
        frame(4)
        pad()
        frame(3)
        check("in the site with the charge carried, X still reloads: Use doesn't plant", inSite && p.reloadT > 0 && p.plantT == 0 && !game.bombPlanted,
              "in the site \(inSite), reload \(p.reloadT)")
        p.reloadT = 0
        p.mag[p.slot] = 30
        pad([.view])
        frame(3)
        pad()
        frame(3)
        check("View in a team match away from buying opens the inventory, the charge in it", teamInventory.isOpen
              && TeamInventory.cards(for: p).contains { $0.slot == 7 } && !hud.showBuy)
        shot("team_inventory_charge")
        // The same with a PlayStation controller: its own buttons named, the face buttons as their symbols.
        controller.simulatedStyle = .dualSense
        shot("team_inventory_charge_dualsense")
        check("a PlayStation controller is told apart", InputCode.padStyle == .dualSense)
        controller.simulatedStyle = .xbox
        frame(1)
        // The left stick moves a pointer over the cards, not the soldier: over none, A takes nothing; over the charge's,
        // A takes it.
        let invAt = p.pos
        pad(move: float2(0, 1))
        frame(30)
        pad()
        frame(1)
        check("in the inventory the left stick moves a pointer, not the soldier", (padCursor?.y ?? .infinity) < renderer.ui.size.y * 0.3
              && length(p.pos - invAt) < 0.05, "pointer \(String(describing: padCursor))")
        pad([.a])
        frame(2)
        pad()
        frame(2)
        check("with the pointer over no card, A takes nothing", teamInventory.isOpen && p.holding != 7)
        if let r = teamInventory.rects["slot7"] { padCursor = float2(r.x + r.z * 0.5, r.y + r.w * 0.5) }
        frame(1)
        pad([.a])
        frame(3)
        pad()
        frame(Int(Game.chargeDrawTime * 60) + 6)
        check("A takes the charge in hand, the guns put away", !teamInventory.isOpen && p.holding == 7 && p.chargeInHand, "holding \(p.holding)")
        shot("charge_in_hand")
        // Seen by someone else: a teammate with the charge in hand, side on.
        if let mate = game.soldiers.first(where: { $0.team == p.team && !$0.isPlayer }) {
            mate.alive = true
            mate.hasBomb = true
            mate.holdingCharge = true
            mate.pos = p.pos + float3(0.6, 0, -2.6)
            mate.vel = .zero
            mate.yaw = .pi / 2
            mate.pitch = 0
            shot("charge_in_hand_seen")
            mate.hasBomb = false
            mate.holdingCharge = false
            mate.pos = float3(-40, 0, 35)
        }
        check("the prompt names the trigger", hud.inputName(.fire) == "RT")
        pad([.y])
        frame(3)
        pad()
        frame(Int(ControllerHolds.doubleTap * 60) + 10)
        check("Y from the charge goes back to the gun", p.holding == 0 && p.hasBomb, "holding \(p.holding)")
        slotRequest = 7
        frame(Int(Game.chargeDrawTime * 60) + 6)
        pad([.rightTrigger])
        frame(30)
        check("the trigger held plants it", p.plantT > 0 && !game.bombPlanted, String(format: "%.2f s", p.plantT))
        frame(Int(Game.plantDuration * 60))
        pad()
        frame(Int(WeaponDef.def(.rifle).drawTime * 60) + 5)
        check("and once it's down the gun is back in hand", game.bombPlanted && !p.hasBomb && p.holding == 0, "planted \(game.bombPlanted), holding \(p.holding)")
        game.bombPlanted = false
        game.phase = .live
        // Held where there's something to use, X keeps on using (as a revive or a defuse needs) and never reloads.
        p.mag[p.slot] = 3
        p.vel = .zero
        game.spawnWorldWeapon(.smg, mag: 30, reserve: 90, near: p.pos, yaw: 0, droppedBy: 99)
        game.worldWeapons[game.worldWeapons.count - 1].pos = p.pos + float3(-sin(p.yaw), 0, -cos(p.yaw)) * 1.0
        frame(3)
        pad([.x])
        frame(40)
        check("X held where there's something to use keeps using, and doesn't reload", lastPlayerCmd?.use == true && lastPlayerCmd?.reload == false
              && p.reloadT <= 0 && p.primary == .smg, "use \(lastPlayerCmd?.use == true), reload \(p.reloadT)")
        pad()
        frame(3)
        check("let go, the use stops", lastPlayerCmd?.use == false)
        // Hold X with the charge in hand, out of the sites (in one X plants it) and with nothing on the ground in front
        // (which X would pick up), puts it down for a teammate.
        game.worldWeapons.removeAll()
        p.pos = float3(0, game.world.groundHeight(at: float3(0, 3, 28)), 28)
        p.vel = .zero
        p.plantT = 0
        p.hasBomb = true
        slotRequest = 7
        frame(Int(Game.chargeDrawTime * 60) + 6)
        pad([.x])
        frame(Int(ControllerHolds.time * 60) + 4)
        pad()
        frame(10)
        check("X held with the charge in hand puts it down, the gun kept", game.bombDropped && !p.hasBomb && p.hasPrimary && game.map.isInSite(p.pos) == nil,
              "dropped \(game.bombDropped)")
        frame(60)
        check("and they don't walk straight back over it", !p.hasBomb)
        game.bombDropped = false

        // The heal button's tap and hold (`HealInput`): a tap uses the heal in the slot, the wheel picks another.
        let heals = HealInput()
        _ = heals.step(down: true, look: .zero, dt: 1 / 60)
        var said = heals.step(down: false, look: .zero, dt: 1 / 60)
        check("the heal button tapped uses the heal in the slot", said == .use)
        _ = heals.step(down: true, look: .zero, dt: 1 / 60)
        for _ in 0..<20 { _ = heals.step(down: true, look: float2(0, -40), dt: 1 / 60) }
        let wheelUp = heals.wheelOpen
        said = heals.step(down: false, look: .zero, dt: 1 / 60)
        check("held, its wheel opens, and let go on a heal picks it", wheelUp && said == .pick(HealInput.wheel[0]), "\(String(describing: said))")

        // Aim assist: on the controller, onto the enemy in front.
        p = quietRound()
        let enemy = game.soldiers.first { game.isEnemy(p, $0) }!
        enemy.pos = float3(0, 0, 14)
        enemy.alive = true
        func aimAtEnemy(_ off: Float) {
            let to = enemy.chest - p.eye
            p.yaw = atan2(-to.x, -to.z) + off
            p.pitch = asin(to.y / length(to))
        }
        aimAtEnemy(0.02)
        pad(look: float2(0.15, 0))
        frame(3)
        check("aim assist works on the controller", aimAssistTarget == enemy.id, "\(String(describing: aimAssistTarget))")
        pad()

        // ADS matched to the zoom: the same stick turns the view by as much less as the 6x scope brings it in.
        p = quietRound()
        p.give(.fal)
        var scope = GunMods()
        scope.sight = .sniper
        p.mods[0] = scope
        p.drawT = 0
        func turnRate(aimed: Bool, frames n: Int = 8) -> (Float, Float) {
            p.scoped = aimed
            p.adsT = aimed ? 1 : 0
            pad()
            frame(30)
            let before = p.yaw
            pad(look: float2(0.5, 0))
            frame(n)
            pad()
            return (abs(wrapAngle(p.yaw - before)), presenter.viewZoom)
        }
        let (hip, hipZoom) = turnRate(aimed: false)
        let (aimed, zoom) = turnRate(aimed: true)
        check("through a 6x scope the view is brought in six times", abs(zoom - 1 / 6) < 0.02 && hipZoom == 1, String(format: "zoom %.3f", zoom))
        check("and the stick turns six times slower, so the picture moves as at the hip", abs(aimed / hip - zoom) < 0.25 * zoom,
              String(format: "hip %.4f, aimed %.4f, ratio %.3f", hip, aimed, aimed / hip))
        controls.padAdsSensitivityValue = controls.padSensitivity * 2
        let (faster, _) = turnRate(aimed: true)
        check("ADS sensitivity at twice the hip's turns twice as fast aimed", abs(faster / aimed - 2) < 0.3, String(format: "%.2f", faster / aimed))
        let (hipAgain, _) = turnRate(aimed: false)
        check("and leaves the hip as it was", abs(hipAgain / hip - 1) < 0.1, String(format: "%.2f", hipAgain / hip))
        controls.padAdsSensitivityValue = nil
        p.scoped = false
        p.adsT = 0

        // Vibration: the player's own shots, unless it's off.
        p = quietRound()
        controls.vibrationLevelValue = 2
        var rumbles = controller.simulatedRumbles.count
        pad([.rightTrigger])
        frame(8)
        pad()
        frame(2)
        check("firing on the controller makes it rumble", controller.simulatedRumbles.count > rumbles, "\(controller.simulatedRumbles.count - rumbles) buzzes")
        controls.vibrationLevelValue = 0
        rumbles = controller.simulatedRumbles.count
        p.mag[p.slot] = 30
        pad([.rightTrigger])
        frame(8)
        pad()
        frame(2)
        check("but not with vibration off", controller.simulatedRumbles.count == rumbles)
        controls.vibrationLevelValue = nil
        p.health = 100
        rumbleHealth = 100
        p.health = 60
        rumbles = controller.simulatedRumbles.count
        frame(1)
        check("being hurt rumbles", controller.simulatedRumbles.count > rumbles)

        // Unplugged in the match: it waits for the controller, never handing over to the mouse.
        p = quietRound()
        controller.simulatedUnplugged = true
        frame(2)
        check("unplugged, the match pauses and waits", screen == .paused && padLost)
        shot("pause_controller_unplugged")
        key(kVK_Escape, down: true)
        key(kVK_Escape, down: false)
        frame(1)
        check("and can't be resumed until it's back", screen == .paused)
        yaw0 = p.yaw
        mouseMove(30)
        frame(2)
        check("nor does the mouse take over", abs(wrapAngle(p.yaw - yaw0)) < 1e-5)
        controller.simulatedUnplugged = false
        frame(2)
        check("plugged back in, it waits for them to resume", screen == .paused && !padLost)
        shot("pause_controller_back")
        resume()
        frame(1)
        check("and resumes on the controller", screen == .playing && padPlays)

        // Settings in the match: the controller's only.
        handleEscape()
        openSubmenu(.settings, from: .paused)
        shot("settings_in_controller_match")
        check("settings in a controller match show only the controller's", shownSettingsDevice == .controller && buttonRects["KEYBOARD & MOUSE"] == nil
              && buttonRects["SLOWER AIMED"] != nil && buttonRects["MORE BOOST"] != nil && buttonRects["PRECISE"] != nil && buttonRects["BIGGER"] != nil)
        // Binding: a button binds the row, its hold and double tap with it.
        capturing = .reload
        capturingPad = true
        pad([.dpadLeft])
        frame(Int(ControllerHolds.captureTime * 60) + 4)
        pad()
        frame(2)
        check("holding a button while binding still binds the button", controls.padCode(.reload) == InputCode.pad(.dpadLeft) && capturing == nil,
              InputCode.label(controls.padCode(.reload)))
        check("and the row's hold comes with it", controls.padCode(.drop) == InputCode.padHold(.dpadLeft) && hud.inputName(.drop) == "Hold D-pad left"
              && hud.inputName(.use) == "D-pad left", hud.inputName(.drop))
        capturing = .ping
        capturingPad = true
        pad([.menu])
        frame(2)
        pad()
        frame(2)
        check("Menu can't be bound (it opens the menu): it stops choosing", capturing == nil && controls.padCode(.ping) == InputCode.pad(.rightBumper))
        check("the controller's list is one row a button, every one with a button", GameAction.rows.filter(\.onController).allSatisfy { controls.padCode($0) >= 0 }
              && GameAction.rows.filter(\.onController).count == 13)
        controls = ControlSettings()
        handleEscape()
        frame(1)
        // Leave the match.
        idleMatch()
        presenter.showMenuCamera = true
        screen = .menu
        frame(1)

        // A match on the keyboard and mouse ----------------------------------------------------------------
        p = start(.keyboardMouse)
        check("a keyboard and mouse match", screen == .playing && !padPlays)
        yaw0 = p.yaw
        pad([.a], look: float2(0.8, 0))
        frame(6)
        check("the controller's stick doesn't turn it", abs(wrapAngle(p.yaw - yaw0)) < 1e-5)
        check("nor do its buttons do anything", !held.contains(InputCode.pad(.a)) && p.onGround)
        pad()
        frame(1)
        mouseMove(40)
        frame(2)
        check("the mouse turns it", abs(wrapAngle(p.yaw - yaw0)) > 0.01)
        // One key a row, as on the controller: Q the weapons (twice the knife), R reload and use (held, drop), Tab the
        // inventory (held, the scoreboard), G the grenade.
        func tapKey(_ code: Int, wait: Int = Int(ControllerHolds.doubleTap * 60) + 10) {
            key(code, down: true)
            frame(3)
            key(code, down: false)
            frame(wait)
        }
        p = quietRound()
        p.hasSidearm = true
        game.worldWeapons.removeAll()
        check("keyboard prompts name the row's key, held or tapped twice", hud.inputName(.drop) == "Hold R" && hud.inputName(.knife) == "Double-tap Q"
              && hud.inputName(.use) == "R" && hud.inputName(.scores) == "Hold Tab", "\(hud.inputName(.drop)), \(hud.inputName(.knife))")
        tapKey(kVK_ANSI_Q)
        check("Q tapped switches to the other gun", p.slot == 1 && !p.holdingKnife, "slot \(p.slot), sidearm \(p.hasSidearm)")
        tapKey(kVK_ANSI_Q, wait: 3)
        tapKey(kVK_ANSI_Q, wait: 20)
        check("Q tapped twice takes out the knife", p.holdingKnife)
        tapKey(kVK_ANSI_Q)
        check("and Q again goes back to a gun", !p.holdingKnife)
        p = quietRound()
        game.worldWeapons.removeAll()
        p.mag[p.slot] = 3
        tapKey(kVK_ANSI_R, wait: 3)
        check("R tapped reloads", p.reloadT > 0, "\(p.reloadT)")
        p.reloadT = 0
        p.mag[p.slot] = 30
        key(kVK_ANSI_R, down: true)
        frame(Int(ControllerHolds.time * 60) + 6)
        key(kVK_ANSI_R, down: false)
        frame(3)
        check("R held drops the gun", game.worldWeapons.count == 1 && !p.hasPrimary && p.reloadT <= 0, "\(game.worldWeapons.count) on the ground")
        frame(30)
        p.yaw = 0
        if let w = game.worldWeapons.first {
            p.pos = w.pos + float3(0, 0, 0.8)
            p.pos.y = game.world.groundHeight(at: p.pos)
            p.yaw = 0
        }
        frame(3)
        tapKey(kVK_ANSI_R, wait: 5)
        check("R with the gun in front picks it up", p.hasPrimary && game.worldWeapons.isEmpty, "\(game.worldWeapons.count) on the ground")
        p = quietRound()
        key(kVK_Tab, down: true)
        frame(Int(ControllerHolds.time * 60) + 4)
        check("Tab held shows the scoreboard", hud.showScoreboard && !hud.showBuy && !teamInventory.isOpen)
        key(kVK_Tab, down: false)
        frame(2)
        check("and letting go hides it, opening nothing", !hud.showScoreboard && !hud.showBuy && !teamInventory.isOpen)
        tapKey(kVK_Tab, wait: 3)
        check("Tab tapped opens the inventory (or Buy, while buying)", teamInventory.isOpen || hud.showBuy)
        handleEscape()
        hud.showBuy = false
        frame(2)
        p = quietRound()
        p.grenades = 1
        p.flashbangs = 0
        p.smokes = 0
        let thrownBefore = game.thrownGrenades.count
        tapKey(kVK_ANSI_G, wait: 30)
        check("G takes the grenade out", p.grenades == 1 && p.grenadeInHand == GrenadeKind.frag.rawValue, "in hand \(p.grenadeInHand)")
        tapKey(kVK_ANSI_G, wait: 30)
        check("and puts it away again", p.grenades == 1 && p.grenadeInHand == 0, "in hand \(p.grenadeInHand)")
        tapKey(kVK_ANSI_G, wait: 30)
        _ = mouseButton(0)
        frame(30)
        check("Fire held draws its arm back and shows where it would go, and throws nothing yet", p.throwAim && p.grenades == 1 && game.throwPath() != nil, "frags \(p.grenades)")
        keyReleased(InputCode.mouse(0))
        frame(40)
        check("and let go, it throws", p.grenades == 0 && game.thrownGrenades.count > thrownBefore && game.throwPath() == nil, "frags \(p.grenades)")
        // Aim on hold, on the keyboard too.
        p = quietRound()
        controls.holdAimOn = true
        key(kVK_ANSI_F, down: true)
        frame(3)
        check("aim on hold: F held raises the sights", p.scoped)
        key(kVK_ANSI_F, down: false)
        frame(3)
        check("and they come down when it's let go", !p.scoped)
        controls.holdAimOn = nil
        check("the keyboard's list is one row a key, every one with a key", GameAction.rows.allSatisfy { controls.keyboardCode($0) >= 0 }
              && Set(controls.keyboard.values).count == controls.keyboard.count && GameAction.rows.count == 18)
        aimAtEnemy(0.02)
        let enemyYaw = p.yaw
        frame(3)
        check("no aim assist on the keyboard and mouse", aimAssistTarget == nil && abs(wrapAngle(p.yaw - enemyYaw)) < 1e-5)
        controller.simulatedUnplugged = true
        frame(2)
        check("a controller unplugged doesn't stop a mouse match", screen == .playing && !padLost)
        controller.simulatedUnplugged = false
        pad([.menu])
        frame(1)
        pad()
        frame(1)
        check("the controller's Menu button still opens the menu", screen == .paused)
        shot("pause_keyboard_match")
        openSubmenu(.settings, from: .paused)
        shot("settings_in_keyboard_match")
        check("settings in a mouse match show only the keyboard and mouse's", shownSettingsDevice == .keyboardMouse && buttonRects["CONTROLLER"] == nil
              && buttonRects["SLOWER AIMED"] == nil && buttonRects["LOOK SENSITIVITY"] == nil)
        // Mouse ADS: the same mouse movement turns the view by the zoom's share aimed through the scope.
        handleEscape()
        resume()
        p = quietRound()
        p.give(.fal)
        p.mods[0] = scope
        p.drawT = 0
        func mouseTurn(aimed: Bool) -> Float {
            p.scoped = aimed
            p.adsT = aimed ? 1 : 0
            frame(30)
            let before = p.yaw
            mouseMove(50)
            frame(1)
            return abs(wrapAngle(p.yaw - before))
        }
        let mHip = mouseTurn(aimed: false), mAimed = mouseTurn(aimed: true)
        check("the mouse aimed through a 6x scope turns a sixth as far", abs(mAimed / mHip - presenter.viewZoom) < 0.2 * presenter.viewZoom,
              String(format: "ratio %.3f, zoom %.3f", mAimed / mHip, presenter.viewZoom))
        controls.mouseAdsSensitivityValue = sensitivity * 1.5
        let mFaster = mouseTurn(aimed: true)
        check("and the mouse's ADS sensitivity scales it", abs(mFaster / mAimed - 1.5) < 0.2, String(format: "%.2f", mFaster / mAimed))
        p.scoped = false
        idleMatch()
        presenter.showMenuCamera = true
        screen = .menu
        shot("main_menu")
        check("the main menu has the logo, made from the game's own pictures", Icons.logo != nil)

        // Between matches: both devices' settings to choose from.
        openSubmenu(.settings, from: .menu)
        settingsDevice = .controller
        shot("settings_controller")
        check("between matches the settings offer both", buttonRects["CONTROLLER"] != nil && buttonRects["KEYBOARD & MOUSE"] != nil)
        settingsDevice = .keyboardMouse
        shot("settings_keyboard")
        check("aim is on toggle unless chosen, and the setting is there to choose", !controls.holdAim && buttonRects["AIM: TOGGLE"] != nil)
        // The graphics slider: a test draws at the top step; a step clicked is drawn from the next frame, and not saved.
        let savedGraphics = defaults.object(forKey: GraphicsQuality.key) as? Int
        check("the graphics slider is there, five steps, at the test's step",
              (1...GraphicsQuality.steps).allSatisfy { buttonRects["GRAPHICS \($0)"] != nil } && graphicsStep == (GraphicsQuality.forced ?? GraphicsQuality.top))
        func clickStep(_ n: Int) {
            guard let r = buttonRects["GRAPHICS \(n)"] else { return }
            mouseUI = float2(r.x + r.z * 0.5, r.y + r.w * 0.5) / renderer.ui.size
            clicked = true
            frame(1)
        }
        clickStep(1)
        check("FASTER's end takes the lowest step at once", renderer.quality == .preset(0), "step \(graphicsStep)")
        shot("settings_graphics_faster")
        clickStep(3)
        check("a step between", renderer.quality == .preset(2), "step \(graphicsStep)")
        clickStep(GraphicsQuality.steps)
        check("BETTER QUALITY's end the top step", renderer.quality == .best, "step \(graphicsStep)")
        let best = GraphicsQuality.best
        check("the top step is the game as it always looked", best.renderScale == 1 && best.shadowSize == 4096 && best.shadowDistance == 1
              && best.ambientOcclusion && best.treeDetail == 1)
        check("each step down draws no more than the one above",
              (1..<GraphicsQuality.steps).allSatisfy { i in
                  let lo = GraphicsQuality.preset(i - 1), hi = GraphicsQuality.preset(i)
                  return lo.renderScale < hi.renderScale && lo.shadowSize <= hi.shadowSize && lo.shadowDistance <= hi.shadowDistance
                      && lo.treeDetail <= hi.treeDetail && (!lo.ambientOcclusion || hi.ambientOcclusion)
              })
        let starts = ["Apple M1": 0, "Apple M1 Pro": 1, "Apple M1 Max": 2, "Apple M2": 1, "Apple M3 Pro": 1, "Apple M4 Pro": 2, "Apple M4 Max": 3,
                      "Apple M1 Ultra": GraphicsQuality.top, "Apple M3 Ultra": GraphicsQuality.top]
        check("a Mac starts at a step its chip can keep up with, an Ultra at the top", starts.allSatisfy { GraphicsQuality.defaultStep(gpuName: $0.key) == $0.value })
        // In a scratch store of settings, never the player's own: the Mac's step until they choose, then theirs for good.
        let scratchName = "com.spencerlinz.Slipstream.graphics-test-\(getpid())"
        if let scratch = UserDefaults(suiteName: scratchName) {
            let device = renderer.device
            let mine = GraphicsQuality.defaultStep(gpuName: device.name)
            let before = GraphicsQuality.saved(device: device, defaults: scratch)
            GraphicsQuality.save(mine == 0 ? 1 : 0, defaults: scratch)
            let after = GraphicsQuality.saved(device: device, defaults: scratch)
            scratch.removePersistentDomain(forName: scratchName)
            check("until the player chooses, this Mac's own step; once they have, theirs", before == mine && after == (mine == 0 ? 1 : 0),
                  "\(device.name): \(before), then \(after)")
        }
        check("the test's clicks didn't save a graphics step", defaults.object(forKey: GraphicsQuality.key) as? Int == savedGraphics)
        // A PlayStation controller: its buttons by their own names, the face buttons drawn as their symbols.
        controller.simulatedStyle = .dualSense
        frame(1)
        check("a PlayStation 5 controller is told apart", InputCode.padStyle == .dualSense)
        check("and its buttons go by their own names", InputCode.label(InputCode.pad(.rightTrigger)) == "R2"
              && InputCode.label(InputCode.pad(.leftBumper)) == "L1" && InputCode.label(InputCode.pad(.x)) == FontAtlas.squareText
              && InputCode.label(InputCode.padHold(.x)) == "Hold " + FontAtlas.squareText && InputCode.label(InputCode.pad(.a)) == FontAtlas.crossText
              && InputCode.label(InputCode.pad(.view)) == "Create" && InputCode.label(InputCode.pad(.menu)) == "Options")
        check("the symbols are drawn, on a round button", [FontAtlas.cross, FontAtlas.circle, FontAtlas.square, FontAtlas.triangle, FontAtlas.padDisc, FontAtlas.padRim]
              .allSatisfy { (renderer.ui.atlas.glyphs[$0]?.advance ?? 0) > 0 })
        settingsDevice = .controller
        shot("settings_controller_dualsense")
        controller.simulatedStyle = .dualShock
        frame(1)
        check("a PlayStation 4 controller's Create is Share", InputCode.padStyle == .dualShock && InputCode.label(InputCode.pad(.view)) == "Share")
        controller.simulatedStyle = .xbox
        frame(1)
        check("and an Xbox controller's are A, B, X, Y again", InputCode.label(InputCode.pad(.x)) == "X" && InputCode.label(InputCode.pad(.rightTrigger)) == "RT")
        handleEscape()

        // Saved controls from before: the maps move to the new ones, unless the player made them theirs; only the rows keep
        // an input, and every row has one.
        var old = ControlSettings()
        old.layout = 4
        old.pad = ControlSettings.layout4Pad
        old.bringUpToDate()
        old.addMissingDefaults()
        check("a controller map nobody changed takes the new one", old.pad == ControlSettings.defaultPad,
              "\(Set(old.pad.keys).symmetricDifference(ControlSettings.defaultPad.keys).sorted())")
        var theirs = ControlSettings()
        theirs.layout = 4
        theirs.pad = ControlSettings.layout4Pad
        theirs.pad["reload"] = InputCode.pad(.dpadUp)
        theirs.pad["buy"] = InputCode.pad(.x)
        theirs.bringUpToDate()
        theirs.addMissingDefaults()
        check("buttons the player moved stay theirs; what has no row loses its button; a row whose button they took gets a spare one",
              theirs.padCode(.reload) == InputCode.pad(.dpadUp) && theirs.pad["buy"] == nil && theirs.padCode(.healUse) >= 0
              && theirs.padCode(.healUse) != InputCode.pad(.dpadUp) && theirs.padCode(.ping) == InputCode.pad(.rightBumper))
        var five = ControlSettings()
        five.layout = 5
        five.pad = ControlSettings.layout5Pad
        five.bringUpToDate()
        five.addMissingDefaults()
        check("layout 5 nobody changed takes today's", five.pad == ControlSettings.defaultPad && five.padCode(.use) == InputCode.pad(.x),
              "\(Set(five.pad.keys).symmetricDifference(ControlSettings.defaultPad.keys).sorted())")
        var six = ControlSettings()
        six.layout = 6
        six.pad = ControlSettings.layout6Pad
        six.keyboard = ControlSettings.layout6Keyboard
        six.bringUpToDate()
        six.addMissingDefaults()
        check("layout 6 nobody changed takes today's, keyboard and controller", six.pad == ControlSettings.defaultPad && six.keyboard == ControlSettings.defaultKeyboard,
              "\(Set(six.keyboard.keys).symmetricDifference(ControlSettings.defaultKeyboard.keys).sorted())")
        // A map a player made their own (as one was on 6 December): their buttons stay, the rows that are gone free theirs,
        // and nothing is left without a button.
        var custom = ControlSettings()
        custom.layout = 6
        custom.pad = ["jump": InputCode.pad(.a), "crouch": InputCode.pad(.leftBumper), "walk": InputCode.pad(.leftStick),
                      "fire": InputCode.pad(.rightBumper), "scope": InputCode.pad(.leftTrigger), "reload": InputCode.pad(.b),
                      "use": InputCode.pad(.x), "drop": InputCode.padHold(.x), "sidearm": InputCode.pad(.dpadRight),
                      "primary": InputCode.pad(.dpadUp), "fragSlot": InputCode.pad(.dpadLeft), "swap": InputCode.pad(.y),
                      "grenade": InputCode.pad(.menu), "scores": InputCode.padHold(.view), "ping": InputCode.pad(.rightTrigger),
                      "melee": InputCode.pad(.rightStick), "knife": InputCode.padDouble(.y), "launcher": InputCode.padHold(.y),
                      "inventory": InputCode.pad(.view)]
        custom.bringUpToDate()
        custom.addMissingDefaults()
        let customRows = GameAction.rows.filter(\.onController)
        check("their own map: their buttons stay, every row has one, none does two",
              custom.padCode(.reload) == InputCode.pad(.b) && custom.padCode(.fire) == InputCode.pad(.rightBumper)
              && custom.padCode(.crouch) == InputCode.pad(.leftBumper) && custom.padCode(.healUse) == InputCode.pad(.dpadUp)
              && customRows.allSatisfy { custom.padCode($0) >= 0 } && Set(custom.pad.values).count == custom.pad.count
              && custom.padCode(.grenade) != InputCode.pad(.menu) && custom.pad["use"] == nil && custom.padCode(.drop) == InputCode.padHold(.b),
              customRows.map { "\($0.rawValue) \(InputCode.label(custom.padCode($0)))" }.joined(separator: ", "))
        let codes = ControlSettings.defaultPad.values
        check("no controller input does two things", Set(codes).count == codes.count)
        let apex = ControlSettings.defaultPad
        check("laid out as Apex: X reloads and uses, RB pings, LB the grenade, R3 the knife, Y the weapons, D-pad up heals, View the inventory",
              apex["reload"] == InputCode.pad(.x) && apex["ping"] == InputCode.pad(.rightBumper) && apex["grenade"] == InputCode.pad(.leftBumper)
              && apex["melee"] == InputCode.pad(.rightStick) && apex["swap"] == InputCode.pad(.y) && apex["healUse"] == InputCode.pad(.dpadUp)
              && apex["inventory"] == InputCode.pad(.view) && apex["talk"] == InputCode.pad(.dpadDown)
              && Set(apex.keys) == Set(GameAction.rows.filter(\.onController).map(\.rawValue)))
        check("every stick curve starts low and reaches full speed", StickCurve.allCases.allSatisfy { $0.speed(0.01) < 0.12 && abs($0.speed(1) - 1) < 0.001 })
        check("the precise curve is slower than standard over most of the stick, linear faster", StickCurve.precise.speed(0.5) < StickCurve.standard.speed(0.5)
              && StickCurve.linear.speed(0.5) > StickCurve.standard.speed(0.5))

        // Nothing of the player's was written.
        check("the player's saved controls are untouched", defaults.data(forKey: "controlSettings") == savedControls)
        check("and their mouse sensitivity", (defaults.object(forKey: GameView.sensitivityKey) as? Float) == savedMouse)
        print(failures == 0 ? "All controls checks passed" : "\(failures) controls check(s) FAILED")
        return failures == 0
    }

    /// `--mech-input-test DIR`: offscreen, in a battle royale on Austin, the real keyboard and controller handlers
    /// piloting the mechs: the grenade's input is each mech's own (GABRIEL's bubble once bought, PHASM's cluster
    /// grenade, the rockets), and on foot it still throws a frag. Saves nothing of the player's.
    func mechInputTest(directory: String) -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { failures += 1 }
        }
        let defaults = UserDefaults.standard
        let savedControls = defaults.data(forKey: "controlSettings")
        selfTesting = true
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        offscreenSize = CGSize(width: 640, height: 360)
        fixedFrameTime = 1 / 60
        controls = ControlSettings()
        sensitivity = 0.0021
        controller.simulated = PadState()
        audio.muted = true
        settings = MatchSettings()
        loadMap(.austin)
        game.settings = settings
        simRandom.state = 5
        game.setupRoyale(player: character, name: "Tester", players: 30, seed: 5)
        guard let r = game.royale, let me = game.player else {
            check("Austin has a battle royale", false)
            return false
        }
        for s in game.soldiers where s.kit.aboard { game.leaveShip(s, r) }
        r.phase = .live
        for s in game.soldiers where s !== me { s.brain = nil; s.pos = float3(5000, 0, 5000) }
        for s in game.soldiers where s.npc { s.alive = false }
        presenter.showMenuCamera = false
        screen = .playing
        pickInput(.keyboardMouse)
        enterPlay()
        let world = game.map.world

        // The others, parked far off outside the ring, kept whole: the ring would take them all in a few minutes, and the
        // match (and its shops) would end round the player.
        let others = game.soldiers.filter { $0 !== me && !$0.npc }
        func frame(_ n: Int = 1) {
            for _ in 0..<n {
                for s in others where s.alive {
                    s.health = 100
                    s.kit.downed = false
                }
                // (The others still fight: someone shooting the player as they stand about on foot is not what this checks.)
                if me.alive {
                    me.health = 100
                    me.kit.downed = false
                }
                draw(in: self)
            }
        }
        func seconds(_ t: Float) { frame(Int(t * 60)) }
        func key(_ code: Int, down: Bool) {
            guard let e = NSEvent.keyEvent(with: down ? .keyDown : .keyUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                                           characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: UInt16(code)) else { return }
            injecting = true
            if down { keyDown(with: e) } else { keyUp(with: e) }
            injecting = false
        }
        /// The grenade's key tapped, as a player taps it.
        func tapGrenadeKey() {
            key(controls.keyboardCode(.grenade), down: true)
            frame(3)
            key(controls.keyboardCode(.grenade), down: false)
            frame(3)
        }
        func play(_ device: InputDevice) {
            pickInput(device)
            enterPlay()
            frame(2)
        }
        func put(_ s: Soldier, _ p: float3) {
            s.pos = float3(p.x, world.groundHeight(at: p + float3(0, 2, 0), radius: 0.2), p.z)
            s.vel = .zero
            s.onGround = true
            s.motion = Motion()
        }
        // Stations with open ground in front. Each mech is bought at the next one: what the last one's rockets, spear
        // and landing broke in front of a station would leave the next nowhere to come down.
        let open = r.stations.filter { st in
            let out = float3(sin(st.yaw), 0, cos(st.yaw))
            return world.raycast(origin: st.pos + float3(0, 1.5, 0), dir: out, maxT: 40) == nil
        }
        let stations = open.isEmpty ? r.stations : open
        var stationsUsed = 0
        var station = stations[0]
        var atStation: float3 { station.pos + float3(sin(station.yaw), 0, cos(station.yaw)) * 1.5 }
        /// Out of any mech, back at the station, and a mech of this kind bought there (as the buy center buys), landed
        /// and boarded, ready to fight.
        func pilot(_ item: RoyaleShopItem, then extras: [RoyaleShopItem] = []) -> Mech? {
            // Out of the last one where it stands (SYLVARA may still be up: no fall), whole again, at the station.
            if let m = game.mech(piloting: me) {
                m.pilot = nil
                me.mechID = nil
            }
            game.mechs.removeAll { $0.owner == me.id }
            me.alive = true
            me.health = 100
            me.kit.downed = false
            station = stations[stationsUsed % stations.count]
            stationsUsed += 1
            frame(2)
            put(me, atStation)
            me.yaw = station.yaw
            me.money = 30000
            guard game.buy(item.rawValue), let m = game.ownMech(me) else { return nil }
            seconds(game.dropWait + 0.5)
            for x in extras {
                me.money = 30000
                if !game.buy(x.rawValue) { print("could not buy \(x)") }
            }
            game.boardMech(me, m)
            seconds(m.spec.embarkTime + 0.5)
            // Out of the station's reach, where Reload's tap is the mech's own (by one, it opens the shop): the first spot
            // out from its front, else round it, where the mech stands free with room ahead to dash.
            let ahead = float3(-sin(m.yaw), 0, -cos(m.yaw))
            func free(_ p: float3) -> Bool { !game.mechBlocked(p, m.spec) && !game.mechBlocked(p + ahead * 5, m.spec) }
            search: for turn in stride(from: Float(0), to: 2 * .pi, by: .pi / 6) {
                let dir = float3(sin(station.yaw + turn), 0, cos(station.yaw + turn))
                for d in stride(from: Royale.mechStationReach + 6, through: Royale.mechStationReach + 45, by: 3) {
                    let q = station.pos + dir * d
                    let p = float3(q.x, game.mechGround(q + float3(0, 3, 0)), q.z)
                    if free(p) {
                        m.pos = p
                        me.pos = p
                        break search
                    }
                }
            }
            frame(2)
            if game.canBuy(me) { print("\(m.spec.name): no free spot out of the station's reach") }
            return m
        }

        // On foot, a frag in the bag: the grenade's key takes it in hand (`stepExplosive`), and Fire throws it.
        put(me, atStation)
        me.grenades = 1
        setCapture(true)
        frame(2)
        tapGrenadeKey()
        seconds(0.8)
        let inHand = me.grenadeInHand
        let pressed = mouseButton(0)
        var woundUp = false
        for _ in 0..<20 {
            frame()
            woundUp = woundUp || me.throwAim
        }
        keyReleased(InputCode.mouse(0))
        seconds(1)
        check("on foot, the grenade's key takes a frag out and Fire throws it", me.grenades == 0,
              "\(me.grenades) left; in hand \(inHand), Fire \(pressed ? "pressed" : "not taken"), wound up \(woundUp), holding \(me.holding)")

        // GABRIEL with no bubble bought: the grenade's key puts nothing up, and throws no frag from the cockpit.
        if let m = pilot(.cleric) {
            me.grenades = 1
            tapGrenadeKey()
            check("GABRIEL without its bubble bought: the grenade's key puts nothing up", m.bubbleT <= 0 && !m.features.contains(.bubble))
            check("and throws no frag from the cockpit", me.grenades == 1, "\(me.grenades) left")
            me.grenades = 0
        } else {
            check("GABRIEL bought at a station", false)
        }

        // Every mech's every ability, on the keyboard and mouse and then on the controller, each pressed as a player
        // presses it (the slot on the HUD names the input): it has to do something.
        func mouseButtonOf(_ c: Int) -> Int? { c >= 1000 && c < 1100 ? c - 1000 : nil }
        func down(_ a: GameAction, pad: Bool) {
            if pad {
                guard let b = InputCode.padButton(controls.padCode(a)) else { return }
                var st = controller.simulated ?? PadState()
                st.pressed.insert(b)
                controller.simulated = st
            } else {
                let c = controls.keyboardCode(a)
                if let n = mouseButtonOf(c) { _ = mouseButton(n) } else { key(c, down: true) }
            }
        }
        func up(_ a: GameAction, pad: Bool) {
            if pad {
                guard let b = InputCode.padButton(controls.padCode(a)) else { return }
                var st = controller.simulated ?? PadState()
                st.pressed.remove(b)
                controller.simulated = st
            } else {
                let c = controls.keyboardCode(a)
                if mouseButtonOf(c) != nil { keyReleased(c) } else { key(c, down: false) }
            }
        }
        /// Whether pressing an action's input, held `hold` seconds and let go, does what `seen` looks for while held or
        /// in the `after` seconds since.
        func acts(_ a: GameAction, pad: Bool, hold: Float = 0.1, after: Float = 0.5, _ seen: () -> Bool) -> Bool {
            var saw = false
            down(a, pad: pad)
            for _ in 0..<Swift.max(2, Int(hold * 60)) {
                frame()
                if seen() { saw = true }
            }
            up(a, pad: pad)
            for _ in 0..<Int(after * 60) {
                frame()
                if seen() { saw = true }
            }
            return saw
        }
        let climbOut = ControllerHolds.time + 0.3
        for pad in [false, true] {
            let on = pad ? "controller" : "keyboard"
            func input(_ a: GameAction) -> String { InputCode.label(pad ? controls.padCode(a) : controls.keyboardCode(a)) }
            func ability(_ mech: String, _ what: String, _ a: GameAction, held: Bool = false, _ ok: Bool, _ detail: String = "") {
                check("\(on): \(mech)'s \(what) on \(input(a))\(held ? " held" : "")", ok, detail)
            }
            play(pad ? .controller : .keyboardMouse)
            setCapture(true)

            // A mech by a station: Reload's tap opens its shop from the cockpit, on the mech's upgrades, and shuts it.
            if let m = pilot(.mech) {
                let back = float3(station.pos.x, 0, station.pos.z) + float3(sin(station.yaw), 0, cos(station.yaw)) * 8
                m.pos = float3(back.x, game.mechGround(back + float3(0, 3, 0)), back.z)
                me.pos = m.pos
                frame(2)
                ability("the mech", "shop, by a station", .reload, acts(.reload, pad: pad) { hud.showBuy }, "can buy \(game.canBuy(me))")
                check("\(on): the shop opens on the mech's own upgrades", buyCenter.isOpen && buyCenter.showsMechUpgrades)
                ability("the mech", "shop shut again", .reload, acts(.reload, pad: pad) { !hud.showBuy })
                hud.showBuy = false
                frame(2)
            }

            // The first mech, all of it bought.
            if let m = pilot(.mech, then: [.mechRockets, .mechBoost, .mechSword]) {
                ability("the mech", "cannon", .fire, acts(.fire, pad: pad, hold: 0.4) { m.firing })
                seconds(0.3)
                ability("the mech", "rockets", .grenade, acts(.grenade, pad: pad) { m.salvoLeft > 0 || m.rocketCool > 0 })
                ability("the mech", "sword", .melee, acts(.melee, pad: pad) { m.swingT > 0 }, String(format: "wait %.1f", m.swingCool))
                ability("the mech", "dash", .jump, acts(.jump, pad: pad) { m.dashT > 0 }, String(format: "%.1f dashes", m.dashes))
                seconds(0.6)
                // Held, it begins climbing out (the way in played backward), and they are soon out.
                ability("the mech", "climb out", .reload, held: true, acts(.reload, pad: pad, hold: climbOut) { me.mechID == nil || m.leaving })
                seconds(m.spec.embarkTime * Mech.leaveTimeScale + 0.3)
            } else {
                check("\(on): a mech bought at a station", false)
            }

            // ANVIL, all of it bought.
            if let m = pilot(.anvil, then: [.anvilRockets, .anvilBoost, .anvilSmash]) {
                ability("ANVIL", "plasma", .fire, acts(.fire, pad: pad, hold: 0.4) { m.firing })
                seconds(0.3)
                ability("ANVIL", "rockets", .grenade, acts(.grenade, pad: pad) { m.salvoLeft > 0 || m.rocketCool > 0 })
                ability("ANVIL", "ground smash", .melee, acts(.melee, pad: pad) { m.swingT > 0 })
                m.heat = 0.6
                ability("ANVIL", "vent", .reload, acts(.reload, pad: pad) { m.venting > 0 })
                seconds(Mech.ventTime + 0.3)
                ability("ANVIL", "dash", .jump, acts(.jump, pad: pad) { m.dashT > 0 }, String(format: "%.1f dashes", m.dashes))
                seconds(0.6)
                // Held, it begins climbing out (the way in played backward), and they are soon out.
                ability("ANVIL", "climb out", .reload, held: true, acts(.reload, pad: pad, hold: climbOut) { me.mechID == nil || m.leaving })
                seconds(m.spec.embarkTime * Mech.leaveTimeScale + 0.3)
            } else {
                check("\(on): ANVIL bought at a station", false)
            }

            // SYLVARA.
            if let m = pilot(.sylvara, then: [.sylvaraUltra]) {
                // Its special rounds: the load key puts the MK-Ultra round in (the first in turn), and Fire fires it.
                ability("SYLVARA", "load the MK-Ultra round", .grenade, acts(.grenade, pad: pad) { m.round == .ultra }, String(format: "wait %.1f", m.ultraCool))
                ability("SYLVARA", "MK-Ultra Shot", .fire, acts(.fire, pad: pad) { m.ultraT > 0 }, m.round.name)
                seconds(Mech.ultraCharge + 0.8)
                ability("SYLVARA", "rifle", .fire, acts(.fire, pad: pad, hold: 0.3) { m.chargeT > 0 || m.rocketCool > 0 })
                ability("SYLVARA", "scope", .scope, acts(.scope, pad: pad) { me.scoped })
                if me.scoped { _ = acts(.scope, pad: pad) { !me.scoped } }
                seconds(Mech.sniperReload)
                ability("SYLVARA", "lift-off", .jump, acts(.jump, pad: pad, hold: 0.6) { m.aloft }, String(format: "fuel %.2f", m.fuel))
                // Down again before the next one.
                for _ in 0..<600 where m.aloft { frame() }
            } else {
                check("\(on): SYLVARA bought at a station", false)
            }

            // GABRIEL, its bubble bought.
            if let m = pilot(.cleric, then: [.clericBubble]) {
                ability("GABRIEL", "jab", .melee, acts(.melee, pad: pad) { m.jabT > 0 },
                        String(format: "wait %.1f, caught %.1f s ago, spear %@", m.jabCool, m.catchT, "\(m.spear.phase)"))
                seconds(Mech.jabRest + 0.3)
                ability("GABRIEL", "shield", .scope, held: true, acts(.scope, pad: pad, hold: 0.6) { m.guardUp })
                if me.scoped { _ = acts(.scope, pad: pad) { !me.scoped } }
                seconds(0.5)
                ability("GABRIEL", "spear throw", .fire, acts(.fire, pad: pad, after: 1) { m.spear.phase != .hand })
                seconds(0.3)
                ability("GABRIEL", "spear recall", .fire, acts(.fire, pad: pad) { m.spear.phase == .back })
                ability("GABRIEL", "bubble", .grenade, acts(.grenade, pad: pad) { m.bubbleT > 0 })
                for _ in 0..<600 where m.spear.phase != .hand { frame() }
                seconds(0.5)
                // Held, it begins climbing out (the way in played backward), and they are soon out.
                ability("GABRIEL", "climb out", .reload, held: true, acts(.reload, pad: pad, hold: climbOut) { me.mechID == nil || m.leaving })
                seconds(m.spec.embarkTime * Mech.leaveTimeScale + 0.3)
            } else {
                check("\(on): GABRIEL bought at a station", false, "alive \(me.alive), downed \(me.kit.downed), station \(game.buyStation(near: me) != nil), match \(r.phase)")
            }

            // PHASM.
            if let m = pilot(.phasm, then: [.phasmCloak, .phasmCluster]) {
                ability("PHASM", "pistol", .fire, acts(.fire, pad: pad) { m.phasm.ammo < Mech.pistolShots }, "\(m.phasm.ammo) rounds")
                seconds(0.5)
                ability("PHASM", "reload", .reload, acts(.reload, pad: pad) { m.phasm.reloadT > 0 })
                seconds(Mech.pistolReload + 0.3)
                ability("PHASM", "sights", .scope, acts(.scope, pad: pad) { m.phasm.aiming })
                if me.scoped { _ = acts(.scope, pad: pad) { !me.scoped } }
                ability("PHASM", "cluster grenade taken out", .grenade, acts(.grenade, pad: pad) { m.phasm.grenadeOut })
                let shots = m.phasm.ammo
                ability("PHASM", "cluster grenade thrown", .fire, acts(.fire, pad: pad, hold: 0.4) { m.phasm.throwT > 0 } && m.phasm.ammo == shots, "\(shots - m.phasm.ammo) shots")
                seconds(Mech.clusterWindup + 0.5)
                ability("PHASM", "blink", .jump, acts(.jump, pad: pad) { m.phasm.blinkT > 0 || m.phasm.blinkCool > 0 })
                seconds(1)
                // Held, it begins climbing out (the way in played backward), and they are soon out.
                ability("PHASM", "climb out", .reload, held: true, acts(.reload, pad: pad, hold: climbOut) { me.mechID == nil || m.leaving })
                seconds(m.spec.embarkTime * Mech.leaveTimeScale + 0.3)
            } else {
                check("\(on): PHASM bought at a station", false, "alive \(me.alive), downed \(me.kit.downed), station \(game.buyStation(near: me) != nil), match \(r.phase)")
            }
            controller.simulated = PadState()
            frame(2)
        }

        // PHASM's swap key and GABRIEL's jab after going from one mech to another: climbing out of one whose keys were
        // just used, climbing back in by Use, thrown out of one, and in the anti-mech suit (which climbs in with them).
        // PHASM's swap key changes its load tapped, held and tapped twice; GABRIEL jabs on the melee key and the swap key.
        for pad in [false, true] {
            let on = pad ? "controller" : "keyboard"
            play(pad ? .controller : .keyboardMouse)
            setCapture(true)
            func getOut(_ m: Mech) {
                _ = acts(.reload, pad: pad, hold: climbOut) { me.mechID == nil || m.leaving }
                for _ in 0..<Int((m.spec.embarkTime * Mech.leaveTimeScale + 1) * 60) where me.mechID != nil { frame() }
                seconds(0.3)
            }
            /// Back in by Use (Reload's tap, beside it), and seated. (`useWhy`: how things stood when Use was pressed.)
            var useWhy = ""
            func useIn(_ m: Mech) -> Bool {
                for _ in 0..<Int(Mech.kickedOutWait * 60) + 30 where me.boardCool > 0 { frame() }
                // (The way out of PHASM can set them down a little past its reach to climb in: a step closer first. This
                // checks the keys, not where the way out ends.)
                let off = float2(me.pos.x - m.pos.x, me.pos.z - m.pos.z)
                if length(off) > m.spec.reach - 0.4 {
                    let q = m.pos + float3(off.x, 0, off.y) / length(off) * (m.spec.reach - 0.6)
                    put(me, q)
                    frame(2)
                }
                useWhy = String(format: "%.1f m off (reach %.1f), %.1f m up; use target %@, to board %@, can buy %@, pilot %@, cool %.1f",
                                length(float2(m.pos.x - me.pos.x, m.pos.z - me.pos.z)), m.spec.reach, me.pos.y - m.pos.y,
                                "\(game.hasUseTarget(me))", "\(game.mechToBoard(me).map { $0.id == m.id } ?? false)", "\(game.canBuy(me))",
                                "\(m.pilot.map(String.init) ?? "none")", me.boardCool)
                useWhy += "; landed \(m.landed), away \(m.away.map { "\($0)" } ?? "no"), wrecked \(m.wrecked), hopping \(m.hopping), contested \(m.contestBy.map { "\($0)" } ?? "no"), alive \(me.alive), downed \(me.kit.downed), theirs \(m.owner == me.id || m.squad == me.squad), in \(me.mechID.map { "\($0)" } ?? "none"), health \(Int(me.health))"
                _ = acts(.reload, pad: pad, hold: 0.08, after: 0.2) { me.mechID == m.id }
                if hud.showBuy { useWhy += "; the shop opened"; hud.showBuy = false }
                for _ in 0..<Int((m.spec.embarkTime + 1) * 60) where me.mechID == m.id && m.embarkT < 1 { frame() }
                seconds(0.3)
                return me.mechID == m.id && m.embarkT >= 1
            }
            func phasmSwaps(_ m: Mech, _ after: String) {
                func swap(hold: Float) -> String {
                    let was = m.phasm.pistol
                    let ok = acts(.swap, pad: pad, hold: hold, after: 0.4) { m.phasm.pistol != was }
                    seconds(0.5)
                    return ok ? "" : "stayed \(was ? "pistol" : "shotgun")"
                }
                let tap = swap(hold: 0.08), back = swap(hold: 0.08), held = swap(hold: 0.45)
                check("\(on), \(after): PHASM's swap key tapped changes its load, and again changes it back", tap.isEmpty && back.isEmpty, tap + back)
                check("\(on), \(after): PHASM's swap key held changes its load", held.isEmpty, held)
                // Tapped twice quickly: two changes, back where it was (the double tap is the knife's on foot).
                let was = m.phasm.pistol
                var between = false
                down(.swap, pad: pad); frame(4); up(.swap, pad: pad)
                for _ in 0..<6 { frame(); between = between || m.phasm.pistol != was }
                down(.swap, pad: pad); frame(4); up(.swap, pad: pad)
                seconds(0.6)
                check("\(on), \(after): PHASM's swap key tapped twice quickly changes its load and back", between && m.phasm.pistol == was,
                      "changed \(between), now \(m.phasm.pistol ? "pistol" : "shotgun")")
            }
            func gabrielJabs(_ m: Mech, _ after: String) {
                func jab(_ a: GameAction) -> Bool {
                    let ok = acts(a, pad: pad, hold: 0.08, after: 0.4) { m.jabT > 0 }
                    for _ in 0..<180 where m.jabT > 0 { frame() }
                    seconds(Mech.jabRest + 0.2)
                    return ok
                }
                let state = String(format: "spear %@, wait %.2f, caught %.1f s ago", "\(m.spear.phase)", m.jabCool, m.catchT)
                check("\(on), \(after): GABRIEL jabs on the melee key", jab(.melee), state)
                check("\(on), \(after): GABRIEL jabs on the swap key", jab(.swap), state)
            }

            // ANVIL's keys used, climbed out; then PHASM, climbed out and back in by Use; then GABRIEL.
            if let a = pilot(.anvil, then: [.anvilRockets, .anvilSmash]) {
                _ = acts(.fire, pad: pad, hold: 0.4) { a.firing }
                _ = acts(.grenade, pad: pad) { a.salvoLeft > 0 }
                _ = acts(.melee, pad: pad) { a.swingT > 0 }
                _ = acts(.swap, pad: pad) { a.swingT > 0 }
                seconds(1)
                getOut(a)
            }
            if let m = pilot(.phasm) {
                phasmSwaps(m, "after ANVIL")
                getOut(m)
                check("\(on): back into PHASM by Use", useIn(m), useWhy)
                if me.mechID == m.id { phasmSwaps(m, "climbed out and back in") }
            } else {
                check("\(on): PHASM bought at a station", false)
            }
            if let m = pilot(.cleric) {
                gabrielJabs(m, "after PHASM")
                getOut(m)
                check("\(on): back into GABRIEL by Use", useIn(m), useWhy)
                if me.mechID == m.id { gabrielJabs(m, "climbed out and back in") }
                // Thrown out (as a take-over does: `Commandeer.commandeer`), and its wait over, into PHASM and GABRIEL.
                game.leaveMech(me, m, ejected: true)
                me.boardCool = Mech.kickedOutWait
                for _ in 0..<Int(Mech.kickedOutWait * 60) + 120 where me.boardCool > 0 || !me.onGround { frame() }
            } else {
                check("\(on): GABRIEL bought at a station", false)
            }
            if let m = pilot(.phasm) { phasmSwaps(m, "after being thrown out") }
            if let m = pilot(.cleric) { gabrielJabs(m, "after being thrown out") }

            // In the anti-mech suit: a mech bought and climbed into, and climbed out of and back into by Use, the suit on.
            if let m = game.mech(piloting: me) { getOut(m) }
            game.wearSuit(me)
            frame(2)
            if let m = pilot(.phasm) {
                check("\(on): the suit stays on in PHASM's cockpit (as it did)", me.kit.suit)
                phasmSwaps(m, "in the anti-mech suit")
                getOut(m)
                if useIn(m) { phasmSwaps(m, "in the suit, climbed out and back in by Use") } else { check("\(on): in the suit, back into PHASM by Use", false, useWhy) }
            }
            if let m = pilot(.cleric) { gabrielJabs(m, "in the anti-mech suit") }
            if let m = game.mech(piloting: me) { getOut(m) }
            game.standSuitEmpty(me)
            game.emptySuits.removeAll()
            controller.simulated = PadState()
            frame(2)
        }

        check("the player's saved controls are untouched", defaults.data(forKey: "controlSettings") == savedControls)
        print(failures == 0 ? "All mech input checks passed" : "\(failures) mech input check(s) FAILED")
        return failures == 0
    }
}

// MARK: - Mech Killstreak's keys

extension GameView {
    /// `--killstreak-keys DIR`: Mech Killstreak played offscreen with the real keys (`MechKillstreak.swift`). The
    /// lobby's choices; the opening, where a number key swaps the mech; Reload at a buy station from the cockpit opening
    /// its shop without climbing out (as in any battle royale with mechs), and the inventory key too; Reload held
    /// away from one never climbing out here; and, wrecked, a number key picking what to come back in. Pictures go in
    /// `directory`. Saves nothing of the player's.
    func killstreakKeysTest(directory: String) -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { failures += 1 }
        }
        selfTesting = true
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        offscreenSize = CGSize(width: UIAudit.pixels(1920, 1080).w, height: UIAudit.pixels(1920, 1080).h)
        fixedFrameTime = 1 / 60
        controls = ControlSettings()
        controller.simulated = PadState()
        audio.muted = true
        settings = MatchSettings()
        settings.map = .austinKillstreak
        settings.royaleSquadSize = 2
        settings.killstreakSquads = 3
        settings.killstreakMech = Killstreak.index(of: .anvil)
        loadMap(.austinKillstreak)
        game.settings = settings

        func frame(_ n: Int = 1) { for _ in 0..<n { draw(in: self) } }
        func shot(_ name: String) {
            buttonRects.removeAll()
            frame(2)
            renderer.savePNG(to: "\(directory)/\(name).png")
            print("picture: \(name).png")
        }
        func key(_ code: Int, down: Bool) {
            guard let e = NSEvent.keyEvent(with: down ? .keyDown : .keyUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                                           characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: UInt16(code)) else { return }
            injecting = true
            if down { keyDown(with: e) } else { keyUp(with: e) }
            injecting = false
        }
        func tap(_ code: Int, frames: Int = 2) {
            key(code, down: true)
            frame(frames)
            key(code, down: false)
            frame(2)
        }

        // The lobby.
        openSoloLobby()
        pickKind(.mechKillstreak)
        frame(2)
        check("the lobby has Mech Killstreak, on its own Austin", settings.map == .austinKillstreak && buttonRects["MECH KILLSTREAK"] != nil)
        check("and the mech to start in, all six", Killstreak.kinds.allSatisfy { buttonRects[$0.spec.name] != nil })
        shot("killstreak_lobby")
        pickInput(.keyboardMouse)
        startFromLobby()
        frame(3)
        guard screen == .playing, let k = game.royale?.killstreak, let me = game.player else {
            check("the match starts", false, "\(screen)")
            return false
        }
        check("the match starts: \(game.soldiers.count) in \(game.royale?.squadCount ?? 0) squads of two", game.killstreakMode && game.soldiers.count == 6)
        check("the player in the mech they chose in the lobby", game.mech(piloting: me)?.kind == .anvil)
        shot("killstreak_opening")
        tap(kVK_ANSI_4)
        check("4 in the opening: GABRIEL, at once", game.mech(piloting: me)?.kind == .cleric && settings.killstreakMech == Killstreak.index(of: .cleric))
        shot("killstreak_opening_gabriel")
        tap(controls.keyboard["swap"] ?? kVK_ANSI_Q, frames: 2)
        frame(30)
        check("the weapon key: the next one along, PHASM", game.mech(piloting: me)?.kind == .phasm, game.mech(piloting: me)?.spec.name ?? "none")
        check("a number key for every mech in the picker", GameView.killstreakPickKeys.count == Killstreak.kinds.count)
        tap(kVK_ANSI_6)
        check("6 in the opening: THE SEEKER, at once", game.mech(piloting: me)?.kind == .seeker && settings.killstreakMech == Killstreak.index(of: .seeker),
              game.mech(piloting: me)?.spec.name ?? "none")
        shot("killstreak_opening_seeker")
        tap(controls.keyboard["swap"] ?? kVK_ANSI_Q, frames: 2)
        frame(30)
        check("the weapon key: the next one along, RAIJIN", game.mech(piloting: me)?.kind == .raijin, game.mech(piloting: me)?.spec.name ?? "none")
        shot("killstreak_opening_raijin")
        tap(controls.keyboard["swap"] ?? kVK_ANSI_Q, frames: 2)
        frame(30)
        check("the weapon key after the last: round to the first", game.mech(piloting: me)?.kind == .standard, game.mech(piloting: me)?.spec.name ?? "none")
        tap(kVK_ANSI_5)
        check("5: PHASM again", game.mech(piloting: me)?.kind == .phasm)
        k.opening = 0.05
        frame(6)
        check("the opening over, the picker gone", !game.killstreakChoosing(me))

        // A buy station, from the cockpit.
        guard let st = game.royale?.stations.first, let m = game.mech(piloting: me) else {
            check("a station and a mech", false)
            return false
        }
        let spot = float3(st.pos.x + 10, game.mechGround(float3(st.pos.x + 10, st.pos.y + 3, st.pos.z)), st.pos.z)
        m.pos = spot
        me.pos = spot
        frame(2)
        let reload = controls.keyboard["reload"] ?? kVK_ANSI_R
        let inventory = controls.keyboard["inventory"] ?? kVK_Tab
        // Reload's tap there opens the shop from the cockpit (PHASM's pistol isn't reloaded), and shuts it again.
        m.phasm.ammo = 2
        tap(reload)
        frame(2)
        check("by a station, Reload's tap opens the shop from the cockpit", hud.showBuy && m.phasm.reloadT <= 0 && me.mechID == m.id)
        check("on the mech's own upgrades, with nothing to click first", buyCenter.isOpen && buyCenter.showsMechUpgrades)
        tap(reload)
        frame(2)
        check("and its tap again shuts it", !hud.showBuy)
        tap(inventory)
        check("the inventory key opens the shop, from the cockpit", hud.showBuy && me.mechID == m.id && me.alive)
        shot("killstreak_station_shop")
        tap(inventory)
        check("and closes it", !hud.showBuy)
        key(reload, down: true)
        frame(90)
        key(reload, down: false)
        frame(3)
        check("Reload held there: no shop, and here nobody climbs out", !hud.showBuy && me.mechID == m.id)

        // Away from one: Reload held doesn't climb out (nobody gets out in Mech Killstreak).
        let far = float3(spot.x + 300, game.mechGround(float3(spot.x + 300, spot.y + 30, spot.z)), spot.z)
        m.pos = far
        me.pos = far
        frame(2)
        key(reload, down: true)
        frame(90)
        key(reload, down: false)
        frame(3)
        check("away from a station, Reload held never climbs out here", me.mechID == m.id && !hud.showBuy)
        tap(reload)
        frame(2)
        check("and its tap there is the mech's: PHASM reloads, no shop", !hud.showBuy && m.phasm.reloadT > 0)

        // Wrecked: a number key picks the next one.
        if let them = game.soldiers.first(where: { $0.squad != me.squad && $0.alive }) {
            game.wreckMech(m, by: them)
            frame(Int(Presenter.deathOrbitTime * 60) + 10)
            check("wrecked, they wait to come back and can pick", !me.alive && game.killstreakChoosing(me))
            tap(kVK_ANSI_2)
            check("2: the ANVIL next time", k.picks[me.id] == .anvil)
            shot("killstreak_waiting")
            // Upgrades bought from here: the inventory key opens the garage, the number keys pick in it, a row's key buys, and it
            // shuts as it opened.
            me.money = 30_000
            tap(inventory)
            check("out, the inventory key opens the garage, on the mech picked", hud.showBuy && buyCenter.isOpen && buyCenter.showsMechUpgrades
                  && game.shopMech(me)?.kind == .anvil)
            shot("killstreak_garage")
            tap(kVK_ANSI_5)
            frame(2)
            check("5 in there: PHASM instead, its upgrades shown", k.picks[me.id] == .phasm && hud.showBuy && game.shopMech(me)?.kind == .phasm && buyCenter.showsMechUpgrades)
            tap(kVK_ANSI_2)
            frame(2)
            let wallet = me.money
            if let at = buyCenter.rects["mech row \(Mech.Features.cannon.rawValue)"] {
                mouseUI = float2(at.x + at.z * 0.5, at.y + at.w * 0.5) / renderer.ui.size
                frame(1)
                clicked = true
                frame(2)
            }
            check("clicking the fists' line buys their next mark", game.shopMech(me)?.mark(.cannon) == 2 && me.money == wallet - 4500 && k.picks[me.id] == .anvil,
                  "mk \(game.shopMech(me)?.mark(.cannon) ?? 0), $\(wallet - me.money)")
            shot("killstreak_garage_bought")
            tap(inventory)
            check("and the key shuts it", !hud.showBuy)
            check("out while their squadmate stands, with no clock", !me.alive && k.back[me.id] == nil)
            // The rest of the squad wrecked: then they all come back, in 10 s.
            for mate in game.soldiers where mate.squad == me.squad && mate !== me && mate.alive {
                if let mm = game.mech(piloting: mate) { game.wreckMech(mm, by: them) }
            }
            frame(30)
            check("the squad wiped out: the clock starts", (k.back[me.id] ?? 0) > 0)
            shot("killstreak_wiped")
            var n = 0
            while !me.alive && n < 60 * 12 {
                frame()
                n += 1
            }
            check("back in, in the ANVIL", me.alive && game.mech(piloting: me)?.kind == .anvil, String(format: "after %.1f s", Float(n) / 60))
            frame(30)
            shot("killstreak_back_in")
        }
        print(failures == 0 ? "All Mech Killstreak key checks passed" : "\(failures) Mech Killstreak key check(s) FAILED")
        return failures == 0
    }
}

// MARK: - Downpour's keys

extension GameView {
    /// `--downpour-keys DIR`: Downpour played offscreen with the real keys (`Downpour.swift`, `DownpourShop.swift`), with
    /// pictures from real play in `directory`. The lobby and its sidearm; the match opening on foot with the lives large
    /// at the top; a minute and a half of it with a bot at the player's hands; Reload's tap at their own station opening
    /// on the guns, a carbine clicked, then opening again on the gunsmith; the pages turned to the garage, SYLVARA
    /// picked, its rifle upgraded and CALL IT DOWN clicked; it hanging over the skyline, called out, its bubble shown by a
    /// shot and broken, falling and crashing down; Use beside it climbing in; wrecked and thrown clear; out, and back in
    /// with the carbine; the lives running low; the river run for Lady Bird Lake and the player away down it; the result.
    /// Saves nothing of the player's.
    func downpourKeysTest(directory: String) -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { failures += 1 }
        }
        selfTesting = true
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        offscreenSize = CGSize(width: UIAudit.pixels(1920, 1080).w, height: UIAudit.pixels(1920, 1080).h)
        fixedFrameTime = 1 / 60
        controls = ControlSettings()
        controller.simulated = PadState()
        audio.muted = true
        settings = MatchSettings()
        settings.map = .austinDownpour
        settings.downpourSide = 5
        loadMap(.austinDownpour)
        game.settings = settings

        func frame(_ n: Int = 1) { for _ in 0..<n { draw(in: self) } }
        func shot(_ name: String) {
            buttonRects.removeAll()
            frame(2)
            renderer.savePNG(to: "\(directory)/\(name).png")
            print("picture: \(name).png")
        }
        func key(_ code: Int, down: Bool) {
            guard let e = NSEvent.keyEvent(with: down ? .keyDown : .keyUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                                           characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: UInt16(code)) else { return }
            injecting = true
            if down { keyDown(with: e) } else { keyUp(with: e) }
            injecting = false
        }
        func tap(_ code: Int, frames: Int = 2) {
            key(code, down: true)
            frame(frames)
            key(code, down: false)
            frame(2)
        }
        /// Plays on with a bot at the player's hands until `done` or `seconds` pass.
        func play(_ seconds: Float, until done: () -> Bool = { false }) {
            game.playerAutopilot = true
            var n = 0
            while n < Int(seconds * 60) && !done() {
                frame()
                n += 1
            }
            game.playerAutopilot = false
            frame(2)
        }

        /// Clicks what was drawn last under `name`: a lobby button, or one of the buy center's.
        func clickAt(_ r: float4?) -> Bool {
            guard let r else { return false }
            mouseUI = float2(r.x + r.z * 0.5, r.y + r.w * 0.5) / renderer.ui.size
            frame(1)
            clicked = true
            frame(2)
            return true
        }

        // The lobby: the sidearm to start with.
        openSoloLobby()
        pickKind(.downpour)
        frame(2)
        check("the lobby has Downpour, on Austin", settings.map == .austinDownpour && buttonRects["DOWNPOUR"] != nil)
        check("and the sidearm to start with: the P9 or the HOWDAH", buttonRects["P9"] != nil && buttonRects["HOWDAH"] != nil)
        check("the HOWDAH clicked", clickAt(buttonRects["HOWDAH"]) && settings.downpourSidearm == 1)
        shot("downpour_lobby")
        pickInput(.keyboardMouse)
        startFromLobby()
        frame(3)
        guard screen == .playing, let r = game.royale, let d = r.downpour, let me = game.player else {
            check("the match starts", false, "\(screen)")
            return false
        }
        let people = game.soldiers.filter { !$0.npc }
        check("the match starts: five a side and their hired guns", game.downpourMode && people.count == 10
                && game.soldiers.filter(\.npc).count == 2 * Downpour.gruntsPerSide, "\(people.count) people")
        // Where they come in: the map of their side's stations, picked with a number.
        let mine = game.downpourPickable(side: me.squad)
        check("the player waits to pick where they come in: their stations on the map and listed, the pointer free",
              !me.alive && d.starting.contains(me.id) && !captured && mine.count == 3 && hud.pickerRects.count == 1 + 2 * mine.count,
              "alive \(me.alive), starting \(d.starting.contains(me.id)), captured \(captured), \(hud.pickerRects.count) places to click")
        shot("downpour_pick_start")
        tap(kVK_ANSI_1)
        let atFirst = length(float2(me.pos.x - r.stations[mine[0]].pos.x, me.pos.z - r.stations[mine[0]].pos.z))
        check("1 picks their first station, and brings them in there at once, the pointer taken back", me.alive && d.spawnAt[me.id] == mine[0] && atFirst < 14 && captured,
              String(format: "%.1f m from it", atFirst))
        check("the player on foot at their own end, the HOWDAH in hand", me.alive && me.mechID == nil && (me.squad == 0 ? me.pos.x < -150 : me.pos.x > 150)
              && me.sidearm == .pistolShotgun && me.primary == nil)
        shot("downpour_opening")

        // Down: the map again, another station clicked, and back there when the wait is up.
        if let them = game.soldiers.first(where: { !$0.npc && $0.squad != me.squad }) {
            game.kill(me, by: them, weapon: "Rifle", headshot: false)
            frame(3)
            check("down: the picker again, the first still picked, the pointer free", game.downpourWaiting(me) && game.downpourPicked(me) == mine[0] && !captured
                  && hud.pickerRects.contains { $0.k == mine[2] })
            shot("downpour_pick_back")
            check("station 3's row clicked: picked, still waiting out the time", clickAt(hud.pickerRects.last { $0.k == mine[2] }?.rect)
                  && d.spawnAt[me.id] == mine[2] && !me.alive)
            var waited = 0
            while !me.alive && waited < Int(Downpour.respawnTime * 60) + 30 {
                frame()
                waited += 1
            }
            let atThird = length(float2(me.pos.x - r.stations[mine[2]].pos.x, me.pos.z - r.stations[mine[2]].pos.z))
            check("back in there, the pointer taken again", me.alive && atThird < 14 && captured, String(format: "%.1f m from it, %.1f s", atThird, Float(waited) / 60))
            game.kill(me, by: them, weapon: "Rifle", headshot: false)
            frame(3)
            tap(kVK_ANSI_0)
            check("0: nearest the fight again", game.downpourPicked(me) == -1 && d.spawnAt[me.id] == nil)
            play(Downpour.respawnTime + 1) { me.alive }
        }

        // A minute and a half of real play, the player's hands a bot's.
        play(90)
        check("both sides lose lives", d.lives[0] < d.livesStart[0] && d.lives[1] < d.livesStart[1], "\(d.lives)")
        shot("downpour_fight")
        play(30) { me.alive && game.soldiers.contains { $0.npc && $0.alive && game.isEnemy(me, $0) && length($0.pos - me.pos) < 60 } }
        shot("downpour_street")

        // At their own station: the Buy key, the guns, a carbine.
        play(12) { me.alive && me.mechID == nil }
        let us = me.squad
        let home = game.sideStations(us).min { length(float2($0.pos.x, $0.pos.z) - Downpour.center) < length(float2($1.pos.x, $1.pos.z) - Downpour.center) }!
        let front = float2(sin(home.yaw), cos(home.yaw))
        let stand = float2(home.pos.x, home.pos.z) + front * 1.9
        me.pos = float3(stand.x, game.world.groundHeight(at: float3(stand.x, home.pos.y + 2, stand.y), radius: 0.2), stand.y)
        me.vel = .zero
        me.yaw = atan2(front.x, front.y)
        me.pitch = 0
        me.primary = nil
        if me.slot == 0 { me.slot = 1 }
        me.money = 60_000
        // Nothing else there to use instead: no mech of theirs, nor one standing empty by the station.
        for m in game.mechs where m.owner == me.id || length(float2(m.pos.x - home.pos.x, m.pos.z - home.pos.z)) < 40 {
            if let pilot = m.pilot.flatMap({ game.soldier($0) }) { game.leaveMech(pilot, m, ejected: false) }
        }
        game.mechs.removeAll { $0.owner == me.id || length(float2($0.pos.x - home.pos.x, $0.pos.z - home.pos.z)) < 40 }
        frame(3)
        // Reload's tap uses what is in front of them: the station.
        let buy = controls.keyboard["reload"] ?? kVK_ANSI_R
        tap(buy)
        check("Reload's tap at their own station: the shop, on the guns", hud.showBuy && buyCenter.isOpen && buyCenter.state.tab == .supplies && buyCenter.state.page == 0,
              "open \(hud.showBuy), can buy \(game.canBuy(me)), in a mech \(me.mechID != nil), alive \(me.alive), tab \(buyCenter.state.tab) page \(buyCenter.state.page)")
        shot("downpour_store_weapons")
        check("a carbine clicked: theirs", clickAt(buyCenter.rects["supply \(Downpour.gunCode + WeaponKind.carbine.rawValue)"]) && me.primary == .carbine)
        tap(kVK_Escape)
        check("Esc shuts it", !hud.showBuy)
        tap(buy)
        check("open again: straight to the gunsmith, on the carbine", buyCenter.isOpen && buyCenter.state.tab == .gunsmith && buyCenter.state.slot == 0)
        shot("downpour_store_gunsmith")
        // The weapon's key turns the page (a tap of it waits to see it isn't the first of two).
        let swap = controls.keyboard["swap"] ?? kVK_ANSI_Q
        for _ in 0..<3 {
            tap(swap)
            frame(30)
        }
        check("the pages turned to the garage, its mech's upgrades showing", buyCenter.state.tab == .supplies && buyCenter.state.page == 2 && buyCenter.showsMechUpgrades,
              "tab \(buyCenter.state.tab) page \(buyCenter.state.page)")
        check("SYLVARA picked", clickAt(buyCenter.rects["supply \(Killstreak.pickCode + Killstreak.index(of: .sylvara))"]) && game.downpourPick(me) == .sylvara
              && buyCenter.showsMechUpgrades)
        frame(2)
        check("its rifle's next mark clicked", clickAt(buyCenter.rects["mech row \(Mech.Features.cannon.rawValue)"]) && game.downpourGarage(me)?.mark(.cannon) == 2)
        shot("downpour_store_garage")
        let wallet = me.money
        check("CALL IT DOWN clicked: paid, and the shop shut to watch", clickAt(buyCenter.rects["call down"]) && !hud.showBuy
              && me.money == wallet - Mech.Spec.sylvara.price)
        guard let called = game.ownMech(me) else {
            check("their SYLVARA, called down", false)
            return false
        }
        check("their SYLVARA with its Mk II rifle, coming out of the sky", called.kind == .sylvara && called.mark(.cannon) == 2 && called.skyH > 0 && !called.landed)

        // Watch it: hanging over the skyline, called out; a shot shows its bubble; broken, it falls and crashes.
        func lookAtIt() {
            let to = called.pos + float3(0, called.dropLift + called.spec.hipHeight, 0) - me.eye
            me.yaw = atan2(-to.x, -to.z)
            me.pitch = asin(simd_clamp(to.y / length(to), -1, 1))
        }
        // Back from it, to see it whole.
        let away = float2(called.pos.x - stand.x, called.pos.z - stand.y)
        let back = stand - normalize(away) * 6
        me.pos = float3(back.x, game.world.groundHeight(at: float3(back.x, home.pos.y + 2, back.y), radius: 0.2), back.y)
        while called.dropT > called.skyFallTime + Mech.skyHold * 0.5 {
            lookAtIt()
            frame()
        }
        lookAtIt()
        check("called out across the top", game.skyCalloutShowing?.mech == called.id || game.skyCallouts.contains { $0.mech == called.id })
        shot("downpour_sky_hold")
        _ = game.strikeSkyBubble(called, 20_000, at: game.skyBubbleCenter(called))
        frame(2)
        lookAtIt()
        shot("downpour_sky_bubble_shot")
        check("a shot: its bubble shows, and holds", called.skyHeld && called.skyShield == Mech.skyShieldHealth - 20_000)
        _ = game.strikeSkyBubble(called, Mech.skyShieldHealth, at: game.skyBubbleCenter(called))
        for _ in 0..<Int(called.skyFallTime * 30) {
            lookAtIt()
            frame()
        }
        lookAtIt()
        shot("downpour_sky_falling")
        var n = 0
        while !called.landed && n < 600 {
            frame()
            n += 1
        }
        check("it lands", called.landed)
        frame(12)
        me.pitch = -0.02
        me.yaw = atan2(-(called.pos.x - me.pos.x), -(called.pos.z - me.pos.z))
        shot("downpour_sky_crash")
        frame(50)
        shot("downpour_sky_smoke")
        // Use beside it.
        me.pos = called.pos + float3(called.spec.radius + 1.2, 0, 0)
        me.pos.y = game.world.groundHeight(at: me.pos + float3(0, 2, 0), radius: 0.2)
        me.yaw = .pi / 2
        frame(2)
        let reload = controls.keyboard["reload"] ?? kVK_ANSI_R
        tap(reload)
        frame(70)
        check("Use beside it: in", me.mechID == called.id && called.pilot == me.id)
        // A little of it at the bot's hands, still in it.
        play(8) { me.mechID == nil }
        shot("downpour_in_the_sylvara")

        // Wrecked: thrown clear; then out, and back in with the carbine.
        if let them = game.soldiers.first(where: { !$0.npc && $0.squad != me.squad }) {
            if let m = game.mech(piloting: me) {
                game.wreckMech(m, by: them)
                frame(10)
                check("wrecked: thrown clear, alive", me.alive && me.mechID == nil)
                shot("downpour_thrown_clear")
            }
            if me.alive { game.kill(me, by: them, weapon: "Rifle", headshot: false) }
            frame(Int(Presenter.deathOrbitTime * 60) + 10)
            check("out, they wait to come back", !me.alive && d.back[me.id] != nil)
            shot("downpour_waiting")
            var n = 0
            while !me.alive && n < 60 * 8 {
                frame()
                n += 1
            }
            check("back in at one of their side's stations, with the carbine they bought", me.alive && me.mechID == nil && me.primary == .carbine
                  && game.sideStations(us).contains { length($0.pos - me.pos) < 14 }, String(format: "after %.1f s", Float(n) / 60))
            frame(20)
            shot("downpour_back_in")
        } else {
            check("a mech to wreck and someone to wreck it", false)
        }
        // A shield over their station, from the street outside, with shots lighting it where it stops them.
        if let m = game.mech(piloting: me) { game.leaveMech(me, m, ejected: false) }
        me.pos = float3(stand.x, game.world.groundHeight(at: float3(stand.x, home.pos.y + 2, stand.y), radius: 0.2), stand.y)
        me.vel = .zero
        me.money += Downpour.shieldPrice
        frame(2)
        check("STATION SHIELD bought there: a dome over it", game.buy(RoyaleShopItem.stationShield.rawValue) && !d.shields.isEmpty)
        // From the street round it with a clear view of the whole dome: nothing between, on the ground it stands on.
        let domeTop = home.pos + float3(0, 3.5, 0)
        let view = (0..<24).map { k -> float2 in
            let a = Float(k) / 24 * 2 * .pi
            return float2(home.pos.x, home.pos.z) + float2(sin(a), cos(a)) * (k % 2 == 0 ? 26 : 20)
        }.first { q in
            let y = game.world.groundHeight(at: float3(q.x, home.pos.y + 2, q.y), radius: 0.2)
            guard abs(y - home.pos.y) < 1.5 else { return false }
            let eye = float3(q.x, y + 1.6, q.y), to = domeTop - eye
            return game.world.raycast(origin: eye, dir: normalize(to), maxT: length(to))?.t == nil
        } ?? float2(home.pos.x, home.pos.z) + front * 20
        func lookAtDome() {
            me.pos = float3(view.x, game.world.groundHeight(at: float3(view.x, home.pos.y + 2, view.y), radius: 0.2), view.y)
            me.vel = .zero
            let to = home.pos + float3(0, 3.5, 0) - me.eye
            me.yaw = atan2(-to.x, -to.z)
            me.pitch = asin(simd_clamp(to.y / length(to), -1, 1))
        }
        for k in 0..<12 {
            lookAtDome()
            if k % 3 == 0 {
                let aim = home.pos + float3(Float(k / 3) * 2.2 - 3.3, 2 + Float(k / 3), 0)
                _ = game.shieldBlocks(aim, from: me.eye)
            }
            frame()
        }
        shot("downpour_station_shield")
        // Their lives running low: the count pulses.
        d.lives[us] = Downpour.livesLow - 1
        d.lostAt[us] = d.clock
        frame(4)
        shot("downpour_lives_low")

        // The storm lost: the player's side runs for the lake.
        play(30)
        play(20) { me.alive && me.mechID == nil }
        if let m = game.mech(piloting: me) { game.leaveMech(me, m, ejected: false) }
        // (Down at the moment the river begins, nobody comes back: they start it standing, at full health.)
        if !me.alive { game.downpourSpawn(me, d) }
        me.health = 100
        d.lives[1 - us] = Swift.max(d.lives[1 - us], d.lives[us] + 20)
        d.clock = Downpour.timeLimit - 0.05
        frame(3)
        check("time up, them ahead: the river", d.phase == .river && d.winner == 1 - us, "\(d.phase)")
        frame(30)
        shot("downpour_river_run")
        if me.alive {
            // Put them at the lake's edge, to go in on their own feet.
            let lake = Downpour.lakePoint(from: me.pos)
            me.pos = float3(lake.x, game.world.groundHeight(at: float3(lake.x, 40, lake.y - 18), radius: 0.2), lake.y - 18)
            me.yaw = .pi
            play(10) { d.escaped.contains(me.id) }
            check("in the water: away down the river", d.escaped.contains(me.id))
            frame(30)
            shot("downpour_made_river")
        } else {
            check("alive to run", false, "dead since the river began")
        }
        play(60) { d.phase == .over }
        frame(60)
        check("the river over: the result", d.phase == .over)
        shot("downpour_result")
        print(failures == 0 ? "All Downpour key checks passed" : "\(failures) Downpour key check(s) FAILED")
        return failures == 0
    }
}

extension GameView {
    /// `--ui-tour <dir>`: every menu, and each kind of match's HUD as it opens and again as busy as it gets (kill feed,
    /// chat, experience, a badge, a level, voices, the scoreboard, the pause menu), drawn offscreen, to look for UI drawn
    /// over other UI. With `--shot-size WxH` and `--overlap-report` (`UIAudit`). Nothing is saved: it plays as the
    /// self-test does.
    func uiTour(directory: String) {
        selfTesting = true
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        offscreenSize = CGSize(width: UIAudit.pixels(1920, 1080).w, height: UIAudit.pixels(1920, 1080).h)
        fixedFrameTime = 1 / 60
        controls = ControlSettings()
        controller.simulated = PadState()
        audio.muted = true
        settings = MatchSettings()
        loadMap(settings.map)
        game.settings = settings
        func frame(_ n: Int = 1) { for _ in 0..<n { draw(in: self) } }
        func shot(_ name: String) {
            frame(3)
            renderer.savePNG(to: "\(directory)/\(name).png")
        }
        presenter.showMenuCamera = true
        screen = .menu
        shot("menu")
        openSubmenu(.soldiers, from: .menu)
        shot("soldiers")
        screen = .multiplayer
        shot("multiplayer")
        openSubmenu(.bots, from: .menu)
        shot("bots")
        openSubmenu(.settings, from: .menu)
        settingsDevice = .keyboardMouse
        shot("settings_keyboard")
        settingsDevice = .controller
        shot("settings_controller")
        settingsDevice = nil
        openLocker()
        shot("locker")
        let longNames = ["Bartholomew_X", "Gavin", "Spencer", "Maximiliano", "Alex", "Sam"]
        for kind in GameKind.allCases {
            let tag = "\(kind)".lowercased()
            openSoloLobby()
            pickKind(kind)
            pickInput(.keyboardMouse)
            shot("lobby_\(tag)")
            startFromLobby()
            frame(4)
            guard screen == .playing else {
                print("\(tag): the match didn't start (\(screen))")
                continue
            }
            frame(150)
            shot("hud_\(tag)")
            // As busy as a moment gets.
            for i in 0..<6 {
                game.killFeed.append(KillEntry(killer: longNames[i], killerTeam: i % 2 == 0 ? .attackers : .defenders,
                                               victim: longNames[(i + 3) % 6], victimTeam: i % 2 == 0 ? .defenders : .attackers,
                                               weapon: ["rifle", "shotgun", "grenade", "katana", "sniper", "smg"][i], headshot: i % 3 == 0))
            }
            hud.chatShown = true
            for (i, line) in ["anyone got ammo", "mech coming from the north side of the river", "on my way", "gg"].enumerated() {
                game.chatLines.append(ChatLine(name: longNames[i], team: i % 2 == 0 ? .attackers : .defenders, text: line))
            }
            for r in [CareerReason.kill, .headshot, .capture, .roundWon, .kill] { hud.showCareer(r) }
            hud.showLevel(31, note: "NEW FINISH UNLOCKED")
            if let b = Badge.all.max(by: { $0.how.count < $1.how.count }) { hud.showBadge(b) }
            hud.talkers = ["Maximiliano", "Gavin"]
            hud.slotNotice = ("Inventory full: drop something first", 0)
            frame(20)
            shot("hud_\(tag)_busy")
            hud.showScoreboard = true
            shot("hud_\(tag)_scores")
            hud.showScoreboard = false
            screen = .paused
            shot("pause_\(tag)")
            openSubmenu(.settings, from: .paused)
            shot("settings_in_\(tag)")
            screen = .playing
            hud.talkers = []
            hud.slotNotice = nil
            returnToLobby()
            frame(2)
        }
    }
}
