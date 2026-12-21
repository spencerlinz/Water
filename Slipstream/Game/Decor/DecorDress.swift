import Foundation
import simd

/// Models drawn in place of a kit's boxes. A piece is still built of its boxes, which are what is bumped into, shot,
/// broken up, hashed and drawn from afar; near the eye the model is drawn where they are (`PropField`). So a crate or a
/// bin can look like one without moving, or changing how a match plays. The models come from
/// `Tools/blender/build_street_props.py`; one that isn't there leaves the boxes drawn as they were.
enum DressCatalog {
    private static var known: [String: Bool] = [:]

    static func has(_ name: String) -> Bool {
        if PropCatalog.disabled { return false }
        if let k = known[name] { return k }
        let k = FileManager.default.fileExists(atPath: AssetPath.root.appendingPathComponent("models/\(name)/\(name).gltf").path)
        known[name] = k
        return k
    }
}

/// One model to draw in place of boxes: where its origin (the middle of its foot) goes in the placer's local space, its
/// quarter turns and its scale by axis.
struct Dressing {
    var name: String
    var u: Float, v: Float, y: Float
    var turn: Int
    var scale: float3
    /// Turned this much more about the upright, radians.
    var yaw: Float
    /// Turned over about its own long axis (z), radians: a car on its side.
    var roll: Float
    var paint: float3?
    var burnt: Bool

    init(_ name: String, _ u: Float = 0, _ v: Float = 0, y: Float = 0, turn: Int = 0, scale: float3 = float3(1, 1, 1), yaw: Float = 0,
         roll: Float = 0, paint: float3? = nil, burnt: Bool = false) {
        self.name = name
        self.u = u; self.v = v; self.y = y
        self.turn = turn
        self.scale = scale
        self.yaw = yaw
        self.roll = roll
        self.paint = paint
        self.burnt = burnt
    }
}

extension Placer {
    /// Builds `boxes`, to be drawn close up as `models` instead (all of them there, or the boxes are drawn after all).
    func dressed(_ models: [Dressing], _ boxes: () -> Void) {
        let n = b.city.boxes.count, m = b.city.beams.count
        boxes()
        guard !models.isEmpty, models.allSatisfy({ DressCatalog.has($0.name) }), b.city.boxes.count > n else { return }
        b.city.dressGroups += 1
        let group = b.city.dressGroups
        for i in n..<b.city.boxes.count { b.city.boxes[i].dress = group }
        for i in m..<b.city.beams.count { b.city.beams[i].dress = group }
        for d in models {
            var index = b.city.dressModels.firstIndex(of: d.name)
            if index == nil {
                b.city.dressModels.append(d.name)
                index = b.city.dressModels.count - 1
            }
            let f = turned(d.turn).forward
            var mat = float4x4(translation: world(d.u, d.v, d.y)) * float4x4(rotationY: atan2(f.x, f.y) + d.yaw)
            if d.roll != 0 {
                let c = cos(d.roll), s = sin(d.roll)
                mat = mat * float4x4(columns: (float4(c, s, 0, 0), float4(-s, c, 0, 0), float4(0, 0, 1, 0), float4(0, 0, 0, 1)))
            }
            b.city.dress.append(CityDress(model: UInt16(index!), group: group, matrix: mat * float4x4(scale: d.scale), paint: d.paint,
                                          burnt: d.burnt, interior: interior))
        }
    }

    func dressed(_ model: Dressing, _ boxes: () -> Void) { dressed([model], boxes) }

    /// A number in 0..<1 from where the piece stands and `salt`: for picking looks, never for what is built.
    func look(_ salt: Float = 0) -> Float {
        let v = sin(origin.x * 12.9898 + origin.z * 78.233 + salt * 37.719) * 43758.5453
        return v - v.rounded(.down)
    }
}
