import Foundation
import simd

extension HUD {
    /// RAIJIN's slots (`MechRaijin.swift`) in the mech panel: the combo, the heal, the beam and the void, each with its
    /// icon (`Assets/icons/raijin_*`), its key, and how ready it is; the core's charge, and the beam's time while it fires.
    /// Before CORE Mk II there's no beam: its slot says when it comes.
    func drawRaijinSlots(_ ui: UIBatch, _ m: Mech, x: Float, y: Float, slotW: Float, swordKey: String, climbOut: String) {
        let W = ui.size.x
        let st = m.raijin
        // Its cab's look (`HUDMechStyle.raijin`): cyan labels and bars like its displays, brass round each icon.
        let look = mechStyle(m)
        let brass = look.brackets ?? look.name
        func slot(_ k: Int, icon: String, _ f: Mech.Features?, _ key: String, _ name: String, _ fill: Float, hot: Bool = false) {
            let sx = x + 14 + Float(k) * slotW
            let side: Float = 28
            let ready = fill >= 1
            ui.rect(sx, y + 46, side, side, float4(0, 0, 0, 0.45))
            ui.rect(sx, y + 46 + side, side, 1.5, float4(brass.x, brass.y, brass.z, brass.w * (ready || hot ? 1 : 0.5)))
            if let ic = Icons.shared?.icon(icon) {
                var iw = side, ih = side / ic.aspect
                if ih > side { ih = side; iw = side * ic.aspect }
                ui.icon(ic.texture, sx + (side - iw) * 0.5, y + 46 + (side - ih) * 0.5, iw, ih,
                        tint: ready || hot ? float4(1, 1, 1, 1) : float4(0.45, 0.45, 0.45, 0.7))
            }
            let mk = f.map { m.mark($0) } ?? 0
            let said = mk > 1 ? "\(name)  \(Mech.markNames[mk].dropFirst(3))" : name
            let label = "\(key)  \(said)"
            let lw = slotW - 14 - side - 6
            let ls = Swift.min(12, 12 * lw / Swift.max(ui.measure(label, size: 12), 1))
            ui.text(label, sx + side + 6, y + 50 + (12 - ls) * 0.5, size: ls, color: hot ? float4(0.8, 0.97, 1, 1) : look.label)
            ui.rect(sx + side + 6, y + 68, lw, 6, float4(1, 1, 1, 0.15))
            ui.rect(sx + side + 6, y + 68, lw * saturate(fill), 6, hot ? float4(0.75, 0.96, 1, 1) : ready ? look.ready : look.filling)
        }
        let moves = m.comboLength
        let combo = st.moveT > 0 ? "COMBO  \(st.step + 1)/\(moves)" : "COMBO x\(moves)"
        slot(0, icon: "raijin_combo", .combo, inputName(.fire), combo, st.moveT > 0 ? Float(st.step + 1) / Float(moves) : 1 - st.comboCool / Mech.comboRest)
        let charged = st.charge >= 1 && st.laserT <= 0 && st.healT <= 0
        let heal = st.healT > 0 ? "HEALING" : charged ? "HEAL READY" : "HEAL  \(Int(st.charge * 100))%"
        slot(1, icon: "raijin_armor", nil, inputName(.melee), heal, st.healT > 0 ? st.healT / Mech.raijinHealTime : st.charge,
             hot: charged || st.healT > 0)
        if m.raijinLaser {
            let beam = st.laserT > 0 ? String(format: "BEAM  %.0f", (m.beamTime - st.laserT).rounded(.up))
                : charged ? "BEAM READY" : "BEAM  \(Int(st.charge * 100))%"
            slot(2, icon: "raijin_core", .cannon, inputName(.grenade), beam, st.laserT > 0 ? 1 - st.laserT / m.beamTime : st.charge,
                 hot: charged || st.laserT > 0)
        } else {
            slot(2, icon: "raijin_core", nil, "-", "BEAM AT CORE MK II", 0)
        }
        // The void: in it, the time left; out, how near it is to going again. The guard shows here while it's up.
        let inVoid = st.voidT > 0
        let left = Mech.raijinVoidOpen + Mech.raijinVoidTime - st.voidT
        let void = inVoid ? String(format: "VOID  %.0f", left.rounded(.up)) : st.voidCool > 0 ? String(format: "VOID  %.0f", st.voidCool.rounded(.up)) : "VOID"
        slot(3, icon: "raijin_blade", .sword, st.guardK > 0 ? inputName(.scope) : inputName(.crouch), st.guardK > 0 ? "ON GUARD" : void,
             st.guardK > 0 ? st.guardK : inVoid ? left / (Mech.raijinVoidOpen + Mech.raijinVoidTime) : 1 - st.voidCool / Mech.raijinVoidCool,
             hot: st.guardK >= 1 || inVoid)
        if inVoid {
            ui.text("IN THE VOID - UNSEEN, UNTOUCHABLE, AND YOU CAN'T STRIKE    \(inputName(.crouch)) TO COME OUT", W * 0.5, y - 68, size: 15,
                    color: float4(0.75, 0.6, 1, 0.95), align: .center)
        }
        if charged {
            let say = m.raijinLaser ? "CORE CHARGED - \(inputName(.melee)) TO HEAL, \(inputName(.grenade)) TO FIRE THE BEAM"
                : "CORE CHARGED - \(inputName(.melee)) TO HEAL"
            ui.text(say, W * 0.5, y - 44, size: 15, color: float4(0.6, 0.9, 1, 0.95), align: .center)
        }
        ui.text("\(inputName(.fire)) AGAIN TO CHAIN    \(inputName(.jump)) JUMP    \(inputName(.crouch)) VOID    \(inputName(.scope)) GUARD    DAMAGE TO MECHS CHARGES THE CORE\(climbOut)",
                W * 0.5, y - 20, size: 13, color: look.hint, align: .center)
    }
}
