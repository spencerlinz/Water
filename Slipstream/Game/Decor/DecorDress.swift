import Foundation
import simd

/// Models drawn in place of a kit's boxes. A piece is still built of its boxes, which are what is bumped into, shot,
/// broken up, hashed and drawn from afar; near the eye the model is drawn where they are (`PropField`). So a crate or a
/// bin can look like one without moving, or changing how a match plays. The models come from
/// `Tools/blender/build_street_props.py`; one that isn't there leaves the boxes drawn as they were.
enum DressCatalog {
    private static var known: [String: Bool] = [:]

    static func has(_ name: String) -> Bool {
        if PropCatalog.disabled || PropField.plain { return false }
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

/// Paints for them, linear RGB.
enum DressPaint {
    static let black = float3(0.020, 0.021, 0.023), graphite = float3(0.075, 0.080, 0.086), darkGreen = float3(0.018, 0.060, 0.036)
    static let blue = float3(0.018, 0.070, 0.190), postal = float3(0.012, 0.040, 0.150)
    static let news = [float3(0.016, 0.060, 0.230), float3(0.330, 0.018, 0.016), float3(0.560, 0.330, 0.020), float3(0.020, 0.110, 0.050), float3(0.440, 0.445, 0.450)]
    static let cabinets = [float3(0.300, 0.345, 0.275), float3(0.420, 0.400, 0.330), float3(0.320, 0.335, 0.340), float3(0.105, 0.160, 0.120)]
    static let mailboxes = [float3(0.022, 0.023, 0.025), float3(0.022, 0.023, 0.025), float3(0.620, 0.615, 0.590), float3(0.360, 0.370, 0.375),
                            float3(0.020, 0.062, 0.038), float3(0.200, 0.018, 0.016), float3(0.020, 0.045, 0.110)]
    static let sheds = [float3(0.215, 0.040, 0.028), float3(0.200, 0.245, 0.190), float3(0.110, 0.150, 0.185), float3(0.560, 0.500, 0.390),
                        float3(0.255, 0.260, 0.255), float3(0.170, 0.105, 0.062)]
    static let barrows = [float3(0.270, 0.020, 0.016), float3(0.030, 0.110, 0.050), float3(0.020, 0.060, 0.170), float3(0.520, 0.300, 0.020)]
    static let wheelies = [float3(0.030, 0.085, 0.045), float3(0.020, 0.060, 0.165), float3(0.055, 0.057, 0.060), float3(0.105, 0.060, 0.038)]
    static let carts = [float3(0.330, 0.030, 0.022), float3(0.560, 0.330, 0.030), float3(0.035, 0.160, 0.200), float3(0.045, 0.170, 0.075)]
    static let cushions = [float3(0.030, 0.130, 0.190), float3(0.560, 0.540, 0.480), float3(0.180, 0.250, 0.210), float3(0.500, 0.210, 0.100), float3(0.090, 0.110, 0.140)]
    static let foodTrucks = [float3(0.620, 0.600, 0.540), float3(0.045, 0.180, 0.200), float3(0.420, 0.045, 0.030), float3(0.560, 0.330, 0.050), float3(0.120, 0.230, 0.110),
                             float3(0.050, 0.052, 0.058)]
    static let cars = [float3(0.45, 0.45, 0.44), float3(0.045, 0.047, 0.050), float3(0.030, 0.080, 0.190), float3(0.240, 0.020, 0.018), float3(0.200, 0.190, 0.160)]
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

    /// One of these by where the piece stands.
    func pick(_ paints: [float3]) -> float3 { paints[Int(look(11) * Float(paints.count)) % paints.count] }

    /// A number in 0..<1 from where the piece stands and `salt`: for picking looks, never for what is built.
    func look(_ salt: Float = 0) -> Float {
        let v = sin(origin.x * 12.9898 + origin.z * 78.233 + salt * 37.719) * 43758.5453
        return v - v.rounded(.down)
    }
}
