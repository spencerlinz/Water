import simd

extension HUD {
    /// THE SEEKER's panel trim (`MechHUDStyle.seeker`): two vines twisting along the panel's top edge, thorned, that
    /// droop a way down each end, as its vines have crept over its cab's dash.
    func drawSeekerVines(_ ui: UIBatch, _ c: float4, x: Float, y: Float, w: Float, h: Float) {
        // One strand nearly black (it reads over a bright view), the other its red (over a dark one).
        let dark = float4(c.x * 0.22, c.y * 0.22, c.z * 0.22, 0.95)
        // The path: down the left end from below its top, along the top, down the right end.
        let drop = h * 0.55
        func at(_ t: Float) -> float2 {
            let side = drop / (2 * drop + w)
            if t < side { return float2(x - 1, y + drop * (1 - t / side)) }
            if t > 1 - side { return float2(x + w + 1, y + drop * ((t - (1 - side)) / side)) }
            return float2(x + w * (t - side) / (1 - 2 * side), y - 1)
        }
        let n = 120
        for strand in 0..<2 {
            let ph = Float(strand) * .pi
            var last: float2?
            for i in 0...n {
                let t = Float(i) / Float(n)
                let p = at(t)
                // Twisting round each other across the line they follow: across is up/down on the top, sideways at the ends.
                let q = at(Swift.min(t + 0.002, 1)) - at(Swift.max(t - 0.002, 0))
                let along = length(q) > 1e-4 ? normalize(q) : float2(1, 0)
                let across = float2(-along.y, along.x)
                let off = 2.8 * sin(t * 70 + ph) + 0.8 * sin(t * 23 + ph * 1.7)
                let here = p + across * off
                if let l = last { ui.line(l, here, strand == 0 ? 3.6 : 2.6, strand == 0 ? dark : c) }
                last = here
            }
        }
        // Thorns, out from the edge, leaning along the vine.
        for i in 1..<18 {
            let t = (Float(i) + 0.37 * sin(Float(i) * 2.3)) / 18
            let p = at(t)
            let q = at(Swift.min(t + 0.002, 1)) - at(Swift.max(t - 0.002, 0))
            let along = length(q) > 1e-4 ? normalize(q) : float2(1, 0)
            // Outward: up on the top, outward at the ends.
            var out = float2(along.y, -along.x)
            if dot(out, p - float2(x + w * 0.5, y + h * 0.5)) < 0 { out = -out }
            let base = p + out * 1.5
            let tip = base + out * 8 + along * 3.5
            ui.quad(base - along * 3, base + along * 3, tip, tip, color: dark)
            ui.quad(base - along * 1.6, base + along * 1.6, tip - out * 1.5, tip - out * 1.5, color: c)
        }
    }
}
