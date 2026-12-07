import CoreHaptics
import GameController
import simd

/// What a controller is doing at this moment.
struct PadState: Equatable {
    var pressed = Set<PadButton>()
    var move = float2.zero
    var look = float2.zero
}

/// Whose buttons a controller has: what its buttons are called and drawn as (`InputCode.label`).
enum PadStyle: Equatable {
    /// Xbox's, and any other controller's: A, B, X, Y, the bumpers and triggers.
    case xbox
    /// PlayStation 5's: cross, circle, square, triangle, L1/R1, L2/R2, Options and Create.
    case dualSense
    /// PlayStation 4's: the same, with Share in Create's place.
    case dualShock

    var isPlayStation: Bool { self != .xbox }
}

/// Reads the connected game controller (Xbox, PlayStation, or any other macOS recognises), and makes it rumble.
final class ControllerInput {
    /// Set by the automated tests in place of real hardware. While a test drives it, the real controller (if one is
    /// plugged in) is never read or shaken.
    var simulated: PadState?
    /// A test pulling the simulated controller's cable out.
    var simulatedUnplugged = false
    /// Every rumble asked for while simulated, newest last: (strength 0-1, seconds).
    private(set) var simulatedRumbles: [(Float, Float)] = []

    private var device: GCController? {
        guard simulated == nil else { return nil }
        guard let c = GCController.current ?? GCController.controllers().first, c.extendedGamepad != nil else { return nil }
        return c
    }

    /// What the simulated controller is: tests set it to see a PlayStation controller's names.
    var simulatedStyle = PadStyle.xbox

    /// The kind of controller in use: the one last touched, of those connected. Xbox's names for anything else.
    var style: PadStyle {
        if simulated != nil { return simulatedStyle }
        guard let c = device else { return .xbox }
        return ControllerInput.style(of: c)
    }

    static func style(of c: GCController) -> PadStyle {
        if c.extendedGamepad is GCDualSenseGamepad { return .dualSense }
        if c.extendedGamepad is GCDualShockGamepad { return .dualShock }
        // A PlayStation controller macOS reads only as a generic one still says what it is.
        let category = c.productCategory.lowercased()
        if category.contains("dualsense") { return .dualSense }
        if category.contains("dualshock") || category.contains("playstation") { return .dualShock }
        return .xbox
    }

    /// A controller is plugged in (or paired) and can play.
    var connected: Bool { simulated != nil ? !simulatedUnplugged : device != nil }

    var connectedName: String? {
        if simulated != nil { return simulatedUnplugged ? nil : "Simulated controller" }
        guard let c = device else { return nil }
        return c.vendorName ?? "Controller"
    }

    func read() -> PadState {
        if let s = simulated { return simulatedUnplugged ? PadState() : s }
        guard let pad = device?.extendedGamepad else { return PadState() }
        var s = PadState()
        s.move = float2(pad.leftThumbstick.xAxis.value, pad.leftThumbstick.yAxis.value)
        s.look = float2(pad.rightThumbstick.xAxis.value, pad.rightThumbstick.yAxis.value)
        func set(_ b: PadButton, _ down: Bool?) { if down == true { s.pressed.insert(b) } }
        set(.a, pad.buttonA.isPressed)
        set(.b, pad.buttonB.isPressed)
        set(.x, pad.buttonX.isPressed)
        set(.y, pad.buttonY.isPressed)
        set(.leftBumper, pad.leftShoulder.isPressed)
        set(.rightBumper, pad.rightShoulder.isPressed)
        set(.leftTrigger, pad.leftTrigger.isPressed)
        set(.rightTrigger, pad.rightTrigger.isPressed)
        set(.leftStick, pad.leftThumbstickButton?.isPressed)
        set(.rightStick, pad.rightThumbstickButton?.isPressed)
        set(.dpadUp, pad.dpad.up.isPressed)
        set(.dpadDown, pad.dpad.down.isPressed)
        set(.dpadLeft, pad.dpad.left.isPressed)
        set(.dpadRight, pad.dpad.right.isPressed)
        set(.menu, pad.buttonMenu.isPressed)
        set(.view, pad.buttonOptions?.isPressed)
        if let ps = pad as? GCDualSenseGamepad {
            set(.touchpad, ps.touchpadButton.isPressed)
        } else if let ps = pad as? GCDualShockGamepad {
            set(.touchpad, ps.touchpadButton.isPressed)
        }
        return s
    }

    // MARK: rumble

    private var engine: CHHapticEngine?
    private weak var engineFor: GCController?
    private var engineBroken = false

    /// One buzz: `strength` 0 to 1 (already scaled by the player's vibration setting), `sharpness` 0 (a deep thud) to 1
    /// (a crisp tick), for `seconds`. Does nothing on a controller without rumble.
    func rumble(_ strength: Float, sharpness: Float = 0.5, seconds: Float) {
        let amount = Swift.min(Swift.max(strength, 0), 1)
        guard amount > 0.01, seconds > 0 else { return }
        if simulated != nil {
            simulatedRumbles.append((amount, seconds))
            if simulatedRumbles.count > 200 { simulatedRumbles.removeFirst(100) }
            return
        }
        guard let c = device, let engine = hapticEngine(for: c) else { return }
        let event = CHHapticEvent(eventType: .hapticContinuous, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: amount),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: Swift.min(Swift.max(sharpness, 0), 1)),
        ], relativeTime: 0, duration: TimeInterval(seconds))
        do {
            let player = try engine.makePlayer(with: try CHHapticPattern(events: [event], parameters: []))
            try player.start(atTime: CHHapticTimeImmediate)
        } catch {
            // The engine stops when the controller sleeps or is unplugged: start it again next time.
            self.engine = nil
        }
    }

    private func hapticEngine(for c: GCController) -> CHHapticEngine? {
        if let e = engine, engineFor === c { return e }
        guard !engineBroken || engineFor !== c else { return nil }
        engineFor = c
        guard let e = c.haptics?.createEngine(withLocality: .default) else {
            engineBroken = true
            return nil
        }
        do {
            try e.start()
        } catch {
            engineBroken = true
            return nil
        }
        e.stoppedHandler = { [weak self] _ in self?.engine = nil }
        e.resetHandler = { [weak self] in self?.engine = nil }
        engineBroken = false
        engine = e
        return e
    }
}

/// How fast the right stick turns the view, as a share of full speed, for a stick already past its dead zone
/// (`applyDeadZone`): by the player's chosen curve (`StickCurve`). The standard one starts at a floor, so the smallest
/// push turns the view a little at once, and curves up to full.
func lookResponse(_ v: float2, curve: StickCurve = .standard) -> float2 {
    let m = length(v)
    guard m > 0 else { return .zero }
    return v / m * curve.speed(Swift.min(m, 1))
}
/// The turn speed just past the dead zone, as a share of full speed.
let lookFloor: Float = 0.08

/// A stick's raw value with a dead zone removed, rescaled so it still reaches full travel.
func applyDeadZone(_ v: float2, _ zone: Float = 0.14) -> float2 {
    let m = length(v)
    guard m > zone else { return .zero }
    return v / m * saturate((m - zone) / (1 - zone))
}
