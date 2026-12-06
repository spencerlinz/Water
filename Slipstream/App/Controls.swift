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
    /// The rocket or grenade launcher, carried as well as the main gun and the sidearm (`Launchers.swift`). A controller
    /// has no button for it: the main gun's, pressed with the main gun already in hand, takes it.
    case launcher
    /// The inventory (a battle royale's, Mech Royale's and zombie mode's: `InventoryScreen`). In a team match it does
    /// what Buy does.
    case inventory
    /// The selected heal used, and the next heal chosen (a royale's and zombie mode's).
    case healUse, healCycle
    /// The explosive slot: a tap uses the one selected; held, a wheel to choose from (`ExplosiveInput`).
    case explosive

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
        case .use: return "Plant, defuse, pick up"
        case .drop: return "Drop weapon"
        case .grenade: return "Throw a frag at once"
        case .flash: return "Throw a flashbang at once"
        case .swap: return "Swap to what you held last"
        case .primary: return "Main gun"
        case .sidearm: return "Sidearm"
        case .fragSlot: return "Frag grenade in hand"
        case .flashSlot: return "Flashbang in hand"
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
        case .healUse: return "Use the selected heal"
        case .healCycle: return "Next heal"
        case .explosive: return "Explosive (hold: wheel)"
        }
    }
}

enum PadButton: Int, CaseIterable {
    case a, b, x, y, leftBumper, rightBumper, leftTrigger, rightTrigger, leftStick, rightStick
    case dpadUp, dpadDown, dpadLeft, dpadRight, menu, view
}

/// One number for any physical input: key codes as they are, mouse buttons from 1000, controller from 2000.
enum InputCode {
    static func mouse(_ button: Int) -> Int { 1000 + button }
    static func pad(_ button: PadButton) -> Int { 2000 + button.rawValue }
    static func isPad(_ code: Int) -> Bool { code >= 2000 }

    static func label(_ code: Int) -> String {
        if code < 0 { return "-" }
        if code >= 2000 {
            guard let b = PadButton(rawValue: code - 2000) else { return "?" }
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

/// The player's controls and controller feel, saved between launches.
struct ControlSettings: Codable, Equatable {
    var keyboard: [String: Int] = ControlSettings.defaultKeyboard
    var pad: [String: Int] = ControlSettings.defaultPad
    /// Right-stick speed multiplier.
    var padSensitivity: Float = 1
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
        // The inventory's: I, and a heal used, the next heal and the explosive on keys nothing else has.
        "inventory": kVK_ANSI_I, "healUse": kVK_ANSI_K, "healCycle": kVK_ANSI_L, "explosive": kVK_ANSI_J,
    ]

    /// Movement and aim are on the sticks, so the movement actions have no controller button by default.
    static let defaultPad: [String: Int] = [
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
    /// main gun, 3 the sidearm, 4 a frag, 5 a flashbang.
    var layout: Int? = ControlSettings.currentLayout
    static let currentLayout = 4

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
        layout = ControlSettings.currentLayout
    }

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
