import Foundation
import simd

/// What the heal button did this frame (`HealInput`).
enum HealIntent: Equatable {
    /// A tap: the heal in the healing slot used.
    case use
    /// Held, a choice on the wheel and let go: that one put in the slot and used.
    case pick(Consumable)
}

/// The heal button, Apex's way: a tap uses the heal in the healing slot, and holding it opens a wheel of the four heals,
/// chosen by moving the mouse (or the right stick) toward one and letting go, which puts it in the slot and uses it. Let
/// go in the middle and nothing changes. It feels like the explosive's wheel (`ExplosiveInput`) and the ping wheel.
final class HealInput {
    private(set) var wheelOpen = false
    /// Where the mouse has gone since the wheel opened, in wheel radii (screen directions: y down).
    private(set) var wheelVector = float2.zero
    private var wasDown = false
    private var downFor: Float = 0

    /// The wheel's slices, clockwise from the top.
    static let wheel = Consumable.allCases

    var selection: Consumable? {
        guard wheelOpen, length(wheelVector) >= PingInput.deadZone else { return nil }
        return HealInput.wheel[HealInput.sector(of: wheelVector)]
    }

    static func sector(of v: float2) -> Int {
        let n = wheel.count
        var a = atan2(v.x, -v.y)
        if a < 0 { a += 2 * .pi }
        let step = 2 * Float.pi / Float(n)
        return Int((a / step).rounded()) % n
    }

    /// One frame. `down` is whether the button is held; `look` is the mouse's movement this frame in points (y down)
    /// plus the stick's, which only counts while the wheel is open.
    func step(down: Bool, look: float2, dt: Float) -> HealIntent? {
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
    func showWheel(pointing at: Consumable?) {
        wheelOpen = true
        guard let c = at else {
            wheelVector = .zero
            return
        }
        let a = Float(c.rawValue) * 2 * .pi / Float(HealInput.wheel.count)
        wheelVector = float2(sin(a), -cos(a)) * 0.8
    }

    func reset() {
        wheelOpen = false
        wheelVector = .zero
        wasDown = false
        downFor = 0
    }
}
