import Foundation
import simd

/// The ping key, as Apex has it: a tap pings what the crosshair is on, a second tap straight after is danger there,
/// and holding it opens a wheel of callouts, chosen by moving the mouse (or the right stick) toward one and letting go.
/// Let go in the middle and nothing is sent.
final class PingInput {
    /// The wheel is up: the view holds still and the mouse picks from it.
    private(set) var wheelOpen = false
    /// Where the mouse has gone since the wheel opened, in wheel radii (screen directions: y down).
    private(set) var wheelVector = float2.zero
    private var wasDown = false
    private var downFor: Float = 0
    /// This press was the second of a double tap, and has already pinged.
    private var used = false
    private var lastTap: Float = -10
    private var clock: Float = 0

    /// Held this long, the wheel opens.
    static let holdTime: Float = 0.22
    /// A second press within this long of letting go of the first is a double tap.
    static let doubleTapTime: Float = 0.32
    /// Mouse travel, in points, from the middle of the wheel to its edge.
    static let wheelTravel: Float = 90
    /// How far from the middle a choice needs to be to count.
    static let deadZone: Float = 0.3

    /// The wheel's choice, if the mouse has gone far enough toward one.
    var selection: Int? {
        guard wheelOpen, length(wheelVector) >= PingInput.deadZone else { return nil }
        return PingInput.sector(of: wheelVector)
    }

    /// Which of the wheel's choices a direction points at: 0 at the top, going clockwise.
    static func sector(of v: float2) -> Int {
        let n = PingKind.wheel.count
        // Clockwise from straight up on the screen (y down).
        var a = atan2(v.x, -v.y)
        if a < 0 { a += 2 * .pi }
        let step = 2 * Float.pi / Float(n)
        return Int((a / step).rounded()) % n
    }

    /// One frame. `down` is whether the key is held; `look` is the mouse's movement this frame in points (y down) plus
    /// the stick's, which only counts while the wheel is open. Returns what to ping, if anything.
    func step(down: Bool, look: float2, dt: Float) -> PingIntent? {
        clock += dt
        defer { wasDown = down }
        if down && !wasDown {
            downFor = 0
            used = false
            if clock - lastTap < PingInput.doubleTapTime {
                lastTap = -10
                used = true
                return .danger
            }
            return nil
        }
        if down {
            downFor += dt
            if !used && !wheelOpen && downFor >= PingInput.holdTime {
                wheelOpen = true
                wheelVector = .zero
            }
            if wheelOpen {
                wheelVector += look / PingInput.wheelTravel
                let l = length(wheelVector)
                if l > 1 { wheelVector /= l }
            }
            return nil
        }
        if wasDown {
            if wheelOpen {
                let choice = selection
                wheelOpen = false
                wheelVector = .zero
                return choice.map { PingIntent.wheel(PingKind.wheel[$0]) }
            }
            if used { return nil }
            lastTap = clock
            return .quick
        }
        return nil
    }

    /// Opens the wheel pointing at a choice, for pictures of it.
    func showWheel(pointing at: Int?) {
        wheelOpen = true
        guard let i = at else {
            wheelVector = .zero
            return
        }
        let a = Float(i) * 2 * .pi / Float(PingKind.wheel.count)
        wheelVector = float2(sin(a), -cos(a)) * 0.8
    }

    /// Lets go of everything (a menu opened, the player died).
    func reset() {
        wheelOpen = false
        wheelVector = .zero
        wasDown = false
        used = false
    }
}
