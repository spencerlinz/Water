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
    func image(_ texture: MTLTexture, triangles: [(at: float2, uv: float2)], tint: float4 = float4(1, 1, 1, 1)) {
        guard triangles.count >= 3 else { return }
        let start = vertices.count
        let a = tint.w * opacity
        for (p, uv) in triangles.prefix(triangles.count - triangles.count % 3) {
            let q = place(p)
            vertices.append(UIVertex(x: q.x, y: q.y, u: uv.x, v: uv.y, r: tint.x, g: tint.y, b: tint.z, a: a))
        }
        imageRuns.append((start, vertices.count - start, texture, false))
    }

    func rect(_ x: Float, _ y: Float, _ w: Float, _ h: Float, _ color: float4) {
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

    enum Align { case left, center, right }

    func text(_ s: String, _ x: Float, _ y: Float, size: Float, color: float4 = float4(1, 1, 1, 1),
              align: Align = .left, shadow: Bool = true) {
        if shadow {
            text(s, x + size * 0.04, y + size * 0.05, size: size, color: float4(0, 0, 0, color.w * 0.75), align: align, shadow: false)
        }
        let k = size / atlas.pixelSize
        var pen = x
        switch align {
        case .left: break
        case .center: pen -= measure(s, size: size) * 0.5
        case .right: pen -= measure(s, size: size)
        }
        let baseline = y + atlas.ascent * k
        for b in s.utf8 {
            guard let g = atlas.glyphs[b] else { continue }
            if b != 32 {
                let x0 = pen + g.bearing.x * k
                let y0 = baseline - g.bearing.y * k
                let x1 = x0 + g.size.x * k
                let y1 = y0 + g.size.y * k
                quad(float2(x0, y0), float2(x1, y0), float2(x1, y1), float2(x0, y1), color: color, uv0: g.uv0, uv1: g.uv1)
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
