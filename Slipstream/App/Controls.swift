import Carbon.HIToolbox
import Foundation

/// Everything a player can do, each with one keyboard-or-mouse input and one controller input.
enum GameAction: String, CaseIterable, Codable {
    case forward, back, left, right, jump, crouch
    /// Saved as "walk", the name it had in Strike, so bindings people chose carry over.
    case sprint = "walk"
    case fire, scope, reload, use, drop, sidearm, primary, fragSlot, flashSlot, swap, grenade, flash, buy, scores, spectateView, chat, talk
    /// Tap, double tap or hold for the wheel (`PingInput.swift`). The middle mouse button pings too, while it isn't bound
    /// to anything else.
    case ping
    /// The knife, from whatever is in hand (`Knife.swift`). Dead, it changes the spectate view as well.
    case melee
    /// The knife taken in hand, the guns put away: the trigger cuts with it (`Knife.swift`).
    case knife
    /// The rocket or grenade launcher, carried as well as the main gun and the sidearm (`Launchers.swift`). On a
    /// controller, holding Y.
    case launcher
    /// A smoke grenade taken in hand, and one thrown at once (`Smoke.swift`). The flashbang's key throws one too when
    /// there is no flashbang, and the frag's when there is neither.
    case smokeSlot, smoke
    /// The inventory (a battle royale's, Mech Royale's and zombie mode's: `InventoryScreen`). In a team match it does
    /// what Buy does.
    case inventory
    /// The selected heal used, and the next heal chosen (a royale's and zombie mode's).
    case healUse, healCycle
    /// The explosive slot: a tap uses the one selected (frag, flashbang or smoke); held, a wheel to choose from
    /// (`ExplosiveInput`).
    case explosive
    /// Charge mode's charge taken in hand, to plant with the trigger (`ChargeInHand.swift`). The inventory's button does
    /// it too; on a controller that is the only way.
    case charge

    var title: String {
        switch self {
        case .forward: return "Move forward"
        case .back: return "Move back"
        case .left: return "Move left"
        case .right: return "Move right"
        case .jump: return "Jump"
        case .crouch: return "Crouch"
        case .sprint: return "Sprint"
        case .fire: return "Fire"
        case .scope: return "Aim down sights"
        case .reload: return "Reload"
        case .use: return "Use: pick up, revive, defuse"
        case .drop: return "Drop weapon"
        case .grenade: return "Throw a grenade at once"
        case .flash: return "Throw a flashbang (or smoke) at once"
        case .smoke: return "Throw a smoke at once"
        case .swap: return "Swap to what you held last"
        case .primary: return "Main gun"
        case .sidearm: return "Sidearm"
        case .fragSlot: return "Frag grenade in hand"
        case .flashSlot: return "Flashbang in hand"
        case .smokeSlot: return "Smoke grenade in hand"
        case .buy: return "Buy menu"
        case .scores: return "Scoreboard"
        case .spectateView: return "Change spectate view"
        case .chat: return "Chat"
        case .talk: return "Talk to your team (hold)"
        case .ping: return "Ping (hold: wheel)"
        case .melee: return "Knife (quick melee)"
        case .knife: return "Knife in hand"
        case .launcher: return "Rocket or grenade launcher"
        case .inventory: return "Inventory"
        case .healUse: return "Heal (hold: wheel)"
        case .healCycle: return "Next heal"
        case .explosive: return "Explosive (hold: wheel)"
        case .charge: return "The charge in hand"
        }
    }

    /// The title on one device's list. Where Use has no input of its own, Reload does both (Apex's way: `GameView`).
    func title(sharingUse: Bool) -> String {
        switch self {
        case .reload where sharingUse: return "Reload, or use what's in front of you"
        default: return title
        }
    }

    /// Movement is on the left stick and typing on the keyboard: these have no place on a controller's list.
    var onController: Bool {
        switch self {
        case .forward, .back, .left, .right, .chat: return false
        default: return true
        }
    }
}

/// How long a controller button is held before its hold counts (`InputCode.padHold`), and how long when choosing a
/// binding (so a tap isn't taken for a hold); and how soon after a tap a second one makes a double tap
/// (`InputCode.padDouble`).
enum ControllerHolds {
    static let time: Float = 0.25
    static let captureTime: Float = 0.45
    static let doubleTap: Float = 0.3
}

enum PadButton: Int, CaseIterable {
    case a, b, x, y, leftBumper, rightBumper, leftTrigger, rightTrigger, leftStick, rightStick
    case dpadUp, dpadDown, dpadLeft, dpadRight, menu, view
}

/// One number for any physical input: key codes as they are, mouse buttons from 1000, controller from 2000.
enum InputCode {
    static func mouse(_ button: Int) -> Int { 1000 + button }
    static func pad(_ button: PadButton) -> Int { 2000 + button.rawValue }
    /// A controller button held down (`ControllerHolds`): the same button's tap is then only a tap.
    static func padHold(_ button: PadButton) -> Int { 2100 + button.rawValue }
    /// A controller button tapped twice quickly (`ControllerHolds.doubleTap`): the first tap still does what a tap
    /// does, and the second does this instead.
    static func padDouble(_ button: PadButton) -> Int { 2200 + button.rawValue }
    static func isPad(_ code: Int) -> Bool { code >= 2000 }
    static func isPadHold(_ code: Int) -> Bool { code >= 2100 && code < 2200 }
    static func isPadDouble(_ code: Int) -> Bool { code >= 2200 }
    /// The button behind a controller code, tapped, held or tapped twice.
    static func padButton(_ code: Int) -> PadButton? {
        code >= 2000 ? PadButton(rawValue: (code - 2000) % 100) : nil
    }

    static func label(_ code: Int) -> String {
        if code < 0 { return "-" }
        if code >= 2000 {
            guard let b = padButton(code) else { return "?" }
            if isPadHold(code) { return "Hold " + label(pad(b)) }
            if isPadDouble(code) { return "Double-tap " + label(pad(b)) }
            switch b {
            case .a: return "A"
            case .b: return "B"
            case .x: return "X"
            case .y: return "Y"
            case .leftBumper: return "LB"
            case .rightBumper: return "RB"
            case .leftTrigger: return "LT"
            case .rightTrigger: return "RT"
            case .leftStick: return "L3"
            case .rightStick: return "R3"
            case .dpadUp: return "D-pad up"
            case .dpadDown: return "D-pad down"
            case .dpadLeft: return "D-pad left"
            case .dpadRight: return "D-pad right"
            case .menu: return "Menu"
            case .view: return "View"
            }
        }
        if code >= 1000 {
            switch code - 1000 {
            case 0: return "Left click"
            case 1: return "Right click"
            case 2: return "Middle click"
            default: return "Mouse \(code - 1000 + 1)"
            }
        }
        return keyNames[code] ?? "Key \(code)"
    }

    private static let keyNames: [Int: String] = [
        kVK_ANSI_A: "A", kVK_ANSI_B: "B", kVK_ANSI_C: "C", kVK_ANSI_D: "D", kVK_ANSI_E: "E", kVK_ANSI_F: "F", kVK_ANSI_G: "G",
        kVK_ANSI_H: "H", kVK_ANSI_I: "I", kVK_ANSI_J: "J", kVK_ANSI_K: "K", kVK_ANSI_L: "L", kVK_ANSI_M: "M", kVK_ANSI_N: "N",
        kVK_ANSI_O: "O", kVK_ANSI_P: "P", kVK_ANSI_Q: "Q", kVK_ANSI_R: "R", kVK_ANSI_S: "S", kVK_ANSI_T: "T", kVK_ANSI_U: "U",
        kVK_ANSI_V: "V", kVK_ANSI_W: "W", kVK_ANSI_X: "X", kVK_ANSI_Y: "Y", kVK_ANSI_Z: "Z",
        kVK_ANSI_0: "0", kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3", kVK_ANSI_4: "4", kVK_ANSI_5: "5",
        kVK_ANSI_6: "6", kVK_ANSI_7: "7", kVK_ANSI_8: "8", kVK_ANSI_9: "9",
        kVK_Space: "Space", kVK_Return: "Return", kVK_Tab: "Tab", kVK_Delete: "Delete", kVK_ForwardDelete: "Fwd delete",
        kVK_Shift: "Shift", kVK_RightShift: "Right shift", kVK_Control: "Ctrl", kVK_RightControl: "Right ctrl",
        kVK_Option: "Option", kVK_RightOption: "Right option", kVK_CapsLock: "Caps lock",
        kVK_UpArrow: "Up", kVK_DownArrow: "Down", kVK_LeftArrow: "Left", kVK_RightArrow: "Right",
        kVK_ANSI_Minus: "-", kVK_ANSI_Equal: "=", kVK_ANSI_LeftBracket: "[", kVK_ANSI_RightBracket: "]", kVK_ANSI_Backslash: "\\",
        kVK_ANSI_Semicolon: ";", kVK_ANSI_Quote: "'", kVK_ANSI_Comma: ",", kVK_ANSI_Period: ".", kVK_ANSI_Slash: "/", kVK_ANSI_Grave: "`",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8",
        kVK_Home: "Home", kVK_End: "End", kVK_PageUp: "Page up", kVK_PageDown: "Page down",
    ]
}

/// Which hands a match is played with. Chosen in the lobby before each match; for the match, only that one plays
/// (`GameView.matchInput`). Menus take both.
enum InputDevice: Int, Codable, CaseIterable {
    case keyboardMouse = 0, controller = 1

    var title: String { self == .controller ? "CONTROLLER" : "KEYBOARD & MOUSE" }
    /// A few letters for the lobby's list of who is playing.
    var tag: String { self == .controller ? "CONTROLLER" : "MOUSE" }
}

/// How hard the right stick turns the view for how far it is pushed, past its dead zone.
enum StickCurve: Int, CaseIterable, Codable {
    /// A small floor, then a gentle curve: fine aim near the middle, full speed well before the edge.
    case standard = 0
    /// Straight in proportion to the push.
    case linear = 1
    /// Slow over most of the travel, fast only near the edge: for small corrections at range.
    case precise = 2

    var title: String {
        switch self {
        case .standard: return "STANDARD"
        case .linear: return "LINEAR"
        case .precise: return "PRECISE"
        }
    }

    /// Share of full speed for a push `m` from 0 (just past the dead zone) to 1 (all the way over).
    func speed(_ m: Float) -> Float {
        guard m > 0 else { return 0 }
        switch self {
        case .standard: return lookFloor + (1 - lookFloor) * pow(m, 1.4)
        case .linear: return lookFloor + (1 - lookFloor) * m
        case .precise: return 0.03 + 0.97 * pow(m, 2.2)
        }
    }
}

/// The player's controls and controller feel, saved between launches. Everything added after the first version is
/// optional, so settings saved before it still load (and take its default).
struct ControlSettings: Codable, Equatable {
    var keyboard: [String: Int] = ControlSettings.defaultKeyboard
    var pad: [String: Int] = ControlSettings.defaultPad
    /// Right-stick speed at the hip, as a multiplier.
    var padSensitivity: Float = 1
    /// Right-stick speed when aimed, through any sight or scope, on the same scale; nil is the same as the hip's. Aimed,
    /// the turn is also slowed by just as much as the view is brought in, so a 6x scope moves the picture as the hip does.
    var padAdsSensitivityValue: Float?
    var padAdsSensitivity: Float { padAdsSensitivityValue ?? padSensitivity }
    /// Mouse turn when aimed, in radians a point like the hip's (`GameView.sensitivity`); nil is the same as the hip's.
    var mouseAdsSensitivityValue: Float?
    /// How much faster the view turns with the stick held right over, on top of the base speed: 0.8 is nearly
    /// twice as fast. Optional so that settings saved before it existed still load.
    var padBoost: Float?
    /// Voice chat off: nothing said, nothing heard. Optional for the same reason.
    var voiceOff: Bool?
    var voiceOn: Bool { voiceOff != true }
    var fullStickBoost: Float { padBoost ?? 0.8 }
    /// 0 off, 1 low, 2 normal, 3 strong.
    var aimAssistLevel = 2
    var invertY = false
    /// Sprint stays on after a press, until they stop moving forward, crouch or press it again. Optional so that
    /// settings saved before it existed still load.
    var toggleSprintOn: Bool?
    var toggleSprint: Bool { toggleSprintOn == true }
    /// Sprint whenever moving forward; holding the sprint key jogs instead. Optional for the same reason, and wins
    /// over toggle sprint.
    var autoSprintOn: Bool?
    var autoSprint: Bool { autoSprintOn == true }
    /// The sticks' dead zones, as a share of their travel: how far each is pushed before it counts.
    var moveDeadZoneValue: Float?
    var lookDeadZoneValue: Float?
    var moveDeadZone: Float { moveDeadZoneValue ?? 0.14 }
    var lookDeadZone: Float { lookDeadZoneValue ?? 0.08 }
    static let deadZoneRange: ClosedRange<Float> = 0.02...0.3
    var stickCurveValue: Int?
    var stickCurve: StickCurve { StickCurve(rawValue: stickCurveValue ?? 0) ?? .standard }
    /// Controller vibration: 0 off, 1 low, 2 normal, 3 strong.
    var vibrationLevelValue: Int?
    var vibrationLevel: Int { Swift.min(Swift.max(vibrationLevelValue ?? 2, 0), 3) }
    var vibrationStrength: Float { [0, 0.45, 0.8, 1.15][vibrationLevel] }
    /// What the last match was played with: the lobby offers it first next time.
    var playWithValue: Int?
    var playWith: InputDevice? { playWithValue.flatMap(InputDevice.init(rawValue:)) }
    static let padSensitivityRange: ClosedRange<Float> = 0.3...2.5

    static let defaultKeyboard: [String: Int] = [
        "forward": kVK_ANSI_W, "back": kVK_ANSI_S, "left": kVK_ANSI_A, "right": kVK_ANSI_D,
        "jump": kVK_Space, "crouch": kVK_Control, "walk": kVK_Shift,
        "fire": InputCode.mouse(0), "scope": kVK_ANSI_F, "reload": kVK_ANSI_R, "use": kVK_ANSI_E, "drop": kVK_ANSI_G, "grenade": kVK_ANSI_T, "flash": kVK_ANSI_X,
        "swap": kVK_ANSI_Q, "knife": kVK_ANSI_1, "primary": kVK_ANSI_2, "sidearm": kVK_ANSI_3, "fragSlot": kVK_ANSI_4, "flashSlot": kVK_ANSI_5,
        "buy": kVK_ANSI_B, "scores": kVK_Tab,
        "spectateView": kVK_ANSI_N, "chat": kVK_ANSI_Y, "talk": kVK_ANSI_C, "ping": kVK_ANSI_Z,
        // V is the knife, and dead it changes the spectate view as it always did (N does too).
        "melee": kVK_ANSI_V,
        // The launcher: every number key is something already (5 to 8 the heals in a royale).
        "launcher": kVK_ANSI_H,
        // A smoke in hand on 6 (a heal in a royale: there 4 pressed again takes it, or X throws one at once), and thrown at
        // once on a mouse's side button.
        "smokeSlot": kVK_ANSI_6, "smoke": InputCode.mouse(3),
        // The inventory's: I, and a heal used, the next heal and the explosive on keys nothing else has.
        "inventory": kVK_ANSI_I, "healUse": kVK_ANSI_K, "healCycle": kVK_ANSI_L, "explosive": kVK_ANSI_J,
        // Charge mode: the charge in hand (in a royale 7 is a heal, and there is no charge).
        "charge": kVK_ANSI_7,
    ]

    /// Movement and aim are on the sticks, so the movement actions have no controller button by default. A button
    /// can carry one action tapped, another held (`InputCode.padHold`) and a third tapped twice (`InputCode.padDouble`).
    /// Laid out after Apex Legends' controller, to need as few buttons as can be:
    /// - X reloads, and with something in front of you to use (a gun or loot to pick up, a death box, a teammate to
    ///   revive, a charge to defuse, a mech to climb into) uses it instead: Use has no button of its own. Held, X drops.
    /// - Y the weapons: tapped, the other gun; tapped twice, the knife; held, the launcher.
    /// - RB pings (tapped twice, an enemy; held, the wheel). LB, where Apex has the tactical, throws the selected
    ///   grenade at once; R3 is the knife's quick strike.
    /// - D-pad up heals (held: the heal wheel), right the explosive (held: its wheel). Left and down are free.
    /// - View the inventory (Buy in a team match), held the scoreboard.
    static let defaultPad: [String: Int] = [
        "jump": InputCode.pad(.a), "crouch": InputCode.pad(.b), "walk": InputCode.pad(.leftStick),
        "fire": InputCode.pad(.rightTrigger), "scope": InputCode.pad(.leftTrigger),
        "reload": InputCode.pad(.x), "drop": InputCode.padHold(.x),
        "swap": InputCode.pad(.y), "knife": InputCode.padDouble(.y), "launcher": InputCode.padHold(.y),
        "ping": InputCode.pad(.rightBumper), "grenade": InputCode.pad(.leftBumper), "melee": InputCode.pad(.rightStick),
        "healUse": InputCode.pad(.dpadUp), "explosive": InputCode.pad(.dpadRight),
        "inventory": InputCode.pad(.view), "scores": InputCode.padHold(.view),
    ]

    /// The controller's buttons as they came in layout 5, to tell a map nobody changed from one they chose.
    static let layout5Pad: [String: Int] = [
        "jump": InputCode.pad(.a), "crouch": InputCode.pad(.b), "walk": InputCode.pad(.leftStick),
        "fire": InputCode.pad(.rightTrigger), "scope": InputCode.pad(.leftTrigger), "reload": InputCode.pad(.x), "use": InputCode.pad(.rightBumper),
        "drop": InputCode.padHold(.x), "grenade": InputCode.pad(.rightStick),
        "swap": InputCode.pad(.y), "knife": InputCode.padDouble(.y), "launcher": InputCode.padHold(.y),
        "ping": InputCode.pad(.dpadUp), "scores": InputCode.padHold(.view), "inventory": InputCode.pad(.view),
        "healUse": InputCode.pad(.dpadDown), "healCycle": InputCode.pad(.dpadLeft), "explosive": InputCode.pad(.dpadRight),
        "melee": InputCode.pad(.leftBumper),
    ]

    /// The controller's buttons as they came before layout 5, to tell a map nobody changed from one they chose.
    static let layout4Pad: [String: Int] = [
        "jump": InputCode.pad(.a), "crouch": InputCode.pad(.b), "walk": InputCode.pad(.leftStick),
        "fire": InputCode.pad(.rightTrigger), "scope": InputCode.pad(.leftTrigger), "reload": InputCode.pad(.x), "use": InputCode.pad(.rightBumper),
        "drop": InputCode.pad(.dpadDown), "grenade": InputCode.pad(.rightStick), "swap": InputCode.pad(.y), "primary": InputCode.pad(.dpadLeft), "sidearm": InputCode.pad(.dpadRight),
        "buy": InputCode.pad(.dpadUp), "scores": InputCode.pad(.view),
        "melee": InputCode.pad(.leftBumper),
    ]

    private static let key = "controlSettings"

    static func load() -> ControlSettings {
        guard let data = UserDefaults.standard.data(forKey: key),
              var s = try? JSONDecoder().decode(ControlSettings.self, from: data) else { return ControlSettings() }
        s.bringUpToDate()
        s.addMissingDefaults()
        return s
    }

    /// Which arrangement of the number keys these settings were saved under. 2: 1 the sidearm, 2 the main gun, 3 a
    /// frag, 4 a flashbang. 3: V (LB) the knife, which changes the spectate view as well. 4: 1 the knife in hand, 2 the
    /// main gun, 3 the sidearm, 4 a frag, 5 a flashbang. 5: the controller's d-pad and View button for the inventory,
    /// ping on d-pad up, drop and the launcher on X and Y held. 6: the controller laid out after Apex Legends (Use on X
    /// with Reload, ping on RB, the grenade on LB, the knife on R3, heals on d-pad up).
    var layout: Int? = ControlSettings.currentLayout
    static let currentLayout = 6

    /// Settings saved when 1 was the main gun and 2 the sidearm, and never changed from that, take the new order.
    /// Anyone who chose their own keys keeps them.
    mutating func bringUpToDate() {
        guard (layout ?? 1) < ControlSettings.currentLayout else { return }
        if (layout ?? 1) < 2 && keyboard["primary"] == kVK_ANSI_1 && keyboard["sidearm"] == kVK_ANSI_2 {
            keyboard["primary"] = kVK_ANSI_2
            keyboard["sidearm"] = kVK_ANSI_1
        }
        // The spectate view's old keys go to the knife, which still changes the view while dead; the view gets N.
        if keyboard["melee"] == nil && keyboard["spectateView"] == kVK_ANSI_V {
            keyboard["spectateView"] = keyboard.values.contains(kVK_ANSI_N) ? nil : kVK_ANSI_N
            keyboard["melee"] = kVK_ANSI_V
        }
        if pad["melee"] == nil && pad["spectateView"] == InputCode.pad(.leftBumper) {
            pad["spectateView"] = nil
            pad["melee"] = InputCode.pad(.leftBumper)
        }
        // The number keys as they came (1 sidearm, 2 main gun, 3 frag, 4 flashbang), 5 free: the knife takes 1 and the
        // rest move along one.
        // (Saved before the grenades had keys, they have none yet.)
        if (layout ?? 1) < 4 && keyboard["knife"] == nil && keyboard["sidearm"] == kVK_ANSI_1 && keyboard["primary"] == kVK_ANSI_2
            && (keyboard["fragSlot"] ?? kVK_ANSI_3) == kVK_ANSI_3 && (keyboard["flashSlot"] ?? kVK_ANSI_4) == kVK_ANSI_4
            && !keyboard.values.contains(kVK_ANSI_5) {
            keyboard["knife"] = kVK_ANSI_1
            keyboard["sidearm"] = kVK_ANSI_3
            keyboard["fragSlot"] = kVK_ANSI_4
            keyboard["flashSlot"] = kVK_ANSI_5
        }
        // The controller's map as it came: each button still where it was put goes where it is now (or nowhere, the
        // main gun and the sidearm, which Y swaps between). Buttons the player moved are left alone, and nothing new
        // takes one of theirs.
        if (layout ?? 1) < 5 { movePad(from: ControlSettings.layout4Pad, to: ControlSettings.layout5Pad) }
        if (layout ?? 1) < 6 { movePad(from: ControlSettings.layout5Pad, to: ControlSettings.defaultPad) }
        layout = ControlSettings.currentLayout
    }

    /// One layout of the controller to the next: each button still where the old layout put it goes where the new one
    /// does (or nowhere). Buttons the player moved are left alone, and nothing new takes one of theirs.
    private mutating func movePad(from old: [String: Int], to new: [String: Int]) {
        var moved = pad
        for (action, code) in old where pad[action] == code {
            moved[action] = nil
        }
        let theirs = Set(moved.values)
        for (action, code) in old where pad[action] == code {
            if let now = new[action], !theirs.contains(now) { moved[action] = now }
        }
        pad = moved
    }

    /// Use has no input of its own on this device: Reload does both, using what's in front of them when there's
    /// something to use (`GameView`).
    func reloadUses(pad: Bool) -> Bool { (pad ? padCode(.use) : keyboardCode(.use)) < 0 }

    /// Settings saved before an action existed don't mention it: it gets its usual input, if that's still free.
    mutating func addMissingDefaults() {
        for (action, code) in ControlSettings.defaultKeyboard where keyboard[action] == nil && !keyboard.values.contains(code) {
            keyboard[action] = code
        }
        for (action, code) in ControlSettings.defaultPad where pad[action] == nil && !pad.values.contains(code) {
            pad[action] = code
        }
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: ControlSettings.key) }
    }

    func keyboardCode(_ a: GameAction) -> Int { keyboard[a.rawValue] ?? -1 }
    func padCode(_ a: GameAction) -> Int { pad[a.rawValue] ?? -1 }

    func action(for code: Int) -> GameAction? {
        let map = InputCode.isPad(code) ? pad : keyboard
        guard let name = map.first(where: { $0.value == code })?.key else { return nil }
        return GameAction(rawValue: name)
    }

    /// Binds an input. If another action already used it, that action takes this one's old input instead.
    mutating func bind(_ action: GameAction, to code: Int) {
        if InputCode.isPad(code) {
            let old = pad[action.rawValue]
            if let other = pad.first(where: { $0.value == code })?.key { pad[other] = old }
            pad[action.rawValue] = code
        } else {
            let old = keyboard[action.rawValue]
            if let other = keyboard.first(where: { $0.value == code })?.key { keyboard[other] = old }
            keyboard[action.rawValue] = code
        }
    }

    var aimAssistStrength: Float { [0, 0.6, 1, 1.4][Swift.min(Swift.max(aimAssistLevel, 0), 3)] }
}
