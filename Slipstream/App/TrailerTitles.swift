import Foundation
import simd

/// One cut of the edit: from `at` (seconds into the music) until the next cut, the scene called `scene`, with a title
/// card over it if it has one. `placeholder` marks a cut standing in for a feature still being built on another branch:
/// when it is merged, its own scene takes the cut over (see `TrailerEdit`).
struct TrailerCut {
    var scene: String
    var at: Double
    var title: TitleCard?
    /// Which take of the scene: a scene used twice is filmed from somewhere else the second time.
    var take: Int
    var placeholder: String?

    init(_ scene: String, _ at: Double, title: TitleCard? = nil, take: Int = 0, placeholder: String? = nil) {
        self.scene = scene
        self.at = at
        self.title = title
        self.take = take
        self.placeholder = placeholder
    }
}

/// Words on the screen, in the game's own type: slammed in over the picture, on black, or the end card.
struct TitleCard {
    enum Style { case slam, black, end, tag }
    var text: String
    var sub = ""
    var style = Style.slam
    /// When it comes in and goes, in seconds from the start of its cut (`to` nil: the end of the cut).
    var from: Float = 0
    var to: Float?
    /// How far down the screen its middle is, 0 to 1: out of the way of what the shot is of.
    var height: Float = 0.5

    static func slam(_ text: String, sub: String = "", from: Float = 0, to: Float? = nil, height: Float = 0.5) -> TitleCard {
        TitleCard(text: text, sub: sub, style: .slam, from: from, to: to, height: height)
    }
    static func black(_ text: String, sub: String = "", from: Float = 0, to: Float? = nil) -> TitleCard {
        TitleCard(text: text, sub: sub, style: .black, from: from, to: to)
    }
    /// Small, low on the left: where or when it is.
    static func tag(_ text: String, sub: String = "", from: Float = 0, to: Float? = nil) -> TitleCard {
        TitleCard(text: text, sub: sub, style: .tag, from: from, to: to)
    }
    static func end(_ text: String, sub: String = "", from: Float = 0) -> TitleCard {
        TitleCard(text: text, sub: sub, style: .end, from: from, to: nil)
    }
}

enum TrailerTitles {
    static let gold = float4(1, 0.82, 0.35, 1)
    /// The cinematic shots are framed a little wider than the screen: 2:1.
    static let barHeight: Float = (Trailer.ui.y - Trailer.ui.x / 2) / 2

    static func letterbox(_ ui: UIBatch) {
        ui.rect(0, 0, Trailer.ui.x, barHeight, float4(0, 0, 0, 1))
        ui.rect(0, Trailer.ui.y - barHeight, Trailer.ui.x, barHeight, float4(0, 0, 0, 1))
    }

    /// From black at the start, and to black at the very end.
    static func fades(_ ui: UIBatch, music: Double) {
        let inA = 1 - saturate(Float((music - Trailer.program.start) / TrailerEdit.fadeIn))
        let outA = saturate(Float((music - (Trailer.program.end - TrailerEdit.fadeOut)) / TrailerEdit.fadeOut))
        let a = Swift.max(inA * inA, outA)
        if a > 0.001 { ui.rect(0, 0, Trailer.ui.x, Trailer.ui.y, float4(0, 0, 0, a)) }
    }

    static func draw(_ ui: UIBatch, cut: TrailerCut, tau: Float, length: Float) {
        guard let card = cut.title, tau >= card.from, tau < (card.to ?? .greatestFiniteMagnitude) else { return }
        let k = tau - card.from
        let left = (card.to ?? length) - tau
        let W = Trailer.ui.x, H = Trailer.ui.y
        switch card.style {
        case .black:
            ui.rect(0, 0, W, H, float4(0, 0, 0, 1))
            slam(ui, card, k: k, left: left, size: 104, y: H * 0.5 - 62)
        case .slam:
            slam(ui, card, k: k, left: left, size: 112, y: H * card.height - 68)
        case .tag:
            let a = saturate(k / 0.2) * saturate(left / 0.06), y = H - barHeight - 96
            ui.rect(40, y, 5, 64 * saturate(k / 0.15), float4(gold.x, gold.y, gold.z, a))
            ui.text(card.text, 58, y - 2, size: 40, color: float4(1, 1, 1, a))
            ui.text(card.sub, 58, y + 42, size: 19, color: float4(1, 1, 1, a * 0.8))
        case .end:
            // The picture darkens behind it, then goes.
            let dark = saturate(k / 0.5) * 0.55 + saturate((k - 1.6) / 1.4) * 0.45
            ui.rect(0, 0, W, H, float4(0, 0, 0, dark))
            slam(ui, card, k: k, left: 10, size: 150, y: H * 0.5 - 100, tracking: 0.2, subDelay: 0.45)
        }
    }

    /// The words come in big and fast and settle, with a gold rule under them; the line under them after.
    private static func slam(_ ui: UIBatch, _ card: TitleCard, k: Float, left: Float, size: Float, y: Float, tracking: Float = 0.14, subDelay: Float = 0.12) {
        let W = Trailer.ui.x
        let inT = saturate(k / 0.11)
        let ease = 1 - (1 - inT) * (1 - inT) * (1 - inT)
        let scale = 1 + 0.32 * (1 - ease)
        let alpha = saturate(k / 0.05) * saturate(left / 0.06)
        let centre = float2(W * 0.5, y + size * 0.55)
        ui.setTransform(scale: float2(scale, scale), about: centre)
        let width = spaced(ui, card.text, x: W * 0.5, y: y, size: size, tracking: tracking, color: float4(1, 1, 1, alpha))
        ui.clearTransform()
        let rule = width * (0.15 + 0.85 * ease) + 40
        ui.rect(W * 0.5 - rule / 2, y + size * 1.08, rule, 4, float4(gold.x, gold.y, gold.z, alpha))
        if !card.sub.isEmpty {
            let sa = saturate((k - subDelay) / 0.25) * saturate(left / 0.06)
            spaced(ui, card.sub, x: W * 0.5, y: y + size * 1.08 + 18, size: size * 0.24, tracking: 0.35, color: float4(1, 1, 1, sa * 0.92))
        }
    }

    /// Text centred on `x`, its letters spread by `tracking` of its size, with a soft shadow. Returns its width.
    @discardableResult
    static func spaced(_ ui: UIBatch, _ text: String, x: Float, y: Float, size: Float, tracking: Float, color: float4) -> Float {
        let letters = text.map(String.init)
        let gap = size * tracking
        let widths = letters.map { ui.measure($0, size: size) }
        let total = widths.reduce(0, +) + gap * Float(Swift.max(letters.count - 1, 0))
        for pass in 0..<2 {
            var pen = x - total / 2
            for (i, l) in letters.enumerated() {
                if pass == 0 {
                    let o = size * 0.035
                    ui.text(l, pen + o, y + o * 1.3, size: size, color: float4(0, 0, 0, color.w * 0.55), shadow: false)
                } else {
                    ui.text(l, pen, y, size: size, color: color, shadow: false)
                }
                pen += widths[i] + gap
            }
        }
        return total
    }
}
