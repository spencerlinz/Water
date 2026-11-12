import Foundation
import simd

/// A set of decorating pieces (`Decor/Kits/`). Each kit is an enum of static functions that build pieces with a
/// `Placer`, plus a showcase that puts every piece in the gallery for `--decor-gallery` to photograph.
protocol DecorKit {
    /// Short name, used on the command line (`--decor-gallery office`).
    static var name: String { get }
    /// Puts one of everything the kit makes in the gallery, each in its own slot.
    static func showcase(_ g: DecorGallery)
}

enum DecorKits {
    static let all: [DecorKit.Type] = [
        KitOffice.self, KitHome.self, KitKitchen.self, KitShop.self, KitNightlife.self, KitIndustrial.self, KitCivic.self,
        KitStreet.self, KitPark.self, KitRooftop.self, KitCover.self, KitVehicles.self, KitYard.self, KitWaterfront.self, KitArt.self,
    ]

    static func find(_ name: String) -> DecorKit.Type? { all.first { $0.name.lowercased() == name.lowercased() } }
}

/// A floating platform at the north-west corner of the map, far outside the play area, where a kit's pieces are laid
/// out in slots to be photographed. Only built when `--decor-gallery` asks for it.
final class DecorGallery {
    /// The kit to show, set by `--decor-gallery` before the map is built ("all" for every kit).
    static var wanted: String?
    static var slots: [Slot] = []

    struct Slot {
        var kit: String
        var name: String
        /// Middle of the slot's floor, its width (x) and depth (z). Pieces face +z, toward the camera.
        var center: float3
        var width: Float
        var depth: Float
        var indoor: Bool
    }

    static let y: Float = 250
    static let area = WRect(-2030, -1730, -2030, -1830)

    let b: CityBuilder
    var kit = ""
    private var cursorX = DecorGallery.area.x0 + 6
    private var cursorZ = DecorGallery.area.z0 + 6
    private var rowDepth: Float = 0

    init(_ b: CityBuilder) {
        self.b = b
    }

    static func build(_ b: CityBuilder) {
        guard let wanted = wanted else { return }
        slots = []
        let a = area
        b.box(a.x0, a.x1, a.z0, a.z1, y - 1, y, .pavers, tint: CityTint.lightConcrete, flags: CityBox.solid)
        let g = DecorGallery(b)
        for k in DecorKits.all where wanted == "all" || k.name.lowercased() == wanted.lowercased() {
            g.kit = k.name
            k.showcase(g)
        }
        print("gallery: \(slots.count) slots")
    }

    /// A context for room furnishers in the gallery (its section is meaningless here).
    private(set) lazy var context: DecorContext = DecorContext(b: b, space: DecorSpace(b), section: 0, buildings: [])

    /// A slot that is a whole room, `width` (x) by `depth` (z), for a kit's room furnisher: floor, back and side
    /// walls, and a doorway in the middle of the open front edge that must be kept clear (as a real door is). The room
    /// behaves like one in a building: `ctx.placer(room, wall:at:)` and the rest work on it.
    func room(_ name: String, width: Float, depth: Float, height: Float = 3.2) -> DecorRoom {
        _ = slot(name, width: width, depth: depth, indoor: true)
        let s = DecorGallery.slots[DecorGallery.slots.count - 1]
        let x0 = s.center.x - width * 0.5, z0 = s.center.z - depth * 0.5
        var spec = BuildingSpec(x0: x0 - 0.3, x1: x0 + width + 0.3, z0: z0 - 0.3, z1: z0 + depth + 0.3)
        spec.floors = 1
        let alongX = width >= depth
        let inner = alongX ? DRect(x0, x0 + width, z0, z0 + depth) : DRect(z0, z0 + depth, x0, x0 + width)
        let door = float3(s.center.x, DecorGallery.y, z0 + depth + 0.3)
        let r = BuildingRecord(id: -1, spec: spec, base: DecorGallery.y, fh: height, alongX: alongX, inner: inner, roofY: DecorGallery.y + height,
                               roofKeepClear: [], stairZone: nil, doors: [door])
        var f = DecorFloor(index: 0, y: DecorGallery.y, ceiling: DecorGallery.y + height - 0.3)
        // Inside the doorway, as `CityBuilder.building` keeps clear.
        let doorLocal = r.local(door)
        f.keepClear = [DRect(doorLocal.x - 2.5, doorLocal.x + 2.5, doorLocal.y - 3, doorLocal.y + 3)]
        r.floors = [f]
        b.box(s.center.x - 0.8, s.center.x + 0.8, z0 + depth - 0.05, z0 + depth + 0.05, DecorGallery.y, DecorGallery.y + 0.02, .metal,
              tint: CityTint.burntOrange, flags: CityBox.detail)
        return DecorRoom(record: r, floor: f, rect: inner)
    }

    /// A slot `width` by `depth` metres for one piece (or a little scene). Its placer stands at the middle of the
    /// slot's back edge, facing forward (+v, toward the camera), with u running across. Indoors, the slot gets a floor,
    /// a back wall and a side wall, and the placer makes interior boxes.
    func slot(_ name: String, width: Float, depth: Float, indoor: Bool = false) -> Placer {
        let w = Swift.max(width, 1), d = Swift.max(depth, 1)
        if cursorX + w > DecorGallery.area.x1 - 6 {
            cursorX = DecorGallery.area.x0 + 6
            cursorZ += rowDepth + 8
            rowDepth = 0
        }
        let x0 = cursorX, z0 = cursorZ
        cursorX += w + 5
        rowDepth = Swift.max(rowDepth, d)
        let y = DecorGallery.y
        let bounds = WRect(x0, x0 + w, z0, z0 + d)
        if indoor {
            let f = CityBox.solid | CityBox.detail | CityBox.interior
            b.box(x0 - 0.3, x0 + w + 0.3, z0 - 0.3, z0 + d, y, y + 0.02, .floor, flags: f)
            b.box(x0 - 0.3, x0 + w + 0.3, z0 - 0.3, z0, y, y + 3.2, .plaster, tint: CityTint.wall(0), flags: f)
            b.box(x0 - 0.3, x0, z0, z0 + d, y, y + 3.2, .plaster, tint: CityTint.wall(0), flags: f)
        }
        DecorGallery.slots.append(Slot(kit: kit, name: name, center: float3(x0 + w * 0.5, y, z0 + d * 0.5), width: w, depth: d, indoor: indoor))
        return Placer(b, origin: float3(x0 + w * 0.5, y, z0), facing: 0, area: RoomArea(bounds: bounds, keep: []), interior: indoor)
    }
}
