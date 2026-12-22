import Foundation
import Metal
import MetalKit
import QuartzCore
import ImageIO
import simd

struct DrawItem {
    var model: Model
    var matrix: float4x4
    var baked: float4 = float4(0, 0, 0, 1)
    var tint: float4 = float4(1, 1, 1, 1)
    var castsShadow = true
    var visibleInScene = true
    /// Lit by the sky visibility in its own vertices (a model that carries `_AO`) instead of by `baked`.
    var vertexLight = false
    /// How strongly its own light (an emissive texture) shines, of its full strength: the anti-mech suit's armour
    /// dims with its battery.
    var glow: Float = 1
    /// How far its own light is turned from blue to red (0 to 1): an enemy's GABRIEL bubble, as its enemies see it.
    var redGlow: Float = 0
    /// PHASM's cloak (`Presenter.addPhasm`): how hidden it is, 0 drawn as anything is, 1 only a shimmer of what is
    /// behind it (`cloak_fs`); and whether whoever looks is on its side, who sees a ghost of it. Drawn after the rest.
    var cloak: Float = 0
    var ghost = false
    /// A part of a mech (`Presenter.dressMech`): `DrawUniforms.mech` and `mechSoot`.
    var mech: float4 = .zero
    var mechSoot: float4 = .zero
}

struct SkinItem {
    var matrix: float4x4
    var palette: [float4x4]
    var outfit: Outfit
    var baked: float4
    var castsShadow = true
    var visibleInScene = true
    /// Skinned with dual quaternions, which keep a twisting forearm round. Needs a palette of rigid transforms.
    var dualQuaternion = false
    /// Light round the silhouette (rgb, and a > 0 to use it): a squadmate's faint outline.
    var rim: float4 = .zero
    /// A made character's longer hair (`Presenter.swingHair`): each segment of its chain as three float4, in the
    /// skeleton's space: where it starts at rest, where that is now, and how the segment has turned. Empty for none.
    var hairChain: [float4] = []
    /// In the anti-mech suit: the whole body drawn as dark polished metal with thin cyan lines, hair hidden under the
    /// helmet (`scene_fs`, `hair.w` below zero).
    var suit = false
    /// And the outfit's parts it covers, by name (`OutfitPart.name`), not drawn.
    var suitHides: Set<String> = []
    /// How bright the suit's seams glow, 1 full: with its battery, down to a faint line when it's flat.
    var suitGlow: Float = 1
    /// One of the dead: how it is drawn over the made character it was built from (`ZombieDraw`).
    var zombie: ZombieDraw?
    /// How a digital sight (`Sight.digital`) picks them out, seen in its screen: 0 not at all (the dead), 1 as a foe,
    /// 2 as a friend (`drawSightMarks`).
    var sightMark: UInt8 = 0
}

/// A character posed for a card, drawn on nothing into its own picture. They stand at the world origin.
struct PortraitRequest {
    var id: String
    var skin: SkinItem
    var gun: DrawItem
    var rim: float3
    /// How bright the sun and the sky on them are, from 1 for full light.
    var light: Float = 1
}

/// One thing drawn by itself into a picture for the menus: a gun in the locker. Its matrix puts it at the origin,
/// about one unit long, facing the camera side on.
struct ShowcaseRequest {
    var id: String
    var items: [DrawItem]
    /// Bodies in it, posed (the anti-mech suit's picture: a soldier in it).
    var skins: [SkinItem] = []
}

struct DynamicLight {
    var position: float3
    var radius: Float
    var color: float3
}

/// A light thrown one way, in a cone: a gun light.
struct SpotLight {
    var position: float3
    var direction: float3
    var range: Float
    var color: float3
    /// Cosines of the cone's edge and of where it is at full strength inside it.
    var cosOuter: Float
    var cosInner: Float
}

struct StencilDecal {
    var texture: MTLTexture
    var vertices: [ParticleVertex]
}

/// Everything the renderer needs to draw one frame.
final class RenderFrame {
    var eye = float3(0, 2, 0)
    var yaw: Float = 0
    var pitch: Float = 0
    var roll: Float = 0
    var fovY: Float = 74 * .pi / 180
    var vmFovY: Float = 56 * .pi / 180
    var items: [DrawItem] = []
    var skins: [SkinItem] = []
    var vmItems: [DrawItem] = []
    /// The pane of the cab they look out of (`Presenter.dressMech`), drawn over the scene for what is on it.
    var cabGlass: [DrawItem] = []
    var vmSkins: [SkinItem] = []
    var particles: [ParticleVertex] = []
    var vmParticles: [ParticleVertex] = []
    var lights: [DynamicLight] = []
    /// Gun lights (`Game.torches`), any number: the renderer keeps those nearest the eye.
    var torches: [SpotLight] = []
    var portraits: [PortraitRequest] = []
    var showcases: [ShowcaseRequest] = []
    var exposure: Float = 1
    var flash = float4(0, 0, 0, 0)
    /// Seen from a RAIJIN's void (`Presenter.voidLook`): the world washed violet and dim, lit at its edges. 0 for not.
    var voidLook: Float = 0
    var damage: Float = 0
    var time: Float = 0
    var aoStrength: Float = 0.8
    /// Mech Royale's bombed hexes, brought down and charred (`HexRuinUniforms`: the board, and by slot when the bombs
    /// began and the lowest ground): set each frame, or nothing.
    var hexBoard = float4.zero
    var hexStruck = [Float](repeating: -1, count: 28)
    var hexBase = [Float](repeating: 0, count: 28)
    /// A digital sight in the view (`Sight.digital`): its screen's four corners, in order round it, in the view model's
    /// space (the world's, near the eye), and how far it is on, 0 off. People seen in it are picked out (`sightMark`).
    var sightScreen: [float3] = []
    var sightOn: Float = 0
    /// Smoke grenades' clouds in the world (`Shaders/Smoke.msl`, `Presenter.addSmokes`).
    var smokes: [SmokeGPU] = []
    /// What burns, bangs and drifts (`EffectsRenderer`): the game's own (`Effects.build`), what the presenter adds to them
    /// (flashes, jets), and the flash of the gun in hand.
    var fx = EffectFrame()
    var fxLive = EffectFrame()
    var fxHand: [EffectSprite] = []
    /// Pieces of buildings falling (`Game.collapseDebrisVertices`), drawn as the city is.
    var debris: [CityVertex] = []
    /// And the pieces of props broken (`Game.looseProps`), drawn as the props are (`PropField.loose`).
    var looseProps: [LooseProp] = []
    /// Looking through a digital scope (`Sight.digitalScope`): the whole view is its screen (the HUD masks it to the
    /// eyepiece's round field), in place of `sightScreen`.
    var sightFullView = false
    /// Lightning now (`Weather.swift`, `PresenterWeather`): xyz toward the strike, w how bright, 0 for none. For as
    /// long as it flashes it is the sun: it lights the scene from there and casts its shadows.
    var lightning = float4.zero
    /// The lit street lights nearest the eye at night (`CITY_LAMPS` at most): where, how far each reaches, its colour.
    var cityLamps: [(position: float3, radius: Float, color: float3)] = []
    /// The rain falling round the eye (`WeatherFX`, drawn by `RainPass`), nil for none.
    var rain: RainField?

    func reset() {
        rain = nil
        voidLook = 0
        items.removeAll(keepingCapacity: true)
        cabGlass.removeAll(keepingCapacity: true)
        skins.removeAll(keepingCapacity: true)
        vmItems.removeAll(keepingCapacity: true)
        vmSkins.removeAll(keepingCapacity: true)
        particles.removeAll(keepingCapacity: true)
        vmParticles.removeAll(keepingCapacity: true)
        lights.removeAll(keepingCapacity: true)
        portraits.removeAll(keepingCapacity: true)
        showcases.removeAll(keepingCapacity: true)
        hexBoard = .zero
        sightScreen.removeAll(keepingCapacity: true)
        sightOn = 0
        smokes.removeAll(keepingCapacity: true)
        fx.removeAll()
        fxLive.removeAll()
        fxHand.removeAll(keepingCapacity: true)
        debris.removeAll(keepingCapacity: true)
        looseProps.removeAll(keepingCapacity: true)
        sightFullView = false
        lightning = .zero
        cityLamps.removeAll(keepingCapacity: true)
        torches.removeAll(keepingCapacity: true)
    }
}

struct MapChunk {
    var material: Material
    var indexStart: Int
    var indexCount: Int
    /// The hills of a small map: what kind of natural ground (`GroundType`), drawn by `scene_ground_fs`.
    var ground: UInt32?
}

final class Renderer {
    let device: MTLDevice
    let queue: MTLCommandQueue
    let textures: TextureLibrary
    let models: ModelLibrary
    let atlas: FontAtlas
    let ui: UIBatch
    let rig: HumanRig

    /// The graphics slider's step (`GraphicsQuality`): changed between frames, it takes effect on the next.
    var quality = GraphicsQuality.best {
        didSet {
            guard quality != oldValue else { return }
            if quality.shadowSize != shadowSize {
                shadowSize = quality.shadowSize
                shadowTexture = Renderer.makeShadowTexture(device: device, size: shadowSize)
            }
            HumanRig.detail = quality.step >= 3 ? 1 : 0.4
            // The scene's pictures are made again at the new size on the next frame.
            targetSize = (0, 0)
        }
    }
    private var shadowSize = GraphicsQuality.best.shadowSize
    private var shadowTexture: MTLTexture
    /// The wide cascade as it was last drawn: at the top steps, with a middle one for what is near, once in four frames
    /// does, unless the eye has turned or gone on from it.
    private struct WideShadow { var matrix: float4x4, push, bias, radius: Float, centre, sun: float3, age: Int, texture, world: ObjectIdentifier }
    private var wideShadow: WideShadow?
    /// The first-person gun and arms' own shadow map: a little over a metre across, so the gun shades the hands.
    private let vmShadowSize = 2048
    private let vmShadowTexture: MTLTexture
    private var skyTexture: MTLTexture
    /// The sky, its clouds and the haze's colours (`SkyDome.swift`).
    private var skyDome: SkyDome?

    private var pScene, pSkin, pSkinDQ, pSky, pParticle, pShadow, pShadowSkin, pShadowSkinDQ: MTLRenderPipelineState!
    /// PHASM's cloak (`cloak_fs`), and the lit body faded over it as it goes or comes back (blended by the encoder's
    /// blend colour's alpha).
    private var pCloak, pSceneFade, pCabGlass: MTLRenderPipelineState?
    private var pSSAO, pSSAOBlur, pUI, pUIImage, pUIIcon: MTLRenderPipelineState!
    /// The people a digital sight picks out, drawn again into `sightMask` (`drawSightMarks`).
    private var pSightMark, pSightMarkDQ: MTLRenderPipelineState!
    /// Smoke grenades' clouds, ray-marched over the scene (`Shaders/Smoke.msl`), and the cube of noise they billow by,
    /// made once by `pSmokeNoise`.
    private var pSmoke: MTLRenderPipelineState?
    private var pSmokeNoise: MTLComputePipelineState?
    private var smokeNoise: MTLTexture?
    private var effects: EffectsRenderer?
    private let dsWrite, dsSky, dsRead, dsShadow, dsAlways: MTLDepthStencilState

    private var hdr: MTLTexture!
    private var depth: MTLTexture!
    /// Copies of the scene under the water, made before the water is drawn, for it to see through and reflect.
    private var hdrCopy: MTLTexture!
    /// The same picture with its smaller sizes (`hdrCopy` is its first), for blurred reflections on the two best steps.
    private var hdrMips: MTLTexture!
    private var depthCopy: MTLTexture!
    /// The way from the scene's light to `final`: exposure, bloom, the film curve, anti-aliasing (`PostChain`).
    private var postChain: PostChain!
    /// Off, each picture stands by itself, so two can be compared (`SmokeTest`).
    var gathersFrames: Bool {
        get { postChain.allowed }
        set { postChain.allowed = newValue }
    }
    private(set) var final: MTLTexture!
    private var aoRaw: MTLTexture!
    private var aoBlur: MTLTexture!
    /// Where a digital sight's screen shows someone: r a foe, g a friend (`drawSightMarks`).
    private var sightMask: MTLTexture!
    /// Smoke's clouds at half the picture's size (`smoke_fs`), laid over it (`smoke_apply_fs`); and how much of each pixel
    /// they hide, so its ambient occlusion is left off (`noSmoke` when none is drawn).
    private var smokeHalf: MTLTexture!
    private var smokeCover: MTLTexture!
    private var noSmoke: MTLTexture!
    private var pSmokeApply: MTLRenderPipelineState?
    private var targetSize = (w: 0, h: 0)
    private var waterSpray: [ParticleVertex] = []
    private static let portraitSize = 1200
    private var portraitTextures: [String: MTLTexture] = [:]
    private var portraitDepth: MTLTexture?
    private var showcaseTextures: [String: MTLTexture] = [:]
    private var showcaseDepth: MTLTexture?
    private static let showcaseSize = (width: 1280, height: 640)

    private var ring: [MTLBuffer] = []
    private var ringIndex = 0
    private var ringOffset = 0
    private let ringSize = 48 * 1024 * 1024
    private let inflight = DispatchSemaphore(value: 3)

    private var mapVB: MTLBuffer?
    private var mapIB: MTLBuffer?
    private var mapChunks: [MapChunk] = []
    /// A small map's natural ground (the big map's own is in `WorldStream`).
    private var ground: GroundMaterials?
    private var pGround: MTLRenderPipelineState?
    var stencils: [StencilDecal] = []
    var sunDirection = normalize(float3(0.673, 0.504, -0.545))
    private var environment = MapEnvironment()
    var mapCenter = float3(0, 0, 0)
    var mapRadius: Float = 90
    /// The big map, drawn in streamed chunks (`WorldStream`) instead of one static buffer.
    private(set) var worldStream: WorldStream?
    /// A team map's trees (`Grove.swift`).
    private var grove: Grove?
    func plant(_ trees: [Grove.Tree]) {
        grove = library.flatMap { Grove(device: device, queue: queue, library: $0, textures: textures, trees: trees) }
    }
    private var library: MTLLibrary?
    /// The lit pipelines' twins for steps 0 to 2.
    private(set) var plain: PlainPipelines?
    /// The sky's light, sunlight off what is round about, ambient occlusion and contact shadows (LightField.swift).
    private var light: LightField?
    /// The lights of a night, and light in the air.
    private(set) lazy var night = NightLights(device: device)
    /// Falling rain and wet ground's reflections.
    private var rainPass: RainPass?

    init?(device: MTLDevice) {
        self.device = device
        guard let q = device.makeCommandQueue() else { return nil }
        queue = q
        textures = TextureLibrary(device: device)
        models = ModelLibrary(device: device, textures: textures)
        atlas = FontAtlas(device: device, queue: q)
        ui = UIBatch(atlas: atlas)
        guard let r = HumanRig(device: device, textures: textures) else { return nil }
        rig = r
        skyTexture = textures.white   // until the first map's own is made (`SkyDome`)

        shadowTexture = Renderer.makeShadowTexture(device: device, size: GraphicsQuality.best.shadowSize)
        let vd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: vmShadowSize, height: vmShadowSize, mipmapped: false)
        vd.usage = [.renderTarget, .shaderRead]
        vd.storageMode = .private
        vmShadowTexture = device.makeTexture(descriptor: vd)!

        func depthState(_ cmp: MTLCompareFunction, _ write: Bool) -> MTLDepthStencilState {
            let d = MTLDepthStencilDescriptor()
            d.depthCompareFunction = cmp
            d.isDepthWriteEnabled = write
            return device.makeDepthStencilState(descriptor: d)!
        }
        dsWrite = depthState(.greaterEqual, true)
        dsSky = depthState(.equal, false)
        dsRead = depthState(.greaterEqual, false)
        dsShadow = depthState(.lessEqual, true)
        dsAlways = depthState(.always, false)

        for _ in 0..<3 {
            ring.append(device.makeBuffer(length: ringSize, options: .storageModeShared)!)
        }
        guard buildPipelines() else { return nil }
        guard let lib = library, let sky = SkyDome(device: device, queue: q, library: lib) else { return nil }
        sky.set(environment)
        skyDome = sky
        Icons.load(device: device)
    }

    /// The sun's shadow cascades, a slice each: the close one, the wide one, and at the top two steps one between them.
    private static func makeShadowTexture(device: MTLDevice, size: Int) -> MTLTexture {
        let sd = MTLTextureDescriptor()
        sd.textureType = .type2DArray
        sd.pixelFormat = .depth32Float
        sd.width = size
        sd.height = size
        sd.arrayLength = size >= 4096 ? 3 : 2
        sd.usage = [.renderTarget, .shaderRead]
        sd.storageMode = .private
        return device.makeTexture(descriptor: sd)!
    }

    /// The shaders with each line `#include "Gfx/Name.msl"` replaced by that file (the app's Resources/Gfx).
    static func withIncludes(_ source: String) -> String {
        source.components(separatedBy: "\n").map { line -> String in
            guard line.hasPrefix("#include \"Gfx/"), let end = line.lastIndex(of: "\"") else { return line }
            let name = line[line.index(line.startIndex, offsetBy: 10)..<end]
            guard let dir = Bundle.main.resourceURL, let text = try? String(contentsOf: dir.appendingPathComponent(String(name)), encoding: .utf8) else {
                print("shader file missing: \(name)")
                return ""
            }
            return text
        }.joined(separator: "\n")
    }

    private func buildPipelines() -> Bool {
        // Shaders are compiled from source at launch, so building the app does not require
        // Xcode's optional Metal toolchain component.
        guard let shaderURL = Bundle.main.url(forResource: "Shaders", withExtension: "msl"),
              let headerURL = Bundle.main.url(forResource: "ShaderTypes", withExtension: "h"),
              let shaderSource = try? String(contentsOf: shaderURL, encoding: .utf8),
              let headerSource = try? String(contentsOf: headerURL, encoding: .utf8) else {
            print("Shader sources missing from the app bundle")
            return false
        }
        var source = shaderSource.replacingOccurrences(of: "#include \"ShaderTypes.h\"", with: headerSource)
        // Built on the lighting above, in this order: the facades' (Shaders/Facades.msl), the vegetation's
        // (Shaders/Vegetation.msl), the water's (Shaders/Water.msl), then the props' (PropShaders).
        if let url = Bundle.main.url(forResource: "Facades", withExtension: "msl"), let facades = try? String(contentsOf: url, encoding: .utf8) {
            source += "\n" + facades
        }
        if let vegURL = Bundle.main.url(forResource: "Vegetation", withExtension: "msl"), let veg = try? String(contentsOf: vegURL, encoding: .utf8) {
            source += "\n" + veg
        }
        if let url = Bundle.main.url(forResource: "Water", withExtension: "msl"), let water = try? String(contentsOf: url, encoding: .utf8) {
            source += "\n" + water
        }
        if let url = Bundle.main.url(forResource: "Smoke", withExtension: "msl"), let smoke = try? String(contentsOf: url, encoding: .utf8) {
            source += "\n" + smoke
        }
        source += PropShaders.source
        // `#include "Gfx/Name.msl"` anywhere in them: that file from Shaders/Gfx, put in there.
        source = Renderer.withIncludes(source)
        let lib: MTLLibrary
        plain = PlainPipelines(device: device, source: source)
        do {
            lib = try device.makeLibrary(source: source, options: nil)
        } catch {
            print("Shader compile failed: \(error)")
            return false
        }
        library = lib
        light = LightField(device: device, queue: queue, library: lib)
        rainPass = RainPass(device: device, library: lib)
        if rainPass == nil { print("Rain pipelines failed: rain is not drawn") }
        func fn(_ n: String) -> MTLFunction { lib.makeFunction(name: n)! }
        func make(_ vs: String, _ fs: String?, color: MTLPixelFormat?, depth: Bool, blend: Bool = false) -> MTLRenderPipelineState? {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = fn(vs)
            if let fs = fs { d.fragmentFunction = fn(fs) }
            if let color = color {
                d.colorAttachments[0].pixelFormat = color
                if blend {
                    let a = d.colorAttachments[0]!
                    a.isBlendingEnabled = true
                    a.rgbBlendOperation = .add
                    a.alphaBlendOperation = .add
                    a.sourceRGBBlendFactor = .one
                    a.sourceAlphaBlendFactor = .one
                    a.destinationRGBBlendFactor = .oneMinusSourceAlpha
                    a.destinationAlphaBlendFactor = .oneMinusSourceAlpha
                }
            }
            if depth { d.depthAttachmentPixelFormat = .depth32Float }
            do {
                return try device.makeLitPipeline(d)
            } catch {
                print("Pipeline \(vs)/\(fs ?? "-") failed: \(error)")
                return nil
            }
        }
        night.makePipelines(lib)
        pScene = make("scene_vs", "scene_fs", color: .rgba16Float, depth: true)
        pGround = make("scene_vs", "scene_ground_fs", color: .rgba16Float, depth: true)
        pCloak = make("scene_vs", "cloak_fs", color: .rgba16Float, depth: true)
        pCabGlass = make("scene_vs", "cab_glass_fs", color: .rgba16Float, depth: true, blend: true)
        do {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = fn("scene_vs")
            d.fragmentFunction = fn("scene_fs")
            d.colorAttachments[0].pixelFormat = .rgba16Float
            let a = d.colorAttachments[0]!
            a.isBlendingEnabled = true
            a.sourceRGBBlendFactor = .blendAlpha
            a.destinationRGBBlendFactor = .oneMinusBlendAlpha
            a.sourceAlphaBlendFactor = .one
            a.destinationAlphaBlendFactor = .zero
            d.depthAttachmentPixelFormat = .depth32Float
            pSceneFade = try? device.makeLitPipeline(d)
        }
        pSkin = make("skin_vs", "scene_fs", color: .rgba16Float, depth: true)
        pSkinDQ = make("skin_dq_vs", "scene_fs", color: .rgba16Float, depth: true)
        pSky = make("fullscreen_vs", "sky_fs", color: .rgba16Float, depth: true)
        pParticle = make("particle_vs", "particle_fs", color: .rgba16Float, depth: true, blend: true)
        pShadow = make("shadow_vs", nil, color: nil, depth: true)
        pShadowSkin = make("shadow_skin_vs", nil, color: nil, depth: true)
        pShadowSkinDQ = make("shadow_skin_dq_vs", nil, color: nil, depth: true)
        pSSAO = make("fullscreen_vs", "ssao_fs", color: .r8Unorm, depth: false)
        pSSAOBlur = make("fullscreen_vs", "ssao_blur_fs", color: .r8Unorm, depth: false)
        postChain = PostChain(device: device, library: lib)
        pUI = make("ui_vs", "ui_fs", color: .bgra8Unorm, depth: false, blend: true)
        pUIImage = make("ui_vs", "ui_image_fs", color: .bgra8Unorm, depth: false, blend: true)
        pUIIcon = make("ui_vs", "ui_icon_fs", color: .bgra8Unorm, depth: false, blend: true)
        pSightMark = make("skin_vs", "sight_mark_fs", color: .rg8Unorm, depth: false)
        pSightMarkDQ = make("skin_dq_vs", "sight_mark_fs", color: .rg8Unorm, depth: false)
        // Smoke: at half size, premultiplied, and the same into how much of each pixel it hides. No depth attachment:
        // it reads the scene's depth to stop at. Then laid over the scene, premultiplied.
        if lib.functionNames.contains("smoke_fs") {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = fn("smoke_vs")
            d.fragmentFunction = fn("smoke_fs")
            for (i, format) in [MTLPixelFormat.rgba16Float, .r8Unorm].enumerated() {
                let a = d.colorAttachments[i]!
                a.pixelFormat = format
                a.isBlendingEnabled = true
                a.rgbBlendOperation = .add
                a.alphaBlendOperation = .add
                a.sourceRGBBlendFactor = .one
                a.sourceAlphaBlendFactor = .one
                a.destinationRGBBlendFactor = .oneMinusSourceAlpha
                a.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            pSmoke = try? device.makeRenderPipelineState(descriptor: d)
            pSmokeNoise = try? device.makeComputePipelineState(function: fn("smoke_noise_kernel"))
            pSmokeApply = make("fullscreen_vs", "smoke_apply_fs", color: .rgba16Float, depth: true, blend: true)
            if pSmoke == nil || pSmokeNoise == nil || pSmokeApply == nil { print("Smoke pipelines failed: smoke is not drawn") }
        }
        effects = EffectsRenderer(device: device, library: lib)
        return pUIImage != nil && pUIIcon != nil && pSightMark != nil && pSightMarkDQ != nil && pScene != nil && pSkin != nil && pSkinDQ != nil && pShadowSkinDQ != nil && pSky != nil && pParticle != nil && pShadow != nil && pShadowSkin != nil
            && pSSAO != nil && pSSAOBlur != nil && postChain != nil && pUI != nil
    }

    /// Lighting for the current map, and how much of the world the wide shadow cascade must cover.
    func apply(environment e: MapEnvironment, area: AABB) {
        environment = e
        postChain.cut()
        sunDirection = normalize(e.sunDirection)
        skyDome?.set(e)
        mapCenter = float3((area.min.x + area.max.x) * 0.5, 0, (area.min.z + area.max.z) * 0.5)
        mapRadius = length(float2(area.max.x - area.min.x, area.max.z - area.min.z)) * 0.5 + 8
    }

    /// Starts drawing a streamed city in place of a static map.
    func attach(city: CityModel) {
        guard let lib = library else { return }
        worldStream = WorldStream(device: device, queue: queue, library: lib, textures: textures, models: models, city: city)
    }

    func detachCity() {
        worldStream = nil
    }

    func clearMap() {
        mapVB = nil
        mapIB = nil
        mapChunks = []
        grove = nil
    }

    func setMap(vertices: [Vertex], indices: [UInt32], chunks: [MapChunk]) {
        mapVB = device.makeBuffer(bytes: vertices, length: vertices.count * MemoryLayout<Vertex>.stride, options: .storageModeShared)
        mapIB = device.makeBuffer(bytes: indices, length: indices.count * 4, options: .storageModeShared)
        mapChunks = chunks
        if ground == nil && chunks.contains(where: { $0.ground != nil }), let library { ground = GroundMaterials(device: device, queue: queue, library: library) }
    }

    private func ensureTargets(width: Int, height: Int) {
        if targetSize.w == width && targetSize.h == height { return }
        targetSize = (width, height)
        // Past 2880 wide it is drawn at 2560, and smaller again on the lower graphics steps; the HUD stays sharp (`final`).
        let scale: Float = (width > 2880 ? 2560 / Float(width) : 1) * quality.renderScale
        let w = Swift.max(Int(Float(width) * scale), 16), h = Swift.max(Int(Float(height) * scale), 16)

        func tex(_ f: MTLPixelFormat, _ w: Int, _ h: Int, shared: Bool = false) -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: w, height: h, mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]
            d.storageMode = shared ? .shared : .private
            return device.makeTexture(descriptor: d)!
        }
        hdr = tex(.rgba16Float, w, h)
        depth = tex(.depth32Float, w, h)
        let md = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: w, height: h, mipmapped: true)
        md.mipmapLevelCount = Swift.min(md.mipmapLevelCount, 5)
        md.usage = [.renderTarget, .shaderRead]
        md.storageMode = .private
        hdrMips = device.makeTexture(descriptor: md)!
        hdrCopy = hdrMips.makeTextureView(pixelFormat: .rgba16Float, textureType: .type2D, levels: 0..<1, slices: 0..<1)!
        depthCopy = tex(.depth32Float, w, h)
        final = tex(.bgra8Unorm, width, height, shared: true)
        sightMask = tex(.rg8Unorm, w, h)
        smokeHalf = tex(.rgba16Float, Swift.max(w / 2, 1), Swift.max(h / 2, 1))
        smokeCover = tex(.r8Unorm, Swift.max(w / 2, 1), Swift.max(h / 2, 1))
        if noSmoke == nil {
            let t = tex(.r8Unorm, 1, 1, shared: true)
            var zero: UInt8 = 0
            t.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &zero, bytesPerRow: 1)
            noSmoke = t
        }
        aoRaw = tex(.r8Unorm, w / 2, h / 2)
        aoBlur = tex(.r8Unorm, w / 2, h / 2)
    }

    // MARK: portraits

    /// The picture a character's portrait is drawn into. It is made once and redrawn on the frames that ask for it.
    func portraitTexture(_ id: String) -> MTLTexture {
        if let t = portraitTextures[id] { return t }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: Renderer.portraitSize, height: Renderer.portraitSize, mipmapped: true)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .private
        let t = device.makeTexture(descriptor: d)!
        portraitTextures[id] = t
        return t
    }

    private func renderPortraits(_ list: [PortraitRequest], into cb: MTLCommandBuffer) {
        guard !list.isEmpty else { return }
        if portraitDepth == nil {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: Renderer.portraitSize, height: Renderer.portraitSize, mipmapped: false)
            d.usage = .renderTarget
            d.storageMode = .private
            portraitDepth = device.makeTexture(descriptor: d)
        }
        let eye = float3(0, 1.42, 2.0)
        let view = float4x4.lookAt(eye: eye, target: float3(0.03, 1.36, 0), up: float3(0, 1, 0))
        let proj = float4x4.perspective(fovY: 30 * .pi / 180, aspect: 1, near: 0.05)
        // Moves everything far outside the shadow map, which the shader takes as fully lit.
        let noShadow = float4x4(translation: float3(1000, 0, 0))
        for p in list {
            var uniforms = FrameUniforms()
            uniforms.viewProj = proj * view
            uniforms.view = view
            uniforms.invViewProj = (proj * view).inverse
            uniforms.shadow = (noShadow, noShadow)
            uniforms.cameraPos = eye
            uniforms.sunDir = normalize(float3(-0.45, 0.75, 0.8))
            uniforms.sunColor = float3(2.7, 2.55, 2.35) * p.light
            uniforms.ambient = 0.62 * (0.6 + 0.4 * p.light)
            uniforms.fogDensity = 0
            uniforms.gfx.x = Float(GraphicsQuality.top)
            light?.fill(&uniforms, sky: skyTexture, size: float2(1200, 1200), sunlitGround: 0.25)
            // Light in the team's colour from behind on one side, white on the other, to lift them off the card.
            var lightPos = [float4](repeating: .zero, count: Int(MAX_DYNAMIC_LIGHTS))
            var lightCol = [float4](repeating: .zero, count: Int(MAX_DYNAMIC_LIGHTS))
            lightPos[0] = float4(-1.5, 1.8, -1.1, 7)
            lightCol[0] = float4(p.rim.x * 34, p.rim.y * 34, p.rim.z * 34, 0)
            lightPos[1] = float4(1.6, 1.5, -1.0, 7)
            lightCol[1] = float4(p.rim.x * 20 + 5, p.rim.y * 20 + 5, p.rim.z * 20 + 5, 0)
            uniforms.lightCount = 2
            withUnsafeMutableBytes(of: &uniforms.lightPos) { $0.copyBytes(from: lightPos.withUnsafeBytes { Array($0) }) }
            withUnsafeMutableBytes(of: &uniforms.lightColor) { $0.copyBytes(from: lightCol.withUnsafeBytes { Array($0) }) }

            let target = portraitTexture(p.id)
            let rp = MTLRenderPassDescriptor()
            rp.colorAttachments[0].texture = target
            rp.colorAttachments[0].loadAction = .clear
            rp.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            rp.colorAttachments[0].storeAction = .store
            rp.depthAttachment.texture = portraitDepth
            rp.depthAttachment.loadAction = .clear
            rp.depthAttachment.clearDepth = 0
            rp.depthAttachment.storeAction = .dontCare
            guard let enc = cb.makeRenderCommandEncoder(descriptor: rp) else { continue }
            enc.label = "portrait"
            enc.setFrontFacing(.counterClockwise)
            enc.setDepthStencilState(dsWrite)
            enc.setVertexBytes(&uniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)
            enc.setFragmentBytes(&uniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)
            enc.setFragmentTexture(skyTexture, index: 3)
            enc.setFragmentTexture(shadowTexture, index: 4)
            enc.setFragmentTexture(vmShadowTexture, index: 5)

            enc.setRenderPipelineState(p.skin.dualQuaternion ? pSkinDQ : pSkin)
            let (pb, po) = p.skin.dualQuaternion ? upload(Renderer.dualQuaternions(p.skin.palette)) : upload(p.skin.palette)
            enc.setVertexBuffer(p.skin.outfit.vertexBuffer, offset: 0, index: 0)
            enc.setVertexBuffer(p.skin.outfit.skinBuffer, offset: 0, index: 3)
            enc.setVertexBuffer(pb, offset: po, index: 4)
            bindHairChain(enc, p.skin.hairChain)
            for part in p.skin.outfit.parts {
                var u = DrawUniforms(model: p.skin.matrix, tint: part.tint, baked: p.skin.baked,
                                     metallic: part.material.metallic, roughness: part.material.roughness,
                                     useBaked: 1, normalStrength: part.material.normalStrength, alphaCut: part.alphaCut,
                                     specular: part.material.specular, viewModel: 0, subsurface: part.material.subsurface, rim: p.skin.rim, hair: part.hair,
                                     hairChain: part.sways && !p.skin.hairChain.isEmpty ? float4(1, 0, 0, 0) : .zero)
                u.cloak.z = part.material.people
                enc.setVertexBytes(&u, length: MemoryLayout<DrawUniforms>.stride, index: 2)
                enc.setFragmentBytes(&u, length: MemoryLayout<DrawUniforms>.stride, index: 2)
                enc.setFragmentTexture(part.material.albedo, index: 0)
                enc.setFragmentTexture(part.material.normal, index: 1)
                enc.setFragmentTexture(part.material.arm, index: 2)
                enc.setFragmentTexture(part.hairMask ?? part.material.albedo, index: 6)
                enc.setFragmentTexture(part.beardMask ?? part.material.albedo, index: 7)
                enc.setCullMode(part.twoSided ? .none : .back)
                enc.drawIndexedPrimitives(type: .triangle, indexCount: part.count, indexType: .uint32,
                                          indexBuffer: p.skin.outfit.indexBuffer, indexBufferOffset: part.start * 4)
            }

            enc.setRenderPipelineState(pScene)
            enc.setCullMode(.back)
            enc.setVertexBuffer(p.gun.model.vertexBuffer, offset: 0, index: 0)
            for sub in p.gun.model.submeshes {
                var u = DrawUniforms(model: p.gun.matrix, tint: p.gun.tint, baked: p.gun.baked,
                                     metallic: sub.material.metallic, roughness: sub.material.roughness,
                                     useBaked: 1, normalStrength: sub.material.normalStrength, alphaCut: 0,
                                     specular: sub.material.specular, viewModel: 0, subsurface: 0, rim: .zero, hair: .zero, hairChain: .zero)
                u.cloak.z = sub.material.people
                enc.setVertexBytes(&u, length: MemoryLayout<DrawUniforms>.stride, index: 2)
                enc.setFragmentBytes(&u, length: MemoryLayout<DrawUniforms>.stride, index: 2)
                enc.setFragmentTexture(sub.material.albedo, index: 0)
                enc.setFragmentTexture(sub.material.normal, index: 1)
                enc.setFragmentTexture(sub.material.arm, index: 2)
                enc.drawIndexedPrimitives(type: .triangle, indexCount: sub.indexCount, indexType: .uint32,
                                          indexBuffer: p.gun.model.indexBuffer, indexBufferOffset: sub.indexStart * 4)
            }
            enc.endEncoding()
            // The smaller levels smooth the edges when the picture is shown smaller than it was drawn.
            if let blit = cb.makeBlitCommandEncoder() {
                blit.generateMipmaps(for: target)
                blit.endEncoding()
            }
        }
    }

    // MARK: showcases

    /// The picture a showcase is drawn into, twice as wide as tall. Made once, redrawn on the frames that ask.
    func showcaseTexture(_ id: String) -> MTLTexture {
        if let t = showcaseTextures[id] { return t }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: Renderer.showcaseSize.width, height: Renderer.showcaseSize.height, mipmapped: true)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .private
        let t = device.makeTexture(descriptor: d)!
        showcaseTextures[id] = t
        return t
    }

    static let showcaseEye = float3(0, 0.12, 1.78)
    static let showcaseProjection = float4x4.perspective(fovY: 20 * .pi / 180, aspect: Float(showcaseSize.width) / Float(showcaseSize.height), near: 0.05)
    /// Where a showcase's camera puts a point: the picture's whole width and height are -1 to 1.
    static var showcaseViewProj: float4x4 { showcaseProjection * float4x4.lookAt(eye: showcaseEye, target: .zero, up: float3(0, 1, 0)) }

    /// Each showcase by itself on nothing, lit from in front and above with a light behind to pick out its edge.
    private func renderShowcases(_ list: [ShowcaseRequest], into cb: MTLCommandBuffer) {
        guard !list.isEmpty else { return }
        if showcaseDepth == nil {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: Renderer.showcaseSize.width, height: Renderer.showcaseSize.height, mipmapped: false)
            d.usage = .renderTarget
            d.storageMode = .private
            showcaseDepth = device.makeTexture(descriptor: d)
        }
        let eye = Renderer.showcaseEye
        let view = float4x4.lookAt(eye: eye, target: .zero, up: float3(0, 1, 0))
        let proj = Renderer.showcaseProjection
        let noShadow = float4x4(translation: float3(1000, 0, 0))
        for s in list {
            var uniforms = FrameUniforms()
            uniforms.viewProj = proj * view
            uniforms.view = view
            uniforms.invViewProj = (proj * view).inverse
            uniforms.shadow = (noShadow, noShadow)
            uniforms.cameraPos = eye
            uniforms.sunDir = normalize(float3(-0.35, 0.8, 0.75))
            uniforms.sunColor = float3(2.9, 2.75, 2.5)
            uniforms.ambient = 0.85
            uniforms.fogDensity = 0
            uniforms.gfx.x = Float(GraphicsQuality.top)
            light?.fill(&uniforms, sky: skyTexture, size: float2(1200, 1200), sunlitGround: 0.25)
            var lightPos = [float4](repeating: .zero, count: Int(MAX_DYNAMIC_LIGHTS))
            var lightCol = [float4](repeating: .zero, count: Int(MAX_DYNAMIC_LIGHTS))
            lightPos[0] = float4(-1.2, 0.7, -1.0, 6)
            lightCol[0] = float4(14, 15, 18, 0)
            lightPos[1] = float4(1.3, -0.5, 0.9, 6)
            lightCol[1] = float4(6, 5.5, 5, 0)
            uniforms.lightCount = 2
            withUnsafeMutableBytes(of: &uniforms.lightPos) { $0.copyBytes(from: lightPos.withUnsafeBytes { Array($0) }) }
            withUnsafeMutableBytes(of: &uniforms.lightColor) { $0.copyBytes(from: lightCol.withUnsafeBytes { Array($0) }) }

            let target = showcaseTexture(s.id)
            let rp = MTLRenderPassDescriptor()
            rp.colorAttachments[0].texture = target
            rp.colorAttachments[0].loadAction = .clear
            rp.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            rp.colorAttachments[0].storeAction = .store
            rp.depthAttachment.texture = showcaseDepth
            rp.depthAttachment.loadAction = .clear
            rp.depthAttachment.clearDepth = 0
            rp.depthAttachment.storeAction = .dontCare
            guard let enc = cb.makeRenderCommandEncoder(descriptor: rp) else { continue }
            enc.label = "showcase"
            enc.setFrontFacing(.counterClockwise)
            enc.setDepthStencilState(dsWrite)
            enc.setVertexBytes(&uniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)
            enc.setFragmentBytes(&uniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)
            enc.setFragmentTexture(skyTexture, index: 3)
            enc.setFragmentTexture(shadowTexture, index: 4)
            enc.setFragmentTexture(vmShadowTexture, index: 5)
            bindMechTextures(enc)
            enc.setRenderPipelineState(pScene)
            enc.setCullMode(.back)
            for item in s.items {
                enc.setVertexBuffer(item.model.vertexBuffer, offset: 0, index: 0)
                for sub in item.model.submeshes {
                    // Lit parts glow as they do in the world (the suit's seams): the light rides in `hairChain.w`.
                    let glow = sub.material.emissive.map { _ in sub.material.emissiveStrength * item.glow } ?? 0
                    var u = DrawUniforms(model: item.matrix, tint: item.tint, baked: item.baked,
                                         metallic: sub.material.metallic, roughness: sub.material.roughness,
                                         useBaked: 1, normalStrength: sub.material.normalStrength, alphaCut: 0,
                                         specular: sub.material.specular, viewModel: 0, subsurface: 0, rim: .zero, hair: .zero,
                                         hairChain: float4(0, item.redGlow, 0, glow))
                    u.mech = item.mech; u.mechSoot = item.mechSoot
                    u.cloak.z = sub.material.people
                    if let e = sub.material.emissive, glow > 0 { enc.setFragmentTexture(e, index: 8) }
                    enc.setVertexBytes(&u, length: MemoryLayout<DrawUniforms>.stride, index: 2)
                    enc.setFragmentBytes(&u, length: MemoryLayout<DrawUniforms>.stride, index: 2)
                    enc.setFragmentTexture(sub.material.albedo, index: 0)
                    enc.setFragmentTexture(sub.material.normal, index: 1)
                    enc.setFragmentTexture(sub.material.arm, index: 2)
                    enc.drawIndexedPrimitives(type: .triangle, indexCount: sub.indexCount, indexType: .uint32,
                                              indexBuffer: item.model.indexBuffer, indexBufferOffset: sub.indexStart * 4)
                }
            }
            for skin in s.skins {
                drawShowcaseSkin(skin, enc)
            }
            enc.endEncoding()
            if let blit = cb.makeBlitCommandEncoder() {
                blit.generateMipmaps(for: target)
                blit.endEncoding()
            }
        }
    }

    /// A posed body in a showcase, drawn as in the world: in the anti-mech suit, dark polished metal with its seams lit
    /// and the hair and whatever the suit covers left out.
    private func drawShowcaseSkin(_ skin: SkinItem, _ enc: MTLRenderCommandEncoder) {
        enc.setRenderPipelineState(skin.dualQuaternion ? pSkinDQ : pSkin)
        let (pb, po) = skin.dualQuaternion ? upload(Renderer.dualQuaternions(skin.palette)) : upload(skin.palette)
        enc.setVertexBuffer(skin.outfit.vertexBuffer, offset: 0, index: 0)
        enc.setVertexBuffer(skin.outfit.skinBuffer, offset: 0, index: 3)
        enc.setVertexBuffer(pb, offset: po, index: 4)
        bindHairChain(enc, skin.hairChain)
        for part in skin.outfit.parts {
            if skin.suit && (part.alphaCut > 0 || skin.suitHides.contains(part.name)) { continue }
            var u = DrawUniforms(model: skin.matrix, tint: part.tint, baked: skin.baked,
                                 metallic: part.material.metallic, roughness: part.material.roughness,
                                 useBaked: 1, normalStrength: part.material.normalStrength, alphaCut: part.alphaCut,
                                 specular: part.material.specular, viewModel: 0, subsurface: part.material.subsurface, rim: skin.rim, hair: part.hair,
                                 hairChain: part.sways && !skin.hairChain.isEmpty ? float4(1, 0, 0, 0) : .zero)
            u.cloak.z = skin.suit ? 0 : part.material.people
            if skin.suit {
                u.tint = float4(1, 1, 1, 1)
                u.metallic = 0.94
                u.roughness = 0.3
                u.subsurface = 0
                u.specular = 1
                u.normalStrength = part.material.normalStrength * 0.6
                u.hair = float4(0.05, 0.055, 0.065, -1 - simd_clamp(skin.suitGlow, 0, 1))
            }
            enc.setVertexBytes(&u, length: MemoryLayout<DrawUniforms>.stride, index: 2)
            enc.setFragmentBytes(&u, length: MemoryLayout<DrawUniforms>.stride, index: 2)
            enc.setFragmentTexture(part.material.albedo, index: 0)
            enc.setFragmentTexture(part.material.normal, index: 1)
            enc.setFragmentTexture(part.material.arm, index: 2)
            enc.setFragmentTexture(part.hairMask ?? part.material.albedo, index: 6)
            enc.setFragmentTexture(part.beardMask ?? part.material.albedo, index: 7)
            enc.setCullMode(part.twoSided ? .none : .back)
            enc.drawIndexedPrimitives(type: .triangle, indexCount: part.count, indexType: .uint32,
                                      indexBuffer: skin.outfit.indexBuffer, indexBufferOffset: part.start * 4)
        }
        enc.setCullMode(.back)
        enc.setRenderPipelineState(pScene)
    }

    // MARK: dynamic data ring

    private func alloc(_ bytes: Int) -> (MTLBuffer, Int) {
        let aligned = (ringOffset + 255) & ~255
        precondition(aligned + bytes <= ringSize, "per-frame ring buffer exhausted")
        ringOffset = aligned + bytes
        return (ring[ringIndex], aligned)
    }

    /// Makes the cube of noise smoke billows by (`smoke_noise_kernel`), once.
    private func makeSmokeNoise(_ cb: MTLCommandBuffer) {
        guard smokeNoise == nil, let k = pSmokeNoise else { return }
        let d = MTLTextureDescriptor()
        d.textureType = .type3D
        d.pixelFormat = .rg8Unorm
        d.width = 64
        d.height = 64
        d.depth = 64
        d.usage = [.shaderRead, .shaderWrite]
        d.storageMode = .private
        guard let t = device.makeTexture(descriptor: d), let ce = cb.makeComputeCommandEncoder() else { return }
        ce.label = "smoke noise"
        ce.setComputePipelineState(k)
        ce.setTexture(t, index: 0)
        ce.dispatchThreads(MTLSize(width: 64, height: 64, depth: 64), threadsPerThreadgroup: MTLSize(width: 4, height: 4, depth: 4))
        ce.endEncoding()
        smokeNoise = t
    }

    private func upload<T>(_ array: [T]) -> (MTLBuffer, Int) {
        let n = array.count * MemoryLayout<T>.stride
        let (b, o) = alloc(n)
        array.withUnsafeBytes { src in
            if let base = src.baseAddress { (b.contents() + o).copyMemory(from: base, byteCount: n) }
        }
        return (b, o)
    }

    private func uploadBytes(_ bytes: UnsafeRawBufferPointer) -> (MTLBuffer, Int) {
        let (b, o) = alloc(bytes.count)
        if let base = bytes.baseAddress { (b.contents() + o).copyMemory(from: base, byteCount: bytes.count) }
        return (b, o)
    }

    // MARK: frame

    private func cascadeMatrix(center: float3, radius: Float) -> float4x4 {
        let view = float4x4.lookAt(eye: center + sunDirection * 180, target: center, up: float3(0, 1, 0))
        // Snap to whole shadow-map texels so edges do not crawl as the camera moves.
        let texelWorld = radius * 2 / Float(shadowSize)
        var c = view.transformPoint(center)
        c.x = (c.x / texelWorld).rounded() * texelWorld
        c.y = (c.y / texelWorld).rounded() * texelWorld
        let proj = float4x4.ortho(left: c.x - radius, right: c.x + radius, bottom: c.y - radius, top: c.y + radius, near: 1, far: 400)
        return proj * view
    }

    /// A shadow cascade for the big map: `radius` round `center`, its light `back` metres up toward the sun, deep
    /// enough for the tallest tower.
    private func streamCascade(center: float3, radius: Float, back: Float) -> float4x4 {
        // The light's orientation doesn't move with the camera, so the map's texels can be snapped to a fixed grid
        // and its edges don't crawl.
        let view = float4x4.lookAt(eye: sunDirection, target: .zero, up: abs(sunDirection.y) > 0.95 ? float3(1, 0, 0) : float3(0, 1, 0))
        let texelWorld = radius * 2 / Float(shadowSize)
        var c = view.transformPoint(center)
        c.x = (c.x / texelWorld).rounded() * texelWorld
        c.y = (c.y / texelWorld).rounded() * texelWorld
        let depth = -c.z
        let proj = float4x4.ortho(left: c.x - radius, right: c.x + radius, bottom: c.y - radius, top: c.y + radius, near: depth - back, far: depth + back)
        return proj * view
    }

    private func visible(_ item: DrawItem, view: float4x4, cosCone: Float) -> Bool {
        let bb = item.model.bounds
        let s = length(item.matrix.columns.0)
        return sphereVisible(item.matrix.transformPoint(bb.center), radius: length(bb.size) * 0.5 * Swift.max(s, 1), view: view, cosCone: cosCone)
    }

    private func sphereVisible(_ center: float3, radius r: Float, view: float4x4, cosCone: Float) -> Bool {
        let c = view.transformPoint(center)
        let d = length(c)
        if d <= r { return true }
        // Forward is -Z in view space; widen the cone by the sphere's angular radius.
        let sinR = r / d
        let cosAngle = -c.z / d
        let sinCone = sqrt(1 - cosCone * cosCone)
        let cosR = sqrt(Swift.max(0, 1 - sinR * sinR))
        return cosAngle > cosCone * cosR - sinCone * sinR
    }

    private func drawMesh(_ enc: MTLRenderCommandEncoder, model: Model, depthOnly: Bool) {
        enc.setVertexBuffer(model.vertexBuffer, offset: 0, index: 0)
        for sub in model.submeshes {
            if !depthOnly {
                enc.setFragmentTexture(sub.material.albedo, index: 0)
                enc.setFragmentTexture(sub.material.normal, index: 1)
                enc.setFragmentTexture(sub.material.arm, index: 2)
            }
            enc.drawIndexedPrimitives(type: .triangle, indexCount: sub.indexCount, indexType: .uint32,
                                      indexBuffer: model.indexBuffer, indexBufferOffset: sub.indexStart * 4)
        }
    }

    /// The mechs' wear and stencils (Shaders/Gfx/Mech.msl), for `scene_fs`.
    private func bindMechTextures(_ enc: MTLRenderCommandEncoder) {
        let dir = AssetPath.root.appendingPathComponent("textures")
        enc.setFragmentTexture(textures.load(dir.appendingPathComponent("mech_grunge.png"), srgb: false), index: 10)
        enc.setFragmentTexture(textures.load(dir.appendingPathComponent("mech_decals.png"), srgb: false), index: 11)
    }

    private func drawUniforms(_ item: DrawItem) -> DrawUniforms {
        DrawUniforms(model: item.matrix, tint: item.tint, baked: item.baked, metallic: 1, roughness: 1, useBaked: item.vertexLight ? 0 : 1, normalStrength: 1, alphaCut: 0,
                     specular: 1, viewModel: 0, subsurface: 0, rim: .zero, hair: .zero, hairChain: .zero)
    }

    /// Each joint's skinning transform as a dual quaternion, two float4 per joint: the rotation, then the dual part,
    /// which carries the translation. Only right for rigid transforms.
    /// Every skinned draw reads a hair chain at vertex buffer 5: the soldier's, or nothing that moves anything.
    private func bindHairChain(_ enc: MTLRenderCommandEncoder, _ chain: [float4]) {
        var c = chain.count == Int(HAIR_SEGMENTS) * 3 ? chain : [float4](repeating: float4(0, 0, 0, 1), count: Int(HAIR_SEGMENTS) * 3)
        enc.setVertexBytes(&c, length: c.count * MemoryLayout<float4>.stride, index: 5)
    }

    static func dualQuaternions(_ palette: [float4x4]) -> [float4] {
        var out: [float4] = []
        out.reserveCapacity(palette.count * 2)
        for m in palette {
            let r = simd_normalize(simd_quatf(m))
            let t = m.translation
            let d = simd_quatf(ix: t.x, iy: t.y, iz: t.z, r: 0) * r
            out.append(float4(r.imag, r.real))
            out.append(float4(d.imag * 0.5, d.real * 0.5))
        }
        return out
    }

    /// The sun's view of the first-person gun and arms: a box a little over a metre across, centred where they are
    /// held, below and ahead of the eye.
    private func viewModelShadowMatrix(_ f: RenderFrame, forward: float3) -> float4x4 {
        let right = normalize(cross(forward, float3(0, 1, 0)))
        let up = cross(right, forward)
        let center = f.eye + forward * 0.42 + right * 0.08 - up * 0.13
        let view = float4x4.lookAt(eye: center + sunDirection * 2, target: center, up: abs(sunDirection.y) > 0.95 ? forward : float3(0, 1, 0))
        let r: Float = 0.62
        return float4x4.ortho(left: -r, right: r, bottom: -r, top: r, near: 0.4, far: 3.6) * view
    }

    /// When the last frame's work on the CPU began, after waiting for a free frame slot (for frame timing).
    private(set) var frameBuildStart: CFTimeInterval = 0

    func render(frame f: RenderFrame, width: Int, height: Int) -> MTLCommandBuffer? {
        inflight.wait()
        frameBuildStart = CACurrentMediaTime()
        ensureTargets(width: width, height: height)
        guard let cb = queue.makeCommandBuffer() else {
            inflight.signal()
            return nil
        }
        let sem = inflight
        cb.addCompletedHandler { _ in sem.signal() }
        ringIndex = (ringIndex + 1) % ring.count
        ringOffset = 0

        if let sky = skyDome {
            sky.prepare(cb, eye: f.eye, time: f.time, step: quality.step)
            if let d = sky.dome { skyTexture = d }
            light?.skyMade = sky.made
        }

        // Lightning lights the scene from where it strikes, as the sun does, for as long as it flashes.
        let sunAsSet = sunDirection
        defer { sunDirection = sunAsSet }
        let flash = Swift.max(f.lightning.w, 0)
        let toward = float3(f.lightning.x, f.lightning.y, f.lightning.z)
        if flash > 0, length(toward) > 0.01 { sunDirection = normalize(toward) }

        // Camera ---------------------------------------------------------------------
        let aspect = Float(hdr.width) / Float(hdr.height)
        let forward = viewForward(yaw: f.yaw, pitch: f.pitch)
        var up = float3(0, 1, 0)
        if f.roll != 0 {
            let right = normalize(cross(forward, up))
            up = up * cos(f.roll) + right * sin(f.roll)
        }
        let view = float4x4.lookAt(eye: f.eye, target: f.eye + forward, up: up)
        let near: Float = 0.05
        let proj = float4x4.perspective(fovY: f.fovY, aspect: aspect, near: near)
        let viewProj = proj * view
        let vmProj = float4x4.perspective(fovY: f.vmFovY, aspect: aspect, near: 0.02)
        // z' = 0.45 z + 0.55 w, so everything lands in the depth range [0.55, 1].
        let squeeze = float4x4(columns: (float4(1, 0, 0, 0), float4(0, 1, 0, 0), float4(0, 0, 0.45, 0), float4(0, 0, 0.55, 1)))
        // This frame drawn a fraction of a pixel to one side, to gather its edges from many (`PostChain`).
        let shifted = postChain.begin(f, width: hdr.width, height: hdr.height, view: view, proj: proj, gunProj: squeeze * vmProj, forward: forward, step: quality.step)
        var glints: [(buffer: MTLBuffer, offset: Int, count: Int, gun: Bool)] = []

        var c0 = cascadeMatrix(center: f.eye + float3(forward.x, 0, forward.z) * 12, radius: 30)
        var c1 = cascadeMatrix(center: mapCenter, radius: mapRadius)
        // The normal offsets against acne are a texel or so: bigger on a coarser map.
        let texelScale = Float(GraphicsQuality.best.shadowSize) / Float(shadowSize)
        var shadowParams = float4(26, 0.02 * texelScale, 0.06 * texelScale, 0)
        var shadowDepthBias = float2(0.0004, 0.0004)
        var cascadeReach: [Float] = [60, 400]
        var cMid: float4x4?
        var shadowMid = float4.zero
        var overhead: float4x4?
        var wideKept = false
        if quality.step < 3 { wideShadow = nil }
        // (High over the ground there is nothing for the volume of light round the eye to hold.)
        var lightVolume: Float = quality.step >= 3 ? 1 : 0
        if worldStream == nil, quality.step >= 3 { overhead = light?.overheadPass(eye: f.eye) }
        if let ws = worldStream {
            // Cascades that follow the camera: a sharp one for the first thirty metres, a wide one past it that
            // reaches further the higher the eye is above the ground.
            let groundBelow = ws.city.heightAt(f.eye.x, f.eye.z)
            var far1 = simd_clamp((f.eye.y - groundBelow) * 2.2 + 320, 380, 1700) * quality.shadowDistance
            // At the top two steps the wide one reaches twice as far, and a middle one keeps what is nearer sharp.
            if quality.step >= 3 { far1 *= far1 < 900 ? 2.2 : 1.5 }
            let r0: Float = 34, r1 = far1 * 0.62
            let back0: Float = 260, back1 = r1 + 450
            c0 = streamCascade(center: f.eye + forward * 15, radius: r0, back: back0)
            c1 = streamCascade(center: f.eye + forward * far1 * 0.48, radius: r1, back: back1)
            let texel1 = r1 * 2 / Float(shadowSize)
            shadowParams = float4(29, 0.03 * texelScale, texel1 * 1.6, 0)
            shadowDepthBias = float2(0.06 / (back0 * 2), (0.25 + texel1) / (back1 * 2))
            cascadeReach = [r0 + 40, r1 + 200]
            if quality.step >= 3 {
                let rm: Float = 92, backM: Float = 320
                cMid = streamCascade(center: f.eye + forward * 58, radius: rm, back: backM)
                shadowMid = float4(108, 0.07, 0.12 / (backM * 2), 1)
                cascadeReach.append(rm + 90)
                let centre = f.eye + forward * far1 * 0.48, texture = ObjectIdentifier(shadowTexture), world = ObjectIdentifier(ws)
                if var w = wideShadow, w.age < 4, distance(w.centre, centre) < r1 * 0.06, abs(w.radius - r1) < r1 * 0.04,
                   dot(w.sun, sunDirection) > 0.99999, w.texture == texture, w.world == world {
                    c1 = w.matrix
                    shadowParams.z = w.push
                    shadowDepthBias.y = w.bias
                    w.age += 1
                    wideShadow = w
                    wideKept = true
                } else {
                    wideShadow = WideShadow(matrix: c1, push: shadowParams.z, bias: shadowDepthBias.y, radius: r1, centre: centre, sun: sunDirection,
                                            age: 1, texture: texture, world: world)
                }
            }
            ws.debris = f.debris
            // (The volume of light round the eye needs what stands there from above, now and then.)
            lightVolume *= 1 - simd_smoothstep(55, 75, f.eye.y - groundBelow)
            if lightVolume > 0 { overhead = light?.overheadPass(eye: f.eye) }
            ws.props?.loose = f.looseProps
            ws.vegetation?.treeDetail = quality.treeDetail
            ws.vegetation?.setGrass(step: quality.step, sky: skyTexture, shadowMap: shadowTexture, pictureHeight: Float(height) * quality.renderScale)
            ws.props?.step = quality.step
            ws.lowStep = quality.step < 3
            ws.prepare(eye: f.eye, viewProj: viewProj, cascades: [c0, c1] + (cMid.map { [$0] } ?? []) + (overhead.map { [$0] } ?? []), cascadeReach: cascadeReach + (overhead == nil ? [] : [190]), time: f.time)
        }
        grove?.prepare(eye: f.eye, viewProj: viewProj, planes: WorldStream.Frustum(viewProj).planes, detail: quality.treeDetail, fineShade: quality.step >= 3, time: f.time)
        let hasViewModel = !f.vmItems.isEmpty || !f.vmSkins.isEmpty
        let vmShadow = viewModelShadowMatrix(f, forward: forward)

        var uniforms = FrameUniforms()
        uniforms.viewProj = shifted * viewProj
        uniforms.view = view
        uniforms.invViewProj = (shifted * viewProj).inverse
        uniforms.shadow = (c0, c1)
        uniforms.vmShadow = vmShadow
        uniforms.cameraPos = f.eye
        uniforms.sunDir = sunDirection
        uniforms.sunColor = LightField.sun(environment.sunColor) + float3(0.78, 0.84, 1.0) * (flash * 5)
        uniforms.fogColor = environment.fogColor * (1 + flash * 1.6)
        uniforms.fogDensity = environment.fogDensity
        uniforms.ambient = environment.ambient * (1 + flash * 1.6)
        uniforms.weather = float4(environment.wet, environment.rain, environment.cityLights, flash)
        uniforms.gfx = float4(Float(quality.step), 0, 0, 0)
        light?.fill(&uniforms, sky: skyTexture, size: float2(Float(hdr.width), Float(hdr.height)))
        uniforms.shadowMid = cMid ?? .identity
        uniforms.shadowMidParams = shadowMid
        // (The rails and rungs on the mechs, coat 12 in `Shaders/Gfx/Mech.msl`: for the two top steps.)
        if quality.step < 3 { f.items.removeAll { $0.mech.x == 12 } }
        worldStream?.interiors?.apply(to: &uniforms)
        if !f.cityLamps.isEmpty {
            var pos = [float4](repeating: .zero, count: Int(CITY_LAMPS)), col = pos
            for (k, l) in f.cityLamps.prefix(Int(CITY_LAMPS)).enumerated() {
                pos[k] = float4(l.position, l.radius)
                col[k] = float4(l.color, 0)
            }
            withUnsafeMutableBytes(of: &uniforms.lampPos) { $0.copyBytes(from: pos.withUnsafeBytes { Array($0) }) }
            withUnsafeMutableBytes(of: &uniforms.lampColor) { $0.copyBytes(from: col.withUnsafeBytes { Array($0) }) }
            uniforms.lampInfo = float4(Float(Swift.min(f.cityLamps.count, Int(CITY_LAMPS))), 0, 0, 0)
        }
        if !f.torches.isEmpty {
            var pos = [float4](repeating: .zero, count: Int(TORCHES)), dir = pos, col = pos
            let near = f.torches.sorted { length($0.position - f.eye) < length($1.position - f.eye) }
            for (k, t) in near.prefix(Int(TORCHES)).enumerated() {
                pos[k] = float4(t.position, t.range)
                dir[k] = float4(normalize(t.direction), t.cosOuter)
                col[k] = float4(t.color, t.cosInner)
            }
            withUnsafeMutableBytes(of: &uniforms.torchPos) { $0.copyBytes(from: pos.withUnsafeBytes { Array($0) }) }
            withUnsafeMutableBytes(of: &uniforms.torchDir) { $0.copyBytes(from: dir.withUnsafeBytes { Array($0) }) }
            withUnsafeMutableBytes(of: &uniforms.torchColor) { $0.copyBytes(from: col.withUnsafeBytes { Array($0) }) }
            uniforms.torchInfo = float4(Float(Swift.min(f.torches.count, Int(TORCHES))), 0, 0, 0)
        }
        uniforms.time = f.time
        uniforms.shadowParams = shadowParams
        uniforms.shadowDepthBias = shadowDepthBias
        var ruin = HexRuinUniforms()
        ruin.board = f.hexBoard
        ruin.time = float4(f.time, 0, 0, 0)
        if f.hexBoard.w > 0.5 {
            withUnsafeMutableBytes(of: &ruin.struck) { $0.copyBytes(from: f.hexStruck.withUnsafeBytes { Array($0) }) }
            withUnsafeMutableBytes(of: &ruin.base) { $0.copyBytes(from: f.hexBase.withUnsafeBytes { Array($0) }) }
        }
        uniforms.hexRuin = ruin
        worldStream?.hexRuin = ruin
        if worldStream != nil {
            // Thinning with height: about the map's haze at the river, half that 170 m up.
            uniforms.heightFog = float4(environment.fogDensity * 1.1, 0.004, 1, 0)
        }
        skyDome?.fill(&uniforms, flash: flash)
        let tanHalf = tan(f.fovY * 0.5)
        night.update(&uniforms, frame: f, environment: environment, forward: forward, cosCone: 1 / (1 + tanHalf * tanHalf * (1 + aspect * aspect)).squareRoot(),
                     step: quality.step)
        var lightPos = [float4](repeating: .zero, count: Int(MAX_DYNAMIC_LIGHTS))
        var lightCol = [float4](repeating: .zero, count: Int(MAX_DYNAMIC_LIGHTS))
        var nLights = 0
        // More than the shaders take (a battle's worth of muzzle flashes, plasma bolts and fires): the nearest to the eye.
        let eye = f.eye
        let lights = f.lights.count <= Int(MAX_DYNAMIC_LIGHTS) ? f.lights
            : f.lights.sorted { length($0.position - eye) - $0.radius < length($1.position - eye) - $1.radius }
        for l in lights.prefix(Int(MAX_DYNAMIC_LIGHTS)) {
            lightPos[nLights] = float4(l.position.x, l.position.y, l.position.z, l.radius)
            lightCol[nLights] = float4(l.color.x, l.color.y, l.color.z, 0)
            nLights += 1
        }
        uniforms.lightCount = Int32(nLights)
        withUnsafeMutableBytes(of: &uniforms.lightPos) { $0.copyBytes(from: lightPos.withUnsafeBytes { Array($0) }) }
        withUnsafeMutableBytes(of: &uniforms.lightColor) { $0.copyBytes(from: lightCol.withUnsafeBytes { Array($0) }) }

        // Palettes uploaded once, shared between shadow and scene passes
        var skinBuffers: [(MTLBuffer, Int)] = []
        for s in f.skins { skinBuffers.append(s.dualQuaternion ? upload(Renderer.dualQuaternions(s.palette)) : upload(s.palette)) }
        var vmSkinBuffers: [(MTLBuffer, Int)] = []
        for s in f.vmSkins { vmSkinBuffers.append(s.dualQuaternion ? upload(Renderer.dualQuaternions(s.palette)) : upload(s.palette)) }

        // Shadow cascades ------------------------------------------------------------
        for (slice, matrix) in ([c0, c1] + (cMid.map { [$0] } ?? [])).enumerated() where !(slice == 1 && wideKept) {
            let rp = MTLRenderPassDescriptor()
            rp.depthAttachment.texture = shadowTexture
            rp.depthAttachment.slice = slice
            rp.depthAttachment.loadAction = .clear
            rp.depthAttachment.clearDepth = 1
            rp.depthAttachment.storeAction = .store
            guard let enc = cb.makeRenderCommandEncoder(descriptor: rp) else { continue }
            enc.label = "shadow\(slice)"
            enc.setDepthStencilState(dsShadow)
            enc.setDepthBias(1.0, slopeScale: 1.5, clamp: 0.01)
            enc.setDepthClipMode(.clamp)
            enc.setCullMode(.none)
            var lightVP = matrix
            enc.setVertexBytes(&lightVP, length: MemoryLayout<float4x4>.stride, index: 1)
            enc.setRenderPipelineState(pShadow)
            var identityDraw = DrawUniforms(model: .identity, tint: .one, baked: .zero, metallic: 1, roughness: 1, useBaked: 0, normalStrength: 1, alphaCut: 0,
                                            specular: 1, viewModel: 0, subsurface: 0, rim: .zero, hair: .zero, hairChain: .zero)
            if let vb = mapVB, let ib = mapIB {
                enc.setVertexBytes(&identityDraw, length: MemoryLayout<DrawUniforms>.stride, index: 2)
                enc.setVertexBuffer(vb, offset: 0, index: 0)
                for c in mapChunks {
                    enc.drawIndexedPrimitives(type: .triangle, indexCount: c.indexCount, indexType: .uint32,
                                              indexBuffer: ib, indexBufferOffset: c.indexStart * 4)
                }
            }
            if let ws = worldStream {
                ws.encodeShadow(enc, cascade: slice, lightVP: matrix)
                enc.setRenderPipelineState(pShadow)
                enc.setVertexBytes(&lightVP, length: MemoryLayout<float4x4>.stride, index: 1)
            }
            if let grove {
                grove.encodeShadow(enc, cascade: slice, lightVP: matrix)
                enc.setRenderPipelineState(pShadow)
                enc.setVertexBytes(&lightVP, length: MemoryLayout<float4x4>.stride, index: 1)
            }
            for item in f.items where item.castsShadow {
                var u = drawUniforms(item)
                enc.setVertexBytes(&u, length: MemoryLayout<DrawUniforms>.stride, index: 2)
                drawMesh(enc, model: item.model, depthOnly: true)
            }
            // The close-up cascade only reaches so far, and a far-off soldier's shadow can't be seen in the wide one.
            let shadowReach: Float = slice == 0 ? 50 : (slice == 1 ? 75 : 120)
            for (i, s) in f.skins.enumerated() where s.castsShadow && length(s.matrix.translation - f.eye) < shadowReach {
                enc.setRenderPipelineState(s.dualQuaternion ? pShadowSkinDQ : pShadowSkin)
                // Only the hair's vertices bend (the rest follow nothing: `lg` is 0), so the whole outfit can take the chain.
                var u = DrawUniforms(model: s.matrix, tint: .one, baked: .zero, metallic: 1, roughness: 1, useBaked: 1, normalStrength: 0, alphaCut: 0,
                                     specular: 1, viewModel: 0, subsurface: 0, rim: .zero, hair: .zero,
                                     hairChain: s.hairChain.isEmpty ? .zero : float4(1, 0, 0, 0))
                enc.setVertexBytes(&u, length: MemoryLayout<DrawUniforms>.stride, index: 2)
                enc.setVertexBuffer(s.outfit.vertexBuffer, offset: 0, index: 0)
                enc.setVertexBuffer(s.outfit.skinBuffer, offset: 0, index: 3)
                enc.setVertexBuffer(skinBuffers[i].0, offset: skinBuffers[i].1, index: 4)
                bindHairChain(enc, s.hairChain)
                for part in s.outfit.parts where part.castsShadow && !(s.suit && s.suitHides.contains(part.name)) && !(s.zombie?.hides(part) ?? false) {
                    enc.drawIndexedPrimitives(type: .triangle, indexCount: part.count, indexType: .uint32,
                                              indexBuffer: s.outfit.indexBuffer, indexBufferOffset: part.start * 4)
                }
            }
            enc.endEncoding()
        }

        if let m = overhead, let target = light?.overhead {
            for slice in 0..<2 {
                let rp = MTLRenderPassDescriptor()
                rp.depthAttachment.texture = target
                rp.depthAttachment.slice = slice
                rp.depthAttachment.loadAction = .clear
                rp.depthAttachment.clearDepth = 1
                rp.depthAttachment.storeAction = .store
                guard let enc = cb.makeRenderCommandEncoder(descriptor: rp) else { continue }
                enc.label = "overhead"
                enc.setDepthStencilState(dsShadow)
                enc.setCullMode(.none)
                var lightVP = m
                enc.setVertexBytes(&lightVP, length: MemoryLayout<float4x4>.stride, index: 1)
                if let ws = worldStream {
                    if slice == 0 { ws.encodeShadow(enc, cascade: 3, lightVP: m) } else { ws.encodeOverheadTrees(enc, lightVP: m) }
                    enc.endEncoding()
                    continue
                }
                enc.setRenderPipelineState(pShadow)
                if slice == 0, let vb = mapVB, let ib = mapIB {
                    var u = DrawUniforms(model: .identity, tint: .one, baked: .zero, metallic: 1, roughness: 1, useBaked: 0, normalStrength: 1, alphaCut: 0,
                                         specular: 1, viewModel: 0, subsurface: 0, rim: .zero, hair: .zero, hairChain: .zero)
                    enc.setVertexBytes(&u, length: MemoryLayout<DrawUniforms>.stride, index: 2)
                    enc.setVertexBuffer(vb, offset: 0, index: 0)
                    for c in mapChunks {
                        enc.drawIndexedPrimitives(type: .triangle, indexCount: c.indexCount, indexType: .uint32, indexBuffer: ib, indexBufferOffset: c.indexStart * 4)
                    }
                }
                enc.endEncoding()
            }
        }
        if lightVolume > 0 {
            light?.encodeBounce(cb, uniforms: &uniforms, shadow: shadowTexture, eye: f.eye, world: worldStream, flash: flash > 0, shadowKept: wideKept)
            uniforms.bounceBox.w *= lightVolume
        }

        // The first-person gun and arms, from the sun, into their own map ---------------
        do {
            let rp = MTLRenderPassDescriptor()
            rp.depthAttachment.texture = vmShadowTexture
            rp.depthAttachment.loadAction = .clear
            rp.depthAttachment.clearDepth = 1
            rp.depthAttachment.storeAction = .store
            if let enc = cb.makeRenderCommandEncoder(descriptor: rp) {
                enc.label = "vmShadow"
                if hasViewModel {
                    enc.setDepthStencilState(dsShadow)
                    enc.setDepthBias(0.5, slopeScale: 1.2, clamp: 0.002)
                    enc.setDepthClipMode(.clamp)
                    enc.setCullMode(.none)
                    var lightVP = vmShadow
                    enc.setVertexBytes(&lightVP, length: MemoryLayout<float4x4>.stride, index: 1)
                    enc.setRenderPipelineState(pShadow)
                    for item in f.vmItems {
                        var u = drawUniforms(item)
                        enc.setVertexBytes(&u, length: MemoryLayout<DrawUniforms>.stride, index: 2)
                        drawMesh(enc, model: item.model, depthOnly: true)
                    }
                    for (i, s) in f.vmSkins.enumerated() {
                        enc.setRenderPipelineState(s.dualQuaternion ? pShadowSkinDQ : pShadowSkin)
                        var u = DrawUniforms(model: s.matrix, tint: .one, baked: .zero, metallic: 1, roughness: 1, useBaked: 1, normalStrength: 0, alphaCut: 0,
                                             specular: 1, viewModel: 1, subsurface: 0, rim: .zero, hair: .zero, hairChain: .zero)
                        enc.setVertexBytes(&u, length: MemoryLayout<DrawUniforms>.stride, index: 2)
                        enc.setVertexBuffer(s.outfit.vertexBuffer, offset: 0, index: 0)
                        enc.setVertexBuffer(s.outfit.skinBuffer, offset: 0, index: 3)
                        enc.setVertexBuffer(vmSkinBuffers[i].0, offset: vmSkinBuffers[i].1, index: 4)
                        bindHairChain(enc, [])
                        for part in s.outfit.parts {
                            enc.drawIndexedPrimitives(type: .triangle, indexCount: part.count, indexType: .uint32,
                                                      indexBuffer: s.outfit.indexBuffer, indexBufferOffset: part.start * 4)
                        }
                    }
                }
                enc.endEncoding()
            }
        }

        // The cube of noise smoke billows by, made the first time there is any (before the scene's pass begins).
        if !f.smokes.isEmpty || smokeNoise == nil { makeSmokeNoise(cb) }

        // Scene ----------------------------------------------------------------------
        let rp = MTLRenderPassDescriptor()
        rp.colorAttachments[0].texture = hdr
        rp.colorAttachments[0].loadAction = .clear
        rp.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        rp.colorAttachments[0].storeAction = .store
        rp.depthAttachment.texture = depth
        rp.depthAttachment.loadAction = .clear
        rp.depthAttachment.clearDepth = 0
        rp.depthAttachment.storeAction = .store
        guard var enc = cb.makeRenderCommandEncoder(descriptor: rp) else { return cb }
        enc.label = "scene"
        plain?.begin(step: quality.step)
        defer { PlainPipelines.on = false }
        light?.use(enc)
        night.use(enc)
        worldStream?.interiors?.use(enc)
        enc.setFrontFacing(.counterClockwise)
        enc.setCullMode(.back)
        enc.setDepthStencilState(dsWrite)
        enc.setLitPipeline(pScene)
        enc.setVertexBytes(&uniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)
        enc.setFragmentBytes(&uniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)
        enc.setFragmentTexture(skyTexture, index: 3)
        enc.setFragmentTexture(shadowTexture, index: 4)
        enc.setFragmentTexture(vmShadowTexture, index: 5)
        bindMechTextures(enc)

        if let vb = mapVB, let ib = mapIB {
            var u = DrawUniforms(model: .identity, tint: .one, baked: .zero, metallic: 1, roughness: 1, useBaked: 0, normalStrength: 1, alphaCut: 0,
                                 specular: 1, viewModel: 0, subsurface: 0, rim: .zero, hair: .zero, hairChain: .zero)
            enc.setVertexBytes(&u, length: MemoryLayout<DrawUniforms>.stride, index: 2)
            enc.setFragmentBytes(&u, length: MemoryLayout<DrawUniforms>.stride, index: 2)
            enc.setVertexBuffer(vb, offset: 0, index: 0)
            for c in mapChunks {
                let natural = c.ground != nil && ground?.begin(enc, pGround, kind: c.ground ?? 0) == true
                defer { if natural { enc.setLitPipeline(pScene) } }
                enc.setFragmentTexture(c.material.albedo, index: 0)
                enc.setFragmentTexture(c.material.normal, index: 1)
                enc.setFragmentTexture(c.material.arm, index: 2)
                enc.drawIndexedPrimitives(type: .triangle, indexCount: c.indexCount, indexType: .uint32,
                                          indexBuffer: ib, indexBufferOffset: c.indexStart * 4)
            }
        }

        if let ws = worldStream {
            ws.encodeScene(enc)
            night.encodeSigns(enc)
            enc.setLitPipeline(pScene)
            enc.setCullMode(.back)
            enc.setDepthStencilState(dsWrite)
        }
        if let grove {
            grove.encodeScene(enc)
            enc.setLitPipeline(pScene)
        }

        let halfH = f.fovY * 0.5
        let halfW = atan(tan(halfH) * aspect)
        let cone = atan(sqrt(tan(halfH) * tan(halfH) + tan(halfW) * tan(halfW)))
        let cosCone = cos(cone)
        func drawItems(_ list: [DrawItem], cull: Bool, viewModel: Bool = false) {
            bindMechTextures(enc)       // (again: the city's façades use the same places for their own)
            for item in list {
                if !item.visibleInScene || (cull && !visible(item, view: view, cosCone: cosCone)) { continue }
                // Cloaked: drawn over the rest, below.
                if item.cloak > 0 && !viewModel { continue }
                for sub in item.model.submeshes {
                    // A model's own light rides in `hairChain.w`, which nothing unskinned uses (`scene_fs`); how red, in `.y`.
                    let glow = sub.material.emissive.map { _ in sub.material.emissiveStrength * item.glow } ?? 0
                    var u = DrawUniforms(model: item.matrix, tint: item.tint, baked: item.baked,
                                         metallic: sub.material.metallic, roughness: sub.material.roughness,
                                         useBaked: item.vertexLight ? 0 : 1, normalStrength: sub.material.normalStrength, alphaCut: 0,
                                         specular: sub.material.specular, viewModel: viewModel ? 1 : 0, subsurface: 0, rim: .zero, hair: .zero,
                                         hairChain: float4(0, item.redGlow, 0, glow))
                    u.mech = item.mech; u.mechSoot = item.mechSoot
                    u.cloak.z = sub.material.people
                    if let e = sub.material.emissive, glow > 0 { enc.setFragmentTexture(e, index: 8) }
                    enc.setVertexBytes(&u, length: MemoryLayout<DrawUniforms>.stride, index: 2)
                    enc.setFragmentBytes(&u, length: MemoryLayout<DrawUniforms>.stride, index: 2)
                    enc.setVertexBuffer(item.model.vertexBuffer, offset: 0, index: 0)
                    enc.setFragmentTexture(sub.material.albedo, index: 0)
                    enc.setFragmentTexture(sub.material.normal, index: 1)
                    enc.setFragmentTexture(sub.material.arm, index: 2)
                    enc.drawIndexedPrimitives(type: .triangle, indexCount: sub.indexCount, indexType: .uint32,
                                              indexBuffer: item.model.indexBuffer, indexBufferOffset: sub.indexStart * 4)
                }
            }
        }
        func drawSkins(_ list: [SkinItem], _ buffers: [(MTLBuffer, Int)], cull: Bool, viewModel: Bool = false) {
            for (i, s) in list.enumerated() where s.visibleInScene {
                enc.setLitPipeline(s.dualQuaternion ? pSkinDQ : pSkin)
                // Soldiers off screen cost nothing. (The view model's arms are always in view: `cull` is false.)
                if cull && !sphereVisible(s.matrix.translation + float3(0, 0.9, 0), radius: 1.6, view: view, cosCone: cosCone) { continue }
                enc.setVertexBuffer(s.outfit.vertexBuffer, offset: 0, index: 0)
                enc.setVertexBuffer(s.outfit.skinBuffer, offset: 0, index: 3)
                enc.setVertexBuffer(buffers[i].0, offset: buffers[i].1, index: 4)
                bindHairChain(enc, s.hairChain)
                for part in s.outfit.parts {
                    // Hair, brows and lashes are under the suit's helmet.
                    if s.suit && (part.alphaCut > 0 || s.suitHides.contains(part.name)) { continue }
                    if let z = s.zombie, z.hides(part) { continue }
                    var u = DrawUniforms(model: s.matrix, tint: part.tint, baked: s.baked,
                                         metallic: part.material.metallic, roughness: part.material.roughness,
                                         useBaked: 1, normalStrength: part.material.normalStrength, alphaCut: part.alphaCut,
                                         specular: part.material.specular, viewModel: viewModel ? 1 : 0, subsurface: part.material.subsurface, rim: s.rim, hair: part.hair,
                                         hairChain: part.sways && !s.hairChain.isEmpty ? float4(1, 0, 0, 0) : .zero)
                    u.cloak.z = s.suit ? 0 : part.material.people
                    if s.suit {
                        u.tint = float4(1, 1, 1, 1)
                        u.metallic = 0.94
                        u.roughness = 0.3
                        u.subsurface = 0
                        u.specular = 1
                        u.normalStrength = part.material.normalStrength * 0.6
                        // Below -1 by how bright its seams glow (`scene_fs`).
                        u.hair = float4(0.05, 0.055, 0.065, -1 - simd_clamp(s.suitGlow, 0, 1))
                    }
                    // One of the dead: its own look painted over (`zombieSurface`); with a limb gone, both sides drawn,
                    // for the inside of what is left of it.
                    var twoSided = part.twoSided
                    if let z = s.zombie {
                        z.apply(to: &u, part: part)
                        if z.cut != .zero { twoSided = true }
                    }
                    enc.setVertexBytes(&u, length: MemoryLayout<DrawUniforms>.stride, index: 2)
                    enc.setFragmentBytes(&u, length: MemoryLayout<DrawUniforms>.stride, index: 2)
                    enc.setFragmentTexture(part.material.albedo, index: 0)
                    enc.setFragmentTexture(part.material.normal, index: 1)
                    enc.setFragmentTexture(part.material.arm, index: 2)
                    enc.setFragmentTexture(part.hairMask ?? part.material.albedo, index: 6)
                    enc.setFragmentTexture(part.beardMask ?? part.material.albedo, index: 7)
                    enc.setCullMode(twoSided ? .none : .back)
                    enc.drawIndexedPrimitives(type: .triangle, indexCount: part.count, indexType: .uint32,
                                              indexBuffer: s.outfit.indexBuffer, indexBufferOffset: part.start * 4)
                }
            }
            enc.setCullMode(.back)
            enc.setLitPipeline(pScene)
        }
        drawItems(f.items, cull: true)
        drawSkins(f.skins, skinBuffers, cull: true)

        // Sky fills whatever is still at the far plane.
        enc.setRenderPipelineState(pSky)
        skyDome?.bind(enc, eye: f.eye, far: worldStream?.farLand)
        enc.setDepthStencilState(dsSky)
        enc.setCullMode(.none)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)

        // Wet ground mirrors what is on screen round it: a pass of its own over the scene so far, then on with the scene's.
        if let wet = rainPass, RainPass.mirrors(wet: environment.wet, step: quality.step) {
            enc.endEncoding()
            wet.encodeWetGround(cb, target: hdr, copy: hdrCopy, mips: hdrMips, depth: depth, sky: skyTexture, uniforms: &uniforms)
            let again = MTLRenderPassDescriptor()
            again.colorAttachments[0].texture = hdr
            again.colorAttachments[0].loadAction = .load
            again.colorAttachments[0].storeAction = .store
            again.depthAttachment.texture = depth
            again.depthAttachment.loadAction = .load
            again.depthAttachment.storeAction = .store
            guard let next = cb.makeRenderCommandEncoder(descriptor: again) else { return cb }
            enc = next
            enc.label = "after wet ground"
            light?.use(enc)
            night.use(enc)
            worldStream?.interiors?.use(enc)
            enc.setFrontFacing(.counterClockwise)
            enc.setVertexBytes(&uniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)
            enc.setFragmentBytes(&uniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)
            enc.setFragmentTexture(skyTexture, index: 3)
            enc.setFragmentTexture(shadowTexture, index: 4)
            enc.setFragmentTexture(vmShadowTexture, index: 5)
        }

        if let ws = worldStream {
            var copied = false
            if ws.waterInView {
                // The water sees what is under it and reflects what is round it: copy the scene so far, and go on drawing
                // over the same picture.
                enc.endEncoding()
                if let blit = cb.makeBlitCommandEncoder() {
                    blit.copy(from: hdr, to: hdrCopy)
                    blit.copy(from: depth, to: depthCopy)
                    if quality.step > 2 { blit.generateMipmaps(for: hdrMips) }
                    blit.endEncoding()
                    copied = true
                }
                let again = MTLRenderPassDescriptor()
                again.colorAttachments[0].texture = hdr
                again.colorAttachments[0].loadAction = .load
                again.colorAttachments[0].storeAction = .store
                again.depthAttachment.texture = depth
                again.depthAttachment.loadAction = .load
                again.depthAttachment.storeAction = .store
                guard let next = cb.makeRenderCommandEncoder(descriptor: again) else { return cb }
                enc = next
                enc.label = "water"
                light?.use(enc)
                night.use(enc)
                ws.interiors?.use(enc)
                enc.setFrontFacing(.counterClockwise)
                enc.setVertexBytes(&uniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)
                enc.setFragmentBytes(&uniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)
                enc.setFragmentTexture(skyTexture, index: 3)
                enc.setFragmentTexture(shadowTexture, index: 4)
            }
            enc.setDepthStencilState(dsRead)
            ws.encodeWater(enc, sceneColor: copied ? (quality.step > 2 ? hdrMips : hdrCopy) : nil, sceneDepth: copied ? depthCopy : nil)
            enc.setFragmentTexture(vmShadowTexture, index: 5)
            // Spray over white water.
            let right = normalize(cross(forward, up)), billboardUp = normalize(cross(right, forward))
            let light = environment.sunColor * Swift.max(sunDirection.y, 0.1) * 0.32 + float3(0.55, 0.6, 0.66) * environment.ambient * 0.5
            if let spray = ws.water?.spray(eye: f.eye, right: right, up: billboardUp, time: f.time, light: light), !spray.isEmpty {
                waterSpray = spray
            } else {
                waterSpray.removeAll(keepingCapacity: true)
            }
        }

        // PHASM cloaked: what is behind it bent through it, so copy the picture so far and draw it from the copy; as it
        // fades out or back, its lit body over that, as much as it shows. Nothing of it in the depth the ambient
        // occlusion is found from, once it is all but gone (it would leave a dark outline on the ground).
        let cloaked = f.items.filter { $0.cloak > 0 && $0.visibleInScene }
        if !cloaked.isEmpty, let pc = pCloak, let pf = pSceneFade {
            enc.endEncoding()
            if let blit = cb.makeBlitCommandEncoder() {
                blit.copy(from: hdr, to: hdrCopy)
                blit.endEncoding()
            }
            let again = MTLRenderPassDescriptor()
            again.colorAttachments[0].texture = hdr
            again.colorAttachments[0].loadAction = .load
            again.colorAttachments[0].storeAction = .store
            again.depthAttachment.texture = depth
            again.depthAttachment.loadAction = .load
            again.depthAttachment.storeAction = .store
            guard let next = cb.makeRenderCommandEncoder(descriptor: again) else { return cb }
            enc = next
            enc.label = "cloak"
            light?.use(enc)
            night.use(enc)
            worldStream?.interiors?.use(enc)
            enc.setFrontFacing(.counterClockwise)
            enc.setCullMode(.back)
            enc.setVertexBytes(&uniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)
            enc.setFragmentBytes(&uniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)
            enc.setFragmentTexture(skyTexture, index: 3)
            enc.setFragmentTexture(shadowTexture, index: 4)
            enc.setFragmentTexture(vmShadowTexture, index: 5)
            bindMechTextures(enc)
            enc.setFragmentTexture(hdrCopy, index: 9)
            func draw(_ item: DrawItem, fade: Bool) {
                for sub in item.model.submeshes {
                    let glow = sub.material.emissive.map { _ in sub.material.emissiveStrength * item.glow } ?? 0
                    var u = DrawUniforms(model: item.matrix, tint: item.tint, baked: item.baked,
                                         metallic: sub.material.metallic, roughness: sub.material.roughness,
                                         useBaked: item.vertexLight ? 0 : 1, normalStrength: sub.material.normalStrength, alphaCut: 0,
                                         specular: sub.material.specular, viewModel: 0, subsurface: 0, rim: .zero, hair: .zero,
                                         hairChain: float4(0, 0, 0, fade ? glow : 0))
                    u.cloak = float4(item.cloak, item.ghost ? 1 : 0, 0, 0)
                    u.mech = item.mech; u.mechSoot = item.mechSoot
                    if fade, let e = sub.material.emissive, glow > 0 { enc.setFragmentTexture(e, index: 8) }
                    enc.setVertexBytes(&u, length: MemoryLayout<DrawUniforms>.stride, index: 2)
                    enc.setFragmentBytes(&u, length: MemoryLayout<DrawUniforms>.stride, index: 2)
                    enc.setVertexBuffer(item.model.vertexBuffer, offset: 0, index: 0)
                    enc.setFragmentTexture(sub.material.albedo, index: 0)
                    enc.setFragmentTexture(sub.material.normal, index: 1)
                    enc.setFragmentTexture(sub.material.arm, index: 2)
                    enc.drawIndexedPrimitives(type: .triangle, indexCount: sub.indexCount, indexType: .uint32,
                                              indexBuffer: item.model.indexBuffer, indexBufferOffset: sub.indexStart * 4)
                }
            }
            enc.setLitPipeline(pc)
            for item in cloaked {
                enc.setDepthStencilState(item.cloak < 0.9 ? dsWrite : dsRead)
                draw(item, fade: false)
            }
            enc.setLitPipeline(pf)
            enc.setDepthStencilState(dsRead)
            for item in cloaked where item.cloak < 1 {
                enc.setBlendColor(red: 0, green: 0, blue: 0, alpha: 1 - item.cloak)
                draw(item, fade: true)
            }
        }

        // What is on the pane of the cab they look out of, from its inside (`Shaders/Gfx/MechGlass.msl`).
        if !f.cabGlass.isEmpty, quality.step >= 3, let pg = pCabGlass {
            enc.setLitPipeline(pg)
            enc.setDepthStencilState(dsRead)
            enc.setCullMode(.front)
            bindMechTextures(enc)
            for item in f.cabGlass {
                var u = DrawUniforms()
                u.model = item.matrix; u.tint = item.tint; u.baked = item.baked; u.useBaked = 1
                u.mech = item.mech; u.mechSoot = item.mechSoot
                enc.setVertexBytes(&u, length: MemoryLayout<DrawUniforms>.stride, index: 2)
                enc.setFragmentBytes(&u, length: MemoryLayout<DrawUniforms>.stride, index: 2)
                enc.setVertexBuffer(item.model.vertexBuffer, offset: 0, index: 0)
                for sub in item.model.submeshes {
                    enc.drawIndexedPrimitives(type: .triangle, indexCount: sub.indexCount, indexType: .uint32,
                                              indexBuffer: item.model.indexBuffer, indexBufferOffset: sub.indexStart * 4)
                }
            }
        }

        // Painted decals and transparent particles, seen from either side: glows, the ring's wall and the rest face
        // every which way (with the pass before's back-face culling they vanished when facing away).
        enc.setLitPipeline(pParticle)
        enc.setDepthStencilState(dsRead)
        enc.setCullMode(.none)
        for s in stencils {
            let (b, o) = upload(s.vertices)
            enc.setVertexBuffer(b, offset: o, index: 0)
            enc.setFragmentTexture(s.texture, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: s.vertices.count)
        }
        // Smoke, fire, rubble and marks (`EffectsRenderer`), under the lights and beams that follow.
        var softDrawn = false
        if let fx = effects {
            let up = { (p: UnsafeRawBufferPointer) in self.uploadBytes(p) }
            fx.encodeSolid(enc, [f.fx, f.fxLive], noise: smokeNoise, sky: skyTexture, shadow: shadowTexture, read: dsRead, write: dsWrite, upload: up)
            let soft = fx.sorted([f.fx, f.fxLive], eye: f.eye) { sphereVisible($0, radius: $1, view: view, cosCone: cosCone) }
            if !soft.isEmpty, let noise = smokeNoise {
                enc.endEncoding()
                fx.encodeSoft(cb, soft, uniforms: &uniforms, color: smokeHalf, cover: smokeCover, depth: depth, noise: noise, sky: skyTexture,
                              shadow: shadowTexture, upload: up)
                softDrawn = true
                let again = MTLRenderPassDescriptor()
                again.colorAttachments[0].texture = hdr
                again.colorAttachments[0].loadAction = .load
                again.colorAttachments[0].storeAction = .store
                again.depthAttachment.texture = depth
                again.depthAttachment.loadAction = .load
                again.depthAttachment.storeAction = .store
                guard let next = cb.makeRenderCommandEncoder(descriptor: again) else { return cb }
                enc = next
                enc.label = "over effects"
                light?.use(enc)
                night.use(enc)
                worldStream?.interiors?.use(enc)
                enc.setFrontFacing(.counterClockwise)
                enc.setVertexBytes(&uniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)
                enc.setFragmentBytes(&uniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)
                enc.setFragmentTexture(skyTexture, index: 3)
                enc.setFragmentTexture(shadowTexture, index: 4)
                enc.setFragmentTexture(vmShadowTexture, index: 5)
                fx.apply(enc, smokeHalf, always: dsAlways)
            }
            enc.setLitPipeline(pParticle)
            enc.setDepthStencilState(dsRead)
            enc.setCullMode(.none)
        }
        if !f.particles.isEmpty {
            let (b, o) = upload(f.particles)
            enc.setVertexBuffer(b, offset: o, index: 0)
            enc.setFragmentTexture(textures.white, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: f.particles.count)
            glints.append((b, o, f.particles.count, false))
        }
        if worldStream != nil && !waterSpray.isEmpty {
            let (b, o) = upload(waterSpray)
            enc.setVertexBuffer(b, offset: o, index: 0)
            enc.setFragmentTexture(textures.white, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: waterSpray.count)
            glints.append((b, o, waterSpray.count, false))
        }

        // The sparks, tracers, flashes and jets.
        let pixel = 2 * tan(f.fovY * 0.5) / Float(hdr.height)
        effects?.encodeSharp(enc, [f.fx.sharp, f.fxLive.sharp], pixel: pixel, noise: smokeNoise, read: dsRead) { uploadBytes($0) }

        if let rain = f.rain, let rp = rainPass {
            let right = normalize(cross(forward, up))
            rp.encodeRain(enc, rain, eye: f.eye, right: right, up: normalize(cross(right, forward)), fovY: f.fovY, height: hdr.height,
                          step: quality.step) { upload($0) }
        }

        // Smoke grenades' clouds (`Shaders/Smoke.msl`), over all of that and under the gun in hand: a pass of their own
        // that reads the scene's depth to stop at, rather than testing against it. Farthest first.
        var smokeDrawn = false
        if let ps = pSmoke, let apply = pSmokeApply, let noise = smokeNoise, !f.smokes.isEmpty {
            func centre(_ s: SmokeGPU) -> float3 { float3(s.bounds.x, s.bounds.y, s.bounds.z) }
            let seen = f.smokes.filter { sphereVisible(centre($0), radius: $0.bounds.w, view: view, cosCone: cosCone) }
                .sorted { length(centre($0) - f.eye) > length(centre($1) - f.eye) }
            if !seen.isEmpty {
                enc.endEncoding()
                let sp = MTLRenderPassDescriptor()
                sp.colorAttachments[0].texture = smokeHalf
                sp.colorAttachments[0].loadAction = .clear
                sp.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
                sp.colorAttachments[0].storeAction = .store
                sp.colorAttachments[1].texture = smokeCover
                sp.colorAttachments[1].loadAction = softDrawn ? .load : .clear
                sp.colorAttachments[1].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
                sp.colorAttachments[1].storeAction = .store
                guard let se = cb.makeRenderCommandEncoder(descriptor: sp) else { return cb }
                se.label = "smoke"
                night.use(se)
                se.setRenderPipelineState(ps)
                se.setCullMode(.none)
                se.setVertexBytes(&uniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)
                se.setFragmentBytes(&uniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)
                let (b, o) = upload(seen)
                se.setVertexBuffer(b, offset: o, index: 2)
                se.setFragmentBuffer(b, offset: o, index: 2)
                se.setFragmentTexture(skyTexture, index: 3)
                se.setFragmentTexture(shadowTexture, index: 4)
                se.setFragmentTexture(depth, index: 5)
                se.setFragmentTexture(noise, index: 6)
                se.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 36, instanceCount: seen.count)
                se.endEncoding()
                smokeDrawn = true
                let again = MTLRenderPassDescriptor()
                again.colorAttachments[0].texture = hdr
                again.colorAttachments[0].loadAction = .load
                again.colorAttachments[0].storeAction = .store
                again.depthAttachment.texture = depth
                again.depthAttachment.loadAction = .load
                again.depthAttachment.storeAction = .store
                guard let next = cb.makeRenderCommandEncoder(descriptor: again) else { return cb }
                enc = next
                enc.label = "view model"
                light?.use(enc)
                night.use(enc)
                worldStream?.interiors?.use(enc)
                // The clouds over the scene, drawn at half size and smoothed back up.
                enc.setRenderPipelineState(apply)
                enc.setDepthStencilState(dsAlways)
                enc.setCullMode(.none)
                enc.setFragmentTexture(smokeHalf, index: 0)
                enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                enc.setFrontFacing(.counterClockwise)
                enc.setFragmentTexture(skyTexture, index: 3)
                enc.setFragmentTexture(shadowTexture, index: 4)
                enc.setFragmentTexture(vmShadowTexture, index: 5)
            }
        }

        // First-person weapon: its own FOV, with depth squeezed in front of the world.
        var vmUniforms = uniforms
        vmUniforms.viewProj = shifted * squeeze * vmProj * view
        enc.setVertexBytes(&vmUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)
        enc.setFragmentBytes(&vmUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)
        enc.setDepthStencilState(dsWrite)
        enc.setCullMode(.back)
        enc.setLitPipeline(pScene)
        drawItems(f.vmItems, cull: false, viewModel: true)
        drawSkins(f.vmSkins, vmSkinBuffers, cull: false, viewModel: true)
        if !f.vmParticles.isEmpty {
            enc.setLitPipeline(pParticle)
            enc.setDepthStencilState(dsRead)
            enc.setCullMode(.none)
            let (b, o) = upload(f.vmParticles)
            enc.setVertexBuffer(b, offset: o, index: 0)
            enc.setFragmentTexture(textures.white, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: f.vmParticles.count)
            glints.append((b, o, f.vmParticles.count, true))
        }
        effects?.encodeSharp(enc, [f.fxHand], pixel: 2 * tan(f.vmFovY * 0.5) / Float(hdr.height), noise: smokeNoise, read: dsRead) { uploadBytes($0) }
        enc.endEncoding()

        postChain.encodeVelocity(cb, depth: depth, scene: uniforms.viewProj, gun: vmUniforms.viewProj, palettes: skinBuffers, gunPalettes: vmSkinBuffers,
                                 upload: { $0.dualQuaternion ? self.upload(Renderer.dualQuaternions($0.palette)) : self.upload($0.palette) },
                                 glints: glints, seen: { self.sphereVisible($0, radius: $1, view: view, cosCone: cosCone) })

        // A digital sight's screen: who is in it ---------------------------------------
        let sightQuad = drawSightMarks(f, cb, uniforms: &uniforms, viewProj: viewProj, vmViewProj: vmProj * view, proj: proj, buffers: skinBuffers)

        // Post -----------------------------------------------------------------------
        var post = PostUniforms()
        post.proj = proj
        post.invProj = proj.inverse
        post.vmProj = vmProj
        post.vmInvProj = vmProj.inverse
        post.flash = f.flash
        post.aoStrength = quality.ambientOcclusion ? f.aoStrength : 0
        post.damage = f.damage
        post.voidLook = f.voidLook
        if let q = sightQuad {
            post.sightA = float4(q[0].x, q[0].y, q[1].x, q[1].y)
            post.sightB = float4(q[2].x, q[2].y, q[3].x, q[3].y)
            post.sight = float4(simd_clamp(f.sightOn, 0, 1), 0, 0, 0)
        }

        func fullscreen(_ target: MTLTexture, _ pipeline: MTLRenderPipelineState, load: MTLLoadAction = .dontCare,
                        texel: float2, setup: (MTLRenderCommandEncoder) -> Void) {
            let rp = MTLRenderPassDescriptor()
            rp.colorAttachments[0].texture = target
            rp.colorAttachments[0].loadAction = load
            rp.colorAttachments[0].storeAction = .store
            guard let e = cb.makeRenderCommandEncoder(descriptor: rp) else { return }
            e.setRenderPipelineState(pipeline)
            post.texel = texel
            e.setFragmentBytes(&post, length: MemoryLayout<PostUniforms>.stride, index: 0)
            setup(e)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            e.endEncoding()
        }

        // Without ambient occlusion its strength is 0: the composite leaves it out, whatever `aoBlur` holds.
        // (`LightField` lays its own over the scene here, on the light it belongs to; then the composite has none to add.)
        if quality.ambientOcclusion, light?.encodeOcclusion(cb, scene: hdr, depth: depth, smoke: smokeDrawn || softDrawn ? smokeCover : noSmoke, post: post, view: view, near: near,
                                                             sunDir: sunDirection, sunColor: uniforms.sunColor, strength: Swift.min(f.aoStrength * 1.25, 1), step: quality.step, frame: uniforms) == true {
            post.aoStrength = 0
        } else if quality.ambientOcclusion {
            fullscreen(aoRaw, pSSAO, texel: float2(1 / Float(depth.width), 1 / Float(depth.height))) { $0.setFragmentTexture(depth, index: 0) }
            fullscreen(aoBlur, pSSAOBlur, texel: float2(1 / Float(aoRaw.width), 1 / Float(aoRaw.height))) { $0.setFragmentTexture(aoRaw, index: 0) }
        }

        // (Light in the air is in front of what stands in the dark, and over the occlusion laid on that.)
        night.encodeAir(cb, into: hdr, depth: depth, uniforms: uniforms, tanHalf: tanHalf, forward: forward)
        skyDome?.shafts(cb, over: hdr, depth: depth, eye: f.eye, viewProj: viewProj, step: quality.step)
        postChain.encode(cb, f, environment: environment, post: post, scene: hdr, depth: depth, ao: aoBlur, smokeCover: smokeDrawn || softDrawn ? smokeCover : noSmoke,
                         sightMask: sightMask, out: final)

        renderPortraits(f.portraits, into: cb)
        renderShowcases(f.showcases, into: cb)

        // UI -------------------------------------------------------------------------
        if !ui.vertices.isEmpty {
            let urp = MTLRenderPassDescriptor()
            urp.colorAttachments[0].texture = final
            urp.colorAttachments[0].loadAction = .load
            urp.colorAttachments[0].storeAction = .store
            if let e = cb.makeRenderCommandEncoder(descriptor: urp) {
                e.setRenderPipelineState(pUI)
                let (b, o) = upload(ui.vertices)
                e.setVertexBuffer(b, offset: o, index: 0)
                var vp = ui.size
                e.setVertexBytes(&vp, length: MemoryLayout<float2>.stride, index: 1)
                // Pictures are drawn in their place among the rest, so text can sit on top of them.
                var drawn = 0
                func drawGlyphs(upTo end: Int) {
                    guard end > drawn else { return }
                    e.setRenderPipelineState(pUI)
                    e.setFragmentTexture(atlas.texture, index: 0)
                    e.drawPrimitives(type: .triangle, vertexStart: drawn, vertexCount: end - drawn)
                }
                for run in ui.imageRuns {
                    drawGlyphs(upTo: run.start)
                    e.setRenderPipelineState(run.icon ? pUIIcon : pUIImage)
                    e.setFragmentTexture(run.texture, index: 0)
                    e.drawPrimitives(type: .triangle, vertexStart: run.start, vertexCount: run.count)
                    drawn = run.start + run.count
                }
                drawGlyphs(upTo: ui.vertices.count)
                e.endEncoding()
            }
        }
        return cb
    }

    /// Looking through a digital sight (`Sight.digital`): the people seen in its screen drawn again, flat, into
    /// `sightMask` (r a foe, g a friend), each pixel only where the body is what the scene shows there, not something in
    /// front of it (a wall, a tree, the gun), which `sight_mark_fs` tells from the scene's depth. Only those whose
    /// bounds reach the screen are drawn, and only in the screen's box. The screen's corners on the picture (0..1, y down)
    /// for `composite_fs`, or nil with no sight on (and then nothing is drawn).
    private func drawSightMarks(_ f: RenderFrame, _ cb: MTLCommandBuffer, uniforms: inout FrameUniforms, viewProj: float4x4,
                                vmViewProj: float4x4, proj: float4x4, buffers: [(MTLBuffer, Int)]) -> [float2]? {
        guard f.sightOn > 0.001, f.sightFullView || f.sightScreen.count == 4 else { return nil }
        var ndc: [float2] = []
        if f.sightFullView {
            ndc = [float2(-1, -1), float2(1, -1), float2(1, 1), float2(-1, 1)]
        } else {
            for c in f.sightScreen {
                let p = vmViewProj * float4(c.x, c.y, c.z, 1)
                guard p.w > 0.001 else { return nil }
                ndc.append(float2(p.x, p.y) / p.w)
            }
        }
        let lo = ndc.reduce(float2(repeating: .greatestFiniteMagnitude)) { simd_min($0, $1) }
        let hi = ndc.reduce(float2(repeating: -.greatestFiniteMagnitude)) { simd_max($0, $1) }
        guard hi.x > -1, hi.y > -1, lo.x < 1, lo.y < 1 else { return nil }
        let quad = ndc.map { float2($0.x * 0.5 + 0.5, 0.5 - $0.y * 0.5) }
        let rp = MTLRenderPassDescriptor()
        rp.colorAttachments[0].texture = sightMask
        rp.colorAttachments[0].loadAction = .clear
        rp.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        rp.colorAttachments[0].storeAction = .store
        guard let enc = cb.makeRenderCommandEncoder(descriptor: rp) else { return nil }
        enc.label = "sightMarks"
        let W = sightMask.width, H = sightMask.height
        let x0 = Swift.max(Int(floor((lo.x * 0.5 + 0.5) * Float(W))) - 2, 0), x1 = Swift.min(Int(ceil((hi.x * 0.5 + 0.5) * Float(W))) + 2, W)
        let y0 = Swift.max(Int(floor((0.5 - hi.y * 0.5) * Float(H))) - 2, 0), y1 = Swift.min(Int(ceil((0.5 - lo.y * 0.5) * Float(H))) + 2, H)
        guard x1 > x0, y1 > y0 else {
            enc.endEncoding()
            return quad
        }
        enc.setScissorRect(MTLScissorRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0))
        enc.setFrontFacing(.counterClockwise)
        enc.setVertexBytes(&uniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)
        enc.setFragmentTexture(depth, index: 0)
        for (i, s) in f.skins.enumerated() where s.sightMark != 0 && s.visibleInScene {
            // Its bounds on the picture against the screen's box: a sphere round the body, as wide as a brute's.
            let centre = s.matrix.translation + float3(0, 0.9, 0)
            let c = viewProj * float4(centre.x, centre.y, centre.z, 1)
            let radius: Float = 1.5
            if c.w > radius {
                let mid = float2(c.x, c.y) / c.w
                let r = float2(proj.columns.0.x, proj.columns.1.y) * radius / (c.w - radius)
                if mid.x + r.x < lo.x || mid.x - r.x > hi.x || mid.y + r.y < lo.y || mid.y - r.y > hi.y { continue }
            } else if c.w < -radius {
                continue
            }
            enc.setRenderPipelineState(s.dualQuaternion ? pSightMarkDQ : pSightMark)
            enc.setVertexBuffer(s.outfit.vertexBuffer, offset: 0, index: 0)
            enc.setVertexBuffer(s.outfit.skinBuffer, offset: 0, index: 3)
            enc.setVertexBuffer(buffers[i].0, offset: buffers[i].1, index: 4)
            bindHairChain(enc, s.hairChain)
            var mark = s.sightMark == 1 ? float4(1, 0, 0, 0) : float4(0, 1, 0, 0)
            enc.setFragmentBytes(&mark, length: MemoryLayout<float4>.stride, index: 3)
            for part in s.outfit.parts {
                if s.suit && (part.alphaCut > 0 || s.suitHides.contains(part.name)) { continue }
                if let z = s.zombie, z.hides(part) { continue }
                // As the scene drew it: the same shape (the hair bent the same, a lost limb cut off the same way), so the
                // same depth.
                var u = DrawUniforms(model: s.matrix, tint: part.tint, baked: s.baked, metallic: 0, roughness: 1, useBaked: 1, normalStrength: 0,
                                     alphaCut: part.alphaCut, specular: 0, viewModel: 0, subsurface: 0, rim: .zero, hair: .zero,
                                     hairChain: part.sways && !s.hairChain.isEmpty ? float4(1, 0, 0, 0) : .zero)
                var twoSided = part.twoSided
                if let z = s.zombie {
                    z.apply(to: &u, part: part)
                    if z.cut != .zero { twoSided = true }
                }
                enc.setVertexBytes(&u, length: MemoryLayout<DrawUniforms>.stride, index: 2)
                enc.setFragmentBytes(&u, length: MemoryLayout<DrawUniforms>.stride, index: 2)
                enc.setFragmentTexture(part.material.albedo, index: 1)
                enc.setCullMode(twoSided ? .none : .back)
                enc.drawIndexedPrimitives(type: .triangle, indexCount: part.count, indexType: .uint32,
                                          indexBuffer: s.outfit.indexBuffer, indexBufferOffset: part.start * 4)
            }
        }
        enc.endEncoding()
        return quad
    }

    /// Copies the finished frame into a drawable.
    func present(_ cb: MTLCommandBuffer, to drawable: CAMetalDrawable) {
        postChain.live = true
        if let blit = cb.makeBlitCommandEncoder() {
            if drawable.texture.width == final.width && drawable.texture.height == final.height {
                blit.copy(from: final, to: drawable.texture)
            }
            blit.endEncoding()
        }
        cb.present(drawable)
    }

    /// Writes the last rendered frame to a PNG (debug captures and automated checks).
    /// The last frame's pixels, BGRA, a row after another.
    func finalPixels() -> [UInt8]? {
        guard let t = final else { return nil }
        var px = [UInt8](repeating: 0, count: t.width * t.height * 4)
        t.getBytes(&px, bytesPerRow: t.width * 4, from: MTLRegionMake2D(0, 0, t.width, t.height), mipmapLevel: 0)
        return px
    }

    /// Saves the last frame drawn: a JPEG when the path ends in .jpg, else a PNG.
    /// The last frame's depth as distances along the view's axis from the eye, in metres, row by row from the top; 0
    /// where nothing was drawn (the sky). For checks that set what is drawn against what is hit (`--pixel-report`).
    func readDepth(near: Float = 0.05) -> (width: Int, height: Int, viewZ: [Float])? {
        guard let d = depth else { return nil }
        let w = d.width, h = d.height
        guard let buffer = device.makeBuffer(length: w * h * 4, options: .storageModeShared), let cb = queue.makeCommandBuffer(),
              let blit = cb.makeBlitCommandEncoder() else { return nil }
        blit.copy(from: d, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0), sourceSize: MTLSize(width: w, height: h, depth: 1),
                  to: buffer, destinationOffset: 0, destinationBytesPerRow: w * 4, destinationBytesPerImage: w * h * 4)
        blit.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
        let raw = buffer.contents().bindMemory(to: Float.self, capacity: w * h)
        // Reversed depth, infinitely far at 0: `near` over it is the distance.
        var out = [Float](repeating: 0, count: w * h)
        for i in 0..<(w * h) {
            let z = raw[i]
            out[i] = z > 1e-7 ? near / z : 0
        }
        return (w, h, out)
    }

    func savePNG(to path: String) {
        guard let t = final else { return }
        let jpeg = path.hasSuffix(".jpg")
        let w = t.width, h = t.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        t.getBytes(&px, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        px.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                  let img = ctx.makeImage(),
                  let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL,
                                                             (jpeg ? "public.jpeg" : "public.png") as CFString, 1, nil) else { return }
            CGImageDestinationAddImage(dest, img, jpeg ? [kCGImageDestinationLossyCompressionQuality: 0.93] as CFDictionary : nil)
            CGImageDestinationFinalize(dest)
        }
        UIAudit.report(for: path, size: ui.size)
    }
}
