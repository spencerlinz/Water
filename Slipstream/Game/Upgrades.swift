import Foundation
import simd

// The gunsmith: paying to fit a gun with a sight and to make it better, part by part, at a buy station (a battle
// royale), in the buy zone (a charge match) or from the class list (a territory match).
//
// The work is done on the gun, not the soldier: it goes with the gun when it is dropped, to whoever picks it up, and is
// lost with it. Someone who lives through a round keeps their guns and so what was done to them. In a territory match,
// where a class's gun is handed out new each life, the work is kept for the class instead and fitted each time.

/// The sights a gun can wear in place of its iron sights.
enum Sight: UInt8, CaseIterable {
    case iron = 0, holo, redDot, redDot2x, redDot3x
    /// The FAL's 6x scope on its side mount (`Tools/build_fal.py`): looked through, its own picture fills the view
    /// (`HUD.drawSniperScope`), and it sways with each breath. It fits the FAL and nothing else.
    case sniper
    /// A screen in the holographic's housing (`optic_digital`), fed by a camera in its nose: people seen through its window
    /// are picked out, bright, and the rest of the picture is dimmed (`Renderer.drawSightMarks`, `composite_fs`), by day
    /// or by night. Fits whatever the holographic fits, and a handgun's slide too, made three quarters the size there
    /// (`optic_digital_mini`). Six: it still goes in the three bits a gun's work has on the wire.
    case digital
    /// A digital 6x scope (`Tools/build_fal.py`, `optic_sniper_digital` and `optic_marksman_digital`): looked through, its
    /// picture fills the view as a scope's does (`HUD.drawDigitalScope`), and the people in it are picked out as in the
    /// digital sight, by day or by night. It fits the FAL, on the sniper scope's side mount, and the marksman rifle, in
    /// place of the rifle's own scope. Seven: the last value the three bits on the wire can carry.
    case digitalScope

    var title: String {
        switch self {
        case .iron: return "IRON SIGHTS"
        case .holo: return "HOLOGRAPHIC"
        case .redDot: return "RED DOT"
        case .redDot2x: return "RED DOT 2X"
        case .redDot3x: return "RED DOT 3X"
        case .sniper: return "SNIPER SCOPE"
        case .digital: return "DIGITAL SIGHT"
        case .digitalScope: return "DIGITAL SCOPE"
        }
    }

    var note: String {
        switch self {
        case .iron: return "The gun's own sights."
        case .holo: return "A bright dot in a wide window: quick to find a target with."
        case .redDot: return "A clear red dot in an open frame. Tighter aimed."
        case .redDot2x: return "The open red dot with twice the zoom. Tighter still, a little slower up."
        case .redDot3x: return "The open red dot with three times the zoom, for range. Slowest to bring up."
        case .sniper: return "6x on a side mount, a range chevron in the glass. Pin-point aimed; it sways as you breathe."
        case .digital: return "A screen that lights up people in its window, day or night."
        case .digitalScope: return "A 6x scope on a screen that lights up people, day or night. Pin-point aimed."
        }
    }

    /// How much closer things look down this sight than from the hip, past what the iron sights give.
    var magnification: Float {
        switch self {
        case .redDot2x: return 2
        case .redDot3x: return 3
        case .sniper, .digitalScope: return 6
        default: return 1
        }
    }

    /// A scope whose own picture takes the place of the gun when it is at the eye.
    var isScope: Bool { self == .sniper || self == .digitalScope }

    /// Its name on a gun: a rifle that comes with a scope has that in place of iron sights.
    func title(on w: WeaponDef) -> String { self == .iron && w.hasScope ? "ITS OWN SCOPE" : title }
    func note(on w: WeaponDef) -> String { self == .iron && w.hasScope ? "The rifle's own scope, as it comes." : note }

    /// The digital sight's screen in its model (`Tools/build_optics.py`, digital): the inside of its bezel, where its
    /// picture is seen, corner by corner round it.
    static let digitalScreen: [float3] = [
        float3(-0.003, 0.0314, -0.0186), float3(-0.003, 0.0314, 0.0186), float3(-0.003, 0.0626, 0.0186), float3(-0.003, 0.0626, -0.0186),
    ]
    /// How big the handgun's digital sight is against the rifle's, every way (`Tools/build_optics.py`, digital_mini).
    static let digitalMiniScale: Float = 0.75

    /// The digital sight's screen on a gun: the rifle's, or the handgun's smaller one.
    static func digitalScreen(handgun: Bool) -> [float3] {
        handgun ? digitalScreen.map { $0 * digitalMiniScale } : digitalScreen
    }

    func price(on w: WeaponDef) -> Int {
        switch self {
        case .iron: return 0
        case .holo: return 450
        case .redDot: return w.isHandgun ? 300 : 350
        case .redDot2x: return 700
        case .redDot3x: return 1000
        // The strongest sight there is, on a gun that already reaches: a little over the 3x red dot. The same at a royale
        // buy station (`RoyaleShopItem.falScope`), where money comes slower but so does everything else.
        case .sniper: return 1200
        // Between the 2x and the 3x red dot: what it shows is worth a zoom, though it is no tighter aimed than the holographic.
        // On a handgun, the 2x red dot's price: well over the small red dot, which is all a handgun takes otherwise, and
        // under the rifle's, its screen being smaller.
        case .digital: return w.isHandgun ? 700 : 950
        // The sniper scope's reach and aim with the digital sight's screen: over the sniper scope by about what the
        // digital sight costs over the holographic.
        case .digitalScope: return 1500
        }
    }

    /// A handgun takes only the small red dot or the small digital sight on its slide; the marksman rifle keeps its scope
    /// or takes the digital scope in its place. The FAL takes its own scope, on a side mount (and nothing else takes that),
    /// the digital scope on the same mount, or the 2x or 3x red dot on its dust cover.
    func fits(_ w: WeaponDef) -> Bool {
        if self == .sniper { return w.kind == .fal }
        if self == .digitalScope { return w.kind == .fal || w.kind == .marksman }
        if w.kind == .fal { return self == .iron || self == .redDot2x || self == .redDot3x }
        // (The HOWDAH has a rib and a bead, and the hammers stand where a sight would go.)
        if w.kind == .marksman || w.kind == .fifty || w.kind == .frag || w.kind == .pistolShotgun { return self == .iron }
        if w.isHandgun { return self == .iron || self == .redDot || self == .digital }
        return true
    }

    /// The sight's model, how high its line of sight runs over its foot, and how long it is (`Tools/build_optics.py`).
    func optic(handgun: Bool) -> (model: String, height: Float, length: Float)? {
        switch self {
        case .iron: return nil
        case .holo: return ("optic_holo", 0.047, 0.100)
        // The holographic's housing and window: the same line of sight and length. A handgun's is three quarters the size.
        case .digital: return handgun ? ("optic_digital_mini", 0.03525, 0.075) : ("optic_digital", 0.047, 0.100)
        // The 2x and the 3x are the same open red dot: what they change is how close the view comes in, not what is
        // in front of the eye.
        case .redDot, .redDot2x, .redDot3x: return handgun ? ("optic_mini", 0.0178, 0.047) : ("optic_reddot", 0.044, 0.048)
        // Its axis over the bottom of the mount's clamp plate, which is the model's lowest point.
        case .sniper: return ("optic_sniper", 0.079, 0.393)
        // The FAL's (the marksman rifle's is `optic(on:)`'s): on the same mount, its axis 12 mm higher.
        case .digitalScope: return ("optic_sniper_digital", 0.091, 0.393)
        }
    }

    /// The sight's model on a gun, as `optic(handgun:)` has it, but the digital scope has one for each gun it fits: on
    /// the marksman rifle it stands on a rail along the receiver and barrel, its axis 37 mm over the rail's foot.
    func optic(on w: WeaponDef) -> (model: String, height: Float, length: Float)? {
        if self == .digitalScope && w.kind == .marksman { return ("optic_marksman_digital", 0.037, 0.393) }
        return optic(handgun: w.isHandgun)
    }
}

/// The parts of a gun the gunsmith works on.
enum GunPart: Int, CaseIterable {
    case sight, magazine, barrel, stock
    /// Fitted or not, one level each (`Attachments.swift`): a 40 mm grenade launcher under the barrel (the AK, the M4 and
    /// the two long shotguns), and a weapon light (anything but the snipers and the FAL).
    case underbarrel, light

    /// The most a part goes to: the three levels of the work, one for something fitted.
    var maxLevel: Int { self == .underbarrel || self == .light ? 1 : GunMods.maxLevel }

    /// Whether this part can be worked on, on this gun. The sight is `Sight.fits`'s to say, one by one.
    func fits(_ w: WeaponDef) -> Bool {
        switch self {
        case .sight: return Sight.allCases.contains { $0 != .iron && $0.fits(w) }
        // Two shells is all the HOWDAH's two barrels hold.
        case .magazine: return w.kind != .pistolShotgun
        case .barrel, .stock: return true
        case .underbarrel: return Attachments.takesLauncher(w)
        case .light: return Attachments.takesLight(w)
        }
    }

    var title: String {
        switch self {
        case .sight: return "SIGHT"
        case .magazine: return "MAGAZINE"
        case .barrel: return "BARREL"
        case .stock: return "GRIP & STOCK"
        case .underbarrel: return "UNDERBARREL"
        case .light: return "LIGHT"
        }
    }

    /// Its name on a gun: a handgun has a grip where a long gun has a stock.
    func title(on w: WeaponDef) -> String { self == .stock && w.isHandgun ? "GRIP" : title }

    /// What each level of it is called.
    func levelTitle(_ level: Int) -> String {
        let roman = ["", "I", "II", "III"][Swift.min(Swift.max(level, 0), 3)]
        switch self {
        case .sight: return ""
        case .magazine: return "EXTENDED MAG \(roman)"
        case .barrel: return "MATCH BARREL \(roman)"
        case .stock: return "RECOIL KIT \(roman)"
        case .underbarrel: return level > 0 ? "40MM LAUNCHER" : ""
        case .light: return level > 0 ? "WEAPON LIGHT" : ""
        }
    }

    /// What a level is called on a gun: the recoil kit's third adds a laser, where the gun takes one.
    func levelTitle(_ level: Int, on w: WeaponDef) -> String {
        self == .stock && level >= Attachments.laserLevel && Attachments.takesLaser(w) ? "RECOIL KIT III + LASER" : levelTitle(level)
    }

    /// What a level of it does to a gun, in a few words.
    func effect(_ level: Int, on w: WeaponDef) -> String {
        switch self {
        case .sight: return ""
        case .magazine:
            return "\(Game.moddedMagazine(w.magazine, level: level)) rounds a magazine (from \(w.magazine))"
        case .barrel:
            return "+\(Int((GunMods.damageScales[level] - 1) * 100 + 0.5))% damage"
        case .stock:
            let kick = "-\(Int((1 - GunMods.hipKick[level]) * 100 + 0.5))% recoil from the hip"
            guard level >= Attachments.laserLevel, Attachments.takesLaser(w) else { return kick }
            return kick + ", and a laser: its dot where the shots go, \(Int((1 - Attachments.laserHipSpread) * 100 + 0.5))% tighter from the hip"
        case .underbarrel:
            return "Fires the frags you carry on \(Attachments.fireKeyName): lobbed, going off where they land"
        case .light:
            return "A beam that lights the way, on \(Attachments.lightKeyName) (held). Others see it too"
        }
    }

    /// What the next level costs.
    static func price(_ part: GunPart, level: Int) -> Int {
        switch part {
        case .sight: return 0
        case .magazine: return [0, 300, 650, 1100][level]
        case .barrel: return [0, 500, 1000, 1700][level]
        case .stock: return [0, 250, 550, 900][level]
        // The grenade launcher's price as it was, carried on the gun now; a light is cheap.
        case .underbarrel: return [0, 1400][Swift.min(level, 1)]
        case .light: return [0, 250][Swift.min(level, 1)]
        }
    }
}

/// What has been done to one gun.
struct GunMods: Equatable {
    var sight = Sight.iron
    var magazine = 0
    var barrel = 0
    var stock = 0
    /// Fitted (1) or not: a 40 mm launcher under the barrel, a weapon light (`Attachments.swift`).
    var underbarrel = 0
    var light = 0
    /// The light switched on. It goes with the gun, as the rest does.
    var lightOn = false

    static let maxLevel = 3
    /// Damage at each barrel level, how much of the hip's kick is left at each stock level, and how much bigger the
    /// magazine is at each of its levels.
    static let damageScales: [Float] = [1, 1.06, 1.12, 1.2]
    static let hipKick: [Float] = [1, 0.8, 0.65, 0.5]
    static let magazineGrowth: [Float] = [0, 0.15, 0.3, 0.5]

    func level(_ part: GunPart) -> Int {
        switch part {
        case .sight: return sight == .iron ? 0 : 1
        case .magazine: return magazine
        case .barrel: return barrel
        case .stock: return stock
        case .underbarrel: return underbarrel
        case .light: return light
        }
    }

    mutating func set(_ part: GunPart, _ value: Int) {
        switch part {
        case .sight: sight = Sight(rawValue: UInt8(clamping: value)) ?? .iron
        case .magazine: magazine = value
        case .barrel: barrel = value
        case .stock: stock = value
        case .underbarrel: underbarrel = Swift.min(value, 1)
        case .light:
            light = Swift.min(value, 1)
            if light == 0 { lightOn = false }
        }
    }

    var isPlain: Bool { self == GunMods() }

    /// Sixteen bits for the network: the sight in the low three, then two each for the levels, then a bit each for the
    /// launcher, the light, and the light being on.
    var packed: UInt16 {
        UInt16(sight.rawValue & 7) | UInt16(magazine & 3) << 3 | UInt16(barrel & 3) << 5 | UInt16(stock & 3) << 7
            | UInt16(underbarrel & 1) << 9 | UInt16(light & 1) << 10 | (lightOn ? 1 << 11 : 0)
    }

    init() {}

    init(packed p: UInt16) {
        sight = Sight(rawValue: UInt8(p & 7)) ?? .iron
        magazine = Int(p >> 3 & 3)
        barrel = Int(p >> 5 & 3)
        stock = Int(p >> 7 & 3)
        underbarrel = Int(p >> 9 & 1)
        light = Int(p >> 10 & 1)
        lightOn = light > 0 && p >> 11 & 1 != 0
    }
}

extension WeaponDef {
    /// Where a sight's foot sits on the gun, in weapon space: on the receiver's top, the slide's or the feed cover's.
    var opticMount: float3? {
        switch kind {
        case .rifle: return float3(0.075, 0.132, 0)
        case .carbine: return float3(0.13, 0.123, 0)
        case .smg: return float3(0.11, 0.131, 0)
        case .machineGun: return float3(0.10, 0.138, 0)
        case .pistol: return float3(0.05, 0.071, 0)
        case .heavyPistol: return float3(0.075, 0.096, 0)
        // The FAL's scope model is the scope and its side mount together, built where it sits on the gun: this is where
        // that model's origin (the middle of its footprint, the bottom of the clamp) goes.
        case .fal: return float3(0.0803, 0.0741, -0.0045)
        // The shotguns' receiver rails, the middle of their tops.
        case .pumpShotgun: return float3(0.1066, 0.1195, 0)
        case .autoShotgun: return float3(0.1132, 0.1282, 0)
        case .marksman, .fifty, .frag, .rocketLauncher, .grenadeLauncher, .pistolShotgun: return nil
        }
    }

    /// The FAL's scope: the middle of its eyepiece lens, in weapon space (`Tools/build_fal.py`).
    static let falScopeEye = float3(-0.0882, 0.1531, 0)
    /// The FAL's dust cover: the top of its ridge over the middle of the receiver, in weapon space (`Tools/build_fal.py`,
    /// less the grip's middle), where a red dot clamps on as to a top-cover rail. Its line of sight then runs at about
    /// the scope's height, so the cheek sits the same.
    static let falTopMount = float3(0.082, 0.108, 0)

    /// The digital scope's models, where each one's origin goes on its gun, and the FAL's eyepiece (`Tools/build_fal.py`
    /// prints them). On the marksman rifle its eyepiece is no matter: the rifle's scope view comes up at once.
    static let falDigitalScopeMount = float3(0.0803, 0.0741, 0.0001)
    static let falDigitalScopeEye = float3(-0.0882, 0.1651, 0)
    static let marksmanDigitalScopeMount = float3(0.1345, 0.0655, 0.0007)

    /// Where `sight` sits on this gun: the FAL's red dots on its dust cover, its scopes on the side mount, the marksman
    /// rifle's digital scope on its rail.
    func opticMount(for sight: Sight) -> float3? {
        if sight == .digitalScope {
            return kind == .fal ? WeaponDef.falDigitalScopeMount : kind == .marksman ? WeaponDef.marksmanDigitalScopeMount : nil
        }
        if kind == .fal && sight != .sniper { return WeaponDef.falTopMount }
        return opticMount
    }

    /// Aiming down this gun's sights with a sight fitted: the same gun, seen through the sight. The eye stays where
    /// the stock puts it on a handgun (a little closer in, to see the sight well), and a short way back from the
    /// sight on everything else.
    func aim(with sight: Sight) -> Aim {
        var a = aim
        guard sight != .iron, sight.fits(self) else { return a }
        if hasScope {
            // The marksman rifle's own scope or the digital one in its place: looked through at once either way, the
            // screen a moment slower up.
            if sight == .digitalScope { a.time += 0.03 }
            return a
        }
        guard let mount = opticMount(for: sight), let optic = sight.optic(on: self) else { return a }
        let eyeX = a.sight.x - a.eyeRelief
        a.sight = mount + float3(0, optic.height, 0)
        a.sightRise = 0
        if sight.isScope {
            // The eye comes up behind the eyepiece; once it is there the scope's picture takes over (`throughScope`).
            a.sight = sight == .digitalScope ? WeaponDef.falDigitalScopeEye : WeaponDef.falScopeEye
            a.eyeRelief = 0.07
        } else if isHandgun {
            // Held out a little closer than the iron sights: the sight looks about a third bigger.
            a.eyeRelief = (mount.x - eyeX) / 1.3
        } else {
            // A red dot or a holographic sight is looked through from the same short way back on every gun, so its
            // thin frame stands well out round the middle of the view with plenty of the world inside it, and the
            // gun's own iron sights are folded away beneath it (`Presenter.fitted`).
            a.eyeRelief = 0.19
        }
        switch sight {
        case .iron: break
        case .holo:
            a.spread *= 0.9
            a.moveSpread *= 0.92
        case .digital:
            // The holographic's window, a moment slower up while its screen catches up.
            a.spread *= 0.9
            a.moveSpread *= 0.92
            a.time += 0.03
        case .redDot:
            a.spread *= isHandgun ? 0.85 : 0.88
        case .redDot2x:
            a.zoom = Swift.min(a.zoom, 1 / sight.magnification)
            a.time += 0.06
            a.spread *= 0.78
            a.heat *= 0.9
            a.walk *= 0.95
        case .redDot3x:
            a.zoom = Swift.min(a.zoom, 1 / sight.magnification)
            a.time += 0.1
            a.spread *= 0.7
            a.heat *= 0.85
            a.walk *= 0.9
        case .sniper:
            // Slow up, and the turning slows to match the 6x while it is at the eye. Standing still, the scatter all but
            // goes, as the marksman's does; on the move it is no better than iron sights.
            a.zoom = Swift.min(a.zoom, 0.6)
            a.time += 0.14
            a.spread *= 0.3
            a.heat *= 0.8
            a.walk *= 0.85
        case .digitalScope:
            // The sniper scope's aim, its screen a moment slower up.
            a.zoom = Swift.min(a.zoom, 0.6)
            a.time += 0.17
            a.spread *= 0.3
            a.heat *= 0.8
            a.walk *= 0.85
        }
        return a
    }
}

extension Soldier {
    /// What has been done to the gun in a slot.
    func mods(of slot: Int) -> GunMods { mods[Swift.min(Swift.max(slot, 0), mods.count - 1)] }

    /// The gun in hand's sight, or iron sights with a grenade in hand.
    var sight: Sight { throwT > 0 || grenadeInHand != 0 ? .iron : mods[slot].sight }

    /// Aiming down the sights of the gun in hand, as it is fitted.
    var aim: WeaponDef.Aim { weapon.aim(with: sight) }

    /// Looking through a scope's own picture, in place of the gun: the marksman's or the rocket launcher's as soon as
    /// it is up, the FAL's sniper scope once the gun is most of the way to the eye.
    var throughScope: Bool {
        guard scoped, grenadeInHand == 0, throwT <= 0 else { return false }
        if weapon.hasScope { return true }
        return sight.isScope && adsT >= Soldier.scopeShownAt
    }
    static let scopeShownAt: Float = 0.8
}

extension Game {
    /// The rounds a magazine holds with a magazine level: each adds a share of what the gun comes with, and at
    /// least a round a level.
    static func moddedMagazine(_ size: Int, level: Int) -> Int {
        guard level > 0 else { return size }
        return size + Swift.max(level, Int((Float(size) * GunMods.magazineGrowth[Swift.min(level, 3)]).rounded()))
    }

    /// What has been done to the gun a soldier is firing.
    func mods(of s: Soldier, firing w: WeaponDef) -> GunMods {
        guard w.kind != .frag else { return GunMods() }
        if w.isHandgun { return s.hasSidearm && s.sidearm == w.kind ? s.mods[1] : GunMods() }
        return s.primary == w.kind ? s.mods[0] : GunMods()
    }

    // MARK: buying

    /// The code `buy` takes for a piece of work: on the gun in a slot (0 the main gun, 1 the sidearm; in a territory
    /// match 0 is the class's gun), a part, and the level it goes to (for a sight, the sight). They fit in a byte for
    /// the network.
    /// Forty codes a slot: eight for each of the first four parts' values, then four each for the launcher's and the light's.
    static func modCode(slot: Int, part: GunPart, value: Int) -> Int {
        let at = part.rawValue < 4 ? part.rawValue * 8 + value : 32 + (part.rawValue - 4) * 4 + Swift.min(value, 3)
        return 100 + slot * 40 + at
    }

    static func decodeMod(_ code: Int) -> (slot: Int, part: GunPart, value: Int)? {
        guard code >= 100 && code < 180 else { return nil }
        let c = code - 100, at = c % 40
        if at >= 32 {
            guard let part = GunPart(rawValue: 4 + (at - 32) / 4) else { return nil }
            return (c / 40, part, (at - 32) % 4)
        }
        guard let part = GunPart(rawValue: at / 8) else { return nil }
        return (c / 40, part, at % 8)
    }

    /// The gun the gunsmith would work on in a slot, and what has been done to it: in a territory match the gun of the
    /// class they are set to be.
    func gunsmithTarget(_ s: Soldier, slot: Int) -> (kind: WeaponKind, mods: GunMods)? {
        if mode == .territory {
            guard slot == 0, let i = SoldierClass.choice(of: s.classGun) else { return nil }
            return (s.classGun, s.classGunMods[i])
        }
        if slot == 0 { return s.primary.map { ($0, s.mods[0]) } }
        return s.hasSidearm ? (s.sidearm, s.mods[1]) : nil
    }

    /// What a piece of work would cost, and why it can't be had if it can't (nil if it can).
    func gunsmithOffer(_ s: Soldier, slot: Int, part: GunPart, value: Int) -> (price: Int, refusal: String?) {
        guard let t = gunsmithTarget(s, slot: slot) else { return (0, slot == 0 ? "No main gun to work on." : "No sidearm to work on.") }
        let w = WeaponDef.def(t.kind)
        if part == .sight {
            guard let sight = Sight(rawValue: UInt8(clamping: value)), sight.fits(w) else { return (0, "Doesn't fit this gun.") }
            if t.mods.sight == sight { return (0, "Fitted.") }
            let price = sight.price(on: w)
            return (price, s.money < price ? "Not enough money." : nil)
        }
        // A bigger magazine would come full: the .50's twelve rounds are all it gets (`FiftyCal.swift`).
        if part == .magazine && t.kind.ownRounds { return (0, "Its twelve rounds are all it gets.") }
        if part == .magazine && t.kind == .pistolShotgun { return (0, "Two barrels, two shells.") }
        guard part.fits(w) else { return (0, "Doesn't fit this gun.") }
        let have = t.mods.level(part)
        if value <= have { return (0, "Fitted.") }
        if value > part.maxLevel { return (0, "As good as it gets.") }
        let price = GunPart.price(part, level: value)
        if value > have + 1 { return (price, "Fit level \(value - 1) first.") }
        return (price, s.money < price ? "Not enough money." : nil)
    }

    /// Does a piece of work, on the host: false if it can't be had.
    func buyMod(_ s: Soldier, code: Int) -> Bool {
        guard let (slot, part, value) = Game.decodeMod(code) else { return false }
        let offer = gunsmithOffer(s, slot: slot, part: part, value: value)
        guard offer.refusal == nil, let t = gunsmithTarget(s, slot: slot) else { return false }
        s.money -= offer.price
        var m = t.mods
        m.set(part, value)
        if mode == .territory, let i = SoldierClass.choice(of: t.kind) {
            s.classGunMods[i] = m
            // That gun in their hands now gets it now.
            if s.alive, s.primary == t.kind { fitMods(s, slot: 0, m) }
            sendProgress(s)
        } else {
            fitMods(s, slot: slot, m)
        }
        return true
    }

    /// Puts new work on the gun in a slot. A bigger magazine comes full.
    func fitMods(_ s: Soldier, slot: Int, _ m: GunMods) {
        let biggerMagazine = m.magazine > s.mods[slot].magazine
        s.mods[slot] = m
        if biggerMagazine {
            s.mag[slot] = s.magazineSize(of: slot)
            if s.slot == slot { s.reloadT = 0 }
        } else {
            s.mag[slot] = Swift.min(s.mag[slot], s.magazineSize(of: slot))
        }
    }

    /// A bot with money to spare has a part of its gun done, now and then, a few at most, keeping `keep` by.
    func botGunsmith(_ s: Soldier, slot: Int, keep: Int) {
        for _ in 0..<4 {
            guard let t = gunsmithTarget(s, slot: slot), Int.random(in: 0..<3) > 0 else { return }
            let w = WeaponDef.def(t.kind)
            var choices: [Int] = []
            if t.mods.sight == .iron, let pick = Sight.allCases.filter({ $0 != .iron && $0.fits(w) }).randomElement() {
                choices += [Game.modCode(slot: slot, part: .sight, value: Int(pick.rawValue))]
            }
            for part in [GunPart.magazine, .barrel, .stock, .underbarrel, .light] where t.mods.level(part) < part.maxLevel && part.fits(w)
                && !(part == .magazine && t.kind.ownRounds) {
                choices.append(Game.modCode(slot: slot, part: part, value: t.mods.level(part) + 1))
            }
            guard let code = choices.randomElement(), let d = Game.decodeMod(code) else { return }
            let offer = gunsmithOffer(s, slot: slot, part: d.part, value: d.value)
            guard offer.refusal == nil, s.money >= offer.price + keep else { return }
            _ = buyMod(s, code: code)
        }
    }
}
