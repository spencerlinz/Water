import Foundation

/// One thing someone said, as shown on screen.
struct ChatLine: Equatable {
    var name: String
    var team: Team
    var text: String
    var age: Float = 0
    /// Said while this player's mech was SYLVARA's (`HUD.hijacked`): it never reached them, then or later.
    var unheard = false

    static let maxLength = 120
    /// How long a line stays up during a match when chat isn't open, and how long it then takes to fade.
    static let showTime: Float = 10
    static let fadeTime: Float = 2

    /// What can actually be sent: the on-screen font only has plain ASCII. Nil if that leaves nothing to say.
    static func clean(_ text: String) -> String? {
        let kept = String(text.filter { $0.asciiValue.map { $0 >= 32 && $0 < 127 } == true })
        let trimmed = String(kept.trimmingCharacters(in: .whitespaces).prefix(maxLength))
        return trimmed.trimmingCharacters(in: .whitespaces).isEmpty ? nil : trimmed
    }

    /// Breaks `text` into lines of at most `width`. The first line starts `indent` in, after the speaker's name, and a
    /// word too long for a whole line is broken wherever it has to be.
    static func wrap(_ text: String, indent: Float, width: Float, measure: (String) -> Float) -> [String] {
        var lines: [String] = []
        var line = ""
        func room() -> Float { width - (lines.isEmpty ? indent : 0) }
        for word in text.split(separator: " ", omittingEmptySubsequences: true) {
            let joined = line.isEmpty ? String(word) : line + " " + word
            if measure(joined) <= room() {
                line = joined
                continue
            }
            if !line.isEmpty {
                lines.append(line)
                line = ""
            }
            for c in word {
                if measure(line + String(c)) > room() && !line.isEmpty {
                    lines.append(line)
                    line = ""
                }
                line.append(c)
            }
        }
        if !line.isEmpty || lines.isEmpty { lines.append(line) }
        return lines
    }
}

extension Game {
    private static let maxChatLines = 40

    func addChat(name: String, team: Team, text: String) {
        // SYLVARA has the player's headset: what anyone says doesn't get through.
        let cut = player.map { $0.alive && $0.captive && mech(piloting: $0)?.captive == $0.id } ?? false
        chatLines.append(ChatLine(name: name, team: team, text: text, unheard: cut))
        if chatLines.count > Game.maxChatLines { chatLines.removeFirst() }
    }

    func ageChat(dt: Float) {
        for i in chatLines.indices { chatLines[i].age += dt }
    }
}
