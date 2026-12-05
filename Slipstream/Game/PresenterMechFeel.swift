import simd

/// The weight of a mech in its pilot's view, all of it slight, the middle of the view always on where the guns aim and
/// never rolled (`Presenter.mechFeel(_:dt:)`): the eye rides a little of the hips' rise and fall (`follow` of it), dips
/// as each foot comes down and with the hips on a landing, drops back a little behind a dash as it surges and comes in
/// as it slows (along the view only), and is pushed back by the guns' kick. A blow's shake is `Game.shake`
/// (`Mech.hitShake`).
struct MechFeel {
    static let follow: Float = 0.35
    /// The footfall's dip: down and back up over about a fifth of a second, deepest at `kickPeak`.
    static let kickPeak: Float = 0.06
    /// Behind a dash: how far back the eye drops for each metre a second it is ahead of where the view has caught up
    /// to, and the most either way (metres).
    static let lagPerSpeed: Float = 0.06
    static let lagFurthest: Float = 1.6
    static let lagNearest: Float = -0.6

    var mech = -1
    var step: Float = 0
    var kickT: Float = 9
    var kickDepth: Float = 0
    var caught: Float = 0
    var push: Float = 0
}

extension Presenter {
    /// The pilot's view of `m` over a frame: how far the eye goes up (metres; down below 0) and back along the view.
    /// Nothing at all for a mech standing still.
    func mechFeel(_ m: Mech, dt: Float) -> (up: Float, back: Float) {
        let sp = m.spec
        let surging = Swift.max(0, m.speed - sp.runSpeed)
        let footfall = ((m.footStride - Mech.footfallPhase) / .pi).rounded(.down)
        if mechFeelState.mech != m.id {
            mechFeelState = MechFeel()
            mechFeelState.mech = m.id
            mechFeelState.step = footfall
            mechFeelState.caught = surging
        }
        var s = mechFeelState
        let p = game.pose(of: m)
        // A little of how far the hips are up or down from standing: the bob of its steps, a crouch, a landing.
        var up = MechFeel.follow * (p.pelvis.columns.3.y - m.shownPos.y - sp.hipHeight)
        // Each foot down, on the ground and walking: a short dip.
        let onFoot = saturate(m.speed / sp.walkSpeed) * (1 - m.surge)
        if footfall != s.step {
            s.step = footfall
            if onFoot > 0.1 && m.landed && !m.aloft {
                s.kickT = 0
                s.kickDepth = sp.footfallKick * onFoot
            }
        }
        s.kickT += dt
        let x = s.kickT / MechFeel.kickPeak
        if x < 8 { up -= s.kickDepth * x * exp(1 - x) }
        // Behind a dash's surge, back along the view only, catching up.
        s.caught = damp(s.caught, surging, 5, dt)
        var back = simd_clamp((surging - s.caught) * MechFeel.lagPerSpeed, MechFeel.lagNearest, MechFeel.lagFurthest)
        // The guns' kick: the cannon a slight steady push while it fires, each rocket and SYLVARA's shot a shove.
        let rockets = m.rocketKick
        let cannon: Float = !m.isAnvil && !m.isSylvara && m.firing && m.spin >= 1 && !m.overheated ? 0.15 : 0
        let plasma: Float = m.isAnvil ? 0.2 * Swift.max(m.fistKick[0], m.fistKick[1]) : 0
        let shove = cannon + plasma + 0.3 * Swift.max(rockets.right, rockets.left) + 0.35 * m.shotKick
        s.push = shove > s.push ? damp(s.push, shove, 40, dt) : damp(s.push, shove, 8, dt)
        back += s.push
        mechFeelState = s
        return (up, back)
    }
}
