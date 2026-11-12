import Foundation
import simd

/// Kit: art. The wall art Grok drew (`CityArt`): murals painted on walls, gig posters pasted up, billboards on frames,
/// and picture signs hung over shop doors. Catalog page: `Docs/decor/kit-art.md`.
///
/// Every piece takes a picture's layer (`CityArt.pictures("mural")` and so on, or `CityArt.layer("mural_01_bats_bridge")`)
/// and keeps the picture's own shape. Wall pieces stand with their back at v = 0 against the wall's outside face.
enum KitArt: DecorKit {
    static let name = "art"

    static func aspect(_ layer: Int) -> Float { layer >= 0 && layer < CityArt.all.count ? CityArt.all[layer].aspect : 1 }

    /// A mural painted on a wall: `height` tall from `y0`, as wide as the picture's shape makes it, centred on u = 0.
    /// Paint only: 2 cm proud of the wall, not solid.
    @discardableResult
    static func mural(_ p: Placer, _ layer: Int, height: Float, y0: Float = 0.1) -> Bool {
        let w = height * aspect(layer)
        guard p.fits(-w * 0.5, w * 0.5, 0, 0.03) else { return false }
        p.art(layer, -w * 0.5, w * 0.5, 0, 0.02, y0, y0 + height)
        return true
    }

    /// A gig poster pasted on a wall, its bottom at `y0` (1.3 m by default), `height` tall (0.9 m by default).
    @discardableResult
    static func poster(_ p: Placer, _ layer: Int, height: Float = 0.9, y0: Float = 1.25) -> Bool {
        let w = height * aspect(layer)
        p.art(layer, -w * 0.5, w * 0.5, 0, 0.012, y0, y0 + height)
        return true
    }

    /// A row of posters side by side, as on a venue's wall or a hoarding.
    static func posterRow(_ p: Placer, _ layers: [Int], height: Float = 0.9, y0: Float = 1.25, gap: Float = 0.08) {
        let widths = layers.map { height * aspect($0) }
        var u = -(widths.reduce(0, +) + gap * Float(Swift.max(0, layers.count - 1))) * 0.5
        for (l, w) in zip(layers, widths) {
            poster(p.moved(u + w * 0.5, 0), l, height: height, y0: y0)
            u += w + gap
        }
    }

    /// A picture sign hung out over a door on an iron bracket: two-sided, its square panel `size` across, bottom at `y0`.
    @discardableResult
    static func bladeSign(_ p: Placer, _ layer: Int, size: Float = 0.9, y0: Float = 2.7) -> Bool {
        let s = p.turned(1) // The panel stands out from the wall, square to it.
        let out0: Float = 0.25, out1 = out0 + size
        p.box(-0.03, 0.03, 0, out1 + 0.05, y0 + size + 0.04, y0 + size + 0.1, .iron, tint: CityTint.tar, solid: false)
        p.box(-0.025, 0.025, 0, 0.12, y0 + size * 0.2, y0 + size + 0.1, .iron, tint: CityTint.tar, solid: false)
        // In the turned placer u runs out from the wall, so the panel spans u from out0 to out1, both faces showing.
        s.art(layer, out0, out1, -0.025, 0.025, y0, y0 + size, twoSided: true)
        return true
    }

    /// A sign flat on a wall over a shopfront: a dark frame and the picture, `size` tall, bottom at `y0`.
    @discardableResult
    static func wallSign(_ p: Placer, _ layer: Int, size: Float = 1.1, y0: Float = 2.6) -> Bool {
        let w = size * aspect(layer)
        p.box(-w * 0.5 - 0.06, w * 0.5 + 0.06, 0, 0.04, y0 - 0.06, y0 + size + 0.06, .metal, tint: CityTint.tar, solid: false)
        p.art(layer, -w * 0.5, w * 0.5, 0.04, 0.06, y0, y0 + size)
        return true
    }

    /// A billboard on two steel legs with a catwalk: the picture `width` across, its bottom `lift` above the placer.
    /// Takes about width x 1.5 m of ground (or roof). The legs and catwalk are solid; the board is too (it's cover).
    @discardableResult
    static func billboard(_ p: Placer, _ layer: Int, width: Float = 9, lift: Float = 4) -> Bool {
        let h = width / aspect(layer)
        guard p.reserve(-width * 0.5 - 0.3, width * 0.5 + 0.3, -0.8, 0.8, gap: 0.3) else { return false }
        // Legs behind the board, a catwalk along its foot.
        for u in [-width * 0.3, width * 0.3] {
            p.box(u - 0.18, u + 0.18, -0.52, -0.14, 0, lift + h - 0.2, .steel, tint: CityTint.darkConcrete)
        }
        p.box(-width * 0.5, width * 0.5, -0.12, 0.6, lift - 0.14, lift - 0.04, .metal, tint: CityTint.darkConcrete, solid: false)
        p.box(-width * 0.5 - 0.1, width * 0.5 + 0.1, -0.12, 0.0, lift - 0.1, lift + h + 0.1, .steel, tint: CityTint.tar)
        p.art(layer, -width * 0.5, width * 0.5, 0.0, 0.03, lift, lift + h, solid: true)
        return true
    }

    static func showcase(_ g: DecorGallery) {
        for (i, pic) in CityArt.all.enumerated() {
            switch pic.kind {
            case "mural":
                let h: Float = 3
                let p = g.slot(pic.id, width: h * pic.aspect + 1, depth: 2)
                p.box(-h * pic.aspect * 0.5 - 0.4, h * pic.aspect * 0.5 + 0.4, 0, 0.3, 0, h + 0.4, .brick, tint: CityTint.wall(4))
                mural(Placer(p.b, origin: p.world(0, 0.3), facing: 0), i, height: h)
            case "poster":
                let p = g.slot(pic.id, width: 2, depth: 1.5)
                p.box(-1, 1, 0, 0.3, 0, 2.6, .brick, tint: CityTint.wall(7))
                poster(Placer(p.b, origin: p.world(0, 0.3), facing: 0), i, height: 1.2, y0: 0.8)
            case "billboard":
                let p = g.slot(pic.id, width: 10, depth: 3)
                billboard(p.moved(0, 1.2), i, width: 8, lift: 1.5)
            default:
                let p = g.slot(pic.id, width: 3, depth: 2)
                p.box(-1.5, 1.5, 0, 0.3, 0, 3.6, .plaster, tint: CityTint.wall(2))
                let q = Placer(p.b, origin: p.world(0, 0.3), facing: 0)
                wallSign(q.moved(-0.7, 0), i, size: 0.8, y0: 1.8)
                bladeSign(q.moved(0.9, 0), i, size: 0.8, y0: 1.9)
            }
        }
    }
}
