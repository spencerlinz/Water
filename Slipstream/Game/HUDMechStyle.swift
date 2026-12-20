import simd

/// How a mech's own panel looks from its seat, matched to its cab (`Docs/COCKPIT-ENTRY.md`): the panel's backing, its
/// name and labels, the armour bar, the ready bars, and what is drawn round the panel. Each mech gives its own
/// (`HUD.mechStyle`); one that hasn't yet is drawn plainly. The meaning-carrying hues stay the house palette's (red is
/// damage, mint the shield); a mech's own colours are its labels, bars and trim.
struct MechHUDStyle {
    /// The panel's backing (its alpha is lowered further from the seat: `HUD.seeThrough`).
    var panel = float4(0.04, 0.05, 0.06, 0.55)
    /// Its name and the lit labels.
    var name = float4(1, 1, 1, 0.7)
    var label = float4(1, 1, 1, 0.8)
    /// The armour bar, healthy.
    var hull = float4(1, 0.78, 0.3, 1)
    /// A slot's bar: full and ready, and filling.
    var ready = float4(0.45, 0.8, 1, 1)
    var filling = float4(0.45, 0.8, 1, 0.5)
    /// The trim: nothing, corner brackets, and hazard stripes along its top.
    var brackets: float4?
    var stripes: float4?
    /// Thorned vines along its top and down its ends (THE SEEKER: `HUDSeeker.swift`).
    var vines: float4?
    /// The hints above the panel.
    var hint = float4(1, 1, 1, 0.5)

    /// The panel as it was before each mech had its own.
    static let plain = MechHUDStyle()

    /// The first mech: its cab's avionics. Phosphor-green labels and ready bars like its screens, the amber of its
    /// status pod for the armour, corner brackets, and the hazard stripes of its visor release along the top.
    static let standard = MechHUDStyle(
        panel: float4(0.02, 0.05, 0.03, 0.55),
        name: float4(0.42, 1, 0.55, 0.9),
        label: float4(0.62, 1, 0.7, 0.85),
        hull: float4(1, 0.62, 0.16, 1),
        ready: float4(0.35, 1, 0.5, 1),
        filling: float4(0.35, 1, 0.5, 0.45),
        brackets: float4(0.42, 1, 0.55, 0.7),
        stripes: float4(1, 0.78, 0.1, 0.85),
        hint: float4(0.62, 1, 0.7, 0.55))

    /// RAIJIN: its helmet's cab. A lacquer-black backing; its name, armour and corner brackets in the brass of its
    /// fittings; and labels and ready bars in the cyan its displays and lamps glow (`INK` in `build_mech_raijin.py`).
    /// No stripes along the top: from the seat they ran under the hint line like an underline.
    static let raijin = MechHUDStyle(
        panel: float4(0.035, 0.03, 0.025, 0.6),
        name: float4(0.95, 0.78, 0.45, 0.95),
        label: float4(0.62, 0.88, 1, 0.88),
        hull: float4(1, 0.74, 0.32, 1),
        ready: float4(0.3, 0.82, 1, 1),
        filling: float4(0.3, 0.82, 1, 0.45),
        brackets: float4(0.86, 0.68, 0.38, 0.8),
        hint: float4(0.62, 0.88, 1, 0.55))
    /// THE SEEKER: its cab's red. Its name in the blood red of its eyes and its radar, pale-red labels and ready bars
    /// like its dials, the ember of its other dial for the armour, on near-black red; and its vines along the top.
    /// (Damage stays the house red, which pulses; its own red is darker and still.)
    static let seeker = MechHUDStyle(
        panel: float4(0.06, 0.015, 0.012, 0.6),
        name: float4(1, 0.2, 0.12, 0.95),
        label: float4(1, 0.66, 0.56, 0.9),
        hull: float4(1, 0.5, 0.14, 1),
        ready: float4(1, 0.6, 0.48, 1),
        filling: float4(1, 0.6, 0.48, 0.42),
        vines: float4(0.7, 0.1, 0.06, 0.95),
        hint: float4(1, 0.72, 0.64, 0.55))
    /// SYLVARA: its cab's binnacle (`Tools/build_mech_sylvara.py`, `dash`). The cyan of its radar, its scope and the glow
    /// along its hull for the labels and ready bars, on a night-blue backing; the amber of its rifle's display and gauges
    /// for the armour; corner brackets, and along the top a range scale like its scope's rim (`drawSylvaraTrim`).
    static let sylvara = MechHUDStyle(
        panel: float4(0.02, 0.04, 0.07, 0.55),
        name: float4(0.5, 0.86, 1, 0.92),
        label: float4(0.68, 0.9, 1, 0.85),
        hull: float4(1, 0.58, 0.1, 1),
        ready: float4(0.3, 0.82, 1, 1),
        filling: float4(0.3, 0.82, 1, 0.45),
        brackets: float4(0.5, 0.86, 1, 0.7),
        hint: float4(0.68, 0.9, 1, 0.55))
    /// GABRIEL: its cab's blue displays (`Tools/build_mech_cleric.py`, `cockpit`: the CYAN ink) for the labels and ready
    /// bars, on a backing of its dark steel with a little blue in it; the gold of its trim for the armour and for the
    /// corner brackets, like the gold edging every plate of it. No stripes: its release handle is the only striped
    /// thing in its cab.
    static let cleric = MechHUDStyle(
        panel: float4(0.02, 0.04, 0.07, 0.55),
        name: float4(0.82, 0.93, 1, 0.92),
        label: float4(0.58, 0.88, 1, 0.88),
        hull: float4(1, 0.8, 0.36, 1),
        ready: float4(0.3, 0.82, 1, 1),
        filling: float4(0.3, 0.82, 1, 0.45),
        brackets: float4(1, 0.8, 0.36, 0.75),
        stripes: nil,
        hint: float4(0.65, 0.88, 1, 0.58))
    /// ANVIL: its cab and its own glow. A warm charcoal backing like its plates; its name and labels in the amber of
    /// its eyes and its desk's caution lamps; the armour in the amber of its desk's lower dials; ready bars in the
    /// electric blue of its plasma emitters; corners in its oxide-red livery. (No stripes: along the top they run
    /// under the hint line.)
    static let anvil = MechHUDStyle(
        panel: float4(0.06, 0.04, 0.035, 0.55),
        name: float4(1, 0.64, 0.22, 0.95),
        label: float4(1, 0.84, 0.62, 0.88),
        hull: float4(1, 0.58, 0.1, 1),
        ready: float4(0.4, 0.72, 1, 1),
        filling: float4(0.4, 0.72, 1, 0.45),
        brackets: float4(0.88, 0.42, 0.3, 0.8),
        stripes: nil,
        hint: float4(1, 0.86, 0.68, 0.55))
    /// PHASM: its cab's screens are the cold blue of its cloak's lamp (`INK` in `Tools/build_mech_phasm.py`), on the
    /// blue-black of its panels; the amber of its weapons pod for the armour; thin corner brackets like its displays'
    /// bezels, and no stripes (it is the quiet one). Its revolver and reticle are in the same blue, the rounds brass.
    static let phasm = MechHUDStyle(
        panel: float4(0.015, 0.035, 0.06, 0.55),
        name: float4(0.42, 0.85, 1, 0.92),
        label: float4(0.62, 0.9, 1, 0.85),
        hull: float4(1, 0.6, 0.14, 1),
        ready: float4(0.3, 0.82, 1, 1),
        filling: float4(0.3, 0.82, 1, 0.42),
        brackets: float4(0.42, 0.85, 1, 0.6),
        stripes: nil,
        hint: float4(0.62, 0.9, 1, 0.55))
}

extension HUD {
    /// A mech's panel style, by kind. (Add yours here.)
    func mechStyle(_ m: Mech) -> MechHUDStyle {
        switch m.kind {
        case .standard: return .standard
        case .raijin: return .raijin
        case .seeker: return .seeker
        case .sylvara: return .sylvara
        case .cleric: return .cleric
        case .anvil: return .anvil
        case .phasm: return .phasm
        default: return .plain
        }
    }

    /// The trim round a mech's panel at (x, y, w, h).
    func drawMechTrim(_ ui: UIBatch, _ st: MechHUDStyle, x: Float, y: Float, w: Float, h: Float) {
        if let c = st.brackets {
            let l: Float = 14, t: Float = 2
            for (cx, cy, sx, sy) in [(x, y, Float(1), Float(1)), (x + w, y, -1, 1), (x, y + h, 1, -1), (x + w, y + h, -1, -1)] {
                ui.rect(sx > 0 ? cx : cx - l, sy > 0 ? cy : cy - t, l, t, c)
                ui.rect(sx > 0 ? cx : cx - t, sy > 0 ? cy : cy - l, t, l, c)
            }
        }
        if let c = st.stripes {
            // Short slanted bars along the top edge's middle, like the striped release handle.
            let n = 9, bw: Float = 6, gap: Float = 6, bh: Float = 4
            let x0 = x + w * 0.5 - (Float(n) * (bw + gap) - gap) * 0.5
            for i in 0..<n { ui.rect(x0 + Float(i) * (bw + gap), y - bh - 3, bw, bh, c) }
        }
        if let c = st.vines { drawSeekerVines(ui, c, x: x, y: y, w: w, h: h) }
    }
}
