import Foundation
import Metal
import simd

/// Every map in the game. Layouts live in Strike/Game/Maps/, one file each.
enum MapID: String, CaseIterable, Codable {
    case saltline, foundry, cloister, zarichne, timberfall
    /// The battle royale map (`AustinMap.swift`), drawn by `WorldStream`. Last in `allCases`, so the other maps'
    /// network numbers stay as they were.
    case austin
    /// Austin in half the side (`AustinCompactMap.swift`): every place worth landing at, closer together.
    case austinCompact = "austin-compact"
    /// The Texas Hill Country west of Austin in 1.3 km (`HillCountryMap.swift`): mesas, a river canyon, a dam and a dozen
    /// small places. Last in `allCases`, after the Austins.
    case hillCountry = "hill-country"
    /// The movement test course (`ProvingMap.swift`). Not a map to play a match on, so not among `allCases`, which
    /// is what the map choice, the rotation and the network go by.
    case proving
    /// Timberfall at night, for zombie mode (`TimberfallNight.swift`): one squad against waves of the dead. Last in
    /// `allCases`, so every other map's network number stays as it was.
    case timberfallNight = "timberfall-night"
    /// Big Austin whole and open, for Mech Killstreak (`MechKillstreak.swift`): no hexes, no ring. Last in `allCases`,
    /// so every other map's network number stays as it was.
    case austinKillstreak = "austin-killstreak"
    /// Downtown Austin, for Downpour (`Downpour.swift`): two sides on foot and in mechs, every kill counting. Last in
    /// `allCases`, so every other map's network number stays as it was.
    case austinDownpour = "austin-downpour"

    static var allCases: [MapID] {
        [.saltline, .foundry, .cloister, .zarichne, .timberfall, .austin, .austinCompact, .hillCountry, .timberfallNight, .austinKillstreak, .austinDownpour]
    }

    /// The battle royale maps.
    var isRoyale: Bool { self == .austin || self == .austinCompact || self == .hillCountry || self == .austinKillstreak || self == .austinDownpour }

    var title: String {
        switch self {
        case .saltline: return "Saltline"
        case .foundry: return "Foundry"
        case .cloister: return "Cloister"
        case .zarichne: return "Zarichne"
        case .timberfall: return "Timberfall"
        case .austin: return "Austin"
        // Big Austin is Mech Royale's (a kind of match of its own), so the compact city is the battle royale's Austin.
        case .austinCompact: return "Austin"
        case .hillCountry: return "Hill Country"
        case .proving: return "Proving Ground"
        case .timberfallNight: return "Timberfall"
        case .austinKillstreak: return "Austin"
        case .austinDownpour: return "Austin"
        }
    }

    /// Fought over as territory, with no charge to plant: a map that has areas.
    var isTerritory: Bool { self == .zarichne || self == .timberfall }

    var blurb: String {
        switch self {
        case .saltline: return "A sunlit dockside compound: three lanes, a courtyard and a warehouse"
        case .foundry: return "A steelworks at dusk: furnace hall, rail yard and catwalks"
        case .cloister: return "A stone hill monastery: terraces, alleys, cloister and chapel"
        case .zarichne: return "Territory: a Ukrainian village from the grain depot to the apartment blocks"
        case .timberfall: return "Territory: a big forest of hills, a creek, cabins and a fire tower"
        case .austin: return "Mech Royale: Austin from the Capitol to Lady Bird Lake, in 19 walled hexes"
        case .austinCompact: return "Battle royale: all of Austin's best places in a quarter of the ground"
        case .hillCountry: return "Battle royale: mesas, a river canyon and a dam in the Hill Country west of Austin"
        case .proving: return "A movement test course: hills, walls, a wall-kick corridor, a zipline, a jump tower and a pool"
        case .timberfallNight: return "Zombies: the forest of hills and cabins at night, held from the lodge against the dead"
        case .austinKillstreak: return "Mech Killstreak: all of big Austin, open, from the Capitol to Lady Bird Lake"
        case .austinDownpour: return "Downpour: downtown Austin under one storm, from Guadalupe to Red River and down to the lake"
        }
    }
}

/// How a map is lit. The sun direction must match where the sun is in the sky image.
struct MapEnvironment {
    var skyFile = "sky.jpg"
    var sunDirection = normalize(float3(0.673, 0.504, -0.545))
    var sunColor = float3(1.0, 0.93, 0.80) * 3.6
    var ambient: Float = 1.0
    var fogColor = float3(0.72, 0.74, 0.76)
    var fogDensity: Float = 0.0028
    var exposure: Float = 1.0
    /// The weather it is under (`Weather.swift`), nil for the map's own light.
    var weather: Weather?
    /// How wet everything out in the open is, 0 to 1: darker, shinier, puddles on the flat.
    var wet: Float = 0
    /// How hard it is raining, 0 to 1.
    var rain: Float = 0
    /// Lightning, and its thunder.
    var lightning = false
    /// How much of the city's own light is on, 0 to 1: lit windows from a little, the street lights from a half.
    var cityLights: Float = 0
}

/// A map: its geometry plus everything the rules and bots need to know about it. A layout function (see
/// `buildSaltline`) fills all of this in. Compass convention: -Z is "north", +X "east", +Y up, in metres.
final class GameMap {
    let id: MapID
    var boxes: [MapBox] = []
    var props: [PropPlacement] = []
    var stencils: [StencilPlacement] = []
    var lamps: [Lamp] = []
    /// A night of its own, lit by its lamps point by point (`NightLights`), not baked into what they stand among.
    var nightLit: Bool { id == .timberfallNight }
    /// The prop each lamp shines out of (`World.fixture(of:)`), once the props collide.
    var lampFixtures: [Int?] = []
    /// The barrels as drawn, by their place in `props`: drawn each frame where they are now, while they stand, not with
    /// the rest (`Barrels.swift`).
    var barrelItems: [Int: DrawItem] = [:]
    /// The shoved barrels' collision and shape for bullets, by their place in `props`: where the world keeps them
    /// (`World.addShotProp`), made once for the map.
    var movableBarrels: [Int: (group: Int, shot: Int)] = [:]
    /// Every barrel's shape for bullets (`World.shotMeshes`), by its place in `props`, made once for the map.
    var barrelShotMeshes: [Int: Int] = [:]
    let world = World()
    var environment = MapEnvironment()
    /// The light its builder left, before any weather (`setWeather`).
    var baseEnvironment: MapEnvironment?

    /// The ground rectangle the game takes place on. Navigation and the radar cover exactly this; y is ignored.
    var playArea = AABB(min: float3(-50, 0, -44), max: float3(50, 0, 44))

    /// Ground to fight over, in order from the attackers' end to the defenders'. A map that has these is a territory
    /// map: no charge, no sites, no buying.
    var areas: [CaptureArea] = []
    /// How high bots will walk. Raised on a map with towers meant to be climbed.
    var navCeiling: Float = 3
    /// Places up stairs that are meant to be reached on foot: the map report walks to each.
    var vantages: [(name: String, at: float3)] = []

    /// Hills: ground that rises and falls instead of lying level at zero. A layout sets this before it builds
    /// anything, and then stands buildings on level pads it has left in it.
    var terrain: Terrain? {
        didSet { world.terrain = terrain }
    }
    /// What each triangle of the hills is drawn with. Lawn, if a layout doesn't say.
    var groundCover: ((Float, Float) -> Mat)?
    /// How much of the sky's light reaches the ground at a point, 0 to 1: less under trees, whose leaves the light
    /// bake can't see. Nil where nothing shades it.
    var groundShade: ((Float, Float) -> Float)?
    /// Tracks and streams to show on the radar and the map of where to come back: each a line through its points
    /// (x and z), so many metres wide.
    var mapLines: [(points: [float2], width: Float, color: float4)] = []
    /// Ground laid over the hills and following them: roads, paths, the grass of a clearing.
    var groundPatches: [GroundPatch] = []
    /// Added to the height of everything built while it is set: for a building on a pad part way up a hill.
    var lift: Float = 0

    var siteA = AABB(min: .zero, max: .zero)
    var siteB = AABB(min: .zero, max: .zero)
    /// Soldiers spawn on walkable ground inside these and can buy there early in a round.
    var attackerBuy = AABB(min: .zero, max: .zero)
    var defenderBuy = AABB(min: .zero, max: .zero)
    /// Must stand on walkable ground connected to both sites. Further spawns are found in the buy zones.
    var attackerSpawns: [float3] = []
    var defenderSpawns: [float3] = []
    /// Which way each team faces when it spawns. Yaw 0 looks north (-Z), pi south, +pi/2 west, -pi/2 east.
    var attackerFacing: Float = 0
    var defenderFacing: Float = .pi

    /// Spots bots hold. `look` is where they watch from there.
    struct HoldSpot { var position: float3; var look: float3 }
    var holdA: [HoldSpot] = []
    var holdB: [HoldSpot] = []
    /// Waypoints that vary how attackers approach; the last is near a site, the first near their spawn.
    var lanes: [[float3]] = []
    /// For each site (0 A, 1 B), the index in `lanes` that reaches it most directly.
    var preferredLane: [Int] = [0, 0]

    /// Open, flat ground for the character line-up: 9 m wide (x), with 8 m clear behind it toward +Z for the camera.
    var lineUpOrigin = float3.zero
    /// The menu camera circles this point.
    var menuCenter = float3.zero
    var menuRadius: Float = 26
    var menuHeight: Float = 11
    /// Battle royale data (POIs, loot spots, ziplines, jump towers): only the big map has it.
    var royale: RoyaleLayout?
    /// The big map's city: drawn by `WorldStream` in chunks rather than as one static buffer. Its collision is in
    /// `world` already.
    var city: CityModel?
    /// Whether the props' collision has been registered (`MapBuilder.addPropColliders`).
    var propCollidersAdded = false

    init(id: MapID = .saltline) {
        self.id = id
        switch id {
        case .saltline: buildSaltline()
        case .foundry: buildFoundry()
        case .cloister: buildCloister()
        case .zarichne: buildZarichne()
        case .timberfall: buildTimberfall()
        case .austin: buildAustin()
        case .austinCompact: buildAustinCompact()
        case .hillCountry: buildHillCountry()
        case .proving: buildProving()
        case .timberfallNight: buildTimberfallNight()
        case .austinKillstreak, .austinDownpour: buildAustin()
        }
        // A match map keeps everyone inside what is fought over, however high they climb. The battle royale maps have
        // their own edge (the ring), and the Proving Ground is a course to try movement on.
        if !id.isRoyale && id != .proving { world.keepIn = playArea }
        if city == nil { settleCollision() }
        // What gets destroyed is the world's; the city's renderer draws it from there.
        city?.damage = world.damage
        world.doors = DoorStream.off ? nil : city?.doors
        city?.glass = city.flatMap { GlassField($0, world: world) }
        world.glass = city?.glass
        prepareShots()
    }

    /// What bullets meet, the world as drawn (`ShotScene`): built at once on a match map, in the background on a battle
    /// royale map, where it takes a second or two and nobody shoots during the flight in. Until it is ready bullets meet
    /// the collision.
    func prepareShots() {
        guard city != nil else {
            world.shots = ShotScene.build(self)
            return
        }
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let scene = ShotScene.build(self)
            world.shots = scene
        }
    }

    // MARK: construction helpers

    /// A box. `solid: false` makes it trim that collision is settled for when the map is done (`settleCollision`): solid
    /// all the same unless it is paint on a surface or within reach of collision already there. Only `walk` lets it be
    /// walked through.
    func b(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float, _ y0: Float, _ y1: Float, _ mat: Mat, solid: Bool = true, walk: WalkThrough? = nil) {
        let box = AABB(min: float3(x0, y0 + lift, z0), max: float3(x1, y1 + lift, z1))
        boxes.append(MapBox(box: box, mat: mat, solid: solid && walk == nil, floor: lift, walk: walk))
        if solid && walk == nil { world.addSolid(box, metal: mat.isMetal) }
    }

    /// Settles the collision of every box built as trim (`solid: false`) once the map is done, so that what they are
    /// against is there: what is drawn is solid unless it can be walked through (`World.settle`).
    func settleCollision() {
        let rest = boxes.indices.filter { !boxes[$0].solid && boxes[$0].walk == nil }
        var add: [(AABB, Bool)] = []
        for i in rest {
            switch world.settle(boxes[i].box) {
            case .decal: boxes[i].walk = .decal
            case .covered: break
            case .solid(let parts): add += parts.map { ($0, boxes[i].mat.isMetal) }
            }
        }
        for (box, metal) in add { world.addSolid(box, metal: metal) }
    }

    /// A solid block with a plinth, cornice and evenly spaced shuttered windows.
    func building(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float, h: Float, _ mat: Mat, windows: Bool = true) {
        b(x0, x1, z0, z1, 0, h, mat)
        let trim: Mat = mat == .brick ? .sandstone : .concrete
        b(x0 - 0.05, x1 + 0.05, z0 - 0.05, z1 + 0.05, 0, 0.55, trim, solid: false)
        // The cornice rises above the block and a roof surface sits above that, so no two top faces
        // share a height. Coplanar overlapping faces z-fight (the roofs used to flicker).
        b(x0 - 0.18, x1 + 0.18, z0 - 0.18, z1 + 0.18, h - 0.3, h + 0.12, trim, solid: false)
        b(x0 + 0.2, x1 - 0.2, z0 + 0.2, z1 - 0.2, h + 0.12, h + 0.16, .floor, solid: false)
        guard windows else { return }
        func window(_ cx: Float, _ cz: Float, alongX: Bool, sign: Float) {
            let w: Float = 0.75, y0: Float = 3.5, y1: Float = 5.2
            let d: Float = 0.07
            if alongX {
                let z = sign > 0 ? z1 : z0
                let (a, c) = sign > 0 ? (z, z + d) : (z - d, z)
                b(cx - w - 0.12, cx + w + 0.12, a, c, y0 - 0.12, y1 + 0.12, trim, solid: false)
                let (a2, c2) = sign > 0 ? (z, z + d * 1.6) : (z - d * 1.6, z)
                b(cx - w, cx + w, a2, c2, y0, y1, .metal, solid: false)
            } else {
                let x = sign > 0 ? x1 : x0
                let (a, c) = sign > 0 ? (x, x + d) : (x - d, x)
                b(a, c, cz - w - 0.12, cz + w + 0.12, y0 - 0.12, y1 + 0.12, trim, solid: false)
                let (a2, c2) = sign > 0 ? (x, x + d * 1.6) : (x - d * 1.6, x)
                b(a2, c2, cz - w, cz + w, y0, y1, .metal, solid: false)
            }
        }
        guard h > 6 else { return }
        let spacing: Float = 5.5
        var x = x0 + spacing * 0.5
        while x < x1 - 1.5 {
            window(x, 0, alongX: true, sign: 1)
            window(x, 0, alongX: true, sign: -1)
            x += spacing
        }
        var z = z0 + spacing * 0.5
        while z < z1 - 1.5 {
            window(0, z, alongX: false, sign: 1)
            window(0, z, alongX: false, sign: -1)
            z += spacing
        }
    }

    /// Floor paint or paving: visual only, slightly above the ground.
    func slab(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float, _ mat: Mat) {
        b(x0, x1, z0, z1, 0, 0.015, mat, walk: .decal)
    }

    /// Steps climbing `rise` over `count` treads along the given axis direction.
    func stairs(x0: Float, x1: Float, z0: Float, z1: Float, top: Float, count: Int, axis: Character, ascending: Bool, _ mat: Mat) {
        // Each tread is its own box, so neighbouring steps never overlap in a shared plane.
        for i in 0..<count {
            let h = top * Float(i + 1) / Float(count + 1)
            let f0 = Float(i) / Float(count), f1 = Float(i + 1) / Float(count)
            if axis == "x" {
                let span = x1 - x0
                let (a0, a1) = ascending ? (x0 + span * f0, x0 + span * f1) : (x1 - span * f1, x1 - span * f0)
                b(a0, a1, z0, z1, 0, h, mat)
            } else {
                let span = z1 - z0
                let (a0, a1) = ascending ? (z0 + span * f0, z0 + span * f1) : (z1 - span * f1, z1 - span * f0)
                b(x0, x1, a0, a1, 0, h, mat)
            }
        }
    }

    /// A model. It collides as its shape (`PropCollider`) unless `walk` says it can be walked through; a tree, walked
    /// through as `.foliage`, still has its trunk.
    func prop(_ name: String, _ x: Float, _ z: Float, y: Float = 0, yaw: Float = 0, scale: Float = 1, walk: WalkThrough? = nil) {
        props.append(PropPlacement(name: name, position: float3(x, y + lift, z), yaw: yaw * .pi / 180, scale: scale, walk: walk))
    }

    /// How high the ground is at a point: zero on a flat map.
    func ground(_ x: Float, _ z: Float) -> Float { terrain?.height(x, z) ?? 0 }

    /// A point on the ground.
    func onGround(_ x: Float, _ z: Float) -> float3 { float3(x, ground(x, z), z) }

    /// A road or a path over the hills: a strip `width` wide along a line through the given points, rounded at the
    /// bends, its edges a little uneven.
    func road(_ through: [float2], width: Float, _ mat: Mat, lift: Float = 0.05) {
        guard through.count >= 2 else { return }
        // Points a metre apart along a smooth curve through them.
        var line: [float2] = []
        let pts = [through[0] * 2 - through[1]] + through + [through[through.count - 1] * 2 - through[through.count - 2]]
        for i in 0..<(through.count - 1) {
            let a = pts[i], b = pts[i + 1], c = pts[i + 2], d = pts[i + 3]
            let steps = Swift.max(Int(length(c - b).rounded(.up)), 1)
            for k in 0..<steps {
                let t = Float(k) / Float(steps)
                let p0 = b * 2, p1 = (c - a) * t
                let q2 = a * 2 - b * 5, q3 = b * 3 - a
                let p2 = (q2 + c * 4 - d) * (t * t), p3 = (q3 - c * 3 + d) * (t * t * t)
                line.append((p0 + p1 + p2 + p3) * 0.5)
            }
        }
        line.append(through[through.count - 1])
        let across = Swift.max(Int((width / 1.2).rounded(.up)), 2)
        var patch = GroundPatch(mat: mat, lift: lift)
        for (i, p) in line.enumerated() {
            let ahead = line[Swift.min(i + 1, line.count - 1)] - line[Swift.max(i - 1, 0)]
            let side = normalize(float2(-ahead.y, ahead.x))
            // The verges wander in and out a little, the same on every run.
            let wobble = 0.22 * sin(Float(i) * 0.37 + p.x * 0.11) + 0.12 * sin(Float(i) * 0.91 + p.y * 0.23)
            for k in 0...across {
                let f = Float(k) / Float(across) - 0.5
                patch.points.append(p + side * (f * (width + (abs(f) > 0.49 ? wobble : 0))))
                patch.inside.append((0.5 - abs(f)) * width)
            }
        }
        let row = UInt32(across + 1)
        for i in 0..<UInt32(line.count - 1) {
            for k in 0..<UInt32(across) {
                let a = i * row + k
                patch.triangles.append(contentsOf: [a, a + row, a + row + 1, a, a + row + 1, a + 1])
            }
        }
        groundPatches.append(patch)
    }

    /// A round patch of other ground: the grass of a clearing, the trodden earth of a yard. Its edge is uneven.
    func clearing(_ x: Float, _ z: Float, radius: Float, _ mat: Mat, lift: Float = 0.03) {
        let rings = Swift.max(Int(radius.rounded(.up)), 2), spokes = Swift.max(Int((radius * 3.2).rounded(.up)), 12)
        var patch = GroundPatch(mat: mat, lift: lift)
        patch.points.append(float2(x, z))
        patch.inside.append(radius)
        for r in 1...rings {
            for k in 0..<spokes {
                let a = Float(k) / Float(spokes) * 2 * .pi
                let edge = 1 + 0.10 * sin(a * 3 + x * 0.3) + 0.06 * sin(a * 7 + z * 0.7)
                let d = radius * Float(r) / Float(rings) * (1 + (edge - 1) * Float(r) / Float(rings))
                patch.points.append(float2(x + cos(a) * d, z + sin(a) * d))
                patch.inside.append(radius * (1 - Float(r) / Float(rings)))
            }
        }
        for k in 0..<UInt32(spokes) {
            patch.triangles.append(contentsOf: [0, 1 + (k + 1) % UInt32(spokes), 1 + k])
        }
        for r in 0..<UInt32(rings - 1) {
            for k in 0..<UInt32(spokes) {
                let a = 1 + r * UInt32(spokes) + k, b = 1 + r * UInt32(spokes) + (k + 1) % UInt32(spokes)
                let c = a + UInt32(spokes), d = b + UInt32(spokes)
                patch.triangles.append(contentsOf: [a, b, d, a, d, c])
            }
        }
        groundPatches.append(patch)
    }

    func paint(_ text: String, _ c: float3, normal: float3, height: Float, up: float3 = float3(0, 1, 0),
                       color: float4 = float4(0.75, 0.68, 0.18, 0.75)) {
        stencils.append(StencilPlacement(text: text, center: c, normal: normal, up: up, height: height, color: color))
    }

    func isInSite(_ p: float3) -> Int? {
        if siteA.contains(p) { return 0 }
        if siteB.contains(p) { return 1 }
        return nil
    }
}

/// A piece of ground drawn over the hills: its points on the map, the triangles between them, and how far above the
/// ground it lies so that it shows.
struct GroundPatch {
    var mat: Mat
    var lift: Float
    var points: [float2] = []
    var triangles: [UInt32] = []
    /// How far in from the patch's edge each point is, metres: it is drawn wearing out toward it (`scene_ground_fs`).
    var inside: [Float] = []

    init(mat: Mat, lift: Float) {
        self.mat = mat
        self.lift = lift
    }
}

/// Turns the map description into GPU buffers: subdivides faces, bakes sky visibility and lamp
/// light per vertex, and produces the static prop draw list.
final class MapBuilder {
    private struct Bucket {
        var verts: [Vertex] = []
        var indices: [UInt32] = []
        /// The index in `map.boxes` of the box each triangle belongs to.
        var owners: [Int32] = []
    }

    /// The static map buffer exactly as uploaded, for checks such as `--zfight-report`.
    struct Uploaded {
        var vertices: [Vertex]
        var indices: [UInt32]
        /// For each triangle (every three indices), the index in `map.boxes` of the box it was drawn for.
        var owners: [Int32]
    }

    /// `inspect`, if given, receives the static map buffer as uploaded.
    static func buildGeometry(map: GameMap, renderer: Renderer, inspect: ((Uploaded) -> Void)? = nil) -> [DrawItem] {
        renderer.apply(environment: map.environment, area: map.playArea)
        if let city = map.city {
            // The big map streams: nothing static to upload, no props as draw items.
            renderer.clearMap()
            renderer.stencils = []
            renderer.attach(city: city)
            // Its barrels, the map's only props: drawn apart, where they are now (`PresenterBarrels.swift`).
            map.barrelItems.removeAll()
            let samples = hemisphereSamples(12)
            for (k, p) in map.props.enumerated() where p.walk == nil && Game.isBarrel(p.name) {
                let model = renderer.models.model(p.name)
                let m = float4x4(translation: p.position) * float4x4(rotationY: p.yaw) * float4x4(scale: float3(repeating: p.scale))
                let top = m.transformPoint(float3(0, model.bounds.max.y, 0)) + float3(0, 0.05, 0)
                let vis = map.world.skyVisibility(at: top, samples: samples)
                map.barrelItems[k] = DrawItem(model: model, matrix: m, baked: float4(0, 0, 0, vis * 0.85 + 0.05))
            }
            renderer.night.load(map, textures: renderer.textures)
            return []
        }
        renderer.detachCity()
        renderer.night.load(map, textures: renderer.textures)
        // (A night's lamps light each point as it is drawn: none of them is baked.)
        let lamps = map.nightLit ? [] : map.lamps
        // Props first: their colliders also shadow the bake.
        var items: [DrawItem] = []
        let samples = hemisphereSamples(32)
        var placed: [(PropPlacement, Model, float4x4)] = []
        addPropColliders(map: map, models: renderer.models)
        // Each lamp's lantern, which its own light shines out of.
        let fixtures = map.lamps.map { map.world.fixture(of: $0) }
        map.lampFixtures = fixtures
        if !map.lamps.isEmpty { print("lamps: \(map.lamps.count), \(fixtures.compactMap { $0 }.count) shining out of a lantern") }
        for p in map.props {
            let model = renderer.models.model(p.name)
            let m = float4x4(translation: p.position) * float4x4(rotationY: p.yaw) * float4x4(scale: float3(repeating: p.scale))
            placed.append((p, model, m))
        }
        map.barrelItems.removeAll()
        var trees: [Grove.Tree] = []
        for (k, (p, model, m)) in placed.enumerated() {
            // Sample above the prop so its own collider doesn't black it out.
            let top = m.transformPoint(float3(0, model.bounds.max.y, 0)) + float3(0, 0.05, 0)
            var vis = map.world.skyVisibility(at: top, samples: samples)
            // A rock or a bush under the trees is in their shade; a tree's own top is not.
            if let shade = map.groundShade, model.bounds.max.y * p.scale < 3.5 { vis *= shade(p.position.x, p.position.z) }
            if Grove.names.contains(p.name) {
                trees.append(Grove.Tree(name: p.name, position: p.position, yaw: p.yaw, scale: p.scale, sky: vis * 0.85 + 0.05))
                continue
            }
            var lamp = float3.zero
            for (k, l) in lamps.enumerated() {
                let d = length(l.position - top)
                if d < l.radius && map.world.lampReaches(top, l, fixture: fixtures[k]) {
                    let f = saturate(1 - d / l.radius)
                    lamp += l.color * f * f * 0.6
                }
            }
            let item = DrawItem(model: model, matrix: m, baked: float4(lamp.x, lamp.y, lamp.z, vis * 0.85 + 0.05))
            // A barrel on a team map can be blown up or shoved: drawn apart, where it is.
            if map.city == nil && p.walk == nil && (p.name == Game.barrelModel || Game.pushableBarrels.contains(p.name)) {
                map.barrelItems[k] = item
            } else {
                items.append(item)
            }
        }

        var buckets = [Bucket](repeating: Bucket(), count: Mat.allCases.count)
        // Each box is drawn a few millimetres larger than its collider (colliders are untouched), by an amount
        // chosen so that faces sharing a plane end up apart and can't z-fight.
        let grow = inflations(map.boxes)
        for (i, mb) in map.boxes.enumerated() {
            var drawn = mb
            drawn.box = drawnBox(mb, grow: grow[i])
            emit(drawn, owner: i, into: &buckets[mb.mat.rawValue])
        }
        let built = buckets.map(\.indices.count)
        emitGround(map, into: &buckets)
        var shade: ((float3) -> Float)?
        if let terrain = map.terrain, let under = map.groundShade {
            // Only what lies on the ground: a roof or a tower's floor is above the leaves' shade or out of it.
            shade = { p in p.y < terrain.height(p.x, p.z) + 0.6 ? under(p.x, p.z) : 1 }
        }
        bake(buckets: &buckets, world: map.world, lamps: lamps, fixtures: fixtures, shade: shade)

        var allVerts: [Vertex] = []
        var allIndices: [UInt32] = []
        var allOwners: [Int32] = []
        var chunks: [MapChunk] = []
        for mat in Mat.allCases {
            let bucket = buckets[mat.rawValue]
            guard !bucket.indices.isEmpty else { continue }
            let base = UInt32(allVerts.count)
            allVerts.append(contentsOf: bucket.verts)
            let start = allIndices.count
            allIndices.append(contentsOf: bucket.indices.map { $0 + base })
            allOwners.append(contentsOf: bucket.owners)
            let dir = AssetPath.root.appendingPathComponent("textures")
            let t = renderer.textures
            let material = Material(
                albedo: t.load(dir.appendingPathComponent("\(mat.file)_diff.jpg"), srgb: true),
                normal: t.load(dir.appendingPathComponent("\(mat.file)_nor.jpg"), srgb: false),
                arm: t.load(dir.appendingPathComponent("\(mat.file)_arm.jpg"), srgb: false))
            // The hills themselves, after the boxes of the same material, are drawn as natural ground.
            let boxes = built[mat.rawValue]
            if boxes > 0 { chunks.append(MapChunk(material: material, indexStart: start, indexCount: boxes)) }
            if bucket.indices.count > boxes {
                chunks.append(MapChunk(material: material, indexStart: start + boxes, indexCount: bucket.indices.count - boxes, ground: groundKind(mat)))
            }
        }
        renderer.setMap(vertices: allVerts, indices: allIndices, chunks: chunks)
        renderer.plant(trees)
        inspect?(Uploaded(vertices: allVerts, indices: allIndices, owners: allOwners))
        print("map: \(map.boxes.count) boxes, \(map.props.count) props, \(allVerts.count) vertices, \(map.world.solids.count) solids")

        // Painted stencils
        var cache: [String: (MTLTexture, Float)] = [:]
        var decals: [String: StencilDecal] = [:]
        for s in map.stencils where s.height > 0.1 {
            let (tex, aspect) = cache[s.text] ?? makeStencilTexture(device: renderer.device, queue: renderer.queue, text: s.text)
            cache[s.text] = (tex, aspect)
            let up = s.up * s.height * 0.5
            let right = normalize(cross(s.up, s.normal)) * s.height * 0.5 * aspect
            let c = s.center + s.normal * 0.012
            let col = s.color * float4(s.color.w, s.color.w, s.color.w, 1) * float4(float3(repeating: map.nightLit ? 0.03 : 0.34), 1)
            func v(_ p: float3, _ u: Float, _ vv: Float) -> ParticleVertex {
                ParticleVertex(px: p.x, py: p.y, pz: p.z, u: u, v: vv, mode: 2, r: col.x, g: col.y, b: col.z, a: col.w)
            }
            let tl = v(c - right + up, 0, 0), tr = v(c + right + up, 1, 0), br = v(c + right - up, 1, 1), bl = v(c - right - up, 0, 1)
            var d = decals[s.text] ?? StencilDecal(texture: tex, vertices: [])
            d.vertices.append(contentsOf: [tl, tr, br, tl, br, bl])
            decals[s.text] = d
        }
        renderer.stencils = Array(decals.values)
        return items
    }

    /// Every solid prop's collision, fitted to its model (`PropCollider`). Done once per map, by `buildGeometry` or, with
    /// no renderer, by a check that only needs the shapes (`--leak-report`).
    static func addPropColliders(map: GameMap, models: ModelLibrary) {
        guard !map.propCollidersAdded else { return }
        map.propCollidersAdded = true
        for p in map.props {
            let m = float4x4(translation: p.position) * float4x4(rotationY: p.yaw) * float4x4(scale: float3(repeating: p.scale))
            let fitted = PropCollider.placed(models.model(p.name), at: m)
            switch p.walk {
            case nil: map.world.addProp(fitted)
            case .foliage?:
                // A tree: its trunk as drawn, as a city tree's (`TreeTrunks`); a slice round its foot only where none can
                // be found. A hedge or a bush (no trunk under it) is walked through.
                let foot = PropCollider.trunk(fitted)
                if !foot.isEmpty, let boxes = TreeTrunks.boxes(prop: p) {
                    for b in boxes { map.world.addSolid(b, tag: SolidTag.tree) }
                } else {
                    map.world.addProp(foot)
                }
            default: break
            }
        }
    }

    /// The box as drawn: `grow` larger all round, except that nothing is lifted off the ground plane, or its
    /// underside would start to show.
    private static func drawnBox(_ mb: MapBox, grow: Float) -> AABB {
        var b = AABB(min: mb.box.min - grow, max: mb.box.max + grow)
        if mb.box.min.y <= 0 { b.min.y = mb.box.min.y }
        return b
    }

    /// How much larger than its collider each box is drawn. Growing every box by the same amount would only move
    /// the fight between faces that share a plane: boxes that touch or overlap would draw those faces over each
    /// other again (a wall and the roof slab on it, two abutting slabs). So each box takes, from 1.6 to 6.4 mm, an
    /// amount that keeps its faces at least 1.6 mm from the same-facing, overlapping faces of its neighbours,
    /// choosing like colouring a map (the box with the most neighbours already decided goes next; a slab ringed by
    /// walls needs four amounts), then mending what's left by moving one box, or one box and the few in its way.
    /// It doesn't know which faces are buried against other boxes, so a crowded corner can still come out short:
    /// `--zfight-report` checks the result.
    private static func inflations(_ boxes: [MapBox]) -> [Float] {
        // Four amounts 1.6 mm apart for faces in one plane, then the ones between for faces a little apart.
        let choices: [Float] = [0.0016, 0.0032, 0.0048, 0.0064, 0.002, 0.0024, 0.0028, 0.0036, 0.004, 0.0044, 0.0052, 0.0056, 0.006]
        let want: Float = 0.00155, most: Float = 0.0064
        func hasBottom(_ mb: MapBox, _ d: AABB) -> Bool { !mb.skipBottom || d.min.y > mb.floor + 0.01 }
        /// How close the nearest same-facing faces of the two boxes come where they overlap, as drawn. Faces that
        /// overlap by less than 1.5 cm² (boxes touching at a corner) don't count: too small to see flicker.
        func gap(_ a: MapBox, _ ga: Float, _ b: MapBox, _ gb: Float) -> Float {
            let p = drawnBox(a, grow: ga), q = drawnBox(b, grow: gb)
            var g = Float.greatestFiniteMagnitude
            for axis in 0..<3 {
                let u = (axis + 1) % 3, v = (axis + 2) % 3
                let ou = Swift.min(p.max[u], q.max[u]) - Swift.max(p.min[u], q.min[u])
                let ov = Swift.min(p.max[v], q.max[v]) - Swift.max(p.min[v], q.min[v])
                guard ou > 0, ov > 0, ou * ov > 0.00015 else { continue }
                g = Swift.min(g, abs(p.max[axis] - q.max[axis]))
                if axis != 1 || (hasBottom(a, p) && hasBottom(b, q)) { g = Swift.min(g, abs(p.min[axis] - q.min[axis])) }
            }
            return g
        }
        // Neighbours: boxes whose faces could come within `want` of each other for some amounts. Found by sweeping
        // along x.
        let order = boxes.indices.sorted { boxes[$0].box.min.x < boxes[$1].box.min.x }
        var near = [[Int]](repeating: [], count: boxes.count)
        for (k, i) in order.enumerated() {
            let a = boxes[i].box
            for j in order[(k + 1)...] {
                let b = boxes[j].box
                if b.min.x > a.max.x + 2 * most { break }
                if b.min.y > a.max.y + 2 * most || a.min.y > b.max.y + 2 * most || b.min.z > a.max.z + 2 * most || a.min.z > b.max.z + 2 * most {
                    continue
                }
                if gap(boxes[i], most, boxes[j], most) < most - choices[0] + want {
                    near[i].append(j)
                    near[j].append(i)
                }
            }
        }
        var grow = [Float](repeating: 0, count: boxes.count)
        var done = [Bool](repeating: false, count: boxes.count)
        // The different amounts already taken by each box's neighbours.
        var taken = [Set<Float>](repeating: [], count: boxes.count)
        var open = Set(boxes.indices.filter { !near[$0].isEmpty })
        for i in boxes.indices where near[i].isEmpty { grow[i] = choices[i % 4] }
        while let i = open.max(by: { (taken[$0].count, near[$0].count, -$0) < (taken[$1].count, near[$1].count, -$1) }) {
            open.remove(i)
            var best = choices[0], bestGap = -Float.greatestFiniteMagnitude
            for c in choices {
                var g = Float.greatestFiniteMagnitude
                for j in near[i] where done[j] { g = Swift.min(g, gap(boxes[i], c, boxes[j], grow[j])) }
                if g >= want {
                    best = c
                    break
                }
                if g > bestGap { (best, bestGap) = (c, g) }
            }
            grow[i] = best
            done[i] = true
            for j in near[i] { taken[j].insert(best) }
        }
        // Where that left a box too close to a neighbour, it takes the amount that leaves the fewest neighbours too
        // close, then the furthest from them, until nothing improves.
        for _ in 0..<30 {
            var changed = false
            for i in boxes.indices where !near[i].isEmpty {
                func score(_ c: Float) -> (Int, Float) {
                    var close = 0, worst = Float.greatestFiniteMagnitude
                    for j in near[i] {
                        let g = gap(boxes[i], c, boxes[j], grow[j])
                        if g < want { close += 1 }
                        worst = Swift.min(worst, g)
                    }
                    return (close, worst)
                }
                var best = score(grow[i])
                guard best.0 > 0 else { continue }
                for c in choices {
                    let s = score(c)
                    if s.0 < best.0 || (s.0 == best.0 && s.1 > best.1 + 0.0001) {
                        (grow[i], best) = (c, s)
                        changed = true
                    }
                }
            }
            if !changed { break }
        }
        // Last, a box still too close to a neighbour tries each amount again, moving the few neighbours that would then
        // be too close to it, if each of them has an amount that leaves it clear.
        func clear(_ k: Int, _ c: Float) -> Bool { near[k].allSatisfy { gap(boxes[k], c, boxes[$0], grow[$0]) >= want } }
        for i in boxes.indices where !clear(i, grow[i]) {
            for c in choices {
                let clash = near[i].filter { gap(boxes[i], c, boxes[$0], grow[$0]) < want }
                guard clash.count <= 3 else { continue }
                let before = grow
                grow[i] = c
                var moved = true
                for k in clash {
                    guard let ck = choices.first(where: { clear(k, $0) }) else {
                        moved = false
                        break
                    }
                    grow[k] = ck
                }
                if moved && clear(i, c) { break }
                grow = before
            }
        }
        return grow
    }

    /// Emits the box faces as grids of quads about a metre across.
    private static func emit(_ mb: MapBox, owner: Int, into b: inout Bucket) {
        let mn = mb.box.min, mx = mb.box.max
        let scale = 1 / mb.mat.uvScale

        func face(origin: float3, uAxis: float3, vAxis: float3, normal: float3) {
            let lu = length(uAxis), lv = length(vAxis)
            guard lu > 1e-4, lv > 1e-4 else { return }
            let nu = Swift.max(Int(ceil(lu / 1.0)), 1), nv = Swift.max(Int(ceil(lv / 1.0)), 1)
            let base = UInt32(b.verts.count)
            for j in 0...nv {
                for i in 0...nu {
                    let p = origin + uAxis * (Float(i) / Float(nu)) + vAxis * (Float(j) / Float(nv))
                    // World-space box mapping keeps texel density uniform and seams aligned.
                    let uv: float2
                    if abs(normal.y) > 0.5 {
                        uv = float2(p.x, p.z) * scale
                    } else if abs(normal.x) > 0.5 {
                        uv = float2(p.z, -p.y) * scale
                    } else {
                        uv = float2(p.x, -p.y) * scale
                    }
                    b.verts.append(Vertex(px: p.x, py: p.y, pz: p.z, nx: normal.x, ny: normal.y, nz: normal.z,
                                          u: uv.x, v: uv.y, lr: 0, lg: 0, lb: 0, ao: 1))
                }
            }
            let row = UInt32(nu + 1)
            for j in 0..<UInt32(nv) {
                for i in 0..<UInt32(nu) {
                    let a = base + j * row + i
                    let c = a + 1
                    let d = a + row
                    let e = d + 1
                    b.indices.append(contentsOf: [a, c, e, a, e, d])
                    b.owners.append(contentsOf: [Int32(owner), Int32(owner)])
                }
            }
        }
        let dx = float3(mx.x - mn.x, 0, 0), dy = float3(0, mx.y - mn.y, 0), dz = float3(0, 0, mx.z - mn.z)
        // Each origin/axis pair is wound counter-clockwise seen from outside.
        face(origin: float3(mn.x, mx.y, mx.z), uAxis: dx, vAxis: -dz, normal: float3(0, 1, 0))
        if !mb.skipBottom || mn.y > mb.floor + 0.01 {
            face(origin: float3(mn.x, mn.y, mn.z), uAxis: dx, vAxis: dz, normal: float3(0, -1, 0))
        }
        face(origin: float3(mn.x, mn.y, mx.z), uAxis: dx, vAxis: dy, normal: float3(0, 0, 1))
        face(origin: float3(mx.x, mn.y, mn.z), uAxis: -dx, vAxis: dy, normal: float3(0, 0, -1))
        face(origin: float3(mx.x, mn.y, mx.z), uAxis: -dz, vAxis: dy, normal: float3(1, 0, 0))
        face(origin: float3(mn.x, mn.y, mn.z), uAxis: dz, vAxis: dy, normal: float3(-1, 0, 0))
    }

    /// The natural ground (`GroundType`, `scene_ground_fs`) a material of the hills or of a patch on them is drawn as.
    private static func groundKind(_ mat: Mat) -> UInt32? {
        switch mat {
        case .forest, .floor: return 2
        case .dirt: return 3
        case .gravel: return 8
        case .lawn: return 0
        default: return nil
        }
    }

    /// The hills themselves, each square of them two triangles in whatever covers the ground there, and the roads
    /// and clearings laid over them.
    private static func emitGround(_ map: GameMap, into buckets: inout [Bucket]) {
        guard let terrain = map.terrain else { return }
        func vertex(_ x: Float, _ y: Float, _ z: Float, _ mat: Mat) -> Vertex {
            let n = terrain.normal(x, z)
            let scale = 1 / mat.uvScale
            return Vertex(px: x, py: y, pz: z, nx: n.x, ny: n.y, nz: n.z, u: x * scale, v: z * scale, lr: 0, lg: 0, lb: 0, ao: 1)
        }
        // Each material keeps its own copy of the corners it uses, shared between its triangles.
        var corner = [[Int32]](repeating: [], count: Mat.allCases.count)
        func index(_ ix: Int, _ iz: Int, _ mat: Mat) -> UInt32 {
            if corner[mat.rawValue].isEmpty { corner[mat.rawValue] = [Int32](repeating: -1, count: terrain.nx * terrain.nz) }
            let at = iz * terrain.nx + ix
            if corner[mat.rawValue][at] < 0 {
                corner[mat.rawValue][at] = Int32(buckets[mat.rawValue].verts.count)
                let p = terrain.cornerPosition(ix, iz)
                var v = vertex(p.x, p.y, p.z, mat)
                if groundKind(mat) != nil { v.u = 1000 }      // nowhere near a patch's edge
                buckets[mat.rawValue].verts.append(v)
            }
            return UInt32(corner[mat.rawValue][at])
        }
        let cover = map.groundCover ?? { _, _ in Mat.lawn }
        let c = terrain.cell
        for iz in 0..<(terrain.nz - 1) {
            for ix in 0..<(terrain.nx - 1) {
                let x = terrain.minX + Float(ix) * c, z = terrain.minZ + Float(iz) * c
                // Cut from this corner to the far one, as `Terrain.height` takes it. Counter-clockwise from above.
                let first = cover(x + c * 2 / 3, z + c / 3), second = cover(x + c / 3, z + c * 2 / 3)
                buckets[first.rawValue].indices.append(contentsOf: [index(ix, iz, first), index(ix + 1, iz + 1, first), index(ix + 1, iz, first)])
                buckets[first.rawValue].owners.append(-1)
                buckets[second.rawValue].indices.append(contentsOf: [index(ix, iz, second), index(ix, iz + 1, second), index(ix + 1, iz + 1, second)])
                buckets[second.rawValue].owners.append(-1)
            }
        }
        for patch in map.groundPatches {
            let base = UInt32(buckets[patch.mat.rawValue].verts.count)
            for (i, p) in patch.points.enumerated() {
                var v = vertex(p.x, terrain.height(p.x, p.y) + patch.lift, p.y, patch.mat)
                if groundKind(patch.mat) != nil { v.u = patch.inside[i] }
                buckets[patch.mat.rawValue].verts.append(v)
            }
            for t in stride(from: 0, to: patch.triangles.count, by: 3) {
                // Whichever way round it was given, it faces up.
                let a = patch.points[Int(patch.triangles[t])], b = patch.points[Int(patch.triangles[t + 1])], d = patch.points[Int(patch.triangles[t + 2])]
                let clockwise = (b.x - a.x) * (d.y - a.y) - (b.y - a.y) * (d.x - a.x) > 0
                let order = clockwise ? [t, t + 2, t + 1] : [t, t + 1, t + 2]
                buckets[patch.mat.rawValue].indices.append(contentsOf: order.map { base + patch.triangles[$0] })
                buckets[patch.mat.rawValue].owners.append(-1)
            }
        }
    }

    private static func bake(buckets: inout [Bucket], world: World, lamps: [Lamp], fixtures: [Int?], shade: ((float3) -> Float)? = nil) {
        let start = Date()
        let dirs = hemisphereSamples(48)
        for bi in buckets.indices where !buckets[bi].verts.isEmpty {
            let count = buckets[bi].verts.count
            buckets[bi].verts.withUnsafeMutableBufferPointer { ptr in
                let verts = ptr.baseAddress!
                DispatchQueue.concurrentPerform(iterations: count) { i in
                    let v = verts[i]
                    let n = float3(v.nx, v.ny, v.nz)
                    let p = float3(v.px, v.py, v.pz) + n * 0.03
                    // Build a basis so the hemisphere samples surround this normal.
                    let t = abs(n.y) > 0.9 ? float3(1, 0, 0) : normalize(cross(float3(0, 1, 0), n))
                    let b = cross(n, t)
                    var open: Float = 0
                    for d in dirs {
                        let w = t * d.x + n * d.y + b * d.z
                        if world.raycast(origin: p, dir: w, maxT: 60) == nil {
                            // Light from below the horizon is sand bounce: dimmer than open sky.
                            open += w.y >= 0 ? 1 : 0.55
                        }
                    }
                    var ao = open / Float(dirs.count)
                    if abs(n.y) < 0.5 { ao = Swift.min(ao * 1.6, 1) } // walls can only see half the sky
                    if let shade { ao *= shade(float3(v.px, v.py, v.pz)) }
                    var lit = float3.zero
                    for (k, l) in lamps.enumerated() {
                        let toL = l.position - p
                        let dist = length(toL)
                        if dist >= l.radius { continue }
                        let ndl = dot(n, toL / dist)
                        if ndl <= 0 { continue }
                        if !world.lampReaches(p, l, fixture: fixtures[k]) { continue }
                        let f = saturate(1 - dist / l.radius)
                        lit += l.color * ndl * f * f
                    }
                    verts[i].ao = Swift.max(ao, 0.035)
                    verts[i].lr = lit.x
                    verts[i].lg = lit.y
                    verts[i].lb = lit.z
                }
            }
        }
        let direct = Date()
        if !InteriorField.off { bounce(buckets: &buckets, world: world) }
        print(String(format: "light bake: %.2fs, %.2f of it what comes back off things", Date().timeIntervalSince(start), Date().timeIntervalSince(direct)))
    }

    /// Light off what is round it, for what sees little of the sky: a ceiling is lit by its floor. Each point's rays land
    /// on others whose own light has just been worked out, kept by the two metre cube they are in.
    private static func bounce(buckets: inout [Bucket], world: World) {
        var lo = float3(repeating: .greatestFiniteMagnitude), hi = -lo
        for b in buckets { for v in b.verts { let p = float3(v.px, v.py, v.pz); lo = simd_min(lo, p); hi = simd_max(hi, p) } }
        guard lo.x < hi.x else { return }
        let cell: Float = 2
        let n = SIMD3<Int32>((hi - lo) / cell) &+ 1
        let total = Int(n.x) * Int(n.y) * Int(n.z)
        guard total < 6_000_000 else { return }
        func at(_ p: float3) -> Int {
            let i = simd_clamp(SIMD3<Int32>((p - lo) / cell), SIMD3(repeating: 0), n &- 1)
            return (Int(i.y) * Int(n.z) + Int(i.z)) * Int(n.x) + Int(i.x)
        }
        // rgb the lamps' light, w the sky's; and how many points there are.
        var light = [float4](repeating: .zero, count: total), count = [Float](repeating: 0, count: total)
        for b in buckets {
            for v in b.verts {
                let i = at(float3(v.px + v.nx * 0.05, v.py + v.ny * 0.05, v.pz + v.nz * 0.05))
                light[i] += float4(v.lr, v.lg, v.lb, v.ao)
                count[i] += 1
            }
        }
        for i in 0..<total where count[i] > 0 { light[i] /= count[i] }
        // The middle of a big face has no points of its own: as its neighbours are.
        for _ in 0..<3 {
            let was = light, had = count
            for y in 0..<Int(n.y) {
                for z in 0..<Int(n.z) {
                    for x in 0..<Int(n.x) {
                        let i = (y * Int(n.z) + z) * Int(n.x) + x
                        if had[i] > 0 { continue }
                        var sum = float4.zero, k: Float = 0
                        for dz in -1...1 {
                            for dx in -1...1 where x + dx >= 0 && x + dx < Int(n.x) && z + dz >= 0 && z + dz < Int(n.z) {
                                let j = i + dz * Int(n.x) + dx
                                if had[j] > 0 { sum += was[j]; k += 1 }
                            }
                        }
                        if k > 0 { light[i] = sum / k; count[i] = 1 }
                    }
                }
            }
        }
        let dirs = hemisphereSamples(16)
        for bi in buckets.indices where !buckets[bi].verts.isEmpty {
            let many = buckets[bi].verts.count
            buckets[bi].verts.withUnsafeMutableBufferPointer { ptr in
                let verts = ptr.baseAddress!
                DispatchQueue.concurrentPerform(iterations: many) { i in
                    let v = verts[i]
                    guard v.ao < 0.42 else { return }
                    let normal = float3(v.nx, v.ny, v.nz), p = float3(v.px, v.py, v.pz) + normal * 0.03
                    let t = abs(normal.y) > 0.9 ? float3(1, 0, 0) : normalize(cross(float3(0, 1, 0), normal)), b = cross(normal, t)
                    var sum = float4.zero
                    for d in dirs {
                        let w = t * d.x + normal * d.y + b * d.z
                        if let h = world.raycast(origin: p, dir: w, maxT: 30) { sum += light[at(h.position + h.normal * 0.05)] }
                    }
                    sum /= Float(dirs.count)
                    // (Never so much that it counts as out in the rain.)
                    verts[i].ao = Swift.max(v.ao, Swift.min(v.ao + sum.w * 0.8 + 0.16, 0.29))
                    verts[i].lr += sum.x * 0.4
                    verts[i].lg += sum.y * 0.36
                    verts[i].lb += sum.z * 0.3
                }
            }
        }
    }
}

/// Collision fitted to a prop's model, so that it is solid where the model is and nowhere else. The model is cut into
/// thin slices; each piece of a slice (a table's legs are four) is wrapped in a convex outline; and neighbouring slices
/// that agree to within `tolerance` become one prism. So a crate is one box, a barrel is round, a road barrier steps in
/// toward its top, and a prop turned at any angle is turned with it. `--collision-report` measures the fit.
enum PropCollider {
    static let slice: Float = 0.05
    static let tolerance: Float = 0.02
    /// Corners an outline keeps at most: a barrel's round becomes sixteen sides, a few millimetres inside its rim.
    static let maxCorners = 16
    private static var cache: [String: [Prism]] = [:]
    private static let lock = NSLock()

    /// The model's triangles, in its own space.
    static func triangles(_ model: Model) -> [(float3, float3, float3)] {
        let vertexCount = model.vertexBuffer.length / MemoryLayout<Vertex>.stride
        let v = model.vertexBuffer.contents().bindMemory(to: Vertex.self, capacity: vertexCount)
        let indexCount = model.indexBuffer.length / 4
        let idx = model.indexBuffer.contents().bindMemory(to: UInt32.self, capacity: indexCount)
        func p(_ i: Int) -> float3 { let q = v[Int(idx[i])]; return float3(q.px, q.py, q.pz) }
        return stride(from: 0, to: indexCount - 2, by: 3).map { (p($0), p($0 + 1), p($0 + 2)) }
    }

    /// The prisms for a prop placed with the matrix `m` (a turn about the vertical, a uniform scale and a move).
    static func placed(_ model: Model, at m: float4x4) -> [Prism] {
        fit(model).map { p in
            Prism(points: p.points.map { let w = m.transformPoint(float3($0.x, 0, $0.y)); return float2(w.x, w.z) },
                  y0: m.transformPoint(float3(0, p.y0, 0)).y, y1: m.transformPoint(float3(0, p.y1, 0)).y)
        }
    }

    /// The trunk of a tree fitted as a whole (`placed`): the narrow prisms standing on its foot, up to where it spreads
    /// into branches or leaves. Nothing for a bush, a hedge or a cypress, leafy to the ground.
    static func trunk(_ prisms: [Prism]) -> [Prism] {
        guard let foot = prisms.map(\.y0).min() else { return [] }
        var out: [Prism] = []
        var top = foot
        for p in prisms.sorted(by: { $0.y0 < $1.y0 }) {
            guard p.y0 <= top + 0.01 else { break }
            let b = p.bounds
            guard Swift.max(b.max.x - b.min.x, b.max.z - b.min.z) <= 0.9 else { break }
            out.append(p)
            top = Swift.max(top, p.y1)
        }
        return out
    }

    /// The prisms in the model's own space, worked out once per model.
    static func fit(_ model: Model) -> [Prism] {
        fit(key: model.name, bottom: model.bounds.min.y, top: model.bounds.max.y) { triangles(model) }
    }

    /// The prisms round any triangles, worked out once per `key`: a facade kit piece, say (`--leak-report`).
    static func fit(key: String, triangles tris: @autoclosure () -> [(float3, float3, float3)]) -> [Prism] {
        if isFitted(key) { return fit(key: key, bottom: 0, top: 0) { [] } }
        let tris = tris()
        var bottom = Float.greatestFiniteMagnitude, top = -Float.greatestFiniteMagnitude
        for (a, b, c) in tris {
            bottom = Swift.min(bottom, a.y, b.y, c.y)
            top = Swift.max(top, a.y, b.y, c.y)
        }
        guard bottom < top else { return [] }
        return fit(key: key, bottom: bottom, top: top) { tris }
    }

    /// Whether a shape has been fitted already.
    static func isFitted(_ key: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return cache[key] != nil
    }

    private static func fit(key: String, bottom: Float, top: Float, _ make: () -> [(float3, float3, float3)]) -> [Prism] {
        lock.lock()
        if let known = cache[key] {
            lock.unlock()
            return known
        }
        lock.unlock()
        let tris = make()
        let count = Swift.max(1, Int(ceil((top - bottom) / slice)))
        let step = (top - bottom) / Float(count)
        // Where the surface is inside each slice: each triangle cut to it, traced round every few centimetres so that a
        // big flat face is a continuous line of points, not just its far corners.
        var slices = [[float2]](repeating: [], count: count)
        for (a, b, c) in tris {
            let lo = Swift.min(a.y, b.y, c.y), hi = Swift.max(a.y, b.y, c.y)
            let first = Swift.max(0, Swift.min(count - 1, Int((lo - bottom) / step)))
            let last = Swift.max(0, Swift.min(count - 1, Int((hi - bottom) / step)))
            for k in first...last {
                // A hair either way, so a flat face lying on a slice's edge (a crate's lid, at the very top) is in it.
                let y0 = bottom + Float(k) * step, y1 = k == count - 1 ? top : y0 + step
                let cut = clip([a, b, c], from: y0 - 1e-4, to: y1 + 1e-4).map { float2($0.x, $0.z) }
                for i in cut.indices {
                    let p = cut[i], q = cut[(i + 1) % cut.count]
                    let n = Int(length(q - p) / 0.03)
                    for s in 0...n { slices[k].append(p + (q - p) * (Float(s) / Float(n + 1))) }
                }
            }
        }
        var tol = tolerance
        var prisms = merge(slices.map(pieces), bottom: bottom, step: step, tolerance: tol)
        // Something with a great many pieces gets a coarser fit rather than hundreds of prisms.
        while prisms.count > 24 && tol < 0.2 {
            tol *= 2
            prisms = merge(slices.map(pieces), bottom: bottom, step: step, tolerance: tol)
        }
        lock.lock()
        cache[key] = prisms
        lock.unlock()
        return prisms
    }

    /// A polygon cut to the slab between two heights.
    static func clip(_ poly: [float3], from y0: Float, to y1: Float) -> [float3] {
        func cut(_ poly: [float3], keep: (float3) -> Float) -> [float3] {
            var out: [float3] = []
            for i in poly.indices {
                let p = poly[i], q = poly[(i + 1) % poly.count]
                let dp = keep(p), dq = keep(q)
                if dp >= 0 { out.append(p) }
                if (dp >= 0) != (dq >= 0) { out.append(p + (q - p) * (dp / (dp - dq))) }
            }
            return out
        }
        return cut(cut(poly) { $0.y - y0 }) { y1 - $0.y }
    }

    /// A slice's points in separate pieces (points within a few centimetres of each other belong together), each
    /// wrapped in its convex outline.
    private static func pieces(_ points: [float2]) -> [[float2]] {
        guard !points.isEmpty else { return [] }
        let cell: Float = 0.06
        var cells: [SIMD2<Int32>: [Int]] = [:]
        for (i, p) in points.enumerated() {
            cells[SIMD2(Int32((p.x / cell).rounded(.down)), Int32((p.y / cell).rounded(.down))), default: []].append(i)
        }
        var seen = Set<SIMD2<Int32>>()
        var result: [[float2]] = []
        for start in cells.keys where !seen.contains(start) {
            var stack = [start], members: [float2] = []
            seen.insert(start)
            while let c = stack.popLast() {
                members += cells[c]!.map { points[$0] }
                for dx in Int32(-1)...1 {
                    for dz in Int32(-1)...1 {
                        let n = c &+ SIMD2(dx, dz)
                        if cells[n] != nil && seen.insert(n).inserted { stack.append(n) }
                    }
                }
            }
            let hull = convexHull(members)
            if hull.count >= 3 { result.append(simplify(hull)) }
        }
        return result
    }

    /// Andrew's monotone chain, counter-clockwise.
    static func convexHull(_ points: [float2]) -> [float2] {
        let p = points.sorted { $0.x != $1.x ? $0.x < $1.x : $0.y < $1.y }
        guard p.count >= 3 else { return p }
        func cross(_ o: float2, _ a: float2, _ b: float2) -> Float { (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x) }
        var lower: [float2] = [], upper: [float2] = []
        for q in p {
            while lower.count >= 2 && cross(lower[lower.count - 2], lower[lower.count - 1], q) <= 1e-9 { lower.removeLast() }
            lower.append(q)
        }
        for q in p.reversed() {
            while upper.count >= 2 && cross(upper[upper.count - 2], upper[upper.count - 1], q) <= 1e-9 { upper.removeLast() }
            upper.append(q)
        }
        return Array(lower.dropLast() + upper.dropLast())
    }

    /// Drops the corners that matter least (the smallest triangle with their neighbours) down to `maxCorners`.
    private static func simplify(_ hull: [float2]) -> [float2] {
        var h = hull
        while h.count > maxCorners {
            var least = Float.greatestFiniteMagnitude, at = 0
            for i in h.indices {
                let a = h[(i + h.count - 1) % h.count], b = h[i], c = h[(i + 1) % h.count]
                let area = abs((b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x))
                if area < least {
                    least = area
                    at = i
                }
            }
            h.remove(at: at)
        }
        return h
    }

    /// How far the convex outline `outer` reaches beyond the convex outline `inner`: the most any corner of `outer`
    /// stands off it.
    static func standoff(_ outer: [float2], beyond inner: [float2]) -> Float {
        outer.map { distance($0, to: inner) }.max() ?? 0
    }

    /// From a point to a convex outline, nothing if it's inside.
    static func distance(_ p: float2, to poly: [float2]) -> Float {
        var inside = true
        var best = Float.greatestFiniteMagnitude
        var area: Float = 0
        for i in poly.indices {
            let a = poly[i], b = poly[(i + 1) % poly.count]
            area += a.x * b.y - b.x * a.y
        }
        for i in poly.indices {
            let a = poly[i], b = poly[(i + 1) % poly.count]
            let ab = b - a
            let side = (ab.x * (p.y - a.y) - ab.y * (p.x - a.x)) * (area < 0 ? -1 : 1)
            if side < 0 { inside = false }
            let t = simd_clamp(dot(p - a, ab) / Swift.max(dot(ab, ab), 1e-12), 0, 1)
            best = Swift.min(best, length(p - (a + ab * t)))
        }
        return inside ? 0 : best
    }

    /// Runs of slices whose pieces agree become prisms. A run carries on while every slice in it stays within
    /// `tolerance` of the outline wrapped round them all, piece for piece.
    private static func merge(_ slices: [[[float2]]], bottom: Float, step: Float, tolerance: Float) -> [Prism] {
        var prisms: [Prism] = []
        var run: (start: Int, outlines: [[float2]], members: [[[float2]]])?
        func close(_ end: Int) {
            guard let r = run else { return }
            for o in r.outlines { prisms.append(Prism(points: o, y0: bottom + Float(r.start) * step, y1: bottom + Float(end) * step)) }
            run = nil
        }
        for (k, pieces) in slices.enumerated() {
            if var r = run, r.outlines.count == pieces.count, !pieces.isEmpty {
                var grown: [[float2]] = []
                var used = Set<Int>()
                var fits = true
                for piece in pieces {
                    // The run's piece this one lies closest within, each taken once.
                    guard let i = r.outlines.indices.filter({ !used.contains($0) })
                        .min(by: { standoff(piece, beyond: r.outlines[$0]) < standoff(piece, beyond: r.outlines[$1]) }) else {
                        fits = false
                        break
                    }
                    used.insert(i)
                    let wrapped = simplify(convexHull(r.outlines[i] + piece))
                    if standoff(wrapped, beyond: piece) > tolerance || r.members[i].contains(where: { standoff(wrapped, beyond: $0) > tolerance }) {
                        fits = false
                        break
                    }
                    grown.append(wrapped)
                    r.members[i].append(piece)
                    r.outlines[i] = wrapped
                }
                if fits && grown.count == pieces.count {
                    run = r
                    continue
                }
            }
            close(k)
            if !pieces.isEmpty { run = (k, pieces, pieces.map { [$0] }) }
        }
        close(slices.count)
        return prisms
    }
}
