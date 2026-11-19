import Foundation

/// A playable character: a look built by Tools/blender/build_soldiers.py, plus who they are in the menus.
/// `id` names the outfit in Assets/human/soldier.json.
struct PlayableCharacter {
    let id: String
    let name: String
    let role: String
    let blurb: String
    let team: Team

    /// Made in the creator rather than one of the roster.
    var isMade: Bool { CharacterLook.isLook(id) }
}

enum CharacterRoster {
    static let all = [
        PlayableCharacter(id: "rook", name: "Rook", role: "Breacher", blurb: "Plates and a charge pack", team: .attackers),
        PlayableCharacter(id: "sable", name: "Sable", role: "Scout", blurb: "Light rig, rolled sleeves", team: .attackers),
        PlayableCharacter(id: "kade", name: "Kade", role: "Demolitions", blurb: "Bandolier and satchel", team: .attackers),
        // He and Reyes are built by Tools/blender/build_operator.py, at many times the others' detail.
        PlayableCharacter(id: "varga", name: "Varga", role: "Raider", blurb: "Tan helmet, full beard, full kit", team: .attackers),
        PlayableCharacter(id: "hale", name: "Hale", role: "Anchor", blurb: "Helmet, plates and radio", team: .defenders),
        PlayableCharacter(id: "mina", name: "Mina", role: "Medic", blurb: "Cap, ponytail, trauma kit", team: .defenders),
        PlayableCharacter(id: "osei", name: "Osei", role: "Marksman", blurb: "Boonie hat and neck scarf", team: .defenders),
        PlayableCharacter(id: "reyes", name: "Reyes", role: "Point", blurb: "High-cut helmet, headset, full kit", team: .defenders),
    ]
    static let fallback = all[0]

    /// A character by id: one of the roster, or a made one (`CharacterLook`), who fights on the side their look says.
    static func character(id: String?) -> PlayableCharacter? {
        if let id, let look = CharacterLook(id: id) { return made(look) }
        return all.first { $0.id == id }
    }

    /// The player's own character, made in the creator.
    static func made(_ look: CharacterLook) -> PlayableCharacter {
        PlayableCharacter(id: look.id, name: "Custom", role: look.team == .attackers ? "Attacker" : "Defender",
                          blurb: "Made by you", team: look.team)
    }

    /// Outfits for one team's five soldiers, in order. The player's own character goes first if they are on
    /// this team and the bots share the others, so a team always shows all its looks.
    static func outfits(team: Team, player: PlayableCharacter) -> [String] {
        let looks = all.filter { $0.team == team }.map(\.id)
        guard player.team == team else { return (0..<5).map { looks[$0 % looks.count] } }
        let others = looks.filter { $0 != player.id }
        return [player.id] + (0..<4).map { others[$0 % others.count] }
    }
}
