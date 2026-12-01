import Foundation
import Metal
import simd

/// A top-down picture of a royale map for the minimap and the full map: the ground's own cover (grass, woods, roads,
/// pavements, plazas), water, hills shaded by the afternoon sun, and every building's roof with a short shadow, as
/// a satellite view drawn plainly. Made once per map, in about a tenth of a second.
///
/// Mech Royale has a second picture of the same ground bombed flat (`makeRuined`): the HUD shows it in each hex that has
/// been bombed (`HUDHex.swift`).
enum MapPicture {
    static let size = 1024

    /// The picture, covering `playable` (x across, z down).
    static func make(device: MTLDevice, game: Game) -> MTLTexture? {
        paint(game: game, ruined: false).flatMap { texture(device: device, $0) }
    }

    /// Mech Royale: the whole board as it is once bombed. The buildings are gone to rubble where they stood, the
    /// ground is burnt black with soot drifted over it and embers still glowing, darker toward the middle where the
    /// bomb fell; the streets show faintly through, and the water is left. Nil without the hexes.
    static func makeRuined(device: MTLDevice, game: Game) -> MTLTexture? {
        guard game.royale?.hexes != nil else { return nil }
        return paint(game: game, ruined: true).flatMap { texture(device: device, $0) }
    }

    /// The picture as colours on the screen, row by row from the north-west corner (`size` square).
    static func paint(game: Game, ruined: Bool) -> [float3]? {
        guard let r = game.royale else { return nil }
        let L = r.layout.playable
        let span = Swift.max(L.max.x - L.min.x, L.max.z - L.min.z)
        let n = size, cell = span / Float(n)
        let world = game.world, city = game.map.city
        var rgb = [float3](repeating: .zero, count: n * n)

        // Ground and water, shaded by the slope toward a sun in the north-west.
        var height = [Float](repeating: 0, count: n * n)
        for j in 0..<n {
            for i in 0..<n {
                let x = L.min.x + (Float(i) + 0.5) * cell, z = L.min.z + (Float(j) + 0.5) * cell
                height[j * n + i] = world.terrain?.height(x, z) ?? 0
            }
        }
        let sun = normalize(float3(-0.6, 0.75, -0.5))
        var wet = [Bool](repeating: false, count: n * n)
        for j in 0..<n {
            for i in 0..<n {
                let k = j * n + i
                let x = L.min.x + (Float(i) + 0.5) * cell, z = L.min.z + (Float(j) + 0.5) * cell
                if world.waterLevel(x, z) != nil {
                    rgb[k] = float3(0.16, 0.36, 0.5)
                    wet[k] = true
                    continue
                }
                var c = colour(city?.groundType(x, z) ?? .grass)
                let hx = height[j * n + Swift.min(i + 1, n - 1)] - height[j * n + Swift.max(i - 1, 0)]
                let hz = height[Swift.min(j + 1, n - 1) * n + i] - height[Swift.max(j - 1, 0) * n + i]
                let normal = normalize(float3(-hx, 2 * cell, -hz))
                c *= 0.72 + 0.42 * Swift.max(0, dot(normal, sun))
                rgb[k] = c
            }
        }

        // Buildings: anything solid standing more than 3.5 m off the ground over more than a couple of square metres
        // is roof. The tallest thing over each pixel decides its shade; a shadow falls south-east of it.
        var top = [Float](repeating: -1, count: n * n)
        if let city {
            for b in city.boxes where b.flags & CityBox.solid != 0 && (b.max.x - b.min.x) * (b.max.z - b.min.z) > 6 {
                let i0 = Swift.max(0, Int((b.min.x - L.min.x) / cell)), i1 = Swift.min(n - 1, Int((b.max.x - L.min.x) / cell))
                let j0 = Swift.max(0, Int((b.min.z - L.min.z) / cell)), j1 = Swift.min(n - 1, Int((b.max.z - L.min.z) / cell))
                guard i0 <= i1, j0 <= j1 else { continue }
                let ground = height[((j0 + j1) / 2) * n + (i0 + i1) / 2]
                let h = b.max.y - ground
                guard h > 3.5 else { continue }
                for j in j0...j1 { for i in i0...i1 where h > top[j * n + i] { top[j * n + i] = h } }
            }
        }
        if ruined {
            ruin(&rgb, wet: wet, top: top, n: n, cell: cell, from: float2(L.min.x, L.min.z), board: r.hexes?.board)
            return rgb
        }
        // Shadows first, so the roofs cover the parts of them under a neighbouring roof.
        for j in 0..<n {
            for i in 0..<n where top[j * n + i] > 0 {
                let reach = Swift.min(6, Int(top[j * n + i] / 12) + 1)
                for s in 1...reach {
                    let ii = i + s, jj = j + s
                    guard ii < n, jj < n, top[jj * n + ii] < 0 else { continue }
                    rgb[jj * n + ii] *= 0.62
                }
            }
        }
        for j in 0..<n {
            for i in 0..<n where top[j * n + i] > 0 {
                let h = top[j * n + i]
                // Low roofs warm grey, towers lighter and cooler; an edge a shade darker shows each building's outline.
                let t = saturate(h / 120)
                var c = simd_mix(float3(0.66, 0.62, 0.57), float3(0.82, 0.84, 0.86), float3(repeating: t))
                let edge = i == 0 || j == 0 || i == n - 1 || j == n - 1 || top[j * n + i - 1] < 0 || top[(j - 1) * n + i] < 0
                if edge { c *= 0.78 }
                rgb[j * n + i] = c
            }
        }

        return rgb
    }

    /// The picture bombed flat: see `makeRuined`. `top` is the height of the building over each pixel (below 0 none).
    private static func ruin(_ rgb: inout [float3], wet: [Bool], top: [Float], n: Int, cell: Float, from o: float2, board: HexBoard?) {
        func hash(_ i: Int, _ j: Int) -> Float {
            var h = UInt32(truncatingIfNeeded: i &* 374_761_393 &+ j &* 668_265_263)
            h = (h ^ (h >> 13)) &* 1_274_126_177
            return Float((h ^ (h >> 16)) & 0xFFFF) / 65535
        }
        func noise(_ x: Float, _ y: Float) -> Float {
            let fi = floor(x), fj = floor(y), i = Int(fi), j = Int(fj)
            let u = (x - fi) * (x - fi) * (3 - 2 * (x - fi)), v = (y - fj) * (y - fj) * (3 - 2 * (y - fj))
            let a = hash(i, j), b = hash(i + 1, j), c = hash(i, j + 1), d = hash(i + 1, j + 1)
            let top = a + (b - a) * u, bottom = c + (d - c) * u
            return top + (bottom - top) * v
        }
        for j in 0..<n {
            for i in 0..<n {
                let k = j * n + i
                let q = o + float2(Float(i) + 0.5, Float(j) + 0.5) * cell
                if wet[k] {
                    // Ash on the water.
                    rgb[k] = rgb[k] * 0.72 + float3(0.03, 0.03, 0.03)
                    continue
                }
                let soot = 0.6 * noise(q.x / 90, q.y / 90) + 0.4 * noise(q.x / 23, q.y / 23)
                let grain = hash(i, j)
                let lum = dot(rgb[k], float3(0.3, 0.59, 0.11))
                // Burnt black, the streets and pavements still faintly there.
                var c = float3(0.12, 0.105, 0.095) * (0.6 + 0.8 * soot) + float3(repeating: lum * 0.16)
                var embers: Float = 0.994
                if top[k] > 0 {
                    // Rubble where a building stood: a lighter heap the taller it was, broken up; its edge darker.
                    let heap = saturate(top[k] / 80)
                    c = simd_mix(float3(0.23, 0.21, 0.19), float3(0.33, 0.3, 0.27), float3(repeating: heap)) * (0.72 + 0.5 * grain)
                    let edge = i == 0 || j == 0 || top[k - 1] < 0 || top[k - n] < 0 || (i < n - 1 && top[k + 1] < 0) || (j < n - 1 && top[k + n] < 0)
                    if edge { c *= 0.75 }
                    embers = 0.985
                }
                // Scorched darker toward the middle, where the bomb fell.
                if let board {
                    let h = board.nearest(q)
                    let d = length(q - board.centers[h]) / board.size
                    c *= 0.62 + 0.38 * smoothstep(0.05, 0.6, d)
                }
                if hash(i &* 7 &+ 3, j &* 13 &+ 5) > embers { c = float3(1, 0.42, 0.1) * (0.75 + 0.25 * grain) }
                rgb[k] = c
            }
        }
    }

    /// To the texture, in the linear light the HUD's tone mapping turns back into these colours.
    private static func texture(device: MTLDevice, _ rgb: [float3]) -> MTLTexture? {
        let n = size
        var pixels = [Float16](repeating: 0, count: n * n * 4)
        var lut = [Float](repeating: 0, count: 256)
        for v in 0..<256 { lut[v] = untone(Float(v) / 255) }
        for k in 0..<(n * n) {
            let c = simd_clamp(rgb[k], float3(repeating: 0), float3(repeating: 1))
            pixels[k * 4] = Float16(lut[Int(c.x * 255)])
            pixels[k * 4 + 1] = Float16(lut[Int(c.y * 255)])
            pixels[k * 4 + 2] = Float16(lut[Int(c.z * 255)])
            pixels[k * 4 + 3] = 1
        }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: n, height: n, mipmapped: false)
        d.usage = .shaderRead
        guard let tex = device.makeTexture(descriptor: d) else { return nil }
        pixels.withUnsafeBytes { tex.replace(region: MTLRegionMake2D(0, 0, n, n), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: n * 8) }
        return tex
    }

    /// The colour of each kind of ground from above.
    static func colour(_ g: GroundType) -> float3 {
        switch g {
        case .grass, .turf: return float3(0.36, 0.47, 0.25)
        case .dryGrass: return float3(0.55, 0.53, 0.33)
        case .forest: return float3(0.22, 0.34, 0.18)
        case .dirt, .mud, .track: return float3(0.52, 0.44, 0.32)
        case .asphalt, .parking, .gravel: return float3(0.3, 0.31, 0.33)
        case .sidewalk, .runway: return float3(0.6, 0.6, 0.58)
        case .plaza, .flagstone: return float3(0.62, 0.57, 0.5)
        case .rock: return float3(0.56, 0.54, 0.5)
        case .sand: return float3(0.76, 0.69, 0.52)
        }
    }

    /// The linear value the HUD's tone curve (ACES, then 1/2.2) shows as `s`.
    static func untone(_ s: Float) -> Float {
        let lin = pow(s, 2.2)
        guard lin > 0 else { return 0 }
        let a = 2.51 - 2.43 * lin, b = 0.03 - 0.59 * lin, c = -0.14 * lin
        guard a > 0.0001 else { return 8 }
        return (-b + (b * b - 4 * a * c).squareRoot()) / (2 * a)
    }
}
