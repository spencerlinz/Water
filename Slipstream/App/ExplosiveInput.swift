import Foundation
import simd

/// What the explosive slot's button did this frame (`ExplosiveInput`).
enum ExplosiveIntent: Equatable {
    /// A tap: the selected explosive used.
    case use
    /// Held, a choice on the wheel and let go: that one selected and taken in hand.
    case pick(Explosive)
}

/// The explosive slot's button, as the inventory has it: a tap uses the selected explosive (a grenade or a launcher in
/// hand, the mobile station planted), and holding it opens a wheel of all six, chosen by moving the mouse (or the right
/// stick) toward one and letting go. Let go in the middle and nothing changes. Laid out like the ping wheel
/// (`PingInput`), which it shares the feel of.
final class ExplosiveInput {
    private(set) var wheelOpen = false
    /// Where the mouse has gone since the wheel opened, in wheel radii (screen directions: y down).
    private(set) var wheelVector = float2.zero
    private var wasDown = false
    private var downFor: Float = 0

    /// The wheel's slices, clockwise from the top.
    static let wheel = Explosive.allCases

    /// The wheel's choice, if the mouse has gone far enough toward one.
    var selection: Explosive? {
        guard wheelOpen, length(wheelVector) >= PingInput.deadZone else { return nil }
        return ExplosiveInput.wheel[ExplosiveInput.sector(of: wheelVector)]
    }

    /// Which slice a direction points at: 0 at the top, going clockwise.
    static func sector(of v: float2) -> Int {
        let n = wheel.count
        var a = atan2(v.x, -v.y)
        if a < 0 { a += 2 * .pi }
        let step = 2 * Float.pi / Float(n)
        return Int((a / step).rounded()) % n
    }

    /// One frame. `down` is whether the button is held; `look` is the mouse's movement this frame in points (y down)
    /// plus the stick's, which only counts while the wheel is open.
    func step(down: Bool, look: float2, dt: Float) -> ExplosiveIntent? {
        defer { wasDown = down }
        if down && !wasDown {
            downFor = 0
            return nil
        }
        if down {
            downFor += dt
            if !wheelOpen && downFor >= PingInput.holdTime {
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
                return choice.map { .pick($0) }
            }
            return .use
        }
        return nil
    }

    /// Opens the wheel pointing at a choice, for pictures of it and tests.
    func showWheel(pointing at: Explosive?) {
        wheelOpen = true
        guard let e = at else {
            wheelVector = .zero
            return
        }
        let a = Float(e.rawValue) * 2 * .pi / Float(ExplosiveInput.wheel.count)
        wheelVector = float2(sin(a), -cos(a)) * 0.8
    }

    func reset() {
        wheelOpen = false
        wheelVector = .zero
        wasDown = false
        downFor = 0
    }
}
