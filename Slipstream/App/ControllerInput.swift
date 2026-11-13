import GameController
import simd

/// What a controller is doing at this moment.
struct PadState: Equatable {
    var pressed = Set<PadButton>()
    var move = float2.zero
    var look = float2.zero
}

/// Reads the connected game controller (Xbox, PlayStation, or any other macOS recognises).
final class ControllerInput {
    /// Set by the automated tests in place of real hardware.
    var simulated: PadState?

    var connectedName: String? {
        if simulated != nil { return "Simulated controller" }
        guard let c = GCController.current ?? GCController.controllers().first, c.extendedGamepad != nil else { return nil }
        return c.vendorName ?? "Controller"
    }

    func read() -> PadState {
        if let s = simulated { return s }
        guard let pad = (GCController.current ?? GCController.controllers().first)?.extendedGamepad else { return PadState() }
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
        return s
    }
}

/// A stick's raw value with a dead zone removed, rescaled so it still reaches full travel.
/// How fast the right stick turns the view, as a share of full speed, from the stick past its (small, 8%) dead zone:
/// it starts at a floor, so the smallest push turns the view a little at once, and curves up to full.
func lookResponse(_ v: float2) -> float2 {
    let m = length(v)
    guard m > 0 else { return .zero }
    return v / m * (lookFloor + (1 - lookFloor) * pow(m, 1.4))
}
/// The turn speed just past the dead zone, as a share of full speed.
let lookFloor: Float = 0.08

func applyDeadZone(_ v: float2, _ zone: Float = 0.14) -> float2 {
    let m = length(v)
    guard m > zone else { return .zero }
    return v / m * saturate((m - zone) / (1 - zone))
}
