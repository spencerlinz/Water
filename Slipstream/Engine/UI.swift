import AppKit
import CoreText
import Metal
import simd

/// Single-channel atlas holding one solid pixel area and the printable ASCII glyphs.
final class FontAtlas {
    /// The character that draws as the sign for no limit (∞): write it as "\u{7F}".
    static let noLimit: UInt8 = 127
    /// The character that draws as a five-pointed star: write it as "\u{1F}".
    static let star: UInt8 = 31
    static let starText = "\u{1F}"
    /// A PlayStation controller's face buttons (`InputCode.padName`), each drawn as its symbol on a dark round button,
    /// in its own colour (`UIBatch.text`). Write them as these.
    static let cross: UInt8 = 1, circle: UInt8 = 2, square: UInt8 = 3, triangle: UInt8 = 4
    static let crossText = "\u{01}", circleText = "\u{02}", squareText = "\u{03}", triangleText = "\u{04}"
    /// The round button the four are drawn on, and its light rim.
    static let padDisc: UInt8 = 5
    static let padRim: UInt8 = 6
    /// A face button's colour, as on the controller; nil for any other character.
    static func padSymbolColor(_ b: UInt8) -> SIMD3<Float>? {
        switch b {
        case cross: return SIMD3(0.49, 0.70, 0.95)
        case circle: return SIMD3(1.0, 0.42, 0.45)
        case square: return SIMD3(0.95, 0.56, 0.84)
        case triangle: return SIMD3(0.27, 0.87, 0.70)
        default: return nil
        }
    }
    struct Glyph {
        var uv0: float2
        var uv1: float2
        var advance: Float
        var size: float2
        var bearing: float2
    }

    let texture: MTLTexture
    let pixelSize: Float
    let ascent: Float
    private(set) var glyphs: [UInt8: Glyph] = [:]
    let solidUV: float2

    init(device: MTLDevice, queue: MTLCommandQueue, fontName: String = "HelveticaNeue-CondensedBold", pixelSize: CGFloat = 144) {
        let font = CTFontCreateWithName(fontName as CFString, pixelSize, nil)
        self.pixelSize = Float(pixelSize)
        ascent = Float(CTFontGetAscent(font))
        let W = 2048, H = 2048
        var pixels = [UInt8](repeating: 0, count: W * H)
        // Solid block in the top-left corner for rectangles.
        for y in 0..<8 { for x in 0..<8 { pixels[y * W + x] = 255 } }
        solidUV = float2(4 / Float(W), 4 / Float(H))

        let cs = CGColorSpaceCreateDeviceGray()
        var penX = 12, penY = 2, rowH = Int(pixelSize * 1.35)
        rowH = Swift.max(rowH, 8)
        var built: [UInt8: Glyph] = [:]
        pixels.withUnsafeMutableBytes { raw in
            let ctx = CGContext(data: raw.baseAddress, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W,
                                space: cs, bitmapInfo: CGImageAlphaInfo.none.rawValue)!
            ctx.setFillColor(gray: 1, alpha: 1)
            ctx.setAllowsAntialiasing(true)
            ctx.setShouldSmoothFonts(false)
            // Printable ASCII, and one more in the place of the unprintable last one: the sign for no limit.
            for code in UInt8(32)...UInt8(127) {
                var ch = code == FontAtlas.noLimit ? UniChar(0x221E) : UniChar(code)
                var glyph = CGGlyph(0)
                CTFontGetGlyphsForCharacters(font, &ch, &glyph, 1)
                var adv = CGSize.zero
                CTFontGetAdvancesForGlyphs(font, .horizontal, &glyph, &adv, 1)
                let box = CTFontGetBoundingRectsForGlyphs(font, .horizontal, &glyph, nil, 1).insetBy(dx: -2, dy: -2)
                let gw = Int(ceil(box.width)) + 2, gh = Int(ceil(box.height)) + 2
                if penX + gw + 2 >= W {
                    penX = 2
                    penY += rowH
                }
                let baseX = CGFloat(penX) - box.minX
                // CoreGraphics is y-up over memory that is y-down for our upload.
                let baseY = CGFloat(H - penY - gh) - box.minY
                var pos = CGPoint(x: baseX, y: baseY)
                CTFontDrawGlyphs(font, &glyph, &pos, 1, ctx)
                built[code] = Glyph(
                    uv0: float2(Float(penX) / Float(W), Float(penY) / Float(H)),
                    uv1: float2(Float(penX + gw) / Float(W), Float(penY + gh) / Float(H)),
                    advance: Float(adv.width),
                    size: float2(Float(gw), Float(gh)),
                    bearing: float2(Float(box.minX), Float(box.minY) + Float(gh))
                )
                penX += gw + 3
            }
            // A star, drawn here: the font has none. As tall as a capital, sitting on the line.
            do {
                let r = CGFloat(pixelSize) * 0.38, gw = Int(ceil(r * 2)) + 6, gh = Int(ceil(r * 2)) + 6
                if penX + gw + 2 >= W {
                    penX = 2
                    penY += rowH
                }
                let cx = CGFloat(penX) + CGFloat(gw) / 2, cy = CGFloat(H - penY) - CGFloat(gh) / 2
                let path = CGMutablePath()
                for k in 0..<10 {
                    let a = CGFloat.pi / 2 + CGFloat(k) * .pi / 5, d = k % 2 == 0 ? r : r * 0.42
                    let pt = CGPoint(x: cx + cos(a) * d, y: cy + sin(a) * d)
                    if k == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
                }
                path.closeSubpath()
                ctx.addPath(path)
                ctx.fillPath()
                built[FontAtlas.star] = Glyph(
                    uv0: float2(Float(penX) / Float(W), Float(penY) / Float(H)),
                    uv1: float2(Float(penX + gw) / Float(W), Float(penY + gh) / Float(H)),
                    advance: Float(gw) + 4,
                    size: float2(Float(gw), Float(gh)),
                    bearing: float2(2, Float(gh) - 4)
                )
                penX += gw + 3
            }
            // A PlayStation controller's face buttons, drawn here: a round button a little taller than a capital, and
            // the four symbols to lie on it, each in a box the same as the button's and centred on a capital's middle.
            let capHeight = CTFontGetCapHeight(font)
            let d = (capHeight * 1.32).rounded()
            let box = Int(d) + 6
            ctx.setStrokeColor(gray: 1, alpha: 1)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            for code in [FontAtlas.padDisc, FontAtlas.padRim, FontAtlas.cross, FontAtlas.circle, FontAtlas.square, FontAtlas.triangle] {
                if penX + box + 2 >= W {
                    penX = 2
                    penY += rowH
                }
                let cx = CGFloat(penX) + CGFloat(box) / 2, cy = CGFloat(H - penY) - CGFloat(box) / 2
                // Half the symbol's width: the circle's radius, and the cross's reach from the middle.
                let r = d * 0.27
                ctx.setLineWidth(code == FontAtlas.padRim ? d * 0.06 : d * 0.11)
                switch code {
                case FontAtlas.padDisc:
                    ctx.fillEllipse(in: CGRect(x: cx - d / 2, y: cy - d / 2, width: d, height: d))
                case FontAtlas.padRim:
                    let e = d * 0.47
                    ctx.strokeEllipse(in: CGRect(x: cx - e, y: cy - e, width: 2 * e, height: 2 * e))
                case FontAtlas.cross:
                    ctx.move(to: CGPoint(x: cx - r, y: cy - r))
                    ctx.addLine(to: CGPoint(x: cx + r, y: cy + r))
                    ctx.move(to: CGPoint(x: cx - r, y: cy + r))
                    ctx.addLine(to: CGPoint(x: cx + r, y: cy - r))
                    ctx.strokePath()
                case FontAtlas.circle:
                    ctx.strokeEllipse(in: CGRect(x: cx - r, y: cy - r, width: 2 * r, height: 2 * r))
                case FontAtlas.square:
                    let h = r * 0.86
                    ctx.stroke(CGRect(x: cx - h, y: cy - h, width: 2 * h, height: 2 * h))
                default:
                    // Point up, its middle a touch low so it looks centred.
                    let t = r * 1.15, my = cy - r * 0.12
                    ctx.move(to: CGPoint(x: cx, y: my + t))
                    ctx.addLine(to: CGPoint(x: cx - t * 0.866, y: my - t * 0.5))
                    ctx.addLine(to: CGPoint(x: cx + t * 0.866, y: my - t * 0.5))
                    ctx.closePath()
                    ctx.strokePath()
                }
                built[code] = Glyph(
                    uv0: float2(Float(penX) / Float(W), Float(penY) / Float(H)),
                    uv1: float2(Float(penX + box) / Float(W), Float(penY + box) / Float(H)),
                    advance: Float(box) + 4,
                    size: float2(Float(box), Float(box)),
                    bearing: float2(1, Float(capHeight) / 2 + Float(box) / 2)
                )
                penX += box + 3
            }
        }
        glyphs = built
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: W, height: H, mipmapped: true)
        d.usage = .shaderRead
        d.storageMode = .shared
        let tex = device.makeTexture(descriptor: d)!
        tex.replace(region: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0, withBytes: pixels, bytesPerRow: W)
        if let cb = queue.makeCommandBuffer(), let blit = cb.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: tex)
            blit.endEncoding()
            cb.commit()
            cb.waitUntilCompleted()
        }
        texture = tex
    }
}

/// Immediate-mode 2D batch in logical pixels.
final class UIBatch {
    let atlas: FontAtlas
    private(set) var vertices: [UIVertex] = []
    /// Stretches of `vertices` drawn from a picture instead of the font atlas, in order.
    /// `icon`: a picture in display colours (`ui_icon_fs`) rather than one rendered in linear colour (`ui_image_fs`).
    private(set) var imageRuns: [(start: Int, count: Int, texture: MTLTexture, icon: Bool)] = []
    var size = float2(1600, 900)
    /// Fades everything drawn while it is set.
    var opacity: Float = 1
    /// Everything drawn goes through `turn` (scale and rotation), then `shift`.
    private var turn = float2x2(diagonal: float2(1, 1))
    private var shift = float2.zero

    init(atlas: FontAtlas) {
        self.atlas = atlas
        vertices.reserveCapacity(16384)
    }

    func begin(size: float2) {
        self.size = size
        vertices.removeAll(keepingCapacity: true)
        imageRuns.removeAll(keepingCapacity: true)
        opacity = 1
        clearTransform()
        if UIAudit.reporting { UIAudit.runs.removeAll(keepingCapacity: true) }
    }

    /// Everything drawn next is scaled about `center`, turned about it by `angle` (radians, clockwise on the screen)
    /// and then moved by `offset`.
    func setTransform(scale: float2, about center: float2, offset: float2 = .zero, angle: Float = 0) {
        let c = cos(angle), s = sin(angle)
        turn = float2x2(columns: (float2(c, s), float2(-s, c))) * float2x2(diagonal: scale)
        shift = center - turn * center + offset
    }

    func clearTransform() {
        turn = float2x2(diagonal: float2(1, 1))
        shift = .zero
    }

    private func place(_ p: float2) -> float2 {
        turn * p + shift
    }

    func quad(_ a: float2, _ b: float2, _ c: float2, _ d: float2, color: float4,
              uv0: float2? = nil, uv1: float2? = nil) {
        quad(a, b, c, d, colors: (color, color), uv0: uv0, uv1: uv1)
    }

    /// `colors` run from the first two corners to the last two.
    private func quad(_ a: float2, _ b: float2, _ c: float2, _ d: float2, colors: (float4, float4), uv0: float2?, uv1: float2?) {
        let s = atlas.solidUV
        let u0 = uv0 ?? s, u1 = uv1 ?? s
        let pa = place(a), pb = place(b), pc = place(c), pd = place(d)
        let (t, m) = colors
        let ta = t.w * opacity, ma = m.w * opacity
        let v0 = UIVertex(x: pa.x, y: pa.y, u: u0.x, v: u0.y, r: t.x, g: t.y, b: t.z, a: ta)
        let v1 = UIVertex(x: pb.x, y: pb.y, u: u1.x, v: u0.y, r: t.x, g: t.y, b: t.z, a: ta)
        let v2 = UIVertex(x: pc.x, y: pc.y, u: u1.x, v: u1.y, r: m.x, g: m.y, b: m.z, a: ma)
        let v3 = UIVertex(x: pd.x, y: pd.y, u: u0.x, v: u1.y, r: m.x, g: m.y, b: m.z, a: ma)
        vertices.append(contentsOf: [v0, v1, v2, v0, v2, v3])
    }

    /// A rectangle shading from `top` to `bottom`.
    func gradient(_ x: Float, _ y: Float, _ w: Float, _ h: Float, top: float4, bottom: float4) {
        quad(float2(x, y), float2(x + w, y), float2(x + w, y + h), float2(x, y + h), colors: (top, bottom), uv0: nil, uv1: nil)
    }

    /// A whole picture, tone mapped from the renderer's linear colour. Whatever is drawn after it lands on top.
    /// `uv0` to `uv1` is the part of the picture shown (all of it by default).
    func image(_ texture: MTLTexture, _ x: Float, _ y: Float, _ w: Float, _ h: Float, tint: float4 = float4(1, 1, 1, 1),
               uv0: float2 = float2(0, 0), uv1: float2 = float2(1, 1)) {
        let start = vertices.count
        quad(float2(x, y), float2(x + w, y), float2(x + w, y + h), float2(x, y + h), color: tint, uv0: uv0, uv1: uv1)
        imageRuns.append((start, vertices.count - start, texture, false))
    }

    /// A picture already in display colours, its colours multiplied by coverage (an icon, `Icons`), times `tint`.
    func icon(_ texture: MTLTexture, _ x: Float, _ y: Float, _ w: Float, _ h: Float, tint: float4 = float4(1, 1, 1, 1)) {
        let start = vertices.count
        quad(float2(x, y), float2(x + w, y), float2(x + w, y + h), float2(x, y + h), color: tint, uv0: float2(0, 0), uv1: float2(1, 1))
        imageRuns.append((start, vertices.count - start, texture, true))
    }

    /// Triangles cut from a picture, three corners at a time: each corner where it goes on the screen and the place in
    /// the picture (0 to 1) shown there. For a picture in a shape that isn't a rectangle, such as a hex on a map.
    /// `displayColours`: a picture as it is to be seen (a PNG or JPEG, `ui_icon_fs`), not one rendered in linear colour.
    func image(_ texture: MTLTexture, triangles: [(at: float2, uv: float2)], tint: float4 = float4(1, 1, 1, 1), displayColours: Bool = false) {
        guard triangles.count >= 3 else { return }
        let start = vertices.count
        let a = tint.w * opacity
        for (p, uv) in triangles.prefix(triangles.count - triangles.count % 3) {
            let q = place(p)
            vertices.append(UIVertex(x: q.x, y: q.y, u: uv.x, v: uv.y, r: tint.x, g: tint.y, b: tint.z, a: a))
        }
        imageRuns.append((start, vertices.count - start, texture, displayColours))
    }

    func rect(_ x: Float, _ y: Float, _ w: Float, _ h: Float, _ color: float4) {
        // For `--overlap-report`: a dark sheet over the whole screen puts what was under it out of the way.
        if UIAudit.reporting, x <= 0, y <= 0, x + w >= size.x, y + h >= size.y, color.w * opacity >= 0.6 { UIAudit.runs.removeAll() }
        quad(float2(x, y), float2(x + w, y), float2(x + w, y + h), float2(x, y + h), color: color)
    }

    func frame(_ x: Float, _ y: Float, _ w: Float, _ h: Float, _ t: Float, _ color: float4) {
        rect(x, y, w, t, color)
        rect(x, y + h - t, w, t, color)
        rect(x, y + t, t, h - 2 * t, color)
        rect(x + w - t, y + t, t, h - 2 * t, color)
    }

    /// A filled circle, as a fan of thin quads.
    func disc(_ center: float2, _ radius: Float, _ color: float4, segments: Int = 24) {
        func at(_ i: Int) -> float2 {
            let a = Float(i) / Float(segments) * 2 * .pi
            return center + float2(cos(a), sin(a)) * radius
        }
        for i in 0..<segments { quad(center, at(i), at(i + 1), center, color: color) }
    }

    func line(_ a: float2, _ b: float2, _ width: Float, _ color: float4) {
        let d = b - a
        let l = length(d)
        guard l > 1e-4 else { return }
        let n = float2(-d.y, d.x) / l * width * 0.5
        quad(a + n, b + n, b - n, a - n, color: color)
    }

    func measure(_ s: String, size: Float) -> Float {
        let k = size / atlas.pixelSize
        var w: Float = 0
        for b in s.utf8 { w += (atlas.glyphs[b]?.advance ?? 0) * k }
        return w
    }

    /// The size to draw `s` at, no bigger than `size`, for it to be at most `width` wide.
    func fit(_ s: String, size: Float, width: Float) -> Float {
        Swift.min(size, size * width / Swift.max(measure(s, size: size), 1))
    }

    enum Align { case left, center, right }

    func text(_ s: String, _ x: Float, _ y: Float, size: Float, color: float4 = float4(1, 1, 1, 1),
              align: Align = .left, shadow: Bool = true) {
        if shadow {
            glyphs(s, x + size * 0.04, y + size * 0.05, size: size, color: float4(0, 0, 0, color.w * 0.75), align: align, isShadow: true)
        }
        glyphs(s, x, y, size: size, color: color, align: align, isShadow: false)
    }

    /// The text's glyphs in one colour, but for a PlayStation face button's (`FontAtlas.padSymbolColor`): its dark round
    /// button, and its symbol on it in its own colour. A shadow is only the button's.
    private func glyphs(_ s: String, _ x: Float, _ y: Float, size: Float, color: float4, align: Align, isShadow: Bool) {
        let k = size / atlas.pixelSize
        var pen = x
        switch align {
        case .left: break
        case .center: pen -= measure(s, size: size) * 0.5
        case .right: pen -= measure(s, size: size)
        }
        let baseline = y + atlas.ascent * k
        // For `--overlap-report`: where the letters of a text that can be seen land.
        let audit = UIAudit.reporting && !isShadow && color.w * opacity > 0.08
        var inkLo = float2(repeating: .greatestFiniteMagnitude), inkHi = -inkLo
        defer {
            if audit, inkHi.x > inkLo.x { UIAudit.runs.append(.init(text: s, lo: inkLo, hi: inkHi, size: size * length(turn * float2(0, 1)))) }
        }
        for b in s.utf8 {
            guard let g = atlas.glyphs[b] else { continue }
            if b != 32 {
                let x0 = pen + g.bearing.x * k
                let y0 = baseline - g.bearing.y * k
                let x1 = x0 + g.size.x * k
                let y1 = y0 + g.size.y * k
                if audit {
                    for c in [place(float2(x0, y0)), place(float2(x1, y1)), place(float2(x0, y1)), place(float2(x1, y0))] {
                        inkLo = simd_min(inkLo, c)
                        inkHi = simd_max(inkHi, c)
                    }
                }
                if let face = FontAtlas.padSymbolColor(b), let disc = atlas.glyphs[FontAtlas.padDisc], let rim = atlas.glyphs[FontAtlas.padRim] {
                    let button = isShadow ? color : float4(0.06, 0.07, 0.09, color.w * 0.92)
                    quad(float2(x0, y0), float2(x1, y0), float2(x1, y1), float2(x0, y1), color: button, uv0: disc.uv0, uv1: disc.uv1)
                    if !isShadow {
                        quad(float2(x0, y0), float2(x1, y0), float2(x1, y1), float2(x0, y1), color: float4(1, 1, 1, color.w * 0.3), uv0: rim.uv0, uv1: rim.uv1)
                        quad(float2(x0, y0), float2(x1, y0), float2(x1, y1), float2(x0, y1), color: float4(face, color.w), uv0: g.uv0, uv1: g.uv1)
                    }
                } else {
                    quad(float2(x0, y0), float2(x1, y0), float2(x1, y1), float2(x0, y1), color: color, uv0: g.uv0, uv1: g.uv1)
                }
            }
            pen += g.advance * k
        }
    }
}

/// Renders a word or letter once to a mask texture, used for paint on the map's walls and floors.
func makeStencilTexture(device: MTLDevice, queue: MTLCommandQueue, text: String, pixelSize: CGFloat = 256) -> (MTLTexture, Float) {
    let font = CTFontCreateWithName("HelveticaNeue-CondensedBlack" as CFString, pixelSize, nil)
    let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: CGColor(gray: 1, alpha: 1)]
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
    let bounds = CTLineGetImageBounds(line, nil)
    let W = Int(bounds.width) + 32, H = Int(pixelSize * 1.1)
    var pixels = [UInt8](repeating: 0, count: W * H)
    pixels.withUnsafeMutableBytes { raw in
        let ctx = CGContext(data: raw.baseAddress, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W,
                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        ctx.textPosition = CGPoint(x: 16 - bounds.minX, y: (CGFloat(H) - bounds.height) * 0.5 - bounds.minY)
        CTLineDraw(line, ctx)
    }
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: W, height: H, mipmapped: true)
    d.usage = .shaderRead
    let tex = device.makeTexture(descriptor: d)!
    tex.replace(region: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0, withBytes: pixels, bytesPerRow: W)
    if let cb = queue.makeCommandBuffer(), let blit = cb.makeBlitCommandEncoder() {
        blit.generateMipmaps(for: tex)
        blit.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
    }
    return (tex, Float(W) / Float(H))
}
