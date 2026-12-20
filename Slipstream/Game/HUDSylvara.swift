import simd

/// SYLVARA's own pieces of its mech panel (`HUD.drawMech`), in its style (`MechHUDStyle.sylvara`): a range scale along
/// the panel's top edge, ticked like its scope's rim, and the zoom's four steps as a bar under its ZOOM slot.
extension HUD {
    func drawSylvaraTrim(_ ui: UIBatch, _ st: MechHUDStyle, x: Float, y: Float, w: Float, zoom zx: Float, slotW: Float, scoped: Bool) {
        // The scale: a tick every 10 points, longer every 50, hanging from the top edge between the corner brackets.
        let tick = st.label * float4(1, 1, 1, seeThrough ? 0.3 : 0.4)
        var tx = x + 22
        var k = 0
        while tx <= x + w - 22 {
            ui.rect(tx, y, 1, k % 5 == 0 ? 6 : 3, tick)
            tx += 10
            k += 1
        }
        // The zoom: 1x to 4x, lit to where it is.
        let gap: Float = 3, seg = (slotW - 3 * gap) / 4
        let lit = scoped ? Int(Mech.sylvaraZoom.rounded()) : 1
        for i in 0..<4 {
            ui.rect(zx + Float(i) * (seg + gap), y + 68, seg, 6, i < lit ? st.ready : float4(1, 1, 1, 0.15))
        }
    }
}
