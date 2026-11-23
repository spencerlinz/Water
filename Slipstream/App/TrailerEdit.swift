import Foundation

/// The trailer's edit: the music's last minute and a third (from the build into its biggest section, to its own end),
/// and a cut on each of its hits. Times are seconds into `Assets/audio/dropship_music.m4a`; each is one of the strong
/// onsets `Tools/trailer_music.py` found (`TrailerMusic.hits`), so every cut lands on something heard.
///
/// To put a new shot in: write its scene (`TrailerScenes`), then name it in a cut here. The cuts marked `placeholder:`
/// stand in for features still being built on other branches; when one is merged, give it its own scene and put that
/// scene's name in place of the stand-in's:
///   - "suit":        the anti-mech suit, third person: grapple, double jump, uzi and rocket pistol.
///   - "destruction": cars going up under a mech's feet, walls blown open by rockets.
enum TrailerEdit {
    static let musicStart: Double = 135.711
    static let musicEnd: Double = 215.6
    /// Seconds the picture takes to come up from black, and to go to black at the end; the music's own fade in.
    static let fadeIn: Double = 0.9
    static let fadeOut: Double = 1.1
    static let musicFadeIn: Double = 1.2
    static let musicLevel: Float = 0.92
    static let sfxLevel: Float = 1.2
    /// The trailer's own sounds under the game's (`TrailerSound`): feet, rockets leaving, thrusters, hits.
    static let cueLevel: Float = 0.5

    static let cuts: [TrailerCut] = [
        // The drop: the ship over the city, out of the back, down onto the avenue.
        TrailerCut("ship_reveal", 135.711),
        TrailerCut("ship_flank", 138.421),
        TrailerCut("ramp_jump", 139.536),
        TrailerCut("skydive_follow", 141.831),
        TrailerCut("skydive_top", 143.551, title: .slam("DROP IN")),
        // The crash: on the ground and in a fight; cash, the station, the mech called down.
        TrailerCut("land", 145.506),
        TrailerCut("gunfight", 146.306),
        TrailerCut("knock", 147.446),
        TrailerCut("cash", 148.896, title: .slam("SAVE UP", from: 0.0)),
        TrailerCut("buy_menu", 150.481),
        TrailerCut("mech_sky", 151.861, title: .slam("CALL IT DOWN")),
        TrailerCut("mech_land", 153.741),
        TrailerCut("mech_rise", 156.706),
        TrailerCut("mech_pilot", 158.101),
        TrailerCut("mech_run", 160.246),
        TrailerCut("mech_feet", 162.146),
        TrailerCut("cannon", 163.421),
        TrailerCut("rockets", 165.521),
        TrailerCut("rocket_impact", 167.886),
        TrailerCut("sword", 169.051),
        TrailerCut("lock_on", 171.551, placeholder: "suit"),
        TrailerCut("homing", 173.226),
        // The biggest section: everything at once.
        TrailerCut("wreck", 175.291),
        TrailerCut("locals", 176.846),
        TrailerCut("mech_duel", 178.876),
        TrailerCut("stomp", 180.711, placeholder: "destruction"),
        TrailerCut("wall_hit", 182.366, placeholder: "destruction"),
        TrailerCut("buy_back", 183.616, title: .slam("BRING THEM BACK")),
        TrailerCut("revive", 185.961),
        TrailerCut("ring", 188.261),
        TrailerCut("launcher", 189.961, placeholder: "suit"),
        TrailerCut("bot_mechs", 191.646),
        TrailerCut("cannon_close", 193.586),
        TrailerCut("stomp", 194.331, take: 1),
        TrailerCut("dash_hero", 195.106),
        TrailerCut("sword2", 196.756),
        TrailerCut("salvo_wide", 198.936),
        TrailerCut("charge", 200.591),
        TrailerCut("rockets", 202.461, take: 1),
        TrailerCut("slow_rocket", 204.356),
        TrailerCut("wreck", 206.611, take: 1),
        TrailerCut("dash_hero", 208.051, take: 1),
        TrailerCut("hero_final", 209.606, title: .end("SLIPSTREAM", sub: "BATTLE ROYALE", from: 0.91)),
    ]

    /// Deep hits under the titles and the end card: when (music seconds), and how hard.
    static let booms: [(Double, Float)] = [
        (143.551, 0.55), (151.861, 0.6), (155.296, 0.7), (175.291, 0.6), (183.616, 0.55), (210.516, 0.85),
    ]
}
