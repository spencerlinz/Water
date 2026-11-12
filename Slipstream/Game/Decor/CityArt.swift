import Foundation
import simd

/// The wall art (`Assets/art/`, made by `Tools/import_wall_art.py`): murals, gig posters, billboards and shop signs.
/// A picture goes on a box as a panel: `CityBox.facade` style 15, the high four bits saying which faces show it (north,
/// south, west, east = 1, 2, 4, 8; 0 for all four), and `tint` naming the picture (its layer in the texture array).
/// The picture is stretched to the face, so make the face the picture's own shape (`aspect`, width over height).
enum CityArt {
    struct Picture: Decodable {
        let id: String
        let kind: String
        let aspect: Float
    }

    static let style: UInt8 = 15

    /// Every picture, in layer order.
    static let all: [Picture] = {
        let url = AssetPath.root.appendingPathComponent("art/index.json")
        guard let data = try? Data(contentsOf: url), let list = try? JSONDecoder().decode([Picture].self, from: data) else { return [] }
        return Array(list.prefix(256))
    }()

    static func layer(_ id: String) -> Int? { all.firstIndex { $0.id == id } }
    static func pictures(_ kind: String) -> [Int] { all.indices.filter { all[$0].kind == kind } }

    /// Which faces of a box face a world direction (x, z): the bit for that face.
    static func faceBit(facing d: float2) -> UInt8 {
        if abs(d.x) > abs(d.y) { return d.x > 0 ? 8 : 4 }
        return d.y > 0 ? 2 : 1
    }
}

extension Placer {
    /// A picture panel: local u from `u0` to `u1`, `v0` to `v1` deep (keep it thin, 2 to 5 cm), `y0` to `y1` high,
    /// showing picture `layer` on its front (+v) face, or on both faces with `twoSided`. Not solid by default.
    @discardableResult
    func art(_ layer: Int, _ u0: Float, _ u1: Float, _ v0: Float, _ v1: Float, _ y0: Float, _ y1: Float, twoSided: Bool = false,
             solid: Bool = false) -> Int {
        guard layer >= 0, layer < CityArt.all.count else { return -1 }
        let front = CityArt.faceBit(facing: forward)
        let back = CityArt.faceBit(facing: -forward)
        let mask = twoSided ? front | back : front
        let r = rect(u0, u1, v0, v1)
        var f = defaultFlags
        if !solid { f &= ~CityBox.solid }
        ctx?.boxesAdded += 1
        return b.box(r.x0, r.x1, r.z0, r.z1, origin.y + y0, origin.y + y1, .white, tint: UInt8(layer), flags: f,
                     facade: CityArt.style | (mask << 4))
    }
}
