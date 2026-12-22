import Foundation
import QuartzCore
import Metal
import simd

/// Animation state kept per soldier.
struct SoldierAnim {
    var idleT = Float.random(in: 0...8)
    var phase = Float.random(in: 0...1)
    var speed: Float = 0
    /// Which way the legs walk, relative to facing: positive to the right, folded into the front half when backing up.
    var travel: Float = 0
    var airW: Float = 0
    /// Coming down this fast at the last moment in the air, and how long since touching down.
    var fallSpeed: Float = 0
    var landT: Float = 10
    var landDepth: Float = 0
    /// Time in the air, and whether it began with a jump rather than a step off an edge.
    var airT: Float = 0
    var jumped = false
    /// Time since last hit, for the flinch, and the health it is measured against.
    var hitT: Float = 10
    var lastHealth: Float = 100
    /// How far the off hand fell short of the gun this frame (the arm couldn't reach): for the movement checks.
    var supportMiss: Float = 0
    var scratch2: Pose?
    /// Everyone alive but the dead who walk: `PresenterBody.swift`.
    var body = BodyAnim()
    /// The pose they were in as they were killed: they fall from it.
    var fallFrom: Pose?
    var wasOnGround = true
    var lastVel = float3.zero
    var accel = float3.zero
    var deathT: Float = 0
    var deathW: Float = 0
    /// How far into the knocked-down pose (royale), eased.
    var downW: Float = 0
    /// Where and which way a soldier played from another machine is drawn on the host: see `Presenter.followRemote`.
    var drawnPos: float3?
    var drawnYaw: Float = 0
    var drawnPitch: Float = 0
    var fireKick: Float = 0
    var muzzleFlash: Float = 0
    /// The last shot whose smoke and case have been thrown (`PresenterFlash.swift`).
    var flashSeen: Float = -1
    /// The anti-mech suit's rocket pistol, in the right hand: its kick and its flash (its sidearm's are the two above).
    var rocketKick: Float = 0
    var rocketFlash: Float = 0
    /// The suit's guns as last posed, weapon space to the body's own space: the sidearm in the left hand, the rocket
    /// pistol in the right (`Presenter.holdSuitGuns`).
    var suitGunL = float4x4.identity
    var suitGunR = float4x4.identity
    /// How far the rocket pistol's drum is turned, eased toward a quarter turn a rocket fired.
    var drumTurn: Float = 0
    var pose: Pose?
    var scratch: Pose?
    var globals: [float4x4] = []
    var palette: [float4x4] = []
    /// What bullets hit, from the last pose (`Presenter.hitShapes`), and the game time it was made.
    var hitShapes: [HitCapsule] = []
    var posedAt: Float = -.infinity
    /// The middle of the head and of the chest as drawn, in the soldier's own space, for aiming at and seeing: nil
    /// when nothing is drawing them (`Soldier.headCenter`).
    var headPoint: float3?
    var chestPoint: float3?
    /// How far into each of the movement poses the body is, eased: sliding, mantling, hanging from a zipline,
    /// skydiving, swimming.
    var slideW: Float = 0
    var mantleW: Float = 0
    var zipW: Float = 0
    var skyW: Float = 0
    var swimW: Float = 0
    /// How far up at the shoulder the gun is, aimed down its sights (eased), and the share of that the pose shows
    /// (none while mantling, on a zipline, skydiving or swimming).
    var aimW: Float = 0
    var aimShown: Float = 0
    /// A made character's longer hair (`Presenter.swingHair`): its chain's points in the world, where they were a
    /// step ago, and where the point it's held by was last frame.
    var hairPos: [float3] = []
    var hairPrev: [float3] = []
    var hairHeld: float3?
    /// The knife in the off hand as last posed, in the body's own space, while a slash shows it (`PresenterKnife.swift`).
    var knife: float4x4?
    /// The anti-mech suit's katana in both hands, model to body space, while it is out; and where its lit edge was
    /// last frame, for the sweep a cut leaves (`PresenterKatana.swift`).
    var katana: float4x4?
    var katanaEdge: (float3, float3)?
    /// How far into its guard the katana is, 0 to 1 (`KatanaPose.guarding`).
    var katanaGuard: Float = 0
    /// How far the knife has come out of its sheath into the hand, 0 to 1, since it was last taken in hand.
    var knifeDraw: Float = 0

    mutating func reset() {
        body = BodyAnim()
        fallFrom = nil
        knife = nil
        katana = nil
        katanaEdge = nil
        katanaGuard = 0
        hairPos = []
        hairPrev = []
        hairHeld = nil
        aimW = 0
        aimShown = 0
        slideW = 0
        mantleW = 0
        zipW = 0
        skyW = 0
        swimW = 0
        deathT = 0
        deathW = 0
        downW = 0
        airW = 0
        fireKick = 0
        muzzleFlash = 0
        rocketKick = 0
        rocketFlash = 0
        landT = 10
        travel = 0
        accel = .zero
        wasOnGround = true
        hitT = 10
        lastHealth = 100
    }
}

/// Turns game state into a RenderFrame: soldier poses, guns, effects and the first-person view.
/// How a dead player watches the rest of the round.
enum SpectateMode: Int, CaseIterable {
    case firstPerson, thirdPerson, free

    var title: String {
        switch self {
        case .firstPerson: return "First person"
        case .thirdPerson: return "Third person"
        case .free: return "Free camera"
        }
    }

    var next: SpectateMode { SpectateMode(rawValue: (rawValue + 1) % SpectateMode.allCases.count) ?? .firstPerson }
}

/// What the overlay needs to know about the spectator camera.
struct SpectateStatus {
    var mode = SpectateMode.firstPerson
    /// Who is being watched, once the camera has finished circling the player's body.
    var subject: Soldier?
    /// Whether there is anyone else to move to.
    var canSwitch = false
    /// What the view key changes to: in a royale it goes between first and third person only.
    var next = SpectateMode.thirdPerson
    /// Still falling: looking out of their own eyes, with nothing to choose yet.
    var falling = false
}

final class Presenter {
    let game: Game
    let renderer: Renderer
    let rig: HumanRig
    /// The made character's parts and sliders, for the creator.
    var customKit: CustomKit? { rig.custom }
    var staticItems: [DrawItem]
    private var worldWeaponLight: [UInt16: float4] = [:]
    private let bombModel: Model
    var weaponModels: [Model] = []
    /// Each kind of royale loot's own model (`Tools/build_loot.py`), by `LootType`; nil for a gun, drawn as itself.
    lazy var lootLooks = LootLook.all(renderer.models)
    lazy var unitCube: Model = {
        let m = Material(albedo: renderer.textures.white, normal: renderer.textures.flatNormal, arm: renderer.textures.defaultARM)
        m.metallic = 0.3
        m.roughness = 0.6
        return BoxModel.make(renderer.device, material: m, name: "unit cube", boxes: [AABB(min: float3(-0.5, -0.5, 0), max: float3(0.5, 0.5, 1))])
    }()
    /// The royale's transport and one of its propellers, made by Tools/blender/build_dropship.py. Each is centred on
    /// its bounds: the airframe on its fuselage axis, the propeller on its hub.
    lazy var dropshipModel = renderer.models.model("dropship")
    lazy var dropshipProp = renderer.models.model("dropship_prop")
    let lightSamples = hemisphereSamples(14)
    /// The mech's parts (`Tools/build_mech.py`), or nil before they are made: then it is drawn as blocks.
    lazy var mechLook = MechLook.load(renderer.models)
    lazy var anvilLook = MechLook.load(renderer.models, kind: .anvil)
    lazy var sylvaraLook = MechLook.load(renderer.models, kind: .sylvara)
    lazy var clericLook = MechLook.load(renderer.models, kind: .cleric)
    /// Whose side a GABRIEL's bubble is seen from (blue to its own squad, red to the rest): the player's, unless a film
    /// shows it as another squad sees it.
    var bubbleSide: Int?
    lazy var phasmLook = MechLook.load(renderer.models, kind: .phasm)
    lazy var seekerLook = MechLook.load(renderer.models, kind: .seeker)
    lazy var raijinLook = MechLook.load(renderer.models, kind: .raijin)
    /// The anti-mech suit's parts (`PresenterSuit.swift`), whatever of them has been made.
    /// What the poses of the living are worked out in (`PresenterBody.swift`).
    lazy var bodyKit = BodyKit(rig)
    lazy var suitLook = SuitLook.load(renderer.models, rig: rig, weaponModels: weaponModels)
    /// The knife's model and the fist that holds it (`PresenterKnife.swift`), worked out once.
    lazy var knifeKit = makeKnifeKit()
    /// The suit's right fist closed on the rocket pistol's grip, worked out once.
    lazy var suitFist = closedHand("Right", shape: suitLook.rocketPistol.hold.shape)
    /// Whose suit's view it was last frame, whether through the drawn body's eyes (`Soldier.suitHeld`), and where the
    /// eye was from their feet: changing between that and the usual first person, the eye eases across.
    var suitEye: (id: Int, held: Bool, at: float3)?
    var suitEyeShift = float3.zero
    lazy var katanaKit = makeKatanaKit()
    /// The third-person view's pivot height, eased over steps.
    var suitPivotY: Float?

    /// The camera's field of view in first person and while spectating, in degrees from the top of the screen to the
    /// bottom, the way Battlefield measures it. The gun in hand has its own, so it stays the same size whatever this is.
    var fieldOfView: Float = Presenter.defaultFieldOfView
    static let defaultFieldOfView: Float = 64
    /// How much wider (degrees, up and down) a pilot sees from their seat than on foot.
    static let cockpitWiden: Float = 16
    /// A camera placed from outside, in place of every view the game picks itself: the trailer's (`--trailer`). Nobody
    /// is looked out of, so everyone is drawn whole; the game's own shake, hurt tint and flash are left off. Nil in play.
    var directedCamera: DirectedCamera?
    /// For films: PHASM drawn as an enemy sees it (only its shimmer, cloaked), even piloted by the player.
    var phasmSeenAsFoe = false
    /// The mech whose body isn't drawn this frame: the player's SYLVARA while they look through its scope, from its
    /// eyepiece (its laser and the rest still are).
    var hiddenMech: Int?
    /// For `--seat-views`: a mech not drawn at all, to see what its pilot would see without it.
    var skipMech: Int?
    /// The mech whose visor's glass isn't drawn this frame: the one the view is from inside of (`MechBoarding.swift`).
    var glassHidden: Int?
    /// Where the player's eyes were last on foot, and where they were as they began climbing into a mech (by its id):
    /// the start of the walk to its crane.
    var lastFootEye: float3?
    var boardFrom: (mech: Int, eye: float3?)?
    /// Whose body is drawn without its head this frame: someone in the anti-mech suit looked out of (their arms and guns
    /// are in view, drawn on their own body).
    var headless: Int?
    /// The joints of the head (and the hair and anything else under it), for drawing a body without it.
    lazy var headJoints: Set<Int> = {
        var set: Set<Int> = [rig.head]
        for j in 0..<rig.jointCount {
            var p = rig.parents[j]
            while p >= 0 { if p == rig.head { set.insert(j); break }; p = rig.parents[p] }
        }
        return set
    }()
    /// Pilots being lifted into their mechs, where their bodies stand this frame (by soldier id).
    var boardingRoots: [Int: float4x4] = [:]
    /// The mech whose eyes the view is through, when it is a RAIJIN in the void (`MechRaijin.swift`): nobody else is drawn
    /// for it, and the world is drawn as from the void. How far that look is on (eased, 0–1).
    var voidSeer: Mech?
    var voidLook: Float = 0
    /// How brightly the ring's wall glows: the trailer turns it up so it reads in daylight. 1 in the game.
    var ringGlow: Float = 1
    static let fieldOfViewRange: ClosedRange<Float> = 50...90
    /// The same, measured across a 16:9 screen.
    static func wideFieldOfView(_ vertical: Float) -> Float {
        2 * atan(tan(vertical * .pi / 360) * 16 / 9) * 180 / .pi
    }
    /// The field of view the gun and arms are drawn with.
    static let viewModelFov: Float = 52
    /// How much the field of view opens up with speed in first person: 1 as designed (up to about 6° more at a sprint
    /// slide and beyond, 3° more while sliding), 0 for none.
    var speedFovScale: Float = 1
    /// The first-person eye's height, eased over steps and stance changes; and the speed widening as it is now.
    private var smoothEyeY: Float?
    private var speedFov: Float = 0
    /// The weight of the mech being piloted in its pilot's view (`PresenterMechFeel.swift`).
    var mechFeelState = MechFeel()
    /// The sprint pose of the gun in first person, eased in and out, and how far it is put away (mantling, ziplines,
    /// skydiving, swimming).
    private var sprintPose: Float = 0
    /// How far (radians) the last laser drawn had its barrel off the shots' way, and how much it followed the barrel
    /// (`addGunLights`): for `--laser-shots`.
    var laserOff: (angle: Float, follow: Float) = (0, 0)
    private var stowPose: Float = 0
    private var slidePose: Float = 0
    /// How far the first-person sights are up at the eye, 0 at the hip: the view's own, eased like the soldier's.
    private(set) var adsPose: Float = 0

    // View model state
    private var vmPose: Pose
    private var vmGlobals: [float4x4]
    private var vmPalette: [float4x4]
    private var vmSoldier: Soldier?
    private var bobPhase: Float = 0
    private var bobAmount: Float = 0
    private var breathT: Float = 0
    private var lastYaw: Float = 0
    private var lastPitch: Float = 0
    private var lastFireKick: Float = 0
    private var landDip: Float = 0
    private var wasOnGround = true
    /// The gun lags behind the view when it turns and springs back: yaw, pitch and roll.
    private var sway = Spring3()
    /// Firing pushes the gun back and its muzzle up; these spring back to rest.
    private var kickMove = Spring3()
    private var kickTurn = Spring3()
    private var strafeRoll: Float = 0
    private var scopeFov: Float = 0
    /// How far the view is brought in now against the player's own field of view: 1 at the hip, about 0.85 down iron
    /// sights, 1/6 through a 6x scope. Aimed, a turn is slowed by just this much, so the picture moves as at the hip.
    var viewZoom: Float {
        guard scopeFov > 0 else { return 1 }
        return Swift.min(1, tan(scopeFov * .pi / 360) / tan(fieldOfView * .pi / 360))
    }
    /// The last first-person frame's gun (weapon space to world), arms (rig space to world) and joints, for checks.
    private(set) var viewModelHands: (gun: float4x4, rig: float4x4, joints: [float4x4])?

    // Spectating
    var spectateMode = SpectateMode.firstPerson {
        didSet { if spectateMode != oldValue { freeCameraPlaced = false } }
    }
    private(set) var spectateStatus = SpectateStatus()
    private(set) var spectated: Soldier?
    /// How long the dead look out of their own eyes as they fall, before anything else can be watched.
    static let deathOrbitTime: Float = Game.deathWatch
    /// Watching a pilot over the shoulder: how much further back than their own view of their mech.
    static let watchedMechPullBack: Float = 1.5
    private var deathCamT: Float = 0
    private var freeCameraPlaced = false
    private var freeEye = float3.zero
    private var freeYaw: Float = 0
    private var freePitch: Float = 0
    // Where the camera was last frame, so that the free camera can take off from there.
    private(set) var shownEye = float3.zero
    private var shownYaw: Float = 0
    private var shownPitch: Float = 0
    var menuOrbit: Float = 0
    var showMenuCamera = false
    /// The hip recoil as the view shows it, catching up with the soldier's own, and whose.
    private var shownRecoil = float2.zero
    private weak var recoilViewer: Soldier?
    /// When set, the camera follows this soldier in first person even if the game is on autopilot.
    var viewedFirstPerson = true
    /// The player's choice of view while piloting a mech, and in the anti-mech suit (`ControlSettings`).
    var mechThirdPerson = false
    var suitThirdPerson = false
    /// How far off what the suit's third-person view is turned onto, eased.
    var suitAimDistance: Float = 30
    /// The gun and arms in first person; off for pictures that look at someone else (`--suit-shots`).
    var showViewModel = true

    // Character select: everyone stands in a row in the world with their weapons, instead of the match's soldiers.
    var showLineUp = false
    /// After a battle royale: one squad standing in a row for the camera (`showSquad`), in place of the match.
    private(set) var squadShowcase: [Soldier]?
    private var showcaseCharacters: [String] = []
    static let showcaseIDBase = 200_000
    private static let showcaseX: [Float] = [-1.15, 0, 1.15]
    /// Where each on show stands across the stage: the three places (`showSoldiers`), or a squad about the middle
    /// however many it is (`showSquad`): one alone dead centre, a pair either side of it.
    private var showcaseAcross = Presenter.showcaseX
    private static func across(_ n: Int) -> [Float] { n == 1 ? [0] : n == 2 ? [-0.6, 0.6] : showcaseX }
    private func showcasePlace(_ i: Int) -> Float { showcaseAcross[Swift.min(Swift.max(i, 0), showcaseAcross.count - 1)] }
    private static let showcaseDistance: Float = 4.3
    private static let showcaseTanHalfFov: Float = tan(23 * .pi / 180)
    private var showcaseTime: Float = 0
    /// Where the squad stands: open, level ground near the map's line-up spot, found when the show starts.
    private var showcaseOrigin = float3.zero

    /// Open, level ground for a squad of three and the camera in front of them: nothing standing in a box six metres
    /// wide from behind the row to past the camera, and open sky over it. Searched outward from `near`.
    private func openStage(near: float3) -> float3 {
        let w = game.world
        for k in 0..<400 {
            let a = Float(k) * 2.39996, d = Float(k) * 3
            let x = near.x + cos(a) * d, z = near.z + sin(a) * d
            let y = w.groundHeight(at: float3(x, 400, z))
            guard w.waterLevel(x, z) == nil else { continue }
            let terrain = w.terrain?.height(x, z) ?? y
            guard abs(y - terrain) < 0.4 else { continue }
            var level = true
            for o in [float2(-3, -1), float2(3, -1), float2(-3, 5), float2(3, 5), float2(0, 2.5)] {
                if abs(w.groundHeight(at: float3(x + o.x, y + 2, z + o.y)) - y) > 0.5 { level = false; break }
            }
            guard level else { continue }
            let p = float3(x, y, z)
            guard !w.overlaps(AABB(min: p + float3(-3.2, 0.3, -1.2), max: p + float3(3.2, 3, 5.5))) else { continue }
            return p
        }
        return near
    }
    /// The line-up's camera and staging, for either the character row or a squad on show.
    private var staged: Bool { showLineUp || squadShowcase != nil || creatorLook != nil }

    // MARK: the creator

    /// The character being made, by the id the rig knows it by; nil when the creator is closed. It stands alone on the
    /// line-up's spot and the camera comes in close.
    var creatorLook: String? {
        didSet {
            guard let id = creatorLook, let team = CharacterLook.team(of: id) else { return }
            if creatorSoldier?.team != team { creatorSoldier = makeCreatorSoldier(team) }
        }
    }
    /// How far they are turned from facing the camera, which dragging changes.
    var creatorTurn: Float = 0
    /// 0 the whole of them, 1 the face close up.
    var creatorZoom: Float = 0
    /// The soldier in the middle of the picture, with no controls beside them (`--showcase`).
    var creatorCentered = false
    /// The soldier on the move, the camera following: how far from their place and how fast (`--hair-run`).
    var creatorStroll: (offset: float3, vel: float3)?
    private var creatorZoomShown: Float = 0
    private(set) var creatorSoldier: Soldier?
    static let creatorID = 300_000

    /// Straight to where the creator's camera and soldier are going, for pictures taken offscreen.
    func snapCreator() {
        creatorZoomShown = creatorZoom
        creatorSoldier?.yaw = .pi + creatorTurn
    }

    private func makeCreatorSoldier(_ team: Team) -> Soldier {
        let s = Soldier(id: Presenter.creatorID, name: "You", team: team, isPlayer: false)
        s.give(WeaponDef.teamRifle(team))
        s.slot = 0
        s.drawT = 0
        s.pos = lineUpOrigin
        s.yaw = .pi
        return s
    }

    /// A stand-in on a highlight card for a made character, by the soldier id it was given.
    private var lookSoldiers: [Int: String] = [:]
    static let lookCardIDBase = 310_000

    /// A squad on show at a royale's end (nil to stop): its people, or in Mech Killstreak the mechs they were last in.
    func showEnd(of squad: Int?) {
        guard let squad else { return showSquad(nil) }
        if let mechs = RoyaleShowcase.mechs(game, squad: squad), !mechs.isEmpty { showMechs(mechs) } else { showSquad(RoyaleShowcase.members(game, squad: squad)) }
    }

    /// A squad's mechs on show instead of its people, after Mech Killstreak (`showMechs`), and where the camera stands.
    private(set) var mechShow: [Mech]?
    private var mechShowDistance: Float {
        let tallest = mechShow?.map(\.spec.height).max() ?? 15
        // The tallest between the title over them and the names under, and the row across with its arms.
        let high = (tallest + 1) / 0.6 / (2 * Presenter.showcaseTanHalfFov)
        let wide = (Presenter.mechShowSpacing * Float((mechShow?.count ?? 1) - 1) * 0.5 + 8) / (Presenter.showcaseTanHalfFov * lineUpAspect)
        return Swift.max(high, wide)
    }
    private static let mechShowSpacing: Float = 14
    private func mechShowX(_ i: Int) -> Float { (Float(i) - Float((mechShow?.count ?? 1) - 1) * 0.5) * Presenter.mechShowSpacing }

    /// Puts a squad's mechs on show in a row, each as its pilot last had it.
    func showMechs(_ list: [KillstreakState.LastMech]) {
        showcaseTime = 0
        mechShow = list.prefix(3).enumerated().map { i, l in
            let m = Mech(id: -10 - i, owner: -1, squad: -1, at: .zero, yaw: .pi, kind: l.kind)
            m.dropT = 0
            m.features = l.loadout.features
            m.marks = l.loadout.marks
            m.tide = l.tide
            return m
        }
        showcaseOrigin = openMechStage(near: lineUpOrigin, depth: mechShowDistance)
        for (i, m) in (mechShow ?? []).enumerated() {
            m.pos = showcaseOrigin + float3(mechShowX(i), 0, 0)
            m.pos.y = game.world.groundHeight(at: m.pos + float3(0, 3, 0))
        }
        squadShowcase = []
    }

    /// Open ground for a row of mechs and a camera `depth` in front of them, searched outward from `near`.
    private func openMechStage(near: float3, depth: Float) -> float3 {
        let w = game.world
        for k in 0..<700 {
            let a = Float(k) * 2.39996, d = sqrt(Float(k)) * 40
            let x = near.x + cos(a) * d, z = near.z + sin(a) * d
            let y = w.groundHeight(at: float3(x, 400, z))
            guard w.waterLevel(x, z) == nil, abs(y - (w.terrain?.height(x, z) ?? y)) < 0.4 else { continue }
            let p = float3(x, y, z)
            var level = true
            for o in [float2(-14, 0), float2(14, 0), float2(-14, 5), float2(14, 5), float2(0, 12), float2(0, depth)] {
                let g = w.groundHeight(at: float3(x + o.x, y + 4, z + o.y))
                if abs(g - y) > 1.2 || w.waterLevel(x + o.x, z + o.y) != nil { level = false; break }
            }
            guard level else { continue }
            let clear = [AABB(min: p + float3(-21, 1.6, -7), max: p + float3(21, 22, 7)),
                         AABB(min: p + float3(-16, 1.6, 7), max: p + float3(16, 16, depth * 0.5)),
                         AABB(min: p + float3(-9, 1.6, depth * 0.5), max: p + float3(9, 9, depth + 2))]
            if clear.contains(where: { w.overlaps($0) }) { continue }
            return p
        }
        return openStage(near: near)
    }

    /// Puts a squad on show (nil to stop): copies of them, in their characters, holding their main gun.
    func showSquad(_ members: [Soldier]?) {
        mechShow = nil
        guard let members, !members.isEmpty else {
            squadShowcase = nil
            return
        }
        showcaseTime = 0
        showcaseOrigin = openStage(near: lineUpOrigin)
        showcaseCharacters = members.map { characterID(of: $0) }
        showcaseAcross = Presenter.across(Swift.min(members.count, 3))
        squadShowcase = members.prefix(3).enumerated().map { i, m in
            let s = Soldier(id: Presenter.showcaseIDBase + i, name: m.name, team: m.team, isPlayer: false)
            s.give(m.primary ?? (m.hasSidearm ? m.sidearm : .rifle))
            s.slot = WeaponDef.def(s.primary ?? .rifle).isHandgun ? 1 : 0
            s.drawT = 0
            s.bandanas = m.bandanas
            s.pos = showcaseOrigin + float3(showcasePlace(i), 0, showcasePlace(i) == 0 ? 0.35 : 0)
            s.yaw = .pi
            return s
        }
    }

    /// The player's soldiers on show, three places across: each place's character id and the bandanas its soldier has
    /// given, or nil for a place left empty. The stage stays where it was found while the show goes on.
    func showSoldiers(_ places: [(character: String, bandanas: UInt8)?]) {
        mechShow = nil
        if squadShowcase == nil {
            showcaseTime = 0
            showcaseOrigin = openStage(near: lineUpOrigin)
        }
        showcaseAcross = Presenter.showcaseX
        showcaseCharacters = places.prefix(3).map { $0?.character ?? CharacterRoster.fallback.id }
        squadShowcase = places.prefix(3).enumerated().compactMap { i, place in
            guard let place else { return nil }
            let team = CharacterRoster.character(id: place.character)?.team ?? .attackers
            let s = Soldier(id: Presenter.showcaseIDBase + i, name: "", team: team, isPlayer: false)
            s.give(WeaponDef.teamRifle(team))
            s.slot = 0
            s.drawT = 0
            s.bandanas = place.bandanas
            s.pos = showcaseOrigin + float3(Presenter.showcaseX[i], 0, i == 1 ? 0.35 : 0)
            s.yaw = .pi - Presenter.showcaseX[i] * 0.22
            return s
        }
    }

    /// Where a soldier on show stands on screen, as a fraction of the window's width.
    func showcaseScreenX(_ i: Int) -> Float {
        if mechShow != nil { return 0.5 + mechShowX(i) / (mechShowDistance * Presenter.showcaseTanHalfFov * lineUpAspect) * 0.5 }
        return 0.5 + showcasePlace(i) / (Presenter.showcaseDistance * Presenter.showcaseTanHalfFov * lineUpAspect) * 0.5
    }

    private func updateShowcase(dt: Float) {
        showcaseTime += dt
        // Mechs: on their feet, each hull turning slowly to look about, the ones at the ends toward the middle.
        for (i, m) in (mechShow ?? []).enumerated() {
            m.yaw = .pi - mechShowX(i) * 0.012 + sin(showcaseTime * 0.6 + Float(i) * 2.1) * 0.14
            m.legYaw = .pi - mechShowX(i) * 0.012
        }
        guard let squad = squadShowcase else { return }
        for s in squad {
            // Its place, which an empty place before it doesn't move.
            let i = Swift.min(Swift.max(s.id - Presenter.showcaseIDBase, 0), 2)
            s.pos.x = showcaseOrigin.x + showcasePlace(i)
            s.pos.y = showcaseOrigin.y
            // Each turned a little toward the middle, the middle one swaying slowly.
            let turned = showcasePlace(i) == 0 ? sin(showcaseTime * 0.7) * 0.25 : -showcasePlace(i) * 0.22
            s.yaw = damp(s.yaw, .pi + turned, 4, dt)
        }
    }
    var lineUpSelected = 0
    var lineUpHovered: Int?
    /// The capture mode poses them itself.
    var lineUpPosesManual = false
    /// And can ask for the version of an outfit drawn from this far away, to look at it up close.
    var lineUpDetail: Float?
    /// Window width over height, so the whole row always fits.
    var lineUpAspect: Float = 16.0 / 9.0
    /// Above any match soldier's number (a royale has up to 301), so a line-up soldier is never taken for one.
    static let lineUpIDBase = 100_000
    /// Anti-mech suits standing empty, each drawn as a soldier in the suit would be (`PresenterSuit.swift`), by the
    /// suit's number; and where their numbers start, clear of everyone else's.
    var suitStands: [Int: Soldier] = [:]
    static let emptySuitIDBase = 400_000
    /// Where each stands along the row, in the roster's order: the attackers, a gap, the defenders.
    private static let lineUpX: [Float] = [-4.25, -3.2, -2.15, -1.1, 1.1, 2.15, 3.2, 4.25]
    private var lineUpOrigin: float3 { game.map.lineUpOrigin }
    private static let lineUpDistance: Float = 6.4
    private var lineUpTime: Float = 0
    private(set) lazy var lineUpSoldiers: [Soldier] = CharacterRoster.all.enumerated().map { i, c in
        let s = Soldier(id: Presenter.lineUpIDBase + i, name: c.name, team: c.team, isPlayer: false)
        s.give(.rifle)
        s.slot = 0
        // Nothing plays a line-up soldier's draw out, so they'd hold the gun low for good.
        s.drawT = 0
        s.pos = self.lineUpOrigin + float3(Presenter.lineUpX[i], 0, 0)
        s.yaw = .pi
        return s
    }

    /// Where a line-up character stands on screen, as a fraction of the window's width.
    func lineUpScreenX(_ i: Int) -> Float {
        0.5 + Presenter.lineUpX[i] / (Presenter.lineUpDistance * lineUpTanHalfFov * lineUpAspect) * 0.5
    }

    /// Spacing between neighbours on screen, as a fraction of the window's width.
    var lineUpColumnWidth: Float {
        lineUpScreenX(1) - lineUpScreenX(0)
    }

    /// Wide enough for the whole row with room to spare at each end, however many are in it: the two on the ends
    /// have their cards under them, and each steps forward when chosen.
    private var lineUpTanHalfFov: Float {
        let halfRow = (Presenter.lineUpX.map(abs).max() ?? 4) + 0.8
        return Swift.max(0.375, halfRow / (Presenter.lineUpDistance * lineUpAspect))
    }

    init(game: Game, renderer: Renderer, staticItems: [DrawItem]) {
        self.game = game
        self.renderer = renderer
        rig = renderer.rig
        self.staticItems = staticItems
        bombModel = renderer.models.model("ammo_box")
        for k in WeaponKind.allCases {
            weaponModels.append(renderer.models.model(WeaponDef.def(k).model))
        }
        // The knife too, so the first slash doesn't wait on it (`PresenterKnife.swift`).
        _ = renderer.models.model(Knife.model)
        vmPose = rig.restPose
        vmGlobals = [float4x4](repeating: .identity, count: rig.jointCount)
        vmPalette = vmGlobals
        rig.sample(rig.clip("Idle"), time: 0, into: &vmPose)
    }

    // MARK: soldier pose

    /// The clips soldiers move with: Quaternius's Universal Animation Library (CC0) where it was built in, else the
    /// original five. Speeds are metres a second; the stretches draw a clip's stride out so a quick walk or crouch
    /// doesn't patter, the feet still planted, or in, for the run. The library's jog bounds along at 2.6 m a step,
    /// which at full speed is only 2.2 steps a second; a soldier moving with a rifle takes quick, low steps instead, so
    /// the run's stride is cut to about 1.6 m a step (3.5 a second), its feet lifted less and its hips bob a quarter as
    /// much. The jog also swings the chest through some 75° of twist and 35° of pitch every cycle, as a runner does with
    /// the arms free; holding a rifle the chest stays square to it, so the run keeps only `runSwing` of that and the
    /// walk `walkSwing` of its own (see `steadied`).
    private struct Locomotion {
        let idle, walk, run, death: Clip
        let crouchIdle, crouchWalk, jumpStart, jumpLoop, jumpLand, hit: Clip?
        let walkTop, runStart, walkStretch, runStretch, crouchStretch, deathSpeed: Float
        /// How much of the run clip's foot lift and hip bob are kept.
        let runLift, runBob: Float
    }

    private lazy var locomotion: Locomotion = {
        let a = rig
        if let walk = a.clipIfPresent("UAL_Walk"), let jog = a.clipIfPresent("UAL_Jog"), let idle = a.clipIfPresent("UAL_Idle"),
           let death = a.clipIfPresent("UAL_Death") {
            return Locomotion(idle: idle, walk: a.steadied(walk, keep: Presenter.walkSwing), run: a.steadied(jog, keep: Presenter.runSwing), death: death,
                              crouchIdle: a.clipIfPresent("UAL_CrouchIdle"), crouchWalk: a.clipIfPresent("UAL_CrouchWalk"),
                              jumpStart: a.clipIfPresent("UAL_JumpStart"), jumpLoop: a.clipIfPresent("UAL_JumpLoop"),
                              jumpLand: a.clipIfPresent("UAL_JumpLand"), hit: a.clipIfPresent("UAL_HitChest"),
                              walkTop: 1.6, runStart: 3.8, walkStretch: 1.35, runStretch: 0.62, crouchStretch: 1.5, deathSpeed: 1,
                              runLift: 0.6, runBob: 0.25)
        }
        return Locomotion(idle: a.clip("Idle"), walk: a.clip("Walk"), run: a.clip("Run"), death: a.clip("Death"),
                          crouchIdle: nil, crouchWalk: nil, jumpStart: nil, jumpLoop: nil, jumpLand: nil, hit: nil,
                          walkTop: 2.6, runStart: 4.4, walkStretch: 1, runStretch: 1, crouchStretch: 1, deathSpeed: 1.5,
                          runLift: 1, runBob: 1)
    }()

    /// How much of the jog's swing of the chest, head and collarbones the run keeps, and of the walk's the walk.
    static let runSwing: Float = 0.15, walkSwing: Float = 0.4

    /// The run clip's hips, averaged over its cycle: its bob is measured from here.
    private lazy var runHipsHeight: Float = {
        var pose = rig.restPose
        let clip = locomotion.run
        let samples = (0..<16).map { k -> Float in
            rig.sample(clip, time: Float(k) / 16 * clip.duration, into: &pose)
            return pose.t[rig.hips].y
        }
        return samples.reduce(0, +) / Float(samples.count)
    }()

    /// How high a foot joint sits off the ground with the foot flat, as bound.
    private lazy var ankleHeight: Float = (rig.bindGlobal[rig.lFoot].translation.y + rig.bindGlobal[rig.rFoot].translation.y) * 0.5

    /// How far a leg reaches from the hip to the ankle with the knee still bent 15° off straight.
    private lazy var legReach: Float = {
        let thigh = length(rig.bindGlobal[rig.lLeg].translation - rig.bindGlobal[rig.lUp].translation)
        let shin = length(rig.bindGlobal[rig.lFoot].translation - rig.bindGlobal[rig.lLeg].translation)
        return (thigh * thigh + shin * shin + 2 * thigh * shin * cos(15 * Float.pi / 180)).squareRoot()
    }()

    /// The joints a hit flinch moves: the trunk, neck and head. The arms stay on the gun.
    private lazy var flinchJoints: [Int] = [rig.spine, rig.spine1, rig.spine2, rig.neck, rig.head]

    func updatePose(_ s: Soldier, dt: Float) {
        if s.anim.pose == nil {
            s.anim.pose = rig.restPose
            s.anim.scratch = rig.restPose
            s.anim.scratch2 = rig.restPose
            s.anim.globals = [float4x4](repeating: .identity, count: rig.jointCount)
            s.anim.palette = s.anim.globals
        }
        var pose = s.anim.pose!
        var scratch = s.anim.scratch!
        var scratch2 = s.anim.scratch2 ?? rig.restPose
        let a = rig
        let clips = locomotion

        let horizontal = float3(s.vel.x, 0, s.vel.z)
        let speedNow = length(horizontal)
        s.anim.speed = damp(s.anim.speed, speedNow, 12, dt)
        s.anim.idleT += dt
        s.anim.fireKick = Swift.max(0, s.anim.fireKick - dt * 9)
        s.anim.muzzleFlash = Swift.max(0, s.anim.muzzleFlash - dt)
        s.anim.rocketKick = Swift.max(0, s.anim.rocketKick - dt * 6)
        s.anim.rocketFlash = Swift.max(0, s.anim.rocketFlash - dt)

        // Alive and one of the living: worked out from the ground up (`PresenterBody.swift`).
        if s.alive && s.zombie == nil && s.zombieLook == nil {
            s.anim.fallFrom = nil
            if s.health < s.anim.lastHealth - 0.5 { s.anim.hitT = 0 }
            s.anim.lastHealth = s.health
            s.anim.hitT += dt
            poseBody(s, dt: dt)
            return
        }

        // Direction of travel relative to facing. Moving backward plays the cycle in reverse, so the legs only ever walk
        // somewhere in the front half.
        let fwd = float3(-sin(s.yaw), 0, -cos(s.yaw))
        let rgt = float3(cos(s.yaw), 0, -sin(s.yaw))
        var travel: Float = 0
        var direction: Float = 1
        if speedNow > 0.4 {
            let f = dot(horizontal, fwd), r = dot(horizontal, rgt)
            var ang = atan2(r, f)
            if abs(ang) > .pi * 0.55 {
                direction = -1
                ang = wrapAngle(ang + .pi)
            }
            travel = ang
        }
        s.anim.travel = damp(s.anim.travel, travel, 10, dt)
        // The pelvis turns part of the way toward it and the feet's paths the rest, so strafing doesn't wring the body
        // round, and the feet still go where the body goes.
        let hipYaw = simd_clamp(s.anim.travel * 0.55, -0.7, 0.7)
        let residual = s.anim.travel - hipYaw

        let walkClip = clips.walk, runClip = clips.run
        let runW = saturate((s.anim.speed - clips.walkTop) / (clips.runStart - clips.walkTop))
        let walkW = saturate(s.anim.speed / 0.8)
        let crouchW = clips.crouchWalk != nil && clips.crouchIdle != nil ? saturate(s.crouch) : 0
        // Stride-matched: at any speed the planted foot moves back exactly as fast as the body moves on. Standing and
        // crouched cycles share the phase, so moving between them keeps the feet in step.
        // Blending the two clips blends how far their feet travel, so the stride is the blend of theirs, stretched.
        // The anti-mech suit runs twice as fast: in longer, bounding strides, not only quicker ones.
        let standStretch = lerp(clips.walkStretch, clips.runStretch, runW) * (s.kit.suit ? lerp(1, 1.3, runW) : 1)
        let standStride = lerp(a.stride(walkClip), a.stride(runClip), runW) * standStretch
        let crouchStride = clips.crouchWalk.map { a.stride($0) * clips.crouchStretch } ?? standStride
        let stretch = lerp(standStretch, clips.crouchStretch, crouchW)
        // In the air the feet don't walk: the cycle holds where it was (what is left of it under the jump's pose would
        // otherwise run at the speed of the flight, a crouched one's short steps fast enough to shake the legs). Never
        // more than five strides a second, however fast the anti-mech suit goes.
        let cycles = Swift.min(s.anim.speed / lerp(standStride, crouchStride, crouchW), 5)
        s.anim.phase += cycles * dt * direction * (1 - s.anim.airW)
        s.anim.phase -= floor(s.anim.phase)

        a.sample(clips.idle, time: s.anim.idleT, into: &pose)
        let standingHips = pose.t[a.hips].y
        if walkW > 0.001 {
            a.sample(walkClip, time: s.anim.phase * walkClip.duration, into: &scratch)
            pose.blend(with: scratch, weight: walkW)
        }
        // The run's hips bob less than the clip's; the feet hang from the hips, so how far that moved them is kept, to
        // put them back where the clip has them against the ground (the knees take up the difference).
        var bobShift: Float = 0
        if runW > 0.001 {
            a.sample(runClip, time: s.anim.phase * runClip.duration, into: &scratch)
            let clipHips = scratch.t[a.hips].y
            scratch.t[a.hips].y = runHipsHeight + (clipHips - runHipsHeight) * clips.runBob
            bobShift = (scratch.t[a.hips].y - clipHips) * runW
            pose.blend(with: scratch, weight: runW)
        }
        // How much of the crouch the clips already give, so the hips aren't lowered twice.
        var crouchedBy: Float = 0
        if crouchW > 0.001, let crouchIdle = clips.crouchIdle, let crouchWalk = clips.crouchWalk {
            a.sample(crouchIdle, time: s.anim.idleT, into: &scratch2)
            if walkW > 0.001 {
                a.sample(crouchWalk, time: s.anim.phase * crouchWalk.duration, into: &scratch)
                scratch2.blend(with: scratch, weight: walkW)
            }
            crouchedBy = crouchW * Swift.max(0, standingHips - scratch2.t[a.hips].y)
            pose.blend(with: scratch2, weight: crouchW)
            bobShift *= 1 - crouchW
        }

        // In the air: the moment after a jump leaves the ground, then the airborne loop (or, with only the old clips,
        // legs tucking while rising and reaching for the ground while falling). The clips' own height is taken out:
        // how high the body is in the air is the game's business.
        if !s.onGround && s.anim.wasOnGround {
            s.anim.airT = 0
            s.anim.jumped = s.vel.y > 2.5
        }
        if !s.onGround { s.anim.airT += dt }
        s.anim.airW = damp(s.anim.airW, s.onGround ? 0 : 1, 14, dt)
        if s.anim.airW > 0.01 {
            if let loop = clips.jumpLoop {
                a.sample(loop, time: s.anim.airT, into: &scratch)
                if s.anim.jumped, let start = clips.jumpStart {
                    let k = saturate(s.anim.airT / 0.32)
                    a.sample(start, time: (4 + k * 12) / start.fps, into: &scratch2)
                    scratch.blend(with: scratch2, weight: 1 - smoothstep(0.65, 1, k))
                }
            } else {
                let fall = saturate((Body.jumpSpeed - s.vel.y) / (2 * Body.jumpSpeed))
                a.sample(a.clip("Jump"), time: (6 + fall * 12) / 30, into: &scratch)
            }
            scratch.t[a.hips].y = standingHips
            pose.blend(with: scratch, weight: s.anim.airW * 0.9)
            bobShift *= 1 - s.anim.airW * 0.9
        }
        // Landing: the knees take it, more after a longer fall.
        if !s.onGround { s.anim.fallSpeed = Swift.max(0, -s.vel.y) }
        if s.onGround && !s.anim.wasOnGround && s.anim.fallSpeed > 1.5 {
            s.anim.landT = 0
            s.anim.landDepth = clips.jumpLand != nil ? Swift.min(0.7, 0.15 + (s.anim.fallSpeed - 1.5) * 0.06)
                                                     : Swift.min(0.17, 0.05 + (s.anim.fallSpeed - 1.5) * 0.025)
        }
        s.anim.wasOnGround = s.onGround
        s.anim.landT += dt
        var landing: Float = 0
        if let land = clips.jumpLand {
            if s.anim.landT < 0.6 {
                let w = s.anim.landDepth * (1 - smoothstep(0.3, 0.6, s.anim.landT))
                a.sample(land, time: s.anim.landT * 1.4, into: &scratch)
                pose.blend(with: scratch, weight: w)
                landing = w * 0.12
            }
        } else if s.anim.landT < 0.42 {
            landing = (s.anim.landT < 0.07 ? s.anim.landT / 0.07 : 1 - smoothstep(0.07, 0.42, s.anim.landT)) * s.anim.landDepth
        }

        // Shot: a flinch through the trunk and head.
        if s.alive && s.health < s.anim.lastHealth - 0.5 { s.anim.hitT = 0 }
        s.anim.lastHealth = s.health
        s.anim.hitT += dt
        if let hit = clips.hit, s.alive, s.anim.hitT < hit.duration {
            a.sample(hit, time: s.anim.hitT, into: &scratch)
            let w = 0.85 * (1 - smoothstep(0.55, 1, s.anim.hitT / hit.duration))
            for j in flinchJoints { pose.q[j] = simd_slerp(pose.q[j], scratch.q[j], w) }
        }
        s.anim.scratch2 = scratch2

        // Knocked down (royale): on both knees, slumped forward, a hand on the ground and an arm across the stomach;
        // no gun. Crawling, the knees and the hand shuffle forward in turn (`downedPose`).
        s.anim.downW = damp(s.anim.downW, s.alive && s.kit.downed ? 1 : 0, 7, dt)
        if s.alive && s.anim.downW > 0.01 {
            var down = scratch
            downedPose(s, into: &down)
            pose.blend(with: down, weight: s.anim.downW)
            if s.anim.downW > 0.97 {
                a.globals(from: pose, into: &s.anim.globals)
                a.palette(from: s.anim.globals, into: &s.anim.palette)
                s.anim.pose = pose
                s.anim.scratch = scratch
                let shapes = zombieScaled(hitShapes(s.anim.globals), s)
                s.anim.hitShapes = shapes
                s.anim.headPoint = shapes[0].a
                s.anim.chestPoint = shapes[1].a + (shapes[1].b - shapes[1].a) * 0.75
                s.anim.posedAt = game.time
                return
            }
        }

        if !s.alive {
            s.anim.deathT += dt
            // One of the living falls from however they were standing when they were hit.
            let living = s.zombie == nil && s.zombieLook == nil
            if living && s.anim.fallFrom == nil { s.anim.fallFrom = s.anim.pose }
            if living, let from = s.anim.fallFrom { pose = from }
            s.anim.deathW = Swift.min(1, s.anim.deathW + dt * (living ? 5 : 9))
            a.sample(clips.death, time: s.anim.deathT * clips.deathSpeed, into: &scratch)
            pose.blend(with: scratch, weight: s.anim.deathW)
            a.globals(from: pose, into: &s.anim.globals)
            a.palette(from: s.anim.globals, into: &s.anim.palette)
            s.anim.pose = pose
            s.anim.scratch = scratch
            return
        }

        // The movement poses (Movement.swift): how far into each the body is.
        let state = s.moveState
        s.anim.slideW = damp(s.anim.slideW, state == .slide ? 1 : 0, 12, dt)
        s.anim.mantleW = damp(s.anim.mantleW, state == .mantle ? 1 : 0, 16, dt)
        s.anim.zipW = damp(s.anim.zipW, state == .zipline ? 1 : 0, 14, dt)
        s.anim.skyW = damp(s.anim.skyW, state == .skydive && !s.motion.launching ? 1 : 0, 3, dt)
        s.anim.swimW = damp(s.anim.swimW, state == .swim ? 1 : 0, 6, dt)
        let slideW = s.anim.slideW, mantleW = s.anim.mantleW, zipW = s.anim.zipW, skyW = s.anim.skyW, swimW = s.anim.swimW
        // Aimed down the sights: the gun comes up into the shoulder and the head down onto it, so others can see it.
        let aiming = s.scoped && s.reloadT <= 0 && s.drawT <= 0 && s.grenadeInHand == 0 && s.throwT <= 0
        s.anim.aimW = damp(s.anim.aimW, aiming ? 1 : 0, 14, dt)
        s.anim.aimShown = s.anim.aimW * (1 - Swift.max(mantleW, zipW, skyW, swimW))
        let mantleU = s.motion.mantleTime > 0 ? saturate(s.motion.mantleT / s.motion.mantleTime) : 1

        // Rotate the pelvis into the travel direction and counter-rotate the spine so the chest stays on target.
        let up = float3(0, 1, 0)
        if abs(hipYaw) > 0.001 {
            let delta = simd_quatf(angle: -hipYaw, axis: up)
            pose.q[a.hips] = simd_normalize(delta * pose.q[a.hips])
            let hipRot = simd_quatf(float4x4(q: pose.q[a.hips], t: .zero))
            let counter = simd_quatf(angle: hipYaw, axis: up)
            pose.q[a.spine] = simd_normalize(hipRot.inverse * counter * hipRot * pose.q[a.spine])
        }
        a.globals(from: pose, into: &s.anim.globals)

        // Where each foot should be: as the clip has it, its stride turned the rest of the way to the travel direction,
        // and down or up onto whatever is under it.
        let walkDir = simd_quatf(angle: -hipYaw, axis: up).act(float3(1, 0, 0))
        let turnRest = simd_quatf(angle: -residual, axis: up)
        let hipsAt = s.anim.globals[a.hips].translation
        let lift = lerp(1, clips.runLift, runW * (1 - crouchW))
        func target(_ foot: Int) -> float3 {
            var p = s.anim.globals[foot].translation
            p.y = ankleHeight + (p.y - bobShift - ankleHeight) * lift
            let stride = dot(p - hipsAt, walkDir)
            return p - walkDir * stride + turnRest.act(walkDir * (stride * stretch))
        }
        var footL = target(a.lFoot), footR = target(a.rFoot)
        // Sliding: the left leg out straight ahead, the right folded under with its knee up, sitting low.
        let walkRight = simd_quatf(angle: -hipYaw, axis: up).act(float3(0, 0, 1))
        if slideW > 0.01 {
            let base = float3(hipsAt.x, ankleHeight + 0.05, hipsAt.z)
            footL = simd_mix(footL, base + walkDir * 0.88 - walkRight * 0.08, float3(repeating: slideW))
            footR = simd_mix(footR, base + walkDir * 0.32 + walkRight * 0.24, float3(repeating: slideW))
        }
        // Mantling: a knee up against the wall, then a foot onto the top while the other trails.
        if mantleW > 0.01 {
            let over = smoothstep(0.5, 0.9, mantleU)
            let climbR = float3(0.16, 0.55, 0.13), climbL = float3(0.02, 0.12, -0.12)
            let overR = float3(0.35, ankleHeight, 0.12), overL = float3(-0.15, 0.3, -0.12)
            footR = simd_mix(footR, simd_mix(climbR, overR, float3(repeating: over)), float3(repeating: mantleW))
            footL = simd_mix(footL, simd_mix(climbL, overL, float3(repeating: over)), float3(repeating: mantleW))
        }
        // Hanging from a zipline: feet together a little ahead, knees a little bent.
        if zipW > 0.01 {
            footL = simd_mix(footL, float3(0.12, 0.12, -0.1), float3(repeating: zipW))
            footR = simd_mix(footR, float3(0.18, 0.18, 0.1), float3(repeating: zipW))
        }
        var groundDrop: Float = 0
        if s.onGround && s.alive && !posingForPicture && length_squared(s.pos - shownEye) < 30 * 30 {
            let root = rootMatrix(s)
            func ground(_ p: float3) -> Float {
                let w = root.transformPoint(p)
                return simd_clamp(game.world.groundHeight(at: float3(w.x, s.pos.y + 0.45, w.z)) - s.pos.y, -0.35, 0.35)
            }
            let gL = ground(footL), gR = ground(footR)
            footL.y += gL
            footR.y += gR
            groundDrop = Swift.max(0, -Swift.min(gL, gR))
        }
        // One of the dead: its shuffle and the leg it drags (`PresenterZombies.swift`).
        if let look = s.zombieLook { groundDrop += zombieFeet(s, look, footL: &footL, footR: &footR) }

        // A knife's slash (`PresenterKnife.swift`): the chest turns into it, and leans and dips as the blade comes through.
        // With only the knife (`Knife.swift`) it is in hand, held ready, all the time.
        let knifeOnly = s.knifeInHand && s.zombie == nil
        // Taken in hand, the knife is drawn from the hip (`KnifeSlash.frame`'s `draw`).
        s.anim.knifeDraw = knifeOnly ? Swift.min(1, s.anim.knifeDraw + dt / Knife.drawShown) : 0
        // The katana comes up into its guard quickly, and drops out of it as fast for a cut.
        s.anim.katanaGuard = damp(s.anim.katanaGuard, s.katana.guarding ? 1 : 0, 16, dt)
        let cut = knifeOnly ? KnifeSlash.frame(s.melee, ready: true, draw: s.anim.knifeDraw) : s.knifeOut && !s.kit.suit ? KnifeSlash.frame(s.melee) : SlashFrame()
        // Lean into speeding up, slowing down and turning, and forward when running.
        let accel = (horizontal - s.anim.lastVel) / Swift.max(dt, 1e-3)
        s.anim.lastVel = horizontal
        s.anim.accel += (simd_clamp(accel, float3(repeating: -40), float3(repeating: 40)) - s.anim.accel) * (1 - exp(-6 * dt))
        var leanForward = simd_clamp(dot(s.anim.accel, fwd) * 0.006, -0.08, 0.1) + runW * 0.07 + landing * 0.9
        let leanSide = simd_clamp(dot(s.anim.accel, rgt) * 0.006, -0.09, 0.09) * (1 - skyW)
        // Leaning back into a slide, in over a ledge, flat out face down in a skydive, forward to swim.
        leanForward = leanForward * (1 - skyW) - slideW * 0.55 + mantleW * (0.25 + 0.3 * smoothstep(0.4, 0.8, mantleU)) + skyW * 1.35 + swimW * 0.7
        leanForward += cut.lean

        // Drop the hips for a crouch, a landing or a lower foot, lean, and fold the legs back onto their targets.
        var drop = Swift.max(0, s.crouch * 0.46 - crouchedBy) + landing + groundDrop + cut.dip
        // A slide sits low, its hips nearly on the ground.
        drop += slideW * Swift.max(0, pose.t[a.hips].y - drop - 0.44)
        // A skydiver lies level about the middle of their box.
        drop -= skyW * 0.05
        pose.t[a.hips].y -= drop
        let lean = simd_quatf(angle: -leanForward, axis: float3(0, 0, 1)) * simd_quatf(angle: leanSide, axis: float3(1, 0, 0))
        pose.q[a.hips] = simd_normalize(lean * pose.q[a.hips])
        a.globals(from: pose, into: &s.anim.globals)
        // A foot the leg can't reach from where the hips are brings the hips down to it, so the knee keeps a little bend
        // rather than locking straight with the foot hanging short of the ground (the run's feet are spread widest just
        // as one leaves the ground and the other reaches for it).
        func shortfall(_ upper: Int, _ foot: float3) -> Float {
            let d = foot - s.anim.globals[upper].translation
            let across = d.x * d.x + d.z * d.z
            guard across < legReach * legReach else { return 0 }
            return Swift.max(0, -d.y - (legReach * legReach - across).squareRoot())
        }
        let reachDrop = Swift.min(Swift.max(shortfall(a.lUp, footL), shortfall(a.rUp, footR)), 0.12)
        if reachDrop > 0 {
            pose.t[a.hips].y -= reachDrop
            a.globals(from: pose, into: &s.anim.globals)
        }
        let knee = { (side: Float) in simd_quatf(angle: -hipYaw, axis: up).act(float3(1, 0, 0.1 * side)) }
        var poleL = knee(-1), poleR = knee(1)
        if slideW > 0.01 {
            // The folded leg's knee points up and out.
            poleR = simd_mix(poleR, walkDir * 0.4 + up + walkRight * 0.5, float3(repeating: slideW))
            poleL = simd_mix(poleL, walkDir * 0.2 + up, float3(repeating: slideW))
        }
        if skyW > 0.01 {
            // Face down, legs apart with the knees a little bent toward the ground, feet lifted behind.
            let tilt = simd_quatf(angle: -leanForward, axis: float3(0, 0, 1))
            let along = tilt.act(float3(0, -1, 0)), down = tilt.act(float3(1, 0, 0)), side = tilt.act(float3(0, 0, 1))
            let hipL = s.anim.globals[a.lUp].translation, hipR = s.anim.globals[a.rUp].translation
            let k = float3(repeating: skyW)
            footL = simd_mix(footL, hipL + along * 0.72 - side * 0.22 - down * 0.28, k)
            footR = simd_mix(footR, hipR + along * 0.72 + side * 0.22 - down * 0.28, k)
            poleL = simd_mix(poleL, down + along * 0.3, k)
            poleR = simd_mix(poleR, down + along * 0.3, k)
        }
        a.solveTwoBone(upper: a.lUp, lower: a.lLeg, end: a.lFoot, target: footL, pole: poleL, pose: &pose, globals: &s.anim.globals)
        a.solveTwoBone(upper: a.rUp, lower: a.rLeg, end: a.rFoot, target: footR, pole: poleR, pose: &pose, globals: &s.anim.globals)

        // Lean the upper body toward the aim pitch, and add a small kick when firing. With a long gun the chest turns
        // as in a rifle stance, the left shoulder forward, so the left hand reaches the handguard; the head turns back
        // to look where the gun points.
        let kickAngle = s.anim.fireKick * 0.05
        let aimPitch = s.pitch + kickAngle
        // In the suit with the pair or the katana, square on behind both hands.
        let suited = s.suitHeld
        let blade = s.zombie != nil ? 0 : (suited ? 0 : knifeOnly ? KnifeSlash.knifeBlade : Presenter.stanceBlade(s.heldWeapon)) + cut.twist
        // Aimed with a long gun, the chest leans in over it a little more.
        // (A crouch is bent over already.)
        let aimLean = s.heldWeapon.isHandgun || suited ? 0 : -0.07 * s.anim.aimShown * (1 - s.crouch)
        for j in [a.spine1, a.spine2] {
            let parent = simd_quatf(s.anim.globals[a.parents[j]])
            let lean = simd_quatf(angle: aimPitch * 0.35 + aimLean, axis: float3(0, 0, 1)) * simd_quatf(angle: blade * 0.5, axis: up)
            pose.q[j] = simd_normalize(parent.inverse * lean * parent * pose.q[j])
            a.globals(from: pose, into: &s.anim.globals)
        }
        if blade != 0 {
            let parent = simd_quatf(s.anim.globals[a.parents[a.neck]])
            pose.q[a.neck] = simd_normalize(parent.inverse * simd_quatf(angle: -blade, axis: up) * parent * pose.q[a.neck])
            a.globals(from: pose, into: &s.anim.globals)
        }
        // Aimed, the head comes down onto the gun: with a long gun the chin drops and the head leans over onto the
        // stock, the cheek on it and the right eye behind the sight; with a handgun the head just bows a little to it.
        let aimW = s.anim.aimShown
        if aimW > 0.001 {
            let long = !s.heldWeapon.isHandgun
            // A crouch has the head forward already: it needs much less to come down to the gun.
            let nod = (long ? -0.42 : -0.1) * aimW * (1 - 0.75 * s.crouch), tilt = (long ? 0.26 : 0.0) * aimW
            for j in [a.neck, a.head] {
                let parent = simd_quatf(s.anim.globals[a.parents[j]])
                let turn = simd_quatf(angle: nod * 0.5, axis: float3(0, 0, 1)) * simd_quatf(angle: tilt * 0.5, axis: float3(1, 0, 0))
                pose.q[j] = simd_normalize(parent.inverse * turn * parent * pose.q[j])
                a.globals(from: pose, into: &s.anim.globals)
            }
        }

        // Arms: the gun is held out from the shoulders along the aim line, hands solved onto it.
        let gun = gunModelSpace(s, globals: s.anim.globals)
        let w = s.heldWeapon
        s.anim.knife = nil
        s.anim.katana = nil
        if skyW < 0.5, let look = s.zombieLook {
            // One of the dead: no gun, its own way of holding itself (`PresenterZombies.swift`).
            let speed = s.anim.speed, phase = s.anim.phase
            zombieBody(s, look, speed: speed, phase: phase, dt: dt, pose: &pose, globals: &s.anim.globals)
        } else if skyW < 0.5 && suited && s.katanaOut && s.anim.downW < 0.5 {
            // The katana in both hands, the guns put away (`PresenterKatana.swift`).
            let guardW = s.anim.katanaGuard
            s.anim.katana = holdKatana(s, guardW: guardW, pose: &pose, globals: &s.anim.globals)
        } else if skyW < 0.5 && suited {
            let kicks = (left: s.anim.fireKick, right: s.anim.rocketKick)
            let guns = holdSuitGuns(s, kick: kicks, pose: &pose, globals: &s.anim.globals)
            s.anim.suitGunL = guns.left
            s.anim.suitGunR = guns.right
        } else if skyW < 0.5 && knifeOnly {
            // No gun: the right hand up on guard, the knife ready in the left.
            let aim = knifeAim(s)
            guardArm(wrist: KnifeSlash.guardFist, pole: KnifeSlash.guardPole, aim: aim, pose: &pose, globals: &s.anim.globals)
            s.anim.knife = knifeArm(cut, aim: aim, firstPerson: false, pose: &pose, globals: &s.anim.globals)
        } else if skyW < 0.5 {
            holdWeapon(w, gun: gun, leftPole: float3(-0.3, -1, -0.8), rightPole: float3(-0.3, -1, 0.8),
                       grasp: length_squared(s.pos - shownEye) < 30 * 30, leftOverride: supportOverride(w, game.mods(of: s, firing: w), forend: 0),
                       pose: &pose, globals: &s.anim.globals)
            if cut.weight > 0 { s.anim.knife = knifeArm(cut, aim: knifeAim(s), firstPerson: false, pose: &pose, globals: &s.anim.globals) }
        } else {
            // Skydiving: the gun is put away and the arms spread, elbows bent, hands up by the head.
            let tilt = simd_quatf(angle: -leanForward, axis: float3(0, 0, 1))
            let head = tilt.act(float3(0, 1, 0)), down = tilt.act(float3(1, 0, 0)), side = tilt.act(float3(0, 0, 1))
            for (upper, lower, hand, sign) in [(a.lArm, a.lFore, a.lHand, Float(-1)), (a.rArm, a.rFore, a.rHand, Float(1))] {
                let shoulder = s.anim.globals[upper].translation
                let target = shoulder + side * (sign * 0.42) + head * 0.2 - down * 0.1
                a.solveTwoBone(upper: upper, lower: lower, end: hand, target: target, pole: side * sign - head * 0.6 - down * 0.3, pose: &pose, globals: &s.anim.globals)
            }
        }
        // The off hand: on the ledge while mantling, up on the cable on a zipline.
        if mantleW > 0.3 {
            let ledge = s.motion.mantleTo.y - s.pos.y
            let target = float3(0.42 - 0.3 * smoothstep(0.6, 1, mantleU), Swift.max(ledge + 0.05, 0.75), -0.22)
            a.solveTwoBone(upper: a.lArm, lower: a.lFore, end: a.lHand, target: target, pole: float3(-0.4, -0.6, -1), pose: &pose, globals: &s.anim.globals)
        }
        if zipW > 0.3 {
            a.solveTwoBone(upper: a.lArm, lower: a.lFore, end: a.lHand, target: float3(0.02, Zipline.hang - 0.02, -0.06), pole: float3(0.2, 0, -1), pose: &pose, globals: &s.anim.globals)
        }
        // The off hand gone to a ledge or the cable has let go of any knife.
        if mantleW > 0.3 || zipW > 0.3 { s.anim.knife = nil }
        s.anim.supportMiss = lastSupportMiss

        a.palette(from: s.anim.globals, into: &s.anim.palette)
        s.anim.pose = pose
        s.anim.scratch = scratch
        let shapes = zombieScaled(hitShapes(s.anim.globals), s)
        s.anim.hitShapes = shapes
        s.anim.headPoint = shapes[0].a
        s.anim.chestPoint = shapes[1].a + (shapes[1].b - shapes[1].a) * 0.75
        s.anim.posedAt = game.time
    }

    /// The knocked-down pose, in the soldier's own space (x forward, y up, z right): kneeling on both knees with the
    /// shins flat behind, the trunk leaning forward, the left hand planted ahead and the right arm across the stomach.
    /// While they crawl (`anim.phase` runs with their speed) one side then the other reaches forward.
    func downedPose(_ s: Soldier, into pose: inout Pose) {
        let a = rig
        a.sample(locomotion.crouchIdle ?? locomotion.idle, time: s.anim.idleT, into: &pose)
        var g = s.anim.globals
        let thigh = length(a.bindGlobal[a.lLeg].translation - a.bindGlobal[a.lUp].translation)
        let shin = length(a.bindGlobal[a.lFoot].translation - a.bindGlobal[a.lLeg].translation)
        let kneeY: Float = 0.12, lean: Float = 0.42
        let crawl = saturate(s.anim.speed / 0.5)
        let step = sin(s.anim.phase * 2 * .pi) * crawl
        // Hips over the knees, the thighs leaning a little forward.
        pose.t[a.hips] = float3(-0.06, kneeY + thigh * cos(lean), 0)
        pose.q[a.hips] = simd_normalize(simd_quatf(angle: step * 0.07, axis: float3(1, 0, 0)) * pose.q[a.hips])
        a.globals(from: pose, into: &g)
        // The trunk bowed forward, the head lifted to look ahead.
        func turnJoint(_ j: Int, _ angle: Float, _ axis: float3) {
            let parent = simd_quatf(g[a.parents[j]])
            pose.q[j] = simd_normalize(parent.inverse * simd_quatf(angle: angle, axis: axis) * parent * pose.q[j])
            a.globals(from: pose, into: &g)
        }
        turnJoint(a.spine, -0.3, float3(0, 0, 1))
        turnJoint(a.spine1, -0.25, float3(0, 0, 1))
        turnJoint(a.neck, 0.45, float3(0, 0, 1))
        // Knees on the floor in front of the hips, shins flat behind them; crawling, one knee then the other forward.
        let ankle: Float = ankleHeight
        func kneel(_ up: Int, _ low: Int, _ foot: Int, side: Float, reach: Float) {
            let hip: float3 = g[up].translation
            let knee = float3(hip.x + thigh * sin(lean) + reach * 0.09, kneeY, hip.z + side * 0.04)
            let target: float3 = knee + float3(-shin * 0.95, ankle - kneeY + 0.05, side * 0.03)
            let pole = float3(1, -0.3, side * 0.1)
            a.solveTwoBone(upper: up, lower: low, end: foot, target: target, pole: pole, pose: &pose, globals: &g)
        }
        kneel(a.lUp, a.lLeg, a.lFoot, side: -1, reach: step)
        kneel(a.rUp, a.rLeg, a.rFoot, side: 1, reach: -step)
        // Feet stretched out behind along the shins, as people kneel, not pointing down into the floor.
        turnJoint(a.lFoot, -1.25, float3(0, 0, 1))
        turnJoint(a.rFoot, -1.25, float3(0, 0, 1))
        // Left hand flat on the ground ahead, right arm across the stomach.
        let hips = g[a.hips].translation
        let hand = float3(hips.x + 0.5 - step * Float(0.1), 0.06, -0.24)
        a.solveTwoBone(upper: a.lArm, lower: a.lFore, end: a.lHand, target: hand, pole: float3(-0.4, 0.2, -1), pose: &pose, globals: &g)
        let belly = float3(hips.x + 0.2, hips.y + 0.22, 0.02)
        a.solveTwoBone(upper: a.rArm, lower: a.rFore, end: a.rHand, target: belly, pole: float3(-0.3, -1, 0.9), pose: &pose, globals: &g)
    }

    /// The middle of the skull in the bind pose, from the meshes: chin 1.55 m, crown 1.80.
    static let skullCentre = float3(0.03, 1.68, 0)

    /// The pieces of a soldier that bullets hit, from a pose, in the soldier's own space: a ball round the skull, the
    /// trunk and a bar across the shoulders, then each arm and leg in three pieces down to the fingertips and toes.
    /// Their sizes are measured from the outfits; `--anim-shots` reports how much of the body as drawn they cover.
    func hitShapes(_ g: [float4x4]) -> [HitCapsule] {
        let a = rig
        func at(_ j: Int) -> float3 { g[j].translation }
        /// A point fixed to a joint, given where it is in the bind pose.
        func carried(_ j: Int, _ bindPoint: float3) -> float3 { (g[j] * a.invBind[j]).transformPoint(bindPoint) }
        let skull = carried(a.head, Presenter.skullCentre)
        var shapes = [
            HitCapsule(a: skull, b: skull, radius: 0.145, zone: 0),
            HitCapsule(a: at(a.hips), b: at(a.spine2), radius: 0.17, zone: 1),
            HitCapsule(a: at(a.lArm), b: at(a.rArm), radius: 0.11, zone: 1),
        ]
        for (arm, fore, hand, middle) in [(a.lArm, a.lFore, a.lHand, a.lMiddle), (a.rArm, a.rFore, a.rHand, a.rMiddle)] {
            shapes.append(HitCapsule(a: at(arm), b: at(fore), radius: 0.085, zone: 1))
            shapes.append(HitCapsule(a: at(fore), b: at(hand), radius: 0.06, zone: 1))
            shapes.append(HitCapsule(a: at(hand), b: at(middle) * 2 - at(hand), radius: 0.06, zone: 1))
        }
        for (up, leg, foot, toe) in [(a.lUp, a.lLeg, a.lFoot, a.lToe), (a.rUp, a.rLeg, a.rFoot, a.rToe)] {
            shapes.append(HitCapsule(a: at(up), b: at(leg), radius: 0.11, zone: 2))
            shapes.append(HitCapsule(a: at(leg), b: at(foot), radius: 0.08, zone: 2))
            shapes.append(HitCapsule(a: at(foot), b: carried(toe, a.bindGlobal[toe].translation + float3(0.09, 0, 0)), radius: 0.06, zone: 2))
        }
        return shapes
    }

    /// Each gun's holds as fitted to its own shape (`PresenterHands.swift`), by its kind's raw value; nil where there are none.
    private(set) lazy var fittedGrips: [FittedGrip?] = {
        let made = FittedHold.load(rig)
        return WeaponDef.all.map { made["\($0.kind)"] }
    }()

    /// Solves both arms onto the weapon and closes the hands around it. `gun` maps weapon space to rig space.
    /// How far the off hand's wrist ended up from where it was going, the last time a soldier's arms were solved:
    /// more than a centimetre or so means the arm couldn't reach the gun.
    private(set) var lastSupportMiss: Float = 0
    /// How far the grip hand's wrist is from where the gun wants it, after the last hold: 0 when it is on the grip.
    private(set) var lastGripMiss: Float = 0
    /// How straight an arm may reach, as a share of its full length, before the shoulder comes forward instead.
    static let armStretch: Float = 0.985

    /// `grasp` closes the off hand's fingers round a long gun's handguard one by one; worth it only up close.
    /// `wristBend` overrides how far the right wrist may bend in first person (the gun's own `viewWristBend`).
    /// `leftOverride` takes the off hand somewhere else on the gun, as much as its weight says: a hold in weapon space
    /// (the FAL's magazine, coming out and going in). `trigger` is how far the first finger is on the trigger, from
    /// lying straight along the frame.
    func holdWeapon(_ w: WeaponDef, gun: float4x4, leftPole: float3, rightPole: float3, firstPerson: Bool = false,
                            wristBend: Float? = nil, grasp: Bool = true, leftOverride: (hold: WeaponDef.Hold, weight: Float)? = nil,
                            trigger: Float = 1, pose: inout Pose, globals g: inout [float4x4]) {
        let wristBend = wristBend ?? w.viewWristBend
        let a = rig
        let grip = w.grip
        let fit = fittedGrips[w.kind.rawValue]
        if let fit {
            for f in fit.left.fingers { pose.q[f.joint] = f.q }
            for f in fit.right.fingers(trigger: trigger) { pose.q[f.joint] = f.q }
        } else {
            for f in closedHands[w.kind.rawValue] { pose.q[f.joint] = f.q }
        }
        let away = saturate(leftOverride?.weight ?? 0)
        if let o = leftOverride, away > 0.5 { for f in o.hold.fitted?.fingers ?? closedHand(o.hold.shape) { pose.q[f.joint] = f.q } }
        var leftWrist = gun.transformPoint(fit?.left.wrist ?? w.support + grip.left.wrist(leftHand: true))
        var leftFingers = fit?.left.along ?? normalize(grip.left.fingers), leftThumb = fit?.left.thumb ?? normalize(grip.left.thumb)
        if let o = leftOverride, away > 0 {
            let k = float3(repeating: smoothstep(0, 1, away))
            leftWrist = simd_mix(leftWrist, gun.transformPoint(o.hold.fitted?.wrist ?? o.hold.wrist(leftHand: true)), k)
            leftFingers = normalize(simd_mix(leftFingers, o.hold.fitted?.along ?? normalize(o.hold.fingers), k))
            leftThumb = normalize(simd_mix(leftThumb, o.hold.fitted?.thumb ?? normalize(o.hold.thumb), k))
        }
        let rightWrist = gun.transformPoint(fit?.right.wrist ?? grip.right.wrist(leftHand: false))
        let rightFingers = gun.transformDir(fit?.right.along ?? grip.right.fingers), rightThumb = gun.transformDir(fit?.right.thumb ?? grip.right.thumb)
        // In first person the shoulders are out of sight behind the eye. A gun held out further than the arm reaches
        // (a pistol at the eye, arms out straight) brings the shoulder forward until the hand is on the grip, rather than
        // leaving the hand short of it with the gun floating in front.
        func reach(_ upper: Int, _ lower: Int, _ end: Int, _ target: float3) {
            guard firstPerson else { return }
            let longest = (length(g[lower].translation - g[upper].translation) + length(g[end].translation - g[lower].translation)) * Presenter.armStretch
            let shoulder = g[upper].translation
            guard length(target - shoulder) > longest else { return }
            pose.t[upper] = g[a.parents[upper]].inverse.transformPoint(target + normalize(shoulder - target) * longest)
            a.globals(from: pose, into: &g)
        }
        reach(a.rArm, a.rFore, a.rHand, rightWrist)
        a.solveTwoBone(upper: a.rArm, lower: a.rFore, end: a.rHand, target: rightWrist, pole: rightPole, pose: &pose, globals: &g)
        // In first person the wrist bends no more than the gun allows off the hand's own line: the elbow goes where that
        // puts it, and the shoulder, out of sight behind the eye, moves to wherever the upper arm then reaches from. (Seen
        // from outside, a shoulder can't move, so other soldiers keep the plain solve.)
        func straighten(_ upper: Int, _ lower: Int, _ end: Int, _ wrist: float3, _ straight: float3, most: Float, below: Float? = nil) {
            let natural = normalize(g[end].translation - g[lower].translation)
            guard firstPerson, acos(simd_clamp(dot(straight, natural), -1, 1)) > most + 0.01 else { return }
            let axis = cross(straight, natural)
            func bent(_ angle: Float) -> float3 { length_squared(axis) > 1e-10 ? simd_quatf(angle: angle, axis: normalize(axis)).act(straight) : straight }
            var forearm = bent(most)
            if let below, forearm.y < below {
                // The elbow stays down below the hand, out of the player's sight: the wrist gives just enough for that.
                var low = most, high = Swift.min(acos(simd_clamp(dot(straight, natural), -1, 1)), 1.2)
                for _ in 0..<8 {
                    let mid = (low + high) / 2
                    if bent(mid).y < below { low = mid } else { high = mid }
                }
                forearm = bent(high)
            }
            let upperLength = length(g[lower].translation - g[upper].translation)
            let elbow = wrist - forearm * length(g[end].translation - g[lower].translation)
            let shoulder = elbow + normalize(g[upper].translation - elbow) * upperLength
            pose.t[upper] = g[a.parents[upper]].inverse.transformPoint(shoulder)
            a.globals(from: pose, into: &g)
            a.solveTwoBone(upper: upper, lower: lower, end: end, target: wrist, pole: elbow - shoulder, pose: &pose, globals: &g)
        }
        straighten(a.rArm, a.rFore, a.rHand, rightWrist,
                   a.straightForearm(hand: a.rHand, middle: a.rMiddle, index: a.rIndex, pinky: a.rPinky, fingers: rightFingers, thumbSide: rightThumb), most: wristBend)
        a.orientHand(hand: a.rHand, middle: a.rMiddle, index: a.rIndex, pinky: a.rPinky, fingers: rightFingers,
                     thumbSide: rightThumb, pose: &pose, globals: &g)
        func solveLeft() {
            reach(a.lArm, a.lFore, a.lHand, leftWrist)
            a.solveTwoBone(upper: a.lArm, lower: a.lFore, end: a.lHand, target: leftWrist, pole: leftPole, pose: &pose, globals: &g)
            if fit != nil {
                // The support wrist the same, as much as a support wrist bends; less strictly while the hand is off somewhere.
                straighten(a.lArm, a.lFore, a.lHand, leftWrist,
                           a.straightForearm(hand: a.lHand, middle: a.lMiddle, index: a.lIndex, pinky: a.lPinky, fingers: gun.transformDir(leftFingers),
                                             thumbSide: gun.transformDir(leftThumb)), most: 0.5 + 0.3 * away, below: 0.42)
            }
            a.orientHand(hand: a.lHand, middle: a.lMiddle, index: a.lIndex, pinky: a.lPinky, fingers: gun.transformDir(leftFingers),
                         thumbSide: gun.transformDir(leftThumb), pose: &pose, globals: &g)
            lastSupportMiss = length(g[a.lHand].translation - leftWrist)
        }
        lastGripMiss = length(g[a.rHand].translation - rightWrist)
        solveLeft()
        // Fitted, both hands are where they belong already.
        guard fit == nil else { return }
        // On a pistol the off hand goes directly under the middle of the grip hand's fist, its palm up against the
        // fist's underside, so from behind the gun the grip hand hides it. Not while it has gone to the magazine: it
        // goes with that (a full fit here would hold it under the fist while the magazine went out and in alone).
        let cupped = 1 - smoothstep(0, 1, away)
        if (w.kind == .pistol || w.kind == .heavyPistol || w.kind == .pistolShotgun) && cupped > 0.001 {
            let toWeapon = gun.inverse
            func palmCentre(_ hand: Int, _ middle: Int) -> float3 {
                toWeapon.transformPoint(g[hand].translation + (g[middle].translation - g[hand].translation) * 0.55)
            }
            let fist = rightFingerJoints.map { toWeapon.transformPoint(g[$0].translation) } + [palmCentre(a.rHand, a.rMiddle)]
            let middle = fist.reduce(float3.zero, +) / Float(fist.count)
            // Finger joints are a finger's thickness inside the skin, and a palm's middle half a hand's.
            let want = float3(middle.x, fist.map(\.y).min()! - Presenter.underFistDrop, middle.z)
            for _ in 0..<3 {
                let off = (want - palmCentre(a.lHand, a.lMiddle)) * cupped
                if length(off) < 0.0005 { break }
                leftWrist += gun.transformDir(off)
                solveLeft()
            }
        }
        // Under a handguard, fit the off hand to the gun's real shape: slide it along its palm until the nearest
        // finger or the palm just touches, so none sinks in and none hangs off in the air.
        guard !w.isHandgun, !handguards[w.kind.rawValue].isEmpty, away < 0.01 else { return }
        let palmToGun = gun.transformDir(normalize(cross(normalize(grip.left.fingers), grip.left.thumb)))
        let toWeapon = gun.inverse
        for _ in 0..<3 {
            let gap = supportHandGap(w, toWeapon: toWeapon, globals: g)
            // Nowhere near the handguard (the arm couldn't reach it): nothing to fit.
            if (gap > 0.001 && gap < 0.0045) || abs(gap) > 0.05 { break }
            leftWrist -= palmToGun * (0.0025 - gap)
            solveLeft()
        }
        if grasp { graspHandguard(w, toWeapon: toWeapon, pose: &pose, globals: &g) }
    }

    /// How far the off hand's nearest finger joint or palm is from the handguard's surface, less its own thickness:
    /// negative when it sinks in.
    private func supportHandGap(_ w: WeaponDef, toWeapon: float4x4, globals g: [float4x4]) -> Float {
        let guard_ = handguards[w.kind.rawValue]
        var worst = Float.greatestFiniteMagnitude
        func test(_ p: float3, _ radius: Float) {
            let q = toWeapon.transformPoint(p)
            guard let s = guard_.min(by: { abs($0.x - q.x) < abs($1.x - q.x) }), abs(s.x - q.x) < 0.012 else { return }
            worst = Swift.min(worst, Presenter.ellipseDistance(float2(q.y, q.z) - s.center, s.radius) - radius)
        }
        let palm = g[rig.lHand].translation + (g[rig.lMiddle].translation - g[rig.lHand].translation) * 0.55
        test(palm, 0.014)
        for j in leftFingerJoints { test(g[j].translation, 0.0095) }
        return worst
    }

    private lazy var leftFingerJoints: [Int] = ["Index", "Middle", "Ring", "Pinky", "Thumb"].flatMap { f in
        (1...3).compactMap { rig.names.firstIndex(of: "LeftHand\(f)\($0)") }
    }

    /// The grip hand's four fingers, which make its fist.
    private lazy var rightFingerJoints: [Int] = ["Index", "Middle", "Ring", "Pinky"].flatMap { f in
        (1...3).compactMap { rig.names.firstIndex(of: "RightHand\(f)\($0)") }
    }

    /// How far below the grip hand's lowest finger joint the middle of the off hand's palm sits, cupped under a pistol:
    /// a finger's half thickness, half a palm's, and a few millimetres between.
    static let underFistDrop: Float = 0.029

    /// Each long gun's cross-section, a centimetre at a time for a hand's width either side of where the off hand
    /// goes: the ellipse that bounds the gun there, in weapon space (y, z). Handguns have none.
    private lazy var handguards: [[(x: Float, center: float2, radius: float2)]] = WeaponDef.all.map { w in
        guard !w.isHandgun else { return [] }
        let tris = Presenter.weaponTriangles(w, models: renderer.models)
        return stride(from: w.support.x - 0.07, through: w.support.x + 0.07, by: 0.01).compactMap { x in
            Presenter.section(tris, at: x).map { (x: x, center: ($0.lo + $0.hi) * 0.5, radius: simd_max(($0.hi - $0.lo) * 0.5, float2(repeating: 0.004))) }
        }
    }

    /// Roughly how far a point is outside an ellipse centred on the origin (negative inside): exact along its axes.
    static func ellipseDistance(_ p: float2, _ r: float2) -> Float {
        let k = length(p / r)
        let g = length(p / (r * r))
        return g > 1e-6 ? (k - 1) * k / g : -Swift.min(r.x, r.y)
    }

    /// A weapon model's triangles in weapon space, three points each.
    static func weaponTriangles(_ w: WeaponDef, models: ModelLibrary) -> [float3] {
        let model = models.model(w.model)
        let n = model.vertexBuffer.length / MemoryLayout<Vertex>.stride
        let v = model.vertexBuffer.contents().bindMemory(to: Vertex.self, capacity: n)
        let ni = model.indexBuffer.length / 4
        let idx = model.indexBuffer.contents().bindMemory(to: UInt32.self, capacity: ni)
        return (0..<ni).map { i in
            let p = v[Int(idx[i])]
            return w.align.transformPoint(float3(p.px, p.py, p.pz))
        }
    }

    /// Where triangles cross the plane at `x`, as the bounds of the crossing in (y, z).
    static func section(_ tris: [float3], at x: Float) -> (lo: float2, hi: float2)? {
        var lo = float2(repeating: .greatestFiniteMagnitude), hi = -lo
        var t = 0
        while t + 2 < tris.count {
            for (a, b) in [(tris[t], tris[t + 1]), (tris[t + 1], tris[t + 2]), (tris[t + 2], tris[t])] where (a.x - x) * (b.x - x) <= 0 && a.x != b.x {
                let p = a + (b - a) * ((x - a.x) / (b.x - a.x))
                lo = simd_min(lo, float2(p.y, p.z))
                hi = simd_max(hi, float2(p.y, p.z))
            }
            t += 3
        }
        return lo.x < hi.x ? (lo, hi) : nil
    }

    /// The fingers' local rotations for each weapon's two holds, worked out once from the bind pose.
    private lazy var closedHands: [[(joint: Int, q: simd_quatf)]] = WeaponDef.all.map { w in
        closedHand("Left", shape: w.grip.left.shape) + closedHand("Right", shape: w.grip.right.shape)
    }

    func closedHand(_ side: String, shape: WeaponDef.HandShape) -> [(joint: Int, q: simd_quatf)] {
        let a = rig
        let joint = { (name: String) in a.names.firstIndex(of: "\(side)Hand\(name)")! }
        let position = { (j: Int) in a.bindGlobal[j].translation }
        let bind = { (j: Int) in simd_quatf(a.bindGlobal[j]) }
        let hand = a.names.firstIndex(of: "\(side)Hand")!
        // The hand's axes, as in orientHand; the fingers then close about the thumb-side axis.
        let along = normalize(position(joint("Middle1")) - position(hand))
        let across = normalize(cross(along, position(joint("Index1")) - position(joint("Pinky1"))))
        let palm = side == "Left" ? across : -across
        let thumbSide = cross(across, along)

        var out: [(joint: Int, q: simd_quatf)] = []
        func append(_ chain: [Int], _ turns: [simd_quatf]) {
            var parent = bind(hand)
            for (j, turn) in zip(chain, turns) {
                let world = turn * bind(j)
                out.append((j, simd_normalize(parent.inverse * world)))
                parent = world
            }
        }
        let none = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        for (name, curl) in [("Index", shape.index), ("Middle", shape.fingers), ("Ring", shape.fingers), ("Pinky", shape.fingers)] {
            out += fingerTurns(side, name, curl: curl)
        }
        // The thumb doesn't hinge like the fingers: each segment turns by the least that aims it.
        let thumb = (1...3).map { joint("Thumb\($0)") }
        let rest = [normalize(position(thumb[1]) - position(thumb[0])), normalize(position(thumb[2]) - position(thumb[1])),
                    bind(thumb[2]).act(float3(0, 1, 0))]
        let aims = [shape.thumb.0, shape.thumb.1, shape.thumb.2]
        var turn = none
        let turns = (0..<3).map { k -> simd_quatf in
            let aim = normalize(along * aims[k].x + thumbSide * aims[k].y + palm * aims[k].z)
            turn = simd_quatf(from: turn.act(rest[k]), to: aim) * turn
            return turn
        }
        append(thumb, turns)
        return out
    }

    /// One finger's local joint rotations, base first, closed by `curl` degrees at each knuckle. Spread in the bind
    /// pose, the fingers lie together when closed: each swings toward its neighbours first.
    private func fingerTurns(_ side: String, _ name: String, curl: float3) -> [(joint: Int, q: simd_quatf)] {
        let a = rig
        let joint = { (n: String) in a.names.firstIndex(of: "\(side)Hand\(n)")! }
        let position = { (j: Int) in a.bindGlobal[j].translation }
        let bind = { (j: Int) in simd_quatf(a.bindGlobal[j]) }
        let hand = a.names.firstIndex(of: "\(side)Hand")!
        let along = normalize(position(joint("Middle1")) - position(hand))
        let across = normalize(cross(along, position(joint("Index1")) - position(joint("Pinky1"))))
        let palm = side == "Left" ? across : -across
        let curlAxis = cross(along, palm)
        let inward: Float = ["Index": -6, "Middle": 5, "Ring": 12, "Pinky": 12][name] ?? 0
        var turn = simd_quatf(angle: inward * .pi / 180, axis: across)
        var parent = bind(hand)
        return (1...3).map { k -> (joint: Int, q: simd_quatf) in
            let j = joint("\(name)\(k)")
            turn = simd_quatf(angle: curl[k - 1] * .pi / 180, axis: curlAxis) * turn
            let world = turn * bind(j)
            defer { parent = world }
            return (j, simd_normalize(parent.inverse * world))
        }
    }

    /// Under a handguard, each finger of the off hand closes from the hold's own shape toward a full wrap, as far as
    /// the gun lets it: for each long gun and finger, the joint rotations at each step of the way.
    private static let graspSteps = 8
    private lazy var graspTable: [[[[(joint: Int, q: simd_quatf)]]]] = WeaponDef.all.map { w in
        guard !w.isHandgun else { return [] }
        let open = w.grip.left.shape
        return ["Index", "Middle", "Ring", "Pinky"].map { name in
            let from = name == "Index" ? open.index : open.fingers
            let wrap = name == "Index" ? float3(48, 62, 40) : float3(56, 72, 46)
            return (0...Presenter.graspSteps).map { k in fingerTurns("Left", name, curl: from + (wrap - from) * (Float(k) / Float(Presenter.graspSteps))) }
        }
    }

    /// Closes each finger of the off hand round a long gun's handguard until it touches.
    private func graspHandguard(_ w: WeaponDef, toWeapon: float4x4, pose: inout Pose, globals g: inout [float4x4]) {
        let fingers = graspTable[w.kind.rawValue], guard_ = handguards[w.kind.rawValue]
        guard !fingers.isEmpty, !guard_.isEmpty else { return }
        func clearance(_ p: float3, _ radius: Float) -> Float {
            let q = toWeapon.transformPoint(p)
            guard let s = guard_.min(by: { abs($0.x - q.x) < abs($1.x - q.x) }), abs(s.x - q.x) < 0.012 else { return .greatestFiniteMagnitude }
            return Presenter.ellipseDistance(float2(q.y, q.z) - s.center, s.radius) - radius
        }
        for steps in fingers {
            // From the most closed back toward open, the first that keeps every joint and the tip off the gun.
            var chosen = 0
            for k in stride(from: steps.count - 1, through: 0, by: -1) {
                var parent = g[rig.parents[steps[k][0].joint]]
                var worst = Float.greatestFiniteMagnitude
                var last = parent
                for (j, q) in steps[k] {
                    let world = parent * float4x4(q: q, t: pose.t[j])
                    worst = Swift.min(worst, clearance(world.translation, 0.0095))
                    last = parent
                    parent = world
                }
                // The fingertip, a pad's length on past the last knuckle.
                let tipDir = normalize(parent.translation - last.translation)
                worst = Swift.min(worst, clearance(parent.translation + tipDir * 0.02, 0.008))
                if worst > 0.0015 {
                    chosen = k
                    break
                }
            }
            for (j, q) in steps[chosen] { pose.q[j] = q }
        }
        rig.globals(from: pose, into: &g)
    }

    func characterID(of s: Soldier) -> String {
        if s.id >= Presenter.lookCardIDBase { return lookSoldiers[s.id] ?? CharacterRoster.fallback.id }
        if s.id == Presenter.creatorID { return creatorLook ?? CharacterRoster.fallback.id }
        if s.id >= Presenter.showcaseIDBase { return showcaseCharacters[min(s.id - Presenter.showcaseIDBase, showcaseCharacters.count - 1)] }
        return s.id >= Presenter.lineUpIDBase ? CharacterRoster.all[s.id - Presenter.lineUpIDBase].id : game.characterIDs[s.id]
    }

    /// `distance` from the camera picks a lighter version of an outfit that has them (`HumanRig.outfit(id:distance:)`);
    /// nil is the full one, for the line-up, the cards and the first-person view.
    func outfit(for s: Soldier, distance: Float? = nil) -> Outfit {
        if let o = rig.outfit(id: characterID(of: s), distance: distance) { return o }
        let list = rig.outfits[s.team.rawValue]
        return list[s.id % list.count]
    }

    /// The selected character steps out of the row and turns to show their gear.
    private func updateLineUp(dt: Float) {
        lineUpTime += dt
        for (i, s) in lineUpSoldiers.enumerated() {
            let front: Float = i == lineUpSelected ? 0.55 : i == lineUpHovered ? 0.2 : 0
            s.pos.x = lineUpOrigin.x + Presenter.lineUpX[i]
            s.pos.y = lineUpOrigin.y
            s.pos.z = damp(s.pos.z, lineUpOrigin.z + front, 7, dt)
            let turned = i == lineUpSelected ? sin(lineUpTime * 0.9) * 0.75 : -Presenter.lineUpX[i] * 0.06
            s.yaw = damp(s.yaw, .pi + turned, 5, dt)
        }
    }

    /// How far the chest turns for a weapon, about the vertical, negative bringing the left shoulder forward: a rifle
    /// stance for long guns, square on behind a pistol held out in both hands.
    static func stanceBlade(_ w: WeaponDef) -> Float { w.isHandgun ? 0 : -0.55 }

    /// Where a soldier holds their gun, from the middle of the shoulders, in the body's own space (forward, up, right):
    /// a long gun's grip just below the shoulder with its stock in the right shoulder; a pistol out in front at
    /// shoulder height.
    static func heldGunOffset(_ w: WeaponDef) -> float3 { w.isHandgun ? float3(0.42, -0.07, 0.04) : float3(0.25, -0.075, 0.085) }

    /// Weapon-space-to-model-space. Weapon +X = model +X (forward), origin at the firing grip.
    /// The charge in hand, in the handgun's place, its long side running forward. Seen by others it hangs from the fist
    /// by its handle, at its own size (an ammunition can, 26 cm long); in first person, so close to the eye, it is drawn
    /// smaller and held out in front of the hands, so it reads as a thing in the hands rather than filling the corner.
    func chargeInHandPlace(firstPerson: Bool) -> float4x4 {
        let b = bombModel.bounds
        let middle = (b.min + b.max) * 0.5
        if firstPerson {
            // Out in front of the fist, held by its back end, the off hand under it.
            return float4x4(translation: float3(0.16, 0.005, -0.012)) * float4x4(rotationZ: -0.1) * float4x4(rotationY: .pi / 2)
                * float4x4(scale: float3(repeating: 0.55)) * float4x4(translation: -middle)
        }
        // The top of its handle in the fist.
        return float4x4(translation: float3(0, -0.02, 0)) * float4x4(rotationY: .pi / 2) * float4x4(translation: float3(-middle.x, -b.max.y - 0.01, -middle.z))
    }

    private func gunModelSpace(_ s: Soldier, globals g: [float4x4]) -> float4x4 {
        if let at = s.anim.body.gun { return at }
        let la = g[rig.lArm].translation, ra = g[rig.rArm].translation
        let mid = (la + ra) * 0.5
        let dip = knifeGunDip(s)
        let aim = float4x4(rotationZ: s.pitch + s.anim.fireKick * 0.06 - dip.tilt)
        let w = s.heldWeapon
        var local = Presenter.heldGunOffset(w) + dip.offset
        if s.reloadT > 0 {
            local += float3(-0.08, -0.12, 0)
        } else if s.drawT > 0 {
            local += float3(-0.1, -0.18, 0)
        }
        local.x -= s.anim.fireKick * 0.035
        var at = mid + aim.transformDir(local)
        let aimW = s.anim.aimShown
        if aimW > 0.001 && s.grenadeInHand == 0 && s.throwT <= 0 {
            // Aimed: the gun's line of sight runs through the right eye. A long gun slides along that line until the
            // end of its stock is in the pocket of the right shoulder; a handgun is held out at arm's length.
            let eye = (g[rig.head] * rig.invBind[rig.head]).transformPoint(Presenter.rightEye)
            let sight = s.aim.sight
            let forward = aim.transformDir(float3(1, 0, 0))
            var aimed = eye - aim.transformDir(sight)
            if w.isHandgun {
                aimed += forward * 0.4
            } else {
                let pocket = g[rig.rArm].translation + forward * 0.06
                let butt = aimed + aim.transformDir(float3(buttEnd(w), sight.y, 0))
                aimed += forward * dot(pocket - butt, forward)
            }
            aimed -= forward * (s.anim.fireKick * 0.035)
            at = simd_mix(at, aimed, float3(repeating: aimW))
        }
        return float4x4(translation: at) * aim
    }

    /// The right eye in the bind pose, in the soldier's own space (x forward, z right): a little ahead of and above the
    /// middle of the skull (`skullCentre`).
    static let rightEye = float3(0.115, 1.70, 0.032)

    /// How far back a gun's stock reaches, in weapon space: the rearmost of its points.
    private func buttEnd(_ w: WeaponDef) -> Float {
        if let x = buttEnds[w.kind] { return x }
        let x = Presenter.weaponTriangles(w, models: renderer.models).map(\.x).min() ?? -0.3
        buttEnds[w.kind] = x
        return x
    }
    private var buttEnds: [WeaponKind: Float] = [:]

    /// A gun's model in a finish: the plain one for 0, or for a finish that isn't that gun's.
    func weaponModel(_ kind: WeaponKind, skin: UInt8) -> Model {
        guard skin != 0, let finish = WeaponSkin.skin(skin), finish.kind == kind else { return weaponModels[kind.rawValue] }
        if let made = skinnedWeaponModels[skin] { return made }
        let made = renderer.models.model(WeaponDef.def(kind).model, skin: finish.folder)
        skinnedWeaponModels[skin] = made
        return made
    }
    private var skinnedWeaponModels: [UInt8: Model] = [:]
    private var lastSkinLoad = 0.0

    /// The flashbang: long and slender where the frag is round. It lies along its own +X as the frag does, and is
    /// held about its middle.
    private lazy var flashModel = renderer.models.model("flashbang")
    static let flashAlign = float4x4(translation: float3(0.0205, 0.004, -0.005)) * float4x4(rotationZ: .pi / 2)
    /// The smoke grenade (`Tools/build_smoke_grenade.py`): a fat painted can, held round its middle, fuze up.
    lazy var smokeModel = renderer.models.model("smoke_grenade")
    static let smokeAlign = float4x4(translation: float3(0.024, 0.006, -0.006)) * float4x4(rotationZ: .pi / 2)

    /// What is drawn in a soldier's hand for the weapon they hold, and how it sits there: in a throw, what is being
    /// thrown.
    func inHand(_ s: Soldier, _ w: WeaponDef) -> (model: Model, align: float4x4) {
        if w.kind == .frag {
            switch s.throwT > 0 ? s.throwing : GrenadeKind(rawValue: s.grenadeInHand) ?? .frag {
            case .flash: return (flashModel, Presenter.flashAlign)
            case .smoke: return (smokeModel, Presenter.smokeAlign)
            case .frag, .cluster, .bomblet: break
            }
        }
        return (weaponModel(w.kind, skin: s.weaponSkins[w.kind.rawValue]), w.align)
    }

    /// Loads the finishes a soldier has on their guns before any is in hand, one at a time and not many a second,
    /// so that the first sight of one doesn't hitch. There are too many to keep them all loaded.
    private func readyFinishes(of s: Soldier) {
        guard s.weaponSkins.contains(where: { $0 != 0 && skinnedWeaponModels[$0] == nil }) else { return }
        let now = CACurrentMediaTime()
        guard now - lastSkinLoad > 0.05 else { return }
        lastSkinLoad = now
        if let id = s.weaponSkins.first(where: { $0 != 0 && skinnedWeaponModels[$0] == nil }), let skin = WeaponSkin.skin(id) {
            _ = weaponModel(skin.kind, skin: id)
        }
    }

    /// The red bandana of someone who has reached level 100, fitted to their character's head, and where on the
    /// body it goes: a model is stood on the middle of its base when it is loaded.
    private var bandanas: [String: (model: Model, place: float4x4)] = [:]
    private lazy var bandanaPlaces: [String: [Float]] = {
        let file = AssetPath.root.appendingPathComponent("human/bandana.json")
        return (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String: [Float]].self, from: $0) } ?? [:]
    }()
    private func bandana(for s: Soldier) -> (model: Model, place: float4x4)? {
        let id = characterID(of: s)
        if let made = bandanas[id] { return made }
        let name = "bandana_" + id
        guard let at = bandanaPlaces[id], at.count == 3,
              FileManager.default.fileExists(atPath: AssetPath.root.appendingPathComponent("models/\(name)/\(name).gltf").path) else { return nil }
        let made = (renderer.models.model(name), float4x4(translation: float3(at[0], at[1], at[2])))
        bandanas[id] = made
        return made
    }

    /// Guns to draw by themselves for the menus this frame: each a name for its picture, the gun, its finish, and
    /// how far it is turned from side on.
    var showcases: [(id: String, kind: WeaponKind, skin: UInt8, turn: Float, mods: GunMods)] = []
    /// Other things to picture the same way, by model name (the buy center's plates, heals, ammo, a scope).
    var modelShowcases: [(id: String, model: String, turn: Float)] = []
    /// Each dented barrel's own copy of its model, by its place in the map's props, and the dents it was made for
    /// (`PresenterBarrels.swift`).
    var dentedBarrels: [Int: (model: Model, serial: Int, count: Int)] = [:]
    /// Mechs to picture, standing as bought (`mechShowcaseItems`).
    var mechShowcases: [MechShowcase] = []
    /// A mech to picture: its picture's id, what kind it is and what it has been bought (nil: as it comes).
    struct MechShowcase {
        var id: String
        var kind: Mech.Kind
        var turn: Float
        var loadout: Mech.Loadout?
        var tide = false
    }
    /// The anti-mech suit to picture, worn (`suitShowcase`).
    var suitShowcases: [(id: String, turn: Float)] = []
    /// While a soldier is posed for a picture: their feet stay on a level floor, not on the map's ground where they stand.
    var posingForPicture = false
    /// Each kind of mech as the buy center pictures it (`mechShowcaseScene`), made once.
    var mechShowcaseCache: [Mech.Kind: (turn: Float, items: [DrawItem], fit: float4x4, pose: Mech.Pose)] = [:]

    /// The sight fitted to a gun, drawn on it: `weapon` is the gun's weapon space (before `align`).
    func opticItem(_ w: WeaponDef, _ mods: GunMods, at weapon: float4x4, baked: float4) -> DrawItem? {
        guard mods.sight != .iron, mods.sight.fits(w), let mount = w.opticMount(for: mods.sight), let optic = mods.sight.optic(on: w) else { return nil }
        let model: Model
        if let m = opticModels[optic.model] {
            model = m
        } else {
            model = renderer.models.model(optic.model)
            opticModels[optic.model] = model
        }
        return DrawItem(model: model, matrix: weapon * float4x4(translation: mount), baked: baked)
    }
    private var opticModels: [String: Model] = [:]

    /// A gun as it is drawn with a sight on it: its own iron sights folded away, so nothing of the gun stands up in
    /// the sight's window. Iron sights are whatever stands above the rail the sight sits on (a handgun's above its
    /// slide, ahead of the sight or behind it); the shape is otherwise the same, the same buffer of points drawn with
    /// fewer triangles.
    func fitted(_ model: Model, _ w: WeaponDef, _ mods: GunMods) -> Model {
        // The marksman rifle's own scope comes off for the digital one: the model without its scope, in the same finish.
        if w.hasScope, mods.sight == .digitalScope, mods.sight.fits(w) {
            let skin = model.name.split(separator: "@", maxSplits: 1).dropFirst().first.map(String.init)
            return renderer.models.model(w.model, skin: skin, without: "_scope")
        }
        // The FAL's scopes stand on their mount well clear of the iron sights, which stay as they are; under a red dot on
        // its dust cover they fold away like any other gun's.
        guard mods.sight != .iron, !mods.sight.isScope, mods.sight.fits(w), let mount = w.opticMount(for: mods.sight), mods.sight.optic(on: w) != nil else { return model }
        let key = ObjectIdentifier(model)
        if let made = foldedIrons[key] { return made }
        let count = model.vertexBuffer.length / MemoryLayout<Vertex>.stride
        let verts = model.vertexBuffer.contents().bindMemory(to: Vertex.self, capacity: count)
        let indices = model.indexBuffer.contents().bindMemory(to: UInt32.self, capacity: model.indexBuffer.length / 4)
        let align = w.align
        func point(_ i: UInt32) -> float3 {
            let v = verts[Int(i)]
            return align.transformPoint(float3(v.px, v.py, v.pz))
        }
        // A triangle goes if any corner of it stands up past the rail, so a front sight's post goes with the sides of
        // its tower, not leaving a spike.
        func sight(_ p: float3, _ q: float3, _ r: float3) -> Bool {
            let top = Swift.max(p.y, q.y, r.y), x = (p.x + q.x + r.x) / 3
            if w.isHandgun { return top > mount.y + 0.0015 && abs(x - mount.x) > 0.026 }
            return top > mount.y + 0.007
        }
        var kept: [UInt32] = []
        var subs: [Submesh] = []
        var folded = 0
        for sub in model.submeshes {
            let start = kept.count
            var t = sub.indexStart
            while t + 2 < sub.indexStart + sub.indexCount {
                let a = indices[t], b = indices[t + 1], c = indices[t + 2]
                if sight(point(a), point(b), point(c)) {
                    folded += 1
                } else {
                    kept.append(contentsOf: [a, b, c])
                }
                t += 3
            }
            subs.append(Submesh(indexStart: start, indexCount: kept.count - start, material: sub.material))
        }
        let made: Model
        if folded == 0 || kept.isEmpty {
            made = model
        } else {
            let ib = model.indexBuffer.device.makeBuffer(bytes: kept, length: kept.count * 4, options: .storageModeShared)!
            ib.label = model.name + " under a sight"
            made = Model(name: model.name + "@sight", vertexBuffer: model.vertexBuffer, indexBuffer: ib, submeshes: subs, bounds: model.bounds)
        }
        if ProcessInfo.processInfo.environment["SLIPSTREAM_IRONS"] != nil { print("\(w.name): \(folded) triangles of iron sights folded away") }
        foldedIrons[key] = made
        return made
    }
    private var foldedIrons: [ObjectIdentifier: Model] = [:]

    /// Each gun model cut for its magazine change (`magazineParts`, `PresenterReload.swift`), or nil where it can't be.
    var magazineSplits: [ObjectIdentifier: (body: Model, magazine: Model)?] = [:]

    /// A left hand closed in a shape, worked out once.
    func closedHand(_ shape: WeaponDef.HandShape) -> [(joint: Int, q: simd_quatf)] {
        let key = "\(shape.fingers)\(shape.index)"
        if let made = leftClosings[key] { return made }
        let made = closedHand("Left", shape: shape)
        leftClosings[key] = made
        return made
    }
    private var leftClosings: [String: [(joint: Int, q: simd_quatf)]] = [:]

    /// How the FAL is held for its magazine change, in first person: moved (right, up, back) and turned (muzzle up, top
    /// over to the right, muzzle round to the left), side on, so its magazine and the well it goes into are in view.
    static let falReloadPose: [Float] = [-0.06, 0.035, 0.04, 0.12, 0.3, 0.7]

    /// Where the off hand takes the FAL's magazine: round the lower part of its front edge, like a fore grip, in weapon
    /// space, leaving its top and the well it goes into in sight.
    static let falMagazineGrip = float3(WeaponDef.falMagazinePivot.x - 0.014, -0.062, 0)

    /// The FAL's magazine change, from 0 (the reload starts) to 1: where the magazine is, as a move in weapon space,
    /// and how far the off hand has gone from the handguard to it. The hand goes to the magazine; the catch is pressed and
    /// the magazine rocked forward off its front lug and pulled down and away; the hand goes down out of sight to the
    /// pouch and comes back with a full one, tipped nose up; its front lug is hooked into the front of the well, and it
    /// is rocked back until it clicks; the hand goes back under the handguard.
    static func falReload(_ t: Float) -> (magazine: float4x4, hand: Float) {
        let pivot = WeaponDef.falMagazinePivot
        var angle: Float = 0
        var shift = float3.zero
        // Out: rocked forward about the lug, then down and away to the left.
        let rock = smoothstep(0.13, 0.22, t)
        let drop = smoothstep(0.2, 0.36, t)
        // In: up from below already tipped, hooked on, then rocked home.
        let rise = smoothstep(0.5, 0.66, t)
        let hook = smoothstep(0.64, 0.73, t)
        let home = smoothstep(0.74, 0.83, t)
        if t < 0.43 {
            angle = 0.36 * rock + 0.5 * drop
            shift = float3(0.02, -0.32, -0.16) * drop * drop + float3(0.008, -0.012, 0) * rock
        } else {
            angle = 0.38 * (1 - home) + 0.45 * (1 - rise)
            shift = float3(0.012, -0.022, -0.004) * (1 - hook) + float3(0.03, -0.3, -0.14) * (1 - rise) * (1 - rise)
        }
        let m = float4x4(translation: pivot + shift) * float4x4(rotationZ: angle) * float4x4(translation: -pivot)
        let hand = smoothstep(0.03, 0.13, t) * (1 - smoothstep(0.84, 0.95, t))
        return (m, hand)
    }

    /// Where the gunsmith's marks go on a gun, in weapon space: the sight on its rail, the barrel along the handguard,
    /// and the magazine and the stock (a handgun's grip) found in the gun's own shape.
    func gunsmithPoint(_ part: GunPart, kind: WeaponKind, mods: GunMods) -> float3 {
        let w = WeaponDef.def(kind)
        switch part {
        case .sight:
            if let m = w.opticMount(for: mods.sight), let o = mods.sight.optic(on: w) { return m + float3(0, o.height, 0) }
            return w.opticMount.map { $0 + float3(0, 0.012, 0) } ?? w.aim.sight
        case .barrel:
            return float3(w.support.x + (w.muzzle.x - w.support.x) * 0.55, w.muzzle.y, 0)
        case .magazine, .stock:
            if gunsmithShapes[kind] == nil {
                let t = Presenter.weaponTriangles(w, models: renderer.models)
                // The middle of a part: the median of its points each way, which a stray far point doesn't move.
                func middle(_ keep: (float3) -> Bool) -> float3? {
                    let kept = t.filter(keep)
                    guard !kept.isEmpty else { return nil }
                    let xs = kept.map(\.x).sorted(), ys = kept.map(\.y).sorted()
                    return float3(xs[xs.count / 2], ys[ys.count / 2], 0)
                }
                let bottom = t.map(\.y).min() ?? -0.1
                let magazine: float3?, stock: float3?
                if w.isHandgun {
                    magazine = middle { $0.y < bottom + 0.022 }
                    stock = middle { $0.x < 0.02 && $0.y > bottom + 0.035 && $0.y < -0.01 }
                } else {
                    magazine = middle { $0.x > 0.0 && $0.x < 0.32 && $0.y < -0.04 }
                    stock = middle { $0.x < -0.14 }
                }
                gunsmithShapes[kind] = (magazine ?? float3(0.1, -0.08, 0), stock ?? float3(-0.25, 0.03, 0))
            }
            let shape = gunsmithShapes[kind]!
            return part == .magazine ? shape.magazine : shape.stock
        case .underbarrel:
            if let m = w.launcherMount { return w.mountMatrix(m).transformPoint(WeaponDef.launcherHold) }
            return float3(w.support.x + 0.05, w.support.y - 0.06, 0)
        case .light:
            if let m = w.lightMount { return w.mountMatrix(m).transformPoint(w.lightLens * 0.5) }
            return float3(w.support.x, w.support.y, 0.03)
        }
    }
    private var gunsmithShapes: [WeaponKind: (magazine: float3, stock: float3)] = [:]

    /// Where a showcase puts a point of a gun's weapon space in its picture, 0 to 1 across and down.
    func showcasePoint(_ kind: WeaponKind, turn: Float, _ p: float3) -> float2 {
        let w = WeaponDef.def(kind)
        let model = weaponModels[kind.rawValue]
        let clip = Renderer.showcaseViewProj * showcaseMatrix(w, model, turn: turn) * w.align.inverse * float4(p, 1)
        let ndc = float2(clip.x, clip.y) / clip.w
        return float2(ndc.x * 0.5 + 0.5, 0.5 - ndc.y * 0.5)
    }

    /// Puts any model at the origin, turned about the upright and tipped toward the camera a little so a flat thing (a
    /// plate) shows its face, as large as fits a showcase's picture.
    static func showcaseFit(_ model: Model, turn: Float) -> float4x4 {
        let r = float4x4(rotationX: 0.42) * float4x4(rotationY: turn)
        var low = float3(repeating: .greatestFiniteMagnitude), high = -low
        for x in [model.bounds.min.x, model.bounds.max.x] {
            for y in [model.bounds.min.y, model.bounds.max.y] {
                for z in [model.bounds.min.z, model.bounds.max.z] {
                    let p = r.transformPoint(float3(x, y, z))
                    low = simd_min(low, p)
                    high = simd_max(high, p)
                }
            }
        }
        let size = high - low
        let scale = Swift.min(0.9 / Swift.max(size.x, 0.001), 0.46 / Swift.max(size.y, 0.001))
        return float4x4(scale: float3(repeating: scale)) * float4x4(translation: -(low + high) * 0.5) * r
    }

    /// Puts a gun at the origin, about one unit long with its muzzle to the right, turned about the upright.
    private func showcaseMatrix(_ w: WeaponDef, _ model: Model, turn: Float) -> float4x4 {
        var low = float3(repeating: .greatestFiniteMagnitude), high = -low
        for x in [model.bounds.min.x, model.bounds.max.x] {
            for y in [model.bounds.min.y, model.bounds.max.y] {
                for z in [model.bounds.min.z, model.bounds.max.z] {
                    let p = w.align.transformPoint(float3(x, y, z))
                    low = simd_min(low, p)
                    high = simd_max(high, p)
                }
            }
        }
        let size = high - low
        // Long guns fill the width; a pistol is as tall as it is long, and is fitted by its height.
        let scale = 1 / Swift.max(size.x, size.y * 2.1, 0.001)
        return float4x4(rotationY: turn) * float4x4(scale: float3(repeating: scale)) * float4x4(translation: -(low + high) * 0.5) * w.align
    }

    /// A made character's longer hair, simulated 120 times a second as a chain of points (`HairChain`). Each point keeps
    /// going as it was going, less its damping (judged against the head, so running steadily doesn't drag it), falls
    /// under gravity, is pushed back by the air the faster the head moves, springs back toward the shape it was styled
    /// in (firmly near the roots, loosely at the ends), stays out of the head, neck, shoulders and upper back, and keeps
    /// its length. Every machine works this out from how the soldier moves; nothing is sent. Returns the chain for the
    /// shaders (`SkinItem.hairChain`).
    private func swingHair(_ s: Soldier, _ hc: HairChain, root: float4x4, dt: Float) -> [float4]? {
        let n = hc.points.count
        guard n == Int(HAIR_SEGMENTS) + 1, s.anim.palette.count == rig.jointCount else { return nil }
        let palette = s.anim.palette
        // Where the chain is styled to be on the body as posed now: in the skeleton's space, and in the world.
        let restM = (0..<n).map { palette[hc.joints[$0]].transformPoint(hc.points[$0]) }
        let restW = restM.map { root.transformPoint($0) }
        var pos = s.anim.hairPos, prev = s.anim.hairPrev
        let lastHeld = s.anim.hairHeld ?? restW[0]
        // Just appeared, or moved further than anyone runs in a frame: hang as styled.
        if pos.count != n || length(restW[0] - lastHeld) > 1.5 || length(pos[n - 1] - restW[n - 1]) > 2 {
            pos = restW
            prev = restW
        }
        if dt > 0 {
            // What the hair stays out of, as styled: each ball shrunk to leave the styled hair just outside it.
            let bodies: [(joint: Int, at: float3, radius: Float)] = [
                (rig.head, rig.bindGlobal[rig.head].translation + float3(0, 0.085, 0), 0.105),
                (rig.neck, rig.bindGlobal[rig.neck].translation, 0.065),
                (rig.lArm, rig.bindGlobal[rig.lArm].translation, 0.075),
                (rig.rArm, rig.bindGlobal[rig.rArm].translation, 0.075),
            ]
            var balls: [(float3, Float)] = []
            for b in bodies {
                var r = b.radius
                for k in 1..<n { r = Swift.min(r, length(hc.points[k] - b.at) - 0.012) }
                guard r > 0.02 else { continue }
                balls.append((root.transformPoint(palette[b.joint].transformPoint(b.at)), r))
            }
            // The back of the body and kit, as posed: from the world to its own bind space and back.
            let backToWorld = hc.back.map { root * palette[$0.joint] }
            let worldToBack = backToWorld?.inverse
            let lengths = (1..<n).map { length(hc.points[$0] - hc.points[$0 - 1]) }
            let steps = Swift.max(1, Swift.min(16, Int((dt * 120).rounded())))
            let h = dt / Float(steps)
            let headStep = (restW[0] - lastHeld) / Float(steps)
            let gravity = float3(0, -9.81, 0) * h * h
            let air = float3(headStep.x, 0, headStep.z) * -hc.airPush
            for step in 1...steps {
                // The head's way through this frame, a step at a time.
                let carried = lastHeld + (restW[0] - lastHeld) * (Float(step) / Float(steps)) - restW[0]
                pos[0] = restW[0] + carried
                for k in 1..<n {
                    let moved = pos[k] - prev[k]
                    prev[k] = pos[k]
                    pos[k] += headStep + (moved - headStep) * (1 - hc.damping) + gravity + air
                    let spring = hc.springRoot + (hc.springEnd - hc.springRoot) * Float(k - 1) / Float(n - 2)
                    pos[k] += (pos[k - 1] + (restW[k] - restW[k - 1]) - pos[k]) * spring
                    // What pushes it out of the body takes its speed into the body with it, as friction would, rather
                    // than flinging it off.
                    for (at, r) in balls {
                        let d = pos[k] - (at + carried)
                        let len = length(d)
                        if len < r && len > 1e-5 {
                            let out = at + carried + d * (r / len)
                            prev[k] += (out - pos[k]) * 0.9
                            pos[k] = out
                        }
                    }
                    let link = pos[k] - pos[k - 1]
                    let len = length(link)
                    if len > 1e-5 { pos[k] = pos[k - 1] + link * (lengths[k - 1] / len) }
                    // Over the back and the pack, never through them: anything in the body is put back out the
                    // nearer way, behind it or up onto it, so hair lies on the top of the pack as well as down its back.
                    if let back = hc.back, let toBack = worldToBack, let fromBack = backToWorld {
                        var q = toBack.transformPoint(pos[k] - carried)
                        let margin: Float = 0.018
                        if let surface = back.at(y: q.y, z: q.z), q.x > surface - margin, q.x < surface + 0.35 {
                            var up: Float = 0
                            while up < 0.1 {
                                up += 0.004
                                guard let above = back.at(y: q.y + up, z: q.z), above - margin < q.x else { break }
                            }
                            if up < q.x - (surface - margin) { q.y += up } else { q.x = surface - margin }
                            let out = fromBack.transformPoint(q) + carried
                            prev[k] += (out - pos[k]) * 0.9
                            pos[k] = out
                        }
                    }
                }
            }
        }
        s.anim.hairPos = pos
        s.anim.hairPrev = prev
        s.anim.hairHeld = restW[0]
        // Each segment for the shaders: where it starts styled, where it is, and how it has turned.
        let toModel = root.rigidInverse
        let nowM = pos.map { toModel.transformPoint($0) }
        var out: [float4] = []
        for i in 0..<(n - 1) {
            let from = restM[i + 1] - restM[i], to = nowM[i + 1] - nowM[i]
            let turn = length(from) > 1e-5 && length(to) > 1e-5 ? simd_quatf(from: normalize(from), to: normalize(to)) : simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
            out += [float4(restM[i], 0), float4(nowM[i], 0), turn.vector]
        }
        return out
    }

    func rootMatrix(_ s: Soldier) -> float4x4 {
        if s.mechID != nil, let at = boardingRoots[s.id] { return at }
        if let at = s.anim.drawnPos { return float4x4(translation: at) * float4x4(rotationY: s.anim.drawnYaw + .pi / 2) }
        // (The katana's spin turns the whole body round under the blade.)
        let spin = s.kit.suit ? s.katana.spinTurn : 0
        let root = float4x4(translation: s.pos) * float4x4(rotationY: s.yaw + .pi / 2 + spin)
        // A brute stands bigger than the rest (`ZombieLook.scale`).
        if let k = s.zombieLook?.scale, k != 1 { return root * float4x4(scale: float3(repeating: k)) }
        return root
    }

    /// On the host, someone playing from another machine moves a command at a time: at their frame rate, not this
    /// screen's, so at 60 a second on a screen drawing 120, or less evenly than that. Their body is drawn carried
    /// along at the speed they are going and drawn back toward where they really are, which is never more than a
    /// step away. Where they really are is still what is shot at.
    private func followRemote(_ s: Soldier, dt: Float) {
        guard game.role == .host, s.remoteControlled, s.alive, dt > 0 else {
            s.anim.drawnPos = nil
            return
        }
        guard var at = s.anim.drawnPos, length(at - s.pos) < 1.5 else {
            s.anim.drawnPos = s.pos
            s.anim.drawnYaw = s.yaw
            s.anim.drawnPitch = s.pitch
            return
        }
        at += float3(s.vel.x, 0, s.vel.z) * dt
        let along = 1 - exp(-dt * 18), up = 1 - exp(-dt * 40), turn = 1 - exp(-dt * 45)
        at.x += (s.pos.x - at.x) * along
        at.z += (s.pos.z - at.z) * along
        at.y += (s.pos.y - at.y) * up
        s.anim.drawnPos = at
        s.anim.drawnYaw = wrapAngle(s.anim.drawnYaw + wrapAngle(s.yaw - s.anim.drawnYaw) * turn)
        s.anim.drawnPitch += (s.pitch - s.anim.drawnPitch) * turn
    }

    /// Between the eyes in the bind pose, in the soldier's own space (x forward, y up): the skull's middle is at
    /// (0.03, 1.68, 0).
    static let eyesInBind = float3(0.1, 1.7, 0)

    /// Where a soldier's eyes are as their body is drawn, which way they look and which way is up for them: the view
    /// from inside a head that is falling.
    private func fallenEyes(_ s: Soldier) -> (eye: float3, forward: float3, up: float3)? {
        guard s.anim.globals.count > rig.head else { return nil }
        let head = rootMatrix(s) * (s.anim.globals[rig.head] * rig.invBind[rig.head])
        let eye = head.transformPoint(Presenter.eyesInBind)
        let ahead = head.transformPoint(Presenter.eyesInBind + float3(1, 0, 0)) - eye
        let above = head.transformPoint(Presenter.eyesInBind + float3(0, 1, 0)) - eye
        guard length(ahead) > 0.01, length(above) > 0.01 else { return nil }
        return (eye, normalize(ahead), normalize(above))
    }

    // MARK: highlight cards

    /// A stand-in for each character on the cards, kept away from the match so it can stand still and breathe.
    private var portraitSoldiers: [String: Soldier] = [:]
    private var portraitTime: Float = 0

    /// `sad` is for the worst card: looking at the floor with the gun hanging down, turned a little further away.
    private func portraitSoldier(_ id: String, outfit: String, sad: Bool) -> Soldier? {
        if let s = portraitSoldiers[id] { return s }
        let s: Soldier
        if let look = CharacterLook(id: outfit) {
            let sid = Presenter.lookCardIDBase + lookSoldiers.count
            lookSoldiers[sid] = outfit
            s = Soldier(id: sid, name: "You", team: look.team, isPlayer: false)
        } else {
            guard let index = CharacterRoster.all.firstIndex(where: { $0.id == outfit }) else { return nil }
            let c = CharacterRoster.all[index]
            s = Soldier(id: Presenter.lineUpIDBase + index, name: c.name, team: c.team, isPlayer: false)
        }
        s.give(WeaponDef.teamRifle(s.team))
        s.slot = 0
        s.drawT = 0
        s.pos = .zero
        s.yaw = .pi + (sad ? 0.75 : 0.5)
        s.pitch = sad ? Presenter.sadPitch : 0
        // Settle into the stance before anyone sees it.
        for _ in 0..<30 { updatePose(s, dt: 1 / 30) }
        portraitSoldiers[id] = s
        return s
    }

    static let sadPitch: Float = -0.75

    private func addPortraits(_ f: RenderFrame, dt: Float) {
        guard !staged, !showMenuCamera, game.highlightAge != nil else { return }
        portraitTime += dt
        // Only the cards on the screen: the best, then at the end of a match the worst on its own.
        let shown = game.worstAge == nil ? game.bestCards : game.worstCard.map { [$0] } ?? []
        var done = Set<String>()
        for h in shown {
            let id = game.portraitID(of: h)
            let sad = h.kind == .worstKD
            guard done.insert(id).inserted, let s = portraitSoldier(id, outfit: game.portraitOutfit(of: h), sad: sad) else { continue }
            // Breathing, and for the worst card more slowly.
            s.yaw = .pi + (sad ? 0.75 : 0.5) + sin(portraitTime * (sad ? 0.35 : 0.7) + Float(s.id)) * 0.09
            updatePose(s, dt: dt)
            let root = rootMatrix(s)
            let baked = float4(0.03, 0.03, 0.03, 1)
            let gun = s.heldWeapon
            let gunMatrix = root * gunModelSpace(s, globals: s.anim.globals) * gun.align
            let color = sad ? float4(0.3, 0.4, 0.58, 1) : s.team.color
            f.portraits.append(PortraitRequest(
                id: id,
                skin: SkinItem(matrix: root, palette: s.anim.palette, outfit: outfit(for: s), baked: baked, dualQuaternion: true),
                gun: DrawItem(model: weaponModels[gun.kind.rawValue], matrix: gunMatrix, baked: baked),
                rim: float3(color.x, color.y, color.z),
                light: sad ? 0.55 : 1))
        }
    }

    // MARK: spectating

    /// In a royale the dead watch only the squad they follow (`RoyaleSpectate.swift`): no free camera.
    var freeCameraAllowed: Bool { game.mode != .royale }

    /// The view the dead get: the one chosen, but third person where it is the free camera and that isn't allowed.
    var spectateView: SpectateMode { spectateMode == .free && !freeCameraAllowed ? .thirdPerson : spectateMode }

    /// What the view key goes to from here, past the free camera where it isn't allowed.
    private var nextSpectateView: SpectateMode {
        let next = spectateView.next
        return next == .free && !freeCameraAllowed ? next.next : next
    }

    /// Living teammates, or anyone still alive if the whole team is down. In a royale, by squad and not the colour
    /// anyone wears: the living of their own squad, then of the squad that wiped it out, and so on down the line.
    private var teammatesFirst: [Soldier] {
        if game.mode == .royale { return game.royaleWatchable(for: game.player.squad, near: spectated?.pos ?? game.player.pos) }
        let team = game.player.team
        let mates = game.soldiers.filter { $0.alive && $0.team == team }
        return mates.isEmpty ? game.soldiers.filter { $0.alive } : mates
    }

    /// Who the next and previous keys go through. Against bots that carries on to the other team once it has been
    /// through the teammates, so there's always someone to switch to. Online a dead player could tell their team what
    /// they see, so it stays with teammates while any are alive. In a royale it never leaves the squad being followed.
    private var spectateCandidates: [Soldier] {
        let first = teammatesFirst
        guard game.role == .offline, game.mode != .royale else { return first }
        return first + game.soldiers.filter { s in s.alive && !s.npc && !first.contains { $0 === s } }
    }

    /// Moves to the next or previous person to watch, cutting short the look at the player's own body.
    func spectateNext(_ step: Int = 1) {
        let list = spectateCandidates
        guard !list.isEmpty else { return }
        if let current = list.firstIndex(where: { $0 === spectated }) {
            spectated = list[(current + step + list.count) % list.count]
        } else {
            spectated = step > 0 ? list.first : list.last
        }
        deathCamT = Swift.max(deathCamT, Presenter.deathOrbitTime)
    }

    /// Changes how the dead watch. It doesn't cut the fall short: the new view is what comes after it. In a royale it
    /// goes between first and third person.
    func cycleSpectateMode() {
        spectateMode = nextSpectateView
    }

    /// The player has just died and is still looking out of their own eyes as they fall. Nothing they press moves
    /// the view on until that is over: they are usually mid-click when they die.
    var falling: Bool {
        !game.player.alive && !staged && !showMenuCamera && deathCamT < Presenter.deathOrbitTime
    }

    /// Ends the fall at once, for tests that go straight to spectating.
    func endFall() {
        deathCamT = Swift.max(deathCamT, Presenter.deathOrbitTime)
    }

    /// `look` is yaw and pitch to add; `move` is right, up and forward, each from -1 to 1. It goes through walls.
    func flyFreeCamera(look: float2, move: float3, fast: Bool, dt: Float) {
        guard freeCameraPlaced else { return }
        freeYaw = wrapAngle(freeYaw + look.x)
        freePitch = simd_clamp(freePitch + look.y, -1.5, 1.5)
        let forward = viewForward(yaw: freeYaw, pitch: freePitch)
        let right = float3(cos(freeYaw), 0, -sin(freeYaw))
        freeEye += (right * move.x + float3(0, 1, 0) * move.y + forward * move.z) * (fast ? 24 : 10) * dt
        let area = game.map.playArea
        freeEye.x = simd_clamp(freeEye.x, area.min.x - 15, area.max.x + 15)
        freeEye.y = simd_clamp(freeEye.y, 0.3, 45)
        freeEye.z = simd_clamp(freeEye.z, area.min.z - 15, area.max.z + 15)
    }

    /// Who to watch this frame. When someone being watched dies, it moves to whoever is closest to them. In a royale
    /// that is in the squad being followed, which is the next one down the line once theirs is out.
    private func spectateSubject() -> Soldier? {
        let allowed = teammatesFirst
        if let s = spectated, s.alive, game.soldiers.contains(where: { $0 === s }),
           game.mode != .royale || allowed.contains(where: { $0 === s }) { return s }
        let from = spectated?.pos ?? game.player.pos
        spectated = allowed.min { length_squared($0.pos - from) < length_squared($1.pos - from) }
        return spectated
    }

    private func updateLightProbe(_ s: Soldier, dt: Float) {
        s.lightTimer -= dt
        guard s.lightTimer <= 0 else { return }
        s.lightTimer = 0.2 + Float(s.id) * 0.01
        let p = s.pos + float3(0, 1.9, 0)
        let vis = game.world.skyVisibility(at: p, samples: lightSamples)
        var lamp = float3.zero
        let fixtures = game.map.lampFixtures
        for (k, l) in game.map.lamps.enumerated() where !game.map.nightLit {
            let d = length(l.position - p)
            if d < l.radius && game.world.lampReaches(p, l, fixture: k < fixtures.count ? fixtures[k] : nil) {
                let f = saturate(1 - d / l.radius)
                lamp += l.color * f * f * 0.55
            }
        }
        s.skyVis = vis * 0.9 + 0.05
        s.lampLight = lamp
    }

    // MARK: frame

    /// What the weather draws besides its light: rain, lightning, the street lights at night.
    let weather = WeatherFX()

    func buildFrame(_ f: RenderFrame, dt: Float, cameraSoldierOverride: Soldier? = nil) {
        f.reset()
        f.time = game.time
        f.items.append(contentsOf: staticItems)
        addPortraits(f, dt: dt)

        let player = game.player!
        var viewer: Soldier? = player
        // The mech whose pilot the view is with (theirs, or one being watched): `viewer` is nil for it.
        var cockpit: Mech?
        var firstPerson = player.alive
        if let c = cameraSoldierOverride { viewer = c; firstPerson = c.alive }

        if showLineUp && !lineUpPosesManual { updateLineUp(dt: dt) }
        if squadShowcase != nil { updateShowcase(dt: dt) }
        var creating: [Soldier]?
        if creatorLook != nil, let c = creatorSoldier {
            c.pos = lineUpOrigin + (creatorStroll?.offset ?? .zero)
            c.vel = creatorStroll?.vel ?? .zero
            c.yaw = damp(c.yaw, .pi + creatorTurn, 8, dt)
            creatorZoomShown = damp(creatorZoomShown, creatorZoom, 5, dt)
            creating = [c]
        }
        let shownSoldiers = creating ?? squadShowcase ?? (showLineUp ? lineUpSoldiers : game.soldiers.filter { !$0.kit.aboard && !zombieHidden($0) && !game.gruntBenched($0) } + emptySuitStands())
        for s in shownSoldiers {
            followRemote(s, dt: dt)
            updatePose(s, dt: dt)
            updateLightProbe(s, dt: dt)
        }

        // Camera ------------------------------------------------------------------------
        hiddenMech = nil
        glassHidden = nil
        headless = nil
        if player.alive && player.mechID == nil { lastFootEye = player.viewEye }
        // Pilots being lifted in, drawn where they are: walking up, in its hand, stepping over the sill.
        boardingRoots.removeAll(keepingCapacity: true)
        for m in game.mechs where Game.boarding(m) {
            guard let id = m.pilot, let s = game.soldiers.first(where: { $0.id == id }) else { continue }
            let from = s === player && boardFrom?.mech == m.id ? boardFrom?.eye : nil
            let b = game.boardingState(m, game.pose(of: m, boarding: false), from: from).boarding
            if let feet = b.feet {
                boardingRoots[id] = float4x4(translation: feet) * float4x4(rotationY: b.bodyYaw + .pi / 2)
            }
            if m.isSeeker { s.crouch = b.crouch }
        }
        var watching: Soldier?
        if player.alive {
            deathCamT = 0
            spectated = nil
            freeCameraPlaced = false
        } else if cameraSoldierOverride == nil && !staged && !showMenuCamera {
            deathCamT += dt
            let orbiting = deathCamT < Presenter.deathOrbitTime
            if spectateView != .free {
                let s = spectateSubject()
                watching = orbiting ? nil : s
                if spectateView == .firstPerson, let s = watching {
                    viewer = s
                    firstPerson = true
                }
            }
        }
        spectateStatus = SpectateStatus(mode: spectateView, subject: watching, canSwitch: !player.alive && spectateCandidates.count > 1,
                                        next: nextSpectateView, falling: falling && cameraSoldierOverride == nil)
        var eye: float3
        var yaw: Float
        var pitch: Float
        var roll: Float = 0
        /// Looking out of the player's own head as they fall: their body is not drawn, as in life.
        var ownEyes = false
        var targetFov = fieldOfView
        if let c = directedCamera {
            eye = c.eye
            let d = normalize(c.target - c.eye)
            yaw = atan2(-d.x, -d.z)
            pitch = asin(simd_clamp(d.y, -0.999, 0.999))
            roll = c.roll
            targetFov = c.fov
            scopeFov = c.fov
            firstPerson = false
            viewer = nil
        } else if creating != nil {
            // From the whole of them, a little off to the side so the creator's controls leave them in view, to their
            // face filling the middle of the picture.
            let z = smoothstep(0, 1, creatorZoomShown)
            let side: Float = creatorCentered ? 0 : 1
            let far = float3(-0.42 * side, 1.02, 3.05), near = float3(-0.17 * side, 1.55, 1.02)
            eye = lineUpOrigin + (creatorStroll?.offset ?? .zero) + simd_mix(far, near, float3(repeating: z))
            yaw = (0.05 * (1 - z) - 0.06 * z) * side
            pitch = -0.04 * (1 - z) + 0.0 * z
            targetFov = 42 - 16 * z
            scopeFov = targetFov
            firstPerson = false
            viewer = nil
        } else if let mechs = mechShow, !mechs.isEmpty {
            // From low down, looking up at them: the ground they stand on just over the names.
            let far = mechShowDistance
            let middle = 0.25 * 2 * far * Presenter.showcaseTanHalfFov
            eye = showcaseOrigin + float3(0, 3.5, far)
            eye.y = Swift.max(eye.y, game.world.groundHeight(at: eye + float3(0, 3, 0)) + 1.5)
            yaw = 0
            pitch = atan2(showcaseOrigin.y + middle - eye.y, far)
            targetFov = 2 * atan(Presenter.showcaseTanHalfFov) * 180 / .pi
            scopeFov = targetFov
            firstPerson = false
            viewer = nil
        } else if squadShowcase != nil {
            eye = showcaseOrigin + float3(0, 1.3, Presenter.showcaseDistance)
            yaw = 0
            pitch = -0.1
            targetFov = 2 * atan(Presenter.showcaseTanHalfFov) * 180 / .pi
            scopeFov = targetFov
            firstPerson = false
            viewer = nil
        } else if showLineUp {
            eye = lineUpOrigin + float3(0, 1.35, Presenter.lineUpDistance)
            yaw = 0
            pitch = -0.11
            targetFov = 2 * atan(lineUpTanHalfFov) * 180 / .pi
            scopeFov = targetFov
            firstPerson = false
            viewer = nil
        } else if showMenuCamera {
            menuOrbit += dt * 0.05
            let c = game.map.menuCenter
            let radius = game.map.menuRadius
            eye = c + float3(cos(menuOrbit) * radius, game.map.menuHeight, sin(menuOrbit) * radius)
            let to = normalize(c + float3(0, 1, 0) - eye)
            yaw = atan2(-to.x, -to.z)
            pitch = asin(to.y)
            firstPerson = false
            viewer = nil
        } else if let pilot = cameraSoldierOverride == nil ? (player.alive ? player : watching) : nil, pilot.alive,
                  let m = game.mech(piloting: pilot) {
            // Piloting a mech: from its cockpit, looking out through its visor (`MechBoarding.swift`), or on the way in, from
            // their own eyes as its crane lifts them. Watching someone who pilots one through their eyes is the same;
            // over their shoulder, from behind and above it, pulled in where something is in the way.
            let theirs = pilot === player || spectateView == .firstPerson
            cockpit = m
            let pilotYaw = pilot.anim.drawnPos == nil ? pilot.yaw : pilot.anim.drawnYaw
            let pilotPitch = pilot.anim.drawnPos == nil ? pilot.pitch : pilot.anim.drawnPitch
            let v = Mech.view(of: m, yaw: pilotYaw, pitch: pilotPitch)
            // Its weight: a little of the hips' rise and fall, a dip at each footfall, dropping back behind a dash, the
            // guns' kick.
            let feel = mechFeel(m, dt: dt)
            yaw = pilotYaw
            pitch = pilotPitch
            // Their own view from behind, if they chose it: not while being lifted in or out, nor through SYLVARA's
            // scope or down PHASM's sights, which are looked through from the seat.
            let behind = pilot === player && mechThirdPerson && !Game.boarding(m) && !(m.isSylvara && pilot.scoped)
                && !(m.isPhasm && m.phasm.ads > 0.01)
            if behind {
                boardFrom = nil
                let back = game.mechEyeBack(pivot: v.pivot, forward: v.forward, back: m.spec.viewBack + feel.back)
                eye = v.pivot - v.forward * back + float3(0, feel.up, 0)
                if back < m.spec.radius * 3, m.holds(eye, game.pose(of: m), margin: 0.3) { hiddenMech = m.id }
                if abs(feel.up) > 1e-4 || abs(feel.back) > 1e-4 {
                    let aim = v.pivot + v.forward * Swift.max(8, length(game.mechAim(m) - v.pivot))
                    pitch = asin(simd_clamp(normalize(aim - eye).y, -1, 1))
                }
                viewer = nil
            } else if theirs {
                var p = game.pose(of: m)
                var boarding: MechBoarding?
                if Game.boarding(m) {
                    if boardFrom?.mech != m.id { boardFrom = (m.id, pilot === player && !m.leaving ? lastFootEye : nil) }
                    let state = game.boardingState(m, game.pose(of: m, boarding: false), from: boardFrom?.eye)
                    p = state.pose
                    boarding = state.boarding
                } else if boardFrom?.mech == m.id {
                    boardFrom = nil
                }
                if let e = boarding?.eye {
                    eye = e
                } else {
                    // In the seat: the hull's sway is the eye's, and a little of the guns' kick.
                    eye = m.pilotEye(p) + float3(0, feel.up * 0.35, 0) - v.forward * (feel.back * 0.15)
                }
                // Inside the cab, they look through the visor's glass, not at it.
                if m.boardsByHand && (boarding?.eye == nil || m.embarkT > m.boardInsideAt) { glassHidden = m.id }
                // Their own body, walking up and in its hand, casts a shadow and no more.
                ownEyes = true
                viewer = pilot
            } else {
                let w = Mech.chaseView(of: m, yaw: pilotYaw, pitch: pilotPitch)
                // Pulled in where something drawn is behind, as close as it needs: never inside a building.
                let back = game.mechEyeBack(pivot: w.pivot, forward: w.forward,
                                            back: length(w.eye - w.pivot) * Presenter.watchedMechPullBack + feel.back)
                eye = w.pivot - w.forward * back + float3(0, feel.up, 0)
                // Pulled right in (a wall behind it and one at its shoulder), inside its own hull: the hull isn't drawn.
                if back < m.spec.radius * 3, m.holds(eye, game.pose(of: m), margin: 0.3) { hiddenMech = m.id }
                if abs(feel.up) > 1e-4 || abs(feel.back) > 1e-4 {
                    let aim = w.pivot + w.forward * Swift.max(8, length(game.mechAim(m) - w.pivot))
                    pitch = asin(simd_clamp(normalize(aim - eye).y, -1, 1))
                }
                viewer = nil
            }
            // (No hands of their own held up in front of them: they're at the sticks.)
            firstPerson = false
            speedFov = damp(speedFov, saturate((m.speed - 9) / 20) * 8, 5, dt)
            // From the seat, wider: the cab's glass wraps round the pilot, and a narrow view out of it felt like a tube.
            if theirs && !behind { targetFov = Swift.min(100, targetFov + Presenter.cockpitWiden) }
            targetFov += speedFov
            // SYLVARA's scope (the sights key): four times closer, from its eyepiece, looking straight at where the shot
            // would land, so the middle of the reticle is the shot; SYLVARA itself out of the way.
            if m.isSylvara && pilot.scoped && theirs {
                targetFov = 2 * atan(tan(targetFov * .pi / 360) / Mech.sylvaraZoom) * 180 / .pi
                let p = game.pose(of: m)
                eye = p.armR.transformPoint(Mech.sylvaraScopeEye)
                let d = normalize(game.sylvaraTrace(m, p).point - eye + float3(0, 1e-4, 0))
                yaw = atan2(-d.x, -d.z)
                pitch = asin(simd_clamp(d.y, -1, 1))
                hiddenMech = m.id
            }
            // PHASM's sights: the revolver comes up before the cab's glass, its rear sight just under its pilot's eye on
            // the line of the aim; they lean in a little, looking down the sights at where the shot will land (aimed,
            // exactly there), twice as close.
            if m.isPhasm && theirs && m.phasm.ads > 0.01 {
                let a = m.phasm.ads * m.phasm.ads * (3 - 2 * m.phasm.ads)
                let p = game.pose(of: m)
                if p.phasm != nil {
                    eye = eye + v.forward * (0.03 * Mech.size * a)
                    // Down the sights onto the mark (the gun is turned so their line meets it), the view climbing with
                    // the muzzle as it kicks.
                    let d = normalize(v.pivot + v.forward * m.phasm.aimDist - eye + float3(0, 1e-4, 0))
                    let y2 = atan2(-d.x, -d.z), p2 = asin(simd_clamp(d.y, -1, 1)) + Mech.phasmFlip * m.phasm.kick * (1 - 0.5 * a)
                    yaw = pilotYaw + wrapAngle(y2 - pilotYaw) * a
                    pitch = pitch + (p2 - pitch) * a
                }
                let zoomed = 2 * atan(tan(targetFov * .pi / 360) / Mech.phasmZoom) * 180 / .pi
                targetFov += (zoomed - targetFov) * a
            }
        } else if let v = viewer, firstPerson, v.alive, v.kit.suit, !v.kit.aboard, v.mechID == nil,
                  v.suitHeld || (v === player && suitThirdPerson && !v.scoped) || !(v === player || spectateView == .firstPerson) {
            // In the anti-mech suit with the pair or the katana: through their own eyes, their own arms in front of them,
            // their head not drawn. (Any other gun is held as it is out of the suit, below.) Watched over their shoulder (a spectator's third person), from behind and up, further back the faster.
            let behind = v === player && suitThirdPerson && !v.scoped
            let theirs = !behind && (v === player || spectateView == .firstPerson)
            eye = suitCamera(v, dt: dt, ownEyes: theirs)
            if theirs { headless = v.id }
            // The sidearm's recoil climbs into the view, as from the hip out of the suit.
            if v !== recoilViewer || length(v.recoil - shownRecoil) > 0.3 { shownRecoil = v.recoil }
            recoilViewer = v
            shownRecoil += (v.recoil - shownRecoil) * (1 - exp(-dt / Game.kickTime))
            yaw = v.yaw + (theirs ? shownRecoil.x : 0)
            pitch = v.pitch + (theirs ? shownRecoil.y : 0)
            if theirs { easeSuitEye(v, eye: &eye, dt: dt) }
            if behind {
                // The camera is off to the side of their aim: turned onto what they are aiming at, so the crosshair
                // is on it.
                let d = normalize(suitAimPoint(v, dt: dt) - eye)
                yaw = atan2(-d.x, -d.z)
                pitch = asin(simd_clamp(d.y, -0.999, 0.999))
            }
            firstPerson = false
            adsPose = 0
            speedFov = damp(speedFov, saturate((length(v.vel) - 9) / 20) * 9 * speedFovScale, 5, dt)
            targetFov += speedFov
        } else if let v = viewer, firstPerson {
            // Watching through a remote player's eyes on the host goes by where they are drawn, like their body.
            eye = v.viewEye + ((v.anim.drawnPos ?? v.pos) - v.pos)
            // The hip's recoil climbs into the view over a few hundredths of a second, as an aimed kick does
            // (`Game.applyViewKick`), rather than jumping a step a shot.
            if v !== recoilViewer || length(v.recoil - shownRecoil) > 0.3 { shownRecoil = v.recoil }
            recoilViewer = v
            shownRecoil += (v.recoil - shownRecoil) * (1 - exp(-dt / Game.kickTime))
            yaw = (v.anim.drawnPos == nil ? v.yaw : v.anim.drawnYaw) + shownRecoil.x
            pitch = (v.anim.drawnPos == nil ? v.pitch : v.anim.drawnPitch) + shownRecoil.y
            // The eye eases up a step or onto a ledge rather than jumping, and follows exactly in the air and in big
            // moves (a teleport, a respawn).
            if let y = smoothEyeY, abs(eye.y - y) < 0.8, v.onGround || v.moveState == .slide {
                smoothEyeY = y + (eye.y - y) * (1 - exp(-18 * dt))
                eye.y = smoothEyeY!
            } else {
                smoothEyeY = eye.y
            }
            if v.kit.suit { easeSuitEye(v, eye: &eye, dt: dt) }
            // A wall kick tips the head away from the wall, and back.
            let k = v.motion.kickT
            if k < 0.6 {
                let env = k < 0.07 ? k / 0.07 : 1 - smoothstep(0.07, 0.6, k)
                roll += v.motion.kickSide * 0.055 * env
            }
            // A slide tips it a touch toward the way it is steered.
            roll -= slidePose * simd_clamp(dot(float2(v.vel.x, v.vel.z), float2(cos(v.yaw), -sin(v.yaw))) / 6, -1, 1) * 0.03
            // Speed opens the view a little, and a slide a little more.
            let fast = saturate((length(v.vel) - 5) / 12) * 6 + (v.moveState == .slide ? 3 : 0)
            speedFov = damp(speedFov, v.scoped ? 0 : fast * speedFovScale, 5, dt)
            targetFov += speedFov
            // Down the sights the view narrows a little as they come up; the marksman's scope has its own.
            let aim = v.aim
            let raised = v.scoped && v.reloadT <= 0 && v.drawT <= 0 && v.grenadeInHand == 0 && v.throwT <= 0 && !v.kit.downed
            adsPose = raised ? Swift.min(1, adsPose + dt / aim.time) : Swift.max(0, adsPose - dt / (aim.time * 0.8))
            if v.throughScope {
                // The rocket launcher's sight magnifies less: a mech fills it. The FAL's scope brings the view in six
                // times from whatever it is set to.
                if v.weapon.hasScope {
                    targetFov = v.weapon.kind == .rocketLauncher ? 34 : 17
                } else {
                    targetFov = 2 * atan(tan(targetFov * .pi / 360) / v.sight.magnification) * 180 / .pi
                }
            } else {
                // A 2x or 3x red dot brings the whole view in by just that much, the sight's frame still round the
                // middle of it as at 1x; iron sights and 1x sights narrow it a little.
                // (A scope's magnification is its own picture's: coming up to it, the view narrows as iron sights do.)
                let m: Float = v.sight.isScope ? 1 : v.sight.magnification
                let zoomed = m > 1 ? 2 * atan(tan(targetFov * .pi / 360) / m) * 180 / .pi : targetFov * aim.zoom
                targetFov = lerp(targetFov, zoomed, smoothstep(0, 1, adsPose))
            }
        } else if !player.alive && cameraSoldierOverride == nil && deathCamT < Presenter.deathOrbitTime, let fallen = fallenEyes(player) {
            // Just killed: the view stays in their head and goes down with it, turning and tipping as it does. They
            // have no say in it and no gun in front of them. It leaves where they were looking over a quarter of a
            // second, so the first thing seen is the lurch of being hit.
            let w = float3(repeating: smoothstep(0, 0.25, deathCamT))
            var forward = simd_mix(viewForward(yaw: player.yaw, pitch: player.pitch), fallen.forward, w)
            forward = length(forward) > 0.01 ? normalize(forward) : fallen.forward
            let up = simd_mix(float3(0, 1, 0), fallen.up, w)
            var at = simd_mix(player.viewEye, fallen.eye, w)
            // Not through a wall the body has fallen against, nor into the ground it lies on.
            let from = player.eye
            let reach = at - from
            let far = length(reach)
            if far > 0.01, let hit = game.world.raycast(origin: from, dir: reach / far, maxT: far + 0.15) {
                at = from + reach / far * Swift.max(hit.t - 0.15, 0)
            }
            at.y = Swift.max(at.y, game.world.groundHeight(at: at + float3(0, 0.5, 0)) + 0.12)
            eye = at
            pitch = asin(simd_clamp(forward.y, -0.985, 0.985))
            yaw = atan2(-forward.x, -forward.z)
            // How far the head is tipped over to one side, as the renderer takes it: a turn of its level "up" toward
            // the right, which looking up or down makes more of.
            let level = viewForward(yaw: yaw, pitch: pitch)
            let right = normalize(cross(level, float3(0, 1, 0)))
            let tilt = atan2(dot(up, right), dot(up, cross(right, level)))
            roll = atan2(sin(tilt) * cos(pitch), cos(tilt))
            viewer = player
            firstPerson = false
            ownEyes = true
        } else if !player.alive && spectateView == .free && cameraSoldierOverride == nil {
            if !freeCameraPlaced {
                freeEye = shownEye
                freeYaw = shownYaw
                freePitch = shownPitch
                freeCameraPlaced = true
            }
            eye = freeEye
            yaw = freeYaw
            pitch = freePitch
            viewer = nil
            firstPerson = false
        } else {
            // Dead, and done falling: watch someone over the shoulder, or the body from above if there is no one.
            let subject = watching ?? player
            let centre = (subject.anim.drawnPos ?? subject.pos) + float3(0, subject.alive ? 1.5 : 0.8, 0)
            let dir: float3
            if subject.alive {
                dir = viewForward(yaw: subject.yaw, pitch: Swift.max(subject.pitch - 0.22, -0.7))
            } else {
                let a = deathCamT * 0.55
                dir = normalize(float3(cos(a), -0.55, sin(a)))
            }
            let want: Float = subject.alive ? 3.2 : 3.6
            var d = want
            if let h = game.world.raycast(origin: centre, dir: -dir, maxT: want + 0.2) { d = Swift.max(h.t - 0.2, 0.3) }
            eye = centre - dir * d
            yaw = atan2(-dir.x, -dir.z)
            pitch = asin(dir.y)
            viewer = nil
            firstPerson = false
        }
        // Screen shake
        if game.shake > 0 && directedCamera == nil {
            let k = game.shake * 0.045
            yaw += sin(game.time * 47) * k
            pitch += cos(game.time * 39) * k
        }
        scopeFov = damp(scopeFov == 0 ? targetFov : scopeFov, targetFov, 22, dt)
        shownEye = eye
        shownYaw = yaw
        shownPitch = pitch
        f.eye = eye
        f.yaw = yaw
        f.pitch = pitch
        f.roll = roll
        f.fovY = scopeFov * .pi / 180
        f.vmFovY = Presenter.viewModelFov * .pi / 180
        // The barrels still standing, where they are now and as dented (`PresenterBarrels.swift`): once the camera is
        // placed, which a city's are culled by.
        addBarrels(f)
        for s in showcases {
            let w = WeaponDef.def(s.kind), model = weaponModel(s.kind, skin: s.skin)
            let at = showcaseMatrix(w, weaponModels[s.kind.rawValue], turn: s.turn)
            let baked = float4(0.04, 0.04, 0.04, 1)
            var items = [DrawItem(model: fitted(model, w, s.mods), matrix: at, baked: baked)]
            if let optic = opticItem(w, s.mods, at: at * w.align.inverse, baked: baked) { items.append(optic) }
            items += attachmentItems(w, s.mods, at: at * w.align.inverse, baked: baked)
            f.showcases.append(ShowcaseRequest(id: s.id, items: items))
        }
        for s in modelShowcases {
            // "name@finish": the model in one of its finishes (the locker's knife).
            let parts = s.model.split(separator: "@", maxSplits: 1).map(String.init)
            let model = parts.count == 2 ? renderer.models.model(parts[0], skin: parts[1]) : renderer.models.model(s.model)
            f.showcases.append(ShowcaseRequest(id: s.id, items: [DrawItem(model: model, matrix: Presenter.showcaseFit(model, turn: s.turn),
                                                                           baked: float4(0.04, 0.04, 0.04, 1))]))
        }
        for s in mechShowcases {
            f.showcases.append(ShowcaseRequest(id: s.id, items: mechShowcaseItems(s.kind, turn: s.turn, loadout: s.loadout, tide: s.tide)))
        }
        for s in suitShowcases {
            let worn = suitShowcase(turn: s.turn)
            f.showcases.append(ShowcaseRequest(id: s.id, items: worn.items, skins: worn.skins))
        }
        f.exposure = game.map.environment.exposure
        // The weather: rain, lightning and, at night, the street lights near the eye (`WeatherFX`).
        let bent = game.streetLights.bent
        weather.build(into: f, environment: game.map.environment, world: game.world, city: game.map.city, eye: f.eye, dt: dt) { k in
            guard let b = bent[Int32(k)] else { return true }
            return !b.out && b.flicker <= 0 && b.tilt < 0.1
        }

        addZombieLights(f)
        // Looking out of the void, there's nobody.
        let seer = directedCamera == nil ? cockpit ?? viewer?.mechID.flatMap(game.mech) : nil
        voidSeer = seer?.inVoid == true ? seer : nil
        voidLook += ((voidSeer != nil ? 1 : 0) - voidLook) * Swift.min(1, dt * (voidSeer != nil ? 9 : 5))
        if voidLook < 0.002 { voidLook = 0 }
        // Soldiers --------------------------------------------------------------------------
        // (In Mech Killstreak a pilot goes down with the mech: nobody's body lies by the wreck.)
        for s in shownSoldiers where (s.mechID == nil || boardingRoots[s.id] != nil) && (staged || s.alive || !game.killstreakMode) && voidSeer == nil {
            // Soldiers walk through each other, and in a crowd the camera ends up inside a teammate's head. Enemies stay
            // visible however close they are: nobody should get shot by someone they can't see.
            let onTopOfCamera = firstPerson && s.team == viewer?.team && length(float2(s.pos.x - eye.x, s.pos.z - eye.z)) < 0.75
            let isViewer = (firstPerson && (s === viewer || onTopOfCamera)) || (ownEyes && s === player)
            let root = rootMatrix(s)
            let baked = float4(s.lampLight.x, s.lampLight.y, s.lampLight.z, s.skyVis)
            // The viewer's own body only casts a shadow: the lightest version does. Through a scope a soldier is as
            // large as one that much nearer, and gets the version that one would.
            let zoom = tan(scopeFov * .pi / 360) / tan(Presenter.defaultFieldOfView * .pi / 360)
            let distance: Float? = staged ? lineUpDetail : isViewer ? .greatestFiniteMagnitude : length(s.pos - eye) * Swift.min(zoom, 1)
            var skin = SkinItem(matrix: root, palette: s.anim.palette, outfit: outfit(for: s, distance: distance),
                                baked: baked, visibleInScene: !isViewer, dualQuaternion: true)
            // The anti-mech suit: dark polished metal over the whole body, under its armour.
            skin.suit = s.kit.suit
            if s.kit.suit {
                skin.suitHides = suitLook.hides[suitLook.fitting(characterID(of: s))] ?? []
                skin.suitGlow = Presenter.suitGlow(s)
            }
            if let hc = skin.outfit.hairChain, let chain = swingHair(s, hc, root: root, dt: dt) { skin.hairChain = chain }
            // Looked out of from inside the suit's helmet: the head and all on it drawn shrunk to a point.
            if headless == s.id, s.anim.globals.count > rig.head {
                let at = float4(s.anim.globals[rig.head].translation, 1)
                for j in headJoints where j < skin.palette.count { skin.palette[j] = float4x4(columns: (.zero, .zero, .zero, at)) }
                skin.dualQuaternion = false
                skin.hairChain = []
            }
            // In a royale your squadmates have a faint teal outline, so you know them at a glance in a fight.
            if game.mode == .royale, let v = viewer, s !== v, s.squad == v.squad, s.alive {
                skin.rim = float4(0.018, 0.055, 0.05, 1)
            }
            skin.zombie = zombieDraw(s)
            // Who a digital sight picks out, seen through it: the living (the downed too), as foes or friends.
            if s.alive, let v = viewer, s !== v { skin.sightMark = game.isEnemy(s, v) ? 1 : 2 }
            f.skins.append(skin)
            readyFinishes(of: s)
            // (Not over the suit's helmet: it is tied to the head as it is without one.)
            if s.bandanas != 0, !s.kit.suit, Career.wears(s.bandanas, character: characterID(of: s)), s.anim.globals.count > rig.head, let band = bandana(for: s) {
                let head = root * (s.anim.globals[rig.head] * rig.invBind[rig.head])
                f.items.append(DrawItem(model: band.model, matrix: head * band.place, baked: baked, visibleInScene: !isViewer))
            }
            if s.kit.suit {
                addSuit(f, s, root: root, baked: baked, isViewer: isViewer, dt: dt)
            }
            // (The suit's pair and katana are drawn with it.)
            if s.alive && s.anim.skyW < 0.5 && s.anim.downW < 0.5 && s.zombie == nil && !s.suitHeld {
                let w = s.heldWeapon
                let gunMS = gunModelSpace(s, globals: s.anim.globals)
                // With only the knife there is no gun to draw; with the charge in hand, the charge in its place.
                let gunShown = !s.knifeInHand && !s.chargeInHand
                let held = inHand(s, w)
                let m = root * gunMS * held.align
                let mods = game.mods(of: s, firing: w)
                if gunShown {
                    let model = w.kind == .frag ? held.model : fitted(held.model, w, mods)
                    if let magazine = s.anim.body.magazine, let parts = cutMagazine(model, w) {
                        // Its magazine in the off hand, on its way out or in (`PresenterBody.swift`).
                        f.items.append(DrawItem(model: parts.body, matrix: m, baked: baked, visibleInScene: !isViewer))
                        f.items.append(DrawItem(model: parts.magazine, matrix: root * gunMS * magazine * held.align, baked: baked, visibleInScene: !isViewer))
                    } else {
                        f.items.append(DrawItem(model: model, matrix: m, baked: baked, visibleInScene: !isViewer))
                    }
                }
                if s.chargeInHand {
                    f.items.append(DrawItem(model: bombModel, matrix: root * gunMS * chargeInHandPlace(firstPerson: false), baked: baked, visibleInScene: !isViewer))
                }
                if gunShown, var optic = opticItem(w, mods, at: root * gunMS, baked: baked) {
                    optic.visibleInScene = !isViewer
                    f.items.append(optic)
                }
                if gunShown {
                    for var item in attachmentItems(w, mods, at: root * gunMS, baked: baked) {
                        item.visibleInScene = !isViewer
                        f.items.append(item)
                    }
                    // Your own are drawn with the view model.
                    if !isViewer { addGunLights(f, w, mods, at: root * gunMS, eye: s.eye, aim: s.forward, firstPerson: false) }
                }
                if let k = s.anim.knife {
                    f.items.append(DrawItem(model: knifeModel(s), matrix: root * k, baked: baked, visibleInScene: !isViewer))
                }
                if gunShown && s.anim.muzzleFlash > 0 && !isViewer {
                    let tip = (root * gunMS).transformPoint(w.muzzle)
                    addGunFlash(f, s, w, gun: root * gunMS, tip: tip)
                    f.lights.append(DynamicLight(position: tip, radius: 7, color: float3(9, 6, 3)))
                }
            }
        }

        // Guns on the ground. Lighting is sampled once per gun, the moment it lands.
        for w in game.worldWeapons {
            var light = worldWeaponLight[w.id]
            if light == nil {
                let vis = game.world.skyVisibility(at: w.pos + float3(0, 0.5, 0), samples: lightSamples)
                light = float4(0.08, 0.08, 0.08, vis * 0.9 + 0.05)
                worldWeaponLight[w.id] = light
            }
            let def = WeaponDef.def(w.kind)
            // A short drop as it lands, and it lies on its side.
            let fall = Swift.max(0, 1 - (game.time - w.bornAt) * 5)
            let lying = float4x4(translation: w.pos + float3(0, 0.045 + fall * fall * 0.7, 0)) * float4x4(rotationY: w.yaw) * float4x4(rotationX: .pi / 2)
            f.items.append(DrawItem(model: fitted(weaponModels[w.kind.rawValue], def, w.mods), matrix: lying * def.align, baked: light!))
            if let optic = opticItem(def, w.mods, at: lying, baked: light!) { f.items.append(optic) }
            f.items += attachmentItems(def, w.mods, at: lying, baked: light!)
        }
        if worldWeaponLight.count > Game.maxWorldWeapons * 2 { worldWeaponLight.removeAll() }

        // Grenades, tumbling until they stop.
        for g in game.thrownGrenades {
            let vis = game.world.skyVisibility(at: g.pos + float3(0, 0.3, 0), samples: lightSamples)
            if g.kind == .cluster || g.kind == .bomblet {
                addClusterGrenade(f, g, baked: float4(0.08, 0.08, 0.08, vis * 0.9 + 0.05))
                continue
            }
            let spin = float4x4(rotationX: g.spin * 2.3) * float4x4(rotationZ: g.spin * 1.4)
            // A flashbang is the long, slender one; a smoke the fat can.
            let (model, align) = g.kind == .flash ? (flashModel, Presenter.flashAlign) : g.kind == .smoke ? (smokeModel, Presenter.smokeAlign)
                : (weaponModels[WeaponKind.frag.rawValue], WeaponDef.frag.align)
            f.items.append(DrawItem(model: model, matrix: float4x4(translation: g.pos) * spin * align, baked: float4(0.08, 0.08, 0.08, vis * 0.9 + 0.05)))
        }
        addThrowPath(f)
        addSmokes(f)
        // Buildings coming down: the pieces in the air (`GameCollapse.swift`).
        f.debris = game.collapseDebrisVertices(rich: renderer.quality.step >= 3)
        f.looseProps = game.looseProps()

        // Charge ---------------------------------------------------------------------------
        if !staged && (game.bombPlanted || game.bombDropped) {
            let m = float4x4(translation: game.bombPos) * float4x4(rotationY: 0.5) * float4x4(scale: float3(repeating: 1.5))
            let vis = game.world.skyVisibility(at: game.bombPos + float3(0, 1.0, 0), samples: lightSamples)
            f.items.append(DrawItem(model: bombModel, matrix: m, baked: float4(0.2, 0.2, 0.2, vis * 0.9 + 0.05)))
            if game.bombPlanted {
                let blink = fmod(game.bombBeep, 0.6) > 0.3 ? Float(1) : 0.15
                let lp = game.bombPos + float3(0, 0.45, 0)
                let r = float3(view: yaw, axis: 0, pitch: pitch), u = float3(view: yaw, axis: 1, pitch: pitch)
                addFlash(to: &f.particles, at: lp, size: 0.14 + blink * 0.12, right: r, up: u, color: float4(5 * blink, 0.2, 0.1, 0))
                f.lights.append(DynamicLight(position: lp, radius: 2 + blink * 2, color: float3(2.5, 0.2, 0.1) * blink))
            }
        }

        // First-person weapon --------------------------------------------------------------
        if firstPerson, showViewModel, let v = viewer {
            addViewModel(f, soldier: v, dt: dt)
        }
        // Through a digital scope its screen is the whole view: the renderer picks out the people in it.
        if firstPerson, let v = viewer, v.throughScope, v.sight == .digitalScope {
            f.sightFullView = true
            f.sightOn = 1
        }

        // Effects
        let view = float4x4.lookAt(eye: eye, target: eye + viewForward(yaw: yaw, pitch: pitch), up: float3(0, 1, 0))
        let right = float3(view.columns.0.x, view.columns.1.x, view.columns.2.x)
        let up = float3(view.columns.0.y, view.columns.1.y, view.columns.2.y)
        game.effects.build(into: f, eye: eye, right: right, up: up)
        f.damage = saturate(player.hurtFlash) * 0.4 + (player.alive && player.health < 30 ? 0.12 + 0.05 * sin(game.time * 4) : 0)
        f.flash = game.shake > 0.9 ? float4(1, 0.9, 0.7, (game.shake - 0.9) * 1.8) : .zero
        // Blinded by a flashbang: white, for as long as it lasts, clearing over the last second or so. It is whoever's
        // eyes the view is through that counts.
        let eyes = cameraSoldierOverride ?? (player.alive ? player : nil)
        if let eyes, eyes.alive, eyes.blind > 0 {
            let white = pow(Swift.min(1, eyes.blind / 1.3), 0.7) * 0.985
            if white > f.flash.w { f.flash = float4(1, 1, 1, white) }
        }
        if let c = directedCamera {
            f.damage = 0
            f.flash = c.flash
        }
        f.voidLook = voidLook
        if voidLook > 0 { addVoidView(f, voidLook) }
        addRoyale(f)
        addMechs(f)
    }

    func addFlash(to list: inout [ParticleVertex], at p: float3, size: Float, right: float3, up: float3,
                          color: float4 = float4(7, 4.4, 1.8, 0)) {
        let r = right * size, u = up * size
        func v(_ x: float3, _ a: Float, _ b: Float) -> ParticleVertex {
            ParticleVertex(px: x.x, py: x.y, pz: x.z, u: a, v: b, mode: 0, r: color.x, g: color.y, b: color.z, a: color.w)
        }
        let a = v(p - r + u, 0, 0), b = v(p + r + u, 1, 0), c = v(p + r - u, 1, 1), d = v(p - r - u, 0, 1)
        list.append(contentsOf: [a, b, c, a, c, d])
    }

    /// How far up a grenade held wound up is in the first-person hand.
    private var throwRaise: Float = 0
    /// How far the first finger is on the trigger in first person (`triggerWanted`).
    private var vmTrigger: Float = 0

    private func addViewModel(_ f: RenderFrame, soldier s: Soldier, dt frameDt: Float) {
        // Knocked down there's no gun in hand, and through the scope it's out of sight.
        guard !s.throughScope, !s.kit.downed else { return }
        // With only the knife (`Knife.swift`) there is no gun: the arms are laid out as for the P9, and the knife held
        // ready in the off hand moves as the gun would have.
        let bare = s.knifeInHand
        let w = bare ? WeaponDef.pistol : s.heldWeapon
        let dt = Swift.min(frameDt, 1 / 20)
        if s !== vmSoldier {
            // Someone new in view: start from rest, not from whatever the last one was doing.
            vmSoldier = s
            lastYaw = s.yaw
            lastPitch = s.pitch
            lastFireKick = s.anim.fireKick
            sway = Spring3()
            kickMove = Spring3()
            kickTurn = Spring3()
            strafeRoll = 0
            wasOnGround = s.onGround
        }
        let horizontal = float2(s.vel.x, s.vel.z)
        let speed = length(horizontal)

        // Walking: the gun bobs in a figure of eight and rolls a little with each step. Standing, it breathes.
        // Only on their feet: a slide glides, and nothing bobs in the air or the water.
        let footing = s.onGround && s.moveState == .ground
        bobAmount = damp(bobAmount, footing ? saturate(speed / 5.5) : 0, 10, dt)
        bobPhase += dt * (5.2 + Swift.min(speed, Move.sprintSpeed) * 1.05)
        let bob = float3(sin(bobPhase) * 0.012, -abs(cos(bobPhase)) * 0.014, 0) * bobAmount
        // Sprinting carries the gun low and canted in; a slide cants it the other way; climbing, mantling, skydiving
        // and swimming put it away below the view. On a zipline it stays up, held one-handed, to shoot from.
        let state = s.moveState
        sprintPose = damp(sprintPose, s.motion.sprinting && footing && speed > Move.jogSpeed + 0.5 && s.reloadT <= 0 && s.anim.fireKick <= 0 ? 1 : 0, 9, dt)
        slidePose = damp(slidePose, state == .slide ? 1 : 0, 10, dt)
        let stowed = state == .mantle || state == .skydive || state == .swim || s.motion.climbing
        stowPose = damp(stowPose, stowed ? 1 : 0, stowed ? 10 : 8, dt)
        let bobRoll = sin(bobPhase) * 0.035 * bobAmount
        breathT += dt
        let breath = sin(breathT * 1.7) * (1 - bobAmount)

        // Strafing cants the gun toward the way the soldier moves.
        let rightward = float2(cos(s.yaw), -sin(s.yaw))
        strafeRoll = damp(strafeRoll, simd_clamp(dot(horizontal, rightward) / 5.5, -1, 1), 6, dt)

        // Turning: the gun trails the view, then catches up.
        let dYaw = wrapAngle(s.yaw - lastYaw)
        let dPitch = s.pitch - lastPitch
        lastYaw = s.yaw
        lastPitch = s.pitch
        let rate = float2(dYaw, dPitch) / Swift.max(frameDt, 1e-3)
        let trail = simd_clamp(-rate * 0.014, float2(-0.075, -0.055), float2(0.075, 0.055))
        sway.step(target: float3(trail.x, trail.y, trail.x * 0.7), stiffness: 160, damping: 18, dt: dt)

        // Landing: down and back up.
        if !wasOnGround && s.onGround { landDip = 1 }
        wasOnGround = s.onGround
        landDip = Swift.max(0, landDip - dt * 3.5)
        let landing = sin(landDip * .pi)

        // Firing: a shove back and the muzzle thrown up, each shot adding to what's left of the last.
        if s.anim.fireKick > lastFireKick + 0.01 {
            let heavy = Presenter.kickWeight(w)
            kickMove.v += float3(randf(-0.15, 0.15), 0.2, 1.3) * heavy
            kickTurn.v += float3(randf(-0.5, 0.5), 1.7, randf(-1.2, 1.2)) * heavy
        }
        lastFireKick = s.anim.fireKick
        kickMove.step(target: .zero, stiffness: 420, damping: 30, dt: dt)
        kickTurn.step(target: .zero, stiffness: 360, damping: 25, dt: dt)

        // Down the sights: the gun comes up and in until the line through its sights runs straight out from the eye,
        // and steadies; the bob, the sway and the kick's throw mostly go, the shove back of each shot stays.
        let e = w.kind == .frag ? 0 : smoothstep(0, 1, adsPose)
        let still = 1 - 0.85 * e
        vmTrigger = damp(vmTrigger, triggerWanted(s) ? 1 : 0, 26, dt)
        let (adsOff, adsPitch) = Presenter.sightPose(w, sight: s.sight)
        // Aimed, a shot shoves the gun straight back but hardly lifts or turns it, so the sights stay on the line the
        // bullets take (the view's own recoil carries both together).
        let aimedKick = float3(1 - 0.9 * e, 1 - 0.9 * e, 1 - 0.55 * e), kickTilt = 1 - 0.95 * e
        var off = simd_mix(w.viewOffset, adsOff, float3(repeating: e)) + bob * still + kickMove.x * aimedKick
        off += float3(-sway.x.x * 0.32, sway.x.y * 0.3 - landing * 0.025 + breath * 0.0018, 0) * still
        var yawTilt = lerp(w.viewYaw, 0, e) + sway.x.x * still + kickTurn.x.x * kickTilt
        var pitchTilt = lerp(w.viewPitch, adsPitch, e) + (sway.x.y + breath * 0.004 - landing * 0.03) * still + kickTurn.x.y * kickTilt
        var rollTilt = (bobRoll + strafeRoll * 0.07 + sway.x.z) * still + kickTurn.x.z * 0.6 * kickTilt
        // Reload: the gun turned over toward the eye, its magazine well in view, and its magazine changed by hand (the
        // FAL's `falReload`, every other's `MagazineReload`); a gun with none to change is lowered and tilted. Draw:
        // raised from below.
        var magazineMove: float4x4?
        var magazineHand: Float = 0
        // The bolt-action's (`RoundsReload`): how far back its bolt is, the round in hand, and the off hand on it.
        var boltBack: Float = 0
        var roundAt: float3?
        var roundHand: Float = 0
        // The .50's (`FiftyReload`): its bolt and rounds, loading or worked between shots, and the gun in its own pose.
        let fifty = FiftyReload.at(s, w)
        if let fs = fifty {
            let p = FiftyReload.pose
            off += float3(p[0], p[1], p[2]) * fs.pose
            pitchTilt += p[3] * fs.pose
            rollTilt += p[4] * fs.pose
            yawTilt += p[5] * fs.pose
        }
        // The R-12's pump and the HOWDAH's barrels (`PresenterShotguns.swift`), and the gun in its own pose to load them.
        let shotgun = ShotgunView.at(s, w)
        if let sv = shotgun, sv.pose > 0 {
            let p = w.kind == .pumpShotgun ? ShotgunView.pumpPose : ShotgunView.pistolPose
            off += float3(p[0], p[1], p[2]) * sv.pose
            pitchTilt += p[3] * sv.pose
            rollTilt += p[4] * sv.pose
            yawTilt += p[5] * sv.pose
        }
        if s.reloadT > 0 && fifty == nil && shotgun == nil {
            let total = s.reloadTime
            let t = 1 - s.reloadT / total
            let k = smoothstep(0, 0.15, t) * (1 - smoothstep(0.85, 1, t))
            if w.kind == .fal {
                let pose = Presenter.falReloadPose
                off += float3(pose[0], pose[1], pose[2]) * k
                pitchTilt += pose[3] * k
                rollTilt += pose[4] * k
                yawTilt += pose[5] * k
                let r = Presenter.falReload(t)
                magazineMove = r.magazine
                magazineHand = r.hand
            } else if w.kind == .marksman {
                let p = RoundsReload.pose
                off += float3(p[0], p[1], p[2]) * k
                pitchTilt += p[3] * k
                rollTilt += p[4] * k
                yawTilt += p[5] * k
                let r = RoundsReload.at(t)
                boltBack = r.bolt
                roundAt = r.round
                roundHand = r.hand
            } else if let r = MagazineReload.of(w.kind) {
                off += float3(r.pose[0], r.pose[1], r.pose[2]) * k
                pitchTilt += r.pose[3] * k
                rollTilt += r.pose[4] * k
                yawTilt += r.pose[5] * k
                let m = r.at(t)
                magazineMove = m.magazine
                magazineHand = m.hand
            } else {
                off.y -= 0.07 * k
                off.x -= 0.04 * k
                off.z += 0.03 * k
                pitchTilt += 0.3 * k
                rollTilt += 0.55 * k
                yawTilt += 0.15 * k
            }
        }
        // The throw: comes up from below to behind the ear, then drives forward out of the hand.
        // Wound up and aimed (`Soldier.throwAim`), it waits up there by the ear.
        if s.throwT > 0 { throwRaise = 0 } else { throwRaise += ((s.throwAim ? 1 : 0) - throwRaise) * Swift.min(1, dt * 14) }
        if s.throwT > 0 || throwRaise > 0.01 {
            let t = s.throwT > 0 ? 1 - s.throwT / Game.throwTime : throwRaise * 0.6
            let raise = smoothstep(0, 0.6, t)
            let thrust = smoothstep(0.62, 1, t)
            // One already in hand is where it is: it only has to come up to the ear.
            let from: Float = s.grenadeInHand != 0 ? 0 : -0.2
            off.y += from * (1 - raise) + 0.04 * raise + 0.03 * thrust
            off.z += 0.06 * raise - 0.16 * thrust
            off.x += 0.02 * raise - 0.06 * thrust
            pitchTilt += 0.35 * raise - 0.7 * thrust
        }
        if s.drawT > 0 {
            let k = s.drawT / w.drawTime
            off.y -= 0.2 * k * k
            pitchTilt -= 0.5 * k * k
            rollTilt += 0.3 * k * k
        }
        if sprintPose > 0.001 {
            let k = sprintPose * (w.isHandgun ? 0.6 : 1)
            off += float3(-0.02, -0.035, 0.03) * k
            pitchTilt -= 0.32 * k
            yawTilt += 0.42 * k
            rollTilt += 0.38 * k
        }
        if slidePose > 0.001 {
            off += float3(0.01, -0.01, 0.0) * slidePose
            rollTilt -= 0.22 * slidePose
        }
        if stowPose > 0.001 {
            let k = stowPose * stowPose
            off.y -= 0.32 * k
            pitchTilt -= 0.7 * k
            rollTilt += 0.3 * k
        }
        // The knife (`PresenterKnife.swift`): the gun dips down and right, out of the off hand's way.
        let cut = bare ? KnifeSlash.frame(s.melee, view: true, ready: true, draw: s.anim.knifeDraw) : s.knifeOut ? KnifeSlash.frame(s.melee, view: true) : SlashFrame()
        // What moves the gun (the bob, the sway, a landing, sprinting, putting it away) moves the knife hand with nothing else.
        let knifeMotion = bare ? off - w.viewOffset : .zero
        if cut.gunDip > 0.001 {
            let k = smoothstep(0, 1, cut.gunDip)
            off += KnifeSlash.viewGunDip * k
            pitchTilt += KnifeSlash.viewGunTurn.x * k
            rollTilt += KnifeSlash.viewGunTurn.y * k
            yawTilt += KnifeSlash.viewGunTurn.z * k
        }

        let cam = float4x4(translation: f.eye) * float4x4(rotationY: f.yaw) * float4x4(rotationX: f.pitch)
        let local = float4x4(translation: off)
            * float4x4(rotationY: .pi / 2 + yawTilt)
            * float4x4(rotationZ: pitchTilt)
            * float4x4(rotationX: rollTilt)
        let gunWorld = cam * local
        let baked = float4(s.lampLight.x, s.lampLight.y, s.lampLight.z, s.skyVis)
        let held = inHand(s, w)
        let mods = game.mods(of: s, firing: w)
        let model = w.kind == .frag ? held.model : fitted(held.model, w, mods)
        let charge = s.chargeInHand
        if bare {
            // No gun.
        } else if charge {
            // The charge, held where the handgun's grip would be (`ChargeInHand.swift`).
            f.vmItems.append(DrawItem(model: bombModel, matrix: gunWorld * chargeInHandPlace(firstPerson: true), baked: baked))
        } else if let fs = fifty, let parts = fiftyParts(model) {
            // The bolt turned up and drawn back, and the round in hand on its way in.
            f.vmItems.append(DrawItem(model: parts.body, matrix: gunWorld * held.align, baked: baked))
            f.vmItems.append(DrawItem(model: parts.bolt, matrix: gunWorld * FiftyReload.bolt(fs) * held.align, baked: baked))
            if let at = fs.round {
                let round = renderer.models.model(FiftyReload.roundModel)
                let middle = (round.bounds.min + round.bounds.max) * 0.5
                f.vmItems.append(DrawItem(model: round, matrix: gunWorld * float4x4(translation: at - middle), baked: baked))
            }
        } else if w.kind == .marksman && s.reloadT > 0, let parts = boltParts(model, w) {
            // The bolt drawn back, and the round in hand on its way into the action.
            f.vmItems.append(DrawItem(model: parts.body, matrix: gunWorld * held.align, baked: baked))
            f.vmItems.append(DrawItem(model: parts.magazine, matrix: gunWorld * float4x4(translation: float3(-RoundsReload.boltBack * boltBack, 0, 0)) * held.align,
                                      baked: baked))
            if let at = roundAt, let round = renderer.models.part(w.model, RoundsReload.roundPart) {
                let middle = held.align.transformPoint((round.bounds.min + round.bounds.max) * 0.5)
                f.vmItems.append(DrawItem(model: round, matrix: gunWorld * float4x4(translation: at - middle) * held.align, baked: baked))
            }
        } else if let sv = shotgun, let parts = fiftyParts(model) {
            // The pump's forend or the barrels on their own way, and the shells in hand.
            f.vmItems.append(DrawItem(model: parts.body, matrix: gunWorld * held.align, baked: baked))
            f.vmItems.append(DrawItem(model: parts.bolt, matrix: gunWorld * sv.partMatrix * held.align, baked: baked))
            for sh in sv.shells {
                f.vmItems.append(shellItem(base: sh.base, dir: sh.dir, at: sh.inBarrels ? gunWorld * sv.partMatrix : gunWorld, baked: baked))
            }
        } else if let move = magazineMove, let parts = magazineParts(model, w) {
            // The magazine on its own way, out and in, the gun without it.
            f.vmItems.append(DrawItem(model: parts.body, matrix: gunWorld * held.align, baked: baked))
            f.vmItems.append(DrawItem(model: parts.magazine, matrix: gunWorld * move * held.align, baked: baked))
        } else {
            f.vmItems.append(DrawItem(model: model, matrix: gunWorld * held.align, baked: baked))
        }
        if !bare && !charge, let optic = opticItem(w, mods, at: gunWorld, baked: baked) { f.vmItems.append(optic) }
        if !bare && !charge {
            let part = shotgun?.partMatrix ?? .identity
            f.vmItems += attachmentItems(w, mods, at: gunWorld, baked: baked, part: part)
            addGunLights(f, w, mods, at: gunWorld, part: part, eye: f.eye, aim: viewForward(yaw: f.yaw, pitch: f.pitch), firstPerson: true)
        }
        // A digital sight's screen, on whenever it is in view: the renderer picks out the people seen in it.
        if !bare && !charge, mods.sight == .digital, Sight.digital.fits(w), let mount = w.opticMount(for: .digital) {
            let at = gunWorld * float4x4(translation: mount)
            f.sightScreen = Sight.digitalScreen(handgun: w.isHandgun).map { at.transformPoint($0) }
            f.sightOn = 1
        }

        // Arms: the soldier's own mesh, with everything but the arms collapsed out of sight. The shoulders are put
        // about where a real body's are, below and just behind the eye, and turned as in a rifle stance, the left
        // one forward. The elbows hang down and out, below the frame, so the forearms come up from there.
        rig.sample(rig.clip("Idle"), time: 0, into: &vmPose)
        // The upper arms are mostly out of sight, and a little longer than life so the off hand reaches the handguard.
        vmPose.t[rig.lFore] *= w.viewReach
        vmPose.t[rig.rFore] *= w.viewReach
        rig.globals(from: vmPose, into: &vmGlobals)
        let shoulderMid = (vmGlobals[rig.lArm].translation + vmGlobals[rig.rArm].translation) * 0.5
        // Aimed, the shoulders settle back behind the gun: a handgun's arms reach straight out to it, a long gun's stock
        // comes into the shoulder.
        let aimedShoulders = w.viewShoulders + (w.isHandgun ? float3(-0.13, -0.05, 0) : float3(-0.05, 0.0, -0.01))
        let rigRoot = cam * float4x4(rotationY: .pi / 2) * float4x4(translation: simd_mix(w.viewShoulders, aimedShoulders, float3(repeating: e)))
            * float4x4(rotationY: w.viewBlade) * float4x4(translation: -shoulderMid)
        // A handgun at eye level is held out with the wrists cocked up a little, so the forearms come up to it from below
        // rather than running straight back along the line of sight into the eye.
        // Changing the FAL's magazine, the off hand leaves the handguard and takes the magazine by its front.
        let magazineHold = magazineMove.map { m -> (hold: WeaponDef.Hold, weight: Float) in
            if let r = MagazineReload.of(w.kind) {
                return (WeaponDef.Hold(center: m.transformPoint(r.grip), fingers: m.transformDir(r.fingers), thumb: m.transformDir(r.thumb),
                                       shape: .onThickGrip), magazineHand)
            }
            return (WeaponDef.Hold(center: m.transformPoint(Presenter.falMagazineGrip), fingers: m.transformDir(float3(0.96, -0.05, 0.28)),
                                   thumb: m.transformDir(float3(0.05, 1, 0)), shape: .onThickGrip), magazineHand)
        }
        // Loading the bolt-action, the off hand brings each round in from the left side of the action, fingers forward
        // round it and the thumb on top to press it down.
        let roundHold: (hold: WeaponDef.Hold, weight: Float)? = roundHand > 0
            ? (WeaponDef.Hold(center: (roundAt ?? RoundsReload.port + float3(0, 0.03, 0)) + float3(-0.01, 0.008, -0.022),
                              fingers: float3(0.5, -0.35, 0.8), thumb: float3(0, 1, 0.45), shape: .onThickGrip), roundHand)
            : nil
        // Loading a shotgun, the off hand brings the shells.
        let shotgunHold: (hold: WeaponDef.Hold, weight: Float)? = shotgun.flatMap { $0.hand > 0 ? ($0.hold, $0.hand) : nil }
        if bare {
            guardArm(wrist: KnifeSlash.viewGuard, pole: KnifeSlash.guardPole, aim: rigRoot.inverse * cam, pose: &vmPose, globals: &vmGlobals)
        } else {
            holdWeapon(w, gun: rigRoot.inverse * gunWorld, leftPole: w.viewLeftElbow, rightPole: w.viewRightElbow, firstPerson: true,
                       wristBend: w.isHandgun ? lerp(w.viewWristBend, fittedGrips[w.kind.rawValue] != nil ? Swift.max(0.25, w.viewWristBend) : w.kind == .pistol ? 0.75 : 0.6, e) : w.viewWristBend,
                       leftOverride: magazineHold ?? roundHold ?? fifty.flatMap(FiftyReload.hold) ?? shotgunHold
                        ?? supportOverride(w, mods, forend: shotgun?.forend ?? 0), trigger: vmTrigger, pose: &vmPose, globals: &vmGlobals)
        }
        let knifeView = rigRoot.inverse * cam * float4x4(translation: knifeMotion)
        let knifeAt = cut.weight > 0 ? knifeArm(cut, aim: knifeView, firstPerson: true, pose: &vmPose, globals: &vmGlobals) : nil
        viewModelHands = (gunWorld, rigRoot, vmGlobals)
        // Pistols are held in both hands, the left cupped under the grip. A grenade is thrown with the right alone.
        let id = characterID(of: s)
        if let arms = w.kind == .frag && cut.weight <= 0 ? rig.rightArm(id: id) : rig.arms(id: id) {
            // The character's own detailed arms: nothing else to hide, so every joint keeps its real place, and the
            // palette stays rigid for dual-quaternion skinning.
            for j in 0..<rig.jointCount { vmPalette[j] = vmGlobals[j] * rig.invBind[j] }
            var skin = SkinItem(matrix: rigRoot, palette: vmPalette, outfit: arms, baked: baked, castsShadow: false, dualQuaternion: true)
            if s.kit.suit { addSuitArms(f, s, skin: &skin, root: rigRoot, globals: vmGlobals, rightOnly: w.kind == .frag && cut.weight <= 0, baked: baked) }
            f.vmSkins.append(skin)
        } else {
            // The body's own mesh, with everything but the arms collapsed out of sight.
            let hidden = float4x4(translation: vmGlobals[rig.spine2].translation + float3(-0.2, -0.3, 0)) * float4x4(scale: float3(repeating: 0.0001))
            // (Changing a pistol's magazine, the off hand is in it too.)
            // (The charge is held in both hands: `chargeInHandPlace`.)
            let visibleArms = w.isHandgun && cut.weight <= 0 && magazineHand <= 0 && (shotgun?.hand ?? 0) <= 0 && !charge ? rightArmMask : armMask
            for j in 0..<rig.jointCount {
                vmPalette[j] = visibleArms[j] ? vmGlobals[j] * rig.invBind[j] : hidden * rig.invBind[j]
            }
            f.vmSkins.append(SkinItem(matrix: rigRoot, palette: vmPalette, outfit: outfit(for: s), baked: baked, castsShadow: false))
        }

        if let k = knifeAt { f.vmItems.append(DrawItem(model: knifeModel(s), matrix: rigRoot * k, baked: baked)) }

        if s.anim.muzzleFlash > 0 && !bare && !charge {
            let tip = gunWorld.transformPoint(w.muzzle)
            let size: Float = w.isHandgun ? 0.075 : w.kind == .fifty ? 0.21 : w.kind == .fal ? 0.15 : 0.115
            // (As many random numbers drawn here as there always were: a bot match goes by them.)
            _ = randf(0.8, 1.3)
            if w.kind == .fal { _ = randf(0, .pi) }
            addOwnFlash(f, s, w, gun: gunWorld, tip: tip, size: size)
            let flashRadius: Float = w.kind == .fifty ? 12 : w.kind == .fal ? 9 : 7
            let flashColour: float3 = w.kind == .fal ? float3(8, 5.2, 2.4) : float3(6, 4, 2)
            f.lights.append(DynamicLight(position: s.eye + s.forward * 1.2, radius: flashRadius, color: flashColour))
        }
    }

    /// How hard a shot throws the gun in first person, against a rifle's.
    static func kickWeight(_ w: WeaponDef) -> Float {
        switch w.kind {
        case .fifty: return 3.2
        case .marksman: return 2.4
        case .heavyPistol: return 2.0
        case .fal: return 1.75
        case .machineGun: return 0.85
        default: return w.isHandgun ? 1.3 : 1
        }
    }

    /// Where a gun goes in view space with its sights at the eye, and how far its muzzle tips up for the line through
    /// its sights to run level: the grip's offset and the pitch, as `viewOffset` and `viewPitch` have them at the hip.
    static func sightPose(_ w: WeaponDef, sight: Sight = .iron) -> (offset: float3, pitch: Float) {
        let aim = w.aim(with: sight)
        let pitch = -atan(aim.sightRise)
        let turn = float4x4(rotationY: .pi / 2) * float4x4(rotationZ: pitch)
        let sight = turn.transformPoint(aim.sight)
        return (float3(0, 0, -aim.eyeRelief) - sight, pitch)
    }

    private func subtreeMask(_ roots: [Int]) -> [Bool] {
        (0..<rig.jointCount).map { j in
            var c = j
            while c >= 0 {
                if roots.contains(c) { return true }
                c = rig.parents[c]
            }
            return false
        }
    }
    private lazy var armMask: [Bool] = subtreeMask([rig.lArm, rig.rArm])
    private lazy var rightArmMask: [Bool] = subtreeMask([rig.rArm])
}

/// A damped spring on three numbers at once, stepped in small fixed slices so any frame time stays stable.
struct Spring3 {
    var x = float3.zero
    var v = float3.zero

    mutating func step(target: float3, stiffness k: Float, damping c: Float, dt: Float) {
        var left = dt
        while left > 0 {
            let h = Swift.min(left, 1 / 240)
            v += (k * (target - x) - c * v) * h
            x += v * h
            left -= h
        }
    }
}

extension float3 {
    /// World axis of a yaw/pitch camera: 0 = right, 1 = up.
    init(view yaw: Float, axis: Int, pitch: Float) {
        let f = viewForward(yaw: yaw, pitch: pitch)
        let r = normalize(cross(f, float3(0, 1, 0)))
        self = axis == 0 ? r : cross(r, f)
    }
}

/// A camera for one frame, placed from outside the game (`Presenter.directedCamera`): where it is, the point it looks
/// at, its vertical field of view in degrees, how far it is turned about the view (radians), and a colour laid over the
/// picture (its alpha how much).
struct DirectedCamera {
    var eye: float3
    var target: float3
    var fov: Float = 50
    var roll: Float = 0
    var flash = float4(0, 0, 0, 0)
}
